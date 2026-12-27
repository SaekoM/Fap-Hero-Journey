class_name BootIntro
extends Control

# The opening, played once per launch over the main menu. It starts on the same still the engine shows
# while it starts (the glowing fork), so the two read as one: the gem closes round the fork and the title
# fades in. Then the gem drops onto a script line and rides it, the view following it past each action
# as a player follows a funscript. The strokes calm down, the view pulls back, and the line turns out to
# be the menu's own route: the gem stops on START as the menu appears around it. Any key or click skips it.
#
# The menu's route is hidden while this plays, because the ride draws the route and its gem itself. It is
# shown again the moment the opening leaves, in the very place the ride left it.

signal finished

const STILL_PATH: String = "res://assets/brand/boot_splash.png"
const BIG_GEM_PATH: String = "res://assets/brand/boot_gem.png"
const TITLE_TEXT: String = "FAP HERO JOURNEY"

# The boot still is laid out for this frame, whatever size its picture is; the gem and the title are
# placed in the same frame.
const FRAME_SIZE: Vector2 = Vector2(1920, 1080)
const TITLE_CENTRE_Y: float = 720.0
const MARK_CENTRE: Vector2 = Vector2(960, 450)  # where the boot still puts the fork
const BOOT_GEM_SIZE: float = 380.0  # the gem that closes round that fork
const GEM_START_SCALE: float = 0.8  # the gem grows from this to full size as it closes on the fork
const GEM_OVERSHOOT: float = 1.70158  # how far past full size it swells before it settles
const TITLE_FONT_SIZE: float = 46.0
const TITLE_LETTER_SPACING: int = 10

# When each step runs, in seconds from the start: (from, to).
const GEM_SHOWS_SECS: Vector2 = Vector2(0.25, 0.85)
const TITLE_SHOWS_SECS: Vector2 = Vector2(0.85, 1.35)
const TITLE_GOES_SECS: Vector2 = Vector2(1.65, 1.95)  # the title and the fork's glow
const GEM_TO_LINE_SECS: Vector2 = Vector2(1.75, 2.3)  # the gem shrinks onto the script as the script appears
const RIDE_SECS: Vector2 = Vector2(2.0, 4.25)
const PULL_BACK_SECS: Vector2 = Vector2(3.45, 4.4)  # the view leaves the gem for the whole menu
const MENU_SHOWS_SECS: Vector2 = Vector2(3.85, 4.5)  # the black lifts off the menu; the opening ends with it
const SKIP_LEAVE_SECS: float = 0.15

# The script the gem rides before it reaches the route. Lengths are for a window 1080 tall, measured
# leftwards from the point the route enters the screen at, and scale with the menu.
const SCRIPT_SEED: int = 23  # the same script at every launch
const SCRIPT_LENGTH: float = 1640.0
const SCRIPT_ENDS_BEFORE_ROUTE: float = 80.0
const GEM_STARTS_BEFORE_ROUTE: float = 1540.0
const STROKE_HEIGHT: float = 124.0  # the tallest stroke, up or down from the route's height
const SHORTEST_STROKE_SHARE: float = 0.5
const STROKES_CALM_OVER: float = 660.0  # strokes shrink to nothing over this last stretch, into the route
const QUICK_STROKE_SHARE: float = 0.3
const QUICK_STROKE_RUN: Vector2 = Vector2(60, 92)  # shortest and longest
const SLOW_STROKE_RUN: Vector2 = Vector2(104, 196)

# The ride.
const STEADY_RIDE_SHARE: float = 0.35  # this much of the ride is at an even speed; the rest eases in and out
const FOLLOW_ZOOM: float = 1.7  # how close the view is while it follows the gem
const LOOK_AHEAD: float = 220.0  # the view looks this far ahead of the gem
const VIEW_ABOVE_ROUTE: float = 68.0
const TIME_MARK_EVERY: float = 180.0  # faint upright lines the script passes, so its speed can be felt
const TIME_MARK_ALPHA: float = 0.1
const TIME_MARK_REACH: float = 4000.0
const ACTION_RADIUS: float = 7.0
const ACTION_FLASH_GROWTH: float = 4.5
const ACTION_FLASH_RUN: float = 180.0  # an action stays lit until the gem is this far past it
const ACTION_HALO_SIZE: float = 2.6  # the flash's soft ring, in action radii
const ACTION_HALO_ALPHA: float = 0.25

var _route: MenuRoute = null
var _black: ColorRect = null
var _still: TextureRect = null
var _ride: Control = null  # the script, the route and the gem are drawn on this
var _title: Label = null
var _gem: Texture2D = null  # the menu's own gem, which the ride ends on
var _big_gem: Texture2D = null  # the same gem with more detail, for while it is shown large
var _script: PackedVector2Array = PackedVector2Array()  # each action, as an offset from the route's entry
var _clock: float = 0.0
var _actions_sounded: int = -1  # how many actions have had their note; -1 until the ride starts
var _has_arrived: bool = false
var _leaving: bool = false


# The menu's route, which the script leads into. Given before the opening enters the tree.
func ride_into(route: MenuRoute) -> void:
	_route = route


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_black = ColorRect.new()
	_black.color = Color.BLACK
	_still = _make_still()
	_ride = Control.new()
	_ride.draw.connect(_draw_ride)
	_title = _make_title()
	for layer: Control in [_black, _still, _ride, _title]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(layer)
	for whole_screen: Control in [_black, _still, _ride]:
		whole_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if ResourceLoader.exists(MenuRoute.GEM_PATH):
		_gem = load(MenuRoute.GEM_PATH)
	if ResourceLoader.exists(BIG_GEM_PATH):
		_big_gem = load(BIG_GEM_PATH)
	_script = _make_script()
	_route.visible = false
	resized.connect(_place_title)
	_place_title()
	_show_the_moment()


func _input(event: InputEvent) -> void:
	var pressed_something: bool = (
		(
			event is InputEventKey
			or event is InputEventMouseButton
			or event is InputEventJoypadButton
		)
		and event.is_pressed()
	)
	if pressed_something:
		get_viewport().set_input_as_handled()
		_leave(SKIP_LEAVE_SECS)


func _process(delta: float) -> void:
	if _leaving:
		return
	_clock += delta
	_show_the_moment()
	_sound_the_ride()
	if _clock >= MENU_SHOWS_SECS.y:
		_leave(0.0)


# The still the engine shows while it starts, shown as the engine shows it: whole, centred, scaled to fit.
func _make_still() -> TextureRect:
	var picture: TextureRect = TextureRect.new()
	if ResourceLoader.exists(STILL_PATH):
		picture.texture = load(STILL_PATH)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return picture


func _make_title() -> Label:
	var title: Label = Label.new()
	title.text = TITLE_TEXT
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", BrandFont.of(BrandFont.WEIGHT_BOLD, TITLE_LETTER_SPACING))
	title.add_theme_color_override("font_color", Color.WHITE)
	title.modulate.a = 0.0
	return title


# A funscript-like run of actions: strokes up and down from the route's height at uneven beats, some
# quick and some slow, growing calmer towards the route. Each is an offset from the route's entry.
func _make_script() -> PackedVector2Array:
	var dice: RandomNumberGenerator = RandomNumberGenerator.new()
	dice.seed = SCRIPT_SEED
	var actions: PackedVector2Array = PackedVector2Array()
	var before_route: float = SCRIPT_LENGTH
	var is_up: bool = true
	while before_route > SCRIPT_ENDS_BEFORE_ROUTE:
		var calm: float = clampf(before_route / STROKES_CALM_OVER, 0.0, 1.0)
		var height: float = STROKE_HEIGHT * dice.randf_range(SHORTEST_STROKE_SHARE, 1.0) * calm
		actions.append(Vector2(-before_route, -height if is_up else height))
		var run: Vector2 = (
			QUICK_STROKE_RUN if dice.randf() < QUICK_STROKE_SHARE else SLOW_STROKE_RUN
		)
		before_route -= dice.randf_range(run.x, run.y)
		is_up = not is_up
	return actions


# How big the boot still is drawn in this window.
func _frame_scale() -> float:
	return minf(size.x / FRAME_SIZE.x, size.y / FRAME_SIZE.y)


# Where a point of the boot still's frame is in this window.
func _place_in_window(frame_point: Vector2) -> Vector2:
	return (size - FRAME_SIZE * _frame_scale()) / 2.0 + frame_point * _frame_scale()


# Keeps the title under the fork at any window size: the still scales to fit, and so does the title.
func _place_title() -> void:
	_title.add_theme_font_size_override(
		"font_size", maxi(12, roundi(TITLE_FONT_SIZE * _frame_scale()))
	)
	_title.reset_size()
	_title.size.x = size.x
	_title.position = Vector2(
		0.0, _place_in_window(Vector2(0.0, TITLE_CENTRE_Y)).y - _title.size.y / 2.0
	)


# How far through a step the opening is, 0..1. `secs` is the step's (from, to).
func _part(secs: Vector2) -> float:
	return clampf(inverse_lerp(secs.x, secs.y, _clock), 0.0, 1.0)


# The same, starting and stopping gently.
func _eased_part(secs: Vector2) -> float:
	return smoothstep(0.0, 1.0, _part(secs))


# Sets every layer to how it looks at this moment of the opening.
func _show_the_moment() -> void:
	_black.color.a = 1.0 - _part(MENU_SHOWS_SECS) ** 2.0  # slowly at first: the view is still pulling back
	_still.modulate.a = 1.0 - _part(TITLE_GOES_SECS)
	_title.modulate.a = _eased_part(TITLE_SHOWS_SECS) * (1.0 - _part(TITLE_GOES_SECS))
	_ride.queue_redraw()


# ---------------------------------------------------------------------------
# The ride
# ---------------------------------------------------------------------------


# The script's actions, where they are in this window.
func _action_points() -> PackedVector2Array:
	var entry: Vector2 = _route.path_points[0]
	var points: PackedVector2Array = PackedVector2Array()
	for offset: Vector2 in _script:
		points.append(entry + offset * _route.ui_scale)
	return points


# How far along the screen the gem is: from its start on the script to the route's first stop, START.
func _gem_x() -> float:
	var rode: float = _part(RIDE_SECS)
	var along: float = (
		STEADY_RIDE_SHARE * rode + (1.0 - STEADY_RIDE_SHARE) * smoothstep(0.0, 1.0, rode)
	)
	var from: float = _route.path_points[0].x - GEM_STARTS_BEFORE_ROUTE * _route.ui_scale
	return lerpf(from, _route.path_points[1].x, along)


# The height of `line` at `x`. The line runs left to right.
func _height_at(line: PackedVector2Array, x: float) -> float:
	for index: int in range(1, line.size()):
		if line[index].x >= x:
			var before: Vector2 = line[index - 1]
			var run: float = line[index].x - before.x
			if run <= 0.0:
				return line[index].y
			return lerpf(before.y, line[index].y, clampf((x - before.x) / run, 0.0, 1.0))
	return line[line.size() - 1].y


func _draw_ride() -> void:
	if _route.path_points.size() < 3:
		return
	var menu_scale: float = _route.ui_scale
	var on_line: float = _eased_part(GEM_TO_LINE_SECS)
	var follow: float = 1.0 - _eased_part(PULL_BACK_SECS)
	var zoom: float = lerpf(1.0, FOLLOW_ZOOM, follow)
	var actions: PackedVector2Array = _action_points()
	var line: PackedVector2Array = actions + _route.whole_line()
	var gem: Vector2 = Vector2(_gem_x(), _height_at(line, _gem_x()))
	var followed: Vector2 = Vector2(
		gem.x + LOOK_AHEAD * menu_scale, _route.path_points[0].y - VIEW_ABOVE_ROUTE * menu_scale
	)
	var view_centre: Vector2 = (size / 2.0).lerp(followed, follow)
	if on_line > 0.0:
		_ride.draw_set_transform(size / 2.0 - view_centre * zoom, 0.0, Vector2.ONE * zoom)
		_draw_time_marks(view_centre.x, zoom, on_line * follow)
		_draw_line(line, gem, on_line)
		_draw_actions(actions, gem.x, on_line)
		_route.draw_stops_on(_ride, on_line)
		_ride.draw_set_transform(Vector2.ZERO)
	var gem_on_screen: Vector2 = (gem - view_centre) * zoom + size / 2.0
	_draw_gem(
		_place_in_window(MARK_CENTRE).lerp(gem_on_screen, on_line),
		lerpf(_boot_gem_size(), MenuRoute.GEM_SIZE * menu_scale * zoom, on_line)
	)


func _draw_time_marks(view_x: float, zoom: float, alpha: float) -> void:
	var gap: float = TIME_MARK_EVERY * _route.ui_scale
	var half_view: float = size.x / 2.0 / zoom
	var colour: Color = Color(UITheme.PURPLE_BRIGHT, TIME_MARK_ALPHA * alpha)
	var mark_x: float = floorf((view_x - half_view) / gap) * gap
	while mark_x < view_x + half_view:
		_ride.draw_line(
			Vector2(mark_x, -TIME_MARK_REACH), Vector2(mark_x, TIME_MARK_REACH), colour, 1.0
		)
		mark_x += gap


# The whole line dim, and the part the gem has passed lit, brightest at the gem: as the menu's route is.
func _draw_line(line: PackedVector2Array, gem: Vector2, alpha: float) -> void:
	var menu_scale: float = _route.ui_scale
	_ride.draw_polyline(
		line, Color(MenuRoute.UNLIT_LINE, alpha), MenuRoute.LINE_WIDTH * menu_scale, true
	)
	var glow_run: float = _route.path_points[1].x - _route.path_points[0].x
	var lit: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in line:
		if point.x >= gem.x:
			break
		lit.append(point)
	lit.append(gem)
	if lit.size() < 2:
		return
	var lit_colours: PackedColorArray = PackedColorArray()
	for point: Vector2 in lit:
		var brightness: float = 1.0 - clampf((gem.x - point.x) / glow_run, 0.0, 1.0)
		lit_colours.append(Color(UITheme.PURPLE_MID.lerp(UITheme.MAGENTA, brightness), alpha))
	_ride.draw_polyline_colors(lit, lit_colours, MenuRoute.LIT_LINE_WIDTH * menu_scale, true)


# The script's actions as dots. One the gem has just passed flashes, then stays lit.
func _draw_actions(actions: PackedVector2Array, gem_x: float, alpha: float) -> void:
	var menu_scale: float = _route.ui_scale
	var passed_colour: Color = UITheme.MAGENTA.lerp(Color.WHITE, 0.45)
	for action: Vector2 in actions:
		var is_passed: bool = action.x <= gem_x
		var flash: float = 0.0
		if is_passed and _clock >= RIDE_SECS.x:
			flash = 1.0 - clampf((gem_x - action.x) / (ACTION_FLASH_RUN * menu_scale), 0.0, 1.0)
		var radius: float = (ACTION_RADIUS + ACTION_FLASH_GROWTH * flash) * menu_scale
		if flash > 0.0:
			_ride.draw_circle(
				action,
				radius * ACTION_HALO_SIZE,
				Color(UITheme.MAGENTA, ACTION_HALO_ALPHA * flash * alpha),
				true,
				-1.0,
				true
			)
		var colour: Color = passed_colour if is_passed else UITheme.PURPLE_BRIGHT
		_ride.draw_circle(action, radius, Color(colour, alpha), true, -1.0, true)


# The gem as the boot shows it: fading in round the fork, swelling a little past its size and settling.
func _boot_gem_size() -> float:
	var to_go: float = _part(GEM_SHOWS_SECS) - 1.0
	var swell: float = (
		1.0 + (GEM_OVERSHOOT + 1.0) * to_go * to_go * to_go + GEM_OVERSHOOT * to_go * to_go
	)
	return BOOT_GEM_SIZE * _frame_scale() * lerpf(GEM_START_SCALE, 1.0, swell)


func _draw_gem(centre: Vector2, gem_size: float) -> void:
	var gem: Texture2D = _gem_for(gem_size)
	if gem == null:
		return
	var box: Rect2 = Rect2(centre - Vector2.ONE * gem_size / 2.0, Vector2.ONE * gem_size)
	_ride.draw_texture_rect(gem, box, false, Color(1.0, 1.0, 1.0, _part(GEM_SHOWS_SECS)))


# The menu's gem is a small picture and would blur when shown larger than it is, so the opening uses
# the big one for as long as the gem is larger than that.
func _gem_for(gem_size: float) -> Texture2D:
	if _big_gem != null and (_gem == null or gem_size > _gem.get_width()):
		return _big_gem
	return _gem


# The opening's music: a boom as the ride begins, a bass note as the gem passes each action, climbing the
# scale as it goes, and a chord as it lands on START.
func _sound_the_ride() -> void:
	if _clock < RIDE_SECS.x or _has_arrived or _route.path_points.size() < 3:
		return
	var actions: PackedVector2Array = _action_points()
	var gem_x: float = _gem_x()
	var passed: int = 0
	for action: Vector2 in actions:
		if action.x <= gem_x:
			passed += 1
	if _actions_sounded < 0:
		_actions_sounded = passed  # the ones behind the gem where it starts make no sound
		UISound.opening_drop()
	elif passed > _actions_sounded:
		_actions_sounded = passed
		UISound.opening_note(float(passed - 1) / float(actions.size()))
	if _part(RIDE_SECS) >= 1.0:
		_has_arrived = true
		UISound.opening_arrive()


# ---------------------------------------------------------------------------
# Leaving
# ---------------------------------------------------------------------------


# Hands the route back to the menu, fades whatever is still showing and reports the end, once.
func _leave(fade_secs: float) -> void:
	if _leaving:
		return
	_leaving = true
	_route.visible = true
	if fade_secs <= 0.0:
		_finish()
		return
	var fade: Tween = create_tween()
	fade.tween_property(self, "modulate:a", 0.0, fade_secs)
	fade.tween_callback(_finish)


func _finish() -> void:
	finished.emit()
	queue_free()
