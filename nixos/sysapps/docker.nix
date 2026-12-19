# docker.nix — Docker + NVIDIA Container Toolkit so Magnitude runs in a
# container with GPU. The toolkit's driver assertion is satisfied by
# services.xserver.videoDrivers = ["nvidia"] (core/graphics.nix), so no
# suppression flag is needed.
{...}: {
  virtualisation.docker.enable = true;
  hardware.nvidia-container-toolkit.enable = true;
}
