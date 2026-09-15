#!/usr/bin/env bash
# Windowed valley-map watch. Godot only. No mic, no agent, no tutorial autoplay.
# Skips poster / C-ring, opens the whole valley, idles.
# Usage:
#   tools/run_map.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

find_godot() {
  if [[ -n "${GODOT:-}" && -x "${GODOT}" ]]; then
    printf '%s\n' "${GODOT}"
    return
  fi
  if command -v godot >/dev/null 2>&1; then
    command -v godot
    return
  fi
  local candidates=(
    "${HOME}/.local/opt/godot-4.7.2/Godot.app/Contents/MacOS/Godot"
    "${HOME}/.local/opt/godot-4.7.2/Godot"
    "/Applications/Godot.app/Contents/MacOS/Godot"
    "/opt/homebrew/bin/godot"
    "/usr/local/bin/godot"
  )
  local p
  for p in "${candidates[@]}"; do
    if [[ -x "$p" ]]; then
      printf '%s\n' "$p"
      return
    fi
  done
  echo "godot 4.7.2-stable not found. Set GODOT= to the binary, or install Godot_v4.7.2-stable (standard, not .NET)." >&2
  echo "https://godotengine.org/download/archive/4.7.2-stable/" >&2
  exit 1
}

GODOT_BIN="$(find_godot)"
cd "$ROOT"
exec "${GODOT_BIN}" --path "${ROOT}/game" -- --skip-boot --no-boss-ai --map-watch "$@"
