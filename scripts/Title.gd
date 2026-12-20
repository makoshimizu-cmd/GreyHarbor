extends Control
## 标题画面。

var main: Node

var _dot: ColorRect
var _t := 0.0
var _backdrops: Array[Control] = []

func _ready() -> void:
	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.7)
	Sfx.music("title", -7.0)

func _process(delta: float) -> void:
	_t += delta
	if _dot:
		_dot.modulate.a = 0.35 + 0.65 * maxf(0.0, sin(_t * 2.6))

func _fit_viewport() -> void:
	UI.fit_menu(self)
	for backdrop in _backdrops:
		UI.cover_viewport(backdrop)

func _build() -> void:
	var bg := TextureRect.new()
	bg.texture = UI.tex("res://assets/art/bg/market_i8.png")
	bg.position = Vector2.ZERO
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.modulate = Color(0.78, 0.76, 0.72)
	add_child(bg)
	_backdrops.append(bg)
	UI.cover_viewport(bg)

	var shade := UI.gradient_overlay(self, Rect2(Vector2.ZERO, size), Color(0.01, 0.015, 0.016, 0.25), Color(0.01, 0.012, 0.012, 0.94))
	_backdrops.append(shade)
	UI.cover_viewport(shade)
	UI.rect(self, Rect2(0, 0, 1080, 1080), Color(0.02, 0.025, 0.025, 0.55))

	var ov := preload("res://scripts/Overlay.gd").new()
	add_child(ov)
	_backdrops.append(ov)
	UI.cover_viewport(ov)
	ov.set_rain(0.55)
	ov.set_vignette(0.75)

	# 右侧人物主视觉
	var art := TextureRect.new()
	art.texture = UI.tex("res://assets/art/char/survivor_full.png")
	art.position = Vector2(1220, 140)
	art.size = Vector2(640, 900)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.modulate = Color(0.88, 0.88, 0.85, 1.0)
	add_child(art)
	var fade := UI.gradient_overlay(self, Rect2(1120, 700, 760, 380), Color(0.01, 0.012, 0.012, 0.0), Color(0.01, 0.012, 0.012, 0.95))
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# 顶部信息条
	UI.rect(self, Rect2(64, 58, 3, 22), UI.AMBER)
	UI.label(self, "灰港 / 07 号隔离区", Vector2(80, 56), 18, UI.MUTE, "body", 800)
	var status := UI.label(self, "信号丢失", Vector2(1600, 56), 18, UI.RED, "body", 240, HORIZONTAL_ALIGNMENT_RIGHT)
	status.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_dot = UI.rect(self, Rect2(1574, 64, 8, 8), UI.RED)

	# 标题块
	UI.rect(self, Rect2(100, 262, 64, 3), UI.AMBER)
	UI.label(self, "灰港拾荒", Vector2(92, 284), 112, UI.INK, "body", 760)
	UI.label(self, "GREY HARBOR", Vector2(96, 424), 76, UI.AMBER, "display", 760)
	UI.label(self, "俯视角搜刮撤离", Vector2(102, 528), 20, UI.MUTE, "body", 760)
	UI.hline(self, 100, 566, 520, Color(0.32, 0.29, 0.22, 0.8))

	var desc := UI.label(self, "背着能装下的东西进来，\n带着能活着出去的东西离开。", Vector2(100, 592), 23, Color(0.82, 0.80, 0.74), "body", 640)
	desc.add_theme_constant_override("line_spacing", 10)

	UI.button(self, "进入营地", Rect2(100, 700, 430, 74), _on_start, "primary", 26)
	UI.button(self, "丧尸潮 · 波次生存", Rect2(554, 700, 430, 74), _on_survive, "normal", 24)
	UI.label(self, "出击前配装、整理物资", Vector2(100, 791), 16, UI.MUTE, "body", 430, HORIZONTAL_ALIGNMENT_CENTER)
	var movement := "摇杆走位" if Game.is_touch() else "WASD 走位"
	UI.label(self, "%s / 自动攻击 / 升级选装备" % movement, Vector2(554, 791), 16, UI.MUTE, "body", 430, HORIZONTAL_ALIGNMENT_CENTER)
	UI.hline(self, 100, 846, 884, Color(0.32, 0.29, 0.22, 0.8))
	var action_x := 100.0
	if Game.is_touch():
		UI.button(self, "触屏帮助", Rect2(action_x, 870, 184, 50), func(): main.show_touch_help(), "ghost", 20)
		action_x += 202.0
	if not OS.has_feature("android"):
		UI.fullscreen_button(self, Rect2(action_x, 870, 184, 50))
		action_x += 202.0
	UI.button(self, "退出", Rect2(action_x, 870, 160, 50), _on_quit, "ghost", 20)

	# 任务卡
	UI.panel(self, Rect2(1320, 760, 500, 230), Color(0.03, 0.035, 0.035, 0.78), Color(0.28, 0.26, 0.20, 0.85))
	UI.tag(self, "行动 / 拾荒者", Vector2(1344, 782), UI.AMBER, 15)
	UI.label(self, "灰港 / 随机封锁区", Vector2(1342, 808), 28, UI.INK, "body", 440)
	UI.hline(self, 1342, 852, 456, Color(0.25, 0.24, 0.20, 0.8))
	UI.label(self, "目标", Vector2(1342, 868), 14, UI.MUTE, "body", 100)
	UI.label(self, "搜刮物资，抵达撤离点", Vector2(1430, 866), 17, UI.INK, "body", 380)
	UI.label(self, "倒计时", Vector2(1342, 902), 14, UI.MUTE, "body", 100)
	UI.label(self, "08 : 00（封锁倒计时）", Vector2(1430, 900), 17, UI.INK, "body", 380)
	UI.label(self, "风险", Vector2(1342, 936), 14, UI.MUTE, "body", 100)
	UI.label(self, "感染密度：高 / 死亡丢失背包与装备", Vector2(1430, 934), 17, UI.RED, "body", 380)

	# 底部
	UI.hline(self, 100, 982, 1720, Color(0.22, 0.21, 0.18, 0.7))

func _on_start() -> void:
	main.goto_camp()

func _on_survive() -> void:
	main.start_survive()

func _on_quit() -> void:
	get_tree().quit()
