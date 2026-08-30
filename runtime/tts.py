"""Tts: Fish Audio live websocket。文本流式喂入, 16k int16 pcm 流式产出。"""

import os
from collections.abc import AsyncIterator

import numpy as np
import ormsgpack
import websockets

# Current-stack ids. Runtime reads get_stack()["tts"]; these stay as the fallback snapshot.
RATE = 16000
MODEL = "fish-audio/s2.1-pro"
VOICE = "e80ea225770f42f79d50aa98be3cedfc"   # cand_c, 试听后选定; 备选样本在 UserSimulator out/voices/
URL = "wss://litellm.telos-agent.com/fish_audio/v1/tts/live?model=s2.1-pro"


class TtsSession:
    """一次回复一条会话: start -> feed*N -> finish; audio() 持续产出 pcm 直到服务端收尾。"""

    def __init__(self, voice=None, stack=None):
        from stack import get_stack

        st = stack or get_stack()
        cfg = st.get("tts") or {}
        self._url = cfg.get("url") or URL
        self._model = cfg.get("model") or MODEL
        self._voice = voice or cfg.get("voice") or VOICE
        self._rate = int(cfg.get("sample_rate") or RATE)
        self._format = cfg.get("format") or "pcm"
        self._latency = cfg.get("latency") or "balanced"
        self._chunk_length = int(cfg.get("chunk_length") or 100)
        self._ws = None

    async def start(self):
        self._ws = await websockets.connect(
            self._url,
            additional_headers={
                "Authorization": f"Bearer {os.environ['LITELLM_API_KEY']}"
            },
            open_timeout=8,
        )
        await self._send({
            "event": "start",
            "request": {
                "text": "",
                "format": self._format,       # 裸 16k pcm, spike 已验证 sample_rate 参数生效
                "sample_rate": self._rate,
                "reference_id": self._voice,  # s2 是音色克隆模型, 不钉 id 每个会话随机换人
                "latency": self._latency,
                "chunk_length": self._chunk_length,   # 韵律缓冲交给 Fish 服务端, 客户端不再切句
            },
        })

    async def feed(self, text: str):
        await self._send({"event": "text", "text": text})

    async def flush(self):
        """提示 Fish 把已收到的文本先合成, 不等 chunk_length 攒满。"""
        await self._send({"event": "flush"})

    async def finish(self):
        """文本发完时调用; 音频继续从 audio() 流出直到服务端 finish 事件。"""
        await self._send({"event": "flush"})
        await self._send({"event": "stop"})

    async def audio(self) -> AsyncIterator[np.ndarray]:
        """产出 int16 pcm 块; 只有 finish(reason=stop) 算正常结束, 其他 reason 抛错。"""
        pending = b""
        async for message in self._ws:
            event = ormsgpack.unpackb(message)
            name = event.get("event")
            if name == "audio":
                pending += event["audio"]
                usable = len(pending) - len(pending) % 2   # int16 对齐, 奇数尾字节留到下一块
                if usable:
                    yield np.frombuffer(pending[:usable], dtype="<i2")
                    pending = pending[usable:]
            elif name == "finish":
                if event.get("reason") != "stop":
                    raise RuntimeError(event.get("message", "fish audio finish error"))
                break
        await self._ws.close()

    async def abort(self):
        """被打断时调用: 直接关 ws。按网关文档这是独立终态, 不重试不重放。"""
        if self._ws:
            await self._ws.close()
        self._ws = None

    async def _send(self, payload: dict):
        await self._ws.send(ormsgpack.packb(payload))
