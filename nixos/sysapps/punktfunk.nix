# punktfunk.nix — the Punktfunk streaming host.
#
# Punktfunk (unom/punktfunk) streams this desktop or a game to Macs, PCs, phones,
# tablets and TVs; every client gets its own virtual display at its own native
# resolution and refresh rate, so one box serves several devices at once without
# rearranging the real monitors. Capture is GPU end to end (dmabuf -> CUDA/Vulkan ->
# NVENC on the RTX 5090) and the native `punktfunk/2` protocol runs QUIC on UDP 9777,
# with one-time SPAKE2 PIN pairing and pinned identities after that — no account and
# no cloud.
#
# It is not in nixpkgs. Upstream ships its own flake — the packages, this NixOS module
# (packaging/nix/nixos-module.nix) and signed binaries on https://nix.unom.io — and we
# import that module rather than repackage the 60+ crate Rust/C++/bun workspace (see
# the `punktfunk` input in flake.nix, and the cache in core/nix.nix). On top of the
# packages, the module supplies what the deb/rpm do imperatively:
#
#   * the `punktfunk-host` systemd *user* unit, plus the console (`punktfunk-web`,
#     HTTPS on TCP 47992) and the plugin/script runner (`punktfunk-scripting`) that
#     ship with it — both enabled by default alongside the host;
#   * udev rules plus uinput/uhid/vhci-hcd for the virtual gamepads, and the 32 MB UDP
#     socket buffers the >1 Gbps media plane needs;
#   * `input`/`punktfunk` group membership for the user, and the CAP_SYS_NICE
#     `punktfunk-encode-worker` wrapper (the PyroWave Vulkan priority path);
#   * the firewall openers for the native ports.
#
# The host drives the live compositor through xdg-desktop-portal; the GNOME desktop
# module here already enables the portal together with its backend.
{
  inputs,
  pkgs,
  userName,
  ...
}: {
  imports = [inputs.punktfunk.nixosModules.default];

  services.punktfunk.host = {
    enable = true;

    # The host as upstream built it — the signed cache store path — not a rebuild from
    # our nixpkgs, which is what this tag's module would otherwise do (`systemBuilt`, an
    # hour of Rust). The six libraries a shared GPU driver actually loads (glibc 2.44,
    # libstdc++ 16.2, libdrm 2.4.134, wayland 1.26, libxcb 1.17, zlib 1.4) match this
    # system's exactly; zstd and expat are newer on both sides and ABI-stable. Encoding
    # and decoding here run on NVIDIA's own driver libraries, not Mesa. If a GPU path
    # ever refuses the cached build, fall back to building it against our nixpkgs:
    #   package = (inputs.punktfunk.lib.packagesWith pkgs).punktfunk-host;
    package = inputs.punktfunk.packages.${pkgs.stdenv.hostPlatform.system}.punktfunk-host;

    # This is a desktop somebody logs into, so bind the host to the graphical session:
    # it dies and comes back with GNOME instead of outliving it and holding a dead
    # Wayland socket and portal connection. That failure is silent — the host still
    # listens and answers, but every later session fails at capture.
    desktopSession = true;

    # Run the host in this user's `systemd --user` manager and scope the units to the
    # user (`ConditionUser`), so no other manager — root's included — can start a
    # second copy that takes the fixed ports from the real one. Also puts the user in
    # `input` and `punktfunk`, which the virtual gamepads need.
    users = [userName];

    # Open the NATIVE ports: UDP 9777 (QUIC control and media), 9778 (browser
    # streaming) and 5353 (mDNS discovery), TCP 47990 (management API) and, through
    # the console, TCP 47992/47993 — plus the GameStream/Moonlight-compatible planes
    # enabled below.
    openFirewall = true;

    # Serve stock Moonlight clients alongside the native protocol: the host unit runs
    # `serve --gamestream` and opens TCP 47984/47989/48010 and UDP 47998/47999/48000.
    # Moonlight pairs over plain HTTP, so this is trusted-LAN only. The ports are the
    # ones Sunshine/Apollo would take, and none of them run here.
    gamestream = true;

    # The patched, `pipewire-hdr` gamescope is off: this box streams its GNOME desktop
    # (Mutter portal) and fullscreen games, not nested gamescope sessions, so enabling
    # it would only cost a gamescope build from source. Flip it on to stream true
    # HDR10 off gamescope-spawned sessions instead.
    gamescopeHdr = false;
  };
}
