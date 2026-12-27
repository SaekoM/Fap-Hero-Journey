class_name EchoGameView
extends TurnGameView

# Echo's play view: a pad pulses and sounds on each beat of a rhythm, then the player taps it back on one key. The
# rules live in EchoGame, and the lamps, the meter and the ending in TurnGameView.
#
# A tap is clocked the moment its key or click arrives, not on the next frame, and only the gaps between taps are
# scored. With the sound off the pad's pulse alone carries the rhythm.
#
# The node's music drops low while a rhythm plays and while the player taps it back, and comes back between rounds.
#
# Device (the owner's, 2026-11-16; MINIGAMES_DESIGN.md → "Device"): a note is the bottom of a stroke. Between two
# notes the stroke rises for half the gap and falls for the other half, as a scripted video's strokes do, and a
# longer gap is a longer stroke; the lead-in is the first note's. The twist flicks on each beat, to alternate sides.
# Each of the player's own taps begins the stroke for the gap the rhythm has next, so a tap in time lands as it
# reaches the bottom; nothing moves until they tap, and the last tap begins none. A WiFi Handy gets a rhythm as one
# script, and can't answer a single tap in time, so on one the player's own taps aren't felt.

enum Step { LEAD_IN, LISTENING, READY, ECHOING, SCORED }

const REPLAY_KEY: Key = KEY_R
const BEAT_PITCH: float = 1.0
const TAP_PITCH: float = 1.5

var _step: int = Step.LEAD_IN
var _step_began_ms: int = 0  # on the same clock taps are read from
var _beats_played: int = 0
var _first_tap_ms: int = 0  # when the player's first tap of this round was clocked
var _music_is_low: bool = false
var _pad: EchoPad


func _build_stage() -> TurnStage:
	_pad = EchoPad.new()
	return _pad


func _hint_text() -> String:
	return "TAP WITH E, ENTER OR A CLICK"


func _turn_moment(on_target: bool) -> String:
	return "in_time" if on_target else "off"


func _dead_on_word(_accuracy: float) -> String:
	return _word("in_time")


# Closed partway through a round, the music must not be left low.
func _exit_tree() -> void:
	_set_music_low(false)


# Only undoes its own lowering: a retry's new view lowers the music before the old view has left the tree.
func _set_music_low(low: bool) -> void:
	if low == _music_is_low:
		return
	_music_is_low = low
	if low:
		SettingMusic.duck()
	else:
		SettingMusic.unduck()


# ── One round ────────────────────────────────────────────────────────────────


func _begin_turn() -> void:
	super()
	# Nothing to answer while the rhythm plays, so auto-advance waits until the player may tap.
	waiting_changed.emit(false)


func _on_turn_starting() -> void:
	var echo_game: EchoGame = _game
	_pad.set_rhythm(echo_game.current_rhythm())
	_device.rest()
	_set_music_low(true)
	_begin_lead_in()


# A breath, then the rhythm. Also how a replay begins.
func _begin_lead_in() -> void:
	var echo_game: EchoGame = _game
	_step = Step.LEAD_IN
	_step_began_ms = Time.get_ticks_msec()
	_beats_played = 0
	_pad.beats_shown = 0
	_feedback.text = _word("listen")
	_hint.text = _hint_text()
	# The whole rhythm at once, so a device that takes scripts can keep time with it; and from here, so the first
	# note has the lead-in to stroke in.
	_device.play_notes(_times_after_lead_in(echo_game.current_rhythm()))


# `rhythm`'s times counted from the start of the lead-in before it.
func _times_after_lead_in(rhythm: Array) -> Array:
	var times: Array = []
	for time_ms: int in rhythm:
		times.append(EchoGame.LEAD_IN_MS + time_ms)
	return times


func _play_tick(_delta: float) -> void:
	var echo_game: EchoGame = _game
	var now_ms: int = Time.get_ticks_msec()
	match _step:
		Step.LEAD_IN:
			if now_ms - _step_began_ms >= EchoGame.LEAD_IN_MS:
				# From when the lead-in ended, not this frame, to stay in time with the device.
				_begin_listening(_step_began_ms + EchoGame.LEAD_IN_MS)
		Step.LISTENING:
			_play_beats_until(echo_game, now_ms - _step_began_ms)
		Step.ECHOING:
			if now_ms - echo_game.last_tap_ms() > echo_game.echo_timeout_ms():
				echo_game.end_echo()
				_land_round(echo_game)


func _begin_listening(began_ms: int) -> void:
	_step = Step.LISTENING
	_step_began_ms = began_ms


# Pulses and sounds every beat due by `listened_ms` into the rhythm, and hands over to the player once it is over.
func _play_beats_until(echo_game: EchoGame, listened_ms: int) -> void:
	var rhythm: Array = echo_game.current_rhythm()
	while _beats_played < rhythm.size() and int(rhythm[_beats_played]) <= listened_ms:
		_pad.pulse_for_beat()
		_pad.beats_shown = _beats_played + 1
		UISound.echo_beat(BEAT_PITCH)
		_device.play_axis_moves(MiniGameAxes.beat_flick(_beats_played))
		_beats_played += 1
	if _beats_played >= rhythm.size() and listened_ms >= int(rhythm[-1]) + EchoGame.AFTER_RHYTHM_MS:
		_begin_ready(echo_game)


# The rhythm is over: the player taps whenever they like, or hears it again while a replay is left.
func _begin_ready(echo_game: EchoGame) -> void:
	_step = Step.READY
	_pad.beats_shown = (
		echo_game.current_rhythm().size() if bool(_definition["knobs"]["show_rhythm"]) else 0
	)
	_feedback.text = _word("your_turn")
	_hint.text = _hint_text()
	if echo_game.replays_left > 0:
		_hint.text += "   ·   R PLAYS IT AGAIN (%d LEFT)" % echo_game.replays_left
	waiting_changed.emit(true)


# The game stood still for a while (Options was open), but a rhythm is kept by the clock on the wall. One that
# was playing is played again from its lead-in; an echo the player had begun is dropped, and theirs to begin
# again. Neither costs a replay.
func resume_after_a_break() -> void:
	if _state != State.PLAYING:
		return
	var echo_game: EchoGame = _game
	if _step == Step.LEAD_IN or _step == Step.LISTENING:
		_begin_lead_in()
	elif _step == Step.ECHOING:
		echo_game.forget_the_echo()
		_begin_ready(echo_game)


func _replay() -> void:
	var echo_game: EchoGame = _game
	if _state != State.PLAYING or _step != Step.READY or not echo_game.use_replay():
		return
	waiting_changed.emit(false)
	_begin_lead_in()


func _on_press_in_play() -> void:
	_tap_at(Time.get_ticks_msec())


# One of the player's taps, clocked at `at_ms`. The first begins the echo, and the rhythm's last ends the round.
func _tap_at(at_ms: int) -> void:
	if _step != Step.READY and _step != Step.ECHOING:
		return
	var echo_game: EchoGame = _game
	if _step == Step.READY:
		_step = Step.ECHOING
		_hint.text = _hint_text()
		waiting_changed.emit(false)
	var tap_number: int = echo_game.taps_made()
	if tap_number == 0:
		_first_tap_ms = at_ms
	_pad.add_tap(at_ms - _first_tap_ms)
	UISound.echo_beat(TAP_PITCH)
	_feel_tap(echo_game.current_rhythm(), tap_number)
	if echo_game.tap(at_ms):
		_land_round(echo_game)


# The player's tap number `tap_number`, counted from 0, on the device: the flick, and the stroke for the gap
# `rhythm` has next, up for half of it and down for the rest. The last tap has no gap after it, and begins none.
func _feel_tap(rhythm: Array, tap_number: int) -> void:
	_device.play_axis_moves(MiniGameAxes.beat_flick(tap_number))
	if tap_number + 1 >= rhythm.size():
		return
	var gap_ms: int = int(rhythm[tap_number + 1]) - int(rhythm[tap_number])
	var rise_ms: int = HandyPoints.rise_ms_in(gap_ms)
	_device.stroke_once(HandyPoints.note_height(rise_ms), rise_ms, gap_ms - rise_ms)


func _land_round(echo_game: EchoGame) -> void:
	_step = Step.SCORED
	_set_music_low(false)
	_pad.show_result(echo_game.last_taps, echo_game.last_gap_accuracies)
	var accuracy: float = echo_game.accuracies[-1]
	_land_turn(accuracy, _word("close") if accuracy > 0.0 else _word("off"), accuracy > 0.0)


# ── Input ────────────────────────────────────────────────────────────────────


# R plays the rhythm again; E, Enter and a click are the tap (TurnGameView). Returns whether it used the event.
func handle_input(event: InputEvent) -> bool:
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == REPLAY_KEY:
		_replay()
		return true
	return super(event)


# A click is a tap only on the pad: anywhere else on the screen it is nothing.
func handle_pointer(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.pressed and not _pad.is_on_the_pad(click.global_position):
		return
	super(event)


# The pad, and under it a strip with the rhythm's beats on one row and the player's taps on the row below. The
# rhythm's beats are diamonds and the player's taps are discs, so the rows never rest on colour.
class EchoPad:
	extends TurnStage

	const PAD_RADIUS: float = 46.0
	const PAD_PULSE_GROWTH: float = 12.0
	const PAD_CLICK_ROOM: float = 10.0
	const PAD_RING_WIDTH: float = 3.0
	const PAD_REST_ALPHA: float = 0.25
	const PULSE_SECS: float = 0.2
	const PAD_ROOM: float = 132.0
	const STRIP_HEIGHT: float = 44.0
	const STRIP_INSET: float = 18.0
	const MARK_SIZE: float = 6.0
	# The strip is at least this long, so a short rhythm's marks don't spread right across it.
	const SHORTEST_STRIP_MS: int = 2000
	const STRIP_TAIL_MS: int = 300

	var beats_shown: int = 0  # how many of the rhythm's beats are marked on the strip
	var pulse: float = 0.0  # 1 as a beat or tap lands, back to 0
	var pulse_is_tap: bool = false

	var _rhythm: Array = []
	var _taps: Array = []  # the player's, the first at 0
	var _gap_accuracies: Array = []  # once the round is scored

	func _init() -> void:
		super()
		custom_minimum_size = Vector2(0.0, PAD_ROOM + STRIP_HEIGHT)

	# A new round's rhythm: nothing marked yet, and no taps.
	func set_rhythm(rhythm: Array) -> void:
		_rhythm = rhythm
		_taps = []
		_gap_accuracies = []
		beats_shown = 0
		pulse = 0.0

	func pulse_for_beat() -> void:
		_pulse(false)

	func add_tap(since_first_ms: int) -> void:
		_taps.append(since_first_ms)
		_pulse(true)

	# The round is scored: every beat is marked, above the taps as they were made.
	func show_result(taps: Array, gap_accuracies: Array) -> void:
		_taps = taps
		_gap_accuracies = gap_accuracies
		beats_shown = _rhythm.size()

	func impact_point() -> Vector2:
		return Vector2(size.x / 2.0, PAD_ROOM / 2.0)

	func _pulse(is_tap: bool) -> void:
		pulse_is_tap = is_tap
		pulse = 1.0
		create_tween().tween_property(self, "pulse", 0.0, PULSE_SECS).set_ease(Tween.EASE_OUT)

	# Whether `screen_point` is on the pad, with a little room round it for a hurried click.
	func is_on_the_pad(screen_point: Vector2) -> bool:
		var point: Vector2 = get_global_transform().affine_inverse() * screen_point
		return point.distance_to(impact_point()) <= PAD_RADIUS + PAD_PULSE_GROWTH + PAD_CLICK_ROOM

	func _draw() -> void:
		draw_set_transform(Vector2(shake_x, 0.0))
		_draw_pad()
		_draw_strip()
		_draw_ripple()

	# A beat swells the pad's ring; a tap fills the pad. Each is told apart by shape as well as colour.
	func _draw_pad() -> void:
		var centre: Vector2 = impact_point()
		var radius: float = PAD_RADIUS + PAD_PULSE_GROWTH * pulse
		var tap_fill: float = pulse if pulse_is_tap else 0.0
		var fill: Color = Color(style.glow, lerpf(PAD_REST_ALPHA, 1.0, tap_fill))
		MiniGameDraw.disc(self, centre, PAD_RADIUS, fill, style)
		var ring: Color = style.mark_colour(UITheme.DANGER) if missed else accent
		draw_arc(centre, radius, 0.0, TAU, 48, ring, PAD_RING_WIDTH + 3.0 * pulse, true)
		if flash > 0.0:
			draw_circle(centre, PAD_RADIUS, Color(Color.WHITE, flash * 0.6))

	func _draw_strip() -> void:
		var strip: Rect2 = Rect2(STRIP_INSET, PAD_ROOM, size.x - 2.0 * STRIP_INSET, STRIP_HEIGHT)
		MiniGameDraw.well(self, strip, style)
		MiniGameDraw.well_edge(self, strip, style)
		var beats_y: float = strip.position.y + strip.size.y * 0.3
		var taps_y: float = strip.position.y + strip.size.y * 0.7
		for index: int in mini(beats_shown, _rhythm.size()):
			_draw_diamond(Vector2(_strip_x(strip, int(_rhythm[index])), beats_y), accent)
		for index: int in _taps.size():
			var colour: Color = style.mark_colour(Color.WHITE)
			# A tap whose gap scored nothing is faded and crossed.
			var missed_gap: bool = (
				index > 0
				and index - 1 < _gap_accuracies.size()
				and _gap_accuracies[index - 1] <= 0.0
			)
			var at: Vector2 = Vector2(_strip_x(strip, int(_taps[index])), taps_y)
			if missed_gap:
				colour = style.mark_colour(UITheme.DANGER)
				draw_line(
					at - Vector2(MARK_SIZE, MARK_SIZE),
					at + Vector2(MARK_SIZE, MARK_SIZE),
					colour,
					2.0
				)
				draw_line(
					at - Vector2(MARK_SIZE, -MARK_SIZE),
					at + Vector2(MARK_SIZE, -MARK_SIZE),
					colour,
					2.0
				)
			else:
				draw_circle(at, MARK_SIZE * 0.8, colour)

	# Where `time_ms` falls along the strip, which spans the rhythm, or the player's taps if they ran longer.
	func _strip_x(strip: Rect2, time_ms: int) -> float:
		var span_ms: int = maxi(
			SHORTEST_STRIP_MS, int(_rhythm[-1]) if not _rhythm.is_empty() else 0
		)
		if not _taps.is_empty():
			span_ms = maxi(span_ms, int(_taps[-1]))
		var usable: float = strip.size.x - 4.0 * MARK_SIZE
		var along: float = float(time_ms) / (span_ms + STRIP_TAIL_MS)
		return strip.position.x + 2.0 * MARK_SIZE + usable * clampf(along, 0.0, 1.0)

	func _draw_diamond(at: Vector2, colour: Color) -> void:
		draw_colored_polygon(
			PackedVector2Array(
				[
					at + Vector2(0.0, -MARK_SIZE),
					at + Vector2(MARK_SIZE, 0.0),
					at + Vector2(0.0, MARK_SIZE),
					at + Vector2(-MARK_SIZE, 0.0),
				]
			),
			colour
		)
