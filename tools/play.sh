#!/usr/bin/env bash
# Boot Godot (if needed) + controller with a named stack.
# Usage:
#   tools/play.sh --stack current
#   tools/play.sh --stack fast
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

usage() {
  cat <<EOF
usage: tools/play.sh [--stack NAME] [run.py args...]

Start the windowed game on ws://${HOST}:${PORT} if that port is free, then the controller.

  tools/play.sh --stack current
  tools/play.sh --stack fast
  tools/play.sh --stack fast --persona owl --voice owl-female
  tools/play.sh --stack current --stub --text "冲上去用火球" --no-tts --fake-llm

Does not spawn a second Godot if port ${PORT} is already listening.
--stub / --bus stdio skip the windowed spawn (controller or stub owns the bus).
Default stack is current.
Gateway key: LITELLM_API_KEY, or ANTHROPIC_AUTH_TOKEN from ~/.claude/settings.json.
Never reads other projects' .env files.
EOF
}

listen_pid() {
  local pids
  pids="$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN -t 2>/dev/null || true)"
  if [[ -z "$pids" ]]; then
    return 1
  fi
  printf '%s\n' "$pids" | awk 'NR==1 { print; exit }'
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

need_game=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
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
    *)
      FORWARD+=("$1")
      shift
      ;;
  esac
done

if [[ "$HAVE_STACK" != 1 ]]; then
  FORWARD=(--stack "$STACK" "${FORWARD[@]+"${FORWARD[@]}"}")
fi

cd "$ROOT"
if [[ ! -x "${ROOT}/.venv/bin/python" ]]; then
  echo "play: creating .venv via tools/setup.sh"
  "${ROOT}/tools/setup.sh"
fi

if [[ "$need_game" == 1 ]]; then
  trap cleanup EXIT INT TERM
  existing="$(listen_pid || true)"
  if [[ -n "$existing" ]]; then
    echo "play: ws://${HOST}:${PORT} already listening (pid ${existing}); attaching controller"
  else
    echo "play: starting Godot window (game server ws://${HOST}:${PORT})"
    "${ROOT}/tools/run_game.sh" --bus=ws --port="$PORT" &
    GAME_PID=$!
    OWNED_GAME=1
    wait_for_listen
    echo "play: game listening on ws://${HOST}:${PORT} (pid ${GAME_PID})"
  fi
fi

echo "play: controller --stack ${STACK}"
export PYTHONUNBUFFERED=1
"${ROOT}/.venv/bin/python" "${ROOT}/tools/run.py" --bus ws --host "$HOST" --port "$PORT" "${FORWARD[@]+"${FORWARD[@]}"}"
