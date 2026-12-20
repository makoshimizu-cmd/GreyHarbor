extends Node2D
## 围墙：视觉 + 碰撞。一层 StaticBody2D 承载全部矩形。

var layout: Dictionary = {}
var tex: Texture2D
var body: StaticBody2D

func _ready() -> void:
	z_index = -30
	tex = UI.tex("res://assets/art/terrain/rubble.png")
	_build_collision()

func _build_collision() -> void:
	body = StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	for w in layout.get("walls", []):
		var r: Rect2 = w
		var cs := CollisionShape2D.new()
		var sh := RectangleShape2D.new()
		sh.size = r.size
		cs.shape = sh
		cs.position = r.position + r.size * 0.5
		body.add_child(cs)

	# 世界边界
	var edges := [
		Rect2(-60, -60, MapData.W + 120, 60),
		Rect2(-60, MapData.H, MapData.W + 120, 60),
		Rect2(-60, 0, 60, MapData.H),
		Rect2(MapData.W, 0, 60, MapData.H),
	]
	for e in edges:
		var cs2 := CollisionShape2D.new()
		var sh2 := RectangleShape2D.new()
		sh2.size = (e as Rect2).size
		cs2.shape = sh2
		cs2.position = (e as Rect2).position + (e as Rect2).size * 0.5
		body.add_child(cs2)

func _draw() -> void:
	for w in layout.get("walls", []):
		var r: Rect2 = w
		# 投影
		draw_rect(Rect2(r.position + Vector2(8, 11), r.size), Color(0, 0, 0, 0.55))
		# 墙体
		draw_texture_rect(tex, r, true, Color(0.26, 0.24, 0.20))
		# 顶部高光 / 底部暗边
		draw_rect(Rect2(r.position, Vector2(r.size.x, 5)), Color(0.52, 0.47, 0.35, 0.62))
		draw_rect(Rect2(r.position + Vector2(0, r.size.y - 5), Vector2(r.size.x, 5)), Color(0.05, 0.045, 0.035, 0.9))
		# 用贴图近似的暖棕描边，避免纯黑轮廓显得突兀。
		draw_rect(r, Color(0.16, 0.13, 0.09, 0.92), false, 2.0)
		draw_rect(r.grow(-2.0), Color(0.36, 0.32, 0.24, 0.42), false, 1.0)
		# 砖缝
		var step := 46.0
		if r.size.x > r.size.y:
			var x := r.position.x + 10.0
			while x < r.position.x + r.size.x:
				draw_line(Vector2(x, r.position.y + 3), Vector2(x, r.position.y + r.size.y - 3), Color(0.10, 0.09, 0.07, 0.35), 1.0)
				x += step
		else:
			var y := r.position.y + 10.0
			while y < r.position.y + r.size.y:
				draw_line(Vector2(r.position.x + 3, y), Vector2(r.position.x + r.size.x - 3, y), Color(0.10, 0.09, 0.07, 0.35), 1.0)
				y += step
	# 门洞标记：亮色门柱，方便辨认入口。
	for d in layout.get("doors", []):
		var dp: Vector2 = d.get("pos", Vector2.ZERO)
		draw_circle(dp, 6.0, Color(0.035, 0.04, 0.034, 0.85))
		draw_circle(dp, 3.0, Color(0.92, 0.72, 0.30, 0.90))
