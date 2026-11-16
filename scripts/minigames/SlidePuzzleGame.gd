class_name SlidePuzzleGame
extends RefCounted

# Slide Puzzle (Puzzle family, node host, skill): a picture cut into tiles with one gap. The player slides tiles
# into the gap until the picture is whole. Rules and scoring: MINIGAMES_DESIGN.md → "Slide Puzzle".
#
# Pure state machine, and always solvable: the start is made by sliding from the solved picture with seeded legal
# moves, never undoing the last one, and is never the solved picture itself. All or nothing: solved scores 100,
# anything else 0.
#
# A cell is a place on the board, numbered row by row from the top left. A tile is named by the cell it belongs in,
# and the gap belongs in the last cell.

const KIND: String = "slide_puzzle"

# {knob: [min, max, default]}
const KNOB_RANGES: Dictionary = {
	"shuffle_moves": [10, 200, 40],
	"time_limit_s": [0, 300, 120],
}

# The boards a puzzle can have, as (columns, rows), in the order the editor offers them.
const GRIDS: Dictionary = {
	"3x3": Vector2i(3, 3),
	"4x3": Vector2i(4, 3),
	"3x4": Vector2i(3, 4),
	"4x4": Vector2i(4, 4),
}
const DEFAULT_GRID: String = "3x3"

const END_NONE: String = ""
const END_SOLVED: String = "solved"
const END_TIME: String = "time"

# A start that slid back to the solved picture is slid on, this many times at most.
const UNSOLVE_TRIES: int = 8

var grid: Vector2i = Vector2i(3, 3)
var tiles: Array[int] = []  # the tile in each cell
var moves: int = 0  # slides and swaps the player has made
var end_reason: String = END_NONE
# The player's assist: any two tiles may trade places.
var allows_swap: bool = false

var _time_limit_ms: int = 0


static func normalize_knobs(raw: Dictionary) -> Dictionary:
	var knobs: Dictionary = {}
	for knob: String in KNOB_RANGES:
		var bounds: Array = KNOB_RANGES[knob]
		knobs[knob] = clampi(int(raw.get(knob, bounds[2])), int(bounds[0]), int(bounds[1]))
	var grid_id: String = str(raw.get("grid", DEFAULT_GRID))
	knobs["grid"] = grid_id if GRIDS.has(grid_id) else DEFAULT_GRID
	knobs["show_numbers"] = bool(raw.get("show_numbers", false))
	knobs["show_picture"] = bool(raw.get("show_picture", true))
	return knobs


# Every score a game with these knobs can end on, as {score: true}: solved, or out of time when there is a limit.
static func reachable_scores(raw_knobs: Dictionary) -> Dictionary:
	var scores: Dictionary = {100: true}
	if int(normalize_knobs(raw_knobs)["time_limit_s"]) > 0:
		scores[0] = true
	return scores


# `time_scale` is the player's assist: more time, and any two tiles may trade places.
func _init(raw_knobs: Dictionary, rng_seed: int, time_scale: float = 1.0) -> void:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	grid = GRIDS[knobs["grid"]]
	_time_limit_ms = roundi(int(knobs["time_limit_s"]) * 1000.0 * time_scale)
	allows_swap = time_scale > 1.0
	for cell: int in grid.x * grid.y:
		tiles.append(cell)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed
	var last: Vector2i = Vector2i.ZERO
	for _move in int(knobs["shuffle_moves"]):
		last = _scramble_once(rng, last)
	for _try in UNSOLVE_TRIES:
		if not is_solved():
			break
		last = _scramble_once(rng, last)


# One legal slide drawn from the seed, never the one that would undo `last`. Returns the slide made.
func _scramble_once(rng: RandomNumberGenerator, last: Vector2i) -> Vector2i:
	var choices: Array[Vector2i] = []
	for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if direction != -last and _can_slide(direction):
			choices.append(direction)
	var chosen: Vector2i = choices[rng.randi_range(0, choices.size() - 1)]
	_slide_tile(chosen)
	return chosen


# ── Input ────────────────────────────────────────────────────────────────────


# Slides the tile beside the gap that can move in `direction`. Returns whether there was one.
func slide(direction: Vector2i) -> bool:
	if is_finished() or not _can_slide(direction):
		return false
	_slide_tile(direction)
	_count_move()
	return true


# Slides the tile in `cell` into the gap, if it is beside it. Returns the way it went, or ZERO if it couldn't.
func slide_cell(cell: int) -> Vector2i:
	if cell < 0 or cell >= tiles.size():
		return Vector2i.ZERO
	var direction: Vector2i = cell_place(gap_cell()) - cell_place(cell)
	if absi(direction.x) + absi(direction.y) != 1:
		return Vector2i.ZERO
	return direction if slide(direction) else Vector2i.ZERO


# The player's assist: the tiles in two cells trade places. Returns whether they did.
func swap(one: int, other: int) -> bool:
	var on_board: bool = one >= 0 and one < tiles.size() and other >= 0 and other < tiles.size()
	if is_finished() or not allows_swap or not on_board or one == other:
		return false
	var held: int = tiles[one]
	tiles[one] = tiles[other]
	tiles[other] = held
	_count_move()
	return true


# Ends the game once its time is up, unsolved.
func advance_to(elapsed_ms: int) -> void:
	if not is_finished() and _time_limit_ms > 0 and elapsed_ms >= _time_limit_ms:
		end_reason = END_TIME


func _count_move() -> void:
	moves += 1
	if is_solved():
		end_reason = END_SOLVED


# Whether a tile sits where it could move in `direction` into the gap.
func _can_slide(direction: Vector2i) -> bool:
	var from: Vector2i = cell_place(gap_cell()) - direction
	return from.x >= 0 and from.x < grid.x and from.y >= 0 and from.y < grid.y


func _slide_tile(direction: Vector2i) -> void:
	var gap: int = gap_cell()
	var from_place: Vector2i = cell_place(gap) - direction
	var from: int = from_place.y * grid.x + from_place.x
	tiles[gap] = tiles[from]
	tiles[from] = gap_tile()


# ── Reading the game ─────────────────────────────────────────────────────────


# The tile that is the gap: the one that belongs in the last cell.
func gap_tile() -> int:
	return tiles.size() - 1


# The cell the gap is in now.
func gap_cell() -> int:
	return tiles.find(gap_tile())


# A cell's (column, row).
func cell_place(cell: int) -> Vector2i:
	return Vector2i(cell % grid.x, floori(float(cell) / grid.x))


# How many tiles the picture is cut into, not counting the gap.
func tile_count() -> int:
	return tiles.size() - 1


# How many tiles are where they belong.
func tiles_in_place() -> int:
	var in_place: int = 0
	for cell: int in tiles.size():
		if tiles[cell] == cell and tiles[cell] != gap_tile():
			in_place += 1
	return in_place


func is_solved() -> bool:
	for cell: int in tiles.size():
		if tiles[cell] != cell:
			return false
	return true


func time_limit_ms() -> int:
	return _time_limit_ms


func is_finished() -> bool:
	return end_reason != END_NONE


# 100 solved, 0 otherwise.
func score() -> int:
	return 100 if end_reason == END_SOLVED else 0
