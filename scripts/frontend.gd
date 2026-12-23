class_name Frontend
extends CanvasLayer

## The way into the game: the Veloce Digital splash, the title card, and the menu.
##
## Flow: the Veloce logo fades up out of the black, cross-fades into the TERRA BOOM
## title, and then the title slides up into the menu's header while the panel and
## its buttons fade in underneath it. The 3D world is already running behind the
## whole thing (the planet, the starfield), so the veil lifts into the live scene
## rather than a static picture.
##
## Everything is built in code, like the [Hud], and the art is the Veloce Digital
## brand kit: two logos plus pieces lifted out of the UI sprite sheet into
## `assets/ui/`. The frames are drawn as [StyleBoxTexture] nine-patches, so one
## 476-pixel button serves every size on the menu.
##
## Any key or tap skips the intro, so a returning player is never made to watch it.

signal play_pressed()

const VELOCE_TEXTURE: Texture2D = preload("res://assets/ui/veloce_digital.png")
const TITLE_TEXTURE: Texture2D = preload("res://assets/ui/terra_boom.png")
const PANEL_TEXTURE: Texture2D = preload("res://assets/ui/panel.png")
const BUTTON_GREEN_TEXTURE: Texture2D = preload("res://assets/ui/button_green.png")
const BUTTON_BLUE_TEXTURE: Texture2D = preload("res://assets/ui/button_blue.png")
const ICON_PLAY_TEXTURE: Texture2D = preload("res://assets/ui/icon_play.png")
const ICON_INFO_TEXTURE: Texture2D = preload("res://assets/ui/icon_info.png")
const ICON_TROPHY_TEXTURE: Texture2D = preload("res://assets/ui/icon_trophy.png")

## The design resolution the whole game is laid out in (see project.godot's
## canvas_items stretch), so the menu uses the same numbers as the HUD.
const DESIGN_SIZE: Vector2 = Vector2(1280.0, 720.0)

## Where the title ends up once it has morphed into the menu header.
const LOGO_HEADER: Rect2 = Rect2(206.0, 16.0, 868.0, 289.0)
## Where the title sits while it is being shown off - centred on the screen, so the
## starfield shows all the way round it.
const LOGO_SPLASH: Rect2 = Rect2(140.0, 193.0, 1000.0, 333.0)
## The Veloce Digital logo, centred.
const VELOCE_SPLASH: Rect2 = Rect2(390.0, 262.0, 500.0, 197.0)

const PANEL_RECT: Rect2 = Rect2(356.0, 318.0, 568.0, 372.0)
const BUTTON_WIDTH: float = 432.0
const BUTTON_HEIGHT: float = 92.0
const BUTTON_TOP: float = 344.0
const BUTTON_PITCH: float = 104.0

const OVERLAY_PANEL: Rect2 = Rect2(290.0, 96.0, 700.0, 528.0)

const ACCENT: Color = Color(0.62, 0.95, 1.0)
const SOFT: Color = Color(0.74, 0.84, 0.94)

## How dark the veil sits while the logos are up. It is never fully opaque: the
## astral field - the starfield, the planet's horizon - stays visible behind both
## logos, just faded, so the splash is set in the game's own sky. It lifts the rest of
## the way when the title moves into the menu.
const VEIL_INTRO_ALPHA: float = 0.75

## Seconds for each beat of the intro. Skipping jumps straight to the menu.
const VELOCE_IN: float = 0.55
const VELOCE_HOLD: float = 0.85
const VELOCE_OUT: float = 0.35
const TITLE_IN: float = 0.45
const TITLE_HOLD: float = 1.05
const MORPH_TIME: float = 0.85

var _root: Control
var _veil: ColorRect
## The 1280x720 board the menu is laid out on, centred in the viewport.
var _stage: Control
## The overlay's full-screen scrim, and the board its card sits on.
var _dim: ColorRect
var _veloce: TextureRect
var _title: TextureRect
var _panel: NinePatchRect
var _play_button: Button
var _controls_button: Button
var _credits_button: Button
var _hint: Label
var _overlay: Control
var _overlay_panel: NinePatchRect
var _overlay_title: Label
var _overlay_body: Label
var _overlay_logo: TextureRect
var _back_button: Button

var _intro: Tween
var _settle: Tween
var _bloom: Tween
var _morph: Tween
var _fade: Tween
var _menu_ready: bool = false
var _overlay_open: bool = false
var _dismissed: bool = false


func _ready() -> void:
	layer = 5
	_build()
	_start_intro()


# --- the flow ----------------------------------------------------------------

## Brings the menu up immediately, skipping whatever is left of the intro.
func skip_intro() -> void:
	if _menu_ready:
		return
	if _intro != null and _intro.is_valid():
		_intro.kill()
	if _settle != null and _settle.is_valid():
		_settle.kill()
	if _bloom != null and _bloom.is_valid():
		_bloom.kill()
	if _morph != null and _morph.is_valid():
		_morph.kill()
	if not _menu_ready:
		_finish_morph()
	if _morph != null and _morph.is_valid():
		_morph.kill()
	_enable_menu()


## True once the buttons are live.
func is_menu_ready() -> bool:
	return _menu_ready


func is_overlay_open() -> bool:
	return _overlay_open


## Same as tapping PLAY, for the self-test and for the keyboard shortcut.
func press_play() -> void:
	if _dismissed:
		return
	skip_intro()
	play_pressed.emit()


## Fades the whole screen away once the run has actually started.
func dismiss() -> void:
	if _dismissed:
		return
	_dismissed = true
	_overlay.visible = false
	_dim.visible = false
	_overlay_open = false
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(_root, "modulate:a", 0.0, 0.45)
	_fade.tween_callback(_hide_after_fade)


func _hide_after_fade() -> void:
	visible = false


# --- input --------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _dismissed:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		if not _menu_ready:
			skip_intro()
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_ESCAPE and _overlay_open:
			close_overlay()
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			if _overlay_open:
				close_overlay()
			else:
				press_play()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if not touch.pressed:
			return
		if not _menu_ready:
			skip_intro()
			get_viewport().set_input_as_handled()
			return
		if _overlay_open and not OVERLAY_PANEL.has_point(touch.position - _overlay.global_position):
			close_overlay()
			get_viewport().set_input_as_handled()


# --- overlays ------------------------------------------------------------------

func open_controls() -> void:
	_show_overlay(
		"CONTROLS",
		"""LEFT STICK / WASD     fly
RIGHT STICK / ARROWS     aim and fire
MOUSE + LEFT BUTTON     aim and fire
SPACE / SHIFT     dash
Q / E     swap weapon
ON TOUCH     the chips in the top-right corner are the buttons

DASH is your way out of a closing ring.
RAILGUN goes through rock. MORTAR goes over mountains.
MINES wait in the gaps between them.""",
		false
	)


func open_credits() -> void:
	_show_overlay(
		"CREDITS",
		"""A VELOCE DIGITAL GAME

ART AND UI     Veloce Digital
TERRAIN, WEAPONS, CODE     Veloce Digital
ENGINE     Godot 4.8
PLANET     grown from a seed, no imported terrain

TERRA BOOM is one planet, a shrinking sky and
whatever you can carry.""",
		true
	)


func close_overlay() -> void:
	_overlay_open = false
	_overlay.visible = false
	_dim.visible = false


func _show_overlay(title: String, body: String, with_logo: bool) -> void:
	skip_intro()
	_overlay_title.text = title
	_overlay_body.text = body
	_overlay_logo.visible = with_logo
	# Cards without the logo start their text higher up, under the title.
	_place(
		_overlay_body,
		Rect2(
			OVERLAY_PANEL.position.x + 30.0,
			282.0 if with_logo else 186.0,
			OVERLAY_PANEL.size.x - 60.0,
			246.0
		)
	)
	_overlay.visible = true
	_dim.visible = true
	_overlay_open = true
	_overlay_panel.modulate.a = 0.0
	set_overlay_alpha(0.0)
	var tween := create_tween()
	tween.tween_method(set_overlay_alpha, 0.0, 1.0, 0.22)


## Fades the whole overlay in without popping.
func set_overlay_alpha(value: float) -> void:
	_dim.modulate.a = value
	_overlay_panel.modulate.a = value
	for child in _overlay.get_children():
		if child == _overlay_panel:
			continue
		if child is CanvasItem:
			(child as CanvasItem).modulate.a = value


# --- the intro ---------------------------------------------------------------

func _start_intro() -> void:
	# The first frame is black; the sky comes up behind the first logo as it arrives.
	_settle = create_tween()
	_settle.tween_property(_veil, "color:a", VEIL_INTRO_ALPHA, 1.1)
	_intro = create_tween()
	_intro.tween_property(_veloce, "modulate:a", 1.0, VELOCE_IN)
	_intro.tween_interval(VELOCE_HOLD)
	_intro.tween_property(_veloce, "modulate:a", 0.0, VELOCE_OUT)
	_intro.tween_callback(_reveal_title)
	_intro.tween_property(_title, "modulate:a", 1.0, TITLE_IN)
	_intro.tween_interval(TITLE_HOLD)
	_intro.tween_callback(_finish_morph)


## The title arrives where the Veloce logo was - the cross-fade is a hand-over at the
## same size - and then blooms out to fill the screen, which is what makes the step
## into the menu read as one continuous move rather than three separate screens.
func _reveal_title() -> void:
	_title.visible = true
	_place(_title, VELOCE_SPLASH)
	_bloom = create_tween()
	_bloom.set_parallel(true)
	_bloom.tween_property(_title, "position", LOGO_SPLASH.position, TITLE_IN * 1.4).set_trans(
		Tween.TRANS_CUBIC
	).set_ease(Tween.EASE_OUT)
	_bloom.tween_property(_title, "size", LOGO_SPLASH.size, TITLE_IN * 1.4).set_trans(
		Tween.TRANS_BACK
	).set_ease(Tween.EASE_OUT)


## The title slides up into the menu's header while the panel and its buttons
## arrive underneath it, and the black veil lifts onto the live planet.
func _finish_morph() -> void:
	if _menu_ready:
		return
	_menu_ready = true
	_title.visible = true
	_veloce.visible = false
	_panel.visible = true
	_veil.visible = true
	_morph = create_tween()
	_morph.set_parallel(true)
	_morph.tween_property(_title, "position", LOGO_HEADER.position, MORPH_TIME).set_trans(
		Tween.TRANS_CUBIC
	).set_ease(Tween.EASE_IN_OUT)
	_morph.tween_property(_title, "size", LOGO_HEADER.size, MORPH_TIME).set_trans(
		Tween.TRANS_CUBIC
	).set_ease(Tween.EASE_IN_OUT)
	_morph.tween_property(_title, "modulate:a", 1.0, 0.3)
	_morph.tween_property(_veil, "color:a", 0.0, MORPH_TIME + 0.35)
	_morph.tween_property(_panel, "modulate:a", 1.0, MORPH_TIME).set_delay(0.15)
	for button in [_play_button, _controls_button, _credits_button]:
		_morph.tween_property(button, "modulate:a", 1.0, MORPH_TIME * 0.8).set_delay(0.3)
	_morph.tween_property(_hint, "modulate:a", 1.0, 0.5).set_delay(MORPH_TIME)
	_morph.chain().tween_callback(_enable_menu)


func _enable_menu() -> void:
	_title.size = LOGO_HEADER.size
	_title.position = LOGO_HEADER.position
	_title.modulate.a = 1.0
	_veil.color = Color(_veil.color.r, _veil.color.g, _veil.color.b, 0.0)
	_veil.visible = false
	_panel.modulate.a = 1.0
	for button in [_play_button, _controls_button, _credits_button]:
		button.modulate.a = 1.0
		button.disabled = false
	_hint.modulate.a = 1.0
	_title.scale = Vector2.ONE


# --- construction ------------------------------------------------------------

func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	# The sheet itself covers the whole screen, whatever its aspect ratio.
	_veil = ColorRect.new()
	_veil.name = "Veil"
	_veil.color = Color(0.004, 0.008, 0.02, 1.0)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_veil)
	_fill(_veil)

	# Everything else is written in design coordinates on a 1280x720 board that sits
	# in the middle of the viewport. Phones are 2:1 and wider, and with the canvas
	# growing with the aspect (project.godot's "expand") anything pinned to the left
	# edge ends up shoved off-centre - which is exactly what the board prevents.
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_centre_board(_stage)
	_root.add_child(_stage)

	_panel = NinePatchRect.new()
	_panel.name = "MenuPanel"
	_panel.texture = PANEL_TEXTURE
	_panel.patch_margin_left = 68
	_panel.patch_margin_right = 68
	_panel.patch_margin_top = 52
	_panel.patch_margin_bottom = 52
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.modulate.a = 0.0
	_panel.visible = false
	_stage.add_child(_panel)
	_place(_panel, PANEL_RECT)

	_play_button = _make_button("PLAY", BUTTON_GREEN_TEXTURE, ICON_PLAY_TEXTURE, 36)
	_stage.add_child(_play_button)
	_place(_play_button, _button_rect(0))
	_play_button.pressed.connect(press_play)

	_controls_button = _make_button("CONTROLS", BUTTON_BLUE_TEXTURE, ICON_INFO_TEXTURE, 30)
	_stage.add_child(_controls_button)
	_place(_controls_button, _button_rect(1))
	_controls_button.pressed.connect(open_controls)

	_credits_button = _make_button("CREDITS", BUTTON_BLUE_TEXTURE, ICON_TROPHY_TEXTURE, 30)
	_stage.add_child(_credits_button)
	_place(_credits_button, _button_rect(2))
	_credits_button.pressed.connect(open_credits)

	_title = _make_texture(TITLE_TEXTURE)
	_stage.add_child(_title)
	_place(_title, VELOCE_SPLASH)
	_title.pivot_offset = LOGO_SPLASH.size * 0.5
	_title.modulate.a = 0.0
	_title.visible = false

	_veloce = _make_texture(VELOCE_TEXTURE)
	_stage.add_child(_veloce)
	_place(_veloce, VELOCE_SPLASH)
	_veloce.modulate.a = 0.0

	_hint = _make_label(17, SOFT)
	_hint.text = "ENTER OR TAP PLAY TO DEPLOY"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.modulate.a = 0.0
	_stage.add_child(_hint)
	_place(_hint, Rect2(0.0, 694.0, DESIGN_SIZE.x, 24.0))

	_build_overlay()


func _build_overlay() -> void:
	# The scrim covers the screen; the card sits on its own centred board.
	_dim = ColorRect.new()
	_dim.name = "Dim"
	_dim.color = Color(0.0, 0.01, 0.03, 0.78)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.visible = false
	_root.add_child(_dim)
	_fill(_dim)

	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_centre_board(_overlay)
	_overlay.visible = false
	_root.add_child(_overlay)

	_overlay_panel = NinePatchRect.new()
	_overlay_panel.texture = PANEL_TEXTURE
	_overlay_panel.patch_margin_left = 68
	_overlay_panel.patch_margin_right = 68
	_overlay_panel.patch_margin_top = 52
	_overlay_panel.patch_margin_bottom = 52
	_overlay_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_overlay_panel)
	_place(_overlay_panel, OVERLAY_PANEL)

	_overlay_title = _make_label(34, ACCENT)
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay.add_child(_overlay_title)
	_place(
		_overlay_title,
		Rect2(OVERLAY_PANEL.position.x, OVERLAY_PANEL.position.y + 34.0, OVERLAY_PANEL.size.x, 44.0)
	)

	_overlay_logo = _make_texture(VELOCE_TEXTURE)
	_overlay.add_child(_overlay_logo)
	_place(_overlay_logo, Rect2(520.0, 180.0, 240.0, 95.0))
	_overlay_logo.visible = false

	_overlay_body = _make_label(19, SOFT)
	_overlay_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay.add_child(_overlay_body)
	_place(
		_overlay_body,
		Rect2(OVERLAY_PANEL.position.x + 30.0, 282.0, OVERLAY_PANEL.size.x - 60.0, 246.0)
	)

	_back_button = _make_button("BACK", BUTTON_BLUE_TEXTURE, null, 26)
	_back_button.disabled = false
	_overlay.add_child(_back_button)
	_place(
		_back_button,
		Rect2(OVERLAY_PANEL.position.x + 160.0, OVERLAY_PANEL.end.y - 94.0, 380.0, 76.0)
	)
	_back_button.pressed.connect(close_overlay)


func _button_rect(index: int) -> Rect2:
	return Rect2(
		(DESIGN_SIZE.x - BUTTON_WIDTH) * 0.5,
		BUTTON_TOP + BUTTON_PITCH * float(index),
		BUTTON_WIDTH,
		BUTTON_HEIGHT
	)


func _make_button(text: String, frame: Texture2D, icon: Texture2D, font_size: int) -> Button:
	var button := Button.new()
	button.name = text.capitalize()
	button.text = text
	button.disabled = true
	button.modulate.a = 0.0
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", Color(0.92, 0.99, 1.0))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color(0.8, 0.95, 1.0))
	button.add_theme_color_override("font_disabled_color", Color(0.7, 0.8, 0.9, 0.85))
	button.add_theme_stylebox_override("normal", _make_style(frame, 1.0))
	button.add_theme_stylebox_override("hover", _make_style(frame, 1.22))
	button.add_theme_stylebox_override("pressed", _make_style(frame, 0.82))
	button.add_theme_stylebox_override("disabled", _make_style(frame, 0.9))
	button.add_theme_stylebox_override("focus", _make_style(frame, 1.0))
	if icon != null:
		var picture := TextureRect.new()
		picture.texture = icon
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(picture)
		picture.position = Vector2(30.0, (BUTTON_HEIGHT - 54.0) * 0.5)
		picture.size = Vector2(54.0, 54.0)
	return button


func _make_style(frame: Texture2D, brightness: float) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = frame
	style.texture_margin_left = 62.0
	style.texture_margin_right = 62.0
	style.texture_margin_top = 34.0
	style.texture_margin_bottom = 34.0
	style.set_content_margin_all(10.0)
	style.modulate_color = Color(brightness, brightness, brightness, 1.0)
	return style


func _make_texture(texture: Texture2D) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Stretches a control over the whole viewport: the veil and the overlay's scrim.
func _fill(control: Control) -> void:
	control.anchor_left = 0.0
	control.anchor_top = 0.0
	control.anchor_right = 1.0
	control.anchor_bottom = 1.0
	control.offset_left = 0.0
	control.offset_top = 0.0
	control.offset_right = 0.0
	control.offset_bottom = 0.0


## Keeps a 1280x720 board centred in the viewport. The children of that board are then
## written in plain design coordinates and still land in the middle of a 2:1 phone
## screen - which is the whole point: the canvas grows with the aspect ratio, so
## anything pinned to the left edge drifts off-centre on a wide device.
func _centre_board(board: Control) -> void:
	board.anchor_left = 0.5
	board.anchor_top = 0.5
	board.anchor_right = 0.5
	board.anchor_bottom = 0.5
	board.offset_left = -DESIGN_SIZE.x * 0.5
	board.offset_top = -DESIGN_SIZE.y * 0.5
	board.offset_right = DESIGN_SIZE.x * 0.5
	board.offset_bottom = DESIGN_SIZE.y * 0.5


func _place(control: Control, rect: Rect2) -> void:
	control.anchor_left = 0.0
	control.anchor_top = 0.0
	control.anchor_right = 0.0
	control.anchor_bottom = 0.0
	control.offset_left = rect.position.x
	control.offset_top = rect.position.y
	control.offset_right = rect.position.x + rect.size.x
	control.offset_bottom = rect.position.y + rect.size.y
