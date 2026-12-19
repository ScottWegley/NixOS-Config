# /overlays/default.nix
{inputs, ...}: rec {
  # This one brings our custom packages from the 'pkgs' directory
  additions = final: _prev:
    import ../pkgs {
      pkgs = final;
      inherit inputs;
    };

  # This one contains whatever you want to overlay
  modifications = final: prev: {
    discord = let
      unwrappedDiscord = prev.discord.passthru.unwrappedDiscord.overrideAttrs (old: {
        nativeBuildInputs = old.nativeBuildInputs ++ [prev.jq];
        installPhase = prev.lib.concatStringsSep "\n" (
          builtins.filter (
            line:
              !(prev.lib.hasInfix "disable-breaking-updates.py" line)
              && !(prev.lib.hasInfix "discord-stage-modules" line)
              && !(prev.lib.hasInfix "[ -t 1 ]" line)
          ) (prev.lib.splitString "\n" old.installPhase)
        );
        postInstall =
          ''
            for app in $out/opt/*/; do
              jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                "$app/resources/build_info.json" > build_info.json
              install -m444 build_info.json "$app/resources/build_info.json"
            done
          ''
          + (old.postInstall or "");
      });
    in
      prev.discord.override {inherit unwrappedDiscord;};
  };

  # When applied, the stable nixpkgs set will be accessible through 'pkgs.stable'
  stable-packages = final: _prev: {
    stable = import inputs.nixpkgs-stable {
      system = final.stdenv.hostPlatform.system;
      config.allowUnfree = true;
    };
  };

  # The full overlay stack, in application order. flake.nix and
  # nixos/configuration.nix apply this single list, so both nixpkgs scopes
  # always get the same overlays.
  all = [
    additions
    modifications
    stable-packages
  ];
}
