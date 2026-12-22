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
## [br]4. pickups are collected (experience may level the player up)
## [br]5. hits are resolved
##
## Level-ups pause the world: [Game] draws one card per [Upgrades] tree, the
## [Hud] shows them, and the run only continues once the player picked one.

const ENEMY_SCENE: PackedScene = preload("res://scenes/enemy.tscn")
const BULLET_SCENE: PackedScene = preload("res://scenes/bullet.tscn")
const PICKUP_SCENE: PackedScene = preload("res://scenes/pickup.tscn")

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
## An elite is worth this many normal kills (and this much experience).
@export var elite_score_multiplier: int = 3
## Experience a normal kill drops; elites drop [member elite_score_multiplier]
## times as much.
@export var experience_per_kill: int = 1
## Angle (radians) between the shots of the SPREAD SHOT milestone.
@export var spread_step: float = 0.13
## How far the IMPACT PULSE milestone shoves nearby enemies.
@export var shockwave_radius: float = 7.0
@export var shockwave_distance: float = 3.5

## --- difficulty ramp -------------------------------------------------------
## Every this many waves enemies gain one extra hit point.
@export var waves_per_health_bonus: int = 3
@export var max_enemy_health_bonus: int = 4
## Chance of an elite spawn per wave after the first, and its ceiling.
@export var elite_chance_per_wave: float = 0.06
@export var max_elite_chance: float = 0.45

## --- pickups ---------------------------------------------------------------
## Seconds until the first pickup appears.
@export var pickup_first_delay: float = 5.0
@export var pickup_interval_min: float = 7.0
@export var pickup_interval_max: float = 12.0
@export var max_pickups: int = 3
@export var pickup_arc_min: float = 3.5
@export var pickup_arc_max: float = 9.0
## Angular distance (world units) within which the player grabs a pickup.
@export var pickup_collect_distance: float = 1.6

@onready var _planet: MeshInstance3D = $Planet
@onready var _starfield: MeshInstance3D = $Starfield
@onready var _camera_rig: ChaseCamera = $ChaseCamera
@onready var _camera: Camera3D = $ChaseCamera/Camera3D
@onready var _entities: Node3D = $Entities
@onready var _player: Player = $Entities/Player
@onready var _hud: Hud = $HUD

var _enemies: Array[Enemy] = []
var _bullets: Array[Bullet] = []
var _pickups: Array[Pickup] = []
var _rng := RandomNumberGenerator.new()

var _score: int = 0
var _wave: int = 1
var _kills: int = 0
var _spawn_interval: float = 1.5
var _spawn_timer: float = 0.0
var _pickup_timer: float = 5.0
var _choosing: bool = false
var _pending_level_ups: int = 0
var _active_choices: Array[Dictionary] = []
var _game_over: bool = false


func _ready() -> void:
	TwinStickInput.ensure_actions()
	_rng.randomize()
	_configure_world()

	_player.fired.connect(_on_player_fired)
	_player.health_changed.connect(_on_player_health_changed)
	_player.shield_changed.connect(_on_player_shield_changed)
	_player.damaged.connect(_on_player_damaged)
	_player.died.connect(_on_player_died)
	_hud.upgrade_chosen.connect(_on_upgrade_chosen)

	_start_run()


func _process(delta: float) -> void:
	if _game_over:
		if TwinStickInput.restart_pressed():
			_start_run()
		return

	if _choosing:
		_refresh_hud()
		return

	_camera_rig.follow(_player.global_position, _player.surface_dir, delta)
	_player.step(delta)
	_step_enemies(delta)
	_step_bullets(delta)
	_step_pickups()
	_resolve_bullet_hits()
	_resolve_enemy_contact()
	_prune_entities()
	_update_spawning(delta)
	_refresh_hud()


func _refresh_hud() -> void:
	_hud.update_state(_score, _wave, _player.health, _player.max_health)
	_hud.update_power_ups(_player.rapid_fire_time, _player.shield_charges)
	_hud.update_progress(_player.level, _player.experience, _player.experience_to_next())
	_hud.update_trees(
		_player.tree_level(Upgrades.Branch.GUNS),
		_player.tree_level(Upgrades.Branch.ENGINE),
		_player.tree_level(Upgrades.Branch.HULL)
	)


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
	for pickup in _pickups:
		if is_instance_valid(pickup):
			pickup.queue_free()
	_pickups.clear()

	_score = 0
	_wave = 1
	_kills = 0
	_spawn_interval = base_spawn_interval
	_spawn_timer = first_spawn_delay
	_pickup_timer = pickup_first_delay
	_game_over = false
	_choosing = false
	_pending_level_ups = 0
	_active_choices.clear()
	_hud.hide_upgrade_choices()

	_player.reset(Vector3.UP, planet_radius)
	_camera_rig.snap_to(_player.global_position, _player.surface_dir)
	_refresh_hud()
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
			if bullet.last_hit_id == enemy.get_instance_id():
				continue
			if _arc_distance(bullet.surface_dir, enemy.surface_dir) > bullet_hit_distance:
				continue
			bullet.last_hit_id = enemy.get_instance_id()
			var was_elite := enemy.is_elite()
			var killed := enemy.take_hit(1)
			if killed:
				_kills += 1
				_score += score_per_kill * _wave * (elite_score_multiplier if was_elite else 1)
				_check_wave()
				_drop_experience(
					enemy.surface_dir,
					experience_per_kill * (elite_score_multiplier if was_elite else 1)
				)
			if bullet.pierce > 0:
				bullet.pierce -= 1
			else:
				bullet.alive = false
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
	if _spawn_timer <= 0.0:
		if _enemies.size() < max_enemies:
			_spawn_enemy()
		_spawn_timer = _spawn_interval

	_pickup_timer -= delta
	if _pickup_timer <= 0.0:
		if _pickups.size() < max_pickups:
			_spawn_pickup()
		_pickup_timer = _rng.randf_range(pickup_interval_min, pickup_interval_max)


func _spawn_enemy() -> void:
	var bearing := SphereMath.random_bearing(_rng, _player.surface_dir)
	var arc := _rng.randf_range(spawn_arc_min, spawn_arc_max)
	var spawn_dir := SphereMath.advance_dir(_player.surface_dir, bearing, arc / maxf(planet_radius, 1.0))
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	_entities.add_child(enemy)
	enemy.setup(spawn_dir, planet_radius, _enemy_speed_multiplier())
	enemy.set_tier(_enemy_health_bonus(), _roll_elite())
	_enemies.append(enemy)


## Enemies get faster every wave (see [member enemy_speed_growth]).
func _enemy_speed_multiplier() -> float:
	return 1.0 + float(_wave - 1) * enemy_speed_growth


## One extra hit point every [member waves_per_health_bonus] waves, capped.
func _enemy_health_bonus() -> int:
	if waves_per_health_bonus <= 0:
		return 0
	var steps := floori(float(_wave - 1) / float(waves_per_health_bonus))
	return mini(steps, max_enemy_health_bonus)


## Elites show up from wave 2 on and get more common as the run goes.
func _roll_elite() -> bool:
	if _wave < 2:
		return false
	var chance := minf(float(_wave - 1) * elite_chance_per_wave, max_elite_chance)
	return _rng.randf() < chance


# --- pickups -----------------------------------------------------------------

func _spawn_pickup() -> void:
	var bearing := SphereMath.random_bearing(_rng, _player.surface_dir)
	var arc := _rng.randf_range(pickup_arc_min, pickup_arc_max)
	var spawn_dir := SphereMath.advance_dir(_player.surface_dir, bearing, arc / maxf(planet_radius, 1.0))
	var pickup := PICKUP_SCENE.instantiate() as Pickup
	_entities.add_child(pickup)
	pickup.setup(_roll_pickup_kind(), spawn_dir, planet_radius)
	_pickups.append(pickup)


## Hearts when the player is hurt, otherwise an even spread of everything.
func _roll_pickup_kind() -> Pickup.Kind:
	var roll := _rng.randf()
	if float(_player.health) <= float(_player.max_health) * 0.5:
		if roll < 0.7:
			return Pickup.Kind.HEALTH
		if roll < 0.9:
			return Pickup.Kind.SHIELD
		return Pickup.Kind.RAPID_FIRE
	if roll < 0.4:
		return Pickup.Kind.HEALTH
	if roll < 0.7:
		return Pickup.Kind.SHIELD
	return Pickup.Kind.RAPID_FIRE


## Collects everything the player is standing on and drops expired pickups.
func _step_pickups() -> void:
	for i in range(_pickups.size() - 1, -1, -1):
		var pickup := _pickups[i]
		if not is_instance_valid(pickup) or pickup.is_expired():
			_pickups.remove_at(i)
			continue
		if _player.is_dead or _game_over:
			continue
		if _arc_distance(pickup.surface_dir, _player.surface_dir) > pickup_collect_distance:
			continue
		var kind := pickup.kind
		var amount := pickup.xp_amount
		pickup.collected = true
		pickup.queue_free()
		_pickups.remove_at(i)
		_apply_pickup(kind, amount)


func _apply_pickup(kind: Pickup.Kind, amount: int = 1) -> void:
	match kind:
		Pickup.Kind.RAPID_FIRE:
			_player.add_rapid_fire(_player.rapid_fire_seconds)
			_hud.show_message(Pickup.label_for(kind), 1.0)
		Pickup.Kind.SHIELD:
			_player.add_shield(1)
			_hud.show_message(Pickup.label_for(kind), 1.0)
		Pickup.Kind.EXPERIENCE:
			_queue_level_ups(_player.add_experience(amount))
		_:
			if _player.heal(1):
				_hud.show_message(Pickup.label_for(kind), 1.0)
			else:
				var bonus := score_per_kill * _wave
				_score += bonus
				_hud.show_message("FULL HEALTH +%d" % bonus, 1.0)


func _drop_experience(at_dir: Vector3, amount: int) -> void:
	if amount <= 0:
		return
	var orb := PICKUP_SCENE.instantiate() as Pickup
	_entities.add_child(orb)
	orb.setup(Pickup.Kind.EXPERIENCE, at_dir, planet_radius, amount)
	_pickups.append(orb)


# --- level ups ---------------------------------------------------------------

## Queues one upgrade choice per level earned and shows the first one.
func _queue_level_ups(count: int) -> void:
	if count <= 0:
		return
	_pending_level_ups += count
	if not _choosing:
		_begin_choice()


## Draws one card per tree, so the player can always specialise or spread out.
func _roll_choices() -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for tree in Upgrades.all_trees():
		cards.append(Upgrades.card(tree, _player.tree_level(tree) + 1))
	return cards


func _begin_choice() -> void:
	if _pending_level_ups <= 0:
		_choosing = false
		_hud.hide_upgrade_choices()
		return
	_active_choices = _roll_choices()
	_choosing = true
	_hud.show_upgrade_choices(_active_choices)


func _on_upgrade_chosen(index: int) -> void:
	if not _choosing or index < 0 or index >= _active_choices.size():
		return
	var tree: int = _active_choices[index]["tree"]
	_player.grant_upgrade(tree)
	_hud.hide_upgrade_choices()
	_choosing = false
	_active_choices.clear()
	_pending_level_ups = maxi(_pending_level_ups - 1, 0)
	_hud.show_message("%s  Lv %d" % [Upgrades.title(tree), _player.tree_level(tree)], 1.2)
	_refresh_hud()
	if _pending_level_ups > 0:
		_begin_choice()


func _check_wave() -> void:
	if _kills < kills_per_wave * _wave:
		return
	_wave += 1
	_spawn_interval = maxf(min_spawn_interval, base_spawn_interval * pow(0.87, float(_wave - 1)))
	if _player.bulwark:
		_player.add_shield(1)
	_hud.show_message("WAVE %d" % _wave, 1.4)


# --- signals -----------------------------------------------------------------

func _on_player_fired(direction: Vector3) -> void:
	var extra := maxi(_player.spread_shots, 0)
	if extra <= 0:
		_spawn_bullet(direction)
		return
	# SPREAD SHOT: a symmetric fan around the aim direction.
	for i in range(extra + 1):
		var offset := (float(i) - float(extra) * 0.5) * spread_step
		_spawn_bullet(_rotate_around_surface(direction, offset))


func _spawn_bullet(direction: Vector3) -> void:
	# The muzzle sits slightly in front of the avatar, which on a sphere is just
	# a small extra step along the surface.
	var spawn_dir := SphereMath.advance_dir(_player.surface_dir, direction, 0.9 / maxf(planet_radius, 1.0))
	var bullet := BULLET_SCENE.instantiate() as Bullet
	_entities.add_child(bullet)
	bullet.setup(spawn_dir, direction, planet_radius)
	bullet.pierce = _player.pierce_rounds
	_bullets.append(bullet)


func _rotate_around_surface(direction: Vector3, angle: float) -> Vector3:
	if absf(angle) < 0.0001:
		return direction
	var rotated := direction.rotated(_player.surface_dir, angle)
	return SphereMath.project_tangent(rotated, _player.surface_dir).normalized()


func _on_player_health_changed(health: int, max_health: int) -> void:
	_hud.update_state(_score, _wave, health, max_health)


func _on_player_damaged(_at_dir: Vector3) -> void:
	# IMPACT PULSE: a hit rings out and shoves everything nearby away.
	if not _player.shockwave:
		return
	for enemy in _enemies:
		if not is_instance_valid(enemy) or enemy.is_dying():
			continue
		if _arc_distance(enemy.surface_dir, _player.surface_dir) <= shockwave_radius:
			enemy.knock_back(_player.surface_dir, shockwave_distance)


func _on_player_shield_changed(charges: int) -> void:
	if charges <= 0:
		_hud.show_message("SHIELD BROKEN", 1.0)


func _on_player_died() -> void:
	_game_over = true
	_hud.show_message("GAME OVER\nPress R / Start, or tap, to play again", -1.0)


## Distance between two surface directions, measured along the surface.
func _arc_distance(a: Vector3, b: Vector3) -> float:
	return a.angle_to(b) * maxf(planet_radius, 1.0)
