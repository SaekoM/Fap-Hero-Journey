extends GdUnitTestSuite

# Echo: the pure game (EchoGame), what its view asks of the device, and how it sits in the library.
# Nothing here reaches hardware.

const RecordingDevice = preload("res://tests/recording_device.gd")

const THREE_BEATS: Array = [0, 400, 800]


func _authored(rhythms: Array, more_knobs: Dictionary = {}) -> Dictionary:
	var knobs: Dictionary = {"source": EchoGame.SOURCE_AUTHORED, "rhythms": rhythms}
	knobs.merge(more_knobs)
	return knobs


# Taps `game`'s current rhythm back exactly, starting at `from_ms`.
func _echo_exactly(game: EchoGame, from_ms: int = 5000) -> void:
	for time_ms: int in game.current_rhythm().duplicate():
		game.tap(from_ms + time_ms)


func _view(device: MiniGameDevice, knobs: Dictionary) -> EchoGameView:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": EchoGame.KIND, "knobs": knobs}
	)
	var view: EchoGameView = auto_free(EchoGameView.new())
	add_child(view)
	view.setup(definition, EchoGame.new(definition["knobs"], 1), device, null)
	return view


# Plays the view's rhythm through, so the player may tap.
func _listen(view: EchoGameView) -> void:
	var echo_game: EchoGame = view._game
	view._begin_listening(0)
	view._play_beats_until(
		echo_game, int(echo_game.current_rhythm()[-1]) + EchoGame.AFTER_RHYTHM_MS
	)


# ── Scoring ──────────────────────────────────────────────────────────────────


# Only the gaps count, so tapping the whole rhythm late costs nothing.
func test_a_late_start_costs_nothing() -> void:
	var scored: Array[float] = EchoGame.gap_accuracies(THREE_BEATS, [9000, 9400, 9800], 150.0)
	assert_array(scored).is_equal([1.0, 1.0])


func test_a_gap_loses_score_as_it_drifts_and_none_past_the_tolerance() -> void:
	var half_out: Array[float] = EchoGame.gap_accuracies(THREE_BEATS, [0, 475, 800], 150.0)
	assert_float(half_out[0]).is_equal_approx(0.5, 0.001)
	assert_float(half_out[1]).is_equal_approx(0.5, 0.001)
	var far_out: Array[float] = EchoGame.gap_accuracies(THREE_BEATS, [0, 700, 1100], 150.0)
	assert_float(far_out[0]).is_equal(0.0)
	assert_float(far_out[1]).is_equal(1.0)  # one slip doesn't spoil the gap after it


func test_taps_never_made_score_nothing() -> void:
	assert_array(EchoGame.gap_accuracies(THREE_BEATS, [0, 400], 150.0)).is_equal([1.0, 0.0])
	assert_array(EchoGame.gap_accuracies(THREE_BEATS, [0], 150.0)).is_equal([0.0, 0.0])


func test_the_last_tap_scores_the_round_and_moves_on() -> void:
	var game: EchoGame = EchoGame.new(_authored([THREE_BEATS, [0, 300, 900]]), 1)
	assert_int(game.turn_count).is_equal(2)
	assert_bool(game.tap(1000)).is_false()
	assert_bool(game.tap(1400)).is_false()
	assert_bool(game.tap(1800)).is_true()
	assert_array(game.accuracies).is_equal([1.0])
	assert_array(game.last_taps).is_equal([0, 400, 800])
	assert_array(game.current_rhythm()).is_equal([0, 300, 900])
	assert_bool(game.has_begun_echo()).is_false()


func test_stopping_partway_scores_the_taps_made() -> void:
	var game: EchoGame = EchoGame.new(_authored([THREE_BEATS]), 1)
	game.end_echo()  # nothing tapped yet: nothing to score
	assert_array(game.accuracies).is_empty()
	game.tap(0)
	game.tap(400)
	game.end_echo()
	assert_float(game.accuracies[0]).is_equal_approx(0.5, 0.001)
	assert_bool(game.is_finished()).is_true()


func test_the_wait_before_an_echo_is_taken_as_over() -> void:
	var game: EchoGame = EchoGame.new(_authored([[0, 300, 900]], {"tolerance_ms": 100}), 1)
	assert_int(game.echo_timeout_ms()).is_equal(600 + 200)


func test_replays_are_spent_before_tapping_and_come_back_each_round() -> void:
	var game: EchoGame = EchoGame.new(_authored([THREE_BEATS, THREE_BEATS], {"replays": 1}), 1)
	assert_bool(game.use_replay()).is_true()
	assert_bool(game.use_replay()).is_false()
	_echo_exactly(game)
	assert_int(game.replays_left).is_equal(1)
	game.tap(0)
	assert_bool(game.use_replay()).is_false()  # the echo has begun


func test_the_assist_widens_the_tolerance_and_adds_a_replay() -> void:
	var game: EchoGame = EchoGame.new(_authored([THREE_BEATS], {"replays": 1}), 1, 1.5)
	assert_float(game.tolerance_ms).is_equal_approx(225.0, 0.001)
	assert_int(game.replays_left).is_equal(2)


# ── Rhythms ──────────────────────────────────────────────────────────────────


func test_a_drawn_rhythm_has_its_beats_and_keeps_the_seed() -> void:
	var knobs: Dictionary = {"beats": 7, "rhythm": EchoGame.RHYTHM_SYNCOPATED}
	var rhythm: Array = EchoGame.new(knobs, 4).current_rhythm()
	assert_int(rhythm.size()).is_equal(7)
	assert_int(rhythm[0]).is_equal(0)
	assert_array(EchoGame.new(knobs, 4).current_rhythm()).is_equal(rhythm)
	assert_array(EchoGame.new(knobs, 5).current_rhythm()).is_not_equal(rhythm)


func test_a_straight_rhythm_keeps_the_beat() -> void:
	var knobs: Dictionary = {"beats": 5, "tempo_bpm": 100, "rhythm": EchoGame.RHYTHM_STRAIGHT}
	assert_array(EchoGame.new(knobs, 1).current_rhythm()).is_equal([0, 600, 1200, 1800, 2400])


func test_no_drawn_gap_is_shorter_than_a_player_can_tap() -> void:
	var knobs: Dictionary = {"beats": 12, "tempo_bpm": 180, "rhythm": EchoGame.RHYTHM_MIXED}
	for rng_seed: int in 20:
		var rhythm: Array = EchoGame.new(knobs, rng_seed).current_rhythm()
		for index: int in range(1, rhythm.size()):
			assert_bool(rhythm[index] - rhythm[index - 1] >= EchoGame.SHORTEST_GAP_MS).is_true()


func test_a_growing_game_adds_a_beat_to_the_last_rhythm() -> void:
	var game: EchoGame = EchoGame.new({"rounds": 3, "beats": 4, "grows": true}, 9)
	var first: Array = game.current_rhythm().duplicate()
	_echo_exactly(game)
	var second: Array = game.current_rhythm().duplicate()
	assert_int(second.size()).is_equal(5)
	assert_array(second.slice(0, 4)).is_equal(first)
	_echo_exactly(game)
	assert_int(game.current_rhythm().size()).is_equal(6)


func test_a_tapped_in_rhythm_is_made_safe_to_play() -> void:
	# It starts at 0, and a tap too close to the one before it is dropped.
	assert_array(EchoGame.normalize_rhythm([1000, 1400, 1450, 2000.0])).is_equal([0, 400, 1000])
	var many: Array = []
	for index: int in 20:
		many.append(index * 200)
	assert_int(EchoGame.normalize_rhythm(many).size()).is_equal(EchoGame.MOST_TAPS)
	# Past its longest length a rhythm is cut, and one left with too few taps is dropped.
	assert_array(EchoGame.normalize_rhythms([[0, 5000, 11000], THREE_BEATS, "nonsense"])).is_equal(
		[THREE_BEATS]
	)


func test_at_most_ten_rhythms_are_kept_one_round_each() -> void:
	var rhythms: Array = []
	for _count in 14:
		rhythms.append(THREE_BEATS)
	assert_int(EchoGame.round_count(_authored(rhythms))).is_equal(EchoGame.MOST_RHYTHMS)


# A game set to the creator's rhythms with none recorded must still be playable.
func test_with_no_rhythm_recorded_the_game_draws_its_own() -> void:
	var knobs: Dictionary = _authored([], {"rounds": 4})
	assert_int(EchoGame.round_count(knobs)).is_equal(4)
	assert_int(EchoGame.new(knobs, 1).turn_count).is_equal(4)


func test_the_estimate_counts_hearing_and_tapping_each_rhythm() -> void:
	var one_round_ms: int = (
		EchoGame.LEAD_IN_MS
		+ EchoGame.AFTER_RHYTHM_MS
		+ EchoGame.TYPICAL_WAIT_MS
		+ EchoGame.AFTER_ROUND_MS
		+ 2 * 800
	)
	assert_int(EchoGame.estimated_secs(_authored([THREE_BEATS]))).is_equal(
		roundi(one_round_ms / 1000.0)
	)
	var long_game: Dictionary = {"rounds": 10, "beats": 12, "tempo_bpm": 60, "grows": true}
	assert_str(MiniGameEditor.echo_summary(EchoGame.normalize_knobs(long_game))).contains(
		"over five minutes"
	)
	assert_str(MiniGameEditor.echo_summary(EchoGame.normalize_knobs({}))).not_contains(
		"over five minutes"
	)


# ── The library ──────────────────────────────────────────────────────────────


# The library rebuilds a definition key by key, so a game's fields have to survive a save and load.
func test_a_definition_survives_the_library() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(EchoGame.KIND)
	definition["knobs"]["source"] = EchoGame.SOURCE_AUTHORED
	definition["knobs"]["rhythms"] = [THREE_BEATS]
	definition["knobs"]["show_rhythm"] = true
	definition["knobs"]["tolerance_ms"] = 90
	definition["words"] = {"listen": "Hear me"}
	definition["game_character"] = {"character": "bard", "moments": {"off": {"portrait": "wince"}}}
	var loaded: Dictionary = MiniGameLibrary.normalize_definition(definition)
	assert_str(loaded["kind"]).is_equal(EchoGame.KIND)
	assert_str(loaded["knobs"]["source"]).is_equal(EchoGame.SOURCE_AUTHORED)
	assert_array(loaded["knobs"]["rhythms"]).is_equal([THREE_BEATS])
	assert_bool(loaded["knobs"]["show_rhythm"]).is_true()
	assert_int(loaded["knobs"]["tolerance_ms"]).is_equal(90)
	assert_str(MiniGameWords.word(loaded, "listen")).is_equal("HEAR ME")
	assert_str(loaded["game_character"]["moments"]["off"]["portrait"]).is_equal("wince")
	assert_bool(MiniGameLibrary.is_chance(loaded["kind"])).is_false()


func test_placing_an_echo_needs_the_build_that_plays_it() -> void:
	var library: Array = [{"id": "echo", "kind": EchoGame.KIND}]
	var plays_echo: Dictionary = {"nodes": {"a": {"type": "minigame", "data": {"game": "echo"}}}}
	var newest: Array = MiniGameLibrary.KINDS_FROM_0_9_4
	assert_bool(JourneyData.graph_places_a_game_of(plays_echo, library, newest)).is_true()


# ── The device ───────────────────────────────────────────────────────────────


# A note is the bottom of a stroke, and the top is halfway through the wait before it.
func test_a_rhythm_is_one_script_at_the_bottom_on_each_note_and_the_top_halfway_between() -> void:
	var long_stroke: int = HandyPoints.note_height(400)
	var short_stroke: int = HandyPoints.note_height(200)
	(
		assert_array(HandyPoints.notes([800, 1200]))
		. is_equal(
			[
				{"t": 0, "x": 0},
				{"t": 400, "x": long_stroke},
				{"t": 800, "x": 0},
				{"t": 1000, "x": short_stroke},
				{"t": 1200, "x": 0},
			]
		)
	)
	# A note with no wait before it has nothing to stroke in, and is left out.
	assert_array(HandyPoints.notes([0, 400])).is_equal(
		[{"t": 0, "x": 0}, {"t": 200, "x": short_stroke}, {"t": 400, "x": 0}]
	)


func test_a_longer_wait_is_a_longer_stroke() -> void:
	assert_int(HandyPoints.note_height(HandyPoints.NOTE_FULL_RISE_MS)).is_equal(100)
	assert_int(HandyPoints.note_height(HandyPoints.NOTE_FULL_RISE_MS * 3)).is_equal(100)
	assert_int(HandyPoints.note_height(HandyPoints.NOTE_FULL_RISE_MS / 2)).is_equal(50)
	assert_int(HandyPoints.note_height(1)).is_equal(HandyPoints.NOTE_SHORTEST_STROKE)


func test_the_flick_alternates_sides_beat_by_beat() -> void:
	var first: Array[Dictionary] = MiniGameAxes.beat_flick(0)
	var second: Array[Dictionary] = MiniGameAxes.beat_flick(1)
	var first_side: float = first[0]["positions"][MiniGameAxes.TWIST] - MiniGameAxes.CENTRE
	var second_side: float = second[0]["positions"][MiniGameAxes.TWIST] - MiniGameAxes.CENTRE
	assert_float(first_side).is_equal_approx(-second_side, 0.001)
	assert_float(first[-1]["positions"][MiniGameAxes.TWIST]).is_equal(MiniGameAxes.CENTRE)
	assert_array(MiniGameAxes.beat_flick(2)).is_equal(first)


func test_the_device_rests_then_takes_the_rhythm_whole() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: EchoGameView = _view(device, _authored([THREE_BEATS]))
	assert_array(device.held_half_cycles_ms).is_equal([MiniGameDevice.REST_HALF_CYCLE_MS])
	# The rhythm is given as the lead-in begins, so the stroke can rise toward its first note.
	var lead_in: int = EchoGame.LEAD_IN_MS
	assert_array(device.rhythms_played).is_equal([[lead_in, lead_in + 400, lead_in + 800]])
	_listen(view)
	assert_int(device.rhythms_played.size()).is_equal(1)
	assert_int(device.axis_moves.size()).is_equal(3)
	assert_array(device.axis_moves[1]).is_equal(MiniGameAxes.beat_flick(1))
	# Nothing moves by itself once the rhythm is over: the next stroke is the player's.
	assert_array(device.strokes).is_empty()
	assert_array(device.stroke_moves).is_empty()
	assert_int(view._step).is_equal(EchoGameView.Step.READY)


func test_each_of_the_players_taps_is_felt_and_a_round_in_time_nods() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: EchoGameView = _view(device, _authored([THREE_BEATS]))
	var echo_game: EchoGame = view._game
	_listen(view)
	device.axis_moves.clear()
	for time_ms: int in THREE_BEATS:
		view._tap_at(7000 + time_ms)
	# Each tap begins the stroke for the rhythm's next gap, up for half of it and down for half; the last begins none.
	var stroke: Array = [HandyPoints.note_height(200), 200, 200]
	assert_array(device.strokes).is_equal([stroke, stroke])
	assert_array(echo_game.accuracies).is_equal([1.0])
	assert_array(device.axis_moves.slice(0, 3)).is_equal(
		[MiniGameAxes.beat_flick(0), MiniGameAxes.beat_flick(1), MiniGameAxes.beat_flick(2)]
	)
	assert_array(device.axis_moves[-1]).is_equal(MiniGameAxes.WIN_NOD)
	assert_int(view._step).is_equal(EchoGameView.Step.SCORED)


# ── The view ─────────────────────────────────────────────────────────────────


func test_a_tap_while_the_rhythm_plays_is_ignored() -> void:
	var view: EchoGameView = _view(RecordingDevice.new(), _authored([THREE_BEATS]))
	var echo_game: EchoGame = view._game
	view._tap_at(100)
	view._begin_listening(0)
	view._tap_at(200)
	assert_int(echo_game.taps_made()).is_equal(0)


func test_r_plays_the_rhythm_again_while_a_replay_is_left() -> void:
	var view: EchoGameView = _view(RecordingDevice.new(), _authored([THREE_BEATS], {"replays": 1}))
	var echo_game: EchoGame = view._game
	_listen(view)
	view._replay()
	assert_int(view._step).is_equal(EchoGameView.Step.LEAD_IN)
	assert_int(echo_game.replays_left).is_equal(0)
	_listen(view)
	view._replay()
	assert_int(view._step).is_equal(EchoGameView.Step.READY)


func test_the_beats_leave_the_strip_unless_the_creator_keeps_them() -> void:
	var hidden: EchoGameView = _view(RecordingDevice.new(), _authored([THREE_BEATS]))
	_listen(hidden)
	assert_int(hidden._pad.beats_shown).is_equal(0)
	var kept: EchoGameView = _view(
		RecordingDevice.new(), _authored([THREE_BEATS], {"show_rhythm": true})
	)
	_listen(kept)
	assert_int(kept._pad.beats_shown).is_equal(3)


func test_the_music_is_low_for_a_round_and_back_once_it_is_scored() -> void:
	var view: EchoGameView = _view(RecordingDevice.new(), _authored([THREE_BEATS]))
	assert_bool(view._music_is_low).is_true()
	_listen(view)
	for time_ms: int in THREE_BEATS:
		view._tap_at(time_ms)
	assert_bool(view._music_is_low).is_false()


# A WiFi Handy gets a rhythm a moment after it was asked for, so it starts that far in, level with the screen.
func test_a_late_script_starts_where_the_screen_has_got_to() -> void:
	var points: Array = HandyPoints.notes([800, 1200])
	assert_int(HandyPoints.catch_up_ms(points, 0)).is_equal(0)
	assert_int(HandyPoints.catch_up_ms(points, 250)).is_equal(250)
	# Never before its start, nor past its end.
	assert_int(HandyPoints.catch_up_ms(points, -40)).is_equal(0)
	assert_int(HandyPoints.catch_up_ms(points, 9000)).is_equal(1200)
	assert_int(HandyPoints.catch_up_ms([], 250)).is_equal(0)
