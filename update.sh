#!/usr/bin/env bash
#
# update.sh — Update flake inputs, inspect the changes, and (optionally) switch.
#
# Workflow:
#   1. Capture store paths of the current system closure (/run/current-system)
#   2. nix flake update          (moves flake.lock to latest input revisions)
#   3. Show what changed in flake.lock (inspect before committing)
#   4. [confirm] nixos-rebuild switch   (answers yes by default; type 'n' to abort)
#   5. Capture new closure and diff before/after
#
# Usage:
#   sudo ./update.sh                 # update + inspect; switches unless you answer n
#   sudo ./update.sh --switch        # update + inspect + switch in one go (no prompt)
#
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "This script needs root for 'nixos-rebuild switch'." >&2
  echo "Run it as: sudo $0" >&2
  exit 1
fi

# --switch / -s : skip the confirmation prompt and switch immediately.
do_switch=false
for arg in "$@"; do
  case "$arg" in
    --switch|-s) do_switch=true ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

FLAKE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SYSTEM_PROFILE="/run/current-system"
STAMP="$(date +%Y%m%d-%H%M%S)"
WORKDIR="$(mktemp -d /tmp/nix-update.XXXXXX)"
trap 'rm -rf "$WORKDIR"' EXIT

BEFORE="$WORKDIR/before.txt"
AFTER="$WORKDIR/after.txt"
DIFF_OUT="/tmp/nix-update-diff-$STAMP.txt"
MAX_LIST=50   # max entries printed per section; the rest stay in $DIFF_OUT

# /nix/store/<hash>-name-version -> name-version (readable)
strip_hash() { sed 's|/nix/store/[a-z0-9]\{32\}-||'; }

echo "==> [1/5] Capturing current system closure..."
nix path-info -r "$SYSTEM_PROFILE" | sort > "$BEFORE"
echo "      $(wc -l < "$BEFORE") store paths in current system"

echo "==> [2/5] Updating flake inputs (nix flake update)..."
nix flake update --flake "$FLAKE_DIR"

echo "==> [3/5] Inspecting lockfile changes vs HEAD..."
if [[ -d "$FLAKE_DIR/.git" ]]; then
  if git -C "$FLAKE_DIR" diff --stat flake.lock | grep -q .; then
    git -C "$FLAKE_DIR" diff flake.lock | sed 's/^/        /' | head -n "$MAX_LIST"
    echo "      (full lockfile diff: $(git -C "$FLAKE_DIR" diff flake.lock | wc -l) lines)"
  else
    echo "      No changes to flake.lock."
  fi
else
  echo "      Not a git repo; skipping lockfile diff."
fi

echo
if [[ $do_switch == true ]]; then
  echo "==> [4/5] Switching (auto, --switch)..."
else
  # The confirmation defaults to yes: pressing Enter — or stdin reaching EOF
  # when the script is run non-interactively — proceeds with the switch.
  # Answer 'n' to abort. `|| ans=y` keeps set -e happy when read hits EOF.
  ans=y
  read -r -p "Switch to the new system now? [Y/n] " ans || ans=y
  case "${ans,,}" in
    n|no)
      echo "Aborting — no switch performed. Review the diff above, then re-run with --switch."
      exit 0
      ;;
  esac
fi

echo "==> [5/5] Rebuilding system (nixos-rebuild switch)..."
nixos-rebuild switch --flake "$FLAKE_DIR"

echo "==> Capturing new system closure..."
nix path-info -r "$SYSTEM_PROFILE" | sort > "$AFTER"
echo "      $(wc -l < "$AFTER") store paths in new system"

echo "==> Diffing closures..."
diff "$BEFORE" "$AFTER" > "$DIFF_OUT" || true   # diff exits 1 when files differ

# Count per unique package name (strip the store hash), so a single package
# that maps to multiple store paths (e.g. -dev/-static variants) is counted once.
added=$(comm -13 "$BEFORE" "$AFTER" | strip_hash | sort -u | wc -l)
removed=$(comm -23 "$BEFORE" "$AFTER" | strip_hash | sort -u | wc -l)

echo
if [[ $added -eq 0 && $removed -eq 0 ]]; then
  echo "No package changes — system closure is identical."
else
  echo "Summary: $added packages added, $removed packages removed (full diff: $DIFF_OUT)"

  list_changes() {
    local label="$1" file_a="$2" file_b="$3"
    local count
    comm -"$4" "$file_a" "$file_b" | strip_hash | sort -u > "$WORKDIR/list.txt"
    count=$(wc -l < "$WORKDIR/list.txt")
    echo
    echo "--- $label ($count) ---"
    head -n "$MAX_LIST" "$WORKDIR/list.txt"
    if (( count > MAX_LIST )); then
      echo "... and $(( count - MAX_LIST )) more (see $DIFF_OUT)"
    fi
  }

  list_changes "Removed from system" "$BEFORE" "$AFTER" 23
  list_changes "Added to system"     "$BEFORE" "$AFTER" 13
fi
