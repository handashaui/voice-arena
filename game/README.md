# game/

Godot 4.7.2-stable (standard GDScript build, not .NET) world for va-bus v1.

The game is the server side of `contracts/protocol.md`.
It loads `contracts/skills.json` and `contracts/personas.json` at runtime.
`hello.persona` binds a catalog row onto the actor (default `fox`).
It does not talk to `runtime/`.

## Run

Captain play command (window + voice): `tools/play.sh --stack current`.
This file documents the game process only.

Pin: Godot **4.7.2-stable**.
Set `GODOT` to the binary, or put it on `PATH`, or install at `~/.local/opt/godot-4.7.2/Godot.app`.

Windowed websocket (default, `ws://127.0.0.1:9080`):

```
tools/run_game.sh
```

In-engine combat lab (Godot window only, skip poster, no voice):

```
tools/run_tutorial.sh
```

Valley map watch (Godot window only, skip poster, idle, no tutorial):

```
tools/run_map.sh
```

3D named-block valley (Godot window only, skip poster, idle walk, WASD, Space melt):

```
tools/run_world.sh
```

3D fox-kit skill yard (Godot window only, skip poster, small dirt grid, WASD, keys 1-6):

```
tools/run_skills.sh
```

Headless stdio (NDJSON on stdout, logs on stderr):

```
tools/run_game.sh --headless --bus=stdio
```

Headless websocket:

```
tools/run_game.sh --headless --bus=ws --port=9080
```

## Drive the bus without the voice lane

```
python3 tools/bus_drive.py stdio
python3 tools/bus_drive.py ws --spawn
```

The driver completes hello, reads a 20 Hz `state`, sends `move` / `stop` / `charge` / `rest` / `cast`, fires a fireball, and sends a speech line.

## Scene

1280x720 arena, top-left origin, +y down, pixels. Floor is tiled dirt; props are stamped lookbook parts (`game/valley_map.gd`, `game/assets/map/`). Camera recipes in `game/camera_director.gd` (start `pocket_tight`; do not follow the fox). `tools/run_map.sh` opens the 2D stamped valley idle (reference). `tools/run_world.sh` opens the 3D named-block valley (`game/world3d.tscn`). Headless 3D proof: `tools/test_world.sh`.
`tools/run_skills.sh` opens a separate small dirt skill yard (`game/skills3d.tscn`) so the fox kit can be judged without the valley picker. Headless: `tools/test_skills.sh`.
`c1` Kitsu at pocket (220, 400). `e1` is 岩龟 Boulder at nest (980, 360).
Valley props in `state.payload.objects`: four `earth_wall` around the pocket (`pocket-wall-n/s/e/w`).
Those four segments fully enclose the pit (overlapping corners, collision on).
Each wall is a 3/4 box (brick cap + south face); magma is pixel blobs, not a ColorRect.
`--kit-clip` hides HP/MP bars and the name plaque.
`interact` is the only object verb. Boulder numbers: `docs/params.md`.
Headless map proof: `python3 tools/test_map.py`. Pocket closed + fireball-on-wall: `python3 tools/test_vfx.py`.
Headless camera proof: `python3 tools/test_cam.py`.
In-engine skill clip (Godot Movie Maker, writes `out/kit-<skill>.avi`, gitignored):

```
tools/record_skill.sh fireball
godot --path game --write-movie out/kit-fireball.avi --resolution 1280x720 --fixed-fps 30 -- --skip-boot --no-boss-ai --kit-clip=fireball
```
Headless without `--boss-ai` leaves Boulder idle so `tune_check.py` can still command `e1`.
Feel numbers (move 200 px/s, burst 140 px, fireball 400 px/s, hop cap 120 px): `docs/params.md`.
Windowed boot: poster `docs/design/boot/hey-kitsu.jpg` then C 环形 select; 出战 binds `hello.persona`. Headless skips boot.
Walk/idle/cast/grab cycles load as `pixel-fox-walk-00.png` / `pixel-fox-grab-00.png` and are trimmed to the opaque silhouette so the clip actually swaps (see `docs/design/locomotion.md`).
`verb: "scene"` swaps the valley for `docs/design/desktop/desk.jpg` (`home` beat only). Headless: `python3 tools/test_desktop.py`.
Engine completion gate (kit script, no mic): `python3 tools/test_engine.py`.
Locomotion presentation is `locomotion.gd` (shadow, gait bob, clip swap). Headless: `tools/test_locomotion.sh`.
`--loco-demo` walks both creatures for a few seconds then quits (captain-facing recording).
Creature placeholders come from the keyed dir (magenta fringe keyed in `chroma_key.gdshader`).
Production pixel textures are a later pass.
