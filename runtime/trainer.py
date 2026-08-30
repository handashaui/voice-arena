"""AI opponent trainer: commands e1 on va-bus. No mic / ASR / TTS."""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import sys
import time
import uuid
from contextlib import aclosing
from pathlib import Path

from bus import ROOT, Bus, bind_tool_call, log
from llm import FakeLlm, Llm
from loop import bypass_gateway_proxy, load_gateway_key
from stack import DEFAULT_STACK, available_stacks, load_stack, set_stack
from script import (
    DEFAULT_PERSONA,
    compact_world,
    get_persona,
    load_skills,
    persona_ids,
    skill_label,
    tools_for_persona,
)

# Probed 2026-08-31 on litellm.telos-agent.com: qwen3.7-flash tool-called in <1s.
# Thinking off. Override with VA_OPPONENT_MODEL. Fallback if the id vanishes:
# dashscope/qwen3.6-27b (same as the player controller).
DEFAULT_OPPONENT_MODEL = "dashscope/qwen3.7-flash"
FALLBACK_OPPONENT_MODEL = "dashscope/qwen3.6-27b"
PROMPT_PATH = Path(__file__).resolve().parent / "trainer_prompt.md"
DEFAULT_LOG_DIR = ROOT / "data" / "battles"
CADENCE_S = 0.55
CADENCE_MIN = 0.4
CADENCE_MAX = 0.8
EVENT_GAP_S = 0.2
MAX_TOOLS = 3
ACK_WAIT_S = 0.25
BUSY_STATES = ("stunned", "casting")
LOG_FIELDS = (
    "ts",
    "battle_id",
    "tick",
    "model",
    "snapshot",
    "messages_tail_or_prompt",
    "tool_calls",
    "acks",
    "hp_after",
)


def resolve_opponent_model(explicit: str | None = None, stack: dict | None = None) -> str:
    raw = (explicit or os.environ.get("VA_OPPONENT_MODEL") or "").strip()
    if raw:
        return raw
    if stack:
        stacked = str(((stack.get("trainer_llm") or {}).get("model") or "")).strip()
        if stacked:
            return stacked
    return DEFAULT_OPPONENT_MODEL or FALLBACK_OPPONENT_MODEL


def load_trainer_prompt(actor: str, persona_id: str) -> str:
    if not PROMPT_PATH.is_file():
        raise SystemExit(f"missing trainer prompt {PROMPT_PATH}")
    row = get_persona(persona_id)
    catalog = load_skills()
    ids = [str(s) for s in (row.get("skills") or [])]
    skills = "、".join(skill_label(s, catalog) for s in ids) or "(无)"
    text = PROMPT_PATH.read_text(encoding="utf-8")
    return (
        text.replace("{actor}", actor)
        .replace("{persona}", persona_id)
        .replace("{persona_name}", str(row.get("name") or persona_id))
        .replace("{skills}", skills)
        .strip()
        + "\n"
    )


def parse_args(argv=None):
    p = argparse.ArgumentParser(description="voice-arena opponent trainer (e1)")
    p.add_argument("--bus", choices=("stdio", "ws"), default="ws")
    p.add_argument("--url", default=None, help="websocket url, default ws://127.0.0.1:9080")
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=9080)
    p.add_argument("--actor", default="e1", help="creature to command (default e1; do not steal c1)")
    p.add_argument("--stub", action="store_true", help="talk to tools/stub_bus.py instead of a running game")
    p.add_argument("--fake-llm", action="store_true")
    p.add_argument("--once", action="store_true", help="one decision after the first snapshot, then exit")
    p.add_argument("--model", default=None, help="gateway model id; default VA_OPPONENT_MODEL or stack trainer_llm.model")
    stack_names = ", ".join(available_stacks()) or DEFAULT_STACK
    p.add_argument(
        "--stack",
        default=DEFAULT_STACK,
        help=f"named stack in configs/stacks/<name>.yaml ({stack_names}; default {DEFAULT_STACK})",
    )
    p.add_argument("--log-dir", default=None, help="JSONL directory (default data/battles)")
    p.add_argument("--cadence", type=float, default=CADENCE_S, help="LLM tick seconds, clamped to 0.4-0.8")
    try:
        choices = persona_ids()
    except (OSError, json.JSONDecodeError, TypeError):
        choices = ["fox", "owl", "weasel"]
    if not choices:
        choices = ["fox"]
    p.add_argument(
        "--persona",
        default=DEFAULT_PERSONA,
        choices=choices,
        help="persona id for e1 (default fox)",
    )
    args = p.parse_args(argv)
    stack = load_stack(args.stack)
    set_stack(stack)
    args.stack_cfg = stack
    return args


def stub_cmd() -> list[str]:
    return [sys.executable, str(ROOT / "tools" / "stub_bus.py"), "--stdio"]


def creature(state: dict | None, eid: str) -> dict | None:
    for e in (state or {}).get("entities") or []:
        if e.get("id") == eid and e.get("type") == "creature":
            return e
    return None


def hp_map(state: dict | None) -> dict:
    out = {}
    for e in (state or {}).get("entities") or []:
        if e.get("type") == "creature" and e.get("id"):
            out[e["id"]] = e.get("hp")
    return out


def trainer_messages(prompt: str, world: str) -> list[dict]:
    user = f"【战场】\n{world}\n只输出工具。最多 {MAX_TOOLS} 个。"
    return [
        {"role": "system", "content": prompt},
        {"role": "user", "content": user},
    ]


class BattleLog:
    """Append-only JSONL of trainer decisions. No secrets."""

    def __init__(self, path: Path, battle_id: str):
        self.path = path
        self.battle_id = battle_id
        self.path.parent.mkdir(parents=True, exist_ok=True)

    def append(self, rec: dict):
        row = {k: rec.get(k) for k in LOG_FIELDS}
        row["battle_id"] = rec.get("battle_id") or self.battle_id
        extra = {k: v for k, v in rec.items() if k not in row}
        extra.pop("api_key", None)
        extra.pop("authorization", None)
        row.update(extra)
        line = json.dumps(row, ensure_ascii=False, separators=(",", ":"), default=str)
        with self.path.open("a", encoding="utf-8") as f:
            f.write(line + "\n")
            f.flush()


class Watch:
    """Meaningful events: player cast, hp change, busy clear. First snapshot is seed only."""

    def __init__(self, actor: str):
        self.actor = actor
        self.ready = False
        self.hp: dict = {}
        self.busy = False
        self.foe_state = None
        self.foe_proj: set = set()

    def foe_id(self) -> str:
        return "c1" if self.actor == "e1" else "e1"

    def note(self, state: dict | None) -> list[str]:
        if not state:
            return []
        hp = hp_map(state)
        me = creature(state, self.actor)
        foe = creature(state, self.foe_id())
        foe_state = (foe or {}).get("state")
        me_busy = bool(me and me.get("state") in BUSY_STATES)
        proj = {
            e.get("id")
            for e in (state.get("entities") or [])
            if e.get("type") == "projectile" and e.get("owner") == self.foe_id() and e.get("id")
        }
        if not self.ready:
            self.ready = True
            self.hp = hp
            self.busy = me_busy
            self.foe_state = foe_state
            self.foe_proj = proj
            return []
        ev: list[str] = []
        for eid, val in hp.items():
            if self.hp.get(eid) != val:
                ev.append("hp")
                break
        if foe_state == "casting" and self.foe_state != "casting":
            ev.append("cast")
        if proj - self.foe_proj:
            ev.append("cast")
        if self.busy and me and not me_busy and me.get("state") != "dead":
            ev.append("busy_clear")
        self.hp = hp
        self.busy = me_busy
        self.foe_state = foe_state
        self.foe_proj = proj
        return list(dict.fromkeys(ev))


async def collect_tool_calls(llm, messages: list[dict], max_tools: int = MAX_TOOLS) -> list[dict]:
    calls: list[dict] = []
    async with aclosing(llm.stream(messages)) as deltas:
        async for delta in deltas:
            if isinstance(delta, dict) and delta.get("name"):
                calls.append(
                    {"name": delta["name"], "arguments": delta.get("arguments") or {}}
                )
                if len(calls) >= max_tools:
                    break
    return calls


async def wait_acks(bus: Bus, ids: list[str], timeout: float = ACK_WAIT_S) -> list[dict]:
    want = {i for i in ids if i}
    got: dict[str, dict] = {}
    t0 = time.monotonic()
    while want and (time.monotonic() - t0) < timeout:
        for m in bus.take_inbox():
            if m.get("type") != "ack":
                continue
            mid = m.get("id")
            if mid in want and mid not in got:
                payload = m.get("payload") if isinstance(m.get("payload"), dict) else {}
                got[mid] = {"id": mid, **payload}
                want.discard(mid)
        if want:
            await asyncio.sleep(0.02)
    return [got[i] for i in ids if i in got]


async def one_tick(
    bus: Bus,
    llm,
    battle_log: BattleLog,
    *,
    epoch: int,
    model: str,
    prompt: str,
    default_skill: str,
    allowed_skills,
) -> list[dict]:
    """One decision from the current snapshot. Silent: tools only, no speech."""
    state = bus.latest_state
    world = compact_world(state, bus.actor)
    messages = trainer_messages(prompt, world)
    tool_calls = await collect_tool_calls(llm, messages, MAX_TOOLS)
    sent: list[dict] = []
    mids: list[str] = []
    facing = bus.actor_facing()
    for tc in tool_calls[:MAX_TOOLS]:
        payload = bind_tool_call(
            tc["name"],
            tc.get("arguments") or {},
            epoch,
            bus.actor,
            facing,
            default_skill=default_skill,
            allowed_skills=allowed_skills,
        )
        if not payload:
            continue
        mid = await bus.send_action(payload)
        sent.append(payload)
        if mid:
            mids.append(mid)
    acks = await wait_acks(bus, mids)
    rec = {
        "ts": int(time.time() * 1000),
        "battle_id": battle_log.battle_id,
        "tick": bus.latest_tick,
        "model": model,
        "snapshot": state,
        "messages_tail_or_prompt": messages[-1]["content"] if messages else world,
        "tool_calls": tool_calls,
        "acks": acks,
        "hp_after": hp_map(bus.latest_state),
        "actor": bus.actor,
        "epoch": epoch,
    }
    battle_log.append(rec)
    return sent


async def run(args):
    bypass_gateway_proxy()
    if not args.fake_llm:
        load_gateway_key()

    cadence = min(CADENCE_MAX, max(CADENCE_MIN, float(args.cadence)))
    actor = args.actor or "e1"
    model = "fake" if args.fake_llm else resolve_opponent_model(args.model, getattr(args, "stack_cfg", None))
    prompt = load_trainer_prompt(actor, args.persona)
    row = get_persona(args.persona)
    skill_ids = [str(s) for s in (row.get("skills") or [])]
    default_skill = skill_ids[0] if skill_ids else "fireball"
    tools = tools_for_persona(args.persona)
    llm = (
        FakeLlm()
        if args.fake_llm
        else Llm(
            tools=tools,
            model=model,
            tool_choice="auto",
            temperature=0.4,
            max_tokens=256,
        )
    )

    url = args.url or f"ws://{args.host}:{args.port}"
    stub_proc = None
    if args.bus == "stdio":
        if not args.stub:
            raise SystemExit(
                "opponent trainer does not spawn Godot; attach with --bus ws "
                "(tools/run_opponent.sh) or pass --stub"
            )
        bus = Bus("stdio", spawn=stub_cmd(), actor=actor, persona=args.persona)
    else:
        if args.stub:
            stub_proc = await asyncio.create_subprocess_exec(
                sys.executable,
                str(ROOT / "tools" / "stub_bus.py"),
                "--ws",
                "--host",
                args.host,
                "--port",
                str(args.port),
            )
            await asyncio.sleep(0.15)
        bus = Bus("ws", url=url, actor=actor, persona=args.persona)

    battle_id = uuid.uuid4().hex
    log_dir = Path(args.log_dir) if args.log_dir else DEFAULT_LOG_DIR
    battle_log = BattleLog(log_dir / f"{battle_id}.jsonl", battle_id)
    epoch = 0
    t0 = time.monotonic()

    def log_fn(msg: str):
        log(f"[{time.monotonic() - t0:7.2f}s] [trainer e{epoch} {bus.actor}] {msg}")

    try:
        await bus.start()
        log_fn(f"hello_ok actor={bus.actor} model={model} log={battle_log.path}")
        wait0 = time.monotonic()
        while bus.latest_state is None and time.monotonic() - wait0 < 5:
            await asyncio.sleep(0.05)
        if bus.latest_state is None:
            raise SystemExit("no world snapshot")

        async def do_tick():
            nonlocal epoch
            me = creature(bus.latest_state, bus.actor)
            if me and me.get("state") == "dead":
                log_fn("skip, actor dead")
                return []
            epoch += 1
            log_fn("tick")
            sent = await one_tick(
                bus,
                llm,
                battle_log,
                epoch=epoch,
                model=model,
                prompt=prompt,
                default_skill=default_skill,
                allowed_skills=skill_ids,
            )
            verbs = [p.get("verb") for p in sent]
            log_fn(f"actions {verbs}")
            return sent

        if args.once:
            await do_tick()
            return

        watch = Watch(bus.actor)
        last_tick_at = 0.0
        pending_event = False
        while True:
            state = bus.latest_state
            now = time.monotonic()
            evs = watch.note(state)
            if evs:
                pending_event = True
                log_fn(f"event {evs}")
            gap = now - last_tick_at
            due = gap >= cadence
            event_ready = pending_event and gap >= EVENT_GAP_S
            if due or event_ready:
                pending_event = False
                last_tick_at = now
                await do_tick()
            await asyncio.sleep(0.05)
    finally:
        await llm.aclose()
        await bus.close()
        if stub_proc is not None and stub_proc.returncode is None:
            stub_proc.kill()
            await stub_proc.wait()


def main(argv=None):
    args = parse_args(argv)
    try:
        asyncio.run(run(args))
    except KeyboardInterrupt:
        log("interrupt")


if __name__ == "__main__":
    main()
