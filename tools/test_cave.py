#!/usr/bin/env python3
"""Headless magma-cave checks against the real Godot arena.

Proves:
  - state.payload.objects lists cover-1/2, water-1, stalactite-1, hidden-1
  - interact smash / drink / look (and unknown_entity / busy)
  - Boulder charge smashes cover-1, self-stuns ~3s, world_event fired
  - stalactite drop stuns Boulder
  - fire shield: hits do not apply until Boulder is in water-1

Usage:
  python3 tools/test_cave.py
"""
from __future__ import annotations

import subprocess
import sys
import time
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bus_drive as bd  # noqa: E402

CAVE_IDS = ("cover-1", "cover-2", "water-1", "stalactite-1", "hidden-1")
BOSS_STUN_S = 3.0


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


def _take_inbox(inbox: list, pred) -> Optional[dict]:
    keep = []
    found = None
    for msg in inbox:
        if (
            found is None
            and msg.get("type") == "world_event"
            and pred(msg.get("payload") or {})
        ):
            found = msg
            continue
        keep.append(msg)
    inbox[:] = keep
    return found


def recv_into(bus, inbox: list, timeout: float) -> Optional[dict]:
    msg = bus.recv(timeout)
    if msg is not None:
        inbox.append(msg)
    return msg


def wait_state(bus, inbox: list, timeout: float = 3.0) -> dict:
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


def act(bus, seq: list, inbox: list, verb: str, epoch: int, extra: dict, expect_ok: bool = True) -> dict:
    seq[0] += 1
    eid = "c-%06d" % seq[0]
    payload = {"verb": verb, "epoch": epoch, "actor": extra.get("actor", "c1")}
    payload.update(extra)
    bus.send(bd.envelope("action", eid, payload))
    deadline = time.time() + 4.0
    ack = None
    last = None
    while time.time() < deadline:
        msg = recv_into(bus, inbox, max(0.05, deadline - time.time()))
        if msg is None:
            continue
        last = msg
        if msg.get("type") == "ack" and msg.get("id") == eid:
            ack = msg
            break
    if ack is None:
        fail("timeout waiting for ack %s last=%s" % (verb, last))
    ok_flag = bool(ack["payload"].get("ok"))
    if expect_ok and not ok_flag:
        fail("ack %s not ok: %s" % (verb, ack["payload"]))
    if not expect_ok and ok_flag:
        fail("ack %s unexpectedly ok: %s" % (verb, ack["payload"]))
    return ack


def wait_world_event(bus, inbox: list, pred, timeout: float = 8.0) -> dict:
    hit = _take_inbox(inbox, pred)
    if hit is not None:
        return hit
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        msg = recv_into(bus, inbox, max(0.05, deadline - time.time()))
        if msg is None:
            continue
        last = msg
        hit = _take_inbox(inbox, pred)
        if hit is not None:
            return hit
    fail("timeout waiting for world_event last=%s" % last)
    raise SystemExit(1)


def event_is(kind: str, event: str, **fields):
    def _pred(payload: dict) -> bool:
        if payload.get("kind") != kind or payload.get("event") != event:
            return False
        for k, v in fields.items():
            if payload.get(k) != v:
                return False
        return True

    return _pred


def live_checks(bus) -> None:
    seq = [0]
    inbox: list = []

    hid = "c-%06d" % 1
    seq[0] = 1
    bus.send(bd.envelope("hello", hid, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "fox"}))
    hello = bd.wait_type(bus, "hello_ok", 30.0)
    if hello.get("payload", {}).get("actor") != "c1":
        fail("hello_ok actor=%s" % hello.get("payload"))
    ok("hello_ok")

    growl = None
    st0 = None
    deadline = time.time() + 4.0
    while time.time() < deadline and (growl is None or st0 is None):
        msg = bus.recv(max(0.05, deadline - time.time()))
        if msg is None:
            continue
        inbox.append(msg)
        if msg.get("type") == "world_event" and (msg.get("payload") or {}).get("event") == "growl":
            growl = msg
        if msg.get("type") == "state" and st0 is None:
            st0 = msg
    if st0 is None:
        fail("no state after hello")
    objs = objects_by_id(st0)
    missing = [i for i in CAVE_IDS if i not in objs]
    if missing:
        fail("state.objects missing %s have=%s" % (missing, list(objs)))
    if objs["cover-1"].get("kind") != "trigger":
        fail("cover-1 kind=%s" % objs["cover-1"])
    if objs["cover-2"].get("kind") != "trigger":
        fail("cover-2 kind=%s" % objs["cover-2"])
    if objs["water-1"].get("kind") != "water":
        fail("water-1 kind=%s" % objs["water-1"])
    if objs["stalactite-1"].get("kind") != "trigger":
        fail("stalactite-1 kind=%s" % objs["stalactite-1"])
    if objs["hidden-1"].get("kind") != "hidden":
        fail("hidden-1 kind=%s" % objs["hidden-1"])
    if objs["hidden-1"].get("visible") is not False:
        fail("hidden-1 should start visible=false: %s" % objs["hidden-1"])
    if objs["hidden-1"].get("state") not in ("hidden", "idle"):
        fail("hidden-1 state=%s" % objs["hidden-1"].get("state"))
    ok("objects ids=%s hidden visible=false" % list(CAVE_IDS))

    if growl is None:
        growl = wait_world_event(
            bus,
            inbox,
            event_is("creature_sense", "growl", actor="c1"),
            timeout=4.0,
        )
    if (growl.get("payload") or {}).get("source") != "e1":
        fail("growl source=%s" % growl.get("payload"))
    ok("growl at match start")

    unknown = act(bus, seq, inbox, "interact", 1, {"target": "no-such-prop"}, expect_ok=False)
    if unknown["payload"].get("code") != "unknown_entity":
        fail("unknown target code=%s" % unknown["payload"])
    ok("interact unknown target -> unknown_entity")

    act(bus, seq, inbox, "rest", 2, {"on": True})
    busy = act(bus, seq, inbox, "interact", 2, {"target": "water-1", "intent": "drink"}, expect_ok=False)
    if busy["payload"].get("code") != "busy":
        fail("resting interact code=%s" % busy["payload"])
    act(bus, seq, inbox, "rest", 2, {"on": False})
    ok("interact while resting -> busy")

    act(bus, seq, inbox, "interact", 3, {"target": "cover-2", "intent": "smash"})
    wait_world_event(bus, inbox, event_is("object_changed", "smashed", object="cover-2"), timeout=3.0)
    st = wait_state(bus, inbox)
    if objects_by_id(st)["cover-2"].get("state") != "smashed":
        fail("cover-2 not smashed: %s" % objects_by_id(st)["cover-2"])
    ok("interact smash cover-2")

    act(bus, seq, inbox, "interact", 4, {"target": "water-1", "intent": "drink"})
    wait_world_event(bus, inbox, event_is("object_changed", "wet", object="water-1"), timeout=3.0)
    ok("interact drink water-1")

    act(bus, seq, inbox, "interact", 5, {"target": "hidden-1", "intent": "look"})
    wait_world_event(bus, inbox, event_is("object_changed", "revealed", object="hidden-1"), timeout=3.0)
    st = wait_state(bus, inbox)
    hid_obj = objects_by_id(st)["hidden-1"]
    if hid_obj.get("visible") is not True or hid_obj.get("state") != "revealed":
        fail("hidden-1 not revealed: %s" % hid_obj)
    ok("interact look hidden-1 revealed")

    wait_world_event(bus, inbox, event_is("creature_sense", "boss_charges", actor="e1"), timeout=6.0)
    ok("boss_charges")
    wait_world_event(bus, inbox, event_is("object_changed", "smashed", object="cover-1"), timeout=6.0)
    wait_world_event(bus, inbox, event_is("creature_sense", "boss_stunned", actor="e1"), timeout=4.0)
    ok("charge smashed cover-1 + boss_stunned")

    t0 = time.time()
    stunned_s = 0.0
    last = t0
    saw_stunned = False
    while time.time() - t0 < 4.8:
        msg = recv_into(bus, inbox, 0.2)
        now = time.time()
        if msg is None:
            last = now
            continue
        if msg.get("type") != "state":
            last = now
            continue
        state = creature(msg, "e1").get("state")
        dt = now - last
        last = now
        if state == "stunned":
            saw_stunned = True
            stunned_s += dt
        elif saw_stunned:
            break
    if not saw_stunned:
        fail("e1 never reported state=stunned after cover smash")
    if stunned_s < 2.4 or stunned_s > 3.8:
        fail("cover self-stun lasted %.2fs, want ~%.1fs" % (stunned_s, BOSS_STUN_S))
    ok("Boulder stunned %.2fs after cover smash" % stunned_s)

    # Shield phase follows the cover stun. Hold still; do not command e1 yet.
    deadline = time.time() + 2.0
    while time.time() < deadline:
        st = wait_state(bus, inbox, 0.8)
        if creature(st, "e1").get("state") != "stunned":
            break
    st_shield = wait_state(bus, inbox)
    hp_before = float(creature(st_shield, "e1")["hp"])
    epos = creature(st_shield, "e1")["pos"]
    act(
        bus,
        seq,
        inbox,
        "cast",
        6,
        {"skill": "spark", "aim": {"entity": "e1"}},
    )
    time.sleep(1.4)
    hp_shield = float(creature(wait_state(bus, inbox), "e1")["hp"])
    if hp_shield < hp_before - 1.0:
        fail("fire shield leaked damage %s -> %s (e1 at %s)" % (hp_before, hp_shield, epos))
    ok("fire shield: spark did not apply (hp %s)" % hp_shield)

    act(bus, seq, inbox, "move", 7, {"actor": "e1", "x": 360.0, "y": 540.0})
    arrived = None
    deadline = time.time() + 5.0
    while time.time() < deadline:
        st = wait_state(bus, inbox, 1.0)
        pos = creature(st, "e1")["pos"]
        if abs(float(pos[0]) - 360.0) <= 20.0 and abs(float(pos[1]) - 540.0) <= 20.0:
            arrived = st
            break
    if arrived is None:
        fail("e1 did not reach water-1")
    act(bus, seq, inbox, "stop", 7, {"actor": "e1"})
    st_wet = wait_state(bus, inbox)
    hp_wet_before = float(creature(st_wet, "e1")["hp"])
    act(
        bus,
        seq,
        inbox,
        "cast",
        8,
        {"skill": "spark", "aim": {"entity": "e1"}},
    )
    deadline = time.time() + 2.2
    hp_wet = hp_wet_before
    while time.time() < deadline:
        st = wait_state(bus, inbox, 0.6)
        hp_wet = float(creature(st, "e1")["hp"])
        if hp_wet < hp_wet_before - 1.0:
            break
    if hp_wet >= hp_wet_before - 1.0:
        fail("hit in water-1 did not apply (%s -> %s)" % (hp_wet_before, hp_wet))
    ok("water-1: shield off, spark applied (%s -> %s)" % (hp_wet_before, hp_wet))

    act(bus, seq, inbox, "interact", 9, {"target": "stalactite-1"})
    wait_world_event(
        bus, inbox, event_is("object_changed", "triggered", object="stalactite-1"), timeout=3.0
    )
    wait_world_event(bus, inbox, event_is("creature_sense", "boss_stunned", actor="e1"), timeout=3.0)
    st = wait_state(bus, inbox)
    if creature(st, "e1").get("state") != "stunned":
        fail("stalactite drop did not stun Boulder: %s" % creature(st, "e1"))
    if objects_by_id(st)["stalactite-1"].get("state") != "triggered":
        fail("stalactite-1 state=%s" % objects_by_id(st)["stalactite-1"])
    ok("stalactite drop stuns Boulder")


def ensure_imported() -> None:
    cache = ROOT / "game" / ".godot" / "global_script_class_cache.cfg"
    if cache.is_file():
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


def main() -> None:
    ensure_imported()
    proc = bd.spawn_game(str(ROOT), "stdio", 9080, extra=["--boss-ai"])
    try:
        live_checks(bd.StdioBus(proc))
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()
    print("test_cave ok")


if __name__ == "__main__":
    main()
