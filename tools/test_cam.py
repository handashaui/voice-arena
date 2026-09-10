#!/usr/bin/env python3
"""Headless tutorial-camera checks against the real Godot arena.

Proves:
  - start in pocket_tight (pit framed, nest not in view)
  - after pull_out, cam is full_arena and the nest marker is in view
  - after push_in, cam is pocket_tight again
  - no new va-bus verb; world keeps ticking; camera does not follow c1

Usage:
  python3 tools/test_cam.py
"""
from __future__ import annotations

import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bus_drive as bd  # noqa: E402

ARENA_W = 1280.0
ARENA_H = 720.0
NEST = (980.0, 360.0)
POCKET = (220.0, 400.0)


def fail(msg: str) -> None:
    print("FAIL %s" % msg)
    raise SystemExit(1)


def ok(msg: str) -> None:
    print("ok   %s" % msg)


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


def wait_cam(bus, inbox: list, want: str, timeout: float = 8.0) -> dict:
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        st = wait_state(bus, inbox, max(0.2, deadline - time.time()))
        last = st
        cam = (st.get("payload") or {}).get("cam")
        if cam == want:
            return st
    fail("timeout waiting for cam=%s last=%s" % (want, (last or {}).get("payload", {}).get("cam")))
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
    if not expect_ok and ok_flag:
        fail("ack %s unexpectedly ok: %s" % (verb, ack["payload"]))
    return ack


def view_rect(st: dict) -> tuple[float, float, float, float]:
    p = st.get("payload") or {}
    zoom = float(p.get("cam_zoom") or 1.0)
    pos = p.get("cam_pos") or [0.0, 0.0]
    w = ARENA_W / max(zoom, 0.001)
    h = ARENA_H / max(zoom, 0.001)
    x = float(pos[0])
    y = float(pos[1])
    return (x, y, x + w, y + h)


def in_view(st: dict, pt: tuple[float, float], pad: float = 8.0) -> bool:
    x0, y0, x1, y1 = view_rect(st)
    return (x0 - pad) <= pt[0] <= (x1 + pad) and (y0 - pad) <= pt[1] <= (y1 + pad)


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


def _const_float(src: str, name: str) -> float:
    m = re.search(r"const %s := ([0-9.]+)" % re.escape(name), src)
    if not m:
        fail("%s missing" % name)
    return float(m.group(1))


def source_checks() -> None:
    director = (ROOT / "game" / "camera_director.gd").read_text(encoding="utf-8")
    world = (ROOT / "game" / "world.gd").read_text(encoding="utf-8")
    record = (ROOT / "tools" / "record_skill.sh").read_text(encoding="utf-8")

    if "class_name CameraDirector" not in director:
        fail("camera_director.gd missing class_name CameraDirector")
    for recipe in ("pocket_tight", "pull_out", "push_in", "full_arena"):
        if '"%s"' % recipe not in director:
            fail("recipe %s missing from camera_director.gd" % recipe)
    zoom = _const_float(director, "POCKET_ZOOM")
    if not 2.0 <= zoom <= 2.2:
        fail("POCKET_ZOOM %s not in 2.0-2.2" % zoom)
    pull = _const_float(director, "PULL_SECS")
    if not 1.2 <= pull <= 1.6:
        fail("PULL_SECS %s not in 1.2-1.6" % pull)
    if "func _physics_process" in director or "func _process" in director:
        fail("camera director must not tick-follow a creature")
    if "creatures[" in director or 'get("c1")' in director:
        fail("camera director must not read c1")
    if "paused = true" in director:
        fail("camera director must not pause the tree")
    ok("camera_director recipes zoom=%.1f pull=%.1fs" % (zoom, pull))

    if "func play_cam" not in world:
        fail("world.play_cam missing")
    if 'payload["cam"]' not in world:
        fail("state.payload.cam missing")
    verbs = re.search(r"const VERBS := \[.*?\]", world, re.S)
    if not verbs:
        fail("VERBS missing")
    if '"cam"' in verbs.group(0):
        fail("do not add a cam verb")
    if "play_cam(\"pull_out\")" not in world:
        fail("east-wall melt/gap must play pull_out")
    if "play_cam(\"push_in\")" not in world:
        fail("wall restore must play push_in")
    if "get_tree().paused = true" in world.replace("if get_tree().paused:\n\t\tget_tree().paused = false", ""):
        pass
    clip = _func_body(world, "func _start_kit_clip")
    if '"pull_out"' not in clip or '"push_in"' not in clip:
        fail("kit-clip pull_out/push_in missing")
    if "set_bars_visible(false)" not in clip:
        fail("kit clip must hide HP/MP bars")
    if "_hud.visible = false" not in clip:
        fail("kit clip must hide HUD")
    ok("world play_cam + payload.cam; no new verb")

    if "pull_out" not in record or "push_in" not in record:
        fail("record_skill.sh must list pull_out and push_in")
    ok("record_skill.sh lists pull_out and push_in")


def live_checks(bus) -> None:
    inbox: list = []
    seq = [0]
    hid = "c-000001"
    bus.send(bd.envelope("hello", hid, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "fox"}))
    hello = bd.wait_type(bus, "hello_ok", 30.0)
    if hello.get("id") != hid:
        fail("hello_ok id=%s" % hello.get("id"))
    ok("hello_ok")

    st = wait_state(bus, inbox, 8.0)
    cam = (st.get("payload") or {}).get("cam")
    if cam != "pocket_tight":
        fail("start cam=%s want pocket_tight" % cam)
    markers = (st.get("payload") or {}).get("markers") or {}
    nest = markers.get("nest") or list(NEST)
    nest_pt = (float(nest[0]), float(nest[1]))
    if in_view(st, nest_pt):
        fail("nest should not be in pocket_tight view rect=%s nest=%s" % (view_rect(st), nest_pt))
    dt0 = float((st.get("payload") or {}).get("dt") or 0.0)
    if dt0 <= 0.0:
        fail("world not ticking dt=%s" % dt0)
    ok("start pocket_tight nest_out=%s dt=%s" % (nest_pt, dt0))

    act(
        bus,
        seq,
        "cast",
        1,
        {"skill": "magma_fall", "aim": {"x": 299.0, "y": 400.0}},
    )
    st = wait_cam(bus, inbox, "full_arena", 6.0)
    if not in_view(st, nest_pt):
        fail("nest not in view after pull_out rect=%s nest=%s cam=%s zoom=%s pos=%s" % (
            view_rect(st),
            nest_pt,
            (st.get("payload") or {}).get("cam"),
            (st.get("payload") or {}).get("cam_zoom"),
            (st.get("payload") or {}).get("cam_pos"),
        ))
    dt1 = float((st.get("payload") or {}).get("dt") or 0.0)
    if dt1 <= 0.0:
        fail("world paused after pull_out dt=%s" % dt1)
    ok("after pull_out cam=full_arena nest in view")

    st = wait_cam(bus, inbox, "pocket_tight", 6.0)
    if in_view(st, nest_pt):
        fail("nest still in view after push_in rect=%s" % (view_rect(st),))
    dt2 = float((st.get("payload") or {}).get("dt") or 0.0)
    if dt2 <= 0.0:
        fail("world paused after push_in dt=%s" % dt2)
    ok("after push_in cam=pocket_tight")


def ensure_imported() -> None:
    cache = ROOT / "game" / ".godot" / "global_script_class_cache.cfg"
    txt = cache.read_text(encoding="utf-8") if cache.is_file() else ""
    if "CameraDirector" in txt and "PixelVfx" in txt and "ValleyMap" in txt:
        return
    godot = bd.find_godot()
    print("importing Godot project (class cache missing CameraDirector)")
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
    source_checks()
    ensure_imported()
    proc = bd.spawn_game(str(ROOT), "stdio", 9080, extra=["--cam-test"])
    try:
        live_checks(bd.StdioBus(proc))
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()
    print("test_cam ok")


if __name__ == "__main__":
    main()
