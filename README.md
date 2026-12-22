# Planet Shooter

A twin-stick shooter played on the surface of a tiny planet, built with **Godot 4.8**
(GL Compatibility renderer, so it also exports to the web).

You always see your character in the middle of the screen: the camera hovers above the
surface and looks straight down, while the planet rotates underneath you. Run around the
sphere with the left stick, aim with the right stick and the gun fires automatically.
No terrain yet — just a clean sphere and a swarm of blobs.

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

## Play it

**In a browser:** <https://mccarthyah.github.io/planet-shooter/> (rebuilt and published by CI on
every push).

**In the editor:** open the project folder in **Godot 4.8** (`project.godot`) and press **F5**.

| Action | Gamepad | Keyboard / mouse | Touch screen |
| --- | --- | --- | --- |
| Run | Left stick | `WASD` | Left thumb (anywhere on the left half) |
| Aim (fires automatically while aiming) | Right stick | Arrow keys | Right thumb (anywhere on the right half) |
| Aim + fire | — | Point with the mouse, hold **left button** | — |
| Restart after game over | **Start** or **A** | `R` or `Enter` | Tap the screen |

On a touch screen the two rings appear in the bottom corners as a hint; the moment you put a
thumb down, that thumb's ring jumps to the touch point and follows it, so you never have to hit
a fixed pad. The sticks are read in `scripts/touch_sticks.gd` and merged with the keyboard /
gamepad actions by `TwinStickInput`, which means all three input methods stay live at once.

Enemies spawn just beyond the horizon and walk towards you. Each hit squashes them, three
hits kill one, ten kills starts the next wave; waves spawn faster and slightly faster
enemies. Touching an enemy costs one of your five hearts.

---

## How it works

Everything is geometry on a unit sphere — there is no physics body and no terrain. Each
actor stores a **surface direction** (a unit vector from the planet centre through the
actor); a world position is simply `surface_dir * planet_radius`. That makes the whole game
cheap, deterministic, and impossible to fall off.

| Piece | What it does |
| --- | --- |
| `scripts/sphere_math.gd` | The maths: tangent projection, exact great-circle steps, parallel transport, building the up/forward basis, random bearings. |
| `scripts/player.gd` | Movement (input is interpreted in camera space, then projected onto the tangent plane), facing, auto-fire, health + invulnerability. |
| `scripts/chase_camera.gd` | Hovers `distance` above the player along the surface normal and looks down, so the player is always centred. The "up" vector is parallel transported as you travel, which is what stops the view from flipping or spinning when you cross the poles. |
| `scripts/bullet.gd` | Shots fly along great circles (not straight lines), so they visibly arc over the curvature and can still hit something around the horizon. |
| `scripts/enemy.gd` | Walks the great circle towards the player, squashes when hit, shrinks away when killed. |
| `scripts/game.gd` | The director: frame order, spawning, waves, hit resolution, score, restart. |
| `scripts/hud.gd` | Score / wave / health bar / messages, built in code so no assets need importing. |
| `scripts/twin_stick_input.gd` | Reads the sticks and (re)creates the input actions at runtime, so the game still works even if the input map is missing. |
| `scripts/touch_sticks.gd` | The on-screen twin sticks for phones/tablets: raw touch events in, two screen-space vectors out (plus tap-to-restart). |
| `shaders/planet.gdshader` | The la/lo grid that makes movement readable (a plain sphere looks static while you run). |
| `shaders/starfield.gdshader` | Procedural stars — no sky texture needed. |

Frame order lives in `Game._process`: camera → player → enemies → bullets → hits. The camera
must be updated first, because the sticks are camera-relative.

### Tuning

All of these are exported, so you can change them in the Inspector or in code:

* `Game` — planet radius, spawn arc, spawn interval, waves, hit radii, score.
* `Player` — speed, turn speed, fire rate, health, invulnerability.
* `Enemy` — speed, health, contact damage.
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
* Progression: waves currently only scale speed and spawn rate — add weapon tiers or upgrades.

## Continuous integration

`.github/workflows/web-build.yml` builds and publishes the web export on every push to
`main` or this feature branch:

* downloads Godot 4.8 and the single-threaded web export template on the runner (both cached),
* runs `tests/headless_smoke.tscn`, a headless gameplay self-test that drives the real game for
  five seconds of fixed-step simulation and asserts the boring-but-important invariants
  (the player runs and stays planted on the sphere, the camera keeps it centred, aiming fires,
  enemies spawn, bullets connect, damage and invulnerability behave, and the touch sticks feed
  the same movement/aim vectors). Run it locally with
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
