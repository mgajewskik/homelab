# Manage NixOS flake inputs with tack

## Info

| Outcome | Target | Tools / Access | Updated |
|---|---|---|---|
| Preview, update, pin, add, or roll back `nixos/` inputs and update agent containers | `nixos/.tack/` and `nixos/devenv/.box/` | `tack`, `git`, `gh` (optional token), `mise`, `nh` or `nixos-rebuild`, `nix` | 2026-12-28 |

## Prerequisites

- Run `tack` from `~/homelab/nixos` (or a subdirectory inside it), or set `TACK_DIR=~/homelab/nixos/.tack`. `tack` searches upward for `.tack/pins.toml` and will not find it from the repo root `~/homelab`.
- Do not use `nix flake update` on `nixos/`; `nixos/flake.nix` declares no flake inputs and loads all pins from `nixos/.tack/`.
- Pin inventory and resolver details: [NixOS flake reference](../reference/nixos-flake.md).

## Steps

### Configure an optional GitHub token

`tack look` uses the GitHub API to compare commits. Without credentials, GitHub's anonymous rate limit causes pins to appear as `unverified` or fail with credential errors.

1. Supply `GITHUB_TOKEN` (or `GH_TOKEN`) when running `tack`, for example using the OAuth token already stored by `gh`:

   ```sh
   cd ~/homelab/nixos
   GITHUB_TOKEN="$(gh auth token)" tack look
   ```

2. On `x1`, the user's `zsh` wrapper injects `GITHUB_TOKEN` from `GITHUB_READONLY` or `gh auth token` for `tack` automatically without exporting it to other commands.

### Preview pending updates

From `~/homelab/nixos`, inspect available updates without modifying `.tack/`:

```sh
tack look
tack look fast
tack look --exclude system
tack look -v nixpkgs
```

Status meanings: `ahead` indicates fast-forward commits, `diverged` indicates rewritten or split history, and `unverified` indicates commit comparison was skipped (typically missing a GitHub token). `fixed` pins compare release tags without downloading artifacts.

### Update all inputs, a group, or a single input

Pins in `nixos/.tack/pins.toml` are organized into three update-cadence groups (`system`, `apps`, and `fast`; see [NixOS flake reference](../reference/nixos-flake.md#pins-inventory)).

1. From `~/homelab/nixos`, update a single group (the usual day-to-day path for fast-moving tools and vendor apps):

   ```sh
   tack update fast
   tack update apps
   tack update system
   ```

2. Or update every unfrozen pin, or exclude a slow group:

   ```sh
   tack update
   tack update --exclude system
   ```

3. Or update a single input (works for system channels, unstable tools, and vendor `fixed` pins):

   ```sh
   tack update nixpkgs
   tack update nixpkgs-unstable
   tack update helium
   ```

4. Inspect the lock diff from `~/homelab/nixos`:

   ```sh
   git diff .tack/pins.lock.json
   ```

5. From the repository root (`~/homelab`), validate statically, preview what will build locally (especially after `fast` / `nixpkgs-unstable` bumps), then switch on `x1` (see [Operate a NixOS host](./operate-nixos-host.md)):

   ```sh
   mise run checks
   nixos-rebuild dry-build --flake ./nixos#x1
   nh os switch
   ```

### Undo an update before switching

1. Revert the previous `tack` command using `tack`'s local undo history (from `~/homelab/nixos`):

   ```sh
   tack undo
   ```

2. Or restore the tracked `.tack/` files from Git on any machine:

   - From `~/homelab/nixos`:

     ```sh
     git checkout -- .tack/
     ```

   - From the repository root (`~/homelab`):

     ```sh
     git checkout -- nixos/.tack
     ```

If you already switched the host, roll back the running generation too (see [Operate a NixOS host](./operate-nixos-host.md)) so the host and `.tack/` match.

### Hold an input or group back

1. Freeze a pin or an entire group so plain `tack update` skips it (from `~/homelab/nixos`):

   ```sh
   tack freeze nixpkgs-unstable
   tack freeze system
   ```

   This writes `frozen = "<commit>"` (or `frozen = true` for `fixed` pins) to `nixos/.tack/pins.toml` so the hold persists in Git.

2. To move a frozen pin or group deliberately, name it explicitly (`tack update system`), or remove the hold:

   ```sh
   tack unfreeze nixpkgs-unstable
   tack unfreeze system
   ```

3. Alternatively, pin an exact commit with `?rev=<sha>` in `url` inside `nixos/.tack/pins.toml`, or update selectively with `tack update <pin-or-group>` or `tack update --exclude <pin-or-group>`.

### Add or remove an input

1. From `~/homelab/nixos`, add a flake input whose own `nixpkgs` follows your `nixpkgs` pin (pass `--fetch` for a non-flake source tree):

   ```sh
   tack add <name> github:<owner>/<repo> --follows nixpkgs
   ```

   Omit `--follows nixpkgs` for upstream flakes that ship their own binary cache (such as `devenv` on `devenv.cachix.org` or `luciole` on `noctalia.cachix.org`); overriding their `nixpkgs` busts the cache and can trigger local builds against mismatched library versions. Or add an `[inputs.<name>]` table to `nixos/.tack/pins.toml` by hand and run `tack update <name>`.

2. From the repository root (`~/homelab`), stage any new or modified files under `nixos/.tack/` so Nix can evaluate them:

   ```sh
   git add nixos/.tack
   ```

3. To remove an input, remove all references to `inputs.<name>` from `nixos/modules/` first, then run from `~/homelab/nixos`:

   ```sh
   tack rm <name>
   ```

### Follow release tags instead of a branch

1. For a flake or Git repo that publishes version tags (like `disko`, `import-tree`, `vortix`, `voxtype`, and `tack`), omit the branch from `url` and add a `tag` template in `nixos/.tack/pins.toml`:

   ```toml
   [inputs.apps.voxtype]
   url = "github:peteonrails/voxtype"
   tag = "v{version}"
   ```

2. For a `type = "fixed"` vendor download whose versions come from a release API, apt index, or JSON feed (like `helium` and `grok-bot`), set `unpack` (`"tarball"` or `"file"`), `tag`, and `tags_from`:

   ```toml
   [inputs.fast.helium]
   url = "https://github.com/imputnet/helium-linux/releases/download/{version}/helium-{version}-x86_64_linux.tar.xz"
   type = "fixed"
   unpack = "tarball"
   tag = "helium-{version}-x86_64_linux.tar.xz"
   tags_from = "https://api.github.com/repos/imputnet/helium-linux/releases/latest"
   ```

3. Lock the newest matching release from `~/homelab/nixos`:

   ```sh
   tack update <name>
   ```

### Move to the next NixOS release

1. Edit `nixos/.tack/pins.toml` to point `nixpkgs` at the new release branch (for example `nixos-26.05` to `nixos-26.11`):

   ```toml
   [inputs.system.nixpkgs]
   url = "github:NixOS/nixpkgs/nixos-26.11"
   ```

2. From `~/homelab/nixos`, relock `nixpkgs` (and `nixos-hardware` if applicable):

   ```sh
   tack update nixpkgs nixos-hardware
   ```

3. Review the NixOS release notes for deprecated or renamed options. Do **not** bump `system.stateVersion` in `nixos/modules/hosts/x1/configuration.nix`.
4. Run `mise run checks` from `~/homelab`, preview with `nixos-rebuild dry-build --flake ./nixos#x1`, and switch on `x1`.

### Update tack itself

`nixos/modules/cli.nix` installs `tack` through `programs.tack` using `inputs.tack.packages.${pkgs.stdenv.hostPlatform.system}.tack` (following `nixpkgs-unstable`).

1. From `~/homelab/nixos`, update the `tack` pin:

   ```sh
   tack update tack
   ```

2. Switch on `x1` (`nh os switch`) to install the updated `tack` binary.
3. If `tack` later warns that the resolver is out of date, regenerate `nixos/.tack/default.nix` from `~/homelab/nixos` and stage it:

   ```sh
   tack init --resolver
   git -C ~/homelab add nixos/.tack/default.nix
   ```

### Propagate tool and nixpkgs updates into agent containers

Agent containers (`nixos/devenv/.box/flake.nix`) pull `packages.x86_64-linux.tools` and `nixpkgs` from this repository's `main` branch on GitHub. See [nixos/devenv/README.md](../../nixos/devenv/README.md) and [Development environments](../explanation/dev-environments.md) for container lifecycle details.

1. Commit and push your updated `nixos/.tack/` changes to `main`.
2. From the boxed project's `.box/` directory (for example `~/code/myproj/.box`), update the `tools` flake input:

   ```sh
   nix flake update tools
   ```

3. From the boxed project root (for example `~/code/myproj`), switch the running container to the updated build:

   ```sh
   nix run path:.box#update
   ```

## If a step fails

- `tack: no pins.toml`: you ran `tack` outside `~/homelab/nixos`. Change to `~/homelab/nixos` or set `TACK_DIR=~/homelab/nixos/.tack`; do not run `tack init` at the repository root.
- Rebuild reports a missing or untracked file under `.tack/`: run `git add nixos/.tack` from `~/homelab`.
- Evaluation or build fails after an update: run `tack undo` from `~/homelab/nixos` (or `git checkout -- nixos/.tack` from `~/homelab`), then diagnose with [Debug NixOS configuration and host issues](./debug-nixos.md).

## Checks

- From `~/homelab`: `git diff nixos/.tack/pins.lock.json` shows only the intended pin revisions.
- From `~/homelab`: `mise run checks` exits `0`.
- From `~/homelab/nixos`: `tack tree` and `tack dedup` confirm inputs follow the intended top-level pins without unintended duplicate nixpkgs evaluations.
- On `x1` after switching: `nixos-rebuild list-generations` shows the new generation active.
