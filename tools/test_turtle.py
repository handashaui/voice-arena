#!/usr/bin/env python3
"""Headless rock-turtle FSM checks against the real Godot arena.

Proves:
  - pocket / --no-boss-ai: e1.phase=idle, turtle does not wake or enclose
  - --boss-ai: enclose emits boss_walled and four combat earth_wall objects exist
  - charge emits boss_charges; a charge into nest_rock or a wall emits boss_stunned
  - shell then peek emits boss_peek
  - falling stone emits boss_boulder
  - swamp object is in objects[] when used
  - snapshot carries e1.phase (one of idle/windup/charge/shell/peek/stunned)

Usage:
  python3 tools/test_turtle.py
"""
from __future__ import annotations

import os
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bus_drive as bd  # noqa: E402

PHASES = ("idle", "windup", "charge", "shell", "peek", "stunned")
COMBAT_WALLS = ("combat-wall-n", "combat-wall-s", "combat-wall-e", "combat-wall-w")
GONE = ("water-1", "stalactite-1", "hidden-1", "cover-1", "cover-2")
EVENTS = ("boss_walled", "boss_charges", "boss_stunned", "boss_peek", "boss_boulder")


def fail(msg: str) -> None:
    print("FAIL %s" % msg)
    raise SystemExit(1)


def ok(msg: str) -> None:
    print("ok   %s" % msg)


def creature(st: dict, eid: str = "c1") -> dict:
    ents = {e["id"]: e for e in st.get("payload", {}).get("entities", [])}
    if eid not in ents:
        fail("no entity %s in state" % eid)
    return ents[eid]


def objects_by_id(st: dict) -> dict:
    return {o["id"]: o for o in st.get("payload", {}).get("objects", []) if "id" in o}


def e1_phase(st: dict) -> str:
    pl = st.get("payload") or {}
    top = pl.get("e1") or {}
    if isinstance(top, dict) and top.get("phase"):
        return str(top.get("phase"))
    return str(creature(st, "e1").get("phase") or "")


def recv_into(bus, inbox: list, timeout: float) -> Optional[dict]:
    msg = bus.recv(timeout)
    if msg is not None:
        inbox.append(msg)
    return msg


def wait_state(bus, inbox: list, timeout: float = 8.0) -> dict:
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        msg = recv_into(bus, inbox, max(0.05, deadline - time.time()))
        if msg is None:
            continue
        last = msg
        if msg.get("type") == "state":
            return msg
    fail("timeout waiting for state last=%s" % last)
    raise SystemExit(1)


def hello(bus) -> None:
    hid = "c-000001"
    bus.send(bd.envelope("hello", hid, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "fox"}))
    ack = bd.wait_type(bus, "hello_ok", 30.0)
    if ack.get("id") != hid:
        fail("hello_ok id=%s" % ack.get("id"))


def _func_body(src: str, sig: str) -> str:
    i = src.find(sig)
    if i < 0:
        fail("%s missing" % sig)
    rest = src[i:]
    nxt = rest.find("\nstatic func ", 8)
    nxt2 = rest.find("\nfunc ", 8)
    cuts = [c for c in (nxt, nxt2) if c > 0]
    end = min(cuts) if cuts else len(rest)
    return rest[:end]


def source_checks() -> None:
    world = (ROOT / "game" / "world.gd").read_text(encoding="utf-8")
    record = (ROOT / "tools" / "record_skill.sh").read_text(encoding="utf-8")
    api = (ROOT / "docs" / "engine-api.md").read_text(encoding="utf-8")

    if "BOSS_PHASES" not in world:
        fail("BOSS_PHASES missing")
    for phase in PHASES:
        if '"%s"' % phase not in world:
            fail("phase %s missing from world.gd" % phase)
    tick = _func_body(world, "func _tick_boss")
    for banned in ("warmup", "stun_window", "shield", "stalactite", "water-1", "boss_under_stalactite"):
        if banned in tick:
            fail("_tick_boss still has magma-cave leftover %s" % banned)
    if "func _drop_stalactite" in world:
        fail("stalactite drop still present")
    if "func _boss_enter_shield" in world:
        fail("fire-shield boss still present")
    if "_boss_enclose" not in world or "_boss_swamp" not in world:
        fail("enclose/swamp moves missing")
    if "_boss_falling_stone" not in world:
        fail("falling stone missing")
    if 'combat-wall-n' not in world and "combat_wall_specs" not in (ROOT / "game" / "valley_map.gd").read_text(encoding="utf-8"):
        fail("combat wall specs missing")
    verbs = re.search(r"const VERBS := \[.*?\]", world, re.S)
    if not verbs:
        fail("VERBS missing")
    for extra in ("enclose", "swamp", "dodge", "wait", "fuse"):
        if '"%s"' % extra in verbs.group(0):
            fail("do not add verb %s" % extra)
    if "get_tree().paused = true" in world.replace("if get_tree().paused:\n\t\tget_tree().paused = false", ""):
        pass
    clip = _func_body(world, "func _start_kit_clip")
    if "turtle_wall" not in clip or "turtle_charge" not in clip:
        fail("kit-clip turtle_wall/turtle_charge missing")
    if "_hud.visible = false" not in clip:
        fail("kit clip must hide HUD")
    ok("world turtle FSM; no magma-cave boss; no new verb")

    for ev in EVENTS:
        if ev not in api:
            fail("docs/engine-api.md missing %s" % ev)
    if "turtle_wall" not in record or "turtle_charge" not in record:
        fail("record_skill.sh must list turtle_wall and turtle_charge")
    ok("engine-api events + record_skill.sh clips")


def idle_checks(bus) -> None:
    inbox: list = []
    hello(bus)
    st = wait_state(bus, inbox, 8.0)
    phase = e1_phase(st)
    if phase != "idle":
        fail("start phase=%s want idle" % phase)
    if "e1" not in (st.get("payload") or {}):
        fail("snapshot missing payload.e1")
    leftover = [i for i in GONE if i in objects_by_id(st)]
    if leftover:
        fail("magma-cave objects still present: %s" % leftover)
    ok("start idle snapshot e1.phase=%s" % phase)

    woke = False
    events = []
    deadline = time.time() + 2.4
    while time.time() < deadline:
        msg = recv_into(bus, inbox, max(0.05, deadline - time.time()))
        if msg is None:
            continue
        if msg.get("type") == "world_event":
            ev = str((msg.get("payload") or {}).get("event") or "")
            events.append(ev)
            if ev in EVENTS:
                woke = True
        if msg.get("type") == "state":
            ph = e1_phase(msg)
            if ph not in PHASES:
                fail("illegal phase %s" % ph)
            if ph != "idle":
                woke = True
            objs = objects_by_id(msg)
            if any(wid in objs for wid in COMBAT_WALLS):
                woke = True
    if woke:
        fail("turtle woke with --no-boss-ai events=%s" % events)
    ok("no-boss-ai stayed idle (no enclose)")


def ai_checks(bus) -> None:
    inbox: list = []
    hello(bus)
    st = wait_state(bus, inbox, 8.0)
    if e1_phase(st) not in PHASES:
        fail("illegal start phase %s" % e1_phase(st))
    if not (st.get("payload") or {}).get("e1"):
        fail("snapshot missing payload.e1")
    ok("ai start e1.phase=%s" % e1_phase(st))

    seen_events = set()
    seen_phases = set()
    saw_combat = False
    saw_swamp = False
    last_phase = e1_phase(st)
    deadline = time.time() + 22.0
    while time.time() < deadline:
        msg = recv_into(bus, inbox, 0.2)
        if msg is None:
            continue
        if msg.get("type") == "world_event":
            ev = str((msg.get("payload") or {}).get("event") or "")
            if ev:
                seen_events.add(ev)
        if msg.get("type") != "state":
            continue
        last_phase = e1_phase(msg)
        if last_phase not in PHASES:
            fail("illegal phase %s" % last_phase)
        seen_phases.add(last_phase)
        objs = objects_by_id(msg)
        if all(wid in objs for wid in COMBAT_WALLS):
            walls = [objs[wid] for wid in COMBAT_WALLS]
            if all(w.get("kind") == "earth_wall" for w in walls):
                saw_combat = True
        if "swamp-1" in objs and objs["swamp-1"].get("kind") == "swamp":
            saw_swamp = True
        leftover = [i for i in GONE if i in objs]
        if leftover:
            fail("magma-cave objects came back: %s" % leftover)
        if (
            seen_events.issuperset(EVENTS)
            and saw_combat
            and saw_swamp
            and "stunned" in seen_phases
        ):
            break

    missing = [e for e in EVENTS if e not in seen_events]
    if missing:
        fail("missing events %s have=%s phases=%s" % (missing, sorted(seen_events), sorted(seen_phases)))
    if not saw_combat:
        fail("combat earth_wall quartet never appeared")
    if not saw_swamp:
        fail("swamp-1 never appeared in objects[]")
    if "stunned" not in seen_phases:
        fail("never saw e1.phase=stunned have=%s" % sorted(seen_phases))
    if "peek" not in seen_phases and "boss_peek" not in seen_events:
        fail("never peeked")
    ok("events %s" % ",".join(EVENTS))
    ok("combat walls + swamp-1 + stunned + peek")
    ok("phases seen %s last=%s" % (",".join(sorted(seen_phases)), last_phase))


def ensure_imported() -> None:
    cache = ROOT / "game" / ".godot" / "global_script_class_cache.cfg"
    txt = cache.read_text(encoding="utf-8") if cache.is_file() else ""
    if "ValleyMap" in txt and "PixelVfx" in txt and "CameraDirector" in txt:
        return
    godot = bd.find_godot()
    print("importing Godot project (class cache missing)")
    r = subprocess.run(
        [godot, "--headless", "--editor", "--quit", "--path", str(ROOT / "game")],
        capture_output=True,
        text=True,
        timeout=120,
    )
    if r.returncode != 0 and not cache.is_file():
        sys.stderr.write(r.stdout or "")
        sys.stderr.write(r.stderr or "")
        fail("godot import failed rc=%s" % r.returncode)
    ok("godot class cache ready")


def run_game(extra: list, fn) -> None:
    env_ai = os.environ.pop("VA_BOSS_AI", None)
    proc = bd.spawn_game(str(ROOT), "stdio", 9080, extra=extra)
    try:
        fn(bd.StdioBus(proc))
    finally:
        if env_ai is not None:
            os.environ["VA_BOSS_AI"] = env_ai
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()


def main() -> None:
    source_checks()
    ensure_imported()
    run_game(["--no-boss-ai"], idle_checks)
    run_game(["--boss-ai"], ai_checks)
    print("test_turtle ok")


if __name__ == "__main__":
    main()
