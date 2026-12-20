class_name MapData
extends RefCounted
## 随机封锁区：6×5 个 760×720 地块随机组合成街区。
## 每个地块从医疗站 / 仓储区 / 加油站 / 林间小屋 / 民居 / 营地 / 林地 / 池塘 / 广场 / 路障里抽，
## 建筑位置、门洞、室内隔断、搜刮点、敌人、车辆与装饰都由种子决定。

const W := 4560.0
const H := 3600.0
const COLS := 6
const ROWS := 5
const PLOT_W := 760.0
const PLOT_H := 720.0
const MARGIN := 78.0

const BUILDING_KINDS := ["medical", "warehouse", "gas", "cabin", "house"]

static var _preview: Dictionary = {}

static func preview_layout() -> Dictionary:
	if _preview.is_empty():
		_preview = generate(20261023, 0)
	return _preview

static func plot_rect(c: int, r: int) -> Rect2:
	return Rect2(c * PLOT_W, r * PLOT_H, PLOT_W, PLOT_H)

static func generate(seed_value: int, danger: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var layout := {
		"seed": seed_value,
		"w": W, "h": H,
		"spawn": Vector2.ZERO,
		"preview_pos": Vector2.ZERO,
		"extract": Vector2.ZERO,
		"extract_r": 158.0,
		"boss_pos": Vector2.ZERO,
		"spawn_plot": Vector2i(0, ROWS - 1),
		"extract_plot": Vector2i(COLS - 1, 0),
		"boss_plot": Vector2i(2, 1),
		"plot_types": [],
		"walls": [],
		"doors": [],
		"roads": [],
		"buildings": [],
		"floors": [],
		"ponds": [],
		"loot_spots": [],
		"enemy_spots": [],
		"props": [],
		"lights": [],
	}

	# 地块类型网格
	var types: Array = []
	for r in ROWS:
		var row: Array = []
		for c in COLS:
			row.append("")
		types.append(row)
	# 出生点：随机地图边缘地块（改建为营地）。
	var edge_plots: Array = []
	for r0 in ROWS:
		for c0 in COLS:
			if c0 == 0 or c0 == COLS - 1 or r0 == 0 or r0 == ROWS - 1:
				edge_plots.append(Vector2i(c0, r0))
	var spawn_plot: Vector2i = edge_plots[rng.randi_range(0, edge_plots.size() - 1)]
	layout["spawn_plot"] = spawn_plot
	types[spawn_plot.y][spawn_plot.x] = "camp"

	# 撤离点：随机边缘地块，与出生点切比雪夫距离 4-5。
	var extract_candidates: Array = []
	for e0 in edge_plots:
		var dd: int = maxi(absi(e0.x - spawn_plot.x), absi(e0.y - spawn_plot.y))
		if dd >= 4:
			extract_candidates.append(e0)
	var ex: Vector2i = extract_candidates[rng.randi_range(0, extract_candidates.size() - 1)]
	if ex == layout["spawn_plot"]:
		ex = Vector2i(COLS - 1, 0)
	types[ex.y][ex.x] = "plaza"
	layout["extract_plot"] = ex

	var boss_candidates := [Vector2i(2, 1), Vector2i(3, 1), Vector2i(2, 2), Vector2i(3, 2), Vector2i(2, 3), Vector2i(3, 3), Vector2i(4, 2)]
	var bp: Vector2i = boss_candidates[rng.randi_range(0, boss_candidates.size() - 1)]
	if bp == ex or bp == layout["spawn_plot"]:
		bp = Vector2i(2, 1)
		if bp == ex:
			bp = Vector2i(1, 1)
	# Boss 地块选开阔型（不带房间建筑），战斗空间完整
	var boss_kind: String = ["forest", "plaza", "roadblock"][rng.randi_range(0, 2)]
	types[bp.y][bp.x] = boss_kind
	layout["boss_plot"] = bp

	var pool := [
		"medical", "warehouse", "warehouse", "gas", "gas", "cabin", "house", "house",
		"forest", "forest", "forest", "forest", "pond", "plaza", "plaza", "roadblock", "roadblock"
	]
	var pond_count := 0
	var camp_count := 0
	for r in ROWS:
		for c in COLS:
			if str(types[r][c]) != "":
				if types[r][c] == "pond":
					pond_count += 1
				elif types[r][c] == "camp":
					camp_count += 1
				continue
			for attempt in 8:
				var t: String = str(pool[rng.randi_range(0, pool.size() - 1)])
				if t == "pond" and pond_count >= 2:
					continue
				if t == "camp" and camp_count >= 2:
					continue
				types[r][c] = t
				if t == "pond":
					pond_count += 1
				elif t == "camp":
					camp_count += 1
				break
			if str(types[r][c]) == "":
				types[r][c] = "forest"
	layout["plot_types"] = types

	# 街道：沿地块边界的网格路，宽 120
	for c in range(1, COLS):
		var x := c * PLOT_W - 60.0
		(layout["roads"] as Array).append(Rect2(x, 0, 120, H))
	for r in range(1, ROWS):
		var y := r * PLOT_H - 60.0
		(layout["roads"] as Array).append(Rect2(0, y, W, 120))

	# 出生点 / 撤离点 / 预览点
	var sp_plot := plot_rect(spawn_plot.x, spawn_plot.y)
	layout["spawn"] = sp_plot.get_center() + Vector2(0, 70)
	var ex_plot := plot_rect(int(ex.x), int(ex.y))
	layout["extract"] = ex_plot.get_center()
	layout["preview_pos"] = sp_plot.get_center() + Vector2(0, -40)
	for r in ROWS:
		for c in COLS:
			var t2: String = str(types[r][c])
			if (t2 == "forest" or t2 == "plaza" or t2 == "camp") and Vector2i(c, r) != layout["spawn_plot"] and Vector2i(c, r) != ex:
				layout["preview_pos"] = plot_rect(c, r).get_center() + Vector2(0, 40)
				break
		if layout["preview_pos"] != sp_plot.get_center() + Vector2(0, -40):
			break

	# 每个地块
	for r in ROWS:
		for c in COLS:
			_gen_plot(layout, c, r, str(types[r][c]), rng, danger)

	# 街道连接处堵塞：约 45% 的内部十字路口放一辆横跨的废车（按种子稳定），
	# 玩家必须绕道；其余路口保持畅通，路网整体仍连通（pathtest 校验）。
	for bc in range(1, COLS):
		for br in range(1, ROWS):
			if rng.randf() >= 0.45:
				continue
			var jcenter := Vector2(float(bc) * PLOT_W, float(br) * PLOT_H)
			_add_prop(layout, "car_%d" % rng.randi_range(0, 2), jcenter + Vector2(0, 105), 1.0, PI * 0.5, "rect", 0.0, Vector2(120, 210), 0, true)
			(layout["props"] as Array)[-1]["junction"] = true

	# 远地块肥沃化：离出生越远风险越高，用军需容器补偿赶路时间（撤离/Boss 地块除外）。
	for r2 in ROWS:
		for c2 in COLS:
			var dd2: int = maxi(absi(c2), absi(r2 - (ROWS - 1)))
			if dd2 < 2:
				continue
			var key := Vector2i(c2, r2)
			if key == layout["extract_plot"] or key == layout["boss_plot"] or key == layout["spawn_plot"]:
				continue
			if rng.randf() < 0.35:
				var sp2: Vector2 = _safe_point(layout, plot_rect(c2, r2).grow(-90), rng, 18.0)
				_add_loot(layout, sp2, "military")

	# Boss 位置：优先放在 Boss 地块的建筑中心
	var boss_rect: Rect2 = plot_rect(int(bp.x), int(bp.y))
	var boss_pos: Vector2 = boss_rect.get_center()
	for b in layout["buildings"]:
		var br: Rect2 = b["rect"]
		if b.get("plot", Vector2i(-1, -1)) == bp:
			boss_pos = br.get_center()
			if _inside_any_wall(boss_pos, layout, 46.0):
				boss_pos = _safe_point(layout, br.grow(-90.0), rng, 46.0)
			break
	# Boss 地块现为开阔型：落点避开碰撞物件（沙袋/车堆），防止 Boss 卡进障碍
	for _bm in 12:
		var _bclear := true
		for _bp in (layout["props"] as Array):
			if str(_bp.get("collide", "")) != "" and not bool(_bp.get("junction", false)) \
					and (boss_pos as Vector2).distance_to(_bp["pos"] as Vector2) < 90.0:
				_bclear = false
				break
		if _bclear:
			break
		boss_pos = _safe_point(layout, boss_rect.grow(-90), rng, 16.0)
	layout["boss_pos"] = boss_pos
	var guard_offsets := [Vector2(-100, 60), Vector2(110, -40), Vector2(-130, -70), Vector2(130, 70), Vector2(0, 120)]
	var guards := 0
	for off in guard_offsets:
		if guards >= 2:
			break
		var gp: Vector2 = boss_pos + off
		if not _inside_any_wall(gp, layout, 16.0):
			_add_enemy(layout, gp, "walker", rng, true)
			guards += 1

	# 随机池塘可能在相邻地块边缘压住建筑/门洞，导致房间被水体碰撞封死。
	_resolve_ponds(layout)
	_scatter_props(layout, rng)
	_add_street_lights(layout, rng)
	# 搜刮点通行保障（必须在全部地块/物件生成之后）：
	# a) 压进水塘碰撞圈的搜刮点剔除；b) 压进交互范围的碰撞物件移除。
	# 容器数量按难度削减：普通保留 75%，困难保留 90%（困难风险更高，留的容器更多）。
	var keep_ratio := 0.75 if danger == 0 else 0.90
	var final_loots: Array = []
	for l in layout.get("loot_spots", []):
		var lp: Vector2 = l.get("pos", Vector2.ZERO)
		var drop := false
		for p in layout.get("props", []):
			if str(p.get("tex", "")) == "pond" and lp.distance_to(p.get("pos", Vector2.ZERO)) < 240.0:
				drop = true
				break
		if drop:
			continue
		# 按种子稳定削减；同种子重开得到同样的容器布局。
		if rng.randf() > keep_ratio:
			continue
		# 出生点/撤离点地块固定设计，不带容器
		var _no_loot := false
		for _nk in [layout["spawn_plot"], layout["extract_plot"]]:
			if plot_rect(int(_nk.x), int(_nk.y)).has_point(lp):
				_no_loot = true
				break
		if _no_loot:
			continue
		final_loots.append(l)
	layout["loot_spots"] = final_loots
	var kept_props: Array = []
	for p in layout.get("props", []):
		var keep := true
		if str(p.get("tex", "")) != "pond" and str(p.get("collide", "")) != "" and not bool(p.get("junction", false)):
			for l in layout.get("loot_spots", []):
				if _prop_spot_gap(p, l.get("pos", Vector2.ZERO)) < 150.0:
					keep = false
					break
		if keep:
			kept_props.append(p)
	layout["props"] = kept_props
	return layout

# ------------------------------------------------------------------ 地块
static func _gen_plot(layout: Dictionary, c: int, r: int, kind: String, rng: RandomNumberGenerator, danger: int) -> void:
	var plot := plot_rect(c, r)
	var is_spawn: bool = Vector2i(c, r) == layout["spawn_plot"]
	var is_extract: bool = Vector2i(c, r) == layout["extract_plot"]
	var is_boss: bool = Vector2i(c, r) == layout["boss_plot"]

	if kind in BUILDING_KINDS:
		var b := _make_building(layout, plot, c, r, kind, rng)
		var br: Rect2 = b["rect"]
		var inner := br.grow(-72.0)
		var count := 1
		if kind == "medical" or kind == "warehouse":
			count = 2
		for i in count:
			_add_loot(layout, _safe_point(layout, inner, rng, 18.0), _loot_for(kind, rng))
		# 建筑外一个（只给医疗/仓储，或少量其他建筑）
		if kind == "medical" or kind == "warehouse" or rng.randf() < 0.35:
			var outside := Vector2(br.position.x - 58, br.position.y + rng.randf_range(40, br.size.y - 40))
			if not _inside_any_wall(outside, layout, 12.0):
				_add_loot(layout, outside, _loot_for(kind, rng))
		var enemies := 1 + rng.randi_range(0, 1) + (1 if danger == 1 else 0)
		for i in enemies:
			var ep := _safe_point(layout, inner, rng, 24.0) if rng.randf() < 0.55 else _rand_open_point(layout, plot, rng, br)
			_add_enemy(layout, ep, _enemy_for(kind, rng), rng, false)
		# 室内杂物
		for i in 2:
			var pp := _safe_point(layout, inner, rng, 30.0)
			_add_prop(layout, "crate_%d" % rng.randi_range(0, 1), pp, rng.randf_range(0.65, 0.85), rng.randf_range(0, TAU), "circle", rng.randf_range(26, 34), Vector2.ZERO, 0, true)
		if kind == "warehouse":
			for i in 2:
				var cp := br.position + Vector2(30 + i * 300, br.size.y + 46)
				_add_prop(layout, "container", cp, 0.9, rng.randf_range(-0.08, 0.08), "rect", 0.0, Vector2(285, 112))
		elif kind == "gas":
			_add_prop(layout, "barrel_0", br.position + Vector2(30, br.size.y + 30), 0.8, 0, "circle", 30.0, Vector2.ZERO)
			_add_prop(layout, "barrel_1", br.position + Vector2(80, br.size.y + 24), 0.8, 0, "circle", 30.0, Vector2.ZERO)
		elif kind == "medical":
			_add_prop(layout, "barrel_1", br.position + Vector2(br.size.x + 26, 40), 0.7, 0, "circle", 26.0, Vector2.ZERO)
		elif kind == "cabin":
			_add_prop(layout, "dead_tree", br.position + Vector2(-50, br.size.y + 40), 0.9, rng.randf_range(0, TAU), "", 0.0, Vector2.ZERO)
		return

	match kind:
		"camp":
			_gen_camp(layout, plot, is_spawn, c, r, rng, danger)
		"forest":
			_add_loot(layout, _safe_point(layout, plot.grow(-90), rng, 16.0), "supply" if rng.randf() < 0.6 else "tool")
			for i in (1 + (1 if danger == 1 else 0)):
				_add_enemy(layout, _safe_point(layout, plot.grow(-90), rng, 20.0), _enemy_for("forest", rng), rng, false)
			for i in 5:
				var tp := _safe_point(layout, plot.grow(-80), rng, 26.0)
				_add_prop(layout, "tree_%d" % rng.randi_range(0, 2), tp, rng.randf_range(0.75, 1.15), rng.randf_range(0, TAU), "circle", rng.randf_range(20, 28), Vector2.ZERO)
		"pond":
			var pc := plot.get_center() + Vector2(rng.randf_range(-60, 60), rng.randf_range(-40, 40))
			_add_prop(layout, "pond", pc, 1.0, 0, "pond", 0.0, Vector2.ZERO, -8)
			(layout["ponds"] as Array).append({"pos": pc, "r": 230.0})
			_add_loot(layout, pc + Vector2(255, 40), "med")
			_add_enemy(layout, pc + Vector2(rng.randf_range(-300, 300), rng.randf_range(-250, 250)), "walker", rng, false)
			for i in 7:
				var bp2 := pc + Vector2.RIGHT.rotated(rng.randf_range(0, TAU)) * rng.randf_range(250, 300)
				_add_prop(layout, "bush_%d" % rng.randi_range(0, 2), bp2, rng.randf_range(0.8, 1.15), rng.randf_range(0, TAU), "", 0.0, Vector2.ZERO)
			(layout["lights"] as Array).append({"pos": pc + Vector2(0, -20), "color": Color(0.45, 0.72, 0.9), "energy": 0.45, "scale": 2.4, "flicker": false})
		"plaza":
			_gen_plaza(layout, plot, is_extract, rng, danger)
		"roadblock":
			_gen_roadblock(layout, plot, rng, danger)
		_:
			_add_loot(layout, _rand_point(rng, plot.grow(-100)), "supply")
			_add_enemy(layout, _rand_point(rng, plot.grow(-100)), _enemy_for("forest", rng), rng, false)

	if is_extract:
		_gen_extract(layout, plot, rng)
	if is_boss:
		_add_loot(layout, plot.get_center() + Vector2(70, 0), "military")

static func _gen_camp(layout: Dictionary, plot: Rect2, is_spawn: bool, _c: int, _r: int, rng: RandomNumberGenerator, _danger: int) -> void:
	var center := plot.get_center()
	_add_prop(layout, "tent", center + Vector2(-150, -40), 0.85, -0.2, "rect", 0.0, Vector2(145, 86))
	_add_prop(layout, "tent", center + Vector2(155, -80), 0.75, 0.28, "rect", 0.0, Vector2(120, 70))
	_add_prop(layout, "campfire", center + Vector2(-70, 60), 0.9, 0, "circle", 30.0, Vector2.ZERO)
	_add_prop(layout, "sandbag", center + Vector2(30, -160), 0.7, 0.15, "rect", 0.0, Vector2(155, 42))
	_add_prop(layout, "crate_0", center + Vector2(120, 100), 0.75, 0.2, "circle", 30.0, Vector2.ZERO)
	(layout["lights"] as Array).append({"pos": center + Vector2(-70, 60), "color": Color(1.0, 0.62, 0.28), "energy": 1.15, "scale": 1.9, "flicker": true})
	if is_spawn:
		pass   # 出生营地固定设计，不带容器
	else:
		_add_loot(layout, center + Vector2(110, 40), "supply")
		if rng.randf() < 0.6:
			_add_enemy(layout, center + Vector2(rng.randf_range(-220, 220), rng.randf_range(-200, 200)), "walker", rng, false)

static func _gen_plaza(layout: Dictionary, plot: Rect2, is_extract: bool, rng: RandomNumberGenerator, danger: int) -> void:
	var center := plot.get_center()
	if not is_extract:
		for i in rng.randi_range(1, 2):
			var p := _rand_point(rng, plot.grow(-120))
			_add_prop(layout, "car_%d" % rng.randi_range(0, 2), p, 0.95, rng.randf_range(0, TAU), "rect", 0.0, Vector2(120, 210))
		_add_loot(layout, _safe_point(layout, plot.grow(-100), rng, 16.0), "ammo")
		_add_loot(layout, _safe_point(layout, plot.grow(-100), rng, 16.0), "weapon")
		for i in (1 + (1 if danger == 1 else 0)):
			_add_enemy(layout, _safe_point(layout, plot.grow(-100), rng, 20.0), _enemy_for("plaza", rng), rng, false)
	else:
		# 撤离广场：留出中心，车辆放在外圈
		for i in 2:
			var p2 := center + Vector2.RIGHT.rotated(rng.randf_range(0, TAU)) * rng.randf_range(260, 320)
			_add_prop(layout, "car_%d" % rng.randi_range(0, 2), p2, 0.95, rng.randf_range(0, TAU), "rect", 0.0, Vector2(120, 210))
		pass   # 撤离广场固定设计，不带容器

static func _gen_roadblock(layout: Dictionary, plot: Rect2, rng: RandomNumberGenerator, danger: int) -> void:
	var center := plot.get_center()
	for i in 3:
		var p := center + Vector2(rng.randf_range(-180, 180), rng.randf_range(-80, 120))
		_add_prop(layout, "sandbag", p, rng.randf_range(0.6, 0.8), rng.randf_range(0, TAU), "rect", 0.0, Vector2(150, 42))
	_add_prop(layout, "car_1", center + Vector2(200, -120), 0.95, rng.randf_range(0, TAU), "rect", 0.0, Vector2(120, 210))
	_add_loot(layout, center + Vector2(-90, 90), "military")
	for i in (1 + (1 if danger == 1 else 0)):
		_add_enemy(layout, _safe_point(layout, plot.grow(-100), rng, 20.0), _enemy_for("roadblock", rng), rng, false)

static func _gen_extract(layout: Dictionary, _plot: Rect2, _rng: RandomNumberGenerator) -> void:
	var ex: Vector2 = layout["extract"]
	# 沙袋半环，西侧留口，方便从路网进入
	for i in 8:
		var a := -PI * 0.1 + (float(i) / 7.0) * PI * 1.2
		var p := ex + Vector2(cos(a), sin(a)) * 178.0
		_add_prop(layout, "sandbag", p, 0.62, a + PI * 0.5, "rect", 0.0, Vector2(150, 42))
	_add_prop(layout, "crate_1", ex + Vector2(-70, -120), 0.7, -0.1, "circle", 30.0, Vector2.ZERO)
	_add_prop(layout, "barrel_0", ex + Vector2(110, 105), 0.75, 0, "circle", 30.0, Vector2.ZERO)
	(layout["lights"] as Array).append({"pos": ex, "color": Color(0.5, 1.0, 0.45), "energy": 1.15, "scale": 3.0, "flicker": true})

# ------------------------------------------------------------------ 建筑
static func _make_building(layout: Dictionary, plot: Rect2, c: int, r: int, kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var size := Vector2(440, 340)
	var bname := "HOUSE"
	var bcn := "民居"
	match kind:
		"medical":
			size = Vector2(460, 360); bname = "CLINIC"; bcn = "医疗站"
		"warehouse":
			size = Vector2(600, 420); bname = "WAREHOUSE"; bcn = "仓储区"
		"gas":
			size = Vector2(420, 320); bname = "GAS STATION"; bcn = "加油站"
		"cabin":
			size = Vector2(300, 240); bname = "CABIN"; bcn = "林间小屋"
		"house":
			size = Vector2(370, 300); bname = "HOUSE"; bcn = "民居"
	var max_off := plot.size - size - Vector2(MARGIN * 2, MARGIN * 2)
	var off := Vector2(rng.randf_range(0, maxf(1, max_off.x)), rng.randf_range(0, maxf(1, max_off.y)))
	var rect := Rect2(plot.position + Vector2(MARGIN, MARGIN) + off, size)
	var t := 22.0
	var gap_w := 120.0
	var door_side := rng.randi_range(0, 3)
	# 每栋建筑至少两个相对门：即使一侧被随机地形/道具挡住，另一侧仍能进入。
	var doors: Array = [door_side, (door_side + 2) % 4]
	if size.x > 430 and rng.randf() < 0.45:
		var third := (door_side + rng.randi_range(1, 3)) % 4
		if not doors.has(third):
			doors.append(third)
	_make_walls_with_doors(layout, rect, doors, gap_w, t)

	# 室内隔断
	if (kind == "medical" or kind == "warehouse" or kind == "house") and size.x > 330:
		var x := rect.position.x + rect.size.x * rng.randf_range(0.52, 0.62)
		var gap_start := rect.position.y + rect.size.y * rng.randf_range(0.38, 0.56)
		_add_wall(layout, Rect2(x, rect.position.y + t, 18, gap_start - rect.position.y - t))
		_add_wall(layout, Rect2(x, gap_start + 100.0, 18, rect.position.y + rect.size.y - t - (gap_start + 100.0)))
		# 隔断通道也记录为门洞，随机箱子不能堵在这里。
		(layout["doors"] as Array).append({
			"pos": Vector2(x + 9.0, gap_start + 50.0),
			"inside": true,
			"side": -1,
		})

	(layout["floors"] as Array).append(rect.grow(-t))
	var b := {"name": bname, "cn": bcn, "rect": rect, "kind": kind, "plot": Vector2i(c, r)}
	(layout["buildings"] as Array).append(b)
	(layout["lights"] as Array).append({
		"pos": rect.get_center(),
		"color": Color(0.72, 0.84, 1.0) if kind == "medical" else Color(1.0, 0.72, 0.40),
		"energy": 1.0, "scale": 2.3, "flicker": kind != "medical"
	})
	return b

static func _make_walls_with_doors(layout: Dictionary, rect: Rect2, doors: Array, gap_w: float, t: float) -> void:
	var pos := rect.position
	var sz := rect.size
	for side in 4:
		var has_door: bool = doors.has(side)
		if side == 0 or side == 1:
			var y := pos.y if side == 0 else pos.y + sz.y - t
			var start := pos.x
			var length := sz.x
			if has_door:
				var gap_start := start + _door_band(length, gap_w)
				_add_wall(layout, Rect2(start, y, gap_start - start, t))
				_add_wall(layout, Rect2(gap_start + gap_w, y, start + length - (gap_start + gap_w), t))
				(layout["doors"] as Array).append({
					"pos": Vector2(gap_start + gap_w * 0.5, y + t * 0.5),
					"inside": false,
					"side": side,
				})
			else:
				_add_wall(layout, Rect2(start, y, length, t))
		else:
			var x := pos.x if side == 2 else pos.x + sz.x - t
			var start_y := pos.y
			var length_y := sz.y
			if has_door:
				var gap_start_y := start_y + _door_band(length_y, gap_w)
				_add_wall(layout, Rect2(x, start_y, t, gap_start_y - start_y))
				_add_wall(layout, Rect2(x, gap_start_y + gap_w, t, start_y + length_y - (gap_start_y + gap_w)))
				(layout["doors"] as Array).append({
					"pos": Vector2(x + t * 0.5, gap_start_y + gap_w * 0.5),
					"inside": false,
					"side": side,
				})
			else:
				_add_wall(layout, Rect2(x, start_y, t, length_y))

static func _door_band(length: float, gap_w: float) -> float:
	return maxf(70.0, length * 0.5 - gap_w * 0.5)

static func _add_wall(layout: Dictionary, r: Rect2) -> void:
	if r.size.x < 2.0 or r.size.y < 2.0:
		return
	(layout["walls"] as Array).append(r)

# ------------------------------------------------------------------ 实体
static func _loot_for(kind: String, rng: RandomNumberGenerator) -> String:
	var pool: Array = ["supply"]
	match kind:
		"medical": pool = ["med", "med", "supply"]
		"warehouse": pool = ["ammo", "weapon", "military", "luxury"]
		"gas": pool = ["ammo", "tool", "luxury"]
		"cabin": pool = ["luxury", "military"]
		"house": pool = ["supply", "tool", "luxury"]
		"forest": pool = ["tool", "supply"]
		"plaza": pool = ["ammo", "weapon"]
		"roadblock": pool = ["military", "ammo"]
	return str(pool[rng.randi_range(0, pool.size() - 1)])

static func _enemy_for(kind: String, rng: RandomNumberGenerator) -> String:
	var roll := rng.randf()
	match kind:
		"warehouse":
			if roll < 0.12:
				return "brute"
			if roll < 0.20:
				return "hound"
			if roll < 0.30:
				return "fatty"
			if roll < 0.35:
				return "bloater"
			if roll < 0.47:
				return "spitter"
			if roll < 0.70:
				return "runner"
			return "walker"
		"plaza", "roadblock":
			if roll < 0.30:
				return "runner"
			if roll < 0.38:
				return "hound"
			if roll < 0.52:
				return "spitter"
			if roll < 0.58:
				return "bloater"
			if roll < 0.64:
				return "fatty"
			if roll < 0.69:
				return "brute"
			return "walker"
		"forest":
			if roll < 0.25:
				return "runner"
			if roll < 0.38:
				return "hound"
			if roll < 0.44:
				return "bloater"
			if roll < 0.49:
				return "fatty"
			return "walker"
		"pond":
			return "walker"
		_:
			if roll < 0.18:
				return "runner"
			if roll < 0.27:
				return "hound"
			if roll < 0.37:
				return "spitter"
			if roll < 0.43:
				return "bloater"
			if roll < 0.48:
				return "fatty"
			return "walker"

static func _add_loot(layout: Dictionary, pos: Vector2, type_id: String) -> void:
	if _inside_any_wall(pos, layout, 10.0):
		return
	(layout["loot_spots"] as Array).append({"pos": pos, "type": type_id})

static func _add_enemy(layout: Dictionary, pos: Vector2, type_id: String, _rng: RandomNumberGenerator, ignore_safety: bool = false) -> void:
	if not ignore_safety:
		var spawn: Vector2 = layout["spawn"]
		var extract: Vector2 = layout["extract"]
		if pos.distance_to(spawn) < 300.0 or pos.distance_to(extract) < 300.0:
			return
	if _inside_any_wall(pos, layout, 14.0):
		return
	(layout["enemy_spots"] as Array).append({"pos": pos, "type": type_id})

static func _add_prop(layout: Dictionary, tex_name: String, pos: Vector2, scale: float, rot: float, collide: String, r: float, size: Vector2, z: int = 0, allow_indoor: bool = false) -> void:
	# 门洞/房间通道净空：树、车、箱子、桶等不能堵在门口。
	if tex_name != "pond":
		if not allow_indoor and _inside_any_building(pos, layout.get("buildings", []), 0.0):
			return
		var extra := 0.0
		if collide == "circle":
			extra = r * scale * 0.6
		elif collide == "rect":
			extra = maxf(size.x, size.y) * scale * 0.35
		if _near_door(layout, pos, 78.0 + extra):
			return
	(layout["props"] as Array).append({
		"tex": tex_name, "pos": pos, "scale": scale, "rot": rot,
		"collide": collide, "r": r, "size": size, "z": z
	})

static func _near_door(layout: Dictionary, pos: Vector2, clearance: float) -> bool:
	for d in layout.get("doors", []):
		if pos.distance_to(d.get("pos", Vector2.ZERO)) < clearance:
			return true
	return false

static func _resolve_ponds(layout: Dictionary) -> void:
	var buildings: Array = layout.get("buildings", [])
	var kept: Array = []
	for pd in layout.get("ponds", []):
		var pos: Vector2 = pd.get("pos", Vector2.ZERO)
		var rad := float(pd.get("r", 230.0))
		var blocked := false
		for b in buildings:
			var br: Rect2 = b["rect"]
			var nearest := Vector2(
				clampf(pos.x, br.position.x, br.end.x),
				clampf(pos.y, br.position.y, br.end.y)
			)
			if pos.distance_to(nearest) < rad + 90.0:
				blocked = true
				break
		if not blocked:
			kept.append(pd)
	if kept.size() == (layout.get("ponds", []) as Array).size():
		return
	var removed_pos: Array = []
	for pd in layout.get("ponds", []):
		if not kept.has(pd):
			removed_pos.append(pd.get("pos", Vector2.ZERO))
	layout["ponds"] = kept
	var kept_pos: Array = []
	for pd in kept:
		kept_pos.append(pd.get("pos", Vector2.ZERO))
	var props: Array = []
	for p in layout.get("props", []):
		var pp: Vector2 = p.get("pos", Vector2.ZERO)
		var tx := str(p.get("tex", ""))
		var remove := false
		for rp in removed_pos:
			if tx == "pond" and pp.distance_to(rp) < 2.0:
				remove = true
			elif tx.begins_with("bush") and pp.distance_to(rp) < 330.0:
				remove = true
		if remove:
			continue
		props.append(p)
	layout["props"] = props
	var loots: Array = []
	for l in layout.get("loot_spots", []):
		var lp: Vector2 = l.get("pos", Vector2.ZERO)
		var remove := false
		for rp in removed_pos:
			if lp.distance_to(rp) < 360.0:
				remove = true
		if not remove:
			loots.append(l)
	layout["loot_spots"] = loots
	var enemies: Array = []
	for e in layout.get("enemy_spots", []):
		var ep: Vector2 = e.get("pos", Vector2.ZERO)
		var remove := false
		for rp in removed_pos:
			if ep.distance_to(rp) < 360.0:
				remove = true
		if not remove:
			enemies.append(e)
	layout["enemy_spots"] = enemies
	var lights: Array = []
	for l in layout.get("lights", []):
		var lp: Vector2 = l.get("pos", Vector2.ZERO)
		var remove := false
		for rp in removed_pos:
			if lp.distance_to(rp) < 80.0:
				remove = true
		if not remove:
			lights.append(l)
	layout["lights"] = lights

## 物件碰撞体到搜刮点的间距（不碰撞返回 0）
static func _prop_spot_gap(p: Dictionary, spot: Vector2) -> float:
	var pos: Vector2 = p.get("pos", Vector2.ZERO)
	var sc := float(p.get("scale", 1.0))
	var col := str(p.get("collide", ""))
	if col == "circle":
		return maxf(0.0, pos.distance_to(spot) - float(p.get("r", 24.0)) * sc)
	if col == "rect":
		var sz: Vector2 = p.get("size", Vector2(100, 60)) * sc
		var cpos := pos + Vector2(0, -sz.y * 0.5)
		var rel := spot - cpos
		var c := cos(-float(p.get("rot", 0.0)))
		var sn := sin(-float(p.get("rot", 0.0)))
		var dx := absf(rel.x * c - rel.y * sn) - sz.x * 0.5
		var dy := absf(rel.x * sn + rel.y * c) - sz.y * 0.5
		return Vector2(maxf(dx, 0.0), maxf(dy, 0.0)).length()
	return 99999.0

static func _rand_point(rng: RandomNumberGenerator, rect: Rect2) -> Vector2:
	return Vector2(rng.randf_range(rect.position.x, rect.end.x), rng.randf_range(rect.position.y, rect.end.y))

static func _safe_point(layout: Dictionary, rect: Rect2, rng: RandomNumberGenerator, wall_margin: float = 16.0) -> Vector2:
	for i in 24:
		var p := _rand_point(rng, rect)
		if not _inside_any_wall(p, layout, wall_margin):
			return p
	return rect.get_center()

static func _inside_any_wall(pos: Vector2, layout: Dictionary, margin: float = 10.0) -> bool:
	for w in layout.get("walls", []):
		if (w as Rect2).grow(margin).has_point(pos):
			return true
	return false

static func _rand_open_point(_layout: Dictionary, plot: Rect2, rng: RandomNumberGenerator, building: Rect2) -> Vector2:
	for i in 20:
		var p := _rand_point(rng, plot.grow(-80))
		if not building.grow(35).has_point(p):
			return p
	return plot.get_center() + Vector2(220, 0)

# ------------------------------------------------------------------ 全局装饰
static func _scatter_props(layout: Dictionary, rng: RandomNumberGenerator) -> void:
	var buildings: Array = layout["buildings"]
	var roads: Array = layout["roads"]
	var ponds: Array = layout["ponds"]
	var spawn: Vector2 = layout["spawn"]
	var extract: Vector2 = layout["extract"]
	var loots: Array = layout["loot_spots"]

	# 树木 / 灌木 / 石头 / 碎石
	var placed := 0
	var tries := 0
	while placed < 135 and tries < 2200:
		tries += 1
		var p := Vector2(rng.randf_range(50, W - 50), rng.randf_range(50, H - 50))
		if _prop_blocked(p, buildings, roads, ponds, spawn, extract, loots, 42.0):
			continue
		var idx := rng.randi_range(0, 2)
		_add_prop(layout, "tree_%d" % idx, p, rng.randf_range(0.72, 1.22), rng.randf_range(0, TAU), "circle", rng.randf_range(20, 30), Vector2.ZERO)
		placed += 1

	placed = 0
	tries = 0
	while placed < 95 and tries < 1800:
		tries += 1
		var p2 := Vector2(rng.randf_range(50, W - 50), rng.randf_range(50, H - 50))
		if _prop_blocked(p2, buildings, roads, ponds, spawn, extract, loots, 22.0):
			continue
		_add_prop(layout, "bush_%d" % rng.randi_range(0, 2), p2, rng.randf_range(0.7, 1.15), rng.randf_range(0, TAU), "", 0.0, Vector2.ZERO)
		placed += 1

	placed = 0
	tries = 0
	while placed < 46 and tries < 1400:
		tries += 1
		var p3 := Vector2(rng.randf_range(50, W - 50), rng.randf_range(50, H - 50))
		if _prop_blocked(p3, buildings, roads, ponds, spawn, extract, loots, 38.0):
			continue
		_add_prop(layout, "rock_%d" % rng.randi_range(0, 2), p3, rng.randf_range(0.65, 1.15), rng.randf_range(0, TAU), "circle", rng.randf_range(24, 40), Vector2.ZERO)
		placed += 1

	placed = 0
	tries = 0
	while placed < 26 and tries < 900:
		tries += 1
		var p4 := Vector2(rng.randf_range(50, W - 50), rng.randf_range(50, H - 50))
		if _prop_blocked(p4, buildings, roads, ponds, spawn, extract, loots, 18.0):
			continue
		_add_prop(layout, "rubble_%d" % rng.randi_range(0, 1), p4, rng.randf_range(0.7, 1.1), rng.randf_range(0, TAU), "", 0.0, Vector2.ZERO)
		placed += 1

	for i in 8:
		var p5 := Vector2(rng.randf_range(80, W - 80), rng.randf_range(80, H - 80))
		_add_prop(layout, "dead_tree", p5, rng.randf_range(0.7, 1.05), rng.randf_range(0, TAU), "", 0.0, Vector2.ZERO)

	# 废弃车辆：优先放在广场/路障/营地周边
	var car_count := 0
	var car_tries := 0
	while car_count < 7 and car_tries < 80:
		car_tries += 1
		var plot := plot_rect(rng.randi_range(0, COLS - 1), rng.randi_range(0, ROWS - 1))
		var cp := _rand_point(rng, plot.grow(-110))
		if cp.distance_to(spawn) < 260 or cp.distance_to(extract) < 260 or _inside_any_building(cp, buildings, 70.0):
			continue
		_add_prop(layout, "car_%d" % rng.randi_range(0, 2), cp, 0.95, rng.randf_range(0, TAU), "rect", 0.0, Vector2(120, 210))
		car_count += 1

	# 建筑周边桶 / 箱
	for b in buildings:
		var br: Rect2 = b["rect"]
		if rng.randf() < 0.75:
			var p6 := br.position + Vector2(rng.randf_range(-45, br.size.x + 45), br.size.y + rng.randf_range(28, 60))
			_add_prop(layout, "barrel_%d" % rng.randi_range(0, 1), p6, 0.8, 0, "circle", 30.0, Vector2.ZERO)
		if rng.randf() < 0.6:
			var p7 := br.position + Vector2(br.size.x + rng.randf_range(28, 55), rng.randf_range(20, br.size.y - 20))
			_add_prop(layout, "crate_%d" % rng.randi_range(0, 1), p7, 0.75, rng.randf_range(0, TAU), "circle", 30.0, Vector2.ZERO)

	# 预览出生点附近清出空地，避免角色卡在树/车里（只影响开发预览）
	var pv: Vector2 = layout.get("preview_pos", Vector2.ZERO)
	var filtered: Array = []
	for p in layout["props"]:
		if str(p.get("tex", "")) == "pond" or (p["pos"] as Vector2).distance_to(pv) > 155.0:
			filtered.append(p)
	layout["props"] = filtered

static func _prop_blocked(p: Vector2, buildings: Array, roads: Array, ponds: Array, spawn: Vector2, extract: Vector2, loots: Array, margin: float) -> bool:
	if p.distance_to(spawn) < 240.0 + margin or p.distance_to(extract) < 250.0 + margin:
		return true
	for b in buildings:
		var br: Rect2 = b["rect"]
		if br.grow(45.0 + margin).has_point(p):
			return true
	for r in roads:
		var rr: Rect2 = r
		if rr.grow(20.0 + margin * 0.4).has_point(p):
			return true
	for pd in ponds:
		if p.distance_to(pd["pos"]) < float(pd["r"]) + 50.0 + margin:
			return true
	for l in loots:
		if p.distance_to(l["pos"]) < 45.0 + margin * 0.4:
			return true
	return false

static func _inside_any_building(p: Vector2, buildings: Array, margin: float) -> bool:
	for b in buildings:
		if (b["rect"] as Rect2).grow(margin).has_point(p):
			return true
	return false

static func _add_street_lights(layout: Dictionary, rng: RandomNumberGenerator) -> void:
	for c in range(1, COLS):
		for r in range(1, ROWS):
			if rng.randf() < 0.42:
				(layout["lights"] as Array).append({
					"pos": Vector2(c * PLOT_W, r * PLOT_H) + Vector2(rng.randf_range(-30, 30), rng.randf_range(-30, 30)),
					"color": Color(1.0, 0.58, 0.28), "energy": 0.9, "scale": 1.9, "flicker": true
				})

## —— 连通性自检：墙/物件碰撞/水塘按玩家半径膨胀后栅格化，BFS 验证出生→撤离→搜刮点互通 ——
static func _mark_cell_circle(blocked: Array, gw: int, gh: int, cell: float, cx: float, cy: float, r: float) -> void:
	var x0 := int(maxf(0.0, floor((cx - r) / cell)))
	var x1 := int(minf(float(gw - 1), ceil((cx + r) / cell)))
	var y0 := int(maxf(0.0, floor((cy - r) / cell)))
	var y1 := int(minf(float(gh - 1), ceil((cy + r) / cell)))
	var rr := r * r
	for yy in range(y0, y1 + 1):
		for xx in range(x0, x1 + 1):
			var dx := (float(xx) + 0.5) * cell - cx
			var dy := (float(yy) + 0.5) * cell - cy
			if dx * dx + dy * dy <= rr:
				blocked[yy * gw + xx] = 1

static func _mark_cell_rect(blocked: Array, gw: int, gh: int, cell: float, rp: Vector2, rs: Vector2, rot: float) -> void:
	var half := rs * 0.5
	var c := cos(-rot)
	var sn := sin(-rot)
	var rad := half.length() + 2.0
	var x0 := int(maxf(0.0, floor((rp.x - rad) / cell)))
	var x1 := int(minf(float(gw - 1), ceil((rp.x + rad) / cell)))
	var y0 := int(maxf(0.0, floor((rp.y - rad) / cell)))
	var y1 := int(minf(float(gh - 1), ceil((rp.y + rad) / cell)))
	for yy in range(y0, y1 + 1):
		for xx in range(x0, x1 + 1):
			var px := (float(xx) + 0.5) * cell - rp.x
			var py := (float(yy) + 0.5) * cell - rp.y
			var lx := px * c - py * sn
			var ly := px * sn + py * c
			if absf(lx) <= half.x and absf(ly) <= half.y:
				blocked[yy * gw + xx] = 1

static func _cell_near_reach(reach: Array, gw: int, gh: int, cell: float, pt: Vector2, rad := 30.0) -> bool:
	var x0 := int(maxf(0.0, floor((pt.x - rad) / cell)))
	var x1 := int(minf(float(gw - 1), ceil((pt.x + rad) / cell)))
	var y0 := int(maxf(0.0, floor((pt.y - rad) / cell)))
	var y1 := int(minf(float(gh - 1), ceil((pt.y + rad) / cell)))
	for yy in range(y0, y1 + 1):
		for xx in range(x0, x1 + 1):
			if int(reach[yy * gw + xx]) == 1:
				return true
	return false

static func connectivity_report(layout: Dictionary, inflate: float = 15.0, cell: float = 10.0) -> Dictionary:
	var gw := int(ceil(W / cell))
	var gh := int(ceil(H / cell))
	var blocked: Array = []
	blocked.resize(gw * gh)
	blocked.fill(0)

	for w in layout.get("walls", []):
		var wr: Rect2 = w
		var cpos := wr.position + wr.size * 0.5
		_mark_cell_rect(blocked, gw, gh, cell, cpos, wr.size + Vector2(inflate, inflate) * 2.0, 0.0)

	for p in layout.get("props", []):
		var pos: Vector2 = p.get("pos", Vector2.ZERO)
		var sc := float(p.get("scale", 1.0))
		var col := str(p.get("collide", ""))
		if str(p.get("tex", "")) == "pond":
			for r in [230.0, 180.0, 120.0]:
				_mark_cell_circle(blocked, gw, gh, cell, pos.x, pos.y + 10.0, r + inflate)
		elif col == "circle":
			_mark_cell_circle(blocked, gw, gh, cell, pos.x, pos.y - 4.0, float(p.get("r", 24.0)) * sc + inflate)
		elif col == "rect":
			var sz: Vector2 = p.get("size", Vector2(100, 60)) * sc
			_mark_cell_rect(blocked, gw, gh, cell, pos + Vector2(0, -sz.y * 0.5), sz + Vector2(inflate, inflate) * 2.0, float(p.get("rot", 0.0)))

	# 世界边界（按膨胀半径的行列数直接置位）
	var bx := int(ceil(inflate / cell))
	for yy in gh:
		if yy < bx or yy >= gh - bx:
			for xx in gw:
				blocked[yy * gw + xx] = 1
		else:
			for xx in bx:
				blocked[yy * gw + xx] = 1
				blocked[yy * gw + (gw - 1 - xx)] = 1

	# BFS（4 邻域），从出生点出发
	var spawn: Vector2 = layout.get("spawn", Vector2.ZERO)
	var reach: Array = []
	reach.resize(gw * gh)
	reach.fill(0)
	var start := Vector2i(clampi(int(spawn.x / cell), 0, gw - 1), clampi(int(spawn.y / cell), 0, gh - 1))
	var q: Array = []
	if int(blocked[start.y * gw + start.x]) == 0:
		reach[start.y * gw + start.x] = 1
		q.append(start)
	var head := 0
	while head < q.size():
		var cur: Vector2i = q[head]
		head += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nxt: Vector2i = cur + d
			if nxt.x < 0 or nxt.y < 0 or nxt.x >= gw or nxt.y >= gh:
				continue
			var idx := nxt.y * gw + nxt.x
			if int(blocked[idx]) == 1 or int(reach[idx]) == 1:
				continue
			reach[idx] = 1
			q.append(nxt)

	var bad: Array = []
	if not _cell_near_reach(reach, gw, gh, cell, spawn, 30.0):
		bad.append("spawn_self")
	if not _cell_near_reach(reach, gw, gh, cell, layout.get("extract", Vector2.ZERO), 112.0):
		bad.append("extract")
	for i in layout.get("loot_spots", []).size():
		var lp: Vector2 = layout["loot_spots"][i].get("pos", Vector2.ZERO)
		if not _cell_near_reach(reach, gw, gh, cell, lp, 112.0):
			bad.append("loot_%d" % i)
	return {"ok": bad.is_empty(), "blocked": bad, "free_cells": blocked.count(0)}

## 最近可达格距离（诊断用）：在 connectivity_report 内部逻辑上补一个距离查询
static func nearest_reach_dist(layout: Dictionary, pt: Vector2) -> float:
	var cell := 10.0
	var inflate := 15.0
	var gw := int(ceil(W / cell))
	var gh := int(ceil(H / cell))
	var rep := connectivity_report(layout)
	if bool(rep.ok):
		return 0.0
	# 重新构建 reach（复用一次完整计算，代价可接受）
	var blocked: Array = []
	blocked.resize(gw * gh)
	blocked.fill(0)
	for w in layout.get("walls", []):
		var wr: Rect2 = w
		_mark_cell_rect(blocked, gw, gh, cell, wr.position + wr.size * 0.5, wr.size + Vector2(inflate, inflate) * 2.0, 0.0)
	for p in layout.get("props", []):
		var pos: Vector2 = p.get("pos", Vector2.ZERO)
		var sc := float(p.get("scale", 1.0))
		var col := str(p.get("collide", ""))
		if str(p.get("tex", "")) == "pond":
			for r in [230.0, 180.0, 120.0]:
				_mark_cell_circle(blocked, gw, gh, cell, pos.x, pos.y + 10.0, r + inflate)
		elif col == "circle":
			_mark_cell_circle(blocked, gw, gh, cell, pos.x, pos.y - 4.0, float(p.get("r", 24.0)) * sc + inflate)
		elif col == "rect":
			var sz: Vector2 = p.get("size", Vector2(100, 60)) * sc
			_mark_cell_rect(blocked, gw, gh, cell, pos + Vector2(0, -sz.y * 0.5), sz + Vector2(inflate, inflate) * 2.0, float(p.get("rot", 0.0)))
	var bx := int(ceil(inflate / cell))
	for yy in gh:
		if yy < bx or yy >= gh - bx:
			for xx in gw:
				blocked[yy * gw + xx] = 1
		else:
			for xx in bx:
				blocked[yy * gw + xx] = 1
				blocked[yy * gw + (gw - 1 - xx)] = 1
	var spawn: Vector2 = layout.get("spawn", Vector2.ZERO)
	var reach: Array = []
	reach.resize(gw * gh)
	reach.fill(0)
	var start := Vector2i(clampi(int(spawn.x / cell), 0, gw - 1), clampi(int(spawn.y / cell), 0, gh - 1))
	var q: Array = []
	if int(blocked[start.y * gw + start.x]) == 0:
		reach[start.y * gw + start.x] = 1
		q.append(start)
	var head := 0
	while head < q.size():
		var cur: Vector2i = q[head]
		head += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nxt: Vector2i = cur + d
			if nxt.x < 0 or nxt.y < 0 or nxt.x >= gw or nxt.y >= gh:
				continue
			var idx := nxt.y * gw + nxt.x
			if int(blocked[idx]) == 1 or int(reach[idx]) == 1:
				continue
			reach[idx] = 1
			q.append(nxt)
	var best := 99999.0
	var rad := 500.0
	var cx := clampi(int(pt.x / cell), 0, gw - 1)
	var cy := clampi(int(pt.y / cell), 0, gh - 1)
	var rn := int(rad / cell)
	for yy in range(maxi(0, cy - rn), mini(gh - 1, cy + rn) + 1):
		for xx in range(maxi(0, cx - rn), mini(gw - 1, cx + rn) + 1):
			if int(reach[yy * gw + xx]) == 1:
				var dd := Vector2((float(xx) + 0.5) * cell, (float(yy) + 0.5) * cell).distance_to(pt)
				best = minf(best, dd)
	return best
