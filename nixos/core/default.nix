{...}: {
  imports = [
    ./locale.nix
    ./audio.nix
    ./graphics.nix
    ./bootloader.nix
    ./networking.nix
    ./desktop.nix
    ./rdp.nix
    ./nix.nix
    ./user.nix
    ./mounts.nix
  ];
}
