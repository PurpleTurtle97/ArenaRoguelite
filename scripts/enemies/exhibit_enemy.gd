extends CharacterBody3D
## Shared code for the Collector's exhibits that come to life (marble statues, busts...):
## health and level scaling, getting hit (white flash, damage numbers, knockback),
## shattering on death, finding the player and walking the gallery's rooms.
## Built entirely in code: subclasses add their look in _build_visual().

signal died

const Style = preload("res://scripts/dungeon/gallery_style.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Juice = preload("res://scripts/fx/juice.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const HURT_SOUND := preload("res://assets/sounds/stone_hurt.wav")
const BREAK_SOUND := preload("res://assets/sounds/stone_break.wav")
const Magnetized = preload("res://scripts/weapons/magnetized.gd")
const Hit = preload("res://scripts/relics/hit.gd")
const Status = preload("res://scripts/relics/status.gd")
## XP given to the player when this dies.
var xp_value := 10.0

const L = preload("res://scripts/core/layers.gd")
const PHYS_WORLD := L.PHYS_WORLD
const PHYS_PLAYER := L.PHYS_PLAYER
const PHYS_ENEMY := L.PHYS_ENEMY

var base_health := 100.0
## Knockback is multiplied by this (heavy things barely move).
var knockback_scale := 1.0
## How strongly Magnetize drags this enemy (heavy things resist).
var pull_scale := 1.0
## Set by the director before the enemy enters the tree.
var level := 1
## The floor's generator, for finding a way through the rooms (may be null in tests).
var nav: Node

var max_health := 100.0
var health := 100.0
var damage_mult := 1.0
var player: Node3D
var visual: Node3D
var eye_material: StandardMaterial3D
var _knockback := Vector3.ZERO
## Set each frame by a Magnetize field; added to movement, then cleared.
var pull := Vector3.ZERO
## Upward kick from big explosions (used once by the subclass, then cleared).
var _launch_y := 0.0
var _flash_timer := 0.0
var _meshes: Array[MeshInstance3D] = []
var _flash_mat: StandardMaterial3D
var _dead := false


func _ready() -> void:
	add_to_group("enemies")
	collision_layer = PHYS_ENEMY
	collision_mask = PHYS_WORLD | PHYS_PLAYER | PHYS_ENEMY
	platform_floor_layers = PHYS_WORLD  # never ride on top of other enemies
	max_health = base_health * (1.0 + 0.3 * (level - 1))
	damage_mult = 1.0 + 0.2 * (level - 1)
	health = max_health
	eye_material = Style.mat("gold_glow").duplicate() as StandardMaterial3D
	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)
	_build_visual()
	for m in visual.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(m)
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.albedo_color = Color(1, 1, 1, 0.85)


func _build_visual() -> void:
	pass


func _tick_common(delta: float) -> bool:
	## Returns false if this enemy shouldn't act this frame.
	if _dead:
		return false
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			for m in _meshes:
				m.material_overlay = null
	_knockback = _knockback.move_toward(Vector3.ZERO, 30.0 * delta)
	if Status.is_dazed(self):
		return false  # Daze (relics): frozen mid-step until it wears off
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node3D
	return player != null


## Where to head (ground point) to reach `target` through the rooms.
func route_to(target: Vector3) -> Vector3:
	if nav and is_instance_valid(nav):
		return nav.call("next_waypoint", global_position, target)
	return target


func has_line_of_sight(from: Vector3, to: Vector3) -> bool:
	var exclude: Array[RID] = [get_rid()]
	var query := PhysicsRayQueryParameters3D.create(from, to, PHYS_WORLD, exclude)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func face_toward(dir: Vector3, delta: float, speed := 8.0) -> void:
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	var want := atan2(-dir.x, -dir.z)
	visual.rotation.y = lerp_angle(visual.rotation.y, want, clampf(delta * speed, 0.0, 1.0))


func forward() -> Vector3:
	return -visual.global_transform.basis.z


func take_damage(amount: float, from: Vector3, knockback := 0.0) -> void:
	if _dead:
		return
	# Relics: the hit's kind (primary / ability / ultimate / relic / status) is in Hit.kind.
	var kind: String = Hit.kind
	var bag := _relic_bag()
	if bag and kind != Hit.STATUS:
		amount = bag.call("outgoing", self, amount, kind)
	health -= amount
	var top := global_position + Vector3(0, _top_height() + 0.3, 0)
	if kind == Hit.STATUS:
		Fx.damage_number(self, top, amount, Color(1.0, 0.4, 0.3) if Status.bleed_of(self) > 0 else Color(1.0, 0.6, 0.2))
		if health <= 0.0:
			_die()
		return
	Fx.damage_number(self, top, amount, Color(0.8, 0.6, 1.0) if kind == Hit.RELIC else Color(1.0, 0.85, 0.4))
	Sfx.play_3d(self, HURT_SOUND, global_position, -6.0)
	if knockback > 0.0:
		var push := global_position - from
		push.y = 0.0
		_knockback += push.normalized() * knockback * knockback_scale
	for m in _meshes:
		m.material_overlay = _flash_mat
	_flash_timer = 0.08
	_on_hurt()
	if bag and Hit.can_proc(kind):
		bag.call("on_hit", self, amount, kind)
	if health <= 0.0 and not _dead:
		_die()


func _relic_bag() -> Node:
	return get_tree().get_first_node_in_group("relic_bag") if is_inside_tree() else null


## Called every physics frame by a Magnetize field the enemy is inside.
func apply_pull(velocity_toward: Vector3) -> void:
	pull += velocity_toward * pull_scale


func launch_up(speed: float) -> void:
	_launch_y = maxf(_launch_y, speed)


func is_dead() -> bool:
	return _dead


## Slows and roots from the Control tree (1 = normal speed).
func speed_mult() -> float:
	if Status.is_dazed(self):
		return 0.0
	return Magnetized.speed_mult(self)


func _consume_pull() -> Vector3:
	var p := pull
	pull = Vector3.ZERO
	return p


func _on_hurt() -> void:
	pass


func _top_height() -> float:
	return 2.0


func _die() -> void:
	_dead = true
	var center := global_position + Vector3(0, _top_height() * 0.5, 0)
	Fx.burst(self, center, Style.GOLD, 24, 6.0, 0.08, 0.6)
	Vfx.debris(self, center, Color(0.86, 0.84, 0.8), 14, 8.0, 0.12 * _top_height() * 0.5, 1.2)
	Vfx.smoke(self, center, Color(0.8, 0.78, 0.74), 6, 0.9, 1.1, 1.5)
	Juice.hitstop(self, 0.025)
	Sfx.play_3d(self, BREAK_SOUND, global_position, 0.0)
	died.emit()
	var bag := _relic_bag()
	if bag:
		bag.call("on_kill", self, center, Status.bleed_of(self), Status.is_burning(self))
	var progression := get_tree().get_first_node_in_group("player_progression")
	if progression:
		progression.call("add_xp", xp_value * (1.0 + 0.1 * (level - 1)))
	queue_free()


# --- Shape helpers for building looks in code ------------------------------------

func add_box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


func add_sphere(parent: Node3D, radius: float, pos: Vector3, material: Material, stretch := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.scale = stretch
	parent.add_child(mi)
	return mi


func add_cylinder(parent: Node3D, top: float, bottom: float, height: float, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


func add_pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var p := Node3D.new()
	p.position = pos
	parent.add_child(p)
	return p
