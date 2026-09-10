#!/usr/bin/env python3
"""Contract tests against a stub bus. No Godot, no mic."""

from __future__ import annotations

import asyncio
import base64
import json
import os
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from unittest.mock import AsyncMock, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "runtime"))

from asr import Asr, MODEL as ASR_MODEL, URL as ASR_URL
from auth import load_stack_key, service_api_key
from bus import Bus, bind_tool_call
from combo import COMBINE, ComboBook, combo_id_for, parse_combine, resolve_skill_id
from fear import (
    BRAVE,
    WATER_FALLBACK,
    WATER_ID,
    WHIMPER,
    FearGate,
    comfort_follow,
    flinch,
    is_comfort,
    move_approaches_fire,
)
from reach import (
    FIREBALL_WILLING_RANGE_PX,
    TOO_FAR,
    ReachGate,
    cast_is_too_far,
    willing_range_px,
)
from scared import (
    SCARED,
    ChargeGate,
    bark_if_dodge,
    is_dodge_phrase,
    move_leaves_charge_line,
)
from files import FILES, apply_files, parse_files, sandbox_root
from llm import FakeLlm, Llm, MODEL as LLM_MODEL, BASE_URL as LLM_BASE
from loop import parse_args, play_turn
from memory import (
    MATCH_OVER,
    CompanionMemory,
    handle_match_event,
    bond_name,
)
from plan import PLAN_WHEN, PendingPlan, fire_world_event, parse_plan_when
from script import (
    Script,
    compact_world,
    load_personas,
    load_skills,
    persona_ids,
    tools_for_persona,
)
from stack import apply_cli_overrides, load_stack, resolve_voice, set_stack
from trainer import (
    LOG_FIELDS,
    BattleLog,
    instinct_tool_calls,
    load_trainer_prompt,
    one_tick,
    parse_args as parse_trainer_args,
    run as run_trainer,
)
from loop import pid_is_alive, watch_pid_until_dead
from mic import capture_for_vad
from vad import WINDOW as VAD_WINDOW, Vad
from tts import TtsSession, MODEL as TTS_MODEL, URL as TTS_URL
import test_voices


def check(cond, msg):
    if not cond:
        raise AssertionError(msg)


def free_port() -> int:
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


COMBAT_TOOLS = ["move", "stop", "charge", "rest", "cast"]
TOOL_NAMES = COMBAT_TOOLS + ["interact", "plan_when", "combine", "files", "scene"]
OBJECT_KINDS = ("water", "trigger", "hidden")
OBJECT_EVENTS = ("smashed", "revealed", "wet", "triggered")
SENSE_EVENTS = (
    "growl",
    "hidden",
    "fear",
    "boss_charges",
    "boss_under_stalactite",
    "boss_stunned",
    "match_over",
)
CAVE_OBJECT_IDS = ("cover-1", "water-1", "stalactite-1", "hidden-1")


def test_tools_json():
    tools = json.loads((ROOT / "contracts" / "tools.json").read_text(encoding="utf-8"))
    names = [t["function"]["name"] for t in tools]
    check(names == TOOL_NAMES, names)
    for verb in COMBAT_TOOLS:
        check(verb in names, f"tools.json missing {verb}")
    check(names.count("interact") == 1, names)
    check(names.count("plan_when") == 1, names)
    check(names.count("combine") == 1, names)
    check(names.count("files") == 1, names)
    check(names.count("scene") == 1, names)
    for extra in (
        "drink",
        "smash",
        "look",
        "comfort",
        "wait",
        "dodge",
        "wait_for",
        "fuse",
        "learn",
        "craft",
        "remember",
        "recall",
        "bond",
        "memory",
        "grab",
        "enter",
        "leave",
        "file_move",
        "range",
        "scared",
    ):
        check(extra not in names, f"extra verb {extra}")
    by_name = {t["function"]["name"]: t["function"] for t in tools}
    cast = by_name["cast"]
    props = cast["parameters"]["properties"]
    for key in ("skill", "dx", "dy", "tx", "ty", "speed", "damage", "lifetime", "radius", "windup"):
        check(key in props, f"cast params missing {key}")
    desc = cast["description"]
    for skill in (
        "fireball",
        "spark",
        "iron_claw",
        "eagle_strike",
        "tornado",
        "gust",
        "flurry",
        "dash_cut",
        "dart",
        "flame_dash",
        "magma_fall",
        "fire_line",
        "flame_bite",
        "heat_ward",
    ):
        check(skill in desc, f"cast desc missing {skill}")
    check("不需蓄力即可放出" in desc, desc)
    check("立刻 cast fireball" in desc, desc)
    check("太远了" in desc, desc)
    check("不要加 range" in desc, desc)
    interact = by_name["interact"]
    iprops = interact["parameters"]["properties"]
    check("target" in iprops, iprops)
    check("intent" in iprops, iprops)
    check("target" in (interact["parameters"].get("required") or []), interact)
    plan_when = by_name["plan_when"]
    pprops = plan_when["parameters"]["properties"]
    check("event" in pprops, pprops)
    check("actions" in pprops, pprops)
    required = plan_when["parameters"].get("required") or []
    check("event" in required and "actions" in required, required)
    check("不要拆成 wait" in plan_when["description"], plan_when["description"])
    check("好怕" in plan_when["description"], plan_when["description"])
    combine = by_name["combine"]
    cprops = combine["parameters"]["properties"]
    check("a" in cprops and "b" in cprops, cprops)
    required_c = combine["parameters"].get("required") or []
    check("a" in required_c and "b" in required_c, required_c)
    check("火球" in combine["description"] or "fireball" in combine["description"], combine["description"])
    files_fn = by_name["files"]
    fprops = files_fn["parameters"]["properties"]
    check("op" in fprops and "src" in fprops and "dest" in fprops, fprops)
    check("沙盒" in files_fn["description"] or "desktop" in files_fn["description"], files_fn["description"])
    scene_fn = by_name["scene"]
    sprops = scene_fn["parameters"]["properties"]
    check("scene" in sprops, sprops)
    check("desktop" in scene_fn["description"] and "cave" in scene_fn["description"], scene_fn["description"])
    print("ok tools.json")


def test_persona_library():
    personas = load_personas()
    skills = load_skills()
    check(persona_ids() == ["fox", "owl", "weasel"], persona_ids())
    expected = {
        "fox": {
            "name": "火狐",
            "stats": {"hp_max": 100, "mp_max": 50, "move_speed": 200},
            "loc": (False, True),
            "skills": ["fireball", "iron_claw", "spark", "flame_dash", "magma_fall", "fire_line", "flame_bite", "heat_ward"],
        },
        "owl": {
            "name": "猫头鹰",
            "stats": {"hp_max": 70, "mp_max": 60, "move_speed": 150},
            "loc": (True, False),
            "skills": ["eagle_strike", "tornado", "gust"],
        },
        "weasel": {
            "name": "迅貂",
            "stats": {"hp_max": 120, "mp_max": 40, "move_speed": 180},
            "loc": (False, True),
            "skills": ["flurry", "dash_cut", "dart"],
        },
    }
    for pid, spec in expected.items():
        row = personas[pid]
        check(row["id"] == pid, row)
        check(row["name"] == spec["name"], row)
        check(row["stats"] == spec["stats"], row)
        check(row["locomotion"]["fly"] is spec["loc"][0], row)
        check(row["locomotion"]["jump"] is spec["loc"][1], row)
        check(row["skills"] == spec["skills"], row)
        check(row["persona"].strip(), f"{pid} empty persona")
        script = Script(pid)
        check(script.persona_id == pid, script.persona_id)
        check(script.skill_ids == spec["skills"], script.skill_ids)
        check(script.default_skill == spec["skills"][0], script.default_skill)
        src = (ROOT / "runtime" / "script.py").read_text(encoding="utf-8")
        check('PERSONA = """' not in src and "PERSONA = '''" not in src, "hardcoded PERSONA string still present")
        check(row["persona"][:8] in script.system or pid in script.system or spec["name"] in script.system, script.system[:80])
        tools = tools_for_persona(pid)
        names = [t["function"]["name"] for t in tools]
        check(names == TOOL_NAMES, names)
        cast = [t for t in tools if t["function"]["name"] == "cast"][0]["function"]
        desc = cast["description"]
        enum = (cast["parameters"]["properties"].get("skill") or {}).get("enum")
        check(enum == spec["skills"], enum)
        for sid in spec["skills"]:
            check(sid in desc, f"{pid} tools missing {sid}")
        others = set(skills) - set(spec["skills"])
        for sid in others:
            check(sid not in desc, f"{pid} tools leaked {sid}")
            check(sid not in enum, f"{pid} enum leaked {sid}")
    fox = personas["fox"]["stats"]["move_speed"]
    check(fox == 200, fox)
    check(skills["fireball"]["speed"] == 2 * fox, skills["fireball"]["speed"])
    check(skills["fireball"]["speed"] == 400, skills["fireball"]["speed"])
    check(float(skills["fireball"]["min_charge"]) == 0.0, skills["fireball"])
    check(skills["fireball"]["knockback"] == 120, skills["fireball"])
    check(skills["fireball"]["kind"] == "projectile", skills["fireball"])
    check(skills["spark"]["kind"] == "projectile", skills["spark"])
    check(float(skills["spark"]["min_charge"]) == 0.0, skills["spark"])
    check("spark" in personas["fox"]["skills"], personas["fox"]["skills"])
    check("gust" in personas["owl"]["skills"], personas["owl"]["skills"])
    check("dart" in personas["weasel"]["skills"], personas["weasel"]["skills"])
    check(skills["iron_claw"]["kind"] == "melee", skills["iron_claw"])
    check(skills["eagle_strike"]["kind"] == "dash", skills["eagle_strike"])
    check(skills["eagle_strike"]["duration"] == 3.0, skills["eagle_strike"])
    check(skills["eagle_strike"]["speed"] == 200, skills["eagle_strike"])
    check(skills["eagle_strike"]["up_speed"] == 480, skills["eagle_strike"])
    check(skills["tornado"]["kind"] == "projectile", skills["tornado"])
    check(skills["tornado"]["speed"] == 140, skills["tornado"])
    check(float(skills["tornado"]["min_charge"]) == 0.5, skills["tornado"])
    check(skills["gust"]["kind"] == "projectile", skills["gust"])
    check(skills["flurry"]["kind"] == "melee" and skills["flurry"]["hits"] == 3, skills["flurry"])
    check(skills["dash_cut"]["kind"] == "dash", skills["dash_cut"])
    check(skills["dash_cut"]["speed"] == 400, skills["dash_cut"])
    check(skills["dart"]["kind"] == "projectile", skills["dart"])
    args = parse_args(["--persona", "owl", "--stub", "--text", "x", "--no-tts", "--fake-llm"])
    check(args.persona == "owl", args.persona)
    for pid in ("fox", "owl", "weasel"):
        sys_prompt = Script(pid).system
        check("没有玩家指令时保持 idle" in sys_prompt, sys_prompt)
        check("不要自己 move" in sys_prompt and "不要自己 cast" in sys_prompt, sys_prompt)
        check("既要说话，也要调用工具" not in sys_prompt, sys_prompt)
        check("不要长篇自言自语" in sys_prompt, sys_prompt)
        check("plan_when" in sys_prompt, sys_prompt)
        check("boss_charges" in sys_prompt, sys_prompt)
        check("boss_under_stalactite" in sys_prompt, sys_prompt)
        check("boss_stunned" in sys_prompt, sys_prompt)
        check("没有超时" in sys_prompt, sys_prompt)
        check("不要自己 plan_when" in sys_prompt, sys_prompt)
        check("combine" in sys_prompt, sys_prompt)
        check("不要自己 combine" in sys_prompt, sys_prompt)
        check("files" in sys_prompt, sys_prompt)
        check("不要自己 files" in sys_prompt, sys_prompt)
        check("scene" in sys_prompt, sys_prompt)
        check("不要自己 scene" in sys_prompt, sys_prompt)
    fox_prompt = Script("fox").system
    check("别怕" in fox_prompt, fox_prompt)
    check("火盾" in fox_prompt or "火" in fox_prompt, fox_prompt)
    check("绕到水边" in fox_prompt, fox_prompt)
    check("好怕" in fox_prompt, fox_prompt)
    check("太远了" in fox_prompt, fox_prompt)
    owl_prompt = Script("owl").system
    check("别怕" not in owl_prompt, owl_prompt)
    print("ok persona library")


def test_bind():
    facing = [1.0, 0.0]
    cast_aim = bind_tool_call("cast", {"tx": 10, "ty": 20}, 3, "c1", facing)
    check(cast_aim["verb"] == "cast", "cast verb")
    check(cast_aim["skill"] == "fireball", "default skill")
    check(cast_aim["aim"] == {"x": 10, "y": 20}, f"tx/ty -> aim.x/y got {cast_aim['aim']}")
    check(cast_aim["epoch"] == 3, "epoch stamped")

    cast_dir = bind_tool_call("cast", {"dx": 1, "dy": 0, "speed": 500}, 1, "c1", facing)
    check(cast_dir["aim"] == {"dx": 1, "dy": 0}, "dx/dy -> aim")
    check(cast_dir["proj"] == {"speed": 500}, "proj only provided keys")

    cast_face = bind_tool_call("cast", {}, 1, "c1", [0.0, 1.0])
    check(cast_face["aim"] == {"dx": 0.0, "dy": 1.0}, "missing aim -> facing")

    move = bind_tool_call("move", {"x": 640, "y": 200}, 2, "c1", facing)
    check(move["x"] == 640 and move["y"] == 200, "move point")

    stop = bind_tool_call("stop", {}, 2, "c1", facing)
    check(stop == {"verb": "stop", "epoch": 2, "actor": "c1"}, f"stop {stop}")

    charge = bind_tool_call("charge", {"on": True}, 2, "c1", facing)
    check(charge["on"] is True, "charge on")

    rest = bind_tool_call("rest", {"on": False}, 2, "c1", facing)
    check(rest["on"] is False, "rest off")

    interact = bind_tool_call("interact", {"target": "cover-1", "intent": "smash"}, 2, "c1", facing)
    check(interact == {"verb": "interact", "epoch": 2, "actor": "c1", "target": "cover-1", "intent": "smash"}, interact)
    drink = bind_tool_call("interact", {"target": "water-1"}, 2, "c1", facing)
    check(drink == {"verb": "interact", "epoch": 2, "actor": "c1", "target": "water-1"}, drink)
    check(bind_tool_call("interact", {}, 2, "c1", facing) is None, "interact without target dropped")
    check(bind_tool_call("hang_up", {}, 1, "c1", facing) is None, "unknown tool dropped")
    check(bind_tool_call("smash", {"target": "cover-1"}, 2, "c1", facing) is None, "smash is not a verb")
    check(
        bind_tool_call(
            "plan_when",
            {"event": "boss_charges", "actions": [{"name": "move", "dx": 0, "dy": -1}]},
            2,
            "c1",
            facing,
        )
        is None,
        "plan_when is not a wire verb",
    )
    check(
        bind_tool_call(
            "combine",
            {"a": "fireball", "b": "iron_claw", "name": "我的招"},
            2,
            "c1",
            facing,
        )
        is None,
        "combine is not a wire verb",
    )
    check(
        bind_tool_call("files", {"op": "move", "src": "notes.txt", "dest": "outbox"}, 2, "c1", facing)
        is None,
        "files is not a wire verb",
    )
    scene = bind_tool_call("scene", {"scene": "desktop"}, 2, "c1", facing)
    check(scene == {"verb": "scene", "epoch": 2, "actor": "c1", "scene": "desktop"}, scene)
    grab = bind_tool_call(
        "scene",
        {"scene": "desktop", "pose": "grab", "src": "notes.txt", "dest": "outbox/notes.txt"},
        2,
        "c1",
        facing,
    )
    check(grab["pose"] == "grab", grab)
    check(grab["src"] == "notes.txt", grab)
    check(bind_tool_call("scene", {"scene": "moon"}, 2, "c1", facing) is None, "unknown scene")

    dropped = bind_tool_call(
        "cast",
        {"skill": "tornado", "dx": 1, "dy": 0},
        1,
        "c1",
        facing,
        allowed_skills=["fireball", "iron_claw", "spark"],
    )
    check(dropped is None, "unlearned skill should drop")
    kept = bind_tool_call(
        "cast",
        {"skill": "iron_claw", "dx": 1, "dy": 0},
        1,
        "c1",
        facing,
        allowed_skills=["fireball", "iron_claw", "spark"],
        default_skill="fireball",
    )
    check(kept and kept["skill"] == "iron_claw", kept)
    owl_default = bind_tool_call("cast", {"dx": 1, "dy": 0}, 1, "c1", facing, default_skill="eagle_strike")
    check(owl_default["skill"] == "eagle_strike", owl_default)
    sized = bind_tool_call(
        "cast",
        {"dx": 1, "dy": 0, "speed": 1200, "damage": 40, "radius": 24, "windup": 0.4},
        1,
        "c1",
        facing,
    )
    check(sized["proj"] == {"speed": 1200, "damage": 40, "radius": 24, "windup": 0.4}, sized["proj"])
    print("ok bind_tool_call")


def test_compact_world():
    state = {
        "arena": {"w": 1280, "h": 720},
        "entities": [
            {"id": "c1", "type": "creature", "pos": [200.4, 360.1], "vel": [0, 0], "facing": [1, 0],
             "hp": 80, "hp_max": 100, "mp": 35, "mp_max": 50, "state": "idle", "charge": 0, "cd": {"fireball": 0.4}},
            {"id": "e1", "type": "creature", "pos": [980, 360], "vel": [0, 0], "facing": [-1, 0],
             "hp": 100, "hp_max": 100, "mp": 50, "mp_max": 50, "state": "idle", "charge": 0, "cd": {}},
        ],
        "objects": [
            {"id": "water-1", "kind": "water", "pos": [360.0, 540.0], "radius": 48.0, "state": "idle", "visible": True},
            {"id": "hidden-1", "kind": "hidden", "pos": [480.0, 420.0], "state": "hidden", "visible": False},
        ],
    }
    text = compact_world(state, "c1")
    check("YOU id=c1" in text, text)
    check("hp=80/100" in text and "mp=35/50" in text, text)
    check("enemy id=e1" in text, text)
    check("1280x720" in text, text)
    check("object id=water-1 kind=water" in text, text)
    check("scene=cave" in text, text)
    check("hidden-1" not in text, text)
    desk = dict(state)
    desk["scene"] = "desktop"
    check("scene=desktop" in compact_world(desk, "c1"), compact_world(desk, "c1"))
    as_e1 = compact_world(state, "e1")
    check("YOU id=e1" in as_e1, as_e1)
    check("enemy id=c1" in as_e1, as_e1)
    check(compact_world(None, "c1") == "尚无世界快照", "empty state")
    print("ok compact_world")


async def wait_state(bus: Bus, timeout=3.0):
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout:
        if bus.latest_state:
            return bus.latest_state
        await asyncio.sleep(0.05)
    raise AssertionError("no state snapshot")


async def test_ws_handshake_and_turn():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable, str(ROOT / "tools" / "stub_bus.py"), "--ws", "--port", str(port),
        stderr=asyncio.subprocess.PIPE,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    try:
        await bus.start()
        check(bus.hello_ok_payload is not None, "hello_ok")
        check(bus.hello_ok_payload.get("actor") == "c1", bus.hello_ok_payload)
        check(bus.hello_ok_payload.get("protocol") == 1, "protocol")
        check(bus.hello_ok_payload.get("persona") == "fox", bus.hello_ok_payload)
        check("fox" in (bus.hello_ok_payload.get("personas") or []), bus.hello_ok_payload)
        hellos = [m for m in bus.sent if m.get("type") == "hello"]
        check(hellos and hellos[0]["payload"].get("persona") == "fox", hellos)
        state = await wait_state(bus)
        check(state["arena"]["w"] == 1280, state)
        check(isinstance(state.get("objects"), list), state)

        epoch = {"n": 1}

        def epoch_get():
            return epoch["n"]

        logs = []
        text = await play_turn(
            bus, FakeLlm().stream([]), 1, epoch_get, play_pcm=None, use_tts=False, log_fn=logs.append
        )
        check("看招" in text, text)
        await asyncio.sleep(0.2)
        types = [m.get("type") for m in bus.take_inbox()]
        check("hello_ok" in types, types)
        check("state" in types, types)
        check("ack" in types, types)

        out_types = [m.get("type") for m in bus.sent]
        check("hello" in out_types, out_types)
        check("speech" in out_types, out_types)
        actions = [m for m in bus.sent if m.get("type") == "action"]
        verbs = [m["payload"].get("verb") for m in actions]
        check(verbs == ["move", "cast"], f"same-turn verbs {verbs}")
        check(actions[1]["payload"]["skill"] == "fireball", actions[1])
        check(actions[1]["payload"]["aim"] == {"dx": 1.0, "dy": 0.0}, actions[1])
        check(all(m["payload"].get("epoch") == 1 for m in actions), actions)
        speech = [m for m in bus.sent if m.get("type") == "speech"]
        check(speech and "看招" in speech[0]["payload"]["text"], speech)
        print("ok ws handshake + same-turn speech/action")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


async def test_stdio_handshake():
    bus = Bus(
        "stdio",
        spawn=[sys.executable, str(ROOT / "tools" / "stub_bus.py"), "--stdio"],
        actor="c1",
    )
    try:
        await bus.start()
        check(bus.hello_ok_payload.get("actor") == "c1", bus.hello_ok_payload)
        check(bus.hello_ok_payload.get("persona") == "fox", bus.hello_ok_payload)
        state = await wait_state(bus)
        check(isinstance(state.get("objects"), list), state)
        mid = await bus.send_action(bind_tool_call("cast", {"dx": 1, "dy": 0}, 7, "c1", [1, 0]))
        await asyncio.sleep(0.2)
        acks = [m for m in bus.take_inbox() if m.get("type") == "ack" and m.get("id") == mid]
        check(len(acks) == 1, f"acks {acks}")
        check(acks[0]["payload"]["ok"] is True, acks[0])
        check(acks[0]["payload"]["epoch"] == 7, acks[0])
        check(acks[0]["payload"]["verb"] == "cast", acks[0])
        bad = await bus.send_action(
            bind_tool_call("cast", {"skill": "tornado", "dx": 1, "dy": 0}, 8, "c1", [1, 0])
        )
        await asyncio.sleep(0.2)
        nacks = [m for m in bus.take_inbox() if m.get("type") == "ack" and m.get("id") == bad]
        check(len(nacks) == 1, f"nacks {nacks}")
        check(nacks[0]["payload"]["ok"] is False, nacks[0])
        check(nacks[0]["payload"].get("code") == "not_learned", nacks[0])
        iid = await bus.send_action(
            bind_tool_call("interact", {"target": "cover-1", "intent": "smash"}, 9, "c1", [1, 0])
        )
        await asyncio.sleep(0.2)
        iacks = [m for m in bus.take_inbox() if m.get("type") == "ack" and m.get("id") == iid]
        check(len(iacks) == 1, f"interact acks {iacks}")
        check(iacks[0]["payload"]["ok"] is True, iacks[0])
        check(iacks[0]["payload"]["verb"] == "interact", iacks[0])
        print("ok stdio handshake + cast ack")
    finally:
        await bus.close()


async def test_ws_reconnect():
    port = free_port()
    clients = {"n": 0}
    hellos = []

    try:
        from websockets.asyncio.server import serve
    except ImportError:
        from websockets import serve

    async def handler(ws, *rest):
        clients["n"] += 1
        n = clients["n"]
        async for raw in ws:
            msg = json.loads(raw)
            if msg.get("type") == "hello":
                hellos.append(n)
                ok = {
                    "v": 1,
                    "type": "hello_ok",
                    "id": msg["id"],
                    "tick": 1,
                    "t_ms": 0,
                    "payload": {"role": "game", "protocol": 1, "actor": "c1", "tick_hz": 60, "state_hz": 20,
                                "arena": {"w": 1280, "h": 720, "origin": "top_left", "y_down": True, "unit": "px"}},
                }
                await ws.send(json.dumps(ok, separators=(",", ":")))
                if n == 1:
                    await ws.close()
                    return
            elif msg.get("type") == "ping":
                pong = {"v": 1, "type": "pong", "id": msg["id"], "t_ms": 0, "payload": {}}
                await ws.send(json.dumps(pong, separators=(",", ":")))

    async with serve(handler, "127.0.0.1", port):
        bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
        try:
            await bus.start()
            check(bus.hello_ok_payload is not None, "first hello_ok")
            t0 = time.monotonic()
            while time.monotonic() - t0 < 4:
                if clients["n"] >= 2 and bus.hello_ok_payload is not None and bus._hello_ok.is_set():
                    break
                await asyncio.sleep(0.05)
            check(clients["n"] >= 2, f"reconnect clients={clients['n']} hellos={hellos}")
            check(bus._hello_ok.is_set(), "re-bound after reconnect")
            print("ok ws reconnect")
        finally:
            await bus.close()


async def test_stdio_reconnect():
    with tempfile.TemporaryDirectory() as td:
        flag = Path(td) / "crashed"
        bus = Bus(
            "stdio",
            spawn=[
                sys.executable, str(ROOT / "tools" / "stub_bus.py"),
                "--stdio", "--crash-once", str(flag),
            ],
            actor="c1",
        )
        try:
            await bus.start()
            t0 = time.monotonic()
            saw_second = False
            while time.monotonic() - t0 < 5:
                if flag.exists() and bus._hello_ok.is_set() and bus.latest_state:
                    # after crash the first hello_ok is cleared then set again;
                    # latest_state from the second child is enough.
                    hellos = [m for m in bus.take_inbox() if m.get("type") == "hello_ok"]
                    if len(hellos) >= 2:
                        saw_second = True
                        break
                await asyncio.sleep(0.05)
            check(flag.exists(), "crash-once fired")
            check(saw_second, "second hello_ok after stdio respawn")
            print("ok stdio reconnect")
        finally:
            await bus.close()


async def test_stale_epoch_drops_send():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable, str(ROOT / "tools" / "stub_bus.py"), "--ws", "--port", str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    try:
        await bus.start()

        epoch = {"n": 1}

        def epoch_get():
            return epoch["n"]

        async def stale_stream():
            yield "旧指令。"
            epoch["n"] = 2
            yield {"name": "cast", "arguments": {"dx": 1, "dy": 0}}

        await play_turn(bus, stale_stream(), 1, epoch_get, None, False, lambda m: None)
        await asyncio.sleep(0.2)
        stale_actions = [
            m for m in bus.sent
            if m.get("type") == "action" and m["payload"].get("epoch") == 1
        ]
        check(stale_actions == [], f"stale action leaked {stale_actions}")
        print("ok stale epoch drop")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


def test_trainer_args():
    args = parse_trainer_args([])
    check(args.actor == "e1", args.actor)
    check(args.bus == "ws", args.bus)
    args = parse_trainer_args(["--actor", "e1", "--once", "--fake-llm"])
    check(args.actor == "e1" and args.once and args.fake_llm, args)
    prompt = load_trainer_prompt("e1", "fox")
    check("e1" in prompt, prompt)
    check("KO" in prompt or "打到 0" in prompt, prompt)
    check("move" in prompt and "cast" in prompt, prompt)
    check("fireball" in prompt, prompt)
    print("ok trainer args + prompt")


async def test_trainer_e1_tick_jsonl():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="e1", persona="fox")
    try:
        await bus.start()
        check(bus.hello_ok_payload is not None, "hello_ok")
        check(bus.hello_ok_payload.get("actor") == "e1", bus.hello_ok_payload)
        hellos = [m for m in bus.sent if m.get("type") == "hello"]
        check(hellos and hellos[0]["payload"].get("actor") == "e1", hellos)
        state = await wait_state(bus)
        ids = [e.get("id") for e in state.get("entities") or [] if e.get("type") == "creature"]
        check("c1" in ids and "e1" in ids, ids)
        check(ids.count("e1") == 1, ids)
        world = compact_world(state, "e1")
        check("YOU id=e1" in world, world)
        with tempfile.TemporaryDirectory() as td:
            blog = BattleLog(Path(td) / "battle.jsonl", "test-battle")
            sent = await one_tick(
                bus,
                FakeLlm(),
                blog,
                epoch=1,
                model="fake",
                prompt=load_trainer_prompt("e1", "fox"),
                default_skill="fireball",
                allowed_skills=["fireball", "iron_claw", "spark"],
            )
            verbs = [p.get("verb") for p in sent]
            check("move" in verbs or "cast" in verbs, f"verbs {verbs}")
            check(all(p.get("actor") == "e1" for p in sent), sent)
            check("speech" not in [m.get("type") for m in bus.sent], "trainer must stay silent")
            lines = blog.path.read_text(encoding="utf-8").strip().splitlines()
            check(len(lines) == 1, lines)
            rec = json.loads(lines[0])
            for key in LOG_FIELDS:
                check(key in rec, f"missing {key} in {rec.keys()}")
            check(rec["battle_id"] == "test-battle", rec["battle_id"])
            check(rec["model"] == "fake", rec["model"])
            check("YOU id=e1" in rec["messages_tail_or_prompt"], rec["messages_tail_or_prompt"])
            names = [t.get("name") for t in rec["tool_calls"]]
            check("move" in names or "cast" in names, names)
            check("e1" in rec["hp_after"], rec["hp_after"])
            check("api_key" not in rec and "authorization" not in rec, rec)
        print("ok trainer e1 tick + jsonl")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


async def test_trainer_cli_once_stub():
    port = free_port()
    with tempfile.TemporaryDirectory() as td:
        args = parse_trainer_args(
            [
                "--bus",
                "ws",
                "--host",
                "127.0.0.1",
                "--port",
                str(port),
                "--actor",
                "e1",
                "--stub",
                "--fake-llm",
                "--once",
                "--log-dir",
                td,
            ]
        )
        await run_trainer(args)
        files = list(Path(td).glob("*.jsonl"))
        check(len(files) == 1, files)
        rec = json.loads(files[0].read_text(encoding="utf-8").splitlines()[0])
        for key in LOG_FIELDS:
            check(key in rec, key)
        names = [t.get("name") for t in rec.get("tool_calls") or []]
        check("move" in names or "cast" in names, names)
        check(rec.get("actor") == "e1", rec)
        print("ok trainer cli --once stub")


def test_stacks():
    cur = load_stack("current")
    check(cur["name"] == "current", cur["name"])
    check(cur["asr"]["model"] == ASR_MODEL, cur["asr"]["model"])
    check(cur["asr"]["url"] == ASR_URL, cur["asr"]["url"])
    check(cur["llm"]["model"] == LLM_MODEL, cur["llm"]["model"])
    check(cur["llm"]["base_url"] == LLM_BASE, cur["llm"]["base_url"])
    check(cur["llm"]["enable_thinking"] is False, cur["llm"])
    check(cur["tts"]["model"] == TTS_MODEL, cur["tts"]["model"])
    check(cur["tts"]["url"] == TTS_URL, cur["tts"]["url"])
    current_voice = cur["tts"]["voice"]
    check(current_voice, current_voice)
    check(cur["trainer_llm"]["model"] == "dashscope/qwen3.7-flash", cur["trainer_llm"]["model"])
    check(cur["trainer_llm"]["env"] == "VA_OPPONENT_MODEL", cur["trainer_llm"]["env"])
    check(resolve_voice(cur, "fox") == current_voice, resolve_voice(cur, "fox"))
    check(resolve_voice(cur, "owl") == current_voice, resolve_voice(cur, "owl"))
    check(resolve_voice(cur, "weasel") == current_voice, resolve_voice(cur, "weasel"))

    fast = load_stack("fast")
    check(fast["llm"]["model"] == "dashscope/qwen3.7-flash", fast["llm"]["model"])
    check(fast["asr"]["model"] == "volcengine/doubao-asr-sauc-2.0", fast["asr"])
    check(fast["tts"]["model"] == "fish-audio/s2.1-pro", fast["tts"]["model"])
    check(float(fast["vad"]["silence_ms"]) == 480, fast["vad"])
    check(float(cur["vad"]["silence_ms"]) == 480, cur["vad"])
    check(resolve_voice(fast, "fox") == "6e11bc618a194622a80f2cd42f565761", resolve_voice(fast, "fox"))
    check(resolve_voice(fast, "owl") == "a1600a7b5e544805bfc5a71b5be8fc9e", resolve_voice(fast, "owl"))
    check(resolve_voice(fast, "weasel") == "a4820cddb419424eba5b22a2cbed747a", resolve_voice(fast, "weasel"))
    check(
        resolve_voice(fast, "fox", "fox-male") == "1d22153de73c44758463bf4120759c7f",
        resolve_voice(fast, "fox", "fox-male"),
    )
    check(resolve_voice(fast, "fox", "噜妹") == "6e11bc618a194622a80f2cd42f565761", "label lookup")

    set_stack(apply_cli_overrides(cur, persona="fox"))
    asr = Asr()
    check(asr._model == ASR_MODEL, asr._model)
    check(asr._url == ASR_URL, asr._url)
    tts = TtsSession(current_voice)
    check(tts._voice == current_voice, tts._voice)
    check(tts.reference_id == current_voice, tts.reference_id)
    check(tts._url == TTS_URL, tts._url)
    os.environ.setdefault("LITELLM_API_KEY", "test-key")
    llm = Llm(tools=[])
    check(llm._model == LLM_MODEL, llm._model)
    check(llm._enable_thinking is False, llm._enable_thinking)

    set_stack(apply_cli_overrides(fast, persona="owl"))
    asr_f = Asr()
    check(asr_f._model == fast["asr"]["model"], asr_f._model)
    tts_f = TtsSession("a1600a7b5e544805bfc5a71b5be8fc9e")
    check(tts_f._voice == "a1600a7b5e544805bfc5a71b5be8fc9e", tts_f._voice)
    check(tts_f.reference_id == "a1600a7b5e544805bfc5a71b5be8fc9e", tts_f.reference_id)
    llm_f = Llm(tools=[])
    check(llm_f._model == "dashscope/qwen3.7-flash", llm_f._model)

    direct = load_stack("dashscope")
    check(direct["gateway"]["key_env"] == ["DASHSCOPE_API_KEY"], direct["gateway"])
    check(direct["asr"]["provider"] == "dashscope", direct["asr"])
    check(direct["asr"]["model"] == "qwen3-asr-flash-realtime", direct["asr"])
    check(direct["llm"]["model"] == "qwen3.7-flash", direct["llm"])
    check(direct["tts"]["provider"] == "dashscope", direct["tts"])
    check(direct["tts"]["model"] == "qwen3-tts-flash-realtime", direct["tts"])
    check(resolve_voice(direct, "fox") == "Cherry", resolve_voice(direct, "fox"))
    check(
        resolve_voice(direct, "owl", "male") == "Eldric Sage",
        resolve_voice(direct, "owl", "male"),
    )
    with patch.dict(os.environ, {"DASHSCOPE_API_KEY": "test-dashscope-key"}):
        check(load_stack_key(direct) == "test-dashscope-key", "direct stack key")
        check(service_api_key(direct, "asr") == "test-dashscope-key", "direct ASR key")
        asr_d = Asr(direct)
        check(asr_d._provider == "dashscope", asr_d._provider)
        tts_d = TtsSession("Cherry", direct)
        check(tts_d._provider == "dashscope", tts_d._provider)
        check(tts_d._voice == "Cherry", tts_d._voice)
        llm_d = Llm(tools=[], stack=direct)
        check(llm_d._model == "qwen3.7-flash", llm_d._model)
        check(
            str(llm_d._client.base_url)
            == "https://dashscope.aliyuncs.com/compatible-mode/v1/",
            llm_d._client.base_url,
        )
    try:
        parse_args(["--stack", "nope"])
        raise AssertionError("unknown --stack should exit")
    except SystemExit as e:
        check(e.code == 2, e.code)
    args = parse_args(["--stack", "current", "--stub", "--text", "x", "--no-tts", "--fake-llm"])
    check(args.stack == "current", args.stack)
    check(args.stack_cfg["llm"]["model"] == LLM_MODEL, args.stack_cfg["llm"]["model"])
    args_fast = parse_args(["--stack", "fast", "--persona", "weasel", "--llm-model", "dashscope/qwen3.7-flash"])
    check(args_fast.stack_cfg["llm"]["model"] == "dashscope/qwen3.7-flash", args_fast.stack_cfg["llm"])
    check(args_fast.stack_cfg["tts"]["voice"] == "a4820cddb419424eba5b22a2cbed747a", args_fast.stack_cfg["tts"])
    targs = parse_trainer_args(["--stack", "fast", "--fake-llm", "--once"])
    check(targs.stack == "fast", targs.stack)
    check(targs.stack_cfg["trainer_llm"]["model"] == "dashscope/qwen3.7-flash", targs.stack_cfg["trainer_llm"])
    print("ok stacks")


class _FakeWebSocket:
    def __init__(self, incoming):
        self.incoming = list(incoming)
        self.sent = []
        self.closed = False

    async def send(self, message):
        self.sent.append(message)

    async def close(self):
        self.closed = True

    def __aiter__(self):
        return self

    async def __anext__(self):
        if not self.incoming:
            raise StopAsyncIteration
        return self.incoming.pop(0)


async def test_dashscope_realtime_protocols():
    direct = load_stack("dashscope")
    asr_ws = _FakeWebSocket(
        [
            json.dumps({"type": "session.created"}),
            json.dumps({"type": "session.updated"}),
            json.dumps(
                {
                    "type": "conversation.item.input_audio_transcription.text",
                    "text": "你",
                    "stash": "好",
                }
            ),
            json.dumps(
                {
                    "type": "conversation.item.input_audio_transcription.completed",
                    "transcript": "你好",
                }
            ),
            json.dumps({"type": "session.finished"}),
        ]
    )
    pcm = __import__("numpy").array([1, -2, 3], dtype="<i2")
    with patch.dict(os.environ, {"DASHSCOPE_API_KEY": "test-dashscope-key"}), patch(
        "asr.websockets.connect", new_callable=AsyncMock, return_value=asr_ws
    ) as connect:
        asr = Asr(direct)
        await asr.start()
        await asr.feed(pcm)
        text = await asr.finish()
    check(text == "你好", text)
    check(asr_ws.closed, "DashScope ASR websocket not closed")
    url = connect.call_args.args[0]
    headers = connect.call_args.kwargs["additional_headers"]
    check(url.endswith("?model=qwen3-asr-flash-realtime"), url)
    check(headers["Authorization"] == "Bearer test-dashscope-key", headers)
    sent = [json.loads(message) for message in asr_ws.sent]
    check(
        [event["type"] for event in sent]
        == [
            "session.update",
            "input_audio_buffer.append",
            "input_audio_buffer.commit",
            "session.finish",
        ],
        sent,
    )
    check(base64.b64decode(sent[1]["audio"]) == pcm.tobytes(), sent[1])

    raw_audio = b"\x01\x00\xfe\xff"
    tts_ws = _FakeWebSocket(
        [
            json.dumps({"type": "session.created"}),
            json.dumps({"type": "session.updated"}),
            json.dumps(
                {
                    "type": "response.audio.delta",
                    "delta": base64.b64encode(raw_audio).decode("ascii"),
                }
            ),
            json.dumps({"type": "response.audio.done"}),
            json.dumps({"type": "session.finished"}),
        ]
    )
    with patch.dict(os.environ, {"DASHSCOPE_API_KEY": "test-dashscope-key"}), patch(
        "tts.websockets.connect", new_callable=AsyncMock, return_value=tts_ws
    ) as connect:
        tts = TtsSession("Cherry", direct)
        await tts.start()
        await tts.feed("你好")
        await tts.flush()
        await tts.finish()
        chunks = [chunk async for chunk in tts.audio()]
    check(tts_ws.closed, "DashScope TTS websocket not closed")
    check(
        connect.call_args.args[0].endswith("?model=qwen3-tts-flash-realtime"),
        connect.call_args.args[0],
    )
    check(b"".join(chunk.tobytes() for chunk in chunks) == raw_audio, chunks)
    sent = [json.loads(message) for message in tts_ws.sent]
    check(
        [event["type"] for event in sent]
        == [
            "session.update",
            "input_text_buffer.append",
            "input_text_buffer.commit",
            "session.finish",
        ],
        sent,
    )
    check(sent[0]["session"]["voice"] == "Cherry", sent[0])
    print("ok direct DashScope ASR + TTS protocols")


class _Prob:
    def __init__(self, v):
        self._v = v

    def item(self):
        return self._v


class _StubVad:
    def __init__(self, seq):
        self.seq = list(seq)

    def __call__(self, tensor, rate):
        return _Prob(self.seq.pop(0) if self.seq else 0.0)


def test_mic_mute_during_tts():
    import numpy as np

    loud = (np.ones(512) * 12000).astype(np.int16)
    z = capture_for_vad(loud, True)
    check(int(z.sum()) == 0, "TTS playback must zero the capture path")
    raw = capture_for_vad(loud, False)
    check(int(raw[0]) == 12000, raw[0])
    print("ok mic mute during TTS")


def test_vad_pause_and_tts_echo():
    import numpy as np

    # 512 samples @ 16k = 32 ms per window. Old silence_ms=300 ended in ~10 windows.
    start = [0.9] * 6
    pause = [0.1] * 12  # ~384 ms, a comma in a sentence
    v = Vad(model=_StubVad(start + pause), silence_ms=900)
    pcm = np.zeros(VAD_WINDOW, dtype=np.int16)
    events = []
    for _ in range(len(start) + len(pause)):
        events.extend(v.feed(pcm))
    check("speech_start" in events, events)
    check("speech_end" not in events, f"pause ended the turn too early: {events}")

    # Live stacks use 480ms. A 400ms pause must not wait a full 900ms (28 windows).
    from vad import SILENCE_MS as LIVE_SILENCE_MS

    check(LIVE_SILENCE_MS <= 520, LIVE_SILENCE_MS)
    check(LIVE_SILENCE_MS >= 400, LIVE_SILENCE_MS)
    live = Vad(
        model=_StubVad([0.9] * 6 + [0.05] * 40),
        stack={"vad": {"silence_ms": LIVE_SILENCE_MS}},
    )
    live_events = []
    end_at = None
    for i in range(46):
        live_events.extend(live.feed(pcm))
        if "speech_end" in live_events and end_at is None:
            end_at = i + 1
    check("speech_start" in live_events, live_events)
    check(end_at is not None, "tuned VAD never ended the turn")
    # 900ms would be ~28 silent windows after speech. 480ms is ~15.
    check(end_at < 6 + 28, f"still waiting ~900ms: end_at={end_at}")
    check(end_at >= 6 + 12, f"comma-length pause cut the turn: end_at={end_at}")

    # Live player turn: loud TTS into capture is muted to zeros; do not feed VAD while playing.
    v2 = Vad(model=_StubVad([0.9] * 8 + [0.05] * 40), silence_ms=900)
    events2 = []
    for _ in range(8):
        events2.extend(v2.feed((np.ones(VAD_WINDOW) * 20000).astype(np.int16)))
    check("speech_start" in events2, events2)
    for _ in range(20):
        gated = capture_for_vad((np.ones(VAD_WINDOW) * 20000).astype(np.int16), True)
        check(int(gated.sum()) == 0, "echo not muted")
        # loop.py skips vad.feed while playing, so the live turn is not aborted
    check("speech_end" not in events2, events2)
    check(v2._speaking is True, "player turn should still be live")
    print("ok VAD pause + TTS echo gate")


async def test_spoken_fireball_at_zero_charge():
    """Stub 火球术 at charge=0 must still emit a fireball cast, not a silent reject."""
    skills = load_skills()
    check(float(skills["fireball"]["min_charge"]) == 0.0, skills["fireball"])
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    try:
        await bus.start()
        epoch = {"n": 1}

        def epoch_get():
            return epoch["n"]

        logs = []
        text = await play_turn(
            bus,
            _CastOnlyLlm({"n": 0}).stream([]),
            1,
            epoch_get,
            play_pcm=None,
            use_tts=False,
            log_fn=logs.append,
            default_skill="fireball",
            allowed_skills=["fireball", "iron_claw", "spark"],
        )
        check("火球" in text, text)
        actions = [m for m in bus.sent if m.get("type") == "action"]
        casts = [m for m in actions if m["payload"].get("verb") == "cast"]
        check(casts, actions)
        check(casts[0]["payload"].get("skill") == "fireball", casts[0])
        print("ok spoken 火球术 at charge=0 still casts fireball")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


def test_trainer_instinct_incoming_fireball():
    state = {
        "arena": {"w": 1280, "h": 720},
        "entities": [
            {
                "id": "c1",
                "type": "creature",
                "pos": [200.0, 360.0],
                "hp": 100,
                "hp_max": 100,
                "mp": 40,
                "mp_max": 50,
                "state": "idle",
                "cd": {},
            },
            {
                "id": "e1",
                "type": "creature",
                "pos": [980.0, 360.0],
                "hp": 100,
                "hp_max": 100,
                "mp": 50,
                "mp_max": 50,
                "state": "idle",
                "cd": {},
            },
            {
                "id": "p-1",
                "type": "projectile",
                "kind": "fireball",
                "owner": "c1",
                "pos": [500.0, 360.0],
                "vel": [400.0, 0.0],
                "radius": 12.0,
                "ttl": 1.2,
            },
        ],
    }
    calls = instinct_tool_calls(state, "e1", ["fireball", "iron_claw"], "fireball")
    check(calls, "instinct produced nothing")
    names = [c.get("name") for c in calls]
    check("move" in names or "cast" in names, names)
    move = next((c for c in calls if c.get("name") == "move"), None)
    if move:
        args = move.get("arguments") or {}
        dx = float(args.get("dx") or 0)
        check(dx <= 0.2, f"dodge walked into the fireball {args}")
        check("x" not in args or float(args.get("x")) > 40, args)
    print("ok trainer instinct incoming fireball")


def test_trainer_instinct_respects_charge_gate():
    state = {
        "arena": {"w": 1280, "h": 720},
        "entities": [
            {
                "id": "c1",
                "type": "creature",
                "pos": [200.0, 360.0],
                "hp": 100,
                "hp_max": 100,
                "mp": 50,
                "mp_max": 50,
                "state": "idle",
                "charge": 0,
                "cd": {},
            },
            {
                "id": "e1",
                "type": "creature",
                "pos": [980.0, 360.0],
                "hp": 100,
                "hp_max": 100,
                "mp": 50,
                "mp_max": 50,
                "state": "idle",
                "charge": 0,
                "cd": {},
            },
        ],
    }
    calls = instinct_tool_calls(
        state, "e1", ["fireball", "iron_claw", "spark"], "fireball"
    )
    check(calls, "instinct produced nothing at charge=0")
    casts = [c for c in calls if c.get("name") == "cast"]
    for c in casts:
        sk = (c.get("arguments") or {}).get("skill")
        check(sk != "fireball", f"fireball at charge=0 would be insufficient_charge: {c}")
    names = [c.get("name") for c in calls]
    check(
        "charge" in names or any((c.get("arguments") or {}).get("skill") in ("spark", "iron_claw") for c in casts),
        names,
    )
    print("ok trainer instinct charge gate")


def test_watch_pid_exits_and_closes_mic():
    marker = None
    game = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"])
    try:
        with tempfile.TemporaryDirectory() as td:
            marker = Path(td) / "mic_closed"
            src = (
                "import asyncio, sys\n"
                f"sys.path.insert(0, {str(ROOT / 'runtime')!r})\n"
                "from loop import watch_pid_until_dead\n"
                f"marker = {str(marker)!r}\n"
                f"pid = {int(game.pid)}\n"
                "class Mic:\n"
                "    def close(self):\n"
                "        open(marker, 'w', encoding='utf-8').write('closed')\n"
                "async def main():\n"
                "    mic = Mic()\n"
                "    try:\n"
                "        await watch_pid_until_dead(pid, 0.05)\n"
                "    finally:\n"
                "        mic.close()\n"
                "asyncio.run(main())\n"
            )
            ctrl = subprocess.Popen([sys.executable, "-c", src])
            t0 = time.monotonic()
            while time.monotonic() - t0 < 2 and ctrl.poll() is None:
                time.sleep(0.05)
            check(ctrl.poll() is None, "controller exited before game pid died")
            game.terminate()
            try:
                game.wait(timeout=2)
            except subprocess.TimeoutExpired:
                game.kill()
                game.wait(timeout=2)
            try:
                rc = ctrl.wait(timeout=3)
            except subprocess.TimeoutExpired:
                ctrl.kill()
                raise AssertionError("controller did not exit after game pid died")
            check(rc == 0, f"controller rc={rc}")
            check(not pid_is_alive(game.pid), "game pid still alive")
            check(marker.is_file() and marker.read_text() == "closed", "mic not closed")
        print("ok watch-pid exits controller and closes mic")
    finally:
        if game.poll() is None:
            game.kill()
            game.wait(timeout=2)


def test_persona_flag():
    args = parse_args(["--persona", "owl"])
    check(args.persona == "owl", args)
    args = parse_args([])
    check(args.persona == "fox", args)
    print("ok --persona flag")


def _check_envelope(msg, typ):
    check(isinstance(msg, dict), msg)
    check(msg.get("v") == 1, msg)
    check(type(msg.get("v")) is int, "v must be integer 1, not a string or 1.1")
    check(msg.get("type") == typ, msg)
    check(isinstance(msg.get("id"), str) and msg["id"], msg)
    check(isinstance(msg.get("payload"), dict), msg)
    check("t_ms" in msg, msg)


def _check_arena_object(obj):
    check(isinstance(obj, dict), obj)
    check(isinstance(obj.get("id"), str) and obj["id"], obj)
    check(obj.get("kind") in OBJECT_KINDS, obj)
    pos = obj.get("pos")
    check(isinstance(pos, list) and len(pos) == 2, obj)
    check(all(isinstance(x, (int, float)) for x in pos), obj)
    if "radius" in obj:
        check(isinstance(obj["radius"], (int, float)), obj)
    if "visible" in obj:
        check(isinstance(obj["visible"], bool), obj)
    if "state" in obj:
        check(isinstance(obj["state"], str), obj)


def _check_world_event_payload(payload):
    check(payload.get("kind") in ("object_changed", "creature_sense"), payload)
    event = payload.get("event")
    check(isinstance(event, str) and event, payload)
    if payload["kind"] == "object_changed":
        check(event in OBJECT_EVENTS, payload)
        check(isinstance(payload.get("object"), str) and payload["object"], payload)
    else:
        check(event in SENSE_EVENTS, payload)
        check(isinstance(payload.get("actor"), str) and payload["actor"], payload)


def test_v11_protocol_samples():
    proto = (ROOT / "contracts" / "protocol.md").read_text(encoding="utf-8")
    for needle in (
        "objects",
        "world_event",
        "object_changed",
        "creature_sense",
        "interact",
        "v1.1",
        "boss_charges",
        "boss_under_stalactite",
        "boss_stunned",
        "plan_when",
        "combine",
        "data/combos.json",
        "match_over",
        "data/memory.json",
        "scared.py",
        "reach.py",
        "好怕",
        "太远了",
        *CAVE_OBJECT_IDS,
    ):
        check(needle in proto, f"protocol.md missing {needle}")
    check("`v` stays integer `1`" in proto or "integer `1`" in proto, "v bump leaked into spec")

    sample_state = {
        "v": 1,
        "type": "state",
        "id": "g-000840",
        "tick": 840,
        "t_ms": 1756560001400,
        "payload": {
            "dt": 0.0166667,
            "arena": {"w": 1280, "h": 720, "origin": "top_left", "y_down": True, "unit": "px"},
            "entities": [
                {
                    "id": "c1",
                    "type": "creature",
                    "pos": [200.0, 360.0],
                    "vel": [0.0, 0.0],
                    "facing": [1.0, 0.0],
                    "hp": 80.0,
                    "hp_max": 100.0,
                    "mp": 35.0,
                    "mp_max": 50.0,
                    "state": "idle",
                }
            ],
            "objects": [
                {
                    "id": "cover-1",
                    "kind": "trigger",
                    "pos": [480.0, 420.0],
                    "radius": 32.0,
                    "state": "intact",
                    "visible": True,
                },
                {
                    "id": "water-1",
                    "kind": "water",
                    "pos": [360.0, 540.0],
                    "radius": 48.0,
                    "state": "idle",
                    "visible": True,
                },
                {
                    "id": "stalactite-1",
                    "kind": "trigger",
                    "pos": [880.0, 96.0],
                    "radius": 40.0,
                    "state": "idle",
                    "visible": True,
                },
                {
                    "id": "hidden-1",
                    "kind": "hidden",
                    "pos": [480.0, 420.0],
                    "radius": 12.0,
                    "state": "hidden",
                    "visible": False,
                },
            ],
        },
    }
    _check_envelope(sample_state, "state")
    objs = sample_state["payload"]["objects"]
    check(len(objs) == 4, objs)
    seen = {o["id"]: o for o in objs}
    check(set(seen) == set(CAVE_OBJECT_IDS), seen)
    check(seen["cover-1"]["kind"] == "trigger", seen["cover-1"])
    check(seen["water-1"]["kind"] == "water", seen["water-1"])
    check(seen["stalactite-1"]["kind"] == "trigger", seen["stalactite-1"])
    check(seen["hidden-1"]["kind"] == "hidden", seen["hidden-1"])
    check(seen["hidden-1"]["visible"] is False, seen["hidden-1"])
    for o in objs:
        _check_arena_object(o)

    empty = json.loads(json.dumps(sample_state))
    empty["payload"]["objects"] = []
    _check_envelope(empty, "state")
    check(empty["payload"]["objects"] == [], empty)

    events = [
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000901",
            "tick": 2400,
            "t_ms": 1756560004000,
            "payload": {
                "kind": "object_changed",
                "event": "smashed",
                "object": "cover-1",
                "pos": [480.0, 420.0],
            },
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000902",
            "tick": 2412,
            "t_ms": 1756560004020,
            "payload": {
                "kind": "creature_sense",
                "event": "growl",
                "actor": "c1",
                "source": "e1",
            },
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000903",
            "tick": 2500,
            "t_ms": 1756560005000,
            "payload": {"kind": "object_changed", "event": "revealed", "object": "hidden-1"},
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000904",
            "tick": 2510,
            "t_ms": 1756560005100,
            "payload": {"kind": "object_changed", "event": "wet", "object": "water-1"},
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000905",
            "tick": 2520,
            "t_ms": 1756560005200,
            "payload": {
                "kind": "object_changed",
                "event": "triggered",
                "object": "stalactite-1",
            },
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000906",
            "tick": 2600,
            "t_ms": 1756560006000,
            "payload": {"kind": "creature_sense", "event": "boss_charges", "actor": "e1"},
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000907",
            "tick": 2610,
            "t_ms": 1756560006100,
            "payload": {
                "kind": "creature_sense",
                "event": "boss_under_stalactite",
                "actor": "e1",
                "object": "stalactite-1",
            },
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000908",
            "tick": 2620,
            "t_ms": 1756560006200,
            "payload": {"kind": "creature_sense", "event": "boss_stunned", "actor": "e1"},
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000909",
            "tick": 2630,
            "t_ms": 1756560006300,
            "payload": {"kind": "creature_sense", "event": "fear", "actor": "c1", "source": "p-42"},
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000910",
            "tick": 2640,
            "t_ms": 1756560006400,
            "payload": {
                "kind": "creature_sense",
                "event": "hidden",
                "actor": "c1",
                "object": "hidden-1",
            },
        },
        {
            "v": 1,
            "type": "world_event",
            "id": "g-000911",
            "tick": 2700,
            "t_ms": 1756560007000,
            "payload": {
                "kind": "creature_sense",
                "event": "match_over",
                "actor": "e1",
                "source": "c1",
            },
        },
    ]
    for ev in events:
        roundtrip = json.loads(json.dumps(ev))
        _check_envelope(roundtrip, "world_event")
        _check_world_event_payload(roundtrip["payload"])

    bad_v = dict(events[0])
    bad_v["v"] = "1.1"
    try:
        _check_envelope(bad_v, "world_event")
    except AssertionError:
        pass
    else:
        raise AssertionError("string v=1.1 should not parse as integer 1")

    action = {
        "v": 1,
        "type": "action",
        "id": "c-000014",
        "t_ms": 1756560002100,
        "payload": {"verb": "interact", "epoch": 3, "actor": "c1", "target": "cover-1", "intent": "smash"},
    }
    _check_envelope(action, "action")
    check(action["payload"]["verb"] == "interact", action)
    check(action["payload"]["target"] == "cover-1", action)
    scene_action = {
        "v": 1,
        "type": "action",
        "id": "c-000016",
        "t_ms": 1756560002200,
        "payload": {"verb": "scene", "epoch": 4, "actor": "c1", "scene": "desktop", "pose": "grab"},
    }
    _check_envelope(scene_action, "action")
    check(scene_action["payload"]["verb"] == "scene", scene_action)
    check(scene_action["payload"]["scene"] == "desktop", scene_action)
    print("ok v1.1 protocol samples")


def test_plan_when_parse_and_slot():
    dodge = parse_plan_when(
        {
            "event": "boss_charges",
            "actions": [{"name": "move", "dx": 0.0, "dy": -1.0}],
        }
    )
    check(dodge and dodge["event"] == "boss_charges", dodge)
    check(dodge["actions"][0]["name"] == "move", dodge)
    check(dodge["actions"][0]["arguments"]["dy"] == -1.0, dodge)

    nested = parse_plan_when(
        {
            "event": "boss_charges",
            "actions": [{"name": "move", "arguments": {"dx": 1.0, "dy": 0.0}}],
        }
    )
    check(nested["actions"][0]["arguments"]["dx"] == 1.0, nested)

    smash = parse_plan_when(
        {
            "event": "boss_under_stalactite",
            "kind": "creature_sense",
            "actions": [{"name": "interact", "target": "stalactite-1", "intent": "smash"}],
        }
    )
    check(smash["event"] == "boss_under_stalactite", smash)
    check(smash["kind"] == "creature_sense", smash)
    check(smash["actions"][0]["arguments"]["target"] == "stalactite-1", smash)

    stunned = parse_plan_when(
        {
            "event": "boss_stunned",
            "actions": [{"name": "cast", "skill": "spark", "dx": 1, "dy": 0}],
        }
    )
    check(stunned and stunned["event"] == "boss_stunned", stunned)

    check(parse_plan_when({"event": "boss_charges"}) is None, "actions required")
    check(parse_plan_when({"actions": [{"name": "move", "dx": 1}]}) is None, "event required")
    check(parse_plan_when({"event": "boss_charges", "actions": [{"name": "wait"}]}) is None, "wait is not an action")

    plan = PendingPlan()
    armed = plan.arm_from_tool(
        {"event": "boss_charges", "actions": [{"name": "move", "dx": 0, "dy": -1}]},
        epoch=3,
    )
    check(armed and plan.slot["epoch"] == 3, plan.slot)
    check(plan.take_if_match({"kind": "creature_sense", "event": "growl"}) is None, "unmatched keeps slot")
    check(plan.slot is not None, "slot still armed")
    taken = plan.take_if_match({"kind": "creature_sense", "event": "boss_charges", "actor": "e1"})
    check(taken and taken["event"] == "boss_charges", taken)
    check(plan.slot is None, "one-shot")
    check(plan.take_if_match({"event": "boss_charges"}) is None, "already spent")

    plan.arm_from_tool(
        {"event": "boss_charges", "actions": [{"name": "move", "dx": 0, "dy": -1}]},
        epoch=1,
    )
    plan.arm_from_tool(
        {
            "event": "boss_stunned",
            "actions": [{"name": "interact", "target": "stalactite-1", "intent": "smash"}],
        },
        epoch=2,
    )
    check(plan.slot["event"] == "boss_stunned", plan.slot)
    check(plan.take_if_match({"event": "boss_charges"}) is None, "replaced plan ignores old event")
    check(plan.slot["event"] == "boss_stunned", plan.slot)

    plan.replace_on_player_order()
    check(plan.slot is None, "new player order clears")
    print("ok plan_when parse + slot")


class _PlanWhenLlm:
    def __init__(self):
        self.calls = 0

    async def stream(self, messages):
        self.calls += 1
        yield "好，等它冲过来我再闪。"
        yield {
            "name": PLAN_WHEN,
            "arguments": {
                "event": "boss_charges",
                "actions": [{"name": "move", "dx": 0.0, "dy": -1.0}],
            },
        }

    async def aclose(self):
        return


class _CastOnlyLlm:
    def __init__(self, counter):
        self.counter = counter

    async def stream(self, messages):
        self.counter["n"] += 1
        yield "火球！"
        yield {"name": "cast", "arguments": {"skill": "fireball", "dx": 1.0, "dy": 0.0}}

    async def aclose(self):
        return


def _world_event(event, kind="creature_sense"):
    return {
        "v": 1,
        "type": "world_event",
        "id": "g-plan-1",
        "tick": 2400,
        "t_ms": 0,
        "payload": {"kind": kind, "event": event, "actor": "e1"},
    }


def _action_verbs(bus: Bus):
    return [m["payload"].get("verb") for m in bus.sent if m.get("type") == "action"]


async def test_plan_when_fires_without_second_llm():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    plan = PendingPlan()
    llm = _PlanWhenLlm()
    epoch = {"n": 1}

    def epoch_get():
        return epoch["n"]

    async def on_world_event(payload):
        return await fire_world_event(
            bus, plan, payload, epoch_get(), default_skill="fireball"
        )

    bus.on_world_event = on_world_event
    try:
        await bus.start()
        logs = []
        text = await play_turn(
            bus,
            llm.stream([]),
            1,
            epoch_get,
            None,
            False,
            logs.append,
            plan=plan,
        )
        check("闪" in text or "好" in text, text)
        check(llm.calls == 1, llm.calls)
        check(plan.slot is not None, plan.slot)
        check(plan.slot["event"] == "boss_charges", plan.slot)
        check(plan.slot["actions"][0]["name"] == "move", plan.slot)
        check("plan_when" not in _action_verbs(bus), _action_verbs(bus))
        check(any("plan_when event=boss_charges" in m for m in logs), logs)

        before = [m for m in bus.sent if m.get("type") == "action"]
        bus._dispatch(_world_event("boss_stunned"))
        await asyncio.sleep(0.1)
        check(plan.slot is not None, "unmatched event must keep the slot")
        check(len([m for m in bus.sent if m.get("type") == "action"]) == len(before), "no fire yet")

        bus._dispatch(_world_event("boss_charges"))
        await asyncio.sleep(0.15)
        check(plan.slot is None, "matching event spends the slot")
        check(llm.calls == 1, f"second LLM call on trigger: {llm.calls}")
        moves = [
            m
            for m in bus.sent
            if m.get("type") == "action" and m["payload"].get("verb") == "move"
        ]
        check(len(moves) == 1, moves)
        check(moves[0]["payload"].get("dy") == -1.0, moves[0])
        check(moves[0]["payload"].get("epoch") == 1, moves[0])
        check("plan_when" not in _action_verbs(bus), _action_verbs(bus))

        after = len(moves)
        bus._dispatch(_world_event("boss_charges"))
        await asyncio.sleep(0.1)
        moves2 = [
            m
            for m in bus.sent
            if m.get("type") == "action" and m["payload"].get("verb") == "move"
        ]
        check(len(moves2) == after, "one-shot must not re-fire")
        print("ok plan_when maps + fires dodge without second LLM")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


async def test_plan_when_survives_later_epoch():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    plan = PendingPlan()
    llm = _PlanWhenLlm()
    epoch = {"n": 3}

    def epoch_get():
        return epoch["n"]

    async def on_world_event(payload):
        return await fire_world_event(
            bus, plan, payload, epoch_get(), default_skill="fireball"
        )

    bus.on_world_event = on_world_event
    try:
        await bus.start()
        await play_turn(
            bus, llm.stream([]), 3, epoch_get, None, False, lambda m: None, plan=plan
        )
        check(llm.calls == 1, llm.calls)
        check(plan.slot and plan.slot["event"] == "boss_charges", plan.slot)
        check(plan.slot["epoch"] == 3, plan.slot)

        epoch["n"] = 4
        bus._dispatch(_world_event("boss_charges"))
        await asyncio.sleep(0.15)
        check(plan.slot is None, "matching event spends the slot after epoch bump")
        check(llm.calls == 1, f"second LLM call on trigger: {llm.calls}")
        moves = [
            m
            for m in bus.sent
            if m.get("type") == "action" and m["payload"].get("verb") == "move"
        ]
        check(len(moves) == 1, moves)
        check(moves[0]["payload"].get("dy") == -1.0, moves[0])
        print("ok plan_when fires after later epoch bump")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


async def test_plan_when_replaced_by_new_player_order():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    plan = PendingPlan()
    llm = _PlanWhenLlm()
    calls = {"n": 0}
    epoch = {"n": 1}

    def epoch_get():
        return epoch["n"]

    async def on_world_event(payload):
        return await fire_world_event(
            bus, plan, payload, epoch_get(), default_skill="fireball"
        )

    bus.on_world_event = on_world_event
    try:
        await bus.start()
        await play_turn(
            bus, llm.stream([]), 1, epoch_get, None, False, lambda m: None, plan=plan
        )
        check(plan.slot and plan.slot["event"] == "boss_charges", plan.slot)

        epoch["n"] = 2
        dropped = plan.replace_on_player_order()
        check(dropped and dropped["event"] == "boss_charges", dropped)
        await play_turn(
            bus,
            _CastOnlyLlm(calls).stream([]),
            2,
            epoch_get,
            None,
            False,
            lambda m: None,
            plan=plan,
        )
        check(plan.slot is None, "new order did not re-arm plan_when")
        check(calls["n"] == 1, calls)
        check("cast" in _action_verbs(bus), _action_verbs(bus))
        n_move = _action_verbs(bus).count("move")

        bus._dispatch(_world_event("boss_charges"))
        await asyncio.sleep(0.15)
        check(_action_verbs(bus).count("move") == n_move, "cleared plan must not dodge")
        check(llm.calls == 1, llm.calls)
        print("ok new player order replaces pending plan_when")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


def test_combine_parse_and_persist():
    catalog = load_skills()
    kit = ["fireball", "iron_claw", "spark"]
    parsed = parse_combine({"a": "fireball", "b": "iron_claw", "name": "我的招"})
    check(parsed == {"a": "fireball", "b": "iron_claw", "name": "我的招"}, parsed)
    nested = parse_combine({"skill_a": "火球术", "skill_b": "铁抓"})
    check(nested["a"] == "火球术" and nested["b"] == "铁抓", nested)
    check(parse_combine({"a": "fireball"}) is None, "b required")
    check(resolve_skill_id("火球术", catalog, kit) == "fireball", "cn name")
    check(resolve_skill_id("铁抓", catalog, kit) == "iron_claw", "cn short")
    check(resolve_skill_id("tornado", catalog, kit) is None, "unlearned")
    check(combo_id_for("fireball", "iron_claw") == "combo_fireball_iron_claw", "stable id")

    with tempfile.TemporaryDirectory() as td:
        path = Path(td) / "combos.json"
        book = ComboBook(path)
        row = book.learn_from_tool(
            {"a": "火球术", "b": "铁抓", "name": "我的招"},
            persona="fox",
            kit=kit,
            catalog=catalog,
        )
        check(row is not None, "learn fireball+iron_claw")
        sid = row["id"]
        check(sid == "combo_fireball_iron_claw", sid)
        check(sid in book.catalog(), book.catalog().keys())
        check(row["steps"] == ["fireball", "iron_claw"], row)
        check(row["kind"] == "sequence", row)
        check(row["name"] == "我的招", row)
        check(float(row["damage"]) == 32, row)
        check(book.expand(sid, kit=kit + [sid]) == ["fireball", "iron_claw"], book.expand(sid))
        check(book.expand("fireball") == ["fireball"], "passthrough")
        check(path.is_file(), path)
        kit2 = list(kit)
        script = Script("fox")
        script.apply_combos(book)
        check(sid in script.skill_ids, script.skill_ids)
        tools = tools_for_persona("fox", extra_skills=script.skill_ids, extra_catalog=script.extra_catalog)
        cast = [t for t in tools if t["function"]["name"] == "cast"][0]["function"]
        enum = (cast["parameters"]["properties"].get("skill") or {}).get("enum")
        check(sid in enum, enum)

        restarted = ComboBook(path)
        check(sid in restarted.rows, restarted.rows)
        check(restarted.rows[sid]["steps"] == ["fireball", "iron_claw"], restarted.rows[sid])
        check(restarted.rows[sid]["name"] == "我的招", restarted.rows[sid])

        denied = book.learn_from_tool(
            {"a": "tornado", "b": "gust"},
            persona="fox",
            kit=kit,
            catalog=catalog,
        )
        check(denied is None, "cannot combine unlearned skills")
        same = book.learn_from_tool(
            {"a": "fireball", "b": "fireball"},
            persona="fox",
            kit=kit,
            catalog=catalog,
        )
        check(same is None, "reject identical pair")
        check(kit2 == kit, "learn must not mutate caller kit")
    print("ok combine parse + persist")


def test_files_parse_and_move():
    listed = parse_files({"op": "list"})
    check(listed == {"op": "list"}, listed)
    moved = parse_files({"src": "notes.txt", "dest": "outbox"})
    check(moved == {"op": "move", "src": "notes.txt", "dest": "outbox"}, moved)
    grab = parse_files({"op": "grab", "src": "notes.txt"})
    check(grab and grab["op"] == "move" and grab["dest"] == "outbox", grab)
    check(parse_files({"op": "move"}) is None, "move needs src")
    check(parse_files({"op": "explode"}) is None, "unknown op")

    with tempfile.TemporaryDirectory() as td:
        root = Path(td)
        (root / "notes.txt").write_text("hello\n", encoding="utf-8")
        (root / "outbox").mkdir()
        os.environ["VA_DESKTOP_SANDBOX"] = str(root)
        try:
            check(sandbox_root() == root.resolve(), sandbox_root())
            listed = apply_files({"op": "list"})
            check(listed["ok"] is True, listed)
            check("notes.txt" in listed["files"], listed)
            result = apply_files({"op": "move", "src": "notes.txt", "dest": "outbox"})
            check(result["ok"] is True, result)
            check(result["src"] == "notes.txt", result)
            check(result["dest"] == "outbox/notes.txt", result)
            check(not (root / "notes.txt").exists(), "src still there")
            check((root / "outbox" / "notes.txt").read_text(encoding="utf-8") == "hello\n", "dest missing")

            escaped = apply_files({"op": "move", "src": "../secret.txt", "dest": "outbox"})
            check(escaped["ok"] is False, escaped)

            named_src = Path(td) / "named.txt"
            named_src.write_text("named\n", encoding="utf-8")
            named = apply_files({"op": "move", "src": str(named_src), "dest": "outbox"})
            check(named["ok"] is True, named)
            check((root / "outbox" / "named.txt").is_file(), named)

            outside = Path(td) / "elsewhere"
            outside.mkdir()
            (root / "outbox" / "named.txt").write_text("named\n", encoding="utf-8")
            to_named = apply_files(
                {"op": "move", "src": "outbox/named.txt", "dest": str(outside / "named.txt")}
            )
            check(to_named["ok"] is True, to_named)
            check((outside / "named.txt").read_text(encoding="utf-8") == "named\n", to_named)
        finally:
            os.environ.pop("VA_DESKTOP_SANDBOX", None)
    print("ok files parse + sandbox move")


class _CombineLlm:
    async def stream(self, messages):
        yield "好，这招算你的了。"
        yield {
            "name": COMBINE,
            "arguments": {"a": "fireball", "b": "iron_claw", "name": "我的招"},
        }

    async def aclose(self):
        return


class _CastComboLlm:
    async def stream(self, messages):
        yield "看我的招！"
        yield {
            "name": "cast",
            "arguments": {"skill": "combo_fireball_iron_claw", "dx": 1.0, "dy": 0.0},
        }

    async def aclose(self):
        return


async def test_combine_then_cast_sequence():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    with tempfile.TemporaryDirectory() as td:
        path = Path(td) / "combos.json"
        book = ComboBook(path)
        kit = ["fireball", "iron_claw", "spark"]
        learned = []

        def on_learn(row):
            learned.append(row["id"])
            if row["id"] not in kit:
                kit.append(row["id"])

        epoch = {"n": 1}

        def epoch_get():
            return epoch["n"]

        try:
            await bus.start()
            logs = []
            text = await play_turn(
                bus,
                _CombineLlm().stream([]),
                1,
                epoch_get,
                None,
                False,
                logs.append,
                allowed_skills=kit,
                combos=book,
                persona="fox",
                on_learn=on_learn,
                catalog=load_skills(),
            )
            check("招" in text, text)
            check(COMBINE not in _action_verbs(bus), _action_verbs(bus))
            check("combo_fireball_iron_claw" in kit, kit)
            check(learned == ["combo_fireball_iron_claw"], learned)
            check(any("combine combo_fireball_iron_claw" in m for m in logs), logs)
            check(book.get("combo_fireball_iron_claw")["steps"] == ["fireball", "iron_claw"], book.rows)

            restarted = ComboBook(path)
            epoch["n"] = 2
            n_cast = len(
                [
                    m
                    for m in bus.sent
                    if m.get("type") == "action" and m["payload"].get("verb") == "cast"
                ]
            )
            await play_turn(
                bus,
                _CastComboLlm().stream([]),
                2,
                epoch_get,
                None,
                False,
                logs.append,
                allowed_skills=kit,
                combos=restarted,
                persona="fox",
                catalog=load_skills(),
            )
            casts = [
                m["payload"].get("skill")
                for m in bus.sent
                if m.get("type") == "action" and m["payload"].get("verb") == "cast"
            ]
            check(len(casts) == n_cast + 2, casts)
            check(casts[-2:] == ["fireball", "iron_claw"], casts)
            check("combo_fireball_iron_claw" not in casts, casts)
            check(any("combo combo_fireball_iron_claw -> fireball+iron_claw" in m for m in logs), logs)
            await asyncio.sleep(0.2)
            acks = [m for m in bus.take_inbox() if m.get("type") == "ack"]
            cast_acks = [m for m in acks if m.get("payload", {}).get("verb") == "cast"]
            check(len(cast_acks) >= 2, acks)
            check(all(m["payload"].get("ok") is True for m in cast_acks), cast_acks)
            print("ok combine then cast sequence (survives reload)")
        finally:
            await bus.close()
            stub.kill()
            await stub.wait()


def _fear_geo():
    return {
        "arena": {"w": 1280, "h": 720},
        "entities": [
            {
                "id": "c1",
                "type": "creature",
                "pos": [200.0, 360.0],
                "vel": [0.0, 0.0],
                "facing": [1.0, 0.0],
                "hp": 80,
                "hp_max": 100,
                "mp": 35,
                "mp_max": 50,
                "state": "idle",
                "persona": "fox",
            },
            {
                "id": "e1",
                "type": "creature",
                "pos": [980.0, 360.0],
                "vel": [0.0, 0.0],
                "facing": [-1.0, 0.0],
                "hp": 400,
                "hp_max": 400,
                "mp": 0,
                "mp_max": 0,
                "state": "idle",
                "phase": "idle",
            },
        ],
        "objects": [
            {
                "id": WATER_ID,
                "kind": "water",
                "pos": [360.0, 540.0],
                "radius": 48.0,
                "state": "idle",
                "visible": True,
            }
        ],
    }


def _fight_state(*, c1_hp=80.0, e1_hp=0.0, c1_state="idle", e1_state="dead"):
    return {
        "arena": {"w": 1280, "h": 720},
        "entities": [
            {
                "id": "c1",
                "type": "creature",
                "hp": c1_hp,
                "hp_max": 100,
                "state": c1_state,
            },
            {
                "id": "e1",
                "type": "creature",
                "hp": e1_hp,
                "hp_max": 400,
                "state": e1_state,
            },
        ],
    }


def _move_payloads(bus: Bus):
    return [
        m["payload"]
        for m in bus.sent
        if m.get("type") == "action" and (m.get("payload") or {}).get("verb") == "move"
    ]


def test_fear_gate():
    check(is_comfort("别怕"), "别怕")
    check(is_comfort("没事，跟着我"), "没事")
    check(is_comfort("我们绕到水边"), "绕到水边")
    check(not is_comfort("冲上去打它"), "attack is not comfort")
    check(not is_comfort(""), "empty")

    fox = FearGate("fox")
    owl = FearGate("owl")
    cue = {"kind": "creature_sense", "event": "fear", "actor": "c1", "source": "e1"}
    check(fox.observe_world_event(cue) is True, "fox arms on fear")
    check(fox.afraid is True, fox.afraid)
    check(fox.observe_world_event(cue) is False, "rising edge")
    check(owl.observe_world_event(cue) is False, "owl ignores fear")
    check(owl.afraid is False, owl.afraid)

    shield = FearGate("fox")
    check(
        shield.observe_world_event({"kind": "creature_sense", "event": "boss_shield", "actor": "e1"}) is True,
        "boss_shield arms",
    )
    check(shield.afraid is True, shield.afraid)
    check(
        FearGate("fox").observe_world_event({"kind": "creature_sense", "event": "boss_charges", "actor": "e1"}) is False,
        "boss_charges is not fear",
    )

    geo = _fear_geo()
    phased = FearGate("fox")
    geo["entities"][1]["phase"] = "shield"
    check(phased.observe_state(geo) is True, "state phase arms")
    check(phased.afraid is True, phased.afraid)
    check(phased.observe_state(geo) is False, "state rising edge")
    phased.clear()
    check(phased.afraid is False, phased.afraid)
    lit = _fear_geo()
    lit["entities"][1]["show_shield"] = True
    del lit["entities"][1]["phase"]
    check(phased.observe_state(lit) is True, "show_shield arms")

    geo = _fear_geo()
    check(move_approaches_fire({"dx": 1.0, "dy": 0.0}, geo, "c1"), "dx toward e1")
    check(not move_approaches_fire({"dx": -1.0, "dy": 0.0}, geo, "c1"), "dx away")
    check(move_approaches_fire({"x": 900.0, "y": 360.0}, geo, "c1"), "point toward e1")
    gate = FearGate("fox")
    gate.afraid = True
    fwd = bind_tool_call("move", {"dx": 1.0, "dy": 0.0}, 1, "c1", [1.0, 0.0])
    check(gate.filter_action(fwd, geo) is None, "drop forward move")
    back = bind_tool_call("move", {"dx": -1.0, "dy": 0.0}, 1, "c1", [1.0, 0.0])
    check(gate.filter_action(back, geo) == back, "allow pullback")
    cast = bind_tool_call("cast", {"skill": "spark", "dx": 1.0, "dy": 0.0}, 1, "c1", [1.0, 0.0])
    check(gate.filter_action(cast, geo) == cast, "cast still allowed")
    print("ok fear gate")


async def test_kitsu_fire_fear_and_comfort():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1", persona="fox")
    fear = FearGate("fox")
    epoch = {"n": 1}

    def epoch_get():
        return epoch["n"]

    async def on_world_event(payload):
        if fear.observe_world_event(payload):
            await flinch(bus, fear, epoch_get())

    async def on_state(payload):
        if fear.observe_state(payload):
            await flinch(bus, fear, epoch_get())

    bus.on_world_event = on_world_event
    bus.on_state = on_state
    try:
        await bus.start()
        await wait_state(bus)
        geo = bus.latest_state or _fear_geo()
        bus._dispatch(
            {
                "v": 1,
                "type": "world_event",
                "id": "g-fear-1",
                "tick": 2400,
                "t_ms": 0,
                "payload": {
                    "kind": "creature_sense",
                    "event": "fear",
                    "actor": "c1",
                    "source": "e1",
                },
            }
        )
        await asyncio.sleep(0.2)
        check(fear.afraid is True, "fear event must arm the persona flag")
        moves = _move_payloads(bus)
        check(len(moves) >= 1, moves)
        check(
            not any(move_approaches_fire(p, geo, p.get("actor") or "c1") for p in moves),
            moves,
        )
        last = moves[-1]
        check(float(last.get("dx") or 0) < 0 or float(last.get("x") or 200) < 200.0, last)
        speeches = [m["payload"].get("text") for m in bus.sent if m.get("type") == "speech"]
        check(any(WHIMPER in (t or "") for t in speeches), speeches)

        n_move = len(_move_payloads(bus))
        logs = []
        await play_turn(
            bus,
            FakeLlm().stream([]),
            1,
            epoch_get,
            None,
            False,
            logs.append,
            fear=fear,
        )
        check(fear.afraid is True, "LLM turn must not clear fear")
        extra = _move_payloads(bus)[n_move:]
        check(
            not any(move_approaches_fire(p, geo, p.get("actor") or "c1") for p in extra),
            extra,
        )
        check(any("fear blocked forward move" in m for m in logs), logs)
        check("cast" in _action_verbs(bus), _action_verbs(bus))

        epoch["n"] = 2
        bus.latest_state = _fear_geo()
        sent = await comfort_follow(bus, fear, 2)
        check(fear.afraid is False, fear.afraid)
        check(sent and sent[0].get("verb") == "move", sent)
        check(sent[0].get("x") == WATER_FALLBACK[0], sent[0])
        check(sent[0].get("y") == WATER_FALLBACK[1], sent[0])
        speeches = [m["payload"].get("text") for m in bus.sent if m.get("type") == "speech"]
        check(any(BRAVE in (t or "") for t in speeches), speeches)
        print("ok kitsu fire-fear blocks forward + comfort walks to water-1")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


def _speech_texts(bus: Bus):
    return [m["payload"].get("text") for m in bus.sent if m.get("type") == "speech"]


def test_charge_scared_gate():
    check(is_dodge_phrase("躲开"), "躲开")
    check(is_dodge_phrase("等它冲过来你就闪开"), "闪开")
    check(is_dodge_phrase("dodge left"), "dodge")
    check(not is_dodge_phrase("冲上去打它"), "attack is not dodge")
    check(not is_dodge_phrase(""), "empty")

    geo = _fear_geo()
    check(move_leaves_charge_line({"dx": 0.0, "dy": -1.0}, geo, "c1"), "sidestep off lane")
    check(move_leaves_charge_line({"dx": 0.0, "dy": 1.0}, geo, "c1"), "south sidestep")
    check(not move_leaves_charge_line({"dx": 1.0, "dy": 0.0}, geo, "c1"), "along lane toward e1")
    check(not move_leaves_charge_line({"dx": -1.0, "dy": 0.0}, geo, "c1"), "along lane away")

    fox = ChargeGate("fox")
    owl = ChargeGate("owl")
    cue = {"kind": "creature_sense", "event": "boss_charges", "actor": "e1"}
    check(fox.observe_world_event(cue) is True, "fox arms on boss_charges")
    check(fox.charging is True, fox.charging)
    check(fox.observe_world_event(cue) is True, "re-arm on a new charge")
    check(owl.observe_world_event(cue) is False, "owl ignores charge-scared")
    check(owl.charging is False, owl.charging)
    check(
        FearGate("fox").observe_world_event(cue) is False,
        "boss_charges is still not fire-fear",
    )

    charging = _fear_geo()
    charging["entities"][1]["phase"] = "charge"
    dodge = bind_tool_call("move", {"dx": 0.0, "dy": -1.0}, 1, "c1", [1.0, 0.0])
    check(fox.note_dodge(dodge, charging) is True, "sidestep barks")
    check(fox.note_dodge(dodge, charging) is False, "one bark per charge")

    along_gate = ChargeGate("fox")
    along_gate.observe_world_event(cue)
    along = bind_tool_call("move", {"dx": 1.0, "dy": 0.0}, 1, "c1", [1.0, 0.0])
    check(along_gate.note_dodge(along, charging) is False, "along-lane move is not a dodge")
    along_gate.note_order("躲开")
    check(along_gate.note_dodge(along, charging) is True, "躲开 still barks")

    idle = ChargeGate("fox")
    check(idle.note_dodge(dodge, geo) is False, "not charging")

    phased = ChargeGate("fox")
    charging = _fear_geo()
    charging["entities"][1]["phase"] = "charge"
    check(phased.observe_state(charging) is True, "e1 charge phase arms")
    check(phased.charging is True, phased.charging)
    charging["entities"][1]["phase"] = "shield"
    check(phased.observe_state(charging) is False, "shield clears charge")
    check(phased.charging is False, phased.charging)
    print("ok charge scared gate")


def test_fireball_willing_range():
    catalog = load_skills()
    spawn = _fear_geo()
    check(willing_range_px("fireball", catalog) == FIREBALL_WILLING_RANGE_PX, FIREBALL_WILLING_RANGE_PX)
    fb = bind_tool_call("cast", {"skill": "fireball", "dx": 1.0, "dy": 0.0}, 1, "c1", [1.0, 0.0])
    check(cast_is_too_far(fb, spawn, catalog), "spawn 780 > 640")
    close = _fear_geo()
    close["entities"][0]["pos"] = [340.0, 360.0]
    check(not cast_is_too_far(fb, close, catalog), "one burst 640 is in range")
    two = _fear_geo()
    two["entities"][0]["pos"] = [480.0, 360.0]
    check(not cast_is_too_far(fb, two, catalog), "two bursts")
    near = _fear_geo()
    near["entities"][0]["pos"] = [920.0, 360.0]
    check(not cast_is_too_far(fb, near, catalog), "next to Boulder")
    spark = bind_tool_call("cast", {"skill": "spark", "dx": 1.0, "dy": 0.0}, 1, "c1", [1.0, 0.0])
    check(cast_is_too_far(spark, spawn, catalog), "spark physics 720 < 780")
    check(not cast_is_too_far(spark, close, catalog), "spark after one burst")
    claw = bind_tool_call("cast", {"skill": "iron_claw", "dx": 1.0, "dy": 0.0}, 1, "c1", [1.0, 0.0])
    check(cast_is_too_far(claw, spawn, catalog), "melee spawn")
    check(not cast_is_too_far(claw, near, catalog), "melee next to Boulder")
    aimed = bind_tool_call("cast", {"skill": "fireball", "tx": 500.0, "ty": 360.0}, 1, "c1", [1.0, 0.0])
    check(not cast_is_too_far(aimed, spawn, catalog), "tx,ty inside willing range")
    far_pt = bind_tool_call("cast", {"skill": "fireball", "tx": 980.0, "ty": 360.0}, 1, "c1", [1.0, 0.0])
    check(cast_is_too_far(far_pt, spawn, catalog), "tx,ty at e1 from spawn")
    move = bind_tool_call("move", {"dx": 1.0, "dy": 0.0}, 1, "c1", [1.0, 0.0])
    check(not cast_is_too_far(move, spawn, catalog), "move is not a cast")
    print("ok fireball willing range")


class _DodgeLlm:
    async def stream(self, messages):
        yield "好。"
        yield {"name": "move", "arguments": {"dx": 0.0, "dy": -1.0}}

    async def aclose(self):
        return


class _AlongMoveLlm:
    async def stream(self, messages):
        yield "冲！"
        yield {"name": "move", "arguments": {"dx": 1.0, "dy": 0.0}}

    async def aclose(self):
        return


async def test_charge_dodge_talkback():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1", persona="fox")
    charge = ChargeGate("fox")
    epoch = {"n": 1}

    def epoch_get():
        return epoch["n"]

    try:
        await bus.start()
        await wait_state(bus)
        charge.observe_world_event({"kind": "creature_sense", "event": "boss_charges", "actor": "e1"})
        check(charge.charging is True, charge.charging)
        n_move = _action_verbs(bus).count("move")
        logs = []
        await play_turn(
            bus,
            _DodgeLlm().stream([]),
            1,
            epoch_get,
            None,
            False,
            logs.append,
            charge=charge,
        )
        check(_action_verbs(bus).count("move") == n_move + 1, _action_verbs(bus))
        moves = _move_payloads(bus)
        check(float(moves[-1].get("dy") or 0) == -1.0, moves[-1])
        speeches = _speech_texts(bus)
        check(any("怕" in (t or "") or "害怕" in (t or "") for t in speeches), speeches)
        check(any(SCARED in (t or "") for t in speeches), speeches)
        check(any("charge scared" in m for m in logs), logs)

        along = ChargeGate("fox")
        along.observe_world_event({"kind": "creature_sense", "event": "boss_charges", "actor": "e1"})
        n_speech = len(_speech_texts(bus))
        n_move = _action_verbs(bus).count("move")
        await play_turn(
            bus,
            _AlongMoveLlm().stream([]),
            1,
            epoch_get,
            None,
            False,
            lambda m: None,
            charge=along,
        )
        check(_action_verbs(bus).count("move") == n_move + 1, "along-lane move still sent")
        extra = _speech_texts(bus)[n_speech:]
        check(not any("怕" in (t or "") for t in extra), extra)
        print("ok charge dodge talkback")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


async def test_plan_when_dodge_says_scared():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1", persona="fox")
    plan = PendingPlan()
    charge = ChargeGate("fox")
    llm = _PlanWhenLlm()
    epoch = {"n": 1}

    def epoch_get():
        return epoch["n"]

    async def on_world_event(payload):
        sent = await fire_world_event(
            bus, plan, payload, epoch_get(), default_skill="fireball"
        )
        await bark_if_dodge(bus, charge, payload, sent, epoch_get())
        return sent

    bus.on_world_event = on_world_event
    try:
        await bus.start()
        await play_turn(
            bus,
            llm.stream([]),
            1,
            epoch_get,
            None,
            False,
            lambda m: None,
            plan=plan,
            charge=charge,
        )
        check(plan.slot and plan.slot["event"] == "boss_charges", plan.slot)
        check("plan_when" not in _action_verbs(bus), _action_verbs(bus))
        n_move = _action_verbs(bus).count("move")
        bus._dispatch(_world_event("boss_charges"))
        await asyncio.sleep(0.15)
        check(plan.slot is None, "matching event spends the slot")
        check(_action_verbs(bus).count("move") == n_move + 1, _action_verbs(bus))
        moves = _move_payloads(bus)
        check(float(moves[-1].get("dy") or 0) == -1.0, moves[-1])
        speeches = _speech_texts(bus)
        check(any("怕" in (t or "") or "害怕" in (t or "") for t in speeches), speeches)
        check("plan_when" not in _action_verbs(bus), _action_verbs(bus))
        print("ok plan_when dodge says 好怕")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


async def test_fireball_too_far_talkback():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1", persona="fox")
    reach = ReachGate()
    calls = {"n": 0}
    epoch = {"n": 1}

    def epoch_get():
        return epoch["n"]

    def pin_c1(payload, x):
        if not isinstance(payload, dict):
            return
        for row in payload.get("entities") or []:
            if isinstance(row, dict) and row.get("id") == "c1":
                row["pos"] = [float(x), 360.0]

    try:
        await bus.start()
        await wait_state(bus)
        logs = []
        n_cast = _action_verbs(bus).count("cast")
        await play_turn(
            bus,
            _CastOnlyLlm(calls).stream([]),
            1,
            epoch_get,
            None,
            False,
            logs.append,
            reach=reach,
        )
        check(calls["n"] == 1, calls)
        check(_action_verbs(bus).count("cast") == n_cast, _action_verbs(bus))
        speeches = _speech_texts(bus)
        check(any("太远" in (t or "") or "打不了" in (t or "") for t in speeches), speeches)
        check(any(TOO_FAR in (t or "") for t in speeches), speeches)
        check(any("reach blocked doomed cast" in m for m in logs), logs)

        reach.reset_turn()
        epoch["n"] = 2

        def keep_close(payload):
            pin_c1(payload, 340.0)

        bus.on_state = keep_close
        if bus.latest_state:
            pin_c1(bus.latest_state, 340.0)
        n_cast = _action_verbs(bus).count("cast")
        await play_turn(
            bus,
            _CastOnlyLlm(calls).stream([]),
            2,
            epoch_get,
            None,
            False,
            lambda m: None,
            reach=reach,
        )
        check(_action_verbs(bus).count("cast") == n_cast + 1, _action_verbs(bus))
        casts = [
            m["payload"]
            for m in bus.sent
            if m.get("type") == "action" and m["payload"].get("verb") == "cast"
        ]
        check(casts and casts[-1].get("skill") == "fireball", casts)
        print("ok fireball willing range talkback")
    finally:
        await bus.close()
        stub.kill()
        await stub.wait()


def test_memory_two_fights_recall():
    check(bond_name(1) == "相识", bond_name(1))
    check(bond_name(2) == "默契", bond_name(2))
    check(bond_name(3) == "羁绊", bond_name(3))
    with tempfile.TemporaryDirectory() as td:
        path = Path(td) / "memory.json"
        book = CompanionMemory(path)
        script = Script("fox")
        script.apply_memory(book)
        check("冲上去用火球" not in script.system, script.system)
        check("场次 " not in script.system, script.system)

        book.note_order("冲上去用火球")
        row = book.record_fight("fox", state=_fight_state())
        check(row["fights"] == 1, row)
        check(row["bond"] == "相识", row)
        check(row["last"]["orders"] == ["冲上去用火球"], row)
        check(row["last"]["outcome"] == "win", row)
        check(path.is_file(), path)

        fight2 = Script("fox")
        fight2.apply_memory(book)
        prompt2 = fight2.messages()[0]["content"]
        check("冲上去用火球" in prompt2, prompt2)
        check("相识" in prompt2, prompt2)
        check("上一场" in prompt2, prompt2)
        check(fight2.system == prompt2, "system and messages[0] must match")

        book.note_order("等它冲过来你就闪开")
        row2 = book.record_fight("fox", state=_fight_state(c1_hp=40.0))
        check(row2["fights"] == 2, row2)
        check(row2["bond"] == "默契", row2)
        check("等它冲过来你就闪开" in row2["last"]["orders"], row2)

        restarted = CompanionMemory(path)
        fight3 = Script("fox")
        fight3.apply_memory(restarted)
        prompt3 = fight3.messages()[0]["content"]
        check("冲上去用火球" in prompt3, prompt3)
        check("等它冲过来你就闪开" in prompt3, prompt3)
        check("默契" in prompt3, prompt3)
        check("场次 2" in prompt3, prompt3)
        spoken = restarted.spoken_recall("fox")
        check("等它冲过来你就闪开" in spoken, spoken)
        check("羁绊更深了" in spoken, spoken)
    print("ok two-fight companion memory recall in second prompt")


async def test_memory_match_over_speaks_recall():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    with tempfile.TemporaryDirectory() as td:
        path = Path(td) / "memory.json"
        book = CompanionMemory(path)
        script = Script("fox")
        book.note_order("冲上去用火球")
        bus.latest_state = _fight_state()
        speeches = []

        async def speak(text):
            speeches.append(text)
            await bus.send_speech(text, 1)

        try:
            await bus.start()
            row = await handle_match_event(
                bus,
                book,
                script,
                {"kind": "creature_sense", "event": MATCH_OVER, "actor": "e1", "source": "c1"},
                1,
                speak=speak,
            )
            check(row is not None and row["fights"] == 1, row)
            check("冲上去用火球" in script.system, script.system)
            check(speeches and "冲上去用火球" in speeches[0], speeches)
            types = [m.get("type") for m in bus.sent]
            check("speech" in types, types)
            again = await handle_match_event(
                bus,
                book,
                script,
                {"kind": "creature_sense", "event": MATCH_OVER, "actor": "e1", "source": "c1"},
                1,
                speak=speak,
            )
            check(again is None, "second match_over must not double-count")
            check(book.for_persona("fox")["fights"] == 1, book.for_persona("fox"))
            print("ok match_over speaks a recall of the player line")
        finally:
            await bus.close()
            stub.kill()
            await stub.wait()


class _FilesMoveLlm:
    async def stream(self, messages):
        yield "好，咬走。"
        yield {
            "name": FILES,
            "arguments": {"op": "move", "src": "notes.txt", "dest": "outbox"},
        }

    async def aclose(self):
        return


class _SceneLlm:
    async def stream(self, messages):
        yield "回桌面。"
        yield {"name": "scene", "arguments": {"scene": "desktop"}}

    async def aclose(self):
        return


async def test_files_then_scene_grab():
    port = free_port()
    stub = await asyncio.create_subprocess_exec(
        sys.executable,
        str(ROOT / "tools" / "stub_bus.py"),
        "--ws",
        "--port",
        str(port),
        stderr=asyncio.subprocess.DEVNULL,
    )
    bus = Bus("ws", url=f"ws://127.0.0.1:{port}", actor="c1")
    with tempfile.TemporaryDirectory() as td:
        root = Path(td)
        (root / "notes.txt").write_text("desk\n", encoding="utf-8")
        (root / "outbox").mkdir()
        os.environ["VA_DESKTOP_SANDBOX"] = str(root)
        epoch = {"n": 1}

        def epoch_get():
            return epoch["n"]

        try:
            await bus.start()
            logs = []
            text = await play_turn(
                bus,
                _FilesMoveLlm().stream([]),
                1,
                epoch_get,
                None,
                False,
                logs.append,
            )
            check("咬" in text, text)
            check(FILES not in _action_verbs(bus), _action_verbs(bus))
            check("scene" in _action_verbs(bus), _action_verbs(bus))
            scenes = [
                m["payload"]
                for m in bus.sent
                if m.get("type") == "action" and m["payload"].get("verb") == "scene"
            ]
            check(scenes and scenes[-1].get("scene") == "desktop", scenes)
            check(scenes[-1].get("pose") == "grab", scenes)
            check((root / "outbox" / "notes.txt").read_text(encoding="utf-8") == "desk\n", "file not moved")
            check(not (root / "notes.txt").exists(), "src remains")
            check(any("files move" in m for m in logs), logs)

            epoch["n"] = 2
            n_scene = _action_verbs(bus).count("scene")
            await play_turn(
                bus,
                _SceneLlm().stream([]),
                2,
                epoch_get,
                None,
                False,
                logs.append,
            )
            check(_action_verbs(bus).count("scene") == n_scene + 1, _action_verbs(bus))
            print("ok files move + scene grab (stub)")
        finally:
            os.environ.pop("VA_DESKTOP_SANDBOX", None)
            await bus.close()
            stub.kill()
            await stub.wait()


async def main():
    test_tools_json()
    test_v11_protocol_samples()
    test_persona_library()
    test_stacks()
    await test_dashscope_realtime_protocols()
    test_bind()
    test_plan_when_parse_and_slot()
    test_combine_parse_and_persist()
    test_fear_gate()
    test_charge_scared_gate()
    test_fireball_willing_range()
    test_memory_two_fights_recall()
    test_files_parse_and_move()
    test_compact_world()
    test_persona_flag()
    test_trainer_args()
    test_mic_mute_during_tts()
    test_vad_pause_and_tts_echo()
    await test_spoken_fireball_at_zero_charge()
    test_trainer_instinct_incoming_fireball()
    test_trainer_instinct_respects_charge_gate()
    test_watch_pid_exits_and_closes_mic()
    await test_voices.run_tests()
    await test_ws_handshake_and_turn()
    await test_stdio_handshake()
    await test_ws_reconnect()
    await test_stdio_reconnect()
    await test_stale_epoch_drops_send()
    await test_plan_when_fires_without_second_llm()
    await test_plan_when_survives_later_epoch()
    await test_plan_when_replaced_by_new_player_order()
    await test_combine_then_cast_sequence()
    await test_kitsu_fire_fear_and_comfort()
    await test_charge_dodge_talkback()
    await test_plan_when_dodge_says_scared()
    await test_fireball_too_far_talkback()
    await test_memory_match_over_speaks_recall()
    await test_files_then_scene_grab()
    await test_trainer_e1_tick_jsonl()
    await test_trainer_cli_once_stub()
    print("all tests passed")


if __name__ == "__main__":
    asyncio.run(main())
