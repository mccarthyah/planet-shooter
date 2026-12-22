class_name Boss
extends Node3D

## The planetary boss: a big, slow, heavily armed drone that shows up every few
## waves and has to be killed before the wave can roll on.
##
## It is deliberately not an [Enemy]. It has its own attack script, its own health
## bar on the HUD and it never dies to a stray shot in one frame, so keeping it
## separate keeps [Enemy] about the small stuff.
##
## Attacks cycle so the fight has a rhythm:
## [br]- [b]RADIAL[/b]: a ring of shots all the way around its body, aimed at nobody.
## [br]- [b]SPIRAL[/b]: a hose of shots that sweeps across the planet as it turns.
## [br]- [b]CHARGE[/b]: it winds up and then rushes the player, biting hard.
##
## Like every actor it lives on [member surface_dir], so it walks around the
## curvature instead of across a flat plane.

enum Attack { RADIAL, SPIRAL, CHARGE }
enum Charge { IDLE, WINDUP, DASH, RECOVER }

@export var max_health: int = 40
@export var contact_damage: int = 2
## Hover speed while it stalks the player.
@export var speed: float = 2.0
## How far it likes to sit from the player (world units along the surface).
@export var keep_distance: float = 7.5
## Height above the surface, for the visual only.
@export var hover_height: float = 1.9
## Seconds between attacks.
@export var attack_interval: float = 2.6
## Shots in one RADIAL burst.
@export var burst_count: int = 12
## Shots per second while SPIRALing.
@export var spiral_rate: float = 6.0
@export var spiral_time: float = 1.8
@export var charge_speed: float = 11.0
@export var charge_windup: float = 0.7
@export var charge_time: float = 0.8
@export var charge_recover: float = 0.8
@export var hit_flash_time: float = 0.1
## How wide the body is on the surface, used when terrain pushes it out of a rock.
@export var body_radius: float = 1.3

var surface_dir: Vector3 = Vector3.UP
var heading: Vector3 = Vector3.FORWARD
var radius: float = 30.0
var health: int = 40
## Current attack, exposed so the HUD and the self-test can see what it is doing.
var attack: Attack = Attack.RADIAL
var charge_state: Charge = Charge.IDLE

var _attack_timer: float = 2.0
var _spiral_timer: float = 0.0
var _spiral_cooldown: float = 0.0
var _charge_timer: float = 0.0
var _spin: float = 0.0
var _flash: float = 0.0
var _dying: bool = false
var _shots: Array[Vector3] = []

@onready var _core: MeshInstance3D = $Core
@onready var _ring: MeshInstance3D = $Ring
@onready var _crown: MeshInstance3D = $Crown


## Places the boss on the planet with the health pooled for its wave.
func setup(spawn_dir: Vector3, planet_radius: float, health_pool: int = 0) -> void:
	surface_dir = spawn_dir.normalized()
	radius = planet_radius
	if health_pool > 0:
		max_health = health_pool
	health = max_health
	heading = SphereMath.tangent_hint(surface_dir)
	attack = Attack.RADIAL
	charge_state = Charge.IDLE
	_attack_timer = attack_interval
	_shots.clear()
	_apply_transform()


## One frame: hover, run the attack clock and queue any shots for [Game].
func step(delta: float, target_dir: Vector3) -> void:
	if _dying:
		return
	_flash = maxf(0.0, _flash - delta)
	_spin = wrapf(_spin + delta * 1.6, 0.0, TAU)
	var towards := SphereMath.project_tangent(target_dir - surface_dir, surface_dir)
	if towards.length_squared() > 0.000001:
		towards = towards.normalized()
	var distance := surface_dir.angle_to(target_dir) * radius
	_attack_timer = maxf(0.0, _attack_timer - delta)

	if charge_state != Charge.IDLE:
		_step_charge(delta, towards)
	else:
		_hover(delta, towards, distance)
		_step_attack(delta, distance)
	_apply_transform()


## Headings (directions on the surface) the boss wants to fire along this frame.
## Clears the queue, so call it exactly once per frame.
func take_shots() -> Array[Vector3]:
	var out := _shots.duplicate()
	_shots.clear()
	return out


## The height field this actor walks on. [Game] hands it over when it spawns one,
## and every transform is placed on top of whatever the ground is doing there.
var terrain: Terrain = null


## Ground height under the actor right now (0 when no terrain is attached, which
## is what the unit tests use when they place an actor by hand).
func ground_height() -> float:
	if terrain == null:
		return 0.0
	return terrain.resting_height(surface_dir, hull_radius())


## How far the boss reaches past its centre, for terrain clearance.
func hull_radius() -> float:
	return body_radius * 0.8


## Drops the boss at [param dir] without running its attacks - used by [Game]
## after terrain has pushed it out of a rock.
func place(dir: Vector3) -> void:
	surface_dir = dir.normalized()
	_apply_transform()


## Returns true when this hit was the killing blow.
func take_hit(damage: int) -> bool:
	if _dying:
		return false
	health -= damage
	_flash = hit_flash_time
	_tint_core(1.6)
	if health <= 0:
		_die()
		return true
	return false


func is_dying() -> bool:
	return _dying


func health_ratio() -> float:
	return clampf(float(health) / float(maxi(max_health, 1)), 0.0, 1.0)


func is_charging() -> bool:
	return charge_state != Charge.IDLE


func _hover(delta: float, towards: Vector3, distance: float) -> void:
	var move := Vector3.ZERO
	if distance > keep_distance * 1.15:
		move = towards
	elif distance < keep_distance * 0.6 and towards.length_squared() > 0.000001:
		move = -towards
	if move.length_squared() < 0.000001:
		return
	heading = move
	surface_dir = SphereMath.advance_dir(surface_dir, heading, speed * delta / maxf(radius, 1.0))


func _step_attack(delta: float, distance: float) -> void:
	if attack == Attack.SPIRAL:
		_spiral_cooldown = maxf(0.0, _spiral_cooldown - delta)
		if _spiral_cooldown <= 0.0:
			_spiral_cooldown = 1.0 / maxf(spiral_rate, 0.1)
			_queue_spiral_shot()
		_spiral_timer -= delta
		if _spiral_timer <= 0.0:
			attack = Attack.CHARGE
			_attack_timer = 0.4
		return
	if _attack_timer > 0.0:
		return
	if attack == Attack.RADIAL:
		_queue_radial_burst()
		attack = Attack.SPIRAL
		_spiral_timer = spiral_time
		_spiral_cooldown = 0.0
		return
	# CHARGE: a windup, then the dash itself (handled by _step_charge).
	if distance > charge_speed * charge_time:
		attack = Attack.RADIAL
		_attack_timer = attack_interval
		return
	charge_state = Charge.WINDUP
	_charge_timer = charge_windup


func _step_charge(delta: float, towards: Vector3) -> void:
	_charge_timer = maxf(0.0, _charge_timer - delta)
	match charge_state:
		Charge.WINDUP:
			if _charge_timer <= 0.0:
				charge_state = Charge.DASH
				_charge_timer = charge_time
		Charge.DASH:
			heading = towards
			surface_dir = SphereMath.advance_dir(surface_dir, heading, charge_speed * delta / maxf(radius, 1.0))
			if _charge_timer <= 0.0:
				charge_state = Charge.RECOVER
				_charge_timer = charge_recover
		_:
			if _charge_timer <= 0.0:
				charge_state = Charge.IDLE
				attack = Attack.RADIAL
				_attack_timer = attack_interval


func _queue_radial_burst() -> void:
	var spokes := maxi(burst_count, 4)
	for i in range(spokes):
		var bearing := SphereMath.tangent_hint(surface_dir).rotated(surface_dir, float(i) * TAU / float(spokes))
		_shots.append(bearing)


## A single shot that walks around the boss body, so the stream sweeps the planet.
func _queue_spiral_shot() -> void:
	var bearing := SphereMath.tangent_hint(surface_dir).rotated(surface_dir, _spin * 2.2)
	_shots.append(bearing)


func _die() -> void:
	_dying = true
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ZERO, 0.45).set_trans(Tween.TRANS_BACK)
	tween.tween_callback(queue_free)


func _tint_core(energy: float) -> void:
	if _core == null:
		return
	var material := _core.material_override as StandardMaterial3D
	if material == null:
		return
	material.emission_energy_multiplier = energy


func _apply_transform() -> void:
	var squash := 1.0 + 0.4 * (_flash / maxf(hit_flash_time, 0.001))
	var orientation := SphereMath.orient(surface_dir, heading).scaled(Vector3.ONE * squash)
	var world_position := surface_dir * (radius + ground_height() + hover_height)
	global_transform = Transform3D(orientation, world_position)
	if _ring != null:
		_ring.rotation.y = _spin
	if _crown != null:
		_crown.rotation.x = _spin * 0.7
