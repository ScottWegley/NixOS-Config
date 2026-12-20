{...}: {
  # GDM and GNOME are enabled in core/desktop.nix; here we only wire up RDP.
  services.gnome.gnome-remote-desktop.enable = true;

  systemd.services.gnome-remote-desktop = {
    wantedBy = ["graphical.target"];
    # Order after the display manager. On NixOS gdm.service is masked and gdm
    # actually runs as the generated display-manager.service, so ordering
    # against gdm.service would be a no-op.
    after = ["network.target" "display-manager.service"];
    wants = ["network.target" "display-manager.service"];
  };

  # RDP remote login (port 3389): on each new connection the gnome-remote-desktop
  # system daemon asks GDM's DisplayFactory to create a remote display, which
  # requires the polkit action
  # "org.gnome.displaymanager.displayfactory.manage-user-displays". GDM's policy
  # defaults it to auth_admin, and GDM's own rule (20-gdm.rules) only grants it
  # to subjects in group "gdm" running inside gnome-headless-session@<user>.service.
  # The system daemon (user "gnome-remote-desktop", unit
  # gnome-remote-desktop.service) matches neither, and the gdm group is empty on
  # NixOS, so connections were aborted with:
  #   "Error while calling CreateRemoteDisplay on DisplayManager: ... Not
  #    authorized for action org.gnome.displaymanager.displayfactory.manage-user-displays"
  # (client-side: ERRINFO_CB_CONNECTION_CANCELLED). Desktop sharing (port 3390,
  # the user-session daemon) is unaffected. Grant the system daemon's subject.
  # Removal condition: drop this rule when nixpkgs' gnome-remote-desktop module
  # or GDM's rule covers the system daemon (see the README workaround section).
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.gnome.displaymanager.displayfactory.manage-user-displays" &&
          subject.user == "gnome-remote-desktop") {
        return polkit.Result.YES;
      }
    });
  '';
}
