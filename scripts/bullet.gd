class_name Bullet
extends Node3D

## A shot that hugs the planet: it travels along a great circle instead of a
## straight line, so bullets visibly arc over the horizon and can still hit
## enemies that are around the curve.
##
## State is a pair of unit vectors - [member surface_dir] (where on the planet it
## is) and [member heading] (which way it is flying) - which makes collisions a
## cheap angular-distance test in [Game].
##
## [member previous_dir] remembers last frame's position so [Game] can test the
## whole arc the shot swept, not just the point it ended on: a fast shot cannot
## slip past an enemy that was between the two.

@export var speed: float = 46.0
@export var lifetime: float = 1.3
## How high above the surface the shot floats (purely cosmetic).
@export var ride_height: float = 0.85

var surface_dir: Vector3 = Vector3.UP
## Where the shot was before its last [method step] (see [method swept_dir]).
var previous_dir: Vector3 = Vector3.UP
var heading: Vector3 = Vector3.FORWARD
var radius: float = 30.0
var alive: bool = true
## Enemies this shot may still fly through before it dies.
var pierce: int = 0
## Instance id of the last enemy it went through, so a pierced shot cannot hit
## the same enemy twice on consecutive frames.
var last_hit_id: int = 0
## True for the shots enemies and bosses fire at the player.
var hostile: bool = false
## Hearts of damage a hit does (enemy shots always do one).
var damage: int = 1
## Blast radius in world units; 0 means the shot only hurts what it touches.
var splash: float = 0.0
## How high the shot lobs above its ride height at the top of its flight, so a
## mortar shell visibly arcs instead of skimming the ground.
var lob: float = 0.0
## Terrain rules: a railgun goes through rock outcrops, a mortar shell ignores the
## relief entirely and sails over the mountains.
var ignores_rocks: bool = false
var ignores_cliffs: bool = false

var _age: float = 0.0


## Spawns the shot at [param spawn_dir] flying along [param direction].
func setup(spawn_dir: Vector3, direction: Vector3, planet_radius: float) -> void:
	radius = planet_radius
	surface_dir = spawn_dir.normalized()
	previous_dir = surface_dir
	var tangent := SphereMath.project_tangent(direction, surface_dir)
	heading = tangent.normalized() if tangent.length_squared() > 0.000001 else SphereMath.tangent_hint(surface_dir)
	_age = 0.0
	alive = true
	last_hit_id = 0
	previous_dir = surface_dir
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
	previous_dir = surface_dir
	var next_dir := SphereMath.advance_dir(surface_dir, heading, angle)
	heading = SphereMath.transport_heading(surface_dir, heading, angle)
	surface_dir = next_dir
	_apply_transform()


## The height field this actor walks on. [Game] hands it over when it spawns one,
## and every transform is placed on top of whatever the ground is doing there.
var terrain: Terrain = null


## Ground height under the actor right now (0 when no terrain is attached, which
## is what the unit tests use when they place an actor by hand).
func ground_height() -> float:
	if terrain == null:
		return 0.0
	return terrain.height_at(surface_dir)

## Makes this a red shot aimed at the player instead of a cyan shot aimed at the
## enemies. Called before [method setup].
## Tints the shot for the weapon that fired it, so the arsenal reads at a glance:
## cyan pulse, violet railgun, amber mortar.
func set_shot_color(tint: Color) -> void:
	var shot := get_node_or_null("Shot") as MeshInstance3D
	if shot == null:
		return
	var material := shot.material_override as StandardMaterial3D
	if material == null:
		return
	material.albedo_color = tint.lerp(Color.WHITE, 0.45)
	material.emission = tint


## Makes this a red shot aimed at the player instead of a cyan shot aimed at the
## enemies. Called before [method setup].
func set_hostile(is_hostile: bool) -> void:
	hostile = is_hostile
	if not is_hostile:
		return
	var shot := get_node_or_null("Shot") as MeshInstance3D
	if shot == null:
		return
	var material := shot.material_override as StandardMaterial3D
	if material == null:
		return
	material.albedo_color = Color(1.0, 0.62, 0.6, 1.0)
	material.emission = Color(1.0, 0.24, 0.3, 1.0)


func _apply_transform() -> void:
	var lift := ride_height
	if lob > 0.0 and lifetime > 0.0:
		# A shallow arc: highest at the middle of the flight, back down by the end.
		lift += lob * sin(PI * clampf(_age / lifetime, 0.0, 1.0))
	var world_position := surface_dir * (radius + ground_height() + lift)
	global_transform = Transform3D(SphereMath.orient(surface_dir, heading), world_position)
