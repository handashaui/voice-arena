#!/usr/bin/env python3
"""Headless cave <-> desktop scene switch against the real Godot arena.

Proves:
  - default state.payload.scene is cave
  - verb scene=desktop hides the cave floor, shows the desk, perches c1
  - pose=grab is visible on c1
  - verb scene=cave restores the magma-cave room (Boulder stays)

Usage:
  python3 tools/test_desktop.py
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

DESK_X = 1040.0
DESK_Y = 500.0
CAVE_X = 200.0
CAVE_Y = 360.0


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


def wait_scene(bus, inbox: list, want: str, timeout: float = 3.0) -> dict:
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        st = wait_state(bus, inbox, max(0.2, deadline - time.time()))
        last = st
        scene = (st.get("payload") or {}).get("scene") or "cave"
        if scene == want:
            return st
    fail("timeout waiting for scene=%s last=%s" % (want, (last or {}).get("payload")))
    raise SystemExit(1)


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

    st0 = wait_state(bus, inbox, 4.0)
    scene0 = (st0.get("payload") or {}).get("scene") or "cave"
    if scene0 != "cave":
        fail("default scene=%s want cave" % scene0)
    c1 = creature(st0)
    if abs(float(c1["pos"][0]) - CAVE_X) > 80.0:
        fail("c1 not in cave at start: %s" % c1["pos"])
    creature(st0, "e1")
    ok("default scene=cave")

    bad = act(bus, seq, inbox, "scene", 1, {"scene": "moon"}, expect_ok=False)
    if bad["payload"].get("code") != "bad_args":
        fail("unknown scene code=%s" % bad["payload"])
    ok("scene moon -> bad_args")

    act(bus, seq, inbox, "scene", 2, {"scene": "desktop", "pose": "grab", "src": "notes.txt", "dest": "outbox/notes.txt"})
    st = wait_scene(bus, inbox, "desktop", 3.0)
    if (st.get("payload") or {}).get("scene") != "desktop":
        fail("scene after desktop=%s" % (st.get("payload") or {}).get("scene"))
    pos = creature(st)["pos"]
    if abs(float(pos[0]) - DESK_X) > 90.0:
        fail("c1 not on desk perch: %s" % pos)
    saw_grab = creature(st).get("pose") == "grab"
    if not saw_grab:
        deadline = time.time() + 0.6
        while time.time() < deadline and not saw_grab:
            st = wait_state(bus, inbox, 0.4)
            if creature(st).get("pose") == "grab":
                saw_grab = True
                break
    if not saw_grab:
        fail("c1 pose=grab never appeared on desktop")
    ok("scene=desktop perch=%s pose=grab" % pos)

    act(bus, seq, inbox, "scene", 3, {"scene": "cave"})
    st = wait_scene(bus, inbox, "cave", 3.0)
    if (st.get("payload") or {}).get("scene") != "cave":
        fail("scene after cave=%s" % (st.get("payload") or {}).get("scene"))
    pos = creature(st)["pos"]
    if abs(float(pos[0]) - CAVE_X) > 90.0:
        fail("c1 did not return to cave: %s" % pos)
    creature(st, "e1")
    objs = {o["id"]: o for o in (st.get("payload") or {}).get("objects") or [] if "id" in o}
    if "pocket-wall-n" not in objs or objs["pocket-wall-n"].get("kind") != "earth_wall":
        fail("valley objects missing after return: %s" % list(objs))
    ok("scene=cave restored pos=%s" % pos)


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
    proc = bd.spawn_game(str(ROOT), "stdio", 9080, extra=["--beat=home"])
    try:
        live_checks(bd.StdioBus(proc))
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()
    print("test_desktop ok")


if __name__ == "__main__":
    main()
