#!/usr/bin/env python3
"""Render a downloaded-model Basalt v2 router config and probe readiness."""

import argparse
import json
import os
from pathlib import Path
import sys
import tempfile
import urllib.request


def positive_int(value):
    try:
        number = int(value)
    except (TypeError, ValueError) as error:
        raise ValueError(f"expected an integer, got {value!r}") from error
    if number <= 0:
        raise ValueError(f"expected a positive integer, got {value!r}")
    return number


def boolean(value):
    normalized = value.lower()
    if normalized in {"1", "true", "yes", "on"}:
        return True
    if normalized in {"0", "false", "no", "off"}:
        return False
    raise ValueError(f"expected a boolean, got {value!r}")


def render(args):
    with open(args.metadata, encoding="utf-8") as handle:
        metadata = json.load(handle)
    if not isinstance(metadata, list):
        raise ValueError("model metadata must be a JSON list")

    model_dir = Path(args.model_dir).expanduser().resolve()
    output = Path(args.output).expanduser().resolve()
    models = {model["alias"]: model for model in metadata}
    if args.selected not in models:
        raise ValueError(f"unknown model alias {args.selected!r}")
    override = args.override or args.selected
    if override not in models:
        raise ValueError(f"unknown override model alias {override!r}")

    selected_pack = model_dir / models[args.selected]["file"]
    if not selected_pack.is_file():
        raise FileNotFoundError(
            f"selected model {args.selected!r} is not downloaded at {selected_pack}"
        )

    entries = []
    for model in metadata:
        pack = model_dir / model["file"]
        if not pack.is_file():
            continue
        entry = {
            "alias": model["alias"],
            "model": str(pack),
            "kv": model["kv"],
            "max-context": positive_int(model["context"]),
            "vision": "dynamic",
        }
        if model["alias"] == override:
            if args.kv:
                entry["kv"] = args.kv
            if args.context:
                entry["max-context"] = positive_int(args.context)
        entries.append(entry)

    config = {
        "version": 2,
        "engine": {"vram-reserve-mib": 500, "idle-sleep": 300},
        "models": entries,
        "server": {
            "host": args.host,
            "port": positive_int(args.port),
            "max-loaded-models": 1,
            "lazy": True,
            "totals-file": str(model_dir / "basalt.totals.json"),
        },
    }

    output.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(
        prefix=output.name + ".", dir=str(output.parent)
    )
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump(config, handle, indent=2)
            handle.write("\n")
        os.replace(temporary, output)
    except Exception:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass
        raise
    print(f"Rendered {output} with {len(entries)} downloaded model(s).")


def fetch_json(url):
    with urllib.request.urlopen(url, timeout=2) as response:
        return json.load(response)


def endpoint(args):
    with open(args.config, encoding="utf-8") as handle:
        config = json.load(handle)
    server = config.get("server", {})
    if not isinstance(server, dict):
        raise ValueError("config server block must be an object")
    host = server.get("host", "127.0.0.1")
    port = positive_int(server.get("port", 8003))
    print(f"{host} {port}")


def ready(args):
    try:
        health = fetch_json(args.url.rstrip("/") + "/health")
        if health.get("status") != "ok":
            return False
        if not args.require_model:
            return True
        payload = fetch_json(args.url.rstrip("/") + "/v1/models")
        rows = payload.get("data", []) if isinstance(payload, dict) else payload
        if not isinstance(rows, list):
            return False
        for row in rows:
            if row.get("id") == args.model:
                status = row.get("status", {}).get("value")
                # Router models may be checked but intentionally unloaded.
                return status in {"unloaded", "loaded", "loading"}
    except (OSError, ValueError, TypeError, KeyError, AttributeError):
        return False
    return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)

    render_parser = commands.add_parser("render")
    render_parser.add_argument("--metadata", required=True)
    render_parser.add_argument("--model-dir", required=True)
    render_parser.add_argument("--output", required=True)
    render_parser.add_argument("--selected", required=True)
    render_parser.add_argument("--override")
    render_parser.add_argument("--host", required=True)
    render_parser.add_argument("--port", required=True, type=positive_int)
    render_parser.add_argument("--kv", default="")
    render_parser.add_argument("--context", default="")

    ready_parser = commands.add_parser("ready")
    ready_parser.add_argument("--url", required=True)
    ready_parser.add_argument("--model", default="")
    ready_parser.add_argument("--require-model", type=boolean, default=False)

    endpoint_parser = commands.add_parser("endpoint")
    endpoint_parser.add_argument("--config", required=True)

    args = parser.parse_args()
    try:
        if args.command == "render":
            render(args)
            return 0
        if args.command == "endpoint":
            endpoint(args)
            return 0
        return 0 if ready(args) else 1
    except (OSError, ValueError, TypeError, KeyError) as error:
        print(f"basalt router helper: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
