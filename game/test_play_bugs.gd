extends SceneTree

## Headless proof for boot chrome + F-bowl map load (no mic).
const BootFlowGD := preload("res://boot_flow.gd")
const WorldGD := preload("res://world.gd")

var _done := false


func _process(_dt: float) -> bool:
	if not _done:
		_done = true
		quit(_run())
	return true


func _run() -> int:
	var fails: PackedStringArray = []
	var boot: Node = BootFlowGD.new()
	root.add_child(boot)

	var plate: Node = boot.find_child("PosterPlate", true, false)
	var title: Node = boot.find_child("PosterTitle", true, false)
	var start: Node = boot.find_child("PosterStart", true, false)
	var name_plate: Node = boot.find_child("SelectPlate", true, false)
	var name_lbl: Node = boot.find_child("SelectName", true, false)
	var hero: Node = boot.find_child("SelectHero", true, false)
	var fight: Node = boot.find_child("SelectFight", true, false)
	if plate == null or title == null or start == null:
		fails.append("poster chrome nodes missing")
	else:
		if plate.position.y > 0.5:
			fails.append("poster plate y=%s want 0" % plate.position.y)
		if title.position.y > 24.0:
			fails.append("poster title y=%s want top" % title.position.y)
		if start.position.y < 480.0:
			fails.append("开始游戏 y=%s should stay low" % start.position.y)
		if title.z_index < plate.z_index:
			fails.append("poster title z under plate")
	if name_plate == null or name_lbl == null or hero == null or fight == null:
		fails.append("select chrome nodes missing")
	else:
		if name_plate.position.y > 0.5:
			fails.append("select name plate y=%s want 0" % name_plate.position.y)
		if name_lbl.position.y > 24.0:
			fails.append("select name y=%s want top" % name_lbl.position.y)
		if name_lbl.position.y + 8.0 >= hero.position.y:
			fails.append("name y=%s under/on hero y=%s" % [name_lbl.position.y, hero.position.y])
		if fight.position.y < 500.0:
			fails.append("出战 y=%s should stay low" % fight.position.y)
		if name_lbl.z_index <= 0:
			fails.append("select name z=%s should sit above portraits" % name_lbl.z_index)

	var world: Node = WorldGD.new()
	var tex: Texture2D = world._load_arena_map()
	if tex == null:
		fails.append("arena map texture is null (ColorRect fallback)")
	else:
		var sz := tex.get_size()
		if sz.x < 1000.0 or sz.y < 600.0:
			fails.append("arena map size %s is not the F bowl" % sz)

	if fails.is_empty():
		print("PLAY_BUGS_TEST_OK")
		return 0
	for f in fails:
		printerr("PLAY_BUGS_TEST_FAIL %s" % f)
	return 1
