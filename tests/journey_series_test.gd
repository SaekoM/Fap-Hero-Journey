extends GdUnitTestSuite

# JourneySeries: which journeys share a catalogue card, and the order of the parts in its carousel.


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


# Two sequels of one part: depth first, each part's sequels by title.
func test_a_branching_series_goes_depth_first_with_siblings_by_title() -> void:
	var journeys: Array = [
		_journey("p1", "Part One"),
		_journey("b2", "Bravo Two", "p1"),
		_journey("a2", "Alpha Two", "p1"),
		_journey("a3", "Alpha Three", "a2"),
	]
	var series: Array = JourneySeries.series_of(journeys)
	assert_array(series).has_size(1)
	assert_array(_titles(series[0])).is_equal(["Part One", "Alpha Two", "Alpha Three", "Bravo Two"])
	assert_array(series[0]["depths"]).is_equal([0, 1, 2, 1])


# A sequel whose earlier journey is not installed heads a series of its own.
func test_a_sequel_without_its_earlier_journey_is_a_root() -> void:
	var journeys: Array = [_journey("p2", "Part Two", "p1"), _journey("p3", "Part Three", "p2")]
	var series: Array = JourneySeries.series_of(journeys)
	assert_array(series).has_size(1)
	assert_array(_titles(series[0])).is_equal(["Part Two", "Part Three"])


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
