# runtime

Python controller for voice-arena.
Ported from UserSimulator: VAD / ASR / LLM / TTS stay the same shape.
`bus.py` is the va-bus v1 client (stdio NDJSON and websocket text frames).

Captain play command (window + this controller): `tools/play.sh`.

Launch this process from the repo root:

```
python tools/run.py --bus ws
python tools/run.py --stack fast --bus ws
python tools/run.py --stack dashscope --bus ws
python tools/run.py --bus stdio
python tools/run.py --bus ws --persona owl
python tools/run.py --bus ws --stub --text "冲上去用火球" --no-tts --fake-llm
tools/play.sh --stack current
```

`--stack current|fast|dashscope` loads `configs/stacks/<name>.yaml` (default `current`).
`--stub` talks to `tools/stub_bus.py` instead of Godot.
`files` is controller-only (sandbox `data/desktop`). `scene` is a wire verb (cave <-> desktop).
`--text` injects one command and skips mic / VAD / ASR.
`--persona fox|owl|weasel` selects kit + prompt (default `fox`).
TTS voices live in `contracts/voices.json`.
Each 精灵 has one female and one male 声优 voice in `persona_voices`; `TtsSession` uses `persona_default`.
`--llm-model` / `--voice` override one run.
Swap map: `docs/techstack.md`.

Opponent trainer (silent, commands `e1`, no mic):

```
python tools/run_opponent.py --bus ws
python tools/run_opponent.py --bus ws --stub --fake-llm --once
```

`tools/run_opponent.sh` attaches to `ws://127.0.0.1:9080` as `e1` and does not spawn Godot.
Default model: `dashscope/qwen3.7-flash` (`VA_OPPONENT_MODEL` to override).
Prompt: `runtime/trainer_prompt.md`.
Logs: `data/battles/*.jsonl`.

Deps: `runtime/pyproject.toml` (same stack as UserSimulator, plus `sounddevice` for local mic).
Credentials: `current` / `fast` use `LITELLM_API_KEY`, or `ANTHROPIC_AUTH_TOKEN` from `~/.claude/settings.json`; direct `dashscope` uses `DASHSCOPE_API_KEY`.
Do not copy keys from other projects' `.env` files.

Player-owned combos persist in `data/combos.json` (controller-only `combine` tool).
Voice 「把火球和铁抓合成我的招」 writes a kit row; later `cast` of that id fires the two source skills.

Companion memory persists in `data/memory.json` (inspect-then-update, one slot per persona).
After a Boulder fight (or any `match_over`), player orders plus the outcome land in that file and a short 羁绊 block is injected into the next persona prompt.
Kitsu also speaks one recall line into the arena bubble.
More fights raise bond `相识` → `默契` → `羁绊`.
Not a new verb.

Contract tests (no game, no mic):

```
python tools/test_controller.py
```
