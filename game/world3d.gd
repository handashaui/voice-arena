extends Node3D

## Vast 3D named-block valley: dim underground 岩龟 nest, blobs/bowl/wallows, protruding rock fins.
## Soils are materials on those forms. WASD/arrows walk, Space/E melts brick in front.
## Watch: tools/run_world.sh (Godot only, --skip-boot). Not the 2D stamped map.
const _Blocks := preload("res://blocks.gd")
const _Fox3D := preload("res://fox3d.gd")
const _Turtle3D := preload("res://turtle3d.gd")

# Vast enough for thunderbolt-scale travel: fire pillar, long fireball trench, wide magma rain.
const SX := 256
const SZ := 160
const Y_MIN := -3
const Y_MAX := 8
const PLAIN_Y := 0
const RIM_INSET := 5
const FOX_SPAWN := Vector3i(15, 2, 145)
const POCKET_X0 := 12
const POCKET_X1 := 18
const POCKET_Z0 := 142
const POCKET_Z1 := 148
const WALL_H := 3
const SOUTH_WALL_H := 2
const NEST_CX := 218
const NEST_CZ := 30
const NEST_STAIR := Vector3i(218, 1, 59)
const NEST_PEAK := Vector3i(218, 2, 48)
const NEST_ROCK_CELL := Vector3i(237, 2, 46)
const TURTLE_CELL := Vector3i(218, 1, 30)
const MOSS_STAIR := Vector3i(38, 1, 53)
const BASIN_STAIR := Vector3i(128, 1, 97)
const MUD_STAIR := Vector3i(58, 0, 116)
const RIM_STAIR := Vector3i(6, 1, 56)
const FIN_CELL := Vector3i(64, 4, 40)
const FIN_GAP := Vector3i(64, 1, 45)
const CAM_OFF := Vector3(14.0, 26.0, 28.0)

var _catalog = _Blocks.new()
var _grid: GridMap
var _fox
var _cam: Camera3D
var _env: Environment
var _sun: DirectionalLight3D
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
	_last_note = "Kitsu is in the brick pocket. Melt the east wall to walk out."
	_refresh_status()


func _setup_env() -> void:
	# Dim underground 岩龟 nest. Cube face-light stays; atmosphere is a den, not desert.
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.14, 0.16, 0.22)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.30, 0.32, 0.42)
	_env.ambient_light_energy = 0.18
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 0.78
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.12, 0.14, 0.20)
	_env.fog_density = 0.0046
	_env.fog_aerial_perspective = 0.85
	_env.fog_sun_scatter = 0.02
	_env.fog_sky_affect = 0.55
	var windowed := DisplayServer.get_name() != "headless"
	_env.ssao_enabled = windowed
	_env.ssao_radius = 2.6
	_env.ssao_intensity = 3.2
	_env.ssao_power = 1.8
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-24.0, 48.0, 0.0)
	_sun.light_energy = 0.62
	_sun.light_color = Color(0.68, 0.76, 0.90)
	_sun.shadow_enabled = windowed
	_sun.shadow_blur = 1.2
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance = 400.0
	add_child(_sun)


func _setup_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "ValleyCam"
	_cam.fov = 50.0
	_cam.near = 0.05
	_cam.far = 520.0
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
	_hud.text = "vast 3D valley   hills and basins   WASD/arrows walk   Space/E melt brick"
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
	# Mid-height dirt plain, with fill under it so wallows have a floor.
	_fill(0, 0, SX - 1, SZ - 1, -3, _Blocks.DIRT)
	_fill(0, 0, SX - 1, SZ - 1, -2, _Blocks.DIRT)
	_fill(0, 0, SX - 1, SZ - 1, -1, _Blocks.DIRT)
	_fill(0, 0, SX - 1, SZ - 1, PLAIN_Y, _Blocks.DIRT)
	_stamp_cracked()
	_stamp_mud()
	_stamp_gravel()
	_stamp_moss_ridge()
	_stamp_clay_shelf()
	_stamp_nest()
	_stamp_fins()
	_stamp_known_steps()
	_stamp_brick()
	_stamp_rim()


func _stamp_cracked() -> void:
	# Irregular wallows, dirt paths between them. Not AABB pits.
	var wallows := [
		[110, 26, 24, 16, 31],
		[148, 38, 18, 12, 32],
		[128, 80, 28, 18, 33],
		[96, 100, 16, 12, 34],
		[160, 92, 14, 18, 35],
		[120, 122, 22, 14, 36],
		[176, 138, 20, 12, 37],
		[78, 148, 18, 8, 38],
		[228, 134, 18, 12, 39],
		[16, 128, 12, 14, 40],
		[200, 92, 16, 12, 41],
		[88, 70, 14, 10, 42],
		[48, 122, 26, 16, 43],
	]
	for w in wallows:
		_carve_blob(int(w[0]), int(w[1]), int(w[2]), int(w[3]), -1, _Blocks.CRACKED, int(w[4]))


func _stamp_mud() -> void:
	# Lower wallow attached to the west-south cracked shelf.
	_carve_blob(58, 128, 16, 12, -2, _Blocks.MUD, 51)


func _stamp_gravel() -> void:
	# Wash/fan off the nest berm, southward. Not a box.
	var ox := NEST_CX
	var oz := 58
	for x in range(172, 252):
		for z in range(57, 122):
			if _near_rim(x, z):
				continue
			var dx := x - ox
			var dz := z - oz
			if dz < 1:
				continue
			var dist := sqrt(float(dx * dx + dz * dz))
			var ang := absf(atan2(float(dx), float(dz)))
			var n := _hash01(x, z, 23)
			if dist > 56.0 + n * 20.0:
				continue
			if ang > 0.70 + n * 0.28:
				continue
			if _hash01(x, z, 24) < 0.10:
				continue
			_carve_cell(x, z, -1, _Blocks.GRAVEL)


func _stamp_moss_ridge() -> void:
	# Irregular ridge/berm, not a pyramid of shrinking rectangles.
	_raise_ridge(30, 16, 46, 50, 13, 3, _Blocks.MOSS, 61)
	_raise_mound(24, 28, 10, 8, 2, _Blocks.MOSS, 62)
	_raise_mound(50, 40, 9, 7, 2, _Blocks.MOSS, 63)


func _stamp_clay_shelf() -> void:
	# Broken shelf: overlapping blobs with gaps. Not one terrace rectangle.
	_raise_mound(28, 82, 22, 14, 1, _Blocks.CLAY, 71)
	_raise_mound(50, 94, 16, 12, 1, _Blocks.CLAY, 72)
	_raise_mound(22, 100, 14, 10, 1, _Blocks.CLAY, 73)
	_raise_mound(42, 74, 11, 8, 2, _Blocks.CLAY, 74)
	_raise_mound(58, 86, 9, 7, 2, _Blocks.CLAY, 75)


func _stamp_known_steps() -> void:
	# Guaranteed one-cell ramps for the walk tests, then the organic blobs take over.
	_fill_plain(MOSS_STAIR.x, MOSS_STAIR.z)
	_column_to(MOSS_STAIR.x, MOSS_STAIR.z - 1, 1, _Blocks.MOSS)
	_column_to(MOSS_STAIR.x, MOSS_STAIR.z - 2, 2, _Blocks.MOSS)
	_column_to(MOSS_STAIR.x, MOSS_STAIR.z - 3, 2, _Blocks.MOSS)
	_column_to(MOSS_STAIR.x, MOSS_STAIR.z - 4, 3, _Blocks.MOSS)
	_fill_plain(NEST_STAIR.x, NEST_STAIR.z)
	_column_to(NEST_STAIR.x, NEST_STAIR.z - 1, 1, _Blocks.NEST)
	_column_to(NEST_STAIR.x, NEST_STAIR.z - 2, 1, _Blocks.NEST)
	_column_to(NEST_STAIR.x, NEST_STAIR.z - 3, 2, _Blocks.NEST)
	_column_to(NEST_STAIR.x, NEST_STAIR.z - 4, 2, _Blocks.NEST)
	_column_to(NEST_PEAK.x, NEST_PEAK.z, 2, _Blocks.NEST)
	_fill_plain(BASIN_STAIR.x, BASIN_STAIR.z)
	_carve_cell(BASIN_STAIR.x, BASIN_STAIR.z - 1, -1, _Blocks.CRACKED)
	_carve_cell(MUD_STAIR.x, MUD_STAIR.z, -1, _Blocks.CRACKED)
	_carve_cell(MUD_STAIR.x, MUD_STAIR.z + 1, -2, _Blocks.MUD)
	_fill_plain(RIM_STAIR.x, RIM_STAIR.z)
	_column_to(NEST_ROCK_CELL.x, NEST_ROCK_CELL.z, 2, _Blocks.NEST_ROCK)


func _fill_plain(x: int, z: int) -> void:
	if x < 0 or z < 0 or x >= SX or z >= SZ:
		return
	for y in range(1, Y_MAX + 1):
		set_cell(Vector3i(x, y, z), _Blocks.AIR)
	set_cell(Vector3i(x, PLAIN_Y, z), _Blocks.DIRT)
	set_cell(Vector3i(x, -1, z), _Blocks.DIRT)


func _stamp_brick() -> void:
	# Brick ruins sit on a one-cell rise. Pocket still traps; melt still opens a wall.
	_raise(POCKET_X0, POCKET_Z0 - 2, 48, POCKET_Z1, 1, _Blocks.BRICK)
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
	# Hollow bowl with a climbable berm. Not a pointed tower.
	_raise_nest_bowl(NEST_CX, NEST_CZ, 32, 26, 81)
	var rocks := [
		[200, 18, 4, 3, 2],
		[208, 44, 3, 3, 2],
		[232, 20, 4, 3, 2],
		[204, 34, 3, 2, 1],
		[228, 50, 4, 3, 2],
		[242, 34, 3, 3, 1],
		[196, 26, 3, 2, 1],
		[246, 42, 3, 2, 1],
	]
	for r in rocks:
		_raise_mound(int(r[0]), int(r[1]), int(r[2]), int(r[3]), int(r[4]), _Blocks.NEST_ROCK, 90 + int(r[0]))
	for x in range(232, 243):
		for z in range(44, 49):
			if _in_blob(x, z, 237, 46, 5, 2, 91):
				_column_to(x, z, 2, _Blocks.NEST_ROCK)


func _stamp_fins() -> void:
	# Vertical cave walls / fins. Stick up, block sight, walk beside or through a gap.
	_fin(206, 14, 206, 44, 4, _Blocks.NEST_ROCK, 101, 0.40, 0.55)
	_fin(214, 12, 236, 12, 3, _Blocks.NEST_ROCK, 102, 0.38, 0.52)
	_fin(230, 34, 230, 56, 4, _Blocks.NEST_ROCK, 103, 0.58, 0.70)
	_fin(74, 108, 74, 134, 4, _Blocks.RIM, 104, 0.36, 0.48)
	_fin(154, 40, 154, 54, 4, _Blocks.RIM, 105, 0.42, 0.55)
	_fin(154, 60, 154, 78, 3, _Blocks.RIM, 106, 0.40, 0.52)
	_fin(188, 72, 212, 72, 3, _Blocks.NEST_ROCK, 107, 0.34, 0.48)
	_fin(108, 64, 108, 86, 4, _Blocks.RIM, 108, 0.38, 0.50)
	# Known test fin: N-S rim wall with a 2-cell gap you walk through.
	for z in range(38, 53):
		if z >= 44 and z <= 46:
			continue
		_column_to(64, z, 4, _Blocks.RIM)
		if z % 3 == 0:
			_column_to(65, z, 3, _Blocks.RIM)


func _fin(ax: int, az: int, bx: int, bz: int, peak: int, id: String, salt: int, gap0: float, gap1: float) -> void:
	var steps := maxi(absi(bx - ax), absi(bz - az)) + 1
	var span := maxi(steps - 1, 1)
	for i in steps:
		var t := float(i) / float(span)
		if t >= gap0 and t <= gap1:
			continue
		var x := int(round(lerpf(float(ax), float(bx), t)))
		var z := int(round(lerpf(float(az), float(bz), t)))
		if x == NEST_STAIR.x and z >= NEST_STAIR.z - 8 and z <= NEST_STAIR.z:
			continue
		if x == TURTLE_CELL.x and z == TURTLE_CELL.z:
			continue
		var n := _hash01(x, z, salt)
		if t < 0.07 or t > 0.93:
			if n < 0.42:
				continue
		var h := peak
		if n < 0.28:
			h = peak - 1
		h = clampi(h, 3, peak)
		_column_to(x, z, h, id)
		if n > 0.64:
			var px := 0
			var pz := 0
			if absi(bz - az) >= absi(bx - ax):
				px = 1
			else:
				pz = 1
			_column_to(x + px, z + pz, maxi(h - 1, 3), id)


func _stamp_rim() -> void:
	# Canyon wall, terraced. Chew the inner lip so it is not a perfect rectangle.
	for x in SX:
		for z in SZ:
			var d := mini(mini(x, SX - 1 - x), mini(z, SZ - 1 - z))
			if d > RIM_INSET:
				continue
			if d == RIM_INSET and _hash01(x, z, 11) < 0.38:
				if not (x == 5 and z == 56):
					continue
			_column_to(x, z, RIM_INSET + 1 - d, _Blocks.RIM)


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


func _hash01(x: int, z: int, salt: int) -> float:
	var n: int = x * 374761393 + z * 668265263 + salt * 1274126177
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(absi(n % 100000)) / 100000.0


func _near_rim(x: int, z: int) -> bool:
	return mini(mini(x, SX - 1 - x), mini(z, SZ - 1 - z)) <= RIM_INSET


func _in_blob(x: int, z: int, cx: int, cz: int, rx: int, rz: int, salt: int) -> bool:
	if rx < 1 or rz < 1:
		return false
	var dx := float(x - cx) / float(rx)
	var dz := float(z - cz) / float(rz)
	var n := _hash01(x, z, salt) * 0.32 - 0.16
	return dx * dx + dz * dz <= 1.0 + n


func _column_to(x: int, z: int, top_y: int, id: String) -> void:
	if x < 0 or z < 0 or x >= SX or z >= SZ:
		return
	for y in range(PLAIN_Y, top_y + 1):
		set_cell(Vector3i(x, y, z), id)


func _carve_cell(x: int, z: int, floor_y: int, id: String) -> void:
	if x < 1 or z < 1 or x >= SX - 1 or z >= SZ - 1:
		return
	if _near_rim(x, z):
		return
	var y := PLAIN_Y
	while y > floor_y:
		set_cell(Vector3i(x, y, z), _Blocks.AIR)
		y -= 1
	set_cell(Vector3i(x, floor_y, z), id)


func _carve_blob(cx: int, cz: int, rx: int, rz: int, floor_y: int, id: String, salt: int) -> void:
	for x in range(cx - rx - 3, cx + rx + 4):
		for z in range(cz - rz - 3, cz + rz + 4):
			if _in_blob(x, z, cx, cz, rx, rz, salt):
				_carve_cell(x, z, floor_y, id)


func _slope_limit(hs: Dictionary) -> void:
	var dirs := [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
	for _p in 4:
		var snap: Dictionary = hs.duplicate()
		for key in snap.keys():
			var c: Vector2i = key
			var h: int = int(snap[c])
			for d in dirs:
				var n: Vector2i = c + d
				var nh := 0
				if snap.has(n):
					nh = int(snap[n])
				h = mini(h, nh + 1)
			hs[c] = maxi(h, 0)


func _apply_heights(hs: Dictionary, id: String) -> void:
	_slope_limit(hs)
	for key in hs.keys():
		var c: Vector2i = key
		_column_to(c.x, c.y, int(hs[c]), id)


func _raise_mound(cx: int, cz: int, rx: int, rz: int, peak: int, id: String, salt: int) -> void:
	var hs := {}
	for x in range(cx - rx - 3, cx + rx + 4):
		for z in range(cz - rz - 3, cz + rz + 4):
			if not _in_blob(x, z, cx, cz, rx, rz, salt):
				continue
			var dx := float(x - cx) / float(maxi(rx, 1))
			var dz := float(z - cz) / float(maxi(rz, 1))
			var d := sqrt(dx * dx + dz * dz)
			var h := int(floor((1.0 - d) * float(peak) + 0.25))
			h = clampi(h, 1, peak)
			hs[Vector2i(x, z)] = h
	_apply_heights(hs, id)


func _dist_seg(px: int, pz: int, ax: int, az: int, bx: int, bz: int) -> float:
	var abx := float(bx - ax)
	var abz := float(bz - az)
	var den := abx * abx + abz * abz
	var t := 0.0
	if den > 0.001:
		t = clampf((float(px - ax) * abx + float(pz - az) * abz) / den, 0.0, 1.0)
	var qx := float(ax) + abx * t
	var qz := float(az) + abz * t
	var dx := float(px) - qx
	var dz := float(pz) - qz
	return sqrt(dx * dx + dz * dz)


func _raise_ridge(ax: int, az: int, bx: int, bz: int, half_w: int, peak: int, id: String, salt: int) -> void:
	var hs := {}
	var x0 := mini(ax, bx) - half_w - 3
	var x1 := maxi(ax, bx) + half_w + 3
	var z0 := mini(az, bz) - half_w - 3
	var z1 := maxi(az, bz) + half_w + 3
	for x in range(x0, x1 + 1):
		for z in range(z0, z1 + 1):
			var w := float(half_w) + _hash01(x, z, salt) * 4.0 - 1.4
			if w < 2.0:
				w = 2.0
			var d := _dist_seg(x, z, ax, az, bx, bz)
			if d > w:
				continue
			var h := int(floor((1.0 - d / w) * float(peak) + 0.2))
			h = clampi(h, 1, peak)
			hs[Vector2i(x, z)] = h
	_apply_heights(hs, id)


func _raise_nest_bowl(cx: int, cz: int, rx: int, rz: int, salt: int) -> void:
	var hs := {}
	for x in range(cx - rx - 3, cx + rx + 4):
		for z in range(cz - rz - 3, cz + rz + 4):
			var dx := float(x - cx) / float(rx)
			var dz := float(z - cz) / float(rz)
			var d := sqrt(dx * dx + dz * dz) + _hash01(x, z, salt) * 0.16 - 0.08
			if d >= 1.02:
				continue
			var h := 0
			if d < 0.36:
				h = 0
			elif d < 0.52:
				h = 1
			elif d < 0.80:
				h = 2
			else:
				h = 1
			hs[Vector2i(x, z)] = h
	_slope_limit(hs)
	for key in hs.keys():
		var c: Vector2i = key
		_column_to(c.x, c.y, int(hs[c]), _Blocks.NEST)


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


func _wallow_fill_frac(cx: int, cz: int, half: int) -> float:
	var minx := SX
	var maxx := -1
	var minz := SZ
	var maxz := -1
	var n := 0
	for x in range(maxi(0, cx - half), mini(SX, cx + half + 1)):
		for z in range(maxi(0, cz - half), mini(SZ, cz + half + 1)):
			var y := _top_y(x, z)
			if y < PLAIN_Y and cell_type(Vector3i(x, y, z)) == _Blocks.CRACKED:
				n += 1
				minx = mini(minx, x)
				maxx = maxi(maxx, x)
				minz = mini(minz, z)
				maxz = maxi(maxz, z)
	if n < 12 or maxx < minx:
		return 1.0
	var box := (maxx - minx + 1) * (maxz - minz + 1)
	return float(n) / float(box)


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
		return "nest berm missing"
	if is_solid(Vector3i(NEST_PEAK.x, NEST_PEAK.y + 1, NEST_PEAK.z)):
		return "nest berm buried"
	if cell_type(NEST_ROCK_CELL) != _Blocks.NEST_ROCK:
		return "nest_rock missing"
	if cell_type(Vector3i(0, 0, 0)) != _Blocks.RIM:
		return "rim missing"
	if cell_type(Vector3i(0, 4, 8)) != _Blocks.RIM:
		return "rim wall missing"
	if _top_y(0, 8) < 5:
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
	if dirt < 400:
		return "need dirt travel room, got %d" % dirt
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
		Vector3i(110, -1, 26),
		Vector3i(148, -1, 38),
		Vector3i(128, -1, 80),
		Vector3i(96, -1, 100),
		Vector3i(160, -1, 92),
		Vector3i(120, -1, 122),
		Vector3i(176, -1, 138),
		Vector3i(16, -1, 128),
	]
	for spot in basin_spots:
		if cell_type(spot) != _Blocks.CRACKED:
			return "cracked basin missing at %s" % spot
		if is_solid(Vector3i(spot.x, spot.y + 1, spot.z)):
			return "cracked basin buried at %s" % spot
	if cell_type(Vector3i(120, PLAIN_Y, 56)) != _Blocks.DIRT:
		return "dirt plain missing"
	var rect_frac := _wallow_fill_frac(128, 80, 40)
	if rect_frac > 0.90:
		return "cracked wallow is a rectangle fill=%.2f" % rect_frac
	rect_frac = _wallow_fill_frac(110, 26, 32)
	if rect_frac > 0.90:
		return "cracked wallow is a rectangle fill=%.2f" % rect_frac
	var trench := _walk_delta(Vector3i(70, 1, 56), 1, 0, 80)
	if trench.x < 130:
		return "no long dirt trench for fireball travel %s" % trench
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
		return "did not walk up moss berm %s" % moss_up
	if cell_type(Vector3i(moss_up.x, moss_up.y - 1, moss_up.z)) != _Blocks.MOSS:
		return "moss berm walk not on moss %s" % moss_up
	var nest_up := _walk_delta(NEST_STAIR, 0, -1, 14)
	if nest_up.y < 3:
		return "did not walk up nest berm %s" % nest_up
	if cell_type(Vector3i(nest_up.x, nest_up.y - 1, nest_up.z)) != _Blocks.NEST:
		return "nest berm walk not on nest %s" % nest_up
	if _top_y(TURTLE_CELL.x, TURTLE_CELL.z) >= _top_y(NEST_PEAK.x, NEST_PEAK.z):
		return "nest is a tower, not a hollow bowl"
	if _top_y(NEST_PEAK.x, NEST_PEAK.z) >= 4:
		return "nest berm is a pointed tower"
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
	var rim_up := resolve_step(RIM_STAIR, -1, 0)
	if rim_up.y <= 1:
		return "did not step up onto rim %s" % rim_up
	if SX < 200 or SZ < 120:
		return "map not vast enough for thunderbolt travel %dx%d" % [SX, SZ]
	if _env == null:
		return "missing environment"
	if _env.background_color.r > 0.65 and _env.background_color.g > 0.50:
		return "sky is desert peach"
	if _env.background_color.b > 0.70 and _env.background_color.g > 0.60:
		return "sky is default blue"
	if _env.background_color.v > 0.45:
		return "sky too bright for a den"
	if _env.ambient_light_color.b < _env.ambient_light_color.r:
		return "ambient not cool shade"
	if _env.ambient_light_energy > 0.45:
		return "ambient washes out basin shadows"
	if not _env.fog_enabled:
		return "no far layer fog"
	if _sun == null or _sun.light_energy > 1.05:
		return "sun too desert-bright"
	if _sun.light_energy < 0.30:
		return "sun missing"
	if _sun.light_color.g > _sun.light_color.b + 0.20:
		return "sun too yellow-sand"
	if cell_type(FIN_CELL) != _Blocks.RIM:
		return "protruding rock wall missing"
	if not is_solid(FIN_CELL):
		return "fin not solid"
	if is_solid(FIN_GAP):
		return "fin has no walk-through gap"
	var through_fin := resolve_step(Vector3i(63, 1, 45), 1, 0)
	if through_fin != FIN_GAP:
		return "cannot walk through fin gap dest=%s" % through_fin
	var dirt_mesh := _grid.mesh_library.get_item_mesh(_catalog.item_id(_Blocks.DIRT))
	if dirt_mesh == null or dirt_mesh.get_surface_count() < 1:
		return "dirt mesh missing"
	var dmat := dirt_mesh.surface_get_material(0)
	if not (dmat is ShaderMaterial):
		return "cubes not shader-lit"
	var rim_mesh := _grid.mesh_library.get_item_mesh(_catalog.item_id(_Blocks.RIM))
	var cracked_mesh := _grid.mesh_library.get_item_mesh(_catalog.item_id(_Blocks.CRACKED))
	if rim_mesh == null or cracked_mesh == null:
		return "rim or cracked mesh missing"
	var rmat := rim_mesh.surface_get_material(0) as ShaderMaterial
	var cmat := cracked_mesh.surface_get_material(0) as ShaderMaterial
	if rmat == null or cmat == null:
		return "rim/cracked not shader-lit"
	var dirt_gain := float((dmat as ShaderMaterial).get_shader_parameter("value_gain"))
	var rim_gain := float(rmat.get_shader_parameter("value_gain"))
	var cracked_gain := float(cmat.get_shader_parameter("value_gain"))
	if rim_gain >= dirt_gain:
		return "rim not darker than dirt"
	if cracked_gain >= dirt_gain:
		return "basin soil as bright as dirt"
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
