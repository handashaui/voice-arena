#!/usr/bin/env bash
# Launch the Godot 4.7.2 game layer.
# Usage:
#   tools/run_game.sh                  # windowed, websocket 127.0.0.1:9080
#   tools/run_game.sh --headless --bus=stdio
#   tools/run_game.sh --headless --bus=ws --port=9080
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
HEADLESS=()
BUS="ws"
PORT="9080"
PASSTHRU=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --headless)
      HEADLESS=(--headless --audio-driver Dummy)
      shift
      ;;
    --bus=*)
      BUS="${1#*=}"
      shift
      ;;
    --bus)
      BUS="$2"
      shift 2
      ;;
    --port=*)
      PORT="${1#*=}"
      shift
      ;;
    --port)
      PORT="$2"
      shift 2
      ;;
    --)
      shift
      PASSTHRU+=("$@")
      break
      ;;
    *)
      PASSTHRU+=("$1")
      shift
      ;;
  esac
done

cmd=("${GODOT_BIN}")
if [[ ${#HEADLESS[@]} -gt 0 ]]; then
  cmd+=("${HEADLESS[@]}")
fi
if [[ "$BUS" == "stdio" ]]; then
  # Keep stdout as NDJSON. Engine banners on stdout look like protocol errors.
  cmd+=(--no-header)
fi
cmd+=(--path "${ROOT}/game")
if [[ ${#PASSTHRU[@]} -gt 0 ]]; then
  cmd+=("${PASSTHRU[@]}")
fi
cmd+=(-- "--bus=${BUS}" "--port=${PORT}")
exec "${cmd[@]}"
