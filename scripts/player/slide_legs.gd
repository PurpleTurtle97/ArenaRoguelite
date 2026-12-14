extends Node3D
const CharacterModel = preload("res://scripts/core/character_model.gd")
const ViewmodelRender = preload("res://scripts/core/viewmodel_render.gd")
## Slide: first-person legs, sound and dust. Child of the Player (added in code).
##
## What first-person games do for a slide (Titanfall's knee slide, Apex, Mirror's Edge):
##  - Body awareness: your legs come into view. Like most games, they are a separate
##    legs-only mesh drawn only for the first-person camera, not the full body.
##    Here: cut from the character model by bone weights (thighs down), playing the
##    library's slide clips (ual/Slide_Start, then ual/Slide): lead leg stretched out,
##    the other knee up and out to the side - the Apex / Titanfall / CoD slide.
##  - Attached: the hips sit just under and behind the camera, where the body really is,
##    so the thighs run up out of the bottom of the screen (no floating shins). The legs
##    are tipped each frame so the lead foot skims the floor but stays in the lower part
##    of the view (lead_view_degrees), the usual first-person cheat.
##  - Sound: a one-shot impact as you drop into it, a friction loop whose volume and pitch
##    follow your speed every frame, and a scuff when you come up.
##  - Feel: a little camera roll (player.gd), dust kicked up at the heel.

const MODEL := preload("res://assets/meshy/void_sentinel.glb")
const SentinelBody = preload("res://scripts/player/sentinel_body.gd")
const ArmRig = preload("res://scripts/player/arm_rig.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const SKELETON_PATH := "SmartRigArmature/Skeleton3D"
const LAYERS := preload("res://scripts/core/layers.gd").VIS_VIEWMODEL
const START_SOUND := preload("res://assets/sounds/slide_start.wav")
const LOOP_SOUND := preload("res://assets/sounds/slide_loop.wav")
const END_SOUND := preload("res://assets/sounds/slide_end.wav")
const START_CLIP := "ual/Slide_Start"
const SLIDE_CLIP := "ual/Slide"
## Seconds of Slide_Start to skip (the standing part; we're already dropping).
const START_SKIP := 0.25
## Thighs down (no pelvis / torso: "way too much body" otherwise). The cut at the top of
## the thighs sits behind and below the camera.
const LEG_BONES := ["mixamorig_RightUpLeg", "mixamorig_RightLeg", "mixamorig_RightFoot", "mixamorig_RightToe",
	"mixamorig_LeftUpLeg", "mixamorig_LeftLeg", "mixamorig_LeftFoot", "mixamorig_LeftToe"]
const LEAD_FOOT := "mixamorig_RightFoot"

## Where the hips sit, from the camera (body frame: x right, y up, z back): under you and
## a little behind, like the real body.
@export var hips_offset := Vector3(-0.05, -0.62, 0.12)
@export var foot_lift := 0.08       # ankle height above the floor (lowest it goes)
## The lead foot is kept in the lower part of the view: at most this many degrees below
## eye level (shooters lift the slide leg into view; from the camera's height a foot flat
## on the floor would be below the screen).
@export var lead_view_degrees := 30.0
## Limits (degrees) for tipping the legs so the lead foot finds the floor.
@export var tilt_min := -10.0
@export var tilt_max := 45.0
@export var loop_volume_db := -8.0
## Purple glow on the legs (lower than the body's 0.45: up close it washes the wraps out).
@export var glow_strength := 0.02

var _player: CharacterBody3D
var _model: Node3D
var _skel: Skeleton3D
var _anim: AnimationPlayer
var _hips := -1
var _lead := -1
var _tilt := 0.35            # radians the legs are tipped down (feet to the floor)
var _meshes: Array[MeshInstance3D] = []
var _w := 0.0               # 0 hidden .. 1 fully out
var _was_sliding := false
var _loop: AudioStreamPlayer
var _dust_t := 0.0
var _jitter := 0.0
# Looseness: springs so the legs aren't a rigid pose.
var _ext := 0.0          # kick-out extension (overshoots a little, then settles)
var _ext_vel := 0.0
var _swing := 0.0        # sideways swing from turning / drifting (inertia)
var _swing_vel := 0.0
var _prev_yaw := 0.0


func _ready() -> void:
	_player = get_parent() as CharacterBody3D
	_model = CharacterModel.instantiate(MODEL)
	_model.name = "Legs"
	add_child(_model)
	_model.top_level = true
	_skel = _model.get_node(SKELETON_PATH) as Skeleton3D
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for node in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin == null or mi.mesh == null:
			mi.visible = false
			continue
		var mat := SentinelBody.glow_material(mi, glow_strength)
		# Low threshold: keep a bit of the lower thigh so the cut edge sits out of view.
		mi.mesh = ArmRig.cut_meshes(mi.mesh, mi.skin, _skel, {"legs": LEG_BONES}, 0.5)["legs"]
		if mat is BaseMaterial3D:
			mat = (mat as BaseMaterial3D).duplicate()
			(mat as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED  # the cut at the waist
		mi.material_override = mat
		mi.layers = LAYERS
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 4.0
		_meshes.append(mi)
	ViewmodelRender.apply(_model)
	CharacterModel.add_clip_library(_anim)
	_hips = _skel.find_bone("mixamorig_Hips")
	_lead = _skel.find_bone(LEAD_FOOT)
	_loop = AudioStreamPlayer.new()
	var stream := LOOP_SOUND.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = stream.data.size() / 2  # 16-bit mono
	_loop.stream = stream
	_loop.volume_db = -60.0
	add_child(_loop)
	_set_visible(false)


func _set_visible(on: bool) -> void:
	for mi in _meshes:
		mi.visible = on


func _process(delta: float) -> void:
	if _player == null or _anim == null:
		return
	var sliding: bool = _player.get("sliding")
	var first_person: bool = not _player.get("third_person")
	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	# Sound: impact in, friction loop following speed, scuff out.
	if sliding and not _was_sliding:
		_anim.play(START_CLIP)
		_anim.seek(START_SKIP, true)
		_anim.queue(SLIDE_CLIP)
		Sfx.play_3d(_player, START_SOUND, _player.global_position, -4.0)
		_loop.volume_db = loop_volume_db - 4.0  # in straight away, under the impact
		_loop.play()
	elif _was_sliding and not sliding:
		Sfx.play_3d(_player, END_SOUND, _player.global_position, -9.0)
	_was_sliding = sliding
	if _loop.playing:
		var target_db := loop_volume_db + linear_to_db(clampf(speed / 14.0, 0.05, 1.0)) if sliding else -60.0
		_loop.volume_db = move_toward(_loop.volume_db, target_db, delta * (120.0 if sliding else 90.0))
		_loop.pitch_scale = lerpf(0.75, 1.25, clampf(speed / 16.0, 0.0, 1.0))
		if not sliding and _loop.volume_db <= -59.0:
			_loop.stop()
	# Legs: kick out fast, tuck away a bit slower.
	_w = move_toward(_w, 1.0 if (sliding and first_person) else 0.0, delta * (9.0 if sliding else 6.0))
	_set_visible(_w > 0.01)
	if _w <= 0.01:
		if _anim.is_playing():
			_anim.stop()
		return
	_springs(delta, sliding and first_person)
	_place_and_pose(delta)
	if sliding:
		_dust(delta, speed)


func _springs(delta: float, out: bool) -> void:
	var yaw := _player.global_rotation.y
	var yaw_rate := wrapf(yaw - _prev_yaw, -PI, PI) / maxf(delta, 0.0001)
	_prev_yaw = yaw
	var basis := Basis(Vector3.UP, yaw)
	var drift := Vector3(_player.velocity.x, 0.0, _player.velocity.z).dot(basis.x)
	# Turning swings the legs the other way (they lag); drifting sideways leans them with it.
	var swing_target := clampf(-yaw_rate * 0.06 + drift * 0.02, -0.35, 0.35)
	var left := minf(delta, 0.1)
	while left > 0.0:
		var h := minf(left, 1.0 / 120.0)
		left -= h
		_ext_vel += ((1.0 if out else 0.0) - _ext) * 260.0 * h - _ext_vel * 15.0 * h
		_ext += _ext_vel * h
		_swing_vel += (swing_target - _swing) * 90.0 * h - _swing_vel * 10.0 * h
		_swing += _swing_vel * h


func _place_and_pose(delta: float) -> void:
	var cam: Camera3D = _player.get("camera")  # the player's own eyes, whatever camera is current
	if cam == null:
		return
	var yaw := Basis(Vector3.UP, _player.global_rotation.y)
	_jitter += delta
	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	var rough := clampf(speed / 14.0, 0.0, 1.0)
	# The floor buzzing through the legs, and a lag when turning (springs, _springs()).
	var buzz := sin(_jitter * 41.0) * 0.006 + sin(_jitter * 17.0) * 0.004
	# The model faces +Z; the player faces -Z. Tip the legs down by _tilt, swing with turns.
	var basis := yaw * Basis(Vector3.UP, PI - _swing * 0.6) * Basis(Vector3.RIGHT, _tilt)
	var hips_model: Vector3 = _skel.get_bone_global_pose(_hips).origin
	var anchor := cam.global_position + yaw * hips_offset + Vector3.UP * buzz * rough
	# Not out yet: the legs come up from under you as they kick out.
	anchor += Vector3.DOWN * 0.35 * (1.0 - clampf(_ext, 0.0, 1.0))
	_model.global_transform = Transform3D(basis, anchor - basis * hips_model)
	# Lead foot onto the floor: tip the legs by the angle between where it is and where
	# the floor is (seen from the hips), a little each frame.
	var foot := _model.global_transform * _skel.get_bone_global_pose(_lead).origin
	var floor_y := _floor_y(foot)
	var reach := Vector2(foot.x - anchor.x, foot.z - anchor.z).length()
	var from_eye := Vector2(foot.x - cam.global_position.x, foot.z - cam.global_position.z).length()
	var want_y := maxf(floor_y + foot_lift, cam.global_position.y - tan(deg_to_rad(lead_view_degrees)) * from_eye)
	if reach > 0.15:
		var err := foot.y - want_y
		_tilt = clampf(_tilt + atan2(err, reach) * minf(delta * 12.0, 1.0),
			deg_to_rad(tilt_min), deg_to_rad(tilt_max))


func _floor_y(from: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.2, from + Vector3.DOWN * 2.5, 1, [_player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return (hit.position as Vector3).y if not hit.is_empty() else _player.global_position.y


func _dust(delta: float, speed: float) -> void:
	_dust_t -= delta
	if _dust_t > 0.0 or speed < 3.0:
		return
	_dust_t = 0.07
	var yaw := Basis(Vector3.UP, _player.global_rotation.y)
	var heel := _player.global_position + yaw * Vector3(0.12, 0.05, -0.7)
	Vfx.smoke(_player, heel, Color(0.75, 0.73, 0.7), 2, 0.25, 0.6, 0.8)
	if randf() < 0.4:
		Vfx.sparks(_player, heel, Color(0.9, 0.85, 0.75), 3, 2.5, 0.025, 0.25, Vector3.UP)
