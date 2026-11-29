{
  pkgs,
  bizhawk,
  userName,
  inputs,
  ...
}: let
  # Custom packages
  linuxArctisManager = pkgs.callPackage ../pkgs/linuxArctisManager.nix {};
  pkhex = pkgs.callPackage ../pkgs/pkhex.nix {};
  helium = pkgs.callPackage ../pkgs/helium.nix {};

  # Ingine: C++/CUDA engine serving abliterated Inkling-2-Mini on the RTX 5090.
  # Built from our own pkgs/ definition (see flake.nix); the ~20 GB model is
  # downloaded hash-verified into the user's home dir at first start, not baked
  # into the Nix store.
  ingine = pkgs.callPackage ../pkgs/ingine.nix {
    inherit pkgs;
    ingineSrc = inputs.ingine;
  };

  # Python env for the hash-verified model downloader (download_model.py).
  inginePython = pkgs.python3.withPackages (ps: [ps.huggingface-hub]);

  # Minimal CLI wrapper around the systemd user unit `ingine`. (No ${...} shell
  # parameter expansion here — Nix would treat it as string interpolation.)
  ingineCmd = pkgs.writeShellScriptBin "ingine" ''
    cmd="$1"
    case "$cmd" in
      start)
        systemctl --user start ingine
        echo "API: http://127.0.0.1:8003/v1 (model inkling-2-mini-abliterated)"
        ;;
      stop) exec systemctl --user stop ingine ;;
      status) exec systemctl --user status ingine ;;
      logs) exec journalctl --user -u ingine "$2" ;;
      *) echo "Usage: ingine {start|stop|status|logs [-f]}"; exit 1; ;;
    esac
  '';

  # preStart: download + hash-verify the pinned model into %h/.local/state/ingine/model.
  # Idempotent and resumable — first start pulls ~20 GB, later starts just verify.
  # Uses an explicit home-relative path (not $STATE_DIRECTORY) so it always matches
  # the server's --model-dir exactly.
  inginePrestart = pkgs.writeShellScript "ingine-prestart" ''
    set -euo pipefail
    export PATH="${inginePython}/bin:$PATH"
    python3 "${ingine}/scripts/download_model.py" --model-dir "$HOME/.local/state/ingine/model"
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
    (obsidian.override {electron = electron_44;})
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
  };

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
    # Ingine CLI wrapper (start/stop/status/logs)
    [ingineCmd]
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

  # Ingine: local OpenAI-compatible API for abliterated Inkling-2-Mini on the
  # RTX 5090 (sm_120a). On-demand only: no WantedBy, so it does NOT start at boot.
  # Start/stop like an app with `ingine start` / `ingine stop`. First start
  # downloads ~20 GB of the pinned model into %h/state/ingine/model (hash-verified),
  # then loads it (~1-3 min, 35-55 GB RAM). API at http://127.0.0.1:8003/v1.
  systemd.user.services.ingine = {
    Unit = {
      Description = "Ingine: abliterated Inkling-2-Mini local inference API (RTX 5090)";
      Documentation = ["https://github.com/satellitedown/inkling-2-mini-abliterated-ingine"];

      # On-demand only: no WantedBy, so there is no auto-start symlink.
      After = ["network-online.target"];
      Wants = ["network-online.target"];
    };

    Service = {
      Type = "simple";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 10;

      # Model lives in %h/.local/state/ingine/model (created by the prestart).
      # First start: preStart downloads ~20 GB and loads the model — the default
      # TimeoutStartSec kills it mid-download. No timeout so it converges in one pass.
      # Uses an explicit home-relative path (%h) rather than %S, which on this system
      # expands to the base state dir without the "ingine" subdirectory.
      TimeoutStartSec = "0";

      ExecStartPre = "${inginePrestart}";
      ExecStart =
        "${ingine}/bin/ingine-serve"
        + " --engine"
        + " --model-dir %h/.local/state/ingine/model"
        + " --ablation %h/.local/state/ingine/model/inkling-2-mini-abliterated.safetensors"
        + " --host 127.0.0.1"
        + " --port 8003"
        + " --max-ctx 262144"
        + " --dense-fp8"
        + " --kv-fp8"
        + " --spec"
        + " --spec-threshold 0.8"
        + " --model-id inkling-2-mini-abliterated";

      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = false; # StateDirectory lives under %h/state/ingine
      PrivateTmp = true;
    };
  };

  programs.git.enable = true;
  systemd.user.startServices = "sd-switch";
  home.stateVersion = "25.11";
}
