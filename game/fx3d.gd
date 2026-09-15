class_name SkillFx3D
extends RefCounted

## Pixel spell plates + chunky ember cubes for the 3D skill yard.
## Nearest-neighbor, no spheres, no Sprite3D billboard.

const PLATE_DIR := "res://assets/fx"
const _CHROMA := preload("res://chroma_key_3d.gdshader")

var _plates := {}
var _ember_tex: Texture2D


func _init() -> void:
	_ember_tex = _make_ember_tex(16, 4)


func origin(cell: Vector3i) -> Vector3:
	return Vector3(cell.x + 0.5, float(cell.y) + 0.42, cell.z + 0.5)


func fireball(parent: Node, cell: Vector3i, facing: Vector2i) -> Node3D:
	var n := _root(parent, "Fireball3D", origin(cell))
	var plate := _plate(n, "fireball", Vector2(1.35, 1.05), Vector3(0.0, 0.22, 0.0))
	if facing.x < 0:
		plate.scale.x = -1.0
	_embers(n, 6, 0.18)
	return n


func dash_streak(parent: Node, cell: Vector3i, facing: Vector2i, life: float) -> Node3D:
	var n := _root(parent, "Dash3D", origin(cell))
	_plate(n, "dash", Vector2(1.70, 0.55), Vector3(0.0, 0.22, 0.0))
	_embers(n, 4, 0.14)
	_fade(parent, n, life)
	return n


func magma(parent: Node, cells: Array, life: float) -> Node3D:
	var n := _root(parent, "Magma3D", Vector3.ZERO)
	for i in cells.size():
		var cell: Vector3i = cells[i]
		var at := origin(cell)
		at.y = float(cell.y) + 0.55
		var blob := _plate(n, "magma", Vector2(1.05, 0.95), at)
		blob.rotation_degrees = Vector3(-18.0, 22.0 + float(i * 17 % 40), 0.0)
		_embers_at(n, at + Vector3(0.0, 0.1, 0.0), 3, 0.18)
	_fade(parent, n, life)
	return n


func cell_flames(parent: Node, cells: Array, life: float) -> Node3D:
	var n := _root(parent, "CellFlames3D", Vector3.ZERO)
	for i in cells.size():
		var cell: Vector3i = cells[i]
		var at := origin(cell)
		at.y = float(cell.y) + 0.38
		var fl := _plate(n, "flame", Vector2(0.72, 0.98), at)
		fl.rotation_degrees = Vector3(0.0, 18.0 + float((i * 23) % 50), 0.0)
		_embers_at(n, at, 2, 0.12)
	_fade(parent, n, life)
	return n


func bite(parent: Node, cell: Vector3i, facing: Vector2i, life: float) -> Node3D:
	var n := _root(parent, "Bite3D", origin(cell))
	_plate(n, "bite", Vector2(1.10, 1.15), Vector3(0.0, 0.28, 0.10))
	_embers(n, 4, 0.16)
	_fade(parent, n, life)
	return n


func ward(host: Node3D, life: float) -> Node3D:
	var old := host.get_node_or_null("HeatWard3D")
	if old:
		old.queue_free()
	var n := Node3D.new()
	n.name = "HeatWard3D"
	host.add_child(n)
	var ring := _plate(n, "ward", Vector2(1.35, 1.35), Vector3(0.0, 0.38, 0.0))
	ring.rotation_degrees = Vector3(-8.0, 0.0, 0.0)
	_embers(n, 6, 0.28)
	var tree := host.get_tree()
	if tree:
		var tw := tree.create_tween()
		tw.set_loops(maxi(2, int(round(life / 0.36))))
		tw.tween_property(n, "scale", Vector3(1.08, 1.08, 1.08), 0.18)
		tw.tween_property(n, "scale", Vector3.ONE, 0.18)
		var fade := tree.create_tween()
		fade.tween_interval(maxf(0.2, life - 0.28))
		fade.tween_property(n, "scale", Vector3(0.02, 0.02, 0.02), 0.26)
		fade.tween_callback(n.queue_free)
	return n


func burst(parent: Node, pos: Vector3) -> Node3D:
	var n := _root(parent, "Burst3D", pos)
	_plate(n, "flame", Vector2(0.85, 0.85), Vector3.ZERO)
	_embers(n, 7, 0.22)
	_fade(parent, n, 0.28)
	return n


func _root(parent: Node, node_name: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	n.global_position = pos
	return n


func _plate(parent: Node3D, plate: String, size: Vector2, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Plate_%s" % plate
	var q := QuadMesh.new()
	q.size = size
	var mat := ShaderMaterial.new()
	mat.shader = _CHROMA
	var tex := _plate_tex(plate)
	if tex:
		mat.set_shader_parameter("albedo_tex", tex)
	else:
		var fb := StandardMaterial3D.new()
		fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		fb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb.cull_mode = BaseMaterial3D.CULL_DISABLED
		fb.albedo_texture = _ember_tex
		fb.emission_enabled = true
		fb.emission = Color(1.0, 0.42, 0.08)
		q.material = fb
		mi.mesh = q
		mi.position = pos
		mi.rotation_degrees = Vector3(-18.0, 26.0, 0.0)
		parent.add_child(mi)
		return mi
	q.material = mat
	mi.mesh = q
	mi.position = pos
	# Face the 3/4 yard camera (+Z, slightly from the east). Not a live billboard.
	mi.rotation_degrees = Vector3(-18.0, 26.0, 0.0)
	parent.add_child(mi)
	return mi


func _embers(parent: Node3D, count: int, spread: float) -> void:
	_embers_at(parent, Vector3.ZERO, count, spread)


func _embers_at(parent: Node3D, at: Vector3, count: int, spread: float) -> void:
	for i in count:
		var mi := MeshInstance3D.new()
		mi.name = "Ember%d" % i
		var box := BoxMesh.new()
		var s := 0.08 + float(i % 3) * 0.04
		box.size = Vector3(s, s + 0.04, s)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mat.albedo_texture = _ember_tex
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.38 + float(i % 3) * 0.12, 0.06)
		mat.emission_energy_multiplier = 0.85
		box.material = mat
		mi.mesh = box
		var ox := float((i % 3) - 1) * spread
		var oy := 0.06 + float(i % 4) * 0.07
		var oz := float(((i / 3) % 3) - 1) * spread
		mi.position = at + Vector3(ox, oy, oz)
		parent.add_child(mi)


func _fade(parent: Node, n: Node, life: float) -> void:
	var tree := parent.get_tree()
	if tree == null:
		return
	var tw := tree.create_tween()
	tw.tween_interval(maxf(0.12, life - 0.22))
	tw.tween_property(n, "scale", Vector3(0.02, 0.02, 0.02), 0.22)
	tw.tween_callback(n.queue_free)


func _plate_tex(plate: String) -> Texture2D:
	if _plates.has(plate):
		return _plates[plate]
	var img := Image.new()
	var path := ProjectSettings.globalize_path("%s/%s.png" % [PLATE_DIR, plate])
	if img.load(path) != OK:
		_plates[plate] = null
		return null
	var tex := ImageTexture.create_from_image(img)
	_plates[plate] = tex
	return tex


func _make_ember_tex(size: int, seed: int) -> Texture2D:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var mid := (size - 1) * 0.5
	for y in size:
		for x in size:
			var dx := (float(x) - mid) / mid
			var dy := (float(y) - mid) / mid
			var h := int(abs(x * 17 + y * 31 + seed * 13))
			var n := float(h % 100) / 100.0
			var d := dx * dx * 0.85 + dy * dy * 1.15 + (n - 0.5) * 0.35
			if d <= 1.0:
				var t := 1.0 - d
				var c := Color(1.0, 0.28 + t * 0.55, 0.05, 1.0)
				if n > 0.82:
					c = Color(1.0, 0.92, 0.55, 1.0)
				elif n < 0.16:
					c = Color(0.55, 0.12, 0.04, 1.0)
				c.a = clampf(0.55 + t * 0.45, 0.0, 1.0)
				img.set_pixel(x, y, c)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)
