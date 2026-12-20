extends CharacterBody2D
## 感染者 AI：游荡、追击、近战/远程攻击、受击与死亡。

var raid: Node
var type_id := "walker"
var data: Dictionary = {}
var hp := 60
var max_hp := 60
var speed := 55.0
var dmg := 10
var attack_cd := 1.2
var sight := 330.0
var radius := 15.0
var attack_reach := 45.0
var stun_t := 0.0
var h := 120.0
var ztype := "melee"
var knock_power := 90.0
var explode_dmg := 0
var explode_radius := 135.0
var gun_resist := 0.0
var effect := ""
var effect_cd := 0.0
var effect_t := 0.0
var summon_type := "runner"
var charge_speed := 0.0
var charge_time := 0.55
var fuse_radius := 0.0
var fuse_time := 0.75
var is_boss := false
var _fuse_t := -1.0
var _exploded := false
var _dash_t := 0.0
var _los_t := randf() * 0.15      # LOS 判定错峰计时
var _los_cache := false           # 缓存的视线结果
var _dash_dir := Vector2.ZERO

var dead := false
var target: Node2D
var state := "idle"
var _sprite: AnimatedSprite2D
var _shadow: Sprite2D
var _name_label: Label
var _hurt: Area2D
var _head: Area2D
var _t := 0.0
var _wander := Vector2.ZERO
var _wander_t := 0.0
var _atk_t := 0.0
var _alert_t := 0.0
var _sees_player := false
var _flash := 0.0
var _lunge := 0.0
var _knock := Vector2.ZERO
const CONTACT_RECOIL := 145.0
var _contact_recoil_t := 0.0
var _avoid_t := 0.0
var _avoid_sign := 1.0
var _groan_t := 0.0
var _base_mod := Color.WHITE

func setup(p_raid: Node, p_type: String, pos: Vector2) -> void:
	raid = p_raid
	type_id = p_type
	data = Game.enemy(p_type).duplicate(true)
	var mul := Game.difficulty_mul()
	hp = int(round(float(data.get("hp", 60)) * float(mul["hp"])))
	max_hp = hp
	speed = float(data.get("speed", 55.0))
	dmg = int(round(float(data.get("dmg", 10)) * float(mul["dmg"])))
	attack_cd = float(data.get("cd", 1.2))
	sight = float(data.get("sight", 330.0))
	radius = float(data.get("radius", 15.0))
	# 近战攻击触发距离：默认(radius+30)，数据表可用 reach 覆盖（犬/Boss 比玩家近战更长）。
	attack_reach = float(data.get("reach", radius + 30.0))
	h = float(data.get("h", 120.0))
	ztype = str(data.get("type", "melee"))
	knock_power = float(data.get("knock", 90.0))
	explode_dmg = int(data.get("explode", 0))
	explode_radius = float(data.get("explode_radius", 135.0))
	gun_resist = clampf(float(data.get("gun_resist", 0.0)), 0.0, 0.9)
	effect = str(data.get("effect", ""))
	effect_cd = float(data.get("effect_cd", 5.0))
	effect_t = effect_cd
	summon_type = str(data.get("summon_type", "runner"))
	charge_speed = float(data.get("charge_speed", 170.0))
	charge_time = float(data.get("charge_time", 0.55))
	fuse_radius = float(data.get("fuse_radius", 0.0))
	fuse_time = float(data.get("fuse_time", 0.75))
	is_boss = bool(data.get("boss", false))
	global_position = pos
	_wander = pos
	target = raid.player

	collision_layer = 4
	collision_mask = 1 | 2 | 4
	var cs := CollisionShape2D.new()
	var sh := CircleShape2D.new()
	sh.radius = radius
	cs.shape = sh
	add_child(cs)

	# 躯干命中区：脚到胸口。头部单独一块，方便做爆头判定。
	_hurt = Area2D.new()
	_hurt.collision_layer = 8
	_hurt.collision_mask = 0
	_hurt.monitoring = true
	_hurt.monitorable = true
	_hurt.set_meta("hit_part", "body")
	var hc := CollisionShape2D.new()
	var cap := CapsuleShape2D.new()
	cap.radius = maxf(15.0, radius * 1.10)
	cap.height = maxf(cap.radius * 2.0 + 8.0, h * 0.54)
	hc.shape = cap
	hc.position = Vector2(0, -h * 0.36)
	_hurt.add_child(hc)
	add_child(_hurt)

	# 头部命中区：以人物立绘的头部中心为准（立绘底边在脚，头顶约 -h）。
	_head = Area2D.new()
	_head.collision_layer = 8
	_head.collision_mask = 0
	_head.monitoring = true
	_head.monitorable = true
	_head.set_meta("hit_part", "head")
	var hh := CollisionShape2D.new()
	var hc2 := CircleShape2D.new()
	hc2.radius = maxf(10.0, h * 0.12)
	hh.shape = hc2
	hh.position = Vector2(0, -h * 0.88)
	_head.add_child(hh)
	add_child(_head)

	_shadow = Sprite2D.new()
	_shadow.texture = UI.tex("res://assets/art/light/shadow.png")
	_shadow.scale = Vector2(0.7, 0.7) * (h / 120.0)
	_shadow.modulate = Color(0, 0, 0, 0.5)
	_shadow.z_index = -2
	add_child(_shadow)

	var frames := SpriteFrames.new()
	frames.add_animation("move")
	frames.set_animation_speed("move", 10.0)
	frames.set_animation_loop("move", true)
	var frame_h := 0.0
	for i in 16:
		var ft := UI.tex("res://assets/art/monsters/%s/frame_%03d.png" % [type_id, i])
		if ft:
			frames.add_frame("move", ft)
			if frame_h <= 0.0:
				frame_h = float(ft.get_height())
	if frames.get_frame_count("move") == 0:
		# 以 monsters 动图为准：缺失帧时不再用 char 静态图顶替（外观不一致）
		push_warning("缺少怪物动画帧：assets/art/monsters/%s" % str(type_id))
	_sprite = AnimatedSprite2D.new()
	_sprite.sprite_frames = frames
	_sprite.animation = "move"
	if frame_h > 0.0:
		_sprite.scale = Vector2.ONE * (h / frame_h)
	_sprite.position = Vector2(0, -h * 0.5)
	_sprite.z_index = 1
	_sprite.play("move")
	add_child(_sprite)
	if type_id == "runner" or type_id == "spitter":
		_base_mod = Color(1.04, 1.10, 1.00)
	elif type_id == "fatty":
		_base_mod = Color(1.10, 0.96, 0.82)
	elif type_id == "bloater":
		_base_mod = Color(0.98, 1.08, 0.92)
	elif is_boss:
		_base_mod = Color(1.08, 1.04, 0.98)
	else:
		_base_mod = Color(1.06, 1.10, 1.00)
	_sprite.modulate = _base_mod

	if is_boss:
		_name_label = UI.label(self, str(data.get("name", "BOSS")), Vector2(-160, -h - 46), 15, UI.AMBER, "body", 320, HORIZONTAL_ALIGNMENT_CENTER)
		_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		_name_label.add_theme_constant_override("outline_size", 4)

func _physics_process(delta: float) -> void:
	if dead:
		return
	_t += delta
	_atk_t = maxf(0.0, _atk_t - delta)
	_alert_t = maxf(0.0, _alert_t - delta)
	_avoid_t = maxf(0.0, _avoid_t - delta)
	_groan_t = maxf(0.0, _groan_t - delta)
	_flash = maxf(0.0, _flash - delta)
	_lunge = maxf(0.0, _lunge - delta * 4.0)
	_knock = _knock.lerp(Vector2.ZERO, minf(1.0, delta * 7.0))
	_contact_recoil_t = maxf(0.0, _contact_recoil_t - delta)
	effect_t = maxf(0.0, effect_t - delta)
	_dash_t = maxf(0.0, _dash_t - delta)
	stun_t = maxf(0.0, stun_t - delta)
	if stun_t > 0.0:
		velocity = Vector2.ZERO
		return

	if not is_instance_valid(target) or not target.alive:
		velocity = Vector2.ZERO
		return

	var to: Vector2 = target.global_position - global_position
	var dist := to.length()

	# 膨胀者在近距离点燃引信，引信归零后原地爆炸。
	if explode_dmg > 0 and fuse_radius > 0.0 and not _exploded:
		if _fuse_t < 0.0 and dist < fuse_radius:
			_fuse_t = fuse_time
			raid.hud.log("膨胀者身上的引信开始嘶响。", "warn")
		if _fuse_t >= 0.0:
			_fuse_t -= delta
			if _fuse_t <= 0.0:
				_detonate()
				return

	_trigger_boss_effect(delta, to, dist)
	# LOS 射线查询按僵尸错峰节流（0.15s/只），90 只时射线量降约 8 倍。
	_los_t -= delta
	if _los_t <= 0.0:
		_los_t = 0.15
		_los_cache = _los()
	var see := dist < sight and _los_cache
	_sees_player = see
	if see:
		if state != "chase":
			state = "chase"
			_maybe_groan()
		_alert_t = maxf(_alert_t, 1.5)
		_wander = target.global_position

	if _alert_t > 0.0:
		state = "chase"
	elif state == "chase":
		# 警报结束后回到游荡，而不是永久锁定玩家实时坐标。
		state = "wander"

	if state == "chase":
		var chase_to: Vector2 = to
		var chase_dist := dist
		if not see:
			chase_to = _wander - global_position
			chase_dist = chase_to.length()
			if chase_dist < 28.0:
				state = "wander"
		if state == "chase":
			_chase(delta, chase_to, chase_dist)
	else:
		_wander_around(delta)

	if _contact_recoil_t > 0.0:
		velocity = _knock
	else:
		velocity += _knock
	var previous_bucket: Vector2i = raid.zombie_bucket(global_position)
	move_and_slide()
	global_position.x = clampf(global_position.x, 60.0, MapData.W - 60.0)
	global_position.y = clampf(global_position.y, 60.0, MapData.H - 60.0)
	var current_bucket: Vector2i = raid.zombie_bucket(global_position)
	if current_bucket != previous_bucket:
		raid.move_zombie_between_buckets(self, previous_bucket, current_bucket)

	_update_look(to)

func _trigger_boss_effect(_delta: float, to: Vector2, dist: float) -> void:
	if effect == "" or target == null:
		return
	if effect == "summon" and effect_t <= 0.0 and dist < 920.0:
		effect_t = effect_cd
		for i in 2:
			var a := TAU * float(i) / 2.0 + randf_range(-0.4, 0.4)
			raid._spawn_zombie(summon_type, global_position + Vector2.RIGHT.rotated(a) * randf_range(95.0, 130.0))
		raid.fx.explosion(global_position + Vector2(0, -h * 0.35), 72.0)
		raid.hud.log("原种发出低频尖啸，周围传来新的脚步。", "warn")
	elif effect == "shockwave" and effect_t <= 0.0 and dist < 230.0:
		effect_t = effect_cd
		raid.shake(9.0)
		raid.fx.explosion(global_position + Vector2(0, -h * 0.35), 140.0)
		if target and target.alive and target.global_position.distance_to(global_position) < 170.0:
			target.take_damage(dmg, global_position, "shockwave")
	elif effect == "charge" and effect_t <= 0.0 and dist > 170.0 and dist < 760.0:
		effect_t = effect_cd
		_dash_t = charge_time
		_dash_dir = to.normalized()
		raid.hud.log("钻掘者压低身体，准备冲锋。", "warn")

func _chase(_delta: float, to: Vector2, dist: float) -> void:
	var dir := to.normalized()
	if _dash_t > 0.0:
		velocity = _dash_dir * charge_speed
		if dist < radius + 55.0 and _atk_t <= 0.0:
			_attack()
			_dash_t = 0.0
		return
	var stop := radius + 24.0
	if ztype == "ranged":
		stop = 250.0
		if dist < 165.0:
			# 贴脸时先后撤，不能因为 stop=250 而让后退分支永远不执行。
			velocity = -dir.normalized() * speed * 0.62
			return
		if dist < 320.0:
			dir = Vector2.ZERO
		if dist < 460.0 and _atk_t <= 0.0 and _los():
			_shoot_acid(to.normalized())
			return
	if _avoid_t > 0.0:
		dir = dir.rotated(_avoid_sign * PI * 0.5)
	elif dir != Vector2.ZERO:
		# 前方探墙，避免卡在墙角
		var q := PhysicsRayQueryParameters2D.create(global_position, global_position + dir * (radius + 34.0), 1)
		q.exclude = [get_rid()]
		var hit := get_world_2d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			_avoid_t = 0.45
			_avoid_sign = 1.0 if randf() > 0.5 else -1.0
			dir = dir.rotated(_avoid_sign * PI * 0.5)

	var sep := _separation()
	var move_dir := (dir + sep * 0.8).normalized() if dir != Vector2.ZERO else sep
	if dist > stop and move_dir != Vector2.ZERO:
		velocity = move_dir * speed
	else:
		velocity = sep * speed * 0.6

	if dist < attack_reach and _atk_t <= 0.0 and ztype != "ranged":
		_attack()
		velocity = Vector2.ZERO

func _wander_around(delta: float) -> void:
	_wander_t -= delta
	if _wander_t <= 0.0:
		_wander_t = randf_range(2.5, 5.5)
		_wander = global_position + Vector2(randf_range(-130, 130), randf_range(-110, 110))
	var to := _wander - global_position
	if to.length() > 20.0:
		velocity = to.normalized() * speed * 0.28
	else:
		velocity = Vector2.ZERO

func _separation() -> Vector2:
	var push := Vector2.ZERO
	for z in raid.nearby_zombies(global_position, radius):
		if z == self or not is_instance_valid(z) or z.dead:
			continue
		var d: Vector2 = global_position - z.global_position
		var min_d: float = radius + z.radius + 6.0
		var distance_squared := d.length_squared()
		if distance_squared < min_d * min_d and distance_squared > 0.0001:
			var distance := sqrt(distance_squared)
			push += (d / distance) * (1.0 - distance / min_d)
	return push

func _update_look(to: Vector2) -> void:
	if _sprite == null:
		return
	_sprite.flip_h = to.x < 0.0
	var bob := sin(_t * 7.0 + float(get_instance_id() % 10)) * (2.2 if ztype != "runner" else 1.2)
	_sprite.position = Vector2(0, -h * 0.5 + bob + _lunge * 6.0)
	_sprite.rotation = clampf(to.y * 0.0005, -0.05, 0.05) + _lunge * 0.10
	# 移动时加速播放，站立/游荡时保留轻微动作。
	var spd := velocity.length()
	if spd < 8.0:
		_sprite.speed_scale = 0.35
	else:
		_sprite.speed_scale = clampf(spd / maxf(1.0, speed), 0.7, 1.7)
	if _flash > 0.0:
		_sprite.modulate = Color(1.0, 0.72, 0.66)
	else:
		_sprite.modulate = _base_mod

func _attack() -> void:
	_atk_t = attack_cd
	_lunge = 1.0
	Sfx.play_at("enemy_impact", global_position, -5.0, 1.0)
	if target and target.alive:
		var landed: bool = target.take_damage(dmg, global_position, "zombie")
		if landed:
			var away := (global_position - target.global_position).normalized()
			if away == Vector2.ZERO:
				away = target.aim
			var recoil_power := CONTACT_RECOIL * (0.55 if is_boss else 1.0)
			if _knock.dot(away) < recoil_power:
				apply_knock(away, recoil_power)
				_contact_recoil_t = 0.14
		if knock_power > 100.0:
			raid.shake(6.0)

func _shoot_acid(dir: Vector2) -> void:
	_atk_t = attack_cd
	Sfx.play_at("enemy_shot_spit", global_position, -4.0, 1.0)
	raid.spawn_acid(global_position + Vector2(0, -h * 0.55), dir, dmg)
	_lunge = 0.6

func _maybe_groan() -> void:
	if _groan_t > 0.0:
		return
	_groan_t = randf_range(2.0, 5.0)
	if randf() < 0.45 and global_position.distance_to(raid.player.global_position) < 900.0:
		Sfx.play_at("zombie_groan", global_position, -12.0, randf_range(0.85, 1.1))

func apply_knock(dir: Vector2, power: float) -> void:
	if dead:
		return
	_knock = dir.normalized() * power

func apply_stagger(duration: float, dir: Vector2 = Vector2.ZERO) -> void:
	if dead or duration <= 0.0:
		return
	if is_boss:
		duration *= 0.35
	stun_t = maxf(stun_t, duration)
	_knock = dir.normalized() * 80.0 if dir != Vector2.ZERO else Vector2.ZERO

func alert(pos: Vector2) -> void:
	if dead:
		return
	_alert_t = 6.5
	state = "chase"
	_wander = pos
	_maybe_groan()

func _los() -> bool:
	if not is_instance_valid(target):
		return false
	var q := PhysicsRayQueryParameters2D.create(global_position + Vector2(0, -h * 0.4), target.global_position + Vector2(0, -40), 1)
	q.exclude = [get_rid()]
	return get_world_2d().direct_space_state.intersect_ray(q).is_empty()

func take_damage(amount: int, dir: Vector2 = Vector2.ZERO, crit: bool = false, part: String = "body", gun: bool = false) -> void:
	if dead:
		return
	var headshot := part == "head"
	if headshot:
		amount = int(round(float(amount) * (1.55 if is_boss else 2.0)))
		crit = true
	if gun and gun_resist > 0.0:
		amount = maxi(1, int(round(float(amount) * (1.0 - gun_resist))))
	hp -= amount
	_flash = 0.18 if headshot else 0.14
	queue_redraw()
	raid.fx.damage_number(global_position, amount, crit)
	raid.fx.blood(global_position, dir, headshot)
	if dir != Vector2.ZERO:
		_knock = dir.normalized() * minf(knock_power, 140.0)
	alert(raid.player.global_position)
	if hp <= 0:
		die()
	else:
		if randf() < 0.35:
			Sfx.play_at("enemy_impact", global_position, -9.0, randf_range(0.9, 1.1))
		if is_boss and raid.hud:
			raid.hud.set_boss(data.get("name", "BOSS"), maxf(0.0, float(hp) / float(max_hp)), true)

func die() -> void:
	if dead:
		return
	dead = true
	state = "dead"
	if raid and raid.get("zombies") != null:
		raid.zombies.erase(self)
	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 0
	if _hurt:
		_hurt.collision_layer = 0
		_hurt.monitoring = false
	if _head:
		_head.collision_layer = 0
		_head.monitoring = false
	remove_from_group("zombie")
	# 死亡后立即冻结行走帧，否则精灵仍会循环播放跑动动作。
	if _sprite:
		_sprite.stop()
		_sprite.speed_scale = 0.0
	raid.fx.blood(global_position, Vector2.ZERO, true)
	Sfx.play_at("enemy_die", global_position, -4.0, randf_range(0.85, 1.1))
	if _name_label:
		_name_label.visible = false
	queue_redraw()

	if explode_dmg > 0 and not _exploded:
		raid.explode(global_position, explode_radius, explode_dmg)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_sprite, "rotation", (0.9 if randf() > 0.5 else -0.9), 0.5)
	tw.tween_property(_sprite, "position:y", -h * 0.5 + h * 0.22, 0.5)
	tw.tween_property(_sprite, "modulate", Color(0.30, 0.26, 0.24, 0.9), 0.6)
	tw.tween_property(_shadow, "modulate:a", 0.15, 0.6)
	tw.chain().tween_interval(5.0)
	tw.chain().tween_property(_sprite, "modulate:a", 0.0, 2.0)
	tw.chain().tween_callback(queue_free)

	raid.on_zombie_killed(self, type_id)

func _detonate() -> void:
	if dead or _exploded:
		return
	_exploded = true
	raid.explode(global_position, explode_radius, explode_dmg)
	die()

func _draw() -> void:
	if dead or hp >= max_hp:
		return
	var w := 54.0 if not is_boss else 90.0
	var y := -h - 16.0 if not is_boss else -h - 24.0
	draw_rect(Rect2(-w * 0.5, y, w, 5), Color(0, 0, 0, 0.65))
	draw_rect(Rect2(-w * 0.5, y, w * clampf(float(hp) / float(max_hp), 0.0, 1.0), 5), Color(0.78, 0.24, 0.17))
	draw_rect(Rect2(-w * 0.5, y, w, 5), Color(0, 0, 0, 0.6), false, 1.0)
