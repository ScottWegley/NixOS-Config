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
  # Basalt (jesdga95/basalt): the C++/CUDA inference engine for NVIDIA Blackwell
  # (sm_120) that serves the local .basalt model packs on the RTX 5090, with an
  # OpenAI- and Anthropic-compatible server. Built from the pinned source input
  # (see flake.nix); the models it compiles in are listed in basalt.nix.
  basalt = pkgs.callPackage ./basalt.nix {
    inherit pkgs;
    basaltSrc = inputs.basalt;
  };
}
