"""Minimal va-bus v1 stub game. Stdio NDJSON or websocket text frames."""

from __future__ import annotations

import argparse
import asyncio
import json
import sys
import threading
import time
from pathlib import Path

PROTOCOL = 1
STATE_EVERY = 0.05  # 20 Hz
ROOT = Path(__file__).resolve().parents[1]


def _load_personas() -> dict:
    path = ROOT / "contracts" / "personas.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return data if isinstance(data, dict) else {}


class _CrashOnce(Exception):
    pass


def now_ms() -> int:
    return int(time.time() * 1000)


def log(msg: str):
    print(msg, file=sys.stderr, flush=True)


def envelope(typ: str, payload: dict, *, mid: str, tick: int = 0) -> dict:
    return {
        "v": PROTOCOL,
        "type": typ,
        "id": mid,
        "tick": tick,
        "t_ms": now_ms(),
        "payload": payload,
    }


def _creature(
    eid: str,
    team: int,
    pos: list[float],
    facing: list[float],
    *,
    persona: str = "",
    row: dict | None = None,
    hp: float | None = None,
    mp: float | None = None,
    jump_default: bool = False,
) -> dict:
    stats = (row or {}).get("stats") or {}
    loc = (row or {}).get("locomotion") or {}
    hp_max = float(stats.get("hp_max", 100))
    mp_max = float(stats.get("mp_max", 50))
    return {
        "id": eid,
        "type": "creature",
        "team": team,
        "pos": pos,
        "vel": [0.0, 0.0],
        "facing": facing,
        "hp": float(hp if hp is not None else hp_max),
        "hp_max": hp_max,
        "mp": float(mp if mp is not None else mp_max),
        "mp_max": mp_max,
        "state": "idle",
        "charge": 0.0,
        "cd": {},
        "persona": persona,
        "fly": bool(loc.get("fly", False)),
        "jump": bool(loc.get("jump", jump_default)),
    }


def default_state(actor: str, tick: int, persona: str = "fox", row: dict | None = None) -> dict:
    """Always emit c1 and e1. Apply the bound persona to the hello actor."""
    c1_bound = actor == "c1"
    e1_bound = actor == "e1"
    c1 = _creature(
        "c1",
        0,
        [200.0, 360.0],
        [1.0, 0.0],
        persona=persona if c1_bound else "",
        row=row if c1_bound else None,
        hp=80.0,
        mp=35.0,
        jump_default=True,
    )
    e1 = _creature(
        "e1",
        1,
        [980.0, 360.0],
        [-1.0, 0.0],
        persona=persona if e1_bound else "",
        row=row if e1_bound else None,
        jump_default=False,
    )
    return {
        "dt": 0.0166667,
        "arena": {"w": 1280, "h": 720, "origin": "top_left", "y_down": True, "unit": "px"},
        "entities": [c1, e1],
        "objects": [],
    }


class StubSession:
    def __init__(self, send, *, crash_once: Path | None = None):
        self.send = send
        self.gseq = 0
        self.tick = 0
        self.actor = "c1"
        self.bound = False
        self.persona = "fox"
        self.persona_rows = _load_personas()
        self.received: list[dict] = []
        self._state_task: asyncio.Task | None = None
        self.crash_once = crash_once

    def gid(self) -> str:
        self.gseq += 1
        return f"g-{self.gseq:06d}"

    async def on_msg(self, msg: dict):
        self.received.append(msg)
        if not isinstance(msg, dict) or "v" not in msg or "type" not in msg:
            await self.send(envelope("error", {"code": "bad_envelope", "msg": "missing v or type"}, mid=self.gid()))
            return
        if msg.get("v") != PROTOCOL:
            await self.send(envelope("error", {"code": "bad_version", "msg": "v must be 1"}, mid=msg.get("id") or self.gid()))
            return
        typ = msg.get("type")
        payload = msg.get("payload") if isinstance(msg.get("payload"), dict) else {}
        mid = msg.get("id") or self.gid()
        if typ == "hello":
            self.actor = payload.get("actor") or "c1"
            want = payload.get("persona") or "fox"
            if self.persona_rows and want not in self.persona_rows:
                await self.send(envelope(
                    "error",
                    {"code": "unknown_persona", "msg": f"unknown persona {want}"},
                    mid=mid,
                    tick=self.tick,
                ))
                return
            self.persona = want
            self.bound = True
            await self.send(envelope(
                "hello_ok",
                {
                    "role": "game",
                    "protocol": PROTOCOL,
                    "actor": self.actor,
                    "persona": self.persona,
                    "personas": list(self.persona_rows.keys()) or ["fox", "owl", "weasel"],
                    "tick_hz": 60,
                    "state_hz": 20,
                    "arena": {"w": 1280, "h": 720, "origin": "top_left", "y_down": True, "unit": "px"},
                },
                mid=mid,
                tick=self.tick,
            ))
            if self._state_task is None:
                self._state_task = asyncio.create_task(self._state_loop())
            if self.crash_once is not None and not self.crash_once.exists():
                self.crash_once.parent.mkdir(parents=True, exist_ok=True)
                self.crash_once.write_text("1", encoding="utf-8")
                raise _CrashOnce()
        elif typ == "action":
            verb = payload.get("verb")
            ok = verb in ("move", "stop", "charge", "rest", "cast", "interact", "scene")
            ack = {
                "ok": ok,
                "verb": verb,
                "epoch": payload.get("epoch"),
                "actor": payload.get("actor") or self.actor,
            }
            if not ok:
                ack["code"] = "unknown_verb"
                ack["msg"] = f"unknown verb {verb}"
            elif verb == "cast":
                skill = payload.get("skill")
                row = self.persona_rows.get(self.persona) or {}
                learned = row.get("skills") or []
                if learned and skill and skill not in learned:
                    ack["ok"] = False
                    ack["code"] = "not_learned"
                    ack["msg"] = f"persona {self.persona} has not learned {skill}"
            await self.send(envelope("ack", ack, mid=mid, tick=self.tick))
        elif typ == "speech":
            return
        elif typ == "ping":
            await self.send(envelope("pong", payload or {}, mid=mid, tick=self.tick))
        elif typ == "pong":
            return
        elif typ == "error":
            log(f"controller error {payload}")
        # unknown types ignored

    async def _state_loop(self):
        try:
            while self.bound:
                self.tick += 3
                await self.send(envelope(
                    "state",
                    default_state(self.actor, self.tick, self.persona, self.persona_rows.get(self.persona)),
                    mid=self.gid(),
                    tick=self.tick,
                ))
                await asyncio.sleep(STATE_EVERY)
        except Exception:
            return

    def stop(self):
        self.bound = False
        if self._state_task is not None:
            self._state_task.cancel()


async def run_stdio(crash_once: Path | None):
    loop = asyncio.get_running_loop()
    inbox: asyncio.Queue[str | None] = asyncio.Queue()

    def _read():
        for line in sys.stdin:
            asyncio.run_coroutine_threadsafe(inbox.put(line), loop)
        asyncio.run_coroutine_threadsafe(inbox.put(None), loop)

    threading.Thread(target=_read, daemon=True).start()

    async def send(obj: dict):
        sys.stdout.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
        sys.stdout.flush()

    session = StubSession(send, crash_once=crash_once)
    try:
        while True:
            line = await inbox.get()
            if line is None:
                break
            text = line.strip()
            if not text:
                continue
            try:
                msg = json.loads(text)
            except json.JSONDecodeError as e:
                await send(envelope("error", {"code": "bad_json", "msg": str(e)}, mid=session.gid()))
                continue
            try:
                await session.on_msg(msg)
            except _CrashOnce:
                return
    finally:
        session.stop()


async def run_ws(host: str, port: int, crash_once: Path | None):
    try:
        from websockets.asyncio.server import serve
    except ImportError:
        from websockets import serve

    async def handler(ws, *rest):
        async def send(obj: dict):
            await ws.send(json.dumps(obj, ensure_ascii=False, separators=(",", ":")))

        session = StubSession(send, crash_once=crash_once)
        try:
            async for raw in ws:
                if isinstance(raw, bytes):
                    await send(envelope("error", {"code": "bad_frame", "msg": "binary frames are a protocol error"}, mid=session.gid()))
                    continue
                try:
                    msg = json.loads(raw)
                except json.JSONDecodeError as e:
                    await send(envelope("error", {"code": "bad_json", "msg": str(e)}, mid=session.gid()))
                    continue
                try:
                    await session.on_msg(msg)
                except _CrashOnce:
                    return
        finally:
            session.stop()

    log(f"stub ws {host}:{port}")
    async with serve(handler, host, port):
        await asyncio.Future()


def main():
    p = argparse.ArgumentParser(description="va-bus v1 stub game")
    p.add_argument("--stdio", action="store_true")
    p.add_argument("--ws", action="store_true")
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=9080)
    p.add_argument("--crash-once", default=None, help="exit after first hello_ok if this file does not exist yet")
    args = p.parse_args()
    crash_once = Path(args.crash_once) if args.crash_once else None
    if args.stdio or not args.ws:
        asyncio.run(run_stdio(crash_once))
    else:
        asyncio.run(run_ws(args.host, args.port, crash_once))


if __name__ == "__main__":
    main()
