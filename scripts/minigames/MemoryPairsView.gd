class_name MemoryPairsView
extends VBoxContainer

# Memory Pairs' play view: a grid of cards the player turns two at a time. The rules live in MemoryPairsGame; this
# view feeds it turns and the clock, draws the table, and stages each result. MiniGameScreen owns the intro and the
# result card.
#
# Device (approved by the owner, 2026-11-12; MINIGAMES_DESIGN.md → "Device"): a slow stroke throughout, quickening
# in five steps as pairs are found. Each card turned leans the device toward that card's place on the grid, sideways
# for its column and tilt for its row, and it eases back when the turn ends. A match nods and an avoidable mistake
# jolts sideways; a failed turn that was only bad luck does nothing.

signal finished(score: int, headline: String)
# True while the game waits on the player with no clock of its own running against them.
signal waiting_changed(is_waiting: bool)

enum Phase { PEEKING, PLAYING, ENDING, DONE }

const HINT_TEXT: String = "TURN A CARD WITH A CLICK, OR THE ARROW KEYS AND E OR ENTER"
const GO_KEYS: Array = [KEY_E, KEY_ENTER, KEY_KP_ENTER]
const STATUS_FONT_SIZE: int = 15
const FEEDBACK_FONT_SIZE: int = 17
const FEEDBACK_HEIGHT: float = 30.0
const END_HOLD_SECS: float = 1.3
const FLAWLESS_HOLD_SECS: float = 2.4
# The last seconds of a timed game, as on Safe-Cracker's clock.
const FINAL_STRETCH_SECS: int = 10
const FINAL_TICK_PITCH: float = 0.7

const TURN_TICK_PITCH: float = 1.2
const UNLUCKY_TICK_PITCH: float = 0.8
const MATCH_STING_PITCH_LOW: float = 1.0
const MATCH_STING_PITCH_HIGH: float = 1.3
const MATCH_BURST_STRENGTH: float = 0.4

# The stroke: slow with nothing found, quickening in steps to this with the last pair still to find.
const STROKE_STEPS: int = 5
const SLOWEST_HALF_CYCLE_MS: int = 1500
const FASTEST_HALF_CYCLE_MS: int = 600
const LEAN_MS: int = 220
const LEAN_BACK_MS: int = 320

var _definition: Dictionary
var _game: MemoryPairsGame
var _device: MiniGameDevice
var _character: GameCharacterView = null  # stands outside the panel; owned by MiniGameScreen
var _style: JourneyStyle = null
var _accent: Color = Color.WHITE

var _phase: int = Phase.PLAYING
var _phase_left_ms: float = 0.0  # of the peek
var _played_ms: float = 0.0  # the game's clock: it doesn't run during the peek
var _flip_back_left_ms: float = 0.0
var _final_tick_second: int = -1

var _table: PairsTable
var _pairs_label: Label
var _mistakes_label: Label
var _timer_label: Label
var _feedback: Label


func setup(
	definition: Dictionary,
	game: MemoryPairsGame,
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
	_refresh_status()
	_device.hold(0, 100, stroke_half_cycle_ms(0, _game.pair_count()))
	if _game.peek_ms > 0:
		_phase = Phase.PEEKING
		_phase_left_ms = float(_game.peek_ms)
		_table.show_every_face(true)
		waiting_changed.emit(false)
	else:
		_begin_play()


func _build() -> void:
	var status: HBoxContainer = HBoxContainer.new()
	status.alignment = BoxContainer.ALIGNMENT_CENTER
	status.add_theme_constant_override("separation", 28)
	add_child(status)
	_pairs_label = _label(_accent, STATUS_FONT_SIZE)
	status.add_child(_pairs_label)
	_mistakes_label = _label(_style.text_dim, STATUS_FONT_SIZE)
	status.add_child(_mistakes_label)
	_timer_label = _label(_style.text_dim, STATUS_FONT_SIZE)
	_timer_label.visible = _game.time_limit_ms() > 0
	status.add_child(_timer_label)

	_table = PairsTable.new()
	_table.style = _style
	_table.accent = _accent
	_table.lay_out(_game.faces, MemoryPairsGame.grid_size(_game.pair_count()))
	_table.pictures = load_pictures(_definition.get("faces", []))
	_table.card_chosen.connect(_turn)
	add_child(_table)

	_feedback = _label(UITheme.AMBER, FEEDBACK_FONT_SIZE)
	_feedback.custom_minimum_size = Vector2(0.0, FEEDBACK_HEIGHT)
	add_child(_feedback)
	var hint: Label = _label(_style.text_dim, 13)
	hint.text = HINT_TEXT
	add_child(hint)


func _begin_play() -> void:
	_phase = Phase.PLAYING
	_table.show_every_face(false)
	_table.can_choose = true
	waiting_changed.emit(true)


func _process(delta: float) -> void:
	match _phase:
		Phase.PEEKING:
			_phase_left_ms -= delta * 1000.0
			if _phase_left_ms <= 0.0:
				_begin_play()
		Phase.PLAYING:
			_played_ms += delta * 1000.0
			_game.advance_to(int(_played_ms))
			_refresh_timer()
			if _game.is_finished():
				_end()
				return
			if _game.has_failed_pair():
				_flip_back_left_ms -= delta * 1000.0
				if _flip_back_left_ms <= 0.0:
					_game.flip_back()
					_table.show_game(_game)


# ── Playing ──────────────────────────────────────────────────────────────────


# The arrow keys move over the grid and E or Enter turns the card marked out. Returns whether it used the event.
func handle_input(event: InputEvent) -> bool:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or _phase != Phase.PLAYING:
		return false
	if key.keycode in GO_KEYS:
		if not key.echo:
			_turn(_table.cursor)
		return true
	match key.keycode:
		KEY_LEFT:
			_table.move_cursor(Vector2i.LEFT)
		KEY_RIGHT:
			_table.move_cursor(Vector2i.RIGHT)
		KEY_UP:
			_table.move_cursor(Vector2i.UP)
		KEY_DOWN:
			_table.move_cursor(Vector2i.DOWN)
		_:
			return false
	return true


func _turn(card: int) -> void:
	if _phase != Phase.PLAYING:
		return
	var result: String = _game.turn(card)
	if result == MemoryPairsGame.TURN_IGNORED:
		return
	_table.show_game(_game)
	match result:
		MemoryPairsGame.TURN_FIRST:
			_feedback.text = ""
			UISound.dial_tick(TURN_TICK_PITCH)
			_lean_toward(card)
		MemoryPairsGame.TURN_MATCH:
			_on_match(card)
		MemoryPairsGame.TURN_MISTAKE:
			_on_mistake()
		MemoryPairsGame.TURN_UNLUCKY:
			_feedback.text = _word("no_match")
			UISound.dial_tick(UNLUCKY_TICK_PITCH)
			_flip_back_left_ms = float(_game.flip_back_ms)
			_device.move_axes(_centred(), LEAN_BACK_MS)
	_refresh_status()
	if _game.is_finished():
		_end()


func _on_match(card: int) -> void:
	_feedback.text = _word("match")
	var through: float = float(_game.pairs_found) / _game.pair_count()
	UISound.win_sting(lerpf(MATCH_STING_PITCH_LOW, MATCH_STING_PITCH_HIGH, through), false)
	MiniGameFx.burst(_table, _table.card_centre(card), MATCH_BURST_STRENGTH, _style)
	_table.pulse_match(card, _game.partner_of(card))
	# The last match's nod belongs to the ending, which eases the device home after it.
	if _game.is_finished():
		return
	# The nod is on the tilt, so only the sideways lean is left to ease back.
	_device.play_axis_moves(MiniGameAxes.WIN_NOD)
	_device.move_axes(_centred_sideways(), LEAN_BACK_MS)
	_device.hold(0, 100, stroke_half_cycle_ms(_game.pairs_found, _game.pair_count()))
	_react("match")


func _on_mistake() -> void:
	_feedback.text = _word("mistake")
	UISound.dial_wrong()
	_table.shake()
	_flip_back_left_ms = float(_game.flip_back_ms)
	# The jolt is sideways, so only the tilt is left to ease back.
	_device.play_axis_moves(MiniGameAxes.wrong_try_jolt(_device.has_axis(MiniGameAxes.SWAY)))
	_device.move_axes({MiniGameAxes.PITCH: MiniGameAxes.CENTRE}, LEAN_BACK_MS)
	if not _game.is_finished():
		_react("mistake")


# ── The ending ───────────────────────────────────────────────────────────────


# Every pair found, the time up, or one mistake too many. Holds a moment on the table, then hands over the score.
func _end() -> void:
	if _phase == Phase.ENDING or _phase == Phase.DONE:
		return
	_phase = Phase.ENDING
	_table.can_choose = false
	waiting_changed.emit(false)
	var score: int = _game.score()
	var headline: String = "SCORE  %d%%" % score
	var hold_secs: float = END_HOLD_SECS
	match _game.end_reason:
		MemoryPairsGame.END_FOUND:
			_show_ending_moment("all_found")
			headline = "%s  —  %s" % [_word("all_found"), headline]
			_device.play_axis_moves_then(MiniGameAxes.WIN_NOD, _device.ease_out)
			if _game.mistakes == 0:
				hold_secs = FLAWLESS_HOLD_SECS
				UISound.jackpot_sting()
				MiniGameFx.burst(_table, _table.size / 2.0, 1.0, _style)
				MiniGameFx.show_banner(self, _word("flawless"), FLAWLESS_HOLD_SECS, _style)
		MemoryPairsGame.END_TIME:
			_show_ending_moment("failed")
			headline = "TIME'S UP  —  " + headline
			UISound.bust_sting()
			_device.stop()
		MemoryPairsGame.END_MISTAKES:
			_show_ending_moment("failed")
			headline = "%s  —  %s" % [_word("too_many"), headline]
			UISound.bust_sting()
			_device.stop()
	_feedback.text = headline
	await get_tree().create_timer(hold_secs).timeout
	if is_inside_tree():
		_phase = Phase.DONE
		finished.emit(score, headline)


# ── Showing it ───────────────────────────────────────────────────────────────


func _refresh_status() -> void:
	_pairs_label.text = "%s  %d / %d" % [_word("pairs"), _game.pairs_found, _game.pair_count()]
	var limit: int = _game.max_mistakes()
	_mistakes_label.text = (
		"%s  %d / %d" % [_word("mistakes"), _game.mistakes, limit]
		if limit > 0
		else "%s  %d" % [_word("mistakes"), _game.mistakes]
	)
	_refresh_timer()


# The time left, growing and turning red with a steady tick over its last seconds.
func _refresh_timer() -> void:
	if not _timer_label.visible:
		return
	var seconds_left: int = maxi(0, ceili((_game.time_limit_ms() - _played_ms) / 1000.0))
	_timer_label.text = "%ds LEFT" % seconds_left
	if seconds_left > FINAL_STRETCH_SECS or seconds_left == _final_tick_second:
		return
	if _final_tick_second < 0:
		_style.style_label(_timer_label, UITheme.DANGER, UITheme.story_font_size(STATUS_FONT_SIZE))
	_final_tick_second = seconds_left
	if seconds_left > 0:
		UISound.wheel_tick(FINAL_TICK_PITCH)


# The creator's pictures, by the pair each one is the face of. A picture that can't be loaded is left out, and that
# pair keeps its built-in shape.
static func load_pictures(paths: Array) -> Dictionary:
	var pictures: Dictionary = {}
	for pair: int in paths.size():
		var image: Image = JourneyData.load_image_smart(str(paths[pair]))
		if image != null:
			pictures[pair] = ImageTexture.create_from_image(image)
	return pictures


# ── Device ───────────────────────────────────────────────────────────────────


# The stroke with `found` of `pair_count` pairs found: slowest with none, quickening in STROKE_STEPS steps.
static func stroke_half_cycle_ms(found: int, pair_count: int) -> int:
	var step: int = mini(STROKE_STEPS - 1, floori(float(found) / pair_count * STROKE_STEPS))
	return roundi(
		lerpf(SLOWEST_HALF_CYCLE_MS, FASTEST_HALF_CYCLE_MS, float(step) / (STROKE_STEPS - 1))
	)


func _lean_toward(card: int) -> void:
	var place: Vector2 = _table.card_place_share(card)
	var lean: Dictionary = MiniGameAxes.grid_lean(
		place.x, place.y, _device.has_axis(MiniGameAxes.SWAY)
	)
	_device.move_axes(lean, LEAN_MS)


func _centred() -> Dictionary:
	return MiniGameAxes.grid_lean(0.5, 0.5, _device.has_axis(MiniGameAxes.SWAY))


func _centred_sideways() -> Dictionary:
	var axis: String = MiniGameAxes.sideways_axis(_device.has_axis(MiniGameAxes.SWAY))
	return {axis: MiniGameAxes.CENTRE}


# A passing reaction: the character returns to rest after a moment.
func _react(moment: String) -> void:
	if _character != null:
		_character.show_moment(moment, MiniGameScreen.REACTION_HOLD_SECS)


# How the game ended: the character stays that way.
func _show_ending_moment(moment: String) -> void:
	if _character != null:
		_character.show_moment(moment)


# One of this game's words: the creator's if they changed it, otherwise the app's own (MiniGameWords).
func _word(key: String) -> String:
	return MiniGameWords.word(_definition, key)


func _label(colour: Color, font_size: int) -> Label:
	var label: Label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style.style_label(label, colour, UITheme.story_font_size(font_size))
	return label


# The grid of cards. A card turning narrows to its edge and widens again showing its other side.
class PairsTable:
	extends Control

	signal card_chosen(card: int)

	const CARD_SIZE: Vector2 = Vector2(62.0, 74.0)
	const CARD_GAP: float = 8.0
	const TURN_SECS: float = 0.18
	const THINNEST_DRAWN_SHARE: float = 0.03
	const GLYPH_RADIUS: float = 17.0
	const BACK_INSET: float = 7.0
	const PICTURE_INSET: float = 3.0
	const BACK_PATTERN_ALPHA: float = 0.4
	const MATCHED_ALPHA: float = 0.55
	const PULSE_SECS: float = 0.35
	const PULSE_GROWTH: float = 0.18
	const SHAKE_STEP_SECS: float = 0.05
	const SHAKE_OFFSETS: Array[float] = [-9.0, 8.0, -6.0, 4.0, -2.0, 0.0]

	# The game's style; the view sets it. Until then, the app's own.
	var style: JourneyStyle = JourneyStyle.app_style()
	var accent: Color = Color.WHITE
	# {pair: Texture2D}: the creator's pictures. A pair without one shows its built-in shape.
	var pictures: Dictionary = {}
	var cursor: int = 0  # the card the keys would turn
	var can_choose: bool = false
	var shake_x: float = 0.0
	var pulse: float = 0.0  # 1 as a match lands, back to 0

	var _faces: Array[int] = []
	var _grid: Vector2i = Vector2i.ONE
	var _wanted_up: Array[bool] = []
	var _turned: Array[float] = []  # each card: 0 face down to 1 face up
	var _matched: Array[bool] = []
	var _pulsing: Array[int] = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func lay_out(faces: Array[int], grid: Vector2i) -> void:
		_faces = faces
		_grid = grid
		_wanted_up.resize(faces.size())
		_turned.resize(faces.size())
		_matched.resize(faces.size())
		custom_minimum_size = Vector2(
			grid.x * (CARD_SIZE.x + CARD_GAP), grid.y * (CARD_SIZE.y + CARD_GAP)
		)

	# Every card face up, for the peek, or back down after it.
	func show_every_face(up: bool) -> void:
		_wanted_up.fill(up)

	# Which cards are up and which are matched, as the game has them now.
	func show_game(game: MemoryPairsGame) -> void:
		for card: int in _faces.size():
			_wanted_up[card] = game.is_face_up(card)
			_matched[card] = game.is_matched(card)

	func pulse_match(card: int, partner: int) -> void:
		_pulsing = [card, partner]
		pulse = 1.0
		create_tween().tween_property(self, "pulse", 0.0, PULSE_SECS).set_ease(Tween.EASE_OUT)

	# A mistake shakes the table, so it doesn't rest on colour or sound alone.
	func shake() -> void:
		var shaking: Tween = create_tween()
		for offset: float in SHAKE_OFFSETS:
			shaking.tween_property(self, "shake_x", offset, SHAKE_STEP_SECS)

	func move_cursor(by: Vector2i) -> void:
		var column: int = clampi(cursor % _grid.x + by.x, 0, _grid.x - 1)
		var row: int = clampi(_row_of(cursor) + by.y, 0, _grid.y - 1)
		# The last row may be short.
		cursor = mini(row * _grid.x + column, _faces.size() - 1)

	func card_centre(card: int) -> Vector2:
		var cell: Vector2 = CARD_SIZE + Vector2(CARD_GAP, CARD_GAP)
		var column: int = card % _grid.x
		var row: int = _row_of(card)
		# A short last row is centred under the others.
		var cards_in_row: int = mini(_grid.x, _faces.size() - row * _grid.x)
		var row_width: float = cards_in_row * cell.x
		var left: float = (size.x - row_width) / 2.0
		var top: float = (size.y - _grid.y * cell.y) / 2.0
		return Vector2(left + (column + 0.5) * cell.x, top + (row + 0.5) * cell.y)

	# Where `card` sits on the grid, as shares of its width and height: (0, 0) top left to (1, 1) bottom right.
	func card_place_share(card: int) -> Vector2:
		var column_share: float = 0.5
		if _grid.x > 1:
			column_share = float(card % _grid.x) / (_grid.x - 1)
		var row_share: float = 0.5
		if _grid.y > 1:
			row_share = float(_row_of(card)) / (_grid.y - 1)
		return Vector2(column_share, row_share)

	func _row_of(card: int) -> int:
		return floori(float(card) / _grid.x)

	func card_at(point: Vector2) -> int:
		for card: int in _faces.size():
			if Rect2(card_centre(card) - CARD_SIZE / 2.0, CARD_SIZE).has_point(point):
				return card
		return MemoryPairsGame.NO_CARD

	func _gui_input(event: InputEvent) -> void:
		var mouse: InputEventMouse = event as InputEventMouse
		if mouse == null or not can_choose:
			return
		var card: int = card_at(mouse.position)
		if card == MemoryPairsGame.NO_CARD:
			return
		cursor = card
		var click: InputEventMouseButton = event as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			card_chosen.emit(card)

	func _process(delta: float) -> void:
		var step: float = delta / TURN_SECS
		for card: int in _turned.size():
			_turned[card] = move_toward(_turned[card], 1.0 if _wanted_up[card] else 0.0, step)
		queue_redraw()

	func _draw() -> void:
		for card: int in _faces.size():
			_draw_card(card)
		draw_set_transform(Vector2(shake_x, 0.0))
		if can_choose:
			var outline: Rect2 = Rect2(card_centre(cursor) - CARD_SIZE / 2.0, CARD_SIZE).grow(3.0)
			draw_rect(outline, style.mark_colour(Color.WHITE), false, 2.0)

	func _draw_card(card: int) -> void:
		var width_share: float = absf(2.0 * _turned[card] - 1.0)
		if width_share < THINNEST_DRAWN_SHARE:
			return
		var grown: float = 1.0 + (PULSE_GROWTH * pulse if card in _pulsing else 0.0)
		draw_set_transform(
			card_centre(card) + Vector2(shake_x, 0.0), 0.0, Vector2(width_share, 1.0) * grown
		)
		var rect: Rect2 = Rect2(-CARD_SIZE / 2.0, CARD_SIZE)
		if _turned[card] > 0.5:
			_draw_face(rect, card)
		else:
			_draw_back(rect)

	# A picture fills the card's face, cropped from its middle to the card's shape.
	func _draw_picture(picture: Texture2D, into: Rect2, alpha: float) -> void:
		var from: Rect2 = MiniGameDraw.centre_crop(picture.get_size(), into.size)
		draw_texture_rect_region(picture, into, from, Color(1.0, 1.0, 1.0, alpha))

	func _draw_back(rect: Rect2) -> void:
		MiniGameDraw.slab(self, rect, style.surface_card, style)
		draw_rect(rect, accent, false, 2.0)
		var inner: Rect2 = rect.grow(-BACK_INSET)
		var pattern: Color = Color(accent, BACK_PATTERN_ALPHA)
		draw_rect(inner, pattern, false, 1.5)
		draw_line(inner.position, inner.end, pattern, 1.5)
		draw_line(
			Vector2(inner.end.x, inner.position.y),
			Vector2(inner.position.x, inner.end.y),
			pattern,
			1.5
		)

	# A found pair stays up but steps back, with a brighter edge, so what is left to find stands out.
	func _draw_face(rect: Rect2, card: int) -> void:
		MiniGameDraw.well(self, rect, style)
		MiniGameDraw.well_edge(self, rect, style)
		var found: bool = _matched[card]
		var glyph: int = _faces[card]
		var faded: float = MATCHED_ALPHA if found else 1.0
		if pictures.has(glyph):
			_draw_picture(pictures[glyph], rect.grow(-PICTURE_INSET), faded)
		else:
			var colour: Color = accent if glyph % 2 == 0 else style.glow
			colour = Color(colour, colour.a * faded)
			MemoryGlyphs.draw(self, glyph, Vector2.ZERO, GLYPH_RADIUS, colour, style.surface_deep)
		draw_rect(rect, style.mark_colour(UITheme.AMBER) if found else accent, false, 2.0)
