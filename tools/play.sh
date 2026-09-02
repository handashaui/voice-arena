#!/usr/bin/env bash
# Boot Godot (if needed) + controller with a named stack.
# Two-process contract:
#   1. Game server: tools/run_game.sh  ->  ws://127.0.0.1:9080
#   2. Voice lane:  active conda env or .venv -> tools/run.py --bus ws
# The Godot window has no microphone. Mic / VAD / ASR / LLM / TTS live in (2).
#
# Usage:
#   tools/play.sh --stack current
#   tools/play.sh --stack fast
#   DASHSCOPE_API_KEY=sk-... tools/play.sh --stack dashscope
#   tools/play.sh --check
#   tools/play.sh --stack fast --stub --text "冲上去用火球" --no-tts --fake-llm
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STACK="current"
HOST="${HOST:-127.0.0.1}"
PORT="${PORT:-9080}"
FORWARD=()
HAVE_STACK=0
GAME_PID=""
OWNED_GAME=0
CHECK=0
need_game=1

usage() {
  cat <<EOF
usage: tools/play.sh [--stack NAME] [--check] [run.py args...]

Play voice-arena with two processes:
  1. Godot window  - game server at ws://${HOST}:${PORT}
  2. Voice controller  - active conda env or .venv runs tools/run.py --bus ws
     Microphone, VAD, ASR, LLM, and TTS live here, not in the window.
     Speak after the line: mic open, listening

  tools/play.sh --stack current
  tools/play.sh --stack fast
  DASHSCOPE_API_KEY=sk-... tools/play.sh --stack dashscope
  tools/play.sh --check
  tools/play.sh --stack fast --persona owl --voice owl-female
  tools/play.sh --stack current --stub --text "冲上去用火球" --no-tts --fake-llm

Does not spawn a second Godot if port ${PORT} is already this game.
--stub / --bus stdio skip the windowed spawn (controller or stub owns the bus).
Uses an activated non-base conda environment; otherwise creates .venv when missing.
Imports game/.godot class cache on first open (avoids Creature/Projectile parse errors).
Default stack is current.

Internals (not needed to play):
  tools/run_game.sh
  python tools/run.py --bus ws

Credentials:
  current/fast: LITELLM_API_KEY, or ANTHROPIC_AUTH_TOKEN from ~/.claude/settings.json
  dashscope:    DASHSCOPE_API_KEY
Never reads other projects' .env files.
EOF
}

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
  return 1
}

listen_pid() {
  local pids
  pids="$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN -t 2>/dev/null || true)"
  if [[ -z "$pids" ]]; then
    return 1
  fi
  printf '%s\n' "$pids" | awk 'NR==1 { print; exit }'
}

is_this_game_pid() {
  local pid="$1"
  local args cwd
  args="$(ps -p "$pid" -ww -o args= 2>/dev/null || true)"
  case "$args" in
    *"${ROOT}/game"*) return 0 ;;
  esac
  cwd="$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | awk '/^n/ { print substr($0, 2); exit }' || true)"
  [[ "$cwd" == "${ROOT}/game" || "$cwd" == "$ROOT" ]]
}

gateway_key_ok() {
  if [[ "$STACK" == "dashscope" ]]; then
    [[ -n "${DASHSCOPE_API_KEY:-}" ]]
    return
  fi
  if [[ -n "${LITELLM_API_KEY:-}" || -n "${ANTHROPIC_AUTH_TOKEN:-}" ]]; then
    return 0
  fi
  python3 - <<'PY'
import json, sys
from pathlib import Path
p = Path.home() / ".claude" / "settings.json"
if not p.is_file():
    sys.exit(1)
try:
    data = json.loads(p.read_text(encoding="utf-8"))
except Exception:
    sys.exit(1)
key = (data.get("env") or {}).get("ANTHROPIC_AUTH_TOKEN") or (data.get("env") or {}).get("LITELLM_API_KEY")
sys.exit(0 if key else 1)
PY
}

class_cache_ok() {
  [[ -f "${ROOT}/game/.godot/global_script_class_cache.cfg" ]]
}

ensure_import() {
  if class_cache_ok; then
    return 0
  fi
  local godot
  godot="$(find_godot)" || {
    echo "godot 4.7.2-stable not found. Set GODOT= to the binary." >&2
    return 1
  }
  echo "play: importing Godot class cache (first open)"
  "$godot" --headless --path "${ROOT}/game" --import
}

find_controller_python() {
  if [[ -n "${VA_PYTHON:-}" && -x "${VA_PYTHON}" ]]; then
    printf '%s\n' "${VA_PYTHON}"
    return
  fi
  if [[ -n "${CONDA_PREFIX:-}" && "${CONDA_DEFAULT_ENV:-base}" != "base" && -x "${CONDA_PREFIX}/bin/python" ]]; then
    printf '%s\n' "${CONDA_PREFIX}/bin/python"
    return
  fi
  if [[ -x "${ROOT}/.venv/bin/python" ]]; then
    printf '%s\n' "${ROOT}/.venv/bin/python"
    return
  fi
  return 1
}

ensure_controller_python() {
  if PY="$(find_controller_python)"; then
    return 0
  fi
  echo "play: creating .venv via tools/setup.sh"
  "${ROOT}/tools/setup.sh"
  PY="${ROOT}/.venv/bin/python"
}

cleanup() {
  if [[ "$OWNED_GAME" == 1 && -n "$GAME_PID" ]]; then
    kill "$GAME_PID" 2>/dev/null || true
    wait "$GAME_PID" 2>/dev/null || true
  fi
}

wait_for_listen() {
  local i
  for i in $(seq 1 75); do
    if [[ -n "$GAME_PID" ]] && ! kill -0 "$GAME_PID" 2>/dev/null; then
      echo "play: game exited before ws://${HOST}:${PORT} listened" >&2
      return 1
    fi
    if listen_pid >/dev/null; then
      return 0
    fi
    sleep 0.2
  done
  echo "play: timed out waiting for ws://${HOST}:${PORT}" >&2
  return 1
}

do_check() {
  local failed=0
  echo "two-process contract:"
  echo "  game:  tools/run_game.sh  ->  ws://${HOST}:${PORT}"
  echo "  voice: active conda env or .venv -> tools/run.py --bus ws"
  echo "  mic lives in the controller, not the Godot window"

  local map
  for map in \
    "docs/design/arena/layout-f-bowl.jpg" \
    "docs/design/concept-art/keyed/pixel-arena.jpg" \
    "docs/design/concept-art/keyed/pixel-battlefield.png" \
    "docs/design/concept-art/keyed/pixel-battlefield.jpg"
  do
    if [[ -f "${ROOT}/${map}" ]]; then
      echo "arena map: ${map}"
      break
    fi
  done
  if ! grep -q "layout-f-bowl.jpg" "${ROOT}/game/world.gd" ||
     ! grep -q "_load_arena_map" "${ROOT}/game/world.gd"; then
    echo "FAIL: game/world.gd does not load the F 3/4 bowl map" >&2
    failed=1
  else
    echo "world.gd: _load_arena_map present (F bowl)"
  fi
  if [[ ! -f "${ROOT}/docs/design/boot/hey-kitsu.jpg" ]]; then
    echo "FAIL: missing poster docs/design/boot/hey-kitsu.jpg" >&2
    failed=1
  else
    echo "poster: docs/design/boot/hey-kitsu.jpg"
  fi

  local godot=""
  if godot="$(find_godot)"; then
    echo "godot: ${godot}"
  else
    echo "FAIL: godot 4.7.2-stable not found (set GODOT=)" >&2
    failed=1
  fi

  local controller_python=""
  if controller_python="$(find_controller_python)"; then
    echo "python: ${controller_python}"
  else
    echo "python: missing (play will create .venv)"
  fi

  if class_cache_ok; then
    echo "godot class cache: present"
  else
    echo "godot class cache: missing (play will --import)"
  fi

  if gateway_key_ok; then
    if [[ "$STACK" == "dashscope" ]]; then
      echo "provider: DASHSCOPE_API_KEY available"
    else
      echo "gateway: LITELLM_API_KEY or ANTHROPIC_AUTH_TOKEN available"
    fi
  else
    if [[ "$STACK" == "dashscope" ]]; then
      echo "WARN: missing DASHSCOPE_API_KEY"
      echo "      export a key for the DashScope region configured in configs/stacks/dashscope.yaml"
    else
      echo "WARN: missing LITELLM_API_KEY / ANTHROPIC_AUTH_TOKEN (~/.claude/settings.json)"
      echo "      live ASR/LLM/TTS will exit; play.sh still needs that key"
    fi
  fi

  if [[ "$failed" != 0 ]]; then
    return 1
  fi
  echo "play check: ok"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --check)
      CHECK=1
      shift
      ;;
    --stack)
      STACK="$2"
      HAVE_STACK=1
      FORWARD+=(--stack "$2")
      shift 2
      ;;
    --stack=*)
      STACK="${1#*=}"
      HAVE_STACK=1
      FORWARD+=("$1")
      shift
      ;;
    --host)
      HOST="$2"
      FORWARD+=(--host "$2")
      shift 2
      ;;
    --host=*)
      HOST="${1#*=}"
      FORWARD+=("$1")
      shift
      ;;
    --port)
      PORT="$2"
      FORWARD+=(--port "$2")
      shift 2
      ;;
    --port=*)
      PORT="${1#*=}"
      FORWARD+=("$1")
      shift
      ;;
    --stub|--bus=stdio)
      need_game=0
      FORWARD+=("$1")
      shift
      ;;
    --bus)
      FORWARD+=(--bus "$2")
      if [[ "$2" == "stdio" ]]; then
        need_game=0
      fi
      shift 2
      ;;
    --)
      shift
      FORWARD+=("$@")
      break
      ;;
    *)
      FORWARD+=("$1")
      shift
      ;;
  esac
done

if [[ "$CHECK" == 1 ]]; then
  do_check
  exit $?
fi

if [[ "$HAVE_STACK" != 1 ]]; then
  FORWARD=(--stack "$STACK" "${FORWARD[@]+"${FORWARD[@]}"}")
fi

cd "$ROOT"
trap cleanup EXIT INT TERM
ensure_controller_python

if [[ "$need_game" == 1 ]]; then
  ensure_import
  existing="$(listen_pid || true)"
  if [[ -n "$existing" ]]; then
    if is_this_game_pid "$existing"; then
      GAME_PID="$existing"
      echo "play: ws://${HOST}:${PORT} already this game (pid ${existing}); attaching controller"
    else
      echo "play: port ${PORT} is in use by pid ${existing}, not this game (${ROOT}/game)." >&2
      echo "stop that process, or play from the checkout that owns the window." >&2
      exit 1
    fi
  else
    echo "play: starting Godot window (game server ws://${HOST}:${PORT})"
    for a in "${FORWARD[@]+"${FORWARD[@]}"}"; do
      if [[ "$a" == "--text" ]]; then
        export VA_SKIP_BOOT=1
      fi
    done
    "${ROOT}/tools/run_game.sh" --bus=ws --port="$PORT" &
    GAME_PID=$!
    OWNED_GAME=1
    wait_for_listen
    echo "play: game listening on ws://${HOST}:${PORT} (pid ${GAME_PID})"
  fi
fi

echo "play: controller --stack ${STACK}"
want_mic=1
for a in "${FORWARD[@]+"${FORWARD[@]}"}"; do
  if [[ "$a" == "--text" ]]; then
    want_mic=0
  fi
done
if [[ "$want_mic" == 1 && "$need_game" == 1 ]]; then
  echo "play: microphone lives here, not in the Godot window"
  echo "play: wait for: mic open, listening"
fi
WATCH=()
if [[ -n "$GAME_PID" ]]; then
  WATCH=(--watch-pid "$GAME_PID")
  echo "play: watching Godot pid ${GAME_PID} (window close stops the controller)"
fi
export PYTHONUNBUFFERED=1
"${PY}" "${ROOT}/tools/run.py" --bus ws --host "$HOST" --port "$PORT" "${WATCH[@]+"${WATCH[@]}"}" "${FORWARD[@]+"${FORWARD[@]}"}"
