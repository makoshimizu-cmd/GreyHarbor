extends PointLight2D
## 火焰 / 老旧灯管的轻微闪烁。

var base_energy := 1.0
var speed := 7.0
var _t := 0.0

func _ready() -> void:
	_t = randf() * 20.0

func _process(delta: float) -> void:
	_t += delta
	energy = base_energy * (0.90 + 0.08 * sin(_t * speed) + 0.04 * sin(_t * 19.7 + 1.3))
