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

      # Punktfunk's signed binary cache (https://nix.unom.io). It holds the punktfunk
      # streaming host, console, runner and plugin kits that nixos/sysapps/punktfunk.nix
      # pulls in; without it they are built from source. The key is the cache's own,
      # published at https://nix.unom.io/punktfunk-cache.pub (source of truth:
      # punktfunk's packaging/nix/README.md).
      extra-substituters = ["https://nix.unom.io"];
      extra-trusted-public-keys = [
        "punktfunk-cache-1:yhOJmHxzg6tzXpxSFzlYn6Pc6r0jHprsWqt8MZC654o="
      ];
    };
    # Opinionated: disable channels
    channel.enable = false;

    # Opinionated: make flake registry and nix path match flake inputs
    registry = lib.mapAttrs (_: flake: {inherit flake;}) flakeInputs;
    nixPath = lib.mapAttrsToList (n: _: "${n}=flake:${n}") flakeInputs;

    # Automatic garbage collection. `--delete-older-than` takes a duration (e.g.
    # `30d`), not a generation count: generations older than 30 days are deleted.
    # To cap the number of generations instead, use the profile-specific command
    # in README.md (see "Garbage collection").
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };
}
