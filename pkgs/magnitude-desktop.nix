# /pkgs/magnitude-desktop.nix
#
# Magnitude Desktop (magnitudedev/magnitude): the Electron-based GUI for the
# local inference engine. Upstream ships it as a .deb; we extract and repack
# it here in the same style as helium.nix / floorp.nix.
#
# The .deb is an ar archive containing data.tar.zst. We parse the ar header
# with Python (always available) to locate data.tar.zst, decompress it with
# zstd, and extract the tar into $NIX_BUILD_TOP/src.
#
# Layout after install:
#   $out/opt/magnitude-desktop/  - Electron app (binary + bundled libs)
#   $out/bin/magnitude-desktop    - wrapper that sets up the gate dir + runs the app
#   $out/share/icons/hicolor/256x256/apps/magnitude-desktop.png
{
  stdenvNoCC,
  lib,
  fetchurl,
  makeWrapper,
  copyDesktopItems,
  makeDesktopItem,
  autoPatchelfHook,
  python3,

  # Runtime libraries for the bundled Chromium/Electron GUI stack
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
  libglvnd,
  libuuid,
}:
stdenvNoCC.mkDerivation rec {
  pname = "magnitude-desktop";
  version = "0.3.29";

  src = fetchurl {
    url = "https://github.com/magnitudedev/magnitude/releases/download/%40magnitudedev%2Fcli%40${version}/magnitude-desktop_0.3.29-100_amd64.deb";
    sha256 = "8a9d708563f58bd7292f79890cc3ae7ed9d8bb7d2bb7e621bd4009394bf9492f";
  };

  nativeBuildInputs = [
    makeWrapper
    copyDesktopItems
    autoPatchelfHook
    python3
  ];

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

  # The .deb is an ar archive. Parse it with Python to find data.tar.zst,
  # decompress with zstd, and extract the tar into $NIX_BUILD_TOP/src.
  unpackPhase = ''
    runHook preUnpack
    mkdir -p $NIX_BUILD_TOP/src
    python3 - <<'PYEOF' > /dev/null
import io, os, subprocess, sys, tarfile

deb_path = "${src}"
out_dir = os.environ["NIX_BUILD_TOP"] + "/src"

with open(deb_path, "rb") as f:
    data = f.read()

if data[:8] != b"!<arch>\n":
    sys.exit("Not a valid .deb file (bad ar magic)")

idx = 8
data_tar_zst = None
while idx + 60 <= len(data):
    hdr = data[idx:idx + 60]
    name = hdr[0:16].decode().strip()
    size = int(hdr[48:58].strip())
    if name == "data.tar.zst":
        data_tar_zst = data[idx + 60:idx + 60 + size]
        break
    idx += 60 + size + (1 if size % 2 else 0)

if data_tar_zst is None:
    sys.exit("data.tar.zst not found in .deb")

# Decompress zstd -> tar bytes
proc = subprocess.run(["zstd", "-dc"], input=data_tar_zst, capture_output=True, check=True)
tar_data = proc.stdout

# Extract tar (skip absolute paths, handle symlinks). mode="r" allows seeking
# since the whole tar is in memory.
with tarfile.open(fileobj=io.BytesIO(tar_data), mode="r") as tf:
    for member in tf.getmembers():
        name = member.name.lstrip("./")
        if not name:
            continue
        target = os.path.join(out_dir, name)
        parent = os.path.dirname(target)
        if member.isdir():
            os.makedirs(parent, exist_ok=True)
        elif member.issym():
            os.makedirs(parent, exist_ok=True)
            if os.path.lexists(target):
                os.remove(target)
            os.symlink(member.linkname, target)
        else:
            os.makedirs(parent, exist_ok=True)
            with tf.extractfile(member) as f:
                if f is not None:
                    with open(target, "wb") as out:
                        out.write(f.read())
PYEOF
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/magnitude-desktop $out/bin

    # Copy the whole Electron app (binary + all bundled shared libs) into one dir.
    cp -r $NIX_BUILD_TOP/src/usr/lib/magnitude-desktop/* $out/opt/magnitude-desktop/

    chmod +x $out/opt/magnitude-desktop/magnitude \
             $out/opt/magnitude-desktop/chrome-sandbox \
             $out/opt/magnitude-desktop/chrome_crashpad_handler \
             $out/opt/magnitude-desktop/resources/magnitude \
             $out/opt/magnitude-desktop/resources/desktop-host.node \
             $out/opt/magnitude-desktop/resources/magnitude-command \
             $out/opt/magnitude-desktop/resources/magnitude-service

    # Wrapper: opens the system gate lock (fd 9) + flock, sets up the runtime
    # library path, and runs the Electron binary with the same Chromium flags as
    # the upstream launch script. The lock file is created by systemd.tmpfiles
    # as root (mode 444); the native addon's adoptInstallationLease() requires
    # fd 9 to point at it before exec.
    cat > $out/bin/magnitude-desktop <<'WRAPPER'
#!/bin/sh
set -eu

# Determine the output directory from this script's resolved location.
# The wrapper lives at $out/bin/, so go up one level to get $out.
OUT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
APP_DIR="$(dirname "$OUT_DIR")/opt/magnitude-desktop"

# Gate directory: system-owned, created by systemd.tmpfiles as root (mode 444).
GATE_DIR="/var/lib/magnitude-desktop"
LOCK="$GATE_DIR/installation.lock"

# The native addon's adoptInstallationLease() requires fd 9 to point at the lock
# file (root-owned, no write bits) and a shared flock on it. Open + flock before
# exec so the Electron process inherits both.
exec 9<"$LOCK" || { echo "Magnitude gate dir is missing or unreadable; run 'nixos-rebuild switch' to create /var/lib/magnitude-desktop." >&2; exit 75; }
flock -s -n 9 || { echo "Magnitude is being installed. Try again." >&2; exit 75; }

# Chromium needs libEGL.so.1 (libglvnd) and the native addon needs full systemd.
export LD_LIBRARY_PATH="${systemd}/lib:${libglvnd}/lib:$LD_LIBRARY_PATH"

# Add Chromium flags (mirrors the upstream launch script).
set -- --disable-features=Vulkan,VulkanFromANGLE,DefaultAngleVulkan "$@"
exec "$APP_DIR/magnitude" "$@"
WRAPPER
    chmod +x $out/bin/magnitude-desktop

    # App icon for the desktop entry.
    mkdir -p $out/share/icons/hicolor/256x256/apps
    cp $NIX_BUILD_TOP/src/usr/share/icons/hicolor/256x256/apps/magnitude-desktop.png \
       $out/share/icons/hicolor/256x256/apps/magnitude-desktop.png

    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "magnitude-desktop";
      exec = "magnitude-desktop %U";
      icon = "magnitude-desktop";
      desktopName = "Magnitude";
      genericName = "Local Inference Engine";
      comment = "Discover and run local models";
      categories = ["Development" "Utility"];
      terminal = false;
    })
  ];

  meta = with lib; {
    description = "Magnitude: open-source local inference engine desktop app";
    homepage = "https://magnitude.dev";
    license = licenses.apache-2 .0;
    platforms = ["x86_64-linux"];
    mainProgram = "magnitude-desktop";
  };
}
