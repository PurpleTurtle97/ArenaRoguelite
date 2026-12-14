extends RefCounted
## What kind of hit is landing right now, so relics can react to it without knowing which
## character or weapon made it. Any character's weapon wraps its damage call:
##
##   Hit.deal(enemy, 25.0, from, 4.0, Hit.PRIMARY)
##
## Kinds: PRIMARY (the basic attack), ABILITY, ULTIMATE, RELIC (damage made by a relic -
## it can apply statuses but never triggers other relics), STATUS (Bleed/Burn ticks).
## Damage dealt without a kind counts as OTHER: relics treat it like an ability hit.

const PRIMARY := "primary"
const ABILITY := "ability"
const ULTIMATE := "ultimate"
const RELIC := "relic"
const STATUS := "status"
const OTHER := ""

## Read by the enemy's take_damage while a hit is being dealt.
static var kind := ""


static func deal(target: Object, amount: float, from: Vector3, knockback := 0.0, hit_kind := "") -> void:
	if target == null or not is_instance_valid(target) or not target.has_method("take_damage"):
		return
	var before := kind
	kind = hit_kind
	target.call("take_damage", amount, from, knockback)
	kind = before


## True for hits that may trigger relics' on-hit effects (the proc rule).
static func can_proc(hit_kind: String) -> bool:
	return hit_kind != RELIC and hit_kind != STATUS
