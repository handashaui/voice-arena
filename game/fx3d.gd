class_name SkillFx3D
extends RefCounted

## Occupied-cell kit VFX. Same cube language as the valley grid.
## One BoxMesh cube or slab per occupied cell. Nearest-neighbor block tex.
## No plates, no spark quads, no irregular lightning.

const TEX_DIR := "res://assets/blocks"

var _mats := {}


func origin(cell: Vector3i) -> Vector3:
	return Vector3(cell.x + 0.5, float(cell.y) + 0.5, cell.z + 0.5)


func show_cells(parent: Node, cells: Array, life: float, slab: bool = false) -> Node3D:
	var n := _root(parent, "SkillCells3D", Vector3.ZERO)
	for p in cells:
		var cell: Vector3i = p
		_cell_box(n, cell, slab)
	_fade(parent, n, life)
	return n


func fireball(parent: Node, cell: Vector3i, _facing: Vector2i) -> Node3D:
	var n := _root(parent, "Fireball3D", origin(cell))
	_local_box(n, Vector3.ZERO, false)
	return n


func burst(parent: Node, cell: Vector3i) -> Node3D:
	var n := _root(parent, "Burst3D", origin(cell))
	_local_box(n, Vector3.ZERO, false)
	_fade(parent, n, 0.28)
	return n


func _root(parent: Node, node_name: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	n.global_position = pos
	return n


func _cell_box(parent: Node3D, cell: Vector3i, slab: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Cell_%d_%d_%d" % [cell.x, cell.y, cell.z]
	var box := BoxMesh.new()
	if slab:
		box.size = Vector3(0.96, 0.2, 0.96)
		mi.position = Vector3(cell.x + 0.5, float(cell.y) + 0.1, cell.z + 0.5)
	else:
		box.size = Vector3(0.92, 0.92, 0.92)
		mi.position = Vector3(cell.x + 0.5, float(cell.y) + 0.5, cell.z + 0.5)
	box.material = _block_mat("melted")
	mi.mesh = box
	parent.add_child(mi)
	return mi


func _local_box(parent: Node3D, pos: Vector3, slab: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "FireCell"
	var box := BoxMesh.new()
	if slab:
		box.size = Vector3(0.96, 0.2, 0.96)
	else:
		box.size = Vector3(0.92, 0.92, 0.92)
	box.material = _block_mat("melted")
	mi.mesh = box
	mi.position = pos
	parent.add_child(mi)
	return mi


func _block_mat(id: String) -> StandardMaterial3D:
	if _mats.has(id):
		return _mats[id]
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.albedo_texture = _tex(id)
	mat.roughness = 0.18 if id == "melted" else 0.88
	mat.emission_enabled = true
	if id == "melted":
		mat.emission = Color(0.85, 0.28, 0.05)
		mat.emission_energy_multiplier = 0.55
	else:
		mat.emission = Color(0.55, 0.16, 0.04)
		mat.emission_energy_multiplier = 0.28
	_mats[id] = mat
	return mat


func _tex(id: String) -> Texture2D:
	var img := Image.new()
	var path := ProjectSettings.globalize_path("%s/%s.png" % [TEX_DIR, id])
	if img.load(path) != OK:
		img = Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.85, 0.28, 0.05, 1.0))
	return ImageTexture.create_from_image(img)


func _fade(parent: Node, n: Node, life: float) -> void:
	var tree := parent.get_tree()
	if tree == null:
		return
	var tw := tree.create_tween()
	tw.tween_interval(maxf(0.12, life - 0.22))
	tw.tween_property(n, "scale", Vector3(0.02, 0.02, 0.02), 0.22)
	tw.tween_callback(n.queue_free)
