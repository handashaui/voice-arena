# Project agent memory

This file is the project's committed home for project-intrinsic agent knowledge: build, test, release, architecture, and sharp-edge notes that should travel with the code.

- Add durable project-specific notes here as they are discovered through real work.

## va-bus

`contracts/` is the source of truth both lanes implement against, independently.
Read `contracts/protocol.md` for the wire spec.
The game loads `contracts/skills.json` and `contracts/personas.json`.
The Python controller loads `contracts/tools.json` and `contracts/personas.json`.
TTS voices: `contracts/voices.json`.
`--persona fox|owl|weasel` selects kit + prompt (default `fox`) and sends `hello.persona`.
TTS uses `persona_default` in `contracts/voices.json`; unknown persona falls back to fox.
v1 includes both transports: stdio (NDJSON, logs on stderr) and websocket (one JSON text frame per object).
Do not invent new message types for new skills; add a row to `skills.json` and keep using `verb: "cast"`.
Arena props ride `state.payload.objects[]` (`kind` in `water|trigger|hidden|earth_wall|swamp|nest|nest_rock|lowland|rim|boulder|file`), not `entities`.
The live room is a stamped dry-dirt valley (`game/valley_map.gd`): tiled floor plus lookbook parts in `game/assets/map/` (chroma-keyed PNG). Do not import `map/valley-rest.png` as the arena texture.
Named markers: `pocket` `yard` `nest` `nest_rock` `lowland` `boulder_zone` `rim` (pixels in `docs/params.md`); `state.payload.markers` reports them.
Pocket spawns four `kind=earth_wall` (`pocket-wall-n/s/e/w`, `intact`) that fully enclose the pit (N/S 176×18, W/E 18×166, corners overlap, collision on).
Visuals stamp the same `wall` part, rotated/placed. Rest map also stamps one nest hollow, a lying nest rock, many walkable `lowland-*` patches, one smash-mark `boulder_zone` near the nest, and `rim-*` along the edge. Floor dirt is not an object. The 2D stamped map stays as reference (`tools/run_map.sh`); do not delete it. Live 3D named-block valley: `tools/run_world.sh` (`game/world3d.tscn`). Cell ids in `docs/map.md`; one SNES albedo per id in `game/assets/blocks/` (nearest-neighbor, catalog `game/blocks.gd`). Terrain is landform (hills / walkable slopes / basins), not a painted y=0 floor. GridMap is vast (256 x 160) so thunderbolt-scale skills have travel room. Cubes use `game/block.gdshader` (bright top, dark sides, corner AO, no plastic specular). Mood is a dim underground 岩龟 nest, not desert: cooler weaker sun, duskier soils, dark basins. Landforms are irregular blobs, a hollow nest bowl with berm, wallows, fans, plus protruding nest_rock/rim fins with walk-through gaps. Do not stamp AABB pits or concentric pyramid hills. Soils are not one brightness: basins and far rim sit darker/cooler than sunlit plains. Lookbook: `docs/design/lookbook-3d/cube-shader-canyon.jpg`. Ten soils on those forms: `dirt` `cracked` `mud` `brick` `nest` `nest_rock` `rim` `clay` `gravel` `moss`. `melted` `scorch` `rubble` are skill leftovers, not biomes. Headless: `tools/test_world.sh` (hills y>=2, basins below the dirt plain, pocket still needs melt). Rise tween grows stamp height.
Kitsu visual `BODY_PX` 38 (hit radius 18) so she reads as a creature in the cell.
`magma_fall` wells pixel blobs/particles from the feet and melts the near wall as bricks; do not use a ColorRect slab.
`flame_dash` that touches a wall sets `gap`; a `fireball` dies on an intact wall (pixel spark burst) and does not pass through.
In-engine kit clips: `tools/record_skill.sh fireball` (Godot Movie Maker → `out/kit-fireball.avi`, gitignored). Turtle: `turtle_wall` / `turtle_charge`. Trainer enter: `trainer_enter`. `--kit-clip` hides HP/MP bars and the name plaque. Ordinary clips park the on-screen trainer so fireball shots stay clean. Do not drop image-model GIFs into `docs/design/tutorial/`.
Tutorial cameras live in `game/camera_director.gd` (`pocket_tight` / `pull_out` / `push_in` / `full_arena`). The camera does not follow the fox. `state.payload.cam` is the live recipe. Record: `tools/record_skill.sh pull_out` and `push_in`. Headless: `python3 tools/test_cam.py`.
On-screen tutorial trainer is `game/trainer.gd`, a pixel person at Kitsu's 38 px scale. It follows `state.payload.beat` (`meet` `try` `exit1` `fight1` `fail` `teach` `exit2` `fight2` `pact` `home`). Not a va-bus verb. Not `e1`. `--beat=meet` / `play_beat` / optional `hello.payload.beat` for tests. Headless: `python3 tools/test_trainer.py`. Do not drive this puppet with `runtime/trainer.py`.
Engine completion gate (no mic, no model): `python3 tools/test_engine.py` drives `tools/kit_script.json`. Checklist: `docs/engine-api.md` 测试（引擎完成门）. `try` forces min fireball/dash and rejects magma/line/full-power. `scene=desktop` only on `home`. Desktop files are `objects[]` `kind=file`. `fight2` downs the turtle. No new verb. No pause.
Headless VFX proof: `python3 tools/test_vfx.py`.
Magma-cave `water-1` / `stalactite-1` / `hidden-1` / old covers are gone.
`c1` spawns in `pocket` (220, 400); `e1` idles at `nest` (980, 360). Headless proof: `python3 tools/test_map.py`.
World cues the controller must not scrape from chat are `type: "world_event"` (`object_changed`, `creature_sense`, plus `event` tokens such as `boss_walled`, `boss_charges`, `boss_stunned`, `boss_peek`, `boss_boulder`, `match_over`).
The player loop matches `payload.event` against one `plan_when` slot (`runtime/plan.py`) and fires stored tools with no extra LLM turn. Not a wire verb; do not add wait/dodge.
Player-owned combos are one controller-only `combine` tool (`runtime/combo.py`). Persist `data/combos.json`. `cast` of the new kit id expands to the two source `cast`s. Not a wire verb; do not add fuse/learn/craft.
Companion memory is controller-only (`runtime/memory.py`). Persist `data/memory.json` (inspect-then-update, not an append log). After `match_over` (or a dropped `c1`/`e1`), inspect player orders + outcome, inject a short 羁绊 block into the persona prompt, and `speech` one recall line. Not a wire verb; do not add remember/recall/bond.
Desktop file grab is one controller-only `files` tool (`runtime/files.py`). Default sandbox `data/desktop` (override `VA_DESKTOP_SANDBOX`). Relative names cannot leave it; an absolute/`~/` path is allowed only when the player names it. Not a wire verb; do not add grab/mv/file_move.
Cave <-> desktop is one wire verb `scene` (`cave`|`desktop`) in `game/world.gd`. `state.payload.scene` reports the live room. `scene=desktop` is only accepted on beat `home`. A successful `files` call is followed by `scene=desktop` (move also sets `pose=grab`). Headless: `python3 tools/test_desktop.py` (`--beat=home`). Do not rebuild Boulder.
A new player order or a new `plan_when` replaces the slot; there is no timeout.
A later `speech_start` epoch bump does not drop a waiting slot.
Object use is one `interact` tool/verb (`target` is an `objects[]` id, optional `intent` string) in `game/world.gd`.
Do not add drink/smash/look/comfort as verbs.
岩龟 Boulder is `e1`, rule-driven in `game/world.gd` `_tick_boss` (idle / windup / charge / shell / peek / stunned). Do not drive it with `runtime/trainer.py`. Agent cannot command `e1`.
Headless / `--no-boss-ai` stay `idle` and do not enclose. `--boss-ai` or `VA_BOSS_AI=1` runs enclose, swamp, earth charge, falling stone, shell/peek. A controller `action` with `actor: e1` holds AI 60 s so tune tools work.
`state.payload.e1.phase` is the live phase. Headless proof: `python3 tools/test_turtle.py`. Map proof: `python3 tools/test_map.py`.
Kitsu fire-fear is one flag on the fox persona (`runtime/fear.py`). `creature_sense` `fear` sets it; player speech 别怕/没事/绕到水边 clears it. Not a comfort verb. The live turtle has no fire shield.
Kitsu charge-scared is extra speech on a dodge (`runtime/scared.py`), not fire-fear and not a dodge verb. `boss_charges` / e1 charge phase + off-lane `move` (or a `plan_when` dodge that fires) still dodges and TTS 「好怕……」.
Fireball willing range is 640 px (`runtime/reach.py`, `docs/params.md`). Opening 火球术 from spawn is too far (TTS 「太远了，打不了」, no `cast`); after one `MOVE_BURST_PX` close-in it fires. Not a range verb.
Additive wire is documented as **v1.1**; envelope `v` stays integer `1`.
Playable characters are rows in `personas.json`.
Windowed play boots poster (`docs/design/boot/hey-kitsu.jpg`) then C 环形 select (`game/boot_flow.gd`); 出战 binds that id as `hello.persona` onto `c1`. Fox display name is **Kitsu**. Headless / `--skip-boot` skips the overlay.
v1 default is wait-for-orders: idle until the player commands; no autonomous move/cast or rambling self-talk.
Voice `move` `dx,dy` is a short burst (`MOVE_BURST_PX` 140); mostly `-y` on a jumper is a hop (`JUMP_HEIGHT_MAX` 120), not a run to the north wall.
Closing the Godot window must stop `tools/run.py` (`--watch-pid`) and release the mic.
TTS plays on the same duplex stream as capture: mute/ignore mic frames while playing; VAD end-silence is 480 ms (comma-safe, not the old 300 ms cut-off).

## How to run

Captain play command is `tools/play.sh` (Godot window + voice controller).
The Godot window has no mic; speech lives in the Python controller (`tools/run.py --bus ws`).
Engine combat lab (no mic, no agent): `tools/run_tutorial.sh` skips boot, opens the whole valley, and runs `game/tutorial_main.gd`. `plan_when` feeds `tools/if_charge_dodge.py`. No `turtle.enclose()`, no desktop files. Feel proof: `python3 tools/test_tutorial.py`.
Map watch (Godot only, idle 2D stamps, reference): `tools/run_map.sh` skips boot, no tutorial autoplay, camera on the whole valley.
3D valley watch (Godot only, idle walk): `tools/run_world.sh` skips boot, opens `game/world3d.tscn`. WASD/arrows step, Space/E melts the brick in front. No mic, no `play.sh`. No new combat skills on this path.
Details: `docs/how-to-run.md`.
`tools/run_game.sh` / `tools/run.py` are internals.
`environment.yml` creates the Python 3.12 `voice-arena` conda env; launchers prefer an activated non-base conda env. `tools/setup.sh` remains the `.venv` fallback (system `/usr/bin/python3` is 3.9).
Do not default `HTTP_PROXY` to `proxy.telos-agent.com` for PyPI: squid 403s `pypi.org` CONNECT. Direct PyPI works with `UV_HTTP_TIMEOUT=180`.

## runtime (Python controller)

Launch: `.venv/bin/python tools/run.py --bus ws` or `--bus stdio`.
`--stack current|fast|dashscope` loads `configs/stacks/` (default `current`).
Captain play: `tools/play.sh --stack current`, `--stack fast`, or `DASHSCOPE_API_KEY=... tools/play.sh --stack dashscope`.
`tools/play.sh --check` dry-checks the two-process contract and arena map load.
Arena floor is tiled dirt; props are stamped lookbook parts in `game/valley_map.gd` (1280x720). Camera recipes: `game/camera_director.gd`. Headless: `python3 tools/test_cam.py`. 2D stamp watch (reference): `tools/run_map.sh`. 3D grid valley: `tools/run_world.sh`.
Swap stack: `docs/techstack.md`. Live probe: `.venv/bin/python tools/probe_stack.py --stack fast`.
Each persona has one female and one male voice under `persona_voices` (声优 character-acting, not photoreal).
Stdio spawn uses `tools/run_game.sh`, so Godot 4.7.2 need not be on `PATH`.
`--stub` talks to `tools/stub_bus.py` instead of Godot.
Gateway key is `ANTHROPIC_AUTH_TOKEN` from `~/.claude/settings.json` (LiteLLM); do not read other projects' `.env`.
Direct `dashscope` uses `DASHSCOPE_API_KEY` for Qwen realtime ASR, OpenAI-compatible chat, and Qwen realtime TTS; its shipped endpoints are China (Beijing), and optional workspace header comes from `DASHSCOPE_WORKSPACE_ID`.
A leftover `HTTP_PROXY` makes LiteLLM/ASR/TTS `ConnectTimeout`; `loop.py` adds `*.telos-agent.com` to `NO_PROXY`.
VAD/ASR/LLM/TTS are ported from UserSimulator. LLM must parse `delta.tool_calls[].function.name` / `.arguments`.
Contract tests: `.venv/bin/python tools/test_controller.py`.

LLM opponent trainer: `runtime/trainer.py` commands `e1` (no mic). This is not the on-screen tutorial puppet in `game/trainer.gd`.
Launch: `tools/run_opponent.sh` attaches to `ws://127.0.0.1:9080` and does not spawn Godot.
Do not hello as `c1` from the trainer.
Default model is stack `trainer_llm.model` (`dashscope/qwen3.7-flash`, thinking off); override `VA_OPPONENT_MODEL` or `--model`.
Prompt: `runtime/trainer_prompt.md`. Battle JSONL: `data/battles/*.jsonl`, schema `docs/battles.md`.

## Game (Godot)

Pin **Godot 4.7.2-stable** (standard GDScript build, not .NET).
Project lives in `game/`. Launch (internal) with `tools/run_game.sh` (`--bus=stdio` or `--bus=ws`).
Engine combat lab (no mic, no agent): `tools/run_tutorial.sh` skips boot, opens the whole valley, and runs `game/tutorial_main.gd`. Skills/motion are the existing tools via `game/tutorial_api.gd`. Aim combat casts at `e1` (sleeping turtle still takes hits). `stop` zeros vel/dash. Magma/dash/fire_line/swamp/boulder must change existing map stamps. Nest/rock/lowland/boulder pad/rim are lookbook parts in `game/valley_map.gd`, not Line2D/ellipses or a full-map PNG. `plan_when` runs `tools/if_charge_dodge.py` then `cast flame_dash`. `combine` is a tool queue, not skill fusion. Do not wrap that script in beat-named functions. Do not `turtle.enclose()` or demo desktop files. Headless: `python3 tools/test_tutorial.py`.
Hand-drive the bus without the voice lane: `python3 tools/bus_drive.py stdio` or `python3 tools/bus_drive.py ws --spawn`.
The game reads `contracts/skills.json` from the repo root at runtime.
Creature presentation (walk cycle, idle breath, contact shadow) is `game/locomotion.gd`; it does not change va-bus. Headless clip test: `tools/test_locomotion.sh`.

## Feel / tuning

Human-readable numbers: `docs/params.md`.
Apply in `contracts/skills.json`, `contracts/personas.json`, plus constants in `game/creature.gd` and `game/world.gd`.
Headless check: `python3 tools/tune_check.py`.
Do not retune by editing protocol examples first.
Voice latency is ~1 s, so default fox stage-cross is 6.4 s (200 px/s), not the old 4.0 s / 320 px/s.
Tornado still uses catalog `min_charge` 0.5. Fireball `min_charge` is 0 so a spoken 火球术 always produces a projectile; leftover charge is a damage bonus only.
Similar-power traveling shots cancel (`power = damage * radius`, ratio `<= 1.5` in `game/world.gd` `CLASH_RATIO`).
`_merge_proj` must copy catalog `kind` and `windup` or melee/dash/windup silently become instant traveling shots.
Do not script combos in persona prompts; only list the kit.

## Maintaining this file

Keep this file for knowledge useful to almost every future agent session in this project.
Do not repeat what the codebase already shows; point to the authoritative file or command instead.
Prefer rewriting or pruning existing entries over appending new ones.
When updating this file, preserve this bar for all agents and keep entries concise.
