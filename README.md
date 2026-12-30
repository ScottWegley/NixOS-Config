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
Builds and activates the configuration from the current `flake.lock`. The `--upgrade` flag is a **channels** feature and has no effect here since channels are disabled. The correct workflow is: run `nix flake update` first, then `nixos-rebuild switch`. The included `./update.sh` wraps updating, lockfile inspection, confirmation, switching, and closure diffing.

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

### Basalt (local LLM inference API)
A local, OpenAI-/Anthropic-compatible API for the `.basalt` model packs, served by [Basalt](https://github.com/jesdga95/basalt) — a C++/CUDA inference engine built for NVIDIA Blackwell (this card's `sm_120`, CUDA 13). It runs on-demand (not at boot), answers on `http://127.0.0.1:8003/v1`, speaks the OpenAI, Anthropic, Responses and Kobold APIs, serves a stats/web page on the same port, and reads images (and video, on the models that take it).

**What it is in this config:**
- Model metadata and the default selection live in [basalt-defaults.nix](./basalt-defaults.nix). The engine is built by [pkgs/basalt.nix](./pkgs/basalt.nix) against nixpkgs' CUDA 13 toolkit; its compiled architecture list is derived from that shared table (`qwen4exp` covers both `flashnext` and `qwen4`). The package version is read from the pinned source's `CMakeLists.txt`.
- The server half is Basalt's own Python (`serve/`), which `basalt serve` runs over the compiled engine. The derivation installs the tree a release archive unpacks to — `bin/`, `serve/`, `data/`, `tools/`, `docs/`, `uv.lock` — under one root, because the engine finds all of it relative to the directory *above* its binary. The Python environment is a Nix `python3.withPackages` set linked in as `.venv/bin/python`; Nixpkgs' Python carries PEP 668's `EXTERNALLY-MANAGED` marker, which is exactly what `serve/doctor.py` looks for to accept an interpreter whose packages the distro chose, so the versions `uv.lock` pins need not match (only their presence is checked). `BASALT_PYTHON_ENV=OFF` keeps the build's `uv sync` (a network fetch) out of the Nix build.
- A systemd **user** service, `basalt`, defined in [home-manager/basalt.nix](./home-manager/basalt.nix). **Router mode is the default.** [home-manager/basalt_router.py](./home-manager/basalt_router.py) renders `~/.local/state/basalt/basalt_config.json` in generated-router mode at startup and after pulls. It includes only downloaded packs because Basalt rejects a router config containing a missing model file.
- Packs are downloaded into `~/.local/state/basalt/models` (not baked into the Nix store), so they survive GC and updates. The default selected pack is **`mistral5`**. The router lazy-loads one model at a time; already downloaded models can be switched by API model ID without restarting. A newly pulled pack is added to the generated config, but a running router needs a restart to learn about it.

**Models** — `basalt models` prints this table with what is already downloaded:

| Alias | Model | Pack | Size |
|---|---|---|---|
| `mistral5` | Mistral 5 Nano Preview — text and images, MTP drafter | `Mistral-5-Nano-Preview-MXFP4.basalt` | 59.2 GB |
| `inkling2` | Inkling 2 Mini — images, no video | `Inkling-2-Mini-NVFP4-MX8.basalt` | 19.6 GB |
| `qwen4` | Qwen4-35B-A3B — images and video | `Qwen4-35B-A3B-NVFP4.basalt` | 34.4 GB |
| `museglimmer` | Muse Glimmer 1.5 — dense; images and video | `Muse-Glimmer-1.5-30B-NVFP4.basalt` | 19.3 GB |
| `flashnext` | Qwen3.8-Flash-Next — images and video | `Qwen3.8-FN-NVFP4-DQ6_K.basalt` | 131.7 GB |
| `deepseek` | DeepSeek-V4.1-Flash — images, no video | `DeepSeek-V4.1-Flash-1017-UD-IQ1_M.basalt` | 260 GB |

**Commands** (the `basalt` CLI drives the user unit, downloads packs, and hands anything else to the engine):
```
basalt start      # download the selected pack if needed, render the router, wait for checks
basalt stop       # stop and free the GPU
basalt status     # unit state + API readiness (a lazy model may be unloaded)
basalt logs [-f]  # journalctl --user -u basalt
basalt models     # all known models, their sizes, and which are downloaded
basalt pull X     # download a pack and refresh the generated router config
basalt doctor     # Basalt's own checks: driver, GPU, cuBLAS, Python, settings, port
basalt --version  # anything else goes to the engine (`serve`, `--help`, `config check`, ...)
```
Equivalent raw systemd commands: `systemctl --user start/stop/status basalt`.

**First start:** downloads the selected pack (`hf download`, resumable — interrupt it and re-run to continue), renders a router containing every downloaded pack, and starts Basalt. `/health` can report `"loaded": false` while a lazy model is unloaded. `basalt start` waits for the API and the selected model's checks, not for weights to load immediately.

**Example request (the default model):**
```
curl -s http://127.0.0.1:8003/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "mistral5",
    "messages": [{"role": "user", "content": "Explain how hash maps handle collisions."}],
    "reasoning_effort": "low",
    "max_tokens": 4096
  }'
```

**Tuning (env vars, set in `~/.config/basalt/env`; file assignments override exported values):**
| Var | Default | Notes |
|---|---|---|
| `BASALT_MODEL` | `mistral5` | Selected pack and target of KV/context overrides |
| `BASALT_KV` | the selected model's recommendation (`fp8`, `int8`) | Overrides that model when the router is rendered |
| `HOST`, `PORT` | `127.0.0.1`, `8003` | Used in the generated router; for a custom config, its `server` block supplies defaults unless explicitly set. Keep on loopback (no auth is enforced) |
| `BASALT_MAX_CONTEXT` | the selected model's recommendation | Overrides that model when the router is rendered; other models keep their own values |
| `BASALT_MODEL_DIR` | `~/.local/state/basalt/models` | Point at an existing download to reuse it; custom paths need write access (see below) |
| `HF_HUB_CACHE` | `~/.local/state/basalt/hf-cache` | Downloader cache, kept writable by the service sandbox |
| `BASALT_CONFIG` | empty | Empty uses the generated router; set a custom v2 config to bypass generation and downloads |
| `BASALT_EXTRA_ARGS` | empty | Extra command-line flags; command line wins over config, but `--model`/`--alias` cannot be used with `--config` |
| `BASALT_START_TIMEOUT` | `1800` | Seconds `basalt start` waits for API/model checks |

After changing `BASALT_MODEL`, `HOST`/`PORT`, KV/context overrides, or `BASALT_MODEL_DIR`, restart the service to re-render the router (`basalt stop && basalt start`, or `systemctl --user restart basalt`). Switching API model IDs between already downloaded models does not require a restart.

**Notes / removal:**
- On-demand only: no `WantedBy`, so it does **not** start at boot. Stop it before anything else that needs the GPU (e.g. gaming): the experts that do not fit in VRAM are computed on the CPU and pinned in RAM, and a big pack takes both.
- **Magnitude holds the card.** The container below runs on the same GPU, and a start while it holds ~28 GB refuses with `spill plan: even with every expert in RAM the card is N MiB short (--max-context …)` — that is the plan failing on free VRAM, not a broken install. `docker stop magnitude` first, or check with `nvidia-smi`.
- Requires an NVIDIA driver of the R580 branch or newer for CUDA 13 (this machine runs 620.x). If you switch NixOS generations and `nvidia-smi` reports a "Driver/library version mismatch", **reboot** before starting Basalt so the kernel module matches the userspace libs.
- `basalt doctor` is the first thing to run when something looks wrong: one line per check (driver, GPU, cuBLAS, Python, the model file, the port), exit 1 when one fails. `basalt serve` runs the same checks before it starts.
- To disable: remove `./basalt.nix` from the imports in [home-manager/home.nix](./home-manager/home.nix). Packs live in `~/.local/state/basalt/models`; delete a pack there to free its space (none of them is in the Nix store).
- The generated router is runtime state, not a file to edit by hand. Change [basalt-defaults.nix](./basalt-defaults.nix) and rebuild for persistent model changes, or set `BASALT_CONFIG` to a custom v2 config. After `basalt pull`, restart a running service to add the new pack to its router.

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

### Punktfunk (desktop/game streaming host)
A low-latency streaming host: it sends this desktop or a game to Macs, PCs, phones, tablets and TVs, giving each client **its own virtual display at its own native resolution and refresh rate** — several devices off one box, without touching the real monitors. Capture is GPU end to end (`dmabuf → CUDA/Vulkan → NVENC` on the RTX 5090), and the native `punktfunk/2` protocol runs QUIC on UDP 9777, with one-time SPAKE2 PIN pairing and pinned identities after that (no account, no cloud).

**What it is in this config:**
- **Not in nixpkgs.** Upstream ships its own flake — the packages, a NixOS module and signed binaries on `https://nix.unom.io`. We import that module instead of repackaging the 60+ crate Rust/C++/bun workspace: the `punktfunk` input in [flake.nix](./flake.nix) is pinned to release tag `v0.49.0`, [nixos/sysapps/punktfunk.nix](./nixos/sysapps/punktfunk.nix) imports `nixosModules.default` and enables the host, and [nixos/core/nix.nix](./nixos/core/nix.nix) adds the cache substituter and its public key.
- **Host only.** The native Linux client and the seat supervisor keep their defaults off; the management console (`punktfunk-web`, HTTPS on 47992) and the plugin runner (`punktfunk-scripting`) ship with the host, as upstream ships them.
- **Cached build.** `host.package` points at upstream's own flake package (the signed cache build) — this tag's module would otherwise rebuild the host from our nixpkgs (an hour of Rust). The shared libraries a GPU driver loads match ours (glibc 2.44, libstdc++ 16.2, libdrm, wayland, libxcb, zlib); if a GPU path ever refuses the cached build, fall back to `(inputs.punktfunk.lib.packagesWith pkgs).punktfunk-host`.
- **Desktop session.** `desktopSession = true` hangs the `systemd --user` host off `graphical-session.target`, so it restarts with GNOME instead of outliving a compositor restart with a dead Wayland socket and portal connection. `users = [ "scott" ]` scopes the units (`ConditionUser`, so root's manager cannot start a second host that steals the ports) and puts the user in the `input`/`punktfunk` groups for the virtual gamepads; lingering is already on in [core/user.nix](./nixos/core/user.nix).
- **Ports.** `openFirewall = true` opens the native planes — UDP 9777 (QUIC), 9778 (browser streaming), 5353 (mDNS) and TCP 47990 (management API), plus 47992/47993 for the console. `gamestream = true` adds the Moonlight-compatible planes: TCP 47984/47989/48010 and UDP 47998/47999/48000, and the host unit runs `serve --gamestream`. There is no Sunshine or Apollo on this box, so those fixed ports are free; Moonlight pairs over plain HTTP, so that plane is trusted-LAN only. The patched gamescope for HDR (`gamescopeHdr`) is off: this box streams the GNOME desktop and fullscreen games, so it would only cost a gamescope build.

**Commands:**
```
systemctl --user status punktfunk-host     # also punktfunk-web, punktfunk-scripting
systemctl --user restart punktfunk-host
journalctl --user -u punktfunk-host -f
```
The console is at `https://localhost:47992` (it generates the login password on first start, under `~/.config/punktfunk/`); a client pairs with the PIN it shows. A switch that changes the packages restarts the user units through the module's `punktfunk-restart-user-units`.

**Notes / removal:**
- **First rebuild, pass the cache by hand.** `nix.settings` in [core/nix.nix](./nixos/core/nix.nix) only takes effect once the new generation is active, so the switch that first installs punktfunk would substitute from the old configuration — and, missing the cache, build the host locally. Prime it once:
  ```
  sudo nixos-rebuild switch --flake /home/scott/nix#TERRA-NIXOS \
    --option extra-substituters https://nix.unom.io \
    --option extra-trusted-public-keys punktfunk-cache-1:yhOJmHxzg6tzXpxSFzlYn6Pc6r0jHprsWqt8MZC654o=
  ```
  Every rebuild after that picks the cache up from the system configuration (including `./update.sh`).
- The host starts at the desktop login (`desktopSession`), so log in on the box before a client connects; there is no boot-time appliance mode here (`autoStart` plus `linger` is the path if that is ever wanted).
- Update: bump the tag in [flake.nix](./flake.nix), then `nix flake lock --update-input punktfunk` and rebuild — tags are published to the cache, so no local build. Do **not** set `inputs.punktfunk.inputs.nixpkgs.follows = "nixpkgs"`: that re-keys every punktfunk store path and turns the cache off.
- The first evaluation is slower than usual: upstream's crane build machinery resolves a pinned `microsoft/windows-rs` git revision, so Nix fetches that repository once (kept in `~/.cache/nix/git`).
- To disable: remove `./punktfunk.nix` from [sysapps/default.nix](./nixos/sysapps/default.nix). The substituter in `core/nix.nix` can stay (idle it costs nothing) or be dropped with it.

## Non-Standard Configs & Workarounds

Local deviations from stock nixpkgs. **Keep this section current** — every workaround has a removal condition, and after each `nix flake update` you should check whether any of them can be deleted before rebuilding.

### Basalt model download under ProtectSystem=strict
- **Issue:** The service ran with `ProtectSystem=strict` (whole FS read-only except /dev,/proc,/sys) but had no writable state directory, so the pack download into `~/.local/state/basalt/models` failed. (This is how it failed with the engine this replaced, whose model lived in `%h/.local/state/ingine/model`.)
- **Fix:** `StateDirectory = "basalt";` makes the default model, generated-router, and totals directory writable. `ReadWritePaths` also allows the optional Basalt cache and `/mnt/nix-extra` without making all of `$HOME` or `/mnt` writable.
- **Removal condition:** none — it is the shape the service wants. For a custom `BASALT_MODEL_DIR` outside the state directory, keep `StateDirectory` and add a matching `ReadWritePaths` entry. The unit already includes `/mnt/nix-extra`; dropping `StateDirectory` alone does not make another path writable under `ProtectSystem=strict`.

### RDP remote login: polkit rule for the gnome-remote-desktop system daemon
- **Issue:** Remote login over RDP (port 3389, the `gnome-remote-desktop` *system* daemon — desktop sharing uses port 3390, the *user-session* daemon) failed on every connection. The system daemon asks GDM's DisplayFactory to create a remote display, which needs the polkit action `org.gnome.displaymanager.displayfactory.manage-user-displays`. GDM's policy defaults that action to `auth_admin`, and GDM's own rule (`20-gdm.rules`) only grants it to subjects in group `gdm` running inside `gnome-headless-session@<user>.service`. The system daemon (user `gnome-remote-desktop`, unit `gnome-remote-desktop.service`) matches neither — and the `gdm` group is empty on NixOS — so GDM answered "Not authorized for action …", the system daemon aborted the handover, and the RDP client got `ERRINFO_CB_CONNECTION_CANCELLED`.
- **Fix:** a `security.polkit.extraConfig` rule in `core/rdp.nix` granting that action to subject user `gnome-remote-desktop`. (`core/rdp.nix` also orders the daemon after `display-manager.service` instead of `gdm.service`, which NixOS masks.)
- **Removal condition:** drop the rule when nixpkgs' `gnome-remote-desktop` module or GDM's rule covers the system daemon (e.g. it runs as a member of the `gdm` group, or GDM's rule starts matching `gnome-remote-desktop.service`). Related: [nixpkgs#504490](https://github.com/NixOS/nixpkgs/issues/504490) — the handover daemon not starting in the headless session (fixed upstream in gnome-settings-daemon 50+; this system runs 51.1).

## Structure

### `flake.nix`
The top-level entry point for the entire configuration.  Defines:
- **Inputs**: `nixpkgs` (unstable), `nixpkgs-stable` (for version rollback), `home-manager`, `lanzaboote` (secure boot), `basalt` (the pinned C++/CUDA engine source, a tag of jesdga95/basalt), and `punktfunk` (the upstream streaming-host flake, pinned to release tag `v0.49.0`).
- **Identity variables**: `userName`, `userDescription`, and `hostName` are defined here in one place and passed to all modules via `specialArgs`/`extraSpecialArgs` so they never need to be hardcoded elsewhere.
- **Outputs**: The formatter (alejandra), the custom packages (`basalt`, `floorp`, `helium`, `pkhex`, `linuxArctisManager`, `omnircm`) plus `punktfunk-host` (upstream's cached build, re-exposed for standalone `nix build`), and the NixOS system configuration for `TERRA-NIXOS`. Home Manager is consumed as a NixOS module — there is no standalone `homeConfigurations` output.

### `flake.lock`
Auto-generated lock file that pins the exact versions of all flake inputs. This ensures builds are reproducible. Updated by `nix flake update`.

### `basalt-defaults.nix`
Shared Basalt model metadata and the default model (`mistral5`). The Home Manager router/CLI and the compiled-engine list in `pkgs/basalt.nix` both derive from this table.

### `home-manager/basalt_router.py`
Runtime helper that renders the Basalt v2 router from downloaded packs and probes router/model readiness. It is invoked by the service and CLI; the generated JSON is runtime state, not a Home Manager-managed file.

### `nixos/configuration.nix`
The main NixOS module.  Responsible for:
- Importing `hardware-configuration.nix`, `core/`, `sysapps/`, and the Home Manager NixOS module.
- Applying the overlay stack (`overlays/default.nix`'s `all` list) and enabling unfree packages.
- Configuring Home Manager integration (`useGlobalPkgs`, `useUserPackages`) with the identity variables from `flake.nix`.
- Declaring the remaining system-wide packages (OpenRazer, mlocate, Python/uv, and gaming/emulation tools including mgba, melonds, azahar, Faugus Launcher, Wine/winetricks, and libfaketime) and services (LACT, locate, udev rules, polkit).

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
| `nix.nix` | Nix daemon settings, the punktfunk binary-cache substituter, flake registry, and weekly garbage collection |
| `rdp.nix` | Enables GNOME Remote Desktop (RDP), wires it into the graphical target (ordered against `display-manager.service`, since NixOS masks `gdm.service`), and carries the polkit rule for RDP remote login (workaround below). |
| `user.nix` | The main user account, including `linger` so user units run without an interactive login |

### `sysapps/`
System-level application configurations that enable NixOS modules (as opposed to user-level apps in Home Manager).  Currently contains:
- `steam.nix` — Steam with remote play firewall, protontricks, and extest.
- `docker.nix` — Docker + NVIDIA Container Toolkit so Magnitude runs in a container with GPU.
- `discord.nix` — Discord (overlaid to fix its updater) and Vesktop (from `pkgs.stable`), plus the discord `.desktop` entry.
- `punktfunk.nix` — the Punktfunk streaming host: upstream's `nixosModules.default` with the host enabled, bound to the desktop session (see "Punktfunk" above).

### `home-manager/`
User-level configuration managed by Home Manager (running as a NixOS module).  Uses `useGlobalPkgs` so it shares the system's nixpkgs instance and overlays.  Split into focused modules:
- `home.nix` — imports the modules below; sets the programs: VS Code, Calibre, Fastfetch, Git, SSH client (with `ssh-agent` service), and `systemd.user.startServices`.
- `packages.nix` — **user packages**, grouped into development tools, browsers, network/messaging, productivity, media creation, system utilities, gaming emulation, and custom apps. This includes Floorp/Helium, Proton Pass/VPN, FileZilla, Obsidian/LocalSend, qBittorrent/VLC/Kdenlive/LM Studio, sbctl/Polychromatic/RazerGenie/QDirStat/GParted, Eden/Dolphin, PokeFinder/Linux Arctis Manager/PKHeX/OmniRCM, and the OBS Studio wrapper + desktop entry.
- `services.nix` — **user services**: the Linux Arctis Manager daemon (`arctis-manager`).
- `basalt.nix` — the on-demand **Basalt v2 router** (`basalt`): shared model metadata, env-driven download/render/launcher scripts, the `basalt` CLI wrapper, and the systemd user service. Router JSON is generated at runtime from downloaded packs.

### `overlays/default.nix`
Defines three overlays plus an `all` list (the full stack, in application order). `flake.nix` (for the `packages` output) and `nixos/configuration.nix` apply `all`, so both nixpkgs scopes always get the same overlays:
- `additions` — Exposes custom packages from the `pkgs/` directory.
- `modifications` — Overrides existing nixpkgs packages. Currently overrides `discord` to fix its updater (`disable-breaking-updates.py`), stage-modules handling, and terminal detection (`[ -t 1 ]`), and patches `build_info.json`.
- `stable-packages` — Makes `nixpkgs-stable` available as `pkgs.stable` for version rollback.

### `pkgs/default.nix`
Registry of the custom packages this flake builds. Consumed through the `additions` overlay, so they appear as `pkgs.<name>` in both the NixOS and Home Manager scopes — and in the flake's `packages` output for standalone builds:
- `linuxArctisManager` — Open-source replacement for SteelSeries GG to manage Arctis headsets on Linux.
- `pkhex` — PKHeX wrapper; the vendored `PKHeX.exe` must be git-tracked or it won't exist in the flake's store copy (see `.gitignore`).
- `helium` — Helium, a privacy-focused Chromium-based browser (packaged from the upstream binary release).
- `floorp` — Floorp, a privacy-focused Firefox-based browser (packaged from the upstream binary release).
- `omnircm` — OmniRCM, the Nintendo Switch payload injector (packaged from the upstream binary release).
- `basalt` — [basalt.nix](./pkgs/basalt.nix): the C++/CUDA engine and its Python server for the `.basalt` packs, built from source against nixpkgs' CUDA 13 toolkit from the pinned `inputs.basalt` source. It installs a release archive's tree (`bin/`, `serve/`, `data/`, `tools/`, `docs/`, `uv.lock`, `.venv/bin/python`) under one root. Its compiled models come from [basalt-defaults.nix](./basalt-defaults.nix), and its version is read from the source's `CMakeLists.txt`.

`browser-runtime-libs.nix` is a helper (not a package): the shared runtime library list for the bundled-browser packages, consumed via `callPackage` from `floorp.nix` and `helium.nix`.

## Acknowledgement
The current configuration borrows from [the nix-starter-configs](https://github.com/Misterio77/nix-starter-configs/tree/main) repo by [Misterio77](https://github.com/Misterio77).  Their repository made it much easier to start configuring my setup.

The local inference API is [Basalt](https://github.com/jesdga95/basalt) by [jesdga95](https://github.com/jesdga95) and its contributors — a C++/CUDA engine for serving `.basalt` model packs on an NVIDIA Blackwell GPU, with an OpenAI- and Anthropic-compatible server.
