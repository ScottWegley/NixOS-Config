# /pkgs/magnitude.nix
#
# Magnitude (magnitudedev/magnitude): an open-source local inference engine that
# spreads models across your GPU, RAM, and SSD so they run on everyday hardware.
#
# We package the CLI-only release artifact (`magnitude-cli-only-linux-x64-gnu.tar.gz`),
# which is exactly what `curl -fsSL https://magnitude.dev/install.sh | sh` installs.
# It contains four ELF binaries that must live in the same directory, because
# `magnitude` resolves its siblings (`magnitude-service`, `desktop-host.node`,
# `magnitude-command`) relative to its own path:
#   magnitude          main CLI / server (85 MB)
#   magnitude-service  background service helper (108 MB)
#   desktop-host.node  embedded Node/Bun host for the browser app (32 KB)
#   magnitude-command  small dispatcher (17 KB)
#
# Runtime dependencies: only glibc (no external shared libraries), so no buildInputs
# are needed. `autoPatchelfHook` patches RPATH for all four binaries, matching the
# pattern used by helium.nix.

{
  stdenvNoCC,
  lib,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
}:

stdenvNoCC.mkDerivation rec {
  pname = "magnitude";
  version = "0.3.29";

  src = fetchurl {
    url = "https://github.com/magnitudedev/magnitude/releases/download/%40magnitudedev%2Fcli%40${version}/magnitude-cli-only-linux-x64-gnu.tar.gz";
    sha256 = "910a5cbe7b2618575fdbd50f73ea5e1acc034cac12378bcf8548b0932f4c889d";
  };

  nativeBuildInputs = [
    makeWrapper
    autoPatchelfHook
  ];

  # No external shared libraries are required (only glibc), so no buildInputs.

  # The release tarball contains only top-level files (no enclosing directory),
  # which Nix's default unpackPhase rejects ("produced no directories"). Extract
  # it into a subdirectory instead.
  unpackPhase = ''
    runHook preUnpack
    mkdir -p $NIX_BUILD_TOP/src
    tar xzf "$src" -C $NIX_BUILD_TOP/src
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/magnitude $out/bin

    # All four binaries must live in the same directory: `magnitude` resolves its
    # siblings relative to its own path, not the current working directory.
    cp $NIX_BUILD_TOP/src/magnitude \
       $NIX_BUILD_TOP/src/magnitude-service \
       $NIX_BUILD_TOP/src/desktop-host.node \
       $NIX_BUILD_TOP/src/magnitude-command \
       $NIX_BUILD_TOP/src/update-configuration.json \
       $NIX_BUILD_TOP/src/update-trust.json \
       $NIX_BUILD_TOP/src/LICENSE \
       $out/opt/magnitude/

    chmod +x $out/opt/magnitude/magnitude \
             $out/opt/magnitude/magnitude-service \
             $out/opt/magnitude/desktop-host.node \
             $out/opt/magnitude/magnitude-command

    # Expose a clean `magnitude` command that execs the real binary. The wrapper's
    # own location is irrelevant because sibling resolution is based on the target
    # binary's directory ($out/opt/magnitude), where all four live together.
    makeWrapper $out/opt/magnitude/magnitude $out/bin/magnitude

    runHook postInstall
  '';

  meta = with lib; {
    description = "Magnitude: open-source local inference engine that spreads models across GPU, RAM, and SSD";
    homepage = "https://github.com/magnitudedev/magnitude";
    license = licenses.apache-2.0;
    platforms = [ "x86_64-linux" ];
    mainProgram = "magnitude";
  };
}
