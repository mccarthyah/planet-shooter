class_name Upgrades
extends RefCounted

## The five upgrade trees: what a level buys, and what a milestone unlocks.
##
## This is pure data and formatting - it never touches a [Player]. It exists so
## the choice cards, the HUD and the self-test all describe a tree the same way,
## and so adding a sixth tree is one enum value plus the match arms that are
## already here.
##
## How the economy works: kills drop experience, experience levels the player up,
## and every level-up deals three cards drawn from these trees. The player spends
## that level on exactly one tree, so tree levels drift apart and specialising is
## a choice. Every [constant MILESTONE_EVERY] levels a tree unlocks a unique perk
## that no other tree can give you.

enum Branch { GUNS, ENGINE, HULL, ORBIT, LUCK }

## A tree unlocks its next unique perk on each multiple of this level.
const MILESTONE_EVERY: int = 5
## How many unique perks a tree has in total (levels 5 and 10).
const MILESTONE_COUNT: int = 2
## How many cards a level-up deals.
const CHOICES_PER_LEVEL: int = 3

const GUNS_COLOR: Color = Color(1.0, 0.62, 0.26)
const ENGINE_COLOR: Color = Color(0.4, 0.92, 1.0)
const HULL_COLOR: Color = Color(0.45, 1.0, 0.62)
const ORBIT_COLOR: Color = Color(0.78, 0.55, 1.0)
const LUCK_COLOR: Color = Color(1.0, 0.86, 0.35)


static func all_branches() -> Array[int]:
	return [Branch.GUNS, Branch.ENGINE, Branch.HULL, Branch.ORBIT, Branch.LUCK]


static func title(branch: int) -> String:
	match branch:
		Branch.ENGINE:
			return "ENGINE"
		Branch.HULL:
			return "HULL"
		Branch.ORBIT:
			return "ORBIT"
		Branch.LUCK:
			return "LUCK"
		_:
			return "GUNS"


static func color(branch: int) -> Color:
	match branch:
		Branch.ENGINE:
			return ENGINE_COLOR
		Branch.HULL:
			return HULL_COLOR
		Branch.ORBIT:
			return ORBIT_COLOR
		Branch.LUCK:
			return LUCK_COLOR
		_:
			return GUNS_COLOR


## What a single level in [param branch] gives you.
static func level_bonus(branch: int) -> String:
	match branch:
		Branch.ENGINE:
			return "+7% run speed and turn rate"
		Branch.HULL:
			return "+1 maximum heart"
		Branch.ORBIT:
			return "+1 orbiting drone (max 4)"
		Branch.LUCK:
			return "-8% pickup delay,\n+1 XP per orb every 3 levels"
		_:
			return "+12% fire rate"


## 0 for the first unique perk (level 5), 1 for the second (level 10), -1 for a
## level that unlocks nothing.
static func milestone_tier(level: int) -> int:
	if level <= 0 or level % MILESTONE_EVERY != 0:
		return -1
	var tier := floori(float(level) / float(MILESTONE_EVERY)) - 1
	return tier if tier >= 0 and tier < MILESTONE_COUNT else -1


## Name of the unique perk [param branch] unlocks at [param level], or "" when
## that level is not a milestone.
static func milestone_name(branch: int, level: int) -> String:
	var tier := milestone_tier(level)
	if tier < 0:
		return ""
	match branch:
		Branch.ENGINE:
			return "SLIPSTREAM" if tier == 0 else "IMPACT PULSE"
		Branch.HULL:
			return "REGENERATOR" if tier == 0 else "BULWARK"
		Branch.ORBIT:
			return "TWIN SHOT" if tier == 0 else "ORBITAL LANCE"
		Branch.LUCK:
			return "MAGNETIZE" if tier == 0 else "GILDED"
		_:
			return "SPREAD SHOT" if tier == 0 else "PIERCING ROUNDS"


## One line describing what that unique perk actually does.
static func milestone_text(branch: int, level: int) -> String:
	var tier := milestone_tier(level)
	if tier < 0:
		return ""
	match branch:
		Branch.ENGINE:
			return "fire 25% faster while you run" if tier == 0 else "taking a hit shoves enemies away"
		Branch.HULL:
			return "regain a heart every 6 seconds" if tier == 0 else "every wave starts with a shield"
		Branch.ORBIT:
			return "drones fire two shots at once" if tier == 0 else "drone shots pierce an enemy"
		Branch.LUCK:
			return "experience orbs drift towards you" if tier == 0 else "experience orbs are worth double"
		_:
			return "shots fan out three ways" if tier == 0 else "shots pierce one enemy"


## Everything a choice card needs for the next level of [param branch].
static func card(branch: int, next_level: int) -> Dictionary:
	return {
		"tree": branch,
		"title": title(branch),
		"level": next_level,
		"bonus": level_bonus(branch),
		"milestone": milestone_name(branch, next_level),
		"milestone_text": milestone_text(branch, next_level),
		"color": color(branch),
	}
