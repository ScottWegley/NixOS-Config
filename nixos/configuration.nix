# configuration.nix
{
  pkgs,
  inputs,
  lib,
  userName,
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
    overlays = (import ../overlays {inherit inputs;}).all;
    config = {
      allowUnfree = true;
    };
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;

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

  # Root's password is intentionally NOT managed by NixOS. With users.mutableUsers
  # defaulting to true, the live /etc/shadow entry is preserved across rebuilds and
  # can be changed with `passwd root`. The hash was removed from config and rotated;
  # the current value lives outside this repo (see ~/.secrets/root-password.txt).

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

  # Provide a GDM custom.conf. Enable automatic login for the main user.
  # Force it so it wins over the module-provided default file.
  # Necessary for RDP after boot. (Linger for the main user: core/user.nix.)
  environment.etc."gdm/custom.conf".text = lib.mkForce ''
    [daemon]
    AutomaticLoginEnable=true
    AutomaticLogin=${toString userName}
  '';

  system.stateVersion = "25.11";
}
