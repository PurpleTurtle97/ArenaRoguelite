extends Node3D
## Magnetized (the magneto-ninja's passive). Every ball hit puts a stack on the enemy
## (up to max_stacks); stacks fade if it isn't hit again for a while. Magnetized enemies
## are pulled harder by Magnetize and take extra damage from returning balls.
## The Control skill tree adds: slows per stack, Lodestone Lock (root at max stacks),
## Attraction (magnetized enemies drift together) and the Vortex keystone.
##
## Lives as a child node named "Magnetized" on the enemy; use the static helpers:
##   Magnetized.add_stack(enemy) / stacks_of(enemy) / speed_mult(enemy)

const PURPLE := Color(0.62, 0.28, 1.0)
const Vortex = preload("res://scripts/weapons/vortex.gd")

# Tuning, shared by all enemies; the skill trees change these. reset_defaults() restores.
static var stack_duration := 5.0
static var max_stacks := 3
static var orb_pull_per_stack := 0.3
static var return_bonus_per_stack := 0.25
static var slow_per_stack := 0.0
static var lock_enabled := false
static var lock_time := 1.0
static var attraction_enabled := false
static var vortex_enabled := false

var stacks := 0
var _timer := 0.0
var _lock_timer := 0.0
var _orbs: Array[MeshInstance3D] = []
var _spin := 0.0
var _height := 2.0


static func reset_defaults() -> void:
	stack_duration = 5.0
	max_stacks = 3
	orb_pull_per_stack = 0.3
	return_bonus_per_stack = 0.25
	slow_per_stack = 0.0
	lock_enabled = false
	lock_time = 1.0
	attraction_enabled = false
	vortex_enabled = false


static func of(enemy: Node) -> Node:
	if enemy == null or not is_instance_valid(enemy):
		return null
	return enemy.get_node_or_null("Magnetized")


static func stacks_of(enemy: Node) -> int:
	var m = of(enemy)
	return m.stacks if m else 0


## Movement multiplier from Control upgrades (slows, Lodestone Lock).
static func speed_mult(enemy: Node) -> float:
	var m = of(enemy)
	if m == null:
		return 1.0
	if m._lock_timer > 0.0:
		return 0.0
	return clampf(1.0 - slow_per_stack * m.stacks, 0.2, 1.0)


## A ball hit `enemy`. Adds a stack; returns true if this hit set off a Vortex
## (the enemy was already at max stacks and the Vortex keystone is taken).
static func add_stack(enemy: Node) -> bool:
	if enemy == null or not is_instance_valid(enemy) or not (enemy is Node3D):
		return false
	if enemy.has_method("is_dead") and enemy.call("is_dead"):
		return false
	var m = of(enemy)
	if m == null:
		m = load("res://scripts/weapons/magnetized.gd").new()
		m.name = "Magnetized"
		enemy.add_child(m)
	return m._hit()


func _ready() -> void:
	var parent := get_parent()
	if parent and parent.has_method("_top_height"):
		_height = parent.call("_top_height")
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = PURPLE.lightened(0.2)
	var mesh := SphereMesh.new()
	mesh.radius = 0.09
	mesh.height = 0.18
	for i in 5:
		var orb := MeshInstance3D.new()
		orb.mesh = mesh
		orb.material_override = mat
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		orb.visible = false
		add_child(orb)
		_orbs.append(orb)


func _hit() -> bool:
	_timer = stack_duration
	if stacks >= max_stacks and vortex_enabled:
		stacks = 0
		var vortex := Vortex.new()
		get_parent().get_parent().add_child(vortex)
		vortex.call("start", get_parent())
		_update_orbs()
		return true
	stacks = mini(stacks + 1, max_stacks)
	if stacks == max_stacks and lock_enabled:
		_lock_timer = lock_time
	_update_orbs()
	return false


func _update_orbs() -> void:
	for i in _orbs.size():
		_orbs[i].visible = i < stacks


func _physics_process(delta: float) -> void:
	if stacks <= 0:
		return
	_lock_timer = maxf(_lock_timer - delta, 0.0)
	_timer -= delta
	if _timer <= 0.0:
		stacks = 0
		_update_orbs()
		return
	# Little purple orbs circling above the enemy, one per stack.
	_spin += delta * 4.0
	for i in stacks:
		var a := _spin + i * TAU / stacks
		_orbs[i].position = Vector3(cos(a) * 0.5, _height + 0.25, sin(a) * 0.5)
	if attraction_enabled:
		_attract()


## Attraction: drift toward the nearest other magnetized enemy (clumps them up).
func _attract() -> void:
	var me := get_parent() as Node3D
	if me == null or not me.has_method("apply_pull"):
		return
	var best: Node3D = null
	var best_d := 9.0
	for node in get_tree().get_nodes_in_group("enemies"):
		var other := node as Node3D
		if other == me or stacks_of(other) <= 0:
			continue
		var d := other.global_position.distance_to(me.global_position)
		if d < best_d and d > 1.5:
			best_d = d
			best = other
	if best:
		me.call("apply_pull", (best.global_position - me.global_position).normalized() * 2.5)
