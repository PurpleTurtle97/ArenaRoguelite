extends Node3D
## A slow, glowing plasma bolt fired by drones. Hurts whatever it hits that has
## take_damage(); disappears on walls or after a few seconds.

const Fx = preload("res://scripts/fx/fx.gd")

var damage := 8.0
var color := Color(1.0, 0.45, 0.15)
var speed := 16.0
var lifetime := 5.0
var _velocity := Vector3.ZERO
var _exclude: Array[RID] = []


func _ready() -> void:
	add_to_group("enemy_bolts")
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	sphere.material = mat
	mesh.mesh = sphere
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.5
	light.omni_range = 3.0
	add_child(light)


## Curve toward a Magnetize field's centre (called each frame while inside it).
func pull_toward(center: Vector3, strength: float, delta: float) -> void:
	var want := (center - global_position).normalized() * maxf(_velocity.length(), 10.0)
	_velocity = _velocity.move_toward(want, strength * delta)


func launch(direction: Vector3, exclude: Array) -> void:
	_velocity = direction.normalized() * speed
	_exclude.assign(exclude)


func _physics_process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()
		return
	var from := global_position
	var to := from + _velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 2, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var target: Object = hit.collider
		if target and target.has_method("take_damage"):
			target.call("take_damage", damage, from, 4.0)
		Fx.burst(self, hit.position, color, 10, 4.0, 0.06, 0.3, false)
		queue_free()
		return
	global_position = to
