extends Node
## 极简音频池：音效多声道 + BGM 交叉淡入。

const SFX_DIR := "res://assets/audio/sfx/"
const BGM_DIR := "res://assets/audio/bgm/"
const VOICES := 24

var _players: Array[AudioStreamPlayer] = []
var _cache: Dictionary = {}
var _music: Array[AudioStreamPlayer] = []
var _music_idx := 0
var _music_name := ""
var _music_volume_db := -9.0
var _fade_tween: Tween
var _silent := false   # headless 的 Dummy 声卡驱动从不 mix，停止的播放实例永远不会被摘除（退出报泄漏）；无界面时直接不发声

func _ready() -> void:
	_silent = DisplayServer.get_name() == "headless"
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Master"
		m.volume_db = -80.0
		add_child(m)
		m.finished.connect(_on_music_finished.bind(i))
		_music.append(m)

func _on_music_finished(idx: int) -> void:
	if idx == _music_idx and _music_name != "":
		var m := _music[idx]
		m.volume_db = -60.0
		m.play()
		var tw := create_tween()
		tw.tween_property(m, "volume_db", _music_volume_db + linear_to_db(clampf(float(Game.settings.get("music", 0.55)), 0.02, 1.0)), 2.0)

func play(snd_name: String, volume_db: float = 0.0, pitch: float = 1.0, pitch_var: float = 0.06) -> void:
	if _silent:
		return
	var st := _get_stream(SFX_DIR + snd_name + ".wav")
	if st == null:
		return
	for p in _players:
		if not p.playing:
			p.stream = st
			p.volume_db = volume_db + linear_to_db(clampf(float(Game.settings.get("sfx", 0.85)), 0.05, 1.0))
			p.pitch_scale = maxf(0.05, pitch + randf_range(-pitch_var, pitch_var))
			p.play()
			return

func play_at(snd_name: String, pos: Vector2, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	## 用简单的距离衰减模拟空间感。
	var cam := get_viewport().get_camera_2d()
	var att := 0.0
	if cam:
		var d := cam.global_position.distance_to(pos)
		att = -clampf((d - 260.0) / 26.0, 0.0, 26.0)
	play(snd_name, volume_db + att, pitch)

func _get_stream(path: String) -> AudioStream:
	if _cache.has(path):
		return _cache[path]
	if not ResourceLoader.exists(path):
		return null
	var st = load(path)
	_cache[path] = st
	return st

func music(snd_name: String, volume: float = -9.0, fade: float = 0.6) -> void:
	if _music_name == snd_name:
		return
	var path := BGM_DIR + snd_name + ".wav"
	var st := _get_stream(path)
	if st == null:
		return
	_music_name = snd_name
	_music_volume_db = volume
	if _silent:
		return   # 无界面：只记状态，不创建 AudioServer 播放实例
	var cur := _music[_music_idx]
	var nxt := _music[1 - _music_idx]
	_music_idx = 1 - _music_idx
	nxt.stream = st
	nxt.volume_db = -60.0
	nxt.play()
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.set_parallel(true)
	_fade_tween.tween_property(nxt, "volume_db", volume + linear_to_db(clampf(float(Game.settings.get("music", 0.55)), 0.02, 1.0)), fade)
	if cur.playing:
		_fade_tween.tween_property(cur, "volume_db", -60.0, fade)
		_fade_tween.chain().tween_callback(cur.stop)

func stop_music(fade: float = 0.5) -> void:
	_music_name = ""
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	# 两个 player 可能同时在播（交叉淡入中途停止），必须并行淡出。
	_fade_tween.set_parallel(true)
	for m in _music:
		if m.playing:
			_fade_tween.tween_property(m, "volume_db", -60.0, fade)
	_fade_tween.chain().tween_callback(_stop_all)

func _stop_all() -> void:
	for m in _music:
		m.stop()

func _exit_tree() -> void:
	# 退出时停掉所有音频并解除引用：正在播放的 BGM 播放实例归 AudioServer 持有，
	# 不主动停掉会在退出时报 AudioStreamPlaybackWAV / BGM 资源泄漏（Resource still in use）
	for m in _music:
		m.stop()
		m.stream = null
	for p in _players:
		p.stop()
		p.stream = null
	_cache.clear()
	_music_name = ""

func ui(kind: String = "click") -> void:
	match kind:
		"hover": play("ui_button", -16.0, 1.35, 0.03)
		"click": play("ui_button", -9.0, 1.0, 0.04)
		"heavy": play("ui_button_heavy", -8.0, 1.0, 0.03)
		"cancel": play("ui_cancel", -10.0, 1.0)
		"error": play("ui_error", -8.0, 1.0)
		"grab": play("ui_grab", -8.0, 1.0)
		"place": play("ui_place", -8.0, 1.0)
		"rotate": play("ui_rotate", -8.0, 1.0)
		"pickup": play("loot_pickup", -6.0, 1.0)
