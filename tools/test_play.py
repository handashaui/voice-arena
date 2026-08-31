#!/usr/bin/env python3
"""Play-path regressions: arena map load + two-process play.sh contract.

Stdlib only. No mic, no gateway. Godot is optional for the headless boot check.
"""

from __future__ import annotations

import os
import select
import shutil
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
KEYED = ROOT / "docs" / "design" / "concept-art" / "keyed"
WORLD = ROOT / "game" / "world.gd"
PLAY = ROOT / "tools" / "play.sh"


def check(cond, msg):
    if not cond:
        raise AssertionError(msg)


def test_map_files():
    bowl = ROOT / "docs" / "design" / "arena" / "layout-f-bowl.jpg"
    check(bowl.is_file() and bowl.stat().st_size > 1000, f"missing locked F bowl {bowl}")
    poster = ROOT / "docs" / "design" / "boot" / "hey-kitsu.jpg"
    check(poster.is_file() and poster.stat().st_size > 1000, f"missing poster {poster}")
    for name in ("fox-idle.png", "owl-idle.png", "weasel-idle.png"):
        p = ROOT / "docs" / "design" / "select" / name
        check(p.is_file() and p.stat().st_size > 1000, f"missing select art {p}")
    desk = ROOT / "docs" / "design" / "desktop" / "desk.jpg"
    check(desk.is_file() and desk.stat().st_size > 1000, f"missing desktop map {desk}")
    for name in ("pixel-fox-grab-00.png", "pixel-fox-grab-01.png", "pixel-file.png"):
        p = KEYED / name
        check(p.is_file() and p.stat().st_size > 1000, f"missing grab/file art {p}")
    print("ok arena / poster / select art files")


def test_world_loads_map():
    src = WORLD.read_text(encoding="utf-8")
    check("func _build_arena" in src, "_build_arena missing")
    check("func _load_arena_map" in src, "_load_arena_map missing")
    check("layout-f-bowl.jpg" in src, "layout-f-bowl.jpg not in world.gd")
    check("func _verb_scene" in src, "_verb_scene missing")
    check("desktop/desk.jpg" in src, "desktop map not in world.gd")
    check("boot_flow.gd" in src or "BootFlow" in src, "boot flow missing")
    check('spr.name = "ArenaMap"' in src or 'name = "ArenaMap"' in src, "ArenaMap node missing")
    check("ImageTexture.create_from_image" in src, "ImageTexture path missing")
    check("Camera2D" in src, "3/4 camera missing")
    check("ANCHOR_MODE_FIXED_TOP_LEFT" in src, "camera must not center-crop the F bowl")
    check("_lock_arena_viewport" in src, "viewport lock missing")
    check("queue_free" in src, "boot overlay must free on 出战")
    load_fn = src.split("func _load_arena_map", 1)[1].split("func ", 1)[0]
    check("ColorRect" not in load_fn, "arena map loader should not be ColorRect")
    check("layout-f-bowl.jpg" in load_fn, load_fn)
    check((ROOT / "game" / "boot_flow.gd").is_file(), "game/boot_flow.gd missing")
    boot = (ROOT / "game" / "boot_flow.gd").read_text(encoding="utf-8")
    check("Hey Kitsu" in boot or "hey-kitsu" in boot, "poster lock missing")
    check("Kitsu" in boot, "fox display name Kitsu missing")
    check("出战" in boot, "select 出战 missing")
    check("PLATE_H" in boot, "top name plate height missing")
    check("PosterPlate" in boot and "SelectPlate" in boot, "named plates missing")
    check("TITLE_Y" in boot, "title y missing")
    # Chrome lives at the top of 1280x720, not mid-screen under the hero.
    check("Vector2(390, 360)" not in boot, "select name still mid-screen")
    check("SelectHero" in boot, "hero node name missing")
    print("ok world.gd arena map load path")


def test_boot_chrome_on_top():
    boot = (ROOT / "game" / "boot_flow.gd").read_text(encoding="utf-8")
    check("const PLATE_H := 80" in boot, boot)
    check("const TITLE_Y := 16" in boot, boot)
    check("START_POS := Vector2(568, 508)" in boot, "开始游戏 must stay small/low")
    check("FIGHT_POS := Vector2(540, 560)" in boot, "出战 must stay low")
    check("_top_plate" in boot, "live top plate helper missing")
    check("z_index = 10" in boot, "chrome z-order missing")
    check("_crop_banner_to_top" in boot, "poster crop missing")
    print("ok boot chrome sits at the top")


def test_play_help():
    out = subprocess.check_output([str(PLAY), "--help"], text=True)
    check("two processes" in out or "Two-process" in out or "two-process" in out.lower() or "1." in out, out)
    check("run_game.sh" in out, "help should name run_game.sh")
    check("run.py" in out, "help should name run.py")
    check("ws://127.0.0.1:9080" in out, out)
    check("mic" in out.lower(), "help should mention mic")
    print("ok play.sh --help")


def test_play_check():
    proc = subprocess.run([str(PLAY), "--check"], text=True, capture_output=True)
    out = proc.stdout + proc.stderr
    check("two-process contract" in out, out)
    check("tools/run_game.sh" in out, out)
    check("tools/run.py --bus ws" in out, out)
    check("_load_arena_map" in out, out)
    check(proc.returncode == 0, f"play.sh --check failed:\n{out}")
    print("ok play.sh --check")


def find_godot() -> str | None:
    env = os.environ.get("GODOT")
    if env and os.access(env, os.X_OK):
        return env
    home = Path.home()
    candidates = [
        shutil.which("godot"),
        str(home / ".local/opt/godot-4.7.2/Godot.app/Contents/MacOS/Godot"),
        str(home / ".local/opt/godot-4.7.2/Godot"),
        "/Applications/Godot.app/Contents/MacOS/Godot",
        "/opt/homebrew/bin/godot",
        "/usr/local/bin/godot",
    ]
    for p in candidates:
        if p and os.access(p, os.X_OK):
            return p
    return None


def ensure_class_cache(godot: str) -> None:
    cache = ROOT / "game" / ".godot" / "global_script_class_cache.cfg"
    if cache.is_file():
        return
    subprocess.check_call(
        [godot, "--headless", "--path", str(ROOT / "game"), "--import"],
        cwd=str(ROOT),
    )


def test_headless_arena_map():
    godot = find_godot()
    if not godot:
        print("skip headless arena map (no godot)")
        return
    ensure_class_cache(godot)
    proc = subprocess.Popen(
        [str(ROOT / "tools" / "run_game.sh"), "--headless", "--bus=stdio"],
        cwd=str(ROOT),
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
    )
    err_acc = ""
    try:
        fd = proc.stderr.fileno()
        t0 = time.monotonic()
        while time.monotonic() - t0 < 15:
            if proc.poll() is not None:
                leftover = proc.stderr.read() or b""
                err_acc += leftover.decode("utf-8", "replace")
                break
            r, _, _ = select.select([fd], [], [], 0.2)
            if not r:
                continue
            chunk = os.read(fd, 8192)
            if not chunk:
                continue
            err_acc += chunk.decode("utf-8", "replace")
            if "va-bus: arena map " in err_acc:
                break
        check(
            "va-bus: arena map " in err_acc,
            "headless boot did not load arena map texture:\n" + err_acc[-2000:],
        )
        check(
            "layout-f-bowl.jpg" in err_acc or "pixel-arena.jpg" in err_acc or "pixel-battlefield" in err_acc,
            "arena map path missing from log:\n" + err_acc[-2000:],
        )
        print("ok headless arena map")
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=2)


def test_boot_chrome_godot():
    godot = find_godot()
    if not godot:
        print("skip boot chrome godot (no godot)")
        return
    ensure_class_cache(godot)
    proc = subprocess.run(
        [
            godot,
            "--headless",
            "--audio-driver",
            "Dummy",
            "--path",
            str(ROOT / "game"),
            "--script",
            "res://test_play_bugs.gd",
        ],
        cwd=str(ROOT),
        text=True,
        capture_output=True,
        timeout=40,
    )
    out = (proc.stdout or "") + (proc.stderr or "")
    check("PLAY_BUGS_TEST_OK" in out, "boot/arena chrome test failed:\n" + out[-3000:])
    check("PLAY_BUGS_TEST_FAIL" not in out, out[-2000:])
    print("ok boot chrome + F-bowl via Godot")


def test_windowed_arena_map():
    """Player path: windowed Godot, not --headless. Floor log must be the F bowl."""
    godot = find_godot()
    if not godot:
        print("skip windowed arena map (no godot)")
        return
    ensure_class_cache(godot)
    proc = subprocess.Popen(
        [str(ROOT / "tools" / "run_game.sh"), "--bus=ws", "--port=19082"],
        cwd=str(ROOT),
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        env={**os.environ, "VA_SKIP_BOOT": "0"},
    )
    err_acc = ""
    try:
        fd = proc.stderr.fileno()
        t0 = time.monotonic()
        saw_map = False
        while time.monotonic() - t0 < 20:
            if proc.poll() is not None:
                leftover = proc.stderr.read() or b""
                err_acc += leftover.decode("utf-8", "replace")
                break
            r, _, _ = select.select([fd], [], [], 0.2)
            if not r:
                continue
            chunk = os.read(fd, 8192)
            if not chunk:
                continue
            err_acc += chunk.decode("utf-8", "replace")
            if "va-bus: arena map " in err_acc and "layout-f-bowl.jpg" in err_acc:
                saw_map = True
                break
        check(saw_map, "windowed boot did not load F-bowl texture:\n" + err_acc[-2000:])
        check("no arena map texture, using ColorRect floor" not in err_acc, err_acc[-1500:])
        print("ok windowed arena F-bowl texture")
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=2)


def test_play_watches_game_pid():
    src = PLAY.read_text(encoding="utf-8")
    check("--watch-pid" in src, "play.sh should pass --watch-pid to the controller")
    run_py = (ROOT / "runtime" / "loop.py").read_text(encoding="utf-8")
    check("watch-pid" in run_py or "watch_pid" in run_py, "controller missing --watch-pid")
    check("watch_pid_until_dead" in run_py, "pid watcher missing")
    print("ok play.sh watches Godot pid")


def main():
    if not os.access(PLAY, os.X_OK):
        PLAY.chmod(PLAY.stat().st_mode | 0o111)
    test_map_files()
    test_world_loads_map()
    test_boot_chrome_on_top()
    test_play_help()
    test_play_check()
    test_play_watches_game_pid()
    test_headless_arena_map()
    test_boot_chrome_godot()
    test_windowed_arena_map()
    print("all play tests passed")


if __name__ == "__main__":
    main()
