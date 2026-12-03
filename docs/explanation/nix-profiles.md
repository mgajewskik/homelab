# Nix Profiles

A Nix profile is a versioned symlink tree pointing to packages in `/nix/store`. NixOS already uses a system profile (`/nix/var/nix/profiles/system`) for every host rebuild, and Nix also lets each user maintain an **imperative per-user profile** (`nix profile`) to add, upgrade, remove, and roll back packages without editing the flake or running `nixos-rebuild`.

For step-by-step commands, see [Manage packages with nix profile](../how-to/manage-nix-profile.md). For command syntax, see [NixOS commands reference](../reference/nixos-commands.md#user-profiles-nix-profile). For how `x1` layers global CLI tools and project environments today, see [Development environments](./dev-environments.md).

## What a profile is and how it works

Packages in `/nix/store/<hash>-<name>-<version>` cannot be put on `PATH` one by one without managing hundreds of entries. A profile solves that by building a union directory of symlinks inside the store (`bin/`, `share/applications/`, `share/icons/`, `share/man/`, etc.) and pointing a numbered generation link at it.

For a regular user on Nix 2.24+ (`x1` runs Nix `2.34.9` via `nixos-26.05`), the default user profile uses a three-hop symlink chain:

```text
  ~/.nix-profile                                    (or $XDG_STATE_HOME/nix/profile if
        |                                            use-xdg-base-directories = true)
        v
  ~/.local/state/nix/profiles/profile               ($XDG_STATE_HOME/nix/profiles/profile)
        |
        v
  ~/.local/state/nix/profiles/profile-7-link        (numbered generation — GC root)
        |
        v
  /nix/store/<hash>-profile/
        ├── bin/hello -> /nix/store/...-hello-.../bin/hello
        ├── share/applications/foo.desktop -> /nix/store/...-foo-.../share/applications/foo.desktop
        └── manifest.json                           (installed elements, URLs, priorities)
```

For `root`, profiles live under `$NIX_STATE_DIR/profiles/per-user/root/profile` (`/nix/var/nix/profiles/per-user/root/profile`).

Every `nix profile add`, `remove`, or `upgrade` builds a **new** profile derivation in `/nix/store`, creates `profile-(N+1)-link`, and atomically flips the `profile` symlink. Because earlier `profile-N-link` entries remain intact, `nix profile rollback` simply moves the `profile` symlink back to a previous generation without rebuilding or touching the OS generation.

### `nix profile` vs legacy `nix-env`

Both tools operate on the same profile symlink chain, but they store metadata in incompatible formats inside the profile store path:

- **`nix profile`** (modern flake-oriented CLI, marked experimental) records installed flake references, store paths, and priorities in **`manifest.json`**. Since Nix `2.30.0`, `nix profile add` is the primary verb (`nix profile install` remains a compatibility alias).
- **`nix-env`** (legacy channel-oriented CLI) writes **`manifest.nix`**.

Once `nix profile` manages your user profile, `nix-env` refuses to touch it (`profile '...' is incompatible with 'nix-env'`). That incompatibility is scoped to the individual profile: system profile operations such as `sudo nix-env -p /nix/var/nix/profiles/system --list-generations` remain unaffected because `/nix/var/nix/profiles/system` is a separate profile.

### Collisions and priorities

Inside a single profile, every element gets a numeric priority (default `5`; **lower numbers win**). If two packages provide the same relative path (such as `bin/foo`) at equal priority, `nix profile add` refuses the conflict until you pass `--priority` (for example, `4` to prefer the new package or `6` to keep the existing one).

Across **different** profiles, there is no collision error — lookup order is decided purely by `PATH` and `XDG_DATA_DIRS`.

## How `x1` integrates user profiles

On `x1` (`nixos-26.05`), NixOS wires the default user profile into both shells and graphical sessions automatically. No extra NixOS module changes are required to start using the default profile:

1. **CLI features already enabled.** `nixos/modules/nix.nix` sets `nix.settings.experimental-features = [ "nix-command" "flakes" ]`. `use-xdg-base-directories` is left at its default (`false`), so `~/.nix-profile` is the active link.
2. **Profile search order (`environment.profiles`).** NixOS 26.05 constructs `environment.profiles` in this precedence order:

   ```text
   1. $HOME/.nix-profile                    <- imperative nix profile (default)
   2. ${XDG_STATE_HOME}/nix/profile         <- imperative nix profile (if XDG mode enabled)
   3. $HOME/.local/state/nix/profile        <- fallback XDG path
   4. /etc/profiles/per-user/$USER          <- declarative users.users.<name>.packages
   5. /nix/var/nix/profiles/default         <- shared multi-user default profile
   6. /run/current-system/sw                <- declarative environment.systemPackages
   ```

   NixOS expands `environment.profileRelativeSessionVariables` across that list into `/etc/pam/environment`, `/etc/environment.d/50-systemd-path.conf`, and `/etc/set-environment`:
   - **`PATH`** puts `/run/wrappers/bin` (setuid wrappers like `sudo`) first, followed by each profile's `/bin`. A binary added via `nix profile` therefore **silently shadows** the same binary in `/run/current-system/sw/bin` (such as tools from `nixos/modules/tools.nix` or `modules/cli.nix`).
   - **`XDG_DATA_DIRS`** includes each profile's `/share`, so `.desktop` files, icons, and MIME metadata under `~/.nix-profile/share` are exposed to Wayland sessions and launchers such as `vicinae` (`nixos/modules/desktop.nix`). If `~/.nix-profile` did not exist when your graphical session started, or if a launcher caches entries, restart the launcher or re-login so it picks up the directory.
   - **Custom profiles (`--profile <path>`)** are *not* in `environment.profiles`. A custom profile's `bin/` and `share/` stay invisible to your shell and launcher unless you add the path yourself.

3. **Flake registry resolution and upgrades.** Because `x1` is built via `inputs.nixpkgs.lib.nixosSystem`, NixOS enables `nixpkgs.flake.setFlakeRegistry` by default and writes `/etc/nix/registry.json` pointing `nixpkgs` at `x1`'s pinned `nixos-26.05` store path. That changes how `nix profile add` and `nix profile upgrade` behave depending on the flake reference you choose:
   - **`nixpkgs#<pkg>`** resolves through `/etc/nix/registry.json` to `x1`'s pinned `nixos-26.05` revision — no extra `nixpkgs` download and a fast binary-cache hit. Because `manifest.json` records the unlocked original URL `flake:nixpkgs`, running `nix profile upgrade` after `tack update nixpkgs && nh os switch` advances the package to match the host's new pin.
   - **`github:NixOS/nixpkgs/nixos-unstable#<pkg>`** tracks upstream `nixos-unstable` independently of `x1`'s `.tack/` pins; `nix profile upgrade` fetches the latest upstream commit.
   - **`~/homelab/nixos#<pkg>`** installs any package exported by this repo's flake (`helium`, `claude-desktop`, `grok-bot`, `crib`, `tools`) using `.tack/pins.lock.json`.
   - **Pinned commits** (such as `github:NixOS/nixpkgs/<rev>#<pkg>`) stay frozen forever; `nix profile upgrade` skips them because a locked commit has no newer version.

4. **Unfree packages.** `nixpkgs.config.allowUnfree = true` in `nixos/modules/nix.nix` configures NixOS evaluation only. Pure flake evaluations used by `nix profile` ignore `/etc/nix/nixpkgs-config.nix` and `~/.config/nixpkgs/config.nix`, so installing or upgrading an unfree package from `nixpkgs` requires `NIXPKGS_ALLOW_UNFREE=1` with `--impure` on each invocation.

5. **Garbage collection.** Every `profile-N-link` is a Nix GC root. Removing a package creates a new generation without freeing disk space until older generations are pruned and store GC runs. On `x1`, the weekly `nh-clean.timer` (`programs.nh.clean` running `nh clean all --keep 10 --keep-since 14d --keep-one` in `nixos/modules/nix.nix`) prunes old generations across both system and user profiles while preserving active generations.

## Where `nix profile` fits in this homelab

There are four distinct ways to put software on a NixOS host here (five counting Home Manager, which `x1` deliberately omits so `chezmoi` keeps dotfiles portable across NixOS and non-NixOS hosts — see [NixOS mental model](./nixos-mental-model.md#what-rollbacks-do-and-do-not-cover)):

| Mechanism | Scope | State model | Rebuild needed? | Status in this repo |
|---|---|---|---|---|
| Host feature modules (`environment.systemPackages`, `programs.*`, `services.*`) | Per host (chosen in `hosts/<name>/configuration.nix`) | Declarative, tracked in Git | Yes (`nh os switch`) | **Implemented** on `x1` (`cli`, `tools`, `desktop`, `apps`) |
| `users.users.<name>.packages` (`/etc/profiles/per-user/$USER`) | Per user on a host | Declarative, tracked in Git | Yes (`nh os switch`) | Not used (single-operator hosts) |
| `nix profile` (`~/.nix-profile`) | Per user on a host | Imperative, host-local (`manifest.json`) | No (no `sudo`) | Available option; not adopted for core apps |
| `nix shell` / `nix run` | Single shell or single invocation | Ephemeral (zero state) | No | Used for one-off tools |

### Should desktop apps move from `modules/apps.nix` to `nix profile`?

A natural question is whether shared CLI tools should stay declarative everywhere (`modules/cli.nix` + `modules/tools.nix` on `x1`, and later on `nas` and `k8s-*` once built), while desktop apps move to per-user `nix profile` so you can add or remove GUI tools without rebuilding the whole host.

The dendritic flake layout already handles the **server vs workstation split** cleanly without `nix profile`: future headless hosts (`nas`, `k8s-*`) simply import `cli` and `tools` in their `configuration.nix` and omit `desktop` and `apps`. The real trade-off between `modules/apps.nix` and `nix profile` is therefore **declarative reproducibility vs zero-rebuild convenience**:

- **What `nix profile` is good at:**
  - Installing an optional or experimental CLI or standalone GUI app (`vlc`, `evince`, `obsidian`, or a repo package like `~/homelab/nixos#helium`) immediately without `sudo` or a full system rebuild, while keeping it across reboots and rolling it back independently.
  - Testing a package for a few days before deciding whether to promote it into `nixos/modules/`.
  - Managing Nix-installed user packages on non-NixOS machines where there is no `nixos-rebuild`.

- **What `nix profile` cannot replace:**
  - **Anything requiring OS or session plumbing.** A profile only symlinks files (`bin/`, `share/`). It cannot wire systemd services, D-Bus activation, portals, udev or polkit rules, `dconf` settings, `fonts.packages` fontconfig caches, or setuid/capability wrappers. On `x1`, `modules/desktop.nix` (`sway`, `uwsm`, `mako`, `vicinae`, `gpu-screen-recorder`, `soteria`, fonts) must stay declarative NixOS modules.
  - **Single-operator rebuildability.** Imperative profile entries live only in `~/.local/state/nix/profiles/`, outside Git. On a fresh install or disaster recovery of `x1`, `nixos/` reproduces everything in `modules/apps.nix` automatically, whereas `nix profile` state is lost unless you periodically export `nix profile list --json` and replay it.
  - **Ergonomics for unfree and custom-wrapped apps.** Unfree apps (`google-chrome`, `obsidian`, `insync`) require `NIXPKGS_ALLOW_UNFREE=1 ... --impure` on every `add` and `upgrade`. Custom-wrapped vendor apps (`helium`, `claude-desktop`, `grok-bot`) still need their Nix derivations in `nixos/modules/pkgs/` and `tack` pins regardless of whether `apps.nix` or `nix profile` installs them.
  - **Drift and shadowing.** Because `~/.nix-profile/bin` sits ahead of `/run/current-system/sw/bin`, an old package left in `nix profile` silently hides newer versions from `modules/tools.nix` or `modules/cli.nix`, and `nix profile` itself remains an experimental CLI whose flags can still change across Nix releases.

### Practical rule of thumb

Until you decide otherwise, desktop apps on `x1` remain declarative in `nixos/modules/apps.nix` (*implemented*). Treat `nix profile` as an **imperative staging area and escape hatch**:

1. Use `nix shell` / `nix run` for a one-session command.
2. Use `nix profile add` when you want a tool or standalone desktop app right now across sessions without a host rebuild.
3. Once a package becomes part of your permanent setup, move it into `nixos/modules/` (`apps.nix`, `cli.nix`, or `tools.nix`) and remove it from `nix profile` so the profile never shadows the declarative host.

## Related documentation

- [Manage packages with nix profile](../how-to/manage-nix-profile.md) — concrete commands for adding, upgrading, rolling back, pruning, and promoting profile packages
- [NixOS commands reference](../reference/nixos-commands.md#user-profiles-nix-profile) — compact `nix profile` command cheat sheet
- [Development environments](./dev-environments.md) — how `modules/tools.nix`, `mise`, `nix shell`, `devenv`, and agent containers fit together
- [NixOS mental model](./nixos-mental-model.md) — store paths, system generations, `PATH` resolution, and why `x1` omits Home Manager
- [Extend the NixOS flake](../how-to/extend-nixos-flake.md) — promoting a package into declarative `nixos/modules/`
