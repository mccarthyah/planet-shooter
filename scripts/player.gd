class_name Player
extends Node3D

## The player avatar. It always lives on the surface of the planet and is kept
## in the middle of the screen by [ChaseCamera].
##
## The node has no physics body: all movement happens here on the unit sphere
## ("surface direction"), which means the player can never fall off, get stuck on
## terrain or sink into the planet. A world position is always
## [code]surface_dir * radius[/code].
##
## The node is driven by [Game]: it calls [method step] once per frame, after the
## camera has been updated, so that stick input can be interpreted relative to
## what the player currently sees.

signal fired(direction: Vector3)
## Emitted when a dash starts, so [Game] can flash something behind the ship.
signal dashed(direction: Vector3)
signal health_changed(health: int, max_health: int)
signal shield_changed(charges: int)
signal experience_changed(experience: int, needed: int)
## Emitted when a hit actually costs a heart (a shield absorbing it does not).
signal damaged(at_dir: Vector3)
signal died()

## Speed along the surface, in world units per second.
@export var move_speed: float = 9.5
## How quickly the avatar swivels to face the aim direction (radians/second).
@export var turn_speed: float = 18.0
## Seconds between shots while the aim stick is held.
@export var fire_interval: float = 0.11
@export var max_health: int = 5
## Grace period after being hit, so a swarm cannot delete the player instantly.
@export var invulnerability_time: float = 0.9
## Fraction of [member fire_interval] used while rapid fire is active.
@export var rapid_fire_scale: float = 0.42
## Seconds one rapid-fire pickup lasts.
@export var rapid_fire_seconds: float = 6.0
## Hits a shield can absorb at the same time.
@export var max_shield_charges: int = 2
## Seconds between the free hearts the REGENERATOR milestone hands out.
@export var regen_interval: float = 6.0
## Fire-rate multiplier of the SLIPSTREAM milestone while running.
@export var slipstream_fire_scale: float = 0.75
## Most orbiting drones the ORBIT tree can give you.
@export var max_orbiting_guns: int = 4
## Drones a SATELLITE pickup adds on top of the permanent ones.
@export var max_bonus_satellites: int = 2
## Seconds a SATELLITE pickup keeps its drone alive.
@export var satellite_pickup_seconds: float = 15.0
## How wide the ship is on the surface, used when terrain pushes it out of a rock.
@export var body_radius: float = 0.55
## How far the hull reaches past its centre, used to measure the ground under the
## whole ship. The nose (-Z) reaches about a unit forward, further than the wings
## reach sideways, so this is deliberately bigger than [member body_radius]: on a
## mountainside that nose is what ends up inside the terrain.
@export var hull_footprint: float = 1.0
## How much of the local slope the hull tilts onto, so it lies along the hillside
## instead of cutting into it (0 keeps the ship flat to the planet's radial).
@export var tilt_amount: float = 0.75
## Steepest pitch the ship will tilt to, in degrees. Keeps the model from looking
## toppled when it crosses something sharp.
@export var max_tilt_degrees: float = 18.0
## How quickly the hull settles onto a slope. Purely visual, so it is smoothed.
@export var tilt_speed: float = 12.0

## --- dash -------------------------------------------------------------------
## How far a dash carries the ship, and how long it takes: a burst of roughly twice
## the running speed, which is enough to break out of a closing ring.
@export var dash_distance: float = 3.2
@export var dash_duration: float = 0.18
## Seconds before another dash is available.
@export var dash_cooldown: float = 2.4
## How long the dash makes the ship untouchable. The point of the move is that it
## is the answer to being boxed in, so it has to shrug off the bites it flies past.
@export var dash_invulnerability: float = 0.32

## Where the player sits on the planet (unit vector, planet centre -> player).
var surface_dir: Vector3 = Vector3.UP
## Radius of the planet this player walks on.
var radius: float = 30.0
## Compass direction (tangent, unit) the avatar is facing.
var facing: Vector3 = Vector3.FORWARD
var health: int = 5
var is_dead: bool = false
## Seconds of rapid fire left (0 when the gun runs at its normal rate).
var rapid_fire_time: float = 0.0
## Hits the shield can still absorb before the next one hurts.
var shield_charges: int = 0
## Which weapon is in hand (a [enum Weapons.Id]) and which ones the run has found.
## You start with the pulse cannon; weapon crates hand out the rest.
var weapon: int = Weapons.Id.PULSE
var unlocked_weapons: Array[int] = [Weapons.Id.PULSE]

## Experience collected this run, and the level it has bought so far.
var experience: int = 0
var level: int = 1

## Orbiting guns bought with the ORBIT tree, and the temporary ones a SATELLITE
## pickup lends you.
var orbiting_guns: int = 0
var temporary_satellites: int = 0
var satellite_time: float = 0.0

## Milestone perks that are switched on (see [Upgrades]).
var spread_shots: int = 0
var pierce_rounds: int = 0
var slipstream: bool = false
var shockwave: bool = false
var regenerator: bool = false
var bulwark: bool = false
var satellite_twin: bool = false
var satellite_pierce: int = 0
var magnetize: bool = false
var gilded: bool = false

var _fire_cooldown: float = 0.0
var _invulnerability: float = 0.0
var _move_heading: Vector3 = Vector3.ZERO
var _blink_timer: float = 0.0
var _death_tween: Tween
## Hull orientation, kept between frames so the tilt can be smoothed.
var _orientation: Basis = Basis.IDENTITY
var _orientation_set: bool = false

## Levels bought in each [Upgrades] tree.
var _guns_level: int = 0
var _engine_level: int = 0
var _hull_level: int = 0
var _orbit_level: int = 0
var _luck_level: int = 0
var _regen_timer: float = 0.0
var _is_moving: bool = false

## Stats as authored, captured once so a restart can undo every upgrade.
var _base_move_speed: float = 9.5
var _base_turn_speed: float = 18.0
var _base_fire_interval: float = 0.11
var _base_max_health: int = 5

@onready var _body: Node3D = $Body
@onready var _shield: MeshInstance3D = $Shield
@onready var _shadow: MeshInstance3D = $Shadow


func _ready() -> void:
	_base_move_speed = move_speed
	_base_turn_speed = turn_speed
	_base_fire_interval = fire_interval
	_base_max_health = max_health
	health = max_health


## Puts the player back on the surface at [param spawn_dir] and heals it.
func reset(spawn_dir: Vector3, planet_radius: float) -> void:
	surface_dir = spawn_dir.normalized()
	radius = planet_radius
	experience = 0
	level = 1
	_guns_level = 0
	_engine_level = 0
	_hull_level = 0
	_orbit_level = 0
	_luck_level = 0
	orbiting_guns = 0
	temporary_satellites = 0
	satellite_time = 0.0
	spread_shots = 0
	pierce_rounds = 0
	slipstream = false
	shockwave = false
	regenerator = false
	bulwark = false
	satellite_twin = false
	satellite_pierce = 0
	magnetize = false
	gilded = false
	weapon = Weapons.Id.PULSE
	unlocked_weapons = [Weapons.Id.PULSE]
	dash_time_left = 0.0
	dash_cooldown_left = 0.0
	_dash_heading = Vector3.ZERO
	_regen_timer = 0.0
	_is_moving = false
	move_speed = _base_move_speed
	turn_speed = _base_turn_speed
	fire_interval = _base_fire_interval
	max_health = _base_max_health
	health = max_health
	is_dead = false
	rapid_fire_time = 0.0
	shield_charges = 0
	_fire_cooldown = 0.0
	_invulnerability = 0.0
	_move_heading = Vector3.ZERO
	_blink_timer = 0.0
	facing = SphereMath.tangent_hint(surface_dir)
	# A restart can happen while the death animation is still playing.
	if _death_tween != null and _death_tween.is_valid():
		_death_tween.kill()
	scale = Vector3.ONE
	if _body != null:
		_body.visible = true
	_update_shield_visual()
	_apply_transform()
	health_changed.emit(health, max_health)
	experience_changed.emit(experience, experience_to_next())


## One frame of movement, aiming and shooting. Called by [Game].
func step(delta: float) -> void:
	if is_dead:
		return

	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	_invulnerability = maxf(0.0, _invulnerability - delta)
	dash_cooldown_left = maxf(0.0, dash_cooldown_left - delta)
	rapid_fire_time = maxf(0.0, rapid_fire_time - delta)
	_update_invulnerability_blink(delta)
	_is_moving = false
	_update_drones(delta)
	_update_regen(delta)

	var camera := get_viewport().get_camera_3d()
	var cam_up := Vector3.FORWARD
	var cam_right := Vector3.RIGHT
	if camera != null:
		# The camera looks straight down at the player, so its own up/right axes
		# are already (almost) tangent to the planet: perfect stick basis.
		cam_up = SphereMath.project_tangent(camera.global_transform.basis.y, surface_dir).normalized()
		cam_right = SphereMath.project_tangent(camera.global_transform.basis.x, surface_dir).normalized()

	var move_input := TwinStickInput.move_vector()
	var aim_input := TwinStickInput.aim_vector()

	var aim_dir := _stick_aim(aim_input, cam_up, cam_right)
	var wants_fire := aim_dir != Vector3.ZERO
	if not wants_fire and camera != null and TwinStickInput.mouse_firing():
		aim_dir = _mouse_aim(camera)
		wants_fire = aim_dir != Vector3.ZERO

	_move(delta, move_input, cam_up, cam_right)

	var target := aim_dir
	if target == Vector3.ZERO:
		target = _move_heading
	if target != Vector3.ZERO:
		_face(target, delta)

	_apply_transform(delta)

	if wants_fire and _fire_cooldown <= 0.0:
		_fire()


## The height field this actor walks on. [Game] hands it over when it spawns one,
## and every transform is placed on top of whatever the ground is doing there.
var terrain: Terrain = null


## Ground height under the actor right now (0 when no terrain is attached, which
## is what the unit tests use when they place an actor by hand).
##
## This is the height the whole hull rests on - the highest ground under its
## footprint, not the ground under its centre - so driving up a hillside lifts the
## ship onto it and no part of the model sinks into the slope.
func ground_height() -> float:
	if terrain == null:
		return 0.0
	return terrain.resting_height(surface_dir, hull_footprint)


## Hands the ship a weapon. Returns true when it is a new one, so [Game] can say so
## on the HUD and only switch to it in that case.
func unlock_weapon(id: int) -> bool:
	if not Weapons.is_valid(id):
		return false
	if unlocked_weapons.has(id):
		return false
	unlocked_weapons.append(id)
	weapon = id
	return true


## Puts a weapon in hand, if the run has found it.
func equip_weapon(id: int) -> bool:
	if not Weapons.is_valid(id) or not unlocked_weapons.has(id):
		return false
	weapon = id
	return true


## Steps to the next weapon the run has found and returns it. With only the pulse
## cannon in the bag this does nothing, which keeps the cycle button honest.
func cycle_weapon() -> int:
	weapon = Weapons.next_unlocked(weapon, unlocked_weapons)
	return weapon


## Seconds still left on the dash cooldown (0 when it is ready).
var dash_cooldown_left: float = 0.0
## Seconds still left of the dash itself (0 when not dashing).
var dash_time_left: float = 0.0

var _dash_heading: Vector3 = Vector3.ZERO


## True when a dash can be started right now.
func can_dash() -> bool:
	return not is_dead and dash_cooldown_left <= 0.0 and dash_time_left <= 0.0


## Starts a dash in the direction the ship is already trying to go (or the way it
## is facing when standing still). Returns false when it is still cooling down.
func start_dash() -> bool:
	if not can_dash():
		return false
	var heading := _move_heading
	if heading.length_squared() < 0.000001:
		heading = facing
	heading = SphereMath.project_tangent(heading, surface_dir)
	if heading.length_squared() < 0.000001:
		heading = SphereMath.tangent_hint(surface_dir)
	_dash_heading = heading.normalized()
	dash_time_left = maxf(dash_duration, 0.02)
	dash_cooldown_left = maxf(dash_cooldown, dash_duration)
	_invulnerability = maxf(_invulnerability, dash_invulnerability)
	facing = _dash_heading
	dashed.emit(_dash_heading)
	return true


## True while the dashing part of the move is running (the invulnerable bit).
func is_dashing() -> bool:
	return dash_time_left > 0.0


## The weapon in hand, for anything that only wants to know the name.
func weapon_title() -> String:
	return Weapons.title(weapon)


## The radius the terrain has to be clear under for this body. [Game] passes it to
## [method Terrain.resolve_move] so the ship stops at a wall before its nose is
## buried in it.
func hull_radius() -> float:
	return hull_footprint

## Drops the ship at [param dir] without moving it under its own power - used by
## [Game] after terrain has pushed it out of a rock.
func place(dir: Vector3) -> void:
	surface_dir = dir.normalized()
	_apply_transform()


## Seconds between shots right now: the weapon in hand, rapid fire and SLIPSTREAM
## all shorten (or lengthen) it.
func shot_interval() -> float:
	var interval := fire_interval * Weapons.rate_scale(weapon)
	if rapid_fire_time > 0.0:
		interval *= clampf(rapid_fire_scale, 0.05, 1.0)
	if slipstream and _is_moving:
		interval *= clampf(slipstream_fire_scale, 0.05, 1.0)
	return interval


## Experience needed to reach the next level.
func experience_to_next() -> int:
	return 4 + 2 * (level - 1)


## Adds experience and returns how many levels that earned; [Game] turns each of
## those into one upgrade choice.
func add_experience(amount: int) -> int:
	if is_dead or amount <= 0:
		return 0
	experience += amount
	var gained := 0
	while experience >= experience_to_next() and gained < 1000:
		experience -= experience_to_next()
		level += 1
		gained += 1
	experience_changed.emit(experience, experience_to_next())
	return gained


## How many levels this run has put into [param branch].
func tree_level(branch: int) -> int:
	if branch == Upgrades.Branch.ENGINE:
		return _engine_level
	if branch == Upgrades.Branch.HULL:
		return _hull_level
	if branch == Upgrades.Branch.ORBIT:
		return _orbit_level
	if branch == Upgrades.Branch.LUCK:
		return _luck_level
	return _guns_level


## Spends a level-up on [param branch]: bumps it and applies the bonus,
## including that tree's unique perk when the new level is a milestone.
func grant_upgrade(branch: int) -> void:
	var next_level := tree_level(branch) + 1
	if branch == Upgrades.Branch.ENGINE:
		_engine_level = next_level
		var growth := pow(1.07, float(next_level))
		move_speed = _base_move_speed * growth
		turn_speed = _base_turn_speed * growth
	elif branch == Upgrades.Branch.HULL:
		_hull_level = next_level
		max_health = _base_max_health + next_level
		health = max_health
		health_changed.emit(health, max_health)
	elif branch == Upgrades.Branch.ORBIT:
		_orbit_level = next_level
		orbiting_guns = mini(next_level, max_orbiting_guns)
	elif branch == Upgrades.Branch.LUCK:
		_luck_level = next_level
	else:
		_guns_level = next_level
		fire_interval = maxf(0.04, _base_fire_interval * pow(0.88, float(next_level)))
	_apply_milestone(branch, next_level)


func _apply_milestone(branch: int, at_level: int) -> void:
	var tier := Upgrades.milestone_tier(at_level)
	if tier < 0:
		return
	if branch == Upgrades.Branch.ENGINE:
		if tier == 0:
			slipstream = true
		else:
			shockwave = true
	elif branch == Upgrades.Branch.HULL:
		if tier == 0:
			regenerator = true
		else:
			bulwark = true
	elif branch == Upgrades.Branch.ORBIT:
		if tier == 0:
			satellite_twin = true
		else:
			satellite_pierce = 1
	elif branch == Upgrades.Branch.LUCK:
		if tier == 0:
			magnetize = true
		else:
			gilded = true
	elif tier == 0:
		spread_shots = 2
	else:
		pierce_rounds = 1


## Drones currently flying with the ship (permanent plus the temporary one).
func total_satellites() -> int:
	return mini(orbiting_guns + temporary_satellites, max_orbiting_guns + max_bonus_satellites)


## Lends the ship a drone for a while (the SATELLITE pickup).
func add_temporary_satellites(count: int, seconds: float) -> void:
	if is_dead or count <= 0 or seconds <= 0.0:
		return
	temporary_satellites = mini(temporary_satellites + count, max_bonus_satellites)
	satellite_time = maxf(satellite_time, 0.0) + seconds


## Multiplier for the gap between random pickups: LUCK makes them come quicker.
func pickup_haste() -> float:
	return pow(0.92, float(_luck_level))


## Extra experience every orb is worth, from the LUCK tree (doubled by GILDED).
func experience_bonus() -> int:
	var bonus := floori(float(_luck_level) / 3.0)
	return bonus * 2 if gilded else bonus


func _update_drones(delta: float) -> void:
	if satellite_time <= 0.0:
		return
	satellite_time = maxf(0.0, satellite_time - delta)
	if satellite_time <= 0.0:
		temporary_satellites = 0


## Heals up to [member max_health]. Returns false when there was nothing to heal,
## so the caller can hand out something else instead (score, in our case).
func heal(amount: int) -> bool:
	if is_dead or amount <= 0 or health >= max_health:
		return false
	health = mini(max_health, health + amount)
	health_changed.emit(health, max_health)
	return true


## Gives - or extends - rapid fire. Stacks up to a few pickups' worth.
func add_rapid_fire(seconds: float) -> void:
	if is_dead or seconds <= 0.0:
		return
	var cap := rapid_fire_seconds * 3.0
	rapid_fire_time = minf(maxf(rapid_fire_time, 0.0) + seconds, cap)


## Adds shield charges, up to [member max_shield_charges].
func add_shield(charges: int = 1) -> void:
	if is_dead or charges <= 0:
		return
	var before := shield_charges
	shield_charges = clampi(shield_charges + charges, 0, max_shield_charges)
	if shield_charges != before:
		_update_shield_visual()
		shield_changed.emit(shield_charges)


## Applies damage unless the player is still in its invulnerability window.
## A shield charge eats the hit entirely instead of costing a heart.
func take_damage(amount: int) -> void:
	if is_dead or _invulnerability > 0.0:
		return
	if shield_charges > 0:
		shield_charges -= 1
		_invulnerability = invulnerability_time
		_update_shield_visual()
		shield_changed.emit(shield_charges)
		return
	health = maxi(0, health - amount)
	_invulnerability = invulnerability_time
	health_changed.emit(health, max_health)
	damaged.emit(surface_dir)
	if health <= 0:
		_die()


func _stick_aim(aim_input: Vector2, cam_up: Vector3, cam_right: Vector3) -> Vector3:
	if aim_input.length_squared() < 0.02:
		return Vector3.ZERO
	var raw := cam_right * aim_input.x - cam_up * aim_input.y
	var tangent := SphereMath.project_tangent(raw, surface_dir)
	if tangent.length() < 0.05:
		return Vector3.ZERO
	return tangent.normalized()


## Aims at the point where the mouse ray crosses the player's tangent plane.
func _mouse_aim(camera: Camera3D) -> Vector3:
	var screen_position := get_viewport().get_mouse_position()
	var ray_origin := camera.project_ray_origin(screen_position)
	var ray_direction := camera.project_ray_normal(screen_position)
	# Plane through the player, perpendicular to the planet surface normal.
	var plane := Plane(surface_dir, surface_dir.dot(global_position))
	var hit: Variant = plane.intersects_ray(ray_origin, ray_direction)
	if hit == null:
		return Vector3.ZERO
	var world_hit: Vector3 = hit
	var tangent := SphereMath.project_tangent(world_hit - global_position, surface_dir)
	if tangent.length_squared() < 0.04:
		return Vector3.ZERO
	return tangent.normalized()


func _move(delta: float, move_input: Vector2, cam_up: Vector3, cam_right: Vector3) -> void:
	# A dash overrides the stick: it keeps going in the direction it was started in
	# even if you let go (or steer), so the move lands where it was pointed.
	if dash_time_left > 0.0:
		_dash_move(delta)
		return
	if move_input.length_squared() < 0.02:
		return
	var raw := cam_right * move_input.x - cam_up * move_input.y
	var heading := SphereMath.project_tangent(raw, surface_dir)
	if heading.length() < 0.05:
		return
	heading = heading.normalized()
	_move_heading = heading
	_is_moving = true
	# Distance travelled / radius = angle swept along the great circle.
	var angle := move_speed * delta / maxf(radius, 1.0)
	surface_dir = SphereMath.advance_dir(surface_dir, heading, angle)


func _dash_move(delta: float) -> void:
	dash_time_left = maxf(0.0, dash_time_left - delta)
	_is_moving = true
	_move_heading = _dash_heading
	var speed := dash_distance / maxf(dash_duration, 0.02)
	surface_dir = SphereMath.advance_dir(
		surface_dir, _dash_heading, speed * delta / maxf(radius, 1.0)
	)


func _update_regen(delta: float) -> void:
	if not regenerator or health >= max_health:
		_regen_timer = maxf(_regen_timer, 0.0)
		return
	_regen_timer -= delta
	if _regen_timer > 0.0:
		return
	_regen_timer = maxf(regen_interval, 0.5)
	heal(1)


func _face(target: Vector3, delta: float) -> void:
	var wanted := SphereMath.project_tangent(target, surface_dir)
	if wanted.length_squared() < 0.0001:
		return
	wanted = wanted.normalized()
	var angle := facing.angle_to(wanted)
	if angle <= 0.0001:
		facing = wanted
		return
	# Signed turn direction around the surface normal (right-hand rule).
	var turn_sign := signf(surface_dir.dot(facing.cross(wanted)))
	var step_angle := minf(turn_speed * delta, angle) * turn_sign
	facing = SphereMath.project_tangent(facing.rotated(surface_dir, step_angle), surface_dir).normalized()


func _apply_transform(delta: float = 0.0) -> void:
	var ground := surface_dir * (radius + ground_height())
	var wanted := SphereMath.orient(_hull_up(), facing)
	if delta > 0.0 and _orientation_set:
		# Settle onto the hillside rather than snapping, so bumps do not shake the
		# ship (and with it the camera) around.
		_orientation = _orientation.slerp(wanted, clampf(delta * tilt_speed, 0.0, 1.0))
		if _orientation.determinant() < 0.0 or _orientation.y.length_squared() < 0.5:
			_orientation = wanted
		else:
			_orientation = _orientation.orthonormalized()
	else:
		_orientation = wanted
		_orientation_set = true
	global_transform = Transform3D(_orientation, ground)
	_pin_shadow(ground.length())


## Keeps the contact shadow on the ground it is cast on. The hull rides the
## [i]highest[/i] ground under it, so its origin is a little above the ground under
## its middle - and a shadow that floats with it would undo the whole illusion.
func _pin_shadow(origin_distance: float) -> void:
	if _shadow == null or terrain == null:
		return
	var contact := radius + terrain.height_at(surface_dir)
	_shadow.position.y = clampf(contact - origin_distance + 0.03, -1.0, 0.03)


## The direction the hull points "up": the radial, tipped into the slope so the ship
## lies along the hillside it is standing on.
func _hull_up() -> Vector3:
	if terrain == null or tilt_amount <= 0.0:
		return surface_dir
	var offset := SphereMath.project_tangent(terrain.surface_normal(surface_dir), surface_dir)
	var limit := tan(deg_to_rad(clampf(max_tilt_degrees, 0.0, 60.0)))
	if offset.length() > limit:
		offset = offset.normalized() * limit
	return (surface_dir + offset * clampf(tilt_amount, 0.0, 1.0)).normalized()


func _fire() -> void:
	_fire_cooldown = shot_interval()
	fired.emit(facing)


func _update_shield_visual() -> void:
	if _shield != null:
		_shield.visible = shield_charges > 0


func _update_invulnerability_blink(delta: float) -> void:
	if _body == null:
		return
	if _invulnerability <= 0.0:
		_body.visible = true
		return
	_blink_timer += delta
	_body.visible = fmod(_blink_timer, 0.14) < 0.07


func _die() -> void:
	if is_dead:
		return
	is_dead = true
	if _body != null:
		_body.visible = true
	_death_tween = create_tween()
	_death_tween.tween_property(self, "scale", Vector3.ZERO, 0.3).set_trans(Tween.TRANS_BACK)
	died.emit()
