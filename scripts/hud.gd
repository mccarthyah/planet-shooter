class_name Hud
extends CanvasLayer

## Minimal heads-up display, built in code so the project needs no imported
## assets (keeps the web export tiny and import-free).
##
## Shows score, wave, a health bar, the running power-ups, a transient centre
## message (wave banners, "game over", pickup toasts) and a controls hint.

const ACCENT: Color = Color(0.45, 0.95, 0.98)
const SOFT: Color = Color(0.72, 0.82, 0.92)
const HEALTH_BAR_SIZE: Vector2 = Vector2(220.0, 14.0)

const HINT_DESKTOP: String = "Left stick / WASD: run    Right stick / arrows: aim & fire    Mouse + LMB: aim & fire"
const HINT_TOUCH: String = "Left thumb: run    Right thumb: aim & fire    Tap: restart"

var _score_label: Label
var _wave_label: Label
var _health_back: ColorRect
var _health_fill: ColorRect
var _power_label: Label
var _message_label: Label
var _hint_label: Label
var _message_timer: float = 0.0
var _hint_for_touch: bool = false


func _ready() -> void:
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
	_place(_power_label, 28.0, 126.0, 560.0, 150.0)
	root.add_child(_power_label)

	_message_label = _make_label(40, Color(1.0, 0.98, 0.9))
	_message_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(_message_label)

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
	update_power_ups(0.0, 0)
	clear_message()


func _process(delta: float) -> void:
	_refresh_hint()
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


## Refreshes the power-up line: rapid fire counts down, shields show as charges.
func update_power_ups(rapid_seconds: float, shields: int) -> void:
	if _power_label == null:
		return
	var parts := PackedStringArray()
	if rapid_seconds > 0.0:
		parts.append("RAPID FIRE %.1fs" % rapid_seconds)
	if shields > 0:
		parts.append("SHIELD x%d" % shields)
	_power_label.text = "    ".join(parts)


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
