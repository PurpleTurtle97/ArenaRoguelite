extends Node3D
const L = preload("res://scripts/core/layers.gd")
## Builds one procedural floor of the Collector's Labyrinth: gallery rooms on a grid,
## joined by corridors, dressed as "The Marble Hall". Picks a start room, puts the
## vault (exit) in the room furthest away and hides the Curator's Keys in rooms spread
## around the map. Also answers "which way do I walk to reach X?" for enemies.
##
## Grid: cell (x, y) is centred at world (x * CELL, 0, y * CELL). Grid y runs along +Z.

const Style = preload("res://scripts/dungeon/gallery_style.gd")
const KeyPickup = preload("res://scripts/dungeon/key_pickup.gd")
const VaultDoor = preload("res://scripts/dungeon/vault_door.gd")
const Chest = preload("res://scripts/dungeon/chest.gd")

const CELL := 28.0
const GRID := 6
const WALL := 0.5
const CORRIDOR_HALF := 2.5
const CORRIDOR_HEIGHT := 5.0
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

## cell -> {center: Vector3, hw: float, hd: float, height: float, links: Array[Vector2i]}
var rooms := {}
var start_cell := Vector2i.ZERO
var exit_cell := Vector2i.ZERO
var key_cells: Array[Vector2i] = []
var keys: Array[Node3D] = []
var chest_cells: Array[Vector2i] = []
var chests: Array[Node3D] = []
var vault: Node3D
var vault_wall := Vector2i(0, -1)

var _rng := RandomNumberGenerator.new()
var _body: StaticBody3D
var _dist_cache := {}
var _dist_cache_frame := -1


func generate(seed: int, room_count: int, key_count := 2, chest_count := 2) -> void:
	_rng.seed = seed
	for c in get_children():
		c.queue_free()
	rooms.clear()
	key_cells.clear()
	keys.clear()
	chest_cells.clear()
	chests.clear()
	_dist_cache.clear()

	_body = StaticBody3D.new()
	_body.name = "Geometry"
	_body.collision_layer = L.PHYS_WORLD
	_body.collision_mask = 0
	add_child(_body)

	_layout(room_count)
	_choose_objectives(key_count, chest_count)
	for cell in rooms:
		_build_room(cell)
	for cell in rooms:
		for other in rooms[cell]["links"]:
			if _cell_less(cell, other):
				_build_corridor(cell, other)
	_spawn_objectives()


# --- Layout -------------------------------------------------------------------

func _layout(room_count: int) -> void:
	var first := Vector2i(_rng.randi_range(1, GRID - 2), _rng.randi_range(1, GRID - 2))
	_add_room(first)
	var order: Array[Vector2i] = [first]
	var guard := 0
	while rooms.size() < room_count and guard < 500:
		guard += 1
		var from: Vector2i = order[_rng.randi() % order.size()]
		var dir: Vector2i = DIRS[_rng.randi() % 4]
		var to := from + dir
		if to.x < 0 or to.y < 0 or to.x >= GRID or to.y >= GRID or rooms.has(to):
			continue
		_add_room(to)
		order.append(to)
		_link(from, to)
	# A few extra connections so the map has loops, not just dead ends.
	for cell in rooms:
		for dir in [Vector2i(1, 0), Vector2i(0, 1)]:
			var other: Vector2i = cell + dir
			if rooms.has(other) and not rooms[cell]["links"].has(other) and _rng.randf() < 0.25:
				_link(cell, other)


func _add_room(cell: Vector2i) -> void:
	var big := _rng.randf() < 0.3
	rooms[cell] = {
		"center": Vector3(cell.x * CELL, 0.0, cell.y * CELL),
		"hw": float(_rng.randi_range(9, 11) if big else _rng.randi_range(6, 9)),
		"hd": float(_rng.randi_range(9, 11) if big else _rng.randi_range(6, 9)),
		"height": 9.5 if big else _rng.randf_range(7.0, 8.5),
		"links": [] as Array[Vector2i],
	}


func _link(a: Vector2i, b: Vector2i) -> void:
	rooms[a]["links"].append(b)
	rooms[b]["links"].append(a)


func _cell_less(a: Vector2i, b: Vector2i) -> bool:
	return a.x < b.x or (a.x == b.x and a.y < b.y)


# --- Geometry -----------------------------------------------------------------

func _box(size: Vector3, pos: Vector3, material: String, collide := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = Style.mat(material)
	mi.position = pos
	_body.add_child(mi)
	if collide:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		shape.position = pos
		_body.add_child(shape)
	return mi


func _cylinder(radius: float, height: float, pos: Vector3, material: String, collide := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	mi.mesh = mesh
	mi.material_override = Style.mat(material)
	mi.position = pos
	_body.add_child(mi)
	if collide:
		var shape := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = height
		shape.shape = cyl
		shape.position = pos
		_body.add_child(shape)
	return mi


func _light(pos: Vector3, color: Color, energy: float, range: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range
	l.omni_attenuation = 1.2
	add_child(l)
	return l


func _build_room(cell: Vector2i) -> void:
	var r: Dictionary = rooms[cell]
	var c: Vector3 = r["center"]
	var hw: float = r["hw"]
	var hd: float = r["hd"]
	var h: float = r["height"]

	_box(Vector3(hw * 2.0 + WALL * 2.0, 0.4, hd * 2.0 + WALL * 2.0), c + Vector3(0, -0.2, 0), "floor")
	_box(Vector3(hw * 2.0 + WALL * 2.0, 0.4, hd * 2.0 + WALL * 2.0), c + Vector3(0, h + 0.2, 0), "ceiling")

	# Walls: north, east, south, west. Each has a doorway if linked that way.
	for i in 4:
		var dir: Vector2i = DIRS[i]
		var has_door: bool = r["links"].has(cell + dir)
		_build_wall(c, hw, hd, h, dir, has_door)

	# Marble columns in the corners.
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var p := c + Vector3(sx * (hw - 0.6), h * 0.5, sz * (hd - 0.6))
			_cylinder(0.45, h, p, "marble")
			_box(Vector3(1.2, 0.35, 1.2), Vector3(p.x, h - 0.18, p.z), "gold", false)
			_box(Vector3(1.2, 0.35, 1.2), Vector3(p.x, 0.18, p.z), "dark_marble", false)

	# Chandelier and its light.
	var chandelier_y := h - 1.6
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.05
	ring.mesh = torus
	ring.material_override = Style.mat("gold")
	ring.position = c + Vector3(0, chandelier_y, 0)
	_body.add_child(ring)
	for k in 6:
		var a := k * TAU / 6.0
		var lamp := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.11
		sphere.height = 0.22
		lamp.mesh = sphere
		lamp.material_override = Style.mat("lamp")
		lamp.position = c + Vector3(cos(a) * 0.98, chandelier_y + 0.15, sin(a) * 0.98)
		_body.add_child(lamp)
	_box(Vector3(0.06, 1.6, 0.06), c + Vector3(0, h - 0.8, 0), "gold", false)
	_light(c + Vector3(0, chandelier_y - 0.3, 0), Style.WARM_LIGHT, 2.2, maxf(hw, hd) * 1.7)

	_dress_room(cell)


func _build_wall(c: Vector3, hw: float, hd: float, h: float, dir: Vector2i, has_door: bool) -> void:
	# Wall runs along `along` (unit X or Z) at distance `dist` from the centre, facing inward.
	var along_x := dir.y != 0
	var half_len := (hw if along_x else hd) + WALL
	var dist := (hd if along_x else hw) + WALL * 0.5
	var normal := Vector3(dir.x, 0, dir.y)
	var segments: Array = []  # [from, to] along the wall
	if has_door:
		segments = [[-half_len, -CORRIDOR_HALF], [CORRIDOR_HALF, half_len]]
		# Lintel above the doorway.
		var lintel_h := h - CORRIDOR_HEIGHT
		var lp := c + normal * dist + Vector3(0, CORRIDOR_HEIGHT + lintel_h * 0.5, 0)
		var lsize := Vector3(CORRIDOR_HALF * 2.0, lintel_h, WALL) if along_x else Vector3(WALL, lintel_h, CORRIDOR_HALF * 2.0)
		_box(lsize, lp, "wall")
		# Gilded door frame.
		var inner := c + normal * (dist - WALL * 0.5 - 0.05)
		for s in [-1, 1]:
			var off := Vector3(s * (CORRIDOR_HALF + 0.15), CORRIDOR_HEIGHT * 0.5, 0) if along_x else Vector3(0, CORRIDOR_HEIGHT * 0.5, s * (CORRIDOR_HALF + 0.15))
			var fsize := Vector3(0.3, CORRIDOR_HEIGHT, 0.15) if along_x else Vector3(0.15, CORRIDOR_HEIGHT, 0.3)
			_box(fsize, inner + off, "gold", false)
		var tsize := Vector3(CORRIDOR_HALF * 2.0 + 0.6, 0.3, 0.15) if along_x else Vector3(0.15, 0.3, CORRIDOR_HALF * 2.0 + 0.6)
		_box(tsize, inner + Vector3(0, CORRIDOR_HEIGHT + 0.15, 0), "gold", false)
	else:
		segments = [[-half_len, half_len]]

	for seg in segments:
		var a: float = seg[0]
		var b: float = seg[1]
		var mid := (a + b) * 0.5
		var length := b - a
		var offset := Vector3(mid, 0, 0) if along_x else Vector3(0, 0, mid)
		var base := c + normal * dist + offset
		var size := Vector3(length, h, WALL) if along_x else Vector3(WALL, h, length)
		_box(size, base + Vector3(0, h * 0.5, 0), "wall")
		# Wood panelling, gold rail and crown trim on the inside face.
		var face := c + normal * (dist - WALL * 0.5) + offset
		var deco_len := length
		var panel := Vector3(deco_len, 1.2, 0.12) if along_x else Vector3(0.12, 1.2, deco_len)
		_box(panel, face - normal * 0.06 + Vector3(0, 0.6, 0), "wood", false)
		var rail := Vector3(deco_len, 0.08, 0.18) if along_x else Vector3(0.18, 0.08, deco_len)
		_box(rail, face - normal * 0.09 + Vector3(0, 1.24, 0), "gold", false)
		var crown := Vector3(deco_len, 0.25, 0.25) if along_x else Vector3(0.25, 0.25, deco_len)
		_box(crown, face - normal * 0.12 + Vector3(0, h - 0.13, 0), "gold", false)


func _build_corridor(a: Vector2i, b: Vector2i) -> void:
	var ra: Dictionary = rooms[a]
	var rb: Dictionary = rooms[b]
	var dir := b - a
	var along_x := dir.x != 0
	var ca: Vector3 = ra["center"]
	var cb: Vector3 = rb["center"]
	var start := ca + Vector3(dir.x * (ra["hw"] + WALL), 0, dir.y * (ra["hd"] + WALL))
	var end := cb - Vector3(dir.x * (rb["hw"] + WALL), 0, dir.y * (rb["hd"] + WALL))
	var mid := (start + end) * 0.5
	var length := start.distance_to(end)
	if length < 0.01:
		return
	var w := CORRIDOR_HALF * 2.0
	var floor_size := Vector3(length, 0.4, w + WALL * 2.0) if along_x else Vector3(w + WALL * 2.0, 0.4, length)
	_box(floor_size, mid + Vector3(0, -0.2, 0), "dark_marble")
	_box(floor_size, mid + Vector3(0, CORRIDOR_HEIGHT + 0.2, 0), "ceiling")
	var side := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
	for s in [-1, 1]:
		var wsize := Vector3(length, CORRIDOR_HEIGHT, WALL) if along_x else Vector3(WALL, CORRIDOR_HEIGHT, length)
		var wp: Vector3 = mid + side * s * (CORRIDOR_HALF + WALL * 0.5) + Vector3(0, CORRIDOR_HEIGHT * 0.5, 0)
		_box(wsize, wp, "wood")
		var rail := Vector3(length, 0.08, 0.12) if along_x else Vector3(0.12, 0.08, length)
		_box(rail, mid + side * s * (CORRIDOR_HALF - 0.06) + Vector3(0, 3.6, 0), "gold", false)
	# Two small lamps along the corridor.
	_light(mid + Vector3(0, CORRIDOR_HEIGHT - 0.8, 0), Style.WARM_LIGHT, 0.9, 9.0)
	var lamp := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.18
	sphere.height = 0.36
	lamp.mesh = sphere
	lamp.material_override = Style.mat("lamp")
	lamp.position = mid + Vector3(0, CORRIDOR_HEIGHT - 0.4, 0)
	_body.add_child(lamp)


# --- Dressing: paintings, pedestals, ropes --------------------------------------

func _dress_room(cell: Vector2i) -> void:
	var r: Dictionary = rooms[cell]
	var c: Vector3 = r["center"]
	var spots := 0
	for i in 4:
		var dir: Vector2i = DIRS[i]
		var along_x := dir.y != 0
		var normal := Vector3(dir.x, 0, dir.y)
		var half_len: float = (r["hw"] if along_x else r["hd"]) - 1.8
		var dist: float = r["hd"] if along_x else r["hw"]
		var has_door: bool = r["links"].has(cell + dir)
		var is_vault_wall := cell == exit_cell and dir == vault_wall
		for slot in [-0.55, 0.55]:
			var t: float = slot * half_len
			if has_door and absf(t) < CORRIDOR_HALF + 1.8:
				continue
			if absf(t) < 1.0 or (is_vault_wall and absf(t) < 4.5):
				continue
			var offset := Vector3(t, 0, 0) if along_x else Vector3(0, 0, t)
			var wall_point := c + normal * dist + offset
			var roll := _rng.randf()
			if roll < 0.55:
				_painting(wall_point, normal, along_x)
			elif roll < 0.9:
				_pedestal(wall_point - normal * 1.6, spots < 2)
				spots += 1
	# Something on the middle of each wall without a door (a big painting).
	for i in 4:
		var dir: Vector2i = DIRS[i]
		if r["links"].has(cell + dir) or (cell == exit_cell and dir == vault_wall):
			continue
		var along_x := dir.y != 0
		var normal := Vector3(dir.x, 0, dir.y)
		var dist: float = r["hd"] if along_x else r["hw"]
		if _rng.randf() < 0.6:
			_painting(c + normal * dist, normal, along_x, true)


func _painting(wall_point: Vector3, normal: Vector3, along_x: bool, big := false) -> void:
	var w := _rng.randf_range(2.6, 3.6) if big else _rng.randf_range(1.4, 2.2)
	var h := w * _rng.randf_range(0.65, 0.85)
	var y := 1.6 + h * 0.5 + 0.4
	var p := wall_point - normal * 0.08 + Vector3(0, y, 0)
	var frame := Vector3(w + 0.3, h + 0.3, 0.1) if along_x else Vector3(0.1, h + 0.3, w + 0.3)
	_box(frame, p, "gold", false)
	var canvas := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, 0.04) if along_x else Vector3(0.04, h, w)
	canvas.mesh = mesh
	canvas.material_override = Style.painting(_rng.randi())
	canvas.position = p - normal * 0.05
	_body.add_child(canvas)
	# Little picture lamp above.
	var lamp := Vector3(0.6, 0.06, 0.18) if along_x else Vector3(0.18, 0.06, 0.6)
	_box(lamp, p + Vector3(0, h * 0.5 + 0.3, 0) - normal * 0.12, "lamp", false)


func _pedestal(pos: Vector3, spotlight: bool) -> void:
	_box(Vector3(0.9, 1.1, 0.9), pos + Vector3(0, 0.55, 0), "marble")
	_box(Vector3(1.05, 0.12, 1.05), pos + Vector3(0, 1.12, 0), "gold", false)
	var kind := _rng.randi() % 3
	var top := pos + Vector3(0, 1.18, 0)
	match kind:
		0:  # bust
			_box(Vector3(0.4, 0.15, 0.3), top + Vector3(0, 0.08, 0), "dark_marble", false)
			var head := MeshInstance3D.new()
			var s := SphereMesh.new()
			s.radius = 0.2
			s.height = 0.5
			head.mesh = s
			head.material_override = Style.mat("marble")
			head.position = top + Vector3(0, 0.42, 0)
			_body.add_child(head)
		1:  # urn
			var urn := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.22
			cyl.bottom_radius = 0.14
			cyl.height = 0.6
			urn.mesh = cyl
			urn.material_override = Style.mat("dark_marble")
			urn.position = top + Vector3(0, 0.3, 0)
			_body.add_child(urn)
			var band := MeshInstance3D.new()
			var t := TorusMesh.new()
			t.inner_radius = 0.19
			t.outer_radius = 0.24
			band.mesh = t
			band.material_override = Style.mat("gold")
			band.position = top + Vector3(0, 0.42, 0)
			_body.add_child(band)
		_:  # golden orb
			var orb := MeshInstance3D.new()
			var s2 := SphereMesh.new()
			s2.radius = 0.25
			s2.height = 0.5
			orb.mesh = s2
			orb.material_override = Style.mat("gold")
			orb.position = top + Vector3(0, 0.27, 0)
			_body.add_child(orb)
	if spotlight:
		var spot := SpotLight3D.new()
		spot.light_color = Style.WARM_LIGHT
		spot.light_energy = 5.0
		spot.spot_range = 7.0
		spot.spot_angle = 18.0
		spot.position = pos + Vector3(0, 5.5, 0)
		spot.rotation.x = -PI * 0.5
		add_child(spot)


# --- Objectives -----------------------------------------------------------------

func _choose_objectives(key_count: int, chest_count: int) -> void:
	var cells: Array = rooms.keys()
	start_cell = cells[_rng.randi() % cells.size()]
	var from_start := graph_distances(start_cell)
	exit_cell = start_cell
	for cell in cells:
		if from_start[cell] > from_start[exit_cell]:
			exit_cell = cell

	# Keys: spread out (each as far as possible from start, exit and the other keys).
	var taken: Array[Vector2i] = [start_cell, exit_cell]
	var dist_maps := {start_cell: from_start, exit_cell: graph_distances(exit_cell)}
	for k in key_count:
		var best := Vector2i(-1, -1)
		var best_score := -1.0
		for cell in cells:
			if taken.has(cell):
				continue
			var score := 1e9
			for t in taken:
				score = minf(score, dist_maps[t][cell])
			score += _rng.randf() * 0.5
			if score > best_score:
				best_score = score
				best = cell
		if best.x < 0:
			best = start_cell  # tiny map: put it in the start room
		taken.append(best)
		dist_maps[best] = graph_distances(best)
		key_cells.append(best)

	# Chests: in other rooms (not the start), preferring rooms without a key.
	var spare: Array = cells.filter(func(c): return c != start_cell and c != exit_cell and not key_cells.has(c))
	if spare.size() < chest_count:
		spare = cells.filter(func(c): return c != start_cell)
	spare.shuffle()
	for i in mini(chest_count, spare.size()):
		chest_cells.append(spare[i])

	# Vault: on a wall of the exit room with no doorway, opposite the way in if possible.
	var er: Dictionary = rooms[exit_cell]
	var entry: Vector2i = er["links"][0] - exit_cell if er["links"].size() > 0 else DIRS[0]
	var options: Array[Vector2i] = []
	for d in DIRS:
		if not er["links"].has(exit_cell + d):
			options.append(d)
	vault_wall = DIRS[0]
	if options.has(-entry):
		vault_wall = -entry
	elif options.size() > 0:
		vault_wall = options[0]


func _spawn_objectives() -> void:
	for k in key_cells.size():
		var key := KeyPickup.new()
		key.name = "Key%d" % k
		add_child(key)
		var r: Dictionary = rooms[key_cells[k]]
		key.position = r["center"] + Vector3(_rng.randf_range(-1.5, 1.5), 0, _rng.randf_range(-1.5, 1.5))
		keys.append(key)
	for i in chest_cells.size():
		var r: Dictionary = rooms[chest_cells[i]]
		var chest := Chest.new()
		chest.name = "Chest%d" % i
		add_child(chest)
		var corner := Vector3((r["hw"] - 3.0) * (1 if _rng.randf() < 0.5 else -1), 0, (r["hd"] - 3.0) * (1 if _rng.randf() < 0.5 else -1))
		chest.position = r["center"] + corner
		chest.basis = Basis.looking_at(-corner.normalized(), Vector3.UP)  # front toward the room centre
		chests.append(chest)
	var er: Dictionary = rooms[exit_cell]
	vault = VaultDoor.new()
	vault.name = "Vault"
	var normal := Vector3(vault_wall.x, 0, vault_wall.y)
	var dist: float = er["hd"] if vault_wall.y != 0 else er["hw"]
	vault.position = er["center"] + normal * (dist - 0.05)
	vault.basis = Basis.looking_at(-normal, Vector3.UP)  # its front (-Z) faces into the room
	add_child(vault)  # placed before entering the tree so its moving doors start in the right spot


## Where the player starts, and which way they face (toward a doorway).
func start_transform() -> Transform3D:
	var r: Dictionary = rooms[start_cell]
	var pos: Vector3 = r["center"] + Vector3(0, 0.1, 0)
	var look := Vector3(0, 0, -1)
	if r["links"].size() > 0:
		var d: Vector2i = r["links"][0] - start_cell
		look = Vector3(d.x, 0, d.y)
	return Transform3D(Basis.looking_at(look, Vector3.UP), pos)


# --- Queries for enemies and the director -----------------------------------------

func cell_of(pos: Vector3) -> Vector2i:
	return Vector2i(roundi(pos.x / CELL), roundi(pos.z / CELL))


## Steps between rooms (through corridors) from `from` to every room.
func graph_distances(from: Vector2i) -> Dictionary:
	var dist := {from: 0}
	var queue: Array[Vector2i] = [from]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for n in rooms[cur]["links"]:
			if not dist.has(n):
				dist[n] = dist[cur] + 1
				queue.append(n)
	return dist


func _distances_to(target: Vector2i) -> Dictionary:
	var frame := Engine.get_physics_frames()
	if frame != _dist_cache_frame:
		_dist_cache.clear()
		_dist_cache_frame = frame
	if not _dist_cache.has(target):
		_dist_cache[target] = graph_distances(target)
	return _dist_cache[target]


## The point to walk toward (ignore its height) to get from `from` toward `to`
## through the rooms and corridors.
func next_waypoint(from: Vector3, to: Vector3) -> Vector3:
	var fc := cell_of(from)
	var tc := cell_of(to)
	if fc == tc or not rooms.has(fc) or not rooms.has(tc):
		return to
	var dist := _distances_to(tc)
	if not dist.has(fc):
		return to
	var next := fc
	for n in rooms[fc]["links"]:
		if dist.has(n) and dist[n] < dist[next]:
			next = n
	if next == fc:
		return to
	var r: Dictionary = rooms[fc]
	var c: Vector3 = r["center"]
	var dir := next - fc
	var local := from - c
	var inside: bool = absf(local.x) < r["hw"] and absf(local.z) < r["hd"]
	var next_door := _door_point(next, -dir)  # just inside the next room
	if inside:
		var lateral := absf(local.z) if dir.x != 0 else absf(local.x)
		if lateral > 1.6:
			return _door_point(fc, dir)  # line up with the doorway first
		return next_door
	# In a corridor belonging to this cell: which one?
	var in_dir := Vector2i(int(signf(local.x)), 0) if absf(local.x) >= r["hw"] else Vector2i(0, int(signf(local.z)))
	if in_dir == dir:
		return next_door
	return _door_point(fc, in_dir)  # come back into the room first


func _door_point(cell: Vector2i, dir: Vector2i) -> Vector3:
	var r: Dictionary = rooms[cell]
	return r["center"] + Vector3(dir.x * (r["hw"] - 1.5), 0, dir.y * (r["hd"] - 1.5))


func random_point_in_room(cell: Vector2i, margin := 2.5) -> Vector3:
	var r: Dictionary = rooms[cell]
	return r["center"] + Vector3(randf_range(-r["hw"] + margin, r["hw"] - margin), 0, randf_range(-r["hd"] + margin, r["hd"] - margin))


func room_ceiling(pos: Vector3) -> float:
	var cell := cell_of(pos)
	if not rooms.has(cell):
		return CORRIDOR_HEIGHT
	var r: Dictionary = rooms[cell]
	var local := pos - (r["center"] as Vector3)
	if absf(local.x) < r["hw"] and absf(local.z) < r["hd"]:
		return r["height"]
	return CORRIDOR_HEIGHT
