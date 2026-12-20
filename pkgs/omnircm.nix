# /pkgs/omnircm.nix
#
# OmniRCM (DefenderOfHyrule/OmniRCM): a self-contained .NET 10/Avalonia payload
# injector for the Nintendo Switch. Upstream ships a single-file self-contained
# Linux binary per release; we package that binary here in the same style as
# floorp.nix/helium.nix.
#
# The binary is a single-file .NET app: the apphost ELF carries the whole
# runtime plus Avalonia's native libs, extracted under ~/.net on first run.
# Two consequences:
#
#   * The apphost is linked against the generic /lib64 interpreter and
#     FHS-style library names, so autoPatchelfHook retargets its interpreter
#     and RPATH, like the browser packages do (the "stub-ld" problem).
#   * The extracted native libs (libcoreclr, libSkiaSharp, Avalonia's X11
#     backend, ...) are dlopen'd at run time from outside $out, so their
#     dependencies must be on the loader path: the wrapper exports an
#     LD_LIBRARY_PATH built from `buildInputs`. That covers the C++ runtime
#     (libstdc++/libgcc_s), OpenSSL for the .NET crypto provider, the X11
#     stack Avalonia's X11 backend P/Invokes, fontconfig/freetype/zlib for
#     SkiaSharp, and libusb-1.0, which LibUsb.cs dlopens by soname via a
#     NativeLibrary resolver.
#
# (Udev rules for the APX device live in nixos/configuration.nix, so the
# in-app "Setup udev" button is not needed.)
{
  pkgs,
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  makeDesktopItem,
  copyDesktopItems,
  autoPatchelfHook,
}:
stdenvNoCC.mkDerivation rec {
  pname = "omnircm";
  version = "1.1.1";

  src = fetchurl {
    url = "https://github.com/DefenderOfHyrule/OmniRCM/releases/download/v${version}/OmniRCM-linux-x64";
    sha256 = "66c6a0295db8525e8bee045e9a63467cddca297812cd1539de8b03acfe592d39";
  };

  # App icon, pinned to the same release tag as the binary above.
  icon = fetchurl {
    url = "https://raw.githubusercontent.com/DefenderOfHyrule/OmniRCM/v${version}/Assets/icon.png";
    sha256 = "928246cb71e2fc75fb477bc487311ac325e7beb10e66b49af5bad08215e93fc6";
  };

  nativeBuildInputs = [
    makeWrapper
    copyDesktopItems
    autoPatchelfHook
  ];

  # Runtime libraries the self-extracted .NET/Avalonia runtime dlopen's at run
  # time (see the header comment). Also fed to autoPatchelfHook, which points
  # the apphost's own RPATH at them.
  buildInputs = with pkgs; [
    stdenv.cc.cc.lib # libstdc++.so.6, libgcc_s.so.1
    openssl.out # libssl.so.3 / libcrypto.so.3 for the .NET crypto provider
    libusb1 # dlopen'd by the app's LibUsb resolver
    fontconfig # SkiaSharp
    freetype
    zlib
    expat
    libx11 # Avalonia's X11 backend (XInitThreads, ICE/SM, extensions, ...)
    libxext
    libxrandr
    libxcursor
    libxi
    libxinerama
    libxrender
    libxfixes
    libxcomposite
    libxdamage
    libxcb
    libxkbcommon
    libxau
    libxdmcp
    libice
    libsm
    libxtst
  ];

  # `src` is a bare ELF binary with no archive extension the default
  # unpackPhase recognises, so skip unpacking entirely; installPhase copies
  # $src and $icon straight from the store.
  unpackPhase = ''
    runHook preUnpack
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/omnircm $out/bin $out/share/icons/hicolor/2048x2048/apps

    cp $src $out/opt/omnircm/OmniRCM
    chmod +x $out/opt/omnircm/OmniRCM

    # Expose a clean `omnircm` command. The runtime's self-extracted native
    # libs are dlopen'd outside $out, so put the libraries they depend on on
    # LD_LIBRARY_PATH. (makeWrapper's --suffix takes three args: VAR SEP
    # VALUE.)
    makeWrapper $out/opt/omnircm/OmniRCM $out/bin/omnircm \
      --suffix LD_LIBRARY_PATH ":" ${lib.makeLibraryPath buildInputs}

    cp $icon $out/share/icons/hicolor/2048x2048/apps/omnircm.png

    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "omnircm";
      exec = "omnircm";
      icon = "omnircm";
      desktopName = "OmniRCM";
      genericName = "Payload Injector";
      comment = "Nintendo Switch payload injector";
      categories = ["Utility" "Game"];
      terminal = false;
      # Avalonia's X11 WM_CLASS is the assembly name; match it for taskbar grouping.
      startupWMClass = "OmniRCM";
    })
  ];

  meta = with lib; {
    description = "Self-contained payload injector for the Nintendo Switch";
    homepage = "https://github.com/DefenderOfHyrule/OmniRCM";
    license = licenses.gpl3Only;
    platforms = ["x86_64-linux"];
    mainProgram = "omnircm";
  };
}
