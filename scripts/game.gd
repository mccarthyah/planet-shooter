class_name Game
extends Node3D

## Game director: owns the run state, spawns enemies, drives every actor once per
## frame and resolves hits.
##
## Everything runs in one place on purpose - the actors are plain [Node3D]s whose
## [code]step()[/code] methods are called from here. There is no physics engine
## involved: all collisions are angular distances on the sphere, which is
## trivially cheap and never tunnels.
##
## Frame order matters:
## [br]1. camera follows (so stick input matches what the player sees)
## [br]2. player steps
## [br]3. enemies step, bullets step
## [br]4. hits are resolved

const ENEMY_SCENE: PackedScene = preload("res://scenes/enemy.tscn")
const BULLET_SCENE: PackedScene = preload("res://scenes/bullet.tscn")

## Radius of the battleground sphere. Everything else derives from it.
@export var planet_radius: float = 30.0
## Enemies spawn at a random bearing, between these distances (measured along
## the surface) away from the player.
@export var spawn_arc_min: float = 8.0
@export var spawn_arc_max: float = 17.0
@export var first_spawn_delay: float = 1.0
@export var base_spawn_interval: float = 1.5
@export var min_spawn_interval: float = 0.32
@export var max_enemies: int = 42
## Wave N+1 starts once the player reaches kills_per_wave * N kills.
@export var kills_per_wave: int = 12
## Enemy speed grows by this fraction per wave.
@export var enemy_speed_growth: float = 0.06
## Angular distance (world units) within which a bullet hits an enemy.
@export var bullet_hit_distance: float = 1.1
## Angular distance (world units) within which an enemy bites the player.
@export var contact_distance: float = 1.3
@export var knock_back_distance: float = 2.2
@export var score_per_kill: int = 10

@onready var _planet: MeshInstance3D = $Planet
@onready var _starfield: MeshInstance3D = $Starfield
@onready var _camera_rig: ChaseCamera = $ChaseCamera
@onready var _camera: Camera3D = $ChaseCamera/Camera3D
@onready var _entities: Node3D = $Entities
@onready var _player: Player = $Entities/Player
@onready var _hud: Hud = $HUD

var _enemies: Array[Enemy] = []
var _bullets: Array[Bullet] = []
var _rng := RandomNumberGenerator.new()

var _score: int = 0
var _wave: int = 1
var _kills: int = 0
var _spawn_interval: float = 1.5
var _spawn_timer: float = 0.0
var _game_over: bool = false


func _ready() -> void:
	TwinStickInput.ensure_actions()
	_rng.randomize()
	_configure_world()

	_player.fired.connect(_on_player_fired)
	_player.health_changed.connect(_on_player_health_changed)
	_player.died.connect(_on_player_died)

	_start_run()


func _process(delta: float) -> void:
	if _game_over:
		if TwinStickInput.restart_pressed():
			_start_run()
		return

	_camera_rig.follow(_player.global_position, _player.surface_dir, delta)
	_player.step(delta)
	_step_enemies(delta)
	_step_bullets(delta)
	_resolve_bullet_hits()
	_resolve_enemy_contact()
	_prune_entities()
	_update_spawning(delta)
	_hud.update_state(_score, _wave, _player.health, _player.max_health)


# --- run lifecycle -----------------------------------------------------------

func _start_run() -> void:
	for enemy in _enemies:
		if is_instance_valid(enemy):
			enemy.queue_free()
	_enemies.clear()
	for bullet in _bullets:
		if is_instance_valid(bullet):
			bullet.queue_free()
	_bullets.clear()

	_score = 0
	_wave = 1
	_kills = 0
	_spawn_interval = base_spawn_interval
	_spawn_timer = first_spawn_delay
	_game_over = false

	_player.reset(Vector3.UP, planet_radius)
	_camera_rig.snap_to(_player.global_position, _player.surface_dir)
	_hud.update_state(_score, _wave, _player.health, _player.max_health)
	_hud.show_message("RUN!", 1.0)


func _configure_world() -> void:
	# Keep the meshes in sync with the single source of truth: planet_radius.
	var planet_mesh := _planet.mesh as SphereMesh
	if planet_mesh != null:
		planet_mesh.radius = planet_radius
		planet_mesh.height = planet_radius * 2.0

	var star_mesh := _starfield.mesh as SphereMesh
	if star_mesh != null:
		var star_radius := _camera.far * 0.5
		star_mesh.radius = star_radius
		star_mesh.height = star_radius * 2.0


# --- per-frame actor updates -------------------------------------------------

func _step_enemies(delta: float) -> void:
	for enemy in _enemies:
		if is_instance_valid(enemy):
			enemy.step(delta, _player.surface_dir)


func _step_bullets(delta: float) -> void:
	for bullet in _bullets:
		if is_instance_valid(bullet):
			bullet.step(delta)


func _resolve_bullet_hits() -> void:
	for bullet in _bullets:
		if not is_instance_valid(bullet) or not bullet.alive:
			continue
		for enemy in _enemies:
			if not is_instance_valid(enemy) or enemy.is_dying():
				continue
			if _arc_distance(bullet.surface_dir, enemy.surface_dir) <= bullet_hit_distance:
				bullet.alive = false
				if enemy.take_hit(1):
					_kills += 1
					_score += score_per_kill * _wave
					_check_wave()
				break


func _resolve_enemy_contact() -> void:
	if _player.is_dead:
		return
	for enemy in _enemies:
		if not is_instance_valid(enemy) or enemy.is_dying():
			continue
		if _arc_distance(enemy.surface_dir, _player.surface_dir) <= contact_distance:
			_player.take_damage(enemy.contact_damage)
			enemy.knock_back(_player.surface_dir, knock_back_distance)
			if _player.is_dead:
				return


func _prune_entities() -> void:
	for i in range(_bullets.size() - 1, -1, -1):
		var bullet := _bullets[i]
		if not is_instance_valid(bullet) or not bullet.alive or bullet.is_queued_for_deletion():
			if is_instance_valid(bullet):
				bullet.queue_free()
			_bullets.remove_at(i)

	for i in range(_enemies.size() - 1, -1, -1):
		var enemy := _enemies[i]
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			_enemies.remove_at(i)


# --- spawning & difficulty ---------------------------------------------------

func _update_spawning(delta: float) -> void:
	_spawn_timer -= delta
	if _spawn_timer > 0.0:
		return
	if _enemies.size() < max_enemies:
		_spawn_enemy()
	_spawn_timer = _spawn_interval


func _spawn_enemy() -> void:
	var bearing := SphereMath.random_bearing(_rng, _player.surface_dir)
	var arc := _rng.randf_range(spawn_arc_min, spawn_arc_max)
	var spawn_dir := SphereMath.advance_dir(_player.surface_dir, bearing, arc / maxf(planet_radius, 1.0))
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	_entities.add_child(enemy)
	enemy.setup(spawn_dir, planet_radius, 1.0 + float(_wave - 1) * enemy_speed_growth)
	_enemies.append(enemy)


func _check_wave() -> void:
	if _kills < kills_per_wave * _wave:
		return
	_wave += 1
	_spawn_interval = maxf(min_spawn_interval, base_spawn_interval * pow(0.87, float(_wave - 1)))
	_hud.show_message("WAVE %d" % _wave, 1.4)


# --- signals -----------------------------------------------------------------

func _on_player_fired(direction: Vector3) -> void:
	# The muzzle sits slightly in front of the avatar, which on a sphere is just
	# a small extra step along the surface.
	var spawn_dir := SphereMath.advance_dir(_player.surface_dir, direction, 0.9 / maxf(planet_radius, 1.0))
	var bullet := BULLET_SCENE.instantiate() as Bullet
	_entities.add_child(bullet)
	bullet.setup(spawn_dir, direction, planet_radius)
	_bullets.append(bullet)


func _on_player_health_changed(health: int, max_health: int) -> void:
	_hud.update_state(_score, _wave, health, max_health)


func _on_player_died() -> void:
	_game_over = true
	_hud.show_message("GAME OVER\nPress R / Start, or tap, to play again", -1.0)


## Distance between two surface directions, measured along the surface.
func _arc_distance(a: Vector3, b: Vector3) -> float:
	return a.angle_to(b) * maxf(planet_radius, 1.0)
