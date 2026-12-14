extends Node
## Levels and skill-tree picks for the player (child of the Player).
## Killing enemies gives XP. Each level-up pauses the game and offers 3 upgrade cards
## from the character's skill trees (magneto_upgrades.gd); click one or press 1 / 2 / 3.
## Hold Tab to see your build. L gives a free level when `debug_levels` is on (training).
##
## OFF for now (`enabled = false`): no XP, no level-ups, no XP bar or build list. The skill
## trees stay in the code; set `enabled` to true on the Player's Progression node to bring
## them back.

signal xp_changed(xp: float, needed: float, level: int)
signal picked(id: String)

const Upgrades = preload("res://scripts/progression/magneto_upgrades.gd")
const Magnetized = preload("res://scripts/weapons/magnetized.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const LEVEL_SOUND := preload("res://assets/sounds/key_pickup.wav")

const GAUNTLET_STATS := ["slot_count", "fire_interval", "ball_damage", "return_damage", "return_speed_mult", "pierce", "ricochet", "satellites"]
const MAGNETIZE_STATS := ["cooldown", "radius", "duration", "pull_mult", "detonate_per_ball", "reflect", "kill_refund", "singularity", "shredder"]

## Levels and skill trees on/off (off for now while the core combat gets tuned).
@export var enabled := false:
	set(value):
		enabled = value
		if _ui:
			_ui.visible = value
@export var debug_levels := false
## Open the card screen automatically on level-up (tests turn this off).
@export var auto_offer := true

var level := 1
var xp := 0.0
var pending := 0
var picks := {}  # id -> rank
var offered: Array[Dictionary] = []
var _base := {}

@onready var player: Node = get_parent()

var _ui: CanvasLayer
var _choice_root: Control
var _title: Label
var _cards: Array[Button] = []
var _card_labels: Array[Label] = []
var _build_label: Label
var _xp_bar: ProgressBar
var _level_label: Label


func _ready() -> void:
	add_to_group("player_progression")
	process_mode = Node.PROCESS_MODE_ALWAYS
	for stat in GAUNTLET_STATS:
		_base["Gauntlet:" + stat] = player.get_node("Gauntlet").get(stat)
	for stat in MAGNETIZE_STATS:
		_base["Magnetize:" + stat] = player.get_node("Magnetize").get(stat)
	Magnetized.reset_defaults()
	_build_ui()
	_ui.visible = enabled
	_emit_xp()


func xp_needed() -> float:
	return 30.0 + 20.0 * (level - 1)


func add_xp(amount: float) -> void:
	if not enabled:
		return
	xp += amount
	while xp >= xp_needed():
		xp -= xp_needed()
		level += 1
		pending += 1
		Sfx.play_3d(player, LEVEL_SOUND, (player as Node3D).global_position + Vector3.UP, -4.0, 0.0)
	_emit_xp()
	if pending > 0 and auto_offer and not _choice_root.visible:
		_open_choice()


func branch_picks(branch: String) -> int:
	var n := 0
	for id in picks:
		if Upgrades.by_id(id)["branch"] == branch:
			n += picks[id]
	return n


func rank_of(id: String) -> int:
	return picks.get(id, 0)


## Upgrades you could be offered right now.
func available() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for u in Upgrades.ALL:
		if rank_of(u["id"]) >= u["max"]:
			continue
		if branch_picks(u["branch"]) < Upgrades.TIER_NEEDS[u["tier"]]:
			continue
		out.append(u)
	return out


## Pick 3 different upgrades to offer (keystones, once unlocked, show up more often).
func roll_offer() -> Array[Dictionary]:
	var pool := available()
	var result: Array[Dictionary] = []
	while result.size() < 3 and not pool.is_empty():
		var total := 0.0
		for u in pool:
			total += 3.0 if u["tier"] == 3 else 1.0
		var r := randf() * total
		for u in pool:
			r -= 3.0 if u["tier"] == 3 else 1.0
			if r <= 0.0:
				result.append(u)
				pool.erase(u)
				break
	return result


## Take upgrade `id` (used by the cards, and by tests).
func take(id: String) -> void:
	picks[id] = rank_of(id) + 1
	Upgrades.apply(id, player)
	picked.emit(id)
	_refresh_build_label()


func choose(index: int) -> void:
	if index < 0 or index >= offered.size():
		return
	take(offered[index]["id"])
	pending -= 1
	if pending > 0 and not available().is_empty():
		_open_choice()
	else:
		pending = 0
		_close_choice()


## Back to level 1 with no upgrades (new run).
func reset() -> void:
	for key in _base:
		var parts: PackedStringArray = (key as String).split(":")
		var node: Node = player.get_node(parts[0])
		if parts[1] == "slot_count":
			node.call("set_slot_count", _base[key])
		else:
			node.set(parts[1], _base[key])
	Magnetized.reset_defaults()
	level = 1
	xp = 0.0
	pending = 0
	picks.clear()
	_close_choice()
	_refresh_build_label()
	_emit_xp()


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if _choice_root.visible and event is InputEventKey and event.pressed and not event.echo:
		var k: int = (event as InputEventKey).physical_keycode
		if k >= KEY_1 and k <= KEY_3:
			choose(k - KEY_1)
			get_viewport().set_input_as_handled()
	elif debug_levels and event.is_action_pressed("debug_level"):
		add_xp(xp_needed() - xp)


func _process(_delta: float) -> void:
	if not enabled:
		return
	_build_label.visible = Input.is_action_pressed("show_build") or _choice_root.visible


func _emit_xp() -> void:
	xp_changed.emit(xp, xp_needed(), level)
	if _xp_bar:
		_xp_bar.max_value = xp_needed()
		_xp_bar.value = xp
		_level_label.text = "LEVEL %d" % level


## Show the 3 cards (normally automatic on level-up).
func open_choice() -> void:
	_open_choice()


func is_choosing() -> bool:
	return _choice_root.visible


func _open_choice() -> void:
	offered = roll_offer()
	if offered.is_empty():
		pending = 0
		return
	_title.text = "LEVEL %d  -  choose an upgrade" % level
	for i in _cards.size():
		var card := _cards[i]
		card.visible = i < offered.size()
		if not card.visible:
			continue
		var u: Dictionary = offered[i]
		var branch: Dictionary = Upgrades.BRANCHES[u["branch"]]
		var rank := rank_of(u["id"]) + 1
		var tier_text := "KEYSTONE" if u["tier"] == 3 else ("" if u["max"] == 1 else "%d / %d" % [rank, u["max"]])
		_card_labels[i].text = "%d   %s\n\n%s\n\n%s\n\n%s" % [i + 1, branch["name"], u["name"], u["desc"], tier_text]
		_card_labels[i].add_theme_color_override("font_color", branch["color"])
		var style := card.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		style.border_color = branch["color"]
		style.set_border_width_all(4 if u["tier"] == 3 else 2)
		card.add_theme_stylebox_override("normal", style)
	_choice_root.visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_choice() -> void:
	if _choice_root and _choice_root.visible:
		_choice_root.visible = false
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _refresh_build_label() -> void:
	if _build_label == null:
		return
	var lines := PackedStringArray(["BUILD  (hold Tab)", ""])
	for b in Upgrades.BRANCHES:
		var names := PackedStringArray()
		for id in picks:
			var u := Upgrades.by_id(id)
			if u["branch"] == b:
				names.append(u["name"] + (" x%d" % picks[id] if picks[id] > 1 else ""))
		lines.append("%s  (%d):  %s" % [Upgrades.BRANCHES[b]["name"], branch_picks(b), ", ".join(names) if names.size() > 0 else "-"])
	_build_label.text = "\n".join(lines)


func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 10
	_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ui)

	# XP bar under the health bar, and the level number above it.
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.anchor_top = 1.0
	_xp_bar.anchor_bottom = 1.0
	_xp_bar.offset_left = 28.0
	_xp_bar.offset_right = 368.0
	_xp_bar.offset_top = -26.0
	_xp_bar.offset_bottom = -20.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.95, 0.85, 0.5)
	_xp_bar.add_theme_stylebox_override("background", bg)
	_xp_bar.add_theme_stylebox_override("fill", fill)
	_xp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_xp_bar)
	_level_label = Label.new()
	_level_label.anchor_top = 1.0
	_level_label.anchor_bottom = 1.0
	_level_label.offset_left = 28.0
	_level_label.offset_right = 368.0
	_level_label.offset_top = -86.0
	_level_label.offset_bottom = -60.0
	_level_label.add_theme_font_size_override("font_size", 18)
	_level_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	_level_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_level_label.add_theme_constant_override("outline_size", 4)
	_ui.add_child(_level_label)

	# Level-up choice screen.
	_choice_root = Control.new()
	_choice_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice_root.visible = false
	_ui.add_child(_choice_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.0, 0.05, 0.7)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice_root.add_child(dim)
	_title = Label.new()
	_title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_title.offset_left = -500.0
	_title.offset_right = 500.0
	_title.offset_top = 70.0
	_title.offset_bottom = 120.0
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 40)
	_title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	_title.add_theme_color_override("font_outline_color", Color.BLACK)
	_title.add_theme_constant_override("outline_size", 8)
	_choice_root.add_child(_title)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_CENTER)
	row.offset_left = -560.0
	row.offset_right = 560.0
	row.offset_top = -220.0
	row.offset_bottom = 120.0
	row.add_theme_constant_override("separation", 30)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_choice_root.add_child(row)
	for i in 3:
		var card := Button.new()
		card.custom_minimum_size = Vector2(340, 340)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.07, 0.05, 0.1, 0.95)
		style.set_corner_radius_all(10)
		style.set_border_width_all(2)
		style.content_margin_left = 20
		style.content_margin_right = 20
		card.add_theme_stylebox_override("normal", style)
		var hover := style.duplicate() as StyleBoxFlat
		hover.bg_color = Color(0.14, 0.09, 0.2, 0.98)
		card.add_theme_stylebox_override("hover", hover)
		card.add_theme_stylebox_override("pressed", hover)
		card.pressed.connect(choose.bind(i))
		row.add_child(card)
		_cards.append(card)
		# Buttons can't wrap text in Godot 4.2, so the text is a wrapping Label on top.
		var text := Label.new()
		text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		text.offset_left = 20.0
		text.offset_right = -20.0
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text.add_theme_font_size_override("font_size", 22)
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(text)
		_card_labels.append(text)

	# Build overview (hold Tab, and shown during level-ups).
	_build_label = Label.new()
	_build_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_build_label.offset_left = -560.0
	_build_label.offset_right = 560.0
	_build_label.offset_top = -140.0
	_build_label.offset_bottom = -10.0
	_build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_label.add_theme_font_size_override("font_size", 18)
	_build_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_build_label.add_theme_constant_override("outline_size", 5)
	_build_label.visible = false
	_ui.add_child(_build_label)
	_refresh_build_label()
