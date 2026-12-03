# Extend the NixOS flake

## Info

| Outcome | Target | Tools / Access | Updated |
|---|---|---|---|
| Edit settings, add packages, modules, hosts, or custom packages cleanly | `nixos/modules/` and `nixos/.tack/` | `git`, `nix`, `mise`, `tack`, `nh` or `nixos-rebuild` | 2026-12-01 |

## Prerequisites

- Repository checked out at `~/homelab`.
- Every `.nix` file under `nixos/modules/` is auto-imported as a `flake-parts` module by `import-tree` (paths containing `/_` are skipped), and every new file must be staged with `git add` before Nix can evaluate it.
- Architecture and file layout background: [Dendritic flake architecture](../explanation/dendritic-flake-architecture.md) and [NixOS flake reference](../reference/nixos-flake.md).

## Steps

### Change an existing setting

1. From the repository root (`~/homelab`), locate the module that sets the option using `rg` or `nix eval`:

   ```sh
   rg 'services.tlp' nixos/modules
   nix eval --json ./nixos#nixosConfigurations.x1.options.services.tlp.settings.definitionsWithLocations
   ```

2. Edit the value in that feature module, run `mise run checks` from `~/homelab`, and switch on `x1` (see [Operate a NixOS host](./operate-nixos-host.md)).

### Add a package

1. Find the nixpkgs attribute name first:

   ```sh
   nix search nixpkgs <name>
   ```

2. Add the package in one place only. Do not list the same program in both stable `systemPackages` and `nixos/modules/tools.nix`: NixOS merges package lists with collisions ignored, so one branch wins silently. (If you want to add a per-user CLI or standalone GUI app imperatively without rebuilding the host, use [Manage packages with nix profile](./manage-nix-profile.md) instead.)

   - **Stable system package:** add its attribute name to `environment.systemPackages` in the matching feature module (`nixos/modules/cli.nix` for CLI tools, `nixos/modules/apps.nix` for GUI apps, `nixos/modules/desktop.nix` for desktop utilities).
   - **Unstable global CLI tool (shared with agent containers):** add its attribute name to `packages.tools` (`pkgsUnstable.buildEnv`) in `nixos/modules/tools.nix`.
   - **Single unstable package for one feature only:** take it from `inputs.nixpkgs-unstable` inside that feature module:

     ```nix
     { inputs, ... }:
     {
       flake.modules.nixos.cli =
         { pkgs, ... }:
         let
           unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
         in
         {
           environment.systemPackages = [
             pkgs.git
             unstable.opentofu
           ];
         };
     }
     ```

     `legacyPackages` does not enable `allowUnfree`. For an unfree unstable package, import `inputs.nixpkgs-unstable` with `config.allowUnfree = true` as `nixos/modules/tools.nix` does.

### Add a new feature module

1. Create `nixos/modules/<feature>.nix` exporting a named NixOS module under `flake.modules.nixos.<feature>`:

   ```nix
   {
     flake.modules.nixos.gaming = {
       programs.steam.enable = true;
     };
   }
   ```

   Wrap the inner set in `{ pkgs, ... }:` when it needs `pkgs`, `config`, or `lib`. Wrap the outer set in `{ inputs, self, ... }:` when it needs flake inputs or `self.packages`.

2. Add `<feature>` to the `with self.modules.nixos; [ ... ]` list in `nixos/modules/hosts/<host>/configuration.nix`.
3. Stage the new file from `~/homelab`:

   ```sh
   git add nixos/modules/<feature>.nix
   ```

### Remove a feature from a host

1. Delete the feature name from `imports` in `nixos/modules/hosts/<host>/configuration.nix`.
2. Keep `nixos/modules/<feature>.nix` if other hosts use it, or delete it once unused.

### Override a setting for one host

- To override a shared feature value for a single host, set it with `lib.mkForce` inside `nixos/modules/hosts/<host>/configuration.nix` (adding `{ lib, ... }:` to the host module):

  ```nix
  flake.modules.nixos.x1 =
    { lib, ... }:
    {
      services.tlp.settings.STOP_CHARGE_THRESH_BAT0 = lib.mkForce 80;
    };
  ```

- If most hosts need different values, set `lib.mkDefault` in the shared feature or move the option into each host's `configuration.nix`.

### Add a new host

1. On the new machine, generate its hardware configuration (omit `--no-filesystems` if not using `disko`):

   ```sh
   nixos-generate-config --show-hardware-config --no-filesystems
   ```

2. Create `nixos/modules/hosts/<name>/hardware.nix` wrapping the generated output in `flake.modules.nixos.<name>`:

   ```nix
   {
     flake.modules.nixos.<name> =
       { config, lib, modulesPath, ... }:
       {
         imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];
         nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
       };
   }
   ```

3. If using `disko`, create `nixos/modules/hosts/<name>/disko.nix` defining `flake.modules.nixos.<name> = { disko.devices = ...; };`.
4. Create `nixos/modules/hosts/<name>/configuration.nix` declaring `flake.nixosConfigurations.<name>` and selecting features from `self.modules.nixos` (include `inputs.disko.nixosModules.disko` if using `disko`):

   ```nix
   { inputs, self, ... }:
   {
     flake.nixosConfigurations.<name> = inputs.nixpkgs.lib.nixosSystem {
       modules = [ self.modules.nixos.<name> ];
     };

     flake.modules.nixos.<name> = {
       imports = with self.modules.nixos; [
         nix
         boot
         networking
         openssh
         locale
         user
         cli
         tools
       ];

       networking.hostName = "<name>";
       system.stateVersion = "26.05";
     };
   }
   ```

   Do not edit `nixos/flake.nix`; `import-tree` discovers the new folder automatically. Set `system.stateVersion` once to the NixOS release installed on the host and leave it unchanged thereafter.

5. From the repository root (`~/homelab`), stage the new host directory, check evaluation, and test-build it:

   ```sh
   git add nixos/modules/hosts/<name>
   mise run checks
   nixos-rebuild build --flake ./nixos#<name>
   ```

### Package an app outside nixpkgs

Choose between the two patterns used under `nixos/modules/pkgs/`:

1. **Tack `fixed` pin (actively updated vendor apps, as in `helium.nix`, `claude-desktop.nix`, and `grok-bot.nix`):**
   - Add a `type = "fixed"` pin with `url`, `unpack` (`"tarball"` or `"file"`), `tag`, and `tags_from` to `nixos/.tack/pins.toml`, then run `cd ~/homelab/nixos && tack update <name>` (see [Manage NixOS flake inputs with tack](./manage-flake-inputs.md)).
   - Create `nixos/modules/pkgs/<name>.nix` reading `inputs.<name>` and `inputs._meta.<name>.version` inside `perSystem`:

     ```nix
     { inputs, ... }:
     {
       perSystem =
         { pkgs, ... }:
         {
           packages.<name> = pkgs.callPackage (
             { stdenvNoCC, buildFHSEnv, appimageTools }:
             let
               inherit (inputs._meta.<name>) version;
               unpacked = stdenvNoCC.mkDerivation {
                 pname = "<name>-unpacked";
                 inherit version;
                 src = inputs.<name>;
                 dontFixup = true;
                 installPhase = "cp -a . $out";
               };
             in
             buildFHSEnv (
               appimageTools.defaultFhsEnvArgs
               // {
                 pname = "<name>";
                 inherit version;
                 runScript = "${unpacked}/<binary>";
               }
             )
           ) { };
         };
     }
     ```

   - Bump future versions with `cd ~/homelab/nixos && tack update <name>`.

2. **Direct `fetchurl` (static or discontinued releases, as in `crib.nix`):**
   - Create `nixos/modules/pkgs/<name>.nix` with `version` and `fetchurl`:

     ```nix
     {
       perSystem =
         { pkgs, ... }:
         {
           packages.<name> = pkgs.callPackage (
             { stdenvNoCC, fetchurl }:
             stdenvNoCC.mkDerivation rec {
               pname = "<name>";
               version = "0.10.0";
               src = fetchurl {
                 url = "https://example.com/<name>-v${version}.tar.gz";
                 hash = "";
               };
               installPhase = "install -Dm755 <name> $out/bin/<name>";
             }
           ) { };
         };
     }
     ```

   - To fill or bump `hash`, update `version`, set `hash = "";`, run `nix build ./nixos#<name>` (or `nix store prefetch-file --json "<url>" | jq -r .hash`), and copy the `sha256-...` value into `hash`.

`perSystem`'s default `pkgs` does not enable `allowUnfree`. If a recipe depends on an unfree nixpkgs package, import `inputs.nixpkgs` with `config.allowUnfree = true` (as `nixos/modules/tools.nix` does for `pkgsUnstable`).

3. From the repository root (`~/homelab`), stage the package file, build it standalone, and add `packages.<name>` to `nixos/modules/apps.nix` or `nixos/modules/tools.nix` (both already bind `packages = self.packages.${pkgs.stdenv.hostPlatform.system}`):

   ```sh
   git add nixos/modules/pkgs/<name>.nix
   nix build ./nixos#<name>
   ```

### Common host edits

- **Open a firewall port** (in `nixos/modules/networking.nix` or a feature/host module; note `networking.nix` already allows `192.168.0.0/16` via `extraInputRules`):

  ```nix
  networking.firewall.allowedTCPPorts = [ 8080 ];
  networking.firewall.allowedUDPPorts = [ 51820 ];
  ```

- **Add a systemd oneshot service with a timer:**

  ```nix
  systemd.services.backup-docs = {
    description = "Copy documents to backup";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ pkgs.rsync ];
    serviceConfig = {
      Type = "oneshot";
      User = "mgajewskik";
    };
    script = "rsync -a /home/mgajewskik/docs/ /mnt/backups/docs/";
    startAt = "daily";
  };
  ```

- **Add a graphical-session user service:**

  ```nix
  systemd.user.services.my-service = {
    wantedBy = [ "graphical-session.target" ];
    serviceConfig.ExecStart = "${pkgs.foo}/bin/foo";
  };
  ```

- **Keep secrets out of `nixos/`:** Nix copies every Git-tracked file in the repo into the world-readable `/nix/store`. Reference secrets by external runtime path (for example `"/var/lib/secrets/<name>"`).

### Validate before rebuilding

From the repository root (`~/homelab`):

```sh
git add -A nixos
mise run checks
```

Then preview and switch following [Operate a NixOS host](./operate-nixos-host.md).

## If a step fails

- `undefined variable '<feature>'` or a new file has no effect: stage the new file with `git add nixos/modules/<path>` from `~/homelab`.
- `The option 'services' does not exist`: you placed a bare NixOS module under `nixos/modules/` instead of wrapping it in `flake.modules.nixos.<name> = ...;`.
- Conflicting option definitions: locate both definitions with `definitionsWithLocations` and resolve with `lib.mkForce` or by removing one definition. See [Debug NixOS configuration and host issues](./debug-nixos.md).

## Checks

- From `~/homelab`: `mise run checks` exits `0`.
- From `~/homelab`: `nix eval ./nixos#packages.x86_64-linux --apply builtins.attrNames` lists any newly added custom package.
- From `~/homelab`: `nix eval ./nixos#nixosConfigurations.<host>.config.<option>` returns the expected value.
- On the host after firewall changes: `sudo nft list table inet nixos-fw` shows the expected port rule.
