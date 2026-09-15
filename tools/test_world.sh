#!/usr/bin/env bash
# Headless 3D valley proof (Godot, no bus, no window, no mic).
# Includes the bottom-left HP / 蓝 overlay (no skill hotkeys in that corner).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source_find() {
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
  )
  local p
  for p in "${candidates[@]}"; do
    if [[ -x "$p" ]]; then
      printf '%s\n' "$p"
      return
    fi
  done
  echo "godot 4.7.2-stable not found. Set GODOT=." >&2
  exit 1
}
GODOT_BIN="$(source_find)"
out="$("${GODOT_BIN}" --headless --audio-driver Dummy --quit-after 8 --path "${ROOT}/game" res://world3d.tscn -- --skip-boot --world-test 2>&1)"
printf '%s\n' "$out"
if printf '%s\n' "$out" | grep -q 'WORLD3D_OK' && printf '%s\n' "$out" | grep -q 'WORLD3D_HUD'; then
  exit 0
fi
echo "world3d test failed" >&2
exit 1
