extends GdUnitTestSuite

# GameState (C#) at a Loop End: which rules let the run out, the loop's safety limit, and what a resume
# keeps. The fixture is one loop around one round: top (Loop Start) → body (round) → end (Loop End) →
# after. LoopRules is the GDScript mirror of these rules (loop_rules_test.gd).

const SAFETY_LIMIT: int = 50  # GameState.DefaultLoopCap = LoopRules.DEFAULT_CAP
const GIVE_UP_AFTER: int = 400


func before_test() -> void:
	ScoreService.Reset()
	CoinService.Reset()
	InventoryService.Reset()


func after_test() -> void:
	ScoreService.Reset()
	CoinService.Reset()
	InventoryService.Reset()


func _start_loop(rules: Array, loop_end_extra: Dictionary = {}) -> void:
	var loop_end: Dictionary = {"loop_to": "top", "loop_combine": "any", "loop_conditions": rules}
	loop_end.merge(loop_end_extra, true)
	(
		GameState
		. StartJourney(
			{
				"start": "top",
				"nodes":
				{
					"top": {"type": "loop_start", "data": {}, "out": [{"to": "body"}]},
					"body": {"type": "round", "data": {"name": "Body"}, "out": [{"to": "end"}]},
					"end": {"type": "loop_end", "data": loop_end, "out": [{"to": "after"}]},
					"after": {"type": "round", "data": {"name": "After"}, "out": []},
				},
			}
		)
	)


# One pass of the body, its round scoring `points`: Loop Start → round → Loop End.
func _play_a_pass(points: int = 0) -> void:
	GameState.PassLoopStart()
	ScoreService.SeedLastRoundScore(points)  # the body's round, finished
	GameState.Advance()
	GameState.ResolveLoop()


# Plays passes until the run is out of the loop and says how many it took.
func _passes_until_out(points_a_pass: int = 0) -> int:
	var passes: int = 0
	while GameState.CurrentNodeId() != "after" and passes < GIVE_UP_AFTER:
		_play_a_pass(points_a_pass)
		passes += 1
	return passes


func test_a_count_of_loops_is_played_in_full() -> void:
	_start_loop([{"kind": "repeats", "count": 3}])
	assert_int(_passes_until_out()).is_equal(3)


func test_a_loop_whose_rules_are_never_met_leaves_at_the_safety_limit() -> void:
	_start_loop([{"kind": "flag", "flag": "never_set"}])
	assert_int(_passes_until_out()).is_equal(SAFETY_LIMIT)


func test_a_loop_end_can_name_its_own_limit() -> void:
	_start_loop([{"kind": "flag", "flag": "never_set"}], {"loop_cap": 4})
	assert_int(_passes_until_out()).is_equal(4)


func test_the_limit_never_cuts_a_count_the_author_asked_for() -> void:
	_start_loop([{"kind": "repeats", "count": 60}], {"loop_cap": 4})
	assert_int(_passes_until_out()).is_equal(60)


func test_a_flag_rule_can_wait_for_the_flag_to_be_off() -> void:
	var until_off: Array = [{"kind": "flag", "flag": "cursed", "when": "not_set"}]
	_start_loop(until_off, {"loop_cap": 6})
	GameState.SetFlag("cursed")
	assert_int(_passes_until_out()).is_equal(6)  # still cursed: only the limit ends it
	_start_loop(until_off, {"loop_cap": 6})
	assert_int(_passes_until_out()).is_equal(1)


func test_an_item_rule_can_wait_for_the_item_to_be_gone() -> void:
	var until_spent: Array = [{"kind": "item", "item": "key", "when": "gone"}]
	_start_loop(until_spent, {"loop_cap": 9})
	InventoryService.AddItem("key")
	_play_a_pass()
	_play_a_pass()
	assert_str(GameState.CurrentNodeId()).is_equal("top")  # held through two passes
	InventoryService.ConsumeItem("key")
	_play_a_pass()
	assert_str(GameState.CurrentNodeId()).is_equal("after")


func test_a_score_rule_adds_up_one_pass_and_nothing_before_it() -> void:
	var until_a_good_pass: Array = [{"kind": "score", "threshold": 500}]
	_start_loop(until_a_good_pass, {"loop_cap": 5})
	ScoreService.SeedLastRoundScore(900)  # a round played before the loop
	# Three passes of 200 come to 600 between them, but no single pass reaches 500.
	assert_int(_passes_until_out(200)).is_equal(5)
	_start_loop(until_a_good_pass, {"loop_cap": 5})
	_play_a_pass(200)
	_play_a_pass(500)
	assert_str(GameState.CurrentNodeId()).is_equal("after")


func test_a_coin_rule_reads_the_balance() -> void:
	_start_loop([{"kind": "coins", "threshold": 100}], {"loop_cap": 9})
	_play_a_pass()
	assert_str(GameState.CurrentNodeId()).is_equal("top")
	CoinService.AddCoins(100)
	_play_a_pass()
	assert_str(GameState.CurrentNodeId()).is_equal("after")


func test_a_random_count_stays_inside_its_range() -> void:
	for _run: int in 30:
		_start_loop([{"kind": "repeats_range", "min": 2, "max": 4}])
		var passes: int = _passes_until_out()
		assert_bool(passes >= 2 and passes <= 4).is_true()


func test_a_resume_keeps_the_pass_count_the_drawn_count_and_where_the_pass_began() -> void:
	var rules: Array = [
		{"kind": "repeats_range", "min": 20, "max": 40}, {"kind": "score", "threshold": 99999}
	]
	_start_loop(rules)
	_play_a_pass(10)
	_play_a_pass(10)
	GameState.PassLoopStart()  # into the third pass, where a checkpoint might save
	var journey: Dictionary = GameState.Journey
	var saved: Dictionary = GameState.CaptureSaveData()
	assert_int(int((saved["loop_iters"] as Dictionary)["end"])).is_equal(2)
	assert_int(int((saved["loop_pass_rounds"] as Dictionary)["top"])).is_equal(2)
	var drawn: int = int((saved["loop_rolls"] as Dictionary)["end#0"])
	assert_bool(drawn >= 20 and drawn <= 40).is_true()

	GameState.LoadFromSave(journey, saved)
	var restored: Dictionary = GameState.CaptureSaveData()
	assert_dict(restored["loop_iters"]).is_equal(saved["loop_iters"])
	assert_dict(restored["loop_pass_rounds"]).is_equal(saved["loop_pass_rounds"])
	assert_dict(restored["loop_rolls"]).is_equal(saved["loop_rolls"])


func test_leaving_a_loop_forgets_it_so_a_second_visit_starts_afresh() -> void:
	_start_loop([{"kind": "repeats_range", "min": 2, "max": 3}])
	_passes_until_out()
	var after_leaving: Dictionary = GameState.CaptureSaveData()
	assert_dict(after_leaving["loop_iters"]).is_empty()
	assert_dict(after_leaving["loop_pass_rounds"]).is_empty()
	assert_dict(after_leaving["loop_rolls"]).is_empty()
