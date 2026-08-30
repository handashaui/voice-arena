# runtime

Python controller for voice-arena.
Ported from UserSimulator: VAD / ASR / LLM / TTS stay the same shape.
`bus.py` is the va-bus v1 client (stdio NDJSON and websocket text frames).

Launch from the repo root:

```
python tools/run.py --bus ws
python tools/run.py --bus stdio
python tools/run.py --bus ws --stub --text "冲上去用火球" --no-tts --fake-llm
python tools/run.py --bus ws --persona owl
```

`--stub` talks to `tools/stub_bus.py` instead of Godot.
`--text` injects one command and skips mic / VAD / ASR.
`--persona fox|owl|weasel` selects kit + prompt (default `fox`).

Deps: `runtime/pyproject.toml` (same stack as UserSimulator, plus `sounddevice` for local mic).
Gateway: `LITELLM_API_KEY`, or `ANTHROPIC_AUTH_TOKEN` from `~/.claude/settings.json`.
Do not copy keys from other projects' `.env` files.

Contract tests (no game, no mic):

```
python tools/test_controller.py
```
