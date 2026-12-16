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


# GO STRAIGHT ON: written only when set, so a sequel without it saves as it did before.
func test_going_straight_on_is_written_only_when_set() -> void:
	var journey: Dictionary = {"Name": "Part Two"}
	JourneySequel.write_link(journey, _linked())
	assert_bool((journey["ContinuesFrom"] as Dictionary).has("GoStraightOn")).is_false()
	assert_bool(JourneySequel.goes_straight_on(JourneySequel.parse_link(journey))).is_false()

	JourneySequel.write_link(journey, JourneySequel.with_straight_on(_linked(), true))
	assert_bool(bool((journey["ContinuesFrom"] as Dictionary)["GoStraightOn"])).is_true()
	assert_bool(JourneySequel.goes_straight_on(JourneySequel.parse_link(journey))).is_true()
	# No link goes nowhere, whatever it says.
	var no_link: Dictionary = JourneySequel.with_straight_on(JourneySequel.no_link(), true)
	assert_bool(JourneySequel.goes_straight_on(no_link)).is_false()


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


# ── STARTS FROM: where a continued run begins (SERIES_DESIGN.md section 3) ───


func _ending_row(ending: String, start: String) -> Dictionary:
	return {"Ending": ending, "EndingTitle": "Title of " + ending, "Start": start}


# Written only when a row is set, so a sequel without one saves as it did before.
func test_starts_from_is_written_only_when_a_row_is_set() -> void:
	var journey: Dictionary = {"Name": "Part Two"}
	JourneySequel.write_link(journey, _linked())
	assert_bool((journey["ContinuesFrom"] as Dictionary).has("StartsFrom")).is_false()

	var link: Dictionary = JourneySequel.with_start(_linked(), "end_a", "Round — A", "n_7")
	JourneySequel.write_link(journey, link)
	assert_array((journey["ContinuesFrom"] as Dictionary)["StartsFrom"]).is_equal(
		[{"Ending": "end_a", "EndingTitle": "Round — A", "Start": "n_7"}]
	)
	var read_back: Dictionary = JourneySequel.parse_link(journey)
	assert_str(JourneySequel.start_for_ending(read_back, "end_a")).is_equal("n_7")
	assert_str(JourneySequel.start_for_ending(read_back, "end_b")).is_equal("")


# A row naming no ending or no start says nothing, and an ending named twice keeps its first row.
func test_rows_that_say_nothing_are_dropped_when_read() -> void:
	var journey: Dictionary = {
		"ContinuesFrom":
		{
			"JourneyId": "j_part1",
			"StartsFrom":
			[
				_ending_row("", "n_1"),
				_ending_row("end_a", ""),
				"junk",
				_ending_row("end_b", "n_2"),
				_ending_row("end_b", "n_3"),
			],
		}
	}
	var rows: Array = JourneySequel.start_rows_of(JourneySequel.parse_link(journey))
	assert_int(rows.size()).is_equal(1)
	assert_str(str((rows[0] as Dictionary)["start"])).is_equal("n_2")
	# No link, no rows, whatever the link holds.
	assert_array(JourneySequel.start_rows_of({"id": "", "starts_from": rows})).is_empty()


# Setting a row keeps its place, START removes it, and the link given is left as it was.
func test_a_row_is_set_changed_and_removed() -> void:
	var original: Dictionary = _linked()
	var link: Dictionary = JourneySequel.with_start(original, "end_a", "A", "n_1")
	link = JourneySequel.with_start(link, "end_b", "B", "n_2")
	link = JourneySequel.with_start(link, "end_a", "A", "n_9")
	var endings: Array = []
	for row: Dictionary in JourneySequel.start_rows_of(link):
		endings.append(row["ending"])
	assert_array(endings).is_equal(["end_a", "end_b"])
	assert_str(JourneySequel.start_for_ending(link, "end_a")).is_equal("n_9")
	link = JourneySequel.with_start(link, "end_a", "A", "")
	assert_str(JourneySequel.start_for_ending(link, "end_a")).is_equal("")
	assert_int(JourneySequel.start_rows_of(link).size()).is_equal(1)
	assert_array(JourneySequel.start_rows_of(original)).is_empty()


# A continued run starts at the row's node, or at START (""): no row, a node since deleted, or a
# finished run that recorded no ending.
func test_where_a_continued_run_starts() -> void:
	var link: Dictionary = JourneySequel.with_start(_linked(), "end_a", "A", "n_1")
	link = JourneySequel.with_start(link, "end_b", "B", "n_gone")
	var nodes: Dictionary = {"n_0": {}, "n_1": {}}
	assert_str(JourneySequel.start_node_for(link, "end_a", nodes)).is_equal("n_1")
	assert_str(JourneySequel.start_node_for(link, "end_b", nodes)).is_equal("")
	assert_str(JourneySequel.start_node_for(link, "end_c", nodes)).is_equal("")
	assert_str(JourneySequel.start_node_for(link, "", nodes)).is_equal("")


# An earlier journey's endings: nodes its START reaches with no way on, and forks with an open choice.
# Aftercare, which nothing on the journey's way leads into, and unconnected nodes are not endings.
func test_the_endings_of_the_earlier_journey() -> void:
	var journey: Dictionary = {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"name": "One"}, "out": [{"to": "f"}]},
			"f":
			{
				"type": "fork",
				"data": {"title": "Choose"},
				"out": [{"to": "r2"}, {"to": ""}, {"to": "s"}],
			},
			"r2": {"type": "round", "data": {"name": "Two"}, "out": []},
			"s": {"type": "storyboard", "data": {"name": "Last"}, "out": [{"to": ""}]},
			"care": {"type": "round", "data": {"name": "Aftercare"}, "out": []},
			"shut": {"type": "fork", "data": {"title": "Closed"}, "out": [{"to": "r2"}]},
		},
	}
	var ids: Array = []
	var open_choices: Array = []
	for ending: Dictionary in JourneySequel.endings_of(journey):
		ids.append(ending["id"])
		if bool(ending["open_choice"]):
			open_choices.append(ending["id"])
	assert_array(ids).is_equal(["f", "r2", "s"])
	assert_array(open_choices).is_equal(["f"])
	assert_array(JourneySequel.endings_of({})).is_empty()


# A fork's open choices are shown by their own names, "Choice <n>" for an unnamed one, so forks and choices
# with no video can be told apart. The fork's own name stays the title a finished run is matched by.
func test_an_open_choice_ending_is_shown_by_its_choices_names() -> void:
	var journey: Dictionary = {
		"start": "f",
		"nodes":
		{
			"f":
			{
				"type": "fork",
				"data": {"title": "Choose"},
				"out": [{"to": "", "name": "Support"}, {"to": "r"}, {"to": ""}],
			},
			"r": {"type": "round", "data": {"name": "Go on"}, "out": [{"to": "f"}]},
		},
	}
	var fork_ending: Dictionary = JourneySequel.endings_of(journey)[0]
	assert_array(fork_ending["choice_names"]).is_equal(["Support", "Choice 3"])
	assert_str(JourneySequel.label_of_ending(fork_ending)).contains("Support / Choice 3")
	assert_str(JourneySequel.label_of_ending(fork_ending)).starts_with(str(fork_ending["title"]))


# A Part 2 that is itself a sequel can end on a branch only its own STARTS FROM node reaches: a Part 3
# lists that ending too.
func test_endings_reached_from_the_journeys_own_start_nodes_are_listed() -> void:
	var journey: Dictionary = {
		"start": "a",
		"nodes":
		{
			"a": {"type": "round", "data": {}, "out": []},
			"x": {"type": "round", "data": {}, "out": [{"to": "e"}]},
			"e": {"type": "round", "data": {}, "out": []},
		},
		"sequel_link": JourneySequel.with_start(_linked(), "part1_end", "End", "x"),
	}
	var ids: Array = []
	for ending: Dictionary in JourneySequel.endings_of(journey):
		ids.append(ending["id"])
	assert_array(ids).is_equal(["a", "e"])


# A deleted start node leaves its row behind (so undo brings both back); the builder warns about it at save.
func test_rows_whose_start_node_is_gone_are_found() -> void:
	var link: Dictionary = JourneySequel.with_start(_linked(), "end_a", "A", "n_1")
	link = JourneySequel.with_start(link, "end_b", "B", "n_gone")
	var gone: Array = JourneySequel.rows_without_their_start(link, {"n_1": {}})
	assert_array(gone).has_size(1)
	assert_str(str((gone[0] as Dictionary)["ending"])).is_equal("end_b")
	assert_array(JourneySequel.rows_without_their_start(JourneySequel.no_link(), {})).is_empty()


# The id is what a sequel matches on; the title and revision say what it was when the journey changes.
func test_a_finished_run_records_where_it_ended_and_in_which_revision() -> void:
	var journey: Dictionary = {
		"nodes": {"end_a": {"type": "storyboard", "data": {"name": "The Good End"}, "out": []}},
		"release": {"revision": 3},
	}
	var ended: Dictionary = JourneySequel.finished_on(journey, "end_a")
	assert_str(str(ended["reached_node"])).is_equal("end_a")
	assert_str(str(ended["reached_title"])).is_equal(
		JourneyData.graph_node_label(journey["nodes"], "end_a")
	)
	assert_int(int(ended["journey_revision"])).is_equal(3)


func test_a_finished_run_with_no_ending_or_revision_still_records() -> void:
	var ended: Dictionary = JourneySequel.finished_on({}, "")
	assert_str(str(ended["reached_node"])).is_equal("")
	assert_str(str(ended["reached_title"])).is_equal("")
	assert_int(int(ended["journey_revision"])).is_equal(0)
	# A node that is not in the journey has no title to record.
	assert_str(str(JourneySequel.finished_on({"nodes": {}}, "gone")["reached_title"])).is_equal("")


# ── An ending whose node was re-made: found by its title ────────────────────


func _earlier_with_endings(endings: Dictionary) -> Dictionary:
	var nodes: Dictionary = {"start": {"type": "round", "data": {}, "out": []}}
	var out: Array = []
	for id: String in endings:
		nodes[id] = {"type": "storyboard", "data": {"name": endings[id]}, "out": []}
		out.append({"to": id})
	nodes["start"] = {"type": "fork", "data": {"title": "Which"}, "out": out}
	return {"start": "start", "nodes": nodes}


func _title_of(earlier: Dictionary, id: String) -> String:
	return JourneyData.graph_node_label(earlier["nodes"], id)


# Part 1 re-made its ending node: the row still names the old id, the finished run the new one.
func test_a_run_of_a_newer_revision_finds_its_row_by_the_endings_title() -> void:
	var earlier: Dictionary = _earlier_with_endings({"new_a": "Good", "end_b": "Bad"})
	var link: Dictionary = JourneySequel.with_start(
		_linked(), "old_a", _title_of(earlier, "new_a"), "n_1"
	)
	var run: Dictionary = {"reached_node": "new_a", "reached_title": _title_of(earlier, "new_a")}
	var nodes: Dictionary = {"n_1": {}}
	assert_str(JourneySequel.start_node_for_run(link, run, nodes, earlier)).is_equal("n_1")
	# Without the earlier journey to check against, a title is not trusted.
	assert_str(JourneySequel.start_node_for_run(link, run, nodes)).is_equal("")


# The player finished the old Part 1; the sequel's row names the re-made node.
func test_a_run_of_an_older_revision_finds_its_row_by_the_endings_title() -> void:
	var earlier: Dictionary = _earlier_with_endings({"new_a": "Good"})
	var link: Dictionary = JourneySequel.with_start(
		_linked(), "new_a", _title_of(earlier, "new_a"), "n_1"
	)
	var run: Dictionary = {"reached_node": "old_a", "reached_title": _title_of(earlier, "new_a")}
	assert_str(JourneySequel.start_node_for_run(link, run, {"n_1": {}}, earlier)).is_equal("n_1")


# Two endings of the installed journey that share a name are two endings: the one with no row is START.
func test_a_title_never_stands_in_for_another_live_ending() -> void:
	var earlier: Dictionary = _earlier_with_endings({"end_a": "The End", "end_b": "The End"})
	var link: Dictionary = JourneySequel.with_start(
		_linked(), "end_a", _title_of(earlier, "end_a"), "n_1"
	)
	var run: Dictionary = {"reached_node": "end_b", "reached_title": _title_of(earlier, "end_b")}
	assert_str(JourneySequel.start_node_for_run(link, run, {"n_1": {}}, earlier)).is_equal("")
	# One name, one live ending with a row, and a run that ended on another live node: still START.
	var apart: Dictionary = _earlier_with_endings({"end_a": "Good", "end_b": "Bad"})
	var apart_link: Dictionary = JourneySequel.with_start(_linked(), "end_a", "Bad", "n_1")
	var apart_run: Dictionary = {"reached_node": "end_b", "reached_title": "Bad"}
	(
		assert_str(JourneySequel.start_node_for_run(apart_link, apart_run, {"n_1": {}}, apart))
		. is_equal("")
	)


func test_the_node_id_still_comes_first_and_an_old_record_has_no_title() -> void:
	var earlier: Dictionary = _earlier_with_endings({"end_a": "Good"})
	var link: Dictionary = JourneySequel.with_start(_linked(), "end_a", "Good", "n_1")
	var nodes: Dictionary = {"n_1": {}}
	var by_id: Dictionary = {"reached_node": "end_a", "reached_title": "Renamed"}
	assert_str(JourneySequel.start_node_for_run(link, by_id, nodes, earlier)).is_equal("n_1")
	(
		assert_str(JourneySequel.start_node_for_run(link, {"reached_node": "gone"}, nodes, earlier))
		. is_equal("")
	)
	assert_str(JourneySequel.start_node_for_run(link, {}, nodes, earlier)).is_equal("")


# ── What an ending is called ─────────────────────────────────────────────────


# The row keeps the node's own name and that it is an open choice; the words are added when it is shown.
func test_an_open_choice_is_saved_as_a_mark_not_as_words() -> void:
	var link: Dictionary = JourneySequel.with_start(_linked(), "fork_1", "Choose", "n_1", true)
	var on_disk: Dictionary = {}
	JourneySequel.write_link(on_disk, link)
	var saved_row: Dictionary = on_disk["ContinuesFrom"]["StartsFrom"][0]
	assert_str(str(saved_row["EndingTitle"])).is_equal("Choose")
	assert_bool(bool(saved_row["OpenChoice"])).is_true()
	var read_back: Dictionary = JourneySequel.start_rows_of(JourneySequel.parse_link(on_disk))[0]
	assert_bool(bool(read_back["open_choice"])).is_true()
	assert_str(JourneySequel.row_label(read_back)).contains("Choose")
	assert_str(JourneySequel.row_label(read_back)).is_not_equal("Choose")
	# A plain ending writes no mark and is called by its name.
	var plain: Dictionary = {}
	JourneySequel.write_link(plain, JourneySequel.with_start(_linked(), "end_a", "Good", "n_1"))
	(
		assert_bool((plain["ContinuesFrom"]["StartsFrom"][0] as Dictionary).has("OpenChoice"))
		. is_false()
	)
	assert_str(JourneySequel.ending_label("Good", false)).is_equal("Good")


func test_a_finished_run_records_the_choice_that_ended_it() -> void:
	assert_int(int(JourneySequel.finished_on({}, "fork_1", 2)["reached_choice"])).is_equal(2)
	assert_int(int(JourneySequel.finished_on({}, "end_a")["reached_choice"])).is_equal(-1)


# ── A start only a continued run reaches ─────────────────────────────────────


func test_a_start_that_start_does_not_lead_to_needs_a_build_that_knows_it() -> void:
	var graph: Dictionary = {
		"start": "a",
		"nodes":
		{
			"a": {"type": "round", "data": {}, "out": [{"to": "b"}]},
			"b": {"type": "round", "data": {}, "out": []},
			"side": {"type": "round", "data": {}, "out": []},
		},
	}
	var on_the_way: Dictionary = JourneySequel.with_start(_linked(), "end_a", "A", "b")
	assert_bool(JourneySequel.begins_beyond_start(on_the_way, graph)).is_false()
	var beyond: Dictionary = JourneySequel.with_start(_linked(), "end_a", "A", "side")
	assert_bool(JourneySequel.begins_beyond_start(beyond, graph)).is_true()
	# A row whose node is gone starts at START, and a journey that continues nothing has no rows.
	var gone: Dictionary = JourneySequel.with_start(_linked(), "end_a", "A", "deleted")
	assert_bool(JourneySequel.begins_beyond_start(gone, graph)).is_false()
	assert_bool(JourneySequel.begins_beyond_start(JourneySequel.no_link(), graph)).is_false()
	assert_str(JourneyData.content_min_version(false, false, false, false, true)).is_equal(
		JourneyData.JOURNEY_MIN_APP_VERSION_SEQUEL_STARTS
	)


# ▶ TEST AS CONTINUED: the seeds are given as a finished run's, so an unticked kind is not given at all.
func test_test_seeds_are_carried_as_a_finished_run_would_carry_them() -> void:
	var seeded: Dictionary = JourneySequel.finished_run_from_seeds(
		500, 40, ["met_her", "undeclared"], ["potion"], {"notches": 3}
	)
	var sequel: Dictionary = {"flags": [{"name": "met_her"}], "counters": [], "items": []}
	var start: Dictionary = JourneySequel.carried_start(seeded, _linked(["coins", "flags"]), sequel)
	assert_int(int(start["coins"])).is_equal(40)
	assert_array(start["flags"]).contains_exactly(["met_her"])
	assert_bool(start.has("score")).is_false()
	assert_array(start["inventory"]).is_empty()


# ── One rule for which journey continues which ───────────────────────────────


func test_a_journey_continues_the_one_its_link_names_and_never_itself() -> void:
	assert_bool(JourneySequel.continues(_linked(), "j_two", str(_linked()["id"]))).is_true()
	assert_bool(JourneySequel.continues(_linked(), "j_two", "j_other")).is_false()
	(
		assert_bool(JourneySequel.continues(_linked(), str(_linked()["id"]), str(_linked()["id"])))
		. is_false()
	)
	assert_bool(JourneySequel.continues(JourneySequel.no_link(), "j_two", "")).is_false()


func test_sequels_are_ordered_by_title_then_folder() -> void:
	var b: Dictionary = {"title": "Beta", "folder": "x"}
	var a2: Dictionary = {"title": "alpha", "folder": "z"}
	var a1: Dictionary = {"title": "Alpha", "folder": "y"}
	var ordered: Array = [b, a2, a1]
	ordered.sort_custom(JourneySequel.comes_before)
	assert_array(ordered).is_equal([a1, a2, b])


# "(unnamed)" is what every unnamed node is called: no title to find an ending by.
func test_an_unnamed_ending_records_no_title() -> void:
	var journey: Dictionary = {"nodes": {"end_a": {"type": "storyboard", "data": {}, "out": []}}}
	assert_str(str(JourneySequel.finished_on(journey, "end_a")["reached_title"])).is_equal("")
	assert_str(JourneyData.graph_node_own_name(journey["nodes"], "end_a")).is_equal("")
	var fork: Dictionary = {"f": {"type": "fork", "data": {"title": " Which way "}, "out": []}}
	assert_str(JourneyData.graph_node_own_name(fork, "f")).is_equal("Which way")


# ── Which endings a sequel follows (SERIES_DESIGN.md section 3.8) ────────────


func _run_ending_on(node: String) -> Dictionary:
	return {"reached_node": node}


# A sequel saved before 3.8 has neither key: it follows every ending, at START unless a row says otherwise.
func test_a_sequel_with_neither_key_follows_every_ending_at_start() -> void:
	var link: Dictionary = JourneySequel.parse_link(
		{"ContinuesFrom": {"JourneyId": "j_part1", "Name": "Part One"}}
	)
	assert_array(JourneySequel.endings_not_followed(link)).is_empty()
	assert_that(JourneySequel.other_endings_of(link)).is_equal({"stop": false, "start": ""})
	assert_bool(JourneySequel.follows(link, _run_ending_on("end_a"))).is_true()
	assert_bool(JourneySequel.follows(link, {})).is_true()
	(
		assert_str(JourneySequel.start_node_for_run(link, _run_ending_on("end_a"), {"n_1": {}}))
		. is_equal("")
	)
	assert_bool(JourneySequel.leaves_out_endings(link)).is_false()
	# No link follows nothing.
	assert_bool(JourneySequel.follows(JourneySequel.no_link(), _run_ending_on("end_a"))).is_false()


func test_an_ending_it_does_not_follow_is_not_continued_from() -> void:
	var link: Dictionary = JourneySequel.with_stop(_linked(), "end_bad", "Bad")
	assert_bool(JourneySequel.follows(link, _run_ending_on("end_bad"))).is_false()
	assert_bool(JourneySequel.follows(link, _run_ending_on("end_good"))).is_true()
	assert_bool(JourneySequel.leaves_out_endings(link)).is_true()
	assert_bool(JourneySequel.follows_no_ending(link)).is_false()


func test_every_other_ending_can_stop_start_at_start_or_start_at_a_node() -> void:
	var nodes: Dictionary = {"n_1": {}, "n_2": {}}
	var named: Dictionary = JourneySequel.with_start(_linked(), "end_good", "Good", "n_1")

	var stopped: Dictionary = JourneySequel.with_other_endings(named, true)
	assert_bool(JourneySequel.follows(stopped, _run_ending_on("end_good"))).is_true()
	assert_bool(JourneySequel.follows(stopped, _run_ending_on("end_other"))).is_false()
	assert_bool(JourneySequel.leaves_out_endings(stopped)).is_true()

	var at_start: Dictionary = JourneySequel.with_other_endings(stopped, false)
	assert_bool(JourneySequel.follows(at_start, _run_ending_on("end_other"))).is_true()
	(
		assert_str(JourneySequel.start_node_for_run(at_start, _run_ending_on("end_other"), nodes))
		. is_equal("")
	)
	assert_bool(JourneySequel.leaves_out_endings(at_start)).is_false()

	var at_a_node: Dictionary = JourneySequel.with_other_endings(named, false, "n_2")
	assert_bool(JourneySequel.follows(at_a_node, _run_ending_on("end_other"))).is_true()
	(
		assert_str(JourneySequel.start_node_for_run(at_a_node, _run_ending_on("end_other"), nodes))
		. is_equal("n_2")
	)
	# The ending with a row of its own still starts at its own node.
	(
		assert_str(JourneySequel.start_node_for_run(at_a_node, _run_ending_on("end_good"), nodes))
		. is_equal("n_1")
	)
	# Every other ending's node since deleted: START.
	(
		assert_str(JourneySequel.start_node_for_run(at_a_node, _run_ending_on("end_other"), {}))
		. is_equal("")
	)
	assert_array(JourneySequel.continued_start_nodes(at_a_node)).is_equal(["n_1", "n_2"])


# A run recorded before `reached_node` existed names no ending: only every other ending decides.
func test_a_run_with_no_recorded_ending_goes_by_every_other_ending() -> void:
	var stop_named: Dictionary = JourneySequel.with_stop(_linked(), "end_bad", "Bad")
	assert_bool(JourneySequel.follows(stop_named, {})).is_true()
	assert_bool(JourneySequel.follows(stop_named, {"reached_node": ""})).is_true()
	var others_stopped: Dictionary = JourneySequel.with_other_endings(
		JourneySequel.with_start(_linked(), "end_good", "Good", "n_1"), true
	)
	assert_bool(JourneySequel.follows(others_stopped, {})).is_false()
	var others_at_a_node: Dictionary = JourneySequel.with_other_endings(_linked(), false, "n_2")
	assert_str(JourneySequel.start_node_for_run(others_at_a_node, {}, {"n_2": {}})).is_equal("n_2")


# Part 1 re-made its bad ending: the stop row names the old id, the run the new one. Only the title can
# match it, as it does for a start row (start_node_for_run), so the two never disagree.
func test_a_stop_only_the_title_can_match_still_stops() -> void:
	var earlier: Dictionary = _earlier_with_endings({"new_bad": "Bad", "end_good": "Good"})
	var link: Dictionary = JourneySequel.with_stop(
		_linked(), "old_bad", _title_of(earlier, "new_bad")
	)
	var run: Dictionary = {
		"reached_node": "new_bad", "reached_title": _title_of(earlier, "new_bad")
	}
	assert_bool(JourneySequel.follows(link, run, earlier)).is_false()
	# Without the earlier journey to check the title against, the run goes by every other ending.
	assert_bool(JourneySequel.follows(link, run)).is_true()
	# The same with every other ending stopped, and a start row only the title can match: it follows.
	var started: Dictionary = JourneySequel.with_other_endings(
		JourneySequel.with_start(_linked(), "old_bad", _title_of(earlier, "new_bad"), "n_1"), true
	)
	assert_bool(JourneySequel.follows(started, run, earlier)).is_true()
	assert_str(JourneySequel.start_node_for_run(started, run, {"n_1": {}}, earlier)).is_equal("n_1")
	# One title on a start row and on a stop row: it can't be told which, so every other ending decides.
	var both: Dictionary = JourneySequel.with_stop(
		started, "older_bad", _title_of(earlier, "new_bad")
	)
	assert_bool(JourneySequel.follows(both, run, earlier)).is_false()
	assert_str(JourneySequel.start_node_for_run(both, run, {"n_1": {}}, earlier)).is_equal("")


# An ending is in one list at most: the later choice wins, and the other list loses it.
func test_a_stop_and_a_start_for_one_ending_keep_the_later() -> void:
	var started_then_stopped: Dictionary = JourneySequel.with_stop(
		JourneySequel.with_start(_linked(), "end_a", "A", "n_1"), "end_a", "A"
	)
	assert_array(JourneySequel.start_rows_of(started_then_stopped)).is_empty()
	assert_int(JourneySequel.endings_not_followed(started_then_stopped).size()).is_equal(1)
	assert_bool(JourneySequel.follows(started_then_stopped, _run_ending_on("end_a"))).is_false()

	var stopped_then_started: Dictionary = JourneySequel.with_start(
		started_then_stopped, "end_a", "A", "n_1"
	)
	assert_array(JourneySequel.endings_not_followed(stopped_then_started)).is_empty()
	assert_bool(JourneySequel.follows(stopped_then_started, _run_ending_on("end_a"))).is_true()
	# START (no row) takes it out of both.
	var back_to_start: Dictionary = JourneySequel.with_start(started_then_stopped, "end_a", "A", "")
	assert_array(JourneySequel.endings_not_followed(back_to_start)).is_empty()
	assert_array(JourneySequel.start_rows_of(back_to_start)).is_empty()
	# A hand-edited file naming one ending in both lists starts there, as a build before 3.8 would.
	var on_disk: Dictionary = {
		"ContinuesFrom":
		{
			"JourneyId": "j_part1",
			"StartsFrom": [_ending_row("end_a", "n_1")],
			"DoesNotFollow": [{"Ending": "end_a"}, {"Ending": "end_b"}, {"Ending": " "}, "junk"],
		}
	}
	var read_back: Dictionary = JourneySequel.parse_link(on_disk)
	assert_int(JourneySequel.endings_not_followed(read_back).size()).is_equal(1)
	assert_bool(JourneySequel.follows(read_back, _run_ending_on("end_a"))).is_true()
	assert_bool(JourneySequel.follows(read_back, _run_ending_on("end_b"))).is_false()


# Both keys are written only when set, so a sequel that follows every ending at START saves as before.
func test_which_endings_it_follows_is_written_only_when_set_and_read_back() -> void:
	var plain: Dictionary = {}
	JourneySequel.write_link(plain, JourneySequel.with_start(_linked(), "end_a", "A", "n_1"))
	assert_bool((plain["ContinuesFrom"] as Dictionary).has("DoesNotFollow")).is_false()
	assert_bool((plain["ContinuesFrom"] as Dictionary).has("OtherEndings")).is_false()
	# Every other ending back at START writes nothing either.
	var reset: Dictionary = {}
	JourneySequel.write_link(
		reset,
		JourneySequel.with_other_endings(JourneySequel.with_other_endings(_linked(), true), false)
	)
	assert_bool((reset["ContinuesFrom"] as Dictionary).has("OtherEndings")).is_false()

	var link: Dictionary = JourneySequel.with_other_endings(
		JourneySequel.with_stop(_linked(), "fork_1", "Choose", true), true
	)
	var on_disk: Dictionary = {}
	JourneySequel.write_link(on_disk, link)
	assert_array(on_disk["ContinuesFrom"]["DoesNotFollow"]).is_equal(
		[{"Ending": "fork_1", "EndingTitle": "Choose", "OpenChoice": true}]
	)
	assert_that(on_disk["ContinuesFrom"]["OtherEndings"]).is_equal({"Stop": true})
	var read_back: Dictionary = JourneySequel.parse_link(on_disk)
	assert_that(JourneySequel.endings_not_followed(read_back)).is_equal(
		[{"ending": "fork_1", "ending_title": "Choose", "open_choice": true}]
	)
	assert_that(JourneySequel.other_endings_of(read_back)).is_equal({"stop": true, "start": ""})

	var at_a_node: Dictionary = {}
	JourneySequel.write_link(at_a_node, JourneySequel.with_other_endings(_linked(), false, "n_5"))
	assert_that(at_a_node["ContinuesFrom"]["OtherEndings"]).is_equal({"Start": "n_5"})
	(
		assert_str(
			str(JourneySequel.other_endings_of(JourneySequel.parse_link(at_a_node))["start"])
		)
		. is_equal("n_5")
	)


# 3.8.7 a: the readers of the start rows see nothing of the endings a sequel doesn't follow.
func test_endings_it_does_not_follow_leave_the_start_rows_readers_alone() -> void:
	var graph: Dictionary = {
		"start": "a",
		"nodes":
		{
			"a": {"type": "round", "data": {}, "out": []},
			"side": {"type": "round", "data": {}, "out": [{"to": "e"}]},
			"e": {"type": "round", "data": {}, "out": []},
		},
	}
	var only_stops: Dictionary = JourneySequel.with_other_endings(
		JourneySequel.with_stop(_linked(), "end_bad", "Bad"), true
	)
	assert_array(JourneySequel.rows_without_their_start(only_stops, graph["nodes"])).is_empty()
	assert_bool(JourneySequel.begins_beyond_start(only_stops, graph)).is_false()
	assert_array(JourneySequel.continued_start_nodes(only_stops)).is_empty()
	var journey: Dictionary = graph.duplicate()
	journey["sequel_link"] = only_stops
	var ids: Array = []
	for ending: Dictionary in JourneySequel.endings_of(journey):
		ids.append(ending["id"])
	assert_array(ids).is_equal(["a"])
	# Every other ending at a node START doesn't lead to is a place a run begins, like a row's node.
	var other_at_side: Dictionary = JourneySequel.with_other_endings(_linked(), false, "side")
	assert_bool(JourneySequel.begins_beyond_start(other_at_side, graph)).is_true()
	journey["sequel_link"] = other_at_side
	ids = []
	for ending: Dictionary in JourneySequel.endings_of(journey):
		ids.append(ending["id"])
	assert_array(ids).is_equal(["a", "e"])


func test_a_sequel_that_follows_no_ending_is_told_apart() -> void:
	var none: Dictionary = JourneySequel.with_other_endings(_linked(), true)
	assert_bool(JourneySequel.follows_no_ending(none)).is_true()
	var one: Dictionary = JourneySequel.with_start(none, "end_a", "A", "n_1")
	assert_bool(JourneySequel.follows_no_ending(one)).is_false()
	assert_bool(JourneySequel.follows_no_ending(JourneySequel.no_link())).is_false()


# The MinVersion stamp: a sequel that leaves an ending out needs a build that knows it; one that doesn't,
# with nothing else new, stamps nothing.
func test_leaving_out_an_ending_stamps_the_min_version() -> void:
	var stops: bool = JourneySequel.leaves_out_endings(
		JourneySequel.with_stop(_linked(), "end_a", "A")
	)
	assert_str(JourneyData.content_min_version(false, false, false, false, false, stops)).is_equal(
		JourneyData.JOURNEY_MIN_APP_VERSION_SEQUEL_STOPS
	)
	var no_stops: bool = JourneySequel.leaves_out_endings(
		JourneySequel.with_start(_linked(), "end_a", "A", "n_1")
	)
	(
		assert_str(JourneyData.content_min_version(false, false, false, false, false, no_stops))
		. is_equal("")
	)


# 3.8.7 c: SequelStart.start_continued takes the finished run through run_to_continue_from, so a run that
# ended where the sequel doesn't continue starts an ordinary fresh run: nothing carried, from START.
func test_a_finished_run_the_sequel_does_not_follow_is_not_continued_from() -> void:
	var link: Dictionary = JourneySequel.with_stop(_everything_linked(), "end_bad", "Bad")
	var bad_run: Dictionary = _finished_run()
	bad_run["reached_node"] = "end_bad"
	assert_dict(JourneySequel.run_to_continue_from(link, bad_run)).is_empty()
	var good_run: Dictionary = _finished_run()
	good_run["reached_node"] = "end_good"
	assert_that(JourneySequel.run_to_continue_from(link, good_run)).is_equal(good_run)
	assert_dict(JourneySequel.run_to_continue_from(link, {})).is_empty()
