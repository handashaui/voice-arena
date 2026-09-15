# Block textures

One albedo PNG per 3D cell type. English filenames.
Nearest-neighbor in Godot (`TEXTURE_FILTER_NEAREST`).
Do not regenerate with `tools/gen_block_tex.py`.

Ten terrain regions on the valley:

`dirt` `cracked` `mud` `brick` `nest` `nest_rock` `rim` `clay` `gravel` `moss`

States, not biomes (in the catalog for melt / later skills):

`melted` `scorch` `rubble`

Cell ids: `docs/map.md`. Catalog: `game/blocks.gd`.
