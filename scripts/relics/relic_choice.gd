extends CanvasLayer
## "Choose a relic" screen: up to 3 cards (click, or press 1-3). Pauses the game while
## open. Make one with RelicChoice.open(context, ids, title, on_pick) - on_pick(id) is
## called with the chosen relic id, then the screen frees itself.

const DB = preload("res://scripts/relics/relic_db.gd")

var ids: Array = []
var on_pick: Callable
var _was_mouse := Input.MOUSE_MODE_CAPTURED
var _done := false


static func open(context: Node, relic_ids: Array, title: String, pick: Callable, bag: Node = null) -> CanvasLayer:
	var c: CanvasLayer = load("res://scripts/relics/relic_choice.gd").new()
	c.ids = relic_ids
	c.on_pick = pick
	c.set_meta("title", title)
	c.set_meta("bag", bag)
	context.get_tree().root.add_child(c)
	return c


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("relic_choice")
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.01, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var title := Label.new()
	title.text = String(get_meta("title", "CHOOSE A RELIC"))
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.offset_left = -600.0
	title.offset_right = 600.0
	title.offset_top = 30.0
	title.offset_bottom = 90.0
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 8)
	root.add_child(title)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_CENTER)
	row.offset_left = -480.0
	row.offset_right = 480.0
	row.offset_top = -170.0
	row.offset_bottom = 170.0
	row.add_theme_constant_override("separation", 20)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(row)
	var bag: Node = get_meta("bag")
	for i in ids.size():
		var id: String = ids[i]
		var r := DB.info(id)
		var col := DB.color(id)
		var card := Button.new()
		card.custom_minimum_size = Vector2(300, 330)
		card.focus_mode = Control.FOCUS_NONE
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.08, 0.06, 0.05, 0.96)
		style.set_corner_radius_all(10)
		style.set_border_width_all(3 if r["rarity"] != DB.WORN else 2)
		style.border_color = col
		card.add_theme_stylebox_override("normal", style)
		var hover := style.duplicate() as StyleBoxFlat
		hover.bg_color = Color(0.16, 0.12, 0.08, 0.98)
		card.add_theme_stylebox_override("hover", hover)
		card.add_theme_stylebox_override("pressed", hover)
		card.pressed.connect(_pick.bind(i))
		row.add_child(card)
		var text := Label.new()
		text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		text.offset_left = 22.0
		text.offset_right = -22.0
		text.offset_top = 18.0
		text.offset_bottom = -18.0
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var temper := ""
		if bag and bag.call("tier", id) > 0:
			temper = "\n\nTEMPER  ->  %s" % ["", "I", "II", "III"][mini(int(bag.call("tier", id)) + 1, 3)]
		var e: Dictionary = DB.ERAS[DB.era(id)]
		text.text = "%d\n%s\nERA %s  \u00b7  %s\n\n%s\n\n%s%s" % [i + 1, DB.RARITY[r["rarity"]]["name"], e["num"], e["name"], r["name"], r["desc"], temper]
		text.add_theme_font_size_override("font_size", 17)
		text.add_theme_color_override("font_color", col)
		card.add_child(text)
	_was_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = (event as InputEventKey).physical_keycode
		if k >= KEY_1 and k < KEY_1 + ids.size():
			_pick(k - KEY_1)
			get_viewport().set_input_as_handled()


func _pick(i: int) -> void:
	if _done:
		return
	_done = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if on_pick.is_valid():
		on_pick.call(ids[i])
	queue_free()
