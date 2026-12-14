extends SceneTree
## Bakes the Quaternius Universal Animation Library clips (UE-mannequin skeleton) onto
## the player model's skeleton (Mixamo names, assets/meshy/void_sentinel.glb) and saves
## them as one AnimationLibrary: res://assets/animations/ual_sentinel.res.
## Game code plays them as "ual/<clip>" (e.g. "ual/Sprint", "ual/Slide").
##
## Method (standard rotation retargeting, as in Godot's / Blender's retargeters):
##  - Both skeletons are compared in a shared world frame (same facing, +Y up).
##  - Per mapped bone, the WORLD rotation change of the source bone away from its rest
##    pose is applied to the target bone. First the target bone is aligned so it points
##    the same way as the source bone at rest (A-pose vs T-pose differences).
##  - The hips move with the pelvis, scaled by the ratio of hip heights.
##  - Target bones without a source (none at the moment) keep their rest pose.
##
## Run (re-bake after changing anything here):
##   godot --headless --path . --script res://tools/bake_ual.gd

const CharacterModel = preload("res://scripts/core/character_model.gd")
const TARGET := "res://assets/meshy/void_sentinel.glb"
const TARGET_SKELETON := "SmartRigArmature/Skeleton3D"
const SOURCES := ["res://assets/animations/ual/UAL1_Standard.glb", "res://assets/animations/ual/UAL2_Standard.glb"]
const OUT := "res://assets/animations/ual_sentinel.res"
const FPS := 30.0
const SKIP := ["A_TPose"]

## source bone -> target bone
const MAP := {
	"pelvis": "mixamorig_Hips", "spine_01": "mixamorig_Spine", "spine_02": "mixamorig_Spine1",
	"spine_03": "mixamorig_Spine2", "neck_01": "mixamorig_Neck", "Head": "mixamorig_Head",
	"clavicle_l": "mixamorig_LeftShoulder", "upperarm_l": "mixamorig_LeftArm",
	"lowerarm_l": "mixamorig_LeftForeArm", "hand_l": "mixamorig_LeftHand",
	"clavicle_r": "mixamorig_RightShoulder", "upperarm_r": "mixamorig_RightArm",
	"lowerarm_r": "mixamorig_RightForeArm", "hand_r": "mixamorig_RightHand",
	"thigh_l": "mixamorig_LeftUpLeg", "calf_l": "mixamorig_LeftLeg", "foot_l": "mixamorig_LeftFoot",
	"ball_l": "mixamorig_LeftToeBase",
	"thigh_r": "mixamorig_RightUpLeg", "calf_r": "mixamorig_RightLeg", "foot_r": "mixamorig_RightFoot",
	"ball_r": "mixamorig_RightToeBase",
}
const FINGERS := {"thumb": "Thumb", "index": "Index", "middle": "Middle", "ring": "Ring", "pinky": "Pinky"}
## Which child gives a bone's direction (when it has several, or none in the map).
const DIR_CHILD := {
	"pelvis": "spine_01", "spine_03": "neck_01", "hand_l": "middle_01_l", "hand_r": "middle_01_r",
	"foot_l": "ball_l", "foot_r": "ball_r", "ball_l": "ball_leaf_l", "ball_r": "ball_leaf_r",
	"clavicle_l": "upperarm_l", "clavicle_r": "upperarm_r", "neck_01": "Head",
}
const TARGET_DIR_CHILD := {
	"mixamorig_Hips": "mixamorig_Spine", "mixamorig_Spine2": "mixamorig_Neck",
	"mixamorig_LeftHand": "mixamorig_LeftHandMiddle1", "mixamorig_RightHand": "mixamorig_RightHandMiddle1",
}


func _initialize() -> void:
	var map := MAP.duplicate()
	for side in [["l", "Left"], ["r", "Right"]]:
		for f in FINGERS:
			for k in 3:
				map["%s_0%d_%s" % [f, k + 1, side[0]]] = "mixamorig_%sHand%s%d" % [side[1], FINGERS[f], k + 1]
	var tgt_root := CharacterModel.instantiate(load(TARGET))
	var tsk := tgt_root.get_node(TARGET_SKELETON) as Skeleton3D
	var tap := tgt_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var tgt_anim := tap.get_animation(tap.get_animation_list()[0])
	var prefix := String(tgt_anim.track_get_path(0)).split(":")[0]
	var tw := _world_of(tsk, tgt_root)
	var lib := AnimationLibrary.new()
	var count := 0
	for path in SOURCES:
		var src_root := (load(path) as PackedScene).instantiate()
		var ssk: Skeleton3D = null
		for s in src_root.find_children("*", "Skeleton3D", true, false):
			ssk = s
		var sap := src_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var ctx := _context(ssk, _world_of(ssk, src_root), tsk, tw, map)
		for clip in sap.get_animation_list():
			if clip in SKIP:
				continue
			var a := sap.get_animation(clip)
			lib.add_animation(clip, _bake(a, ssk, tsk, ctx, prefix))
			count += 1
		src_root.free()
	var err := ResourceSaver.save(lib, OUT, ResourceSaver.FLAG_COMPRESS)
	print("Baked %d clips into %s (error %d)" % [count, OUT, err])
	print("Clips: ", lib.get_animation_list())
	tgt_root.free()
	quit()


## Transform from skeleton space to the model's root space.
func _world_of(sk: Skeleton3D, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = sk
	while n != root and n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


func _dir(sk: Skeleton3D, world: Transform3D, globals: Array, b: int, child_name: String) -> Vector3:
	var c := sk.find_bone(child_name) if child_name != "" else -1
	if c < 0:
		for i in sk.get_bone_count():
			if sk.get_bone_parent(i) == b:
				c = i
				break
	if c < 0:
		return Vector3.ZERO
	var d: Vector3 = world.basis * ((globals[c] as Transform3D).origin - (globals[b] as Transform3D).origin)
	return d.normalized() if d.length() > 1e-6 else Vector3.ZERO


func _rest_globals(sk: Skeleton3D) -> Array:
	var out := []
	for b in sk.get_bone_count():
		out.append(sk.get_bone_global_rest(b))
	return out


func _context(ssk: Skeleton3D, sw: Transform3D, tsk: Skeleton3D, tw: Transform3D, map: Dictionary) -> Dictionary:
	var srest := _rest_globals(ssk)
	var trest := _rest_globals(tsk)
	var sw_rot := sw.basis.orthonormalized().get_rotation_quaternion()
	var tw_rot := tw.basis.orthonormalized().get_rotation_quaternion()
	var pairs := []  # [src bone, tgt bone, align R, src rest world rot, tgt rest world rot]
	for s_name in map:
		var sb := ssk.find_bone(s_name)
		var tb := tsk.find_bone(map[s_name])
		if sb < 0 or tb < 0:
			push_warning("bake: missing %s -> %s" % [s_name, map[s_name]])
			continue
		var ds := _dir(ssk, sw, srest, sb, DIR_CHILD.get(s_name, ""))
		var dt := _dir(tsk, tw, trest, tb, TARGET_DIR_CHILD.get(map[s_name], ""))
		var align := Quaternion.IDENTITY
		if ds != Vector3.ZERO and dt != Vector3.ZERO and ds.dot(dt) < 0.99999:
			align = Quaternion(dt, ds)
		var qs := sw_rot * (srest[sb] as Transform3D).basis.orthonormalized().get_rotation_quaternion()
		var qt := tw_rot * (trest[tb] as Transform3D).basis.orthonormalized().get_rotation_quaternion()
		pairs.append([sb, tb, align, qs, qt])
	var s_hip := ssk.find_bone("pelvis")
	var t_hip := tsk.find_bone("mixamorig_Hips")
	var s_h: float = (sw * (srest[s_hip] as Transform3D).origin).y
	var t_h: float = (tw * (trest[t_hip] as Transform3D).origin).y
	return {"pairs": pairs, "sw": sw, "tw": tw, "sw_rot": sw_rot, "tw_rot": tw_rot,
		"srest": srest, "trest": trest, "s_hip": s_hip, "t_hip": t_hip, "scale": t_h / s_h}


## Local pose of every source bone at time t (rest where the clip has no track).
func _source_globals(a: Animation, sk: Skeleton3D, tracks: Dictionary, t: float) -> Array:
	var out := []
	out.resize(sk.get_bone_count())
	for b in sk.get_bone_count():
		var rest := sk.get_bone_rest(b)
		var pos := rest.origin
		var rot := rest.basis.get_rotation_quaternion()
		var scl := rest.basis.get_scale()
		var tr: Dictionary = tracks.get(b, {})
		if tr.has("pos"):
			pos = a.position_track_interpolate(tr["pos"], t)
		if tr.has("rot"):
			rot = a.rotation_track_interpolate(tr["rot"], t)
		if tr.has("scl"):
			scl = a.scale_track_interpolate(tr["scl"], t)
		var local := Transform3D(Basis(rot).scaled(scl), pos)
		var p := sk.get_bone_parent(b)
		out[b] = (out[p] as Transform3D) * local if p >= 0 else local
	return out


func _bake(a: Animation, ssk: Skeleton3D, tsk: Skeleton3D, ctx: Dictionary, prefix: String) -> Animation:
	var tracks := {}
	for i in a.get_track_count():
		var b := ssk.find_bone(String(a.track_get_path(i).get_concatenated_subnames()))
		if b < 0:
			continue
		var d: Dictionary = tracks.get(b, {})
		match a.track_get_type(i):
			Animation.TYPE_POSITION_3D:
				d["pos"] = i
			Animation.TYPE_ROTATION_3D:
				d["rot"] = i
			Animation.TYPE_SCALE_3D:
				d["scl"] = i
		tracks[b] = d
	var out := Animation.new()
	out.length = a.length
	out.loop_mode = a.loop_mode
	out.step = 1.0 / FPS
	var tcount := tsk.get_bone_count()
	var rot_track := {}
	for tb in tcount:
		var ti := out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(ti, NodePath("%s:%s" % [prefix, tsk.get_bone_name(tb)]))
		rot_track[tb] = ti
	var hip_track := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(hip_track, NodePath("%s:%s" % [prefix, tsk.get_bone_name(ctx["t_hip"])]))
	var target_world := {}  # tgt bone -> wanted world rotation
	var frames := maxi(1, ceili(a.length * FPS))
	var tw_inv: Quaternion = (ctx["tw_rot"] as Quaternion).inverse()
	for f in frames + 1:
		var t := minf(f / FPS, a.length)
		var sg := _source_globals(a, ssk, tracks, t)
		target_world.clear()
		for pair in ctx["pairs"]:
			var qs_now: Quaternion = ctx["sw_rot"] * (sg[pair[0]] as Transform3D).basis.orthonormalized().get_rotation_quaternion()
			var delta: Quaternion = qs_now * (pair[3] as Quaternion).inverse()
			target_world[pair[1]] = (delta * pair[2] * pair[4]).normalized()
		# Target globals (skeleton space), parents first, then local rotations.
		var tg := []
		tg.resize(tcount)
		for tb in tcount:
			var rest := tsk.get_bone_rest(tb)
			var p := tsk.get_bone_parent(tb)
			var parent_rot := (tg[p] as Quaternion) if p >= 0 else Quaternion.IDENTITY
			var local_rot := rest.basis.get_rotation_quaternion()
			if target_world.has(tb):
				var want_skel: Quaternion = tw_inv * target_world[tb]
				local_rot = (parent_rot.inverse() * want_skel).normalized()
			tg[tb] = (parent_rot * local_rot).normalized()
			out.rotation_track_insert_key(rot_track[tb], t, local_rot)
		# Hips: follow the pelvis, scaled to the target's size.
		var s_now: Vector3 = ctx["sw"] * (sg[ctx["s_hip"]] as Transform3D).origin
		var s_rest: Vector3 = ctx["sw"] * (ctx["srest"][ctx["s_hip"]] as Transform3D).origin
		var t_rest: Vector3 = ctx["tw"] * (ctx["trest"][ctx["t_hip"]] as Transform3D).origin
		var t_world: Vector3 = t_rest + (s_now - s_rest) * ctx["scale"]
		var t_skel: Vector3 = (ctx["tw"] as Transform3D).affine_inverse() * t_world
		var hp := tsk.get_bone_parent(ctx["t_hip"])
		if hp >= 0:
			t_skel = (ctx["trest"][hp] as Transform3D).affine_inverse() * t_skel
		out.position_track_insert_key(hip_track, t, t_skel)
	return out
