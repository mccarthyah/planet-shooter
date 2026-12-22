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

## Tangent vector used as the screen's "up". Parallel transported as we travel.
var _up_reference: Vector3 = Vector3.FORWARD
var _last_dir: Vector3 = Vector3.UP


## Jumps straight to the ideal pose, used when a run starts.
func snap_to(target_position: Vector3, surface_dir: Vector3) -> void:
	_last_dir = surface_dir.normalized()
	_up_reference = SphereMath.tangent_hint(_last_dir)
	global_position = target_position + _last_dir * distance
	_orient(target_position, _last_dir)


## Smoothly trails the player. Call once per frame before the player steps.
func follow(target_position: Vector3, surface_dir: Vector3, delta: float) -> void:
	var up := surface_dir.normalized()
	_up_reference = SphereMath.transport(_up_reference, _last_dir, up)
	_last_dir = up

	var wanted := target_position + up * distance
	# Frame-rate independent exponential smoothing.
	var weight := 1.0 - exp(-follow_sharpness * delta)
	global_position = global_position.lerp(wanted, weight)
	_orient(target_position, up)


## Tangent direction that appears as "up" on screen, for stick-relative input.
func screen_up() -> Vector3:
	var tangent := SphereMath.project_tangent(_up_reference, _last_dir)
	if tangent.length_squared() < 0.0001:
		return SphereMath.tangent_hint(_last_dir)
	return tangent.normalized()


func _orient(target_position: Vector3, up: Vector3) -> void:
	var roll := screen_up()
	if absf(roll.dot(up)) > 0.999:
		roll = SphereMath.tangent_hint(up)
	look_at(target_position, roll)
