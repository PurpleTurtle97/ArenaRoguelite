extends Node
## Player component: damage, invulnerability, regeneration and respawning. Health
## values (health, max_health) and tuning (regen_*, respawn_invulnerability) live on
## the player so items and UI can read and change them; the player's signals
## (health_changed, damaged, died) are emitted from here.

var _since_damage := 999.0
var _invulnerable := 0.0

@onready var p: CharacterBody3D = get_parent()


func take_damage(amount: float, from: Vector3, knockback := 0.0) -> void:
	if _invulnerable > 0.0 or p.health <= 0.0:
		return
	var bag := p.get_node_or_null("Relics")
	if bag:
		amount = bag.call("on_damage_taken", amount, from)  # barrier, thorns, Martyr's Reliquary...
		if amount <= 0.0:
			return
	p.health = maxf(p.health - amount, 0.0)
	_since_damage = 0.0
	if knockback > 0.0:
		var push: Vector3 = p.global_position - from
		push.y = 0.0
		p.velocity += push.normalized() * knockback
	p.damaged.emit(amount)
	p.health_changed.emit(p.health, p.max_health)
	if p.health <= 0.0:
		p.died.emit()
		respawn()


func is_invulnerable() -> bool:
	return _invulnerable > 0.0


func tick(delta: float) -> void:
	_invulnerable = maxf(_invulnerable - delta, 0.0)
	_since_damage += delta
	if _since_damage > p.regen_delay and p.health < p.max_health:
		p.health = minf(p.health + p.regen_per_second * delta, p.max_health)
		p.health_changed.emit(p.health, p.max_health)


func respawn() -> void:
	p.global_transform = p.spawn_transform
	p.velocity = Vector3.ZERO
	p.health = p.max_health
	_invulnerable = p.respawn_invulnerability
	p.on_respawned()
	p.health_changed.emit(p.health, p.max_health)
