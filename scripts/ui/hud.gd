extends Control
## In-game HUD for any character. This script is the logic (what to show, when); how it
## looks comes from the character's HUD THEME - the player's `hud_theme` picks
## scripts/ui/themes/<name>_theme.gd. Themes so far:
##   neon  - futuristic (the magneto ninja): slanted segmented bars, glass slots, glow
##   relic - medieval: iron and parchment, bronze frames
## A theme's build(hud) makes the widgets and returns them (see either theme file):
##   health (set_health, hit, barrier, ratio), relic_row (a Container), ability_bar (a
##   Container), pips (set_loaded), hitmarker (pulse), vignette (Color), panel (StyleBox for
##   the Tab list), font, accent, tick (optional Callable(delta, health_ratio))
## Esc pauses: the game stops, the mouse is free, and hovering any ability (the primary
## too) or relic shows what it does.
## and makes slots with relic_slot(id, icon) and ability_slot(ability, icon, is_ultimate).
## Icons: assets/ui/icons (tools/draw_icons.py).

const DB = preload("res://scripts/relics/relic_db.gd")
const ICONS := "res://assets/ui/icons/"
const VIGNETTE_SHADER := """
shader_type canvas_item;
uniform float strength = 0.0;
uniform vec4 tint : source_color = vec4(0.7, 0.0, 0.05, 1.0);
void fragment() {
	vec2 d = UV - 0.5;
	d.x *= 1.6;
	float v = smoothstep(0.35, 0.85, length(d));
	COLOR = vec4(tint.rgb, v * strength);
}
"""

var player: Node
var bag: Node
var theme_name := "neon"
var t  # the theme script
var w := {}  # the theme's widgets
var _vig_mat: ShaderMaterial
var _hurt := 0.0
var _relic_slots := {}
var _relic_panel: PanelContainer
var _relic_list: VBoxContainer
var _paused := false
var _pause_root: Control
var _tip: PanelContainer
var _tip_title: Label
var _tip_meta: Label
var _tip_body: Label
var _hover: Array = []  # [Control, Callable -> [title, meta, body, color]]


func _ready() -> void:
	player = owner
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS  # the pause screen and tooltips run while paused
	var want = player.get("hud_theme")
	if want is String and ResourceLoader.exists("res://scripts/ui/themes/%s_theme.gd" % want):
		theme_name = want
	t = load("res://scripts/ui/themes/%s_theme.gd" % theme_name)
	_build()
	player.health_changed.connect(func(c, m): w["health"].set_health(c, m))
	player.damaged.connect(_on_damaged)
	var gauntlet := player.get_node_or_null("Gauntlet")
	if gauntlet:
		gauntlet.slots_changed.connect(w["pips"].set_loaded)
		gauntlet.hit_confirmed.connect(w["hitmarker"].pulse)
	_bind_bag.call_deferred()  # the player adds its relic bag after the HUD is ready


func _bind_bag() -> void:
	bag = player.get_node_or_null("Relics")
	if bag:
		bag.changed.connect(_refresh_relics)
		_refresh_relics()


func _process(delta: float) -> void:
	_hurt = move_toward(_hurt, 0.0, delta * 1.2)
	var ratio: float = w["health"].ratio()
	var low := 0.0
	if ratio < 0.3 and ratio > 0.0:
		low = (0.3 - ratio) / 0.3 * (0.35 + 0.15 * sin(Time.get_ticks_msec() * 0.008))
	_vig_mat.set_shader_parameter("strength", clampf(_hurt + low, 0.0, 0.85))
	if bag:
		w["health"].barrier = float(bag.get("barrier"))
	if w.has("tick"):
		w["tick"].call(delta, ratio)
	if _tip.visible:
		var vp := get_viewport_rect().size
		var m := get_viewport().get_mouse_position()
		_tip.reset_size()
		var pos := m + Vector2(18, -_tip.size.y - 12)
		_tip.position = Vector2(clampf(pos.x, 8, vp.x - _tip.size.x - 8), clampf(pos.y, 8, vp.y - _tip.size.y - 8))
	_relic_panel.visible = not _paused and InputMap.has_action("show_build") and Input.is_action_pressed("show_build") \
		and bag != null and not bag.get("relics").is_empty()


func _build() -> void:
	_vig_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = VIGNETTE_SHADER
	_vig_mat.shader = sh
	var vignette := ColorRect.new()
	vignette.material = _vig_mat
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(vignette)
	move_child(vignette, 0)

	w = t.build(self)
	# The theme's font becomes the default for every bit of text in the game (help line,
	# stage banners, relic cards...), so the whole screen matches the character.
	if w.get("font") is Font:
		var th := Theme.new()
		th.default_font = w["font"]
		get_tree().root.theme = th
	_vig_mat.set_shader_parameter("tint", w.get("vignette", Color(0.7, 0.0, 0.05)))

	# Hold Tab: the relic list, in the theme's panel style.
	_relic_panel = PanelContainer.new()
	_relic_panel.add_theme_stylebox_override("panel", w["panel"])
	_relic_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place_bl(_relic_panel, 22, -170, 662, -170)
	_relic_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_relic_panel.visible = false
	add_child(_relic_panel)
	_relic_list = VBoxContainer.new()
	_relic_list.add_theme_constant_override("separation", 8)
	_relic_panel.add_child(_relic_list)

	# Ability slots (the primary weapon too), in hud_order, into the theme's ability bar.
	var found: Array = []
	for child in player.get_children():
		if (child.is_in_group("abilities") or child.is_in_group("hud_slots")) and child.has_method("hud_state"):
			found.append(child)
	found.sort_custom(func(x, y): return int(x.get("hud_order")) < int(y.get("hud_order")))
	for a in found:
		var slot: Control = t.ability_slot(a, _ability_icon(a), bool(a.get("is_ultimate")))
		w["ability_bar"].add_child(slot)
		_hoverable(slot, _ability_tip.bind(a))
	_build_pause()

	var g := player.get_node_or_null("Gauntlet")
	if g:
		var full: Array = []
		for i in int(g.get("slot_count")):
			full.append(true)
		w["pips"].set_loaded(full)


static func place_bl(c: Control, left: float, top: float, right: float, bottom: float) -> void:
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = left
	c.offset_top = top
	c.offset_right = right
	c.offset_bottom = bottom


static func place_center(c: Control, left: float, top: float, right: float, bottom: float) -> void:
	c.anchor_left = 0.5
	c.anchor_right = 0.5
	c.anchor_top = 0.5
	c.anchor_bottom = 0.5
	c.offset_left = left
	c.offset_top = top
	c.offset_right = right
	c.offset_bottom = bottom


static func icon(name: String) -> Texture2D:
	var path := ICONS + name + ".png"
	return load(path) if ResourceLoader.exists(path) else null


func _ability_icon(a: Node) -> Texture2D:
	var tex = a.get("icon")
	if tex is Texture2D:
		return tex
	return icon("ability_" + String(a.get("display_name")).to_lower())


func _on_damaged(_amount: float) -> void:
	_hurt = 0.45
	w["health"].hit()


func _refresh_relics() -> void:
	var relics: Dictionary = bag.get("relics")
	for id in _relic_slots.keys():
		if not relics.has(id):
			_relic_slots[id].queue_free()
			_relic_slots.erase(id)
	for id in relics:
		if not _relic_slots.has(id):
			var s: Control = t.relic_slot(id, icon("relic_" + id))
			w["relic_row"].add_child(s)
			_hoverable(s, _relic_tip.bind(id))
			_relic_slots[id] = s
			s.pop()
		elif _relic_slots[id].tier != relics[id]:
			_relic_slots[id].pop()
		_relic_slots[id].tier = relics[id]
		_relic_slots[id].queue_redraw()
	for c in _relic_list.get_children():
		c.queue_free()
	var font: Font = w.get("font")
	var title := Label.new()
	title.text = "RELICS"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", w.get("accent", Color(0.95, 0.88, 0.72)))
	if font:
		title.add_theme_font_override("font", font)
	_relic_list.add_child(title)
	for id in relics:
		var r := DB.info(id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var ic := TextureRect.new()
		ic.texture = icon("relic_" + id)
		ic.custom_minimum_size = Vector2(40, 40)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(ic)
		var l := Label.new()
		l.custom_minimum_size = Vector2(560, 0)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var tier: int = relics[id]
		l.text = "%s%s     %s\n%s" % [r["name"], "" if tier == 1 else " " + "I".repeat(tier), DB.label(id), r["desc"]]
		l.add_theme_font_size_override("font_size", 15)
		l.add_theme_color_override("font_color", DB.color(id).lerp(Color.WHITE, 0.35))
		if font:
			l.add_theme_font_override("font", font)
		row.add_child(l)
		_relic_list.add_child(row)


# --- Pause screen and tooltips ----------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _paused:
			set_paused(false)
		elif not get_tree().paused:  # not over a level-up or relic choice
			set_paused(true)
		get_viewport().set_input_as_handled()


func set_paused(on: bool) -> void:
	_paused = on
	get_tree().paused = on
	_pause_root.visible = on
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED
	for h in _hover:
		if is_instance_valid(h[0]):
			h[0].mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	if not on:
		_tip.visible = false


func is_paused() -> bool:
	return _paused


## `node` shows a tooltip while hovered on the pause screen; `info` returns [title, meta, body, color].
func _hoverable(node: Control, info: Callable) -> void:
	_hover.append([node, info])
	node.mouse_filter = Control.MOUSE_FILTER_STOP if _paused else Control.MOUSE_FILTER_IGNORE
	node.mouse_entered.connect(func():
		var d: Array = info.call()
		_tip_title.text = d[0]
		_tip_title.add_theme_color_override("font_color", d[3])
		_tip_meta.text = d[1]
		_tip_body.text = d[2]
		_tip.visible = true
		node.modulate = Color(1.25, 1.25, 1.25))
	node.mouse_exited.connect(func():
		_tip.visible = false
		node.modulate = Color.WHITE)


func _ability_tip(a: Node) -> Array:
	var cd := float(a.get("cooldown"))
	var key := String(a.get("key_label"))
	var meta := "%s   -   %s" % [key, "ULTIMATE, %d s cooldown" % roundi(cd) if a.get("is_ultimate") else ("no cooldown" if cd <= 0.0 else "%s s cooldown" % str(snappedf(cd, 0.1)))]
	var desc = a.get("description")
	return [String(a.get("display_name")), meta, String(desc) if desc else "", w.get("accent", Color.WHITE)]


func _relic_tip(id: String) -> Array:
	var r := DB.info(id)
	var tier: int = bag.call("tier", id) if bag else 1
	var meta := DB.label(id) + ("" if tier <= 1 else "  \u00b7  TIER " + "I".repeat(tier))
	return [r["name"], meta, r["desc"], DB.color(id).lerp(Color.WHITE, 0.2)]


func _build_pause() -> void:
	var font: Font = w.get("font")
	var accent: Color = w.get("accent", Color.WHITE)
	_pause_root = Control.new()
	_pause_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_root.visible = false
	add_child(_pause_root)
	move_child(_pause_root, 1)  # under the HUD pieces, so they stay hoverable
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.01, 0.05, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_root.add_child(dim)
	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", accent)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.offset_left = -300.0
	title.offset_right = 300.0
	title.offset_top = 140.0
	title.offset_bottom = 200.0
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_root.add_child(title)
	var hint := Label.new()
	hint.text = "Hover your abilities and relics to read them"
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(accent, 0.75))
	hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hint.offset_left = -300.0
	hint.offset_right = 300.0
	hint.offset_top = 200.0
	hint.offset_bottom = 230.0
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_root.add_child(hint)
	var buttons := VBoxContainer.new()
	buttons.set_anchors_preset(Control.PRESET_CENTER_TOP)
	buttons.offset_left = -110.0
	buttons.offset_right = 110.0
	buttons.offset_top = 260.0
	buttons.offset_bottom = 380.0
	buttons.add_theme_constant_override("separation", 10)
	_pause_root.add_child(buttons)
	for b in [["RESUME", func(): set_paused(false)], ["QUIT TO DESKTOP", func(): get_tree().quit()]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.custom_minimum_size = Vector2(220, 42)
		btn.focus_mode = Control.FOCUS_NONE
		var st := (w["panel"] as StyleBox).duplicate() as StyleBox
		if st is StyleBoxFlat:
			(st as StyleBoxFlat).set_content_margin_all(6)
		btn.add_theme_stylebox_override("normal", st)
		var hv := st.duplicate()
		if hv is StyleBoxFlat:
			(hv as StyleBoxFlat).bg_color = (hv as StyleBoxFlat).bg_color.lightened(0.15)
		btn.add_theme_stylebox_override("hover", hv)
		btn.add_theme_stylebox_override("pressed", hv)
		btn.add_theme_color_override("font_color", accent)
		btn.add_theme_font_size_override("font_size", 16)
		btn.pressed.connect(b[1])
		buttons.add_child(btn)
	# The tooltip (on top of everything).
	_tip = PanelContainer.new()
	_tip.add_theme_stylebox_override("panel", w["panel"])
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	_tip.top_level = true
	_tip.z_index = 50
	add_child(_tip)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(box)
	_tip_title = Label.new()
	_tip_title.add_theme_font_size_override("font_size", 19)
	box.add_child(_tip_title)
	_tip_meta = Label.new()
	_tip_meta.add_theme_font_size_override("font_size", 12)
	_tip_meta.add_theme_color_override("font_color", Color(0.7, 0.68, 0.8))
	box.add_child(_tip_meta)
	_tip_body = Label.new()
	_tip_body.add_theme_font_size_override("font_size", 15)
	_tip_body.add_theme_color_override("font_color", Color(0.92, 0.9, 0.96))
	_tip_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_body.custom_minimum_size = Vector2(340, 0)
	box.add_child(_tip_body)
	for l in [_tip_title, _tip_meta, _tip_body, title, hint]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if font:
			l.add_theme_font_override("font", font)
