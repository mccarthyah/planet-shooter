class_name Enemy
extends Node3D

## A hostile drone on the planet surface.
##
## Like the player it lives on the unit sphere: it stores [member surface_dir] and
## walks along great circles, which keeps its path correct anywhere on the sphere
## without a navmesh or any physics.
##
## Archetypes ([enum Kind]) differ in behaviour, not just in numbers:
## [br]- [b]GRUNT[/b]: walks straight at the player. The baseline threat.
## [br]- [b]SWARM[/b]: small, quick, cheap. Shows up in packs and dies fast.
## [br]- [b]TANK[/b]: slow and armoured, bites for two hearts.
## [br]- [b]CHARGER[/b]: closes in, telegraphs, then dashes at the player.
## [br]- [b]SNIPER[/b]: keeps its distance and fires single shots.
## [br]- [b]ORBITER[/b]: strafes a ring around the player while firing.
##
## Ranged kinds hand their shot headings back through [method wants_to_fire] /
## [method consume_shot]; [Game] spawns the projectile so every shot on the field
## lives in one place.

enum Kind { GRUNT, SWARM, TANK, CHARGER, SNIPER, ORBITER }

const GRUNT_COLOR: Color = Color(0.88, 0.26, 0.32, 1.0)
const SWARM_COLOR: Color = Color(0.95, 0.8, 0.28, 1.0)
const TANK_COLOR: Color = Color(0.55, 0.58, 0.66, 1.0)
const CHARGER_COLOR: Color = Color(1.0, 0.5, 0.18, 1.0)
const SNIPER_COLOR: Color = Color(0.4, 0.85, 1.0, 1.0)
const ORBITER_COLOR: Color = Color(0.85, 0.4, 0.95, 1.0)

const ELITE_ALBEDO: Color = Color(0.72, 0.34, 0.95, 1.0)
const ELITE_EMISSION: Color = Color(0.55, 0.18, 0.9, 1.0)

## CHARGE states of the charger archetype.
enum Charge { APPROACH, WINDUP, DASH, RECOVER }

## Walking speed along the surface, in world units per second.
@export var speed: float = 3.6
@export var max_health: int = 3
@export var contact_damage: int = 1
## Seconds the squashed "I got hit" scale pop lasts.
@export var hit_flash_time: float = 0.12
## Size multiplier of an elite, relative to a normal enemy.
@export var elite_size: float = 1.32
## Elites are a little slower than their wave's grunts.
@export var elite_speed_scale: float = 0.92
## Dash speed of a charger, and how long its warning before the dash lasts.
@export var charge_speed: float = 13.0
@export var charge_windup: float = 0.55
@export var charge_time: float = 0.45
@export var charge_recover: float = 0.6
## Distance (world units along the surface) at which a charger commits.
@export var charge_range: float = 9.0
## How wide the body is on the surface, used when terrain pushes it out of a rock.
@export var body_radius: float = 0.5

var kind: Kind = Kind.GRUNT
var surface_dir: Vector3 = Vector3.UP
var heading: Vector3 = Vector3.FORWARD
var radius: float = 30.0
var health: int = 3
## True for the big purple ones that only start showing up from wave 2 on.
var elite: bool = false
## Push from neighbouring enemies, refreshed by [Game] each frame so the pack
## spreads out instead of stacking into one point.
var separation: Vector3 = Vector3.ZERO
## Seconds between shots for the ranged archetypes (0 for the melee ones).
var fire_interval: float = 0.0
## How far from the player a ranged enemy wants to sit (0 for the melee ones).
var keep_distance: float = 0.0
## Current charger state, exposed for the self-test.
var charge_state: Charge = Charge.APPROACH

var _base_speed: float = 3.6
var _shot_cooldown: float = 0.0
var _charge_timer: float = 0.0
var _dying: bool = false
var _size: float = 1.0
var _base_size: float = 1.0
var _flash: float = 0.0
var _squash: float = 1.0

@onready var _core: MeshInstance3D = $Core
@onready var _ring: MeshInstance3D = $Ring


## Archetype stats. [Game] calls [method apply_kind] right after instancing, then
## [method setup] (which applies the wave's speed multiplier) and [method set_tier].
static func preset(p_kind: Kind) -> Dictionary:
	match p_kind:
		Kind.SWARM:
			return {"speed": 5.4, "health": 2, "damage": 1, "size": 0.68, "keep": 0.0, "fire": 0.0}
		Kind.TANK:
			return {"speed": 2.1, "health": 8, "damage": 2, "size": 1.55, "keep": 0.0, "fire": 0.0}
		Kind.CHARGER:
			return {"speed": 3.2, "health": 4, "damage": 2, "size": 1.05, "keep": 0.0, "fire": 0.0}
		Kind.SNIPER:
			return {"speed": 2.6, "health": 3, "damage": 1, "size": 0.95, "keep": 11.0, "fire": 2.4}
		Kind.ORBITER:
			return {"speed": 4.2, "health": 3, "damage": 1, "size": 0.85, "keep": 6.0, "fire": 1.7}
		_:
			return {"speed": 3.6, "health": 3, "damage": 1, "size": 1.0, "keep": 0.0, "fire": 0.0}


static func color_for(p_kind: Kind) -> Color:
	match p_kind:
		Kind.SWARM:
			return SWARM_COLOR
		Kind.TANK:
			return TANK_COLOR
		Kind.CHARGER:
			return CHARGER_COLOR
		Kind.SNIPER:
			return SNIPER_COLOR
		Kind.ORBITER:
			return ORBITER_COLOR
		_:
			return GRUNT_COLOR


## True when this archetype shoots instead of only biting.
func is_ranged() -> bool:
	return fire_interval > 0.0


func apply_kind(p_kind: Kind) -> void:
	kind = p_kind
	var stats := preset(p_kind)
	speed = float(stats["speed"])
	max_health = int(stats["health"])
	health = max_health
	contact_damage = int(stats["damage"])
	_base_size = float(stats["size"])
	_size = _base_size
	body_radius = 0.5 * _base_size
	keep_distance = float(stats["keep"])
	fire_interval = float(stats["fire"])
	_shot_cooldown = fire_interval
	_apply_kind_look()


## Places the enemy on the planet and lets the wave scale its speed.
func setup(spawn_dir: Vector3, planet_radius: float, speed_multiplier: float) -> void:
	surface_dir = spawn_dir.normalized()
	radius = planet_radius
	health = max_health
	speed = maxf(0.5, speed * speed_multiplier)
	_base_speed = speed
	heading = SphereMath.tangent_hint(surface_dir)
	_apply_transform()


## Applies the wave's difficulty tier. Call it after [method setup]: the tier
## adds to whatever the wave multiplier already did to speed and health.
func set_tier(extra_health: int, make_elite: bool) -> void:
	max_health += maxi(extra_health, 0)
	health = max_health
	elite = make_elite
	if not make_elite:
		return
	contact_damage += 1
	speed *= elite_speed_scale
	_size = _base_size * maxf(elite_size, 1.0)
	body_radius = 0.5 * _size
	_apply_elite_look()


func is_elite() -> bool:
	return elite


## Walks one frame towards [param target_dir] (the player's surface direction).
## The behaviour depends on [member kind]; [param push] is the separation vector
## from [Game] that keeps the pack from stacking up.
func step(delta: float, target_dir: Vector3, push: Vector3 = Vector3.ZERO) -> void:
	if _dying:
		return
	_shot_cooldown = maxf(0.0, _shot_cooldown - delta)
	var distance := surface_dir.angle_to(target_dir) * radius
	var towards := SphereMath.project_tangent(target_dir - surface_dir, surface_dir)
	if towards.length_squared() > 0.000001:
		towards = towards.normalized()

	var move := towards
	if kind == Kind.SNIPER or kind == Kind.ORBITER:
		move = _range_move(towards, distance)
	elif kind == Kind.CHARGER:
		move = _charge_move(towards, distance, delta)

	move = _steer_around_terrain(move, towards, delta)

	var combined := move + push
	if combined.length_squared() > 0.000001:
		heading = combined.normalized()
		var step_angle := speed * delta / maxf(radius, 1.0)
		surface_dir = SphereMath.advance_dir(surface_dir, heading, step_angle)
	_update_flash(delta)
	_apply_transform()


## The height field this actor walks on. [Game] hands it over when it spawns one,
## and every transform is placed on top of whatever the ground is doing there.
var terrain: Terrain = null

## How long a body that ran into a hillside keeps following its foot instead of
## pressing into it. Re-planned when it runs out, so it still takes the shortest
## way round once the mountain is behind it.
@export var avoid_hold: float = 0.9

var _avoid_left: float = 0.0
var _avoid_side: Vector3 = Vector3.ZERO


## Ground height under the actor right now (0 when no terrain is attached, which
## is what the unit tests use when they place an actor by hand).
func ground_height() -> float:
	if terrain == null:
		return 0.0
	return terrain.resting_height(surface_dir, hull_radius())


## How far the body reaches past its centre: the ground has to be clear under all
## of it, or the downhill/growing part of the model clips into a hillside.
func hull_radius() -> float:
	return body_radius


## Walks around a mountain instead of into it.
##
## Direct pursuit is not pathfinding: a grunt that runs at the player from behind a
## mountain would spend the whole wave pressed against the slope. When the ground a
## step ahead is too steep, this turns the heading along the contour - the same
## slide the movement resolver does, but chosen deliberately and held for a moment,
## so the body follows the foot of the mountain round to the player.
##
## The expensive footprint test only runs near a hillside: on open ground a single
## slope sample answers it, which matters with dozens of bodies alive.
func _steer_around_terrain(move: Vector3, towards: Vector3, delta: float) -> Vector3:
	if terrain == null:
		return move
	if _avoid_left > 0.0:
		_avoid_left = maxf(0.0, _avoid_left - delta)
		if _avoid_side != Vector3.ZERO:
			return _avoid_side
		return move
	if terrain.slope_at(surface_dir) < 0.4:
		return move
	var wish := move
	if wish.length_squared() < 0.000001:
		wish = towards
	if wish.length_squared() < 0.000001:
		return move
	var probe := SphereMath.advance_dir(
		surface_dir, wish.normalized(), 1.0 / maxf(radius, 1.0)
	)
	if not terrain.too_steep_between(surface_dir, probe, hull_radius()):
		return move
	var uphill := terrain.gradient_at(surface_dir)
	if uphill.length_squared() < 0.000001:
		return move
	var across := uphill.normalized().cross(surface_dir)
	if across.length_squared() < 0.000001:
		return move
	across = across.normalized()
	# Follow the contour on the side the player is on: that is what turns "stuck
	# against the mountain" into "running round it".
	var reference := towards if towards.length_squared() > 0.000001 else wish
	if across.dot(reference) < 0.0:
		across = -across
	_avoid_side = across
	_avoid_left = maxf(avoid_hold, 0.1)
	return across


## Drops the body at [param dir] without moving it along its own heading - used
## by [Game] after terrain has pushed it out of a rock.
func place(dir: Vector3) -> void:
	surface_dir = dir.normalized()
	_apply_transform()


## True when a ranged enemy has a shot ready. [method consume_shot] starts the
## next cooldown.
func wants_to_fire() -> bool:
	return not _dying and is_ranged() and _shot_cooldown <= 0.0


func consume_shot() -> void:
	_shot_cooldown = fire_interval


## Returns true when this hit was the killing blow.
func take_hit(damage: int) -> bool:
	if _dying:
		return false
	health -= damage
	_flash = hit_flash_time
	if health <= 0:
		_die()
		return true
	return false


func is_dying() -> bool:
	return _dying


## Pushes the enemy away from [param from_dir], used after it bites the player.
func knock_back(from_dir: Vector3, distance: float) -> void:
	var away := SphereMath.project_tangent(surface_dir - from_dir, surface_dir)
	if away.length_squared() < 0.000001:
		away = heading
	away = away.normalized()
	var angle := distance / maxf(radius, 1.0)
	surface_dir = SphereMath.advance_dir(surface_dir, away, angle)
	_apply_transform()


## Snipers back off when you close in, orbiters strafe a ring around you.
func _range_move(towards: Vector3, distance: float) -> Vector3:
	var limit := keep_distance * 0.7
	if distance < limit and towards.length_squared() > 0.000001:
		return -towards
	if kind == Kind.ORBITER:
		# Close in until the ring is reached, then strafe around it.
		if distance > keep_distance * 1.3:
			return towards
		var side := surface_dir.cross(towards)
		if side.length_squared() < 0.000001:
			return Vector3.ZERO
		return side.normalized()
	if distance < keep_distance and towards.length_squared() > 0.000001:
		return -towards * 0.45
	return Vector3.ZERO if distance < keep_distance else towards


## The charger's little three-beat: stalk, wind up, dash, recover.
func _charge_move(towards: Vector3, distance: float, delta: float) -> Vector3:
	_charge_timer = maxf(0.0, _charge_timer - delta)
	match charge_state:
		Charge.APPROACH:
			if distance <= charge_range:
				charge_state = Charge.WINDUP
				_charge_timer = charge_windup
				speed = 0.0
			return towards
		Charge.WINDUP:
			if _charge_timer <= 0.0:
				charge_state = Charge.DASH
				_charge_timer = charge_time
				speed = charge_speed
			return Vector3.ZERO
		Charge.DASH:
			if _charge_timer <= 0.0:
				charge_state = Charge.RECOVER
				_charge_timer = charge_recover
				speed = 0.0
			return towards
		_:
			if _charge_timer <= 0.0:
				charge_state = Charge.APPROACH
				speed = _base_speed
			return Vector3.ZERO


func _die() -> void:
	_dying = true
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ZERO, 0.18).set_trans(Tween.TRANS_BACK)
	tween.tween_callback(queue_free)


func _apply_kind_look() -> void:
	var colour := color_for(kind)
	_tint(_core, colour, colour.darkened(0.35), 0.9)
	_tint(_ring, colour.lightened(0.2), colour, 1.2)


func _apply_elite_look() -> void:
	_tint(_core, ELITE_ALBEDO, ELITE_EMISSION, 1.0)
	_tint(_ring, ELITE_ALBEDO.lightened(0.15), ELITE_EMISSION, 1.4)


func _tint(mesh: MeshInstance3D, albedo: Color, emission: Color, energy: float) -> void:
	if mesh == null:
		return
	var material := mesh.material_override as StandardMaterial3D
	if material == null:
		return
	material.albedo_color = albedo
	material.emission = emission
	material.emission_energy_multiplier = energy


func _update_flash(delta: float) -> void:
	if _flash <= 0.0:
		_squash = 1.0
		return
	_flash = maxf(0.0, _flash - delta)
	_squash = 1.0 + 0.28 * (_flash / maxf(hit_flash_time, 0.001))


func _apply_transform() -> void:
	# The squash is baked into the basis: the node's own scale is reserved for the
	# death tween, so the two never fight over it.
	var orientation := SphereMath.orient(surface_dir, heading).scaled(Vector3.ONE * (_squash * _size))
	global_transform = Transform3D(orientation, surface_dir * (radius + ground_height()))
