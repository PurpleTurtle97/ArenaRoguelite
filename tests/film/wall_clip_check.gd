extends SceneTree
## Wall-run clipping check: runs along the training ground's ring wall with the wall on
## the LEFT and then on the RIGHT, and every frame the hand is planted it skins the drawn
## first-person arm mesh (same math as the GPU) and reports which bones' skin sits behind
## the wall surface, how deep, plus wrist bend / palm / forearm angles.
## Env OUT (optional): saves a frame per run at full plant.
## Run: xvfb + --fixed-fps 60 (needs rendering for the frame grabs) or --headless.

var out := OS.get_environment("OUT")
var worst := 0.0       # deepest arm skin behind a wall, over every run (metres, <= 0)
var worst_where := ""


func _initialize() -> void:
	load("res://scripts/fx/juice.gd").hitstop_enabled = false
	if out != "":
		DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func skin_points(vm, side: String) -> Array:
	# -> [[world pos, bone name], ...] for the visible arm mesh of that side.
	var sk: Skeleton3D = vm._skel
	var meshes := []
	for m in sk.get_parent().find_children("*", "MeshInstance3D", true, false):
		if m.skin != null and m.visible and ((m in vm._left_meshes) == (side == "Left")):
			meshes.append(m)
	var pts := []
	for mi in meshes:
		var skin: Skin = mi.skin
		var binds := []
		var names := []
		for bi in skin.get_bind_count():
			var nm := String(skin.get_bind_name(bi))
			var bone: int = sk.find_bone(nm) if nm != "" else skin.get_bind_bone(bi)
			binds.append(sk.get_bone_global_pose(bone) * skin.get_bind_pose(bi))
			names.append(sk.get_bone_name(bone))
		for surf in mi.mesh.get_surface_count():
			var arr = mi.mesh.surface_get_arrays(surf)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var per: int = bones.size() / verts.size()
			var used := {}
			for t in idx:
				used[t] = true
			for v in used:
				var pos := Vector3.ZERO
				var top_b := 0
				var top_w := 0.0
				for k in per:
					var w: float = weights[v * per + k]
					if w > 0.0:
						pos += (binds[bones[v * per + k]] as Transform3D) * verts[v] * w
						if w > top_w:
							top_w = w
							top_b = bones[v * per + k]
				pts.append([mi.global_transform * pos, names[top_b]])
	return pts


func measure(player, tag: String, i: int) -> void:
	var vm = player.viewmodel
	if vm._wall_w < 0.02 or vm._wall_n == Vector3.ZERO:
		return
	var side: String = "Right" if vm._wall_side == 1 else "Left"
	var pts := skin_points(vm, side)
	var by_bone := {}
	var deepest := 0.0
	for p in pts:
		var d: float = ((p[0] as Vector3) - vm._wall_surface).dot(vm._wall_n)
		if d < 0.0:
			var short := String(p[1]).replace("mixamorig_" + side, "")
			var e: Array = by_bone.get(short, [0, 0.0])
			e[0] += 1
			e[1] = minf(e[1], d)
			by_bone[short] = e
			deepest = minf(deepest, d)
			if d < worst:
				worst = d
				worst_where = "%s i=%d %s" % [tag, i, String(p[1])]
	var rig = vm._arm
	var g: Dictionary = rig.last_globals.get(side, {})
	var hb: int = rig._joint[side]["hand"]
	var fb: int = rig._joint[side]["fore"]
	var ab: int = rig._joint[side]["arm"]
	var xf: Transform3D = rig.skel.global_transform
	var hand_t: Transform3D = xf * (g[hb] as Transform3D)
	var elbow: Vector3 = xf * (g[fb] as Transform3D).origin
	var shoulder: Vector3 = xf * (g[ab] as Transform3D).origin
	var fa := (hand_t.origin - elbow).normalized()
	var fd: Vector3 = (hand_t.basis * (rig._palm[side]["finger_dir"] as Vector3)).normalized()
	var pn: Vector3 = (hand_t.basis * (rig._palm[side]["palm_normal"] as Vector3)).normalized()
	var cam: Camera3D = player.camera
	var rel: Vector3 = cam.global_transform.affine_inverse() * hand_t.origin
	print("%s i=%d w=%.2f %s skin verts behind wall: %d deepest %.3f m  %s" % [tag, i, vm._wall_w, side, pts.filter(func(p): return ((p[0] as Vector3) - vm._wall_surface).dot(vm._wall_n) < 0.0).size(), deepest, str(by_bone)])
	print("    wrist->wall %.3f elbow->wall %.3f shoulder->wall %.3f | wrist bend %.0f | palm.wall_n %.2f | forearm.wall_n %.2f forearm.up %.2f | fingers.up %.2f fingers.fwd %.2f | hand in cam %s" % [
		(hand_t.origin - vm._wall_surface).dot(vm._wall_n), (elbow - vm._wall_surface).dot(vm._wall_n),
		(shoulder - vm._wall_surface).dot(vm._wall_n), rad_to_deg(fa.angle_to(fd)), pn.dot(vm._wall_n),
		fa.dot(vm._wall_n), fa.dot(Vector3.UP), fd.dot(Vector3.UP), fd.dot(vm._flat_fwd), rel.snapped(Vector3.ONE * 0.01)])


func run(player, p: Vector3, nrm: Vector3, fwd: Vector3, tag: String, yaw_off := 0.0, pitch := 0.0) -> void:
	player.global_position = p + nrm * 1.6 + Vector3(0, 0.1, 0) - fwd * 6.0
	player.velocity = Vector3.ZERO
	player.rotation.y = atan2(-fwd.x, -fwd.z)
	player.head.rotation.x = 0.0
	for i in 10:
		await physics_frame
	player.velocity = fwd * 10.0 - nrm * 3.0 + Vector3.UP * 5.0
	Input.action_press("move_forward")
	var saved := false
	var base_yaw: float = player.rotation.y
	for i in 70:
		await process_frame
		if i > 15:
			player.rotation.y = lerp_angle(player.rotation.y, base_yaw + deg_to_rad(yaw_off), 0.15)
			player.head.rotation.x = lerpf(player.head.rotation.x, deg_to_rad(pitch), 0.15)
		if i % 2 == 0:
			measure(player, tag, i)
		if OS.get_environment("SAVE_EXIT") != "" and out != "" and i >= 30 and i <= 48 and i % 3 == 0:
			root.get_viewport().get_texture().get_image().save_jpg(out + "/%s_%02d.jpg" % [tag, i], 0.88)
		if not saved and out != "" and player.viewmodel._wall_w >= 1.0 and i > 26:
			root.get_viewport().get_texture().get_image().save_jpg(out + "/%s.jpg" % tag, 0.9)
			saved = true
	Input.action_release("move_forward")
	for i in 30:
		await physics_frame


func _run() -> void:
	var main = load("res://scenes/training.tscn").instantiate()
	root.add_child(main)
	var player = main.get_node("Player")
	main.get_node("Enemies").enabled = false
	for i in 20:
		await process_frame
	for e in get_nodes_in_group("enemies"):
		e.free()
	var a := PI / 8.0
	var p := Vector3(cos(a), 0, sin(a)) * 34.0
	var r := -a + PI * 0.5
	var dir := Vector3(cos(r), 0, -sin(r))
	var nrm := Vector3(sin(r), 0, cos(r))
	for side_tag in ["LEFT", "RIGHT"]:
		var fwd := dir
		var left := Vector3(fwd.z, 0, -fwd.x)
		var wall_on_left := left.dot(-nrm) > 0.0
		if wall_on_left != (side_tag == "LEFT"):
			fwd = -dir
		for look in ([["", 0.0, 0.0], ["_down", 0.0, -30.0]] if OS.get_environment("QUICK") != "" else [["", 0.0, 0.0], ["_into", 25.0, 0.0], ["_away", -25.0, 0.0], ["_up", 0.0, 25.0], ["_down", 0.0, -30.0]]):
			var into_sign := 1.0 if side_tag == "LEFT" else -1.0
			await run(player, p, nrm, fwd, side_tag + look[0], look[1] * into_sign, look[2])
	# More than 1 cm of skin behind a wall is visible clipping.
	print("RESULT: %s - deepest arm skin behind the wall %.3f m (%s)" % ["PASS" if worst > -0.01 else "FAIL", -worst, worst_where])
	quit()
