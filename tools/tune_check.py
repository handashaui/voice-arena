#!/usr/bin/env python3
"""Headless feel check against the real Godot arena.

Proves the docs/params.md gates:
  - default move is ~320 px/s (does not cross 1280 px in a blink)
  - a fireball spawned at x=200 reaches x=900 before expiry
  - hop is not on the wire; JUMP_HEIGHT_MAX stays well below 720

Usage:
  python3 tools/tune_check.py
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bus_drive as bd  # noqa: E402


MOVE_EXPECT = 320.0
MOVE_TOL = 40.0
FIREBALL_EXPECT = 640.0
FIREBALL_TOL = 50.0
FIREBALL_HIT_X = 900.0
JUMP_HEIGHT_MAX = 120.0
ARENA_H = 720.0
SPAWN_Y = 360.0


def fail(msg: str) -> None:
    print("FAIL %s" % msg)
    raise SystemExit(1)


def ok(msg: str) -> None:
    print("ok   %s" % msg)


def read_const(path: Path, name: str) -> float:
    text = path.read_text(encoding="utf-8")
    m = re.search(r"const %s := ([0-9.]+)" % re.escape(name), text)
    if not m:
        # DEFAULT_SPEED := SPEED_FAST
        alias = re.search(r"const %s := ([A-Z_]+)" % re.escape(name), text)
        if alias:
            return read_const(path, alias.group(1))
        fail("missing const %s in %s" % (name, path))
    return float(m.group(1))


def static_checks() -> None:
    skills = json.loads((ROOT / "contracts" / "skills.json").read_text(encoding="utf-8"))
    fb = skills["fireball"]
    if abs(float(fb["speed"]) - FIREBALL_EXPECT) > 0.1:
        fail("skills.json fireball.speed=%s want %s" % (fb["speed"], FIREBALL_EXPECT))
    if float(fb["lifetime"]) < 1.2:
        fail("skills.json fireball.lifetime=%s too short to reach x=900" % fb["lifetime"])
    ok("skills.json fireball speed=%s lifetime=%s" % (fb["speed"], fb["lifetime"]))

    creature = ROOT / "game" / "creature.gd"
    speed = read_const(creature, "DEFAULT_SPEED")
    if abs(speed - MOVE_EXPECT) > 0.1:
        fail("creature.gd DEFAULT_SPEED=%s want %s" % (speed, MOVE_EXPECT))
    jump = read_const(creature, "JUMP_HEIGHT_MAX")
    if abs(jump - JUMP_HEIGHT_MAX) > 0.1:
        fail("creature.gd JUMP_HEIGHT_MAX=%s want %s" % (jump, JUMP_HEIGHT_MAX))
    cap = read_const(creature, "MOVE_SPEED_MAX")
    if cap > 500.0:
        fail("MOVE_SPEED_MAX=%s still allows a blink" % cap)
    ok("creature.gd move=%s jump_cap=%s move_max=%s" % (speed, jump, cap))

    peak_y = SPAWN_Y - jump
    if jump >= ARENA_H * 0.35:
        fail("jump cap %s is not well below arena h=%s" % (jump, ARENA_H))
    if peak_y <= 80.0:
        fail("hop from spawn would reach y=%s (ceiling)" % peak_y)
    ok("hop not on wire; cap %s px; spawn peak y=%.0f (arena h=%s)" % (jump, peak_y, ARENA_H))


def creature(st: dict, eid: str = "c1") -> dict:
    ents = {e["id"]: e for e in st.get("payload", {}).get("entities", [])}
    if eid not in ents:
        fail("no entity %s in state" % eid)
    return ents[eid]


def wait_state(bus, timeout: float = 3.0) -> dict:
    return bd.wait_type(bus, "state", timeout)


def drain_states(bus, seconds: float) -> list:
    deadline = time.time() + seconds
    out = []
    while time.time() < deadline:
        msg = bus.recv(max(0.05, deadline - time.time()))
        if msg and msg.get("type") == "state":
            out.append(msg)
    return out


def act(bus, seq: list, verb: str, epoch: int, extra: dict) -> dict:
    seq[0] += 1
    eid = "c-%06d" % seq[0]
    payload = {"verb": verb, "epoch": epoch, "actor": "c1"}
    payload.update(extra)
    bus.send(bd.envelope("action", eid, payload))
    ack = bd.drain_until(bus, lambda m: m.get("type") == "ack" and m.get("id") == eid, 4.0)
    if not ack["payload"].get("ok"):
        fail("ack %s not ok: %s" % (verb, ack["payload"]))
    return ack


def live_checks(bus) -> None:
    seq = [0]

    def cid() -> str:
        seq[0] += 1
        return "c-%06d" % seq[0]

    hid = cid()
    bus.send(bd.envelope("hello", hid, {"role": "controller", "protocol": 1, "actor": "c1"}))
    hello = bd.wait_type(bus, "hello_ok", 30.0)
    arena = hello.get("payload", {}).get("arena", {})
    if arena.get("w") != 1280 or arena.get("h") != 720:
        fail("arena %s" % arena)
    ok("hello_ok arena=%sx%s" % (arena.get("w"), arena.get("h")))

    st0 = wait_state(bus)
    c0 = creature(st0)
    x0 = float(c0["pos"][0])
    ok("c1 start pos=%s" % c0["pos"])

    act(bus, seq, "move", 1, {"dx": 1.0, "dy": 0.0})
    samples = drain_states(bus, 1.05)
    if len(samples) < 8:
        fail("too few state samples: %s" % len(samples))
    c1 = creature(samples[-1])
    x1 = float(c1["pos"][0])
    vx = float(c1["vel"][0])
    dt = 1.05
    dx = x1 - x0
    # vel is the live number; dx/dt catches a teleport even if vel is a lie
    if not (MOVE_EXPECT - MOVE_TOL <= vx <= MOVE_EXPECT + MOVE_TOL):
        fail("default move vel.x=%s want ~%s" % (vx, MOVE_EXPECT))
    if dx > 500.0:
        fail("1s default move covered %.1f px (blink)" % dx)
    if dx < 200.0:
        fail("1s default move covered only %.1f px (stuck?)" % dx)
    cross_s = 1280.0 / max(vx, 1.0)
    if cross_s < 2.5:
        fail("stage cross in %.2fs is a blink" % cross_s)
    ok("default move vel=%.1f px/s  dx=%.1f in %.2fs  stage-cross=%.1fs" % (vx, dx, dt, cross_s))

    act(bus, seq, "stop", 1, {})
    act(bus, seq, "move", 2, {"x": 200.0, "y": 360.0})
    arrived = None
    deadline = time.time() + 4.0
    while time.time() < deadline:
        st = wait_state(bus, 1.0)
        pos = creature(st)["pos"]
        if abs(float(pos[0]) - 200.0) <= 12.0 and abs(float(pos[1]) - 360.0) <= 12.0:
            arrived = st
            break
    if arrived is None:
        fail("did not return to (200,360)")
    act(bus, seq, "stop", 2, {})

    act(
        bus,
        seq,
        "cast",
        3,
        {"skill": "fireball", "origin": [200.0, 360.0], "aim": {"dx": 1.0, "dy": 0.0}},
    )
    hit_x: Optional[float] = None
    hit_ttl: Optional[float] = None
    max_x = 200.0
    last_speed = 0.0
    expired_before_hit = False
    t_end = time.time() + 2.6
    while time.time() < t_end:
        msg = bus.recv(0.2)
        if msg is None or msg.get("type") != "state":
            continue
        projs = [e for e in msg["payload"].get("entities", []) if e.get("type") == "projectile"]
        if not projs:
            if hit_x is None and max_x > 200.0:
                expired_before_hit = True
            if hit_x is not None:
                break
            continue
        p = projs[0]
        px = float(p["pos"][0])
        max_x = max(max_x, px)
        last_speed = abs(float(p.get("vel", [0, 0])[0]))
        if px >= FIREBALL_HIT_X and hit_x is None:
            hit_x = px
            hit_ttl = float(p.get("ttl", 0.0))
            break

    if last_speed and not (FIREBALL_EXPECT - FIREBALL_TOL <= last_speed <= FIREBALL_EXPECT + FIREBALL_TOL):
        fail("fireball vel.x=%s want ~%s" % (last_speed, FIREBALL_EXPECT))
    if hit_x is None:
        fail(
            "fireball from x=200 never reached x=%s (max_x=%.1f speed=%.1f expired=%s)"
            % (FIREBALL_HIT_X, max_x, last_speed, expired_before_hit)
        )
    if hit_ttl is not None and hit_ttl <= 0.0:
        fail("fireball ttl was 0 at x=%.1f" % hit_x)
    ok(
        "fireball speed=%.1f  reached x=%.1f (gate %.0f) ttl_left=%.2f  max_x=%.1f"
        % (last_speed, hit_x, FIREBALL_HIT_X, hit_ttl or 0.0, max_x)
    )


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
    static_checks()
    ensure_imported()
    proc = bd.spawn_game(str(ROOT), "stdio", 9080)
    try:
        live_checks(bd.StdioBus(proc))
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()
    print("tune_check ok")


if __name__ == "__main__":
    main()
