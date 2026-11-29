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
- A systemd **user** service, `ingine`, defined in [home-manager/home.nix](./home-manager/home.nix).
- The ~20 GB pinned model is downloaded hash-verified into `%h/state/ingine/model` on first start (not baked into the Nix store), so it survives GC and updates.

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
| `INGINE_MODEL_DIR` | `%h/state/ingine/model` | Point at an existing download to reuse it |
| `INGINE_ABLATION` | `<model dir>/inkling-2-mini-abliterated.safetensors` | Set empty (`INGINE_ABLATION=`) to serve the original model as `inkling-2-mini` |
| `HOST`, `PORT` | `127.0.0.1`, `8003` | Keep on loopback; no auth is enforced |
| `INGINE_CTX` | `262144` | Lower it to leave GPU memory for other programs |
| `INGINE_EXTRA_ARGS` | empty | Extra server flags, e.g. `--spec-threshold 0.7 --no-vision` |
| `INGINE_START_TIMEOUT` | `300` | Seconds `ingine start` waits for `/health` |

**Notes / removal:**
- On-demand only: no `WantedBy`, so it does **not** start at boot. Stop it before anything else that needs the GPU (e.g. gaming) — only one copy of the model fits on a 32 GB card.
- Requires an NVIDIA driver for CUDA 13 (580+). If you switch NixOS generations and `nvidia-smi` reports a "Driver/library version mismatch", **reboot** before starting ingine so the kernel module matches the userspace libs.
- To disable: set the service off or remove it from [home-manager/home.nix](./home-manager/home.nix). The model lives in `%h/state/ingine/model` (delete that folder to free ~20 GB).

## Non-Standard Configs & Workarounds

Local deviations from stock nixpkgs. **Keep this section current** — every workaround has a removal condition, and after each `nix flake update` you should check whether any of them can be deleted before rebuilding.

### VS Code copilot-sdk runtimes lack execute permission
- **Issue:** [microsoft/vscode#343101](https://github.com/microsoft/vscode/issues/343101) / [NixOS/nixpkgs#573021](https://github.com/NixOS/nixpkgs/issues/573021). nixpkgs installs VS Code's bundled `copilot-sdk-linux-x64` runtimes as mode `0444`, so the Copilot Agent Host can't launch them ("Cannot call write after a stream was destroyed").
- **Workaround:** A boot-time one-shot systemd service, `copilot-runtime-fix` (defined in [nixos/configuration.nix](./nixos/configuration.nix)), copies each `/nix/store/*copilot-sdk-linux-x64*.../copilot-runtime` to a temp file, makes it executable, and bind-mounts that over the original.
- **Removal condition:** Delete the service once nixpkgs ships VS Code with executable runtimes (or an overlay fixes it). Re-run after a rebuild via `sudo systemctl restart copilot-runtime-fix`.

## Structure

### `flake.nix`
The top-level entry point for the entire configuration.  Defines:
- **Inputs**: `nixpkgs` (unstable), `nixpkgs-stable` (for version rollback), `home-manager`, `lanzaboote` (secure boot), and `ingine` (pinned C++/CUDA engine source).
- **Identity variables**: `userName`, `userDescription`, and `hostName` are defined here in one place and passed to all modules via `specialArgs`/`extraSpecialArgs` so they never need to be hardcoded elsewhere.
- **Outputs**: The formatter (alejandra), the NixOS system configuration for `TERRA-NIXOS`, and the Home Manager configuration for `scott@TERRA-NIXOS`.

### `flake.lock`
Auto-generated lock file that pins the exact versions of all flake inputs.  This ensures builds are reproducible.  Updated by `nix flake update`.

### `nixos/configuration.nix`
The main NixOS module.  Responsible for:
- Importing `hardware-configuration.nix`, `core/`, `sysapps/`, and the Home Manager NixOS module.
- Applying overlays and enabling unfree packages.
- Configuring nix settings (flakes, registry, disabling channels).
- Defining the user account (using identity variables from `flake.nix`).
- Configuring Home Manager integration (`useGlobalPkgs`, `useUserPackages`).
- Declaring system-wide packages and services (OpenRazer, LACT, mlocate, plus misc tools: mgba, python3, uv, melonds).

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
| `networking.nix` | Hostname, firewall rules, and NetworkManager |
| `rdp.nix` | Enables GNOME Remote Desktop (RDP) and wires it into the graphical target. The supporting system changes (user linger, GDM autologin) live in `nixos/configuration.nix`. |

### `sysapps/`
System-level application configurations that enable NixOS modules (as opposed to user-level apps in Home Manager).  Currently contains:
- `steam.nix` — Steam with remote play firewall, protontricks, and extest.

### `home-manager/home.nix`
User-level configuration managed by Home Manager (running as a NixOS module).  Uses `useGlobalPkgs` so it shares the system's nixpkgs instance and overlays.  Manages:
- **User packages** (grouped in `let` bindings): core tools (alejandra, git, wget, gh, sbctl), browsers (Floorp), communication (Proton Pass, ProtonVPN, Discord, FileZilla), media (Obsidian, qBittorrent, VLC, GParted, Vesktop), utilities (Polychromatic, RazerGenie, QDirStat, Kdenlive, LocalSend, Eden, Dolphin Emu, LM Studio, etc.), custom apps (Linux Arctis Manager), and an OBS Studio wrapper.
- **Programs**: VS Code, Calibre, Fastfetch, Git, SSH client (with `ssh-agent` service).
- **User services**: Linux Arctis Manager daemon (`arctis-manager`), a one-shot screen lock after boot/autologin (`lock-after-boot`), and the on-demand Ingine inference API (`ingine`).

### `overlays/default.nix`
Defines three overlays; `modifications` and `stable-packages` are applied in both `nixos/configuration.nix` and the flake's Home Manager pkgs:
- `additions` — Exposes custom packages from the `pkgs/` directory.
- `modifications` — Overrides existing nixpkgs packages (currently empty; see [Non-Standard Configs & Workarounds](#non-standard-configs--workarounds) for history).
- `stable-packages` — Makes `nixpkgs-stable` available as `pkgs.stable` for version rollback.

### `pkgs/default.nix`
Custom package definitions.  Currently defines three apps:
- `linuxArctisManager` — Open-source replacement for SteelSeries GG to manage Arctis headsets on Linux.
- `pkhex` — PKHeX wrapper; the vendored `PKHeX.exe` must be git-tracked or it won't exist in the flake's store copy (see `.gitignore`).
- `helium` — Helium hotspots app.

Also contains [ingine.nix](./pkgs/ingine.nix) — the C++/CUDA engine for abliterated Inkling-2-Mini, built from source against nixpkgs' CUDA 13 toolkit and consumed directly from `home-manager/home.nix` via `pkgs.callPackage`.

Both are consumed directly from `home-manager/home.nix` via `pkgs.callPackage`.

## Acknowledgement
The current configuration borrows from [the nix-starter-configs](https://github.com/Misterio77/nix-starter-configs/tree/main) repo by [Misterio77](https://github.com/Misterio77).  Their repository made it much easier to start configuring my setup.

The Ingine inference API is adapted from [inkling-2-mini-abliterated-ingine](https://github.com/satellitedown/inkling-2-mini-abliterated-ingine) by [satellitedown](https://github.com/satellitedown) — a custom C++/CUDA engine for serving an abliterated Inkling-2-Mini on a single RTX 5090.
