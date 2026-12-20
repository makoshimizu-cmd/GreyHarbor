extends Control
## 丧尸潮 HUD：血量/废料经验/波次/武器栏/准星，背包、升级、暂停、结算面板。

var raid
var _t := 0.0
var _overlay := ""          # "" / "cards" / "pause" / "result" / "bag"
var _cards: Array = []
var _card_lines: Array[PackedStringArray] = []
var _card_height := 236.0
var _result: Dictionary = {}
var _banner_t := 0.0
var _banner_title := ""
var _banner_sub := ""
var _banner_col := Color.WHITE
var _toast_text := ""
var _toast_t := 0.0
var _dmg_flash := 0.0
var _tex_cache: Dictionary = {}

const RARITY_COL := {
	"common": Color(0.66, 0.63, 0.56), "uncommon": Color(0.55, 0.82, 0.58),
	"rare": Color(0.50, 0.70, 0.86), "epic": Color(0.74, 0.60, 0.88), "legendary": Color(0.93, 0.74, 0.40),
}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)
	process_mode = Node.PROCESS_MODE_ALWAYS

func _fit_viewport() -> void:
	UI.fit_menu(self)

func _tex(path: String):
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t := UI.tex(path)
	_tex_cache[path] = t
	return t


func _process(delta: float) -> void:
	_t += delta
	_banner_t = maxf(0.0, _banner_t - delta)
	_toast_t = maxf(0.0, _toast_t - delta)
	_dmg_flash = maxf(0.0, _dmg_flash - delta * 2.2)
	if raid != null:
		if str(raid.state) == "bag":
			_overlay = "bag"
		elif _overlay == "bag":
			_overlay = ""
	queue_redraw()


# ---------------------------------------------------------------- 对外接口
func banner(title: String, sub: String, col: Color = Color.WHITE) -> void:
	_banner_title = title
	_banner_sub = sub
	_banner_col = col
	_banner_t = 2.4


func toast(text: String) -> void:
	_toast_text = text
	_toast_t = 2.2


func flash_damage(a: float) -> void:
	_dmg_flash = maxf(_dmg_flash, a)


func show_cards(cards: Array) -> void:
	_cards = cards
	_card_lines.clear()
	_card_height = 236.0
	for card in cards:
		var lines := PackedStringArray()
		for line in card.get("desc", []):
			lines.append_array(_wrap_text(str(line), 272.0, UI.font("body"), 13))
		_card_lines.append(lines)
		_card_height = maxf(_card_height, 186.0 + maxf(0, lines.size() - 1) * 22.0 + 18.0)
	_overlay = "cards"
	_clear_buttons()
	for i in cards.size():
		_mk_btn(_card_rect(i), Callable(self, "_pick").bind(i), false, "")

func _card_rect(index: int) -> Rect2:
	return Rect2(500 + index * 316, 392, 296, _card_height)


func hide_cards() -> void:
	_overlay = ""
	_clear_buttons()


func show_pause() -> void:
	_overlay = "pause"
	_clear_buttons()
	_mk_btn(Rect2(760, 566, 400, 58), func() -> void: raid.resume_game(), true, "继 续")
	_mk_btn(Rect2(760, 634, 400, 52), func() -> void: raid.back_to_title(), false, "返回标题")
	if Game.is_touch() and is_instance_valid(raid.main):
		_mk_btn(Rect2(760, 699, 400, 52), raid.main.show_touch_help, false, "打开触屏帮助")


func hide_pause() -> void:
	_overlay = ""
	_clear_buttons()


func show_result(data: Dictionary) -> void:
	_result = data
	_overlay = "result"
	_banner_t = 0.0
	_clear_buttons()
	_mk_btn(Rect2(700, 700, 240, 58), func() -> void: raid.restart_game(), true, "再来一局")
	_mk_btn(Rect2(980, 700, 240, 58), func() -> void: raid.back_to_title(), false, "返回标题")


func _pick(i: int) -> void:
	raid.pick_card(i)


func _mk_btn(rc: Rect2, cb: Callable, filled: bool, text: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.position = rc.position
	b.size = rc.size
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := Color(0.12, 0.10, 0.06, 0.96) if filled else Color(0, 0, 0, 0)
	var bd := Color(0.72, 0.54, 0.26, 0.95) if filled else Color(0, 0, 0, 0)
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = bd
	normal.set_border_width_all(1 if filled else 0)
	normal.set_corner_radius_all(4)
	var hover := StyleBoxFlat.new()
	if filled:
		# 文字按钮：不透明底色高亮（文字由按钮自绘，不会被遮）
		hover.bg_color = Color(0.20, 0.16, 0.09, 0.98)
		hover.border_color = Color(0.92, 0.72, 0.34, 1.0)
		hover.set_border_width_all(1)
	else:
		# 卡片按钮：内容由 _draw_cards 画在按钮下层，高亮必须半透明，否则遮住效果文本
		hover.bg_color = Color(0.92, 0.72, 0.34, 0.10)
		hover.border_color = Color(0.92, 0.72, 0.34, 1.0)
		hover.set_border_width_all(2)
	hover.set_corner_radius_all(4)
	for st in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, normal if st == "normal" else hover)
	b.add_theme_font_override("font", UI.font("body"))
	b.add_theme_font_size_override("font_size", UI.fs_draw(19))
	b.add_theme_color_override("font_color", UI.INK)
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.86, 0.55))
	add_child(b)
	if cb.is_valid():
		b.pressed.connect(cb)   # 升级卡/暂停/结算按钮统一走这里（此前回调从未连接，按钮全部无效）
	return b


func _clear_buttons() -> void:
	for c in get_children():
		if c is Button:
			remove_child(c)
			c.queue_free()


# ---------------------------------------------------------------- 绘制
func _draw() -> void:
	if raid == null:
		return
	_draw_scraps()
	_draw_drops()
	_draw_bullets()
	_draw_floats()
	_draw_stats_bar()
	_draw_weapon_tray()
	_draw_crosshair()
	_draw_touch()
	_draw_banner()
	if _overlay == "bag" or str(raid.state) == "bag":
		_draw_bag()
	if _overlay == "cards" or str(raid.state) == "levelup":
		_draw_cards()
	if _overlay == "pause" or str(raid.state) == "paused":
		_draw_pause()
	if _overlay == "result" or str(raid.state) == "dead":
		_draw_result()
	_draw_toast()
	if _dmg_flash > 0.0:
		draw_rect(Rect2(0, 0, 1920, 1080), Color(0.72, 0.10, 0.07, _dmg_flash))


func _w2s(p: Vector2) -> Vector2:
	var cam = raid.camera
	if cam == null:
		return p
	return (p - cam.get_screen_center_position()) * cam.zoom / scale + UI.local_viewport_rect(self).get_center()


func _draw_scraps() -> void:
	var view := UI.local_viewport_rect(self).grow(40.0)
	var tex = _tex("res://assets/art/icons/scrap.png")
	for s in raid.scraps:
		var p := _w2s(s["pos"] as Vector2) + Vector2(0, sin(_t * 4.0 + float(s["t"]) * 3.0) * 3.0)
		if not view.has_point(p):
			continue
		draw_circle(p + Vector2(0, 8), 10.0, Color(0, 0, 0, 0.35))
		if tex:
			var sz := Vector2(30, 30) if bool(s.get("boss", false)) else Vector2(22, 22)
			draw_texture_rect(tex, Rect2(p - sz * 0.5, sz), false, Color(1, 1, 1, 1.0))
		else:
			draw_circle(p, 8, Color(0.95, 0.75, 0.30))


## 恢复道具掉落物：物品图标 + 上下浮动 + 底影
func _draw_drops() -> void:
	for dr in raid.drops:
		var p := _w2s(dr["pos"] as Vector2) + Vector2(0, sin(_t * 3.4 + float(dr["t"]) * 2.6) * 3.0)
		var iid := str(dr["id"])
		var tex = _tex("res://assets/art/icons/%s.png" % str(Game.item(iid).get("icon", "")))
		draw_circle(p + Vector2(0, 9), 10.0, Color(0, 0, 0, 0.35))
		if tex:
			var sz := 26.0
			draw_texture_rect(tex, Rect2(p - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false, Color(1, 1, 1, 1.0))
		else:
			draw_circle(p, 8, Color(0.72, 0.86, 0.95))


func _draw_bullets() -> void:
	for b in raid.bullets:
		var p := _w2s(b["pos"] as Vector2)
		var v: Vector2 = (b["vel"] as Vector2).normalized()
		var q := _w2s((b["pos"] as Vector2) - v * 22.0)
		draw_line(q, p, Color(1.0, 0.85, 0.45, 0.55), 4.0, true)
		draw_line(q, p, Color(1.0, 0.97, 0.82, 0.95), 1.6, true)


func _draw_floats() -> void:
	for f in raid.floats:
		var p := _w2s(f["pos"] as Vector2)
		p.y -= (0.8 - float(f["t"])) * 34.0
		var a: float = clampf(float(f["t"]) / 0.8, 0.0, 1.0)
		var col: Color = f["col"]
		draw_string(UI.font("display"), p + Vector2(1, 1), str(f["text"]), HORIZONTAL_ALIGNMENT_CENTER, 80, UI.fs_draw(17), Color(0, 0, 0, 0.8 * a))
		draw_string(UI.font("display"), p, str(f["text"]), HORIZONTAL_ALIGNMENT_CENTER, 80, UI.fs_draw(17), Color(col.r, col.g, col.b, a))


func _draw_touch() -> void:
	if not Game.is_touch() or raid == null:
		return
	var st: Dictionary = raid.get("touch_state")
	var mc: Vector2 = raid.TOUCH_MOVE_CENTER
	var radius: float = raid.TOUCH_MOVE_RADIUS
	draw_circle(mc, radius, Color(0.9, 0.85, 0.7, 0.10))
	draw_arc(mc, radius, 0, TAU, 40, Color(0.9, 0.8, 0.55, 0.45), 2.0)
	var mv: Vector2 = st.get("move", Vector2.ZERO)
	if mv.length() > 0.05:
		draw_circle(mc + mv.normalized() * 70.0, 34.0, Color(1, 1, 1, 0.5))
	draw_circle(mc, 40.0, Color(0.95, 0.9, 0.75, 0.4))
	for b in [{"id": "背包", "c": Vector2(1600, 850)}, {"id": "暂停", "c": Vector2(1740, 850)}]:
		var press: bool = st.get("btn", "") == str(b["id"])
		draw_circle(b["c"], 46.0, Color(0.08, 0.09, 0.085, 0.8))
		draw_arc(b["c"], 46.0, 0, TAU, 30, Color(0.62, 0.56, 0.4, 0.9 if press else 0.7), 2.0)
		draw_string(UI.font("body"), b["c"] + Vector2(-40, 7), str(b["id"]), HORIZONTAL_ALIGNMENT_CENTER, 80, UI.fs_draw(16), UI.INK)


func _draw_stats_bar() -> void:
	var p = raid.player
	if p == null:
		return
	draw_set_transform(Vector2(0, 430))
	draw_rect(Rect2(18, 10, 584, 154), Color(0.02, 0.027, 0.025, 0.86))
	draw_rect(Rect2(18, 10, 584, 154), UI.AMBER_DIM, false, 1.0)
	# 血条
	draw_rect(Rect2(28, 24, 380, 26), Color(0.06, 0.07, 0.06, 0.85))
	var hp_ratio := clampf(float(p.hp) / maxf(1.0, float(p.max_hp)), 0.0, 1.0)
	draw_rect(Rect2(30, 26, 376 * hp_ratio, 22), Color(0.78, 0.24, 0.20) if hp_ratio < 0.35 else Color(0.52, 0.78, 0.42))
	draw_rect(Rect2(414, 24, 172, 26), Color(0.04, 0.05, 0.04, 0.93))
	draw_string(UI.font("body"), Vector2(421, 44), "生命 %d / %d" % [int(ceil(float(p.hp))), int(p.max_hp)], HORIZONTAL_ALIGNMENT_LEFT, 158, UI.fs_draw(16), UI.INK)
	# 护甲条（护甲池存量）：有护甲时显示在血条下方
	var _abase: float = float(p._armor_base)
	var xp_y := 56.0
	if _abase > 0.0:
		draw_rect(Rect2(28, 54, 380, 16), Color(0.06, 0.07, 0.06, 0.85))
		var ar := clampf(float(p.armor_pool) / maxf(1.0, _abase), 0.0, 1.0)
		draw_rect(Rect2(30, 56, 376 * ar, 12), Color(0.42, 0.62, 0.74))
		draw_rect(Rect2(414, 52, 172, 22), Color(0.04, 0.05, 0.04, 0.93))
		draw_string(UI.font("body"), Vector2(421, 69), "护甲 %d / %d" % [int(round(p.armor_pool)), int(round(_abase))], HORIZONTAL_ALIGNMENT_LEFT, 158, UI.fs_draw(13), UI.INK)
		xp_y = 78.0
	# 废料经验条
	draw_rect(Rect2(28, xp_y, 380, 10), Color(0.06, 0.07, 0.06, 0.85))
	var xr := clampf(float(raid.xp) / maxf(1.0, float(raid.xp_need)), 0.0, 1.0)
	draw_rect(Rect2(28, xp_y, 380 * xr, 10), Color(0.90, 0.70, 0.30))
	var scrap_tex = _tex("res://assets/art/icons/scrap.png")
	if scrap_tex:
		draw_texture_rect(scrap_tex, Rect2(412, xp_y - 6, 22, 22), false, Color(1, 1, 1, 0.95))
	draw_string(UI.font("mono"), Vector2(440, xp_y + 12), "%d / %d" % [int(raid.xp), int(raid.xp_need)], HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), UI.MUTE)
	draw_string(UI.font("body"), Vector2(28, xp_y + 36), "Lv %d · 背包 %d 件" % [int(raid.level), p.bag.items.size()], HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), UI.AMBER)
	# 装备上限：枪/近战/投掷/护甲（当前/上限，随等级增加）
	draw_string(UI.font("body"), Vector2(28, xp_y + 58), "枪 %d/%d · 近战 %d/%d · 投掷 %d/%d · 护甲 %d/%d" % [
		p.guns.size(), raid.equip_cap("weapon"),
		p.melees.size(), raid.equip_cap("melee"),
		p.nades.size(), raid.equip_cap("explosive"),
		raid._bag_type_count("armor"), raid.equip_cap("armor")],
		HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), Color(0.62, 0.66, 0.58))

	draw_set_transform(Vector2.ZERO)
	_draw_info()


func _draw_info() -> void:
	draw_rect(Rect2(18, 24, 410, 122), Color(0.02, 0.027, 0.025, 0.86))
	draw_rect(Rect2(18, 24, 410, 122), UI.AMBER_DIM, false, 1.0)
	draw_string(UI.font("body"), Vector2(38, 63), "第 %d 波" % int(raid.wave), HORIZONTAL_ALIGNMENT_LEFT, 360, UI.fs_draw(29), UI.INK)
	draw_string(UI.font("mono"), Vector2(38, 96), "%02d : %02d" % [int(raid.time / 60.0), int(raid.time) % 60], HORIZONTAL_ALIGNMENT_LEFT, 134, UI.fs_draw(15), UI.MUTE)
	draw_string(UI.font("body"), Vector2(180, 96), "下一波 %d 秒" % int(maxf(0.0, 20.0 - float(raid.wave_t))), HORIZONTAL_ALIGNMENT_LEFT, 222, UI.fs_draw(15), UI.MUTE)
	draw_string(UI.font("body"), Vector2(38, 126), "击杀 %d  /  场上 %d" % [int(raid.kills), raid.enemies.size()], HORIZONTAL_ALIGNMENT_LEFT, 360, UI.fs_draw(14), UI.MUTE)


func _draw_weapon_tray() -> void:
	var p = raid.player
	if p == null:
		return
	var x := 358.0 if Game.is_touch() else 28.0
	var y := 950.0
	var i := 0
	var columns := floori((1890.0 - x) / 78.0)
	var slot := func(index: int) -> Rect2:
		return Rect2(x + (index % columns) * 78.0, y - floorf(float(index) / columns) * 78.0, 70, 70)
	# 全部枪械都画（上限随等级，不再固定 6 格）
	for g in p.guns:
		var d: Dictionary = g["d"]
		var tex = _tex("res://assets/art/icons/%s.png" % str(d.get("icon", "")))
		var box: Rect2 = slot.call(i)
		draw_rect(box, Color(0.05, 0.06, 0.055, 0.92))
		draw_rect(box, Color(0.30, 0.28, 0.22, 0.95), false, 1.0)
		if tex:
			_draw_icon_fit(tex, box.grow(-7))
		var mag := int(g["mag"])
		var mx := int(g["mag_max"])
		draw_string(UI.font("mono"), box.position + Vector2(4, 12), "%d/%d" % [mag, mx], HORIZONTAL_ALIGNMENT_RIGHT, 62, UI.fs_draw(11), UI.AMBER if mag > 0 else UI.RED)
		if float(g["reload_t"]) > 0.0:
			draw_rect(Rect2(box.position.x + 4, box.end.y - 6, (box.size.x - 8) * 0.5, 3), Color(0.9, 0.7, 0.3))
		i += 1
		if i >= 24:
			break
	if not p.melee.is_empty():
		var md: Dictionary = p.melee["d"]
		var box2: Rect2 = slot.call(i)
		draw_rect(box2, Color(0.05, 0.06, 0.055, 0.92))
		draw_rect(box2, Color(0.55, 0.34, 0.24, 0.95), false, 1.0)
		var t2 = _tex("res://assets/art/icons/%s.png" % str(md.get("icon", "")))
		if t2:
			_draw_icon_fit(t2, box2.grow(-7))
		i += 1
	# 投掷物（橙框区分）
	for nd in p.nades:
		var ndd: Dictionary = nd["d"]
		var box3: Rect2 = slot.call(i)
		draw_rect(box3, Color(0.05, 0.06, 0.055, 0.92))
		draw_rect(box3, Color(0.62, 0.45, 0.25, 0.95), false, 1.0)
		var t3 = _tex("res://assets/art/icons/%s.png" % str(ndd.get("icon", "")))
		if t3:
			_draw_icon_fit(t3, box3.grow(-7))
		i += 1
		if i >= 24:
			break
	var controls := "左摇杆移动 · 自动瞄准射程内目标 · 点按「背包」管理装备" if Game.is_touch() else "WASD 移动 · 鼠标瞄准（自动开火 / 自动挥砍）· Tab 背包 · Esc 暂停"
	draw_string(UI.font("body"), Vector2(x, 1044), controls, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(14), Color(0.78, 0.75, 0.66))


func _draw_icon_fit(tex, rc: Rect2) -> void:
	if tex == null:
		return
	var tw := float(tex.get_width())
	var th := float(tex.get_height())
	var k: float = minf(rc.size.x / maxf(1.0, tw), rc.size.y / maxf(1.0, th))
	var sz := Vector2(tw, th) * k
	draw_texture_rect(tex, Rect2(rc.position + (rc.size - sz) * 0.5, sz), false, Color(1, 1, 1, 0.98))


func _draw_crosshair() -> void:
	var p = raid.player
	if str(raid.state) != "playing" or p == null:
		return
	var m := get_local_mouse_position()
	if Game.is_touch():
		var world_to_hud: Transform2D = get_global_transform_with_canvas().affine_inverse() * p.get_canvas_transform()
		m = world_to_hud * p.aim_point
		if not UI.local_viewport_rect(self).grow(-28).has_point(m):
			m = world_to_hud * (p.shot_origin() + p.aim * 220.0)
	var col := Color(1.0, 0.86, 0.52, 0.95)
	const ARM := 12.0
	for axis in [Vector2.RIGHT, Vector2.DOWN]:
		draw_line(m - axis * ARM, m + axis * ARM, Color(0, 0, 0, 0.85), 4.0, true)
		draw_line(m - axis * ARM, m + axis * ARM, col, 2.0, true)
	if not p.guns.is_empty() and float(p.guns[0]["reload_t"]) > 0.0:
		var g0: Dictionary = p.guns[0]
		var rr: float = float(g0["reload_t"]) / maxf(0.01, float(g0.get("reload_t0", 1.0)))
		draw_arc(m, ARM + 7.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(1.0 - rr, 0.0, 1.0), 32, UI.GREEN, 2.4)


func _draw_banner() -> void:
	if _banner_t <= 0.0:
		return
	var a: float = clampf(_banner_t / 0.6, 0.0, 1.0)
	draw_string(UI.font("body"), Vector2(460, 210), _banner_title, HORIZONTAL_ALIGNMENT_CENTER, 1000, UI.fs_draw(38), Color(_banner_col.r, _banner_col.g, _banner_col.b, a))
	draw_string(UI.font("mono"), Vector2(460, 242), _banner_sub, HORIZONTAL_ALIGNMENT_CENTER, 1000, UI.fs_draw(15), Color(0.82, 0.78, 0.66, a))


func _draw_toast() -> void:
	if _toast_t <= 0.0:
		return
	var a: float = clampf(_toast_t / 0.5, 0.0, 1.0)
	draw_rect(Rect2(660, 884, 600, 38), Color(0.03, 0.04, 0.035, 0.88 * a))
	draw_string(UI.font("body"), Vector2(660, 910), _toast_text, HORIZONTAL_ALIGNMENT_CENTER, 600, UI.fs_draw(15), Color(0.92, 0.86, 0.70, a))


# ---------------------------------------------------------------- 背包
func _draw_bag() -> void:
	var p = raid.player
	if p == null:
		return
	draw_rect(UI.local_viewport_rect(self), Color(0.01, 0.015, 0.014, 0.80))
	var origin: Vector2 = raid.bag_origin()
	var cell: float = raid.BAG_CELL
	var cols: int = int(raid.bag_cols)
	var rows: int = int(raid.bag_rows)
	# 面板/格子对齐 InventoryUI._draw_grid（底板 + 内框 + 单元底/描边）
	var grid := Rect2(origin - Vector2(6, 6), Vector2(cols * cell + 12, rows * cell + 12))
	draw_rect(grid, Color(0.02, 0.026, 0.026, 0.95))
	draw_rect(grid, Color(0.32, 0.33, 0.27, 0.95), false, 1.5)
	draw_string(UI.font("body"), Vector2(grid.position.x, grid.position.y - 34), "背包", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(30), UI.INK)
	var touch := Game.is_touch()
	if touch:
		for i in raid.TOUCH_BAG_ACTIONS.size():
			var action: Rect2 = raid.touch_bag_action_rect(i)
			draw_rect(action, Color(0.11, 0.12, 0.10))
			draw_rect(action, UI.AMBER, false, 1.5)
			draw_string(UI.font("body"), action.position + Vector2(0, 33), raid.TOUCH_BAG_ACTIONS[i], HORIZONTAL_ALIGNMENT_CENTER, action.size.x, UI.fs_draw(18), UI.INK)
	else:
		var hint_pos := Vector2(grid.position.x, grid.end.y + 25)
		draw_string(UI.font("body"), hint_pos, "左键使用 · 右键拆解 · R 旋转", HORIZONTAL_ALIGNMENT_LEFT, grid.size.x, UI.fs_draw(13), UI.INK)
		draw_string(UI.font("body"), hint_pos + Vector2(0, 23), "G 自动整理 · Tab 返回战斗", HORIZONTAL_ALIGNMENT_LEFT, grid.size.x, UI.fs_draw(13), UI.INK)
	for y in rows:
		for x in cols:
			var r := Rect2(origin + Vector2(x, y) * cell + Vector2(1, 1), Vector2(cell - 2, cell - 2))
			draw_rect(r, Color(0.060, 0.070, 0.066, 0.95))
			draw_rect(r, Color(0.33, 0.35, 0.30, 0.95), false, 1.3)
	# 悬停单元高亮（同 InventoryUI 悬停语义）
	var _mouse: Vector2 = raid.touch_bag_pointer if touch else get_local_mouse_position()
	var _drag: Dictionary = raid.get("_bag_drag") if raid.get("_bag_drag") != null else {}
	var select_pos: Vector2 = raid.touch_bag_selection if touch else _mouse
	var _hc := Vector2i(int(floor((select_pos.x - origin.x) / cell)), int(floor((select_pos.y - origin.y) / cell)))
	var bag = p.bag
	if _hc.x >= 0 and _hc.y >= 0 and _hc.x < cols and _hc.y < rows and raid.state == "bag":
		draw_rect(Rect2(origin + Vector2(_hc.x, _hc.y) * cell, Vector2(cell, cell)), Color(0.92, 0.72, 0.34, 0.08))
		draw_rect(Rect2(origin + Vector2(_hc.x, _hc.y) * cell, Vector2(cell, cell)), Color(0.92, 0.72, 0.34, 0.6), false, 1.5)
	# 拖拽虚影 + 目标落格预览（对齐 InventoryUI 的拖拽绘制）
	if not _drag.is_empty() and bool(_drag.get("moved", false)):
		var dgi := int(_drag.get("idx", -1))
		var off: Vector2 = _drag.get("offset", Vector2.ZERO)
		var drot := int(_drag.get("rot", 0))
		if dgi >= 0 and dgi < bag.items.size():
			var dit: Dictionary = bag.items[dgi]
			var did := str(dit.get("id", ""))
			var dd: Dictionary = Game.item(did)
			var dmm: Array = bag.mask_of(did, drot)
			var dw := 0
			for drow in dmm:
				dw = maxi(dw, str(drow).length())
			var dh := dmm.size()
			var gorigin := _mouse - off
			var grc := Rect2(gorigin, Vector2(dw, dh) * cell)
			var gcol: Color = Game.rarity_color(str(dd.get("rarity", "common")))
			draw_rect(grc.grow(-2), Color(0.075, 0.085, 0.080, 0.8))
			draw_rect(grc.grow(-2), gcol, false, 1.6)
			var gtex = _tex("res://assets/art/icons/%s.png" % str(dd.get("icon", "")))
			if gtex:
				_draw_icon_fit(gtex, grc.grow(-8))
			# 目标落格：按物品原点落点，绿=可放 / 红=不可放
			var tgt := Vector2i(int(floor((gorigin.x - origin.x) / cell)), int(floor((gorigin.y - origin.y) / cell)))
			if tgt.x >= 0 and tgt.y >= 0 and tgt.x + dw <= cols and tgt.y + dh <= rows:
				var okp: bool = bag.can_place(did, tgt.x, tgt.y, drot, dgi)
				draw_rect(Rect2(origin + Vector2(tgt.x, tgt.y) * cell, Vector2(dw, dh) * cell),
					Color(0.45, 0.78, 0.45, 0.25) if okp else Color(0.85, 0.3, 0.25, 0.25), true)
			else:
				draw_rect(Rect2(origin + Vector2(tgt.x, tgt.y) * cell, Vector2(dw, dh) * cell),
					Color(0.85, 0.3, 0.25, 0.25), true)

	var _dg: Dictionary = raid.get("_bag_drag") if raid.get("_bag_drag") != null else {}
	var _dg_idx: int = int(_dg.get("idx", -1))
	var _dg_moved: bool = bool(_dg.get("moved", false))
	for it in bag.items:
		var id := str(it.get("id", ""))
		var rot := int(it.get("rot", 0))
		if _dg_moved and bag.items.find(it) == _dg_idx:
			continue   # 拖拽中的物品改为跟随鼠标绘制
		var mask: Array = bag.mask_of(id, rot)
		var w := 0
		for row in mask:
			w = maxi(w, str(row).length())
		var h := mask.size()
		var rc := Rect2(origin + Vector2(int(it.get("x", 0)), int(it.get("y", 0))) * cell, Vector2(w, h) * cell)
		var d: Dictionary = Game.item(id)
		var rarity := str(d.get("rarity", "common"))
		var col: Color = Game.rarity_color(rarity)   # 与 InventoryUI 同一稀有度配色
		# 物品形状：对齐 InventoryUI._draw_item——按掩码逐格填充，外缘内缩 2px、内部连续不出现格线
		var fill := Color(0.075, 0.085, 0.080, 0.98)
		var inset := 2.0
		for yy in mask.size():
			var row: String = str(mask[yy])
			for xx in row.length():
				if row[xx] != "#":
					continue
				var up := yy > 0 and (mask[yy - 1] as String)[xx] == "#"
				var down := yy < mask.size() - 1 and (mask[yy + 1] as String)[xx] == "#"
				var left := xx > 0 and row[xx - 1] == "#"
				var right := xx < row.length() - 1 and row[xx + 1] == "#"
				var x0 := rc.position.x + xx * cell + (0.0 if left else inset)
				var x1 := rc.position.x + (xx + 1) * cell - (0.0 if right else inset)
				var y0 := rc.position.y + yy * cell + (0.0 if up else inset)
				var y1 := rc.position.y + (yy + 1) * cell - (0.0 if down else inset)
				draw_rect(Rect2(Vector2(x0, y0), Vector2(x1 - x0, y1 - y0)), fill)
				var edge := col * Color(1, 1, 1, 0.95)
				if not up:
					draw_line(Vector2(x0, y0), Vector2(x1, y0), edge, 1.7)
				if not down:
					draw_line(Vector2(x0, y1), Vector2(x1, y1), edge, 1.7)
				if not left:
					draw_line(Vector2(x0, y0), Vector2(x0, y1), edge, 1.7)
				if not right:
					draw_line(Vector2(x1, y0), Vector2(x1, y1), edge, 1.7)
		var tex = _tex("res://assets/art/icons/%s.png" % str(d.get("icon", "")))
		if tex:
			# 图标随 rot 旋转（对齐 InventoryUI：旋转外包尺寸贴合占格）
			var iw: float = tex.get_width()
			var ih: float = tex.get_height()
			var total_rot := float(rot) * PI * 0.5
			var pad := 8.0
			var bw: float = rc.size.x - pad * 2
			var bh: float = rc.size.y - pad * 2
			var ico_c := absf(cos(total_rot))
			var ico_s := absf(sin(total_rot))
			var ico_rw: float = iw * ico_c + ih * ico_s
			var ico_rh: float = iw * ico_s + ih * ico_c
			var ico_k: float = minf(bw / maxf(1.0, ico_rw), bh / maxf(1.0, ico_rh))
			draw_set_transform(rc.position + rc.size * 0.5, total_rot, Vector2.ONE)
			draw_texture_rect(tex, Rect2(Vector2(-iw * ico_k * 0.5, -ih * ico_k * 0.5), Vector2(iw * ico_k, ih * ico_k)), false, Color(1, 1, 1, 1))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# 数量角标：对齐 InventoryUI——右对齐框收进物品内（此前框在物品右缘外，角标跑进右一格）
		var cnt: int = bag.count_of(it)
		if cnt > 1:
			var label := "x%d" % cnt
			var lp := rc.position + rc.size - Vector2(50, 5)
			draw_string(UI.font("body"), lp + Vector2(1, 1), label, HORIZONTAL_ALIGNMENT_RIGHT, 44, UI.fs_draw(13), Color(0, 0, 0, 0.9))
			draw_string(UI.font("body"), lp, label, HORIZONTAL_ALIGNMENT_RIGHT, 44, UI.fs_draw(13), Color(1, 1, 1, 1))

	# 右侧统计
	var sx := grid.end.x + 46.0
	var sy := grid.position.y + 6.0
	var guns := 0
	var melee := 0
	var buffs := 0
	for it2 in bag.items:
		var t := str(Game.item(str(it2.get("id", ""))).get("type", ""))
		if t == "weapon":
			guns += 1
		elif t == "melee":
			melee += 1
		elif t == "buff":
			buffs += 1
	draw_string(UI.font("body"), Vector2(sx, sy), "枪 %d/%d · 近战 %d/%d · 护甲 %d/%d · 投掷 %d/%d" % [
		guns, raid.equip_cap("weapon"), melee, raid.equip_cap("melee"),
		raid._bag_type_count("armor"), raid.equip_cap("armor"),
		raid._bag_type_count("explosive"), raid.equip_cap("explosive")],
		HORIZONTAL_ALIGNMENT_LEFT, 420, UI.fs_draw(17), UI.INK)
	var rows_txt := [
		["枪械伤害", "%+d%%" % int(round(p._eff("dmg") * 100.0))],
		["近战伤害", "%+d%%" % int(round(p._eff("dmg", "melee") * 100.0))],
		["射速", "%+d%%" % int(round(p._eff("rpm") * 100.0))],
		["暴击", "%+d%%" % int(round(p._eff("crit") * 100.0))],
		["穿透", "%+d" % int(p._eff("pierce"))],
		["护甲池", "%d" % int(round(p.armor_pool))],
		["移速", "%+d%%" % int(round((p.speed / maxf(1.0, p.base_speed) - 1.0) * 100.0))],
		["拾取半径", "%d" % int(p.pickup)],
		["近战减伤", "%+d%%" % int(round(p.melee_resist * 100.0))],
		["受伤减免", "%+d%%" % int(round(p.damage_reduce * 100.0))],
	]
	var ry := sy + 40.0
	for r in rows_txt:
		draw_string(UI.font("body"), Vector2(sx, ry), str(r[0]), HORIZONTAL_ALIGNMENT_LEFT, 220, UI.fs_draw(15), UI.MUTE)
		draw_string(UI.font("mono"), Vector2(sx + 210, ry), str(r[1]), HORIZONTAL_ALIGNMENT_RIGHT, 120, UI.fs_draw(15), UI.AMBER)
		ry += 34.0

	# 武器明细
	ry += 10.0
	draw_string(UI.font("body"), Vector2(sx, ry), "武器：", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(15), UI.MUTE)
	ry += 30.0
	for g in p.guns:
		var w2: Dictionary = g["d"].get("weapon", {})
		draw_string(UI.font("body"), Vector2(sx, ry), "%s  %d/%d" % [str(g["d"].get("name", "")), int(g["mag"]), int(g["mag_max"])], HORIZONTAL_ALIGNMENT_LEFT, 360, UI.fs_draw(14), Color(0.86, 0.82, 0.72))
		ry += 26.0
	if not p.melee.is_empty():
		draw_string(UI.font("body"), Vector2(sx, ry), "近战：%s" % str(p.melee["d"].get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, 360, UI.fs_draw(14), Color(0.86, 0.82, 0.72))
		ry += 26.0
	if not p.nades.is_empty():
		draw_string(UI.font("body"), Vector2(sx, ry), "投掷物：%s（自动）" % str(p.nades[0]["d"].get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, 360, UI.fs_draw(14), Color(0.86, 0.82, 0.72))

	# 悬停提示：与搜打撤 InventoryUI 相同的 tooltip_sections 五段式
	var m := get_local_mouse_position()
	var cell_i := Vector2i(int(floor((m.x - origin.x) / cell)), int(floor((m.y - origin.y) / cell)))
	if cell_i.x >= 0 and cell_i.y >= 0 and cell_i.x < cols and cell_i.y < rows:
		var idx := _bag_item_at(cell_i)
		if idx >= 0:
			var iid := str(bag.items[idx].get("id", ""))
			var sec := UI.tooltip_sections(Game.item(iid))
			var w := 440.0
			var body := UI.font("body")
			var sum_lines := _wrap_text(str(sec["summary"]), w - 30.0, body, 13)
			var et_lines := _wrap_text("◆ " + str(sec["et"]), w - 30.0, body, 13) if str(sec["et"]) != "" else PackedStringArray()
			var desc_lines := _wrap_text(str(sec["desc"]), w - 30.0, body, 12)
			var th := 78.0 + (sum_lines.size() + et_lines.size()) * 23.0 + (desc_lines.size() * 21.0 if str(sec["desc"]) != "" else 0.0)
			var tip := Rect2(clampf(m.x + 18.0, 12.0, 1920.0 - w), clampf(m.y + 12.0, 12.0, 1080.0 - th - 8.0), w, th)
			draw_rect(tip, Color(0.015, 0.02, 0.02, 0.98))
			draw_rect(tip, Game.rarity_color(str(Game.item(iid).get("rarity", "common"))) * Color(1, 1, 1, 0.8), false, 2.0)
			draw_string(body, tip.position + Vector2(14, 28), str(sec["title"]), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(20), UI.INK)
			draw_string(UI.font("mono"), tip.position + Vector2(14, 50), str(sec["tline"]), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(11), UI.MUTE)
			var ty := tip.position.y + 78.0
			for line in sum_lines:
				draw_string(body, Vector2(tip.position.x + 14, ty), str(line), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(13), UI.AMBER)
				ty += 23.0
			for line in et_lines:
				draw_string(body, Vector2(tip.position.x + 14, ty), str(line), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(13), Color(1.0, 0.66, 0.22))
				ty += 23.0
			ty += 4.0
			for line in desc_lines:
				draw_string(body, Vector2(tip.position.x + 14, ty), str(line), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(12), Color(0.78, 0.77, 0.70))
				ty += 21.0
				ty += 24.0


## 文本按宽度换行（与 InventoryUI._wrap_text 行为一致，避免长词条越界）
func _wrap_text(text: String, width: float, font: Font, font_size: int) -> PackedStringArray:
	var out := PackedStringArray()
	if text.is_empty():
		return out
	var fs := UI.fs_draw(font_size)
	for block in text.split("
"):
		var cur := ""
		for ch_i in block.length():
			var ch := str(block[ch_i])
			if ch == " ":
				pass
			var test := cur + ch
			if font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width and cur != "":
				out.append(cur)
				cur = ch.lstrip(" ")
			else:
				cur = test
		if cur != "":
			out.append(cur)
	return out


func _bag_item_at(cell: Vector2i) -> int:
	var bag = raid.player.bag
	for i in bag.items.size():
		var it: Dictionary = bag.items[i]
		var mask: Array = bag.mask_of(str(it.get("id", "")), int(it.get("rot", 0)))
		var mx := cell.x - int(it.get("x", 0))
		var my := cell.y - int(it.get("y", 0))
		if my < 0 or my >= mask.size():
			continue
		var row := str(mask[my])
		if mx >= 0 and mx < row.length() and row[mx] == "#":
			return i
	return -1


# ---------------------------------------------------------------- 卡片 / 暂停 / 结算
func _draw_cards() -> void:
	draw_rect(UI.local_viewport_rect(self), Color(0.01, 0.015, 0.014, 0.78))
	var panel := Rect2(460, 240, 1000, _card_height + 224)
	draw_rect(panel, Color(0.035, 0.042, 0.040, 0.98))
	draw_rect(panel, Color(0.55, 0.44, 0.24, 0.95), false, 2.0)
	draw_string(UI.font("body"), Vector2(460, 300), "升 级 · 选择一件装备", HORIZONTAL_ALIGNMENT_CENTER, 1000, UI.fs_draw(30), UI.INK)
	var hint := "点按卡片，装备会放入背包" if Game.is_touch() else "点击卡片或按 1 / 2 / 3，装备会放入背包"
	draw_string(UI.font("body"), Vector2(460, 334), hint, HORIZONTAL_ALIGNMENT_CENTER, 1000, UI.fs_draw(14), UI.MUTE)
	for i in _cards.size():
		var c: Dictionary = _cards[i]
		var rc := _card_rect(i)
		var rarity := str(c.get("rarity", "common"))
		var col: Color = RARITY_COL.get(rarity, Color(0.7, 0.7, 0.7))
		draw_rect(rc, Color(0.055, 0.065, 0.060, 0.98))
		draw_rect(rc, Color(0.34, 0.33, 0.25, 0.95), false, 2.0)
		draw_rect(Rect2(rc.position.x, rc.position.y, rc.size.x, 4), col)
		draw_string(UI.font("mono"), Vector2(rc.position.x + 12, rc.position.y + 26), "0%d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), UI.AMBER)
		draw_string(UI.font("mono"), Vector2(rc.position.x, rc.position.y + 26), _rarity_cn(rarity), HORIZONTAL_ALIGNMENT_RIGHT, rc.size.x - 12, UI.fs_draw(12), col)
		var tex = _tex("res://assets/art/icons/%s.png" % str(c.get("icon", "")))
		if tex:
			_draw_icon_fit(tex, Rect2(rc.position + Vector2(rc.size.x * 0.5 - 34.0, 42.0), Vector2(68, 68)))
		draw_string(UI.font("body"), Vector2(rc.position.x, rc.position.y + 140), str(c.get("title", "")), HORIZONTAL_ALIGNMENT_CENTER, rc.size.x, UI.fs_draw(20), UI.INK)
		draw_string(UI.font("mono"), Vector2(rc.position.x, rc.position.y + 162), str(c.get("sub", "")), HORIZONTAL_ALIGNMENT_CENTER, rc.size.x, UI.fs_draw(12), UI.MUTE)
		var yy := rc.position.y + 186.0
		for line in _card_lines[i]:
			draw_string(UI.font("body"), Vector2(rc.position.x + 12, yy), str(line), HORIZONTAL_ALIGNMENT_CENTER, rc.size.x - 24, UI.fs_draw(13), Color(0.82, 0.80, 0.72))
			yy += 22.0
	draw_string(UI.font("body"), Vector2(460, panel.end.y - 18), "选项只包含背包能放下的装备", HORIZONTAL_ALIGNMENT_CENTER, 1000, UI.fs_draw(12), UI.MUTE)


func _rarity_cn(r: String) -> String:
	match r:
		"uncommon":
			return "优秀"
		"rare":
			return "稀有"
		"epic":
			return "史诗"
		"legendary":
			return "传说"
	return "普通"


func _draw_pause() -> void:
	draw_rect(UI.local_viewport_rect(self), Color(0.01, 0.015, 0.014, 0.80))
	var rc := Rect2(660, 380, 600, 397 if Game.is_touch() and is_instance_valid(raid.main) else 330)
	draw_rect(rc, Color(0.035, 0.042, 0.040, 0.98))
	draw_rect(rc, Color(0.55, 0.44, 0.24, 0.95), false, 2.0)
	draw_string(UI.font("body"), Vector2(660, 440), "暂 停", HORIZONTAL_ALIGNMENT_CENTER, 600, UI.fs_draw(32), UI.INK)
	draw_string(UI.font("body"), Vector2(660, 482), "第 %d 波 · 击杀 %d · Lv %d" % [int(raid.wave), int(raid.kills), int(raid.level)], HORIZONTAL_ALIGNMENT_CENTER, 600, UI.fs_draw(14), UI.MUTE)
	if Game.is_touch():
		draw_string(UI.font("body"), Vector2(660, 530), "左摇杆移动 · 自动攻击 · 背包内管理装备", HORIZONTAL_ALIGNMENT_CENTER, 600, UI.fs_draw(14), UI.MUTE)
	else:
		draw_string(UI.font("body"), Vector2(660, 703), "Esc 继续", HORIZONTAL_ALIGNMENT_CENTER, 600, UI.fs_draw(12), UI.MUTE)


func _draw_result() -> void:
	draw_rect(UI.local_viewport_rect(self), Color(0.01, 0.015, 0.014, 0.84))
	draw_rect(Rect2(520, 230, 880, 610), Color(0.03, 0.036, 0.036, 0.98))
	draw_rect(Rect2(520, 230, 880, 610), Color(0.62, 0.28, 0.22, 0.9), false, 2.0)
	draw_string(UI.font("body"), Vector2(520, 306), "被 尸 潮 淹 没", HORIZONTAL_ALIGNMENT_CENTER, 880, UI.fs_draw(48), Color(0.85, 0.42, 0.34))
	draw_string(UI.font("body"), Vector2(520, 342), "背包里的装备与这里的一切都留在封锁区", HORIZONTAL_ALIGNMENT_CENTER, 880, UI.fs_draw(14), UI.MUTE)
	var total := int(float(_result.get("time", 0.0)))
	var rows := [
		["坚持时间", "%02d : %02d" % [int(total / 60.0), total % 60]],
		["到达波次", "第 %d 波" % int(_result.get("wave", 1))],
		["击杀数量", str(int(_result.get("kills", 0)))],
		["最终等级", "Lv %d" % int(_result.get("level", 1))],
		["背包 / 武器", "%d 件 / %d 把" % [int(_result.get("bag", 0)), int(_result.get("guns", 0))]],
	]
	for i in rows.size():
		var y := 420 + i * 52
		draw_string(UI.font("body"), Vector2(600, y), str(rows[i][0]), HORIZONTAL_ALIGNMENT_LEFT, 240, UI.fs_draw(17), UI.MUTE)
		draw_string(UI.font("mono"), Vector2(900, y), str(rows[i][1]), HORIZONTAL_ALIGNMENT_RIGHT, 320, UI.fs_draw(18), UI.INK)
