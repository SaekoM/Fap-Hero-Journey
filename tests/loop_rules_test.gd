extends GdUnitTestSuite

# LoopRules: the exit rules of a Loop End. What a rule reads as, when it is met, where a loop's safety
# limit sits, and whether a body can ever meet a rule. GameState plays by the same rules in C#
# (gamestate_loop_test.gd); this is the GDScript side the builder and the route audit use.


func _now(extra: Dictionary = {}) -> Dictionary:
	var now: Dictionary = {
		"passes": 1,
		"flags": {},
		"owned": {},
		"counters": {},
		"coins": 0,
		"pass_score": 0,
		"drawn_counts": {},
	}
	now.merge(extra, true)
	return now


func _loop_end(rules: Array, extra: Dictionary = {}) -> Dictionary:
	var loop_end: Dictionary = {"loop_combine": "any", "loop_conditions": rules}
	loop_end.merge(extra, true)
	return loop_end


# ── When a rule is met ──────────────────────────────────────────


func test_a_flag_rule_can_wait_for_the_flag_to_be_off() -> void:
	var waits_for_set: Dictionary = {"kind": "flag", "flag": "cursed"}
	var waits_for_off: Dictionary = {"kind": "flag", "flag": "cursed", "when": "not_set"}
	var cursed: Dictionary = _now({"flags": {"cursed": true}})
	assert_bool(LoopRules.rule_met(waits_for_set, 0, cursed)).is_true()
	assert_bool(LoopRules.rule_met(waits_for_off, 0, cursed)).is_false()
	assert_bool(LoopRules.rule_met(waits_for_set, 0, _now())).is_false()
	assert_bool(LoopRules.rule_met(waits_for_off, 0, _now())).is_true()


func test_an_item_rule_can_wait_for_the_item_to_be_gone() -> void:
	var waits_to_hold: Dictionary = {"kind": "item", "item": "key"}
	var waits_to_lose: Dictionary = {"kind": "item", "item": "key", "when": "gone"}
	var holding: Dictionary = _now({"owned": {"key": 1}})
	var spent: Dictionary = _now({"owned": {"key": 0}})
	assert_bool(LoopRules.rule_met(waits_to_hold, 0, holding)).is_true()
	assert_bool(LoopRules.rule_met(waits_to_lose, 0, holding)).is_false()
	assert_bool(LoopRules.rule_met(waits_to_lose, 0, spent)).is_true()
	assert_bool(LoopRules.rule_met(waits_to_lose, 0, _now())).is_true()


func test_a_score_rule_reads_the_pass_and_a_coin_rule_the_balance() -> void:
	var good_pass: Dictionary = {"kind": "score", "threshold": 500}
	var poor_pass: Dictionary = {"kind": "score", "threshold": 500, "cmp": "lte"}
	var rich: Dictionary = {"kind": "coins", "threshold": 100}
	var broke: Dictionary = {"kind": "coins", "threshold": 0, "cmp": "lte"}
	var now: Dictionary = _now({"pass_score": 499, "coins": 100})
	assert_bool(LoopRules.rule_met(good_pass, 0, now)).is_false()
	assert_bool(LoopRules.rule_met(poor_pass, 0, now)).is_true()
	assert_bool(LoopRules.rule_met(rich, 0, now)).is_true()
	assert_bool(LoopRules.rule_met(broke, 0, now)).is_false()


func test_a_random_count_is_drawn_inside_its_range_and_then_waited_for() -> void:
	var loop_end: Dictionary = _loop_end([{"kind": "repeats_range", "min": 2, "max": 4}])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	for _draw: int in 40:
		var drawn: Dictionary = LoopRules.draw_counts(loop_end, rng)
		var count: int = int(drawn[0])
		assert_bool(count >= 2 and count <= 4).is_true()
		var one_short: Dictionary = _now({"passes": count - 1, "drawn_counts": drawn})
		var there: Dictionary = _now({"passes": count, "drawn_counts": drawn})
		assert_bool(LoopRules.exit_ready(loop_end, one_short)).is_false()
		assert_bool(LoopRules.exit_ready(loop_end, there)).is_true()


func test_a_range_written_backwards_is_read_in_order() -> void:
	assert_that(LoopRules.range_of({"kind": "repeats_range", "min": 5, "max": 2})).is_equal(
		Vector2i(5, 5)
	)
	assert_that(LoopRules.range_of({"kind": "repeats_range", "min": 0, "max": 3})).is_equal(
		Vector2i(1, 3)
	)


func test_all_needs_every_rule_and_any_needs_one() -> void:
	var rules: Array = [{"kind": "repeats", "count": 2}, {"kind": "flag", "flag": "door_open"}]
	var second_pass: Dictionary = _now({"passes": 2})
	assert_bool(LoopRules.exit_ready(_loop_end(rules), second_pass)).is_true()
	(
		assert_bool(LoopRules.exit_ready(_loop_end(rules, {"loop_combine": "all"}), second_pass))
		. is_false()
	)
	var with_the_door: Dictionary = _now({"passes": 2, "flags": {"door_open": true}})
	(
		assert_bool(LoopRules.exit_ready(_loop_end(rules, {"loop_combine": "all"}), with_the_door))
		. is_true()
	)


# ── The safety limit ────────────────────────────────────────────


func test_a_loop_that_never_meets_its_rules_leaves_at_its_limit() -> void:
	var never: Dictionary = _loop_end([{"kind": "flag", "flag": "never_set"}])
	assert_int(LoopRules.cap_of(never)).is_equal(LoopRules.DEFAULT_CAP)
	assert_bool(LoopRules.exit_ready(never, _now({"passes": LoopRules.DEFAULT_CAP - 1}))).is_false()
	assert_bool(LoopRules.exit_ready(never, _now({"passes": LoopRules.DEFAULT_CAP}))).is_true()
	var own_limit: Dictionary = _loop_end([{"kind": "flag", "flag": "never_set"}], {"loop_cap": 4})
	assert_bool(LoopRules.exit_ready(own_limit, _now({"passes": 3}))).is_false()
	assert_bool(LoopRules.exit_ready(own_limit, _now({"passes": 4}))).is_true()


func test_the_limit_never_cuts_a_count_the_author_asked_for() -> void:
	var long_count: Dictionary = _loop_end([{"kind": "repeats", "count": 80}])
	assert_int(LoopRules.cap_of(long_count)).is_equal(80)
	var long_range: Dictionary = _loop_end(
		[{"kind": "repeats_range", "min": 2, "max": 70}], {"loop_cap": 5}
	)
	assert_int(LoopRules.cap_of(long_range)).is_equal(70)
	# With ALL, the count is played in full before the limit can end the wait for the other rule.
	var both: Dictionary = _loop_end(
		[{"kind": "repeats", "count": 80}, {"kind": "flag", "flag": "never_set"}],
		{"loop_combine": "all"}
	)
	assert_bool(LoopRules.exit_ready(both, _now({"passes": 79}))).is_false()
	assert_bool(LoopRules.exit_ready(both, _now({"passes": 80}))).is_true()


# ── What an older build cannot play ─────────────────────────────


func _graph_with_loop_end(loop_end: Dictionary) -> Dictionary:
	return {"nodes": {"end": {"type": "loop_end", "data": loop_end, "out": []}}}


func test_a_loop_by_the_first_rules_plays_in_an_older_build() -> void:
	var first_rules: Array = [
		{"kind": "repeats", "count": 3},
		{"kind": "counter", "counter": "laps", "threshold": 0, "cmp": "lte"},
		{"kind": "flag", "flag": "door"},
		{"kind": "item", "item": "key"},
	]
	(
		assert_bool(LoopRules.graph_needs_1_0_0(_graph_with_loop_end(_loop_end(first_rules))))
		. is_false()
	)
	assert_bool(LoopRules.graph_needs_1_0_0({"nodes": {}})).is_false()


func test_a_loop_by_a_newer_rule_or_with_its_own_limit_needs_1_0_0() -> void:
	var newer_rules: Array = [
		{"kind": "repeats_range", "min": 2, "max": 4},
		{"kind": "score", "threshold": 500},
		{"kind": "coins", "threshold": 100},
		{"kind": "flag", "flag": "cursed", "when": "not_set"},
		{"kind": "item", "item": "key", "when": "gone"},
	]
	for rule: Dictionary in newer_rules:
		var graph: Dictionary = _graph_with_loop_end(_loop_end([rule]))
		assert_bool(LoopRules.graph_needs_1_0_0(graph)).is_true()
	var own_limit: Dictionary = _loop_end([{"kind": "repeats", "count": 3}], {"loop_cap": 10})
	assert_bool(LoopRules.graph_needs_1_0_0(_graph_with_loop_end(own_limit))).is_true()
	(
		assert_str(JourneyData.content_min_version(false, false, false, false, false, false, true))
		. is_equal(JourneyData.JOURNEY_MIN_APP_VERSION_LOOP_RULES)
	)


# ── How a rule reads ────────────────────────────────────────────


func test_each_kind_has_a_label_and_a_rule_to_start_from() -> void:
	for kind: String in LoopRules.KINDS:
		assert_bool(LoopRules.KIND_LABELS.has(kind)).is_true()
		assert_str(LoopRules.kind_of(LoopRules.new_rule(kind))).is_equal(kind)


func test_the_read_back_says_which_way_a_rule_waits() -> void:
	assert_str(LoopRules.phrase({"kind": "repeats", "count": 1})).is_equal(
		"the player has looped 1 time"
	)
	assert_str(LoopRules.phrase({"kind": "flag", "flag": "cursed", "when": "not_set"})).is_equal(
		"cursed is not set"
	)
	assert_str(LoopRules.phrase({"kind": "item", "item": "k", "when": "gone"}, "the Key")).is_equal(
		"the player no longer has the Key"
	)
	assert_str(LoopRules.phrase({"kind": "score", "threshold": 500})).is_equal(
		"a pass scores 500 or more"
	)
	assert_str(LoopRules.phrase({"kind": "coins", "threshold": 0, "cmp": "lte"})).is_equal(
		"the player has 0 coins or fewer"
	)


func test_the_card_names_the_rule_in_short() -> void:
	assert_str(LoopRules.short_label({"kind": "repeats", "count": 3})).is_equal("×3")
	assert_str(LoopRules.short_label({"kind": "repeats_range", "min": 2, "max": 5})).is_equal(
		"×2–5"
	)
	(
		assert_str(
			LoopRules.short_label(
				{"kind": "counter", "counter": "ammo", "threshold": 0, "cmp": "lte"}
			)
		)
		. is_equal("UNTIL ammo ≤ 0")
	)
	assert_str(LoopRules.short_label({"kind": "flag", "flag": "door"})).is_equal("UNTIL door SET")
	assert_str(LoopRules.short_label({"kind": "item", "item": "k", "when": "gone"})).is_equal(
		"UNTIL ITEM GONE"
	)
	assert_str(LoopRules.short_label({"kind": "score", "threshold": 500})).is_equal(
		"UNTIL PASS SCORE ≥ 500"
	)


# ── Whether a body can meet a rule ──────────────────────────────


func _body(extra: Dictionary = {}) -> Dictionary:
	var body: Dictionary = {
		"counters": {},
		"may_raise": {},
		"may_lower": {},
		"flags": {},
		"cleared_flags": {},
		"items": {},
		"taken_items": {},
		"usable_items": {},
		"has_round": false,
		"cannot_tell": false,
	}
	body.merge(extra, true)
	return body


func test_a_count_of_loops_and_coins_can_always_be_met() -> void:
	assert_bool(LoopRules.can_be_met({"kind": "repeats", "count": 3}, _body())).is_true()
	(
		assert_bool(LoopRules.can_be_met({"kind": "repeats_range", "min": 1, "max": 2}, _body()))
		. is_true()
	)
	assert_bool(LoopRules.can_be_met({"kind": "coins", "threshold": 900}, _body())).is_true()


func test_a_counter_needs_a_body_that_moves_it_the_right_way() -> void:
	var climb: Dictionary = {"kind": "counter", "counter": "laps", "threshold": 3}
	var fall: Dictionary = {"kind": "counter", "counter": "laps", "threshold": 0, "cmp": "lte"}
	assert_bool(LoopRules.can_be_met(climb, _body())).is_false()
	assert_bool(LoopRules.can_be_met(climb, _body({"counters": {"laps": 1}}))).is_true()
	assert_bool(LoopRules.can_be_met(fall, _body({"counters": {"laps": 1}}))).is_false()
	assert_bool(LoopRules.can_be_met(fall, _body({"counters": {"laps": -1}}))).is_true()
	# One pass through every node nets nothing, but a choice in the body may be the one that raises it.
	var evens_out: Dictionary = _body({"counters": {"laps": 0}, "may_raise": {"laps": true}})
	assert_bool(LoopRules.can_be_met(climb, evens_out)).is_true()


func test_a_flag_needs_a_body_that_sets_it_or_clears_it() -> void:
	var waits_for_set: Dictionary = {"kind": "flag", "flag": "door"}
	var waits_for_off: Dictionary = {"kind": "flag", "flag": "door", "when": "not_set"}
	var sets_it: Dictionary = _body({"flags": {"door": true}})
	var clears_it: Dictionary = _body({"cleared_flags": {"door": true}})
	assert_bool(LoopRules.can_be_met(waits_for_set, sets_it)).is_true()
	assert_bool(LoopRules.can_be_met(waits_for_set, clears_it)).is_false()
	assert_bool(LoopRules.can_be_met(waits_for_off, clears_it)).is_true()
	assert_bool(LoopRules.can_be_met(waits_for_off, sets_it)).is_false()


func test_losing_an_item_counts_when_the_player_can_use_it_or_the_body_takes_it() -> void:
	var waits_to_lose: Dictionary = {"kind": "item", "item": "potion", "when": "gone"}
	assert_bool(LoopRules.can_be_met(waits_to_lose, _body())).is_false()
	(
		assert_bool(LoopRules.can_be_met(waits_to_lose, _body({"usable_items": {"potion": true}})))
		. is_true()
	)
	(
		assert_bool(LoopRules.can_be_met(waits_to_lose, _body({"taken_items": {"potion": true}})))
		. is_true()
	)
	var waits_to_hold: Dictionary = {"kind": "item", "item": "potion"}
	assert_bool(LoopRules.can_be_met(waits_to_hold, _body())).is_false()
	assert_bool(LoopRules.can_be_met(waits_to_hold, _body({"items": {"potion": true}}))).is_true()


func test_a_score_to_reach_needs_a_round_in_the_body() -> void:
	var reach: Dictionary = {"kind": "score", "threshold": 500}
	assert_bool(LoopRules.can_be_met(reach, _body())).is_false()
	assert_bool(LoopRules.can_be_met(reach, _body({"has_round": true}))).is_true()
	(
		assert_bool(
			LoopRules.can_be_met({"kind": "score", "threshold": 500, "cmp": "lte"}, _body())
		)
		. is_true()
	)


func test_a_mini_game_in_the_body_leaves_the_check_unable_to_say_no() -> void:
	var unreadable: Dictionary = _body({"cannot_tell": true})
	assert_bool(LoopRules.can_be_met({"kind": "flag", "flag": "door"}, unreadable)).is_true()
	assert_bool(LoopRules.can_be_met({"kind": "item", "item": "key"}, unreadable)).is_true()
	(
		assert_bool(
			LoopRules.can_be_met({"kind": "counter", "counter": "laps", "threshold": 3}, unreadable)
		)
		. is_true()
	)
