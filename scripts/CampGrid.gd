extends Control
## 营地仓库的方格预览：直接画格子，不再使用单件卡片列表。

const COLS := 12
const ROWS := 8
const CELL := 50.0

const PAGES := 3

var camp: Node
var model: InventoryModel
var _pages: Array = []   # 3 页仓库模型，与完整仓库（InventoryUI.open_camp）同一接口
var page: int = 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size = Vector2(COLS * CELL, ROWS * CELL + 56.0)   # 含下方页码按钮区，否则按钮在控件外收不到点击

func bind(p_camp: Node) -> void:
	camp = p_camp
	refresh()

func page_rect(i: int) -> Rect2:
	# 页按钮画在仓库网格下方，水平居中。
	var total := PAGES * 118 + (PAGES - 1) * 12
	var x0 := (COLS * CELL - total) * 0.5
	return Rect2(x0 + i * 130, ROWS * CELL + 10, 118, 34)

func refresh() -> void:
	_pages = []
	for p in PAGES:
		_pages.append(InventoryModel.new(COLS, ROWS))
	for sid in Game.stash:
		for pm in _pages:
			if pm.auto_place(str(sid)):
				break
	page = clampi(page, 0, PAGES - 1)
	model = _pages[page]
	queue_redraw()

func _switch_page(i: int) -> void:
	if i == page or i < 0 or i >= PAGES:
		return
	page = i
	model = _pages[page]
	Sfx.ui("click")
	queue_redraw()

var _redraw_t := 0.0

func _process(delta: float) -> void:
	if not visible:
		return
	_redraw_t -= delta
	if _redraw_t > 0.0:
		return
	_redraw_t = 0.066
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var pos: Vector2 = event.position
		for i in PAGES:
			if page_rect(i).has_point(pos):
				_switch_page(i)
				accept_event()
				return
		if camp and camp.has_method("_open_storage"):
			camp._open_storage()
		accept_event()

func _draw() -> void:
	if model == null:
		return
	var bg := Rect2(Vector2(-6, -6), Vector2(COLS * CELL + 12, ROWS * CELL + 12))
	draw_rect(bg, Color(0.018, 0.024, 0.024, 0.96))
	draw_rect(bg, Color(0.32, 0.33, 0.27, 0.95), false, 1.5)
	for y in ROWS:
		for x in COLS:
			var r := Rect2(Vector2(x, y) * CELL + Vector2(1, 1), Vector2(CELL - 2, CELL - 2))
			draw_rect(r, Color(0.050, 0.060, 0.058, 0.95))
			draw_rect(r, Color(0.33, 0.35, 0.29, 0.95), false, 1.3)

	for it in model.items:
		var d := Game.item(str(it.get("id", "")))
		var rc: Color = Game.rarity_color(str(d.get("rarity", "common")))
		var m := model.mask_of(str(it.get("id", "")), int(it.get("rot", 0)))
		var ox := int(it.get("x", 0))
		var oy := int(it.get("y", 0))
		var bbox := Rect2(Vector2(ox, oy) * CELL, Vector2((m[0] as String).length(), m.size()) * CELL)
		var inset := 2.0
		for yy in m.size():
			var row: String = m[yy]
			for xx in (row as String).length():
				if row[xx] != "#":
					continue
				var up := yy > 0 and (m[yy - 1] as String)[xx] == "#"
				var down := yy < m.size() - 1 and (m[yy + 1] as String)[xx] == "#"
				var left := xx > 0 and row[xx - 1] == "#"
				var right := xx < (row as String).length() - 1 and row[xx + 1] == "#"
				var cx0 := (ox + xx) * CELL + (0.0 if left else inset)
				var x1 := (ox + xx + 1) * CELL - (0.0 if right else inset)
				var y0 := (oy + yy) * CELL + (0.0 if up else inset)
				var y1 := (oy + yy + 1) * CELL - (0.0 if down else inset)
				draw_rect(Rect2(Vector2(cx0, y0), Vector2(x1 - cx0, y1 - y0)), Color(0.072, 0.082, 0.076, 0.98))
				var line := rc * Color(1, 1, 1, 0.95)
				if not up:
					draw_line(Vector2(cx0, y0), Vector2(x1, y0), line, 1.7)
				if not down:
					draw_line(Vector2(cx0, y1), Vector2(x1, y1), line, 1.7)
				if not left:
					draw_line(Vector2(cx0, y0), Vector2(cx0, y1), line, 1.7)
				if not right:
					draw_line(Vector2(x1, y0), Vector2(x1, y1), line, 1.7)

		var icon := UI.icon(str(d.get("icon", "")))
		if icon:
			var iw: float = icon.get_width()
			var ih: float = icon.get_height()
			var rot := int(it.get("rot", 0))
			var pad := 4.0
			var total_rot := float(rot) * PI * 0.5
			var bw := maxf(1.0, bbox.size.x - pad * 2)
			var bh := maxf(1.0, bbox.size.y - pad * 2)
			var c := absf(cos(total_rot))
			var sn := absf(sin(total_rot))
			var rw: float = iw * c + ih * sn
			var rh: float = iw * sn + ih * c
			var k: float = minf(bw / maxf(1.0, rw), bh / maxf(1.0, rh))
			var center := bbox.position + bbox.size * 0.5
			# L 形占格：图标按占格外框居中会压到下方横线，按实际占据格子的重心微调，避免压线。
			var occ_x := 0.0
			var occ_y := 0.0
			var occ_n := 0.0
			for cy_i in m.size():
				var row_m: String = m[cy_i]
				for cx_i in row_m.length():
					if row_m[cx_i] == "#":
						occ_x += cx_i + 0.5
						occ_y += cy_i + 0.5
						occ_n += 1.0
			if occ_n > 0.0:
				var want_y := (m.size() * 0.5 - occ_y / occ_n) * CELL * 1.5
				var want_x := ((m[0] as String).length() * 0.5 - occ_x / occ_n) * CELL
				var slack_y := maxf(0.0, bh - rh * k) * 0.5 - 3.0
				var slack_x := maxf(0.0, bw - rw * k) * 0.5 - 3.0
				center.y -= clampf(want_y, -maxf(0.0, slack_y), maxf(0.0, slack_y))
				center.x -= clampf(want_x, -maxf(0.0, slack_x), maxf(0.0, slack_x))
			draw_set_transform(center, total_rot, Vector2.ONE * k)
			draw_texture_rect(icon, Rect2(-Vector2(iw, ih) * 0.5, Vector2(iw, ih)), false, Color(1, 1, 1, 0.96))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var amount: int = model.count_of(it)
		if amount > 1:
			var lp := bbox.position + bbox.size - Vector2(50, 5)
			draw_string(UI.font("body"), lp + Vector2(1, 1), "x%d" % amount, HORIZONTAL_ALIGNMENT_RIGHT, 44, UI.fs_draw(12), Color(0, 0, 0, 0.9))
			draw_string(UI.font("body"), lp, "x%d" % amount, HORIZONTAL_ALIGNMENT_RIGHT, 44, UI.fs_draw(12), UI.INK)

	# 页码按钮（1/2/3），样式与完整仓库翻页一致。
	var total := PAGES * 118 + (PAGES - 1) * 12
	var pb_x0 := (COLS * CELL - total) * 0.5
	draw_rect(Rect2(Vector2(pb_x0 - 6, ROWS * CELL + 6), Vector2(total + 12, 42)), Color(0.018, 0.024, 0.024, 0.85))
	for i in PAGES:
		var pr := page_rect(i)
		var active := i == page
		draw_rect(pr, Color(0.30, 0.26, 0.16, 0.95) if active else Color(0.08, 0.09, 0.085, 0.9))
		draw_rect(pr, UI.AMBER if active else Color(0.4, 0.4, 0.34, 0.9), false, 1.5)
		draw_string(UI.font("body"), pr.position + Vector2(10, 24), "第 %d 页" % (i + 1), HORIZONTAL_ALIGNMENT_CENTER, 98, UI.fs_draw(13), UI.INK if active else UI.MUTE)

	var hover := _item_at(get_local_mouse_position())
	if hover >= 0:
		_draw_tooltip(str(model.items[hover].get("id", "")))

func _item_at(pos: Vector2) -> int:
	if model == null:
		return -1
	for i in model.items.size():
		var it: Dictionary = model.items[i]
		var m := model.mask_of(str(it.get("id", "")), int(it.get("rot", 0)))
		var ox := int(it.get("x", 0))
		var oy := int(it.get("y", 0))
		var f := (pos / CELL) - Vector2(ox, oy)
		var cx := int(floor(f.x))
		var cy := int(floor(f.y))
		if cy >= 0 and cy < m.size() and cx >= 0 and cx < (m[cy] as String).length():
			if (m[cy] as String)[cx] == "#":
				return i
	return -1

func _draw_tooltip(id: String) -> void:
	if id == "":
		return
	var d := Game.item(id)
	if d.is_empty():
		return
	var sec := UI.tooltip_sections(d)
	var body := UI.font("body")
	var w := 440.0
	var sum_lines := _wrap_text(str(sec["summary"]), w - 30.0, body, 13)
	var et := str(sec["et"])
	var et_lines := _wrap_text("◆ " + et, w - 30.0, body, 13) if et != "" else PackedStringArray()
	var desc := str(sec["desc"])
	var desc_lines := _wrap_text(desc, w - 30.0, body, 12) if desc != "" else PackedStringArray()
	var h := 78.0 + (sum_lines.size() + et_lines.size()) * 23.0 + desc_lines.size() * 21.0
	h = minf(h, 1030.0)
	var p := get_local_mouse_position()
	var pos := p + Vector2(18, 18)
	pos.x = clampf(pos.x, 0.0, maxf(0.0, size.x - w))
	if pos.y + h > size.y:
		pos.y = p.y - h - 12.0
	pos.y = clampf(pos.y, 0.0, maxf(0.0, size.y - h))
	# 悬浮框可以越出网格控件，这里不再按控件裁剪。
	draw_rect(Rect2(pos + Vector2(3, 3), Vector2(w, h)), Color(0, 0, 0, 0.45))
	draw_rect(Rect2(pos, Vector2(w, h)), Color(0.015, 0.02, 0.02, 0.98))
	draw_rect(Rect2(pos, Vector2(w, h)), Game.rarity_color(str(d.get("rarity", "common"))) * Color(1, 1, 1, 0.8), false, 1.0)
	draw_string(body, pos + Vector2(14, 28), str(sec["title"]), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(20), UI.INK)
	draw_string(UI.font("mono"), pos + Vector2(14, 50), str(sec["tline"]), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(11), UI.MUTE)
	var y := pos.y + 78.0
	for line in sum_lines:
		draw_string(body, Vector2(pos.x + 14, y), line, HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(13), UI.AMBER)
		y += 23.0
	for line in et_lines:
		draw_string(body, Vector2(pos.x + 14, y), line, HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(13), Color(1.0, 0.66, 0.22))
		y += 23.0
	y += 4.0
	for line in desc_lines:
		draw_string(body, Vector2(pos.x + 14, y), line, HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(12), Color(0.78, 0.77, 0.70))
		y += 21.0

func _wrap_text(text: String, width: float, font: Font, font_size: int) -> PackedStringArray:
	var out := PackedStringArray()
	if text.is_empty():
		return out
	# 换行量宽必须用实际绘制字号，否则每行会多塞字、被 draw_string 的 width 裁掉。
	var draw_size := UI.fs_draw(font_size)
	for block in text.split("\n"):
		var cur := ""
		for ch in str(block):
			var test := cur + ch
			if cur != "" and font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, draw_size).x > width:
				# 效果串用 " / " 分段，优先在段边界换行，别把「弹匣 +25%」从中间劈开。
				var cut := cur.rfind(" / ")
				if cut >= 8:
					out.append(cur.substr(0, cut))
					cur = cur.substr(cut + 3) + ch
				else:
					out.append(cur)
					cur = ch
			else:
				cur = test
		if cur != "":
			out.append(cur)
	return out
