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
  floorp = pkgs.callPackage ../pkgs/floorp.nix {};
  magnitudeDesktop = pkgs.callPackage ../pkgs/magnitude-desktop.nix {};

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

  # preStart: download + hash-verify the pinned model into $STATE_DIRECTORY/model.
  # Idempotent and resumable — first start pulls ~20 GB, later starts just verify.
  # Uses $STATE_DIRECTORY (set by StateDirectory=ingine) so it always matches the
  # server's --model-dir %S/model exactly.
  inginePrestart = pkgs.writeShellScript "ingine-prestart" ''
    set -euo pipefail
    export PATH="${inginePython}/bin:$PATH"
    python3 "${ingine}/scripts/download_model.py" --model-dir "$STATE_DIRECTORY/model"
  '';

  # Magnitude: open-source local inference engine that spreads models across GPU,
  # RAM, and SSD. The CLI-only release is packaged in pkgs/magnitude.nix; it lives
  # entirely under the Nix store except for user data (models, chats, settings),
  # which goes into %h/state/magnitude via StateDirectory + MAGNITUDE_DEV_DATA_DIR.
  magnitude = pkgs.callPackage ../pkgs/magnitude.nix {};

  # Minimal CLI wrapper around the systemd user unit `magnitude`. (No ${...} shell
  # parameter expansion here — Nix would treat it as string interpolation.)
  magnitudeCmd = pkgs.writeShellScriptBin "magnitude-cmd" ''
    cmd="$1"
    case "$cmd" in
      start)
        systemctl --user start magnitude
        echo "API: http://127.0.0.1:10100/inference/v1 (app at http://127.0.0.1:10100)"
        ;;
      stop) exec systemctl --user stop magnitude ;;
      status) exec systemctl --user status magnitude ;;
      logs) exec journalctl --user -u magnitude "$2" ;;
      *) echo "Usage: magnitude-cmd {start|stop|status|logs [-f]}"; exit 1; ;;
    esac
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
    floorp
    helium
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

  customApps = [pkgs.pokefinder linuxArctisManager pkhex];

  obsStudioWrapper = pkgs.writeShellScriptBin "obs-studio" ''
    export __NV_DISABLE_EXPLICIT_SYNC=1
    exec ${pkgs.obs-studio}/bin/obs "$@"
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
  # shipped inside pkgs.obs-studio (Exec=obs) are never installed. Register our
  # own entry pointing at the wrapper. Discord uses the overlated `pkgs.discord`
  # (unstable + overlay); it does not install a .desktop file, so we register
  # one in nixos/configuration.nix (discord.desktop).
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
    [obsStudioWrapper]
    # Ingine CLI wrapper (start/stop/status/logs)
    [ingineCmd]

    # Magnitude: local inference engine + its start/stop/status/logs wrapper
    [magnitude magnitudeCmd]

    # Magnitude Desktop: Electron-based GUI for the local inference engine
    [magnitudeDesktop]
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

      # Model lives in $STATE_DIRECTORY/model (created by the prestart). With
      # StateDirectory=ingine, %S expands to /home/scott/.local/state/ingine and is
      # writable even under ProtectSystem=strict. First start downloads ~20 GB and
      # loads the model; no timeout so it converges in one pass.
      TimeoutStartSec = "0";

      # Carve a writable state dir out of ProtectSystem=strict. %S expands to
      # /home/scott/.local/state/ingine, so the model lives in %S/model.
      StateDirectory = "ingine";

      ExecStartPre = "${inginePrestart}";
      ExecStart =
        "${ingine}/bin/ingine-serve"
        + " --engine"
        + " --model-dir %S/model"
        + " --ablation %S/model/inkling-2-mini-abliterated.safetensors"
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

  # Magnitude: local inference server (OpenAI-compatible API at :10100). On-demand
  # only: no WantedBy, so it does NOT start at boot. Start/stop like an app with
  # `magnitude-cmd start` / `magnitude-cmd stop`. User data (models, chats, settings)
  # lives in %h/state/magnitude via StateDirectory + MAGNITUDE_DEV_DATA_DIR.
  systemd.user.services.magnitude = {
    Unit = {
      Description = "Magnitude: local inference engine (GPU/RAM/SSD streaming)";
      Documentation = ["https://github.com/magnitudedev/magnitude"];

      # On-demand only: no WantedBy, so there is no auto-start symlink.
      After = ["network-online.target"];
      Wants = ["network-online.target"];
    };

    Service = {
      Type = "simple";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 10;

      # No timeout cap: first serve profiles the machine and may take a while.
      TimeoutStartSec = "0";

      # Carve a writable state dir out of ProtectSystem=strict. %S expands to
      # /home/scott/.local/state/magnitude, which is writable even under
      # ProtectSystem=strict. MAGNITUDE_DEV_DATA_DIR points Magnitude's base data
      # directory (config.json, models, chats) there.
      StateDirectory = "magnitude";
      Environment = ["MAGNITUDE_DEV_DATA_DIR=%S"];

      # Single command string (systemd ExecStart). Two adjacent Nix strings would
      # be parsed as a function call, so the full command must be one string.
      ExecStart = "${magnitude}/bin/magnitude serve";

      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = false; # StateDirectory lives under %h/state/magnitude
      PrivateTmp = true;
    };
  };

  programs.git.enable = true;
  systemd.user.startServices = "sd-switch";
  home.stateVersion = "25.11";
}
