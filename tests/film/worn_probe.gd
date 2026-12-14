extends SceneTree
## The Void Sentinel model under plain daylight in 3 looks: original, worn, worn without glow.
var out := OS.get_environment("OUT")
const Body = preload("res://scripts/player/sentinel_body.gd")
func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()
func _run() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.5, 0.52, 0.55)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.62)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	sun.light_energy = 1.3
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.1, 2.4)
	cam.fov = 45
	root.add_child(cam)
	cam.look_at(Vector3(0, 0.95, 0))
	var looks := [["original", false, 0.45], ["worn", true, 0.04], ["worn_noglow", true, 0.0]]
	var x := -1.1
	for l in looks:
		Body.worn = l[1]
		var m: Node3D = load("res://scripts/core/character_model.gd").instantiate(load("res://assets/meshy/void_sentinel.glb"))
		root.add_child(m)
		m.position = Vector3(x, 0, 0)
		x += 1.1
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = Body.glow_material(mi, l[2])
	for i in 8:
		await process_frame
	root.get_viewport().get_texture().get_image().save_jpg(out + "/looks.jpg", 0.92)
	quit()
