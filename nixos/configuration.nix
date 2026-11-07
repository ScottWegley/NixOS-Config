# configuration.nix
{
  pkgs,
  inputs,
  lib,
  userName,
  userDescription,
  hostName,
  ...
}: let
  hardwareTools = with pkgs; [
    openrazer-daemon
  ];

  searchTools = with pkgs; [
    mlocate
  ];

  miscTools = with pkgs; [
    mgba
    python3
    uv
    melonds
    winetricks
    wineWow64Packages.full
    azahar
    faugus-launcher
    libfaketime
  ];
in {
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    # Include all of our core modules
    ./core/default.nix
    # Include system apps configuration
    ./sysapps/default.nix
    inputs.home-manager.nixosModules.home-manager
  ];

  nixpkgs = {
    overlays = [
      (import ../overlays {inherit inputs;}).modifications
      (import ../overlays {inherit inputs;}).stable-packages
    ];
    config = {
      allowUnfree = true;
    };
  };

  nix = let
    flakeInputs = lib.filterAttrs (_: lib.isType "flake") inputs;
  in {
    settings = {
      # Enable flakes and new 'nix' command
      experimental-features = ["nix-command" "flakes"];
      # Opinionated: disable global registry
      flake-registry = "";
    };
    # Opinionated: disable channels
    channel.enable = false;

    # Opinionated: make flake registry and nix path match flake inputs
    registry = lib.mapAttrs (_: flake: {inherit flake;}) flakeInputs;
    nixPath = lib.mapAttrsToList (n: _: "${n}=flake:${n}") flakeInputs;

    # Automatic garbage collection: keep only the last 5 generations
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than +5";
    };
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;

  users.users.${userName} = {
    isNormalUser = true;
    description = userDescription;
    extraGroups = [
      "networkmanager"
      "wheel"
      "openrazer"
      "mlocate"
    ];
  };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = {inherit inputs userName;};
    users = {
      ${userName} = import ../home-manager/home.nix;
    };
  };

  hardware.openrazer.enable = true;
  environment.systemPackages = lib.concatLists [
    hardwareTools
    searchTools
    miscTools
  ];

  environment.sessionVariables = {
    QT_QPA_PLATFORMTHEME = "generic";
    QT_STYLE_OVERRIDE = "fusion";
  };

  services.lact.enable = true;

  services.locate = {
    enable = true;
    package = pkgs.mlocate;
  };

  # Strata: local Qwen3.8-Flash-Next inference API (RTX 5090 / sm_120).
  # Context: tuned down from 262144 (256K) to 131072 (128K) after a blackscreen
  # on Nov 06. At 256K the GPU's VRAM was exhausted by the expert cache (~24 GB of
  # 32 GB) plus KV/activation memory during long agentic conversations, so the
  # display driver (nvidia-drm) could not allocate its framebuffer ("Failed to
  # allocate NVKMS memory for GEM object") and the GPU hung -> blackscreen.
  # 128K halves that worst-case pressure while still being generous for agentic
  # work; KV streaming (--kv-resident, auto-added by strata-prefetch for context
  # >= 64K) keeps only a fraction of the KV cache in VRAM and streams the rest
  # from RAM. If it blackscreens again, drop to 65536 (64K). MTP speculative
  # decoding is already enabled by default (--spec 4), giving speed "for free"
  # without hurting quality. On-demand: no wantedBy, so it does NOT start at boot;
  # `sudo systemctl start strata`.
  services.strata = {
    enable = true;
    context = 131072;
  };

  # Temporary fix for microsoft/vscode#343101 / NixOS/nixpkgs#573021: nixpkgs
  # installs VS Code's bundled copilot-sdk runtimes without execute permission
  # (mode 0444), so the Copilot Agent Host cannot launch them. This one-shot
  # copies each such runtime to a temp file, makes it executable, and bind-mounts
  # that over the original at boot. It runs as root, so `mount` needs no sudo.
  # Removal condition: drop once nixpkgs ships VS Code with executable runtimes
  # (or an overlay fixes it). Re-run after a rebuild via `sudo systemctl restart
  # copilot-runtime-fix`.
  systemd.services.copilot-runtime-fix = {
    description = "Bind-mount executable copies over VS Code copilot-sdk runtimes";
    wantedBy = ["multi-user.target"];
    after = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "copilot-runtime-fix" ''
        #!/bin/sh
        set -u
        log=/run/copilot-runtime-fix.log
        say() { echo "$*" | tee -a "$log"; }

        say "=== copilot-runtime-fix started at $(date) ==="
        failures=0

        # Nix store paths never contain whitespace, so word-splitting is safe.
        # (A `find | while` pipe would run the loop in a subshell and lose $failures.)
        for target in $(find /nix/store -path '*copilot-sdk-linux-x64*' -type f -name 'copilot-runtime' 2>/dev/null); do
          if [ -x "$target" ]; then
            say "skipped (already executable): $target"
            continue
          fi

          tmpf=$(mktemp) || { say "failed mktemp: $target"; failures=$((failures+1)); continue; }
          cp "$target" "$tmpf" || { say "failed copy: $target"; failures=$((failures+1)); continue; }
          chmod u+x "$tmpf"

          if mount --bind "$tmpf" "$target"; then
            say "bound: $target"
          else
            say "failed mount: $target"
            failures=$((failures+1))
          fi
        done

        say "=== copilot-runtime-fix finished at $(date), failures=$failures ==="
        exit "$failures"
      '';
    };
  };

  fileSystems."/mnt/nix-extra" = {
    device = "/dev/disk/by-uuid/976723e9-8d65-4359-8b72-b1cfdc3e0a8e";
    fsType = "ext4";
    options = ["nofail" "x-systemd.automount" "x-systemd.device-timeout=5s"];
  };

  fileSystems."/mnt/windows-data" = {
    device = "/dev/disk/by-uuid/8A54CE4654CE352B";
    fsType = "ntfs";
    options = ["nofail" "x-systemd.automount" "x-systemd.device-timeout=5s"];
  };

  fileSystems."/mnt/windows-extra" = {
    device = "/dev/disk/by-uuid/8E0407BA0407A3F5";
    fsType = "ntfs";
    options = ["nofail" "x-systemd.automount" "x-systemd.device-timeout=5s"];
  };

  users.users.root = {
    hashedPassword = "$6$2fub6/mLuccjczvb$PIU0fYWodOCM5DsyMHQmKAx9DtPDjSOeB5dwodbogJYBt6M8hmIhAaMImeE8GjUQJHlYupVonqAYBBarYtCj00";
  };

  services.udev.packages = with pkgs; [game-devices-udev-rules];
  # Disable the PCIE combo bluetooth adapter in favor of USB bluetooth adapter.
  # Also grant access to SteelSeries Arctis devices for Linux Arctis Manager.
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="8087", ATTR{idProduct}=="0038", ATTR{authorized}="0"

    ACTION=="remove", GOTO="local_end"

    # SteelSeries Arctis Nova Pro Wireless
    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTRS{idVendor}=="1038", ATTRS{idProduct}=="12e0|12e5|225d", MODE="0666", TAG+="uaccess"

    # SteelSeries Arctis Nova 5 Wireless
    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTRS{idVendor}=="1038", ATTRS{idProduct}=="2232|2253|2264", MODE="0666", TAG+="uaccess"

    # SteelSeries Arctis Nova 7
    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTRS{idVendor}=="1038", ATTRS{idProduct}=="22a1|227e|2258|229e|22a9|22a5", MODE="0666", TAG+="uaccess"

    # SteelSeries Arctis Nova Pro
    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTRS{idVendor}=="1038", ATTRS{idProduct}=="12cd|12cb", MODE="0666", TAG+="uaccess"

    # SteelSeries Arctis Nova 7 (discrete battery)
    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTRS{idVendor}=="1038", ATTRS{idProduct}=="2202|2206|22a4|223a|227a|22ab", MODE="0666", TAG+="uaccess"

    # SteelSeries Arctis 7+
    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTRS{idVendor}=="1038", ATTRS{idProduct}=="220e|2212|2216|2236", MODE="0666", TAG+="uaccess"

    LABEL="local_end"
  '';

  security.polkit.enable = true;

  # Enable lingering for the main user so user units can run without an
  # interactive login (keeps the --user systemd instance running).
  # Necessary for RDP after boot or session termination
  system.activationScripts.enable-linger = {
    text = ''
      # enable linger for the main user; ignore errors if already set
      /run/current-system/sw/bin/loginctl enable-linger ${toString userName} || true
    '';
  };

  # Provide a GDM custom.conf. Enable automatic login for the main user.
  # Force it so it wins over the module-provided default file.
  # Necessary for RDP after boot
  environment.etc."gdm/custom.conf".text = lib.mkForce ''
    [daemon]
    AutomaticLoginEnable=true
    AutomaticLogin=${toString userName}
  '';

  system.stateVersion = "25.11";
}
