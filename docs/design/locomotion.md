# Creature locomotion (v1)

Symptom: a still concept-art portrait translates across a flat map, like a card sliding on a card.
Trigger: any nonzero velocity / `move` verb.
The presentation system lives in `game/locomotion.gd` and is shared by every spawned creature (v1: c1 fire-fox, e1 ice-wolf).

## What 2D pixel games do in the first 200ms of a walk

Dead Cells, Binding of Isaac, Vampire Survivors, Rivals of Aether, Hollow Knight, and SNES fighters all change the *pose* immediately: a walk/run cycle starts, a contact shadow is already on the floor, facing is committed, and the body squashes then stretches into the first stride.
Idle is never a frozen still (breath / bob).
Stops settle (a short squash) instead of teleporting back to the idle still.

## v1 choice (the smaller thing that kills the slide)

Vampire Survivors / Isaac presentation, not a fighter engine: one 3/4 (or side) cycle plus `flip_h`, not 8-direction sheets.
A floor contact shadow stays planted while the sprite bobs; shadow scale/alpha tracks gait so feet read as touching the arena.
Walk is a 4-8 frame cycle gait-synced to speed (procedural bob + squash still run if only one frame exists).
Idle is a 2-4 frame breath, or a procedural breath on the idle still.
Start: ~90ms anticipate squash. Stop: ~120ms settle.
Dust puffs on footfalls. Creatures y-sort by `position.y`.
Walk frames live at `docs/design/concept-art/keyed/pixel-{fox,wolf}-walk-00..03.png`.
Grab/bite is a two-frame one-shot at `pixel-fox-grab-00.png` / `pixel-fox-grab-01.png`, played while `play_grab()` is live. It is presentation-only; wire `state` stays `idle`/`moving` unless a combat verb is also in flight.
They are company-gateway restyles of pose edits from the keyed stills (video harvest was ZDR-blocked).
Headless proof: `tools/test_locomotion.sh`. Samples: `docs/design/locomotion/`.

## Deferred

8-way sheets, jump/airborne cycles, skeletal animation, a locked 48x48 production grid, magenta-fringe cleanup, arena height / 挡板, and per-persona fox/owl/weasel sheets (those personas are not in this tree).
