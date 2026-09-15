#!/usr/bin/env python3
"""Headless valley-map checks against the real Godot arena.

Proves:
  - scene loads (hello_ok + state)
  - named markers present on state.payload.markers
  - four pocket earth_wall objects, all intact
  - lookbook parts are stamped (nest, nest_rock, many lowland, rim, boulder pad)
  - no magma-cave water/stalactite/covers
  - c1 in pocket, e1 at nest
  - tools/run_map.sh is Godot-only watch (no mic, no tutorial)

Usage:
  python3 tools/test_map.py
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

MARKERS = ("pocket", "yard", "nest", "nest_rock", "lowland", "boulder_zone", "rim")
WALL_IDS = ("pocket-wall-n", "pocket-wall-s", "pocket-wall-e", "pocket-wall-w")
GONE = ("water-1", "stalactite-1", "hidden-1", "cover-1", "cover-2")
POCKET = (220.0, 400.0)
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


def near(pos, want, radius: float) -> bool:
    return (float(pos[0]) - want[0]) ** 2 + (float(pos[1]) - want[1]) ** 2 <= radius ** 2


def live_checks(bus) -> None:
    inbox: list = []
    hid = "c-000001"
    bus.send(bd.envelope("hello", hid, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "fox"}))
    hello = bd.wait_type(bus, "hello_ok", 30.0)
    if hello.get("id") != hid:
        fail("hello_ok id=%s" % hello.get("id"))
    if hello.get("payload", {}).get("actor") != "c1":
        fail("hello_ok actor=%s" % hello.get("payload"))
    arena = (hello.get("payload") or {}).get("arena") or {}
    if arena.get("w") != 1280 or arena.get("h") != 720:
        fail("arena %s" % arena)
    ok("hello_ok scene loaded")

    st = wait_state(bus, inbox, 8.0)
    pl = st.get("payload") or {}
    if pl.get("scene") != "cave":
        fail("scene=%s want cave" % pl.get("scene"))

    markers = pl.get("markers") or {}
    missing = [m for m in MARKERS if m not in markers]
    if missing:
        fail("markers missing %s have=%s" % (missing, list(markers)))
    if not near(markers["pocket"], POCKET, 8.0):
        fail("pocket marker %s want %s" % (markers["pocket"], POCKET))
    if not near(markers["nest"], NEST, 8.0):
        fail("nest marker %s want %s" % (markers["nest"], NEST))
    low = markers["lowland"]
    if float(low[1]) <= float(markers["pocket"][1]):
        fail("lowland %s must sit further down than pocket %s" % (low, markers["pocket"]))
    ok("markers %s" % ",".join(MARKERS))

    objs = objects_by_id(st)
    leftover = [i for i in GONE if i in objs]
    if leftover:
        fail("magma-cave objects still present: %s" % leftover)
    missing_w = [i for i in WALL_IDS if i not in objs]
    if missing_w:
        fail("pocket walls missing %s have=%s" % (missing_w, list(objs)))
    for wid in WALL_IDS:
        row = objs[wid]
        if row.get("kind") != "earth_wall":
            fail("%s kind=%s" % (wid, row))
        if row.get("state") != "intact":
            fail("%s state=%s" % (wid, row.get("state")))
    earth = [o for o in objs.values() if o.get("kind") == "earth_wall"]
    if len(earth) != 4:
        fail("want 4 earth_wall, got %s" % len(earth))
    nsz = objs["pocket-wall-n"].get("size") or [0, 0]
    wsz = objs["pocket-wall-w"].get("size") or [0, 0]
    if float(nsz[0]) < 170.0:
        fail("north wall width %s does not span the pocket (need 176)" % nsz)
    if float(wsz[1]) < 160.0:
        fail("west wall height %s does not span the pocket (need 166)" % wsz)
    ok("four pocket earth_wall intact")

    c1 = creature(st, "c1")
    e1 = creature(st, "e1")
    if not near(c1.get("pos"), POCKET, 48.0):
        fail("c1 not in pocket: %s" % c1.get("pos"))
    if not near(e1.get("pos"), NEST, 48.0):
        fail("e1 not at nest: %s" % e1.get("pos"))
    if str(e1.get("state") or "idle") not in ("idle", "walking"):
        fail("e1 should idle at nest, state=%s" % e1.get("state"))
    ok("c1 in pocket %s  e1 at nest %s" % (c1.get("pos"), e1.get("pos")))

    if "nest" not in objs:
        fail("nest object missing have=%s" % list(objs))
    if objs["nest"].get("kind") != "nest":
        fail("nest kind=%s" % objs["nest"])
    if "nest_rock" not in objs:
        fail("nest_rock object missing")
    if "boulder_zone" not in objs:
        fail("boulder_zone object missing")
    boulder = markers["boulder_zone"]
    nest = markers["nest"]
    bdx = float(boulder[0]) - float(nest[0])
    bdy = float(boulder[1]) - float(nest[1])
    if (bdx * bdx + bdy * bdy) ** 0.5 > 280.0:
        fail("boulder pad %s should sit near nest %s" % (boulder, nest))
    lows = [i for i in objs if str(i).startswith("lowland-")]
    if len(lows) < 8:
        fail("want many lowland stamps, got %s" % lows)
    rims = [i for i in objs if str(i).startswith("rim-")]
    if len(rims) < 8:
        fail("want rim stamps along the edge, got %s" % rims)
    ok("stamps nest/rock/pad + %d lowland + %d rim" % (len(lows), len(rims)))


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


def source_checks() -> None:
    valley = (ROOT / "game" / "valley_map.gd").read_text(encoding="utf-8")
    world = (ROOT / "game" / "world.gd").read_text(encoding="utf-8")
    sh = (ROOT / "tools" / "run_map.sh").read_text(encoding="utf-8")
    how = (ROOT / "docs" / "how-to-run.md").read_text(encoding="utf-8")
    if "valley-rest" in valley or "valley-rest" in world:
        fail("do not import map/valley-rest.png as the arena texture")
    rest = ROOT / "game" / "assets" / "map" / "valley-rest.png"
    if rest.is_file():
        fail("game/assets/map must not contain valley-rest.png")
    parts_dir = ROOT / "game" / "assets" / "map"
    needed = ("wall.png", "nest.png", "nest-rock.png", "lowland.png", "boulder-pad.png", "rim.png")
    missing = [n for n in needed if not (parts_dir / n).is_file()]
    if missing:
        fail("missing keyed map parts %s" % missing)
    for name in needed:
        path = parts_dir / name
        with path.open("rb") as f:
            hdr = f.read(26)
        if len(hdr) < 26 or hdr[25] != 6:
            fail("%s is not RGBA (chroma-key to alpha)" % name)
    if "play.sh" in sh or "run.py" in sh:
        fail("run_map.sh must not launch play.sh or run.py")
    if "--tutorial" in sh:
        fail("run_map.sh must not autoplay the tutorial")
    if "--skip-boot" not in sh or "--map-watch" not in sh:
        fail("run_map.sh must pass --skip-boot --map-watch")
    if "tools/run_map.sh" not in how:
        fail("docs/how-to-run.md must document tools/run_map.sh")
    if "attach_stamp" not in valley or "object_specs" not in valley:
        fail("valley_map must stamp lookbook parts as named nodes")
    if "Line2D.new(" in valley or "Polygon2D.new(" in valley:
        fail("valley_map nest pieces must not be Line2D / Polygon2D placeholders")
    ok("map source: keyed parts, no full-map illustration, Godot-only watch")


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
    print("test_map ok")


if __name__ == "__main__":
    main()
