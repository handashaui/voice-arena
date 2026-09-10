#!/usr/bin/env bash
# Record one in-engine kit clip with Godot 4 Movie Maker (not OBS, not an image model).
# Usage:
#   tools/record_skill.sh fireball
#   tools/record_skill.sh flame_dash
#   tools/record_skill.sh walls
#   tools/record_skill.sh magma_fall
#   tools/record_skill.sh fire_line
#   tools/record_skill.sh heat_ward
#   tools/record_skill.sh pull_out
#   tools/record_skill.sh push_in
#   tools/record_skill.sh turtle_wall
#   tools/record_skill.sh turtle_charge
#   tools/record_skill.sh trainer_enter
#   tools/record_skill.sh all
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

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
  echo "godot 4.7.2-stable not found. Set GODOT= to the binary." >&2
  exit 1
}

GODOT_BIN="$(find_godot)"
SKILL="${1:-fireball}"
mkdir -p "${ROOT}/out"

record_one() {
  local skill="$1"
  local out="${ROOT}/out/kit-${skill}.avi"
  echo "recording ${skill} -> ${out}"
  "${GODOT_BIN}" --path "${ROOT}/game" \
    --write-movie "${out}" \
    --resolution 1280x720 \
    --fixed-fps 30 \
    -- --skip-boot --no-boss-ai --kit-clip="${skill}"
  echo "wrote ${out}"
}

if [[ "${SKILL}" == "all" ]]; then
  for s in fireball flame_dash walls magma_fall fire_line heat_ward pull_out push_in turtle_wall turtle_charge trainer_enter; do
    record_one "$s"
  done
else
  record_one "${SKILL}"
fi
