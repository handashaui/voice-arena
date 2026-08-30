#!/usr/bin/env python3
"""Contract tests against a stub bus. No Godot, no mic."""

from __future__ import annotations

import asyncio
import json
import os
import socket
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "runtime"))

from asr import Asr, MODEL as ASR_MODEL, URL as ASR_URL
from bus import Bus, bind_tool_call
from llm import FakeLlm, Llm, MODEL as LLM_MODEL, BASE_URL as LLM_BASE
from loop import parse_args, play_turn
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
    load_trainer_prompt,
    one_tick,
    parse_args as parse_trainer_args,
    run as run_trainer,
)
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


def test_tools_json():
    tools = json.loads((ROOT / "contracts" / "tools.json").read_text(encoding="utf-8"))
    names = [t["function"]["name"] for t in tools]
    check(names == ["move", "stop", "charge", "rest", "cast"], names)
    cast = tools[-1]["function"]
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
    ):
        check(skill in desc, f"cast desc missing {skill}")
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
            "skills": ["fireball", "iron_claw", "spark"],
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
        check(names == ["move", "stop", "charge", "rest", "cast"], names)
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
    check(float(skills["fireball"]["min_charge"]) == 0.5, skills["fireball"])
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

    check(bind_tool_call("hang_up", {}, 1, "c1", facing) is None, "unknown tool dropped")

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
    }
    text = compact_world(state, "c1")
    check("YOU id=c1" in text, text)
    check("hp=80/100" in text and "mp=35/50" in text, text)
    check("enemy id=e1" in text, text)
    check("1280x720" in text, text)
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
        await wait_state(bus)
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


def test_persona_flag():
    args = parse_args(["--persona", "owl"])
    check(args.persona == "owl", args)
    args = parse_args([])
    check(args.persona == "fox", args)
    print("ok --persona flag")


async def main():
    test_tools_json()
    test_persona_library()
    test_stacks()
    test_bind()
    test_compact_world()
    test_persona_flag()
    test_trainer_args()
    await test_voices.run_tests()
    await test_ws_handshake_and_turn()
    await test_stdio_handshake()
    await test_ws_reconnect()
    await test_stdio_reconnect()
    await test_stale_epoch_drops_send()
    await test_trainer_e1_tick_jsonl()
    await test_trainer_cli_once_stub()
    print("all tests passed")


if __name__ == "__main__":
    asyncio.run(main())
