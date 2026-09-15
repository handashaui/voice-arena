extends Node3D

## Small 3D skill yard. Occupied cells ARE the skill. Keys 1-6.
## Watch: tools/run_skills.sh (Godot only, --skip-boot). Not the valley picker.
const _BlockCatalog := preload("res://blocks.gd")
const _Fox3D := preload("res://fox3d.gd")
const _Fx3D := preload("res://fx3d.gd")
const _Turtle3D := preload("res://turtle3d.gd")

const SX := 14
const SZ := 12
const FOX_SPAWN := Vector3i(4, 1, 10)
const DASH_LEN := 8
const LINE_LEN := 12
const BALL_MAX := 14
const BALL_STEP_SEC := 0.10
const DASH_STEP_SEC := 0.07
const WARD_LIFE := 1.8
const MAGMA_RAD := 2
const DMG_DASH := 14.0
const DMG_BALL := 16.0
const DMG_MAGMA := 20.0
const DMG_LINE := 8.0
const DMG_BITE := 14.0
const DMG_WARD := 8.0

const DASH_BRICK := Vector3i(4, 1, 8)
const BALL_WALL := Vector3i(4, 1, 6)
const NEST_AT := Vector3i(11, 1, 3)
const COVER := [Vector3i(1, 1, 9), Vector3i(1, 2, 9)]
const MAGMA_BRICKS := [Vector3i(8, 1, 8), Vector3i(9, 1, 8), Vector3i(8, 1, 7), Vector3i(9, 1, 7)]

var _catalog: BlockCatalog = _BlockCatalog.new()
var _fx: SkillFx3D = _Fx3D.new()
var _grid: GridMap
var _fox: Fox3D
var _turtle: Turtle3D
var _cam: Camera3D
var _hud: Label
var _status: Label
var _busy := false
var _testing := false
var _shot := false
var _demo := false
var _test_frames := 0
var _logic_err := ""
var _ball: Node3D
var _occupied: Array = []


func _ready() -> void:
	_testing = _want_test()
	_shot = _want_shot()
	_demo = _want_demo()
	_build_world()
	if _testing:
		_logic_err = _logic_test()
		if _logic_err != "":
			printerr("SKILLS3D_FAIL %s" % _logic_err)
			get_tree().quit(1)
			return
		print("SKILLS3D_OK")
		get_tree().quit(0)


func _process(_dt: float) -> void:
	if _testing:
		return
	if _shot:
		_test_frames += 1
		if _test_frames == 16:
			_save_proof("skills3d-spawn.png")
			print("SKILLS3D_SHOT")
			get_tree().quit(0)
		return
	if _demo:
		_tick_demo()
		return
	if _fox == null or _fox.moving or _busy:
		return
	var d := _read_dir()
	if d != Vector2i.ZERO:
		_try_walk(d.x, d.y)


func _unhandled_input(event: InputEvent) -> void:
	if _testing or _shot:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		match k:
			KEY_1, KEY_J, KEY_KP_1:
				_cast("flame_dash")
			KEY_2, KEY_K, KEY_KP_2:
				_cast("fireball")
			KEY_3, KEY_L, KEY_KP_3:
				_cast("magma_fall")
			KEY_4, KEY_U, KEY_KP_4:
				_cast("fire_line")
			KEY_5, KEY_I, KEY_KP_5:
				_cast("flame_bite")
			KEY_6, KEY_O, KEY_KP_6:
				_cast("heat_ward")
			_:
				return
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
	_stamp_yard()
	_fox = _Fox3D.new()
	_fox.build()
	add_child(_fox)
	_fox.place(FOX_SPAWN)
	_fox.scale = Vector3(1.4, 1.4, 1.4)
	_fox.face(0, -1)
	_turtle = _Turtle3D.new()
	_turtle.build()
	add_child(_turtle)
	_turtle.place(Vector3i(NEST_AT.x, NEST_AT.y + 1, NEST_AT.z))
	_setup_camera()
	_setup_hud()


func _setup_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.50, 0.36, 0.24)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.95, 0.76, 0.52)
	env.ambient_light_energy = 0.56
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, 32.0, 0.0)
	sun.light_energy = 1.18
	sun.shadow_enabled = DisplayServer.get_name() != "headless"
	sun.directional_shadow_max_distance = 36.0
	add_child(sun)


func _setup_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "YardCam"
	_cam.fov = 44.0
	_cam.near = 0.05
	_cam.far = 64.0
	add_child(_cam)
	_cam.global_position = Vector3(8.6, 10.4, 19.4)
	_cam.look_at(Vector3(6.6, 1.2, 6.4))
	_cam.current = true


func _setup_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.size = Vector2(1240, 40)
	_hud.text = "3D skills   WASD/arrows walk   1 dash  2 fireball  3 magma  4 line  5 bite  6 ward"
	layer.add_child(_hud)
	_status = Label.new()
	_status.position = Vector2(16, 680)
	_status.size = Vector2(980, 28)
	_status.text = "Kitsu on dirt. Occupied cells are the skill."
	layer.add_child(_status)
	var names := ["dash", "ball", "magma", "line", "bite", "ward"]
	var ids := ["flame_dash", "fireball", "magma_fall", "fire_line", "flame_bite", "heat_ward"]
	for i in names.size():
		var btn := Button.new()
		btn.text = "%d %s" % [i + 1, names[i]]
		btn.position = Vector2(16 + i * 132, 632)
		btn.size = Vector2(124, 40)
		var skill := str(ids[i])
		btn.pressed.connect(_cast.bind(skill))
		layer.add_child(btn)


func _stamp_yard() -> void:
	for x in SX:
		for z in SZ:
			set_cell(Vector3i(x, -1, z), BlockCatalog.DIRT)
			set_cell(Vector3i(x, 0, z), BlockCatalog.DIRT)
	set_cell(DASH_BRICK, BlockCatalog.BRICK)
	set_cell(BALL_WALL, BlockCatalog.BRICK)
	set_cell(Vector3i(3, 1, 6), BlockCatalog.BRICK)
	set_cell(Vector3i(5, 1, 6), BlockCatalog.BRICK)
	for p in COVER:
		set_cell(p, BlockCatalog.BRICK)
	for p in MAGMA_BRICKS:
		set_cell(p, BlockCatalog.BRICK)
	set_cell(NEST_AT, BlockCatalog.NEST_ROCK)


func _read_dir() -> Vector2i:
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


func _cast(skill: String) -> void:
	if _fox == null:
		return
	if skill != "heat_ward" and (_busy or _fox.moving):
		return
	match skill:
		"flame_dash":
			_cast_dash()
		"fireball":
			_cast_fireball()
		"magma_fall":
			_cast_magma()
		"fire_line":
			_cast_line()
		"flame_bite":
			_cast_bite()
		"heat_ward":
			_cast_ward()


func occupancy() -> Array:
	return _occupied.duplicate()


func _set_occupancy(cells: Array) -> void:
	_occupied = []
	var seen := {}
	for p in cells:
		var c: Vector3i = p
		var key := "%d,%d,%d" % [c.x, c.y, c.z]
		if seen.has(key):
			continue
		seen[key] = true
		_occupied.append(c)


func _stands_on_occupied(who: Vector3i) -> bool:
	for p in _occupied:
		var c: Vector3i = p
		if c.x == who.x and c.z == who.z:
			return true
	return false


func _hit_occupancy(dmg: float, skip_fox: bool) -> void:
	if _fox and not skip_fox and _stands_on_occupied(_fox.cell):
		_fox.hurt(dmg)
	if _turtle and _stands_on_occupied(_turtle.cell):
		_turtle.hurt(dmg)
	_refresh_hud()


func _refresh_hud() -> void:
	if _status == null:
		return
	var fox_hp := 0
	var tur_hp := 0
	if _fox:
		fox_hp = int(round(_fox.hp))
	if _turtle:
		tur_hp = int(round(_turtle.hp))
	_status.text = "occupancy %d cells   Kitsu hp %d   Boulder hp %d" % [_occupied.size(), fox_hp, tur_hp]


func _cast_dash() -> void:
	var path: Array = _dash_path(_fox.cell, _fox.facing)
	var spine: Array = _facing_spine(_fox.cell, _fox.facing)
	_apply_dash(path)
	_scorch_many(_widen(spine))
	_set_occupancy(spine)
	_hit_occupancy(DMG_DASH, true)
	_note("flame_dash: %d cells" % spine.size())
	_fx.show_cells(self, spine, 1.4, false)
	if path.is_empty():
		return
	_busy = true
	_fox.moving = true
	var tw := create_tween()
	for p in path:
		var cell: Vector3i = p
		tw.tween_property(_fox, "global_position", _fox.origin(cell), DASH_STEP_SEC)
	tw.finished.connect(func() -> void:
		var last: Vector3i = path[path.size() - 1]
		_fox.place(last)
		_fox.moving = false
		_busy = false
	)


func _cast_fireball() -> void:
	var start := _fox.cell + Vector3i(_fox.facing.x, 0, _fox.facing.y)
	if not _in_bounds(start):
		_note("fireball: out of yard")
		return
	if cell_type(start) == BlockCatalog.BRICK:
		_set_occupancy([start])
		_fx.burst(self, start)
		_note("fireball died on brick")
		return
	_busy = true
	_ball = _fx.fireball(self, start, _fox.facing)
	_scorch_floor(start)
	_set_occupancy([start])
	_hit_occupancy(DMG_BALL, true)
	_note("fireball")
	_step_ball(start, _fox.facing, 1)


func _step_ball(cell: Vector3i, facing: Vector2i, step: int) -> void:
	var nxt := _next_ball_cell(cell, facing, step)
	if not _in_bounds(nxt) or step >= BALL_MAX:
		_end_ball("fireball faded")
		return
	if cell_type(nxt) == BlockCatalog.BRICK:
		_set_occupancy([nxt])
		if _ball:
			_fx.burst(self, nxt)
		_end_ball("fireball died on brick")
		return
	if cell_type(nxt) == BlockCatalog.NEST_ROCK:
		_end_ball("fireball faded")
		return
	if _ball:
		var tw := create_tween()
		tw.tween_property(_ball, "global_position", _fx.origin(nxt), BALL_STEP_SEC)
		tw.finished.connect(func() -> void:
			_scorch_floor(nxt)
			_set_occupancy([nxt])
			_hit_occupancy(DMG_BALL, true)
			_step_ball(nxt, facing, step + 1)
		)
	else:
		_scorch_floor(nxt)
		_set_occupancy([nxt])
		_hit_occupancy(DMG_BALL, true)
		_step_ball(nxt, facing, step + 1)


func _next_ball_cell(cell: Vector3i, facing: Vector2i, step: int) -> Vector3i:
	var straight := cell + Vector3i(facing.x, 0, facing.y)
	if not _in_bounds(straight):
		return straight
	if cell_type(straight) == BlockCatalog.BRICK:
		return straight
	if _brick_ahead(cell, facing, 4) or step % 2 == 1:
		return straight
	var hx := 0
	var hz := 0
	if NEST_AT.x > cell.x:
		hx = 1
	elif NEST_AT.x < cell.x:
		hx = -1
	if NEST_AT.z > cell.z:
		hz = 1
	elif NEST_AT.z < cell.z:
		hz = -1
	var home := Vector3i(cell.x + facing.x + (0 if facing.x != 0 else hx), cell.y, cell.z + facing.y + (0 if facing.y != 0 else hz))
	if _in_bounds(home) and cell_type(home) != BlockCatalog.BRICK and cell_type(home) != BlockCatalog.NEST_ROCK:
		return home
	return straight


func _brick_ahead(cell: Vector3i, facing: Vector2i, n: int) -> bool:
	var p := cell
	for _i in n:
		p = Vector3i(p.x + facing.x, p.y, p.z + facing.y)
		if not _in_bounds(p):
			return false
		if cell_type(p) == BlockCatalog.BRICK:
			return true
	return false


func _end_ball(msg: String) -> void:
	if _ball:
		_ball.queue_free()
		_ball = null
	_busy = false
	_note(msg)


func _cast_magma() -> void:
	var cells: Array = _blob_cells(_fox.cell, _fox.facing)
	_apply_magma(cells)
	_set_occupancy(cells)
	_hit_occupancy(DMG_MAGMA, false)
	_fx.show_cells(self, cells, 1.6, true)
	_note("magma_fall: %d cells" % cells.size())


func _cast_line() -> void:
	var cells: Array = _line_cells(_fox.cell, _fox.facing)
	_apply_line(cells)
	_set_occupancy(cells)
	_hit_occupancy(DMG_LINE, true)
	_fx.show_cells(self, cells, 1.8, true)
	_note("fire_line: %d cells" % cells.size())


func _cast_bite() -> void:
	var t := _fox.cell + Vector3i(_fox.facing.x, 0, _fox.facing.y)
	_apply_bite(t)
	if _in_bounds(t):
		_set_occupancy([t])
		_hit_occupancy(DMG_BITE, true)
		_fx.show_cells(self, [t], 0.45, false)
	else:
		_set_occupancy([])
	_note("flame_bite neighbor")


func _cast_ward() -> void:
	var cells: Array = _ward_cells(_fox.cell)
	_set_occupancy(cells)
	_hit_occupancy(DMG_WARD, true)
	_fx.show_cells(self, cells, WARD_LIFE, true)
	_note("heat_ward: %d cells" % cells.size())


func _dash_path(from: Vector3i, facing: Vector2i) -> Array:
	var path: Array = []
	var p := from
	for _i in DASH_LEN:
		var n := Vector3i(p.x + facing.x, p.y, p.z + facing.y)
		if not _in_bounds(n):
			break
		var t := cell_type(n)
		if t == BlockCatalog.NEST_ROCK:
			break
		if t == BlockCatalog.BRICK:
			path.append(n)
			p = n
			continue
		if is_solid(n):
			break
		path.append(n)
		p = n
	return path


func _apply_dash(path: Array) -> void:
	for p in path:
		var cell: Vector3i = p
		if cell_type(cell) == BlockCatalog.BRICK:
			set_cell(cell, BlockCatalog.MELTED)
		_scorch_floor(cell)


func _blob_cells(from: Vector3i, facing: Vector2i) -> Array:
	var c := Vector3i(from.x + facing.x, from.y, from.z + facing.y)
	var out: Array = []
	for dx in range(-MAGMA_RAD, MAGMA_RAD + 1):
		for dz in range(-MAGMA_RAD, MAGMA_RAD + 1):
			var p := Vector3i(c.x + dx, c.y, c.z + dz)
			if _in_bounds(p) and cell_type(p) != BlockCatalog.NEST_ROCK:
				out.append(p)
	return out


func _apply_magma(cells: Array) -> void:
	for p in cells:
		var cell: Vector3i = p
		if cell_type(cell) == BlockCatalog.NEST_ROCK:
			continue
		if cell_type(cell) == BlockCatalog.BRICK:
			set_cell(cell, BlockCatalog.MELTED)
		_scorch_floor(cell)


func _facing_spine(from: Vector3i, facing: Vector2i) -> Array:
	var out: Array = []
	var p := from
	for _i in maxi(SX, SZ):
		p = Vector3i(p.x + facing.x, from.y, p.z + facing.y)
		if not _in_bounds(p):
			break
		if cell_type(p) == BlockCatalog.NEST_ROCK:
			break
		out.append(p)
	return out


func _widen(spine: Array) -> Array:
	var out: Array = []
	var seen := {}
	for p in spine:
		var cell: Vector3i = p
		var key := "%d,%d" % [cell.x, cell.z]
		if not seen.has(key):
			seen[key] = true
			out.append(cell)
		for s in [-1, 1]:
			var q := Vector3i(cell.x + s, cell.y, cell.z)
			var q2 := Vector3i(cell.x, cell.y, cell.z + s)
			for cand in [q, q2]:
				var ck := "%d,%d" % [cand.x, cand.z]
				if seen.has(ck) or not _in_bounds(cand):
					continue
				if cell_type(cand) == BlockCatalog.NEST_ROCK:
					continue
				seen[ck] = true
				out.append(cand)
	return out


func _scorch_many(cells: Array) -> void:
	for p in cells:
		_scorch_floor(p)


func _ward_cells(from: Vector3i) -> Array:
	var out: Array = []
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var p := Vector3i(from.x + dx, from.y, from.z + dz)
			if _in_bounds(p) and cell_type(p) != BlockCatalog.NEST_ROCK:
				out.append(p)
	return out


func _line_cells(from: Vector3i, facing: Vector2i) -> Array:
	var out: Array = []
	for i in range(1, LINE_LEN + 1):
		var p := Vector3i(from.x + facing.x * i, from.y, from.z + facing.y * i)
		if not _in_bounds(p):
			break
		if cell_type(p) == BlockCatalog.BRICK:
			break
		out.append(p)
	return out


func _apply_line(cells: Array) -> void:
	for p in cells:
		_scorch_floor(p)


func _apply_bite(cell: Vector3i) -> void:
	if not _in_bounds(cell):
		return
	_scorch_floor(cell)


func _scorch_floor(p: Vector3i) -> void:
	var fl := Vector3i(p.x, 0, p.z)
	if not _in_bounds(fl):
		return
	var t := cell_type(fl)
	if t == BlockCatalog.DIRT or t == BlockCatalog.SCORCH:
		set_cell(fl, BlockCatalog.SCORCH)


func _in_bounds(p: Vector3i) -> bool:
	return p.x >= 0 and p.z >= 0 and p.x < SX and p.z < SZ


func _note(msg: String) -> void:
	printerr("va-skills3d: %s" % msg)
	_refresh_hud()
	if _status and _occupied.is_empty():
		_status.text = msg


func _want_test() -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--skills-test":
			return true
	return str(OS.get_environment("VA_SKILLS_TEST")).to_lower() in ["1", "true", "yes", "on"]


func _want_shot() -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--skills-shot":
			return true
	return false


func _want_demo() -> bool:
	for a in OS.get_cmdline_user_args():
		if str(a) == "--skills-demo":
			return true
	return false


func _tick_demo() -> void:
	_test_frames += 1
	match _test_frames:
		10:
			_save_proof("skills3d-spawn.png")
			_fox.place(FOX_SPAWN)
			_fox.face(0, -1)
			_cast("flame_dash")
		18:
			_save_proof("skills3d-dash.png")
		36:
			_fox.place(FOX_SPAWN)
			_fox.face(0, -1)
			_busy = false
			_fox.moving = false
			_cast("fireball")
		52:
			_save_proof("skills3d-fireball.png")
		78:
			_fox.place(Vector3i(7, 1, 9))
			_fox.face(1, 0)
			_busy = false
			_cast("magma_fall")
		86:
			_save_proof("skills3d-magma.png")
		100:
			_fox.place(Vector3i(6, 1, 10))
			_fox.face(1, 0)
			_busy = false
			_cast("fire_line")
		108:
			_save_proof("skills3d-line.png")
		122:
			_fox.place(Vector3i(6, 1, 10))
			_fox.face(-1, 0)
			_busy = false
			_cast("flame_bite")
		128:
			_save_proof("skills3d-bite.png")
		140:
			_fox.place(FOX_SPAWN)
			_fox.face(0, 1)
			_busy = false
			_cast("heat_ward")
		148:
			_save_proof("skills3d-ward.png")
			print("SKILLS3D_DEMO")
			get_tree().quit(0)


func _logic_test() -> String:
	for id in [BlockCatalog.DIRT, BlockCatalog.BRICK, BlockCatalog.MELTED, BlockCatalog.SCORCH, BlockCatalog.NEST_ROCK]:
		if _catalog.item_id(id) < 0:
			return "missing item %s" % id
	if _fox.has_billboard():
		return "fox is a billboard"
	var probe := _fx.show_cells(self, [Vector3i(2, 1, 2)], 0.2, false)
	if probe == null or not _has_box_mesh(probe):
		return "skill fx is not cube language"
	if _has_quad_mesh(probe):
		return "skill fx still uses irregular plates"
	probe.queue_free()
	if _cam.get_parent() == _fox:
		return "camera parented to fox"
	if _fox.cell != FOX_SPAWN:
		return "fox not at spawn"
	if cell_type(FOX_SPAWN) != BlockCatalog.AIR:
		return "fox not in air"
	if cell_type(Vector3i(FOX_SPAWN.x, 0, FOX_SPAWN.z)) != BlockCatalog.DIRT:
		return "spawn floor not dirt"
	if cell_type(DASH_BRICK) != BlockCatalog.BRICK:
		return "dash brick missing"
	if cell_type(BALL_WALL) != BlockCatalog.BRICK:
		return "fireball wall missing"
	if cell_type(NEST_AT) != BlockCatalog.NEST_ROCK:
		return "nest_rock missing"
	if cell_type(COVER[0]) != BlockCatalog.BRICK:
		return "cover brick missing"
	var biomes := {}
	for x in SX:
		for z in SZ:
			var t := cell_type(Vector3i(x, 0, z))
			biomes[t] = true
	if biomes.has(BlockCatalog.CRACKED) or biomes.has(BlockCatalog.MUD) or biomes.has(BlockCatalog.RIM):
		return "yard should not be the biome picker"
	if not biomes.has(BlockCatalog.DIRT):
		return "yard floor missing dirt"
	var blocked := resolve_step(Vector3i(2, 1, 9), -1, 0)
	if blocked != Vector3i(2, 1, 9):
		return "walked through 2-high cover dest=%s" % blocked
	_fox.place(FOX_SPAWN)
	_fox.face(0, -1)
	var path: Array = _dash_path(_fox.cell, _fox.facing)
	if path.is_empty():
		return "dash path empty"
	var hit := false
	for p in path:
		if p == DASH_BRICK:
			hit = true
	if not hit:
		return "dash path missed brick %s" % str(path)
	_apply_dash(path)
	var spine: Array = _facing_spine(_fox.cell, _fox.facing)
	if spine.size() < 8:
		return "dash trench too short %d" % spine.size()
	_scorch_many(_widen(spine))
	_set_occupancy(spine)
	if not _occupancy_is_cells(occupancy()):
		return "dash occupancy is not a Vector3i list"
	if occupancy().size() < 8:
		return "dash occupancy too small %d" % occupancy().size()
	if cell_type(DASH_BRICK) != BlockCatalog.MELTED:
		return "dash did not open a brick gap"
	if is_solid(DASH_BRICK):
		return "melted gap still solid"
	var through := resolve_step(Vector3i(4, 1, 9), 0, -1)
	if through != DASH_BRICK:
		return "cannot walk dash gap dest=%s" % through
	if cell_type(Vector3i(4, 0, 8)) != BlockCatalog.SCORCH:
		return "dash did not scorch dirt"
	if not is_standable(Vector3i(4, 0, 8)):
		return "scorch should be a standable state"
	var scorched_trench := 0
	for p in spine:
		var cell: Vector3i = p
		if cell_type(Vector3i(cell.x, 0, cell.z)) == BlockCatalog.SCORCH:
			scorched_trench += 1
	if scorched_trench < 6:
		return "dash trench did not occupy many cells %d" % scorched_trench
	set_cell(BALL_WALL, BlockCatalog.BRICK)
	_fox.place(FOX_SPAWN)
	_fox.face(0, -1)
	if cell_type(BALL_WALL) != BlockCatalog.BRICK:
		return "fireball wall gone before shot"
	var cur := FOX_SPAWN + Vector3i(0, 0, -1)
	var died := false
	for _i in BALL_MAX:
		var nxt := cur + Vector3i(0, 0, -1)
		if not _in_bounds(nxt):
			break
		if cell_type(nxt) == BlockCatalog.BRICK:
			died = true
			break
		cur = nxt
	if not died:
		return "fireball did not meet a brick"
	if cell_type(BALL_WALL) != BlockCatalog.BRICK:
		return "fireball must not melt intact brick"
	_set_occupancy([cur])
	if occupancy().size() != 1:
		return "fireball occupancy must be one cell"
	if typeof(occupancy()[0]) != TYPE_VECTOR3I:
		return "fireball occupancy is not Vector3i"
	_fox.place(Vector3i(7, 1, 9))
	_fox.face(1, 0)
	var blob: Array = _blob_cells(_fox.cell, _fox.facing)
	if blob.size() < 12:
		return "magma storm too small %d" % blob.size()
	_apply_magma(blob)
	_set_occupancy(blob)
	if not _occupancy_is_cells(occupancy()):
		return "magma occupancy is not a Vector3i list"
	if occupancy().size() < 12:
		return "magma occupancy too small %d" % occupancy().size()
	var hp0 := _fox.hp
	_fox.place(blob[0])
	_hit_occupancy(DMG_MAGMA, false)
	if _fox.hp >= hp0:
		return "standing on occupied cell did not apply hp"
	var melted := 0
	for p in MAGMA_BRICKS:
		if cell_type(p) == BlockCatalog.MELTED:
			melted += 1
	if melted < 1:
		return "magma did not melt brick"
	if cell_type(Vector3i(8, 0, 8)) != BlockCatalog.SCORCH:
		return "magma did not scorch dirt"
	_fox.place(Vector3i(6, 1, 10))
	_fox.face(1, 0)
	var line: Array = _line_cells(_fox.cell, _fox.facing)
	if line.size() < 6:
		return "fire_line too short %d" % line.size()
	_apply_line(line)
	_set_occupancy(line)
	if not _occupancy_is_cells(occupancy()):
		return "fire_line occupancy is not a Vector3i list"
	if occupancy().size() < 6:
		return "fire_line occupancy too small %d" % occupancy().size()
	var scorched := 0
	for p in line:
		var cell: Vector3i = p
		if cell_type(Vector3i(cell.x, 0, cell.z)) == BlockCatalog.SCORCH:
			scorched += 1
	if scorched < 6:
		return "fire_line did not scorch a long line"
	_fox.place(Vector3i(6, 1, 10))
	_fox.face(-1, 0)
	var bite := Vector3i(5, 1, 10)
	_apply_bite(bite)
	_set_occupancy([bite])
	if occupancy().size() != 1 or typeof(occupancy()[0]) != TYPE_VECTOR3I:
		return "bite occupancy must be one Vector3i"
	if cell_type(Vector3i(5, 0, 10)) != BlockCatalog.SCORCH:
		return "flame_bite did not scorch neighbor floor"
	var ward: Array = _ward_cells(FOX_SPAWN)
	_set_occupancy(ward)
	if occupancy().size() < 5:
		return "ward occupancy too small %d" % occupancy().size()
	if not _occupancy_is_cells(occupancy()):
		return "ward occupancy is not a Vector3i list"
	if cell_type(NEST_AT) != BlockCatalog.NEST_ROCK:
		return "nest_rock was overwritten"
	_fox.place(FOX_SPAWN)
	_fox.face(0, -1)
	return ""


func _occupancy_is_cells(cells: Array) -> bool:
	if cells.is_empty():
		return false
	for p in cells:
		if typeof(p) != TYPE_VECTOR3I:
			return false
	return true


func _has_box_mesh(n: Node) -> bool:
	if n is MeshInstance3D:
		if (n as MeshInstance3D).mesh is BoxMesh:
			return true
	for c in n.get_children():
		if _has_box_mesh(c):
			return true
	return false


func _has_quad_mesh(n: Node) -> bool:
	if n is MeshInstance3D:
		if (n as MeshInstance3D).mesh is QuadMesh:
			return true
	for c in n.get_children():
		if _has_quad_mesh(c):
			return true
	return false


func _save_proof(fname: String) -> void:
	var tex := get_viewport().get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img == null or img.get_width() < 2:
		return
	var path := "/tmp/%s" % fname
	img.save_png(path)
	printerr("va-skills3d: wrote %s" % path)
