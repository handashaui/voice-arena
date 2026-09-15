# Skill occupancy (3D yard)

Occupied cells ARE the skill. Hitbox = those cells.
Visuals are extra cubes or slabs on the occupied cells, using the same
nearest-neighbor block textures as `game/assets/blocks/` (`melted`).

`game/fx3d.gd` paints one BoxMesh per `Vector3i`.
No painted lightning, no spark quads, no irregular plates.
