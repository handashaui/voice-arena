class_name BlockCatalog
extends RefCounted

## Named 3D cell types. One English id, one SNES albedo, one cube (melted is a slab).
## Ids: docs/map.md. Textures: res://assets/blocks/<id>.png, nearest-neighbor.
const AIR := "air"
const DIRT := "dirt"
const CRACKED := "cracked"
const MUD := "mud"
const BRICK := "brick"
const NEST := "nest"
const NEST_ROCK := "nest_rock"
const RIM := "rim"
const CLAY := "clay"
const GRAVEL := "gravel"
const MOSS := "moss"
const MELTED := "melted"
const SCORCH := "scorch"
const RUBBLE := "rubble"

const ALL: PackedStringArray = [
	AIR, DIRT, CRACKED, MUD, BRICK, NEST, NEST_ROCK, RIM, CLAY, GRAVEL, MOSS,
	MELTED, SCORCH, RUBBLE,
]

## Ten soils painted onto valley landforms. Captain walks these.
const TERRAINS: PackedStringArray = [
	DIRT, CRACKED, MUD, BRICK, NEST, NEST_ROCK, RIM, CLAY, GRAVEL, MOSS,
]

## Skill leftovers. In the library so melt (and later skills) can write them. Not biomes.
const STATES: PackedStringArray = [MELTED, SCORCH, RUBBLE]

const TEX_DIR := "res://assets/blocks"
const _SHADER := preload("res://block.gdshader")

# Soils are not one brightness. Hills/plains sit in the sun; basins and far rim sit in shade.
const _VALUE_GAIN := {
	DIRT: 0.86,
	CLAY: 0.90,
	MOSS: 0.76,
	NEST: 0.82,
	NEST_ROCK: 0.60,
	GRAVEL: 0.56,
	CRACKED: 0.34,
	MUD: 0.24,
	RIM: 0.26,
	BRICK: 0.78,
	MELTED: 0.70,
	SCORCH: 0.36,
	RUBBLE: 0.62,
}

const _PAIR_TINT := {
	DIRT: Color(0.82, 0.78, 0.80),
	CLAY: Color(0.86, 0.80, 0.76),
	MOSS: Color(0.68, 0.78, 0.66),
	NEST: Color(0.84, 0.76, 0.70),
	NEST_ROCK: Color(0.68, 0.68, 0.80),
	GRAVEL: Color(0.66, 0.66, 0.74),
	CRACKED: Color(0.46, 0.42, 0.56),
	MUD: Color(0.34, 0.38, 0.36),
	RIM: Color(0.40, 0.38, 0.54),
	BRICK: Color(0.88, 0.60, 0.56),
	MELTED: Color(1.0, 0.7, 0.5),
	SCORCH: Color(0.55, 0.48, 0.52),
	RUBBLE: Color(0.82, 0.68, 0.60),
}

const _FALLBACK := {
	DIRT: Color(0.66, 0.52, 0.35),
	CRACKED: Color(0.52, 0.38, 0.24),
	MUD: Color(0.28, 0.32, 0.16),
	BRICK: Color(0.74, 0.40, 0.26),
	NEST: Color(0.82, 0.64, 0.36),
	NEST_ROCK: Color(0.64, 0.58, 0.50),
	RIM: Color(0.28, 0.18, 0.12),
	CLAY: Color(0.78, 0.70, 0.58),
	GRAVEL: Color(0.48, 0.46, 0.42),
	MOSS: Color(0.46, 0.52, 0.28),
	MELTED: Color(0.18, 0.10, 0.08),
	SCORCH: Color(0.14, 0.12, 0.11),
	RUBBLE: Color(0.62, 0.38, 0.24),
}

var _item := {}
var _tex := {}


func item_id(cell_id: String) -> int:
	return int(_item.get(cell_id, -1))


func is_solid(cell_id: String) -> bool:
	match cell_id:
		AIR, MELTED, "":
			return false
		_:
			return ALL.has(cell_id)


func is_standable(cell_id: String) -> bool:
	# Stand on the top of a full cube. Melted is a puddle in the cell, not a platform.
	return is_solid(cell_id)


func build_library() -> MeshLibrary:
	var lib := MeshLibrary.new()
	var n := 0
	for id in ALL:
		if id == AIR:
			continue
		lib.create_item(n)
		lib.set_item_name(n, id)
		lib.set_item_mesh(n, _make_mesh(id))
		if id == MELTED:
			# 0.2-tall slab at the bottom of the 1m cell so a melted wall is a hole.
			lib.set_item_mesh_transform(n, Transform3D(Basis.IDENTITY, Vector3(0.0, -0.4, 0.0)))
		_item[id] = n
		n += 1
	return lib


func _make_mesh(id: String) -> Mesh:
	var box := BoxMesh.new()
	if id == MELTED:
		box.size = Vector3(1.0, 0.2, 1.0)
	else:
		box.size = Vector3(1.0, 1.0, 1.0)
	box.material = _make_mat(id)
	return box


func _make_mat(id: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _SHADER
	mat.set_shader_parameter("albedo_tex", _tex_for(id))
	mat.set_shader_parameter("value_gain", float(_VALUE_GAIN.get(id, 1.0)))
	mat.set_shader_parameter("pair_tint", _PAIR_TINT.get(id, Color.WHITE))
	if id == MELTED:
		mat.set_shader_parameter("emit_color", Color(0.85, 0.28, 0.05))
		mat.set_shader_parameter("emit_energy", 0.45)
	else:
		mat.set_shader_parameter("emit_color", Color.BLACK)
		mat.set_shader_parameter("emit_energy", 0.0)
	return mat


func _tex_for(id: String) -> Texture2D:
	if _tex.has(id):
		return _tex[id]
	var img := Image.new()
	var path := ProjectSettings.globalize_path("%s/%s.png" % [TEX_DIR, id])
	if img.load(path) != OK:
		img = Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(_FALLBACK.get(id, Color(0.7, 0.7, 0.7)))
	var tex := ImageTexture.create_from_image(img)
	_tex[id] = tex
	return tex
