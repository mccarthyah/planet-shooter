# Terra Boom

A twin-stick shooter played on the surface of a tiny planet, built with **Godot 4.8**
(GL Compatibility renderer, so it also exports to the web). A Veloce Digital game.

The game opens on the Veloce Digital logo, cross-fades into the **TERRA BOOM** title, and the
title then slides — straight up, at the same size, never scaling — into the menu's header while the
panel and its three buttons fade in
underneath it — the veil lifting onto the live planet, which has been sitting there behind the
intro the whole time. The veil is never fully opaque while the logos are up: the starfield and the
planet's horizon stay visible behind them, faded, so the splash is set in the game's own sky rather
than on a black card.

The camera has two poses. For the menu it sits in an establishing shot (`ChaseCamera.set_reveal`):
swung back behind the ship and pitched 46° off the nadir, so the planet's limb and the starfield
above it fill the top third of the frame while the ship sits on the horizon, drifting slowly around
the planet. PLAY swings it back down onto the ship over about a second. Any key or tap skips straight to the menu, and PLAY (or Enter) hands the
world over.

You always see your ship in the middle of the screen: the camera hovers above the surface and
looks straight down, while the planet rotates underneath you. Run around the sphere with the
left stick, aim with the right stick and the guns fire automatically. No terrain yet — just a
clean sphere and a swarm of spiky drones that get nastier every wave.

```
                 .  *   .        *        .
            *          ,---.          *
                    .-'     '-.
        *         /     you     \           .
                 |      (o)      |     *          .
            *     \             /        *
                   '-._______.-'
        .    *          *    .        *
```

---

## The menu

The front end is `scripts/frontend.gd`, drawn entirely in code like the HUD, over two logos and a
handful of pieces lifted out of the Veloce Digital UI sheet into `assets/ui/` (~170 KB, quantised
so the web build stays small):

| Piece | Used for |
| --- | --- |
| `veloce_digital.png` | the opening splash, and the header of the credits card |
| `terra_boom.png` | the title card, which morphs into the menu header |
| `panel.png` | the menu panel and the info cards, as a nine-patch |
| `button_green.png` / `button_blue.png` | the PLAY button, and CONTROLS / CREDITS / BACK |
| `icon_play.png`, `icon_info.png`, `icon_trophy.png` | the icons inside those buttons |

Everything else in the game is still procedural — the planet, the rocks, the ships and the HUD use
no imported art — so this is the only image data in the build.

The whole menu — splash logos, title, panel and buttons — is laid out on a 1280×720 board that is
centred in the viewport, not pinned to the top-left of the design space. That matters on a phone:
the project stretches with `expand`, so a 2:1 screen has a 1560-wide canvas, and anything anchored
to the left edge slides off-centre. The HUD gets the same treatment from the other side — its weapon
and dash chips are anchored to the right edge, the boss bar to the centre, and the rectangles they
reserve for the touch sticks are recomputed when the window resizes.

CONTROLS and CREDITS open a card over the menu (tap outside it, or press Escape, to close). The
menu is the only thing that runs before PLAY: the world is built and visible, but nothing
simulates and nothing spawns until the run is handed over (`Game.begin_run()`), which is also what
the self-test calls.

## Play it

**In a browser:** <https://mccarthyah.github.io/planet-shooter/> (rebuilt and published by CI on
every push).

**In the editor:** open the project folder in **Godot 4.8** (`project.godot`) and press **F5**.

| Action | Gamepad | Keyboard / mouse | Touch screen |
| --- | --- | --- | --- |
| Run | Left stick | `WASD` | Left thumb (anywhere on the left half) |
| Aim (fires automatically while aiming) | Right stick | Arrow keys | Right thumb (anywhere on the right half) |
| Aim + fire | — | Point with the mouse, hold **left button** | — |
| Dash (short burst, briefly invulnerable) | **B** or **X** | `Space` or `Shift` | Tap the dash chip, top right |
| Swap weapon | **Y** or d-pad up | `Q` / `E` / `Tab` | Tap the weapon chip, top right |
| Restart after game over | **Start** or **A** | `R` or `Enter` | Tap the screen |

On a touch screen the two rings appear in the bottom corners as a hint; the moment you put a
thumb down, that thumb's ring jumps to the touch point and follows it, so you never have to hit
a fixed pad. The sticks are read in `scripts/touch_sticks.gd` and merged with the keyboard /
gamepad actions by `TwinStickInput`, which means all three input methods stay live at once.

Enemies spawn just beyond the horizon and come for you. Each hit squashes them and twelve kills
starts the next wave; touching an enemy costs one of your five hearts.

## The dash

`Space` / `Shift`, gamepad **B** or **X**, or the dash chip in the top-right corner: the ship
bursts about 3.2 units in the direction it is already heading (`dash_distance` over
`dash_duration` 0.18 s - roughly twice its running speed), and is untouchable for
`dash_invulnerability` (0.32 s). Then `dash_cooldown` (2.4 s) has to tick down, and the chip shows
how long is left. The dash still respects the terrain: it is resolved by the same
`Terrain.resolve_move()` as running, so dashing at a mountain stops you against it instead of
through it. It is the answer to being boxed in by a swarm - and to an enemy ring closing on a
narrow ridge.

## The arsenal

You start with the pulse cannon. Weapon crates hand out the rest, one at a time, and the chip in
the top-right corner (or `Q`/`E`) swaps between everything the run has found. Each weapon is a
different answer to the terrain, which is the point of having them:

| Weapon | Fire | Terrain | Why you press it |
| --- | --- | --- | --- |
| **Pulse cannon** | rapid, 1 damage | stopped by rocks **and** cliffs | the baseline: cover works against you too |
| **Railgun** | slow, 2 damage, pierces 3 enemies | goes **through rock outcrops**, still stopped by a mountain | deletes whatever is hiding behind a rock |
| **Mortar** | slow, 2 damage, splashes 3.2 units | **ignores the relief** and arcs a shell over it | hits what is on the far side of a mountain |
| **Mines** | places a trap instead of shooting | sits on the surface, triggers on proximity | area denial in the gaps between mountains |

Mines arm in 0.35 s so they cannot go off in your face, feel for a victim within 2.4 units, blast
everything within 3.2 units for two hearts, and give up after 14 s; six can wait at once. The
weapon crates are a `WEAPON` pickup, and they route to the next weapon you have not found yet.

Bullets carry the weapon's stats and terrain rules (`ignores_rocks` / `ignores_cliffs`), so a shot
is resolved against the terrain by the same `_block_on_terrain()` test as before - it just asks the
weapon first. Mortar shells lift into a shallow arc (`Bullet.lob`) so you can see them sail over the
hills. The orbiting drones always fire the pulse cannon, whatever the ship is carrying.

## Enemies

Six archetypes, each of which asks a different question. They unlock over the waves, so wave 1 is
a straight grunt fight and wave 6 is a proper mixed bag:

| Archetype | Unlocks | What it does | What you do about it |
| --- | --- | --- | --- |
| **Grunt** (red) | wave 1 | Walks straight at you | Back off and shoot |
| **Swarm** (yellow) | wave 2 | Small, quick, cheap; arrives three at a time | Clear the pack before it surrounds you |
| **Charger** (orange) | wave 3 | Winds up in place, then dashes at you | Sidestep the dash, punish the recovery |
| **Sniper** (cyan) | wave 4 | Keeps 11 units away and fires single shots | Close the distance, or fight on the move |
| **Tank** (steel) | wave 5 | Slow, armoured, bites for two hearts | Kite it while you kill the rest |
| **Orbiter** (violet) | wave 5 | Strafes a ring around you and fires | Keep moving so the ring can't settle |

Enemies also steer apart from each other, so a pack spreads into a ring around you instead of
collapsing into a single dot, and elites (the purple variant) can appear in any archetype.

## Terrain

The planet is a **height field**, not a billiard ball. Rolling hills, three mountains and two
valleys are summed out of smooth Gaussian bumps, and the rendered planet is rebuilt from that
same field — so the hills you see are exactly the hills everything collides with.

* **You ride the relief — with the whole hull.** Bodies do not sit at `radius + height_at(dir)`
  (the height under a single point); they sit on `radius + resting_height(dir, footprint)`, the
  highest ground anywhere under them, plus a little clearance. A hull is not a point: on a
  mountainside its uphill wing and its nose are inside the slope long before its centre is, which
  is what makes a model clip into terrain. Sampling the ground under the whole footprint — a ring
  of bearings, two rings for the inner ground, spaced by `hull_sample_spacing` — means nothing is
  ever buried: the ship is lifted onto the shoulders of the hill it is crossing. The hull also
  tilts onto the slope (`tilt_amount`, capped by `max_tilt_degrees` and smoothed by `tilt_speed`),
  so it lies along the hillside instead of cutting into it. Drive up a hill and the ship climbs
  it; drop into a valley and the camera follows it down.
* **Steep ground is impassable — measured on the hull, not the centre.** A step that would climb
  more than `max_walk_slope` (0.7, about 35°) is refused, and the body slides along the contour
  instead of sticking to the face, so a mountain flank is a wall you skirt. The climb is measured
  between the hull's resting heights, which is why the ship stops at the *foot* of a mountain with
  its nose just touching the slope rather than half a metre inside it. Mountain summits are
  unreachable, which is exactly what makes them read as terrain.
* **Bullets skim the ground and cliffs stop them.** Shots follow the relief too, so gentle hills
  never eat them, but a face steeper than `bullet_cliff_slope` stops a shot dead. High ground is
  real cover, for both sides.
* **Enemies walk round mountains, not into them.** Direct pursuit is not pathfinding, so a grunt
  that wants to go through a mountain would spend the wave pressed against it. When the ground a
  step ahead is too steep, `Enemy._steer_around_terrain()` turns the heading along the contour, on
  the side the player is on, and holds that side for `avoid_hold` (0.9 s) before planning again.
  The expensive footprint test only runs near a hillside - open ground is answered by one slope
  sample - which keeps dozens of bodies affordable.
* **Rocks are props on top of it.** Nine outcrops stand on the terrain (only where the ground is
  gentle enough to stand next to), each with a glowing crystal tip, and they still block bodies
  and bullets exactly as before.

### Surface materials

The planet is textured entirely in shaders — no imported images, so the web export stays tiny:

* **Biomes by altitude.** Basins and lowland, mossy plains, high plateaus and snow on the flat
  tops are blended from the relief height, which the shader reads straight off each vertex
  (`length(VERTEX) - base_radius`).
* **Bare rock on slopes.** The shader compares each vertex's normal with its radial direction, so
  a mountainside that is too steep to climb also *looks* like rock instead of moss, and gets
  rougher where it is steeper.
* **Three octaves of procedural grain.** Nested sine noise in the direction on the sphere (so
  there are no UV seams and nothing pinches at the poles) mottles the ground at landmass, medium
  and speckle scales, with the finest layer fading out as the camera pulls back so hills do not
  shimmer.
* **Glowing vein networks** in the lowlands, pulsing slowly, plus the lat/long grid kept as a
  light dusting so you can still read your own movement.
* **Rocks get their own material** — strata bands, darker crevices, a lighter tip and an energy
  seam, with a random seed per prop so no two are the same. It is `preload`ed rather than loaded
  by path, so the exporter always packs it.

The layout is generated from a fixed seed, so it is the same planet every run. A gentle circle is
always kept around your landing spot, and nothing spawns on impassable ground — enemies, pickups,
experience orbs and bosses are all nudged onto walkable ground before they appear.

## Bosses

Every fifth wave a boss drops in: a big armoured body with its own health bar across the top of
the screen, and the wave will not roll on until it is dead. It cycles three attacks — a 12-shot
radial burst, a spiral stream that sweeps the planet as it turns, and a telegraphed charge that
hits for two hearts — and every boss after the first brings more health. Killing it pays a wave
bonus, and it scatters a ring of experience.

## Experience, levels and upgrade trees

Every kill drops an experience orb (elites drop three). Orbs are collected by running over them,
and each level-up **freezes the world** and deals three cards drawn from the five trees. The
player spends that level on exactly one tree, so specialising is a real choice:

| Tree | Every level | Unique perk at level 5 | Unique perk at level 10 |
| --- | --- | --- | --- |
| **GUNS** (orange) | +12% fire rate | **SPREAD SHOT** — shots fan out three ways | **PIERCING ROUNDS** — shots fly through one enemy |
| **ENGINE** (cyan) | +7% run speed and turn rate | **SLIPSTREAM** — fire 25% faster while you run | **IMPACT PULSE** — taking a hit shoves nearby enemies away |
| **HULL** (green) | +1 maximum heart | **REGENERATOR** — regain a heart every 6 s | **BULWARK** — every wave starts with a shield charge |
| **ORBIT** (violet) | +1 orbiting drone (up to four) that fires on its own | **TWIN SHOT** — drones fire two shots at once | **ORBITAL LANCE** — drone shots pierce one enemy |
| **LUCK** (gold) | −8% wait between pickups, +1 XP per orb every third level | **MAGNETIZE** — experience orbs drift towards you | **GILDED** — experience orbs are worth double |

Pick a card with `1` / `2` / `3`, the arrow keys and `Enter`, the gamepad d-pad and `A`, the
mouse, or by tapping it. The three cards are always three different trees, shuffled fresh each
level-up, so the same pick is rarely offered twice in a row. The HUD shows your level, the experience bar towards the next level and
the settled level of each tree. A milestone card says so in yellow, so you can see when a pick is
about to unlock a tree's unique bonus. Levels cost more experience each time (`4 + 2` per level
already earned), and the whole progression resets with the run.

## Power-ups and difficulty

Every 7-12 seconds a pickup pops out of the planet a short run away and floats there for ~18
seconds. Run over it to grab it:

| Pickup | Look | Effect |
| --- | --- | --- |
| Health | green orb | one heart back — at full health it is worth bonus score instead |
| Rapid fire | amber orb | the gun fires about 2.4x faster for 6 seconds (stacks up to 18s) |
| Shield | blue orb | absorbs the next hit completely, up to two charges; a bubble wraps the player while it is up |
| Magnet | violet orb | sucks up **every experience orb on the planet** at once, however far away |
| Nova | orange orb | hurts every enemy on the planet for two and shoves them away from you |
| Stasis | teal orb | every enemy moves at 40% speed for six seconds |
| Satellite | lime orb | lends you a fifth orbiting drone for 15 seconds, on top of the ORBIT tree |
| Weapon | pale blue orb | hands you the next weapon you have not found yet (see the arsenal above) |

The HUD shows the rapid-fire, stasis and drone timers plus the shield charges under the health
bar, and the centre message tells you what you just picked up. When you are already hurting, the
spawner leans towards health pickups (45%), otherwise the seven kinds are spread out with a bit
of extra weight on shields and rapid fire. Pickups also come round quicker with every LUCK level.

Meanwhile the waves ramp up in three ways:

* **Speed** — every enemy walks 6% faster per wave (already there before the pickups).
* **Toughness** — one extra hit point every 3 waves, up to +4, so late-run grunts take
  five hits instead of three.
* **Elites** — from wave 2 on, a growing share of spawns (6% per wave, capped at 45%) are
  purple elites: 32% bigger, one extra hit point, bite for two hearts instead of one and
  are a little slower, so they are shootable. An elite is worth three normal kills.
* **Archetypes** — swarm from wave 2, chargers from 3, snipers from 4, tanks and orbiters
  from 5, and a boss every fifth wave.

---

## How it works

Everything is geometry on a unit sphere — there is no physics body and no terrain. Each
actor stores a **surface direction** (a unit vector from the planet centre through the
actor); a world position is simply `surface_dir * planet_radius`. That makes the whole game
cheap, deterministic, and impossible to fall off.

| Piece | What it does |
| --- | --- |
| `scripts/sphere_math.gd` | The maths: tangent projection, exact great-circle steps, swept-arc distance, parallel transport, building the up/forward basis, random bearings. |
| `scripts/frontend.gd` | The splash, the title's move and the menu: Veloce logo → TERRA BOOM → menu, with PLAY / CONTROLS / CREDITS, all built in code over the art in `assets/ui/`. |
| `scripts/touch_sticks.gd` | The twin-stick widget. It is the last node in the scene, so it sees every touch first; `reserved_rects` (published by the HUD) is what stops it swallowing a thumb that lands on the weapon or dash chip. |
| `scripts/weapons.gd` | The arsenal as data: name, rate, damage, pierce, splash, arc height and the two terrain flags, plus the mine timing constants and the unlock/cycle rules. |
| `scripts/mine.gd` | The proximity mine: placed on the surface, arms after a moment, blinks faster as it waits, and hurts everything within its blast. |
| `scripts/terrain.gd` | The relief and the props: `height_at()` / `slope_at()` from a sum of Gaussians, the displaced planet mesh, the seeded rock layout, and the collision queries — `support_height()` / `resting_height()` (the ground under a whole hull, not a point), `resolve_move()` (push out of rocks, refuse or slide on steep ground, judged on the hull), `blocks_arc()` and `blocks_bullet_path()` for shots, `free_dir()` for spawns. |
| `scripts/enemy.gd` | The six archetypes: pursuit, pack behaviour, the charger's windup/dash state machine, and the ranged enemies' hold-at-range-and-strafe behaviours. |
| `scripts/boss.gd` | The wave boss: hover, radial burst, spiral stream and the charge attack, plus the health the HUD draws. |
| `scripts/player.gd` | Movement (input is interpreted in camera space, then projected onto the tangent plane), facing, auto-fire, health + invulnerability, power-ups, experience and the upgrade-tree effects. |
| `scripts/chase_camera.gd` | Hovers `distance` above the player along the surface normal and looks down, so the player is always centred. The "up" vector is parallel transported as you travel, which is what stops the view from flipping or spinning when you cross the poles. |
| `scripts/bullet.gd` | Shots fly along great circles (not straight lines), so they visibly arc over the curvature and can still hit something around the horizon. |
| `scripts/pickup.gd` | Collectibles that float above the surface and bob: health, rapid fire, shield, experience, magnet, nova, stasis and satellite. Kinds are one enum value plus a colour, a label and one line in `Game._apply_pickup()`. |
| `scripts/satellite.gd` | An orbiting gun on a great circle above the surface: it circles the player, spins for show and hands `Game` the heading of the enemy it should shoot. |
| `scripts/upgrades.gd` | The five upgrade trees as pure data: colours, per-level bonuses, the milestone perk names/texts and the card dictionaries the HUD renders. |
| `scripts/hud.gd` | Score / wave / health bar / boss bar / power-ups / messages, all built in code, plus the level-up screen: three cards with keyboard / gamepad / mouse / tap input and hit-testing by card rectangle. |
| `scripts/game.gd` | The director: frame order, spawning, waves, hit resolution, score, restart. |
| `scripts/twin_stick_input.gd` | Reads the sticks and (re)creates the input actions at runtime, so the game still works even if the input map is missing. |
| `scripts/touch_sticks.gd` | The on-screen twin sticks for phones/tablets: raw touch events in, two screen-space vectors out (plus tap-to-restart). |
| `shaders/planet.gdshader` | The surface material: biome ramp by altitude, bare rock by slope, three noise octaves, glowing lowland veins and the la/lo grid, all computed from the direction on the sphere. |
| `shaders/rock.gdshader` | The rock material: strata, grain, darker crevices, lighter tip and an energy seam, seeded per prop. |
| `shaders/starfield.gdshader` | Procedural stars — no sky texture needed. |

Frame order lives in `Game._simulate`: camera → player → drones → enemies and boss → bullets →
pickups → hits. Every actor is moved and then resolved against the terrain (`Game._place`): pushed
out of any rock it walked into, and stopped or slid along the hillside when the climb is too steep.
Every shot is tested against the rocks and the cliffs as it flies, and every actor's transform is
lifted onto the highest ground under its whole footprint (`Terrain.resting_height`), so no part of
a model can end up inside the relief. The camera must be updated first, because the sticks are camera-relative.

`_process` never simulates directly. It accumulates real time and runs whole `fixed_step` slices
(60 a second, at most four per frame), so the game behaves the same on a 144 Hz desktop and on a
phone that is dropping frames — and a long frame cannot skip a collision test. Bullets test the
arc they swept since the previous slice (`SphereMath.segment_distance`), not the point they
landed on, so no shot can tunnel past an enemy. Tabbing away pauses the run, and coming back
resumes it.

### Tuning

All of these are exported, so you can change them in the Inspector or in code:

* `Game` — planet radius, spawn arc, spawn interval, waves, hit radii, score, the difficulty
  ramp (`waves_per_health_bonus`, `max_enemy_health_bonus`, `elite_chance_per_wave`) and the
  pickup cadence (`pickup_first_delay`, `pickup_interval_*`, `max_pickups`, `pickup_collect_distance`).
* In `scenes/terrain.tscn` / `scripts/terrain.gd`: the relief (`hill_count`, `mountain_count`,
  `valley_count` and their heights/widths), passability (`max_walk_slope`, `bullet_cliff_slope`),
  the props (`rock_count`, `rock_radius_min/max`, `rock_gap`), hull clearance
  (`hull_sample_spacing`, `hull_max_samples`, `hull_clearance`), `spawn_clearance`, `layout_seed`
  and the mesh resolution (`mesh_columns`, `mesh_rows`). `free_dir()` is the spawn validator: it
  pushes a candidate out of rocks, then walks it downhill until the ground is gentle, and finally
  spirals outwards as a last resort - the self-test checks 240 of them. `Enemy.avoid_hold` is how
  long a body keeps walking around a mountain before re-planning. Change the seed for a different planet;
  raise `max_walk_slope` above the mountains' slope to make everything walkable.
* `Weapons` — `SPECS` in `scripts/weapons.gd` is the whole arsenal: one row per weapon (rate,
  damage, pierce, splash, lob, speed, lifetime, `rocks` / `cliffs`), plus `MINE_*` for the traps.
* `Player` — speed, turn speed, fire rate, health, invulnerability, rapid-fire strength and
  duration, shield charges, regeneration interval, slipstream bonus, and how big the ship is on
  the ground (`body_radius` for pushing out of rocks, `hull_footprint` for terrain clearance) plus
  how much it tilts onto a slope (`tilt_amount`, `max_tilt_degrees`, `tilt_speed`) and the dash
  (`dash_distance`, `dash_duration`, `dash_cooldown`, `dash_invulnerability`).
* `Game` — experience per kill, the spread angle, and the impact-pulse radius and distance.
* `Enemy` — speed, health, contact damage, elite size and elite speed penalty.
* `ChaseCamera` — height and smoothing.
* `Bullet` — speed, lifetime, ride height.

The planet radius is the single source of truth: `Game._configure_world()` resizes the planet
mesh from it, and every actor is told the radius when it spawns.

---

## Exporting the web build

The web export needs the Godot 4.8 **single-threaded** web export template
(`web_nothreads_release.zip`, i.e. the `godot_4.8_web_export_nothreads_release.zip` archive).
Single-threaded is the friendly one: no `SharedArrayBuffer`, so no COOP/COEP headers.

```bash
# once: install the template (pass the zip you downloaded)
tools/install_web_template.sh ~/Downloads/godot_4.8_web_export_nothreads_release.zip

# build into build/web/
tools/export_web.sh

# play it at http://localhost:8060
tools/serve_web.sh
```

`tools/install_web_template.sh` accepts either the web template zip itself or the full
`Godot_v4.8-stable_export_templates` archive, and it puts the file in the right place for
Linux, macOS and Windows. `GODOT=/path/to/godot` overrides the editor binary.

The export preset (`Web`) is already configured in `export_presets.cfg`, with scripts
exported as plain text (no encryption) so the build keeps working without extra keys.

---

## The web page around the game

The exported `index.html` keeps Godot's stock shell; two small files are pulled in
through the preset's `html/head_include` (`web/*.css` and `web/*.js` reach the export through
`include_filter`):

| File | What it does |
| --- | --- |
| `web/game.css` | The page never scrolls, rubber-bands, zooms or selects text: `overflow: hidden`, `overscroll-behavior: none`, `touch-action: none`, no callout / tap highlight / text selection. It only touches the page, never the canvas layout. |
| `web/game.js` | Cancels the leftover gestures (long-press menu, double-tap zoom, drag-to-save), keeps the canvas focused so the keyboard keeps working after any click, and checks `build.json` on load, on `pageshow` and whenever the tab becomes visible again. If a newer build has been published it reloads once into `<page>?b=<build>`. |

**No stale builds.** GitHub Pages caches assets for a while, and a cached `index.pck` is the
classic "the site still runs last week's code" trap. Every build therefore gets a unique pack
name: `tools/stamp_web_build.py` renames `index.pck` to `index.<build>.pck`, points
`GODOT_CONFIG.mainPack` at the new name, keeps `fileSizes` in sync (so the loading bar still
knows the size) and writes `build.json` with the build id. The CSS/JS are requested with
`?v=<build>`, and `web/game.js` reloads into a fresh URL when `build.json` reports a different
build than the one it was stamped with — with a `sessionStorage` guard so it can never loop.

---

## Where to go next

* Terrain: the actors only care about `surface_dir`, so bumps, ridges or biomes can be added
  by keeping a height function `h(surface_dir)` and placing things at
  `surface_dir * (radius + h)`. Nothing else has to change.
* More enemies: several `Enemy` scenes with different `speed`/`health`, plus spawning patterns
  (rings, arcs, waves from one bearing).
* Feel: screen shake on hit, muzzle flash, hit sparks, a death "pop" particle.
* More trees: one `Upgrades.Branch` value plus the match arms in `Upgrades` and `Player.grant_upgrade()`.
  The level-up deals `Upgrades.CHOICES_PER_LEVEL` of them, so a sixth tree needs no HUD change.
* More pickups: an enum value in `scripts/pickup.gd` (colour + label) and one arm in
  `Game._apply_pickup()`.
  The choice screen, the HUD line and the self-test pick it up automatically.
* Deeper trees: `MILESTONE_EVERY` and `MILESTONE_COUNT` in `scripts/upgrades.gd` control when the
  unique perks land, so a 3-perk tree is a two-line change.
* Weapon types: the piercing/spread plumbing is in `Game._spawn_bullet()` and the hit loop.

## Continuous integration

`.github/workflows/web-build.yml` builds and publishes the web export on every push to
`main` or this feature branch:

* downloads Godot 4.8 and the single-threaded web export template on the runner (both cached),
* runs `tests/headless_smoke.tscn`, a headless gameplay self-test that drives the real game for
  five seconds of fixed-step simulation and asserts the boring-but-important invariants
  (the player runs and stays planted on the sphere, the camera keeps it centred, aiming fires,
  enemies spawn, bullets connect, damage and invulnerability behave, the touch sticks feed the
  same movement/aim vectors, pickups heal/absorb/collect, enemy tiers scale with the wave,
  experience levels the player up and the upgrade trees — including the five-level milestones —
  do what the cards promise). Run it locally with
  `godot --headless --path . --fixed-fps 60 res://tests/headless_smoke.tscn`,
* stamps every asset with the commit sha (cache-busting, see above),
* exports the `Web` preset and publishes it to GitHub Pages.

If the self-test fails, the tail of its log is also posted as a commit comment, and the export /
deploy steps are skipped so a broken build never replaces the live site.

## Status

Built and tested with Godot 4.8 (`4.8.stable.official.6b1d9928d`). CI runs the headless
self-test (14 checks, including the touch-stick layer) on every push and only deploys when it
passes, so the published build is always one that booted and played for five simulated seconds.

The touch sticks are driven by `InputEventScreenTouch`/`InputEventScreenDrag`, which is what the
web platform emits for real fingers; the self-test covers the merge logic but not a physical
screen, so please shout if the ring size or the thumb split ever feels off on a specific phone —
`RING_FRACTION`, `HOME_FRACTION` and the two deadzones in `scripts/touch_sticks.gd` are the knobs.
