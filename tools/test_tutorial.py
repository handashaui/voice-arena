#!/usr/bin/env python3
"""Source + boot checks for the in-engine combat lab (no mic, no model).

Proves:
  - tutorial_main() is one long function with section comments
  - no meet()/try()/exit1() beat wrappers
  - fox tutorial kit is the six fire skills
  - plan_when feeds tools/if_charge_dodge.py
  - combine is a tool queue, not skill fusion
  - no turtle.enclose, no desktop files
  - tools/run_tutorial.sh is Godot-only (no play.sh / run.py)
  - --tutorial starts and prints tutorial_main start
  - stop zeros velocity
  - a fireball overlapping e1 reduces hp or stuns
  - magma or dash changes an earth_wall state
  - nest/swamp/boulder are stamped lookbook parts, not Line2D ellipses

Usage:
  python3 tools/test_tutorial.py
"""
from __future__ import annotations

import json
import os
import re
import select
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bus_drive as bd  # noqa: E402

KIT = ("flame_dash", "fireball", "magma_fall", "fire_line", "flame_bite", "heat_ward")
BEAT_FUNCS = ("meet", "try", "exit1", "fight1", "fail", "teach", "exit2", "fight2", "pact", "home")
SECTIONS = (
    "开场：整张谷",
    "一段：默认能用",
    "二段：改参数还能用",
)
BANNED_MAIN = (
    "turtle.enclose",
    "scene.desktop",
    "kitsu.bite",
    "play_beat",
    "scene=desktop",
)


def fail(msg: str) -> None:
    print("FAIL %s" % msg, flush=True)
    raise SystemExit(1)


def ok(msg: str) -> None:
    print("ok   %s" % msg, flush=True)


def source_checks() -> None:
    main = (ROOT / "game" / "tutorial_main.gd").read_text(encoding="utf-8")
    api = (ROOT / "game" / "tutorial_api.gd").read_text(encoding="utf-8")
    world = (ROOT / "game" / "world.gd").read_text(encoding="utf-8")
    sh = (ROOT / "tools" / "run_tutorial.sh").read_text(encoding="utf-8")
    how = (ROOT / "docs" / "how-to-run.md").read_text(encoding="utf-8")
    script = ROOT / "tools" / "if_charge_dodge.py"
    if "func tutorial_main()" not in main:
        fail("game/tutorial_main.gd missing tutorial_main()")
    for name in BEAT_FUNCS:
        if re.search(r"^func %s\(" % name, main, re.M):
            fail("tutorial_main.gd must not wrap beats as func %s()" % name)
    for sec in SECTIONS:
        if "# %s" % sec not in main:
            fail("tutorial_main() missing section comment %s" % sec)
    for banned in BANNED_MAIN:
        if banned in main:
            fail("tutorial_main must not use %s" % banned)
    if "cam.arena()" not in main:
        fail("opening must call cam.arena()")
    if "turtle.sleep()" not in main:
        fail("opening must call turtle.sleep()")
    if "plan_when" not in main:
        fail("tutorial_main must call plan_when")
    if "if_charge_dodge.py" not in main and "if_charge_dodge.py" not in api:
        fail("plan_when must feed tools/if_charge_dodge.py")
    if "combine(" not in main:
        fail("tutorial_main must call combine")
    if "await turtle.fall()" not in main:
        fail("lab must call turtle.fall(), not instant-kill as the only turtle beat")
    if "turtle.charge" not in main or "turtle.shell" not in main or "turtle.peek" not in main:
        fail("lab must use turtle charge/shell/peek")
    if "interact(" not in main:
        fail("tutorial_main must interact with an existing object")
    for skill in KIT:
        if skill not in main:
            fail("tutorial_main missing default cast %s" % skill)
        if "func %s(" % skill not in api:
            fail("tutorial_api missing kitsu.%s" % skill)
    if "iron_claw" in api or '"spark"' in api:
        fail("tutorial API must not expose iron_claw/spark")
    if "tool queue" not in api and "combine_queue" not in api:
        fail("combine must be a tool queue, not skill fusion")
    if "TUTORIAL_KIT" not in world or "--tutorial" not in world:
        fail("world.gd missing tutorial kit / --tutorial")
    if "func _drop_turtle" not in world:
        fail("turtle.fall still needs _drop_turtle")
    if "kind == \"earth_wall\"" not in world and "kind == 'earth_wall'" not in world:
        fail("interact must handle pocket earth_wall")
    if "play.sh" in sh or "run.py" in sh:
        fail("run_tutorial.sh must not launch play.sh or run.py")
    if "--tutorial" not in sh or "--skip-boot" not in sh:
        fail("run_tutorial.sh must pass --skip-boot --tutorial")
    if "tools/run_tutorial.sh" not in how:
        fail("docs/how-to-run.md must document tools/run_tutorial.sh")
    if not script.is_file():
        fail("missing tools/if_charge_dodge.py")
    src = script.read_text(encoding="utf-8")
    if "boss_charges" not in src or "flame_dash" not in src:
        fail("if_charge_dodge.py must read boss_charges and cast flame_dash")
    valley = (ROOT / "game" / "valley_map.gd").read_text(encoding="utf-8")
    if "Line2D.new(" in valley or "Polygon2D.new(" in valley:
        fail("valley_map nest pieces must not be Line2D / Polygon2D placeholders")
    if "attach_stamp" not in valley or "res://assets/map" not in valley:
        fail("nest / swamp / boulder pad must stamp lookbook parts")
    if "valley-rest" in valley:
        fail("do not import valley-rest.png as the arena texture")
    if "_oval_sprite" in valley:
        fail("valley_map must not draw nest/swamp/boulder as ellipses")
    creature = (ROOT / "game" / "creature.gd").read_text(encoding="utf-8")
    stop_fn = creature.split("func apply_stop()", 1)[-1].split("func ", 1)[0]
    if "finish_dash" not in stop_fn:
        fail("apply_stop must end an in-flight dash")
    if "velocity = Vector2.ZERO" not in stop_fn:
        fail("apply_stop must zero velocity")
    if "turtle.position" not in main:
        fail("lab combat casts must aim at the turtle, not a blind Vector2.RIGHT")
    if "scorch_line" not in world:
        fail("fire_line must scorch the ground")
    if "soften_basin" not in world:
        fail("swamp must soften the brick basin")
    if "smash_pad" not in world:
        fail("boulder must smash the brick pad")
    make = world.split("func _make_object_node", 1)[-1].split("func ", 1)[0]
    if "_oval_sprite" in make and ("kind == \"swamp\"" in make or "kind == \"boulder\"" in make):
        swamp_branch = make.split("kind == \"swamp\"", 1)[-1].split("elif", 1)[0]
        boulder_branch = make.split("kind == \"boulder\"", 1)[-1].split("elif", 1)[0]
        if "_oval_sprite" in swamp_branch or "_oval_sprite" in boulder_branch:
            fail("swamp/boulder object nodes must not be oval sprites")
    ok("tutorial source: combat lab, six skills, plan_when script, Godot-only launcher")


def script_check() -> None:
    event = {
        "event": "boss_charges",
        "kind": "creature_sense",
        "c1": [1020.0, 410.0],
        "e1": [980.0, 360.0],
        "nest_rock": [1060.0, 430.0],
    }
    r = subprocess.run(
        [sys.executable, str(ROOT / "tools" / "if_charge_dodge.py"), "--event", json.dumps(event)],
        capture_output=True,
        text=True,
        timeout=8,
    )
    if r.returncode != 0:
        sys.stderr.write(r.stdout or "")
        sys.stderr.write(r.stderr or "")
        fail("if_charge_dodge.py rc=%s" % r.returncode)
    line = (r.stdout or "").strip().splitlines()[-1]
    try:
        action = json.loads(line)
    except json.JSONDecodeError:
        fail("if_charge_dodge.py stdout not JSON: %s" % (r.stdout or "")[:200])
    if action.get("name") != "cast" or action.get("skill") != "flame_dash":
        fail("dodge action must be cast flame_dash, got %s" % action)
    if "dx" not in action or "dy" not in action:
        fail("dodge action missing dx,dy: %s" % action)
    if abs(float(action["dx"])) < 0.01 and abs(float(action["dy"])) < 0.01:
        fail("dodge dir is zero: %s" % action)
    ok("if_charge_dodge.py prints a flame_dash off the charge line")


def creature(st: dict, eid: str = "c1") -> dict:
    ents = {e["id"]: e for e in st.get("payload", {}).get("entities", [])}
    if eid not in ents:
        fail("no entity %s in state" % eid)
    return ents[eid]


def objects_by_id(st: dict) -> dict:
    return {o["id"]: o for o in st.get("payload", {}).get("objects", []) if "id" in o}


def wait_state(bus, timeout: float = 8.0) -> dict:
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        msg = bus.recv(max(0.05, deadline - time.time()))
        if msg is None:
            continue
        last = msg
        if msg.get("type") == "state":
            return msg
    fail("timeout waiting for state last=%s" % last)
    raise SystemExit(1)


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
    return ack


def vel_len(row: dict) -> float:
    v = row.get("vel") or [0, 0]
    return (float(v[0]) ** 2 + float(v[1]) ** 2) ** 0.5


def feel_checks() -> None:
    proc = bd.spawn_game(str(ROOT), "stdio", 9080, extra=["--skip-boot", "--no-boss-ai"])
    try:
        bus = bd.StdioBus(proc)
        seq = [0]
        hid = "c-000001"
        bus.send(bd.envelope("hello", hid, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "fox"}))
        hello = bd.wait_type(bus, "hello_ok", 30.0)
        if hello.get("id") != hid:
            fail("hello_ok id=%s" % hello.get("id"))
        st = wait_state(bus, 8.0)
        e1 = creature(st, "e1")
        if float(e1.get("hp") or 0) <= 0:
            fail("e1 should be hittable at spawn hp=%s" % e1.get("hp"))

        act(bus, seq, "move", 1, {"x": 220.0, "y": 360.0})
        time.sleep(0.18)
        st = wait_state(bus, 2.0)
        if vel_len(creature(st, "c1")) < 20.0:
            fail("point-move did not start vel=%s" % creature(st, "c1").get("vel"))
        act(bus, seq, "stop", 2, {})
        time.sleep(0.12)
        st = wait_state(bus, 2.0)
        row = creature(st, "c1")
        if vel_len(row) > 8.0:
            fail("stop did not zero vel: %s state=%s" % (row.get("vel"), row.get("state")))
        if str(row.get("state")) == "moving":
            fail("stop left cstate=moving")
        ok("stop zeros velocity")

        act(bus, seq, "interact", 3, {"target": "pocket-wall-e", "intent": "smash"})
        time.sleep(0.2)
        act(bus, seq, "cast", 4, {"skill": "magma_fall", "aim": {"x": 299.0, "y": 400.0}})
        melted = False
        gapped = False
        deadline = time.time() + 2.4
        last_objs = objects_by_id(st)
        while time.time() < deadline:
            st = wait_state(bus, 0.6)
            last_objs = objects_by_id(st)
            east = last_objs.get("pocket-wall-e") or {}
            if east.get("state") in ("melted", "gap", "smashed"):
                melted = east.get("state") == "melted"
                gapped = east.get("state") == "gap"
                break
        if not (melted or gapped):
            fail("smash/magma did not change pocket-wall-e have=%s" % last_objs.get("pocket-wall-e"))
        ok("earth_wall state changed to %s" % (last_objs.get("pocket-wall-e") or {}).get("state"))

        act(bus, seq, "move", 5, {"x": 900.0, "y": 360.0})
        deadline = time.time() + 6.0
        pos = creature(st, "c1").get("pos")
        while time.time() < deadline:
            st = wait_state(bus, 0.6)
            pos = creature(st, "c1").get("pos")
            if float(pos[0]) > 820.0:
                break
        act(bus, seq, "stop", 6, {})
        st = wait_state(bus, 2.0)
        hp0 = float(creature(st, "e1").get("hp") or 0)
        act(bus, seq, "cast", 7, {"skill": "fireball", "aim": {"x": 980.0, "y": 360.0}})
        hit = False
        deadline = time.time() + 2.4
        last_e1 = creature(st, "e1")
        while time.time() < deadline:
            msg = bus.recv(0.12)
            if msg is None or msg.get("type") != "state":
                continue
            last_e1 = creature(msg, "e1")
            hp = float(last_e1.get("hp") or hp0)
            if hp < hp0 - 0.5 or str(last_e1.get("state")) == "stunned":
                hit = True
                break
        if not hit:
            fail("fireball overlapping e1 did nothing hp=%s->%s state=%s" % (
                hp0, last_e1.get("hp"), last_e1.get("state")))
        ok("fireball overlapping e1 hp %s -> %s state=%s" % (hp0, last_e1.get("hp"), last_e1.get("state")))
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()


def ensure_imported() -> None:
    cache = ROOT / "game" / ".godot" / "global_script_class_cache.cfg"
    godot = bd.find_godot()
    print("importing Godot project")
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


def boot_check() -> None:
    godot = bd.find_godot()
    env = os.environ.copy()
    env["VA_PYTHON"] = sys.executable
    cmd = [
        godot,
        "--headless",
        "--audio-driver",
        "Dummy",
        "--path",
        str(ROOT / "game"),
        "--",
        "--bus=stdio",
        "--port=9080",
        "--skip-boot",
        "--no-boss-ai",
        "--tutorial",
    ]
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
        env=env,
    )
    err: list[str] = []
    started = False
    dodged = False
    done = False
    deadline = time.time() + 120.0
    try:
        while time.time() < deadline:
            if proc.poll() is not None:
                rest = proc.stderr.read() if proc.stderr else ""
                if rest:
                    err.append(rest)
                break
            ready, _, _ = select.select([proc.stderr], [], [], 0.2)
            if not ready:
                continue
            line = proc.stderr.readline() if proc.stderr else ""
            if not line:
                continue
            err.append(line)
            if "tutorial_main start" in line:
                started = True
            if "plan_when dodge" in line:
                dodged = True
            if "tutorial_main done" in line:
                done = True
                break
        blob = "".join(err)
        if not started and "tutorial_main start" not in blob:
            sys.stderr.write(blob)
            fail("tutorial did not print tutorial_main start")
        if "SCRIPT ERROR" in blob or "Parse Error" in blob:
            sys.stderr.write(blob)
            fail("tutorial script error")
        ok("tutorial --tutorial boots headless")
        if not done and "tutorial_main done" not in blob:
            sys.stderr.write(blob[-4000:])
            fail("tutorial did not finish tutorial_main")
        ok("tutorial_main finished headless")
        if not dodged and "plan_when dodge" not in blob:
            sys.stderr.write(blob[-4000:])
            fail("plan_when did not run if_charge_dodge dodge")
        ok("plan_when dodge ran during the charge")
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()


def main() -> None:
    os.chdir(ROOT)
    source_checks()
    script_check()
    ensure_imported()
    feel_checks()
    boot_check()
    print("PASS tutorial")


if __name__ == "__main__":
    main()
