class_name TouchSticks
extends Control

## On-screen twin sticks for touch screens - the phone/tablet web build.
##
## The widget is only an input source: it watches raw touch events, turns each
## thumb into a screen-space vector and publishes the result through
## [member move_vector] / [member aim_vector]. [TwinStickInput] merges those with
## the keyboard and gamepad actions, so every control scheme keeps working side
## by side and nothing has to know whether the player is on a phone or a desktop.
##
## A stick's base follows the thumb that grabbed it - the touch point becomes the
## centre of the ring - which is far more forgiving than a fixed pad position.
## While a side is idle its ring is only drawn as a hint, in the bottom corners.
##
## Nothing is drawn on a machine without a touch screen: the widget stays dormant
## until the first touch event arrives (which also covers browser device
## emulation and hybrid laptops).

## The ring radius is a fraction of the shorter side of the viewport, so the
## sticks keep roughly the same physical size on a phone held in portrait, on a
## tablet and on a desktop browser - the 2D space of the project is only
## "1280x720-ish" and grows a lot in the long axis on tall screens.
const RING_FRACTION: float = 0.13
const RING_MIN: float = 70.0
const RING_MAX: float = 170.0
## Knob radius, as a fraction of the ring radius.
const KNOB_FRACTION: float = 0.36
## Below this fraction of the ring radius the stick is considered centred.
const MOVE_DEADZONE: float = 0.18
const AIM_DEADZONE: float = 0.25
## Distance of the idle hint rings from the bottom corners, in ring radii.
const HOME_FRACTION: float = 1.62
## A press that ends within this time counts as a tap, if it barely moved.
const TAP_MILLISECONDS: int = 260
const TAP_FRACTION: float = 0.22

const RING_COLOR: Color = Color(0.5, 0.82, 1.0, 0.09)
const RIM_COLOR: Color = Color(0.5, 0.82, 1.0, 0.22)
const KNOB_COLOR: Color = Color(0.62, 0.95, 1.0, 0.32)

## Latest left-stick deflection in screen space (+X right, +Y down, length 0..1).
static var move_vector: Vector2 = Vector2.ZERO
## Latest right-stick deflection in screen space; the aim direction is its angle.
static var aim_vector: Vector2 = Vector2.ZERO
## True once a touch screen has been used, so the HUD can swap its hints.
static var active: bool = false
## Screen-space rectangles the HUD owns (its chips). A thumb that lands on one of
## these must reach the HUD's button, not the stick: this widget is the last node
## in the scene, so it is the first to see a touch and would otherwise swallow
## every tap on the HUD. The [Hud] publishes its chip rects here when it is ready.
static var reserved_rects: Array[Rect2] = []

static var _tap_ms: int = -1000000

var _left_index: int = -1
var _right_index: int = -1
var _left_origin: Vector2 = Vector2.ZERO
var _right_origin: Vector2 = Vector2.ZERO
var _left_offset: Vector2 = Vector2.ZERO
var _right_offset: Vector2 = Vector2.ZERO
var _left_press_ms: int = 0
var _right_press_ms: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process_input(true)
	if DisplayServer.is_touchscreen_available():
		active = true
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		# Losing focus mid-drag would otherwise leave the player running forever.
		_release_all()
	elif what == NOTIFICATION_RESIZED:
		queue_redraw()
	elif what == NOTIFICATION_EXIT_TREE:
		_release_all()
		active = false


func _input(event: InputEvent) -> void:
	if not visible:
		# Hidden while the front-end menu is up: nothing to steer yet.
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_begin_touch(touch.index, touch.position)
		else:
			_end_touch(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_drag_touch(drag.index, drag.position)


# --- public helpers ----------------------------------------------------------

## True once, when the player tapped the screen recently. Used to restart after
## a game over without needing a keyboard. Older taps simply expire, so a tap
## during play can never trigger a restart later on.
static func consume_tap() -> bool:
	var fresh := Time.get_ticks_msec() - _tap_ms <= 400
	_tap_ms = -1000000
	return fresh


## True when [param point] falls on a HUD button rather than on the play area.
static func is_reserved(point: Vector2) -> bool:
	for rect in reserved_rects:
		if rect.has_point(point):
			return true
	return false


# --- touch bookkeeping -------------------------------------------------------

func _begin_touch(index: int, point: Vector2) -> void:
	if is_reserved(point):
		# That tap belongs to a HUD button - let it through untouched.
		return
	var bounds := _bounds()
	if _left_index == -1 and point.x < bounds.x * 0.5:
		_left_index = index
		_left_origin = point
		_left_offset = Vector2.ZERO
		_left_press_ms = Time.get_ticks_msec()
	elif _right_index == -1 and point.x >= bounds.x * 0.5:
		_right_index = index
		_right_origin = point
		_right_offset = Vector2.ZERO
		_right_press_ms = Time.get_ticks_msec()
	else:
		# Third finger, or a second thumb on a side that is already taken.
		return
	active = true
	_publish()


func _drag_touch(index: int, point: Vector2) -> void:
	if index == _left_index:
		_left_offset = point - _left_origin
	elif index == _right_index:
		_right_offset = point - _right_origin
	else:
		return
	_publish()


func _end_touch(index: int) -> void:
	var tapped := false
	if index == _left_index:
		tapped = _is_tap(_left_press_ms, _left_offset)
		_left_index = -1
		_left_offset = Vector2.ZERO
	elif index == _right_index:
		tapped = _is_tap(_right_press_ms, _right_offset)
		_right_index = -1
		_right_offset = Vector2.ZERO
	else:
		return
	if tapped:
		_tap_ms = Time.get_ticks_msec()
	_publish()


func _is_tap(press_ms: int, offset: Vector2) -> bool:
	if Time.get_ticks_msec() - press_ms > TAP_MILLISECONDS:
		return false
	return offset.length() <= _ring_radius() * TAP_FRACTION


func _release_all() -> void:
	_left_index = -1
	_right_index = -1
	_left_offset = Vector2.ZERO
	_right_offset = Vector2.ZERO
	_publish()


func _publish() -> void:
	TouchSticks.move_vector = _shape(_left_offset, MOVE_DEADZONE)
	TouchSticks.aim_vector = _shape(_right_offset, AIM_DEADZONE)
	queue_redraw()


## Turns a raw thumb offset into a stick vector: unit length at the ring's rim,
## zero inside the dead zone.
func _shape(offset: Vector2, deadzone: float) -> Vector2:
	var reach := offset.length() / _ring_radius()
	if reach <= deadzone:
		return Vector2.ZERO
	return offset.normalized() * minf(reach, 1.0)


func _bounds() -> Vector2:
	if size.x > 1.0 and size.y > 1.0:
		return size
	return get_viewport_rect().size


func _ring_radius() -> float:
	var bounds := _bounds()
	return clampf(minf(bounds.x, bounds.y) * RING_FRACTION, RING_MIN, RING_MAX)


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	if not active:
		return
	var bounds := _bounds()
	var ring := _ring_radius()
	var home := ring * HOME_FRACTION
	var home_left := Vector2(home, bounds.y - home)
	var home_right := Vector2(bounds.x - home, bounds.y - home)
	var left_center := _left_origin if _left_index != -1 else home_left
	var right_center := _right_origin if _right_index != -1 else home_right
	var left_knob := left_center + _left_offset.limit_length(ring)
	var right_knob := right_center + _right_offset.limit_length(ring)
	_draw_stick(left_center, left_knob, ring)
	_draw_stick(right_center, right_knob, ring)


func _draw_stick(center: Vector2, knob: Vector2, ring: float) -> void:
	draw_circle(center, ring, RING_COLOR)
	draw_arc(center, ring, 0.0, TAU, 48, RIM_COLOR, maxf(ring * 0.02, 1.5), true)
	draw_circle(knob, ring * KNOB_FRACTION, KNOB_COLOR)
