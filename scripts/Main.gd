extends Node
## 场景调度：标题 / 营地 / 战局。也内置了截图参数，方便自动检查画面。

var current: Node = null
var _screen := "title"
var _shot_path := ""
var _shot_delay := 2.2
var _raid_loading := false
var _touch_help: CanvasLayer

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	for a in args:
		if a.begins_with("--screen="):
			_screen = a.split("=")[1]
		elif a.begins_with("--shot="):
			_shot_path = a.split("=")[1]
		elif a.begins_with("--delay="):
			_shot_delay = float(a.split("=")[1])
	if OS.get_cmdline_user_args().has("--loadall"):
		var dir := DirAccess.open("res://scripts")
		for f in dir.get_files():
			if f.ends_with(".gd"):
				var r = load("res://scripts/" + f)
				print("LOADALL ", f, " ok=", r != null)
	Game._force_touch = OS.get_cmdline_user_args().has("--forcetouch")
	Game.load_game()
	if args.has("--wipe"):
		Game.wipe_save()
	Game.settle_open_raid()   # 未结算战局兜底：战局中退出/强杀，按放弃规则补结算
	call_deferred("_boot")

func _boot() -> void:
	match _screen:
		"camp":
			goto_camp()
		"raid":
			start_raid(true)
		"raidreal":
			start_raid(false)
		"survive":
			start_survive()
		"training":
			start_training()
		_:
			goto_title()
	if _shot_path != "":
		_take_shot()

func _swap(node: Node) -> void:
	if current and is_instance_valid(current):
		current.queue_free()
	current = node
	add_child(node)

func goto_title() -> void:
	var t := preload("res://scripts/Title.gd").new()
	t.main = self
	_swap(t)

func goto_camp() -> void:
	var c := preload("res://scripts/Camp.gd").new()
	c.main = self
	_swap(c)

func start_training(from_camp: bool = false) -> void:
	get_tree().paused = false
	var training := preload("res://scripts/Training.gd").new()
	training.main = self
	training.from_camp = from_camp
	_swap(training)

func show_touch_help() -> void:
	if is_touch_help_open():
		return
	_touch_help = CanvasLayer.new()
	_touch_help.layer = 60
	_touch_help.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_touch_help)
	var help := preload("res://scripts/TouchHelp.gd").new()
	_touch_help.add_child(help)
	help.closed.connect(func():
		_touch_help.queue_free()
		_touch_help = null)

func is_touch_help_open() -> bool:
	return is_instance_valid(_touch_help)

func start_raid(preview: bool = false) -> void:
	if _raid_loading:
		return
	var r := preload("res://scripts/Raid.gd").new()
	r.main = self
	r.preview = preview
	if not preview and DisplayServer.get_name() != "headless":
		_raid_loading = true
		r.build_incrementally = true
		var loading := CanvasLayer.new()
		loading.layer = 100
		add_child(loading)
		var cover := ColorRect.new()
		cover.color = Color(0.02, 0.025, 0.023)
		loading.add_child(cover)
		cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var message := Label.new()
		message.text = "正在准备封锁区…"
		message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		message.add_theme_font_override("font", UI.font("body"))
		message.add_theme_font_size_override("font_size", 30)
		message.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cover.add_child(message)
		message.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		r.setup_finished.connect(func():
			_raid_loading = false
			loading.queue_free())
		await RenderingServer.frame_post_draw
	if not preview:
		Game.begin_raid()
		r.start_supplies = Game.pull_supplies()
	else:
		r.start_supplies = ["medkit", "stim"]
	_swap(r)

## 丧尸潮：波次生存 demo，不读写搜打撤存档。
func start_survive() -> void:
	var s := preload("res://scripts/Survive.gd").new()
	s.main = self
	_swap(s)

func _take_shot() -> void:
	await get_tree().create_timer(_shot_delay).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_shot_path)
	print("SHOT_SAVED ", _shot_path)
	get_tree().quit()
