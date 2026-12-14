extends Node
## The relics a player carries, and what they do. Lives on the player (any character) as
## the node "Relics", group "relic_bag". The game calls its hooks:
##   outgoing(enemy, amount, kind) / on_hit / on_kill   - from the enemy (exhibit_enemy.gd)
##   on_ability_used(ability) -> cooldown multiplier     - from ability.start_cooldown()
##   on_damage_taken(amount, from) -> damage to take     - from the health component
##   on_bell_rung_early(seconds)                         - from the stage run
## Hooks only use things every character has (see the design doc's relic rules).
## A second copy of a relic tempers it (tier I -> II -> III): numbers grow by 50% a tier.

signal changed

const DB = preload("res://scripts/relics/relic_db.gd")
const Hit = preload("res://scripts/relics/hit.gd")
const Status = preload("res://scripts/relics/status.gd")
const Choice = preload("res://scripts/relics/relic_choice.gd")
const Vfx = preload("res://scripts/fx/vfx.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const Juice = preload("res://scripts/fx/juice.gd")
const L = preload("res://scripts/core/layers.gd")
const TOLL_SOUND := preload("res://assets/sounds/bell_toll.wav")
const PICK_SOUND := preload("res://assets/sounds/chest_open.wav")

## id -> tier (1..3)
var relics := {}
## Training ground: L offers relics.
var debug := false
var barrier := 0.0
var kills_this_era := 0

var _base := {}
var _since_hit := 999.0
var _barrier_idle := 0.0
var _stored := 0.0
var _stored_t := 0.0
var _spur_charges := 0
var _was_trick := false
var _primary_hits := 0
var _falcon_t := 6.0
var _bell_t := 0.0
var _banners: Array = []  # [{"node", "left"}]
var _hourglass := 0.0
var _in_banner := false

var _ui: CanvasLayer
var _toast: Label
var _toast_t := 0.0

@onready var player: CharacterBody3D = get_parent()


func _ready() -> void:
	add_to_group("relic_bag")
	Status.reset_defaults()
	for k in ["walk_speed", "sprint_speed", "max_health", "regen_per_second"]:
		if k in player:
			_base[k] = player.get(k)
	_build_ui()


func has(id: String) -> bool:
	return relics.has(id)


func tier(id: String) -> int:
	return relics.get(id, 0)


## Effect multiplier from tempering (1, 1.5, 2).
func t(id: String) -> float:
	return 1.0 + 0.5 * (tier(id) - 1)


func add(id: String, announce := true) -> void:
	if not DB.ALL.has(id):
		return
	relics[id] = mini(tier(id) + 1, 3)
	if id == "sword":
		relics[id] = 1
	_apply_stats()
	_refresh_ui()
	if announce:
		var r := DB.info(id)
		var tier_text := "" if tier(id) == 1 else "   (tempered to %s)" % ["", "I", "II", "III"][tier(id)]
		show_toast(r["name"] + tier_text, r["desc"], DB.color(id))
		Sfx.play_3d(player, PICK_SOUND, player.global_position + Vector3.UP, -6.0, 0.1)
	changed.emit()


func remove(id: String) -> void:
	relics.erase(id)
	_apply_stats()
	_refresh_ui()
	changed.emit()


## Show a "choose 1 of these" screen; the pick is added.
func offer(ids: Array, title := "CHOOSE A RELIC", then := Callable()) -> void:
	if ids.is_empty():
		return
	Choice.open(self, ids, title, func(id):
		add(id)
		if then.is_valid():
			then.call(id), self)


## Relics of these rarities that can still be found (maxed and cursed-owned ones left out).
func roll(rarities: Array, count: int) -> Array[String]:
	var exclude: Array = []
	for id in relics:
		if tier(id) >= 3 or DB.info(id)["rarity"] == DB.CURSED:
			exclude.append(id)
	return DB.roll(rarities, count, exclude)


func _unhandled_input(event: InputEvent) -> void:
	if debug and event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_L:
		var pool: Array = []
		for id in DB.ALL:
			if not DB.ALL[id].get("off", false):
				pool.append(id)
		pool.shuffle()
		offer(pool.slice(0, 3), "TRAINING  -  CHOOSE A RELIC")
		get_viewport().set_input_as_handled()


# --- Stats -------------------------------------------------------------------

func _apply_stats() -> void:
	var ratio: float = player.get("health") / maxf(player.get("max_health"), 1.0)
	if _base.has("max_health"):
		player.set("max_health", _base["max_health"] * (1.6 if has("maiden") else 1.0))
		player.set("health", player.get("max_health") * ratio)
		if player.has_signal("health_changed"):
			player.emit_signal("health_changed", player.get("health"), player.get("max_health"))
	if _base.has("regen_per_second"):
		player.set("regen_per_second", 0.0 if has("black_death") else _base["regen_per_second"])
	Status.tick_speed = 2.0 if has("black_death") else 1.0


func _morning() -> bool:
	var day := get_tree().get_first_node_in_group("day_cycle")
	return day != null and float(day.get("progress")) < 0.35


# --- Hooks ------------------------------------------------------------------

func outgoing(enemy: Node, amount: float, kind: String) -> float:
	var m := 1.0
	if has("whetstone") and not enemy.has_meta("relic_touched"):
		m += 0.5 * t("whetstone")
	if has("candle") and Status.is_burning(enemy):
		m += 0.1 * t("candle")
	if has("spurs") and kind == Hit.PRIMARY and _spur_charges > 0:
		m += 0.35 * t("spurs")
		_spur_charges -= 1
	if has("falcon") and float(enemy.get_meta("falcon_mark", 0.0)) > _now():
		m += 0.2 * t("falcon")
	if _in_banner:
		m += 0.25 * t("banner")
	if has("sword"):
		m += 0.2
	m += _hourglass
	amount *= m
	if has("chain") and _stored > 0.0 and (kind == Hit.ABILITY or kind == Hit.ULTIMATE):
		amount += _stored * t("chain")
		_stored = 0.0
	return amount


func on_hit(enemy: Node, _amount: float, kind: String) -> void:
	var first := not enemy.has_meta("relic_touched")
	enemy.set_meta("relic_touched", true)
	if has("whetstone") and first:
		Status.bleed(enemy, 2 * tier("whetstone"))
	if has("candle") and randf() < 0.1 * t("candle"):
		Status.burn(enemy, 4.0)
	if has("hood") and enemy.get("health") > 0.0 and enemy.get("health") < 0.15 * float(enemy.get("max_health")):
		var e3 := enemy as Node3D
		Fx.burst(e3, e3.global_position + Vector3(0, 1.2, 0), Color(0.9, 0.15, 0.2), 20, 6.0, 0.08, 0.4, false)
		Hit.deal(enemy, float(enemy.get("health")) + 1.0, e3.global_position, 0.0, Hit.RELIC)
		return
	if kind == Hit.PRIMARY:
		_primary_hits += 1
		if has("ballista") and _primary_hits % 7 == 0:
			_pierce_shot(DB.BASE_DAMAGE * 3.0 * t("ballista"), Color(0.75, 0.55, 0.3), 10.0)
		if has("sword") and randf() < 0.1:
			_pierce_shot(DB.BASE_DAMAGE * 2.0, Color(0.75, 0.9, 1.0), 4.0)


func on_kill(enemy: Node, center: Vector3, bleed: int, burning: bool) -> void:
	kills_this_era += 1
	if has("handbell"):
		for e in _enemies_near(center, 6.0):
			if e != enemy:
				Status.daze(e, 0.6 * t("handbell"))
		Fx.burst(player, center, Status.DAZE, 10, 5.0, 0.06, 0.3, false)
	if has("censer") and (bleed > 0 or burning):
		Vfx.smoke(player, center, Color(0.35, 0.42, 0.18), 10, 2.0, 1.4, 2.5)
		for e in _enemies_near(center, 4.0 * t("censer")):
			if e == enemy:
				continue
			if bleed > 0:
				Status.bleed(e, bleed)
			if burning:
				Status.burn(e, 4.0)
	if has("mail"):
		barrier = minf(barrier + 5.0 * t("mail"), 0.25 * float(player.get("max_health")))
		_barrier_idle = 0.0
	if has("black_death"):
		_heal(0.02 * float(player.get("max_health")))
	if has("rosary"):
		for a in get_tree().get_nodes_in_group("abilities"):
			if a.get("cooldown_left") != null and float(a.get("cooldown_left")) > 0.0:
				a.set("cooldown_left", maxf(float(a.get("cooldown_left")) - float(a.get("cooldown")) * 0.05 * t("rosary"), 0.0))


func on_ability_used(ability: Node) -> float:
	var mult := 1.0
	var ult := bool(ability.get("is_ultimate"))
	if has("dice") and randf() < 0.15 * t("dice"):
		mult = 0.0
		show_toast("Bone Dice", "%s is ready again" % String(ability.get("display_name")).capitalize(), DB.color("dice"), 1.5)
	if has("banner") and ult:
		_plant_banner()
	if has("drowned_bell") and (ult or _bell_t <= 0.0):
		_bell_t = 20.0
		_toll(player.global_position)
	return mult


func on_damage_taken(amount: float, from: Vector3) -> float:
	if has("hood"):
		amount *= 1.25
	var hp := float(player.get("health"))
	var max_hp := float(player.get("max_health"))
	if has("crown") and hp < 0.5 * max_hp:
		amount *= 0.85
	_since_hit = 0.0
	if has("chain"):
		_stored += amount
		_stored_t = 3.0
	var attacker := _attacker(from)
	if attacker:
		if has("crown"):
			Status.bleed(attacker, 3)
			Hit.deal(attacker, amount * 2.0 * t("crown"), player.global_position, 2.0, Hit.RELIC)
		if has("maiden"):
			Hit.deal(attacker, amount, player.global_position, 2.0, Hit.RELIC)
	if barrier > 0.0:
		var soak := minf(barrier, amount)
		barrier -= soak
		amount -= soak
		_barrier_idle = 0.0
	if has("martyr") and hp - amount <= 0.0:
		player.set("health", max_hp * 0.5)
		for e in _enemies_near(player.global_position, 12.0):
			Status.daze(e, 2.0)
		Vfx.shockwave(player, player.global_position + Vector3.UP, 12.0, 0.5, 0.08)
		Fx.burst(player, player.global_position + Vector3.UP, Color(1.0, 0.9, 0.6), 60, 10.0, 0.12, 0.8)
		Juice.hitstop(player, 0.08)
		remove("martyr")
		show_toast("Martyr's Reliquary shatters", "You live. Everything near you reels.", DB.color("martyr"), 3.0)
		return 0.0
	return amount


## Ringing the era's bell with daylight left (Sexton's Hourglass).
func on_bell_rung_early(seconds_skipped: float) -> void:
	if has("hourglass"):
		_hourglass = minf(0.02 * t("hourglass") * seconds_skipped / 10.0, 0.4)
		show_toast("Sexton's Hourglass", "+%d%% damage for the rest of the era" % roundi(_hourglass * 100.0), DB.color("hourglass"))


# --- Every frame -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_since_hit += delta
	_barrier_idle += delta
	_stored_t -= delta
	if _stored_t <= 0.0:
		_stored = 0.0
	_bell_t = maxf(_bell_t - delta, 0.0)
	if _barrier_idle > 3.0:
		barrier = maxf(barrier - 2.0 * delta, 0.0)
	# Movement speed (Cockerel's Feather in the morning, Iron Maiden).
	if _base.has("walk_speed"):
		var sm := 1.0
		if has("cockerel") and _morning():
			sm *= 1.0 + 0.2 * t("cockerel")
		if has("maiden"):
			sm *= 0.85
		player.set("walk_speed", _base["walk_speed"] * sm)
		player.set("sprint_speed", _base["sprint_speed"] * sm)
	# Iron Spurs: a slide or wall run that ends arms 3 strong primary hits.
	var trick := bool(player.get("sliding")) or bool(player.get("on_wall"))
	if has("spurs") and _was_trick and not trick:
		_spur_charges = 3
	_was_trick = trick
	if has("flask") and not has("black_death") and _since_hit > 4.0:
		_heal(0.04 * t("flask") * float(player.get("max_health")) * delta)
	if has("falcon"):
		_falcon_t -= delta
		if _falcon_t <= 0.0:
			_falcon_t = 6.0 if _falcon() else 0.5
	_update_banners(delta)
	_update_ui(delta)


func _heal(amount: float) -> void:
	var hp := float(player.get("health"))
	var max_hp := float(player.get("max_health"))
	if hp >= max_hp or hp <= 0.0:
		return
	player.set("health", minf(hp + amount, max_hp))
	if player.has_signal("health_changed"):
		player.emit_signal("health_changed", player.get("health"), max_hp)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _enemies_near(pos: Vector3, radius: float) -> Array:
	var out: Array = []
	for e in get_tree().get_nodes_in_group("enemies"):
		var e3 := e as Node3D
		if e3 and is_instance_valid(e3) and not (e3.has_method("is_dead") and e3.call("is_dead")):
			if (e3.global_position + Vector3(0, 1.0, 0)).distance_to(pos) <= radius:
				out.append(e3)
	return out


## The enemy that just hurt the player (closest to where the hit came from).
func _attacker(from: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := 4.0
	for e in get_tree().get_nodes_in_group("enemies"):
		var e3 := e as Node3D
		if e3 and is_instance_valid(e3):
			var d := e3.global_position.distance_to(from)
			if d < best_d:
				best_d = d
				best = e3
	if best == null:
		# A bolt from range: the hit came from the bolt, so blame the nearest enemy in front.
		return null
	return best


# --- Relic actions -----------------------------------------------------------

func _camera() -> Camera3D:
	return get_viewport().get_camera_3d()


## A bolt/wave from the eye along the aim: damages everything on the line (Ballista Bolt,
## Sword in the Stone).
func _pierce_shot(damage: float, color: Color, knockback: float) -> void:
	var cam := _camera()
	if cam == null:
		return
	var origin := cam.global_position
	var dir := -cam.global_transform.basis.z
	var length := 60.0
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * length, L.PHYS_WORLD)
	var wall := player.get_world_3d().direct_space_state.intersect_ray(q)
	if not wall.is_empty():
		length = origin.distance_to(wall.position)
	for e in get_tree().get_nodes_in_group("enemies"):
		var e3 := e as Node3D
		if e3 == null or not is_instance_valid(e3):
			continue
		var c := e3.global_position + Vector3(0, 1.0, 0)
		var along := (c - origin).dot(dir)
		if along < 0.0 or along > length:
			continue
		if (origin + dir * along).distance_to(c) < 1.3:
			Hit.deal(e3, damage, origin, knockback, Hit.RELIC)
	_tracer(origin + dir * 1.2 - cam.global_transform.basis.y * 0.25, origin + dir * length, color)


func _tracer(a: Vector3, b: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.06
	mesh.bottom_radius = 0.06
	mesh.height = a.distance_to(b)
	mi.mesh = mesh
	mi.material_override = Vfx.energy_mat(color, 3.0, 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player.get_parent().add_child(mi)
	mi.global_position = (a + b) * 0.5
	mi.look_at(b, Vector3.UP if absf((b - a).normalized().y) < 0.95 else Vector3.RIGHT)
	mi.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3(0.05, 1.0, 0.05), 0.25)
	tw.tween_callback(mi.queue_free)
	Fx.burst(player, b, color, 10, 5.0, 0.06, 0.3, false)


## Falconer's Glove: dive at the enemy nearest the crosshair. Returns false if none.
func _falcon() -> bool:
	var cam := _camera()
	if cam == null:
		return false
	var fwd := -cam.global_transform.basis.z
	var best: Node3D = null
	var best_dot := cos(deg_to_rad(25.0))
	for e in _enemies_near(cam.global_position, 40.0):
		var d: float = ((e as Node3D).global_position + Vector3.UP - cam.global_position).normalized().dot(fwd)
		if d > best_dot:
			best_dot = d
			best = e
	if best == null:
		return false
	var bird := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.9, 0.5, 0.25)
	bird.mesh = prism
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.18, 0.12)
	bird.material_override = mat
	player.get_parent().add_child(bird)
	var target := best.global_position + Vector3(0, 1.2, 0)
	bird.global_position = target + (cam.global_position - target).normalized() * 3.0 + Vector3(0, 9.0, 0)
	bird.look_at(target)
	var tw := bird.create_tween()
	tw.tween_property(bird, "global_position", target, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		if is_instance_valid(best):
			best.set_meta("falcon_mark", _now() + 4.0)
			Hit.deal(best, DB.BASE_DAMAGE * 2.5 * t("falcon"), bird.global_position, 3.0, Hit.RELIC)
		Fx.burst(player, target, Color(0.9, 0.8, 0.6), 14, 6.0, 0.07, 0.35, false)
		bird.queue_free())
	return true


func _plant_banner() -> void:
	var root := Node3D.new()
	player.get_parent().add_child(root)
	root.global_position = player.global_position
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.05
	pm.bottom_radius = 0.06
	pm.height = 3.2
	pole.mesh = pm
	pole.position.y = 1.6
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.3, 0.2, 0.12)
	pole.material_override = wood
	root.add_child(pole)
	var cloth := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.9, 1.2, 0.03)
	cloth.mesh = cm
	cloth.position = Vector3(0.48, 2.5, 0)
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.6, 0.08, 0.08)
	red.emission_enabled = true
	red.emission = Color(0.8, 0.1, 0.05)
	red.emission_energy_multiplier = 0.6
	cloth.material_override = red
	root.add_child(cloth)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 7.8
	tm.outer_radius = 8.0
	ring.mesh = tm
	ring.position.y = 0.15
	ring.material_override = Vfx.energy_mat(Color(1.0, 0.35, 0.2), 1.5, 0.3)
	root.add_child(ring)
	_banners.append({"node": root, "left": 10.0})
	Fx.burst(player, root.global_position + Vector3.UP, Color(1.0, 0.4, 0.2), 30, 6.0, 0.08, 0.5)


func _update_banners(delta: float) -> void:
	_in_banner = false
	for b in _banners.duplicate():
		b["left"] -= delta
		var n: Node3D = b["node"]
		if b["left"] <= 0.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			_banners.erase(b)
			continue
		if Vector2(n.global_position.x - player.global_position.x, n.global_position.z - player.global_position.z).length() <= 8.0:
			_in_banner = true
	# Attack speed: any weapon on the player with an `attack_speed` stat (the primary).
	var aspd := 1.0
	if has("bracer"):
		aspd += 0.15 * t("bracer")
	if _in_banner:
		aspd += 0.25 * t("banner")
	for n in player.get_children():
		if n.get("attack_speed") != null:
			n.set("attack_speed", aspd)


## Bell of the Drowned: a ring of sound that hurts and Dazes.
func _toll(pos: Vector3) -> void:
	Sfx.play_3d(player, TOLL_SOUND, pos, -8.0, 0.05)
	Vfx.shockwave(player, pos + Vector3.UP, 10.0, 0.5, 0.06)
	Fx.burst(player, pos + Vector3.UP, Color(0.55, 0.8, 1.0), 40, 12.0, 0.08, 0.5)
	for e in _enemies_near(pos, 10.0):
		Status.daze(e, 1.5)
		Hit.deal(e, DB.BASE_DAMAGE * 4.0 * t("drowned_bell"), pos, 8.0, Hit.RELIC)


# --- UI ----------------------------------------------------------------------

func show_toast(title: String, line: String, color := Color(0.95, 0.85, 0.55), seconds := 4.0) -> void:
	if _toast == null:
		return
	_toast.text = "%s\n%s" % [title, line]
	_toast.add_theme_color_override("font_color", color)
	_toast_t = seconds


func _build_ui() -> void:
	# The relic row, barrier and Tab list are drawn by the player HUD (scripts/ui/hud.gd);
	# the bag only shows its pickup toasts.
	_ui = CanvasLayer.new()
	_ui.layer = 8
	add_child(_ui)
	_toast = _label(22, Color(0.95, 0.85, 0.55))
	_toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)  # just above the ability bar
	_toast.offset_left = -500.0
	_toast.offset_right = 500.0
	_toast.offset_top = -215.0
	_toast.offset_bottom = -140.0
	_toast.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(l)
	return l


func _refresh_ui() -> void:
	pass  # the HUD listens to `changed`


func _update_ui(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast.modulate.a = clampf(_toast_t / 0.6, 0.0, 1.0)
	else:
		_toast.text = ""
