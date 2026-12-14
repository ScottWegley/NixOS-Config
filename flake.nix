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

    # Ingine (satellitedown/inkling-2-mini-abliterated-ingine): the C++/CUDA engine
    # that serves abliterated Inkling-2-Mini on an RTX 5090. Pinned to a specific
    # commit so builds are reproducible and we control exactly what runs. To update:
    # change the commit below, then `nix flake lock --update-input ingine`.
    ingine = {
      url = "github:satellitedown/inkling-2-mini-abliterated-ingine/913ee77bde892dfcd9a4e00a1902c6f47ea2d0fb";
      flake = false;
    };
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    home-manager,
    lanzaboote,
    ingine,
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
  in {
    formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.alejandra);

    # Ingine: build the C++/CUDA engine from our own pkgs/ definition, exposing it
    # so it can be built/tested independently and consumed by the home-manager service.
    packages = forAllSystems (system: let
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
    in {
      ingine-serve = pkgs.callPackage ./pkgs/ingine.nix {
        inherit pkgs;
        ingineSrc = inputs.ingine;
      };

      # Magnitude: CLI-only local inference engine (see pkgs/magnitude.nix).
      magnitude = pkgs.callPackage ./pkgs/magnitude.nix {};

      # Magnitude Desktop: Electron-based GUI for the local inference engine
      # (binary .deb release, see pkgs/magnitude-desktop.nix).
      magnitude-desktop = pkgs.callPackage ./pkgs/magnitude-desktop.nix {};

      # FloorP: privacy-focused Firefox-based browser (binary release, see floorp.nix).
      floorp = pkgs.callPackage ./pkgs/floorp.nix {};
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

    homeConfigurations = {
      "${userName}@${hostName}" = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = "x86_64-linux";
          overlays = [
            (import ./overlays {inherit inputs;}).modifications
            (import ./overlays {inherit inputs;}).stable-packages
          ];
          config = {allowUnfree = true;};
        };
        extraSpecialArgs = {
          inherit
            inputs
            userName
            userDescription
            hostName
            ;
        };
        modules = [
          ./home-manager/home.nix
        ];
      };
    };
  };
}
