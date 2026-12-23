class_name Hud
extends CanvasLayer

## Minimal heads-up display, built in code so the project needs no imported
## assets (keeps the web export tiny and import-free).
##
## Shows score, wave, a health bar, the running power-ups, the level/experience
## bar, the settled upgrade levels, a transient centre message (wave banners,
## "game over", pickup toasts) and a controls hint.
##
## It also owns the level-up screen: three cards drawn from the [Upgrades] trees,
## picked with 1/2/3, the arrows and Enter, a gamepad d-pad and A, the mouse or a
## tap.

signal upgrade_chosen(index: int)
## The weapon chip was tapped (or Q/E pressed) during play.
signal weapon_cycled()
## The dash chip was tapped (or Space/Shift pressed) during play.
signal dash_requested()

const ACCENT: Color = Color(0.45, 0.95, 0.98)
const SOFT: Color = Color(0.72, 0.82, 0.92)
## The design width the HUD is laid out against. The canvas grows with the aspect
## ratio (project.godot's "expand"), so anything that belongs on the right edge has to
## be anchored to the right edge - on a 2:1 phone the canvas is 1560 wide, not 1280.
const DESIGN_SIZE: Vector2 = Vector2(1280.0, 720.0)
const HEALTH_BAR_SIZE: Vector2 = Vector2(220.0, 14.0)
const XP_BAR_SIZE: Vector2 = Vector2(200.0, 8.0)
const BOSS_BAR_SIZE: Vector2 = Vector2(420.0, 14.0)
## Left edge of the centred boss bar, in offset-from-centre terms.
const BOSS_BAR_LEFT: float = 430.0 - 640.0
const CARD_SIZE: Vector2 = Vector2(320.0, 232.0)
const CARD_GAP: float = 34.0

const HINT_DESKTOP: String = "Left stick / WASD: run    Right stick / arrows: aim & fire    Mouse + LMB: aim & fire    Q/E: swap weapon"
const HINT_TOUCH: String = "Left thumb: run    Right thumb: aim & fire    Tap the weapon chip to swap    Tap: restart"
## The two action chips, in the top-right corner where nothing else lives. They are
## deliberately large: they have to be tappable with a thumb that is already busy.
const WEAPON_CHIP_RECT: Rect2 = Rect2(1010.0, 16.0, 242.0, 58.0)
const DASH_CHIP_RECT: Rect2 = Rect2(1010.0, 82.0, 242.0, 58.0)

var _score_label: Label
var _wave_label: Label
var _health_back: ColorRect
var _health_fill: ColorRect
var _power_label: Label
var _level_label: Label
var _xp_back: ColorRect
var _xp_fill: ColorRect
var _trees_label: Label
var _weapon_label: Label
var _weapon_back: ColorRect
var _dash_label: Label
var _dash_back: ColorRect
var _boss_label: Label
var _boss_back: ColorRect
var _boss_fill: ColorRect
var _message_label: Label
var _hint_label: Label
var _message_timer: float = 0.0
var _hint_for_touch: bool = false

# --- level-up screen ---------------------------------------------------------
var _choosing: bool = false
var _selected: int = 0
var _choice_root: Control
var _choice_dim: ColorRect
var _choice_title: Label
var _choice_hint: Label
var _card_panels: Array[ColorRect] = []
var _card_accents: Array[ColorRect] = []
var _card_titles: Array[Label] = []
var _card_levels: Array[Label] = []
var _card_bodies: Array[Label] = []
var _card_perks: Array[Label] = []


func _ready() -> void:
	# Belt and braces: Godot enables _input automatically for overridden
	# virtuals, but the card screen is unplayable without it.
	set_process_input(true)
	var root := Control.new()
	root.name = "Root"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	_score_label = _make_label(30, ACCENT)
	_place(_score_label, 28.0, 20.0, 460.0, 60.0)
	root.add_child(_score_label)

	_wave_label = _make_label(20, SOFT)
	_place(_wave_label, 28.0, 62.0, 460.0, 90.0)
	root.add_child(_wave_label)

	_health_back = ColorRect.new()
	_health_back.color = Color(0.03, 0.06, 0.09, 0.75)
	_place(_health_back, 28.0, 104.0, 28.0 + HEALTH_BAR_SIZE.x, 104.0 + HEALTH_BAR_SIZE.y)
	root.add_child(_health_back)

	_health_fill = ColorRect.new()
	_health_fill.color = Color(0.35, 0.95, 0.6, 1.0)
	_place(_health_fill, 28.0, 104.0, 28.0 + HEALTH_BAR_SIZE.x, 104.0 + HEALTH_BAR_SIZE.y)
	root.add_child(_health_fill)

	_power_label = _make_label(18, ACCENT)
	# Wide enough for rapid fire, stasis and the drone count side by side.
	_place(_power_label, 28.0, 126.0, 980.0, 150.0)
	root.add_child(_power_label)

	_message_label = _make_label(40, Color(1.0, 0.98, 0.9))
	_message_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(_message_label)

	_level_label = _make_label(18, ACCENT)
	_place(_level_label, 28.0, 150.0, 120.0, 176.0)
	root.add_child(_level_label)

	_xp_back = ColorRect.new()
	_xp_back.color = Color(0.03, 0.06, 0.09, 0.8)
	_xp_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_xp_back, 112.0, 158.0, 112.0 + XP_BAR_SIZE.x, 158.0 + XP_BAR_SIZE.y)
	root.add_child(_xp_back)

	_xp_fill = ColorRect.new()
	_xp_fill.color = ACCENT
	_xp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_xp_fill, 112.0, 158.0, 112.0, 158.0 + XP_BAR_SIZE.y)
	root.add_child(_xp_fill)

	_trees_label = _make_label(16, SOFT)
	_place(_trees_label, 28.0, 178.0, 640.0, 202.0)
	root.add_child(_trees_label)

	# Boss bar: hidden until a boss is actually on the planet.
	# Weapon chip: the whole arsenal in one tap-sized box in the top-right corner.
	_weapon_back = ColorRect.new()
	_weapon_back.color = Color(0.05, 0.14, 0.2, 0.82)
	_weapon_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_right(
		_weapon_back,
		WEAPON_CHIP_RECT.position.x,
		WEAPON_CHIP_RECT.position.y,
		WEAPON_CHIP_RECT.end.x,
		WEAPON_CHIP_RECT.end.y
	)
	root.add_child(_weapon_back)

	_weapon_label = _make_label(22, ACCENT)
	_place_right(
		_weapon_label,
		WEAPON_CHIP_RECT.position.x + 8.0,
		WEAPON_CHIP_RECT.position.y,
		WEAPON_CHIP_RECT.end.x - 8.0,
		WEAPON_CHIP_RECT.end.y
	)
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weapon_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(_weapon_label)

	_dash_back = ColorRect.new()
	_dash_back.color = Color(0.05, 0.14, 0.2, 0.82)
	_dash_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_right(
		_dash_back,
		DASH_CHIP_RECT.position.x,
		DASH_CHIP_RECT.position.y,
		DASH_CHIP_RECT.end.x,
		DASH_CHIP_RECT.end.y
	)
	root.add_child(_dash_back)

	_dash_label = _make_label(22, ACCENT)
	_place_right(
		_dash_label,
		DASH_CHIP_RECT.position.x + 8.0,
		DASH_CHIP_RECT.position.y,
		DASH_CHIP_RECT.end.x - 8.0,
		DASH_CHIP_RECT.end.y
	)
	_dash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dash_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(_dash_label)

	# The touch sticks are the last node in the scene, so they see a touch first.
	# Telling them which rects belong to the HUD is what lets a thumb press these
	# chips instead of grabbing an aim stick. They are anchored to the right edge, so
	# their real position depends on how wide the canvas is: recompute on resize.
	_refresh_reserved_rects()
	var viewport := get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_refresh_reserved_rects):
		viewport.size_changed.connect(_refresh_reserved_rects)

	_boss_label = _make_label(20, Color(1.0, 0.62, 0.66))
	_place_centre(_boss_label, 430.0, 16.0, 850.0, 44.0)
	_boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_boss_label)

	_boss_back = ColorRect.new()
	_boss_back.color = Color(0.05, 0.02, 0.05, 0.8)
	_boss_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_centre(_boss_back, 430.0, 46.0, 850.0, 60.0)
	root.add_child(_boss_back)

	_boss_fill = ColorRect.new()
	_boss_fill.color = Color(1.0, 0.3, 0.42)
	_boss_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_centre(_boss_fill, 430.0, 46.0, 430.0 + BOSS_BAR_SIZE.x, 60.0)
	root.add_child(_boss_fill)
	hide_boss()

	_build_choice_screen(root)

	_hint_label = _make_label(16, SOFT)
	_hint_label.anchor_top = 1.0
	_hint_label.anchor_bottom = 1.0
	_hint_label.offset_left = 28.0
	_hint_label.offset_right = 900.0
	_hint_label.offset_top = -40.0
	_hint_label.offset_bottom = -12.0
	_hint_label.text = HINT_DESKTOP
	root.add_child(_hint_label)

	update_state(0, 1, 5, 5)
	update_power_ups(0.0, 0, 0.0, 0)
	update_progress(1, 0, 4)
	update_trees(0, 0, 0, 0, 0)
	update_weapon(Weapons.title(Weapons.Id.PULSE), Weapons.color(Weapons.Id.PULSE), 1, 1)
	update_dash(true, 0.0)
	clear_message()


func _process(delta: float) -> void:
	_refresh_hint()
	if _choosing:
		_layout_cards()
	if _message_timer <= 0.0:
		return
	_message_timer -= delta
	if _message_timer <= 0.0:
		clear_message()


## Refreshes the counters. Cheap enough to call every frame.
func update_state(score: int, wave: int, health: int, max_health: int) -> void:
	if _score_label != null:
		_score_label.text = "SCORE %d" % score
	if _wave_label != null:
		_wave_label.text = "WAVE %d" % wave
	if _health_fill != null:
		var ratio := clampf(float(health) / float(maxi(max_health, 1)), 0.0, 1.0)
		_health_fill.offset_right = 28.0 + HEALTH_BAR_SIZE.x * ratio
		_health_fill.color = Color(0.95, 0.3, 0.32).lerp(Color(0.35, 0.95, 0.6), ratio)


## Shows the weapon in hand in the chip, in its own colour, with how much of the
## arsenal the run has found so far.
func update_weapon(title: String, color: Color, index: int, count: int) -> void:
	if _weapon_label == null:
		return
	_weapon_label.text = "%s   %d/%d" % [title, clampi(index, 1, maxi(count, 1)), maxi(count, 1)]
	_weapon_label.add_theme_color_override("font_color", color)
	if _weapon_back != null:
		_weapon_back.color = Color(color.r * 0.18, color.g * 0.18, color.b * 0.18, 0.86)


## Shows the dash chip: ready, or how much of the cooldown is left.
func update_dash(ready: bool, seconds_left: float) -> void:
	if _dash_label == null:
		return
	if ready:
		_dash_label.text = "DASH  READY"
		_dash_label.add_theme_color_override("font_color", ACCENT)
		if _dash_back != null:
			_dash_back.color = Color(0.05, 0.2, 0.24, 0.86)
		return
	_dash_label.text = "DASH  %.1fs" % maxf(seconds_left, 0.0)
	_dash_label.add_theme_color_override("font_color", SOFT)
	if _dash_back != null:
		_dash_back.color = Color(0.05, 0.09, 0.12, 0.86)


## Refreshes the power-up line: every timed effect counts down and the shield
## charges show as a stack.
func update_power_ups(rapid_seconds: float, shields: int, stasis_seconds: float = 0.0, drones: int = 0) -> void:
	if _power_label == null:
		return
	var parts := PackedStringArray()
	if rapid_seconds > 0.0:
		parts.append("RAPID FIRE %.1fs" % rapid_seconds)
	if shields > 0:
		parts.append("SHIELD x%d" % shields)
	if stasis_seconds > 0.0:
		parts.append("STASIS %.1fs" % stasis_seconds)
	if drones > 0:
		parts.append("DRONES x%d" % drones)
	_power_label.text = "    ".join(parts)


## Level and experience towards the next one.
func update_progress(level: int, experience: int, needed: int) -> void:
	if _level_label != null:
		_level_label.text = "LV %d" % level
	if _xp_back == null or _xp_fill == null:
		return
	var ratio := clampf(float(experience) / float(maxi(needed, 1)), 0.0, 1.0)
	_xp_fill.offset_right = 112.0 + XP_BAR_SIZE.x * ratio


## Boss health bar, parked across the top of the screen while a boss is alive.
func update_boss(title: String, health: int, max_health: int) -> void:
	if _boss_label == null or _boss_fill == null:
		return
	_boss_label.text = title
	_boss_label.visible = true
	_boss_back.visible = true
	_boss_fill.visible = true
	var ratio := clampf(float(health) / float(maxi(max_health, 1)), 0.0, 1.0)
	_boss_fill.offset_right = BOSS_BAR_LEFT + BOSS_BAR_SIZE.x * ratio


func hide_boss() -> void:
	if _boss_label == null:
		return
	_boss_label.visible = false
	_boss_back.visible = false
	_boss_fill.visible = false


## Levels bought in each upgrade tree.
func update_trees(guns: int, engine: int, hull: int, orbit: int = 0, luck: int = 0) -> void:
	if _trees_label == null:
		return
	var parts := PackedStringArray()
	var levels: Array[int] = [guns, engine, hull, orbit, luck]
	var branches := Upgrades.all_branches()
	for i in range(mini(levels.size(), branches.size())):
		parts.append("%s %d" % [Upgrades.title(branches[i]), levels[i]])
	_trees_label.text = "    ".join(parts)


## True while the level-up cards are on screen (the world is frozen then).
func is_choosing() -> bool:
	return _choosing


## Screen rectangle of one of the level-up cards (used for hit-testing and by
## the self-test).
func choice_card_rect(index: int) -> Rect2:
	return _card_rect(index)


## Shows the level-up screen with one card per entry of [param cards] (the
## dictionaries built by [method Upgrades.card]).
func show_upgrade_choices(cards: Array[Dictionary]) -> void:
	if _choice_root == null:
		return
	clear_message()
	for i in range(_card_panels.size()):
		var used := i < cards.size()
		_set_card_visible(i, used)
		if not used:
			continue
		var card: Dictionary = cards[i]
		var tint: Color = card.get("color", ACCENT)
		_card_accents[i].color = tint
		_card_titles[i].text = str(card.get("title", ""))
		_card_titles[i].add_theme_color_override("font_color", tint)
		_card_levels[i].text = "LEVEL %d" % int(card.get("level", 1))
		_card_bodies[i].text = str(card.get("bonus", ""))
		var perk := str(card.get("milestone", ""))
		if perk.is_empty():
			_card_perks[i].text = ""
		else:
			_card_perks[i].text = "%s\n%s" % [perk, str(card.get("milestone_text", ""))]
	_selected = 0
	_layout_cards()
	_highlight_selection()
	_choosing = true
	_choice_root.visible = true


## Tears the level-up screen down.
func hide_upgrade_choices() -> void:
	_choosing = false
	if _choice_root != null:
		_choice_root.visible = false


## Shows a centre message. Pass a negative [param duration] to keep it forever.
func show_message(text: String, duration: float = 1.6) -> void:
	if _message_label == null:
		return
	_message_label.text = text
	_message_timer = duration


## Swaps the control hint the first time the game runs on a touch screen.
func _refresh_hint() -> void:
	if _hint_label == null or _hint_for_touch == TouchSticks.active:
		return
	_hint_for_touch = TouchSticks.active
	_hint_label.text = HINT_TOUCH if _hint_for_touch else HINT_DESKTOP


func clear_message() -> void:
	if _message_label == null:
		return
	_message_label.text = ""
	_message_timer = 0.0


func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.02, 0.05, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _place(control: Control, left: float, top: float, right: float, bottom: float) -> void:
	control.offset_left = left
	control.offset_top = top
	control.offset_right = right
	control.offset_bottom = bottom


## Pins a control to the right edge of the screen, keeping the design-space margin.
## The HUD's chips live in the top-right corner, and "the right edge" is not x=1280
## on a phone: the canvas grows with the aspect ratio.
func _place_right(control: Control, left: float, top: float, right: float, bottom: float) -> void:
	control.anchor_left = 1.0
	control.anchor_right = 1.0
	control.offset_left = left - DESIGN_SIZE.x
	control.offset_top = top
	control.offset_right = right - DESIGN_SIZE.x
	control.offset_bottom = bottom


## Pins a control to the horizontal centre of the screen (the boss bar).
func _place_centre(control: Control, left: float, top: float, right: float, bottom: float) -> void:
	control.anchor_left = 0.5
	control.anchor_right = 0.5
	control.offset_left = left - DESIGN_SIZE.x * 0.5
	control.offset_top = top
	control.offset_right = right - DESIGN_SIZE.x * 0.5
	control.offset_bottom = bottom


## Recomputes the rectangles the touch sticks must leave alone. The chips move with
## the viewport (they are anchored to the right edge), so the reserved rects move too.
func _refresh_reserved_rects() -> void:
	var bounds := DESIGN_SIZE
	var viewport := get_viewport()
	if viewport != null:
		bounds = viewport.get_visible_rect().size
	var extra := bounds.x - DESIGN_SIZE.x
	TouchSticks.reserved_rects = [
		Rect2(WEAPON_CHIP_RECT.position + Vector2(extra, 0.0), WEAPON_CHIP_RECT.size),
		Rect2(DASH_CHIP_RECT.position + Vector2(extra, 0.0), DASH_CHIP_RECT.size),
	]



# --- level-up screen ---------------------------------------------------------

func _build_choice_screen(parent: Control) -> void:
	_choice_root = Control.new()
	_choice_root.name = "UpgradeChoices"
	_choice_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choice_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice_root.visible = false
	parent.add_child(_choice_root)

	_choice_dim = ColorRect.new()
	_choice_dim.color = Color(0.01, 0.02, 0.05, 0.74)
	_choice_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choice_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice_root.add_child(_choice_dim)

	_choice_title = _make_label(34, Color(1.0, 0.99, 0.94))
	_choice_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice_title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_choice_title.offset_top = 54.0
	_choice_title.offset_bottom = 104.0
	_choice_title.text = "LEVEL UP - CHOOSE AN UPGRADE"
	_choice_root.add_child(_choice_title)

	_choice_hint = _make_label(18, SOFT)
	_choice_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_choice_hint.offset_top = -84.0
	_choice_hint.offset_bottom = -56.0
	_choice_hint.text = "1 / 2 / 3  -  arrows + Enter  -  or tap a card"
	_choice_root.add_child(_choice_hint)

	# One panel per card a level-up deals; the extra trees reuse the same slots.
	for i in range(Upgrades.CHOICES_PER_LEVEL):
		var panel := ColorRect.new()
		panel.color = Color(0.04, 0.07, 0.12, 0.96)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_choice_root.add_child(panel)
		_card_panels.append(panel)

		var accent := ColorRect.new()
		accent.color = ACCENT
		accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		accent.offset_left = 0.0
		accent.offset_top = 0.0
		accent.offset_right = CARD_SIZE.x
		accent.offset_bottom = 6.0
		panel.add_child(accent)
		_card_accents.append(accent)

		var title := _make_label(26, ACCENT)
		_place(title, 20.0, 22.0, CARD_SIZE.x - 20.0, 58.0)
		panel.add_child(title)
		_card_titles.append(title)

		var level := _make_label(16, SOFT)
		_place(level, 20.0, 58.0, CARD_SIZE.x - 20.0, 82.0)
		panel.add_child(level)
		_card_levels.append(level)

		var body := _make_label(19, Color(0.92, 0.96, 1.0))
		_place(body, 20.0, 88.0, CARD_SIZE.x - 20.0, 146.0)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		panel.add_child(body)
		_card_bodies.append(body)

		var perk := _make_label(17, Color(1.0, 0.92, 0.55))
		_place(perk, 20.0, 148.0, CARD_SIZE.x - 20.0, CARD_SIZE.y - 16.0)
		perk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		panel.add_child(perk)
		_card_perks.append(perk)
		_set_card_visible(i, false)


func _set_card_visible(index: int, shown: bool) -> void:
	if index < 0 or index >= _card_panels.size():
		return
	_card_panels[index].visible = shown


func _visible_card_count() -> int:
	var count := 0
	for panel in _card_panels:
		if panel.visible:
			count += 1
	return count


## Places the visible cards in a centred row for the current viewport size.
func _layout_cards() -> void:
	if _choice_root == null:
		return
	var count := _visible_card_count()
	if count == 0:
		return
	var viewport := get_viewport()
	var bounds: Vector2 = viewport.get_visible_rect().size if viewport != null else Vector2(1280.0, 720.0)
	var total := CARD_SIZE.x * float(count) + CARD_GAP * float(count - 1)
	var left := (bounds.x - total) * 0.5
	var top := maxf((bounds.y - CARD_SIZE.y) * 0.5 + 20.0, 130.0)
	var slot := 0
	for i in range(_card_panels.size()):
		var panel := _card_panels[i]
		if not panel.visible:
			continue
		panel.offset_left = left + float(slot) * (CARD_SIZE.x + CARD_GAP)
		panel.offset_top = top
		panel.offset_right = panel.offset_left + CARD_SIZE.x
		panel.offset_bottom = top + CARD_SIZE.y
		slot += 1


func _card_rect(index: int) -> Rect2:
	if index < 0 or index >= _card_panels.size():
		return Rect2()
	var panel := _card_panels[index]
	return Rect2(Vector2(panel.offset_left, panel.offset_top), CARD_SIZE)


func _highlight_selection() -> void:
	for i in range(_card_panels.size()):
		var panel := _card_panels[i]
		if i == _selected:
			panel.color = Color(0.1, 0.16, 0.24, 0.98)
		else:
			panel.color = Color(0.04, 0.07, 0.12, 0.96)


func _choose(index: int) -> void:
	if not _choosing:
		return
	if index < 0 or index >= _card_panels.size() or not _card_panels[index].visible:
		return
	hide_upgrade_choices()
	upgrade_chosen.emit(index)


func _choose_at(point: Vector2) -> bool:
	for i in range(_card_panels.size()):
		if not _card_panels[i].visible:
			continue
		if _card_rect(i).has_point(point):
			_choose(i)
			return true
	return false


func _input(event: InputEvent) -> void:
	if not _choosing:
		_play_input(event)
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		if _handle_key(key.keycode):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton:
		var button := event as InputEventJoypadButton
		if not button.pressed:
			return
		if _handle_joy(button.button_index):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			if _choose_at(get_viewport().get_mouse_position()):
				get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		_hover_at(get_viewport().get_mouse_position())
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _choose_at(touch.position):
			get_viewport().set_input_as_handled()


## Input during play: the weapon chip is a button, and Q/E (or Tab) do the same
## thing for a keyboard. The level-up screen takes over the rest.
func _play_input(event: InputEvent) -> void:
	if not visible:
		# The front end owns the screen until the run starts.
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if not touch.pressed:
			return
		if _chip_at(touch.position) == 1:
			weapon_cycled.emit()
			get_viewport().set_input_as_handled()
		elif _chip_at(touch.position) == 2:
			dash_requested.emit()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed or mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		var at := get_viewport().get_mouse_position()
		if _chip_at(at) == 1:
			weapon_cycled.emit()
			get_viewport().set_input_as_handled()
		elif _chip_at(at) == 2:
			dash_requested.emit()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton:
		var button := event as InputEventJoypadButton
		if not button.pressed:
			return
		if button.button_index == JOY_BUTTON_Y or button.button_index == JOY_BUTTON_DPAD_UP:
			weapon_cycled.emit()
			get_viewport().set_input_as_handled()
		elif button.button_index == JOY_BUTTON_B or button.button_index == JOY_BUTTON_X:
			dash_requested.emit()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		if key.keycode == KEY_Q or key.keycode == KEY_E or key.keycode == KEY_TAB:
			weapon_cycled.emit()
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_SPACE or key.keycode == KEY_SHIFT:
			dash_requested.emit()
			get_viewport().set_input_as_handled()


## Which chip a canvas-space point landed on: 1 the weapon chip, 2 the dash chip,
## 0 nothing. The chips are anchored to the right edge, so their real rectangles come
## from the nodes rather than from the design-space constants.
func _chip_at(point: Vector2) -> int:
	if _weapon_back != null and _weapon_back.get_global_rect().has_point(point):
		return 1
	if _dash_back != null and _dash_back.get_global_rect().has_point(point):
		return 2
	return 0


func _handle_key(keycode: Key) -> bool:
	match keycode:
		KEY_1:
			_choose(0)
		KEY_2:
			_choose(1)
		KEY_3:
			_choose(2)
		KEY_LEFT, KEY_A:
			_selected = maxi(_selected - 1, 0)
			_highlight_selection()
		KEY_RIGHT, KEY_D:
			_selected = mini(_selected + 1, _visible_card_count() - 1)
			_highlight_selection()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_choose(_selected)
		_:
			return false
	return true


func _handle_joy(button_index: JoyButton) -> bool:
	match button_index:
		JOY_BUTTON_DPAD_LEFT:
			_selected = maxi(_selected - 1, 0)
			_highlight_selection()
		JOY_BUTTON_DPAD_RIGHT:
			_selected = mini(_selected + 1, _visible_card_count() - 1)
			_highlight_selection()
		JOY_BUTTON_A:
			_choose(_selected)
		_:
			return false
	return true


func _hover_at(point: Vector2) -> void:
	for i in range(_card_panels.size()):
		if not _card_panels[i].visible:
			continue
		if _card_rect(i).has_point(point) and _selected != i:
			_selected = i
			_highlight_selection()
