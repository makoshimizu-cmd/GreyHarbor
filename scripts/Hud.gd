extends Control
## 战局 HUD：生命/护甲/体力、武器弹药、计时、小地图、交互提示、准星、暂停与结算。

var raid: Node
var player: Node
var model: InventoryModel
var minimap: MiniMap

var _t := 0.0
var _hitmark_t := 0.0
var _live_t := 0.0                # 文字 HUD 节流计时
var _hitmark_crit := false
var _hitmark_head := false
var _boss_visible := false
var _boss_name := ""
var _boss_ratio := 1.0
var _extract_visible := false
var _extract_ratio := 0.0
var _prompt_text := ""
var _prompt_progress := -1.0
var _hit_dirs: Array = []
var _log_box: VBoxContainer
var _logs: Array = []

var _timer_label: Label
var _timer_heading: Label
var _sub_timer_label: Label
var _zone_label: Label
var _objective_label: Label
var _kill_label: Label
var _weapon_label: Label
var _ammo_label: Label
var _spare_label: Label
var _melee_label: Label
var _prompt_label: Label
var _boss_label: Label
var _banner_title: Label
var _banner_sub: Label
var _throw_charge := -1.0
var _throw_key := "3"
var _hud_item_cache: Dictionary = {}
var _throw_dist := 0.0
var _damage_rect: ColorRect
var _heal_rect: ColorRect
var _pause_overlay: Control
var _result_overlay: Control

var _vs := Vector2(1920, 1080)   # 逻辑视口（keep_height 下宽屏横向加宽）
var _center_widgets: Array[Control] = []
var _right_widgets: Array[Control] = []
var _status_widgets: Array[Control] = []

## 右锚定：x 为 1920 基准坐标，宽屏时贴右边缘
func R(x: float) -> float:
	return _vs.x - (1920.0 - x)

## 居中：整个 1920 布局在宽屏上水平居中
func C(x: float) -> float:
	return (_vs.x - 1920.0) / 2.0 + x

func _status_top() -> float:
	return floorf(_vs.y * 0.5) - 78.0

func movement_stick_in_viewport() -> Rect2:
	return get_global_transform_with_canvas() * Rect2(42, _vs.y - 346, 308, 308)

func _ready() -> void:
	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()

func _fit_viewport() -> void:
	var safe := UI.safe_rect(self)
	var fit := minf(1.0, minf(safe.size.x / 1920.0, safe.size.y / 1080.0))
	var old_width := _vs.x
	var old_status_top := _status_top()
	_vs = safe.size / maxf(fit, 0.01)
	size = _vs
	position = safe.position
	scale = Vector2.ONE * fit
	for widget in _center_widgets:
		widget.position.x += (_vs.x - old_width) * 0.5
	for widget in _right_widgets:
		widget.position.x += _vs.x - old_width
	for widget in _status_widgets:
		widget.position.y += _status_top() - old_status_top
	for modal in [_pause_overlay, _result_overlay]:
		if is_instance_valid(modal):
			_layout_modal(modal)

func _layout_modal(modal: Control) -> void:
	modal.position = Vector2(C(0.0), maxf(0.0, (_vs.y - 1080.0) * 0.5))
	UI.cover_viewport(modal.get_child(0))

func _build() -> void:
	_damage_rect = UI.rect(self, Rect2(0, 0, 1920, 1080), Color(0.65, 0.08, 0.05, 0.0))
	_damage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heal_rect = UI.rect(self, Rect2(0, 0, 1920, 1080), Color(0.25, 0.65, 0.25, 0.0))
	_heal_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_zone_label = UI.label(self, "灰港 / 封锁区", Vector2(54, 32), 22, UI.INK, "body", 380)
	UI.rect(self, Rect2(36, 34, 3, 44), UI.AMBER)

	UI.tag(self, "行动目标", Vector2(38, 112), UI.AMBER, 13)
	_objective_label = UI.label(self, "搜刮物资，抵达撤离点", Vector2(38, 142), 14, UI.MUTE, "body", 620)
	_kill_label = UI.label(self, "击杀 0", Vector2(38, 174), 14, UI.MUTE, "body", 300)

	_timer_heading = UI.label(self, "封锁倒计时", Vector2(C(790), 18), 11, UI.MUTE, "body", 340, HORIZONTAL_ALIGNMENT_CENTER)
	_timer_label = UI.label(self, "08:00", Vector2(C(810), 46), 54, UI.INK, "display", 300, HORIZONTAL_ALIGNMENT_CENTER)
	_sub_timer_label = UI.label(self, "超时后持续失血", Vector2(C(790), 112), 12, UI.AMBER, "body", 340, HORIZONTAL_ALIGNMENT_CENTER)

	var map_heading := UI.tag(self, "战术地图", Vector2(R(1640), 34), UI.MUTE, 13)
	minimap = MiniMap.new()
	minimap.position = Vector2(R(1630), 66)
	minimap.size = Vector2(250, 176)
	minimap.mode = "raid"
	minimap.show_labels = false
	add_child(minimap)

	var top := _status_top()
	var status_heading := UI.tag(self, "生命状态", Vector2(380, top + 8), UI.MUTE, 13)
	_weapon_label = UI.label(self, "", Vector2(132, top + 120), 17, UI.INK, "body", 280)
	_ammo_label = UI.label(self, "", Vector2(132, top + 138), 26, UI.AMBER, "display", 220)
	_spare_label = UI.label(self, "", Vector2(132, top + 170), 11, UI.MUTE, "mono", 160)
	_melee_label = UI.label(self, "", Vector2(300, top + 170), 11, UI.MUTE, "body", 180)
	_status_widgets.assign([status_heading, _weapon_label, _ammo_label, _spare_label, _melee_label])

	_right_widgets.assign([map_heading, minimap])
	if not Game.is_touch():
		_right_widgets.append(UI.tag(self, "背包", Vector2(R(1556), 872), UI.MUTE, 13))

	_prompt_label = UI.label(self, "", Vector2(C(660), 742), 17, UI.INK, "body", 600, HORIZONTAL_ALIGNMENT_CENTER)
	_boss_label = UI.label(self, "", Vector2(C(660), 840), 14, UI.AMBER, "body", 600, HORIZONTAL_ALIGNMENT_CENTER)
	_banner_title = UI.label(self, "", Vector2(C(460), 218), 44, UI.INK, "body", 1000, HORIZONTAL_ALIGNMENT_CENTER)
	_banner_sub = UI.label(self, "", Vector2(C(460), 272), 14, UI.AMBER, "mono", 1000, HORIZONTAL_ALIGNMENT_CENTER)
	_banner_title.modulate.a = 0.0
	_banner_sub.modulate.a = 0.0
	_center_widgets.assign([_timer_heading, _timer_label, _sub_timer_label, _prompt_label, _boss_label, _banner_title, _banner_sub])

	_log_box = VBoxContainer.new()
	_log_box.position = Vector2(38, 214)
	_log_box.size = Vector2(460, 220)
	_log_box.add_theme_constant_override("separation", 3)
	_log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_log_box)

func bind(p_raid: Node, p_player: Node, p_model: InventoryModel) -> void:
	raid = p_raid
	player = p_player
	model = p_model
	minimap.layout = p_raid.layout
	if raid.training_mode:
		_zone_label.text = "灰港 / 训练场"
		_timer_heading.hide()
		_timer_label.hide()
		_sub_timer_label.hide()
	refresh_weapon()

func _hud_item(id: String) -> Dictionary:
	if not _hud_item_cache.has(id):
		_hud_item_cache[id] = Game.item(id)
	return _hud_item_cache[id]

func set_throw_charge(v: float, dist: float, key: String = "3") -> void:
	_throw_charge = v
	_throw_dist = dist
	_throw_key = key if v >= 0.0 else "3"

func _process(delta: float) -> void:
	if raid == null or player == null:
		return
	_t += delta
	_hitmark_t = maxf(0.0, _hitmark_t - delta)
	for i in range(_hit_dirs.size() - 1, -1, -1):
		_hit_dirs[i]["life"] -= delta
		if _hit_dirs[i]["life"] <= 0.0:
			_hit_dirs.remove_at(i)

	if not get_tree().paused:
		# 文字类 HUD 每 0.1s 刷新一次（每帧重建十几个 Label 文本是纯浪费）。
		_live_t -= delta
		if _live_t <= 0.0:
			_live_t = 0.1
			_update_live()
	queue_redraw()

func _update_live() -> void:
	var tleft: float = maxf(0.0, raid.time_left)
	var mins := int(tleft / 60.0)
	var secs := int(tleft) % 60
	_timer_label.text = "%02d:%02d" % [mins, secs]
	if tleft <= 0.0:
		_timer_label.add_theme_color_override("font_color", UI.RED)
		_sub_timer_label.text = "封锁结束 · 持续失血"
		_sub_timer_label.add_theme_color_override("font_color", UI.RED)
	elif tleft < 60.0:
		_timer_label.add_theme_color_override("font_color", UI.RED)
		_sub_timer_label.text = "立即撤离"
		_sub_timer_label.add_theme_color_override("font_color", UI.AMBER)
	else:
		_timer_label.add_theme_color_override("font_color", UI.INK)
		_sub_timer_label.text = "超时后持续失血"
		_sub_timer_label.add_theme_color_override("font_color", UI.MUTE)

	var dist: float = (player.global_position as Vector2).distance_to(raid.layout.get("extract", Vector2.ZERO))
	_objective_label.text = "搜刮物资，抵达撤离点     /     距撤离点 %d m" % int(dist / 10.0)
	if raid.training_mode:
		_objective_label.text = "跟随训练指引练习操作"
	_kill_label.text = "击杀 %d" % int(raid.kills)
	if raid.extracting:
		_objective_label.text = "撤离信号已发出 —— 留在区域内！"
		_objective_label.add_theme_color_override("font_color", UI.GREEN)
	else:
		_objective_label.add_theme_color_override("font_color", UI.MUTE)

	var w: Dictionary = player.weapon
	_weapon_label.text = str(w.get("name", "武器"))
	_ammo_label.text = "%02d / %02d" % [int(player.ammo), int(player.mag_size)]
	if player.reloading:
		_ammo_label.add_theme_color_override("font_color", UI.GREEN)
	else:
		_ammo_label.add_theme_color_override("font_color", UI.AMBER)
	if player.mags_infinite:
		_spare_label.text = "备用弹匣 ∞"
		_spare_label.add_theme_color_override("font_color", UI.GREEN)
	else:
		_spare_label.text = "备用弹匣 %d" % int(player.mags_left)
		_spare_label.add_theme_color_override("font_color", UI.MUTE if player.mags_left > 0 else UI.RED)
	var mw: Dictionary = player.melee_weapon
	_melee_label.text = "%s近战 / %s" % ["" if Game.is_touch() else "F ", str(mw.get("name", "空手"))]

	_prompt_label.text = _prompt_text
	_boss_label.text = _boss_name if _boss_visible else ""

	minimap.player_pos = player.global_position
	minimap.player_aim = player.aim.angle()
	minimap.enemy_points.clear()
	for z in raid.zombies:
		if is_instance_valid(z) and not z.dead and raid.zombie_seen(z):
			minimap.enemy_points.append(z.global_position)
	minimap.loot_points.clear()
	for l in raid.loot_nodes:
		if is_instance_valid(l) and not l.depleted:
			minimap.loot_points.append(l.global_position)

func _draw() -> void:
	if raid == null or player == null:
		return

	# 计时板
	if not raid.training_mode:
		_draw_panel(Rect2(C(790), 4, 340, 142), Color(0.02, 0.026, 0.026, 0.78))
	_draw_panel(Rect2(R(1600), 26, 290, 228), Color(0.02, 0.026, 0.026, 0.78))
	if not Game.is_touch():
		_draw_panel(Rect2(R(1540), 848, 344, 208), Color(0.02, 0.026, 0.026, 0.82))

	_draw_status_panel()

	# 快捷消耗品 / 小背包
	_draw_quick_slots()
	if not Game.is_touch():
		_draw_mini_pack()

	# 撤离中
	if _extract_visible:
		_draw_panel(Rect2(C(650), 608, 620, 76), Color(0.02, 0.03, 0.025, 0.85))
		var er := clampf(_extract_ratio, 0.0, 1.0)
		draw_rect(Rect2(C(674), 656, 572, 8), Color(0.10, 0.12, 0.10))
		draw_rect(Rect2(C(674), 656, 572 * er, 8), Color(0.55, 0.82, 0.45))
		draw_string(UI.font("body"), Vector2(C(674), 642), "撤离通道开启中 —— 留在区域内", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(20), Color(0.78, 0.94, 0.70))

	# BOSS 血条
	if _boss_visible:
		_draw_panel(Rect2(C(650), 868, 620, 44), Color(0.03, 0.02, 0.02, 0.85))
		draw_rect(Rect2(C(674), 894, 572, 8), Color(0.12, 0.08, 0.07))
		draw_rect(Rect2(C(674), 894, 572 * clampf(_boss_ratio, 0.0, 1.0), 8), Color(0.78, 0.22, 0.16))

	# 交互提示
	if _prompt_text != "":
		_draw_panel(Rect2(C(650), 730, 620, 74), Color(0.02, 0.026, 0.024, 0.85))
		if _prompt_progress >= 0.0:
			draw_rect(Rect2(C(674), 786, 572, 5), Color(0.12, 0.12, 0.10))
			draw_rect(Rect2(C(674), 786, 572 * clampf(_prompt_progress, 0.0, 1.0), 5), UI.AMBER)

	# 投掷蓄力条
	if _throw_charge >= 0.0:
		var bx := C(760.0)
		var by := 902.0
		var bw := 392.0
		draw_rect(Rect2(bx, by, bw, 34), Color(0.03, 0.036, 0.036, 0.94))
		draw_rect(Rect2(bx, by, bw, 34), Color(1.0, 0.62, 0.22, 0.55), false, 1.0)
		draw_rect(Rect2(bx + 3, by + 25, (bw - 6) * clampf(_throw_charge, 0.0, 1.0), 4), Color(1.0, 0.58, 0.18, 0.95))
		draw_string(UI.font("body"), Vector2(bx + 8, by + 17), "蓄力 %d%%  /  落点 %d m  /  松开 %s 投掷" % [int(round(_throw_charge * 100.0)), int(round(_throw_dist / 10.0)), _throw_key], HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), Color(0.98, 0.92, 0.80))

	# 准星 / 命中反馈
	if not get_tree().paused and not _result_overlay_visible() and not player.weapon.is_empty():
		_draw_crosshair()

	# 受击方向
	for hd in _hit_dirs:
		var a: float = hd["angle"]
		var c := Vector2(_vs.x * 0.5, _vs.y * 0.5) + Vector2.RIGHT.rotated(a) * 150.0
		draw_arc(c, 26.0, a - 0.5, a + 0.5, 12, Color(0.9, 0.25, 0.18, clampf(hd["life"] / 0.9, 0.0, 0.7)), 4.0)

	# 撤离点方向箭头
	_draw_extract_arrow()

func _draw_status_panel() -> void:
	draw_set_transform(Vector2(0, _status_top() - 848))
	_draw_panel(Rect2(36, 848, 460, 208), Color(0.02, 0.026, 0.026, 0.82))
	# 生命 / 护甲 / 体力（文字直接写在条内，避免和条重叠）
	_draw_bar(Rect2(54, 888, 420, 22), float(player.hp) / maxf(1.0, float(player.max_hp)), UI.RED, "生命")
	_draw_bar(Rect2(54, 914, 420, 20), float(player.armor) / maxf(1.0, float(player.max_armor)) if player.max_armor > 0 else 0.0, Color(0.42, 0.62, 0.74), "")
	_draw_bar(Rect2(54, 938, 420, 20), float(player.stamina) / maxf(1.0, player.max_stamina), UI.AMBER, "")
	draw_string(UI.font("body"), Vector2(62, 906), "生命   %d / %d" % [int(player.hp), int(player.max_hp)], HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), UI.INK)
	draw_string(UI.font("body"), Vector2(62, 930), "护甲   %d / %d" % [int(player.armor), int(player.max_armor)], HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), Color(0.82, 0.90, 0.96))
	draw_string(UI.font("body"), Vector2(62, 954), "体力  %d%%" % int(player.stamina), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), Color(0.06, 0.05, 0.03))

	# 武器图标
	draw_rect(Rect2(54, 968, 70, 70), Color(0.085, 0.095, 0.09, 0.95))
	draw_rect(Rect2(54, 968, 70, 70), Color(0.24, 0.23, 0.18, 0.8), false, 1.0)
	var wt := UI.icon(str(player.weapon.get("icon", "icon_handgun_1")))
	if wt:
		var iw: float = wt.get_width()
		var ih: float = wt.get_height()
		var k: float = minf(66.0 / iw, 66.0 / ih)
		draw_texture_rect(wt, Rect2(Vector2(56, 970) + Vector2((66 - iw * k) * 0.5, (66 - ih * k) * 0.5), Vector2(iw, ih) * k), false, Color.WHITE)
	if player.reloading:
		var rr: float = player.reload_ratio()
		draw_rect(Rect2(54, 1042, 420, 5), Color(0.12, 0.12, 0.10))
		draw_rect(Rect2(54, 1042, 420 * rr, 5), UI.GREEN)

	draw_set_transform(Vector2.ZERO)

func _draw_panel(r: Rect2, c: Color) -> void:
	draw_rect(r, c)
	draw_rect(r, Color(0.28, 0.27, 0.21, 0.75), false, 1.0)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color(0.55, 0.45, 0.25, 0.55))

func _draw_bar(r: Rect2, ratio: float, color: Color, _tag: String) -> void:
	draw_rect(r, Color(0.10, 0.10, 0.09, 0.9))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(ratio, 0, 1), r.size.y)), color)
	draw_rect(r, Color(0, 0, 0, 0.5), false, 1.0)
	# 刻度
	var seg := r.size.x / 10.0
	for i in range(1, 10):
		draw_line(Vector2(r.position.x + seg * i, r.position.y), Vector2(r.position.x + seg * i, r.position.y + r.size.y), Color(0, 0, 0, 0.18), 1.0)

func quick_slots_area_in_viewport() -> Rect2:
	return get_global_transform_with_canvas() * Rect2(C(752.0), 946, 392, 92)

func quick_slot_in_viewport(index: int) -> Rect2:
	return get_global_transform_with_canvas() * _quick_slot_rect(index)

func _quick_slot_rect(index: int) -> Rect2:
	return Rect2(C(752.0) + 8.0 + index * 124.0, 954, 116, 76)

func _draw_quick_slots() -> void:
	var q0 := C(752.0)
	draw_rect(Rect2(q0, 946, 392, 92), Color(0.02, 0.026, 0.026, 0.82))
	draw_rect(Rect2(q0, 946, 392, 92), Color(0.28, 0.27, 0.21, 0.75), false, 1.0)
	draw_rect(Rect2(q0, 946, 392, 2), Color(0.55, 0.45, 0.25, 0.55))
	var labels := ["快捷 1", "快捷 2", "快捷 3"]
	for i in 3:
		var slot := _quick_slot_rect(i)
		var x := slot.position.x
		var idx: int = int(player.find_quick_item(i + 1))
		var info: Dictionary = player.quick_slot_info(i + 1)
		var active: bool = idx >= 0
		draw_rect(slot, Color(0.055, 0.065, 0.062, 0.96) if active else Color(0.035, 0.041, 0.041, 0.9))
		draw_rect(slot, Color(0.52, 0.44, 0.27, 0.95) if active else Color(0.34, 0.35, 0.30, 0.95), false, 1.3)
		draw_string(UI.font("body"), Vector2(x + 7, 970), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(14), UI.AMBER if active else UI.DIM)
		draw_string(UI.font("body"), Vector2(x + 24, 970), labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), UI.MUTE)
		if active:
			var icon := UI.icon(str(_hud_item(str(info.get("id", ""))).get("icon", "")))
			if icon:
				var iw: float = icon.get_width()
				var ih: float = icon.get_height()
				var k: float = minf(26.0 / iw, 24.0 / ih)
				draw_texture_rect(icon, Rect2(Vector2(x + 5, 984) + Vector2((26 - iw * k) * 0.5, 0), Vector2(iw, ih) * k), false, Color.WHITE)
			# fs_draw 对小字号有 ×1.35 放大（下限 15px），5 字名需要 ~78px：图标压到 26px、名字区 80px。
			draw_string(UI.font("body"), Vector2(x + 33, 991), str(_hud_item(str(info.get("id", ""))).get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, 80, UI.fs_draw(11), UI.INK)
			draw_string(UI.font("body"), Vector2(x + 33, 1010), "数量 %d" % int(info.get("count", 0)), HORIZONTAL_ALIGNMENT_RIGHT, 80, UI.fs_draw(12), UI.MUTE)
		else:
			draw_string(UI.font("body"), Vector2(x + 12, 1002), "空", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(15), UI.MUTE)

func _draw_mini_pack() -> void:
	if model == null:
		return
	var o := Vector2(R(1562), 896)
	var cell := 17.0
	draw_rect(Rect2(o + Vector2(-5, -5), Vector2(8 * cell + 10, 6 * cell + 10)), Color(0.03, 0.04, 0.04, 0.95))
	for y in 6:
		for x in 8:
			draw_rect(Rect2(o + Vector2(x, y) * cell, Vector2(cell - 1, cell - 1)), Color(0.11, 0.12, 0.105, 0.95))
	for it in model.items:
		var d: Dictionary = _hud_item(str(it.get("id", "")))
		var rc := Game.rarity_color(str(d.get("rarity", "common")))
		var m := model.mask_of(str(it.get("id", "")), int(it.get("rot", 0)))
		var ox := int(it.get("x", 0))
		var oy := int(it.get("y", 0))
		for yy in m.size():
			var row: String = m[yy]
			for xx in (row as String).length():
				if row[xx] != "#":
					continue
				var cr := Rect2(o + Vector2(ox + xx, oy + yy) * cell + Vector2(1, 1), Vector2(cell - 2, cell - 2))
				draw_rect(cr, rc * Color(1, 1, 1, 0.8))
				draw_rect(cr, rc * Color(1, 1, 1, 1.0), false, 1.0)

func _draw_crosshair() -> void:
	var origin: Vector2 = player.shot_origin()
	var world_to_hud: Transform2D = get_global_transform_with_canvas().affine_inverse() * player.get_canvas_transform()
	var screen_origin: Vector2 = world_to_hud * origin
	var m := get_local_mouse_position()
	var max_range := maxf(1.0, player.weapon_range())
	if is_instance_valid(raid.touch_controls):
		m = world_to_hud * (origin + player.aim * minf(max_range, 280.0))
		var selected: Vector2 = player.touch_aim_point
		if selected.is_finite():
			var selected_screen: Vector2 = world_to_hud * selected
			if Rect2(Vector2.ZERO, _vs).grow(-12.0).has_point(selected_screen):
				m = selected_screen
	var aim_world := world_to_hud.affine_inverse() * m
	var aim_dist := origin.distance_to(aim_world)
	var shot_angle := minf(deg_to_rad(player.current_spread_deg()), 1.2)
	var spread := clampf(tan(shot_angle) * screen_origin.distance_to(m), 6.0, 110.0)
	var spread_ratio := clampf((spread - 22.0) / 82.0, 0.0, 1.0)
	var col := Color(0.93, 0.92, 0.87, 0.96).lerp(UI.AMBER, spread_ratio * 0.45)
	var optimal_range := minf(Game.opt_range_of(player.weapon), max_range)
	var out_of_range := aim_dist > max_range + 0.01
	if out_of_range:
		col = Color(0.52, 0.015, 0.015, 1.0)
	elif aim_dist > optimal_range:
		col = col.lerp(Color(0.92, 0.20, 0.10), smoothstep(optimal_range, max_range, aim_dist) * 0.92)
	var shadow := Color(0, 0, 0, 0.82)
	# 外围散布环：距离 / 移动 / 连射 / 瞄准的变化一眼可见
	draw_arc(m, spread + 9.0, 0, TAU, 44, Color(col.r, col.g, col.b, 0.20), 1.6)
	for p in [Vector2(0, -1), Vector2(0, 1), Vector2(-1, 0), Vector2(1, 0)]:
		var a := m + (p as Vector2) * spread
		var b := m + (p as Vector2) * (spread + 9.0)
		draw_line(a + Vector2(1.5, 1.5), b + Vector2(1.5, 1.5), shadow, 4.2)
		draw_line(a, b, col, 3.2)
	for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var a2 := m + (p as Vector2) * (spread * 0.62)
		var b2 := m + (p as Vector2) * (spread * 0.62 + 5.0)
		draw_line(a2 + Vector2(1.0, 1.0), b2 + Vector2(1.0, 1.0), shadow, 3.0)
		draw_line(a2, b2, Color(col.r, col.g, col.b, 0.62), 2.0)
	draw_circle(m + Vector2(1.3, 1.3), 2.5, shadow)
	draw_circle(m, 2.0, col)
	if out_of_range:
		draw_string(UI.font("body"), m + Vector2(18, -18), "射程外", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), Color(0.72, 0.05, 0.05, 0.95))
	elif player.aiming:
		draw_arc(m, 13.0, 0, TAU, 28, Color(UI.AMBER.r, UI.AMBER.g, UI.AMBER.b, 0.42), 1.8)
		draw_string(UI.font("body"), m + Vector2(16, -18), "瞄准", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), Color(UI.AMBER.r, UI.AMBER.g, UI.AMBER.b, 0.9))
	if player.reloading:
		var rr: float = player.reload_ratio()
		draw_arc(m, spread + 15.0, -PI * 0.5, -PI * 0.5 + TAU * rr, 32, UI.GREEN, 2.4)
	if _hitmark_t > 0.0:
		var hc := Color(1.0, 0.34, 0.20) if _hitmark_head else (UI.AMBER if _hitmark_crit else Color(0.98, 0.96, 0.90, 0.98))
		var reach := 17.0 if _hitmark_head else 15.0
		for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			draw_line(m + (p as Vector2) * 7.0, m + (p as Vector2) * reach, hc, 3.0 if _hitmark_head else 2.4)
		if _hitmark_head:
			draw_string(UI.font("mono"), m + Vector2(-18, -20), "HEAD", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, hc)

func _draw_extract_arrow() -> void:
	if raid == null or raid.player == null or not raid.extraction_unlocked():
		return
	var evac: Vector2 = raid.layout.get("extract", Vector2.ZERO)
	var sp := _world_to_screen(evac)
	var margin := Rect2(70, 120, _vs.x - 140, _vs.y - 260)
	var inside := margin.has_point(sp)
	if inside:
		return
	var center := _vs * 0.5
	var dir := (sp - center).normalized()
	# 方向指示位于倒计时下方，文字和箭头共用固定区域。
	_draw_panel(Rect2(C(858), 154, 204, 44), Color(0.02, 0.03, 0.024, 0.90))
	var edge := Vector2(C(888), 176)
	var ang := dir.angle()
	var tip := edge + dir * 12.0
	var p1 := edge + Vector2.RIGHT.rotated(ang + 2.5) * 16.0
	var p2 := edge + Vector2.RIGHT.rotated(ang - 2.5) * 16.0
	draw_colored_polygon(PackedVector2Array([tip, p1, p2]), Color(0.55, 0.85, 0.45, 0.95))
	var d := int(raid.player.global_position.distance_to(evac) / 10.0)
	draw_string(UI.font("body"), edge + Vector2(22, 7), "撤离 %d m" % d, HORIZONTAL_ALIGNMENT_LEFT, 140, UI.fs_draw(14), Color(0.65, 0.9, 0.55))

func _world_to_screen(p: Vector2) -> Vector2:
	var cam: Camera2D = raid.camera
	if cam == null:
		return p
	# 必须用 get_screen_center_position()：相机被地图边界限制时，
	# global_position 和实际屏幕中心会不一致。
	return (p - cam.get_screen_center_position()) * cam.zoom / scale + UI.local_viewport_rect(self).get_center()

# ---------------------------------------------------------------- 对外接口
func refresh_weapon() -> void:
	pass

func set_prompt(text: String, progress: float = -1.0) -> void:
	_prompt_text = text
	_prompt_progress = progress

func set_extract(visible_now: bool, ratio: float) -> void:
	_extract_visible = visible_now
	_extract_ratio = ratio

func set_boss(boss_name: String, ratio: float, visible_now: bool) -> void:
	_boss_name = boss_name
	_boss_ratio = ratio
	_boss_visible = visible_now

func hitmarker(crit: bool, head: bool = false) -> void:
	_hitmark_t = 0.18 if head else 0.14
	_hitmark_crit = crit
	_hitmark_head = head

func hit_from(world_dir: Vector2) -> void:
	if world_dir.length() < 0.01:
		return
	_hit_dirs.append({"angle": world_dir.angle(), "life": 0.9})

func flash_damage(a: float) -> void:
	_damage_rect.color = Color(0.75, 0.10, 0.06, a)
	var tw := create_tween()
	tw.tween_property(_damage_rect, "color:a", 0.0, 0.45)

func flash_heal() -> void:
	_heal_rect.color = Color(0.25, 0.7, 0.3, 0.16)
	var tw := create_tween()
	tw.tween_property(_heal_rect, "color:a", 0.0, 0.5)

## 护甲补充（防弹垫/防弹板）：蓝色闪屏，和回血的绿光区分。
func flash_armor() -> void:
	_heal_rect.color = Color(0.28, 0.52, 0.95, 0.16)
	var tw := create_tween()
	tw.tween_property(_heal_rect, "color:a", 0.0, 0.5)

## 日志分类颜色：""=常规 / "warn"=危险红 / "good"=收益绿 / "loot"=战利品琥珀 / "info"=提示蓝
func log(text: String, kind: String = "") -> void:
	if _log_box == null:
		return
	var l := Label.new()
	l.text = "› " + text
	l.add_theme_font_override("font", UI.font("body"))
	l.add_theme_font_size_override("font_size", 19)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.max_lines_visible = 2
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var col := Color(0.84, 0.82, 0.73)
	match kind:
		"warn":
			col = Color(0.93, 0.55, 0.45)
		"good":
			col = Color(0.55, 0.82, 0.55)
		"loot":
			col = Color(0.92, 0.74, 0.38)
		"info":
			col = Color(0.55, 0.72, 0.88)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 4)
	_log_box.add_child(l)
	_logs.append(l)
	# 日志 Label 在淡出后会被 queue_free；数组里可能留下已释放实例。
	# 先剔除失效引用，再用 Variant 接收，避免给已释放对象做 Label 类型赋值。
	for i in range(_logs.size() - 1, -1, -1):
		if not is_instance_valid(_logs[i]):
			_logs.remove_at(i)
	while _logs.size() > 4:
		var old = _logs.pop_front()
		if is_instance_valid(old):
			_log_box.remove_child(old)
			old.queue_free()
	var tw := create_tween()
	tw.tween_interval(5.5)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)

func banner(title: String, sub: String = "", color: Color = UI.INK) -> void:
	_banner_title.text = title
	_banner_sub.text = sub
	_banner_title.add_theme_color_override("font_color", color)
	_banner_title.modulate.a = 0.0
	_banner_sub.modulate.a = 0.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_banner_title, "modulate:a", 1.0, 0.25)
	tw.tween_property(_banner_sub, "modulate:a", 1.0, 0.35)
	tw.chain().tween_interval(1.6)
	tw.chain().tween_property(_banner_title, "modulate:a", 0.0, 0.8)
	tw.chain().tween_property(_banner_sub, "modulate:a", 0.0, 0.8)

func _result_overlay_visible() -> bool:
	return _result_overlay != null and is_instance_valid(_result_overlay) and _result_overlay.visible

func _unhandled_input(event: InputEvent) -> void:
	if raid == null:
		return
	if _result_overlay_visible():
		return
	if event.is_action_pressed("pause"):
		if raid.inventory_ui and raid.inventory_ui.visible:
			return
		toggle_pause()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory"):
		if not get_tree().paused and raid.player and raid.player.alive:
			raid.open_inventory()
			get_viewport().set_input_as_handled()

func toggle_pause() -> void:
	if _result_overlay_visible():
		return
	if raid != null and raid.game_over:
		return   # 已死亡/结算后不允许再开暂停面板
	if _pause_overlay and is_instance_valid(_pause_overlay) and _pause_overlay.visible:
		_pause_overlay.visible = false
		get_tree().paused = false
		if is_instance_valid(raid) and is_instance_valid(raid.touch_controls):
			raid.touch_controls.show()
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		return
	_show_pause()

func _show_pause() -> void:
	if is_instance_valid(raid) and is_instance_valid(raid.touch_controls):
		raid.touch_controls.hide()
	if player and player.has_method("cancel_throw_charge"):
		player.cancel_throw_charge()
	if _pause_overlay and is_instance_valid(_pause_overlay):
		_pause_overlay.queue_free()
	_pause_overlay = Control.new()
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_overlay)
	UI.rect(_pause_overlay, Rect2(Vector2.ZERO, size), Color(0.005, 0.008, 0.008, 0.8))
	_layout_modal(_pause_overlay)
	UI.panel(_pause_overlay, Rect2(560, 140, 800, 800), Color(0.028, 0.034, 0.034, 0.985), Color(0.42, 0.35, 0.22, 0.98), 2, 2)
	UI.rect(_pause_overlay, Rect2(560, 140, 800, 2), UI.AMBER)
	UI.close_button(_pause_overlay, Rect2(1288, 152, 44, 44), toggle_pause)
	UI.label(_pause_overlay, "行动暂停", Vector2(600, 172), 36, UI.INK, "body", 700)
	UI.label(_pause_overlay, "时间已冻结", Vector2(602, 222), 14, UI.MUTE, "body", 500)
	UI.hline(_pause_overlay, 600, 258, 720, Color(0.28, 0.26, 0.20, 0.8))
	UI.button(_pause_overlay, "继 续", Rect2(600, 282, 720, 54), toggle_pause, "primary", 22)
	var training: bool = raid.training_mode
	UI.button(_pause_overlay, "跳过教程" if training else "放 弃 行 动（按死亡结算）", Rect2(600, 346, 720, 50), raid.abandon_raid, "danger", 22)
	if training:
		UI.button(_pause_overlay, "从头再练", Rect2(600, 406, 720, 46), func(): raid.main.start_training(raid.from_camp), "ghost", 20)
	else:
		UI.button(_pause_overlay, "退 出 游 戏", Rect2(600, 406, 720, 46), func(): get_tree().quit(), "ghost", 20)
	var notice := "这场训练的物资和进度仅在本次有效。" if training else "放弃或死亡：背包、配件与当前装备全部丢失，仓库保留。"
	UI.label(_pause_overlay, notice, Vector2(600, 466), 17, UI.MUTE, "body", 720)
	UI.hline(_pause_overlay, 600, 500, 720, Color(0.28, 0.26, 0.20, 0.8))
	var touch := Game.is_touch() or is_instance_valid(raid.touch_controls)
	UI.label(_pause_overlay, "触屏操作" if touch else "按键表", Vector2(600, 520), 20, UI.AMBER, "body", 400)
	var keys := [
		["WASD", "移动"], ["鼠标左键", "射击"], ["鼠标右键", "瞄准"], ["R", "换弹"],
		["F", "近战"], ["E", "搜刮 / 撤离"], ["TAB", "背包"], ["1 / 2 / 3", "消耗品 / 投掷物"],
		["X", "切换枪械"], ["Q", "快速治疗"], ["SHIFT", "冲刺"], ["ESC", "暂停"],
	]
	if touch:
		keys = [
			["左摇杆", "移动"], ["拉满摇杆", "冲刺"], ["圈内拖动", "调整瞄准方向"], ["拖出开火圈", "持续开火"],
			["松手或回圈", "停止开火"], ["瞄准键", "切换精瞄"], ["换弹", "更换弹匣"], ["近战", "挥动近战武器"],
			["交互", "搜刮或撤离"], ["背包", "整理装备"], ["快捷栏", "点按两次使用"], ["切枪", "切换武器"],
		]
	for i in keys.size():
		var col := int(i / 6.0)
		var row := i % 6
		var x := 620.0 + col * 360.0
		var y := 558.0 + row * 30.0
		UI.label(_pause_overlay, keys[i][0], Vector2(x, y), 17, UI.AMBER, "mono", 112)
		UI.label(_pause_overlay, keys[i][1], Vector2(x + 120, y), 17, UI.INK, "body", 230)
	UI.label(_pause_overlay, "视野跟随移动。点场景可让准星转向，开火圈拖动优先。" if touch else "按暂停键可随时关闭此面板；暂停期间战局时间冻结。", Vector2(600, 752), 17, UI.MUTE, "body", 700)
	if touch and is_instance_valid(raid.main):
		UI.button(_pause_overlay, "打开触屏帮助", Rect2(600, 800, 720, 52), raid.main.show_touch_help, "normal", 21)
	elif not touch:
		UI.label(_pause_overlay, "快捷 1/2/3 的投掷物可按住蓄力。", Vector2(600, 782), 17, UI.MUTE, "body", 700)
	_pause_overlay.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	queue_redraw()

func show_result(success: bool, info: Dictionary) -> void:
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _result_overlay and is_instance_valid(_result_overlay):
		_result_overlay.queue_free()
	_result_overlay = Control.new()
	_result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_result_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_result_overlay)
	UI.rect(_result_overlay, Rect2(Vector2.ZERO, size), Color(0.005, 0.008, 0.008, 0.88))
	_layout_modal(_result_overlay)
	var col := UI.GREEN if success else UI.RED
	UI.panel(_result_overlay, Rect2(500, 190, 920, 700), Color(0.026, 0.032, 0.032, 0.99), col * Color(1, 1, 1, 0.65))
	UI.rect(_result_overlay, Rect2(500, 190, 920, 3), col)
	UI.close_button(_result_overlay, Rect2(1348, 202, 44, 44), Callable(raid, "return_to_camp"))
	UI.label(_result_overlay, "撤 离 成 功" if success else "行 动 失 败", Vector2(544, 220), 50, col, "body", 800)
	UI.label(_result_overlay, "行动完成" if success else "信号丢失", Vector2(548, 292), 15, UI.MUTE, "body", 500)
	UI.hline(_result_overlay, 544, 326, 832, Color(0.28, 0.26, 0.20, 0.8))

	UI.raid_result_content(_result_overlay, 548, 820, success, info)

	UI.button(_result_overlay, "回 到 营 地", Rect2(940, 806, 440, 56), Callable(raid, "return_to_camp"), "primary", 20)
	_result_overlay.visible = true
	queue_redraw()
