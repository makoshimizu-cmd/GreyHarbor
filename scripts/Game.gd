extends Node
## 全局状态：存档、库存、装备、经济、数据表。

const SAVE_PATH := "user://greyharbor_save.json"
const DATA_ITEMS := "res://data/items.json"
const DATA_NPCS := "res://data/npcs.json"
const DATA_ENEMIES := "res://data/enemies.json"
const DATA_LOOT := "res://data/loot.json"
const DATA_RECIPES := "res://data/recipes.json"
const FIRE_TIME_EPS := 0.000001

var items: Dictionary = {}
var npcs: Dictionary = {}
var quests: Dictionary = {}
var enemies: Dictionary = {}
var loot_tables: Dictionary = {}
var recipes: Dictionary = {}

# —— 实际在搜打撤模式里流通的物品判定（供其它模式筛选“已调好平衡”的物品）——
const BOSS_LOOT_EXCLUDE := ["w_enhanced_pistol", "w_heavy_pistol", "w_em_mg", "w_antimateriel_pistol"]   # w_mg/w_laser 已上架流通，移出排除表
const AIRDROP_FIXED := ["w_svd", "ar_plate_armor", "high_scope"]
const START_KIT := ["w_m1911", "w_machete", "ar_vest", "dot_sight", "ammo_box", "gold_watch", "medkit", "stim"]
var _circ_cache: Dictionary = {}


## 这件物品在搜打撤模式里是否有获取途径（商店/任务/掉落/Boss箱/空投/初始物资）
func circulating(id: String) -> bool:
	if _circ_cache.is_empty():
		_build_circulation()
	return _circ_cache.has(id)


func circulation_count() -> int:
	if _circ_cache.is_empty():
		_build_circulation()
	return _circ_cache.size()


func _build_circulation() -> void:
	_circ_cache.clear()
	for npc_id in npcs.keys():
		var n: Dictionary = npcs[npc_id]
		for raw in n.get("shop", []):
			_circ_cache[str(raw)] = true
		for raw in n.get("unique_shop", []):
			_circ_cache[str(raw)] = true
		for q in n.get("quests", []):
			var ri := str(q.get("reward_item", ""))
			if ri != "":
				_circ_cache[ri] = true
	for lid in loot_tables.keys():
		for raw in loot_tables[lid].get("items", []):
			_circ_cache[str(raw)] = true
	for raw in START_KIT:
		_circ_cache[str(raw)] = true
	for raw in AIRDROP_FIXED:
		_circ_cache[str(raw)] = true
	# Boss 军需箱：非专属、稀有以上，且不在排除表里
	for raw in items.keys():
		var sid := str(raw)
		if BOSS_LOOT_EXCLUDE.has(sid):
			continue
		var r := str(items[raw].get("rarity", "common"))
		if not sid.begins_with("uq_") and ["rare", "epic", "legendary"].has(r):
			_circ_cache[sid] = true

# 仓库物品 id：setter 带膨胀取证（异常增长时打印调用栈到日志）
var _stash: Array = []
## 触屏判定：--forcetouch 可在桌面强制启用全部触屏路径（复现/调试移动端问题）
var _force_touch := false

func is_touch() -> bool:
	return DisplayServer.is_touchscreen_available() or _force_touch
var stash: Array = []:
	get:
		return _stash
	set(v):
		if v != null and _stash.size() > 0 and v.size() > _stash.size() + 15:
			var st := get_stack()
			push_warning("STASH_GROW %d -> %d
%s" % [_stash.size(), v.size(), str(st) if st else "(无调用栈)"])
		_stash = v
var backpack: Array = []           # 营地背包 / 出击前携带
var scrap: int = 160
var weapon_id: String = "w_m1911"
var secondary_id: String = ""
var melee_id: String = "w_machete"
var armor_id: String = ""
var attachments: Array = []        # 出击时带入的 4x3 配件槽（兼容只存 id 的旧格式）
var backpack_layout: Array = []    # 背包精确布局 {id,x,y,rot}，保留旋转
var stash_layout: Array = []       # 仓库精确布局
var attachment_layout: Array = []  # 配件槽精确布局
var medkit_stock: int = 1
var stim_stock: int = 1
var difficulty: int = 0            # 0 常规 / 1 危险
var reputation: int = 0            # 完成 NPC 委托获得
var quick_slots: Array = ["", "", ""]
var vendor_scrap: Dictionary = {}  # NPC -> 当前可用于收购的废料
var vendor_unique_stock: Dictionary = {}  # NPC -> 本次刷新可购买的专属装备
var vendor_common_stock: Dictionary = {}   # NPC -> 本次刷新的普通货架（按稀有度概率上架）
var vendor_buybacks: Dictionary = {}  # NPC -> [{id, price}] 本次进店的回购条目（按卖出价），离开商店即清空
var stats: Dictionary = {"raids": 0, "extracts": 0, "deaths": 0, "kills": 0, "scrap_earned": 0}
var settings: Dictionary = {"music": 0.55, "sfx": 0.85}
var last_result: Dictionary = {}
# RPG 双体系：武器熟练度（按种类使用命中攒 exp）+ 探索等级（撤离价值 / 击杀攒 exp）。
var weapon_exp: Dictionary = {}    # class -> float
var explore_exp: float = 0
var uniques_found: Array = []      # 已收集过的 uq_ 独特物品 id（记录用）
const WEXP_LEVELS := [40, 120, 260, 440, 660]      # 武器每级阈值（累计）
const EEXP_LEVELS := [200, 500, 900, 1400, 2000, 2800, 3700, 4800]   # 探索每级阈值（累计，8 级长线）
const WEXP_GAIN := {"smg": 0.6, "pistol": 1.0, "rifle": 1.0, "shotgun": 1.2, "sniper": 3.0, "melee": 1.5}
const EXPLORE_KILL_EXP := 5.0
const EXPLORE_EVAC_FLAT := 40.0
# 每个栏位独立接取、累计和刷新。
const SIDE_SLOTS := 4
var side_quests: Array[Dictionary] = []
var side_completed := 0

const SIDE_POOL := [
	{"type": "kill_any", "target": 10, "scrap": 60, "exp": 48},
	{"type": "kill", "target_type": "walker", "target": 12, "scrap": 70, "exp": 56},
	{"type": "kill", "target_type": "runner", "target": 8, "scrap": 95, "exp": 76},
	{"type": "kill", "target_type": "spitter", "target": 6, "scrap": 105, "exp": 84},
	{"type": "kill", "target_type": "bloater", "target": 6, "scrap": 105, "exp": 84},
	{"type": "kill", "target_type": "fatty", "target": 5, "scrap": 115, "exp": 92},
	{"type": "kill", "target_type": "brute", "target": 4, "scrap": 135, "exp": 108},
	{"type": "kill", "target_type": "hound", "target": 5, "scrap": 125, "exp": 100},
	{"type": "collect_cat", "cat": "weapon", "target": 2, "scrap": 95, "exp": 76},
	{"type": "collect_cat", "cat": "melee", "target": 2, "scrap": 75, "exp": 60},
	{"type": "collect_cat", "cat": "armor", "target": 1, "scrap": 95, "exp": 76},
	{"type": "collect_cat", "cat": "med", "target": 3, "scrap": 75, "exp": 60},
	{"type": "collect_cat", "cat": "stim", "target": 3, "scrap": 75, "exp": 60},
	{"type": "collect_cat", "cat": "explosive", "target": 2, "scrap": 85, "exp": 68},
	{"type": "collect_cat", "cat": "buff", "target": 3, "scrap": 85, "exp": 68},
	{"type": "collect_cat", "cat": "junk", "target": 4, "scrap": 65, "exp": 52},
	{"type": "extract", "target": 1, "scrap": 85, "exp": 68}
]
const SIDE_CAT_NAMES := {
	"weapon": "枪械", "melee": "近战武器", "armor": "护甲", "med": "药品",
	"stim": "药剂", "explosive": "投掷物", "buff": "配件", "junk": "杂物",
}

# 武器熟练度特权：class -> {level: {bonus_key: value}}；同键跨级累加。
const WPERKS := {
	"smg": {1: {"move_spread": -0.12}, 2: {"move_spread": -0.24}, 3: {"run_speed": 0.05}, 4: {"spread": -0.10}, 5: {"sprint_spread": -0.40}},
	"sniper": {1: {"spread": -0.15}, 2: {"crit": 0.05}, 3: {"headshot": 0.15}, 4: {"ads_spread": -0.25}, 5: {"pierce": 1}},
	"rifle": {1: {"dmg": 0.04}, 2: {"recoil": -0.10}, 3: {"mag": 0.15}, 4: {"dmg": 0.08}, 5: {"pierce": 1}},
	"shotgun": {1: {"reload": -0.10}, 2: {"spread": -0.10}, 3: {"knock": 0.20}, 4: {"dmg": 0.05}, 5: {"reload": -0.20}},
	"pistol": {1: {"reload": -0.10}, 2: {"rpm": 0.08}, 3: {"crit": 0.05}, 4: {"reload": -0.18}, 5: {"dmg": 0.06}},
	"melee": {1: {"melee_dmg": 0.06}, 2: {"melee_speed": 0.08}, 3: {"melee_range": 8.0}, 4: {"melee_dmg": 0.12}, 5: {"stamina_cost": -0.15}},
}
const WPERK_TEXT := {
	"smg": {1: "跑打：移动散布 -12%", 2: "跑打：移动散布 -24%", 3: "跑打：移动速度 +5%", 4: "跑打：整体散布 -10%", 5: "跑打：冲刺散布惩罚 -40%"},
	"sniper": {1: "精准：散布 -15%", 2: "精准：暴击 +5%", 3: "精准：爆头伤害 +15%", 4: "精准：ADS 散布 -25%", 5: "精准：穿透 +1"},
	"rifle": {1: "火力：伤害 +4%", 2: "压制：后坐 -10%", 3: "续航：弹匣 +15%", 4: "火力：伤害 +8%", 5: "火力：穿透 +1"},
	"shotgun": {1: "速装：换弹 -10%", 2: "收束：散布 -10%", 3: "重击：击退 +20%", 4: "火力：伤害 +5%", 5: "速装：换弹 -20%"},
	"pistol": {1: "速换：换弹 -10%", 2: "速射：射速 +8%", 3: "精准：暴击 +5%", 4: "速换：换弹 -18%", 5: "火力：伤害 +6%"},
	"melee": {1: "重击：近战伤害 +6%", 2: "迅捷：攻速 +8%", 3: "长刃：范围 +8", 4: "重击：近战伤害 +12%", 5: "耐力：近战体力消耗 -15%"},
}
# 探索等级特权：level -> {bonus_key: value}（同键跨级累加）
const EPERKS := {
	1: {"carry": 5.0}, 2: {"stamina_max": 10.0}, 3: {"reveal_speed": 0.15}, 4: {"stamina_regen": 0.15},
	5: {"sell_price": 0.10}, 6: {"carry": 10.0}, 7: {"reveal_speed": 0.15}, 8: {"sell_price": 0.15},
}
const EPERK_TEXT := {
	1: "负重上限 +5", 2: "体力上限 +10", 3: "搜刮速度：显现等待 -15%", 4: "体力回复 +15%",
	5: "卖出价格 +10%", 6: "负重上限 +10（累计 +15）", 7: "搜刮速度：显现等待再 -15%", 8: "卖出价格 +15%（累计 +25%）",
}

const VENDOR_SCRAP_LOW := 1200   # 提高持有量：大部分装备（卖出价≤1200）都能直接卖出
const VENDOR_SCRAP_HIGH := 3200

# 普通补给站已删除：所有商店来自联络人货单（npcs.json 的 shop 字段）。

func _ready() -> void:
	randomize()
	_setup_input()
	_load_data()
	var loaded := load_game()
	if not loaded:
		# 存档不存在或损坏时回到安全初始档；坏档已由 load_game 备份。
		stash = ["ar_vest", "dot_sight", "ammo_box", "gold_watch"]
		backpack = ["medkit", "stim"]
		attachments = []
		backpack_layout = []
		stash_layout = []
		attachment_layout = []
		quick_slots = ["", "", ""]
		save_game()

func _load_data() -> void:
	items = _read_json(DATA_ITEMS)
	npcs = _read_json(DATA_NPCS)
	enemies = _read_json(DATA_ENEMIES)
	loot_tables = _read_json(DATA_LOOT)
	recipes = _read_json(DATA_RECIPES)

func effect_summary(d: Dictionary) -> String:
	var text := str(d.get("effect_text", ""))
	if text != "":
		return text
	var e = d.get("effect", null)
	if typeof(e) != TYPE_DICTIONARY:
		return ""
	var labels := {
		"dmg": "伤害", "dmg_melee": "近战伤害", "melee_dmg": "近战伤害",
		"spread": "散布", "reload": "换弹", "recoil": "后坐",
		"mag": "弹匣", "armor": "护甲", "range": "射程", "pierce": "穿透",
		"speed": "移速", "heal": "治疗", "rpm": "射速", "melee_speed": "近战攻速",
		"explosive_dmg": "爆炸物伤害", "explosive_radius": "爆炸范围", "explosive_resist": "爆炸减伤",
		"ranged_resist": "远程减伤", "melee_resist": "近战减伤", "noise": "噪音",
		"crit": "暴击率", "ads_spread": "ADS散布", "damage_reduce": "受到伤害",
		"pierce_chance": "穿透概率",
		"armor_pct": "护甲强化",
		"carry": "负重上限",
		"noise_mul": "噪音",
		"mags": "备用弹匣",
		"vision": "视野",
	}
	var classes := {"pistol": "手枪", "smg": "冲锋枪", "rifle": "步枪", "shotgun": "霰弹枪", "sniper": "狙击枪", "melee": "近战"}
	var parts: Array = []
	for raw_key in e.keys():
		var key := str(raw_key)
		var base := key
		var cls := ""
		for ck in classes.keys():
			if key.ends_with("_" + str(ck)):
				base = key.substr(0, key.length() - str(ck).length() - 1)
				cls = str(classes[ck])
				break
		var label := str(labels.get(base, base))
		if cls != "":
			label = cls + label
		if base == "dmg":
			# dmg 词条只作用于枪械；类前缀（手枪/步枪…）保持“X伤害”读法
			label = (cls + "伤害") if cls != "" else "枪械伤害"
		var v := float(e[raw_key])
		var pct := int(round(v * 100.0))
		if base == "noise_mul":
			# 直接乘数语义：0.85 显示为 -15%
			pct = int(round((v - 1.0) * 100.0))
		# spread/recoil 数值符号即显示符号（-0.2 → 散布 -20%）；
		# reload/damage_reduce 存“负值=提升”，显示取反（-0.15 → 换弹 +15%）。
		if ["reload", "damage_reduce"].has(base):
			pct = -pct
		if base == "armor" or base == "pierce" or base == "carry" or base == "mags":
			parts.append("%s %+d" % [label, int(round(v))])
		elif ["explosive_resist", "ranged_resist", "melee_resist"].has(base):
			parts.append("%s %+d%%" % [label, int(round(v * 100.0))])
		else:
			parts.append("%s %+d%%" % [label, pct])
	return " / ".join(parts)

func _valid_item_id(id: String, types: Array = []) -> bool:
	if id == "" or not items.has(id):
		return false
	return types.is_empty() or types.has(str(item(id).get("type", "")))

func _clean_ids(raw, types: Array = []) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for v in raw:
		var id := str(v.get("id", "")) if typeof(v) == TYPE_DICTIONARY else str(v)
		if _valid_item_id(id, types):
			out.append(id)
	return out

func _sync_layout(layout: Array, ids: Array) -> Array:
	var wanted: Dictionary = {}
	for raw in ids:
		var id := str(raw.get("id", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
		if not _valid_item_id(id):
			continue
		wanted[id] = int(wanted.get(id, 0)) + 1
	var out: Array = []
	var used: Dictionary = {}
	for raw in layout:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = raw
		var id := str(e.get("id", ""))
		var cnt := maxi(1, int(e.get("count", 1)))
		var left := int(wanted.get(id, 0)) - int(used.get(id, 0))
		if left <= 0:
			continue
		var take := mini(cnt, left)
		var e2: Dictionary = e.duplicate(true)
		e2["id"] = id
		e2["count"] = take
		out.append(e2)
		used[id] = int(used.get(id, 0)) + take
	for id in wanted.keys():
		var left := int(wanted[id]) - int(used.get(id, 0))
		for _i in range(left):
			out.append({"id": str(id), "x": -1, "y": -1, "rot": 0, "count": 1})
	return out

func sync_stash_layout() -> void:
	stash_layout = _sync_layout(stash_layout, stash)

func sync_backpack_layout() -> void:
	backpack_layout = _sync_layout(backpack_layout, backpack)

func _backup_bad_save(text: String) -> void:
	var f := FileAccess.open(SAVE_PATH + ".corrupt", FileAccess.WRITE)
	if f:
		f.store_string(text)
	push_warning("存档损坏，已备份到 " + SAVE_PATH + ".corrupt")

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("missing data: " + path)
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	var txt := f.get_as_text()
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("bad json: " + path)
		return {}
	return parsed

# ---------------------------------------------------------------- input
func _setup_input() -> void:
	_add_keys("move_up", [KEY_W, KEY_UP])
	_add_keys("move_down", [KEY_S, KEY_DOWN])
	_add_keys("move_left", [KEY_A, KEY_LEFT])
	_add_keys("move_right", [KEY_D, KEY_RIGHT])
	_add_keys("sprint", [KEY_SHIFT])
	_add_keys("reload", [KEY_R])
	_add_keys("interact", [KEY_E])
	_add_keys("inventory", [KEY_TAB])
	_add_keys("use_item", [KEY_Q])
	_add_keys("quick_1", [KEY_1])
	_add_keys("quick_2", [KEY_2])
	_add_keys("quick_3", [KEY_3])
	_add_keys("switch_weapon", [KEY_X])
	_add_keys("melee", [KEY_F])
	_add_keys("pause", [KEY_ESCAPE])
	_add_mouse("fire", MOUSE_BUTTON_LEFT)
	_add_mouse("aim", MOUSE_BUTTON_RIGHT)

func _add_keys(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k as Key
		if not InputMap.action_has_event(action, ev):
			InputMap.action_add_event(action, ev)

func _add_mouse(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button as MouseButton
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)

# ---------------------------------------------------------------- data helpers
## 优势射程：范围内全额伤害，超出线性衰减（最低 45%）。武器可用 opt_range 覆盖。
const OPT_FRAC := {"pistol": 0.5, "smg": 0.45, "rifle": 0.6, "shotgun": 0.35, "sniper": 0.75}

func opt_range_of(wep: Dictionary) -> float:
	var rng := float(wep.get("range", 900))
	if wep.has("opt_range"):
		return clampf(float(wep["opt_range"]), 50.0, rng)
	return rng * float(OPT_FRAC.get(str(wep.get("class", "pistol")), 0.5))

## 小于 1 的词条缩减默认跑射惩罚，大于等于 1 的值指定完整倍率。
func movement_spread_multiplier(wep: Dictionary, sprint: bool, bonus: float) -> float:
	var base := 1.6 if sprint else 1.25
	var key := "sprint_spread_mul" if sprint else "move_spread_mul"
	var configured := float(wep.get(key, base))
	var penalty := configured - 1.0 if configured >= 1.0 else (base - 1.0) * maxf(0.0, configured)
	return 1.0 + penalty * maxf(0.0, 1.0 + bonus)

func item(id: String) -> Dictionary:
	if not items.has(id):
		push_error("unknown item: " + id)
		return {"name": id, "type": "junk", "shape": [1, 1], "value": 0, "icon": "ac_mag_case"}
	var d: Dictionary = items[id].duplicate(true)
	d["id"] = id
	return d

func enemy(id: String) -> Dictionary:
	return enemies.get(id, {})

func weapon() -> Dictionary:
	return item(weapon_id) if weapon_id != "" and _valid_item_id(weapon_id, ["weapon"]) else {}

func secondary() -> Dictionary:
	return item(secondary_id) if secondary_id != "" and secondary_id != weapon_id and _valid_item_id(secondary_id, ["weapon"]) else {}

func melee() -> Dictionary:
	return item(melee_id) if melee_id != "" and _valid_item_id(melee_id, ["melee"]) else {}

func armor() -> Dictionary:
	return item(armor_id) if armor_id != "" and _valid_item_id(armor_id, ["armor"]) else {}

func armor_value() -> int:
	if armor_id == "":
		return 0
	return int(item(armor_id).get("armor", 0)) + int(item(armor_id).get("bonus_armor", 0))

func rarity_color(r: String) -> Color:
	match r:
		"uncommon": return Color("7fa35a")
		"rare": return Color("5c8fbf")
		"epic": return Color("b06fc9")
		"legendary": return Color("d9a441")
		_: return Color("b9b3a5")

const CLASS_NAMES := {"pistol": "手枪", "smg": "冲锋枪", "rifle": "步枪", "shotgun": "霰弹枪", "sniper": "狙击枪", "melee": "近战"}

func class_label(c: String) -> String:
	return str(CLASS_NAMES.get(c, c))

func type_name(t: String) -> String:
	match t:
		"weapon": return "武器"
		"armor": return "防具"
		"med": return "医疗"
		"stim": return "药剂"
		"buff": return "配件"
		"melee": return "近战"
		"explosive": return "爆炸物"
		"consumable": return "消耗品"
		"junk": return "杂物"
		_: return t

# ---------------------------------------------------------------- stash / economy
func add_stash(id: String) -> void:
	stash.append(id)
	save_game()

func remove_stash_at(idx: int) -> String:
	if idx < 0 or idx >= stash.size():
		return ""
	var id: String = stash[idx]
	stash.remove_at(idx)
	return id

func sell_at(idx: int) -> bool:
	if idx < 0 or idx >= stash.size():
		return false
	var id: String = stash[idx]
	# 已装备的实例不在 stash 里；这里的同 ID 条目是独立重复件，允许出售。
	var val: int = int(round(float(item(id).get("value", 0)) * 0.5 * sell_price_mul()))
	scrap += max(1, val)
	stash.remove_at(idx)
	sync_stash_layout()
	stats["scrap_earned"] = int(stats.get("scrap_earned", 0)) + max(1, val)
	save_game()
	return true

func equip(id: String) -> void:
	var d := item(id)
	if d.get("type", "") == "weapon":
		weapon_id = id
		# 两个武器槽不允许同名同 ID；替换主武器时清掉重复的武器 2。
		if secondary_id == id:
			secondary_id = ""
	elif d.get("type", "") == "melee":
		melee_id = id
	elif d.get("type", "") == "armor":
		armor_id = id
	save_game()

func equip_secondary(id: String) -> void:
	var d := item(id)
	if d.get("type", "") != "weapon" or id == weapon_id:
		return
	secondary_id = id
	save_game()

func buy(id: String, npc_id: String = "") -> bool:
	var price := shop_price(id)
	if scrap < price or not _bag_can_fit(id):
		return false
	# 商店只和出击背包交易，物品不再自动落到仓库。
	backpack.append(id)
	sync_backpack_layout()
	scrap -= price
	note_unique(id)
	if npc_id != "":
		vendor_scrap[npc_id] = vendor_scrap_of(npc_id) + price
	save_game()
	return true

## 出击背包(8x6)能否再放下一件 id。
func _bag_can_fit(id: String) -> bool:
	var m := InventoryModel.new(8, 6)
	Game.load_layout_into(m, backpack, backpack_layout)
	return m.auto_place(id)

func can_add_to_backpack(id: String) -> bool:
	return _bag_can_fit(id)

## 卖出价加成：探索等级「卖出价格」词条（半价基础上乘算）。
func sell_price_mul() -> float:
	return 1.0 + float(explore_bonuses().get("sell_price", 0.0))

func backpack_sell_value(id: String) -> int:
	return maxi(1, int(round(float(item(id).get("value", 0)) * 0.5 * sell_price_mul())))

func can_sell_backpack_to_vendor(npc_id: String, id: String) -> bool:
	return backpack.has(id) and vendor_scrap_of(npc_id) >= backpack_sell_value(id)

func sell_backpack_to_vendor(npc_id: String, id: String) -> bool:
	# 已装备的实例不在 backpack 里；同 ID 条目是独立重复件，允许出售。
	var idx := backpack.find(id)
	if idx < 0:
		return false
	var val: int = backpack_sell_value(id)
	if vendor_scrap_of(npc_id) < val:
		return false
	backpack.remove_at(idx)
	sync_backpack_layout()
	vendor_scrap[npc_id] = vendor_scrap_of(npc_id) - val
	scrap += val
	stats["scrap_earned"] = int(stats.get("scrap_earned", 0)) + val
	# 记入回购条目：玩家可按卖出价（半价）买回，退出商店也保留。
	vendor_add_buyback(npc_id, id, val)
	save_game()
	return true

## 出击背包里按 id 出售一件（商店背包栏右键，堆叠合并后仍按 id 定位）。
func sell_backpack_id(id: String) -> bool:
	var idx := backpack.find(id)
	if idx < 0:
		return false
	return sell_backpack_at(idx)

# ---------------------------------------------------------------- 商人回购（按卖出价，退界面保留）
const VENDOR_BUYBACK_MAX := 12

func vendor_add_buyback(npc_id: String, id: String, price: int) -> void:
	if npc_id == "" or id == "":
		return
	var arr: Array = vendor_buybacks.get(npc_id, [])
	arr.append({"id": id, "price": maxi(1, price)})
	while arr.size() > VENDOR_BUYBACK_MAX:
		arr.pop_front()
	vendor_buybacks[npc_id] = arr

func vendor_buyback_list(npc_id: String) -> Array:
	var arr: Array = vendor_buybacks.get(npc_id, [])
	var out: Array = []
	for e in arr:
		if typeof(e) == TYPE_DICTIONARY and _valid_item_id(str(e.get("id", ""))):
			out.append({"id": str(e["id"]), "price": maxi(1, int(e.get("price", 1)))})
	return out

## 移除第一条 id+price 都匹配的回购条目（同 id 同价的条目 interchangeable）。
func vendor_remove_buyback(npc_id: String, id: String, price: int) -> void:
	var arr: Array = vendor_buybacks.get(npc_id, [])
	for i in arr.size():
		var e: Dictionary = arr[i]
		if str(e.get("id", "")) == id and int(e.get("price", 0)) == price:
			arr.remove_at(i)
			vendor_buybacks[npc_id] = arr
			return

## 出击背包里按索引出售（商店背包栏右键）。返回是否卖出。
func sell_backpack_at(idx: int) -> bool:
	if idx < 0 or idx >= backpack.size():
		return false
	var id: String = backpack[idx]
	var val: int = int(round(float(item(id).get("value", 0)) * 0.5 * sell_price_mul()))
	scrap += maxi(1, val)
	stats["scrap_earned"] = int(stats.get("scrap_earned", 0)) + maxi(1, val)
	backpack.remove_at(idx)
	sync_backpack_layout()
	save_game()
	return true

## 按存档布局重建三页仓库（仓库 UI 与容量判断共用同一摆放逻辑）。
## 返回 {"pages": [3 个 InventoryModel], "overflow": [放不下的 id]}；
## 布局带页码精确还原，旧档无页码按 0→1→2 尝试，剩余件数自动摆放回退。
func build_stash_pages(stock_override: Variant = null, layout_override: Variant = null) -> Dictionary:
	var pages: Array = []
	for p in 3:
		pages.append(InventoryModel.new(12, 8))
	var wanted: Dictionary = {}
	var stock: Array = stash if stock_override == null else stock_override
	var layout: Array = stash_layout if layout_override == null else layout_override
	for raw in stock:
		var id0 := str(raw.get("id", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
		if id0 != "":
			wanted[id0] = int(wanted.get(id0, 0)) + 1
	# 阶段1：按布局还原（页码/坐标/旋转/堆叠数）
	for raw in layout:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var lid := str(raw.get("id", ""))
		if lid == "" or int(wanted.get(lid, 0)) <= 0:
			continue
		var lc := mini(int(maxi(1, int(raw.get("count", 1)))), int(wanted[lid]))
		var lx := int(raw.get("x", -1))
		var ly := int(raw.get("y", -1))
		if lx < 0 or ly < 0:
			continue
		var pis: Array = []
		if raw.has("page") and int(raw["page"]) >= 0 and int(raw["page"]) < pages.size():
			pis.append(int(raw["page"]))
		else:
			pis = [0, 1, 2]
		for pi in pis:
			if (pages[pi] as InventoryModel).place(lid, lx, ly, int(raw.get("rot", 0)), lc):
				wanted[lid] = int(wanted[lid]) - lc
				break
	# 阶段2：剩余件数按序自动摆放
	var overflow: Array = []
	for id in wanted.keys():
		var left := int(wanted[id])
		while left > 0:
			var done := false
			for pm in pages:
				if (pm as InventoryModel).auto_place(str(id)):
					left -= 1
					done = true
					break
			if not done:
				break
		for _i in left:
			overflow.append(str(id))
	return {"pages": pages, "overflow": overflow}


func can_add_to_stash(id: String) -> bool:
	var sb := build_stash_pages()
	for pm in sb["pages"]:
		if (pm as InventoryModel).auto_place(str(id)):
			return true
	return false

func craft_issue(recipe_id: String) -> String:
	return str(_craft_plan(recipe_id).get("issue", ""))

func craft_recipe(recipe_id: String) -> bool:
	var plan := _craft_plan(recipe_id)
	if plan.has("issue"):
		return false
	backpack.assign(plan["bag"])
	stash.assign(plan["stash"])
	scrap -= int(plan["cost"])
	sync_backpack_layout()
	sync_stash_layout()
	save_game()
	return true

func _craft_plan(recipe_id: String) -> Dictionary:
	var recipe: Dictionary = recipes.get(recipe_id, {})
	var output := str(recipe.get("output", ""))
	if not raid_open.is_empty():
		return {"issue": "请在营地制作"}
	if not _valid_item_id(output):
		return {"issue": "配方不可用"}
	var cost := maxi(0, int(recipe.get("scrap", 0)))
	if scrap < cost:
		return {"issue": "废料不足"}
	var bag_after := backpack.duplicate()
	var stash_after := stash.duplicate()
	for group in recipe.get("materials", []):
		var remaining := int(group.get("count", 1))
		for id in group.get("ids", []):
			for stock in [stash_after, bag_after]:
				while remaining > 0 and stock.has(id):
					stock.erase(id)
					remaining -= 1
		if remaining > 0:
			return {"issue": "材料不足"}
	var warehouse := build_stash_pages(stash_after, _sync_layout(stash_layout, stash_after))
	for page in warehouse["pages"]:
		if page.auto_place(output):
			stash_after.append(output)
			return {"bag": bag_after, "stash": stash_after, "cost": cost}
	return {"issue": "仓库空间不足"}

func add_item_with_overflow(id: String) -> String:
	if id == "":
		return "empty"
	note_unique(id)
	if can_add_to_stash(id):
		stash.append(id)
		sync_stash_layout()
		save_game()
		return "stash"
	var bag := InventoryModel.new(8, 6)
	for bid in backpack:
		bag.auto_place(str(bid))
	if bag.auto_place(id):
		backpack.append(id)
		sync_backpack_layout()
		save_game()
		return "backpack"
	# 仓库/背包都满时，按物品原值折算，保证奖励不凭空消失。
	var value := maxi(1, int(item(id).get("value", 0)))
	scrap += value
	stats["scrap_earned"] = int(stats.get("scrap_earned", 0)) + value
	save_game()
	return "scrap"

func shop_price(id: String) -> int:
	var d := item(id)
	var v := int(d.get("value", 40))
	return int(round(v * 0.9))

func original_price(id: String) -> int:
	return maxi(1, int(item(id).get("value", 40)))

# ---------------------------------------------------------------- RPG 双体系
func weapon_level(cls: String) -> int:
	var exp_cur := float(weapon_exp.get(cls, 0.0))
	var lv := 0
	for t in WEXP_LEVELS:
		if exp_cur >= float(t):
			lv += 1
	return lv

func weapon_exp_of(cls: String) -> float:
	return float(weapon_exp.get(cls, 0.0))

## 使用某类武器命中/近战命中时调用；返回是否升级（供 UI 播提示）。
func add_weapon_exp(cls: String, n: float) -> int:
	var before := weapon_level(cls)
	weapon_exp[cls] = weapon_exp_of(cls) + maxf(0.0, n * float(WEXP_GAIN.get(cls, 1.0)))
	var after := weapon_level(cls)
	if after != before:
		save_game()
	return after

func explore_level(total: float = -1.0) -> int:
	var xp := explore_exp if total < 0.0 else total
	var lv := 0
	for t in EEXP_LEVELS:
		if xp < float(t):
			break
		lv += 1
	return lv

func explore_progress(total: float) -> Dictionary:
	var lv := explore_level(total)
	var floor_exp := 0.0 if lv == 0 else float(EEXP_LEVELS[lv - 1])
	var next_exp := float(EEXP_LEVELS[lv]) if lv < EEXP_LEVELS.size() else floor_exp
	return {"level": lv, "current": maxf(0.0, total - floor_exp), "goal": next_exp - floor_exp}

func add_explore_exp(n: float) -> int:
	var before := explore_level()
	explore_exp += maxf(0.0, n)
	var after := explore_level()
	if after != before:
		save_game()
	return after

## 汇总某武器 class 当前等级下应生效的熟练度加成（同键跨级累加）。
func mastery_bonuses(cls: String) -> Dictionary:
	var out: Dictionary = {}
	var lv := weapon_level(cls)
	var table: Dictionary = WPERKS.get(cls, {})
	for i in range(1, lv + 1):
		if table.has(i):
			for k in table[i]:
				out[k] = float(out.get(k, 0.0)) + float(table[i][k])
	return out

## 探索等级加成汇总。
func explore_bonuses() -> Dictionary:
	var out: Dictionary = {}
	var lv := explore_level()
	for i in range(1, lv + 1):
		if EPERKS.has(i):
			for k in EPERKS[i]:
				out[k] = float(out.get(k, 0.0)) + float(EPERKS[i][k])
	return out

## 收集记录：首次获得独特装备（uq_ 前缀）时记录（不产生 exp）。
func note_unique(id: String) -> void:
	if not str(id).begins_with("uq_") or uniques_found.has(id):
		return
	uniques_found.append(str(id))

## 重量：配件固定按占格数 × 0.2；其他物品优先用 weight，否则按类型估算。
func weight_of(id: String) -> float:
	# 未知 id（如空槽占位 "未装备"）静默回退，不刷 push_error。
	if not items.has(id):
		return 1.0
	var d := item(id)
	if str(d.get("type", "")) == "buff":
		var cells := 0
		var mask = d.get("mask", null)
		if typeof(mask) == TYPE_ARRAY:
			for row in mask:
				for ch in str(row):
					if ch == "#":
						cells += 1
		else:
			var shape: Array = d.get("shape", [1, 1])
			cells = maxi(1, int(shape[0])) * maxi(1, int(shape[1]))
		return maxf(0.2, float(cells) * 0.2)
	var itype := str(d.get("type", ""))
	if itype == "weapon" or itype == "melee":
		# 武器负重体系：每格基础重量（手枪0.6/冲锋枪0.8/步枪1.2/霰弹枪1.5/狙击2.0/近战0.8）
		# × 占格数 × 稀有度系数（普通1.0/优秀1.1/稀有1.2/史诗1.3/传说1.4），保留两位小数。
		var wcls := "melee" if itype == "melee" else str(d.get("weapon", {}).get("class", "rifle"))
		var wbase := 1.0
		match wcls:
			"pistol":
				wbase = 0.6
			"smg":
				wbase = 0.8
			"rifle":
				wbase = 1.2
			"shotgun":
				wbase = 1.5
			"sniper":
				wbase = 2.0
			"melee":
				wbase = 0.8
		var cells := 0
		var wmask = d.get("mask", null)
		if typeof(wmask) == TYPE_ARRAY:
			for wrow in wmask:
				cells += str(wrow).count("#")
		if cells <= 0:
			var wshape: Array = d.get("shape", [1, 1])
			cells = maxi(1, int(wshape[0])) * maxi(1, int(wshape[1]))
		var rmul := 1.0
		match str(d.get("rarity", "common")):
			"uncommon":
				rmul = 1.1
			"rare":
				rmul = 1.2
			"epic":
				rmul = 1.3
			"legendary":
				rmul = 1.4
		return maxf(0.1, snappedf(wbase * cells * rmul, 0.01))
	if d.has("weight"):
		return maxf(0.1, float(d["weight"]))
	var t := str(d.get("type", ""))
	match t:
		"weapon": return 9.0
		"melee": return 3.0
		"armor": return 8.0
		"med": return 1.2
		"stim": return 0.6
		"explosive": return 2.2
		"ammo": return 2.5
		"buff": return 0.4
		"junk": return 0.8
	return 1.0

# ---------------------------------------------------------------- 支线委托（可重复）
func side_board() -> Array[Dictionary]:
	if side_quests.size() < SIDE_SLOTS:
		while side_quests.size() < SIDE_SLOTS:
			var group := "collect_cat" if side_quests.size() == 1 else ""
			side_quests.append(_new_side_order(group))
		save_game()
	return side_quests

func _new_side_order(preferred: String = "") -> Dictionary:
	var available: Array = []
	var matching: Array = []
	for spec in SIDE_POOL:
		var used := false
		for order in side_quests:
			var existing: Dictionary = order["spec"]
			if existing.get("type") == spec.get("type") and existing.get("cat") == spec.get("cat") \
					and existing.get("target_type") == spec.get("target_type") and int(existing.get("target", 1)) == int(spec.get("target", 1)):
				used = true
				break
		if not used:
			available.append(spec)
			if spec["type"] == preferred:
				matching.append(spec)
	var pool := matching if not matching.is_empty() else available
	return {"spec": pool.pick_random().duplicate(true), "progress": 0, "accepted": false}

func side_state(slot: int = 0) -> Dictionary:
	return side_board()[slot]

func _load_side_board(data: Dictionary) -> void:
	side_quests.clear()
	var stored = data.get("side_quests", null)
	side_completed = maxi(0, int(data.get("side_completed", 0)))
	if not stored is Array:
		var legacy = data.get("side_quest", {})
		if not legacy is Dictionary:
			return
		side_completed = maxi(0, int(legacy.get("done", 0)))
		stored = [legacy]
	for order in stored:
		if not order is Dictionary or not order.get("spec") is Dictionary or order["spec"].is_empty():
			continue
		var spec: Dictionary = order["spec"].duplicate()
		for key in ["target", "scrap", "exp"]:
			if spec.has(key):
				spec[key] = int(spec[key])
		side_quests.append({"spec": spec, "progress": maxi(0, int(order.get("progress", 0))),
			"accepted": bool(order.get("accepted", false))})
		if side_quests.size() == SIDE_SLOTS:
			break

func side_spec(slot: int = 0) -> Dictionary:
	return side_state(slot)["spec"]

func side_accepted(slot: int = 0) -> bool:
	return bool(side_state(slot).get("accepted", false))

func side_done_count() -> int:
	return side_completed

func side_title(spec: Dictionary = Dictionary()) -> String:
	var s := spec if not spec.is_empty() else side_spec()
	match str(s.get("type", "")):
		"kill_any":
			return "清理感染者 ×%d" % int(s.get("target", 1))
		"kill":
			return "猎杀「%s」×%d" % [str(enemy(str(s.get("target_type", "walker"))).get("name", "感染者")), int(s.get("target", 1))]
		"collect_cat":
			return "筹措%s ×%d" % [str(SIDE_CAT_NAMES.get(str(s.get("cat", "")), "物资")), int(s.get("target", 1))]
		"extract":
			return "成功撤离 ×%d" % int(s.get("target", 1))
	return "委托"

func side_desc(spec: Dictionary = Dictionary()) -> String:
	var s := spec if not spec.is_empty() else side_spec()
	match str(s.get("type", "")):
		"kill_any":
			return "在封锁区内击杀任意 %d 个感染者。" % int(s.get("target", 1))
		"kill":
			return "在封锁区内击杀 %d 个「%s」。" % [int(s.get("target", 1)), str(enemy(str(s.get("target_type", "walker"))).get("name", "感染者"))]
		"collect_cat":
			return "向营地交 %d 件%s（仓库或背包均可，领取时扣除）。" % [int(s.get("target", 1)), str(SIDE_CAT_NAMES.get(str(s.get("cat", "")), "物资"))]
		"extract":
			return "完成 %d 次成功撤离，把物资带回来。" % int(s.get("target", 1))
	return ""

func side_progress(slot: int = 0) -> int:
	var s := side_spec(slot)
	if str(s.get("type", "")) == "collect_cat":
		return mini(int(s.get("target", 1)), _category_count(str(s.get("cat", ""))))
	return mini(int(s.get("target", 1)), int(side_state(slot).get("progress", 0)))

func side_complete(slot: int = 0) -> bool:
	return side_accepted(slot) and side_progress(slot) >= int(side_spec(slot).get("target", 1))

func side_accept(slot: int = 0) -> bool:
	if side_accepted(slot):
		return false
	var order := side_state(slot)
	order["accepted"] = true
	order["progress"] = 0
	save_game()
	return true

## 领取支线奖励后只替换该栏位。
## collect_cat 类支持手选提交：selected 为 [{"src": "bag"/"stash", "id": ...}]；
## 不传则按“先背包后仓库”自动扣除。
func side_claim(selected: Array = [], slot: int = 0) -> Dictionary:
	if not side_complete(slot):
		return {}
	var s := side_spec(slot)
	var scrap_reward := int(s.get("scrap", 60))
	if str(s.get("type", "")) == "collect_cat":
		if selected.is_empty():
			_consume_category(str(s.get("cat", "")), int(s.get("target", 1)))
		else:
			if not _consume_selected(str(s.get("cat", "")), int(s.get("target", 1)), selected):
				return {}
	scrap += scrap_reward
	stats["scrap_earned"] = int(stats.get("scrap_earned", 0)) + scrap_reward
	# 支线奖励含探索经验（数额随任务难度走）。
	var exp_reward := int(s.get("exp", scrap_reward))
	add_explore_exp(float(exp_reward))
	side_completed += 1
	side_quests[slot] = _new_side_order(str(s.get("type", "")))
	save_game()
	return {"scrap": scrap_reward, "exp": exp_reward}

## 手选提交：校验每件候选都属于该类别且确实持有（含重复件数量），再逐一移除。
func _consume_selected(cat: String, need: int, selected: Array) -> bool:
	if selected.size() != need:
		return false
	# 手选提交按唯一索引精确扣除：每条候选对应背包/仓库的具体条目，
	# 同名物品互不影响（idx 由 _side_candidates 枚举生成）。
	var del_bag: Array = []
	var del_stash: Array = []
	var used := {}
	for e in selected:
		if typeof(e) != TYPE_DICTIONARY:
			return false
		var src := str(e.get("src", ""))
		var eid := str(e.get("id", ""))
		var idx := int(e.get("idx", -1))
		if src != "bag" and src != "stash":
			return false
		var list: Array = backpack if src == "bag" else stash
		if idx < 0 or idx >= list.size():
			return false
		if str(list[idx]) != eid or str(item(eid).get("type", "")) != cat:
			return false
		var key := src + ":" + str(idx)
		if used.has(key):
			return false
		used[key] = true
		if src == "bag":
			del_bag.append(idx)
		else:
			del_stash.append(idx)
	# 校验全部通过后按索引降序删除（防位移）。
	del_bag.sort()
	del_bag.reverse()
	del_stash.sort()
	del_stash.reverse()
	for i in del_bag:
		backpack.remove_at(int(i))
	for i in del_stash:
		stash.remove_at(int(i))
	sync_backpack_layout()
	sync_stash_layout()
	return true

## 支线里的类别收集：仓库+背包中该类型物品总数。
## 支线里的类别收集：仓库+背包中该类型物品总数。
func _category_count(cat: String) -> int:
	var n := 0
	for id in stash:
		if str(item(str(id)).get("type", "")) == cat:
			n += 1
	for id in backpack:
		if str(item(str(id)).get("type", "")) == cat:
			n += 1
	return n

## 领取时按类别扣除（先背包后仓库）。
func _consume_category(cat: String, n: int) -> void:
	var need := n
	var i := backpack.size() - 1
	while need > 0 and i >= 0:
		if str(item(str(backpack[i])).get("type", "")) == cat:
			backpack.remove_at(i)
			need -= 1
		i -= 1
	var j := stash.size() - 1
	while need > 0 and j >= 0:
		if str(item(str(stash[j])).get("type", "")) == cat:
			stash.remove_at(j)
			need -= 1
		j -= 1
	if need < n:
		sync_backpack_layout()
		sync_stash_layout()

func quick_slot_id(slot: int) -> String:
	if slot < 1 or slot > 3:
		return ""
	return str(quick_slots[slot - 1])

func assign_quick(slot: int, id: String) -> bool:
	if slot < 1 or slot > 3:
		return false
	if not id.is_empty() and not ["med", "stim", "explosive", "consumable"].has(str(item(id).get("type", ""))):
		return false
	quick_slots[slot - 1] = id
	save_game()
	return true

func vendor_scrap_of(npc_id: String) -> int:
	if not vendor_scrap.has(npc_id):
		vendor_scrap[npc_id] = randi_range(VENDOR_SCRAP_LOW, VENDOR_SCRAP_HIGH)
	return int(vendor_scrap[npc_id])

func refresh_vendors() -> void:
	for nid in npcs.keys():
		vendor_scrap[str(nid)] = randi_range(VENDOR_SCRAP_LOW, VENDOR_SCRAP_HIGH)
	vendor_unique_stock.clear()
	vendor_common_stock.clear()
	save_game()

func vendor_uniques(npc_id: String) -> Array:
	if vendor_unique_stock.has(npc_id):
		return vendor_unique_stock[npc_id]
	var pool = npc(npc_id).get("unique_shop", [])
	var picked: Array = []
	if typeof(pool) == TYPE_ARRAY:
		var copy: Array = []
		for pid in pool:
			var pid_s := str(pid)
			if _valid_item_id(pid_s, ["weapon", "melee", "armor", "buff"]):
				copy.append(pid_s)
		# 专属装备是稀缺刷新：约一半的商店刷新才会出现一件，三件套更是少数。
		if not copy.is_empty() and randf() < 0.55:
			picked.append(str(copy.pop_at(randi() % copy.size())))
			if not copy.is_empty() and randf() < 0.15:
				picked.append(str(copy[randi() % copy.size()]))
	vendor_unique_stock[npc_id] = picked
	save_game()   # 首次生成即落盘：同上
	return picked

func consume_vendor_unique(npc_id: String, id: String) -> bool:
	var arr: Array = vendor_unique_stock.get(npc_id, [])
	if not arr.has(id):
		return false
	arr.erase(id)
	vendor_unique_stock[npc_id] = arr
	save_game()
	return true

func sell_to_vendor(npc_id: String, id: String) -> bool:
	if id == "":
		return false
	# 已装备的实例不在 stash 里；同 ID 条目是独立重复件，允许出售。
	var idx := stash.find(id)
	if idx < 0:
		return false
	var val := maxi(1, int(round(float(item(id).get("value", 0)) * 0.5 * sell_price_mul())))
	if vendor_scrap_of(npc_id) < val:
		return false
	stash.remove_at(idx)
	sync_stash_layout()
	vendor_scrap[npc_id] = vendor_scrap_of(npc_id) - val
	scrap += val
	# 记入回购条目：玩家可按卖出价（半价）买回，退出商店也保留。
	vendor_add_buyback(npc_id, id, val)
	stats["scrap_earned"] = int(stats.get("scrap_earned", 0)) + val
	save_game()
	return true

func persist_loadout(player: Node) -> void:
	if player == null:
		return
	weapon_id = str(player.weapon.get("id", ""))
	var sid := str(player.secondary_weapon.get("id", ""))
	secondary_id = sid if sid != "" and sid != weapon_id else ""
	melee_id = str(player.melee_weapon.get("id", ""))
	armor_id = str(player.armor_item.get("id", ""))

func persist_attachments(item_ids: Array) -> void:
	attachments = []
	attachment_layout = []
	for raw in item_ids:
		var it: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {"id": str(raw)}
		var id := str(it.get("id", ""))
		if id == "":
			continue
		attachments.append(id)
		attachment_layout.append({
			"id": id,
			"x": int(it.get("x", -1)),
			"y": int(it.get("y", -1)),
			"rot": int(it.get("rot", 0)),
		})

func layout_of(m: InventoryModel, page: int = -1) -> Array:
	var out: Array = []
	if m == null:
		return out
	for it in m.items:
		var e := {
			"id": str(it.get("id", "")),
			"x": int(it.get("x", -1)),
			"y": int(it.get("y", -1)),
			"rot": int(it.get("rot", 0)),
			"count": m.count_of(it),
		}
		if page >= 0:
			e["page"] = page
		out.append(e)
	return out

func load_layout_into(m: InventoryModel, ids: Array, layout: Array) -> void:
	if m == null:
		return
	# 两阶段摆放，保证「页面总件数 == ids 记录数」恒等：
	#   阶段1 按存档布局摆放，但每个 id 最多摆 wanted 件（place 的堆叠并入会让
	#   布局条目数塌缩，若不按件数限流，开关一次仓库就会净增/净减记录）；
	#   阶段2 按页面实际件数补差，缺几件补几件。
	var wanted: Dictionary = {}
	for raw in ids:
		var id0 := str(raw.get("id", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
		if id0 != "":
			wanted[id0] = int(wanted.get(id0, 0)) + 1
	var preferred: Dictionary = {}
	var placed_by_id: Dictionary = {}
	for raw in layout:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = raw
		var id := str(e.get("id", ""))
		if id == "" or not wanted.has(id):
			continue
		preferred[id] = int(e.get("rot", 0))
		var wid := int(wanted[id])
		var already := int(placed_by_id.get(id, 0))
		if already >= wid:
			continue
		var x := int(e.get("x", -1))
		var y := int(e.get("y", -1))
		if x < 0 or y < 0:
			continue
		var cnt: int = mini(int(maxi(1, int(e.get("count", 1)))), wid - already)
		if m.place(id, x, y, int(e.get("rot", 0)), cnt):
			placed_by_id[id] = already + cnt
	# 阶段2：按页面实际件数补差
	for id in wanted.keys():
		var wid2 := int(wanted[id])
		var have := m.count_id_total(id)
		var rot := int(preferred.get(id, 0))
		while have < wid2:
			if not m.auto_place(id, rot):
				break
			have += 1
func _consume_item(id: String, count: int) -> void:
	var need := count
	for i in range(stash.size() - 1, -1, -1):
		if need <= 0:
			break
		if str(stash[i]) == id:
			stash.remove_at(i)
			need -= 1
	for i in range(backpack.size() - 1, -1, -1):
		if need <= 0:
			break
		if str(backpack[i]) == id:
			backpack.remove_at(i)
			need -= 1
	sync_stash_layout()
	sync_backpack_layout()

# ---------------------------------------------------------------- NPC / quests
func npc(id: String) -> Dictionary:
	return npcs.get(id, {})

func npc_ids() -> Array:
	return npcs.keys()

func npc_unlock_rep(npc_id: String) -> int:
	return int(npc(npc_id).get("unlock_rep", 0))

func npc_unlocked(npc_id: String) -> bool:
	return reputation >= npc_unlock_rep(npc_id)

## 普通货架按稀有度概率上架：稀有及以下必刷；史诗 60%、传说 30%；专属走 vendor_uniques 不变。
func vendor_common(npc_id: String) -> Array:
	if vendor_common_stock.has(npc_id):
		return vendor_common_stock[npc_id]
	var picked: Array = []
	for pid in npc(npc_id).get("shop", []):
		var pid_s := str(pid)
		if not _valid_item_id(pid_s):
			continue
		match str(item(pid_s).get("rarity", "common")):
			"epic":
				if randf() < 0.6:
					picked.append(pid_s)
			"legendary":
				if randf() < 0.3:
					picked.append(pid_s)
			_:
				picked.append(pid_s)
	vendor_common_stock[npc_id] = picked
	save_game()   # 首次生成即落盘：只浏览不交易，重启后货单也不得重抽
	return picked

func shop_for(npc_id: String) -> Array:
	# 普通补给站已删除：商店只来自联络人自己的货单 + 稀缺专属刷新。
	var n := npc(npc_id)
	var s = n.get("shop", [])
	var s2 := vendor_common(npc_id)
	var out: Array = s2.duplicate() if typeof(s2) == TYPE_ARRAY else []
	for uid in vendor_uniques(npc_id):
		if not out.has(uid):
			out.append(uid)
	return out

func quest_state(npc_id: String) -> Dictionary:
	if not quests.has(npc_id):
		quests[npc_id] = {"index": 0, "accepted": false, "progress": 0}
	var st: Dictionary = quests[npc_id]
	for k in ["index", "accepted", "progress"]:
		if not st.has(k):
			st[k] = 0 if k != "accepted" else false
	return st

func current_quest(npc_id: String) -> Dictionary:
	var n := npc(npc_id)
	var qs = n.get("quests", [])
	if typeof(qs) != TYPE_ARRAY:
		return {}
	var st := quest_state(npc_id)
	var idx := int(st.get("index", 0))
	if idx < 0 or idx >= qs.size():
		return {}
	return qs[idx]

func collect_count(item_id: String) -> int:
	var n := 0
	for id in stash:
		if str(id) == item_id:
			n += 1
	for id in backpack:
		if str(id) == item_id:
			n += 1
	return n

func quest_progress(npc_id: String) -> int:
	var q := current_quest(npc_id)
	if q.is_empty():
		return 0
	var st := quest_state(npc_id)
	if str(q.get("type", "")) == "collect":
		return mini(int(q.get("target", 1)), collect_count(str(q.get("target_item", ""))))
	return int(st.get("progress", 0))

func quest_complete(npc_id: String) -> bool:
	var q := current_quest(npc_id)
	if q.is_empty() or not bool(quest_state(npc_id).get("accepted", false)):
		return false
	return quest_progress(npc_id) >= int(q.get("target", 1))

func accept_quest(npc_id: String) -> bool:
	var q := current_quest(npc_id)
	if q.is_empty():
		return false
	var st := quest_state(npc_id)
	if bool(st.get("accepted", false)):
		return false
	st["accepted"] = true
	st["progress"] = 0
	save_game()
	return true

func claim_quest(npc_id: String) -> Dictionary:
	if not quest_complete(npc_id):
		return {}
	# 返回副本，避免 reward_where 等运行时字段污染 NPC 任务数据表。
	var q: Dictionary = current_quest(npc_id).duplicate(true)
	var st := quest_state(npc_id)
	if str(q.get("type", "")) == "collect":
		_consume_item(str(q.get("target_item", "")), int(q.get("target", 1)))
	var scrap_reward := int(q.get("reward_scrap", 0))
	scrap += scrap_reward
	reputation += 1
	stats["scrap_earned"] = int(stats.get("scrap_earned", 0)) + scrap_reward
	var item_reward := str(q.get("reward_item", ""))
	var reward_where := "none"
	if item_reward != "":
		reward_where = add_item_with_overflow(item_reward)
	st["index"] = int(st.get("index", 0)) + 1
	st["accepted"] = false
	st["progress"] = 0
	save_game()
	q["reward_where"] = reward_where
	return q

func quest_event(kind: String, amount: int = 1, extra: String = "") -> void:
	for npc_id in npcs.keys():
		if not quests.has(npc_id):
			continue
		var st: Dictionary = quests[npc_id]
		if not bool(st.get("accepted", false)):
			continue
		var q := current_quest(str(npc_id))
		if q.is_empty() or str(q.get("type", "")) != kind:
			continue
		var want_type := str(q.get("target_type", ""))
		if want_type != "" and want_type != extra:
			continue
		var target := int(q.get("target", 1))
		st["progress"] = mini(target, int(st.get("progress", 0)) + amount)
	# 支线委托：击杀 / 撤离实时累计
	for order in side_quests:
		if not bool(order.get("accepted", false)):
			continue
		var sp: Dictionary = order["spec"]
		var stype := str(sp.get("type", ""))
		var hit := false
		if kind == "kill" and (stype == "kill_any" or (stype == "kill" and str(sp.get("target_type", "")) == extra)):
			hit = true
		elif kind == "extract" and stype == "extract":
			hit = true
		if hit:
			order["progress"] = mini(int(sp.get("target", 1)), int(order.get("progress", 0)) + amount)

# ---------------------------------------------------------------- raid loadout / results
func pull_supplies() -> Array:
	## 出击时带走的营地背包；返回副本，成功撤离后由 end_raid 原样写回。
	return backpack.duplicate()

func begin_raid() -> void:
	stats["raids"] = int(stats.get("raids", 0)) + 1
	# 未结算快照：本次出击携带的背包/装备入库。战局中任何形式退出（暂停菜单退出、
	# 关窗、强杀进程）后，下次启动按放弃规则结算为失败——背包与装备丢失不再可逃。
	raid_open = {
		"backpack": backpack.duplicate(),
		"weapon_id": weapon_id, "secondary_id": secondary_id,
		"melee_id": melee_id, "armor_id": armor_id,
		"attachments": attachments.duplicate(),
	}
	save_game()

func carried_value(ids: Array) -> int:
	var value := 0
	for id in ids:
		var entry: Dictionary = items.get(str(id), {})
		value += maxi(1, int(entry.get("value", 0)))
	return value

func end_raid(success: bool, raid_items: Array, kills: int, raid_time: float, extra_scrap: int = 0, explore_start: float = -1.0) -> void:
	raid_open = {}   # 战局已提交（成功或失败）：未结算快照随之清除
	var explore_before := explore_exp if explore_start < 0.0 else explore_start
	var value_sum := 0
	var earned := 0
	var kept: Array = []
	var lost: Array = []
	if success:
		# 撤离带回的物品保留在出击背包里，不自动进仓库。
		# 布局整体替换为战局里的实际摆放，避免与战前旧条目混叠。
		backpack_layout = []
		for it in raid_items:
			var id := str(it.get("id", "")) if typeof(it) == TYPE_DICTIONARY else str(it)
			if id == "":
				continue
			var cnt: int = maxi(1, int(it.get("count", 1))) if typeof(it) == TYPE_DICTIONARY else 1
			for _i in range(cnt):
				kept.append(id)
				note_unique(id)
			# 背包精确布局沿用战局里的摆放。
			if typeof(it) == TYPE_DICTIONARY:
				backpack_layout.append({
					"id": id,
					"x": int(it.get("x", -1)),
					"y": int(it.get("y", -1)),
					"rot": int(it.get("rot", 0)),
					"count": cnt,
				})
			else:
				backpack_layout.append({"id": id, "x": -1, "y": -1, "rot": 0, "count": 1})
		backpack = kept.duplicate()
		earned = int(round(float(extra_scrap) * float(difficulty_mul()["value"])))
		add_scrap(earned)
		stats["extracts"] = int(stats.get("extracts", 0)) + 1
		refresh_vendors()
		# 探索经验：撤离价值（带回物品总价值）+ 基础分
		value_sum = carried_value(kept)
		add_explore_exp(EXPLORE_EVAC_FLAT + float(value_sum) / 10.0)
	else:
		for it in raid_items:
			var lid := str(it.get("id", "")) if typeof(it) == TYPE_DICTIONARY else str(it)
			var lcnt := maxi(1, int(it.get("count", 1))) if typeof(it) == TYPE_DICTIONARY else 1
			for _i in range(lcnt):
				lost.append(lid)
		stats["deaths"] = int(stats.get("deaths", 0)) + 1
		# 死亡/放弃：装备槽也全部清空，不只丢背包和配件。
		weapon_id = ""
		secondary_id = ""
		melee_id = ""
		armor_id = ""
		attachments = []
		attachment_layout = []
	# 失败/放弃：背包清空（成功时已在上面写回背包）。
	if not success:
		backpack = []
		backpack_layout = []
	save_game()
	stats["kills"] = int(stats.get("kills", 0)) + kills
	last_result = {
		"success": success,
		"earned": earned if success else 0,
		"kept": kept,
		"lost": lost,
		"kills": kills,
		"time": raid_time,
		"difficulty": difficulty,
		"carried_value": value_sum,
		"explore_before": explore_before,
		"explore_after": explore_exp,
	}
	save_game()

## 下次启动发现未结算战局：按现有放弃规则结算为失败（背包/配件/装备丢失，仓库保留）
func settle_open_raid() -> void:
	if raid_open.is_empty():
		return
	var items: Array = (raid_open.get("backpack", []) as Array).duplicate()
	for k in ["weapon_id", "secondary_id", "melee_id", "armor_id"]:
		var eid := str(raid_open.get(k, ""))
		if eid != "":
			items.append(eid)
	var atts = raid_open.get("attachments", [])
	if typeof(atts) == TYPE_ARRAY:
		for a in atts:
			items.append(str(a.get("id", "")) if typeof(a) == TYPE_DICTIONARY else str(a))
	raid_open = {}
	end_raid(false, items, 0, 0.0)


func add_scrap(n: int) -> void:
	scrap += n
	stats["scrap_earned"] = int(stats.get("scrap_earned", 0)) + n

func clear_result() -> void:
	last_result = {}

func difficulty_mul() -> Dictionary:
	if difficulty == 1:
		return {"hp": 1.5, "dmg": 1.35, "count": 1.45, "value": 1.6}
	return {"hp": 1.0, "dmg": 1.0, "count": 1.0, "value": 1.0}

# ---------------------------------------------------------------- save
## 存档合并写：0.5s 内的多次 save_game 只落盘一次（原子写保证一致性）。
## 退出/切后台时立即冲刷（_notification）。
var raid_open: Dictionary = {}   # 未结算战局快照：begin_raid 存快照，撤离/失败提交后清空；
	#  下次启动按放弃规则补结算——战局中退出/关窗/强杀不再能逃过损失
var _save_dirty := false      # 有未落盘的改动（写入+替换全部成功才清除）
var _save_inflight := false   # 已有排队的写入（0.5s 合并窗口内）

func save_game() -> void:
	_save_dirty = true
	if _save_inflight:
		return   # 已有排队的写入：合并本次改动即可
	_save_inflight = true
	var t := get_tree()
	if t:
		t.create_timer(0.5).timeout.connect(_flush_save)
	else:
		_flush_save()

func _notification(what: int) -> void:
	# 关窗/切后台时同步落盘：排队的 0.5s 计时器此时可能来不及触发
	if _save_dirty and (what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED):
		_flush_save()

func _flush_save() -> void:
	_save_inflight = false   # 解除排队：成功则收尾；失败靠 _save_dirty 触发自动重试
	if not _save_dirty:
		return
	var data := {
		"stash": stash,
		"backpack": backpack,
		"scrap": scrap,
		"weapon_id": weapon_id,
		"secondary_id": secondary_id,
		"melee_id": melee_id,
		"armor_id": armor_id,
		"reputation": reputation,
		"attachments": attachments,
		"backpack_layout": backpack_layout,
		"stash_layout": stash_layout,
		"attachment_layout": attachment_layout,
		"quick_slots": quick_slots,
		"vendor_scrap": vendor_scrap,
		"vendor_unique_stock": vendor_unique_stock,
		"vendor_common_stock": vendor_common_stock,
		"raid_open": raid_open,
		"medkit_stock": medkit_stock,
		"stim_stock": stim_stock,
		"difficulty": difficulty,
		"stats": stats,
		"settings": settings,
		"quests": quests,
		"weapon_exp": weapon_exp,
		"explore_exp": explore_exp,
		"uniques_found": uniques_found,
		"side_quests": side_quests,
		"side_completed": side_completed,
	}
	# 原子写：先写临时文件再改名，进程中断/崩溃不会把存档截断损坏。
	# 只有写入+替换全部成功才清脏标记；任一步失败保留待存状态并自动重试，旧档不受影响。
	var tmp_path := SAVE_PATH + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_warning("SAVE-FAIL 临时文件创建失败 err=%d，保留待存状态稍后重试" % FileAccess.get_open_error())
		_rearm_save()
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.flush()
	var werr := f.get_error()
	f = null
	if werr != OK:
		push_warning("SAVE-FAIL 临时文件写入出错 err=%d，保留待存状态稍后重试" % werr)
		_rearm_save()
		return
	var rerr := DirAccess.rename_absolute(tmp_path, SAVE_PATH)
	if rerr != OK:
		push_warning("SAVE-FAIL 存档替换失败 err=%d，旧档保持原样，稍后重试" % rerr)
		_rearm_save()
		return
	_save_dirty = false


func _exit_tree() -> void:
	# 游戏内退出按钮 / SceneTree.quit() 不触发 WM_CLOSE 通知：退出前冲刷待写存档，
	# 0.5s 合并窗口内的最后一次修改不丢（失败时 _flush_save 已记录原因）
	if _save_dirty:
		_flush_save()


## 保存失败后的自动重试：2 秒后再走一次写入（期间任何 save_game() 也会提前触发）
func _rearm_save() -> void:
	var t := get_tree()
	if t == null:
		return   # 退出流程中无法重试：_save_dirty 保留，由关窗/切后台通知同步兜底
	t.create_timer(2.0).timeout.connect(func() -> void:
		if _save_dirty and not _save_inflight:
			_save_inflight = true
			_flush_save())

func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f:
		return false
	var text := f.get_as_text()
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		_backup_bad_save(text)
		return false
	var d: Dictionary = json.data
	stash = _clean_ids(d.get("stash", []))
	backpack = _clean_ids(d.get("backpack", ["medkit", "stim"]))
	scrap = maxi(0, int(d.get("scrap", 160)))
	reputation = maxi(0, int(d.get("reputation", 0)))
	weapon_id = str(d.get("weapon_id", "w_m1911"))
	if weapon_id != "" and not _valid_item_id(weapon_id, ["weapon"]):
		weapon_id = ""
	secondary_id = str(d.get("secondary_id", ""))
	if secondary_id == weapon_id or (secondary_id != "" and not _valid_item_id(secondary_id, ["weapon"])):
		secondary_id = ""
	melee_id = str(d.get("melee_id", "w_machete"))
	if melee_id != "" and not _valid_item_id(melee_id, ["melee"]):
		melee_id = ""
	armor_id = str(d.get("armor_id", ""))
	if armor_id != "" and not _valid_item_id(armor_id, ["armor"]):
		armor_id = ""
	attachments = _clean_ids(d.get("attachments", []), ["buff"])
	var bl = d.get("backpack_layout", [])
	var sl = d.get("stash_layout", [])
	var al = d.get("attachment_layout", [])
	backpack_layout = bl if typeof(bl) == TYPE_ARRAY else []
	stash_layout = sl if typeof(sl) == TYPE_ARRAY else []
	attachment_layout = al if typeof(al) == TYPE_ARRAY else []
	backpack_layout = _sync_layout(backpack_layout, backpack)
	stash_layout = _sync_layout(stash_layout, stash)
	attachment_layout = _sync_layout(attachment_layout, attachments)
	var qs2 = d.get("quick_slots", ["", "", ""])
	quick_slots = ["", "", ""]
	if typeof(qs2) == TYPE_ARRAY:
		for i in mini(3, qs2.size()):
			var qid := str(qs2[i])
			if _valid_item_id(qid, ["med", "stim", "explosive", "consumable"]):
				quick_slots[i] = qid
	var vs = d.get("vendor_scrap", {})
	vendor_scrap = {}
	if typeof(vs) == TYPE_DICTIONARY:
		for k in vs.keys():
			vendor_scrap[str(k)] = maxi(0, int(vs[k]))
	# 旧档迁移：仅在字段缺失时初始化下限；已保存的合法低余额不能被覆盖（重启不得改变经济）
	for nid in npcs.keys():
		var nkey := str(nid)
		if not vendor_scrap.has(nkey):
			vendor_scrap[nkey] = VENDOR_SCRAP_LOW
	var vus = d.get("vendor_unique_stock", {})
	vendor_unique_stock = {}
	if typeof(vus) == TYPE_DICTIONARY:
		# 货架条目也走 id 校验，items.json 删除/改名后不留幽灵商品（0 废料可买）。
		for vk in vus.keys():
			if typeof(vus[vk]) != TYPE_ARRAY:
				continue
			var vlist: Array = []
			for vid in vus[vk]:
				var uid := str(vid)
				if uid != "" and _valid_item_id(uid, ["weapon", "melee", "armor", "buff"]):
					vlist.append(uid)
			vendor_unique_stock[str(vk)] = vlist
	var vcs = d.get("vendor_common_stock", {})
	vendor_common_stock = {}
	if typeof(vcs) == TYPE_DICTIONARY:
		# 普通货架随存档走：重启不得重抽（此前只在内存，重启后史诗/传说会重新掷骰）
		for ck in vcs.keys():
			var cl = vcs[ck]
			if typeof(cl) != TYPE_ARRAY:
				continue
			var clist: Array = []
			for cid in cl:
				var csid := str(cid)
				if csid != "" and _valid_item_id(csid):
					clist.append(csid)
			vendor_common_stock[str(ck)] = clist
	var ro = d.get("raid_open", {})
	raid_open = ro if typeof(ro) == TYPE_DICTIONARY else {}
	medkit_stock = maxi(0, int(d.get("medkit_stock", 1)))
	stim_stock = maxi(0, int(d.get("stim_stock", 1)))
	difficulty = clampi(int(d.get("difficulty", 0)), 0, 1)
	weapon_exp = {}
	var we = d.get("weapon_exp", {})
	if typeof(we) == TYPE_DICTIONARY:
		for wk in we.keys():
			var cls := str(wk)
			if WPERKS.has(cls):
				weapon_exp[cls] = maxf(0.0, float(we[wk]))
	explore_exp = maxf(0.0, float(d.get("explore_exp", 0.0)))
	var uf = d.get("uniques_found", [])
	uniques_found = []   # load_game 会被调用多次（autoload + Main），先清空防翻倍
	if typeof(uf) == TYPE_ARRAY:
		for uid in uf:
			var uid_s := str(uid)
			if uid_s != "" and _valid_item_id(uid_s):
				uniques_found.append(uid_s)
	_load_side_board(d)
	var st = d.get("stats", {})
	stats = st if typeof(st) == TYPE_DICTIONARY else stats
	var se = d.get("settings", {})
	if typeof(se) == TYPE_DICTIONARY:
		for k in settings.keys():
			settings[k] = float(se.get(k, settings[k]))
	var qu = d.get("quests", {})
	quests = qu if typeof(qu) == TYPE_DICTIONARY else {}
	return true

func wipe_save() -> void:
	stash = ["ar_vest", "dot_sight", "ammo_box", "gold_watch"]
	backpack = ["medkit", "stim"]
	scrap = 160
	weapon_id = "w_m1911"
	secondary_id = ""
	melee_id = "w_machete"
	armor_id = ""
	reputation = 0
	attachments = []
	backpack_layout = []
	stash_layout = []
	attachment_layout = []
	quick_slots = ["", "", ""]
	vendor_scrap = {}
	vendor_unique_stock = {}
	vendor_common_stock = {}   # 重置也清普通货架缓存：否则重抽结果残留内存覆盖新档
	vendor_buybacks = {}
	raid_open = {}
	medkit_stock = 1
	stim_stock = 1
	difficulty = 0
	stats = {"raids": 0, "extracts": 0, "deaths": 0, "kills": 0, "scrap_earned": 0}
	weapon_exp = {}
	explore_exp = 0
	uniques_found = []
	side_quests.clear()
	side_completed = 0
	last_result = {}
	quests = {}
	save_game()
