extends Node2D
## 手榴弹 / 管状炸弹 / 炸药 / 阔剑地雷。
## 投掷物会减速后起爆；阔剑地雷落地布防，感染者靠近时触发。

var raid: Node
var data: Dictionary = {}
var velocity := Vector2.ZERO
var fuse := 1.2
var radius := 140.0
var dmg := 80
var mode := "throw"
var trigger := 0.0
var armed := false
var exploded := false
var _sprite: Sprite2D
var _light: PointLight2D
var _beep_t := 0.0
var _t := 0.0

func setup(p_raid: Node, pos: Vector2, dir: Vector2, item_data: Dictionary, charge: float = 1.0) -> void:
	raid = p_raid
	data = item_data
	var ex: Dictionary = item_data.get("explosive", {})
	fuse = float(ex.get("fuse", 1.2))
	radius = float(ex.get("radius", 140.0))
	dmg = int(ex.get("dmg", 80))
	if raid and is_instance_valid(raid.player):
		dmg = maxi(1, int(round(float(dmg) * (1.0 + float(raid.player.buffs.get("explosive_dmg", 0.0))))))
		# 爆炸范围词条（雷管盒等）：半径按比例放大
		radius *= 1.0 + clampf(float(raid.player.buffs.get("explosive_radius", 0.0)), 0.0, 1.0)
	mode = str(ex.get("mode", "throw"))
	trigger = float(ex.get("trigger", 0.0))
	global_position = pos
	if mode == "throw":
		# 按蓄力换算落点距离；当前减速为 720 px/s²，v=sqrt(2*a*d)。
		var dist := lerpf(float(ex.get("throw_min", 150.0)), float(ex.get("throw_range", 650.0)), clampf(charge, 0.0, 1.0))
		velocity = dir.normalized() * sqrt(2.0 * 720.0 * dist)
	_build()
	Sfx.play_at("tv_click", pos, -5.0, 1.15)

func _build() -> void:
	_sprite = Sprite2D.new()
	_sprite.texture = UI.icon(str(data.get("icon", "ex_grenade")))
	if _sprite.texture:
		var m: float = maxf(_sprite.texture.get_width(), _sprite.texture.get_height())
		_sprite.scale = Vector2.ONE * (42.0 / maxf(1.0, m))
	_sprite.position = Vector2(0, -24)
	_sprite.z_index = 5
	add_child(_sprite)

	_light = PointLight2D.new()
	_light.texture = UI.tex("res://assets/art/light/glow.png")
	_light.color = Color(1.0, 0.35, 0.18) if mode == "claymore" else Color(1.0, 0.55, 0.22)
	_light.energy = 0.45
	_light.texture_scale = 0.7
	_light.position = Vector2(0, -18)
	add_child(_light)

func _process(delta: float) -> void:
	if exploded:
		return
	_t += delta
	_beep_t -= delta
	if mode == "throw":
		global_position += velocity * delta
		velocity = velocity.move_toward(Vector2.ZERO, 720.0 * delta)
		fuse -= delta
		if fuse <= 0.0:
			_explode()
			return
		if _beep_t <= 0.0:
			_beep_t = clampf(fuse * 0.25, 0.10, 0.35)
			Sfx.play_at("tv_click", global_position, -12.0, 1.45)
	else:
		if not armed:
			fuse -= delta
			if fuse <= 0.0:
				armed = true
				Sfx.play_at("tv_click", global_position, -5.0, 0.85)
		elif trigger > 0.0:
			for z in raid.zombies:
				if is_instance_valid(z) and not z.dead and z.global_position.distance_to(global_position) < trigger:
					_explode()
					return
	queue_redraw()

func _draw() -> void:
	var col := Color(1.0, 0.28, 0.16, 0.8) if armed or mode == "claymore" else Color(1.0, 0.62, 0.24, 0.75)
	var r := 24.0 + sin(_t * 8.0) * 2.0
	draw_arc(Vector2(0, -24), r, 0, TAU, 24, col, 2.0)
	draw_arc(Vector2(0, -24), r + 7.0, 0, TAU, 24, Color(col.r, col.g, col.b, 0.20), 1.0)
	if mode == "claymore" and armed:
		# 内圈=引爆范围（红），外圈=爆炸范围（橙）
		draw_circle(Vector2(0, -24), trigger, Color(1.0, 0.30, 0.16, 0.10))
		draw_arc(Vector2(0, -24), trigger, 0, TAU, 40, Color(1.0, 0.30, 0.16, 0.55), 1.5)
		draw_circle(Vector2(0, -24), radius, Color(1.0, 0.62, 0.24, 0.06))
		draw_arc(Vector2(0, -24), radius, 0, TAU, 56, Color(1.0, 0.62, 0.24, 0.32), 1.5)

func _explode() -> void:
	if exploded:
		return
	exploded = true
	raid.explode(global_position, radius, dmg)
	queue_free()
