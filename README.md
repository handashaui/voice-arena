# voice-arena

`contracts/` is the source of truth for va-bus v1 (this).
`runtime/` is the Python controller, ported from UserSimulator.
`game/` is the Godot 4 project.
`tools/` holds run/dev scripts.
`docs/` holds how-to-run notes.
Combat/feel numbers: `docs/params.md`.
The game layer and the Python control/voice layer implement against `contracts/` independently and in parallel.
Do not treat either side as the owner of the wire format.
