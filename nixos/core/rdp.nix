{...}: {
  # GDM and GNOME are enabled in core/desktop.nix; here we only wire up RDP.
  services.gnome.gnome-remote-desktop.enable = true;

  systemd.services.gnome-remote-desktop = {
    wantedBy = ["graphical.target"];
    after = ["network.target" "gdm.service"];
    wants = ["network.target" "gdm.service"];
  };
}
