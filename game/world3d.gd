extends Node3D

## Super-large 3D named-block valley. WASD/arrows walk, Space/E melts brick in front.
## Watch: tools/run_world.sh (Godot only, --skip-boot). Not the 2D stamped map.
const _Blocks := preload("res://blocks.gd")
const _Fox3D := preload("res://fox3d.gd")
const _Turtle3D := preload("res://turtle3d.gd")

const SX := 112
const SZ := 80
const FOX_SPAWN := Vector3i(11, 1, 69)
const POCKET_X0 := 8
const POCKET_X1 := 14
const POCKET_Z0 := 66
const POCKET_Z1 := 72
const WALL_H := 3
const NEST_STAIR := Vector3i(89, 1, 11)
const NEST_PEAK := Vector3i(97, 2, 11)
const NEST_ROCK_CELL := Vector3i(105, 1, 18)
const TURTLE_CELL := Vector3i(97, 3, 11)
const CAM_OFF := Vector3(9.0, 15.5, 17.5)

var _catalog = _Blocks.new()
var _grid: GridMap
var _fox
var _cam: Camera3D
var _hud: Label
var _status: Label
var _testing := false
var _shot := false
var _test_frames := 0
var _logic_err := ""
var _last_note := ""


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
	if _fox and _cam:
		_aim_cam(_fox.global_position)
	if _shot:
		_test_frames += 1
		if _test_frames == 16:
			_save_proof("world3d-spawn.png")
			print("WORLD3D_SHOT")
			get_tree().quit(0)
		return
	if _fox == null or _fox.moving:
		return
	_refresh_status()
	var d := _read_dir()
	if d != Vector2i.ZERO:
		_try_walk(d.x, d.y)


func _unhandled_input(event: InputEvent) -> void:
	if _testing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_SPACE or k == KEY_E:
			_melt_front()
			get_viewport().set_input_as_handled()


func cell_type(p: Vector3i) -> String:
	if _grid == null:
		return _Blocks.AIR
	var item := _grid.get_cell_item(p)
	if item < 0:
		return _Blocks.AIR
	var n := _grid.mesh_library.get_item_name(item)
	return n if n != "" else _Blocks.AIR


func is_solid(p: Vector3i) -> bool:
	return _catalog.is_solid(cell_type(p))


func is_standable(p: Vector3i) -> bool:
	return _catalog.is_standable(cell_type(p))


func set_cell(p: Vector3i, id: String) -> void:
	if id == _Blocks.AIR:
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
	turtle.global_position = Vector3(TURTLE_CELL.x + 0.5, float(TURTLE_CELL.y), TURTLE_CELL.z + 0.5)
	_setup_camera()
	_setup_hud()
	_last_note = "Kitsu is in the brick pocket. Melt the east wall to walk out."
	_refresh_status()


func _setup_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.72, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.92, 0.84, 0.70)
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 32.0, 0.0)
	sun.light_energy = 0.92
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = DisplayServer.get_name() != "headless"
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)


func _setup_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "ValleyCam"
	_cam.fov = 42.0
	_cam.near = 0.05
	_cam.far = 220.0
	add_child(_cam)
	var look := Vector3(FOX_SPAWN.x + 0.5, 1.0, FOX_SPAWN.z + 0.5)
	if _fox:
		look = _fox.global_position
	_aim_cam(look)
	_cam.current = true


func _aim_cam(target: Vector3) -> void:
	# 3/4 from the south-east. Not first-person. Not parented to the fox.
	_cam.global_position = target + CAM_OFF
	_cam.look_at(target + Vector3(0.0, 0.7, -1.2))


func _setup_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.size = Vector2(1240, 40)
	_hud.text = "3D valley   WASD/arrows walk   Space/E melt brick in front"
	layer.add_child(_hud)
	_status = Label.new()
	_status.position = Vector2(16, 680)
	_status.size = Vector2(900, 28)
	layer.add_child(_status)
	var btn := Button.new()
	btn.text = "Melt"
	btn.position = Vector2(1120, 640)
	btn.size = Vector2(132, 52)
	btn.pressed.connect(_melt_front)
	layer.add_child(btn)


func _floor_under_fox() -> String:
	if _fox == null:
		return _Blocks.AIR
	return cell_type(Vector3i(_fox.cell.x, _fox.cell.y - 1, _fox.cell.z))


func _refresh_status() -> void:
	if _status == null:
		return
	var under := _floor_under_fox()
	var note := _last_note
	if note == "":
		note = "walk the valley; pick a terrain"
	_status.text = "on %s.  %s" % [under, note]


func _stamp_valley() -> void:
	_fill(0, 0, SX - 1, SZ - 1, -1, _Blocks.DIRT)
	_fill(1, 1, SX - 2, SZ - 2, 0, _Blocks.DIRT)
	# Ten terrain regions, large enough to tell apart while walking.
	_fill(2, 2, 34, 26, 0, _Blocks.MOSS)
	_fill(2, 30, 32, 52, 0, _Blocks.CLAY)
	_fill(2, 56, 30, 64, 0, _Blocks.MUD)
	_fill(78, 28, 109, 56, 0, _Blocks.GRAVEL)
	_stamp_cracked()
	_stamp_brick()
	_stamp_nest()
	_stamp_rim()


func _stamp_cracked() -> void:
	# Several walkable patches, not one pit.
	var patches := [
		[38, 68, 48, 76],
		[52, 58, 62, 66],
		[42, 38, 52, 46],
		[58, 22, 68, 30],
		[36, 12, 46, 20],
		[70, 62, 80, 70],
		[34, 32, 42, 40],
		[88, 60, 100, 70],
	]
	for p in patches:
		_fill(int(p[0]), int(p[1]), int(p[2]), int(p[3]), 0, _Blocks.CRACKED)


func _stamp_brick() -> void:
	_fill(POCKET_X0, POCKET_Z0, POCKET_X1, POCKET_Z1, 0, _Blocks.BRICK)
	# Brick plaza east of the pocket so brick is a walkable region after melt.
	_fill(POCKET_X1 + 1, POCKET_Z0, POCKET_X1 + 14, POCKET_Z1, 0, _Blocks.BRICK)
	for y in range(1, WALL_H + 1):
		for x in range(POCKET_X0, POCKET_X1 + 1):
			set_cell(Vector3i(x, y, POCKET_Z0), _Blocks.BRICK)
			# South wall is 2 cells: one-cell climb cannot leave; 3/4 still sees Kitsu.
			if y <= 2:
				set_cell(Vector3i(x, y, POCKET_Z1), _Blocks.BRICK)
		for z in range(POCKET_Z0, POCKET_Z1 + 1):
			set_cell(Vector3i(POCKET_X0, y, z), _Blocks.BRICK)
			set_cell(Vector3i(POCKET_X1, y, z), _Blocks.BRICK)


func _stamp_nest() -> void:
	_fill(82, 4, 108, 22, 0, _Blocks.NEST)
	_fill(90, 7, 102, 16, 1, _Blocks.NEST)
	_fill(94, 9, 100, 14, 2, _Blocks.NEST)
	_fill(103, 16, 108, 22, 0, _Blocks.NEST_ROCK)
	_fill(103, 16, 108, 22, 1, _Blocks.NEST_ROCK)


func _stamp_rim() -> void:
	for x in SX:
		set_cell(Vector3i(x, 0, 0), _Blocks.RIM)
		set_cell(Vector3i(x, 1, 0), _Blocks.RIM)
		set_cell(Vector3i(x, 0, SZ - 1), _Blocks.RIM)
	for z in SZ:
		set_cell(Vector3i(0, 0, z), _Blocks.RIM)
		set_cell(Vector3i(0, 1, z), _Blocks.RIM)
		set_cell(Vector3i(SX - 1, 0, z), _Blocks.RIM)
		set_cell(Vector3i(SX - 1, 1, z), _Blocks.RIM)


func _fill(x0: int, z0: int, x1: int, z1: int, y: int, id: String) -> void:
	var xa := mini(x0, x1)
	var xb := maxi(x0, x1)
	var za := mini(z0, z1)
	var zb := maxi(z0, z1)
	for x in range(xa, xb + 1):
		for z in range(za, zb + 1):
			if x < 0 or z < 0 or x >= SX or z >= SZ:
				continue
			set_cell(Vector3i(x, y, z), id)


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
		if cell_type(p) == _Blocks.BRICK:
			set_cell(p, _Blocks.MELTED)
			_last_note = "Melted brick at %s. Walk through the hole." % str(p)
			_refresh_status()
			printerr("va-world3d: melted brick at %s" % p)
			return
	_last_note = "No brick in front. Face a pocket wall, then Melt."
	_refresh_status()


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


func _count_floor(id: String) -> int:
	var n := 0
	for x in SX:
		for z in SZ:
			if cell_type(Vector3i(x, 0, z)) == id:
				n += 1
	return n


func _logic_test() -> String:
	for id in _Blocks.ALL:
		if id == _Blocks.AIR:
			continue
		if _catalog.item_id(id) < 0:
			return "missing item %s" % id
	for id in _Blocks.TERRAINS:
		if _catalog.item_id(id) < 0:
			return "missing terrain %s" % id
	for id in _Blocks.STATES:
		if _catalog.item_id(id) < 0:
			return "missing state %s" % id
	if cell_type(_fox.cell) != _Blocks.AIR:
		return "fox not in air"
	if _fox.cell != FOX_SPAWN:
		return "fox not at spawn"
	if cell_type(Vector3i(POCKET_X1, 1, FOX_SPAWN.z)) != _Blocks.BRICK:
		return "east wall not brick"
	if cell_type(Vector3i(POCKET_X0, 1, FOX_SPAWN.z)) != _Blocks.BRICK:
		return "west wall not brick"
	if cell_type(Vector3i(FOX_SPAWN.x, 1, POCKET_Z0)) != _Blocks.BRICK:
		return "north pocket wall not brick"
	var south := resolve_step(Vector3i(FOX_SPAWN.x, 1, POCKET_Z1 - 1), 0, 1)
	if south != Vector3i(FOX_SPAWN.x, 1, POCKET_Z1 - 1):
		return "escaped south without melt dest=%s" % south
	if cell_type(NEST_PEAK) != _Blocks.NEST:
		return "nest pile missing"
	if cell_type(NEST_ROCK_CELL) != _Blocks.NEST_ROCK:
		return "nest_rock missing"
	if cell_type(Vector3i(0, 0, 0)) != _Blocks.RIM:
		return "rim missing"
	if cell_type(Vector3i(0, 1, 8)) != _Blocks.RIM:
		return "rim wall missing"
	var cracked := _count_floor(_Blocks.CRACKED)
	var mud := _count_floor(_Blocks.MUD)
	var clay := _count_floor(_Blocks.CLAY)
	var gravel := _count_floor(_Blocks.GRAVEL)
	var moss := _count_floor(_Blocks.MOSS)
	var dirt := _count_floor(_Blocks.DIRT)
	var nest := _count_floor(_Blocks.NEST)
	var nest_rock := _count_floor(_Blocks.NEST_ROCK)
	var rim := _count_floor(_Blocks.RIM)
	var brick := _count_floor(_Blocks.BRICK)
	var scorch := _count_floor(_Blocks.SCORCH)
	var rubble := _count_floor(_Blocks.RUBBLE)
	var melted := _count_floor(_Blocks.MELTED)
	if cracked < 20:
		return "need cracked patches, got %d" % cracked
	if mud < 20:
		return "need mud region, got %d" % mud
	if clay < 20:
		return "need clay region, got %d" % clay
	if gravel < 20:
		return "need gravel region, got %d" % gravel
	if moss < 20:
		return "need moss region, got %d" % moss
	if dirt < 20:
		return "need dirt region, got %d" % dirt
	if nest < 10:
		return "need nest region, got %d" % nest
	if nest_rock < 5:
		return "need nest_rock region, got %d" % nest_rock
	if rim < 10:
		return "need rim, got %d" % rim
	if brick < 10:
		return "need brick region, got %d" % brick
	if scorch != 0:
		return "scorch is a leftover, not a biome, got %d" % scorch
	if rubble != 0:
		return "rubble is a leftover, not a biome, got %d" % rubble
	if melted != 0:
		return "melted is a leftover, not a biome, got %d" % melted
	if _fox.has_billboard():
		return "fox is a billboard"
	if _cam.get_parent() == _fox:
		return "camera parented to fox"
	if _cam.global_position.y <= _fox.global_position.y + 4.0:
		return "camera not 3/4 high"
	if _cam.global_position.z <= _fox.global_position.z:
		return "camera not 3/4 south"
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
	_fox.place(Vector3i(POCKET_X1 - 1, 1, FOX_SPAWN.z))
	_fox.face(1, 0)
	_melt_front()
	if cell_type(Vector3i(POCKET_X1, 1, FOX_SPAWN.z)) != _Blocks.MELTED:
		return "brick did not become melted"
	if is_solid(Vector3i(POCKET_X1, 1, FOX_SPAWN.z)):
		return "melted still solid"
	var through := resolve_step(Vector3i(POCKET_X1 - 1, 1, FOX_SPAWN.z), 1, 0)
	if through != Vector3i(POCKET_X1, 1, FOX_SPAWN.z):
		return "cannot walk through melted hole dest=%s" % through
	var climb := resolve_step(NEST_STAIR, 1, 0)
	if climb.y <= NEST_STAIR.y:
		return "did not step up onto nest %s" % climb
	var rim_up := resolve_step(Vector3i(1, 1, 40), -1, 0)
	if rim_up.y <= 1:
		return "did not step up onto rim %s" % rim_up
	if SX < 96 or SZ < 64:
		return "map not super-large %dx%d" % [SX, SZ]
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
