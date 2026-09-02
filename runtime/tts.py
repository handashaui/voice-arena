"""Streaming TTS for Fish Audio (LiteLLM) and direct DashScope."""

from __future__ import annotations

import base64
import json
import os
import re
import uuid
from collections.abc import AsyncIterator
from pathlib import Path

import numpy as np
import ormsgpack
import websockets

# Current-stack ids. Runtime reads get_stack()["tts"]; these stay as the fallback snapshot.
# Voice ids live in contracts/voices.json. Prefer catalog keys over a hardcoded 音色.
RATE = 16000
MODEL = "fish-audio/s2.1-pro"
URL = "wss://litellm.telos-agent.com/fish_audio/v1/tts/live?model=s2.1-pro"
CATALOG_PATH = Path(__file__).resolve().parents[1] / "contracts" / "voices.json"
FALLBACK_PERSONA = "fox"
_REF_ID_RE = re.compile(r"^[0-9a-f]{32}$")


def load_catalog(path: Path | None = None) -> dict:
    """Load contracts/voices.json. Voice ids live only in that file."""
    data = json.loads((path or CATALOG_PATH).read_text(encoding="utf-8"))
    voices = data.get("voices")
    if not isinstance(voices, dict) or not voices:
        raise ValueError("contracts/voices.json: voices must be a non-empty object")
    if not data.get("live_url"):
        raise ValueError("contracts/voices.json: live_url required")
    for key, entry in voices.items():
        if not entry.get("reference_id"):
            raise ValueError(f"contracts/voices.json: voices[{key}] missing reference_id")
        if entry.get("gender") not in ("female", "male"):
            raise ValueError(f"contracts/voices.json: voices[{key}] gender must be female or male")
    persona_voices = data.get("persona_voices") or {}
    for persona, slot in persona_voices.items():
        if not isinstance(slot, dict):
            raise ValueError(f"contracts/voices.json: persona_voices[{persona}] must be an object")
        for gender in ("female", "male"):
            key = slot.get(gender)
            if key not in voices:
                raise ValueError(f"contracts/voices.json: persona_voices[{persona}].{gender}={key!r} missing from voices")
            if voices[key].get("gender") != gender:
                raise ValueError(f"contracts/voices.json: voices[{key}] gender mismatch for {persona}.{gender}")
    for persona, key in (data.get("persona_default") or {}).items():
        if key not in voices:
            raise ValueError(f"contracts/voices.json: persona_default[{persona}]={key!r} missing from voices")
    if FALLBACK_PERSONA not in (data.get("persona_default") or {}):
        raise ValueError(f"contracts/voices.json: persona_default.{FALLBACK_PERSONA} required")
    if FALLBACK_PERSONA not in persona_voices:
        raise ValueError(f"contracts/voices.json: persona_voices.{FALLBACK_PERSONA} required")
    return data


def voice_key_for_persona(persona: str, catalog: dict | None = None) -> str:
    """persona_default lookup. Unknown or empty persona falls back to fox."""
    catalog = catalog or load_catalog()
    defaults = catalog["persona_default"]
    name = (persona or "").strip()
    key = defaults.get(name)
    if key:
        return key
    return defaults[FALLBACK_PERSONA]


def resolve_reference_id(voice: str, catalog: dict | None = None) -> str:
    """Catalog key or Fish reference_id -> reference_id."""
    catalog = catalog or load_catalog()
    voices = catalog["voices"]
    if voice in voices:
        return voices[voice]["reference_id"]
    for entry in voices.values():
        if entry["reference_id"] == voice:
            return voice
    if _REF_ID_RE.fullmatch(voice or ""):
        return voice
    raise KeyError(f"unknown voice {voice!r}")


def reference_id_for_persona(persona: str, catalog: dict | None = None) -> str:
    catalog = catalog or load_catalog()
    return resolve_reference_id(voice_key_for_persona(persona, catalog), catalog)


class TtsSession:
    """一次回复一条会话: start -> feed*N -> finish; audio() 持续产出 pcm 直到服务端收尾。"""

    def __init__(self, voice: str, stack=None):
        """voice is a stack voice id, catalog key, or Fish reference_id."""
        if not voice:
            raise ValueError("TtsSession requires a catalog key or reference_id")
        from stack import get_stack

        st = stack or get_stack()
        cfg = st.get("tts") or {}
        self._stack = st
        self._provider = str(cfg.get("provider") or "fish").lower()
        self.voice = voice
        if self._provider == "dashscope":
            self.reference_id = voice
            catalog = {}
        else:
            catalog = load_catalog()
            self.reference_id = resolve_reference_id(voice, catalog)
        self._voice = self.reference_id
        self._url = cfg.get("url") or catalog.get("live_url") or URL
        self._model = cfg.get("model") or catalog.get("model") or MODEL
        self._rate = int(cfg.get("sample_rate") or RATE)
        self._format = cfg.get("format") or "pcm"
        self._latency = cfg.get("latency") or "balanced"
        self._chunk_length = int(cfg.get("chunk_length") or 100)
        self._mode = cfg.get("mode") or "server_commit"
        self._language = cfg.get("language") or "Chinese"
        self._workspace_env = str(cfg.get("workspace_env") or "DASHSCOPE_WORKSPACE_ID")
        self._pending_text = False
        self._ws = None

    async def start(self):
        from auth import service_api_key

        url = self._url
        if self._provider == "dashscope" and "model=" not in url:
            url += ("&" if "?" in url else "?") + f"model={self._model}"
        headers = {
            "Authorization": f"Bearer {service_api_key(self._stack, 'tts')}"
        }
        workspace = os.environ.get(self._workspace_env)
        if self._provider == "dashscope" and workspace:
            headers["X-DashScope-WorkSpace"] = workspace
        self._ws = await websockets.connect(
            url,
            additional_headers=headers,
            open_timeout=8,
        )
        if self._provider == "dashscope":
            await self._send({
                "event_id": f"event_{uuid.uuid4().hex}",
                "type": "session.update",
                "session": {
                    "voice": self._voice,
                    "mode": self._mode,
                    "language_type": self._language,
                    "response_format": self._format,
                    "sample_rate": self._rate,
                },
            })
            return
        await self._send({
            "event": "start",
            "request": {
                "text": "",
                "format": self._format,       # 裸 16k pcm, spike 已验证 sample_rate 参数生效
                "sample_rate": self._rate,
                "reference_id": self.reference_id,  # s2 是音色克隆模型, 不钉 id 每个会话随机换人
                "latency": self._latency,
                "chunk_length": self._chunk_length,   # 韵律缓冲交给 Fish 服务端, 客户端不再切句
            },
        })

    async def feed(self, text: str):
        if self._provider == "dashscope":
            if not text:
                return
            self._pending_text = True
            await self._send({
                "event_id": f"event_{uuid.uuid4().hex}",
                "type": "input_text_buffer.append",
                "text": text,
            })
            return
        await self._send({"event": "text", "text": text})

    async def flush(self):
        """Ask the provider to synthesize buffered text now."""
        if self._provider == "dashscope":
            if not self._pending_text:
                return
            self._pending_text = False
            await self._send({
                "event_id": f"event_{uuid.uuid4().hex}",
                "type": "input_text_buffer.commit",
            })
            return
        await self._send({"event": "flush"})

    async def finish(self):
        """文本发完时调用; 音频继续从 audio() 流出直到服务端 finish 事件。"""
        if self._provider == "dashscope":
            await self.flush()
            await self._send({
                "event_id": f"event_{uuid.uuid4().hex}",
                "type": "session.finish",
            })
            return
        await self._send({"event": "flush"})
        await self._send({"event": "stop"})

    async def audio(self) -> AsyncIterator[np.ndarray]:
        """产出 int16 pcm 块; 只有 finish(reason=stop) 算正常结束, 其他 reason 抛错。"""
        pending = b""
        async for message in self._ws:
            if self._provider == "dashscope":
                if isinstance(message, bytes):
                    message = message.decode("utf-8")
                event = json.loads(message)
                name = event.get("type")
                if name == "error":
                    error = event.get("error") or {}
                    raise RuntimeError(error.get("message") or "DashScope TTS error")
                if name == "response.audio.delta":
                    pending += base64.b64decode(event.get("delta") or "")
                elif name == "session.finished":
                    break
                else:
                    continue
            else:
                event = ormsgpack.unpackb(message)
                name = event.get("event")
                if name == "audio":
                    pending += event["audio"]
                elif name == "finish":
                    if event.get("reason") != "stop":
                        raise RuntimeError(event.get("message", "fish audio finish error"))
                    break
            usable = len(pending) - len(pending) % 2
            if usable:
                yield np.frombuffer(pending[:usable], dtype="<i2")
                pending = pending[usable:]
        await self._ws.close()

    async def abort(self):
        """被打断时调用: 直接关 ws。按网关文档这是独立终态, 不重试不重放。"""
        if self._ws:
            await self._ws.close()
        self._ws = None

    async def _send(self, payload: dict):
        if self._provider == "dashscope":
            await self._ws.send(json.dumps(payload, ensure_ascii=False))
        else:
            await self._ws.send(ormsgpack.packb(payload))
