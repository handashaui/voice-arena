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


static func wall_tex(size: Vector2) -> Texture2D:
	var w := maxi(8, int(round(size.x)))
	var h := maxi(8, int(round(size.y)))
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var mortar := Color(0.22, 0.14, 0.09, 1)
	var brick_a := Color(0.52, 0.36, 0.22, 1)
	var brick_b := Color(0.44, 0.30, 0.18, 1)
	var brick_c := Color(0.38, 0.26, 0.16, 1)
	var bw := 8
	var bh := 6
	for y in h:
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
				img.set_pixel(x, y, c)
	# 1px rim so segments read as blocks when they meet.
	for x in w:
		img.set_pixel(x, 0, mortar)
		img.set_pixel(x, h - 1, mortar)
	for y in h:
		img.set_pixel(0, y, mortar)
		img.set_pixel(w - 1, y, mortar)
	return ImageTexture.create_from_image(img)


static func burst(parent: Node, pos: Vector2, fire: bool = true, amount: int = 14, life: float = 0.28) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "PixelBurst"
	p.position = snap(pos)
	p.z_index = 12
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
	p.position = Vector2(0, 8)
	host.add_child(p)
	return p


static func dust_burst(parent: Node, pos: Vector2) -> CPUParticles2D:
	return burst(parent, pos, false, 8, 0.32)


static func magma_pool(parent: Node, origin: Vector2, radius: float, life: float) -> ColorRect:
	var r := ColorRect.new()
	r.name = "MagmaPool"
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.color = Color(1.0, 0.28, 0.06, 0.92)
	var start := Vector2(10, 6)
	r.size = start
	r.position = snap(origin) - start * 0.5
	r.z_index = 3
	parent.add_child(r)
	var glow := ColorRect.new()
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.color = Color(1.0, 0.55, 0.12, 0.35)
	glow.size = start + Vector2(8, 6)
	glow.position = Vector2(-4, -3)
	glow.z_index = -1
	r.add_child(glow)
	var tw := parent.get_tree().create_tween()
	var end_sz := Vector2(radius * 2.0, radius * 1.15)
	tw.tween_property(r, "size", end_sz, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(r, "position", snap(origin) - end_sz * 0.5, 0.28)
	tw.parallel().tween_property(glow, "size", end_sz + Vector2(12, 10), 0.28)
	tw.tween_interval(maxf(0.12, life - 0.5))
	tw.tween_property(r, "modulate:a", 0.0, 0.35)
	_free_later(parent, r, life + 0.2)
	return r


static func fire_line(parent: Node, a: Vector2, b: Vector2, width: float, life: float) -> Line2D:
	var line := Line2D.new()
	line.name = "FireLine"
	line.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	line.width = maxf(4.0, width)
	line.default_color = Color(1.0, 0.42, 0.1, 1)
	line.antialiased = false
	line.joint_mode = Line2D.LINE_JOINT_SHARP
	line.begin_cap_mode = Line2D.LINE_CAP_BOX
	line.end_cap_mode = Line2D.LINE_CAP_BOX
	line.z_index = 4
	var sa := snap(a)
	var sb := snap(b)
	var mid := snap((sa + sb) * 0.5 + Vector2(0, 2))
	line.points = PackedVector2Array([sa, mid, sb])
	parent.add_child(line)
	var n := 5
	for i in n:
		var t := (i + 0.5) / float(n)
		burst(parent, sa.lerp(sb, t), true, 4, 0.22)
	var tw := parent.get_tree().create_tween()
	tw.tween_interval(maxf(0.2, life - 0.35))
	tw.tween_property(line, "modulate:a", 0.0, 0.3)
	_free_later(parent, line, life + 0.15)
	return line


static func heat_ward(host: Node2D, secs: float) -> ColorRect:
	var old := host.get_node_or_null("HeatWard")
	if old:
		old.queue_free()
	var r := ColorRect.new()
	r.name = "HeatWard"
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size = Vector2(52, 60)
	r.position = Vector2(-26, -38)
	r.color = Color(1.0, 0.42, 0.08, 0.38)
	r.z_index = 8
	host.add_child(r)
	var tw := host.get_tree().create_tween()
	tw.set_loops()
	tw.tween_property(r, "color:a", 0.58, 0.18)
	tw.tween_property(r, "color:a", 0.16, 0.18)
	_free_later(host, r, secs)
	return r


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
