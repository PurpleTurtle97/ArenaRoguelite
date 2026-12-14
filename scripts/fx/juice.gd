extends Node
## Game feel ("juice"): hitstop (a split-second freeze on big hits), a screen flash and a
## colour-fringe pulse for explosions. One node lives under the scene root, created on
## first use. Camera kick, FOV punch and shake live on the player (add_kick, fov_punch,
## add_shake).
## Use:  const Juice = preload("res://scripts/fx/juice.gd")   Juice.hitstop(self, 0.08)

const OVERLAY_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float fringe = 0.0;
uniform vec4 flash : source_color = vec4(1.0, 1.0, 1.0, 0.0);
void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - vec2(0.5);
	float k = fringe * dot(d, d) * 4.0;
	vec3 c;
	c.r = textureLod(screen_tex, uv + d * k, 0.0).r;
	c.g = textureLod(screen_tex, uv, 0.0).g;
	c.b = textureLod(screen_tex, uv - d * k, 0.0).b;
	c = mix(c, flash.rgb, flash.a);
	c *= 1.0 - fringe * dot(d, d) * 3.0;  // darken the edges a touch during the pulse
	COLOR = vec4(c, 1.0);
}
"""

## Tests turn this off so time never slows down mid-check.
static var hitstop_enabled := true

var _rect: ColorRect
var _mat: ShaderMaterial
var _fringe := 0.0
var _fringe_decay := 1.0
var _flash := Color(1, 1, 1, 0)
var _flash_decay := 1.0
var _hitstop_until := 0


static func get_juice(context: Node) -> Node:
	if context == null or not context.is_inside_tree():
		return null
	var root := context.get_tree().root
	var j := root.get_node_or_null("Juice")
	if j == null:
		j = load("res://scripts/fx/juice.gd").new()
		j.name = "Juice"
		root.add_child(j)
	return j


## Freeze (nearly) for `duration` real seconds. Longer calls win over shorter ones.
static func hitstop(context: Node, duration := 0.06, time_scale := 0.05) -> void:
	var j = get_juice(context)
	if j == null or not hitstop_enabled:
		return
	j._hitstop_until = maxi(j._hitstop_until, Time.get_ticks_msec() + int(duration * 1000.0))
	Engine.time_scale = time_scale


## Tint the whole screen for a moment (e.g. white-violet flash on a big explosion).
static func flash(context: Node, color: Color, strength := 0.35, duration := 0.25) -> void:
	var j = get_juice(context)
	if j == null:
		return
	j._flash = Color(color.r, color.g, color.b, maxf(j._flash.a, strength))
	j._flash_decay = strength / maxf(duration, 0.01)


## Colour fringing / lens kick at the screen edges.
static func fringe(context: Node, amount := 0.03, duration := 0.35) -> void:
	var j = get_juice(context)
	if j == null:
		return
	j._fringe = maxf(j._fringe, amount)
	j._fringe_decay = amount / maxf(duration, 0.01)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var layer := CanvasLayer.new()
	layer.layer = 0  # under the HUD
	add_child(layer)
	_rect = ColorRect.new()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = OVERLAY_SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = shader
	_rect.material = _mat
	_rect.visible = false
	layer.add_child(_rect)


func _process(_delta: float) -> void:
	# Real time, so it keeps working during hitstop.
	var dt := 1.0 / maxf(Engine.get_frames_per_second(), 30.0)
	if _hitstop_until > 0 and Time.get_ticks_msec() >= _hitstop_until:
		_hitstop_until = 0
		Engine.time_scale = 1.0
	_fringe = maxf(_fringe - _fringe_decay * dt, 0.0)
	_flash.a = maxf(_flash.a - _flash_decay * dt, 0.0)
	_rect.visible = _fringe > 0.0 or _flash.a > 0.0
	if _rect.visible:
		_mat.set_shader_parameter("fringe", _fringe)
		_mat.set_shader_parameter("flash", _flash)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
