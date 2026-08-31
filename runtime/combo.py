"""Player-owned combo skills.

`combine` is an LLM tool, not a va-bus verb. The controller writes one catalog
row to a local JSON file, adds that id to the bound persona's kit, and later
`cast` of the id expands to the two source skills (sequence). Envelope `v`
stays integer 1. The game never sees `verb: "combine"`.
"""

from __future__ import annotations

import json
import os
import re
from pathlib import Path

from bus import ROOT

COMBINE = "combine"
DEFAULT_PATH = ROOT / "data" / "combos.json"

_ID_OK = re.compile(r"^[a-z][a-z0-9_]*$")


def combo_path() -> Path:
    env = (os.environ.get("VA_COMBOS_PATH") or "").strip()
    return Path(env) if env else DEFAULT_PATH


def _as_dict(raw) -> dict:
    if isinstance(raw, dict):
        return raw
    if isinstance(raw, str) and raw.strip():
        try:
            val = json.loads(raw)
        except json.JSONDecodeError:
            return {}
        return val if isinstance(val, dict) else {}
    return {}


def parse_combine(arguments) -> dict | None:
    """Parse a `combine` tool_call. None if the two source skills are missing."""
    args = _as_dict(arguments)
    a = args.get("a") or args.get("skill_a") or args.get("first")
    b = args.get("b") or args.get("skill_b") or args.get("second")
    if not isinstance(a, str) or not a.strip():
        return None
    if not isinstance(b, str) or not b.strip():
        return None
    parsed = {"a": a.strip(), "b": b.strip()}
    name = args.get("name") or args.get("label")
    if isinstance(name, str) and name.strip():
        parsed["name"] = name.strip()
    return parsed


def combo_id_for(a: str, b: str) -> str:
    return f"combo_{a}_{b}"


def _num(row: dict, key: str, default: float = 0.0) -> float:
    try:
        return float((row or {}).get(key, default) or default)
    except (TypeError, ValueError):
        return float(default)


def merge_descriptor(a_row: dict, b_row: dict) -> dict:
    """Numeric merge stored on the catalog row. Execution still uses `steps`."""
    return {
        "speed": max(_num(a_row, "speed", 400), _num(b_row, "speed", 400)),
        "damage": _num(a_row, "damage", 16) + _num(b_row, "damage", 16),
        "lifetime": max(_num(a_row, "lifetime", 0), _num(b_row, "lifetime", 0)),
        "radius": max(_num(a_row, "radius", 14), _num(b_row, "radius", 14)),
        "mp_cost": _num(a_row, "mp_cost", 0) + _num(b_row, "mp_cost", 0),
        "hp_cost": _num(a_row, "hp_cost", 0) + _num(b_row, "hp_cost", 0),
        "knockback": max(_num(a_row, "knockback", 0), _num(b_row, "knockback", 0)),
        "windup": _num(a_row, "windup", 0) + _num(b_row, "windup", 0),
        "min_charge": max(_num(a_row, "min_charge", 0), _num(b_row, "min_charge", 0)),
        "cooldown": max(_num(a_row, "cooldown", 0), _num(b_row, "cooldown", 0)),
    }


def resolve_skill_id(raw, catalog: dict, kit: list[str] | tuple[str, ...] | None = None) -> str | None:
    """Map an LLM token (id or Chinese name) onto a catalog id in `kit`."""
    if not isinstance(raw, str) or not raw.strip():
        return None
    token = raw.strip()
    pool = [str(s) for s in (kit if kit is not None else catalog.keys())]
    if token in catalog and token in pool:
        return token
    lowered = token.lower()
    for sid in pool:
        row = catalog.get(sid) or {}
        name = str(row.get("name") or "")
        if token == name or lowered == sid.lower():
            return sid
        if len(token) >= 2 and token in name:
            return sid
    return None


def _label(skill_id: str, catalog: dict) -> str:
    row = catalog.get(skill_id) or {}
    name = str(row.get("name") or "")
    return name if name else skill_id


class ComboBook:
    """Persisted player-owned skill rows. One file, keyed by combo id."""

    def __init__(self, path: Path | None = None):
        self.path = Path(path) if path is not None else combo_path()
        self.rows: dict[str, dict] = {}
        self.load()

    def load(self) -> dict[str, dict]:
        self.rows = {}
        try:
            raw = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError, TypeError):
            return self.rows
        if not isinstance(raw, dict):
            return self.rows
        for key, val in raw.items():
            if not isinstance(key, str) or not isinstance(val, dict):
                continue
            sid = str(val.get("id") or key)
            steps = val.get("steps") or val.get("skills") or []
            if not isinstance(steps, list) or len(steps) < 2:
                continue
            row = dict(val)
            row["id"] = sid
            row["steps"] = [str(s) for s in steps[:2]]
            self.rows[sid] = row
        return self.rows

    def save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        payload = json.dumps(self.rows, ensure_ascii=False, indent=2) + "\n"
        tmp = self.path.with_name(self.path.name + ".tmp")
        tmp.write_text(payload, encoding="utf-8")
        tmp.replace(self.path)

    def for_persona(self, persona: str) -> list[dict]:
        want = str(persona or "")
        return [row for row in self.rows.values() if str(row.get("persona") or "") == want]

    def catalog(self) -> dict[str, dict]:
        return {sid: dict(row) for sid, row in self.rows.items()}

    def get(self, skill_id: str) -> dict | None:
        return self.rows.get(skill_id)

    def expand(self, skill_id: str, kit: list[str] | tuple[str, ...] | None = None) -> list[str]:
        """Combo id in the kit -> source steps. Anything else is a one-item list."""
        sid = str(skill_id or "")
        row = self.rows.get(sid)
        if not row:
            return [sid] if sid else []
        if kit is not None and sid not in kit:
            return [sid]
        steps = [str(s) for s in (row.get("steps") or []) if s]
        return steps if len(steps) >= 2 else [sid]

    def learn(
        self,
        persona: str,
        a: str,
        b: str,
        *,
        name: str | None = None,
        kit: list[str] | tuple[str, ...] | None = None,
        catalog: dict | None = None,
    ) -> dict | None:
        """Create or refresh one owned combo row and persist it."""
        catalog = catalog if isinstance(catalog, dict) else {}
        if a == b:
            return None
        if a not in catalog or b not in catalog:
            return None
        if kit is not None and (a not in kit or b not in kit):
            return None
        if not _ID_OK.match(a) or not _ID_OK.match(b):
            return None
        sid = combo_id_for(a, b)
        display = name or f"{_label(a, catalog)}+{_label(b, catalog)}"
        merged = merge_descriptor(catalog.get(a) or {}, catalog.get(b) or {})
        row = {
            "id": sid,
            "name": display,
            "persona": str(persona or ""),
            "kind": "sequence",
            "steps": [a, b],
            "skills": [a, b],
            **merged,
        }
        self.rows[sid] = row
        self.save()
        return row

    def learn_from_tool(
        self,
        arguments,
        *,
        persona: str,
        kit: list[str] | tuple[str, ...] | None = None,
        catalog: dict | None = None,
    ) -> dict | None:
        parsed = parse_combine(arguments)
        if not parsed:
            return None
        catalog = catalog if isinstance(catalog, dict) else {}
        a = resolve_skill_id(parsed["a"], catalog, kit)
        b = resolve_skill_id(parsed["b"], catalog, kit)
        if not a or not b:
            return None
        return self.learn(
            persona,
            a,
            b,
            name=parsed.get("name"),
            kit=kit,
            catalog=catalog,
        )
