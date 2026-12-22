class_name TwinStickInput
extends RefCounted

## Reads the twin-stick controls and (re)creates the input actions the game
## needs at runtime.
##
## The actions are also declared in [code]project.godot[/code] so they show up in
## the editor's Input Map, but [method ensure_actions] re-creates anything that is
## missing. That keeps the game playable even when the input map is stripped (for
## example when the project is opened with a different settings file).
##
## Bindings
## [br]- Left stick / WASD : run around the planet
## [br]- Right stick / arrow keys : aim (firing is automatic while aiming)
## [br]- Mouse + left button : aim and fire (desktop / web fallback)
## [br]- On-screen sticks : [TouchSticks] feeds the same two vectors on touch screens
## [br]- R / Enter / Start / tap : restart after a game over

const MOVE_DEADZONE: float = 0.18
const AIM_DEADZONE: float = 0.25


## Movement stick as a 2D vector. +X is right, +Y is down (screen space).
## The on-screen stick wins whenever it is pushed further than the keys/gamepad,
## so touch and hardware controls can be mixed without a mode switch.
static func move_vector() -> Vector2:
	var from_device := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if TouchSticks.move_vector.length_squared() > from_device.length_squared():
		return TouchSticks.move_vector
	return from_device


## Aim stick as a 2D vector. Zero when the stick sits inside its dead zone.
static func aim_vector() -> Vector2:
	var from_device := Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down")
	if TouchSticks.aim_vector.length_squared() > from_device.length_squared():
		return TouchSticks.aim_vector
	return from_device


static func restart_pressed() -> bool:
	return Input.is_action_just_pressed("restart") or TouchSticks.consume_tap()


## True while the player is holding the mouse button to shoot.
static func mouse_firing() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


## Adds any action/event the project settings do not already provide. Safe to
## call more than once.
static func ensure_actions() -> void:
	_ensure_action("move_left", MOVE_DEADZONE)
	_bind_key("move_left", KEY_A)
	_bind_axis("move_left", JOY_AXIS_LEFT_X, -1.0)

	_ensure_action("move_right", MOVE_DEADZONE)
	_bind_key("move_right", KEY_D)
	_bind_axis("move_right", JOY_AXIS_LEFT_X, 1.0)

	_ensure_action("move_up", MOVE_DEADZONE)
	_bind_key("move_up", KEY_W)
	_bind_axis("move_up", JOY_AXIS_LEFT_Y, -1.0)

	_ensure_action("move_down", MOVE_DEADZONE)
	_bind_key("move_down", KEY_S)
	_bind_axis("move_down", JOY_AXIS_LEFT_Y, 1.0)

	_ensure_action("aim_left", AIM_DEADZONE)
	_bind_key("aim_left", KEY_LEFT)
	_bind_axis("aim_left", JOY_AXIS_RIGHT_X, -1.0)

	_ensure_action("aim_right", AIM_DEADZONE)
	_bind_key("aim_right", KEY_RIGHT)
	_bind_axis("aim_right", JOY_AXIS_RIGHT_X, 1.0)

	_ensure_action("aim_up", AIM_DEADZONE)
	_bind_key("aim_up", KEY_UP)
	_bind_axis("aim_up", JOY_AXIS_RIGHT_Y, -1.0)

	_ensure_action("aim_down", AIM_DEADZONE)
	_bind_key("aim_down", KEY_DOWN)
	_bind_axis("aim_down", JOY_AXIS_RIGHT_Y, 1.0)

	_ensure_action("restart", 0.5)
	_bind_key("restart", KEY_R)
	_bind_key("restart", KEY_ENTER)
	_bind_button("restart", JOY_BUTTON_START)
	_bind_button("restart", JOY_BUTTON_A)


static func _ensure_action(action: String, deadzone: float) -> void:
	if InputMap.has_action(action):
		InputMap.action_set_deadzone(action, deadzone)
	else:
		InputMap.add_action(action, deadzone)


static func _bind_key(action: String, key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	_add_event(action, event)


static func _bind_axis(action: String, axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	_add_event(action, event)


static func _bind_button(action: String, button_index: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button_index
	_add_event(action, event)


static func _add_event(action: String, event: InputEvent) -> void:
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)
