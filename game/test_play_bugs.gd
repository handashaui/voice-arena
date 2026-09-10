extends SceneTree

## Headless proof for boot chrome + valley map markers (no mic).
const BootFlowGD := preload("res://boot_flow.gd")
const ValleyMapGD := preload("res://valley_map.gd")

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

	var valley: Node = ValleyMapGD.new()
	root.add_child(valley)
	for id in ["pocket", "yard", "nest", "nest_rock", "lowland", "boulder_zone", "rim"]:
		if valley.find_child(id, true, false) == null:
			fails.append("valley marker %s missing" % id)

	if fails.is_empty():
		print("PLAY_BUGS_TEST_OK")
		return 0
	for f in fails:
		printerr("PLAY_BUGS_TEST_FAIL %s" % f)
	return 1
