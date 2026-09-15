class_name PixelVfx
extends RefCounted

## Hard-pixel VFX helpers. Nearest filter, whole-pixel positions. No bilinear.


static func snap(p: Vector2) -> Vector2:
	return Vector2(roundf(p.x), roundf(p.y))


static func hard_tex(color: Color, size: int = 3) -> Texture2D:
	var s := maxi(1, size)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var mid := (s - 1) * 0.5
	for y in s:
		for x in s:
			var dx := absf(x - mid)
			var dy := absf(y - mid)
			if dx + dy <= mid + 0.01:
				img.set_pixel(x, y, color)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


static func dirt_tile(size: int, seed: int, base: Color) -> Image:
	var s := maxi(8, size)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var n := _hash2(x + seed * 17, y + seed * 9)
			var d := (n % 5) * 0.035
			var c := Color(
				clampf(base.r + d - 0.05, 0.0, 1.0),
				clampf(base.g + d * 0.7 - 0.04, 0.0, 1.0),
				clampf(base.b + d * 0.4 - 0.03, 0.0, 1.0),
				1.0
			)
			if n % 23 == 0:
				c = c.darkened(0.18)
			elif n % 29 == 0:
				c = c.lightened(0.08)
			img.set_pixel(x, y, c)
	return img


static func wall_tex(size: Vector2, shade: float = 0.0, face: bool = false) -> Texture2D:
	var w := maxi(8, int(round(size.x)))
	var h := maxi(8, int(round(size.y)))
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var mortar := Color(0.18, 0.11, 0.07, 1).darkened(clampf(shade * 0.4, 0.0, 0.5))
	var brick_a := Color(0.52, 0.36, 0.22, 1).darkened(shade)
	var brick_b := Color(0.44, 0.30, 0.18, 1).darkened(shade)
	var brick_c := Color(0.38, 0.26, 0.16, 1).darkened(shade)
	var bw := 10 if face else 8
	var bh := 8 if face else 6
	for y in h:
		var depth := (float(y) / float(maxi(1, h - 1))) if face else 0.0
		for x in w:
			var row := y / bh
			var shift := (row % 2) * (bw / 2)
			var on_mortar := (y % bh == 0) or ((x + shift) % bw == 0)
			if on_mortar:
				img.set_pixel(x, y, mortar)
			else:
				var n := _hash2(x / bw + shift, row)
				var c := brick_a
				if n % 3 == 1:
					c = brick_b
				elif n % 3 == 2:
					c = brick_c
				if n % 11 == 0:
					c = c.darkened(0.12)
				if face:
					c = c.darkened(depth * 0.28)
				img.set_pixel(x, y, c)
	# 1px rim so segments read as blocks when they meet.
	for x in w:
		img.set_pixel(x, 0, mortar)
		img.set_pixel(x, h - 1, mortar)
	for y in h:
		img.set_pixel(0, y, mortar)
		img.set_pixel(w - 1, y, mortar)
	return ImageTexture.create_from_image(img)


static func blob_tex(size: int, seed: int, color: Color) -> Texture2D:
	var s := maxi(5, size)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var mid := (s - 1) * 0.5
	for y in s:
		for x in s:
			var dx := (x - mid) / mid
			var dy := (y - mid) / mid
			var n := (_hash2(x + seed * 13, y + seed * 7) % 100) / 100.0
			var d := dx * dx * 0.82 + dy * dy * 1.18 + (n - 0.5) * 0.42
			if d <= 1.0:
				var t := 1.0 - d
				var c := color.lightened(t * 0.22)
				if n > 0.84:
					c = Color(1.0, 0.92, 0.45, color.a)
				elif n < 0.12:
					c = c.darkened(0.22)
				c.a = color.a * clampf(0.55 + t * 0.45, 0.0, 1.0)
				img.set_pixel(x, y, c)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


static func brick_chip_tex(seed: int) -> Texture2D:
	var w := 5 + (seed % 3)
	var h := 3 + ((seed / 3) % 3)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base := Color(0.50, 0.32, 0.16, 1).darkened((seed % 5) * 0.04)
	for y in h:
		for x in w:
			var n := _hash2(x + seed, y + seed * 5)
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				img.set_pixel(x, y, base.darkened(0.25))
			elif n % 7 == 0:
				img.set_pixel(x, y, base.lightened(0.12))
			else:
				img.set_pixel(x, y, base)
	return ImageTexture.create_from_image(img)


static func burst(parent: Node, pos: Vector2, fire: bool = true, amount: int = 14, life: float = 0.28) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "PixelBurst"
	p.position = snap(pos)
	p.z_as_relative = false
	p.z_index = int(pos.y) + 12
	p.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	p.texture = hard_tex(Color(1, 0.85, 0.35, 1) if fire else Color(0.78, 0.68, 0.48, 1), 3)
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.initial_velocity_min = 28.0
	p.initial_velocity_max = 90.0
	p.gravity = Vector2(0, 240)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.2
	if fire:
		p.color = Color(1.0, 0.45, 0.12, 1)
		p.color_ramp = _fire_ramp()
	else:
		p.color = Color(0.7, 0.6, 0.45, 0.9)
	parent.add_child(p)
	p.emitting = true
	p.restart()
	_free_later(parent, p, life + 0.08)
	return p


static func ember_trail(host: Node2D) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "EmberTrail"
	p.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	p.texture = hard_tex(Color(1.0, 0.55, 0.16, 1), 2)
	p.emitting = false
	p.one_shot = false
	p.amount = 18
	p.lifetime = 0.30
	p.explosiveness = 0.05
	p.direction = Vector2(0, 1)
	p.spread = 50.0
	p.initial_velocity_min = 8.0
	p.initial_velocity_max = 28.0
	p.gravity = Vector2(0, 80)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 1.8
	p.color = Color(1.0, 0.4, 0.1, 0.95)
	p.local_coords = false
	p.z_index = 6
	p.position = Vector2(0, 6)
	host.add_child(p)
	return p


static func dust_burst(parent: Node, pos: Vector2) -> CPUParticles2D:
	return burst(parent, pos, false, 8, 0.32)


static func magma_pool(parent: Node, origin: Vector2, radius: float, life: float) -> Node2D:
	# Pixel blobs + welling particles. Not a filled rectangle overlay.
	var root := Node2D.new()
	root.name = "MagmaPool"
	root.position = snap(origin)
	root.z_as_relative = false
	root.z_index = int(origin.y) + 4
	parent.add_child(root)
	var well := CPUParticles2D.new()
	well.name = "Well"
	well.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	well.texture = hard_tex(Color(1.0, 0.62, 0.18, 1), 3)
	well.emitting = false
	well.one_shot = false
	well.amount = 36
	well.lifetime = 0.72
	well.explosiveness = 0.12
	well.direction = Vector2(0, -1)
	well.spread = 48.0
	well.initial_velocity_min = 28.0
	well.initial_velocity_max = 96.0
	well.gravity = Vector2(0, 40)
	well.scale_amount_min = 1.0
	well.scale_amount_max = 2.4
	well.color = Color(1.0, 0.38, 0.08, 1)
	well.color_ramp = _fire_ramp()
	well.z_index = 2
	root.add_child(well)
	well.emitting = true
	well.restart()
	var nblobs := 9
	var tree := parent.get_tree()
	for i in nblobs:
		var spr := Sprite2D.new()
		spr.name = "Blob%d" % i
		var sz := 7 + (i % 5) * 3
		var hot := Color(1.0, 0.28 + (i % 4) * 0.08, 0.05, 0.96)
		spr.texture = blob_tex(sz, 21 + i * 17, hot)
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.centered = true
		spr.z_index = 1
		var ang := i * TAU / float(nblobs) + 0.2
		spr.position = Vector2(cos(ang), sin(ang) * 0.45) * 4.0
		spr.scale = Vector2(0.18, 0.18)
		root.add_child(spr)
		if tree:
			var dest := Vector2(cos(ang), sin(ang) * 0.52) * (radius * (0.28 + (i % 5) * 0.09))
			var tw := tree.create_tween()
			tw.tween_property(spr, "position", dest, 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(spr, "scale", Vector2.ONE * (0.85 + (i % 3) * 0.22), 0.34)
	if tree:
		var fade := tree.create_tween()
		fade.tween_interval(maxf(0.18, life - 0.42))
		fade.tween_property(root, "modulate:a", 0.0, 0.38)
		fade.tween_callback(func() -> void:
			well.emitting = false
		)
	_free_later(parent, root, life + 0.28)
	return root


static func fire_line(parent: Node, a: Vector2, b: Vector2, width: float, life: float) -> Node2D:
	var root := Node2D.new()
	root.name = "FireLine"
	root.z_as_relative = false
	root.z_index = int((a.y + b.y) * 0.5) + 4
	parent.add_child(root)
	var sa := snap(a)
	var sb := snap(b)
	var core := Line2D.new()
	core.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	core.width = clampf(width, 3.0, 18.0)
	core.default_color = Color(1.0, 0.38, 0.08, 0.85)
	core.antialiased = false
	core.joint_mode = Line2D.LINE_JOINT_SHARP
	core.begin_cap_mode = Line2D.LINE_CAP_BOX
	core.end_cap_mode = Line2D.LINE_CAP_BOX
	core.points = PackedVector2Array([sa, snap((sa + sb) * 0.5 + Vector2(0, 1)), sb])
	root.add_child(core)
	var n := 8
	for i in n:
		var t := (i + 0.5) / float(n)
		var at := sa.lerp(sb, t)
		var spr := Sprite2D.new()
		spr.texture = blob_tex(6 + (i % 3) * 2, 70 + i * 8, Color(1.0, 0.40 + (i % 3) * 0.08, 0.08, 0.95))
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.centered = true
		spr.position = at + Vector2((i % 3) - 1, (i % 2) * 2 - 1)
		root.add_child(spr)
		burst(parent, at, true, 3, 0.20)
	var tw := parent.get_tree().create_tween()
	tw.tween_interval(maxf(0.2, life - 0.35))
	tw.tween_property(root, "modulate:a", 0.0, 0.3)
	_free_later(parent, root, life + 0.15)
	return root


static func heat_ward(host: Node2D, secs: float) -> Node2D:
	var old := host.get_node_or_null("HeatWard")
	if old:
		old.queue_free()
	var n := Node2D.new()
	n.name = "HeatWard"
	n.z_index = 8
	host.add_child(n)
	var ring := CPUParticles2D.new()
	ring.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ring.texture = hard_tex(Color(1.0, 0.72, 0.22, 1), 2)
	ring.emitting = false
	ring.amount = 22
	ring.lifetime = 0.42
	ring.explosiveness = 0.05
	ring.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	ring.emission_sphere_radius = 20.0
	ring.direction = Vector2(0, -1)
	ring.spread = 180.0
	ring.initial_velocity_min = 4.0
	ring.initial_velocity_max = 18.0
	ring.gravity = Vector2(0, -28)
	ring.scale_amount_min = 1.0
	ring.scale_amount_max = 1.8
	ring.color = Color(1.0, 0.48, 0.12, 0.9)
	ring.color_ramp = _fire_ramp()
	n.add_child(ring)
	ring.emitting = true
	for i in 6:
		var spr := Sprite2D.new()
		spr.texture = blob_tex(9, 40 + i * 9, Color(1.0, 0.46, 0.1, 0.92))
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.centered = true
		var ang := i * TAU / 6.0
		spr.position = Vector2(cos(ang), sin(ang) * 0.85) * 22.0
		n.add_child(spr)
	var tw := host.get_tree().create_tween()
	var nloops := maxi(2, int(round(secs / 0.36)))
	tw.set_loops(nloops)
	tw.tween_property(n, "modulate:a", 0.42, 0.18)
	tw.tween_property(n, "modulate:a", 1.0, 0.18)
	_free_later(host, n, secs)
	return n


static func melt_bricks(host: Node, wall: Node2D) -> void:
	if host == null or wall == null:
		return
	var stamp := wall.get_node_or_null("Stamp")
	var cap := wall.get_node_or_null("Cap")
	var face := wall.get_node_or_null("Face")
	var side := wall.get_node_or_null("Side")
	var tree := host.get_tree()
	if tree == null:
		return
	var tw := tree.create_tween()
	tw.set_parallel(true)
	if stamp:
		tw.tween_property(stamp, "modulate", Color(1.0, 0.42, 0.12, 0.92), 0.32)
	if cap:
		tw.tween_property(cap, "modulate", Color(1.0, 0.32, 0.06, 0.88), 0.38)
		tw.tween_property(cap, "scale", Vector2(1.02, 0.62), 0.48).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if face:
		tw.tween_property(face, "modulate", Color(1.0, 0.22, 0.04, 0.92), 0.32)
		tw.tween_property(face, "scale:y", 0.16, 0.52).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if side:
		tw.tween_property(side, "modulate", Color(0.92, 0.20, 0.05, 0.78), 0.36)
		tw.tween_property(side, "scale:y", 0.20, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var origin: Vector2 = wall.global_position + Vector2(0, 10)
	_brick_fall(host, origin)
	burst(host, origin, true, 10, 0.32)


static func gap_bricks(host: Node, wall: Node2D) -> void:
	if host == null or wall == null:
		return
	var stamp := wall.get_node_or_null("Stamp")
	var cap := wall.get_node_or_null("Cap")
	var face := wall.get_node_or_null("Face")
	var side := wall.get_node_or_null("Side")
	var tree := host.get_tree()
	if tree == null:
		return
	var tw := tree.create_tween()
	tw.set_parallel(true)
	if stamp:
		tw.tween_property(stamp, "modulate", Color(0.78, 0.58, 0.42, 0.92), 0.22)
	if cap:
		tw.tween_property(cap, "modulate", Color(0.62, 0.44, 0.30, 0.72), 0.22)
		tw.tween_property(cap, "scale:y", 0.55, 0.28)
	if face:
		tw.tween_property(face, "modulate:a", 0.32, 0.24)
		tw.tween_property(face, "scale:y", 0.38, 0.3)
	if side:
		tw.tween_property(side, "modulate:a", 0.4, 0.24)
	dust_burst(host, wall.global_position)
	burst(host, wall.global_position, true, 8, 0.24)
	_brick_fall(host, wall.global_position + Vector2(0, 8))


static func attach_brick_box(n: Node2D, cap_size: Vector2, side: String = "s", face_h: float = 24.0, shade: float = 0.0, side_w: float = 12.0) -> void:
	if n == null:
		return
	var sz := Vector2(maxf(8.0, cap_size.x), maxf(8.0, cap_size.y))
	var cap := Sprite2D.new()
	cap.name = "Cap"
	cap.texture = wall_tex(sz, shade, false)
	cap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	cap.centered = true
	cap.z_index = 0
	n.add_child(cap)
	var face_w := sz.x
	if side == "s":
		face_w = sz.x + side_w * 2.0
	var face := Sprite2D.new()
	face.name = "Face"
	face.texture = wall_tex(Vector2(face_w, maxf(8.0, face_h)), clampf(shade + 0.28, 0.0, 0.7), true)
	face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	face.centered = false
	face.position = Vector2(-face_w * 0.5, sz.y * 0.5)
	face.z_index = 2
	n.add_child(face)
	if side == "e" or side == "w":
		var side_h: float = sz.y + face_h
		var side_spr := Sprite2D.new()
		side_spr.name = "Side"
		side_spr.texture = wall_tex(Vector2(side_w, side_h), clampf(shade + 0.16, 0.0, 0.6), true)
		side_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		side_spr.centered = false
		if side == "w":
			side_spr.position = Vector2(-sz.x * 0.5 - side_w, -sz.y * 0.5)
		else:
			side_spr.position = Vector2(sz.x * 0.5, -sz.y * 0.5)
		side_spr.z_index = 1
		n.add_child(side_spr)


static func soften_bricks(n: Node2D) -> void:
	if n == null:
		return
	var wet := Color(0.34, 0.42, 0.22, 1.0)
	for child_name in ["Stamp", "Cap", "Face", "Side", "Well"]:
		var s = n.get_node_or_null(child_name)
		if s:
			s.modulate = wet
	var face := n.get_node_or_null("Face")
	if face:
		face.scale.y = 0.72
	n.set_meta("softened", true)


static func dry_bricks(n: Node2D) -> void:
	if n == null:
		return
	for child_name in ["Stamp", "Cap", "Face", "Side", "Well"]:
		var s = n.get_node_or_null(child_name)
		if s:
			s.modulate = Color(0.78, 0.62, 0.40, 1.0)
	var face := n.get_node_or_null("Face")
	if face:
		face.scale.y = 1.0
	n.set_meta("softened", false)


static func smash_bricks(host: Node, n: Node2D) -> void:
	if n == null:
		return
	gap_bricks(host, n)
	n.set_meta("smashed", true)


static func scorch_ground(parent: Node, a: Vector2, b: Vector2, width: float = 12.0) -> void:
	if parent == null:
		return
	var sa := snap(a)
	var sb := snap(b)
	var span := maxf(1.0, sa.distance_to(sb))
	var n := clampi(int(span / 10.0) + 3, 4, 18)
	var w := clampi(int(round(width)), 6, 22)
	for i in n:
		var t := (i + 0.5) / float(n)
		var at := sa.lerp(sb, t)
		var spr := Sprite2D.new()
		spr.name = "Scorch%d" % i
		var tile := dirt_tile(w, 90 + i * 11, Color(0.22, 0.12, 0.08, 1))
		spr.texture = ImageTexture.create_from_image(tile)
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.centered = true
		spr.z_as_relative = false
		spr.z_index = int(at.y) - 6
		spr.position = snap(at + Vector2((i % 3) - 1, (i % 2)))
		spr.modulate = Color(0.55, 0.22, 0.08, 0.92)
		parent.add_child(spr)


static func _brick_fall(parent: Node, origin: Vector2) -> void:
	var at := snap(origin)
	for i in 8:
		var chip := Sprite2D.new()
		chip.texture = brick_chip_tex(11 + i * 5)
		chip.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		chip.centered = true
		chip.z_as_relative = false
		chip.z_index = int(at.y) + 11
		chip.position = at + Vector2((i % 4) * 5 - 8, (i / 4) * 3 - 2)
		parent.add_child(chip)
		var tree := parent.get_tree()
		if tree == null:
			continue
		var dest := chip.position + Vector2((i % 5) * 7 - 14, 18 + (i % 3) * 10)
		var tw := tree.create_tween()
		tw.tween_property(chip, "position", dest, 0.42 + i * 0.02).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(chip, "modulate:a", 0.0, 0.42)
		tw.parallel().tween_property(chip, "rotation", (i % 2) * 0.8 - 0.4, 0.42)
		_free_later(parent, chip, 0.55)
	var p := CPUParticles2D.new()
	p.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	p.texture = hard_tex(Color(0.55, 0.32, 0.16, 1), 3)
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 14
	p.lifetime = 0.4
	p.direction = Vector2(0, 1)
	p.spread = 70.0
	p.initial_velocity_min = 20.0
	p.initial_velocity_max = 70.0
	p.gravity = Vector2(0, 260)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.0
	p.color = Color(0.72, 0.28, 0.08, 1)
	p.z_as_relative = false
	p.z_index = int(at.y) + 11
	p.position = at
	parent.add_child(p)
	p.emitting = true
	p.restart()
	_free_later(parent, p, 0.5)


static func _fire_ramp() -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([
		Color(1.0, 0.95, 0.55, 1),
		Color(1.0, 0.4, 0.1, 0.9),
		Color(0.35, 0.08, 0.02, 0.0),
	])
	return g


static func _free_later(host: Node, node: Node, secs: float) -> void:
	if host == null or node == null:
		return
	var tree := host.get_tree()
	if tree == null:
		return
	tree.create_timer(secs).timeout.connect(func() -> void:
		if is_instance_valid(node):
			node.queue_free()
	)


static func _hash2(x: int, y: int) -> int:
	var n := x * 374761393 + y * 668265263
	n = (n ^ (n >> 13)) * 1274126177
	return abs(n)
