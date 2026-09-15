class_name Fox3D
extends Node3D

## Boxy 3D Kitsu in the pixel-cast fox palette. Local +Z is the face.
## Not a camera-facing billboard.
signal step_finished

const STEP_SEC := 0.16
const BODY := Color(0.878, 0.345, 0.094)
const CREAM := Color(0.941, 0.878, 0.722)
const DARK := Color(0.627, 0.157, 0.063)
const LEG := Color(0.22, 0.078, 0.047)
const FLAME := Color(0.973, 0.565, 0.031)
const FLAME_CORE := Color(0.973, 0.878, 0.251)
const NOSE := Color(0.12, 0.05, 0.04)

var cell := Vector3i.ZERO
var facing := Vector2i(0, 1)
var moving := false
var hp := 100.0
var hp_max := 100.0

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _hop := false


func build() -> void:
	name = "Kitsu"
	_box("Body", Vector3(0.52, 0.28, 0.38), Vector3(0.0, 0.28, 0.04), BODY)
	_box("Chest", Vector3(0.32, 0.20, 0.10), Vector3(0.0, 0.24, 0.20), CREAM)
	_box("Belly", Vector3(0.24, 0.10, 0.22), Vector3(0.0, 0.18, 0.04), CREAM)
	var head := _box("Head", Vector3(0.32, 0.28, 0.28), Vector3(0.0, 0.50, 0.26), BODY)
	_box("CheekL", Vector3(0.08, 0.10, 0.08), Vector3(-0.16, 0.46, 0.34), CREAM)
	_box("CheekR", Vector3(0.08, 0.10, 0.08), Vector3(0.16, 0.46, 0.34), CREAM)
	_box("Muzzle", Vector3(0.18, 0.12, 0.12), Vector3(0.0, 0.44, 0.42), CREAM)
	_box("Nose", Vector3(0.06, 0.05, 0.04), Vector3(0.0, 0.46, 0.48), NOSE)
	_box("EarL", Vector3(0.08, 0.18, 0.06), Vector3(-0.12, 0.70, 0.22), DARK)
	_box("EarR", Vector3(0.08, 0.18, 0.06), Vector3(0.12, 0.70, 0.22), DARK)
	_box("EarInL", Vector3(0.05, 0.10, 0.03), Vector3(-0.12, 0.66, 0.26), CREAM)
	_box("EarInR", Vector3(0.05, 0.10, 0.03), Vector3(0.12, 0.66, 0.26), CREAM)
	_box("Tail", Vector3(0.16, 0.16, 0.40), Vector3(0.0, 0.36, -0.34), BODY)
	var flame := _box("TailFlame", Vector3(0.14, 0.18, 0.28), Vector3(0.0, 0.50, -0.56), FLAME)
	_emit(flame, FLAME, 0.55)
	var core := _box("TailCore", Vector3(0.08, 0.10, 0.16), Vector3(0.0, 0.52, -0.62), FLAME_CORE)
	_emit(core, FLAME_CORE, 0.70)
	_box("TailTip", Vector3(0.10, 0.12, 0.10), Vector3(0.0, 0.58, -0.72), CREAM)
	_box("LegFL", Vector3(0.09, 0.14, 0.09), Vector3(-0.15, 0.07, 0.12), LEG)
	_box("LegFR", Vector3(0.09, 0.14, 0.09), Vector3(0.15, 0.07, 0.12), LEG)
	_box("LegBL", Vector3(0.09, 0.14, 0.09), Vector3(-0.15, 0.07, -0.12), LEG)
	_box("LegBR", Vector3(0.09, 0.14, 0.09), Vector3(0.15, 0.07, -0.12), LEG)
	_add_face(head)
	_add_shadow()


func place(at: Vector3i) -> void:
	cell = at
	global_position = origin(at)


func hurt(amt: float) -> void:
	hp = maxf(0.0, hp - amt)


func origin(at: Vector3i) -> Vector3:
	return Vector3(at.x + 0.5, float(at.y), at.z + 0.5)


func face(dx: int, dz: int) -> void:
	if dx == 0 and dz == 0:
		return
	facing = Vector2i(dx, dz)
	# Local +Z is the face. atan2(x, z): +Z=0 (front / out of screen), -Z=PI (back).
	rotation.y = atan2(float(dx), float(dz))


func slide_to(next: Vector3i) -> void:
	if moving:
		return
	moving = true
	_from = global_position
	_to = origin(next)
	_hop = _to.y > _from.y + 0.02
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_method(_slide_step, 0.0, 1.0, STEP_SEC)
	tw.finished.connect(_slide_done.bind(next))


func _slide_step(t: float) -> void:
	var p := _from.lerp(_to, t)
	var hop := 4.0 * 0.32 * t * (1.0 - t) if _hop else 0.03 * sin(t * PI)
	global_position = Vector3(p.x, p.y + hop, p.z)


func _slide_done(next: Vector3i) -> void:
	cell = next
	global_position = _to
	moving = false
	step_finished.emit()


func _box(node_name: String, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.72
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)
	return mi


func _add_face(head: MeshInstance3D) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Face"
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.20)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.albedo_texture = _face_tex()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = mat
	mi.mesh = q
	mi.position = Vector3(0.0, 0.02, 0.132)
	head.add_child(mi)


func _emit(mi: MeshInstance3D, color: Color, energy: float) -> void:
	var mesh := mi.mesh as PrimitiveMesh
	if mesh == null:
		return
	var mat := mesh.material
	if mat is StandardMaterial3D:
		var sm := mat as StandardMaterial3D
		sm.emission_enabled = true
		sm.emission = color
		sm.emission_energy_multiplier = energy


func _face_tex() -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var orange := BODY
	var cream := CREAM
	var eye := Color(0.10, 0.05, 0.03)
	var iris := Color(0.92, 0.62, 0.14)
	var shine := Color(0.98, 0.90, 0.55)
	for y in 16:
		for x in 16:
			if y >= 7:
				img.set_pixel(x, y, cream)
			else:
				img.set_pixel(x, y, orange)
	for y in range(6, 10):
		for x in 16:
			img.set_pixel(x, y, cream)
	_px(img, 3, 3, eye)
	_px(img, 4, 3, iris)
	_px(img, 5, 3, eye)
	_px(img, 3, 4, eye)
	_px(img, 4, 4, iris)
	_px(img, 5, 4, shine)
	_px(img, 3, 5, eye)
	_px(img, 4, 5, eye)
	_px(img, 5, 5, eye)
	_px(img, 10, 3, eye)
	_px(img, 11, 3, iris)
	_px(img, 12, 3, eye)
	_px(img, 10, 4, shine)
	_px(img, 11, 4, iris)
	_px(img, 12, 4, eye)
	_px(img, 10, 5, eye)
	_px(img, 11, 5, eye)
	_px(img, 12, 5, eye)
	_px(img, 7, 9, NOSE)
	_px(img, 8, 9, NOSE)
	_px(img, 7, 10, NOSE)
	_px(img, 8, 10, NOSE)
	return ImageTexture.create_from_image(img)


func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < 16 and y < 16:
		img.set_pixel(x, y, c)


func _add_shadow() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Shadow"
	var q := QuadMesh.new()
	q.size = Vector2(0.55, 0.40)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.05, 0.03, 0.02, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = mat
	mi.mesh = q
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = Vector3(0.0, 0.02, 0.0)
	add_child(mi)


func has_billboard() -> bool:
	return _scan_billboard(self)


func _scan_billboard(n: Node) -> bool:
	if n is Sprite3D or n is AnimatedSprite3D:
		return true
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var mesh := mi.mesh
		if mesh:
			var mat := mesh.surface_get_material(0) if mesh.get_surface_count() > 0 else null
			if mat is BaseMaterial3D:
				if (mat as BaseMaterial3D).billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
					return true
	for c in n.get_children():
		if _scan_billboard(c):
			return true
	return false
