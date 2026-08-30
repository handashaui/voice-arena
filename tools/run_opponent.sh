#!/usr/bin/env bash
# Attach the AI opponent trainer as e1 to an already-running game.
# Default: ws://127.0.0.1:9080. Does not spawn Godot.
# Usage:
#   tools/run_opponent.sh
#   tools/run_opponent.sh --stack fast
#   tools/run_opponent.sh --fake-llm --once
#   tools/run_opponent.sh --persona owl
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -x "${ROOT}/.venv/bin/python" ]]; then
  PY="${ROOT}/.venv/bin/python"
else
  PY="${PYTHON:-python3}"
fi
# --actor e1 last so a stray --actor c1 cannot steal the player's bind.
exec "$PY" "${ROOT}/tools/run_opponent.py" --bus ws "$@" --actor e1
