# user.nix — the main user account.
{
  userName,
  userDescription,
  ...
}: {
  users.users.${userName} = {
    isNormalUser = true;
    description = userDescription;
    extraGroups = [
      "networkmanager"
      "wheel"
      "openrazer"
      "mlocate"
    ];

    # Enable lingering for the main user so user units can run without an
    # interactive login (keeps the --user systemd instance running).
    # Necessary for RDP after boot or session termination.
    linger = true;
  };
}
