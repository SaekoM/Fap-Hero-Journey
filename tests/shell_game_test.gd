extends GdUnitTestSuite

# Shell Game: the pure game (ShellGame), what its view asks of the device, and how it sits in the library.
# Nothing here reaches hardware.

const RecordingDevice = preload("res://tests/recording_device.gd")

const MANY_SEEDS: int = 40


func _view(device: MiniGameDevice, knobs: Dictionary = {}) -> ShellGameView:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": ShellGame.KIND, "knobs": knobs}
	)
	var view: ShellGameView = auto_free(ShellGameView.new())
	add_child(view)
	view.setup(definition, ShellGame.new(definition["knobs"], 1), device, null)
	return view


# Plays the view's round through to the moment the player may pick.
func _play_to_the_pick(view: ShellGameView) -> void:
	var shell_game: ShellGame = view._game
	var swaps_ms: int = shell_game.current_swaps().size() * shell_game.current_swap_ms()
	view._play_tick((ShellGame.SHOW_MS + ShellGame.TURN_DOWN_MS + swaps_ms + 1) / 1000.0)


# ── The game ─────────────────────────────────────────────────────────────────


func test_knobs_are_clamped_and_default() -> void:
	var knobs: Dictionary = ShellGame.normalize_knobs({"rounds": 99, "cards": 1, "swap_ms": 5})
	assert_int(knobs["rounds"]).is_equal(10)
	assert_int(knobs["cards"]).is_equal(3)
	assert_int(knobs["swap_ms"]).is_equal(150)
	assert_int(knobs["swaps"]).is_equal(6)
	assert_int(knobs["harder_pct"]).is_equal(0)
	assert_bool(knobs["double_swaps"]).is_false()
	assert_bool(knobs["show_tiers"]).is_true()


func test_a_swap_trades_two_slots_and_leaves_the_rest() -> void:
	var swap: Array[Vector2i] = [Vector2i(0, 2)]
	assert_int(ShellGame.slot_after(0, swap)).is_equal(2)
	assert_int(ShellGame.slot_after(2, swap)).is_equal(0)
	assert_int(ShellGame.slot_after(1, swap)).is_equal(1)


# Fair by construction: the marked card is wherever the swaps shown carried it.
func test_the_marked_card_ends_where_its_swaps_carry_it() -> void:
	for rng_seed: int in MANY_SEEDS:
		var game: ShellGame = ShellGame.new(
			{"cards": 6, "swaps": 12, "double_swaps": true}, rng_seed
		)
		var slot: int = game.current_marked_start()
		for swap: Array in game.current_swaps():
			slot = ShellGame.slot_after(slot, swap)
		assert_int(slot).is_equal(game.current_marked_end())


func test_the_same_seed_deals_the_same_rounds() -> void:
	var knobs: Dictionary = {"cards": 5, "swaps": 10}
	assert_array(ShellGame.new(knobs, 7).current_swaps()).is_equal(
		ShellGame.new(knobs, 7).current_swaps()
	)
	assert_array(ShellGame.new(knobs, 7).current_swaps()).is_not_equal(
		ShellGame.new(knobs, 8).current_swaps()
	)


func test_every_swap_is_between_two_different_slots_on_the_table() -> void:
	for rng_seed: int in MANY_SEEDS:
		var game: ShellGame = ShellGame.new({"cards": 3, "swaps": 20}, rng_seed)
		assert_int(game.current_swaps().size()).is_equal(20)
		for swap: Array in game.current_swaps():
			assert_int(swap.size()).is_equal(1)
			var pair: Vector2i = swap[0]
			assert_bool(pair.x >= 0 and pair.x < pair.y and pair.y < 3).is_true()


# A swap that repeated the one before it would only put the cards back.
func test_no_swap_undoes_the_one_before_it() -> void:
	for rng_seed: int in MANY_SEEDS:
		var game: ShellGame = ShellGame.new({"cards": 4, "swaps": 20}, rng_seed)
		var swaps: Array = game.current_swaps()
		for index: int in range(1, swaps.size()):
			assert_array(swaps[index]).is_not_equal(swaps[index - 1])


# Cards moving the same way share an arc, and only a pair inside another could meet on it.
func test_two_pairs_swapping_at_once_share_no_slot_and_never_nest() -> void:
	var doubles_seen: int = 0
	for rng_seed: int in MANY_SEEDS:
		var game: ShellGame = ShellGame.new(
			{"cards": 6, "swaps": 20, "double_swaps": true}, rng_seed
		)
		for swap: Array in game.current_swaps():
			if swap.size() < 2:
				continue
			doubles_seen += 1
			var first: Vector2i = swap[0]
			var second: Vector2i = swap[1]
			var slots: Dictionary = {first.x: true, first.y: true, second.x: true, second.y: true}
			assert_int(slots.size()).is_equal(4)
			var nested: bool = (
				(second.x > first.x and second.y < first.y)
				or (first.x > second.x and first.y < second.y)
			)
			assert_bool(nested).is_false()
	assert_bool(doubles_seen > 0).is_true()


func test_three_cards_never_swap_two_pairs_at_once() -> void:
	var game: ShellGame = ShellGame.new({"cards": 3, "swaps": 20, "double_swaps": true}, 3)
	for swap: Array in game.current_swaps():
		assert_int(swap.size()).is_equal(1)


func test_a_right_pick_scores_the_round_and_a_wrong_one_does_not() -> void:
	var game: ShellGame = ShellGame.new({"rounds": 2}, 5)
	assert_float(game.pick(game.current_marked_end())).is_equal(1.0)
	var wrong_slot: int = (game.current_marked_end() + 1) % game.card_count
	assert_float(game.pick(wrong_slot)).is_equal(0.0)
	assert_bool(game.is_finished()).is_true()
	assert_int(game.score()).is_equal(50)
	assert_float(game.pick(0)).is_equal(-1.0)


func test_every_round_right_is_flawless() -> void:
	var game: ShellGame = ShellGame.new({"rounds": 3}, 5)
	for _round in 3:
		game.pick(game.current_marked_end())
	assert_bool(game.is_flawless()).is_true()
	assert_int(game.score()).is_equal(100)


func test_swaps_quicken_by_the_last_round_and_slow_with_the_assist() -> void:
	var knobs: Dictionary = {"rounds": 3, "swap_ms": 400, "harder_pct": 50}
	var game: ShellGame = ShellGame.new(knobs, 1)
	assert_int(game.current_swap_ms()).is_equal(400)
	game.pick(0)
	game.pick(0)
	assert_int(game.current_swap_ms()).is_equal(200)
	assert_int(ShellGame.new(knobs, 1, 1.5).current_swap_ms()).is_equal(600)


func test_the_scores_a_game_can_end_on() -> void:
	assert_array(ShellGame.reachable_scores({"rounds": 1}).keys()).contains_exactly_in_any_order(
		[0, 100]
	)
	assert_array(ShellGame.reachable_scores({"rounds": 3}).keys()).contains_exactly_in_any_order(
		[0, 33, 67, 100]
	)


# With 3 cards and 3 rounds, a Pass at 40% needs two right: 7 chances in 27.
func test_what_blind_guessing_is_worth() -> void:
	var knobs: Dictionary = {"rounds": 3, "cards": 3}
	assert_float(ShellGame.blind_guess_chance(knobs, 40)).is_equal_approx(7.0 / 27.0, 0.0001)
	assert_float(ShellGame.blind_guess_chance(knobs, 0)).is_equal_approx(1.0, 0.0001)
	assert_float(ShellGame.blind_guess_chance(knobs, 100)).is_equal_approx(1.0 / 27.0, 0.0001)
	assert_float(ShellGame.blind_guess_chance({"rounds": 1, "cards": 4}, 40)).is_equal_approx(
		0.25, 0.0001
	)


func test_the_estimate_grows_with_rounds_and_swaps() -> void:
	var short_game: int = ShellGame.estimated_secs({"rounds": 1, "swaps": 3, "swap_ms": 150})
	var long_game: int = ShellGame.estimated_secs({"rounds": 10, "swaps": 20, "swap_ms": 1200})
	assert_bool(short_game < long_game).is_true()
	assert_bool(long_game <= 300).is_true()  # under five minutes, even at every limit


# ── The library ──────────────────────────────────────────────────────────────


# The library rebuilds a definition key by key, so a game's fields have to survive a save and load.
func test_a_definition_survives_the_library() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(ShellGame.KIND)
	definition["knobs"]["cards"] = 6
	definition["knobs"]["double_swaps"] = true
	definition["knobs"]["show_tiers"] = false
	definition["words"] = {"watch": "Watch the cup"}
	definition["game_character"] = {
		"character": "dealer", "moments": {"right": {"portrait": "grin"}}
	}
	var loaded: Dictionary = MiniGameLibrary.normalize_definition(definition)
	assert_str(loaded["kind"]).is_equal(ShellGame.KIND)
	assert_int(loaded["knobs"]["cards"]).is_equal(6)
	assert_bool(loaded["knobs"]["double_swaps"]).is_true()
	assert_bool(loaded["knobs"]["show_tiers"]).is_false()
	assert_str(MiniGameWords.word(loaded, "watch")).is_equal("WATCH THE CUP")
	assert_str(loaded["game_character"]["moments"]["right"]["portrait"]).is_equal("grin")
	assert_array(MiniGameLibrary.KIND_HOSTS[loaded["kind"]]).is_equal([MiniGameLibrary.HOST_NODE])
	assert_bool(MiniGameLibrary.is_chance(loaded["kind"])).is_false()


# One round ends on 0% or 100%, so a tier between them can never be reached.
func test_a_tier_no_score_can_land_in_is_found() -> void:
	var one_round: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": ShellGame.KIND, "knobs": {"rounds": 1}}
	)
	var unreachable: Array = MiniGameLibrary.unreachable_tiers(one_round)
	(
		assert_array(unreachable.map(func(tier: Dictionary) -> String: return tier["id"]))
		. is_equal(["pass"])
	)
	var three_rounds: Dictionary = MiniGameLibrary.normalize_definition({"kind": ShellGame.KIND})
	assert_array(MiniGameLibrary.unreachable_tiers(three_rounds)).is_empty()


# An older build would quietly play an unknown game as a Safe-Cracker, so placing one raises the floor.
func test_placing_a_shell_game_needs_the_build_that_plays_it() -> void:
	var library: Array = [
		{"id": "shell", "kind": ShellGame.KIND}, {"id": "bar", "kind": StopTheBarGame.KIND}
	]
	var plays_shell: Dictionary = {"nodes": {"a": {"type": "minigame", "data": {"game": "shell"}}}}
	var plays_bar: Dictionary = {"nodes": {"a": {"type": "minigame", "data": {"game": "bar"}}}}
	var newest: Array = MiniGameLibrary.KINDS_FROM_0_9_4
	assert_bool(JourneyData.graph_places_a_game_of(plays_shell, library, newest)).is_true()
	assert_bool(JourneyData.graph_places_a_game_of(plays_bar, library, newest)).is_false()
	assert_str(JourneyData.content_min_version(false, true, false, true)).is_equal(
		JourneyData.JOURNEY_MIN_APP_VERSION_0_9_4_GAMES
	)
	assert_str(JourneyData.content_min_version(false, true, true, false)).is_equal(
		JourneyData.JOURNEY_MIN_APP_VERSION_NEWER_GAMES
	)


func test_the_editor_says_what_guessing_is_worth() -> void:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": ShellGame.KIND, "knobs": {"rounds": 3, "cards": 3}}
	)
	var summary: String = MiniGameEditor.shell_game_summary(definition)
	assert_str(summary).contains("Pass (40%)")
	assert_str(summary).contains("26 times in 100")


# ── The view ─────────────────────────────────────────────────────────────────


func test_the_table_ends_each_round_where_the_game_says() -> void:
	var view: ShellGameView = _view(RecordingDevice.new(), {"cards": 6, "swaps": 12})
	var shell_game: ShellGame = view._game
	assert_int(view._table.marked_slot).is_equal(shell_game.current_marked_start())
	_play_to_the_pick(view)
	assert_int(view._step).is_equal(ShellGameView.Step.CHOOSING)
	assert_int(view._table.marked_slot).is_equal(shell_game.current_marked_end())
	assert_array(view._table.swap).is_empty()


func test_nothing_can_be_picked_while_the_cards_move() -> void:
	var view: ShellGameView = _view(RecordingDevice.new())
	var shell_game: ShellGame = view._game
	view._pick(0)
	assert_array(shell_game.accuracies).is_empty()
	_play_to_the_pick(view)
	view._pick(shell_game.current_marked_end())
	assert_array(shell_game.accuracies).is_equal([1.0])
	view._pick(0)  # one pick a round
	assert_int(shell_game.accuracies.size()).is_equal(1)


func test_the_arrow_keys_stay_on_the_table() -> void:
	var view: ShellGameView = _view(RecordingDevice.new(), {"cards": 3})
	_play_to_the_pick(view)
	assert_int(view._table.selected_slot).is_equal(1)
	view._move_selection(1)
	view._move_selection(1)
	assert_int(view._table.selected_slot).is_equal(2)
	view._move_selection(-1)
	assert_int(view._table.selected_slot).is_equal(1)


func test_a_click_lands_on_the_card_under_it() -> void:
	var view: ShellGameView = _view(RecordingDevice.new(), {"cards": 4})
	var table: ShellGameView.CardTable = view._table
	table.size = Vector2(600.0, table.custom_minimum_size.y)
	for slot: int in 4:
		assert_int(table.slot_at(table._slot_centre(slot))).is_equal(slot)
	assert_int(table.slot_at(Vector2(2.0, 2.0))).is_equal(-1)


# ── The device ───────────────────────────────────────────────────────────────


func test_the_stroke_is_slow_to_watch_then_keeps_the_swaps_pace_then_slow_to_pick() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: ShellGameView = _view(device)
	var shell_game: ShellGame = view._game
	var swap_ms: int = shell_game.current_swap_ms()
	view._play_tick((ShellGame.SHOW_MS + ShellGame.TURN_DOWN_MS + 1) / 1000.0)
	_play_to_the_pick(view)
	assert_array(device.held_half_cycles_ms).is_equal(
		[ShellGameView.WATCHING_HALF_CYCLE_MS, swap_ms, ShellGameView.WATCHING_HALF_CYCLE_MS]
	)


func test_the_card_turning_face_down_nods_once() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: ShellGameView = _view(device)
	view._play_tick((ShellGame.SHOW_MS + 1) / 1000.0)
	view._play_tick(0.01)
	assert_array(device.axis_moves).is_equal([MiniGameAxes.WIN_NOD])


func test_sway_leans_to_the_cards_side_of_the_table_and_roll_the_opposite_way() -> void:
	var centre: float = MiniGameAxes.CENTRE
	var reach: float = MiniGameAxes.CARD_FOLLOW_REACH
	var left_end: Dictionary = MiniGameAxes.card_follow(0.0)
	# The right of the screen is the low end of sway: that is the player's right on a device.
	assert_float(left_end[MiniGameAxes.SWAY]).is_equal_approx(centre + reach, 0.001)
	assert_float(left_end[MiniGameAxes.ROLL]).is_equal_approx(centre - reach, 0.001)
	var right_end: Dictionary = MiniGameAxes.card_follow(1.0)
	assert_float(right_end[MiniGameAxes.SWAY]).is_equal_approx(centre - reach, 0.001)
	assert_float(right_end[MiniGameAxes.ROLL]).is_equal_approx(centre + reach, 0.001)
	var middle: Dictionary = MiniGameAxes.card_follow(0.5)
	assert_float(middle[MiniGameAxes.SWAY]).is_equal_approx(centre, 0.001)
	assert_float(middle[MiniGameAxes.ROLL]).is_equal_approx(centre, 0.001)


func test_the_marked_card_is_tracked_through_its_swap() -> void:
	var table: ShellGameView.CardTable = auto_free(ShellGameView.CardTable.new())
	table.card_count = 5
	table.marked_slot = 0
	assert_float(table.marked_card_along_table()).is_equal(0.0)
	table.swap = [Vector2i(0, 4)]
	table.swap_progress = 0.5
	assert_float(table.marked_card_along_table()).is_equal_approx(0.5, 0.001)
	# A swap of other cards leaves it where it rests.
	table.swap = [Vector2i(1, 2)]
	assert_float(table.marked_card_along_table()).is_equal(0.0)
	table.finish_swap([Vector2i(0, 4)])
	assert_float(table.marked_card_along_table()).is_equal(1.0)


# Sway and roll go to the card as it is shown, with it through the swaps, and home once the cards stop.
func test_sway_and_roll_follow_the_marked_card_and_centre_for_the_pick() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: ShellGameView = _view(device, {"cards": 5})
	var shell_game: ShellGame = view._game
	var start_along: float = shell_game.current_marked_start() / 4.0
	assert_array(device.moved_axes).is_equal([MiniGameAxes.card_follow(start_along)])

	var half_a_swap_ms: float = shell_game.current_swap_ms() / 2.0
	view._play_tick((ShellGame.SHOW_MS + ShellGame.TURN_DOWN_MS + half_a_swap_ms) / 1000.0)
	view._follow_stage_on_device()
	assert_dict(device.streamed_axes[-1]).is_equal(
		MiniGameAxes.card_follow(view._table.marked_card_along_table())
	)

	_play_to_the_pick(view)
	assert_dict(device.moved_axes[-1]).is_equal(MiniGameAxes.card_follow(0.5))
	var streamed_while_swapping: int = device.streamed_axes.size()
	view._follow_stage_on_device()
	assert_int(device.streamed_axes.size()).is_equal(streamed_while_swapping)


func test_a_right_pick_nods_and_a_wrong_pick_jolts() -> void:
	var right_device: RecordingDevice = RecordingDevice.new()
	var right_view: ShellGameView = _view(right_device)
	var right_game: ShellGame = right_view._game
	_play_to_the_pick(right_view)
	right_device.axis_moves.clear()
	right_view._pick(right_game.current_marked_end())
	assert_array(right_device.axis_moves).is_equal([MiniGameAxes.WIN_NOD])

	var wrong_device: RecordingDevice = RecordingDevice.new()
	var wrong_view: ShellGameView = _view(wrong_device)
	var wrong_game: ShellGame = wrong_view._game
	_play_to_the_pick(wrong_view)
	wrong_device.axis_moves.clear()
	wrong_view._pick((wrong_game.current_marked_end() + 1) % wrong_game.card_count)
	var jolt: Array[Dictionary] = MiniGameAxes.wrong_try_jolt(
		wrong_device.has_axis(MiniGameAxes.SWAY)
	)
	assert_array(wrong_device.axis_moves).is_equal([jolt])
