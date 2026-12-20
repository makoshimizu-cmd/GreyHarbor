extends Control
## 商店方格：显示仓库式多格物品，点击购买/出售，不用单件卡片。

var camp: Node
var model: InventoryModel
var mode := "buy"
var cell := 50.0
var _touch_action: Button
var _selected_cell := Vector2.ZERO
var _detail: Label
var _last_pointer := Vector2.INF

func setup(p_camp: Node, p_model: InventoryModel, p_cell: float, p_mode: String) -> void:
	camp = p_camp
	model = p_model
	cell = p_cell
	mode = p_mode
	custom_minimum_size = Vector2(model.cols * cell, model.rows * cell)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

func setup_details(parent: Control, rect: Rect2) -> void:
	UI.panel(parent, rect, Color(0.018, 0.023, 0.023, 0.98), Color(0.25, 0.23, 0.18, 0.9))
	var column := UI.scroll_column(parent, rect.grow(-8))
	var hint := "点按物品查看详情" if Game.is_touch() else "将鼠标移到物品上查看详情"
	_detail = UI.label(column, hint, Vector2.ZERO, 14, UI.INK, "body", 0)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _process(_delta: float) -> void:
	if not is_visible_in_tree() or not is_instance_valid(_detail) or Game.is_touch():
		return
	var pointer := get_local_mouse_position()
	if pointer != _last_pointer:
		_last_pointer = pointer
		if Rect2(Vector2.ZERO, size).has_point(pointer):
			_show_detail(_item_at(pointer))

func bind_touch_action(button: Button) -> void:
	_touch_action = button
	clear_touch_selection()

func clear_touch_selection() -> void:
	if is_instance_valid(_touch_action):
		_touch_action.disabled = true
		_touch_action.text = "回购" if mode == "buy" else "出售"
	queue_redraw()

func _select_touch_item(index: int, pos: Vector2) -> void:
	clear_touch_selection()
	if index < 0:
		return
	var it: Dictionary = model.items[index]
	var id := str(it.get("id", ""))
	_selected_cell = pos
	var price := int(it.get("price", 0)) if mode == "buy" else Game.backpack_sell_value(id)
	_touch_action.text = "%s · %d 废料" % ["回购" if mode == "buy" else "出售", price]
	_touch_action.disabled = false
	queue_redraw()

func confirm_touch_trade() -> void:
	if not is_instance_valid(_touch_action) or _touch_action.disabled:
		return
	var index := _item_at(_selected_cell)
	clear_touch_selection()
	if index < 0:
		return
	if mode == "buy" and bool(model.items[index].get("buyback", false)):
		camp._shop_buyback_from_stock(index)
	elif mode == "bagsell":
		camp._shop_bag_sell_at(index)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index != MOUSE_BUTTON_LEFT and event.button_index != MOUSE_BUTTON_RIGHT:
			return
		var idx := _item_at(event.position)
		_show_detail(idx)
		if is_instance_valid(_touch_action) and event.button_index == MOUSE_BUTTON_LEFT:
			if mode != "buy" or idx < 0 or bool(model.items[idx].get("buyback", false)):
				_select_touch_item(idx, event.position)
				accept_event()
				return
		if idx < 0:
			return
		var it: Dictionary = model.items[idx]
		var id := str(it.get("id", ""))
		if id == "":
			return
		if mode == "buy":
			if bool(it.get("buyback", false)):
				if event.button_index == MOUSE_BUTTON_RIGHT and camp and camp.has_method("_shop_buyback_from_stock"):
					camp._shop_buyback_from_stock(idx)
				elif event.button_index == MOUSE_BUTTON_LEFT and camp and camp.has_method("_toast"):
					camp._toast("这是商人的回购物品，请右键原价回购。")
			elif camp and camp.has_method("_buy"):
				camp._buy(id)
			accept_event()
		elif mode == "sell":
			if event.button_index != MOUSE_BUTTON_RIGHT:
				if camp and camp.has_method("_toast"):
					camp._toast("右键出售这件物品。")
				return
			if camp and camp.has_method("_shop_sell_at"):
				camp._shop_sell_at(idx)
			accept_event()
		elif mode == "bagsell":
			if event.button_index != MOUSE_BUTTON_RIGHT:
				if camp and camp.has_method("_toast"):
					camp._toast("右键出售这件背包物品。")
				return
			if camp and camp.has_method("_shop_bag_sell_at"):
				camp._shop_bag_sell_at(idx)
			accept_event()

func _item_at(pos: Vector2) -> int:
	if model == null:
		return -1
	for i in model.items.size():
		var it: Dictionary = model.items[i]
		var m := model.mask_of(str(it.get("id", "")), int(it.get("rot", 0)))
		var ox := int(it.get("x", 0))
		var oy := int(it.get("y", 0))
		var f := (pos / cell) - Vector2(ox, oy)
		var cx := int(floor(f.x))
		var cy := int(floor(f.y))
		if cy >= 0 and cy < m.size() and cx >= 0 and cx < (m[cy] as String).length():
			if (m[cy] as String)[cx] == "#":
				return i
	return -1

func _draw() -> void:
	if model == null:
		return
	var bg := Rect2(Vector2(-6, -6), Vector2(model.cols * cell + 12, model.rows * cell + 12))
	draw_rect(bg, Color(0.018, 0.024, 0.024, 0.96))
	draw_rect(bg, Color(0.32, 0.33, 0.27, 0.95), false, 1.5)
	for y in model.rows:
		for x in model.cols:
			var r := Rect2(Vector2(x, y) * cell + Vector2(1, 1), Vector2(cell - 2, cell - 2))
			draw_rect(r, Color(0.050, 0.060, 0.058, 0.95))
			draw_rect(r, Color(0.33, 0.35, 0.29, 0.95), false, 1.3)
	for it in model.items:
		var d := Game.item(str(it.get("id", "")))
		var rc: Color = Game.rarity_color(str(d.get("rarity", "common")))
		var m := model.mask_of(str(it.get("id", "")), int(it.get("rot", 0)))
		var ox := int(it.get("x", 0))
		var oy := int(it.get("y", 0))
		var bbox := Rect2(Vector2(ox, oy) * cell, Vector2((m[0] as String).length(), m.size()) * cell)
		for yy in m.size():
			var row: String = m[yy]
			for xx in row.length():
				if row[xx] != "#":
					continue
				var up := yy > 0 and (m[yy - 1] as String)[xx] == "#"
				var down := yy < m.size() - 1 and (m[yy + 1] as String)[xx] == "#"
				var left := xx > 0 and row[xx - 1] == "#"
				var right := xx < row.length() - 1 and row[xx + 1] == "#"
				var x0 := (ox + xx) * cell + (0.0 if left else 2.0)
				var x1 := (ox + xx + 1) * cell - (0.0 if right else 2.0)
				var y0 := (oy + yy) * cell + (0.0 if up else 2.0)
				var y1 := (oy + yy + 1) * cell - (0.0 if down else 2.0)
				draw_rect(Rect2(Vector2(x0, y0), Vector2(x1 - x0, y1 - y0)), Color(0.072, 0.082, 0.076, 0.98))
				var line := rc * Color(1, 1, 1, 0.95)
				if not up:
					draw_line(Vector2(x0, y0), Vector2(x1, y0), line, 1.7)
				if not down:
					draw_line(Vector2(x0, y1), Vector2(x1, y1), line, 1.7)
				if not left:
					draw_line(Vector2(x0, y0), Vector2(x0, y1), line, 1.7)
				if not right:
					draw_line(Vector2(x1, y0), Vector2(x1, y1), line, 1.7)
		var icon := UI.icon(str(d.get("icon", "")))
		var buyback := bool(it.get("buyback", false))
		if buyback:
			draw_rect(bbox, Color(0.06, 0.045, 0.02, 0.28))
		if icon:
			var iw: float = icon.get_width()
			var ih: float = icon.get_height()
			var rot := int(it.get("rot", 0))
			var pad := 4.0
			var extra_rot := deg_to_rad(float(d.get("icon_rot", 0.0)))
			var total_rot := float(rot) * PI * 0.5 + extra_rot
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
				var want_y := (m.size() * 0.5 - occ_y / occ_n) * cell * 1.5
				var want_x := ((m[0] as String).length() * 0.5 - occ_x / occ_n) * cell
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
			draw_string(UI.font("body"), lp + Vector2(1, 1), "x%d" % amount, HORIZONTAL_ALIGNMENT_RIGHT, 44, UI.fs_draw(13), Color(0, 0, 0, 0.9))
			draw_string(UI.font("body"), lp, "x%d" % amount, HORIZONTAL_ALIGNMENT_RIGHT, 44, UI.fs_draw(13), UI.INK)
		if buyback:
			var tc := Color(0.02, 0.025, 0.022, 0.92)
			draw_rect(Rect2(bbox.position + Vector2(3, bbox.size.y - 28), Vector2(bbox.size.x - 6, 24)), tc)
			draw_rect(Rect2(bbox.position + Vector2(3, bbox.size.y - 28), Vector2(bbox.size.x - 6, 24)), UI.AMBER, false, 1.3)
			var price := int(it.get("price", Game.original_price(str(it.get("id", "")))))
			var face := UI.font("mono")
			var font_size := UI.fs_draw(10)
			var width := bbox.size.x - 16
			var badge := "回购 %d" % price if bbox.size.x > cell else str(price)
			badge = UI.ellipsize(badge, face, font_size, width)
			draw_string(face, bbox.position + Vector2(8, bbox.size.y - 9), badge, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, UI.AMBER)
	if is_instance_valid(_touch_action) and not _touch_action.disabled:
		var cell_rect := Rect2((_selected_cell / cell).floor() * cell, Vector2.ONE * cell)
		draw_rect(cell_rect.grow(-1.0), UI.AMBER, false, 2.0)

func _show_detail(index: int) -> void:
	if index < 0 or not is_instance_valid(_detail):
		return
	var it: Dictionary = model.items[index]
	var id := str(it.get("id", ""))
	var data := Game.item(id)
	if data.is_empty():
		return
	var trade: String
	if mode != "buy":
		trade = "出售 +%d 废料" % Game.backpack_sell_value(id)
	elif bool(it.get("buyback", false)):
		trade = "回购 %d 废料" % int(it.get("price", Game.original_price(id)))
	else:
		trade = "购买 %d 废料" % Game.shop_price(id)
	var name := str(data.get("name", id))
	var info := PackedStringArray()
	if is_instance_valid(camp):
		info = str(camp._item_tooltip(data)).split("\n", false)
		if not info.is_empty():
			info.remove_at(0)
	var detail := "%s  ·  %s" % [name, trade]
	if not info.is_empty():
		detail += "\n" + "   /   ".join(info)
	if detail != _detail.text:
		_detail.text = detail
		_detail.get_parent().get_parent().set_deferred("scroll_vertical", 0)
