# How to run

Captain-facing commands for a local checkout.
Game details: `game/README.md`.
Controller details: `runtime/README.md`.
Wire spec: `contracts/protocol.md`.

System `/usr/bin/python3` is 3.9 and cannot run the controller.
Godot 4.7.2-stable does not need to be on `PATH`.

## Setup

From the repo root:

```
tools/setup.sh
```

Creates `.venv` with Python 3.12 (prefers `uv`) and installs `runtime/pyproject.toml`.
`runtime/uv.lock` is the pinned dep set.
Set `PYTHON=` if 3.12 is not at `~/.local/bin/python3.12`.
Set `GODOT=` if the binary is not at `~/.local/opt/godot-4.7.2/Godot.app`.

## Tests

Stub bus only. No Godot, no mic, no gateway:

```
.venv/bin/python tools/test_controller.py
```

## Boot the game

Windowed websocket (`ws://127.0.0.1:9080`):

```
tools/run_game.sh
```

Headless stdio:

```
tools/run_game.sh --headless --bus=stdio
```

Headless websocket:

```
tools/run_game.sh --headless --bus=ws --port=9080
```

First open imports the `game/` project (writes gitignored `game/.godot/`).
`tools/run_game.sh` finds Godot 4.7.2-stable at `~/.local/opt/godot-4.7.2/`, or via `GODOT=`.

## Hand-drive the bus

Proves handshake, 20 Hz `state`, the five verbs, fireball / iron_claw / tornado, and speech without the voice lane:

```
.venv/bin/python tools/bus_drive.py stdio
.venv/bin/python tools/bus_drive.py ws --spawn
```

`bus_drive.py` is stdlib-only, so `python3 tools/bus_drive.py` also works.

## Feel numbers

`docs/params.md` is the global parameter document (arena, move bands, jump cap, charge/rest, per-skill table).
Headless timing check against the real Godot arena:

```
python3 tools/tune_check.py
```

## Controller

Against a running game (windowed websocket default):

```
tools/run_game.sh
.venv/bin/python tools/run.py --bus ws
```

Stdio spawn (controller starts the game; Godot is resolved the same way as `tools/run_game.sh`):

```
.venv/bin/python tools/run.py --bus stdio
```

Stub bus, no Godot, no mic:

```
.venv/bin/python tools/run.py --bus ws --stub --text "冲上去用火球" --no-tts --fake-llm
.venv/bin/python tools/run.py --bus ws --persona owl
```

`--stub` talks to `tools/stub_bus.py`.
`--text` injects one spoken command and skips mic / VAD / ASR.
`--persona fox|owl|weasel` selects the kit and system prompt (default `fox`) and binds it on `hello`.
Gateway key (live LLM/TTS only): `ANTHROPIC_AUTH_TOKEN` from `~/.claude/settings.json`, or `LITELLM_API_KEY`.
Do not copy keys from other projects' `.env` files.

## Opponent trainer

The player controller binds `c1`.
The AI trainer binds `e1` on the same websocket.
There is no `tools/play.sh` on this base.
Start a match with three processes.
The trainer never spawns Godot.

Windowed:

```
tools/run_game.sh
.venv/bin/python tools/run.py --bus ws
tools/run_opponent.sh
```

If 9080 is already the game, `tools/run_opponent.sh` attaches.
It does not start a second Godot.

Stub, no Godot, no gateway:

```
.venv/bin/python tools/run_opponent.py --bus ws --stub --fake-llm --once
```

Default opponent model is `dashscope/qwen3.7-flash` with thinking off.
Override with `VA_OPPONENT_MODEL` or `--model`.
Battle JSONL: `data/battles/*.jsonl` (gitignored).
Schema: `docs/battles.md`.
