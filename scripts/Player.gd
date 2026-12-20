extends CharacterBody2D

signal melee_hit(enemy: Node)
## 俯视角玩家：移动、射击、换弹、近战、补给、受伤与死亡。

var raid: Node
var inventory: InventoryModel
var weapon: Dictionary = {}
var secondary_weapon: Dictionary = {}
var melee_weapon: Dictionary = {}
var armor_item: Dictionary = {}
var buffs: Dictionary = {"dmg": 0.0, "spread": 0.0, "reload": 0.0, "recoil": 0.0, "mag": 0.0, "armor": 0, "range": 0.0, "pierce": 0.0}

var hp := 100
var max_hp := 100
var armor := 0
var max_armor := 0
var stamina := 100.0
var max_stamina := 100.0
var base_speed := 140.0
# 重量系统：出击背包 + 已装备的重量，超过上限进入超重（大幅减速、加速迟缓）。
var carry_weight := 0.0
var max_carry := 55.0
var max_carry_eff := 55.0
var _mags_bonus_applied := 0   # 备用弹匣 buff 已计入的数量（防重复叠加）   # 上限 = 55.00 + 探索等级 + 配件 carry
var load_ratio := 0.0
var _vel_smooth := Vector2.ZERO
var _stamina_regen_mul := 1.0
var _mastery: Dictionary = {}       # 当前枪械 class 的熟练度加成
var _mastery_melee: Dictionary = {}  # 近战熟练度加成
var weapon_exp_seen: Dictionary = {}  # 本局已提示过的熟练度等级
var alive := true
var aim := Vector2.RIGHT
var touch_aim_point := Vector2.INF
var _touch_aim_move_direction := Vector2.ZERO
var ammo := 0
var mag_size := 8
var mags_left := 0
var mags_infinite := false
var reloading := false
var reload_left := 0.0
var reload_total := 1.0
var fire_cd := 0.0
var heat := 0.0
var invuln := 0.0
var sprinting := false
var aiming := false
var boost_time := 0.0
var boost_mul := 1.0
var speed_mul := 1.0
var noise_mul := 1.0
var heal_bonus := 0.0
var _armor_frac := 1.0

var _h := 128.0
var _sprite: Sprite2D
var _shadow: Sprite2D
var _gun: Sprite2D
var _muzzle_flash: Sprite2D
var _cone: PointLight2D
var _glow: PointLight2D
var _flash_light: PointLight2D
var _time := 0.0
var _bob := 0.0
var _melee_cd := 0.0
var _noise_t := 0.0
var _dust_t := 0.0
var _muzzle_t := 0.0
var _stamina_delay := 0.0
var _gun_len := 80.0
var _mags_state: Dictionary = {}
var _ammo_state: Dictionary = {}   # 各武器当前弹匣内的弹药（换枪不刷新）
var _switch_cursor := 0
var _dry_t := 0.0
var _slash_t := 0.0
var _slash_range := 94.0
var _slash_arc := 82.0
var _slash_flip := false
var _auto_heal_cd := 0.0
var _healing := false
var _heal_left := 0.0
var _heal_rate := 0.0
var _heal_accum := 0.0
var _heal_sprite: Sprite2D

# 爆炸物蓄力：任意快捷槽绑定投掷物后，按住对应键蓄力，松开投掷。
const THROW_CHARGE_TIME := 1.05
const THROW_MIN_DIST := 150.0
const THROW_MAX_DIST := 650.0
var throw_charging := false
var throw_charge := 0.0
var _throw_id := ""
var _throw_slot := 3
var _throw_action := "quick_3"
var _throw_key := "3"

func setup(p_raid: Node, p_weapon: Dictionary, p_melee: Dictionary, p_inventory: InventoryModel, p_secondary: Dictionary = {}, p_armor: Dictionary = {}) -> void:
	raid = p_raid
	# 把 item["weapon"] 里的战斗数值摊平到 weapon，方便后面直接读。
	weapon = _flatten(p_weapon, "weapon")
	secondary_weapon = {}
	if not p_secondary.is_empty() and str(p_secondary.get("id", "")) != str(weapon.get("id", "")):
		secondary_weapon = _flatten(p_secondary, "weapon")
	# 出战时把营地装备的护甲穿到身上：否则 armor_item 为空，
	# 护甲的全部特殊词条（抗性/移速/治疗/暴击等）失效，撤离还会把 armor_id 清空导致护甲丢失。
	armor_item = _flatten(p_armor, "armor")
	melee_weapon = _flatten(p_melee, "melee")
	inventory = p_inventory
	mags_infinite = int(weapon.get("mags", -1)) < 0
	mags_left = 0 if mags_infinite else int(weapon.get("mags", 3))
	_mags_state[str(weapon.get("id", ""))] = mags_left
	if not secondary_weapon.is_empty():
		var sid := str(secondary_weapon.get("id", ""))
		_mags_state[sid] = 0 if int(secondary_weapon.get("mags", -1)) < 0 else int(secondary_weapon.get("mags", 3))
	base_speed = 140.0
	collision_layer = 2
	collision_mask = 1 | 4
	var cs := CollisionShape2D.new()
	var sh := CircleShape2D.new()
	sh.radius = 15.0
	cs.shape = sh
	add_child(cs)
	_build_visuals()
	apply_inventory()
	ammo = mag_size
	hp = max_hp
	armor = max_armor

func _flatten(item_data: Dictionary, key: String) -> Dictionary:
	var out: Dictionary = item_data.duplicate(true)
	var stats = item_data.get(key, null)
	if typeof(stats) == TYPE_DICTIONARY:
		for k in stats.keys():
			out[k] = stats[k]
	return out

var _gun_tex_cache: Dictionary = {}

func _gun_texture(icon_name: String) -> Texture2D:
	if _gun_tex_cache.has(icon_name):
		return _gun_tex_cache[icon_name]
	var raw := UI.icon(icon_name)
	if raw == null:
		_gun_tex_cache[icon_name] = null
		return null
	var out: Texture2D = raw
	var img := raw.get_image()
	if img != null:
		var used := img.get_used_rect()
		if used.size.x > 0 and used.size.y > 0 and used.size != img.get_size():
			var at := AtlasTexture.new()
			at.atlas = raw
			at.region = Rect2(used)
			out = at
	_gun_tex_cache[icon_name] = out
	return out

func _build_visuals() -> void:
	_shadow = Sprite2D.new()
	_shadow.texture = UI.tex("res://assets/art/light/shadow.png")
	_shadow.scale = Vector2(0.85, 0.85)
	_shadow.modulate = Color(0, 0, 0, 0.55)
	_shadow.z_index = -2
	add_child(_shadow)

	var tex := UI.tex("res://assets/art/char/player.png")
	_sprite = Sprite2D.new()
	_sprite.texture = tex
	if tex:
		var s := _h / float(tex.get_height())
		_sprite.scale = Vector2.ONE * s
	_sprite.position = Vector2(0, -_h * 0.5)
	_sprite.z_index = 1
	add_child(_sprite)

	_gun = Sprite2D.new()
	_gun.z_index = 2
	_gun.modulate = Color(0.82, 0.82, 0.80)
	add_child(_gun)
	_apply_gun_visual()

	_heal_sprite = Sprite2D.new()
	_heal_sprite.z_index = 3
	_heal_sprite.visible = false
	add_child(_heal_sprite)

	_muzzle_flash = Sprite2D.new()
	_muzzle_flash.texture = UI.tex("res://assets/art/fx/fx_gun.png")
	_muzzle_flash.hframes = 5
	_muzzle_flash.scale = Vector2.ONE * clampf(float(weapon.get("gun_w", 70.0)) / 300.0, 0.10, 0.34)
	_muzzle_flash.z_index = 3
	_muzzle_flash.visible = false
	add_child(_muzzle_flash)

	_cone = PointLight2D.new()
	_cone.texture = UI.tex("res://assets/art/light/cone.png")
	_cone.color = Color(0.86, 0.94, 1.0)
	_cone.energy = 1.55
	_cone.texture_scale = 1.5
	_cone.position = Vector2(0, -56)
	add_child(_cone)

	_glow = PointLight2D.new()
	_glow.texture = UI.tex("res://assets/art/light/radial.png")
	_glow.color = Color(0.50, 0.64, 0.92)
	_glow.energy = 0.30
	_glow.texture_scale = 1.45
	_glow.position = Vector2(0, -40)
	add_child(_glow)

	_flash_light = PointLight2D.new()
	_flash_light.texture = UI.tex("res://assets/art/light/radial.png")
	_flash_light.color = Color(1.0, 0.82, 0.5)
	_flash_light.energy = 0.0
	_flash_light.texture_scale = 1.3
	_flash_light.position = Vector2(0, -50)
	add_child(_flash_light)

func apply_inventory() -> void:
	if inventory == null:
		return
	# 只有中间 4x3 配件槽里的配件生效；背包里的配件需要拖进槽位。
	var nb: Dictionary
	if raid and raid.get("attachment_model") != null:
		nb = raid.attachment_model.buffs()
	else:
		nb = inventory.buffs()
	buffs = nb
	# RPG 双体系：武器熟练度按当前枪械 class 取加成；探索等级取负重/体力加成。
	var training: bool = raid.training_mode
	_mastery = {} if training else Game.mastery_bonuses(str(weapon.get("class", "pistol")))
	_mastery_melee = {} if training else Game.mastery_bonuses("melee")
	var explorer := {} if training else Game.explore_bonuses()
	var armor_speed := float(armor_item.get("speed_mul", 1.0)) if not armor_item.is_empty() else 1.0
	speed_mul = clampf(armor_speed * (1.0 + float(buffs.get("speed", 0.0))), 0.52, 1.30)
	# 配件 noise_mul 词条（声波警报器/救援灯等）按直接乘数语义（0.85 = 噪音×0.85），与护甲噪音相乘。
	noise_mul = clampf((float(armor_item.get("noise_mul", 1.0)) if not armor_item.is_empty() else 1.0) * clampf(float(buffs.get("noise_mul", 1.0)), 0.3, 1.5), 0.35, 1.0)
	heal_bonus = maxf(0.0, float(armor_item.get("heal_bonus", 0.0)) if not armor_item.is_empty() else 0.0) + float(buffs.get("heal", 0.0))
	max_hp = 100
	# 体力：配件 stamina 词条 + 探索等级 stamina_max；回复受探索 stamina_regen 加成。
	max_stamina = (100.0 + float(explorer.get("stamina_max", 0.0))) * (1.0 + float(buffs.get("stam", 0.0)))
	_stamina_regen_mul = 1.0 + 0.08 * float(buffs.get("stam", 0.0)) + float(explorer.get("stamina_regen", 0.0))
	var base_armor := int(armor_item.get("armor", 0)) if training or not armor_item.is_empty() else Game.armor_value()
	var new_max := base_armor + int(buffs.get("armor", 0))
	var old_max := max_armor
	if old_max > 0:
		_armor_frac = clampf(float(armor) / float(old_max), 0.0, 1.0)
	max_armor = new_max
	if max_armor > 0:
		# 保留穿甲前的剩余比例，脱下再穿不会免费修满。
		armor = clampi(int(round(float(max_armor) * _armor_frac)), 0, max_armor)
	else:
		armor = 0
	var new_mag := maxi(1, int(round(float(weapon.get("mag", 8)) * (1.0 + weapon_buff("mag") + float(_mastery.get("mag", 0.0))))))
	if new_mag != mag_size:
		var was_full := ammo >= mag_size
		mag_size = new_mag
		if was_full:
			ammo = mag_size
		ammo = mini(ammo, mag_size)
	# 备用弹匣 buff（备用弹匣组/弹匣盒）：按词条变化增减，装备切换自动重算。
	var mags_bonus := int(round(buffs.get("mags", 0.0)))
	if mags_bonus != _mags_bonus_applied and not mags_infinite:
		var mdiff := mags_bonus - _mags_bonus_applied
		mags_left = clampi(mags_left + mdiff, 0, 99)
		for mk in _mags_state.keys():
			_mags_state[mk] = clampi(int(_mags_state[mk]) + mdiff, 0, 99)
	_mags_bonus_applied = mags_bonus
	_recompute_weight()

## 负重：出击背包全部物品（含堆叠数量）；上限受探索等级 carry 加成。
func _recompute_weight() -> void:
	var w := 0.0
	if inventory != null:
		for it in inventory.items:
			w += Game.weight_of(str(it.get("id", ""))) * maxf(1.0, float(it.get("count", 1)))
	# 装备栏里的武器/近战/护甲不计入负重；配件槽也不在背包数组中。
	carry_weight = w
	var explore_carry := 0.0 if raid.training_mode else float(Game.explore_bonuses().get("carry", 0.0))
	max_carry_eff = max_carry + explore_carry + float(buffs.get("carry", 0.0))
	load_ratio = carry_weight / maxf(1.0, max_carry_eff)

func _physics_process(delta: float) -> void:
	if not alive:
		return
	_time += delta
	invuln = maxf(0.0, invuln - delta)
	if fire_cd > 0.0:
		fire_cd -= delta
	_melee_cd = maxf(0.0, _melee_cd - delta)
	_auto_heal_cd = maxf(0.0, _auto_heal_cd - delta)
	if _healing:
		var step := minf(_heal_left, _heal_rate * delta)
		_heal_left = maxf(0.0, _heal_left - step)
		_heal_accum += step
		var whole := int(_heal_accum)
		if whole > 0:
			hp = mini(max_hp, hp + whole)
			_heal_accum -= float(whole)
		if _heal_left <= 0.0 or hp >= max_hp:
			_healing = false
	if _auto_heal_cd <= 0.0 and hp <= int(max_hp * 0.2):
		for i in inventory.items.size():
			var aid := str(inventory.items[i].get("id", ""))
			var ad := Game.item(aid)
			var au = ad.get("use", null)
			if typeof(au) == TYPE_DICTIONARY and au.has("auto_low") and hp <= int(max_hp * float(au["auto_low"])):
				_auto_heal_cd = 0.4
				use_slot(i)
				break
	if _slash_t > 0.0:
		_slash_t = maxf(0.0, _slash_t - delta)
		queue_redraw()
	_dry_t = maxf(0.0, _dry_t - delta)
	boost_time = maxf(0.0, boost_time - delta)
	if boost_time <= 0.0:
		boost_mul = 1.0
	if reloading:
		fire_cd = maxf(0.0, fire_cd)
	update_reload(delta)

	var touch_controls = raid.get("touch_controls")
	var touch := is_instance_valid(touch_controls)

	var input := Vector2(
		Input.get_axis("move_left", "move_right"),
		Input.get_axis("move_up", "move_down")
	)
	if input.length() > 1.0:
		input = input.normalized()

	var want_sprint := Input.is_action_pressed("sprint") and input.length() > 0.1 and stamina > 2.0
	sprinting = want_sprint
	var wants_ads: bool = touch_controls.ads_enabled if touch else Input.is_action_pressed("aim")
	aiming = wants_ads and not sprinting
	# 重量：60% 负重起逐渐减速；超重大幅减速，且加/减速迟缓（惯性）。
	var overweight := load_ratio > 1.0
	var weight_speed := clampf(1.0 - maxf(0.0, load_ratio - 0.6) * 0.55, 0.5, 1.0)
	if overweight:
		weight_speed *= 0.65
	var spd := base_speed * boost_mul * speed_mul * weight_speed * (1.55 if sprinting else 1.0) * (0.42 if aiming else 1.0)
	if overweight:
		# 超重：速度与转向都变得迟缓，用低加速度逼近目标速度。
		_vel_smooth = _vel_smooth.lerp(input * spd, 1.0 - exp(-2.2 * delta))
		velocity = _vel_smooth
	else:
		_vel_smooth = input * spd
		velocity = input * spd
	move_and_slide()
	global_position.x = clampf(global_position.x, 40.0, MapData.W - 40.0)
	global_position.y = clampf(global_position.y, 40.0, MapData.H - 40.0)
	if touch:
		_update_touch_aim(touch_controls, input)
	elif not Game.is_touch():
		var to_cursor := get_global_mouse_position() - shot_origin()
		if not to_cursor.is_zero_approx():
			aim = to_cursor.normalized()

	if sprinting:
		# 高负重显著增加冲刺体力消耗（50% 负重起，线性上升）。
		stamina -= 24.0 * (1.0 + maxf(0.0, load_ratio - 0.5) * 1.6) * delta
		_stamina_delay = 0.8
		_noise_t -= delta
		if _noise_t <= 0.0:
			_noise_t = 0.55
			raid.emit_noise(global_position, 260.0 * noise_mul)
		_dust_t -= delta
		if _dust_t <= 0.0:
			_dust_t = 0.16
			raid.fx.dust(global_position + Vector2(randf_range(-8, 8), 0), 1)
	else:
		_stamina_delay = maxf(0.0, _stamina_delay - delta)
		if _stamina_delay <= 0.0:
			stamina += 18.0 * _stamina_regen_mul * (0.6 if overweight else 1.0) * delta
	stamina = clampf(stamina, 0.0, max_stamina)

	var desktop_fire := not touch and not Game.is_touch() and Input.is_action_pressed("fire")
	var continuous_fire: bool = touch_controls.fire_active if touch else desktop_fire and bool(weapon.get("auto", false))
	if continuous_fire:
		while try_fire():
			pass
	elif desktop_fire and Input.is_action_just_pressed("fire"):
		fire_cd = maxf(0.0, fire_cd)
		try_fire()
	fire_cd = maxf(0.0, fire_cd)
	if Input.is_action_just_pressed("reload"):
		start_reload()
	if Input.is_action_just_pressed("melee") or (is_instance_valid(touch_controls) and touch_controls.consume_melee_press(_melee_cd <= 0.0)):
		melee()
	if Input.is_action_just_pressed("use_item"):
		_handle_quick_key(1, "use_item")
	if Input.is_action_just_pressed("quick_1"):
		_handle_quick_key(1, "quick_1")
	if Input.is_action_just_pressed("quick_2"):
		_handle_quick_key(2, "quick_2")
	if Input.is_action_just_pressed("quick_3"):
		_handle_quick_key(3, "quick_3")
	if throw_charging:
		throw_charge = minf(1.0, throw_charge + delta / THROW_CHARGE_TIME)
		if raid.hud:
			raid.hud.set_throw_charge(throw_charge, throw_distance(), _throw_key)
		queue_redraw()
		if not Input.is_action_pressed(_throw_action):
			release_throw()
	if Input.is_action_just_pressed("switch_weapon"):
		switch_weapon()

	heat = maxf(0.0, heat - delta * 2.2)
	_update_visuals(delta)

func _update_visuals(delta: float) -> void:
	var moving := velocity.length() > 10.0
	if moving:
		_bob += delta * (15.0 if sprinting else 10.0)
	else:
		_bob = lerpf(_bob, 0.0, delta * 6.0)
	var bob_y := sin(_bob) * (3.0 if sprinting else 2.0)
	_sprite.position.y = -_h * 0.5 + bob_y
	# 角色原画朝左；瞄准右方时才水平镜像，避免和枪口方向相反。
	_sprite.flip_h = aim.x > 0.04
	_sprite.rotation = clampf(aim.y * 0.05, -0.07, 0.07)
	if invuln > 0.0 and int(invuln * 30.0) % 2 == 0:
		_sprite.modulate = Color(1.3, 0.55, 0.5)
	else:
		_sprite.modulate = Color(1.16, 1.14, 1.10)
	_shadow.scale = Vector2(0.9 if sprinting else 0.8, 0.8)

	var chest := Vector2(0, -_h * 0.55)
	var gun_pos := chest + aim * (25.0 if aiming else 20.0)
	_gun.position = gun_pos
	_gun.visible = not _healing and not weapon.is_empty()
	var gun_rot := float(weapon.get("gun_rot", 0.0))
	_gun.rotation = aim.angle() + gun_rot
	# 图标本身有左右朝向：左向图先水平镜像，再按瞄准方向做上下翻转，保证枪口始终朝准星。
	_gun.flip_h = bool(weapon.get("face_left", false))
	_gun.flip_v = aim.x < 0 and absf(gun_rot) < PI * 0.25
	if _heal_sprite:
		_heal_sprite.visible = _healing
		if _healing:
			_heal_sprite.position = Vector2(0, -_h * 0.58 + sin(_time * 12.0) * 6.0)
			_heal_sprite.rotation = 0.0
	_muzzle_flash.position = gun_pos + aim * (_gun_len * 0.52)
	_muzzle_flash.rotation = aim.angle()
	_cone.rotation = aim.angle()
	_cone.position = Vector2(0, -_h * 0.55)
	_glow.position = Vector2(0, -_h * 0.45)

	_muzzle_t -= delta
	if _muzzle_t <= 0.0:
		_muzzle_flash.visible = false
	if _flash_light.energy > 0.0:
		_flash_light.energy = maxf(0.0, _flash_light.energy - delta * 18.0)

func shot_origin() -> Vector2:
	return global_position + Vector2(0, -_h * 0.45)

func _update_touch_aim(controls: Node, movement: Vector2) -> void:
	var tapped: Vector2 = controls.take_look_target()
	var walking := movement.normalized() if movement.length_squared() > 0.04 else Vector2.ZERO
	if controls.aim_active:
		touch_aim_point = Vector2.INF
		aim = controls.aim_dir
		return
	if tapped.is_finite() and tapped.distance_squared_to(shot_origin()) > 100.0:
		touch_aim_point = tapped
		_touch_aim_move_direction = walking
	elif walking != Vector2.ZERO and walking.dot(_touch_aim_move_direction) < 0.985:
		touch_aim_point = Vector2.INF
	if walking == Vector2.ZERO:
		_touch_aim_move_direction = Vector2.ZERO
	if touch_aim_point.is_finite():
		var to_point := touch_aim_point - shot_origin()
		if to_point.length_squared() > 100.0:
			aim = to_point.normalized()
			return
		touch_aim_point = Vector2.INF
	if walking != Vector2.ZERO:
		aim = walking

func try_fire() -> bool:
	if weapon.is_empty() or reloading or fire_cd > Game.FIRE_TIME_EPS or not alive:
		return false
	_cancel_heal()
	if ammo <= 0:
		if mags_infinite or mags_left > 0:
			start_reload()
		else:
			fire_cd = 0.25
			if _dry_t <= 0.0:
				_dry_t = 1.0
				raid.hud.log("没有备用弹匣了。", "warn")
				Sfx.ui("error")
		return false
	var rpm := maxf(30.0, float(weapon.get("rpm", 300)) * (1.0 + weapon_buff("rpm") + float(_mastery.get("rpm", 0.0))))
	fire_cd += 60.0 / rpm
	ammo -= 1

	var pellets := maxi(1, int(weapon.get("pellets", 1)))
	var spread := deg_to_rad(current_spread_deg())

	var base_dmg := float(weapon.get("dmg", 20)) * (1.0 + weapon_buff("dmg") + float(_mastery.get("dmg", 0.0)))
	var hit_any := false
	for i in pellets:
		var crit_chance := clampf(float(weapon.get("crit", 0.1)) + float(armor_item.get("crit_bonus", 0.0)) + float(buffs.get("crit", 0.0)) + float(_mastery.get("crit", 0.0)), 0.0, 1.0)
		var crit := randf() < crit_chance
		var a := aim.angle() + randf_range(-spread, spread)
		raid.note_pellet(a - aim.angle())
		var dir := Vector2.RIGHT.rotated(a)
		if _fire_ray(base_dmg * (1.35 if crit else 1.0), dir, crit, _roll_pierce()):
			hit_any = true
	# 武器熟练度：每次扣扳机（一次射击）最多 +1 命中经验；多弹丸不叠加，preview 不计。
	if hit_any and not raid.preview:
		var lv := Game.add_weapon_exp(str(weapon.get("class", "pistol")), 1.0)
		if lv > 0 and float(weapon_exp_seen.get(str(weapon.get("class", "pistol")), 0.0)) < float(lv):
			weapon_exp_seen[str(weapon.get("class", "pistol"))] = float(lv)
			raid.hud.log("%s熟练度提升至 Lv%d：%s" % [str(weapon.get("name", "")), lv, str(Game.WPERK_TEXT.get(str(weapon.get("class", "pistol")), {}).get(lv, ""))], "good")

	heat = minf(1.3, heat + float(weapon.get("recoil", 1.0)) * (1.0 + weapon_buff("recoil") + float(_mastery.get("recoil", 0.0))) * 0.095)
	raid.shake(float(weapon.get("recoil", 1.0)) * 1.1)
	Sfx.play(str(weapon.get("sound", "gun_handgun")), -3.0, 1.0, 0.05)
	raid.emit_noise(global_position, float(weapon.get("noise", 800)))
	_muzzle_t = 0.055
	_muzzle_flash.visible = true
	_muzzle_flash.frame = randi() % 5
	_flash_light.energy = 1.4
	_gun.position += -aim * 3.0
	raid.fx.dust(_muzzle_flash.global_position, 2)

	if ammo <= 0:
		start_reload()
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

func _fire_ray(dmg: float, dir: Vector2, crit: bool, pierce: int) -> bool:
	var space := get_world_2d().direct_space_state
	var origin := shot_origin()
	var from := origin
	var range_max := weapon_range()
	var exclude: Array = [get_rid()]
	var range_end := origin + dir * range_max
	var end := range_end
	var optimal_range := minf(range_max, Game.opt_range_of(weapon))
	var hits := 0
	var head_hit := false
	var max_hits := maxi(1, pierce)
	for i in max_hits:
		var q := PhysicsRayQueryParameters2D.create(from, range_end, 1 | 8)
		q.exclude = exclude
		q.collide_with_areas = true
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			end = range_end
			break
		var raw = hit.get("collider")
		var col = raw
		var part := "body"
		if raw is Area2D:
			part = str(raw.get_meta("hit_part", "body"))
			col = raw.get_parent()
		end = hit.get("position", end)
		if col and col != self and col.has_method("take_damage"):
			var actual_dmg := dmg
			# 优势射程：范围内全额，超出线性衰减到 45%。
			var hit_dist := origin.distance_to(end)
			if hit_dist > optimal_range:
				var t := clampf((hit_dist - optimal_range) / maxf(0.001, range_max - optimal_range), 0.0, 1.0)
				actual_dmg = int(round(float(actual_dmg) * (1.0 - 0.55 * t)))
			if part == "head":
				actual_dmg *= float(weapon.get("headshot_mult", 1.0)) + float(_mastery.get("headshot", 0.0))
			col.take_damage(int(round(actual_dmg)), dir, crit, part, true)
			if part == "head":
				head_hit = true
			if float(weapon.get("knock", 0.0)) > 0.0 and col.has_method("apply_knock"):
				col.apply_knock(dir, float(weapon.get("knock", 0.0)))
			if float(weapon.get("stagger_time", 0.0)) > 0.0 and col.has_method("apply_stagger"):
				col.apply_stagger(float(weapon.get("stagger_time", 0.0)), dir)
			raid.fx.impact(end, dir, true)
			hits += 1
			# 同一只丧尸的躯干/头部是两个 Area2D，必须把两个都排除，
			# 否则穿透子弹会在同一目标上二次结算。
			exclude.append(raw.get_rid())
			for child in col.get_children():
				if child is Area2D:
					exclude.append(child.get_rid())
			if col is CollisionObject2D:
				exclude.append(col.get_rid())
			if hits >= max_hits:
				break
			from = (end as Vector2) + dir * 0.01
			if (range_end - from).dot(dir) <= 0.0:
				break
		else:
			raid.fx.impact(end, dir, false)
			break
	# 榴弹类武器（weapon.explosive 字段）：弹着点即爆。
	var wex = weapon.get("explosive", null)
	if typeof(wex) == TYPE_DICTIONARY and not wex.is_empty() and not raid.preview:
		raid.explode(end, float(wex.get("radius", 150.0)), int(wex.get("dmg", 80)))

	raid.fx.tracer(origin, end, Color(1.0, 0.8, 0.42, 0.9), 2.0)
	if hits > 0:
		raid.hud.hitmarker(crit or head_hit, head_hit)
	return hits > 0

func start_reload() -> void:
	if weapon.is_empty() or reloading or not alive:
		return
	_cancel_heal()
	if ammo >= mag_size:
		return
	if not mags_infinite and mags_left <= 0:
		raid.hud.log("没有备用弹匣了。", "warn")
		Sfx.ui("error")
		return
	reloading = true
	reload_total = maxf(0.35, float(weapon.get("reload", 1.5)) * (1.0 + weapon_buff("reload") + float(_mastery.get("reload", 0.0))))
	reload_left = reload_total
	# 换弹掉落特效：按枪种弹出对应弹匣/子弹
	if raid and raid.fx:
		raid.fx.reload_casings(global_position + Vector2(0, -30), raid.fx.ammo_variant_for(weapon), reload_total)
	Sfx.play("reload_start", -5.0, 1.0, 0.04)
	if raid.hud:
		raid.hud.refresh_weapon()

func update_reload(delta: float) -> void:
	if not reloading:
		return
	reload_left -= delta
	if reload_left <= 0.0:
		reloading = false
		ammo = mag_size
		if not mags_infinite:
			mags_left = maxi(0, mags_left - 1)
			_mags_state[str(weapon.get("id", ""))] = mags_left
		Sfx.play("reload_done", -4.0, 1.0, 0.03)
		if raid.hud:
			raid.hud.refresh_weapon()

func melee() -> void:
	if _melee_cd > 0.0 or not alive or melee_weapon.is_empty():
		return
	_cancel_heal()
	var md := melee_weapon
	var cost := float(md.get("stamina", 8.0))
	if stamina < cost:
		return
	var reach := float(md.get("range", 94.0)) + float(_mastery_melee.get("melee_range", 0.0))
	var fan := float(md.get("arc", 82.0))
	var melee_speed := maxf(0.25, 1.0 + float(buffs.get("melee_speed", 0.0)) + (float(armor_item.get("melee_speed", 0.0)) if not armor_item.is_empty() else 0.0) + float(_mastery_melee.get("melee_speed", 0.0)))
	_melee_cd = maxf(0.08, float(md.get("cd", 0.5)) / melee_speed)
	stamina -= cost * (1.0 + float(_mastery_melee.get("stamina_cost", 0.0)))
	_stamina_delay = 0.9
	_slash_t = 0.20
	_slash_range = reach
	_slash_arc = fan
	_slash_flip = not _slash_flip
	Sfx.play(str(md.get("sound", "melee_blade")), -3.0, 1.0, 0.08)
	raid.emit_noise(global_position, 300.0)
	raid.shake(3.0)
	queue_redraw()
	var hit_any := false
	var half := deg_to_rad(fan * 0.5)
	for z in raid.zombies:
		if not is_instance_valid(z) or z.dead:
			continue
		var to: Vector2 = z.global_position - global_position
		if to.length() <= reach and absf(aim.angle_to(to)) <= half:
			var melee_dmg := 1.0 + float(buffs.get("dmg_melee", 0.0)) + float(armor_item.get("melee_dmg", 0.0) if not armor_item.is_empty() else 0.0) + float(_mastery_melee.get("melee_dmg", 0.0))
			z.take_damage(int(round(float(md.get("dmg", 38)) * melee_dmg)), aim, false)
			if float(md.get("knock", 0.0)) > 0.0 and z.has_method("apply_knock"):
				z.apply_knock(aim, float(md.get("knock", 0.0)) * (1.0 + float(_mastery_melee.get("knock", 0.0))))
			# 近战熟练度：命中攒 melee exp（preview 不计）。
			if not raid.preview:
				Game.add_weapon_exp("melee", 1.0)
			if randf() < float(md.get("stun_chance", 0.0)) and z.has_method("apply_stagger"):
				z.apply_stagger(float(md.get("stun_time", 1.0)), aim)
			melee_hit.emit(z)
			hit_any = true
	if hit_any:
		Sfx.play("melee_hit", -3.0, 1.0, 0.1)
		raid.hud.hitmarker(false)

func _action_key(action: String) -> String:
	if action == "use_item":
		return "Q"
	return action.replace("quick_", "")

func _handle_quick_key(slot: int, action: String) -> void:
	var assigned: String = raid.quick_slot_id(slot)
	if assigned != "":
		var t := str(Game.item(assigned).get("type", ""))
		if t == "explosive":
			start_throw_charge(slot, action)
		else:
			use_quick_slot(slot)
	elif slot == 3:
		start_throw_charge(3, action)
	else:
		use_quick_slot(slot)

func use_quick() -> void:
	_handle_quick_key(1, "use_item")

func use_quick_slot(slot: int) -> void:
	if inventory == null:
		return
	var idx := find_quick_item(slot)
	if idx < 0:
		raid.hud.log("快捷栏 %d 没有可用的对应物品。" % slot, "warn")
		Sfx.ui("error")
		return
	var id := str(inventory.items[idx].get("id", ""))
	if str(Game.item(id).get("type", "")) == "explosive":
		throw_explosive(idx)
	else:
		use_slot(idx)

func find_quick_item(slot: int) -> int:
	if inventory == null:
		return -1
	var assigned: String = raid.quick_slot_id(slot)
	if assigned != "":
		for i in inventory.items.size():
			if str(inventory.items[i].get("id", "")) == assigned:
				return i
		return -1
	# 未手动分配时保留旧的自动匹配。
	for i in inventory.items.size():
		var d := Game.item(str(inventory.items[i].get("id", "")))
		var t := str(d.get("type", ""))
		var u = d.get("use", null)
		if slot == 1 and (t == "med" or (typeof(u) == TYPE_DICTIONARY and u.has("heal"))):
			return i
		if slot == 2 and (t == "stim" or t == "consumable") and not (typeof(u) == TYPE_DICTIONARY and u.has("heal")):
			return i
		if slot == 3 and t == "explosive":
			return i
	return -1

func quick_slot_info(slot: int) -> Dictionary:
	if inventory == null:
		return {"id": "", "count": 0}
	var idx := find_quick_item(slot)
	if idx < 0:
		return {"id": "", "count": 0}
	var id := str(inventory.items[idx].get("id", ""))
	var n := 0
	for it in inventory.items:
		if str(it.get("id", "")) == id:
			n += inventory.count_of(it)
	return {"id": id, "count": n}

func throw_distance() -> float:
	return lerpf(THROW_MIN_DIST, THROW_MAX_DIST, pow(clampf(throw_charge, 0.0, 1.0), 0.85))

func start_throw_charge(slot: int = 3, action: String = "quick_3") -> void:
	if inventory == null or throw_charging:
		return
	var idx := find_quick_item(slot)
	if idx < 0:
		raid.hud.log("快捷栏 %d 没有爆炸物。" % slot, "warn")
		Sfx.ui("error")
		return
	var id := str(inventory.items[idx].get("id", ""))
	var ex: Dictionary = Game.item(id).get("explosive", {})
	if str(ex.get("mode", "throw")) == "claymore":
		# 地雷是布防，不蓄力。
		throw_explosive(idx, 1.0)
		return
	_throw_id = id
	_throw_slot = slot
	_throw_action = action
	_throw_key = _action_key(action)
	throw_charge = 0.0
	throw_charging = true
	queue_redraw()
	if raid.hud:
		raid.hud.set_throw_charge(0.0, THROW_MIN_DIST, _throw_key)
	raid.hud.log("按住 %s 蓄力，松开投掷；蓄力越久落点越远。" % _throw_key, "info")

func release_throw() -> void:
	if not throw_charging:
		return
	var idx := find_quick_item(_throw_slot)
	var charge := throw_charge
	throw_charging = false
	throw_charge = 0.0
	_throw_id = ""
	_throw_slot = 3
	_throw_action = "quick_3"
	_throw_key = "3"
	if raid.hud:
		raid.hud.set_throw_charge(-1.0, 0.0, "3")
	if idx >= 0:
		throw_explosive(idx, charge)

func cancel_throw_charge() -> void:
	throw_charging = false
	throw_charge = 0.0
	_throw_id = ""
	_throw_slot = 3
	_throw_action = "quick_3"
	_throw_key = "3"
	queue_redraw()
	if raid and raid.hud:
		raid.hud.set_throw_charge(-1.0, 0.0, "3")

func _find_inv_index(id: String) -> int:
	if inventory == null or id == "":
		return -1
	for i in inventory.items.size():
		if str(inventory.items[i].get("id", "")) == id:
			return i
	return -1

func throw_explosive(index: int, charge: float = 1.0) -> void:
	_cancel_heal()
	if inventory == null or index < 0 or index >= inventory.items.size():
		return
	var it: Dictionary = inventory.items[index]
	var id := str(it.get("id", ""))
	var d := Game.item(id)
	var ex: Dictionary = d.get("explosive", {})
	var spawn := global_position + Vector2(0, -24)
	if str(ex.get("mode", "throw")) == "claymore":
		spawn = global_position + aim * 42.0
	var e = preload("res://scripts/Explosive.gd").new()
	raid.world.add_child(e)
	e.setup(raid, spawn, aim, d, clampf(charge, 0.0, 1.0))
	inventory.remove_at(index, 1)
	apply_inventory()
	Sfx.play("ui_button_heavy", -4.0, 0.8, 0.05)
	if str(ex.get("mode", "throw")) == "claymore":
		raid.hud.log("布置 %s" % str(d.get("name", id)), "good")
	else:
		raid.hud.log("投出 %s（蓄力 %d%%）" % [str(d.get("name", id)), int(round(clampf(charge, 0.0, 1.0) * 100.0))], "info")
	if raid.hud:
		raid.hud.refresh_weapon()

func equip_weapon(index: int) -> bool:
	if inventory == null or reloading:
		return false
	if index < 0 or index >= inventory.items.size():
		return false
	var candidate: Dictionary = inventory.items[index].duplicate(true)
	var new_id := str(candidate.get("id", ""))
	if str(Game.item(new_id).get("type", "")) != "weapon":
		return false
	var old_id := str(weapon.get("id", ""))
	if new_id == old_id:
		return false
	inventory.remove_at(index)
	if old_id != "" and not inventory.auto_place(old_id):
		inventory.place(new_id, int(candidate.get("x", 0)), int(candidate.get("y", 0)), int(candidate.get("rot", 0)))
		raid.hud.log("背包空间不足，无法换下当前武器。", "warn")
		Sfx.ui("error")
		return false
	_mags_state[old_id] = mags_left
	_ammo_state[old_id] = ammo
	weapon = _flatten(Game.item(new_id), "weapon")
	mags_infinite = int(weapon.get("mags", -1)) < 0
	var default_mags := 0 if mags_infinite else int(weapon.get("mags", 3)) + int(round(buffs.get("mags", 0.0)))
	mags_left = int(_mags_state.get(new_id, default_mags))
	_mags_state[new_id] = mags_left
	reloading = false
	reload_left = 0.0
	fire_cd = 0.2
	apply_inventory()
	ammo = int(_ammo_state.get(new_id, mag_size))
	_apply_gun_visual()
	Sfx.play("reload_done", -3.0, 0.8, 0.04)
	raid.hud.log("装备武器：%s（备用弹匣 %s）" % [str(weapon.get("name", new_id)), "∞" if mags_infinite else str(mags_left)], "good")
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

# 从容器/地面/仓库直接拖进装备槽时使用：不经过背包，只把换下的旧装备放回背包。
func _return_equipment(id: String, return_model: InventoryModel = null) -> bool:
	if id == "":
		return true
	if return_model != null:
		return return_model.auto_place(id)
	return inventory.auto_place(id)

func equip_weapon_id(new_id: String, return_model: InventoryModel = null) -> bool:
	if inventory == null or reloading:
		return false
	if str(Game.item(new_id).get("type", "")) != "weapon":
		return false
	var old_id := str(weapon.get("id", ""))
	if new_id == old_id:
		return false
	if not _return_equipment(old_id, return_model):
		raid.hud.log("背包/容器空间不足，无法换下当前武器。", "warn")
		Sfx.ui("error")
		return false
	_mags_state[old_id] = mags_left
	_ammo_state[old_id] = ammo
	weapon = _flatten(Game.item(new_id), "weapon")
	mags_infinite = int(weapon.get("mags", -1)) < 0
	var default_mags := 0 if mags_infinite else int(weapon.get("mags", 3)) + int(round(buffs.get("mags", 0.0)))
	mags_left = int(_mags_state.get(new_id, default_mags))
	_mags_state[new_id] = mags_left
	reloading = false
	reload_left = 0.0
	fire_cd = 0.2
	apply_inventory()
	ammo = int(_ammo_state.get(new_id, mag_size))
	_apply_gun_visual()
	Sfx.play("reload_done", -3.0, 0.8, 0.04)
	raid.hud.log("装备武器：%s（备用弹匣 %s）" % [str(weapon.get("name", new_id)), "∞" if mags_infinite else str(mags_left)], "good")
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

func equip_secondary_id(new_id: String, return_model: InventoryModel = null) -> bool:
	if inventory == null or str(Game.item(new_id).get("type", "")) != "weapon":
		return false
	if new_id == str(weapon.get("id", "")):
		raid.hud.log("武器 2 不能和主武器重复。", "warn")
		Sfx.ui("error")
		return false
	var old_id := str(secondary_weapon.get("id", ""))
	if new_id == old_id:
		return false
	if old_id != "" and not _return_equipment(old_id, return_model):
		raid.hud.log("背包/容器空间不足，无法换下武器 2。", "warn")
		Sfx.ui("error")
		return false
	secondary_weapon = _flatten(Game.item(new_id), "weapon")
	var sid := str(secondary_weapon.get("id", ""))
	_mags_state[sid] = 0 if int(secondary_weapon.get("mags", -1)) < 0 else int(secondary_weapon.get("mags", 3)) + int(round(buffs.get("mags", 0.0)))
	Sfx.play("reload_done", -3.0, 0.8, 0.04)
	raid.hud.log("武器 2：%s" % str(secondary_weapon.get("name", new_id)), "good")
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

func equip_melee_id(new_id: String, return_model: InventoryModel = null) -> bool:
	if inventory == null or str(Game.item(new_id).get("type", "")) != "melee":
		return false
	var old_id := str(melee_weapon.get("id", ""))
	if new_id == old_id:
		return false
	if old_id != "" and not _return_equipment(old_id, return_model):
		raid.hud.log("背包/容器空间不足，无法换下当前近战武器。", "warn")
		Sfx.ui("error")
		return false
	melee_weapon = _flatten(Game.item(new_id), "melee")
	Sfx.play("reload_done", -3.0, 0.8, 0.04)
	raid.hud.log("装备近战：%s" % str(melee_weapon.get("name", new_id)), "good")
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

func equip_armor_id(new_id: String, return_model: InventoryModel = null) -> bool:
	if inventory == null or str(Game.item(new_id).get("type", "")) != "armor":
		return false
	var old_id := str(armor_item.get("id", ""))
	if new_id == old_id:
		return false
	if old_id != "" and not _return_equipment(old_id, return_model):
		raid.hud.log("背包/容器空间不足，无法换下当前护甲。", "warn")
		Sfx.ui("error")
		return false
	armor_item = Game.item(new_id)
	apply_inventory()
	Sfx.play("reload_done", -3.0, 0.8, 0.04)
	raid.hud.log("装备护甲：%s" % str(armor_item.get("name", new_id)), "good")
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

# 把装备槽里的物品退回背包/右侧时使用；返回被取下的物品数据。
func unequip_slot(slot: String) -> Dictionary:
	match slot:
		"weapon":
			if weapon.is_empty() or str(weapon.get("id", "")) == "":
				return {}
			var old_w := weapon.duplicate(true)
			_mags_state[str(old_w.get("id", ""))] = mags_left
			_ammo_state[str(old_w.get("id", ""))] = ammo
			if secondary_weapon.is_empty():
				weapon = {}
				mags_infinite = true
				mags_left = 0
			else:
				weapon = secondary_weapon
				secondary_weapon = {}
				mags_infinite = int(weapon.get("mags", -1)) < 0
				var dm := 0 if mags_infinite else int(weapon.get("mags", 3)) + int(round(buffs.get("mags", 0.0)))
				mags_left = int(_mags_state.get(str(weapon.get("id", "")), dm))
				_mags_state[str(weapon.get("id", ""))] = mags_left
			reloading = false
			reload_left = 0.0
			fire_cd = 0.2
			apply_inventory()
			ammo = int(_ammo_state.get(str(weapon.get("id", "")), mag_size))
			_apply_gun_visual()
			if raid.hud:
				raid.hud.refresh_weapon()
			return old_w
		"secondary":
			if str(secondary_weapon.get("id", "")) == "":
				return {}
			var old_s := secondary_weapon.duplicate(true)
			secondary_weapon = {}
			if raid.hud:
				raid.hud.refresh_weapon()
			return old_s
		"armor":
			var old_a := armor_item.duplicate(true)
			armor_item = {}
			apply_inventory()
			if raid.hud:
				raid.hud.refresh_weapon()
			return old_a
		"melee":
			if str(melee_weapon.get("id", "")) == "":
				return {}
			var old_m := melee_weapon.duplicate(true)
			melee_weapon = {}
			if raid.hud:
				raid.hud.refresh_weapon()
			return old_m
	return {}

func switch_weapon() -> void:
	if inventory == null or reloading:
		return
	# 优先和武器 2 槽互换；没有备用枪时才从背包循环。
	if not secondary_weapon.is_empty():
		var old := weapon
		var old_id := str(old.get("id", ""))
		_mags_state[old_id] = mags_left
		_ammo_state[old_id] = ammo
		weapon = secondary_weapon
		secondary_weapon = old
		mags_infinite = int(weapon.get("mags", -1)) < 0
		var default_mags := 0 if mags_infinite else int(weapon.get("mags", 3)) + int(round(buffs.get("mags", 0.0)))
		mags_left = int(_mags_state.get(str(weapon.get("id", "")), default_mags))
		_mags_state[str(weapon.get("id", ""))] = mags_left
		reloading = false
		reload_left = 0.0
		fire_cd = 0.2
		apply_inventory()
		ammo = int(_ammo_state.get(str(weapon.get("id", "")), mag_size))
		_apply_gun_visual()
		Sfx.play("reload_done", -3.0, 0.8, 0.04)
		raid.hud.log("切换武器：%s（武器 2：%s）" % [str(weapon.get("name", "")), str(secondary_weapon.get("name", ""))], "good")
		if raid.hud:
			raid.hud.refresh_weapon()
		return
	var candidates: Array = []
	for i in inventory.items.size():
		if str(Game.item(str(inventory.items[i].get("id", ""))).get("type", "")) == "weapon":
			candidates.append(i)
	if candidates.is_empty():
		raid.hud.log("背包里没有备用枪械。", "warn")
		Sfx.ui("error")
		return
	var idx: int = int(candidates[_switch_cursor % candidates.size()])
	if equip_weapon(idx):
		_switch_cursor += 1

func equip_secondary(index: int) -> bool:
	if inventory == null or index < 0 or index >= inventory.items.size():
		return false
	var candidate: Dictionary = inventory.items[index].duplicate(true)
	var new_id := str(candidate.get("id", ""))
	if str(Game.item(new_id).get("type", "")) != "weapon":
		return false
	if new_id == str(weapon.get("id", "")):
		raid.hud.log("武器 2 不能和主武器重复。", "warn")
		Sfx.ui("error")
		return false
	var old_id := str(secondary_weapon.get("id", ""))
	if new_id == old_id:
		return false
	inventory.remove_at(index)
	if old_id != "" and not inventory.auto_place(old_id):
		inventory.place(new_id, int(candidate.get("x", 0)), int(candidate.get("y", 0)), int(candidate.get("rot", 0)))
		raid.hud.log("背包空间不足，无法换下武器 2。", "warn")
		Sfx.ui("error")
		return false
	secondary_weapon = _flatten(Game.item(new_id), "weapon")
	Sfx.play("reload_done", -3.0, 0.8, 0.04)
	raid.hud.log("武器 2：%s" % str(secondary_weapon.get("name", new_id)), "good")
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

func equip_melee(index: int) -> bool:
	if inventory == null or index < 0 or index >= inventory.items.size():
		return false
	var candidate: Dictionary = inventory.items[index].duplicate(true)
	var new_id := str(candidate.get("id", ""))
	if str(Game.item(new_id).get("type", "")) != "melee":
		return false
	var old_id := str(melee_weapon.get("id", ""))
	if new_id == old_id:
		return false
	inventory.remove_at(index)
	if old_id != "" and not inventory.auto_place(old_id):
		inventory.place(new_id, int(candidate.get("x", 0)), int(candidate.get("y", 0)), int(candidate.get("rot", 0)))
		raid.hud.log("背包空间不足，无法换下当前近战武器。", "warn")
		Sfx.ui("error")
		return false
	melee_weapon = _flatten(Game.item(new_id), "melee")
	Sfx.play("reload_done", -3.0, 0.8, 0.04)
	raid.hud.log("装备近战：%s" % str(melee_weapon.get("name", new_id)), "good")
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

func equip_armor(index: int) -> bool:
	if inventory == null or index < 0 or index >= inventory.items.size():
		return false
	var candidate: Dictionary = inventory.items[index].duplicate(true)
	var new_id := str(candidate.get("id", ""))
	if str(Game.item(new_id).get("type", "")) != "armor":
		return false
	var old_id := str(armor_item.get("id", ""))
	if new_id == old_id:
		return false
	inventory.remove_at(index)
	if old_id != "" and not inventory.auto_place(old_id):
		inventory.place(new_id, int(candidate.get("x", 0)), int(candidate.get("y", 0)), int(candidate.get("rot", 0)))
		raid.hud.log("背包空间不足，无法换下当前护甲。", "warn")
		Sfx.ui("error")
		return false
	armor_item = Game.item(new_id)
	apply_inventory()
	Sfx.play("reload_done", -3.0, 0.8, 0.04)
	raid.hud.log("装备护甲：%s" % str(armor_item.get("name", new_id)), "good")
	if raid.hud:
		raid.hud.refresh_weapon()
	return true

func _apply_gun_visual() -> void:
	if _gun == null:
		return
	if weapon.is_empty() or str(weapon.get("icon", "")) == "":
		_gun.visible = false
		_gun_len = 0.0
		if _muzzle_flash:
			_muzzle_flash.visible = false
		return
	_gun.visible = true
	var icon_name := str(weapon.get("gun_icon", weapon.get("icon", "icon_handgun_1")))
	_gun.texture = _gun_texture(icon_name)
	var gw := float(weapon.get("gun_w", 70.0))
	var rot_off := float(weapon.get("gun_rot", 0.0))
	var measure := float(_gun.texture.get_width()) if _gun.texture else 256.0
	if absf(rot_off) > PI * 0.25 and _gun.texture:
		measure = float(_gun.texture.get_height())
	var gs := gw / maxf(1.0, measure)
	_gun.scale = Vector2.ONE * gs
	_gun.flip_h = bool(weapon.get("face_left", false))
	_gun_len = gw * 0.94
	if _muzzle_flash:
		_muzzle_flash.scale = Vector2.ONE * clampf(gw / 300.0, 0.10, 0.34)

func _start_heal(amount: float, duration: float, icon_name: String) -> void:
	if amount <= 0.0 or duration <= 0.0:
		return
	_healing = true
	_heal_left = amount
	_heal_rate = amount / duration
	_heal_accum = 0.0
	if _heal_sprite:
		_heal_sprite.texture = UI.icon(icon_name if icon_name != "" else "ac_first_aid_kit")
		if _heal_sprite.texture:
			var m: float = maxf(_heal_sprite.texture.get_width(), _heal_sprite.texture.get_height())
			_heal_sprite.scale = Vector2.ONE * (46.0 / maxf(1.0, m))
		_heal_sprite.visible = true
	if _gun:
		_gun.visible = false

func _cancel_heal() -> void:
	_healing = false
	_heal_left = 0.0
	_heal_rate = 0.0
	_heal_accum = 0.0
	if _heal_sprite:
		_heal_sprite.visible = false

func use_slot(index: int) -> void:
	_cancel_heal()
	if inventory == null or index < 0 or index >= inventory.items.size():
		return
	var it: Dictionary = inventory.items[index]
	var d := Game.item(str(it.get("id", "")))
	if str(d.get("type", "")) == "explosive":
		throw_explosive(index)
		return
	var u = d.get("use", null)
	if typeof(u) != TYPE_DICTIONARY:
		return
	if u.has("heal_time") and float(u["heal_time"]) > 0.0:
		_start_heal(float(u.get("heal", 0.0)) * (1.0 + heal_bonus), float(u["heal_time"]), str(d.get("icon", "")))
		inventory.remove_at(index, 1)
		apply_inventory()
		Sfx.play("ui_place", -4.0, 1.1, 0.05)
		raid.hud.log("开始使用 %s（%.0f 秒）" % [str(d.get("name", "补给")), float(u["heal_time"])], "info")
		return
	if u.has("heal"):
		hp = mini(max_hp, hp + int(round(float(u["heal"]) * (1.0 + heal_bonus))))
		raid.hud.flash_heal()
	if u.has("speed"):
		boost_time = float(u.get("duration", 6.0))
		boost_mul = float(u["speed"])
	if u.has("stam"):
		# 单局持续：体力上限与当前体力一次性提升（雪茄等），至局末或换装重算。
		max_stamina = int(round(max_stamina * (1.0 + float(u["stam"]))))
		stamina = minf(max_stamina, stamina + int(round(max_stamina * 0.2)))
	if u.has("stamina"):
		stamina = minf(max_stamina, stamina + float(u["stamina"]))
	if u.has("armor"):
		# 护甲补充（防弹垫/防弹板等）：无甲或满甲时不消耗
		if max_armor <= 0:
			raid.hud.log("没有装备护甲，%s 无法生效。" % str(d.get("name", "补给")), "warn")
			Sfx.ui("error")
			return
		if armor >= max_armor:
			raid.hud.log("护甲已满，无需使用 %s。" % str(d.get("name", "补给")), "info")
			return
		armor = mini(max_armor, armor + int(round(float(u["armor"]))))
		raid.hud.flash_armor()
	inventory.remove_at(index, 1)
	apply_inventory()
	Sfx.play("ui_place", -4.0, 1.1, 0.05)
	raid.hud.log("使用 %s" % str(d.get("name", "补给")), "info")
	if raid.hud:
		raid.hud.refresh_weapon()

func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO, kind: String = "") -> bool:
	if not alive or invuln > 0.0:
		return false
	invuln = 0.26
	_cancel_heal()
	var dmg := float(amount)
	if kind == "explosion":
		dmg *= 1.0 - clampf(float(armor_item.get("explosive_resist", 0.0)) + float(buffs.get("explosive_resist", 0.0)), 0.0, 0.75)
	elif kind in ["acid", "ranged", "bullet"]:
		dmg *= 1.0 - clampf(float(armor_item.get("ranged_resist", 0.0)) + float(buffs.get("ranged_resist", 0.0)), 0.0, 0.75)
	elif kind in ["zombie", "melee"]:
		dmg *= 1.0 - clampf(float(armor_item.get("melee_resist", 0.0)) + float(buffs.get("melee_resist", 0.0)), 0.0, 0.75)
	dmg *= 1.0 - clampf(float(armor_item.get("damage_reduce", 0.0)) + float(buffs.get("damage_reduce", 0.0)), 0.0, 0.75)
	dmg = maxf(1.0, dmg)
	if armor > 0:
		var absorbed := minf(float(armor), dmg * 0.5)
		dmg -= absorbed
		# 护甲消耗词条（排爆服等）：只降低耐久损耗比例，减伤量不变。
		var _asave := float(armor_item.get("armor_save", 0.0)) if not armor_item.is_empty() else 0.0
		armor = int(maxf(0.0, float(armor) - absorbed * (1.0 - clampf(_asave, 0.0, 0.6))))
	# 强心剂濒死自动使用：受到致命伤不会死，消耗安瓿恢复（全模式一致）
	var final_hp := int(round(float(hp) - dmg))
	if final_hp <= 0 and inventory != null:
		for i in inventory.items.size():
			var ad := Game.item(str(inventory.items[i].get("id", "")))
			var au = ad.get("use", null)
			if typeof(au) == TYPE_DICTIONARY and au.has("auto_low") and au.has("heal"):
				inventory.remove_at(i, 1)
				apply_inventory()
				final_hp = mini(max_hp, int(round(float(au["heal"]) * (1.0 + heal_bonus))))
				if float(au.get("speed", 0.0)) > 0.0:
					boost_time = float(au.get("duration", 6.0))
					boost_mul = float(au["speed"])
				raid.hud.log("强心剂安瓿生效！濒死获救", "good")
				raid.hud.flash_heal()
				break
	if final_hp > 0:
		hp = final_hp
	else:
		hp = 0
	Sfx.play("player_hurt", -5.0, 1.0, 0.08)
	raid.shake(7.0)
	raid.hud.flash_damage(0.20)
	if from_pos != Vector2.ZERO:
		raid.hud.hit_from(from_pos - global_position)
	raid.fx.blood(global_position + Vector2(0, -20), Vector2.ZERO, false)
	if hp <= 0:
		die()
	return true

func heal(amount: int) -> void:
	hp = mini(max_hp, hp + amount)

func die() -> void:
	if not alive:
		return
	alive = false
	_cancel_heal()
	cancel_throw_charge()
	hp = 0
	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 1
	_cone.energy = 0.0
	_glow.energy = 0.0
	_muzzle_flash.visible = false
	_gun.visible = false
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_sprite, "rotation", 1.45, 0.8)
	tw.tween_property(_sprite, "modulate", Color(0.35, 0.28, 0.26), 0.8)
	tw.tween_property(_shadow, "modulate:a", 0.2, 0.8)
	raid.fx.blood(global_position, Vector2.ZERO, true)
	Sfx.play("wounded", -2.0)
	raid.on_player_death()

func _draw() -> void:
	draw_arc(Vector2.ZERO, 24.0, 0, TAU, 28, Color(0.95, 0.78, 0.4, 0.20), 2.0)
	draw_arc(Vector2.ZERO, 31.0, 0, TAU, 32, Color(0.95, 0.78, 0.4, 0.06), 4.0)
	if _slash_t > 0.0:
		# 近战动画直接用武器图扫过扇形；前帧留下渐隐残影，不再画通用弧线。
		var a := aim.angle()
		var half := deg_to_rad(_slash_arc * 0.5)
		var dur := 0.20
		var p := 1.0 - clampf(_slash_t / dur, 0.0, 1.0)
		# swoosh 弹道光弧（tapart 素材）：刀类/钝类不同贴图，随换向镜像；垫在武器图下层
		var blunt_set := ["w_club", "w_crowbar", "w_em_hammer", "w_chainsaw", "uq_spike_bat"]
		var swoosh := UI.tex("res://assets/tapart/fx/fx_swing_blade/fx_swing_blade.png")
		if melee_weapon.get("id", "") in blunt_set:
			swoosh = UI.tex("res://assets/tapart/fx/fx_swing_blunt/fx_swing_blunt.png")
		if swoosh:
			var sw_ease := 1.0 - pow(1.0 - p, 2.2)
			var sw_a := a - half + 2.0 * half * sw_ease
			var sw_scale := (_slash_range * 1.15) / 512.0   # 刀弧缩小到接近挥砍半径
			var sw_alpha := (1.0 - p * p) * 0.8
			var sw_sy := -1.0 if _slash_flip else 1.0
			draw_set_transform(Vector2.ZERO, sw_a, Vector2(sw_scale, sw_scale * sw_sy))
			draw_texture_rect(swoosh, Rect2(Vector2(24, -float(swoosh.get_height()) * 0.5), Vector2(float(swoosh.get_width()), float(swoosh.get_height()))), false, Color(1, 1, 1, sw_alpha))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var wicon := _gun_texture(str(melee_weapon.get("icon", "")))
		if wicon:
			var wi_w: float = wicon.get_width()
			var wi_h: float = wicon.get_height()
			var target_len := _slash_range * clampf(0.36 + float(_slash_arc) * 0.002, 0.36, 0.58)
			var wk := target_len / maxf(1.0, maxf(wi_w, wi_h))
			var blade := deg_to_rad(float(melee_weapon.get("blade", 0.0)))
			for gi in 3:
				var gp := clampf(p - 0.16 * gi, 0.0, 1.0)
				var gease := 1.0 - pow(1.0 - gp, 2.2)
				var glead := a - half + 2.0 * half * gease
				if _slash_flip:
					glead = a + half - 2.0 * half * gease
				var galpha := (1.0 - gp * gp) * (1.0 if gi == 0 else (0.38 if gi == 1 else 0.16))
				# 柄端锚定在内侧（0.30R），刀尖沿挥砍方向向外——底端始终在内、刃在外。
				var ext := wk * maxf(wi_w, wi_h) * 0.5
				var gwpos := Vector2.RIGHT.rotated(glead) * clampf(_slash_range * 0.30 + ext, 0.0, _slash_range)
				var gwrot := glead - blade
				var gsy := 1.0
				if absf(wrapf(blade, -PI, PI)) > PI * 0.5:
					gwrot = glead + blade
					gsy = -1.0
				draw_set_transform(gwpos, gwrot, Vector2(wk, wk * gsy))
				draw_texture_rect(wicon, Rect2(-Vector2(wi_w, wi_h) * 0.5, Vector2(wi_w, wi_h)), false, Color(1.0, 0.98, 0.92, galpha))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if throw_charging and alive:
		var dist := throw_distance()
		var origin := Vector2(0, -24)
		var land := origin + aim * dist
		var col := Color(1.0, 0.62, 0.22, 0.55)
		for i in 10:
			var t0 := float(i) / 10.0
			var t1 := t0 + 0.05
			draw_line(origin.lerp(land, t0), origin.lerp(land, t1), col, 2.0)
		draw_arc(land, 15.0 + sin(_time * 9.0) * 2.0, 0, TAU, 24, Color(1.0, 0.55, 0.18, 0.9), 2.0)
		draw_arc(land, 25.0, 0, TAU, 24, Color(1.0, 0.45, 0.15, 0.18), 4.0)


func weapon_class() -> String:
	var cls := str(weapon.get("class", ""))
	if cls != "":
		return cls
	var wid := str(weapon.get("id", ""))
	if wid in ["w_m1911", "w_revolver", "w_rail_pistol", "w_machine_pistol", "uq_twin_fang", "uq_master_key"]:
		return "pistol"
	if wid in ["w_smg", "w_pdw", "uq_barrage_vz"]:
		return "smg"
	if wid in ["w_m870", "w_auto_shotgun", "w_sawed_off", "uq_wild_hunt"]:
		return "shotgun"
	if wid in ["w_svd", "w_antimateriel_rifle", "uq_tactical_ray"]:
		return "sniper"
	if wid in ["w_ak", "w_lmg", "w_gatling", "uq_scoped_carbine"]:
		return "rifle"
	return "pistol"

func weapon_buff(key: String) -> float:
	return float(buffs.get(key, 0.0)) + float(buffs.get("%s_%s" % [key, weapon_class()], 0.0))

func weapon_range() -> float:
	return float(weapon.get("range", 900)) * (1.0 + weapon_buff("range"))

func _roll_pierce() -> int:
	var count := int(weapon.get("pierce", 1)) + int(weapon_buff("pierce")) + int(_mastery.get("pierce", 0.0))
	var chance := clampf(float(buffs.get("pierce_chance", 0.0)), 0.0, 1.0)
	if chance > 0.0 and randf() < chance:
		count += 1
	return maxi(1, count)

func current_spread_deg() -> float:
	var s := float(weapon.get("spread", 2.0)) * (1.0 + weapon_buff("spread"))
	var moving := velocity.length_squared() > 25.0 * 25.0
	if moving:
		s *= Game.movement_spread_multiplier(weapon, false, weapon_buff("move_spread") + float(_mastery.get("move_spread", 0.0)))
	if sprinting:
		s *= Game.movement_spread_multiplier(weapon, true, weapon_buff("sprint_spread") + float(_mastery.get("sprint_spread", 0.0)))
	var heat_response := 1.45 if aiming else 1.0
	if not moving and not sprinting and weapon.has("steady_crosshair_bloom"):
		# 战术射线枪的静止稳定性同时反映在弹道和准星上。
		heat_response *= clampf(float(weapon["steady_crosshair_bloom"]) / 2.0, 0.0, 1.0)
	s *= 1.0 + heat * heat_response
	if aiming:
		s *= maxf(0.05, 0.45 * (1.0 + weapon_buff("ads_spread") + float(_mastery.get("ads_spread", 0.0))))
	else:
		s *= 1.25
	return maxf(0.20, s * (1.0 + float(_mastery.get("spread", 0.0))))

func reload_ratio() -> float:
	if not reloading or reload_total <= 0.0:
		return 0.0
	return clampf(1.0 - reload_left / reload_total, 0.0, 1.0)
