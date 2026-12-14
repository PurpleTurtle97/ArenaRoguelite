extends RefCounted
## The magneto-ninja's skill trees. Each level-up offers 3 of these as cards.
##   tier 1: small upgrades, always available
##   tier 2: mid-tier, need 2 picks in that branch first
##   tier 3: keystone (changes how the ability works), needs 4 picks in that branch
## apply() makes the change; progression.gd resets everything for a new run.

const Magnetized = preload("res://scripts/weapons/magnetized.gd")

const BRANCHES := {
	"barrage": {"name": "BARRAGE", "color": Color(0.75, 0.55, 1.0), "about": "the magnet balls"},
	"field": {"name": "FIELD", "color": Color(0.45, 0.75, 1.0), "about": "Magnetize"},
	"control": {"name": "CONTROL", "color": Color(1.0, 0.6, 0.35), "about": "Magnetized crowd control"},
}

const TIER_NEEDS := {1: 0, 2: 2, 3: 4}

const ALL := [
	# --- Barrage ---------------------------------------------------------------
	{"id": "rapid", "branch": "barrage", "tier": 1, "max": 3, "name": "Rapid Fire", "desc": "Fire 15% faster"},
	{"id": "heavy", "branch": "barrage", "tier": 1, "max": 3, "name": "Heavy Spheres", "desc": "Balls hit 15% harder"},
	{"id": "snapback", "branch": "barrage", "tier": 1, "max": 2, "name": "Snapback", "desc": "Balls fly home 30% faster"},
	{"id": "rebound", "branch": "barrage", "tier": 1, "max": 2, "name": "Rebound Edge", "desc": "Returning balls hit 50% harder"},
	{"id": "ricochet", "branch": "barrage", "tier": 2, "max": 2, "name": "Ricochet", "desc": "A ball that hits an enemy bounces on to the next one"},
	{"id": "pierce", "branch": "barrage", "tier": 2, "max": 1, "name": "Pierce", "desc": "Balls pass straight through the first enemy they hit"},
	{"id": "fourth", "branch": "barrage", "tier": 2, "max": 1, "name": "Spare Sphere", "desc": "+1 ball"},
	{"id": "satellites", "branch": "barrage", "tier": 3, "max": 1, "name": "SATELLITES", "desc": "Loaded balls orbit you, shredding anything they touch. You fire them from orbit"},
	# --- Field -----------------------------------------------------------------
	{"id": "wide", "branch": "field", "tier": 1, "max": 2, "name": "Wide Field", "desc": "Magnetize is 20% bigger"},
	{"id": "linger", "branch": "field", "tier": 1, "max": 2, "name": "Lingering Charge", "desc": "Magnetize lasts 2 s longer"},
	{"id": "quick", "branch": "field", "tier": 1, "max": 3, "name": "Quick Charge", "desc": "Magnetize recharges 15% faster"},
	{"id": "grip", "branch": "field", "tier": 1, "max": 2, "name": "Iron Grip", "desc": "Magnetize pulls 30% harder"},
	{"id": "overload", "branch": "field", "tier": 2, "max": 2, "name": "Overload", "desc": "+15 burst damage per ball held inside"},
	{"id": "reflect", "branch": "field", "tier": 2, "max": 1, "name": "Reflection", "desc": "Swallowed bolts are fired back at enemies when it bursts"},
	{"id": "refund", "branch": "field", "tier": 2, "max": 1, "name": "Feedback", "desc": "Each kill inside the field takes 1.5 s off the cooldown"},
	{"id": "singularity", "branch": "field", "tier": 3, "max": 1, "name": "SINGULARITY", "desc": "The burst leaves a smaller orb behind that drags in the survivors and bursts again"},
	# --- Control ---------------------------------------------------------------
	{"id": "lasting", "branch": "control", "tier": 1, "max": 2, "name": "Lasting Charge", "desc": "Magnetized stacks last 2 s longer"},
	{"id": "drag", "branch": "control", "tier": 1, "max": 2, "name": "Drag", "desc": "Each Magnetized stack slows the enemy 8%"},
	{"id": "polar", "branch": "control", "tier": 1, "max": 2, "name": "Polar Pull", "desc": "Magnetize pulls Magnetized enemies 25% harder per stack"},
	{"id": "lock", "branch": "control", "tier": 2, "max": 1, "name": "Lodestone Lock", "desc": "Reaching max stacks roots the enemy for 1 s"},
	{"id": "attraction", "branch": "control", "tier": 2, "max": 1, "name": "Attraction", "desc": "Magnetized enemies drift toward each other"},
	{"id": "deep", "branch": "control", "tier": 2, "max": 1, "name": "Deep Charge", "desc": "+1 max Magnetized stack"},
	{"id": "shredder", "branch": "control", "tier": 3, "max": 1, "name": "SHREDDER", "desc": "Magnetize spins 2 more blades, and every blade hit adds a Magnetized stack"},
	{"id": "vortex", "branch": "control", "tier": 3, "max": 1, "name": "VORTEX", "desc": "Hitting an enemy at max stacks makes it a vortex: every Magnetized enemy nearby is sucked in, then it pops"},
]


static func by_id(id: String) -> Dictionary:
	for u in ALL:
		if u["id"] == id:
			return u
	return {}


static func apply(id: String, player: Node) -> void:
	var g = player.get_node("Gauntlet")
	var m = player.get_node("Magnetize")
	match id:
		"rapid": g.fire_interval *= 0.85
		"heavy": g.ball_damage *= 1.15
		"snapback": g.return_speed_mult *= 1.3
		"rebound": g.return_damage *= 1.5
		"ricochet": g.ricochet += 1
		"pierce": g.pierce += 1
		"fourth": g.call("set_slot_count", g.slot_count + 1)
		"satellites": g.call("enable_satellites")
		"wide": m.radius *= 1.2
		"linger": m.duration += 2.0
		"quick": m.cooldown *= 0.85
		"grip": m.pull_mult *= 1.3
		"overload": m.detonate_per_ball += 15.0
		"reflect": m.reflect = true
		"refund": m.kill_refund = 1.5
		"singularity": m.singularity = true
		"lasting": Magnetized.stack_duration += 2.0
		"drag": Magnetized.slow_per_stack += 0.08
		"polar": Magnetized.orb_pull_per_stack += 0.25
		"lock": Magnetized.lock_enabled = true
		"attraction": Magnetized.attraction_enabled = true
		"deep": Magnetized.max_stacks += 1
		"vortex": Magnetized.vortex_enabled = true
		"shredder": m.shredder = true
