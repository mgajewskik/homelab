# Operate a NixOS host

## Info

| Outcome | Target | Tools / Access | Updated |
|---|---|---|---|
| Validate, preview, switch, roll back, and clean generations safely | `x1` (or any host under `nixos/modules/hosts/`) | `git`, `mise`, `nix`, `nh`, `nixos-rebuild`, `sudo` on the target host | 2026-12-01 |

## Prerequisites

- Repository checked out at `~/homelab` on `x1` (or the target host).
- Sudo privileges on the target host for activating generations, writing Limine boot entries, or cleaning system profiles.
- Background on generations and the Nix store: [NixOS mental model](../explanation/nixos-mental-model.md). Full flag inventory: [NixOS commands reference](../reference/nixos-commands.md).

## Steps

### Stage new files and run static checks

Nix evaluates a flake inside a Git repository using only tracked files. Edits to tracked files are picked up immediately, but new files are invisible until staged.

1. From the repository root (`~/homelab`), stage any new files under `nixos/`:

   ```sh
   git add -A nixos
   ```

2. From the repository root (`~/homelab`), run the offline checks (Trivy secret scan and `nix flake check --no-build ./nixos`):

   ```sh
   mise run checks
   ```

   Expect `warning: unknown flake output 'nixpkgs'` and `warning: unknown flake output 'modules'` (from `nixos/modules/flake-parts.nix`). Resolve any error before touching the host.

### Preview or test without changing the boot default

1. From the repository root (`~/homelab`), preview what would download or build without `sudo`:

   ```sh
   nixos-rebuild dry-build --flake ./nixos#x1
   ```

2. To build the system closure without activating it and inspect package changes, run from `~/homelab`:

   ```sh
   nixos-rebuild build --flake ./nixos#x1
   nix store diff-closures /run/current-system ./result
   ```

   For a grouped package diff with `nvd`:

   ```sh
   nix run nixpkgs#nvd -- diff /run/current-system ./result
   ```

   Remove `./result` afterward so it does not act as a garbage-collection root.

3. To see which systemd units would stop, start, or restart without applying anything:

   ```sh
   sudo nixos-rebuild dry-activate --flake ~/homelab/nixos#x1
   ```

4. To activate the change live without creating a Limine boot entry (a reboot reverts it), run on `x1` from any directory (`programs.nh.flake` is configured to `~/homelab/nixos` in `nixos/modules/nix.nix`):

   ```sh
   nh os test
   ```

   Or with `nixos-rebuild`:

   ```sh
   sudo nixos-rebuild test --flake ~/homelab/nixos#x1
   ```

### Apply and switch

1. Build, activate, create a new generation, and register it as the default Limine entry on `x1` (from any directory):

   ```sh
   nh os switch
   ```

   Or with `nixos-rebuild`:

   ```sh
   sudo nixos-rebuild switch --flake ~/homelab/nixos#x1 --diff
   ```

2. If you changed the kernel, initrd, graphics driver, or networking and prefer to apply on the next reboot rather than live:

   ```sh
   sudo nixos-rebuild boot --flake ~/homelab/nixos#x1
   ```

3. Switching does not restart `systemd.user` services or load a new kernel. After changing a user unit, reload and restart it:

   ```sh
   systemctl --user daemon-reload && systemctl --user restart <unit>
   ```

   Check whether a reboot is needed to pick up a new kernel:

   ```sh
   readlink /run/booted-system/kernel /run/current-system/kernel
   ```

### Roll back a generation

1. To switch immediately to the previous generation on the running host (Limine still boots the newest generation by default):

   ```sh
   sudo nixos-rebuild switch --rollback
   ```

2. To jump to a specific older generation instead:

   ```sh
   sudo nix-env -p /nix/var/nix/profiles/system --list-generations
   sudo nix-env -p /nix/var/nix/profiles/system --switch-generation <N>
   sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch
   ```

   Alternatively, reboot and press an arrow key within 5 seconds at the Limine menu to boot an older `Generation N` under the NixOS default profile.

3. Limine always boots the newest profile generation by default. After rolling back live or booting an older Limine entry, promote the running `/run/current-system` as the newest generation so it persists across reboots:

   ```sh
   sudo nix-env -p /nix/var/nix/profiles/system --set "$(readlink -f /run/current-system)"
   sudo /run/current-system/bin/switch-to-configuration boot
   ```

4. Fix or revert the broken commit in `~/homelab/nixos` before your next switch, or the next rebuild will reintroduce the broken generation.

### Inspect and clean generations

`nixos/modules/nix.nix` runs weekly automatic cleanup through `programs.nh.clean` (`nh-clean.timer`) with `--keep 10 --keep-since 14d --keep-one`, and `nixos/modules/boot.nix` limits Limine to `boot.loader.limine.maxGenerations = 10`.

1. Inspect the current system closure size and its largest dependencies:

   ```sh
   nix path-info -Sh /run/current-system
   nix path-info -rsSh /run/current-system | sort -h -k3 | tail
   ```

2. Check the scheduled automatic cleanup timer:

   ```sh
   systemctl list-timers nh-clean.timer
   ```

3. Run manual cleanup on `x1` using the host retention policy (or tighter `--keep` / `--keep-since` values when reclaiming space):

   ```sh
   nh clean all --keep 10 --keep-since 14d --keep-one
   ```

4. If you deleted system generations manually outside `nh`, refresh Limine so removed kernels and initrds are pruned from `/boot`:

   ```sh
   sudo nixos-rebuild boot --flake ~/homelab/nixos#x1
   ```

5. Deduplicate store files manually if needed (`nix.settings.auto-optimise-store = true` handles new writes automatically):

   ```sh
   sudo nix store optimise
   ```

## If a step fails

- If evaluation or build fails, the running system is unchanged. Follow [Debug NixOS configuration and host issues](./debug-nixos.md).
- If activation reports failed systemd units, the new generation is live. Inspect `systemctl --failed` and `journalctl -u <unit> -b`, then either fix forward or run `sudo nixos-rebuild switch --rollback`.
- If the host fails to boot into the new generation, select an older generation in Limine and promote it as shown above, or use the live ISO rescue procedure in [Debug NixOS configuration and host issues](./debug-nixos.md).

## Checks

- From `~/homelab`: `mise run checks` exits `0`.
- On `x1`: `systemctl --failed` reports zero failed units.
- On `x1`: `nixos-rebuild list-generations` marks the expected generation as current.
- On `x1`: `grep -A2 'default profile' /boot/limine/limine.conf` shows the expected generation first in the boot menu.
- On `x1`: `systemctl list-timers nh-clean.timer` shows the weekly cleanup timer active.
