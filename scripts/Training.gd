extends "res://scripts/Raid.gd"
## 单次训练的装备、补给和快捷栏全部保存在这个场景中。

enum Step { LOADOUT, LOOT, HEAL, FIRE, MELEE, EXTRACT }

const START := Vector2(1050, 1750)
const SUPPLY := START + Vector2(330, 0)
const TARGET := START + Vector2(660, -59)
const EXIT := START + Vector2(1080, 0)
const BANDAGE := "md_bandage"
const MELEE_ROUNDS := 2

class PracticeTarget extends Node2D:
	var hit := false
	var _area: Area2D

	func _ready() -> void:
		_area = Area2D.new()
		_area.collision_layer = 8
		_area.collision_mask = 0
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 30.0
		shape.shape = circle
		_area.add_child(shape)
		add_child(_area)
		z_index = 10

	func _draw() -> void:
		draw_rect(Rect2(-4, 20, 8, 50), Color("987b53"))
		draw_circle(Vector2.ZERO, 34, Color("171b1c"))
		draw_arc(Vector2.ZERO, 30, 0, TAU, 48, UI.AMBER, 4.0, true)
		draw_arc(Vector2.ZERO, 17, 0, TAU, 32, UI.INK, 2.0, true)
		draw_circle(Vector2.ZERO, 6, UI.AMBER)
		draw_string(UI.font("body"), Vector2(-100, -53), "射击靶", HORIZONTAL_ALIGNMENT_CENTER, 200, 20, UI.INK)

	func take_damage(_amount: int, _dir: Vector2, _critical: bool, _part: String, gun: bool) -> void:
		if not gun or hit:
			return
		hit = true
		_area.set_deferred("collision_layer", 0)
		hide()

var from_camp := false
var step := Step.LOADOUT
var _slots := ["", "", ""]
var _supply: Node
var _target: PracticeTarget
var _practice_enemy: Node
var _melee_wins := 0
var _next_enemy_t := 0.0
var _injured_hp := 0
var _guide: Control
var _exit_marker: Node2D
var _completion: Control
var _completion_shade: ColorRect
var _heading: Label
var _instruction: Label

func _init() -> void:
	training_mode = true
	preview = true
	layout = {
		"spawn": START, "extract": EXIT, "extract_r": 158.0,
		"roads": [Rect2(START - Vector2(190, 145), Vector2(1500, 290))],
		"lights": [{"pos": EXIT, "color": Color(0.5, 1.0, 0.45), "energy": 1.0, "scale": 2.5}],
		"walls": [
			Rect2(START - Vector2(220, 183), Vector2(1530, 24)),
			Rect2(START + Vector2(-220, 160), Vector2(1530, 24)),
			Rect2(START - Vector2(220, 160), Vector2(24, 322)),
			Rect2(START + Vector2(1286, -160), Vector2(24, 322)),
		],
		"spawn_plot": Vector2i(1, 2), "extract_plot": Vector2i(2, 2),
	}

func _ready() -> void:
	await super._ready()
	player.melee_hit.connect(_on_practice_melee_hit)
	_exit_marker = Node2D.new()
	_exit_marker.position = EXIT
	_exit_marker.z_index = -9
	_exit_marker.draw.connect(_draw_exit_marker)
	world.add_child(_exit_marker)
	_build_guide()
	_add_supply()
	var stock := InventoryModel.new(10, 8)
	for id in ["w_m1911", "ar_vest", "w_machete", "dot_sight"]:
		stock.auto_place(id)
	get_tree().paused = true
	if touch_controls:
		touch_controls.hide()
	inventory_ui.open_raid(model, stock, "training", "训练仓库", null, attachment_model)

func _process(delta: float) -> void:
	if not is_instance_valid(player) or game_over:
		return
	_update_camera(delta)
	_update_fog(delta)
	if step == Step.LOOT and model.count_id_total(BANDAGE) > 0:
		_set_step(Step.HEAL)
		_injured_hp = player.max_hp - 35
		player.hp = _injured_hp
		hud.log("已模拟受伤。现在使用一件绷带。", "info")
	if step == Step.HEAL and player.hp > _injured_hp and not player._healing:
		_set_step(Step.FIRE)
		_target = PracticeTarget.new()
		_target.position = TARGET
		world.add_child(_target)
	if step in [Step.LOOT, Step.HEAL] and _supply.depleted and model.count_id_total(BANDAGE) == 0 and not player._healing:
		_supply.queue_free()
		_add_supply()
		_set_step(Step.LOOT)
	if step == Step.FIRE and is_instance_valid(_target) and _target.hit:
		_set_step(Step.MELEE)
		_next_enemy_t = 0.45
	if step == Step.MELEE:
		_update_melee_practice(delta)
	_update_interaction(delta)
	_update_extraction(delta)

func _add_supply() -> void:
	_supply = _spawn_loot("supply", SUPPLY)
	_supply.set_custom("训练补给箱", "ac_ration_pouch", [BANDAGE, BANDAGE, "gold_watch"])

func _draw_exit_marker() -> void:
	var radius: float = layout["extract_r"]
	_exit_marker.draw_circle(Vector2.ZERO, radius, Color(0.42, 0.82, 0.35, 0.16))
	_exit_marker.draw_arc(Vector2.ZERO, radius, 0, TAU, 100, Color(0.55, 0.93, 0.44, 0.94), 3.0, true)

func _spawn_practice_enemy() -> void:
	var pos: Vector2 = player.global_position
	var approach := Vector2.RIGHT if pos.x < EXIT.x - 40 else Vector2.LEFT
	var spawn_pos := pos + approach * 205.0
	_practice_enemy = _spawn_zombie("walker", spawn_pos)
	if not is_instance_valid(_practice_enemy):
		return
	_practice_enemy.hp = 30
	_practice_enemy.max_hp = 30
	_practice_enemy.dmg = 5
	_practice_enemy.speed = 64.0
	_practice_enemy.attack_cd = 1.65
	_practice_enemy.alert(pos)
	hud.log("训练感染者出现。等它靠近，面向它挥砍。", "info")

func _on_practice_melee_hit(enemy: Node) -> void:
	if step != Step.MELEE or enemy != _practice_enemy or not enemy.dead:
		return
	_melee_wins += 1
	if _melee_wins >= MELEE_ROUNDS:
		_set_step(Step.EXTRACT)
	else:
		_set_step(Step.MELEE)

func _update_melee_practice(delta: float) -> void:
	if player.hp <= 20:
		player.heal(45)
		hud.log("训练补给已恢复生命，可以继续练习。", "good")
	if is_instance_valid(_practice_enemy):
		if not _practice_enemy.dead:
			return
		_practice_enemy = null
		_next_enemy_t = 0.75
	_next_enemy_t -= delta
	var firing: bool = touch_controls.fire_active if touch_controls != null else Input.is_action_pressed("fire")
	if _next_enemy_t <= 0.0 and not firing:
		_spawn_practice_enemy()

func on_zombie_killed(z: Node, _type_id: String) -> void:
	kills += 1
	if step == Step.MELEE and z == _practice_enemy:
		# Zombie.die 在近战命中信号之前触发，下一轮开始前再检查是否用近战击倒。
		_report_practice_kill.call_deferred(_melee_wins)

func _report_practice_kill(previous_wins: int) -> void:
	if step == Step.MELEE and previous_wins == _melee_wins:
		hud.log("射击击倒不计入近战练习，下一只会重新刷出。", "warn")

func can_close_training_inventory() -> bool:
	return step != Step.LOADOUT or (not player.weapon.is_empty() and not player.melee_weapon.is_empty() and not player.armor_item.is_empty())

func training_inventory_hint() -> String:
	if step == Step.LOADOUT:
		if can_close_training_inventory():
			return "1 / 6  整备完成。可以再装上配件，然后点右上角关闭。"
		return "1 / 6  从右侧拖入手枪、砍刀和护甲，分别装入「主武器」「近战武器」「护甲」。"
	if step == Step.LOOT:
		return "2 / 6  把绷带拖进背包，也可以等所有物品显现后点「全部拾取」。"
	if step == Step.HEAL:
		return "3 / 6  把背包中的绷带拖到快捷栏 1，关闭背包后即可使用。"
	return "关闭背包即可继续训练。训练物资仅供本次使用。"

func close_inventory() -> void:
	super.close_inventory()
	if step == Step.LOADOUT:
		_set_step(Step.LOOT)

func extraction_unlocked() -> bool:
	return step == Step.EXTRACT

func quick_slot_id(slot: int) -> String:
	return str(_slots[slot - 1]) if slot in [1, 2, 3] else ""

func assign_quick(slot: int, id: String) -> bool:
	if slot not in [1, 2, 3]:
		return false
	if not id.is_empty() and str(Game.item(id).get("type", "")) not in ["med", "stim", "explosive", "consumable"]:
		return false
	_slots[slot - 1] = id
	return true

func _build_guide() -> void:
	_guide = Control.new()
	_guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_guide)
	_fit_guide()
	get_viewport().size_changed.connect(_fit_guide)
	UI.panel(_guide, Rect2(517, 16, 886, 124), Color("101516"), UI.AMBER_DIM, 2, 2)
	_heading = UI.label(_guide, "", Vector2(541, 28), 23, UI.AMBER, "body", 825)
	_instruction = UI.label(_guide, "", Vector2(541, 65), 18, UI.INK, "body", 838)
	_instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.label(_guide, "仅供训练。随时打开暂停菜单跳过。", Vector2(541, 103), 13, UI.MUTE, "body", 820)
	_set_step(Step.LOADOUT)

func _fit_guide() -> void:
	UI.fit_menu(_guide)
	var parent := _guide.get_parent_control()
	_guide.position.y = (parent.get_global_transform_with_canvas().affine_inverse() * UI.safe_rect(_guide).position).y

func _set_step(next: int) -> void:
	step = next
	_exit_marker.visible = extraction_unlocked()
	var touch := Game.is_touch()
	match step:
		Step.LOADOUT:
			_heading.text = "1 / 6  出发前配装"
			_instruction.text = "把手枪、砍刀和护甲拖到对应装备槽，然后关闭背包。"
		Step.LOOT:
			_heading.text = "2 / 6  搜刮补给"
			_instruction.text = "向右移动，靠近补给箱后点「交互」。打开后把绷带拖进背包。" if touch else "用 WASD 向右，靠近补给箱后按 E。打开后把绷带拖进背包。"
		Step.HEAL:
			_heading.text = "3 / 6  使用物品"
			_instruction.text = "战斗中连续点两次底部快捷栏 1 使用绷带，等治疗结束。" if touch else "按 1 使用绷带，等治疗结束。"
		Step.FIRE:
			_heading.text = "4 / 6  瞄准与开火"
			_instruction.text = "对准右侧靶子，在开火圈内按住并拖出圈。松手停火。" if touch else "把鼠标移到右侧靶子上，按左键开火。右键精瞄，R 换弹。"
		Step.MELEE:
			_heading.text = "5 / 6  感染者近战练习  %d / %d" % [_melee_wins, MELEE_ROUNDS]
			_instruction.text = "点感染者转向，等它靠近后点「近战」。" if touch else "面朝靠近的感染者，等它进入刀的范围后按 F。"
		Step.EXTRACT:
			_heading.text = "6 / 6  呼叫撤离"
			_instruction.text = "向右进入绿色撤离区，点「交互」，在圈内停留 6 秒。" if touch else "向右进入绿色撤离区，按 E，在圈内停留 6 秒。"

func _succeed() -> void:
	if result_shown:
		return
	result_shown = true
	game_over = true
	extracting = false
	hud.set_extract(false, 0.0)
	_guide.hide()
	if touch_controls:
		touch_controls.hide()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Sfx.play("jingle_escape", -4.0)
	_completion = Control.new()
	_completion.process_mode = Node.PROCESS_MODE_ALWAYS
	hud.add_child(_completion)
	_completion_shade = UI.rect(_completion, Rect2(), Color(0.008, 0.012, 0.012, 0.90))
	_fit_completion()
	get_viewport().size_changed.connect(_fit_completion)
	UI.panel(_completion, Rect2(488, 306, 944, 448), Color("101516"), UI.GREEN, 2, 2)
	UI.label(_completion, "训练完成", Vector2(528, 351), 48, UI.GREEN, "body", 864, HORIZONTAL_ALIGNMENT_CENTER)
	UI.label(_completion, "你已完成配装、搜刮、治疗、射击、近战和撤离。", Vector2(528, 455), 23, UI.INK, "body", 864, HORIZONTAL_ALIGNMENT_CENTER)
	UI.label(_completion, "本次训练的装备、物资和进度会在离开时清除。", Vector2(528, 510), 20, UI.MUTE, "body", 864, HORIZONTAL_ALIGNMENT_CENTER)
	UI.button(_completion, "再练一次", Rect2(615, 610, 320, 64), func(): main.start_training(from_camp), "ghost", 24)
	UI.button(_completion, "返回营地" if from_camp else "返回标题", Rect2(985, 610, 320, 64), return_to_camp, "primary", 24)

func _fit_completion() -> void:
	UI.fit_menu(_completion)
	UI.cover_viewport(_completion_shade)

func return_to_camp() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if from_camp:
		main.goto_camp()
	else:
		main.goto_title()

func abandon_raid() -> void:
	return_to_camp()

func _exit_tree() -> void:
	# 重玩时旧场景在帧末移除，不能解除新场景的整备暂停。
	if not is_instance_valid(main) or main.current == self:
		super._exit_tree()
