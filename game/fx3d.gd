class_name SkillFx3D
extends RefCounted

## Landscape SNES fire events for the 3D skill yard.
## Thunderbolt scale: occupy many cells, fill the camera.
## Pixel plates and spark quads. No cube embers, no Sprite3D.

const PLATE_DIR := "res://assets/fx"
const _CHROMA := preload("res://chroma_key_3d.gdshader")
const CAM_TILT := Vector3(-18.0, 26.0, 0.0)

var _plates := {}


func origin(cell: Vector3i) -> Vector3:
	return Vector3(cell.x + 0.5, float(cell.y) + 0.42, cell.z + 0.5)


func fireball(parent: Node, cell: Vector3i, facing: Vector2i) -> Node3D:
	var n := _root(parent, "Fireball3D", origin(cell))
	var plate := _plate(n, "comet", Vector2(6.4, 4.2), Vector3(0.0, 1.15, 0.0))
	plate.rotation_degrees = Vector3(-22.0, _yaw_face(facing) + 26.0, 0.0)
	if facing.x < 0:
		plate.scale.x = -1.0
	var core := _plate(n, "fireball", Vector2(3.2, 2.4), Vector3(float(facing.x) * 0.8, 1.05, float(facing.y) * 0.8))
	core.rotation_degrees = Vector3(-18.0, _yaw_face(facing) + 26.0, 0.0)
	for i in 6:
		var back := Vector3(-float(facing.x), 0.35, -float(facing.y)) * (0.55 * float(i + 1))
		_spark_quad(n, back + Vector3(0.0, 0.7, 0.0), 0.38 + float(i % 3) * 0.08, i)
	return n


func dash_streak(parent: Node, cell: Vector3i, facing: Vector2i, life: float, cells: Array = []) -> Node3D:
	var n := _root(parent, "Dash3D", origin(cell))
	var spine: Array = cells
	if spine.is_empty():
		spine = _fake_spine(cell, facing, 10)
	var mid := _mid(spine)
	n.global_position = Vector3(mid.x, origin(cell).y, mid.z)
	var length := _line_len(spine)
	var wall := _plate(n, "trench", Vector2(length + 1.6, 3.8), Vector3.ZERO)
	wall.rotation_degrees = Vector3(-8.0, _yaw_along(facing), 0.0)
	var ground := _plate(n, "trench", Vector2(length + 1.8, 2.2), Vector3(0.0, -0.28, 0.0))
	ground.rotation_degrees = Vector3(90.0, _yaw_face(facing), 0.0)
	var count := mini(spine.size(), 8)
	for i in count:
		var c: Vector3i = spine[int(round(float(i) * float(spine.size() - 1) / float(maxi(1, count - 1))))]
		var at := origin(c) - n.global_position
		at.y = 1.6
		var fl := _plate(n, "geyser", Vector2(2.0, 4.6), at)
		fl.rotation_degrees = Vector3(-6.0, _yaw_face(facing) + float((i * 17) % 24), 0.0)
		_sparks_at(n, at + Vector3(0.0, 1.4, 0.0), 3, 0.35)
	_fade(parent, n, life)
	return n


func magma(parent: Node, cells: Array, life: float) -> Node3D:
	var n := _root(parent, "Magma3D", Vector3.ZERO)
	if cells.is_empty():
		_fade(parent, n, life)
		return n
	var mid := _mid(cells)
	var ab := _aabb(cells)
	var lava := _plate(n, "lava", Vector2(ab.x + 2.4, ab.z + 2.4), Vector3(mid.x, 0.22, mid.z))
	lava.rotation_degrees = Vector3(90.0, 18.0, 0.0)
	var bolt := _plate(n, "thunderbolt", Vector2(8.8, 7.2), Vector3(mid.x, 2.6, mid.z))
	bolt.rotation_degrees = Vector3(-12.0, 22.0, 0.0)
	var gcount := mini(cells.size(), 7)
	for i in gcount:
		var idx := int(round(float(i) * float(cells.size() - 1) / float(maxi(1, gcount - 1))))
		var c: Vector3i = cells[idx]
		var at := origin(c)
		at.y = 2.4
		var g := _plate(n, "geyser", Vector2(2.4, 6.4), at)
		g.rotation_degrees = Vector3(-8.0, 14.0 + float((i * 29) % 50), 0.0)
		_sparks_at(n, at + Vector3(0.0, 1.8, 0.0), 4, 0.42)
	_fade(parent, n, life)
	return n


func cell_flames(parent: Node, cells: Array, life: float, facing: Vector2i = Vector2i(1, 0)) -> Node3D:
	var n := _root(parent, "CellFlames3D", Vector3.ZERO)
	if cells.is_empty():
		_fade(parent, n, life)
		return n
	var mid := _mid(cells)
	n.global_position = Vector3(mid.x, 0.42, mid.z)
	var length := _line_len(cells)
	var wall := _plate(n, "trench", Vector2(length + 1.4, 4.2), Vector3(0.0, 1.4, 0.0))
	wall.rotation_degrees = Vector3(-8.0, _yaw_along(facing), 0.0)
	var ground := _plate(n, "trench", Vector2(length + 1.6, 1.8), Vector3(0.0, -0.18, 0.0))
	ground.rotation_degrees = Vector3(90.0, _yaw_face(facing), 0.0)
	var count := mini(cells.size(), 7)
	for i in count:
		var c: Vector3i = cells[int(round(float(i) * float(cells.size() - 1) / float(maxi(1, count - 1))))]
		var at := origin(c) - n.global_position
		at.y = 1.8
		var fl := _plate(n, "flame", Vector2(1.6, 3.4), at)
		fl.rotation_degrees = Vector3(-6.0, _yaw_face(facing) + float((i * 19) % 30), 0.0)
		_sparks_at(n, at, 2, 0.22)
	_fade(parent, n, life)
	return n


func bite(parent: Node, cell: Vector3i, facing: Vector2i, life: float) -> Node3D:
	var n := _root(parent, "Bite3D", origin(cell))
	var plate := _plate(n, "bite", Vector2(2.6, 2.4), Vector3(0.0, 0.7, 0.10))
	if facing.x < 0:
		plate.scale.x = -1.0
	_sparks(n, 6, 0.28)
	_fade(parent, n, life)
	return n


func ward(host: Node3D, life: float) -> Node3D:
	var old := host.get_node_or_null("HeatWard3D")
	if old:
		old.queue_free()
	var n := Node3D.new()
	n.name = "HeatWard3D"
	host.add_child(n)
	var ring := _plate(n, "ward", Vector2(3.2, 3.2), Vector3(0.0, 0.7, 0.0))
	ring.rotation_degrees = Vector3(-12.0, 0.0, 0.0)
	for i in 8:
		var ang := float(i) * TAU / 8.0
		var at := Vector3(cos(ang) * 0.85, 0.45 + float(i % 2) * 0.12, sin(ang) * 0.7)
		_spark_quad(n, at, 0.28, i)
	var tree := host.get_tree()
	if tree:
		var tw := tree.create_tween()
		tw.set_loops(maxi(2, int(round(life / 0.36))))
		tw.tween_property(n, "scale", Vector3(1.12, 1.12, 1.12), 0.18)
		tw.tween_property(n, "scale", Vector3.ONE, 0.18)
		var fade := tree.create_tween()
		fade.tween_interval(maxf(0.2, life - 0.28))
		fade.tween_property(n, "scale", Vector3(0.02, 0.02, 0.02), 0.26)
		fade.tween_callback(n.queue_free)
	return n


func burst(parent: Node, pos: Vector3) -> Node3D:
	var n := _root(parent, "Burst3D", pos)
	var bolt := _plate(n, "thunderbolt", Vector2(6.4, 5.4), Vector3(0.0, 1.8, 0.0))
	bolt.rotation_degrees = Vector3(-14.0, 24.0, 0.0)
	_plate(n, "flame", Vector2(2.4, 2.4), Vector3(0.0, 0.6, 0.0))
	_sparks(n, 10, 0.55)
	_fade(parent, n, 0.55)
	return n


func uses_cube_embers() -> bool:
	return false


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
	if tex == null:
		tex = _plate_tex("spark")
	if tex == null:
		tex = _make_spark_tex()
	mat.set_shader_parameter("albedo_tex", tex)
	q.material = mat
	mi.mesh = q
	mi.position = pos
	mi.rotation_degrees = CAM_TILT
	parent.add_child(mi)
	return mi


func _sparks(parent: Node3D, count: int, spread: float) -> void:
	_sparks_at(parent, Vector3.ZERO, count, spread)


func _sparks_at(parent: Node3D, at: Vector3, count: int, spread: float) -> void:
	for i in count:
		var ox := float((i % 3) - 1) * spread
		var oy := 0.08 + float(i % 4) * 0.11
		var oz := float((int(i / 3) % 3) - 1) * spread
		var s := 0.22 + float(i % 3) * 0.08
		_spark_quad(parent, at + Vector3(ox, oy, oz), s, i)


func _spark_quad(parent: Node3D, pos: Vector3, size: float, spark_id: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Spark%d" % spark_id
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var mat := ShaderMaterial.new()
	mat.shader = _CHROMA
	var tex := _plate_tex("spark")
	if tex == null:
		tex = _make_spark_tex()
	mat.set_shader_parameter("albedo_tex", tex)
	q.material = mat
	mi.mesh = q
	mi.position = pos
	mi.rotation_degrees = Vector3(-18.0, 26.0 + float((spark_id * 37) % 40) - 20.0, 0.0)
	parent.add_child(mi)
	return mi


func _fade(parent: Node, n: Node, life: float) -> void:
	var tree := parent.get_tree()
	if tree == null:
		return
	var tw := tree.create_tween()
	tw.tween_interval(maxf(0.12, life - 0.28))
	tw.tween_property(n, "scale", Vector3(0.02, 0.02, 0.02), 0.26)
	tw.tween_callback(n.queue_free)


func _yaw_face(facing: Vector2i) -> float:
	return rad_to_deg(atan2(float(facing.x), float(facing.y)))


func _yaw_along(facing: Vector2i) -> float:
	return _yaw_face(facing) + 90.0


func _mid(cells: Array) -> Vector3:
	var s := Vector3.ZERO
	for p in cells:
		var c: Vector3i = p
		s += origin(c)
	return s / float(maxi(1, cells.size()))


func _aabb(cells: Array) -> Vector3:
	var minx := 99
	var maxx := -99
	var minz := 99
	var maxz := -99
	for p in cells:
		var c: Vector3i = p
		minx = mini(minx, c.x)
		maxx = maxi(maxx, c.x)
		minz = mini(minz, c.z)
		maxz = maxi(maxz, c.z)
	return Vector3(float(maxx - minx + 1), 0.0, float(maxz - minz + 1))


func _line_len(cells: Array) -> float:
	if cells.size() < 2:
		return 4.0
	var a: Vector3i = cells[0]
	var b: Vector3i = cells[cells.size() - 1]
	var dx := float(b.x - a.x)
	var dz := float(b.z - a.z)
	return maxf(4.0, sqrt(dx * dx + dz * dz) + 1.4)


func _fake_spine(cell: Vector3i, facing: Vector2i, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(Vector3i(cell.x + facing.x * i, cell.y, cell.z + facing.y * i))
	return out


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


func _make_spark_tex() -> Texture2D:
	if _plates.has("_spark_fb"):
		return _plates["_spark_fb"]
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	var mag := Color(1.0, 0.0, 1.0, 1.0)
	img.fill(mag)
	var dark := Color(0.53, 0.16, 0.0, 1.0)
	var hot := Color(0.97, 0.56, 0.03, 1.0)
	var core := Color(0.97, 0.88, 0.25, 1.0)
	var white := Color(0.97, 0.97, 0.97, 1.0)
	for y in range(2, 6):
		for x in range(2, 6):
			img.set_pixel(x, y, dark)
	img.set_pixel(3, 3, hot)
	img.set_pixel(4, 3, core)
	img.set_pixel(3, 4, core)
	img.set_pixel(4, 4, white)
	var tex := ImageTexture.create_from_image(img)
	_plates["_spark_fb"] = tex
	return tex
