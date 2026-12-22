class_name Pickup
extends Node3D

## A collectible that pops out of the planet and floats above the surface until
## the player runs into it.
##
## Like every other actor it is positioned by a unit surface direction, so it
## cannot leave the sphere, and [Game] collects it with the same cheap angular
## distance test used for bullets and bites - no physics, no Area3D.
##
## Kinds
## [br]- [b]HEALTH[/b]: one heart back (score instead when already at full health)
## [br]- [b]RAPID_FIRE[/b]: the gun fires much faster for a few seconds
## [br]- [b]SHIELD[/b]: absorbs the next hit completely
## [br]- [b]EXPERIENCE[/b]: dropped by kills, buys an upgrade choice at each level
## [br]- [b]MAGNET[/b]: vacuums up every experience orb on the planet
## [br]- [b]NOVA[/b]: hurts and shoves every enemy around you
## [br]- [b]STASIS[/b]: slows every enemy down for a few seconds
## [br]- [b]SATELLITE[/b]: lends you an orbiting gun for a while
## [br]- [b]WEAPON[/b]: hands you the next weapon in the arsenal
##
## The look is built in the scene and tinted from [method color_for], so a new
## kind only needs a colour, a label and one line in [method Game._apply_pickup].

enum Kind {
	HEALTH,
	RAPID_FIRE,
	SHIELD,
	EXPERIENCE,
	MAGNET,
	NOVA,
	STASIS,
	SATELLITE,
	WEAPON,
}

const HEALTH_COLOR: Color = Color(0.35, 1.0, 0.55, 1.0)
const RAPID_FIRE_COLOR: Color = Color(1.0, 0.82, 0.25, 1.0)
const SHIELD_COLOR: Color = Color(0.42, 0.8, 1.0, 1.0)
const EXPERIENCE_COLOR: Color = Color(0.82, 0.95, 1.0, 1.0)
const MAGNET_COLOR: Color = Color(0.72, 0.5, 1.0, 1.0)
const NOVA_COLOR: Color = Color(1.0, 0.45, 0.25, 1.0)
const STASIS_COLOR: Color = Color(0.35, 1.0, 0.9, 1.0)
const SATELLITE_COLOR: Color = Color(0.75, 1.0, 0.35, 1.0)
const WEAPON_COLOR: Color = Color(0.62, 0.85, 1.0, 1.0)
## Experience orbs are smaller and swifter than the timed power-ups.
const EXPERIENCE_SIZE: float = 0.62

## Seconds before an uncollected pickup disappears.
@export var lifetime: float = 18.0
## Height above the surface the pickup floats at.
@export var hover_height: float = 1.0
## Amplitude of the up/down bob.
@export var bob_height: float = 0.18
@export var pulse_speed: float = 4.4
## Base emission of the core, pulsed while it waits to be collected.
@export var glow_energy: float = 1.7
## Experience carried by an orb of [constant Kind.EXPERIENCE].
@export var xp_amount: int = 1

var kind: Kind = Kind.HEALTH
var surface_dir: Vector3 = Vector3.UP
var radius: float = 30.0
var collected: bool = false

var _age: float = 0.0
var _bob: float = 0.0
var _size: float = 1.0

@onready var _core: MeshInstance3D = $Core
@onready var _ring: MeshInstance3D = $Ring
@onready var _glow: OmniLight3D = $Glow


static func color_for(p_kind: Kind) -> Color:
	match p_kind:
		Kind.RAPID_FIRE:
			return RAPID_FIRE_COLOR
		Kind.SHIELD:
			return SHIELD_COLOR
		Kind.EXPERIENCE:
			return EXPERIENCE_COLOR
		Kind.MAGNET:
			return MAGNET_COLOR
		Kind.NOVA:
			return NOVA_COLOR
		Kind.STASIS:
			return STASIS_COLOR
		Kind.SATELLITE:
			return SATELLITE_COLOR
		Kind.WEAPON:
			return WEAPON_COLOR
		_:
			return HEALTH_COLOR


static func label_for(p_kind: Kind) -> String:
	match p_kind:
		Kind.RAPID_FIRE:
			return "RAPID FIRE"
		Kind.SHIELD:
			return "SHIELD UP"
		Kind.EXPERIENCE:
			return "EXPERIENCE"
		Kind.MAGNET:
			return "MAGNET"
		Kind.NOVA:
			return "NOVA"
		Kind.STASIS:
			return "STASIS"
		Kind.SATELLITE:
			return "SATELLITE"
		Kind.WEAPON:
			return "WEAPON"
		_:
			return "+1 HEALTH"


## Places the pickup on the planet and tints it for [param p_kind]. [param
## amount] is only used by experience orbs.
func setup(p_kind: Kind, spawn_dir: Vector3, planet_radius: float, amount: int = 1) -> void:
	kind = p_kind
	xp_amount = maxi(amount, 1)
	_size = EXPERIENCE_SIZE if p_kind == Kind.EXPERIENCE else 1.0
	surface_dir = spawn_dir.normalized()
	radius = planet_radius
	collected = false
	_age = 0.0
	_bob = 0.0
	_apply_look()
	_apply_transform()


func _process(delta: float) -> void:
	if collected:
		return
	_age += delta
	if _age >= lifetime:
		collected = true
		queue_free()
		return
	_bob = sin(_age * 2.6) * bob_height * _size
	_apply_transform()
	var pulse := 1.0 + sin(_age * pulse_speed) * 0.22
	_set_emission(_core, glow_energy * pulse)
	if _glow != null:
		_glow.light_energy = 1.2 * pulse


## The height field this actor walks on. [Game] hands it over when it spawns one,
## and every transform is placed on top of whatever the ground is doing there.
var terrain: Terrain = null


## Ground height under the actor right now (0 when no terrain is attached, which
## is what the unit tests use when they place an actor by hand).
func ground_height() -> float:
	if terrain == null:
		return 0.0
	return terrain.resting_height(surface_dir, hull_radius())


## How far the pickup reaches past its centre, for terrain clearance.
func hull_radius() -> float:
	return 0.45 * _size


## Re-seats the pickup after [Game] has slid it along the surface (the MAGNETIZE
## perk pulls experience orbs towards the player).
func refresh_position() -> void:
	_apply_transform()


## True once the pickup has been grabbed or has timed out.
func is_expired() -> bool:
	return collected


func _apply_look() -> void:
	var color := color_for(kind)
	_tint(_core, color, 1.0)
	_tint(_ring, color.lightened(0.2), 0.5)
	if _glow != null:
		_glow.light_color = color


func _tint(mesh: MeshInstance3D, color: Color, alpha: float) -> void:
	if mesh == null:
		return
	var material := mesh.material_override as StandardMaterial3D
	if material == null:
		return
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.emission = color
	_set_emission(mesh, glow_energy)


func _set_emission(mesh: MeshInstance3D, strength: float) -> void:
	if mesh == null:
		return
	var material := mesh.material_override as StandardMaterial3D
	if material != null:
		material.emission_energy_multiplier = strength


func _apply_transform() -> void:
	var world_position := surface_dir * (radius + ground_height() + hover_height * _size + _bob)
	var orientation := SphereMath.orient(surface_dir, SphereMath.tangent_hint(surface_dir))
	global_transform = Transform3D(orientation.scaled(Vector3.ONE * _size), world_position)
