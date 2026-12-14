extends RefCounted
## Every relic: name, rarity, era and effect text. (Which relics go well together is for
## the player to find out - there are no build labels.) Effects
## live in relic_bag.gd (one function per hook, keyed by id). Relics never name a
## character's own abilities or resources - see the design doc's "Relic rules".
##
## `off`: true = not in the random pools yet (needs a system that isn't built: levels,
## later eras, elites). Their effects are written so they switch on with that system.

const WORN := "worn"
const GILDED := "gilded"
const HALLOWED := "hallowed"
const CURSED := "cursed"

const RARITY := {
	WORN: {"name": "WORN", "color": Color(0.78, 0.74, 0.66)},
	GILDED: {"name": "GILDED", "color": Color(1.0, 0.78, 0.32)},
	HALLOWED: {"name": "HALLOWED", "color": Color(0.62, 0.86, 1.0)},
	CURSED: {"name": "CURSED", "color": Color(0.95, 0.25, 0.3)},
}

## The six eras of the Keeper's tower, bottom to top. Every relic belongs to one
## (default: medieval); pairs from different eras fuse into anachronisms (later).
const ERAS := {
	"medieval": {"num": "I", "name": "MEDIEVAL"},
	"clockwork": {"num": "II", "name": "CLOCKWORK"},
	"industrial": {"num": "III", "name": "INDUSTRIAL"},
	"modern": {"num": "IV", "name": "MODERN"},
	"future": {"num": "V", "name": "FAR FUTURE"},
	"void": {"num": "VI", "name": "THE VOID"},
}

const ALL := {
	"whetstone": {"name": "Pilgrim's Whetstone", "rarity": WORN,
		"desc": "Your first hit on each enemy deals +50% and applies 2 Bleed."},
	"candle": {"name": "Tallow Candle", "rarity": WORN,
		"desc": "Hits have a 10% chance to Burn. Burning enemies take +10% damage from you."},
	"spurs": {"name": "Iron Spurs", "rarity": WORN,
		"desc": "After a slide or wall run, your next 3 primary hits deal +35%."},
	"dice": {"name": "Bone Dice", "rarity": WORN,
		"desc": "Each ability use has a 15% chance not to go on cooldown."},
	"chain": {"name": "Penitent's Chain", "rarity": WORN,
		"desc": "Damage you take is stored for 3 s; your next ability hit adds 100% of it."},
	"handbell": {"name": "Shepherd's Handbell", "rarity": WORN,
		"desc": "Killing an enemy Dazes all others within 6 m for 0.6 s."},
	"flask": {"name": "Pilgrim's Flask", "rarity": WORN,
		"desc": "After 4 s without taking damage, regenerate 4% of max health per second."},
	"cockerel": {"name": "Lark's Feather", "rarity": WORN,
		"desc": "At dawn and in the morning: +20% move speed."},
	"bracer": {"name": "Archer's Bracer", "rarity": WORN,
		"desc": "+15% attack speed (your primary fires and reloads faster)."},
	"tally": {"name": "Tally Stick", "rarity": WORN, "off": true,
		"desc": "Kills give +20% XP; every level-up heals 25% of max health."},
	"rosary": {"name": "Rosary of the Fallen", "rarity": GILDED,
		"desc": "Every kill takes 5% of each ability's full cooldown off what's left."},
	"censer": {"name": "Plague Censer", "rarity": GILDED,
		"desc": "Enemies that die Bleeding or Burning release a 4 m cloud that passes their Bleed and Burn on."},
	"banner": {"name": "Knight's Banner", "rarity": GILDED,
		"desc": "Your ultimate plants a banner: 8 m, 10 s, +25% damage and fire rate inside."},
	"ballista": {"name": "Ballista Bolt", "rarity": GILDED,
		"desc": "Every 7th primary hit also fires a heavy bolt: 300% damage, pierces, knocks back."},
	"falcon": {"name": "Falconer's Glove", "rarity": GILDED,
		"desc": "Every 6 s a falcon dives at the enemy you aim at: 250% damage, and it takes +20% damage for 4 s."},
	"mail": {"name": "Mail of the Crusade", "rarity": GILDED,
		"desc": "Each kill gives 5 barrier (up to 25% of max health). Barrier soaks damage and slowly fades."},
	"hourglass": {"name": "Sexton's Hourglass", "rarity": GILDED,
		"desc": "Ring the bell early: +2% damage for the rest of the era per 10 s of daylight skipped (max +40%)."},
	"martyr": {"name": "Martyr's Reliquary", "rarity": HALLOWED,
		"desc": "Once, a killing blow leaves you at 50% health and Dazes everything within 12 m. Then it shatters."},
	"crown": {"name": "Crown of Thorns", "rarity": HALLOWED,
		"desc": "Enemies that hit you take 200% of the damage back and gain 3 Bleed. Below 50% health you take 15% less."},
	"drowned_bell": {"name": "Bell of the Drowned", "rarity": HALLOWED,
		"desc": "Every 20 s your next ability tolls: a 10 m ring for 400% damage that Dazes for 1.5 s. Ultimates always toll."},
	"sword": {"name": "Sword in the Stone", "rarity": HALLOWED, "event": true,
		"desc": "+20% damage. Primary hits have a 10% chance to fire a sword wave for 200% that pierces."},
	"black_death": {"name": "Black Death Mask", "rarity": CURSED,
		"desc": "Bleed and Burn tick twice as fast. You only heal from kills (2% of max health each)."},
	"maiden": {"name": "Iron Maiden", "rarity": CURSED,
		"desc": "+60% max health; enemies that hit you take 100% of it back. -15% move speed."},
	"hood": {"name": "Executioner's Hood", "rarity": CURSED,
		"desc": "Hits on enemies below 15% health kill them outright. You take 25% more damage."},
	"sundial": {"name": "Sundial of the Damned", "rarity": CURSED, "off": true,
		"desc": "Every later era's day is 30% shorter. Elites drop relics one rarity higher."},
	"indulgence": {"name": "Papal Indulgence", "rarity": CURSED, "off": true,
		"desc": "Gain 3 skill points now. Lose 10% of max health at the start of each later era."},
}

## Base damage that "300%" etc. refer to (a typical primary hit).
const BASE_DAMAGE := 25.0


static func info(id: String) -> Dictionary:
	return ALL.get(id, {})


static func era(id: String) -> String:
	return info(id).get("era", "medieval")


## "ERA I  ·  MEDIEVAL  ·  GILDED" - what a relic is, shown on cards and tooltips.
static func label(id: String) -> String:
	var e: Dictionary = ERAS[era(id)]
	return "ERA %s  \u00b7  %s  \u00b7  %s" % [e["num"], e["name"], RARITY[info(id).get("rarity", WORN)]["name"]]


static func color(id: String) -> Color:
	return RARITY[info(id).get("rarity", WORN)]["color"]


## Random relics of the given rarities (no repeats, none of `exclude`, no "off" or event ones).
static func roll(rarities: Array, count: int, exclude: Array = []) -> Array[String]:
	var pool: Array[String] = []
	for id in ALL:
		var r: Dictionary = ALL[id]
		if r.get("off", false) or r.get("event", false) or not rarities.has(r["rarity"]) or exclude.has(id):
			continue
		pool.append(id)
	pool.shuffle()
	return pool.slice(0, mini(count, pool.size()))
