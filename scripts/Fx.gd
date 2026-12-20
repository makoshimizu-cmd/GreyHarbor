extends Node2D
## 战局特效：曳光、火花、血液、碎块、伤害数字、枪口焰、爆炸、刀光。

var raid: Node
var decals: Node2D

var tex_blood: Texture2D
var tex_hit: Texture2D
var tex_spark: Texture2D
var tex_dust: Texture2D
var tex_fire: Texture2D
var tex_fire_ring: Texture2D
var tex_burst: Texture2D
var tex_ammo: Array[Texture2D] = []
var tex_swoosh_blade: Texture2D
var tex_swoosh_blunt: Texture2D
var tex_gun: Texture2D
var tex_gibs: Array[Texture2D] = []
var tex_decals: Array[Texture2D] = []

func _ready() -> void:
	tex_blood = UI.tex("res://assets/art/fx/vfx_blood_burst.png")
	tex_hit = UI.tex("res://assets/art/fx/vfx_blood_hit.png")
	tex_spark = UI.tex("res://assets/art/fx/vfx_spark.png")
	tex_dust = UI.tex("res://assets/art/fx/vfx_dust.png")
	tex_fire = UI.tex("res://assets/art/fx/fire_flame.png")
	tex_fire_ring = UI.tex("res://assets/art/fx/fire_ring.png")
	tex_burst = UI.tex("res://assets/art/fx/vfx_fire_burst.png")
	for av in ["res://assets/art/fx/res_ammo.png", "res://assets/art/fx/res_ammo_0.png",
			"res://assets/art/fx/res_ammo_1.png", "res://assets/art/fx/res_ammo_2.png",
			"res://assets/art/fx/res_ammo_3.png"]:
		tex_ammo.append(UI.tex(av))
	tex_swoosh_blade = UI.tex("res://assets/tapart/fx/fx_swing_blade/fx_swing_blade.png")
	tex_swoosh_blunt = UI.tex("res://assets/tapart/fx/fx_swing_blunt/fx_swing_blunt.png")
	tex_gun = UI.tex("res://assets/art/fx/fx_gun.png")
	for i in 7:
		tex_gibs.append(UI.tex("res://assets/art/fx/gib_%d.png" % i))
	for i in 3:
		tex_decals.append(UI.tex("res://assets/art/fx/blood_decal_%d.png" % i))

func tracer(from: Vector2, to: Vector2, color: Color = Color(1.0, 0.78, 0.38, 0.9), width: float = 2.0) -> void:
	var l := Line2D.new()
	l.points = PackedVector2Array([from, to])
	l.width = width
	l.default_color = color
	l.z_index = 4
	add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "modulate:a", 0.0, 0.09)
	tw.tween_callback(l.queue_free)

func impact(pos: Vector2, _dir: Vector2, blood_fx: bool = false) -> void:
	if blood_fx:
		var b := Sprite2D.new()
		b.texture = tex_blood if randf() > 0.4 else tex_hit
		b.position = pos
		b.scale = Vector2.ONE * randf_range(0.13, 0.22)
		b.rotation = randf_range(0, TAU)
		b.z_index = 5
		add_child(b)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(b, "scale", b.scale * 1.7, 0.18)
		tw.tween_property(b, "modulate:a", 0.0, 0.25)
		tw.chain().tween_callback(b.queue_free)
		blood_pool(pos, 0.7)
	else:
		var s := Sprite2D.new()
		s.texture = tex_spark
		s.position = pos
		s.scale = Vector2.ONE * randf_range(0.08, 0.16)
		s.rotation = randf_range(0, TAU)
		s.z_index = 5
		add_child(s)
		var tw2 := create_tween()
		tw2.set_parallel(true)
		tw2.tween_property(s, "scale", s.scale * 2.2, 0.22)
		tw2.tween_property(s, "modulate:a", 0.0, 0.24)
		tw2.chain().tween_callback(s.queue_free)
		dust(pos, 2)

func blood(pos: Vector2, _dir: Vector2, big: bool = false) -> void:
	var s := Sprite2D.new()
	s.texture = tex_blood
	s.position = pos + Vector2(0, -20)
	s.scale = Vector2.ONE * (randf_range(0.17, 0.25) if big else randf_range(0.09, 0.15))
	s.rotation = randf_range(0, TAU)
	s.z_index = 5
	add_child(s)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(s, "scale", s.scale * 1.5, 0.22)
	tw.tween_property(s, "modulate:a", 0.0, 0.30)
	tw.chain().tween_callback(s.queue_free)

	for i in (4 if big else 1):
		var g := Sprite2D.new()
		g.texture = tex_gibs[randi() % tex_gibs.size()]
		g.position = pos + Vector2(randf_range(-14, 14), randf_range(-40, -6))
		g.scale = Vector2.ONE * randf_range(0.07, 0.14)
		g.rotation = randf_range(0, TAU)
		g.z_index = 5
		add_child(g)
		var to := g.position + Vector2(randf_range(-70, 70), randf_range(-10, 26))
		var tw2 := create_tween()
		tw2.set_parallel(true)
		tw2.tween_property(g, "position", to, randf_range(0.35, 0.7)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw2.tween_property(g, "rotation", randf_range(-4, 4), 0.6)
		tw2.tween_property(g, "modulate:a", 0.0, 0.7)
		tw2.chain().tween_callback(g.queue_free)

	blood_pool(pos, 1.0 if big else 0.7)

func blood_pool(pos: Vector2, s: float = 1.0) -> void:
	if decals == null or tex_decals.is_empty():
		return
	if decals.get_child_count() > 70:
		decals.get_child(0).queue_free()
	var d := Sprite2D.new()
	d.texture = tex_decals[randi() % tex_decals.size()]
	d.position = pos
	d.scale = Vector2.ONE * randf_range(0.45, 0.8) * s
	d.rotation = randf_range(0, TAU)
	d.modulate = Color(1, 1, 1, 0.55)
	d.z_index = -2
	decals.add_child(d)

func damage_number(pos: Vector2, amount: int, crit: bool) -> void:
	var l := Label.new()
	l.text = str(amount) + ("!" if crit else "")
	l.add_theme_font_override("font", UI.font("display"))
	l.add_theme_font_size_override("font_size", 26 if crit else 19)
	l.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35) if crit else Color(0.95, 0.93, 0.86))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	l.position = pos + Vector2(randf_range(-8, 8), -60)
	l.z_index = 6
	add_child(l)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 46.0, 0.7).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.7).set_delay(0.15)
	tw.chain().tween_callback(l.queue_free)

func dust(pos: Vector2, n: int = 3) -> void:
	for i in n:
		var s := Sprite2D.new()
		s.texture = tex_dust
		s.position = pos + Vector2(randf_range(-12, 12), randf_range(-4, 4))
		s.scale = Vector2.ONE * randf_range(0.06, 0.13)
		s.modulate = Color(0.8, 0.76, 0.65, 0.35)
		s.z_index = 3
		add_child(s)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(s, "position", s.position + Vector2(randf_range(-30, 30), randf_range(-22, -6)), 0.5)
		tw.tween_property(s, "modulate:a", 0.0, 0.5)
		tw.chain().tween_callback(s.queue_free)

func muzzle(pos: Vector2, angle: float, scale_mul: float = 1.0) -> void:
	var s := Sprite2D.new()
	s.texture = tex_gun
	s.hframes = 5
	s.frame = randi() % 5
	s.position = pos
	s.rotation = angle
	s.scale = Vector2.ONE * 0.34 * scale_mul
	s.z_index = 7
	s.modulate = Color(1, 0.88, 0.62, 0.95)
	add_child(s)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(s, "scale", s.scale * 1.25, 0.07)
	tw.tween_property(s, "modulate:a", 0.0, 0.07)
	tw.chain().tween_callback(s.queue_free)

func explosion(pos: Vector2, radius: float) -> void:
	# 爆炸：火焰核心 + 扩散火环 + 火花尘埃（此前误用血渍贴图染绿，已换成火焰素材）
	var dia := 2.0 * radius   # 实际生效范围的直径
	var core := Sprite2D.new()
	core.texture = tex_burst if tex_burst else tex_fire
	core.position = pos
	core.scale = Vector2.ONE * 0.18
	core.modulate = Color(1, 1, 1, 0.95)
	core.z_index = 8
	add_child(core)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(core, "scale", Vector2.ONE * (dia * 0.75) / 396.0, 0.24)
	tw.tween_property(core, "modulate:a", 0.0, 0.38)
	tw.chain().tween_callback(core.queue_free)

	var ring := Sprite2D.new()
	ring.texture = tex_fire_ring
	ring.position = pos
	ring.scale = Vector2.ONE * 0.22
	ring.modulate = Color(1.0, 0.72, 0.35, 0.9)
	ring.z_index = 8
	add_child(ring)
	var tw2 := create_tween()
	tw2.set_parallel(true)
	tw2.tween_property(ring, "scale", Vector2.ONE * dia / 128.0, 0.3)
	tw2.tween_property(ring, "modulate:a", 0.0, 0.32)
	tw2.chain().tween_callback(ring.queue_free)

	var flash := PointLight2D.new()
	flash.texture = UI.tex("res://assets/art/light/radial.png")
	flash.position = pos
	flash.color = Color(1.0, 0.78, 0.45)
	flash.energy = 1.6
	flash.texture_scale = dia / 256.0
	add_child(flash)
	var tw3 := create_tween()
	tw3.tween_property(flash, "energy", 0.0, 0.3)
	tw3.tween_callback(flash.queue_free)

	# 尘土特效（新版 vfx_dust 云团）：爆炸四周腾起后消散
	for i in 4:
		var dp := Sprite2D.new()
		dp.texture = tex_dust
		dp.position = pos + Vector2(randf_range(-radius * 0.45, radius * 0.45), randf_range(-radius * 0.35, radius * 0.1))
		dp.scale = Vector2.ONE * (dia * 0.35) / 332.0 * randf_range(0.8, 1.1)
		dp.modulate = Color(1, 1, 1, 0.0)
		dp.z_index = 7
		add_child(dp)
		var twd := create_tween()
		twd.set_parallel(true)
		twd.tween_property(dp, "scale", Vector2.ONE * (dia * 0.5) / 332.0 * randf_range(0.9, 1.1), 0.5)
		twd.tween_property(dp, "modulate:a", 0.85, 0.15)
		twd.chain().tween_property(dp, "modulate:a", 0.0, 0.45)
		twd.chain().tween_callback(dp.queue_free)
	if raid:
		raid.shake(14.0)

## 换弹掉落特效：variant 0=弹条+匣 1=子弹条 2=霰弹 3=弹鼓 4=散装子弹
func reload_casings(pos: Vector2, variant: int, dur: float) -> void:
	if tex_ammo.is_empty():
		return
	var vi: int = clampi(variant, 0, tex_ammo.size() - 1)
	var sp := Sprite2D.new()
	sp.texture = tex_ammo[vi]
	sp.position = pos + Vector2(randf_range(-6, 6), randf_range(-10, 0))
	# 贴图按最长边统一缩到约 22px（与枪械视觉尺寸匹配）
	var _ak := 22.0 / maxf(1.0, maxf(float(sp.texture.get_width()), float(sp.texture.get_height())))
	sp.scale = Vector2.ONE * _ak
	sp.modulate = Color(1, 1, 1, 0.0)
	sp.z_index = 7
	add_child(sp)
	var drop_y: float = randf_range(26.0, 40.0)
	var drift_x: float = randf_range(-46.0, 46.0)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(sp, "modulate:a", 1.0, 0.12)
	tw.tween_property(sp, "position", sp.position + Vector2(drift_x * 0.5, -26.0), dur * 0.3).set_ease(Tween.EASE_OUT)
	tw.tween_property(sp, "position", sp.position + Vector2(drift_x, drop_y), dur * 0.85).set_ease(Tween.EASE_IN).set_delay(dur * 0.3)
	tw.tween_property(sp, "rotation", randf_range(-0.7, 0.7), dur * 0.85).set_delay(dur * 0.15)
	tw.tween_property(sp, "modulate:a", 0.0, dur * 0.2).set_delay(dur * 0.8)
	tw.chain().tween_callback(sp.queue_free)


## 换弹掉落的贴图序号（tex_ammo 顺序 = [res_ammo, _0, _1, _2, _3]）
## 用户规定：res_ammo_0 手枪 / res_ammo_2 霰弹 / res_ammo_1 冲锋枪 / res_ammo_3 狙击 / res_ammo 步枪
static func ammo_variant_for(weapon: Dictionary) -> int:
	match str(weapon.get("class", "pistol")):
		"pistol":
			return 1   # res_ammo_0
		"shotgun":
			return 3   # res_ammo_2
		"smg":
			return 2   # res_ammo_1
		"sniper":
			return 4   # res_ammo_3
	return 0   # 步枪 → res_ammo


func acid_trail(pos: Vector2) -> void:
	var s := Sprite2D.new()
	s.texture = tex_blood
	s.position = pos
	s.modulate = Color(0.45, 0.9, 0.3, 0.35)
	s.scale = Vector2.ONE * randf_range(0.04, 0.07)
	s.z_index = 4
	add_child(s)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(s, "scale", s.scale * 1.6, 0.2)
	tw.tween_property(s, "modulate:a", 0.0, 0.22)
	tw.chain().tween_callback(s.queue_free)

func acid_burst(pos: Vector2) -> void:
	for i in 6:
		var s := Sprite2D.new()
		s.texture = tex_blood
		s.position = pos
		s.modulate = Color(0.45, 0.9, 0.3, 0.8)
		s.scale = Vector2.ONE * randf_range(0.07, 0.15)
		s.z_index = 6
		add_child(s)
		var to := pos + Vector2(randf_range(-45, 45), randf_range(-40, 24))
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(s, "position", to, 0.35)
		tw.tween_property(s, "modulate:a", 0.0, 0.4)
		tw.chain().tween_callback(s.queue_free)
