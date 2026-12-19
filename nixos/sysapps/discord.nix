# discord.nix — Discord (overlaid in overlays/default.nix to fix its updater +
# stage-modules handling) and Vesktop (from pkgs.stable). The overlaid discord
# does not install a .desktop file, so we register one here.
{pkgs, ...}: let
  discordDesktopEntry = pkgs.writeTextFile {
    name = "discord-desktop-entry";
    destination = "/share/applications/discord.desktop";
    text = ''
      [Desktop Entry]
      Type=Application
      Name=Discord
      GenericName=Instant Messenger
      Comment=All-in-one cross-platform voice and text chat for gamers
      Exec=${pkgs.discord}/bin/Discord --url -- %u
      Icon=discord
      Terminal=false
      Categories=Network;InstantMessaging;
      MimeType=x-scheme-handler/discord;
      StartupWMClass=discord
    '';
  };
in {
  environment.systemPackages = [
    discordDesktopEntry
    pkgs.discord
    pkgs.stable.vesktop
  ];
}
