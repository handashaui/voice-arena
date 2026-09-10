#!/usr/bin/env python3
"""Headless on-screen trainer-puppet checks against the real Godot arena.

Proves:
  - start meet: trainer is east of the pocket, not inside the four pocket walls
  - exit1 with east wall melted: trainer ends in/near yard, not still locked out
  - fail: scene stays cave, trainer near pocket, not desktop
  - VERBS unchanged (no trainer / talk / walk_trainer)
  - snapshot has beat
  - turtle still idle under --no-boss-ai

Usage:
  python3 tools/test_trainer.py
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

BEATS = ("meet", "try", "exit1", "fight1", "fail", "teach", "exit2", "fight2", "pact", "home")
VERBS = ("move", "stop", "charge", "rest", "cast", "interact", "scene")
BANNED_VERBS = ("trainer", "talk", "walk_trainer")
WALL_IDS = ("pocket-wall-n", "pocket-wall-s", "pocket-wall-e", "pocket-wall-w")
EAST_OUTER = 308.0
POCKET = (220.0, 400.0)
YARD = (520.0, 400.0)
PHASES = ("idle", "windup", "charge", "shell", "peek", "stunned")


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


def trainer_row(st: dict) -> dict:
    pl = st.get("payload") or {}
    row = pl.get("trainer")
    if isinstance(row, dict) and row.get("pos"):
        return row
    return creature(st, "trainer")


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


def near(pos, want, radius: float) -> bool:
    return (float(pos[0]) - want[0]) ** 2 + (float(pos[1]) - want[1]) ** 2 <= radius ** 2


def wall_box(row: dict) -> tuple[float, float, float, float]:
    pos = row.get("pos") or [0, 0]
    size = row.get("size") or [18, 18]
    cx, cy = float(pos[0]), float(pos[1])
    w, h = float(size[0]), float(size[1])
    return (cx - w * 0.5, cy - h * 0.5, cx + w * 0.5, cy + h * 0.5)


def inside_pocket_cell(pos, objs: dict) -> bool:
    missing = [i for i in WALL_IDS if i not in objs]
    if missing:
        fail("pocket walls missing %s" % missing)
    boxes = {wid: wall_box(objs[wid]) for wid in WALL_IDS}
    x0 = boxes["pocket-wall-w"][2]
    x1 = boxes["pocket-wall-e"][0]
    y0 = boxes["pocket-wall-n"][3]
    y1 = boxes["pocket-wall-s"][1]
    x, y = float(pos[0]), float(pos[1])
    return x0 <= x <= x1 and y0 <= y <= y1


def act(bus, seq: list, verb: str, epoch: int, extra: dict, expect_ok: bool = True) -> dict:
    seq[0] += 1
    eid = "c-%06d" % seq[0]
    payload = {"verb": verb, "epoch": epoch, "actor": extra.get("actor", "c1")}
    payload.update(extra)
    bus.send(bd.envelope("action", eid, payload))
    ack = bd.drain_until(bus, lambda m: m.get("type") == "ack" and m.get("id") == eid, 4.0)
    ok_flag = bool(ack["payload"].get("ok"))
    if expect_ok and not ok_flag:
        fail("ack %s not ok: %s" % (verb, ack["payload"]))
    if not expect_ok and ok_flag:
        fail("ack %s unexpectedly ok: %s" % (verb, ack["payload"]))
    return ack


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
    trainer = ROOT / "game" / "trainer.gd"
    if not trainer.is_file():
        fail("game/trainer.gd missing")
    tsrc = trainer.read_text(encoding="utf-8")
    if "class_name ValleyTrainer" not in tsrc:
        fail("trainer.gd missing class_name ValleyTrainer")
    if "FILTER_LINEAR" in tsrc:
        fail("trainer must stay nearest-neighbor")
    if "extends Creature" not in tsrc:
        fail("trainer should reuse Creature locomotion/scale")
    world = (ROOT / "game" / "world.gd").read_text(encoding="utf-8")
    record = (ROOT / "tools" / "record_skill.sh").read_text(encoding="utf-8")
    if "func play_beat" not in world:
        fail("world.play_beat missing")
    if 'payload["beat"]' not in world:
        fail("state.payload.beat missing")
    if "--beat=" not in world:
        fail("--beat= helper missing")
    verbs = re.search(r"const VERBS := \[.*?\]", world, re.S)
    if not verbs:
        fail("VERBS missing")
    block = verbs.group(0)
    for v in VERBS:
        if '"%s"' % v not in block:
            fail("VERBS lost %s" % v)
    for extra in BANNED_VERBS:
        if '"%s"' % extra in block:
            fail("do not add verb %s" % extra)
    if block.count('"') != 14:
        fail("VERBS changed: %s" % block)
    if "get_tree().paused = true" in world.replace("if get_tree().paused:\n\t\tget_tree().paused = false", ""):
        pass
    clip = _func_body(world, "func _start_kit_clip")
    if "trainer_enter" not in clip:
        fail("kit-clip trainer_enter missing")
    if "_hud.visible = false" not in clip:
        fail("kit clip must hide HUD")
    if "_park_trainer" not in clip:
        fail("ordinary kit clips must park/hide the trainer")
    fail_fn = _func_body(world, "func play_beat")
    if "SCENE_DESKTOP" in fail_fn or '"desktop"' in fail_fn:
        fail("play_beat must not switch to desktop")
    if "trainer_enter" not in record:
        fail("record_skill.sh must list trainer_enter")
    ok("trainer puppet + play_beat; VERBS unchanged; no desktop on beats")


def meet_checks(bus) -> None:
    inbox: list = []
    hello(bus)
    st = wait_state(bus, inbox, 8.0)
    pl = st.get("payload") or {}
    beat = pl.get("beat")
    if beat != "meet":
        fail("start beat=%s want meet" % beat)
    if beat not in BEATS:
        fail("illegal beat %s" % beat)
    if pl.get("scene") != "cave":
        fail("scene=%s want cave" % pl.get("scene"))
    if e1_phase(st) != "idle":
        fail("turtle phase=%s want idle" % e1_phase(st))
    row = trainer_row(st)
    pos = row.get("pos")
    objs = objects_by_id(st)
    if inside_pocket_cell(pos, objs):
        fail("meet trainer inside pocket cell pos=%s" % pos)
    if float(pos[0]) <= EAST_OUTER:
        fail("meet trainer not east of east wall x=%s" % pos)
    if row.get("visible") is False:
        fail("meet trainer should be visible")
    ok("meet trainer east of pocket pos=%s beat=%s" % (pos, beat))

    seq = [0]
    ack = act(bus, seq, "trainer", 1, {}, expect_ok=False)
    if ack["payload"].get("code") != "unknown_verb":
        fail("verb trainer should be unknown_verb: %s" % ack["payload"])
    ack = act(bus, seq, "talk", 1, {}, expect_ok=False)
    if ack["payload"].get("code") != "unknown_verb":
        fail("verb talk should be unknown_verb: %s" % ack["payload"])
    ack = act(bus, seq, "move", 1, {"actor": "trainer", "x": YARD[0], "y": YARD[1]}, expect_ok=False)
    if ack["payload"].get("code") not in ("unknown_entity", "not_bound"):
        fail("actor trainer should not be commandable: %s" % ack["payload"])
    ok("no trainer/talk verb; puppet is not an actor")

    woke = False
    deadline = time.time() + 1.6
    while time.time() < deadline:
        msg = recv_into(bus, inbox, max(0.05, deadline - time.time()))
        if msg is None:
            continue
        if msg.get("type") == "state":
            if e1_phase(msg) != "idle":
                woke = True
            if (msg.get("payload") or {}).get("beat") not in BEATS:
                fail("illegal beat on tick %s" % (msg.get("payload") or {}).get("beat"))
    if woke:
        fail("turtle woke under --no-boss-ai during meet")
    ok("no-boss-ai turtle stayed idle")


def exit1_checks(bus) -> None:
    inbox: list = []
    hello(bus)
    st = wait_state(bus, inbox, 8.0)
    pl = st.get("payload") or {}
    if pl.get("beat") != "exit1":
        fail("exit1 beat=%s" % pl.get("beat"))
    arrived = False
    last_pos = trainer_row(st).get("pos")
    melted = False
    deadline = time.time() + 5.5
    while time.time() < deadline:
        st = wait_state(bus, inbox, max(0.2, deadline - time.time()))
        last_pos = trainer_row(st).get("pos")
        objs = objects_by_id(st)
        east = objs.get("pocket-wall-e") or {}
        if east.get("state") in ("melted", "gap", "smashed"):
            melted = True
        if inside_pocket_cell(last_pos, objs):
            fail("exit1 trainer still inside pocket pos=%s" % last_pos)
        if near(last_pos, YARD, 56.0):
            arrived = True
            break
    if not melted:
        fail("exit1 east wall not melted/gap have=%s" % objects_by_id(st).get("pocket-wall-e"))
    if not arrived:
        fail("exit1 trainer not in/near yard pos=%s" % last_pos)
    if float(last_pos[0]) <= EAST_OUTER + 8.0:
        fail("exit1 trainer still locked out x=%s" % last_pos)
    ok("exit1 trainer in yard pos=%s melted=%s" % (last_pos, melted))


def fail_checks(bus) -> None:
    inbox: list = []
    hello(bus)
    st = wait_state(bus, inbox, 8.0)
    pl = st.get("payload") or {}
    if pl.get("beat") != "fail":
        fail("fail beat=%s" % pl.get("beat"))
    last = st
    deadline = time.time() + 4.5
    while time.time() < deadline:
        last = wait_state(bus, inbox, max(0.2, deadline - time.time()))
        if (last.get("payload") or {}).get("scene") != "cave":
            fail("fail scene=%s want cave" % (last.get("payload") or {}).get("scene"))
        pos = trainer_row(last).get("pos")
        if near(pos, POCKET, 180.0) and float(pos[0]) < 480.0:
            break
    pl = last.get("payload") or {}
    if pl.get("scene") != "cave":
        fail("fail ended scene=%s" % pl.get("scene"))
    pos = trainer_row(last).get("pos")
    if not near(pos, POCKET, 180.0):
        fail("fail trainer not near pocket pos=%s" % pos)
    if float(pos[0]) > 900.0:
        fail("fail trainer walked to nest/desktop pos=%s" % pos)
    if e1_phase(last) != "idle":
        fail("fail turtle phase=%s want idle" % e1_phase(last))
    ok("fail scene=cave trainer near pocket pos=%s" % pos)


def ensure_imported() -> None:
    cache = ROOT / "game" / ".godot" / "global_script_class_cache.cfg"
    txt = cache.read_text(encoding="utf-8") if cache.is_file() else ""
    if "ValleyTrainer" in txt and "ValleyMap" in txt and "CameraDirector" in txt:
        return
    godot = bd.find_godot()
    print("importing Godot project (class cache missing ValleyTrainer)")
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
    run_game(["--no-boss-ai", "--beat=meet"], meet_checks)
    run_game(["--no-boss-ai", "--beat=exit1"], exit1_checks)
    run_game(["--no-boss-ai", "--beat=fail"], fail_checks)
    print("test_trainer ok")


if __name__ == "__main__":
    main()
