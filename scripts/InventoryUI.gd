extends Control
## 三栏格子界面：
## 左 = 自己的背包；中 = 武器1/武器2(近战)/护甲/快捷物品/4x3配件槽；右 = 容器、地面或仓库。
## 多格物品按遮罩画连续轮廓，不在内部画线。

const PANEL := Rect2(40, 100, 1840, 880)
const L_ORIGIN := Vector2(80, 300)
const L_CELL := 56.0
const R_ORIGIN := Vector2(1180, 300)
const R_CELL := 50.0
const A_ORIGIN := Vector2(570, 668)
const A_CELL := 52.0
# 装备格：无限大（不限占格）但只能装一件指定种类的装备；双击/右键卸下。
const SLOT_W1 := Rect2(570, 296, 280, 112)
const SLOT_W2 := Rect2(862, 296, 280, 112)
const SLOT_ARMOR := Rect2(570, 420, 280, 112)
const SLOT_MELEE := Rect2(862, 420, 280, 112)
const SLOT_QUICK := Rect2(570, 548, 540, 72)
const SORT_RECT := Rect2(570, 252, 190, 32)
const ROTATE_RECT := Rect2(772, 235, 176, 50)
const CLOSE_RECT := Rect2(1814, 112, 44, 44)
const TAKE_ALL_RECT := Rect2(1460, 238, 220, 50)
const TRAINING_SKIP_RECT := Rect2(1620, 184, 208, 52)
const A_COLS := 4
const A_ROWS := 3

var raid: Node
var camp_mode := false
var camp_node: Node

var model: InventoryModel
var right_model: InventoryModel
var attach_model: InventoryModel
var right_kind := "loot"       # loot / ground / stash
var right_title := "杂物"
var right_node: Node = null
var right_items: Array = []    # 右侧来源数组；loot/stash 是直接引用
var right_unplaced: Array = [] # 格子放不下的溢出物品，关闭时仍写回来源
var _overflow_search_left := 0.0
var bag_unplaced: Array = []   # 营地背包溢出（旧存档保护）
var attach_unplaced: Array = []
var _stash_page: int = 0      # 营地仓库当前页（0-2）
var _stash_pages: Array = []  # 3 页仓库模型 # 配件槽放不下时保留，避免撤离后遗失

var drag_model: InventoryModel = null
var drag_kind := ""
var drag_index := -1
var drag_slot := ""
var drag_item: Dictionary = {}
var drag_rot := 0
var drag_offset := Vector2.ZERO
var hover_model: InventoryModel = null
var hover_index := -1
var hover_equip := ""

var _msg := ""
var _msg_t := 0.0
var _touch_pos := Vector2.ZERO   # 触屏指针位置
var _touch_active := false
var _touch_index := -1
var _touch_start := Vector2.ZERO
var _touch_selection := Vector2(-1.0, -1.0)
var _t := 0.0
var force_tip := ""

func _ready() -> void:
	UI.fit_menu(self)
	get_viewport().size_changed.connect(_fit_menu)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

func _fit_menu() -> void:
	UI.fit_menu(self)
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_reset_drag_state()

func open_raid(p_model: InventoryModel, p_right: InventoryModel, p_kind: String, p_title: String,
		p_node: Node = null, p_attach: InventoryModel = null, p_right_items: Array = []) -> void:
	camp_mode = false
	camp_node = null
	force_tip = ""
	model = p_model
	right_model = p_right
	attach_model = p_attach
	right_kind = p_kind
	right_title = p_title
	right_node = p_node
	right_items = p_right_items
	right_unplaced = _missing_ids(right_items, p_right)
	_overflow_search_left = 0.0
	if right_kind == "loot" and raid != null:
		for id in right_unplaced:
			_overflow_search_left += raid._reveal_delay(str(id))
	bag_unplaced = []
	attach_unplaced = []
	_reset_drag_state()
	_msg = ""
	_msg_t = 0.0
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_start_next_reveal()
	queue_redraw()
func open_camp(p_bag: InventoryModel, _p_stash: InventoryModel) -> void:
	camp_mode = true
	force_tip = ""
	model = p_bag
	right_kind = "stash"
	# 三页仓库按存档布局还原（页码/坐标/旋转/堆叠数），旧档无布局自动摆放回退
	# 此前无视 stash_layout 直接按物品列表从第一页装填，手工摆位每次重开都被抹掉
	var sb: Dictionary = Game.build_stash_pages()
	_stash_pages = sb["pages"]
	var stash_overflow: Array = sb["overflow"]
	_stash_page = 0
	right_model = _stash_pages[0]
	right_kind = "stash"
	right_title = "仓库"
	right_node = null
	right_items = Game.stash
	# 3 页已容纳全部条目；right_unplaced 只收真正放不下的溢出。
	# 之前基于单页布局模型（p_stash 96 格装不下全部）计算 missing，
	# 溢出条目被切页写回重复追加——每次切页 +N 的元凶。
	right_unplaced = stash_overflow
	bag_unplaced = _missing_ids(Game.backpack, p_bag)
	attach_model = InventoryModel.new(A_COLS, A_ROWS)
	attach_unplaced = []
	Game.load_layout_into(attach_model, Game.attachments, Game.attachment_layout)
	var attach_placed := {}
	for it in attach_model.items:
		var pid := str(it.get("id", ""))
		attach_placed[pid] = int(attach_placed.get(pid, 0)) + 1
	for raw in Game.attachments:
		var aid := str(raw.get("id", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
		if int(attach_placed.get(aid, 0)) > 0:
			attach_placed[aid] = int(attach_placed[aid]) - 1
		elif aid != "":
			attach_unplaced.append(aid)
	_retry_attach_unplaced()
	_reset_drag_state()
	_msg = ""
	_msg_t = 0.0
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	queue_redraw()

func _reset_drag_state() -> void:
	_touch_index = -1
	_touch_active = false
	_touch_selection = Vector2(-1.0, -1.0)
	drag_model = null
	drag_kind = ""
	drag_index = -1
	drag_slot = ""
	drag_item = {}
	drag_rot = 0
	drag_offset = Vector2.ZERO
	hover_model = null
	hover_index = -1
	hover_equip = ""

func close() -> void:
	if not visible:
		return
	if raid and raid.training_mode and not raid.can_close_training_inventory():
		_msg = "请先装备枪、近战武器和护甲。也可点「跳过教程」。"
		_msg_t = 2.5
		return
	_sync_right()
	if camp_mode:
		if Game.is_touch():
			Input.emulate_mouse_from_touch = true
		var bag_ids := _ids(model)
		bag_ids.append_array(bag_unplaced)
		Game.backpack = bag_ids
		Game.stash = _right_all_ids()
		Game.attachments = _ids(attach_model)
		Game.attachments.append_array(attach_unplaced)
		_sync_camp_layouts()
		Game.save_game()
		if camp_node and camp_node.has_method("_rebuild_now"):
			camp_node.call_deferred("_rebuild_now")
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		if raid:
			raid.close_inventory()
	visible = false
	_reset_drag_state()

func _retry_attach_unplaced() -> void:
	if attach_model == null or attach_unplaced.is_empty():
		return
	var retry: Array = attach_unplaced.duplicate()
	attach_unplaced.clear()
	attach_model.auto_sort()
	for id in retry:
		if not attach_model.auto_place(str(id)):
			attach_unplaced.append(str(id))

func _sync_camp_layouts() -> void:
	Game.backpack_layout = Game.layout_of(model)
	if camp_mode and right_kind == "stash" and not _stash_pages.is_empty():
		var lay: Array = []
		for pi in _stash_pages.size():
			lay.append_array(Game.layout_of(_stash_pages[pi], pi))   # 写回带页码：重开/重启不再抹掉手工摆位
		Game.stash_layout = lay
	else:
		Game.stash_layout = Game.layout_of(right_model)
	Game.attachment_layout = Game.layout_of(attach_model)

func _ids(m: InventoryModel) -> Array:
	var out: Array = []
	if m == null:
		return out
	for it in m.items:
		var id := str(it.get("id", ""))
		for _i in range(m.count_of(it)):
			out.append(id)
	return out

func _missing_ids(source: Array, placed: InventoryModel) -> Array:
	var pool: Dictionary = {}
	for it in placed.items:
		var id := str(it.get("id", ""))
		pool[id] = int(pool.get(id, 0)) + placed.count_of(it)
	var out: Array = []
	for raw in source:
		var id := str(raw)
		if int(pool.get(id, 0)) > 0:
			pool[id] = int(pool[id]) - 1
		else:
			out.append(id)
	return out

func _right_all_ids() -> Array:
	# 仓库分页：按页序合并所有物品
	if camp_mode and right_kind == "stash" and not _stash_pages.is_empty():
		# 必须按堆叠数量展开：一格 count=3 的绷带是 3 件，只记 1 条会在同步时吞件。
		var all_ids: Array = []
		for pm in _stash_pages:
			for it in pm.items:
				for _i in range(pm.count_of(it)):
					all_ids.append(str(it.get("id", "")))
		all_ids.append_array(right_unplaced)
		return all_ids
	var ids := _ids(right_model)
	ids.append_array(right_unplaced)
	return ids

func _sync_right() -> void:
	if right_model == null:
		return
	var ids := _right_all_ids()
	if right_kind == "loot" and right_node and is_instance_valid(right_node):
		right_node.items = ids
		if right_node.has_method("refresh_after_take"):
			right_node.refresh_after_take()
	elif right_kind == "stash" or camp_mode:
		Game.stash = ids
		_sync_camp_layouts()
		Game.save_game()

var _redraw_t := 0.0

func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	_msg_t = maxf(0.0, _msg_t - delta)
	if _msg_t <= 0.0:
		_msg = ""
	if right_model:
		var revealed := false
		for it in right_model.items:
			if not bool(it.get("hidden", false)):
				continue
			var rt := float(it.get("reveal_t", -1.0))
			if rt < 0.0:
				continue
			var left := maxf(0.0, rt - delta)
			it["reveal_t"] = left
			if left <= 0.0:
				it["hidden"] = false
				it.erase("reveal_t")
				revealed = true
				break
		if revealed:
			_start_next_reveal()
		if _overflow_search_left > 0.0 and _unrevealed_stacks() == 0:
			_overflow_search_left = maxf(0.0, _overflow_search_left - delta)
	_redraw_t -= delta
	if _redraw_t <= 0.0:
		_redraw_t = 0.033
		queue_redraw()

func _start_next_reveal() -> void:
	if right_model == null:
		return
	# 一次只启动一件；已有一件在倒计时时不启动下一件。
	for it in right_model.items:
		if bool(it.get("hidden", false)) and float(it.get("reveal_t", -1.0)) >= 0.0:
			return
	for it in right_model.items:
		if bool(it.get("hidden", false)):
			it["reveal_t"] = maxf(0.1, float(it.get("reveal_delay", 0.85)))
			return

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if Game.is_touch():
			_touch_event(event)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB or event.keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_R and drag_index >= 0:
			drag_rot = (drag_rot + 1) % 4
			Sfx.ui("rotate")
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_DELETE and drag_index < 0:
			var hi := _item_at(model, L_ORIGIN, L_CELL, _pointer_pos())
			if hi >= 0:
				_discard_bag(hi)
				get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	if not visible or model == null or (Game.is_touch() and event.device == InputEvent.DEVICE_ID_EMULATION):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_gui_press(event.position, event.double_click)
			accept_event()
		else:
			_gui_release(event.position)
			accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_handle_right_click(event.position)
		accept_event()

## 指针位置：触屏用手指位置，桌面用鼠标
func _pointer_pos() -> Vector2:
	if Game.is_touch() and _touch_active:
		return _touch_pos
	return get_local_mouse_position()

func _touch_event(event: InputEvent) -> void:
	var local_pos: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
	if event is InputEventScreenTouch:
		if event.pressed:
			if ROTATE_RECT.has_point(local_pos):
				_rotate_touch_item()
				return
			if _touch_index >= 0:
				return
			_touch_index = event.index
			_touch_active = true
			_touch_start = local_pos
			_touch_pos = local_pos
			_gui_press(_touch_pos, false)
		elif event.index == _touch_index:
			_touch_index = -1
			_touch_active = false
			_touch_selection = Vector2(-1.0, -1.0)
			if event.canceled:
				_reset_drag()
			elif local_pos.distance_squared_to(_touch_start) < 100.0:
				_touch_selection = local_pos if drag_index >= 0 else Vector2(-1.0, -1.0)
				_reset_drag()
			else:
				_gui_release(local_pos)
	elif event.index == _touch_index:
		_touch_pos = local_pos
	queue_redraw()

func _rotate_touch_item() -> void:
	if drag_index >= 0:
		drag_rot = (drag_rot + 1) % 4
		Sfx.ui("rotate")
		queue_redraw()
		return
	var target := model
	var idx := _item_at(target, L_ORIGIN, L_CELL, _touch_selection)
	if idx < 0:
		target = attach_model
		idx = _item_at(target, A_ORIGIN, A_CELL, _touch_selection)
	if idx < 0:
		target = right_model
		idx = _item_at(target, R_ORIGIN, R_CELL, _touch_selection)
	if idx < 0 or bool(target.items[idx].get("hidden", false)):
		_msg = "先点选要旋转的物品。"
		_msg_t = 1.5
		return
	var it: Dictionary = target.items[idx]
	if target.move(idx, int(it["x"]), int(it["y"]), (int(it["rot"]) + 1) % 4):
		if camp_mode:
			_sync_camp_layouts()
			Game.save_game()
		Sfx.ui("rotate")
	else:
		_msg = "这里转不过来。"
		_msg_t = 1.5
	_touch_selection = Vector2(-1.0, -1.0)
	queue_redraw()

## 鼠标/触摸共用的按下逻辑
func _gui_press(pos: Vector2, is_double: bool) -> void:
	if raid and raid.training_mode and TRAINING_SKIP_RECT.has_point(pos):
		raid.return_to_camp()
		return
	if CLOSE_RECT.has_point(pos):
		close()
		return
	if _can_show_take_all() and TAKE_ALL_RECT.has_point(pos):
		if _take_all_ready():
			_take_all()
		return
	if camp_mode and right_kind == "stash":
		for pi in 3:
			if Rect2(1150 + pi * 130, 900, 118, 34).has_point(pos):
				_switch_stash_page(pi)
				return
	if SORT_RECT.has_point(pos):
		_sort_all()
		return
	var qslot := _quick_slot_at(pos)
	if qslot > 0 and drag_index < 0:
		_cycle_quick(qslot)
		return
	if is_double:
		_handle_double_click(pos)
		return
	_start_drag(pos)

## 鼠标/触摸共用的抬起逻辑
func _gui_release(pos: Vector2) -> void:
	_finish_drag(pos)

func _switch_stash_page(pi: int) -> void:
	_sync_right()   # 当前页写回 Game.stash
	_stash_page = pi
	right_model = _stash_pages[pi]
	Sfx.ui("click")
	queue_redraw()

func _handle_double_click(pos: Vector2) -> void:
	var es := _equip_slot_at(pos)
	if es != "" and es != "quick":
		_unequip_equip_cell(es)
		return
	var bi := _item_at(model, L_ORIGIN, L_CELL, pos)
	if bi >= 0:
		_use_bag_item(bi)
		return
	var ri := _item_at(right_model, R_ORIGIN, R_CELL, pos)
	if ri >= 0:
		_take_right(ri)

func _handle_right_click(pos: Vector2) -> void:
	if drag_index >= 0:
		drag_index = -1
		drag_model = null
		return
	var es := _equip_slot_at(pos)
	if es != "" and es != "quick":
		_unequip_equip_cell(es)
		return
	var qslot := _quick_slot_at(pos)
	if qslot > 0:
		_clear_quick(qslot)
		return
	var bi := _item_at(model, L_ORIGIN, L_CELL, pos)
	if bi >= 0:
		_discard_bag(bi)
		return
	var ri := _item_at(right_model, R_ORIGIN, R_CELL, pos)
	if ri >= 0:
		_take_right(ri)
		return
	var ai := _item_at(attach_model, A_ORIGIN, A_CELL, pos)
	if ai >= 0:
		_move_attach_to_bag(ai)

func _start_drag(pos: Vector2) -> void:
	var bi := _item_at(model, L_ORIGIN, L_CELL, pos)
	if bi >= 0:
		_begin_drag(model, "bag", bi, pos, L_ORIGIN)
		return
	var ri := _item_at(right_model, R_ORIGIN, R_CELL, pos)
	if ri >= 0:
		_begin_drag(right_model, "right", ri, pos, R_ORIGIN)
		return
	var ai := _item_at(attach_model, A_ORIGIN, A_CELL, pos)
	if ai >= 0:
		_begin_drag(attach_model, "attach", ai, pos, A_ORIGIN)
		return
	if camp_mode or raid == null or raid.player == null:
		return
	var eq := _equip_slot_at(pos)
	if eq in ["weapon", "secondary", "armor", "melee"]:
		_begin_equip_drag(eq, pos)

func _equip_data(slot: String) -> Dictionary:
	if raid == null or raid.player == null:
		return {}
	match slot:
		"weapon": return raid.player.weapon
		"secondary": return raid.player.secondary_weapon
		"armor": return raid.player.armor_item
		"melee": return raid.player.melee_weapon
	return {}

func _begin_equip_drag(slot: String, _pos: Vector2) -> void:
	var d := _equip_data(slot)
	if d.is_empty():
		return
	if str(d.get("id", "")) == "":
		_msg = "应急装备仅限当局使用，可直接换装。"
		_msg_t = 2.0
		return
	drag_model = null
	drag_kind = "equip"
	drag_slot = slot
	drag_index = -1
	drag_item = d.duplicate(true)
	drag_rot = 0
	drag_offset = Vector2(28, 28)
	Sfx.ui("grab")

func _begin_drag(m: InventoryModel, kind: String, idx: int, pos: Vector2, origin: Vector2) -> void:
	drag_model = m
	drag_kind = kind
	drag_index = idx
	drag_item = m.items[idx].duplicate(true)
	drag_rot = int(drag_item.get("rot", 0))
	var cell := L_CELL if kind == "bag" else (R_CELL if kind == "right" else A_CELL)
	var o := origin + Vector2(int(drag_item.get("x", 0)), int(drag_item.get("y", 0))) * cell
	drag_offset = pos - o
	Sfx.ui("grab")

func _finish_drag(pos: Vector2) -> void:
	if drag_kind == "equip":
		_finish_equip_drag(pos)
		return
	if drag_index < 0 or drag_model == null:
		return
	if not PANEL.has_point(pos):
		if drag_kind == "bag":
			_discard_bag(drag_index)
		elif camp_mode and drag_kind != "bag":
			# 营地内没有“地面”，拖出面板视为取消。
			_msg = "已取消。"
			_msg_t = 1.2
		_reset_drag()
		return

	var quick := _quick_slot_at(pos)
	if quick > 0:
		_assign_quick(quick)
		_reset_drag()
		return
	var eq := _equip_slot_at(pos)
	if eq != "":
		_drop_to_equip(eq)
		_reset_drag()
		return
	if _in_rect(A_ORIGIN, A_COLS, A_ROWS, A_CELL, pos, 14.0):
		_drop_to_attach(_cell_at(A_ORIGIN, A_CELL, pos - drag_offset))
		_reset_drag()
		return
	if _in_rect(L_ORIGIN, model.cols, model.rows, L_CELL, pos, 14.0):
		_drop_to_bag(_cell_at(L_ORIGIN, L_CELL, pos - drag_offset))
		_reset_drag()
		return
	if _in_rect(R_ORIGIN, right_model.cols, right_model.rows, R_CELL, pos, 14.0):
		_drop_to_right(_cell_at(R_ORIGIN, R_CELL, pos - drag_offset))
		_reset_drag()
		return
	_msg = "放到背包、右侧格子或装备槽里。"
	_msg_t = 1.6
	_reset_drag()

func _finish_equip_drag(pos: Vector2) -> void:
	if not PANEL.has_point(pos):
		_reset_drag()
		return
	if _quick_slot_at(pos) > 0:
		_msg = "武器/护甲不能放进快捷栏。"
		_msg_t = 1.4
		_reset_drag()
		return
	if _equip_slot_at(pos) != "":
		_reset_drag()
		return
	if _in_rect(L_ORIGIN, model.cols, model.rows, L_CELL, pos, 14.0):
		_drop_equip_to_bag(_cell_at(L_ORIGIN, L_CELL, pos - drag_offset))
		_reset_drag()
		return
	if _in_rect(R_ORIGIN, right_model.cols, right_model.rows, R_CELL, pos, 14.0):
		_drop_equip_to_right(_cell_at(R_ORIGIN, R_CELL, pos - drag_offset))
		_reset_drag()
		return
	_msg = "把装备拖到背包或右侧格子；拖回装备槽取消。"
	_msg_t = 1.6
	_reset_drag()

func _drop_equip_to_bag(cell: Vector2i) -> void:
	var id := str(drag_item.get("id", ""))
	var target := _resolve_drop_cell(model, id, cell, 0)
	if target.x < -50:
		_msg = "背包没有空位放下这件装备。"
		_msg_t = 1.5
		Sfx.ui("error")
		return
	var old: Dictionary = raid.player.unequip_slot(drag_slot)
	if old.is_empty():
		_msg = "当前槽位不能空出；主武器需要先装备武器 2。"
		_msg_t = 1.8
		Sfx.ui("error")
		return
	if not model.place(str(old.get("id", "")), target.x, target.y, 0):
		_msg = "背包放置失败。"
		_msg_t = 1.4
		Sfx.ui("error")
		return
	_after_bag_change()
	_msg = "已放回背包：%s" % str(old.get("name", old.get("id", "")))
	_msg_t = 1.5
	Sfx.ui("place")

func _drop_equip_to_right(cell: Vector2i) -> void:
	var id := str(drag_item.get("id", ""))
	var target := _resolve_drop_cell(right_model, id, cell, 0)
	if target.x < -50:
		_msg = "右侧没有空位放下这件装备。"
		_msg_t = 1.5
		Sfx.ui("error")
		return
	var old: Dictionary = raid.player.unequip_slot(drag_slot)
	if old.is_empty():
		_msg = "当前槽位不能空出；主武器需要先装备武器 2。"
		_msg_t = 1.8
		Sfx.ui("error")
		return
	var oid := str(old.get("id", ""))
	if not right_model.place(oid, target.x, target.y, 0):
		_msg = "右侧放置失败。"
		_msg_t = 1.4
		Sfx.ui("error")
		return
	_add_right_source(oid)
	_after_bag_change()
	_msg = "已放入右侧：%s" % str(old.get("name", oid))
	_msg_t = 1.5
	Sfx.ui("place")

func _quick_slot_at(pos: Vector2) -> int:
	if not SLOT_QUICK.has_point(pos):
		return 0
	var rel := (pos.x - SLOT_QUICK.position.x) / 178.0
	return clampi(int(rel), 0, 2) + 1

func _set_quick_slot(slot: int, id: String) -> bool:
	if raid != null:
		return raid.assign_quick(slot, id)
	return Game.assign_quick(slot, id)

func _assign_quick(slot: int) -> void:
	# 只允许背包来源：绑定期外物品（容器/仓库/配件槽）撤离后会“丢失”绑定
	if drag_kind != "bag" or drag_model != model:
		_msg = "快捷栏只能放背包里的物品。"
		_msg_t = 1.7
		Sfx.ui("error")
		return
	var id := str(drag_item.get("id", ""))
	if not _set_quick_slot(slot, id):
		_msg = "快捷栏只能放医疗、药剂或投掷物。"
		_msg_t = 1.9
		Sfx.ui("error")
		return
	_msg = "快捷栏 %d 已分配：%s" % [slot, str(Game.item(id).get("name", id))]
	_msg_t = 1.7
	Sfx.ui("place")
	if raid and raid.hud:
		raid.hud.refresh_weapon()

func _cycle_quick(slot: int) -> void:
	var ids: Array = []
	# 只在背包里选：绑定期外物品（容器/仓库）撤离后会“丢失”绑定
	for m in [model]:
		if m == null:
			continue
		for it in m.items:
			if bool(it.get("hidden", false)):
				continue
			var id := str(it.get("id", ""))
			if id == "" or ids.has(id):
				continue
			if ["med", "stim", "explosive", "consumable"].has(str(Game.item(id).get("type", ""))):
				ids.append(id)
	if ids.is_empty():
		_msg = "背包和右侧没有可放入快捷栏的消耗品。"
		_msg_t = 1.7
		Sfx.ui("error")
		return
	var cur: String = raid.quick_slot_id(slot) if raid != null else Game.quick_slot_id(slot)
	var idx := ids.find(cur)
	var next := str(ids[(idx + 1) % ids.size()])
	_set_quick_slot(slot, next)
	var hint := "点按切换" if Game.is_touch() else "点击切换 / 右键清空"
	_msg = "快捷 %d：%s（%s）" % [slot, str(Game.item(next).get("name", next)), hint]
	_msg_t = 2.0
	Sfx.ui("place")
	if raid and raid.hud:
		raid.hud.refresh_weapon()
	queue_redraw()

func _clear_quick(slot: int) -> void:
	_set_quick_slot(slot, "")
	_msg = "快捷 %d 已清空。" % slot
	_msg_t = 1.5
	Sfx.ui("click")
	if raid and raid.hud:
		raid.hud.refresh_weapon()
	queue_redraw()

func _sort_all() -> void:
	var ok := model.auto_sort()
	if right_model:
		ok = right_model.auto_sort() and ok
	if attach_model:
		ok = attach_model.auto_sort() and ok
		_retry_attach_unplaced()
	if camp_mode:
		var bag_ids := _ids(model)
		bag_ids.append_array(bag_unplaced)
		Game.backpack = bag_ids
		Game.stash = _right_all_ids()
		Game.attachments = _ids(attach_model)
		Game.attachments.append_array(attach_unplaced)
		_sync_camp_layouts()
		Game.save_game()
	_after_bag_change()
	if ok:
		_msg = "已自动整理背包、右侧与配件槽。"
		_msg_t = 1.5
		Sfx.ui("place")
	else:
		_msg = "部分区域空间不足：失败区域已恢复，其余区域已整理。"
		_msg_t = 1.8
		Sfx.ui("error")
	queue_redraw()

func _reset_drag() -> void:
	drag_model = null
	drag_kind = ""
	drag_index = -1
	drag_slot = ""
	drag_item = {}
	queue_redraw()

func _drop_to_bag(cell: Vector2i) -> void:
	var id := str(drag_item.get("id", ""))
	var target := _resolve_drop_cell(model, id, cell, drag_rot, drag_index if drag_kind == "bag" else -1)
	if drag_kind == "bag":
		if target.x < -50:
			_msg = "背包附近没有能放下的位置。"
			_msg_t = 1.4
			Sfx.ui("error")
			return
		if model.move(drag_index, target.x, target.y, drag_rot):
			Sfx.ui("place")
		else:
			_msg = "这里放不下。"
			_msg_t = 1.3
		return
	var src := drag_model
	var old: Dictionary = src.items[drag_index].duplicate(true)
	var cnt: int = src.count_of(old)
	# 右侧（仓库/容器）拖入：堆叠合并优先——背包已有同物堆且有余位时直接并入
	# （背包2 + 容器拖1 → 3，无需空格）；多件堆一次只移动 1 件，剩余留在原堆。
	var mv := 1 if cnt > 1 else cnt
	var before := model._count_snapshot()
	var merged := model.try_stack(id, mv) <= 0
	var placed := false
	if not merged and target.x > -50 and model.place(id, target.x, target.y, drag_rot, mv):
		placed = true
	if merged or placed:
		if mv < cnt:
			src.items[drag_index]["count"] = cnt - mv
		else:
			src.remove_at(drag_index)
		# 只有从右侧（仓库/容器）拖来才扣右侧来源；配件槽→背包不应动右侧
		if drag_kind == "right":
			_remove_right_source(id, mv)
		_after_bag_change()
		return
	model._restore_counts(before)
	_msg = "背包附近没有能放下的位置。"
	_msg_t = 1.4
	Sfx.ui("error")

func _drop_to_right(cell: Vector2i) -> void:
	var id := str(drag_item.get("id", ""))
	var target := _resolve_drop_cell(right_model, id, cell, drag_rot, drag_index if drag_kind == "right" else -1)
	if drag_kind == "right":
		if target.x < -50:
			_msg = "右侧附近没有能放下的位置。"
			_msg_t = 1.4
			Sfx.ui("error")
			return
		if right_model.move(drag_index, target.x, target.y, drag_rot):
			Sfx.ui("place")
		else:
			_msg = "这里放不下。"
			_msg_t = 1.3
		return
	var src := drag_model
	var old: Dictionary = src.items[drag_index].duplicate(true)
	var cnt: int = src.count_of(old)
	# 堆叠合并优先：容器/仓库已有同物堆且有余位时直接并入（余量才找空格）。
	var before_r := right_model._count_snapshot()
	var stacked := cnt - right_model.try_stack(id, cnt)
	var rest := cnt - stacked
	var placed := true
	if rest > 0:
		placed = target.x > -50 and right_model.place(id, target.x, target.y, drag_rot, rest)
	if placed:
		src.remove_at(drag_index)
		_add_right_source(id, stacked + rest)
		_after_bag_change()
		return
	right_model._restore_counts(before_r)
	_msg = "这里没有能放下的位置。"
	_msg_t = 1.3
	Sfx.ui("error")

func _drop_to_attach(cell: Vector2i) -> void:
	if attach_model == null:
		_msg = "这里没有配件槽。"
		_msg_t = 1.5
		return
	var id := str(drag_item.get("id", ""))
	if str(Game.item(id).get("type", "")) != "buff":
		_msg = "配件槽只能放配件/增益。"
		_msg_t = 1.6
		Sfx.ui("error")
		return
	var target := _resolve_drop_cell(attach_model, id, cell, drag_rot, drag_index if drag_kind == "attach" else -1)
	if target.x < -50:
		_msg = "配件槽附近没有能放下的位置。"
		_msg_t = 1.4
		Sfx.ui("error")
		return
	if drag_kind == "attach":
		if attach_model.move(drag_index, target.x, target.y, drag_rot):
			Sfx.ui("place")
		else:
			_msg = "配件槽放不下。"
			_msg_t = 1.3
		return
	var src := drag_model
	var old: Dictionary = src.items[drag_index].duplicate(true)
	var cnt: int = src.count_of(old)
	src.remove_at(drag_index)
	if attach_model.place(id, target.x, target.y, drag_rot, cnt):
		if drag_kind == "right":
			_remove_right_source(id, cnt)
		_after_bag_change()
	else:
		src.place(str(old.get("id", "")), int(old.get("x", 0)), int(old.get("y", 0)), int(old.get("rot", 0)), cnt)
		Sfx.ui("error")


func _camp_equipped_id(slot: String) -> String:
	match slot:
		"weapon": return Game.weapon_id
		"secondary": return Game.secondary_id
		"armor": return Game.armor_id
		"melee": return Game.melee_id
	return ""

func _drop_to_equip(slot: String) -> void:
	if camp_mode:
		if slot == "quick":
			_msg = "快捷栏按 1/2/3 自动使用。"
			_msg_t = 1.5
			return
		var cwant := "weapon" if slot == "weapon" or slot == "secondary" else ("armor" if slot == "armor" else "melee")
		var cid := str(drag_item.get("id", ""))
		if str(Game.item(cid).get("type", "")) != cwant:
			_msg = "这个槽只能放 %s。" % ("枪械" if cwant == "weapon" else ("护甲" if cwant == "armor" else "近战武器"))
			_msg_t = 1.6
			Sfx.ui("error")
			return
		var old_id := _camp_equipped_id(slot)
		if old_id == cid:
			_msg = "这件已经在装备栏。"
			_msg_t = 1.3
			return
		if slot == "secondary" and cid == Game.weapon_id:
			_msg = "武器 2 不能和主武器重复。"
			_msg_t = 1.7
			Sfx.ui("error")
			return
		if slot == "weapon" and cid == Game.secondary_id:
			_msg = "主武器不能和武器 2 重复。"
			_msg_t = 1.7
			Sfx.ui("error")
			return
		var src := model if drag_kind == "bag" else right_model
		var other := right_model if src == model else model
		if drag_index < 0 or drag_index >= src.items.size():
			return
		var candidate: Dictionary = src.items[drag_index].duplicate(true)
		var cx := int(candidate.get("x", 0))
		var cy := int(candidate.get("y", 0))
		var cr := int(candidate.get("rot", 0))
		src.remove_at(drag_index)
		if old_id != "":
			# 旧装备是一个独立实例，即使仓库里有同 id 也必须回填；
			# 两边都放不下时回滚新装备，不能吞掉任何一件。
			if not src.auto_place(old_id) and not other.auto_place(old_id):
				src.place(cid, cx, cy, cr)
				_msg = "背包和仓库都没有空位，无法换下旧装备。"
				_msg_t = 1.8
				Sfx.ui("error")
				return
		if slot == "secondary":
			Game.equip_secondary(cid)
		else:
			Game.equip(cid)
		Game.backpack = _ids(model)
		Game.backpack.append_array(bag_unplaced)
		Game.stash = _right_all_ids()
		Game.attachments = _ids(attach_model)
		Game.attachments.append_array(attach_unplaced)
		_sync_camp_layouts()
		Game.save_game()
		_msg = "已装备：%s" % str(Game.item(cid).get("name", cid))
		_msg_t = 1.8
		Sfx.ui("place")
		queue_redraw()
		return
	if raid == null or raid.player == null:
		_msg = "当前无法装备。"
		_msg_t = 1.4
		return
	if slot == "quick":
		_msg = "快捷栏按 1/2/3 自动使用。"
		_msg_t = 1.5
		return
	var want := "weapon" if slot == "weapon" or slot == "secondary" else ("armor" if slot == "armor" else "melee")
	var id := str(drag_item.get("id", ""))
	if str(Game.item(id).get("type", "")) != want:
		_msg = "这个槽只能放 %s。" % ("枪械" if want == "weapon" else ("护甲" if want == "armor" else "近战武器"))
		_msg_t = 1.6
		Sfx.ui("error")
		return
	# 从容器/地面/仓库直接拖入装备槽：旧装备回到来源格，不要求先经过背包。
	if drag_kind != "bag":
		var cand: Dictionary = drag_model.items[drag_index].duplicate(true)
		var cx := int(cand.get("x", 0))
		var cy := int(cand.get("y", 0))
		var cr := int(cand.get("rot", 0))
		drag_model.remove_at(drag_index)
		var ok_direct := false
		# 地面容器每次打开都会从掉落节点重建，旧装备不能只放进临时模型。
		# 容器/仓库直接换，地面换装则把旧装备放回背包，避免关闭后丢失。
		var return_model: InventoryModel = null if right_kind == "ground" else drag_model
		if slot == "weapon":
			ok_direct = bool(raid.player.equip_weapon_id(id, return_model))
		elif slot == "secondary":
			ok_direct = bool(raid.player.equip_secondary_id(id, return_model))
		elif slot == "armor":
			ok_direct = bool(raid.player.equip_armor_id(id, return_model))
		else:
			ok_direct = bool(raid.player.equip_melee_id(id, return_model))
		if ok_direct:
			if drag_kind == "right":
				_remove_right_source(id)
			_msg = "已装备：%s" % str(Game.item(id).get("name", id))
			_msg_t = 1.8
			Sfx.ui("place")
			_after_bag_change()
		else:
			drag_model.place(id, cx, cy, cr)
			_msg = "无法装备：换弹中、类型不符或来源格没有空间放回旧装备。"
			_msg_t = 2.0
			Sfx.ui("error")
		return
	# 从背包装备：旧装备也会回到背包。
	var idx := drag_index
	var ok := false
	if idx >= 0:
		if slot == "weapon":
			ok = bool(raid.player.equip_weapon(idx))
		elif slot == "secondary":
			ok = bool(raid.player.equip_secondary(idx))
		elif slot == "armor":
			ok = bool(raid.player.equip_armor(idx))
		else:
			ok = bool(raid.player.equip_melee(idx))
	if ok:
		_msg = "已装备：%s" % str(Game.item(id).get("name", id))
		_msg_t = 1.8
		Sfx.ui("place")
	else:
		_msg = "无法装备：换弹中、空间不足或槽位不符。"
		_msg_t = 1.9
		Sfx.ui("error")
	_after_bag_change()

func _move_attach_to_bag(idx: int) -> void:
	if attach_model == null or idx < 0:
		return
	var it: Dictionary = attach_model.items[idx].duplicate(true)
	var id := str(it.get("id", ""))
	if not model.auto_place(id):
		_msg = "背包已满。"
		_msg_t = 1.4
		return
	attach_model.remove_at(idx)
	_after_bag_change()
	Sfx.ui("place")

func _after_bag_change() -> void:
	if raid and raid.player:
		raid.player.apply_inventory()
	if camp_mode:
		var bag_ids := _ids(model)
		bag_ids.append_array(bag_unplaced)
		Game.backpack = bag_ids
		Game.stash = _right_all_ids()
		Game.attachments = _ids(attach_model)
		Game.attachments.append_array(attach_unplaced)
		_sync_camp_layouts()
		Game.save_game()
		if camp_node and camp_node.has_method("_refresh_shop"):
			camp_node.call_deferred("_refresh_shop")
	queue_redraw()

func _take_right(idx: int) -> void:
	if idx < 0 or idx >= right_model.items.size():
		return
	var it: Dictionary = right_model.items[idx].duplicate(true)
	var id := str(it.get("id", ""))
	var cnt: int = right_model.count_of(it)
	if not model.auto_place(id, 0, cnt):
		_msg = "背包已满。"
		_msg_t = 1.5
		Sfx.ui("error")
		return
	right_model.remove_at(idx)
	_remove_right_source(id, cnt)
	_after_bag_change()
	Sfx.ui("pickup")
	_msg = "拾取 %s" % str(Game.item(id).get("name", id))
	_msg_t = 1.4

func _take_tray(i: int) -> void:
	_take_right(i)

func _discard_index(i: int) -> void:
	_discard_bag(i)

func _take_all() -> void:
	if not _take_all_ready():
		return
	_reset_drag()
	var picked := 0
	var index := 0
	while index < right_model.items.size():
		var item: Dictionary = right_model.items[index]
		var id := str(item["id"])
		var count := right_model.count_of(item)
		var moved := _move_loot_into_bag(id, int(item["rot"]), count)
		if moved > 0:
			right_model.remove_at(index, moved)
			_remove_right_source(id, moved)
			picked += moved
		if moved < count:
			index += 1
	for i in range(right_unplaced.size() - 1, -1, -1):
		var id := str(right_unplaced[i])
		if _move_loot_into_bag(id, 0, 1) > 0:
			right_unplaced.remove_at(i)
			_remove_right_source(id)
			picked += 1
	var remaining := _right_all_ids().size()
	if picked == 0:
		_msg = "背包空间不足，物品已留在原处。"
		Sfx.ui("error")
	else:
		_sync_right()
		_after_bag_change()
		_msg = "已拾取 %d 件。" % picked if remaining == 0 else "已拾取 %d 件。背包空间不足，剩余 %d 件留在原处。" % [picked, remaining]
		Sfx.ui("pickup")
	_msg_t = 2.4
	queue_redraw()

func _move_loot_into_bag(id: String, rotation: int, count: int) -> int:
	if model.auto_place(id, rotation, count):
		return count
	return count - model.try_stack(id, count)

func _can_show_take_all() -> bool:
	return right_kind in ["loot", "ground"] and right_model != null

func _unrevealed_stacks() -> int:
	var pending := 0
	for item in right_model.items:
		if bool(item.get("hidden", false)):
			pending += 1
	return pending

func _take_all_ready() -> bool:
	return _can_show_take_all() and (not right_model.items.is_empty() or not right_unplaced.is_empty()) and _unrevealed_stacks() == 0 and _overflow_search_left <= 0.0

func _discard_bag(idx: int) -> void:
	if idx < 0 or idx >= model.items.size():
		return
	var it: Dictionary = model.items[idx].duplicate(true)
	var id := str(it.get("id", ""))
	var cnt: int = model.count_of(it)
	if right_kind == "training":
		if right_model.auto_place(id, 0, cnt):
			model.remove_at(idx)
			_after_bag_change()
			_msg = "已放回训练仓库。"
		else:
			_msg = "训练仓库已满。"
		_msg_t = 1.5
		return
	if camp_mode:
		# 营地：右键把物品放回仓库。
		if right_model.auto_place(id, 0, cnt):
			model.remove_at(idx)
			Game.backpack = _ids(model)
			Game.backpack.append_array(bag_unplaced)
			Game.stash = _right_all_ids()
			_sync_camp_layouts()
			Game.save_game()
			_msg = "已放回仓库。"
			_msg_t = 1.4
			Sfx.ui("place")
		else:
			_msg = "仓库已满。"
			_msg_t = 1.5
			Sfx.ui("error")
		queue_redraw()
		return
	if raid:
		model.remove_at(idx)
		for _i in range(cnt):
			raid.drop_item(id)
		if raid.player:
			raid.player.apply_inventory()
		raid.hud.log("丢弃 %s，可在右侧地面或附近重新拾取" % str(Game.item(id).get("name", id)), "info")
		_msg = "已丢到地面：关闭背包后可在右侧地面或附近拾取。"
		_msg_t = 2.2
		Sfx.ui("cancel")
		queue_redraw()

func _use_bag_item(idx: int) -> void:
	if camp_mode or raid == null:
		return
	var it: Dictionary = model.items[idx]
	var d := Game.item(str(it.get("id", "")))
	if typeof(d.get("use", null)) != TYPE_DICTIONARY:
		_msg = "这件物品不能直接使用。"
		_msg_t = 1.4
		return
	raid.use_item_from_inventory(idx)
	_after_bag_change()
	Sfx.ui("place")

func _add_right_source(id: String, cnt: int = 1) -> void:
	match right_kind:
		"loot":
			for _i in range(cnt):
				right_items.append(id)
		"stash":
			for _i in range(cnt):
				Game.stash.append(id)
			_sync_camp_layouts()
			Game.save_game()
		"ground":
			if raid:
				for _i in range(cnt):
					raid.drop_item(id)

func _remove_right_source(id: String, cnt: int = 1) -> void:
	match right_kind:
		"loot":
			for _i in range(cnt):
				right_items.erase(id)
		"stash":
			# 页面模型由调用方（拖拽/装备/拾取）按件数扣减，这里只同步源数组；
			# 之前在这里再删一遍页面条目会把整堆连同未拖走的件一起吞掉。
			for _i in range(cnt):
				Game.stash.erase(id)
			_sync_camp_layouts()
			Game.save_game()
		"ground":
			if raid and raid.has_method("take_ground_item"):
				for _i in range(cnt):
					raid.take_ground_item(id)

func _equip_slot_at(pos: Vector2) -> String:
	if SLOT_W1.has_point(pos):
		return "weapon"
	if SLOT_W2.has_point(pos):
		return "secondary"
	if SLOT_ARMOR.has_point(pos):
		return "armor"
	if SLOT_MELEE.has_point(pos):
		return "melee"
	if SLOT_QUICK.has_point(pos):
		return "quick"
	return ""

func _equip_slot_rect(slot: String) -> Rect2:
	match slot:
		"weapon": return SLOT_W1
		"secondary": return SLOT_W2
		"armor": return SLOT_ARMOR
		"melee": return SLOT_MELEE
	return Rect2()

## 双击 / 右键装备格 = 卸下到背包（营地则按营地规则移回仓库）。
func _unequip_equip_cell(slot: String) -> void:
	if camp_mode:
		var oid := ""
		if camp_node and camp_node.has_method("peek_equip_id"):
			oid = str(camp_node.peek_equip_id(slot))
		if oid == "":
			_msg = "这个槽位是空的。"
			_msg_t = 1.3
			return
		# 先探测仓库当前页有没有空位，避免卸下后放不回。
		var probe := InventoryModel.new(right_model.cols, right_model.rows)
		probe.items = right_model.items.duplicate(true)
		if not probe.auto_place(oid):
			_msg = "仓库当前页没有空位，无法卸下。"
			_msg_t = 1.8
			Sfx.ui("error")
			return
		# 通过后再清空装备字段（peek/清空两步，失败不丢装备）。
		if camp_node.has_method("unequip_to_stash"):
			camp_node.unequip_to_stash(slot)
		right_model.auto_place(oid)
		_after_bag_change()
		_msg = "已放入仓库：%s" % str(Game.item(oid).get("name", oid))
		_msg_t = 1.5
		Sfx.ui("place")
		return
	if raid == null or raid.player == null:
		return
	var cur := _equip_data(slot)
	if cur.is_empty():
		_msg = "这个槽位是空的。"
		_msg_t = 1.3
		return
	if str(cur.get("id", "")) == "":
		_msg = "应急装备仅限当局使用，可直接换装。"
		_msg_t = 2.0
		return
	# 先用副本模型探测背包/右侧容量，再卸下，避免“卸下后放不回去”。
	var probe := InventoryModel.new(model.cols, model.rows)
	probe.items = model.items.duplicate(true)
	var can_bag: bool = probe.auto_place(str(cur.get("id", "")))
	var can_right := false
	if right_model != null:
		var probe2 := InventoryModel.new(right_model.cols, right_model.rows)
		probe2.items = right_model.items.duplicate(true)
		can_right = probe2.auto_place(str(cur.get("id", "")))
	if not can_bag and not can_right:
		_msg = "背包和右侧都没有空位，无法卸下。"
		_msg_t = 1.8
		Sfx.ui("error")
		return
	var old: Dictionary = raid.player.unequip_slot(slot)
	if old.is_empty():
		_msg = "当前槽位不能空出；主武器需要先装备武器 2。"
		_msg_t = 1.8
		Sfx.ui("error")
		return
	var oid := str(old.get("id", ""))
	if can_bag:
		model.auto_place(oid)
	else:
		right_model.auto_place(oid)
	_msg = "已卸下：%s" % str(Game.item(oid).get("name", oid))
	_msg_t = 1.5
	Sfx.ui("place")
	_after_bag_change()

func _in_rect(origin: Vector2, cols: int, rows: int, cell: float, pos: Vector2, grow: float = 0.0) -> bool:
	return Rect2(origin, Vector2(cols * cell, rows * cell)).grow(grow).has_point(pos)

func _cell_at(origin: Vector2, cell: float, pos: Vector2) -> Vector2i:
	var f := (pos - origin) / cell
	return Vector2i(int(floor(f.x)), int(floor(f.y)))

## 允许在目标格附近 2 格内自动找最近的合法位置，解决拖拽边缘/偏移导致“明明在格子上却放不下”。
func _resolve_drop_cell(m: InventoryModel, id: String, cell: Vector2i, rot: int, ignore: int = -1) -> Vector2i:
	if m == null:
		return Vector2i(-999, -999)
	if m.can_place(id, cell.x, cell.y, rot, ignore):
		return cell
	var best := Vector2i(-999, -999)
	var best_d := INF
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c := Vector2i(cell.x + dx, cell.y + dy)
			if not m.can_place(id, c.x, c.y, rot, ignore):
				continue
			var d := float(dx * dx + dy * dy)
			if d < best_d:
				best_d = d
				best = c
	return best

func _item_at(m: InventoryModel, origin: Vector2, cell: float, pos: Vector2) -> int:
	if m == null:
		return -1
	for i in m.items.size():
		var it: Dictionary = m.items[i]
		if bool(it.get("hidden", false)):
			continue
		var sz := m.size_of(it)
		var r := Rect2(origin + Vector2(int(it.get("x", 0)), int(it.get("y", 0))) * cell, Vector2(sz) * cell)
		if not r.has_point(pos):
			continue
		var local := (pos - r.position) / cell
		var mm := m.mask_of(str(it.get("id", "")), int(it.get("rot", 0)))
		var cx := int(floor(local.x))
		var cy := int(floor(local.y))
		if cy >= 0 and cy < mm.size() and cx >= 0 and cx < (mm[0] as String).length():
			if (mm[cy] as String)[cx] == "#":
				return i
	return -1

# ---------------------------------------------------------------- 绘制
## 负重显示：背包界面下方（左下角）。上限 55.00 + 探索等级 carry + 配件 carry。
func _draw_carry_weight() -> void:
	var wcur := 0.0
	var wmax := 55.0
	if not camp_mode and raid != null and raid.get("player") != null:
		var pl = raid.get("player")
		wcur = float(pl.carry_weight)
		wmax = float(pl.max_carry_eff)
	else:
		for it in model.items:
			wcur += Game.weight_of(str(it.get("id", ""))) * maxf(1.0, float(it.get("count", 1)))
		wmax = 55.0 + float(Game.explore_bonuses().get("carry", 0.0))
	var wover := wcur > wmax
	draw_rect(Rect2(74, 926, 420, 36), Color(0.06, 0.075, 0.07, 0.9))
	draw_rect(Rect2(74, 926, 420, 36), Color(0.35, 0.32, 0.22, 0.9), false, 1.0)
	var ratio := clampf(wcur / maxf(1.0, wmax), 0.0, 1.0)
	if ratio > 0.0:
		draw_rect(Rect2(76, 952, 416 * ratio, 6), UI.RED if wover else (UI.AMBER if ratio > 0.6 else Color(0.42, 0.62, 0.5)))
	draw_string(UI.font("mono"), Vector2(86, 946), "负重 %.2f / %.2f%s" % [wcur, wmax, "  超重!" if wover else ""], HORIZONTAL_ALIGNMENT_LEFT, 400, UI.fs_draw(14), UI.RED if wover else UI.INK)

func _draw() -> void:
	if model == null or right_model == null:
		return
	draw_rect(UI.local_viewport_rect(self), Color(0.004, 0.006, 0.006, 0.82))
	draw_rect(PANEL, Color(0.028, 0.034, 0.034, 0.985))
	draw_rect(PANEL, Color(0.48, 0.40, 0.24, 0.98), false, 2.0)
	draw_rect(Rect2(PANEL.position + Vector2(3, 3), PANEL.size - Vector2(6, 6)), Color(0.55, 0.47, 0.29, 0.18), false, 1.0)
	draw_rect(Rect2(PANEL.position, Vector2(PANEL.size.x, 2)), UI.AMBER)

	draw_string(UI.font("body"), Vector2(80, 150), "背包", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(30), UI.INK)
	draw_string(UI.font("body"), Vector2(82, 176), "背包 / %d 格" % (model.cols * model.rows), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), UI.MUTE)
	_draw_carry_weight()
	draw_string(UI.font("body"), Vector2(570, 150), "装备 / 配件", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(28), UI.INK)
	var equipment_hint := "拖入对应类型装备 · 拖到空格可卸下" if Game.is_touch() else "装备格仅限对应类型 · 双击或右键装备格可卸下"
	draw_string(UI.font("body"), Vector2(572, 176), equipment_hint, HORIZONTAL_ALIGNMENT_LEFT, 570, UI.fs_draw(13), UI.MUTE)
	draw_string(UI.font("body"), Vector2(1180, 150), right_title, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(28), UI.INK)
	if camp_mode and right_kind == "stash":
		for pi in 3:
			var pr := Rect2(1150 + pi * 130, 900, 118, 34)
			draw_rect(pr, Color(0.30, 0.26, 0.16, 0.95) if pi == _stash_page else Color(0.08, 0.09, 0.085, 0.9))
			draw_rect(pr, UI.AMBER if pi == _stash_page else Color(0.4, 0.4, 0.34, 0.9), false, 1.5)
			draw_string(UI.font("body"), pr.position + Vector2(10, 24), "第 %d 页" % (pi + 1), HORIZONTAL_ALIGNMENT_CENTER, 98, UI.fs_draw(13), UI.INK if pi == _stash_page else UI.MUTE)
	# 件数按堆叠数量统计（47 堆可能是 141 件），与主界面仓库计数一致。
	var _n := 0
	for _it in right_model.items:
		_n += right_model.count_of(_it)
	_n += right_unplaced.size()
	draw_string(UI.font("body"), Vector2(1182, 176), "%s / %d 件" % ["容器" if right_kind == "loot" else ("地面" if right_kind == "ground" else "仓库"), _n], HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), UI.MUTE)
	if raid and raid.training_mode:
		draw_string(UI.font("body"), Vector2(82, 225), raid.training_inventory_hint(), HORIZONTAL_ALIGNMENT_LEFT, 1480, UI.fs_draw(17), UI.AMBER)
		draw_rect(TRAINING_SKIP_RECT, Color(0.10, 0.08, 0.05, 0.98))
		draw_rect(TRAINING_SKIP_RECT, UI.AMBER_DIM, false, 1.5)
		draw_string(UI.font("body"), TRAINING_SKIP_RECT.position + Vector2(0, 33), "跳过教程", HORIZONTAL_ALIGNMENT_CENTER, TRAINING_SKIP_RECT.size.x, UI.fs_draw(18), UI.INK)
	draw_rect(SORT_RECT, Color(0.06, 0.075, 0.065, 0.95))
	draw_rect(SORT_RECT, Color(0.3, 0.32, 0.24, 0.9), false, 1.0)
	draw_string(UI.font("body"), SORT_RECT.position + Vector2(0, 23), "自动整理", HORIZONTAL_ALIGNMENT_CENTER, SORT_RECT.size.x, UI.fs_draw(14), UI.AMBER)
	if Game.is_touch():
		draw_rect(ROTATE_RECT, Color(0.08, 0.10, 0.08, 0.95))
		draw_rect(ROTATE_RECT, UI.AMBER, false, 1.5)
		draw_string(UI.font("body"), ROTATE_RECT.position + Vector2(0, 33), "旋转", HORIZONTAL_ALIGNMENT_CENTER, ROTATE_RECT.size.x, UI.fs_draw(18), UI.INK)
	if _can_show_take_all():
		var ready := _take_all_ready()
		draw_rect(TAKE_ALL_RECT, UI.AMBER if ready else Color("171d1d"))
		draw_rect(TAKE_ALL_RECT, UI.AMBER_DIM if ready else Color("383e38"), false, 1.5)
		draw_string(UI.font("body"), TAKE_ALL_RECT.position + Vector2(0, 33), "全部拾取", HORIZONTAL_ALIGNMENT_CENTER, TAKE_ALL_RECT.size.x, UI.fs_draw(18), UI.BLACK if ready else UI.MUTE)
		var hint := ""
		if _unrevealed_stacks() > 0 or _overflow_search_left > 0.0:
			hint = "等待全部物品显现"
		elif right_model.items.is_empty() and right_unplaced.is_empty():
			hint = "已无可拾取物品"
		elif not right_unplaced.is_empty():
			hint = "另有 %d 件在格子外" % right_unplaced.size()
		draw_string(UI.font("body"), Vector2(1180, 270), hint, HORIZONTAL_ALIGNMENT_LEFT, 266, UI.fs_draw(14), UI.MUTE)

	_draw_grid(model, L_ORIGIN, L_CELL)
	_draw_grid(right_model, R_ORIGIN, R_CELL)
	_draw_equipment()
	_draw_attach()   # 战斗与营地都需要配件槽
	if _touch_selection.x >= 0.0:
		draw_arc(_touch_selection, 14.0, 0, TAU, 20, UI.AMBER, 2.0, true)

	# 拖拽跟随（自由跟随鼠标，不在拖动时吸附）
	if drag_kind == "equip" and not drag_item.is_empty():
		var base := model.shape_of(str(drag_item.get("id", "")))
		var sz := base
		var ghost_pos := _pointer_pos() - drag_offset
		_draw_item(model, Rect2(ghost_pos, Vector2(sz) * L_CELL), drag_item, 0, true)
	elif drag_index >= 0 and drag_model != null and drag_index < drag_model.items.size():
		var it: Dictionary = drag_model.items[drag_index]
		var base := drag_model.shape_of(str(it.get("id", "")))
		var sz := base
		if posmod(drag_rot, 2) == 1:
			sz = Vector2i(base.y, base.x)
		var cell := L_CELL if drag_kind == "bag" else (R_CELL if drag_kind == "right" else A_CELL)
		var ghost_pos := _pointer_pos() - drag_offset
		_draw_item(drag_model, Rect2(ghost_pos, Vector2(sz) * cell), it, drag_rot, true)
		draw_string(UI.font("body"), ghost_pos + Vector2(4, -6), "拖动中可旋转", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), Color(0.7, 0.68, 0.58))

	# 绿色目标格画在幽灵上方，松手后落在这里
	if (drag_index >= 0 and drag_model != null) or drag_kind == "equip":
		_draw_drop_hint()

	# 悬停 tooltip
	_update_hover()
	var tid := _hover_id()
	if tid != "":
		_draw_tooltip(tid)

	_draw_close_x()

func _draw_close_x() -> void:
	var r := CLOSE_RECT
	draw_rect(r, Color(0.04, 0.05, 0.05, 0.82))
	draw_rect(r, Color(0.28, 0.27, 0.22, 0.9), false, 1.0)
	var c := r.get_center()
	var k := r.size.x * 0.28
	draw_line(c + Vector2(-k, -k), c + Vector2(k, k), Color(0.92, 0.88, 0.80, 0.95), 2.4)
	draw_line(c + Vector2(-k, k), c + Vector2(k, -k), Color(0.92, 0.88, 0.80, 0.95), 2.4)
	if _msg != "":
		draw_string(UI.font("body"), Vector2(540, 962), _msg, HORIZONTAL_ALIGNMENT_LEFT, 1260, UI.fs_draw(15), UI.AMBER)

func _draw_drop_hint() -> void:
	var p := _pointer_pos()
	var id := str(drag_item.get("id", ""))
	var drag_type := str(Game.item(id).get("type", ""))
	# 装备格高亮：类型匹配绿色「松手装备」，不符红色「类型不符」；装备拖回任意装备格 = 取消。
	if drag_kind != "equip":
		var es := _equip_slot_at(p)
		if es != "" and es != "quick":
			var want: String = "weapon" if (es == "weapon" or es == "secondary") else es
			var rr := _equip_slot_rect(es)
			var ok := drag_type == want
			var col := Color(0.30, 0.92, 0.45, 0.95) if ok else Color(0.92, 0.32, 0.26, 0.95)
			draw_rect(rr, Color(col.r, col.g, col.b, 0.15))
			draw_rect(rr, col, false, 2.5)
			draw_string(UI.font("body"), rr.position + Vector2(12, rr.size.y - 12), "松手装备" if ok else "类型不符", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), col)
			return
	else:
		var es2 := _equip_slot_at(p)
		if es2 != "" and es2 != "quick":
			var rr2 := _equip_slot_rect(es2)
			draw_rect(rr2, Color(0.25, 0.86, 0.42, 0.12))
			draw_rect(rr2, Color(0.40, 1.0, 0.52, 0.9), false, 2.0)
			draw_string(UI.font("body"), rr2.position + Vector2(12, rr2.size.y - 12), "松手取消", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), Color(0.40, 1.0, 0.52, 0.9))
			return
	var target: InventoryModel = null
	var origin := Vector2.ZERO
	var cell := 0.0
	var ignore := -1
	if _in_rect(A_ORIGIN, A_COLS, A_ROWS, A_CELL, p, 14.0) and drag_kind != "equip" and drag_type == "buff":
		target = attach_model
		origin = A_ORIGIN
		cell = A_CELL
		ignore = drag_index if drag_kind == "attach" else -1
	elif _in_rect(L_ORIGIN, model.cols, model.rows, L_CELL, p, 14.0):
		target = model
		origin = L_ORIGIN
		cell = L_CELL
		ignore = drag_index if drag_kind == "bag" else -1
	elif _in_rect(R_ORIGIN, right_model.cols, right_model.rows, R_CELL, p, 14.0):
		target = right_model
		origin = R_ORIGIN
		cell = R_CELL
		ignore = drag_index if drag_kind == "right" else -1
	if target == null:
		return
	var raw := _cell_at(origin, cell, p - drag_offset)
	var at := _resolve_drop_cell(target, id, raw, drag_rot, ignore)
	if at.x < -50:
		return
	var mm := target.mask_of(id, drag_rot)
	for yy in mm.size():
		var row: String = mm[yy]
		for xx in row.length():
			if row[xx] != "#":
				continue
			var r := Rect2(origin + Vector2(at.x + xx, at.y + yy) * cell + Vector2(1, 1), Vector2(cell - 2, cell - 2))
			draw_rect(r, Color(0.25, 0.86, 0.42, 0.30))
			draw_rect(r, Color(0.40, 1.0, 0.52, 0.95), false, 2.0)

func _draw_grid(m: InventoryModel, origin: Vector2, cell: float) -> void:
	var bg := Rect2(origin - Vector2(6, 6), Vector2(m.cols * cell + 12, m.rows * cell + 12))
	draw_rect(bg, Color(0.02, 0.026, 0.026, 0.95))
	draw_rect(bg, Color(0.32, 0.33, 0.27, 0.95), false, 1.5)
	for y in m.rows:
		for x in m.cols:
			var r := Rect2(origin + Vector2(x, y) * cell + Vector2(1, 1), Vector2(cell - 2, cell - 2))
			draw_rect(r, Color(0.060, 0.070, 0.066, 0.95))
			draw_rect(r, Color(0.33, 0.35, 0.30, 0.95), false, 1.3)
	for i in m.items.size():
		if drag_model == m and i == drag_index:
			continue
		var it: Dictionary = m.items[i]
		var sz := m.size_of(it)
		_draw_item(m, Rect2(origin + Vector2(int(it.get("x", 0)), int(it.get("y", 0))) * cell, Vector2(sz) * cell), it, int(it.get("rot", 0)), false)

func _draw_item(m: InventoryModel, rect: Rect2, it: Dictionary, rot: int, dragging: bool) -> void:
	var id := str(it.get("id", ""))
	var d := Game.item(id)
	var rc: Color = Game.rarity_color(str(d.get("rarity", "common")))
	var mm := m.mask_of(id, rot)
	var cell := L_CELL if m == model else (R_CELL if m == right_model else A_CELL)
	if bool(it.get("hidden", false)):
		# 未显现：整体剪影——只描物品外缘，内部不画格线。
		var h_inset := 2.0
		for yy in mm.size():
			var hrow: String = mm[yy]
			for xx in hrow.length():
				if hrow[xx] != "#":
					continue
				var hup := yy > 0 and (mm[yy - 1] as String)[xx] == "#"
				var hdown := yy < mm.size() - 1 and (mm[yy + 1] as String)[xx] == "#"
				var hleft := xx > 0 and hrow[xx - 1] == "#"
				var hright := xx < hrow.length() - 1 and hrow[xx + 1] == "#"
				var hx0 := rect.position.x + xx * cell + (0.0 if hleft else h_inset)
				var hx1 := rect.position.x + (xx + 1) * cell - (0.0 if hright else h_inset)
				var hy0 := rect.position.y + yy * cell + (0.0 if hup else h_inset)
				var hy1 := rect.position.y + (yy + 1) * cell - (0.0 if hdown else h_inset)
				draw_rect(Rect2(Vector2(hx0, hy0), Vector2(hx1 - hx0, hy1 - hy0)), Color(0.20, 0.22, 0.21, 0.72))
				var hedge := Color(0.55, 0.56, 0.50, 0.85)
				if not hup:
					draw_line(Vector2(hx0, hy0), Vector2(hx1, hy0), hedge, 1.2)
				if not hdown:
					draw_line(Vector2(hx0, hy1), Vector2(hx1, hy1), hedge, 1.2)
				if not hleft:
					draw_line(Vector2(hx0, hy0), Vector2(hx0, hy1), hedge, 1.2)
				if not hright:
					draw_line(Vector2(hx1, hy0), Vector2(hx1, hy1), hedge, 1.2)
		# 转圈：物品中心，半径严格收在物品最短边内，不超出剪影。
		var c := rect.get_center()
		var rr := minf(minf(rect.size.x, rect.size.y) * 0.5 - 8.0, cell * 0.34)
		rr = maxf(rr, 5.0)
		draw_arc(c, rr, _t * 4.2, _t * 4.2 + PI * 1.45, 20, Color(0.90, 0.72, 0.34, 0.95), 3.0)
		return
	var fill := Color(0.075, 0.085, 0.080, 0.98) if not dragging else Color(0.10, 0.11, 0.10, 0.94)
	var inset := 2.0
	# 外缘留 2px 缝，只在内侧边界收缩；同一物品内部仍连续，不出现格线。
	for yy in mm.size():
		var row: String = mm[yy]
		for xx in row.length():
			if row[xx] != "#":
				continue
			var up := yy > 0 and (mm[yy - 1] as String)[xx] == "#"
			var down := yy < mm.size() - 1 and (mm[yy + 1] as String)[xx] == "#"
			var left := xx > 0 and row[xx - 1] == "#"
			var right := xx < row.length() - 1 and row[xx + 1] == "#"
			var x0 := rect.position.x + xx * cell + (0.0 if left else inset)
			var x1 := rect.position.x + (xx + 1) * cell - (0.0 if right else inset)
			var y0 := rect.position.y + yy * cell + (0.0 if up else inset)
			var y1 := rect.position.y + (yy + 1) * cell - (0.0 if down else inset)
			draw_rect(Rect2(Vector2(x0, y0), Vector2(x1 - x0, y1 - y0)), fill)
			var edge := rc * Color(1, 1, 1, 0.95)
			if not up:
				draw_line(Vector2(x0, y0), Vector2(x1, y0), edge, 1.7)
			if not down:
				draw_line(Vector2(x0, y1), Vector2(x1, y1), edge, 1.7)
			if not left:
				draw_line(Vector2(x0, y0), Vector2(x0, y1), edge, 1.7)
			if not right:
				draw_line(Vector2(x1, y0), Vector2(x1, y1), edge, 1.7)
	var icon := UI.icon(str(d.get("icon", "")))
	if icon:
		var iw: float = icon.get_width()
		var ih: float = icon.get_height()
		var pad := 4.0
		# rect 已经是旋转后的实际占格；用它的宽高做目标，旋转后不会缩成小图。
		var bw := maxf(1.0, rect.size.x - pad * 2)
		var bh := maxf(1.0, rect.size.y - pad * 2)
		var extra_rot := deg_to_rad(float(d.get("icon_rot", 0.0)))
		var total_rot := float(rot) * PI * 0.5 + extra_rot
		# 旋转后图标的实际外包尺寸，按其贴合占格，避免旋转后超出。
		var c := absf(cos(total_rot))
		var sn := absf(sin(total_rot))
		var rw: float = iw * c + ih * sn
		var rh: float = iw * sn + ih * c
		var k: float = minf(bw / maxf(1.0, rw), bh / maxf(1.0, rh))
		var center := rect.position + rect.size * 0.5
		# L 形占格：图标按占格外框居中会压到下方横线，按实际占据格子的重心微调，避免压线。
		var occ_x := 0.0
		var occ_y := 0.0
		var occ_n := 0.0
		for cy_i in mm.size():
			var row_m: String = mm[cy_i]
			for cx_i in row_m.length():
				if row_m[cx_i] == "#":
					occ_x += cx_i + 0.5
					occ_y += cy_i + 0.5
					occ_n += 1.0
		if occ_n > 0.0:
			var want_y := (mm.size() * 0.5 - occ_y / occ_n) * cell * 1.5
			var want_x := ((mm[0] as String).length() * 0.5 - occ_x / occ_n) * cell
			var slack_y := maxf(0.0, bh - rh * k) * 0.5 - 3.0
			var slack_x := maxf(0.0, bw - rw * k) * 0.5 - 3.0
			center.y -= clampf(want_y, -maxf(0.0, slack_y), maxf(0.0, slack_y))
			center.x -= clampf(want_x, -maxf(0.0, slack_x), maxf(0.0, slack_x))
		draw_set_transform(center, total_rot, Vector2.ONE * k)
		draw_texture_rect(icon, Rect2(-Vector2(iw, ih) * 0.5, Vector2(iw, ih)), false, Color(1, 1, 1, 0.96))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var amount: int = m.count_of(it)
	if amount > 1:
		var label := "x%d" % amount
		var lp := rect.position + rect.size - Vector2(50, 5)
		draw_string(UI.font("body"), lp + Vector2(1, 1), label, HORIZONTAL_ALIGNMENT_RIGHT, 44, UI.fs_draw(13), Color(0, 0, 0, 0.9))
		draw_string(UI.font("body"), lp, label, HORIZONTAL_ALIGNMENT_RIGHT, 44, UI.fs_draw(13), UI.INK)
	if dragging:
		draw_rect(rect, Color(1, 1, 1, 0.05))

func _draw_equipment() -> void:
	var w1: Dictionary = {}
	var w2: Dictionary = {}
	var melee: Dictionary = {}
	var armor: Dictionary = {}
	if raid and raid.player:
		w1 = raid.player.weapon
		w2 = raid.player.secondary_weapon
		melee = raid.player.melee_weapon
		armor = raid.player.armor_item
		if armor.is_empty() and not raid.training_mode and Game.armor_id != "":
			armor = Game.item(Game.armor_id)
	else:
		w1 = Game.weapon()
		w2 = Game.secondary()
		melee = Game.melee()
		armor = Game.item(Game.armor_id) if Game.armor_id != "" else {}
	_draw_equip_slot(SLOT_W1, "主武器", w1, "拖入主武器")
	_draw_equip_slot(SLOT_W2, "武器 2", w2, "拖入备用枪")
	_draw_equip_slot(SLOT_ARMOR, "护甲", armor, "拖入护甲")
	_draw_equip_slot(SLOT_MELEE, "近战武器", melee, "拖入近战武器")

	# 快捷使用物品：按背包顺序显示 1/2/3
	draw_rect(SLOT_QUICK, Color(0.035, 0.042, 0.041, 0.95))
	draw_rect(SLOT_QUICK, Color(0.36, 0.33, 0.24, 0.95), false, 2.0)
	for i in 3:
		var r := Rect2(SLOT_QUICK.position + Vector2(i * 178, 0), Vector2(176, 72))
		var qid := ""
		var qcount := 0
		if raid and raid.player:
			qid = str(raid.player.quick_slot_info(i + 1).get("id", ""))
			qcount = int(raid.player.quick_slot_info(i + 1).get("count", 0))
		else:
			qid = Game.quick_slot_id(i + 1)
			if qid != "":
				# 快捷栏只数出击背包里的数量；仓库物品需要先拿进背包。
				for it in Game.backpack:
					if str(it) == qid:
						qcount += 1
		var d := Game.item(qid) if qid != "" else {}
		draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(172, 68)), Color(0.055, 0.065, 0.062, 0.98) if qid != "" else Color(0.03, 0.036, 0.036, 0.9))
		draw_string(UI.font("body"), r.position + Vector2(8, 17), "%d  快捷" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), UI.MUTE)
		# 数量为 0（物品不在背包里）时按空槽显示，不残留图标。
		if qid != "" and qcount > 0:
			var icon := UI.icon(str(d.get("icon", "")))
			if icon:
				var iw: float = icon.get_width()
				var ih: float = icon.get_height()
				var k: float = minf(90.0 / iw, 38.0 / ih)
				draw_texture_rect(icon, Rect2(r.position + Vector2(10, 26) + Vector2((90 - iw * k) * 0.5, (38 - ih * k) * 0.5), Vector2(iw, ih) * k), false, Color.WHITE)
			# 只用图标 + 数量，不放名称。
			draw_string(UI.font("body"), r.position + Vector2(8, 64), "× %d" % qcount, HORIZONTAL_ALIGNMENT_CENTER, 160, UI.fs_draw(13), UI.INK)
		else:
			draw_string(UI.font("body"), r.position + Vector2(12, 42), "空", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(15), UI.MUTE)
			draw_string(UI.font("mono"), r.position + Vector2(12, 59), "拖入消耗品/爆炸物", HORIZONTAL_ALIGNMENT_LEFT, 156, UI.fs_draw(12), UI.MUTE)

func _draw_equip_slot(r: Rect2, tag: String, d: Dictionary, empty_text: String = "拖入装备") -> void:
	# 无限大装备格：不限占格、只认类型；空槽显示类型虚位，有货显示大图标 + 词条。
	var occupied := not d.is_empty()
	draw_rect(r, Color(0.058, 0.068, 0.062, 0.97) if occupied else Color(0.032, 0.038, 0.036, 0.94))
	draw_rect(r, Color(0.52, 0.44, 0.27, 0.95) if occupied else Color(0.32, 0.31, 0.26, 0.9), false, 2.0)
	draw_rect(Rect2(r.position + Vector2(0, 6), Vector2(3, r.size.y - 12)), UI.AMBER_DIM if occupied else Color(0.24, 0.23, 0.19))
	draw_string(UI.font("mono"), r.position + Vector2(10, 20), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(12), UI.AMBER_DIM if occupied else UI.MUTE)
	if not occupied:
		draw_string(UI.font("body"), r.position + Vector2(14, r.size.y * 0.5 + 12), empty_text, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(16), Color(0.45, 0.46, 0.40))
		if not Game.is_touch():
			draw_string(UI.font("body"), r.position + Vector2(14, 89), "双击背包物品也可装备", HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 28, UI.fs_draw(12), UI.MUTE)
		return
	var icon := UI.icon(str(d.get("icon", "")))
	if icon:
		var iw: float = icon.get_width()
		var ih: float = icon.get_height()
		var extra := deg_to_rad(float(d.get("icon_rot", 0.0)))
		var cc := absf(cos(extra))
		var ss := absf(sin(extra))
		var rw: float = iw * cc + ih * ss
		var rh: float = iw * ss + ih * cc
		var k: float = minf(68.0 / maxf(1.0, rw), 68.0 / maxf(1.0, rh))
		var ic := Vector2(r.position.x + 12 + 36, r.position.y + 30 + 38)
		draw_set_transform(ic, extra, Vector2.ONE * k)
		draw_texture_rect(icon, Rect2(-Vector2(iw, ih) * 0.5, Vector2(iw, ih)), false, Color(1, 1, 1, 0.97))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var name_w := r.size.x - 104
	var face := UI.font("body")
	draw_string(face, r.position + Vector2(94, 34), UI.ellipsize(str(d.get("name", "")), face, UI.fs_draw(16), name_w), HORIZONTAL_ALIGNMENT_LEFT, name_w, UI.fs_draw(16), UI.INK)
	var sub := ""
	if typeof(d.get("weapon", null)) == TYPE_DICTIONARY:
		var wp: Dictionary = d["weapon"]
		var wpl := int(wp.get("pellets", 1))
		var wdt := "%d×%d" % [int(wp.get("dmg", 0)), wpl] if wpl > 1 else "%d" % int(wp.get("dmg", 0))
		# 精简格式保证 176px 内放得下：伤害(弹丸×数) · 种类。
		sub = "%s 伤害 · %s" % [wdt, Game.class_label(str(wp.get("class", "pistol")))]
	elif typeof(d.get("melee", null)) == TYPE_DICTIONARY:
		# 副标题宽度有限（176px），扇形角度在挥砍动画里可见，这里只放伤害/范围。
		sub = "%d 伤害 / %.0f 范围" % [int(d["melee"].get("dmg", 0)), float(d["melee"].get("range", 0))]
	elif str(d.get("type", "")) == "armor":
		sub = "护甲 +%d" % int(d.get("armor", 0))
		var aspd := float(d.get("speed_mul", 1.0))
		if not is_equal_approx(aspd, 1.0):
			sub += " / 移速 %+d%%" % int(round((aspd - 1.0) * 100.0))
	# 装备格只显示摘要，完整属性在物品详情中显示。
	var et := str(d.get("effect_text", ""))
	var text_size := UI.fs_draw(11)
	draw_string(face, r.position + Vector2(94, 54), UI.ellipsize(sub, face, text_size, name_w), HORIZONTAL_ALIGNMENT_LEFT, name_w, text_size, UI.MUTE)
	if et != "":
		draw_string(face, r.position + Vector2(94, 74), UI.ellipsize(et, face, text_size, name_w), HORIZONTAL_ALIGNMENT_LEFT, name_w, text_size, UI.GREEN)
	var hint := "仅限当局使用" if str(d.get("id", "")) == "" else ("拖到空格卸下" if Game.is_touch() else "双击 / 右键卸下")
	draw_string(face, r.position + Vector2(94, 97), hint, HORIZONTAL_ALIGNMENT_LEFT, name_w, text_size, UI.MUTE)


func _draw_attach() -> void:
	draw_string(UI.font("body"), Vector2(570, 648), "配件槽 / 12 格", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.fs_draw(13), UI.AMBER)
	_draw_grid(attach_model, A_ORIGIN, A_CELL)
	if attach_unplaced.size() > 0:
		draw_string(UI.font("body"), A_ORIGIN + Vector2(0, A_ROWS * A_CELL + 26), "另有 %d 件配件待摆放" % attach_unplaced.size(), HORIZONTAL_ALIGNMENT_LEFT, 220, UI.fs_draw(12), UI.AMBER)
	var b: Dictionary = attach_model.buffs()
	var tip_font := UI.font("body")
	var tip_size := UI.fs_draw(12)
	var lines := PackedStringArray()
	if b.is_empty():
		lines.append("把配件、弹药带等拖进配件槽。")
	else:
		# 全键汇总（含暴击/穿透概率/护甲%/负重/ADS/近战/噪音/枪种加成），
		# 交给 effect_summary 统一中文命名与正负号，避免逐键手写漏项。
		# 过滤抵消/零值条目，避免「换弹 +0%」这类噪音
		var b2 := {}
		for k in b.keys():
			if absf(float(b[k])) > 0.005:
				b2[k] = b[k]
		var text := Game.effect_summary({"effect": b2}) if not b2.is_empty() else ""
		if text == "":
			text = "配件效果均已相互抵消。"
		# 一行最多 2 个效果，避免长行顶出面板（词条名加长后 3 个可能超宽）。
		var segs := text.split(" / ")
		var idx := 0
		while idx < segs.size():
			var group: Array = []
			for j in mini(2, segs.size() - idx):
				group.append(str(segs[idx + j]))
			lines.append(" / ".join(group))
			idx += 2
	# 放在配件槽网格右侧（网格 570..778），宽 450，最多 15 行（面板底 980）。
	var tx := 790.0
	var ty := 676.0
	var max_lines := mini(lines.size(), 15)
	for li in max_lines:
		var line := str(lines[li])
		if li == max_lines - 1 and lines.size() > max_lines:
			line += "  …"
		draw_string(tip_font, Vector2(tx, ty), line, HORIZONTAL_ALIGNMENT_LEFT, 450.0, tip_size, UI.MUTE)
		ty += 20.0

func _update_hover() -> void:
	hover_model = null
	hover_index = -1
	hover_equip = ""
	var p := _pointer_pos()
	var bi := _item_at(model, L_ORIGIN, L_CELL, p)
	if bi >= 0:
		hover_model = model
		hover_index = bi
		return
	var ri := _item_at(right_model, R_ORIGIN, R_CELL, p)
	if ri >= 0:
		hover_model = right_model
		hover_index = ri
		return
	var ai := _item_at(attach_model, A_ORIGIN, A_CELL, p)
	if ai >= 0:
		hover_model = attach_model
		hover_index = ai
		return
	hover_equip = _equip_slot_at(p)

func _hover_id() -> String:
	if force_tip != "":
		return force_tip
	if hover_model and hover_index >= 0 and hover_index < hover_model.items.size():
		return str(hover_model.items[hover_index].get("id", ""))
	if hover_equip != "":
		if hover_equip == "weapon":
			if raid and raid.player:
				return str(raid.player.weapon.get("id", ""))
			return Game.weapon_id
		if hover_equip == "secondary":
			if raid and raid.player:
				return str(raid.player.secondary_weapon.get("id", ""))
			return ""
		if hover_equip == "melee":
			if raid and raid.player:
				return str(raid.player.melee_weapon.get("id", ""))
			return Game.melee_id
		if hover_equip == "armor":
			if raid and raid.player and not raid.player.armor_item.is_empty():
				return str(raid.player.armor_item.get("id", ""))
			return Game.armor_id
	return ""

func _draw_tooltip(id: String) -> void:
	if id == "":
		return
	var d := Game.item(id)
	if d.is_empty():
		return
	var p := _pointer_pos()
	var w := 440.0
	var body := UI.font("body")
	var sec := UI.tooltip_sections(d)
	var summary: String = sec["summary"]
	var desc := str(sec["desc"])
	var et := str(sec["et"])
	var sum_lines := _wrap_text(summary, w - 30.0, body, 13)
	var et_lines := _wrap_text("◆ " + et, w - 30.0, body, 13) if et != "" else PackedStringArray()
	var desc_lines := _wrap_text(desc, w - 30.0, body, 12)
	var h := 78.0 + (sum_lines.size() + et_lines.size()) * 23.0 + (desc_lines.size() * 21.0 if desc != "" else 0.0)
	h = minf(h, 1030.0)
	var pos := p + Vector2(18, 18)
	pos.x = clampf(pos.x, 12.0, maxf(12.0, 1900.0 - w))
	if pos.y + h > 1050.0:
		pos.y = p.y - h - 12.0
	pos.y = clampf(pos.y, 12.0, maxf(12.0, 1050.0 - h))
	draw_rect(Rect2(pos, Vector2(w, h)), Color(0.015, 0.02, 0.02, 0.98))
	draw_rect(Rect2(pos, Vector2(w, h)), Game.rarity_color(str(d.get("rarity", "common"))) * Color(1, 1, 1, 0.8), false, 1.0)
	draw_string(body, pos + Vector2(14, 28), str(sec["title"]), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(20), UI.INK)
	draw_string(UI.font("mono"), pos + Vector2(14, 50), str(sec["tline"]), HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(11), UI.MUTE)
	var y := pos.y + 78.0
	for line in sum_lines:
		draw_string(body, Vector2(pos.x + 14, y), line, HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(13), UI.AMBER)
		y += 23.0
	for line in et_lines:
		# 专属/特殊效果：独立一行，亮橙醒目。
		draw_string(body, Vector2(pos.x + 14, y), line, HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(13), Color(1.0, 0.66, 0.22))
		y += 23.0
	y += 4.0
	for line in desc_lines:
		draw_string(body, Vector2(pos.x + 14, y), line, HORIZONTAL_ALIGNMENT_LEFT, w - 28, UI.fs_draw(12), Color(0.78, 0.77, 0.70))
		y += 21.0

func _wrap_text(text: String, width: float, font: Font, font_size: int) -> PackedStringArray:
	var out := PackedStringArray()
	if text.is_empty():
		return out
	# 换行量宽必须用实际绘制字号，否则每行会多塞字、被 draw_string 的 width 裁掉。
	var draw_size := UI.fs_draw(font_size)
	for block in text.split("\n"):
		var cur := ""
		for ch in str(block):
			var test := cur + ch
			if cur != "" and font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, draw_size).x > width:
				# 效果串用 " / " 分段，优先在段边界换行，别把「弹匣 +25%」从中间劈开。
				var cut := cur.rfind(" / ")
				if cut >= 8:
					out.append(cur.substr(0, cut))
					cur = cur.substr(cut + 3) + ch
				else:
					out.append(cur)
					cur = ch
			else:
				cur = test
		if cur != "":
			out.append(cur)
	return out

func _summary(d: Dictionary) -> String:
	return UI.item_summary(d)

func _summary_impl_unused(d: Dictionary) -> String:
	if typeof(d.get("weapon", null)) == TYPE_DICTIONARY:
		var w: Dictionary = d["weapon"]
		var sp := "∞" if int(w.get("mags", -1)) < 0 else str(int(w.get("mags", 0)))
		var pl := int(w.get("pellets", 1))
		var dtxt := "%d×%d 伤害" % [int(w.get("dmg", 0)), pl] if pl > 1 else "%d 伤害" % int(w.get("dmg", 0))
		return "%s / 弹匣 %d / 射速 %d / 备用 %s" % [dtxt, int(w.get("mag", 0)), int(w.get("rpm", 0)), sp]
	if typeof(d.get("melee", null)) == TYPE_DICTIONARY:
		var m: Dictionary = d["melee"]
		var mtxt := "伤害 %d / 范围 %.0f / 扇形 %.0f°" % [int(m.get("dmg", 0)), float(m.get("range", 0)), float(m.get("arc", 0))]
		var met := str(d.get("effect_text", ""))
		return mtxt + (" / " + met if met != "" else "")
	if str(d.get("type", "")) == "armor":
		var parts: Array = ["护甲 +%d" % int(d.get("armor", 0))]
		var sm := float(d.get("speed_mul", 1.0))
		if not is_equal_approx(sm, 1.0):
			parts.append("移速 %+d%%" % int(round((sm - 1.0) * 100.0)))
		var hb := float(d.get("heal_bonus", 0.0))
		if hb > 0.0:
			parts.append("治疗效果 +%d%%" % int(round(hb * 100.0)))
		var et := str(d.get("effect_text", ""))
		if et != "":
			parts.append(et)
		return " / ".join(parts)
	if str(d.get("type", "")) == "buff":
		return Game.effect_summary(d) if Game.effect_summary(d) != "" else "背包增益"
	if str(d.get("type", "")) == "med" or str(d.get("type", "")) == "stim" or str(d.get("type", "")) == "explosive":
		return str(d.get("use_text", Game.type_name(str(d.get("type", "")))))
	return ""
