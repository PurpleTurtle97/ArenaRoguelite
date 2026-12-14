@tool
extends Node3D
## First-person view of the right hand: the same KayKit character as the third-person
## body, but only its right arm is drawn, held in the "aiming" pose, wearing the magnet
## gauntlet cuff. Only the first-person camera renders it (render layer 3).

const MODEL := preload("res://assets/kaykit/Rogue_Hooded.glb")
const TEXTURE := preload("res://assets/kaykit/magneto_ninja_texture.png")
const Parts = preload("res://scripts/player/parts.gd")

const LAYERS := preload("res://scripts/core/layers.gd").VIS_VIEWMODEL
const MODEL_SCALE := 0.78
const CUFF_RADIUS := 0.105
const CUFF_LENGTH := 0.26
const POSE_ANIM := "1H_Ranged_Aiming"
const POSE_TIME := 0.5

## Where the arm's shoulder sits relative to the camera (metres), and its tilt (degrees).
## Tweak these in the Inspector (Player > Head > CameraArm > Camera3D > Viewmodel).
@export var shoulder := Vector3(0.24, -0.14, 0.0)
@export var tilt_degrees := Vector3(10.0, 8.0, 0.0)
## Shrinks the first-person arm (the chunky chibi arm reads better a bit smaller).
@export var arm_scale := 0.7

var slot_markers: Array[Node3D] = []
var slot_balls: Array[MeshInstance3D] = []
var _rig: Node3D
var _kick := 0.0
var _bob := 0.0
var _sway := Vector2.ZERO


func _ready() -> void:
	if _rig == null:
		_build()


func _build() -> void:
	_rig = Node3D.new()
	_rig.name = "Rig"
	add_child(_rig)

	var model := MODEL.instantiate() as Node3D
	if model == null:
		push_error("Could not load the character model - check assets/kaykit was imported.")
		return
	model.name = "Arm"
	model.scale = Vector3.ONE * MODEL_SCALE
	model.rotation.y = PI
	# Put the model's right shoulder (model space -0.212, 1.107, 0) at the rig's origin.
	model.position = -Vector3(0.212, 1.107, 0.0) * MODEL_SCALE
	_rig.add_child(model)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = TEXTURE
	mat.roughness = 0.85
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.layers = LAYERS
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = mi.name == "Rogue_ArmRight"
		# Godot culls skinned meshes using their rest (T-pose) bounds, where the arm sticks
		# out sideways off-screen; a big margin stops the posed arm from being culled.
		mi.extra_cull_margin = 4.0
	for node in model.find_children("*", "BoneAttachment3D", true, false):
		(node as Node3D).visible = false

	var skeleton := model.find_child("Skeleton3D", true, false) as Skeleton3D
	var forearm := BoneAttachment3D.new()
	forearm.name = "GauntletMount"
	forearm.bone_name = "lowerarm.r"
	skeleton.add_child(forearm)
	var cuff := Parts.gauntlet_cuff(forearm, CUFF_RADIUS, CUFF_LENGTH, LAYERS)
	slot_markers.assign(cuff["markers"])
	slot_balls.assign(cuff["balls"])
	for node in forearm.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Hold the arm still in the raised part of the aiming pose. (Looping the animation made
	# the arm dip below the screen at the start of every cycle.)
	var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	anim.play(POSE_ANIM)
	anim.seek(POSE_TIME, true)
	anim.pause()
	_apply_rig(Vector3.ZERO)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _rig == null:
		return
	var player := owner as CharacterBody3D
	var speed := 0.0
	var grounded := true
	if player:
		speed = Vector2(player.velocity.x, player.velocity.z).length()
		grounded = player.is_on_floor()
	if grounded:
		_bob += delta * speed * 1.4
	var bob_amount := clampf(speed / 11.0, 0.0, 1.0) * 0.014
	var bob := Vector3(sin(_bob) * bob_amount, -absf(cos(_bob)) * bob_amount, 0.0)
	_kick = move_toward(_kick, 0.0, delta * 7.0)
	_sway = _sway.lerp(Vector2.ZERO, clampf(delta * 8.0, 0.0, 1.0))
	_apply_rig(bob)


func _apply_rig(bob: Vector3) -> void:
	_rig.position = shoulder + bob + Vector3(-_sway.x * 0.03, _sway.y * 0.03, _kick * 0.06)
	_rig.rotation_degrees = tilt_degrees + Vector3(_kick * 6.0 + _sway.y * 3.0, -_sway.x * 3.0, 0.0)
	_rig.scale = Vector3.ONE * arm_scale


## Called by the player with mouse movement, so the hand lags a little behind the view.
func add_look_sway(relative: Vector2) -> void:
	_sway = (_sway + relative * 0.0015).limit_length(1.0)


func kick() -> void:
	_kick = 1.0


func set_slot_loaded(slot: int, is_loaded: bool) -> void:
	if slot < 0 or slot >= slot_balls.size():
		return
	var ball := slot_balls[slot]
	var was_visible := ball.visible
	ball.visible = is_loaded
	if is_loaded and not was_visible:
		ball.scale = Vector3.ONE * 1.8
		ball.create_tween().tween_property(ball, "scale", Vector3.ONE, 0.15).set_trans(Tween.TRANS_BACK)


func get_slot_position(slot: int) -> Vector3:
	if slot < 0 or slot >= slot_markers.size():
		# Model failed to load: fire from roughly where the right hand would be.
		return global_transform * Vector3(0.25, -0.25, -0.4)
	return slot_markers[slot].global_position
