{ inputs, ... }:
{
  flake.modules.nixos.rex =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [ inputs.rex.nixosModules.default ];

      services.rex = {
        enable = true;
        user = config.my.user;
        group = config.users.users.${config.my.user}.group;
        socketMode = "0600";
        tailscale = {
          enable = true;
          hostname = "rex-${config.networking.hostName}";
        };
      };

      environment.variables.REX_RUNTIME_DIR = "/run/rex";

      # rex.nixosModules.default sets XDG_RUNTIME_DIR=/run/rex (mode 0750) for its default
      # system user; child shells inherit it, so programs.ssh.startAgent points SSH_AUTH_SOCK
      # at /run/rex/ssh-agent and user-manager tools miss /run/user/<uid>. Restore it before
      # ssh.nix's extraInit while keeping REX_RUNTIME_DIR=/run/rex. Drop if upstream stops
      # overriding XDG_RUNTIME_DIR for non-system users.
      environment.extraInit = lib.mkBefore ''
        if [ "''${XDG_RUNTIME_DIR:-}" = "/run/rex" ]; then
          _rex_user_runtime="/run/user/$(${pkgs.coreutils}/bin/id -u)"
          if [ -d "$_rex_user_runtime" ]; then
            export XDG_RUNTIME_DIR="$_rex_user_runtime"
          fi
          unset _rex_user_runtime
        fi
      '';
    };
}
