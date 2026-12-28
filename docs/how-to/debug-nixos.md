# Debug NixOS configuration and host issues

## Info

| Outcome | Target | Tools / Access | Updated |
|---|---|---|---|
| Isolate and resolve evaluation, build, runtime, binary, boot, disk, and `tack` failures | `nixos/` flake and NixOS hosts (`x1`) | `nix`, `nixos-rebuild`, `nixos-option`, `systemctl`, `journalctl`, `nh`, `tack`, NixOS live ISO (boot recovery) | 2026-12-28 |

## Prerequisites

- Identify which stage failed first: evaluation, build, activation/runtime, boot, disk, or `tack`.
- Evaluation and build checks run from the repository root (`~/homelab`) without `sudo`.
- Language background and syntax lookups: [Nix language tutorial](../tutorials/nix-language.md) and [Nix language reference](../reference/nix-language.md). Command flags: [NixOS commands reference](../reference/nixos-commands.md).

## Steps

### Diagnose evaluation errors

1. Check syntax on a single edited file from `~/homelab`:

   ```sh
   nix-instantiate --parse nixos/modules/<file>.nix
   ```

   A syntax error caret often points after the actual mistake (such as a missing `;` on an earlier line). Inspect the lines above the caret.

2. Re-run evaluation with `--show-trace` from `~/homelab` and read from the **bottom up**. The last `error:` line is the cause; the first frame above it pointing into `nixos/modules/` shows where your config triggered it:

   ```sh
   nix flake check --no-build --show-trace ./nixos
   ```

3. If a new module or `.tack/` file appears missing (`undefined variable '<feature>'` or path not found), check `git status` from `~/homelab` and stage untracked files with `git add`.

4. Inspect an option's evaluated value, where it is defined, and where it is declared (from `~/homelab`):

   ```sh
   nix eval ./nixos#nixosConfigurations.x1.config.services.tlp.settings
   nix eval ./nixos#nixosConfigurations.x1.options.services.tlp.settings.definitionsWithLocations --apply 'map (d: d.file)'
   nix eval ./nixos#nixosConfigurations.x1.options.services.tlp.settings.declarations
   nixos-option --flake ./nixos#x1 services.tlp.settings
   ```

   Always pass `--flake` to `nixos-option` because there is no `/etc/nixos/flake.nix`.

5. Open an interactive REPL with `config`, `options`, `pkgs`, and `lib` in scope (from `~/homelab`):

   ```sh
   nixos-rebuild repl --flake ./nixos#x1
   ```

6. Print intermediate values during evaluation by temporarily wrapping an expression with `builtins.trace "label" value` (shallow) or `lib.traceSeq value result` (forces nested attribute sets). Remove traces before committing.

7. **Worked check — "I added a package and it is not there":**
   - Confirm whether the package evaluates into `environment.systemPackages` (from `~/homelab`):

     ```sh
     nix eval ./nixos#nixosConfigurations.x1.config.environment.systemPackages \
       --apply 'ps: builtins.elem "obsidian" (map (p: p.pname or p.name) ps)'
     ```

   - If it prints `false`: check that the file is saved, staged with `git add` if new, and that its feature is imported in `nixos/modules/hosts/x1/configuration.nix`. List every file contributing to `systemPackages`:

     ```sh
     nix eval ./nixos#nixosConfigurations.x1.options.environment.systemPackages.definitionsWithLocations --apply 'map (d: d.file)'
     ```

   - If it prints `true` but the command is missing on `x1`: switch generations (`nh os switch`), then check PATH resolution (`which -a <cmd>` and `readlink -f "$(command -v <cmd>)"`).

### Diagnose build errors

1. Isolate the single leaf failure first. In `nh` output, ignore interleaved lines from parallel derivations and cascading `Reason: 1 dependency failed` errors. Find the leaf `⚠ <pkg> failed with exit code 1` and trace down the dependency graph to see which package in `nixos/modules/` pulled it in. When `nh`'s graph is not available, trace the build dependency chain directly:

   ```sh
   nix why-depends --derivation /nix/store/<target>.drv /nix/store/<failing>.drv
   ```

2. Read the full log of the failing derivation and inspect its inputs (source revision and library versions):

   ```sh
   nix log /nix/store/<hash>-<name>.drv
   nix derivation show /nix/store/<hash>-<name>.drv | grep -E '<lib-or-dep>|source'
   ```

   Check why the package built locally instead of fetching from `cache.nixos.org` or a configured Cachix cache. Unexpected local builds of normally cached packages typically come from a `nixpkgs-unstable` bump whose Hydra build also failed, or from a `follows` override that mismatched an upstream flake's expected `nixpkgs` / C library version.

3. Check the build plan cheaply before retrying a full switch (from `~/homelab`):

   ```sh
   nix build --dry-run ./nixos#packages.x86_64-linux.tools
   nixos-rebuild dry-build --flake ./nixos#x1
   ```

   Inspect the `these N derivations will be built:` list to confirm your fix eliminates unintended local compiles.

4. Stream build logs live or keep the failed build directory in `/tmp` for inspection (from `~/homelab`):

   ```sh
   nixos-rebuild build --flake ./nixos#x1 -L
   nixos-rebuild build --flake ./nixos#x1 --keep-failed
   ```

5. Resolve a broken or uncached upstream build using the lightest change that fixes the root cause:
   - **Revert or hold a fresh bump:** run `tack undo` from `~/homelab/nixos` or `git checkout -- nixos/.tack` from `~/homelab` (see [Manage NixOS flake inputs with tack](./manage-flake-inputs.md)).
   - **Pin upstream without `nixpkgs` `follows`:** if upstream publishes a flake with its own binary cache (such as `devenv` on `devenv.cachix.org` or `luciole` on `noctalia.cachix.org`), pin it in `nixos/.tack/pins.toml` without a `nixpkgs` `follows` override — or remove an existing `follows` that busted its cache.
   - **Switch the package's source input:** take just that package from stable `nixpkgs` instead of `nixpkgs-unstable`, or omit it temporarily until upstream fixes it.
   - **Override or overlay (last resort):** use a scoped `.override` / `.overrideAttrs` at the usage site (or an overlay only when multiple modules consume the package) when a custom patch is genuinely needed. Avoid overriding low-level libraries globally.

6. For a `hash mismatch in fixed-output derivation` error:
   - For a direct `fetchurl` package (`nixos/modules/pkgs/crib.nix`), verify the upstream file and update `hash` with the reported `got:` value.
   - For a `tack` `fixed` pin (`helium`, `grok-bot`), upstream replaced the artifact behind the same tag or URL; inspect upstream and re-lock with `cd ~/homelab/nixos && tack update <name>`.

### Diagnose service and runtime failures

1. Inspect failed units, logs, generated unit files, and symlinked `/etc` configs on the host:

   ```sh
   systemctl --failed
   systemctl status <unit>.service
   journalctl -u <unit>.service -b
   systemctl cat <unit>.service
   readlink -f /etc/<path>
   ```

2. For user services (such as `syncthing` or graphical-session units):

   ```sh
   systemctl --user --failed
   systemctl --user status <unit>
   journalctl --user -u <unit> -b
   ```

3. Check errors from the previous boot if the failure happened before a reboot:

   ```sh
   journalctl -b -1 -p err
   ```

4. If a custom systemd unit fails with "command not found", `systemctl cat` shows its minimal `PATH`; add the required package to `systemd.services.<name>.path`.

### Fix downloaded generic binaries failing to run

1. Check which executable runs and what store path it resolves to:

   ```sh
   which -a <cmd>
   readlink -f "$(command -v <cmd>)"
   ```

2. If execution fails with `Could not start dynamically linked executable`, verify `nix-ld` (`nixos/modules/cli.nix`) is active in the session:

   ```sh
   ls -l /lib64/ld-linux-x86-64.so.2
   echo "$NIX_LD"
   ```

   On the first switch after enabling `programs.nix-ld.enable`, log out and back in so `NIX_LD` is exported.

3. If execution fails with `error while loading shared libraries: libfoo.so.X`, list missing shared libraries:

   ```sh
   ldd ./<binary> | grep "not found"
   ```

   Find the package supplying the library (`nix shell nixpkgs#nix-index -c nix-locate libfoo.so.X`), add it to `programs.nix-ld.libraries`, and switch.

4. If a binary expects standard FHS `/usr` or `/lib` paths (common for Electron/Chromium GUI apps), wrap it with `buildFHSEnv` following `nixos/modules/pkgs/helium.nix`, or patch a CLI binary inside a derivation with `autoPatchelfHook`.

### Recover from boot and Limine failures

1. **System boots with no graphics:** press `Ctrl+Alt+F2` for a TTY, inspect `journalctl -b -p err` and `dmesg | grep -i -e nouveau -e i915`, then roll back or fix and run `sudo nixos-rebuild boot --flake ~/homelab/nixos#x1`.
2. **Bad kernel or initrd:** press an arrow key within 5 seconds at the Limine menu and boot an older `Generation N`. Once booted, make it the persistent boot default (see [Operate a NixOS host](./operate-nixos-host.md)).
3. **LUKS passphrase rejected:** `nixos/modules/locale.nix` enables `console.earlySetup` with the Polish (`pl`) keymap at the LUKS prompt. Test the passphrase from a live NixOS ISO with `cryptsetup open --test-passphrase /dev/disk/by-partlabel/disk-main-root`.
4. **Host will not boot at all:** boot a **NixOS** live ISO (non-NixOS chroot tools fail because NixOS has no `/bin` or `/usr`), unlock LUKS, mount the `x1` Btrfs subvolumes from `nixos/modules/hosts/x1/disko.nix`, enter the system, and reinstall Limine:

   ```sh
   sudo cryptsetup open /dev/disk/by-partlabel/disk-main-root root
   sudo mount -o subvol=@,compress=zstd:1,noatime /dev/mapper/root /mnt
   sudo mount -o subvol=@nix,compress=zstd:1,noatime /dev/mapper/root /mnt/nix
   sudo mount -o subvol=@home,compress=zstd:1,noatime /dev/mapper/root /mnt/home
   sudo mount /dev/disk/by-partlabel/disk-main-ESP /mnt/boot
   sudo nixos-enter --root /mnt
   nixos-rebuild boot --flake /home/mgajewskik/homelab/nixos#x1 --install-bootloader
   ```

5. **Recover deleted files under `/home`:** `nixos/modules/hosts/x1/disko.nix` configures `snapper` on `/home` (`@home_snapshots` mounted at `/home/.snapshots`). Inspect snapshots with:

   ```sh
   sudo snapper -c home list
   ```

### Recover from a full disk or full `/boot`

1. Measure usage across `/` and `/boot`, Btrfs allocation, and top directories:

   ```sh
   df -h / /boot
   sudo btrfs filesystem usage /
   sudo btrfs filesystem du -s /nix /home /var
   ```

2. Find leftover `./result` symlinks acting as garbage-collection roots:

   ```sh
   find ~ -maxdepth 3 -name result -type l
   ```

3. Prune old generations, garbage-collect unreferenced store paths, deduplicate the store, and vacuum journals:

   ```sh
   nh clean all --keep 5 --keep-since 7d
   sudo nix-collect-garbage --delete-older-than 7d
   sudo nix store optimise
   sudo journalctl --vacuum-size=500M
   ```

4. Check `sudo snapper -c home list` if deleted `/home` files are still pinned by snapshots.
5. If `/boot` (1 GiB ESP) fills up during a switch, delete old generations, lower `boot.loader.limine.maxGenerations` in `nixos/modules/boot.nix` if necessary, and run `sudo nixos-rebuild boot --flake ~/homelab/nixos#x1` so Limine removes old kernels and initrds.

### Troubleshoot `tack` errors

- **Rebuild says a path under `.tack/` does not exist or is untracked:** stage it from `~/homelab` with `git add nixos/.tack`.
- **`tack look` prints `unverified` or GitHub rate-limit errors:** pass `GITHUB_TOKEN="$(gh auth token)"` (see [Manage NixOS flake inputs with tack](./manage-flake-inputs.md)).
- **`tack: no pins.toml`:** you ran `tack` outside `~/homelab/nixos`. Change to `~/homelab/nixos` or set `TACK_DIR=~/homelab/nixos/.tack`; do not run `tack init` in another folder.
- **`flake-parts: The flake does not have a nixpkgs input`:** `nixos/flake.nix` lost the `self // { inputs = pins; }` wiring that exposes pins to `flake-parts`. Restore `nixos/flake.nix`.
- **Agent container flake fails with `follows a non-existent input 'tools/nixpkgs'`:** `nixos/modules/flake-parts.nix` exports `flake.nixpkgs = inputs.nixpkgs` instead of declaring a flake input. Ensure the container flake sets `nixpkgs = tools.nixpkgs;` as in `nixos/devenv/.box/flake.nix`.
- **Revert a bad pin update:** run `tack undo` from `~/homelab/nixos`, or `git checkout -- nixos/.tack` from `~/homelab`.

## If a step fails

- Stop before running bootloader or disk-recovery commands if partition or subvolume names are uncertain; verify with `lsblk -f` first.
- If an in-place fix worsens host state, revert `nixos/` edits with `git checkout` or `git revert` and roll back the running host via `sudo nixos-rebuild switch --rollback` or the Limine boot menu.

## Checks

- From `~/homelab`: `mise run checks` exits `0` after repairing flake or `.tack/` issues.
- On `x1`: `systemctl --failed` and `systemctl --user --failed` report zero failed units.
- On `x1`: `df -h / /boot` shows healthy free space on both filesystems.
- After boot recovery: `nixos-rebuild list-generations` and `grep -A2 'default profile' /boot/limine/limine.conf` confirm the intended generation booted cleanly.
