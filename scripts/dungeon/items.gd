extends RefCounted
## Items you can find in chests. Each one stacks: finding it again adds the bonus again.
## apply() changes the player's / gauntlet's numbers directly; the run resets them on death.

const ALL := [
	{"id": "whetstone", "name": "Whetstone Shard", "desc": "Magnet balls hit 15% harder", "color": Color(0.85, 0.9, 1.0)},
	{"id": "heart", "name": "Marble Heart", "desc": "+20 max health", "color": Color(1.0, 0.45, 0.45)},
	{"id": "sandals", "name": "Gilded Sandals", "desc": "Move 8% faster", "color": Color(1.0, 0.8, 0.35)},
	{"id": "lodestone", "name": "Lodestone", "desc": "Balls fly and return 15% faster", "color": Color(0.7, 0.5, 1.0)},
	{"id": "ivy", "name": "Ivy Wreath", "desc": "Heal 50% faster after not being hit", "color": Color(0.5, 0.9, 0.5)},
]


static func random_item() -> Dictionary:
	return ALL[randi() % ALL.size()]


static func apply(item: Dictionary, player: Node, gauntlet: Node) -> void:
	match item["id"]:
		"whetstone":
			gauntlet.set("ball_damage", gauntlet.get("ball_damage") * 1.15)
			gauntlet.set("return_damage", gauntlet.get("return_damage") * 1.15)
		"heart":
			player.set("max_health", player.get("max_health") + 20.0)
			player.set("health", player.get("health") + 20.0)
			player.emit_signal("health_changed", player.get("health"), player.get("max_health"))
		"sandals":
			for stat in ["walk_speed", "sprint_speed", "crouch_speed"]:
				player.set(stat, player.get(stat) * 1.08)
		"lodestone":
			gauntlet.set("ball_speed", gauntlet.get("ball_speed") * 1.15)
		"ivy":
			player.set("regen_per_second", player.get("regen_per_second") * 1.5)
