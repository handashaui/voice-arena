class_name BlockCatalog
extends RefCounted

## Named 3D cell types. One English id, one texture, one cube (melted is a slab).
const AIR := "air"
const DIRT := "dirt"
const CRACKED := "cracked"
const MUD := "mud"
const BRICK := "brick"
const MELTED := "melted"
const SCORCH := "scorch"
const NEST := "nest"
const NEST_ROCK := "nest_rock"
const RIM := "rim"

const ALL: PackedStringArray = [
	AIR, DIRT, CRACKED, MUD, BRICK, MELTED, NEST, NEST_ROCK, RIM, SCORCH,
]

const TEX_DIR := "res://assets/blocks"

const _FALLBACK := {
	DIRT: Color(0.66, 0.52, 0.35),
	CRACKED: Color(0.52, 0.38, 0.24),
	MUD: Color(0.28, 0.22, 0.14),
	BRICK: Color(0.74, 0.40, 0.26),
	MELTED: Color(0.22, 0.10, 0.07),
	SCORCH: Color(0.16, 0.12, 0.10),
	NEST: Color(0.82, 0.64, 0.36),
	NEST_ROCK: Color(0.64, 0.58, 0.50),
	RIM: Color(0.36, 0.24, 0.16),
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


func _make_mat(id: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.albedo_texture = _tex_for(id)
	mat.roughness = 0.18 if id == MELTED else (0.42 if id == MUD else 0.88)
	if id == MELTED:
		mat.emission_enabled = true
		mat.emission = Color(0.85, 0.28, 0.05)
		mat.emission_energy_multiplier = 0.55
	elif id == SCORCH:
		mat.emission_enabled = true
		mat.emission = Color(0.55, 0.16, 0.04)
		mat.emission_energy_multiplier = 0.28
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
