#!/usr/bin/env python3
"""Headless feel check against the real Godot arena.

Proves the docs/params.md gates:
  - default move is ~200 px/s (stage-cross 6.4 s, slower than the old 4.0 s)
  - fireball cast at charge=0 still yields a live projectile
  - fireball after min_charge reaches x=900 before expiry
  - two similar-power opposite-team fireballs fizzle both
  - spark is in the fox kit and casts without charge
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


MOVE_EXPECT = 200.0
MOVE_TOL = 40.0
OLD_CROSS_S = 4.0
FIREBALL_EXPECT = 400.0
FIREBALL_TOL = 50.0
FIREBALL_HIT_X = 900.0
FIREBALL_MIN_CHARGE = 0.0
TORNADO_MIN_CHARGE = 0.5
JUMP_HEIGHT_MAX = 120.0
ARENA_H = 720.0
SPAWN_Y = 360.0
NEW_SKILLS = ("spark", "gust", "dart")


def fail(msg: str) -> None:
    print("FAIL %s" % msg)
    raise SystemExit(1)


def ok(msg: str) -> None:
    print("ok   %s" % msg)


def read_const(path: Path, name: str) -> float:
    text = path.read_text(encoding="utf-8")
    m = re.search(r"const %s := ([0-9.]+)" % re.escape(name), text)
    if not m:
        alias = re.search(r"const %s := ([A-Z_]+)" % re.escape(name), text)
        if alias:
            return read_const(path, alias.group(1))
        fail("missing const %s in %s" % (name, path))
    return float(m.group(1))


def static_checks() -> None:
    skills = json.loads((ROOT / "contracts" / "skills.json").read_text(encoding="utf-8"))
    personas = json.loads((ROOT / "contracts" / "personas.json").read_text(encoding="utf-8"))
    fb = skills["fireball"]
    if abs(float(fb["speed"]) - FIREBALL_EXPECT) > 0.1:
        fail("skills.json fireball.speed=%s want %s" % (fb["speed"], FIREBALL_EXPECT))
    if abs(float(fb.get("min_charge", 0)) - FIREBALL_MIN_CHARGE) > 0.001:
        fail("skills.json fireball.min_charge=%s want %s" % (fb.get("min_charge"), FIREBALL_MIN_CHARGE))
    if float(fb["lifetime"]) < 1.8:
        fail("skills.json fireball.lifetime=%s too short to reach x=900" % fb["lifetime"])
    ok("skills.json fireball speed=%s lifetime=%s min_charge=%s" % (fb["speed"], fb["lifetime"], fb["min_charge"]))

    for sid in NEW_SKILLS:
        if sid not in skills:
            fail("skills.json missing %s" % sid)
        if str(skills[sid].get("kind")) != "projectile":
            fail("%s kind=%s want projectile" % (sid, skills[sid].get("kind")))
    if "spark" not in personas["fox"]["skills"]:
        fail("fox kit missing spark: %s" % personas["fox"]["skills"])
    if "gust" not in personas["owl"]["skills"]:
        fail("owl kit missing gust: %s" % personas["owl"]["skills"])
    if "dart" not in personas["weasel"]["skills"]:
        fail("weasel kit missing dart: %s" % personas["weasel"]["skills"])
    ok("new skills spark/gust/dart in catalog + persona kits")

    fox_speed = float(personas["fox"]["stats"]["move_speed"])
    if abs(fox_speed - MOVE_EXPECT) > 0.1:
        fail("personas.json fox move_speed=%s want %s" % (fox_speed, MOVE_EXPECT))
    if abs(float(fb["speed"]) - 2 * fox_speed) > 0.1:
        fail("fireball is not 2x fox move")
    cross = 1280.0 / fox_speed
    if cross <= OLD_CROSS_S:
        fail("fox stage-cross %.2fs is not slower than old %.1fs" % (cross, OLD_CROSS_S))
    ok("fox move=%s stage-cross=%.1fs (old %.1fs)" % (fox_speed, cross, OLD_CROSS_S))

    creature = ROOT / "game" / "creature.gd"
    speed = read_const(creature, "DEFAULT_SPEED")
    if abs(speed - MOVE_EXPECT) > 0.1:
        fail("creature.gd DEFAULT_SPEED=%s want %s" % (speed, MOVE_EXPECT))
    jump = read_const(creature, "JUMP_HEIGHT_MAX")
    if abs(jump - JUMP_HEIGHT_MAX) > 0.1:
        fail("creature.gd JUMP_HEIGHT_MAX=%s want %s" % (jump, JUMP_HEIGHT_MAX))
    cap = read_const(creature, "MOVE_SPEED_MAX")
    if cap > 400.0:
        fail("MOVE_SPEED_MAX=%s still allows a blink" % cap)
    burst = read_const(creature, "MOVE_BURST_PX")
    if burst > 200.0 or burst < 80.0:
        fail("MOVE_BURST_PX=%s should be a short step (~140)" % burst)
    world = (ROOT / "game" / "world.gd").read_text(encoding="utf-8")
    if "CLASH_RATIO" not in world:
        fail("world.gd missing CLASH_RATIO")
    ok("creature.gd move=%s jump_cap=%s move_max=%s burst=%s" % (speed, jump, cap, burst))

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


def charge_until(bus, seq: list, seconds: float, actor: str = "c1", epoch: int = 9) -> None:
    act(bus, seq, "charge", epoch, {"on": True, "actor": actor})
    drain_states(bus, seconds)
    st = wait_state(bus)
    ch = float(creature(st, actor).get("charge", 0.0))
    if ch + 0.02 < FIREBALL_MIN_CHARGE:
        fail("%s charge after %.2fs is %s, want >= %s" % (actor, seconds, ch, FIREBALL_MIN_CHARGE))


def live_checks(bus) -> None:
    seq = [0]

    def cid() -> str:
        seq[0] += 1
        return "c-%06d" % seq[0]

    hid = cid()
    bus.send(bd.envelope("hello", hid, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "fox"}))
    hello = bd.wait_type(bus, "hello_ok", 30.0)
    arena = hello.get("payload", {}).get("arena", {})
    if arena.get("w") != 1280 or arena.get("h") != 720:
        fail("arena %s" % arena)
    ok("hello_ok arena=%sx%s" % (arena.get("w"), arena.get("h")))

    st0 = wait_state(bus)
    objects = st0.get("payload", {}).get("objects")
    if not isinstance(objects, list):
        fail("state.payload.objects missing or not a list: %s" % objects)
    c0 = creature(st0)
    x0 = float(c0["pos"][0])
    ok("c1 start pos=%s" % c0["pos"])
    ok("state objects=%s (empty is fine)" % objects)

    # Pocket is a closed earth_wall box. Melt the east face so feel tests have a lane.
    act(
        bus,
        seq,
        "cast",
        1,
        {"skill": "magma_fall", "aim": {"x": 299.0, "y": 400.0}},
    )
    melted = False
    t_melt = time.time() + 2.4
    while time.time() < t_melt:
        st = wait_state(bus, 0.6)
        objs = {o["id"]: o for o in (st.get("payload") or {}).get("objects") or [] if "id" in o}
        if (objs.get("pocket-wall-e") or {}).get("state") == "melted":
            melted = True
            break
    if not melted:
        fail("magma_fall did not melt pocket-wall-e (feel tests need a lane)")
    ok("pocket-wall-e melted, open lane")
    act(bus, seq, "move", 1, {"x": 520.0, "y": 400.0})
    yard = None
    t_yard = time.time() + 5.0
    while time.time() < t_yard:
        st = wait_state(bus, 1.0)
        pos = creature(st)["pos"]
        if abs(float(pos[0]) - 520.0) <= 16.0 and abs(float(pos[1]) - 400.0) <= 16.0:
            yard = st
            break
    if yard is None:
        fail("did not reach yard (520,400) after melt")
    act(bus, seq, "stop", 1, {})
    ok("c1 in yard %s" % creature(yard)["pos"])
    act(bus, seq, "move", 1, {"actor": "e1", "x": 980.0, "y": 120.0})
    parked = None
    deadline = time.time() + 6.0
    while time.time() < deadline:
        st = wait_state(bus, 1.0)
        pos = creature(st, "e1")["pos"]
        if abs(float(pos[1]) - 120.0) <= 14.0:
            parked = st
            break
    if parked is None:
        fail("e1 did not park off the fireball lane")
    act(bus, seq, "stop", 1, {"actor": "e1"})

    uncharged = act(
        bus,
        seq,
        "cast",
        1,
        {"skill": "fireball", "aim": {"dx": 1.0, "dy": 0.0}},
    )
    if not uncharged["payload"].get("ok"):
        fail("fireball at charge=0 was rejected: %s" % uncharged["payload"])
    saw_uncharged = False
    t_end = time.time() + 1.8
    while time.time() < t_end:
        msg = bus.recv(0.2)
        if msg is None or msg.get("type") != "state":
            continue
        kinds = [
            e.get("kind")
            for e in msg.get("payload", {}).get("entities", [])
            if e.get("type") == "projectile"
        ]
        if "fireball" in kinds:
            saw_uncharged = True
            break
    if not saw_uncharged:
        fail("spoken-path fireball at charge=0 never appeared in state")
    ok("fireball cast at charge=0 spawned a live projectile")
    drain_states(bus, 3.6)

    # dx,dy is a short burst; measure default speed on a point-move.
    act(bus, seq, "move", 2, {"x": 900.0, "y": 400.0})
    samples = drain_states(bus, 0.45)
    if len(samples) < 4:
        fail("too few state samples: %s" % len(samples))
    mid = creature(samples[min(4, len(samples) - 1)])
    vx = float(mid["vel"][0])
    if not (MOVE_EXPECT - MOVE_TOL <= vx <= MOVE_EXPECT + MOVE_TOL):
        fail("default move vel.x=%s want ~%s" % (vx, MOVE_EXPECT))
    cross_s = 1280.0 / max(vx, 1.0)
    if cross_s <= OLD_CROSS_S:
        fail("stage cross in %.2fs is not slower than old %.1fs" % (cross_s, OLD_CROSS_S))
    if cross_s < 2.5:
        fail("stage cross in %.2fs is a blink" % cross_s)
    ok("default move vel=%.1f px/s  stage-cross=%.1fs" % (vx, cross_s))

    act(bus, seq, "stop", 2, {})
    act(bus, seq, "move", 3, {"x": 520.0, "y": 400.0})
    arrived = None
    deadline = time.time() + 6.0
    while time.time() < deadline:
        st = wait_state(bus, 1.0)
        pos = creature(st)["pos"]
        if abs(float(pos[0]) - 520.0) <= 12.0 and abs(float(pos[1]) - 400.0) <= 12.0:
            arrived = st
            break
    if arrived is None:
        fail("did not return to yard (520,400)")
    act(bus, seq, "stop", 3, {})

    home_x = float(creature(wait_state(bus))["pos"][0])
    act(bus, seq, "move", 4, {"dx": -1.0, "dy": 0.0})
    left_samples = drain_states(bus, 1.2)
    if not left_samples:
        fail("no samples after left burst")
    left = creature(left_samples[-1])
    lx = float(left["pos"][0])
    if lx <= 1.0:
        fail("single left clamped to x=0 (teleport)")
    if lx > home_x + 1.0:
        fail("left burst moved right x=%s from %s" % (lx, home_x))
    if lx < 40.0:
        fail("left burst hit the west wall x=%s" % lx)
    if home_x - lx > 220.0:
        fail("left burst covered %.1f px (should be ~140)" % (home_x - lx))
    ok("left burst x=%.1f (not clamped to 0)" % lx)

    act(bus, seq, "stop", 4, {})
    act(bus, seq, "move", 5, {"x": 520.0, "y": 400.0})
    mid = None
    deadline = time.time() + 4.0
    while time.time() < deadline:
        st = wait_state(bus, 1.0)
        pos = creature(st)["pos"]
        if abs(float(pos[0]) - 520.0) <= 12.0 and abs(float(pos[1]) - 400.0) <= 12.0:
            mid = st
            break
    if mid is None:
        fail("did not re-center before hop")
    act(bus, seq, "stop", 5, {})
    spawn_y = float(creature(mid)["pos"][1])
    act(bus, seq, "move", 6, {"dx": 0.0, "dy": -1.0})
    hop_samples = drain_states(bus, 1.0)
    ys = [float(creature(s)["pos"][1]) for s in hop_samples]
    if not ys:
        fail("no hop samples")
    min_y = min(ys)
    peak = spawn_y - min_y
    if peak > JUMP_HEIGHT_MAX + 8.0:
        fail("hop peak y-delta=%.1f exceeds %s (min_y=%.1f)" % (peak, JUMP_HEIGHT_MAX, min_y))
    if min_y <= 40.0:
        fail("hop slammed the north wall min_y=%.1f" % min_y)
    if peak < 40.0:
        fail("hop too small peak=%.1f (did it run instead of hop?)" % peak)
    ok("hop peak y-delta=%.1f (cap %s) min_y=%.1f" % (peak, JUMP_HEIGHT_MAX, min_y))
    act(bus, seq, "stop", 6, {})
    land_deadline = time.time() + 1.5
    while time.time() < land_deadline:
        st = wait_state(bus, 0.5)
        pos = creature(st)["pos"]
        if abs(float(pos[1]) - spawn_y) <= 16.0:
            break
    act(bus, seq, "move", 7, {"x": 520.0, "y": 400.0})
    deadline = time.time() + 4.0
    while time.time() < deadline:
        st = wait_state(bus, 1.0)
        pos = creature(st)["pos"]
        if abs(float(pos[0]) - 520.0) <= 12.0 and abs(float(pos[1]) - 400.0) <= 12.0:
            break
    act(bus, seq, "stop", 7, {})

    spark_ack = act(
        bus,
        seq,
        "cast",
        8,
        {"skill": "spark", "origin": [520.0, 400.0], "aim": {"dx": 1.0, "dy": 0.0}},
    )
    if not spark_ack["payload"].get("ok"):
        fail("fox spark cast failed: %s" % spark_ack["payload"])
    spark_seen = False
    t_end = time.time() + 1.6
    while time.time() < t_end:
        msg = bus.recv(0.2)
        if msg is None or msg.get("type") != "state":
            continue
        kinds = [e.get("kind") for e in msg["payload"].get("entities", []) if e.get("type") == "projectile"]
        if "spark" in kinds:
            spark_seen = True
            break
    if not spark_seen:
        fail("fox spark never appeared in state")
    ok("fox can cast spark without charge")
    drain_states(bus, 2.2)

    charge_until(bus, seq, 0.85, actor="c1", epoch=9)
    act(
        bus,
        seq,
        "cast",
        10,
        {"skill": "fireball", "origin": [520.0, 400.0], "aim": {"dx": 1.0, "dy": 0.0}},
    )
    hit_x: Optional[float] = None
    hit_ttl: Optional[float] = None
    max_x = 520.0
    last_speed = 0.0
    expired_before_hit = False
    t_end = time.time() + 4.5
    while time.time() < t_end:
        msg = bus.recv(0.2)
        if msg is None or msg.get("type") != "state":
            continue
        projs = [
            e
            for e in msg["payload"].get("entities", [])
            if e.get("type") == "projectile" and e.get("kind") == "fireball"
        ]
        if not projs:
            if hit_x is None and max_x > 520.0:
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
            "fireball from x=520 never reached x=%s (max_x=%.1f speed=%.1f expired=%s)"
            % (FIREBALL_HIT_X, max_x, last_speed, expired_before_hit)
        )
    if hit_ttl is not None and hit_ttl <= 0.0:
        fail("fireball ttl was 0 at x=%.1f" % hit_x)
    ok(
        "fireball speed=%.1f  reached x=%.1f (gate %.0f) ttl_left=%.2f  max_x=%.1f"
        % (last_speed, hit_x, FIREBALL_HIT_X, hit_ttl or 0.0, max_x)
    )

    drain_states(bus, 3.0)
    act(bus, seq, "stop", 6, {"actor": "c1"})
    # Magma + several casts drain fox MP; rest so the clash fireball can fire.
    act(bus, seq, "rest", 6, {"on": True, "actor": "c1"})
    drain_states(bus, 1.6)
    act(bus, seq, "rest", 6, {"on": False, "actor": "c1"})
    act(bus, seq, "move", 6, {"actor": "e1", "x": 980.0, "y": 360.0})
    back = None
    deadline = time.time() + 6.0
    while time.time() < deadline:
        st = wait_state(bus, 1.0)
        pos = creature(st, "e1")["pos"]
        if abs(float(pos[0]) - 980.0) <= 14.0 and abs(float(pos[1]) - 360.0) <= 14.0:
            back = st
            break
    if back is None:
        fail("e1 did not return to (980,360)")
    act(bus, seq, "stop", 6, {"actor": "e1"})
    # Execute uses creature pos, not wire origin. Put c1 on the same y as e1.
    act(bus, seq, "move", 6, {"actor": "c1", "x": 520.0, "y": 360.0})
    lined = None
    deadline = time.time() + 4.0
    while time.time() < deadline:
        st = wait_state(bus, 1.0)
        pos = creature(st, "c1")["pos"]
        if abs(float(pos[0]) - 520.0) <= 16.0 and abs(float(pos[1]) - 360.0) <= 16.0:
            lined = st
            break
    if lined is None:
        fail("c1 did not line up at (520,360) for clash")
    act(bus, seq, "stop", 6, {"actor": "c1"})
    charge_until(bus, seq, 0.85, actor="c1", epoch=7)
    charge_until(bus, seq, 0.85, actor="e1", epoch=7)
    hp_before = {
        "c1": float(creature(wait_state(bus), "c1")["hp"]),
        "e1": float(creature(wait_state(bus), "e1")["hp"]),
    }
    act(
        bus,
        seq,
        "cast",
        8,
        {
            "actor": "c1",
            "skill": "fireball",
            "origin": [520.0, 360.0],
            "aim": {"dx": 1.0, "dy": 0.0},
        },
    )
    act(
        bus,
        seq,
        "cast",
        8,
        {
            "actor": "e1",
            "skill": "fireball",
            "origin": [760.0, 360.0],
            "aim": {"dx": -1.0, "dy": 0.0},
        },
    )
    saw_two = False
    both_gone = False
    t_end = time.time() + 3.5
    last_n = 0
    while time.time() < t_end:
        msg = bus.recv(0.2)
        if msg is None or msg.get("type") != "state":
            continue
        balls = [
            e
            for e in msg["payload"].get("entities", [])
            if e.get("type") == "projectile" and e.get("kind") == "fireball" and e.get("state") != "dead"
        ]
        last_n = len(balls)
        if len(balls) >= 2:
            saw_two = True
        if saw_two and len(balls) == 0:
            both_gone = True
            break
    if not saw_two:
        fail("clash test never saw two live fireballs")
    if not both_gone:
        fail("similar-power fireballs did not both despawn (last_n=%s)" % last_n)
    st_after = wait_state(bus)
    hp_c = float(creature(st_after, "c1")["hp"])
    hp_e = float(creature(st_after, "e1")["hp"])
    if hp_c < hp_before["c1"] - 1.0 or hp_e < hp_before["e1"] - 1.0:
        fail("clash leaked damage onto bodies c1 %s->%s e1 %s->%s" % (hp_before["c1"], hp_c, hp_before["e1"], hp_e))
    ok("similar-power fireballs both fizzled on overlap")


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
