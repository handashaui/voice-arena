#!/usr/bin/env python3
"""Contract tests against a stub bus. No Godot, no mic."""

from __future__ import annotations

import asyncio
import json
import socket
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "runtime"))

from bus import Bus, bind_tool_call
from loop import play_turn
from llm import FakeLlm
from script import compact_world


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
    print("ok tools.json")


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
        await wait_state(bus)
        mid = await bus.send_action(bind_tool_call("cast", {"dx": 1, "dy": 0}, 7, "c1", [1, 0]))
        await asyncio.sleep(0.2)
        acks = [m for m in bus.take_inbox() if m.get("type") == "ack" and m.get("id") == mid]
        check(len(acks) == 1, f"acks {acks}")
        check(acks[0]["payload"]["ok"] is True, acks[0])
        check(acks[0]["payload"]["epoch"] == 7, acks[0])
        check(acks[0]["payload"]["verb"] == "cast", acks[0])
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


async def main():
    test_tools_json()
    test_bind()
    test_compact_world()
    await test_ws_handshake_and_turn()
    await test_stdio_handshake()
    await test_ws_reconnect()
    await test_stdio_reconnect()
    await test_stale_epoch_drops_send()
    print("all tests passed")


if __name__ == "__main__":
    asyncio.run(main())
