class_name Weapons
extends RefCounted

## The arsenal: what each weapon fires, how fast, and - the part that makes this
## game's guns its own thing - how each of them treats the terrain.
##
## This is pure data, exactly like [Upgrades]: [Player] owns which weapon is in
## hand and which ones have been found, [Game] turns a shot into projectiles, and
## the [Hud] only needs a name and a colour. Adding a weapon is one enum value plus
## one row in [constant SPECS].
##
## The terrain rules are the design:
## [br]- [b]PULSE[/b] is the baseline: rocks and cliffs both stop it, so cover works
##   against you as well as for you.
## [br]- [b]RAILGUN[/b] punches through rock outcrops (but not through a mountain),
##   which is what makes it the answer to an enemy hiding behind a rock.
## [br]- [b]MORTAR[/b] ignores the terrain completely and lobs a shell instead, so you
##   can hit what is on the far side of a mountain.
## [br]- [b]MINES[/b] are placed on the surface and wait: area denial in the narrow
##   gaps between the mountains.

enum Id { PULSE, RAILGUN, MORTAR, MINES }

const PULSE_COLOR: Color = Color(0.45, 0.95, 1.0, 1.0)
const RAILGUN_COLOR: Color = Color(0.82, 0.72, 1.0, 1.0)
const MORTAR_COLOR: Color = Color(1.0, 0.66, 0.3, 1.0)
const MINES_COLOR: Color = Color(0.55, 1.0, 0.62, 1.0)

## How long a mine waits before it arms, how close an enemy has to come for it to
## go off, how wide that blast is, and how long an unfired mine survives.
const MINE_ARM_TIME: float = 0.35
const MINE_TRIGGER_RADIUS: float = 2.4
const MINE_BLAST_RADIUS: float = 3.2
const MINE_LIFETIME: float = 14.0
## How many mines can be waiting at once; the oldest one is retired beyond that.
const MINE_LIMIT: int = 6

## One row per weapon. `rate` multiplies the player's fire interval (bigger is
## slower), `damage` is what each hit costs an enemy, `pierce` how many extra
## enemies a shot flies through, `splash` the blast radius in world units (0 for a
## single-target shot) and `lob` how high a shell arcs above the ground.
const SPECS: Dictionary = {
	Id.PULSE: {
		"title": "PULSE",
		"tagline": "RAPID FIRE - COVER STOPS IT",
		"rate": 1.0,
		"damage": 1,
		"pierce": 0,
		"splash": 0.0,
		"lob": 0.0,
		"speed": 46.0,
		"lifetime": 1.3,
		"rocks": false,
		"cliffs": false,
	},
	Id.RAILGUN: {
		"title": "RAILGUN",
		"tagline": "PIERCES ROCKS AND CROWDS",
		"rate": 2.6,
		"damage": 2,
		"pierce": 3,
		"splash": 0.0,
		"lob": 0.0,
		"speed": 74.0,
		"lifetime": 1.0,
		"rocks": true,
		"cliffs": false,
	},
	Id.MORTAR: {
		"title": "MORTAR",
		"tagline": "LOBS OVER MOUNTAINS",
		"rate": 2.0,
		"damage": 2,
		"pierce": 0,
		"splash": 3.2,
		"lob": 3.0,
		"speed": 26.0,
		"lifetime": 1.2,
		"rocks": true,
		"cliffs": true,
	},
	Id.MINES: {
		"title": "MINES",
		"tagline": "PROXIMITY TRAPS",
		"rate": 1.5,
		"damage": 2,
		"pierce": 0,
		"splash": MINE_BLAST_RADIUS,
		"lob": 0.0,
		"speed": 0.0,
		"lifetime": MINE_LIFETIME,
		"rocks": true,
		"cliffs": true,
	},
}


static func all() -> Array[int]:
	return [Id.PULSE, Id.RAILGUN, Id.MORTAR, Id.MINES]


static func spec(id: int) -> Dictionary:
	var found: Variant = SPECS.get(id)
	if found is Dictionary:
		return found
	return SPECS[Id.PULSE]


static func is_valid(id: int) -> bool:
	return SPECS.has(id)


static func title(id: int) -> String:
	return String(spec(id)["title"])


static func tagline(id: int) -> String:
	return String(spec(id)["tagline"])


static func color(id: int) -> Color:
	match id:
		Id.RAILGUN:
			return RAILGUN_COLOR
		Id.MORTAR:
			return MORTAR_COLOR
		Id.MINES:
			return MINES_COLOR
		_:
			return PULSE_COLOR


static func rate_scale(id: int) -> float:
	return maxf(float(spec(id)["rate"]), 0.05)


static func damage_of(id: int) -> int:
	return maxi(int(spec(id)["damage"]), 1)


static func pierce_of(id: int) -> int:
	return maxi(int(spec(id)["pierce"]), 0)


static func splash_of(id: int) -> float:
	return maxf(float(spec(id)["splash"]), 0.0)


static func lob_of(id: int) -> float:
	return maxf(float(spec(id)["lob"]), 0.0)


static func speed_of(id: int) -> float:
	return maxf(float(spec(id)["speed"]), 0.0)


static func lifetime_of(id: int) -> float:
	return maxf(float(spec(id)["lifetime"]), 0.05)


## True when this weapon's shots sail straight through the rock outcrops.
static func ignores_rocks(id: int) -> bool:
	return bool(spec(id)["rocks"])


## True when this weapon's shots ignore cliffs (mountains) as well.
static func ignores_cliffs(id: int) -> bool:
	return bool(spec(id)["cliffs"])


## True when firing this weapon places something instead of shooting a projectile.
static func drops_mines(id: int) -> bool:
	return id == Id.MINES


## The weapon after [param id] in the arsenal, wrapping around. Used by the cycle
## button, so it only ever walks weapons the player has actually found.
static func next_unlocked(current: int, unlocked: Array[int]) -> int:
	if unlocked.is_empty():
		return Id.PULSE
	if unlocked.size() == 1:
		return unlocked[0]
	var order: Array[int] = all()
	var start := order.find(current)
	if start < 0:
		start = -1
	for step in range(1, order.size() + 1):
		var candidate: int = order[(start + step) % order.size()]
		if unlocked.has(candidate):
			return candidate
	return current
