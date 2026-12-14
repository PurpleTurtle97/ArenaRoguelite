@tool
extends Node3D
const CharacterModel = preload("res://scripts/core/character_model.gd")
const ViewmodelRender = preload("res://scripts/core/viewmodel_render.gd")
## First-person view of the right arm, using the same Meshy "Void Sentinel" model as the
## third-person body. The model is a single mesh, so to show only the arm every other bone
## is shrunk to nothing inside the shoulder. Only the first-person camera renders it
## (render layer 3).
##
## The arm is animated from the model's own clips, sampled every frame and blended:
## The base is a frame of the cast clip (pose_time), taken relative to the chest. On top
## of it the arm plays hand-keyed first-person animations on the rig's own bones (fingers,
## thumb, wrist, elbow, shoulder): see ARM ANIMATIONS below. A pose is a few named
## controls (curl, spread, wrist...) that _bone_offsets() turns into bone rotations.
## Then small camera-space layers: bob, sway, strafe lean, air lag, wall-run lean.

const MODEL := preload("res://assets/meshy/void_sentinel.glb")
const SentinelBody = preload("res://scripts/player/sentinel_body.gd")

const LAYERS := preload("res://scripts/core/layers.gd").VIS_VIEWMODEL
const SKELETON_PATH := "SmartRigArmature/Skeleton3D"
const POSE_ANIM := "mage_soell_cast_3"
## Sprint cycle for both arms: the shared library's sprint (proper arm pumping).
const RUN_ANIM := "ual/Sprint"
## Ground speed (m/s) the sprint clip plays at 1x (same as the third-person body).
const RUN_CLIP_SPEED := 6.5
const LEFT_PREFIXES := ["mixamorig_LeftArm", "mixamorig_LeftForeArm", "mixamorig_LeftHand"]
const KEEP_PREFIXES := ["mixamorig_RightArm", "mixamorig_RightForeArm", "mixamorig_RightHand"]
const Vfx = preload("res://scripts/fx/vfx.gd")
const ArmRig = preload("res://scripts/player/arm_rig.gd")
## Authored hand snapshots [clip, time] (most open / most closed frames of the model's clips).
const HAND_POSES := {
	"Right": {"open": ["mage_soell_cast_3", 2.1], "fist": ["Roll_Dodge", 1.1]},
	"Left": {"open": ["Roll_Dodge", 1.45], "fist": ["Combat_Stance", 0.3]},
}
const PURPLE := Color(0.62, 0.28, 1.0)

## Frame of the cast animation used as the held pose (seconds).
@export var pose_time := 1.2
## Where the arm's shoulder sits relative to the camera (metres), and its tilt (degrees).
## Tweak these in the Inspector (Player > Head > CameraArm > Camera3D > Viewmodel).
@export var shoulder := Vector3(0.3, -0.22, 0.05)
@export var tilt_degrees := Vector3(10.0, -12.0, 0.0)
@export var arm_scale := 1.0
@export var glow_strength := 0.04
@export var left_glow_strength := 0.02
## Furthest (metres) the wall-run arm may be moved toward the wall to reach it.
@export var max_reach_shift := 0.3

var slot_markers: Array[Node3D] = []
var slot_balls: Array[MeshInstance3D] = []
var _rig: Node3D
var _bob := 0.0
var _sway := Vector2.ZERO
# Spring offsets (position in metres, rotation in degrees) that every action kicks.
var _pos := Vector3.ZERO
var _pos_vel := Vector3.ZERO
var _rot := Vector3.ZERO
var _rot_vel := Vector3.ZERO
# Lodestar charge
var _charging := false
var _charge := 0.0
var _charge_orbs: Array[MeshInstance3D] = []
var _orbit := 0.0
var _arc_timer := 1.5
var _gauntlet_light: OmniLight3D
# Clip sampling
var _skel: Skeleton3D
var _arm  # ArmRig: posing, hand poses and IK
var _left_meshes: Array[MeshInstance3D] = []
var _left_shown := false
var _run_t := 0.0
## Sprinting: where the arms sit (added to the shoulder offset) so they only peek in.
@export var sprint_offset := Vector3(-0.15, 0.25, -0.05)
@export var sprint_tilt := Vector3(15.0, 12.0, 0.0)
var _ref_chest: Transform3D
# Animation state
var _sprint_w := 0.0
var _aim_lock := 0.0         # just fired: keep the arm up even while sprinting
var _breath := 0.0
var _air := 0.0              # smoothed vertical speed (arm lags behind jumps/falls)
var _lean := 0.0             # smoothed strafe / wall-run roll
var _crouch := 0.0
var _charge_blend := 0.0
# Wall plant (IK): set from a raycast in _physics_process.
var _wall_hit := false
var _wall_point := Vector3.ZERO   # world: where the palm goes
var _wall_surface := Vector3.ZERO # world: the hit point on the wall itself
var _reach_shift_world := Vector3.ZERO  # how far the arm was moved toward the wall last frame
var _contact_shadow: Decal
var _near_walls: Array = []  # [[point, normal], ...] walls near the arms (world), each physics frame
var _wall_n := Vector3.ZERO       # world: wall normal (out of the wall)
var _wall_side := 1               # 1 = right hand, -1 = left hand
var _wall_w := 0.0
var _drop_w := 0.0   # gun arm lowered and running (sprint, or left hand on a wall)
var _flat_fwd := Vector3.FORWARD
## Wall plant tuning: how far ahead of the shoulder the hand reaches, how high, palm gap.
## Line the hand up with the forearm (1 = remove all sideways wrist bend; the cast frame
## the arm is built from bends it ~27 degrees, which reads as the hand leaning right).
@export_range(0.0, 1.0) var wrist_straighten := 1.0
@export var wall_reach_ahead := 0.5
@export var wall_hand_height := 0.12
@export var wall_palm_gap := 0.045
## Elbow / forearm distance kept off the wall (about the sleeve's thickness).
@export var wall_arm_gap := 0.12
var _fidget_in := 5.0
var _lag := Vector2.ZERO      # wrist trailing behind the look direction
var _lag_vel := Vector2.ZERO
var _vy := 0.0
var _speed := 0.0
var _bones := {}


func _ready() -> void:
	if _rig == null:
		_build()


func _build() -> void:
	_rig = Node3D.new()
	_rig.name = "Rig"
	add_child(_rig)

	var model := CharacterModel.instantiate(MODEL)
	if model == null:
		push_error("Could not load assets/meshy/void_sentinel.glb - was it imported?")
		return
	model.name = "Arm"
	model.rotation.y = PI
	_rig.add_child(model)

	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.layers = LAYERS
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 4.0  # the posed arm is outside the rest-pose bounds
		mi.material_override = SentinelBody.glow_material(mi, glow_strength)

	var skeleton := model.get_node(SKELETON_PATH) as Skeleton3D
	var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	CharacterModel.add_clip_library(anim)
	_skel = skeleton
	# First-person arms as their own meshes (cut from the body mesh by bone weights):
	# the right arm is always drawn, the left one only when needed. No body parts to hide.
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin == null or mi.mesh == null:
			mi.visible = false
			continue
		var cut: Dictionary = ArmRig.arm_meshes(mi.mesh, mi.skin, skeleton)
		var left_mi := mi.duplicate() as MeshInstance3D
		mi.mesh = cut["Right"]
		left_mi.mesh = cut["Left"]
		left_mi.visible = false
		# The bare left sleeve is big in view (no gauntlet on it): less glow so the purple
		# wrap isn't washed out.
		left_mi.material_override = SentinelBody.glow_material(left_mi, left_glow_strength)
		mi.get_parent().add_child(left_mi)
		left_mi.skeleton = mi.skeleton
		left_mi.skin = mi.skin
		_left_meshes.append(left_mi)
	var arm_bones := {}
	for side in ["Right", "Left"]:
		arm_bones[side] = ["mixamorig_%sShoulder" % side, "mixamorig_%sArm" % side,
			"mixamorig_%sForeArm" % side, "mixamorig_%sHand" % side]
	_arm = ArmRig.new(skeleton, anim, POSE_ANIM, pose_time,
		[POSE_ANIM, RUN_ANIM, "Roll_Dodge", "Combat_Stance"], HAND_POSES, arm_bones)
	_ref_chest = _arm.ref_chest
	var shoulder_pos: Vector3 = _arm.hidden_pose.origin
	_pose_arm([[POSE_ANIM, pose_time, 1.0]])

	# Put the shoulder at the rig's origin (model is turned 180 degrees).
	model.position = -(Basis(Vector3.UP, PI) * shoulder_pos)

	var slots := SentinelBody.add_slots(skeleton, LAYERS)
	slot_markers.assign(slots["markers"])
	slot_balls.assign(slots["balls"])
	_gauntlet_light = slots["light"]
	ViewmodelRender.apply(self)  # arm, gauntlet and balls draw over the world (no wall clipping)
	_apply_rig(Vector3.ZERO, Vector3.ZERO)


## Pose an arm (see arm_rig.gd). `controls` comes from _bone_offsets().
func _pose_arm(layers: Array, controls := {}, left := false, swing := Vector3.ZERO,
		shift := Vector3.ZERO, ik := {}) -> void:
	_arm.pose("Left" if left else "Right", layers, controls.get("joints", {}), controls.get("hand", {}),
		swing, shift, ik)


func _hide_left() -> void:
	_show_left(false)


func _show_left(on: bool) -> void:
	for mi in _left_meshes:
		mi.visible = on


# ---------------------------------------------------------------------------------------
# ARM ANIMATIONS
# A pose is a Dictionary of controls (missing = 0):
#   curl    fingers into a fist (0 open, 1 fist, < 0 stretched back)
#   point   uncurls the index finger only (1 = pointing)
#   spread  fingers fan apart
#   thumb   > 0 tucked across the palm, < 0 splayed wide
#   wrist   bend at the wrist (+ curls down, - bends back so the palm faces forward)
#   wrist_side, elbow (+ bends), twist (forearm roll), arm (+ lowers), arm_side
# One-shot animations are lists of [time, pose]; the pose "base" means wherever the
# arm currently is (idle or sprinting), so they start and end smoothly.
# ---------------------------------------------------------------------------------------

const POSE_KEYS := ["curl", "point", "flat", "spread", "thumb", "wrist", "wrist_side", "elbow", "twist", "arm", "arm_side"]
## Resting: an open, charged hand, fingers splayed (so the clench on each shot reads).
const IDLE := {"curl": 0.05}
const SPRINT_HAND := {"curl": 0.95, "thumb": 0.8, "wrist": 8.0}

## Shot: the fist does the work. The open hand snaps shut into a hard fist as the ball
## launches off the forearm (the arm barely moves), holds a beat, then opens again.
const ANIM_FIRE := [
	[0.0, "base"],
	[0.03, {"curl": 1.0, "wrist": 6.0, "elbow": -4.0}],
	[0.1, {"curl": 1.0, "wrist": 3.0, "elbow": -2.0}],
	[0.26, "base"],
]
## Idle fidget every few seconds: roll the wrist, flex the fingers.
const ANIM_FIDGET := [
	[0.0, "base"],
	[0.3, {"curl": 0.55, "spread": 0.0, "thumb": 0.4, "wrist": 12.0, "twist": -14.0}],
	[0.6, {"curl": -0.05, "spread": 0.7, "thumb": -0.4, "wrist": -8.0, "twist": 6.0}],
	[1.0, "base"],
]
## Wall run: the hand on the wall side reaches out and plants flat against it.
## (the arm itself is placed by IK onto the real wall; this is just the hand shape)
const WALL_HAND := {"curl": 0.0, "flat": 1.0}

## Magnetize: draw back with a claw, then fling it out with everything spread.
const ANIM_THROW := [
	[0.0, "base"],
	[0.1, {"curl": 0.6, "spread": 0.5, "thumb": 0.3, "wrist": 35.0, "elbow": 45.0, "twist": -25.0, "arm_side": 8.0}],
	[0.17, {"curl": -0.25, "spread": 1.0, "thumb": -0.7, "wrist": -30.0, "elbow": -15.0, "twist": 10.0, "arm_side": -6.0}],
	[0.3, {"curl": -0.1, "spread": 0.8, "thumb": -0.5, "wrist": -20.0, "elbow": -6.0}],
	[0.5, "base"],
]
## Tether: point at the target, then grab the line and yank it.
const ANIM_TETHER := [
	[0.0, "base"],
	[0.05, {"curl": 1.0, "point": 1.0, "thumb": 0.5, "wrist": -8.0, "elbow": -14.0}],
	[0.12, {"curl": 1.0, "point": 1.0, "thumb": 0.5, "wrist": -8.0, "elbow": -14.0}],
	[0.2, {"curl": 1.1, "thumb": 0.9, "wrist": 22.0, "elbow": 38.0, "twist": -10.0}],
	[0.45, "base"],
]
## Lodestar release: a straight punch that bursts open into a spread palm.
const ANIM_PUNCH := [
	[0.0, "base"],
	[0.06, {"curl": 1.1, "thumb": 0.9, "wrist": -5.0, "elbow": -20.0, "arm": -6.0}],
	[0.13, {"curl": -0.3, "spread": 1.0, "thumb": -0.8, "wrist": -40.0, "elbow": -18.0, "arm": -6.0}],
	[0.32, {"curl": -0.1, "spread": 0.8, "thumb": -0.5, "wrist": -25.0, "elbow": -6.0}],
	[0.6, "base"],
]
## Landing: the arm dips with the impact.
const ANIM_LAND := [
	[0.0, "base"],
	[0.07, {"curl": 0.4, "spread": 0.2, "wrist": 15.0, "elbow": 22.0, "arm": 6.0}],
	[0.3, "base"],
]

var _anim: Array = []
var _anim_t := 0.0
var _anim_speed := 1.0
var _anim_from := {}  # the pose the arm was in when the animation started
var _last_pose := {}


func _play(anim: Array, speed := 1.0) -> void:
	_anim = anim
	_anim_t = 0.0
	_anim_from = _last_pose
	_anim_speed = speed
	_aim_lock = maxf(_aim_lock, anim[anim.size() - 1][0] / speed + 0.2)


static func _mix(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for key in POSE_KEYS:
		out[key] = lerpf(a.get(key, 0.0), b.get(key, 0.0), t)
	return out


## The pose the arm should have this frame.
func _current_pose(delta: float) -> Dictionary:
	# Base: relaxed aim, or sprinting (the run clip swings the arm; the hand makes a fist).
	var base := _mix(IDLE, SPRINT_HAND, _sprint_w)
	# Breathing: the fingers drift a little.
	base["curl"] += sin(_breath * 0.7) * 0.04 * (1.0 - _sprint_w)
	if _charging:
		# Charging the Lodestar: a claw gripping the energy that tightens into a fist,
		# drawn back, the fingers straining (tremble on the fingers, not the whole arm).
		var c := clampf(_charge * 1.2, 0.0, 1.0)
		var grip := _mix({"curl": 0.55, "spread": 0.7, "thumb": -0.2, "wrist": 25.0, "elbow": 22.0, "twist": -15.0, "arm_side": -10.0},
			{"curl": 1.05, "spread": 0.0, "thumb": 0.9, "wrist": 32.0, "elbow": 34.0, "twist": -25.0, "arm": -4.0, "arm_side": -18.0}, c)
		grip["curl"] += randf_range(-1.0, 1.0) * 0.05 * c
		grip["wrist"] += randf_range(-1.0, 1.0) * 2.5 * c
		_charge_blend = minf(_charge_blend + delta * 8.0, 1.0)
		base = _mix(base, grip, _charge_blend)
	else:
		_charge_blend = 0.0
	_last_pose = _eval_anim(base, delta)
	# Idle fidget now and then.
	if _anim.is_empty() and not _charging and _sprint_w < 0.05 and _speed < 1.0:
		_fidget_in -= delta
		if _fidget_in <= 0.0:
			_fidget_in = randf_range(5.0, 9.0)
			_play(ANIM_FIDGET)
			_aim_lock = 0.0
	else:
		_fidget_in = maxf(_fidget_in, 2.0)
	return _with_secondary(_last_pose, delta)


## Loose secondary motion on top of whatever the arm is doing: the wrist trails behind
## when you look around, the hand bobs with your steps, the fingers react to jumps.
func _with_secondary(pose: Dictionary, delta: float) -> Dictionary:
	var p := pose.duplicate()
	var target := Vector2(-_sway.x, _sway.y)
	var left := minf(delta, 0.1)
	while left > 0.0:
		var h := minf(left, 1.0 / 120.0)
		left -= h
		_lag_vel += ((target - _lag) * 90.0 - _lag_vel * 11.0) * h
		_lag += _lag_vel * h
	var walk := clampf(_speed / 7.0, 0.0, 1.0) * (1.0 - _sprint_w)
	p["wrist"] += _lag.y * 22.0 + sin(_bob) * 5.0 * walk
	p["wrist_side"] += _lag.x * 22.0 + cos(_bob * 0.5) * 3.0 * walk
	p["twist"] += _lag.x * 10.0
	p["curl"] += absf(_lag.x) * 0.12 + sin(_bob * 0.5 + 1.0) * 0.05 * walk
	# Rising: fingers splay; falling: they tense.
	p["spread"] += clampf(_vy / 8.0, 0.0, 1.0) * 0.4
	p["curl"] += clampf(-_vy / 14.0, 0.0, 1.0) * 0.25
	p["wrist"] += clampf(-_air * 2.0, -12.0, 12.0)
	return p


func _eval_anim(base: Dictionary, delta: float) -> Dictionary:
	if _anim.is_empty():
		return base
	_anim_t += delta * _anim_speed
	var last: float = _anim[_anim.size() - 1][0]
	if _anim_t >= last:
		_anim = []
		return base
	for i in range(1, _anim.size()):
		if _anim_t <= _anim[i][0]:
			var t0: float = _anim[i - 1][0]
			var t1: float = _anim[i][0]
			var p0: Dictionary = base if _anim[i - 1][1] is String else _anim[i - 1][1]
			if i == 1 and not _anim_from.is_empty():
				p0 = _anim_from  # start from wherever the hand was (rapid fire chains jabs)
			var p1: Dictionary = base if _anim[i][1] is String else _anim[i][1]
			var f := clampf((_anim_t - t0) / maxf(t1 - t0, 0.001), 0.0, 1.0)
			return _mix(p0, p1, f * f * (3.0 - 2.0 * f))  # smoothstep between keys
	return base


## Turn a pose into rig controls: joint rotations (degrees, each bone's own frame) for
## shoulder / elbow / wrist, and the hand pose (grip blends the authored open hand into
## the authored fist; point keeps the index finger out).
func _bone_offsets(pose: Dictionary, side := "Right") -> Dictionary:
	var p := _mix(pose, pose, 0.0)  # fill in missing controls with 0
	if not _bones.has(side):
		var map := {}
		for key in ["Arm", "ForeArm", "Hand"]:
			map[key] = _skel.find_bone("mixamorig_" + side + key)
		_bones[side] = map
	var b: Dictionary = _bones[side]
	var joints := {
		b["Hand"]: Vector3(p["wrist"], 0.0, p["wrist_side"]),
		b["ForeArm"]: Vector3(p["elbow"], p["twist"], 0.0),
		b["Arm"]: Vector3(p["arm"], 0.0, p["arm_side"]),
	}
	return {"joints": joints, "hand": {"grip": clampf(p["curl"], 0.0, 1.0), "point": p["point"],
		"flat": p["flat"], "straighten": wrist_straighten}}


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _rig == null or _skel == null:
		return
	var player := owner as CharacterBody3D
	var speed := 0.0
	var grounded := true
	var vy := 0.0
	var lateral := 0.0
	var crouching := false
	var on_wall := false
	if player:
		var flat := Vector3(player.velocity.x, 0.0, player.velocity.z)
		speed = flat.length()
		grounded = player.is_on_floor()
		vy = player.velocity.y
		lateral = flat.dot(player.global_transform.basis.x)
		crouching = player.get("crouching") or player.get("sliding")
		on_wall = player.get("on_wall")
	var k := clampf(delta * 10.0, 0.0, 1.0)
	_speed = speed
	_vy = vy
	var was_planted := _wall_w >= 0.5
	_wall_w = move_toward(_wall_w, 1.0 if _wall_hit else 0.0, delta * (9.0 if _wall_hit else 6.0))
	_update_wall_contact(not was_planted and _wall_w >= 0.5)

	# --- Clip blending -------------------------------------------------------------
	_aim_lock = maxf(_aim_lock - delta, 0.0)
	var sprinting := grounded and not crouching and speed > 8.0 and _aim_lock <= 0.0 and not _charging
	_sprint_w = move_toward(_sprint_w, 1.0 if sprinting else 0.0, delta * (5.0 if sprinting else 9.0))
	if grounded:
		_bob += delta * speed * 1.4
	# --- Camera-space layers -----------------------------------------------------------
	var bob_amount := clampf(speed / 11.0, 0.0, 1.0) * (0.02 if _sprint_w < 0.5 else 0.012)
	var bob := Vector3(sin(_bob) * bob_amount, -absf(cos(_bob)) * bob_amount * 1.4, 0.0)
	_breath += delta * 1.6
	var breath := Vector3(0.0, sin(_breath) * 0.004, cos(_breath * 0.5) * 0.003) * (1.0 - clampf(speed / 4.0, 0.0, 1.0))
	_air = lerpf(_air, 0.0 if grounded else clampf(vy, -14.0, 10.0), k * 0.6)
	var wall_lean := 0.0
	if on_wall and not grounded and player:
		var n: Vector3 = player.get("wall_normal")
		wall_lean = 1.0 if n.dot(player.global_transform.basis.x) < 0.0 else -1.0  # lean away from the wall
	_lean = lerpf(_lean, clampf(-lateral / 7.0, -1.0, 1.0) + wall_lean * 1.5, k * 0.7)
	_crouch = lerpf(_crouch, 1.0 if crouching else 0.0, k)
	_sway = _sway.lerp(Vector2.ZERO, clampf(delta * 8.0, 0.0, 1.0))
	# Springs: snappy, slightly bouncy. Small fixed steps so a slow frame can't blow them up.
	var left := minf(delta, 0.1)
	while left > 0.0:
		var h := minf(left, 1.0 / 120.0)
		left -= h
		_pos_vel += (-_pos * 180.0 - _pos_vel * 16.0) * h
		_pos += _pos_vel * h
		_rot_vel += (-_rot * 160.0 - _rot_vel * 15.0) * h
		_rot += _rot_vel * h
	var offset := bob + breath
	var rot := Vector3.ZERO
	offset.y += -_air * 0.006                     # lags behind: drops when you jump, rises as you fall
	rot.x += _air * 0.8
	rot.z += _lean * 6.0                          # roll into strafes / away from walls
	offset.x += _lean * 0.015
	offset += Vector3(-0.02, -0.03, 0.03) * _crouch  # tucked in while crouching / sliding
	rot.z += _crouch * 8.0
	if _charging:
		_update_charge_orbs(delta)
	_apply_rig(offset, rot)
	_pose_arms(delta, speed)  # after the rig moves, so IK targets line up this frame
	_crackle(delta)
	if _gauntlet_light:
		var lit := 0
		for b in slot_balls:
			if b.visible:
				lit += 1
		_gauntlet_light.light_energy = lerpf(_gauntlet_light.light_energy, 0.25 + 0.25 * lit + 1.5 * _charge, k)


func _pose_arms(delta: float, speed: float) -> void:
	# Sprinting: both arms run (the sprint clip), mostly below the view; they only swing
	# up into sight at the top of each stride.
	_run_t = fmod(_run_t + delta * clampf(speed / RUN_CLIP_SPEED, 0.8, 1.8), _arm.clip_length(RUN_ANIM))
	# Gun arm drops and runs while sprinting, and while the LEFT hand is on a wall
	# (wall-running is running) - unless you just fired or are charging.
	var left_wall := _wall_w if _wall_side == -1 else 0.0
	var drop_target := maxf(_sprint_w, left_wall if (_aim_lock <= 0.0 and not _charging) else 0.0)
	_drop_w = move_toward(_drop_w, drop_target, delta * (6.0 if drop_target > _drop_w else 10.0))
	var pose := _current_pose(delta)
	pose = _mix(pose, SPRINT_HAND, maxf(_drop_w - _sprint_w, 0.0))
	var right_ik := {}
	var left_ik := {}
	if _wall_w > 0.001:
		if _wall_side == 1:
			right_ik = _wall_ik("Right")
			pose = _mix(pose, WALL_HAND, _wall_w)
		else:
			left_ik = _wall_ik("Left")
	_pose_arm([[POSE_ANIM, pose_time, 1.0 - _drop_w], [RUN_ANIM, _run_t, _drop_w]],
		_bone_offsets(pose), false, Vector3.ZERO, Vector3.ZERO, right_ik)
	if _sprint_w > 0.03:
		_pose_arm([[RUN_ANIM, _run_t, 1.0]], _bone_offsets(SPRINT_HAND, "Left"), true)
		_show_left(true)
		_left_shown = true
	elif not left_ik.is_empty():
		# Wall on the left: the left hand comes up and plants on it (IK from a hanging arm).
		# The first-person shoulder sits near the camera, further from the wall than the arm
		# can reach, so (as first-person rigs do) the arm is moved toward the wall by
		# however much it falls short. Nobody sees the shoulder.
		_pose_arm([[POSE_ANIM, 0.0, 1.0]], _bone_offsets(WALL_HAND, "Left"), true,
			Vector3.ZERO, _wall_reach_shift("Left"), left_ik)
		_show_left(true)
		_left_shown = true
	elif _left_shown:
		_hide_left()
		_left_shown = false
		_reach_shift_world = Vector3.ZERO
	# Collision pass: no arm through a nearby wall (wall-run exits, sprinting along walls,
	# standing next to one). The planted hand is already placed off the wall by its IK.
	_arm.keep_off_planes("Right", _near_walls)
	if _left_shown:
		_arm.keep_off_planes("Left", _near_walls)


## Moves an arm toward the wall point by how far it falls short of reaching it
## (skeleton-space shift for ArmRig.pose; 0 when the wall is within reach).
func _wall_reach_shift(side: String) -> Vector3:
	var base: Vector3 = _arm.shoulder_world(side) - _reach_shift_world
	var reach: float = _arm.reach_world(side) * 0.9
	var to_wall := _wall_point - base
	var short := clampf(to_wall.length() - reach, 0.0, max_reach_shift)
	var want := to_wall.normalized() * short * _wall_w if to_wall.length() > 0.001 else Vector3.ZERO
	_reach_shift_world = want
	return _arm.to_skeleton(base + want) - _arm.to_skeleton(base)


## IK settings that put a hand flat on the wall found by the raycast.
func _wall_ik(side: String) -> Dictionary:
	var shoulder_w: Vector3 = _arm.shoulder_world(side)
	var reach: float = _arm.reach_world(side) * 0.97
	var target := _wall_point
	if target.distance_to(shoulder_w) > reach:
		target = shoulder_w + (target - shoulder_w).normalized() * reach
	var away := _wall_n
	var pole := shoulder_w + Vector3.DOWN * 0.45 - _flat_fwd * 0.25 + away * 0.3  # elbow down, back, off the wall
	var up := (Vector3.UP * 0.55 + _flat_fwd).normalized()  # fingers point ahead and a bit up (Mirror's Edge)
	return {
		"target": _arm.to_skeleton(target),
		"pole": _arm.to_skeleton(pole),
		"normal": _arm.dir_to_skeleton(_wall_n),
		"up": _arm.dir_to_skeleton(up),
		"weight": _wall_w,
		# no hand or finger joint closer than this to the wall (joints sit inside the glove)
		"plane": [_arm.to_skeleton(_wall_surface), _arm.dir_to_skeleton(_wall_n)],
		"clearance": wall_palm_gap / maxf(_skel.global_transform.basis.get_scale().x, 0.0001),
		"arm_clearance": wall_arm_gap / maxf(_skel.global_transform.basis.get_scale().x, 0.0001),
	}


## Contact cues for the planted hand. The arms draw over the world (viewmodel_render.gd),
## so the wall can't hide any part of the hand to show it touching. Instead, as games do:
## a soft contact shadow on the wall under the palm (a Decal), and a puff of dust as
## the hand slaps on.
func _update_wall_contact(just_planted: bool) -> void:
	if _contact_shadow == null:
		_contact_shadow = Decal.new()
		_contact_shadow.texture_albedo = _shadow_texture()
		_contact_shadow.size = Vector3(0.32, 0.12, 0.42)
		_contact_shadow.cull_mask = 1  # the world only, not the arms
		_contact_shadow.upper_fade = 0.2
		_contact_shadow.lower_fade = 0.2
		_contact_shadow.top_level = true
		add_child(_contact_shadow)
	var on := _wall_w > 0.01 and _wall_n != Vector3.ZERO
	_contact_shadow.visible = on
	if not on:
		return
	var hand: Vector3 = _arm.hand_world(_wall_side_name())
	var surface := hand - _wall_n * (hand - _wall_surface).dot(_wall_n)
	# Decal projects along its -Y: Y = out of the wall, Z = along the run.
	var y := _wall_n
	var z := (_flat_fwd - y * _flat_fwd.dot(y)).normalized()
	if z.length() < 0.5:
		z = y.cross(Vector3.UP).normalized()
	_contact_shadow.global_transform = Transform3D(Basis(y.cross(z), y, z).orthonormalized(), surface + y * 0.04)
	_contact_shadow.modulate = Color(1, 1, 1, 0.65 * _wall_w)
	if just_planted:
		Vfx.smoke(self, surface + y * 0.05, Color(0.8, 0.78, 0.75), 3, 0.18, 0.45, 0.5)


func _wall_side_name() -> String:
	return "Right" if _wall_side == 1 else "Left"


static var _shadow_tex: Texture2D
static func _shadow_texture() -> Texture2D:
	if _shadow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 1))
		g.set_color(1, Color(0, 0, 0, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 64
		t.height = 64
		_shadow_tex = t
	return _shadow_tex


## Walls near the arms (left, right, ahead-left, ahead-right), for the collision pass.
func _find_near_walls(player: CharacterBody3D) -> void:
	_near_walls.clear()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var b := cam.global_transform.basis
	var space := get_world_3d().direct_space_state
	var from := cam.global_position + Vector3.DOWN * 0.15
	for d in [b.x, -b.x, (b.x - b.z).normalized(), (-b.x - b.z).normalized(), -b.z]:
		var q := PhysicsRayQueryParameters3D.create(from, from + d * 1.1, 1, [player.get_rid()])
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			_near_walls.append([hit.position, hit.normal])


## Find the wall point for the hand (only while the player is on a wall).
func _physics_process(_delta: float) -> void:
	if Engine.is_editor_hint() or _arm == null:
		return
	var player := owner as CharacterBody3D
	if player:
		_find_near_walls(player)
	_wall_hit = false
	if player == null or not player.get("on_wall"):
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var wn: Vector3 = player.get("wall_normal")
	var right := cam.global_transform.basis.x
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return
	_flat_fwd = fwd.normalized()
	var side := 1 if wn.dot(right) < 0.0 else -1
	# From just ahead of that shoulder, straight at the wall.
	var start: Vector3 = cam.global_position + right * (0.22 * side) + Vector3.DOWN * 0.25 + _flat_fwd * wall_reach_ahead
	var query := PhysicsRayQueryParameters3D.create(start, start - wn * 1.4, 1, [player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	_wall_side = side
	_wall_n = hit.normal
	_wall_surface = hit.position
	_wall_point = (hit.position as Vector3) + _wall_n * wall_palm_gap + Vector3.UP * wall_hand_height
	_wall_hit = true


func _apply_rig(offset: Vector3, extra_rot: Vector3) -> void:
	_rig.position = shoulder + sprint_offset * _drop_w + offset + _pos + Vector3(-_sway.x * 0.03, _sway.y * 0.03, 0.0)
	_rig.rotation_degrees = tilt_degrees + sprint_tilt * _drop_w + _rot + extra_rot + Vector3(_sway.y * 3.0, -_sway.x * 3.0, 0.0)
	_rig.scale = Vector3.ONE * arm_scale


## Called by the player with mouse movement, so the hand lags a little behind the view.
func add_look_sway(relative: Vector2) -> void:
	_sway = (_sway + relative * 0.0015).limit_length(1.0)


func _impulse(pos_vel: Vector3, rot_vel: Vector3) -> void:
	_pos_vel += pos_vel
	_rot_vel += rot_vel


## Firing a ball: recoil back and up.
func kick() -> void:
	_play(ANIM_FIRE)
	_impulse(Vector3(0.0, 0.05, -0.5), Vector3(-5.0, 0.0, 2.0))  # just a small jolt


## Magnetize: a throwing push forward and across.
func throw_motion() -> void:
	_play(ANIM_THROW)
	_impulse(Vector3(-0.2, 0.2, -0.8), Vector3(-10.0, 8.0, -8.0))


## Tether: snap the hand forward as the line fires, then the spring yanks it back.
func yank() -> void:
	_play(ANIM_TETHER)
	_impulse(Vector3(0.0, 0.1, -0.8), Vector3(-8.0, 0.0, 0.0))


## Landing from a fall: the hand dips with the impact.
func land(fall_speed: float) -> void:
	if _anim.is_empty():
		_play(ANIM_LAND, clampf(14.0 / maxf(fall_speed, 1.0), 0.8, 1.6))
	_impulse(Vector3(0.0, -minf(fall_speed * 0.03, 0.6), 0.0), Vector3(-minf(fall_speed * 0.8, 12.0), 0.0, 0.0))


## Lodestar charging: balls leave their sockets and orbit the fist, crackling.
func begin_charge() -> void:
	_charging = true
	_charge = 0.0
	for o in _charge_orbs:
		o.queue_free()
	_charge_orbs.clear()
	var mesh := SphereMesh.new()
	mesh.radius = 0.016
	mesh.height = 0.032
	for i in 3:  # the Lodestar gathers its own energy (it doesn't use your balls)
		var orb := MeshInstance3D.new()
		orb.mesh = mesh
		orb.material_override = Vfx.energy_mat(PURPLE, 3.0, 1.6)
		orb.layers = LAYERS
		orb.top_level = true
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(orb)
		ViewmodelRender.apply(orb)
		orb.global_position = _hand_point()
		_charge_orbs.append(orb)


func set_charge(amount: float) -> void:
	_charge = amount


## Charge cancelled (no balls, etc.).
func end_charge() -> void:
	_charging = false
	_charge = 0.0
	for o in _charge_orbs:
		o.queue_free()
	_charge_orbs.clear()


## Lodestar released: a heavy forward punch.
func release_punch() -> void:
	_charging = false
	_charge = 0.0
	for o in _charge_orbs:
		o.queue_free()
	_charge_orbs.clear()
	_play(ANIM_PUNCH)
	_impulse(Vector3(0.0, 0.2, -1.6), Vector3(-15.0, 0.0, 4.0))


func _hand_point() -> Vector3:
	if slot_markers.size() >= 2:
		return slot_markers[slot_markers.size() - 1].global_position
	return global_position


func _update_charge_orbs(delta: float) -> void:
	_orbit += delta * (6.0 + 14.0 * _charge)
	var center := _hand_point()
	var radius := lerpf(0.13, 0.05, _charge)
	var cam := get_viewport().get_camera_3d()
	var right := cam.global_transform.basis.x if cam else Vector3.RIGHT
	var up := cam.global_transform.basis.y if cam else Vector3.UP
	for i in _charge_orbs.size():
		var a := _orbit + i * TAU / maxf(_charge_orbs.size(), 1.0)
		var target := center + (right * cos(a) + up * sin(a)) * radius
		_charge_orbs[i].global_position = _charge_orbs[i].global_position.lerp(target, clampf(delta * 18.0, 0.0, 1.0))
		_charge_orbs[i].scale = Vector3.ONE * (1.0 + _charge * 0.4)


## Little electric arcs: between loaded sockets now and then, and constantly while charging.
func _crackle(delta: float) -> void:
	_arc_timer -= delta
	if _arc_timer > 0.0:
		return
	if _charging and _charge_orbs.size() >= 1:
		_arc_timer = randf_range(0.04, 0.12) / (0.5 + _charge)
		var a := _charge_orbs[randi() % _charge_orbs.size()].global_position
		var b := _hand_point() if _charge_orbs.size() < 2 else _charge_orbs[randi() % _charge_orbs.size()].global_position
		Vfx.arc(self, a, b, PURPLE, 0.08, 0.004 + 0.004 * _charge, 0.5, LAYERS)
		return
	_arc_timer = randf_range(1.0, 2.8)
	var lit: Array[Vector3] = []
	for ball in slot_balls:
		if ball.visible:
			lit.append(ball.global_position)
	if lit.size() >= 2:
		var i := randi() % lit.size()
		var j := (i + 1 + randi() % (lit.size() - 1)) % lit.size()
		Vfx.arc(self, lit[i], lit[j], PURPLE, 0.1, 0.003, 0.6, LAYERS)


func set_slot_loaded(slot: int, is_loaded: bool) -> void:
	SentinelBody.set_ball_loaded(slot_balls, slot, is_loaded)


func get_slot_position(slot: int) -> Vector3:
	if slot >= slot_markers.size() and slot_markers.size() > 0:
		# Extra slots (Barrage) sit just past the last sphere.
		var last := slot_markers[slot_markers.size() - 1]
		return last.global_position + last.global_transform.basis.y * 0.07 * (slot - slot_markers.size() + 1)
	if slot < 0 or slot >= slot_markers.size():
		return global_transform * Vector3(0.25, -0.25, -0.4)
	return slot_markers[slot].global_position
