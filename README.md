# voice-arena

`contracts/` is the source of truth for va-bus v1 (this).
`runtime/` is the Python controller, ported from UserSimulator.
`game/` is the Godot 4 project.
`tools/` holds run/dev scripts.
Opponent trainer: `tools/run_opponent.sh` (binds `e1` on the same websocket as the player).
`docs/` holds how-to-run notes.
Combat/feel numbers: `docs/params.md`.
ASR / LLM / TTS / 音色 swap map: `docs/techstack.md`.
Named stacks: `configs/stacks/` (`current` / `fast` use LiteLLM; `dashscope` calls Alibaba Cloud directly).
Play locally with `tools/play.sh --stack current` (Godot window + voice controller).
Direct DashScope: `export DASHSCOPE_API_KEY='sk-...' && tools/play.sh --stack dashscope`.
Conda setup: `conda env create -f environment.yml && conda activate voice-arena`.
The game layer and the Python control/voice layer implement against `contracts/` independently and in parallel.
Do not treat either side as the owner of the wire format.
