#!/usr/bin/env python3
"""Tiny va-bus v1 driver: handshake, five verbs, fireball, speech.

Examples:
  python3 tools/bus_drive.py stdio
  python3 tools/bus_drive.py ws
  python3 tools/bus_drive.py ws --spawn
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import select
import socket
import struct
import subprocess
import sys
import threading
import time
from typing import Callable, Optional


def now_ms() -> int:
    return int(time.time() * 1000)


def find_godot() -> str:
    env = os.environ.get("GODOT")
    if env and os.access(env, os.X_OK):
        return env
    home = os.path.expanduser("~")
    candidates = [
        os.path.join(home, ".local/opt/godot-4.7.2/Godot.app/Contents/MacOS/Godot"),
        os.path.join(home, ".local/opt/godot-4.7.2/Godot"),
        "/Applications/Godot.app/Contents/MacOS/Godot",
        "/opt/homebrew/bin/godot",
        "/usr/local/bin/godot",
    ]
    from shutil import which
    w = which("godot")
    if w:
        candidates.insert(0, w)
    for p in candidates:
        if p and os.access(p, os.X_OK):
            return p
    raise SystemExit("godot 4.7.2-stable not found; set GODOT=")


def envelope(typ: str, eid: str, payload: dict) -> dict:
    return {"v": 1, "type": typ, "id": eid, "t_ms": now_ms(), "payload": payload}


class StdioBus:
    def __init__(self, proc: subprocess.Popen):
        self.proc = proc

    def send(self, obj: dict) -> None:
        line = json.dumps(obj, separators=(",", ":"))
        self.proc.stdin.write(line + "\n")
        self.proc.stdin.flush()

    def recv(self, timeout: float) -> Optional[dict]:
        deadline = time.time() + timeout
        while time.time() < deadline:
            if self.proc.poll() is not None:
                err = self.proc.stderr.read() if self.proc.stderr else ""
                raise SystemExit("game exited: %s %s" % (self.proc.returncode, err[-400:]))
            r, _, _ = select.select([self.proc.stdout], [], [], min(0.1, deadline - time.time()))
            if not r:
                continue
            line = self.proc.stdout.readline()
            if not line:
                continue
            line = line.strip()
            if not line.startswith("{"):
                continue
            try:
                return json.loads(line)
            except json.JSONDecodeError:
                continue
        return None


class WsBus:
    def __init__(self, sock: socket.socket):
        self.sock = sock
        self.buf = b""

    def send(self, obj: dict) -> None:
        data = json.dumps(obj, separators=(",", ":")).encode("utf-8")
        hdr = bytes([0x81])
        n = len(data)
        mask_bit = 0x80
        if n < 126:
            hdr += bytes([mask_bit | n])
        elif n < 65536:
            hdr += bytes([mask_bit | 126]) + struct.pack(">H", n)
        else:
            hdr += bytes([mask_bit | 127]) + struct.pack(">Q", n)
        mask = os.urandom(4)
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        self.sock.sendall(hdr + mask + masked)

    def recv(self, timeout: float) -> Optional[dict]:
        self.sock.settimeout(timeout)
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                chunk = self.sock.recv(4096)
            except socket.timeout:
                return None
            if not chunk:
                raise SystemExit("ws closed")
            self.buf += chunk
            msg = self._take_frame()
            if msg is not None:
                return msg
        return None

    def _take_frame(self) -> Optional[dict]:
        if len(self.buf) < 2:
            return None
        b0, b1 = self.buf[0], self.buf[1]
        opcode = b0 & 0x0F
        ln = b1 & 0x7F
        idx = 2
        if ln == 126:
            if len(self.buf) < 4:
                return None
            ln = struct.unpack(">H", self.buf[2:4])[0]
            idx = 4
        elif ln == 127:
            if len(self.buf) < 10:
                return None
            ln = struct.unpack(">Q", self.buf[2:10])[0]
            idx = 10
        if b1 & 0x80:
            if len(self.buf) < idx + 4:
                return None
            mask = self.buf[idx : idx + 4]
            idx += 4
        else:
            mask = None
        if len(self.buf) < idx + ln:
            return None
        payload = self.buf[idx : idx + ln]
        self.buf = self.buf[idx + ln :]
        if mask:
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        if opcode == 0x8:
            raise SystemExit("ws close frame")
        if opcode == 0x9:
            return self._take_frame()
        if opcode != 0x1:
            return self._take_frame()
        try:
            return json.loads(payload.decode("utf-8"))
        except json.JSONDecodeError:
            return None


def ws_connect(host: str, port: int, timeout: float = 8.0) -> WsBus:
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            sock = socket.create_connection((host, port), timeout=1.0)
            break
        except OSError as e:
            last = e
            time.sleep(0.15)
    else:
        raise SystemExit("ws connect failed: %s" % last)
    key = base64.b64encode(os.urandom(16)).decode("ascii")
    req = (
        "GET / HTTP/1.1\r\n"
        "Host: %s:%d\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        "Sec-WebSocket-Key: %s\r\n"
        "Sec-WebSocket-Version: 13\r\n"
        "\r\n" % (host, port, key)
    )
    sock.sendall(req.encode("ascii"))
    buf = b""
    while b"\r\n\r\n" not in buf:
        chunk = sock.recv(4096)
        if not chunk:
            raise SystemExit("ws handshake closed")
        buf += chunk
    if b"101" not in buf.split(b"\r\n", 1)[0]:
        raise SystemExit("ws handshake failed: %s" % buf[:200])
    expected = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
    if expected.encode() not in buf:
        # some servers still work; continue if 101
        pass
    sock.settimeout(1.0)
    return WsBus(sock)


def wait_type(bus, typ: str, timeout: float = 5.0) -> dict:
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        msg = bus.recv(max(0.05, deadline - time.time()))
        if msg is None:
            continue
        last = msg
        if msg.get("type") == typ:
            return msg
    raise SystemExit("timeout waiting for %s last=%s" % (typ, last))


def drain_until(bus, pred: Callable[[dict], bool], timeout: float = 3.0) -> dict:
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        msg = bus.recv(max(0.05, deadline - time.time()))
        if msg is None:
            continue
        last = msg
        if pred(msg):
            return msg
    raise SystemExit("timeout drain last=%s" % last)


def run_script(bus) -> None:
    seq = 0

    def cid() -> str:
        nonlocal seq
        seq += 1
        return "c-%06d" % seq

    hid = cid()
    bus.send(envelope("hello", hid, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "fox"}))
    hello = wait_type(bus, "hello_ok", 30.0)
    assert hello.get("id") == hid, hello
    assert hello.get("v") == 1
    pl = hello["payload"]
    assert pl.get("actor") == "c1"
    assert pl.get("protocol") == 1
    assert pl.get("persona") == "fox", pl
    assert "fox" in (pl.get("personas") or []), pl
    assert pl.get("arena", {}).get("w") == 1280
    print("hello_ok actor=%s persona=%s tick=%s" % (pl.get("actor"), pl.get("persona"), hello.get("tick")))

    st = wait_type(bus, "state", 3.0)
    ents = {e["id"]: e for e in st["payload"]["entities"]}
    assert "c1" in ents and "e1" in ents, ents.keys()
    c1 = ents["c1"]
    assert c1.get("persona") == "fox", c1
    assert c1.get("fly") is False, c1
    assert c1.get("jump") is True, c1
    assert c1.get("hp_max") == 100, c1
    print("state tick=%s c1=%s" % (st.get("tick"), c1["pos"]))

    bus.send(envelope("ping", cid(), {}))
    pong = wait_type(bus, "pong", 3.0)
    assert pong.get("type") == "pong"
    print("pong ok")

    def act(verb: str, epoch: int, extra: dict) -> dict:
        eid = cid()
        payload = {"verb": verb, "epoch": epoch, "actor": "c1"}
        payload.update(extra)
        bus.send(envelope("action", eid, payload))
        ack = drain_until(bus, lambda m: m.get("type") == "ack" and m.get("id") == eid, 4.0)
        print("ack %s ok=%s code=%s" % (verb, ack["payload"].get("ok"), ack["payload"].get("code")))
        return ack

    a = act("move", 1, {"x": 640.0, "y": 200.0})
    assert a["payload"]["ok"] is True
    a = act("move", 2, {"dx": 1.0, "dy": 0.0})
    assert a["payload"]["ok"] is True
    a = act("stop", 2, {})
    assert a["payload"]["ok"] is True
    a = act("charge", 3, {"on": True})
    assert a["payload"]["ok"] is True
    a = act("charge", 3, {"on": False})
    assert a["payload"]["ok"] is True
    a = act("rest", 4, {"on": True})
    assert a["payload"]["ok"] is True
    busy = act("move", 4, {"x": 400.0, "y": 360.0})
    assert busy["payload"]["ok"] is False and busy["payload"].get("code") == "busy"
    a = act("rest", 4, {"on": False})
    assert a["payload"]["ok"] is True
    denied_fb = act("cast", 5, {"skill": "fireball", "aim": {"dx": 1.0, "dy": 0.0}})
    assert denied_fb["payload"]["ok"] is False
    assert denied_fb["payload"].get("code") == "insufficient_charge", denied_fb
    spark = act("cast", 5, {"skill": "spark", "aim": {"dx": 1.0, "dy": 0.0}})
    assert spark["payload"]["ok"] is True
    a = act("charge", 5, {"on": True})
    assert a["payload"]["ok"] is True
    time.sleep(0.85)
    a = act("cast", 5, {"skill": "fireball", "aim": {"dx": 1.0, "dy": 0.0}})
    assert a["payload"]["ok"] is True

    proj = drain_until(
        bus,
        lambda m: m.get("type") == "state"
        and any(e.get("kind") == "fireball" for e in m.get("payload", {}).get("entities", [])),
        3.0,
    )
    pents = [e for e in proj["payload"]["entities"] if e.get("kind") == "fireball"]
    vel = pents[0].get("vel") or [0, 0]
    speed = (float(vel[0]) ** 2 + float(vel[1]) ** 2) ** 0.5
    assert abs(speed - 400.0) < 1.0, "fireball speed %s want 400" % speed
    print("projectile %s pos=%s ttl=%s speed=%s" % (pents[0]["id"], pents[0]["pos"], pents[0].get("ttl"), speed))

    a = act("cast", 6, {"skill": "iron_claw", "aim": {"dx": 1.0, "dy": 0.0}})
    assert a["payload"]["ok"] is True
    denied = act("cast", 6, {"skill": "tornado", "aim": {"dx": 1.0, "dy": 0.0}})
    assert denied["payload"]["ok"] is False
    assert denied["payload"].get("code") in ("not_learned", "unknown_skill"), denied

    hid2 = cid()
    bus.send(envelope("hello", hid2, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "owl"}))
    hello2 = wait_type(bus, "hello_ok", 8.0)
    assert hello2.get("id") == hid2, hello2
    assert hello2["payload"].get("persona") == "owl", hello2
    st2 = drain_until(
        bus,
        lambda m: m.get("type") == "state"
        and any(e.get("id") == "c1" and e.get("persona") == "owl" for e in m.get("payload", {}).get("entities", [])),
        3.0,
    )
    owl = [e for e in st2["payload"]["entities"] if e.get("id") == "c1"][0]
    assert owl.get("fly") is True, owl
    assert owl.get("jump") is False, owl
    assert owl.get("hp_max") == 70, owl
    print("rebind owl hp_max=%s fly=%s" % (owl.get("hp_max"), owl.get("fly")))

    a = act("charge", 7, {"on": True})
    assert a["payload"]["ok"] is True
    time.sleep(0.85)
    a = act("cast", 7, {"skill": "tornado", "aim": {"dx": 1.0, "dy": 0.0}})
    assert a["payload"]["ok"] is True
    torn = drain_until(
        bus,
        lambda m: m.get("type") == "state"
        and any(e.get("kind") == "tornado" for e in m.get("payload", {}).get("entities", [])),
        3.0,
    )
    tents = [e for e in torn["payload"]["entities"] if e.get("kind") == "tornado"]
    assert tents and float(tents[0].get("radius", 0)) >= 40.0, tents
    print("tornado %s radius=%s" % (tents[0]["id"], tents[0].get("radius")))
    denied2 = act("cast", 7, {"skill": "fireball", "aim": {"dx": 1.0, "dy": 0.0}})
    assert denied2["payload"]["ok"] is False
    assert denied2["payload"].get("code") == "not_learned", denied2

    hid3 = cid()
    bus.send(envelope("hello", hid3, {"role": "controller", "protocol": 1, "actor": "c1", "persona": "weasel"}))
    hello3 = wait_type(bus, "hello_ok", 8.0)
    assert hello3["payload"].get("persona") == "weasel", hello3
    a = act("cast", 8, {"skill": "flurry", "aim": {"dx": 1.0, "dy": 0.0}})
    assert a["payload"]["ok"] is True
    a = act("cast", 8, {"skill": "dash_cut", "aim": {"dx": 1.0, "dy": 0.0}})
    assert a["payload"]["ok"] is True

    bus.send(envelope("speech", cid(), {"actor": "c1", "text": "看招！", "epoch": 8}))
    time.sleep(0.2)
    print("speech sent")
    print("va-bus drive ok")


def spawn_game(root: str, bus: str, port: int, extra: Optional[list] = None) -> subprocess.Popen:
    godot = find_godot()
    game = os.path.join(root, "game")
    cmd = [
        godot,
        "--headless",
        "--audio-driver",
        "Dummy",
        "--path",
        game,
        "--",
        "--bus=%s" % bus,
        "--port=%d" % port,
    ]
    if extra:
        cmd.extend(extra)
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
    )

    def _drain_err() -> None:
        try:
            for line in proc.stderr:
                sys.stderr.write(line)
        except Exception:
            return

    threading.Thread(target=_drain_err, daemon=True).start()
    return proc


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["stdio", "ws"], nargs="?", default="stdio")
    ap.add_argument("--spawn", action="store_true")
    ap.add_argument("--port", type=int, default=9080)
    args = ap.parse_args()
    root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    proc = None
    try:
        if args.mode == "stdio":
            proc = spawn_game(root, "stdio", args.port)
            run_script(StdioBus(proc))
        else:
            if args.spawn:
                proc = spawn_game(root, "ws", args.port)
            bus = ws_connect("127.0.0.1", args.port, timeout=12.0)
            run_script(bus)
            bus.sock.close()
    finally:
        if proc and proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()


if __name__ == "__main__":
    main()
