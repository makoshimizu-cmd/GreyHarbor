extends Node2D
## 视野锥：玩家视野为以朝向(aim)为中心的扇形，且会被墙体（layout.walls）阻挡。
## 锥内/近身丧尸正常显示；锥外或被墙挡住的丧尸隐藏，若在移动则给出方向提醒。

var raid: Node = null
const BASE_CONE_RADIUS := 640.0
var cone_radius := 640.0     # 视野距离（每帧按视野词条重算）
var cone_half_angle := 1.2217  # 扇形半角（弧度，约 70°，总视野 140°）
var near_radius := 150.0     # 近身余光：无论朝向都能看到
var hear_radius := 900.0     # 视野外“察觉动静”的最大距离
var enabled := true

var _alerts: Array = []      # [{pos, t}]
var _log_cd := 0.0
var _segs: Array = []        # 墙体线段缓存 [c0, c1, c2, c3, ...] 两两成段
var _seg_boxes: Array = []   # 每段的包围盒（与 _segs 成对），用于快速剔除
var _vis_cd := 0.0           # 丧尸显隐判定节流
var _poly: PackedVector2Array = []
var _poly_src := Vector2.ZERO
var _poly_aim := -99.0
var _poly_cd := 0.0
var _grid := {}             # 桶格 -> 线段序号列表（空间剪枝）
const GRID_CELL := 240.0

func _process(delta: float) -> void:
	if raid == null or raid.player == null or not enabled:
		return
	var player = raid.player
	# 视野词条（测距仪等）：视野距离 = 基础值 × (1 + 加成)
	cone_radius = BASE_CONE_RADIUS * (1.0 + clampf(float(player.buffs.get("vision", 0.0)), -0.5, 1.0))
	var aim: Vector2 = player.aim
	if aim == Vector2.ZERO:
		aim = Vector2.RIGHT
	if _segs.is_empty():
		_build_segs()
	_vis_cd -= delta
	if _vis_cd > 0.0:
		queue_redraw()
		return
	_vis_cd = 0.12
	_alerts.clear()
	_log_cd = maxf(0.0, _log_cd - delta)
	for z in raid.zombies:
		if not is_instance_valid(z) or z.dead:
			continue
		var to: Vector2 = z.global_position - player.global_position
		var dist := to.length()
		var in_cone := dist <= cone_radius and absf(aim.angle_to(to)) <= cone_half_angle
		var near := dist <= near_radius
		# 简化：近身余光（≤150px）直接可见，不做 LOS；锥内远距离才判墙。
		var vis: bool = near or (in_cone and (dist <= 90.0 or can_see(z.global_position)))
		z.visible = vis
		z.set_meta("vc_vis", vis)
		if not z.visible and dist <= hear_radius and z.velocity.length() > 30.0:
			_alerts.append({"pos": z.global_position, "t": raid.raid_time})
	if _log_cd <= 0.0 and not _alerts.is_empty():
		_log_cd = 6.0
		raid.hud.log("视野外传来动静……")
	queue_redraw()

## 玩家到目标点的视线是否无墙遮挡（供丧尸显隐 / 小地图共用）。
func can_see(target: Vector2) -> bool:
	if raid == null or raid.player == null:
		return true
	var a: Vector2 = raid.player.global_position
	if _segs.is_empty():
		_build_segs()
	var r := target - a
	# 桶格剪枝：只测视线包围盒覆盖桶内的线段（通常 <30 段，替代全量 166 段）
	for si in _segs_near(a, target):
		var c: Vector2 = _segs[si * 2]
		var sv: Vector2 = (_segs[si * 2 + 1] as Vector2) - c
		var denom := r.cross(sv)
		if absf(denom) < 0.0001:
			continue
		var qp: Vector2 = c - a
		var t := qp.cross(sv) / denom
		var u := qp.cross(r) / denom
		if t > 0.001 and t < 0.999 and u > 0.0 and u < 1.0:
			return false
	return true

## 从 layout.walls + 世界边界构建视线阻挡线段（两两一组）。
func _build_segs() -> void:
	_segs.clear()
	if raid == null or raid.layout == null:
		return
	var rects: Array = raid.layout.get("walls", [])
	for w in rects:
		var r: Rect2 = w
		var p0 := r.position
		var p1 := r.position + Vector2(r.size.x, 0)
		var p2 := r.position + r.size
		var p3 := r.position + Vector2(0, r.size.y)
		_segs.append_array([p0, p1, p1, p2, p2, p3, p3, p0])
		for sb in [Rect2(p0, Vector2.ZERO), Rect2(p1, Vector2.ZERO), Rect2(p2, Vector2.ZERO), Rect2(p3, Vector2.ZERO)]:
			_seg_boxes.append(sb)
	# 世界边界
	var W := MapData.W
	var H := MapData.H
	_segs.append_array([
		Vector2.ZERO, Vector2(W, 0),
		Vector2(W, 0), Vector2(W, H),
		Vector2(W, H), Vector2(0, H),
		Vector2(0, H), Vector2.ZERO,
	])
	for c in [Vector2.ZERO, Vector2(W, 0), Vector2(W, H), Vector2(0, H)]:
		_seg_boxes.append(Rect2(c, Vector2.ZERO))
	_build_grid()

## 桶格空间索引：每段只登记进其包围盒覆盖的桶
func _build_grid() -> void:
	_grid.clear()
	var gw := int(ceil(MapData.W / GRID_CELL))
	var gh := int(ceil(MapData.H / GRID_CELL))
	@warning_ignore("integer_division")
	var n := _segs.size() / 2
	for si in n:
		var c: Vector2 = _segs[si * 2]
		var d: Vector2 = _segs[si * 2 + 1]
		var x0 := clampi(int(minf(c.x, d.x) / GRID_CELL), 0, gw - 1)
		var x1 := clampi(int(maxf(c.x, d.x) / GRID_CELL), 0, gw - 1)
		var y0 := clampi(int(minf(c.y, d.y) / GRID_CELL), 0, gh - 1)
		var y1 := clampi(int(maxf(c.y, d.y) / GRID_CELL), 0, gh - 1)
		for gy in range(y0, y1 + 1):
			for gx in range(x0, x1 + 1):
				var key := Vector2i(gx, gy)
				var arr: PackedInt32Array = _grid.get(key, PackedInt32Array())
				arr.append(si)
				_grid[key] = arr

## 查询线 a-b 包围盒覆盖桶内的候选线段序号
func _segs_near(a: Vector2, b: Vector2) -> Array:
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y))
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
	var gw := int(ceil(MapData.W / GRID_CELL))
	var gh := int(ceil(MapData.H / GRID_CELL))
	var x0 := clampi(int(lo.x / GRID_CELL), 0, gw - 1)
	var x1 := clampi(int(hi.x / GRID_CELL), 0, gw - 1)
	var y0 := clampi(int(lo.y / GRID_CELL), 0, gh - 1)
	var y1 := clampi(int(hi.y / GRID_CELL), 0, gh - 1)
	var out: Array = []
	var seen := {}
	for gy in range(y0, y1 + 1):
		for gx in range(x0, x1 + 1):
			var arr: PackedInt32Array = _grid.get(Vector2i(gx, gy), PackedInt32Array())
			for si in arr:
				if not seen.has(si):
					seen[si] = true
					out.append(si)
	return out

## 射线（a + t*r）与墙段最近命中比例 t（0..1），无命中 1.0。
func _ray_hit(a: Vector2, r: Vector2) -> float:
	var best := 1.0
	var end := a + r
	for si in _segs_near(a, end):
		var c: Vector2 = _segs[si * 2]
		var sv: Vector2 = (_segs[si * 2 + 1] as Vector2) - c
		var denom := r.cross(sv)
		if absf(denom) < 0.0001:
			continue
		var qp: Vector2 = c - a
		var t := qp.cross(sv) / denom
		var u := qp.cross(r) / denom
		if t >= 0.0 and t < best and u >= 0.0 and u <= 1.0:
			best = t
	return best

func _draw() -> void:
	if raid == null or raid.player == null or not enabled:
		return
	var player = raid.player
	var aim: Vector2 = player.aim
	if aim == Vector2.ZERO:
		aim = Vector2.RIGHT
	var center: Vector2 = player.global_position
	# 视野扇形：沿锥角打射线，命中墙即截断，形成被墙遮挡的视野多边形。
	# 多边形按需重算（朝向变化 >0.02rad 或位移 >8px），平时直接复用缓存。
	if _segs.is_empty():
		_build_segs()
	_poly_cd = maxf(0.0, _poly_cd - get_process_delta_time())
	var poly_dirty := _poly.is_empty() or _poly_src.distance_to(center) > 8.0 or absf(angle_difference(_poly_aim, aim.angle())) > 0.02
	if poly_dirty and _poly_cd <= 0.0:
		_poly_cd = 0.033
		var pts_new := PackedVector2Array()
		pts_new.append(center)
		var steps := 40
		for i in steps + 1:
			var a: float = aim.angle() - cone_half_angle + (cone_half_angle * 2.0) * float(i) / float(steps)
			var dir := Vector2.RIGHT.rotated(a)
			var t := _ray_hit(center, dir * cone_radius)
			pts_new.append(center + dir * cone_radius * t)
		_poly = pts_new
		_poly_src = center
		_poly_aim = aim.angle()
	var pts := _poly
	var col := Color(1.0, 0.95, 0.6, 0.09)
	draw_colored_polygon(pts, col)
	draw_arc(center, cone_radius, aim.angle() - cone_half_angle, aim.angle() + cone_half_angle, 40, Color(1.0, 0.95, 0.6, 0.16), 2.0)
	draw_line(center, center + aim * cone_radius, Color(1.0, 0.95, 0.6, 0.14), 1.0)
	# 视野外动静提醒：朝声源方向的脉冲箭头（世界坐标，贴近玩家）。
	for a in _alerts:
		var dir: Vector2 = (a["pos"] as Vector2) - center
		var dist := dir.length()
		dir = dir / maxf(1.0, dist)
		var pulse := 0.5 + 0.5 * sin(raid.raid_time * 6.0)
		var mark_pos := center + dir * clampf(dist * 0.55, 180.0, 340.0)
		var c := Color(1.0, 0.45, 0.25, 0.35 + 0.45 * pulse)
		draw_circle(mark_pos, 6.0 + 3.0 * pulse, c)
		draw_line(mark_pos - dir * 16.0, mark_pos + dir * 16.0, c, 3.0)
		# 指向声源的小箭头
		var perp := dir.orthogonal() * 8.0
		draw_colored_polygon(PackedVector2Array([
			mark_pos + dir * 20.0,
			mark_pos - dir * 6.0 + perp,
			mark_pos - dir * 6.0 - perp,
		]), c)
