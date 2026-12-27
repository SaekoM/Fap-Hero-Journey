class_name RedLightView
extends VBoxContainer

# Red Light, Green Light's play view: the lamp, the track with the player's marker and the finish, and where the
# creator gave them, two pictures of a watcher. The rules live in RedLightGame; this view feeds it the clock and
# whether the key is held, draws the stage, and stages the ending. MiniGameScreen owns the intro and the result.
#
# The light is never a colour alone: each has its own shape and its own word (GO, READY, STOP), and each change has
# a sound. A change is one switch, never a flicker.
#
# Device (approved by the owner, 2026-11-16; MINIGAMES_DESIGN.md → "Red Light, Green Light"): a steady stroke while
# the light is green and stillness on red, whatever the player is doing, so the device says what the light says;
# it slows through an amber; a catch jolts sideways; the finish is a twist sweep and a nod. On a serial multi-axis
# device the tilt and the surge scoop with the stroke (the owner, 2026-11-18): the tilt low at the stroke's bottom
# and high at its top, the surge out one way halfway down and the other way halfway up, and both coming to rest
# with the stroke on red. The twist and the sideways axes
# are centred and still outside the jolt and the finish (a sway on green was not approved).

signal finished(score: int, headline: String)
# This game's own clock decides when it ends, so it never waits on the player for auto-advance to count.
signal waiting_changed(is_waiting: bool)

const HINT: String = "HOLD E, ENTER, SPACE OR THE MOUSE BUTTON ON GREEN. LET GO BEFORE RED"
const HOLD_KEYS: Array = [KEY_E, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
const STATUS_FONT_SIZE: int = 15
const FEEDBACK_FONT_SIZE: int = 17
const FEEDBACK_HEIGHT: float = 30.0
const FINISHED_HOLD_SECS: float = 2.2
const TIME_UP_HOLD_SECS: float = 1.3
const FINAL_STRETCH_SECS: int = 10
const FINAL_TICK_PITCH: float = 0.7
const GREEN_TICK_PITCH: float = 1.6
const AMBER_TICK_PITCH: float = 1.1
const RED_TICK_PITCH: float = 0.6
const FINISH_STING_PITCH: float = 1.2

# The stroke: steady on green, slower through an amber, and still on red.
const GREEN_HALF_CYCLE_MS: int = 600
const AMBER_HALF_CYCLE_MS: int = 1100
# While the marker moves it throws a wisp of the style's particles this often (the owner found more "a little too
# much", 2026-11-18).
const WISP_EVERY_MS: float = 500.0
const CATCH_BURST_STRENGTH: float = 0.45

var _definition: Dictionary
var _game: RedLightGame
var _device: MiniGameDevice
var _character: GameCharacterView = null  # stands outside the panel; owned by MiniGameScreen
var _style: JourneyStyle = null
var _accent: Color = Color.WHITE

var _done: bool = false
var _key_held: bool = false
var _pointer_held: bool = false
var _final_tick_second: int = -1
var _since_last_wisp_ms: float = 0.0

var _stage: RedLightStage
var _catches_label: Label
var _timer_label: Label
var _feedback: Label


func setup(
	definition: Dictionary,
	game: RedLightGame,
	device: MiniGameDevice,
	character: GameCharacterView,
	style: JourneyStyle = null
) -> void:
	_definition = definition
	_game = game
	_device = device
	_character = character
	_style = style if style != null else JourneyStyle.app_style(definition)
	_accent = _style.accent
	add_theme_constant_override("separation", 10)
	_build()
	_show_light()
	# The first light is always green, so the stroke has just started: the tilt and the surge join it here.
	_device.follow_stroke(MiniGameAxes.stroke_scoop())
	_refresh()
	waiting_changed.emit(false)


func _build() -> void:
	var status: HBoxContainer = HBoxContainer.new()
	status.alignment = BoxContainer.ALIGNMENT_CENTER
	status.add_theme_constant_override("separation", 28)
	add_child(status)
	_catches_label = _label(_style.text_dim, STATUS_FONT_SIZE)
	status.add_child(_catches_label)
	_timer_label = _label(_style.text_dim, STATUS_FONT_SIZE)
	status.add_child(_timer_label)

	_stage = RedLightStage.new()
	_stage.style = _style
	_stage.accent = _accent
	_stage.words = {
		RedLightGame.GREEN: _word("go"),
		RedLightGame.AMBER: _word("ready"),
		RedLightGame.RED: _word("stop"),
	}
	_stage.set_watcher(load_watcher(_definition.get("watcher", [])))
	add_child(_stage)

	_feedback = _label(UITheme.AMBER, FEEDBACK_FONT_SIZE)
	_feedback.custom_minimum_size = Vector2(0.0, FEEDBACK_HEIGHT)
	_feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_feedback)

	var hint: Label = _label(_style.text_dim, 13)
	hint.text = HINT
	add_child(hint)


# The watcher's two pictures: looking away for green, looking for red. Both are needed; with fewer, or one that
# can't be read, there is no watcher and the lamp alone shows the light.
static func load_watcher(paths: Array) -> Array[Texture2D]:
	var pictures: Array[Texture2D] = []
	if paths.size() < 2:
		return pictures
	for path: Variant in paths.slice(0, 2):
		var image: Image = JourneyData.load_image_smart(str(path))
		if image == null:
			return []
		pictures.append(ImageTexture.create_from_image(image))
	return pictures


# ── Playing ──────────────────────────────────────────────────────────────────


func _process(delta: float) -> void:
	if _done:
		return
	var events: Array[String] = _game.tick(delta * 1000.0, is_holding())
	for event: String in events:
		match event:
			RedLightGame.EVENT_LIGHT:
				_show_light()
			RedLightGame.EVENT_CAUGHT:
				_show_catch()
			RedLightGame.EVENT_ENDED:
				_end()
	_throw_wisps_while_moving(delta * 1000.0)
	_refresh()


func is_holding() -> bool:
	return _key_held or _pointer_held


# The marker being carried along throws a wisp of the style's particles behind it, at a steady pace.
func _throw_wisps_while_moving(delta_ms: float) -> void:
	if _done or not _game.is_moving(is_holding()):
		_since_last_wisp_ms = 0.0
		return
	_since_last_wisp_ms += delta_ms
	if _since_last_wisp_ms >= WISP_EVERY_MS:
		_since_last_wisp_ms = 0.0
		MiniGameFx.wisp(_stage, _stage.marker_point(), _style)


# E, Enter or Space held down is the hold. Returns whether it used the event.
func handle_input(event: InputEvent) -> bool:
	var key: InputEventKey = event as InputEventKey
	if key == null or key.echo or not key.keycode in HOLD_KEYS:
		return false
	_key_held = key.pressed
	return true


# So is the left mouse button, anywhere on the screen.
func handle_pointer(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT:
		_pointer_held = click.pressed


# The light has changed: its shape, its word, its sound, and what the device does.
func _show_light() -> void:
	_stage.light = _game.light
	match _game.light:
		RedLightGame.GREEN:
			UISound.dial_tick(GREEN_TICK_PITCH)
			_device.stroke_ahead(_strokes_of_this_green())
			_device.hold(0, 100, GREEN_HALF_CYCLE_MS)
		RedLightGame.AMBER:
			UISound.dial_tick(AMBER_TICK_PITCH)
			_device.hold(0, 100, AMBER_HALF_CYCLE_MS)
		RedLightGame.RED:
			UISound.wheel_tick(RED_TICK_PITCH)
			_device.rest()
	if not _game.is_frozen():
		_feedback.text = ""
	_stage.queue_redraw()


# What the stroke does through the green that has just come on, as MiniGameDevice.stroke_ahead takes it: the
# green's pace until its warning, the warning's slower pace, and then the red's stillness. A WiFi Handy gets it
# all now, so it stops on the red rather than a round trip after it.
func _strokes_of_this_green() -> Array:
	var warning_ms: float = minf(_game.warning_ms(), _game.light_left_ms())
	var strokes: Array = [[GREEN_HALF_CYCLE_MS, roundi(_game.light_left_ms() - warning_ms)]]
	if warning_ms > 0.0:
		strokes.append([AMBER_HALF_CYCLE_MS, roundi(warning_ms)])
	return strokes


func _show_catch() -> void:
	_feedback.text = _word("caught")
	UISound.dial_wrong()
	_stage.play_catch()
	MiniGameFx.burst(_stage, _stage.marker_point(), CATCH_BURST_STRENGTH, _style)
	_device.play_axis_moves(MiniGameAxes.wrong_try_jolt(_device.has_axis(MiniGameAxes.SWAY)))
	if _character != null:
		_character.show_moment("caught", MiniGameScreen.REACTION_HOLD_SECS)


func _end() -> void:
	if _done:
		return
	_done = true
	var reached_finish: bool = _game.end_reason == RedLightGame.END_FINISHED
	var headline: String = _word("finish") if reached_finish else _word("times_up")
	if reached_finish:
		UISound.win_sting(FINISH_STING_PITCH, _game.catches == 0)
		MiniGameFx.burst(_stage, _stage.marker_point(), 1.0, _style)
		MiniGameFx.show_banner(self, headline, FINISHED_HOLD_SECS, _style)
	else:
		UISound.bust_sting()
	_end_on_the_device(reached_finish)
	if _character != null:
		_character.show_moment("passed" if reached_finish else "failed")
	_feedback.text = headline
	_refresh()
	await (
		get_tree().create_timer(FINISHED_HOLD_SECS if reached_finish else TIME_UP_HOLD_SECS).timeout
	)
	if is_inside_tree():
		finished.emit(_game.score(), headline)


# The device's ending: the finish's sweep and nod and a glide home, or a plain stop when the time ran out. The nod
# uses the tilt, so the tilt and the surge stop going with the stroke first.
func _end_on_the_device(reached_finish: bool) -> void:
	if reached_finish:
		_device.stop_following_stroke()
		_device.play_axis_moves_then(MiniGameAxes.solved_flourish(), _device.ease_out)
	else:
		_device.stop()


# ── Showing it ───────────────────────────────────────────────────────────────


func _refresh() -> void:
	_stage.position_share = _game.position_share()
	_stage.holding = is_holding() and not _done
	_stage.moving = not _done and _game.is_moving(is_holding())
	_stage.queue_redraw()
	_catches_label.text = "%s  %d" % [_word("catches"), _game.catches]
	_refresh_timer()


# The time left, turning red with a steady tick over its last seconds.
func _refresh_timer() -> void:
	var seconds_left: int = ceili(_game.time_left_ms() / 1000.0)
	_timer_label.text = "%ds LEFT" % seconds_left
	if seconds_left > FINAL_STRETCH_SECS or seconds_left == _final_tick_second or _done:
		return
	if _final_tick_second < 0:
		_style.style_label(_timer_label, UITheme.DANGER, UITheme.story_font_size(STATUS_FONT_SIZE))
	_final_tick_second = seconds_left
	if seconds_left > 0:
		UISound.wheel_tick(FINAL_TICK_PITCH)


# One of this game's words: the creator's if they changed it, otherwise the app's own (MiniGameWords).
func _word(key: String) -> String:
	return MiniGameWords.word(_definition, key)


func _label(colour: Color, font_size: int) -> Label:
	var label: Label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style.style_label(label, colour, UITheme.story_font_size(font_size))
	return label


# The stage: the signal with its word, a large watcher beside it where there is one, and the track under them.
class RedLightStage:
	extends Control

	const SIZE: Vector2 = Vector2(560.0, 372.0)
	# The signal: a housing holding all three lights, the one that is on lit and the others dim.
	const HOUSING_SIZE: Vector2 = Vector2(104.0, 250.0)
	const HOUSING_TOP: float = 14.0
	const LAMP_RADIUS: float = 30.0
	const LAMP_GAP: float = 78.0  # from one lamp's centre to the next
	const LAMP_ORDER: Array[String] = [RedLightGame.RED, RedLightGame.AMBER, RedLightGame.GREEN]
	const DIM_LAMP_ALPHA: float = 0.45
	const GLOW_RINGS: int = 4
	const GLOW_STEP: float = 5.0
	const GLOW_ALPHA: float = 0.22
	const WORD_FONT_SIZE: int = 22
	const WORD_GAP: float = 30.0
	# With a watcher the signal stands to the left of it; alone, it stands in the middle.
	const HOUSING_CENTRE_X_BESIDE_WATCHER: float = 96.0
	const WATCHER_AREA: Rect2 = Rect2(184.0, 14.0, 340.0, 280.0)
	const WATCHER_BORDER: float = 2.0
	const TRACK_Y: float = 338.0
	const TRACK_INSET: float = 36.0
	const TRACK_HEIGHT: float = 8.0
	const MARKER_RADIUS: float = 13.0
	const HELD_RING_GAP: float = 5.0
	const FINISH_HEIGHT: float = 34.0
	# While the marker moves it leaves a short trail behind it, fading away from it.
	const TRAIL_DISCS: int = 4
	const TRAIL_SPACING: float = 11.0
	const TRAIL_ALPHA: float = 0.4
	const SHAKE_STEP_SECS: float = 0.05
	const SHAKE_OFFSETS: Array[float] = [-10.0, 9.0, -7.0, 5.0, -3.0, 0.0]
	const TRIANGLE_POINTS: int = 3
	const OCTAGON_POINTS: int = 8

	# The game's style; the view sets it. Until then, the app's own.
	var style: JourneyStyle = JourneyStyle.app_style()
	var accent: Color = Color.WHITE
	var light: String = RedLightGame.GREEN
	var words: Dictionary = {}  # light -> the word shown under the signal
	var position_share: float = 0.0
	var holding: bool = false
	var moving: bool = false  # the marker is being carried along the track right now
	var shake_x: float = 0.0

	var _watcher: Array[Texture2D] = []  # [looking away, looking], or empty for none

	func _init() -> void:
		custom_minimum_size = SIZE
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_watcher(pictures: Array[Texture2D]) -> void:
		_watcher = pictures

	# A catch shakes the stage, so it doesn't rest on the word or the sound alone.
	func play_catch() -> void:
		var shake: Tween = create_tween()
		for offset: float in SHAKE_OFFSETS:
			shake.tween_property(self, "shake_x", offset, SHAKE_STEP_SECS)

	# Where the player's marker is, in the stage's own space.
	func marker_point() -> Vector2:
		var left: float = TRACK_INSET
		var right: float = size.x - TRACK_INSET
		return Vector2(lerpf(left, right, position_share) + shake_x, TRACK_Y)

	func _draw() -> void:
		_draw_signal()
		_draw_watcher()
		_draw_track()

	# The colour mode's colour for `which` light, shown on the style's deep surface.
	func _colour_of(which: String) -> Color:
		match which:
			RedLightGame.GREEN:
				return style.mark_colour(UITheme.SUCCESS)
			RedLightGame.AMBER:
				return style.mark_colour(UITheme.STATUS_WARNING)
		return style.mark_colour(UITheme.DANGER)

	func _has_watcher() -> bool:
		return _watcher.size() >= 2

	func _housing_rect() -> Rect2:
		var centre_x: float = HOUSING_CENTRE_X_BESIDE_WATCHER if _has_watcher() else size.x / 2.0
		return Rect2(Vector2(centre_x - HOUSING_SIZE.x / 2.0, HOUSING_TOP), HOUSING_SIZE)

	# The housing, in the style's deep surface with its edge and its buttons' corners, and the three lights in it:
	# red at the top, the warning in the middle, green at the bottom. Then the word for the one that is on.
	func _draw_signal() -> void:
		var housing: Rect2 = _housing_rect()
		draw_style_box(StylePanel.button_box(style.edge, style.surface_deep, style), housing)
		var centre_x: float = housing.position.x + housing.size.x / 2.0
		var first_y: float = housing.position.y + housing.size.y / 2.0 - LAMP_GAP
		for index: int in LAMP_ORDER.size():
			_draw_lamp(LAMP_ORDER[index], Vector2(centre_x, first_y + LAMP_GAP * index))
		var font: Font = get_theme_font("font", "Label")
		var word: String = str(words.get(light, ""))
		var word_at: Vector2 = Vector2(
			housing.position.x - housing.size.x, housing.end.y + WORD_GAP
		)
		draw_string(
			font,
			word_at,
			word,
			HORIZONTAL_ALIGNMENT_CENTER,
			housing.size.x * 3.0,
			WORD_FONT_SIZE,
			style.text
		)

	# One light of the signal. Green is a disc, the warning a triangle and red an octagon: a shape each, so none
	# rests on its colour. The one that is on is filled and glows; the others are dim outlines of their shapes.
	func _draw_lamp(which: String, centre: Vector2) -> void:
		var colour: Color = _colour_of(which)
		if which != light:
			_draw_lamp_outline(which, centre, Color(style.text_dim, DIM_LAMP_ALPHA))
			return
		# A steady glow, never a pulse: a change of light is one switch.
		for ring: int in GLOW_RINGS:
			var spread: float = LAMP_RADIUS + GLOW_STEP * (ring + 1)
			var faint: float = GLOW_ALPHA * (1.0 - float(ring) / GLOW_RINGS)
			draw_arc(centre, spread, 0.0, TAU, 40, Color(colour, faint), GLOW_STEP, true)
		match which:
			RedLightGame.GREEN:
				# A plain fill like the other two, not the style's material: an outlined material left it hollow.
				draw_circle(centre, LAMP_RADIUS, colour)
			RedLightGame.AMBER:
				draw_colored_polygon(
					_shape(centre, LAMP_RADIUS, TRIANGLE_POINTS, -PI / 2.0), colour
				)
			_:
				draw_colored_polygon(_shape(centre, LAMP_RADIUS, OCTAGON_POINTS, PI / 8.0), colour)
		_draw_lamp_outline(which, centre, style.edge_light)

	func _draw_lamp_outline(which: String, centre: Vector2, colour: Color) -> void:
		if which == RedLightGame.GREEN:
			draw_arc(centre, LAMP_RADIUS, 0.0, TAU, 40, colour, 2.0, true)
			return
		var points: int = TRIANGLE_POINTS if which == RedLightGame.AMBER else OCTAGON_POINTS
		var turned: float = -PI / 2.0 if which == RedLightGame.AMBER else PI / 8.0
		var corners: PackedVector2Array = _shape(centre, LAMP_RADIUS, points, turned)
		corners.append(corners[0])  # close the loop
		draw_polyline(corners, colour, 2.0, true)

	# A regular shape of `points` corners around `centre`, its first corner at `turned`.
	func _shape(centre: Vector2, radius: float, points: int, turned: float) -> PackedVector2Array:
		var corners: PackedVector2Array = PackedVector2Array()
		for index: int in points:
			corners.append(centre + Vector2.from_angle(turned + TAU * index / points) * radius)
		return corners

	# The watcher, large beside the signal: looking away while the light is green or a warning, and looking on
	# red. Framed in the style's edge, which turns to the light's colour on red so the look is felt.
	func _draw_watcher() -> void:
		if not _has_watcher():
			return
		var looking: bool = light == RedLightGame.RED
		var picture: Texture2D = _watcher[1] if looking else _watcher[0]
		var shown: Rect2 = MiniGameDraw.centre_crop(picture.get_size(), WATCHER_AREA.size)
		draw_texture_rect_region(picture, WATCHER_AREA, shown)
		var frame: Color = _colour_of(RedLightGame.RED) if looking else style.edge
		draw_rect(WATCHER_AREA, frame, false, WATCHER_BORDER)

	func _draw_track() -> void:
		var left: float = TRACK_INSET
		var right: float = size.x - TRACK_INSET
		var track: Rect2 = Rect2(left, TRACK_Y - TRACK_HEIGHT / 2.0, right - left, TRACK_HEIGHT)
		draw_rect(track, style.surface_deep)
		draw_rect(track, style.edge_light, false, 1.0)
		var covered: Rect2 = Rect2(
			track.position, Vector2(track.size.x * position_share, TRACK_HEIGHT)
		)
		draw_rect(covered, accent)
		# The finish: a post with a flag, so it reads as the place to reach without its colour.
		var post_top: Vector2 = Vector2(right, TRACK_Y - FINISH_HEIGHT)
		draw_line(Vector2(right, TRACK_Y + TRACK_HEIGHT), post_top, style.text, 2.0)
		draw_colored_polygon(
			PackedVector2Array(
				[post_top, post_top + Vector2(-18.0, 7.0), post_top + Vector2(0.0, 14.0)]
			),
			style.text
		)
		var marker: Vector2 = marker_point()
		if moving:
			_draw_trail(marker, left)
		MiniGameDraw.disc(self, marker, MARKER_RADIUS, accent, style)
		if holding:
			draw_arc(marker, MARKER_RADIUS + HELD_RING_GAP, 0.0, TAU, 32, accent, 2.0, true)

	# Smaller, fainter discs behind the marker, back along the way it came, never behind the start.
	func _draw_trail(marker: Vector2, track_left: float) -> void:
		for index: int in TRAIL_DISCS:
			var behind: float = TRAIL_SPACING * (index + 1)
			if marker.x - behind < track_left:
				return
			var fade: float = 1.0 - float(index + 1) / (TRAIL_DISCS + 1)
			var radius: float = MARKER_RADIUS * (0.35 + 0.5 * fade)
			draw_circle(marker - Vector2(behind, 0.0), radius, Color(accent, TRAIL_ALPHA * fade))
