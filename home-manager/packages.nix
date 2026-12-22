# Package groups, the OBS wrapper, and its desktop entry. The `basalt` CLI
# wrapper lives in basalt.nix next to the Basalt user service.
#
# Custom packages (floorp, helium, linuxArctisManager, pkhex, basalt) come from
# the `additions` overlay (pkgs/default.nix), so they are available as
# pkgs.<name> here — do not callPackage them again.
{pkgs, ...}: let
  # The wrapper below replaces the packaged binary, so the .desktop file shipped
  # inside pkgs.obs-studio (Exec=obs) is never installed. Register our own entry
  # pointing at the wrapper. Discord uses the overlaid `pkgs.discord` (unstable +
  # overlay) and does not install a .desktop file — that entry lives in
  # nixos/sysapps/discord.nix.
  obsStudioWrapper = pkgs.writeShellScriptBin "obs-studio" ''
    export __NV_DISABLE_EXPLICIT_SYNC=1
    exec ${pkgs.obs-studio}/bin/obs "$@"
  '';

  # Cohesive package groups
  development = with pkgs; [
    alejandra
    git
    wget
    gh
  ];

  browsers = [
    pkgs.floorp
    pkgs.helium
  ];

  networkMessaging = with pkgs; [
    proton-pass
    proton-vpn
    filezilla
  ];

  productivity = with pkgs; [
    obsidian
    localsend
  ];

  mediaCreation = with pkgs; [
    qbittorrent
    vlc
    kdePackages.kdenlive
    lmstudio
  ];

  system = with pkgs; [
    sbctl
    polychromatic
    razergenie
    qdirstat
    gsettings-desktop-schemas
    gparted-full
    unrar
  ];

  gamingEmulation = with pkgs; [
    eden
    dolphin-emu
  ];

  customApps = [
    pkgs.pokefinder
    pkgs.linuxArctisManager
    pkgs.pkhex
    pkgs.omnircm
  ];
in {
  xdg.desktopEntries = {
    obs-studio = {
      name = "OBS Studio";
      genericName = "Streaming/Recording Software";
      comment = "Free and Open Source Streaming/Recording Software";
      exec = "${obsStudioWrapper}/bin/obs-studio %U";
      icon = "${pkgs.obs-studio}/share/icons/hicolor/scalable/apps/com.obsproject.Studio.svg";
      categories = ["AudioVideo" "Recorder"];
      startupNotify = true;
      settings.StartupWMClass = "obs";
    };
  };

  home.packages = pkgs.lib.concatLists [
    development
    browsers
    networkMessaging
    productivity
    mediaCreation
    system
    gamingEmulation
    customApps
    [obsStudioWrapper]
  ];
}
