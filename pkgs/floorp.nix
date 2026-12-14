# /pkgs/floorp.nix
#
# FloorP (Floorp-Projects/Floorp): an open-source, privacy-focused web browser
# based on Firefox. Upstream dropped the source build from nixpkgs and shipped a
# binary-only release; we package that binary here in the same style as helium.nix.
#
# The release tarball contains a single top-level `floorp/` directory with the
# main binary (`floorp-bin`) plus all of its bundled shared libraries
# (libxul.so, libmoz*.so, etc.). Those bundled libs are resolved at runtime via
# RPATH (patched by autoPatchelfHook), while a smaller set of external nixpkgs
# libraries (GTK3, X11, cairo, pango, ...) must be provided as buildInputs.
{
  stdenv,
  lib,
  fetchurl,
  makeWrapper,
  copyDesktopItems,
  makeDesktopItem,
  autoPatchelfHook,
  patchelfUnstable,
  # Runtime libraries for the bundled Firefox/Chromium-style GUI stack
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  fontconfig,
  freetype,
  gdk-pixbuf,
  glib,
  gtk3,
  libGL,
  libx11,
  libxscrnsaver,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libxrender,
  libxtst,
  libdrm,
  libgbm,
  libpulseaudio,
  libxcb,
  libxkbcommon,
  mesa,
  nspr,
  nss,
  pango,
  pipewire,
  systemd,
  vulkan-loader,
  wayland,
  libxshmfence,
  libuuid,
}:
stdenv.mkDerivation rec {
  pname = "floorp";
  version = "12.21.5";

  src = fetchurl {
    url = "https://github.com/Floorp-Projects/Floorp/releases/download/v${version}/floorp-linux-x86_64.tar.xz";
    sha256 = "b1410d7612e472402e5718f04ae4e4ac6e8b667528d5f00e54bd096b51b595d8";
  };

  nativeBuildInputs = [
    makeWrapper
    copyDesktopItems
    autoPatchelfHook
    patchelfUnstable
  ];

  # Firefox uses "relrhack" to manually process relocations from a fixed offset.
  # Without --no-clobber-old-sections, patchelf clobbers the old sections that
  # relrhack relies on and FloorP segfaults in a constructor during dlopen.
  patchelfFlags = ["--no-clobber-old-sections"];

  buildInputs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    fontconfig
    freetype
    gdk-pixbuf
    glib
    gtk3
    libGL
    libx11
    libxscrnsaver
    libxcomposite
    libxcursor
    libxdamage
    libxext
    libxfixes
    libxi
    libxrandr
    libxrender
    libxtst
    libdrm
    libgbm
    libpulseaudio
    libxcb
    libxkbcommon
    mesa
    nspr
    nss
    pango
    pipewire
    systemd
    vulkan-loader
    wayland
    libxshmfence
    libuuid
  ];

  # The release tarball has a single top-level `floorp/` directory. Extract it
  # explicitly so the source root is predictable ($NIX_BUILD_TOP/floorp).
  unpackPhase = ''
    runHook preUnpack
    tar xJf "$src" -C $NIX_BUILD_TOP
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/floorp $out/bin

    # Copy the whole browser (binary + all bundled shared libs) into one dir.
    # autoPatchelfHook patches RPATH of every ELF file in $out so each binary and
    # shared library can find its siblings in this directory.
    cp -r $NIX_BUILD_TOP/floorp/* $out/opt/floorp/

    chmod +x $out/opt/floorp/floorp-bin $out/opt/floorp/floorp 2>/dev/null || true

    # Expose a clean `floorp` command that execs the real binary.
    makeWrapper $out/opt/floorp/floorp-bin $out/bin/floorp

    # App icon for the desktop entry: Floorp ships only browser-chrome icons, so
    # copy the largest one into the standard hicolor location (mirrors helium.nix).
    mkdir -p $out/share/icons/hicolor/256x256/apps
    cp $out/opt/floorp/browser/chrome/icons/default/default128.png \
       $out/share/icons/hicolor/256x256/apps/floorp.png

    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "floorp";
      exec = "floorp %U";
      icon = "floorp";
      desktopName = "Floorp";
      genericName = "Web Browser";
      comment = "Privacy-focused web browser";
      categories = ["Network" "WebBrowser"];
      terminal = false;
    })
  ];

  meta = with lib; {
    description = "Floorp: open-source, privacy-focused web browser based on Firefox";
    homepage = "https://github.com/Floorp-Projects/Floorp";
    license = licenses.mpl2;
    platforms = ["x86_64-linux"];
    mainProgram = "floorp";
  };
}
