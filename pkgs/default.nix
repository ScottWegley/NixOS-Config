# /pkgs/default.nix
#
# Registry of the custom packages this flake builds. Consumed through the
# `additions` overlay (overlays/default.nix), which exposes them as
# `pkgs.<name>` in the NixOS and Home Manager scopes. Keep this list the single
# source of truth for the custom packages — do not callPackage these files
# directly anywhere else.
{
  pkgs,
  inputs,
}: {
  linuxArctisManager = pkgs.callPackage ./linuxArctisManager.nix {};
  pkhex = pkgs.callPackage ./pkhex.nix {};
  helium = pkgs.callPackage ./helium.nix {};
  floorp = pkgs.callPackage ./floorp.nix {};
  omnircm = pkgs.callPackage ./omnircm.nix {};
  # Ingine (satellitedown/inkling-2-mini-abliterated-ingine): the C++/CUDA
  # engine that serves abliterated Inkling-2-Mini on the RTX 5090. Built from
  # the pinned source input (see flake.nix).
  ingine = pkgs.callPackage ./ingine.nix {
    inherit pkgs;
    ingineSrc = inputs.ingine;
  };
}
