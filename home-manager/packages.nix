# Package groups, the OBS wrapper, and its desktop entry. The `ingine` CLI
# wrapper lives in ingine.nix next to the ingine user service.
#
# Custom packages (floorp, helium, linuxArctisManager, pkhex, ingine) come from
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

  # Tool groups
  coreTools = with pkgs; [
    alejandra
    git
    wget
    gh
    sbctl
  ];

  browsers = [
    pkgs.floorp
    pkgs.helium
  ];

  communication = with pkgs; [
    proton-pass
    proton-vpn
    filezilla
  ];

  media = with pkgs; [
    obsidian
    qbittorrent
    vlc
    gparted-full
  ];

  userTools = with pkgs; [
    polychromatic
    razergenie
    qdirstat
    gsettings-desktop-schemas
    kdePackages.kdenlive
    localsend
    eden
    dolphin-emu
    unrar
    lmstudio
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
    coreTools
    browsers
    communication
    media
    userTools
    customApps
    [obsStudioWrapper]
  ];
}
