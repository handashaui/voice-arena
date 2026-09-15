#!/usr/bin/env bash
# Windowed 3D fox-kit skill yard. Godot only. No mic, no agent, no valley picker.
# Skips poster / C-ring, opens the small dirt grid, WASD walk, keys 1-6 cast.
# Usage:
#   tools/run_skills.sh
#   tools/run_skills.sh --skills-demo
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
exec "${GODOT_BIN}" --path "${ROOT}/game" res://skills3d.tscn -- --skip-boot "$@"
