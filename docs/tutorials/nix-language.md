# Learning the Nix language

In this tutorial, we will work through the Nix language from zero, one small step at a time, until you can read every file in `nixos/modules/` and trace what each line evaluates to. Every step gives you something to type into `nix repl`, shows where the same construct appears in this repository's NixOS config, and ends with a short check-yourself question.

How this tutorial fits with the rest of the docs:

- **Need a lookup while you work?** Use the [Nix language reference](../reference/nix-language.md) for the glossary, syntax and operator tables, common functions, and one-line error fixes, and the [NixOS commands reference](../reference/nixos-commands.md) for CLI and evaluation commands.
- **Want the full conceptual background?** Read [NixOS mental model](../explanation/nixos-mental-model.md) and [Dendritic flake architecture](../explanation/dendritic-flake-architecture.md).
- **Ready to change or troubleshoot the system?** Follow the guides to [operate a NixOS host](../how-to/operate-nixos-host.md), [manage flake inputs](../how-to/manage-flake-inputs.md), [extend the NixOS flake](../how-to/extend-nixos-flake.md), and [debug NixOS](../how-to/debug-nixos.md).

Every REPL output and error message in this tutorial was run against this repository's nixpkgs 26.05 pin. Version numbers and store hashes change when you update `nixos/.tack/pins.lock.json` with `tack update` (`nixos/flake.lock` is intentionally empty; see [manage flake inputs](../how-to/manage-flake-inputs.md)), so yours may differ after an update.

- [What we will do in this tutorial](#what-we-will-do-in-this-tutorial)
- [Set up your playground](#set-up-your-playground)
- [Step by step](#step-by-step)
  - [Step 1: Everything is an expression](#step-1-everything-is-an-expression)
  - [Step 2: Strings](#step-2-strings)
  - [Step 3: Lists](#step-3-lists)
  - [Step 4: Attribute sets](#step-4-attribute-sets)
  - [Step 5: Naming things with let and inherit](#step-5-naming-things-with-let-and-inherit)
  - [Step 6: with](#step-6-with)
  - [Step 7: Functions](#step-7-functions)
  - [Step 8: Calling functions](#step-8-calling-functions)
  - [Step 9: Conditions and comparisons](#step-9-conditions-and-comparisons)
  - [Step 10: Laziness](#step-10-laziness)
  - [Step 11: Paths and files](#step-11-paths-and-files)
  - [Step 12: builtins, lib and pkgs](#step-12-builtins-lib-and-pkgs)
  - [Step 13: Read a whole file](#step-13-read-a-whole-file)
  - [Step 14: Where the language stops and the module system starts](#step-14-where-the-language-stops-and-the-module-system-starts)
- [Practice](#practice)
- [Where to go next](#where-to-go-next)
- [Learning path](#learning-path)
- [Sources](#sources)

## What we will do in this tutorial

A Nix file does not run a sequence of instructions like a shell script. Like a spreadsheet, it **describes a value**: every `.nix` file is one expression that evaluates to a value (usually a big nested map of settings), nothing mutates, and Nix computes a value only when something asks for it.

When reading this repo, you are looking at three stacked layers:

1. **The Nix language (this tutorial, steps 1 to 12):** values, `{ }`, `[ ]`, `let`, `with`, `inherit`, functions, `//`, `if`, `import`.
2. **nixpkgs (step 12):** the `lib` helper library and `pkgs` package set, both written in Nix.
3. **Module systems (step 14):** NixOS (`services.pipewire.enable`, `imports`, merging) and flake-parts (`flake.modules.nixos.<name>`, `perSystem`), also written in Nix.

The language itself is small. We will stay hands-on in `nix repl` until all of it feels familiar, then read a real module line by line and run a miniature module evaluation by hand. If you want the deeper mental model behind these layers first, read [NixOS mental model](../explanation/nixos-mental-model.md) and [Dendritic flake architecture](../explanation/dendritic-flake-architecture.md). If any term (`thunk`, `derivation`, `attrset`, `scope`) is unfamiliar as you go, look it up in the [Nix language reference](../reference/nix-language.md).

## Set up your playground

You learn this language by typing it. Keep a terminal open next to this tutorial.

### The REPL

```sh
cd ~
nix repl
```

`nix repl` reads one expression per line and prints its value. Starting it from your home directory makes the path examples in steps 1 and 11 print paths under `~`. The commands we will use in this lesson:

| Command | What it does |
|----|----|
| `:?` | list every REPL command |
| `x = 5` | bind a name for the rest of the session (only the REPL allows this) |
| `:t expr` | describe the type of a value |
| `:p expr` | print a value fully, nested parts included |
| `:doc fn` | show the documentation of a function |
| `:lf <flake>` | load a flake's outputs into scope |
| `:r` | reload files after you edit them |
| `:q` | quit |

Try it now:

```
nix-repl> 1 + 2
3
nix-repl> x = 5
nix-repl> x * 2
10
nix-repl> :t x
an integer
```

A long expression can span several lines in the REPL. It keeps reading until the expression is complete. For anything longer than a line, a scratch file is easier.

### A scratch file

Create `/tmp/play.nix` with this content:

```nix
let
  name = "x1";
  script = ''
    echo "hello from ${name}"
    echo "$HOME stays a shell variable"
    echo "''${HOME} is escaped too"
  '';
in
{
  inherit name script;
  greeting = "hi " + name;
}
```

Evaluate it in three ways:

```sh
$ nix eval --file /tmp/play.nix
{ greeting = "hi x1"; name = "x1"; script = "echo \"hello from x1\"\necho \"$HOME stays a shell variable\"\necho \"\${HOME} is escaped too\"\n"; }

$ nix eval --raw --file /tmp/play.nix script
echo "hello from x1"
echo "$HOME stays a shell variable"
echo "${HOME} is escaped too"

$ nix eval --json --file /tmp/play.nix
{"greeting":"hi x1","name":"x1","script":"echo \"hello from x1\"\necho \"$HOME stays a shell variable\"\necho \"${HOME} is escaped too\"\n"}
```

`--raw` prints a string as it is, without quotes and escapes. `--json` is handy with `jq`. The attribute name after the file (`script`) selects one attribute.

### Checking syntax only

`nix-instantiate --parse` reads a file without evaluating it. It prints the parsed expression or the syntax error. You will notice that `inherit` stays as written, while string interpolation turns into plain `+`:

```sh
$ nix-instantiate --parse /tmp/play.nix
(let name = "x1"; script = ("echo \"hello from " + name + "\"\necho \"$HOME stays a shell variable\"\necho \"" + "$" + "{HOME} is escaped too\"\n"); in { inherit name script; greeting = ("hi " + name); })
```

### lib, pkgs and your own flake

Steps 1 to 11 need nothing extra. Step 12 and later use nixpkgs. Load it into the REPL like this:

```
nix-repl> lib = import <nixpkgs/lib>
nix-repl> pkgs = import <nixpkgs> { }
nix-repl> pkgs.hello.name
"hello-2.12.3"
```

On `x1`, `<nixpkgs>` resolves to the nixpkgs your running system was built from: NixOS sets `NIX_PATH=nixpkgs=flake:nixpkgs`, and the `nixpkgs` flake registry entry points at the system's nixpkgs. (`nix repl` allows `<nixpkgs>` by default; `nix eval --expr` runs in pure mode and needs `--impure` to look up `<nixpkgs>`.)

To explore your real configuration, load the flake with `:lf`. On `x1`, the repository checkout lives at `~/homelab/nixos`; if you are working from another clone, run `nix repl` from your checkout root and use `:lf ./nixos` (or pass your checkout's full `nixos/` path):

```
nix-repl> :lf ./nixos
Added 23 variables.
_type, apps, checks, devShells, formatter, inputs, lastModified, lastModifiedDate, legacyPackages, modules, narHash, nixosConfigurations, nixosModules, nixpkgs, outPath, outputs, overlays, packages, rev, revCount
... and 3 more; view with :ll
nix-repl> builtins.attrNames modules.nixos
[
  "agentbox"
  "apps"
  "audio"
  "boot"
  "cli"
  "desktop"
  "keys"
  "laptop"
  "locale"
  "networking"
  "nix"
  "openssh"
  "podman"
  "printing"
  "syncthing"
  "tools"
  "user"
  "x1"
]
nix-repl> nixosConfigurations.x1.config.networking.hostName
"x1"
```

The exact variable count and git metadata names (`rev`, `revCount`, `dirtyRev`, etc.) vary slightly with your Nix version and whether your git working tree has uncommitted changes, but `modules`, `nixosConfigurations`, `packages`, and `nixpkgs` (exported by `nixos/modules/flake-parts.nix`) are always loaded.

Use `:r` to reload after editing a file. Nix reads a flake in a git repo through git, so a newly created file must be `git add`ed before the flake can see it.

## Step by step

Take the steps in order. Each one builds on the ones before it. Every code block works in a fresh `nix repl`: a block that needs `lib` or `pkgs` loads them in its first lines.

### Step 1: Everything is an expression

The simplest expressions are plain values. Type each line and check the result:

```
nix-repl> 42
42
nix-repl> 2 + 3 * 4
14
nix-repl> 10 / 3
3
nix-repl> 10 / 3.0
3.33333
nix-repl> true
true
nix-repl> null
null
nix-repl> builtins.typeOf 1.5
"float"
```

Integer division stays an integer. `null` means "no value" and appears in configs as "unset", for example `environment.PATH = lib.mkForce null;` in `nixos/modules/desktop.nix`.

Two traps come from the way Nix reads characters:

```
nix-repl> 1/2
/home/mgajewskik/1/2
nix-repl> let x = 3; in x-1
error: undefined variable 'x-1'
nix-repl> let x = 3; in x - 1
2
```

`1/2` without spaces is a **path** (step 11), not a division. A hyphen is allowed inside names, so `x-1` is one name, which is why names like `agent-browser` and `cups-brother-dcpt720dw` are legal. Put spaces around operators.

**In your config:** `55` in `START_CHARGE_THRESH_BAT0 = 55;` (`nixos/modules/laptop.nix`), `true` in every `enable = true;`, and `"26.05"` in `system.stateVersion = "26.05";` (`nixos/modules/hosts/x1/configuration.nix`).

**Check yourself:** what is `7 / 2`, and what is `7 / 2.0`?

<details><summary>Answer</summary>

```
nix-repl> 7 / 2
3
nix-repl> 7 / 2.0
3.5
```

</details>

### Step 2: Strings

A string is written in double quotes. `${ }` inside a string inserts the value of an expression. That is called **interpolation**.

```
nix-repl> name = "x1"
nix-repl> "hello ${name}"
"hello x1"
nix-repl> "hi " + name
"hi x1"
nix-repl> "n=${5}"
error: cannot coerce an integer to a string: 5
nix-repl> "n=${toString 5}"
"n=5"
nix-repl> toString true
"1"
nix-repl> toString false
""
```

Only strings, paths and packages can be interpolated. Numbers need `toString`.

**Multi-line strings** use two single quotes, `''`. Nix strips the leading indentation shared by all lines, so scripts and config snippets can stay indented with the surrounding code. Inside them:

- `${expr}` is still Nix interpolation.
- `$HOME` or `$(cmd)` without braces is left alone, so shell code works as written.
- `''${HOME}` writes a literal `${HOME}` for the shell.

The `/tmp/play.nix` scratch file shows all three. In the REPL, `:p` prints a string with real newlines instead of `\n`:

```
nix-repl> "a\nb"
"a\nb"
nix-repl> :p "a\nb"
a
b
```

**In your config:**

- `nixos/modules/pkgs/crib.nix` builds a URL: `url = "https://github.com/fgrehm/crib/releases/download/v${version}/crib_linux_amd64.tar.gz";`.
- `nixos/modules/desktop.nix` mixes Nix and shell in one multi-line string:

  ```nix
  pkgs.writeShellScript "soteria-in-display-session" ''
    XDG_SESSION_ID=$(loginctl show-user "$UID" --property=Display --value) exec ${lib.getExe pkgs.soteria}
  ''
  ```

  `$(...)` and `"$UID"` are shell, left untouched. `${lib.getExe pkgs.soteria}` is Nix and becomes the full store path of the `soteria` binary.
- `nixos/modules/keys.nix` puts a JavaScript polkit rule in a `''` string and interpolates `${config.my.user}` right inside it:

  ```nix
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if ((action.id == "org.debian.pcsc-lite.access_pcsc" || action.id == "org.debian.pcsc-lite.access_card")
          && subject.user == "${config.my.user}") {
        return polkit.Result.YES;
      }
    });
  '';
  ```

  Nix replaces `${config.my.user}` with the configured username (`mgajewskik`) and leaves all the JavaScript around it untouched.

**Check yourself:** in `"${pkgs.slurp}/bin/slurp -f 'Monitor: %o' -or"` from `nixos/modules/desktop.nix`, which part does Nix replace?

<details><summary>Answer</summary>

Only `${pkgs.slurp}`. It becomes the store path of the slurp package, for example `/nix/store/<hash>-slurp-1.5.0`, and the rest of the string stays as written. Step 12 shows why a package turns into a path.

</details>

### Step 3: Lists

A list is written in square brackets with elements separated by **spaces**. No commas.

```
nix-repl> [ 1 "two" true ]
[
  1
  "two"
  true
]
nix-repl> [ 1, 2 ]
error: syntax error, unexpected ','
nix-repl> [ "a" ] ++ [ "b" ]
[
  "a"
  "b"
]
nix-repl> builtins.length [ 1 2 3 ]
3
nix-repl> builtins.elemAt [ "a" "b" ] 1
"b"
```

`++` joins two lists. Elements can be of different types.

**In your config:** every package list. `environment.systemPackages = with pkgs; [ ghostty kitty ... ];` in `nixos/modules/apps.nix` is a list of packages. `nixos/modules/hosts/x1/configuration.nix` joins two lists with `++`:

```nix
imports = [
  inputs.disko.nixosModules.disko
  inputs.nixos-hardware.nixosModules.lenovo-thinkpad-x1-extreme
]
++ (with self.modules.nixos; [
  nix
  boot
  ...
]);
```

**Check yourself:** what is `[ 1 2 ] ++ [ ]`?

<details><summary>Answer</summary>

```
nix-repl> [ 1 2 ] ++ [ ]
[
  1
  2
]
```

</details>

### Step 4: Attribute sets

An attribute set maps names to values. Every binding ends with `;`.

```
nix-repl> s = { a = 1; b = "x"; }
nix-repl> s.a
1
nix-repl> s.c
error: attribute 'c' missing
nix-repl> s.c or "fallback"
"fallback"
nix-repl> s ? b
true
nix-repl> builtins.attrNames s
[
  "a"
  "b"
]
```

`.` selects an attribute. `or` gives a default for a missing one. `?` tests whether it exists.

**Dotted names nest.** These two are the same value:

```
nix-repl> :p { a.b = 1; a.c = 2; }
{
  a = {
    b = 1;
    c = 2;
  };
}
nix-repl> :p { a = { b = 1; c = 2; }; }
{
  a = {
    b = 1;
    c = 2;
  };
}
```

Without `:p`, the REPL prints nested sets as `{ ... }` and only shows the top level.

**Quoted names** are needed when a name contains `.` or `/`, or starts with a digit. **Dynamic names** use `${ }`:

```
nix-repl> { "20-wired".x = 1; }."20-wired".x
1
nix-repl> system = "x86_64-linux"
nix-repl> packages = { x86_64-linux = { crib = "crib-0.10.0"; }; }
nix-repl> packages.${system}.crib
"crib-0.10.0"
```

**Updating:** `//` returns a new set with the right side's attributes on top. It is shallow: a nested set on the right replaces the whole nested set on the left.

```
nix-repl> { a = 1; b = 2; } // { b = 3; }
{
  a = 1;
  b = 3;
}
nix-repl> :p { a.x = 1; } // { a.y = 2; }
{
  a = { y = 2; };
}
```

Notice that `a.x` is gone. `lib.recursiveUpdate` (step 12) merges nested sets deeply, though you will rarely need it because the module system merges deeply for you (step 14).

An attribute can be defined only once in the same set:

```
nix-repl> { a = 1; a = 2; }
error: attribute 'a' already defined at «string»:1:3
```

**In your config:**

- `nixos/modules/networking.nix` uses quoted names and dotted names side by side:

  ```nix
  systemd.network.networks = {
    "20-wired" = {
      matchConfig = {
        Type = "ether";
        Kind = "!*";
      };
      linkConfig.RequiredForOnline = "routable";
      ...
  ```

  `linkConfig.RequiredForOnline = "routable";` is short for `linkConfig = { RequiredForOnline = "routable"; };`.
- `boot.kernel.sysctl = { "net.ipv4.conf.all.arp_ignore" = 1; ... }` quotes the name because the sysctl key itself contains dots. Without quotes, Nix would build nested sets `net.ipv4.conf...`.
- `self.packages.${pkgs.stdenv.hostPlatform.system}` in `nixos/modules/apps.nix` is a dynamic name: it selects `x86_64-linux`.
- `appimageTools.defaultFhsEnvArgs // { pname = "helium"; ... }` in `nixos/modules/pkgs/helium.nix` takes nixpkgs' default arguments and overrides a few.

**Check yourself:** what is the difference between `{ "a.b" = 1; }` and `{ a.b = 1; }`?

<details><summary>Answer</summary>

```
nix-repl> builtins.attrNames { "a.b" = 1; }
[ "a.b" ]
nix-repl> builtins.attrNames { a.b = 1; }
[ "a" ]
```

The first has one attribute whose name contains a dot. The second has an attribute `a` that holds another set with `b` in it.

</details>

### Step 5: Naming things with let and inherit

`let ... in` gives names to values, then uses them in one expression. Bindings inside `let` can refer to each other, in any order.

```
nix-repl> let x = 1; y = x + 1; in y
2
nix-repl> let x = 1 in x
error: syntax error, unexpected 'in', expecting ';'
```

Plain attribute sets cannot refer to their own attributes. `rec` allows it, but `let` is the usual way:

```
nix-repl> { a = 1; b = a + 1; }
error: undefined variable 'a'
nix-repl> rec { a = 1; b = a + 1; }
{
  a = 1;
  b = 2;
}
```

`inherit` copies a name from the surrounding scope into a set. `inherit (s) name;` copies it from the set `s`.

```
nix-repl> system = "x86_64-linux"
nix-repl> { inherit system; }
{ system = "x86_64-linux"; }
nix-repl> fakePkgs = { git = "git-2.50"; vim = "vim-9.1"; }
nix-repl> { inherit (fakePkgs) git vim; }
{
  git = "git-2.50";
  vim = "vim-9.1";
}
```

`inherit system;` is exactly `system = system;`. `inherit (fakePkgs) git;` is exactly `git = fakePkgs.git;`.

**In your config:**

- `nixos/modules/tools.nix` names a configured package set once and uses it twice:

  ```nix
  let
    pkgsUnstable = import inputs.nixpkgs-unstable {
      inherit system;
      config.allowUnfree = true;
    };
    agent-browser = pkgsUnstable.symlinkJoin { ... };
  in
  { packages.tools = pkgsUnstable.buildEnv { ... }; }
  ```

  `inherit system;` passes the `system` this function received as an argument.
- `nixos/modules/pkgs/helium.nix` puts `inherit (inputs._meta.helium) version;` in a `let`, then uses `inherit version;` twice below it, so the version tack locked is read once.
- `nixos/modules/apps.nix` binds `packages = self.packages.${pkgs.stdenv.hostPlatform.system};` so the list can say `packages.helium` instead of the long path.

**Check yourself:** rewrite `{ name = name; version = version; }` with `inherit`.

<details><summary>Answer</summary>

`{ inherit name version; }`. One `inherit` can list several names.

</details>

### Step 6: with

`with s; expr` makes every attribute of `s` usable as a plain name inside `expr`.

```
nix-repl> fakePkgs = { git = "git-2.50"; vim = "vim-9.1"; }
nix-repl> with fakePkgs; [ git vim ]
[
  "git-2.50"
  "vim-9.1"
]
nix-repl> with fakePkgs; [ git vimm ]
[
  "git-2.50"
  «error: undefined variable 'vimm'»
]
```

A typo inside `with` is reported as `undefined variable`, not as a missing attribute. That is the message you will see for a misspelled package name in a `with pkgs; [ ... ]` list.

**`with` loses to every other name.** A name from `let` or a function argument always wins over the same name from `with`, no matter where the `with` is written:

```
nix-repl> let x = 1; in with { x = 2; }; x
1
nix-repl> with { x = 2; }; let x = 1; in x
1
```

**In your config:**

- `environment.systemPackages = with pkgs; [ ghostty kitty ... ];` in `nixos/modules/apps.nix` lets you write `kitty` instead of `pkgs.kitty`.
- `with self.modules.nixos; [ nix boot networking ... ]` in `nixos/modules/hosts/x1/configuration.nix` turns feature names into modules.
- In `nixos/modules/tools.nix`, the list `with pkgsUnstable; [ mise chezmoi ... agent-browser ... ]` contains `agent-browser`. `pkgsUnstable` has an `agent-browser` too, but the `let` binding in the same file wins, so the list gets the wrapped version from the `let`. That is the rule above, doing real work.

**Check yourself:** in `nixos/modules/apps.nix`, the list after `with pkgs;` also contains `packages.helium`. Why does that work, and where does `packages` come from?

<details><summary>Answer</summary>

`packages` is bound in the file's `let`: `packages = self.packages.${pkgs.stdenv.hostPlatform.system};`. `let` names beat `with` names, so even if nixpkgs had something called `packages`, the list would use the local one. `.helium` then selects one package from it.

</details>

### Step 7: Functions

A function is written `argument: body`. It has exactly one argument.

```
nix-repl> inc = x: x + 1
nix-repl> inc 2
3
nix-repl> add = a: b: a + b
nix-repl> add 1 2
3
nix-repl> add 1
«lambda add @ «string»:1:10»
```

A function of "two arguments" is a function that returns another function. `add 1` is a new function still waiting for `b`. This is called currying.

Most Nix functions take **one attribute set** and pull names out of it with an **argument pattern**:

```
nix-repl> f = { a, b ? 5, ... }: a + b
nix-repl> f { a = 1; }
6
nix-repl> f { a = 1; b = 2; c = 9; }
3
nix-repl> ({ a, b }: a + b) { a = 1; }
error: function 'anonymous lambda' called without required argument 'b'
nix-repl> ({ a }: a) { a = 1; b = 2; }
error: function 'anonymous lambda' called with unexpected argument 'b'
nix-repl> (args@{ a, ... }: args) { a = 1; c = 9; }
{
  a = 1;
  c = 9;
}
```

| Pattern piece | Meaning |
|----|----|
| `{ a, b }:` | the argument must have exactly `a` and `b` |
| `b ? 5` | `b` is optional, with a default |
| `...` | other attributes are allowed and ignored |
| `args@{ ... }` | also bind the whole set as `args` |
| `{ a, b, }:` | a trailing comma is fine; nixfmt writes long patterns this way |

Patterns use **commas**. Lists use spaces. Sets use semicolons.

**In your config,** almost every file is a function with a pattern, and many contain a second function inside:

```
{ inputs, self, ... }:          <- outer function: flake-parts calls it with inputs, self, lib, ...
{
  flake.modules.nixos.apps =
    { pkgs, ... }:              <- inner function: NixOS calls it with config, lib, pkgs, ...
    {
      environment.systemPackages = [ ... ];
    };
}
```

- The `...` is required. Both callers pass more names than you list. Without it you get `called with unexpected argument`.
- The inner function can use `inputs` and `self` from the outer one, because it is written inside it. A function sees every name that was in scope where it was written. This is how `inputs` reaches NixOS code in your config.

**Check yourself:** `nixos/modules/printing.nix` starts its NixOS part with `{ pkgs, ... }:`. What goes wrong if you write `pkgs:` instead?

<details><summary>Answer</summary>

`pkgs:` is a plain function argument, not a pattern. The whole attrset NixOS passes in gets the name `pkgs`, so `pkgs.cups-brother-dcpt720dw` looks for a package directly in that attrset. Breaking a copy of the config this way gives:

```
error: attribute 'cups-brother-dcpt720dw' missing
       at /nix/store/<hash>-source/modules/printing.nix:7:21:
```

That attrset does not even contain `pkgs`. Asking a module with a plain argument for its names on this config returns `[ "_class" "_prefix" "config" "lib" "modulesPath" "options" "specialArgs" ]`. NixOS reads the names in a module's pattern and passes `pkgs` only when the pattern asks for it. That is why the pattern matters, not only the name.

</details>

### Step 8: Calling functions

Calling a function is just a space: `f x`. There are no parentheses around arguments and no commas between them.

```
nix-repl> builtins.add 1 2
3
nix-repl> builtins.length [ (builtins.add 1 2) ]
1
nix-repl> builtins.length [ builtins.add 1 2 ]
3
nix-repl> [ builtins.add 1 2 ]
[
  «primop add»
  1
  2
]
```

**Calls inside a list need parentheses.** Inside `[ ]`, a space separates elements, so `[ builtins.add 1 2 ]` is a list of three things. `[ (builtins.add 1 2) ]` is a list with one result.

Function calls bind tighter than any operator, and `.` binds tighter than a call:

```
nix-repl> inc = x: x + 1
nix-repl> inc 2 * 10
30
nix-repl> inc (2 * 10)
21
```

When unsure, add parentheses.

**`import`** is a function too. `import ./file.nix` reads a file and returns its value. If that value is a function, you can call it right away:

```
nix-repl> builtins.typeOf (import <nixpkgs>)
"lambda"
nix-repl> builtins.typeOf (import <nixpkgs> { })
"set"
```

nixpkgs is a function that takes settings and returns the package set.

**In your config:**

- `nixos/flake.nix`:

  ```nix
  outputs =
    { self, ... }:
    let
      pins = import ./.tack;
      inputs = pins // {
        self = self // {
          inputs = pins;
        };
      };
    in
    inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
  ```

  `outputs` is a function taking `{ self, ... }`. It calls `import ./.tack` to load the tack-pinned inputs, attaches them to `self` with `//`, and calls `inputs.flake-parts.lib.mkFlake` with two arguments: `{ inherit inputs; }` and the result of calling `inputs.import-tree ./modules` (which needs parentheses so it counts as one argument).
- `nixos/modules/tools.nix`: `import inputs.nixpkgs-unstable { inherit system; config.allowUnfree = true; }` imports `nixpkgs-unstable`, then calls it with settings, exactly like `import <nixpkgs> { }` above.
- `nixos/modules/pkgs/crib.nix`: `pkgs.callPackage ( { stdenvNoCC, fetchurl }: ... ) { }`. `callPackage` reads the names in the function's pattern, finds each of them in `pkgs`, and calls the function with them. The trailing `{ }` is the second argument, for overrides.

```
nix-repl> builtins.functionArgs ({ stdenvNoCC, fetchurl, extra ? null }: 1)
{
  extra = true;
  fetchurl = false;
  stdenvNoCC = false;
}
```

`builtins.functionArgs` is how `callPackage` sees the names. `true` marks the ones with a default.

**Check yourself:** what is `map (x: x * 2) [ 1 2 3 ]`, and why does `(x: x * 2)` need parentheses?

<details><summary>Answer</summary>

```
nix-repl> map (x: x * 2) [ 1 2 3 ]
[
  2
  4
  6
]
```

Without parentheses, the function body would run to the end of the line: `x: x * 2 [ 1 2 3 ]` would be one function whose body tries to call `2` with a list.

</details>

### Step 9: Conditions and comparisons

```
nix-repl> if 1 < 2 then "yes" else "no"
"yes"
nix-repl> if 1 then "a" else "b"
error: expected a Boolean but found an integer: 1
nix-repl> 1 == 1.0
true
nix-repl> [ 1 2 ] == [ 1 2 ]
true
nix-repl> true && false || true
true
nix-repl> !true
false
nix-repl> assert 1 == 2; 3
error: an integer with value '1' is not equal to an integer with value '2'
```

- `if` always needs `else`, because it is an expression and must have a value either way.
- Conditions must be real booleans. `1` and `""` are not "truthy".
- `assert cond; expr` returns `expr` when `cond` is true and stops evaluation otherwise.

Your modules under `nixos/modules/` have no Nix `if` of their own. In NixOS code you will see `lib.mkIf cond { ... }` much more often. That is a module-system helper, not the language's `if` (step 14).

**Check yourself:** what is `if "a" == "a" then 1 else 0`?

<details><summary>Answer</summary>

```
nix-repl> if "a" == "a" then 1 else 0
1
```

</details>

### Step 10: Laziness

Nix computes a value only when something needs it. Until then, the value is a thunk.

```
nix-repl> a = { x = throw "boom"; y = 2; }
nix-repl> a.y
2
nix-repl> a
{
  x = «error: boom»;
  y = 2;
}
nix-repl> let x = x + 1; in x
error: infinite recursion encountered
```

`a.y` works even though `a.x` would fail, because nobody asked for `a.x`. `throw` produces an error only when its value is needed.

This explains three things you will meet:

- **NixOS modules can read each other.** A module can use `config.something` while also helping to define `config`. Nix works out each value only when it is needed, so the pieces fall into place, as long as no value depends on itself.
- **Errors appear where a value is used.** A typo in a package list is reported when the list is finally needed, which can be far from the line you changed. `--show-trace` shows the whole chain.
- **`nix eval` of one option is fast.** `nix eval ./nixos#nixosConfigurations.x1.config.networking.hostName` computes only what the hostname needs, not the whole system.

**Check yourself:** what does `builtins.length [ (throw "a") (throw "b") ]` return?

<details><summary>Answer</summary>

```
nix-repl> builtins.length [ (throw "a") (throw "b") ]
2
```

Counting the elements does not need their values, so neither `throw` runs.

</details>

### Step 11: Paths and files

A path is its own type, written without quotes. A relative path is resolved against the file it is written in (in the REPL, against the current directory).

```
nix-repl> ./foo
/home/mgajewskik/foo
nix-repl> builtins.typeOf ./foo
"path"
nix-repl> ./foo + "/bar"
/home/mgajewskik/foo/bar
nix-repl> builtins.toString ./foo
"/home/mgajewskik/foo"
```

What you can do with a path:

- `import ./file.nix` evaluates another Nix file.
- `builtins.readFile ./file` reads a file as a string.
- `"${./file}"` copies the file into the Nix store and gives you the store path. It fails if the file does not exist.

Paths inside a flake must stay inside the flake directory. In a git repo, Nix sees only the files git tracks, so a new file must be `git add`ed first (staging is enough).

**In your config:** `nixos/flake.nix` has two paths: `./.tack` (`import ./.tack`, which loads the tack-managed pins) and `./modules` (`inputs.import-tree ./modules`, which discovers every `.nix` file under `modules/`). Nothing inside `nixos/modules/` imports another file by path, which is the point of the dendritic layout (see [Dendritic flake architecture](../explanation/dendritic-flake-architecture.md)).

**Check yourself:** why does `1/2` evaluate to a path?

<details><summary>Answer</summary>

Any text with a `/` and no spaces that looks like a relative path is read as a path. `1/2` is the path `./1/2`. Write `1 / 2` for division.

</details>

### Step 12: builtins, lib and pkgs

The language has very few keywords. Everything else is a function from one of three places:

| Name | What it is | How you get it |
|----|----|----|
| `builtins` | functions built into Nix | always in scope; a few (`map`, `toString`, `import`, `throw`) work without the `builtins.` prefix |
| `lib` | helpers written in Nix, from nixpkgs | a module argument (`{ lib, ... }:`), or `import <nixpkgs/lib>` in the REPL |
| `pkgs` | packages and build helpers | a NixOS module argument (`{ pkgs, ... }:`), or `import <nixpkgs> { }` |

Load `lib` and `pkgs` in the REPL and try a few common helpers:

```
nix-repl> lib = import <nixpkgs/lib>
nix-repl> pkgs = import <nixpkgs> { }
nix-repl> builtins.filter (x: x > 1) [ 1 2 3 ]
[
  2
  3
]
nix-repl> lib.optionals true [ "a" ]
[ "a" ]
nix-repl> lib.optionals false [ "a" ]
[ ]
nix-repl> lib.concatStringsSep ", " [ "a" "b" ]
"a, b"
nix-repl> lib.genAttrs [ "a" "b" ] (name: name + "!")
{
  a = "a!";
  b = "b!";
}
nix-repl> :p lib.mapAttrs (name: value: value * 10) { a = 1; b = 2; }
{
  a = 10;
  b = 20;
}
nix-repl> :p lib.recursiveUpdate { a.x = 1; } { a.y = 2; }
{
  a = {
    x = 1;
    y = 2;
  };
}
```

**A package is an attribute set.** It describes a derivation, a build recipe. Interpolating it into a string gives its store path, and Nix remembers that the string depends on that package.

```
nix-repl> lib = import <nixpkgs/lib>
nix-repl> pkgs = import <nixpkgs> { }
nix-repl> builtins.typeOf pkgs.hello
"set"
nix-repl> pkgs.hello.type
"derivation"
nix-repl> pkgs.hello.meta.description
"Program that produces a familiar, friendly greeting"
nix-repl> lib.hasPrefix "/nix/store/" "${pkgs.hello}"
true
nix-repl> lib.hasSuffix "/bin/hello" (lib.getExe pkgs.hello)
true
```

`"${pkgs.hello}"` is a path like `/nix/store/<hash>-hello-2.12.3`. `lib.getExe` returns the path of the package's main program, which is how `nixos/modules/desktop.nix` starts `soteria`.

Read the documentation of any function with `:doc`:

```
nix-repl> :doc builtins.map
Synopsis: builtins.map f list

Apply the function f to each element in the list list. For
example,

  │ map (x: "foo" + x) [ "bar" "bla" "abc" ]

evaluates to [ "foobar" "foobla" "fooabc" ].
```

`:doc lib.optionals` works too. On the web, [noogle.dev](https://noogle.dev/) searches every `builtins` and `lib` function with its type and examples.

**In your config:** `lib.mkForce`, `lib.getExe` and `lib.gvariant.mkInt32` in `nixos/modules/desktop.nix`; `pkgs.writeShellScript`, `pkgs.callPackage`, `pkgs.symlinkJoin` and `pkgs.buildEnv` as builders; every name in a `with pkgs; [ ... ]` list as a package.

**Check yourself:** what does `lib.optional false "a"` (no `s`) return, and how is it different from `lib.optionals`?

<details><summary>Answer</summary>

```
nix-repl> lib = import <nixpkgs/lib>
nix-repl> lib.optional false "a"
[ ]
nix-repl> lib.optional true "a"
[ "a" ]
```

`lib.optional cond x` wraps one element in a list. `lib.optionals cond list` takes a whole list.

</details>

### Step 13: Read a whole file

You now know every piece of syntax in your config. Let's read `nixos/modules/tools.nix` (shortened only in the package list and the `agent-browser` wrapper) piece by piece:

```nix
{ inputs, self, ... }:
{
  perSystem =
    { system, ... }:
    let
      pkgsUnstable = import inputs.nixpkgs-unstable {
        inherit system;
        config.allowUnfree = true;
      };
      agent-browser = pkgsUnstable.symlinkJoin { ... };
    in
    {
      packages.tools = pkgsUnstable.buildEnv {
        name = "dotfiles-tools";
        paths = with pkgsUnstable; [
          mise
          chezmoi
          ...
          agent-browser
          rtk
          devenv
        ];
      };
    };

  flake.modules.nixos.tools =
    { pkgs, ... }:
    let
      packages = self.packages.${pkgs.stdenv.hostPlatform.system};
    in
    {
      environment.systemPackages = [
        packages.tools
        packages.crib
      ];
    };
}
```

| Code | Language feature (step) | What it means here |
|----|----|----|
| `{ inputs, self, ... }:` | function with a pattern (7) | The whole file is a function. flake-parts calls it with `inputs`, `self` and more. |
| `{ perSystem = ...; flake.modules.nixos.tools = ...; }` | attribute set, dotted names (4) | The file's value: one set with two attributes. |
| `perSystem = { system, ... }: ...` | function (7) | flake-parts calls it once per system, here only `x86_64-linux`. |
| `let pkgsUnstable = ...; agent-browser = ...; in` | let (5) | Two local names, used in the set below. |
| `import inputs.nixpkgs-unstable { ... }` | import, call (8) | Import `nixpkgs-unstable` and call it with settings. |
| `inherit system;` | inherit (5) | `system = system;`, the argument from `perSystem`. |
| `config.allowUnfree = true;` | dotted name (4) | `config = { allowUnfree = true; };`, a nixpkgs setting. Not NixOS `config`. |
| `pkgsUnstable.buildEnv { ... }` | call (8) | One package that links many packages together. |
| `with pkgsUnstable; [ mise chezmoi ... ]` | with (6), list (3) | Package names without the `pkgsUnstable.` prefix. |
| `agent-browser` in that list | let beats with (6) | The wrapped package from the `let`, not `pkgsUnstable.agent-browser`. |
| `flake.modules.nixos.tools = { pkgs, ... }: ...` | dotted name (4), function (7) | Publish a NixOS module named `tools`. NixOS calls the function with `pkgs`. |
| `self.packages.${pkgs.stdenv.hostPlatform.system}` | dynamic name (4), outer scope (7) | This flake's packages for this machine's system. `self` comes from the outer function. |
| `[ packages.tools packages.crib ]` | list of selections (3, 4) | No calls in the list, so no parentheses are needed. |

Which layer each part belongs to:

- **Language:** all the syntax above.
- **nixpkgs:** `import inputs.nixpkgs-unstable { ... }`, `buildEnv`, `symlinkJoin`, the package names.
- **flake-parts:** the meaning of `perSystem`, `packages.tools`, `flake.modules.nixos.tools`, `self.packages`.
- **NixOS:** the meaning of `environment.systemPackages`.

Now open `nixos/modules/desktop.nix` and `nixos/modules/pkgs/helium.nix` and read them the same way. Every construct in them is covered by steps 1 to 12.

### Step 14: Where the language stops and the module system starts

The language has no idea what `services.tlp.enable` means. To the language, a NixOS module is just an attribute set, or a function that returns one:

```
nix-repl> mod = { pkgs, ... }: { environment.systemPackages = [ pkgs.git ]; }
nix-repl> :p mod { pkgs = { git = "git-2.50"; }; }
{
  environment = {
    systemPackages = [ "git-2.50" ];
  };
}
```

That is all the language does: call a function and build a set. The **module system**, written in Nix inside `lib`, adds the rest:

- It collects many modules and merges every value set for the same option.
- It checks each value against the option's declared type.
- It decides who wins with priorities (`lib.mkDefault`, plain values, `lib.mkForce`).
- It drops definitions wrapped in `lib.mkIf false`.

You can run the module system by hand on tiny modules with `lib.evalModules`. Each line below passes three modules: one declares an option, two set it.

```
nix-repl> lib = import <nixpkgs/lib>
nix-repl> (lib.evalModules { modules = [ { options.xs = lib.mkOption { type = lib.types.listOf lib.types.str; }; } { xs = [ "a" ]; } { xs = [ "b" ]; } ]; }).config.xs
[
  "b"
  "a"
]
nix-repl> (lib.evalModules { modules = [ { options.name = lib.mkOption { type = lib.types.str; }; } { name = "a"; } { name = "b"; } ]; }).config.name
error: The option `name' has conflicting definition values:
nix-repl> (lib.evalModules { modules = [ { options.name = lib.mkOption { type = lib.types.str; }; } { name = "a"; } { name = lib.mkForce "b"; } ]; }).config.name
"b"
nix-repl> (lib.evalModules { modules = [ { options.name = lib.mkOption { type = lib.types.str; }; } { name = lib.mkDefault "a"; } { name = "b"; } ]; }).config.name
"b"
nix-repl> (lib.evalModules { modules = [ { options.name = lib.mkOption { type = lib.types.str; }; } { nmae = "a"; } ]; }).config.name
error: The option `nmae' does not exist. Definition values:
```

- Lists from different modules are **joined**. Two strings at the same priority **conflict**.
- `lib.mkForce` and `lib.mkDefault` change who wins.
- Setting an option nobody declared is an error. That is the check that catches typos like `services.pipewir`.

`lib.mkForce` is not magic either. It returns a plain attrset that the module system knows how to read:

```
nix-repl> lib = import <nixpkgs/lib>
nix-repl> lib.mkForce "b"
{
  _type = "override";
  content = "b";
  priority = 50;
}
```

Compare the two kinds of merging:

| | `//` (language) | modules (module system) |
|----|----|----|
| nested sets | right side replaces the whole nested set | merged key by key, as deep as it goes |
| same key twice | right side wins | lists join; single values conflict unless priorities differ |
| unknown names | allowed | error: option does not exist |

Your config uses one module system inside another: flake-parts is a module system for the flake (with options like `flake.modules.nixos.<name>` and `perSystem`), and NixOS is a module system for the machine. That is why each feature file has two function layers (step 7). Read [NixOS mental model](../explanation/nixos-mental-model.md) for option types, priorities, and module evaluation, and [Dendritic flake architecture](../explanation/dendritic-flake-architecture.md) for how the flake-parts layer works.

## Practice

Do these in a scratch file or the REPL. Open each answer only after you have predicted or tried it.

**1. Read a pattern.** What does `({ a ? 1, ... }@args: args) { b = 2; }` return?

<details><summary>Answer</summary>

```
nix-repl> ({ a ? 1, ... }@args: args) { b = 2; }
{ b = 2; }
```

`args` is the set that was actually passed. Defaults like `a ? 1` do not appear in it.

</details>

**2. Write a function.** Write `greet`, which takes `{ name, greeting ? "hello" }` and returns `"hello x1"` for `greet { name = "x1"; }`.

<details><summary>Answer</summary>

```
nix-repl> greet = { name, greeting ? "hello" }: "${greeting} ${name}"
nix-repl> greet { name = "x1"; }
"hello x1"
nix-repl> greet { name = "x1"; greeting = "hi"; }
"hi x1"
```

</details>

**3. Build a set from a list.** Turn `[ "audio" "printing" ]` into `{ audio = true; printing = true; }`.

<details><summary>Answer</summary>

```
nix-repl> lib = import <nixpkgs/lib>
nix-repl> lib.genAttrs [ "audio" "printing" ] (name: true)
{
  audio = true;
  printing = true;
}
```

</details>

**4. Find the bug.** What is wrong with this list, and what error would you expect?

```nix
environment.systemPackages = with pkgs; [
  git
  pkgs.callPackage ./foo.nix { }
];
```

<details><summary>Answer</summary>

The call is not in parentheses, so the list has four elements: `git`, the function `pkgs.callPackage`, the path `./foo.nix` and an empty set. The module system then rejects the three that are not packages. Trying this in a copy of `nixos/modules/apps.nix` gives, for the function:

```
error: A definition for option `environment.systemPackages."[definition 2-entry 3]"' is not of type `package'. Definition values:
- In `/nix/store/<hash>-source/modules/apps.nix, via option flake.modules.nixos.apps': <function>
```

and the same message for the path and the `{ }`. The entry number depends on where in the list you put the call. Write `(pkgs.callPackage ./foo.nix { })`. In this repo, packages built this way live in `nixos/modules/pkgs/` and are installed as `packages.<name>`, which is a selection and needs no parentheses.

</details>

**5. Write a feature.** Write a new `nixos/modules/gaming.nix` that publishes a NixOS module named `gaming` with `programs.steam.enable = true;`. Which function layers does it need?

<details><summary>Answer</summary>

None. It uses neither `pkgs` nor `inputs`, so both layers can be plain sets:

```nix
{
  flake.modules.nixos.gaming = {
    programs.steam.enable = true;
  };
}
```

Then add `gaming` to the host list and `git add` the file. See [how to extend the NixOS flake](../how-to/extend-nixos-flake.md) for the full workflow.

</details>

**6. Predict, then check.** In `nixos/modules/tools.nix`, would changing `agent-browser` in the list to `pkgsUnstable.agent-browser` change the system?

<details><summary>Answer</summary>

Yes. The bare name `agent-browser` refers to the `let` binding, the wrapper that drops `LD_LIBRARY_PATH` (step 6). `pkgsUnstable.agent-browser` is the unwrapped package, so the bug the wrapper's comment describes would come back.

</details>

## Where to go next

Now that you can read and evaluate Nix expressions, keep the other docs handy as you move into real changes:

- **Debugging broken evaluations or builds:** follow [how to debug NixOS](../how-to/debug-nixos.md) for reading stack traces, inspecting options with `nix eval`, using `builtins.trace`, and diagnosing missing packages or broken services.
- **Quick syntax, operator, and error lookup:** keep the [Nix language reference](../reference/nix-language.md) and [NixOS commands reference](../reference/nixos-commands.md) open while editing.
- **Repo structure and workflows:** check the [NixOS flake reference](../reference/nixos-flake.md) for the full inventory of modules and outputs, then use [extend the NixOS flake](../how-to/extend-nixos-flake.md), [manage flake inputs](../how-to/manage-flake-inputs.md), and [operate a NixOS host](../how-to/operate-nixos-host.md) when making real changes.

## Learning path

About eight hours, best spread over a week or two. Each block ends with something concrete to try on your config so it sticks.

| # | Time | Do | Done when |
|----|----|----|----|
| 1 | 30 min | Read the orientation above (and skim [NixOS mental model](../explanation/nixos-mental-model.md) if you want the bigger picture). Set up the playground and run every command in it. | `nix repl` and `nix eval --file` both work for you, and you can say which layer `lib.mkForce` belongs to. |
| 2 | 60 min | Steps 1 to 4. Type every example. Answer each check-yourself before opening the answer. | You can read `nixos/modules/networking.nix` and explain every `.` and every quote. |
| 3 | 60 min | Steps 5 to 8. | You can explain both function layers in `nixos/modules/apps.nix` and why `agent-browser` in `nixos/modules/tools.nix` is the wrapped one. |
| 4 | 45 min | Steps 9 to 12. | `:doc lib.optionals` works for you, and you can say what `"${pkgs.hello}"` evaluates to. |
| 5 | 90 min | [nix.dev: Nix language basics](https://nix.dev/tutorials/nix-language), the whole page, typing the examples. It covers the same ground from another angle, with more exercises. | You can read every expression on that page without running it. |
| 6 | 45 min | Step 13, then read `nixos/modules/desktop.nix` and `nixos/modules/pkgs/helium.nix` alone. | Every line of both files makes sense, or you know which step to reread. |
| 7 | 60 min | Step 14, then [NixOS mental model](../explanation/nixos-mental-model.md), [Dendritic flake architecture](../explanation/dendritic-flake-architecture.md), and [nix.dev: module system](https://nix.dev/tutorials/module-system/). | You can explain why two files can both add to `environment.systemPackages` but cannot both set `networking.hostName`. |
| 8 | 45 min | [How to debug NixOS](../how-to/debug-nixos.md) alongside the [Nix language reference](../reference/nix-language.md) error table. Break a copy of a module on purpose (missing `;`, misspelled option, missing `...`), evaluate it with `nix eval`, read each error, fix it. Use `git stash` or `git checkout` to restore. | You can find the cause of each error from the message alone. |
| 9 | when needed | The [Nix manual's language chapter](https://nix.dev/manual/nix/stable/language/) as a reference (also installed offline at `/run/current-system/sw/share/doc/nix/manual/language/index.html` on `x1`), and [noogle.dev](https://noogle.dev/) for `lib` and `builtins`. | — |

Skip for now: Nix Pills (they teach derivations from scratch, useful later for packaging), the nixpkgs manual (lookups only), string context details, and `builtins.derivation`.

Habits that make it stick:

- Before changing a file, predict what `nix eval` of the option will print. Then run it.
- When a line confuses you, copy the smallest piece into the REPL with fake values, like the `fakePkgs` set in steps 5 and 6.
- Format with `nixfmt` before committing. Consistent layout makes structure visible.

## Sources

- Nix manual, language chapter: <https://nix.dev/manual/nix/stable/language/> (and offline at `/run/current-system/sw/share/doc/nix/manual/language/` on `x1`)
- nix.dev, Nix language basics: <https://nix.dev/tutorials/nix-language>
- nix.dev, module system tutorial: <https://nix.dev/tutorials/module-system/>
- noogle, search for `builtins` and `lib` functions: <https://noogle.dev/>
- nixpkgs `lib` source for the version in use: `lib/` under the nixpkgs path in `/etc/nix/registry.json`
- This repository's configuration: `nixos/flake.nix` and `nixos/modules/`
