# home.nix — user-level Home Manager configuration.
#
# Split into focused modules (same output as before):
#   packages.nix — package groups, the OBS wrapper and its desktop entry
#   services.nix — systemd user services (arctis-manager, lock-after-boot)
#   ingine.nix   — the ingine inference API: env-driven launcher/service + CLI
{
  pkgs,
  userName,
  ...
}: {
  imports = [
    ./packages.nix
    ./services.nix
    ./ingine.nix
  ];

  home = {
    username = userName;
    homeDirectory = "/home/${userName}";
  };

  programs.vscode.enable = true;
  programs.calibre.enable = true;
  programs.fastfetch.enable = true;
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
  };
  services.ssh-agent.enable = true;

  programs.git.enable = true;

  systemd.user.startServices = "sd-switch";
  home.stateVersion = "25.11";
}
