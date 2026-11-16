extends GdUnitTestSuite

# Memory Pairs: the pure game (MemoryPairsGame), what its view asks of the device, and how it sits in the library.
# Nothing here reaches hardware.

const RecordingDevice = preload("res://tests/recording_device.gd")

const NO_LIMITS: Dictionary = {"time_limit_s": 0, "max_mistakes": 0}


# The two cards of pair number `pair`, in grid order.
func _cards_of(game: MemoryPairsGame, pair: int) -> Array[int]:
	var cards: Array[int] = []
	for card: int in game.card_count():
		if game.faces[card] == pair:
			cards.append(card)
	return cards


func _view(device: MiniGameDevice, knobs: Dictionary = {}) -> MemoryPairsView:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": MemoryPairsGame.KIND, "knobs": knobs}
	)
	var view: MemoryPairsView = auto_free(MemoryPairsView.new())
	add_child(view)
	view.setup(definition, MemoryPairsGame.new(definition["knobs"], 1), device, null)
	return view


# ── The table ────────────────────────────────────────────────────────────────


func test_knobs_are_clamped_and_default() -> void:
	var knobs: Dictionary = MemoryPairsGame.normalize_knobs({"pairs": 99, "flip_back_ms": 1})
	assert_int(knobs["pairs"]).is_equal(12)
	assert_int(knobs["flip_back_ms"]).is_equal(400)
	assert_int(knobs["time_limit_s"]).is_equal(90)
	assert_int(knobs["peek_ms"]).is_equal(0)
	assert_int(knobs["max_mistakes"]).is_equal(0)


func test_every_pair_is_on_the_table_twice_and_the_seed_sets_where() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new({"pairs": 8}, 3)
	assert_int(game.card_count()).is_equal(16)
	for pair: int in 8:
		assert_int(_cards_of(game, pair).size()).is_equal(2)
	assert_array(MemoryPairsGame.new({"pairs": 8}, 3).faces).is_equal(game.faces)
	assert_array(MemoryPairsGame.new({"pairs": 8}, 4).faces).is_not_equal(game.faces)


func test_the_grid_fits_its_cards() -> void:
	assert_that(MemoryPairsGame.grid_size(3)).is_equal(Vector2i(3, 2))
	assert_that(MemoryPairsGame.grid_size(6)).is_equal(Vector2i(4, 3))
	assert_that(MemoryPairsGame.grid_size(7)).is_equal(Vector2i(5, 3))  # a short last row
	assert_that(MemoryPairsGame.grid_size(12)).is_equal(Vector2i(6, 4))
	for pairs: int in range(3, 13):
		var grid: Vector2i = MemoryPairsGame.grid_size(pairs)
		assert_bool(grid.x * grid.y >= pairs * 2).is_true()


# ── Turning cards ────────────────────────────────────────────────────────────


func test_two_cards_of_a_pair_match_and_stay_up() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(NO_LIMITS, 1)
	var pair: Array[int] = _cards_of(game, 0)
	assert_str(game.turn(pair[0])).is_equal(MemoryPairsGame.TURN_FIRST)
	assert_str(game.turn(pair[1])).is_equal(MemoryPairsGame.TURN_MATCH)
	assert_int(game.pairs_found).is_equal(1)
	assert_bool(game.is_matched(pair[0]) and game.is_face_up(pair[1])).is_true()
	assert_str(game.turn(pair[0])).is_equal(MemoryPairsGame.TURN_IGNORED)


func test_the_same_card_twice_is_not_a_turn() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(NO_LIMITS, 1)
	game.turn(0)
	assert_str(game.turn(0)).is_equal(MemoryPairsGame.TURN_IGNORED)
	assert_str(game.turn(-1)).is_equal(MemoryPairsGame.TURN_IGNORED)
	assert_str(game.turn(99)).is_equal(MemoryPairsGame.TURN_IGNORED)


# Nobody had seen either card's partner, so the player couldn't have known.
func test_a_blind_miss_is_bad_luck_and_costs_nothing() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(NO_LIMITS, 1)
	game.turn(_cards_of(game, 0)[0])
	assert_str(game.turn(_cards_of(game, 1)[0])).is_equal(MemoryPairsGame.TURN_UNLUCKY)
	assert_int(game.mistakes).is_equal(0)
	assert_bool(game.has_failed_pair()).is_true()
	game.flip_back()
	assert_bool(game.is_face_up(_cards_of(game, 0)[0])).is_false()


# The first card's partner had been face up, so the match was known when the second card was chosen.
func test_missing_a_match_already_seen_is_a_mistake() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(NO_LIMITS, 1)
	game.turn(_cards_of(game, 0)[0])
	game.turn(_cards_of(game, 1)[0])  # bad luck, but pair 0's first card has now been seen
	game.turn(_cards_of(game, 0)[1])
	assert_str(game.turn(_cards_of(game, 2)[0])).is_equal(MemoryPairsGame.TURN_MISTAKE)
	assert_int(game.mistakes).is_equal(1)


# Owner's rule, 2026-11-15: a second card nobody had seen is a guess, even if its partner was known.
func test_a_never_seen_second_card_is_free_even_when_its_partner_was_seen() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(NO_LIMITS, 1)
	game.turn(_cards_of(game, 0)[0])
	game.turn(_cards_of(game, 1)[0])  # pair 1's first card has been seen
	game.turn(_cards_of(game, 2)[0])  # a first card whose partner nobody has seen
	assert_str(game.turn(_cards_of(game, 1)[1])).is_equal(MemoryPairsGame.TURN_UNLUCKY)
	assert_int(game.mistakes).is_equal(0)


# Owner's rule, 2026-11-16: turning two cards already seen, which the player knows don't match, costs score.
func test_turning_the_same_two_cards_again_is_a_mistake() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(NO_LIMITS, 1)
	var one: int = _cards_of(game, 0)[0]
	var other: int = _cards_of(game, 1)[0]
	game.turn(one)
	assert_str(game.turn(other)).is_equal(MemoryPairsGame.TURN_UNLUCKY)  # the first time, a guess
	game.flip_back()
	game.turn(one)
	assert_str(game.turn(other)).is_equal(MemoryPairsGame.TURN_MISTAKE)
	game.flip_back()
	game.turn(other)
	assert_str(game.turn(one)).is_equal(MemoryPairsGame.TURN_MISTAKE)  # in either order
	assert_int(game.mistakes).is_equal(2)


# A first card nobody had seen, then one already seen: the player only learned what the first was by turning it.
func test_a_new_first_card_then_a_seen_one_is_still_free() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(NO_LIMITS, 1)
	game.turn(_cards_of(game, 0)[0])
	game.turn(_cards_of(game, 1)[0])
	game.turn(_cards_of(game, 2)[0])
	assert_str(game.turn(_cards_of(game, 1)[0])).is_equal(MemoryPairsGame.TURN_UNLUCKY)
	assert_int(game.mistakes).is_equal(0)


func test_after_a_peek_every_miss_is_a_mistake() -> void:
	var knobs: Dictionary = NO_LIMITS.duplicate()
	knobs["peek_ms"] = 1000
	var game: MemoryPairsGame = MemoryPairsGame.new(knobs, 1)
	game.turn(_cards_of(game, 0)[0])
	assert_str(game.turn(_cards_of(game, 1)[0])).is_equal(MemoryPairsGame.TURN_MISTAKE)


# The player never has to wait for a failed pair to turn back.
func test_turning_a_card_turns_a_failed_pair_back_first() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(NO_LIMITS, 1)
	var first: int = _cards_of(game, 0)[0]
	var second: int = _cards_of(game, 1)[0]
	game.turn(first)
	game.turn(second)
	assert_str(game.turn(second)).is_equal(MemoryPairsGame.TURN_IGNORED)  # it is still up
	assert_str(game.turn(_cards_of(game, 2)[0])).is_equal(MemoryPairsGame.TURN_FIRST)
	assert_bool(game.has_failed_pair()).is_false()
	assert_bool(game.is_face_up(first)).is_false()


# ── Scoring and endings ──────────────────────────────────────────────────────


func test_each_pair_is_an_equal_share_and_a_mistake_takes_a_tenth_down_to_a_floor() -> void:
	assert_int(MemoryPairsGame.score_for(6, 6, 0)).is_equal(100)
	assert_int(MemoryPairsGame.score_for(3, 6, 0)).is_equal(50)
	assert_int(MemoryPairsGame.score_for(6, 6, 1)).is_equal(90)
	assert_int(MemoryPairsGame.score_for(6, 6, 6)).is_equal(40)
	assert_int(MemoryPairsGame.score_for(6, 6, 15)).is_equal(40)
	assert_int(MemoryPairsGame.score_for(3, 6, 2)).is_equal(40)


func test_finding_every_pair_ends_the_game() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new({"pairs": 3}, 1)
	for pair: int in 3:
		var cards: Array[int] = _cards_of(game, pair)
		game.turn(cards[0])
		game.turn(cards[1])
	assert_str(game.end_reason).is_equal(MemoryPairsGame.END_FOUND)
	assert_int(game.score()).is_equal(100)


func test_the_last_mistake_allowed_ends_the_game_with_what_was_found() -> void:
	var game: MemoryPairsGame = MemoryPairsGame.new(
		{"pairs": 4, "max_mistakes": 1, "peek_ms": 500}, 1
	)
	var found: Array[int] = _cards_of(game, 0)
	game.turn(found[0])
	game.turn(found[1])
	game.turn(_cards_of(game, 1)[0])
	game.turn(_cards_of(game, 2)[0])
	assert_str(game.end_reason).is_equal(MemoryPairsGame.END_MISTAKES)
	assert_int(game.score()).is_equal(MemoryPairsGame.score_for(1, 4, 1))
	assert_str(game.turn(_cards_of(game, 3)[0])).is_equal(MemoryPairsGame.TURN_IGNORED)


func test_time_runs_out_later_with_the_assist_and_a_failed_pair_stays_up_longer() -> void:
	var knobs: Dictionary = {"time_limit_s": 10, "flip_back_ms": 800}
	var game: MemoryPairsGame = MemoryPairsGame.new(knobs, 1)
	game.advance_to(9999)
	assert_bool(game.is_finished()).is_false()
	game.advance_to(10000)
	assert_str(game.end_reason).is_equal(MemoryPairsGame.END_TIME)
	var assisted: MemoryPairsGame = MemoryPairsGame.new(knobs, 1, 1.5)
	assisted.advance_to(12000)
	assert_bool(assisted.is_finished()).is_false()
	assert_int(assisted.flip_back_ms).is_equal(1200)


func test_the_scores_a_game_can_end_on() -> void:
	var only_complete: Dictionary = MemoryPairsGame.reachable_scores(
		{"pairs": 3, "time_limit_s": 0}
	)
	assert_array(only_complete.keys()).contains_exactly_in_any_order([100, 90, 80, 70, 60, 50, 40])
	var timed: Dictionary = MemoryPairsGame.reachable_scores({"pairs": 3, "time_limit_s": 30})
	assert_bool(timed.has(0) and timed.has(33) and timed.has(67)).is_true()
	var one_mistake: Dictionary = MemoryPairsGame.reachable_scores(
		{"pairs": 3, "time_limit_s": 0, "max_mistakes": 1}
	)
	assert_bool(one_mistake.has(80)).is_false()


# ── The library ──────────────────────────────────────────────────────────────


func test_a_definition_survives_the_library() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(MemoryPairsGame.KIND)
	definition["knobs"]["pairs"] = 10
	definition["knobs"]["peek_ms"] = 1500
	definition["words"] = {"pairs": "Relics"}
	definition["game_character"] = {"character": "sage", "moments": {"match": {"portrait": "nod"}}}
	var loaded: Dictionary = MiniGameLibrary.normalize_definition(definition)
	assert_str(loaded["kind"]).is_equal(MemoryPairsGame.KIND)
	assert_int(loaded["knobs"]["pairs"]).is_equal(10)
	assert_int(loaded["knobs"]["peek_ms"]).is_equal(1500)
	assert_str(MiniGameWords.word(loaded, "pairs")).is_equal("RELICS")
	assert_str(loaded["game_character"]["moments"]["match"]["portrait"]).is_equal("nod")
	assert_bool(MiniGameLibrary.is_chance(loaded["kind"])).is_false()


# With no limit of either kind the game only ends complete, at 40% or more, so Fail can't be reached.
func test_a_tier_no_score_can_land_in_is_found() -> void:
	var unlimited: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": MemoryPairsGame.KIND, "knobs": NO_LIMITS}
	)
	var unreachable: Array = MiniGameLibrary.unreachable_tiers(unlimited)
	var ids: Array = unreachable.map(func(tier: Dictionary) -> String: return tier["id"])
	assert_array(ids).is_equal(["fail"])
	var timed: Dictionary = MiniGameLibrary.normalize_definition({"kind": MemoryPairsGame.KIND})
	assert_array(MiniGameLibrary.unreachable_tiers(timed)).is_empty()


func test_placing_a_memory_pairs_needs_the_build_that_plays_it() -> void:
	var library: Array = [{"id": "pairs", "kind": MemoryPairsGame.KIND}]
	var graph: Dictionary = {"nodes": {"a": {"type": "minigame", "data": {"game": "pairs"}}}}
	var newest: Array = MiniGameLibrary.KINDS_FROM_0_9_4
	assert_bool(JourneyData.graph_places_a_game_of(graph, library, newest)).is_true()


func test_the_editor_says_how_the_table_is_laid_out() -> void:
	var summary: String = MiniGameEditor.memory_pairs_summary({"pairs": 7})
	assert_str(summary).contains("14 cards, 5 across and 3 down")


# ── The device ───────────────────────────────────────────────────────────────


func test_the_stroke_quickens_in_five_steps_as_pairs_are_found() -> void:
	assert_int(MemoryPairsView.stroke_half_cycle_ms(0, 10)).is_equal(
		MemoryPairsView.SLOWEST_HALF_CYCLE_MS
	)
	assert_int(MemoryPairsView.stroke_half_cycle_ms(1, 10)).is_equal(
		MemoryPairsView.SLOWEST_HALF_CYCLE_MS
	)
	assert_int(MemoryPairsView.stroke_half_cycle_ms(2, 10)).is_less(
		MemoryPairsView.SLOWEST_HALF_CYCLE_MS
	)
	assert_int(MemoryPairsView.stroke_half_cycle_ms(9, 10)).is_equal(
		MemoryPairsView.FASTEST_HALF_CYCLE_MS
	)
	assert_int(MemoryPairsView.stroke_half_cycle_ms(10, 10)).is_equal(
		MemoryPairsView.FASTEST_HALF_CYCLE_MS
	)


func test_the_lean_goes_sideways_for_the_column_and_tilts_for_the_row() -> void:
	var top_left: Dictionary = MiniGameAxes.grid_lean(0.0, 0.0, true)
	# The left of the screen is the high end of the axis: that is the player's left on a device.
	assert_float(top_left[MiniGameAxes.SWAY]).is_equal(
		MiniGameAxes.CENTRE + MiniGameAxes.GRID_LEAN_REACH
	)
	assert_float(top_left[MiniGameAxes.PITCH]).is_equal(
		MiniGameAxes.CENTRE + MiniGameAxes.GRID_LEAN_REACH
	)
	var middle: Dictionary = MiniGameAxes.grid_lean(0.5, 0.5, false)
	assert_float(middle[MiniGameAxes.ROLL]).is_equal(MiniGameAxes.CENTRE)
	assert_float(middle[MiniGameAxes.PITCH]).is_equal(MiniGameAxes.CENTRE)


func test_a_card_turned_leans_toward_its_place() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: MemoryPairsView = _view(device, NO_LIMITS)
	assert_array(device.held_half_cycles_ms).is_equal([MemoryPairsView.SLOWEST_HALF_CYCLE_MS])
	view._turn(0)
	var place: Vector2 = view._table.card_place_share(0)
	assert_that(place).is_equal(Vector2.ZERO)
	assert_array(device.moved_axes).is_equal(
		[MiniGameAxes.grid_lean(0.0, 0.0, device.has_axis(MiniGameAxes.SWAY))]
	)


func test_a_match_nods_a_mistake_jolts_and_bad_luck_does_nothing() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: MemoryPairsView = _view(device, NO_LIMITS)
	var game: MemoryPairsGame = view._game
	view._turn(_cards_of(game, 0)[0])
	view._turn(_cards_of(game, 1)[0])  # bad luck
	assert_array(device.axis_moves).is_empty()
	view._turn(_cards_of(game, 0)[1])
	view._turn(_cards_of(game, 2)[0])  # pair 0's first card had been seen
	var jolt: Array[Dictionary] = MiniGameAxes.wrong_try_jolt(device.has_axis(MiniGameAxes.SWAY))
	assert_array(device.axis_moves).is_equal([jolt])
	var pair: Array[int] = _cards_of(game, 3)
	view._turn(pair[0])
	view._turn(pair[1])
	assert_array(device.axis_moves[-1]).is_equal(MiniGameAxes.WIN_NOD)


func test_the_last_pair_nods_and_eases_home() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: MemoryPairsView = _view(device, {"pairs": 3, "time_limit_s": 0})
	var game: MemoryPairsGame = view._game
	for pair: int in 3:
		var cards: Array[int] = _cards_of(game, pair)
		view._turn(cards[0])
		view._turn(cards[1])
	assert_int(view._phase).is_equal(MemoryPairsView.Phase.ENDING)
	assert_array(device.axis_moves[-1]).is_equal(MiniGameAxes.WIN_NOD)
	await await_millis(MiniGameAxes.moves_ms(MiniGameAxes.WIN_NOD) + 150)
	assert_str(device.calls[-1]).is_equal("ease_out")


# ── The view ─────────────────────────────────────────────────────────────────


func test_no_card_turns_during_the_peek() -> void:
	var view: MemoryPairsView = _view(RecordingDevice.new(), {"peek_ms": 3000})
	var game: MemoryPairsGame = view._game
	assert_int(view._phase).is_equal(MemoryPairsView.Phase.PEEKING)
	view._turn(0)
	assert_bool(game.is_face_up(0)).is_false()
	view._begin_play()
	view._turn(0)
	assert_bool(game.is_face_up(0)).is_true()


func test_the_keys_stay_on_the_grid_and_a_short_last_row() -> void:
	var view: MemoryPairsView = _view(RecordingDevice.new(), {"pairs": 7})
	var table: MemoryPairsView.PairsTable = view._table
	table.move_cursor(Vector2i.LEFT)
	table.move_cursor(Vector2i.UP)
	assert_int(table.cursor).is_equal(0)
	table.cursor = 9  # the end of the middle row
	table.move_cursor(Vector2i.DOWN)
	assert_int(table.cursor).is_equal(13)  # the last row has only four cards


func test_a_full_table_draws_every_glyph() -> void:
	var view: MemoryPairsView = _view(RecordingDevice.new(), {"pairs": 12, "peek_ms": 5000})
	view.size = Vector2(600.0, 500.0)
	await await_millis(400)
	var table: MemoryPairsView.PairsTable = view._table
	assert_float(table._turned[0]).is_equal(1.0)
	assert_int(MemoryGlyphs.COUNT).is_equal(MemoryPairsGame.KNOB_RANGES["pairs"][1])
