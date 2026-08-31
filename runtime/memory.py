"""Post-fight companion memory.

After a match ends, the controller inspects player orders plus the arena
outcome and writes one bounded JSON file (`data/memory.json`). The next
prompt gets a short 羁绊 block so Kitsu can recall a prior order. Envelope
`v` stays integer 1. Not a wire verb: do not add remember / recall / bond.
"""

from __future__ import annotations

import json
import os
from pathlib import Path

from bus import ROOT

MATCH_OVER = "match_over"
DEFAULT_PATH = ROOT / "data" / "memory.json"
MAX_ORDERS = 4
MAX_RECENT = 3
ORDER_CHARS = 80

_OUTCOME_ZH = {
    "win": "赢了",
    "loss": "输了",
    "draw": "两败",
    "over": "打完了",
}


def memory_path() -> Path:
    env = (os.environ.get("VA_MEMORY_PATH") or "").strip()
    return Path(env) if env else DEFAULT_PATH


def bond_name(n: int) -> str:
    if n <= 0:
        return ""
    if n == 1:
        return "相识"
    if n == 2:
        return "默契"
    return "羁绊"


def clip_order(text) -> str:
    s = " ".join(str(text or "").split())
    if not s:
        return ""
    return s[:ORDER_CHARS]


def orders_from_script(script) -> list[str]:
    """Pull 【指令】 lines out of Script history (fallback if note_order was skipped)."""
    out: list[str] = []
    history = getattr(script, "_history", None) or []
    for msg in history:
        if not isinstance(msg, dict) or msg.get("role") != "user":
            continue
        content = str(msg.get("content") or "")
        if "【指令】" in content:
            content = content.split("【指令】", 1)[-1]
        line = clip_order(content)
        if line:
            out.append(line)
    return out[-MAX_ORDERS:]


def _creature(state: dict | None, eid: str) -> dict:
    for e in (state or {}).get("entities") or []:
        if isinstance(e, dict) and e.get("id") == eid:
            return e
    return {}


def _down(row: dict) -> bool:
    if not row:
        return False
    if str(row.get("state") or "") == "dead":
        return True
    try:
        return float(row.get("hp") or 0) <= 0.0
    except (TypeError, ValueError):
        return False


def _hp(row: dict) -> str:
    try:
        return str(int(float(row.get("hp") or 0)))
    except (TypeError, ValueError):
        return "?"


def match_ended(state: dict | None, actor: str = "c1") -> bool:
    if not state:
        return False
    me = _creature(state, actor)
    foe_id = "e1" if actor == "c1" else "c1"
    foe = _creature(state, foe_id)
    return _down(me) or _down(foe)


def both_up(state: dict | None, actor: str = "c1") -> bool:
    if not state:
        return False
    me = _creature(state, actor)
    foe_id = "e1" if actor == "c1" else "c1"
    foe = _creature(state, foe_id)
    if not me or not foe:
        return False
    return (not _down(me)) and (not _down(foe))


def outcome_from_state(state: dict | None, actor: str = "c1") -> str:
    me = _creature(state, actor)
    foe_id = "e1" if actor == "c1" else "c1"
    foe = _creature(state, foe_id)
    me_down = _down(me)
    foe_down = _down(foe)
    if foe_down and not me_down:
        return "win"
    if me_down and not foe_down:
        return "loss"
    if me_down and foe_down:
        return "draw"
    return "over"


def summarize(orders: list[str], outcome: str, state: dict | None = None, actor: str = "c1") -> str:
    quoted = "、".join(f"「{o}」" for o in orders[:MAX_ORDERS]) or "（没有口头指令）"
    result = _OUTCOME_ZH.get(outcome, "打完了")
    me = _creature(state, actor)
    foe = _creature(state, "e1" if actor == "c1" else "c1")
    if me or foe:
        return f"玩家说{quoted}。{result}（你 {_hp(me)}hp，对方 {_hp(foe)}hp）。"
    return f"玩家说{quoted}。{result}。"


class CompanionMemory:
    """One inspect-then-update file, keyed by persona. Not an append log."""

    def __init__(self, path: Path | None = None):
        self.path = Path(path) if path is not None else memory_path()
        self.rows: dict[str, dict] = {}
        self._pending: list[str] = []
        self._match_closed = False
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
            pid = str(val.get("persona") or key)
            fights = val.get("fights")
            try:
                n = int(fights or 0)
            except (TypeError, ValueError):
                n = 0
            recent = val.get("recent") if isinstance(val.get("recent"), list) else []
            last = val.get("last") if isinstance(val.get("last"), dict) else None
            row = {
                "persona": pid,
                "fights": max(0, n),
                "bond": str(val.get("bond") or bond_name(n)),
                "last": last,
                "recent": [x for x in recent if isinstance(x, dict)][:MAX_RECENT],
            }
            self.rows[pid] = row
        return self.rows

    def save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        payload = json.dumps(self.rows, ensure_ascii=False, indent=2) + "\n"
        tmp = self.path.with_name(self.path.name + ".tmp")
        tmp.write_text(payload, encoding="utf-8")
        tmp.replace(self.path)

    def for_persona(self, persona: str) -> dict:
        return self.rows.get(str(persona or "")) or {}

    def note_order(self, text) -> str:
        line = clip_order(text)
        if not line:
            return ""
        if self._pending and self._pending[-1] == line:
            return line
        self._pending.append(line)
        if len(self._pending) > MAX_ORDERS:
            self._pending = self._pending[-MAX_ORDERS:]
        return line

    def take_orders(self, script=None) -> list[str]:
        if self._pending:
            return list(self._pending)
        if script is not None:
            return orders_from_script(script)
        return []

    def observe_event(self, payload) -> bool:
        """True once when this payload is match_over for the live match."""
        if self._match_closed or not isinstance(payload, dict):
            return False
        if payload.get("event") != MATCH_OVER:
            return False
        self._match_closed = True
        return True

    def consider_state(self, state: dict | None, actor: str = "c1") -> bool:
        """True once when a creature just dropped. Reopens if both are up again."""
        if both_up(state, actor):
            self._match_closed = False
            return False
        if self._match_closed:
            return False
        if match_ended(state, actor):
            self._match_closed = True
            return True
        return False

    def prompt_block(self, persona: str) -> str:
        row = self.for_persona(persona)
        n = int(row.get("fights") or 0)
        if n <= 0:
            return ""
        bond = row.get("bond") or bond_name(n)
        last = row.get("last") or {}
        lines = [
            "羁绊（一起打过的场次会让你更记得玩家）：",
            f"- 场次 {n}，羁绊：{bond}。",
        ]
        last_note = str(last.get("note") or "").strip()
        if last_note:
            lines.append(f"- 上一场：{last_note}")
        earlier = [x for x in (row.get("recent") or [])[1:] if isinstance(x, dict)]
        for item in earlier[: MAX_RECENT - 1]:
            note = str(item.get("note") or "").strip()
            if note:
                lines.append(f"- 更早：{note}")
        lines.append(
            "- 开口可提一句那些命令或并肩的瞬间，一句就好。没有新指令仍然 idle，不要自己动手。"
        )
        return "\n".join(lines)

    def spoken_recall(self, persona: str) -> str:
        row = self.for_persona(persona)
        n = int(row.get("fights") or 0)
        last = row.get("last") or {}
        orders = last.get("orders") or []
        if n <= 0:
            return ""
        quoted = "、".join(f"「{o}」" for o in orders[:2]) or "刚才那一局"
        result = _OUTCOME_ZH.get(str(last.get("outcome") or "over"), "打完了")
        bond = row.get("bond") or bond_name(n)
        if n <= 1:
            return f"记下了，{quoted}。这局{result}。下次我会记得。"
        return f"又并肩一场，羁绊更深了（{bond}）。还记得你说{quoted}吗？"

    def record_fight(
        self,
        persona: str,
        *,
        orders: list[str] | None = None,
        outcome: str | None = None,
        state: dict | None = None,
        actor: str = "c1",
        script=None,
    ) -> dict:
        """Inspect current orders + outcome, write one persona slot, persist."""
        pid = str(persona or "")
        if orders is None:
            orders = self.take_orders(script)
        clipped: list[str] = []
        for raw in orders:
            line = clip_order(raw)
            if line and (not clipped or clipped[-1] != line):
                clipped.append(line)
        clipped = clipped[-MAX_ORDERS:]
        if not outcome:
            outcome = outcome_from_state(state, actor) if state else "over"
        note = summarize(clipped, outcome, state, actor)
        fight = {
            "orders": clipped,
            "outcome": outcome,
            "note": note,
        }
        row = self.rows.get(pid) or {
            "persona": pid,
            "fights": 0,
            "bond": "",
            "last": None,
            "recent": [],
        }
        n = int(row.get("fights") or 0) + 1
        recent = [fight, *[x for x in (row.get("recent") or []) if isinstance(x, dict)]]
        row = {
            "persona": pid,
            "fights": n,
            "bond": bond_name(n),
            "last": fight,
            "recent": recent[:MAX_RECENT],
        }
        self.rows[pid] = row
        self._pending = []
        self._match_closed = True
        self.save()
        return row


async def handle_match_event(
    bus,
    memory: CompanionMemory,
    script,
    payload,
    epoch: int,
    *,
    speak=None,
) -> dict | None:
    """If this world_event or the latest state just ended the match, persist and recall."""
    state = getattr(bus, "latest_state", None)
    actor = str(getattr(bus, "actor", None) or "c1")
    ended = memory.observe_event(payload)
    if not ended:
        ended = memory.consider_state(state, actor)
    if not ended:
        return None
    row = memory.record_fight(
        getattr(script, "persona_id", None) or "fox",
        state=state,
        actor=actor,
        script=script,
    )
    if hasattr(script, "apply_memory"):
        script.apply_memory(memory)
    line = memory.spoken_recall(getattr(script, "persona_id", "") or "fox")
    if line and speak is not None:
        await speak(line)
    elif line:
        await bus.send_speech(line, epoch)
    return row
