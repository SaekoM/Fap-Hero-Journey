extends GdUnitTestSuite

# Slide Puzzle: the pure game (SlidePuzzleGame), what its view asks of the device, and how it sits in the library.
# Nothing here reaches hardware.

const RecordingDevice = preload("res://tests/recording_device.gd")

const MANY_SEEDS: int = 40
const EVERY_WAY: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]


# A game put back to the finished picture and then slid once, so one known slide solves it.
func _one_move_from_solved(knobs: Dictionary = {}, time_scale: float = 1.0) -> SlidePuzzleGame:
	var game: SlidePuzzleGame = SlidePuzzleGame.new(knobs, 1, time_scale)
	for cell: int in game.tiles.size():
		game.tiles[cell] = cell
	game._slide_tile(Vector2i.RIGHT)  # the gap is now one cell left of home
	return game


func _view(device: MiniGameDevice, game: SlidePuzzleGame) -> SlidePuzzleView:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": SlidePuzzleGame.KIND}
	)
	var view: SlidePuzzleView = auto_free(SlidePuzzleView.new())
	add_child(view)
	view.setup(definition, game, device, null)
	return view


# ── The board ────────────────────────────────────────────────────────────────


func test_knobs_are_clamped_and_default() -> void:
	var knobs: Dictionary = SlidePuzzleGame.normalize_knobs({"shuffle_moves": 1, "grid": "9x9"})
	assert_int(knobs["shuffle_moves"]).is_equal(10)
	assert_str(knobs["grid"]).is_equal("3x3")
	assert_int(knobs["time_limit_s"]).is_equal(120)
	assert_bool(knobs["show_numbers"]).is_false()
	assert_bool(knobs["show_picture"]).is_true()


func test_every_board_holds_each_tile_once() -> void:
	for grid_id: String in SlidePuzzleGame.GRIDS:
		var game: SlidePuzzleGame = SlidePuzzleGame.new({"grid": grid_id}, 2)
		var grid: Vector2i = SlidePuzzleGame.GRIDS[grid_id]
		assert_int(game.tiles.size()).is_equal(grid.x * grid.y)
		var sorted: Array = game.tiles.duplicate()
		sorted.sort()
		assert_array(sorted).is_equal(range(grid.x * grid.y))


func test_the_start_is_never_the_finished_picture_and_keeps_the_seed() -> void:
	for rng_seed: int in MANY_SEEDS:
		assert_bool(SlidePuzzleGame.new({"shuffle_moves": 10}, rng_seed).is_solved()).is_false()
	assert_array(SlidePuzzleGame.new({}, 7).tiles).is_equal(SlidePuzzleGame.new({}, 7).tiles)
	assert_array(SlidePuzzleGame.new({}, 7).tiles).is_not_equal(SlidePuzzleGame.new({}, 8).tiles)


# The start is made by sliding from the finished picture, so sliding can always undo it. A board reached only by
# legal slides keeps the parity of the finished one: its swaps and the gap's rows from home always add up even.
func test_every_start_can_be_solved() -> void:
	for grid_id: String in SlidePuzzleGame.GRIDS:
		for rng_seed: int in MANY_SEEDS:
			var game: SlidePuzzleGame = SlidePuzzleGame.new(
				{"grid": grid_id, "shuffle_moves": 60}, rng_seed
			)
			var swaps_needed: int = 0
			var left: Array = game.tiles.duplicate()
			for cell: int in left.size():
				while left[cell] != cell:
					var other: int = left[cell]
					left[cell] = left[other]
					left[other] = other
					swaps_needed += 1
			var gap_from_home: Vector2i = (
				game.cell_place(game.gap_cell()) - game.cell_place(game.gap_tile())
			)
			var gap_steps: int = absi(gap_from_home.x) + absi(gap_from_home.y)
			assert_int((swaps_needed + gap_steps) % 2).is_equal(0)


# ── Sliding ──────────────────────────────────────────────────────────────────


func test_a_tile_slides_into_the_gap_and_nothing_else_moves() -> void:
	var game: SlidePuzzleGame = _one_move_from_solved()
	var gap_before: int = game.gap_cell()
	assert_bool(game.slide(Vector2i.LEFT)).is_true()
	assert_int(game.gap_cell()).is_equal(gap_before + 1)
	assert_int(game.moves).is_equal(1)


func test_a_slide_off_the_board_does_nothing() -> void:
	var game: SlidePuzzleGame = SlidePuzzleGame.new({}, 3)
	var slid: int = 0
	for direction: Vector2i in EVERY_WAY:
		var before: Array = game.tiles.duplicate()
		if game.slide(direction):
			slid += 1
			game.slide(-direction)  # put it back
		else:
			assert_array(game.tiles).is_equal(before)
	assert_bool(slid >= 2 and slid <= 4).is_true()


func test_a_click_slides_only_a_tile_beside_the_gap() -> void:
	var game: SlidePuzzleGame = _one_move_from_solved()
	var gap: int = game.gap_cell()
	assert_that(game.slide_cell(0)).is_equal(Vector2i.ZERO)  # the far corner
	assert_that(game.slide_cell(gap)).is_equal(Vector2i.ZERO)
	assert_that(game.slide_cell(99)).is_equal(Vector2i.ZERO)
	assert_that(game.slide_cell(gap + 1)).is_equal(Vector2i.LEFT)
	assert_bool(game.is_solved()).is_true()


func test_the_last_slide_solves_it_for_the_full_score() -> void:
	var game: SlidePuzzleGame = _one_move_from_solved()
	assert_int(game.tiles_in_place()).is_equal(game.tile_count() - 1)
	assert_int(game.score()).is_equal(0)
	game.slide(Vector2i.LEFT)
	assert_str(game.end_reason).is_equal(SlidePuzzleGame.END_SOLVED)
	assert_int(game.score()).is_equal(100)
	assert_bool(game.slide(Vector2i.RIGHT)).is_false()  # it is over


# All or nothing: one move from done is still nothing when time runs out.
func test_out_of_time_scores_nothing_and_the_assist_gives_more() -> void:
	var game: SlidePuzzleGame = _one_move_from_solved({"time_limit_s": 10})
	game.advance_to(9999)
	assert_bool(game.is_finished()).is_false()
	game.advance_to(10000)
	assert_str(game.end_reason).is_equal(SlidePuzzleGame.END_TIME)
	assert_int(game.score()).is_equal(0)
	var assisted: SlidePuzzleGame = _one_move_from_solved({"time_limit_s": 10}, 1.5)
	assisted.advance_to(12000)
	assert_bool(assisted.is_finished()).is_false()


func test_any_two_tiles_swap_only_with_the_assist() -> void:
	var plain: SlidePuzzleGame = SlidePuzzleGame.new({}, 5)
	var before: Array = plain.tiles.duplicate()
	assert_bool(plain.swap(0, 4)).is_false()
	assert_array(plain.tiles).is_equal(before)
	var assisted: SlidePuzzleGame = SlidePuzzleGame.new({}, 5, 1.5)
	assert_bool(assisted.swap(0, 4)).is_true()
	assert_int(assisted.tiles[0]).is_equal(before[4])
	assert_int(assisted.tiles[4]).is_equal(before[0])
	assert_bool(assisted.swap(2, 2)).is_false()
	assert_bool(assisted.swap(0, 99)).is_false()


func test_a_swap_can_finish_the_picture() -> void:
	var game: SlidePuzzleGame = _one_move_from_solved({}, 1.5)
	game.swap(game.gap_cell(), game.gap_cell() + 1)
	assert_str(game.end_reason).is_equal(SlidePuzzleGame.END_SOLVED)


# ── The library ──────────────────────────────────────────────────────────────


func test_a_definition_survives_the_library() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(SlidePuzzleGame.KIND)
	definition["knobs"]["grid"] = "4x3"
	definition["knobs"]["show_numbers"] = true
	definition["knobs"]["show_picture"] = false
	definition["picture"] = ["C:/art/vault.png", "C:/art/extra.png"]
	definition["words"] = {"solved": "Restored"}
	var loaded: Dictionary = MiniGameLibrary.normalize_definition(definition)
	assert_str(loaded["kind"]).is_equal(SlidePuzzleGame.KIND)
	assert_str(loaded["knobs"]["grid"]).is_equal("4x3")
	assert_bool(loaded["knobs"]["show_numbers"]).is_true()
	assert_bool(loaded["knobs"]["show_picture"]).is_false()
	assert_array(loaded["picture"]).is_equal(["C:/art/vault.png"])  # a puzzle has one picture
	assert_str(MiniGameWords.word(loaded, "solved")).is_equal("RESTORED")


# All or nothing, so a new puzzle starts with the only two tiers a score can land in.
func test_a_new_puzzle_starts_with_fail_and_solved() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(SlidePuzzleGame.KIND)
	var tiers: Array = definition["tiers"]
	(
		assert_array(tiers.map(func(tier: Dictionary) -> String: return tier["id"]))
		. is_equal(["fail", "solved"])
	)
	assert_int(tiers[1]["min_score"]).is_equal(100)
	assert_array(MiniGameLibrary.unreachable_tiers(definition)).is_empty()


func test_a_tier_between_nothing_and_solved_can_never_be_reached() -> void:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{
			"kind": SlidePuzzleGame.KIND,
			"tiers":
			[
				{"id": "fail", "min_score": 0},
				{"id": "half", "min_score": 50},
				{"id": "solved", "min_score": 100}
			]
		}
	)
	var unreachable: Array = MiniGameLibrary.unreachable_tiers(definition)
	var ids: Array = unreachable.map(func(tier: Dictionary) -> String: return tier["id"])
	assert_array(ids).is_equal(["half"])


func test_placing_a_slide_puzzle_needs_the_build_that_plays_it() -> void:
	var library: Array = [{"id": "puzzle", "kind": SlidePuzzleGame.KIND}]
	var graph: Dictionary = {"nodes": {"a": {"type": "minigame", "data": {"game": "puzzle"}}}}
	var newest: Array = MiniGameLibrary.KINDS_FROM_0_9_4
	assert_bool(JourneyData.graph_places_a_game_of(graph, library, newest)).is_true()


func test_a_puzzle_without_a_picture_is_caught_before_the_save() -> void:
	var bare: Dictionary = MiniGameLibrary.new_definition(SlidePuzzleGame.KIND)
	assert_bool(MiniGameLibrary.lacks_its_picture(bare)).is_true()
	bare["picture"] = ["C:/art/vault.png"]
	assert_bool(MiniGameLibrary.lacks_its_picture(bare)).is_false()
	var pairs: Dictionary = MiniGameLibrary.new_definition(MemoryPairsGame.KIND)
	assert_bool(MiniGameLibrary.lacks_its_picture(pairs)).is_false()


# ── The device ───────────────────────────────────────────────────────────────


func test_the_stroke_lengthens_with_the_tiles_in_place() -> void:
	assert_float(SlidePuzzleView.stroke_depth(0, 8)).is_equal(SlidePuzzleView.SHORTEST_STROKE)
	assert_float(SlidePuzzleView.stroke_depth(7, 8)).is_equal(100.0)  # one move from done
	assert_bool(SlidePuzzleView.stroke_depth(3, 8) < SlidePuzzleView.stroke_depth(5, 8)).is_true()


func test_the_lean_goes_the_way_the_tile_went_and_comes_back() -> void:
	var right: Array[Dictionary] = MiniGameAxes.slide_lean(Vector2i.RIGHT, true)
	# The right of the screen is the low end of the axis: that is the player's right on a device.
	assert_float(right[0]["positions"][MiniGameAxes.SWAY]).is_equal(
		MiniGameAxes.CENTRE - MiniGameAxes.SLIDE_LEAN_REACH
	)
	assert_float(right[1]["positions"][MiniGameAxes.SWAY]).is_equal(MiniGameAxes.CENTRE)
	var left: Array[Dictionary] = MiniGameAxes.slide_lean(Vector2i.LEFT, false)
	assert_float(left[0]["positions"][MiniGameAxes.ROLL]).is_equal(
		MiniGameAxes.CENTRE + MiniGameAxes.SLIDE_LEAN_REACH
	)
	var up: Array[Dictionary] = MiniGameAxes.slide_lean(Vector2i.UP, true)
	assert_float(up[0]["positions"][MiniGameAxes.PITCH]).is_equal(
		MiniGameAxes.CENTRE + MiniGameAxes.SLIDE_LEAN_REACH
	)


func test_a_slide_leans_and_the_last_one_sweeps_nods_and_eases_home() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: SlidePuzzleView = _view(device, _one_move_from_solved({"time_limit_s": 0}))
	assert_int(device.held_half_cycles_ms[0]).is_equal(SlidePuzzleView.STROKE_HALF_CYCLE_MS)
	view._slide(Vector2i.LEFT)
	var lean: Array[Dictionary] = MiniGameAxes.slide_lean(
		Vector2i.LEFT, device.has_axis(MiniGameAxes.SWAY)
	)
	assert_array(device.axis_moves[0]).is_equal(lean)
	assert_array(device.axis_moves[-1]).is_equal(MiniGameAxes.solved_flourish())
	assert_bool(view._done).is_true()
	await await_millis(MiniGameAxes.moves_ms(MiniGameAxes.solved_flourish()) + 150)
	assert_str(device.calls[-1]).is_equal("ease_out")


func test_running_out_of_time_stops_the_device() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var game: SlidePuzzleGame = _one_move_from_solved({"time_limit_s": 10})
	var view: SlidePuzzleView = _view(device, game)
	game.advance_to(10000)
	view._end()
	assert_str(device.calls[-1]).is_equal("stop")
	assert_array(device.axis_moves).is_empty()


# ── The view ─────────────────────────────────────────────────────────────────


func test_with_the_assist_two_clicks_swap_and_a_second_click_on_the_same_tile_lets_go() -> void:
	var game: SlidePuzzleGame = SlidePuzzleGame.new({"time_limit_s": 0}, 5, 1.5)
	var view: SlidePuzzleView = _view(RecordingDevice.new(), game)
	var before: Array = game.tiles.duplicate()
	view._on_cell_chosen(0)
	assert_int(view._board.picked_cell).is_equal(0)
	view._on_cell_chosen(0)
	assert_int(view._board.picked_cell).is_equal(-1)
	assert_array(game.tiles).is_equal(before)
	view._on_cell_chosen(0)
	view._on_cell_chosen(4)
	assert_int(game.tiles[0]).is_equal(before[4])
	assert_int(view._board.picked_cell).is_equal(-1)


# A puzzle whose picture can't be loaded is still playable: its tiles are numbered instead.
func test_without_a_picture_the_tiles_are_numbered() -> void:
	var view: SlidePuzzleView = _view(
		RecordingDevice.new(), SlidePuzzleGame.new({"time_limit_s": 0}, 5)
	)
	assert_object(view._board.picture).is_null()
	assert_bool(view._board.show_numbers).is_true()
	view.size = Vector2(600.0, 480.0)
	await await_millis(100)


func test_a_click_finds_its_cell_on_the_board() -> void:
	var view: SlidePuzzleView = _view(
		RecordingDevice.new(), SlidePuzzleGame.new({"grid": "4x3", "time_limit_s": 0}, 5)
	)
	var board: SlidePuzzleView.PuzzleBoard = view._board
	board.size = board.custom_minimum_size
	var tile: float = board.size.x / 4.0
	assert_int(board.cell_at(Vector2(tile * 0.5, tile * 0.5))).is_equal(0)
	assert_int(board.cell_at(Vector2(tile * 3.5, tile * 2.5))).is_equal(11)
	assert_int(board.cell_at(Vector2(-5.0, 10.0))).is_equal(-1)
