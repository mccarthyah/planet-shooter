class_name Terrain
extends Node3D

## Rocky outcrops scattered across the planet surface. They are solid: they block
## bullets and they block movement for the player, the enemies and the boss.
##
## Collision is the same cheap trick as everything else in the game - no physics,
## no meshes involved. Every rock is a point on the unit sphere plus a radius in
## world units, so:
## [br]- a shot is blocked when the arc it swept passes within that radius
##   ([method blocks_arc] on top of [method SphereMath.segment_distance]);
## [br]- a body is pushed back out along the great circle from the rock's centre
##   ([method resolve_move]), which is what makes you slide around a rock instead
##   of sticking to it.
##
## The layout is generated once from a seed: the same planet every run, with a
## clear circle around the spawn point so a run never starts inside a rock. The
## meshes are built in code so the project still has no imported assets.

## One solid rock: where it sits and how fat it is (world units along the surface).
class Rock:
	var dir: Vector3 = Vector3.UP
	## Radius on the surface, in world units. This is the collision radius.
	var radius: float = 2.0
	## How tall the mesh is, in world units.
	var height: float = 2.0

## How many rocks to scatter.
@export var rock_count: int = 14
@export var rock_radius_min: float = 1.6
@export var rock_radius_max: float = 3.4
## Gap left between two rocks so they never fuse into one long wall.
@export var rock_gap: float = 2.5
## Radius of the empty circle kept around the player's spawn point.
@export var spawn_clearance: float = 7.0
## Seed of the layout. The same seed is the same planet.
@export var layout_seed: int = 20261222

const ROCK_ALBEDO: Color = Color(0.24, 0.26, 0.33, 1.0)
const ROCK_EMISSION: Color = Color(0.05, 0.07, 0.11, 1.0)
const CRYSTAL_ALBEDO: Color = Color(0.45, 0.92, 1.0, 1.0)
const CRYSTAL_EMISSION: Color = Color(0.3, 0.85, 1.0, 1.0)

var radius: float = 30.0

var _rocks: Array[Rock] = []
var _rng := RandomNumberGenerator.new()
var _rock_material: StandardMaterial3D
var _crystal_material: StandardMaterial3D


## Builds the layout for a planet of [param planet_radius]. Safe to call twice -
## it clears what it built before.
func build(planet_radius: float, seed_value: int = layout_seed) -> void:
	radius = planet_radius
	layout_seed = seed_value
	for child in get_children():
		child.queue_free()
	_rocks.clear()
	_rng.seed = seed_value
	_make_materials()

	var attempts := 0
	var max_attempts := maxi(rock_count, 1) * 80
	while _rocks.size() < rock_count and attempts < max_attempts:
		attempts += 1
		var rock := Rock.new()
		rock.radius = _rng.randf_range(rock_radius_min, rock_radius_max)
		rock.height = rock.radius * _rng.randf_range(1.1, 2.0)
		rock.dir = _random_dir()
		if not _is_free(rock.dir, rock.radius):
			continue
		_rocks.append(rock)
		_build_tree(rock)


## The rocks currently standing on the planet (read-only use).
func rocks() -> Array[Rock]:
	return _rocks


## True when a shot travelling from [param from_dir] to [param to_dir] runs into
## a rock. Uses the swept arc, so a fast shot cannot pass through a rock.
func blocks_arc(from_dir: Vector3, to_dir: Vector3, padding: float = 0.0) -> bool:
	if _rocks.is_empty():
		return false
	var swept := from_dir.angle_to(to_dir) * radius
	for rock in _rocks:
		# Cheap reject first: a rock that is further from the start of the arc
		# than its own radius plus the whole sweep cannot possibly be on it.
		if rock.dir.angle_to(from_dir) * radius > rock.radius + swept + padding + 0.5:
			continue
		var gap := SphereMath.segment_distance(rock.dir, from_dir, to_dir) * radius
		if gap <= rock.radius + padding:
			return true
	return false


## True when a body of [param body_radius] standing at [param dir] overlaps a rock.
func overlaps(dir: Vector3, body_radius: float = 0.0) -> bool:
	for rock in _rocks:
		if rock.dir.angle_to(dir) * radius < rock.radius + body_radius:
			return true
	return false


## Slides a body from [param from_dir] towards [param to_dir], pushing it out of
## any rock it would have entered. Returns [param from_dir] when the body would
## end up wedged between rocks - standing still beats being shoved through one.
func resolve_move(from_dir: Vector3, to_dir: Vector3, body_radius: float = 0.0) -> Vector3:
	if _rocks.is_empty() or not overlaps(to_dir, body_radius):
		return to_dir
	var resolved := free_dir(to_dir, body_radius)
	if overlaps(resolved, maxf(body_radius - 0.05, 0.0)):
		return from_dir
	return resolved


## Pushes [param dir] out of every rock it is inside, leaving [param margin]
## clearance. Used for spawning actors and collectibles so nothing appears inside
## a rock.
func free_dir(dir: Vector3, margin: float = 0.5) -> Vector3:
	var result := dir.normalized()
	for pass_index in range(3):
		var moved := false
		for rock in _rocks:
			var limit := rock.radius + margin
			var gap := rock.dir.angle_to(result) * radius
			if gap >= limit:
				continue
			var away := SphereMath.project_tangent(result - rock.dir, result)
			if away.length_squared() < 0.000001:
				away = SphereMath.tangent_hint(rock.dir)
			# A hair of extra clearance so the body is never left exactly on the
			# boundary (which float error would then call "inside").
			result = SphereMath.advance_dir(result, away.normalized(), (limit - gap + 0.02) / radius)
			moved = true
		if not moved:
			break
	return result.normalized()


func _is_free(dir: Vector3, rock_radius: float) -> bool:
	# Keep the player's landing circle clear.
	if dir.angle_to(Vector3.UP) * radius < spawn_clearance + rock_radius:
		return false
	for other in _rocks:
		var gap := other.dir.angle_to(dir) * radius
		if gap < other.radius + rock_radius + rock_gap:
			return false
	return true


func _random_dir() -> Vector3:
	while true:
		var dir := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-1.0, 1.0)
		)
		if dir.length_squared() > 0.05:
			return dir.normalized()
	return Vector3.UP


func _make_materials() -> void:
	_rock_material = StandardMaterial3D.new()
	_rock_material.albedo_color = ROCK_ALBEDO
	_rock_material.roughness = 0.92
	_rock_material.metallic = 0.05
	_rock_material.emission_enabled = true
	_rock_material.emission = ROCK_EMISSION
	_rock_material.emission_energy_multiplier = 0.6

	_crystal_material = StandardMaterial3D.new()
	_crystal_material.albedo_color = CRYSTAL_ALBEDO
	_crystal_material.roughness = 0.2
	_crystal_material.emission_enabled = true
	_crystal_material.emission = CRYSTAL_EMISSION
	_crystal_material.emission_energy_multiplier = 1.8


## Builds one rock as a set of meshes: a rough cone body, a smaller shard leaning
## off it and a crystal at the tip so it reads as an obstacle at a glance.
func _build_tree(rock: Rock) -> void:
	var node := Node3D.new()
	node.name = "Rock"
	add_child(node)
	var bearing := SphereMath.tangent_hint(rock.dir)
	node.global_transform = Transform3D(
		SphereMath.orient(rock.dir, bearing), rock.dir * radius
	)

	var body := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = rock.radius * 0.45
	cone.bottom_radius = rock.radius
	cone.height = rock.height
	cone.radial_segments = 7
	cone.rings = 1
	body.mesh = cone
	body.material_override = _rock_material
	body.position = Vector3(0.0, rock.height * 0.5 - 0.25, 0.0)
	node.add_child(body)

	var shard := MeshInstance3D.new()
	var shard_mesh := CylinderMesh.new()
	shard_mesh.top_radius = 0.0
	shard_mesh.bottom_radius = rock.radius * 0.42
	shard_mesh.height = rock.height * 0.8
	shard_mesh.radial_segments = 5
	shard_mesh.rings = 1
	shard.mesh = shard_mesh
	shard.material_override = _rock_material
	shard.position = Vector3(rock.radius * 0.5, rock.height * 0.35, rock.radius * 0.15)
	shard.rotation = Vector3(0.0, 0.0, -0.35)
	node.add_child(shard)

	var crystal := MeshInstance3D.new()
	var crystal_mesh := SphereMesh.new()
	crystal_mesh.radius = maxf(rock.radius * 0.18, 0.18)
	crystal_mesh.height = crystal_mesh.radius * 2.4
	crystal_mesh.radial_segments = 6
	crystal_mesh.rings = 3
	crystal.mesh = crystal_mesh
	crystal.material_override = _crystal_material
	crystal.position = Vector3(0.0, rock.height - 0.1, 0.0)
	node.add_child(crystal)
