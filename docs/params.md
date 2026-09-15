# Arena feel parameters

This file is the only human-readable source of truth for combat and locomotion numbers.
Captain will fine-tune from play; these values kill the v1 nonsense (full-map blink, a fireball that cannot catch a runner, a hop that hits the 720 px ceiling).

Voice plus LLM is on the order of a second.
The arena rhythm must stay slow enough that a spoken line can still catch a runner.
Spacing, charge, and windup matter.
Do not fill the field with instant KO.

Wire format stays in `contracts/protocol.md`.
Live catalog rows live in `contracts/skills.json`.
Creature constants live in `game/creature.gd`.
Arena / clamp / projectile omitted-field defaults live in `game/world.gd`.
If this file and the code disagree, this file is wrong or the code is wrong; fix them together.

Fox / owl / weasel live in `contracts/personas.json`.
Melee and dash kinds live in `contracts/skills.json` and execute in `game/world.gd`.

Headless evidence: `python3 tools/tune_check.py`.

## Arena

| Field | Value | Why |
| --- | --- | --- |
| width | 1280 px | Viewport and protocol `arena.w`. |
| height | 720 px | Viewport and protocol `arena.h`. |
| origin | top-left | Matches Godot 2D `Node2D.position`. |
| +x | right | Protocol. |
| +y | down | Protocol. Upward hop is **negative** y. |
| unit | pixel | 1 world unit = 1 px at camera zoom 1. |
| wall thickness | 16 px | North/south/east/west `StaticBody2D` boxes. |
| spawn `c1` | (220, 400) | Pocket. Default fire-fox / Kitsu. |
| spawn `e1` | (980, 360) | Nest. Gap between centers ≈ 760 px. |

Creatures are clamped inside the walls with margin `body_radius + 16`.
Walk can use the full floor; a hop must not.

## Locomotion

Voice plus LLM is on the order of a second.
A 1280 px dash in that window is a teleport, so the default run is a **6.4 s** stage cross, not a blink and not the old 4.0 s fox.

| Band | `move_speed` | Who | Cross 1280 px | Why |
| --- | --- | --- | --- | --- |
| slow | 150 px/s | owl | 8.5 s | Distinctly slower than fox. Air mover, not a sprinter. |
| melee | 180 px/s | weasel | 7.1 s | Between owl and fox. Closes gaps without matching the kiter. |
| default / fast | 200 px/s | fox, and v1 `c1` with no persona file | **6.4 s** | Fox is the fast band. Default creature is the fire-fox, so `DEFAULT_SPEED` is 200. Old 320 px/s (4.0 s) outran a spoken line. |
| fly | = that persona's `move_speed` | owl | same as owl run | No separate air multiplier. Owl already moves freely in this floating arena. |
| wire min | 0 px/s | `move.speed` override | - | Stop without the `stop` verb. |
| wire max | 300 px/s | `move.speed` override | 4.3 s | 1.5× fox. "冲" can hurry. Still slower than the old 4.0 s default fox, and nowhere near the old 800 px/s blink. |

Fox / owl / weasel stay in the same order as the persona design (fox fastest, owl slowest, weasel in between).
Fireball stays **2×** fox (400 px/s) so a charged ball can still catch a runner after ~1 s of voice delay.

### Jump / hop and short burst

There is no `jump` verb. Voice "跳 / 往上" is `move` with mostly `-y`.
`dx,dy` is a **short burst**, not a run to the clamp.
A point on the wall (`x=0` / `y=0` / far edge) is also a burst, not a teleport to that edge.

| Field | Value | Why |
| --- | --- | --- |
| `MOVE_BURST_PX` | 140 px | One spoken "left/right/up". 0.70 s at fox 200. Does not hit x=0 from spawn x=200. |
| `JUMP_HEIGHT_MAX` | 120 px | 17% of 720. From spawn y=360 the peak is y=240, still 200 px above the north walkable edge (~40 px). |
| `HOP_GRAVITY` | 1600 px/s² | Gives an ~0.77 s hop when paired with `JUMP_SPEED`. Not applied to ordinary walking (`MOTION_MODE_FLOATING`). |
| `JUMP_SPEED` | 620 px/s | `sqrt(2 * gravity * height)` ≈ 619.7. Peak 120 px, then fall back. |
| rule | hop is a timed -y impulse that returns | Persistent -y velocity with no gravity slams the ceiling. Do not do that. |
| who hops | persona `jump: true` (fox, weasel) | Owl `fly: true` gets the 140 px burst, including vertical, still not a wall run. |

## Creature body

| Field | Default (fox / v1) | owl placeholder | weasel placeholder | Why |
| --- | --- | --- | --- | --- |
| hit radius | 18 px | 18 | 18 | Visual body is ~38 px. Hit circle stays under half so she does not snag the pocket walls. |
| visual height | 38 px | 38 | 38 | `BODY_PX`. Creature in a cell, not a portrait in a frame. |
| `hp` / `hp_max` | 100 | 70 | 120 | Fox medium. Owl is fragile flyer. Weasel has to stand in melee. |
| `mp` / `mp_max` | 50 | 60 | 40 | Owl casts more. Weasel is stamina/HP, not a battery. |
| arrive epsilon | 10 px | 10 | 10 | Point-move stop radius. About half a body. |

## Charge / rest

| Field | Value | Why |
| --- | --- | --- |
| charge rate | 1.0 / s | Full meter in one spoken "蓄力". |
| charge range | 0..1 | Protocol. |
| charge idle decay | 2.0 s after leaving `charging` | Dump unused charge so a leftover meter cannot surprise the next line. |
| charge lock | no move, no rest; `cast` allowed if the gate passes, then consumes | Standing still is the cost. |
| heavy `min_charge` | tornado **0.5**; fireball **0** | Tornado refuses `cast` below 0.5 (`insufficient_charge`). Spoken 火球术 always fires; charge is a damage bonus only. Spark / gust / dart / melee / dash stay at 0. |
| charge bonus | `damage *= (1 + charge)` | After the gate. Full charge is 2×. Half charge on a 16 dmg fireball is 24, so a 100 HP fox takes several hits, not an instant KO. |
| rest HP | +15 / s | 100 HP in 6.7 s. You are locked, so this is a retreat, not a shrug. |
| rest MP | +20 / s | 50 MP in 2.5 s (~four default fireballs at 12 mp). |
| rest lock | no move, no cast; cancels charge (meter dumped) | Protocol `busy` while `resting`. |
| stun | 0.30 s | One beat of hitstop. Voice cannot usefully act inside it. |
| knockback decay | 800 px/s | A 120 px/s fireball shove fades in 0.15 s (~12 px of slide, under one body). |

## Projectile clash

Opposite-team **traveling** projectiles whose hit circles overlap.
Melee hitboxes and dashes do not use this rule.

| Field | Value | Why |
| --- | --- | --- |
| `power` | `damage * radius` | One number for the damage/radius band. A fat high-dmg tornado outranks a spark. |
| similar band | `max(power) / min(power) <= 1.5` (`CLASH_RATIO`) | Fireball (16×14=224) vs gust (12×20=240) is 1.07, so they **both fizzle**. Spark (8×8=64) vs dart (10×8=80) is 1.25, same. |
| unequal | weaker fizzles, stronger continues | Tornado (28×56=1568) eats a fireball. Not first-hit-wins. |
| same team | no clash | Two fox sparks can coexist. |

Applied in `game/world.gd` `_tick_clashes` / `resolve_projectile_clash` and `game/projectile.gd` `area_entered`.

## Per-skill table

`range` for a projectile is `speed * lifetime` (travel cap), not a separate catalog field.
`range` for melee/dash is the hit reach past the caster.

### Live on this base

| Skill | kind | windup | min_charge | speed | radius | damage | lifetime | cooldown | knockback | mp | Why |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `fireball` | projectile | **0.45 s** | **0** | **400** px/s | 14 | 16 | 2.8 s | 0.8 s | 120 | 12 | **2× fox move (200)**. Half-arena (640 px) in **1.6 s**. From x=200 a ball reaches x=900 in 1.75 s, inside the 2.8 s lifetime (max travel 1120 px). Spoken 火球术 at charge=0 still fires. Charge is a damage bonus: half → 24 dmg; full → 32 dmg. Several hits to KO a 100 HP fox. Windup is a readable telegraph after the 1 s voice beat. |
| `spark` | projectile | 0.22 s | 0 | 360 px/s | 8 | 8 | 2.0 s | 0.45 s | 40 | 4 | Fox no-charge poke. Clashes with dart (similar band). Does not clash with fireball (ratio 3.5); the fireball eats it. |

Cast origin is `self` plus 32 px along facing (`ORIGIN_OFFSET`), just outside the 18 px body.
Omitted projectile fields (a skill that forgets `speed`) fall back to the fireball-ish defaults in `game/world.gd` so a forgotten row still arrives instead of crawling.

### Other v1 skills

These rows are in `contracts/skills.json` and execute as `melee` / `dash` / `projectile`.

| Skill | kind | windup | min_charge | speed | radius | damage | lifetime / duration | cooldown | knockback | mp | Why |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `iron_claw` | melee | 0.12 s | 0 | 0 | 28 | 16 | 0.12 s | 0.40 s | 50 | 6 | Fox off-ball poke. Short windup. Reach 72 px is 3 body radii, not a screen swipe. |
| `eagle_strike` | dash | 0.30 s | 0 | 200 px/s | 28 | 22 | **3.0 s** dash | 2.0 s | 40 | 16 | Design-locked 3 s dive. 200×3 = 600 px, under half the old 960 px wrap. Telegraph 0.30 s so a spoken sidestep can still matter. |
| `eagle_strike` up-kick | dash end | - | - | 480 px/s (-y) | - | (same hit) | gravity hop | - | - | - | `v^2 / 2g` = 72 px with `HOP_GRAVITY` 1600. Old 720 px/s with no gravity was the ceiling bug. |
| `tornado` | projectile | 0.55 s | **0.5** | 140 px/s | 56 | 28 | 5.0 s | 1.8 s | 100 | 18 | Slow hazard, fat radius, needs charge. 140 < owl 150, so you can walk out of it. 140×5.0 = 700 px reaches past x=900 from a x=232 origin. Power 1568 eats fireballs. |
| `gust` | projectile | 0.32 s | 0 | 280 px/s | 20 | 12 | 2.4 s | 0.70 s | 200 | 8 | Owl no-charge mid shot. Power 240 vs fireball 224 → both fizzle. High knockback, low damage. |
| `flurry` | melee | 0.12 s | 0 | 0 | 24 | 8 × 3 hits | 0.28 s | 0.40 s | 20 | 8 | Weasel fastest cadence. Short stick, three ticks, ~24 total if all connect. |
| `dash_cut` | dash | 0.20 s | 0 | 400 px/s | 26 | 18 | 0.28 s | 0.75 s | 60 | 10 | Gap closer, not a teleport. 400×0.28 = 112 px. Longer cd than 连斩. |
| `dart` | projectile | 0.20 s | 0 | 380 px/s | 8 | 10 | 1.8 s | 0.40 s | 30 | 5 | Weasel no-charge throw. Power 80 clashes with spark (64). Fireball eats it. |

## Fox / owl / weasel overrides

`contracts/personas.json` uses these stats:

| id | name | `move_speed` | hp | mp | fly | jump | skills |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `fox` | 火狐 | 200 (fast / default) | 100 | 50 | no | yes | `fireball`, `iron_claw`, `spark` |
| `owl` | 猫头鹰 | 150 (slow); fly speed 150 | 70 | 60 | yes | no | `eagle_strike`, `tornado`, `gust` |
| `weasel` | 迅貂 | 180 (melee) | 120 | 40 | no | yes | `flurry`, `dash_cut`, `dart` |

v1 `c1` without a persona bind keeps fox numbers (`DEFAULT_SPEED` 200, hp 100, mp 50).
How to use a kit is the player's voice idea.
Do not script combos in the persona prompt.

## Derived checks (acceptance)

These are the numbers `tools/tune_check.py` proves against a real headless Godot:

1. Default `move` (no `speed` override) reports ~200 px/s, not 320/400/800/1280.
   A point-move at that speed crosses 1280 px in about **6.4 s**, slower than the old 4.0 s fox.
2. A `fireball` `cast` with `charge=0` is accepted and spawns a live projectile.
3. After charge >= 0.5, a `fireball` spawned at x=200, aimed +x, reaches x≈900 with ttl left.
   700 px / 400 px/s = 1.75 s < 2.8 s lifetime.
4. Two opposite-team fireballs that overlap both despawn (similar-power clash).
5. `spark` is in `skills.json` and fox can `cast` it with charge=0.
6. Hop is `move` with mostly `-y` (no `jump` verb).
   Kinematic cap: 120 px peak, spawn y=360 → 240, far below 720 and below the north wall.
7. A single directional `move` (`dx=-1`) from spawn x=200 does not clamp to x=0.

Measured (headless, this PR):

- default move `vel=200.0` px/s, stage-cross **6.4 s** (was 4.0 s)
- left burst from x=200 ends at x=77 (not clamped to 0)
- hop peak y-delta=120.0 from spawn y=360 (min_y=240)
- fireball `speed=400.0`, `min_charge=0.0`, reached x=909 with `ttl_left=1.08` s
- similar-power clash: both fireballs fizzled on overlap

## Valley map / 岩龟 Boulder

The live 1280x720 room is a **stamped** dry-dirt valley (`game/valley_map.gd`).
Floor dirt is tiled in code.
Props are lookbook parts under `game/assets/map/` (chroma-keyed PNG), not one generated illustration.
Do not import `docs/design/arena/map/valley-rest.png` as the arena texture.
Named markers are Node2D children; `state.payload.markers` reports `[x,y]`.
Props ride `state.payload.objects[]`, not `entities`.
Boulder is `e1`, a rule-driven rock turtle in `game/world.gd` `_tick_boss`. Do not drive it with `runtime/trainer.py`.
Agent cannot command `e1`. A controller `action` that names `actor: e1` only holds the AI for 60 s so tune tools still work.
Headless / pocket try / `--no-boss-ai` stay `e1.phase=idle` and do not enclose.
`--boss-ai` or `VA_BOSS_AI=1` runs the earth loop.
Headless proof: `python3 tools/test_turtle.py`.

| Marker | pos | Role |
| --- | --- | --- |
| `pocket` | (220, 400) | Dead-end. `c1` spawn. Four `earth_wall`. |
| `yard` | (520, 400) | Yard, center-left of the valley. |
| `nest` | (980, 360) | Nest heart. `e1` spawn. |
| `nest_rock` | (1060, 430) | Nest rock. Marker plus `objects[]` row. A charge that hits it stuns. |
| `lowland` | (480, 600) | Low ground, further down than pocket, no overlap. |
| `boulder_zone` | (1120, 500) | Flat smash-mark beside the nest. |
| `rim` | (640, 48) | Valley rim. |

| Id | kind | Live pos | size (collision) | Role |
| --- | --- | --- | --- | --- |
| `pocket-wall-n` | `earth_wall` | (220, 326) | 176×18 | North pocket wall, `intact`. Spans full outer width. Far cap, thin face. |
| `pocket-wall-s` | `earth_wall` | (220, 474) | 176×18 | South pocket wall, `intact`. Spans full outer width. 48 px south facade. |
| `pocket-wall-w` | `earth_wall` | (141, 400) | 18×166 | West pocket wall, `intact`. Spans full outer height. Cap + side face. |
| `pocket-wall-e` | `earth_wall` | (299, 400) | 18×166 | East pocket wall, `intact`. Spans full outer height. Cap + side face. |

Collision thickness is 18 px.
Visuals stamp the lookbook `wall` part (same sprite, rotated/placed) around that cap.
`WALL_FACE_S` 48 px is the south visual height band (40-56).
North face stays thinner.
East/west rotate the same wall part.
N/S span the outer box and W/E span the outer box, so every corner is an 18×18 overlap.
No walk-out gap. Collision is on from t=0; the rise tween grows **face height**, not a squashed flat stamp.
States: `intact` / `gap` / `melted` / `smashed`.
`flame_dash` that touches a wall sets `gap`.
`magma_fall` wells pixel blobs from the feet and melts the near wall as bricks (no ColorRect slab).
A `fireball` dies on an intact wall (spark burst) and does not pass through.
Same object class as combat enclose walls (`combat-wall-n/s/e/w`).
Magma-cave `water-1` / `stalactite-1` / `hidden-1` / old covers are gone.
Headless proof: `python3 tools/test_map.py` and `python3 tools/test_vfx.py`.
In-engine skill clips (Godot Movie Maker, gitignored): `tools/record_skill.sh fireball`.
`--kit-clip` hides HP/MP bars and the name plaque.
Turtle clips: `tools/record_skill.sh turtle_wall` and `turtle_charge`.
Tutorial cameras (`game/camera_director.gd`) do not follow the fox.

| Recipe | Zoom | Position (FIXED_TOP_LEFT) | Duration | When |
| --- | --- | --- | --- | --- |
| `pocket_tight` | **2.1** (band 2.0-2.2) | frames the pit | snap | Start / after `push_in`. Kit clips that need the cell. |
| `pull_out` | 2.1 → 1 | pit frame → `(0,0)` | **1.4 s** (band 1.2-1.6) | East wall `melted` / `gap`. Settles to `full_arena`. |
| `push_in` | 1 → 2.1 | `(0,0)` → pit frame | **1.4 s** | Walls rise. Settles to `pocket_tight`. |
| `full_arena` | 1 | `(0,0)` | snap | Combat lock after `pull_out`. |

`state.payload.cam` is the live recipe name. Record: `tools/record_skill.sh pull_out` / `push_in`. Headless: `python3 tools/test_cam.py`.
The `desk` recipe is skipped in this slice (desktop snaps to `full_arena` so the overlay is not cropped).

On-screen trainer puppet (`game/trainer.gd`) follows `state.payload.beat`.
Not a verb. Not `e1`. Not `runtime/trainer.py`.
Same scale family as Kitsu (`BODY_PX` 38). Pixel, nearest-neighbor.
`--beat=meet|try|exit1|...` and `play_beat` are scene service, like cameras.
Ordinary `--kit-clip` parks the puppet; `trainer_enter` walks in after the east wall melts.
Headless: `python3 tools/test_trainer.py`. Record: `tools/record_skill.sh trainer_enter`.

| Beat | Trainer |
| --- | --- |
| `meet` / `try` | East of the east wall, outside the pocket cell. |
| `exit1` / `exit2` | East wall `melted`/`gap`, walk into `yard`. |
| `fight1` | Stay in the yard. Do not command the turtle. |
| `fail` | Walk back toward the pocket as walls rise / `push_in`. `scene` stays cave. |
| `teach` | Inside the pocket with Kitsu. |
| `fight2` / `pact` | Valley yard / nest approach. Turtle-down is later. |
| `home` | Idle in the valley. Do not teleport onto the desktop. `scene=desktop` is allowed only here; `interact` a `kind=file` object to bite. |
| `fight2` | Turtle down (`e1` dead / `match_over`). |

| Field | Value | Why |
| --- | --- | --- |
| Boulder hp | 400 | Tank. Not a 1v1 fox. |
| body radius | 36 px | Bigger than fox 18 hit / 38 visual. |
| charge speed | 260 px/s | Faster than fox 200, still voice-readable. |
| charge length | 3.2 s | Straight earth dash at the pose captured at start. Dust via locomotion puff. |
| charge damage | 18 | One bite if the dash reaches Kitsu instead of a wall. |
| windup | 0.45 s | Telegraph (`e1.phase=windup`) before a move. |
| combat enclose | 220×200 yard, 18 px cap | Four `earth_wall` around the prey. Same 3/4 faces as the pocket. Corners closed. |
| swamp radius | 56 px | Ground object. Slows Kitsu to 0.45×. Shortens `flame_dash` to 0.4×. Turtle is already slow. Magma dries it. |
| nest_rock radius | 48 px | Charge overlap stuns. |
| falling stone | 72 px, 22 dmg | Smash at `boulder_zone` (or under the prey). Not a stalactite. |
| shell | 2.4 s | Head in. Fireball scale 0.05. Magma ticks 8 hp/s. |
| peek | 2.0 s | Head out. Punish window. Emits `boss_peek`. |
| charge stun | 2.2 s | Hit an `earth_wall` or `nest_rock` while charging. |

`e1.phase` stays one of `idle` `windup` `charge` `shell` `peek` `stunned`.
Cycle when AI is on: windup → enclose (`boss_walled`) → swamp → charge (`boss_charges`) → wall/rock stun (`boss_stunned`) or shell → peek (`boss_peek`) → falling stone (`boss_boulder`) → charge …
`try` beat clamps `fireball` / `flame_dash` to catalog (or smaller) and rejects `magma_fall`, `fire_line`, and oversized proj overrides (`busy` / `bad_args`).
`fight2` drops `e1`. `home` is the only beat that accepts `scene=desktop`; files are `objects[]` `kind=file`.
World keeps ticking. No pause. No new va-bus verb.
`world_event` tokens: `growl`, `boss_walled`, `boss_charges`, `boss_stunned`, `boss_peek`, `boss_boulder`, plus `object_changed`.
`interact` is the only object verb.
Headless turtle proof: `python3 tools/test_turtle.py`. Headless map proof: `python3 tools/test_map.py`.

## Kitsu talkback (controller)

Two spoken reactions on top of existing `move` / `cast`.
No new wire verbs.
Envelope `v` stays integer `1`.

### Charge-scared

When 岩龟 Boulder is charging (`world_event` `boss_charges`, or `e1` in its charge phase) and Kitsu dodges (spoken 躲开 / 闪开, a `plan_when` dodge that now fires, or a `move` off the charge line): still send that `move`, and `speech` 「好怕……」.
This is not fire-fear.
Fire-fear is a fox flag in `runtime/fear.py`, not a turtle phase.
Charge-scared is a line while sidestepping the dash.
Applied in `runtime/scared.py`.
Fox / Kitsu only.

### Fireball willing range

Fireball physics travel is `speed * lifetime` = 400 × 2.8 = **1120 px**.
Valley spawn gap is ~**760 px** (`c1` pocket 220, `e1` nest 980), so a raw max-travel check never triggers at spawn.
The demo uses a shorter willing range so opening 火球术 is too far, and after one or two close-in bursts it fires.

| Field | Value | Why |
| --- | --- | --- |
| `FIREBALL_WILLING_RANGE_PX` | **640 px** | Spawn gap ~760 is too far. One `MOVE_BURST_PX` 140 leaves ~620, which is in range. Two bursts leave ~480, still in range. Standing next to Boulder (~60 px) never refuses. |
| spawn gap | ~760 px | `e1` nest (980, 360) vs `c1` pocket (220, 400). |
| fireball physics travel | 1120 px | Catalog `speed * lifetime`. Longer than the spawn gap; do not use this for the demo beat. |
| other skills | physics | Spark 720, tornado 700, melee `range` (iron_claw 72). Refuse only when that number cannot reach. |

On refuse: `speech` 「太远了，打不了」 and do **not** send that `cast`.
After Kitsu closes in, the same 火球术 sends `cast` as usual.
Applied in `runtime/reach.py`.
Do not add a `range` verb.

## Code map

| Number family | Where it is applied |
| --- | --- |
| Arena w/h/origin | `game/world.gd` `ARENA_*`, `game/project.godot` viewport |
| Move bands, jump cap, burst, body, charge/rest, stun | `game/creature.gd` constants |
| Move clamp / short burst / hop | `game/creature.gd` `apply_move_dir` / `apply_hop`; `game/world.gd` `_verb_move` |
| Fireball and persona skill rows | `contracts/skills.json` |
| Persona stats / kit | `contracts/personas.json` |
| Projectile omitted defaults / origin offset | `game/world.gd` `PROJ_DEFAULTS`, `ORIGIN_OFFSET` |
| Cast windup | `contracts/skills.json` `windup` → `_merge_proj` copies it → `Creature.begin_cast` |
| Charge gate | `contracts/skills.json` `min_charge` → `game/world.gd` `_verb_cast` |
| Projectile clash | `game/world.gd` `CLASH_RATIO` / `_tick_clashes`, `game/projectile.gd` |
| Wire examples | `contracts/protocol.md` (must match this file) |
| Valley map / pocket walls / Boulder | `game/valley_map.gd`, `game/world.gd` (`_spawn_valley_objects`, `_tick_boss`). Headless: `python3 tools/test_map.py`, `python3 tools/test_turtle.py`. |
| Pixel VFX / kit clips | `game/vfx.gd`. Burst / dash trail / magma / line / ward. Record: `tools/record_skill.sh fireball`. Headless: `python3 tools/test_vfx.py`. |
| Tutorial cameras | `game/camera_director.gd`. Recipes `pocket_tight` / `pull_out` / `push_in` / `full_arena`. Record: `tools/record_skill.sh pull_out`. Headless: `python3 tools/test_cam.py`. |
| On-screen trainer | `game/trainer.gd`. Follows `state.payload.beat`. `--beat=` / `play_beat`. Headless: `python3 tools/test_trainer.py`. Clip: `tools/record_skill.sh trainer_enter`. |
| Kitsu charge-scared | `runtime/scared.py`. Extra `speech` on dodge `move` while `boss_charges`. |
| Fireball willing range | `runtime/reach.py` `FIREBALL_WILLING_RANGE_PX` 640. Spawn 火球术 is too far; after one 140 px burst it fires. |
| Desktop companion / file grab | `runtime/files.py` (sandbox `data/desktop`); `game/world.gd` `_verb_scene`. Headless: `python3 tools/test_desktop.py`. |
