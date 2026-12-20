extends Node2D
## 吐毒者的酸液弹。

var raid: Node
var dir := Vector2.RIGHT
var dmg := 12
var speed := 340.0
var life := 2.6
var _t := 0.0
var _trail := 0.0
var _sprite: Sprite2D

func setup(p_raid: Node, pos: Vector2, p_dir: Vector2, p_dmg: int) -> void:
	raid = p_raid
	global_position = pos
	dir = p_dir.normalized()
	dmg = p_dmg
	_sprite = Sprite2D.new()
	_sprite.texture = UI.tex("res://assets/art/fx/eshot_spit.png")
	_sprite.scale = Vector2(0.22, 0.22)
	var m: float = maxf(_sprite.texture.get_width(), _sprite.texture.get_height())
	_sprite.scale = Vector2.ONE * (52.0 / m)
	_sprite.rotation = dir.angle() + PI * 0.5
	add_child(_sprite)

	var li := PointLight2D.new()
	li.texture = UI.tex("res://assets/art/light/radial.png")
	li.color = Color(0.55, 1.0, 0.35)
	li.energy = 0.8
	li.texture_scale = 0.5
	add_child(li)

func _physics_process(delta: float) -> void:
	_t += delta
	life -= delta
	var from := global_position
	var to := global_position + dir * speed * delta
	global_position = to
	_sprite.rotation += delta * 5.0
	_trail -= delta
	if _trail <= 0.0:
		_trail = 0.05
		raid.fx.acid_trail(global_position)

	var q := PhysicsRayQueryParameters2D.create(from, to, 1)
	var hit := get_world_2d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		_burst()
		return

	if is_instance_valid(raid.player) and raid.player.alive:
		if global_position.distance_to(raid.player.global_position + Vector2(0, -30)) < 30.0:
			raid.player.take_damage(dmg, global_position, "acid")
			_burst()
			return

	if life <= 0.0:
		_burst()

func _burst() -> void:
	raid.fx.acid_burst(global_position)
	Sfx.play_at("enemy_shot_acid", global_position, -8.0, 1.0)
	queue_free()
