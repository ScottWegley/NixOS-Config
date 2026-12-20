# NixOS Config Information

## Purpose

This document is intended to serve as a refresher to myself about the intricacies of my NixOS configuration.

## Common Commands

### Update Flake Inputs
```
sudo nix flake update --flake <path_to_folder_with_flake.nix>
```
This updates `flake.lock` to the latest versions of all inputs (nixpkgs, home-manager, lanzaboote, etc.).

### Rebuild System
```
sudo nixos-rebuild switch --flake <path_to_folder_with_flake.nix>
```
Builds and activates the configuration from the current `flake.lock`.  The `--upgrade` flag is a **channels** feature and has no effect here since channels are disabled.  The correct workflow is: run `nix flake update` first, then `nixos-rebuild switch`.

### Garbage collection
```
sudo nix-collect-garbage -d
```
Deletes all unreachable Nix store paths and frees space after old generations are removed.

To keep only the last 5 system generations before collecting garbage:
```
sudo nix-env --delete-generations +5 --profile /nix/var/nix/profiles/system
sudo nix-collect-garbage -d
```

### Ingine (local LLM inference API)
A local, OpenAI-/Anthropic-compatible API for **abliterated Inkling-2-Mini** (125B MoE), served by [ingine](https://github.com/satellitedown/inkling-2-mini-abliterated-ingine) — a custom C++/CUDA engine built for the RTX 5090 (`sm_120a`, CUDA 13). It runs on-demand (not at boot), answers via `http://127.0.0.1:8003/v1`, and supports text + images with up to 262,144 tokens of context.

**What it is in this config:**
- The engine is built from source by [pkgs/ingine.nix](./pkgs/ingine.nix) (exposed as the `ingine-serve` flake package).
- A systemd **user** service, `ingine`, defined in [home-manager/ingine.nix](./home-manager/ingine.nix).
- The ~20 GB pinned model is downloaded hash-verified into `$STATE_DIRECTORY/model` (`/home/scott/.local/state/ingine/model`) on first start (not baked into the Nix store), so it survives GC and updates.

**Commands** (the `ingine` CLI is a thin wrapper around the user unit):
```
ingine start      # start in background, wait until /health answers, print API URL
ingine stop       # stop and free the GPU
ingine status     # state + /health + served model + GPU memory (exit 0 ready)
ingine logs [-f]  # journalctl --user -u ingine
```
Equivalent raw systemd commands: `systemctl --user start/stop/status ingine`.

**First start:** downloads ~20 GB of the pinned checkpoint, verifies each file's SHA-256, then loads the model (~1–3 min; pushes 35–55 GB into RAM and ~24 GiB into GPU memory). It is resumable — if interrupted, re-run `ingine start` to continue.

**Example request:**
```
curl -s http://127.0.0.1:8003/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "inkling-2-mini-abliterated",
    "messages": [{"role": "user", "content": "Explain how hash maps handle collisions."}],
    "reasoning_effort": "low",
    "max_tokens": 4096
  }'
```

**Tuning (env vars, set in `~/.config/ingine/env` or exported):**
| Var | Default | Notes |
|---|---|---|
| `INGINE_MODEL_DIR` | `$STATE_DIRECTORY/model` (`/home/scott/.local/state/ingine/model`) | Point at an existing download to reuse it |
| `INGINE_ABLATION` | `<model dir>/inkling-2-mini-abliterated.safetensors` | Set empty (`INGINE_ABLATION=`) to serve the original model as `inkling-2-mini` |
| `HOST`, `PORT` | `127.0.0.1`, `8003` | Keep on loopback; no auth is enforced |
| `INGINE_CTX` | `262144` | Lower it to leave GPU memory for other programs |
| `INGINE_EXTRA_ARGS` | empty | Extra server flags, e.g. `--spec-threshold 0.7 --no-vision` |
| `INGINE_START_TIMEOUT` | `300` | Seconds `ingine start` waits for `/health` |

**Notes / removal:**
- On-demand only: no `WantedBy`, so it does **not** start at boot. Stop it before anything else that needs the GPU (e.g. gaming) — only one copy of the model fits on a 32 GB card.
- Requires an NVIDIA driver for CUDA 13 (580+). If you switch NixOS generations and `nvidia-smi` reports a "Driver/library version mismatch", **reboot** before starting ingine so the kernel module matches the userspace libs.
- To disable: set the service off or remove it from [home-manager/ingine.nix](./home-manager/ingine.nix). The model lives in `$STATE_DIRECTORY/model` (`/home/scott/.local/state/ingine/model`; delete that folder to free ~20 GB).

### Magnitude (Docker container)
A local inference engine that spreads models across GPU, RAM, and SSD. It runs as a **Docker container** using the official [`magnitudedev/magnitude`](https://github.com/magnitudedev/magnitude) image — not a NixOS package. This sidesteps the NixOS stub-ld / missing libstdc++ issue that made the ICN inference engine exit 127 when packaged natively (the container has its own glibc + dynamic loader). It serves an OpenAI-/Anthropic-compatible API and a browser app on port `10100`, and uses the RTX 5090 via CUDA.

**What it is in this config:**
- The engine runs from the official Docker image `magnitudedev/magnitude` (pulled from Docker Hub), launched with GPU passthrough through the NVIDIA Container Toolkit's CDI runtime: `--device nvidia.com/gpu=all`.
- NixOS enables the container runtime via [nixos/sysapps/docker.nix](./nixos/sysapps/docker.nix): `virtualisation.docker.enable = true` and `hardware.nvidia-container-toolkit.enable = true` (the toolkit's driver assertion passes via `services.xserver.videoDrivers = ["nvidia"]` in `core/graphics.nix`).
- All data — models, settings, the network key, and the installation's identity — lives in the Docker named volume `magnitude:/data`.

**Commands:**
```
# Start (GPU)
docker run -d --name magnitude --restart unless-stopped \
  --device nvidia.com/gpu=all -p 10100:10100 -v magnitude:/data magnitudedev/magnitude

# Stop / remove
docker stop magnitude        # stop, keep data in the volume
docker rm -f magnitude       # remove container (data stays in the 'magnitude' volume)

# Models
docker exec magnitude magnitude models recommend --limit 5
docker exec magnitude magnitude models pull "MODEL_ID"
docker exec magnitude magnitude models show "MODEL_ID"

# Hardware check (GPU + memory Magnitude sees)
docker exec magnitude magnitude hardware
```

**First start:** generates a network key (the API key for everything outside the container) and prints it once in `docker logs magnitude`. It is saved as `network.apiKey` in `/data/.magnitude/config.json`; recreating the container on the same volume keeps it. Read it again with:
```
docker exec magnitude cat /data/.magnitude/config.json
```

**Example request:**
```
curl -s http://localhost:10100/inference/v1/chat/completions \
  -H 'Authorization: Bearer <network-key>' \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "<MODEL_ID>",
    "messages": [{"role": "user", "content": "Explain how hash maps handle collisions."}]
  }'
```

**Notes / removal:**
- Keep `-v magnitude:/data` on every run — without it, all models, settings, and the network key are lost when the container is removed.
- Use `--device nvidia.com/gpu=all`, **not** `--gpus all`. The host also has an AMD GPU (amdgpu) with no CDI spec, so `--gpus all` fails with "AMD CDI spec not found". The NVIDIA-only CDI flag works cleanly.
- To disable: stop/remove the container. Free disk space with `docker volume rm magnitude` (destroys models/settings).

## Non-Standard Configs & Workarounds

Local deviations from stock nixpkgs. **Keep this section current** — every workaround has a removal condition, and after each `nix flake update` you should check whether any of them can be deleted before rebuilding.

### Ingine model download fails under ProtectSystem=strict
- **Issue:** The `ingine` user service ran with `ProtectSystem=strict` (whole FS read-only except /dev,/proc,/sys) but had no writable state directory, so the hash-verified ~20 GB model download into `%h/.local/state/ingine/model` failed.
- **Fix:** Added `StateDirectory = "ingine";` to the service and switched all model paths from `%h/.local/state/ingine/model` to `%S/model` (which expands to `/home/scott/.local/state/ingine`). The prestart now uses `$STATE_DIRECTORY/model`. Verified writable under the full sandbox combo (`ProtectSystem=strict`, `ProtectHome=false`, `PrivateTmp=true`, `NoNewPrivileges=true`, `UMask=0077`).

### RDP remote login: polkit rule for the gnome-remote-desktop system daemon
- **Issue:** Remote login over RDP (port 3389, the `gnome-remote-desktop` *system* daemon — desktop sharing uses port 3390, the *user-session* daemon) failed on every connection. The system daemon asks GDM's DisplayFactory to create a remote display, which needs the polkit action `org.gnome.displaymanager.displayfactory.manage-user-displays`. GDM's policy defaults that action to `auth_admin`, and GDM's own rule (`20-gdm.rules`) only grants it to subjects in group `gdm` running inside `gnome-headless-session@<user>.service`. The system daemon (user `gnome-remote-desktop`, unit `gnome-remote-desktop.service`) matches neither — and the `gdm` group is empty on NixOS — so GDM answered "Not authorized for action …", the system daemon aborted the handover, and the RDP client got `ERRINFO_CB_CONNECTION_CANCELLED`.
- **Fix:** a `security.polkit.extraConfig` rule in `core/rdp.nix` granting that action to subject user `gnome-remote-desktop`. (`core/rdp.nix` also orders the daemon after `display-manager.service` instead of `gdm.service`, which NixOS masks.)
- **Removal condition:** drop the rule when nixpkgs' `gnome-remote-desktop` module or GDM's rule covers the system daemon (e.g. it runs as a member of the `gdm` group, or GDM's rule starts matching `gnome-remote-desktop.service`). Related: [nixpkgs#504490](https://github.com/NixOS/nixpkgs/issues/504490) — the handover daemon not starting in the headless session (fixed upstream in gnome-settings-daemon 50+; this system runs 51.1).

## Structure

### `flake.nix`
The top-level entry point for the entire configuration.  Defines:
- **Inputs**: `nixpkgs` (unstable), `nixpkgs-stable` (for version rollback), `home-manager`, `lanzaboote` (secure boot), and `ingine` (pinned C++/CUDA engine source).
- **Identity variables**: `userName`, `userDescription`, and `hostName` are defined here in one place and passed to all modules via `specialArgs`/`extraSpecialArgs` so they never need to be hardcoded elsewhere.
- **Outputs**: The formatter (alejandra), the custom packages (`ingine-serve`, `floorp`, `helium`, `pkhex`, `linuxArctisManager`), and the NixOS system configuration for `TERRA-NIXOS`. Home Manager is consumed as a NixOS module — there is no standalone `homeConfigurations` output.

### `flake.lock`
Auto-generated lock file that pins the exact versions of all flake inputs.  This ensures builds are reproducible.  Updated by `nix flake update`.

### `nixos/configuration.nix`
The main NixOS module.  Responsible for:
- Importing `hardware-configuration.nix`, `core/`, `sysapps/`, and the Home Manager NixOS module.
- Applying the overlay stack (`overlays/default.nix`'s `all` list) and enabling unfree packages.
- Configuring Home Manager integration (`useGlobalPkgs`, `useUserPackages`) with the identity variables from `flake.nix`.
- Declaring the remaining system-wide packages (OpenRazer, mlocate, plus misc tools: mgba, melonds, wine, python3, uv, faugus-launcher, libfaketime) and services (LACT, locate, udev rules, polkit).

Everything else lives in dedicated modules: nix settings and GC in `core/nix.nix`, the user account (including `linger`) in `core/user.nix`, the extra mounts in `core/mounts.nix`, Docker + the NVIDIA Container Toolkit (for Magnitude) in `sysapps/docker.nix`, and Discord/Vesktop in `sysapps/discord.nix`.

### `nixos/hardware-configuration.nix`
Auto-generated by `nixos-generate-config`.  Defines hardware-specific settings like kernel modules, filesystem mounts, and CPU microcode.  **Do not edit by hand** — it may be overwritten by future invocations of `nixos-generate-config`.

### `nixos/core/`
Modularized core system configuration, united by `default.nix` which imports:
| File | Purpose |
|---|---|
| `audio.nix` | PipeWire audio (with PulseAudio compatibility and ALSA 32-bit support) |
| `bootloader.nix` | Lanzaboote secure boot, EFI settings, and Windows dual-boot entry |
| `desktop.nix` | GNOME desktop environment, GDM display manager, and CUPS printing |
| `graphics.nix` | Nvidia GPU drivers (open kernel module), X11, and keyboard layout |
| `locale.nix` | Timezone (America/Phoenix) and locale settings (en_US.UTF-8) |
| `mounts.nix` | Extra data/Windows drive mounts (`/mnt/nix-extra`, `/mnt/windows-data`, `/mnt/windows-extra`) with automount |
| `networking.nix` | Hostname, firewall rules, and NetworkManager |
| `nix.nix` | Nix daemon settings, flake registry, and weekly garbage collection |
| `rdp.nix` | Enables GNOME Remote Desktop (RDP), wires it into the graphical target (ordered against `display-manager.service`, since NixOS masks `gdm.service`), and carries the polkit rule for RDP remote login (workaround below). |
| `user.nix` | The main user account, including `linger` so user units run without an interactive login |

### `sysapps/`
System-level application configurations that enable NixOS modules (as opposed to user-level apps in Home Manager).  Currently contains:
- `steam.nix` — Steam with remote play firewall, protontricks, and extest.
- `docker.nix` — Docker + NVIDIA Container Toolkit so Magnitude runs in a container with GPU.
- `discord.nix` — Discord (overlaid to fix its updater) and Vesktop (from `pkgs.stable`), plus the discord `.desktop` entry.

### `home-manager/`
User-level configuration managed by Home Manager (running as a NixOS module).  Uses `useGlobalPkgs` so it shares the system's nixpkgs instance and overlays.  Split into focused modules:
- `home.nix` — imports the modules below; sets the programs: VS Code, Calibre, Fastfetch, Git, SSH client (with `ssh-agent` service), and `systemd.user.startServices`.
- `packages.nix` — **user packages** (grouped in `let` bindings): core tools (alejandra, git, wget, gh, sbctl), browsers (Floorp, Helium), communication (Proton Pass, ProtonVPN, FileZilla), media (Obsidian, qBittorrent, VLC, GParted), utilities (Polychromatic, RazerGenie, QDirStat, Kdenlive, LocalSend, Eden, Dolphin Emu, LM Studio, etc.), custom apps (PokeFinder, Linux Arctis Manager, PKHeX), and the OBS Studio wrapper + desktop entry.
- `services.nix` — **user services**: the Linux Arctis Manager daemon (`arctis-manager`).
- `ingine.nix` — the on-demand **Ingine inference API** (`ingine`): env-driven prestart/launcher scripts, the `ingine` CLI wrapper, and the systemd user service.

### `overlays/default.nix`
Defines three overlays plus an `all` list (the full stack, in application order). `flake.nix` (for the `packages` output) and `nixos/configuration.nix` apply `all`, so both nixpkgs scopes always get the same overlays:
- `additions` — Exposes custom packages from the `pkgs/` directory.
- `modifications` — Overrides existing nixpkgs packages. Currently overrides `discord` to fix its updater (`disable-breaking-updates.py`) and stage-modules handling, and patches `build_info.json`.
- `stable-packages` — Makes `nixpkgs-stable` available as `pkgs.stable` for version rollback.

### `pkgs/default.nix`
Registry of the custom packages this flake builds. Consumed through the `additions` overlay, so they appear as `pkgs.<name>` in both the NixOS and Home Manager scopes — and in the flake's `packages` output for standalone builds:
- `linuxArctisManager` — Open-source replacement for SteelSeries GG to manage Arctis headsets on Linux.
- `pkhex` — PKHeX wrapper; the vendored `PKHeX.exe` must be git-tracked or it won't exist in the flake's store copy (see `.gitignore`).
- `helium` — Helium, a privacy-focused Chromium-based browser (packaged from the upstream binary release).
- `floorp` — Floorp, a privacy-focused Firefox-based browser (packaged from the upstream binary release).
- `ingine` — [ingine.nix](./pkgs/ingine.nix): the C++/CUDA engine for abliterated Inkling-2-Mini, built from source against nixpkgs' CUDA 13 toolkit from the pinned `inputs.ingine` source.

`browser-runtime-libs.nix` is a helper (not a package): the shared runtime library list for the bundled-browser packages, consumed via `callPackage` from `floorp.nix` and `helium.nix`.

## Acknowledgement
The current configuration borrows from [the nix-starter-configs](https://github.com/Misterio77/nix-starter-configs/tree/main) repo by [Misterio77](https://github.com/Misterio77).  Their repository made it much easier to start configuring my setup.

The Ingine inference API is adapted from [inkling-2-mini-abliterated-ingine](https://github.com/satellitedown/inkling-2-mini-abliterated-ingine) by [satellitedown](https://github.com/satellitedown) — a custom C++/CUDA engine for serving an abliterated Inkling-2-Mini on a single RTX 5090.
