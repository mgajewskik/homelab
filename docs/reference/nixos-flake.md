# NixOS Flake Reference

Factual specification of the `nixos/` flake: outputs, pinned inputs, module inventory, `x1` filesystem layout, evaluation constraints, and documentation sources.

For architecture rationale, see [Dendritic Flake Architecture](../explanation/dendritic-flake-architecture.md) and [NixOS Mental Model](../explanation/nixos-mental-model.md). For task procedures, see [Operate a NixOS Host](../how-to/operate-nixos-host.md), [Manage Flake Inputs](../how-to/manage-flake-inputs.md), and [Extend the NixOS Flake](../how-to/extend-nixos-flake.md).

## Flake Entry Point and Outputs

`nixos/flake.nix` declares no `inputs` block. It loads `pins = import ./.tack`, injects those pins into both `inputs` and `self.inputs` (because `nixos/flake.lock` is empty and `flake-parts` reads `self.inputs`), and calls `inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules)`.

| Output | Type | Defined in | Description |
|---|---|---|---|
| `nixosConfigurations.x1` | NixOS configuration (`x86_64-linux`) | `modules/hosts/x1/configuration.nix` | Evaluates `inputs.nixpkgs.lib.nixosSystem` with `[ self.modules.nixos.x1 ]`. |
| `modules.nixos.<name>` | Deferred NixOS modules (19 entries) | `modules/*.nix`, `modules/hosts/x1/*.nix` | 18 feature modules plus `x1`, enabled via `inputs.flake-parts.flakeModules.modules`. |
| `nixpkgs` | Pinned `nixpkgs` input | `modules/flake-parts.nix` | Re-exported `inputs.nixpkgs` so downstream flakes (such as `nixos/devenv/.box/flake.nix`) can consume the same revision without flake `follows`. |
| `packages.x86_64-linux.*` | 5 derivations | `modules/pkgs/*.nix`, `modules/tools.nix` | `claude-desktop`, `crib`, `grok-bot`, `helium`, and `tools` (`dotfiles-tools`). |

> [!NOTE]
> `nix flake check --no-build ./nixos` prints `warning: unknown flake output 'nixpkgs'` and `warning: unknown flake output 'modules'`. Both warnings are expected: Nix's built-in output schema does not predefine `flake-parts`'s `modules` namespace or the custom `nixpkgs` re-export.

## Input Pinning (`.tack/`)

Inputs are managed by [tack](https://docs.manic.systems/tack) rather than `flake.nix` / `flake.lock`. `nix flake update` is a no-op on this flake.

### Files

| File | Role | Tracked in Git |
|---|---|---|
| `nixos/flake.lock` | Minimal empty lock (`root` node only); required by Nix, unused by `tack`. | Yes |
| `nixos/.tack/pins.toml` | Declarative pin specs (`url`, `type`, `follows`, `tag`, `tags_from`, `unpack`, `frozen`). | Yes |
| `nixos/.tack/pins.lock.json` | Locked revisions, tags, versions, download URLs, and hashes (`narHash` / `sha256`). Written by `tack update`. | Yes |
| `nixos/.tack/default.nix` | `tack`-generated Nix resolver imported by `flake.nix`. Refreshed via `tack init --resolver`. | Yes |
| `nixos/.tack/.gitignore` | Ignores `/patched` and `/patched-*` working trees. | Yes |

### Pins Inventory

All 14 pins declared in `nixos/.tack/pins.toml` (11 flake inputs and 3 `fixed` upstream binary downloads), organized into three update-cadence groups (`system`, `apps`, `fast`):

| Pin | Group | Type | Source / Tracking | `follows` | `unpack` | Consumed by |
|---|---|---|---|---|---|---|
| `nixpkgs` | `system` | `flake` | `github:NixOS/nixpkgs/nixos-26.05` (branch) | — | — | System `pkgs` for `x1`; re-exported as `flake.nixpkgs` |
| `nixos-hardware` | `system` | `flake` | `github:NixOS/nixos-hardware` (default branch) | `nixpkgs = "nixpkgs"` | — | `modules/hosts/x1/configuration.nix` (`lenovo-thinkpad-x1-extreme`) |
| `disko` | `system` | `flake` | `github:nix-community/disko`, `tag = "v{version}"` | `nixpkgs = "nixpkgs"` | — | `modules/hosts/x1/configuration.nix`, `disko.nix` |
| `flake-parts` | `system` | `flake` | `github:hercules-ci/flake-parts` (default branch) | `nixpkgs-lib = "nixpkgs"` | — | `flake.nix`, `modules/flake-parts.nix` |
| `import-tree` | `system` | `flake` | `github:vic/import-tree`, `tag = "v{version}"` | — | — | `flake.nix` (auto-imports `modules/`) |
| `rex` | `apps` | `flake` | `https://pkgs.superlogical.com/rex/nix/stable.tar.gz` (channel tarball locked to immutable release URL) | `nixpkgs = "nixpkgs"` | — | `modules/rex.nix` (`nixosModules.default`) |
| `vortix` | `apps` | `flake` | `github:Harry-kp/vortix`, `tag = "v{version}"` | `nixpkgs = "nixpkgs"` | — | `modules/cli.nix` (`packages.<system>.vortix`) |
| `voxtype` | `apps` | `flake` | `github:peteonrails/voxtype`, `tag = "v{version}"` | `nixpkgs = "nixpkgs"` | — | `modules/apps.nix` (`packages.<system>.onnx`) |
| `luciole` | `apps` | `flake` | `github:noctalia-dev/luciole/cachix` (branch) | — | — | `modules/apps.nix` (`nixosModules.default`) |
| `tack` | `apps` | `flake` | `github:manic-systems/tack`, `tag = "v{version}"` | `nixpkgs = "nixpkgs-unstable"` | — | `modules/cli.nix` (`programs.tack.package`) |
| `nixpkgs-unstable` | `fast` | `flake` | `github:NixOS/nixpkgs/nixos-unstable` (branch) | — | — | `modules/tools.nix` (`packages.tools`) and `tack` pin |
| `helium` | `fast` | `fixed` | GitHub release tarball (`imputnet/helium-linux`), `tag = "helium-{version}-x86_64_linux.tar.xz"`, `tags_from` GitHub `releases/latest` API | — | `tarball` | `modules/pkgs/helium.nix` |
| `claude-desktop` | `fast` | `fixed` | Anthropic apt pool `.deb`, `tag = "claude-desktop_{version}_amd64.deb"`, `tags_from` apt `Packages` index | — | `file` | `modules/pkgs/claude-desktop.nix` |
| `grok-bot` | `fast` | `fixed` | Cursor download `.deb`, `tag = "stable/{commit}/linux/x64/grok-bot_{version}_amd64.deb"`, `tags_from` Cursor download API | — | `file` | `modules/pkgs/grok-bot.nix` |

For `fixed` pins, `inputs.<name>` evaluates to the fetched store path and `inputs._meta.<name>.version` holds the version matched by `tag`. Grouped pins flatten to top-level `inputs.<name>` and record their group in `inputs._meta.<name>.group`.

## Directory and Module Inventory

`inputs.import-tree ./modules` imports every `.nix` file under `nixos/modules/` (skipping any path containing `/_`).

### Flake Infrastructure

| File | Scope | Summary |
|---|---|---|
| `modules/flake-parts.nix` | Flake-wide | Imports `inputs.flake-parts.flakeModules.modules`, sets `systems = [ "x86_64-linux" ]`, exports `flake.nixpkgs = inputs.nixpkgs`. |

### Feature Modules (`modules/*.nix`)

Each file publishes a deferred NixOS module under `flake.modules.nixos.<name>`:

| File | Module name | Key options and packages |
|---|---|---|
| `modules/agentbox.nix` | `agentbox` | `boot.enableContainers`; NAT on `ve-*`; `systemd-networkd` ignores `ve-*` (`05-agentbox-veth`); nftables tables `agentbox` (blocks container traffic to host, peers, and RFC 1918/CGNAT/link-local) and `nixbld` (blocks `nixbld` download builds from host/LAN except `127.0.0.53:53`); `container@` caps (`MemoryMax = "12G"`, `TasksMax = 4096`, `CPUQuota = "600%"`); `devenv.cachix.org` substituter. |
| `modules/apps.nix` | `apps` | Imports `inputs.luciole.nixosModules.default` with `programs.luciole.enable`, `xdg.mime.defaultApplications."inode/directory" = "dev.noctalia.luciole.desktop"`, and `noctalia.cachix.org` substituter; GUI `environment.systemPackages`: `ghostty`, `kitty`, `alacritty`, `firefox`, `brave`, `google-chrome`, `packages.helium`, `packages.claude-desktop`, `packages.grok-bot`, `evince`, `ristretto`, `vlc`, `pavucontrol`, `easyeffects`, `udiskie`, `inputs.voxtype.packages.<system>.onnx`, `insync`, `obsidian`, `bitwarden-desktop`. |
| `modules/audio.nix` | `audio` | `security.rtkit.enable`; `services.pipewire` (ALSA, PulseAudio, JACK) with `module.x11.bell = false` to avoid PipeWire segfaults on XWayland exit. |
| `modules/boot.nix` | `boot` | `boot.loader.limine` (`maxGenerations = 10`, default 5s timeout); `boot.loader.efi.canTouchEfiVariables`; `boot.initrd.systemd.enable`; blacklists `pcspkr` and `snd_pcsp`; `hardware.enableRedistributableFirmware`. |
| `modules/cli.nix` | `cli` | `services.envfs.enable`; `programs.nix-ld.enable`; `programs.tack` (using `inputs.tack`); CLI system packages (`git`, `vim`, `gcc`, diagnostics, networking/storage tools, `restic`, `rclone`, `wireguard-tools`, `inputs.vortix`, `impala`, `yubikey-manager`, `jq`, `bubblewrap`, `socat`, `syncthing`, etc.). |
| `modules/desktop.nix` | `desktop` | `programs.sway` (GTK wrapper, `swaybg`/`swayidle`/`swaylock`/`grim`/`slurp`/`satty`/`wl-clipboard`/`brightnessctl`/`playerctl`/`libnotify`); `programs.uwsm`; `security.soteria` with `polkit-soteria` display-session wrapper; `programs.gpu-screen-recorder`; `xdg.portal.wlr` `slurp` screencast chooser; `programs.dconf` dark/Arc-Dark/Papirus-Dark/phinger-cursors/JetBrainsMono profile; `udisks2` and `gvfs`; `mako` and `vicinae` user services; Noto and JetBrainsMono Nerd fonts; Wayland utilities (`waybar`, `wl-clip-persist`, `wlsunset`, `wlr-randr`, `wtype`, `wev`, `wlogout`, `nwg-displays`, `nwg-look`, `xdg-utils`). |
| `modules/keys.nix` | `keys` | `services.pcscd` plus polkit rule allowing `config.my.user` smartcard access outside a login session; `gnome-keyring` (with `gcr-ssh-agent` disabled); `programs.ssh.startAgent`; `programs.gnupg.agent` with `pinentry-gnome3`. |
| `modules/laptop.nix` | `laptop` | `hardware.bluetooth` + `services.blueman`; `logind` power-key (ignore short press, poweroff long press) and lid-switch (suspend on battery, ignore on AC/docked) rules; `services.tlp` (`BAT0` 55/60% charge thresholds, `USB_EXCLUDE_BTUSB = 1`); `services.fwupd`. |
| `modules/locale.nix` | `locale` | `time.timeZone = "Europe/Warsaw"`; `i18n.defaultLocale = "en_US.UTF-8"` + `pl_PL.UTF-8`; console `pl` keymap and `ter-v24b` font with `earlySetup = true`. |
| `modules/networking.nix` | `networking` | `systemd-networkd` (`useDHCP = false`, `20-wired` metric 100, `25-wireless` metric 600, `wait-online.anyInterface = true`); `iwd`; nftables firewall (`extraInputRules = "ip saddr 192.168.0.0/16 accept"`); sysctl `arp_ignore = 1` and `arp_announce = 2`; `systemd-resolved` with `MulticastDNS = "no"`. |
| `modules/nix.nix` | `nix` | `nix.settings` (`experimental-features = [ "nix-command" "flakes" ]`, `auto-optimise-store = true`); `nixpkgs.config.allowUnfree = true`; `programs.nh` (`flake = "${config.users.users.${config.my.user}.home}/homelab/nixos"`, `clean.enable = true`, `dates = "weekly"`, `extraArgs = "--keep 10 --keep-since 14d --keep-one"`). Creates `nh-clean.timer`; `nix.gc.automatic` is `false`. |
| `modules/openssh.nix` | `openssh` | `services.openssh` (`PermitRootLogin = "no"`, `PasswordAuthentication = false`). |
| `modules/podman.nix` | `podman` | `virtualisation.podman` (`enable = true`, `dockerCompat = true`). |
| `modules/printing.nix` | `printing` | CUPS with `cups-brother-dcpt720dw`; declarative default printer `brother` via `hardware.printers`; Avahi (`nssmdns4 = true`, `openFirewall = true`). |
| `modules/rex.nix` | `rex` | Imports `inputs.rex.nixosModules.default`; runs `services.rex` as `config.my.user` (`socketMode = "0600"`) with built-in Tailscale (`hostname = "rex-${config.networking.hostName}"`), installs `rex` + `xterm-rex` terminfo + SSH terminfo guard, sets `REX_RUNTIME_DIR = "/run/rex"`, and restores `XDG_RUNTIME_DIR` to `/run/user/<uid>` in spawned shells. |
| `modules/syncthing.nix` | `syncthing` | Installs Syncthing user unit via `systemd.packages` and enables `systemd.user.services.syncthing` under `default.target` (starts at boot because `modules/user.nix` sets `linger = true`). |
| `modules/tools.nix` | `tools` | `perSystem.packages.tools`: `dotfiles-tools` `buildEnv` of 41 packages from `nixpkgs-unstable` (`allowUnfree = true`), including `mise`, `chezmoi`, `tmux`, `starship`, `fzf`, `zoxide`, `eza`, `bat` + `bat-extras`, `ripgrep`, `fd`, `dust`, `yazi-unwrapped`, `difftastic`, `neovim`, `tree-sitter`, `k9s`, `kubectl`, `awscli2`, `uv`, `ty`, `procs`, `gh`, `go`, `python3`, `nodejs`, `lazyssh`, `lazygit`, `lazyjournal`, `herdr`, `claude-code`, `antigravity-cli`, `pi-coding-agent`, wrapped `agent-browser` (unsets `LD_LIBRARY_PATH`), `rtk`, `devenv`. `flake.modules.nixos.tools` installs `packages.tools` and `packages.crib`. |
| `modules/user.nix` | `user` | Declares `options.my.user` (`lib.types.nonEmptyStr`, default `"mgajewskik"`); creates normal user in `wheel` with `shell = pkgs.zsh` and `linger = true` (starts the user systemd manager at boot so `default.target` user services such as `syncthing` run before login); enables `programs.zsh`. |

### Host Modules (`modules/hosts/x1/`)

All three files contribute to `flake.modules.nixos.x1`:

| File | Role | Key settings |
|---|---|---|
| `configuration.nix` | Host declaration and feature list | Defines `flake.nixosConfigurations.x1`; imports `inputs.disko.nixosModules.disko`, `inputs.nixos-hardware.nixosModules.lenovo-thinkpad-x1-extreme`, and all 18 feature modules; sets `networking.hostName = "x1"`, hibernation (`boot.resumeDevice = "/dev/mapper/root"`, `boot.kernelParams = [ "resume_offset=533760" ]`), `hardware.intelgpu.computeRuntime = "legacy"`, and `system.stateVersion = "26.05"` (immutable after install). Commented blocks document optional proprietary NVIDIA PRIME (`legacy_580`) and NFS `/mnt/backups`. |
| `disko.nix` | Disk layout and home snapper config | GPT on `/dev/nvme0n1`: 1 GiB vfat `ESP` (`/boot`, `umask=0077`) and LUKS2 `root` (`allowDiscards = true`) containing Btrfs subvolumes `@` (`/`), `@home` (`/home`), `@nix` (`/nix`), `@home_snapshots` (`/home/.snapshots`) mounted with `compress=zstd:1,noatime`, plus `@swap` (`/swap`, 35 GiB swapfile). Configures `services.snapper.configs.home` (manual snapshots only, `NUMBER_LIMIT = 10`). |
| `hardware.nix` | Hardware scan module | Imports `installer/scan/not-detected.nix`; sets initrd modules (`xhci_pci`, `nvme`, `usb_storage`, `sd_mod`), `boot.kernelModules = [ "kvm-intel" ]`, `nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux"`, and Intel CPU microcode updates. |

### Local Packages (`modules/pkgs/`)

Each file defines `perSystem.packages.<name>` via `pkgs.callPackage`. None of the four derivations declare `meta.license`.

| File | Package | Version source | Packaging method | Installed by |
|---|---|---|---|---|
| `claude-desktop.nix` | `claude-desktop` | Tack `fixed` pin (`inputs.claude-desktop`, `inputs._meta.claude-desktop.version`) | Extracts `.deb` via `dpkg-deb --fsys-tarfile \| tar` without setuid bits; wraps in `buildFHSEnv` with `qemu_kvm`, `virtiofsd`, and Debian-named `OVMF` links. | `modules/apps.nix` |
| `crib.nix` | `crib` | Hardcoded `version = "0.10.0"` + `fetchurl` `hash` (discontinued upstream; not a tack pin) | `stdenvNoCC.mkDerivation` installing `crib` to `$out/bin/crib`. | `modules/tools.nix` |
| `grok-bot.nix` | `grok-bot` | Tack `fixed` pin (`inputs.grok-bot`, `inputs._meta.grok-bot.version`) | Unpacks `.deb` with `dpkg-deb -x`; wraps in `buildFHSEnv`. | `modules/apps.nix` |
| `helium.nix` | `helium` | Tack `fixed` pin (`inputs.helium`, `inputs._meta.helium.version`, `unpack = "tarball"`) | Copies unpacked tarball; wraps `helium-wrapper` in `buildFHSEnv` as `helium-browser`. | `modules/apps.nix` |

## `x1` Filesystem Map and Ownership Boundaries

### Filesystem Map

| Path | Backing / Mechanism | Contents |
|---|---|---|
| `/nix/store` | `@nix` Btrfs subvolume (read-only) | Built derivations, packages, configs, and system closures. |
| `/nix/var/nix/profiles/system` | `@nix` | Symlink chain to numbered system generations (`system-N-link`). |
| `/nix/var/nix/gcroots` | `@nix` | GC roots protecting referenced store paths from cleanup. |
| `/run/current-system` | tmpfs symlink | Active system generation; `/run/current-system/sw/bin` holds system binaries. |
| `/run/booted-system` | tmpfs symlink | Generation whose kernel booted the current session. |
| `/run/wrappers/bin` | tmpfs | Setuid/capability wrappers (`sudo`, `ping`, etc.), ahead of `/run/current-system/sw/bin` on `PATH`. |
| `/etc` | `@` + `/etc/static` -> `/nix/store/...-etc/etc` | Managed files are symlinks into `/etc/static` (or store-backed copies when a mode is required); mutable files include `passwd`, `shadow`, `group`, `machine-id`, `ssh/ssh_host_*`, and `NIXOS`. |
| `/boot` | 1 GiB vfat ESP (`partlabel disk-main-ESP`) | `limine/limine.conf` and per-generation kernels/initrds (up to 10 entries). |
| `/swap/swapfile` | `@swap` subvolume (uncompressed) | 35 GiB swapfile backing hibernation (`resume_offset=533760`). |
| `/bin`, `/usr/bin` | `services.envfs` (FUSE) | Resolves `/bin/sh`, `/bin/bash`, `/usr/bin/env`, and other hardcoded executable paths from caller `PATH`. |
| `/lib64/ld-linux-x86-64.so.2` | `programs.nix-ld` | Dynamic loader shim reading `NIX_LD` and `NIX_LD_LIBRARY_PATH` for unpatched Linux ELF binaries. |

There is no `/etc/nixos`; the authoritative flake path on `x1` is `~/homelab/nixos` (exported as `NH_FLAKE`).

### Ownership Boundaries

| Layer | Owner | Scope on `x1` |
|---|---|---|
| OS, services, and global tools | NixOS flake (`nixos/`) | Kernel, bootloader, networking, firewall, systemd system units, GUI apps, and global CLI tools (`modules/tools.nix` + `packages.crib`). |
| User dotfiles and user session config | `chezmoi` dotfiles | `~/.zshrc`, `~/.config/*` (Sway, waybar, starship, `mise` settings without global `[tools]`), user systemd units in `~/.config/systemd/user`. |
| Per-project dev environments | Project `mise.toml`, flake `devShell`, `devenv`, or agent containers | Project-local toolchains, services, and isolated containers; see [Development Environments](../explanation/dev-environments.md) and [nixos/devenv/README.md](../../nixos/devenv/README.md). |
| Unmanaged host state | Local host (manual backup / `snapper`) | `/home` user data (`snapper` manual snapshots in `/home/.snapshots`), `/var/lib/bluetooth`, `/var/lib/cups`, `/var/lib/iwd`, `/var/lib/nixos` (UID/GID allocations — never delete), `/var/lib/rex` (Rex session state and embedded Tailscale node identity), `/etc/shadow`, `/etc/ssh/ssh_host_*`, `/var/log/journal`. |

## Flake Evaluation Rules That Bite

- **New files must be tracked by Git.** In a Git repository, Nix copies only tracked files into the store. Run `git add` on any new module under `nixos/modules/` or new file under `nixos/.tack/` before evaluating or rebuilding. Staging is sufficient; committing is not required.
- **Flake evaluation is pure.** Flakes cannot read paths outside the repository tree, arbitrary environment variables, or the network without explicit impurity flags.
- **Every `.nix` file under `modules/` is imported as a flake-parts module.** `import-tree` loads all `.nix` files recursively. Bare NixOS modules or raw package recipes fail at flake-parts evaluation unless wrapped in `flake.modules.nixos.<name>` or `perSystem.packages.<name>`. Prefix a file or directory with `_` (`/_`) to exclude it from `import-tree`.
- **Define `nixosConfigurations.<name>` once.** Host outputs are single values, not mergeable modules. Multiple files may contribute to `flake.modules.nixos.<name>`, which merges as a deferred module.
- **No `specialArgs`.** Modules that need flake inputs or `self` accept `{ inputs, self, ... }:` at the outer flake-parts layer and reference them lexically inside the inner NixOS module.
- **`imports` cannot depend on `config`.** Conditional `imports` cause infinite recursion. Exclude a feature by omitting its name from the host's `imports` list.
- **Avoid duplicate binaries across modules or branches.** Sibling module imports concatenate list options in reverse order; colliding binaries in `environment.systemPackages` are ignored silently (`colliding subpath`). Never install the same program from both `nixpkgs` and `nixpkgs-unstable`.

## Documentation Sources

### Offline on `x1`

`x1` leaves `documentation.*` at NixOS defaults: `documentation.nixos.enable = true` and `documentation.man.enable = true`; `documentation.man.cache.enable`, `documentation.dev.enable`, and `documentation.nixos.includeAllModules` are `false`.

| Command | Provides |
|---|---|
| `man configuration.nix` | All NixOS options for the pinned `nixpkgs` revision (excludes external modules such as `disko` and `nixos-hardware`). |
| `man nixos-rebuild` | Subcommands and flags of `nixos-rebuild-ng`. |
| `nixos-help` | Local HTML NixOS manual. |
| `man nix.conf` / `nix config show` | Nix settings reference and active effective values. |
| `nix <subcommand> --help` / `man nix3-*` | Manual pages for new CLI commands (`nix3-flake`, `nix3-env-shell`, `nix3-store-gc`). |
| `man nix-store` / `man nix-collect-garbage` | Manual pages for legacy store commands. |
| `nixos-rebuild repl --flake ~/homelab/nixos#x1` | Interactive access to `config`, `options`, `pkgs`, and `lib` (`options.<path>.declarations` locates defining modules). |
| `nix eval --raw ~/homelab/nixos#nixosConfigurations.x1.pkgs.path` | Store path of the exact pinned `nixpkgs` source tree (`nixos/modules/`, `pkgs/by-name/`, `lib/`). |

### Online References

| Source | Scope |
|---|---|
| [NixOS Manual](https://nixos.org/manual/nixos/stable/) · [Options](https://nixos.org/manual/nixos/stable/options) · [Release Notes](https://nixos.org/manual/nixos/stable/release-notes) | System administration, module authoring, and stable-branch option specs. |
| [Nix Reference Manual](https://nix.dev/manual/nix/stable/) | Expression language, builtins, store architecture, CLI reference, and `nix.conf`. |
| [Nixpkgs Manual](https://nixos.org/manual/nixpkgs/stable/) | `stdenv` phases, fetchers, trivial builders, and `.override` / `.overrideAttrs`. |
| [search.nixos.org Packages (26.05)](https://search.nixos.org/packages?channel=26.05) · [Options (26.05)](https://search.nixos.org/options?channel=26.05) | Package attribute lookup and option source links on channel `26.05`. |
| [noogle.dev](https://noogle.dev/) | Searchable `builtins` and `lib` function signatures and examples. |
| [mynixos.com](https://mynixos.com/) | Option browser including external flake modules such as `disko`. |
| [NixOS Wiki](https://wiki.nixos.org/wiki/NixOS) | Topic recipes (verify option names against `man configuration.nix` or pinned source). |
| [tack Documentation](https://docs.manic.systems/tack) | `pins.toml` schema, CLI commands, and resolver reference. |
| [nixos-hardware (`x1-extreme`)](https://github.com/NixOS/nixos-hardware/tree/master/lenovo/thinkpad/x1-extreme) · [disko Docs](https://github.com/nix-community/disko/blob/master/docs/INDEX.md) | Upstream modules imported by `x1`. |
