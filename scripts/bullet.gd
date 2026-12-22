class_name Bullet
extends Node3D

## A shot that hugs the planet: it travels along a great circle instead of a
## straight line, so bullets visibly arc over the horizon and can still hit
## enemies that are around the curve.
##
## State is a pair of unit vectors - [member surface_dir] (where on the planet it
## is) and [member heading] (which way it is flying) - which makes collisions a
## cheap angular-distance test in [Game].

@export var speed: float = 46.0
@export var lifetime: float = 1.3
## How high above the surface the shot floats (purely cosmetic).
@export var ride_height: float = 0.85

var surface_dir: Vector3 = Vector3.UP
var heading: Vector3 = Vector3.FORWARD
var radius: float = 30.0
var alive: bool = true
## Enemies this shot may still fly through before it dies.
var pierce: int = 0
## Instance id of the last enemy it went through, so a pierced shot cannot hit
## the same enemy twice on consecutive frames.
var last_hit_id: int = 0

var _age: float = 0.0


## Spawns the shot at [param spawn_dir] flying along [param direction].
func setup(spawn_dir: Vector3, direction: Vector3, planet_radius: float) -> void:
	radius = planet_radius
	surface_dir = spawn_dir.normalized()
	var tangent := SphereMath.project_tangent(direction, surface_dir)
	heading = tangent.normalized() if tangent.length_squared() > 0.000001 else SphereMath.tangent_hint(surface_dir)
	_age = 0.0
	alive = true
	last_hit_id = 0
	_apply_transform()


## Advances one frame. Sets [member alive] to false once the shot expires.
func step(delta: float) -> void:
	if not alive:
		return
	_age += delta
	if _age >= lifetime:
		alive = false
		return
	var angle := speed * delta / maxf(radius, 1.0)
	var next_dir := SphereMath.advance_dir(surface_dir, heading, angle)
	heading = SphereMath.transport_heading(surface_dir, heading, angle)
	surface_dir = next_dir
	_apply_transform()


func _apply_transform() -> void:
	var world_position := surface_dir * (radius + ride_height)
	global_transform = Transform3D(SphereMath.orient(surface_dir, heading), world_position)
