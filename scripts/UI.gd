class_name UI
extends RefCounted
## 统一的视觉语言：暗色工业风、琥珀色描边、等宽小标签。

const INK := Color("eee8da")
const MUTE := Color("a3a89c")
const DIM := Color("8f9589")
const AMBER := Color("d9a441")
const AMBER_DIM := Color("8a672a")
const RED := Color("c1492f")
const GREEN := Color("7fa35a")
const STEEL := Color("5f7d8c")
const BLACK := Color("0a0d0e")

const FONT_BODY := "res://assets/fonts/SourceHanSansSC-Regular.otf"
const FONT_DISPLAY := "res://assets/fonts/Anton-Regular.ttf"
const FONT_MONO := "res://assets/fonts/PerfectDOSVGA437.ttf"

## 营地等固定 1920 布局的界面在宽屏上的水平居中偏移（由使用方设置/清理）
static var ui_dx := 0.0

static var _fonts: Dictionary = {}
static var _icons: Dictionary = {}
static var _tex: Dictionary = {}

static func safe_rect(owner: CanvasItem) -> Rect2:
	var viewport_rect := owner.get_viewport_rect()
	if OS.has_feature("android"):
		var safe_pixels := Rect2(DisplayServer.get_display_safe_area())
		var safe := viewport_rect.intersection(owner.get_window().get_final_transform().affine_inverse() * safe_pixels)
		if safe.size.x >= viewport_rect.size.x * 0.6 and safe.size.y >= viewport_rect.size.y * 0.6:
			return safe
	return viewport_rect

static func menu_frame(owner: Control) -> Rect2:
	var safe := safe_rect(owner)
	var design := Vector2(1920, 1080)
	var fit := minf(1.0, minf(safe.size.x / design.x, safe.size.y / design.y))
	var fitted := design * fit
	return Rect2(safe.position + (safe.size - fitted) * 0.5, fitted)

static func fit_menu(control: Control) -> void:
	var frame := menu_frame(control)
	var parent := control.get_parent_control()
	if parent != null:
		frame = parent.get_global_transform_with_canvas().affine_inverse() * frame
	control.position = frame.position
	control.size = Vector2(1920, 1080)
	control.scale = Vector2.ONE * maxf(0.01, frame.size.x / 1920.0)

static func local_viewport_rect(control: CanvasItem) -> Rect2:
	return control.get_global_transform_with_canvas().affine_inverse() * control.get_viewport_rect()

static func cover_viewport(control: Control) -> void:
	var parent := control.get_parent_control()
	var area := control.get_viewport_rect()
	if parent != null:
		area = parent.get_global_transform_with_canvas().affine_inverse() * area
	control.position = area.position
	control.size = area.size

## 小字整体放大：设计坐标 1920×1080 实际显示 1600×900（×0.833），
## 11px 的设计字号落到屏幕上只有约 9px，辅助说明几乎不可读。
## 这里给 24 以下的小字设 20 的下限（屏幕约 16.7px），并保持单调不减，
## 避免放大后出现「14 号比 17 号还大」的倒挂。
static func _fs(size: int) -> int:
	if size <= 24:
		return maxi(int(round(size * 1.18)), 20)
	elif size <= 40:
		return int(round(size * 1.10))
	return int(round(size * 1.03))

## draw_string 的字号是设计像素，且大多挤在格子/装备槽这类固定尺寸的槽位里，
## 不能按 label 的下限硬放大；用较温和的系数，16 以上保持原样。
## 结果单调不减：11→15、12→16、13→18、14→19、15→20。
static func fs_draw(size: int) -> int:
	if size >= 16:
		return size
	return maxi(int(round(size * 1.35)), 15)

static func font(kind: String = "body") -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var p := FONT_BODY
	match kind:
		"display": p = FONT_DISPLAY
		"mono": p = FONT_MONO
	var f = load(p)
	# 数字/英文标题和等宽标签也带上中文字体回退，避免中文落到系统默认字体。
	if kind != "body" and f is FontFile:
		var fb = load(FONT_BODY)
		if fb and fb != f:
			f.fallbacks = [fb]
	_fonts[kind] = f
	return f

static func tex(path: String) -> Texture2D:
	if _tex.has(path):
		return _tex[path]
	if not ResourceLoader.exists(path):
		return null
	var t = load(path)
	_tex[path] = t
	return t

static func icon(name: String) -> Texture2D:
	if name == "":
		return null
	if _icons.has(name):
		return _icons[name]
	var t := tex("res://assets/art/icons/" + name + ".png")
	_icons[name] = t
	return t

static func scroll_column(parent: Control, rect: Rect2) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.position = rect.position + Vector2(ui_dx, 0)
	scroll.size = rect.size
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 14
	parent.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	scroll.add_child(column)
	return column

static func ellipsize(value: String, face: Font, font_size: int, width: float) -> String:
	if face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
		return value
	var end := value.length() - 1
	while end > 0:
		var shortened := value.left(end) + "…"
		if face.get_string_size(shortened, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
			return shortened
		end -= 1
	return "…"

static func result_items(parent: Control, rect: Rect2, ids: Array, heading: String) -> void:
	label(parent, "%s  ·  %d 件" % [heading, ids.size()], rect.position - Vector2(0, 33), 13, MUTE, "body", rect.size.x)
	if ids.is_empty():
		label(parent, "空空如也。", rect.position, 16, DIM, "body", rect.size.x)
		return
	var column := scroll_column(parent, rect)
	for id in ids:
		var data := Game.item(str(id))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		row.custom_minimum_size.y = 40
		column.add_child(row)
		var picture := TextureRect.new()
		picture.texture = icon(str(data.get("icon", "")))
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.custom_minimum_size = Vector2(44, 40)
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(picture)
		var name := label(row, str(data.get("name", id)), Vector2.ZERO, 15, INK, "body", 0)
		name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

static func raid_result_content(parent: Control, left: float, width: float, success: bool, info: Dictionary) -> void:
	var minutes := int(float(info.get("time", 0.0)) / 60.0)
	var seconds := int(info.get("time", 0.0)) % 60
	var kept: Array = info.get("kept", [])
	var lost: Array = info.get("lost", [])
	var metrics := [
		["击杀", str(info.get("kills", 0))],
		["用时", "%02d:%02d" % [minutes, seconds]],
		["风险", "危险" if int(info.get("difficulty", 0)) == 1 else "常规"],
		["额外废料" if success else "损失物资", str(int(info.get("earned", 0))) if success else "%d 件" % lost.size()],
	]
	var cell_width := width / metrics.size()
	for i in metrics.size():
		var x := left + i * cell_width
		label(parent, metrics[i][0], Vector2(x, 346), 15, MUTE, "body", cell_width - 12)
		label(parent, metrics[i][1], Vector2(x, 374), 23, INK, "body", cell_width - 12)
	if success:
		var before := float(info.get("explore_before", Game.explore_exp))
		var after := maxf(before, float(info.get("explore_after", before)))
		var old_level := Game.explore_level(before)
		var new_level := Game.explore_level(after)
		var level_note := "  ·  Lv %d → Lv %d" % [old_level, new_level] if old_level != new_level else ""
		label(parent, "带出物品价值  %d" % int(info.get("carried_value", 0)), Vector2(left, 433), 21, INK, "body", width * 0.45)
		label(parent, "探索经验  +%.1f XP%s" % [after - before, level_note], Vector2(left + width * 0.45, 433), 19, GREEN, "body", width * 0.55, HORIZONTAL_ALIGNMENT_RIGHT)
		var track := Rect2(left, 485, width, 16)
		rect(parent, track, Color(0.10, 0.13, 0.11))
		var fill := rect(parent, Rect2(track.position, Vector2(0, track.size.y)), GREEN)
		var progress_text := label(parent, "", Vector2(left, 512), 15, MUTE, "body", width)
		var update_bar := func(total: float) -> void:
			var progress := Game.explore_progress(total)
			var goal := float(progress["goal"])
			var current := float(progress["current"])
			var ratio := 1.0 if goal == 0.0 else current / goal
			fill.size.x = track.size.x * ratio
			progress_text.text = "Lv %d   %.1f / %d XP" % [progress["level"], current, int(goal)] if goal > 0.0 else "Lv %d   已满级" % progress["level"]
		update_bar.call(before)
		if not is_equal_approx(before, after):
			var duration := 1.45 + minf(0.8, float(new_level - old_level) * 0.2)
			parent.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_method(update_bar, before, after, duration)
	result_items(parent, Rect2(left, 602 if success else 476, width, 170 if success else 278), kept if success else lost, "带回的物资" if success else "丢失的物资")

static func label(parent: Node, text: String, pos: Vector2, size: int = 20, color: Color = INK,
		kind: String = "body", width: float = 600.0, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	pos.x += ui_dx
	var l := Label.new()
	var fs := _fs(size)
	l.text = text
	l.position = pos
	l.size = Vector2(width, fs * 1.8)
	l.add_theme_font_override("font", font(kind))
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

static func rich(parent: Node, text: String, pos: Vector2, size: int = 20, color: Color = INK,
		width: float = 600.0) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.text = text
	r.position = pos
	r.size = Vector2(width, size * 3)
	r.fit_content = true
	r.scroll_active = false
	r.add_theme_font_override("normal_font", font("body"))
	r.add_theme_font_size_override("normal_font_size", _fs(size))
	r.add_theme_color_override("default_color", color)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	return r

static func style(bg: Color, border: Color = Color(0, 0, 0, 0), bw: int = 0, radius: int = 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s

static func panel(parent: Node, rc: Rect2, bg: Color = Color(0.035, 0.043, 0.045, 0.92),
		border: Color = Color(0.25, 0.24, 0.19, 0.9), radius: int = 2, bw: int = 1) -> Panel:
	rc.position.x += ui_dx
	var p := Panel.new()
	p.position = rc.position
	p.size = rc.size
	p.add_theme_stylebox_override("panel", style(bg, border, bw, radius))
	parent.add_child(p)
	return p

static func rect(parent: Node, r: Rect2, color: Color) -> ColorRect:
	r.position.x += ui_dx
	var c := ColorRect.new()
	c.position = r.position
	c.size = r.size
	c.color = color
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c

static func button(parent: Node, text: String, rc: Rect2, cb: Callable,
		variant: String = "normal", size: int = 22, _sub: String = "") -> Button:
	rc.position.x += ui_dx
	var b := Button.new()
	b.text = text
	b.position = rc.position
	b.size = rc.size
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", font("body"))
	b.add_theme_font_size_override("font_size", _fs(size))

	var fill := Color(0.05, 0.06, 0.06, 0.72)
	var line := Color(0.32, 0.30, 0.23, 0.95)
	var txt := INK
	if variant == "primary":
		fill = Color(0.72, 0.52, 0.18, 0.92)
		line = AMBER
		txt = Color("141310")
	elif variant == "danger":
		fill = Color(0.20, 0.07, 0.05, 0.85)
		line = Color(0.55, 0.20, 0.14, 1.0)
		txt = Color("e0b9ac")
	elif variant == "ghost":
		fill = Color(0, 0, 0, 0)
		line = Color(0.30, 0.29, 0.24, 0.8)
		txt = MUTE

	var normal := style(fill, line, 1, 2)
	var hover := style(fill.lightened(0.10) if variant != "primary" else Color(0.82, 0.62, 0.24, 0.95), AMBER, 1, 2)
	var pressed := style(fill.darkened(0.15), AMBER, 1, 2)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", style(Color(0.03, 0.03, 0.03, 0.6), Color(0.15, 0.15, 0.14), 1, 2))
	b.add_theme_color_override("font_color", txt)
	b.add_theme_color_override("font_hover_color", Color("171410") if variant == "primary" else AMBER)
	b.add_theme_color_override("font_pressed_color", Color("171410") if variant == "primary" else AMBER)
	b.add_theme_color_override("font_disabled_color", Color(0.35, 0.35, 0.33))
	b.mouse_entered.connect(func(): Sfx.ui("hover"))
	b.pressed.connect(func():
		if variant == "primary":
			Sfx.ui("heavy")
		else:
			Sfx.ui("click")
		if cb.is_valid():
			cb.call()
	)
	parent.add_child(b)
	return b

static func close_button(parent: Node, rc: Rect2, cb: Callable) -> Button:
	rc.position.x += ui_dx
	var b := button(parent, "X", rc, cb, "ghost", 18)
	b.tooltip_text = "关闭"
	b.add_theme_stylebox_override("normal", style(Color(0.04, 0.05, 0.05, 0.78), Color(0.28, 0.27, 0.22, 0.9), 1, 3))
	b.add_theme_stylebox_override("hover", style(Color(0.13, 0.07, 0.05, 0.92), Color(0.78, 0.25, 0.16, 0.95), 1, 3))
	b.add_theme_stylebox_override("pressed", style(Color(0.08, 0.04, 0.03, 0.95), Color(0.78, 0.25, 0.16, 0.95), 1, 3))
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", Color(0.96, 0.72, 0.62))
	b.add_theme_color_override("font_pressed_color", Color(0.96, 0.72, 0.62))
	return b

static func hline(parent: Node, x: float, y: float, w: float, color: Color = Color(0.3, 0.28, 0.22, 0.8), h: float = 1.0) -> void:
	rect(parent, Rect2(x, y, w, h), color)

static func tag(parent: Node, text: String, pos: Vector2, color: Color = MUTE, size: int = 12) -> Label:
	pos.x += ui_dx
	var l := label(parent, text, pos, size, color, "mono", 260)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	return l

static func icon_rect(parent: Node, icon_name: String, r: Rect2, color: Color = Color.WHITE) -> TextureRect:
	r.position.x += ui_dx
	var t := TextureRect.new()
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2.ZERO
	t.texture = icon(icon_name)
	t.position = r.position
	t.size = r.size
	t.modulate = color
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(t)
	t.size = r.size
	return t

static func gradient_overlay(parent: Node, r: Rect2, top: Color, bottom: Color) -> TextureRect:
	r.position.x += ui_dx
	var g := Gradient.new()
	g.set_color(0, top)
	g.set_color(1, bottom)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(0, 1)
	t.width = 8
	t.height = 256
	var trect := TextureRect.new()
	trect.texture = t
	trect.position = r.position
	trect.size = r.size
	trect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	trect.stretch_mode = TextureRect.STRETCH_SCALE
	trect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(trect)
	return trect

# ---------------------------------------------------------------- 全屏切换
static func is_fullscreen() -> bool:
	var w := (Engine.get_main_loop() as SceneTree).root
	return w.mode == Window.MODE_FULLSCREEN or w.mode == Window.MODE_EXCLUSIVE_FULLSCREEN

static func toggle_fullscreen() -> void:
	var w := (Engine.get_main_loop() as SceneTree).root
	w.mode = Window.MODE_WINDOWED if is_fullscreen() else Window.MODE_FULLSCREEN

## 全屏/窗口切换按钮，点击后自动改文字。
static func fullscreen_button(parent: Node, rc: Rect2, variant: String = "ghost", font_size: int = 20) -> Button:
	rc.position.x += ui_dx
	var b := button(parent, "窗口" if is_fullscreen() else "全屏", rc, Callable(), variant, font_size)
	b.pressed.connect(func() -> void:
		toggle_fullscreen()
		b.text = "窗口" if is_fullscreen() else "全屏"
	)
	return b

## —— 物品 tooltip 文本的唯一来源（仓库界面 / 营地主界面仓库 / 商店共用同一结构） ——
static func item_summary(d: Dictionary) -> String:
	if typeof(d.get("weapon", null)) == TYPE_DICTIONARY:
		var w: Dictionary = d["weapon"]
		var sp := "∞" if int(w.get("mags", -1)) < 0 else str(int(w.get("mags", 0)))
		var pl := int(w.get("pellets", 1))
		var dtxt := "%d×%d 伤害" % [int(w.get("dmg", 0)), pl] if pl > 1 else "%d 伤害" % int(w.get("dmg", 0))
		var opt_m := int(round(Game.opt_range_of(w) / 10.0))
		return "%s / 弹匣 %d / 射速 %d / 备用 %s / 优势射程 %dm" % [dtxt, int(w.get("mag", 0)), int(w.get("rpm", 0)), sp, opt_m]
	if typeof(d.get("melee", null)) == TYPE_DICTIONARY:
		var m: Dictionary = d["melee"]
		var mtxt := "伤害 %d / 范围 %.0f / 扇形 %.0f°" % [int(m.get("dmg", 0)), float(m.get("range", 0)), float(m.get("arc", 0))]
		var met := str(d.get("effect_text", ""))
		return mtxt + (" / " + met if met != "" else "")
	if str(d.get("type", "")) == "armor":
		var parts: Array = ["护甲 +%d" % int(d.get("armor", 0))]
		var sm := float(d.get("speed_mul", 1.0))
		if not is_equal_approx(sm, 1.0):
			parts.append("移速 %+d%%" % int(round((sm - 1.0) * 100.0)))
		var hb := float(d.get("heal_bonus", 0.0))
		if hb > 0.0:
			parts.append("治疗效果 +%d%%" % int(round(hb * 100.0)))
		var et := str(d.get("effect_text", ""))
		if et != "":
			parts.append(et)
		return " / ".join(parts)
	if str(d.get("type", "")) == "buff":
		return Game.effect_summary(d) if Game.effect_summary(d) != "" else "背包增益"
	if str(d.get("type", "")) == "med" or str(d.get("type", "")) == "stim" or str(d.get("type", "")) == "consumable" or str(d.get("type", "")) == "explosive":
		return str(d.get("use_text", Game.type_name(str(d.get("type", "")))))
	return ""

## 返回 {title, tline, summary, et, desc}；et 已按“摘要已覆盖/配件”规则消隐
static func tooltip_sections(d: Dictionary) -> Dictionary:
	var typ := str(d.get("type", "junk"))
	var title := str(d.get("name", d.get("id", "物品")))
	var tline := Game.type_name(typ)
	if typ == "weapon":
		tline += "/" + Game.class_label(str(d.get("weapon", {}).get("class", "")))
	tline += " / 价值 %d / 重量 %.2f" % [int(d.get("value", 0)), Game.weight_of(str(d.get("id", d.get("name", ""))))]
	var summary := item_summary(d)
	var et := str(d.get("effect_text", ""))
	if et != "" and (typ == "buff" or summary.contains(et)):
		et = ""
	return {
		"title": title,
		"tline": tline,
		"summary": summary,
		"et": et,
		"desc": str(d.get("desc", "")),
	}
