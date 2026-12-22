class_name Mine
extends Node3D

## A proximity mine dropped by the MINES weapon.
##
## It is placed on the surface like every other actor (a unit [member surface_dir]
## and the terrain's height under it), waits for [member arm_time] so it cannot go
## off in the player's own face, then hurts everything that comes within
## [member trigger_radius] of it. Because it sits in the world instead of being
## fired, it is the weapon that turns the gaps between the mountains into a trap.
##
## The look is built in code - a squat shell, a spinning ring and a light that
## blinks faster as it arms - so there is no scene to keep in sync with the script.

## How close an enemy has to get before it goes off (world units along the surface).
@export var trigger_radius: float = 2.4
## Radius the blast hurts (world units).
@export var blast_radius: float = 3.2
## Damage each enemy in the blast takes.
@export var damage: int = 2
## Seconds before it starts feeling for a victim.
@export var arm_time: float = 0.35
## Seconds before an untriggered mine gives up and disappears.
@export var lifetime: float = 14.0
## How high above the ground the mine floats.
@export var hover_height: float = 0.5

var surface_dir: Vector3 = Vector3.UP
var radius: float = 30.0
var alive: bool = true
## True once the mine has finished arming and will detonate.
var armed: bool = false

var _age: float = 0.0
var _spin: float = 0.0
var _ring: MeshInstance3D = null
var _glow: OmniLight3D = null
var _shell_material: StandardMaterial3D = null

## The height field this actor is placed on, handed over by [Game].
var terrain: Terrain = null


func _ready() -> void:
	_build_look()


func setup(spawn_dir: Vector3, planet_radius: float) -> void:
	surface_dir = spawn_dir.normalized()
	radius = planet_radius
	_age = 0.0
	armed = false
	alive = true
	_apply_transform()


## One frame: age, blink, and let [Game] know when a mine gives up.
func step(delta: float) -> void:
	if not alive:
		return
	_age += delta
	armed = _age >= arm_time
	if _age >= lifetime:
		alive = false
		return
	_spin += delta * (5.0 if armed else 1.5)
	if _ring != null:
		_ring.rotation.y = _spin
	if _ring != null:
		_ring.rotation.x = _spin * 0.35
	if _glow != null:
		var blink := 0.5 + 0.5 * sin(_age * (14.0 if armed else 4.0))
		_glow.light_energy = 0.6 + 0.9 * blink
	if _shell_material != null:
		var energy := 1.2 + 1.6 * (0.5 + 0.5 * sin(_age * (14.0 if armed else 4.0)))
		_shell_material.emission_energy_multiplier = energy


func ground_height() -> float:
	if terrain == null:
		return 0.0
	return terrain.resting_height(surface_dir, 0.4)


func _apply_transform() -> void:
	var world_position := surface_dir * (radius + ground_height() + hover_height)
	global_transform = Transform3D(SphereMath.orient(surface_dir, _spin_bearing()), world_position)


## A stable tangent so the disc does not flip as the ring spins.
func _spin_bearing() -> Vector3:
	return SphereMath.tangent_hint(surface_dir)


func _build_look() -> void:
	_shell_material = StandardMaterial3D.new()
	_shell_material.albedo_color = Color(0.32, 0.95, 0.55, 1.0)
	_shell_material.metallic = 0.35
	_shell_material.roughness = 0.25
	_shell_material.emission_enabled = true
	_shell_material.emission = Color(0.3, 1.0, 0.5, 1.0)
	_shell_material.emission_energy_multiplier = 1.2

	var shell := MeshInstance3D.new()
	shell.name = "Shell"
	var sphere := SphereMesh.new()
	sphere.radius = 0.26
	sphere.height = 0.3
	sphere.radial_segments = 10
	sphere.rings = 4
	shell.mesh = sphere
	shell.material_override = _shell_material
	shell.position = Vector3(0.0, 0.12, 0.0)
	add_child(shell)

	_ring = MeshInstance3D.new()
	_ring.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.34
	torus.outer_radius = 0.46
	torus.rings = 12
	torus.ring_segments = 6
	_ring.mesh = torus
	_ring.material_override = _shell_material
	add_child(_ring)

	_glow = OmniLight3D.new()
	_glow.name = "Glow"
	_glow.light_color = Color(0.45, 1.0, 0.6, 1.0)
	_glow.light_energy = 0.8
	_glow.omni_range = 2.6
	_glow.position = Vector3(0.0, 0.2, 0.0)
	add_child(_glow)
