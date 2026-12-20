extends Node2D
## 封锁区地表：草甸、林缘、道路、建筑室内地面。

var layout: Dictionary = {}
var tex_grass: Texture2D
var tex_forest: Texture2D
var tex_waste: Texture2D
var tex_sand: Texture2D
var tex_rubble: Texture2D

func _ready() -> void:
	z_index = -1000
	tex_grass = UI.tex("res://assets/art/terrain/grass.png")
	tex_forest = UI.tex("res://assets/art/terrain/forest.png")
	tex_waste = UI.tex("res://assets/art/terrain/waste.png")
	tex_sand = UI.tex("res://assets/art/terrain/sand.png")
	tex_rubble = UI.tex("res://assets/art/terrain/rubble.png")

func _draw() -> void:
	var W := MapData.W
	var H := MapData.H
	draw_texture_rect(tex_grass, Rect2(0, 0, W, H), true, Color(0.86, 0.96, 0.92))
	# 林缘：上下左右压深，让地图边缘有包围感
	draw_texture_rect(tex_forest, Rect2(0, 0, W, 330), true, Color(0.78, 0.90, 0.82, 0.9))
	draw_texture_rect(tex_forest, Rect2(0, H - 260, W, 260), true, Color(0.74, 0.86, 0.78, 0.85))
	draw_texture_rect(tex_forest, Rect2(0, 0, 270, H), true, Color(0.76, 0.88, 0.80, 0.85))
	draw_texture_rect(tex_forest, Rect2(W - 300, 0, 300, H), true, Color(0.74, 0.86, 0.78, 0.85))

	# 大块泥土空地
	var patches := [
		[Vector2(1080, 880), 620.0, Color(0.62, 0.58, 0.48, 0.30)],
		[Vector2(2600, 800), 700.0, Color(0.58, 0.55, 0.46, 0.32)],
		[Vector2(920, 1910), 520.0, Color(0.60, 0.57, 0.47, 0.28)],
		[Vector2(2600, 2010), 460.0, Color(0.56, 0.54, 0.46, 0.30)],
		[Vector2(1850, 1450), 480.0, Color(0.58, 0.55, 0.46, 0.22)],
	]
	for p in patches:
		draw_circle(p[0], p[1], p[2])

	# 道路
	var rng := RandomNumberGenerator.new()
	rng.seed = 881
	var roads: Array = layout.get("roads", [])
	for r in roads:
		var rr: Rect2 = r
		draw_texture_rect(tex_waste, rr, true, Color(0.88, 0.86, 0.78, 0.96))
		draw_rect(rr, Color(0.33, 0.30, 0.24, 0.45), false, 3.0)
		for i in 7:
			var p := rr.position + Vector2(rng.randf() * rr.size.x, rng.randf() * rr.size.y)
			draw_circle(p, rng.randf_range(4, 16), Color(0.42, 0.38, 0.30, rng.randf_range(0.06, 0.16)))

	# 建筑室内地面
	for fl in layout.get("floors", []):
		var inner: Rect2 = fl
		draw_texture_rect(tex_rubble, inner, true, Color(0.62, 0.66, 0.62, 1.0))
		draw_rect(inner, Color(0.12, 0.11, 0.09, 0.55), false, 2.0)
		# 室内污渍
		for k in 5:
			var q := inner.position + Vector2(rng.randf() * inner.size.x, rng.randf() * inner.size.y)
			draw_circle(q, rng.randf_range(12, 46), Color(0.18, 0.12, 0.09, rng.randf_range(0.10, 0.22)))

	# 地图外圈压黑
	var dark := Color(0.02, 0.025, 0.02, 0.6)
	draw_rect(Rect2(0, 0, W, 24), dark)
	draw_rect(Rect2(0, H - 24, W, 24), dark)
	draw_rect(Rect2(0, 0, 24, H), dark)
	draw_rect(Rect2(W - 24, 0, 24, H), dark)
