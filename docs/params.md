# Arena feel parameters

This file is the only human-readable source of truth for combat and locomotion numbers.
Captain will fine-tune from play; these values kill the v1 nonsense (full-map blink, a fireball that cannot catch a runner, a hop that hits the 720 px ceiling).

Wire format stays in `contracts/protocol.md`.
Live catalog rows live in `contracts/skills.json`.
Creature constants live in `game/creature.gd`.
Arena / clamp / projectile omitted-field defaults live in `game/world.gd`.
If this file and the code disagree, this file is wrong or the code is wrong; fix them together.

`va-persona-lib-1` has **not** landed on this base.
Fox / owl / weasel rows and the extra skills are **placeholders** so the document already has the final structure.
Do not copy placeholder skill ids into `skills.json` until the game can execute melee and dash kinds; today every `cast` is a traveling projectile.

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
| spawn `c1` | (200, 360) | Left mid. Default fire-fox. |
| spawn `e1` | (980, 360) | Right mid. Gap between centers = 780 px. |

Creatures are clamped inside the walls with margin `body_radius + 16`.
Walk can use the full floor; a hop must not.

## Locomotion

Voice plus LLM is on the order of a second.
A 1280 px dash in that window is a teleport, so the default run is a four-second stage cross, not a blink.

| Band | `move_speed` | Who | Cross 1280 px | Why |
| --- | --- | --- | --- | --- |
| slow | 240 px/s | owl (placeholder) | 5.3 s | Distinctly slower than fox. Air mover, not a sprinter. |
| melee | 290 px/s | weasel (placeholder) | 4.4 s | Between owl and fox. Closes gaps without matching the kiter. |
| default / fast | 320 px/s | fox, and v1 `c1` with no persona file | 4.0 s | Fox is the fast band. Default creature is the fire-fox, so `DEFAULT_SPEED` is 320. |
| fly | = that persona's `move_speed` | owl | same as owl run | No separate air multiplier. Owl already moves freely in this floating arena. |
| wire min | 0 px/s | `move.speed` override | - | Stop without the `stop` verb. |
| wire max | 480 px/s | `move.speed` override | 2.7 s | 1.5× fox. "冲" can hurry. 800 px/s (old clamp) crossed in 1.6 s and felt like a blink. |

Fox / owl / weasel stay in the same order as the persona design (fox fastest, owl slowest, weasel in between).
The persona-lib draft of fox 480 / weasel 440 / owl 360 was scaled by 2/3 so fireball = 2× fox still takes about one second to cover half the arena.

### Jump / hop (not a verb yet)

`locomotion.jump` is coming with personas.
There is no `jump` verb on this base.
If a hop is added, it must use these caps so it cannot reach the north wall.

| Field | Value | Why |
| --- | --- | --- |
| `JUMP_HEIGHT_MAX` | 120 px | 17% of 720. From spawn y=360 the peak is y=240, still 200 px above the north walkable edge (~40 px). |
| `HOP_GRAVITY` | 1600 px/s² | Gives an ~0.77 s hop when paired with `JUMP_SPEED`. Not applied to ordinary walking (`MOTION_MODE_FLOATING`). |
| `JUMP_SPEED` | 620 px/s | `sqrt(2 * gravity * height)` ≈ 619.7. Peak 120 px, then fall back. |
| rule | hop is a timed -y impulse that returns | Persistent -y velocity with no gravity slams the ceiling. Do not do that. |

## Creature body

| Field | Default (fox / v1) | owl placeholder | weasel placeholder | Why |
| --- | --- | --- | --- | --- |
| hit radius | 24 px | 24 | 24 | Visual body is ~56 px. Hit circle is under half of that so fat sprites do not snag walls. Old 20 px was a bit stingy. |
| visual height | 56 px | 56 | 56 | `BODY_PX`. Art scale, not a combat number. |
| `hp` / `hp_max` | 100 | 70 | 120 | Fox medium. Owl is fragile flyer. Weasel has to stand in melee. |
| `mp` / `mp_max` | 50 | 60 | 40 | Owl casts more. Weasel is stamina/HP, not a battery. |
| arrive epsilon | 10 px | 10 | 10 | Point-move stop radius. About half a body. |

## Charge / rest

| Field | Value | Why |
| --- | --- | --- |
| charge rate | 1.0 / s | Full meter in one spoken "蓄力". Next `cast` does `damage *= (1 + charge)`, so full charge is 2×. |
| charge range | 0..1 | Protocol. |
| charge idle decay | 2.0 s after leaving `charging` | Dump unused charge so a leftover meter cannot surprise the next line. |
| charge lock | no move, no rest; `cast` allowed and consumes | Standing still is the cost. |
| rest HP | +15 / s | 100 HP in 6.7 s. You are locked, so this is a retreat, not a shrug. |
| rest MP | +20 / s | 50 MP in 2.5 s (five default fireballs). |
| rest lock | no move, no cast; cancels charge (meter dumped) | Protocol `busy` while `resting`. |
| stun | 0.30 s | One beat of hitstop. Voice cannot usefully act inside it. |
| knockback decay | 800 px/s | A 160 px/s fireball shove fades in 0.2 s (~20 px of slide, under one body). |

## Per-skill table

`range` for a projectile is `speed * lifetime` (travel cap), not a separate catalog field.
`range` for melee/dash is the hit reach past the caster.

### Live on this base

| Skill | kind | windup | range | speed | radius | damage | lifetime | cooldown | knockback | mp | Why |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `fireball` | projectile | 0.15 s | 1280 px | **640** px/s | 12 | 20 | 2.0 s | 0.6 s | 160 | 10 | **2× fox move (320)**. Half-arena (640 px) in **1.0 s**. From x=200 a ball reaches x=900 in 1.09 s, well inside the 2.0 s lifetime (max travel 1280 px, enough to hit the far wall). Old 400 px/s matched default move, so a runner could walk away from their own shot. Five shots to kill a 100 HP fox. 0.6 s cd plus 0.15 s windup is one cast per voice beat. |

Cast origin is `self` plus 32 px along facing (`ORIGIN_OFFSET`), just outside the 24 px body.
Omitted projectile fields (a skill that forgets `speed`) fall back to the fireball-ish defaults in `game/world.gd` so a forgotten row still arrives instead of crawling.

### PLACEHOLDER skills (not in `skills.json` on this base)

These rows are the numbers persona-lib should land on, already retuned for 1280×720.
They are **not** wired here, because the current game spawns every `cast` as a traveling `Projectile`.

| Skill | kind | windup | range | speed | radius | damage | lifetime / duration | cooldown | knockback | mp | Why |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `iron_claw` | melee | 0.00 s | 72 px | 0 | 28 | 16 | 0.10 s | 0.35 s | 50 | 6 | Fox off-ball poke. Zero windup. Reach is 3 body radii, not a screen swipe. |
| `eagle_strike` | dash | 0.12 s | dash | 320 px/s | 28 | 24 | **3.0 s** dash | 2.0 s | 40 | 16 | Design-locked 3 s dive. 320×3 = 960 px (three-quarters of the arena), not the 640×3 = 1920 px draft that wraps the map. |
| `eagle_strike` up-kick | dash end | - | - | 480 px/s (-y) | - | (same hit) | gravity hop | - | - | - | `v^2 / 2g` = 72 px with `HOP_GRAVITY` 1600. Old 720 px/s with no gravity was the ceiling bug. |
| `tornado` | projectile | 0.28 s | 770 px | 220 px/s | 56 | 36 | 3.5 s | 1.6 s | 120 | 18 | Slow hazard, fat radius, high damage. 220 < owl 240, so you can walk out of it. 220×3.5 = 770 px reaches x=900 from a x=200 spawn (needed 700). Draft 160×3.5 = 560 died short. |
| `flurry` | melee | 0.05 s | 52 px | 0 | 24 | 8 × 3 hits | 0.24 s | 0.35 s | 20 | 8 | Weasel fastest cadence. Short stick, three ticks, ~24 total if all connect. |
| `dash_cut` | dash | 0.08 s | 60 px (then melee) | 640 px/s | 26 | 20 | 0.22 s | 0.65 s | 60 | 10 | Gap closer, not a teleport. 640×0.22 = 141 px. Longer cd than 连斩. |

## Fox / owl / weasel overrides

`contracts/personas.json` is **absent** on this base.
When that catalog lands, use these stats (not the 480/440/360 draft):

| id | name | `move_speed` | hp | mp | fly | jump | skills |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `fox` | 火狐 | 320 (fast / default) | 100 | 50 | no | yes | `fireball`, `iron_claw` |
| `owl` | 猫头鹰 | 240 (slow); fly speed 240 | 70 | 60 | yes | no | `eagle_strike`, `tornado` |
| `weasel` | 迅貂 | 290 (melee) | 120 | 40 | no | yes | `flurry`, `dash_cut` |

v1 `c1` without a persona bind keeps fox numbers (`DEFAULT_SPEED` 320, hp 100, mp 50).

## Derived checks (acceptance)

These are the numbers `tools/tune_check.py` proves against a real headless Godot:

1. Default `move` (no `speed` override) reports ~320 px/s, not 400/800/1280.
   One second of run covers ~320 px, so 1280 px is about four seconds, not a blink.
2. A `fireball` spawned at x=200, aimed +x, reaches x≈900 with ttl left.
   700 px / 640 px/s = 1.09 s < 2.0 s lifetime.
3. Hop is not on the wire.
   Kinematic cap: 120 px peak, spawn y=360 → 240, far below 720 and below the north wall.

Measured (headless, this PR):

- default move `vel=320.0` px/s, ~373 px in 1.05 s, stage-cross 4.0 s
- fireball `speed=640.0`, reached x=904 with `ttl_left=0.90` s

## Code map

| Number family | Where it is applied |
| --- | --- |
| Arena w/h/origin | `game/world.gd` `ARENA_*`, `game/project.godot` viewport |
| Move bands, jump cap, body, charge/rest, stun | `game/creature.gd` constants |
| Move clamp | `game/world.gd` `_verb_move` using `Creature.MOVE_SPEED_*` |
| Fireball row | `contracts/skills.json` |
| Projectile omitted defaults / origin offset | `game/world.gd` `PROJ_DEFAULTS`, `ORIGIN_OFFSET` |
| Cast windup | `contracts/skills.json` `windup` → `Creature.begin_cast` |
| Wire examples | `contracts/protocol.md` (must match this file) |
