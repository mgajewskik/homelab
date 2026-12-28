# NixOS Mental Model

NixOS treats an entire operating system as the output of a build. Instead of mutating files in place under `/usr` and `/etc`, you declare what the machine should be in Nix files, Nix builds every package, configuration file, and systemd unit into a read-only store under `/nix/store`, and activation switches the running system to point at the result.

On `x1`, that declaration lives in `nixos/` (cloned at `~/homelab/nixos` on the host). For the concrete module inventory and pinned inputs, see [the NixOS flake reference](../reference/nixos-flake.md); for day-to-day commands and rebuild procedures, see [Operate a NixOS Host](../how-to/operate-nixos-host.md).

## Arch vs NixOS: mutable tree vs immutable store

On an imperative distribution like Arch, `pacman` unpacks files into shared global directories. Every package shares one `/usr`, so only one version of a library or binary exists at a time and an upgrade overwrites what was there before.

```text
Arch: one shared mutable tree

  pacman -S ripgrep
        |
        v
  /usr/bin/rg          <- overwritten on every upgrade
  /usr/lib/libpcre2.so <- shared by every program that links it
  /etc/...             <- edited by both packages and the operator
```

State accumulates in place. Undoing a bad upgrade means downgrading packages or rolling back a filesystem snapshot of `/`.

Nix takes a different approach in three steps:

1. **Isolated store paths.** Every package lands in its own read-only directory under `/nix/store/<hash>-<name>-<version>`. The hash captures everything that went into the build: sources, dependencies, build script, and flags. Each binary records the exact store paths of the libraries it links against, so multiple versions coexist without colliding.

```text
NixOS, step 1: the store

  /nix/store/
    a1b2...-ripgrep-15.1.0/bin/rg
    c3d4...-pcre2-10.44/lib/libpcre2-8.so
    e5f6...-ripgrep-15.2.0/bin/rg       <- side by side, read-only
```

2. **A system generation is also a store path.** NixOS builds one directory — the *toplevel* — that ties together the kernel, initrd, generated `/etc`, systemd units, activation script, and a merged `sw/bin/` of every installed package.

```text
NixOS, step 2: a generation is one store path

  /nix/store/
    a1b2...-ripgrep-15.1.0/
    c3d4...-pcre2-10.44/
    9z8y...-nixos-system-x1-26.05.../   <- one complete generation
        kernel  initrd  etc/  sw/bin/rg -> a1b2...  systemd/  activate
```

3. **Switching moves symlinks.** Generations are numbered profile symlinks under `/nix/var/nix/profiles/`. Switching updates `/run/current-system` to the new generation and runs its activation script, which re-links `/etc`, reloads systemd, and restarts changed system units. Limine receives one boot menu entry per generation (capped at `boot.loader.limine.maxGenerations = 10` in `nixos/modules/boot.nix`).

```text
NixOS, step 3: generations and switching

  /nix/var/nix/profiles/
    system-11-link -> /nix/store/7k...-nixos-system-x1-...   (previous)
    system-12-link -> /nix/store/9z...-nixos-system-x1-...   (current)
    system         -> system-12-link

  /run/current-system -> generation 12   (what is active now)
  /run/booted-system  -> generation 12   (what the kernel booted)

  Limine menu:  Generation 12 (default)
                Generation 11
                ...up to 10 entries (maxGenerations = 10)
```

Old generations stay intact until garbage collection removes them. On `x1`, `programs.nh.clean` (in `nixos/modules/nix.nix`) runs weekly with `--keep 10 --keep-since 14d --keep-one`, aligning store retention with Limine's 10-entry boot window.

### What rollbacks do and do not cover

A generation captures software and generated system configuration. It does **not** capture mutable host state:

- `/home` (user files, dotfiles, Podman data, Syncthing data — covered on `x1` by manual Snapper snapshots of `@home` into `/home/.snapshots`, not by NixOS generations)
- `/var/lib` (Bluetooth pairings, CUPS printer state, saved `iwd` Wi-Fi networks, service databases, and `/var/lib/nixos` UID/GID allocations)
- `/etc/shadow` (local passwords) and `/etc/ssh/ssh_host_*` (host SSH keys)
- `/var/log/journal` (systemd logs)

There is also a deliberate boundary between NixOS and dotfiles: `x1` does not use `home-manager`. The `nixos/` flake owns the OS, kernel, boot, disks, system services, `/etc`, and global packages; `chezmoi` owns everything inside `~`. That keeps the same dotfiles portable across NixOS, other Linux hosts, and containers.

## The four-stage pipeline: from flake to running system

Rebuilding `x1` passes through four distinct stages. Knowing which stage failed immediately tells you whether the running system was touched and where to look (see [Debug NixOS](../how-to/debug-nixos.md) for diagnosis workflows).

### Stage 1: Inputs (`.tack/`)

```text
  nixos/.tack/pins.toml        declares 14 pins across 3 groups (system, apps, fast):
                                 11 flake inputs (nixpkgs, nixpkgs-unstable,
                                   flake-parts, import-tree, luciole,
                                   nixos-hardware, disko, rex, voxtype, vortix,
                                   tack)
                                 3 fixed vendor pins (helium, claude-desktop,
                                   grok-bot)
  nixos/.tack/pins.lock.json   locks each pin to an exact commit/hash or version/sha256
  nixos/.tack/default.nix      resolver imported by flake.nix
```

`nixos/flake.nix` declares no native flake `inputs`, and `nixos/flake.lock` stays empty. Instead, `flake.nix` imports `./.tack`, which reads `.tack/pins.lock.json` and exposes all 14 pins. Until `tack update` rewrites `.tack/pins.lock.json`, every rebuild evaluates the exact same upstream revisions and vendor artifacts. See [Dendritic Flake Architecture](./dendritic-flake-architecture.md) for how `tack` and `flake-parts` connect, and [Manage Flake Inputs](../how-to/manage-flake-inputs.md) for updating pins.

### Stage 2: Evaluation

```text
  flake.nix  ->  flake-parts.lib.mkFlake (import-tree ./modules)
        |
        v
  flake.modules.nixos.<feature>   (feature modules)
  flake.modules.nixos.x1          (host module: imports features + disko + nixos-hardware)
  flake.nixosConfigurations.x1    (nixpkgs.lib.nixosSystem)
        |  merged with ~2000 NixOS modules from nixpkgs
        v
  config                          (one attribute set: every option's final value)
        |
        v
  config.system.build.toplevel    (the derivation recipe for the whole system)
```

Evaluation only computes. Syntax mistakes, unknown options, conflicting definitions, infinite recursion, and untracked Git files fail here before anything is downloaded or built and before the running system is touched.

### Stage 3: Build

```text
  toplevel derivation
     |  needs thousands of store paths
     +-- already in /nix/store?           -> skip
     +-- on cache.nixos.org (same hash)?  -> download (almost everything)
     +-- neither                          -> build locally (wrappers, generated configs)
     v
  /nix/store/...-nixos-system-x1-...
```

Because a store path's hash is derived from its full build recipe, binary caches can answer by hash alone whether an exact prebuilt artifact already exists. Hash mismatches and compiler failures happen here; the running system is still untouched.

### Stage 4: Activation

```text
  new toplevel
     +-- profile:     /nix/var/nix/profiles/system-N-link -> new toplevel
     +-- bootloader:  Limine copies kernel+initrd to /boot/limine, rewrites limine.conf
     +-- activate:    /run/current-system -> new toplevel
                      /etc/static -> new /etc tree
                      users/groups updated, systemd reloaded, changed units restarted
```

Only Stage 4 mutates the live system. `switch` performs all three actions, `boot` writes the profile and bootloader entry without touching running services (taking effect on reboot), and `test` activates immediately without creating a boot entry (so a reboot returns to the previous default). Activation does not restart user services (`systemd --user`) or swap the running kernel.

| Failure stage | Typical cause | Live system changed? |
| --- | --- | --- |
| 1–2 (Inputs / Evaluation) | Unknown option, type error, conflict, untracked new file in Git | No |
| 3 (Build) | Fixed-output hash mismatch, local compile failure | No |
| 4 (Activation) | A systemd unit fails to start or reload | Yes (new generation is active) |
| Post-reboot | Bad kernel, initrd, or display configuration | Yes (pick an older generation in Limine) |

## How paths resolve — and why `nix-ld`, `envfs`, and `buildFHSEnv` exist

NixOS does not populate `/usr/bin` or `/usr/lib`. Understanding how lookups resolve explains both why NixOS stays reproducible and why generic Linux binaries need compatibility layers.

### Commands on `PATH`

NixOS merges every package in `environment.systemPackages` (including the `tools` bundle on `x1`) into a single symlink tree and exposes its `bin/` directory on `PATH`:

```text
  rg
   |  PATH includes ~/.local/bin : ... : /run/wrappers/bin : /run/current-system/sw/bin
   v
  /run/current-system/sw/bin/rg
   |  /run/current-system -> /nix/store/...-nixos-system-x1-.../
   |  sw                  -> /nix/store/...-system-path
   v
  /nix/store/a1b2...-ripgrep-.../bin/rg
```

Setuid binaries (`sudo`, `ping`, `fusermount`) cannot live inside the read-only, non-setuid store, so NixOS generates lightweight wrappers under `/run/wrappers/bin` ahead of `/run/current-system/sw/bin`. Project-local tool directories (such as a project's `mise.toml` or a Nix devShell) prepend earlier entries onto `PATH` when active.

### Configuration files in `/etc`

Most files in `/etc` are double symlinks into the store:

```text
  /etc/tlp.conf
    -> /etc/static/tlp.conf
    -> /nix/store/...-etc/etc/tlp.conf
    -> /nix/store/...-etc-tlp.conf   (rendered from services.tlp.settings)
```

Switching generations swaps `/etc/static` atomically. Files that must have specific permissions or be rejected if symlinked are copied rather than linked, though their source content still lives in the world-readable store. That is why secrets never belong directly in Nix expressions.

### Running unpatched Linux binaries

A prebuilt binary downloaded from upstream — a project-local `mise` tool, a Mason language server, or a vendor desktop app — expects the Linux Filesystem Hierarchy Standard (FHS): dynamic loader `/lib64/ld-linux-x86-64.so.2`, shared libraries under `/usr/lib`, and interpreters like `/bin/bash` or `/usr/bin/env`. Stock NixOS omits `/usr/lib` and places a stub at `/lib64/ld-linux-x86-64.so.2` that fails with *Could not start dynamically linked executable*.

This flake uses three distinct mechanisms, each for a different scope:

- **`programs.nix-ld` (`nixos/modules/cli.nix`) — global, lightweight dynamic loader.** Replaces the stub at `/lib64/ld-linux-x86-64.so.2` with `nix-ld`, which reads `NIX_LD` (the real glibc dynamic linker) and `NIX_LD_LIBRARY_PATH` (`/run/current-system/sw/share/nix-ld/lib`) to satisfy common shared libraries (`zlib`, `libstdc++`, `openssl`, `curl`, etc.). It handles most CLI binaries and language servers; extra libraries can be added to `programs.nix-ld.libraries` when a binary needs them.
- **`services.envfs` (`nixos/modules/cli.nix`) — executable path virtualization.** Mounts a FUSE filesystem on `/bin` and `/usr/bin` that resolves paths like `/bin/bash` or `/usr/bin/python3` to whatever executable is currently on the calling process's `PATH`. Scripts with hardcoded shebangs and Makefiles keep working. `envfs` covers executables only; `/usr/lib` and `/usr/share` remain absent.
- **`buildFHSEnv` (`nixos/modules/pkgs/{helium,claude-desktop,grok-bot}.nix`) — per-app FHS sandbox.** Launches a single prebuilt GUI application (Electron or Chromium) inside a `bubblewrap` namespace with a private, complete `/usr` and `/lib` assembled from `nixpkgs`. Where `nix-ld` is global and minimal, `buildFHSEnv` is isolated per app and provides full graphical and desktop library trees without polluting the host.

## The module system

A NixOS module declares options, sets option values, or both. During evaluation, the module system gathers every imported module — your feature modules, `disko`, `nixos-hardware`, and roughly 2,000 upstream `nixpkgs` modules — merges every definition for each option according to its type, and produces the final `config` attribute set. Modules read that merged `config` lazily to generate `/etc` files, systemd units, and activation scripts.

### Declaring vs setting

Upstream `nixpkgs` declares an option's name, type, and default, and defines what it generates when enabled (simplified from `nixpkgs`'s TLP module):

```nix
{ config, lib, pkgs, ... }:
let
  cfg = config.services.tlp;
in
{
  options.services.tlp = {
    enable = lib.mkEnableOption "TLP";
    settings = lib.mkOption {
      type = with lib.types; attrsOf (oneOf [ bool int float str (listOf str) ]);
      default = { };
    };
  };

  config = lib.mkIf cfg.enable {
    environment.etc."tlp.conf".text = mkTlpConfig cfg.settings;
  };
}
```

Your feature file (`nixos/modules/laptop.nix`) only sets values:

```nix
{
  flake.modules.nixos.laptop = {
    services.tlp = {
      enable = true;
      settings = {
        START_CHARGE_THRESH_BAT0 = 55;
        STOP_CHARGE_THRESH_BAT0 = 60;
        USB_EXCLUDE_BTUSB = 1;
      };
    };
  };
}
```

Because the inner NixOS module has no explicit `options` or `config` key, NixOS treats its entire attribute set as `config`. When evaluated, every module's definitions for `services.tlp.settings` merge key by key into `config.services.tlp.settings`, the TLP module renders `/nix/store/...-etc-tlp.conf`, activation links it to `/etc/tlp.conf`, and `tlp.service`'s `restartTriggers` ensure `switch` restarts TLP whenever that file changes.

### Merging and priorities

An option's **type** decides how multiple definitions combine:

- `listOf` concatenates lists (for example `environment.systemPackages` across `cli`, `apps`, and `tools`).
- `attrsOf` and submodules merge recursively per key (for example `services.tlp.settings`, `systemd.network.networks`, `environment.etc`).
- `lines` joins strings with newlines (for example `networking.firewall.extraInputRules`).
- Scalar types (`bool`, `str`, `int`, `enum`) accept identical values from multiple modules, but raise a conflict error if two modules assign different values at the same priority.

When definitions compete, **priority** picks the winner — lower numbers win and higher numbers are discarded:

- `lib.mkForce` (**50**) overrides an explicit module setting (useful when one host must differ from a shared feature).
- Plain assignment (**100**) is everything you write normally in your modules.
- `lib.mkDefault` (**1000**) is used by hardware profiles and presets so your plain settings override them cleanly.
- Option `default` (**1500**) applies only when nothing else sets the option.

Two structural helpers appear across modules: `lib.mkIf cond { ... }` applies a block conditionally without causing infinite recursion on module structure, and `lib.mkMerge [ a b ]` combines multiple definition sets inside one module. Note that `imports` itself can never depend on `config` — NixOS must know the full list of modules before it can evaluate `config`.

### What `nixos-hardware` contributes

`inputs.nixos-hardware.nixosModules.lenovo-thinkpad-x1-extreme` (imported in `nixos/modules/hosts/x1/configuration.nix`) is a tree of small modules for the Gen 1 ThinkPad X1 Extreme. Almost everything it sets uses `lib.mkDefault`, so host and feature settings win cleanly:

```text
lenovo/thinkpad/x1-extreme
├── lenovo/thinkpad         trackpoint and wheel emulation
│   └── common/pc/laptop    services.tlp.enable = mkDefault true
├── common/cpu/intel        Intel CPU microcode updates
│   └── common/gpu/intel    declares hardware.intelgpu.* options,
│                           adds i915 to initrd, enables VA-API/OpenCL runtimes
└── common/pc/ssd           services.fstrim.enable = mkDefault true (weekly TRIM)
```

That is why `hardware.intelgpu.computeRuntime = "legacy";` works in `configuration.nix`: the option is declared by `nixos-hardware`, not by `nixpkgs`.

## Packages, derivations, and closures

A **derivation** is a build recipe describing the builder, inputs, environment variables, and build phases (`unpack`, `patch`, `configure`, `build`, `check`, `install`, `fixup`). Building a derivation produces one or more store paths.

### Input-addressed hashes and fixed-output derivations

For normal derivations, the store path hash is computed recursively from every input store path and the build script itself. That gives three guarantees:

- Binary caches can serve exact prebuilt outputs by path hash alone.
- Generations never overwrite one another, making rollback cheap.
- Multiple versions of a package or library can coexist peacefully.

The trade-off is rebuild propagation: changing a low-level dependency like `glibc` changes the hash of everything built on top of it.

Network downloads work differently because normal builds run inside a network-isolated sandbox. A **fixed-output derivation** (such as `fetchurl` in `nixos/modules/pkgs/crib.nix`, or a `tack` `fixed` pin) declares the expected content hash up front. Nix allows network access during that fetch and verifies the output against the declared hash; a mismatch aborts the build before anything downstream runs.

### Reading a local package: `modules/pkgs/helium.nix`

`nixos/modules/pkgs/helium.nix` illustrates how derivations compose on `x1`:

```nix
{ inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.helium = pkgs.callPackage (
        {
          stdenvNoCC,
          buildFHSEnv,
          appimageTools,
        }:
        let
          inherit (inputs._meta.helium) version;

          unpacked = stdenvNoCC.mkDerivation {
            pname = "helium-unpacked";
            inherit version;
            src = inputs.helium;
            dontFixup = true;
            installPhase = "cp -a . $out";
          };
        in
        buildFHSEnv (
          appimageTools.defaultFhsEnvArgs
          // {
            pname = "helium";
            inherit version;
            executableName = "helium-browser";
            runScript = "${unpacked}/helium-wrapper";
            extraInstallCommands = ''
              mkdir -p $out/share/applications $out/share/icons/hicolor/256x256/apps
              sed 's/^Exec=helium/Exec=helium-browser/' ${unpacked}/helium.desktop > $out/share/applications/helium.desktop
              cp ${unpacked}/product_logo_256.png $out/share/icons/hicolor/256x256/apps/helium.png
            '';
          }
        )
      ) { };
    };
}
```

Three derivations chain together here:

1. `inputs.helium` is a `tack` `fixed` pin (`unpack = "tarball"`) that fetches and extracts the release tarball and records its version in `inputs._meta.helium.version`.
2. `unpacked` copies the extracted vendor files into the store with `stdenvNoCC` (no C compiler needed) and `dontFixup = true` (skipping `patchelf` and stripping because the binaries will run unchanged inside the FHS sandbox).
3. `buildFHSEnv` creates the `helium-browser` launcher inside a `bubblewrap` FHS environment built from `appimageTools.defaultFhsEnvArgs`, and installs the `.desktop` entry and icon.

`pkgs.callPackage` inspects the inner function's parameter names (`stdenvNoCC`, `buildFHSEnv`, `appimageTools`) and supplies matching attributes from `pkgs` automatically.

### `override` vs `overrideAttrs`

Customizing an existing `nixpkgs` package depends on *what* you want to change:

- **`pkg.override { ... }`** changes the *function arguments* passed by `callPackage` — dependencies or feature flags (for example, `pkgs.git.override { guiSupport = true; }`).
- **`pkg.overrideAttrs (old: { ... })`** changes the *attributes passed to `mkDerivation`* — `src`, `version`, `patches`, or build phases.

Overriding a package directly changes only that reference; applying a change across the whole package set requires a `nixpkgs.overlays` entry.

### Closures and garbage collection

After building a derivation, Nix scans its output files for store path hashes. Every hash found becomes a runtime reference. The **closure** of a path is the path plus everything it references transitively. Because string interpolation (`"${unpacked}/helium-wrapper"`) embeds the exact store path of `unpacked` into the launcher script, Nix discovers the dependency automatically and keeps `unpacked` alive as long as the launcher is reachable from a GC root (a system generation, a `./result` symlink, or a cached devShell).

Deleting a package from `environment.systemPackages` does not immediately reclaim disk space: older generations still reference it. Space is freed only when those old generations expire or are deleted and garbage collection runs.

## What to unlearn from Arch

Most early friction on NixOS comes from muscle memory built on mutable distributions:

| Arch habit | NixOS mental model on `x1` | Why |
| --- | --- | --- |
| `pacman -S foo` | Declare `foo` in a feature module and rebuild, or use `nix shell` for one-offs | Installed software is an output of the configuration, not imperative state. |
| `pacman -Syu` | Two steps: update pins (`tack update`), then rebuild and switch | Updating pins only edits `.tack/pins.lock.json`; the live system stays untouched until activation. |
| Edit `/etc/foo.conf` | Set the NixOS option (or `environment.etc`) and rebuild | `/etc` links into the read-only store and is regenerated on every switch. |
| `systemctl enable foo` | Set `services.foo.enable = true;` | `/etc/systemd/system` is generated by the build. User units under `~/.config/systemd/user` remain mutable. |
| Root snapshots (`snap-pac` / Timeshift) before upgrades | Boot or switch to an older generation | The flake and lock reproduce the root system; only `/home` and `/var/lib` hold unique data. |
| Edit `/etc/fstab` | Edit `modules/hosts/x1/disko.nix` or `fileSystems.*` | `disko` generates mount and LUKS definitions from the declarative disk layout. |
| AUR | Search `nixpkgs` first; wrap vendor binaries under `modules/pkgs/` | A package is a reproducible Nix expression rather than a host-mutating build script. |
| Wiki first | Options and source first (`man configuration.nix`, `nixos-rebuild repl`, pinned `nixpkgs`) | Options match your exact pinned revision; wiki pages can lag releases. |

## Related documentation

- [Dendritic Flake Architecture](./dendritic-flake-architecture.md) — how `flake-parts`, `import-tree`, and `tack` structure `nixos/`
- [Development Environments](./dev-environments.md) — how host tools, `mise`, `devenv`, devcontainers, and NixOS agent containers fit together
- [Nix Language Tutorial](../tutorials/nix-language.md) and [Nix Language Reference](../reference/nix-language.md) — syntax and semantics of the Nix language
- [NixOS Flake Reference](../reference/nixos-flake.md) — full directory layout, feature modules, and pinned inputs
- [Operate a NixOS Host](../how-to/operate-nixos-host.md) — rebuilding, rolling back, and garbage collection procedures
- [Debug NixOS](../how-to/debug-nixos.md) — diagnosing evaluation, build, activation, and boot failures
