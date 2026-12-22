extends Node

## Headless gameplay self-test.
##
## Boots the real game scene, drives it with simulated stick input for a few
## seconds and asserts the things that are easy to break and hard to see:
## running around the sphere, the player staying planted on its surface, the
## camera keeping the player centred, aiming/firing, spawning, bullet hits,
## damage, invulnerability and the touch stick layer that the web build uses.
##
## Run it (no display needed):
##   godot --headless --path . --fixed-fps 60 res://tests/headless_smoke.tscn
##
## Exits with code 0 when everything passes, 1 otherwise, so CI can gate on it.

const MAIN_SCENE: PackedScene = preload("res://scenes/main.tscn")
const BULLET_SCENE: PackedScene = preload("res://scenes/bullet.tscn")

const RUN_TIME: float = 5.0
const ATOL: float = 0.01

var _game: Game
var _player: Player
var _camera: Camera3D

var _checks: int = 0
var _failures: int = 0
var _elapsed: float = 0.0

var _start_dir: Vector3 = Vector3.UP
var _hit_target: Enemy
var _hit_health: int = 0

var _did_move: bool = false
var _did_shoot: bool = false
var _did_spawn: bool = false
var _did_hit: bool = false
var _did_damage: bool = false
var _did_touch: bool = false


func _ready() -> void:
	_game = MAIN_SCENE.instantiate() as Game
	add_child(_game)

	_player = _game.get_node_or_null("Entities/Player") as Player
	_camera = get_viewport().get_camera_3d()
	if _player == null or _camera == null:
		_check("game scene instanced (player + camera)", false)
		_finish()
		return

	_check("touch stick widget is part of the scene", _game.get_node_or_null("TouchSticks") is TouchSticks)

	_start_dir = _player.surface_dir
	# Pretend the player is holding the left stick forward and the right stick
	# to the right, which should run and auto-fire.
	Input.action_press("move_up")
	Input.action_press("aim_right")


func _process(delta: float) -> void:
	_elapsed += delta
	if _game == null or _player == null:
		return

	if _elapsed > 0.5 and not _did_move:
		_did_move = true
		_check("holding the left stick moves the player", _player.surface_dir.angle_to(_start_dir) > 0.02)
		_check(
			"player stays planted on the surface",
			absf(_player.global_position.length() - _game.planet_radius) < ATOL
		)
		_check("player position has no NaN", _is_finite(_player.global_position))
		var to_player := (_player.global_position - _camera.global_position).normalized()
		var camera_forward: Vector3 = -_camera.global_transform.basis.z
		_check("camera keeps the player centred", camera_forward.dot(to_player) > 0.999)

	if _elapsed > 0.6 and not _did_shoot:
		_did_shoot = true
		_check("aiming fires automatically", _game_bullets().size() > 0)

	if _elapsed > 1.4 and not _did_spawn:
		var enemies := _game_enemies()
		_did_spawn = true
		_check("enemies spawn", enemies.size() > 0)
		if not enemies.is_empty():
			_hit_target = enemies[0]
			_hit_health = _hit_target.health
			# Drop a shot straight on top of the enemy: the very next frame must
			# resolve it as a hit through Game._resolve_bullet_hits().
			var bullet := BULLET_SCENE.instantiate() as Bullet
			_game.get_node("Entities").add_child(bullet)
			var heading := SphereMath.tangent_hint(_hit_target.surface_dir)
			bullet.setup(_hit_target.surface_dir, heading, _game.planet_radius)
			_game_bullets().append(bullet)

	if _elapsed > 1.6 and not _did_hit and _hit_target != null:
		_did_hit = true
		var damaged := false
		if is_instance_valid(_hit_target):
			damaged = _hit_target.health < _hit_health or _hit_target.is_dying()
		else:
			damaged = true  # the hit killed it outright
		_check("bullets connect with enemies", damaged)

	if _elapsed > 2.0 and not _did_damage:
		_did_damage = true
		# Heal and clear any invulnerability so the damage checks are deterministic.
		_player.reset(_player.surface_dir, _game.planet_radius)
		var health_before := _player.health
		_player.take_damage(1)
		_check("damage reduces health", _player.health == health_before - 1)
		var health_after := _player.health
		_player.take_damage(1)
		_check("invulnerability blocks a second hit", _player.health == health_after)
		_player.reset(_player.surface_dir, _game.planet_radius)

	if _elapsed > 2.4 and not _did_touch:
		_did_touch = true
		# The on-screen sticks publish into TouchSticks, which TwinStickInput
		# merges with the keyboard/gamepad actions. Let go of the keys first so
		# the two sources cannot mask each other.
		Input.action_release("move_up")
		Input.action_release("aim_right")
		_check("released keys centre the sticks", TwinStickInput.move_vector().length() < 0.001)
		TouchSticks.move_vector = Vector2(0.0, -1.0)
		TouchSticks.aim_vector = Vector2(1.0, 0.0)
		_check("touch stick drives movement", TwinStickInput.move_vector().is_equal_approx(Vector2(0.0, -1.0)))
		_check("touch stick drives aiming", TwinStickInput.aim_vector().is_equal_approx(Vector2(1.0, 0.0)))
		TouchSticks.move_vector = Vector2.ZERO
		TouchSticks.aim_vector = Vector2.ZERO
		_check("released touch stick centres again", TwinStickInput.move_vector() == Vector2.ZERO)

	if _elapsed > RUN_TIME:
		_finish()


func _game_bullets() -> Array:
	return _game.get("_bullets")


func _game_enemies() -> Array:
	return _game.get("_enemies")


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("[SMOKE] PASS %s" % label)
		return
	_failures += 1
	print("[SMOKE] FAIL %s" % label)


func _is_finite(value: Vector3) -> bool:
	return not (is_nan(value.x) or is_nan(value.y) or is_nan(value.z))


func _finish() -> void:
	if _checks == 0:
		_failures += 1
	print("[SMOKE] ---- %d checks, %d failures ----" % [_checks, _failures])
	print("[SMOKE] RESULT %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(0 if _failures == 0 else 1)
