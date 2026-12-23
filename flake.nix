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
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    home-manager,
    lanzaboote,
    basalt,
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
