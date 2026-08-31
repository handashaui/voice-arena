"""Kitsu fire-fear: one persona flag, not a verb family.

When Boulder is in fire shield (a `world_event` `fear` / shield cue, or
`e1` phase/shield on `state`), fox/Kitsu sets this flag, pulls back, and
whimpers. Player speech 「别怕」/「没事」/「我们绕到水边」 clears it and
steps toward `water-1`. Comfort is not a tool.
"""

from __future__ import annotations

from bus import bind_tool_call

FEAR_PERSONA = "fox"
WATER_ID = "water-1"
WATER_FALLBACK = (360.0, 540.0)
WHIMPER = "呜……火好烫，我不敢走……"
BRAVE = "嗯！去水边！"

# `fear` is the v1.1 sense token. Shield-shaped cues are accepted so a
# later cave emit does not need a second controller flag.
FEAR_EVENTS = frozenset({"fear", "boss_shield", "fire_shield", "boss_fire_shield"})
SHIELD_PHASES = frozenset({"shield", "fire_shield", "fire-shield"})
COMFORT_PHRASES = (
    "别怕",
    "不要怕",
    "不怕",
    "没事",
    "没关系",
    "我们绕到水边",
    "绕到水边",
    "去水边",
)


def is_comfort(text: str) -> bool:
    raw = (text or "").strip()
    if not raw:
        return False
    return any(p in raw for p in COMFORT_PHRASES)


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


def _object(state: dict | None, oid: str) -> dict | None:
    for row in (state or {}).get("objects") or []:
        if isinstance(row, dict) and row.get("id") == oid:
            return row
    return None


def _fire_xy(state: dict | None) -> tuple[float, float] | None:
    boss = _entity(state, "e1")
    if boss:
        xy = _as_xy(boss.get("pos"))
        if xy:
            return xy
    return None


def entity_is_shielded(ent: dict | None) -> bool:
    if not isinstance(ent, dict):
        return False
    phase = str(ent.get("phase") or ent.get("boss_phase") or "")
    if phase in SHIELD_PHASES:
        return True
    if str(ent.get("state") or "") in SHIELD_PHASES:
        return True
    for key in ("shield", "show_shield", "fire_shield"):
        if ent.get(key) is True:
            return True
    return False


def state_has_fire_shield(state: dict | None) -> bool:
    if not isinstance(state, dict):
        return False
    top = str(state.get("boss_phase") or state.get("phase") or "")
    if top in SHIELD_PHASES:
        return True
    return entity_is_shielded(_entity(state, "e1"))


def event_is_fear(payload) -> bool:
    if not isinstance(payload, dict):
        return False
    event = str(payload.get("event") or "").strip()
    if event in FEAR_EVENTS:
        return True
    kind = str(payload.get("kind") or "")
    if kind == "creature_sense" and "shield" in event:
        return True
    return False


def move_approaches_fire(args: dict | None, state: dict | None, actor: str = "c1") -> bool:
    """True if this move walks toward Boulder / the fire source."""
    args = args if isinstance(args, dict) else {}
    me = _entity(state, actor)
    fire = _fire_xy(state)
    mx, my = (0.0, 0.0)
    if me:
        got = _as_xy(me.get("pos"))
        if got:
            mx, my = got
    has_pt = args.get("x") is not None or args.get("y") is not None
    has_dir = args.get("dx") is not None or args.get("dy") is not None
    if has_pt:
        try:
            tx = float(args["x"]) if args.get("x") is not None else mx
            ty = float(args["y"]) if args.get("y") is not None else my
        except (TypeError, ValueError):
            return False
        if fire is None:
            return tx > mx
        fx, fy = fire
        dist_now = (mx - fx) ** 2 + (my - fy) ** 2
        dist_then = (tx - fx) ** 2 + (ty - fy) ** 2
        return dist_then < dist_now - 1.0
    if has_dir:
        try:
            dx = float(args.get("dx") or 0.0)
            dy = float(args.get("dy") or 0.0)
        except (TypeError, ValueError):
            return False
        if fire is None:
            return dx > 0.0
        fx, fy = fire
        return dx * (fx - mx) + dy * (fy - my) > 0.0
    return False


def pullback_args(state: dict | None, actor: str = "c1") -> dict:
    """Short burst away from the fire. dx,dy so the game hops/bursts, not a wall run."""
    me = _entity(state, actor)
    fire = _fire_xy(state)
    mx, my = (200.0, 360.0)
    if me:
        got = _as_xy(me.get("pos"))
        if got:
            mx, my = got
    if fire is None:
        return {"dx": -1.0, "dy": 0.0}
    fx, fy = fire
    dx = mx - fx
    dy = my - fy
    if abs(dx) < 0.001 and abs(dy) < 0.001:
        return {"dx": -1.0, "dy": 0.0}
    return {"dx": dx, "dy": dy}


def water_args(state: dict | None) -> dict:
    obj = _object(state, WATER_ID)
    if obj:
        xy = _as_xy(obj.get("pos"))
        if xy:
            return {"x": xy[0], "y": xy[1]}
    return {"x": WATER_FALLBACK[0], "y": WATER_FALLBACK[1]}


class FearGate:
    """One afraid flag on the bound persona. Fox only for the magma-cave demo."""

    def __init__(self, persona_id: str = FEAR_PERSONA):
        self.persona_id = persona_id or FEAR_PERSONA
        self.afraid = False
        self.pulled = False

    def applies(self) -> bool:
        return self.persona_id == FEAR_PERSONA

    def set_persona(self, persona_id: str):
        self.persona_id = persona_id or FEAR_PERSONA
        if not self.applies() and self.afraid:
            self.clear()

    def clear(self):
        self.afraid = False
        self.pulled = False

    def _arm(self) -> bool:
        if not self.applies():
            return False
        if self.afraid:
            return False
        self.afraid = True
        self.pulled = False
        return True

    def observe_world_event(self, payload) -> bool:
        """Rising edge: this cue newly set the flag."""
        if not event_is_fear(payload):
            return False
        return self._arm()

    def observe_state(self, state) -> bool:
        if not state_has_fire_shield(state):
            return False
        return self._arm()

    def filter_action(self, payload: dict | None, state: dict | None) -> dict | None:
        """Drop a forward walk into the fire. Other verbs pass through."""
        if not payload or not self.afraid or not self.applies():
            return payload
        if payload.get("verb") != "move":
            return payload
        if move_approaches_fire(payload, state, payload.get("actor") or "c1"):
            return None
        return payload

    def pullback_action(self, state, epoch: int, actor: str) -> dict | None:
        return bind_tool_call("move", pullback_args(state, actor), epoch, actor, [1.0, 0.0])

    def water_action(self, state, epoch: int, actor: str) -> dict | None:
        return bind_tool_call("move", water_args(state), epoch, actor, [1.0, 0.0])


async def flinch(bus, gate: FearGate, epoch: int) -> list[dict]:
    """Pull back + whimper if afraid and not yet flinched this bout."""
    if not gate.applies() or not gate.afraid:
        return []
    sent: list[dict] = []
    if not gate.pulled:
        wire = gate.pullback_action(bus.latest_state, epoch, bus.actor)
        if wire:
            await bus.send_action(wire)
            sent.append(wire)
        gate.pulled = True
    await bus.send_speech(WHIMPER, epoch)
    return sent


async def comfort_follow(bus, gate: FearGate, epoch: int) -> list[dict]:
    """Clear fear and walk toward water-1. Brave bark is the speech."""
    gate.clear()
    sent: list[dict] = []
    wire = gate.water_action(bus.latest_state, epoch, bus.actor)
    if wire:
        await bus.send_action(wire)
        sent.append(wire)
    await bus.send_speech(BRAVE, epoch)
    return sent
