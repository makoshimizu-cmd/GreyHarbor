class_name MiniMap
extends Control
## 手绘感战术小地图：建筑、道路、搜刮点、撤离点、敌人与朝向。

var mode := "raid"
var layout: Dictionary = {}
var loot_points: Array = []
var enemy_points: Array = []
var player_pos := Vector2.ZERO
var player_aim := 0.0
var show_labels := false
var show_player := true
var _t := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_process(true)

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	var L: Dictionary = layout
	if L.is_empty():
		L = MapData.preview_layout()
	var mw: float = float(L.get("w", MapData.W))
	var mh: float = float(L.get("h", MapData.H))
	var s: float = minf(size.x / mw, size.y / mh)
	var off := (size - Vector2(mw, mh) * s) * 0.5

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.018, 0.024, 0.024, 0.92))
	# 网格
	for i in range(1, 8):
		var x := size.x * float(i) / 8.0
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(0.10, 0.13, 0.12, 0.5), 1.0)
	for j in range(1, 6):
		var y := size.y * float(j) / 6.0
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(0.10, 0.13, 0.12, 0.5), 1.0)

	# 道路
	for r in L.get("roads", []):
		var rr: Rect2 = r
		draw_rect(Rect2(off + rr.position * s, rr.size * s), Color(0.20, 0.17, 0.13, 0.75))

	# 池塘
	for pd in L.get("ponds", []):
		draw_circle(off + (pd["pos"] as Vector2) * s, float(pd["r"]) * s, Color(0.08, 0.17, 0.20, 0.9))

	# 建筑
	for b in L.get("buildings", []):
		var rr2: Rect2 = b["rect"]
		draw_rect(Rect2(off + rr2.position * s, rr2.size * s), Color(0.06, 0.07, 0.06, 0.6))
		draw_rect(Rect2(off + rr2.position * s, rr2.size * s), Color(0.55, 0.46, 0.30, 0.85), false, 1.2)
		if show_labels:
			draw_string(UI.font("mono"), off + rr2.position * s + Vector2(4, -5), str(b.get("cn", b.get("name", ""))),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.80, 0.72, 0.53, 0.98))

	# 围墙
	for w in L.get("walls", []):
		var wr: Rect2 = w
		var p := off + wr.position * s
		var sz := wr.size * s
		draw_rect(Rect2(p, Vector2(maxf(sz.x, 1.2), maxf(sz.y, 1.2))), Color(0.76, 0.70, 0.55, 0.78))

	# 出生点
	if mode == "camp":
		var sp := off + (L.get("spawn", Vector2.ZERO) as Vector2) * s
		draw_arc(sp, 8.0, 0, TAU, 16, Color(0.55, 0.8, 0.9, 0.7), 1.5)
		if show_labels:
			draw_string(UI.font("mono"), sp + Vector2(9, -6), "出生", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.55, 0.8, 0.9, 0.9))

	# 撤离点
	var ep := off + (L.get("extract", Vector2.ZERO) as Vector2) * s
	var pulse := 5.0 + sin(_t * 3.0) * 2.0
	draw_circle(ep, pulse + 5.0, Color(0.45, 0.75, 0.38, 0.15))
	draw_circle(ep, pulse, Color(0.55, 0.85, 0.45, 0.85))
	draw_arc(ep, 12.0, 0, TAU, 20, Color(0.55, 0.85, 0.45, 0.5), 1.5)
	if show_labels:
		draw_string(UI.font("mono"), ep + Vector2(11, 4), "撤离", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.65, 0.9, 0.55))

	# 搜刮点
	for p in loot_points:
		var lp := off + (p as Vector2) * s
		draw_circle(lp, 2.0, Color(0.85, 0.64, 0.25, 0.9))

	# 敌人
	if mode == "raid":
		for e in enemy_points:
			var ep2 := off + (e as Vector2) * s
			if (e as Vector2).distance_to(player_pos) < 1300.0:
				draw_circle(ep2, 2.4, Color(0.78, 0.25, 0.18, 0.95))

	# 玩家
	if show_player:
		var pp := off + player_pos * s
		var dir := Vector2.RIGHT.rotated(player_aim)
		draw_circle(pp, 3.2, Color(0.92, 0.90, 0.82))
		draw_line(pp, pp + dir * 11.0, Color(0.92, 0.90, 0.82, 0.9), 2.0)

	# 边框 + 指北
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.32, 0.29, 0.22, 0.85), false, 1.0)
	draw_string(UI.font("mono"), Vector2(size.x - 18, 15), "北", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.85, 0.76, 0.52))
