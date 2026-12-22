# /home-manager/basalt.nix
#
# Basalt: the local OpenAI-/Anthropic-compatible API on the RTX 5090 (sm_120).
# This module owns everything Basalt at the user level — the model table, the
# env-sourcing logic, the pack downloader, the server launcher, the `basalt` CLI
# and the systemd user service — so the settings live in exactly one place. The
# CLI, the prestart and the launcher all read the same ~/.config/basalt/env (and
# the environment), so the effective settings agree everywhere.
#
# On-demand only: the service has no WantedBy, so it does NOT start at boot.
# Start and stop it like an app with `basalt start` / `basalt stop`. The first
# start of a model downloads its pack (19-260 GB, see `basalt models`) into
# $MODEL_DIR, then the server loads it. API at http://127.0.0.1:8003/v1.
#
# NOTE: bash ${...} parameter expansions inside ''-strings are written as
# ''${...}; Nix would otherwise treat ${...} as string interpolation.
{
  pkgs,
  lib,
  ...
}: let
  # The models the engine is built for (the `models` list in pkgs/basalt.nix)
  # and where each one's pack is published. `kv` and `context` are the
  # recommendations of the engine's own docs/models/models.json for this card.
  # Adding a model here means adding its architecture id to pkgs/basalt.nix too.
  models = {
    inkling2 = {
      repo = "jesdga/Inkling-2-Mini-Basalt";
      file = "Inkling-2-Mini-NVFP4-MX8.basalt";
      kv = "fp8";
      context = 1048576;
      size = "19.6 GB";
      about = "Inkling 2 Mini, images, no video";
    };
    qwen4 = {
      repo = "jesdga/Qwen4-35B-A3B-Basalt";
      file = "Qwen4-35B-A3B-NVFP4.basalt";
      kv = "int8";
      context = 1048576;
      size = "34.4 GB";
      about = "Qwen4-35B-A3B, images and video";
    };
    museglimmer = {
      repo = "jesdga/Muse-Glimmer-1.5-Basalt";
      file = "Muse-Glimmer-1.5-30B-NVFP4.basalt";
      kv = "int8";
      context = 1048576;
      size = "19.3 GB";
      about = "Muse Glimmer 1.5, dense, images and video";
    };
    flashnext = {
      repo = "jesdga/Qwen3.8-Flash-Next-Basalt";
      file = "Qwen3.8-FN-NVFP4-DQ6_K.basalt";
      kv = "int8";
      context = 262144;
      size = "131.7 GB";
      about = "Qwen3.8-Flash-Next, images and video";
    };
    deepseek = {
      repo = "jesdga/DeepSeek-V4.1-Flash-1017-Basalt";
      file = "DeepSeek-V4.1-Flash-1017-UD-IQ1_M.basalt";
      kv = "fp8";
      context = 1048576;
      size = "260 GB";
      about = "DeepSeek-V4.1-Flash, images, no video";
    };
    mistral5 = {
      repo = "jesdga/Mistral-5-Nano-Basalt";
      file = "Mistral-5-Nano-Preview-MXFP4.basalt";
      kv = "fp8";
      context = 1048576;
      size = "59.2 GB";
      about = "Mistral 5 Nano Preview, text and images, MTP drafter";
    };
  };

  # The model `basalt start` serves when the env file does not say otherwise.
  defaultModel = "mistral5";

  # Router config file for Basalt v2. Placed in ~/.local/state/basalt/basalt_config.json
  # so model paths are relative to the config file: models/<file>.
  routerConfig = pkgs.writeText "basalt-router.json" ''
{
  "version": 2,
  "engine": {
    "vram-reserve-mib": 500,
    "idle-sleep": 300
  },
  "models": [
    {
      "alias": "inkling2",
      "model": "models/Inkling-2-Mini-NVFP4-MX8.basalt",
      "kv": "fp8",
      "max-context": 1048576,
      "vision": "dynamic"
    },
    {
      "alias": "qwen4",
      "model": "models/Qwen4-35B-A3B-NVFP4.basalt",
      "kv": "int8",
      "max-context": 1048576,
      "vision": "dynamic"
    },
    {
      "alias": "museglimmer",
      "model": "models/Muse-Glimmer-1.5-30B-NVFP4.basalt",
      "kv": "int8",
      "max-context": 1048576,
      "vision": "dynamic"
    },
    {
      "alias": "flashnext",
      "model": "models/Qwen3.8-FN-NVFP4-DQ6_K.basalt",
      "kv": "int8",
      "max-context": 262144,
      "vision": "dynamic"
    },
    {
      "alias": "deepseek",
      "model": "models/DeepSeek-V4.1-Flash-1017-UD-IQ1_M.basalt",
      "kv": "fp8",
      "max-context": 1048576,
      "vision": "dynamic"
    },
    {
      "alias": "mistral5",
      "model": "models/Mistral-5-Nano-Preview-MXFP4.basalt",
      "kv": "fp8",
      "max-context": 1048576,
      "vision": "dynamic"
    }
  ],
  "server": {
    "host": "127.0.0.1",
    "port": 8003,
    "max-loaded-models": 1,
    "lazy": true
  }
}
'';

  # Python env for the pack downloader (`hf download` from huggingface-hub).
  hfCli = pkgs.python3.withPackages (ps: [ps.huggingface-hub]);

  # The settings every Basalt command reads: the env file first, then the
  # environment, then the defaults below.
  basaltEnv = ''
    envFile="$HOME/.config/basalt/env"
    if [[ -f "$envFile" ]]; then
      # shellcheck disable=SC1090
      source "$envFile"
    fi

    # Where the packs live: ~/.local/state/basalt/models by default, which is
    # also the service's $STATE_DIRECTORY/models.
    MODEL_DIR="''${BASALT_MODEL_DIR:-$HOME/.local/state/basalt/models}"
    MODEL="''${BASALT_MODEL:-${defaultModel}}"
    HOST="''${HOST:-127.0.0.1}"
    PORT="''${PORT:-8003}"
    BASALT_CONFIG="''${BASALT_CONFIG:-$HOME/.local/state/basalt/basalt_config.json}"
  '';

  # The per-model settings — repo, file, kv, context, size and about — as a bash
  # `case` over the aliases, generated from the table above so that table is the
  # only place a model is written down. The prestart, the launcher and the CLI
  # each open it with `case "$MODEL" in`.
  resolveModel = lib.concatMapStringsSep "\n" (
    alias: let
      m = models.${alias};
    in ''
      ${alias})
        repo="${m.repo}"
        file="${m.file}"
        kv="''${BASALT_KV:-${m.kv}}"
        context="''${BASALT_MAX_CONTEXT:-${toString m.context}}"
        size="${m.size}"
        about="${m.about}"
        ;;''
  ) (lib.attrNames models);

  # ExecStartPre: download the pack of the model being served. `hf download`
  # keeps what is already there and resumes an interrupted one, so a first start
  # pulls the pack and a later start only checks it.
  basaltPrestart = pkgs.writeShellScript "basalt-prestart" ''
    set -euo pipefail

    ${basaltEnv}

    if [[ -n "''${BASALT_CONFIG:-}" ]]; then
      # Serving a config file of our own: nothing to download here.
      exit 0
    fi

    MODEL="$MODEL"
    case "$MODEL" in
    ${resolveModel}
      *)
        echo "unknown model '$MODEL': basalt models lists the ones this build serves" >&2
        exit 1
        ;;
    esac

    mkdir -p "$MODEL_DIR"
    echo "Basalt: $MODEL_DIR/$file ($size), if it is not there yet"
    exec ${hfCli}/bin/hf download "$repo" "$file" --local-dir "$MODEL_DIR"
  '';

  # ExecStart: the server command line, built from the same settings. With
  # BASALT_CONFIG set, that file stands in for the flags (it is the config file
  # `basalt serve --config` reads, and --model and --config do not go together).
  basaltLauncher = pkgs.writeShellScript "basalt-launch" ''
    set -euo pipefail

    ${basaltEnv}

    args=()
    if [[ -n "''${BASALT_CONFIG:-}" ]]; then
      args=(serve --config "$BASALT_CONFIG")
    else
      case "$MODEL" in
      ${resolveModel}
        *)
          echo "unknown model '$MODEL': basalt models lists the ones this build serves" >&2
          exit 1
          ;;
      esac
      pack="$MODEL_DIR/$file"
      if [[ ! -f "$pack" ]]; then
        echo "Basalt: $pack is not downloaded yet — run 'basalt pull ${defaultModel}' (or basalt start)" >&2
        exit 1
      fi
      args=(
        serve "$pack"
        --alias "$MODEL"
        --kv "$kv"
        --max-context "$context"
        --host "$HOST"
        --port "$PORT"
        # Images, on the card: the encoder borrows room from the experts for the
        # length of a request and gives it back after it.
        --vision dynamic
        # Keep the request and token counts across restarts.
        --totals-file "$MODEL_DIR/basalt.totals.$MODEL.json"
      )
    fi

    if [[ -n "''${BASALT_EXTRA_ARGS:-}" ]]; then
      # Intentional word splitting: a space-separated list of extra flags.
      read -ra extra <<< "$BASALT_EXTRA_ARGS"
      args+=("''${extra[@]}")
    fi

    exec ${pkgs.basalt}/bin/basalt "''${args[@]}"
  '';

  # The `basalt` command. It drives the user unit, downloads packs, and hands
  # anything else to the engine itself (`basalt --version`, `basalt doctor`,
  # `basalt serve ...`, `basalt --help`), so one name covers the lot. It reads
  # the same ~/.config/basalt/env as the service, so what it reports is what the
  # server serves.
  basaltCmd = pkgs.writeShellScriptBin "basalt" ''
    set -euo pipefail

    ${basaltEnv}

    TIMEOUT="''${BASALT_START_TIMEOUT:-1800}"
    base="http://''${HOST}:''${PORT}"

    usage() {
      cat >&2 <<EOF
    Usage: basalt {start|stop|status|logs [args...]|pull [model]|models|doctor}
           basalt <engine arguments...>   anything else goes to the engine

      start   start the service, wait for the model, print the API URL
      stop    stop it and free the GPU
      status  unit state + /health + the model served (exit 0 when ready)
      logs    journalctl --user -u basalt
      pull    download a model's pack without serving it
      models  the models this build serves, and which are downloaded
      doctor  Basalt's own checks of the machine, the Python and the settings

    Settings live in ~/.config/basalt/env: BASALT_MODEL (default ${defaultModel}),
    BASALT_KV, BASALT_MAX_CONTEXT, HOST, PORT, BASALT_MODEL_DIR, BASALT_CONFIG,
    BASALT_EXTRA_ARGS, BASALT_START_TIMEOUT. Packs live in $MODEL_DIR.
    EOF
    }

    # The model's settings, from the table in this module.
    resolve() {
      case "$MODEL" in
      ${resolveModel}
        *)
          echo "unknown model '$MODEL': basalt models lists the ones this build serves" >&2
          exit 1
          ;;
      esac
    }

    # /health answers 200 while the model loads (health-loading), so "ready" is
    # the body saying loaded, not the request succeeding.
    health() { ${pkgs.curl}/bin/curl -sf "''${base}/health" 2>/dev/null || true; }
    ready() { health | grep -Eq '"loaded":[[:space:]]*true'; }

    wait_ready() {
      local i
      for ((i = 0; i < TIMEOUT; i++)); do
        if ready; then return 0; fi
        # Fail fast if the service died (a bad flag in the env file, say).
        if ! systemctl --user is-active --quiet basalt; then return 1; fi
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
          echo "API: ''${base}/v1 (model $MODEL)"
          exit 0
        fi
        echo "basalt did not become ready within ''${TIMEOUT}s — it may still be loading; check: basalt status" >&2
        exit 1
        ;;
      stop)
        systemctl --user stop basalt
        ;;
      status)
        systemctl --user status basalt --no-pager || true
        echo
        if ready; then
          echo "Ready: ''${base}/v1 (model $MODEL)"
          exit 0
        elif systemctl --user is-active --quiet basalt; then
          echo "Starting — the model is not loaded yet"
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
        mkdir -p "$MODEL_DIR"
        echo "Downloading $repo ($size) into $MODEL_DIR"
        ${hfCli}/bin/hf download "$repo" "$file" --local-dir "$MODEL_DIR"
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
        MODEL="''${1:-$MODEL}"
        resolve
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

  # Install the router config for Basalt v2. It lives in ~/.local/state/basalt/
  # so model paths are relative: models/<file>.
  home.file."state/basalt/basalt_config.json".source = routerConfig;

  # Basalt: the local OpenAI-/Anthropic-compatible API on the RTX 5090 (sm_120).
  # On-demand only: no WantedBy, so there is no auto-start symlink and it does
  # not start at boot. Start it with `basalt start`, which downloads the model's
  # pack on first use and waits for the server to say it has loaded.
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

      # Carve a writable state dir out of ProtectSystem=strict. The packs live
      # in ~/.local/state/basalt/models (or $BASALT_MODEL_DIR), the same place
      # the `basalt` CLI downloads them to.
      StateDirectory = "basalt";

      ExecStartPre = "${basaltPrestart}";
      ExecStart = "${basaltLauncher}";

      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = false; # the packs and ~/.cache/basalt live under $HOME
      PrivateTmp = true;
    };
  };
}
