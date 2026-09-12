#!/usr/bin/env python3
"""if 撞过来: 闪开

plan_when script for the combat lab. A tool passes charge information
(event token plus c1 / e1 / nest_rock positions). This script is allowed
to run after those params arrive. It prints one dodge tool call.

Not a wire verb. The game never sees plan_when; it sees the dodge cast.

Usage:
  python3 tools/if_charge_dodge.py --event '{"event":"boss_charges","c1":[1020,410],"e1":[980,360],"nest_rock":[1060,430]}'
  python3 tools/if_charge_dodge.py --event-file /tmp/ev.json
  python3 tools/if_charge_dodge.py --watch --port 9080
"""
from __future__ import annotations

import argparse
import json
import math
import os
import sys
from typing import Any, Dict, List, Optional, Tuple

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHARGE_EVENT = "boss_charges"
XY = Tuple[float, float]


def _as_dict(raw: Any) -> Dict[str, Any]:
    if isinstance(raw, dict):
        return raw
    if isinstance(raw, (bytes, bytearray)):
        raw = raw.decode("utf-8", "replace")
    if isinstance(raw, str) and raw.strip():
        try:
            val = json.loads(raw)
        except json.JSONDecodeError:
            return {}
        return val if isinstance(val, dict) else {}
    return {}


def _xy(raw: Any) -> Optional[XY]:
    if raw is None:
        return None
    if isinstance(raw, (list, tuple)) and len(raw) >= 2:
        try:
            return (float(raw[0]), float(raw[1]))
        except (TypeError, ValueError):
            return None
    if isinstance(raw, dict):
        if "x" in raw and "y" in raw:
            try:
                return (float(raw["x"]), float(raw["y"]))
            except (TypeError, ValueError):
                return None
        pos = raw.get("pos")
        return _xy(pos)
    return None


def _entity_xy(state: Dict[str, Any], eid: str) -> Optional[XY]:
    row = state.get(eid)
    got = _xy(row)
    if got:
        return got
    for ent in state.get("entities") or []:
        if isinstance(ent, dict) and str(ent.get("id") or "") == eid:
            return _xy(ent)
    return None


def _object_xy(state: Dict[str, Any], oid: str) -> Optional[XY]:
    for obj in state.get("objects") or []:
        if isinstance(obj, dict) and str(obj.get("id") or "") == oid:
            return _xy(obj)
    markers = state.get("markers") or {}
    if isinstance(markers, dict) and oid in markers:
        return _xy(markers.get(oid))
    return None


def dodge_action(info: Dict[str, Any]) -> Dict[str, Any]:
    """If the turtle is charging, dash off the charge line."""
    event = str(info.get("event") or info.get("token") or "")
    c1 = _xy(info.get("c1"))
    e1 = _xy(info.get("e1"))
    rock = _xy(info.get("nest_rock"))
    if c1 is None:
        c1 = (520.0, 400.0)
    if e1 is None:
        e1 = (980.0, 360.0)
    target = rock if rock is not None else c1
    along_x = target[0] - e1[0]
    along_y = target[1] - e1[1]
    if math.hypot(along_x, along_y) < 0.001:
        along_x = c1[0] - e1[0]
        along_y = c1[1] - e1[1]
    if math.hypot(along_x, along_y) < 0.001:
        along_x, along_y = 1.0, 0.0
    px, py = -along_y, along_x
    rel_x = c1[0] - e1[0]
    rel_y = c1[1] - e1[1]
    if rel_x * px + rel_y * py < 0.0:
        px, py = -px, -py
    norm = math.hypot(px, py) or 1.0
    action = {
        "name": "cast",
        "skill": "flame_dash",
        "dx": px / norm,
        "dy": py / norm,
    }
    if event:
        action["event"] = event
    return action


def load_event(args: argparse.Namespace) -> Dict[str, Any]:
    if args.event:
        return _as_dict(args.event)
    if args.event_file:
        with open(args.event_file, "r", encoding="utf-8") as fh:
            return _as_dict(fh.read())
    if not sys.stdin.isatty():
        return _as_dict(sys.stdin.read())
    return {}


def emit_action(action: Dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(action, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def _watch_once(port: int, host: str) -> int:
    sys.path.insert(0, os.path.join(ROOT, "tools"))
    import bus_drive as bd  # noqa: WPS433

    bus = bd.ws_connect(host, port)
    hello = bd.envelope(
        "hello",
        "plan-when-1",
        {"role": "controller", "protocol": 1, "actor": "c1", "persona": "fox"},
    )
    bus.send(hello)
    state: Dict[str, Any] = {}
    deadline = __import__("time").time() + 12.0
    while __import__("time").time() < deadline:
        msg = bus.recv(0.25)
        if not msg:
            continue
        typ = str(msg.get("type") or "")
        payload = msg.get("payload") if isinstance(msg.get("payload"), dict) else {}
        if typ == "state":
            state = payload
            continue
        if typ != "world_event":
            continue
        if str(payload.get("event") or "") != CHARGE_EVENT:
            continue
        info = dict(payload)
        info["c1"] = _entity_xy(state, "c1")
        info["e1"] = _entity_xy(state, "e1")
        info["nest_rock"] = _object_xy(state, "nest_rock")
        action = dodge_action(info)
        wire = bd.envelope(
            "action",
            "plan-when-dodge",
            {
                "verb": "cast",
                "epoch": 9001,
                "actor": "c1",
                "skill": "flame_dash",
                "dx": action["dx"],
                "dy": action["dy"],
                "aim": {"dx": action["dx"], "dy": action["dy"]},
            },
        )
        bus.send(wire)
        emit_action(action)
        sys.stderr.write("if_charge_dodge: saw %s, cast flame_dash\n" % CHARGE_EVENT)
        return 0
    sys.stderr.write("if_charge_dodge: no %s event\n" % CHARGE_EVENT)
    return 2


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="if 撞过来: 闪开")
    parser.add_argument("--event", default="", help="JSON world_event / charge params")
    parser.add_argument("--event-file", default="", help="path to JSON event")
    parser.add_argument("--watch", action="store_true", help="attach to Godot ws and dodge once")
    parser.add_argument("--port", type=int, default=int(os.environ.get("VA_PORT") or 9080))
    parser.add_argument("--host", default="127.0.0.1")
    args = parser.parse_args(argv)
    if args.watch:
        return _watch_once(args.port, args.host)
    info = load_event(args)
    if str(info.get("event") or CHARGE_EVENT) != CHARGE_EVENT and "e1" not in info:
        sys.stderr.write("if_charge_dodge: need boss_charges params\n")
        return 2
    if not info.get("event"):
        info["event"] = CHARGE_EVENT
    emit_action(dodge_action(info))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
