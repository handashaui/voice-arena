"""va-bus v1 client. Same envelope over stdio NDJSON and websocket text frames."""

import asyncio
import json
import sys
import time
from pathlib import Path

import websockets

PROTOCOL = 1
PING_EVERY = 2.0
PONG_MISS = 5.0
ACK_TIMEOUT = 1.0
WS_BACKOFF = (0.2, 0.5, 1.0, 2.0)
VERBS = ("move", "stop", "charge", "rest", "cast", "interact", "scene")

ROOT = Path(__file__).resolve().parents[1]


def log(msg: str):
    print(msg, file=sys.stderr, flush=True)


def now_ms() -> int:
    return int(time.time() * 1000)


def bind_tool_call(
    name: str,
    arguments: dict | None,
    epoch: int,
    actor: str,
    facing,
    default_skill: str = "fireball",
    allowed_skills: list[str] | tuple[str, ...] | None = None,
) -> dict | None:
    """Map one OpenAI tool_call onto a va-bus action payload. Field names match protocol.md."""
    if name not in VERBS:
        return None
    args = arguments if isinstance(arguments, dict) else {}
    payload = {"verb": name, "epoch": epoch, "actor": actor}
    if name == "cast":
        skill = args.get("skill") or default_skill
        if allowed_skills is not None and skill not in allowed_skills:
            return None
        payload["skill"] = skill
        if args.get("tx") is not None or args.get("ty") is not None:
            payload["aim"] = {"x": args.get("tx", 0), "y": args.get("ty", 0)}
        elif args.get("dx") is not None or args.get("dy") is not None:
            payload["aim"] = {"dx": args.get("dx", 0), "dy": args.get("dy", 0)}
        else:
            fx, fy = (facing or [1.0, 0.0])[:2]
            payload["aim"] = {"dx": float(fx), "dy": float(fy)}
        proj = {k: args[k] for k in ("speed", "damage", "lifetime", "radius", "windup") if k in args}
        if proj:
            payload["proj"] = proj
    elif name == "move":
        for k in ("x", "y", "dx", "dy", "speed"):
            if k in args:
                payload[k] = args[k]
    elif name in ("charge", "rest"):
        payload["on"] = args.get("on")
    elif name == "interact":
        target = args.get("target")
        if not isinstance(target, str) or not target:
            return None
        payload["target"] = target
        if "intent" in args and args["intent"] is not None:
            payload["intent"] = args["intent"]
    elif name == "scene":
        scene = args.get("scene") or args.get("to") or args.get("name")
        if not isinstance(scene, str) or scene.strip().lower() not in ("cave", "desktop"):
            return None
        payload["scene"] = scene.strip().lower()
        pose = args.get("pose")
        if isinstance(pose, str) and pose.strip():
            payload["pose"] = pose.strip().lower()
        for k in ("src", "dest"):
            if isinstance(args.get(k), str) and args[k].strip():
                payload[k] = args[k].strip()
    return payload


class Bus:
    def __init__(
        self,
        mode: str,
        *,
        url: str | None = None,
        spawn: list[str] | None = None,
        actor: str = "c1",
        persona: str = "fox",
    ):
        if mode not in ("ws", "stdio"):
            raise ValueError(f"bus mode {mode}")
        self.mode = mode
        self.url = url or "ws://127.0.0.1:9080"
        self.spawn = spawn
        self.actor = actor
        self.persona = persona or "fox"
        self.latest_state: dict | None = None
        self.latest_tick: int = 0
        self.hello_ok_payload: dict | None = None
        self._running = False
        self._seq = 0
        self._ws = None
        self._proc: asyncio.subprocess.Process | None = None
        self._hello_ok = asyncio.Event()
        self._pending: dict[str, tuple] = {}
        self._last_pong = time.monotonic()
        self._fatal = False
        self._task: asyncio.Task | None = None
        self._ping_task: asyncio.Task | None = None
        self._ack_task: asyncio.Task | None = None
        self._inbox: list[dict] = []
        self.sent: list[dict] = []
        self.latest_world_event: dict | None = None
        self.on_world_event = None
        self.on_state = None

    def _next_id(self) -> str:
        self._seq += 1
        return f"c-{self._seq:06d}"

    def actor_facing(self):
        for e in (self.latest_state or {}).get("entities") or []:
            if e.get("id") == self.actor:
                f = e.get("facing") or [1.0, 0.0]
                return [float(f[0]), float(f[1])]
        return [1.0, 0.0]

    async def start(self):
        self._running = True
        self._last_pong = time.monotonic()
        if self.mode == "ws":
            self._task = asyncio.create_task(self._ws_loop())
        else:
            if not self.spawn:
                raise ValueError("stdio bus needs spawn")
            self._task = asyncio.create_task(self._stdio_loop())
        self._ping_task = asyncio.create_task(self._ping_loop())
        self._ack_task = asyncio.create_task(self._ack_watch())
        await asyncio.wait_for(self._hello_ok.wait(), timeout=8)

    async def close(self):
        self._running = False
        self.on_world_event = None
        self.on_state = None
        self._hello_ok.set()
        await self._drop()
        for t in (self._task, self._ping_task, self._ack_task):
            if t is not None:
                t.cancel()
        await asyncio.gather(
            *(t for t in (self._task, self._ping_task, self._ack_task) if t is not None),
            return_exceptions=True,
        )

    async def send_action(self, payload: dict) -> str | None:
        if not await self._wait_bound():
            log("drop action, not bound")
            return None
        mid = await self._send("action", payload)
        if mid:
            self._pending[mid] = (payload.get("verb"), payload.get("epoch"), time.monotonic())
        return mid

    async def send_speech(self, text: str, epoch: int) -> str | None:
        if not await self._wait_bound():
            log("drop speech, not bound")
            return None
        return await self._send("speech", {"actor": self.actor, "text": text, "epoch": epoch})

    def take_inbox(self) -> list[dict]:
        """Test helper: inbound messages copied for asserts."""
        out = self._inbox[:]
        return out

    async def _wait_bound(self) -> bool:
        if self._hello_ok.is_set():
            return True
        try:
            await asyncio.wait_for(self._hello_ok.wait(), timeout=4)
        except asyncio.TimeoutError:
            return False
        return self._hello_ok.is_set() and self._running

    def _envelope(self, typ: str, payload: dict, mid: str | None = None) -> dict:
        return {
            "v": PROTOCOL,
            "type": typ,
            "id": mid or self._next_id(),
            "t_ms": now_ms(),
            "payload": payload if payload is not None else {},
        }

    async def _send(self, typ: str, payload: dict, id: str | None = None) -> str | None:
        obj = self._envelope(typ, payload, id)
        try:
            await self._send_raw(obj)
        except Exception as e:
            log(f"send failed: {e}")
            return None
        return obj["id"]

    async def _send_raw(self, obj: dict):
        self.sent.append(obj)
        data = json.dumps(obj, ensure_ascii=False, separators=(",", ":"))
        if self.mode == "ws":
            ws = self._ws
            if ws is None:
                raise RuntimeError("ws not connected")
            await ws.send(data)
        else:
            proc = self._proc
            if proc is None or proc.stdin is None:
                raise RuntimeError("stdio child not connected")
            proc.stdin.write(data.encode("utf-8") + b"\n")
            await proc.stdin.drain()

    async def _send_hello(self):
        self._hello_ok.clear()
        await self._send(
            "hello",
            {
                "role": "controller",
                "protocol": PROTOCOL,
                "actor": self.actor,
                "persona": self.persona,
            },
        )

    async def _drop(self):
        ws, self._ws = self._ws, None
        proc, self._proc = self._proc, None
        if ws is not None:
            try:
                await ws.close()
            except Exception:
                pass
        if proc is not None:
            if proc.stdin:
                try:
                    proc.stdin.close()
                except Exception:
                    pass
            try:
                proc.kill()
            except ProcessLookupError:
                pass
            try:
                await asyncio.wait_for(proc.wait(), timeout=1)
            except Exception:
                pass
        self._hello_ok.clear()

    async def _ws_loop(self):
        i = 0
        while self._running and not self._fatal:
            try:
                async with websockets.connect(self.url) as ws:
                    self._ws = ws
                    i = 0
                    self._last_pong = time.monotonic()
                    await self._send_hello()
                    async for raw in ws:
                        if isinstance(raw, bytes):
                            await self._send("error", {"code": "bad_frame", "msg": "binary frames are a protocol error"})
                            continue
                        try:
                            msg = json.loads(raw)
                        except json.JSONDecodeError as e:
                            await self._send("error", {"code": "bad_json", "msg": str(e)})
                            continue
                        self._dispatch(msg)
            except Exception as e:
                if self._running and not self._fatal:
                    log(f"ws reconnect: {e}")
            finally:
                self._ws = None
                if self._running:
                    self._hello_ok.clear()
            if not self._running or self._fatal:
                return
            delay = WS_BACKOFF[min(i, len(WS_BACKOFF) - 1)]
            i += 1
            log(f"ws reconnect in {delay}s")
            await asyncio.sleep(delay)

    async def _stdio_loop(self):
        i = 0
        while self._running and not self._fatal:
            try:
                self._proc = await asyncio.create_subprocess_exec(
                    *self.spawn,
                    stdin=asyncio.subprocess.PIPE,
                    stdout=asyncio.subprocess.PIPE,
                    stderr=None,
                )
                i = 0
                self._last_pong = time.monotonic()
                await self._send_hello()
                assert self._proc.stdout is not None
                while True:
                    line = await self._proc.stdout.readline()
                    if not line:
                        break
                    text = line.decode("utf-8").strip()
                    if not text:
                        continue
                    try:
                        msg = json.loads(text)
                    except json.JSONDecodeError as e:
                        await self._send("error", {"code": "bad_json", "msg": str(e)})
                        continue
                    self._dispatch(msg)
                rc = await self._proc.wait()
                raise RuntimeError(f"stdio child exited {rc}")
            except Exception as e:
                if self._running and not self._fatal:
                    log(f"stdio reconnect: {e}")
            finally:
                self._proc = None
                if self._running:
                    self._hello_ok.clear()
            if not self._running or self._fatal:
                return
            delay = WS_BACKOFF[min(i, len(WS_BACKOFF) - 1)]
            i += 1
            log(f"stdio reconnect in {delay}s")
            await asyncio.sleep(delay)

    def _dispatch(self, msg: dict):
        self._inbox.append(msg)
        if len(self._inbox) > 400:
            del self._inbox[:200]
        if not isinstance(msg, dict):
            return
        if "v" not in msg or "type" not in msg:
            asyncio.create_task(self._send("error", {"code": "bad_envelope", "msg": "missing v or type"}))
            return
        if msg.get("v") != PROTOCOL:
            asyncio.create_task(self._send("error", {"code": "bad_version", "msg": "v must be 1"}))
            self._fatal = True
            asyncio.create_task(self.close())
            return
        typ = msg.get("type")
        payload = msg.get("payload") if isinstance(msg.get("payload"), dict) else {}
        if typ == "hello_ok":
            if payload.get("actor"):
                self.actor = payload["actor"]
            self.hello_ok_payload = payload
            self._hello_ok.set()
            log(f"hello_ok actor={self.actor}")
        elif typ == "state":
            self.latest_state = payload
            tick = msg.get("tick")
            if tick is not None:
                try:
                    self.latest_tick = int(tick)
                except (TypeError, ValueError):
                    pass
            self._invoke_cb(self.on_state, payload)
        elif typ == "ack":
            self._pending.pop(msg.get("id"), None)
            if not payload.get("ok"):
                log(f"ack reject {payload.get('code')} {payload.get('msg')}")
        elif typ == "error":
            log(f"bus error {payload}")
            if payload.get("code") == "bad_version":
                self._fatal = True
                asyncio.create_task(self.close())
        elif typ == "world_event":
            self.latest_world_event = payload
            self._invoke_cb(self.on_world_event, payload)
        elif typ == "ping":
            asyncio.create_task(self._send("pong", payload, id=msg.get("id")))
        elif typ == "pong":
            self._last_pong = time.monotonic()
        # unknown types ignored

    def _invoke_cb(self, cb, payload):
        if cb is None:
            return
        try:
            result = cb(payload)
        except Exception as e:
            log(f"bus handler: {e}")
            return
        if asyncio.iscoroutine(result):
            asyncio.create_task(self._await_world_event(result))

    async def _await_world_event(self, coro):
        try:
            await coro
        except Exception as e:
            log(f"world_event handler: {e}")

    async def _ping_loop(self):
        while self._running and not self._fatal:
            await asyncio.sleep(PING_EVERY)
            if not self._running:
                return
            ready = self._ws is not None if self.mode == "ws" else self._proc is not None
            if not ready or not self._hello_ok.is_set():
                self._last_pong = time.monotonic()
                continue
            await self._send("ping", {})
            if time.monotonic() - self._last_pong > PONG_MISS:
                log("pong timeout, reconnect")
                await self._drop()

    async def _ack_watch(self):
        while self._running:
            await asyncio.sleep(0.2)
            now = time.monotonic()
            expired = [i for i, (_, _, t) in list(self._pending.items()) if now - t > ACK_TIMEOUT]
            for mid in expired:
                verb, ep, _ = self._pending.pop(mid, (None, None, None))
                log(f"ack timeout id={mid} verb={verb} epoch={ep}")
