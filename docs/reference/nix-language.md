# Nix Language Reference

Syntax, operator precedence, core `builtins` and `lib` functions, REPL meta-commands, and error lookup for the Nix expression language.

For a guided hands-on walkthrough, see [Nix Language Tutorial](../tutorials/nix-language.md). For debugging workflows, see [Debug NixOS](../how-to/debug-nixos.md).

## Glossary

| Term | Definition |
|---|---|
| expression | Any valid piece of Nix code that evaluates to a value (`1 + 2`, `"hi"`, an entire `.nix` file). |
| evaluate | Compute the value of an expression (`nix eval`, `nix repl`). |
| attribute set (`attrset`, `set`) | Key-value map written `{ a = 1; b = "x"; }`. Keys are called attributes. |
| attribute path | Dot-separated attribute names (`services.pipewire.enable`); expands to nested attrsets. |
| list | Ordered sequence written `[ 1 2 "x" ]`. Elements are separated by whitespace, not commas. |
| function (`lambda`) | Single-argument expression `x: body`. Multi-argument functions are curried (`a: b: body`). |
| argument pattern | Destructuring parameter `{ pkgs, lib, ... }:` expecting an attrset with the named attributes. |
| binding | Name-to-expression assignment (`x = 1;`) inside `let` or an attrset. |
| scope | Set of variable names visible at a given point in an expression. |
| thunk | Unevaluated lazy value, displayed as `«thunk»` in `nix repl`. |
| derivation | Build specification attrset produced by `builtins.derivation` (or `stdenv.mkDerivation`). Every package in `pkgs` is a derivation. |
| store path | Immutable output location `/nix/store/<hash>-<name>`. |
| string context | Hidden dependency metadata carried by strings that interpolate derivations or paths, causing Nix to build and retain referenced store paths. |
| `builtins` | Evaluator-provided primitive functions, always in scope. |
| `lib` | Pure-Nix utility library provided by `nixpkgs` (`nixpkgs.lib` / `pkgs.lib`). |
| `pkgs` | Evaluated `nixpkgs` package and builder set. |
| module | Attrset or function merged by the NixOS or `flake-parts` module system (a library convention, not a language primitive). |

## Syntax Quick Reference

```nix
# Primitive values
42  3.14  true  false  null  "string"  ./relative/path

# Strings and interpolation (interpolated value must be string, path, or derivation)
"prefix-${name}-suffix"
''
  indented multi-line string
  interpolates ${expr}, keeps $SHELL_VAR, escapes ''${literal}
''

# Lists (whitespace-separated; function calls inside lists require parentheses)
[ 1 "two" (f x) ]

# Attribute sets (semicolon after every binding; dotted paths nest)
{
  a = 1;
  b.c = 2;
  "hyphen-key" = 3;
  ${dynamicKey} = 4;
}

# Attribute selection, fallback, membership test, dynamic lookup
s.a   s.a.b or 0   s ? a   s.${dynamicKey}

# Local bindings, inherit, with, recursive attrsets
let x = 1; y = x + 1; in y
{ inherit x; inherit (s) a b; }
with s; [ a b ]
rec { a = 1; b = a + 1; }

# Functions and application
x: x + 1
a: b: a + b
{ a, b ? 2, ... }: a + b
args@{ a, ... }: args.a + a
f x y

# Conditionals, assertions, file import
if cond then a else b
assert cond; expr
import ./file.nix
```

Comments use `# line comment` or `/* block comment */`.

### Syntax Constraints

- End every binding in an attrset or `let` block with `;`.
- Separate attrset function arguments with commas (`{ a, b }:`); separate list items with whitespace (`[ a b ]`).
- Wrap function applications inside lists in parentheses (`[ (f x) ]`), or each token becomes a separate list element.
- Put spaces around `/` and `-`: `1/2` parses as a path and `x-1` parses as a single identifier.
- `else` is mandatory in `if ... then ... else`.
- `//` performs a shallow merge (nested attrsets are replaced, not merged); use `lib.recursiveUpdate` for deep merges outside module configs.
- Paths in flakes must stay inside the flake tree and be tracked by Git.

## Operator Precedence

Listed from tightest binding to loosest (per the Nix reference manual):

| Precedence | Operator | Meaning |
|---|---|---|
| 1 | `s.a`, `s.a or d` | Attribute selection / default if missing |
| 2 | `f x` | Function application |
| 3 | `-x` | Arithmetic negation |
| 4 | `s ? a` | Attribute existence test |
| 5 | `++` | List concatenation |
| 6 | `*` `/` | Multiplication, division |
| 7 | `+` `-` | Addition, subtraction, string/path concatenation |
| 8 | `!` | Logical NOT |
| 9 | `//` | Shallow attrset update (right side wins) |
| 10 | `<` `<=` `>` `>=` | Ordering comparison |
| 11 | `==` `!=` | Equality, inequality |
| 12 | `&&` | Logical AND |
| 13 | `\|\|` | Logical OR |
| 14 | `->` | Logical implication |

## Common `builtins` and `lib` Functions

`builtins` is always in scope (with `import`, `map`, `toString`, and `throw` also available unqualified). `lib` and `pkgs` are passed as module arguments or imported from `nixpkgs`.

### `builtins`

| Function | Example | Result |
|---|---|---|
| `builtins.attrNames` | `builtins.attrNames { b = 1; a = 2; }` | `[ "a" "b" ]` (sorted) |
| `builtins.attrValues` | `builtins.attrValues { a = 1; b = 2; }` | `[ 1 2 ]` |
| `map` / `builtins.map` | `map (x: x * 2) [ 1 2 ]` | `[ 2 4 ]` |
| `builtins.filter` | `builtins.filter (x: x > 1) [ 1 2 3 ]` | `[ 2 3 ]` |
| `builtins.elem` | `builtins.elem 2 [ 1 2 3 ]` | `true` |
| `builtins.length` | `builtins.length [ 1 2 ]` | `2` |
| `builtins.typeOf` | `builtins.typeOf { }` | `"set"` |
| `builtins.toJSON` | `builtins.toJSON { a = [ 1 true null ]; }` | `"{\"a\":[1,true,null]}"` |
| `builtins.fromJSON` | `builtins.fromJSON "{\"a\":1}"` | `{ a = 1; }` |
| `builtins.readFile` | `builtins.readFile ./file` | File contents as a string |
| `builtins.trace` | `builtins.trace "msg" v` | Prints `trace: msg`, returns `v` |
| `toString` | `toString [ 1 2 ]` | `"1 2"` |

### `lib`

| Function | Example | Result |
|---|---|---|
| `lib.optional` | `lib.optional cond a` | `[ a ]` if `cond`, else `[ ]` |
| `lib.optionals` | `lib.optionals cond [ a b ]` | `[ a b ]` if `cond`, else `[ ]` |
| `lib.genAttrs` | `lib.genAttrs [ "a" ] (n: n)` | `{ a = "a"; }` |
| `lib.mapAttrs` | `lib.mapAttrs (n: v: v * 10) { a = 1; }` | `{ a = 10; }` |
| `lib.concatStringsSep` | `lib.concatStringsSep ", " [ "a" "b" ]` | `"a, b"` |
| `lib.recursiveUpdate` | `lib.recursiveUpdate { a.x = 1; } { a.y = 2; }` | `{ a = { x = 1; y = 2; }; }` |
| `lib.getExe` | `lib.getExe pkgs.soteria` | `"/nix/store/<hash>-soteria-<ver>/bin/soteria"` |
| `lib.traceSeq` | `lib.traceSeq v r` | Forces and prints `v`, returns `r` |
| `lib.mkIf` | `lib.mkIf cond { ... }` | Conditional module definition |
| `lib.mkDefault` / `lib.mkForce` | `lib.mkForce v` | Sets module merge priority (`1000` / `50`) |
| `lib.callPackageWith` | `pkgs.callPackage fn { }` | Supplies matching attributes from `pkgs` (overrides from second arg) and adds `.override` |

## REPL Meta-Commands

| Command | Purpose |
|---|---|
| `:lf <flake-path>` | Loads a flake's outputs into the current REPL scope (e.g., `:lf ~/homelab/nixos`). |
| `:l <path>` | Evaluates a Nix file and merges its top-level attributes into scope (e.g., `:l <nixpkgs>`). |
| `lib = import <nixpkgs/lib>` | Binds `lib` without loading all of `pkgs`. |
| `pkgs = import <nixpkgs> { }` | Binds `pkgs` directly. |
| `:t <expr>` | Prints the Nix value type of `<expr>`. |
| `:p <expr>` | Recursively forces and prints nested attrsets and lists instead of `«thunk»`. |
| `:doc <fn>` | Displays built-in or doc-comment documentation for a function (e.g., `:doc builtins.map`, `:doc lib.mkIf`). |
| `:e <pkg>` | Opens the defining source file of a package or derivation in `$EDITOR`. |
| `:r` | Reloads all files and flakes loaded in the session. |
| `:?` | Lists all REPL commands. |
| `:q` | Exits the REPL. |

## Error Lookup

One-line lookup for evaluator, module-system, and flake errors. For diagnostic procedures, see [Debug NixOS](../how-to/debug-nixos.md).

| Error message | Typical cause |
|---|---|
| `syntax error, unexpected '}', expecting ';'` / `unexpected 'in', expecting ';'` | Missing `;` on or before the reported line (parser reports where it gave up). |
| `syntax error, unexpected ','` | Comma inside a list; lists use whitespace. |
| `undefined variable '<name>'` | Typo, name out of scope, missing from argument pattern, or absent from a `with` attrset. |
| `attribute '<name>' missing` | Selecting a nonexistent key (`s.<name>`); check `builtins.attrNames s`. |
| `attribute '<name>' already defined` | Duplicate attribute name in the same attrset. |
| `function '...' called without required argument '<arg>'` | Caller omitted a required pattern parameter, or parameter lacks a default (`arg ? ...`). |
| `function '...' called with unexpected argument '<arg>'` | Attrset argument pattern is missing `...`. |
| `expected a set but found a function` | Used `.` on a function (commonly a module function not yet called). |
| `expected a set but found null` / `an integer` | Attribute selection on a non-attrset; inspect with `builtins.typeOf`. |
| `attempt to call something which is not a function` | Missing `;` or unparenthesized function call inside a list caused Nix to parse adjacent terms as a call. |
| `cannot coerce ... to a string` | Non-string interpolated or concatenated (`"${5}"`); convert with `toString`. |
| `expected a Boolean but found ...` | Non-boolean `if` condition; write an explicit comparison (`x != null`, `x == ""`). |
| `expected a list but found ...` | Non-list operand to `++`; wrap scalar in `[ ]`. |
| `infinite recursion encountered` | Cyclic value dependency (in NixOS, often `imports` referencing `config`); diagnose with `--show-trace`. |
| `The option '...' does not exist` | Option typo or declaring module not imported. |
| `conflicting definition values` | Two modules set the same non-merging option without priority (`lib.mkForce` / `lib.mkDefault`). |
| New file silently ignored or missing | File under a Git-backed flake is untracked; run `git add`. |
