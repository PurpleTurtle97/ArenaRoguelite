extends RefCounted
## "relic" HUD theme - medieval: iron plates, bronze rims, parchment key badges, a beating
## heart. For a character from the early eras. See scripts/ui/hud.gd for what a theme builds.

const HUD = preload("res://scripts/ui/hud.gd")


static func build(hud: Control) -> Dictionary:
	var w := {}
	var heart := TextureRect.new()
	heart.texture = HUD.icon("heart")
	heart.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	heart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	heart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HUD.place_bl(heart, 20, -78, 64, -34)
	hud.add_child(heart)
	var health := HealthBar.new()
	HUD.place_bl(health, 66, -68, 380, -42)
	hud.add_child(health)
	w["health"] = health
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HUD.place_bl(row, 22, -138, 480, -88)
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hud.add_child(row)
	w["relic_row"] = row
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 14)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.anchor_left = 0.5
	bar.anchor_right = 0.5
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_left = -300.0
	bar.offset_right = 300.0
	bar.offset_top = -116.0
	bar.offset_bottom = -40.0
	hud.add_child(bar)
	w["ability_bar"] = bar
	var pips := Pips.new()
	HUD.place_center(pips, -40, 16, 40, 30)
	hud.add_child(pips)
	w["pips"] = pips
	var hm := Hitmarker.new()
	HUD.place_center(hm, -20, -20, 20, 20)
	hud.add_child(hm)
	w["hitmarker"] = hm
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.06, 0.05, 0.04, 0.9)
	ps.border_color = Color(0.55, 0.45, 0.3)
	ps.set_border_width_all(2)
	ps.set_corner_radius_all(8)
	ps.set_content_margin_all(14)
	w["panel"] = ps
	w["vignette"] = Color(0.7, 0.0, 0.05)
	w["accent"] = Color(0.95, 0.88, 0.72)
	# The heart beats faster as health runs out.
	w["tick"] = func(_delta: float, ratio: float) -> void:
		var beat := 0.0
		if ratio < 0.5:
			beat = pow(maxf(sin(Time.get_ticks_msec() * 0.001 * lerpf(9.0, 4.0, ratio * 2.0)), 0.0), 6.0) * 0.18
		heart.pivot_offset = heart.size * 0.5
		heart.scale = Vector2.ONE * (1.0 + beat)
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
	s.custom_minimum_size = Vector2(76, 76) if ult else Vector2(64, 64)
	s.size_flags_vertical = Control.SIZE_SHRINK_END
	return s


class HealthBar extends Control:
	var current := 100.0
	var maximum := 100.0
	var trail := 100.0
	var barrier := 0.0
	var _trail_wait := 0.0
	var _hit_flash := 0.0
	var _label: Label

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label = Label.new()
		_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_label.offset_right = -10.0
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.add_theme_font_size_override("font_size", 16)
		_label.add_theme_color_override("font_color", Color(1, 0.95, 0.9))
		_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		_label.add_theme_constant_override("outline_size", 5)
		add_child(_label)

	func ratio() -> float:
		return current / maxf(maximum, 1.0)

	func set_health(c: float, m: float) -> void:
		if c > current:
			trail = c  # healing: the trail jumps up with it
		current = c
		maximum = m
		_label.text = "%d / %d" % [ceili(c), roundi(m)]
		queue_redraw()

	func hit() -> void:
		_trail_wait = 0.45
		_hit_flash = 1.0

	func _process(delta: float) -> void:
		_trail_wait -= delta
		if _trail_wait <= 0.0:
			trail = move_toward(trail, current, maximum * 0.8 * delta)
		_hit_flash = move_toward(_hit_flash, 0.0, delta * 4.0)
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var inner := r.grow(-3.0)
		# Frame: dark iron plate with a bronze rim.
		draw_rect(r.grow(2.0), Color(0.0, 0.0, 0.0, 0.55))
		draw_rect(r, Color(0.09, 0.07, 0.06, 0.95))
		var w := inner.size.x
		var shown_max := maxf(maximum, 1.0)
		var f := clampf(current / shown_max, 0.0, 1.0)
		var t := clampf(trail / shown_max, 0.0, 1.0)
		# Damage trail (pale), then the health fill with a lighter top half.
		if t > f:
			draw_rect(Rect2(inner.position + Vector2(w * f, 0), Vector2(w * (t - f), inner.size.y)), Color(1.0, 0.85, 0.7, 0.85))
		var base := Color(0.72, 0.08, 0.1)
		if f < 0.3:
			base = Color(0.85, 0.12, 0.08).lerp(Color(1, 0.4, 0.3), 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012))
		var fill := Rect2(inner.position, Vector2(w * f, inner.size.y))
		draw_rect(fill, base)
		draw_rect(Rect2(fill.position, Vector2(fill.size.x, fill.size.y * 0.42)), base.lightened(0.28))
		if _hit_flash > 0.0:
			draw_rect(fill, Color(1, 1, 1, 0.5 * _hit_flash))
		# Barrier: gold, laid over the end of the bar.
		if barrier >= 1.0:
			var b := clampf(barrier / shown_max, 0.0, 1.0)
			var bx := clampf(f, b, 1.0) - b
			draw_rect(Rect2(inner.position + Vector2(w * bx, 0), Vector2(w * b, inner.size.y)), Color(1.0, 0.82, 0.3, 0.75))
			draw_rect(Rect2(inner.position + Vector2(w * bx, 0), Vector2(w * b, 3)), Color(1.0, 0.95, 0.7))
		# Ticks every 25 health.
		var k := 25.0
		while k < shown_max - 0.1:
			var x := inner.position.x + w * k / shown_max
			draw_line(Vector2(x, inner.position.y), Vector2(x, inner.end.y), Color(0, 0, 0, 0.45), 2.0)
			k += 25.0
		draw_rect(r, Color(0.55, 0.42, 0.25), false, 2.0)


class AbilitySlot extends Control:
	const PARCH := Color(0.95, 0.88, 0.72)
	var ability: Node
	var icon: Texture2D
	var _was_ready := true
	var _flash := 0.0
	var _count: Label
	var _key: Label
	var _name: Label
	var _cd: Label

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cd = _lab(26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		_cd.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_cd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_count = _lab(15, Color(1, 0.95, 0.85), HORIZONTAL_ALIGNMENT_RIGHT)
		_count.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_count.offset_left = -40.0
		_count.offset_right = -5.0
		_count.offset_top = 2.0
		_count.offset_bottom = 22.0
		_key = _lab(12, Color(0.1, 0.08, 0.06), HORIZONTAL_ALIGNMENT_CENTER)
		_key.add_theme_constant_override("outline_size", 0)
		_name = _lab(11, Color(0.9, 0.85, 0.95), HORIZONTAL_ALIGNMENT_CENTER)
		_name.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_name.offset_left = -60.0
		_name.offset_right = 60.0
		_name.offset_top = 4.0
		_name.offset_bottom = 20.0

	func _lab(sz: int, col: Color, align: HorizontalAlignment) -> Label:
		var l := Label.new()
		l.horizontal_alignment = align
		l.add_theme_font_size_override("font_size", sz)
		l.add_theme_color_override("font_color", col)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 5)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(l)
		return l

	func _process(delta: float) -> void:
		if not is_instance_valid(ability):
			return
		var st: Dictionary = ability.call("hud_state")
		var ready: bool = st.get("ready", false)
		if ready and not _was_ready:
			_flash = 1.0
		_was_ready = ready
		_flash = move_toward(_flash, 0.0, delta * 2.5)
		var cd: float = ability.get("cooldown_left")
		_cd.text = "" if cd <= 0.0 else (str(ceili(cd)) if cd >= 1.0 else "%.1f" % cd)
		var text := String(st.get("text", ""))
		_count.text = text if ready and text != String(ability.get("key_label")) else ""
		_key.text = String(ability.get("key_label"))
		_name.text = String(st.get("caption", ""))
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var ult: bool = is_instance_valid(ability) and bool(ability.get("is_ultimate"))
		var rim := Color(0.95, 0.75, 0.35) if ult else Color(0.6, 0.45, 0.85)
		var ready := _was_ready
		draw_rect(r.grow(3.0), Color(0, 0, 0, 0.5))
		draw_rect(r, Color(0.07, 0.05, 0.1, 0.92))
		if icon:
			draw_texture_rect(icon, r.grow(-4.0), false, Color(1, 1, 1, 1.0 if ready else 0.45))
		# Recharge cover: a dark curtain that shrinks from the top as it recharges.
		if is_instance_valid(ability):
			var cd: float = ability.get("cooldown_left")
			var total: float = maxf(float(ability.get("cooldown")), 0.01)
			if cd > 0.0:
				var k := clampf(cd / total, 0.0, 1.0)
				var y := size.y * (1.0 - k)
				draw_rect(Rect2(Vector2(0, y), Vector2(size.x, size.y * k)), Color(0.0, 0.0, 0.0, 0.62))
				draw_line(Vector2(0, y), Vector2(size.x, y), rim, 2.0)
		draw_rect(r, rim if ready else rim.darkened(0.5), false, 3.0 if ult else 2.0)
		if _flash > 0.0:
			draw_rect(r.grow(2.0 + 8.0 * (1.0 - _flash)), Color(rim, _flash), false, 3.0)
		# Key badge, bottom right.
		var key := String(ability.get("key_label")) if is_instance_valid(ability) else ""
		var kw := maxf(18.0, 9.0 * key.length() + 6.0)
		var kr := Rect2(Vector2(size.x - kw - 2.0, size.y - 18.0), Vector2(kw, 16.0))
		draw_rect(kr, PARCH)
		_key.position = kr.position + Vector2(0, -1)
		_key.size = kr.size


class RelicSlot extends Control:
	var relic_id := ""
	var tier := 1
	var icon: Texture2D
	var _pop := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(46, 46)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func pop() -> void:
		_pop = 1.0

	func _process(delta: float) -> void:
		if _pop > 0.0:
			_pop = move_toward(_pop, 0.0, delta * 1.6)
			queue_redraw()

	func _draw() -> void:
		var col: Color = load("res://scripts/relics/relic_db.gd").color(relic_id)
		var r := Rect2(Vector2.ZERO, size)
		var s := 1.0 + 0.35 * _pop * _pop
		var grown := Rect2(r.get_center() - r.size * s * 0.5, r.size * s)
		draw_rect(grown.grow(2.0), Color(0, 0, 0, 0.5))
		draw_rect(grown, Color(0.08, 0.06, 0.05, 0.92))
		draw_rect(grown.grow(-2.0), Color(col, 0.16))
		if icon:
			draw_texture_rect(icon, grown.grow(-3.0), false)
		draw_rect(grown, col, false, 2.0)
		if _pop > 0.0:
			draw_rect(grown.grow(4.0 + 14.0 * (1.0 - _pop)), Color(col, _pop), false, 2.0)
		# Tier marks (II, III) as small bars in the corner.
		for i in tier - 1:
			draw_rect(Rect2(Vector2(size.x - 7.0 - i * 6.0, 3.0), Vector2(4, 9)), col)


class Pips extends Control:
	var loaded: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_loaded(l: Array) -> void:
		loaded = l
		queue_redraw()

	func _draw() -> void:
		var n := loaded.size()
		var gap := 14.0
		var x0 := size.x * 0.5 - (n - 1) * gap * 0.5
		for i in n:
			var c := Vector2(x0 + i * gap, size.y * 0.5)
			if loaded[i]:
				draw_circle(c, 6.5, Color(0.5, 0.15, 1.0, 0.35))
				draw_circle(c, 4.0, Color(0.75, 0.55, 1.0))
				draw_circle(c + Vector2(-1.2, -1.2), 1.4, Color(1, 1, 1, 0.9))
			else:
				draw_arc(c, 4.0, 0, TAU, 16, Color(1, 1, 1, 0.45), 1.5, true)


class Hitmarker extends Control:
	var _t := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func pulse() -> void:
		_t = 0.14

	func _process(delta: float) -> void:
		if _t > 0.0:
			_t -= delta
			queue_redraw()

	func _draw() -> void:
		if _t <= 0.0:
			return
		var c := size * 0.5
		var a := clampf(_t / 0.14, 0.0, 1.0)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 5.0, c + d * 11.0, Color(0.2, 0.0, 0.3, a), 5.0, true)
			draw_line(c + d * 5.0, c + d * 11.0, Color(1, 0.92, 1, a), 2.5, true)
