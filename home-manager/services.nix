# systemd user services: arctis-manager and lock-after-boot. The ingine user
# service lives in ingine.nix.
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
}
