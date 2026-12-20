extends Node2D
## 丧尸潮的小特效：枪口火花、命中火花、血点。

var raid
var parts: Array = []   # {pos, vel, life, max, col, r}


func _ready() -> void:
	z_index = 6


func muzzle(pos: Vector2, dir: Vector2) -> void:
	for i in 4:
		var d := dir.rotated(randf_range(-0.5, 0.5))
		parts.append({
			"pos": pos, "vel": d * randf_range(160.0, 420.0),
			"life": randf_range(0.05, 0.12), "max": 0.12,
			"col": Color(1.0, 0.82, 0.42, 0.9), "r": randf_range(1.6, 3.4),
		})


func hit_spark(pos: Vector2, col: Color) -> void:
	for i in 5:
		var ang := randf() * TAU
		parts.append({
			"pos": pos, "vel": Vector2.RIGHT.rotated(ang) * randf_range(80.0, 260.0),
			"life": randf_range(0.1, 0.24), "max": 0.24,
			"col": Color(col.r, col.g, col.b, 0.9), "r": randf_range(1.8, 3.2),
		})


func blood(pos: Vector2) -> void:
	for i in 7:
		var ang := randf() * TAU
		parts.append({
			"pos": pos, "vel": Vector2.RIGHT.rotated(ang) * randf_range(40.0, 190.0) + Vector2(0, -60),
			"life": randf_range(0.18, 0.4), "max": 0.4,
			"col": Color(0.55, 0.12, 0.10, 0.85), "r": randf_range(2.0, 4.2),
		})


func _process(delta: float) -> void:
	if parts.is_empty():
		return
	for i in range(parts.size() - 1, -1, -1):
		var p: Dictionary = parts[i]
		p["pos"] = (p["pos"] as Vector2) + (p["vel"] as Vector2) * delta
		p["vel"] = (p["vel"] as Vector2) * 0.86 + Vector2(0, 90.0) * delta
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) <= 0.0:
			parts.remove_at(i)
	queue_redraw()


func _draw() -> void:
	for p in parts:
		var a: float = clampf(float(p["life"]) / maxf(0.01, float(p["max"])), 0.0, 1.0)
		var c: Color = p["col"]
		draw_circle(p["pos"] as Vector2, float(p["r"]) * (0.6 + 0.4 * a), Color(c.r, c.g, c.b, c.a * a))
