#!/usr/bin/env python3
"""Headless pocket-VFX checks against the real Godot arena.

Proves:
  - four earth_wall segments fully enclose the pocket (no walk-out gap)
  - a fireball aimed at pocket-wall-e dies on the wall and does not pass through
  - magma_fall melts the near wall and then c1 can leave
  - visual body is 36-40 px, south wall face is 40-56 px
  - magma is not a ColorRect; kit clips hide HP/MP and the name plaque

Usage:
  python3 tools/test_vfx.py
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

WALL_IDS = ("pocket-wall-n", "pocket-wall-s", "pocket-wall-e", "pocket-wall-w")
POCKET = (220.0, 400.0)
EAST_OUTER = 308.0
NEST = (980.0, 360.0)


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


def drain_states(bus, inbox: list, seconds: float) -> list:
    deadline = time.time() + seconds
    out = []
    while time.time() < deadline:
        msg = recv_into(bus, inbox, max(0.05, deadline - time.time()))
        if msg and msg.get("type") == "state":
            out.append(msg)
    return out


def near(pos, want, radius: float) -> bool:
    return (float(pos[0]) - want[0]) ** 2 + (float(pos[1]) - want[1]) ** 2 <= radius ** 2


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


def wall_box(row: dict) -> tuple[float, float, float, float]:
    pos = row.get("pos") or [0, 0]
    size = row.get("size") or [18, 18]
    cx, cy = float(pos[0]), float(pos[1])
    w, h = float(size[0]), float(size[1])
    return (cx - w * 0.5, cy - h * 0.5, cx + w * 0.5, cy + h * 0.5)


def boxes_touch(a, b, eps: float = 0.5) -> bool:
    return not (a[2] < b[0] - eps or b[2] < a[0] - eps or a[3] < b[1] - eps or b[3] < a[1] - eps)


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
    objs = objects_by_id(st)
    missing = [i for i in WALL_IDS if i not in objs]
    if missing:
        fail("pocket walls missing %s have=%s" % (missing, list(objs)))
    boxes = {wid: wall_box(objs[wid]) for wid in WALL_IDS}
    for a, b in (
        ("pocket-wall-n", "pocket-wall-w"),
        ("pocket-wall-n", "pocket-wall-e"),
        ("pocket-wall-s", "pocket-wall-w"),
        ("pocket-wall-s", "pocket-wall-e"),
    ):
        if not boxes_touch(boxes[a], boxes[b]):
            fail("corners do not meet %s %s boxes=%s %s" % (a, b, boxes[a], boxes[b]))
    n = boxes["pocket-wall-n"]
    s = boxes["pocket-wall-s"]
    w = boxes["pocket-wall-w"]
    e = boxes["pocket-wall-e"]
    if n[0] > w[0] + 1 or n[2] < e[2] - 1:
        fail("north wall does not span outer width n=%s w=%s e=%s" % (n, w, e))
    if w[1] > n[1] + 1 or w[3] < s[3] - 1:
        fail("west wall does not span outer height w=%s n=%s s=%s" % (w, n, s))
    ok("pocket walls enclose (corners meet)")

    c1 = creature(st, "c1")
    if not near(c1.get("pos"), POCKET, 48.0):
        fail("c1 not in pocket: %s" % c1.get("pos"))

    act(bus, seq, "move", 1, {"x": NEST[0], "y": NEST[1]})
    samples = drain_states(bus, inbox, 2.4)
    last = samples[-1] if samples else wait_state(bus, inbox, 2.0)
    pos = creature(last, "c1").get("pos")
    if float(pos[0]) > EAST_OUTER + 8.0:
        fail("c1 walked out of intact pocket x=%s" % pos)
    if not near(pos, POCKET, 90.0):
        fail("c1 left the pocket without melting: %s" % pos)
    objs = objects_by_id(last)
    for wid in WALL_IDS:
        if objs[wid].get("state") != "intact":
            fail("%s state=%s after blocked walk" % (wid, objs[wid].get("state")))
    ok("c1 cannot leave intact pocket pos=%s" % pos)

    act(bus, seq, "stop", 1, {})
    act(bus, seq, "cast", 2, {"skill": "fireball", "aim": {"dx": 1.0, "dy": 0.0}})
    max_x = float(creature(last, "c1")["pos"][0])
    saw = False
    leaked = False
    t_end = time.time() + 2.2
    while time.time() < t_end:
        msg = recv_into(bus, inbox, 0.15)
        if msg is None or msg.get("type") != "state":
            continue
        for ent in msg.get("payload", {}).get("entities", []):
            if ent.get("type") != "projectile" or ent.get("kind") != "fireball":
                continue
            saw = True
            px = float((ent.get("pos") or [0, 0])[0])
            max_x = max(max_x, px)
            if px > EAST_OUTER + 20.0:
                leaked = True
    if leaked:
        fail("fireball passed through earth_wall max_x=%.1f" % max_x)
    objs = objects_by_id(inbox[-1] if inbox else last)
    if objs.get("pocket-wall-e", {}).get("state") != "intact":
        fail("fireball must not melt/gap the wall: %s" % objs.get("pocket-wall-e"))
    ok("fireball dies on earth_wall max_x=%.1f saw=%s" % (max_x, saw))

    act(
        bus,
        seq,
        "cast",
        3,
        {"skill": "magma_fall", "aim": {"x": 299.0, "y": 400.0}},
    )
    melted = False
    deadline = time.time() + 2.5
    while time.time() < deadline:
        st = wait_state(bus, inbox, 0.6)
        objs = objects_by_id(st)
        row = objs.get("pocket-wall-e") or {}
        if row.get("state") == "melted":
            melted = True
            break
    if not melted:
        fail("magma_fall did not melt pocket-wall-e have=%s" % objects_by_id(inbox[-1] if inbox else {}))
    ok("magma_fall melted pocket-wall-e")

    act(bus, seq, "move", 4, {"x": NEST[0], "y": POCKET[1]})
    escaped = False
    deadline = time.time() + 4.0
    last_pos = pos
    while time.time() < deadline:
        st = wait_state(bus, inbox, 0.6)
        last_pos = creature(st, "c1").get("pos")
        if float(last_pos[0]) > EAST_OUTER + 20.0:
            escaped = True
            break
    if not escaped:
        fail("c1 still boxed after melt pos=%s" % last_pos)
    ok("c1 left through melted wall pos=%s" % last_pos)


def _const_float(src: str, name: str) -> float:
    m = re.search(r"const %s := ([0-9.]+)" % re.escape(name), src)
    if not m:
        fail("%s missing" % name)
    return float(m.group(1))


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
    creature = (ROOT / "game" / "creature.gd").read_text(encoding="utf-8")
    body_px = _const_float(creature, "BODY_PX")
    radius = _const_float(creature, "BODY_RADIUS")
    if not 36.0 <= body_px <= 40.0:
        fail("BODY_PX %s not in 36-40 (Kitsu must read as a creature in a cell)" % body_px)
    if not 16.0 <= radius <= 20.0:
        fail("BODY_RADIUS %s not in 16-20" % radius)
    ok("BODY_PX=%.0f BODY_RADIUS=%.0f" % (body_px, radius))

    valley = (ROOT / "game" / "valley_map.gd").read_text(encoding="utf-8")
    face_s = _const_float(valley, "WALL_FACE_S")
    face_n = _const_float(valley, "WALL_FACE_N")
    if not 40.0 <= face_s <= 56.0:
        fail("WALL_FACE_S %s not in 40-56 (south facade must have height)" % face_s)
    if face_n >= face_s:
        fail("north face %s must stay thinner than south %s" % (face_n, face_s))
    ok("WALL_FACE_S=%.0f WALL_FACE_N=%.0f" % (face_s, face_n))

    vfx = (ROOT / "game" / "vfx.gd").read_text(encoding="utf-8")
    magma = _func_body(vfx, "static func magma_pool")
    if "ColorRect" in magma:
        fail("magma_pool still uses ColorRect")
    if "blob_tex" not in magma and "Blob" not in magma:
        fail("magma_pool has no pixel blobs")
    if "CPUParticles2D" not in magma:
        fail("magma_pool has no welling particles")
    ok("magma_pool is blobs+particles, not a ColorRect")

    world = (ROOT / "game" / "world.gd").read_text(encoding="utf-8")
    if 'name = "Cap"' not in world or 'name = "Face"' not in world:
        fail("earth wall visual missing Cap/Face 3/4 box")
    if 'name = "Side"' not in world:
        fail("east/west walls missing side face")
    if "scale:y" not in world:
        fail("rise tween must grow face height")
    clip = _func_body(world, "func _start_kit_clip")
    if "set_bars_visible(false)" not in clip:
        fail("kit clip must hide HP/MP bars")
    if 'set_display_name("Kitsu")' in clip:
        fail("kit clip must not show a Kitsu name plaque")
    ok("kit clip hides bars and name; walls are 3/4 boxes")


def ensure_imported() -> None:
    cache = ROOT / "game" / ".godot" / "global_script_class_cache.cfg"
    txt = cache.read_text(encoding="utf-8") if cache.is_file() else ""
    if "PixelVfx" in txt and "ValleyMap" in txt:
        return
    godot = bd.find_godot()
    print("importing Godot project (class cache missing PixelVfx/ValleyMap)")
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
    print("test_vfx ok")


if __name__ == "__main__":
    main()
