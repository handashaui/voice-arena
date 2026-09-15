# Block textures

One albedo PNG per 3D cell type. English filenames.
Nearest-neighbor in Godot. Cube shader `game/block.gdshader` lights faces (bright top, dark sides, corner AO). Soils are not one brightness.
Do not regenerate with `tools/gen_block_tex.py`.

Ten terrain regions on the valley:

`dirt` `cracked` `mud` `brick` `nest` `nest_rock` `rim` `clay` `gravel` `moss`

States, not biomes (in the catalog for melt / later skills):

`melted` `scorch` `rubble`

Cell ids: `docs/map.md`. Catalog: `game/blocks.gd`.
