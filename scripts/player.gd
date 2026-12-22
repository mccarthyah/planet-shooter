class_name Player
extends Node3D

## The player avatar. It always lives on the surface of the planet and is kept
## in the middle of the screen by [ChaseCamera].
##
## The node has no physics body: all movement happens here on the unit sphere
## ("surface direction"), which means the player can never fall off, get stuck on
## terrain or sink into the planet. A world position is always
## [code]surface_dir * radius[/code].
##
## The node is driven by [Game]: it calls [method step] once per frame, after the
## camera has been updated, so that stick input can be interpreted relative to
## what the player currently sees.

signal fired(direction: Vector3)
signal health_changed(health: int, max_health: int)
signal shield_changed(charges: int)
signal died()

## Speed along the surface, in world units per second.
@export var move_speed: float = 9.5
## How quickly the avatar swivels to face the aim direction (radians/second).
@export var turn_speed: float = 18.0
## Seconds between shots while the aim stick is held.
@export var fire_interval: float = 0.11
@export var max_health: int = 5
## Grace period after being hit, so a swarm cannot delete the player instantly.
@export var invulnerability_time: float = 0.9
## Fraction of [member fire_interval] used while rapid fire is active.
@export var rapid_fire_scale: float = 0.42
## Seconds one rapid-fire pickup lasts.
@export var rapid_fire_seconds: float = 6.0
## Hits a shield can absorb at the same time.
@export var max_shield_charges: int = 2

## Where the player sits on the planet (unit vector, planet centre -> player).
var surface_dir: Vector3 = Vector3.UP
## Radius of the planet this player walks on.
var radius: float = 30.0
## Compass direction (tangent, unit) the avatar is facing.
var facing: Vector3 = Vector3.FORWARD
var health: int = 5
var is_dead: bool = false
## Seconds of rapid fire left (0 when the gun runs at its normal rate).
var rapid_fire_time: float = 0.0
## Hits the shield can still absorb before the next one hurts.
var shield_charges: int = 0

var _fire_cooldown: float = 0.0
var _invulnerability: float = 0.0
var _move_heading: Vector3 = Vector3.ZERO
var _blink_timer: float = 0.0
var _death_tween: Tween

@onready var _body: MeshInstance3D = $Body
@onready var _shield: MeshInstance3D = $Shield


func _ready() -> void:
	health = max_health


## Puts the player back on the surface at [param spawn_dir] and heals it.
func reset(spawn_dir: Vector3, planet_radius: float) -> void:
	surface_dir = spawn_dir.normalized()
	radius = planet_radius
	health = max_health
	is_dead = false
	rapid_fire_time = 0.0
	shield_charges = 0
	_fire_cooldown = 0.0
	_invulnerability = 0.0
	_move_heading = Vector3.ZERO
	_blink_timer = 0.0
	facing = SphereMath.tangent_hint(surface_dir)
	# A restart can happen while the death animation is still playing.
	if _death_tween != null and _death_tween.is_valid():
		_death_tween.kill()
	scale = Vector3.ONE
	if _body != null:
		_body.visible = true
	_update_shield_visual()
	_apply_transform()
	health_changed.emit(health, max_health)


## One frame of movement, aiming and shooting. Called by [Game].
func step(delta: float) -> void:
	if is_dead:
		return

	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	_invulnerability = maxf(0.0, _invulnerability - delta)
	rapid_fire_time = maxf(0.0, rapid_fire_time - delta)
	_update_invulnerability_blink(delta)

	var camera := get_viewport().get_camera_3d()
	var cam_up := Vector3.FORWARD
	var cam_right := Vector3.RIGHT
	if camera != null:
		# The camera looks straight down at the player, so its own up/right axes
		# are already (almost) tangent to the planet: perfect stick basis.
		cam_up = SphereMath.project_tangent(camera.global_transform.basis.y, surface_dir).normalized()
		cam_right = SphereMath.project_tangent(camera.global_transform.basis.x, surface_dir).normalized()

	var move_input := TwinStickInput.move_vector()
	var aim_input := TwinStickInput.aim_vector()

	var aim_dir := _stick_aim(aim_input, cam_up, cam_right)
	var wants_fire := aim_dir != Vector3.ZERO
	if not wants_fire and camera != null and TwinStickInput.mouse_firing():
		aim_dir = _mouse_aim(camera)
		wants_fire = aim_dir != Vector3.ZERO

	_move(delta, move_input, cam_up, cam_right)

	var target := aim_dir
	if target == Vector3.ZERO:
		target = _move_heading
	if target != Vector3.ZERO:
		_face(target, delta)

	_apply_transform()

	if wants_fire and _fire_cooldown <= 0.0:
		_fire()


## Seconds between shots right now: rapid fire shortens it.
func shot_interval() -> float:
	if rapid_fire_time > 0.0:
		return fire_interval * clampf(rapid_fire_scale, 0.05, 1.0)
	return fire_interval


## Heals up to [member max_health]. Returns false when there was nothing to heal,
## so the caller can hand out something else instead (score, in our case).
func heal(amount: int) -> bool:
	if is_dead or amount <= 0 or health >= max_health:
		return false
	health = mini(max_health, health + amount)
	health_changed.emit(health, max_health)
	return true


## Gives - or extends - rapid fire. Stacks up to a few pickups' worth.
func add_rapid_fire(seconds: float) -> void:
	if is_dead or seconds <= 0.0:
		return
	var cap := rapid_fire_seconds * 3.0
	rapid_fire_time = minf(maxf(rapid_fire_time, 0.0) + seconds, cap)


## Adds shield charges, up to [member max_shield_charges].
func add_shield(charges: int = 1) -> void:
	if is_dead or charges <= 0:
		return
	var before := shield_charges
	shield_charges = clampi(shield_charges + charges, 0, max_shield_charges)
	if shield_charges != before:
		_update_shield_visual()
		shield_changed.emit(shield_charges)


## Applies damage unless the player is still in its invulnerability window.
## A shield charge eats the hit entirely instead of costing a heart.
func take_damage(amount: int) -> void:
	if is_dead or _invulnerability > 0.0:
		return
	if shield_charges > 0:
		shield_charges -= 1
		_invulnerability = invulnerability_time
		_update_shield_visual()
		shield_changed.emit(shield_charges)
		return
	health = maxi(0, health - amount)
	_invulnerability = invulnerability_time
	health_changed.emit(health, max_health)
	if health <= 0:
		_die()


func _stick_aim(aim_input: Vector2, cam_up: Vector3, cam_right: Vector3) -> Vector3:
	if aim_input.length_squared() < 0.02:
		return Vector3.ZERO
	var raw := cam_right * aim_input.x - cam_up * aim_input.y
	var tangent := SphereMath.project_tangent(raw, surface_dir)
	if tangent.length() < 0.05:
		return Vector3.ZERO
	return tangent.normalized()


## Aims at the point where the mouse ray crosses the player's tangent plane.
func _mouse_aim(camera: Camera3D) -> Vector3:
	var screen_position := get_viewport().get_mouse_position()
	var ray_origin := camera.project_ray_origin(screen_position)
	var ray_direction := camera.project_ray_normal(screen_position)
	# Plane through the player, perpendicular to the planet surface normal.
	var plane := Plane(surface_dir, surface_dir.dot(global_position))
	var hit: Variant = plane.intersects_ray(ray_origin, ray_direction)
	if hit == null:
		return Vector3.ZERO
	var world_hit: Vector3 = hit
	var tangent := SphereMath.project_tangent(world_hit - global_position, surface_dir)
	if tangent.length_squared() < 0.04:
		return Vector3.ZERO
	return tangent.normalized()


func _move(delta: float, move_input: Vector2, cam_up: Vector3, cam_right: Vector3) -> void:
	if move_input.length_squared() < 0.02:
		return
	var raw := cam_right * move_input.x - cam_up * move_input.y
	var heading := SphereMath.project_tangent(raw, surface_dir)
	if heading.length() < 0.05:
		return
	heading = heading.normalized()
	_move_heading = heading
	# Distance travelled / radius = angle swept along the great circle.
	var angle := move_speed * delta / maxf(radius, 1.0)
	surface_dir = SphereMath.advance_dir(surface_dir, heading, angle)


func _face(target: Vector3, delta: float) -> void:
	var wanted := SphereMath.project_tangent(target, surface_dir)
	if wanted.length_squared() < 0.0001:
		return
	wanted = wanted.normalized()
	var angle := facing.angle_to(wanted)
	if angle <= 0.0001:
		facing = wanted
		return
	# Signed turn direction around the surface normal (right-hand rule).
	var turn_sign := signf(surface_dir.dot(facing.cross(wanted)))
	var step_angle := minf(turn_speed * delta, angle) * turn_sign
	facing = SphereMath.project_tangent(facing.rotated(surface_dir, step_angle), surface_dir).normalized()


func _apply_transform() -> void:
	global_transform = Transform3D(SphereMath.orient(surface_dir, facing), surface_dir * radius)


func _fire() -> void:
	_fire_cooldown = shot_interval()
	fired.emit(facing)


func _update_shield_visual() -> void:
	if _shield != null:
		_shield.visible = shield_charges > 0


func _update_invulnerability_blink(delta: float) -> void:
	if _body == null:
		return
	if _invulnerability <= 0.0:
		_body.visible = true
		return
	_blink_timer += delta
	_body.visible = fmod(_blink_timer, 0.14) < 0.07


func _die() -> void:
	if is_dead:
		return
	is_dead = true
	if _body != null:
		_body.visible = true
	_death_tween = create_tween()
	_death_tween.tween_property(self, "scale", Vector3.ZERO, 0.3).set_trans(Tween.TRANS_BACK)
	died.emit()
