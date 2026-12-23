class_name Terrain
extends Node3D

## The planet's relief: rolling hills, mountains, valleys and the rock outcrops
## standing on them.
##
## [b]Heights[/b] are a small sum of smooth bumps on the sphere. Each bump is a
## Gaussian in the chord distance from its centre, which is both cheap
## ([code]exp[/code] over a dot product, no trigonometry) and smooth enough that
## gradients are well behaved. [method height_at] is the single source of truth:
## the displaced planet mesh, every actor's altitude, passability and the camera
## all read from it, so what you see is exactly what you collide with.
##
## [b]Altitude[/b] is measured from [member radius] (the base sphere). An actor's
## world position is [code]dir * (radius + height_at(dir))[/code], so the ship
## visibly rises over a hill and drops into a valley.
##
## [b]Passability[/b] is slope, not height. Anything gentler than
## [member max_walk_slope] can be climbed; a mountain flank steeper than that
## stops the player, the enemies and the boss, and a body slides along the contour
## instead of sticking to the face. Bullets skim the terrain too, and a cliff
## steeper than [member bullet_cliff_slope] stops them - which is what makes high
## ground real cover.
##
## [b]Rocks[/b] are solid props on top of all that: they block shots and bodies
## the same way they always did.

## One solid rock prop. Where it sits and how fat it is (world units).
class Rock:
	var dir: Vector3 = Vector3.UP
	## Radius on the surface, in world units. This is the collision radius.
	var radius: float = 2.0
	## How tall the mesh is, in world units.
	var height: float = 2.0

## One bump in the height field.
class Feature:
	var dir: Vector3 = Vector3.UP
	## Peak height above the base sphere, in world units. Negative digs a valley.
	var height: float = 3.0
	## Falloff width, as a chord distance between 0 and 2 (2 is the antipode).
	var width: float = 0.2

## Preloaded (rather than `load`ed by path) so the exporter is guaranteed to pack
## it: a runtime `load()` of a string path can be missed by the dependency scan.
const ROCK_SHADER: Shader = preload("res://shaders/rock.gdshader")

const CRYSTAL_ALBEDO: Color = Color(0.45, 0.92, 1.0, 1.0)
const CRYSTAL_EMISSION: Color = Color(0.3, 0.85, 1.0, 1.0)

## --- relief -----------------------------------------------------------------
@export var hill_count: int = 5
@export var mountain_count: int = 3
@export var valley_count: int = 2
@export var hill_height_min: float = 2.5
@export var hill_height_max: float = 4.5
@export var mountain_height_min: float = 6.0
@export var mountain_height_max: float = 9.0
@export var valley_height_min: float = 2.0
@export var valley_height_max: float = 3.5
## Segments of the displaced planet mesh (columns, rows).
@export var mesh_columns: int = 96
@export var mesh_rows: int = 48
## Rise over run (world units) above which the ground cannot be walked up. 0.7 is
## about 35 degrees.
@export var max_walk_slope: float = 0.7
## Rise over run above which a cliff stops a shot.
@export var bullet_cliff_slope: float = 1.0

## --- rocks ------------------------------------------------------------------
@export var rock_count: int = 9
@export var rock_radius_min: float = 1.4
@export var rock_radius_max: float = 2.8
@export var rock_gap: float = 3.0
## --- hull clearance ---------------------------------------------------------
## Spacing between the bearings sampled around a hull, in world units: the wider
## the hull, the more samples it gets.
@export var hull_sample_spacing: float = 0.45
## Ceiling on those bearings, so a very wide hull cannot get expensive.
@export var hull_max_samples: int = 20
## How far the belly of a hull floats above the highest ground under it, in world
## units, so the model never grazes the relief triangles.
@export var hull_clearance: float = 0.15
## Radius of the gentle circle kept around the player's spawn point.
@export var spawn_clearance: float = 8.0
@export var layout_seed: int = 20261222

var radius: float = 30.0

var _features: Array[Feature] = []
var _rocks: Array[Rock] = []
var _rng := RandomNumberGenerator.new()
var _crystal_material: StandardMaterial3D


## Builds the whole planet: height field, displaced surface mesh (handed to
## [param planet_mesh] when given) and the rock props.
func build(planet_radius: float, seed_value: int = layout_seed, planet_mesh: MeshInstance3D = null) -> void:
	radius = planet_radius
	layout_seed = seed_value
	for child in get_children():
		child.queue_free()
	_features.clear()
	_rocks.clear()
	_rng.seed = seed_value
	_make_materials()
	_make_features()
	if planet_mesh != null:
		planet_mesh.mesh = _build_surface_mesh()
		_tune_planet_material(planet_mesh)
	_place_rocks()


# --- the height field --------------------------------------------------------

## Ground height above the base sphere at [param dir], in world units.
func height_at(dir: Vector3) -> float:
	var total := 0.0
	for feature in _features:
		var chord_squared := maxf(2.0 - 2.0 * dir.dot(feature.dir), 0.0)
		total += feature.height * exp(-chord_squared / (feature.width * feature.width))
	return total


## Steepness at [param dir] as rise over run (0 is flat, 1 is 45 degrees).
func slope_at(dir: Vector3) -> float:
	return gradient_at(dir).length()


## Uphill direction at [param dir], as a tangent vector whose length is the slope.
func gradient_at(dir: Vector3) -> Vector3:
	var lateral := SphereMath.tangent_hint(dir)
	var forward := dir.cross(lateral).normalized()
	var step := 0.25 / maxf(radius, 1.0)
	var along := (height_at(SphereMath.advance_dir(dir, lateral, step)) - height_at(SphereMath.advance_dir(dir, lateral, -step))) * 0.5
	var across := (height_at(SphereMath.advance_dir(dir, forward, step)) - height_at(SphereMath.advance_dir(dir, forward, -step))) * 0.5
	return (lateral * along + forward * across) / 0.25


## True where the ground is gentle enough to walk on.
func walkable_at(dir: Vector3) -> bool:
	return slope_at(dir) <= max_walk_slope


## Where a body standing on [param dir] actually is in world space.
func surface_position(dir: Vector3) -> Vector3:
	return dir * (radius + height_at(dir))


## Outward normal of the hillside at [param dir] (the sphere's normal on flat
## ground, tilted into the slope elsewhere).
func surface_normal(dir: Vector3) -> Vector3:
	return (dir - gradient_at(dir)).normalized()


## Highest ground anywhere under a hull of radius [param footprint] centred on
## [param dir].
##
## A body is not a point: on a mountainside the uphill wing is half a metre into
## the slope while the centre is still clear, and the nose of the ship reaches
## further than its wings do. Measuring only [method height_at] buries that half of
## the model in the rock, so everything that sits on the terrain asks for the
## ground under its whole footprint instead. The two rings are offset by half a
## step so a bump cannot hide between the bearings of one of them.
func support_height(dir: Vector3, footprint: float = 0.0) -> float:
	var top := height_at(dir)
	if footprint <= 0.01:
		return top
	var reach := footprint / maxf(radius, 1.0)
	var lateral := SphereMath.tangent_hint(dir)
	var forward := dir.cross(lateral).normalized()
	var samples := clampi(
		ceili(TAU * footprint / maxf(hull_sample_spacing, 0.05)), 4, maxi(hull_max_samples, 4)
	)
	var inner := maxi(int(float(samples) * 0.5), 3)
	for i in samples:
		var phi := TAU * float(i) / float(samples)
		top = maxf(top, height_at(SphereMath.advance_dir(dir, lateral * cos(phi) + forward * sin(phi), reach)))
	for i in inner:
		var phi := TAU * (float(i) + 0.5) / float(inner)
		top = maxf(
			top,
			height_at(SphereMath.advance_dir(dir, lateral * cos(phi) + forward * sin(phi), reach * 0.55))
		)
	return top


## Where a hull of radius [param footprint] rests: the highest ground under it,
## plus a hair of clearance. This is what an actor's transform is lifted onto, so
## no part of the model ever ends up below the ground it is standing on.
func resting_height(dir: Vector3, footprint: float = 0.0) -> float:
	return support_height(dir, footprint) + hull_clearance


# --- movement ----------------------------------------------------------------

## Moves a body from [param from_dir] towards [param to_dir], and returns where it
## actually ends up: pushed out of any rock it would have entered, and stopped or
## slid along the contour when the ground ahead is too steep to climb.
func resolve_move(from_dir: Vector3, to_dir: Vector3, body_radius: float = 0.0, footprint: float = 0.0) -> Vector3:
	var target := to_dir
	if overlaps(target, body_radius):
		target = free_dir(target, body_radius)
		if overlaps(target, maxf(body_radius - 0.05, 0.0)):
			return from_dir
	if not too_steep_between(from_dir, target, footprint):
		return target
	# Too steep: try to walk along the hillside instead of into it.
	var slid := _slide_along(from_dir, target)
	if slid != Vector3.ZERO and not too_steep_between(from_dir, slid, footprint):
		return slid
	return from_dir


## True when walking from [param from_dir] to [param to_dir] means climbing
## something steeper than [member max_walk_slope] - either the climb itself or the
## steepest ground the path crosses halfway.
##
## With a [param footprint] this is asked of the whole hull instead of its centre:
## the hull's height is the highest ground under all of it, so the ship is refused
## as soon as any part of it would have to climb a face - the nose included, which
## reaches further forward than the centre-only test can see. That is what stops the
## ship at the foot of a mountain instead of half a metre inside it.
func too_steep_between(from_dir: Vector3, to_dir: Vector3, footprint: float = 0.0) -> bool:
	var run := from_dir.angle_to(to_dir) * radius
	if run <= 0.0001:
		return false
	# Cheap bail-out: where the ground itself climbs at twice the walkable limit,
	# no amount of hull sampling is going to save the step, and the footprint rings
	# are the most expensive query in the game. The mountains are exactly where this
	# fires, which is also where every actor keeps probing.
	if footprint > 0.01:
		var travel := SphereMath.project_tangent(to_dir - from_dir, from_dir)
		if travel.length_squared() > 0.000001:
			var uphill_now := gradient_at(to_dir).dot(travel.normalized())
			if uphill_now > max_walk_slope * 2.0:
				return true
	var rise := support_height(to_dir, footprint) - support_height(from_dir, footprint)
	if rise / run > max_walk_slope:
		return true
	if footprint > 0.01:
		# The footprint already samples the ground well past the centre, all the way
		# round the hull, so there is nothing left for a halfway sample to catch.
		return false
	var middle := (from_dir + to_dir).normalized()
	var half := (support_height(middle, footprint) - support_height(from_dir, footprint)) / (run * 0.5)
	return half > max_walk_slope


## Slides the intended step along the hillside: the component heading into the
## slope is dropped, the component across it is kept.
func _slide_along(from_dir: Vector3, to_dir: Vector3) -> Vector3:
	var direction := SphereMath.project_tangent(to_dir - from_dir, from_dir)
	if direction.length_squared() < 0.000001:
		return Vector3.ZERO
	direction = direction.normalized()
	var uphill := gradient_at(from_dir)
	if uphill.length_squared() < 0.000001:
		return Vector3.ZERO
	uphill = uphill.normalized()
	var sideways := direction - uphill * direction.dot(uphill)
	if sideways.length_squared() < 0.000001:
		return Vector3.ZERO
	var distance := from_dir.angle_to(to_dir)
	return SphereMath.advance_dir(from_dir, sideways.normalized(), distance)


## True when a shot travelling from [param from_dir] to [param to_dir] runs into a
## rock.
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


## True when the cliff between the two ends of a shot stops it.
func blocks_bullet_path(from_dir: Vector3, to_dir: Vector3) -> bool:
	var run := from_dir.angle_to(to_dir) * radius
	if run <= 0.0001:
		return false
	var rise := height_at(to_dir) - height_at(from_dir)
	return rise / run > bullet_cliff_slope


## True when a body of [param body_radius] standing at [param dir] overlaps a rock.
func overlaps(dir: Vector3, body_radius: float = 0.0) -> bool:
	for rock in _rocks:
		if rock.dir.angle_to(dir) * radius < rock.radius + body_radius:
			return true
	return false


## Pushes [param dir] out of every rock it is inside and off impassable ground, so
## nothing is ever spawned where it cannot be reached.
func free_dir(dir: Vector3, margin: float = 0.5) -> Vector3:
	var result := free_of_rocks(dir, margin)
	if walkable_at(result):
		return result.normalized()
	# Standing on a mountain face: walk downhill until the ground is gentle. The
	# gradient is recomputed each step, because a face that curves is exactly where
	# a fixed downhill direction would walk off a cliff.
	for step_index in range(14):
		var downhill: Vector3 = -gradient_at(result)
		if downhill.length_squared() < 0.000001:
			break
		result = SphereMath.advance_dir(result, downhill.normalized(), 0.05)
		if walkable_at(result):
			return free_of_rocks(result, margin)
	# Still on a face: spiral outwards looking for a spot that is both gentle and
	# clear. This is the last resort, so spawns never end up inside a mountain.
	var bearing := SphereMath.tangent_hint(result)
	for ring in range(1, 7):
		for side in 10:
			var turn := TAU * float(side) / 10.0
			var probe := SphereMath.advance_dir(result, bearing.rotated(result, turn), 0.06 * float(ring))
			if walkable_at(probe) and not overlaps(probe, margin):
				return probe
	return free_of_rocks(result, margin)


## Pushes [param dir] out of any rock it is inside, without caring about the
## slope. Used as the last step of [method free_dir].
func free_of_rocks(dir: Vector3, margin: float = 0.5) -> Vector3:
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
			result = SphereMath.advance_dir(result, away.normalized(), (limit - gap + 0.02) / radius)
			moved = true
		if not moved:
			break
	return result.normalized()


## The rocks currently standing on the planet (read-only use).
func rocks() -> Array[Rock]:
	return _rocks


# --- generation ---------------------------------------------------------------

func _make_features() -> void:
	var wanted := hill_count + mountain_count + valley_count
	var attempts := 0
	while _features.size() < wanted and attempts < wanted * 120:
		attempts += 1
		var feature := Feature.new()
		feature.dir = _random_dir()
		var keeper := _features.size() < hill_count
		var mountain := _features.size() < hill_count + mountain_count
		if keeper:
			feature.height = _rng.randf_range(hill_height_min, hill_height_max)
			feature.width = _rng.randf_range(0.20, 0.30)
		elif mountain:
			feature.height = _rng.randf_range(mountain_height_min, mountain_height_max)
			feature.width = _rng.randf_range(0.10, 0.15)
		else:
			feature.height = -_rng.randf_range(valley_height_min, valley_height_max)
			feature.width = _rng.randf_range(0.16, 0.24)
		# Keep the landing circle gentle: no bump whose flank reaches the spawn.
		if feature.dir.angle_to(Vector3.UP) * radius < spawn_clearance + feature.width * radius * 2.0:
			continue
		var clash := false
		for other in _features:
			if other.dir.angle_to(feature.dir) * radius < (other.width + feature.width) * radius * 0.9:
				clash = true
				break
		if clash:
			continue
		_features.append(feature)


func _place_rocks() -> void:
	var attempts := 0
	var max_attempts := maxi(rock_count, 1) * 90
	while _rocks.size() < rock_count and attempts < max_attempts:
		attempts += 1
		var rock := Rock.new()
		rock.radius = _rng.randf_range(rock_radius_min, rock_radius_max)
		rock.height = rock.radius * _rng.randf_range(1.1, 1.8)
		rock.dir = _random_dir()
		if not _is_free(rock):
			continue
		_rocks.append(rock)
		_build_tree(rock)


func _is_free(rock: Rock) -> bool:
	# Keep the player's landing circle clear.
	if rock.dir.angle_to(Vector3.UP) * radius < spawn_clearance + rock.radius:
		return false
	# Props belong on ground you can actually stand next to.
	if slope_at(rock.dir) > max_walk_slope * 0.8:
		return false
	for other in _rocks:
		var gap := other.dir.angle_to(rock.dir) * radius
		if gap < other.radius + rock.radius + rock_gap:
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


# --- meshes -------------------------------------------------------------------

## Takes the vertex layout of a plain sphere (so the winding, UVs and triangle
## count are exactly the engine's) and pushes every vertex out to the height
## field. Normals come from the analytic gradient, so hills shade smoothly.
func _build_surface_mesh() -> Mesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = mesh_columns
	sphere.rings = mesh_rows
	var arrays: Array = sphere.get_mesh_arrays()
	if arrays.is_empty():
		# Should never happen, but a plain sphere beats an invisible planet.
		return sphere

	var base_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var base_uvs: PackedVector2Array = PackedVector2Array()
	if arrays.size() > Mesh.ARRAY_TEX_UV and arrays[Mesh.ARRAY_TEX_UV] != null:
		base_uvs = arrays[Mesh.ARRAY_TEX_UV]
	var base_index: PackedInt32Array = PackedInt32Array()
	if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] != null:
		base_index = arrays[Mesh.ARRAY_INDEX]

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(base_verts.size())
	normals.resize(base_verts.size())
	for i in range(base_verts.size()):
		var dir := base_verts[i]
		if dir.length_squared() < 0.25:
			dir = Vector3.UP
		dir = dir.normalized()
		verts[i] = surface_position(dir)
		normals[i] = surface_normal(dir)

	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = normals
	if base_uvs.size() == verts.size():
		out[Mesh.ARRAY_TEX_UV] = base_uvs
	if not base_index.is_empty():
		out[Mesh.ARRAY_INDEX] = base_index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return mesh


func _make_materials() -> void:
	_crystal_material = StandardMaterial3D.new()
	_crystal_material.albedo_color = CRYSTAL_ALBEDO
	_crystal_material.roughness = 0.2
	_crystal_material.emission_enabled = true
	_crystal_material.emission = CRYSTAL_EMISSION
	_crystal_material.emission_energy_multiplier = 1.8


## Every rock gets its own copy of the rock shader with a random seed, so no two
## props wear the same grain.
func _make_rock_material(seed_offset: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = ROCK_SHADER
	material.set_shader_parameter("seed_offset", seed_offset)
	return material


## Hands the planet material the numbers it cannot know by itself: where the base
## sphere is (so it can read the relief height off each vertex) and the range the
## height field spans (so altitude can be normalised into a biome ramp).
func _tune_planet_material(planet_mesh: MeshInstance3D) -> void:
	var material := planet_mesh.material_override as ShaderMaterial
	if material == null:
		return
	var low := 0.0
	var high := 0.0
	for feature in _features:
		if feature.height < 0.0:
			low += feature.height
		else:
			high += feature.height
	material.set_shader_parameter("base_radius", radius)
	material.set_shader_parameter("height_low", low - 0.5)
	material.set_shader_parameter("height_high", high + 0.5)


## Builds one rock as a set of meshes: a rough cone body, a smaller shard leaning
## off it and a crystal at the tip so it reads as an obstacle at a glance.
func _build_tree(rock: Rock) -> void:
	var node := Node3D.new()
	node.name = "Rock"
	add_child(node)
	var bearing := SphereMath.tangent_hint(rock.dir)
	node.global_transform = Transform3D(
		SphereMath.orient(rock.dir, bearing), surface_position(rock.dir)
	)

	var material := _make_rock_material(_rng.randf_range(0.0, 30.0))
	var body := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = rock.radius * 0.45
	cone.bottom_radius = rock.radius
	cone.height = rock.height
	cone.radial_segments = 7
	cone.rings = 1
	body.mesh = cone
	body.material_override = material
	body.position = Vector3(0.0, rock.height * 0.5 - 0.3, 0.0)
	node.add_child(body)

	var shard := MeshInstance3D.new()
	var shard_mesh := CylinderMesh.new()
	shard_mesh.top_radius = 0.0
	shard_mesh.bottom_radius = rock.radius * 0.42
	shard_mesh.height = rock.height * 0.8
	shard_mesh.radial_segments = 5
	shard_mesh.rings = 1
	shard.mesh = shard_mesh
	shard.material_override = material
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
	crystal.position = Vector3(0.0, rock.height - 0.15, 0.0)
	node.add_child(crystal)
