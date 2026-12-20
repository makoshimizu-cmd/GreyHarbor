extends Node2D
## 丧尸潮：背包管理式波次生存。武器/近战/配件从背包里来，鼠标手动瞄准射击。

const W := 2600.0
const H := 2600.0
const ARENA := Rect2(70, 70, 2460, 2460)
const WAVE_LEN := 20.0
const ENEMY_CAP := 150
const BAG_CELL := 56.0
## 背包尺寸随等级扩大（列固定 8，行 6→12）；原点按屏幕居中
var bag_cols := 8
var bag_rows := 6

func bag_origin() -> Vector2:
	return Vector2((1920.0 - float(bag_cols) * BAG_CELL) * 0.5, maxf(30.0, (1080.0 - float(bag_rows) * BAG_CELL) * 0.5))


## 同类装备上限随等级逐渐增加（配件无上限）
func equip_cap(typ: String) -> int:
	if typ == "weapon":
		return mini(3 + int(float(level) / 2.0), 10)      # 枪械：天花板 12→10，中期仍可成型
	if typ == "melee":
		return mini(2 + int(float(level) / 3.0), 8)       # 近战
	if typ == "explosive":
		return mini(2 + int(float(level) / 3.0), 10)      # 爆炸物（削减：没有稳定获取方式）
	if typ == "armor":
		return mini(2 + int(float(level) / 4.0), 6)       # 护甲
	return 9999


func _bag_type_count(typ: String) -> int:
	var n := 0
	for it in player.bag.items:
		if str(Game.item(str(it.get("id", ""))).get("type", "")) != typ:
			continue
		if typ == "explosive":
			n += maxi(1, int(it.get("count", 1)))
		else:
			n += 1
	return n


## 背包行数与等级同步（只在变大时应用）
func _sync_bag_size() -> void:
	if player == null:
		return
	var want := mini(6 + int((float(level) - 1.0) / 2.0), 12)
	if player.bag.rows < want:
		player.bag.expand_rows(want)
	bag_rows = player.bag.rows
	bag_cols = player.bag.cols
const CARD_RARITY := {"common": 45.0, "uncommon": 30.0, "rare": 15.0, "epic": 7.0, "legendary": 3.0}
const RARITY_COL := {
	"common": Color(0.66, 0.63, 0.56), "uncommon": Color(0.55, 0.82, 0.58),
	"rare": Color(0.50, 0.70, 0.86), "epic": Color(0.74, 0.60, 0.88), "legendary": Color(0.93, 0.74, 0.40),
}

var main
var player
var camera: Camera2D
var hud
var fx
var enemies: Array = []
var bullets: Array = []
var nades: Array = []          # {pos, target, dmg, radius, speed}
var nade_cds: Dictionary = {}  # 投掷物 id -> 冷却剩余
var scraps: Array = []      # {pos, xp, boss, t}
var floats: Array = []      # {pos, text, col, t}
var state := "playing"      # playing / levelup / bag / paused / dead
var wave := 1
var wave_t := 0.0
var time := 0.0
var kills := 0
var level := 1
var xp := 0
var xp_need := 5
var pending_levels := 0
var _cards: Array = []
var _over_type := ""        # 超上限的装备类型，须拆解后才能返回战斗
var drops: Array = []       # {pos, id, t} 杀敌掉落的恢复道具
var _drop_pool: Array = []  # 可掉落的恢复道具 id（med/consumable，use.heal 或 use.armor）
var _bag_drag: Dictionary = {}   # 背包拖拽：{idx, rot, offset, start, moved}
var _args: Array = []
var _spawn_t := 0.0
var _spawn_interval := 1.45
var _enemy_hp_scale := 1.0
var _enemy_damage_scale := 1.0
var _enemy_speed_scale := 1.0
var _fast_enemy_speed_scale := 1.0
var _log_t := 0.0
var _shake := 0.0
var _rng := RandomNumberGenerator.new()
var _damage_flash := 0.0
const TOUCH_MOVE_CENTER := Vector2(196, 898)
const TOUCH_MOVE_RADIUS := 120.0
var touch_state: Dictionary = {"move": Vector2.ZERO, "btn": "", "move_id": -1}
var _touch_move_origin := Vector2.ZERO
const TOUCH_BAG_ACTIONS := ["使用", "旋转", "拆解", "整理", "返回"]
var touch_bag_selection := Vector2(-1.0, -1.0)
var touch_bag_pointer := Vector2.ZERO
var _touch_bag_id := -1

func touch_bag_action_rect(index: int) -> Rect2:
	var origin := bag_origin()
	return Rect2(origin.x + index * 122.0, origin.y - 140.0, 116.0, 64.0)
var _dbg_shots := 0
var _dbg_hits := 0


func _ready() -> void:
	randomize()
	_rng.randomize()
	_args = []
	for a in OS.get_cmdline_user_args():
		_args.append(str(a))
	for a in _args:
		if a.begins_with("--survwave="):
			wave = maxi(1, int(a.split("=")[1]))
		elif a.begins_with("--seed="):
			var sv := int(a.split("=")[1])
			seed(sv)
			_rng.seed = sv
			print("SURVSEED ", sv)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_world()
	_build_camera()
	player = preload("res://scripts/SurvivePlayer.gd").new()
	player.position = Vector2(W * 0.5, H * 0.5)
	add_child(player)
	player.setup(self)
	camera.position = player.position
	fx = preload("res://scripts/Fx.gd").new()   # 直接复用搜打撤特效（shake 接口一致）
	fx.raid = self
	add_child(fx)
	_build_hud()
	Sfx.music("raid", -9.0)
	queue_redraw()
	_build_drop_pool()
	if _args.has("--hitorder"):
		# P2 验收：同帧多目标按弹道距离排序——远处先入数组，近处仍先命中
		await get_tree().create_timer(0.4).timeout
		player.position = Vector2(W * 0.5, H * 0.5)
		var far_e = _spawn_enemy("walker")
		far_e.position = player.position + Vector2(500, 0)
		var near_e = _spawn_enemy("walker")
		near_e.position = player.position + Vector2(150, 0)
		enemies.clear()
		enemies.append(far_e)   # 远的先进数组（复现审查条件）
		enemies.append(near_e)
		var far0 := float(far_e.hp)
		var near0 := float(near_e.hp)
		spawn_bullet(player.position + Vector2(0, -40), Vector2.RIGHT, 30.0, 0, false, 900.0)
		for i in 40:
			_update_bullets(1.0 / 60.0)
		print("HITORDER 穿透0 近处命中=", float(near_e.hp) < near0, " 远处未受伤=", float(far_e.hp) >= far0)
		var far2 = _spawn_enemy("walker")
		far2.position = player.position + Vector2(500, 0)
		var near2 = _spawn_enemy("walker")
		near2.position = player.position + Vector2(150, 0)
		enemies.clear()
		enemies.append(far2)
		enemies.append(near2)
		var far20 := float(far2.hp)
		var near20 := float(near2.hp)
		spawn_bullet(player.position + Vector2(0, -40), Vector2.RIGHT, 30.0, 2, false, 900.0)
		for i in 40:
			_update_bullets(1.0 / 60.0)
		print("HITORDER 穿透2 双中=", float(near2.hp) < near20 and float(far2.hp) < far20, " 近处掉血更多=", (near20 - float(near2.hp)) >= (far20 - float(far2.hp)))
		get_tree().quit()
		return
	if _args.has("--survlog"):
		var offer := 0
		for iid in Game.items.keys():
			var it: Dictionary = Game.items[iid]
			if ["weapon", "melee", "buff"].has(str(it.get("type", ""))) and Game.circulating(str(iid)) and _fits_in_bag(str(iid)):
				offer += 1
		print("SURVPOOL circulating=", Game.circulation_count(), " offerable=", offer, " items=", Game.items.size())
	_sync_bag_size()
	_start_wave(wave)
	if _args.has("--survxp"):
		for i in 8:
			scraps.append({"pos": player.position + Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-90.0, 90.0)), "xp": 4, "boss": false, "t": 0.0})
	if _args.has("--survdie"):
		player.hp = 1.0
	if _args.has("--survdienow"):
		get_tree().create_timer(0.6).timeout.connect(_die)
	if _args.has("--survpause"):
		get_tree().create_timer(0.6).timeout.connect(pause_game)
	if _args.has("--survbag"):
		get_tree().create_timer(0.6).timeout.connect(open_bag)
	if _args.has("--survkeytest"):
		# 升级选卡按键复现：合成 KEY_1/KEY_TAB/KEY_ESCAPE 实测 _unhandled_input 链路
		await get_tree().create_timer(1.0).timeout
		print("KEYTEST state0=", state, " pending=", pending_levels, " lv=", level)
		for c in _cards:
			print("KEYTEST card rarity=", c.get("rarity"), " kind=", str(c.get("kind","item")), " title=", c.get("title"))
		var ev := InputEventKey.new()
		ev.keycode = KEY_1
		ev.physical_keycode = KEY_1
		ev.pressed = true
		Input.parse_input_event(ev)
		await get_tree().create_timer(0.25).timeout
		print("KEYTEST after_1 state=", state, " pending=", pending_levels, " (pending 应减 1)")
		# 连按直到清空 pending
		for i in 4:
			if state != "levelup":
				break
			var ek := InputEventKey.new()
			ek.keycode = KEY_1
			ek.physical_keycode = KEY_1
			ek.pressed = true
			Input.parse_input_event(ek)
			await get_tree().create_timer(0.15).timeout
		print("KEYTEST drained state=", state, " (应 playing)")
		# 触发新升级 → 鼠标点选 → 再按键：复现“点选后按键失效”
		_gain_xp(30)
		await get_tree().create_timer(0.15).timeout
		print("KEYTEST reopen state=", state, " pending=", pending_levels)
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = Vector2(648, 510)   # 卡片 1 中心
		Input.parse_input_event(click)
		var rel := InputEventMouseButton.new()
		rel.button_index = MOUSE_BUTTON_LEFT
		rel.pressed = false
		rel.position = Vector2(648, 510)
		Input.parse_input_event(rel)
		await get_tree().create_timer(0.3).timeout
		print("KEYTEST after_click state=", state, " pending=", pending_levels, " (点选应 pending-1)")
		# 暂停面板按钮复测：进入 paused → 点击“继续”按钮位置
		pause_game()
		await get_tree().create_timer(0.15).timeout
		var resume_click := InputEventMouseButton.new()
		resume_click.button_index = MOUSE_BUTTON_LEFT
		resume_click.pressed = true
		resume_click.position = Vector2(960, 595)   # “继 续”按钮中心
		Input.parse_input_event(resume_click)
		var resume_rel := InputEventMouseButton.new()
		resume_rel.button_index = MOUSE_BUTTON_LEFT
		resume_rel.pressed = false
		resume_rel.position = Vector2(960, 595)
		Input.parse_input_event(resume_rel)
		await get_tree().create_timer(0.3).timeout
		print("KEYTEST resume_btn state=", state, " (应 playing)")
		print("KEYTEST done")
	if _args.has("--survhover"):
		await get_tree().create_timer(1.0).timeout
		get_viewport().warp_mouse(Vector2(648, 510))   # 卡片 1 中心，触发悬停高亮
	if _args.has("--survarmor"):
		# 护甲生效验证
		player.bag.auto_place("ar_plate_armor")
		player.rebuild()
		var hp0: float = player.hp
		var pool0: float = player.armor_pool
		player.hurt(40)
		print("ARMTEST pool0=", pool0, " hp0=", hp0, " -> after hurt(40): pool=", player.armor_pool, " hp=", player.hp, " (期望 pool-20 hp-20)")
		var aidx := 0
		for ai in player.bag.items.size():
			if str(player.bag.items[ai].get("id", "")) == "ar_plate_armor":
				aidx = ai
		var ita: Dictionary = player.bag.items[aidx]
		var ax := int(ita.get("x", 0))
		var ay := int(ita.get("y", 0))
		var acnt := maxi(1, int(ita.get("count", 1)))
		player.bag.remove_at(aidx, 0)
		var okp: bool = player.bag.place("ar_plate_armor", ax, ay, 1, acnt)
		var nrot := int(player.bag.items[aidx].get("rot", -1)) if aidx < player.bag.items.size() else -1
		print("ARMROT placed=", okp, " rot=", nrot, " (应 true/1)")
		# 消耗品堆叠角标验证：5 条绷带 → 应分 [3,2]
		for bi in 5:
			player.bag.auto_place("md_bandage")
		var badge_dbg := []
		for it2 in player.bag.items:
			if str(it2.get("id", "")) == "md_bandage":
				badge_dbg.append(maxi(1, int(it2.get("count", 1))))
		print("BADGE bandage stacks=", badge_dbg, " (应 [3,2]) total=", player.bag.count_id_total("md_bandage"), " (应 5)")
	if _args.has("--survsword"):
		# 调试：热能剑挥砍动画验证（blade=90° 的图标朝向修正）
		player.bag.auto_place("w_heat_sword")
		player.bag.auto_place("w_ak")
		player.bag.auto_place("w_smg")
		player.bag.auto_place("w_m870")
		player.bag.auto_place("w_svd")
		player.bag.auto_place("w_pdw")
		player.bag.auto_place("w_revolver")
		player.bag.auto_place("ex_grenade")
		player.bag.auto_place("ex_grenade")
		player.rebuild()
		player.rebuild()
		print("SWRD blade=", player.melee.get("d", {}).get("blade", "MISSING"), " icon=", player.melee.get("d", {}).get("icon", "MISSING"))
		# 近身放置一只慢速丧尸，保证挥砍持续触发
		var sw_e = preload("res://scripts/SurviveEnemy.gd").new()
		sw_e.position = player.position + Vector2(110, 0)
		add_child(sw_e)
		sw_e.setup("walker", 4000, 20, 2, false)
		enemies.append(sw_e)
	if _args.has("--survbagtest"):
		get_tree().create_timer(0.5).timeout.connect(open_bag)
		get_tree().create_timer(1.0).timeout.connect(close_bag)
		get_tree().create_timer(1.4).timeout.connect(func() -> void:
			print("BAGTEST state=", state, " overlay=", str(hud._overlay)))


var _prop_draws: Array = []
var _tex_grass: Texture2D
var _tex_forest: Texture2D


func _build_world() -> void:
	var cm := CanvasModulate.new()
	cm.color = Color(0.80, 0.86, 0.88)
	add_child(cm)
	_tex_grass = UI.tex("res://assets/art/terrain/grass.png")
	_tex_forest = UI.tex("res://assets/art/terrain/forest.png")
	# 场景装饰：复用搜打撤的树/岩石/箱/桶
	var props := ["rock_0", "rock_1", "bush_0", "bush_1", "bush_2", "dead_tree", "crate_0", "barrel_0"]
	var center := Vector2(W * 0.5, H * 0.5)
	var drng := RandomNumberGenerator.new()
	drng.seed = 20261113
	for i in 130:
		var p := Vector2(drng.randf_range(240.0, W - 240.0), drng.randf_range(240.0, H - 240.0))
		if p.distance_to(center) < 420.0:
			continue
		var tex2 := UI.tex("res://assets/art/props/%s.png" % str(props[i % props.size()]))
		if tex2 == null:
			continue
		var sc := drng.randf_range(0.34, 0.62)
		var sz := Vector2(float(tex2.get_width()), float(tex2.get_height())) * sc
		_prop_draws.append({"tex": tex2, "rect": Rect2(p - sz * 0.5, sz)})


func _build_camera() -> void:
	camera = Camera2D.new()
	camera.zoom = Vector2(1.15, 1.15)
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 8.0
	add_child(camera)
	camera.make_current()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	hud = preload("res://scripts/SurviveHud.gd").new()
	hud.raid = self
	layer.add_child(hud)


func _process(delta: float) -> void:
	hud.queue_redraw()
	camera.position = player.position if player != null else camera.position
	_shake = maxf(0.0, _shake - delta * 20.0)
	camera.offset = Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * _shake if _shake > 0.0 else Vector2.ZERO
	if state != "playing":
		return
	time += delta
	wave_t += delta
	if wave_t >= WAVE_LEN:
		_next_wave()
	if _args.has("--survauto"):
		var center := Vector2(W * 0.5, H * 0.5)
		var off: Vector2 = player.position - center
		var dir: Vector2 = Vector2(-off.y, off.x).normalized() if off.length() > 30.0 else Vector2(1, 0)
		if off.length() < 700.0:
			dir = (dir + off.normalized() * 0.9).normalized()
		elif off.length() > 700.0:
			dir = (dir - off.normalized() * 0.9).normalized()
		player.auto_move = dir
	elif Game.is_touch():
		var stick: Vector2 = touch_state["move"]
		player.auto_move = stick.normalized() if stick.length_squared() > 64.0 else Vector2.ZERO
	else:
		player.auto_move = Vector2.ZERO
	var mouse_world: Vector2 = get_global_mouse_position()
	var auto_aim := Game.is_touch() and not _args.has("--survauto")
	if _args.has("--survauto"):
		var near = nearest_enemy(player.position, 700.0)
		if near != null:
			mouse_world = (near.position as Vector2) + Vector2(0, -float(near.height) * 0.45)
	player.tick(delta, ARENA, mouse_world, auto_aim)
	_update_enemies(delta)
	_update_bullets(delta)
	_update_nades(delta)
	_update_scraps(delta)
	_update_drops(delta)
	_update_floats(delta)
	_spawn_loop(delta)
	if player.hp <= 0.0:
		_die()
		return
	if _args.has("--survlog"):
		_log_t += delta
		if _log_t >= 10.0:
			_log_t = 0.0
			var near_d := 9999.0
			for e in enemies:
				if is_instance_valid(e) and not e.dead:
					near_d = minf(near_d, player.position.distance_to(e.position))
			var g0 := {}
			if not player.guns.is_empty():
				g0 = player.guns[0]
			print("SURVLOG t=%.0f wave=%d hp=%.0f kills=%d lv=%d rows=%d enemies=%d near=%.0f bag=%d guns=%d shots=%d hits=%d mag=%d cd=%.2f rl=%.2f fps=%d" % [time, wave, player.hp, kills, level, player.bag.rows, enemies.size(), near_d, player.bag.items.size(), player.guns.size(), _dbg_shots, _dbg_hits, int(g0.get("mag", -1)), float(g0.get("cd", -1.0)), float(g0.get("reload_t", -1.0)), Engine.get_frames_per_second()])
			print("SURVCAPS 枪 %d/%d 近战 %d/%d 投掷 %d/%d 护甲 %d/%d" % [
				player.guns.size(), equip_cap("weapon"), player.melees.size(), equip_cap("melee"),
				_bag_type_count("explosive"), equip_cap("explosive"),
				_bag_type_count("armor"), equip_cap("armor")])


## 触屏输入：左下固定移动摇杆，右侧为背包和暂停。
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_reset_touch_move()
		_touch_bag_id = -1
		_bag_drag.clear()

func _reset_touch_move() -> void:
	touch_state["move_id"] = -1
	touch_state["move"] = Vector2.ZERO
	touch_state["btn"] = ""
	if player != null:
		player.auto_move = Vector2.ZERO

func _input(event: InputEvent) -> void:
	if not Game.is_touch() or state == "dead" or (is_instance_valid(main) and main.is_touch_help_open()):
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag) or hud == null:
		return
	var p: Vector2 = hud.get_global_transform_with_canvas().affine_inverse() * event.position
	if state == "bag" and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		_input_touch_bag(event, p)
		get_viewport().set_input_as_handled()
		return
	var st := touch_state
	if event is InputEventScreenTouch:
		if event.pressed:
			if _touch_btn_at(p) != "":
				st["btn"] = _touch_btn_at(p)
				if st["btn"] == "背包":
					if state == "bag":
						close_bag()
					elif state == "playing":
						open_bag()
				elif st["btn"] == "暂停":
					if state == "paused":
						resume_game()
					elif state == "playing":
						pause_game()
				return
			if p.distance_squared_to(TOUCH_MOVE_CENTER) <= TOUCH_MOVE_RADIUS * TOUCH_MOVE_RADIUS and int(st["move_id"]) < 0 and state == "playing":
				st["move_id"] = int(event.index)
				_touch_move_origin = p
				st["move"] = Vector2.ZERO
		else:
			if int(st["move_id"]) == int(event.index):
				_reset_touch_move()
			elif st["btn"] != "":
				st["btn"] = ""
	elif event is InputEventScreenDrag and int(st["move_id"]) == int(event.index):
		st["move"] = (p - _touch_move_origin).limit_length(TOUCH_MOVE_RADIUS)

func _input_touch_bag(event: InputEvent, p: Vector2) -> void:
	if event is InputEventScreenDrag:
		if event.index == _touch_bag_id and not _bag_drag.is_empty():
			touch_bag_pointer = p
			_bag_drag["moved"] = p.distance_to(_bag_drag["start"]) > 10.0 or _bag_drag["moved"]
		return
	if event.pressed:
		if _touch_bag_id >= 0:
			return
		for i in TOUCH_BAG_ACTIONS.size():
			if touch_bag_action_rect(i).has_point(p):
				match i:
					0: _use_at_cell(touch_bag_selection)
					1: _rotate_at(touch_bag_selection)
					2: _discard_at_cell(touch_bag_selection)
					3: _sort_bag()
					4: close_bag()
				touch_bag_selection = Vector2(-1.0, -1.0)
				return
		_touch_bag_id = event.index
		touch_bag_pointer = p
		_bag_press(p)
	elif event.index == _touch_bag_id:
		_touch_bag_id = -1
		if event.canceled:
			_bag_drag.clear()
		elif _bag_drag.get("moved", false):
			_bag_release(p)
			touch_bag_selection = Vector2(-1.0, -1.0)
		else:
			touch_bag_selection = p if not _bag_drag.is_empty() else Vector2(-1.0, -1.0)
			_bag_drag.clear()


func _touch_btn_at(p: Vector2) -> String:
	for b in [{"id": "背包", "c": Vector2(1600, 850)}, {"id": "暂停", "c": Vector2(1740, 850)}]:
		if (p - (b["c"] as Vector2)).length() <= 56.0:
			return str(b["id"])
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if state == "paused":
				resume_game()
			elif state == "playing":
				pause_game()
			elif state == "bag":
				close_bag()
			return
		if event.keycode == KEY_TAB:
			if state == "bag":
				close_bag()
			elif state == "playing":
				open_bag()
			return
		if state == "levelup" and (event.keycode == KEY_1 or event.keycode == KEY_2 or event.keycode == KEY_3):
			pick_card(event.keycode - KEY_1)
			return
		if state == "bag" and event.keycode == KEY_R:
			if not _bag_drag.is_empty():
				_bag_drag["rot"] = (int(_bag_drag.get("rot", 0)) + 1) % 4   # 拖拽中也可翻转
			else:
				_rotate_at_mouse()
			return
		if state == "bag" and event.keycode == KEY_G:
			_bag_drag.clear()
			_sort_bag()
			return
	if state == "bag" and event is InputEventMouseMotion and not _bag_drag.is_empty():
		var p: Vector2 = hud.get_global_transform_with_canvas().affine_inverse() * event.position
		if p.distance_to(_bag_drag.get("start", p)) > 10.0:
			_bag_drag["moved"] = true
	if state == "bag" and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Game.is_touch() and event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var p: Vector2 = hud.get_global_transform_with_canvas().affine_inverse() * event.position
		if event.pressed:
			_bag_press(p)
		else:
			_bag_release(p)
	if state == "bag" and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_discard_at_cell(hud.get_global_transform_with_canvas().affine_inverse() * event.position)


## 背包左键按下：抓取物品（物品仍留在模型里，仅记录拖拽状态）
func _bag_press(pos: Vector2) -> void:
	var cell := Vector2i(
		int(floor((pos.x - bag_origin().x) / BAG_CELL)),
		int(floor((pos.y - bag_origin().y) / BAG_CELL)))
	if cell.x < 0 or cell.y < 0 or cell.x >= bag_cols or cell.y >= bag_rows:
		return
	var idx := _item_at_cell(cell)
	if idx < 0:
		return
	var it: Dictionary = player.bag.items[idx]
	var origin_px := bag_origin() + Vector2(int(it.get("x", 0)), int(it.get("y", 0))) * BAG_CELL
	_bag_drag = {
		"idx": idx, "rot": int(it.get("rot", 0)),
		"offset": pos - origin_px, "start": pos, "moved": false,
	}


## 背包左键松开：拖动过 → 物品原点落到“鼠标-抓取偏移”所在格（对齐 InventoryUI 的 model.move）；
## 没拖动 → 使用该消耗品
func _bag_release(pos: Vector2) -> void:
	if _bag_drag.is_empty():
		return
	var idx := int(_bag_drag.get("idx", -1))
	var moved := bool(_bag_drag.get("moved", false))
	var rot := int(_bag_drag.get("rot", 0))
	var off: Vector2 = _bag_drag.get("offset", Vector2.ZERO)
	_bag_drag.clear()
	if idx < 0 or idx >= player.bag.items.size():
		return
	if not moved:
		_use_at_cell(pos)
		return
	var mm: Array = player.bag.mask_of(str(player.bag.items[idx].get("id", "")), rot)
	var w := 0
	for row in mm:
		w = maxi(w, str(row).length())
	var target := Vector2i(
		int(floor((pos.x - off.x - bag_origin().x) / BAG_CELL)),
		int(floor((pos.y - off.y - bag_origin().y) / BAG_CELL)))
	if target.x < 0 or target.y < 0 or target.x + w > bag_cols or target.y + mm.size() > bag_rows:
		if hud:
			hud.toast("放不下这里")
		return
	if player.bag.move(idx, target.x, target.y, rot):
		player.rebuild()
	else:
		if hud:
			hud.toast("这里放不下")


## 背包 R 键：翻转鼠标悬停的物品（原位旋转，放不下则提示）
func _rotate_at_mouse() -> void:
	_rotate_at(hud.get_local_mouse_position())

func _rotate_at(m: Vector2) -> void:
	var cell := Vector2i(
		int(floor((m.x - bag_origin().x) / BAG_CELL)),
		int(floor((m.y - bag_origin().y) / BAG_CELL)))
	if cell.x < 0 or cell.y < 0 or cell.x >= bag_cols or cell.y >= bag_rows:
		return
	var idx := _item_at_cell(cell)
	if idx < 0:
		return
	var it: Dictionary = player.bag.items[idx]
	var new_rot := (int(it.get("rot", 0)) + 1) % 4
	var x := int(it.get("x", 0))
	var y := int(it.get("y", 0))
	if player.bag.move(idx, x, y, new_rot):
		if hud:
			hud.toast("已翻转 %s" % str(Game.item(str(it.get("id", ""))).get("name", "")))
	elif hud:
		hud.toast("这里转不过来")


## 背包 G 键：自动整理（对齐搜打撤 auto_sort）
func _sort_bag() -> void:
	if player.bag.auto_sort():
		player.rebuild()
		if hud:
			hud.toast("已自动整理背包")


## 背包左键：使用恢复道具（医疗走持续回血通道，护甲补充直接恢复护甲池）
func _use_at_cell(screen_pos: Vector2) -> void:
	var cell := Vector2i(
		int(floor((screen_pos.x - bag_origin().x) / BAG_CELL)),
		int(floor((screen_pos.y - bag_origin().y) / BAG_CELL)))
	if cell.x < 0 or cell.y < 0 or cell.x >= bag_cols or cell.y >= bag_rows:
		return
	var idx := _item_at_cell(cell)
	if idx < 0:
		return
	var it: Dictionary = player.bag.items[idx]
	var d := Game.item(str(it.get("id", "")))
	var u = d.get("use", {})
	if typeof(u) != TYPE_DICTIONARY or not (u.has("heal") or u.has("armor")):
		if hud:
			hud.toast("%s 不可直接使用" % str(d.get("name", it.get("id", ""))))
		return
	if player.use_consumable(u):
		player.bag.remove_at(idx, 1)
		player.rebuild()
		if hud:
			hud.toast("使用 %s" % str(d.get("name", "")))
	else:
		if hud:
			if u.has("heal"):
				hud.toast("生命已满，暂不需要 %s" % str(d.get("name", "")))
			else:
				hud.toast("护甲已满，暂不需要 %s" % str(d.get("name", "")))


func _discard_at_cell(screen_pos: Vector2) -> void:
	var cell := Vector2i(
		int(floor((screen_pos.x - bag_origin().x) / BAG_CELL)),
		int(floor((screen_pos.y - bag_origin().y) / BAG_CELL)))
	if cell.x < 0 or cell.y < 0 or cell.x >= bag_cols or cell.y >= bag_rows:
		return
	var idx := _item_at_cell(cell)
	if idx < 0:
		return
	var it: Dictionary = player.bag.items[idx]
	var stack_n: int = maxi(1, int(it.get("count", 1)))
	player.bag.remove_at(idx, 1)
	player.rebuild()
	if hud:
		var left_n := stack_n - 1
		hud.toast("拆解 %s ×1%s" % [str(Game.item(str(it.get("id", ""))).get("name", it.get("id", ""))), ("（堆里还剩 %d 件）" % left_n) if left_n > 0 else ""])


func _item_at_cell(cell: Vector2i) -> int:
	for i in player.bag.items.size():
		var it: Dictionary = player.bag.items[i]
		var id := str(it.get("id", ""))
		var rot := int(it.get("rot", 0))
		var mask: Array = player.bag.mask_of(id, rot)
		var mx := cell.x - int(it.get("x", 0))
		var my := cell.y - int(it.get("y", 0))
		if my < 0 or my >= mask.size():
			continue
		var row := str(mask[my])
		if mx >= 0 and mx < row.length() and row[mx] == "#":
			return i
	return -1


# ---------------------------------------------------------------- 波次与刷怪
func _start_wave(w: int) -> void:
	wave = w
	wave_t = 0.0
	var steps := float(w - 1)
	var early := minf(steps, 4.0)
	var later := maxf(0.0, steps - early)
	# 首几波靠数量建立压力，之后血量和伤害的每波增量逐步收缓。
	var late_growth := later / (later + 16.0)
	var pace_growth := steps / (steps + 10.0)
	_spawn_interval = lerpf(1.45, 0.72, pace_growth)
	_spawn_t = _spawn_interval
	_enemy_hp_scale = 1.0 + early * 0.26 + late_growth * 4.10
	_enemy_damage_scale = 1.0 + early * 0.085 + late_growth * 1.25
	_enemy_speed_scale = 1.0 + pace_growth * 0.18
	_fast_enemy_speed_scale = 1.0 + late_growth * 0.08
	hud.banner("第 %d 波" % w, "尸潮正在聚集", UI.AMBER)
	Sfx.play("ui_confirm", -6.0)
	if w % 5 == 0:
		var ids := ["boss", "boss_origin", "boss_driller"]
		var bid := str(ids[int(w / 5.0 - 1.0) % ids.size()])
		var b = _spawn_enemy(bid, 1.0)
		if b:
			b.display_name = str(Game.enemy(bid).get("name", "守门人"))
			hud.banner("守门人出现", b.display_name, UI.RED)
	for i in mini(4 + floori(steps / 3.0), 8):
		_spawn_enemy(_pick_type(), 0.75)


func _next_wave() -> void:
	_start_wave(wave + 1)
	player.heal(5.0)


func _spawn_loop(delta: float) -> void:
	_spawn_t -= delta
	if _spawn_t > 0.0:
		return
	_spawn_t += _spawn_interval
	_spawn_enemy(_pick_type())


func _pick_type() -> String:
	var table := [["walker", 10.0]]
	if wave >= 2:
		table.append(["runner", 5.0 + wave * 0.4])
	if wave >= 3:
		table.append(["hound", 3.0 + wave * 0.3])
	if wave >= 4:
		table.append(["brute", 2.0 + wave * 0.25])
	if wave >= 6:
		table.append(["fatty", 1.5 + wave * 0.2])
	var total := 0.0
	for t in table:
		total += float(t[1])
	var roll := _rng.randf() * total
	for t in table:
		roll -= float(t[1])
		if roll <= 0.0:
			return str(t[0])
	return "walker"


func _spawn_enemy(type_id: String, hp_scale: float = 1.0):
	var is_boss := type_id.begins_with("boss")
	# 普通敌人留出一个名额，让守门人波次在尸群堆积时仍可登场。
	if enemies.size() >= (ENEMY_CAP if is_boss else ENEMY_CAP - 1):
		return null
	var d: Dictionary = Game.enemy(type_id)
	var e = preload("res://scripts/SurviveEnemy.gd").new()
	var wave_hp := lerpf(1.0, _enemy_hp_scale, 0.85) if is_boss else _enemy_hp_scale
	var ehp := float(d.get("hp", 70)) * hp_scale * wave_hp
	var esp := float(d.get("speed", 58)) * 1.22 * _enemy_speed_scale
	if is_boss:
		esp *= 0.82
	if type_id == "runner" or type_id == "hound":
		esp *= _fast_enemy_speed_scale
	var edm := float(d.get("dmg", 12)) * 1.05 * _enemy_damage_scale
	# 先入树再 setup：setup 里会 _build() 生成精灵与阴影。
	e.position = _spawn_pos()
	add_child(e)
	e.setup(type_id, ehp, esp, edm, is_boss)
	enemies.append(e)
	return e


func _spawn_pos() -> Vector2:
	var half := Vector2(960.0 / camera.zoom.x + 70.0, 540.0 / camera.zoom.y + 70.0)
	var p: Vector2 = player.position
	# 60% 在玩家前进方向的扇形内生成，形成前方拦截；其余沿用屏幕四边随机。
	if _rng.randf() < 0.20:
		var md: Vector2 = player.last_move_dir
		if md.length() < 0.1:
			md = Vector2.RIGHT
		var a := md.angle() + _rng.randf_range(-1.05, 1.05)
		var dist := minf(half.x, half.y) * _rng.randf_range(1.20, 1.50)
		p += Vector2.RIGHT.rotated(a) * dist
	else:
		match _rng.randi() % 4:
			0:
				p += Vector2(_rng.randf_range(-half.x, half.x), -half.y)
			1:
				p += Vector2(_rng.randf_range(-half.x, half.x), half.y)
			2:
				p += Vector2(-half.x, _rng.randf_range(-half.y, half.y))
			_:
				p += Vector2(half.x, _rng.randf_range(-half.y, half.y))
	return Vector2(clampf(p.x, ARENA.position.x + 20.0, ARENA.end.x - 20.0), clampf(p.y, ARENA.position.y + 20.0, ARENA.end.y - 20.0))


func _update_enemies(delta: float) -> void:
	for i in range(enemies.size() - 1, -1, -1):
		var e = enemies[i]
		if not is_instance_valid(e) or e.dead:
			enemies.remove_at(i)
			if is_instance_valid(e):
				e.queue_free()
			continue
		e.tick(delta, player.position)
		# 受击判定：以玩家贴图中心为圆心、大部分笼罩贴图的圆
		var pcenter: Vector2 = player.position + Vector2(0, -64.0)
		var ecenter: Vector2 = (e.position as Vector2) + Vector2(0, -float(e.height) * 0.45)
		if ecenter.distance_to(pcenter) < float(e.radius) + 46.0:
			if float(e.hit_cd) <= 0.0:
				e.hit_cd = 1.0
				player.hurt(float(e.dmg))
				# 受击反推：攻击者被轻微击退，双方模型错开不叠在一起
				var away: Vector2 = ((e.position as Vector2) - player.position).normalized()
				e.apply_knock(away, 150.0)


func nearest_enemy(from: Vector2, max_dist: float):
	var best = null
	var best_d := max_dist * max_dist
	for e in enemies:
		if not is_instance_valid(e) or e.dead:
			continue
		var d2: float = from.distance_squared_to(e.position)
		if d2 < best_d:
			best_d = d2
			best = e
	return best


# ---------------------------------------------------------------- 子弹与近战
func spawn_bullet(from: Vector2, dir: Vector2, dmg: float, pierce: int, crit: bool, max_range: float) -> void:
	_dbg_shots += 1
	bullets.append({
		"pos": from, "vel": dir * 1500.0, "dmg": dmg, "pierce": pierce,
		"crit": crit, "range_left": max_range, "hit": [],
	})


func enemy_hit_center(e) -> Vector2:
	return (e.position as Vector2) + Vector2(0, -float(e.height) * 0.45)


func enemy_hit_radius(e) -> float:
	return float(e.radius) + 14.0


## 求有限线段与敌人碰撞圆首次接触的距离。
func bullet_hit_distance(from: Vector2, direction: Vector2, travel: float, e) -> float:
	var offset := enemy_hit_center(e) - from
	var along := offset.dot(direction)
	var radius := enemy_hit_radius(e)
	var half_chord_sq := radius * radius - (offset.length_squared() - along * along)
	if half_chord_sq < 0.0:
		return -1.0
	var half_chord := sqrt(half_chord_sq)
	var entry := along - half_chord
	if along + half_chord < 0.0 or entry > travel:
		return -1.0
	return maxf(0.0, entry)


func melee_hit(center: Vector2, dir: Vector2, reach: float, arc_deg: float, dmg: float, knock: float = 0.0, stagger: float = 0.0) -> void:
	var half := deg_to_rad(arc_deg) * 0.5
	for e in enemies:
		if not is_instance_valid(e) or e.dead:
			continue
		var to: Vector2 = (e.position as Vector2) + Vector2(0, -float(e.height) * 0.45) - center
		if to.length() > reach + float(e.radius):
			continue
		if to.length() > 1.0 and absf(angle_difference(to.angle(), dir.angle())) > half:
			continue
		if knock > 0.0 and e.has_method("apply_knock"):
			e.apply_knock(to.normalized(), knock)
		if stagger > 0.0 and e.has_method("apply_stagger"):
			e.apply_stagger(stagger)
		_hit_enemy(e, dmg * 1.15, false)


func _update_bullets(delta: float) -> void:
	for i in range(bullets.size() - 1, -1, -1):
		var b: Dictionary = bullets[i]
		var from: Vector2 = b["pos"]
		var velocity: Vector2 = b["vel"]
		var travel := minf(float(b["range_left"]), velocity.length() * delta)
		var direction := velocity.normalized()
		b["range_left"] = float(b["range_left"]) - travel
		b["pos"] = from + direction * travel
		# 最后一帧只扫到射程终点。穿透按首次接触的距离从近到远结算。
		var frame_hits: Array = []
		for e in enemies:
			if not is_instance_valid(e) or e.dead or (b["hit"] as Array).has(e.get_instance_id()):
				continue
			var distance := bullet_hit_distance(from, direction, travel, e)
			if distance >= 0.0:
				frame_hits.append({"e": e, "distance": distance, "iid": e.get_instance_id()})
		frame_hits.sort_custom(func(a, other): return float(a["distance"]) < float(other["distance"]))
		for hit in frame_hits:
			(b["hit"] as Array).append(hit["iid"])
			_hit_enemy(hit["e"], float(b["dmg"]), bool(b["crit"]))
			b["pierce"] = int(b["pierce"]) - 1
			if int(b["pierce"]) <= 0:
				break
		if float(b["range_left"]) <= 0.0 or int(b["pierce"]) <= 0:
			bullets.remove_at(i)


func _hit_enemy(e, dmg: float, crit: bool) -> void:
	_dbg_hits += 1
	var real := dmg * (1.35 if crit else 1.0)   # 暴击倍率对齐搜打撤
	e.take_hit(real)
	fx.impact((e.position as Vector2) + Vector2(0, -float(e.height) * 0.45), Vector2.ZERO, false)
	fx.damage_number((e.position as Vector2) + Vector2(0, -float(e.height) * 0.9), int(round(real)), crit)
	if float(e.hp) <= 0.0:
		_kill_enemy(e)


func _kill_enemy(e) -> void:
	if e.dead:
		return
	e.dead = true
	kills += 1
	# 废料掉落：更强/更后波次的丧尸掉更多，随机追加奖励（可拿 2 个甚至更多）
	var _dn := 1
	if bool(e.boss):
		_dn = 6
	elif e.type_id in ["brute", "fatty"]:
		_dn = 3
	elif e.type_id == "hound":
		_dn = 2
	_dn += int(float(wave - 1) / 4.0)
	if _rng.randf() < 0.18:
		_dn += 1
	if _rng.randf() < 0.06:
		_dn += 1
	var _xp_each := maxi(1, int(round(float(e.xp) * (1.0 + 0.12 * float(wave - 1)) / float(_dn))))
	for _k in _dn:
		scraps.append({
			"pos": (e.position as Vector2) + Vector2(0, -20) + Vector2(_rng.randf_range(-30, 30), _rng.randf_range(-30, 30)),
			"xp": _xp_each, "boss": bool(e.boss), "t": 0.0,
		})
	if bool(e.boss):
		hud.banner("守门人倒下", "掉落一大把废料", UI.AMBER)
	# 恢复道具低概率掉落（医疗/护甲补充类），走地面磁吸拾取
	if randf() < (0.25 if bool(e.boss) else 0.04) and not _drop_pool.is_empty():
		# 按权重抽取：恢复量低的道具权重高
		var total_w := 0.0
		for dp in _drop_pool:
			total_w += float(dp["w"])
		var droll := _rng.randf() * total_w
		var dpick: String = str(_drop_pool[0]["id"])
		for dp in _drop_pool:
			droll -= float(dp["w"])
			if droll <= 0.0:
				dpick = str(dp["id"])
				break
		drops.append({
			"pos": (e.position as Vector2) + Vector2(0, -20) + Vector2(_rng.randf_range(-26, 26), _rng.randf_range(-26, 26)),
			"id": dpick,
			"t": 0.0,
		})
	fx.blood(e.position + Vector2(0, -float(e.height) * 0.5), Vector2.ZERO, bool(e.boss))
	fx.blood_pool(e.position + Vector2(0, -float(e.height) * 0.3))
	Sfx.play("zombie_die", -9.0, randf_range(0.9, 1.1))


# ---------------------------------------------------------------- 废料经验
func _update_scraps(delta: float) -> void:
	for i in range(scraps.size() - 1, -1, -1):
		var s: Dictionary = scraps[i]
		s["t"] = float(s["t"]) + delta
		var gp: Vector2 = s["pos"]
		var to: Vector2 = player.position + Vector2(0, -26.0) - gp
		var dist := to.length()
		var magnet := maxf(float(player.pickup), 540.0)
		if dist <= magnet and dist > 1.0:
			var pull := 90.0 + (magnet - dist) * 1.5
			s["pos"] = gp + to.normalized() * pull * delta
			gp = s["pos"]
			dist = to.length()
		if dist <= 34.0:
			scraps.remove_at(i)
			_gain_xp(int(s["xp"]))
			Sfx.play("pickup", -12.0, randf_range(0.95, 1.12))


func _update_nades(delta: float) -> void:
	for id in nade_cds.keys():
		nade_cds[id] = maxf(0.0, float(nade_cds[id]) - delta)
	for i in range(nades.size() - 1, -1, -1):
		var n: Dictionary = nades[i]
		var to: Vector2 = (n["target"] as Vector2) - (n["pos"] as Vector2)
		var step: float = float(n["speed"]) * delta
		if to.length() <= step:
			# 起爆：对齐搜打撤 explode（范围内目标受 0.8 倍伤害）
			var boom: Vector2 = n["target"]
			fx.explosion(boom, float(n["radius"]))
			shake(14.0)
			Sfx.play("intro_boom", -3.0, 0.9)
			for e in enemies:
				if not is_instance_valid(e) or e.dead:
					continue
				var ec: Vector2 = (e.position as Vector2) + Vector2(0, -float(e.height) * 0.45)
				if ec.distance_to(boom) <= float(n["radius"]):
					_hit_enemy(e, float(n["dmg"]) * 0.8, false)
			nades.remove_at(i)
			continue
		nades[i]["pos"] = (n["pos"] as Vector2) + to.normalized() * step

## 玩家投掷物自动投掷入口（SurvivePlayer.tick 调用）
func try_throw_nade(id: String, d: Dictionary) -> bool:
	if float(nade_cds.get(id, 0.0)) > 0.0:
		return false
	var ex: Dictionary = d.get("explosive", {})
	var target = null
	var best := 1.0e9
	for e in enemies:
		if not is_instance_valid(e) or e.dead:
			continue
		var dd: float = (e.position as Vector2).distance_to(player.position)
		if dd > float(ex.get("throw_range", 650.0)):
			continue
		if dd < best:
			best = dd
			target = e
	if target == null:
		return false
	nades.append({
		"pos": player.position + Vector2(0, -40.0),
		"target": (target.position as Vector2) + Vector2(0, -float(target.height) * 0.4),
		"dmg": float(ex.get("dmg", 60)) * (1.0 + float(player._eff("explosive_dmg"))),
		"radius": float(ex.get("radius", 120)) * (1.0 + float(player._eff("explosive_radius"))),
		"speed": 760.0,
	})
	nade_cds[id] = 4.0
	return true


func _update_floats(delta: float) -> void:
	for i in range(floats.size() - 1, -1, -1):
		var f: Dictionary = floats[i]
		f["t"] = float(f["t"]) - delta
		if float(f["t"]) <= 0.0:
			floats.remove_at(i)


func _gain_xp(n: int) -> void:
	xp += n
	while xp >= xp_need:
		xp -= xp_need
		level += 1
		var over := maxi(0, level - 10)
		xp_need = 5 + level * 4 + int(round(float(over * over) * 2.0))
		pending_levels += 1
		player.heal(5.0)
		_sync_bag_size()
	if pending_levels > 0 and state == "playing":
		_open_levelup()


func _open_levelup() -> void:
	if _args.has("--survauto"):
		while pending_levels > 0:
			pending_levels -= 1
			var pool := _roll_cards()
			# 确定性：优先补武器到上限，之后取第一件可用的非武器卡。
			# 避免纯随机选卡把「难度」变成抽卡运气（仅供自动压测）。
			var want_weapon: bool = player.guns.size() < equip_cap("weapon")
			var pick: Dictionary = {}
			for c in pool:
				if str(c.get("kind", "")) != "item":
					continue
				var cid := str(c.get("id", ""))
				var ct := str(Game.item(cid).get("type", ""))
				if want_weapon and ct == "weapon":
					pick = c
					break
				if pick.is_empty():
					pick = c
			if pick.is_empty():
				pick = pool[0]
			if _args.has("--survlog"):
				var pd := Game.item(str(pick.get("id", "")))
				print("SURVCARD lv=%d id=%s type=%s rarity=%s guns=%d/%d" % [
					level, str(pick.get("id", "")), str(pd.get("type", "")),
					str(pd.get("rarity", "")), player.guns.size(), equip_cap("weapon")])
			_apply_card(pick)
		state = "playing"
		return
	state = "levelup"
	_cards = _roll_cards()
	hud.show_cards(_cards)
	Sfx.play("ui_confirm", -5.0)


func _fits_in_bag(id: String) -> bool:
	var tm := InventoryModel.new(bag_cols, bag_rows)
	for it in player.bag.items:
		tm.place(str(it.get("id", "")), int(it.get("x", 0)), int(it.get("y", 0)), int(it.get("rot", 0)), int(it.get("count", 1)))
	return tm.auto_place(id)


## 升级卡：稀有度按等级封顶（低等级低稀有度），固定 1 把武器；武器满 6 把不再提供武器卡
func _roll_cards() -> Array:
	# 稀有度上限：1-2 级只到优秀，3-5 级稀有，6-8 级史诗，9 级起传说
	var cap := clampi(1 + int(float(level) / 3.0), 1, 4)
	var rar_idx := {"common": 0, "uncommon": 1, "rare": 2, "epic": 3, "legendary": 4}
	var wpool: Array = []
	var opool: Array = []
	var guns_n: int = player.guns.size()
	var armor_n := 0
	for _ai in player.bag.items:
		if str(Game.item(str(_ai.get("id", ""))).get("type", "")) == "armor":
			armor_n += 1
	for id in Game.items.keys():
		var sid := str(id)
		var d: Dictionary = Game.items[id]
		var typ := str(d.get("type", ""))
		if not ["weapon", "melee", "buff", "armor", "explosive"].has(typ):
			continue
		# 只拿搜打撤里真正流通、已经调过平衡的物品
		if not Game.circulating(sid):
			continue
		if not _fits_in_bag(sid):
			continue
		var rarity := str(d.get("rarity", "common"))
		if int(rar_idx.get(rarity, 0)) > cap:
			continue
		# 各类装备达上限后不再进入卡池（配件无上限）
		if typ == "weapon" and _bag_type_count("weapon") >= equip_cap("weapon"):
			continue
		if typ == "melee" and _bag_type_count("melee") >= equip_cap("melee"):
			continue
		if typ == "explosive" and _bag_type_count("explosive") >= equip_cap("explosive"):
			continue
		if typ == "armor" and _bag_type_count("armor") >= equip_cap("armor"):
			continue
		var entry := {"id": sid, "w": float(CARD_RARITY.get(rarity, 20.0))}
		if typ == "weapon" or typ == "melee":
			# 武器类刷新：稀有度权重随等级上移（低等级低稀有度为主，高等级高稀有度概率大增）
			var ri := int(rar_idx.get(rarity, 0))
			var shift := clampf(float(level) / 12.0, 0.0, 1.0)
			var w := float(CARD_RARITY.get(rarity, 20.0))
			if ri <= 1:
				w *= 1.0 - shift * 0.85
			else:
				w *= 1.0 + shift * 2.5
			entry["w"] = maxf(w, 0.5)
			wpool.append(entry)
		else:
			opool.append(entry)
	# 固定 1 把武器 + 2 张其他（池不足时互补）
	var out: Array = []
	var used := {}


	if wpool.is_empty() and opool.is_empty():
		return [{"kind": "scrap", "title": "废料补给", "desc": ["背包已满，直接换经验", "+30 废料经验"], "rarity": "common", "icon": "scrap"}]
	# 卡 1：武器（没有武器池时从其他池补）
	var first_pool := wpool if not wpool.is_empty() else opool
	# 槽 1 固定武器；槽 2/3 从全部合格池随机（也可能再出武器/近战等，超上限由拆解闸处理）
	var allpool := []
	allpool.append_array(wpool)
	allpool.append_array(opool)
	var slots := [first_pool, allpool, allpool]
	var pick_fn := func(pool: Array) -> Dictionary:
		var total := 0.0
		for p in pool:
			total += float(p["w"])
		var roll := _rng.randf() * total
		var pick: Dictionary = pool[0]
		for p in pool:
			roll -= float(p["w"])
			if roll <= 0.0:
				pick = p
				break
		return pick
	var slot_i := 0
	for pool in slots:
		# 槽 2/3：40% 概率从武器池抽（让武器产出能跟上上限成长），其余全池随机
		var use_pool: Array = pool
		if slot_i > 0 and not wpool.is_empty() and _rng.randf() < 0.4:
			use_pool = wpool
		var tries := 0
		while tries < 24:
			tries += 1
			var pick: Dictionary = pick_fn.call(use_pool)
			var pid := str(pick["id"])
			if used.has(pid) or out.size() >= 3:
				continue
			used[pid] = true
			out.append(_card_for_item(pid))
			break
		slot_i += 1
	if out.is_empty():
		out.append({"kind": "scrap", "title": "废料补给", "desc": ["背包已满，直接换经验", "+30 废料经验"], "rarity": "common", "icon": "scrap"})
	return out


func _card_for_item(id: String) -> Dictionary:
	var d: Dictionary = Game.item(id)
	var typ := str(d.get("type", ""))
	var lines: Array = []
	var sub := ""
	if typ == "weapon":
		var w: Dictionary = d.get("weapon", {})
		var cls := str(w.get("class", "pistol"))
		var cls_cn := {"pistol": "手枪", "smg": "冲锋枪", "rifle": "步枪", "shotgun": "霰弹枪", "sniper": "狙击枪"}
		sub = str(cls_cn.get(cls, "枪械"))
		lines.append("伤害 %d · 射速 %d · 弹匣 %d" % [int(w.get("dmg", 0)), int(w.get("rpm", 0)), int(w.get("mag", 0))])
		lines.append("射程 %d · 弹丸 %d" % [int(w.get("range", 0)), int(w.get("pellets", 1))])
	elif typ == "melee":
		var m: Dictionary = d.get("melee", {})
		sub = "近战"
		lines.append("伤害 %d · 范围 %d · 弧 %d°" % [int(m.get("dmg", 0)), int(m.get("range", 0)), int(m.get("arc", 0))])
		lines.append("冷却 %.2f 秒" % float(m.get("cd", 0.5)))
		if float(m.get("knock", 0.0)) > 0.0:
			lines.append("击退 %.0f" % float(m.get("knock", 0.0)))
	elif typ == "armor":
		sub = "护甲"
		lines.append("护甲值 %d" % int(d.get("armor", 0)))
		var asm := float(d.get("speed_mul", 1.0))
		if not is_equal_approx(asm, 1.0):
			lines.append("移速 %+d%%" % int(round((asm - 1.0) * 100.0)))
		var aet := str(d.get("effect_text", ""))
		if aet != "" and not lines.has(aet):
			lines.append(aet)
	elif typ == "explosive":
		var exd: Dictionary = d.get("explosive", {})
		sub = "投掷物 · 自动投掷"
		lines.append("伤害 %d · 半径 %d" % [int(exd.get("dmg", 0)), int(exd.get("radius", 0))])
		lines.append("每 4 秒自动投掷")
	elif typ == "med" or typ == "consumable":
		sub = "消耗品 · 自动使用"
		lines.append(str(d.get("use_text", "自动使用")))
	else:
		sub = "配件 / 饰品"
		var e := Game.effect_summary(d)
		for part in str(e).split(" / "):
			if str(part).strip_edges() != "":
				lines.append(str(part))
		if lines.is_empty():
			lines.append("提供被动加成")
	return {
		"kind": "item", "id": id, "title": str(d.get("name", id)), "sub": sub,
		"desc": lines, "rarity": str(d.get("rarity", "common")),
		"icon": str(d.get("icon", "")),
	}


func pick_card(i: int) -> void:
	if state != "levelup" or i < 0 or i >= _cards.size():
		return
	_apply_card(_cards[i])
	pending_levels = maxi(0, pending_levels - 1)
	hud.hide_cards()
	if _over_type != "":
		# 超上限：停在拆解背包；拆解完成后再继续剩余的升级选择
		state = "playing"
		open_bag()
		Sfx.play("ui_place", -4.0)
		return
	if pending_levels > 0:
		_open_levelup()
	else:
		state = "playing"
	Sfx.play("ui_place", -4.0)


func _apply_card(card: Dictionary) -> void:
	if str(card.get("kind", "")) == "scrap":
		_gain_xp(30)
		return
	var id := str(card.get("id", ""))
	if id == "":
		return
	var placed: bool = player.bag.auto_place(id)
	if not placed:
		_gain_xp(20)
		return
	player.rebuild()
	if hud:
		hud.toast("已放入背包：%s" % str(Game.item(id).get("name", id)))
	# 装备上限随等级：超出则强制打开背包拆解，拆完才能继续
	var ctyp := str(Game.item(id).get("type", ""))
	if str(card.get("kind", "")) == "item" and ["weapon", "melee", "explosive", "armor"].has(ctyp) \
			and _bag_type_count(ctyp) > equip_cap(ctyp):
		_over_type = ctyp
		if hud:
			hud.toast("%s超过上限（%d/%d），请拆解多余装备"
				% [Game.type_name(ctyp), _bag_type_count(ctyp), equip_cap(ctyp)])


# ---------------------------------------------------------------- 状态
func open_bag() -> void:
	if state != "playing":
		return
	_reset_touch_move()
	touch_bag_selection = Vector2(-1.0, -1.0)
	state = "bag"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Sfx.ui("click")


func close_bag() -> void:
	if state != "bag":
		return
	for _ct in ["weapon", "melee", "explosive", "armor"]:
		if _bag_type_count(_ct) > equip_cap(_ct):
			if hud:
				hud.toast("%s超过上限（%d/%d）：请拆解多余装备" % [Game.type_name(_ct), _bag_type_count(_ct), equip_cap(_ct)])
			Sfx.ui("error")
			return
	_over_type = ""
	_touch_bag_id = -1
	_bag_drag.clear()
	if pending_levels > 0:
		_open_levelup()   # 拆解完成：继续排队中的升级选择
	else:
		state = "playing"
	Sfx.ui("click")


func pause_game() -> void:
	if state != "playing":
		return
	_reset_touch_move()
	state = "paused"
	hud.show_pause()
	Sfx.ui("click")


func resume_game() -> void:
	if state != "paused":
		return
	state = "playing"
	hud.hide_pause()
	Sfx.ui("click")


func _die() -> void:
	if state == "dead":
		return
	state = "dead"
	if _args.has("--survlog"):
		print("SURVDIE t=%.1f wave=%d kills=%d lv=%d bag=%d" % [time, wave, kills, level, player.bag.items.size()])
	Sfx.play("jingle_defeat", -6.0)
	hud.show_result({
		"time": time, "wave": wave, "kills": kills, "level": level,
		"bag": player.bag.items.size(), "guns": player.guns.size(),
	})


func restart_game() -> void:
	main.start_survive()


func back_to_title() -> void:
	main.goto_title()


func shake(a: float) -> void:
	_shake = maxf(_shake, a)


func flash_damage(a: float) -> void:
	_damage_flash = maxf(_damage_flash, a)
	hud.flash_damage(a)


func damage_flash() -> float:
	return _damage_flash


## 可掉落的恢复道具池：医疗（heal）/护甲补充（armor），来自搜打撤流通物品
func _build_drop_pool() -> void:
	_drop_pool.clear()
	for id in Game.items.keys():
		var sid := str(id)
		var d: Dictionary = Game.items[id]
		var typ := str(d.get("type", ""))
		if typ != "med" and typ != "consumable":
			continue
		var u = d.get("use", {})
		if typeof(u) != TYPE_DICTIONARY or not (u.has("heal") or u.has("armor")):
			continue
		if not Game.circulating(sid):
			continue
		# 权重与恢复量成反比：恢复量高的道具更难掉落
		var value: float = maxf(1.0, float(u.get("heal", u.get("armor", 0.0))))
		_drop_pool.append({"id": sid, "w": 80.0 / value})


## 恢复道具掉落物：磁吸拾取进背包（背包满则留在地上）
func _update_drops(delta: float) -> void:
	for i in range(drops.size() - 1, -1, -1):
		var dr: Dictionary = drops[i]
		dr["t"] = float(dr["t"]) + delta
		var to: Vector2 = player.position + Vector2(0, -26.0) - (dr["pos"] as Vector2)
		var dist := to.length()
		var magnet := maxf(float(player.pickup), 60.0)
		if dist <= magnet and dist > 1.0:
			dr["pos"] = (dr["pos"] as Vector2) + to.normalized() * (110.0 + (magnet - dist) * 1.2) * delta
			to = player.position + Vector2(0, -26.0) - (dr["pos"] as Vector2)
			dist = to.length()
		if dist <= 34.0:
			var iid := str(dr["id"])
			if player.bag.auto_place(iid):
				player.rebuild()
				hud.toast("拾取 %s" % str(Game.item(iid).get("name", iid)))
				drops.remove_at(i)


# ---------------------------------------------------------------- 场景绘制（地面）
func _draw() -> void:
	for x in range(-256, int(W) + 256, 256):
		for y in range(-256, int(H) + 256, 256):
			var edge := x < 180 or x > W - 180 or y < 180 or y > H - 180
			var tex := _tex_forest if edge else _tex_grass
			if tex:
				draw_texture_rect(tex, Rect2(x, y, 256, 256), false, Color(1, 1, 1, 1.0 if edge else 0.94))
	for p in _prop_draws:
		draw_texture_rect(p["tex"], p["rect"], false, Color(1, 1, 1, 0.96))
	draw_rect(Rect2(0, 0, W, 70), Color(0.10, 0.09, 0.07, 0.85))
	draw_rect(Rect2(0, H - 70, W, 70), Color(0.10, 0.09, 0.07, 0.85))
	draw_rect(Rect2(0, 0, 70, H), Color(0.10, 0.09, 0.07, 0.85))
	draw_rect(Rect2(W - 70, 0, 70, H), Color(0.10, 0.09, 0.07, 0.85))
