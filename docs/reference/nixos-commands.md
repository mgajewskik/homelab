# NixOS Commands Reference

Command lookup for validating this repository, operating `x1`, managing `tack` pins, inspecting flake/system state, managing the Nix store, and debugging failures.

On `x1`, `programs.nh.flake` exports `NH_FLAKE=/home/mgajewskik/homelab/nixos`, so `nh os ...` targets the `nixos/` flake without an explicit path. For step-by-step workflows, see [Operate a NixOS Host](../how-to/operate-nixos-host.md), [Manage Flake Inputs](../how-to/manage-flake-inputs.md), [Manage Packages with `nix profile`](../how-to/manage-nix-profile.md), and [Debug NixOS](../how-to/debug-nixos.md). For flake structure and pin specs, see [NixOS Flake Reference](nixos-flake.md).

## Repo Static Checks

Run from the repository root (`~/homelab`):

| Command | Purpose |
|---|---|
| `mise run checks` | Runs `scripts/checks.sh`: Trivy secret scan plus `nix flake check --no-build ./nixos`. |
| `nix --extra-experimental-features 'nix-command flakes' flake check --no-build ./nixos` | Evaluates all flake outputs and derivations without building. Expected warnings: unknown outputs `nixpkgs` and `modules`. |
| `nix run nixpkgs#nixfmt -- <file.nix>` | Formats a Nix file in repository style. |
| `nix-instantiate --parse <file.nix>` | Checks Nix syntax only without evaluating. |

## Host Rebuild and Rollback

Run on `x1`:

| Command | Effect |
|---|---|
| `nh os switch` | Builds `~/homelab/nixos#x1`, prints package diff, registers a Limine boot entry, and activates immediately. |
| `nh os test` | Builds, prints package diff, and activates without adding a boot entry (reverts on reboot). |
| `nh os boot` | Builds, prints package diff, and updates Limine boot default without activating live. |
| `nh os build` | Builds without root or activation and prints package diff. |
| `sudo nixos-rebuild switch --flake ~/homelab/nixos#x1` | Switches directly via `nixos-rebuild-ng` (add `--diff` for package diff). |
| `sudo nixos-rebuild test --flake ~/homelab/nixos#x1` | Activates live without modifying Limine boot entries. |
| `sudo nixos-rebuild boot --flake ~/homelab/nixos#x1` | Updates Limine boot entries without activating live (add `--install-bootloader` to rewrite Limine/EFI files). |
| `sudo nixos-rebuild dry-activate --flake ~/homelab/nixos#x1` | Builds and prints systemd unit changes without activating. |
| `nixos-rebuild dry-build --flake ~/homelab/nixos#x1` | Evaluates and lists store paths to fetch or build. |
| `nixos-rebuild build --flake ~/homelab/nixos#x1` | Builds the system derivation to `./result` without root. |
| `nix store diff-closures /run/current-system ./result` | Diffs closure packages between the active system and `./result`. |
| `nix run nixpkgs#nvd -- diff /run/current-system ./result` | Human-readable version diff via `nvd` (`nvd` is not installed globally on `x1`). |
| `nixos-rebuild list-generations` | Lists system generations and active/booted status. |
| `sudo nixos-rebuild switch --rollback` | Activates the previous generation immediately (does not change Limine's default boot entry). |
| `sudo /nix/var/nix/profiles/system-<N>-link/bin/switch-to-configuration switch` | Activates a specific numbered generation `<N>`. |
| `readlink /run/booted-system/kernel /run/current-system/kernel` | Compares booted and active kernels to check whether a reboot is needed. |

## Flake Inputs (`tack`)

Run inside `~/homelab/nixos` (or pass `TACK_DIR=~/homelab/nixos/.tack`). `nix flake update` has no effect because `nixos/flake.nix` declares no native flake inputs.

| Command | Purpose |
|---|---|
| `tack look` | Checks all pins for upstream updates without writing files (`-v` lists commits; pass `<pin>` to scope). |
| `tack update` | Updates all unfrozen pins in `.tack/pins.lock.json`. |
| `tack update <pin>` | Updates one named pin (moves it even if frozen). |
| `tack update --exclude <pin>` | Updates all unfrozen pins except `<pin>`. |
| `tack tree` | Lists every pin, its locked inputs, and `follows` overrides. |
| `tack dedup` | Reports duplicate transitive inputs across pins. |
| `tack freeze <pin>` / `tack unfreeze <pin>` | Holds or releases a pin in `.tack/pins.toml`. |
| `tack add <name> <url> [--follows nixpkgs]` | Adds a pin (`--fetch` for non-flake sources, `--fixed` for single-file downloads). |
| `tack rm <name>` | Removes a pin from `.tack/pins.toml` and `.tack/pins.lock.json`. |
| `tack undo` / `tack redo` | Reverts or reapplies the last `tack` edit (`tack undo --list` prints local history). |
| `tack init --resolver` | Refreshes `.tack/default.nix` when `tack` reports an outdated resolver. |
| `git diff .tack/pins.lock.json` | Inspects locked revision and version changes before switching. |
| `git checkout -- .tack/` | Restores tracked `.tack/` files from Git. |

## Inspecting Config and Flake

| Command | Purpose |
|---|---|
| `nix flake show ~/homelab/nixos` | Prints top-level flake outputs (`modules`, `nixosConfigurations`, `nixpkgs`, `packages`). |
| `nix eval ~/homelab/nixos#nixosConfigurations.x1.config.<option>` | Evaluates a single NixOS option (add `--raw` for unquoted strings or `--json` for JSON). |
| `nix eval --json ~/homelab/nixos#modules.nixos --apply builtins.attrNames` | Lists all NixOS modules published on the `flake-parts` shelf. |
| `nix eval --json ~/homelab/nixos#packages.x86_64-linux.tools --apply 't: map (p: p.name) t.paths'` | Lists every package and version inside `packages.tools`. |
| `nix eval ~/homelab/nixos#nixosConfigurations.x1.options.<option>.definitionsWithLocations --apply 'map (d: d.file)'` | Shows which files define a NixOS option. |
| `nixos-option --flake ~/homelab/nixos#x1 <option>` | Prints an option's value, default, type, description, and defining/declaring files. |
| `nixos-rebuild repl --flake ~/homelab/nixos#x1` | Opens a REPL with `config`, `options`, `pkgs`, and `lib` in scope. |
| `nix repl` then `:lf ~/homelab/nixos` | Loads the flake directly in the Nix REPL. |

## Packages, Store, and Garbage Collection

| Command | Purpose |
|---|---|
| `nix search nixpkgs <query>` | Searches packages in the pinned `nixpkgs`. |
| `nix eval --raw nixpkgs#<pkg>.version` | Prints a package's version from pinned `nixpkgs`. |
| `nix shell nixpkgs#<pkg>` | Opens a subshell with `<pkg>` on `PATH` (`-c <cmd>` runs one command and exits). |
| `nix run nixpkgs#<pkg> -- <args>` | Runs a package's default executable without installing it. |
| `nix build ~/homelab/nixos#<pkg>` | Builds one local flake package (`crib`, `grok-bot`, `helium`, `tools`) into `./result`. |
| `nh clean all --keep 10 --keep-since 14d --keep-one` | Prunes old generations and runs store GC using the same policy as `nh-clean.timer` (add `--dry` to preview). |
| `systemctl list-timers nh-clean.timer` | Inspects schedule and last run of the weekly automatic `nh` cleanup timer. |
| `nix-store --query --requisites /run/current-system` | Lists all store paths in the active system closure (`-qR`). |
| `nix-store --query --referrers <store-path>` | Lists store paths that reference `<store-path>`. |
| `nix-store --gc --print-roots \| grep -v proc` | Lists active GC roots (profiles, `result` symlinks, `.direnv`). |
| `nix path-info -Sh /run/current-system` | Prints total closure size of the active system. |
| `nix why-depends /run/current-system nixpkgs#<pkg>` | Prints dependency chain pulling `<pkg>` into the active system. |
| `sudo nix-store --optimise` | Hard-links identical files already present in `/nix/store`. |

## User Profiles (`nix profile`)

Requires Nix `2.30+` for `add` (`install` is kept as an alias); pass `--profile <path>` on any subcommand to target a non-default profile. On hosts without `nix-command flakes` in `nix.conf`, prepend `--extra-experimental-features 'nix-command flakes'`.

| Command | Purpose |
|---|---|
| `nix profile add nixpkgs#<pkg>` | Adds `<pkg>` to `~/.nix-profile` (on `x1`, resolves `nixpkgs` via `/etc/nix/registry.json` to pinned `nixos-26.05`). Add `--priority <N>` (default `5`, lower wins) to resolve file collisions. |
| `nix profile add github:NixOS/nixpkgs/nixos-unstable#<pkg>` | Adds `<pkg>` tracking upstream `nixos-unstable` independently of host pins. |
| `NIXPKGS_ALLOW_UNFREE=1 nix profile add --impure nixpkgs#<pkg>` | Adds an unfree package (pure flake evaluation ignores `nixpkgs.config.allowUnfree`). |
| `nix profile list` | Lists installed packages with their `Name`, original/locked flake URLs, and store paths (add `--json` for machine-readable output including priorities). |
| `nix profile upgrade <name>` / `--all` / `--regex <re>` | Upgrades unlocked profile entries to their latest flake version (add `--dry-run` to preview; pass `NIXPKGS_ALLOW_UNFREE=1 ... --impure` for unfree packages). |
| `nix profile remove <name>` / `--all` / `--regex <re>` | Removes matching entries (or a store path) from the profile. |
| `nix profile history` | Shows top-level package additions, removals, and upgrades per profile generation. |
| `nix profile diff-closures` | Shows full dependency closure diffs between profile generations (also works on system profiles via `--profile /nix/var/nix/profiles/system`). |
| `nix profile rollback [--to <version>]` | Switches the profile to the previous generation or `<version>` (add `--dry-run` to preview). |
| `nix profile wipe-history [--older-than <N>d]` | Deletes non-current profile generations (add `--dry-run` to preview). |

## Debugging and Services

| Command | Purpose |
|---|---|
| `<command> --show-trace` | Appends the full evaluation trace to any `nix`, `nixos-rebuild`, or `nh` failure (add `-L` for build logs). |
| `nix log /nix/store/<hash>-<name>.drv` | Prints the build log for a derivation. |
| `nix derivation show /nix/store/<hash>-<name>.drv` | Prints a derivation's inputs, builder, environment, and source revisions as JSON. |
| `nix why-depends --derivation <target.drv> <dep.drv>` | Prints the build-time dependency chain pulling `<dep.drv>` into `<target.drv>`. |
| `nix build --dry-run ~/homelab/nixos#<pkg>` | Lists derivations that would build locally vs paths fetched from caches for one package. |
| `systemctl --failed` | Lists failed system units (pass `--user` for user units). |
| `journalctl -u <unit> -b` | Shows logs for a system unit since current boot (pass `--user` for user units). |
| `systemctl cat <unit>` | Prints the effective unit file and drop-ins (pass `--user` for user units). |
| `readlink -f /etc/<file>` | Resolves a managed `/etc` file to its `/nix/store` path. |
| `readlink -f "$(command -v <cmd>)"` | Resolves a command on `PATH` to its `/nix/store` path. |
| `which -a <cmd>` | Lists every matching binary in `PATH` order. |
