"""Willing-range gate for doomed casts. Controller-only, not a range verb.

Fireball physics travel is 1120 px (`speed * lifetime`), so a raw max-travel
check never triggers at the 780 px cave spawn gap. The magma-cave demo uses a
shorter willing range so opening 火球术 from spawn is too far, and after one
or two `MOVE_BURST_PX` close-ins it fires. Melee / spark / tornado only refuse
when their physics honestly cannot reach.
"""

from __future__ import annotations

from script import load_skills

TOO_FAR = "太远了，打不了"
# Spawn gap 780 (c1 200, e1 980). One 140 px burst leaves 640, which is in range.
FIREBALL_WILLING_RANGE_PX = 640.0
MOVE_BURST_PX = 140.0
SPAWN_C1 = (200.0, 360.0)
SPAWN_E1 = (980.0, 360.0)


def _as_xy(pos) -> tuple[float, float] | None:
    if not isinstance(pos, (list, tuple)) or len(pos) < 2:
        return None
    try:
        return float(pos[0]), float(pos[1])
    except (TypeError, ValueError):
        return None


def _entity(state: dict | None, eid: str) -> dict | None:
    for row in (state or {}).get("entities") or []:
        if isinstance(row, dict) and row.get("id") == eid:
            return row
    return None


def _num(row: dict | None, key: str, default: float = 0.0) -> float:
    if not isinstance(row, dict) or key not in row or row[key] is None:
        return default
    try:
        return float(row[key])
    except (TypeError, ValueError):
        return default


def _catalog_row(skill: str, catalog: dict | None) -> dict:
    rows = catalog if isinstance(catalog, dict) else {}
    row = rows.get(skill)
    return row if isinstance(row, dict) else {}


def willing_range_px(skill: str, catalog: dict | None = None, proj: dict | None = None) -> float | None:
    """Cap in px, or None when this skill has no reach gate."""
    if not skill:
        return None
    row = _catalog_row(skill, catalog)
    if skill == "fireball" or str(row.get("name") or "") == "火球术":
        return FIREBALL_WILLING_RANGE_PX
    kind = str(row.get("kind") or "")
    extra = proj if isinstance(proj, dict) else {}
    if kind == "projectile":
        speed = _num(extra, "speed", _num(row, "speed"))
        lifetime = _num(extra, "lifetime", _num(row, "lifetime"))
        travel = speed * lifetime
        return travel if travel > 0.0 else None
    if kind == "melee":
        reach = _num(row, "range")
        if reach <= 0.0:
            reach = _num(row, "radius")
        return reach if reach > 0.0 else None
    if kind == "dash":
        speed = _num(extra, "speed", _num(row, "speed"))
        duration = _num(row, "duration")
        travel = speed * duration
        if travel > 0.0:
            return travel
        reach = _num(row, "range")
        return reach if reach > 0.0 else None
    return None


def _aim_point(payload: dict) -> tuple[float, float] | None:
    aim = payload.get("aim")
    if not isinstance(aim, dict):
        return None
    if aim.get("x") is not None or aim.get("y") is not None:
        try:
            return float(aim.get("x") or 0.0), float(aim.get("y") or 0.0)
        except (TypeError, ValueError):
            return None
    return None


def intended_target_xy(payload: dict | None, state: dict | None) -> tuple[float, float] | None:
    """e1, or `aim.x,y` from `tx,ty`. Direction-only aim still uses e1."""
    if not isinstance(payload, dict):
        return None
    point = _aim_point(payload)
    if point is not None:
        return point
    boss = _entity(state, "e1")
    if boss:
        return _as_xy(boss.get("pos"))
    return None


def caster_xy(state: dict | None, actor: str) -> tuple[float, float] | None:
    me = _entity(state, actor)
    if me:
        return _as_xy(me.get("pos"))
    return None


def dist_px(a: tuple[float, float], b: tuple[float, float]) -> float:
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5


def cast_is_too_far(
    payload: dict | None,
    state: dict | None,
    catalog: dict | None = None,
    actor: str | None = None,
) -> bool:
    if not isinstance(payload, dict) or payload.get("verb") != "cast":
        return False
    skill = str(payload.get("skill") or "")
    cap = willing_range_px(skill, catalog, payload.get("proj") if isinstance(payload.get("proj"), dict) else None)
    if cap is None:
        return False
    who = actor or payload.get("actor") or "c1"
    origin = caster_xy(state, who)
    target = intended_target_xy(payload, state)
    if origin is None or target is None:
        return False
    return dist_px(origin, target) > cap + 1e-6


class ReachGate:
    """Drop a doomed `cast` and remember the 太远 line once per turn."""

    def __init__(self, catalog: dict | None = None):
        self.catalog = catalog
        self.spoken = False
        self.last_line: str | None = None

    def reset_turn(self):
        self.spoken = False
        self.last_line = None

    def set_catalog(self, catalog: dict | None):
        self.catalog = catalog

    def blocks(self, payload: dict | None, state: dict | None, catalog: dict | None = None) -> bool:
        rows = catalog if catalog is not None else self.catalog
        if rows is None:
            rows = load_skills()
        return cast_is_too_far(payload, state, rows)

    def note_speech(self) -> str | None:
        if self.spoken:
            return None
        self.spoken = True
        self.last_line = TOO_FAR
        return TOO_FAR

    def pop_line(self) -> str | None:
        line, self.last_line = self.last_line, None
        return line
