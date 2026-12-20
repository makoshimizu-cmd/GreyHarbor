extends Node2D
## 可搜刮点：图标 + 光圈 + 光柱 + 贴近时在物件上方显示“按住 E 搜刮”和进度。

var raid: Node
var type_id := "supply"
var display_name := "补给"
var icon_name := "ac_ration_pouch"
var items: Array = []
var items_override: Array = []
var searched := false          # 已经生成过内容（不一定拿空）
var depleted := false          # 内容已全部取走
var special := false
var _t := 0.0
var _hold := 0.0
var _focus := false
var _sprite: Sprite2D
var _light: PointLight2D
var _beam: Sprite2D
var _glow: Sprite2D
var _base_scale := 1.0

func setup(p_type: String, p_special: bool = false) -> void:
	type_id = p_type
	special = p_special
	if special:
		display_name = "军需箱"
		icon_name = "ac_ballistic_vest"
		items_override = Game.AIRDROP_FIXED
	elif Game.loot_tables.has(type_id):
		var d: Dictionary = Game.loot_tables[type_id]
		display_name = d.get("name", "补给")
		icon_name = d.get("icon", "ac_ration_pouch")
	z_index = 6
	_build()

func _build() -> void:
	var shadow := Sprite2D.new()
	shadow.texture = UI.tex("res://assets/art/light/shadow.png")
	shadow.scale = Vector2(0.45, 0.45)
	shadow.modulate = Color(0, 0, 0, 0.5)
	shadow.z_index = -1
	add_child(shadow)

	# 竖直光柱：远处也能看到
	_beam = Sprite2D.new()
	_beam.texture = UI.tex("res://assets/art/light/glow.png")
	_beam.scale = Vector2(0.34, 2.8)
	_beam.position = Vector2(0, -108)
	_beam.modulate = Color(1.0, 0.66, 0.22, 0.20)
	_beam.z_index = 0
	add_child(_beam)

	_glow = Sprite2D.new()
	_glow.texture = UI.tex("res://assets/art/light/glow.png")
	_glow.scale = Vector2(0.9, 0.9)
	_glow.position = Vector2(0, -32)
	_glow.modulate = Color(1.0, 0.72, 0.28, 0.35)
	_glow.z_index = 1
	add_child(_glow)

	_sprite = Sprite2D.new()
	_apply_icon()
	_sprite.z_index = 2
	add_child(_sprite)

	_light = PointLight2D.new()
	_light.texture = UI.tex("res://assets/art/light/glow.png")
	_light.color = Color(1.0, 0.68, 0.26) if not special else Color(1.0, 0.50, 0.20)
	_light.energy = 0.75
	_light.texture_scale = 1.0
	_light.position = Vector2(0, -32)
	add_child(_light)

func _apply_icon() -> void:
	if _sprite == null:
		return
	_sprite.texture = UI.icon(icon_name)
	if _sprite.texture:
		var m: float = maxf(_sprite.texture.get_width(), _sprite.texture.get_height())
		_base_scale = 64.0 / maxf(1.0, m)
		_sprite.scale = Vector2.ONE * _base_scale
	_sprite.position = Vector2(0, -32)
	_sprite.visible = true

func set_custom(p_name: String, p_icon: String, p_items: Array) -> void:
	display_name = p_name
	icon_name = p_icon
	items_override = p_items.duplicate()
	items.clear()
	searched = false
	depleted = false
	_apply_icon()
	if _beam:
		_beam.visible = true
	if _glow:
		_glow.visible = true

func _process(delta: float) -> void:
	_t += delta
	if not depleted:
		var bob := sin(_t * 2.8) * 2.5
		if _sprite:
			_sprite.position = Vector2(0, -32 + bob)
			var pulse := 1.0 + 0.035 * sin(_t * 2.8)
			_sprite.scale = Vector2.ONE * _base_scale * pulse
			var close := false
			if raid and is_instance_valid(raid.player):
				close = global_position.distance_to(raid.player.global_position) < 58.0
			_sprite.visible = true
			var mod := _sprite.modulate
			mod.a = 0.35 if close else 1.0
			_sprite.modulate = mod
		if _light:
			_light.energy = 0.62 + 0.18 * sin(_t * 2.2)
		if _beam:
			_beam.modulate.a = 0.14 + 0.07 * sin(_t * 1.7)
		if _glow:
			_glow.modulate.a = 0.26 + 0.12 * sin(_t * 2.2)
	queue_redraw()

func _draw() -> void:
	if depleted:
		return
	var near := _focus
	# 光圈、背板、进度全部以同一个容器中心为圆心，避免“容器和光圈分离”。
	var c := Vector2(0, -32)
	draw_circle(c, 42.0, Color(0.95, 0.68, 0.24, 0.055))
	draw_arc(c, 34.0 + sin(_t * 2.8) * 2.0, 0, TAU, 36, Color(0.98, 0.74, 0.30, 0.42), 2.0)
	draw_arc(c, 45.0 + sin(_t * 2.8) * 3.0, 0, TAU, 40, Color(0.98, 0.74, 0.30, 0.16), 1.0)
	draw_circle(c, 36.0, Color(0.025, 0.03, 0.03, 0.78))
	draw_arc(c, 36.0, 0, TAU, 30, Color(0.95, 0.72, 0.30, 0.55), 1.5)
	# 顶部菱形 + 指向上方标签的细线
	var dy := sin(_t * 2.4) * 3.0
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, -88 + dy), Vector2(6, -80 + dy), Vector2(0, -72 + dy), Vector2(-6, -80 + dy)
	]), Color(0.98, 0.76, 0.32, 0.95))
	# 搜刮进度
	if _hold > 0.0:
		draw_arc(c, 42.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(_hold, 0.0, 1.0), 40, Color(0.98, 0.8, 0.36), 4.0)

func set_hold_progress(v: float) -> void:
	_hold = clampf(v, 0.0, 1.0)
	if _hold <= 0.0:
		queue_redraw()

func set_focus(v: bool) -> void:
	_focus = v

func can_search() -> bool:
	return not depleted

func search() -> void:
	if depleted:
		return
	if not searched:
		searched = true
		if items_override.size() > 0:
			items = items_override.duplicate()
		else:
			items = raid.generate_loot(type_id)
	_hold = 0.0
	if items.is_empty():
		_deplete()
	queue_redraw()

func refresh_after_take() -> void:
	if items.is_empty():
		_deplete()
	queue_redraw()

func _deplete() -> void:
	depleted = true
	if raid and raid.get("loot_nodes") != null:
		raid.loot_nodes.erase(self)
	set_process(false)
	_hold = 0.0
	if _light:
		_light.queue_free()
		_light = null
	if _beam:
		_beam.visible = false
	if _glow:
		_glow.visible = false
	if _sprite:
		_sprite.visible = false
	queue_redraw()

func whiff() -> void:
	if _sprite:
		var tw := create_tween()
		tw.tween_property(_sprite, "rotation", 0.08, 0.06)
		tw.tween_property(_sprite, "rotation", -0.08, 0.08)
		tw.tween_property(_sprite, "rotation", 0.0, 0.06)
