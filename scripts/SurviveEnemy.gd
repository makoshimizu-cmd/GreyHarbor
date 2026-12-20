extends Node2D
## 丧尸潮（波次生存）模式的感染者：无物理体的轻量追击单位，位置由 Survive 统一推进。

static var _cache: Dictionary = {}

var type_id := "walker"
var display_name := ""
var hp := 70.0
var max_hp := 70.0
var speed := 58.0
var dmg := 12.0
var radius := 16.0
var height := 120.0
var xp := 1
var boss := false
var dead := false
var hit_cd := 0.0
var knock_vel := Vector2.ZERO   # 击退冲量（衰减式，对齐搜打撤 apply_knock）
var stagger_t := 0.0            # 硬直：期间不移动

var _sprite: AnimatedSprite2D
var _shadow: Sprite2D
var _flash := 0.0
var _wobble := 0.0
var _base_mod := Color.WHITE

func setup(p_type: String, hp_in: float, speed_in: float, dmg_in: float, is_boss: bool = false) -> void:
	type_id = p_type
	var d: Dictionary = Game.enemy(type_id)
	display_name = str(d.get("name", type_id))
	height = float(d.get("h", 120.0))
	radius = float(d.get("radius", 16.0))
	xp = int(d.get("xp", 1))
	boss = is_boss
	max_hp = maxf(1.0, hp_in)
	hp = max_hp
	speed = maxf(10.0, speed_in)
	dmg = maxf(1.0, dmg_in)
	if boss:
		xp = maxi(24, xp * 3)
	_build()

func _build() -> void:
	_shadow = Sprite2D.new()
	_shadow.texture = UI.tex("res://assets/art/light/shadow.png")
	_shadow.scale = Vector2(0.62, 0.62) * (height / 120.0)
	_shadow.modulate = Color(0, 0, 0, 0.45)
	_shadow.z_index = -1
	add_child(_shadow)

	var entry := _frames_for(type_id)
	var frames: SpriteFrames = entry["frames"]
	var frame_h := float(entry["h"])
	_sprite = AnimatedSprite2D.new()
	_sprite.sprite_frames = frames
	_sprite.animation = "move"
	_sprite.position = Vector2(0, -height * 0.5)
	_sprite.z_index = 1
	if frame_h > 0.0:
		_sprite.scale = Vector2.ONE * (height / frame_h)
	_sprite.play("move")
	add_child(_sprite)

	_base_mod = Color(1.05, 1.08, 1.02)
	if type_id == "runner" or type_id == "hound":
		_sprite.speed_scale = 1.35
	elif type_id == "brute" or type_id == "fatty":
		_sprite.speed_scale = 0.8
		_base_mod = Color(1.10, 0.98, 0.86)
	elif boss:
		_sprite.speed_scale = 0.72
		_base_mod = Color(1.12, 1.04, 0.96)
	_sprite.modulate = _base_mod
	z_index = 6 if boss else 5

static func _frames_for(t: String) -> Dictionary:
	if _cache.has(t):
		return _cache[t]
	var fr := SpriteFrames.new()
	fr.add_animation("move")
	fr.set_animation_speed("move", 10.0)
	fr.set_animation_loop("move", true)
	var fh := 0.0
	for i in 16:
		var tex := UI.tex("res://assets/art/monsters/%s/frame_%03d.png" % [t, i])
		if tex:
			fr.add_frame("move", tex)
			if fh <= 0.0:
				fh = float(tex.get_height())
	if fr.get_frame_count("move") == 0:
		# 以 monsters 动图为准：缺失帧时告警（char 静态图外观与动图不一致，已移除）
		push_warning("缺少怪物动画帧：assets/art/monsters/%s" % t)
	var out := {"frames": fr, "h": fh}
	_cache[t] = out
	return out

func tick(delta: float, target: Vector2) -> void:
	if dead:
		return
	# 击退冲量积分（先于追击，追击会被击退位移覆盖出空隙）
	if knock_vel.length() > 1.0:
		position += knock_vel * delta
		knock_vel = knock_vel.move_toward(Vector2.ZERO, 900.0 * delta)
	stagger_t = maxf(0.0, stagger_t - delta)
	if stagger_t <= 0.0:
		var to := target - position
		var dist := to.length()
		# 停止推进距离：贴身后不再向玩家中心挤压（原会穿身而过并来回抖动，像吸附在身上）
		var stop := radius + 26.0
		if dist > stop:
			var dir := to / dist
			_wobble += delta * 7.0
			var side := Vector2(-dir.y, dir.x) * sin(_wobble) * 0.14
			var step := (dir + side).normalized() * speed * delta
			position += (to.normalized() * maxf(0.0, dist - stop)).limit_length(step.length()) + side * delta * 8.0
			if _sprite:
				_sprite.flip_h = dir.x < 0.0
	hit_cd = maxf(0.0, hit_cd - delta)
	_flash = maxf(0.0, _flash - delta)
	if _sprite:
		_sprite.modulate = Color(2.2, 2.2, 2.2) if _flash > 0.0 else _base_mod

func take_hit(amount: float) -> void:
	if dead:
		return
	hp -= amount
	_flash = 0.08
	queue_redraw()

## 击退：force 为搜打撤 melee.knock 数值（速度冲量，快速衰减）
func apply_knock(dir: Vector2, force: float) -> void:
	if dead:
		return
	knock_vel = dir * maxf(120.0, force * 1.6)

## 硬直：短暂停止追击（对齐搜打撤 stagger_time）
func apply_stagger(t: float) -> void:
	if dead:
		return
	stagger_t = maxf(stagger_t, t)

func is_dead() -> bool:
	return hp <= 0.0

func _draw() -> void:
	if hp >= max_hp and not boss:
		return
	var w := 64.0
	var y := -height - 16.0
	var pct := clampf(hp / maxf(1.0, max_hp), 0.0, 1.0)
	draw_rect(Rect2(-w * 0.5, y, w, 6.0), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(-w * 0.5, y, w * pct, 6.0), Color(0.86, 0.26, 0.18) if not boss else Color(0.92, 0.44, 0.20))
	if boss:
		draw_string(UI.font("body"), Vector2(-120, y - 10.0), display_name, HORIZONTAL_ALIGNMENT_CENTER, 240, UI.fs_draw(15), UI.AMBER)
