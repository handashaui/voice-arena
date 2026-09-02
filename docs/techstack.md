# Tech stack

Captain-facing swap map for the live player lane.
One named YAML file is a full stack.
Flip ASR / LLM / TTS / 音色 without editing Python constants.

Probed 2026-08-31 against `https://litellm.telos-agent.com/v1` with the same key loader as `runtime/loop.py` (`load_gateway_key`).
Catalog `GET /v1/models` returned 162 ids.
No secrets in this file.

Default stack is `current`.
`fast` is proven live on this key and is the recommended playtest stack.
`current` stays the fallback that must keep working.
`dashscope` is the opt-in path that calls Alibaba Cloud Model Studio directly.

## How to flip

```
tools/play.sh --stack current
tools/play.sh --stack fast
tools/play.sh --stack dashscope
.venv/bin/python tools/run.py --stack fast --bus ws
.venv/bin/python tools/run.py --stack current --bus ws --stub --text "冲上去用火球" --no-tts --fake-llm
.venv/bin/python tools/probe_stack.py --stack fast
.venv/bin/python tools/probe_stack.py --stack current --dry-run
```

`--stack NAME` loads `configs/stacks/<NAME>.yaml`.
Unknown names exit 2 and prints the stack files currently available.
Optional one-off flags: `--llm-model` and `--voice` (persona key, label, gender, or a 32-char Fish `reference_id`).
No plugin framework, no registry service, no factory ABC.
Provider branches live only at the ASR and TTS protocol boundaries.

## Recommended fast playtest stack

Points at `configs/stacks/fast.yaml`.

| Surface | Id | Why |
| --- | --- | --- |
| ASR | `volcengine/doubao-asr-sauc-2.0` streaming SAUC | Same protocol as today. Faster ASR ids were not a proven streaming upgrade. |
| LLM | `dashscope/qwen3.7-flash` | Smallest Qwen-flash-class chat that this key actually ran. TTFT 0.588s vs current 0.852s. Tool `cast` worked in 0.586s. |
| TTS | Fish live `s2.1-pro` | Same live ws as today. `s1` / `s2-pro` also work but were not consistently faster with v1 音色. |
| 音色 | fox 噜妹, owl 傲娇学妹, weasel 热血少年 | v1 listen defaults. Fish `reference_id` is a config field. |

`current` is `configs/stacks/current.yaml`: Doubao SAUC 2.0, `dashscope/qwen3.6-27b`, Fish `s2.1-pro`, hardcoded voice `e80ea225770f42f79d50aa98be3cedfc` for every 精灵.

## Swap surfaces

### Gateway

Base URL: `https://litellm.telos-agent.com/v1`.
Key: `LITELLM_API_KEY` or `ANTHROPIC_AUTH_TOKEN` from env or `~/.claude/settings.json`.
Same company gateway.
Do not copy keys from other projects' `.env` files.
A leftover `HTTP_PROXY` makes LiteLLM / ASR / TTS `ConnectTimeout`.
`runtime/loop.py` `bypass_gateway_proxy` adds `localhost`, `127.0.0.1`, `.telos-agent.com`, `litellm.telos-agent.com` to `NO_PROXY`.
Stack YAML repeats that list under `gateway.no_proxy` so captains can see it.
Credential selection is stack-aware in `runtime/auth.py`.

### Direct DashScope

`configs/stacks/dashscope.yaml` keeps the same controller and va-bus loop while replacing all three remote model calls:

| Surface | Direct service |
| --- | --- |
| ASR | `qwen3-asr-flash-realtime` over the DashScope realtime WebSocket |
| LLM | `qwen3.7-flash` through DashScope's OpenAI-compatible endpoint, thinking off |
| TTS | `qwen3-tts-flash-realtime` over the DashScope realtime WebSocket |

Set `DASHSCOPE_API_KEY`; `current` and `fast` continue to use the LiteLLM credentials above. The checked-in hosts are China (Beijing). Keys are region-specific, so a Singapore or US key needs the corresponding HTTP and WebSocket hosts in the YAML. `DASHSCOPE_WORKSPACE_ID` is optional and becomes the `X-DashScope-WorkSpace` header for realtime calls.

Run it with:

```
export DASHSCOPE_API_KEY='sk-your-key'
tools/play.sh --stack dashscope
```

### Mic / VAD

Mic is local `sounddevice` duplex at 16 kHz mono int16, block 512.
Device is the system default (`mic.device: default`).
Preroll is 30 frames (~960 ms at 512/16k) so ASR sees the start of a word (`mic.preroll_frames`).
VAD is Silero, window 512, speech on after 100 ms above 0.7, speech off after 900 ms below 0.7.
TTS playback mutes the duplex capture path so loudspeaker echo cannot barge-in.
Those numbers live in the stack YAML.
This PR documents them.
`Asr` / `Llm` / `TtsSession` are the classes that actually read the loaded stack.
Mic device selection is a future one-line `sounddevice` argument, not a plugin.

### ASR

Play loop is streaming SAUC websocket, not batch.
Current: `volcengine/doubao-asr-sauc-2.0` at `wss://litellm.telos-agent.com/doubao/asr/sauc/bigmodel_async?model=...`, language `zh-CN`, Doubao `model_name=bigmodel`.
`runtime/asr.py` reads `asr.model` / `asr.url` / `asr.language` / `asr.sample_rate` / `asr.model_name` from the stack.

Candidates probed 2026-08-31 (short tone pcm, empty transcript expected):

| Id / URL | Result |
| --- | --- |
| `volcengine/doubao-asr-sauc-2.0` + `.../sauc/bigmodel_async` | Works. First ws message 0.627s. Current. |
| `volcengine/doubao-asr-sauc-1.0` + same async URL | Works. First message 0.555s. Not enough quality evidence to switch. |
| `volcengine/doubao-asr-sauc-2.0` + `.../sauc/bigmodel` (non-async) | Works. Noisier (27 messages on a tone). Keep async. |
| `volcengine/doubao-asr-flash` on the SAUC URL | WS accepted (LiteLLM path passthrough). Do not treat as a different streaming model. |
| `volcengine/doubao-asr-flash` `POST /v1/audio/transcriptions` | Endpoint live. Tone returned Doubao `20000003` `[Normal silence audio]`. Batch, not the play loop. |
| `volcengine/doubao-asr-auc-2.0` transcriptions | HTTP 404. Catalog listed it; this key cannot call it. |
| `qwen-audio-3.0-asr-flash` transcriptions | HTTP 404. Catalog listed it; this key cannot call it. |

Do not invent gateway model ids.
A faster streaming ASR than SAUC 2.0 was not proven, so `fast` keeps SAUC 2.0.

### Player LLM

Current: `dashscope/qwen3.6-27b` at `https://litellm.telos-agent.com/v1`, `temperature: 0.7`, `enable_thinking: false`, tools from `contracts/tools.json` (persona-filtered).
`runtime/llm.py` reads `llm.model` / `llm.base_url` / `llm.temperature` / `llm.enable_thinking`.

Candidates probed 2026-08-31 (streamed chat, thinking off, "只回复一个字：好"):

| Id | TTFT | Notes |
| --- | --- | --- |
| `dashscope/qwen3.6-27b` | 0.852s | Current. Tools `cast` ok (1.246s). |
| `dashscope/qwen3.7-flash` | 0.588s | Fast pick. Tools `cast` ok (0.586s). |
| `dashscope/qwen3.5-27b` | 1.855s | Works, slower. |
| `gemini/gemini-2.5-flash-lite` | 1.680s | Works, slower than Qwen flash. |
| `gemini-3.1-flash-lite-preview` | 1.972s | Works, slower. |
| `gemini/gemini-3.5-flash` | 1.250s | Empty visible content on this prompt (no TTFT). |
| `gpt-5-nano` | fail | HTTP 400: gpt-5 models reject `temperature=0`. |
| `volcengine/qwen3-8b` | fail | HTTP 404: catalog id, upstream endpoint missing. |
| `volcengine/doubao-seed-2-0-mini-260215` | 1.376s | Works, slower than Qwen flash. |
| `volcengine/doubao-seed-2-0-lite-260215` | 3.042s | Works, slower. |
| `deepseek-v4-flash` | 1.607s | Works, slower. |

`fast` points at `dashscope/qwen3.7-flash`.
Never switch default to an unprobed id.

### Opponent trainer LLM

Implemented on `main` as `runtime/trainer.py` (commands `e1`, no mic / TTS).
Swap points, in order: `--model`, env `VA_OPPONENT_MODEL`, then stack `trainer_llm.model`.
`tools/run_opponent.sh --stack current|fast|dashscope` loads the same YAML as the player controller.
All shipped stacks point trainer_llm at Qwen 3.7 Flash (thinking off, temperature 0.4); the direct stack omits the LiteLLM provider prefix.
Fallback if that id vanishes: `dashscope/qwen3.6-27b` (`FALLBACK_OPPONENT_MODEL` in `trainer.py`).
The player loop does not read `trainer_llm`.

### TTS

Current: Fish live websocket `wss://litellm.telos-agent.com/fish_audio/v1/tts/live?model=s2.1-pro`.
Code constant `tts.model` is `fish-audio/s2.1-pro` (hyphen).
Gateway catalog id is `fish_audio/s2.1-pro` (underscore).
The live query string is `model=s2.1-pro`.
16 kHz int16 pcm, `latency: balanced`, `chunk_length: 100`.
`runtime/tts.py` `TtsSession` reads `tts.url` / `tts.voice` / `tts.sample_rate` / `tts.format` / `tts.latency` / `tts.chunk_length`.
`if provider == "fish"` is enough; do not add a Plugin ABC.

Candidates probed 2026-08-31 (short "看招。", first pcm byte):

| Id | Result |
| --- | --- |
| Fish live `s2.1-pro` | Works. TTFB ~0.74-1.36s depending on voice and run. Current. |
| Fish live `s2-pro` | Works. TTFB 0.85s on the hardcoded voice, 1.72s on 噜妹 in one run. Not a reliable win. |
| Fish live `s1` | Works. Not consistently faster with 噜妹. |
| Fish live `s2.1-pro` `latency=low` | Works. Not faster than `balanced` here. |
| `fish_audio/s1` HTTP `/v1/audio/speech` | Clip ok, 1.07s to full pcm. Underscore id. Not the live play path. |
| `fish-audio/s2.1-pro` HTTP `/v1/audio/speech` | HTTP 400 invalid model name (hyphen vs catalog underscore). |
| `volcengine/doubao-tts-2.0` HTTP `/v1/audio/speech` | Clip ok, 1.095s. Different protocol. Not wired. |
| `qwen-audio-3.0-tts-flash` HTTP | Timeout 20s. |

`fast` keeps Fish live `s2.1-pro`.
Clip / Doubao TTS stay documented, not default.

### 音色 / voice id

Voice is a config field, not a Python constant.
v1 listen defaults (from `docs/voices/README.md` on PR 1, copied here so this PR does not depend on that merge): fox-female 噜妹, owl-female 傲娇学妹, weasel-male 热血少年.

Fish `reference_id` values copied from `origin/fm/va-tts-voices-1` `contracts/voices.json`:

| 精灵 | 女 | 男 | v1 default |
| --- | --- | --- | --- |
| fox | 噜妹 `6e11bc618a194622a80f2cd42f565761` | 活泼少年 `1d22153de73c44758463bf4120759c7f` | female |
| owl | 傲娇学妹 `a1600a7b5e544805bfc5a71b5be8fc9e` | 动漫男 `b5dccb710011463ca79f884d830e2c79` | female |
| weasel | 带刺少女 `e4a00c17e33a48d6baf7f17667637d55` | 热血少年 `a4820cddb419424eba5b22a2cbed747a` | male |

`current` pins every 精灵 to today's hardcoded id `e80ea225770f42f79d50aa98be3cedfc` so behavior does not change.
`fast` uses the table above.
`--voice fox-female` / `--voice 噜妹` / `--voice female` / `--voice <32-hex>` override one run.
Probed: 噜妹 on Fish live `s2.1-pro` returned pcm (TTFB ~0.78s).

### Persona / skills / combat numbers

Not rewritten here.
Personas: `contracts/personas.json`.
Skills: `contracts/skills.json`.
Feel numbers: `docs/params.md`.
`--persona fox|owl|weasel` still selects kit + prompt and sends `hello.persona`.

### Bus transport

`--bus stdio` or `--bus ws`.
Default play is windowed websocket `ws://127.0.0.1:9080`.
Actor id `c1` (player).
Opponent id `e1` (not driven by this controller).
Stack YAML records `bus.transport`, `bus.actor`, `bus.opponent`, `bus.url`.
`tools/run.py` flags still own the live choice.

### Image gen for art

Not in the play loop.
Gateway Gemini image ids in this catalog: `gemini/gemini-2.5-flash-image`, `gemini/gemini-3.1-flash-image-preview`, `gemini/gemini-3-pro-image-preview`.
Also `gpt-image-2`.
Stack field `image_gen.model` defaults to `gemini/gemini-2.5-flash-image`.
No generate call was made in this PR.

## Files

| Path | Job |
| --- | --- |
| `configs/stacks/current.yaml` | Today's ids. |
| `configs/stacks/fast.yaml` | Playtest ids through LiteLLM. |
| `configs/stacks/dashscope.yaml` | Direct Qwen ASR / LLM / TTS. |
| `runtime/auth.py` | Select credentials from the active stack. |
| `runtime/stack.py` | Load YAML, resolve 音色, apply a few CLI overrides. |
| `runtime/asr.py` `llm.py` `tts.py` | Read the loaded stack. |
| `tools/play.sh` | Thin wrapper: Godot if 9080 is free, then `tools/run.py --stack`. |
| `tools/probe_stack.py` | Live latency check. `--dry-run` prints ids only. |
| `tools/run.py --stack` | Controller. |

Add a new stack by copying a YAML file.
Do not add a registry.
