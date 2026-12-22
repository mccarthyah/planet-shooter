class_name Upgrades
extends RefCounted

## The three upgrade trees: what a level buys, and what a milestone unlocks.
##
## This is pure data and formatting - it never touches a [Player]. It exists so
## the choice cards, the HUD and the self-test all describe a tree the same way,
## and so adding a fourth tree is one enum value plus the match arms that are
## already here.
##
## How the economy works: kills drop experience, experience levels the player up,
## and every level-up offers one card per tree. The player spends that level on
## exactly one tree, so tree levels drift apart and specialising is a choice.
## Every [constant MILESTONE_EVERY] levels a tree unlocks a unique perk that no
## other tree can give you.

enum Branch { GUNS, ENGINE, HULL }

## A tree unlocks its next unique perk on each multiple of this level.
const MILESTONE_EVERY: int = 5
## How many unique perks a tree has in total (levels 5 and 10).
const MILESTONE_COUNT: int = 2

const GUNS_COLOR: Color = Color(1.0, 0.62, 0.26)
const ENGINE_COLOR: Color = Color(0.4, 0.92, 1.0)
const HULL_COLOR: Color = Color(0.45, 1.0, 0.62)


static func all_trees() -> Array[int]:
	return [Branch.GUNS, Branch.ENGINE, Branch.HULL]


static func title(tree: int) -> String:
	match tree:
		Branch.ENGINE:
			return "ENGINE"
		Branch.HULL:
			return "HULL"
		_:
			return "GUNS"


static func color(tree: int) -> Color:
	match tree:
		Branch.ENGINE:
			return ENGINE_COLOR
		Branch.HULL:
			return HULL_COLOR
		_:
			return GUNS_COLOR


## What a single level in [param tree] gives you.
static func level_bonus(tree: int) -> String:
	match tree:
		Branch.ENGINE:
			return "+7% run speed and turn rate"
		Branch.HULL:
			return "+1 maximum heart"
		_:
			return "+12% fire rate"


## 0 for the first unique perk (level 5), 1 for the second (level 10), -1 for a
## level that unlocks nothing.
static func milestone_tier(level: int) -> int:
	if level <= 0 or level % MILESTONE_EVERY != 0:
		return -1
	var tier := floori(float(level) / float(MILESTONE_EVERY)) - 1
	return tier if tier >= 0 and tier < MILESTONE_COUNT else -1


## Name of the unique perk [param tree] unlocks at [param level], or "" when that
## level is not a milestone.
static func milestone_name(tree: int, level: int) -> String:
	var tier := milestone_tier(level)
	if tier < 0:
		return ""
	if tree == Branch.ENGINE:
		return "SLIPSTREAM" if tier == 0 else "IMPACT PULSE"
	if tree == Branch.HULL:
		return "REGENERATOR" if tier == 0 else "BULWARK"
	return "SPREAD SHOT" if tier == 0 else "PIERCING ROUNDS"


## One line describing what that unique perk actually does.
static func milestone_text(tree: int, level: int) -> String:
	var tier := milestone_tier(level)
	if tier < 0:
		return ""
	if tree == Branch.ENGINE:
		return "fire 25% faster while you run" if tier == 0 else "taking a hit shoves enemies away"
	if tree == Branch.HULL:
		return "regain a heart every 6 seconds" if tier == 0 else "every wave starts with a shield"
	return "shots fan out three ways" if tier == 0 else "shots pierce one enemy"


## Everything a choice card needs for the next level of [param tree].
static func card(tree: int, next_level: int) -> Dictionary:
	return {
		"tree": tree,
		"title": title(tree),
		"level": next_level,
		"bonus": level_bonus(tree),
		"milestone": milestone_name(tree, next_level),
		"milestone_text": milestone_text(tree, next_level),
		"color": color(tree),
	}
