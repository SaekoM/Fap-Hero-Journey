class_name SlidePuzzleView
extends VBoxContainer

# Slide Puzzle's play view: the scrambled picture on a board, with a small copy of the finished picture beside it
# when the creator allows one. The rules live in SlidePuzzleGame; this view feeds it slides and the clock, draws
# the board, and stages the ending. MiniGameScreen owns the intro and the result card.
#
# With the player's MINI-GAME ASSIST on, a click picks a tile and a second click swaps the two (owner, 2026-11-12).
#
# Device (approved by the owner, 2026-11-12; MINIGAMES_DESIGN.md → "Device"): a slow stroke throughout, whose
# length grows with the tiles in place: short when scrambled, full when one move from done, which the picture shows
# too. Each slide leans the way the tile went, sideways for left and right and tilt for up and down, then back to
# centre. Solved, a twist sweep and a nod, and it eases home; out of time, it stops.

signal finished(score: int, headline: String)
# True while the game waits on the player with no clock of its own running against them.
signal waiting_changed(is_waiting: bool)

const SLIDE_HINT: String = "CLICK A TILE BESIDE THE GAP, OR PRESS AN ARROW KEY TO SLIDE A TILE THAT WAY"
const SWAP_HINT: String = "ASSIST: CLICK ANY TWO TILES TO SWAP THEM. THE ARROW KEYS STILL SLIDE"
const STATUS_FONT_SIZE: int = 15
const FEEDBACK_FONT_SIZE: int = 17
const FEEDBACK_HEIGHT: float = 30.0
const SOLVED_HOLD_SECS: float = 2.2
const FAILED_HOLD_SECS: float = 1.3
# The last seconds of a timed game, as on Safe-Cracker's clock.
const FINAL_STRETCH_SECS: int = 10
const FINAL_TICK_PITCH: float = 0.7
const SLIDE_TICK_PITCH: float = 1.1
const IN_PLACE_TICK_PITCH: float = 1.6
const SOLVED_STING_PITCH: float = 1.2

const STROKE_HALF_CYCLE_MS: int = 1300
# The stroke's length, as a share of the range: this with no tile in place, all of it one move from done.
const SHORTEST_STROKE: float = 20.0

var _definition: Dictionary
var _game: SlidePuzzleGame
var _device: MiniGameDevice
var _character: GameCharacterView = null  # stands outside the panel; owned by MiniGameScreen
var _style: JourneyStyle = null
var _accent: Color = Color.WHITE

var _done: bool = false
var _played_ms: float = 0.0
var _final_tick_second: int = -1
var _picked_cell: int = -1  # the first tile of a swap, waiting for the second

var _board: PuzzleBoard
var _moves_label: Label
var _in_place_label: Label
var _timer_label: Label
var _feedback: Label


func setup(
	definition: Dictionary,
	game: SlidePuzzleGame,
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
	_build(load_picture(definition.get("picture", [])))
	_refresh()
	waiting_changed.emit(true)


# The puzzle's picture, or null when it has none or it can't be loaded. The board then shows numbered tiles, so
# the game is still playable.
static func load_picture(paths: Array) -> Texture2D:
	if paths.is_empty():
		return null
	var image: Image = JourneyData.load_image_smart(str(paths[0]))
	return ImageTexture.create_from_image(image) if image != null else null


func _build(picture: Texture2D) -> void:
	var status: HBoxContainer = HBoxContainer.new()
	status.alignment = BoxContainer.ALIGNMENT_CENTER
	status.add_theme_constant_override("separation", 28)
	add_child(status)
	_moves_label = _label(_style.text_dim, STATUS_FONT_SIZE)
	status.add_child(_moves_label)
	_in_place_label = _label(_accent, STATUS_FONT_SIZE)
	status.add_child(_in_place_label)
	_timer_label = _label(_style.text_dim, STATUS_FONT_SIZE)
	_timer_label.visible = _game.time_limit_ms() > 0
	status.add_child(_timer_label)

	var table: HBoxContainer = HBoxContainer.new()
	table.alignment = BoxContainer.ALIGNMENT_CENTER
	table.add_theme_constant_override("separation", 18)
	add_child(table)
	var knobs: Dictionary = _definition["knobs"]
	_board = PuzzleBoard.new()
	_board.style = _style
	_board.accent = _accent
	_board.picture = picture
	# Without a picture the numbers are all there is to go by.
	_board.show_numbers = bool(knobs["show_numbers"]) or picture == null
	_board.lay_out(_game)
	_board.cell_chosen.connect(_on_cell_chosen)
	table.add_child(_board)
	if bool(knobs["show_picture"]) and picture != null:
		var finished_picture: FinishedPicture = FinishedPicture.new()
		finished_picture.style = _style
		finished_picture.picture = picture
		finished_picture.shape = Vector2(_game.grid)
		table.add_child(finished_picture)

	_feedback = _label(UITheme.AMBER, FEEDBACK_FONT_SIZE)
	_feedback.custom_minimum_size = Vector2(0.0, FEEDBACK_HEIGHT)
	add_child(_feedback)
	var hint: Label = _label(_style.text_dim, 13)
	hint.text = SWAP_HINT if _game.allows_swap else SLIDE_HINT
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)


func _process(delta: float) -> void:
	if _done:
		return
	_played_ms += delta * 1000.0
	_game.advance_to(int(_played_ms))
	_refresh_timer()
	if _game.is_finished():
		_end()


# ── Playing ──────────────────────────────────────────────────────────────────


# An arrow key slides a tile that way. Returns whether it used the event.
func handle_input(event: InputEvent) -> bool:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or _done:
		return false
	match key.keycode:
		KEY_LEFT:
			_slide(Vector2i.LEFT)
		KEY_RIGHT:
			_slide(Vector2i.RIGHT)
		KEY_UP:
			_slide(Vector2i.UP)
		KEY_DOWN:
			_slide(Vector2i.DOWN)
		_:
			return false
	return true


func _slide(direction: Vector2i) -> void:
	if not _done and _game.slide(direction):
		_after_slide(direction)


# A click on a tile: it slides into the gap if it is beside it. With the assist, it is picked instead, and a click
# on a second tile swaps the two.
func _on_cell_chosen(cell: int) -> void:
	if _done:
		return
	if not _game.allows_swap:
		var direction: Vector2i = _game.slide_cell(cell)
		if direction != Vector2i.ZERO:
			_after_slide(direction)
		return
	if _picked_cell < 0:
		_pick(cell)
	elif cell == _picked_cell:
		_pick(-1)
	else:
		var swapped: bool = _game.swap(_picked_cell, cell)
		_pick(-1)
		if swapped:
			_after_move()


func _pick(cell: int) -> void:
	_picked_cell = cell
	_board.picked_cell = cell


func _after_slide(direction: Vector2i) -> void:
	_device.play_axis_moves(MiniGameAxes.slide_lean(direction, _device.has_axis(MiniGameAxes.SWAY)))
	_after_move()


# The board changed. A tile that just came home ticks higher, so progress can be heard.
func _after_move() -> void:
	var in_place_before: int = _board.tiles_in_place
	_board.show_game(_game)
	var came_home: bool = _game.tiles_in_place() > in_place_before
	UISound.dial_tick(IN_PLACE_TICK_PITCH if came_home else SLIDE_TICK_PITCH)
	_refresh()
	if _game.is_finished():
		_end()


# ── The ending ───────────────────────────────────────────────────────────────


func _end() -> void:
	if _done:
		return
	_done = true
	_board.can_choose = false
	_pick(-1)
	waiting_changed.emit(false)
	var solved: bool = _game.end_reason == SlidePuzzleGame.END_SOLVED
	var headline: String = _word("solved") if solved else "TIME'S UP"
	if solved:
		_board.complete()
		UISound.win_sting(SOLVED_STING_PITCH, true)
		MiniGameFx.burst(_board, _board.size / 2.0, 1.0, _style)
		MiniGameFx.show_banner(self, _word("solved"), SOLVED_HOLD_SECS, _style)
		_device.play_axis_moves_then(MiniGameAxes.solved_flourish(), _device.ease_out)
	else:
		UISound.bust_sting()
		_device.stop()
	if _character != null:
		_character.show_moment("solved" if solved else "failed")
	_feedback.text = headline
	await get_tree().create_timer(SOLVED_HOLD_SECS if solved else FAILED_HOLD_SECS).timeout
	if is_inside_tree():
		finished.emit(_game.score(), headline)


# ── Showing it ───────────────────────────────────────────────────────────────


func _refresh() -> void:
	_moves_label.text = "%s  %d" % [_word("moves"), _game.moves]
	_in_place_label.text = (
		"%s  %d / %d" % [_word("in_place"), _game.tiles_in_place(), _game.tile_count()]
	)
	_refresh_timer()
	if not _game.is_finished():
		var depth: float = stroke_depth(_game.tiles_in_place(), _game.tile_count())
		_device.hold(roundi(50.0 - depth / 2.0), roundi(50.0 + depth / 2.0), STROKE_HALF_CYCLE_MS)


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


# The stroke's length with `in_place` of `tile_count` tiles where they belong, as a share of the range, 0-100:
# shortest with none, and all of it once only one tile is out.
static func stroke_depth(in_place: int, tile_count: int) -> float:
	var share: float = clampf(float(in_place) / maxi(1, tile_count - 1), 0.0, 1.0)
	return lerpf(SHORTEST_STROKE, 100.0, share)


# One of this game's words: the creator's if they changed it, otherwise the app's own (MiniGameWords).
func _word(key: String) -> String:
	return MiniGameWords.word(_definition, key)


func _label(colour: Color, font_size: int) -> Label:
	var label: Label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style.style_label(label, colour, UITheme.story_font_size(font_size))
	return label


# The board: each tile is its part of the picture, gliding to wherever the game has it.
class PuzzleBoard:
	extends Control

	signal cell_chosen(cell: int)

	# The board is the largest that fits this with square tiles.
	const LARGEST_BOARD: Vector2 = Vector2(396.0, 348.0)
	const GLIDE_SECS: float = 0.12
	const TILE_GAP: float = 2.0
	const NUMBER_FONT_SIZE: int = 20
	const NUMBER_PLATE_RADIUS: float = 15.0
	const COMPLETE_SECS: float = 0.5

	# The game's style; the view sets it. Until then, the app's own.
	var style: JourneyStyle = JourneyStyle.app_style()
	var accent: Color = Color.WHITE
	var picture: Texture2D = null
	var show_numbers: bool = false
	var can_choose: bool = true
	var picked_cell: int = -1  # the first tile of a swap
	var tiles_in_place: int = 0
	var completed: float = 0.0  # the last piece fading in once the picture is whole

	var _grid: Vector2i = Vector2i(3, 3)
	var _tiles: Array[int] = []  # the tile in each cell
	var _shown_at: Array[Vector2] = []  # where each tile is drawn, in cells; glides to its cell

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func lay_out(game: SlidePuzzleGame) -> void:
		_grid = game.grid
		var tile: float = minf(LARGEST_BOARD.x / _grid.x, LARGEST_BOARD.y / _grid.y)
		custom_minimum_size = Vector2(tile * _grid.x, tile * _grid.y)
		_shown_at.resize(_grid.x * _grid.y)
		show_game(game)
		# The start is shown as it is, not gliding in from the corner.
		for cell: int in _tiles.size():
			_shown_at[_tiles[cell]] = _cell_place(cell)

	func show_game(game: SlidePuzzleGame) -> void:
		_tiles = game.tiles.duplicate()
		tiles_in_place = game.tiles_in_place()

	# The picture is whole: the piece the gap stood for fades in.
	func complete() -> void:
		create_tween().tween_property(self, "completed", 1.0, COMPLETE_SECS)

	func cell_at(point: Vector2) -> int:
		var tile: Vector2 = _tile_size()
		var place: Vector2i = Vector2i(floori(point.x / tile.x), floori(point.y / tile.y))
		if place.x < 0 or place.x >= _grid.x or place.y < 0 or place.y >= _grid.y:
			return -1
		return place.y * _grid.x + place.x

	func _gui_input(event: InputEvent) -> void:
		var click: InputEventMouseButton = event as InputEventMouseButton
		if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
			return
		var cell: int = cell_at(click.position)
		if can_choose and cell >= 0:
			accept_event()
			cell_chosen.emit(cell)

	func _process(delta: float) -> void:
		var step: float = delta / GLIDE_SECS
		for cell: int in _tiles.size():
			var tile: int = _tiles[cell]
			_shown_at[tile] = _shown_at[tile].move_toward(_cell_place(cell), step)
		queue_redraw()

	func _cell_place(cell: int) -> Vector2:
		return Vector2(cell % _grid.x, floori(float(cell) / _grid.x))

	func _tile_size() -> Vector2:
		return Vector2(size.x / _grid.x, size.y / _grid.y)

	func _draw() -> void:
		MiniGameDraw.well(self, Rect2(Vector2.ZERO, size), style)
		var gap_tile: int = _tiles.size() - 1
		for tile: int in _tiles.size():
			if tile != gap_tile:
				_draw_tile(tile, 1.0)
		if completed > 0.0:
			_draw_tile(gap_tile, completed)
		MiniGameDraw.well_edge(self, Rect2(Vector2.ZERO, size), style)
		if picked_cell >= 0:
			var picked: Rect2 = Rect2(_cell_place(picked_cell) * _tile_size(), _tile_size())
			draw_rect(picked.grow(-2.0), style.mark_colour(Color.WHITE), false, 4.0)

	func _draw_tile(tile: int, alpha: float) -> void:
		var tile_size: Vector2 = _tile_size()
		# Once the picture is whole the gaps between its tiles close.
		var gap: float = TILE_GAP * (1.0 - completed)
		var rect: Rect2 = Rect2(_shown_at[tile] * tile_size, tile_size).grow(-gap / 2.0)
		if picture != null:
			var whole: Rect2 = MiniGameDraw.centre_crop(picture.get_size(), size)
			var part: Vector2 = whole.size / Vector2(_grid)
			var from: Rect2 = Rect2(whole.position + _cell_place(tile) * part, part)
			draw_texture_rect_region(picture, rect, from, Color(1.0, 1.0, 1.0, alpha))
		else:
			MiniGameDraw.slab(self, rect, Color(style.surface_card, alpha), style)
			draw_rect(rect, Color(accent, alpha), false, 2.0)
		if show_numbers and completed < 1.0:
			_draw_number(tile, rect, alpha * (1.0 - completed))

	# The tile's number on a dark plate, so it reads on any picture.
	func _draw_number(tile: int, rect: Rect2, alpha: float) -> void:
		var font: Font = get_theme_font("font", "Label")
		var centre: Vector2 = rect.get_center()
		if picture != null:
			draw_circle(centre, NUMBER_PLATE_RADIUS, Color(0.0, 0.0, 0.0, 0.6 * alpha))
		var colour: Color = Color.WHITE if picture != null else style.text
		draw_string(
			font,
			Vector2(rect.position.x, centre.y + NUMBER_FONT_SIZE * 0.35),
			str(tile + 1),
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x,
			NUMBER_FONT_SIZE,
			Color(colour, alpha)
		)


# A small copy of the finished picture, cropped to the board's shape, for the player to work towards.
class FinishedPicture:
	extends Control

	const WIDTH: float = 120.0

	var style: JourneyStyle = JourneyStyle.app_style()
	var picture: Texture2D = null
	var shape: Vector2 = Vector2.ONE:  # the board's columns and rows
		set(value):
			shape = value
			custom_minimum_size = Vector2(WIDTH, WIDTH * value.y / value.x)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		if picture == null:
			return
		var into: Rect2 = Rect2(Vector2.ZERO, custom_minimum_size)
		draw_texture_rect_region(
			picture, into, MiniGameDraw.centre_crop(picture.get_size(), into.size)
		)
		draw_rect(into, style.edge_light, false, 1.0)
