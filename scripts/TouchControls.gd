extends Control
## 移动端触屏控制层 v3：
## - 左侧大移动圈：圈内移动=行走，往任意方向拉满=冲刺（圈上画出冲刺环）
## - 右侧射击圈：圈内拖动调整方向，拉出圈持续开火；独立瞄准键切换精瞄。
## - 背包钮在快捷栏左侧（用导入的背包图标）、切枪钮在快捷栏右侧
## - 暂停钮在右上角（暂停符号图标）
## - 交互钮平时隐藏，走近可交互物（容器/撤离区）时自动弹出
## 布局按实际可见画布自适应；兼容原始触摸与模拟鼠标事件。

var raid: Node
var aim_dir := Vector2.RIGHT
var aim_active := false
var fire_active := false
var ads_enabled := false
var _look_target := Vector2.INF
var _melee_until := 0
const ACTION_BUFFER_MS := 160
const LOOK_TAP_SLOP := 24.0
var _pointers: Dictionary = {}
var _radius := 154.0
const AIM_RADIUS := 186.0
const FIRE_BUTTON_RADIUS := 78.0
var _move_c := Vector2.ZERO
var _aim_c := Vector2.ZERO
var _safe := Rect2()
var _dead := 12.0
var _sprint_held := false
const SPRINT_AT := 0.95     # 摇杆拉满阈值（归一化）

var _bag_c := Vector2.ZERO
var _gun_c := Vector2.ZERO
var _pause_c := Vector2.ZERO
var _interact_c := Vector2.ZERO
var _quick_sel := 0        # 当前选中的快捷栏槽位（1-3，0=无）
var _quick_sel_t := 0      # 选中时刻（双击判定）
var _fan: Array = []        # [{id, cb, pos}] 射击圈周围扇形圆钮
var _side_r := 42.0
var _fan_r := 54.0
var _interact_r := 54.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _notification(what: int) -> void:
	if (what == NOTIFICATION_VISIBILITY_CHANGED and not visible) \
			or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reset_input()

func reset_input() -> void:
	_pointers.clear()
	aim_active = false
	fire_active = false
	ads_enabled = false
	_look_target = Vector2.INF
	_melee_until = 0
	_quick_sel = 0
	_apply_move(Vector2.ZERO)

func take_look_target() -> Vector2:
	var target := _look_target
	_look_target = Vector2.INF
	return target

func consume_melee_press(ready: bool) -> bool:
	if not ready or _melee_until <= Time.get_ticks_msec():
		return false
	_melee_until = 0
	return true

func _layout() -> void:
	var safe := UI.safe_rect(self)
	if safe == _safe:
		return
	if _safe.has_area():
		reset_input()
	_safe = safe
	var cy := safe.end.y - 308.0
	var stick: Rect2 = raid.hud.movement_stick_in_viewport()
	_move_c = stick.get_center()
	_radius = stick.size.x * 0.5
	_aim_c = Vector2(safe.end.x - 220.0, cy)
	var quick: Rect2 = raid.hud.quick_slots_area_in_viewport() if raid != null and raid.hud != null else Rect2(safe.get_center().x - 208.0, safe.end.y - 134.0, 392.0, 92.0)
	_bag_c = Vector2(quick.position.x - 64.0, quick.get_center().y)
	_gun_c = Vector2(quick.end.x + 64.0, quick.get_center().y)
	_pause_c = Vector2(safe.end.x - 82.0, safe.position.y + 316.0)
	_interact_c = _aim_c - Vector2(272.0, 0)
	_fan = [
		{"id": "换弹", "pos": _aim_c + Vector2(-232, -164)},
		{"id": "近战", "pos": _aim_c + Vector2(-60, -252)},
		{"id": "瞄准", "pos": _aim_c + Vector2(-232, 164)},
	]
	return

func _fan_cb(id: String) -> Callable:
	match id:
		"换弹":
			return func() -> void:
				if raid.player:
					raid.player.start_reload()
		"近战":
			return func() -> void:
				_melee_until = Time.get_ticks_msec() + ACTION_BUFFER_MS
	return func() -> void:
		pass

func _hit_circle(pos: Vector2, c: Vector2, r: float) -> bool:
	return pos.distance_to(c) <= r

func _btn_at(pos: Vector2) -> String:
	for b in _fan:
		if _hit_circle(pos, b["pos"], _fan_r + 6.0):
			return str(b["id"])
	if raid != null and raid.get("interact_available") == true and _hit_circle(pos, _interact_c, _interact_r + 6.0):
		return "交互"
	if _hit_circle(pos, _bag_c, _side_r + 6.0):
		return "背包"
	if _hit_circle(pos, _gun_c, _side_r + 6.0):
		return "切枪"
	if _hit_circle(pos, _pause_c, 40.0):
		return "暂停"
	return ""

## 快捷栏三格命中（随 HUD 居中偏移）
func _quick_at(pos: Vector2) -> int:
	if raid == null or raid.hud == null:
		return 0
	for i in 3:
		if raid.hud.quick_slot_in_viewport(i).has_point(pos):
			return i + 1
	return 0

func _press(id: String) -> void:
	match id:
		"瞄准":
			ads_enabled = not ads_enabled
		"交互":
			Input.action_press("interact")
			await get_tree().create_timer(0.1).timeout
			Input.action_release("interact")
		"背包":
			if raid.inventory_ui and raid.inventory_ui.visible:
				raid.inventory_ui.close()
			elif not raid.game_over:
				raid.open_inventory()
		"切枪":
			if raid.player:
				raid.player.switch_weapon()
		"暂停":
			# Input.action_press 不产生 InputEvent，Hud 的 _unhandled_input 收不到；直接调暂停
			if raid.hud:
				raid.hud.toggle_pause()
		_:
			(_fan_cb(id) as Callable).call()

## 统一触摸与模拟鼠标事件（Godot 默认 emulate_mouse_from_touch 会把触摸转成鼠标事件）
func _classify(ev: InputEvent) -> Dictionary:
	if ev is InputEventScreenTouch:
		return {"type": "down" if ev.pressed else ("cancel" if ev.canceled else "up"), "id": ev.index, "pos": ev.position}
	if ev is InputEventScreenDrag:
		return {"type": "drag", "id": ev.index, "pos": ev.position}
	# 真机上丢弃模拟鼠标事件：真实触摸已由 _input 通道处理，
	# 否则同一根手指会产生第二（鼠标）指针，且模拟光标会干扰瞄准。
	if Game.is_touch():
		return {}
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		return {"type": "down" if ev.pressed else "up", "id": -2, "pos": ev.position}
	if ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT):
		return {"type": "drag", "id": -2, "pos": ev.position}
	return {}

func _gui_input(event: InputEvent) -> void:
	_layout()
	var e := _classify(event)
	if e.is_empty():
		return
	_handle_pointer(e)

## 真机触摸通道：ScreenTouch/Drag 不经过 GUI 派发，必须在这里接住。
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or raid == null or get_tree().paused:
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	_layout()
	var e := _classify(event)
	if e.is_empty():
		return
	_handle_pointer(e)
	get_viewport().set_input_as_handled()

func _handle_pointer(e: Dictionary) -> void:
	var id: int = e["id"]
	var pos: Vector2 = e["pos"]
	var ptr: Dictionary = _pointers.get(id, {})
	if e["type"] == "down":
		var bid := _btn_at(pos)
		if bid != "":
			_press(bid)
			queue_redraw()
			return
		# 快捷栏：点一次选定，2 秒内再点同一格 = 使用
		var qs := _quick_at(pos)
		if qs > 0:
			if _quick_sel == qs and Time.get_ticks_msec() - _quick_sel_t < 2000:
				_quick_sel = 0
				if raid.player:
					raid.player.use_quick_slot(qs)
			else:
				_quick_sel = qs
				_quick_sel_t = Time.get_ticks_msec()
			queue_redraw()
			return
		if _hit_circle(pos, _move_c, _radius):
			if not _has_pointer("move"):
				_pointers[id] = {"kind": "move", "origin": pos, "vec": Vector2.ZERO}
		elif _hit_circle(pos, _aim_c, AIM_RADIUS):
			if not aim_active:
				_pointers[id] = {"kind": "aim"}
				aim_active = true
				if raid.player:
					aim_dir = raid.player.aim
		elif not aim_active:
			_pointers[id] = {"kind": "look", "origin": pos, "moved": false}
	elif e["type"] == "drag" and ptr:
		if ptr["kind"] == "move":
			var v: Vector2 = (pos - (ptr["origin"] as Vector2)).limit_length(_radius)
			ptr["vec"] = v
			_apply_move(v / _radius)
		elif ptr["kind"] == "aim":
			var v := pos - _aim_c
			if v.length_squared() > _dead * _dead:
				aim_dir = v.normalized()
			fire_active = v.length_squared() > AIM_RADIUS * AIM_RADIUS
		elif pos.distance_squared_to(ptr["origin"]) > LOOK_TAP_SLOP * LOOK_TAP_SLOP:
			ptr["moved"] = true
	elif e["type"] in ["up", "cancel"] and ptr:
		if ptr["kind"] == "move":
			_apply_move(Vector2.ZERO)
		elif ptr["kind"] == "aim":
			aim_active = false
			fire_active = false
		elif e["type"] == "up" and not aim_active and not ptr["moved"] and raid.player:
			if pos.distance_squared_to(ptr["origin"]) <= LOOK_TAP_SLOP * LOOK_TAP_SLOP:
				_look_target = raid.player.get_canvas_transform().affine_inverse() * pos
		_pointers.erase(id)
	queue_redraw()

func _has_pointer(kind: String) -> bool:
	for ptr in _pointers.values():
		if ptr["kind"] == kind:
			return true
	return false

func _apply_move(n: Vector2) -> void:
	for a in ["move_left", "move_right", "move_up", "move_down"]:
		Input.action_release(a)
	if n.x < -0.2:
		Input.action_press("move_left", minf(1.0, -n.x))
	elif n.x > 0.2:
		Input.action_press("move_right", minf(1.0, n.x))
	if n.y < -0.2:
		Input.action_press("move_up", minf(1.0, -n.y))
	elif n.y > 0.2:
		Input.action_press("move_down", minf(1.0, n.y))
	# 拉满 = 冲刺：阈值判定在此统一处理（松开/缩回圈内自动取消）
	var full := n.length() >= SPRINT_AT
	if full != _sprint_held:
		_sprint_held = full
	if _sprint_held:
		Input.action_press("sprint")
	else:
		Input.action_release("sprint")

var _redraw_t := 0.0

func _process(delta: float) -> void:
	_layout()
	var ui_open: bool = get_tree().paused or raid.game_over or (raid.inventory_ui != null and raid.inventory_ui.visible)
	if visible == ui_open:
		visible = not ui_open
	if _quick_sel > 0 and Time.get_ticks_msec() - _quick_sel_t >= 2000:
		_quick_sel = 0
	_redraw_t -= delta
	if _redraw_t <= 0.0:
		_redraw_t = 0.033
		queue_redraw()

func _exit_tree() -> void:
	for a in ["move_left", "move_right", "move_up", "move_down", "sprint"]:
		Input.action_release(a)

func _draw() -> void:
	_layout()
	var lc := _move_c
	var rc := _aim_c
	var move_active := false
	var move_vec := Vector2.ZERO
	for id in _pointers:
		var ptr: Dictionary = _pointers[id]
		if ptr["kind"] == "move":
			move_active = true
			move_vec = ptr["vec"]
	# —— 移动圈（加大）：外圈 = 冲刺边界，内圈虚线示意行走区 ——
	draw_circle(lc, _radius, Color(0.9, 0.85, 0.7, 0.22 if move_active else 0.10))
	draw_arc(lc, _radius, 0, TAU, 48, Color(0.9, 0.8, 0.55, 0.55), 2.0)
	draw_arc(lc, _radius * SPRINT_AT, 0, TAU, 48, Color(1.0, 0.62, 0.22, 0.30 if _sprint_held else 0.16), 1.5)
	draw_circle(lc, 46.0, Color(0.95, 0.9, 0.75, 0.5))
	if move_active:
		var sprinting: bool = move_vec.length() >= _radius * SPRINT_AT
		draw_circle(lc + move_vec, 38.0, Color(1.0, 0.66, 0.25, 0.65) if sprinting else Color(1, 1, 1, 0.55))
	# —— 射击圈 ——
	draw_circle(rc, AIM_RADIUS, Color(1.0, 0.5, 0.3, 0.30 if fire_active else 0.12))
	draw_arc(rc, AIM_RADIUS, 0, TAU, 48, UI.AMBER if fire_active else Color(1.0, 0.55, 0.3, 0.55), 2.0)
	draw_circle(rc, FIRE_BUTTON_RADIUS, Color(0.58, 0.26, 0.13, 0.82) if fire_active else Color(0.22, 0.09, 0.05, 0.82))
	draw_string(UI.font("body"), rc + Vector2(-64, 11), "开火中" if fire_active else "开火", HORIZONTAL_ALIGNMENT_CENTER, 128, UI.fs_draw(28), UI.INK)
	draw_string(UI.font("body"), rc + Vector2(-130, 122), "松手停火" if fire_active else "圈内瞄准 · 拖出开火", HORIZONTAL_ALIGNMENT_CENTER, 260, UI.fs_draw(16), UI.INK)
	if aim_active:
		draw_line(rc, rc + aim_dir * AIM_RADIUS, Color(1, 0.6, 0.3, 0.85), 6.0)
	# —— 快捷栏选中高亮（点选待使用的槽位） ——
	if _quick_sel > 0 and raid.hud != null:
		var qrect: Rect2 = raid.hud.quick_slot_in_viewport(_quick_sel - 1)
		var qpulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
		draw_rect(qrect, Color(1.0, 0.66, 0.22, 0.12 + 0.10 * qpulse))
		draw_rect(qrect, Color(1.0, 0.66, 0.22, 0.85), false, 2.5)
	# —— 扇形圆钮 ——
	for b in _fan:
		var p: Vector2 = b["pos"]
		var ads_button_on: bool = b["id"] == "瞄准" and ads_enabled
		draw_circle(p, _fan_r, Color(0.36, 0.26, 0.1, 0.9) if ads_button_on else Color(0.08, 0.09, 0.085, 0.78))
		draw_arc(p, _fan_r, 0, TAU, 32, UI.AMBER if ads_button_on else Color(0.62, 0.56, 0.4, 0.95), 2.0)
		draw_string(UI.font("body"), p + Vector2(-45, 8), str(b["id"]), HORIZONTAL_ALIGNMENT_CENTER, 90, UI.fs_draw(22), UI.INK)
	# —— 交互钮：靠近可交互物时自动弹出（脉冲提醒） ——
	if raid != null and raid.get("interact_available") == true:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
		draw_circle(_interact_c, _interact_r + 5.0 * pulse, Color(1.0, 0.66, 0.22, 0.20 + 0.15 * pulse))
		draw_circle(_interact_c, _interact_r, Color(0.36, 0.26, 0.1, 0.9))
		draw_arc(_interact_c, _interact_r, 0, TAU, 36, Color(1.0, 0.7, 0.25, 0.95), 2.5)
		draw_string(UI.font("body"), _interact_c + Vector2(-40, -6), "交互", HORIZONTAL_ALIGNMENT_CENTER, 80, UI.fs_draw(18), UI.INK)
		draw_string(UI.font("body"), _interact_c + Vector2(-40, 18), "打开 / 拾取", HORIZONTAL_ALIGNMENT_CENTER, 80, UI.fs_draw(11), UI.AMBER)
	# —— 背包（快捷栏左，图标） ——
	draw_circle(_bag_c, _side_r, Color(0.08, 0.09, 0.085, 0.78))
	draw_arc(_bag_c, _side_r, 0, TAU, 32, Color(0.62, 0.56, 0.4, 0.95), 2.0)
	var bag_tex := UI.tex("res://assets/art/icons/touch_bag.png")
	if bag_tex:
		var iw := float(bag_tex.get_width())
		var ih := float(bag_tex.get_height())
		var k := minf(44.0 / iw, 44.0 / ih)
		draw_set_transform(_bag_c, 0.0, Vector2.ONE)
		draw_texture_rect(bag_tex, Rect2(-Vector2(iw, ih) * k * 0.5, Vector2(iw, ih) * k), false, Color(1, 1, 1, 0.95))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)   # 复位，否则后续绘制整体偏移
	else:
		draw_string(UI.font("body"), _bag_c + Vector2(-40, 7), "背包", HORIZONTAL_ALIGNMENT_CENTER, 80, UI.fs_draw(15), UI.INK)
	# —— 切枪（快捷栏右） ——
	draw_circle(_gun_c, _side_r, Color(0.08, 0.09, 0.085, 0.78))
	draw_arc(_gun_c, _side_r, 0, TAU, 32, Color(0.62, 0.56, 0.4, 0.95), 2.0)
	draw_string(UI.font("body"), _gun_c + Vector2(-40, 7), "切枪", HORIZONTAL_ALIGNMENT_CENTER, 80, UI.fs_draw(16), UI.INK)
	# —— 暂停（右上角，暂停符号图标） ——
	draw_circle(_pause_c, 36.0, Color(0.08, 0.09, 0.085, 0.78))
	draw_arc(_pause_c, 36.0, 0, TAU, 32, Color(0.62, 0.56, 0.4, 0.95), 2.0)
	var pause_tex := UI.tex("res://assets/art/icons/touch_pause.png")
	if pause_tex:
		var pw := float(pause_tex.get_width())
		var ph := float(pause_tex.get_height())
		var pk := minf(40.0 / pw, 40.0 / ph)
		draw_texture_rect(pause_tex, Rect2(_pause_c - Vector2(pw, ph) * pk * 0.5, Vector2(pw, ph) * pk), false, Color(1, 1, 1, 0.95))
	else:
		# 兜底：程序绘制 ‖
		draw_rect(Rect2(_pause_c + Vector2(-10, -13), Vector2(7, 26)), UI.INK)
		draw_rect(Rect2(_pause_c + Vector2(3, -13), Vector2(7, 26)), UI.INK)
