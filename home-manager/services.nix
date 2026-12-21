# systemd user services: arctis-manager. The Basalt user service lives in
# basalt.nix.
{pkgs, ...}: {
  systemd.user.services.arctis-manager = {
    Unit = {
      Description = "Linux Arctis Manager daemon";
      After = ["graphical-session.target"];
      Wants = ["graphical-session.target"];
      PartOf = ["graphical-session.target"];
    };
    Service = {
      Type = "simple";
      ExecStart = "${pkgs.linuxArctisManager}/bin/lam-daemon";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = ["graphical-session.target"];
  };
}
