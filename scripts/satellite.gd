class_name Satellite
extends Node3D

## An orbiting gun. The ORBIT upgrade tree and the SATELLITE pickup both spawn
## these: each one circles the player on a great circle and fires at whatever is
## closest, so the player's own aim is never blocked by them.
##
## The drone only knows how to fly and when it is allowed to shoot. [Game] picks
## the target and spawns the bullet, which keeps every projectile in one place.

## Distance from the player, measured along the surface.
@export var orbit_radius: float = 2.4
## Radians per second around the player.
@export var orbit_speed: float = 2.2
## Height above the surface, for the visual only.
@export var hover_height: float = 1.1
## Seconds between shots.
@export var fire_interval: float = 0.42

var surface_dir: Vector3 = Vector3.UP
var radius: float = 30.0

var _angle: float = 0.0
var _spin: float = 0.0
var _cooldown: float = 0.0

@onready var _ring: MeshInstance3D = $Ring


## The height field this actor walks on. [Game] hands it over when it spawns one,
## and every transform is placed on top of whatever the ground is doing there.
var terrain: Terrain = null


## Ground height under the actor right now (0 when no terrain is attached, which
## is what the unit tests use when they place an actor by hand).
func ground_height() -> float:
	if terrain == null:
		return 0.0
	return terrain.height_at(surface_dir)

## Places the drone and gives it a starting angle so several never overlap.
func setup(start_angle: float, planet_radius: float) -> void:
	_angle = start_angle
	_spin = start_angle
	_cooldown = 0.0
	radius = planet_radius
	surface_dir = Vector3.UP


## One frame: orbit the player and count the gun down.
func step(delta: float, player_dir: Vector3) -> void:
	_angle = wrapf(_angle + orbit_speed * delta, 0.0, TAU)
	_spin = wrapf(_spin + orbit_speed * 3.0 * delta, 0.0, TAU)
	_cooldown = maxf(0.0, _cooldown - delta)
	var bearing := SphereMath.tangent_hint(player_dir).rotated(player_dir, _angle)
	surface_dir = SphereMath.advance_dir(player_dir, bearing, orbit_radius / maxf(radius, 1.0))
	_apply_transform(bearing)
	if _ring != null:
		_ring.rotation.y = _spin


func wants_to_fire() -> bool:
	return _cooldown <= 0.0


func consume_shot() -> void:
	_cooldown = fire_interval


## Direction from the drone to [param target_dir], flattened onto its surface.
func direction_to(target_dir: Vector3) -> Vector3:
	var tangent := SphereMath.project_tangent(target_dir - surface_dir, surface_dir)
	if tangent.length_squared() < 0.000001:
		return Vector3.ZERO
	return tangent.normalized()


func _apply_transform(bearing: Vector3) -> void:
	var world_position := surface_dir * (radius + ground_height() + hover_height)
	global_transform = Transform3D(SphereMath.orient(surface_dir, bearing), world_position)
