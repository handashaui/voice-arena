import asyncio
import base64
import json
import os
import sys
import uuid

import numpy as np
import websockets
from volcengine_audio import (
    STTAudioFormatV3,
    STTResultType,
    VolcengineAsrFunctionsV3,
    VolcengineAsrRequestV3,
)

# Current-stack ids. Runtime reads get_stack()["asr"]; these stay as the fallback snapshot.
RATE = 16000
URL = "wss://litellm.telos-agent.com/doubao/asr/sauc/bigmodel_async"
MODEL = "volcengine/doubao-asr-sauc-2.0"


def _definite_text(result: dict) -> str:
    """从一条 SAUC 响应里抠出已定稿(definite)的文本。"""
    message = result.get("message")
    payload = message if isinstance(message, dict) else result
    inner = payload.get("result")
    if not isinstance(inner, dict):
        return ""
    utterances = inner.get("utterances")
    if isinstance(utterances, list):
        parts = []
        for u in utterances:
            if isinstance(u, dict) and u.get("definite"):
                text = str(u.get("text") or "").strip()
                parts.append(text)
        joined = " ".join(p for p in parts if p).strip()
        if joined:
            return joined
    if result.get("is_last_package"):
        return str(inner.get("text") or "").strip()
    return ""


class Asr:
    def __init__(self, stack=None):
        from stack import get_stack

        self._stack = stack or get_stack()
        cfg = self._stack.get("asr") or {}
        self._provider = str(cfg.get("provider") or "volcengine").lower()
        self._url = cfg.get("url") or URL
        self._model = cfg.get("model") or MODEL
        self._rate = int(cfg.get("sample_rate") or RATE)
        self._language = cfg.get("language") or "zh-CN"
        self._model_name = cfg.get("model_name") or "bigmodel"
        self._finish_timeout = float(cfg.get("finish_timeout") or 2.0)
        self._workspace_env = str(cfg.get("workspace_env") or "DASHSCOPE_WORKSPACE_ID")
        self._ws = None
        self._seq = 0
        self._reader: asyncio.Task | None = None
        self.latest = ""

    async def start(self):
        """建立 ASR WebSocket 并发送初始化请求。"""
        self.latest = ""
        if self._provider == "dashscope":
            await self._start_dashscope()
            return

        from auth import service_api_key

        request = VolcengineAsrRequestV3(
            audio=VolcengineAsrRequestV3.Audio(
                format=STTAudioFormatV3.pcm, rate=self._rate, language=self._language
            ),
            request=VolcengineAsrRequestV3.Request(
                model_name=self._model_name,
                enable_itn=True,
                enable_punc=True,
                show_utterances=True,
                result_type=STTResultType.single,
            ),
        )
        self._ws = await websockets.connect(
            f"{self._url}?model={self._model}",
            additional_headers={
                "Authorization": f"Bearer {service_api_key(self._stack, 'asr')}"
            },
            open_timeout=8,
        )

        self._seq = 1

        await self._ws.send(
            VolcengineAsrFunctionsV3.generate_asr_full_client_request(
                sequence=self._seq,
                request_params=request.model_dump(exclude_none=True),
                compression=True,
            )
        )
        self._reader = asyncio.create_task(self._collect())

    async def feed(self, pcm: np.ndarray):
        """把说话期间收到的一帧 PCM 发送给 ASR。"""
        if self._provider == "dashscope":
            audio = base64.b64encode(pcm.astype("<i2", copy=False).tobytes()).decode("ascii")
            await self._send_dashscope("input_audio_buffer.append", audio=audio)
            return

        self._seq += 1
        await self._ws.send(
            VolcengineAsrFunctionsV3.generate_asr_audio_only_request(
                sequence=self._seq, audio=pcm.astype(np.int16).tobytes()
            )
        )

    async def finish(self) -> str:
        """发送空包结束本轮识别，并等待最终文本。"""
        if self._provider == "dashscope":
            await self._send_dashscope("input_audio_buffer.commit")
            await self._send_dashscope("session.finish")
        else:
            self._seq += 1
            await self._ws.send(
                VolcengineAsrFunctionsV3.generate_asr_audio_only_request(
                    sequence=self._seq,
                    audio=b"",
                )
            )
        try:
            text = await asyncio.wait_for(self._reader, timeout=self._finish_timeout)
            return text or self.latest
        except asyncio.TimeoutError:
            reader = self._reader
            if reader:
                reader.cancel()
                await asyncio.gather(reader, return_exceptions=True)
            return self.latest
        finally:
            await self._ws.close()
            self._ws, self._reader = None, None

    async def abort(self):
        """关闭当前 ASR 连接并放弃未完成的识别结果。"""
        reader, ws = self._reader, self._ws
        self._ws, self._reader = None, None
        if reader:
            reader.cancel()
            await asyncio.gather(reader, return_exceptions=True)
        if ws:
            await ws.close()

    async def _collect(self) -> str:
        """持续读取 ASR 响应，并合并已经定稿的文本。"""
        if self._provider == "dashscope":
            return await self._collect_dashscope()

        texts: list[str] = []
        async for message in self._ws:
            try:
                result = VolcengineAsrFunctionsV3.parse_response(message)
            except Exception:
                continue
            if not isinstance(result, dict):
                continue
            text = _definite_text(result)
            if text:
                texts.append(text)
                self.latest = " ".join(dict.fromkeys(texts)).strip()
                print(f"[asr] partial: {text}", file=sys.stderr, flush=True)
            if result.get("is_last_package"):
                break

        return " ".join(dict.fromkeys(texts)).strip()

    async def _start_dashscope(self):
        from auth import service_api_key

        url = self._url
        if "model=" not in url:
            url += ("&" if "?" in url else "?") + f"model={self._model}"
        headers = {
            "Authorization": f"Bearer {service_api_key(self._stack, 'asr')}"
        }
        workspace = os.environ.get(self._workspace_env)
        if workspace:
            headers["X-DashScope-WorkSpace"] = workspace
        self._ws = await websockets.connect(
            url,
            additional_headers=headers,
            open_timeout=8,
        )
        await self._send_dashscope(
            "session.update",
            session={
                "input_audio_format": "pcm",
                "sample_rate": self._rate,
                "input_audio_transcription": {"language": self._language},
                "turn_detection": None,
            },
        )
        self._reader = asyncio.create_task(self._collect())

    async def _send_dashscope(self, event_type: str, **payload):
        event = {
            "event_id": f"event_{uuid.uuid4().hex}",
            "type": event_type,
            **payload,
        }
        await self._ws.send(json.dumps(event, ensure_ascii=False))

    async def _collect_dashscope(self) -> str:
        final = ""
        async for message in self._ws:
            if isinstance(message, bytes):
                message = message.decode("utf-8")
            event = json.loads(message)
            event_type = event.get("type")
            if event_type == "error":
                error = event.get("error") or {}
                raise RuntimeError(error.get("message") or "DashScope ASR error")
            if event_type == "conversation.item.input_audio_transcription.text":
                preview = f"{event.get('text') or ''}{event.get('stash') or ''}".strip()
                if preview:
                    self.latest = preview
                    print(f"[asr] partial: {preview}", file=sys.stderr, flush=True)
            elif event_type == "conversation.item.input_audio_transcription.completed":
                final = str(event.get("transcript") or "").strip()
                if final:
                    self.latest = final
            elif event_type == "session.finished":
                break
        return final or self.latest
