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
## The world runs on a fixed timestep: however long the frame took, the sim is
## advanced in whole [member fixed_step] slices (up to [member max_steps_per_frame]
## of them). That keeps behaviour identical on a 144 Hz desktop and a phone that
## is dropping frames, and it means a long frame cannot skip a collision test.
##
## Frame order matters:
## [br]1. camera follows (so stick input matches what the player sees)
## [br]2. player steps
## [br]3. the orbiting drones catch up with the player, then fly and shoot
## [br]4. enemies and the boss step (stasis slows their clock), bullets step
## [br]5. pickups are collected (experience may level the player up)
## [br]6. hits are resolved, both player shots and enemy shots
##
## Bullets are collided against the arc they swept since the previous slice, not
## against the point they landed on, so no shot can tunnel past an enemy.
##
## The planet is not empty: [Terrain] scatters solid rock across it. Rocks stop
## shots (either side's) and block movement, so every actor is moved and then
## pushed back out of any rock it walked into, which makes the world play like a
## battlefield instead of an open ball.
##
## The game pauses itself when the window loses focus, so tabbing away on a phone
## (or into another browser tab) never costs the player a run.
##
## The drones are [Satellite] nodes owned by this script: [Player] only says how
## many guns the ship has, [Game] spawns one node each, picks their targets and
## puts the bullets in the same list the player's own shots go into.
##
## Level-ups pause the world: [Game] deals three cards drawn from the [Upgrades]
## trees, the [Hud] shows them, and the run only continues once the player picked
## one.

const ENEMY_SCENE: PackedScene = preload("res://scenes/enemy.tscn")
const BULLET_SCENE: PackedScene = preload("res://scenes/bullet.tscn")
const PICKUP_SCENE: PackedScene = preload("res://scenes/pickup.tscn")
const SATELLITE_SCENE: PackedScene = preload("res://scenes/satellite.tscn")
const BOSS_SCENE: PackedScene = preload("res://scenes/boss.tscn")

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

## --- pickups that change the fight ------------------------------------------
## Damage the NOVA pickup deals to everything on the planet.
@export var nova_damage: int = 2
## How much slower enemies move during STASIS, and for how long.
@export var stasis_factor: float = 0.4
@export var stasis_duration: float = 6.0
## How far the MAGNETIZE perk pulls experience orbs from, and how fast.
@export var magnet_radius: float = 14.0
@export var magnet_speed: float = 26.0

## --- simulation --------------------------------------------------------------
## Length of one simulation slice, in seconds. Everything that moves is advanced
## in slices of this length, so the game plays the same at any frame rate.
@export var fixed_step: float = 1.0 / 60.0
## Most slices a single frame may catch up on; a longer stall is simply lost time.
@export var max_steps_per_frame: int = 4

## --- enemy shots -------------------------------------------------------------
@export var enemy_bullet_speed: float = 21.0
@export var enemy_bullet_lifetime: float = 2.4
## Angular distance (world units) within which an enemy shot hits the player.
@export var enemy_bullet_hit_distance: float = 1.0
## How hard enemies push each other apart so a pack cannot stack into one point.
@export var separation_radius: float = 2.4

## --- bosses ------------------------------------------------------------------
## A boss appears on every wave that is a multiple of this.
@export var boss_every_waves: int = 5
@export var boss_base_health: int = 36
## Extra boss health for each boss after the first.
@export var boss_health_per_boss: int = 20
@export var boss_score: int = 400
## Experience orbs the boss scatters when it dies.
@export var boss_experience: int = 10
## The boss is a big body, so shots count a little further out than for a grunt.
@export var boss_hit_padding: float = 1.0
@export var boss_contact_padding: float = 1.2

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
@onready var _terrain: Terrain = $Terrain
@onready var _starfield: MeshInstance3D = $Starfield
@onready var _camera_rig: ChaseCamera = $ChaseCamera
@onready var _camera: Camera3D = $ChaseCamera/Camera3D
@onready var _entities: Node3D = $Entities
@onready var _player: Player = $Entities/Player
@onready var _hud: Hud = $HUD

var _enemies: Array[Enemy] = []
var _bullets: Array[Bullet] = []
var _mines: Array[Mine] = []
var _pickups: Array[Pickup] = []
var _satellites: Array[Satellite] = []
var _enemy_bullets: Array[Bullet] = []
var _boss: Boss = null
var _rng := RandomNumberGenerator.new()
@onready var _frontend: Frontend = get_node_or_null("Frontend") as Frontend
@onready var _backdrop: Node3D = get_node_or_null("Starfield") as Node3D
@onready var _sticks: Control = get_node_or_null("TouchSticks") as Control

var _score: int = 0
var _wave: int = 1
var _kills: int = 0
var _spawn_interval: float = 1.5
var _spawn_timer: float = 0.0
var _pickup_timer: float = 5.0
var _stasis_time: float = 0.0
var _choosing: bool = false
var _pending_level_ups: int = 0
var _active_choices: Array[Dictionary] = []
var _game_over: bool = false
var _boss_wave: int = 0
var _focused: bool = true
## True until the front-end menu hands the run over. The world is already built and
## the planet is already turning, but nothing simulates and nothing spawns until the
## player presses PLAY - the menu is a window onto the live scene, not a screenshot.
var _menu_open: bool = true
var _accumulator: float = 0.0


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
	_hud.weapon_cycled.connect(_cycle_weapon)
	_hud.dash_requested.connect(_request_dash)

	if _frontend != null:
		_frontend.play_pressed.connect(begin_run)
		# The menu opens on the wide establishing shot rather than on the ship, and
		# without the thumbs' sticks on screen: they are for flying, not for a menu.
		_camera_rig.set_reveal(1.0, true)
		if _sticks != null:
			_sticks.visible = false
	_hud.visible = false
	_start_run()


## Hands the world over from the front end: from here on the run simulates and the
## HUD is live. Called by the menu's PLAY button (and by the self-test).
func begin_run() -> void:
	if not _menu_open:
		return
	_menu_open = false
	_hud.visible = true
	_accumulator = 0.0
	# Swing down out of the establishing shot onto the ship.
	_camera_rig.set_reveal(0.0)
	if _sticks != null:
		_sticks.visible = true
	if _frontend != null:
		_frontend.dismiss()


## True while the front-end menu is still in front of the game.
func is_menu_open() -> bool:
	return _menu_open


func _process(delta: float) -> void:
	if not _focused:
		return
	if _menu_open:
		# Nothing simulates while the menu is up, but the sky keeps turning and the
		# camera keeps drifting around the planet, so the astral field behind the
		# splash breathes instead of sitting still.
		if _backdrop != null:
			_backdrop.rotate_y(delta * 0.02)
		_camera_rig.follow(_player.global_position, _player.surface_dir, delta)
		return
	if _game_over:
		if TwinStickInput.restart_pressed():
			_start_run()
		return

	if _choosing:
		_refresh_hud()
		return

	_accumulator = minf(_accumulator + delta, fixed_step * float(max_steps_per_frame))
	var steps := 0
	while _accumulator >= fixed_step and steps < max_steps_per_frame:
		_simulate(fixed_step)
		_accumulator -= fixed_step
		steps += 1
		# A slow frame must not keep simulating once the run has frozen: a level-up
		# card or a death on the first slice ends the rest of the frame's slices,
		# and the leftover time is dropped rather than paid back later.
		if _choosing or _game_over:
			_accumulator = 0.0
			break
	_refresh_hud()


## Advances the whole world by exactly one [member fixed_step].
func _simulate(delta: float) -> void:
	_stasis_time = maxf(0.0, _stasis_time - delta)
	var enemy_clock := delta * (stasis_factor if _stasis_time > 0.0 else 1.0)
	_camera_rig.follow(_player.global_position, _player.surface_dir, delta)
	var player_from := _player.surface_dir
	_player.step(delta)
	_place(_player, player_from, _player.surface_dir, _player.body_radius, _player.hull_footprint)
	_sync_satellites()
	_step_enemies(enemy_clock)
	_step_boss(enemy_clock)
	_step_satellites(delta)
	_step_bullets(delta)
	_step_mines(delta)
	_step_pickups(delta)
	_resolve_bullet_hits()
	_resolve_enemy_shots()
	_resolve_enemy_contact()
	_prune_entities()
	_update_spawning(delta)


## Pausing when the window loses focus keeps a browser tab switch or a phone call
## from costing a run. Rigid bodies and tweened effects all follow the tree pause,
## but the sim is frozen by simply not stepping it.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			if not _focused:
				return
			_focused = false
			if is_instance_valid(_hud) and not _game_over and not _choosing:
				_hud.show_message("PAUSED", -1.0)
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			if _focused:
				return
			_focused = true
			if is_instance_valid(_hud) and not _game_over and not _choosing:
				_hud.clear_message()


func _refresh_hud() -> void:
	_hud.update_state(_score, _wave, _player.health, _player.max_health)
	_hud.update_power_ups(
		_player.rapid_fire_time,
		_player.shield_charges,
		_stasis_time,
		_player.total_satellites()
	)
	_hud.update_progress(_player.level, _player.experience, _player.experience_to_next())
	_hud.update_dash(_player.can_dash(), _player.dash_cooldown_left)
	var weapon_index := _player.unlocked_weapons.find(_player.weapon)
	_hud.update_weapon(
		_player.weapon_title(),
		Weapons.color(_player.weapon),
		maxi(weapon_index, 0) + 1,
		maxi(_player.unlocked_weapons.size(), 1)
	)
	_hud.update_trees(
		_player.tree_level(Upgrades.Branch.GUNS),
		_player.tree_level(Upgrades.Branch.ENGINE),
		_player.tree_level(Upgrades.Branch.HULL),
		_player.tree_level(Upgrades.Branch.ORBIT),
		_player.tree_level(Upgrades.Branch.LUCK)
	)
	if _boss_alive():
		_hud.update_boss("BOSS", _boss.health, _boss.max_health)
	else:
		_hud.hide_boss()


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
	for satellite in _satellites:
		if is_instance_valid(satellite):
			satellite.queue_free()
	_satellites.clear()
	for shot in _enemy_bullets:
		if is_instance_valid(shot):
			shot.queue_free()
	_enemy_bullets.clear()
	for mine in _mines:
		if is_instance_valid(mine):
			mine.queue_free()
	_mines.clear()
	if _boss != null and is_instance_valid(_boss):
		_boss.queue_free()
	_boss = null
	_boss_wave = 0
	_accumulator = 0.0

	_score = 0
	_wave = 1
	_kills = 0
	_spawn_interval = base_spawn_interval
	_spawn_timer = first_spawn_delay
	_pickup_timer = pickup_first_delay
	_game_over = false
	_stasis_time = 0.0
	_choosing = false
	_pending_level_ups = 0
	_active_choices.clear()
	_hud.hide_upgrade_choices()
	_hud.hide_boss()

	_player.reset(Vector3.UP, planet_radius)
	_camera_rig.snap_to(_player.global_position, _player.surface_dir)
	_refresh_hud()
	_hud.show_message("RUN!", 1.0)


func _configure_world() -> void:
	# The terrain builds the relief and hands back a displaced planet mesh, so the
	# hills you see are exactly the hills everything collides with. It has to run
	# before anything is placed on the surface.
	_terrain.build(planet_radius, _terrain.layout_seed, _planet)
	_player.terrain = _terrain

	var star_mesh := _starfield.mesh as SphereMesh
	if star_mesh != null:
		var star_radius := _camera.far * 0.5
		star_mesh.radius = star_radius
		star_mesh.height = star_radius * 2.0


# --- per-frame actor updates -------------------------------------------------

func _step_enemies(delta: float) -> void:
	_apply_separation()
	for enemy in _enemies:
		if not is_instance_valid(enemy) or enemy.is_dying():
			continue
		var from_dir := enemy.surface_dir
		enemy.step(delta, _player.surface_dir, enemy.separation)
		_place(enemy, from_dir, enemy.surface_dir, enemy.body_radius, enemy.hull_radius())
		if enemy.wants_to_fire():
			var aim := SphereMath.project_tangent(_player.surface_dir - enemy.surface_dir, enemy.surface_dir)
			if aim.length_squared() > 0.000001:
				enemy.consume_shot()
				_fire_enemy_shot(enemy.surface_dir, aim.normalized())


## Cheap O(n^2) separation steering: every pair closer than [member
## separation_radius] pushes apart, so a pack spreads into a ring instead of
## collapsing into one point on the planet. 42 enemies is under a thousand pairs
## per step, which is nothing.
func _apply_separation() -> void:
	for enemy in _enemies:
		if is_instance_valid(enemy):
			enemy.separation = Vector3.ZERO
	var limit := maxf(separation_radius, 0.001)
	for i in range(_enemies.size()):
		var a := _enemies[i]
		if not is_instance_valid(a) or a.is_dying():
			continue
		for j in range(i + 1, _enemies.size()):
			var b := _enemies[j]
			if not is_instance_valid(b) or b.is_dying():
				continue
			var gap := a.surface_dir.angle_to(b.surface_dir) * planet_radius
			if gap > limit:
				continue
			if gap < 0.0001:
				a.separation += SphereMath.tangent_hint(a.surface_dir) * 0.5
				b.separation -= SphereMath.tangent_hint(b.surface_dir) * 0.5
				continue
			var push := (limit - gap) / limit
			a.separation += SphereMath.project_tangent(a.surface_dir - b.surface_dir, a.surface_dir).normalized() * push
			b.separation -= SphereMath.project_tangent(a.surface_dir - b.surface_dir, b.surface_dir).normalized() * push


func _step_boss(delta: float) -> void:
	if not _boss_alive():
		return
	var boss_from := _boss.surface_dir
	_boss.step(delta, _player.surface_dir)
	_place(_boss, boss_from, _boss.surface_dir, _boss.body_radius, _boss.hull_radius())
	for heading in _boss.take_shots():
		_fire_enemy_shot(_boss.surface_dir, heading)


func _step_bullets(delta: float) -> void:
	for bullet in _bullets:
		if is_instance_valid(bullet):
			bullet.step(delta)
			_block_on_terrain(bullet)
	for bullet in _enemy_bullets:
		if is_instance_valid(bullet):
			bullet.step(delta)
			_block_on_terrain(bullet)


## A shot that ran into a rock - or into a cliff steeper than it can climb - stops
## there. The rock test uses the arc it swept, so nothing gets through by being
## fast.
func _block_on_terrain(bullet: Bullet) -> void:
	if not bullet.alive:
		return
	# The weapon decides what stops it - this is what makes the arsenal read
	# against the terrain: a railgun goes through rock, a mortar shell flies over
	# the mountains, the pulse cannon is stopped by both.
	if not bullet.ignores_rocks and _terrain.blocks_arc(bullet.previous_dir, bullet.surface_dir):
		bullet.alive = false
		return
	if not bullet.ignores_cliffs and _terrain.blocks_bullet_path(bullet.previous_dir, bullet.surface_dir):
		bullet.alive = false


## Terrain resolution for one actor: if the move would put the body inside a rock
## or drive its nose into a rock face, slide it around instead of through (see
## [method Terrain.resolve_move]). [param footprint] is how far the actor's hull
## reaches past its centre, so a wall is caught before the model is buried in it.
func _place(
	actor: Node3D, from_dir: Vector3, to_dir: Vector3, body_radius: float, footprint: float = 0.0
) -> void:
	var resolved := _terrain.resolve_move(from_dir, to_dir, body_radius, footprint)
	if resolved.is_equal_approx(to_dir):
		return
	actor.call("place", resolved)


func _fire_enemy_shot(at_dir: Vector3, heading: Vector3) -> void:
	var spawn_dir := SphereMath.advance_dir(at_dir, heading, 1.0 / maxf(planet_radius, 1.0))
	var bullet := BULLET_SCENE.instantiate() as Bullet
	_entities.add_child(bullet)
	bullet.terrain = _terrain
	bullet.set_hostile(true)
	bullet.speed = enemy_bullet_speed
	bullet.lifetime = enemy_bullet_lifetime
	bullet.setup(spawn_dir, heading, planet_radius)
	_enemy_bullets.append(bullet)


## Enemy shots against the player, tested along the arc they swept this step.
func _resolve_enemy_shots() -> void:
	if _player.is_dead:
		return
	for bullet in _enemy_bullets:
		if not is_instance_valid(bullet) or not bullet.alive:
			continue
		var gap := SphereMath.segment_distance(
			_player.surface_dir, bullet.previous_dir, bullet.surface_dir
		) * planet_radius
		if gap > enemy_bullet_hit_distance:
			continue
		bullet.alive = false
		_player.take_damage(1)
		if _player.is_dead:
			return


func _resolve_bullet_hits() -> void:
	for bullet in _bullets:
		if not is_instance_valid(bullet) or not bullet.alive:
			continue
		for enemy in _enemies:
			if not is_instance_valid(enemy) or enemy.is_dying():
				continue
			if bullet.last_hit_id == enemy.get_instance_id():
				continue
			# Test the whole arc the shot swept, not just where it stopped: a fast
			# shot cannot slip past an enemy that was between the two points.
			var gap := SphereMath.segment_distance(
				enemy.surface_dir, bullet.previous_dir, bullet.surface_dir
			) * planet_radius
			if gap > bullet_hit_distance:
				continue
			bullet.last_hit_id = enemy.get_instance_id()
			if bullet.splash > 0.0:
				# A mortar shell: everything around the impact takes it, and the
				# shell is spent.
				_hurt_in_radius(bullet.surface_dir, bullet.splash, bullet.damage)
				bullet.alive = false
				break
			if enemy.take_hit(bullet.damage):
				_register_kill(enemy)
			if bullet.pierce > 0:
				bullet.pierce -= 1
			else:
				bullet.alive = false
				break
		if not bullet.alive:
			continue
		if not _boss_alive():
			continue
		var boss_gap := SphereMath.segment_distance(
			_boss.surface_dir, bullet.previous_dir, bullet.surface_dir
		) * planet_radius
		if boss_gap > bullet_hit_distance + boss_hit_padding:
			continue
		if bullet.splash > 0.0:
			_hurt_in_radius(bullet.surface_dir, bullet.splash, bullet.damage)
			bullet.alive = false
			continue
		if _boss.take_hit(bullet.damage):
			_on_boss_killed()
		if bullet.pierce > 0:
			bullet.pierce -= 1
		else:
			bullet.alive = false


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
	if _boss_alive() and _arc_distance(_boss.surface_dir, _player.surface_dir) <= contact_distance + boss_contact_padding:
		_player.take_damage(_boss.contact_damage)


func _prune_entities() -> void:
	for i in range(_bullets.size() - 1, -1, -1):
		var bullet := _bullets[i]
		if not is_instance_valid(bullet) or not bullet.alive or bullet.is_queued_for_deletion():
			if is_instance_valid(bullet):
				bullet.queue_free()
			_bullets.remove_at(i)

	for i in range(_enemy_bullets.size() - 1, -1, -1):
		var shot := _enemy_bullets[i]
		if not is_instance_valid(shot) or not shot.alive or shot.is_queued_for_deletion():
			if is_instance_valid(shot):
				shot.queue_free()
			_enemy_bullets.remove_at(i)

	for i in range(_enemies.size() - 1, -1, -1):
		var enemy := _enemies[i]
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			_enemies.remove_at(i)

	if _boss != null and (not is_instance_valid(_boss) or _boss.is_queued_for_deletion()):
		_boss = null


# --- spawning & difficulty ---------------------------------------------------

func _update_spawning(delta: float) -> void:
	# A boss holds the wave open until it is dead, and only ever spawns once per
	# boss wave (see _boss_wave).
	if not _boss_alive() and _wave % boss_every_waves == 0 and _boss_wave < _wave:
		_spawn_boss()

	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		if _enemies.size() < max_enemies:
			_spawn_enemy()
		_spawn_timer = _spawn_interval

	_pickup_timer -= delta
	if _pickup_timer <= 0.0:
		if _pickups.size() < max_pickups:
			_spawn_pickup()
		var gap := _rng.randf_range(pickup_interval_min, pickup_interval_max)
		_pickup_timer = maxf(gap * _player.pickup_haste(), 2.0)


func _spawn_enemy() -> void:
	var kind := _roll_enemy_kind()
	# Swarms arrive as a little pack; everything else walks in on its own.
	var count := 3 if kind == Enemy.Kind.SWARM else 1
	for i in range(count):
		var bearing := SphereMath.random_bearing(_rng, _player.surface_dir)
		var arc := _rng.randf_range(spawn_arc_min, spawn_arc_max)
		var spawn_dir := SphereMath.advance_dir(
			_player.surface_dir, bearing, arc / maxf(planet_radius, 1.0)
		)
		_spawn_enemy_of_kind(kind, _terrain.free_dir(spawn_dir, 0.9))


## Instantiates one enemy of [param kind] at [param spawn_dir] and applies the
## wave's tier. Split out so the self-test can place exact archetypes.
func _spawn_enemy_of_kind(kind: Enemy.Kind, spawn_dir: Vector3) -> Enemy:
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	_entities.add_child(enemy)
	enemy.terrain = _terrain
	enemy.apply_kind(kind)
	enemy.setup(spawn_dir, planet_radius, _enemy_speed_multiplier())
	enemy.set_tier(_enemy_health_bonus(), _roll_elite())
	_enemies.append(enemy)
	return enemy


## Which archetypes are in the mix yet. New kinds join the pool as the waves go,
## so wave 1 stays a simple grunt fight and wave 6 is a proper mixed bag.
func _enemy_kind_weights() -> Array[float]:
	var weights: Array[float] = [8.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	if _wave >= 2:
		weights[Enemy.Kind.SWARM] = 4.0
	if _wave >= 3:
		weights[Enemy.Kind.CHARGER] = 2.5
	if _wave >= 4:
		weights[Enemy.Kind.SNIPER] = 2.0
	if _wave >= 5:
		weights[Enemy.Kind.TANK] = 1.8
		weights[Enemy.Kind.ORBITER] = 1.8
	return weights


func _roll_enemy_kind() -> Enemy.Kind:
	var weights := _enemy_kind_weights()
	var total := 0.0
	for weight in weights:
		total += weight
	var roll := _rng.randf() * total
	for i in range(weights.size()):
		roll -= weights[i]
		if roll <= 0.0:
			return i
	return Enemy.Kind.GRUNT


# --- bosses ------------------------------------------------------------------

func _boss_alive() -> bool:
	return _boss != null and is_instance_valid(_boss) and not _boss.is_dying()


func _spawn_boss() -> void:
	var bearing := SphereMath.random_bearing(_rng, _player.surface_dir)
	var spawn_dir := SphereMath.advance_dir(
		_player.surface_dir, bearing, spawn_arc_max / maxf(planet_radius, 1.0)
	)
	var boss := BOSS_SCENE.instantiate() as Boss
	_entities.add_child(boss)
	boss.terrain = _terrain
	var grade := maxi(floori(float(_wave) / float(boss_every_waves)), 1) - 1
	boss.setup(
		_terrain.free_dir(spawn_dir, 2.0),
		planet_radius,
		boss_base_health + boss_health_per_boss * grade
	)
	_boss = boss
	_boss_wave = _wave
	_hud.show_message("BOSS INCOMING", 1.8)


## Boss killed: big score, a ring of experience, and the wave is free to roll on.
func _on_boss_killed() -> void:
	if _boss == null:
		return
	var at := _boss.surface_dir
	_score += boss_score * _wave
	var drops := maxi(boss_experience, 1)
	var bearing := SphereMath.tangent_hint(at)
	for i in range(drops):
		var offset := bearing.rotated(at, float(i) * TAU / float(drops))
		var orb_dir := SphereMath.advance_dir(at, offset, 0.7 / maxf(planet_radius, 1.0))
		_drop_experience(orb_dir, experience_per_kill * 2)
	_boss = null
	_hud.hide_boss()
	_hud.show_message("BOSS DOWN", 1.8)
	_check_wave()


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
	pickup.terrain = _terrain
	pickup.setup(_roll_pickup_kind(), _terrain.free_dir(spawn_dir, 0.7), planet_radius)
	_pickups.append(pickup)


## Hearts when the player is hurt, otherwise a spread over everything.
func _roll_pickup_kind() -> Pickup.Kind:
	var roll := _rng.randf()
	if float(_player.health) <= float(_player.max_health) * 0.5:
		if roll < 0.45:
			return Pickup.Kind.HEALTH
		if roll < 0.60:
			return Pickup.Kind.SHIELD
		if roll < 0.72:
			return Pickup.Kind.NOVA
		if roll < 0.84:
			return Pickup.Kind.STASIS
		if roll < 0.92:
			return Pickup.Kind.SATELLITE
		return Pickup.Kind.MAGNET
	if roll < 0.18:
		return Pickup.Kind.HEALTH
	if roll < 0.33:
		return Pickup.Kind.SHIELD
	if roll < 0.48:
		return Pickup.Kind.RAPID_FIRE
	if roll < 0.52 and _has_locked_weapon():
		return Pickup.Kind.WEAPON
	if roll < 0.60:
		return Pickup.Kind.MAGNET
	if roll < 0.72:
		return Pickup.Kind.NOVA
	if roll < 0.86:
		return Pickup.Kind.STASIS
	return Pickup.Kind.SATELLITE


## Collects everything the player is standing on and drops expired pickups.
func _step_pickups(delta: float = 1.0 / 60.0) -> void:
	for i in range(_pickups.size() - 1, -1, -1):
		var pickup := _pickups[i]
		if not is_instance_valid(pickup) or pickup.is_expired():
			_pickups.remove_at(i)
			continue
		if _player.is_dead or _game_over:
			continue
		_drift_towards_player(pickup, delta)
		if _arc_distance(pickup.surface_dir, _player.surface_dir) > pickup_collect_distance:
			continue
		var kind := pickup.kind
		var amount := pickup.xp_amount
		pickup.collected = true
		pickup.queue_free()
		_pickups.remove_at(i)
		_apply_pickup(kind, amount)


## The MAGNETIZE perk: experience orbs inside the magnet radius crawl towards
## the player, so a LUCK build hoovers up the planet without extra effort.
func _drift_towards_player(pickup: Pickup, delta: float) -> void:
	if not _player.magnetize or pickup.kind != Pickup.Kind.EXPERIENCE:
		return
	var distance := _arc_distance(pickup.surface_dir, _player.surface_dir)
	if distance > magnet_radius or distance <= pickup_collect_distance:
		return
	var heading := SphereMath.project_tangent(_player.surface_dir - pickup.surface_dir, pickup.surface_dir)
	if heading.length_squared() < 0.000001:
		return
	var travel := minf(
		magnet_speed * delta / maxf(planet_radius, 1.0),
		distance / maxf(planet_radius, 1.0)
	)
	pickup.surface_dir = SphereMath.advance_dir(pickup.surface_dir, heading.normalized(), travel)
	pickup.refresh_position()


func _apply_pickup(kind: Pickup.Kind, amount: int = 1) -> void:
	match kind:
		Pickup.Kind.RAPID_FIRE:
			_player.add_rapid_fire(_player.rapid_fire_seconds)
			_hud.show_message(Pickup.label_for(kind), 1.0)
		Pickup.Kind.SHIELD:
			_player.add_shield(1)
			_hud.show_message(Pickup.label_for(kind), 1.0)
		Pickup.Kind.MAGNET:
			var grabbed := _collect_all_experience()
			_hud.show_message("MAGNET +%d XP" % grabbed if grabbed > 0 else "MAGNET: NO ORBS", 1.2)
		Pickup.Kind.NOVA:
			_detonate_nova()
		Pickup.Kind.STASIS:
			_stasis_time = maxf(_stasis_time, stasis_duration)
			_hud.show_message(Pickup.label_for(kind), 1.0)
		Pickup.Kind.SATELLITE:
			_player.add_temporary_satellites(1, _player.satellite_pickup_seconds)
			_hud.show_message(Pickup.label_for(kind), 1.0)
		Pickup.Kind.WEAPON:
			_claim_weapon()
		Pickup.Kind.EXPERIENCE:
			var bonus := _player.experience_bonus()
			_queue_level_ups(_player.add_experience(amount + bonus))
		_:
			if _player.heal(1):
				_hud.show_message(Pickup.label_for(kind), 1.0)
			else:
				var bounty := score_per_kill * _wave
				_score += bounty
				_hud.show_message("FULL HEALTH +%d" % bounty, 1.0)


## True while the run has an unfound weapon left to hand out.
func _has_locked_weapon() -> bool:
	return _next_locked_weapon() >= 0


## The next weapon the run has not found yet, or -1 when the arsenal is complete.
func _next_locked_weapon() -> int:
	for id in Weapons.all():
		if not _player.unlocked_weapons.has(id):
			return id
	return -1


## A weapon crate: hands over the next unfound weapon, or cycles when there is
## nothing new left to find.
func _claim_weapon() -> void:
	var next := _next_locked_weapon()
	if next >= 0 and _player.unlock_weapon(next):
		_hud.show_message("NEW WEAPON: %s" % Weapons.title(next), 1.8)
		return
	_player.cycle_weapon()
	_hud.show_message(Weapons.title(_player.weapon), 1.0)


## The dash: a short burst of speed with a window of invulnerability, which is the
## answer to being surrounded (and to a mountain wall you do not want to skirt).
## Refused while the run is frozen, dead or between waves of the choice screen.
func _request_dash() -> void:
	if _player.is_dead or _game_over or _choosing or _menu_open:
		return
	_player.start_dash()


## The HUD's weapon chip (a tap, or Q/E) steps to the next weapon in the bag.
func _cycle_weapon() -> void:
	if _menu_open:
		return
	var before := _player.weapon
	_player.cycle_weapon()
	if _player.weapon == before:
		return
	_hud.show_message(Weapons.title(_player.weapon), 0.8)


## MAGNET: every experience orb on the planet comes to the player right now.
func _collect_all_experience() -> int:
	var total := 0
	for i in range(_pickups.size() - 1, -1, -1):
		var pickup := _pickups[i]
		if not is_instance_valid(pickup) or pickup.kind != Pickup.Kind.EXPERIENCE:
			continue
		total += pickup.xp_amount
		pickup.collected = true
		pickup.queue_free()
		_pickups.remove_at(i)
	if total > 0:
		_queue_level_ups(_player.add_experience(total))
	return total


## NOVA: hurts and shoves every enemy around the player.
func _detonate_nova() -> int:
	var hits := 0
	for enemy in _enemies:
		if not is_instance_valid(enemy) or enemy.is_dying():
			continue
		hits += 1
		enemy.knock_back(_player.surface_dir, shockwave_distance)
		if enemy.take_hit(nova_damage):
			_register_kill(enemy)
	_hud.show_message("NOVA x%d" % hits if hits > 0 else "NOVA: CLEAR", 1.0)
	return hits


## Shared by bullet hits and novas: score, experience and wave bookkeeping.
func _register_kill(enemy: Enemy) -> void:
	_kills += 1
	var multiplier := elite_score_multiplier if enemy.is_elite() else 1
	_score += score_per_kill * _wave * multiplier
	_check_wave()
	_drop_experience(enemy.surface_dir, experience_per_kill * multiplier)


func _nearest_enemy(from_dir: Vector3) -> Enemy:
	var best: Enemy = null
	var best_distance := INF
	for enemy in _enemies:
		if not is_instance_valid(enemy) or enemy.is_dying():
			continue
		var distance := _arc_distance(enemy.surface_dir, from_dir)
		if distance < best_distance:
			best_distance = distance
			best = enemy
	return best


# --- orbiting guns -----------------------------------------------------------

## Keeps one drone per gun the player currently owns.
func _sync_satellites() -> void:
	var wanted := _player.total_satellites()
	# Space the ring out over every slot the ship could ever own, so a new drone
	# never lands on top of one that is already flying.
	var slots := maxi(_player.max_orbiting_guns + _player.max_bonus_satellites, 1)
	while _satellites.size() < wanted:
		var drone := SATELLITE_SCENE.instantiate() as Satellite
		_entities.add_child(drone)
		drone.terrain = _terrain
		drone.setup(float(_satellites.size()) * TAU / float(slots), planet_radius)
		_satellites.append(drone)
	while _satellites.size() > wanted:
		var spare: Satellite = _satellites.pop_back()
		if is_instance_valid(spare):
			spare.queue_free()


func _step_satellites(delta: float) -> void:
	for drone in _satellites:
		if not is_instance_valid(drone):
			continue
		drone.step(delta, _player.surface_dir)
		if not drone.wants_to_fire():
			continue
		var target := _nearest_enemy(drone.surface_dir)
		if target == null:
			continue
		var heading := drone.direction_to(target.surface_dir)
		if heading == Vector3.ZERO:
			continue
		drone.consume_shot()
		_spawn_bullet_at(heading, drone.surface_dir, _player.satellite_pierce, Weapons.Id.PULSE)
		if _player.satellite_twin:
			_spawn_bullet_at(
				_rotate_around_surface(heading, spread_step),
				drone.surface_dir,
				_player.satellite_pierce,
				Weapons.Id.PULSE
			)


func _drop_experience(at_dir: Vector3, amount: int) -> void:
	if amount <= 0:
		return
	var orb := PICKUP_SCENE.instantiate() as Pickup
	_entities.add_child(orb)
	orb.terrain = _terrain
	orb.setup(Pickup.Kind.EXPERIENCE, _terrain.free_dir(at_dir, 0.4), planet_radius, amount)
	_pickups.append(orb)


# --- level ups ---------------------------------------------------------------

## Queues one upgrade choice per level earned and shows the first one.
func _queue_level_ups(count: int) -> void:
	if count <= 0:
		return
	_pending_level_ups += count
	if not _choosing:
		_begin_choice()


## Deals [constant Upgrades.CHOICES_PER_LEVEL] distinct trees, shuffled, so the
## player can specialise or spread out and no two level-ups look the same.
func _roll_choices() -> Array[Dictionary]:
	var pool := Upgrades.all_branches()
	for i in range(pool.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var swap: int = pool[i]
		pool[i] = pool[j]
		pool[j] = swap
	var cards: Array[Dictionary] = []
	for i in range(mini(Upgrades.CHOICES_PER_LEVEL, pool.size())):
		var branch: int = pool[i]
		cards.append(Upgrades.card(branch, _player.tree_level(branch) + 1))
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
	# The wave cannot advance while a boss is still standing.
	if _boss_alive():
		return
	if _kills < kills_per_wave * _wave:
		return
	_wave += 1
	_spawn_interval = maxf(min_spawn_interval, base_spawn_interval * pow(0.87, float(_wave - 1)))
	if _player.bulwark:
		_player.add_shield(1)
	_hud.show_message("WAVE %d" % _wave, 1.4)


# --- signals -----------------------------------------------------------------

func _on_player_fired(direction: Vector3) -> void:
	var weapon := _player.weapon
	if Weapons.drops_mines(weapon):
		_drop_mine()
		return
	var extra := maxi(_player.spread_shots, 0)
	# SPREAD SHOT: a symmetric fan around the aim direction. The heavy weapons
	# fire single shots, so the perk only widens the pulse cannon.
	if extra <= 0 or weapon != Weapons.Id.PULSE:
		_spawn_bullet(direction)
		return
	for i in range(extra + 1):
		var offset := (float(i) - float(extra) * 0.5) * spread_step
		_spawn_bullet(_rotate_around_surface(direction, offset))


func _spawn_bullet(direction: Vector3) -> void:
	_spawn_bullet_at(direction, _player.surface_dir, _player.pierce_rounds)


## [param weapon] defaults to whatever the ship is carrying; the drones pass the
## pulse cannon explicitly, because a drone is not an arsenal.
func _spawn_bullet_at(direction: Vector3, from_dir: Vector3, pierce: int, weapon: int = -1) -> void:
	# The muzzle sits slightly in front of whatever fired, which on a sphere is
	# just a small extra step along the surface.
	var shot_weapon := _player.weapon if weapon < 0 else weapon
	var spawn_dir := SphereMath.advance_dir(from_dir, direction, 0.9 / maxf(planet_radius, 1.0))
	var bullet := BULLET_SCENE.instantiate() as Bullet
	_entities.add_child(bullet)
	bullet.terrain = _terrain
	bullet.setup(spawn_dir, direction, planet_radius)
	bullet.speed = Weapons.speed_of(shot_weapon)
	bullet.lifetime = Weapons.lifetime_of(shot_weapon)
	bullet.damage = Weapons.damage_of(shot_weapon)
	bullet.splash = Weapons.splash_of(shot_weapon)
	bullet.lob = Weapons.lob_of(shot_weapon)
	bullet.ignores_rocks = Weapons.ignores_rocks(shot_weapon)
	bullet.ignores_cliffs = Weapons.ignores_cliffs(shot_weapon)
	bullet.pierce = pierce + Weapons.pierce_of(shot_weapon)
	bullet.set_shot_color(Weapons.color(shot_weapon))
	_bullets.append(bullet)


## MINES: leaves a trap on the surface behind the ship rather than firing a shot.
func _drop_mine() -> void:
	var mine := Mine.new()
	_entities.add_child(mine)
	mine.terrain = _terrain
	mine.damage = Weapons.damage_of(Weapons.Id.MINES)
	mine.trigger_radius = Weapons.MINE_TRIGGER_RADIUS
	mine.blast_radius = Weapons.MINE_BLAST_RADIUS
	mine.lifetime = Weapons.MINE_LIFETIME
	mine.setup(_player.surface_dir, planet_radius)
	_mines.append(mine)
	while _mines.size() > Weapons.MINE_LIMIT:
		var oldest: Mine = _mines.pop_front()
		if is_instance_valid(oldest):
			oldest.alive = false


## Steps the mines and sets off any that a victim has walked up to.
func _step_mines(delta: float) -> void:
	for i in range(_mines.size() - 1, -1, -1):
		var mine := _mines[i]
		if not is_instance_valid(mine):
			_mines.remove_at(i)
			continue
		mine.step(delta)
		if not mine.armed:
			continue
		if _mine_has_victim(mine):
			_detonate_mine(mine)
			_mines.remove_at(i)
			continue
		if not mine.alive:
			mine.queue_free()
			_mines.remove_at(i)


func _mine_has_victim(mine: Mine) -> bool:
	for enemy in _enemies:
		if is_instance_valid(enemy) and not enemy.is_dying():
			if _arc_distance(enemy.surface_dir, mine.surface_dir) <= mine.trigger_radius:
				return true
	if _boss_alive() and _arc_distance(_boss.surface_dir, mine.surface_dir) <= mine.trigger_radius:
		return true
	return false


func _detonate_mine(mine: Mine) -> void:
	_hurt_in_radius(mine.surface_dir, mine.blast_radius, mine.damage)
	mine.alive = false
	mine.queue_free()


## Hurts everything within [param radius] world units of [param at_dir]. This is the
## splash both the mortar shells and the mines use.
func _hurt_in_radius(at_dir: Vector3, radius: float, damage: int) -> int:
	var hits := 0
	for enemy in _enemies:
		if not is_instance_valid(enemy) or enemy.is_dying():
			continue
		if _arc_distance(enemy.surface_dir, at_dir) > radius:
			continue
		hits += 1
		if enemy.take_hit(damage):
			_register_kill(enemy)
	if _boss_alive() and _arc_distance(_boss.surface_dir, at_dir) <= radius + boss_hit_padding:
		hits += 1
		if _boss.take_hit(damage):
			_on_boss_killed()
	return hits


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
