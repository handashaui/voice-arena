extends Node3D

## Super-large 3D named-block valley with real landform (hills / basins), not a painted floor.
## Soils are materials on those forms. WASD/arrows walk, Space/E melts brick in front.
## Bottom-left overlay is game/combat_hud.gd (HP / 蓝). No skill hotkeys there.
## Watch: tools/run_world.sh (Godot only, --skip-boot). Not the 2D stamped map.
const _Blocks := preload("res://blocks.gd")
const _Fox3D := preload("res://fox3d.gd")
const _Turtle3D := preload("res://turtle3d.gd")
const _CombatHud := preload("res://combat_hud.gd")

const SX := 112
const SZ := 80
const Y_MIN := -3
const Y_MAX := 6
const PLAIN_Y := 0
const FOX_SPAWN := Vector3i(11, 2, 69)
const POCKET_X0 := 8
const POCKET_X1 := 14
const POCKET_Z0 := 66
const POCKET_Z1 := 72
const WALL_H := 3
const SOUTH_WALL_H := 2
const NEST_STAIR := Vector3i(96, 1, 27)
const NEST_PEAK := Vector3i(96, 4, 11)
const NEST_ROCK_CELL := Vector3i(105, 3, 18)
const TURTLE_CELL := Vector3i(96, 5, 11)
const MOSS_STAIR := Vector3i(20, 1, 28)
const BASIN_STAIR := Vector3i(46, 1, 41)
const MUD_STAIR := Vector3i(28, 0, 51)
const CAM_OFF := Vector3(12.0, 22.0, 24.0)

var _catalog = _Blocks.new()
var _grid: GridMap
var _fox
var _cam: Camera3D
var _hud: Label
var _status: Label
var _combat_hud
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
		if _combat_hud:
			var pr: Rect2 = _combat_hud.panel_rect()
			print("WORLD3D_HUD bl hp=%d/%d mp=%d/%d at %d,%d" % [int(_combat_hud.hp), int(_combat_hud.hp_max), int(_combat_hud.mp), int(_combat_hud.mp_max), int(pr.position.x), int(pr.position.y)])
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
	while drop >= Y_MIN + 1:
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
	_setup_combat_hud()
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
	sun.directional_shadow_max_distance = 200.0
	add_child(sun)


func _setup_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "ValleyCam"
	_cam.fov = 46.0
	_cam.near = 0.05
	_cam.far = 280.0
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
	_hud.name = "Help"
	_hud.position = Vector2(16, 12)
	_hud.size = Vector2(1240, 40)
	_hud.text = "3D valley   hills and basins   WASD/arrows walk   Space/E melt brick"
	layer.add_child(_hud)
	_status = Label.new()
	_status.name = "Status"
	# Keep the bottom-left corner for HP / 蓝. Map notes sit under the help line.
	_status.position = Vector2(16, 50)
	_status.size = Vector2(900, 28)
	layer.add_child(_status)
	var btn := Button.new()
	btn.name = "Melt"
	btn.text = "Melt"
	btn.position = Vector2(1120, 640)
	btn.size = Vector2(132, 52)
	btn.pressed.connect(_melt_front)
	layer.add_child(btn)


func _setup_combat_hud() -> void:
	_combat_hud = _CombatHud.new()
	add_child(_combat_hud)


func set_hp(value: float) -> void:
	if _combat_hud:
		_combat_hud.set_hp(value)


func set_mp(value: float) -> void:
	if _combat_hud:
		_combat_hud.set_mp(value)


func set_hp_max(value: float) -> void:
	if _combat_hud:
		_combat_hud.set_hp_max(value)


func set_mp_max(value: float) -> void:
	if _combat_hud:
		_combat_hud.set_mp_max(value)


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
	# Mid-height dirt plain, with fill under it so basins have a floor.
	_fill(0, 0, SX - 1, SZ - 1, -3, _Blocks.DIRT)
	_fill(0, 0, SX - 1, SZ - 1, -2, _Blocks.DIRT)
	_fill(0, 0, SX - 1, SZ - 1, -1, _Blocks.DIRT)
	_fill(0, 0, SX - 1, SZ - 1, PLAIN_Y, _Blocks.DIRT)
	_stamp_cracked()
	_stamp_mud()
	_stamp_gravel()
	_stamp_moss_hill()
	_stamp_clay_terrace()
	_stamp_nest()
	_stamp_brick()
	_stamp_rim()


func _stamp_cracked() -> void:
	# Several basins you walk down into. Cracked is the floor of those hollows.
	var patches := [
		[40, 8, 54, 20],
		[40, 28, 54, 40],
		[42, 46, 54, 58],
		[58, 34, 72, 46],
		[58, 52, 72, 64],
		[40, 64, 56, 76],
		[84, 58, 102, 72],
		[6, 56, 14, 60],
	]
	for p in patches:
		_carve(int(p[0]), int(p[1]), int(p[2]), int(p[3]), -1, _Blocks.CRACKED)


func _stamp_mud() -> void:
	# Wet basin: cracked shelf at y=-1, mud floor one step lower.
	_carve(16, 50, 40, 60, -1, _Blocks.CRACKED)
	_carve(18, 52, 38, 58, -2, _Blocks.MUD)


func _stamp_gravel() -> void:
	# Lower beach against the nest hill's south slope.
	_carve(76, 30, 106, 54, -1, _Blocks.GRAVEL)


func _stamp_moss_hill() -> void:
	# Hill 1: moss-covered terraced slope, 4 cells at the peak, solid underneath.
	_raise(4, 4, 34, 26, 1, _Blocks.MOSS)
	_raise(10, 8, 30, 22, 2, _Blocks.MOSS)
	_raise(14, 10, 26, 18, 3, _Blocks.MOSS)
	_raise(16, 12, 24, 16, 4, _Blocks.MOSS)


func _stamp_clay_terrace() -> void:
	_raise(4, 30, 32, 48, 1, _Blocks.CLAY)
	_raise(8, 34, 28, 46, 2, _Blocks.CLAY)


func _stamp_brick() -> void:
	# Brick ruins sit on a one-cell rise. Pocket still traps; melt still opens a wall.
	_raise(POCKET_X0, 64, 28, POCKET_Z1, 1, _Blocks.BRICK)
	var wall0 := 2
	for y in range(wall0, wall0 + WALL_H):
		for x in range(POCKET_X0, POCKET_X1 + 1):
			set_cell(Vector3i(x, y, POCKET_Z0), _Blocks.BRICK)
			if y < wall0 + SOUTH_WALL_H:
				set_cell(Vector3i(x, y, POCKET_Z1), _Blocks.BRICK)
		for z in range(POCKET_Z0, POCKET_Z1 + 1):
			set_cell(Vector3i(POCKET_X0, y, z), _Blocks.BRICK)
			set_cell(Vector3i(POCKET_X1, y, z), _Blocks.BRICK)


func _stamp_nest() -> void:
	# Hill 2: climbable nest mound, terraced, peak 4 cells above the dirt plain.
	_raise(80, 4, 108, 26, 1, _Blocks.NEST)
	_raise(84, 6, 106, 22, 2, _Blocks.NEST)
	_raise(88, 8, 102, 18, 3, _Blocks.NEST)
	_raise(92, 9, 100, 14, 4, _Blocks.NEST)
	_raise(103, 16, 108, 22, 2, _Blocks.NEST_ROCK)
	_raise(104, 17, 108, 21, 3, _Blocks.NEST_ROCK)


func _stamp_rim() -> void:
	# Raised valley wall, terraced so a one-cell climb can walk it. Last so the border wins.
	for x in SX:
		for z in SZ:
			var d := mini(mini(x, SX - 1 - x), mini(z, SZ - 1 - z))
			if d > 3:
				continue
			_raise(x, z, x, z, 4 - d, _Blocks.RIM)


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


func _raise(x0: int, z0: int, x1: int, z1: int, top_y: int, id: String) -> void:
	for y in range(PLAIN_Y, top_y + 1):
		_fill(x0, z0, x1, z1, y, id)


func _carve(x0: int, z0: int, x1: int, z1: int, floor_y: int, id: String) -> void:
	var y := PLAIN_Y
	while y > floor_y:
		_fill(x0, z0, x1, z1, y, _Blocks.AIR)
		y -= 1
	_fill(x0, z0, x1, z1, floor_y, id)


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


func _top_y(x: int, z: int) -> int:
	var y := Y_MAX
	while y >= Y_MIN:
		if is_standable(Vector3i(x, y, z)) and not is_solid(Vector3i(x, y + 1, z)):
			return y
		y -= 1
	return Y_MIN - 1


func _count_floor(id: String) -> int:
	# Exposed landform surface, not a single y=0 sticker layer.
	var n := 0
	for x in SX:
		for z in SZ:
			var y := _top_y(x, z)
			if y >= Y_MIN and cell_type(Vector3i(x, y, z)) == id:
				n += 1
	return n


func _count_all(id: String) -> int:
	var n := 0
	for x in SX:
		for z in SZ:
			for y in range(Y_MIN, Y_MAX + 1):
				if cell_type(Vector3i(x, y, z)) == id:
					n += 1
	return n


func _walk_delta(start: Vector3i, dx: int, dz: int, steps: int) -> Vector3i:
	var p := start
	for _i in steps:
		var nxt: Vector3i = resolve_step(p, dx, dz)
		if nxt == p:
			break
		p = nxt
	return p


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
	if cell_type(Vector3i(POCKET_X1, FOX_SPAWN.y, FOX_SPAWN.z)) != _Blocks.BRICK:
		return "east wall not brick"
	if cell_type(Vector3i(POCKET_X0, FOX_SPAWN.y, FOX_SPAWN.z)) != _Blocks.BRICK:
		return "west wall not brick"
	if cell_type(Vector3i(FOX_SPAWN.x, FOX_SPAWN.y, POCKET_Z0)) != _Blocks.BRICK:
		return "north pocket wall not brick"
	var south := resolve_step(Vector3i(FOX_SPAWN.x, FOX_SPAWN.y, POCKET_Z1 - 1), 0, 1)
	if south != Vector3i(FOX_SPAWN.x, FOX_SPAWN.y, POCKET_Z1 - 1):
		return "escaped south without melt dest=%s" % south
	var at_wall := Vector3i(POCKET_X1 - 1, FOX_SPAWN.y, FOX_SPAWN.z)
	var east_block := resolve_step(at_wall, 1, 0)
	if east_block != at_wall:
		return "escaped east without melt dest=%s" % east_block
	if cell_type(NEST_PEAK) != _Blocks.NEST:
		return "nest pile missing"
	if is_solid(Vector3i(NEST_PEAK.x, NEST_PEAK.y + 1, NEST_PEAK.z)):
		return "nest peak buried"
	if cell_type(NEST_ROCK_CELL) != _Blocks.NEST_ROCK:
		return "nest_rock missing"
	if cell_type(Vector3i(0, 0, 0)) != _Blocks.RIM:
		return "rim missing"
	if cell_type(Vector3i(0, 4, 8)) != _Blocks.RIM:
		return "rim wall missing"
	if _top_y(0, 8) < 3:
		return "rim is a painted edge, not a wall"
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
	var scorch := _count_all(_Blocks.SCORCH)
	var rubble := _count_all(_Blocks.RUBBLE)
	var melted := _count_all(_Blocks.MELTED)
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
	var high := 0
	var low_cracked := 0
	var low_mud := 0
	for x in SX:
		for z in SZ:
			var y := _top_y(x, z)
			var t := cell_type(Vector3i(x, y, z))
			if y >= 2:
				high += 1
			if t == _Blocks.CRACKED and y < PLAIN_Y:
				low_cracked += 1
			if t == _Blocks.MUD and y < PLAIN_Y:
				low_mud += 1
	if high < 80:
		return "need hills y>=2, got %d" % high
	if low_cracked < 20:
		return "need cracked basins below the dirt plain, got %d" % low_cracked
	if low_mud < 20:
		return "need mud in a lower wet basin, got %d" % low_mud
	var basin_spots := [
		Vector3i(46, -1, 14),
		Vector3i(46, -1, 34),
		Vector3i(48, -1, 52),
		Vector3i(64, -1, 40),
		Vector3i(64, -1, 58),
		Vector3i(48, -1, 70),
		Vector3i(92, -1, 64),
		Vector3i(10, -1, 58),
	]
	for spot in basin_spots:
		if cell_type(spot) != _Blocks.CRACKED:
			return "cracked basin missing at %s" % spot
		if is_solid(Vector3i(spot.x, spot.y + 1, spot.z)):
			return "cracked basin buried at %s" % spot
	if cell_type(Vector3i(60, PLAIN_Y, 24)) != _Blocks.DIRT:
		return "dirt plain missing"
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
	var moss_up := _walk_delta(MOSS_STAIR, 0, -1, 16)
	if moss_up.y < 3:
		return "did not walk up moss hill %s" % moss_up
	if cell_type(Vector3i(moss_up.x, moss_up.y - 1, moss_up.z)) != _Blocks.MOSS:
		return "moss hill walk not on moss %s" % moss_up
	var nest_up := _walk_delta(NEST_STAIR, 0, -1, 16)
	if nest_up.y < 3:
		return "did not walk up nest hill %s" % nest_up
	if cell_type(Vector3i(nest_up.x, nest_up.y - 1, nest_up.z)) != _Blocks.NEST:
		return "nest hill walk not on nest %s" % nest_up
	var basin_down := resolve_step(BASIN_STAIR, 0, -1)
	if basin_down.y >= BASIN_STAIR.y:
		return "did not walk down into basin %s" % basin_down
	if cell_type(Vector3i(basin_down.x, basin_down.y - 1, basin_down.z)) != _Blocks.CRACKED:
		return "basin floor not cracked %s" % basin_down
	if cell_type(Vector3i(MUD_STAIR.x, MUD_STAIR.y - 1, MUD_STAIR.z)) != _Blocks.CRACKED:
		return "mud shelf missing"
	var mud_down := resolve_step(MUD_STAIR, 0, 1)
	if mud_down.y >= MUD_STAIR.y:
		return "did not walk down into mud %s" % mud_down
	if cell_type(Vector3i(mud_down.x, mud_down.y - 1, mud_down.z)) != _Blocks.MUD:
		return "wet basin floor not mud %s" % mud_down
	_fox.place(Vector3i(POCKET_X1 - 1, FOX_SPAWN.y, FOX_SPAWN.z))
	_fox.face(1, 0)
	_melt_front()
	if cell_type(Vector3i(POCKET_X1, FOX_SPAWN.y, FOX_SPAWN.z)) != _Blocks.MELTED:
		return "brick did not become melted"
	if is_solid(Vector3i(POCKET_X1, FOX_SPAWN.y, FOX_SPAWN.z)):
		return "melted still solid"
	var through := resolve_step(Vector3i(POCKET_X1 - 1, FOX_SPAWN.y, FOX_SPAWN.z), 1, 0)
	if through != Vector3i(POCKET_X1, FOX_SPAWN.y, FOX_SPAWN.z):
		return "cannot walk through melted hole dest=%s" % through
	var climb := resolve_step(NEST_STAIR, 0, -1)
	if climb.y <= NEST_STAIR.y:
		return "did not step up onto nest %s" % climb
	var rim_up := resolve_step(Vector3i(4, 1, 28), -1, 0)
	if rim_up.y <= 1:
		return "did not step up onto rim %s" % rim_up
	if SX < 96 or SZ < 64:
		return "map not super-large %dx%d" % [SX, SZ]
	var hud_err := _hud_test()
	if hud_err != "":
		return hud_err
	_fox.place(FOX_SPAWN)
	_fox.face(0, 1)
	return ""


func _hud_test() -> String:
	if _combat_hud == null:
		return "combat hud missing"
	if not (_combat_hud is CanvasLayer):
		return "combat hud not an overlay"
	if str(_combat_hud.name) != "CombatHud":
		return "combat hud not named CombatHud"
	if _combat_hud.has_skill_hotkeys():
		return "combat hud has skill hotkeys"
	var pr: Rect2 = _combat_hud.panel_rect()
	if pr.position.x > 32.0:
		return "combat hud not left, x=%s" % pr.position.x
	if pr.position.y < 500.0:
		return "combat hud not bottom, y=%s" % pr.position.y
	if pr.end.x > 520.0:
		return "combat hud spills out of the left corner"
	if pr.end.y > 720.0:
		return "combat hud below the 720p frame"
	if int(_combat_hud.hp_max) != 100:
		return "kitsu hp_max want 100 got %s" % _combat_hud.hp_max
	if int(_combat_hud.mp_max) != 50:
		return "kitsu mp_max want 50 got %s" % _combat_hud.mp_max
	if int(_combat_hud.hp) != 100 or int(_combat_hud.mp) != 50:
		return "kitsu vitals not full at spawn"
	if str(_combat_hud.hp_text()).find("HP") < 0:
		return "hp label missing HP"
	if str(_combat_hud.mp_text()).find("蓝") < 0:
		return "mp label missing 蓝"
	_combat_hud.set_hp(37)
	_combat_hud.set_mp(12)
	if int(_combat_hud.hp) != 37 or int(_combat_hud.mp) != 12:
		return "hud setters failed"
	_combat_hud.set_hp(_combat_hud.hp_max)
	_combat_hud.set_mp(_combat_hud.mp_max)
	var melt := get_node_or_null("HUD/Melt")
	if melt == null:
		return "melt button missing"
	if melt.position.x < 900.0 or melt.position.y < 500.0:
		return "melt belongs elsewhere, not bottom-left"
	if _bottom_left_has_hotkeys():
		return "skill hotkeys in the bottom-left"
	if _cam.global_position.y <= _fox.global_position.y + 4.0:
		return "camera not 3/4 high after hud"
	return ""


func _bottom_left_has_hotkeys() -> bool:
	var zone := Rect2(0, 500, 520, 220)
	var layer := get_node_or_null("HUD")
	if layer == null:
		return false
	for ch in layer.get_children():
		if not (ch is Button):
			continue
		var t := str(ch.text)
		if t in ["1", "2", "3", "4", "5", "6"]:
			return true
		if zone.has_point(ch.position):
			return true
	return false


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
