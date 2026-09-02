"""Stack-aware credentials for direct providers and the LiteLLM gateway."""

from __future__ import annotations

import json
import os
from pathlib import Path

LEGACY_KEY_ENVS = ("LITELLM_API_KEY", "ANTHROPIC_AUTH_TOKEN")


def key_env_names(stack: dict, section: str | None = None) -> tuple[str, ...]:
    cfg = stack.get(section) if section else None
    raw = (cfg or {}).get("key_env") or (stack.get("gateway") or {}).get("key_env")
    if isinstance(raw, str):
        return (raw,)
    if isinstance(raw, list):
        names = tuple(str(name).strip() for name in raw if str(name).strip())
        if names:
            return names
    return LEGACY_KEY_ENVS


def service_api_key(stack: dict, section: str) -> str:
    names = key_env_names(stack, section)
    for name in names:
        value = os.environ.get(name)
        if value:
            return value
    raise RuntimeError(f"missing {' / '.join(names)}")


def load_stack_key(stack: dict) -> str:
    """Load the configured key; retain the legacy ~/.claude fallback for LiteLLM."""
    names = key_env_names(stack)
    for name in names:
        value = os.environ.get(name)
        if value:
            return value

    if any(name in LEGACY_KEY_ENVS for name in names):
        settings = Path.home() / ".claude" / "settings.json"
        if settings.is_file():
            data = json.loads(settings.read_text(encoding="utf-8"))
            env = data.get("env") or {}
            for name in names:
                value = env.get(name)
                if value:
                    os.environ[name] = value
                    return value

    raise SystemExit(f"missing {' / '.join(names)}")
