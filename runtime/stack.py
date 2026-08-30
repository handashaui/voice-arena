"""Named ASR / LLM / TTS stacks. YAML files live in configs/stacks/."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STACKS_DIR = ROOT / "configs" / "stacks"
DEFAULT_STACK = "current"

_REQUIRED = (
    ("asr", "model"),
    ("asr", "url"),
    ("llm", "model"),
    ("tts", "model"),
    ("tts", "url"),
)

_loaded: dict | None = None
_HEX32 = re.compile(r"^[0-9a-f]{32}$")


def available_stacks(root: Path | None = None) -> list[str]:
    folder = (root or ROOT) / "configs" / "stacks"
    if not folder.is_dir():
        return []
    names = sorted(p.stem for p in folder.glob("*.yaml") if p.is_file())
    return names


def get_stack() -> dict:
    """Last stack passed to set_stack, or configs/stacks/current.yaml."""
    global _loaded
    if _loaded is None:
        set_stack(load_stack(DEFAULT_STACK))
    return _loaded


def set_stack(stack: dict) -> dict:
    global _loaded
    if not isinstance(stack, dict):
        raise SystemExit("stack must be a mapping")
    _loaded = stack
    return stack


def load_stack(name: str, root: Path | None = None) -> dict:
    """Load configs/stacks/<name>.yaml. Unknown names exit non-zero."""
    raw = (name or "").strip()
    if raw.endswith(".yaml"):
        raw = raw[: -len(".yaml")]
    if not raw or "/" in raw or "\\" in raw or ".." in raw:
        _die_unknown(name, root)
    folder = (root or ROOT) / "configs" / "stacks"
    path = folder / f"{raw}.yaml"
    if not path.is_file():
        _die_unknown(name, root)
    data = parse_yaml(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise SystemExit(f"stack {raw!r} must be a YAML mapping: {path}")
    data.setdefault("name", raw)
    _validate(data, raw)
    return data


def _die_unknown(name: str, root: Path | None) -> None:
    names = available_stacks(root)
    expected = ", ".join(names) if names else "(none found in configs/stacks/)"
    print(f"unknown stack {name!r}; expected one of: {expected}", file=sys.stderr)
    raise SystemExit(2)


def _validate(data: dict, name: str) -> None:
    for section, key in _REQUIRED:
        block = data.get(section)
        if not isinstance(block, dict) or not block.get(key):
            raise SystemExit(f"stack {name!r} missing {section}.{key}")
    tts = data["tts"]
    if not tts.get("voice"):
        voices = data.get("voices")
        if not isinstance(voices, dict) or not voices:
            raise SystemExit(f"stack {name!r} missing tts.voice (or voices.*)")


def resolve_voice(stack: dict, persona: str | None = None, override: str | None = None) -> str:
    """Pick a Fish reference_id from override, persona default, or tts.voice."""
    voices = stack.get("voices") if isinstance(stack.get("voices"), dict) else {}
    flag = (override or "").strip()
    if flag:
        if _HEX32.fullmatch(flag):
            return flag
        if flag in voices and isinstance(voices[flag], dict):
            return _persona_voice(voices[flag], None, stack)
        if "-" in flag:
            pid, _, gender = flag.partition("-")
            row = voices.get(pid)
            if isinstance(row, dict):
                rid = _slot_id(row.get(gender))
                if rid:
                    return rid
        if flag in ("female", "male"):
            row = voices.get(persona or "") or {}
            if isinstance(row, dict):
                rid = _slot_id(row.get(flag))
                if rid:
                    return rid
        for row in voices.values():
            if not isinstance(row, dict):
                continue
            for gender in ("female", "male"):
                slot = row.get(gender)
                if isinstance(slot, dict) and (
                    slot.get("key") == flag or slot.get("label") == flag
                ):
                    rid = _slot_id(slot)
                    if rid:
                        return rid
        raise SystemExit(f"unknown voice {flag!r}")
    row = voices.get(persona or "")
    if isinstance(row, dict):
        rid = _persona_voice(row, None, stack)
        if rid:
            return rid
    fallback = str((stack.get("tts") or {}).get("voice") or "").strip()
    if fallback:
        return fallback
    raise SystemExit("stack has no tts.voice and no persona voice")


def _persona_voice(row: dict, gender: str | None, stack: dict) -> str:
    picked = gender or row.get("default") or "female"
    rid = _slot_id(row.get(picked))
    if rid:
        return rid
    return str((stack.get("tts") or {}).get("voice") or "").strip()


def _slot_id(slot) -> str:
    if isinstance(slot, dict):
        return str(slot.get("reference_id") or "").strip()
    if isinstance(slot, str):
        return slot.strip()
    return ""


def apply_cli_overrides(stack: dict, llm_model: str | None = None, voice: str | None = None, persona: str | None = None) -> dict:
    """Copy-on-write CLI overrides. A few flags, not a second config language."""
    out = json.loads(json.dumps(stack))
    if llm_model:
        out.setdefault("llm", {})["model"] = llm_model
    rid = resolve_voice(out, persona=persona, override=voice)
    out.setdefault("tts", {})["voice"] = rid
    return out


def parse_yaml(text: str):
    """Minimal YAML: 2-space maps/lists, comments, scalars. JSON documents also work."""
    stripped = text.lstrip()
    if stripped.startswith("{") or stripped.startswith("["):
        return json.loads(text)
    lines = []
    for raw in text.splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip(" "))
        content = _strip_comment(raw.lstrip(" "))
        if not content:
            continue
        if indent % 2:
            raise ValueError(f"YAML indent must be multiples of 2: {raw!r}")
        lines.append((indent, content))
    if not lines:
        return {}
    value, idx = _parse_level(lines, 0, lines[0][0])
    if idx != len(lines):
        raise ValueError(f"YAML trailing content at line {idx}")
    return value


def _strip_comment(content: str) -> str:
    in_s = in_d = False
    for i, ch in enumerate(content):
        if ch == "'" and not in_d:
            in_s = not in_s
        elif ch == '"' and not in_s:
            in_d = not in_d
        elif ch == "#" and not in_s and not in_d:
            if i == 0 or content[i - 1].isspace():
                return content[:i].rstrip()
    return content.rstrip()


def _parse_level(lines, idx, indent):
    if idx >= len(lines):
        return None, idx
    if lines[idx][1].startswith("- " ) or lines[idx][1] == "-":
        return _parse_list(lines, idx, indent)
    return _parse_map(lines, idx, indent)


def _parse_map(lines, idx, indent):
    out = {}
    while idx < len(lines):
        level, content = lines[idx]
        if level < indent:
            break
        if level > indent:
            raise ValueError(f"YAML unexpected indent: {content}")
        if content.startswith("- ") or content == "-":
            raise ValueError(f"YAML mixed list/map at {content!r}")
        key, _, rest = content.partition(":")
        key = key.strip()
        rest = rest.strip()
        if not key:
            raise ValueError("YAML empty key")
        idx += 1
        if rest:
            out[key] = _parse_scalar(rest)
            continue
        if idx < len(lines) and lines[idx][0] > indent:
            child, idx = _parse_level(lines, idx, lines[idx][0])
            out[key] = child
        else:
            out[key] = None
    return out, idx


def _parse_list(lines, idx, indent):
    out = []
    while idx < len(lines):
        level, content = lines[idx]
        if level < indent:
            break
        if level > indent:
            raise ValueError(f"YAML unexpected indent: {content}")
        if not (content.startswith("- ") or content == "-"):
            break
        rest = content[1:].strip()
        idx += 1
        if rest:
            if ":" in rest and not rest.startswith(("'", '"')):
                key, _, val = rest.partition(":")
                item = {key.strip(): _parse_scalar(val.strip()) if val.strip() else None}
                if idx < len(lines) and lines[idx][0] > indent:
                    extra, idx = _parse_map(lines, idx, lines[idx][0])
                    if item[key.strip()] is None and extra:
                        item[key.strip()] = extra.pop(key.strip(), None)
                    item.update(extra)
                out.append(item)
            else:
                out.append(_parse_scalar(rest))
        else:
            if idx < len(lines) and lines[idx][0] > indent:
                child, idx = _parse_level(lines, idx, lines[idx][0])
                out.append(child)
            else:
                out.append(None)
    return out, idx


def _parse_scalar(val: str):
    if val in ("true", "True", "yes", "Yes"):
        return True
    if val in ("false", "False", "no", "No"):
        return False
    if val in ("null", "Null", "None", "~"):
        return None
    if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
        return val[1:-1]
    if re.fullmatch(r"-?\d+", val):
        return int(val)
    if re.fullmatch(r"-?\d+\.\d+", val):
        return float(val)
    return val
