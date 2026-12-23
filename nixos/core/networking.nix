{hostName, ...}: {
  networking.hostName = hostName;

  networking.firewall = {
    enable = true;
    allowedTCPPorts = [
      8080
      3389 # rdp (gnome-remote-desktop)
      3390 # rdp (gnome-remote-desktop)
    ];
  };

  networking.networkmanager.enable = true;
}
