extends GdUnitTestSuite

# Quiz: the pure game (QuizGame), what its view asks of the device, and how it sits in the library.
# Nothing here reaches hardware.

const RecordingDevice = preload("res://tests/recording_device.gd")

const MANY_SEEDS: int = 40


func _scored(text: String, right: String, wrong: Array) -> Dictionary:
	var answers: Array = [{"text": right, "right": true}]
	for other: String in wrong:
		answers.append({"text": other, "right": false})
	return {"kind": QuizGame.QUESTION_SCORED, "text": text, "answers": answers}


func _ask(text: String, flags_by_answer: Dictionary) -> Dictionary:
	var answers: Array = []
	for answer: String in flags_by_answer:
		answers.append({"text": answer, "changes": {"set_flags": [flags_by_answer[answer]]}})
	return {"kind": QuizGame.QUESTION_ASK, "text": text, "answers": answers}


func _three_scored() -> Array:
	return [
		_scored("One?", "yes", ["no"]),
		_scored("Two?", "yes", ["no", "maybe"]),
		_scored("Three?", "yes", ["no", "maybe", "never"]),
	]


# Answers the question in play rightly, or wrongly.
func _answer(game: QuizGame, rightly: bool) -> float:
	var right: int = game.current_right_answer()
	return game.answer(right if rightly else (right + 1) % 2)


# ── The creator's questions ──────────────────────────────────────────────────


func test_a_question_keeps_what_was_typed_within_its_limits() -> void:
	var long_text: String = "x".repeat(QuizGame.QUESTION_CHARS + 50)
	var knobs: Dictionary = QuizGame.normalize_knobs(
		{"questions": [{"text": long_text, "answers": [{}, {}, {}, {}, {}, {}]}]}
	)
	var question: Dictionary = knobs["questions"][0]
	assert_int(str(question["text"]).length()).is_equal(QuizGame.QUESTION_CHARS)
	assert_int((question["answers"] as Array).size()).is_equal(QuizGame.MOST_ANSWERS)
	assert_str(str(question["kind"])).is_equal(QuizGame.QUESTION_SCORED)


func test_no_more_questions_are_kept_than_a_quiz_holds() -> void:
	var many: Array = []
	for index: int in QuizGame.MOST_QUESTIONS + 4:
		many.append(_scored("Q%d" % index, "a", ["b"]))
	(
		assert_int((QuizGame.normalize_knobs({"questions": many})["questions"] as Array).size())
		. is_equal(QuizGame.MOST_QUESTIONS)
	)


func test_a_time_limit_is_none_or_long_enough_to_read_in() -> void:
	assert_int(int(QuizGame.normalize_knobs({"time_limit_s": 0})["time_limit_s"])).is_equal(0)
	assert_int(int(QuizGame.normalize_knobs({"time_limit_s": 2})["time_limit_s"])).is_equal(
		QuizGame.SHORTEST_TIME_LIMIT_S
	)
	assert_int(int(QuizGame.normalize_knobs({"time_limit_s": 30})["time_limit_s"])).is_equal(30)


func test_an_asks_answer_changes_only_flags_and_counters() -> void:
	var changes: Dictionary = QuizGame.normalize_changes(
		{"set_flags": ["brave"], "set_counters": {"trust": 2}, "coins": 50, "item": "key"}
	)
	assert_bool(changes.has("coins")).is_false()
	assert_bool(changes.has("item")).is_false()
	assert_array(changes["set_flags"]).is_equal(["brave"])
	assert_dict(changes["set_counters"]).is_equal({"trust": 2})


func test_a_question_says_what_stops_it_being_asked() -> void:
	assert_str(QuizGame.problem_with(QuizGame.normalize_question({}))).is_not_empty()
	var one_answer: Dictionary = QuizGame.normalize_question(
		{"text": "Why?", "answers": [{"text": "because", "right": true}]}
	)
	assert_str(QuizGame.problem_with(one_answer)).contains("answers")
	var none_right: Dictionary = QuizGame.normalize_question(
		{"text": "Why?", "answers": [{"text": "a"}, {"text": "b"}]}
	)
	assert_str(QuizGame.problem_with(none_right)).contains("right")
	var two_right: Dictionary = QuizGame.normalize_question(
		{"text": "Why?", "answers": [{"text": "a", "right": true}, {"text": "b", "right": true}]}
	)
	assert_str(QuizGame.problem_with(two_right)).contains("right")
	(
		assert_str(QuizGame.problem_with(QuizGame.normalize_question(_scored("Why?", "a", ["b"]))))
		. is_empty()
	)
	# An ask needs no right answer.
	var ask: Dictionary = QuizGame.normalize_question(
		_ask("Which?", {"left": "went_left", "right": "went_right"})
	)
	assert_str(QuizGame.problem_with(ask)).is_empty()


func test_only_questions_that_can_be_asked_are_asked() -> void:
	var questions: Array = _three_scored()
	questions.append({"text": "", "answers": [{"text": "a", "right": true}, {"text": "b"}]})
	assert_int(QuizGame.question_count({"questions": questions})).is_equal(3)
	assert_int(QuizGame.question_count({"questions": questions, "draw": 2})).is_equal(2)
	assert_int(QuizGame.question_count({"questions": questions, "draw": 9})).is_equal(3)


# A blank answer on a question that still has two is simply not shown.
func test_a_blank_answer_is_left_out() -> void:
	var question: Dictionary = _scored("Why?", "a", ["b", ""])
	var game: QuizGame = QuizGame.new({"questions": [question]}, 1)
	assert_int((game.current_question()["answers"] as Array).size()).is_equal(2)


# ── Play ─────────────────────────────────────────────────────────────────────


func test_the_score_is_the_share_of_scored_questions_got_right() -> void:
	var game: QuizGame = QuizGame.new({"questions": _three_scored()}, 7)
	assert_int(game.turn_count).is_equal(3)
	assert_float(_answer(game, true)).is_equal(QuizGame.RIGHT)
	assert_float(_answer(game, false)).is_equal(QuizGame.WRONG)
	assert_float(_answer(game, true)).is_equal(QuizGame.RIGHT)
	assert_bool(game.is_finished()).is_true()
	assert_int(game.score()).is_equal(67)
	assert_bool(game.is_flawless()).is_false()
	assert_float(game.answer(0)).is_equal(-1.0)


func test_every_question_right_is_flawless() -> void:
	var game: QuizGame = QuizGame.new({"questions": _three_scored()}, 3)
	for _question in 3:
		_answer(game, true)
	assert_int(game.score()).is_equal(100)
	assert_bool(game.is_flawless()).is_true()


func test_the_right_answer_is_found_wherever_the_shuffle_put_it() -> void:
	for seed_value: int in MANY_SEEDS:
		var game: QuizGame = QuizGame.new({"questions": _three_scored()}, seed_value)
		while not game.is_finished():
			var answers: Array = game.current_question()["answers"]
			assert_str(str(answers[game.current_right_answer()]["text"])).is_equal("yes")
			game.answer(game.current_right_answer())
		assert_int(game.score()).is_equal(100)


func test_answers_stay_in_order_when_the_creator_says_so() -> void:
	var question: Dictionary = _scored("Scale?", "least", ["more", "most"])
	question["shuffle_answers"] = false
	for seed_value: int in MANY_SEEDS:
		var game: QuizGame = QuizGame.new({"questions": [question]}, seed_value)
		var texts: Array = (game.current_question()["answers"] as Array).map(
			func(answer: Dictionary) -> String: return str(answer["text"])
		)
		assert_array(texts).is_equal(["least", "more", "most"])


func test_the_same_seed_asks_the_same_quiz() -> void:
	var knobs: Dictionary = {"questions": _three_scored(), "order": QuizGame.ORDER_SHUFFLED}
	var one: QuizGame = QuizGame.new(knobs, 11)
	var other: QuizGame = QuizGame.new(knobs, 11)
	while not one.is_finished():
		assert_dict(one.current_question()).is_equal(other.current_question())
		one.answer(0)
		other.answer(0)


func test_questions_drawn_at_random_are_asked_in_the_creators_order() -> void:
	for seed_value: int in MANY_SEEDS:
		var game: QuizGame = QuizGame.new({"questions": _three_scored(), "draw": 2}, seed_value)
		assert_int(game.asked_count()).is_equal(2)
		var first: String = str(game.current_question()["text"])
		game.answer(0)
		var second: String = str(game.current_question()["text"])
		var order: Array = ["One?", "Two?", "Three?"]
		assert_bool(order.find(first) < order.find(second)).is_true()


func test_running_out_of_time_is_a_wrong_answer() -> void:
	var game: QuizGame = QuizGame.new({"questions": _three_scored(), "time_limit_s": 10}, 1)
	assert_int(game.current_time_limit_ms()).is_equal(10000)
	assert_float(game.time_out()).is_equal(QuizGame.WRONG)
	assert_int(game.position()).is_equal(1)
	assert_int(game.accuracies.size()).is_equal(1)


func test_the_players_assist_gives_more_time() -> void:
	var game: QuizGame = QuizGame.new({"questions": _three_scored(), "time_limit_s": 10}, 1, 1.5)
	assert_int(game.current_time_limit_ms()).is_equal(15000)


# ── Asks ─────────────────────────────────────────────────────────────────────


func test_an_ask_is_never_scored_and_never_timed() -> void:
	var questions: Array = [_ask("Which way?", {"left": "went_left", "right": "went_right"})]
	questions.append(_scored("One?", "yes", ["no"]))
	var game: QuizGame = QuizGame.new({"questions": questions, "time_limit_s": 10}, 1)
	assert_int(game.turn_count).is_equal(1)
	assert_bool(game.current_is_ask()).is_true()
	assert_int(game.current_time_limit_ms()).is_equal(0)
	assert_int(game.current_right_answer()).is_equal(-1)
	assert_float(game.time_out()).is_equal(-1.0)
	assert_float(game.answer(0)).is_equal(QuizGame.RIGHT)
	assert_int(game.accuracies.size()).is_equal(0)
	_answer(game, true)
	assert_int(game.score()).is_equal(100)


func test_an_asks_answer_is_kept_for_the_journey() -> void:
	var questions: Array = [_ask("Which way?", {"left": "went_left", "right": "went_right"})]
	questions[0]["shuffle_answers"] = false
	var game: QuizGame = QuizGame.new({"questions": questions}, 1)
	game.answer(1)
	assert_int(game.kept_changes().size()).is_equal(1)
	assert_array(game.kept_changes()[0]["set_flags"]).is_equal(["went_right"])


func test_a_quiz_of_asks_alone_scores_full_and_is_not_flawless() -> void:
	var game: QuizGame = QuizGame.new(
		{"questions": [_ask("Which?", {"a": "picked_a", "b": "picked_b"})]}, 1
	)
	game.answer(0)
	assert_bool(game.is_finished()).is_true()
	assert_int(game.score()).is_equal(100)
	assert_bool(game.is_flawless()).is_false()


func test_a_quiz_with_nothing_to_ask_is_over_at_once() -> void:
	var game: QuizGame = QuizGame.new({}, 1)
	assert_bool(game.is_finished()).is_true()
	assert_int(game.score()).is_equal(100)
	assert_dict(game.current_question()).is_empty()
	assert_float(game.answer(0)).is_equal(-1.0)


# ── What a creator is told ───────────────────────────────────────────────────


func test_every_score_a_quiz_can_end_on_is_known() -> void:
	var scores: Dictionary = QuizGame.reachable_scores({"questions": _three_scored()})
	assert_array(scores.keys()).contains_exactly_in_any_order([0, 33, 67, 100])
	var asks_only: Dictionary = QuizGame.reachable_scores(
		{"questions": [_ask("Which?", {"a": "picked_a", "b": "picked_b"})]}
	)
	assert_array(asks_only.keys()).is_equal([100])


# With some drawn at random, a play may ask one scored question or two.
func test_drawing_from_a_mixed_list_widens_the_scores() -> void:
	var questions: Array = [
		_scored("One?", "yes", ["no"]),
		_scored("Two?", "yes", ["no"]),
		_ask("Which?", {"a": "picked_a", "b": "picked_b"}),
	]
	var scores: Dictionary = QuizGame.reachable_scores({"questions": questions, "draw": 2})
	assert_array(scores.keys()).contains_exactly_in_any_order([0, 50, 100])


func test_the_estimate_grows_with_the_questions() -> void:
	var short_quiz: int = QuizGame.estimated_secs({"questions": [_scored("One?", "a", ["b"])]})
	var long_quiz: int = QuizGame.estimated_secs({"questions": _three_scored()})
	assert_bool(long_quiz > short_quiz).is_true()
	assert_bool(short_quiz > 0).is_true()


# ── Pictures ─────────────────────────────────────────────────────────────────


func test_a_questions_picture_moves_with_the_journeys_files() -> void:
	var with_picture: Dictionary = _scored("Who?", "her", ["him"])
	with_picture["picture"] = "C:/art/her.png"
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"id": "mg_1", "kind": QuizGame.KIND, "knobs": {"questions": [with_picture]}}
	)
	assert_array(MiniGameLibrary.image_paths(definition)).is_equal(["C:/art/her.png"])
	var moved: Dictionary = MiniGameLibrary.with_image_paths(
		definition, func(path: String) -> String: return "content/" + path.get_file()
	)
	assert_array(MiniGameLibrary.image_paths(moved)).is_equal(["content/her.png"])
	# The game it was moved from is not changed.
	assert_array(MiniGameLibrary.image_paths(definition)).is_equal(["C:/art/her.png"])


# ── In the library ───────────────────────────────────────────────────────────


func test_a_quiz_is_saved_and_loaded_whole() -> void:
	var raw: Dictionary = {
		"id": "mg_quiz",
		"kind": QuizGame.KIND,
		"knobs":
		{
			"questions":
			[_scored("One?", "yes", ["no"]), _ask("Which?", {"a": "picked_a", "b": "picked_b"})],
			"order": QuizGame.ORDER_SHUFFLED,
			"draw": 1,
			"time_limit_s": 20,
			"show_right_answer": false,
		},
	}
	var loaded: Dictionary = MiniGameLibrary.parse_library([raw])[0]
	var again: Dictionary = MiniGameLibrary.parse_library([loaded])[0]
	assert_dict(again).is_equal(loaded)
	assert_str(str(loaded["knobs"]["order"])).is_equal(QuizGame.ORDER_SHUFFLED)
	assert_bool(bool(loaded["knobs"]["show_right_answer"])).is_false()
	assert_int((loaded["knobs"]["questions"] as Array).size()).is_equal(2)


func test_the_flags_an_ask_sets_are_the_journeys_to_know() -> void:
	var definition: Dictionary = (
		MiniGameLibrary
		. normalize_definition(
			{
				"id": "mg_quiz",
				"kind": QuizGame.KIND,
				"knobs": {"questions": [_ask("Which?", {"a": "picked_a", "b": "picked_b"})]},
			}
		)
	)
	var flags: Array = MiniGameLibrary.flag_names([definition])
	assert_bool(flags.has("picked_a") and flags.has("picked_b")).is_true()


func test_a_quiz_with_nothing_to_ask_is_caught() -> void:
	var empty: Dictionary = MiniGameLibrary.new_definition(QuizGame.KIND)
	assert_bool(MiniGameLibrary.has_nothing_to_ask(empty)).is_true()
	var written: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": QuizGame.KIND, "knobs": {"questions": [_scored("One?", "yes", ["no"])]}}
	)
	assert_bool(MiniGameLibrary.has_nothing_to_ask(written)).is_false()
	(
		assert_bool(
			MiniGameLibrary.has_nothing_to_ask(MiniGameLibrary.new_definition(ShellGame.KIND))
		)
		. is_false()
	)


# ── The view and the device ──────────────────────────────────────────────────


func _view(device: MiniGameDevice, knobs: Dictionary) -> QuizGameView:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": QuizGame.KIND, "knobs": knobs}
	)
	var view: QuizGameView = auto_free(QuizGameView.new())
	add_child(view)
	view.setup(definition, QuizGame.new(definition["knobs"], 1), device, null)
	return view


func test_the_view_lays_out_the_question_in_play() -> void:
	var view: QuizGameView = _view(RecordingDevice.new(), {"questions": _three_scored()})
	assert_int(view._board.answer_count()).is_equal(2)
	var quiz: QuizGame = view._game
	view._pick(quiz.current_right_answer())
	assert_int(quiz.accuracies.size()).is_equal(1)
	assert_int(view._state).is_equal(TurnGameView.State.LANDED)
	# A second pick during the hold spends nothing.
	view._pick(0)
	assert_int(quiz.position()).is_equal(1)


func test_a_slow_stroke_runs_and_quickens_as_the_time_goes() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: QuizGameView = _view(device, {"questions": _three_scored(), "time_limit_s": 10})
	assert_int(device.held_half_cycles_ms[0]).is_equal(QuizGameView.SLOW_HALF_CYCLE_MS)
	view._play_tick(9.0)
	assert_bool(device.held_half_cycles_ms[-1] < QuizGameView.SLOW_HALF_CYCLE_MS).is_true()
	# The time runs out: the question is wrong and the quiz moves on.
	view._play_tick(2.0)
	var quiz: QuizGame = view._game
	assert_int(quiz.accuracies.size()).is_equal(1)
	assert_float(quiz.accuracies[0]).is_equal(QuizGame.WRONG)


func test_an_ask_moves_nothing_on_the_device() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: QuizGameView = _view(
		device, {"questions": [_ask("Which?", {"a": "picked_a", "b": "picked_b"})]}
	)
	view._pick(0)
	assert_array(device.axis_moves).is_empty()
	assert_int(view.kept_changes().size()).is_equal(1)
