extends Node2D
## 战局：生成地图、玩家、感染者、搜刮点、撤离流程与结算。

signal setup_finished
const BUILD_SLICE_USEC := 7000
var build_incrementally := false
var main: Node
var preview := false
var training_mode := false
var overflow_items: Array = []   # 出击背包中因格子摆放顺序未能放入的物品，结算时仍算携带
var attach_overflow: Array = []  # 配件槽放不下的配件，撤离时仍保留
var start_supplies: Array = []
var layout: Dictionary = {}

var world: Node2D
var decals: Node2D
var fx: Node
var projectile_root: Node2D
var camera: Camera2D
var player: Node
var hud: Control
var inventory_ui: Control
var model: InventoryModel
var attachment_model: InventoryModel

var zombies: Array = []
const ZOMBIE_BUCKET_SIZE := 96.0
var _zombie_buckets: Dictionary = {}
var _max_zombie_radius := 0.0
var loot_nodes: Array = []
const ZOMBIE_CAP := 90   # 同屏丧尸上限（存活数）
# 稀有度权重：普通 [54,26,12,6,2]；困难保留原始 [40,28,18,10,4]（稀有及以上 32% > 普通 20%）。
const RARITY_WEIGHTS := {
	"common": 40.0,
	"uncommon": 28.0,
	"rare": 18.0,
	"epic": 10.0,
	"legendary": 4.0,
}
const RARITY_WEIGHTS_NORMAL := {
	"common": 54.0,
	"uncommon": 26.0,
	"rare": 12.0,
	"epic": 6.0,
	"legendary": 2.0,
}
# Boss 军需箱排除表见 Game.BOSS_LOOT_EXCLUDE（与物品流通判定共用）。
var boss: Node = null
var boss_spawned := false
var boss_killed := false
var vision_cone: Node2D = null   # 视野锥：锥外丧尸隐藏，移动时给方向提醒
var touch_controls: Control = null  # 移动端触屏控制层
var _force_events := false       # --forceevent：调试用，稳定触发全部随机事件

var time_left := 480.0
var raid_time := 0.0
var kills := 0
var game_over := false
var result_shown := false
var _explore_start := 0.0
var _failure_committed := false   # 失败结算已提交：死亡演出期间退出/放弃不会二次或漏结算
var _failure_info: Dictionary = {}
var extracting := false
var extract_left := 6.0
var extract_total := 6.0

var _shake_amt := 0.0
var _wave_t := 85.0   # 首波尸潮延后：开局 85 秒纯搜刮窗口
var _extract_spawn_t := 0.0
var _hold_target: Node = null
var _hold_t := 0.0
var _bonus_scrap := 0
var _lockdown_t := 0.0
var _lockdown_warned := false
var _ambient_t := 6.0
var _fog: Array = []
var _loot_open: Node = null
var _args: PackedStringArray = PackedStringArray()
var _pellet_log: Array = []   # 调试：最近弹丸偏角（弧度，相对瞄准线）

func note_pellet(dev: float) -> void:
	if _pellet_log.size() < 400:
		_pellet_log.append(dev)
var _visited: Dictionary = {}

## --pathtest / --pathtest=N 参数识别（has() 是精确匹配，带 = 值时需前缀判断）
static func _pt_matches(args: Array) -> int:
	for a in args:
		var sa := str(a)
		if sa == "--pathtest":
			return 40
		if sa.begins_with("--pathtest="):
			return maxi(1, int(sa.split("=")[1]))
	return 0

## 附近有可交互物（容器 / 撤离区），供触屏交互键自动显隐
var interact_available := false

func _ready() -> void:
	_explore_start = Game.explore_exp
	if build_incrementally:
		process_mode = Node.PROCESS_MODE_DISABLED
	randomize()
	_args = OS.get_cmdline_user_args()
	var forced_seed := 0
	for a in _args:
		if a.begins_with("--seed="):
			forced_seed = int(a.split("=")[1])
	if not training_mode:
		if preview:
			layout = MapData.preview_layout()
		else:
			layout = MapData.generate(forced_seed if forced_seed != 0 else randi(), Game.difficulty)
	if build_incrementally:
		await get_tree().process_frame
	await _build_world()
	_build_ui()
	# 移动端触屏控制：触屏设备自动启用（桌面不受影响）；--touch 强制调试。
	if Game.is_touch() or _args.has("--touch"):
		var tl := CanvasLayer.new()
		tl.layer = 30  # 盖在 HUD(20) 之上
		add_child(tl)
		touch_controls = preload("res://scripts/TouchControls.gd").new()
		touch_controls.raid = self
		tl.add_child(touch_controls)
	# 视野锥：preview 模式下默认禁用（保证截图/调试看到全场），--cone 可强制开启。
	vision_cone = preload("res://scripts/VisionCone.gd").new()
	vision_cone.raid = self
	vision_cone.enabled = (not preview) or _args.has("--cone")
	world.add_child(vision_cone)
	if _args.has("--forceevent"):
		_force_events = true
	if _args.has("--mapstat"):
		var exd: float = (layout.get("extract", Vector2.ZERO) as Vector2).distance_to(layout.get("spawn", Vector2.ZERO))
		var bd: float = (layout.get("boss_pos", Vector2.ZERO) as Vector2).distance_to(layout.get("spawn", Vector2.ZERO))
		var mil := 0
		for l3 in layout.get("loot_spots", []):
			if str(l3.get("type", "")) == "military":
				mil += 1
		print("MAPSTAT seed=", int(layout.get("seed", 0)), " spawn_plot=", layout.get("spawn_plot"), " ex_plot=", layout.get("extract_plot"), " extract_dist=", int(exd), "m boss_dist=", int(bd),
			"m loot=", (layout.get("loot_spots", []) as Array).size(), " military=", mil,
			" enemies=", (layout.get("enemy_spots", []) as Array).size(), " buildings=", (layout.get("buildings", []) as Array).size())
		# 同种子下按难度重新生成，核对容器削减比例（普通 75% / 困难 90%）。
		for dd in [0, 1]:
			var dl: Dictionary = MapData.generate(int(layout.get("seed", 0)), int(dd))
			var dmil := 0
			for l4 in dl.get("loot_spots", []):
				if str(l4.get("type", "")) == "military":
					dmil += 1
			print("MAPSTAT_DIFF danger=", int(dd), " loot=", (dl.get("loot_spots", []) as Array).size(),
				" military=", dmil, " buildings=", (dl.get("buildings", []) as Array).size())
	var _jn := 0
	var _sl := 0
	var _el := 0
	for _pp in (layout.get("props", []) as Array):
		if bool(_pp.get("junction", false)):
			_jn += 1
	for _l5 in (layout.get("loot_spots", []) as Array):
		var _lp5: Vector2 = _l5.get("pos", Vector2.ZERO)
		if MapData.plot_rect((layout["spawn_plot"] as Vector2i).x, (layout["spawn_plot"] as Vector2i).y).has_point(_lp5):
			_sl += 1
		if MapData.plot_rect((layout["extract_plot"] as Vector2i).x, (layout["extract_plot"] as Vector2i).y).has_point(_lp5):
			_el += 1
	print("MAPSTAT_CHECK junction_blocks=", _jn, " spawn_loot=", _sl, " extract_loot=", _el, " (后两项应 0)")
	_roll_random_events()
	Sfx.music("raid", -11.0)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	get_tree().paused = false
	if training_mode:
		setup_finished.emit()
		return
	hud.banner("进入封锁区", "搜刮 / 交火 / 撤离", UI.INK)
	hud.log("行动开始。目标：搜刮物资，活着抵达撤离点。", "info")
	hud.log("地图种子 #%d / 6×5 地块随机组合" % int(layout.get("seed", 0)), "info")
	hud.log("封锁倒计时 08:00。死亡丢失背包与当前装备，仓库保留。", "info")
	if build_incrementally:
		process_mode = Node.PROCESS_MODE_INHERIT
	setup_finished.emit()
	await get_tree().process_frame
	if preview:
		get_viewport().warp_mouse(Vector2(1120, 540))

	if _args.has("--uniquetest"):
		# 专属（含配件 buff 类）上架验证：200 次刷新统计各 NPC 专属上架率
		var found := {}
		for i in 200:
			Game.refresh_vendors()
			for nid in Game.npcs.keys():
				for uid in Game.vendor_uniques(str(nid)):
					found[uid] = int(found.get(uid, 0)) + 1
		for uid in found:
			print("UNIQ ", uid, " ", found[uid])
	if _args.has("--crashtest"):
		# 商店稀有度刷新统计：史诗 60%/传说 30% 的上架率验证
		var show := 0
		var epic_n := 0
		var epic_total := 0
		var leg_n := 0
		var leg_total := 0
		for i in 200:
			Game.refresh_vendors()
			for nid in Game.npcs.keys():
				var list: Array = Game.vendor_common(str(nid))
				var base: Array = Game.npcs[nid].get("shop", [])
				for pid in base:
					var r := str(Game.item(str(pid)).get("rarity", "common"))
					var on := list.has(str(pid))
					if r == "epic":
						epic_total += 1
						epic_n += 1 if on else 0
					elif r == "legendary":
						leg_total += 1
						leg_n += 1 if on else 0
					elif show < 3 and r == "rare" and not on:
						print("SHOPCHECK rare missing ", pid)
						show += 1
		print("SHOPSTATS epic_rate=", float(epic_n) / maxf(1, epic_total), " legendary_rate=", float(leg_n) / maxf(1, leg_total))
	if _args.has("--crashtest"):
		# 触屏全路径复现：开背包→关闭→交互键→再开，全部在 forcetouch 下
		await get_tree().create_timer(0.3).timeout
		print("CT begin emulate=", Input.emulate_mouse_from_touch)
		open_inventory()
		await get_tree().create_timer(0.3).timeout
		print("CT opened ", inventory_ui.visible, " emulate=", Input.emulate_mouse_from_touch)
		inventory_ui.close()
		await get_tree().create_timer(0.3).timeout
		print("CT closed emulate=", Input.emulate_mouse_from_touch)
		Input.action_press("interact")
		await get_tree().create_timer(0.15).timeout
		Input.action_release("interact")
		await get_tree().create_timer(0.3).timeout
		print("CT interact done")
		# —— 触摸事件级测试：手指把背包第一件武器拖到主武器槽 ——
		open_inventory()
		await get_tree().create_timer(0.3).timeout
		# 预览出击的初始背包可能没有枪，先塞一把再测触摸换装。
		if not model.items.any(func(x): return str(Game.item(str(x.get("id", ""))).get("type", "")) == "weapon"):
			model.auto_place("w_ak")
		var bag_w := ""
		var bag_pos := Vector2.ZERO
		for i in model.items.size():
			var it: Dictionary = model.items[i]
			if str(Game.item(str(it.get("id", ""))).get("type", "")) == "weapon":
				bag_w = str(it.get("id", ""))
				var cell := Vector2(int(it.get("x", 0)), int(it.get("y", 0)))
				bag_pos = Vector2(80, 300) + cell * 56.0 + Vector2(28, 28)
				break
		print("CT touch-drag bag_w=", bag_w, " from=", bag_pos)
		# 合成 ScreenTouch 在无头环境不会经过引擎的触摸→鼠标模拟，也不保证走到 _input，
		# 这里直接喂给 UI 的独立触摸通道（真实触屏走的就是 _touch_event）。
		var dn := InputEventScreenTouch.new()
		dn.index = 7
		dn.pressed = true
		dn.position = bag_pos
		inventory_ui._touch_event(dn)
		await get_tree().process_frame
		var dg := InputEventScreenDrag.new()
		dg.index = 7
		dg.position = bag_pos + Vector2(600, -60)
		inventory_ui._touch_event(dg)
		await get_tree().process_frame
		var up := InputEventScreenTouch.new()
		up.index = 7
		up.pressed = false
		up.position = Vector2(710, 350)   # 主武器槽（局部 570..850, 296..408 中心）
		inventory_ui._touch_event(up)
		print("CT mid drag_kind=", inventory_ui.drag_kind, " idx=", inventory_ui.drag_index, " item=", inventory_ui.drag_item.get("id", ""), " slot=", inventory_ui._equip_slot_at(Vector2(710, 350)))
		await get_tree().process_frame
		await get_tree().process_frame
		var equipped := str(player.weapon.get("id", "")) == bag_w
		print("CT touch-drag equipped=", equipped, " weapon=", player.weapon.get("id", ""))
		print("CT touch-drag bag_count_w=", model.items.size())
		inventory_ui.close()
		await get_tree().create_timer(0.2).timeout
		print("CT end")
	if _args.has("--taketestr"):
		# P1 验收：拾取按最近来源扣减；320px 内 A/B 两堆耗尽，范围外(900px)同名堆永不被扣
		await get_tree().create_timer(0.4).timeout
		var pp: Vector2 = player.global_position
		var pa = _spawn_loot("supply", pp + Vector2(100, 0))
		pa.searched = true
		pa.display_name = "丢弃的物品"
		pa.items = ["medkit", "medkit"]
		var pb = _spawn_loot("supply", pp + Vector2(280, 0))
		pb.searched = true
		pb.display_name = "丢弃的物品"
		pb.items = ["medkit"]
		var pc = _spawn_loot("supply", pp + Vector2(900, 0))
		pc.searched = true
		pc.display_name = "丢弃的物品"
		pc.items = ["medkit"]
		take_ground_item("medkit")
		print("TAKETEST 最近优先A=", (pa.items as Array).size() == 1, " B不动=", (pb.items as Array).has("medkit"), " 范围外不动=", (pc.items as Array).has("medkit"))
		take_ground_item("medkit")
		print("TAKETEST A取空=", pa.items.is_empty())
		take_ground_item("medkit")
		print("TAKETEST B取空=", pb.items.is_empty())
		take_ground_item("medkit")
		print("TAKETEST 范围外永不被扣=", (pc.items as Array).has("medkit"))
		var m1 = _spawn_loot("supply", pp + Vector2(60, 30))
		m1.searched = true
		m1.display_name = "丢弃的物品"
		m1.items = ["stim"]
		var m2 = _spawn_loot("supply", pp + Vector2(140, -20))
		m2.searched = true
		m2.display_name = "丢弃的物品"
		m2.items = ["stim"]
		_consolidate_dropped_nodes()
		take_ground_item("stim")
		take_ground_item("stim")
		print("TAKETEST 合并堆取空=", m1.items.is_empty() and bool(m2.depleted))
		get_tree().quit()
		return
	if _args.has("--inv"):
		var demo_l := _spawn_loot("military", player.global_position + Vector2(95, -10))
		await get_tree().create_timer(0.35).timeout
		open_loot(demo_l)
		await get_tree().create_timer(0.2).timeout
		get_viewport().warp_mouse(Vector2(240, 820))
		if _args.has("--take"):
			await get_tree().create_timer(0.3).timeout
			inventory_ui._take_tray(0)
			await get_tree().create_timer(0.2).timeout
			inventory_ui._take_tray(0)
		elif _args.has("--reopen"):
			await get_tree().create_timer(0.3).timeout
			inventory_ui._take_tray(0)
			await get_tree().create_timer(0.2).timeout
			inventory_ui.close()
			await get_tree().create_timer(0.25).timeout
			open_loot(demo_l)
			await get_tree().create_timer(0.25).timeout
			get_viewport().warp_mouse(Vector2(240, 820))
		elif _args.has("--discard"):
			await get_tree().create_timer(0.3).timeout
			inventory_ui._discard_index(0)
			await get_tree().create_timer(0.25).timeout
			inventory_ui.close()
			await get_tree().create_timer(0.25).timeout
			if loot_nodes.size() > 0:
				open_loot(loot_nodes[loot_nodes.size() - 1])
			await get_tree().create_timer(0.2).timeout
			get_viewport().warp_mouse(Vector2(240, 820))
		elif _args.has("--dragout"):
			await get_tree().create_timer(0.3).timeout
			inventory_ui._discard_index(0)
			await get_tree().create_timer(0.25).timeout
			inventory_ui.close()
	elif _args.has("--bagdemo"):
		for id in ["w_antimateriel_rifle", "w_ak", "w_rail_pistol", "ar_plate_armor",
				"medkit", "ac_ammo_belt", "ac_iron_sight", "ac_drum_mag", "ac_long_barrel",
				"ex_grenade", "stimulant"]:
			model.auto_place(id)
		player.apply_inventory()
		await get_tree().create_timer(0.25).timeout
		open_inventory()
	elif _args.has("--bagrot"):
		model = InventoryModel.new()
		player.inventory = model
		model.place("w_smg", 0, 0, 1)
		model.place("w_ak", 2, 0, 0)
		model.place("ex_grenade", 6, 0, 1)
		model.place("w_machete", 0, 3, 1)
		model.place("stimulant", 2, 3, 0)
		model.place("medkit", 3, 3, 0)
		player.apply_inventory()
		await get_tree().create_timer(0.25).timeout
		open_inventory()
		if _args.has("--tooltip"):
			get_viewport().warp_mouse(Vector2(120, 360))
	elif _args.has("--clay"):
		# 调试：直接布防一枚已武装的阔剑地雷，观察内外圈
		await get_tree().create_timer(0.35).timeout
		var ex = preload("res://scripts/Explosive.gd").new()
		ex.setup(self, player.global_position + Vector2(200, -40), Vector2.RIGHT, Game.item("ex_claymore"))
		ex.armed = true
		world.add_child(ex)
		await get_tree().create_timer(1.2).timeout
	elif _args.has("--explosive"):
		for id in ["ex_grenade", "ex_pipe_bomb", "ex_dynamite", "ex_claymore", "medkit", "stimulant"]:
			model.auto_place(id)
		player.apply_inventory()
		_spawn_zombie("walker", player.global_position + Vector2(250, 0))
		player.aim = Vector2.RIGHT
		await get_tree().create_timer(0.35).timeout
		var ei: int = int(player.find_quick_item(3))
		if ei >= 0:
			player.throw_explosive(ei)
		await get_tree().create_timer(1.4).timeout
	elif _args.has("--switch"):
		model.auto_place("w_ak")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		player.switch_weapon()
		await get_tree().create_timer(0.25).timeout
		print("SWITCH ", player.weapon.get("name", ""), " mag=", player.mag_size, " ammo=", player.ammo, " spare=", player.mags_left)
	elif _args.has("--throwcharge"):
		model.auto_place("ex_grenade")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		Input.action_press("quick_3")
		player.start_throw_charge()
		await get_tree().create_timer(0.75).timeout
		print("THROW_CHARGE ", player.throw_charge, " dist=", player.throw_distance())
	elif _args.has("--equip"):
		model.auto_place("w_ak")
		model.auto_place("w_crowbar")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		var wi := -1
		for i in model.items.size():
			var iid := str(model.items[i].get("id", ""))
			if iid == "w_ak":
				wi = i
		print("EQUIP_WEAPON ", player.equip_weapon(wi), " -> ", player.weapon.get("name", ""))
		var mi2 := -1
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_crowbar":
				mi2 = i
				break
		print("EQUIP_MELEE ", player.equip_melee(mi2), " -> ", player.melee_weapon.get("name", ""))
	elif _args.has("--gunflip"):
		var gid := "w_ak" if _args.has("--ak") else "w_svd"
		model.auto_place(gid)
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == gid:
				player.equip_weapon(i)
				break
		await get_tree().create_timer(0.2).timeout
		get_viewport().warp_mouse(Vector2(220, 450) if _args.has("--left") else Vector2(1320, 450))
		await get_tree().create_timer(0.25).timeout
		print("GUNFLIP ", gid, " aim=", player.aim, " flip_h=", player._gun.flip_h, " flip_v=", player._gun.flip_v)
	elif _args.has("--draghold"):
		model.auto_place("w_ak")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.25).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_ak":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui.drag_offset = Vector2(30, 20)
				break
		get_viewport().warp_mouse(Vector2(400, 500))
		await get_tree().create_timer(0.35).timeout
		print("DRAG_HOLD target-green")
	elif _args.has("--rightequip"):
		var l3 = _spawn_loot("supply", player.global_position + Vector2(90, 0), true)
		if l3:
			l3.items_override = ["w_ak"]
			l3.search()
			open_loot(l3)
			await get_tree().create_timer(0.3).timeout
			var rr: InventoryModel = inventory_ui.right_model
			for i in rr.items.size():
				if str(rr.items[i].get("id", "")) == "w_ak":
					inventory_ui.drag_model = rr
					inventory_ui.drag_kind = "right"
					inventory_ui.drag_index = i
					inventory_ui.drag_item = rr.items[i].duplicate(true)
					inventory_ui.drag_rot = 0
					inventory_ui._finish_drag(Vector2(720, 418) if _args.has("--w2") else Vector2(720, 336))
					break
			await get_tree().create_timer(0.3).timeout
			print("RIGHT_EQUIP ", player.weapon.get("name", ""), " w2=", player.secondary_weapon.get("name", ""), " right=", rr.items.size(), " bag=", model.items.size())
	elif _args.has("--w2check"):
		print("W2_START ", player.weapon.get("name", ""), " / ", player.secondary_weapon.get("name", ""))
		player.switch_weapon()
		await get_tree().create_timer(0.2).timeout
		print("W2_SWAP ", player.weapon.get("name", ""), " / ", player.secondary_weapon.get("name", ""))
	elif _args.has("--dragfuzz"):
		model.auto_place("ac_laser_pointer")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.2).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "ac_laser_pointer":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui.drag_offset = Vector2(5, 5)
				break
		inventory_ui._finish_drag(Vector2(80, 300) + Vector2(8, 6) * 56 + Vector2(5, 5))
		await get_tree().create_timer(0.2).timeout
		for it in model.items:
			if str(it.get("id", "")) == "ac_laser_pointer":
				print("DRAG_FUZZ_BAG ", it)
		# 配件槽右下角边缘
		inventory_ui.drag_model = model
		inventory_ui.drag_kind = "bag"
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "ac_laser_pointer":
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				break
		inventory_ui.drag_rot = 0
		inventory_ui.drag_offset = Vector2(5, 5)
		inventory_ui._finish_drag(Vector2(570, 590) + Vector2(4, 3) * 52 + Vector2(5, 5))
		await get_tree().create_timer(0.2).timeout
		print("DRAG_FUZZ_ATTACH ", inventory_ui.attach_model.items)
	elif _args.has("--rot4"):
		var tm := InventoryModel.new()
		for r in 4:
			print("ROT_MASK ", r, " ", tm.mask_of("ac_iron_sight", r), " size=", tm.shape_of("ac_iron_sight"))
		model.auto_place("w_machine_pistol")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.2).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_machine_pistol":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui.drag_offset = Vector2(20, 20)
				break
		for k in 3:
			var ev := InputEventKey.new()
			ev.keycode = KEY_R
			ev.pressed = true
			inventory_ui._input(ev)
			print("ROT_KEY ", inventory_ui.drag_rot)
		inventory_ui._finish_drag(Vector2(80, 300) + Vector2(4, 2) * 56 + Vector2(20, 20))
		await get_tree().create_timer(0.2).timeout
		print("ROT_PLACED ", model.items)
	elif _args.has("--logstress"):
		for i in 12:
			hud.log("日志压力测试 %d" % i)
			await get_tree().create_timer(0.08).timeout
		await get_tree().create_timer(7.0).timeout
		for i in 6:
			hud.log("第二轮日志 %d" % i)
			await get_tree().create_timer(0.08).timeout
		print("LOG_STRESS_OK")
	elif _args.has("--deathstop"):
		var dz = _spawn_zombie("walker", player.global_position + Vector2(70, 0))
		dz.hp = 1
		dz.take_damage(9, Vector2.RIGHT, false)
		await get_tree().create_timer(0.2).timeout
		print("DEATH_STOP playing=", dz._sprite.is_playing(), " speed=", dz._sprite.speed_scale)
	elif _args.has("--quickdrop"):
		model.auto_place("medkit")
		model.auto_place("ex_grenade")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.2).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "medkit":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui.drag_offset = Vector2(20, 20)
				break
		inventory_ui._finish_drag(Vector2(650, 506))
		await get_tree().create_timer(0.15).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "ex_grenade":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui.drag_offset = Vector2(20, 20)
				break
		inventory_ui._finish_drag(Vector2(1010, 506))
		await get_tree().create_timer(0.15).timeout
		print("QUICK_DROP 1=", Game.quick_slot_id(1), " 3=", Game.quick_slot_id(3))
	elif _args.has("--equipdragout"):
		model.auto_place("w_ak")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_ak":
				player.equip_secondary(i)
				break
		player.apply_inventory()
		open_inventory()
		await get_tree().create_timer(0.2).timeout
		inventory_ui.drag_kind = "equip"
		inventory_ui.drag_slot = "secondary"
		inventory_ui.drag_item = player.secondary_weapon.duplicate(true)
		inventory_ui.drag_offset = Vector2(28, 28)
		inventory_ui._finish_drag(Vector2(80, 300) + Vector2(4, 2) * 56 + Vector2(20, 20))
		await get_tree().create_timer(0.2).timeout
		print("EQUIP_DRAG_OUT secondary=", player.secondary_weapon.get("name", ""), " bag=", model.items.size())
	elif _args.has("--uniquedemo"):
		for uid in ["uq_rina_watch", "uq_buddy_mitt", "uq_gordon_eod", "uq_nadia_rangefinder", "uq_victor_cigar"]:
			model.auto_place(uid)
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.2).timeout
	elif _args.has("--sorttest"):
		model.auto_place("w_ak")
		model.auto_place("medkit")
		model.auto_place("stim")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.2).timeout
		var before := model.items.duplicate(true)
		inventory_ui._sort_all()
		await get_tree().create_timer(0.15).timeout
		print("SORT_TEST before=", before.size(), " after=", model.items.size(), " items=", model.items)
	elif _args.has("--attachsave"):
		attachment_model.auto_place("ac_ap_pack")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		_succeed()
		await get_tree().create_timer(0.2).timeout
		print("ATTACH_SAVE ", Game.attachments, " stash_has=", Game.stash.has("ac_ap_pack"))
	elif _args.has("--attacht"):
		var fail1: Array = []
		for y in 3:
			for x in 4:
				var t1 := InventoryModel.new(4, 3)
				if not t1.place("ac_laser_pointer", x, y, 0):
					fail1.append([x, y, 0])
				var t2 := InventoryModel.new(4, 3)
				if not t2.place("ac_laser_pointer", x, y, 1):
					fail1.append([x, y, 1])
		var fail2: Array = []
		for rot in [0, 1]:
			for y in 3:
				for x in 4:
					var t3 := InventoryModel.new(4, 3)
					if not t3.place("ac_ap_pack", x, y, rot):
						fail2.append([x, y, rot])
		print("ATTACH_1X1_FAIL ", fail1)
		print("ATTACH_2X1_FAIL ", fail2)
		var badcell: Array = []
		for y in 3:
			for x in 4:
				var p: Vector2 = Vector2(570, 590) + Vector2(x + 0.5, y + 0.5) * 52
				var c: Vector2i = inventory_ui._cell_at(Vector2(570, 590), 52, p)
				if c != Vector2i(x, y):
					badcell.append([x, y, c])
		print("ATTACH_CELL_MAP_FAIL ", badcell)
		model.auto_place("ac_ap_pack")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.2).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "ac_ap_pack":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 1
				inventory_ui.drag_offset = Vector2(20, 20)
				break
		inventory_ui._finish_drag(Vector2(570, 590) + Vector2(2, 1) * 52 + Vector2(20, 20))
		await get_tree().create_timer(0.2).timeout
		print("ATTACH_UI ", inventory_ui.attach_model.items, " buff=", player.buffs.get("dmg", 0), "/", player.buffs.get("pierce", 0))
		if inventory_ui.attach_model.items.size() > 0:
			inventory_ui.drag_model = inventory_ui.attach_model
			inventory_ui.drag_kind = "attach"
			inventory_ui.drag_index = 0
			inventory_ui.drag_item = inventory_ui.attach_model.items[0].duplicate(true)
			inventory_ui.drag_rot = 0
			inventory_ui.drag_offset = Vector2(10, 10)
			inventory_ui._finish_drag(Vector2(570, 590) + Vector2(0, 0) + Vector2(10, 10))
			await get_tree().create_timer(0.2).timeout
			print("ATTACH_ROTATE ", inventory_ui.attach_model.items)
	elif _args.has("--armorslot"):
		# 调试：穿长词条护甲并打开背包，检查装备格文本换行
		await get_tree().create_timer(0.3).timeout
		player.armor_item = Game.item("uq_marcus_coat")
		player.max_armor = int(player.armor_item.get("armor", 0))
		player.armor = player.max_armor
		player.apply_inventory()
		open_inventory()
		await get_tree().create_timer(0.4).timeout
	elif _args.has("--armor"):
		model.auto_place("ar_helmet")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		var ai := -1
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "ar_helmet":
				ai = i
				break
		print("ARMOR_EQUIP ", player.equip_armor(ai), " name=", player.armor_item.get("name", ""), " max=", player.max_armor)
	elif _args.has("--secondary"):
		model.auto_place("w_ak")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		var si := -1
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_ak":
				si = i
				break
		print("SEC_EQUIP ", player.equip_secondary(si), " w2=", player.secondary_weapon.get("name", ""))
		player.switch_weapon()
		await get_tree().create_timer(0.2).timeout
		print("SEC_SWAP active=", player.weapon.get("name", ""), " w2=", player.secondary_weapon.get("name", ""))
	elif _args.has("--attach"):
		model.auto_place("ac_ammo_belt")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.25).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "ac_ammo_belt":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				break
		inventory_ui._finish_drag(Vector2(590, 610))
		await get_tree().create_timer(0.2).timeout
		print("ATTACH ", inventory_ui.attach_model.items.size(), " buff_mag=", player.buffs.get("mag", 0))
	elif _args.has("--groundtest"):
		model.auto_place("medkit")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.3).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "medkit":
				inventory_ui._discard_bag(i)
				break
		await get_tree().create_timer(0.3).timeout
		inventory_ui.close()
		await get_tree().create_timer(0.3).timeout
		open_inventory()
		await get_tree().create_timer(0.3).timeout
		print("GROUND ", inventory_ui.right_title, " items=", inventory_ui.right_model.items.size(), " nodes=", _ground_debug())
		inventory_ui.drag_model = inventory_ui.right_model
		inventory_ui.drag_kind = "right"
		inventory_ui.drag_index = 0
		inventory_ui.drag_item = inventory_ui.right_model.items[0].duplicate(true)
		inventory_ui.drag_rot = 0
		inventory_ui.drag_offset = Vector2(10, 10)
		inventory_ui._finish_drag(Vector2(100, 520))
		await get_tree().create_timer(0.25).timeout
		print("GROUND_TAKE bag=", model.items.size(), " right=", inventory_ui.right_model.items.size(), " nodes=", _ground_debug())
	elif _args.has("--groundloot"):
		model.auto_place("w_ak")
		player.apply_inventory()
		drop_item("w_ak")
		await get_tree().create_timer(0.2).timeout
		var gl = null
		for l in loot_nodes:
			if is_instance_valid(l) and str(l.display_name).begins_with("丢弃"):
				gl = l
				break
		if gl:
			open_loot(gl)
			await get_tree().create_timer(0.25).timeout
			print("GL_OPEN right=", inventory_ui.right_model.items.size(), " node=", gl.items)
			inventory_ui._take_right(0)
			await get_tree().create_timer(0.2).timeout
			inventory_ui.close()
			await get_tree().create_timer(0.2).timeout
			print("GL_TAKE bag=", model.items.size(), " node=", gl.items, " depleted=", gl.depleted)
	elif _args.has("--groundweapon"):
		model.auto_place("w_ak")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.25).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_ak":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui.drag_offset = Vector2(20, 20)
				break
		inventory_ui._finish_drag(Vector2(1180, 300) + Vector2(3, 1) * 50)
		await get_tree().create_timer(0.25).timeout
		print("GW_DROP bag=", model.items.size(), " right=", inventory_ui.right_model.items.size(), " nodes=", _ground_debug())
		inventory_ui.close()
		await get_tree().create_timer(0.25).timeout
		open_inventory()
		await get_tree().create_timer(0.25).timeout
		print("GW_REOPEN right=", inventory_ui.right_model.items.size(), " nodes=", _ground_debug())
		inventory_ui._take_right(0)
		await get_tree().create_timer(0.25).timeout
		print("GW_TAKE bag=", model.items.size(), " right=", inventory_ui.right_model.items.size(), " nodes=", _ground_debug())
	elif _args.has("--equipdrag"):
		model.auto_place("w_ak")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.3).timeout
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_ak":
				inventory_ui.drag_model = model
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = model.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				break
		inventory_ui._finish_drag(Vector2(720, 336))
		await get_tree().create_timer(0.3).timeout
		print("EQUIPDRAG ", player.weapon.get("name", ""))
	elif _args.has("--quick"):
		for id in ["medkit", "stimulant", "ex_grenade"]:
			model.auto_place(id)
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		print("QUICK_BEFORE ", model.items.size())
		player.use_quick_slot(1)
		await get_tree().create_timer(0.1).timeout
		player.use_quick_slot(2)
		await get_tree().create_timer(0.1).timeout
		print("QUICK_AFTER_12 ", model.items.size())
		player.use_quick_slot(3)
		await get_tree().create_timer(0.2).timeout
		print("QUICK_AFTER_3 ", model.items.size())
	elif _args.has("--questkill"):
		Game.accept_quest("gordon")
		player.invuln = 60.0
		player.aim = Vector2.RIGHT
		var qz = _spawn_zombie("walker", player.global_position + Vector2(62, 0))
		qz.hp = 1
		await get_tree().create_timer(0.2).timeout
		_ensure_melee_ready()
		player.aim = Vector2.RIGHT
		player.melee()
		await get_tree().create_timer(0.3).timeout
		print("QUEST_KILL progress=", Game.quest_progress("gordon"), " complete=", Game.quest_complete("gordon"))
	elif _args.has("--melee"):
		player.invuln = 60.0
		player.aim = Vector2.RIGHT
		if _args.has("--heatmelee"):
			# 热能剑挥砍朝向验证（blade=90° 图标）：连续挥砍便于连拍捕捉
			player.melee_weapon = player._flatten(Game.item("w_heat_sword"), "melee")
			for i in 10:
				player.aim = Vector2.RIGHT
				player.melee()
				await get_tree().create_timer(0.18).timeout
		var z = _spawn_zombie("walker", player.global_position + Vector2(62, 0))
		await get_tree().create_timer(0.25).timeout
		print("MELEE_BEFORE ", z.hp)
		_ensure_melee_ready()
		player.aim = Vector2.RIGHT
		player.melee()
		await get_tree().create_timer(0.1).timeout
		print("MELEE_AFTER ", z.hp)
	elif _args.has("--firetest"):
		# 武器熟练度验证：面前放丧尸连开数枪，打印手枪经验。
		var fg := ""
		for a in _args:
			if str(a).begins_with("--firegun="):
				fg = str(a).split("=")[1]
		if not fg.is_empty():
			if model.auto_place(fg):
				player.equip_weapon_id(fg)
		elif player.weapon.is_empty():
			if model.auto_place("w_m1911"):
				player.equip_weapon_id("w_m1911")
		player.aim = Vector2.RIGHT
		var fz = _spawn_zombie("walker", player.global_position + Vector2(60, 0))
		await get_tree().create_timer(0.2).timeout
		print("FIRE_BEFORE exp=", Game.weapon_exp, " preview=", preview)
		player.invuln = 999.0
		for i in 8:
			player.aim = Vector2.RIGHT
			player.try_fire()
			await get_tree().create_timer(0.25).timeout
		await get_tree().create_timer(0.3).timeout
		print("FIRE_AFTER exp=", Game.weapon_exp, " class=", player.weapon.get("class"))
		print("FIRE_TARGET hp=", (fz.hp if is_instance_valid(fz) else -1))
	elif _args.has("--swingtest"):
		# 冻结在挥砍中段，方便截图检查武器扫掠动画。
		player.aim = Vector2.RIGHT
		var sw := 0.12
		while is_instance_valid(player) and player.alive:
			player._slash_t = sw
			player._slash_range = float(player.melee_weapon.get("range", 118.0))
			player._slash_arc = float(player.melee_weapon.get("arc", 82.0))
			player.queue_redraw()
			await get_tree().process_frame
	elif _args.has("--mags"):
		model.auto_place("w_ak")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		player.switch_weapon()
		await get_tree().create_timer(0.2).timeout
		player.ammo = 1
		player.start_reload()
		await get_tree().create_timer(2.6).timeout
		print("RELOADED ammo=", player.ammo, " spare=", player.mags_left)
		player.mags_left = 0
		player.ammo = 1
		player.start_reload()
		print("NO_MAG reloading=", player.reloading)
	elif _args.has("--tipforce"):
		model.auto_place("w_smg")
		model.auto_place("medkit")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		open_inventory()
		await get_tree().create_timer(0.2).timeout
		inventory_ui.force_tip = "w_smg"
	elif _args.has("--healtest"):
		# 缠手绷带：使用走治疗引导（2 秒），受击打断。
		model.auto_place("ac_knuckle_wrap")
		player.apply_inventory()
		player.hp = 50
		await get_tree().create_timer(0.2).timeout
		var idx := -1
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "ac_knuckle_wrap":
				idx = i
				break
		print("HEAL_BEGIN hp=", player.hp, " healing=", player._healing, " idx=", idx)
		player.use_slot(idx)
		await get_tree().create_timer(0.4).timeout
		print("HEAL_CHANNEL hp=", player.hp, " healing=", player._healing)
		player.take_damage(5, Vector2.RIGHT, "melee")
		await get_tree().create_timer(0.3).timeout
		print("HEAL_INTERRUPTED hp=", player.hp, " healing=", player._healing)
		player.use_slot(idx)
		await get_tree().create_timer(2.4).timeout
		print("HEAL_DONE hp=", player.hp, " healing=", player._healing, " left=", model.items.size())
	if _args.has("--fpscheck"):
		# 帧率探针：窗口模式跑 6 秒打印 3 次 FPS。
		for i in 3:
			await get_tree().create_timer(2.0).timeout
			print("FPS ", Engine.get_frames_per_second())
	if _pt_matches(_args) > 0:
		# 连通性批量自检：--pathtest 或 --pathtest=局数；难度 0/1 轮换。
		var pn := _pt_matches(_args)
		var fails := 0
		print("PATH_TEST_BEGIN n=", pn)
		for i in pn:
			var pdiff := i % 2
			var play := MapData.generate(20261108 + i * 7, pdiff)
			var prep := MapData.connectivity_report(play)
			if not bool(prep.ok):
				fails += 1
				print("PATH_FAIL seed=", 20261108 + i * 7, " diff=", pdiff, " blocked=", prep.blocked)
		print("PATH_RESULT runs=", pn, " fails=", fails)
	elif _args.has("--lotest"):
		# 视线判定自检：墙背面不可见，开阔地可见。
		var walls: Array = layout.get("walls", [])
		print("LOS_WALLS ", walls.size())
		if walls.size() > 0:
			var w0: Rect2 = walls[0]
			var c := w0.get_center()
			var towall: Vector2 = (c - player.global_position).normalized()
			var beyond: Vector2 = c + towall * (w0.size.length() * 0.5 + 60.0)
			print("LOS_BEHIND_WALL ", vision_cone.can_see(beyond), " (应 false)")
			print("LOS_OPEN ", vision_cone.can_see(player.global_position - towall * 120.0), " (应 true)")
			print("LOS_SELF ", vision_cone.can_see(player.global_position), " (应 true)")
	elif _args.has("--fixtest"):
		# 1111 修复自检：Boss掉落 / 护甲50%+消耗词条 / 备用弹匣换枪 / 消耗品补甲 / 触屏开火
		await get_tree().create_timer(0.3).timeout
		# 1) Boss 掉落：只出稀有及以上，无专属
		var bc := {"rare": 0, "epic": 0, "legendary": 0}
		var uq_cnt := 0
		var pool_ids := {}
		for i in 60:
			for id in _boss_loot():
				var r: String = str(Game.item(id).get("rarity", ""))
				bc[r] = int(bc.get(r, 0)) + 1
				pool_ids[id] = true
				if id.begins_with("uq_"):
					uq_cnt += 1
		print("BOSSLOOT rare=", bc["rare"], " epic=", bc["epic"], " legendary=", bc["legendary"], " uq=", uq_cnt, " diff=", Game.difficulty, " kinds=", pool_ids.size())
		# 清场，避免干扰后续数值测试
		for z in zombies:
			if is_instance_valid(z) and not z.dead:
				z.die()
		# 2) 护甲吸收 50%：40 伤 → 掉 20 血，甲耗 20
		player.armor_item = {"armor": 100}
		player.max_armor = 100
		player.armor = 100
		player.hp = 100
		player.invuln = 0.0
		var hp0: int = player.hp
		var ar0: int = player.armor
		player.take_damage(40, Vector2.ZERO, "zombie")
		print("ARMOR50 hp_loss=", hp0 - player.hp, " (应 20) armor_used=", ar0 - player.armor, " (应 20)")
		# 护甲消耗词条：减伤不变，耐久损耗 ×0.7
		player.armor_item = {"armor": 100, "armor_save": 0.3}
		player.max_armor = 100
		player.armor = 100
		player.hp = 100
		player.invuln = 0.0
		hp0 = player.hp
		ar0 = player.armor
		player.take_damage(40, Vector2.ZERO, "zombie")
		print("ARMORSAVE hp_loss=", hp0 - player.hp, " (应 20) armor_used=", ar0 - player.armor, " (应 14)")
		player.armor_item = {}
		player.max_armor = 0
		player.armor = 0
		# 3) 备用弹匣：装备词条后切枪，加成跟随（w_ak 4 → 6；w_svd 3 → 5）
		player._mags_state.clear()
		player._mags_bonus_applied = 0
		player.mags_infinite = false
		player.weapon = player._flatten(Game.item("w_ak"), "weapon")
		player.secondary_weapon = player._flatten(Game.item("w_svd"), "weapon")
		# 备用弹匣组按真实路径生效：拖进配件槽 → attachment_model.buffs()
		attachment_model.clear()
		attachment_model.auto_place("ac_spare_mag_set")
		player.mags_left = int(player.weapon.get("mags", 3))
		player._mags_state[str(player.weapon.get("id", ""))] = player.mags_left
		player.apply_inventory()
		print("MAGS ak_left=", player.mags_left, " (应 6)")
		player.switch_weapon()
		print("MAGS svd_left=", player.mags_left, " (应 5) state_ak=", player._mags_state.get("w_ak", -1), " (应 6)")
		player.switch_weapon()
		print("MAGS back_ak=", player.mags_left, " (应 6)")
		attachment_model.clear()
		player.apply_inventory()
		player.secondary_weapon = {}
		# 4) 消耗品护甲补充（防弹垫 +15）
		player.armor_item = {"armor": 100}
		player.max_armor = 100
		player.armor = 10
		model.items.clear()
		model.auto_place("armor_pad")
		var pad_idx := -1
		for i2 in model.items.size():
			if str(model.items[i2].get("id", "")) == "armor_pad":
				pad_idx = i2
		player.use_slot(pad_idx)
		print("CONSUME armor=", player.armor, " (应 25) bag_has_pad=", "armor_pad" in model.items.map(func(x): return str(x.get("id", ""))))
		model.items.clear()
		player.armor_item = {}
		player.max_armor = 0
		player.armor = 0
		# 5) 触屏开火：模拟鼠标点击和圈内拖动都不开火，拖出圈开火，松手停火。
		if touch_controls != null and player.weapon.size() > 0:
			player.ammo = player.mag_size
			player.fire_cd = 0.0
			var ammo0: int = player.ammo
			Input.action_press("fire")
			await get_tree().create_timer(0.5).timeout
			Input.action_release("fire")
			print("FIRE emu_mouse_blocked=", player.ammo == ammo0, " (触屏下模拟点击不应开火)")
			player.fire_cd = 0.0
			touch_controls._layout()
			var rc: Vector2 = touch_controls._aim_c
			touch_controls._handle_pointer({"type": "down", "id": 9, "pos": rc})
			touch_controls._handle_pointer({"type": "drag", "id": 9, "pos": rc + Vector2(-50, 0)})
			await get_tree().create_timer(0.25).timeout
			print("FIRE inside_circle_did_not_fire=", player.ammo == ammo0)
			touch_controls._handle_pointer({"type": "drag", "id": 9, "pos": rc + Vector2(-180, 0)})
			await get_tree().create_timer(0.25).timeout
			var ammo_after_fire: int = player.ammo
			touch_controls._handle_pointer({"type": "up", "id": 9, "pos": rc})
			await get_tree().create_timer(0.25).timeout
			print("FIRE dragged_out=", ammo_after_fire < ammo0, " release_stopped=", player.ammo == ammo_after_fire)
		print("FIXTEST done")
	elif _args.has("--extracttest"):
		# 快捷栏消耗品 + 撤离守恒：分配→使用→撤离，核对背包/布局/绑定
		await get_tree().create_timer(0.3).timeout
		model.clear()
		for _i2 in 2:
			model.auto_place("armor_pad")
		model.auto_place("medkit")
		model.auto_place("stimulant")
		model.auto_place("ex_grenade")
		print("QUICK_ASSIGN pad=", Game.assign_quick(2, "armor_pad"), " med=", Game.assign_quick(1, "medkit"), " wep_reject=", Game.assign_quick(3, "w_ak"))
		player.armor_item = {"armor": 100}
		player.max_armor = 100
		player.armor = 30
		player.apply_inventory()
		player.use_quick_slot(2)
		print("QUICK_USE armor=", player.armor, " (应 45) pad_left=", model.count_id_total("armor_pad"), " (应 1)")
		player.use_quick_slot(2)
		print("QUICK_USE armor=", player.armor, " (应 60) pad_left=", model.count_id_total("armor_pad"), " (应 0)")
		player.use_quick_slot(2)
		print("QUICK_USE no_pad armor=", player.armor, " (应 60)")
		player.armor = 100
		player.use_quick_slot(1)
		print("QUICK_USE med_heal=", player.hp, " med_left=", model.count_id_total("medkit"), " (应 0)")
		var snap: Array = []
		for it in model.items:
			snap.append(str(it.get("id", "")) + "x" + str(maxi(1, int(it.get("count", 1)))))
		print("EXT before_extract=", snap)
		var all_items: Array = model.items.duplicate()
		all_items.append_array(overflow_items)
		Game.end_raid(true, all_items, 0, 1.0, 0)
		print("EXT backpack=", Game.backpack)
		print("EXT layout=", Game.backpack_layout)
		print("EXT quick=", Game.quick_slots)
		print("EXTTEST done")
	elif _args.has("--recoiltest"):
		# 后坐力/随机抖动实测：单发散布、连射热量递增、热量衰减、后坐词条减热
		await get_tree().create_timer(0.3).timeout
		player.aim = Vector2.RIGHT
		print("RC weapon=", player.weapon.get("id"), " recoil=", player.weapon.get("recoil"), " spread_deg=", player.weapon.get("spread"), " pellets=", player.weapon.get("pellets"), " mastery_recoil=", player._mastery.get("recoil", 0.0))
		# 1) 单发：heat=0 下的随机散布
		player.heat = 0.0
		player.fire_cd = 0.0
		player.ammo = player.mag_size
		_pellet_log.clear()
		player.try_fire()
		await get_tree().create_timer(0.05).timeout
		var mx := 0.0
		for d in _pellet_log:
			mx = maxf(mx, absf(float(d)))
		print("RC single: pellets=", _pellet_log.size(), " max_dev_deg=", "%.2f" % rad_to_deg(mx), " (应>0 且 ≤", "%.2f" % rad_to_deg(deg_to_rad(float(player.weapon.get("spread", 2.0))) * 1.25 + 0.01), ")")
		# 2) 连射：heat 递增 → 散布变大
		player.heat = 0.0
		var heats: Array = []
		var devs_per_shot: Array = []
		for i in 12:
			player.fire_cd = 0.0
			player.ammo = player.mag_size
			_pellet_log.clear()
			player.try_fire()
			heats.append("%.2f" % player.heat)
			devs_per_shot.append(_pellet_log.size())
			await get_tree().create_timer(0.02).timeout
		print("RC burst_heat=", heats, " (应递增)")
		# 3) 热衰减
		await get_tree().create_timer(1.2).timeout
		print("RC heat_after_1.2s=", "%.2f" % player.heat, " (应明显低于连射末值)")
		# 4) 后坐词条：ac_recoil_pad -20% → 单发热量增长 ×0.8
		player.heat = 0.0
		player.fire_cd = 0.0
		player.ammo = player.mag_size
		player.try_fire()
		var g0: float = player.heat
		attachment_model.clear()
		attachment_model.auto_place("ac_recoil_pad")
		player.apply_inventory()
		player.heat = 0.0
		player.fire_cd = 0.0
		player.ammo = player.mag_size
		player.try_fire()
		var g1: float = player.heat
		print("RC heat_growth base=", "%.4f" % g0, " with_pad=", "%.4f" % g1, " ratio=", "%.2f" % (g1 / maxf(0.0001, g0)), " (应≈0.80)")
		print("RC shake_amt=", _shake_amt)
		attachment_model.clear()
		player.apply_inventory()
		print("RECOILTEST done")
	elif _args.has("--equiptest"):
		# 装备栏拖拽守恒测试：装备→拖入背包/容器/满背包失败路径，全程数量守恒
		model.auto_place("w_ak")
		model.auto_place("medkit")
		player.apply_inventory()
		var total0 := model.items.size()
		print("EQTEST begin bag=", total0)
		player.equip_weapon_id("w_ak")
		print("EQTEST equipped weapon=", player.weapon.get("name"), " bag=", model.items.size())
		open_inventory()
		await get_tree().create_timer(0.2).timeout
		var ui = inventory_ui
		# 1) 装备 → 背包
		ui._begin_equip_drag("weapon", Vector2.ZERO)
		var bag_pos: Vector2 = Vector2(80, 300) + Vector2(28, 28) + Vector2(28, 28)
		ui._finish_equip_drag(bag_pos)
		var bag_ak := 0
		for it in model.items:
			if str(it.get("id", "")) == "w_ak":
				bag_ak += 1
		print("EQTEST to_bag weapon_id=", player.weapon.get("id", "无"), " bag_has_ak=", bag_ak)
		# 2) 从背包再装备
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_ak":
				player.equip_weapon(i)
				break
		# 3) 装备 → 容器（右侧 loot）
		ui._begin_equip_drag("weapon", Vector2.ZERO)
		var right_pos: Vector2 = Vector2(1180, 300) + Vector2(28, 28) + Vector2(28, 28)
		ui._finish_equip_drag(right_pos)
		var in_right := false
		for it in ui.right_model.items:
			if str(it.get("id", "")) == "w_ak":
				in_right = true
		print("EQTEST to_right weapon_id=", player.weapon.get("id", "无"), " right_has_ak=", in_right)
		# 4) 从容器拿回并装备，填满背包后测试失败路径
		for i in ui.right_model.items.size():
			if str(ui.right_model.items[i].get("id", "")) == "w_ak":
				ui._begin_drag(ui.right_model, "right", i, Vector2(1200, 320), Vector2(1180, 300))
				ui._drop_to_bag(Vector2i(0, 0))
				break
		for i in model.items.size():
			if str(model.items[i].get("id", "")) == "w_ak":
				player.equip_weapon(i)
				break
		# 填满背包（48 格）
		while model.auto_place("ac_laser_pointer"):
			pass
		var equipped_before := str(player.weapon.get("id", ""))
		ui._begin_equip_drag("weapon", Vector2.ZERO)
		ui._finish_equip_drag(bag_pos)
		print("EQTEST full_bag weapon_still=", player.weapon.get("id", ""), " (应保持 ", equipped_before, ")")
		ui.close()
		print("EQTEST end bag=", model.items.size(), " stash_ok")
	elif _args.has("--bagtest"):
		var tm := InventoryModel.new()
		print("ROT_MASK ", tm.mask_of("ac_iron_sight", 1))
		print("PLACE1 ", tm.place("w_antimateriel_rifle", 0, 0, 0))
		print("PLACE2 ", tm.place("w_ak", 4, 0, 0))
		print("PLACE3 ", tm.place("w_rail_pistol", 0, 2, 1))
		print("OCC ", tm.occupied())
		var tm2 := InventoryModel.new()
		tm2.auto_place("medkit")
		print("MOVE_OVERLAP ", tm2.move(0, 1, 0, 0))
		# 堆叠上限：护甲补给 3、杂物 5、医疗 3、枪械 1。
		print("STACK_LIMITS pad=", tm.stack_max("armor_pad"), " panel=", tm.stack_max("ac_ballistic_panel"),
			" junk=", tm.stack_max("ac_powder_can"), " medkit=", tm.stack_max("medkit"), " gun=", tm.stack_max("w_m1911"))
		var jm := InventoryModel.new()
		jm.auto_place("ac_powder_can", 0, 5)
		print("STACK_JUNK items=", jm.items.size(), " count=", jm.count_of(jm.items[0]))
		var am := InventoryModel.new()
		am.auto_place("armor_pad", 0, 3)
		print("STACK_ARMORPAD items=", am.items.size(), " count=", am.count_of(am.items[0]))
	elif _args.has("--pause"):
		await get_tree().create_timer(0.6).timeout
		hud.toggle_pause()
	elif _args.has("--auto"):
		Input.action_press("fire")
		await get_tree().create_timer(0.2).timeout
		get_viewport().warp_mouse(Vector2(1500, 480))
	elif _args.has("--ads"):
		await get_tree().create_timer(0.4).timeout
		Input.action_press("aim")
		get_viewport().warp_mouse(Vector2(1480, 520))
	elif _args.has("--move"):
		Input.action_press("move_right")
	elif _args.has("--result"):
		await get_tree().create_timer(0.7).timeout
		hud.show_result(true, {
			"success": true, "earned": 465, "kills": 14, "time": 227.0,
			"difficulty": Game.difficulty,
			"kept": ["w_ak", "ar_vest", "medkit", "high_scope", "gold_watch"],
			"lost": [], "carried_value": 642, "explore_before": 175.0, "explore_after": 349.2,
		})
	elif _args.has("--fail"):
		await get_tree().create_timer(0.7).timeout
		hud.show_result(false, {
			"success": false, "earned": 0, "kills": 5, "time": 96.0,
			"difficulty": Game.difficulty,
			"kept": [], "lost": ["medkit", "w_smg", "ammo_box"],
		})
	elif _args.has("--evac"):
		if _args.has("--questvictor"):
			Game.accept_quest("victor")
		if _args.has("--persist"):
			player.equip_weapon_id("w_ak")
			player.equip_armor_id("ar_helmet")
		player.global_position = (layout.get("extract", Vector2.ZERO) as Vector2) + Vector2(40, 60)
		player.invuln = 60.0
		await get_tree().create_timer(0.5).timeout
		_begin_extraction()
		if _args.has("--campafter"):
			await get_tree().create_timer(8.6).timeout
			if _args.has("--questvictor"):
				print("QUEST_EXTRACT progress=", Game.quest_progress("victor"))
			if _args.has("--persist"):
				print("PERSIST_LOADOUT ", Game.weapon_id, " / ", Game.armor_id, " / ", Game.secondary_id)
			return_to_camp()
	elif _args.has("--revealtest"):
		var l3 = _spawn_loot("supply", player.global_position + Vector2(90, 0), true)
		if l3:
			l3.items_override = ["w_ak", "medkit", "uq_twin_fang"]
			open_loot(l3)
			await get_tree().create_timer(0.1).timeout
			var hidden_n := 0
			for it in inventory_ui.right_model.items:
				if bool(it.get("hidden", false)):
					hidden_n += 1
			print("REVEAL early_hidden=", hidden_n)
			await get_tree().create_timer(2.0).timeout
			hidden_n = 0
			for it in inventory_ui.right_model.items:
				if bool(it.get("hidden", false)):
					hidden_n += 1
			print("REVEAL mid1_hidden=", hidden_n)
			await get_tree().create_timer(1.7).timeout
			hidden_n = 0
			for it in inventory_ui.right_model.items:
				if bool(it.get("hidden", false)):
					hidden_n += 1
			print("REVEAL mid2_hidden=", hidden_n)
			await get_tree().create_timer(2.5).timeout
			hidden_n = 0
			for it in inventory_ui.right_model.items:
				if bool(it.get("hidden", false)):
					hidden_n += 1
			print("REVEAL late_hidden=", hidden_n)
	elif _args.has("--lootcap"):
		for i in 90:
			@warning_ignore("integer_division")
			_spawn_loot("supply", player.global_position + Vector2(200 + (i % 10) * 18, 200 + (i / 10) * 18))
		print("LOOT_CAP nodes=", loot_nodes.size())
	elif _args.has("--mapaudit"):
		var lay := MapData.generate(424242, 1)
		var indoor := 0
		for p in lay.get("props", []):
			if str(p.get("tex", "")).begins_with("crate") and MapData._inside_any_building(p.get("pos", Vector2.ZERO), lay.get("buildings", []), 0.0):
				indoor += 1
		var guards := 0
		for e in lay.get("enemy_spots", []):
			if str(e.get("type", "")) == "walker" and (e.get("pos", Vector2.ZERO) as Vector2).distance_to(lay.get("boss_pos", Vector2.ZERO)) < 220.0 and not MapData._inside_any_wall(e.get("pos", Vector2.ZERO), lay, 16.0):
				guards += 1
		print("MAP_AUDIT indoor_crates=", indoor, " boss_guards=", guards)
	elif _args.has("--rangedtest"):
		var z = _spawn_zombie("spitter", player.global_position + Vector2(120, 0))
		await get_tree().create_timer(0.25).timeout
		z.sight = 999.0
		z._atk_t = 99.0
		z._physics_process(0.016)
		print("RANGED_TEST vx=", z.velocity.x, " vy=", z.velocity.y, " state=", z.state)
	elif _args.has("--piercecheck"):
		var z = _spawn_zombie("walker", player.global_position + Vector2(220, 0))
		await get_tree().create_timer(0.25).timeout
		var before: int = int(z.hp)
		player.aim = Vector2.RIGHT
		player._fire_ray(20.0, Vector2.RIGHT, false, 3)
		await get_tree().create_timer(0.15).timeout
		print("PIERCE before=", before, " after=", z.hp, " damage=", before - int(z.hp))
	elif _args.has("--abandoncheck"):
		Game.attachments = ["ac_grip_tape"]
		Game.attachment_layout = [{"id": "ac_grip_tape", "x": 0, "y": 0, "rot": 0}]
		if _args.has("--abandonrun"):
			abandon_raid()
		else:
			_show_failure()
			await get_tree().create_timer(0.2).timeout
			print("ABANDON_ATT attachments=", Game.attachments, " layout=", Game.attachment_layout)
	elif _args.has("--dragreset"):
		open_inventory()
		await get_tree().create_timer(0.25).timeout
		inventory_ui.drag_kind = "equip"
		inventory_ui.drag_slot = "weapon"
		inventory_ui.drag_item = {"id": "w_ak"}
		inventory_ui.drag_model = model
		inventory_ui.drag_index = 0
		inventory_ui.close()
		await get_tree().create_timer(0.25).timeout
		open_inventory()
		await get_tree().create_timer(0.25).timeout
		print("DRAG_RESET kind=", inventory_ui.drag_kind, " slot=", inventory_ui.drag_slot, " item=", inventory_ui.drag_item, " model=", inventory_ui.drag_model)
	elif _args.has("--armorratio"):
		Game.armor_id = ""
		player.armor_item = Game.item("ar_vest").duplicate(true)
		player.max_armor = 0
		player.armor = 0
		player._armor_frac = 1.0
		player.apply_inventory()
		print("ARMORRATIO full=", player.armor, "/", player.max_armor)
		player.armor = 30
		player.apply_inventory()
		print("ARMORRATIO hurt=", player.armor, "/", player.max_armor)
		player.armor_item = {}
		player.apply_inventory()
		print("ARMORRATIO removed=", player.armor, "/", player.max_armor)
		player.armor_item = Game.item("ar_vest").duplicate(true)
		player.apply_inventory()
		print("ARMORRATIO re=", player.armor, "/", player.max_armor)
	elif _args.has("--capcheck"):
		player.invuln = 999.0
		for i in 70:
			@warning_ignore("integer_division")
			_spawn_zombie("walker", player.global_position + Vector2(300 + (i % 8) * 15, 300 + (i / 8) * 15))
		print("CAP_SPAWN zombies=", zombies.size())
		for i in 10:
			if i < zombies.size():
				zombies[i].die()
		print("CAP_AFTER_DIE zombies=", zombies.size())
		var ok_spawn := 0
		for i in 10:
			if _spawn_zombie("walker", player.global_position + Vector2(-300 - i * 12, -300)) != null:
				ok_spawn += 1
		print("CAP_RESPAWN ok=", ok_spawn, " zombies=", zombies.size())
	elif _args.has("--alerttest"):
		var z = _spawn_zombie("walker", player.global_position + Vector2(300, 0))
		if z:
			z.alert(player.global_position)
			z.sight = 0.0
			z._alert_t = 0.0
			z._physics_process(0.016)
			print("ALERTTEST state=", z.state, " sees=", z._sees_player)
	elif _args.has("--charge12"):
		Game.quick_slots = ["ex_grenade", "ex_pipe_bomb", ""]
		if not _inventory_has("ex_grenade"):
			model.auto_place("ex_grenade")
		if not _inventory_has("ex_pipe_bomb"):
			model.auto_place("ex_pipe_bomb")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		player.start_throw_charge(1, "quick_1")
		print("CHARGE12 slot1 charging=", player.throw_charging, " key=", player._throw_key)
		player.throw_charge = 0.7
		player.release_throw()
		await get_tree().create_timer(0.15).timeout
		print("CHARGE12 after1 grenade_left=", _count_inv_id("ex_grenade"))
		player.start_throw_charge(2, "quick_2")
		print("CHARGE12 slot2 charging=", player.throw_charging, " key=", player._throw_key)
		player.throw_charge = 0.7
		player.release_throw()
		await get_tree().create_timer(0.15).timeout
		print("CHARGE12 after2 pipe_left=", _count_inv_id("ex_pipe_bomb"))
	elif _args.has("--charge1shot"):
		Game.quick_slots = ["ex_grenade", "", ""]
		if not _inventory_has("ex_grenade"):
			model.auto_place("ex_grenade")
		player.apply_inventory()
		await get_tree().create_timer(0.2).timeout
		Input.action_press("quick_1")
		player.start_throw_charge(1, "quick_1")
	elif _args.has("--gearbuff"):
		await get_tree().create_timer(0.25).timeout
		attachment_model.clear()
		attachment_model.auto_place("uq_rina_watch")
		player.apply_inventory()
		print("GEAR_PISTOL bonus=", player.weapon_buff("dmg"), " heal=", player.heal_bonus, " speed=", player.speed_mul)
		player.armor_item = Game.item("ar_plate_armor").duplicate(true)
		player.apply_inventory()
		print("GEAR_HEAVY speed=", player.speed_mul)
		player.armor_item = Game.item("uq_miyu_vest").duplicate(true)
		player.apply_inventory()
		print("GEAR_NURSE heal=", player.heal_bonus, " speed=", player.speed_mul)
	elif _args.has("--effecttest"):
		await get_tree().create_timer(0.25).timeout
		attachment_model.clear()
		attachment_model.auto_place("ac_gun_oil")
		attachment_model.auto_place("ac_quick_sheath")
		attachment_model.auto_place("uq_samuel_cap")
		player.apply_inventory()
		print("RATE_TEST rpm=", player.weapon_buff("rpm"), " melee_speed=", float(player.buffs.get("melee_speed", 0.0)), " explosive=", float(player.buffs.get("explosive_dmg", 0.0)))
		var ex_item := Game.item("ex_grenade")
		var ex_node = preload("res://scripts/Explosive.gd").new()
		world.add_child(ex_node)
		ex_node.setup(self, player.global_position + Vector2(0, -24), Vector2.RIGHT, ex_item, 1.0)
		print("EXPLOSIVE_DMG_TEST base=", int(ex_item.get("explosive", {}).get("dmg", 0)), " buffed=", ex_node.dmg)
		ex_node.queue_free()
		player.armor_item = Game.item("uq_gordon_eod").duplicate(true)
		player.apply_inventory()
		print("ARMOR_SPECIAL explosive=", float(player.armor_item.get("explosive_resist", 0.0)), " noise=", player.noise_mul)
	elif _args.has("--batch2test"):
		await get_tree().create_timer(0.25).timeout
		print("WEIGHT_ACCESSORY laser=", Game.weight_of("ac_laser_pointer"), " high=", Game.weight_of("ac_high_power_laser"), " medkit=", Game.weight_of("medkit"))
		print("WEAPON_WEIGHT m1911=", Game.weight_of("w_m1911"), "(期望1.2) railgun=", Game.weight_of("w_railgun"), "(期望14.0) flame=", Game.weight_of("w_flamethrower"), "(期望8.25) svd=", Game.weight_of("w_svd"), "(期望15.6) machete=", Game.weight_of("w_machete"), "(期望1.6)")
		print("EFFECT_SUMMARY apron=", Game.effect_summary(Game.item("ac_iron_apron")), " chest_rig=", Game.effect_summary(Game.item("ac_light_chest_rig")), " knuckle=", Game.item("ac_knuckle_wrap").get("use_text"))
		model.clear()
		model.auto_place("medkit")
		player.armor_item = Game.item("ar_plate_armor").duplicate(true)
		player.apply_inventory()
		print("WEIGHT_EQUIPPED_FREE carry=", player.carry_weight, " armor=", player.armor_item.get("armor", 0))
		player.invuln = 99.0
		player.hp = 10
		player.use_slot(0)
		await get_tree().create_timer(1.0).timeout
		print("MEDKIT_MID hp=", player.hp, " healing=", player._healing)
		await get_tree().create_timer(2.4).timeout
		print("MEDKIT_END hp=", player.hp, " healing=", player._healing, " bag_medkit=", model.items.size())
	elif _args.has("--stackuse"):
		Game.quick_slots = ["", "", ""]
		await get_tree().create_timer(0.3).timeout
		var before: Array = []
		for it in model.items:
			if str(it.get("id", "")) == "medkit":
				before.append(model.count_of(it))
		player.use_quick_slot(1)
		await get_tree().create_timer(0.2).timeout
		var after: Array = []
		for it in model.items:
			if str(it.get("id", "")) == "medkit":
				after.append(model.count_of(it))
		print("STACK_USE before=", before, " after=", after)
	elif _args.has("--bloatertest"):
		player.invuln = 99.0
		var bz = _spawn_zombie("bloater", player.global_position + Vector2(55, 0))
		await get_tree().create_timer(2.0).timeout
		print("BLOATER_TEST dead=", bz.dead if is_instance_valid(bz) else "freed")
	elif _args.has("--guntest"):
		var fz = _spawn_zombie("fatty", player.global_position + Vector2(180, 0))
		await get_tree().create_timer(0.15).timeout
		var before_hp: int = fz.hp
		fz.take_damage(100, Vector2.RIGHT, false, "body", true)
		print("GUN_RESIST hp=", before_hp, "->", fz.hp, " loss=", before_hp - fz.hp)
	elif _args.has("--faraim"):
		await get_tree().create_timer(0.5).timeout
		get_viewport().warp_mouse(Vector2(1700, 540))
		await get_tree().create_timer(0.5).timeout
	elif _args.has("--zoo"):
		player.invuln = 999.0
		var zoo := ["walker", "runner", "hound", "brute", "fatty", "spitter", "bloater", "boss", "boss_origin", "boss_driller"]
		for i in zoo.size():
			var ox := -390.0 + float(i % 5) * 195.0
			@warning_ignore("integer_division")
			var oy := -110.0 + float(i / 5) * 155.0
			_spawn_zombie(str(zoo[i]), player.global_position + Vector2(ox, oy))
		await get_tree().create_timer(0.8).timeout
	elif _args.has("--boss"):
		player.global_position = (layout.get("boss_pos", Vector2.ZERO) as Vector2) + Vector2(0, -210)
		player.invuln = 60.0
		await get_tree().create_timer(0.5).timeout
		_update_boss()
	elif _args.has("--combat"):
		player.invuln = 60.0
		_spawn_zombie("spitter", player.global_position + Vector2(380, 40))
		_spawn_zombie("bloater", player.global_position + Vector2(-280, 40))
		_spawn_zombie("brute", player.global_position + Vector2(160, -360))
		_spawn_zombie("runner", player.global_position + Vector2(-220, -260))
	elif _args.has("--hittest"):
		player.invuln = 60.0
		for zz in zombies:
			if is_instance_valid(zz):
				zz.queue_free()
		zombies.clear()
		player.global_position = layout.get("spawn", Vector2(380, 400))
		await get_tree().create_timer(0.1).timeout
		var z = _spawn_zombie("walker", player.global_position + Vector2(140, 0))
		await get_tree().create_timer(0.25).timeout
		print("HIT_BEFORE ", z.hp, " zpos=", z.global_position, " ppos=", player.global_position)
		# 无头模式下鼠标在 (0,0)，aim 会被 _process 改成左上；射线起点跟着 aim 偏移会打空。
		player.aim = Vector2.RIGHT
		player._fire_ray(15.0, Vector2.RIGHT, false, 1)
		player._fire_ray(15.0, Vector2.RIGHT, false, 1)
		await get_tree().create_timer(0.1).timeout
		print("HIT_AFTER ", z.hp)
		var hy: Vector2 = (z.global_position as Vector2) + Vector2(0, -z.h * 0.88)
		var qh := PhysicsRayQueryParameters2D.create(hy + Vector2(-220, 0), hy + Vector2(220, 0), 8)
		qh.collide_with_areas = true
		var hh: Dictionary = player.get_world_2d().direct_space_state.intersect_ray(qh)
		print("HEAD_RAY ", hh)
		var hp_before: int = z.hp
		z.take_damage(10, Vector2.RIGHT, false, "head")
		print("HEAD_DAMAGE ", hp_before, " -> ", z.hp)
	elif _args.has("--lootdist"):
		var dist := {"common": 0, "uncommon": 0, "rare": 0, "epic": 0, "legendary": 0}
		var total := 0
		for i in 1200:
			for id in generate_loot("military"):
				var r := str(Game.item(id).get("rarity", "common"))
				dist[r] = int(dist.get(r, 0)) + 1
				total += 1
		print("LOOT_DIST total=", total, " ", dist)
		var sdist := {"common": 0, "uncommon": 0, "rare": 0, "epic": 0, "legendary": 0}
		var stotal := 0
		for i in 1200:
			for id in generate_loot("supply"):
				var sr := str(Game.item(id).get("rarity", "common"))
				sdist[sr] = int(sdist.get(sr, 0)) + 1
				stotal += 1
		print("LOOT_DIST_SUPPLY total=", stotal, " ", sdist)
		# Boss 军需箱排除表核对：200 次 Boss 掉落不应出现排除名单里的枪。
		var bad := {}
		for i in 200:
			for bid in _boss_loot():
				if Game.BOSS_LOOT_EXCLUDE.has(bid):
					bad[bid] = int(bad.get(bid, 0)) + 1
		print("BOSS_EXCLUDE hits=", bad.size(), " detail=", bad)
	elif _args.has("--loottest"):
		var best_d := INF
		var best_p: Vector2 = player.global_position + Vector2(60, 0)
		for s in layout.get("loot_spots", []):
			var d: float = (player.global_position as Vector2).distance_to(s["pos"] as Vector2)
			if d < best_d:
				best_d = d
				best_p = s["pos"] as Vector2
		player.global_position = best_p + Vector2(0, 45)
		await get_tree().create_timer(0.3).timeout
		Input.action_press("interact")
		await get_tree().create_timer(1.5).timeout

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false

# ---------------------------------------------------------------- 世界搭建
func _build_world() -> void:
	world = Node2D.new()
	world.y_sort_enabled = true
	world.name = "World"
	add_child(world)

	var ground = preload("res://scripts/Ground.gd").new()
	ground.layout = layout
	world.add_child(ground)

	var walls = preload("res://scripts/Walls.gd").new()
	walls.layout = layout
	world.add_child(walls)

	decals = Node2D.new()
	decals.z_index = -10
	world.add_child(decals)

	var cm := CanvasModulate.new()
	cm.color = Color(0.56, 0.61, 0.74)
	add_child(cm)

	if build_incrementally:
		await get_tree().process_frame
	await _spawn_props()
	_spawn_lights()
	_spawn_landmark_labels()

	# 背包 & 玩家
	model = InventoryModel.new()
	overflow_items = []
	Game.load_layout_into(model, start_supplies, [] if training_mode else Game.backpack_layout)
	var bag_placed := {}
	for it in model.items:
		var bid := str(it.get("id", ""))
		bag_placed[bid] = int(bag_placed.get(bid, 0)) + model.count_of(it)
	for raw in start_supplies:
		var sid := str(raw.get("id", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
		if int(bag_placed.get(sid, 0)) > 0:
			bag_placed[sid] = int(bag_placed[sid]) - 1
		elif sid != "":
			# 结算数组必须与背包物品一样是 {id,...} 字典，不能混入字符串。
			overflow_items.append({"id": sid})
	# 摆放失败往往只是顺序问题：排序后再试一次，尽量让物品在战局里也可见。
	if not overflow_items.is_empty():
		var retry: Array = overflow_items.duplicate()
		overflow_items.clear()
		if model.auto_sort():
			for entry in retry:
				var oid := str((entry as Dictionary).get("id", ""))
				if oid != "" and not model.auto_place(oid):
					overflow_items.append({"id": oid})
		else:
			overflow_items = retry
	attachment_model = InventoryModel.new(4, 3)
	attach_overflow = []
	var carried_attachments: Array = [] if training_mode else Game.attachments
	Game.load_layout_into(attachment_model, carried_attachments, [] if training_mode else Game.attachment_layout)
	var attach_placed := {}
	for it in attachment_model.items:
		var pid := str(it.get("id", ""))
		attach_placed[pid] = int(attach_placed.get(pid, 0)) + 1
	for raw in carried_attachments:
		var aid := str(raw.get("id", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
		if int(attach_placed.get(aid, 0)) > 0:
			attach_placed[aid] = int(attach_placed[aid]) - 1
		elif aid != "":
			attach_overflow.append(aid)
	if not attach_overflow.is_empty():
		var retry_a: Array = attach_overflow.duplicate()
		attach_overflow.clear()
		attachment_model.auto_sort()
		for aid in retry_a:
			if not attachment_model.auto_place(str(aid)):
				attach_overflow.append(str(aid))
	var player_script = preload("res://scripts/Player.gd")
	player = player_script.new()
	var wdef := {} if training_mode else Game.weapon()
	var secondary := {} if training_mode else Game.secondary()
	var melee_def := {} if training_mode else Game.melee()
	if preview and not training_mode and _args.has("--auto"):
		wdef = Game.item("w_smg")
	if Game.is_touch() and not training_mode:
		if wdef.is_empty() and not secondary.is_empty():
			wdef = secondary
			secondary = {}
		if wdef.is_empty():
			wdef = Game.item("w_m1911")
			wdef["id"] = ""
			wdef["name"] = "应急手枪"
			wdef["weapon"]["mags"] = 1
		if melee_def.is_empty():
			melee_def = Game.item("w_machete")
			melee_def["id"] = ""
			melee_def["name"] = "应急短刀"
			melee_def["melee"]["dmg"] = 18
	player.setup(self, wdef, melee_def, model, secondary, {} if training_mode else Game.armor())
	world.add_child(player)
	# 预览也用营地出生点：周围 300px 无敌人、无大型装饰，截图更干净。
	player.global_position = layout.get("spawn", Vector2(400, 400))

	camera = Camera2D.new()
	camera.zoom = Vector2(1.0, 1.0)
	camera.position = player.global_position
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(MapData.W)
	camera.limit_bottom = int(MapData.H)
	camera.enabled = true
	add_child(camera)
	camera.make_current()

	# 特效层
	fx = preload("res://scripts/Fx.gd").new()
	fx.raid = self
	fx.decals = decals
	fx.z_index = 100
	add_child(fx)

	projectile_root = Node2D.new()
	projectile_root.z_index = 40
	add_child(projectile_root)

	var slice_start := Time.get_ticks_usec()
	# 搜刮点
	for spot in layout.get("loot_spots", []):
		if build_incrementally and Time.get_ticks_usec() - slice_start >= BUILD_SLICE_USEC:
			await get_tree().process_frame
			slice_start = Time.get_ticks_usec()
		_spawn_loot(str(spot["type"]), spot["pos"])

	# 初始感染者
	var count := 0
	for spot in layout.get("enemy_spots", []):
		if build_incrementally and Time.get_ticks_usec() - slice_start >= BUILD_SLICE_USEC:
			await get_tree().process_frame
			slice_start = Time.get_ticks_usec()
		if preview and (spot["pos"] as Vector2).distance_to(player.global_position) < 480.0:
			continue
		_spawn_zombie(str(spot["type"]), spot["pos"])
		count += 1
		if Game.difficulty == 1 and count % 3 == 0:
			_spawn_zombie("runner", spot["pos"] + Vector2(randf_range(-70, 70), randf_range(-70, 70)))

	if preview and not training_mode:
		var pv: Vector2 = player.global_position
		_spawn_loot("supply", pv + Vector2(108, -22))
		for off in [Vector2(500, -170), Vector2(580, 20), Vector2(-500, 90), Vector2(-420, 330), Vector2(330, 560), Vector2(650, 320)]:
			_spawn_zombie("walker", pv + off)
		_spawn_zombie("runner", pv + Vector2(760, 240))

	# 撤离点标牌（出生点不额外加字，避免和搜刮标签挤在一起）
	var ex_lbl := UI.label(world, "撤离点", (layout.get("extract", Vector2.ZERO) as Vector2) + Vector2(-90, -205), 16, Color(0.60, 0.92, 0.52, 0.85), "body", 220, HORIZONTAL_ALIGNMENT_CENTER)
	ex_lbl.z_index = 12

	_build_fog()

func _spawn_props() -> void:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	world.add_child(body)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242

	var slice_start := Time.get_ticks_usec()
	for p in layout.get("props", []):
		if build_incrementally and Time.get_ticks_usec() - slice_start >= BUILD_SLICE_USEC:
			await get_tree().process_frame
			slice_start = Time.get_ticks_usec()
		var tname: String = str(p.get("tex", ""))
		var tex := UI.tex("res://assets/art/props/%s.png" % tname)
		if tex == null:
			continue
		var pos: Vector2 = p.get("pos", Vector2.ZERO)
		var sc := float(p.get("scale", 1.0))
		if tname == "pond":
			var ps := Sprite2D.new()
			ps.texture = tex
			ps.position = pos
			ps.z_index = -8
			ps.modulate = Color(0.55, 0.66, 0.72)
			world.add_child(ps)
			for r in [230.0, 180.0, 120.0]:
				var cs := CollisionShape2D.new()
				var sh := CircleShape2D.new()
				sh.radius = r
				cs.shape = sh
				cs.position = pos + Vector2(0, 10)
				body.add_child(cs)
				continue

		var root := Node2D.new()
		root.position = pos
		world.add_child(root)
		var sp := Sprite2D.new()
		sp.texture = tex
		sp.centered = true
		sp.scale = Vector2.ONE * sc
		sp.position = Vector2(0, -tex.get_height() * sc * 0.5)
		sp.rotation = float(p.get("rot", 0.0))
		sp.z_index = int(p.get("z", 0))
		# 有碰撞的物件直接把贴图本身压暗，与阻挡范围天然对齐。
		if str(p.get("collide", "")) != "":
			sp.self_modulate = Color(0.60, 0.62, 0.58)
		root.add_child(sp)

		var col = p.get("collide", "")
		if col == "circle":
			var rr := float(p.get("r", 24.0)) * sc
			var cs2 := CollisionShape2D.new()
			var sh2 := CircleShape2D.new()
			sh2.radius = rr
			cs2.shape = sh2
			cs2.position = pos + Vector2(0, -4)
			body.add_child(cs2)
		elif col == "rect":
			var cs3 := CollisionShape2D.new()
			var sh3 := RectangleShape2D.new()
			var sz: Vector2 = p.get("size", Vector2(100, 60)) * sc
			sh3.size = sz
			cs3.shape = sh3
			cs3.rotation = float(p.get("rot", 0.0))
			cs3.position = pos + Vector2(0, -sz.y * 0.5)
			body.add_child(cs3)

	# 随机血迹与碎石
	for i in 30:
		var q := Vector2(rng.randf_range(100, MapData.W - 100), rng.randf_range(100, MapData.H - 100))
		if q.distance_to(layout.get("spawn", Vector2.ZERO)) < 250 or q.distance_to(layout.get("extract", Vector2.ZERO)) < 250:
			continue
		var d := Sprite2D.new()
		d.texture = UI.tex("res://assets/art/fx/blood_decal_%d.png" % rng.randi_range(0, 2))
		d.position = q
		d.scale = Vector2.ONE * rng.randf_range(0.3, 0.7)
		d.rotation = rng.randf_range(0, TAU)
		d.modulate = Color(1, 1, 1, 0.35)
		d.z_index = -5
		decals.add_child(d)

func _spawn_lights() -> void:
	for l in layout.get("lights", []):
		var li
		if bool(l.get("flicker", false)):
			li = preload("res://scripts/FlickerLight.gd").new()
			li.base_energy = float(l.get("energy", 1.0))
		else:
			li = PointLight2D.new()
			li.energy = float(l.get("energy", 1.0))
		li.texture = UI.tex("res://assets/art/light/radial.png")
		li.color = l.get("color", Color(1.0, 0.7, 0.4))
		li.texture_scale = float(l.get("scale", 2.0))
		li.position = l.get("pos", Vector2.ZERO)
		world.add_child(li)

func _spawn_landmark_labels() -> void:
	for b in layout.get("buildings", []):
		var r: Rect2 = b["rect"]
		var l := UI.label(world, "%s" % b["cn"], Vector2(r.position.x + 18, r.position.y - 46), 18, Color(0.82, 0.74, 0.52, 0.42), "body", 460)
		l.z_index = 12

func _build_fog() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	for i in 7:
		var s := Sprite2D.new()
		s.texture = UI.tex("res://assets/art/fx/fog_thin.png")
		s.position = Vector2(rng.randf_range(400, MapData.W - 400), rng.randf_range(400, MapData.H - 400))
		s.scale = Vector2.ONE * rng.randf_range(2.4, 4.2)
		s.modulate = Color(0.75, 0.82, 0.82, 0.07)
		s.z_index = 15
		world.add_child(s)
		_fog.append({"node": s, "speed": rng.randf_range(4.0, 12.0), "phase": rng.randf_range(0, 6.28)})

func _build_ui() -> void:
	var ol := CanvasLayer.new()
	ol.layer = 15
	add_child(ol)
	var ov = preload("res://scripts/Overlay.gd").new()
	ol.add_child(ov)
	ov.set_rain(0.42)
	ov.set_vignette(0.68)

	var ui := CanvasLayer.new()
	ui.layer = 20
	add_child(ui)

	hud = preload("res://scripts/Hud.gd").new()
	ui.add_child(hud)
	hud.bind(self, player, model)

	inventory_ui = preload("res://scripts/InventoryUI.gd").new()
	inventory_ui.raid = self
	ui.add_child(inventory_ui)



# ---------------------------------------------------------------- 主循环
func _physics_process(_delta: float) -> void:
	_zombie_buckets.clear()
	_max_zombie_radius = 0.0
	for zombie in zombies:
		if is_instance_valid(zombie) and not zombie.dead:
			_max_zombie_radius = maxf(_max_zombie_radius, zombie.radius)
			_add_zombie_to_bucket(zombie, zombie_bucket(zombie.global_position))

func zombie_bucket(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / ZOMBIE_BUCKET_SIZE), floori(pos.y / ZOMBIE_BUCKET_SIZE))

func _add_zombie_to_bucket(zombie: Node, key: Vector2i) -> void:
	if not _zombie_buckets.has(key):
		_zombie_buckets[key] = []
	_zombie_buckets[key].append(zombie)

func move_zombie_between_buckets(zombie: Node, previous: Vector2i, current: Vector2i) -> void:
	if _zombie_buckets.has(previous):
		_zombie_buckets[previous].erase(zombie)
	_add_zombie_to_bucket(zombie, current)

func nearby_zombies(pos: Vector2, radius: float) -> Array:
	var reach := radius + _max_zombie_radius + 6.0
	var first := zombie_bucket(pos - Vector2.ONE * reach)
	var last := zombie_bucket(pos + Vector2.ONE * reach)
	var candidates: Array = []
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var bucket: Variant = _zombie_buckets.get(Vector2i(x, y))
			if bucket != null:
				candidates.append_array(bucket)
	return candidates

func _process(delta: float) -> void:
	if game_over:
		_update_camera(delta)
		_update_fog(delta)
		return
	raid_time += delta
	time_left = maxf(0.0, 480.0 - raid_time)
	_update_camera(delta)
	_update_fog(delta)
	_update_interaction(delta)
	_update_extraction(delta)
	_update_waves(delta)
	_update_boss()
	_update_ambient(delta)
	_update_landmarks()
	_update_lockdown(delta)

func _update_camera(delta: float) -> void:
	if camera == null or player == null:
		return
	# 触屏上模拟光标跟随手指，相机偏移改用瞄准方向（与准星一致）。
	var to_mouse: Vector2 = player.aim * 110.0 if Game.is_touch() else get_global_mouse_position() - (player.global_position as Vector2)
	var target: Vector2 = (player.global_position as Vector2) + to_mouse.limit_length(110.0) * 0.42
	var k := 1.0 - exp(-7.0 * delta)
	camera.global_position = camera.global_position.lerp(target, k)
	var zoom_target := 0.86 if player.aiming else 1.0
	camera.zoom = camera.zoom.lerp(Vector2(zoom_target, zoom_target), 1.0 - exp(-9.0 * delta))
	_shake_amt = lerpf(_shake_amt, 0.0, minf(1.0, delta * 9.0))
	if _shake_amt > 0.05:
		camera.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake_amt
	else:
		camera.offset = Vector2.ZERO

func _update_fog(delta: float) -> void:
	for f in _fog:
		var n: Sprite2D = f["node"]
		if not is_instance_valid(n):
			continue
		n.position.x += float(f["speed"]) * delta
		n.position.y += sin(raid_time * 0.2 + float(f["phase"])) * 2.0 * delta
		if n.position.x > MapData.W + 300:
			n.position.x = -300

func shake(amount: float) -> void:
	_shake_amt = maxf(_shake_amt, amount)

var _lockdown_warned_150 := false

func _update_lockdown(delta: float) -> void:
	if time_left > 0.0:
		if not _lockdown_warned_150 and time_left <= 150.0:
			_lockdown_warned_150 = true
			hud.banner("封锁临近", "剩余 2 分 30 秒 —— 准备向撤离点移动", UI.AMBER)
			hud.log("倒计时只剩 2 分 30 秒，注意撤离距离。", "warn")
			Sfx.play("raid_siren", -14.0)
		return
	if not _lockdown_warned:
		_lockdown_warned = true
		hud.banner("封锁开始", "暴露在封锁区中会持续受伤 / 立刻撤离", UI.RED)
		hud.log("封锁开始。继续停留会持续失血！", "warn")
		Sfx.play("raid_siren", -6.0)
	_lockdown_t -= delta
	if _lockdown_t <= 0.0:
		_lockdown_t = 1.0
		if player and player.alive:
			player.take_damage(6, player.global_position + Vector2(40, 0), "lockdown")

func extraction_unlocked() -> bool:
	return true

func _update_interaction(_delta: float) -> void:
	if player == null or not player.alive:
		return
	var ex_pos: Vector2 = layout.get("extract", Vector2.ZERO)
	var ex_rad: float = float(layout.get("extract_r", 158.0))
	var in_zone: bool = extraction_unlocked() and (player.global_position as Vector2).distance_to(ex_pos) < ex_rad
	var best: Node = null
	var best_d := 112.0
	for l in loot_nodes:
		if not is_instance_valid(l) or l.depleted:
			continue
		var d: float = (player.global_position as Vector2).distance_to(l.global_position as Vector2)
		if d < best_d:
			best_d = d
			best = l

	interact_available = best != null or in_zone
	var just := Input.is_action_just_pressed("interact")

	for l in loot_nodes:
		if is_instance_valid(l):
			l.set_hold_progress(0.0)
			l.set_focus(l == best)

	if extracting:
		hud.set_prompt("")
		return

	if best != null:
		var action := "查看" if best.searched else "打开"
		var control := "点按交互" if Game.is_touch() else "按 E"
		hud.set_prompt("%s %s「%s」" % [control, action, best.display_name])
		if just:
			open_loot(best)
		return

	_hold_target = null
	_hold_t = 0.0
	if in_zone:
		hud.set_prompt(("点按交互" if Game.is_touch() else "按 E") + " 呼叫撤离 · 在区域内坚守 6 秒")
		if just:
			_begin_extraction()
	else:
		hud.set_prompt("")

func _begin_extraction() -> void:
	if extracting or game_over or not extraction_unlocked():
		return
	var ex_pos: Vector2 = layout.get("extract", Vector2.ZERO)
	extracting = true
	extract_left = extract_total
	_extract_spawn_t = 0.0
	hud.set_extract(true, 0.0)
	hud.banner("撤离信号已发出", "在训练撤离区停留 6 秒" if training_mode else "坚守 6 秒 —— 尸潮正在靠近", UI.GREEN)
	hud.log("撤离通道正在开启。别离开区域！", "good")
	Sfx.play("raid_siren", -9.0)
	if not training_mode:
		for i in 3:
			var a := randf() * TAU
			_spawn_zombie("runner", ex_pos + Vector2.RIGHT.rotated(a) * randf_range(480, 620))

func _update_extraction(delta: float) -> void:
	if not extracting:
		return
	var ex_pos2: Vector2 = layout.get("extract", Vector2.ZERO)
	var ex_rad2: float = float(layout.get("extract_r", 158.0))
	var dist: float = (player.global_position as Vector2).distance_to(ex_pos2)
	if dist > ex_rad2 + 55.0:
		extracting = false
		hud.set_extract(false, 0.0)
		hud.banner("撤离中断", "你离开了撤离区域", UI.RED)
		hud.log("撤离中断：离开区域。", "warn")
		Sfx.ui("error")
		return
	extract_left -= delta
	hud.set_extract(true, clampf(1.0 - extract_left / extract_total, 0.0, 1.0))
	_extract_spawn_t -= delta
	if not training_mode and _extract_spawn_t <= 0.0:
		_extract_spawn_t = 1.7
		var a := randf() * TAU
		# 撤离期刷怪强化：危险难度出重型单位且数值更高。
		var type: String = "walker"
		if Game.difficulty == 1:
			type = str(["runner", "spitter", "brute", "fatty"][randi() % 4])
		else:
			type = str(["runner", "walker", "spitter", "fatty"][randi() % 4])
		var buff := 1.8 if Game.difficulty == 1 else 1.4
		var zw = _spawn_zombie(type, ex_pos2 + Vector2.RIGHT.rotated(a) * randf_range(420, 640))
		if zw:
			zw.hp = int(zw.hp * buff)
			zw.max_hp = zw.hp
			zw.dmg = int(zw.dmg * buff)
			# 吸引相邻片区：撤离点 1900px 内的所有丧尸向撤离点集结。
			for z2 in zombies:
				if is_instance_valid(z2) and not z2.dead and (z2.global_position as Vector2).distance_to(ex_pos2) < 1900.0:
					z2.alert(ex_pos2)
	if extract_left <= 0.0:
		_succeed()

func _update_waves(delta: float) -> void:
	if extracting:
		return
	_wave_t -= delta
	if _wave_t <= 0.0:
		_wave_t = 50.0   # 越接近封锁，尸潮越密
		var n := 2 + (1 if Game.difficulty == 1 else 0) + randi() % 2
		for i in n:
			var p: Vector2 = _edge_point_far_from_player()
			var type: String = str(["walker", "walker", "runner"][randi() % 3])
			var roll := randf()
			if roll < 0.12:
				type = "spitter"
			elif roll < 0.20:
				type = "hound"
			elif roll < 0.28:
				type = "bloater"
			elif roll < 0.35:
				type = "fatty"
			elif roll < 0.42:
				type = "brute"
			var zw := _spawn_zombie(type, p)
			# 尸潮刷新的丧尸直接锁定玩家方向扑过来。
			if zw and player and player.alive:
				zw.alert(player.global_position)
		hud.banner("尸潮正在接近", "感染者正在靠近", UI.RED)
		hud.log("远处传来拖拽声 —— 尸潮正在靠近。", "warn")
		Sfx.play("wave_start", -8.0)

func _edge_point_far_from_player() -> Vector2:
	var p := Vector2.ZERO
	for i in 12:
		var side := randi() % 4
		match side:
			0: p = Vector2(randf_range(80, MapData.W - 80), 90)
			1: p = Vector2(randf_range(80, MapData.W - 80), MapData.H - 90)
			2: p = Vector2(90, randf_range(80, MapData.H - 80))
			_: p = Vector2(MapData.W - 90, randf_range(80, MapData.H - 80))
		if p.distance_to(player.global_position) > 780:
			return p
	return p

func _update_boss() -> void:
	if boss_spawned or boss_killed or player == null:
		return
	var bpos: Vector2 = layout.get("boss_pos", Vector2(1900, 1400))
	if player.global_position.distance_to(bpos) < 520.0:
		var boss_ids := ["boss", "boss_origin", "boss_driller"]
		var boss_type := str(boss_ids[randi() % boss_ids.size()])
		var bdata := Game.enemy(boss_type)
		var new_boss = _spawn_zombie(boss_type, bpos)
		if new_boss == null:
			# 生成上限挡住时不要提前标记已生成，否则血条在但 Boss 永远不存在。
			return
		boss = new_boss
		boss_spawned = true
		_spawn_zombie("walker", bpos + Vector2(-90, 60))
		_spawn_zombie("walker", bpos + Vector2(110, -40))
		var boss_name := str(bdata.get("name", "高威胁目标"))
		hud.banner("高威胁目标", boss_name, UI.RED)
		hud.log("封锁区深处传来不正常的动静。", "warn")
		hud.set_boss(boss_name, 1.0, true)
		Sfx.play("boss_roar", -4.0)
		shake(10.0)

func _update_ambient(delta: float) -> void:
	_ambient_t -= delta
	if _ambient_t <= 0.0:
		_ambient_t = randf_range(5.0, 10.0)
		if randf() < 0.7:
			var p: Vector2 = (player.global_position as Vector2) + Vector2.RIGHT.rotated(randf() * TAU) * randf_range(300, 900)
			Sfx.play_at("zombie_groan", p, -16.0, randf_range(0.75, 1.05))

func _update_landmarks() -> void:
	if player == null:
		return
	var pp: Vector2 = player.global_position
	for b in layout.get("buildings", []):
		var key: String = "%s_%s" % [str(b.get("plot", Vector2i.ZERO)), b["name"]]
		if _visited.has(key):
			continue
		var r: Rect2 = b["rect"]
		if r.grow(40).has_point(pp):
			_visited[key] = true
			if not preview:
				Game.quest_event("investigate", 1, str(b.get("kind", "")))
			hud.banner("发现区域", "%s  /  %s" % [b["cn"], b["name"]], UI.AMBER)
			hud.log("发现区域：%s" % b["cn"], "loot")
			Sfx.play("fog_clear", -9.0)

func emit_noise(pos: Vector2, radius: float) -> void:
	for z in zombies:
		if not is_instance_valid(z) or z.dead:
			continue
		if z.global_position.distance_to(pos) < radius:
			z.alert(pos)

# ---------------------------------------------------------------- 生成
func _inventory_has(id: String) -> bool:
	for it in model.items:
		if str(it.get("id", "")) == id:
			return true
	return false

func _count_inv_id(id: String) -> int:
	var n := 0
	for it in model.items:
		if str(it.get("id", "")) == id:
			n += model.count_of(it)
	return n

func _ensure_melee_ready() -> void:
	# 无头自检用：存档里没有近战武器时临时塞一把砍刀，避免近战测试假失败。
	if player.melee_weapon.is_empty():
		player.melee_weapon = player._flatten(Game.item("w_machete"), "melee")

func _spawn_zombie(type_id: String, pos: Vector2) -> Node:
	if zombies.size() >= ZOMBIE_CAP:
		return null
	var z = preload("res://scripts/Zombie.gd").new()
	z.setup(self, type_id, pos)
	world.add_child(z)
	zombies.append(z)
	return z

func _spawn_loot(type_id: String, pos: Vector2, special: bool = false) -> Node:
	# 清理已失效/已取空的节点，避免长战局数组和遍历无限增长。
	for i in range(loot_nodes.size() - 1, -1, -1):
		var old = loot_nodes[i]
		if not is_instance_valid(old) or bool(old.get("depleted")):
			loot_nodes.remove_at(i)
	if loot_nodes.size() >= 80:
		var oldest = loot_nodes.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	var l = preload("res://scripts/LootNode.gd").new()
	l.raid = self
	l.setup(type_id, special)
	l.global_position = pos
	if special:
		l.scale = Vector2(1.25, 1.25)
	world.add_child(l)
	loot_nodes.append(l)
	return l

func generate_loot(type_id: String) -> Array:
	var table: Dictionary = Game.loot_tables.get(type_id, Game.loot_tables.get("supply", {}))
	var pool: Array = table.get("items", ["ammo_box", "medkit"])
	# 出量：普通 1–2 件、困难 2–3 件（较旧版各少 1 件）。
	var n := (2 if Game.difficulty == 1 else 1) + randi() % 2
	# 探索等级加成：搜刮容量（每级 +8% 概率多出一件）。
	if randf() < 0.08 * float(Game.explore_level()):
		n += 1
	var out: Array = []
	for i in n:
		out.append(_weighted_loot_pick(pool))
	return out

func _weighted_loot_pick(pool: Array) -> String:
	# 先按稀有度分组，再按稀有度权重抽取，避免同稀有度物品数量影响最终掉率。
	var groups: Dictionary = {}
	for raw in pool:
		var id := str(raw)
		if id == "":
			continue
		var r := str(Game.item(id).get("rarity", "common"))
		if not groups.has(r):
			groups[r] = []
		groups[r].append(id)
	if groups.is_empty():
		return "medkit"
	# 困难用原始权重（稀有以上 32%），普通用 [54,26,12,6,2]（稀有以上 20%）。
	var weights: Dictionary = RARITY_WEIGHTS if Game.difficulty == 1 else RARITY_WEIGHTS_NORMAL
	var total := 0.0
	for r in groups.keys():
		total += float(weights.get(str(r), 1.0))
	var roll := randf() * total
	for r in groups.keys():
		roll -= float(weights.get(str(r), 1.0))
		if roll <= 0.0:
			var bucket: Array = groups[r]
			return str(bucket[randi() % bucket.size()])
	var last: Array = groups[groups.keys()[groups.size() - 1]]
	return str(last[randi() % last.size()])

## Boss 军需箱：随机掉落稀有及以上物品（专属除外），稀有度权重按难度分配。
func _boss_loot() -> Array:
	var groups := {"rare": [], "epic": [], "legendary": []}
	for id in Game.items.keys():
		var sid := str(id)
		if sid.begins_with("uq_") or Game.BOSS_LOOT_EXCLUDE.has(sid):
			continue
		var r := str(Game.items[id].get("rarity", ""))
		if groups.has(r):
			groups[r].append(sid)
	var weights: Dictionary = RARITY_WEIGHTS if Game.difficulty == 1 else RARITY_WEIGHTS_NORMAL
	var n := 3 + (1 if Game.difficulty == 1 else 0)
	if randf() < 0.08 * float(Game.explore_level()):
		n += 1
	var out: Array = []
	for i in n:
		var total := 0.0
		for r in groups.keys():
			total += float(weights.get(str(r), 0.0))
		var roll := randf() * total
		for r in groups.keys():
			roll -= float(weights.get(str(r), 0.0))
			if roll <= 0.0:
				var bucket: Array = groups[str(r)]
				if not bucket.is_empty():
					out.append(str(bucket[randi() % bucket.size()]))
				break
	return out

func spawn_acid(pos: Vector2, dir: Vector2, dmg: int) -> void:
	var a = preload("res://scripts/Acid.gd").new()
	a.setup(self, pos, dir, dmg)
	projectile_root.add_child(a)

func explode(pos: Vector2, radius: float, dmg: int) -> void:
	fx.explosion(pos, radius)
	Sfx.play_at("intro_boom", pos, -3.0, 0.9)
	if player and player.alive and player.global_position.distance_to(pos) < radius:
		player.take_damage(dmg, pos, "explosion")
	var list := zombies.duplicate()
	for z in list:
		if is_instance_valid(z) and not z.dead and z.global_position.distance_to(pos) < radius:
			z.take_damage(int(dmg * 0.8), (z.global_position - pos).normalized(), false)

# ---------------------------------------------------------------- 事件回调
## 该丧尸当前是否在玩家视野内（视野锥 / 近身余光）。小地图与画面显示共用。
func zombie_seen(z: Node) -> bool:
	# 节流 pass 已把显隐结果写进丧尸元数据；这里只读缓存（小地图/Hud 每帧调用零开销）。
	if vision_cone == null or not vision_cone.enabled or player == null:
		return true
	if z.has_meta("vc_vis"):
		return bool(z.get_meta("vc_vis"))
	# 刚生成还没跑过节流判定的：退化成距离/朝向快查，不做 LOS。
	var to: Vector2 = z.global_position - player.global_position
	var dist := to.length()
	if dist <= float(vision_cone.near_radius):
		return true
	if dist > float(vision_cone.cone_radius):
		return false
	return absf(player.aim.angle_to(to)) <= float(vision_cone.cone_half_angle)

# ---------------------------------------------------------------- 随机事件
## 每局开始掷事件：补给容器增多 / 特定丧尸聚集 / 空投军需。
func _roll_random_events() -> void:
	if preview and not _args.has("--forceevent"):
		return
	var events: Array = []
	if _force_events or randf() < 0.32:
		var p := _event_point()
		if p != Vector2.ZERO:
			for i in 3 + randi() % 2:
				var lp: Vector2 = p + Vector2.RIGHT.rotated(randf() * TAU) * randf_range(30.0, 130.0)
				var l := _spawn_loot("supply", lp)
				if l and randf() < 0.4:
					l.items_override = generate_loot("military")
			events.append("补给队残骸：一处区域散落着大量容器")
	if _force_events or randf() < 0.30:
		var p2 := _event_point()
		if p2 != Vector2.ZERO:
			var types := ["walker", "runner", "spitter", "bloater"]
			var t := str(types[randi() % types.size()])
			for i in 5 + randi() % 4:
				_spawn_zombie(t, p2 + Vector2.RIGHT.rotated(randf() * TAU) * randf_range(40.0, 180.0))
			events.append("变异聚集：一批「%s」在附近游荡" % str(Game.enemy(t).get("name", t)))
	if _force_events or randf() < 0.22:
		var p3 := _event_point()
		if p3 != Vector2.ZERO:
			var l3 := _spawn_loot("military", p3, true)
			if l3:
				l3.display_name = "空投军需"
			events.append("军需空投：一枚补给罐落在了封锁区里")
	if events.is_empty():
		hud.log("封锁区今天相对平静。", "info")
		return
	for e in events:
		hud.log(str(e))
	# 延迟弹出横幅，避免同帧被“进入封锁区”banner 覆盖。
	get_tree().create_timer(1.6).timeout.connect(func() -> void:
		if is_instance_valid(hud) and not game_over:
			for e in events:
				hud.banner("随机事件", str(e), UI.AMBER)
	)

## 随机事件落点：离玩家 500–1500px、不在墙内。
func _event_point() -> Vector2:
	if player == null:
		return Vector2.ZERO
	for i in 24:
		var p := Vector2(randf_range(120.0, MapData.W - 120.0), randf_range(120.0, MapData.H - 120.0))
		var d := p.distance_to(player.global_position)
		if d > 500.0 and d < 1500.0 and not MapData._inside_any_wall(p, layout, 24.0):
			return p
	return Vector2.ZERO

func on_zombie_killed(z: Node, _type_id: String) -> void:
	kills += 1
	if not preview:
		Game.add_explore_exp(Game.EXPLORE_KILL_EXP)  # 击杀 → 探索经验
		Game.quest_event("kill", 1, _type_id)
	if z == boss:
		boss = null
		boss_killed = true
		_bonus_scrap += 250
		hud.set_boss("", 0.0, false)
		var boss_name := str(z.data.get("name", "Boss"))
		hud.banner("威胁解除", "%s 已倒下 / 军需箱掉落" % boss_name, UI.GREEN)
		hud.log("%s倒下。军需箱就在附近。" % boss_name, "loot")
		Sfx.play("boss_die_voice", -4.0)
		var l := _spawn_loot("military", z.global_position + Vector2(0, 10), true)
		if l:
			l.items_override = _boss_loot()
			l.display_name = "军需箱"
		return
	if randf() < 0.16 * (1.0 + 0.08 * float(Game.explore_level())):
		var l2 := _spawn_loot("supply", z.global_position + Vector2(randf_range(-18, 18), 6))
		if l2 and randf() < 0.5:
			l2.items_override = ["medkit"] if randf() < 0.5 else ["stimulant"]

func on_player_death() -> void:
	if game_over:
		return
	game_over = true
	extracting = false
	hud.set_extract(false, 0.0)
	hud.banner("信号丢失", "背包与当前装备全部丢失", UI.RED)
	hud.log("你倒下了。背包与装备留在封锁区，仓库保留。", "warn")
	Sfx.play("jingle_defeat", -5.0)
	_commit_failure()   # 结算先于 1.7s 演出：演出期间退出/强杀也不会跳过失败结算
	await get_tree().create_timer(1.7).timeout
	_show_failure()

## 失败结算提交（死亡瞬时/放弃共用）：先落盘，演出与面板只是展示
func _commit_failure() -> void:
	if _failure_committed:
		return
	_failure_committed = true
	var lost: Array = []
	var all_items: Array = model.items.duplicate()
	all_items.append_array(overflow_items)
	all_items.append_array(attachment_model.items)
	all_items.append_array(attach_overflow)
	for eid in [Game.weapon_id, Game.secondary_id, Game.melee_id, Game.armor_id]:
		if str(eid) != "":
			all_items.append({"id": str(eid)})
	for it in all_items:
		lost.append(str(it.get("id", "")))
	if not preview:
		# 配件和背包一起丢失；撤离成功才会保留当前配件槽。
		Game.attachments = []
		Game.attachment_layout = []
		Game.end_raid(false, all_items, kills, raid_time)
	_failure_info = {
		"success": false, "earned": 0, "kills": kills, "time": raid_time,
		"difficulty": Game.difficulty, "kept": [], "lost": lost,
	}

func _show_failure() -> void:
	if result_shown:
		return
	result_shown = true
	_commit_failure()
	hud.show_result(false, _failure_info)

func _succeed() -> void:
	if result_shown:
		return
	result_shown = true
	game_over = true
	extracting = false
	hud.set_extract(false, 0.0)
	Sfx.play("jingle_escape", -4.0)
	var all_items: Array = model.items.duplicate()
	all_items.append_array(overflow_items)
	var attach_ids: Array = []
	for it in attachment_model.items:
		attach_ids.append(str(it.get("id", "")))
	attach_ids.append_array(attach_overflow)
	var equip_ids: Array = []
	if player and not preview:
		# 装备和配件不塞回仓库；撤离时直接保存为营地当前装备，避免重复和回营地被重置。
		Game.persist_loadout(player)
		var all_attach: Array = attachment_model.items.duplicate()
		for aid in attach_overflow:
			all_attach.append({"id": str(aid)})
		Game.persist_attachments(all_attach)
	if player:
		for w in [player.weapon, player.secondary_weapon, player.melee_weapon, player.armor_item]:
			var wid := str(w.get("id", ""))
			if wid != "":
				equip_ids.append(wid)
	if not preview:
		Game.quest_event("extract", 1)
		Game.end_raid(true, all_items, kills, raid_time, _bonus_scrap, _explore_start)
	var kept: Array = []
	for it in all_items:
		var id := str(it.get("id", "")) if it is Dictionary else str(it)
		if not id.is_empty():
			var count := maxi(1, int(it.get("count", 1))) if it is Dictionary else 1
			for i in count:
				kept.append(id)
	kept.append_array(equip_ids)
	kept.append_array(attach_ids)
	var earned: int = _bonus_scrap if preview else int(round(float(_bonus_scrap) * float(Game.difficulty_mul()["value"])))
	var info := {
		"success": true, "earned": earned, "kills": kills, "time": raid_time,
		"difficulty": Game.difficulty, "kept": kept, "lost": [],
		"carried_value": Game.carried_value(kept),
		"explore_before": _explore_start if not preview else Game.explore_exp, "explore_after": Game.explore_exp,
	}
	if not preview:
		Game.last_result.merge(info, true)
	hud.show_result(true, info)

# ---------------------------------------------------------------- 背包 / 交互
func open_loot(node: Node) -> void:
	if touch_controls != null:
		touch_controls.visible = false

	if node == null or not node.can_search():
		return
	_loot_open = node
	node.search()
	if node.depleted:
		_loot_open = null
		hud.log("容器已经空了。", "warn")
		return
	node.whiff()
	Sfx.play("fac_scavenge", -4.0)
	hud.set_prompt("")
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var right := InventoryModel.new(10, 8)
	for id in node.items:
		right.auto_place(str(id))
	# 物品先以灰底转圈占位；一次只让一件进入倒计时，前一件显现后才开始下一件。
	var first := true
	for it in right.items:
		var id := str(it.get("id", ""))
		it["hidden"] = true
		it["reveal_delay"] = _reveal_delay(id)
		it["reveal_t"] = -1.0
		if first:
			it["reveal_t"] = float(it["reveal_delay"])
			first = false
	inventory_ui.open_raid(model, right, "loot", "容器 / " + str(node.display_name), node, attachment_model, node.items)

func _reveal_delay(id: String) -> float:
	var base := 0.7
	match str(Game.item(id).get("rarity", "common")):
		"uncommon": base = 0.9
		"rare": base = 1.15
		"epic": base = 1.5
		"legendary": base = 1.9
	# 探索等级「搜刮速度」：显现等待按比例缩短。
	return base if training_mode else base * (1.0 - clampf(float(Game.explore_bonuses().get("reveal_speed", 0.0)), 0.0, 0.6))

func _ground_debug() -> Array:
	var out: Array = []
	for l in loot_nodes:
		if is_instance_valid(l) and str(l.display_name).begins_with("丢弃的"):
			out.append({"name": str(l.display_name), "items": l.items.duplicate(), "depleted": l.depleted})
	return out

func drop_item(item_id: String) -> void:
	if item_id == "" or player == null:
		return
	var d := Game.item(item_id)
	# 附近已有丢弃堆时追加，避免同一件物品被拆成多个地面节点后重复显示/拾取。
	var merged := _consolidate_dropped_nodes()
	# 只并入脚边（160px 内）的丢弃堆；走远后再丢=新位置新堆，不再飞回第一次丢弃点。
	if merged and (merged.global_position as Vector2).distance_to(player.global_position) < 160.0:
		merged.items.append(item_id)
		merged.items_override.append(item_id)
		merged.searched = true
		merged.display_name = "丢弃的物品"
		merged.refresh_after_take()
		return
	# 丢在 80–105 px 外：不会和脚下的其他搜刮点图标/标签叠在一起，也能看清丢弃物图标。
	var ang := randf() * TAU
	var pos: Vector2 = (player.global_position as Vector2) + Vector2.RIGHT.rotated(ang) * randf_range(80.0, 105.0)
	var l = _spawn_loot("supply", pos)
	if l:
		l.set_custom("丢弃物" if item_id == "" else "丢弃的 %s" % str(d.get("name", item_id)), str(d.get("icon", "ac_ration_pouch")), [item_id])

func open_inventory() -> void:
	if game_over or get_tree().paused:
		return

	# 触屏：显式隐藏操作按钮层（背包界面打开期间不显示）。
	if touch_controls != null:
		touch_controls.visible = false
	if inventory_ui.visible:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	var right := InventoryModel.new(10, 8)
	var ids := collect_ground_ids()
	for id in ids:
		right.auto_place(str(id))
	inventory_ui.open_raid(model, right, "ground", "地面", null, attachment_model, ids)

func collect_ground_ids() -> Array:
	var out: Array = []
	if player == null:
		return out
	_consolidate_dropped_nodes()
	for l in loot_nodes.duplicate():
		if not is_instance_valid(l) or l.depleted:
			continue
		if not str(l.display_name).begins_with("丢弃的"):
			continue
		if (l.global_position as Vector2).distance_to(player.global_position) > 320.0:
			continue
		if not l.searched:
			l.search()
		for id in l.items:
			out.append(str(id))
	return out

func _consolidate_dropped_nodes() -> Node:
	if player == null:
		return null
	var first: Node = null
	for l in loot_nodes.duplicate():
		if not is_instance_valid(l) or l.depleted:
			continue
		if not str(l.display_name).begins_with("丢弃"):
			continue
		if (l.global_position as Vector2).distance_to(player.global_position) > 160.0:
			continue
		if not l.searched:
			l.search()
		if first == null:
			first = l
		elif l != first:
			first.items.append_array(l.items)
			first.items_override.append_array(l.items)
			l.items.clear()
			l.items_override.clear()
			l._deplete()
	if first:
		first.display_name = "丢弃的物品"
		first.refresh_after_take()
	return first

func take_ground_item(id: String) -> void:
	# 地面条目与面板一致（320px 内），按来源扣减：取"含该物品且最近"的丢弃堆。
	# 此前扫描全图删第一个匹配 id，会扣到 900px 外的同名堆，而面板只显示脚边 320px。
	if player == null:
		return
	var best: Node = null
	var best_d := 1e12
	for l in loot_nodes:
		if not is_instance_valid(l) or l.depleted:
			continue
		if not str(l.display_name).begins_with("丢弃的"):
			continue
		if not (l.items as Array).has(id):
			continue
		var d: float = (l.global_position as Vector2).distance_to(player.global_position)
		if d > 320.0:
			continue
		if d < best_d:
			best_d = d
			best = l
	if best:
		(best.items as Array).erase(id)
		best.refresh_after_take()

func close_inventory() -> void:

	if touch_controls != null:
		touch_controls.visible = not game_over
	inventory_ui.visible = false
	_loot_open = null
	get_tree().paused = false
	if not game_over:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

func use_item_from_inventory(index: int) -> void:
	if player:
		player.use_slot(index)

func quick_slot_id(slot: int) -> String:
	return Game.quick_slot_id(slot)

func assign_quick(slot: int, id: String) -> bool:
	return Game.assign_quick(slot, id)

func return_to_camp() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.clear_result()
	main.goto_camp()

func abandon_raid() -> void:
	if result_shown or _failure_committed:
		return   # 死亡已先行提交结算：放弃按钮不再重复扣
	result_shown = true
	get_tree().paused = false
	if not preview:
		var all_items: Array = model.items.duplicate()
		all_items.append_array(overflow_items)
		all_items.append_array(attachment_model.items)
		# 放弃同样按失败结算：配件不保留，避免“放弃保配件”与死亡规则冲突。
		Game.attachments = []
		Game.attachment_layout = []
		Game.end_raid(false, all_items, kills, raid_time)
	Game.clear_result()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	main.goto_camp()
