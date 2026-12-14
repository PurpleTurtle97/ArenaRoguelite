extends CharacterBody3D
## Placeholder enemy: a hovering drone (Kenney's model). Keeps its distance, strafes
## side to side and fires slow plasma bolts you can dodge. Flashes white when hit,
## shows damage numbers, gets knocked back, and explodes on death.
## Anything with take_damage(amount, from, knockback) can be hit by the player.

signal died

const Sfx = preload("res://scripts/fx/sfx.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const EnemyBolt = preload("res://scripts/enemies/enemy_bolt.gd")
const HURT_SOUND := preload("res://assets/kenney/sounds/enemy_hurt.ogg")
const DESTROY_SOUND := preload("res://assets/kenney/sounds/enemy_destroy.ogg")
const ATTACK_SOUND := preload("res://assets/kenney/sounds/enemy_attack.ogg")

## Gun positions on the model (model is scaled 2x), drone faces +Z.
const MUZZLES := [Vector3(-0.45, 0.0, 0.95), Vector3(0.45, 0.0, 0.95)]

@export var max_health := 60.0
@export var move_speed := 6.0
@export var preferred_range := 12.0
@export var hover_height := 3.0
@export var fire_interval := 2.2
@export var bolt_damage := 8.0
@export var bolt_speed := 16.0
@export var can_shoot := true

var health := 0.0
var player: Node3D
var _t := 0.0
var _fire_timer := 0.0
var _strafe := 1.0
var _strafe_timer := 0.0
var _move := Vector3.ZERO
var _knockback := Vector3.ZERO
var _pull := Vector3.ZERO
var _flash_timer := 0.0
var _meshes: Array = []
var _flash_mat: StandardMaterial3D
var _dead := false


func _ready() -> void:
	add_to_group("enemies")
	health = max_health
	_t = randf() * 10.0
	_fire_timer = randf_range(1.0, fire_interval)
	for m in find_children("*", "MeshInstance3D", true, false):
		_meshes.append(m)
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.albedo_color = Color(1, 1, 1, 0.85)


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_t += delta
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			for m in _meshes:
				(m as MeshInstance3D).material_overlay = null

	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node3D
		if player == null:
			return

	var target := player.global_position + Vector3(0, 1.2, 0)
	var to_target := target - global_position
	var flat := Vector3(to_target.x, 0.0, to_target.z)
	var dist := flat.length()
	var dir := flat / dist if dist > 0.01 else Vector3.ZERO

	# Keep roughly preferred_range away, strafe, and bob at hover height.
	var desired := Vector3.ZERO
	if dist > preferred_range + 2.0:
		desired += dir * move_speed
	elif dist < preferred_range - 3.0:
		desired -= dir * move_speed
	_strafe_timer -= delta
	if _strafe_timer <= 0.0:
		_strafe = -1.0 if randf() < 0.5 else 1.0
		_strafe_timer = randf_range(1.5, 3.5)
	desired += dir.cross(Vector3.UP) * _strafe * move_speed * 0.6
	desired.y = (hover_height + sin(_t * 2.0) * 0.4 - global_position.y) * 2.5

	_move = _move.lerp(desired, clampf(3.0 * delta, 0.0, 1.0))
	_knockback = _knockback.move_toward(Vector3.ZERO, 25.0 * delta)
	velocity = _move + _knockback + _pull
	_pull = Vector3.ZERO
	move_and_slide()

	if to_target.length() > 0.1:
		var want := Basis.looking_at(to_target.normalized(), Vector3.UP, true)
		basis = basis.slerp(want, clampf(8.0 * delta, 0.0, 1.0)).orthonormalized()

	_fire_timer -= delta
	if _fire_timer <= 0.0:
		_fire_timer = fire_interval * randf_range(0.8, 1.25)
		if can_shoot and _has_line_of_sight(target):
			_shoot(target)


func apply_pull(velocity_toward: Vector3) -> void:
	_pull += velocity_toward


func take_damage(amount: float, from: Vector3, knockback := 0.0) -> void:
	if _dead:
		return
	health -= amount
	Fx.damage_number(self, global_position + Vector3(0, 1.5, 0), amount, Color(1.0, 0.85, 0.4))
	Sfx.play_3d(self, HURT_SOUND, global_position, -4.0)
	if knockback > 0.0:
		_knockback += (global_position - from).normalized() * knockback
	for m in _meshes:
		(m as MeshInstance3D).material_overlay = _flash_mat
	_flash_timer = 0.08
	if health <= 0.0:
		_die()


func _die() -> void:
	_dead = true
	var center := global_position + Vector3(0, 0.6, 0)
	Fx.burst(self, center, Color(1.0, 0.55, 0.15), 40, 9.0, 0.16, 0.7)
	Fx.burst(self, center, Color(0.4, 0.4, 0.45), 16, 5.0, 0.22, 0.9, false)
	Sfx.play_3d(self, DESTROY_SOUND, global_position)
	died.emit()
	queue_free()


func _has_line_of_sight(target: Vector3) -> bool:
	var exclude: Array[RID] = [get_rid()]
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.6, 0), target, 1, exclude)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _shoot(target: Vector3) -> void:
	for local in MUZZLES:
		var muzzle: Vector3 = global_transform * (local as Vector3)
		var bolt := EnemyBolt.new()
		bolt.damage = bolt_damage
		bolt.speed = bolt_speed
		get_parent().add_child(bolt)
		bolt.global_position = muzzle
		bolt.launch(target - muzzle, [get_rid()])
	Sfx.play_3d(self, ATTACK_SOUND, global_position, -6.0)
