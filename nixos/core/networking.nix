{hostName, ...}: {
  networking.hostName = hostName;

  networking.firewall = {
    enable = true;
    # Nothing is currently listening on 80/443/8080; kept open for local services.
    allowedTCPPorts = [
      8080 # alt-http / dev servers
      80 # http
      443 # https
      3389 # rdp (gnome-remote-desktop)
      3390 # rdp (gnome-remote-desktop)
    ];
  };

  networking.networkmanager.enable = true;
}
