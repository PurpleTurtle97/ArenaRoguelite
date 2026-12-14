@tool
extends Node3D
const CharacterModel = preload("res://scripts/core/character_model.gd")
## Third-person body: "Void Sentinel", the magneto-ninja made with Meshy (rigged, Mixamo
## skeleton, 9 animations of its own plus the shared "ual/" clip library). A soft purple
## glow map is added on top of its texture.
## An AnimationTree blends idle / jog / sprint / backpedal / air / slide / crouch, turns the body toward the
## movement direction when strafing, holds the gauntlet arm out while firing, and plays a
## hit reaction when the player takes damage.
## Lives on render layer 2: only the third-person camera draws it (its shadow always shows).

const MODEL := preload("res://assets/meshy/void_sentinel.glb")
const Vfx = preload("res://scripts/fx/vfx.gd")
const EMISSION := preload("res://assets/meshy/void_sentinel_emission.png")
## The "worn" look (tools/bake_worn_sentinel.py): woven cloth, leather wraps, dulled and
## chipped plates, grime and dust, the purple faded to a dye. Set `worn` false for the
## original clean Meshy textures.
const WORN_ALBEDO := "res://assets/meshy/worn/sentinel_worn_albedo.png"
const WORN_ORM := "res://assets/meshy/worn/sentinel_worn_orm.png"
const WORN_NORMAL := "res://assets/meshy/worn/sentinel_worn_normal.png"
static var worn := true

const LAYERS := preload("res://scripts/core/layers.gd").VIS_BODY
const SKELETON_PATH := "SmartRigArmature/Skeleton3D"
## Locomotion states -> clips. "ual/..." clips come from the shared library
## (scripts/core/character_model.gd); the rest are the model's own.
const STATES := {
	"idle": "Combat_Stance",
	"run": "ual/Jog_Fwd",
	"sprint": "ual/Sprint",
	"back": "Walk_Backward",
	"air": "ual/NinjaJump_Idle",
	"slide": "ual/Slide",
	"crouch": "ual/Crouch_Idle",
	"crouch_move": "ual/Crouch_Fwd",
}
## Ground speed (m/s) each moving clip is played at 1x; faster movement plays it faster.
const CLIP_SPEED := {"run": 4.5, "sprint": 6.5, "back": 4.5, "crouch_move": 2.0}
const CAST_ANIM := "mage_soell_cast_3"
## Moment in the cast animation where the arm is fully extended (held while aiming).
const CAST_POSE_TIME := 1.5
const HIT_ANIM := "Hit_Reaction"
## The three spheres modeled into the gauntlet, in the right forearm bone's space
## (found by locating the bright sphere vertices in the mesh).
const SLOT_OFFSETS := [
	Vector3(-0.028, 0.103, -0.099),
	Vector3(-0.033, 0.178, -0.086),
	Vector3(-0.032, 0.258, -0.078),
]

@export var glow_strength := 0.04

var model: Node3D
var skeleton: Skeleton3D
var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var slot_markers: Array[Node3D] = []
var slot_balls: Array[MeshInstance3D] = []
var _state := "idle"
var _aim := 0.0
var _aim_timer := 0.0
var _yaw_offset := 0.0


func _ready() -> void:
	if model == null:
		_build()


func _build() -> void:
	model = CharacterModel.instantiate(MODEL)
	if model == null:
		push_error("Could not load assets/meshy/void_sentinel.glb - was it imported?")
		return
	model.name = "Model"
	model.rotation.y = PI  # the model faces +Z; the player faces -Z
	add_child(model)

	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.layers = LAYERS
		mi.extra_cull_margin = 1.5  # posed limbs can leave the rest-pose bounds
		mi.material_override = glow_material(mi, glow_strength)

	skeleton = model.get_node(SKELETON_PATH) as Skeleton3D
	anim_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	CharacterModel.add_clip_library(anim_player)

	var slots := add_slots(skeleton, LAYERS)
	slot_markers.assign(slots["markers"])
	slot_balls.assign(slots["balls"])

	if not Engine.is_editor_hint():
		_build_anim_tree()
		var player := get_parent()
		if player and player.has_signal("damaged"):
			player.connect("damaged", _on_damaged)


## Slot markers on the gauntlet's three spheres, each with a glowing ball that shows the
## slot is loaded (the model's silver sphere shows through when it has been fired).
static func add_slots(skeleton: Skeleton3D, layers: int) -> Dictionary:
	var forearm := BoneAttachment3D.new()
	forearm.name = "GauntletMount"
	forearm.bone_name = "mixamorig_RightForeArm"
	skeleton.add_child(forearm)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.7, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.75, 0.45, 1.0)
	mat.emission_energy_multiplier = 3.0
	var mesh := SphereMesh.new()
	mesh.radius = 0.013
	mesh.height = 0.026
	var shell_mesh := SphereMesh.new()
	shell_mesh.radius = 0.024
	shell_mesh.height = 0.048
	var shell_mat := Vfx.energy_mat(Color(0.62, 0.28, 1.0), 2.2, 1.4)
	var markers: Array[Node3D] = []
	var balls: Array[MeshInstance3D] = []
	for i in SLOT_OFFSETS.size():
		var marker := Node3D.new()
		marker.name = "Slot%d" % i
		marker.position = SLOT_OFFSETS[i]
		forearm.add_child(marker)
		markers.append(marker)
		var ball := MeshInstance3D.new()
		ball.mesh = mesh
		ball.material_override = mat
		ball.layers = layers
		ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker.add_child(ball)
		var shell := MeshInstance3D.new()
		shell.mesh = shell_mesh
		shell.material_override = shell_mat
		shell.layers = layers
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ball.add_child(shell)  # hides/shows with the ball
		balls.append(ball)
	var glow := OmniLight3D.new()
	glow.name = "GauntletGlow"
	glow.light_color = Color(0.62, 0.3, 1.0)
	glow.light_energy = 0.6
	glow.omni_range = 0.9
	glow.position = SLOT_OFFSETS[1] + Vector3(0, 0, -0.05)
	forearm.add_child(glow)
	return {"markers": markers, "balls": balls, "light": glow}


## The model's material with a purple glow added, single-sided (shared with the viewmodel).
static func glow_material(mi: MeshInstance3D, strength: float) -> Material:
	var base := mi.get_active_material(0)
	if not base is StandardMaterial3D:
		return base
	var mat := (base as StandardMaterial3D).duplicate() as StandardMaterial3D
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.emission_enabled = true
	mat.emission = Color.WHITE
	mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	mat.emission_texture = EMISSION
	mat.emission_energy_multiplier = strength
	if worn and ResourceLoader.exists(WORN_ALBEDO):
		mat.albedo_texture = load(WORN_ALBEDO)
		var orm: Texture2D = load(WORN_ORM)
		mat.roughness_texture = orm
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		mat.metallic_texture = orm
		mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		mat.ao_enabled = true
		mat.ao_texture = orm
		mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		mat.ao_light_affect = 0.3
		mat.normal_enabled = true
		mat.normal_texture = load(WORN_NORMAL)
	return mat


func _build_anim_tree() -> void:
	for anim_name in STATES.values():
		var a := anim_player.get_animation(anim_name)
		if a:
			a.loop_mode = Animation.LOOP_LINEAR

	var tree := AnimationNodeBlendTree.new()

	# Locomotion: one clip per state, cross-faded.
	var loco := AnimationNodeTransition.new()
	loco.xfade_time = 0.18
	tree.add_node("loco", loco)
	var i := 0
	for state in STATES:
		loco.add_input(state)
		var clip := AnimationNodeAnimation.new()
		clip.animation = STATES[state]
		tree.add_node("clip_" + state, clip)
		tree.connect_node("loco", i, "clip_" + state)
		i += 1
	tree.add_node("speed", AnimationNodeTimeScale.new())
	tree.connect_node("speed", 0, "loco")

	# Gauntlet arm held out (frozen frame of the cast animation), right arm bones only.
	var cast := AnimationNodeAnimation.new()
	cast.animation = CAST_ANIM
	tree.add_node("cast_clip", cast)
	tree.add_node("aim_seek", AnimationNodeTimeSeek.new())
	tree.connect_node("aim_seek", 0, "cast_clip")
	var aim := AnimationNodeBlend2.new()
	aim.filter_enabled = true
	for b in skeleton.get_bone_count():
		var bone := skeleton.get_bone_name(b)
		if bone.begins_with("mixamorig_Right") and not ("Leg" in bone or "Foot" in bone or "Toe" in bone):
			aim.set_filter_path(NodePath(SKELETON_PATH + ":" + bone), true)
	tree.add_node("aim", aim)
	tree.connect_node("aim", 0, "speed")
	tree.connect_node("aim", 1, "aim_seek")

	# Hit reaction on top of everything.
	var hit_clip := AnimationNodeAnimation.new()
	hit_clip.animation = HIT_ANIM
	tree.add_node("hit_clip", hit_clip)
	var hit := AnimationNodeOneShot.new()
	hit.fadein_time = 0.05
	hit.fadeout_time = 0.3
	tree.add_node("hit", hit)
	tree.connect_node("hit", 0, "aim")
	tree.connect_node("hit", 1, "hit_clip")
	tree.connect_node("output", 0, "hit")

	anim_tree = AnimationTree.new()
	anim_tree.name = "AnimationTree"
	model.add_child(anim_tree)
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)
	anim_tree.tree_root = tree
	anim_tree.active = true


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or anim_tree == null:
		return
	var player := get_parent() as CharacterBody3D
	if player == null:
		return

	var local := player.global_transform.basis.inverse() * player.velocity
	var flat := Vector2(local.x, local.z)
	var speed := flat.length()
	var move_angle := atan2(local.x, -local.z)  # 0 = forward, +PI/2 = right

	var state := "idle"
	var yaw_target := 0.0
	var is_sliding: bool = player.get("sliding") == true
	var is_crouching: bool = player.get("crouching") == true
	if is_sliding:
		state = "slide"
	elif not player.is_on_floor():
		state = "air"
	elif is_crouching:
		state = "crouch_move" if speed > 0.6 else "crouch"
		if speed > 0.6:
			yaw_target = -clampf(move_angle, -PI * 0.5, PI * 0.5)
	elif speed > 0.6:
		if absf(move_angle) <= deg_to_rad(110.0):
			state = "sprint" if player.has_method("is_sprinting") and player.is_sprinting() else "run"
			yaw_target = -clampf(move_angle, -PI * 0.5, PI * 0.5)
		else:
			state = "back"
			var back_angle := move_angle - signf(move_angle) * PI
			yaw_target = -clampf(back_angle, -PI * 0.4, PI * 0.4)
	if _aim > 0.5:
		yaw_target *= 0.4  # keep facing roughly where we aim while shooting

	if state != _state:
		_state = state
		anim_tree.set("parameters/loco/transition_request", state)

	_yaw_offset = lerp_angle(_yaw_offset, yaw_target, clampf(delta * 10.0, 0.0, 1.0))
	model.rotation.y = PI + _yaw_offset

	var scale := 1.0
	if CLIP_SPEED.has(state):
		scale = clampf(speed / CLIP_SPEED[state], 0.6, 1.8)
	anim_tree.set("parameters/speed/scale", scale)

	_aim_timer -= delta
	_aim = move_toward(_aim, 1.0 if _aim_timer > 0.0 else 0.0, delta * (14.0 if _aim_timer > 0.0 else 5.0))
	anim_tree.set("parameters/aim/blend_amount", _aim)
	anim_tree.set("parameters/aim_seek/seek_request", CAST_POSE_TIME)


func _on_damaged(_amount: float) -> void:
	if anim_tree:
		anim_tree.set("parameters/hit/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func aim_pulse() -> void:
	_aim_timer = 0.8


func set_slot_loaded(slot: int, is_loaded: bool) -> void:
	set_ball_loaded(slot_balls, slot, is_loaded)


## Shows or hides a slot's glowing ball (with a little pop when it comes back).
static func set_ball_loaded(balls: Array[MeshInstance3D], slot: int, is_loaded: bool) -> void:
	if slot < 0 or slot >= balls.size():
		return
	var ball := balls[slot]
	var was_visible := ball.visible
	ball.visible = is_loaded
	if is_loaded and not was_visible:
		ball.scale = Vector3.ONE * 1.8
		ball.create_tween().tween_property(ball, "scale", Vector3.ONE, 0.15).set_trans(Tween.TRANS_BACK)


func get_slot_position(slot: int) -> Vector3:
	if slot >= slot_markers.size() and slot_markers.size() > 0:
		# Extra slots (Barrage) sit just past the last sphere.
		var last := slot_markers[slot_markers.size() - 1]
		return last.global_position + last.global_transform.basis.y * 0.07 * (slot - slot_markers.size() + 1)
	if slot < 0 or slot >= slot_markers.size():
		return global_transform * Vector3(0.3, 1.2, -0.3)
	return slot_markers[slot].global_position
