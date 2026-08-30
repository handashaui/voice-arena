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
PERSONAS = ("fox", "owl", "weasel")
GENDERS = ("female", "male")


def check(cond, msg):
    if not cond:
        raise AssertionError(msg)


def test_catalog_maps_personas():
    catalog = load_catalog()
    voices = catalog["voices"]
    ids = [entry["reference_id"] for entry in voices.values()]
    check(len(voices) == 6, f"want 6 voices, got {list(voices)}")
    check(len(set(ids)) == 6, f"reference_id must be unique: {ids}")
    females = [k for k, v in voices.items() if v["gender"] == "female"]
    males = [k for k, v in voices.items() if v["gender"] == "male"]
    check(len(females) == 3 and len(males) == 3, f"female={females} male={males}")

    pv = catalog["persona_voices"]
    for persona in PERSONAS:
        slot = pv[persona]
        for gender in GENDERS:
            key = slot[gender]
            check(key in voices, f"{persona}.{gender} -> {key}")
            check(voices[key]["gender"] == gender, (persona, gender, key))
            check(voices[key]["reference_id"], key)

    defaults = {p: reference_id_for_persona(p, catalog) for p in PERSONAS}
    check(len(set(defaults.values())) == 3, f"persona defaults must be distinct: {defaults}")
    check(voice_key_for_persona("fox", catalog) == pv["fox"]["female"], "fox default female")
    check(voice_key_for_persona("owl", catalog) == pv["owl"]["female"], "owl default female")
    check(voice_key_for_persona("weasel", catalog) == pv["weasel"]["male"], "weasel default male")
    check("persona_alts" not in catalog, "persona_alts is not the product shape")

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
    owl_id = reference_id_for_persona("owl")
    check(fox_id != owl_id, (fox_id, owl_id))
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
        for persona in PERSONAS:
            rid = reference_id_for_persona(persona, catalog)
            key = voice_key_for_persona(persona, catalog)
            session = TtsSession(key)
            check(session.reference_id == rid, (persona, session.reference_id, rid))
            await session.start()
            payload = ormsgpack.unpackb(captured["ws"].sent[0])
            check(payload["event"] == "start", payload)
            check(payload["request"]["reference_id"] == rid, payload)
            check(captured["url"] == catalog["live_url"], captured["url"])

        raw_id = catalog["voices"]["owl-male"]["reference_id"]
        session = TtsSession(raw_id)
        check(session.reference_id == raw_id, session.reference_id)
        await session.start()
        payload = ormsgpack.unpackb(captured["ws"].sent[0])
        check(payload["request"]["reference_id"] == raw_id, payload)

        male_key = catalog["persona_voices"]["fox"]["male"]
        session = TtsSession(male_key)
        check(session.reference_id == resolve_reference_id(male_key, catalog), session.reference_id)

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
