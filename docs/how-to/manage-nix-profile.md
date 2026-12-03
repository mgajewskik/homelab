# Manage packages with nix profile

## Info

| Outcome | Target | Tools / Access | Updated |
|---|---|---|---|
| Add, inspect, upgrade, remove, roll back, and prune imperative per-user packages without rebuilding NixOS | User profile (`~/.nix-profile` -> `$XDG_STATE_HOME/nix/profiles/profile`) on `x1` or any Nix host | `nix` (2.30+; `x1` runs `2.34.9`), regular user account (no `sudo`) | 2026-12-03 |

## Prerequisites

- On `x1`, `experimental-features = [ "nix-command" "flakes" ]` is already enabled in `nixos/modules/nix.nix`, and `~/.nix-profile/bin` and `~/.nix-profile/share` are already on `PATH` and `XDG_DATA_DIRS`.
- On a non-NixOS host where experimental features are not enabled in `nix.conf`, prepend `--extra-experimental-features 'nix-command flakes'` to each `nix` command (or enable them in `~/.config/nix/nix.conf`).
- Once you use `nix profile` on your user profile, do not run legacy `nix-env` against that same user profile (system profile commands like `sudo nix-env -p /nix/var/nix/profiles/system ...` are separate and unaffected).
- Concepts, NixOS integration, and declarative vs imperative trade-offs: [Nix profiles](../explanation/nix-profiles.md). Flag summary: [NixOS commands reference](../reference/nixos-commands.md#user-profiles-nix-profile).

## Steps

### Add a package

1. Search for the attribute name first (optional):

   ```sh
   nix search nixpkgs <query>
   ```

2. Add the package using `nix profile add` (`nix profile install` is an older alias from before Nix 2.30):

   - **From the host's pinned `nixpkgs`** (on `x1`, resolves via `/etc/nix/registry.json` to `nixos-26.05`):

     ```sh
     nix profile add nixpkgs#<pkg>
     ```

   - **From upstream `nixos-unstable`** (tracks `nixos-unstable` independently of `x1`'s pins):

     ```sh
     nix profile add github:NixOS/nixpkgs/nixos-unstable#<pkg>
     ```

   - **From this repository's local flake** (e.g., `helium`, `claude-desktop`, `grok-bot`, `crib`, `tools`):

     ```sh
     nix profile add ~/homelab/nixos#<pkg>
     ```

   - **Unfree package from `nixpkgs`** (required even on `x1`, because pure flake evaluation ignores `nixpkgs.config.allowUnfree`):

     ```sh
     NIXPKGS_ALLOW_UNFREE=1 nix profile add --impure nixpkgs#<pkg>
     ```

   - **Specific package output** (for example man pages):

     ```sh
     nix profile add 'nixpkgs#bash^man'
     ```

3. For GUI apps on `x1`, verify that the `.desktop` entry appeared under `~/.nix-profile/share/applications/`. If `~/.nix-profile` did not exist before this command or your launcher (`vicinae`) caches entries, reload the launcher or start a new graphical session.

### Inspect packages and history

1. List installed packages with their unique `Name`, original/locked flake URLs, and store paths:

   ```sh
   nix profile list
   ```

   Use `nix profile list --json` for a machine-readable backup or audit (including package priorities).

2. Inspect top-level additions, removals, and upgrades across generations:

   ```sh
   nix profile history
   ```

3. Inspect full dependency closure changes between generations:

   ```sh
   nix profile diff-closures
   ```

### Upgrade packages

1. Preview which unlocked profile entries would change without modifying the profile:

   ```sh
   nix profile upgrade --all --dry-run
   ```

2. Upgrade one package by its `Name` from `nix profile list`, a regex subset, or all unlocked packages:

   ```sh
   nix profile upgrade <name>
   nix profile upgrade --regex '.*vim.*'
   nix profile upgrade --all
   ```

   If the profile includes unfree `nixpkgs` packages, include the unfree override again:

   ```sh
   NIXPKGS_ALLOW_UNFREE=1 nix profile upgrade --impure <name>
   ```

   Packages added from a locked commit reference (such as `github:NixOS/nixpkgs/<commit>#<pkg>`) do not move on `upgrade`; remove and re-add them from the target revision or an unlocked branch instead.

### Remove packages or roll back

1. Remove by `Name` (shown by `nix profile list`), regex, store path, or everything:

   ```sh
   nix profile remove <name>
   nix profile remove --regex '.*vlc.*'
   nix profile remove --all
   ```

2. Roll back to the previous profile generation, or jump to a specific version from `nix profile history` (add `--dry-run` to preview):

   ```sh
   nix profile rollback
   nix profile rollback --to <version>
   ```

### Resolve a file collision

If `nix profile add` fails with `An existing package already provides the following file`, both packages have the default priority (`5`). Lower numbers take precedence:

- Prefer the new package's conflicting files:

  ```sh
  nix profile add nixpkgs#<pkg> --priority 4
  ```

- Keep the existing package's conflicting files:

  ```sh
  nix profile add nixpkgs#<pkg> --priority 6
  ```

### Prune old profile generations

Every numbered generation symlink is a Nix garbage-collection root.

1. Preview what would be deleted:

   ```sh
   nix profile wipe-history --older-than 14d --dry-run
   ```

2. Delete non-current generations older than 14 days (omit `--older-than` to delete all non-current generations):

   ```sh
   nix profile wipe-history --older-than 14d
   ```

3. On `x1`, `nh-clean.timer` runs weekly (`nh clean all --keep 10 --keep-since 14d --keep-one`) and prunes old system and user profile generations before collecting store garbage. To reclaim store space immediately on a non-NixOS host, run `nix store gc`.

### Use a separate named profile (optional)

Pass `--profile <path>` to any subcommand to manage an isolated profile (for example, to group temporary tools):

```sh
nix profile add --profile ~/.local/state/nix/profiles/scratch nixpkgs#<pkg>
nix profile list --profile ~/.local/state/nix/profiles/scratch
```

NixOS does **not** add custom `--profile` paths to `PATH` or `XDG_DATA_DIRS`. Add `<path>/bin` to `PATH` (or `<path>/share` to `XDG_DATA_DIRS`) yourself when you want to use it.

### Promote a package to declarative NixOS config

When you decide to keep a tool permanently on `x1`:

1. Add the package to the appropriate module (`nixos/modules/apps.nix`, `nixos/modules/cli.nix`, or `nixos/modules/tools.nix`) and rebuild following [Extend the NixOS flake](./extend-nixos-flake.md) and [Operate a NixOS host](./operate-nixos-host.md).
2. Remove the imperative copy from your profile so `~/.nix-profile/bin` does not shadow the declarative host version:

   ```sh
   nix profile remove <name>
   ```

## If a step fails

- **`error: experimental Nix feature 'nix-command' is disabled`:** Pass `--extra-experimental-features 'nix-command flakes'` or enable `experimental-features = nix-command flakes` in `nix.conf`.
- **Unfree package refused:** Re-run with `NIXPKGS_ALLOW_UNFREE=1` and `--impure`.
- **Wrong version of a command runs on `x1`:** Run `which -a <cmd>` and `readlink -f "$(command -v <cmd>)"`. `~/.nix-profile/bin` precedes `/run/current-system/sw/bin` on `PATH`; remove stale entries with `nix profile remove <name>`.
- **`nix profile upgrade` changes nothing:** Check `Original flake URL` in `nix profile list`. If it points to a pinned commit hash, it cannot upgrade; if it points to `flake:nixpkgs` on `x1`, it tracks `x1`'s pinned `nixpkgs` and updates only after `tack update nixpkgs` and `nh os switch`.
- **GUI app missing from launcher (`vicinae`):** Check `ls ~/.nix-profile/share/applications/` and `echo "$XDG_DATA_DIRS" | tr ':' '\n'`. If the `.desktop` file exists and `~/.nix-profile/share` is listed, restart `vicinae` (`systemctl --user restart vicinae`) or re-login.
- **`profile '...' is incompatible with 'nix-env'`:** Use `nix profile` instead of `nix-env`. Only if you deliberately want to wipe the profile and return to `nix-env`, back up `nix profile list --json` first and remove `"${XDG_STATE_HOME-$HOME/.local/state}/nix/profiles/profile"*` (this deletes all packages installed in that profile).

## Checks

- `nix profile list` shows the expected package name, flake URL, and `/nix/store/...` path.
- For CLI tools: `readlink -f "$(command -v <cmd>)"` resolves through `~/.nix-profile/bin` (or `/nix/store/...` matching `nix profile list`).
- For GUI apps: `ls ~/.nix-profile/share/applications/` lists the app's `.desktop` file and `echo "$XDG_DATA_DIRS"` contains `$HOME/.nix-profile/share`.
- After a rollback or removal: `nix profile history` reflects the expected generation and `which -a <cmd>` no longer points to the removed package.
