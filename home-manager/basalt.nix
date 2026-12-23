# /home-manager/basalt.nix
#
# Basalt v2 router on the RTX 5090 (sm_120). Model metadata and the default
# selection live in ../basalt-defaults.nix. The CLI, prestart, and launcher
# share the same environment, download, and router-rendering functions.
#
# The router config is rendered at runtime from downloaded packs. It is not a
# Home Manager-managed file: missing packs are omitted because Basalt refuses a
# router config containing a missing model file. In generated-router mode, the
# selected default pack is downloaded before the config is rendered.
#
# On-demand only: the service has no WantedBy, so it does NOT start at boot.
# Start and stop it with `basalt start` / `basalt stop`. API at
# http://127.0.0.1:8003/v1; router models load on first request.
#
# NOTE: bash ${...} parameter expansions inside ''-strings are written as
# ''${...}; Nix would otherwise treat ${...} as string interpolation.
{
  pkgs,
  lib,
  ...
}: let
  basaltDefaults = import ../basalt-defaults.nix;
  models = basaltDefaults.models;
  defaultModel = basaltDefaults.defaultModel;

  # Metadata consumed by basalt_router.py. The shared Nix table remains the
  # source for both this JSON and the compiled-engine list in pkgs/basalt.nix.
  modelData = builtins.toJSON (
    lib.mapAttrsToList (alias: model: {
      inherit alias;
      repo = model.repo;
      file = model.file;
      kv = model.kv;
      context = model.context;
      size = model.size;
      about = model.about;
    })
    models
  );
  modelDataFile = pkgs.writeText "basalt-models.json" modelData;
  routerHelper = ./basalt_router.py;
  routerConfigPath = "$HOME/.local/state/basalt/basalt_config.json";

  # Python env for the pack downloader (`hf download` from huggingface-hub).
  hfCli = pkgs.python3.withPackages (ps: [ps.huggingface-hub]);

  # The inherited environment is loaded first, then ~/.config/basalt/env
  # overrides it, and finally the defaults below are applied.
  basaltEnv = ''
    envFile="$HOME/.config/basalt/env"
    if [[ -f "$envFile" ]]; then
      # shellcheck disable=SC1090
      source "$envFile"
    fi

    # The default pack directory is also the service's $STATE_DIRECTORY/models.
    MODEL_DIR="''${BASALT_MODEL_DIR:-$HOME/.local/state/basalt/models}"
    # Keep the downloader's cache writable under the same sandbox as the packs.
    HF_HUB_CACHE="''${HF_HUB_CACHE:-$HOME/.local/state/basalt/hf-cache}"
    export HF_HUB_CACHE
    MODEL="''${BASALT_MODEL:-${defaultModel}}"
    OVERRIDE_MODEL="''${BASALT_MODEL:-${defaultModel}}"
    BASALT_CONFIG="''${BASALT_CONFIG:-}"
    if [[ -n "$BASALT_CONFIG" ]]; then
      endpoint="$(${hfCli}/bin/python3 "${routerHelper}" endpoint --config "$BASALT_CONFIG")"
      read -r configHost configPort <<< "$endpoint"
      HOST="''${HOST:-$configHost}"
      PORT="''${PORT:-$configPort}"
    fi
    HOST="''${HOST:-127.0.0.1}"
    PORT="''${PORT:-8003}"
    ROUTER_CONFIG="${routerConfigPath}"
  '';

  # Default per-model settings — repo, file, kv, context, size and about — as a
  # bash `case` generated from the shared table. The renderer applies KV/context
  # overrides only to the selected model; `basalt models` shows these defaults.
  resolveModel = lib.concatMapStringsSep "\n" (
    alias: let
      m = models.${alias};
    in ''
      ${alias})
        repo="${m.repo}"
        file="${m.file}"
        kv="${m.kv}"
        context="${toString m.context}"
        size="${m.size}"
        about="${m.about}"
        ;;''
  ) (lib.attrNames models);

  # Shared shell functions for the service and CLI. Call `resolve` before
  # `download_model`; `render_router` includes every pack already present.
  basaltHelpers = ''
    resolve() {
      case "$MODEL" in
      ${resolveModel}
        *)
          echo "unknown model '$MODEL': basalt models lists the ones this build serves" >&2
          exit 1
          ;;
      esac
    }

    download_model() {
      mkdir -p "$MODEL_DIR"
      echo "Basalt: $MODEL_DIR/$file ($size), if it is not there yet"
      ${hfCli}/bin/hf download "$repo" "$file" --local-dir "$MODEL_DIR"
    }

    render_router() {
      ${hfCli}/bin/python3 "${routerHelper}" render \
        --metadata "${modelDataFile}" \
        --model-dir "$MODEL_DIR" \
        --output "$ROUTER_CONFIG" \
        --selected "$MODEL" \
        --override "$OVERRIDE_MODEL" \
        --host "$HOST" \
        --port "$PORT" \
        --kv "''${BASALT_KV:-}" \
        --context "''${BASALT_MAX_CONTEXT:-}"
    }
  '';

  # ExecStartPre: download the selected pack, then render a router containing
  # every downloaded pack. A custom BASALT_CONFIG remains user-managed.
  basaltPrestart = pkgs.writeShellScript "basalt-prestart" ''
    set -euo pipefail

    ${basaltEnv}
    ${basaltHelpers}

    if [[ -n "''${BASALT_CONFIG:-}" ]]; then
      exit 0
    fi

    resolve
    download_model
    render_router
  '';

  # ExecStart: use a custom v2 config when requested, otherwise render and use
  # the generated router. `--model`/`--alias` are not valid with `--config`.
  basaltLauncher = pkgs.writeShellScript "basalt-launch" ''
    set -euo pipefail

    ${basaltEnv}
    ${basaltHelpers}

    args=()
    if [[ -n "''${BASALT_CONFIG:-}" ]]; then
      args=(serve --config "$BASALT_CONFIG")
    else
      resolve
      pack="$MODEL_DIR/$file"
      if [[ ! -f "$pack" ]]; then
        echo "Basalt: $pack is not downloaded yet — run 'basalt pull $MODEL' (or basalt start)" >&2
        exit 1
      fi
      render_router
      args=(serve --config "$ROUTER_CONFIG")
    fi

    if [[ -n "''${BASALT_EXTRA_ARGS:-}" ]]; then
      # Intentional word splitting: a space-separated list of extra flags.
      read -ra extra <<< "$BASALT_EXTRA_ARGS"
      args+=("''${extra[@]}")
    fi

    exec ${pkgs.basalt}/bin/basalt "''${args[@]}"
  '';

  # The `basalt` command drives the user unit, downloads packs, and passes other
  # arguments to the engine. It shares the service's environment and helpers.
  basaltCmd = pkgs.writeShellScriptBin "basalt" ''
    set -euo pipefail

    ${basaltEnv}
    ${basaltHelpers}

    TIMEOUT="''${BASALT_START_TIMEOUT:-1800}"
    base="http://''${HOST}:''${PORT}"

    usage() {
      cat >&2 <<EOF
    Usage: basalt {start|stop|status|logs [args...]|pull [model]|models|doctor}
           basalt <engine arguments...>   anything else goes to the engine

      start   start the service, wait for router/model checks, print the API URL
      stop    stop it and free the GPU
      status  unit state + API readiness (exit 0 when ready)
      logs    journalctl --user -u basalt
      pull    download a model's pack and refresh the generated router config
      models  the models this build serves, and which are downloaded
      doctor  Basalt's own checks of the machine, the Python and the settings

    Settings live in ~/.config/basalt/env: BASALT_MODEL (default ${defaultModel}),
    BASALT_KV and BASALT_MAX_CONTEXT override the selected model when rendered,
    HOST, PORT, BASALT_MODEL_DIR, HF_HUB_CACHE, BASALT_CONFIG (optional custom v2 config),
    BASALT_EXTRA_ARGS, BASALT_START_TIMEOUT. Packs live in $MODEL_DIR.
    The generated router is $ROUTER_CONFIG and includes downloaded packs only.
    EOF
    }

    # A lazy router can be ready while its selected model is unloaded.
    api_ready() {
      ${hfCli}/bin/python3 "${routerHelper}" ready \
        --url "$base" --model "$MODEL" --require-model false
    }

    ready() {
      local require_model=false
      if [[ -z "''${BASALT_CONFIG:-}" ]]; then
        require_model=true
      fi
      ${hfCli}/bin/python3 "${routerHelper}" ready \
        --url "$base" --model "$MODEL" --require-model "$require_model"
    }

    wait_ready() {
      local i state
      for ((i = 0; i < TIMEOUT; i++)); do
        if ready; then return 0; fi
        # Activating includes the potentially long pack download in ExecStartPre.
        state="$(systemctl --user show basalt --property=ActiveState --value 2>/dev/null || true)"
        if [[ "$state" != "active" && "$state" != "activating" ]]; then return 1; fi
        sleep 1
      done
      return 1
    }

    cmd="''${1:-}"
    if [[ $# -gt 0 ]]; then shift; fi

    case "$cmd" in
      start)
        systemctl --user start basalt
        if wait_ready; then
          if [[ -n "''${BASALT_CONFIG:-}" ]]; then
            echo "API: ''${base}/v1 (custom config)"
          else
            echo "API: ''${base}/v1 (router; $MODEL loads on demand)"
          fi
          exit 0
        fi
        echo "basalt did not become ready within ''${TIMEOUT}s; check: basalt status" >&2
        exit 1
        ;;
      stop)
        systemctl --user stop basalt
        ;;
      status)
        systemctl --user status basalt --no-pager || true
        echo
        if api_ready; then
          echo "Ready: ''${base}/v1 (router; models load on demand)"
          exit 0
        elif systemctl --user is-active --quiet basalt; then
          echo "Starting — router models are being checked"
          exit 1
        else
          echo "Stopped"
          exit 3
        fi
        ;;
      logs)
        exec ${pkgs.systemd}/bin/journalctl --user -u basalt "$@"
        ;;
      pull)
        MODEL="''${1:-$MODEL}"
        resolve
        download_model
        if [[ -z "''${BASALT_CONFIG:-}" ]]; then
          render_router
          if systemctl --user is-active --quiet basalt; then
            echo "Router config refreshed; restart basalt to add newly downloaded models."
          fi
        fi
        echo "Pack: $MODEL_DIR/$file"
        ;;
      models)
        printf '%-14s %-9s %-5s %-9s %-11s %s\n' MODEL SIZE KV CONTEXT STATE NOTE
        for alias in ${lib.concatStringsSep " " (lib.attrNames models)}; do
          MODEL="$alias"
          resolve
          if [[ -f "$MODEL_DIR/$file" ]]; then state="downloaded"; else state="-"; fi
          printf '%-14s %-9s %-5s %-9s %-11s %s\n' "$alias" "$size" "$kv" "$context" "$state" "$about"
        done
        ;;
      doctor)
        if [[ -n "''${BASALT_CONFIG:-}" ]]; then
          exec ${pkgs.basalt}/bin/basalt doctor --config "$BASALT_CONFIG" "$@"
        fi
        MODEL="''${1:-$MODEL}"
        resolve
        kv="''${BASALT_KV:-$kv}"
        context="''${BASALT_MAX_CONTEXT:-$context}"
        exec ${pkgs.basalt}/bin/basalt doctor "$MODEL_DIR/$file" --kv "$kv" --max-context "$context"
        ;;
      "")
        usage
        exit 1
        ;;
      *)
        exec ${pkgs.basalt}/bin/basalt "$cmd" "$@"
        ;;
    esac
  '';
in {
  home.packages = [
    basaltCmd
    # The engine's benchmark runner on its own, for sizing a model against this
    # machine. It reads its fixtures from the engine's own install root, so it
    # runs from anywhere.
    (pkgs.writeShellScriptBin "basalt-bench" ''exec ${lib.getExe' pkgs.basalt "basalt-bench"} "$@"'')
  ];

  # The router config is rendered at runtime in ~/.local/state/basalt; do not
  # manage it with home.file, since it changes as packs are downloaded.

  # Basalt v2 router on the RTX 5090 (sm_120). On-demand only: no WantedBy,
  # so there is no auto-start symlink and it does not start at boot. Start it
  # with `basalt start`, which downloads the selected pack and waits for the
  # router and selected model checks (the weights may remain unloaded).
  systemd.user.services.basalt = {
    Unit = {
      Description = "Basalt: local LLM inference API (RTX 5090)";
      Documentation = ["https://github.com/jesdga95/basalt"];

      After = ["network-online.target"];
      Wants = ["network-online.target"];
    };

    Service = {
      Type = "simple";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 10;

      # A pack is tens of GiB to fetch and the model takes minutes to load, so
      # there is no start timeout: it converges in one pass.
      TimeoutStartSec = "0";

      # The engine pins tens of GiB of host memory for the experts that do not
      # fit in VRAM, and writes its conversation cache and log under $HOME.
      LimitMEMLOCK = "infinity";

      # Carve a writable state dir out of ProtectSystem=strict. The default
      # packs, generated router, and totals live below this directory.
      StateDirectory = "basalt";
      # Allow the optional cache and the documented extra mount without making
      # all of $HOME or /mnt writable. Other custom model dirs need their own
      # ReadWritePaths entry; dropping StateDirectory alone is not sufficient.
      ReadWritePaths = [
        "-%h/.cache/basalt"
        "-/mnt/nix-extra"
      ];

      ExecStartPre = "${basaltPrestart}";
      ExecStart = "${basaltLauncher}";

      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = false; # Basalt reads its config and packs under $HOME
      PrivateTmp = true;
    };
  };
}
