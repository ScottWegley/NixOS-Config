# /home-manager/ingine.nix
#
# Ingine: local OpenAI-compatible API for abliterated Inkling-2-Mini on the
# RTX 5090 (sm_120a). This module owns everything ingine — the env-sourcing
# logic, the model-downloader prestart, the server launcher, the `ingine` CLI
# wrapper, and the systemd user service — so the settings logic lives in
# exactly one place. The CLI, the prestart and the launcher all read the same
# ~/.config/ingine/env (and the environment), so the effective settings are
# consistent everywhere.
#
# On-demand only: the service has no WantedBy, so it does NOT start at boot.
# Start/stop it like an app with `ingine start` / `ingine stop`. First start
# downloads ~20 GB of the pinned model into %S/model (hash-verified), then
# loads it (~1-3 min, 35-55 GB RAM). API at http://127.0.0.1:8003/v1.
#
# NOTE: bash ${...} parameter expansions inside ''-strings are written as
# ''${...}; Nix would otherwise treat ${...} as string interpolation.
{pkgs, ...}: let
  # Python env for the hash-verified model downloader (download_model.py).
  inginePython = pkgs.python3.withPackages (ps: [ps.huggingface-hub]);

  # Source the same ~/.config/ingine/env (and the environment) as every ingine
  # command: the service, the CLI and the prestart all read it, so the effective
  # settings are consistent.
  ingineEnv = ''
    envFile="$HOME/.config/ingine/env"
    if [[ -f "$envFile" ]]; then
      # shellcheck disable=SC1090
      source "$envFile"
    fi
  '';

  # ExecStartPre: download + hash-verify the pinned model into the effective
  # model dir. Idempotent and resumable — first start pulls ~20 GB, later starts
  # just verify.
  inginePrestart = pkgs.writeShellScript "ingine-prestart" ''
    set -euo pipefail

    ${ingineEnv}

    MODEL_DIR="''${INGINE_MODEL_DIR:-$STATE_DIRECTORY/model}"
    export PATH="${inginePython}/bin:$PATH"
    exec python3 "${pkgs.ingine}/scripts/download_model.py" --model-dir "$MODEL_DIR"
  '';

  # ExecStart: build the server command line from the same settings. The model
  # id is derived from the ablation setting (abliterated unless an explicitly
  # empty INGINE_ABLATION is given, which serves the original model).
  ingineLauncher = pkgs.writeShellScript "ingine-launch" ''
    set -euo pipefail

    ${ingineEnv}

    MODEL_DIR="''${INGINE_MODEL_DIR:-$STATE_DIRECTORY/model}"
    HOST="''${HOST:-127.0.0.1}"
    PORT="''${PORT:-8003}"
    CTX="''${INGINE_CTX:-262144}"

    # Ablation: default to the pinned abliterated checkpoint. An explicitly
    # empty INGINE_ABLATION serves the original model.
    if [[ -z "''${INGINE_ABLATION+x}" ]]; then
      ABLATION="$MODEL_DIR/inkling-2-mini-abliterated.safetensors"
    else
      ABLATION="$INGINE_ABLATION"
    fi
    if [[ -n "$ABLATION" ]]; then
      MODEL_ID="inkling-2-mini-abliterated"
    else
      MODEL_ID="inkling-2-mini"
    fi

    args=(
      --engine
      --model-dir "$MODEL_DIR"
      --host "$HOST"
      --port "$PORT"
      --max-ctx "$CTX"
      --dense-fp8
      --kv-fp8
      --spec
      --spec-threshold 0.8
      --model-id "$MODEL_ID"
    )
    if [[ -n "$ABLATION" ]]; then
      args+=(--ablation "$ABLATION")
    fi
    if [[ -n "''${INGINE_EXTRA_ARGS:-}" ]]; then
      # Intentional word splitting: a space-separated list of extra flags.
      read -ra extra <<< "$INGINE_EXTRA_ARGS"
      args+=("''${extra[@]}")
    fi

    exec "${pkgs.ingine}/bin/ingine-serve" "''${args[@]}"
  '';

  # CLI wrapper around the systemd user unit `ingine`. Reads the same
  # ~/.config/ingine/env (and the environment) as the service, so the model id
  # reported here matches what the server actually serves.
  ingineCmd = pkgs.writeShellScriptBin "ingine" ''
    set -euo pipefail

    ${ingineEnv}

    HOST="''${HOST:-127.0.0.1}"
    PORT="''${PORT:-8003}"
    BASE="http://''${HOST}:''${PORT}"
    TIMEOUT="''${INGINE_START_TIMEOUT:-300}"

    # Mirror the launcher: serving with an ablation file reports the
    # abliterated model id; an explicitly empty INGINE_ABLATION serves the
    # original model (inkling-2-mini).
    if [[ -z "''${INGINE_ABLATION+x}" ]] || [[ -n "''${INGINE_ABLATION:-}" ]]; then
      MODEL_ID="inkling-2-mini-abliterated"
    else
      MODEL_ID="inkling-2-mini"
    fi

    health() { ${pkgs.curl}/bin/curl -sf "''${BASE}/health" 2>/dev/null; }

    wait_ready() {
      local i
      for ((i = 0; i < TIMEOUT; i++)); do
        if health >/dev/null; then
          return 0
        fi
        # Fail fast if the service died (e.g. a bad flag in the env file).
        if ! systemctl --user is-active --quiet ingine; then
          return 1
        fi
        sleep 1
      done
      return 1
    }

    cmd="''${1:-}"
    case "$cmd" in
      start)
        systemctl --user start ingine
        if wait_ready; then
          echo "API: ''${BASE}/v1 (model ''${MODEL_ID})"
          exit 0
        fi
        echo "ingine did not become ready within ''${TIMEOUT}s — it may still be loading; check: ingine status" >&2
        exit 1
        ;;
      stop)
        systemctl --user stop ingine
        ;;
      status)
        systemctl --user status ingine || true
        echo
        if health >/dev/null; then
          echo "Ready: ''${BASE}/v1 (model ''${MODEL_ID})"
          exit 0
        fi
        if systemctl --user is-active --quiet ingine; then
          echo "Starting — server not ready yet"
          exit 1
        fi
        echo "Stopped"
        exit 3
        ;;
      logs)
        shift
        exec journalctl --user -u ingine "$@"
        ;;
      *)
        echo "Usage: ingine {start|stop|status|logs [args...]} " >&2
        exit 1
        ;;
    esac
  '';
in {
  home.packages = [ingineCmd];

  # Ingine: local OpenAI-compatible API for abliterated Inkling-2-Mini on the
  # RTX 5090 (sm_120a). On-demand only: no WantedBy, so it does NOT start at
  # boot. First start downloads ~20 GB of the pinned model into %S/model
  # (hash-verified), then loads it (~1-3 min, 35-55 GB RAM). API at
  # http://127.0.0.1:8003/v1.
  systemd.user.services.ingine = {
    Unit = {
      Description = "Ingine: abliterated Inkling-2-Mini local inference API (RTX 5090)";
      Documentation = ["https://github.com/satellitedown/inkling-2-mini-abliterated-ingine"];

      # On-demand only: no WantedBy, so there is no auto-start symlink.
      After = ["network-online.target"];
      Wants = ["network-online.target"];
    };

    Service = {
      Type = "simple";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 10;

      # Model lives in $STATE_DIRECTORY/model (created by the prestart). With
      # StateDirectory=ingine, %S expands to /home/scott/.local/state/ingine and
      # is writable even under ProtectSystem=strict. First start downloads ~20 GB
      # and loads the model; no timeout so it converges in one pass.
      TimeoutStartSec = "0";

      # Carve a writable state dir out of ProtectSystem=strict. %S expands to
      # /home/scott/.local/state/ingine, so the model lives in %S/model (or
      # $INGINE_MODEL_DIR if set).
      StateDirectory = "ingine";

      ExecStartPre = "${inginePrestart}";
      ExecStart = "${ingineLauncher}";

      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = false; # StateDirectory lives under %h/state/ingine
      PrivateTmp = true;
    };
  };
}
