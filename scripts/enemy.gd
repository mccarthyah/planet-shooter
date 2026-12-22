class_name Enemy
extends Node3D

## A spiky drone that walks across the planet towards the player.
##
## Like the player it lives on the unit sphere: it stores [member surface_dir]
## and walks along the great circle that leads to the player. That keeps the
## path correct anywhere on the sphere (including "over" the curvature) without
## any navmesh or physics.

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

const ELITE_ALBEDO: Color = Color(0.72, 0.34, 0.95, 1.0)
const ELITE_EMISSION: Color = Color(0.55, 0.18, 0.9, 1.0)

var surface_dir: Vector3 = Vector3.UP
var heading: Vector3 = Vector3.FORWARD
var radius: float = 30.0
var health: int = 3
## True for the big purple ones that only start showing up from wave 2 on.
var elite: bool = false

var _dying: bool = false
var _size: float = 1.0
var _flash: float = 0.0
var _squash: float = 1.0

@onready var _core: MeshInstance3D = $Core
@onready var _ring: MeshInstance3D = $Ring


## Places the enemy on the planet and lets the wave scale its speed.
func setup(spawn_dir: Vector3, planet_radius: float, speed_multiplier: float) -> void:
	surface_dir = spawn_dir.normalized()
	radius = planet_radius
	health = max_health
	speed = maxf(0.5, speed * speed_multiplier)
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
	_size = maxf(elite_size, 1.0)
	_apply_elite_look()


func is_elite() -> bool:
	return elite


## Walks one frame towards [param target_dir] (the player's surface direction).
func step(delta: float, target_dir: Vector3) -> void:
	if _dying:
		return
	var towards := SphereMath.project_tangent(target_dir, surface_dir)
	if towards.length_squared() > 0.000001:
		heading = towards.normalized()
		var angle := speed * delta / maxf(radius, 1.0)
		surface_dir = SphereMath.advance_dir(surface_dir, heading, angle)
	_update_flash(delta)
	_apply_transform()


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


func _die() -> void:
	_dying = true
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ZERO, 0.18).set_trans(Tween.TRANS_BACK)
	tween.tween_callback(queue_free)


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
	global_transform = Transform3D(orientation, surface_dir * radius)
