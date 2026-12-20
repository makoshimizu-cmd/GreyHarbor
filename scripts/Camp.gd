extends Control
## 营地：整备、仓库、补给站与出击。 

var main: Node

var _stash_preview: Control
var _scrap_labels: Array[Label] = []
var _stat_label: Label
var _stash_count_label: Label
var _medkit_label: Label
var _stim_label: Label
var _diff_buttons: Array[Button] = []
var _toast_label: Label
var _shop_layer: Control
var _shop_stock_model: InventoryModel
var _shop_bag_model: InventoryModel
var _shop_bag_grid: Control
var _shop_stock_grid: Control
var _npc_layer: Control
var _npc_selected := ""
var _upgrade_layer: Control
var _side_layer: Control
var _side_scroll: ScrollContainer
var _side_slot := 0
var _side_item_detail := ""
var _craft_layer: Control
var _craft_status := ""
var _side_sel: Array = []       # 支线手选提交物：[{"src": "bag"/"stash", "id": ...}]
var _shop_vendor := ""
var _vendor_scrap_label: Label
var _modal: Control
var _rebuild_queued := false
var inventory_ui: Control
var _camp_drag_slot := ""
var _camp_drag_item: Dictionary = {}
var _camp_drag_ghost: Control
var _equip_rows: Dictionary = {}
var _equip_tip: Panel
var _backdrops: Array[Control] = []

func _ready() -> void:
	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.45)
	Sfx.music("camp", -11.0)
	if not Game.last_result.is_empty():
		call_deferred("_show_result")
	var args := OS.get_cmdline_user_args()
	if args.has("--shop"):
		await get_tree().create_timer(0.25).timeout
		_open_shop("rina")  # 普通补给站已删除，调试默认打开联络人商店
	elif args.has("--stacktest"):
		# 同 id 多件堆叠回归：3 件绷带拖 1 件入包，其余 2 件必须还在仓库。
		await get_tree().create_timer(0.3).timeout
		Game.stash = ["md_bandage", "md_bandage", "md_bandage"]
		Game.sync_stash_layout()
		Game.backpack = []
		Game.sync_backpack_layout()
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var ui = inventory_ui
		print("STACK ids_before=", ui._right_all_ids())
		var pm0 = ui._stash_pages[0]
		var sidx := -1
		for i in pm0.items.size():
			if str(pm0.items[i].get("id", "")) == "md_bandage":
				sidx = i
				break
		ui.drag_kind = "right"
		ui.drag_model = pm0
		ui.drag_index = sidx
		ui.drag_item = pm0.items[sidx].duplicate(true)
		ui.drag_rot = 0
		ui._drop_to_bag(Vector2i(0, 0))
		await get_tree().create_timer(0.2).timeout
		print("STACK after_drag stash_n=", Game.stash.size(), " bag_n=", Game.backpack.count("md_bandage"), " page_left=", ui._stash_pages[0].count_of(ui._stash_pages[0].items[sidx]))
		ui._switch_stash_page(1)
		await get_tree().create_timer(0.2).timeout
		print("STACK after_pageswitch stash_n=", Game.stash.size())
		ui.close()
		await get_tree().create_timer(0.2).timeout
		print("STACK after_close stash_n=", Game.stash.size(), " ids=", Game.stash)
		# —— 堆叠合并场景：背包2 + 仓库2，从仓库拖1到背包堆上 → 3+1 ——
		Game.stash = ["md_bandage", "md_bandage"]
		Game.sync_stash_layout()
		Game.backpack = ["md_bandage", "md_bandage"]
		Game.sync_backpack_layout()
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		ui = inventory_ui
		var pm1 = ui._stash_pages[0]
		var sidx1 := -1
		for i in pm1.items.size():
			if str(pm1.items[i].get("id", "")) == "md_bandage":
				sidx1 = i
				break
		ui.drag_kind = "right"
		ui.drag_model = pm1
		ui.drag_index = sidx1
		ui.drag_item = pm1.items[sidx1].duplicate(true)
		ui.drag_rot = 0
		ui._drop_to_bag(Vector2i(0, 0))   # 拖到背包堆所在格（占位格，考验合并优先）
		await get_tree().create_timer(0.2).timeout
		var bag_stack := 0
		for it in ui.model.items:
			if str(it.get("id", "")) == "md_bandage":
				bag_stack += ui.model.count_of(it)
		print("STACK_MERGE bag_total=", bag_stack, "(期望3) stash_n=", Game.stash.size(), "(期望1)")
		ui.close()
		await get_tree().create_timer(0.2).timeout
	elif args.has("--tiphover"):
		# 悬停主界面仓库预览里的物品，用于 tooltip 截图对比。
		await get_tree().create_timer(0.4).timeout
		get_viewport().warp_mouse(Vector2(700, 300))
	elif args.has("--seltest"):
		# 混合库存手选提交：背包 [配件, 枪, 配件]、仓库 [杂物, 配件, 医疗, 配件]，
		# 手选背包第2件 + 仓库第1件 → 两件都精确扣除，其余原样保留。
		await get_tree().create_timer(0.3).timeout
		Game.stash = ["gold_watch", "ac_laser_pointer", "md_bandage", "ac_laser_pointer"]
		Game.backpack = ["ac_laser_pointer", "w_ak", "ac_laser_pointer"]
		Game.sync_stash_layout()
		Game.side_state()["spec"] = {"type": "collect_cat", "cat": "buff", "target": 2, "scrap": 60, "exp": 50}
		Game.side_state()["accepted"] = true
		Game.side_state()["progress"] = 0
		_open_side()
		await get_tree().create_timer(0.3).timeout
		var cands: Array = _side_candidates("buff")
		var cand_desc: Array = []
		for e in cands:
			cand_desc.append(str(e.get("src")) + "#" + str(e.get("idx")))
		print("SELTEST candidates=", cand_desc, " (期望 bag#0 bag#2 stash#1 stash#3)")
		_side_toggle_sel(cands[1])   # 背包 idx2
		_side_toggle_sel(cands[2])   # 仓库 idx1
		var r: Dictionary = Game.side_claim(_side_sel)
		print("SELTEST claimed=", not r.is_empty(), " (混合库存应成功)")
		print("SELTEST bag_left=", Game.backpack, " (期望 [w_ak])")
		print("SELTEST stash_left=", Game.stash, " (期望 [gold_watch, md_bandage, ac_laser_pointer])")
		_close_side()
		await get_tree().create_timer(0.2).timeout
	elif args.has("--cycletest"):
		# 仓库持久化压测：反复开关/互拖/切页，断言每种物品总量守恒（防复制/丢失回归）
		await get_tree().create_timer(0.3).timeout
		var all_ok := true
		for cycle in 5:
			Game.stash = ["md_bandage", "md_bandage", "md_bandage", "stim", "w_ak"]
			Game.backpack = ["md_bandage", "stim", "w_svd"]
			Game.sync_stash_layout()
			Game.sync_backpack_layout()
			_open_storage()
			await get_tree().create_timer(0.25).timeout
			var ui = inventory_ui
			var moved := false
			for pi in 3:
				var pm = ui._stash_pages[pi]
				for i in pm.items.size():
					if str(pm.items[i].get("id", "")) == "md_bandage":
						ui.drag_kind = "right"
						ui.drag_model = pm
						ui.drag_index = i
						ui.drag_item = pm.items[i].duplicate(true)
						ui.drag_rot = 0
						ui._drop_to_bag(Vector2i(0, 0))
						moved = true
						break
				if moved:
					break
			for i in ui.model.items.size():
				if str(ui.model.items[i].get("id", "")) == "w_svd":
					ui.drag_kind = "bag"
					ui.drag_model = ui.model
					ui.drag_index = i
					ui.drag_item = ui.model.items[i].duplicate(true)
					ui.drag_rot = 0
					ui._drop_to_right(Vector2i(0, 0))
					break
			for pi in 3:
				ui._switch_stash_page(pi)
			ui.close()
			await get_tree().create_timer(0.2).timeout
			var counts := {}
			for gid in Game.stash:
				counts[gid] = int(counts.get(gid, 0)) + 1
			for gid in Game.backpack:
				counts[gid] = int(counts.get(gid, 0)) + 1
			var want := {"md_bandage": 4, "stim": 2, "w_ak": 1, "w_svd": 1}
			for k in want:
				if int(counts.get(k, 0)) != int(want[k]):
					all_ok = false
					print("CYCLE_FAIL cycle=", cycle, " ", k, " got=", counts.get(k, 0), " want=", want[k])
		print("CYCLE_RESULT ok=", all_ok)
	elif args.has("--unequiptest"):
		# 右键卸下装备守恒测试：装备→仓库页，无弹回/无丢失
		await get_tree().create_timer(0.35).timeout
		_open_storage()
		await get_tree().create_timer(0.4).timeout
		var ui = inventory_ui
		var total_before := Game.stash.size() + Game.backpack.size()
		print("UNEQ before weapon=", Game.weapon_id, " secondary=", Game.secondary_id, " stash=", Game.stash.size(), " ui=", ui.visible)
		ui._unequip_equip_cell("weapon")
		await get_tree().create_timer(0.2).timeout
		var in_page := false
		for it in ui.right_model.items:
			if str(it.get("id", "")) == "w_heat_ray":
				in_page = true
		print("UNEQ after weapon_id=", Game.weapon_id, " stash=", Game.stash.size(), " in_page=", in_page, " ui_still_open=", ui.visible)
		ui._unequip_equip_cell("melee")
		await get_tree().create_timer(0.2).timeout
		var total_after := Game.stash.size() + Game.backpack.size()
		print("UNEQ total ", total_before, " -> ", total_after, " ui_open=", ui.visible)
		ui.close()
		await get_tree().create_timer(0.2).timeout
		print("UNEQ closed stash=", Game.stash.size())
	elif args.has("--pageprobe"):
		await get_tree().create_timer(0.35).timeout
		_open_storage()
		await get_tree().create_timer(0.4).timeout
		var ui0 = inventory_ui
		print("PP open ", Game.stash.size())
		for pi in 3:
			var sc := 0
			var ic := 0
			for it in ui0._stash_pages[pi].items:
				sc += ui0._stash_pages[pi].count_of(it)
				ic += 1
			print("PP page", pi + 1, " items=", ic, " sum=", sc)
		print("PP overflow ", ui0.right_unplaced.size(), " allids=", ui0._right_all_ids().size())
		ui0._switch_stash_page(1)
		await get_tree().create_timer(0.2).timeout
		ui0._switch_stash_page(2)
		await get_tree().create_timer(0.2).timeout
		ui0._switch_stash_page(0)
		await get_tree().create_timer(0.2).timeout
		print("PP after_3_switches ", Game.stash.size())
		ui0.close()
		await get_tree().create_timer(0.2).timeout
		print("PP after_close ", Game.stash.size())
	elif args.has("--stashids"):
		# 仓库分页诊断：打印三页物品与切换后的页面内容
		await get_tree().create_timer(0.35).timeout
		_open_storage()
		await get_tree().create_timer(0.4).timeout
		var ui = inventory_ui
		print("STASH_SIZE_OPEN ", Game.stash.size())
		var sc := 0
		for pi in 3:
			for it in ui._stash_pages[pi].items:
				sc += ui._stash_pages[pi].count_of(it)
		print("PAGES_SUM_COUNTS ", sc, " page_items=", ui._stash_pages[0].items.size() + ui._stash_pages[1].items.size() + ui._stash_pages[2].items.size())
		for pi in 3:
			var ids: Array = []
			for it in ui._stash_pages[pi].items:
				ids.append(str(it.get("id", "")) + "x" + str(ui._stash_pages[pi].count_of(it)))
			print("PAGE ", pi + 1, " ", ids)
		ui._switch_stash_page(2)
		await get_tree().create_timer(0.2).timeout
		var ids3: Array = []
		for it in ui.right_model.items:
			ids3.append(str(it.get("id", "")))
		print("PAGE3_AFTER_SWITCH ", ids3)
		ui.close()
	elif args.has("--tipstorage"):
		# 打开完整仓库并悬停到仓库第一格物品上（tooltip 对比截图用）。
		await get_tree().create_timer(0.35).timeout
		_open_storage()
		await get_tree().create_timer(0.4).timeout
		get_viewport().warp_mouse(Vector2(1230, 340))
	elif args.has("--storage"):
		await get_tree().create_timer(0.25).timeout
		_open_storage()
	elif args.has("--npc"):
		await get_tree().create_timer(0.3).timeout
		_open_npcs()
	elif args.has("--upgrades"):
		await get_tree().create_timer(0.3).timeout
		_open_upgrades()
	elif args.has("--side"):
		await get_tree().create_timer(0.3).timeout
		# 调试：固定为同类收集并自动接取，直接展示手选提交区。
		Game.side_state()
		Game.side_state()["spec"] = {"type": "collect_cat", "cat": "buff", "target": 2, "scrap": 85}
		_open_side()
		Game.side_accept()
		call_deferred("_rebuild_side_layer")
		# 自动验证手选提交：自动挑选 2 件 → 领取 → 校验扣除与奖励。
		await get_tree().create_timer(0.3).timeout
		_side_autopick()
		await get_tree().create_timer(0.2).timeout
		var s0 := Game.scrap
		var bag0 := Game.backpack.size()
		var st0 := Game.stash.size()
		var r := Game.side_claim(_side_sel)
		print("SIDE_PICK_TEST claim=", ("fail" if r.is_empty() else "scrap=%d" % int(r.get("scrap", 0))),
			" scrap=", s0, "->", Game.scrap, " bag=", bag0, "->", Game.backpack.size(),
			" stash=", st0, "->", Game.stash.size(), " done=", Game.side_done_count())
		Game.wipe_save()
	elif args.has("--iconrot"):
		for gid in ["w_heat_sword", "w_vibro_blade", "w_club", "w_machete", "w_crowbar", "md_bandage"]:
			Game.stash.append(gid)
		await get_tree().create_timer(0.3).timeout
		_open_storage()
	elif args.has("--shopsignal"):
		await get_tree().create_timer(0.3).timeout
		_open_shop("rina")
		await get_tree().create_timer(0.25).timeout
		for c in _shop_layer.find_children("*", "Button", true, false):
			if str(c.text) == "X":
				c.pressed.emit()
				break
		await get_tree().create_timer(0.2).timeout
		print("SHOP_SIGNAL_CLOSE ", _shop_layer == null)
		_open_npcs()
		await get_tree().create_timer(0.25).timeout
		for c in _npc_layer.find_children("*", "Button", true, false):
			if str(c.text) == "X":
				c.pressed.emit()
				break
		await get_tree().create_timer(0.2).timeout
		print("NPC_SIGNAL_CLOSE ", _npc_layer == null)
	elif args.has("--sameid"):
		await get_tree().create_timer(0.3).timeout
		# 同 ID 场景：已装备 w_ak/w_machete，仓库与背包各还有一件同名重复件。
		Game.weapon_id = "w_ak"
		Game.melee_id = "w_machete"
		Game.stash = ["w_ak", "w_ak", "ar_vest"]
		Game.backpack = ["w_machete", "w_ak"]
		Game.vendor_scrap["rina"] = 500
		var s0 := Game.scrap
		var ok_sell_stash := Game.sell_at(1)
		var w_after_stash: String = Game.weapon_id
		var ok_sell_bag := Game.sell_backpack_id("w_machete")
		var m_after_bag: String = Game.melee_id
		var ok_sell_vendor := Game.sell_to_vendor("rina", "w_ak")
		var ok_sell_bag_vendor := Game.sell_backpack_to_vendor("rina", "w_ak")
		print("SAMEID_TEST sell_stash=", ok_sell_stash, " weapon_keep=", w_after_stash == "w_ak",
			" sell_bag=", ok_sell_bag, " melee_keep=", m_after_bag == "w_machete",
			" sell_vendor=", ok_sell_vendor, " sell_bag_vendor=", ok_sell_bag_vendor,
			" scrap=", s0, "->", Game.scrap, " stash_left=", Game.stash.size(), " bag_left=", Game.backpack.size())
	elif args.has("--sameidui"):
		await get_tree().create_timer(0.3).timeout
		# 界面层同 ID 复现：已装备 w_ak，背包再放一件 w_ak。
		Game.weapon_id = "w_ak"
		Game.melee_id = "w_machete"
		Game.backpack = ["w_ak", "w_machete"]
		Game.stash = ["w_ak"]
		Game.vendor_scrap["rina"] = 500
		_open_shop("rina")
		await get_tree().create_timer(0.25).timeout
		var ui_idx := -1
		for i in _shop_bag_model.items.size():
			if str(_shop_bag_model.items[i].get("id", "")) == "w_ak":
				ui_idx = i
				break
		var before_bag := Game.backpack.count("w_ak")
		var before_vendor := Game.vendor_scrap_of("rina")
		var ui_ok := ui_idx >= 0
		if ui_ok:
			_shop_bag_sell_at(ui_idx)
		await get_tree().create_timer(0.25).timeout
		print("SAMEID_UI ui_item=", ui_ok, " bag_before=", before_bag,
			" bag_after=", Game.backpack.count("w_ak"), " weapon_keep=", Game.weapon_id == "w_ak",
			" vendor=", before_vendor, "->", Game.vendor_scrap_of("rina"),
			" shop_buyback=", _shop_stock_model.items.filter(func(x): return str(x.get("id")) == "w_ak" and bool(x.get("buyback", false))).size())
		_close_shop()
	elif args.has("--sameiddrag"):
		await get_tree().create_timer(0.3).timeout
		Game.weapon_id = "w_ak"
		Game.backpack = ["w_ak", "w_machete"]
		Game.stash = ["w_ak"]
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		var di := -1
		for i in inventory_ui.model.items.size():
			if str(inventory_ui.model.items[i].get("id", "")) == "w_ak":
				di = i
				break
		var before := Game.backpack.count("w_ak")
		var ok := di >= 0
		if ok:
			inventory_ui.drag_model = inventory_ui.model
			inventory_ui.drag_kind = "bag"
			inventory_ui.drag_index = di
			inventory_ui.drag_item = inventory_ui.model.items[di].duplicate(true)
			# 仓库界面已无出售区，同 ID 出售统一走背包出售接口。
			Game.sell_backpack_id("w_ak")
		await get_tree().create_timer(0.25).timeout
		print("SAMEID_DRAG item=", ok, " bag=", before, "->", Game.backpack.count("w_ak"),
			" weapon_keep=", Game.weapon_id == "w_ak", " scrap=", Game.scrap)
		inventory_ui.close()
	elif args.has("--sidetest"):
		await get_tree().create_timer(0.3).timeout
		Game.side_state()
		Game.side_state()["spec"] = {"type": "kill", "target_type": "walker", "target": 12, "scrap": 70}
		Game.side_accept()
		for i in 40:
			Game.quest_event("kill", 1, "walker")
		var sp := Game.side_progress()
		var sc := Game.side_complete()
		var r := Game.side_claim()
		print("SIDE_TEST prog=", sp, " complete=", sc, " claim=", ("fail" if r.is_empty() else "scrap=%d" % int(r.get("scrap", 0))),
			" done=", Game.side_done_count(), " new_type=", str(Game.side_spec().get("type", "")), " accepted=", Game.side_accepted())
		Game.wipe_save()
	elif args.has("--masterytest"):
		await get_tree().create_timer(0.3).timeout
		var l0 := Game.weapon_level("smg")
		Game.add_weapon_exp("smg", 300)
		Game.add_weapon_exp("sniper", 700)
		var e0 := Game.explore_level()
		Game.add_explore_exp(1000)
		print("MASTERY_TEST smg=", l0, "->", Game.weapon_level("smg"), " sniper=700exp->Lv", Game.weapon_level("sniper"),
			" explore=", e0, "->", Game.explore_level(),
			" smg_bonuses=", Game.mastery_bonuses("smg"), " e_bonuses=", Game.explore_bonuses())
		Game.wipe_save()
	elif args.has("--shopsync"):
		await get_tree().create_timer(0.3).timeout
		_shop_vendor = "rina"
		_open_shop("rina")
		await get_tree().create_timer(0.25).timeout
		var before := 0
		for it in _shop_bag_model.items:
			if str(it.get("id", "")) == "medkit":
				before += _shop_bag_model.count_of(it)
		Game.backpack.erase("medkit")
		_refresh_shop()
		await get_tree().create_timer(0.25).timeout
		var after := 0
		for it in _shop_bag_model.items:
			if str(it.get("id", "")) == "medkit":
				after += _shop_bag_model.count_of(it)
		print("SHOP_SYNC before=", before, " after=", after, " bag=", Game.backpack.count("medkit"))
	elif args.has("--shoptest"):
		await get_tree().create_timer(0.3).timeout
		_shop_vendor = "rina"
		_open_shop("rina")
		await get_tree().create_timer(0.25).timeout
		var before_scrap := Game.scrap
		var before_bag := Game.backpack.size()
		_buy("w_m1911")
		await get_tree().create_timer(0.25).timeout
		print("SHOP_BUY scrap=", before_scrap, "->", Game.scrap, " bag=", before_bag, "->", Game.backpack.size())
		var before_vendor := Game.vendor_scrap_of("rina")
		var sell_idx := -1
		for i in _shop_bag_model.items.size():
			if str(_shop_bag_model.items[i].get("id", "")) == "medkit":
				sell_idx = i
				break
		_shop_bag_sell_at(sell_idx)
		await get_tree().create_timer(0.25).timeout
		print("SHOP_SELL vendor=", before_vendor, "->", Game.vendor_scrap_of("rina"), " scrap=", Game.scrap)
		var buy_idx := -1
		for i in _shop_stock_model.items.size():
			if str(_shop_stock_model.items[i].get("id", "")) == "medkit" and bool(_shop_stock_model.items[i].get("buyback", false)):
				buy_idx = i
				break
		var before_buy := Game.scrap
		Game.scrap += 1000
		_shop_buyback_from_stock(buy_idx)
		await get_tree().create_timer(0.25).timeout
		print("SHOP_BUYBACK scrap=", before_buy, "->", Game.scrap, " bag_has=", Game.backpack.has("medkit"))
	elif args.has("--shopexit"):
		await get_tree().create_timer(0.3).timeout
		_shop_vendor = "rina"
		_open_shop("rina")
		await get_tree().create_timer(0.25).timeout
		var si := -1
		for i in _shop_bag_model.items.size():
			if str(_shop_bag_model.items[i].get("id", "")) == "medkit":
				si = i
				break
		_shop_bag_sell_at(si)
		await get_tree().create_timer(0.2).timeout
		_close_shop()
		await get_tree().create_timer(0.2).timeout
		print("SHOP_EXIT sold_in_bag=", Game.backpack.has("medkit"), " stock_cleared=", _shop_stock_model == null)
		_open_shop("rina")
		await get_tree().create_timer(0.25).timeout
		var buybacks := 0
		for it in _shop_stock_model.items:
			if bool(it.get("buyback", false)):
				buybacks += 1
		print("SHOP_EXIT reopened_buybacks=", buybacks)
	elif args.has("--shopsold"):
		await get_tree().create_timer(0.3).timeout
		_shop_vendor = "rina"
		_open_shop("rina")
		await get_tree().create_timer(0.3).timeout
		var sell_idx := -1
		for i in _shop_bag_model.items.size():
			if str(_shop_bag_model.items[i].get("id", "")) == "medkit":
				sell_idx = i
				break
		_shop_bag_sell_at(sell_idx)
		await get_tree().create_timer(0.2).timeout
		var sold_entry := {}
		for it in _shop_stock_model.items:
			if str(it.get("id", "")) == "medkit" and bool(it.get("buyback", false)):
				sold_entry = it
				break
		print("SHOP_SOLD_TO_MERCHANT ", sold_entry)
	elif args.has("--questconsume"):
		await get_tree().create_timer(0.3).timeout
		Game.stash.append("medkit")
		Game.stash.append("medkit")
		var accepted := Game.accept_quest("miyu")
		var prog := Game.quest_progress("miyu")
		var claimed := Game.claim_quest("miyu")
		print("QUEST_CONSUME accepted=", accepted, " progress=", prog, " claimed=", not claimed.is_empty(), " medkit_left=", Game.collect_count("medkit"))
	elif args.has("--npcshop"):
		await get_tree().create_timer(0.3).timeout
		_npc_selected = "rina"
		_open_npcs()
		await get_tree().create_timer(0.2).timeout
		_open_shop("rina")
	elif args.has("--questunlock"):
		await get_tree().create_timer(0.3).timeout
		for step in 2:
			Game.accept_quest("rina")
			Game.quest_event("kill" if step == 0 else "extract", 8 if step == 0 else 1)
			Game.claim_quest("rina")
		print("QUEST_UNLOCK rep=", Game.reputation, " lucia=", Game.npc_unlocked("lucia"))
		_npc_selected = "lucia"
		_open_npcs()
	elif args.has("--questprogress"):
		await get_tree().create_timer(0.3).timeout
		Game.accept_quest("rina")
		Game.quest_event("kill", 5)
		_npc_selected = "rina"
		_open_npcs()
	elif args.has("--uniquerate"):
		var hits := 0
		for i in 20:
			Game.vendor_unique_stock.erase("rina")
			if not Game.vendor_uniques("rina").is_empty():
				hits += 1
		Game.vendor_unique_stock.erase("rina")
		print("UNIQUE_RATE hits=", hits, "/20")
	elif args.has("--samew"):
		Game.weapon_id = "w_ak"
		Game.secondary_id = "w_ak"
		print("SAMEW secondary_dict=", Game.secondary())
		print("SAMEW before weapon=", Game.weapon_id)
		Game.secondary_id = ""
		Game.equip_secondary("w_ak")
		print("SAMEW equip_secondary=", Game.secondary_id)
		Game.secondary_id = "w_ak"
		print("SAMEW manual_state=", Game.secondary())
	elif args.has("--toasttest"):
		Game.armor_id = "ar_vest"
		Game.stash = []
		Game.stash_layout = []
		Game.scrap = 500
		_rebuild_now()
		await get_tree().create_timer(0.25).timeout
		_drop_equip_to_stash("armor")
		await get_tree().create_timer(2.2).timeout
		print("TOASTTEST armor=", Game.armor_id, " stash=", Game.stash, " toast_valid=", _toast_label != null and is_instance_valid(_toast_label))
	elif args.has("--shoplayout"):
		Game.stash = ["dot_sight", "medkit", "gold_watch"]
		Game.stash_layout = [
			{"id": "dot_sight", "x": 5, "y": 6, "rot": 1, "count": 1},
			{"id": "medkit", "x": 1, "y": 1, "rot": 0, "count": 1},
			{"id": "gold_watch", "x": 8, "y": 2, "rot": 0, "count": 1},
		]
		Game.scrap = 500
		_shop_vendor = "rina"
		_open_shop("rina")
		await get_tree().create_timer(0.25).timeout
		_buy("medkit")
		await get_tree().create_timer(0.25).timeout
		var kept := {}
		for e in Game.stash_layout:
			if str(e.get("id", "")) == "dot_sight":
				kept = e
		print("SHOP_LAYOUT dot=", kept, " stash_layout_count=", Game.stash_layout.size())
	elif args.has("--oldgeartest"):
		Game.weapon_id = "w_ak"
		Game.secondary_id = ""
		Game.stash = ["w_ak", "w_m1911"]
		Game.stash_layout = []
		_rebuild_now()
		await get_tree().create_timer(0.25).timeout
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		var idx := -1
		for i in inventory_ui.right_model.items.size():
			if str(inventory_ui.right_model.items[i].get("id", "")) == "w_m1911":
				idx = i
				break
		inventory_ui.drag_kind = "right"
		inventory_ui.drag_model = inventory_ui.right_model
		inventory_ui.drag_index = idx
		inventory_ui.drag_item = inventory_ui.right_model.items[idx].duplicate(true)
		inventory_ui.drag_rot = 0
		inventory_ui._drop_to_equip("weapon")
		await get_tree().create_timer(0.2).timeout
		print("OLDGEAR weapon=", Game.weapon_id, " ak_count=", Game.stash.count("w_ak"), " stash=", Game.stash)
	elif args.has("--stackrollback"):
		var m := InventoryModel.new(2, 2)
		m.place("medkit", 0, 0, 0, 2)
		var ok := m.auto_place("medkit", 0, 2)
		print("STACK_ROLLBACK ok=", ok, " count=", m.count_of(m.items[0]), " items=", m.items.size())
	elif args.has("--stashunload"):
		Game.armor_id = "ar_vest"
		Game.stash = []
		for i in 96:
			Game.stash.append("ac_grip_tape")
		print("STASH_FULL can=", Game.can_add_to_stash("ar_vest"))
		_drop_equip_to_stash("armor")
		print("STASH_UNLOAD armor=", Game.armor_id, " stash=", Game.stash.size())
	elif args.has("--quickcycle"):
		Game.backpack = ["medkit", "stim"]
		Game.stash = []
		Game.quick_slots = ["", "", ""]
		_rebuild_now()
		await get_tree().create_timer(0.2).timeout
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		inventory_ui._cycle_quick(1)
		print("QUICK_CYCLE one=", Game.quick_slot_id(1))
		inventory_ui._cycle_quick(1)
		print("QUICK_CYCLE two=", Game.quick_slot_id(1))
		inventory_ui._clear_quick(1)
		print("QUICK_CYCLE clear=", Game.quick_slot_id(1))
	elif args.has("--solodrop"):
		Game.weapon_id = "w_ak"
		Game.secondary_id = ""
		Game.melee_id = "w_machete"
		Game.armor_id = "ar_vest"
		Game.stash = []
		_rebuild_now()
		await get_tree().create_timer(0.2).timeout
		_drop_equip_to_stash("weapon")
		await get_tree().create_timer(0.2).timeout
		print("SOLO_DROP weapon=", Game.weapon_id, " stash=", Game.stash)
		_drop_equip_to_stash("melee")
		await get_tree().create_timer(0.2).timeout
		print("SOLO_DROP melee=", Game.melee_id, " stash=", Game.stash)
	elif args.has("--stackload"):
		# 堆叠上限实测：医疗 3、护甲修复 3（consumable）、杂物 5（STACK_MAX_BY_TYPE）
		Game.backpack = ["medkit", "medkit", "medkit", "medkit", "medkit",
			"armor_pad", "armor_pad", "armor_pad", "armor_pad",
			"ac_barbed_wire", "ac_barbed_wire", "ac_barbed_wire", "ac_barbed_wire", "ac_barbed_wire", "ac_barbed_wire", "ac_barbed_wire"]
		Game.backpack_layout = []
		Game.stash_layout = []
		Game.quick_slots = ["", "", ""]
		_rebuild_now()
		await get_tree().create_timer(0.3).timeout
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var counts := []
		var pad_counts := []
		var junk_counts := []
		for it in inventory_ui.model.items:
			var iid := str(it.get("id", ""))
			if iid == "medkit":
				counts.append(inventory_ui.model.count_of(it))
			elif iid == "armor_pad":
				pad_counts.append(inventory_ui.model.count_of(it))
			elif iid == "ac_barbed_wire":
				junk_counts.append(inventory_ui.model.count_of(it))
		print("STACK_LOAD med=", counts, " (应[3,2]) pad=", pad_counts, " (应[3,1]) junk=", junk_counts, " (应[5,2]) ids=", Game.backpack.size())
		print("QUICK_ANY medkit_to_3=", Game.assign_quick(3, "medkit"), " grenade_to_1=", Game.assign_quick(1, "ex_grenade"))
		inventory_ui.close()
		await get_tree().create_timer(0.35).timeout
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var reopen := []
		var reopen_junk := []
		for it in inventory_ui.model.items:
			var iid2 := str(it.get("id", ""))
			if iid2 == "medkit":
				reopen.append(inventory_ui.model.count_of(it))
			elif iid2 == "ac_barbed_wire":
				reopen_junk.append(inventory_ui.model.count_of(it))
		print("STACK_REOPEN med=", reopen, " junk=", reopen_junk, " ids=", Game.backpack.size())
	elif args.has("--layoutcheck"):
		Game.backpack = ["ac_ap_pack"]
		Game.backpack_layout = []
		Game.attachments = ["ac_ap_pack"]
		Game.attachment_layout = []
		_rebuild_now()
		await get_tree().create_timer(0.3).timeout
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var bi := -1
		for i in inventory_ui.model.items.size():
			if str(inventory_ui.model.items[i].get("id", "")) == "ac_ap_pack":
				bi = i
				break
		if bi >= 0:
			var bit: Dictionary = inventory_ui.model.items[bi]
			inventory_ui.model.move(bi, int(bit.get("x", 0)), int(bit.get("y", 0)), 1)
		var ai := -1
		for i in inventory_ui.attach_model.items.size():
			if str(inventory_ui.attach_model.items[i].get("id", "")) == "ac_ap_pack":
				ai = i
				break
		if ai >= 0:
			var ait: Dictionary = inventory_ui.attach_model.items[ai]
			inventory_ui.attach_model.move(ai, int(ait.get("x", 0)), int(ait.get("y", 0)), 1)
		inventory_ui._after_bag_change()
		print("LAYOUT_SAVE bag=", Game.backpack_layout, " attach=", Game.attachment_layout)
		inventory_ui.close()
		await get_tree().create_timer(0.3).timeout
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var brot := -1
		for it in inventory_ui.model.items:
			if str(it.get("id", "")) == "ac_ap_pack":
				brot = int(it.get("rot", 0))
		var arot := -1
		for it in inventory_ui.attach_model.items:
			if str(it.get("id", "")) == "ac_ap_pack":
				arot = int(it.get("rot", 0))
		print("LAYOUT_REOPEN bag_rot=", brot, " attach_rot=", arot)
	elif args.has("--longtip"):
		Game.items["__test_long"] = {
			"name": "多效果测试配件", "type": "buff", "value": 1, "rarity": "rare",
			"mask": ["#"],
			"effect_text": "伤害 +10% / 穿透 +1 / 射程 +20% / 换弹 +15% / 弹匣 +25% / 后坐 -20%",
			"desc": "这是一段很长的装备介绍，用来验证多行效果和说明不会被面板高度截断，应该完整换行显示。",
		}
		await get_tree().create_timer(0.25).timeout
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		inventory_ui.force_tip = "__test_long"
		await get_tree().create_timer(0.25).timeout
	elif args.has("--newtip"):
		Game.backpack = ["uq_miyu_vest", "ac_speed_loader"]
		Game.stash = []
		Game.stash_layout = []
		_rebuild_now()
		await get_tree().create_timer(0.2).timeout
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		inventory_ui.force_tip = "uq_miyu_vest"
		get_viewport().warp_mouse(Vector2(500, 260))
		await get_tree().create_timer(0.25).timeout
		print("NEWTIP ready=", inventory_ui.force_tip)
	elif args.has("--uniquetest"):
		Game.scrap = 3000
		Game.vendor_unique_stock.clear()
		_open_shop("rina")
		await get_tree().create_timer(0.3).timeout
		print("UNIQUE_STOCK ", Game.vendor_unique_stock.get("rina", []), " shop=", Game.shop_for("rina"))
		var uid := ""
		for id in Game.vendor_unique_stock.get("rina", []):
			if str(id).begins_with("uq_"):
				uid = str(id)
				break
		if uid != "":
			_buy(uid)
			await get_tree().create_timer(0.25).timeout
			var model_has := false
			for it in _shop_stock_model.items:
				if str(it.get("id", "")) == uid:
					model_has = true
			print("UNIQUE_BUY ", uid, " stock=", Game.vendor_unique_stock.get("rina", []), " model_has=", model_has)
			_close_shop()
			_open_shop("rina")
			await get_tree().create_timer(0.25).timeout
			print("UNIQUE_REOPEN ", Game.vendor_unique_stock.get("rina", []), " shop=", Game.shop_for("rina"))
	elif args.has("--equiphover"):
		await get_tree().create_timer(0.4).timeout
		get_viewport().warp_mouse(Vector2(300, 772))
		await get_tree().create_timer(0.6).timeout
		print("EQUIP_HOVER tip=", _equip_tip != null, " rows=", _equip_rows.keys())
		await get_tree().create_timer(0.6).timeout
	elif args.has("--maindrop"):
		Game.secondary_id = "w_ak"
		Game.save_game()
		_rebuild_now()
		await get_tree().create_timer(0.35).timeout
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = Vector2(300, 710)
		_on_equip_row_input(press, "weapon")
		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.pressed = false
		release.position = Vector2(800, 400)
		_input(release)
		await get_tree().create_timer(0.3).timeout
		print("MAIN_DROP weapon=", Game.weapon_id, " secondary=", Game.secondary_id, " stash=", Game.stash)
	elif args.has("--rewardoverflow"):
		await get_tree().create_timer(0.3).timeout
		var before_scrap := Game.scrap
		for i in 120:
			if not Game.can_add_to_stash("uq_rina_watch"):
				break
			Game.stash.append("medkit")
		var where := Game.add_item_with_overflow("uq_rina_watch")
		print("REWARD_OVERFLOW where=", where, " scrap=", before_scrap, "->", Game.scrap, " stash=", Game.stash.size())
	elif args.has("--rewardscrap"):
		await get_tree().create_timer(0.3).timeout
		for i in 120:
			if not Game.can_add_to_stash("uq_rina_watch"):
				break
			Game.stash.append("ac_grip_tape")
		for i in 120:
			var bm := InventoryModel.new(8, 6)
			for bid in Game.backpack:
				bm.auto_place(str(bid))
			if not bm.auto_place("uq_rina_watch"):
				break
			Game.backpack.append("ac_grip_tape")
		var before := Game.scrap
		print("REWARD_SCRAP_FILL stash=", Game.stash.size(), " bag=", Game.backpack.size(), " can=", Game.can_add_to_stash("uq_rina_watch"))
		var where := Game.add_item_with_overflow("uq_rina_watch")
		print("REWARD_SCRAP where=", where, " scrap=", before, "->", Game.scrap)
	elif args.has("--questtest"):
		await get_tree().create_timer(0.3).timeout
		var ok := Game.accept_quest("rina")
		Game.quest_event("kill", 8)
		print("QUEST_ACCEPT ", ok, " progress=", Game.quest_progress("rina"), " complete=", Game.quest_complete("rina"))
		var qr := Game.claim_quest("rina")
		print("QUEST_CLAIM ", qr.get("title", ""), " scrap=", Game.scrap, " stash=", Game.stash.size())
		_open_npcs()
	elif args.has("--diffhover"):
		await get_tree().create_timer(0.35).timeout
		get_viewport().warp_mouse(Vector2(1442, 697))
		await get_tree().create_timer(0.25).timeout
	elif args.has("--campw2"):
		Game.stash.append("w_ak")
		await get_tree().create_timer(0.2).timeout
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var rm: InventoryModel = inventory_ui.right_model
		for i in rm.items.size():
			if str(rm.items[i].get("id", "")) == "w_ak":
				inventory_ui.drag_model = rm
				inventory_ui.drag_kind = "right"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = rm.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui._finish_drag(Vector2(720, 418))
				break
		await get_tree().create_timer(0.2).timeout
		print("CAMP_W2 ", Game.secondary_id, " / ", Game.secondary().get("name", ""))
	elif args.has("--campactions"):
		Game.backpack.append("w_ak")
		await get_tree().create_timer(0.2).timeout
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var bm2: InventoryModel = inventory_ui.model
		for i in bm2.items.size():
			if str(bm2.items[i].get("id", "")) == "w_ak":
				inventory_ui.drag_model = bm2
				inventory_ui.drag_kind = "bag"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = bm2.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui._finish_drag(Vector2(720, 336))
				break
		await get_tree().create_timer(0.2).timeout
		print("CAMP_EQUIP ", Game.weapon_id)
		var before := Game.scrap
		# 仓库界面已无出售区，出售走联络人商店的背包出售接口（半价 + 探索等级加成）。
		Game.sell_backpack_id("medkit")
		await get_tree().create_timer(0.2).timeout
		print("CAMP_SELL scrap=", before, "->", Game.scrap)
	elif args.has("--armorfromstash"):
		await get_tree().create_timer(0.25).timeout
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var rm3: InventoryModel = inventory_ui.right_model
		for i in rm3.items.size():
			if str(rm3.items[i].get("id", "")) == "ar_vest":
				inventory_ui.drag_model = rm3
				inventory_ui.drag_kind = "right"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = rm3.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui._finish_drag(inventory_ui._equip_slot_rect("armor").get_center())
				break
		await get_tree().create_timer(0.25).timeout
		print("ARMOR_FROM_STASH armor=", Game.armor_id, " stash_has=", Game.stash.has("ar_vest"), " stash=", Game.stash)
	elif args.has("--campgridclick"):
		await get_tree().create_timer(0.3).timeout
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		ev.position = Vector2(10, 10)
		_stash_preview._gui_input(ev)
		await get_tree().create_timer(0.25).timeout
		print("GRID_CLICK_OPEN ", inventory_ui != null and inventory_ui.visible)
	elif args.has("--closex"):
		await get_tree().create_timer(0.25).timeout
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		ev.position = Vector2(1836, 134)
		inventory_ui._gui_input(ev)
		await get_tree().create_timer(0.15).timeout
		var closed := inventory_ui == null
		if not closed:
			closed = not inventory_ui.visible
		print("STORAGE_X_CLOSED ", closed)
	elif args.has("--attachfromstash"):
		await get_tree().create_timer(0.25).timeout
		_open_storage()
		await get_tree().create_timer(0.3).timeout
		var rm4: InventoryModel = inventory_ui.right_model
		for i in rm4.items.size():
			if str(rm4.items[i].get("id", "")) == "dot_sight":
				inventory_ui.drag_model = rm4
				inventory_ui.drag_kind = "right"
				inventory_ui.drag_index = i
				inventory_ui.drag_item = rm4.items[i].duplicate(true)
				inventory_ui.drag_rot = 0
				inventory_ui.drag_offset = Vector2(20, 20)
				inventory_ui._finish_drag(Vector2(570, 590) + Vector2(1, 1) * 52 + Vector2(20, 20))
				break
		await get_tree().create_timer(0.25).timeout
		print("ATTACH_FROM_STASH attachments=", Game.attachments, " stash_has=", Game.stash.has("dot_sight"))
	elif args.has("--storagex"):
		await get_tree().create_timer(0.25).timeout
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		var bag_model: InventoryModel = inventory_ui.model
		var right_model2: InventoryModel = inventory_ui.right_model
		print("STORAGE_BEFORE bag=", bag_model.items.size(), " stash=", right_model2.items.size())
		if bag_model.items.size() > 0:
			inventory_ui.drag_model = bag_model
			inventory_ui.drag_kind = "bag"
			inventory_ui.drag_index = 0
			inventory_ui.drag_item = bag_model.items[0].duplicate(true)
			inventory_ui.drag_rot = 0
			inventory_ui._finish_drag(Vector2(1500, 600))
		await get_tree().create_timer(0.25).timeout
		print("STORAGE_AFTER bag=", bag_model.items.size(), " stash=", right_model2.items.size(), " game_bag=", Game.backpack.size(), " game_stash=", Game.stash.size())
		if right_model2.items.size() > 0:
			inventory_ui.drag_model = right_model2
			inventory_ui.drag_kind = "right"
			inventory_ui.drag_index = right_model2.items.size() - 1
			inventory_ui.drag_item = right_model2.items[right_model2.items.size() - 1].duplicate(true)
			inventory_ui.drag_rot = 0
			inventory_ui._finish_drag(Vector2(100, 520))
		await get_tree().create_timer(0.2).timeout
		print("STORAGE_BACK bag=", bag_model.items.size(), " stash=", right_model2.items.size())
		inventory_ui.close()
	elif args.has("--campaction"):
		await get_tree().create_timer(0.25).timeout
		_equip("ar_vest")
		await get_tree().create_timer(0.25).timeout
		_sell(3)
		await get_tree().create_timer(0.25).timeout
		_buy("medkit")
	elif args.has("--savetest"):
		# 存档失败路径验收：持句柄锁住正式存档 → 替换必失败 → 旧档保持可读 → 解锁后重试落盘
		await get_tree().create_timer(0.8).timeout   # 先让启动期的合并写档结束
		var sp: String = Game.SAVE_PATH
		var before := FileAccess.get_file_as_string(sp)
		var lock := FileAccess.open(sp, FileAccess.READ)   # 持有句柄：Windows 下阻止改名替换
		Game.scrap += 1
		var want := int(Game.scrap)
		Game._save_dirty = true
		Game._save_inflight = true
		Game._flush_save()
		await get_tree().create_timer(0.4).timeout
		var during := FileAccess.get_file_as_string(sp)
		print("SAVETEST_FAIL 旧档未变=", during == before, " dirty保留=", Game._save_dirty)
		lock = null   # 解除锁：允许替换
		Game.save_game()   # dirty 仍在：立即排队重试（0.5s 合并窗口）
		await get_tree().create_timer(1.5).timeout
		var rj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(sp))
		print("SAVETEST_RETRY dirty已清=", Game._save_dirty == false, " 最新进度写入=", int(rj.get("scrap", -1)) == want)
		get_tree().quit()
	elif args.has("--vendtest"):
		# 商人经济验收：合法低余额与已抽货架重启不丢不重抽；旧档缺字段才迁移补下限
		await get_tree().create_timer(0.8).timeout
		var sp: String = Game.SAVE_PATH
		var shelf := ["stim", "md_bandage", "w_magnum"]
		Game.vendor_scrap["rina"] = 300
		Game.vendor_common_stock = {"rina": shelf.duplicate()}
		Game._save_dirty = true
		Game._save_inflight = true
		Game._flush_save()
		await get_tree().create_timer(0.5).timeout
		var raw := FileAccess.get_file_as_string(sp)
		var sj: Dictionary = JSON.parse_string(raw)
		var saved_shelf = sj.get("vendor_common_stock", {}).get("rina", [])
		print("VENDTEST_PERSIST 货架已落盘=", str(saved_shelf) == str(shelf))
		Game.load_game()
		print("VENDTEST_BALANCE 余额保持300=", int(Game.vendor_scrap.get("rina", -1)) == 300)
		print("VENDTEST_SHELF 货架一致=", str(Game.vendor_common_stock.get("rina", [])) == str(shelf))
		# 旧档迁移：删掉新字段后重读 → 缺失才初始化，货架留待懒生成
		var dd: Dictionary = JSON.parse_string(raw)
		dd.erase("vendor_common_stock")
		var vs2: Dictionary = dd.get("vendor_scrap", {})
		vs2.erase("rina")
		dd["vendor_scrap"] = vs2
		var fw := FileAccess.open(sp, FileAccess.WRITE)
		fw.store_string(JSON.stringify(dd, "\t"))
		fw.flush()
		fw = null
		Game.load_game()
		print("VENDTEST_MIGRATE 缺字段补下限1200=", int(Game.vendor_scrap.get("rina", -1)) == 1200, " 货架待懒生成=", not Game.vendor_common_stock.has("rina"))
		print("VENDTEST_MIGRATE2 首次查看按概率生成=", not Game.vendor_common("rina").is_empty())
		# P2 补充：首次生成货架即落盘——只浏览不交易，重启货单一致
		Game.vendor_common_stock.clear()
		Game.vendor_unique_stock.clear()
		var g1: Array = Game.vendor_common("rina")   # 首次生成（内部已请求保存）
		Game._save_dirty = true
		Game._save_inflight = true
		Game._flush_save()
		Game.vendor_common_stock.clear()   # 模拟内存丢失
		Game.load_game()
		print("VENDTEST_FIRSTGEN 浏览后重启货单一致=", str(Game.vendor_common_stock.get("rina", [])) == str(g1))
		get_tree().quit()
	elif args.has("--sfxtest"):
		# 音频泄漏验收：反复切 BGM/停 BGM 5 轮（模拟进出生存模式）后退出，不应有播放实例泄漏
		for i in 5:
			Sfx.music("raid", -9.0, 0.2)
			await get_tree().create_timer(0.45).timeout
			Sfx.stop_music(0.2)
			await get_tree().create_timer(0.45).timeout
		Sfx.music("title")
		await get_tree().create_timer(0.6).timeout
		print("SFXTEST_CYCLES_DONE")
		get_tree().quit()
	elif args.has("--quitflush"):
		# P1 验收：0.5s 合并窗口内 quit() 不得丢最后一次修改
		await get_tree().create_timer(0.8).timeout
		Game.scrap = 999
		Game.save_game()
		print("QUITFLUSH queued scrap=999")
		get_tree().quit()
	elif args.has("--raidopen"):
		# P1 验收：未结算战局快照 → 启动按放弃规则补结算
		await get_tree().create_timer(0.8).timeout
		var dbefore := int(Game.stats.get("deaths", 0))
		Game.backpack = ["medkit", "stim", "w_ak"]
		Game.weapon_id = "w_svd"
		Game.begin_raid()
		Game._save_dirty = true
		Game._save_inflight = true
		Game._flush_save()
		print("RAIDOPEN persisted=", FileAccess.get_file_as_string(Game.SAVE_PATH).contains("raid_open"))
		Game.settle_open_raid()
		Game._save_dirty = true
		Game._save_inflight = true
		Game._flush_save()
		print("RAIDOPEN cleared=", Game.raid_open.is_empty(), " 背包清=", Game.backpack.is_empty(), " 武器清=", Game.weapon_id == "")
		print("RAIDOPEN deaths+1=", int(Game.stats.get("deaths", 0)) == dbefore + 1, " lost=", Game.last_result.get("lost", []))
		get_tree().quit()
	elif args.has("--stashpage"):
		# P2 验收：仓库摆位页码持久化 + 三页容量判断
		await get_tree().create_timer(0.8).timeout
		Game.stash = ["w_ak", "md_bandage", "stim"]
		Game.stash_layout = [
			{"id": "w_ak", "page": 2, "x": 8, "y": 6, "rot": 0, "count": 1},
			{"id": "md_bandage", "page": 0, "x": 0, "y": 0, "rot": 0, "count": 1},
			{"id": "stim", "page": 1, "x": 3, "y": 4, "rot": 0, "count": 1},
		]
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		var ui = inventory_ui
		var found := false
		for it in ui._stash_pages[2].items:
			if str(it.get("id", "")) == "w_ak":
				found = int(it.get("x", -1)) == 8 and int(it.get("y", -1)) == 6
		print("PAGEOPEN 布局还原p2(8,6)=", found, " p1(3,4)=",
			_str_at(ui._stash_pages[1], "stim", 3, 4), " p0(0,0)=",
			_str_at(ui._stash_pages[0], "md_bandage", 0, 0))
		for i in ui._stash_pages[2].items.size():
			if str(ui._stash_pages[2].items[i].get("id", "")) == "w_ak":
				ui._stash_pages[2].move(i, 2, 3, 0)   # 与拖拽落格同路径
				break
		ui.close()
		await get_tree().create_timer(0.3).timeout
		var has_page := false
		for e in Game.stash_layout:
			if str(e.get("id", "")) == "w_ak" and int(e.get("page", -1)) == 2 and int(e.get("x", -1)) == 2 and int(e.get("y", -1)) == 3:
				has_page = true
		print("PAGECLOSE 写回含页码=", has_page)
		Game._save_dirty = true
		Game._save_inflight = true
		Game._flush_save()   # 先冲刷合并窗口，load_game 才能读到本次写回
		Game.load_game()   # 读档等价重启
		_open_storage()
		await get_tree().create_timer(0.25).timeout
		var ui2 = inventory_ui   # close 触发 _rebuild_now 会重建 UI：用新引用
		print("PAGEREOPEN 重启后仍在p2(2,3)=", _str_at(ui2._stash_pages[2], "w_ak", 2, 3))
		ui2.close()
		await get_tree().create_timer(0.2).timeout
		Game.stash = []
		Game.stash_layout = []
		for i in 96:
			Game.stash.append("md_bandage")
		Game.stash_layout = []
		print("CAP 第1页满仍可入库=", Game.can_add_to_stash("stim"))
		for i in 192:
			Game.stash.append("md_bandage")
		Game.stash_layout = []
		print("CAP 三页满才拒绝=", not Game.can_add_to_stash("stim"))
		get_tree().quit()
	elif args.has("--wipetest"):
		# P2 验收：重置清理两类货架缓存与未结算快照
		await get_tree().create_timer(0.8).timeout
		Game.vendor_common_stock = {"rina": ["stim"]}
		Game.vendor_unique_stock = {"rina": ["w_magnum"]}
		Game.raid_open = {"backpack": ["medkit"]}
		Game.wipe_save()
		print("WIPETEST 货架清空=", Game.vendor_common_stock.is_empty() and Game.vendor_unique_stock.is_empty(), " raid_open清空=", Game.raid_open.is_empty())
		get_tree().quit()


func _str_at(m: InventoryModel, id: String, x: int, y: int) -> bool:
	for it in m.items:
		if str(it.get("id", "")) == id and int(it.get("x", -1)) == x and int(it.get("y", -1)) == y:
			return true
	return false


func _fit_viewport() -> void:
	UI.fit_menu(self)
	_backdrops = _backdrops.filter(is_instance_valid)
	for backdrop in _backdrops:
		UI.cover_viewport(backdrop)

func _modal_shade(parent: Control, opacity: float) -> void:
	var shade := UI.rect(parent, Rect2(Vector2.ZERO, size), Color(0.005, 0.008, 0.008, opacity))
	_backdrops = _backdrops.filter(is_instance_valid)
	_backdrops.append(shade)
	UI.cover_viewport(shade)

func _build() -> void:
	_backdrops.clear()
	_scrap_labels.clear()
	_diff_buttons.clear()
	var bg := TextureRect.new()
	bg.texture = UI.tex("res://assets/art/bg/street_i8.png")
	bg.position = Vector2.ZERO
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.modulate = Color(0.86, 0.84, 0.80)
	add_child(bg)
	var shade := UI.gradient_overlay(self, Rect2(Vector2.ZERO, size), Color(0.01, 0.015, 0.016, 0.28), Color(0.01, 0.012, 0.012, 0.88))
	var tint := UI.rect(self, Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.03, 0.26))

	var ov := preload("res://scripts/Overlay.gd").new()
	add_child(ov)
	_backdrops.assign([bg, shade, tint, ov])
	for backdrop in _backdrops:
		UI.cover_viewport(backdrop)
	ov.set_rain(0.35)
	ov.set_vignette(0.7)

	_build_header()
	_build_survivor()
	_build_stash()
	_build_briefing()

	_toast_label = UI.label(self, "", Vector2(660, 940), 18, UI.AMBER, "body", 600, HORIZONTAL_ALIGNMENT_CENTER)
	_toast_label.modulate.a = 0.0

func _build_header() -> void:
	UI.panel(self, Rect2(64, 30, 1792, 86), Color(0.03, 0.038, 0.038, 0.78), Color(0.25, 0.24, 0.19, 0.8))
	UI.rect(self, Rect2(88, 46, 3, 42), UI.AMBER)
	UI.label(self, "灰港营地", Vector2(104, 34), 30, UI.INK, "body", 360)
	
	_stat_label = UI.label(self, "", Vector2(620, 54), 16, UI.MUTE, "body", 520)
	_refresh_stats()

	UI.icon_rect(self, "scrap", Rect2(1582, 44, 40, 40), Color(1, 1, 1, 0.95))
	var s := UI.label(self, str(Game.scrap), Vector2(1630, 40), 34, UI.AMBER, "display", 120)
	_scrap_labels.append(s)
	UI.label(self, "废料", Vector2(1630, 88), 12, UI.MUTE, "body", 100)

func _refresh_stats() -> void:
	var raids := int(Game.stats.get("raids", 0))
	var ex := int(Game.stats.get("extracts", 0))
	var rate := 0
	if raids > 0:
		rate = int(round(100.0 * float(ex) / float(raids)))
	_stat_label.text = "行动 %d   撤离 %d   成功率 %d%%   击杀 %d   声望 %d" % [raids, ex, rate, int(Game.stats.get("kills", 0)), Game.reputation]

func _build_survivor() -> void:
	UI.panel(self, Rect2(64, 126, 520, 830), Color(0.028, 0.034, 0.034, 0.82), Color(0.22, 0.21, 0.17, 0.85))

	var art := TextureRect.new()
	art.texture = UI.tex("res://assets/art/char/survivor_full.png")
	art.position = Vector2(80, 168)
	art.size = Vector2(488, 600)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(art)
	UI.gradient_overlay(self, Rect2(70, 520, 508, 260), Color(0.02, 0.025, 0.025, 0.0), Color(0.025, 0.03, 0.03, 0.97))

	UI.label(self, "莱娜 / 沃克", Vector2(88, 560), 40, UI.INK, "body", 480)
	UI.label(self, "前海岸救援队", Vector2(92, 612), 16, UI.MUTE, "body", 480)
	UI.hline(self, 84, 640, 488, Color(0.27, 0.25, 0.20, 0.8))

	# 装备槽：主武器、武器 2、近战、护甲
	_equip_row(84, 646, "主武器", Game.weapon(), "weapon")
	var sd := Game.secondary()
	if sd.is_empty():
		sd = {"name": "未装备", "icon": "", "type": "weapon", "empty": true,
			"desc": "在完整仓库界面把枪拖到「武器 2」槽，出击时直接携带。", "value": 0}
	_equip_row(84, 710, "武器 2", sd, "secondary")
	_equip_row(84, 774, "近战", Game.melee(), "melee")
	var ad := {}
	if Game.armor_id != "":
		ad = Game.item(Game.armor_id)
	else:
		ad = {"name": "未装备", "icon": "ar_vest", "type": "armor", "armor": 0,
			"desc": "去仓库里装备防弹插板背心或防暴护甲。", "value": 0}
	_equip_row(84, 838, "护甲", ad, "armor")
	UI.button(self, "配件 %d / 12  -  打开仓库整理" % Game.attachments.size(), Rect2(84, 912, 488, 32), _open_storage, "normal", 20)

func _equip_row(x: float, y: float, tag: String, d: Dictionary, slot: String) -> void:
	var row := Panel.new()
	row.position = Vector2(x + UI.ui_dx, y)
	row.size = Vector2(488, 60)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_DRAG
	row.tooltip_text = ""
	row.mouse_entered.connect(_show_equip_tip.bind(d, row))
	row.mouse_exited.connect(_hide_equip_tip)
	row.add_theme_stylebox_override("panel", UI.style(Color(0.04, 0.048, 0.048, 0.92), Color(0.42, 0.37, 0.26, 0.95), 2, 2))
	row.gui_input.connect(_on_equip_row_input.bind(slot))
	_equip_rows[slot] = row
	add_child(row)
	# 行内子元素是相对行定位，临时清零 ui_dx 防止双重偏移
	var _saved_dx := UI.ui_dx
	UI.ui_dx = 0.0
	UI.rect(row, Rect2(0, 0, 2, 60), UI.AMBER_DIM)
	var icon_name := str(d.get("icon", ""))
	if icon_name != "":
		UI.icon_rect(row, icon_name, Rect2(7, 8, 40, 40))
	UI.label(row, "%s  /  %s" % [tag, str(d.get("name", "未装备"))], Vector2(60, 2), 17, UI.INK, "body", 410)
	var info_label := UI.label(row, _equip_info(d), Vector2(60, 25), 15, UI.MUTE, "body", 410)
	info_label.clip_text = true
	info_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UI.ui_dx = _saved_dx

func _on_equip_row_input(event: InputEvent, slot: String) -> void:
	if not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	var d := {}
	match slot:
		"weapon": d = Game.weapon()
		"secondary": d = Game.secondary()
		"armor": d = Game.item(Game.armor_id) if Game.armor_id != "" else {}
		"melee": d = Game.melee()
	if d.is_empty():
		return
	_hide_equip_tip()
	_camp_drag_slot = slot
	_camp_drag_item = d.duplicate(true)
	_make_camp_drag_ghost(d)
	accept_event()

func _make_camp_drag_ghost(d: Dictionary) -> void:
	_clear_camp_drag_ghost()
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.z_index = 80
	p.size = Vector2(300, 48)
	p.position = get_local_mouse_position() + Vector2(14, 14)
	p.add_theme_stylebox_override("panel", UI.style(Color(0.035, 0.045, 0.042, 0.94), UI.AMBER_DIM, 1, 2))
	add_child(p)
	var _saved_dx := UI.ui_dx
	UI.ui_dx = 0.0
	var ic := str(d.get("icon", ""))
	if ic != "":
		UI.icon_rect(p, ic, Rect2(6, 6, 34, 34))
	UI.label(p, str(d.get("name", "物品")), Vector2(48, 2), 14, UI.INK, "body", 230)
	UI.label(p, "拖到右侧仓库可卸下", Vector2(48, 26), 12, UI.MUTE, "body", 230)
	UI.ui_dx = _saved_dx
	_camp_drag_ghost = p

func _clear_camp_drag_ghost() -> void:
	if _camp_drag_ghost and is_instance_valid(_camp_drag_ghost):
		_camp_drag_ghost.free()
	_camp_drag_ghost = null

func _input(event: InputEvent) -> void:
	if _camp_drag_slot == "":
		return
	if event is InputEventMouseMotion:
		if _camp_drag_ghost and is_instance_valid(_camp_drag_ghost):
			var gp: Vector2 = event.position + Vector2(14, 14)
			gp.x = clampf(gp.x, 0.0, 1480.0)
			gp.y = clampf(gp.y, 0.0, 1000.0)
			_camp_drag_ghost.position = gp
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		var drop_zone := Rect2(608.0 + UI.ui_dx, 126.0, 660.0, 812.0)
		if drop_zone.has_point(event.position):
			_drop_equip_to_stash(_camp_drag_slot)
		else:
			_toast("把装备拖到右侧仓库区域再松手。")
		_camp_drag_slot = ""
		_camp_drag_item = {}
		_clear_camp_drag_ghost()

## 右键/拖拽卸下装备：只清空装备字段并返回物品 id（入库与保存由仓库 UI 统一处理）
## 只读：装备槽当前的物品 id（不清空）
func peek_equip_id(slot: String) -> String:
	match slot:
		"weapon":
			return Game.weapon_id
		"secondary":
			return Game.secondary_id
		"armor":
			return Game.armor_id
		"melee":
			return Game.melee_id
	return ""

func unequip_to_stash(slot: String) -> String:
	match slot:
		"weapon":
			if Game.weapon_id == "":
				return ""
			var old_w := Game.weapon_id
			Game.weapon_id = Game.secondary_id
			Game.secondary_id = ""
			return old_w
		"secondary":
			if Game.secondary_id == "":
				return ""
			var old_s := Game.secondary_id
			Game.secondary_id = ""
			return old_s
		"armor":
			if Game.armor_id == "":
				return ""
			var old_a := Game.armor_id
			Game.armor_id = ""
			return old_a
		"melee":
			if Game.melee_id == "":
				return ""
			var old_m := Game.melee_id
			Game.melee_id = ""
			return old_m
	return ""

func _drop_equip_to_stash(slot: String) -> void:
	var old := ""
	var new_main := ""
	var new_secondary := ""
	match slot:
		"weapon":
			old = Game.weapon_id
			new_main = Game.secondary_id
			new_secondary = ""
		"secondary":
			old = Game.secondary_id
			new_secondary = ""
		"armor":
			old = Game.armor_id
		"melee":
			old = Game.melee_id
		_:
			return
	if old == "":
		return
	if not Game.can_add_to_stash(old):
		_toast("仓库没有空位，无法卸下。")
		Sfx.ui("error")
		return
	# 先确认能入库，再清空装备槽。
	if slot == "weapon":
		Game.weapon_id = new_main
		Game.secondary_id = new_secondary
	elif slot == "secondary":
		Game.secondary_id = new_secondary
	elif slot == "armor":
		Game.armor_id = ""
	elif slot == "melee":
		Game.melee_id = ""
	Game.stash.append(old)
	Game.sync_stash_layout()
	Game.save_game()
	Sfx.ui("place")
	call_deferred("_rebuild_and_toast", "已放入仓库：%s" % str(Game.item(old).get("name", old)))

func _show_equip_tip(d: Dictionary, row: Panel) -> void:
	if _camp_drag_slot != "":
		return
	_hide_equip_tip()
	var px := 580.0
	var text := _item_tooltip(d)
	if not bool(d.get("empty", false)):
		text += "\n拖到右侧仓库可卸下"
	var wrapped := _wrap_text(text, 424.0, UI.font("body"), UI._fs(14))
	var th := 26.0 + wrapped.size() * 24.0
	var py := clampf(row.position.y - 42.0, 130.0, maxf(130.0, 990.0 - th))
	var tip := Panel.new()
	tip.position = Vector2(px + UI.ui_dx, py)
	tip.size = Vector2(470, th)
	tip.z_index = 90
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip.add_theme_stylebox_override("panel", UI.style(Color(0.025, 0.032, 0.031, 0.99), UI.AMBER_DIM, 1, 2))
	add_child(tip)
	var lb := UI.label(tip, text, Vector2(14, 10), 14, UI.INK, "body", 440)
	lb.size = Vector2(440, th - 18.0)
	lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lb.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_equip_tip = tip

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

func _hide_equip_tip() -> void:
	if _equip_tip and is_instance_valid(_equip_tip):
		_equip_tip.hide()
		_equip_tip.queue_free()
	_equip_tip = null

func _equip_info(d: Dictionary) -> String:
	if d.is_empty() or bool(d.get("empty", false)):
		return "在完整仓库界面换装"
	if typeof(d.get("weapon", null)) == TYPE_DICTIONARY:
		var w: Dictionary = d["weapon"]
		var spare := "∞" if int(w.get("mags", -1)) < 0 else str(int(w.get("mags", 0)))
		var wpl := int(w.get("pellets", 1))
		var wdt := "%d×%d" % [int(w.get("dmg", 0)), wpl] if wpl > 1 else "%d" % int(w.get("dmg", 0))
		return "%s 伤害 · %d 发 · %d 射速 · 备用 %s" % [
			wdt, int(w.get("mag", 0)), int(w.get("rpm", 0)), spare]
	if typeof(d.get("melee", null)) == TYPE_DICTIONARY:
		var m: Dictionary = d["melee"]
		var melee_text := "%d 伤害 · %d 范围 · %d° 扇形" % [int(m.get("dmg", 0)), int(m.get("range", 0)), int(m.get("arc", 0))]
		var met := str(d.get("effect_text", ""))
		return melee_text + (" · " + met if met != "" else "")
	if str(d.get("type", "")) == "armor":
		var armor := int(d.get("armor", 0))
		var aparts: Array = ["护甲 +%d" % armor if armor > 0 else "未装备防护"]
		var sm := float(d.get("speed_mul", 1.0))
		if not is_equal_approx(sm, 1.0):
			aparts.append("移速 %+d%%" % int(round((sm - 1.0) * 100.0)))
		var hb := float(d.get("heal_bonus", 0.0))
		if hb > 0.0:
			aparts.append("治疗效果 +%d%%" % int(round(hb * 100.0)))
		var et := str(d.get("effect_text", ""))
		if et != "":
			aparts.append(et)
		return " / ".join(aparts)
	if str(d.get("type", "")) == "explosive":
		var ex: Dictionary = d.get("explosive", {})
		return "伤害 %d / 半径 %d" % [int(ex.get("dmg", 0)), int(ex.get("radius", 0))]
	if str(d.get("type", "")) == "buff":
		return Game.effect_summary(d) if Game.effect_summary(d) != "" else "背包增益"
	if str(d.get("type", "")) in ["med", "stim", "consumable"]:
		return str(d.get("use_text", "消耗品"))
	return "%s / 价值 %d" % [Game.type_name(str(d.get("type", "junk"))), int(d.get("value", 0))]

func _item_tooltip(d: Dictionary) -> String:
	var parts: Array = [str(d.get("name", "物品"))]
	var tname := Game.type_name(str(d.get("type", "junk")))
	if str(d.get("type", "")) == "weapon":
		tname += "/" + Game.class_label(str(d.get("weapon", {}).get("class", "")))
	parts.append(tname)
	var info := _equip_info(d)
	if info != "":
		parts.append(info)
	var et := str(d.get("effect_text", ""))
	# 配件的 info（effect_summary）已含效果；仅在未覆盖时追加 ◆ 行。
	if et != "" and info.find(et) == -1 and str(d.get("type", "")) != "buff":
		parts.append("◆ " + et)
	var desc := str(d.get("desc", ""))
	if desc != "":
		parts.append(desc)
	parts.append("价值 %d 废料 · 重量 %.2f" % [int(d.get("value", 0)), Game.weight_of(str(d.get("id", d.get("name", ""))))])
	return "\n".join(parts)

func _build_stash() -> void:
	UI.panel(self, Rect2(608, 126, 660, 812), Color(0.028, 0.034, 0.034, 0.86), Color(0.22, 0.21, 0.17, 0.85))
	UI.label(self, "仓库 / 背包", Vector2(632, 138), 32, UI.INK, "body", 300)
	_stash_count_label = UI.label(self, "%d 件" % Game.stash.size(), Vector2(880, 150), 13, UI.MUTE, "mono", 110, HORIZONTAL_ALIGNMENT_RIGHT)
	UI.button(self, "打开完整仓库 / 背包", Rect2(1000, 140, 244, 38), _open_storage, "primary", 20)
	UI.hline(self, 632, 208, 612, Color(0.25, 0.24, 0.19, 0.8))

	_stash_preview = preload("res://scripts/CampGrid.gd").new()
	_stash_preview.position = Vector2(632, 220)
	_stash_preview.size = Vector2(600, 600)
	add_child(_stash_preview)
	_stash_preview.bind(self)

func _refresh_stash() -> void:
	if _stash_count_label and is_instance_valid(_stash_count_label):
		_stash_count_label.text = "%d 件" % Game.stash.size()
	if _stash_preview and is_instance_valid(_stash_preview) and _stash_preview.has_method("refresh"):
		_stash_preview.refresh()

func _equip(id: String) -> void:
	# 装备即取走一件：先移除仓库/背包里的对应记录，
	# 否则“已装备的 id”仍留在仓库里，会被按重复件卖掉。
	var idx := Game.stash.find(id)
	if idx >= 0:
		Game.stash.remove_at(idx)
		Game.sync_stash_layout()
	Game.equip(id)
	Sfx.ui("place")
	_rebuild()

func _sell(index: int) -> void:
	if index < 0 or index >= Game.stash.size():
		return
	# 已装备的实例不在仓库里；同 ID 的重复件允许出售。
	Game.sell_at(index)
	Sfx.ui("click")
	_rebuild()

func _store_supply(index: int) -> void:
	if index < 0 or index >= Game.stash.size():
		return
	var id: String = Game.stash[index]
	var bm := InventoryModel.new()
	for bid in Game.backpack:
		bm.auto_place(str(bid))
	if not bm.auto_place(id):
		_toast("出击背包已满。")
		Sfx.ui("error")
		return
	Game.stash.remove_at(index)
	Game.backpack.append(id)
	Game.sync_stash_layout()
	Game.sync_backpack_layout()
	Game.save_game()
	call_deferred("_rebuild_and_toast", "已放入出击背包。")

func _rebuild() -> void:
	# 延后一帧重建，避免在按钮信号回调里释放按钮自身。
	if _rebuild_queued:
		return
	_rebuild_queued = true
	call_deferred("_rebuild_now")

func _rebuild_now() -> void:
	_rebuild_queued = false
	inventory_ui = null
	for c in get_children():
		c.free()
	_build()


func _exit_tree() -> void:
	UI.ui_dx = 0.0

func _open_storage() -> void:
	if get_tree().paused:
		return
	if Game.is_touch():
		Input.emulate_mouse_from_touch = false
	var bag := InventoryModel.new()
	Game.load_layout_into(bag, Game.backpack, Game.backpack_layout)
	var stash := InventoryModel.new(12, 8)
	Game.load_layout_into(stash, Game.stash, Game.stash_layout)
	if inventory_ui == null or not is_instance_valid(inventory_ui):
		inventory_ui = preload("res://scripts/InventoryUI.gd").new()
		inventory_ui.raid = null
		add_child(inventory_ui)
	inventory_ui.camp_node = self
	inventory_ui.open_camp(bag, stash)

func _build_briefing() -> void:
	UI.panel(self, Rect2(1292, 126, 564, 812), Color(0.028, 0.034, 0.034, 0.86), Color(0.22, 0.21, 0.17, 0.85))
	UI.label(self, "行动简报", Vector2(1318, 142), 32, UI.INK, "body", 300)
	
	var preview_layout := MapData.preview_layout()
	var mm := MiniMap.new()
	mm.position = Vector2(1318, 200)
	mm.size = Vector2(512, 270)
	mm.mode = "camp"
	mm.show_labels = true
	mm.show_player = false
	mm.layout = preview_layout
	mm.loot_points = []
	for ls in preview_layout.get("loot_spots", []):
		mm.loot_points.append(ls["pos"])
	add_child(mm)

	UI.label(self, "样板地图 / 每次行动按种子重新组合 6×5 地块", Vector2(1320, 474), 13, UI.AMBER, "body", 508)
	var info := [
		["区域", "灰港 / 随机街区"],
		["目标", "搜刮物资，抵达撤离点"],
		["倒计时", "08:00（封锁倒计时）"],
		["威胁", "感染密度：高 / 死亡丢失背包与装备"],
	]
	var y := 502.0
	for row in info:
		UI.label(self, row[0], Vector2(1320, y), 14, UI.MUTE, "body", 96)
		UI.label(self, row[1], Vector2(1410, y - 3), 18, UI.INK, "body", 410)
		y += 34

	UI.hline(self, 1320, 632, 508, Color(0.25, 0.24, 0.19, 0.8))
	UI.label(self, "风险等级", Vector2(1320, 648), 12, UI.MUTE, "mono", 200)
	var d0 := UI.button(self, "常规", Rect2(1320, 674, 244, 46), func(): _set_diff(0), "ghost", 22)
	var d1 := UI.button(self, "危险", Rect2(1584, 674, 244, 46), func(): _set_diff(1), "ghost", 22)
	_diff_buttons = [d0, d1]
	_style_diff_buttons()

	UI.label(self, "行前整备", Vector2(1320, 736), 12, UI.MUTE, "mono", 200)
	UI.rect(self, Rect2(1320, 758, 508, 58), Color(0.04, 0.048, 0.048, 0.95))
	UI.icon_rect(self, "ac_tool_pouch", Rect2(1328, 766, 42, 42))
	_medkit_label = UI.label(self, "背包 %d 件" % Game.backpack.size(), Vector2(1376, 774), 16, UI.INK, "body", 160)
	UI.icon_rect(self, "ac_brass_bag", Rect2(1560, 766, 42, 42))
	_stim_label = UI.label(self, "仓库 %d 件" % Game.stash.size(), Vector2(1608, 774), 16, UI.INK, "body", 160)

	UI.button(self, "进入封锁区", Rect2(1320, 834, 312, 62), _deploy, "primary", 22)
	UI.button(self, "新手教程", Rect2(1648, 834, 180, 62), func(): main.start_training(true), "normal", 21)
	if Game.is_touch() and ((Game.weapon_id == "" and Game.secondary_id == "") or Game.melee_id == ""):
		UI.label(self, "空武器栏会补发本局应急装备", Vector2(1320, 905), 13, UI.AMBER, "body", 508, HORIZONTAL_ALIGNMENT_CENTER)

	UI.button(self, "熟 练 度", Rect2(632, 806, 196, 44), _open_upgrades, "ghost", 20)
	UI.button(self, "支 线 委 托", Rect2(840, 806, 196, 44), _open_side, "ghost", 20)
	UI.button(self, "联络人 / 商店", Rect2(1048, 806, 196, 44), func(): _open_npcs(), "ghost", 20)
	UI.button(self, "制作台", Rect2(632, 860, 196, 44), _open_craft, "normal", 20)
	UI.button(self, "重置进度", Rect2(840, 860, 196, 44), _confirm_reset, "danger", 20)
	if not OS.has_feature("android"):
		UI.fullscreen_button(self, Rect2(1048, 860, 196, 44))

func _style_diff_buttons() -> void:
	for i in _diff_buttons.size():
		var b: Button = _diff_buttons[i]
		if Game.difficulty == i:
			var picked := UI.style(Color(0.76, 0.56, 0.20, 0.96), UI.AMBER, 1, 2)
			b.add_theme_stylebox_override("normal", picked)
			b.add_theme_stylebox_override("hover", picked)
			b.add_theme_stylebox_override("pressed", picked)
			b.add_theme_color_override("font_color", Color("171410"))
			b.add_theme_color_override("font_hover_color", Color("171410"))
			b.add_theme_color_override("font_pressed_color", Color("171410"))
		else:
			b.add_theme_stylebox_override("normal", UI.style(Color(0, 0, 0, 0), Color(0.30, 0.29, 0.24, 0.8), 1, 2))
			b.add_theme_color_override("font_color", UI.MUTE)

func _set_diff(d: int) -> void:
	Game.difficulty = d
	Game.save_game()
	_style_diff_buttons()
	Sfx.ui("click")

func _deploy() -> void:
	Sfx.ui("heavy")
	main.start_raid(false)

func _rebuild_and_toast(text: String) -> void:
	_rebuild_now()
	_toast(text)

func _toast(text: String) -> void:
	if not _toast_label:
		return
	_toast_label.text = text
	_toast_label.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.4)
	tw.tween_property(_toast_label, "modulate:a", 0.0, 0.6)

# ---------------------------------------------------------------- 强化加点
func _open_upgrades() -> void:
	Sfx.ui("click")
	if _upgrade_layer and is_instance_valid(_upgrade_layer):
		_close_upgrades()
		return
	_upgrade_layer = Control.new()
	_upgrade_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_upgrade_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_upgrade_layer)
	_rebuild_upgrade_layer()

func _close_upgrades() -> void:
	if _upgrade_layer and is_instance_valid(_upgrade_layer):
		_upgrade_layer.queue_free()
	_upgrade_layer = null

func _rebuild_upgrade_layer() -> void:
	if _upgrade_layer == null or not is_instance_valid(_upgrade_layer):
		return
	for c in _upgrade_layer.get_children():
		# 先移出树：同一帧内旧按钮不再响应输入/绘制，帧末再释放。
		_upgrade_layer.remove_child(c)
		c.queue_free()
	_modal_shade(_upgrade_layer, 0.84)
	UI.panel(_upgrade_layer, Rect2(360, 70, 1200, 940), Color(0.028, 0.034, 0.034, 0.98), Color(0.42, 0.35, 0.22, 0.98), 2, 2)
	UI.label(_upgrade_layer, "熟 练 度", Vector2(392, 92), 30, UI.INK, "body", 300)
	UI.label(_upgrade_layer, "武器熟练度：使用对应种类武器命中攒经验 · 探索等级：撤离价值 + 击杀攒经验", Vector2(392, 132), 13, UI.MUTE, "body", 1100)

	# 左列：武器熟练度（6 类）
	var classes := [["smg", "冲锋枪", "跑打"], ["rifle", "步枪", "火力"], ["shotgun", "霰弹枪", "重击"], ["sniper", "狙击枪", "精准"], ["pistol", "手枪", "速换"], ["melee", "近战", "重刃"]]
	var y := 170.0
	for cdef in classes:
		var cls: String = cdef[0]
		var lv := Game.weapon_level(cls)
		var exp_val := Game.weapon_exp_of(cls)
		var lo := 0.0
		var hi := float(Game.WEXP_LEVELS[0])
		if lv >= Game.WEXP_LEVELS.size():
			lo = float(Game.WEXP_LEVELS[-1]); hi = lo
		else:
			lo = 0.0 if lv == 0 else float(Game.WEXP_LEVELS[lv - 1])
			hi = float(Game.WEXP_LEVELS[lv])
		var frac := 0.0 if hi <= lo else clampf((exp_val - lo) / (hi - lo), 0.0, 1.0)
		UI.rect(_upgrade_layer, Rect2(392, y, 560, 118), Color(0.04, 0.048, 0.048, 0.95))
		UI.label(_upgrade_layer, "%s · %s" % [cdef[1], cdef[2]], Vector2(412, y + 14), 18, UI.INK, "body", 260)
		UI.label(_upgrade_layer, "Lv %d" % lv, Vector2(660, y + 14), 18, UI.AMBER if lv > 0 else UI.MUTE, "mono", 90)
		var bar := Rect2(412, y + 42, 500, 10)
		UI.rect(_upgrade_layer, bar, Color(0.10, 0.12, 0.11))
		if hi > lo:
			UI.rect(_upgrade_layer, Rect2(bar.position, Vector2(bar.size.x * frac, 10)), UI.AMBER)
		UI.label(_upgrade_layer, "%d / %d XP" % [int(exp_val), int(hi)] if hi > lo else "已满级", Vector2(764, y + 14), 13, UI.MUTE, "body", 148, HORIZONTAL_ALIGNMENT_RIGHT)
		# 该级解锁的词条（下一级预览）
		var perk_txt := "已满级"
		if lv < Game.WEXP_LEVELS.size():
			perk_txt = "Lv%d：%s" % [lv + 1, str(Game.WPERK_TEXT.get(cls, {}).get(lv + 1, ""))]
		UI.label(_upgrade_layer, perk_txt, Vector2(412, y + 55), 13, UI.AMBER if lv < Game.WEXP_LEVELS.size() else UI.MUTE, "body", 520)
		# 当前生效中的词条
		var active: Array = []
		for i in range(1, lv + 1):
			if Game.WPERK_TEXT.get(cls, {}).has(i):
				active.append(str(Game.WPERK_TEXT[cls][i]).get_slice("：", 1))
		if not active.is_empty():
			var active_text := UI.label(_upgrade_layer, "生效  " + " / ".join(active), Vector2(412, y + 78), 12, UI.GREEN, "body", 520)
			active_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			active_text.max_lines_visible = 2
		y += 126.0

	# 右列：探索等级
	var progress := Game.explore_progress(Game.explore_exp)
	var elv := int(progress["level"])
	var goal := float(progress["goal"])
	var current := float(progress["current"])
	UI.rect(_upgrade_layer, Rect2(980, 170, 548, 526), Color(0.04, 0.048, 0.048, 0.95))
	UI.label(_upgrade_layer, "探索等级", Vector2(1000, 186), 22, UI.INK, "body", 320)
	UI.label(_upgrade_layer, "Lv %d" % elv, Vector2(1400, 186), 18, UI.AMBER if elv > 0 else UI.MUTE, "body", 100, HORIZONTAL_ALIGNMENT_RIGHT)
	var ebar := Rect2(1000, 232, 500, 10)
	UI.rect(_upgrade_layer, ebar, Color(0.10, 0.12, 0.11))
	UI.rect(_upgrade_layer, Rect2(ebar.position, Vector2(ebar.size.x * (1.0 if goal == 0.0 else current / goal), ebar.size.y)), UI.GREEN)
	UI.label(_upgrade_layer, "当前等级  %.1f / %d XP" % [current, int(goal)] if goal > 0.0 else "已满级", Vector2(1000, 251), 15, UI.INK, "body", 500)
	UI.label(_upgrade_layer, "每次击杀 +5 XP，支线委托另有奖励", Vector2(1000, 283), 15, UI.MUTE, "body", 500)
	UI.label(_upgrade_layer, "成功撤离 +40 XP，再加背包物资价值的十分之一", Vector2(1000, 311), 15, UI.MUTE, "body", 500)
	var ey := 353.0
	for i in range(1, Game.EEXP_LEVELS.size() + 1):
		UI.label(_upgrade_layer, "Lv %d" % i, Vector2(1000, ey), 15, UI.GREEN if elv >= i else UI.MUTE, "body", 66)
		var perk := UI.label(_upgrade_layer, str(Game.EPERK_TEXT.get(i, "")), Vector2(1072, ey), 15, UI.GREEN if elv >= i else UI.MUTE, "body", 428)
		perk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ey += 36.0
	UI.label(_upgrade_layer, "已收集独特装备 %d 件" % Game.uniques_found.size(), Vector2(1000, 652), 14, UI.MUTE, "body", 500)

	UI.button(_upgrade_layer, "关 闭", Rect2(1330, 946, 190, 44), _close_upgrades, "normal", 20)
func _open_side() -> void:
	Sfx.ui("click")
	if _side_layer and is_instance_valid(_side_layer):
		_close_side()
		return
	_side_layer = Control.new()
	_side_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_side_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_side_layer)
	_rebuild_side_layer()

func _close_side() -> void:
	if _side_layer and is_instance_valid(_side_layer):
		_side_layer.queue_free()
	_side_layer = null
	_side_scroll = null
	_side_sel.clear()
	_side_item_detail = ""

func _rebuild_side_layer() -> void:
	if not is_instance_valid(_side_layer):
		return
	var scroll_position := _side_scroll.scroll_vertical if is_instance_valid(_side_scroll) else 0
	_side_scroll = null
	for child in _side_layer.get_children():
		_side_layer.remove_child(child)
		child.queue_free()
	var board := Game.side_board()
	var spec := Game.side_spec(_side_slot)
	var accepted := Game.side_accepted(_side_slot)
	var is_cat := str(spec.get("type", "")) == "collect_cat"
	var goal := int(spec.get("target", 1))
	var prog := Game.side_progress(_side_slot)
	var complete := Game.side_complete(_side_slot)
	_modal_shade(_side_layer, 0.84)
	UI.panel(_side_layer, Rect2(332, 118, 1256, 844), Color(0.028, 0.034, 0.034, 0.98), Color(0.42, 0.35, 0.22, 0.98), 2, 2)
	UI.label(_side_layer, "支线委托", Vector2(368, 142), 30, UI.INK, "body", 240)
	UI.label(_side_layer, "已完成 %d 单 · 每次交付后补充一单" % Game.side_done_count(), Vector2(1090, 153), 16, UI.MUTE, "body", 462, HORIZONTAL_ALIGNMENT_RIGHT)
	UI.hline(_side_layer, 368, 197, 1184, UI.AMBER_DIM)
	for slot in board.size():
		var y := 225.0 + slot * 124.0
		var selected := _side_slot == slot
		var row := UI.button(_side_layer, "", Rect2(368, y, 328, 108), _side_select.bind(slot), "primary" if selected else "normal")
		var ink := UI.BLACK if selected else UI.INK
		var title := Game.side_title(Game.side_spec(slot))
		var title_label := UI.label(row, title, Vector2(18, 12), 19, ink, "body", 292)
		title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var state := "待接取"
		if Game.side_accepted(slot):
			state = "可交付" if Game.side_complete(slot) else "进行中"
		UI.label(row, state, Vector2(18, 77), 14, ink if selected else UI.MUTE, "body", 284)
		row.tooltip_text = title
	UI.rect(_side_layer, Rect2(720, 225, 832, 213), Color(0.04, 0.048, 0.048, 0.95))
	var title_label := UI.label(_side_layer, Game.side_title(spec), Vector2(748, 242), 25, UI.AMBER, "body", 768)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var description := UI.label(_side_layer, Game.side_desc(spec), Vector2(748, 303), 17, UI.INK, "body", 768)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.label(_side_layer, "进度  %d / %d" % [prog, goal], Vector2(748, 389), 18, UI.GREEN if prog >= goal else UI.MUTE, "body", 230)
	UI.label(_side_layer, "奖励  %d 废料 + %d 探索经验" % [int(spec.get("scrap", 60)), int(spec.get("exp", spec.get("scrap", 60)))], Vector2(1030, 389), 16, UI.INK, "body", 486, HORIZONTAL_ALIGNMENT_RIGHT)
	if is_cat and accepted:
		_build_side_submission(spec, scroll_position)
	var can_claim := complete and (not is_cat or _side_sel.size() == goal)
	var claim_text := "接取委托"
	if accepted:
		claim_text = "提交并领取" if can_claim and is_cat else ("领取奖励" if can_claim else ("选择 %d 件提交物" % goal if is_cat and complete else "进行中"))
	var action := UI.button(_side_layer, claim_text, Rect2(720, 859, 270, 54), _side_action, "primary" if not accepted or can_claim else "ghost", 20)
	action.disabled = accepted and not can_claim
	UI.button(_side_layer, "关闭", Rect2(1320, 859, 232, 54), _close_side, "normal", 20)

func _build_side_submission(spec: Dictionary, scroll_position: int) -> void:
	var cat := str(spec.get("cat", ""))
	var goal := int(spec.get("target", 1))
	var cands := _side_candidates(cat)
	UI.label(_side_layer, "提交%s  %d / %d" % [str(Game.SIDE_CAT_NAMES.get(cat, "物资")), _side_sel.size(), goal], Vector2(728, 463), 17, UI.INK, "body", 424)
	UI.button(_side_layer, "自动挑选", Rect2(1255, 453, 138, 42), _side_autopick, "ghost", 16)
	UI.button(_side_layer, "清空", Rect2(1415, 453, 137, 42), _side_clearsel, "ghost", 16)
	var column := UI.scroll_column(_side_layer, Rect2(720, 514, 832, 251))
	_side_scroll = column.get_parent()
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 9)
	grid.add_theme_constant_override("v_separation", 9)
	column.add_child(grid)
	var help := ""
	if Game.is_touch() and not cands.is_empty():
		help = _side_item_detail if not _side_item_detail.is_empty() else "点按图标查看名称并选择物品"
	var detail := UI.label(_side_layer, help, Vector2(728, 782), 16, UI.MUTE, "body", 800)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for entry in cands:
		var picked := _side_sel_has(entry)
		var item := Game.item(str(entry["id"]))
		var source := "背包" if entry["src"] == "bag" else "仓库"
		var button := UI.button(grid, "", Rect2(), _side_toggle_sel.bind(entry), "primary" if picked else "ghost", 16)
		button.custom_minimum_size = Vector2(108, 94)
		button.mouse_filter = Control.MOUSE_FILTER_PASS
		button.tooltip_text = "%s · %s" % [item.get("name", entry["id"]), source]
		if not Game.is_touch():
			button.mouse_entered.connect(detail.set_text.bind(button.tooltip_text))
			button.mouse_exited.connect(detail.set_text.bind(""))
		UI.icon_rect(button, str(item.get("icon", "")), Rect2(12, 7, 84, 60))
		UI.label(button, source, Vector2(0, 66), 14, UI.BLACK if picked else UI.MUTE, "body", 108, HORIZONTAL_ALIGNMENT_CENTER)
	_side_scroll.set_deferred("scroll_vertical", scroll_position)
	if cands.is_empty():
		UI.label(column, "背包和仓库里没有可提交的物品。", Vector2.ZERO, 16, UI.MUTE, "body", 750)

func _side_select(slot: int) -> void:
	if slot == _side_slot:
		return
	_side_slot = slot
	_side_sel.clear()
	_side_item_detail = ""
	if is_instance_valid(_side_scroll):
		_side_scroll.scroll_vertical = 0
	Sfx.ui("click")
	call_deferred("_rebuild_side_layer")

func _side_candidates(cat: String) -> Array:
	# idx 必须是背包/仓库数组的真实下标（Game._consume_selected 按它校验并删除），
	# 不能用候选序号——否则混合库存下合法提交会被拒绝。
	var out: Array = []
	for i in Game.backpack.size():
		if str(Game.item(str(Game.backpack[i])).get("type", "")) == cat:
			out.append({"src": "bag", "id": str(Game.backpack[i]), "idx": i})
	for i in Game.stash.size():
		if str(Game.item(str(Game.stash[i])).get("type", "")) == cat:
			out.append({"src": "stash", "id": str(Game.stash[i]), "idx": i})
	return out

## 选中判定：按唯一索引（同名物品的条目各自独立）
func _side_sel_has(e: Dictionary) -> bool:
	var idx := int(e.get("idx", -1))
	for s2 in _side_sel:
		if int(s2.get("idx", -1)) == idx and str(s2.get("src", "")) == str(e.get("src", "")):
			return true
	return false

## 按 idx 移除选中项
func _side_sel_remove(e: Dictionary) -> void:
	var idx := int(e.get("idx", -1))
	for i in _side_sel.size():
		if int(_side_sel[i].get("idx", -1)) == idx and str(_side_sel[i].get("src", "")) == str(e.get("src", "")):
			_side_sel.remove_at(i)
			return

func _side_toggle_sel(e: Dictionary) -> void:
	var source := "背包" if e["src"] == "bag" else "仓库"
	_side_item_detail = "%s · %s" % [Game.item(str(e["id"])).get("name", e["id"]), source]
	if _side_sel_has(e):
		_side_sel_remove(e)
		Sfx.ui("click")
	elif _side_sel.size() < int(Game.side_spec(_side_slot).get("target", 1)):
		_side_sel.append(e)
		Sfx.ui("place")
	call_deferred("_rebuild_side_layer")

func _side_autopick() -> void:
	var spec := Game.side_spec(_side_slot)
	var goal := int(spec.get("target", 1))
	_side_sel = []
	for e in _side_candidates(str(spec.get("cat", ""))):
		if _side_sel.size() >= goal:
			break
		_side_sel.append(e)
	Sfx.ui("click")
	call_deferred("_rebuild_side_layer")

func _side_clearsel() -> void:
	_side_sel = []
	Sfx.ui("click")
	call_deferred("_rebuild_side_layer")

func _side_action() -> void:
	var spec := Game.side_spec(_side_slot)
	if Game.side_complete(_side_slot):
		var sel: Array = _side_sel if str(spec.get("type", "")) == "collect_cat" else []
		if str(spec.get("type", "")) == "collect_cat" and sel.size() != int(spec.get("target", 1)):
			return
		var r := Game.side_claim(sel, _side_slot)
		if not r.is_empty():
			Sfx.ui("place")
			_side_sel = []
			_side_item_detail = ""
			_toast("支线完成 +%d 废料" % int(r.get("scrap", 0)))
			_refresh_scrap()
			_refresh_stash()
			_refresh_stats()
			call_deferred("_rebuild_side_layer")
			return
		_toast("提交物校验失败，请重新选择。")
		Sfx.ui("error")
		return
	if Game.side_accept(_side_slot):
		_side_sel = []
		Sfx.ui("click")
		call_deferred("_rebuild_side_layer")
	else:
		Sfx.ui("error")

# ---------------------------------------------------------------- 制作台
func _open_craft() -> void:
	if is_instance_valid(_craft_layer):
		return
	Sfx.ui("click")
	_craft_status = ""
	_craft_layer = Control.new()
	_craft_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_craft_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_craft_layer)
	_rebuild_craft_layer()

func _close_craft() -> void:
	_craft_layer.hide()
	_craft_layer.queue_free()
	_craft_layer = null
	Sfx.ui("click")

func _rebuild_craft_layer() -> void:
	if not is_instance_valid(_craft_layer):
		return
	for child in _craft_layer.get_children():
		_craft_layer.remove_child(child)
		child.queue_free()
	_modal_shade(_craft_layer, 0.84)
	UI.panel(_craft_layer, Rect2(350, 124, 1220, 832), Color(0.028, 0.034, 0.034, 0.98), UI.AMBER_DIM, 2, 2)
	UI.label(_craft_layer, "制作台", Vector2(392, 146), 32, UI.INK, "body", 380)
	UI.label(_craft_layer, "废料 %d" % Game.scrap, Vector2(1218, 154), 22, UI.AMBER, "body", 310, HORIZONTAL_ALIGNMENT_RIGHT)
	UI.label(_craft_layer, "材料可从仓库和背包取用，成品放入仓库。", Vector2(392, 207), 17, UI.MUTE, "body", 1080)
	var column := UI.scroll_column(_craft_layer, Rect2(392, 264, 1136, 522))
	for recipe_id in Game.recipes:
		var recipe: Dictionary = Game.recipes[recipe_id]
		var output := Game.item(str(recipe["output"]))
		var row := Panel.new()
		row.custom_minimum_size = Vector2(0, 156)
		row.add_theme_stylebox_override("panel", UI.style(Color(0.043, 0.052, 0.052, 0.95), UI.AMBER_DIM, 1))
		column.add_child(row)
		UI.icon_rect(row, str(output.get("icon", "")), Rect2(18, 25, 110, 104))
		UI.label(row, str(output["name"]), Vector2(146, 13), 23, UI.INK, "body", 650)
		var requirements: Array[String] = []
		for group in recipe.get("materials", []):
			var names: Array[String] = []
			var available := 0
			for id in group["ids"]:
				names.append(str(Game.item(str(id))["name"]))
				available += Game.stash.count(id) + Game.backpack.count(id)
			requirements.append("%s（持有 %d / 需求 %d）" % [" 或 ".join(names), available, int(group.get("count", 1))])
		var materials := UI.label(row, "\n".join(requirements), Vector2(146, 58), 16, UI.MUTE, "body", 730)
		materials.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UI.label(row, "%d 废料" % int(recipe.get("scrap", 0)), Vector2(146, 114), 16, UI.AMBER, "body", 730)
		var issue := Game.craft_issue(str(recipe_id))
		var action := UI.button(row, "制作" if issue.is_empty() else issue, Rect2(886, 48, 208, 58), _craft_once.bind(str(recipe_id)), "primary", 19)
		action.disabled = not issue.is_empty()
	UI.label(_craft_layer, _craft_status, Vector2(392, 843), 18, UI.INK, "body", 864)
	UI.button(_craft_layer, "关闭", Rect2(1320, 830, 208, 58), _close_craft, "normal", 20)

func _craft_once(recipe_id: String) -> void:
	if Game.craft_recipe(recipe_id):
		var item := Game.item(str(Game.recipes[recipe_id]["output"]))
		_craft_status = "已制作 %s，成品已放入仓库。" % str(item["name"])
		Sfx.ui("place")
		_refresh_scrap()
		_refresh_stash()
	else:
		_craft_status = Game.craft_issue(recipe_id)
		Sfx.ui("error")
	call_deferred("_rebuild_craft_layer")

# ---------------------------------------------------------------- 联络人 / 任务
func _open_npcs() -> void:
	Sfx.ui("click")
	if _npc_layer and is_instance_valid(_npc_layer):
		return
	if Game.npcs.is_empty():
		_toast("没有可用的联络人数据。")
		return
	var ids := ["rina", "gordon", "miyu", "lucia", "marcus", "nadia", "jay", "samuel", "buddy", "victor"]
	if _npc_selected == "" or not Game.npcs.has(_npc_selected) or not Game.npc_unlocked(_npc_selected):
		_npc_selected = ids[0]
	_npc_layer = Control.new()
	_npc_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_npc_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_npc_layer)
	_modal_shade(_npc_layer, 0.84)
	UI.panel(_npc_layer, Rect2(260, 100, 1400, 880), Color(0.028, 0.034, 0.034, 0.98), Color(0.42, 0.35, 0.22, 0.98), 2, 2)
	UI.label(_npc_layer, "联络人", Vector2(288, 112), 32, UI.INK, "body", 260)
	UI.label(_npc_layer, "声望 %d" % Game.reputation, Vector2(520, 116), 14, UI.AMBER, "mono", 110, HORIZONTAL_ALIGNMENT_RIGHT)

	for i in ids.size():
		var nid: String = ids[i]
		if not Game.npcs.has(nid):
			continue
		var n: Dictionary = Game.npcs[nid]
		var unlocked := Game.npc_unlocked(nid)
		var text := "%s  /  %s" % [str(n.get("name", nid)), str(n.get("job", ""))]
		if not unlocked:
			text += "   / 声望 %d" % Game.npc_unlock_rep(nid)
		var b := UI.button(_npc_layer, text, Rect2(286, 186 + i * 66, 350, 58), Callable(self, "_select_npc").bind(nid), "ghost", 20)
		var face := UI.tex("res://assets/art/npc/" + str(n.get("face", "face_0")) + ".png")
		b.icon = face
		b.expand_icon = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_constant_override("icon_max_width", 46)
		b.add_theme_constant_override("h_separation", 8)
		if not unlocked:
			b.disabled = true
			b.add_theme_color_override("font_disabled_color", Color(0.40, 0.41, 0.38))
		elif nid == _npc_selected:
			b.add_theme_color_override("font_color", UI.AMBER)
			b.add_theme_stylebox_override("normal", UI.style(Color(0.12, 0.10, 0.055, 0.95), UI.AMBER_DIM, 1, 2))

	_draw_npc_detail()
	UI.close_button(_npc_layer, Rect2(1588, 112, 44, 44), _close_npcs)

func _select_npc(nid: String) -> void:
	_npc_selected = nid
	if _npc_layer and is_instance_valid(_npc_layer):
		_npc_layer.hide()
		_npc_layer.queue_free()
		_npc_layer = null
	_open_npcs()

func _draw_npc_detail() -> void:
	var n: Dictionary = Game.npc(_npc_selected)
	if n.is_empty():
		return
	UI.panel(_npc_layer, Rect2(670, 130, 960, 800), Color(0.022, 0.028, 0.028, 0.96), Color(0.22, 0.21, 0.17, 0.85))
	UI.panel(_npc_layer, Rect2(688, 150, 268, 344), Color(0.04, 0.048, 0.046, 0.95), Color(0.3, 0.27, 0.20, 0.9))
	var portrait := TextureRect.new()
	portrait.texture = UI.tex("res://assets/art/npc/" + str(n.get("face", "face_0")) + ".png")
	portrait.position = Vector2(694, 156)
	portrait.size = Vector2(256, 332)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_npc_layer.add_child(portrait)

	UI.label(_npc_layer, str(n.get("name", "")), Vector2(982, 148), 30, UI.INK, "body", 300)
	UI.label(_npc_layer, str(n.get("job", "")), Vector2(984, 190), 13, UI.AMBER, "mono", 300)
	UI.label(_npc_layer, str(n.get("bio", "")), Vector2(984, 220), 13, UI.MUTE, "body", 600).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.label(_npc_layer, "“%s”" % str(n.get("quote", "")), Vector2(984, 330), 13, UI.DIM, "body", 580).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.button(_npc_layer, "查看商店", Rect2(984, 420, 220, 46), Callable(self, "_open_shop").bind(_npc_selected), "primary", 20)

	var q: Dictionary = Game.current_quest(_npc_selected)
	var st: Dictionary = Game.quest_state(_npc_selected)
	UI.panel(_npc_layer, Rect2(690, 506, 918, 360), Color(0.035, 0.042, 0.040, 0.98), Color(0.24, 0.22, 0.17, 0.9))
	UI.label(_npc_layer, "委托任务", Vector2(712, 520), 22, UI.INK, "body", 240)
	if q.is_empty():
		UI.label(_npc_layer, "这位联络人暂时没有新的委托。", Vector2(712, 568), 15, UI.MUTE, "body", 800)
		return
	var type_names := {"kill": "击杀", "extract": "撤离", "collect": "收集", "investigate": "调查"}
	var tname := str(type_names.get(str(q.get("type", "")), "任务"))
	UI.label(_npc_layer, str(q.get("title", "")), Vector2(712, 558), 20, UI.AMBER, "body", 700)
	UI.label(_npc_layer, "%s / %s" % [tname, str(q.get("desc", ""))], Vector2(712, 600), 13, UI.MUTE, "body", 840).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var target := int(q.get("target", 1))
	var prog := Game.quest_progress(_npc_selected)
	var extra := ""
	if str(q.get("type", "")) == "collect":
		extra = "  /  目标：%s" % str(Game.item(str(q.get("target_item", ""))).get("name", ""))
	UI.label(_npc_layer, "进度  %d / %d%s" % [prog, target, extra], Vector2(712, 642), 16, UI.INK, "mono", 820)
	var reward_txt := "%d 废料" % int(q.get("reward_scrap", 0))
	var ri := str(q.get("reward_item", ""))
	if ri != "":
		reward_txt += "  +  %s" % str(Game.item(ri).get("name", ri))
	UI.label(_npc_layer, "奖励  %s" % reward_txt, Vector2(712, 680), 14, UI.GREEN, "body", 820)
	var accepted := bool(st.get("accepted", false))
	if not accepted:
		UI.button(_npc_layer, "接受任务", Rect2(712, 760, 220, 48), Callable(self, "_accept_quest").bind(_npc_selected), "primary", 20)
	elif Game.quest_complete(_npc_selected):
		UI.button(_npc_layer, "领取奖励", Rect2(712, 760, 220, 48), Callable(self, "_claim_quest").bind(_npc_selected), "primary", 20)
	else:
		UI.label(_npc_layer, "任务进行中", Vector2(712, 770), 15, UI.MUTE, "mono", 300)

func _accept_quest(nid: String) -> void:
	if Game.accept_quest(nid):
		Sfx.ui("place")
		_toast("已接受「%s」的委托。" % str(Game.npc(nid).get("name", nid)))
		_refresh_npc_layer()

func _claim_quest(nid: String) -> void:
	var q := Game.claim_quest(nid)
	if not q.is_empty():
		Sfx.ui("heavy")
		_toast("委托完成：%s（+%d 废料，声望 +1）" % [str(q.get("title", "")), int(q.get("reward_scrap", 0))])
		_refresh_scrap()
		_refresh_stash()
		_refresh_stats()
		_refresh_npc_layer()

func _refresh_npc_layer() -> void:
	if _npc_layer and is_instance_valid(_npc_layer):
		_npc_layer.hide()
		_npc_layer.queue_free()
		_npc_layer = null
	_open_npcs()

func _close_npcs() -> void:
	if _npc_layer and is_instance_valid(_npc_layer):
		_npc_layer.hide()
		_npc_layer.queue_free()
		_npc_layer = null

# ---------------------------------------------------------------- 商店
func _open_shop(npc_id: String = "") -> void:
	Sfx.ui("click")
	if _shop_layer and is_instance_valid(_shop_layer):
		return
	if npc_id == "" or not Game.npcs.has(npc_id):
		_toast("普通补给站已移除，请从联络人列表进入商店。")
		return
	_shop_vendor = npc_id
	var vendor := Game.npc(npc_id)
	_shop_layer = Control.new()
	_shop_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_shop_layer)
	_modal_shade(_shop_layer, 0.84)
	UI.panel(_shop_layer, Rect2(60, 100, 1780, 860), Color(0.028, 0.034, 0.034, 0.985), Color(0.46, 0.37, 0.23, 0.98), 2, 2)
	var shop_title := "补给站"
	var shop_sub := "军需官 / 用废料换命"
	if not vendor.is_empty():
		shop_title = "%s 的商店" % str(vendor.get("name", ""))
		shop_sub = "%s / 联络人商店" % str(vendor.get("job", ""))
	UI.label(_shop_layer, shop_title, Vector2(96, 128), 34, UI.INK, "body", 560)
	UI.label(_shop_layer, shop_sub, Vector2(100, 178), 15, UI.MUTE, "body", 560)
	UI.label(_shop_layer, "你的废料", Vector2(1150, 128), 12, UI.MUTE, "body", 120)
	UI.icon_rect(_shop_layer, "scrap", Rect2(1150, 154, 28, 28))
	var sl := UI.label(_shop_layer, str(Game.scrap), Vector2(1184, 150), 26, UI.AMBER, "body", 140)
	_scrap_labels.append(sl)
	UI.label(_shop_layer, "商人收购废料", Vector2(1360, 128), 12, UI.MUTE, "body", 150)
	UI.icon_rect(_shop_layer, "scrap", Rect2(1360, 154, 28, 28))
	_vendor_scrap_label = UI.label(_shop_layer, str(Game.vendor_scrap_of(npc_id)), Vector2(1394, 150), 26, UI.INK, "body", 180)
	UI.close_button(_shop_layer, Rect2(1736, 112, 44, 44), _close_shop)

	# 只保留两栏：左边是出击背包，右边是商人物品。仓库不在此界面展示。
	var bag_panel := Rect2(96, 230, 780, 680)
	var stock_panel := Rect2(900, 230, 860, 680)
	UI.panel(_shop_layer, bag_panel, Color(0.022, 0.028, 0.027, 0.96), Color(0.25, 0.23, 0.18, 0.9))
	UI.label(_shop_layer, "出击背包 / 出售", Vector2(116, 244), 20, UI.INK, "body", 320)
	var touch := Game.is_touch()
	UI.label(_shop_layer, "点选背包物品，再按出售" if touch else "右键出售 · 仓库物品需先放入背包", Vector2(116, 270), 13, UI.MUTE, "body", 560)
	var bag_model := InventoryModel.new(8, 6)
	Game.load_layout_into(bag_model, Game.backpack, Game.backpack_layout)
	_shop_bag_model = bag_model
	var bag_grid := preload("res://scripts/ShopGrid.gd").new()
	bag_grid.position = Vector2(286 + UI.ui_dx, 428)
	_shop_layer.add_child(bag_grid)
	bag_grid.setup(self, bag_model, 50.0, "bagsell")
	bag_grid.setup_details(_shop_layer, Rect2(116, 303, 740, 112))
	_shop_bag_grid = bag_grid
	if touch:
		bag_grid.bind_touch_action(UI.button(_shop_layer, "出售", Rect2(286, 746, 400, 60), bag_grid.confirm_touch_trade, "primary", 20))

	UI.panel(_shop_layer, stock_panel, Color(0.022, 0.028, 0.027, 0.96), Color(0.25, 0.23, 0.18, 0.9))
	UI.label(_shop_layer, "商店 / 购买与回购", Vector2(920, 244), 20, UI.INK, "body", 360)
	UI.label(_shop_layer, "点按购买 · 点选已售物品后可回购" if touch else "左键或右键购买 · 右键按卖出价回购", Vector2(920, 270), 13, UI.MUTE, "body", 720)
	var stock_model := InventoryModel.new(10, 8)
	for id in Game.shop_for(npc_id):
		stock_model.auto_place(str(id))
	_shop_stock_model = stock_model
	# 卖出后的回购条目（按卖出价）持久保存，重开商店仍在。
	for bb in Game.vendor_buyback_list(npc_id):
		_stock_add_buyback_priced(str(bb.get("id", "")), int(bb.get("price", 1)))
	var stock_grid := preload("res://scripts/ShopGrid.gd").new()
	stock_grid.position = Vector2(1080 + UI.ui_dx, 428)
	_shop_layer.add_child(stock_grid)
	stock_grid.setup(self, stock_model, 50.0, "buy")
	stock_grid.setup_details(_shop_layer, Rect2(920, 303, 820, 112))
	_shop_stock_grid = stock_grid
	if touch:
		stock_grid.bind_touch_action(UI.button(_shop_layer, "回购", Rect2(1080, 845, 500, 55), stock_grid.confirm_touch_trade, "primary", 20))
	UI.label(_shop_layer, "离开商店时，未回购的物品结算消失。", Vector2(116, 810), 13, UI.MUTE, "body", 740)

func _refresh_shop() -> void:
	for grid in [_shop_bag_grid, _shop_stock_grid]:
		if is_instance_valid(grid):
			grid.clear_touch_selection()
	_refresh_scrap()
	_sync_shop_bag_model()

## 背包栏与 Game.backpack 同步（购买/出售后重建）。
func _sync_shop_bag_model() -> void:
	if _shop_bag_model == null or not is_instance_valid(_shop_bag_model):
		return
	_shop_bag_model.clear()
	Game.load_layout_into(_shop_bag_model, Game.backpack, Game.backpack_layout)

## 背包栏右键出售：模型堆叠合并后索引与 Game.backpack 不一一对应，按 id 定位。
func _shop_bag_sell_at(idx: int) -> void:
	if _shop_bag_model == null or idx < 0 or idx >= _shop_bag_model.items.size():
		return
	var it: Dictionary = _shop_bag_model.items[idx]
	var id := str(it.get("id", ""))
	var cnt: int = _shop_bag_model.count_of(it)
	if Game.sell_backpack_to_vendor(_shop_vendor, id):
		if cnt > 1:
			it["count"] = cnt - 1
		else:
			_shop_bag_model.remove_at(idx)
		# 回购条目由 sell_backpack_to_vendor 写入 Game（卖出价，退界面保留）；
		# 同步把可见条目放上货架，本次进店就能回购。
		_stock_add_buyback_priced(id, Game.backpack_sell_value(id))
		Sfx.ui("heavy")
		_refresh_shop()
		_refresh_scrap()
	else:
		if not Game.backpack.has(id):
			_toast("背包里没有这件物品。")
		elif Game.vendor_scrap_of(_shop_vendor) < Game.backpack_sell_value(id):
			_toast("商人收购废料不足，暂时收不下 %s。" % str(Game.item(id).get("name", id)))
		else:
			_toast("这件物品暂时不能出售。")
		Sfx.ui("error")

func _sync_stash_layout() -> void:
	# 只补缺失条目和清掉失效条目，保留玩家手工摆位。
	Game.sync_stash_layout()

func _buy(id: String) -> void:
	if not Game.buy(id, _shop_vendor):
		if not Game.can_add_to_backpack(id):
			_toast("背包没有空位，放不下 %s。" % str(Game.item(id).get("name", id)))
		else:
			_toast("废料不足，买不起 %s。" % str(Game.item(id).get("name", id)))
		Sfx.ui("error")
		return
	Sfx.ui("heavy")
	Game.consume_vendor_unique(_shop_vendor, id)
	if _shop_stock_model:
		for i in _shop_stock_model.items.size():
			var stock_it: Dictionary = _shop_stock_model.items[i]
			if str(stock_it.get("id", "")) == id and not bool(stock_it.get("buyback", false)):
				var sc := _shop_stock_model.count_of(stock_it)
				if sc > 1:
					# 堆叠条目只扣 1 件，不能整堆消失。
					stock_it["count"] = sc - 1
					_shop_stock_model._rebuild_grid()
				else:
					_shop_stock_model.remove_at(i)
				break
	_refresh_shop()
	_refresh_stash()
	_refresh_stats()

## 把回购条目放进货架模型（price = 卖出价）。
func _stock_add_buyback_priced(id: String, price: int) -> void:
	if _shop_stock_model == null or id == "":
		return
	for y in _shop_stock_model.rows:
		for x in _shop_stock_model.cols:
			if _shop_stock_model.can_place(id, x, y, 0):
				_shop_stock_model.items.append({
					"id": id, "x": x, "y": y, "rot": 0, "count": 1,
					"buyback": true, "price": maxi(1, price),
				})
				_shop_stock_model._rebuild_grid()
				return

func _shop_buyback_from_stock(idx: int) -> void:
	if _shop_stock_model == null or idx < 0 or idx >= _shop_stock_model.items.size():
		return
	var it: Dictionary = _shop_stock_model.items[idx]
	if not bool(it.get("buyback", false)):
		return
	var id := str(it.get("id", ""))
	var price := int(it.get("price", Game.backpack_sell_value(id)))
	if Game.scrap < price or not Game.can_add_to_backpack(id):
		_toast("废料不足或背包没有空位，无法回购 %s。" % str(Game.item(id).get("name", id)))
		Sfx.ui("error")
		return
	Game.scrap -= price
	Game.backpack.append(id)
	Game.sync_backpack_layout()
	if _shop_vendor != "":
		Game.vendor_scrap[_shop_vendor] = Game.vendor_scrap_of(_shop_vendor) + price
	# 从持久回购列表移除该条目（同 id 同价视为 interchangeable）。
	Game.vendor_remove_buyback(_shop_vendor, id, price)
	var cnt: int = _shop_stock_model.count_of(it)
	if cnt > 1:
		it["count"] = cnt - 1
	else:
		_shop_stock_model.remove_at(idx)
	Game.save_game()
	Sfx.ui("place")
	_refresh_shop()
	_refresh_scrap()
	_refresh_stash()

func _close_shop() -> void:
	if _shop_layer and is_instance_valid(_shop_layer):
		_shop_layer.hide()
		_shop_layer.queue_free()
		_shop_layer = null
	# 离开商店：未回购的已售物品直接结算消失（回购状态不保留）。
	if _shop_vendor != "":
		Game.vendor_buybacks.erase(_shop_vendor)
	_shop_vendor = ""
	_shop_stock_model = null
	_shop_bag_model = null
	_shop_stock_grid = null
	_shop_bag_grid = null

func _refresh_scrap() -> void:
	for l in _scrap_labels:
		if is_instance_valid(l):
			l.text = str(Game.scrap)
	if _medkit_label and is_instance_valid(_medkit_label):
		_medkit_label.text = "背包 %d 件" % Game.backpack.size()
	if _stim_label and is_instance_valid(_stim_label):
		_stim_label.text = "仓库 %d 件" % Game.stash.size()
	if _vendor_scrap_label and is_instance_valid(_vendor_scrap_label):
		_vendor_scrap_label.text = str(Game.vendor_scrap_of(_shop_vendor))

# ---------------------------------------------------------------- 撤离结算弹窗
func _show_result() -> void:
	var r := Game.last_result
	var success: bool = r.get("success", false)
	_modal = Control.new()
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_modal)
	_modal_shade(_modal, 0.86)
	var col := UI.GREEN if success else UI.RED
	UI.panel(_modal, Rect2(520, 200, 880, 680), Color(0.03, 0.036, 0.036, 0.98), col * Color(1, 1, 1, 0.85), 2, 2)
	UI.rect(_modal, Rect2(520, 200, 880, 3), col)
	UI.label(_modal, "撤 离 成 功" if success else "任 务 失 败", Vector2(560, 232), 50, col, "body", 700)
	UI.hline(_modal, 560, 332, 800, Color(0.28, 0.26, 0.20, 0.8))

	UI.raid_result_content(_modal, 564, 790, success, r)

	UI.button(_modal, "回 到 营 地", Rect2(940, 792, 400, 56), _close_result, "primary", 22)

func _close_result() -> void:
	Sfx.ui("click")
	Game.clear_result()
	if _modal and is_instance_valid(_modal):
		_modal.queue_free()
		_modal = null

# ---------------------------------------------------------------- 重置
func _confirm_reset() -> void:
	if _modal and is_instance_valid(_modal):
		return
	_modal = Control.new()
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_modal)
	_modal_shade(_modal, 0.86)
	UI.panel(_modal, Rect2(660, 360, 600, 320), Color(0.03, 0.036, 0.036, 0.98), UI.RED * Color(1, 1, 1, 0.85), 2, 2)
	UI.label(_modal, "清除全部进度？", Vector2(700, 396), 30, UI.INK, "body", 520)
	UI.label(_modal, "仓库、废料与出击记录都会消失。这个操作不可撤销。", Vector2(700, 452), 15, UI.MUTE, "body", 520)
	UI.button(_modal, "确认清除", Rect2(700, 552, 230, 52), _do_reset, "danger", 20)
	UI.button(_modal, "取消", Rect2(950, 552, 230, 52), _close_modal, "ghost", 20)

func _close_modal() -> void:
	if _modal and is_instance_valid(_modal):
		_modal.hide()
		_modal.queue_free()
	_modal = null

func _do_reset() -> void:
	Game.wipe_save()
	Sfx.ui("error")
	main.goto_camp()
