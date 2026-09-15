# How to run

Captain-facing commands for a local checkout.
Game details: `game/README.md`.
Controller details: `runtime/README.md`.
Wire spec: `contracts/protocol.md`.

System `/usr/bin/python3` is 3.9 and cannot run the controller.
Godot 4.7.2-stable does not need to be on `PATH`.

## Play

One command opens the Godot window and starts the voice controller.

```
tools/play.sh --stack current
tools/play.sh --stack fast
tools/play.sh --stack dashscope
```

The window is the game server (`ws://127.0.0.1:9080`).
Microphone, VAD, ASR, LLM, and TTS live in the controller, not in Godot.
Windowed boot is poster (Hey Kitsu!) then C 环形 select, then the stamped dry-dirt valley.
Speak after the line `mic open, listening`.
「把火球和铁抓合成我的招」 learns a player-owned skill (saved in `data/combos.json`); later 「放我的招」 casts it.
After a fight ends, Kitsu stores the player's orders plus what happened in `data/memory.json` and recalls a prior line next time (HUD: `Kitsu remembers`).
Closing the Godot window stops the controller and releases the mic (`--watch-pid`).
`tools/play.sh` creates `.venv` if needed, imports `game/.godot` on first open, and will not spawn a second Godot if port 9080 is already this game.

Dry check of the two-process contract (no window, no mic):

```
tools/play.sh --check
```

## Tutorial

One Godot window. No mic, no agent, no ASR, no LLM, no TTS.
Skips the poster and C-ring select.
Opens on the whole valley and plays `game/tutorial_main.gd` as a combat-engine lab.
`plan_when` runs `tools/if_charge_dodge.py` when the turtle charges.
Silence is expected.

```
tools/run_tutorial.sh
```

Do not use `tools/play.sh` or `tools/run.py` for this path.

## Map watch

One Godot window. No mic, no agent, no tutorial autoplay.
Skips the poster and C-ring select.
Opens on the whole valley and idles so you can judge the stamped lookbook parts.
Silence is expected.

```
tools/run_map.sh
```

Do not use `tools/play.sh` or `tools/run.py` for this path.

## 3D valley

One Godot window. No mic, no agent, no tutorial autoplay.
Skips the poster and C-ring select.
Opens the 3D named-block valley idle so the captain can walk.
WASD or arrows step; Space or E melts the brick in front.

```
tools/run_world.sh
```

The 2D stamped map stays on `tools/run_map.sh` as reference.
Do not use that as this watch path.

## 3D skills

One Godot window. No mic, no agent, no valley picker.
Skips the poster and C-ring select.
Opens a small dirt grid with a few brick blocks.
WASD or arrows step. Keys 1-6 fire the fox kit one at a time.

```
tools/run_skills.sh
```

Do not use `tools/play.sh` or `tools/run_world.sh` for this path.

Inject one spoken line without the mic (still needs the game window):

```
tools/play.sh --stack current -- --text "用火球" --no-tts
```

`--stack current|fast|dashscope` loads `configs/stacks/<name>.yaml` (ASR / LLM / TTS / 音色).
Default stack is `current` (today's Doubao SAUC + qwen3.6-27b + Fish s2.1-pro).
`fast` is the probed playtest stack (`dashscope/qwen3.7-flash` + v1 音色).
`dashscope` bypasses LiteLLM and calls Qwen realtime ASR, Qwen chat, and Qwen realtime TTS directly.

For direct DashScope, export your key before playing:

```
export DASHSCOPE_API_KEY='sk-your-key'
tools/play.sh --stack dashscope
```

The shipped direct stack uses China (Beijing) endpoints. DashScope API keys are region-specific; if your key was created in another region, change both HTTP and WebSocket hosts in `configs/stacks/dashscope.yaml`. If your key belongs to a workspace, optionally export `DASHSCOPE_WORKSPACE_ID`.

For the existing LiteLLM `current` / `fast` path, use `ANTHROPIC_AUTH_TOKEN` from `~/.claude/settings.json`, or `LITELLM_API_KEY`.
Do not copy keys from other projects' `.env` files.

`tools/run_game.sh` and `tools/run.py` stay as internals.

## Setup

### Conda

From the repo root, create and activate the Python 3.12 environment:

```
conda env create -f environment.yml
conda activate voice-arena
```

To apply later dependency changes:

```
conda env update -f environment.yml --prune
```

`environment.yml` also installs PortAudio for microphone playback/capture, pins a binary-compatible Torch/Torchaudio pair, and installs the controller from `runtime/pyproject.toml` in editable mode. `tools/play.sh` and `tools/run_opponent.sh` prefer the activated conda environment (except conda `base`).

Tests in the activated environment:

```
python tools/test_controller.py
```

### `.venv` alternative

From the repo root:

```
tools/setup.sh
```

Creates `.venv` with Python 3.12 (prefers `uv`) and installs `runtime/pyproject.toml`.
`runtime/uv.lock` is the pinned dep set.
Set `PYTHON=` if 3.12 is not at `~/.local/bin/python3.12`.
Set `GODOT=` if the binary is not at `~/.local/opt/godot-4.7.2/Godot.app`.
When no non-base conda environment is active, `tools/play.sh` runs setup if `.venv` is missing.

## Tests

Stub bus only. No Godot, no mic, no gateway:

```
.venv/bin/python tools/test_controller.py
```

Arena map load path and `play.sh` two-process contract (Godot optional for the headless boot check):

```
python3 tools/test_play.py
```

## Internals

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

Proves handshake, 20 Hz `state`, the combat verbs, spark / charged fireball / iron_claw / tornado, and speech without the voice lane:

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
python3 tools/test_cave.py
python3 tools/test_desktop.py
python3 tools/test_engine.py
```

`test_cave.py` passes `--boss-ai` so 岩龟 Boulder actually charges. Headless without that flag leaves the boss idle.

## Controller

Against a running game (windowed websocket default):

```
tools/run_game.sh
.venv/bin/python tools/run.py --bus ws
.venv/bin/python tools/run.py --bus ws --persona owl
```

`--persona fox` (default) / `owl` / `weasel` selects kit + prompt and the TTS voice in `contracts/voices.json` (`persona_default`; each 精灵 also has a male and female 声优 voice).

Stdio spawn (controller starts the game; Godot is resolved the same way as `tools/run_game.sh`):

```
.venv/bin/python tools/run.py --bus stdio
```

Stub bus, no Godot, no mic:

```
.venv/bin/python tools/run.py --stack current --bus ws --stub --text "冲上去用火球" --no-tts --fake-llm
.venv/bin/python tools/run.py --stack fast --bus ws --persona owl
```

`--llm-model` and `--voice` override one run.
`--stub` talks to `tools/stub_bus.py`.
`--text` injects one spoken command and skips mic / VAD / ASR.
`--persona fox|owl|weasel` selects the kit and system prompt (default `fox`) and binds it on `hello`.
Swap map and probe notes: `docs/techstack.md`.
Live probe: `.venv/bin/python tools/probe_stack.py --stack fast`.

## Opponent trainer

The player controller binds `c1`.
The AI trainer binds `e1` on the same websocket.
Start a match with three processes.
The trainer never spawns Godot.

Windowed:

```
tools/run_game.sh
tools/play.sh --stack current
tools/run_opponent.sh --stack current
```

If 9080 is already the game, `tools/play.sh` and `tools/run_opponent.sh` attach.
They do not start a second Godot.

Stub, no Godot, no gateway:

```
.venv/bin/python tools/run_opponent.py --bus ws --stub --fake-llm --once
```

Default opponent model is stack `trainer_llm.model` (`dashscope/qwen3.7-flash` on both `current` and `fast`).
Override with `VA_OPPONENT_MODEL` or `--model`.
`--stack` selects `configs/stacks/<name>.yaml` the same way as the player controller.
Battle JSONL: `data/battles/*.jsonl` (gitignored).
Schema: `docs/battles.md`.
