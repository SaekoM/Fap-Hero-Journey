extends GdUnitTestSuite

# JourneySequel: the link from a sequel to the journey it continues, what it carries over, which
# journeys can be continued, and how each part finds the other.


func _linked(carry_over: Array = ["coins", "flags"]) -> Dictionary:
	return {"id": "j_part1", "name": "Part One", "carry_over": carry_over}


# ── The link in journey.json ─────────────────────────────────────────────────


func test_a_journey_that_continues_nothing_has_no_link() -> void:
	assert_bool(JourneySequel.has_link(JourneySequel.parse_link({}))).is_false()
	(
		assert_bool(JourneySequel.has_link(JourneySequel.parse_link({"ContinuesFrom": "junk"})))
		. is_false()
	)
	# A link with no id is no link, whatever else it says.
	var nameless: Dictionary = {"ContinuesFrom": {"JourneyId": " ", "Name": "Part One"}}
	assert_bool(JourneySequel.has_link(JourneySequel.parse_link(nameless))).is_false()


func test_a_link_is_written_and_read_back() -> void:
	var journey: Dictionary = {"Name": "Part Two"}
	JourneySequel.write_link(journey, _linked(["flags", "coins"]))
	assert_str(str((journey["ContinuesFrom"] as Dictionary)["JourneyId"])).is_equal("j_part1")
	var link: Dictionary = JourneySequel.parse_link(journey)
	assert_str(str(link["id"])).is_equal("j_part1")
	assert_str(str(link["name"])).is_equal("Part One")
	# Kinds come back in the builder's order, whatever order they were written in.
	assert_array(link["carry_over"]).is_equal(["coins", "flags"])


# A journey that continues nothing must save exactly as it did before sequels existed.
func test_no_link_writes_no_keys_and_removes_old_ones() -> void:
	var journey: Dictionary = {"Name": "Alone"}
	JourneySequel.write_link(journey, JourneySequel.no_link())
	assert_bool(journey.has("ContinuesFrom")).is_false()
	assert_bool(journey.has("CarryOver")).is_false()
	var unlinked: Dictionary = {"ContinuesFrom": {"JourneyId": "j_x"}, "CarryOver": ["coins"]}
	JourneySequel.write_link(unlinked, JourneySequel.no_link())
	assert_bool(unlinked.has("ContinuesFrom")).is_false()
	assert_bool(unlinked.has("CarryOver")).is_false()


func test_unknown_and_repeated_carry_over_kinds_are_dropped() -> void:
	assert_array(JourneySequel.known_kinds(["score", "nonsense", "score", "coins"])).is_equal(
		["coins", "score"]
	)
	assert_array(JourneySequel.known_kinds("not a list")).is_empty()


func test_a_kind_is_carried_only_when_the_journey_is_linked_and_lists_it() -> void:
	assert_bool(JourneySequel.carries(_linked(), "coins")).is_true()
	assert_bool(JourneySequel.carries(_linked(), "items")).is_false()
	var unlinked: Dictionary = {"id": "", "name": "", "carry_over": ["coins"]}
	assert_bool(JourneySequel.carries(unlinked, "coins")).is_false()


func test_a_kind_is_switched_on_and_off_without_touching_the_original() -> void:
	var link: Dictionary = _linked(["coins"])
	var with_items: Dictionary = JourneySequel.with_kind(link, "items", true)
	assert_array(with_items["carry_over"]).is_equal(["coins", "items"])
	assert_array(JourneySequel.with_kind(with_items, "coins", false)["carry_over"]).is_equal(
		["items"]
	)
	assert_array(JourneySequel.with_kind(link, "coins", true)["carry_over"]).is_equal(["coins"])
	assert_array(link["carry_over"]).is_equal(["coins"])


# ── Which journeys can be continued ──────────────────────────────────────────


func test_an_unlocked_journey_with_an_id_can_be_continued() -> void:
	var verdict: Dictionary = JourneySequel.can_continue_from({"journey_id": "j_part1"}, "j_part2")
	assert_bool(verdict["ok"]).is_true()


func test_a_locked_journey_cannot_be_continued() -> void:
	var verdict: Dictionary = JourneySequel.can_continue_from(
		{"journey_id": "j_part1", "locked": true}, "j_part2"
	)
	assert_bool(verdict["ok"]).is_false()
	assert_str(str(verdict["refused"])).is_equal(JourneySequel.REFUSED_LOCKED)


func test_a_journey_cannot_continue_itself_a_rendition_or_one_with_no_id() -> void:
	(
		assert_str(str(JourneySequel.can_continue_from({"journey_id": "j_me"}, "j_me")["refused"]))
		. is_equal(JourneySequel.REFUSED_ITSELF)
	)
	(
		assert_str(
			str(
				(
					JourneySequel
					. can_continue_from({"journey_id": "j_r", "is_rendition": true}, "j_me")["refused"]
				)
			)
		)
		. is_equal(JourneySequel.REFUSED_RENDITION)
	)
	(
		assert_str(str(JourneySequel.can_continue_from({"journey_id": ""}, "j_me")["refused"]))
		. is_equal(JourneySequel.REFUSED_NO_ID)
	)
	# A new journey has no id of its own yet; it can still continue any other.
	assert_bool(JourneySequel.can_continue_from({"journey_id": "j_part1"}, "")["ok"]).is_true()


# ── Each part finds the other ────────────────────────────────────────────────


func _catalogue() -> Array:
	return [
		{"journey_id": "j_part1", "title": "Part One", "sequel_link": JourneySequel.no_link()},
		{"journey_id": "j_part2", "title": "Part Two", "sequel_link": _linked()},
		{
			"journey_id": "j_part3",
			"title": "Part Three",
			"sequel_link": {"id": "j_part2", "name": "Part Two", "carry_over": []},
		},
		{"journey_id": "j_side", "title": "Side Story", "sequel_link": _linked()},
	]


func test_a_sequel_finds_the_journey_it_continues_when_it_is_installed() -> void:
	assert_str(str(JourneySequel.earlier_part(_linked(), _catalogue())["title"])).is_equal(
		"Part One"
	)
	var missing: Dictionary = {"id": "j_gone", "name": "Gone", "carry_over": []}
	assert_bool(JourneySequel.earlier_part(missing, _catalogue()).is_empty()).is_true()
	(
		assert_bool(JourneySequel.earlier_part(JourneySequel.no_link(), _catalogue()).is_empty())
		. is_true()
	)


func test_a_journey_finds_every_installed_sequel_of_it() -> void:
	var titles: Array = []
	for sequel: Dictionary in JourneySequel.sequels_of("j_part1", _catalogue()):
		titles.append(sequel["title"])
	assert_array(titles).contains_exactly_in_any_order(["Part Two", "Side Story"])
	assert_int(JourneySequel.sequels_of("j_part2", _catalogue()).size()).is_equal(1)
	assert_array(JourneySequel.sequels_of("j_part3", _catalogue())).is_empty()
	# A journey with no id is continued by nothing, even by journeys with no link.
	assert_array(JourneySequel.sequels_of("", _catalogue())).is_empty()


# ── What a continued run starts with ─────────────────────────────────────────


# The player's finished run of Part One.
func _finished_run() -> Dictionary:
	return {
		"coins": 120,
		"score": 4500,
		"total_actions": 900,
		"flags": ["spared_the_guard", "found_the_key", "part_one_only"],
		"counters": {"trust": 3, "wounds": 2, "part_one_only": 9},
		"inventory":
		[
			{"id": "long_game"},  # a built-in item
			{"id": "itm_0000aaaa0000bbbb"},  # a custom item the sequel also has
			{"id": "itm_1111cccc1111dddd"},  # a custom item only Part One has
		],
		"current_node": "n_ending_b",
	}


# Part Two as it is played: it declares two of the flags, one counter, and has one of the items.
func _sequel() -> Dictionary:
	return {
		"flags": [{"name": "spared_the_guard"}, {"name": "found_the_key"}, {"name": "new_flag"}],
		"counters": [{"name": "trust"}],
		"items": [{"id": "itm_0000aaaa0000bbbb"}, {"id": "itm_9999eeee9999ffff"}],
	}


func _everything_linked() -> Dictionary:
	return _linked(["coins", "score", "items", "flags", "counters"])


func test_everything_ticked_carries_what_the_sequel_can_take() -> void:
	var start: Dictionary = JourneySequel.carried_start(
		_finished_run(), _everything_linked(), _sequel()
	)
	assert_int(int(start["coins"])).is_equal(120)
	assert_int(int(start["score"])).is_equal(4500)
	# Points carry; the earlier journey's stroke counts do not.
	assert_bool(start.has("total_actions")).is_false()
	# Only the flags and counters the sequel declares arrive.
	assert_array(start["flags"]).contains_exactly_in_any_order(
		["spared_the_guard", "found_the_key"]
	)
	assert_that(start["counters"]).is_equal({"trust": 3})
	# A built-in item always arrives; a custom one only when the sequel has the same item.
	var item_ids: Array = []
	for owned: Dictionary in start["inventory"]:
		item_ids.append(owned["id"])
	assert_array(item_ids).contains_exactly_in_any_order(["long_game", "itm_0000aaaa0000bbbb"])
	# Where Part One ended is not carried: the sequel begins at its own START.
	assert_bool(start.has("current_node")).is_false()


func test_an_unticked_kind_is_left_for_the_sequel_to_start_at_its_own_value() -> void:
	var start: Dictionary = JourneySequel.carried_start(
		_finished_run(), _linked(["flags"]), _sequel()
	)
	assert_bool(start.has("coins")).is_false()
	assert_bool(start.has("score")).is_false()
	assert_array(start["inventory"]).is_empty()
	assert_that(start["counters"]).is_equal({})
	assert_int((start["flags"] as Array).size()).is_equal(2)


func test_nothing_is_carried_without_a_link_or_from_an_empty_run() -> void:
	var unlinked: Dictionary = JourneySequel.carried_start(
		_finished_run(), JourneySequel.no_link(), _sequel()
	)
	assert_bool(unlinked.has("coins")).is_false()
	assert_array(unlinked["flags"]).is_empty()
	var from_nothing: Dictionary = JourneySequel.carried_start({}, _everything_linked(), _sequel())
	assert_int(int(from_nothing["coins"])).is_equal(0)
	assert_array(from_nothing["inventory"]).is_empty()


# A record written by hand or by another version may hold the wrong kinds of value.
func test_a_malformed_finished_run_carries_nothing_and_does_not_fail() -> void:
	var odd_run: Dictionary = {"flags": "yes", "counters": [1, 2], "inventory": ["long_game", {}]}
	var start: Dictionary = JourneySequel.carried_start(odd_run, _everything_linked(), _sequel())
	assert_array(start["flags"]).is_empty()
	assert_that(start["counters"]).is_equal({})
	assert_array(start["inventory"]).is_empty()


func test_names_are_read_from_definitions_by_key() -> void:
	(
		assert_array(JourneySequel.names_in([{"name": "a"}, {"name": ""}, "junk", {"name": "b"}]))
		. is_equal(["a", "b"])
	)
	assert_array(JourneySequel.names_in([{"id": "itm_1"}], "id")).is_equal(["itm_1"])
	assert_array(JourneySequel.names_in("not a list")).is_empty()
