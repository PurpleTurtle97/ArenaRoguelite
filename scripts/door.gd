@tool
extends Node3D
## A sliding door. The panel slides sideways into the wall when opened.
## Press F (interact) while looking at it.

@export var door_name := "NORTH":
	set(value):
		door_name = value
		if is_node_ready():
			_refresh()

@export var door_color := Color(0.8, 0.3, 0.2):
	set(value):
		door_color = value
		if is_node_ready():
			_refresh()

@export var slide_distance := 4.2
@export var open_time := 0.7

var is_open := false
var _tween: Tween

@onready var panel: AnimatableBody3D = $Panel
@onready var panel_mesh: MeshInstance3D = $Panel/Mesh
@onready var sign_label: Label3D = $Sign


func _ready() -> void:
	_refresh()


func _refresh() -> void:
	sign_label.text = door_name
	sign_label.modulate = door_color.lightened(0.35)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = door_color
	mat.metallic = 0.3
	mat.roughness = 0.45
	panel_mesh.material_override = mat


func get_prompt() -> String:
	return "[F]  %s %s door" % ["Close" if is_open else "Open", door_name.capitalize()]


func interact() -> void:
	is_open = not is_open
	if _tween:
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(panel, "position:x", slide_distance if is_open else 0.0, open_time)
