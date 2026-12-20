extends RefCounted
## 8x6 网格背包：物品占格、旋转、自动放置与背包增益汇总。
## mask 全局缓存：mask_of/_raw_mask 在摆放寻位时被 O(n²) 调用，
## Game.item 每次都 duplicate(true)，不缓存则打开仓库会卡数秒。
class_name InventoryModel

static var _raw_mask_cache: Dictionary = {}
static var _mask_rot_cache: Dictionary = {}
static var _stack_cache: Dictionary = {}

const COLS := 8
const ROWS := 6

var cols := 8
var rows := 6
var items: Array = []  # {id, x, y, rot, count}
var _grid: Array = []
var _grid_owner: Array = []   # 每格占用者 items 下标（-1=空），can_place 免逐物品扫描
# 可堆叠类型：医疗/药剂/投掷物/护甲补给（默认 3 个），杂物单独 5 个。
const STACK_TYPES := ["med", "stim", "explosive", "consumable", "junk"]
const STACK_MAX := 3
const STACK_MAX_BY_TYPE := {"junk": 5}

func _init(p_cols: int = COLS, p_rows: int = ROWS) -> void:
	cols = maxi(1, p_cols)
	rows = maxi(1, p_rows)
	clear()

func clear() -> void:
	items.clear()
	_grid.clear()
	_grid_owner.clear()
	for y in rows:
		var row: Array = []
		var orow: Array = []
		for x in cols:
			row.append(false)
			orow.append(-1)
		_grid.append(row)
		_grid_owner.append(orow)

func stack_max(id: String) -> int:
	if _stack_cache.has(id):
		return int(_stack_cache[id])
	var d := Game.item(id)
	var explicit := int(d.get("stack_max", 0))
	var typ := str(d.get("type", ""))
	var out := explicit
	if explicit <= 0:
		if STACK_TYPES.has(typ):
			out = int(STACK_MAX_BY_TYPE.get(typ, STACK_MAX))
		else:
			out = 1
	_stack_cache[id] = out
	return out

func count_of(it: Dictionary) -> int:
	return maxi(1, int(it.get("count", 1)))

func _add_count(id: String, n: int) -> int:
	var left := maxi(0, n)
	if stack_max(id) <= 1:
		return left
	for it in items:
		if left <= 0:
			break
		if str(it.get("id", "")) != id:
			continue
		var room := stack_max(id) - count_of(it)
		if room <= 0:
			continue
		var add := mini(room, left)
		it["count"] = count_of(it) + add
		left -= add
	if left != n:
		_rebuild_grid()
	return left

func _raw_mask(id: String) -> Array:
	if _raw_mask_cache.has(id):
		return _raw_mask_cache[id]
	var d := Game.item(id)
	var m = d.get("mask", null)
	if typeof(m) == TYPE_ARRAY and m.size() > 0:
		var out: Array = []
		for row in m:
			out.append(str(row))
		_raw_mask_cache[id] = out
		return out
	# 兼容旧的矩形 shape
	var s: Array = d.get("shape", [1, 1])
	var w := maxi(1, int(s[0]))
	var h := maxi(1, int(s[1]))
	var rows_out: Array = []
	for y in h:
		rows_out.append("#".repeat(w))
	_raw_mask_cache[id] = rows_out
	return rows_out

func mask_of(id: String, rot: int = 0) -> Array:
	var key := id + "#" + str(posmod(rot, 4))
	if _mask_rot_cache.has(key):
		return _mask_rot_cache[key]
	var out := _raw_mask(id)
	# 支持 0/90/180/270 四向旋转；每步顺时针 90°。
	for _step in range(posmod(rot, 4)):
		var h := out.size()
		var w := (out[0] as String).length()
		var turned: Array = []
		for ny in w:
			var row := ""
			for nx in h:
				row += (out[h - 1 - nx] as String)[ny]
			turned.append(row)
		out = turned
	_mask_rot_cache[key] = out
	return out

func shape_of(id: String) -> Vector2i:
	var m := _raw_mask(id)
	return Vector2i((m[0] as String).length(), m.size())

func size_of(it: Dictionary) -> Vector2i:
	var s := shape_of(str(it.get("id", "")))
	if posmod(int(it.get("rot", 0)), 2) == 1:
		return Vector2i(s.y, s.x)
	return s

func can_place(id: String, x: int, y: int, rot: int, ignore: int = -1) -> bool:
	var m := mask_of(id, rot)
	var h := m.size()
	var w := (m[0] as String).length()
	if x < 0 or y < 0 or x + w > cols or y + h > rows:
		return false
	# 直接查占用归属网格：O(mask 格数)，替代逐物品 mask_of 的 O(n) 扫描。
	for yy in h:
		var row: String = m[yy]
		for xx in w:
			if row[xx] != "#":
				continue
			var owner := int(_grid_owner[y + yy][x + xx])
			if owner >= 0 and owner != ignore:
				return false
	return true

func _count_snapshot() -> Array:
	var out: Array = []
	for it in items:
		out.append(count_of(it))
	return out

func _restore_counts(snap: Array) -> void:
	for i in mini(items.size(), snap.size()):
		items[i]["count"] = maxi(1, int(snap[i]))
	_rebuild_grid()

func place(id: String, x: int, y: int, rot: int = 0, n: int = 1) -> bool:
	var before := _count_snapshot()
	var left := maxi(1, n)
	left = _add_count(id, left)
	if left <= 0:
		return true
	if not can_place(id, x, y, rot):
		# 先合并后失败必须回滚，否则调用方会认为没放进，但堆叠已经凭空增加。
		_restore_counts(before)
		return false
	items.append({"id": id, "x": x, "y": y, "rot": rot, "count": left})
	_rebuild_grid()
	return true

## 优先并入已有同物堆叠（不占新格），返回未堆入的余量（0=全部并入）
func try_stack(id: String, n: int) -> int:
	return _add_count(id, n)

## 页面上某 id 的实际件数总和（含堆叠 count）
func count_id_total(id: String) -> int:
	var n := 0
	for it in items:
		if str(it.get("id", "")) == id:
			n += count_of(it)
	return n

func auto_place(id: String, preferred_rot: int = 0, n: int = 1) -> bool:
	var before := _count_snapshot()
	var left := maxi(1, n)
	left = _add_count(id, left)
	if left <= 0:
		return true
	var order: Array = []
	for rot in [preferred_rot, 0, 1, 2, 3]:
		if not order.has(rot):
			order.append(rot)
	for rot in order:
		for y in rows:
			for x in cols:
				if can_place(id, x, y, int(rot)):
					items.append({"id": id, "x": x, "y": y, "rot": int(rot), "count": left})
					_rebuild_grid()
					return true
	_restore_counts(before)
	return false

func auto_sort() -> bool:
	var old: Array = items.duplicate(true)
	var sorted: Array = items.duplicate(true)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := shape_of(str(a.get("id", "")))
		var sb := shape_of(str(b.get("id", "")))
		return sa.x * sa.y > sb.x * sb.y
	)
	clear()
	for it in sorted:
		var id := str(it.get("id", ""))
		var rot := int(it.get("rot", 0))
		var placed := false
		for r in [rot, 0, 1, 2, 3]:
			for y in rows:
				for x in cols:
					if can_place(id, x, y, int(r)):
						it["x"] = x
						it["y"] = y
						it["rot"] = int(r)
						items.append(it)
						_rebuild_grid()
						placed = true
						break
				if placed:
					break
			if placed:
				break
		if not placed:
			clear()
			items = old
			_rebuild_grid()
			return false
	return true

func move(index: int, x: int, y: int, rot: int) -> bool:
	if index < 0 or index >= items.size():
		return false
	var it: Dictionary = items[index]
	var id: String = it.get("id", "")
	if not can_place(id, x, y, rot, index):
		return false
	it["x"] = x
	it["y"] = y
	it["rot"] = rot
	_rebuild_grid()
	return true

func remove_at(index: int, amount: int = 0) -> Dictionary:
	if index < 0 or index >= items.size():
		return {}
	var it: Dictionary = items[index]
	var cnt := count_of(it)
	if amount > 0 and amount < cnt:
		it["count"] = cnt - amount
		_rebuild_grid()
		return {"id": str(it.get("id", "")), "count": amount}
	items.remove_at(index)
	_rebuild_grid()
	it["count"] = cnt
	return it

## 行数扩展（生存模式背包随等级变大）：重建占用网格，已有物品原位保留
func expand_rows(n: int) -> void:
	if n <= rows:
		return
	rows = n
	_grid = []
	_grid_owner = []
	for y in rows:
		var row: Array = []
		var orow: Array = []
		for x in cols:
			row.append(false)
			orow.append(-1)
		_grid.append(row)
		_grid_owner.append(orow)
	_rebuild_grid()


func _rebuild_grid() -> void:
	for y in rows:
		for x in cols:
			_grid[y][x] = false
			_grid_owner[y][x] = -1
	for i in items.size():
		var it: Dictionary = items[i]
		var m := mask_of(str(it.get("id", "")), int(it.get("rot", 0)))
		var ox := int(it.get("x", 0))
		var oy := int(it.get("y", 0))
		for yy in m.size():
			var row: String = m[yy]
			for xx in (row as String).length():
				if row[xx] != "#":
					continue
				var gx := ox + xx
				var gy := oy + yy
				if gx >= 0 and gy >= 0 and gx < cols and gy < rows:
					_grid[gy][gx] = true
					_grid_owner[gy][gx] = i

func occupied() -> Array:
	return _grid

func buffs() -> Dictionary:
	var out := {"dmg": 0.0, "spread": 0.0, "reload": 0.0, "recoil": 0.0, "mag": 0.0, "armor": 0.0, "range": 0.0, "pierce": 0.0, "speed": 0.0, "heal": 0.0}
	for it in items:
		var d := Game.item(str(it.get("id", "")))
		var e = d.get("effect", null)
		if typeof(e) != TYPE_DICTIONARY:
			continue
		for k in e.keys():
			out[k] = float(out.get(k, 0.0)) + float(e[k])
	return out

func find_usable(prefer_heal: bool) -> int:
	for i in items.size():
		var d := Game.item(str(items[i].get("id", "")))
		var u = d.get("use", null)
		if typeof(u) != TYPE_DICTIONARY:
			continue
		if prefer_heal:
			if u.has("heal"):
				return i
		else:
			if u.has("speed") or u.has("stamina"):
				return i
	# 没找到对应的就用任意一个可用的
	for i in items.size():
		var d2 := Game.item(str(items[i].get("id", "")))
		if typeof(d2.get("use", null)) == TYPE_DICTIONARY:
			return i
	return -1

func total_value() -> int:
	var v := 0
	for it in items:
		v += int(Game.item(str(it.get("id", ""))).get("value", 0)) * count_of(it)
	return v
