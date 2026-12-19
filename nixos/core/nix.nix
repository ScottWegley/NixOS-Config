# nix.nix — Nix daemon settings, flake registry, and garbage collection.
{
  lib,
  inputs,
  ...
}: {
  nix = let
    flakeInputs = lib.filterAttrs (_: lib.isType "flake") inputs;
  in {
    settings = {
      # Enable flakes and new 'nix' command
      experimental-features = ["nix-command" "flakes"];
      # Opinionated: disable global registry
      flake-registry = "";
    };
    # Opinionated: disable channels
    channel.enable = false;

    # Opinionated: make flake registry and nix path match flake inputs
    registry = lib.mapAttrs (_: flake: {inherit flake;}) flakeInputs;
    nixPath = lib.mapAttrsToList (n: _: "${n}=flake:${n}") flakeInputs;

    # Automatic garbage collection. `--delete-older-than` takes a duration (e.g.
    # `30d`), not a generation count, so this keeps profiles older than 30 days.
    # To cap the number of generations instead, run `nix-env --delete-generations +5`
    # on /run/current-system and /home/scott/.local/state/nix/profiles/profile
    # (see update.sh).
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };
}
