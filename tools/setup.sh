#!/usr/bin/env bash
# Recreate the Python 3.12 venv from a clean checkout.
# Usage: tools/setup.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Honor an existing proxy. Do not default to proxy.telos-agent.com:
# squid there 403s pypi.org CONNECT. Direct PyPI is slow but works.
export UV_HTTP_TIMEOUT="${UV_HTTP_TIMEOUT:-180}"

pick_python() {
  if [[ -n "${PYTHON:-}" ]]; then
    printf '%s\n' "${PYTHON}"
    return
  fi
  local candidates=(
    "${HOME}/.local/bin/python3.12"
    "/usr/local/bin/python3.12"
    "/opt/homebrew/bin/python3.12"
  )
  local p
  for p in "${candidates[@]}"; do
    if [[ -x "$p" ]]; then
      printf '%s\n' "$p"
      return
    fi
  done
  if command -v python3.12 >/dev/null 2>&1; then
    command -v python3.12
    return
  fi
  echo "Python 3.12 not found. Set PYTHON= to a 3.12 binary." >&2
  echo "System /usr/bin/python3 is too old for runtime/pyproject.toml." >&2
  exit 1
}

PYTHON_BIN="$(pick_python)"
PY_VER="$("$PYTHON_BIN" -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
if [[ "$PY_VER" != "3.12" && "$PY_VER" != "3.13" && "$PY_VER" != "3.14" ]]; then
  echo "need Python >=3.12, got $PY_VER at $PYTHON_BIN" >&2
  exit 1
fi

if command -v uv >/dev/null 2>&1; then
  if [[ ! -x .venv/bin/python ]]; then
    uv venv --python "$PYTHON_BIN" .venv
  fi
  uv pip install --python .venv/bin/python -e "$ROOT/runtime"
else
  "$PYTHON_BIN" -m venv .venv
  .venv/bin/pip install -U pip
  .venv/bin/pip install -e "$ROOT/runtime"
fi

echo "venv ready: $ROOT/.venv"
echo "play:       tools/play.sh"
echo "run tests:  .venv/bin/python tools/test_controller.py"
echo "how to run: docs/how-to-run.md"
