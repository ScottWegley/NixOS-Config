# flake.nix
{
  description = "My system config";

  inputs = {
    # Default to nixos-unstable
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    # Latest stable branch of nixpkgs, used for version rollback
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-25.11";

    # Home-manager, for configuring apps in the user environment
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Lanzaboote, our bootloader
    lanzaboote = {
      url = "github:nix-community/lanzaboote/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Basalt (jesdga95/basalt): the C++/CUDA inference engine that serves the
    # local .basalt model packs on an RTX 5090 (sm_120). Pinned to a tag so
    # builds are reproducible. To update: change the tag below, then
    # `nix flake lock --update-input basalt`; the package reads its version from
    # the source's CMakeLists.txt.
    basalt = {
      url = "github:jesdga95/basalt/v0.10.0";
      flake = false;
    };

    # Punktfunk (unom/punktfunk): a low-latency desktop/game streaming host that gives
    # every client its own virtual display at its native resolution and refresh rate
    # (GPU end-to-end capture, then NVENC on this card). Not in nixpkgs: upstream ships
    # its own flake with the packages, a NixOS module (packaging/nix/nixos-module.nix)
    # and signed binaries on https://nix.unom.io — wired up in nixos/core/nix.nix (the
    # cache) and nixos/sysapps/punktfunk.nix (the host). Pinned to a release tag, which
    # the cache publishes and which never moves; the `nix-stable` branch would move on
    # each release instead. (`ref=refs/tags/…` because a bare `?ref=` is resolved as a
    # branch by the git fetcher and fails with "couldn't find remote ref".) To update:
    # change the tag below, then `nix flake lock --update-input punktfunk`.
    #
    # Do NOT set `inputs.punktfunk.inputs.nixpkgs.follows = "nixpkgs"`: that re-keys
    # every punktfunk store path and turns the binary cache off, leaving the whole Rust
    # workspace to build from source. The module instead compares shared-library
    # versions and falls back to a local build only when our nixpkgs is newer.
    punktfunk.url = "git+https://git.unom.io/unom/punktfunk?ref=refs/tags/v0.49.0";
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    home-manager,
    lanzaboote,
    basalt,
    punktfunk,
    ...
  }: let
    # System-wide identity settings
    userName = "scott";
    userDescription = "Scott Wegley";
    hostName = "TERRA-NIXOS";

    # Supported systems for flake packages, shell, etc.
    systems = [
      "x86_64-linux"
    ];
    forAllSystems = nixpkgs.lib.genAttrs systems;

    # The overlay stack, imported once (see overlays/default.nix).
    ovl = import ./overlays {inherit inputs;};

    # Shared nixpkgs instance for the flake's own outputs (packages, etc.),
    # with the same overlays as the NixOS configuration (see nixos/configuration.nix).
    mkPkgs = system:
      import nixpkgs {
        inherit system;
        config.allowUnfree = true;
        overlays = ovl.all;
      };
  in {
    formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.alejandra);

    # Custom packages, exposed so they can be built/tested independently.
    # (The NixOS and Home Manager scopes get these through the `additions`
    # overlay; this output is for standalone builds.)
    packages = forAllSystems (system: let
      pkgs = mkPkgs system;
    in {
      # Basalt: build the C++/CUDA engine from our own pkgs/ definition.
      basalt = pkgs.basalt;

      # FloorP: privacy-focused Firefox-based browser (binary release, see floorp.nix).
      floorp = pkgs.floorp;

      # Helium: privacy-focused Chromium-based browser (see helium.nix).
      helium = pkgs.helium;

      # PKHeX: Pokémon save editor (vendored Windows binary run via Wine).
      pkhex = pkgs.pkhex;

      # Linux Arctis Manager: SteelSeries headset management (see linuxArctisManager.nix).
      linuxArctisManager = pkgs.linuxArctisManager;

      # OmniRCM: Nintendo Switch payload injector (binary release, see omnircm.nix).
      omnircm = pkgs.omnircm;

      # Punktfunk streaming host. Nothing is built here: this is the upstream flake's
      # own package (the `punktfunk` input above), substituted from its signed cache.
      # The NixOS and Home Manager scopes get it through nixos/sysapps/punktfunk.nix.
      punktfunk-host = punktfunk.packages.${system}.punktfunk-host;
    });

    nixosConfigurations = {
      TERRA-NIXOS = nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit
            inputs
            userName
            userDescription
            hostName
            ;
        };
        modules = [
          ./nixos/configuration.nix

          lanzaboote.nixosModules.lanzaboote
        ];
      };
    };
  };
}
