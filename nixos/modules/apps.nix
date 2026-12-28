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
        inputs.voxtype.packages.${pkgs.stdenv.hostPlatform.system}.onnx
        insync
        obsidian
        bitwarden-desktop
      ];
    };
}
