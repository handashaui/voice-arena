# Combat lab main

No agent, no mic, no TTS.
The engine exposes skill and motion as functions that send the same tools an agent will call.
`tutorial_main()` is one long function.
Section comments name the slice.
Do not wrap it in `meet()` / `try()` beat helpers.
Do not play a fail-teach-win story.
Do not call `turtle.enclose()` or `scene.desktop()`.

## Fox skills

Catalog defaults, then the same ids with overrides:

- `kitsu.cast("flame_dash", dir, overrides)`
- `kitsu.cast("fireball", dir_or_point, overrides)`
- `kitsu.cast("magma_fall", point, overrides)`
- `kitsu.cast("fire_line", dir, overrides)`
- `kitsu.cast("flame_bite", dir, overrides)`
- `kitsu.cast("heat_ward", dir, overrides)`

Thin aliases (`kitsu.fireball` / `flame_dash` / …) still exist.

## Motion and tools

- `kitsu.move_to(point)` is `move` `x,y`
- `kitsu.move_step(dx, dy)` is `move` `dx,dy` (hop when `dy < 0`)
- `kitsu.stop()` while a point-move is in flight
- `kitsu.charge(true|false)` / `kitsu.rest(true|false)`
- `kitsu.interact(id, intent)` on pocket wall / nest_rock / swamp
- `kitsu.plan_when({event: "boss_charges"})` arms `tools/if_charge_dodge.py`
- `kitsu.combine(a, b)` queues two casts in order (dash then fireball). Not skill fusion.

## Turtle (engine functions, not agent cast)

- `turtle.sleep()`
- `turtle.charge(nest_rock)` into the existing nest rock. No new cage wall.
- `turtle.swamp(lowland)` / `turtle.boulder(boulder_zone)`
- `turtle.shell()` / `turtle.peek()` / `turtle.fall()`

## tutorial_main()

```
func tutorial_main() -> void:
	# 开场：整张谷
	cam.arena()
	turtle.sleep()

	# 一段：默认能用
	# move x,y / dx,dy / hop / stop / charge on-off / rest on-off
	# cast six fox fire skills at catalog defaults
	# interact pocket-wall-e, swamp-1, nest_rock
	# plan_when boss_charges -> if_charge_dodge.py dashes aside
	# combine flame_dash then fireball

	# 二段：改参数还能用
	# small vs full fireball, tx,ty, speed, damage, radius, windup
	# dash duration, magma radius, line width
```

Watch-through: `tools/run_tutorial.sh`.
Silence is expected.
Headless: `python3 tools/test_tutorial.py`.
