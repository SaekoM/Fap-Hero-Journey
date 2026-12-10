extends GdUnitTestSuite

# The parts of a series a continued run went through, for its end screen (RunParts).


func _link(earlier_id: String) -> Dictionary:
	var link: Dictionary = JourneySequel.no_link()
	link["id"] = earlier_id
	return link


func test_a_journey_that_continues_nothing_is_part_one() -> void:
	assert_int(RunParts.part_number(JourneySequel.no_link(), {})).is_equal(1)


func test_a_part_is_numbered_by_the_links_behind_it() -> void:
	var links: Dictionary = {"one": JourneySequel.no_link(), "two": _link("one")}
	assert_int(RunParts.part_number(_link("one"), links)).is_equal(2)
	assert_int(RunParts.part_number(_link("two"), links)).is_equal(3)


# As the catalogue counts it: a sequel of a journey that is not installed is still a Part 2.
func test_a_missing_earlier_part_still_counts() -> void:
	assert_int(RunParts.part_number(_link("gone"), {})).is_equal(2)


func test_a_loop_of_links_ends() -> void:
	var links: Dictionary = {"a": _link("b"), "b": _link("a")}
	assert_int(RunParts.part_number(_link("a"), links)).is_less(5)


func test_the_next_part_follows_the_last_one() -> void:
	assert_int(RunParts.next_part_number([])).is_equal(1)
	assert_int(RunParts.next_part_number([{"part": 2}])).is_equal(3)


func test_the_totals_add_up_every_part() -> void:
	var parts: Array = [
		{
			"play_log":
			[
				{"type": "round", "length_ms": 1000},
				{"type": "minigame"},
				{"type": "round", "length_ms": 2000, "skipped": true},
			],
			"rounds": [{"actions": 40}],
		},
		{"play_log": [{"type": "round", "length_ms": 500}], "rounds": [{"actions": 2}]},
	]
	assert_dict(RunParts.totals(parts)).is_equal({"rounds": 3, "actions": 42, "length_ms": 3500})
	assert_dict(RunParts.totals([])).is_equal({"rounds": 0, "actions": 0, "length_ms": 0})


# A record read back from a file: numbers are whole again, and what is not a record is dropped.
func test_records_from_a_file_are_made_safe() -> void:
	var record: Dictionary = RunParts.record(
		1,
		{"title": "First", "folder": "C:/j/first", "folder_name": "first"},
		[{"type": "round", "name": "A", "length_ms": 1000, "restarts": 1}],
		[{"score": 326, "actions": 143}],
		["A"],
		["n1", "n2"]
	)
	var from_file: Variant = JSON.parse_string(JSON.stringify([record, "junk", 7]))
	var parts: Array = RunParts.as_parts(from_file)
	assert_int(parts.size()).is_equal(1)
	var part: Dictionary = parts[0]
	assert_str(part["title"]).is_equal("First")
	assert_int(typeof(part["part"])).is_equal(TYPE_INT)
	assert_int(typeof((part["rounds"][0] as Dictionary)["score"])).is_equal(TYPE_INT)
	assert_str(str((part["rounds"][0] as Dictionary)["score"])).is_equal("326")
	assert_int(typeof((part["play_log"][0] as Dictionary)["restarts"])).is_equal(TYPE_INT)
	assert_array(part["route_trail"]).is_equal(["n1", "n2"])
	assert_array(RunParts.as_parts(null)).is_empty()
	assert_array(RunParts.as_parts("nothing")).is_empty()
