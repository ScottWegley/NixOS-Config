{
  pkgs,
  bizhawk,
  userName,
  ...
}: let
  # Custom packages
  linuxArctisManager = pkgs.callPackage ../pkgs/linuxArctisManager.nix {};
  pkhex = pkgs.callPackage ../pkgs/pkhex.nix {};
  helium = pkgs.callPackage ../pkgs/helium.nix {};

  # Tool groups
  coreTools = with pkgs; [
    alejandra
    git
    wget
    gh
    sbctl
  ];

  browsers = [
    pkgs.floorp-bin
    helium
  ];

  communication = with pkgs; [
    proton-pass
    proton-vpn
    filezilla
  ];

  media = with pkgs; [
    # nixpkgs default electron (43.8.3) has a renderer_init regression that
    # crashes Obsidian before its code runs ("Cannot read properties of undefined"
    # (reading 'defineProperty') in web-frame.ts). Override to electron_44 (44.9.3).
    (obsidian.override { electron = electron_44; })
    qbittorrent
    vlc
    gparted-full
    # Vesktop is wrapped to force X11 on Wayland+NVIDIA (see wrapper below).
    vesktopWrapper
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

  customApps = [pkgs.pokefinder linuxArctisManager pkhex];

  obsStudioWrapper = pkgs.writeShellScriptBin "obs-studio" ''
    export __NV_DISABLE_EXPLICIT_SYNC=1
    exec ${pkgs.obs-studio}/bin/obs "$@"
  '';

  # Workaround for NVIDIA explicit-sync rendering bug (frozen/stale video,
  # e.g. Discord screen shares) on X11 with the proprietary driver.
  discordWrapper = pkgs.writeShellScriptBin "discord" ''
    export __NV_DISABLE_EXPLICIT_SYNC=1
    exec ${pkgs.discord}/bin/discord "$@"
  '';

  # Workaround for Vesktop blackscreening on GNOME Wayland + NVIDIA: Electron's
  # Ozone auto-selects the Wayland platform, which is incompatible with Vulkan
  # ("'--ozone-platform=wayland' is not compatible with Vulkan"), leaving a
  # black window. Force X11 (via XWayland) so it renders like the other NVIDIA
  # apps on this box.
  vesktopWrapper = pkgs.writeShellScriptBin "vesktop" ''
    export __NV_DISABLE_EXPLICIT_SYNC=1
    exec ${pkgs.vesktop}/bin/vesktop --ozone-platform=x11 "$@"
  '';
in {
  imports = [
    # ./nvim.nix
  ];

  home = {
    username = userName;
    homeDirectory = "/home/${userName}";
  };

  # The wrappers above replace the packaged binaries, so the .desktop files
  # shipped inside pkgs.discord / pkgs.obs-studio (Exec=Discord / Exec=obs)
  # are never installed. Register our own entries pointing at the wrappers.
  xdg.desktopEntries = {
    discord = {
      name = "Discord";
      genericName = "Instant Messenger";
      comment = "All-in-one cross-platform voice and text chat for gamers";
      exec = "${discordWrapper}/bin/discord %U";
      icon = "${pkgs.discord}/share/icons/hicolor/256x256/apps/discord.png";
      categories = ["Network" "InstantMessaging"];
      mimeType = ["x-scheme-handler/discord"];
      settings.StartupWMClass = "discord";
    };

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
    # Vesktop: point the menu at the X11-forcing wrapper so it renders on
    # Wayland+NVIDIA instead of blackscreening. Icon lives in the real package.
    vesktop = {
      name = "Vesktop";
      genericName = "Internet Messenger";
      comment = "Alternative Discord client with Vencord built-in";
      exec = "${vesktopWrapper}/bin/vesktop %U";
      icon = "${pkgs.vesktop}/share/icons/hicolor/256x256/apps/vesktop.png";
      categories = ["Network" "InstantMessaging" "Chat"];
      settings.StartupWMClass = "Vesktop";
    };  };

  programs.vscode.enable = true;
  programs.calibre.enable = true;
  programs.fastfetch.enable = true;
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
  };
  services.ssh-agent.enable = true;

  home.packages = pkgs.lib.concatLists [
    coreTools
    browsers
    communication
    media
    userTools
    customApps
    # Discord from stable nixpkgs (nixos-25.11) instead of unstable, wrapped for NVIDIA
    [obsStudioWrapper discordWrapper]
  ];

  systemd.user.services.arctis-manager = {
    Unit = {
      Description = "Linux Arctis Manager daemon";
      After = ["graphical-session.target"];
      Wants = ["graphical-session.target"];
      PartOf = ["graphical-session.target"];
    };
    Service = {
      Type = "simple";
      ExecStart = "${linuxArctisManager}/bin/lam-daemon";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  systemd.user.services.lock-after-boot = {
    Unit = {
      Description = "Lock screen once after boot and autologin";
      After = ["graphical-session.target"];
      Wants = ["graphical-session.target"];
      PartOf = ["graphical-session.target"];
      ConditionPathExists = "!%t/lock-after-boot-done";
    };
    Service = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "lock-after-boot" ''
        # Log everything for debugging
        exec > /tmp/lock-after-boot.log 2>&1
        set -x
        echo "=== Service started at $(date) ==="
        if ${pkgs.dbus}/bin/dbus-send --session --dest=org.gnome.ScreenSaver \
             --type=method_call /org/gnome/ScreenSaver org.gnome.ScreenSaver.Lock; then
          echo "Locked via ScreenSaver"
        elif ${pkgs.dbus}/bin/dbus-send --session --dest=org.gnome.Shell \
             --type=method_call /org/gnome/Shell org.gnome.Shell.Eval \
             string:'Main.shellDBusService.LockScreen()'; then
          echo "Locked via Shell"
        else
          ${pkgs.systemd}/bin/loginctl lock-session "$XDG_SESSION_ID"
          echo "Locked via loginctl"
        fi

        marker="$XDG_RUNTIME_DIR/lock-after-boot-done"
        touch "$marker"
        echo "Marker created at $(date)"
      '';
      RemainAfterExit = "no";
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  programs.git.enable = true;
  systemd.user.startServices = "sd-switch";
  home.stateVersion = "25.11";
}
