extends Node

## Headless gameplay self-test.
##
## Boots the real game scene, drives it with simulated stick input for a few
## seconds and asserts the things that are easy to break and hard to see:
## running around the sphere, the player staying planted on its surface, the
## camera keeping the player centred, aiming/firing, spawning, bullet hits,
## damage, invulnerability, the touch stick layer that the web build uses,
## power-up pickups, the wave-by-wave enemy tiers, experience, the level-up
## choice flow, the upgrade trees with their five-level milestone perks, the six
## enemy archetypes and what makes each behave differently, enemy shots, the
## swept-arc collision test, the fixed timestep, the focus pause, the boss, the
## rocky props that block bullets and movement, and the relief itself: hills the
## ship rides over, slopes too steep to climb, and cliffs that stop shots.
##
## Run it (no display needed):
##   godot --headless --path . --fixed-fps 60 res://tests/headless_smoke.tscn
##
## Exits with code 0 when everything passes, 1 otherwise, so CI can gate on it.

const MAIN_SCENE: PackedScene = preload("res://scenes/main.tscn")
const BULLET_SCENE: PackedScene = preload("res://scenes/bullet.tscn")
const PICKUP_SCENE: PackedScene = preload("res://scenes/pickup.tscn")
const ENEMY_SCENE: PackedScene = preload("res://scenes/enemy.tscn")

const RUN_TIME: float = 5.0
const ATOL: float = 0.01

var _game: Game
var _player: Player
var _hud: Hud
var _camera: Camera3D
var _camera_rig: ChaseCamera

var _checks: int = 0
var _failures: int = 0
var _elapsed: float = 0.0
var _heartbeat: float = 0.0

var _start_dir: Vector3 = Vector3.UP
var _hit_target: Enemy
var _hit_health: int = 0

var _did_move: bool = false
var _did_shoot: bool = false
var _did_spawn: bool = false
var _did_hit: bool = false
var _did_damage: bool = false
var _did_touch: bool = false
var _did_power_ups: bool = false
var _did_upgrades: bool = false
var _did_enemies: bool = false
var _did_boss: bool = false
var _did_terrain: bool = false
var _did_camera_shot: bool = false


func _ready() -> void:
	_game = MAIN_SCENE.instantiate() as Game
	add_child(_game)

	_player = _game.get_node_or_null("Entities/Player") as Player
	_hud = _game.get_node_or_null("HUD") as Hud
	_camera = get_viewport().get_camera_3d()
	_camera_rig = _camera.get_parent() as ChaseCamera if _camera != null else null
	if _player == null or _camera == null:
		_check("game scene instanced (player + camera)", false)
		_finish()
		return

	_check("touch stick widget is part of the scene", _game.get_node_or_null("TouchSticks") is TouchSticks)

	# The menu owns the game until PLAY, so check it first and then hand over: the
	# rest of this test drives the run, not the front end.
	_frontend_checks()
	_game.call("begin_run")

	_start_dir = _player.surface_dir
	# Pretend the player is holding the left stick forward and the right stick
	# to the right, which should run and auto-fire.
	Input.action_press("move_up")
	Input.action_press("aim_right")


func _process(delta: float) -> void:
	_elapsed += delta
	if not _did_camera_shot and _elapsed > 1.5:
		_did_camera_shot = true
		_check(
			"play swings the camera back onto the ship",
			_camera_rig == null or _camera_rig.reveal_amount() < 0.25
		)
	_heartbeat += delta
	if _heartbeat >= 0.5:
		_heartbeat = 0.0
		print("[SMOKE] t=%.1f choosing=%s" % [_elapsed, str(_game.get("_choosing"))])
	if _game == null or _player == null:
		return

	if _elapsed > 0.5 and not _did_move:
		_did_move = true
		_check("holding the left stick moves the player", _player.surface_dir.angle_to(_start_dir) > 0.02)
		var terrain_node := _game.get_node_or_null("Terrain") as Terrain
		var expected_ground := _game.planet_radius
		if terrain_node != null:
			# The whole hull rests on the ground, not just the point under its centre.
			expected_ground += terrain_node.resting_height(_player.surface_dir, _player.hull_footprint)
		_check(
			"player stands on the ground",
			absf(_player.global_position.length() - expected_ground) < ATOL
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

	if _elapsed > 2.8 and not _did_power_ups:
		_did_power_ups = true
		# Everything below is synchronous, so no enemy bite or spawn can slip in
		# between the setup and the assertion.

		# --- health pickups ---------------------------------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		_player.take_damage(2)
		var hurt := _player.health
		_check("damage leaves the player hurt", hurt < _player.max_health)
		_check("a health pickup heals one heart", _player.heal(1) and _player.health == hurt + 1)
		_player.heal(_player.max_health)
		_check("healing never exceeds the maximum", _player.health == _player.max_health)
		_check("a health pickup at full health does nothing", not _player.heal(1))

		# --- shields ----------------------------------------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		_player.add_shield(1)
		var before_shield_hit := _player.health
		_check("a shield raises the charge count", _player.shield_charges == 1)
		_player.take_damage(1)
		_check(
			"a shield absorbs a hit instead of a heart",
			_player.health == before_shield_hit and _player.shield_charges == 0
		)

		# --- rapid fire -------------------------------------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		var normal_interval := _player.shot_interval()
		_player.add_rapid_fire(_player.rapid_fire_seconds)
		_check("rapid fire shortens the shot interval", _player.shot_interval() < normal_interval * 0.75)
		_check("rapid fire runs on a timer", _player.rapid_fire_time > 0.0)
		_player.reset(_player.surface_dir, _game.planet_radius)
		_check("a restart clears the power-ups", _player.shot_interval() == normal_interval)

		# --- tougher enemies as the waves go on -------------------------------
		var boss := ENEMY_SCENE.instantiate() as Enemy
		boss.set_tier(2, true)
		_check("tougher enemies get extra health", boss.max_health == 5 and boss.health == 5)
		_check("elites hit harder", boss.contact_damage == 2)
		_check("elites are flagged as elite", boss.is_elite())
		var grunt := ENEMY_SCENE.instantiate() as Enemy
		grunt.set_tier(1, false)
		_check("normal enemies get the wave bonus too", grunt.max_health == 4 and not grunt.is_elite())
		boss.free()
		grunt.free()

		var wave_before := int(_game.get("_wave"))
		_game.set("_wave", 1)
		_check("wave 1 enemies are the baseline", int(_game.call("_enemy_health_bonus")) == 0)
		_game.set("_wave", 7)
		_check("later waves add enemy health", int(_game.call("_enemy_health_bonus")) == 2)
		_check("later waves also speed enemies up", float(_game.call("_enemy_speed_multiplier")) > 1.2)
		_game.set("_wave", wave_before)

		# --- pickups in the world ---------------------------------------------
		var pickups := _game_pickups()
		pickups.clear()
		_game.call("_spawn_pickup")
		_check("pickups can spawn", pickups.size() == 1)
		if pickups.size() == 1:
			var spawned: Pickup = pickups[0]
			_check("a spawned pickup sits on the surface", absf(spawned.surface_dir.length() - 1.0) < ATOL)
			_check("a spawned pickup floats above the ground", spawned.global_position.length() > _game.planet_radius)
		for pickup in pickups:
			if is_instance_valid(pickup):
				pickup.queue_free()
		pickups.clear()

		# --- walking over one collects it -------------------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		_player.take_damage(1)
		var before_pickup := _player.health
		var heart := PICKUP_SCENE.instantiate() as Pickup
		_game.get_node("Entities").add_child(heart)
		heart.setup(Pickup.Kind.HEALTH, _player.surface_dir, _game.planet_radius)
		pickups.append(heart)
		_game.call("_step_pickups")
		_check("a health pickup under the player is collected", _player.health == before_pickup + 1)
		_check("collected pickups leave the world", pickups.is_empty())

	if _elapsed > 3.4 and not _did_upgrades:
		_did_upgrades = true
		# --- experience and levels --------------------------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		var needed := _player.experience_to_next()
		_check("experience buys a level", _player.add_experience(needed) == 1 and _player.level == 2)
		_check("the level soaks up the experience it cost", _player.experience == 0)
		_check("every level costs more than the last", _player.experience_to_next() > needed)

		# --- three cards dealt from the five trees ---------------------------
		var cards: Array[Dictionary] = _game.call("_roll_choices")
		_check("a level-up offers three choices", cards.size() == 3)
		_check(
			"the three choices are three different trees",
			int(cards[0]["tree"]) != int(cards[1]["tree"])
			and int(cards[1]["tree"]) != int(cards[2]["tree"])
			and int(cards[0]["tree"]) != int(cards[2]["tree"])
		)
		var drawn: Array[int] = []
		for card in cards:
			drawn.append(int(card["tree"]))
		_check("the cards come from the five-tree pool", _all_in_pool(drawn))
		_check("cards name the level they would buy", int(cards[0]["level"]) == 1 and str(cards[0]["bonus"]) != "")

		# --- the world freezes while the player picks ------------------------
		_game.set("_pending_level_ups", 1)
		_game.call("_begin_choice")
		_check("a level-up opens the choice screen", bool(_game.get("_choosing")) and _hud != null and _hud.is_choosing())
		var active := _game.get("_active_choices") as Array
		var shown: Array[int] = []
		for card in active:
			shown.append(int(card["tree"]))
		_check("every shown card maps to a tree", active.size() == 3 and _all_in_pool(shown))
		var picked_tree := int(active[0]["tree"])
		var level_before := _player.tree_level(picked_tree)
		_game.call("_on_upgrade_chosen", 0)
		_check("picking a card spends the level", _player.tree_level(picked_tree) == level_before + 1)
		_check("the choice screen closes after the pick", not bool(_game.get("_choosing")))

		# --- the cards answer to real input events ---------------------------
		_game.set("_pending_level_ups", 1)
		_game.call("_begin_choice")
		var number_key := InputEventKey.new()
		number_key.keycode = KEY_3
		number_key.pressed = true
		_hud.call("_input", number_key)
		_check("a number key picks that card", not bool(_game.get("_choosing")))

		_game.set("_pending_level_ups", 1)
		_game.call("_begin_choice")
		var tap := InputEventScreenTouch.new()
		tap.index = 0
		tap.pressed = true
		tap.position = _hud.choice_card_rect(1).get_center()
		_hud.call("_input", tap)
		_check("tapping a card picks it", not bool(_game.get("_choosing")))

		# --- five levels in one tree unlock its unique perk ------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		var base_health := _player.max_health
		_player.grant_upgrade(Upgrades.Branch.HULL)
		_check("a HULL level buys a heart", _player.max_health == base_health + 1)
		for i in range(4):
			_player.grant_upgrade(Upgrades.Branch.HULL)
		_check("HULL 5 unlocks its own perk (REGENERATOR)", _player.regenerator)
		_check("HULL 5 did not unlock another tree's perk", not _player.spread_shots and not _player.slipstream)
		_check("the milestone is only every five levels", Upgrades.milestone_tier(5) == 0 and Upgrades.milestone_tier(7) == -1)
		_check("the perk shows up on the card", Upgrades.milestone_name(Upgrades.Branch.HULL, 5) == "REGENERATOR")

		_player.reset(_player.surface_dir, _game.planet_radius)
		var base_interval := _player.fire_interval
		_player.grant_upgrade(Upgrades.Branch.GUNS)
		_check("a GUNS level makes the gun faster", _player.fire_interval < base_interval)
		for i in range(4):
			_player.grant_upgrade(Upgrades.Branch.GUNS)
		_check("GUNS 5 unlocks SPREAD SHOT", _player.spread_shots == 2)
		var bullets_before := _game_bullets().size()
		_game.call("_on_player_fired", SphereMath.tangent_hint(_player.surface_dir))
		_check("spread shot fires a fan of three", _game_bullets().size() == bullets_before + 3)
		for i in range(5):
			_player.grant_upgrade(Upgrades.Branch.GUNS)
		_check("GUNS 10 unlocks PIERCING ROUNDS", _player.pierce_rounds == 1)
		_check("both GUNS perks stay on", _player.spread_shots == 2)

		_player.reset(_player.surface_dir, _game.planet_radius)
		var base_speed := _player.move_speed
		for i in range(5):
			_player.grant_upgrade(Upgrades.Branch.ENGINE)
		_check("an ENGINE level makes the ship faster", _player.move_speed > base_speed)
		_check("ENGINE 5 unlocks SLIPSTREAM", _player.slipstream)
		_player.reset(_player.surface_dir, _game.planet_radius)
		_check("resetting returns the ship to its base stats", _player.tree_level(Upgrades.Branch.ENGINE) == 0 and not _player.slipstream)

		# --- ORBIT: drones and their milestones ------------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		_game.call("_start_run")
		_check("a fresh ship has no drones yet", _player.total_satellites() == 0)
		_player.grant_upgrade(Upgrades.Branch.ORBIT)
		_check("an ORBIT level adds a drone", _player.total_satellites() == 1)
		for i in range(4):
			_player.grant_upgrade(Upgrades.Branch.ORBIT)
		_check("ORBIT 5 unlocks TWIN SHOT", _player.satellite_twin)
		_check("ORBIT is capped so the ring cannot grow forever", _player.total_satellites() <= _player.max_orbiting_guns)
		var satellites := _game.get("_satellites") as Array
		_game.call("_sync_satellites")
		_check("the game spawns one drone per orbiting gun", satellites.size() == _player.total_satellites())
		if satellites.size() > 0:
			var drone: Satellite = satellites[0]
			drone.step(0.1, _player.surface_dir)
			_check("drones hover above the surface", absf(drone.surface_dir.length() - 1.0) < ATOL)
			_check("drones sit off to the side of the player", drone.surface_dir.distance_to(_player.surface_dir) > 0.01)
		for i in range(5):
			_player.grant_upgrade(Upgrades.Branch.ORBIT)
		_check("ORBIT 10 unlocks ORBITAL LANCE", _player.satellite_pierce == 1)
		_player.reset(_player.surface_dir, _game.planet_radius)
		_game.call("_start_run")

		# --- LUCK: pickup haste, magnetize and gilded ------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		var base_haste := _player.pickup_haste()
		for i in range(5):
			_player.grant_upgrade(Upgrades.Branch.LUCK)
		_check("a LUCK level shortens the wait between pickups", _player.pickup_haste() < base_haste)
		_check("LUCK 5 unlocks MAGNETIZE", _player.magnetize)
		_check("LUCK 3 already pays extra experience", _player.experience_bonus() >= 1)
		for i in range(5):
			_player.grant_upgrade(Upgrades.Branch.LUCK)
		_check("LUCK 10 unlocks GILDED", _player.gilded)
		_check("GILDED doubles the experience bonus", _player.experience_bonus() >= 4)
		_check("LUCK 5 did not unlock another tree's perk", not _player.slipstream and not _player.regenerator)
		_player.reset(_player.surface_dir, _game.planet_radius)

		# --- experience orbs -------------------------------------------------
		var orbs := _game_pickups()
		orbs.clear()
		_game.call("_drop_experience", _player.surface_dir, 2)
		_check("kills drop experience orbs", orbs.size() == 1)
		if orbs.size() == 1:
			var orb: Pickup = orbs[0]
			_check("the orb knows what it is worth", orb.kind == Pickup.Kind.EXPERIENCE and orb.xp_amount == 2)
		_game.call("_step_pickups")
		_check("walking over an orb banks the experience", _player.experience == 2)

		# --- MAGNET: every orb on the planet, from anywhere -------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		for i in range(3):
			_game.call("_drop_experience", _far_dir(), 1)
		var orbs_before := _game_pickups().size()
		_check("orbs scattered away from the player are still on the planet", orbs_before == 3)
		_player.experience = 0
		_game.call("_apply_pickup", Pickup.Kind.MAGNET, 1)
		_check("MAGNET vacuums up orbs it never touched", _game_pickups().is_empty())
		_check("MAGNET banks the experience of every orb", _player.experience == 3)

		# --- NOVA: hurts everything nearby -----------------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		var enemies := _game_enemies()
		enemies.clear()
		for i in range(3):
			var foe := ENEMY_SCENE.instantiate() as Enemy
			_game.get_node("Entities").add_child(foe)
			foe.setup(_far_dir(), _game.planet_radius, 1.0)
			enemies.append(foe)
		_check("NOVA reports every enemy it hit", int(_game.call("_detonate_nova")) == 3)
		for spent in enemies:
			if is_instance_valid(spent):
				spent.queue_free()
		enemies.clear()

		# --- STASIS: slows the world ------------------------------------------
		_game.set("_stasis_time", 0.0)
		_game.call("_apply_pickup", Pickup.Kind.STASIS, 1)
		_check("STASIS freezes the clock for a while", float(_game.get("_stasis_time")) > 0.0)

		# --- SATELLITE: a temporary drone that expires ------------------------
		_player.reset(_player.surface_dir, _game.planet_radius)
		var owned := _player.total_satellites()
		_game.call("_apply_pickup", Pickup.Kind.SATELLITE, 1)
		_check("SATELLITE lends an extra drone", _player.total_satellites() == owned + 1)
		_player.call("_update_drones", _player.satellite_pickup_seconds + 1.0)
		_check("the borrowed drone leaves when its time is up", _player.total_satellites() == owned)

		# --- every kind has its own label and colour --------------------------
		var labels := {}
		var colours := {}
		for kind in Pickup.Kind.values():
			labels[str(Pickup.label_for(kind))] = true
			colours[Pickup.color_for(kind)] = true
		_check("every pickup kind has its own label", labels.size() == Pickup.Kind.size())
		_check("every pickup kind has its own colour", colours.size() == Pickup.Kind.size())

		# --- the HUD describes all of it -------------------------------------
		_hud.update_power_ups(3.0, 2, 4.0, 3)
		var power_text := str((_hud.get("_power_label") as Label).text)
		_check(
			"the HUD lists every effect that is running",
			power_text.contains("RAPID FIRE")
			and power_text.contains("SHIELD x2")
			and power_text.contains("STASIS")
			and power_text.contains("DRONES x3")
		)
		_hud.update_trees(1, 2, 3, 4, 5)
		var tree_text := str((_hud.get("_trees_label") as Label).text)
		_check(
			"the HUD shows a level for all five trees",
			tree_text.contains("ORBIT 4") and tree_text.contains("LUCK 5") and tree_text.contains("GUNS 1")
		)

	if _elapsed > 4.2 and not _did_enemies:
		_did_enemies = true
		_enemy_archetypes()
		_enemy_separation()
		_enemy_shots()
		_swept_collisions()
		_fixed_timestep()

	if _elapsed > 4.4 and not _did_terrain:
		_did_terrain = true
		_terrain_checks()

	if _elapsed > 4.6 and not _did_boss:
		_did_boss = true
		_boss_fight()
		_focus_pause()

	if _elapsed > RUN_TIME:
		_finish()


# --- enemy archetypes ---------------------------------------------------------

func _enemy_archetypes() -> void:
	var grunt := Enemy.preset(Enemy.Kind.GRUNT)
	var tank := Enemy.preset(Enemy.Kind.TANK)
	var swarm := Enemy.preset(Enemy.Kind.SWARM)
	_check("every archetype has its own stats", int(tank["health"]) > int(grunt["health"]) and float(swarm["speed"]) > float(tank["speed"]))
	_check("ranged archetypes carry a fire rate", float(Enemy.preset(Enemy.Kind.SNIPER)["fire"]) > 0.0 and float(Enemy.preset(Enemy.Kind.GRUNT)["fire"]) == 0.0)
	_check("every archetype has its own colour", Enemy.color_for(Enemy.Kind.TANK) != Enemy.color_for(Enemy.Kind.GRUNT))

	var dir := _far_dir()
	var tank_body := _spawn_test_enemy(Enemy.Kind.TANK, dir)
	_check("a tank is slow, armoured and bites for two", tank_body.max_health == 8 and tank_body.contact_damage == 2 and tank_body.speed < 3.0)
	var swarm_body := _spawn_test_enemy(Enemy.Kind.SWARM, dir)
	_check("a swarmling is small and quick", swarm_body.max_health == 2 and swarm_body.speed > 4.0)

	# A sniper keeps its distance from the player and eventually shoots.
	var close_dir := SphereMath.advance_dir(
		_player.surface_dir, SphereMath.tangent_hint(_player.surface_dir), 2.0 / _game.planet_radius
	)
	var sniper := _spawn_test_enemy(Enemy.Kind.SNIPER, close_dir)
	_check("a sniper is a ranged enemy", sniper.is_ranged())
	var close_before := sniper.surface_dir.angle_to(_player.surface_dir)
	for i in range(20):
		sniper.step(1.0 / 60.0, _player.surface_dir)
	_check("a sniper backs off when you close in", sniper.surface_dir.angle_to(_player.surface_dir) > close_before)
	for i in range(200):
		sniper.step(1.0 / 60.0, _player.surface_dir)
	_check("a sniper reloads and asks to shoot", sniper.wants_to_fire())

	# An orbiter circles instead of closing in.
	var ring_dir := SphereMath.advance_dir(
		_player.surface_dir, SphereMath.tangent_hint(_player.surface_dir), 6.0 / _game.planet_radius
	)
	var orbiter := _spawn_test_enemy(Enemy.Kind.ORBITER, ring_dir)
	var orbiter_start := orbiter.surface_dir
	var orbit_gap := orbiter.surface_dir.angle_to(_player.surface_dir)
	for i in range(120):
		orbiter.step(1.0 / 60.0, _player.surface_dir)
	_check("an orbiter strafes around the player", orbiter.surface_dir.angle_to(orbiter_start) > 0.01)
	_check(
		"an orbiter holds its ring",
		absf(orbiter.surface_dir.angle_to(_player.surface_dir) - orbit_gap) < 0.35
	)

	# A charger telegraphs before it dashes.
	var charger := _spawn_test_enemy(Enemy.Kind.CHARGER, SphereMath.advance_dir(
		_player.surface_dir, SphereMath.tangent_hint(_player.surface_dir), 5.0 / _game.planet_radius
	))
	charger.step(1.0 / 60.0, _player.surface_dir)
	_check("a charger winds up before it dashes", charger.charge_state == Enemy.Charge.WINDUP)
	for i in range(40):
		charger.step(1.0 / 60.0, _player.surface_dir)
	_check("the windup turns into a dash", charger.charge_state == Enemy.Charge.DASH and charger.speed > 10.0)
	_check("a charger is worth hitting", charger.max_health == 4)

	_clear_enemies()


func _spawn_test_enemy(kind: Enemy.Kind, dir: Vector3) -> Enemy:
	var enemy := _game.call("_spawn_enemy_of_kind", kind, dir) as Enemy
	enemy.set_tier(0, false)
	return enemy


## A direction with a wide berth around every rock, so the "nothing blocks this"
## check cannot trip over a different rock by accident.
func _open_dir(terrain: Terrain, rocks: Array) -> Vector3:
	var widest := 0.0
	for rock in rocks:
		widest = maxf(widest, rock.radius)
	for i in range(400):
		var candidate := Vector3(
			randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)
		)
		if candidate.length_squared() < 0.05:
			continue
		candidate = candidate.normalized()
		var clear := true
		for rock in rocks:
			if rock.dir.angle_to(candidate) * terrain.radius < widest + rock.radius + 2.0:
				clear = false
				break
		if clear:
			return candidate
	return Vector3.ZERO


func _clear_enemies() -> void:
	var enemies := _game_enemies()
	for enemy in enemies:
		if is_instance_valid(enemy):
			enemy.queue_free()
	enemies.clear()


func _enemy_separation() -> void:
	var enemies := _game_enemies()
	enemies.clear()
	var stack_dir := _far_dir()
	var first := _spawn_test_enemy(Enemy.Kind.GRUNT, stack_dir)
	var second := _spawn_test_enemy(Enemy.Kind.GRUNT, stack_dir)
	_game.call("_apply_separation")
	_check(
		"stacked enemies are pushed apart",
		first.separation.length() > 0.0 and second.separation.length() > 0.0
	)
	_check(
		"the push points in opposite directions",
		first.separation.dot(second.separation) < 0.0
	)
	_clear_enemies()


func _enemy_shots() -> void:
	_player.reset(_player.surface_dir, _game.planet_radius)
	var shots := _game.get("_enemy_bullets") as Array
	shots.clear()
	var heading := SphereMath.tangent_hint(_player.surface_dir)
	_game.call("_fire_enemy_shot", _player.surface_dir, heading)
	_check("enemies can put a shot in the air", shots.size() == 1)
	if shots.size() == 1:
		_check("enemy shots are marked hostile", (shots[0] as Bullet).hostile)
		# Park the shot on the player so the hit is deterministic.
		(shots[0] as Bullet).previous_dir = _player.surface_dir
		(shots[0] as Bullet).surface_dir = _player.surface_dir
	var health_before := _player.health
	_game.call("_resolve_enemy_shots")
	_check("an enemy shot on the player costs a heart", _player.health == health_before - 1)
	_check("the shot is spent on the hit", not (shots[0] as Bullet).alive)

	_player.reset(_player.surface_dir, _game.planet_radius)
	_player.add_shield(1)
	var shielded := _player.health
	shots.clear()
	_game.call("_fire_enemy_shot", _player.surface_dir, heading)
	if shots.size() == 1:
		(shots[0] as Bullet).previous_dir = _player.surface_dir
		(shots[0] as Bullet).surface_dir = _player.surface_dir
	_game.call("_resolve_enemy_shots")
	_check("a shield eats an enemy shot", _player.health == shielded and _player.shield_charges == 0)
	shots.clear()
	_player.reset(_player.surface_dir, _game.planet_radius)


func _swept_collisions() -> void:
	var point := Vector3(0.0, 1.0, 0.0)
	var from_dir := SphereMath.advance_dir(point, Vector3(1.0, 0.0, 0.0), 0.15)
	var to_dir := SphereMath.advance_dir(point, Vector3(1.0, 0.0, 0.0), -0.15)
	_check("the swept arc runs through the point it passed over", SphereMath.segment_distance(point, from_dir, to_dir) < ATOL)
	_check("the swept arc misses what is off to the side", SphereMath.segment_distance(Vector3(0.0, 0.0, 1.0), from_dir, to_dir) > 0.5)

	# A shot that jumped clean over an enemy still registers the hit.
	var enemies := _game_enemies()
	enemies.clear()
	var target := _spawn_test_enemy(Enemy.Kind.TANK, point)
	var health_before := target.health
	var jump := BULLET_SCENE.instantiate() as Bullet
	_game.get_node("Entities").add_child(jump)
	jump.setup(from_dir, SphereMath.tangent_hint(point), _game.planet_radius)
	jump.previous_dir = from_dir
	jump.surface_dir = to_dir
	_game_bullets().append(jump)
	_check(
		"a shot that skipped over an enemy still connects",
		SphereMath.segment_distance(target.surface_dir, from_dir, to_dir) * _game.planet_radius < _game.bullet_hit_distance
	)
	_game.call("_resolve_bullet_hits")
	_check("the swept hit lands", target.health < health_before or target.is_dying())
	_clear_enemies()


func _fixed_timestep() -> void:
	_check("the world moves in fixed slices", _game.fixed_step > 0.0 and _game.max_steps_per_frame >= 1)
	var enemies := _game_enemies()
	enemies.clear()
	var walker := _spawn_test_enemy(Enemy.Kind.GRUNT, _far_dir())
	walker.set_tier(80, false)
	var gap_before := walker.surface_dir.angle_to(_player.surface_dir)
	for i in range(30):
		_game.call("_simulate", _game.fixed_step)
	_check("one simulated second still walks the enemy in", walker.surface_dir.angle_to(_player.surface_dir) < gap_before)
	_clear_enemies()


# --- terrain ------------------------------------------------------------------

func _terrain_checks() -> void:
	var terrain := _game.get_node("Terrain") as Terrain
	_check("the planet has terrain", terrain != null)
	if terrain == null:
		return
	var rocks := terrain.rocks()
	_check("rocks were scattered across the planet", rocks.size() == terrain.rock_count)
	var all_placed := true
	for rock in rocks:
		if absf(rock.dir.length() - 1.0) > ATOL or rock.radius <= 0.0:
			all_placed = false
	_check("every rock sits on the surface with a real radius", all_placed)
	_check("the landing circle is kept clear", not terrain.overlaps(Vector3.UP, terrain.spawn_clearance))
	_relief_checks(terrain)
	_hull_checks(terrain)
	_arsenal_checks(terrain)
	_dash_checks()
	_navigation_checks(terrain)
	_spawn_checks(terrain)
	_check("the player starts outside every rock", not terrain.overlaps(Vector3.UP, _player.body_radius))

	if rocks.is_empty():
		return
	var rock: Terrain.Rock = rocks[0]
	var bearing := SphereMath.tangent_hint(rock.dir)

	# --- bullets ---------------------------------------------------------
	var outside := (rock.radius + 2.0) / _game.planet_radius
	var before := SphereMath.advance_dir(rock.dir, bearing, -outside)
	var after := SphereMath.advance_dir(rock.dir, bearing, outside)
	_check("a shot through a rock is blocked", terrain.blocks_arc(before, after))
	_check("a shot that skipped over a rock is still blocked", terrain.blocks_arc(before, after) and not terrain.overlaps(after))
	var wide_open := _open_dir(terrain, rocks)
	if wide_open != Vector3.ZERO:
		var open_next := SphereMath.advance_dir(wide_open, SphereMath.tangent_hint(wide_open), 0.05)
		_check("a shot out in the open is not blocked", not terrain.blocks_arc(wide_open, open_next))

	var shot := BULLET_SCENE.instantiate() as Bullet
	_game.get_node("Entities").add_child(shot)
	shot.setup(rock.dir, bearing, _game.planet_radius)
	shot.previous_dir = before
	shot.surface_dir = after
	_game.call("_block_on_terrain", shot)
	_check("the game kills a shot that hits a rock", not shot.alive)
	shot.queue_free()

	# --- movement --------------------------------------------------------
	var standing := SphereMath.advance_dir(rock.dir, bearing, (rock.radius + 1.5) / _game.planet_radius)
	_player.place(standing)
	var resolved := terrain.resolve_move(standing, rock.dir, _player.body_radius)
	_check("terrain pushes a body out of a rock", not terrain.overlaps(resolved, _player.body_radius))
	_check("pushing out slides instead of teleporting", resolved.angle_to(standing) < 0.5)
	_check("the body ends up on the rock's edge", resolved.angle_to(rock.dir) * _game.planet_radius >= rock.radius - ATOL)

	var enemies := _game_enemies()
	enemies.clear()
	var walker := _game.call("_spawn_enemy_of_kind", Enemy.Kind.GRUNT, standing) as Enemy
	_game.call("_place", walker, walker.surface_dir, rock.dir, walker.body_radius)
	_check("an enemy cannot walk into a rock", not terrain.overlaps(walker.surface_dir, walker.body_radius))
	_check("an enemy blocked by terrain stays on the near side", walker.surface_dir.angle_to(standing) < 0.5)
	_clear_enemies()

	# --- spawning --------------------------------------------------------
	var pickups := _game_pickups()
	pickups.clear()
	for i in range(6):
		_game.call("_spawn_pickup")
	var spawned_clear := true
	for pickup in pickups:
		if terrain.overlaps(pickup.surface_dir, 0.0):
			spawned_clear = false
	_check("pickups never spawn inside a rock", spawned_clear and pickups.size() == 6)
	for pickup in pickups:
		if is_instance_valid(pickup):
			pickup.queue_free()
	pickups.clear()
	_player.reset(Vector3.UP, _game.planet_radius)


## The height field itself: is there real relief, does the ship ride it, and is
## steep ground genuinely impassable?
func _relief_checks(terrain: Terrain) -> void:
	var highest := 0.0
	var lowest := 0.0
	var steepest := 0.0
	var steep_dir := Vector3.UP
	var high_dir := Vector3.UP
	for i in range(900):
		var dir := _sample_dir(i, 900)
		var height := terrain.height_at(dir)
		if height > highest:
			highest = height
			high_dir = dir
		lowest = minf(lowest, height)
		var slope := terrain.slope_at(dir)
		if slope > steepest:
			steepest = slope
			steep_dir = dir

	_check("the planet has real relief", highest > 2.0 and lowest < -0.3)
	_check("some of that relief is too steep to walk", steepest > terrain.max_walk_slope)
	_check("the spawned ground is gentle", terrain.walkable_at(Vector3.UP))

	# The ship physically rises over a hill.
	_player.place(high_dir)
	_check(
		"the ship rises over a hill",
		_player.global_position.length() > _game.planet_radius + 1.0
	)
	_check(
		"the ship rests on the highest ground under its hull",
		absf(
			_player.global_position.length()
			- (_game.planet_radius + terrain.resting_height(high_dir, _player.hull_footprint))
		) < ATOL
	)
	_player.reset(Vector3.UP, _game.planet_radius)

	# A steep face cannot be climbed, in either the "refuse" or "slide" flavour.
	var uphill := terrain.gradient_at(steep_dir)
	if uphill.length_squared() > 0.000001:
		uphill = uphill.normalized()
		var foot := SphereMath.advance_dir(steep_dir, uphill, -1.5 / _game.planet_radius)
		var solved := terrain.resolve_move(foot, steep_dir, _player.body_radius)
		var climbed := terrain.height_at(solved) - terrain.height_at(foot)
		_check(
			"steep ground cannot be climbed",
			climbed <= terrain.max_walk_slope * 1.5 + 0.05
		)
		_check("walking uphill on gentle ground is allowed", terrain.walkable_at(foot) or not terrain.too_steep_between(foot, solved))
		# A cliff stops a shot that tries to fly up it.
		var low_side := SphereMath.advance_dir(steep_dir, uphill, -1.0 / _game.planet_radius)
		var high_side := SphereMath.advance_dir(steep_dir, uphill, 1.0 / _game.planet_radius)
		_check("a cliff stops a shot", terrain.blocks_bullet_path(low_side, high_side))

	# The visible planet is the displaced mesh, not a plain sphere.
	var planet := _game.get_node_or_null("Planet") as MeshInstance3D
	_check("the planet mesh is generated relief", planet != null and planet.mesh is ArrayMesh)
	if planet != null and planet.mesh is ArrayMesh:
		var arrays: Array = planet.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var tallest := 0.0
		for i in range(0, verts.size(), 53):
			tallest = maxf(tallest, verts[i].length())
		_check("the relief mesh has geometry", verts.size() > 1000)
		_check("the mesh follows the height field", tallest > _game.planet_radius + 1.0)

	# The surface material is what makes the relief readable: it has to be the
	# relief-aware shader, and it has to have been told the base radius and the
	# height range it tints against.
	var surface_material := planet.material_override as ShaderMaterial
	_check("the surface uses the relief material", surface_material != null and surface_material.shader != null)
	if surface_material != null:
		var base: Variant = surface_material.get_shader_parameter("base_radius")
		var high: Variant = surface_material.get_shader_parameter("height_high")
		_check(
			"the surface material knows its height range",
			base != null and float(base) > 0.0 and high != null and float(high) > 1.0
		)

	# And the props wear the textured rock material rather than flat colour.
	if terrain.get_child_count() > 0:
		var rock_root := terrain.get_child(0)
		var rock_mesh := rock_root.get_child(0) as MeshInstance3D
		_check(
			"rocks wear their own textured material",
			rock_mesh != null
			and rock_mesh.material_override is ShaderMaterial
			and (rock_mesh.material_override as ShaderMaterial).shader != null
		)


## The hull, not the centre: on a mountainside the ground under the nose is higher
## than the ground under the middle, and a body placed by its centre has that nose
## buried in the rock. These checks are the anti-clipping guarantee - and they ask
## the same question the player would: does any part of the ship end up inside a
## hill?
func _hull_checks(terrain: Terrain) -> void:
	var footprint := _player.hull_footprint
	_check("the hull is wider than its centre", footprint > _player.body_radius)

	# Ground under the hull is never lower than the ground under its centre.
	var support_holds := true
	var steepest_walkable := 0.0
	var sloped_dir := Vector3.UP
	var summit := -1000.0
	var summit_dir := Vector3.UP
	for i in range(360):
		var dir := _sample_dir(i, 360)
		if terrain.support_height(dir, footprint) + 0.0001 < terrain.height_at(dir):
			support_holds = false
		var height := terrain.height_at(dir)
		if height > summit:
			summit = height
			summit_dir = dir
		var slope := terrain.slope_at(dir)
		if slope > steepest_walkable and slope <= terrain.max_walk_slope:
			steepest_walkable = slope
			sloped_dir = dir
	_check("the hull height never drops below the centre height", support_holds)

	# On a slope the footprint really does reach higher ground - otherwise this whole
	# mechanism would be measuring nothing.
	_check(
		"a hillside raises the hull above its centre",
		terrain.support_height(sloped_dir, footprint) > terrain.height_at(sloped_dir) + 0.05
	)

	# Park the ship on the steepest ground it is allowed to drive on, and probe with a
	# much denser ring than the terrain itself samples: nothing under the hull is above
	# the belly the ship rests on.
	_player.place(sloped_dir)
	_check(
		"no ground pokes through the parked hull",
		_belly_clearance(terrain, sloped_dir, footprint, 3, 24) >= 0.0
	)
	# ...and it is not levitating either: on the gentlest ground the gap stays tiny.
	_player.place(Vector3.UP)
	_check(
		"the hull does not hover on flat ground",
		terrain.resting_height(Vector3.UP, footprint) - terrain.height_at(Vector3.UP) < 0.3
	)

	# The hull tilts onto the hillside, which is what makes the ride look planted
	# rather than like a model skating over the ground.
	_player.place(sloped_dir)
	_check(
		"the ship tilts onto the slope it is parked on",
		_player.global_transform.basis.y.angle_to(sloped_dir) > 0.02
	)

	# Drive straight at the planet's highest point. Two things have to hold the whole
	# way in: the ship never gets its hull inside the ground, and it is stopped before
	# the summit instead of being carried up a face by its own clearance.
	_check("the planet has a summit to drive at", summit > 2.0)
	var bearing := SphereMath.tangent_hint(summit_dir)
	var start := SphereMath.advance_dir(summit_dir, bearing, 9.0 / _game.planet_radius)
	var pos := start
	var worst_clearance := 1000.0
	var travelled := 0.0
	for i in range(100):
		var towards := SphereMath.project_tangent(summit_dir - pos, pos)
		if towards.length_squared() < 0.000001:
			break
		var next := SphereMath.advance_dir(pos, towards.normalized(), 0.16 / _game.planet_radius)
		var resolved := terrain.resolve_move(pos, next, _player.body_radius, footprint)
		_player.place(resolved)
		# Probed every step on a ring that is denser than the hull's own sampling; the
		# tolerance is a hair under half the model's clearance, because two bearings
		# can still straddle a ridge.
		worst_clearance = minf(worst_clearance, _belly_clearance(terrain, resolved, footprint, 1, 16))
		travelled += pos.angle_to(resolved) * _game.planet_radius
		pos = resolved
	_check(
		"driving into a mountain never buries the hull",
		worst_clearance >= -0.05 and _belly_clearance(terrain, pos, footprint, 3, 24) >= -0.05
	)
	_check(
		"the ship is stopped at the mountain instead of climbing it",
		pos.angle_to(summit_dir) * _game.planet_radius > 0.5
	)
	_check("the ship still travels on the way there", travelled > 0.5)

	# The same clearance applies to everything else that stands on the terrain.
	var enemy := _spawn_test_enemy(Enemy.Kind.GRUNT, sloped_dir)
	enemy.terrain = terrain
	enemy.place(sloped_dir)
	_check(
		"enemies clear the ground under their whole body",
		_belly_clearance(terrain, sloped_dir, enemy.hull_radius(), 2, 12) >= 0.0
	)
	_clear_enemies()
	_player.reset(Vector3.UP, _game.planet_radius)


## How far the lowest part of a hull resting at [param dir] sits above the ground
## under it, measured on a denser ring than the terrain samples itself. Negative
## means ground is poking through the model.
func _belly_clearance(terrain: Terrain, dir: Vector3, footprint: float, rings: int, per_ring: int) -> float:
	var belly := terrain.resting_height(dir, footprint)
	var worst := 1000.0
	var reach := footprint / _game.planet_radius
	var lateral := SphereMath.tangent_hint(dir)
	var forward := dir.cross(lateral).normalized()
	for ring in rings:
		# Rings run from the rim inwards, so one ring still means the whole hull.
		var span := reach * (1.0 - 0.33 * float(ring))
		for i in range(per_ring):
			var phi := TAU * float(i) / float(per_ring)
			var bearing := lateral * cos(phi) + forward * sin(phi)
			worst = minf(worst, belly - terrain.height_at(SphereMath.advance_dir(dir, bearing, span)))
	return worst


## The arsenal: every weapon has to be a different answer to the terrain, and the
## ship has to be able to find, hold and swap them.
func _arsenal_checks(terrain: Terrain) -> void:
	var ids := Weapons.all()
	_check("the arsenal has four weapons", ids.size() == 4)
	var all_valid := true
	var titles := {}
	for id in ids:
		if not Weapons.is_valid(id):
			all_valid = false
		titles[Weapons.title(id)] = true
	_check("every weapon is real and named", all_valid and titles.size() == ids.size())

	# The terrain rules are the design, so they have to actually differ.
	_check("the pulse cannon is stopped by rocks", not Weapons.ignores_rocks(Weapons.Id.PULSE))
	_check("the railgun goes through rock", Weapons.ignores_rocks(Weapons.Id.RAILGUN))
	_check("the railgun is still stopped by a mountain", not Weapons.ignores_cliffs(Weapons.Id.RAILGUN))
	_check("the mortar ignores the relief entirely", Weapons.ignores_cliffs(Weapons.Id.MORTAR))
	_check("the mortar arcs its shells", Weapons.lob_of(Weapons.Id.MORTAR) > 0.5)
	_check("the mortar shells splash", Weapons.splash_of(Weapons.Id.MORTAR) > 1.0)
	_check(
		"the heavy weapons fire slower than the pulse",
		Weapons.rate_scale(Weapons.Id.RAILGUN) > Weapons.rate_scale(Weapons.Id.PULSE)
		and Weapons.rate_scale(Weapons.Id.MORTAR) > Weapons.rate_scale(Weapons.Id.PULSE)
	)

	# --- unlocking and swapping ---------------------------------------------
	_player.reset(Vector3.UP, _game.planet_radius)
	_check("the ship starts with one weapon", _player.unlocked_weapons.size() == 1)
	_check("cycling with one weapon changes nothing", _player.cycle_weapon() == Weapons.Id.PULSE)
	_check("a locked weapon cannot be equipped", not _player.equip_weapon(Weapons.Id.RAILGUN))
	_check("a weapon crate unlocks the next weapon", _player.unlock_weapon(Weapons.Id.RAILGUN))
	_check("the new weapon goes into the hand", _player.weapon == Weapons.Id.RAILGUN)
	_check("unlocking twice does nothing", not _player.unlock_weapon(Weapons.Id.RAILGUN))
	_check("cycling steps to the next weapon", _player.cycle_weapon() == Weapons.Id.PULSE)
	_check("cycling wraps back round", _player.cycle_weapon() == Weapons.Id.RAILGUN)
	_check("the fire interval follows the weapon", _player.shot_interval() > 0.0)

	# The HUD chip reports it, and a tap on the chip swaps it.
	_game.call("_refresh_hud")
	_check("the HUD offers the chip swap", _game.get("_hud").has_signal("weapon_cycled"))
	_check(
		"the weapon chip sits on screen",
		Rect2(Vector2.ZERO, Vector2(1280.0, 720.0)).encloses(Hud.WEAPON_CHIP_RECT)
	)
	var before_tap := _player.weapon
	_game.get("_hud").emit_signal("weapon_cycled")
	_check("tapping the weapon chip swaps weapons", _player.weapon != before_tap)

	# --- what each weapon actually fires ------------------------------------
	_player.unlock_weapon(Weapons.Id.MORTAR)
	# The railgun was found earlier, so this is the equip path, not the unlock one.
	_check("a found weapon can be put back in hand", _player.equip_weapon(Weapons.Id.RAILGUN))
	_clear_bullets()
	_game.call("_on_player_fired", SphereMath.tangent_hint(_player.surface_dir))
	var rail: Bullet = null
	for bullet in _game_bullets():
		if bullet is Bullet:
			rail = bullet
	_check("the railgun fires a piercing shot", rail != null and rail.pierce >= 3)
	if rail != null:
		_check("the railgun shot passes through rock", rail.ignores_rocks)
		_check("the railgun hits harder than one heart", rail.damage >= 2)

	_game_bullets().clear()
	_player.equip_weapon(Weapons.Id.MORTAR)
	_game.call("_on_player_fired", SphereMath.tangent_hint(_player.surface_dir))
	var shell: Bullet = null
	for bullet in _game_bullets():
		if bullet is Bullet:
			shell = bullet
	_check("the mortar fires a shell", shell != null)
	if shell != null:
		_check("the shell flies over the relief", shell.ignores_cliffs)
		_check("the shell explodes on contact", shell.splash > 1.0)

	# A shell that lands among enemies hurts all of them, not just one.
	_clear_enemies()
	var centre := SphereMath.advance_dir(Vector3.UP, SphereMath.tangent_hint(Vector3.UP), 3.0 / _game.planet_radius)
	var bearing := SphereMath.tangent_hint(centre)
	var first := _spawn_test_enemy(Enemy.Kind.TANK, centre)
	first.set_tier(80, false)
	var second := _spawn_test_enemy(
		Enemy.Kind.TANK, SphereMath.advance_dir(centre, bearing, 0.8 / _game.planet_radius)
	)
	second.set_tier(80, false)
	_game.call("_hurt_in_radius", centre, Weapons.splash_of(Weapons.Id.MORTAR), 2)
	_check("a shell damages the whole pack", first.health < first.max_health and second.health < second.max_health)
	_clear_enemies()

	# --- mines --------------------------------------------------------------
	_player.unlock_weapon(Weapons.Id.MINES)
	_game_bullets().clear()
	_game_mines().clear()
	_game.call("_on_player_fired", SphereMath.tangent_hint(_player.surface_dir))
	var mines := _game_mines()
	_check("the mines weapon drops a mine instead of a shot", mines.size() == 1 and _game_bullets().is_empty())
	var mine: Mine = null
	if not mines.is_empty():
		mine = mines[0]
	_check("a fresh mine is not armed yet", mine != null and not mine.armed)
	if mine != null:
		# Arm it, then walk a victim onto it.
		mine.step(Weapons.MINE_ARM_TIME + 0.01)
		_check("a mine arms after a moment", mine.armed)
		var target := _spawn_test_enemy(Enemy.Kind.TANK, mine.surface_dir)
		target.set_tier(80, false)
		_game.call("_step_mines", 0.016)
		_check("a mine goes off under a victim", _game_mines().is_empty() and target.health < target.max_health)
		_clear_enemies()

	# --- terrain collision, per weapon --------------------------------------
	var rocks := terrain.rocks()
	if not rocks.is_empty():
		var rock: Terrain.Rock = rocks[0]
		var across := SphereMath.tangent_hint(rock.dir)
		var outside := (rock.radius + 0.6) / _game.planet_radius
		var low := SphereMath.advance_dir(rock.dir, across, -outside)
		var high := SphereMath.advance_dir(rock.dir, across, outside)
		_check("the rock really is across the test arc", terrain.blocks_arc(low, high))
		var pulse_shot := BULLET_SCENE.instantiate() as Bullet
		_game.get_node("Entities").add_child(pulse_shot)
		pulse_shot.terrain = terrain
		pulse_shot.setup(low, across, _game.planet_radius)
		pulse_shot.previous_dir = low
		pulse_shot.surface_dir = high
		_game.call("_block_on_terrain", pulse_shot)
		_check("the pulse cannon is stopped by a rock", not pulse_shot.alive)

		var rail_shot := BULLET_SCENE.instantiate() as Bullet
		_game.get_node("Entities").add_child(rail_shot)
		rail_shot.terrain = terrain
		rail_shot.setup(low, across, _game.planet_radius)
		rail_shot.previous_dir = low
		rail_shot.surface_dir = high
		rail_shot.ignores_rocks = true
		_game.call("_block_on_terrain", rail_shot)
		# Only meaningful where the path is a rock and not also a cliff: the railgun
		# pierces rocks, not mountains.
		if not terrain.blocks_bullet_path(low, high):
			_check("the railgun sails through the same rock", rail_shot.alive)
		rail_shot.queue_free()
		pulse_shot.queue_free()

	# --- reset puts the arsenal back ---------------------------------------
	_player.reset(Vector3.UP, _game.planet_radius)
	_check(
		"a restart puts the pulse cannon back in hand",
		_player.weapon == Weapons.Id.PULSE and _player.unlocked_weapons.size() == 1
	)


## The front end: the Veloce splash, the title and the menu. It is the first thing
## anyone sees, and the one screen that can make the whole game look unfinished, so
## its pieces are checked rather than assumed.
func _frontend_checks() -> void:
	var frontend := _game.get_node_or_null("Frontend") as Frontend
	_check("the front end is part of the scene", frontend != null)
	if frontend == null:
		return
	_check("the game waits for the menu", _game.is_menu_open() and not _hud.visible)
	_check(
		"the menu art is imported",
		Frontend.VELOCE_TEXTURE != null
		and Frontend.TITLE_TEXTURE != null
		and Frontend.PANEL_TEXTURE != null
		and Frontend.BUTTON_GREEN_TEXTURE != null
		and Frontend.BUTTON_BLUE_TEXTURE != null
		and Frontend.ICON_PLAY_TEXTURE != null
	)
	_check("the menu draws over the HUD", frontend.layer > _hud.layer)
	# A phone is 2:1 or wider and the canvas grows with the aspect, so the menu has to
	# be centred rather than pinned to the left edge of a 1280-wide design.
	var stage := frontend.get("_stage") as Control
	_check(
		"the menu sits on a centred board",
		stage != null
		and stage.anchor_left == 0.5
		and stage.anchor_right == 0.5
		and stage.anchor_top == 0.5
		and stage.anchor_bottom == 0.5
	)
	_check(
		"the title only travels into the header, it never resizes",
		Frontend.LOGO_HEADER.size == Frontend.LOGO_SPLASH.size
	)
	var sticks := _game.get_node_or_null("TouchSticks") as Control
	_check("the sticks stay off the menu", sticks != null and not sticks.visible)
	_check("the intro is playing at boot", not frontend.is_menu_ready())
	_check(
		"the menu opens on the establishing shot",
		_camera_rig != null and _camera_rig.reveal_amount() > 0.9
	)
	frontend.skip_intro()
	_check("skipping the intro brings the menu up", frontend.is_menu_ready())
	var play := frontend.get("_play_button") as Button
	_check("the play button is live", play != null and not play.disabled)
	frontend.open_controls()
	_check("the controls panel opens", frontend.is_overlay_open())
	frontend.close_overlay()
	_check("the controls panel closes", not frontend.is_overlay_open())
	frontend.open_credits()
	_check("the credits panel opens", frontend.is_overlay_open())
	frontend.close_overlay()
	_check(
		"the menu sits inside the design resolution",
		Frontend.PANEL_RECT.end.y < Frontend.DESIGN_SIZE.y
		and Frontend.LOGO_HEADER.end.x <= Frontend.DESIGN_SIZE.x
	)
	var veil := frontend.get("_veil") as ColorRect
	_check("the menu leaves the sky on show behind it", veil != null and not veil.visible)
	frontend.press_play()
	_check("play hands the game over", not _game.is_menu_open() and _hud.visible)
	_check("the sticks come back with the run", sticks != null and sticks.visible)
	# The HUD's chips belong in the top-right corner of whatever screen it is on.
	var weapon_chip := _hud.get("_weapon_back") as ColorRect
	var boss_bar := _hud.get("_boss_back") as ColorRect
	_check(
		"the HUD corners follow the screen edges",
		weapon_chip != null
		and weapon_chip.anchor_left == 1.0
		and boss_bar != null
		and boss_bar.anchor_left == 0.5
	)


## The dash: a burst of speed with a window of invulnerability, and a cooldown that
## the HUD reads.
func _dash_checks() -> void:
	_player.reset(Vector3.UP, _game.planet_radius)
	_check("the dash starts ready", _player.can_dash())
	_check("starting a dash works", _player.start_dash())
	_check("a dash is in progress", _player.is_dashing())
	_check("a dash goes on cooldown", not _player.can_dash() and _player.dash_cooldown_left > 0.0)
	_check("a dash cannot be spammed", not _player.start_dash())

	# It actually carries the ship: well past a frame of running.
	var before := _player.surface_dir
	_player.call("_move", 0.05, Vector2.ZERO, Vector3.FORWARD, Vector3.RIGHT)
	var travelled := before.angle_to(_player.surface_dir) * _game.planet_radius
	_check("a dash moves the ship further than running", travelled > 0.6)

	# And it shrugs off a hit while it lasts, which is the point of the move.
	_player.health = _player.max_health
	_player.take_damage(1)
	_check("a dash is invulnerable", _player.health == _player.max_health)

	# The HUD chip is tappable, and the touch sticks must not eat that tap.
	_check(
		"the dash chip sits on screen",
		Rect2(Vector2.ZERO, Vector2(1280.0, 720.0)).encloses(Hud.DASH_CHIP_RECT)
	)
	_check(
		"the HUD buttons are reserved for the HUD",
		TouchSticks.is_reserved(Hud.DASH_CHIP_RECT.get_center())
		and TouchSticks.is_reserved(Hud.WEAPON_CHIP_RECT.get_center())
		and not TouchSticks.is_reserved(Vector2(640.0, 640.0))
	)
	_player.dash_cooldown_left = 0.0
	_player.dash_time_left = 0.0
	_game.get("_hud").emit_signal("dash_requested")
	_check("the HUD button starts a dash", _player.is_dashing())
	_player.dash_time_left = 0.0
	_player.dash_cooldown_left = 0.0
	_player.reset(Vector3.UP, _game.planet_radius)


## Enemies have to walk round a mountain, not into it.
func _navigation_checks(terrain: Terrain) -> void:
	var steepest := 0.0
	var steep_dir := Vector3.UP
	for i in range(240):
		var dir := _sample_dir(i, 240)
		var slope := terrain.slope_at(dir)
		if slope > steepest:
			steepest = slope
			steep_dir = dir
	_check("there is a mountain to walk round", steepest > terrain.max_walk_slope)
	var uphill := terrain.gradient_at(steep_dir)
	if uphill.length_squared() < 0.000001:
		return
	uphill = uphill.normalized()
	var foot := SphereMath.advance_dir(steep_dir, uphill, -1.2 / _game.planet_radius)
	_clear_enemies()
	var walker := _spawn_test_enemy(Enemy.Kind.GRUNT, foot)
	walker.terrain = terrain
	walker.place(foot)
	var start_height := terrain.height_at(foot)
	var start_dir := walker.surface_dir
	# Drive it straight at the mountain for a second: without steering it would be
	# pinned against the slope by the movement resolver.
	for i in range(10):
		walker.step(0.1, steep_dir)
	var travelled := start_dir.angle_to(walker.surface_dir) * _game.planet_radius
	var climbed := terrain.height_at(walker.surface_dir) - start_height
	_check("an enemy blocked by a mountain still moves", travelled > 0.25)
	_check("it goes round the mountain instead of up it", climbed < 1.5)
	_clear_enemies()


## Spawn validation: whatever free_dir() hands back has to be a place a body can
## actually stand, everywhere on the planet - not just mostly.
func _spawn_checks(terrain: Terrain) -> void:
	var checked := 0
	var bad_rock := 0
	var bad_slope := 0
	var bad_vector := 0
	for i in range(240):
		var wanted := _sample_dir(i, 240)
		var free := terrain.free_dir(wanted, 0.7)
		checked += 1
		if not _is_finite(free) or absf(free.length() - 1.0) > 0.01:
			bad_vector += 1
		if terrain.overlaps(free, 0.7):
			bad_rock += 1
		if not terrain.walkable_at(free):
			bad_slope += 1
	_check("spawn points are valid vectors", bad_vector == 0)
	_check("spawn points never land inside a rock", bad_rock == 0)
	_check("spawn points are always on walkable ground", bad_slope == 0)
	_check("every requested spawn was resolved", checked == 240)


## Deterministic points on the sphere (Fibonacci lattice) for sampling the relief.
func _sample_dir(index: int, count: int) -> Vector3:
	var y := 1.0 - 2.0 * (float(index) + 0.5) / float(count)
	var ring := sqrt(maxf(1.0 - y * y, 0.0))
	var phi := float(index) * 2.399963
	return Vector3(cos(phi) * ring, y, sin(phi) * ring).normalized()


# --- the boss -----------------------------------------------------------------

func _boss_fight() -> void:
	(_game.get("_enemy_bullets") as Array).clear()
	_clear_enemies()
	_game.set("_wave", 5)
	_game.set("_boss_wave", 0)
	_game.set("_boss", null)
	_game.call("_spawn_boss")
	var boss := _game.get("_boss") as Boss
	_check("wave 5 calls in a boss", boss != null)
	if boss == null:
		return
	_check("the boss pools health for its grade", boss.max_health >= _game.boss_base_health and boss.health == boss.max_health)
	_game.call("_refresh_hud")
	_check("the boss bar is on screen", (_hud.get("_boss_label") as Label).visible)

	# It cannot be walked past: the wave holds while it lives.
	var wave_before := int(_game.get("_wave"))
	_game.set("_kills", 9999)
	_game.call("_check_wave")
	_check("a live boss holds the wave open", int(_game.get("_wave")) == wave_before)

	boss.step(3.0, _player.surface_dir)
	var shots := boss.take_shots()
	_check("the boss fires burst attacks", shots.size() > 0)

	# Shots hurt it, and killing it pays out and frees the wave.
	_player.reset(_player.surface_dir, _game.planet_radius)
	var score_before := int(_game.get("_score"))
	var guard := 0
	while _game.get("_boss") != null and guard < 200:
		guard += 1
		var bullet := BULLET_SCENE.instantiate() as Bullet
		_game.get_node("Entities").add_child(bullet)
		bullet.setup(boss.surface_dir, SphereMath.tangent_hint(boss.surface_dir), _game.planet_radius)
		_game_bullets().append(bullet)
		_game.call("_resolve_bullet_hits")
	_check("player shots can kill the boss", _game.get("_boss") == null)
	_check("the boss pays out score", int(_game.get("_score")) > score_before)
	_check("the boss bar goes away", not (_hud.get("_boss_label") as Label).visible)
	_check("killing the boss frees the wave", int(_game.get("_wave")) > wave_before)
	_clear_enemies()
	_game.set("_kills", 0)
	_game.set("_wave", 1)
	_game.set("_boss_wave", 0)


func _focus_pause() -> void:
	_game.call("_notification", NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check("losing focus pauses the run", not bool(_game.get("_focused")))
	_game.call("_notification", NOTIFICATION_APPLICATION_FOCUS_IN)
	_check("coming back resumes the run", bool(_game.get("_focused")))


func _game_bullets() -> Array:
	return _game.get("_bullets")


func _game_enemies() -> Array:
	return _game.get("_enemies")


## Frees the shots that were fired into the shared list, so a stray one cannot hit
## something a later check is looking at.
func _clear_bullets() -> void:
	var bullets := _game_bullets()
	for bullet in bullets:
		if is_instance_valid(bullet):
			bullet.queue_free()
	bullets.clear()


func _game_mines() -> Array:
	return _game.get("_mines")


func _game_pickups() -> Array:
	return _game.get("_pickups")


func _far_dir() -> Vector3:
	return SphereMath.advance_dir(_player.surface_dir, SphereMath.tangent_hint(_player.surface_dir), 0.35)


func _all_in_pool(branches: Array[int]) -> bool:
	var pool := Upgrades.all_branches()
	for branch in branches:
		if not pool.has(branch):
			return false
	return true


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
