class_name ChaseCamera
extends Node3D

## Top-down camera that floats above the player, along the planet's surface
## normal, and always looks straight down at it. The player therefore stays
## pinned to the middle of the screen no matter where on the sphere it runs.
##
## [b]Roll stability[/b]: because the camera keeps its "up" vector on the tangent
## plane and rotates it with the same rotation the player just travelled by, the
## view never flips or spins as you run around the planet (a naive
## "project world-up onto the tangent plane" camera snaps wildly at the poles).

## Distance from the player to the camera, along the surface normal.
@export var distance: float = 18.0
## How quickly the camera catches up to the player, higher is snappier.
@export var follow_sharpness: float = 16.0

## The menu's establishing shot: the camera lifts off the nadir and swings down behind
## the ship until it is looking almost along the surface, so the planet's limb, the
## starfield above it and the horizon all sit behind the splash and the title. It
## swings back to the straight-down gameplay pose when the run starts. This is the
## pitch at full reveal, in degrees away from straight down.
@export var reveal_pitch_degrees: float = 46.0
## How much further back the camera sits at full reveal.
@export var reveal_distance_scale: float = 1.28
## How quickly it swings between the two poses, higher is snappier.
@export var reveal_sharpness: float = 2.6
## How fast the establishing shot drifts around the planet, radians per second.
@export var reveal_pan_speed: float = 0.09

## Tangent vector used as the screen's "up". Parallel transported as we travel.
var _up_reference: Vector3 = Vector3.FORWARD
var _last_dir: Vector3 = Vector3.UP
## 0 = straight down on the ship, 1 = the menu's establishing shot.
var _reveal: float = 0.0
var _reveal_target: float = 0.0
## Slow drift of the establishing shot around the planet.
var _pan: float = 0.0


## Aims for the menu's establishing shot (1) or the straight-down gameplay pose (0).
func set_reveal(value: float, instant: bool = false) -> void:
	_reveal_target = clampf(value, 0.0, 1.0)
	if instant:
		_reveal = _reveal_target


## How far into the establishing shot the camera currently is.
func reveal_amount() -> float:
	return _reveal


## Jumps straight to the ideal pose, used when a run starts.
func snap_to(target_position: Vector3, surface_dir: Vector3) -> void:
	_last_dir = surface_dir.normalized()
	_up_reference = SphereMath.tangent_hint(_last_dir)
	global_position = target_position + _offset(_last_dir)
	_orient(target_position, _last_dir)


## Smoothly trails the player. Call once per frame before the player steps.
func follow(target_position: Vector3, surface_dir: Vector3, delta: float) -> void:
	var up := surface_dir.normalized()
	_up_reference = SphereMath.transport(_up_reference, _last_dir, up)
	_last_dir = up

	_reveal = lerpf(_reveal, _reveal_target, 1.0 - exp(-reveal_sharpness * delta))
	if _reveal > 0.02:
		_pan = fposmod(_pan + reveal_pan_speed * delta, TAU)

	var wanted := target_position + _offset(up)
	# Frame-rate independent exponential smoothing.
	var weight := 1.0 - exp(-follow_sharpness * delta)
	global_position = global_position.lerp(wanted, weight)
	_orient(target_position, up)


## Tangent direction that appears as "up" on screen, for stick-relative input. It
## carries the establishing shot's drift, so the sticks stay aligned with what is on
## screen even after the camera has panned around the planet.
func screen_up() -> Vector3:
	var tangent := SphereMath.project_tangent(_up_reference, _last_dir)
	if tangent.length_squared() < 0.0001:
		tangent = SphereMath.tangent_hint(_last_dir)
	return tangent.normalized().rotated(_last_dir, _pan)


## Where the camera sits relative to the ship: above it when the run is on, and
## swung back towards the horizon during the menu.
func _offset(up: Vector3) -> Vector3:
	var pitch := _pitch()
	var reach := distance * (1.0 + (reveal_distance_scale - 1.0) * _reveal)
	return up * (reach * cos(pitch)) - screen_up() * (reach * sin(pitch))


func _pitch() -> float:
	return deg_to_rad(reveal_pitch_degrees) * _reveal


func _orient(target_position: Vector3, up: Vector3) -> void:
	var pitch := _pitch()
	var roll := screen_up()
	if absf(roll.dot(up)) > 0.999:
		roll = SphereMath.tangent_hint(up).rotated(up, _pan)
	# The frame rolls up out of the tangent plane as the camera swings back, which is
	# what keeps the horizon level in the menu shot.
	var frame_up := (roll * cos(pitch) + up * sin(pitch)).normalized()
	look_at(target_position, frame_up)
