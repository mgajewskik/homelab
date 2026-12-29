{ inputs, self, ... }:
{
  flake.modules.nixos.apps =
    { pkgs, ... }:
    let
      packages = self.packages.${pkgs.stdenv.hostPlatform.system};
      pkgsUnstable = import inputs.nixpkgs-unstable {
        inherit (pkgs.stdenv.hostPlatform) system;
        config.allowUnfree = true;
      };
      # nixpkgs 26.11's cargo-setup-hook sets RUSTONIG_SYSTEM_LIBONIG=1, but upstream voxtype's
      # nix/packages.nix (v1.4.5) omits oniguruma from voxtype-onnx's buildInputs, breaking onig_sys.
      # Drop this override once upstream voxtype adds oniguruma to onnxUnwrapped.
      voxtypeOnnx =
        (inputs.voxtype.overlays.default (
          pkgs
          // {
            rustPlatform = pkgs.rustPlatform // {
              buildRustPackage =
                args:
                pkgs.rustPlatform.buildRustPackage (
                  if (args.pname or "") == "voxtype-onnx" then
                    args // { buildInputs = (args.buildInputs or [ ]) ++ [ pkgs.oniguruma ]; }
                  else
                    args
                );
            };
          }
        ) pkgs).voxtypePackages.onnx;
    in
    {
      imports = [ inputs.luciole.nixosModules.default ];

      programs.luciole.enable = true;

      xdg.mime.defaultApplications = {
        "inode/directory" = "dev.noctalia.luciole.desktop";
      };

      nix.settings = {
        extra-substituters = [ "https://noctalia.cachix.org" ];
        extra-trusted-public-keys = [
          "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
        ];
      };

      environment.systemPackages = with pkgs; [
        ghostty
        kitty
        alacritty
        firefox
        brave
        google-chrome
        packages.helium
        pkgsUnstable.antigravity-hub
        packages.grok-bot
        evince
        ristretto
        vlc
        pavucontrol
        easyeffects
        udiskie
        voxtypeOnnx
        insync
        obsidian
        bitwarden-desktop
      ];
    };
}
