class_name DoubleOrNothingView
extends HBoxContainer

# Double or Nothing's play view: a tower of prizes and a wheel of WIN and BUST slices. The player cashes out or spins; the wheel spins, ticks past its slices, slows and lands.
#
# The result of a spin is decided by the seeded game (DoubleOrNothingGame.risk) the moment SPIN is pressed;
# the wheel is staging (LuckWheel picks where it rests to show that result). So the drama never changes
# the odds, and a seed still always plays out the same way.
#
# MiniGameScreen owns the intro and the result card; this view owns the climb.

signal finished(outcome: String, headline: String)
# True while the view waits on the player (CASH OUT or SPIN) — the screen runs auto-advance only then.
signal waiting_changed(is_waiting: bool)

const SPIN_SECS: float = 3.4
const SPIN_TURNS: float = 4.0  # whole turns before it starts to settle
const LANDED_HOLD_SECS: float = 0.9  # how long the landed wheel stays before the climb or the result
# Device (owner, 2026-11-04): a slow full stroke while the player chooses, whichever rung they hold. While the
# wheel spins, small strokes walk up and down the range and slow as the wheel does, carrying on through a win's
# celebration. A bust stops it; cashing out or a jackpot eases it back to the middle. On a serial multi-axis
# device, tilt and twist circle with the wheel and a win nods (MiniGameAxes).
const CHOOSING_HALF_CYCLE_MS: int = 1400
const SPIN_FASTEST_STROKE_MS: int = 100
const SPIN_SLOWEST_STROKE_MS: int = 260
# The tick slows with the wheel; it also drops in pitch slightly as it slows, so the end sounds heavy.
const TICK_PITCH_FAST: float = 1.25
const TICK_PITCH_SLOW: float = 0.85
# Celebrations (owner choices, 2026-10-30): every win bursts and flies its prize into the tower, with a
# fanfare that climbs a step per rung and fills out from FULL_FANFARE_RUNG; the top rung gets a moment of
# its own; cashing out gets a small "banked" one.
const FANFARE_STEP: float = 0.07  # pitch added per rung above the first
const FULL_FANFARE_RUNG: int = 3
const PRIZE_FLIGHT_SECS: float = 0.55
const BANKED_HOLD_SECS: float = 0.8
const JACKPOT_HOLD_SECS: float = 2.4

var _definition: Dictionary
var _style: MiniGameStyle = null
var _accent: Color = Color.WHITE  # the style's accent: the creator's colour, or the palette's
var _game: DoubleOrNothingGame
var _device: MiniGameDevice
var _slices: Array[Dictionary] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()  # staging only: where the wheel rests
# True from SPIN until the player can choose again: through the spin, the landing, the celebration and the
# hold. Every way of acting checks it, because E goes straight to _spin — disabling the buttons doesn't stop
# a key, and a press slipping through here would spend a whole risk unseen.
var _locked: bool = false
var _done: bool = false
var _spin_from: float = 0.0
var _spin_to: float = 1.0
var _last_slice: int = -1

var _wheel: LuckWheelView
var _tower: VBoxContainer
var _feedback: Label
var _cash_btn: Button
var _spin_btn: Button
var _character: GameCharacterView = null  # stands outside the panel; owned by MiniGameScreen


func setup(
	definition: Dictionary,
	game: DoubleOrNothingGame,
	device: MiniGameDevice,
	character: GameCharacterView,
	style: MiniGameStyle = null
) -> void:
	_definition = definition
	_style = style if style != null else MiniGameStyle.app_style(definition)
	_accent = _style.accent
	_character = character
	_game = game
	_device = device
	_slices = LuckWheel.slices(int(definition["knobs"]["odds"]))
	_rng.randomize()
	add_theme_constant_override("separation", 24)
	alignment = BoxContainer.ALIGNMENT_CENTER
	_build_table()
	_refresh_tower(false)
	_react("idle")
	_drive_choosing_stroke()
	waiting_changed.emit(true)


# ── Layout ───────────────────────────────────────────────────────────────────


func _build_table() -> void:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)

	var odds: int = int(_definition["knobs"]["odds"])
	_wheel = LuckWheelView.new()
	_wheel.slices = _slices
	_wheel.look = str(_definition.get("wheel", LuckWheel.DEFAULT_LOOK))
	_wheel.style = _style
	_wheel.accent = _accent
	_wheel.custom_minimum_size = Vector2(260, 260)
	_wheel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(_wheel)
	# The odds in words, with each kind's shape, so neither reading rests on colour.
	var odds_in_words: String = (
		"●  %d%% %s     ✕  %d%% %s" % [odds, _word("win"), 100 - odds, _word("bust")]
	)
	column.add_child(_label(odds_in_words, _style.text, 14))

	_tower = VBoxContainer.new()
	_tower.add_theme_constant_override("separation", 4)
	column.add_child(_tower)
	_feedback = _label("", UITheme.AMBER, 17)
	column.add_child(_feedback)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	_cash_btn = _button(_word("cash_out"), _style.second)
	_cash_btn.pressed.connect(_cash_out)
	buttons.add_child(_cash_btn)
	_spin_btn = _button("%s  (E)" % _word("spin"), _accent)
	_spin_btn.pressed.connect(_spin)
	buttons.add_child(_spin_btn)
	column.add_child(buttons)
	_cash_btn.grab_focus.call_deferred()


# The tower, top rung first: the held rung highlighted and marked HOLDING, the next one up teased as NEXT,
# the rest dim. `just_climbed` pulses the held rung as it is reached.
func _refresh_tower(just_climbed: bool) -> void:
	for child: Node in _tower.get_children():
		child.queue_free()
	var rungs: Array = _definition["rungs"]
	for i in range(rungs.size() - 1, -1, -1):
		var number: int = i + 1
		var held: bool = number == _game.rung
		var next: bool = number == _game.rung + 1
		var rung: Dictionary = rungs[i]
		var label: String = str(rung.get("label", ""))
		var prize: String = MiniGameScreen.describe_rewards(rung.get("rewards", {}))
		var text: String = (
			"%s %d%s   %s"
			% [
				_word("rung"),
				number,
				("  " + label.to_upper()) if label != "" else "",
				prize if prize != "" else "—"
			]
		)
		if held:
			text = "★  " + text + "   ◀ " + _word("holding")
		elif next:
			text = text + "   ◀ " + _word("next")
		var row: PanelContainer = _rung_row(text, held, next)
		_tower.add_child(row)
		if held and just_climbed:
			row.pivot_offset = row.size / 2.0
			var pulse: Tween = row.create_tween()
			row.scale = Vector2(1.08, 1.08)
			pulse.tween_property(row, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK)


func _rung_row(text: String, held: bool, next: bool) -> PanelContainer:
	var row: PanelContainer = PanelContainer.new()
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = _style.surface_card if not held else Color(_accent, 0.22)
	box.border_color = (_accent if held else Color(_accent, 0.35 if next else 0.15))
	box.set_border_width_all(2 if held else 1)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	box.set_content_margin_all(8)
	row.add_theme_stylebox_override("panel", box)
	var color: Color = _style.text if held or next else _style.text_dim
	row.add_child(_label(text, color, 15 if held else 13))
	return row


# ── Playing ──────────────────────────────────────────────────────────────────


func _cash_out() -> void:
	if _locked or _done:
		return
	_done = true
	_game.cash_out()
	_device.ease_out()
	_cash_btn.disabled = true
	_spin_btn.disabled = true
	waiting_changed.emit(false)
	# A small "banked" moment: a smart stop deserves a nod, not a win's fanfare.
	UISound.banked()
	_feedback.text = _word("banked")
	_pulse(_row_for(_game.rung), 1.15)
	await get_tree().create_timer(BANKED_HOLD_SECS).timeout
	if is_inside_tree():
		finished.emit(_game.outcome, "")


func _spin() -> void:
	if _locked or _done:
		return
	_locked = true
	waiting_changed.emit(false)
	_cash_btn.disabled = true
	_spin_btn.disabled = true
	_feedback.text = _word("spinning")
	_react("idle")

	var won: bool = _game.risk()  # decided now, by the seeded game; the wheel only shows it
	var resting: float = LuckWheel.resting_turn(_slices, won, _rng)
	# The wheel's rotation r puts the point -r under the pointer, so it must end on r ≡ -resting, and at
	# least SPIN_TURNS further round than it starts.
	_spin_from = _wheel.rotation_turn
	_spin_to = -resting + ceilf(_spin_from + SPIN_TURNS + resting)
	_last_slice = LuckWheel.slice_index_at(_slices, -_spin_from)
	_device.walk(SPIN_FASTEST_STROKE_MS, SPIN_SLOWEST_STROKE_MS, SPIN_SECS)
	var spin: Tween = create_tween()
	(
		spin
		. tween_method(_set_spin, _spin_from, _spin_to, SPIN_SECS)
		. set_trans(Tween.TRANS_QUART)
		. set_ease(Tween.EASE_OUT)
	)
	await spin.finished
	if not is_inside_tree():
		return
	_landed(won)


# One frame of the spin: turn the wheel, and tick when a new slice passes the pointer.
func _set_spin(rotation_turn: float) -> void:
	_wheel.rotation_turn = rotation_turn
	_wheel.queue_redraw()
	var progress: float = clampf((rotation_turn - _spin_from) / (_spin_to - _spin_from), 0.0, 1.0)
	var slice: int = LuckWheel.slice_index_at(_slices, -rotation_turn)
	if slice != _last_slice:
		_last_slice = slice
		UISound.wheel_tick(lerpf(TICK_PITCH_FAST, TICK_PITCH_SLOW, progress))
	_device.stream_axes(MiniGameAxes.spinning_wheel(rotation_turn - _spin_from, progress))


func _landed(won: bool) -> void:
	if won:
		_device.play_axis_moves(MiniGameAxes.WIN_NOD)
	if won and _game.outcome == DoubleOrNothingGame.OUTCOME_MAXED:
		await _jackpot()
		if is_inside_tree():
			_device.ease_out()
			_done = true
			finished.emit(_game.outcome, "%s — %s" % [_word("jackpot"), _word("won_all")])
		return
	if won:
		var climb: float = float(_game.rung - 1) / maxf(1.0, float(_rung_count() - 1))
		UISound.win_sting(1.0 + FANFARE_STEP * (_game.rung - 2), _game.rung >= FULL_FANFARE_RUNG)
		_react("win")
		_feedback.text = _word("climbed")
		_burst(climb)
		await _fly_prize_to(_game.rung)
		if not is_inside_tree():
			return
	else:
		UISound.bust_sting()
		_react("bust")
		_feedback.text = _word("bust")
		_crack_tower()
		_device.stop()
	await get_tree().create_timer(LANDED_HOLD_SECS).timeout
	if not is_inside_tree():
		return
	if _game.is_finished():
		_done = true
		finished.emit(_game.outcome, _word("won_all") if won else _word("bust"))
		return
	# The tower already shows the new rung: the prize flew into it (_fly_prize_to).
	_locked = false
	_cash_btn.disabled = false
	_spin_btn.disabled = false
	_drive_choosing_stroke()
	waiting_changed.emit(true)


# ── Celebrations ─────────────────────────────────────────────────────────────


func _rung_count() -> int:
	return (_definition["rungs"] as Array).size()


# The tower's row for rung `number` (rows run top rung first), or null.
func _row_for(number: int) -> Control:
	var index: int = _rung_count() - number
	if index < 0 or index >= _tower.get_child_count():
		return null
	return _tower.get_child(index) as Control


func _pulse(row: Control, from_scale: float) -> void:
	if row == null:
		return
	row.pivot_offset = row.size / 2.0
	row.scale = Vector2(from_scale, from_scale)
	row.create_tween().tween_property(row, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK)


# A burst of coins and sparks from the wheel's pointer. `strength` (0–1) is how high the climb has got:
# a first-rung win pops, a climb near the top showers.
func _burst(strength: float) -> void:
	var radius: float = minf(_wheel.size.x, _wheel.size.y) / 2.0 - 20.0
	MiniGameFx.burst(_wheel, _wheel.size / 2.0 + Vector2(0.0, -radius), strength, _style)


# The prize just won lifts off the wheel and flies to its place in the tower, which then shows it HOLDING.
func _fly_prize_to(number: int) -> void:
	var target: Control = _row_for(number)
	var rung: Dictionary = (_definition["rungs"] as Array)[number - 1]
	var prize: String = MiniGameScreen.describe_rewards(rung.get("rewards", {}))
	if target == null or prize == "":
		_refresh_tower(true)
		return
	var card: PanelContainer = _rung_row(prize, true, false)
	card.top_level = true  # positioned on screen, free of the layout it flies across
	add_child(card)
	card.global_position = _wheel.global_position + _wheel.size / 2.0 - card.size / 2.0
	card.scale = Vector2(1.3, 1.3)
	var flight: Tween = create_tween().set_parallel(true)
	(
		flight
		. tween_property(card, "global_position", target.global_position, PRIZE_FLIGHT_SECS)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_IN_OUT)
	)
	flight.tween_property(card, "scale", Vector2.ONE, PRIZE_FLIGHT_SECS)
	await flight.finished
	card.queue_free()
	if is_inside_tree():
		_refresh_tower(true)


# The top rung: the wheel turns gold, a JACKPOT banner crosses the screen, the biggest bursts, and its own
# sting — then a longer hold before the result. With REDUCE FLASHING on, the banner only fades.
func _jackpot() -> void:
	UISound.jackpot_sting()
	_react("win")
	_feedback.text = _word("top")
	_refresh_tower(true)
	create_tween().tween_property(_wheel, "gold", 1.0, 0.6)
	_burst(1.0)
	get_tree().create_timer(0.35).timeout.connect(func() -> void: _burst(1.0))
	MiniGameFx.show_banner(self, _word("jackpot"), JACKPOT_HOLD_SECS)
	await get_tree().create_timer(JACKPOT_HOLD_SECS).timeout


# A bust shakes the tower and drains it red — shape (the shake) as well as colour.
func _crack_tower() -> void:
	var shake: Tween = _tower.create_tween()
	var home: float = _tower.position.x
	for offset: float in [-10.0, 9.0, -7.0, 5.0, -3.0, 0.0]:
		shake.tween_property(_tower, "position:x", home + offset, 0.05)
	_tower.modulate = Color(1.0, 0.45, 0.45)


# Auto-advance ran out while the player was deciding: they keep the rung they hold.
func time_out() -> void:
	if _locked or _done:
		return
	_done = true
	_game.time_out()
	finished.emit(_game.outcome, "TIME'S UP")


# E spins; Enter is left to whichever button has focus. Returns whether it used the event.
func handle_input(event: InputEvent) -> bool:
	if (
		event is InputEventKey
		and (event as InputEventKey).pressed
		and not (event as InputEventKey).echo
	):
		if (event as InputEventKey).keycode == KEY_E:
			_spin()
			return true
	return false


# ── Device and character ────────────────────────────────────────────────────────


func _drive_choosing_stroke() -> void:
	_device.hold(0, 100, CHOOSING_HALF_CYCLE_MS)


# The game's character reacts, when it has one.
func _react(moment: String) -> void:
	if _character != null:
		_character.show_moment(moment)


# One of this game's words: the creator's if they changed it, otherwise the app's own (MiniGameWords).
func _word(key: String) -> String:
	return MiniGameWords.word(_definition, key)


func _label(text: String, color: Color, font_size: int) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style.style_label(label, color, UITheme.story_font_size(font_size))
	return label


func _button(text: String, accent: Color) -> Button:
	var button: Button = Button.new()
	button.text = text
	MiniGamePanel.style_button(button, accent, _style)
	return button


# The wheel: WIN and BUST slices that turn under a fixed pointer at the top. Each WIN slice carries a ● and each
# BUST slice a ✕, so it reads without colour. It is drawn as a prize wheel, which keeps its own colours, or as a
# plain ring made of the shared shapes, which takes the material of the journey's style.
class LuckWheelView:
	extends Control

	const EDGE_MARGIN: float = 20.0
	const RING_WIDTH: float = 44.0
	# Between one slice of the ring and the next, in radians.
	const RING_GAP: float = 0.03
	const GLYPH_FONT_SIZE: int = 16
	const GLYPH_OFFSET: Vector2 = Vector2(-6.0, 6.0)
	# A slice of the ring narrower than this at its middle is left without a glyph, which wouldn't fit.
	const GLYPH_ROOM: float = 18.0
	const POINTER_HALF_WIDTH: float = 12.0
	const POINTER_LENGTH: float = 26.0
	# How far into the ring the pointer's tip reaches, as a share of the ring's width.
	const POINTER_REACH: float = 0.35

	var slices: Array[Dictionary] = []
	var look: String = LuckWheel.DEFAULT_LOOK
	# The game's style; the view sets it. Until then, the app's own.
	var style: MiniGameStyle = MiniGameStyle.app_style()
	var accent: Color = Color.WHITE  # the colour of the WIN slices
	var rotation_turn: float = 0.0  # whole turns; the point -rotation_turn sits under the pointer
	# 0–1: how far the WIN slices have turned gold (the jackpot). Faded in, never snapped.
	var gold: float = 0.0:
		set(value):
			gold = value
			queue_redraw()

	func _draw() -> void:
		if look == LuckWheel.LOOK_RING:
			_draw_ring()
		else:
			_draw_prize_wheel()

	# The plain ring: each slice an arc with a gap either side, the middle left open.
	func _draw_ring() -> void:
		var center: Vector2 = size / 2.0
		var outer: float = minf(size.x, size.y) / 2.0 - EDGE_MARGIN
		var middle: float = outer - RING_WIDTH / 2.0
		var font: Font = ThemeDB.fallback_font
		for slice: Dictionary in slices:
			var from: float = _angle(float(slice["start"])) + RING_GAP / 2.0
			var to: float = _angle(float(slice["end"])) - RING_GAP / 2.0
			var won: bool = bool(slice["win"])
			var fill: Color = (
				accent.lerp(UITheme.AMBER, gold) if won else style.mark_colour(UITheme.DANGER)
			)
			MiniGameDraw.ring_segment(self, center, middle, RING_WIDTH, from, to, fill, style)
			if (to - from) * middle >= GLYPH_ROOM:
				var at: Vector2 = center + Vector2.from_angle((from + to) / 2.0) * middle
				draw_string(
					font,
					at + GLYPH_OFFSET,
					"●" if won else "✕",
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					GLYPH_FONT_SIZE,
					UITheme.text_on(fill)
				)
		var tip: Vector2 = center + Vector2(0.0, -outer + RING_WIDTH * POINTER_REACH)
		draw_colored_polygon(
			PackedVector2Array(
				[
					tip,
					tip + Vector2(-POINTER_HALF_WIDTH, -POINTER_LENGTH),
					tip + Vector2(POINTER_HALF_WIDTH, -POINTER_LENGTH),
				]
			),
			style.text
		)

	func _draw_prize_wheel() -> void:
		var center: Vector2 = size / 2.0
		var radius: float = minf(size.x, size.y) / 2.0 - EDGE_MARGIN
		var font: Font = ThemeDB.fallback_font
		for slice: Dictionary in slices:
			var from: float = _angle(float(slice["start"]))
			var to: float = _angle(float(slice["end"]))
			var won: bool = bool(slice["win"])
			var points: PackedVector2Array = [center]
			var steps: int = maxi(3, ceili((to - from) / 0.06))
			for s in steps + 1:
				points.append(
					center + Vector2.from_angle(lerpf(from, to, float(s) / steps)) * radius
				)
			var win_colour: Color = accent.lerp(UITheme.AMBER, gold)
			draw_colored_polygon(points, win_colour if won else Color(UITheme.DANGER, 0.75))
			draw_polyline(points + PackedVector2Array([center]), UITheme.PANEL_BG_DEEP, 2.0, true)
			var glyph: String = "●" if won else "✕"
			var at: Vector2 = center + Vector2.from_angle((from + to) / 2.0) * radius * 0.68
			draw_string(
				font, at + Vector2(-6.0, 6.0), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UITheme.BG
			)
		draw_arc(center, radius, 0.0, TAU, 96, UITheme.WHITE_SOFT, 2.0, true)
		draw_circle(center, 10.0, UITheme.WHITE_SOFT)
		var tip: Vector2 = center + Vector2(0.0, -radius + 6.0)
		draw_colored_polygon(
			PackedVector2Array([tip, tip + Vector2(-12.0, -22.0), tip + Vector2(12.0, -22.0)]),
			UITheme.AMBER
		)

	# A position on the wheel (turns, clockwise from the top) as a screen angle, after the wheel's turn.
	func _angle(turn: float) -> float:
		return TAU * (turn + rotation_turn) - PI / 2.0
