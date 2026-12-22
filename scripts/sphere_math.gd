class_name SphereMath
extends RefCounted

## Small helpers for doing gameplay math on the surface of a sphere.
##
## The whole game keeps everything relative to a single unit vector: the
## [i]surface direction[/i] of an actor (where it sits on the planet). A position
## in world space is then simply [code]surface_dir * radius[/code], which means
## movement, spawning and collision tests never need the physics engine and never
## drift off the planet.
##
## Conventions used everywhere:
## [br]- [b]up[/b]: the unit vector from the planet centre through the actor.
## [br]- [b]heading[/b]: a unit vector perpendicular to [code]up[/code] (tangent),
##   i.e. the compass direction the actor is moving towards.
## [br]- Great circle travel is an exact rotation of [code]dir[/code] towards
##   [code]heading[/code] by an angle of [code]distance / radius[/code].

const EPSILON: float = 0.0001


## Removes the component of [param vector] that points along [param up], leaving
## a vector that lies flat on the tangent plane.
static func project_tangent(vector: Vector3, up: Vector3) -> Vector3:
	return vector - up * vector.dot(up)


## A unit vector perpendicular to [param up], used whenever we need "some"
## tangent direction (initial facing, camera roll reference, ...).
static func tangent_hint(up: Vector3) -> Vector3:
	var reference := Vector3.UP
	if absf(up.dot(reference)) > 0.9:
		reference = Vector3.FORWARD
	var tangent := up.cross(reference)
	if tangent.length_squared() < EPSILON * EPSILON:
		return Vector3.FORWARD
	return tangent.normalized()


## Exact great-circle step: returns the new surface direction after travelling
## [param angle] radians (distance / radius) from [param dir] towards [param heading].
static func advance_dir(dir: Vector3, heading: Vector3, angle: float) -> Vector3:
	var moved := dir * cos(angle) + heading * sin(angle)
	if moved.length_squared() < EPSILON * EPSILON:
		return dir
	return moved.normalized()


## Angular distance (radians) from [param point] to the great-circle segment that
## runs from [param from_dir] to [param to_dir].
##
## A projectile only ever knows where it was and where it ended up, so testing the
## point it landed on would let a fast shot skip straight past an enemy that sat
## between the two. Testing the swept arc cannot: the distance is zero whenever the
## target is anywhere along the line the shot just travelled.
static func segment_distance(point: Vector3, from_dir: Vector3, to_dir: Vector3) -> float:
	var a := from_dir.normalized()
	var b := to_dir.normalized()
	var p := point.normalized()
	var normal := a.cross(b)
	if normal.length_squared() < EPSILON * EPSILON:
		return minf(p.angle_to(a), p.angle_to(b))
	normal = normal.normalized()
	# How far the point sits off the segment's great circle.
	var off_plane: float = asin(clampf(p.dot(normal), -1.0, 1.0))
	var in_plane := p - normal * p.dot(normal)
	if in_plane.length_squared() < EPSILON * EPSILON:
		# Right on the axis: every point of the circle is 90 degrees away.
		return PI * 0.5
	in_plane = in_plane.normalized()
	var span_a := in_plane.angle_to(a)
	var span_b := in_plane.angle_to(b)
	# The point is inside the arc when it is not further from either end than the
	# two ends are from each other.
	if span_a + span_b <= a.angle_to(b) + EPSILON:
		return absf(off_plane)
	return minf(p.angle_to(a), p.angle_to(b))


## Companion of [method advance_dir]: rotates the heading by the same angle so it
## stays tangent to the surface while we travel along a great circle.
static func transport_heading(dir: Vector3, heading: Vector3, angle: float) -> Vector3:
	var moved := heading * cos(angle) - dir * sin(angle)
	if moved.length_squared() < EPSILON * EPSILON:
		return heading
	return moved.normalized()


## Rotates [param vector] by the same rotation that carries [param from_dir] onto
## [param to_dir]. Used to keep the camera roll stable while the player runs
## around the planet.
static func transport(vector: Vector3, from_dir: Vector3, to_dir: Vector3) -> Vector3:
	var axis := from_dir.cross(to_dir)
	var angle := from_dir.angle_to(to_dir)
	if axis.length_squared() < EPSILON * EPSILON:
		return project_tangent(vector, to_dir).normalized()
	return vector.rotated(axis.normalized(), angle)


## Builds an orientation basis whose local +Y is [param up] (surface normal) and
## whose local -Z points along [param forward] (Godot's "facing" direction).
static func orient(up: Vector3, forward: Vector3) -> Basis:
	var y: Vector3 = up.normalized()
	var flattened: Vector3 = project_tangent(forward, y)
	if flattened.length_squared() < EPSILON * EPSILON:
		flattened = tangent_hint(y)
	flattened = flattened.normalized()
	var z: Vector3 = -flattened
	var x: Vector3 = y.cross(z).normalized()
	return Basis(x, y, z)


## A random unit vector on the tangent plane at [param up] (a random compass
## bearing). Used to pick where enemies spawn around the player.
static func random_bearing(rng: RandomNumberGenerator, up: Vector3) -> Vector3:
	var first := tangent_hint(up)
	var second := up.cross(first).normalized()
	var phi := rng.randf() * TAU
	return (first * cos(phi) + second * sin(phi)).normalized()


## Random angular spread around [param heading], handy for shotgun-style weapons
## or for giving enemy movement a little wobble.
static func spread(heading: Vector3, up: Vector3, max_angle: float, rng: RandomNumberGenerator) -> Vector3:
	if max_angle <= 0.0:
		return heading
	var rotated := heading.rotated(up.normalized(), rng.randf_range(-max_angle, max_angle))
	return project_tangent(rotated, up).normalized()
