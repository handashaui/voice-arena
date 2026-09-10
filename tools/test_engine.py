#!/usr/bin/env python3
"""Engine completion gate: headless Godot + tools/kit_script.json.

No mic, no model. Drives the existing va-bus, asserts state / ack / world_event.
Checklist: docs/engine-api.md "测试（引擎完成门）".
Exit 0 only when all ten items pass.

Usage:
  python3 tools/test_engine.py
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bus_drive as bd  # noqa: E402

SCRIPT_PATH = ROOT / "tools" / "kit_script.json"
BEATS = ("meet", "try", "exit1", "fight1", "fail", "teach", "exit2", "fight2", "pact", "home")
VERBS = ("move", "stop", "charge", "rest", "cast", "interact", "scene")
BANNED_VERBS = ("wait", "dodge", "enclose", "trainer", "beat", "grab", "bite")
WALL_IDS = ("pocket-wall-n", "pocket-wall-s", "pocket-wall-e", "pocket-wall-w")
KIT = ("flame_dash", "fireball", "magma_fall", "fire_line", "flame_bite", "heat_ward")
TURTLE_EVENTS = ("boss_walled", "boss_charges", "boss_stunned", "boss_peek")
TURTLE_PHASES = ("idle", "windup", "charge", "shell", "peek", "stunned")
EAST_OUTER = 308.0
POCKET = (220.0, 400.0)
NEST = (980.0, 360.0)
YARD = (520.0, 400.0)
ARENA_W = 1280.0
ARENA_H = 720.0
GATES = tuple(range(1, 11))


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


def e1_phase(st: dict) -> str:
    pl = st.get("payload") or {}
    top = pl.get("e1") or {}
    if isinstance(top, dict) and top.get("phase"):
        return str(top.get("phase"))
    return str(creature(st, "e1").get("phase") or "")


def trainer_row(st: dict) -> dict:
    pl = st.get("payload") or {}
    row = pl.get("trainer")
    if isinstance(row, dict) and row.get("pos"):
        return row
    return creature(st, "trainer")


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


def wall_box(row: dict) -> tuple[float, float, float, float]:
    pos = row.get("pos") or [0, 0]
    size = row.get("size") or [18, 18]
    cx, cy = float(pos[0]), float(pos[1])
    w, h = float(size[0]), float(size[1])
    return (cx - w * 0.5, cy - h * 0.5, cx + w * 0.5, cy + h * 0.5)


def inside_pocket_cell(pos, objs: dict) -> bool:
    missing = [i for i in WALL_IDS if i not in objs]
    if missing:
        fail("pocket walls missing %s" % missing)
    boxes = {wid: wall_box(objs[wid]) for wid in WALL_IDS}
    x0 = boxes["pocket-wall-w"][2]
    x1 = boxes["pocket-wall-e"][0]
    y0 = boxes["pocket-wall-n"][3]
    y1 = boxes["pocket-wall-s"][1]
    x, y = float(pos[0]), float(pos[1])
    return x0 <= x <= x1 and y0 <= y <= y1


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


def nest_pt(st: dict) -> tuple[float, float]:
    markers = (st.get("payload") or {}).get("markers") or {}
    nest = markers.get("nest") or list(NEST)
    return (float(nest[0]), float(nest[1]))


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
    world = (ROOT / "game" / "world.gd").read_text(encoding="utf-8")
    bus = (ROOT / "game" / "bus.gd").read_text(encoding="utf-8")
    api = (ROOT / "docs" / "engine-api.md").read_text(encoding="utf-8")
    if not SCRIPT_PATH.is_file():
        fail("tools/kit_script.json missing")
    verbs = re.search(r"const VERBS := \[.*?\]", world, re.S)
    if not verbs:
        fail("VERBS missing")
    block = verbs.group(0)
    for v in VERBS:
        if '"%s"' % v not in block:
            fail("VERBS lost %s" % v)
    for extra in BANNED_VERBS:
        if '"%s"' % extra in block:
            fail("do not add verb %s" % extra)
    if block.count('"') != 14:
        fail("VERBS changed: %s" % block)
    if "func _try_cast_gate" not in world or "func _clamp_try_min" not in world:
        fail("try-beat cast gate missing")
    if 'desktop only on home beat' not in world and '_beat != "home"' not in world:
        fail("scene=desktop must refuse off the home beat")
    if '"file"' not in world or "kind" not in world:
        fail("desktop file object missing")
    if "func _drop_turtle" not in world:
        fail("fight2 turtle-down missing")
    if "payload.get(\"beat\"" not in bus and 'payload.get("beat"' not in bus:
        fail("hello.payload.beat missing (beat is scene service, not a verb)")
    if "get_tree().paused = true" in world.replace(
        "if get_tree().paused:\n\t\tget_tree().paused = false", ""
    ):
        pass
    if "测试（引擎完成门）" not in api:
        fail("docs/engine-api.md missing 测试（引擎完成门）")
    if "python3 tools/test_engine.py" not in api:
        fail("engine-api must name tools/test_engine.py")
    if "这一片不要先写它" in api:
        fail("engine-api still says not to write test_engine.py")
    ok("engine gate source: VERBS unchanged, try/home/file/fight2 present")


def ensure_imported() -> None:
    cache = ROOT / "game" / ".godot" / "global_script_class_cache.cfg"
    txt = cache.read_text(encoding="utf-8") if cache.is_file() else ""
    if "ValleyMap" in txt and "CameraDirector" in txt and "ValleyTrainer" in txt:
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


class GateRun:
    def __init__(self, bus):
        self.bus = bus
        self.inbox: list = []
        self.seq = [0]
        self.epoch = 1
        self.gates: set[int] = set()
        self.seen_events: set[str] = set()
        self.seen_phases: set[str] = set()
        self.seen_skills: set[str] = set()
        self.fireball_sizes: list[tuple[float, float]] = []
        self.saw_tx_ty = False
        self.illegal_unknown = False
        self.illegal_magma = False
        self.illegal_oversize = False
        self.fireball_died = False
        self.fireball_leaked = False
        self.last_state: Optional[dict] = None
        self.hello_ok: Optional[dict] = None
        self.try_turtle_idle = True

    def note(self, msg: dict) -> None:
        if msg is None:
            return
        if msg.get("type") == "world_event":
            ev = str((msg.get("payload") or {}).get("event") or "")
            if ev:
                self.seen_events.add(ev)
        if msg.get("type") == "state":
            self.last_state = msg
            ph = e1_phase(msg)
            if ph:
                if ph not in TURTLE_PHASES:
                    fail("illegal e1.phase %s" % ph)
                self.seen_phases.add(ph)

    def recv(self, timeout: float) -> Optional[dict]:
        msg = recv_into(self.bus, self.inbox, timeout)
        self.note(msg)
        return msg

    def state(self, timeout: float = 8.0) -> dict:
        deadline = time.time() + timeout
        last = None
        while time.time() < deadline:
            msg = self.recv(max(0.05, deadline - time.time()))
            if msg is None:
                continue
            last = msg
            if msg.get("type") == "state":
                return msg
        fail("timeout waiting for state last=%s" % last)
        raise SystemExit(1)

    def wait_cam(self, want: str, timeout: float) -> dict:
        deadline = time.time() + timeout
        last = None
        while time.time() < deadline:
            st = self.state(max(0.2, deadline - time.time()))
            last = st
            cam = (st.get("payload") or {}).get("cam")
            if cam == want:
                return st
        fail("timeout waiting for cam=%s last=%s" % (want, (last or {}).get("payload", {}).get("cam")))
        raise SystemExit(1)

    def wait_scene(self, want: str, timeout: float) -> dict:
        deadline = time.time() + timeout
        last = None
        while time.time() < deadline:
            st = self.state(max(0.2, deadline - time.time()))
            last = st
            if (st.get("payload") or {}).get("scene") == want:
                return st
        fail("timeout waiting for scene=%s last=%s" % (want, (last or {}).get("payload")))
        raise SystemExit(1)

    def hello(self, actor: str, persona: str, beat: str = "") -> dict:
        self.seq[0] += 1
        hid = "c-%06d" % self.seq[0]
        payload = {"role": "controller", "protocol": 1, "actor": actor, "persona": persona}
        if beat:
            payload["beat"] = beat
        self.bus.send(bd.envelope("hello", hid, payload))
        ack = bd.wait_type(self.bus, "hello_ok", 30.0)
        if ack.get("id") != hid:
            fail("hello_ok id=%s want %s" % (ack.get("id"), hid))
        self.hello_ok = ack
        st = self.state(8.0)
        self.last_state = st
        return ack

    def act(self, step: dict) -> dict:
        self.seq[0] += 1
        eid = "c-%06d" % self.seq[0]
        verb = str(step.get("verb", ""))
        payload = {"verb": verb, "epoch": self.epoch, "actor": step.get("actor", "c1")}
        skip = {"op", "verb", "expect_ok", "code", "watch", "actor"}
        for k, v in step.items():
            if k not in skip:
                payload[k] = v
        self.bus.send(bd.envelope("action", eid, payload))
        deadline = time.time() + 4.0
        ack = None
        last = None
        while time.time() < deadline:
            msg = self.recv(max(0.05, deadline - time.time()))
            if msg is None:
                continue
            last = msg
            if msg.get("type") == "ack" and msg.get("id") == eid:
                ack = msg
                break
        if ack is None:
            fail("timeout waiting for ack %s last=%s" % (verb, last))
        ok_flag = bool(ack["payload"].get("ok"))
        expect_ok = bool(step.get("expect_ok", True))
        if expect_ok and not ok_flag:
            fail("ack %s not ok: %s" % (verb, ack["payload"]))
        if not expect_ok and ok_flag:
            fail("ack %s unexpectedly ok: %s" % (verb, ack["payload"]))
        if not expect_ok:
            want = step.get("code") or []
            code = ack["payload"].get("code")
            if want and code not in want:
                fail("ack %s code=%s want %s" % (verb, code, want))
        if verb == "cast" and ok_flag:
            skill = str(step.get("skill", ""))
            if skill:
                self.seen_skills.add(skill)
            if skill == "fireball":
                proj = step.get("proj") or {}
                if "damage" in proj or "radius" in proj:
                    self.fireball_sizes.append(
                        (float(proj.get("damage", 16)), float(proj.get("radius", 14)))
                    )
            if step.get("tx") is not None and step.get("ty") is not None:
                self.saw_tx_ty = True
        if verb == "cast" and not ok_flag:
            skill = str(step.get("skill", ""))
            code = ack["payload"].get("code")
            if code == "unknown_skill":
                self.illegal_unknown = True
            if skill == "magma_fall":
                self.illegal_magma = True
            if skill == "fireball" and isinstance(step.get("proj"), dict):
                self.illegal_oversize = True
        watch = step.get("watch")
        if watch == "fireball_wall":
            self._watch_fireball_wall()
        return ack

    def _watch_fireball_wall(self) -> None:
        t_end = time.time() + 2.2
        saw = False
        leaked = False
        max_x = POCKET[0]
        while time.time() < t_end:
            msg = self.recv(0.12)
            if msg is None or msg.get("type") != "state":
                continue
            if e1_phase(msg) != "idle":
                self.try_turtle_idle = False
            for ent in msg.get("payload", {}).get("entities", []):
                if ent.get("type") != "projectile" or ent.get("kind") != "fireball":
                    continue
                saw = True
                px = float((ent.get("pos") or [0, 0])[0])
                max_x = max(max_x, px)
                if px > EAST_OUTER + 20.0:
                    leaked = True
        self.fireball_leaked = leaked
        self.fireball_died = saw and not leaked
        if leaked:
            fail("try fireball passed through earth_wall max_x=%.1f" % max_x)
        ok("try fireball died on inner wall max_x=%.1f saw=%s" % (max_x, saw))

    def wait_events(self, events: list, phases: list, timeout: float) -> None:
        need_e = set(events)
        need_p = set(phases)
        deadline = time.time() + timeout
        while time.time() < deadline:
            if need_e.issubset(self.seen_events) and need_p.issubset(self.seen_phases):
                return
            self.recv(0.2)
        missing_e = [e for e in events if e not in self.seen_events]
        missing_p = [p for p in phases if p not in self.seen_phases]
        if missing_e or missing_p:
            fail(
                "turtle wait missing events=%s phases=%s have_e=%s have_p=%s"
                % (missing_e, missing_p, sorted(self.seen_events), sorted(self.seen_phases))
            )

    def check(self, name: str) -> None:
        fn = {
            "hello_fox": self.check_hello_fox,
            "meet": self.check_meet,
            "try_min_fireball": self.check_try_min,
            "illegal_cast": self.check_illegal,
            "exit1": self.check_exit1,
            "kit_skills": self.check_kit,
            "turtle_fsm": self.check_turtle,
            "fail": self.check_fail,
            "fight2": self.check_fight2,
            "home": self.check_home,
        }.get(name)
        if fn is None:
            fail("unknown check %s" % name)
        fn()

    def check_hello_fox(self) -> None:
        ack = self.hello_ok or {}
        pl = ack.get("payload") or {}
        if pl.get("persona") != "fox":
            fail("hello_ok persona=%s" % pl.get("persona"))
        if pl.get("actor") != "c1":
            fail("hello_ok actor=%s" % pl.get("actor"))
        st = self.last_state or self.state()
        c1 = creature(st, "c1")
        if c1.get("persona") != "fox":
            fail("c1 persona=%s" % c1.get("persona"))
        ok("hello bound fox")

    def check_meet(self) -> None:
        st = self.last_state or self.state()
        pl = st.get("payload") or {}
        if pl.get("beat") != "meet":
            fail("meet beat=%s" % pl.get("beat"))
        if pl.get("cam") != "pocket_tight":
            fail("meet cam=%s want pocket_tight" % pl.get("cam"))
        if e1_phase(st) != "idle":
            fail("meet turtle phase=%s want idle" % e1_phase(st))
        objs = objects_by_id(st)
        for wid in WALL_IDS:
            if objs.get(wid, {}).get("state") != "intact":
                fail("meet %s state=%s" % (wid, objs.get(wid)))
        row = trainer_row(st)
        pos = row.get("pos")
        if inside_pocket_cell(pos, objs):
            fail("meet trainer inside pocket pos=%s" % pos)
        if float(pos[0]) <= EAST_OUTER:
            fail("meet trainer not east of cell x=%s" % pos)
        if in_view(st, nest_pt(st)):
            fail("meet nest should be out of pocket_tight view")
        ok("meet pocket_tight turtle idle walls intact trainer east")

    def check_try_min(self) -> None:
        st = self.last_state or self.state()
        if (st.get("payload") or {}).get("beat") != "try":
            fail("try beat=%s" % (st.get("payload") or {}).get("beat"))
        if not self.fireball_died:
            fail("try min fireball did not die on an inner wall")
        if self.fireball_leaked:
            fail("try fireball leaked past the pocket wall")
        if e1_phase(st) != "idle" or not self.try_turtle_idle:
            fail("try turtle woke phase=%s" % e1_phase(st))
        ok("try min fireball died on wall; turtle idle")

    def check_illegal(self) -> None:
        if not self.illegal_unknown:
            fail("unknown skill did not ack.ok=false")
        if not self.illegal_magma:
            fail("try magma_fall did not ack.ok=false")
        if not self.illegal_oversize:
            fail("try full-power fireball did not ack.ok=false")
        ok("illegal cast unknown+try magma+oversize ack.ok=false")

    def check_exit1(self) -> None:
        st = self.last_state or self.state()
        pl = st.get("payload") or {}
        if pl.get("beat") != "exit1":
            fail("exit1 beat=%s" % pl.get("beat"))
        east = objects_by_id(st).get("pocket-wall-e") or {}
        if east.get("state") not in ("melted", "gap", "smashed"):
            fail("exit1 east wall state=%s" % east.get("state"))
        cam = pl.get("cam")
        if cam not in ("pull_out", "full_arena"):
            fail("exit1 cam=%s want pull_out/full_arena" % cam)
        if not in_view(st, nest_pt(st)):
            fail("exit1 nest not in view rect=%s cam=%s" % (view_rect(st), cam))
        ok("exit1 wall melted cam=%s nest in view" % cam)

    def check_kit(self) -> None:
        missing = [s for s in KIT if s not in self.seen_skills]
        if missing:
            fail("kit missing %s have=%s" % (missing, sorted(self.seen_skills)))
        if len(self.fireball_sizes) < 2:
            fail("need small vs larger fireball have=%s" % self.fireball_sizes)
        a, b = self.fireball_sizes[0], self.fireball_sizes[1]
        if not (a[0] < b[0] or a[1] < b[1]):
            fail("fireball overrides not small vs larger %s" % self.fireball_sizes)
        if not self.saw_tx_ty:
            fail("kit never used tx,ty")
        ok("six kit skills + small/large fireball + tx,ty")

    def check_turtle(self) -> None:
        missing = [e for e in TURTLE_EVENTS if e not in self.seen_events]
        if missing:
            fail("turtle events missing %s have=%s" % (missing, sorted(self.seen_events)))
        if "shell" not in self.seen_phases:
            fail("never saw e1.phase=shell have=%s" % sorted(self.seen_phases))
        ok("turtle enclose/charge/stun/shell/peek")

    def check_fail(self) -> None:
        st = self.last_state or self.state()
        pl = st.get("payload") or {}
        if pl.get("beat") != "fail":
            fail("fail beat=%s" % pl.get("beat"))
        if pl.get("scene") == "desktop":
            fail("fail scene=desktop")
        if pl.get("cam") not in ("push_in", "pocket_tight"):
            fail("fail cam=%s want push_in/pocket_tight" % pl.get("cam"))
        objs = objects_by_id(st)
        c1 = creature(st, "c1")
        if not inside_pocket_cell(c1.get("pos"), objs):
            fail("fail c1 not in pocket pos=%s" % c1.get("pos"))
        tpos = trainer_row(st).get("pos")
        if float(tpos[0]) > 480.0:
            fail("fail trainer not near pocket pos=%s" % tpos)
        ok("fail push_in people in pocket scene=%s" % pl.get("scene"))

    def check_fight2(self) -> None:
        st = self.last_state or self.state()
        if (st.get("payload") or {}).get("beat") != "fight2":
            fail("fight2 beat=%s" % (st.get("payload") or {}).get("beat"))
        e1 = creature(st, "e1")
        dead = str(e1.get("state")) == "dead" or float(e1.get("hp") or 0) <= 0.0
        over = "match_over" in self.seen_events
        if not dead and not over:
            fail("fight2 turtle still up hp=%s state=%s events=%s" % (e1.get("hp"), e1.get("state"), sorted(self.seen_events)))
        ok("fight2 turtle down hp=%s state=%s" % (e1.get("hp"), e1.get("state")))

    def check_home(self) -> None:
        st = self.last_state or self.state()
        pl = st.get("payload") or {}
        if pl.get("beat") != "home":
            fail("home beat=%s" % pl.get("beat"))
        if pl.get("scene") != "desktop":
            fail("home scene=%s want desktop" % pl.get("scene"))
        c1 = creature(st, "c1")
        objs = objects_by_id(st)
        notes = objs.get("notes.txt") or {}
        if notes.get("kind") != "file":
            fail("home file object missing %s" % notes)
        grabbed = c1.get("pose") == "grab" or notes.get("state") in ("held", "moved", "grab")
        if not grabbed:
            deadline = time.time() + 0.8
            while time.time() < deadline and not grabbed:
                st = self.state(0.3)
                c1 = creature(st, "c1")
                notes = objects_by_id(st).get("notes.txt") or {}
                grabbed = c1.get("pose") == "grab" or notes.get("state") in ("held", "moved", "grab")
        if not grabbed:
            fail("home bite did not grab file pose=%s notes=%s" % (c1.get("pose"), notes))
        ok("home desktop bit file pose=%s notes=%s" % (c1.get("pose"), notes.get("state")))


def run_script(bus) -> None:
    script = json.loads(SCRIPT_PATH.read_text(encoding="utf-8"))
    steps = script.get("steps") or []
    run = GateRun(bus)
    for step in steps:
        op = str(step.get("op", ""))
        if op == "hello":
            run.hello(str(step.get("actor", "c1")), str(step.get("persona", "fox")), str(step.get("beat", "")))
        elif op == "beat":
            run.hello("c1", "fox", str(step.get("name", "meet")))
            st = run.last_state or run.state()
            if (st.get("payload") or {}).get("beat") != step.get("name"):
                fail("beat %s not applied have=%s" % (step.get("name"), (st.get("payload") or {}).get("beat")))
            ok("beat %s" % step.get("name"))
        elif op == "action":
            run.act(step)
        elif op == "wait_s":
            deadline = time.time() + float(step.get("s", 0.4))
            while time.time() < deadline:
                run.recv(max(0.05, deadline - time.time()))
        elif op == "wait_cam":
            run.wait_cam(str(step.get("cam")), float(step.get("timeout", 6.0)))
        elif op == "wait_scene":
            run.wait_scene(str(step.get("scene")), float(step.get("timeout", 3.0)))
        elif op == "wait_events":
            run.wait_events(list(step.get("events") or []), list(step.get("phases") or []), float(step.get("timeout", 22.0)))
        elif op == "gate":
            gid = int(step.get("id"))
            run.check(str(step.get("check")))
            run.gates.add(gid)
            ok("gate %s" % gid)
        else:
            fail("unknown kit_script op %s" % op)
    missing = [g for g in GATES if g not in run.gates]
    if missing:
        fail("gates not covered %s have=%s" % (missing, sorted(run.gates)))
    dt = float(((run.last_state or {}).get("payload") or {}).get("dt") or 0.0)
    if dt <= 0.0:
        fail("world not ticking dt=%s" % dt)
    ok("all ten gates; world ticking dt=%s" % dt)


def main() -> None:
    source_checks()
    ensure_imported()
    script = json.loads(SCRIPT_PATH.read_text(encoding="utf-8"))
    extra = list(script.get("extra") or ["--no-boss-ai"])
    env_ai = os.environ.pop("VA_BOSS_AI", None)
    proc = bd.spawn_game(str(ROOT), "stdio", 9080, extra=extra)
    try:
        run_script(bd.StdioBus(proc))
    finally:
        if env_ai is not None:
            os.environ["VA_BOSS_AI"] = env_ai
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()
    print("test_engine ok")


if __name__ == "__main__":
    main()
