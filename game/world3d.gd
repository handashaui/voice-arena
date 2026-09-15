extends Node3D

## Small 3D named-block valley. WASD/arrows walk, Space/E melts the brick in front.
## Watch: tools/run_world.sh (Godot only, --skip-boot). Not the 2D stamped map.
const _BlockCatalog := preload("res://blocks.gd")
const _Fox3D := preload("res://fox3d.gd")
const _Turtle3D := preload("res://turtle3d.gd")

const SX := 18
const SZ := 16
const FOX_SPAWN := Vector3i(4, 1, 12)
const POCKET_X0 := 2
const POCKET_X1 := 7
const POCKET_Z0 := 10
const POCKET_Z1 := 14
const WALL_H := 3

var _catalog: BlockCatalog = _BlockCatalog.new()
var _grid: GridMap
var _fox: Fox3D
var _cam: Camera3D
var _hud: Label
var _status: Label
var _testing := false
var _shot := false
var _test_frames := 0
var _logic_err := ""


func _ready() -> void:
	_testing = _want_test()
	_shot = _want_shot()
	_build_world()
	if _testing:
		_logic_err = _logic_test()
		if _logic_err != "":
			printerr("WORLD3D_FAIL %s" % _logic_err)
			get_tree().quit(1)
			return
		print("WORLD3D_OK")
		get_tree().quit(0)


func _process(_dt: float) -> void:
	if _testing:
		return
	if _shot:
		_test_frames += 1
		if _test_frames == 16:
			_save_proof("world3d-spawn.png")
			print("WORLD3D_SHOT")
			get_tree().quit(0)
		return
	if _fox == null or _fox.moving:
		return
	var d := _read_dir()
	if d != Vector2i.ZERO:
		_try_walk(d.x, d.y)


func _unhandled_input(event: InputEvent) -> void:
	if _testing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_SPACE or k == KEY_E or k == KEY_J or k == KEY_F:
			_melt_front()
			get_viewport().set_input_as_handled()


func cell_type(p: Vector3i) -> String:
	if _grid == null:
		return BlockCatalog.AIR
	var item := _grid.get_cell_item(p)
	if item < 0:
		return BlockCatalog.AIR
	var n := _grid.mesh_library.get_item_name(item)
	return n if n != "" else BlockCatalog.AIR


func is_solid(p: Vector3i) -> bool:
	return _catalog.is_solid(cell_type(p))


func is_standable(p: Vector3i) -> bool:
	return _catalog.is_standable(cell_type(p))


func set_cell(p: Vector3i, id: String) -> void:
	if id == BlockCatalog.AIR:
		_grid.set_cell_item(p, -1)
	else:
		_grid.set_cell_item(p, _catalog.item_id(id))


func resolve_step(from: Vector3i, dx: int, dz: int) -> Vector3i:
	var nx := from.x + dx
	var nz := from.z + dz
	if nx < 0 or nz < 0 or nx >= SX or nz >= SZ:
		return from
	var y := from.y
	# Jump / step up one full cell onto a standable top.
	if is_standable(Vector3i(nx, y, nz)) and not is_solid(Vector3i(nx, y + 1, nz)):
		return Vector3i(nx, y + 1, nz)
	if is_solid(Vector3i(nx, y, nz)):
		return from
	if is_standable(Vector3i(nx, y - 1, nz)):
		return Vector3i(nx, y, nz)
	var drop := y - 1
	while drop >= 0:
		if not is_solid(Vector3i(nx, drop, nz)) and is_standable(Vector3i(nx, drop - 1, nz)):
			return Vector3i(nx, drop, nz)
		if is_solid(Vector3i(nx, drop, nz)):
			break
		drop -= 1
	return from


func _build_world() -> void:
	_setup_env()
	_grid = GridMap.new()
	_grid.name = "Cells"
	_grid.mesh_library = _catalog.build_library()
	_grid.cell_size = Vector3(1, 1, 1)
	_grid.cell_center_x = true
	_grid.cell_center_y = true
	_grid.cell_center_z = true
	add_child(_grid)
	_stamp_valley()
	_fox = _Fox3D.new()
	_fox.build()
	add_child(_fox)
	_fox.place(FOX_SPAWN)
	_fox.scale = Vector3(1.4, 1.4, 1.4)
	_fox.face(0, 1)
	var turtle = _Turtle3D.new()
	turtle.build()
	add_child(turtle)
	# Asleep on the nest top.
	turtle.global_position = Vector3(15.5, 3.0, 3.5)
	_setup_camera()
	_setup_hud()


func _setup_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.78, 0.90)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.90, 0.80, 0.64)
	env.ambient_light_energy = 0.48
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = DisplayServer.get_name() != "headless"
	sun.directional_shadow_max_distance = 48.0
	add_child(sun)


func _setup_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "ValleyCam"
	_cam.fov = 42.0
	_cam.near = 0.05
	_cam.far = 80.0
	add_child(_cam)
	# 3/4 looking into the valley from the south-east. Not first-person. Does not follow the fox.
	_cam.global_position = Vector3(11.2, 12.6, 23.2)
	_cam.look_at(Vector3(8.4, 1.3, 8.0))
	_cam.current = true


func _setup_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.size = Vector2(1240, 40)
	_hud.text = "3D valley   WASD/arrows walk   Space/E melt brick in front   climb the nest"
	layer.add_child(_hud)
	_status = Label.new()
	_status.position = Vector2(16, 680)
	_status.size = Vector2(900, 28)
	_status.text = "Kitsu is in the brick pocket. Melt the east wall to walk out."
	layer.add_child(_status)
	var btn := Button.new()
	btn.text = "Melt"
	btn.position = Vector2(1120, 640)
	btn.size = Vector2(132, 52)
	btn.pressed.connect(_melt_front)
	layer.add_child(btn)


func _stamp_valley() -> void:
	for x in SX:
		for z in SZ:
			set_cell(Vector3i(x, -1, z), BlockCatalog.DIRT)
	for x in range(1, SX - 1):
		for z in range(1, SZ - 1):
			set_cell(Vector3i(x, 0, z), BlockCatalog.DIRT)
	for x in SX:
		set_cell(Vector3i(x, 0, 0), BlockCatalog.RIM)
		set_cell(Vector3i(x, 0, SZ - 1), BlockCatalog.RIM)
		set_cell(Vector3i(x, 1, 0), BlockCatalog.RIM)
	for z in SZ:
		set_cell(Vector3i(0, 0, z), BlockCatalog.RIM)
		set_cell(Vector3i(SX - 1, 0, z), BlockCatalog.RIM)
		set_cell(Vector3i(0, 1, z), BlockCatalog.RIM)
		set_cell(Vector3i(SX - 1, 1, z), BlockCatalog.RIM)
	for p in [
		Vector3i(8, 0, 8), Vector3i(9, 0, 8), Vector3i(10, 0, 7),
		Vector3i(9, 0, 6), Vector3i(11, 0, 9), Vector3i(8, 0, 5),
		Vector3i(12, 0, 8), Vector3i(10, 0, 5),
	]:
		set_cell(p, BlockCatalog.CRACKED)
	for p in [Vector3i(10, 0, 3), Vector3i(11, 0, 3), Vector3i(10, 0, 4)]:
		set_cell(p, BlockCatalog.MUD)
	for y in range(1, WALL_H + 1):
		for x in range(POCKET_X0, POCKET_X1 + 1):
			set_cell(Vector3i(x, y, POCKET_Z0), BlockCatalog.BRICK)
			# South wall is 2 cells: high enough that a one-cell climb cannot leave,
			# low enough that the 3/4 camera still sees Kitsu inside.
			if y <= 2:
				set_cell(Vector3i(x, y, POCKET_Z1), BlockCatalog.BRICK)
		for z in range(POCKET_Z0, POCKET_Z1 + 1):
			set_cell(Vector3i(POCKET_X0, y, z), BlockCatalog.BRICK)
			set_cell(Vector3i(POCKET_X1, y, z), BlockCatalog.BRICK)
	# Nest pile, climbable stairs from the west.
	for p in [
		Vector3i(13, 0, 3), Vector3i(14, 0, 3), Vector3i(15, 0, 3),
		Vector3i(13, 0, 4), Vector3i(14, 0, 4), Vector3i(15, 0, 4),
		Vector3i(14, 0, 5), Vector3i(15, 0, 5),
	]:
		set_cell(p, BlockCatalog.NEST)
	set_cell(Vector3i(14, 1, 3), BlockCatalog.NEST)
	set_cell(Vector3i(15, 1, 3), BlockCatalog.NEST)
	set_cell(Vector3i(14, 1, 4), BlockCatalog.NEST)
	set_cell(Vector3i(15, 2, 3), BlockCatalog.NEST)
	set_cell(Vector3i(16, 1, 5), BlockCatalog.NEST_ROCK)


func _read_dir() -> Vector2i:
	# W / Up = into the screen (-Z). S / Down = toward camera (+Z).
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		return Vector2i(0, -1)
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		return Vector2i(0, 1)
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		return Vector2i(-1, 0)
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		return Vector2i(1, 0)
	return Vector2i.ZERO


func _try_walk(dx: int, dz: int) -> void:
	_fox.face(dx, dz)
	var dest: Vector3i = resolve_step(_fox.cell, dx, dz)
	if dest == _fox.cell:
		return
	_fox.slide_to(dest)


func _melt_front() -> void:
	if _fox == null:
		return
	var f: Vector2i = _fox.facing
	var base := Vector3i(_fox.cell.x + f.x, _fox.cell.y, _fox.cell.z + f.y)
	for dy in [0, 1, -1]:
		var p := base + Vector3i(0, dy, 0)
		if cell_type(p) == BlockCatalog.BRICK:
			set_cell(p, BlockCatalog.MELTED)
			if _status:
				_status.text = "Melted brick at %s. Walk through the hole." % str(p)
			printerr("va-world3d: melted brick at %s" % p)
			return
	if _status:
		_status.text = "No brick in front. Face a pocket wall, then Melt."


func _want_test() -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--world-test":
			return true
	return str(OS.get_environment("VA_WORLD_TEST")).to_lower() in ["1", "true", "yes", "on"]


func _want_shot() -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--world-shot":
			return true
	return false


func _logic_test() -> String:
	for id in BlockCatalog.ALL:
		if id == BlockCatalog.AIR:
			continue
		if _catalog.item_id(id) < 0:
			return "missing item %s" % id
	if cell_type(_fox.cell) != BlockCatalog.AIR:
		return "fox not in air"
	if _fox.cell != FOX_SPAWN:
		return "fox not at spawn"
	if cell_type(Vector3i(POCKET_X1, 1, 12)) != BlockCatalog.BRICK:
		return "east wall not brick"
	if cell_type(Vector3i(POCKET_X0, 1, 12)) != BlockCatalog.BRICK:
		return "west wall not brick"
	if cell_type(Vector3i(4, 1, POCKET_Z0)) != BlockCatalog.BRICK:
		return "north pocket wall not brick"
	var south := resolve_step(Vector3i(4, 1, 13), 0, 1)
	if south != Vector3i(4, 1, 13):
		return "escaped south without melt dest=%s" % south
	if cell_type(Vector3i(14, 1, 3)) != BlockCatalog.NEST:
		return "nest pile missing"
	if cell_type(Vector3i(16, 1, 5)) != BlockCatalog.NEST_ROCK:
		return "nest_rock missing"
	if cell_type(Vector3i(0, 0, 0)) != BlockCatalog.RIM:
		return "rim missing"
	var cracks := 0
	var muds := 0
	for x in SX:
		for z in SZ:
			var t := cell_type(Vector3i(x, 0, z))
			if t == BlockCatalog.CRACKED:
				cracks += 1
			elif t == BlockCatalog.MUD:
				muds += 1
	if cracks < 3:
		return "need cracked patches, got %d" % cracks
	if muds < 1:
		return "need mud"
	if _fox.has_billboard():
		return "fox is a billboard"
	if _cam.get_parent() == _fox:
		return "camera parented to fox"
	var head := _fox.get_node_or_null("Head") as Node3D
	if head == null:
		return "fox has no Head"
	_fox.face(0, 1)
	if head.global_position.z <= _fox.global_position.z:
		return "front should face +Z (out of screen)"
	_fox.face(0, -1)
	if head.global_position.z >= _fox.global_position.z:
		return "back should face -Z (into screen)"
	_fox.face(1, 0)
	if head.global_position.x <= _fox.global_position.x:
		return "walk right should show a side (head +X)"
	_fox.face(-1, 0)
	if head.global_position.x >= _fox.global_position.x:
		return "walk left should show the other side (head -X)"
	_fox.place(Vector3i(6, 1, 12))
	_fox.face(1, 0)
	_melt_front()
	if cell_type(Vector3i(7, 1, 12)) != BlockCatalog.MELTED:
		return "brick did not become melted"
	if is_solid(Vector3i(7, 1, 12)):
		return "melted still solid"
	var through := resolve_step(Vector3i(6, 1, 12), 1, 0)
	if through != Vector3i(7, 1, 12):
		return "cannot walk through melted hole dest=%s" % through
	var climb := resolve_step(Vector3i(13, 1, 3), 1, 0)
	if climb.y <= 1:
		return "did not step up onto nest %s" % climb
	var rim_up := resolve_step(Vector3i(1, 1, 4), -1, 0)
	if rim_up.y <= 1:
		return "did not step up onto rim %s" % rim_up
	_fox.place(FOX_SPAWN)
	_fox.face(0, 1)
	return ""


func _save_proof(fname: String) -> void:
	var tex := get_viewport().get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img == null:
		return
	var path := "/tmp/%s" % fname
	img.save_png(path)
	printerr("va-world3d: wrote %s" % path)
