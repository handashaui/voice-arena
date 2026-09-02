#!/usr/bin/env python3
"""Live-probe one named ASR / LLM / TTS stack.

Prints model ids and latency. Exits non-zero if a required probe fails.
Unit tests must not call this against the live gateway.

  .venv/bin/python tools/probe_stack.py --stack fast
  .venv/bin/python tools/probe_stack.py --stack current --dry-run
"""

from __future__ import annotations

import argparse
import asyncio
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "runtime"))

from loop import bypass_gateway_proxy, load_gateway_key  # noqa: E402
from stack import apply_cli_overrides, load_stack  # noqa: E402


def parse_args(argv=None):
    p = argparse.ArgumentParser(description="probe a named ASR/LLM/TTS stack")
    p.add_argument("--stack", default="current")
    p.add_argument("--dry-run", action="store_true", help="print ids only; no gateway")
    p.add_argument("--persona", default="fox")
    return p.parse_args(argv)


def print_ids(stack: dict) -> None:
    asr = stack.get("asr") or {}
    llm = stack.get("llm") or {}
    tts = stack.get("tts") or {}
    print(f"stack {stack.get('name')}")
    print(f"asr {asr.get('model')} {asr.get('url')}")
    print(f"llm {llm.get('model')} thinking={llm.get('enable_thinking')}")
    print(f"tts {tts.get('model')} {tts.get('url')}")
    print(f"voice {tts.get('voice')}")


async def probe_llm(stack: dict, key: str) -> dict:
    from openai import AsyncOpenAI

    cfg = stack.get("llm") or {}
    gw = stack.get("gateway") or {}
    model = cfg["model"]
    base = cfg.get("base_url") or gw.get("base_url")
    client = AsyncOpenAI(base_url=base, api_key=key)
    t0 = time.monotonic()
    ttft = None
    text = ""
    kwargs = dict(
        model=model,
        messages=[{"role": "user", "content": "只回复一个字：好"}],
        stream=True,
        temperature=0,
        max_tokens=16,
    )
    if "enable_thinking" in cfg:
        kwargs["extra_body"] = {"enable_thinking": bool(cfg.get("enable_thinking"))}
    try:
        resp = await asyncio.wait_for(client.chat.completions.create(**kwargs), timeout=25)
        async for line in resp.response.aiter_lines():
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if not data or data == "[DONE]":
                continue
            payload = json.loads(data)
            if payload.get("error"):
                raise RuntimeError(str(payload["error"])[:240])
            choices = payload.get("choices") or []
            if not choices:
                continue
            content = (choices[0].get("delta") or {}).get("content") or ""
            if content and ttft is None:
                ttft = time.monotonic() - t0
            text += content
        ok = bool(text.strip())
        err = None if ok else "empty content"
    except Exception as e:
        ok = False
        err = f"{type(e).__name__}: {e}"[:240]
        ttft = ttft
    total = time.monotonic() - t0
    await client.close()
    return {
        "part": "llm",
        "id": model,
        "ok": ok,
        "ttft_s": None if ttft is None else round(ttft, 3),
        "total_s": round(total, 3),
        "error": err,
    }


async def probe_asr(stack: dict, key: str) -> dict:
    import numpy as np
    import websockets
    from volcengine_audio import (
        STTAudioFormatV3,
        STTResultType,
        VolcengineAsrFunctionsV3,
        VolcengineAsrRequestV3,
    )

    cfg = stack.get("asr") or {}
    model = cfg["model"]
    url = cfg["url"]
    rate = int(cfg.get("sample_rate") or 16000)
    t0 = time.monotonic()
    first = None
    nmsg = 0
    err = None
    ok = True
    try:
        if str(cfg.get("provider") or "").lower() == "dashscope":
            from asr import Asr

            session = Asr(stack)
            await session.start()
            pcm = (
                0.2
                * np.sin(2 * np.pi * 220 * np.arange(int(rate * 0.4)) / rate)
                * 32767
            ).astype(np.int16)
            frame = 512
            for i in range(0, len(pcm), frame):
                await session.feed(pcm[i : i + frame])
            await session.finish()
            nmsg = 1
            first = time.monotonic() - t0
            return {
                "part": "asr",
                "id": model,
                "ok": True,
                "first_msg_s": round(first, 3),
                "total_s": round(time.monotonic() - t0, 3),
                "nmsg": nmsg,
                "error": None,
            }
        request = VolcengineAsrRequestV3(
            audio=VolcengineAsrRequestV3.Audio(
                format=STTAudioFormatV3.pcm,
                rate=rate,
                language=cfg.get("language") or "zh-CN",
            ),
            request=VolcengineAsrRequestV3.Request(
                model_name=cfg.get("model_name") or "bigmodel",
                enable_itn=True,
                enable_punc=True,
                show_utterances=True,
                result_type=STTResultType.single,
            ),
        )
        ws = await websockets.connect(
            f"{url}?model={model}",
            additional_headers={"Authorization": f"Bearer {key}"},
            open_timeout=8,
        )
        seq = 1
        await ws.send(
            VolcengineAsrFunctionsV3.generate_asr_full_client_request(
                sequence=seq,
                request_params=request.model_dump(exclude_none=True),
                compression=True,
            )
        )
        pcm = (0.2 * np.sin(2 * np.pi * 220 * np.arange(int(rate * 0.4)) / rate) * 32767).astype(
            np.int16
        )
        raw = pcm.tobytes()
        frame = 512 * 2
        for i in range(0, len(raw), frame):
            seq += 1
            await ws.send(
                VolcengineAsrFunctionsV3.generate_asr_audio_only_request(
                    sequence=seq, audio=raw[i : i + frame]
                )
            )
        seq += 1
        await ws.send(VolcengineAsrFunctionsV3.generate_asr_audio_only_request(sequence=seq, audio=b""))
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            try:
                message = await asyncio.wait_for(ws.recv(), timeout=max(0.05, deadline - time.monotonic()))
            except asyncio.TimeoutError:
                break
            nmsg += 1
            if first is None:
                first = time.monotonic() - t0
            try:
                result = VolcengineAsrFunctionsV3.parse_response(message)
            except Exception:
                continue
            if isinstance(result, dict) and result.get("is_last_package"):
                break
        await ws.close()
        if nmsg == 0:
            ok = False
            err = "no asr websocket messages"
    except Exception as e:
        ok = False
        err = f"{type(e).__name__}: {e}"[:240]
    return {
        "part": "asr",
        "id": model,
        "ok": ok,
        "first_msg_s": None if first is None else round(first, 3),
        "total_s": round(time.monotonic() - t0, 3),
        "nmsg": nmsg,
        "error": err,
    }


async def probe_tts(stack: dict, key: str) -> dict:
    import ormsgpack
    import websockets

    cfg = stack.get("tts") or {}
    model = cfg["model"]
    url = cfg["url"]
    voice = cfg.get("voice")
    t0 = time.monotonic()
    first = None
    nbytes = 0
    err = None
    ok = True
    try:
        if str(cfg.get("provider") or "").lower() == "dashscope":
            from tts import TtsSession

            session = TtsSession(voice, stack)
            await session.start()
            await session.feed("看招。")
            await session.finish()
            async for pcm in session.audio():
                size = int(pcm.nbytes)
                nbytes += size
                if first is None and size:
                    first = time.monotonic() - t0
            if nbytes == 0:
                ok = False
                err = "no pcm bytes"
            return {
                "part": "tts",
                "id": model,
                "ok": ok,
                "ttfb_s": None if first is None else round(first, 3),
                "total_s": round(time.monotonic() - t0, 3),
                "bytes": nbytes,
                "error": err,
            }
        ws = await websockets.connect(
            url,
            additional_headers={"Authorization": f"Bearer {key}"},
            open_timeout=8,
        )
        await ws.send(
            ormsgpack.packb(
                {
                    "event": "start",
                    "request": {
                        "text": "",
                        "format": cfg.get("format") or "pcm",
                        "sample_rate": int(cfg.get("sample_rate") or 16000),
                        "reference_id": voice,
                        "latency": cfg.get("latency") or "balanced",
                        "chunk_length": int(cfg.get("chunk_length") or 100),
                    },
                }
            )
        )
        await ws.send(ormsgpack.packb({"event": "text", "text": "看招。"}))
        await ws.send(ormsgpack.packb({"event": "flush"}))
        await ws.send(ormsgpack.packb({"event": "stop"}))
        async for message in ws:
            event = ormsgpack.unpackb(message)
            name = event.get("event")
            if name == "audio":
                audio = event.get("audio") or b""
                nbytes += len(audio)
                if first is None and audio:
                    first = time.monotonic() - t0
            elif name == "finish":
                if event.get("reason") != "stop":
                    ok = False
                    err = str(event.get("message") or "fish finish error")
                break
        await ws.close()
        if nbytes == 0 and ok:
            ok = False
            err = "no pcm bytes"
    except Exception as e:
        ok = False
        err = f"{type(e).__name__}: {e}"[:240]
    return {
        "part": "tts",
        "id": model,
        "ok": ok,
        "ttfb_s": None if first is None else round(first, 3),
        "total_s": round(time.monotonic() - t0, 3),
        "bytes": nbytes,
        "error": err,
    }


async def live(stack: dict) -> int:
    bypass_gateway_proxy(stack)
    key = load_gateway_key(stack)
    rows = []
    failed = 0
    for fn in (probe_llm, probe_asr, probe_tts):
        row = await fn(stack, key)
        rows.append(row)
        flag = "ok" if row["ok"] else "FAIL"
        extra = row.get("ttft_s") or row.get("ttfb_s") or row.get("first_msg_s")
        line = f"{flag} {row['part']} {row['id']} latency={extra}s total={row['total_s']}s"
        if row.get("error"):
            line += f" err={row['error']}"
        print(line, flush=True)
        if not row["ok"]:
            failed += 1
    return 1 if failed else 0


def main(argv=None):
    args = parse_args(argv)
    stack = apply_cli_overrides(load_stack(args.stack), persona=args.persona)
    print_ids(stack)
    if args.dry_run:
        return 0
    return asyncio.run(live(stack))


if __name__ == "__main__":
    raise SystemExit(main())
