# Dendritic Flake Architecture

The `nixos/` flake is built with **flake-parts**, organized in the **dendritic pattern**, and pinned with **tack**. Every `.nix` file under `nixos/modules/` is a flake-parts module representing one concern, `import-tree` discovers all of them automatically, and each host composes its system by picking named features instead of importing file paths.

For the full file inventory and pin list, see [the NixOS flake reference](../reference/nixos-flake.md). For step-by-step instructions to add features, hosts, or packages, see [Extend the NixOS Flake](../how-to/extend-nixos-flake.md); for updating and freezing pins, see [Manage Flake Inputs](../how-to/manage-flake-inputs.md).

## The short model: bags on a shelf

Think of the flake as a box of LEGO sets:

- Each file in `nixos/modules/` is one labeled bag of bricks — `audio`, `printing`, `desktop`, `user`. A bag builds nothing on its own; it only declares what you get if you pick it.
- `import-tree` walks `nixos/modules/` and places every bag onto a shared shelf (`flake.modules.nixos.*`) automatically. Nothing maintains a central list of files.
- Each host has a recipe card (`modules/hosts/<name>/`). The card for `x1` picks the bags it wants from the shelf by name and adds the few bricks unique to `x1`.
- Adding a second machine means adding a new host directory that picks a different combination of bags from the same shelf, without touching `flake.nix`.

```text
   modules/ folder                 the shelf                    recipe card "x1"
  +---------------+          +-------------------+         +-----------------------+
  | audio.nix     |  import  | audio             |  picks  | audio, printing,      |
  | printing.nix  | -------> | printing          | ------> | desktop, user, ...    |
  | desktop.nix   |   tree   | desktop           |         | + x1's own settings   |
  | user.nix  ... |          | user  ...         |         +-----------+-----------+
  +---------------+          +-------------------+                     |
                                                                       v
                                                            the running x1 system
```

## Why the flake is structured this way

A single monolithic `configuration.nix` works well for one host, and classic multi-host flakes usually split it into files imported by relative path (`imports = [ ../../common/audio.nix ]`) while passing `inputs` and extra package sets down through `specialArgs`. That layout creates three recurring problems as a repository grows:

- **Sharing couples hosts to file paths.** Moving or splitting a shared file breaks relative import paths across hosts.
- **Dependencies hide in `specialArgs`.** Reading a NixOS module doesn't tell you where `inputs` or `pkgsUnstable` came from; you have to trace back to `flake.nix`.
- **Multiple file shapes.** `flake.nix`, plain NixOS modules, and standalone `callPackage` recipes each follow different conventions.

The dendritic pattern (named by Shahar "Dawn" Or / `mightyiam`) resolves all three with one uniform rule: **every `.nix` file under `modules/` is a top-level flake-parts module**.

- **Sharing is by name, not path.** Hosts list `audio`, not `../../audio.nix`. Directories like `modules/pkgs/` and `modules/hosts/` are purely for human organization; `import-tree` treats every subfolder identically.
- **Every file has one outer shape.** Any file can publish a NixOS module (`flake.modules.nixos.<name>`), a package (`perSystem.packages.<name>`), a host (`flake.nixosConfigurations.<name>`), or a combination (as `modules/tools.nix` does).
- **Dependencies are explicit at the top of the file.** A file that needs another flake or `self` asks for `{ inputs, self, ... }:` in its outer flake-parts function — no `specialArgs`.
- **New hosts require no central edits.** Dropping a new folder under `modules/hosts/<name>/` automatically registers the new configuration once tracked by Git.

### Trade-offs and design choices

The pattern is not free:

- **Option lookup requires searching, not scrolling one file.** Because settings are spread across topic files, finding where an option is defined relies on `rg` or inspecting `options.<path>.definitionsWithLocations`.
- **Two module layers.** Every feature file that uses both `inputs` and `pkgs` has an outer flake-parts function wrapping an inner NixOS module function. That extra nesting is the price of eliminating `specialArgs`.
- **Non-standard `modules` output warning.** `flake.modules` is a `flake-parts` convention rather than a built-in Nix flake schema attribute, so `nix flake check` prints an expected `warning: unknown flake output 'modules'`.
- **Git visibility rule.** Because the flake lives inside a Git repository, Nix only copies Git-tracked files to the store. An untracked file under `modules/` is invisible to `import-tree` until staged with `git add`.

Several intentional simplifications shape this repository compared to larger dendritic templates:

- **`flake.modules.nixos.<name>` instead of `flake.nixosModules.<name>`.** Using `flake-parts`' `modules` extra tags each module with its class (`nixos`), preventing accidental cross-class imports if `home-manager` or `nix-darwin` configurations are ever added.
- **No custom `mkNixos` host helper.** With one host (`x1`), writing `inputs.nixpkgs.lib.nixosSystem` directly is clearer than abstracting three lines behind a wrapper.
- **Wrapped `hardware.nix`.** `modules/hosts/x1/hardware.nix` wraps the `nixos-generate-config --no-filesystems` output directly in `flake.modules.nixos.x1`. The trade-off is that regenerating hardware config means pasting settings inside the wrapper rather than overwriting the file verbatim.

## How the pieces connect

The entire evaluation chain starts in `nixos/flake.nix`, flows through `import-tree` and `flake-parts`, and ends at `nixosConfigurations.x1` and `packages.x86_64-linux.*`:

```text
  .tack/pins.lock.json  --import ./.tack-->  flake.nix (patches self.inputs = pins)
                                                 |
                                                 |  flake-parts.lib.mkFlake (import-tree ./modules)
                                                 v
                                     [ every modules/**/*.nix ]
                                                 |
              +----------------------------------+----------------------------------+
              |                                  |                                  |
              v                                  v                                  v
   flake.modules.nixos.<feature>      flake.modules.nixos.x1             perSystem.packages.*
   (audio, boot, cli, tools, ...)     (configuration + hardware + disko)  (helium, crib, tools, ...)
              |                                  |                                  |
              +------------ imported ------------+                                  |
                             by name             |                                  |
                                                 v                                  v
                                    flake.nixosConfigurations.x1         consumed via self.packages
                                    (evaluated with nixpkgs modules)     (and by devenv/.box/flake.nix)
```

`nixos/modules/flake-parts.nix` sets up the shared flake-parts foundation in eight lines:

```nix
{ inputs, ... }:
{
  imports = [ inputs.flake-parts.flakeModules.modules ];

  systems = [ "x86_64-linux" ];

  flake.nixpkgs = inputs.nixpkgs;
}
```

- Importing `inputs.flake-parts.flakeModules.modules` defines the `flake.modules.<class>.<name>` deferred-module shelf.
- `systems = [ "x86_64-linux" ];` tells `perSystem` which architectures to materialize package outputs for.
- `flake.nixpkgs = inputs.nixpkgs;` exports the tack-pinned `nixpkgs` as a flake output. Because `nixos/` has no native inputs in `flake.lock`, downstream flakes such as `nixos/devenv/.box/flake.nix` cannot write `nixpkgs.follows = "tools/nixpkgs"`. Reading `tools.nixpkgs` instead lets the agent container flake inherit the exact `nixos-26.05` revision `x1` runs, so host and container share store paths.

## Reading the three kinds of module file

Every file under `nixos/modules/` is a flake-parts module, but in practice files fall into three roles.

### 1. Feature files

A feature file publishes one named NixOS module on `flake.modules.nixos.<name>`. Simple features need no function arguments at all, as in `nixos/modules/audio.nix`:

```nix
{
  flake.modules.nixos.audio = {
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
      jack.enable = true;
      extraConfig.pipewire."99-disable-x11-bell"."context.properties"."module.x11.bell" = false;
    };
  };
}
```

When the NixOS configuration needs `pkgs`, `config`, or `lib`, the inner value becomes a NixOS module function (`{ pkgs, ... }:`). When the file also needs another flake input or `self`, the outer flake-parts module becomes a function too, as in `nixos/modules/cli.nix`:

```nix
{ inputs, ... }:
{
  flake.modules.nixos.cli =
    { pkgs, ... }:
    {
      services.envfs.enable = true;
      programs.nix-ld.enable = true;
      programs.tack = {
        enable = true;
        package = inputs.tack.packages.${pkgs.stdenv.hostPlatform.system}.tack;
      };
      environment.systemPackages = with pkgs; [
        inputs.vortix.packages.${pkgs.stdenv.hostPlatform.system}.vortix
      ];
    };
}
```

Lexical scoping carries `inputs` from the outer flake-parts layer into the inner NixOS module without `specialArgs`.

### 2. Host files

A host directory (`nixos/modules/hosts/x1/`) splits machine-specific configuration by topic across `configuration.nix`, `hardware.nix`, and `disko.nix`. All three files write to the same deferred module `flake.modules.nixos.x1`, which `flake-parts` merges into a single NixOS module. Only `configuration.nix` defines the single-valued `flake.nixosConfigurations.x1` output:

```nix
{ inputs, self, ... }:
{
  flake.nixosConfigurations.x1 = inputs.nixpkgs.lib.nixosSystem {
    modules = [ self.modules.nixos.x1 ];
  };

  flake.modules.nixos.x1 = {
    imports = [
      inputs.disko.nixosModules.disko
      inputs.nixos-hardware.nixosModules.lenovo-thinkpad-x1-extreme
    ]
    ++ (with self.modules.nixos; [
      nix
      boot
      networking
      tools
    ]);

    networking.hostName = "x1";
    system.stateVersion = "26.05";
  };
}
```

Naming the configuration `x1` to match `networking.hostName` lets `nh os switch` and `nixos-rebuild` select it automatically without passing `#x1`. There is no hardcoded `system` argument in `nixosSystem`; `hardware.nix` supplies `nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux"`.

### 3. Package files (and hybrids)

Package files live in `nixos/modules/pkgs/` and define `perSystem.packages.<name>` via `pkgs.callPackage`. That exposes each package as a standalone flake output (`packages.x86_64-linux.<name>`) while feature modules install it through `self.packages.${pkgs.stdenv.hostPlatform.system}`.

`nixos/modules/tools.nix` combines both roles in one file: its `perSystem` block imports `inputs.nixpkgs-unstable` with `config.allowUnfree = true` to build `packages.tools`, and its `flake.modules.nixos.tools` block installs `packages.tools` and `packages.crib` on the host. Exposing `tools` as a flake package rather than a NixOS-only list lets `nixos/devenv/.box/flake.nix` install the exact same store path inside agent containers.

Note one subtlety with `perSystem`: the default `pkgs` argument `flake-parts` provides comes from plain `nixpkgs` without `allowUnfree = true`, unlike `pkgs` inside NixOS modules (where `nixos/modules/nix.nix` sets `nixpkgs.config.allowUnfree = true`). Any `perSystem` package that evaluates an unfree `nixpkgs` package must instantiate its own package set with `config.allowUnfree = true`, as `modules/tools.nix` does.

### Architectural invariants worth keeping in mind

- **Every `.nix` file under `modules/` must be a flake-parts module.** Placing a raw NixOS module or bare `callPackage` recipe under `modules/` fails at evaluation because `import-tree` hands every `.nix` file to `flake-parts`. Helper files that are not modules must start with `_` (any path containing `/_` is ignored by `import-tree`).
- **`flake.modules.nixos.<name>` merges; `flake.nixosConfigurations.<name>` does not.** Multiple files can contribute to `x1`'s module, but `nixosConfigurations.x1` is defined once.
- **Merged list order is not a stable priority mechanism.** When sibling features both append to `environment.systemPackages`, NixOS merges the lists and silently ignores colliding subpaths. Avoid installing the same executable from two features or from both stable and unstable `nixpkgs`.

## Pinning inputs with `tack`

Standard Nix flakes declare `inputs` in `flake.nix` and lock them in `flake.lock`. This flake delegates input management to [tack](https://github.com/manic-systems/tack) so pins can track release tags (`v{version}`), preview upstream changes before updating (`tack look`), freeze individual pins in Git (`tack freeze`), undo updates cleanly, and pin non-flake vendor downloads alongside flake inputs.

| Aspect | Native Nix flakes | With `tack` in `nixos/` |
| --- | --- | --- |
| Input declarations | `inputs.<name>.url` in `flake.nix` | `[inputs.<group>.<name>]` in `.tack/pins.toml` (`system`, `apps`, `fast`) |
| Lock file | `flake.lock` | `.tack/pins.lock.json` (`flake.lock` remains empty) |
| Input deduplication | `inputs.<name>.inputs.*.follows` | `[inputs.<group>.<name>.follows]` in `.tack/pins.toml` |
| Release tag tracking | Manual URL edits | `tag = "v{version}"` templates |
| Cadence / preview / hold / undo | Manual diffing and Git | `tack look <group>`, `tack update <group>`, `tack freeze <group>`, `tack undo` |
| Vendor binary downloads | Separate `fetchurl` hashes in `.nix` files | `type = "fixed"` pins locked in `.tack/pins.lock.json` |

### How `flake.nix` bridges `tack` and `flake-parts`

`nixos/flake.nix` stays minimal:

```nix
{
  description = "NixOS machines";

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
}
```

`import ./.tack` runs tack's generated resolver (`.tack/default.nix`) against `.tack/pins.lock.json` and returns an attribute set shaped like standard flake inputs (`outPath`, `rev`, `narHash`, `lastModified`, and each flake's outputs).

The key bridge is patching `self.inputs = pins`. Internally, `flake-parts` derives `inputs'` and the default `perSystem` `pkgs` from `self.inputs`, which Nix normally populates from `flake.lock`. Because `nixos/flake.lock` contains only an empty root node (`{ "nodes": { "root": {} }, "root": "root", "version": 7 }`), leaving `self.inputs` untouched causes `flake-parts` to fail with `The flake does not have a nixpkgs input`. Overriding `self.inputs` restores full `flake-parts` compatibility while keeping every module oblivious to whether pins came from `flake.lock` or `.tack/`.

### Vendor packages: tack `fixed` pins vs `fetchurl`

Not every local package in `nixos/modules/pkgs/` is pinned the same way, and the split is deliberate:

- **Actively released vendor apps use tack `fixed` pins (`helium`, `claude-desktop`, `grok-bot`).** None of these three are Nix flakes — they are single upstream binary artifacts (a `.tar.xz` tarball and two `.deb` archives). Declaring them in `.tack/pins.toml` with `type = "fixed"`, a `tag` pattern, and a `tags_from` release feed lets `tack look` and `tack update` track upstream releases and lock their `sha256` hashes alongside the flake inputs:
  - `helium` reads GitHub's `releases/latest` API (avoiding pre-release git tags) with `unpack = "tarball"`, handing `modules/pkgs/helium.nix` an already extracted source directory as `inputs.helium` and its version as `inputs._meta.helium.version`.
  - `claude-desktop` scans Anthropic's apt `Packages` index with `unpack = "file"`, handing the raw `.deb` to `modules/pkgs/claude-desktop.nix` (which extracts it via `dpkg-deb --fsys-tarfile | tar --no-same-permissions` so the build sandbox does not reject the setuid `chrome-sandbox` binary, and adds QEMU/virtiofsd/OVMF for Cowork).
  - `grok-bot` reads Cursor's JSON update feed, capturing a `{commit}` placeholder in the download path with `unpack = "file"`, handing the `.deb` to `modules/pkgs/grok-bot.nix`.
  - One operational nuance of `fixed` pins: `tack look` checks only the release tag/feed without downloading the file, and `tack update` does not re-download while the tag is unchanged. If a vendor silently replaces an artifact at an unchanged URL, Nix catches it as a hash mismatch only when fetching a fresh store path.
- **Discontinued upstream binaries stay pinned with `fetchurl` (`crib`).** `crib` is discontinued upstream (final release `v0.10.0`). There are no new releases to track, so `nixos/modules/pkgs/crib.nix` is intentionally *not* a tack pin — it keeps its static `version` and SRI `hash` directly in `pkgs.fetchurl`.

## Related documentation

- [NixOS Mental Model](./nixos-mental-model.md) — store paths, generations, the module system, and derivations
- [Development Environments](./dev-environments.md) — why `modules/tools.nix` exports `packages.tools` and how `devenv/.box/flake.nix` consumes `flake.nixpkgs`
- [NixOS Flake Reference](../reference/nixos-flake.md) — complete file tree, module list, and pin table
- [Extend the NixOS Flake](../how-to/extend-nixos-flake.md) — recipes for adding features, hosts, and packages
- [Manage Flake Inputs](../how-to/manage-flake-inputs.md) — workflows for `tack look`, `tack update`, `tack freeze`, and rollbacks
