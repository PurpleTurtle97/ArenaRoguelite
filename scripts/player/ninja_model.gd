@tool
extends Node3D
const CharacterModel = preload("res://scripts/core/character_model.gd")
## Third-person body: KayKit's hooded rogue (CC0), recoloured as the magneto-ninja
## (dark cloth, purple accents), with the magnet gauntlet cuff on the right forearm.
## An AnimationTree blends idle / run / strafe / backpedal / jump, and layers a
## right-arm "aiming" pose on top for a moment after each shot.
## Lives on render layer 2: only the third-person camera draws it (its shadow always shows).

const MODEL := preload("res://assets/kaykit/Rogue_Hooded.glb")
const TEXTURE := preload("res://assets/kaykit/magneto_ninja_texture.png")
const Parts = preload("res://scripts/player/parts.gd")

const LAYERS := preload("res://scripts/core/layers.gd").VIS_BODY
## The rogue is ~2.4 units tall; this makes it about 1.85 m.
const MODEL_SCALE := 0.78
const HIDDEN_PROPS := ["Knife_Offhand", "1H_Crossbow", "2H_Crossbow", "Knife", "Throwable"]
const AIM_BONES := ["upperarm.r", "lowerarm.r", "wrist.r", "hand.r", "handslot.r"]
const STATES := {
	"idle": "Idle",
	"run": "Running_A",
	"strafe_left": "Running_Strafe_Left",
	"strafe_right": "Running_Strafe_Right",
	"back": "Walking_Backwards",
	"air": "Jump_Idle",
}
const AIM_ANIM := "1H_Ranged_Aiming"
## Forearm cuff size, in the model's own units.
const CUFF_RADIUS := 0.105
const CUFF_LENGTH := 0.26

var model: Node3D
var skeleton: Skeleton3D
var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var slot_markers: Array[Node3D] = []
var slot_balls: Array[MeshInstance3D] = []
var _state := "idle"
var _aim := 0.0
var _aim_timer := 0.0


func _ready() -> void:
	if model == null:
		_build()


func _build() -> void:
	model = CharacterModel.instantiate(MODEL)
	if model == null:
		push_error("Could not load the character model - check assets/kaykit was imported.")
		return
	model.name = "Model"
	model.scale = Vector3.ONE * MODEL_SCALE
	model.rotation.y = PI  # the model faces +Z; the player faces -Z
	add_child(model)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = TEXTURE
	mat.roughness = 0.85
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.layers = LAYERS
		mi.material_override = mat
		mi.extra_cull_margin = 1.5  # posed limbs can leave the rest-pose bounds
	for prop_name in HIDDEN_PROPS:
		var prop := model.find_child(prop_name, true, false) as Node3D
		if prop:
			prop.visible = false

	skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	anim_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer

	# Gauntlet cuff on the right forearm (bone axis +Y runs toward the hand).
	var forearm := BoneAttachment3D.new()
	forearm.name = "GauntletMount"
	forearm.bone_name = "lowerarm.r"
	skeleton.add_child(forearm)
	var cuff := Parts.gauntlet_cuff(forearm, CUFF_RADIUS, CUFF_LENGTH, LAYERS)
	slot_markers.assign(cuff["markers"])
	slot_balls.assign(cuff["balls"])

	if not Engine.is_editor_hint():
		_build_anim_tree()


func _build_anim_tree() -> void:
	for anim_name in STATES.values() + [AIM_ANIM]:
		var a := anim_player.get_animation(anim_name)
		if a:
			a.loop_mode = Animation.LOOP_LINEAR

	var blend_tree := AnimationNodeBlendTree.new()
	var loco := AnimationNodeTransition.new()
	loco.xfade_time = 0.15
	blend_tree.add_node("loco", loco)
	var i := 0
	for state in STATES:
		loco.add_input(state)
		var clip := AnimationNodeAnimation.new()
		clip.animation = STATES[state]
		blend_tree.add_node("clip_" + state, clip)
		blend_tree.connect_node("loco", i, "clip_" + state)
		i += 1

	var aim_clip := AnimationNodeAnimation.new()
	aim_clip.animation = AIM_ANIM
	blend_tree.add_node("aim_clip", aim_clip)
	var aim := AnimationNodeBlend2.new()
	aim.filter_enabled = true
	for bone in AIM_BONES:
		aim.set_filter_path(NodePath("Rig/Skeleton3D:" + bone), true)
	blend_tree.add_node("aim", aim)
	blend_tree.connect_node("aim", 0, "loco")
	blend_tree.connect_node("aim", 1, "aim_clip")
	blend_tree.connect_node("output", 0, "aim")

	anim_tree = AnimationTree.new()
	anim_tree.name = "AnimationTree"
	model.add_child(anim_tree)
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)
	anim_tree.tree_root = blend_tree
	anim_tree.active = true


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or anim_tree == null:
		return
	var player := get_parent() as CharacterBody3D
	if player == null:
		return

	var local := player.global_transform.basis.inverse() * player.velocity
	var flat_speed := Vector2(local.x, local.z).length()
	var state := "idle"
	if not player.is_on_floor():
		state = "air"
	elif flat_speed > 0.6:
		if absf(local.x) > absf(local.z) * 1.2:
			state = "strafe_right" if local.x > 0.0 else "strafe_left"
		elif local.z > 0.5:
			state = "back"
		else:
			state = "run"
	if state != _state:
		_state = state
		anim_tree.set("parameters/loco/transition_request", state)

	_aim_timer -= delta
	_aim = move_toward(_aim, 1.0 if _aim_timer > 0.0 else 0.0, delta * (14.0 if _aim_timer > 0.0 else 5.0))
	anim_tree.set("parameters/aim/blend_amount", _aim)


func aim_pulse() -> void:
	_aim_timer = 0.8


func set_slot_loaded(slot: int, is_loaded: bool) -> void:
	if slot >= 0 and slot < slot_balls.size():
		slot_balls[slot].visible = is_loaded


func get_slot_position(slot: int) -> Vector3:
	if slot < 0 or slot >= slot_markers.size():
		# Model failed to load: fire from roughly where the right hand would be.
		return global_transform * Vector3(0.25, -0.25, -0.4)
	return slot_markers[slot].global_position
