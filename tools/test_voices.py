#!/usr/bin/env python3
"""Voice catalog tests. No live Fish gateway."""

from __future__ import annotations

import asyncio
import json
import os
import sys
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "runtime"))

import ormsgpack

from tts import (
    TtsSession,
    load_catalog,
    reference_id_for_persona,
    resolve_reference_id,
    voice_key_for_persona,
)

SALES_VOICE = "e80ea225770f42f79d50aa98be3cedfc"
LOCKED = {
    "fox-jingling": "b61e6776c64144239274379fc4445fc7",
    "fox-juese1": "c603e3c067584ae0af3bf7a44f429939",
    "owl-aojiao": "8639d5c156bd4554b8deca511e5cade8",
    "owl-haibara": "6c26626eda5a43a394e964bad534a81c",
    "weasel-huobao": "df5d3404030f4c3a90f638931f3471d5",
    "weasel-adxuejie": "7f92f8afb8ec43bf81429cc1c9199cb1",
}


def check(cond, msg):
    if not cond:
        raise AssertionError(msg)


def test_catalog_maps_personas():
    catalog = load_catalog()
    ids = {p: reference_id_for_persona(p, catalog) for p in ("fox", "owl", "weasel")}
    check(len(set(ids.values())) == 3, f"persona defaults must be distinct: {ids}")
    check(ids["fox"] == LOCKED["fox-jingling"], ids)
    check(ids["owl"] == LOCKED["owl-aojiao"], ids)
    check(ids["weasel"] == LOCKED["weasel-huobao"], ids)
    for key, rid in LOCKED.items():
        check(catalog["voices"][key]["reference_id"] == rid, key)
        check(resolve_reference_id(key, catalog) == rid, key)
    dumped = json.dumps(catalog)
    check(SALES_VOICE not in dumped, "sales voice must not be in the catalog")
    src = (ROOT / "runtime" / "tts.py").read_text(encoding="utf-8")
    check(SALES_VOICE not in src, "sales voice still hardcoded in tts.py")
    print("ok voices catalog")


def test_unknown_persona_fallback():
    fox_key = voice_key_for_persona("fox")
    fox_id = reference_id_for_persona("fox")
    check(voice_key_for_persona("not-a-persona") == fox_key, "unknown persona key")
    check(voice_key_for_persona("") == fox_key, "empty persona key")
    check(voice_key_for_persona("  ") == fox_key, "blank persona key")
    check(reference_id_for_persona("mystery-spirit") == fox_id, "unknown persona id")
    check(fox_id != LOCKED["owl-aojiao"], fox_id)
    print("ok unknown persona fallback")


async def test_tts_session_sends_reference_id():
    os.environ.setdefault("LITELLM_API_KEY", "test-key")
    catalog = load_catalog()
    captured = {}

    class FakeWS:
        def __init__(self):
            self.sent = []

        async def send(self, data):
            self.sent.append(data)

        async def close(self):
            pass

    async def fake_connect(url, additional_headers=None, open_timeout=None):
        captured["url"] = url
        captured["headers"] = additional_headers
        ws = FakeWS()
        captured["ws"] = ws
        return ws

    with patch("tts.websockets.connect", fake_connect):
        for persona in ("fox", "owl", "weasel"):
            rid = reference_id_for_persona(persona, catalog)
            key = voice_key_for_persona(persona, catalog)
            session = TtsSession(key)
            check(session.reference_id == rid, (persona, session.reference_id, rid))
            await session.start()
            payload = ormsgpack.unpackb(captured["ws"].sent[0])
            check(payload["event"] == "start", payload)
            check(payload["request"]["reference_id"] == rid, payload)
            check(captured["url"] == catalog["live_url"], captured["url"])

        raw_id = LOCKED["owl-haibara"]
        session = TtsSession(raw_id)
        check(session.reference_id == raw_id, session.reference_id)
        await session.start()
        payload = ormsgpack.unpackb(captured["ws"].sent[0])
        check(payload["request"]["reference_id"] == raw_id, payload)

    raised = False
    try:
        TtsSession()
    except TypeError:
        raised = True
    check(raised, "TtsSession() must require a voice")
    print("ok TtsSession start reference_id")


async def run_tests():
    test_catalog_maps_personas()
    test_unknown_persona_fallback()
    await test_tts_session_sends_reference_id()


if __name__ == "__main__":
    asyncio.run(run_tests())
    print("all voice tests passed")
