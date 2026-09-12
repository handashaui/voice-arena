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
    deadline = time.time() + 90.0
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
    boot_check()
    print("PASS tutorial")


if __name__ == "__main__":
    main()
