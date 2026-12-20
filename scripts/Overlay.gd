extends ColorRect
## 全屏后处理：暗角、细颗粒、雨丝。纯 canvas_item shader，GL Compatibility 可用。

var shader_mat: ShaderMaterial

func _init() -> void:
	color = Color(0, 0, 0, 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	position = Vector2.ZERO
	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;

uniform float vignette_strength = 0.8;
uniform float rain_amount = 0.0;
uniform float grain_amount = 0.045;
uniform vec4 tint : source_color = vec4(0.03, 0.05, 0.06, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void fragment() {
	vec2 uv = UV;
	float d = distance(uv, vec2(0.5, 0.5));
	float vig = smoothstep(0.34, 0.92, d) * vignette_strength;

	float rain = 0.0;
	if (rain_amount > 0.001) {
		float x = uv.x * 1.45 + uv.y * 0.75;
		float a = fract(x * 150.0 + TIME * 0.85);
		float thick = smoothstep(0.990, 0.999, a) * smoothstep(0.02, 0.20, uv.y) * (1.0 - smoothstep(0.78, 1.0, uv.y));
		float b = fract(uv.x * 260.0 + uv.y * 31.0 + TIME * 0.22);
		float speck = step(0.997, b);
		rain = clamp(thick + speck * 0.5, 0.0, 1.0);
	}

	vec2 gp = uv * vec2(1920.0, 1080.0);
	float grain = (hash(gp + vec2(TIME * 37.0, TIME * 61.0)) - 0.5) * grain_amount;

	vec3 base = tint.rgb;
	vec3 rc = vec3(0.70, 0.78, 0.82);
	vec3 col = mix(base, rc, rain * rain_amount * 0.8);
	col += max(grain, 0.0);
	COLOR = vec4(col, vig * 0.85 + rain * 0.11 * rain_amount + abs(grain) * 0.6);
}
"""
	shader_mat = ShaderMaterial.new()
	shader_mat.shader = sh
	material = shader_mat

func _fit_viewport() -> void:
	UI.cover_viewport(self)

func set_rain(v: float) -> void:
	if shader_mat:
		shader_mat.set_shader_parameter("rain_amount", v)

func set_vignette(v: float) -> void:
	if shader_mat:
		shader_mat.set_shader_parameter("vignette_strength", v)
