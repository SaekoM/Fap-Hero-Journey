extends GdUnitTestSuite

# JourneySeries: which journeys share a catalogue card, the order of the parts in its tabs, and what each
# tab says about where the player is.


func _journey(id: String, title: String, continues: String = "") -> Dictionary:
	var link: Dictionary = JourneySequel.no_link()
	if continues != "":
		link = {"id": continues, "name": "", "carry_over": [], "straight_on": false}
	return {"journey_id": id, "title": title, "sequel_link": link}


func _titles(series: Dictionary) -> Array:
	var titles: Array = []
	for part: Dictionary in series["parts"]:
		titles.append(str(part["title"]))
	return titles


func test_journeys_with_no_sequels_are_a_series_each() -> void:
	var series: Array = JourneySeries.series_of([_journey("a", "Alpha"), _journey("b", "Bravo")])
	assert_array(series).has_size(2)
	assert_array(_titles(series[0])).is_equal(["Alpha"])
	assert_array(series[0]["depths"]).is_equal([0])


func test_a_chain_is_one_series_in_order() -> void:
	var journeys: Array = [
		_journey("p3", "Part Three", "p2"),
		_journey("p1", "Part One"),
		_journey("p2", "Part Two", "p1"),
	]
	var series: Array = JourneySeries.series_of(journeys)
	assert_array(series).has_size(1)
	assert_array(_titles(series[0])).is_equal(["Part One", "Part Two", "Part Three"])
	assert_array(series[0]["depths"]).is_equal([0, 1, 2])
	assert_str(str((series[0]["root"] as Dictionary)["title"])).is_equal("Part One")


# Two sequels of one part sit side by side: by part number, each part's sequels by title.
func test_a_branching_series_goes_by_part_number_with_siblings_by_title() -> void:
	var journeys: Array = [
		_journey("p1", "Part One"),
		_journey("b2", "Bravo Two", "p1"),
		_journey("a2", "Alpha Two", "p1"),
		_journey("a3", "Alpha Three", "a2"),
	]
	var series: Array = JourneySeries.series_of(journeys)
	assert_array(series).has_size(1)
	assert_array(_titles(series[0])).is_equal(["Part One", "Alpha Two", "Bravo Two", "Alpha Three"])
	assert_array(series[0]["depths"]).is_equal([0, 1, 1, 2])


# A sequel whose earlier journey is not installed heads a series of its own.
func test_a_sequel_without_its_earlier_journey_is_a_root() -> void:
	var journeys: Array = [_journey("p2", "Part Two", "p1"), _journey("p3", "Part Three", "p2")]
	var series: Array = JourneySeries.series_of(journeys)
	assert_array(series).has_size(1)
	assert_array(_titles(series[0])).is_equal(["Part Two", "Part Three"])
	# It is at least a Part 2, so the series counts from there.
	assert_array(series[0]["depths"]).is_equal([1, 2])


# Only a hand-edited file can link journeys in a loop: each is then shown on its own.
func test_journeys_in_a_loop_each_get_a_card() -> void:
	var journeys: Array = [_journey("a", "Alpha", "b"), _journey("b", "Bravo", "a")]
	var series: Array = JourneySeries.series_of(journeys)
	assert_array(series).has_size(2)
	for one: Dictionary in series:
		assert_array(one["parts"]).has_size(1)
	# A journey that names itself is simply a root.
	var itself: Array = JourneySeries.series_of([_journey("a", "Alpha", "a")])
	assert_array(itself).has_size(1)


func test_every_journey_is_in_exactly_one_series() -> void:
	var journeys: Array = [
		_journey("p1", "Part One"),
		_journey("p2", "Part Two", "p1"),
		_journey("x", "Loose"),
		_journey("", "No Id"),
	]
	var count: int = 0
	for one: Dictionary in JourneySeries.series_of(journeys):
		count += (one["parts"] as Array).size()
	assert_int(count).is_equal(journeys.size())


func test_a_part_is_found_by_index_and_labelled_by_depth() -> void:
	var p1: Dictionary = _journey("p1", "Part One")
	var p2: Dictionary = _journey("p2", "Part Two", "p1")
	var series: Dictionary = JourneySeries.series_of([p1, p2])[0]
	assert_int(JourneySeries.index_of(series, p2)).is_equal(1)
	assert_int(JourneySeries.index_of(series, _journey("p2", "Part Two", "p1"))).is_equal(-1)
	assert_str(JourneySeries.part_label(1)).is_equal("Part 2")


# ── Where the player is in a series (the tabs' marks) ────────────────────────


# Finished: a finished run of the part is kept. Ready: not finished, but the part before it is.
func test_parts_are_marked_finished_or_ready_to_continue_into() -> void:
	var parts: Array = [
		_journey("p1", "One"),
		_journey("p2a", "Two A", "p1"),
		_journey("p2b", "Two B", "p1"),
		_journey("p3", "Three", "p2a"),
	]
	assert_array(JourneySeries.part_marks(parts, {})).is_equal(["", "", "", ""])
	# Part 1 finished: both of its sequels can be continued into; Part 3 can't yet.
	assert_array(JourneySeries.part_marks(parts, {"p1": {}})).is_equal(
		[JourneySeries.MARK_FINISHED, JourneySeries.MARK_READY, JourneySeries.MARK_READY, ""]
	)
	# A finished part says so even though it could be continued into again.
	(
		assert_array(JourneySeries.part_marks(parts, {"p1": {}, "p2a": {}}))
		. is_equal(
			[
				JourneySeries.MARK_FINISHED,
				JourneySeries.MARK_FINISHED,
				JourneySeries.MARK_READY,
				JourneySeries.MARK_READY,
			]
		)
	)


# A journey with no id can't have a finished run, and anything that isn't a journey has no mark.
func test_a_part_with_no_id_has_no_mark() -> void:
	var marks: Array = JourneySeries.part_marks([_journey("", "No id"), "junk"], {"": {}})
	assert_array(marks).is_equal(["", ""])


# The ▶ mark makes the check ▶ CONTINUE FROM makes (SERIES_DESIGN.md 3.8.4): a part that doesn't continue
# from the ending the earlier part's finished run reached is not ready, whatever its sibling does.
func test_a_part_that_does_not_follow_the_ending_reached_is_not_ready() -> void:
	var follows_good: Dictionary = _journey("p2a", "Two A", "p1")
	follows_good["sequel_link"] = JourneySequel.with_stop(
		follows_good["sequel_link"], "bad_end", "Bad End"
	)
	var follows_bad_only: Dictionary = _journey("p2b", "Two B", "p1")
	follows_bad_only["sequel_link"] = JourneySequel.with_other_endings(
		JourneySequel.with_start(follows_bad_only["sequel_link"], "bad_end", "Bad End", "n_1"), true
	)
	var parts: Array = [_journey("p1", "One"), follows_good, follows_bad_only]
	assert_array(JourneySeries.part_marks(parts, {"p1": {"reached_node": "bad_end"}})).is_equal(
		[JourneySeries.MARK_FINISHED, "", JourneySeries.MARK_READY]
	)
	assert_array(JourneySeries.part_marks(parts, {"p1": {"reached_node": "good_end"}})).is_equal(
		[JourneySeries.MARK_FINISHED, JourneySeries.MARK_READY, ""]
	)


func test_a_tab_names_the_part_and_shows_its_mark() -> void:
	assert_str(JourneySeries.tab_label(1, "Two A", "")).is_equal("Part 2 · Two A")
	assert_str(JourneySeries.tab_label(0, "One", JourneySeries.MARK_FINISHED)).is_equal(
		"Part 1 · One  ✓"
	)
	assert_str(JourneySeries.tab_label(1, "Two A", JourneySeries.MARK_READY)).is_equal(
		"Part 2 · Two A  ▶"
	)
	assert_str(JourneySeries.tab_tooltip("One", "", "")).is_equal("One")
	assert_str(JourneySeries.tab_tooltip("Two A", "", "One")).is_equal("Two A\nContinues One")
	assert_str(JourneySeries.tab_tooltip("Two A", JourneySeries.MARK_READY, "One")).is_equal(
		"Two A\nYou can continue into it from One"
	)
	assert_str(JourneySeries.tab_tooltip("One", JourneySeries.MARK_FINISHED, "")).is_equal(
		"One\nFinished"
	)


# ── What a series' card shows ────────────────────────────────────────────────


func _sized(journey: Dictionary, rounds: int, length_ms: int, actions: int) -> Dictionary:
	journey["total_rounds"] = rounds
	journey["total_length_ms"] = length_ms
	journey["total_actions"] = actions
	return journey


# The card adds up the longest way through the parts, not every part: of two Part 2s only the longer counts.
func test_a_series_totals_its_longest_route() -> void:
	var journeys: Array = [
		_sized(_journey("p1", "One"), 1, 1000, 10),
		_sized(_journey("p2a", "Two A", "p1"), 2, 5000, 20),
		_sized(_journey("p2b", "Two B", "p1"), 5, 3000, 90),
		_sized(_journey("p3", "Three", "p2a"), 1, 500, 5),
	]
	var route: Dictionary = JourneySeries.series_of(journeys)[0]["longest_route"]
	assert_int(int(route["rounds"])).is_equal(4)
	assert_int(int(route["length_ms"])).is_equal(6500)
	assert_int(int(route["actions"])).is_equal(35)


func test_a_journey_on_its_own_totals_itself() -> void:
	var alone: Array = [_sized(_journey("a", "Alone"), 3, 2000, 40)]
	var route: Dictionary = JourneySeries.series_of(alone)[0]["longest_route"]
	assert_int(int(route["rounds"])).is_equal(3)
	assert_int(int(route["length_ms"])).is_equal(2000)
	# Journeys in a loop are each on their own.
	var looped: Array = [
		_sized(_journey("x", "X", "y"), 1, 100, 1), _sized(_journey("y", "Y", "x"), 2, 200, 2)
	]
	for series: Dictionary in JourneySeries.series_of(looped):
		assert_int((series["parts"] as Array).size()).is_equal(1)
		assert_bool(int(series["longest_route"]["rounds"]) <= 2).is_true()


# ── A card whose first part is not the one that matched ─────────────────────


func test_a_card_says_which_part_matched_when_it_is_not_the_first() -> void:
	var series: Dictionary = (
		JourneySeries.series_of([_journey("p1", "One"), _journey("p2", "Two", "p1")])[0]
	)
	assert_str(JourneySeries.match_note(series, 0)).is_equal("")
	assert_str(JourneySeries.match_note(series, 1)).contains(JourneySeries.part_label(1).to_upper())
	assert_str(JourneySeries.match_note(series, 9)).is_equal("")
