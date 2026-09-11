#!/usr/bin/env python3
"""Source + boot checks for the in-engine tutorial (no mic, no model).

Proves:
  - tutorial_main() is one long function with section comments
  - no meet()/try()/exit1() beat wrappers
  - fox tutorial kit is the six fire skills
  - tools/run_tutorial.sh is Godot-only
  - --tutorial starts and prints tutorial_main start

Usage:
  python3 tools/test_tutorial.py
"""
from __future__ import annotations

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

KIT = ("fireball", "flame_dash", "magma_fall", "fire_line", "flame_bite", "heat_ward")
BEAT_FUNCS = ("meet", "try", "exit1", "fight1", "fail", "teach", "exit2", "fight2", "pact", "home")
SECTIONS = (
    "遇见",
    "试指挥",
    "出去",
    "第一场",
    "失败",
    "中间教",
    "再出去",
    "第二场",
    "契约",
    "回家",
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
    if "func tutorial_main()" not in main:
        fail("game/tutorial_main.gd missing tutorial_main()")
    for name in BEAT_FUNCS:
        if re.search(r"^func %s\(" % name, main, re.M):
            fail("tutorial_main.gd must not wrap beats as func %s()" % name)
    for sec in SECTIONS:
        if "# %s" % sec not in main:
            fail("tutorial_main() missing section comment %s" % sec)
    if "await turtle.fall()" not in main:
        fail("fight2 must call turtle.fall(), not instant-kill")
    if "play_beat" in main:
        fail("tutorial_main must not call play_beat")
    for skill in KIT:
        if "func %s(" % skill not in api:
            fail("tutorial_api missing kitsu.%s" % skill)
    if "iron_claw" in api or '"spark"' in api:
        fail("tutorial API must not expose iron_claw/spark")
    if "TUTORIAL_KIT" not in world or "--tutorial" not in world:
        fail("world.gd missing tutorial kit / --tutorial")
    if "func _drop_turtle" not in world:
        fail("turtle.fall still needs _drop_turtle")
    if "play.sh" in sh or "run.py" in sh:
        fail("run_tutorial.sh must not launch play.sh or run.py")
    if "--tutorial" not in sh or "--skip-boot" not in sh:
        fail("run_tutorial.sh must pass --skip-boot --tutorial")
    if "tools/run_tutorial.sh" not in how:
        fail("docs/how-to-run.md must document tools/run_tutorial.sh")
    ok("tutorial source: one function, six skills, Godot-only launcher")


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
    )
    err: list[str] = []
    started = False
    deadline = time.time() + 8.0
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
                break
        blob = "".join(err)
        if not started and "tutorial_main start" not in blob:
            sys.stderr.write(blob)
            fail("tutorial did not print tutorial_main start")
        if "SCRIPT ERROR" in blob or "Parse Error" in blob:
            sys.stderr.write(blob)
            fail("tutorial script error")
        ok("tutorial --tutorial boots headless")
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
    ensure_imported()
    boot_check()
    print("PASS tutorial")


if __name__ == "__main__":
    main()
