"""Kitsu charge-scared: extra speech while dodging Boulder's dash.

Not fire-fear. Fire-fear (`runtime/fear.py`) still blocks walking into the
fire shield and whimpers 「火好烫」. This module only talks while sidestepping
the charge. The dodge `move` still goes out. No dodge / comfort / scared verb.
"""

from __future__ import annotations

import time

SCARED = "好怕……"
CHARGE_PERSONA = "fox"
CHARGE_EVENT = "boss_charges"
CHARGE_SECS = 3.2
CHARGE_PHASES = frozenset({"charge", "charging"})
CHARGE_CLEAR_EVENTS = frozenset(
    {
        "boss_stunned",
        "boss_shield",
        "fire_shield",
        "boss_fire_shield",
        "fear",
        "match_over",
        "growl",
    }
)
DODGE_PHRASES = ("躲开", "闪开", "dodge")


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


def is_dodge_phrase(text: str) -> bool:
    raw = (text or "").strip()
    if not raw:
        return False
    lowered = raw.lower()
    return any(p in raw or p in lowered for p in DODGE_PHRASES)


def entity_is_charging(ent: dict | None) -> bool:
    if not isinstance(ent, dict):
        return False
    phase = str(ent.get("phase") or ent.get("boss_phase") or "")
    if phase in CHARGE_PHASES:
        return True
    if str(ent.get("state") or "") in CHARGE_PHASES:
        return True
    return False


def state_is_charging(state: dict | None) -> bool | None:
    """True / False when the snapshot names a charge phase; None if unknown."""
    if not isinstance(state, dict):
        return None
    top = str(state.get("boss_phase") or state.get("phase") or "")
    if top in CHARGE_PHASES:
        return True
    if top and top not in CHARGE_PHASES:
        boss = _entity(state, "e1")
        if entity_is_charging(boss):
            return True
        return False
    boss = _entity(state, "e1")
    if boss is None:
        return None
    phase = str(boss.get("phase") or boss.get("boss_phase") or "")
    if phase in CHARGE_PHASES:
        return True
    if phase:
        return False
    if entity_is_charging(boss):
        return True
    return None


def move_leaves_charge_line(args: dict | None, state: dict | None, actor: str = "c1") -> bool:
    """True if this move has a real sidestep off the c1-e1 charge lane."""
    args = args if isinstance(args, dict) else {}
    me = _entity(state, actor)
    boss = _entity(state, "e1")
    mx, my = (200.0, 360.0)
    if me:
        got = _as_xy(me.get("pos"))
        if got:
            mx, my = got
    bx, by = (980.0, 360.0)
    if boss:
        got = _as_xy(boss.get("pos"))
        if got:
            bx, by = got
    lx, ly = bx - mx, by - my
    lane = (lx * lx + ly * ly) ** 0.5
    if lane < 0.001:
        ux, uy = 1.0, 0.0
    else:
        ux, uy = lx / lane, ly / lane
    has_pt = args.get("x") is not None or args.get("y") is not None
    has_dir = args.get("dx") is not None or args.get("dy") is not None
    if has_dir:
        try:
            dx = float(args.get("dx") or 0.0)
            dy = float(args.get("dy") or 0.0)
        except (TypeError, ValueError):
            return False
        if abs(dx) < 0.001 and abs(dy) < 0.001:
            return False
        perp = abs(dx * uy - dy * ux)
        along = abs(dx * ux + dy * uy)
        return perp > 0.25 and perp >= along * 0.45
    if has_pt:
        try:
            tx = float(args["x"]) if args.get("x") is not None else mx
            ty = float(args["y"]) if args.get("y") is not None else my
        except (TypeError, ValueError):
            return False
        rx, ry = tx - mx, ty - my
        if abs(rx) < 0.001 and abs(ry) < 0.001:
            return False
        # Distance of the destination from the infinite charge line.
        dist_line = abs(rx * uy - ry * ux)
        return dist_line > 20.0
    return False


class ChargeGate:
    """One scared-talk flag on the bound persona. Fox / Kitsu only."""

    def __init__(self, persona_id: str = CHARGE_PERSONA):
        self.persona_id = persona_id or CHARGE_PERSONA
        self.charging = False
        self.barked = False
        self.pending_dodge = False
        self.last_line: str | None = None
        self._until = 0.0

    def applies(self) -> bool:
        return self.persona_id == CHARGE_PERSONA

    def set_persona(self, persona_id: str):
        self.persona_id = persona_id or CHARGE_PERSONA
        if not self.applies():
            self.clear()

    def clear(self):
        self.charging = False
        self.barked = False
        self.pending_dodge = False
        self.last_line = None
        self._until = 0.0

    def note_order(self, text: str):
        self.pending_dodge = self.applies() and is_dodge_phrase(text)

    def _expire(self):
        if self.charging and self._until and time.monotonic() > self._until:
            self.charging = False

    def observe_world_event(self, payload) -> bool:
        """True when this cue newly starts a charge."""
        if not self.applies() or not isinstance(payload, dict):
            return False
        event = str(payload.get("event") or "").strip()
        if event == CHARGE_EVENT:
            self.charging = True
            self.barked = False
            self.last_line = None
            self._until = time.monotonic() + CHARGE_SECS
            return True
        if event in CHARGE_CLEAR_EVENTS:
            self.charging = False
            self._until = 0.0
        return False

    def observe_state(self, state) -> bool:
        if not self.applies():
            return False
        flagged = state_is_charging(state)
        if flagged is True:
            if self.charging:
                return False
            self.charging = True
            self.barked = False
            self.last_line = None
            self._until = time.monotonic() + CHARGE_SECS
            return True
        if flagged is False:
            self.charging = False
            self._until = 0.0
        else:
            self._expire()
        return False

    def is_charging(self, state: dict | None = None) -> bool:
        if not self.applies():
            return False
        if state is not None:
            self.observe_state(state)
        else:
            self._expire()
        return self.charging

    def _mark_bark(self) -> bool:
        if self.barked:
            return False
        self.barked = True
        self.last_line = SCARED
        return True

    def note_dodge(self, payload: dict | None, state: dict | None) -> bool:
        """True once when this dodge `move` should also speak 好怕."""
        if not payload or not self.applies():
            return False
        if payload.get("verb") != "move":
            return False
        if not self.is_charging(state):
            return False
        if self.barked:
            return False
        if self.pending_dodge or move_leaves_charge_line(payload, state, payload.get("actor") or "c1"):
            return self._mark_bark()
        return False

    def note_plan_dodge(self, event: str | None, sent: list[dict], state: dict | None) -> bool:
        """True once when a `plan_when` dodge fires on `boss_charges`."""
        if not self.applies():
            return False
        if event != CHARGE_EVENT:
            return False
        moves = [row for row in sent if isinstance(row, dict) and row.get("verb") == "move"]
        if not moves:
            return False
        if not self.is_charging(state):
            return False
        return self._mark_bark()

    def pop_line(self) -> str | None:
        line, self.last_line = self.last_line, None
        return line


async def bark_if_dodge(bus, gate: ChargeGate, payload, sent: list[dict], epoch: int) -> bool:
    """Send 「好怕……」 on a charge dodge. Does not send or drop the `move`."""
    gate.observe_world_event(payload if isinstance(payload, dict) else {})
    event = str((payload or {}).get("event") or "") if isinstance(payload, dict) else ""
    if gate.note_plan_dodge(event, sent, bus.latest_state):
        await bus.send_speech(SCARED, epoch)
        return True
    for row in sent:
        if gate.note_dodge(row, bus.latest_state):
            await bus.send_speech(SCARED, epoch)
            return True
    return False
