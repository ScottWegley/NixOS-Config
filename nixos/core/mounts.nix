# mounts.nix — extra data/Windows drive mounts. These are the single declaration
# of these mounts — hardware-configuration.nix intentionally does not carry them.
{...}: {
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
}
