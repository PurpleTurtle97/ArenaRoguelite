extends RefCounted
## Limb rig: poses arms (and legs) of a Mixamo-style skeleton for a first-person view.
## A limb is a root bone and an upper / middle / end joint chain: arms by default
## (shoulder: arm, forearm, hand), legs with LEG_LIMBS (thigh, shin, foot).
## The standard building blocks, so behaviour code only says WHAT the arm should do:
##
##  - Base pose from animation clips, sampled per bone and blended by weight, taken
##    relative to the chest (the body's own motion in a clip doesn't move the arm).
##  - Hand poses blended per finger between authored snapshots ("open" and "fist"),
##    the way VR hand systems do it (SteamVR skeleton poser, UltimateXR...): no guessing
##    which axis a finger joint bends around. Snapshots are frames of the model's clips.
##  - Joint offsets for shoulder / elbow / wrist (degrees, in each bone's own frame).
##  - Two-bone IK (analytic, law of cosines, pole vector for the elbow) with palm
##    orientation, to put the hand exactly on a surface (wall plant).
##
## Everything is in skeleton space; convert world points with to_skeleton().

const SIDES := ["Right", "Left"]
## Default limbs: the two arms. Keys are the names used in pose() etc.
const ARM_LIMBS := {
	"Right": {"root": "mixamorig_RightShoulder", "upper": "mixamorig_RightArm", "mid": "mixamorig_RightForeArm", "end": "mixamorig_RightHand"},
	"Left": {"root": "mixamorig_LeftShoulder", "upper": "mixamorig_LeftArm", "mid": "mixamorig_LeftForeArm", "end": "mixamorig_LeftHand"},
}
const LEG_LIMBS := {
	"RightLeg": {"root": "mixamorig_RightUpLeg", "upper": "mixamorig_RightUpLeg", "mid": "mixamorig_RightLeg", "end": "mixamorig_RightFoot"},
	"LeftLeg": {"root": "mixamorig_LeftUpLeg", "upper": "mixamorig_LeftUpLeg", "mid": "mixamorig_LeftLeg", "end": "mixamorig_LeftFoot"},
}

var skel: Skeleton3D
var ref_chest: Transform3D
var hidden_pose: Transform3D
var _clips := {}         # clip name -> {"anim", "tracks": {bone: [pos, rot, scale]}}
var _chain := {}         # side -> bones from the shoulder down, parents first
var _shown := {}         # side -> {bone: true} for bones that are drawn
var _joint := {}         # side -> {"arm", "fore", "hand"} bone ids
var _fingers := {}       # side -> {bone: finger name ("Index", ... "Thumb")}
var _hand_pose := {}     # side -> {pose name: {bone: Quaternion}}
var _palm := {}          # side -> {"finger_dir": Vector3, "palm_normal": Vector3} in hand-local space
var last_globals := {}   # side -> {bone: Transform3D} posed last frame (skeleton space)
var _ref := {}           # limb -> base-frame global pose of the limb root's parent (chest, hips)


func _init(skeleton: Skeleton3D, anim: AnimationPlayer, base_clip: String, base_time: float,
		clips: Array, hand_poses: Dictionary, visible_prefix := {}, limbs: Dictionary = ARM_LIMBS) -> void:
	skel = skeleton
	for clip in clips:
		_clips[clip] = _index_clip(anim.get_animation(clip))
	anim.play(base_clip)
	anim.seek(base_time, true)
	anim.advance(0.0)
	skel.force_update_all_bone_transforms()
	ref_chest = skel.get_bone_global_pose_no_override(skel.find_bone("mixamorig_Spine2"))
	var right_arm := skel.find_bone("mixamorig_RightArm")
	hidden_pose = Transform3D(Basis().scaled(Vector3.ONE * 0.001), skel.get_bone_global_pose_no_override(right_arm).origin)
	for side in limbs:
		var def: Dictionary = limbs[side]
		var shoulder := skel.find_bone(def["root"])
		_ref[side] = skel.get_bone_global_pose_no_override(skel.get_bone_parent(shoulder))
		var end_name: String = def["end"]
		var chain: Array[int] = []
		var shown := {}
		var fingers := {}
		for b in skel.get_bone_count():
			var p := b
			while p >= 0 and p != shoulder:
				p = skel.get_bone_parent(p)
			if p != shoulder:
				continue
			chain.append(b)
			var name := skel.get_bone_name(b)
			for prefix in visible_prefix.get(side, [def["upper"], def["mid"], end_name]):
				if name.begins_with(prefix):
					shown[b] = true
			for f in ["Index", "Middle", "Ring", "Pinky", "Thumb"]:
				if name.begins_with(end_name + f):
					fingers[b] = f
		_chain[side] = chain
		_shown[side] = shown
		_fingers[side] = fingers
		_joint[side] = {
			"arm": skel.find_bone(def["upper"]),
			"fore": skel.find_bone(def["mid"]),
			"hand": skel.find_bone(end_name),
		}
		# Hand pose snapshots: local rotation of every finger bone in an authored frame.
		_hand_pose[side] = {}
		for pose_name in hand_poses.get(side, {}):
			var src: Array = hand_poses[side][pose_name]  # [clip, time]
			var rots := {}
			for b in fingers:
				rots[b] = _sample(src[0], b, src[1])[1]
			_hand_pose[side][pose_name] = rots
		# "flat": the rig's rest pose (T-pose), fingers straight - for pressing on surfaces.
		var flat := {}
		for b in fingers:
			flat[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
		_hand_pose[side]["flat"] = flat
		if not fingers.is_empty():
			_palm[side] = _measure_palm(side, hand_poses.get(side, {}).get("fist", [base_clip, base_time]))
	anim.pause()
	anim.active = false


## Hide every bone except the visible arm bones (call once after creating).
func hide_all_but(sides: Array) -> void:
	for b in skel.get_bone_count():
		var keep := false
		for side in sides:
			if _shown[side].has(b):
				keep = true
		if not keep:
			skel.set_bone_global_pose_override(b, hidden_pose, 1.0, true)


func hide_side(side: String) -> void:
	for b in _shown[side]:
		skel.set_bone_global_pose_override(b, hidden_pose, 1.0, true)


func to_skeleton(world_point: Vector3) -> Vector3:
	return skel.global_transform.affine_inverse() * world_point


func dir_to_skeleton(world_dir: Vector3) -> Vector3:
	return (skel.global_transform.basis.inverse() * world_dir).normalized()


func to_world(skel_point: Vector3) -> Vector3:
	return skel.global_transform * skel_point


## Shoulder joint of a side, in world space (from last frame's pose).
func shoulder_world(side: String) -> Vector3:
	var g: Dictionary = last_globals.get(side, {})
	var arm: int = _joint[side]["arm"]
	if g.has(arm):
		return to_world((g[arm] as Transform3D).origin)
	return skel.global_position


## Collision pass (the usual first-person fix): after posing, if any part of the arm is
## inside or too close to a wall plane, swing the whole arm about the shoulder away from
## the wall by just enough. The arm keeps its shape, so it still looks natural.
## planes: [[point, normal], ...] in WORLD space. Thickness (metres) is the skin around
## each test point: sleeve, glove, fingers. Returns how far it had to push (metres).
func keep_off_planes(side: String, planes: Array, forearm_r := 0.06, hand_r := 0.04, finger_r := 0.02) -> float:
	if planes.is_empty() or not last_globals.has(side):
		return 0.0
	var g: Dictionary = last_globals[side]
	var j: Dictionary = _joint[side]
	var arm: int = j["arm"]
	var fore: int = j["fore"]
	var hand: int = j["hand"]
	if not (g.has(arm) and g.has(fore) and g.has(hand)):
		return 0.0
	var scale := maxf(skel.global_transform.basis.get_scale().x, 0.0001)
	var tips: Array[int] = []
	for f in ["Index", "Middle", "Ring", "Pinky", "Thumb"]:
		var b := skel.find_bone("mixamorig_%sHand%s3" % [side, f])
		if b >= 0 and g.has(b):
			tips.append(b)
	var moved := 0.0
	var moving := [arm] + _descendants(side, arm)
	for plane in planes:
		var pp: Vector3 = to_skeleton(plane[0])
		var pn: Vector3 = (skel.global_transform.basis.inverse() * (plane[1] as Vector3)).normalized()
		for _iter in 3:
			var s: Vector3 = (g[arm] as Transform3D).origin
			var e: Vector3 = (g[fore] as Transform3D).origin
			var w: Vector3 = (g[hand] as Transform3D).origin
			var pts := []  # [point, radius]
			for k in 4:
				pts.append([e.lerp(w, (k + 1) / 4.0), forearm_r / scale])
			pts.append([w.lerp((g[skel.find_bone("mixamorig_%sHandMiddle1" % side)] as Transform3D).origin, 0.5), hand_r / scale])
			for b in tips:
				pts.append([(g[b] as Transform3D).origin, finger_r / scale])
			var worst := 0.0
			var worst_p := Vector3.ZERO
			for item in pts:
				var pen: float = item[1] - ((item[0] as Vector3) - pp).dot(pn)
				if pen > worst:
					worst = pen
					worst_p = item[0]
			if worst <= 0.0005:
				break
			var v := worst_p - s
			var axis := v.cross(pn)
			if axis.length() < 1e-5 or v.length() < 1e-4:
				break
			var angle := minf(worst / v.length() * 1.05, 0.8)
			var turn := Transform3D(Basis.IDENTITY, s) * Transform3D(Basis(axis.normalized(), angle), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -s)
			for b in moving:
				g[b] = turn * (g[b] as Transform3D)
			moved = maxf(moved, worst * scale)
	if moved > 0.0:
		for b in _chain[side]:
			if _shown[side].has(b):
				skel.set_bone_global_pose_override(b, g[b], 1.0, true)
		last_globals[side] = g
	return moved


## Middle of the palm (between the wrist and the middle knuckle), world space.
func hand_world(side: String) -> Vector3:
	var g: Dictionary = last_globals.get(side, {})
	var hand: int = _joint[side]["hand"]
	if not g.has(hand):
		return skel.global_position
	var knuckle := skel.find_bone("mixamorig_%sHandMiddle1" % side)
	var p: Vector3 = (g[hand] as Transform3D).origin
	if g.has(knuckle):
		p = p.lerp((g[knuckle] as Transform3D).origin, 0.5)
	return to_world(p)


## Arm reach (shoulder to wrist, straight) in world units.
func reach_world(side: String) -> float:
	var j: Dictionary = _joint[side]
	var rest_a := skel.get_bone_global_rest(j["fore"]).origin.distance_to(skel.get_bone_global_rest(j["arm"]).origin)
	var rest_b := skel.get_bone_global_rest(j["hand"]).origin.distance_to(skel.get_bone_global_rest(j["fore"]).origin)
	return (rest_a + rest_b) * skel.global_transform.basis.get_scale().x


# --- Posing ------------------------------------------------------------------------

## Pose one arm.
##   layers  [[clip, time, weight], ...]  base pose from clips
##   joints  {bone: Vector3 degrees}      extra rotation per bone (own frame)
##   hand    {"grip", "point", "straighten", "flat": 0..1} finger pose: open -> fist
##           (point keeps the index out; straighten removes the wrist's sideways bend so
##           the hand lines up with the forearm, keeping its up/down flex)
##   swing   Vector3 degrees              turn the whole arm at the shoulder (body frame)
##   shift   Vector3                      move the whole arm (skeleton space)
##   ik      {} or {"target", "pole", "normal", "up", "weight"} (skeleton space): plant the hand.
##           Optional "plane": [point, normal] + "clearance": after solving, every hand and
##           finger joint is kept at least `clearance` off that surface (no poking through);
##           "arm_clearance": the elbow and the blend-in path stay that far off it (sleeve).
func pose(side: String, layers: Array, joints := {}, hand := {}, swing := Vector3.ZERO,
		shift := Vector3.ZERO, ik := {}) -> void:
	var chain: Array = _chain[side]
	var fingers: Dictionary = _fingers[side]
	var poses: Dictionary = _hand_pose[side]
	var grip: float = clampf(hand.get("grip", 0.0), 0.0, 1.0)
	var point: float = clampf(hand.get("point", 0.0), 0.0, 1.0)
	var flat_w: float = clampf(hand.get("flat", 0.0), 0.0, 1.0)
	var rel := {}
	for b in chain:
		var l := _blend(layers, b)
		var rot: Quaternion = l[1]
		if fingers.has(b) and poses.has("open") and poses.has("fist"):
			var g := grip * (1.0 - point) if fingers[b] == "Index" else grip
			rot = (poses["open"][b] as Quaternion).slerp(poses["fist"][b], g)
			if flat_w > 0.0:
				rot = rot.slerp(poses["flat"][b], flat_w)
		if joints.has(b):
			var e: Vector3 = joints[b]
			rot = rot * Quaternion.from_euler(Vector3(deg_to_rad(e.x), deg_to_rad(e.y), deg_to_rad(e.z)))
		var local := Transform3D(Basis(rot.normalized()).scaled(l[2]), l[0])
		var parent := skel.get_bone_parent(b)
		rel[b] = (rel[parent] if rel.has(parent) else Transform3D.IDENTITY) * local
	var turn := Transform3D.IDENTITY
	if swing != Vector3.ZERO or shift != Vector3.ZERO:
		var pivot: Vector3 = ((_ref[side] as Transform3D) * (rel[_joint[side]["arm"]] as Transform3D)).origin
		var r := Basis.from_euler(Vector3(deg_to_rad(swing.x), deg_to_rad(swing.y), deg_to_rad(swing.z)))
		turn = Transform3D(Basis.IDENTITY, pivot + shift) * Transform3D(r, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot)
	var g := {}
	for b in chain:
		g[b] = turn * (_ref[side] as Transform3D) * (rel[b] as Transform3D)
	var straighten: float = hand.get("straighten", 0.0)
	if straighten > 0.001 and _palm.has(side):
		_straighten_wrist(side, g, straighten)
	if not ik.is_empty() and float(ik.get("weight", 0.0)) > 0.001:
		var before := g.duplicate()
		_two_bone_ik(side, g, ik)
		if ik.has("plane"):
			# Push the hand off the surface until no joint is closer than the clearance.
			var plane_p: Vector3 = ik["plane"][0]
			var plane_n: Vector3 = (ik["plane"][1] as Vector3).normalized()
			var need: float = ik.get("clearance", 0.02)
			var hand_bone: int = _joint[side]["hand"]
			var hand_joints := [hand_bone] + _descendants(side, hand_bone)
			var again := ik.duplicate()
			for attempt in 4:  # re-solve until every joint clears (the palm turns as it moves)
				var lowest := INF
				for c in hand_joints:
					lowest = minf(lowest, ((g[c] as Transform3D).origin - plane_p).dot(plane_n))
				if lowest >= need - 0.0005:
					break
				again["target"] = (again["target"] as Vector3) + plane_n * (need - lowest)
				for k in before:
					g[k] = before[k]
				_two_bone_ik(side, g, again)
	for b in chain:
		if _shown[side].has(b):
			skel.set_bone_global_pose_override(b, g[b], 1.0, true)
	last_globals[side] = g


## Analytic two-bone IK on an already posed arm (skeleton space, in place).
func _two_bone_ik(side: String, g: Dictionary, ik: Dictionary) -> void:
	var j: Dictionary = _joint[side]
	var arm: int = j["arm"]
	var fore: int = j["fore"]
	var hand: int = j["hand"]
	var w: float = clampf(ik["weight"], 0.0, 1.0)
	var s: Vector3 = (g[arm] as Transform3D).origin
	var e: Vector3 = (g[fore] as Transform3D).origin
	var wr: Vector3 = (g[hand] as Transform3D).origin
	var a := s.distance_to(e)
	var b := e.distance_to(wr)
	var start := wr
	var arm_clear: float = ik.get("arm_clearance", 0.0)
	if ik.has("plane"):
		# Blend in from a start point that is clear of the surface (the arm's own pose
		# may be inside it, e.g. a hanging arm next to a wall).
		var pn0: Vector3 = (ik["plane"][1] as Vector3).normalized()
		var dist0 := (start - (ik["plane"][0] as Vector3)).dot(pn0)
		if dist0 < arm_clear:
			start += pn0 * (arm_clear - dist0)
	var target: Vector3 = start.lerp(ik["target"], w)
	var to_t := target - s
	var d := clampf(to_t.length(), absf(a - b) + 0.001, a + b - 0.001)
	var dir := to_t.normalized()
	# Elbow: in the plane of shoulder, target and pole, on the pole's side.
	var pole_dir: Vector3 = (ik["pole"] as Vector3) - s
	var perp := (pole_dir - dir * pole_dir.dot(dir))
	if perp.length() < 0.0001:
		perp = dir.cross(Vector3.UP).cross(dir)
	perp = perp.normalized()
	var cos_a := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var elbow := s + dir * (a * cos_a) + perp * (a * sqrt(1.0 - cos_a * cos_a))
	if ik.has("plane") and arm_clear > 0.0:
		# Elbow too close to the surface: swivel it (around the shoulder-wrist line) to
		# the side facing away from the surface.
		var pn1: Vector3 = (ik["plane"][1] as Vector3).normalized()
		var pp: Vector3 = ik["plane"][0]
		if (elbow - pp).dot(pn1) < arm_clear:
			var away := pn1 - dir * pn1.dot(dir)
			if away.length() > 0.0001:
				var best := elbow
				var best_d := (elbow - pp).dot(pn1)
				for k in 9:
					var mix_dir := perp.slerp(away.normalized(), (k + 1) / 9.0).normalized()
					var cand := s + dir * (a * cos_a) + mix_dir * (a * sqrt(1.0 - cos_a * cos_a))
					var cd := (cand - pp).dot(pn1)
					if cd > best_d:
						best = cand
						best_d = cd
					if cd >= arm_clear:
						break
				elbow = best
	var wrist := s + dir * d
	# Upper arm: turn it so the elbow lands on the solved spot.
	var q1 := Quaternion((e - s).normalized(), (elbow - s).normalized())
	var old_hand: Transform3D = g[hand]
	var hand_children := _descendants(side, hand)
	g[arm] = Transform3D(Basis(q1) * (g[arm] as Transform3D).basis, s)
	# Forearm: inherit that turn, then aim at the wrist spot.
	var fore_b := Basis(q1) * (g[fore] as Transform3D).basis
	var moved_wrist := elbow + q1 * (wr - e)
	var q2 := Quaternion((moved_wrist - elbow).normalized(), (wrist - elbow).normalized())
	g[fore] = Transform3D(Basis(q2) * fore_b, elbow)
	# Hand: inherit, then orient the palm onto the surface.
	var hand_b := Basis(q2 * q1) * old_hand.basis
	if ik.has("normal") and _palm.has(side):
		var pd: Dictionary = _palm[side]
		var fd := (hand_b * (pd["finger_dir"] as Vector3)).normalized()
		var pn := (hand_b * (pd["palm_normal"] as Vector3)).normalized()
		var want_pn := -(ik["normal"] as Vector3).normalized()
		var up: Vector3 = ik.get("up", Vector3.UP)
		var want_fd := (up - want_pn * up.dot(want_pn)).normalized()
		var from := _frame(fd, pn)
		var to := _frame(want_fd, want_pn)
		var r := Basis(to * from.inverse()).orthonormalized().get_rotation_quaternion()
		r = Quaternion.IDENTITY.slerp(r, w)
		# Swing-twist split (standard for wrists without twist bones): the roll about the
		# forearm goes into the FOREARM (that's where pronation happens), the hand only
		# bends at the wrist - and no further than a real wrist does. Putting all of it on
		# the hand wrings the wrist skin and looks bent backwards.
		var axis := (wrist - elbow).normalized()
		var split := swing_twist(r, axis)
		var swing: Quaternion = split[0]
		var twist: Quaternion = split[1]
		var limit := deg_to_rad(ik.get("wrist_limit", 45.0))
		if swing.get_angle() > limit:
			swing = Quaternion.IDENTITY.slerp(swing, limit / swing.get_angle())
		g[fore] = Transform3D(Basis(twist) * (g[fore] as Transform3D).basis, elbow)
		hand_b = Basis(swing * twist) * hand_b
	g[hand] = Transform3D(hand_b, wrist)
	# Fingers ride along with the hand.
	var delta: Transform3D = (g[hand] as Transform3D) * old_hand.affine_inverse()
	for c in hand_children:
		g[c] = delta * (g[c] as Transform3D)


## Split a rotation into [swing, twist]: twist turns about `axis`, swing turns the axis
## itself (q = swing * twist).
static func swing_twist(q: Quaternion, axis: Vector3) -> Array:
	var p := axis * Vector3(q.x, q.y, q.z).dot(axis)
	var twist := Quaternion(p.x, p.y, p.z, q.w)
	twist = Quaternion.IDENTITY if twist.length_squared() < 1e-9 else twist.normalized()
	return [(q * twist.inverse()).normalized(), twist]


## Turn the hand about its palm normal so the fingers line up with the forearm
## (removes radial/ulnar deviation only). Fingers ride along.
func _straighten_wrist(side: String, g: Dictionary, amount: float) -> void:
	var j: Dictionary = _joint[side]
	var hand: int = j["hand"]
	var hand_t: Transform3D = g[hand]
	var forearm := (hand_t.origin - (g[j["fore"]] as Transform3D).origin).normalized()
	var pd: Dictionary = _palm[side]
	var fd := (hand_t.basis * (pd["finger_dir"] as Vector3)).normalized()
	var pn := (hand_t.basis * (pd["palm_normal"] as Vector3)).normalized()
	var fa_p := (forearm - pn * forearm.dot(pn)).normalized()
	var fd_p := (fd - pn * fd.dot(pn)).normalized()
	var angle := fd_p.signed_angle_to(fa_p, pn) * clampf(amount, 0.0, 1.0)
	if absf(angle) < 0.0001:
		return
	var r := Basis(pn, angle)
	var pivot := hand_t.origin
	var turn := Transform3D(Basis.IDENTITY, pivot) * Transform3D(r, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot)
	g[hand] = turn * hand_t
	for c in _descendants(side, hand):
		g[c] = turn * (g[c] as Transform3D)


static func _frame(forward: Vector3, normal: Vector3) -> Basis:
	var x := forward.normalized()
	var z := (normal - x * normal.dot(x)).normalized()
	return Basis(x, z.cross(x), z)


func _descendants(side: String, bone: int) -> Array[int]:
	var out: Array[int] = []
	for b in _chain[side]:
		var p := skel.get_bone_parent(b)
		while p >= 0:
			if p == bone:
				out.append(b)
				break
			p = skel.get_bone_parent(p)
	return out


## Finger direction and palm normal of a hand, in the hand bone's own frame, measured
## from the fist snapshot (the fingertips curl toward the palm side).
func _measure_palm(side: String, fist: Array) -> Dictionary:
	var hand: int = _joint[side]["hand"]
	var rel := {}
	for b in _chain[side]:
		var l := _sample(fist[0], b, fist[1])
		var parent := skel.get_bone_parent(b)
		rel[b] = (rel[parent] if rel.has(parent) else Transform3D.IDENTITY) * Transform3D(Basis(l[1]).scaled(l[2]), l[0])
	var h: Transform3D = rel[hand]
	var m1: Transform3D = rel[skel.find_bone("mixamorig_%sHandMiddle1" % side)]
	var m3: Transform3D = rel[skel.find_bone("mixamorig_%sHandMiddle3" % side)]
	var fd := (m1.origin - h.origin).normalized()
	var tip := m3.origin - h.origin
	var pn := (tip - fd * tip.dot(fd)).normalized()
	var inv := h.basis.inverse()
	return {"finger_dir": (inv * fd).normalized(), "palm_normal": (inv * pn).normalized()}


# --- First-person arm meshes ------------------------------------------------------

## Make arms-only meshes from a full-body skinned mesh, the way shooters use separate
## first-person arms: a triangle is kept for a side when all three of its corners are
## mostly (>= threshold) weighted to that side's arm, forearm, hand or finger bones.
## Returns {"Right": ArrayMesh, "Left": ArrayMesh}. Nothing has to be squashed out of view.
static func arm_meshes(mesh: Mesh, skin: Skin, skeleton: Skeleton3D, threshold := 0.5) -> Dictionary:
	var groups := {}
	for side in SIDES:
		groups[side] = ["mixamorig_%sArm" % side, "mixamorig_%sForeArm" % side, "mixamorig_%sHand" % side]
	return cut_meshes(mesh, skin, skeleton, groups, threshold)


## Same, for any groups of bones: {name: [bone name prefixes]} -> {name: ArrayMesh}.
## (Legs: ["mixamorig_Hips", "mixamorig_RightUpLeg", ...].)
static func cut_meshes(mesh: Mesh, skin: Skin, skeleton: Skeleton3D, groups: Dictionary, threshold := 0.5) -> Dictionary:
	var out := {}
	for side in groups:
		var arm_bind := {}
		for i in skin.get_bind_count():
			var name := String(skin.get_bind_name(i))
			if name == "":
				var bb := skin.get_bind_bone(i)
				name = skeleton.get_bone_name(bb) if bb >= 0 else ""
			for prefix in groups[side]:
				if name.begins_with(prefix):
					arm_bind[i] = true
		var result := ArrayMesh.new()
		for surf in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surf)
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if bones.is_empty() or verts.is_empty():
				continue
			var per: int = bones.size() / verts.size()
			var keep_v := PackedByteArray()
			keep_v.resize(verts.size())
			for v in verts.size():
				var w := 0.0
				for k in per:
					if arm_bind.has(bones[v * per + k]):
						w += weights[v * per + k]
				keep_v[v] = 1 if w >= threshold else 0
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if idx.is_empty():
				idx.resize(verts.size())
				for v in verts.size():
					idx[v] = v
			var kept := PackedInt32Array()
			for t in range(0, idx.size(), 3):
				if keep_v[idx[t]] and keep_v[idx[t + 1]] and keep_v[idx[t + 2]]:
					kept.append(idx[t])
					kept.append(idx[t + 1])
					kept.append(idx[t + 2])
			if kept.is_empty():
				continue
			arrays[Mesh.ARRAY_INDEX] = kept
			var flags: int = mesh.surface_get_format(surf) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			result.add_surface_from_arrays(mesh.surface_get_primitive_type(surf), arrays, [], {}, flags)
			result.surface_set_material(result.get_surface_count() - 1, mesh.surface_get_material(surf))
		out[side] = result
	return out


# --- Clip sampling -----------------------------------------------------------------

func _index_clip(a: Animation) -> Dictionary:
	var tracks := {}
	for i in a.get_track_count():
		var bone := skel.find_bone(String(a.track_get_path(i).get_concatenated_subnames()))
		if bone < 0:
			continue
		if not tracks.has(bone):
			tracks[bone] = [-1, -1, -1]
		match a.track_get_type(i):
			Animation.TYPE_POSITION_3D:
				tracks[bone][0] = i
			Animation.TYPE_ROTATION_3D:
				tracks[bone][1] = i
			Animation.TYPE_SCALE_3D:
				tracks[bone][2] = i
	return {"anim": a, "tracks": tracks}


## A bone's local pose in a clip at time t: [position, rotation, scale].
func _sample(clip: String, bone: int, t: float) -> Array:
	var rest := skel.get_bone_rest(bone)
	var pos := rest.origin
	var rot := rest.basis.get_rotation_quaternion()
	var scl := Vector3.ONE
	if not _clips.has(clip):
		return [pos, rot, scl]
	var c: Dictionary = _clips[clip]
	var e = c["tracks"].get(bone)
	if e != null:
		var a: Animation = c["anim"]
		if e[0] >= 0:
			pos = a.position_track_interpolate(e[0], t)
		if e[1] >= 0:
			rot = a.rotation_track_interpolate(e[1], t)
		if e[2] >= 0:
			scl = a.scale_track_interpolate(e[2], t)
	return [pos, rot, scl]


func _blend(layers: Array, b: int) -> Array:
	var pos := Vector3.ZERO
	var rot := Quaternion.IDENTITY
	var scl := Vector3.ONE
	var total := 0.0
	for layer in layers:
		var w: float = layer[2]
		if w <= 0.001:
			continue
		var l := _sample(layer[0], b, layer[1])
		if total == 0.0:
			pos = l[0]
			rot = l[1]
			scl = l[2]
			total = w
		else:
			total += w
			var k := w / total
			pos = pos.lerp(l[0], k)
			rot = rot.slerp(l[1], k)
			scl = scl.lerp(l[2], k)
	if total == 0.0:
		var rest := skel.get_bone_rest(b)
		return [rest.origin, rest.basis.get_rotation_quaternion(), Vector3.ONE]
	return [pos, rot, scl]


func clip_length(clip: String) -> float:
	return (_clips[clip]["anim"] as Animation).length if _clips.has(clip) else 1.0
