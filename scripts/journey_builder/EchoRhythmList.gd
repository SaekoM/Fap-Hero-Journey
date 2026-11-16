class_name EchoRhythmList
extends VBoxContainer

# The rhythms an Echo game's creator taps in: a list of up to ten, one per round, each shown as marks on a strip
# that can be played back, recorded again or removed. Recording is RECORD, tap, STOP.
#
# It edits `knobs["rhythms"]` in place and reports each change, so the editor can refresh what depends on it.

signal changed

const STRIP_HEIGHT: float = 26.0
const ROW_BUTTON_SIZE: float = 30.0
const TAP_PAD_HEIGHT: float = 64.0
const HINT_FONT_SIZE: int = 12
const TAP_KEYS: Array = [KEY_E, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
# Where a new rhythm goes: on the end of the list.
const A_NEW_RHYTHM: int = -1

var _knobs: Dictionary = {}
var _rows: VBoxContainer
var _record_button: Button
var _tap_pad: TapPad
var _status: Label
var _strips: Array[RhythmStrip] = []

var _recording: bool = false
var _recording_into: int = A_NEW_RHYTHM
var _taps: Array[int] = []  # as they were clocked

var _playing: int = -1  # the rhythm being played back, or -1
var _play_began_ms: int = 0
var _beats_played: int = 0


func setup(knobs: Dictionary) -> void:
	_knobs = knobs
	add_theme_constant_override("separation", 6)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	add_child(_rows)
	_record_button = Button.new()
	_record_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_record_button.pressed.connect(_on_record_pressed)
	add_child(_record_button)
	_tap_pad = TapPad.new()
	_tap_pad.custom_minimum_size = Vector2(0.0, TAP_PAD_HEIGHT)
	_tap_pad.visible = false
	_tap_pad.tapped.connect(_on_tapped)
	add_child(_tap_pad)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(_status, UITheme.TEXT_HINT, HINT_FONT_SIZE)
	add_child(_status)
	_show_rhythms()


func _rhythms() -> Array:
	return _knobs["rhythms"]


# ── The list ─────────────────────────────────────────────────────────────────


func _show_rhythms() -> void:
	for child: Node in _rows.get_children():
		child.queue_free()
	_strips.clear()
	var rhythms: Array = _rhythms()
	for index: int in rhythms.size():
		_rows.add_child(_make_row(index, rhythms[index]))
	_refresh_record_button()
	if not _recording:
		_status.text = (
			"No rhythms yet, so the game plays ones drawn at random. Record one for each round."
			if rhythms.is_empty()
			else (
				"%d of %d. Each is one round, played in this order."
				% [rhythms.size(), EchoGame.MOST_RHYTHMS]
			)
		)


func _make_row(index: int, rhythm: Array) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var number: Label = Label.new()
	number.text = "%d." % (index + 1)
	UITheme.style_label(number, UITheme.TEXT_HINT, HINT_FONT_SIZE)
	row.add_child(number)
	var strip: RhythmStrip = RhythmStrip.new()
	strip.rhythm = rhythm
	strip.custom_minimum_size = Vector2(0.0, STRIP_HEIGHT)
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.tooltip_text = "%d taps over %.1f seconds." % [rhythm.size(), int(rhythm[-1]) / 1000.0]
	_strips.append(strip)
	row.add_child(strip)
	row.add_child(_row_button("▶", "Play this rhythm.", UITheme.PURPLE_BRIGHT, _play.bind(index)))
	row.add_child(
		_row_button("●", "Record this rhythm again.", UITheme.AMBER, _start_recording.bind(index))
	)
	row.add_child(_row_button("✕", "Remove this rhythm.", UITheme.DANGER, _remove.bind(index)))
	return row


func _row_button(text: String, tip: String, colour: Color, on_press: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.tooltip_text = tip
	button.custom_minimum_size = Vector2(ROW_BUTTON_SIZE, ROW_BUTTON_SIZE)
	UITheme.style_button(button, colour)
	button.pressed.connect(on_press)
	return button


func _remove(index: int) -> void:
	if _recording:
		return
	_playing = -1
	_rhythms().remove_at(index)
	_show_rhythms()
	changed.emit()


# ── Recording ────────────────────────────────────────────────────────────────


func _on_record_pressed() -> void:
	if _recording:
		_stop_recording()
	else:
		_start_recording(A_NEW_RHYTHM)


# Begins recording into rhythm number `into`, or a new one on the end of the list.
func _start_recording(into: int) -> void:
	if _recording:
		return
	if into == A_NEW_RHYTHM and _rhythms().size() >= EchoGame.MOST_RHYTHMS:
		return
	_playing = -1
	_recording = true
	_recording_into = into
	_taps = []
	_tap_pad.visible = true
	_tap_pad.grab_focus.call_deferred()
	_status.text = (
		"Tap the rhythm on the pad: click it, or press E, Enter or Space. %d to %d taps, %d seconds at most. Then STOP."
		% [EchoGame.FEWEST_TAPS, EchoGame.MOST_TAPS, EchoGame.LONGEST_RHYTHM_MS / 1000]
	)
	_refresh_record_button()


func _on_tapped() -> void:
	if not _recording:
		return
	_taps.append(Time.get_ticks_msec())
	UISound.echo_beat(1.0)
	if _taps.size() >= EchoGame.MOST_TAPS:
		_stop_recording()


# Keeps what was tapped if it makes a rhythm, in place of the one recorded over or on the end of the list.
func _stop_recording() -> void:
	if not _recording:
		return
	_recording = false
	_tap_pad.visible = false
	var rhythm: Array[int] = EchoGame.normalize_rhythm(_taps)
	if rhythm.size() < EchoGame.FEWEST_TAPS:
		_show_rhythms()
		_status.text = (
			"A rhythm needs at least %d taps, so nothing was kept." % EchoGame.FEWEST_TAPS
		)
		return
	if _recording_into == A_NEW_RHYTHM:
		_rhythms().append(rhythm)
	else:
		_rhythms()[_recording_into] = rhythm
	_show_rhythms()
	changed.emit()


func _refresh_record_button() -> void:
	_record_button.text = "■  STOP" if _recording else "●  RECORD A RHYTHM"
	UITheme.style_button(_record_button, UITheme.DANGER if _recording else UITheme.AMBER)
	_record_button.disabled = (not _recording and _rhythms().size() >= EchoGame.MOST_RHYTHMS)


# ── Playing back ─────────────────────────────────────────────────────────────


func _play(index: int) -> void:
	if _recording:
		return
	_playing = index
	_play_began_ms = Time.get_ticks_msec()
	_beats_played = 0


func _process(_delta: float) -> void:
	var now_ms: int = Time.get_ticks_msec()
	# A recording ends by itself once it is as long as a rhythm may be.
	if _recording and not _taps.is_empty() and now_ms - _taps[0] > EchoGame.LONGEST_RHYTHM_MS:
		_stop_recording()
	if _playing < 0 or _playing >= _strips.size():
		return
	var rhythm: Array = _rhythms()[_playing]
	while _beats_played < rhythm.size() and int(rhythm[_beats_played]) <= now_ms - _play_began_ms:
		_beats_played += 1
		UISound.echo_beat(1.0)
		_strips[_playing].show_played(_beats_played)
	if _beats_played >= rhythm.size():
		_playing = -1


# One rhythm as marks along a strip. The marks played so far light up during playback.
class RhythmStrip:
	extends Control

	const MARK_WIDTH: float = 4.0
	const INSET: float = 8.0
	const LIT_SECS: float = 0.6

	var rhythm: Array = []
	var _played: int = 0

	func show_played(count: int) -> void:
		_played = count
		queue_redraw()
		if count >= rhythm.size():
			get_tree().create_timer(LIT_SECS).timeout.connect(_dim)

	func _dim() -> void:
		_played = 0
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UITheme.BAR_BG)
		draw_rect(Rect2(Vector2.ZERO, size), Color(UITheme.PURPLE_MID, 0.5), false, 1.0)
		if rhythm.is_empty():
			return
		var length_ms: float = maxf(1.0, float(rhythm[-1]))
		for index: int in rhythm.size():
			var x: float = INSET + (size.x - 2.0 * INSET) * float(rhythm[index]) / length_ms
			var colour: Color = UITheme.AMBER if index < _played else UITheme.PURPLE_BRIGHT
			draw_rect(Rect2(x - MARK_WIDTH / 2.0, 4.0, MARK_WIDTH, size.y - 8.0), colour)


# Where a rhythm is tapped in: a click, or E, Enter or Space while it has the focus.
class TapPad:
	extends Control

	signal tapped

	const FONT_SIZE: int = 14
	const FLASH_SECS: float = 0.15

	var _flash: float = 0.0

	func _init() -> void:
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _gui_input(event: InputEvent) -> void:
		var click: InputEventMouseButton = event as InputEventMouseButton
		var key: InputEventKey = event as InputEventKey
		var is_click: bool = (
			click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT
		)
		var is_key: bool = (
			key != null and key.pressed and not key.echo and key.keycode in EchoRhythmList.TAP_KEYS
		)
		if is_click or is_key:
			accept_event()
			tapped.emit()
			_flash = 1.0
			create_tween().tween_method(_show_flash, 1.0, 0.0, FLASH_SECS)

	func _show_flash(value: float) -> void:
		_flash = value
		queue_redraw()

	func _draw() -> void:
		var pad: Rect2 = Rect2(Vector2.ZERO, size)
		draw_rect(pad, UITheme.BAR_BG.lerp(UITheme.AMBER, 0.6 * _flash))
		draw_rect(pad, UITheme.AMBER, false, 2.0)
		var font: Font = get_theme_font("font", "Label")
		draw_string(
			font,
			Vector2(0.0, size.y / 2.0 + FONT_SIZE / 2.0),
			"TAP HERE",
			HORIZONTAL_ALIGNMENT_CENTER,
			size.x,
			FONT_SIZE,
			UITheme.AMBER
		)
