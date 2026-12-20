extends Node2D
## 丧尸潮玩家：背包里的枪 / 近战 / 配件决定输出，鼠标手动瞄准射击。

const BAG_COLS := 8
const BAG_ROWS := 6
const HEIGHT := 128.0
const CLASSES := ["pistol", "smg", "rifle", "shotgun", "sniper", "melee"]

var raid
var bag: InventoryModel
var hp := 120.0
var max_hp := 120.0
var base_speed := 210.0
var speed := 210.0
var aim := Vector2.RIGHT
var aim_point := Vector2.ZERO
var invuln := 0.0
var hurt_flash := 0.0
var auto_move := Vector2.ZERO   # 调试：--survauto 写入自动走位
var last_move_dir := Vector2.RIGHT   # 刷怪前方拦截用：记录最近移动方向

# 包内词条聚合：base -> {职业: 值, "": 全局值}
var eff: Dictionary = {}
var pickup := 540.0   # 废料磁吸半径（基础 540，词条叠加）
var damage_reduce := 0.0
var melee_resist := 0.0

var guns: Array = []      # {id, d, cd, mag, mag_max, reload, reload_t}
var melees: Array = []    # 背包内全部近战（只用第一把挥砍）
var nades: Array = []     # {id, d, cd} 自动投掷物
var _heal_t := 0.0        # 治疗通道剩余秒数（对齐搜打撤 heal_time）
var _heal_total := 0.0
var _heal_left := 0.0     # 治疗通道剩余未发放血量
var _healing := false
var melee: Dictionary = {}  # {id, d, cd}
var armor_pool := 0.0     # 护甲池：每次受击吸收 50%（对齐搜打撤）
var _armor_base := 0.0    # 护甲池上限基准（消耗品补甲用）
var _heal_t0 := 1.0
var _moving := false
var _sprite: Sprite2D
var _gun: Sprite2D
var _muzzle_flash: Sprite2D
var _muzzle_t := 0.0
var _gun_len := 80.0
var _shadow: Sprite2D
var _light: PointLight2D
var _tex_cache: Dictionary = {}
var _bob := 0.0
var _swing_t := 0.0
var _swing_dir := Vector2.RIGHT
var _swing_range := 100.0
var _swing_arc := 80.0
var _swing_flip := false   # 挥砍交替换向（对齐搜打撤 _slash_flip）
var _swing_melee_id := ""   # 当前挥砍动画对应的近战武器 id
var _swing_dmg := 0.0


func setup(p_raid) -> void:
	raid = p_raid
	bag = InventoryModel.new(BAG_COLS, BAG_ROWS)
	bag.auto_place("w_m1911")
	_build_visuals()
	rebuild()


func _build_visuals() -> void:
	_shadow = Sprite2D.new()
	_shadow.texture = UI.tex("res://assets/art/light/shadow.png")
	_shadow.scale = Vector2(0.42, 0.34)
	_shadow.modulate = Color(0, 0, 0, 0.55)
	_shadow.position = Vector2(0, 2)
	add_child(_shadow)
	_sprite = Sprite2D.new()
	var tex := UI.tex("res://assets/art/char/player.png")
	_sprite.texture = tex
	if tex:
		_sprite.scale = Vector2.ONE * (HEIGHT / float(tex.get_height()))
	_sprite.position = Vector2(0, -HEIGHT * 0.5 + 6.0)
	add_child(_sprite)
	_gun = Sprite2D.new()
	_gun.z_index = 2
	add_child(_gun)
	_muzzle_flash = Sprite2D.new()
	_muzzle_flash.texture = UI.tex("res://assets/art/fx/fx_gun.png")
	_muzzle_flash.hframes = 5
	_muzzle_flash.z_index = 3
	_muzzle_flash.visible = false
	add_child(_muzzle_flash)
	_light = PointLight2D.new()
	_light.texture = UI.tex("res://assets/art/light/light_soft.png")
	_light.energy = 0.95
	_light.texture_scale = 3.4
	_light.color = Color(1.0, 0.92, 0.74)
	add_child(_light)
	z_index = 5


## 背包变化后重算全部词条与武器列表
func rebuild() -> void:
	eff.clear()
	guns.clear()
	melees.clear()
	nades.clear()
	melee = {}
	var old_base := _armor_base
	var raw_pool := 0.0
	var armor_mul := 1.0
	for it in bag.items:
		var id := str(it.get("id", ""))
		var d: Dictionary = Game.item(id)
		var typ := str(d.get("type", ""))
		var combat: Dictionary = it.get("combat_state", {})
		if typ == "weapon":
			if combat.is_empty():
				var w: Dictionary = d.get("weapon", {})
				combat = {"id": id, "d": d, "cls": str(w.get("class", d.get("class", "pistol"))), "cd": 0.0, "reload_t": 0.0}
				it["combat_state"] = combat
			guns.append(combat)
		elif typ == "melee":
			# 摊平 melee 子字典（对齐搜打撤 _flatten）：draw_swing 需要顶层 blade/icon
			if combat.is_empty():
				combat = {"id": id, "d": _flatten(d, "melee"), "cls": "melee", "cd": 0.0}
				it["combat_state"] = combat
			melees.append(combat)
			if melee.is_empty():
				melee = combat
		elif typ == "buff":
			var e = d.get("effect", {})
			if typeof(e) == TYPE_DICTIONARY:
				for raw in e.keys():
					_accum(str(raw), float(e[raw]))
		elif typ == "armor":
			# 对齐搜打撤：护甲提供护甲池/移速系数/减伤词条
			raw_pool += float(d.get("armor", 0))
			armor_mul *= float(d.get("speed_mul", 1.0))
			for ak in ["melee_resist", "ranged_resist", "damage_reduce"]:
				if d.has(ak):
					_accum(str(ak), float(d[ak]))
			var ae = d.get("effect", {})
			if typeof(ae) == TYPE_DICTIONARY:
				for raw2 in ae.keys():
					_accum(str(raw2), float(ae[raw2]))
		elif typ == "explosive":
			if combat.is_empty():
				combat = {"id": id, "d": d, "cd": 1.0}
				it["combat_state"] = combat
			nades.append(combat)
		elif typ == "med" or typ == "consumable":
			pass   # 恢复道具：杀敌掉落 + 背包手动使用，不再进升级卡池
	for g in guns:
		var capacity := _gun_mag_size(g)
		g["mag_max"] = capacity
		g["mag"] = mini(int(g.get("mag", capacity)), capacity)
	max_hp = 120.0
	hp = minf(hp if hp > 0.0 else max_hp, max_hp)
	damage_reduce = clampf(_eff("damage_reduce"), 0.0, 0.75)
	melee_resist = clampf(_eff("melee_resist"), 0.0, 0.75)
	_armor_base = maxf(0.0, raw_pool * (1.0 + _eff("armor_pct")))
	# 护甲池损耗跨 rebuild 保留：容量增量立即充满（对齐搜打撤“穿上即满”），存量损耗不重置
	armor_pool = clampf(armor_pool + maxf(0.0, _armor_base - old_base), 0.0, _armor_base)
	pickup = 540.0 + _eff("carry") * 6.0
	# 移速 = 护甲 speed_mul × 移速词条（对齐搜打撤 apply_inventory 组合方式）
	speed = base_speed * clampf(armor_mul * (1.0 + _eff("speed")), 0.6, 1.7)
	_refresh_gun_visual()


func _accum(raw_key: String, value: float) -> void:
	var base := raw_key
	var cls := ""
	for c in CLASSES:
		var suffix: String = "_" + str(c)
		if raw_key.ends_with(suffix):
			base = raw_key.substr(0, raw_key.length() - suffix.length())
			cls = str(c)
			break
	if not eff.has(base):
		eff[base] = {}
	var m: Dictionary = eff[base]
	m[cls] = float(m.get(cls, 0.0)) + value


func _eff(base: String, cls: String = "") -> float:
	if not eff.has(base):
		return 0.0
	var m: Dictionary = eff[base]
	var v := float(m.get("", 0.0))
	if cls != "":
		v += float(m.get(cls, 0.0))
	return v


## 对齐搜打撤 _apply_gun_visual：gun_icon → 裁切贴图 → gun_w 规格 → face_left 镜像
func _refresh_gun_visual() -> void:
	if guns.is_empty():
		_gun.visible = false
		_gun_len = 0.0
		_muzzle_flash.visible = false
		return
	_gun.visible = true
	var d: Dictionary = guns[0]["d"]
	var w: Dictionary = d.get("weapon", {})
	var icon_name := str(d.get("gun_icon", d.get("icon", "icon_handgun_1")))
	_gun.texture = _gun_texture(icon_name)
	var gw := float(w.get("gun_w", 70.0))
	var rot_off := float(w.get("gun_rot", 0.0))
	var measure := float(_gun.texture.get_width()) if _gun.texture else 256.0
	if absf(rot_off) > PI * 0.25 and _gun.texture:
		measure = float(_gun.texture.get_height())   # 竖置枪图标（轨道炮等）按高度测量
	var gs := gw / maxf(1.0, measure)
	_gun.scale = Vector2.ONE * gs
	_gun.flip_h = bool(w.get("face_left", false))
	_gun_len = gw * 0.94
	_muzzle_flash.scale = Vector2.ONE * clampf(gw / 300.0, 0.10, 0.34)

## 与搜打撤 Player._gun_texture 相同：按不透明区域裁切图标，保证规格计算准确
## 与搜打撤 Player._flatten 相同：把 key 子字典字段摊平到顶层
func _flatten(item_data: Dictionary, key: String) -> Dictionary:
	var out: Dictionary = item_data.duplicate(true)
	var stats = item_data.get(key, null)
	if typeof(stats) == TYPE_DICTIONARY:
		for k in stats.keys():
			out[k] = stats[k]
	return out


func _gun_texture(icon_name: String) -> Texture2D:
	if _tex_cache.has(icon_name):
		return _tex_cache[icon_name]
	var raw := UI.icon(icon_name)
	if raw == null:
		_tex_cache[icon_name] = null
		return null
	var out := raw
	var img := raw.get_image()
	if img != null:
		var used := img.get_used_rect()
		if used.size.x > 0 and used.size.y > 0 and used.size != img.get_size():
			var at := AtlasTexture.new()
			at.atlas = raw
			at.region = Rect2(used)
			out = at
	_tex_cache[icon_name] = out
	return out


func shot_origin() -> Vector2:
	return global_position + Vector2(0, -HEIGHT * 0.45)


func tick(delta: float, arena: Rect2, mouse_world: Vector2, auto_aim: bool = false) -> void:
	invuln = maxf(0.0, invuln - delta)
	# 枪口焰显示窗口（对齐搜打撤 0.055s）
	_muzzle_t = maxf(0.0, _muzzle_t - delta)
	if _muzzle_t <= 0.0:
		_muzzle_flash.visible = false
	hurt_flash = maxf(0.0, hurt_flash - delta)
	_bob += delta
	if _swing_t > 0.0:
		_swing_t = maxf(0.0, _swing_t - delta)   # 刀光时长 0.2s（对齐搜打撤）
		queue_redraw()   # 先衰减再重绘：归零帧用干净画面覆盖，避免残影

	var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if dir.length() <= 0.08 and auto_move != Vector2.ZERO:
		dir = auto_move
	_moving = dir.length() > 0.08
	if _moving:
		last_move_dir = dir.normalized()
	if dir.length() > 0.08:
		position += dir.normalized() * speed * delta
	position.x = clampf(position.x, arena.position.x + 24.0, arena.end.x - 24.0)
	position.y = clampf(position.y, arena.position.y + 24.0, arena.end.y - 24.0)

	var origin := shot_origin()
	aim_point = _auto_aim_point(origin) if auto_aim else mouse_world
	var direction := aim_point - origin
	if not direction.is_zero_approx():
		aim = direction.normalized()
	_sprite.flip_h = aim.x > 0.04
	_sprite.position.y = -HEIGHT * 0.5 + 6.0 + sin(_bob * 7.0) * 2.0

	for g in guns:
		if float(g["cd"]) > 0.0:
			g["cd"] = float(g["cd"]) - delta
		if float(g["reload_t"]) > 0.0:
			g["cd"] = maxf(0.0, float(g["cd"]))
			g["reload_t"] = float(g["reload_t"]) - delta
			if float(g["reload_t"]) <= Game.FIRE_TIME_EPS:
				g["reload_t"] = 0.0
				g["mag"] = int(g["mag_max"])
		elif int(g["mag"]) <= 0:
			_start_reload(g)   # 空匣自动换弹：不依赖是否有目标在准星方向
		# 保留跨帧的冷却余量，空等目标或换弹时不积攒待发射击。
		if float(g["reload_t"]) <= 0.0 and float(g["cd"]) <= Game.FIRE_TIME_EPS and _aim_has_target(g):
			while _try_fire_gun(g):
				pass
		g["cd"] = maxf(0.0, float(g["cd"]))
	# 治疗通道（背包手动使用触发）：按 heal_time 持续回血，对齐搜打撤
	if _healing:
		var hstep: float = _heal_total / maxf(0.4, _heal_t0) * delta
		hstep = minf(hstep, _heal_left)
		hp = minf(max_hp, hp + hstep)
		_heal_left = maxf(0.0, _heal_left - hstep)
		_heal_t = maxf(0.0, _heal_t - delta)
		if _heal_t <= 0.0 or _heal_left <= 0.0 or hp >= max_hp:
			_healing = false
	# 投掷物自动投掷（伤害/半径取搜打撤物品数据）
	for nd in nades:
		nd["cd"] = maxf(0.0, float(nd["cd"]) - delta)
		if float(nd["cd"]) <= 0.0:
			if raid.try_throw_nade(str(nd.get("id", "")), nd["d"]):
				nd["cd"] = 4.0
			else:
				nd["cd"] = 0.5
	# 手动换弹 R（对齐搜打撤）
	if Input.is_action_just_pressed("reload"):
		for g2 in guns:
			if float(g2["reload_t"]) <= 0.0 and int(g2["mag"]) < int(g2["mag_max"]):
				_start_reload(g2)

	_update_gun_transform()
	_update_melee(delta)


func _gun_range(g: Dictionary) -> float:
	var w: Dictionary = g["d"].get("weapon", {})
	return maxf(120.0, float(w.get("range", 800)) * (1.0 + _eff("range", str(g["cls"]))))


func _auto_aim_point(origin: Vector2) -> Vector2:
	var reach := 0.0
	for g in guns:
		reach = maxf(reach, _gun_range(g))
	for m in melees:
		var md: Dictionary = m["d"].get("melee", {})
		reach = maxf(reach, float(md.get("range", 100)) * (1.0 + _eff("range", "melee")))
	var target_point := origin + aim * 220.0
	if reach <= 0.0:
		return target_point
	var best_dist_sq := INF
	for e in raid.enemies:
		if not is_instance_valid(e) or e.dead:
			continue
		var center: Vector2 = raid.enemy_hit_center(e)
		var dist_sq := origin.distance_squared_to(center)
		var edge: float = reach + raid.enemy_hit_radius(e)
		if dist_sq <= edge * edge and dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			target_point = center
	return target_point


## 只有无散布的中心弹道能碰到目标时才自动开火。
func _aim_has_target(g: Dictionary) -> bool:
	var origin := shot_origin()
	var rng := _gun_range(g)
	for e in raid.enemies:
		if not is_instance_valid(e) or e.dead:
			continue
		if raid.bullet_hit_distance(origin, aim, rng, e) >= 0.0:
			return true
	return false


func _gun_interval(g: Dictionary) -> float:
	var w: Dictionary = g["d"].get("weapon", {})
	var rpm := float(w.get("rpm", 300)) * (1.0 + _eff("rpm", str(g["cls"])))
	rpm = maxf(30.0, rpm)   # 与搜打撤一致：仅下限 30
	return 60.0 / rpm


func _try_fire_gun(g: Dictionary) -> bool:
	if float(g["reload_t"]) > 0.0:
		return false
	if int(g["mag"]) <= 0:
		_start_reload(g)
		return false
	if float(g["cd"]) > Game.FIRE_TIME_EPS:
		return false
	g["cd"] = float(g["cd"]) + _gun_interval(g)
	g["mag"] = int(g["mag"]) - 1
	var w: Dictionary = g["d"].get("weapon", {})
	var cls := str(g["cls"])
	var spread_deg := maxf(0.2, float(w.get("spread", 3.0)) * (1.0 + _eff("spread", cls)))
	if _moving:
		spread_deg *= Game.movement_spread_multiplier(w, false, _eff("move_spread", cls))
	var pellets := maxi(1, int(w.get("pellets", 1)))
	var dmg := float(w.get("dmg", 10)) * (1.0 + _eff("dmg", cls))
	var crit_ch := float(w.get("crit", 0.1)) + _eff("crit", cls)
	var pierce := maxi(1, int(w.get("pierce", 1)) + int(_eff("pierce", cls)))
	if randf() < clampf(_eff("pierce_chance"), 0.0, 1.0):
		pierce += 1   # 穿透概率词条（对齐搜打撤 _roll_pierce）
	var rng := _gun_range(g)
	var muzzle := shot_origin()
	for i in pellets:
		var ang := aim.angle() + deg_to_rad(randf_range(-spread_deg, spread_deg))
		var is_crit := randf() < crit_ch
		raid.spawn_bullet(muzzle, Vector2.RIGHT.rotated(ang), dmg, pierce, is_crit, rng)
	var snd := str(w.get("sound", "gun_handgun"))
	Sfx.play(snd, -7.0, randf_range(0.95, 1.06), 0.04)
	raid.fx.muzzle(muzzle, aim.angle())
	_muzzle_flash.visible = true
	_muzzle_flash.frame = randi() % 5
	_muzzle_t = 0.055
	_gun.position += -aim * 3.0   # 枪口后推一帧（对齐搜打撤）
	raid.shake(float(w.get("recoil", 1.0)) * 1.1 * maxf(0.2, 1.0 + _eff("recoil", cls)))   # 后坐词条降低晃动
	if int(g["mag"]) <= 0:
		_start_reload(g)
	return true


func _gun_mag_size(g: Dictionary) -> int:
	var w: Dictionary = g["d"].get("weapon", {})
	return maxi(1, int(round(float(w.get("mag", 8)) * (1.0 + _eff("mag", str(g["cls"]))))))


func _start_reload(g: Dictionary) -> void:
	if float(g["reload_t"]) > 0.0:
		return
	var w: Dictionary = g["d"].get("weapon", {})
	var cls := str(g["cls"])
	g["mag_max"] = _gun_mag_size(g)
	g["mag"] = 0
	g["reload_t"] = maxf(0.35, float(w.get("reload", 1.4)) * (1.0 + _eff("reload", cls)))
	g["reload_t0"] = float(g["reload_t"])
	# 换弹掉落特效：按枪种弹出对应弹匣/子弹
	if raid and raid.fx:
		raid.fx.reload_casings(position + Vector2(0, -50), raid.fx.ammo_variant_for(w), float(g["reload_t"]))
	Sfx.play("reload_start", -10.0, 1.0, 0.05)


func _update_gun_transform() -> void:
	if _gun.texture == null:
		return
	var d: Dictionary = guns[0]["d"] if not guns.is_empty() else {}
	var w: Dictionary = d.get("weapon", {})
	var gun_rot := float(w.get("gun_rot", 0.0))
	var chest := Vector2(0, -64.0)
	_gun.position = chest + aim * 20.0
	_gun.rotation = aim.angle() + gun_rot
	# 图标本身有左右朝向：左向图水平镜像，向左瞄准时再上下翻转，保证枪口始终朝准星（对齐搜打撤）
	_gun.flip_h = bool(w.get("face_left", false))
	_gun.flip_v = aim.x < 0 and absf(gun_rot) < PI * 0.25
	_muzzle_flash.position = _gun.position + aim * (_gun_len * 0.52)
	_muzzle_flash.rotation = aim.angle()


func _update_melee(delta: float) -> void:
	for m in melees:
		m["cd"] = maxf(0.0, float(m["cd"]) - delta)
	if melees.is_empty():
		return
	var center := position + Vector2(0, -40.0)
	# 自动挥砍：每把近战独立冷却、独立扇形判定——多把可同时触发（对齐多枪自动开火）
	for m in melees:
		if float(m["cd"]) > 0.0:
			continue
		var md: Dictionary = m["d"].get("melee", {})
		var reach := float(md.get("range", 100)) * (1.0 + _eff("range", "melee"))
		var arc := float(md.get("arc", 80.0))
		var half := deg_to_rad(arc) * 0.5 + 0.25
		var in_arc := false
		for e in raid.enemies:
			if not is_instance_valid(e) or e.dead:
				continue
			var to: Vector2 = (e.position as Vector2) + Vector2(0, -float(e.height) * 0.45) - center
			if to.length() > reach + float(e.radius):
				continue
			if to.length() > 1.0 and absf(angle_difference(to.angle(), aim.angle())) <= half:
				in_arc = true
				break
		if not in_arc:
			continue
		m["cd"] = maxf(0.12, float(md.get("cd", 0.5)) / (1.0 + _eff("melee_speed")))
		_swing_t = 0.20   # 刀光时长对齐搜打撤
		_swing_flip = not _swing_flip
		_swing_dir = aim
		_swing_range = reach
		_swing_arc = arc
		_swing_melee_id = str(m.get("id", ""))
		_swing_dmg = float(md.get("dmg", 20)) * (1.0 + _eff("dmg", "melee"))
		raid.melee_hit(center, _swing_dir, _swing_range, _swing_arc, _swing_dmg, float(md.get("knock", 0.0)), float(md.get("stagger_time", 0.0)))
		Sfx.play(str(md.get("sound", "melee_blade")), -8.0)


func hurt(amount: float) -> void:
	if invuln > 0.0 or hp <= 0.0:
		return
	invuln = 0.6
	hurt_flash = 1.0
	var dmg := amount
	dmg *= 1.0 - melee_resist
	dmg *= 1.0 - damage_reduce
	if armor_pool > 0.0:
		var absorbed := minf(armor_pool, dmg * 0.5)   # 护甲吸收 50%，对齐搜打撤
		armor_pool = maxf(0.0, armor_pool - absorbed)
		dmg -= absorbed
	var final_hp := hp - dmg
	if final_hp <= 0.0 and bag != null:
		# 强心剂濒死自动使用：受到致命伤不会死，消耗安瓿恢复
		for i in bag.items.size():
			var ad := Game.item(str(bag.items[i].get("id", "")))
			var au = ad.get("use", null)
			if typeof(au) == TYPE_DICTIONARY and au.has("auto_low") and au.has("heal"):
				bag.remove_at(i, 1)
				rebuild()
				final_hp = float(au["heal"]) * (1.0 + _eff("heal"))
				# 生存模式无移速增益机制：只恢复（speed 词条不适用）
				if raid.hud:
					raid.hud.toast("强心剂安瓿生效！濒死获救")
				break
	hp = maxf(0.0, final_hp)
	raid.fx.impact(position + Vector2(0, -70.0), Vector2.ZERO, false)
	Sfx.play("player_hurt", -6.0, 1.0, 0.06)
	raid.flash_damage(0.14)


## 手动使用消耗品（背包左键触发）：医疗走 heal_time 持续回血，护甲补充直接恢复
func use_consumable(u: Dictionary) -> bool:
	if u.has("heal"):
		if _healing or hp >= max_hp:
			return false
		_healing = true
		_heal_total = float(u["heal"]) * (1.0 + _eff("heal"))
		_heal_t0 = maxf(0.4, float(u.get("heal_time", 1.0)))
		_heal_t = _heal_t0
		_heal_left = _heal_total
		return true
	if u.has("armor"):
		if _armor_base <= 0.0 or armor_pool >= _armor_base:
			return false
		armor_pool = minf(_armor_base, armor_pool + float(u["armor"]))
		return true
	return false


## 按 id 从背包移除一件（堆叠减 1），并重算词条
func _consume_item(id: String) -> void:
	for i in bag.items.size():
		var it: Dictionary = bag.items[i]
		if str(it.get("id", "")) != id:
			continue
		bag.remove_at(i, 1)
		rebuild()
		if raid.hud:
			raid.hud.toast("使用 %s" % str(Game.item(id).get("name", id)))
		return


func heal(v: float) -> void:
	hp = minf(max_hp, hp + v)


## 挥砍动画：对齐搜打撤——武器贴图扫过扇形，前帧残影渐隐，柄端锚内侧、刃朝外
func draw_swing() -> void:
	if _swing_t <= 0.0 or melee.is_empty():
		return

	var a := _swing_dir.angle()
	var half := deg_to_rad(_swing_arc * 0.5)
	var dur := 0.20
	var p := 1.0 - clampf(_swing_t / dur, 0.0, 1.0)
	var md: Dictionary = melee["d"]
	if not _swing_melee_id.is_empty():
		for m in melees:
			if str(m.get("id", "")) == _swing_melee_id:
				md = m["d"]
				break
	var wicon := _gun_texture(str(md.get("icon", "")))
	if wicon == null:
		return
	var wi_w: float = wicon.get_width()
	var wi_h: float = wicon.get_height()
	var target_len := _swing_range * clampf(0.36 + float(_swing_arc) * 0.002, 0.36, 0.58)
	var wk := target_len / maxf(1.0, maxf(wi_w, wi_h))
	var blade := deg_to_rad(float(md.get("blade", 0.0)))
	var center := Vector2(0, -40.0)   # _draw 是本地坐标，不再叠加 position
	# swoosh 弹道光弧（tapart 素材）：垫在武器图下层
	var blunt_set := ["w_club", "w_crowbar", "w_em_hammer", "w_chainsaw", "uq_spike_bat"]
	var swoosh_path := "res://assets/tapart/fx/fx_swing_blade/fx_swing_blade.png"
	if str(melee.get("id", "")) in blunt_set:
		swoosh_path = "res://assets/tapart/fx/fx_swing_blunt/fx_swing_blunt.png"
	var swoosh := UI.tex(swoosh_path)
	if swoosh:
		var sw_ease := 1.0 - pow(1.0 - p, 2.2)
		var sw_a := a - half + 2.0 * half * sw_ease
		if _swing_flip:
			sw_a = a + half - 2.0 * half * sw_ease
		var sw_scale := (_swing_range * 1.15) / 512.0   # 刀弧缩小到接近挥砍半径
		var sw_alpha := (1.0 - p * p) * 0.8
		var sw_sy := -1.0 if _swing_flip else 1.0
		draw_set_transform(center, sw_a, Vector2(sw_scale, sw_scale * sw_sy))
		draw_texture_rect(swoosh, Rect2(Vector2(24, -float(swoosh.get_height()) * 0.5), Vector2(float(swoosh.get_width()), float(swoosh.get_height()))), false, Color(1, 1, 1, sw_alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for gi in 3:
		var gp := clampf(p - 0.16 * gi, 0.0, 1.0)
		var gease := 1.0 - pow(1.0 - gp, 2.2)
		var glead := a - half + 2.0 * half * gease
		if _swing_flip:
			glead = a + half - 2.0 * half * gease
		var galpha := (1.0 - gp * gp) * (1.0 if gi == 0 else (0.38 if gi == 1 else 0.16))
		# 柄端锚定在内侧（0.30R），刀尖沿挥砍方向向外。
		var ext := wk * maxf(wi_w, wi_h) * 0.5
		var gwpos := Vector2.RIGHT.rotated(glead) * clampf(_swing_range * 0.30 + ext, 0.0, _swing_range)
		var gwrot := glead - blade
		var gsy := 1.0
		if absf(wrapf(blade, -PI, PI)) > PI * 0.5:
			gwrot = glead + blade
			gsy = -1.0
		draw_set_transform(center + gwpos, gwrot, Vector2(wk, wk * gsy))
		draw_texture_rect(wicon, Rect2(-Vector2(wi_w, wi_h) * 0.5, Vector2(wi_w, wi_h)), false, Color(1.0, 0.98, 0.92, galpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw() -> void:
	draw_swing()
