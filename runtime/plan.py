"""One pending-plan slot for delayed player orders.

`plan_when` is an LLM tool, not a va-bus verb. The player loop stores at most
one plan. A matching inbound `world_event.payload.event` fires the stored
actions immediately, with no extra LLM turn.

Replacement (no timer): a new `plan_when` overwrites the slot; a new player
order clears it. If the event never arrives, the slot waits until one of those.
"""

from __future__ import annotations

import json

from bus import bind_tool_call

PLAN_WHEN = "plan_when"
ACTION_NAMES = ("move", "stop", "charge", "rest", "cast", "interact")
_SKIP_ACTION_KEYS = frozenset({"name", "verb", "arguments"})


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


def _as_list(raw) -> list:
    if isinstance(raw, list):
        return raw
    if isinstance(raw, str) and raw.strip():
        try:
            val = json.loads(raw)
        except json.JSONDecodeError:
            return []
        return val if isinstance(val, list) else []
    return []


def normalize_action(item) -> dict | None:
    """Map one follow-up tool onto `{name, arguments}` for bind_tool_call."""
    if isinstance(item, str):
        item = _as_dict(item)
    if not isinstance(item, dict):
        return None
    name = item.get("name") or item.get("verb")
    if not isinstance(name, str) or name not in ACTION_NAMES:
        return None
    args = item.get("arguments")
    if isinstance(args, str):
        args = _as_dict(args)
    if not isinstance(args, dict):
        args = {}
    merged = dict(args)
    for key, val in item.items():
        if key not in _SKIP_ACTION_KEYS and key not in merged:
            merged[key] = val
    return {"name": name, "arguments": merged}


def parse_plan_when(arguments) -> dict | None:
    """Parse a `plan_when` tool_call. None if event or follow-up actions are missing."""
    args = _as_dict(arguments)
    event = args.get("event") or args.get("wait_for") or args.get("token")
    if not isinstance(event, str) or not event.strip():
        return None
    event = event.strip()
    kind = args.get("kind")
    if isinstance(kind, str):
        kind = kind.strip() or None
    else:
        kind = None
    raw_actions = args.get("actions")
    if raw_actions is None and args.get("action") is not None:
        raw_actions = [args.get("action")]
    if raw_actions is None and (args.get("name") or args.get("verb")):
        raw_actions = [args]
    actions = []
    for item in _as_list(raw_actions):
        one = normalize_action(item)
        if one:
            actions.append(one)
    if not actions:
        return None
    slot = {"event": event, "actions": actions}
    if kind:
        slot["kind"] = kind
    return slot


class PendingPlan:
    """Single delayed-command slot. Not a second LLM conversation."""

    def __init__(self):
        self.slot: dict | None = None

    def arm(self, parsed: dict, epoch: int) -> dict:
        slot = dict(parsed)
        slot["epoch"] = epoch
        self.slot = slot
        return slot

    def arm_from_tool(self, arguments, epoch: int) -> dict | None:
        parsed = parse_plan_when(arguments)
        if not parsed:
            return None
        return self.arm(parsed, epoch)

    def clear(self) -> dict | None:
        old, self.slot = self.slot, None
        return old

    def replace_on_player_order(self) -> dict | None:
        """A new player utterance cancels a still-waiting plan."""
        return self.clear()

    def take_if_match(self, payload) -> dict | None:
        """If this world_event matches, take the slot (one-shot) and return it.

        Do not compare `slot.epoch` to the live loop epoch. `speech_start`
        bumps epoch; an empty utterance never reaches `reply()`, so a later
        matching event must still fire.
        """
        slot = self.slot
        if not slot or not isinstance(payload, dict):
            return None
        event = payload.get("event")
        if event != slot.get("event"):
            return None
        want_kind = slot.get("kind")
        if want_kind and payload.get("kind") != want_kind:
            return None
        self.slot = None
        return slot


async def fire_world_event(
    bus,
    plan: PendingPlan,
    payload: dict,
    epoch: int,
    *,
    default_skill: str = "fireball",
    allowed_skills=None,
) -> list[dict]:
    """Bind stored actions and send them. Empty if the event does not match."""
    slot = plan.take_if_match(payload)
    if not slot:
        return []
    sent: list[dict] = []
    facing = bus.actor_facing()
    actor = bus.actor
    for tc in slot.get("actions") or []:
        wire = bind_tool_call(
            tc.get("name"),
            tc.get("arguments") or {},
            epoch,
            actor,
            facing,
            default_skill=default_skill,
            allowed_skills=allowed_skills,
        )
        if not wire:
            continue
        await bus.send_action(wire)
        sent.append(wire)
    return sent
