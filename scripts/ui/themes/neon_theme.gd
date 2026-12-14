extends RefCounted
## "neon" HUD theme - futuristic (the magneto ninja, era VI). Clean condensed type, glass
## panels, glow. Health is a slanted, segmented bar (Apex-style) with a thin cyan barrier
## strip above it; ability slots are chamfered glass tiles with a smooth radial cooldown
## sweep. Shapes are drawn with SDF shaders so every edge is anti-aliased and smooth at any
## size; values ease instead of jumping. See scripts/ui/hud.gd for what a theme builds.

const HUD = preload("res://scripts/ui/hud.gd")
const DB = preload("res://scripts/relics/relic_db.gd")

const ACCENT := Color(0.72, 0.55, 1.0)       # violet
const ACCENT_HI := Color(0.93, 0.88, 1.0)
const CYAN := Color(0.4, 0.95, 1.0)
const DANGER := Color(1.0, 0.24, 0.38)
const TEXT := Color(0.94, 0.92, 1.0)
const TEXT_DIM := Color(0.68, 0.64, 0.8)

const HEALTH_SHADER := """
shader_type canvas_item;
uniform vec2 px = vec2(380.0, 52.0);
uniform float fill = 1.0;
uniform float trail = 1.0;
uniform float shield = 0.0;
uniform float segments = 4.0;
uniform float flash = 0.0;
uniform float low = 0.0;
uniform vec4 hp_a : source_color = vec4(0.97, 0.95, 1.0, 1.0);
uniform vec4 hp_b : source_color = vec4(0.70, 0.55, 1.0, 1.0);
uniform vec4 trail_c : source_color = vec4(1.0, 0.3, 0.6, 1.0);
uniform vec4 shield_c : source_color = vec4(0.4, 0.95, 1.0, 1.0);
uniform vec4 danger : source_color = vec4(1.0, 0.24, 0.38, 1.0);
const float SLANT = 0.32;
const float PAD = 8.0;

float sd_box(vec2 p, vec2 h) {
	vec2 q = abs(p) - h;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
}

// A row of slanted segments between y0 and y1. Returns distance; u = position along (0..1).
float bar(vec2 p, float y0, float y1, float base_y, out float u) {
	float x0 = PAD;
	float x1 = px.x - PAD - (base_y - PAD) * SLANT;
	vec2 q = vec2(p.x - (base_y - p.y) * SLANT, p.y);
	u = (q.x - x0) / (x1 - x0);
	float sw = (x1 - x0) / segments;
	float i = clamp(floor((q.x - x0) / sw), 0.0, segments - 1.0);
	vec2 c = vec2(x0 + (i + 0.5) * sw, (y0 + y1) * 0.5);
	return sd_box(q - c, vec2(sw * 0.5 - 1.5, (y1 - y0) * 0.5));
}

vec4 over(vec4 under, vec4 top) {
	float a = top.a + under.a * (1.0 - top.a);
	vec3 c = (top.rgb * top.a + under.rgb * under.a * (1.0 - top.a)) / max(a, 0.0001);
	return vec4(c, a);
}

void fragment() {
	vec2 p = UV * px;
	float base_y = px.y - PAD;
	float u;
	float d = bar(p, PAD + 9.0, base_y, base_y, u);
	float us;
	float ds = bar(p, PAD, PAD + 5.0, base_y, us);
	float pulse = 0.5 + 0.5 * sin(TIME * 10.0);
	vec4 hp_top = mix(hp_a, danger * 1.15, low * (0.75 + 0.25 * pulse));
	vec4 hp_bot = mix(hp_b, danger * 0.8, low);
	vec4 col = vec4(0.0);
	// Glow under the filled part.
	float lit = step(u, fill);
	col.rgb = hp_bot.rgb;
	col.a = exp(-max(d, 0.0) / 5.0) * 0.35 * lit * step(0.0, d);
	float sl = step(us, shield);
	col = over(col, vec4(shield_c.rgb, exp(-max(ds, 0.0) / 4.0) * 0.4 * sl * step(0.0, ds)));
	// Main bar.
	float a = clamp(0.5 - d, 0.0, 1.0);
	if (a > 0.0) {
		float k = smoothstep(base_y, PAD + 9.0, p.y);
		vec4 c = vec4(0.05, 0.03, 0.10, 0.62);
		if (u < fill) {
			c = mix(hp_bot, hp_top, k);
			float sweep = exp(-pow((u - fract(TIME * 0.22) * 1.8 + 0.4) * 9.0, 2.0)) * 0.35;
			c.rgb += vec3(sweep);
			c.rgb += vec3(1.0) * exp(-abs(u - fill) * px.x * 0.25) * 0.8;
		} else if (u < trail) {
			c = vec4(trail_c.rgb, 0.9);
		}
		float rim = clamp(1.5 + d, 0.0, 1.0);
		c.rgb = mix(c.rgb, hp_b.rgb * 1.2, rim * (u < fill ? 0.25 : 0.55));
		c.a = max(c.a, rim * 0.6);
		c.rgb = mix(c.rgb, vec3(1.0), flash * 0.6 * step(u, fill));
		col = over(col, vec4(c.rgb, c.a * a));
	}
	// Barrier strip.
	float as_ = clamp(0.5 - ds, 0.0, 1.0);
	if (as_ > 0.0) {
		vec4 c = us < shield ? vec4(shield_c.rgb * 1.1, 0.95) : vec4(shield_c.rgb, 0.12);
		col = over(col, vec4(c.rgb, c.a * as_));
	}
	COLOR = col;
}
"""

const SLOT_SHADER := """
shader_type canvas_item;
uniform vec2 px = vec2(76.0, 76.0);
uniform sampler2D icon_tex : filter_linear_mipmap;
uniform float has_icon = 1.0;
uniform float cd = 0.0;
uniform float flash = 0.0;
uniform float ult = 0.0;
uniform float ready = 1.0;
uniform vec4 accent : source_color = vec4(0.72, 0.55, 1.0, 1.0);
const float PAD = 10.0;

float shape(vec2 p, vec2 h, float ch) {
	vec2 q = abs(p) - h;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
	float cut = h.x + h.y - ch;
	d = max(d, ((-p.x - p.y) - cut) * 0.7071);
	d = max(d, ((p.x + p.y) - cut) * 0.7071);
	return d;
}

vec4 over(vec4 under, vec4 top) {
	float a = top.a + under.a * (1.0 - top.a);
	vec3 c = (top.rgb * top.a + under.rgb * under.a * (1.0 - top.a)) / max(a, 0.0001);
	return vec4(c, a);
}

void fragment() {
	vec2 p = UV * px - px * 0.5;
	vec2 h = px * 0.5 - PAD;
	float ch = mix(11.0, 15.0, ult);
	float d = shape(p, h, ch);
	vec4 col = vec4(0.0);
	float glow = mix(0.12, 0.5, ready) + flash * 0.6;
	col = vec4(accent.rgb, exp(-max(d, 0.0) / 6.0) * glow * step(0.0, d));
	if (flash > 0.0) {
		float r = abs(d - (1.0 - flash) * 9.0);
		col = over(col, vec4(accent.rgb * 1.3, clamp(1.5 - r, 0.0, 1.0) * flash));
	}
	float a = clamp(0.5 - d, 0.0, 1.0);
	if (a > 0.0) {
		float k = UV.y;
		vec4 c = vec4(mix(vec3(0.09, 0.06, 0.16), vec3(0.03, 0.02, 0.07), k), 0.78);
		c.rgb += accent.rgb * 0.08 * (1.0 - k);
		if (has_icon > 0.5) {
			vec2 iuv = p / (h * 1.7) + 0.5;
			if (iuv.x > 0.0 && iuv.x < 1.0 && iuv.y > 0.0 && iuv.y < 1.0) {
				vec4 ic = texture(icon_tex, iuv);
				float grey = dot(ic.rgb, vec3(0.3, 0.55, 0.15));
				ic.rgb = mix(vec3(grey) * 0.55, ic.rgb, ready);
				c.rgb = mix(c.rgb, ic.rgb, ic.a * mix(0.55, 1.0, ready));
			}
		}
		// Radial recharge sweep: the dark part shrinks clockwise from the top.
		if (cd > 0.0) {
			float t = fract(atan(p.x, -p.y) / 6.28318 + 1.0);
			float covered = step(t, cd);
			c.rgb = mix(c.rgb, c.rgb * 0.28, covered);
			float edge = abs(t - cd) * length(p) * 6.28318;
			c.rgb += accent.rgb * clamp(1.5 - edge, 0.0, 1.0) * 0.9 * step(4.0, length(p));
		}
		float rim = clamp(1.6 + d, 0.0, 1.0);
		c.rgb = mix(c.rgb, mix(accent.rgb * 0.5, accent.rgb * 1.2, ready), rim);
		if (ult > 0.5) {
			float inner = clamp(1.0 - abs(d + 4.5), 0.0, 1.0);
			c.rgb = mix(c.rgb, accent.rgb, inner * 0.5 * (0.6 + 0.4 * ready));
		}
		col = over(col, vec4(c.rgb, c.a * a + rim * a * 0.2));
	}
	COLOR = col;
}
"""


static var _fonts := {}


static func font(weight := "SemiBold", spacing := 1) -> Font:
	var key := "%s%d" % [weight, spacing]
	if _fonts.has(key):
		return _fonts[key]
	var path := "res://assets/fonts/InterDisplay-%s.otf" % weight
	if not ResourceLoader.exists(path):
		return null
	var fv := FontVariation.new()
	fv.base_font = load(path)
	fv.spacing_glyph = spacing
	_fonts[key] = fv
	return fv


static func label(size: int, color: Color, weight := "SemiBold", spacing := 1) -> Label:
	var l := Label.new()
	var f := font(weight, spacing)
	if f:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.05, 0.0, 0.12, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


const SCRIM_SHADER := """
shader_type canvas_item;
void fragment() {
	float k = smoothstep(0.0, 1.0, UV.y);
	float side = 1.0 - smoothstep(0.0, 0.55, abs(UV.x - 0.5)) * 0.35;
	COLOR = vec4(0.02, 0.0, 0.06, k * k * 0.5 * side);
}
"""


static func build(hud: Control) -> Dictionary:
	var w := {}
	# A soft dark gradient along the bottom so the HUD reads on bright ground and sky.
	var scrim := ColorRect.new()
	var sm := ShaderMaterial.new()
	var ssh := Shader.new()
	ssh.code = SCRIM_SHADER
	sm.shader = ssh
	scrim.material = sm
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.anchor_top = 1.0
	scrim.anchor_bottom = 1.0
	scrim.anchor_right = 1.0
	scrim.offset_top = -240.0
	hud.add_child(scrim)
	var health := HealthBar.new()
	HUD.place_bl(health, 18, -112, 418, -22)
	hud.add_child(health)
	w["health"] = health
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HUD.place_bl(row, 26, -162, 500, -116)
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hud.add_child(row)
	w["relic_row"] = row
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.anchor_left = 0.5
	bar.anchor_right = 0.5
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_left = -300.0
	bar.offset_right = 300.0
	bar.offset_top = -128.0
	bar.offset_bottom = -36.0
	hud.add_child(bar)
	w["ability_bar"] = bar
	var pips := Pips.new()
	HUD.place_center(pips, -40, 18, 40, 32)
	hud.add_child(pips)
	w["pips"] = pips
	var hm := Hitmarker.new()
	HUD.place_center(hm, -20, -20, 20, 20)
	hud.add_child(hm)
	w["hitmarker"] = hm
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.05, 0.03, 0.1, 0.86)
	ps.border_color = Color(ACCENT, 0.6)
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(10)
	ps.set_content_margin_all(16)
	ps.shadow_color = Color(ACCENT, 0.18)
	ps.shadow_size = 12
	ps.anti_aliasing = true
	w["panel"] = ps
	w["vignette"] = Color(0.75, 0.0, 0.35)
	w["accent"] = ACCENT_HI
	w["font"] = font("Medium", 0)
	return w


static func relic_slot(id: String, icon: Texture2D) -> Control:
	var s := RelicSlot.new()
	s.relic_id = id
	s.icon = icon
	return s


static func ability_slot(ability: Node, icon: Texture2D, ult: bool) -> Control:
	var s := AbilitySlot.new()
	s.ability = ability
	s.icon = icon
	s.ult = ult
	s.custom_minimum_size = Vector2(92, 92) if ult else Vector2(80, 80)
	s.size_flags_vertical = Control.SIZE_SHRINK_END
	return s


# --- Pieces --------------------------------------------------------------------

class HealthBar extends Control:
	var current := 100.0
	var maximum := 100.0
	var barrier := 0.0
	var _shown := 1.0      # eased fill
	var _trail := 1.0
	var _trail_wait := 0.0
	var _flash := 0.0
	var _shield := 0.0
	var _bar: ColorRect
	var _mat: ShaderMaterial
	var _value: Label
	var _max: Label
	var _tag: Label

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = HEALTH_SHADER
		_mat.shader = sh
		_bar = ColorRect.new()
		_bar.material = _mat
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar.anchor_top = 1.0
		_bar.anchor_bottom = 1.0
		_bar.anchor_right = 1.0
		_bar.offset_top = -52.0
		add_child(_bar)
		_tag = load("res://scripts/ui/themes/neon_theme.gd").label(12, ACCENT, "SemiBold", 3)
		_tag.text = "INTEGRITY"
		_tag.position = Vector2(10, 10)
		add_child(_tag)
		_value = load("res://scripts/ui/themes/neon_theme.gd").label(30, TEXT, "Bold", 0)
		_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_value.position = Vector2(200, -4)
		_value.size = Vector2(110, 40)
		add_child(_value)
		_max = load("res://scripts/ui/themes/neon_theme.gd").label(14, TEXT_DIM, "Medium", 1)
		_max.position = Vector2(314, 12)
		add_child(_max)

	func ratio() -> float:
		return current / maxf(maximum, 1.0)

	func set_health(c: float, m: float) -> void:
		current = c
		maximum = m
		_value.text = str(ceili(c))
		_max.text = "/ %d" % roundi(m)

	func hit() -> void:
		_trail_wait = 0.4
		_flash = 1.0

	func _process(delta: float) -> void:
		var target := ratio()
		_shown = lerpf(_shown, target, 1.0 - exp(-14.0 * delta))
		if target > _trail:
			_trail = target
		_trail_wait -= delta
		if _trail_wait <= 0.0:
			_trail = lerpf(_trail, target, 1.0 - exp(-5.0 * delta))
		_flash = move_toward(_flash, 0.0, delta * 4.0)
		_shield = lerpf(_shield, clampf(barrier / maxf(maximum, 1.0), 0.0, 1.0), 1.0 - exp(-10.0 * delta))
		_mat.set_shader_parameter("px", _bar.size)
		_mat.set_shader_parameter("fill", _shown)
		_mat.set_shader_parameter("trail", maxf(_trail, _shown))
		_mat.set_shader_parameter("flash", _flash)
		_mat.set_shader_parameter("shield", _shield)
		_mat.set_shader_parameter("segments", maxf(round(maximum / 25.0), 1.0))
		_mat.set_shader_parameter("low", clampf((0.4 - target) / 0.25, 0.0, 1.0) if target > 0.0 else 0.0)
		_value.add_theme_color_override("font_color", TEXT.lerp(DANGER, clampf((0.3 - target) / 0.15, 0.0, 1.0)))


class AbilitySlot extends Control:
	var ability: Node
	var icon: Texture2D
	var ult := false
	var _was_ready := true
	var _flash := 0.0
	var _cd_shown := 0.0
	var _mat: ShaderMaterial
	var _rect: ColorRect
	var _cd: Label
	var _count: Label
	var _key: Label
	var _keybox: Panel
	var _name: Label

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var NT = load("res://scripts/ui/themes/neon_theme.gd")
		_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = SLOT_SHADER
		_mat.shader = sh
		_mat.set_shader_parameter("icon_tex", icon)
		_mat.set_shader_parameter("has_icon", 1.0 if icon else 0.0)
		_mat.set_shader_parameter("ult", 1.0 if ult else 0.0)
		_mat.set_shader_parameter("accent", Color(1.0, 0.45, 0.85) if ult else ACCENT)
		_rect = ColorRect.new()
		_rect.material = _mat
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_rect)
		_cd = NT.label(24 if not ult else 28, Color.WHITE, "Bold", 0)
		_cd.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_cd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_cd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(_cd)
		_count = NT.label(14, TEXT, "Bold", 0)
		_count.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_count.offset_left = -44.0
		_count.offset_right = -14.0
		_count.offset_top = 10.0
		_count.offset_bottom = 28.0
		_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		add_child(_count)
		_keybox = Panel.new()
		var ks := StyleBoxFlat.new()
		ks.bg_color = Color(0.06, 0.03, 0.12, 0.92)
		ks.border_color = Color(1.0, 0.45, 0.85) if ult else ACCENT
		ks.set_border_width_all(1)
		ks.set_corner_radius_all(4)
		ks.anti_aliasing = true
		_keybox.add_theme_stylebox_override("panel", ks)
		_keybox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_keybox)
		_key = NT.label(11, TEXT, "Bold", 1)
		_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_keybox.add_child(_key)
		_name = NT.label(10, TEXT_DIM, "SemiBold", 2)
		_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(_name)

	func _process(delta: float) -> void:
		if not is_instance_valid(ability):
			return
		var st: Dictionary = ability.call("hud_state")
		var ready: bool = st.get("ready", false)
		if ready and not _was_ready:
			_flash = 1.0
		_was_ready = ready
		_flash = move_toward(_flash, 0.0, delta * 2.2)
		var cd_left: float = ability.get("cooldown_left")
		var total: float = maxf(float(ability.get("cooldown")), 0.01)
		var target := clampf(cd_left / total, 0.0, 1.0) if cd_left > 0.0 else 0.0
		_cd_shown = target if target > _cd_shown else lerpf(_cd_shown, target, 1.0 - exp(-20.0 * delta))
		_mat.set_shader_parameter("px", size)
		_mat.set_shader_parameter("cd", _cd_shown)
		_mat.set_shader_parameter("flash", _flash)
		_mat.set_shader_parameter("ready", 1.0 if ready else 0.0)
		_cd.text = "" if cd_left <= 0.0 else (str(ceili(cd_left)) if cd_left >= 1.0 else "%.1f" % cd_left)
		var text := String(st.get("text", ""))
		_count.text = text if ready and text != String(ability.get("key_label")) else ""
		var key := String(ability.get("key_label"))
		_key.text = key
		var kw := maxf(22.0, 8.0 * key.length() + 12.0)
		_keybox.size = Vector2(kw, 17)
		_keybox.position = Vector2((size.x - kw) * 0.5, size.y - 19.0)
		_key.size = _keybox.size
		_name.text = String(st.get("caption", "")).to_upper()
		_name.size = Vector2(size.x + 60, 14)
		_name.position = Vector2(-30, size.y)


class RelicSlot extends Control:
	var relic_id := ""
	var tier := 1
	var icon: Texture2D
	var _pop := 0.0
	var _style: StyleBoxFlat

	func _init() -> void:
		custom_minimum_size = Vector2(42, 42)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func pop() -> void:
		_pop = 1.0

	func _process(delta: float) -> void:
		if _pop > 0.0:
			_pop = move_toward(_pop, 0.0, delta * 1.5)
			queue_redraw()

	func _draw() -> void:
		var col: Color = DB.color(relic_id)
		if _style == null:
			_style = StyleBoxFlat.new()
			_style.set_corner_radius_all(8)
			_style.anti_aliasing = true
			_style.set_border_width_all(1)
		_style.bg_color = Color(0.06, 0.04, 0.11, 0.8).lerp(Color(col, 0.8), 0.12)
		_style.border_color = Color(col, 0.55 + 0.45 * _pop)
		_style.shadow_color = Color(col, 0.25 + 0.5 * _pop)
		_style.shadow_size = int(4 + 14 * _pop)
		var s := 1.0 + 0.3 * _pop * _pop
		var r := Rect2(size * 0.5 - size * s * 0.5, size * s)
		draw_style_box(_style, r)
		if icon:
			draw_texture_rect(icon, r.grow(-4.0), false)
		# A rarity line along the bottom, tier dots (II, III) top right.
		draw_line(Vector2(r.position.x + 8, r.end.y - 2), Vector2(r.end.x - 8, r.end.y - 2), col, 2.0, true)
		for i in tier - 1:
			draw_circle(Vector2(r.end.x - 7.0 - i * 6.0, r.position.y + 7.0), 2.2, col)
		# Its era, as a small numeral in the top-left corner.
		var f: Font = load("res://scripts/ui/themes/neon_theme.gd").font("Bold", 0)
		if f:
			draw_string(f, Vector2(r.position.x + 5.0, r.position.y + 12.0), DB.ERAS[DB.era(relic_id)]["num"],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(TEXT, 0.7))


class Pips extends Control:
	var loaded: Array = []
	var _shown: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_loaded(l: Array) -> void:
		loaded = l
		while _shown.size() < l.size():
			_shown.append(1.0)

	func _process(delta: float) -> void:
		var moved := false
		for i in loaded.size():
			var want := 1.0 if loaded[i] else 0.0
			var v: float = _shown[i]
			var nv := lerpf(v, want, 1.0 - exp(-18.0 * delta))
			if absf(nv - v) > 0.001:
				moved = true
			_shown[i] = nv
		if moved:
			queue_redraw()

	func _draw() -> void:
		var n := loaded.size()
		var gap := 11.0
		var x0 := size.x * 0.5 - (n - 1) * gap * 0.5
		for i in n:
			var c := Vector2(x0 + i * gap, size.y * 0.5)
			var k: float = _shown[i] if i < _shown.size() else 1.0
			var a := c + Vector2(-2.5, 4.0)
			var b := c + Vector2(2.5, -4.0)
			draw_line(a, b, Color(ACCENT, 0.25 * k), 7.0, true)
			draw_line(a, b, Color(ACCENT_HI, 0.25 + 0.75 * k), 2.5, true)


class Hitmarker extends Control:
	var _t := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func pulse() -> void:
		_t = 0.16

	func _process(delta: float) -> void:
		if _t > 0.0:
			_t -= delta
			queue_redraw()

	func _draw() -> void:
		if _t <= 0.0:
			return
		var c := size * 0.5
		var a := clampf(_t / 0.16, 0.0, 1.0)
		var spread := 4.0 + 3.0 * (1.0 - a)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var dn: Vector2 = d.normalized()
			draw_line(c + dn * spread, c + dn * (spread + 8.0), Color(ACCENT, 0.4 * a), 5.0, true)
			draw_line(c + dn * spread, c + dn * (spread + 8.0), Color(1, 1, 1, a), 1.8, true)
