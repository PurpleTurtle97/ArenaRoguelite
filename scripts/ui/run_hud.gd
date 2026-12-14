extends Control
## Run HUD for the Collector's Labyrinth: floor number and keys (top right), the items
## you've found (under that), a big banner for new floors / win / death, and short
## "toasts" for keys and items.

const GOLD := Color(1.0, 0.78, 0.4)

var _floor_label: Label
var _keys_label: Label
var _items_label: Label
var _banner_title: Label
var _banner_sub: Label
var _toast_title: Label
var _toast_sub: Label
var _banner_time := 0.0
var _toast_time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_floor_label = _label(26, GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	_place(_floor_label, Control.PRESET_TOP_RIGHT, -420, 44, -20, 78)
	_keys_label = _label(24, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	_place(_keys_label, Control.PRESET_TOP_RIGHT, -420, 78, -20, 110)
	_items_label = _label(16, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_RIGHT)
	_place(_items_label, Control.PRESET_TOP_RIGHT, -420, 112, -20, 412)

	_banner_title = _label(64, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_place(_banner_title, Control.PRESET_CENTER_TOP, -600, 110, 600, 190)
	_banner_sub = _label(28, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_place(_banner_sub, Control.PRESET_CENTER_TOP, -600, 190, 600, 230)

	_toast_title = _label(30, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_place(_toast_title, Control.PRESET_CENTER_BOTTOM, -500, -230, 500, -190)
	_toast_sub = _label(20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_place(_toast_sub, Control.PRESET_CENTER_BOTTOM, -500, -192, 500, -162)
	_banner_title.modulate.a = 0.0
	_banner_sub.modulate.a = 0.0
	_toast_title.modulate.a = 0.0
	_toast_sub.modulate.a = 0.0


func _place(c: Control, preset: int, left: float, top: float, right: float, bottom: float) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = left
	c.offset_top = top
	c.offset_right = right
	c.offset_bottom = bottom


func _label(size: int, color: Color, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", maxi(4, size / 5))
	add_child(l)
	return l


func _process(delta: float) -> void:
	_banner_time -= delta
	var ba := clampf(_banner_time, 0.0, 1.0)
	_banner_title.modulate.a = ba
	_banner_sub.modulate.a = ba
	_toast_time -= delta
	var ta := clampf(_toast_time, 0.0, 1.0)
	_toast_title.modulate.a = ta
	_toast_sub.modulate.a = ta


func set_floor(number: int, total: int) -> void:
	_floor_label.text = "FLOOR %d / %d" % [number, total]


func set_keys(have: int, need: int) -> void:
	_keys_label.text = "CURATOR'S KEYS  %d / %d" % [have, need]
	_keys_label.add_theme_color_override("font_color", GOLD if have >= need else Color.WHITE)


## Generic two lines top right (for stages without floors/keys).
func set_status(line1: String, line2: String) -> void:
	_floor_label.text = line1
	_keys_label.text = line2
	_keys_label.add_theme_color_override("font_color", Color.WHITE)


func set_items(items: Array) -> void:
	var counts := {}
	var order: Array[String] = []
	for item in items:
		var name: String = item["name"]
		if not counts.has(name):
			counts[name] = 0
			order.append(name)
		counts[name] += 1
	var lines := PackedStringArray()
	for name in order:
		lines.append("%s  x%d" % [name, counts[name]] if counts[name] > 1 else name)
	_items_label.text = "\n".join(lines)


func banner(title: String, subtitle: String, duration := 3.5) -> void:
	_banner_title.text = title
	_banner_sub.text = subtitle
	_banner_time = duration


func toast(title: String, subtitle: String, color := GOLD) -> void:
	_toast_title.text = title
	_toast_title.add_theme_color_override("font_color", color)
	_toast_sub.text = subtitle
	_toast_time = 2.5
