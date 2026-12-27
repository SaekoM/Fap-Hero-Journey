extends GdUnitTestSuite

# The one-walk use tallies behind the journey panel's library rows — "used N×" on each setting, counter
# and flag. They replaced a walk of the whole graph per row, so what matters is that each one says
# exactly what the per-name count said, row for row. Pure: graph dictionaries in, {name: count} out.

# ── Fixtures ─────────────────────────────────────────────────────────────────


func _node(type: String, data: Dictionary, out: Array = []) -> Dictionary:
	return {"type": type, "data": data, "out": out}


func _graph(nodes: Dictionary) -> Dictionary:
	return {"start": "", "nodes": nodes}


# ── Settings ─────────────────────────────────────────────────────────────────


func test_setting_counts_match_the_per_setting_count_for_every_setting() -> void:
	var nodes: Dictionary = {
		"a": _node("storyboard", {"setting": "tavern"}),
		"b":
		_node(
			"storyboard",
			{
				"setting": "forest",
				"lines": [{"setting": "tavern"}, {"setting": ""}, {"setting": "tavern"}, "junk"],
			}
		),
		"c": _node("shop", {"setting": "forest"}),
		"d": _node("round", {}),
	}
	var counts: Dictionary = JourneyData.setting_reference_counts(nodes)
	for id: String in ["tavern", "forest", "cave"]:
		assert_int(int(counts.get(id, 0))).is_equal(JourneyData.setting_reference_count(nodes, id))
	assert_int(int(counts["tavern"])).is_equal(3)
	assert_int(int(counts["forest"])).is_equal(2)


func test_a_blank_setting_is_never_counted() -> void:
	# Every node without a setting carries "" — counting those would make the blank id the most used.
	var nodes: Dictionary = {"a": _node("storyboard", {"setting": ""}), "b": _node("round", {})}
	assert_bool(JourneyData.setting_reference_counts(nodes).has("")).is_false()


# ── Counters ─────────────────────────────────────────────────────────────────


func test_every_place_a_counter_is_written_or_read_counts_once() -> void:
	var graph: Dictionary = _graph(
		{
			"r1": _node("round", {"set_counters": {"ammo": 2, "stress": 1}}),
			"f1":
			_node(
				"fork",
				{"cond_counter": "ammo"},
				[
					{"to": "r1", "set_counters": {"ammo": -1}, "cond_counter": "stress"},
					{"to": "r1", "set_counters": {"ammo": 0}},  # a zero change is no change
					"junk",
				]
			),
			"l1":
			_node(
				"loop_end",
				{"loop_conditions": [{"kind": "counter", "counter": "ammo"}, {"kind": "repeats"}]}
			),
		}
	)
	var counts: Dictionary = JourneyData.counter_use_counts(graph)
	# r1 sets it; f1 gates on it; f1's first choice spends it; l1 checks it.
	assert_int(int(counts["ammo"])).is_equal(4)
	# r1 sets it; f1's first choice gates on it.
	assert_int(int(counts["stress"])).is_equal(2)
	assert_bool(counts.has("")).is_false()


func test_a_counter_nothing_uses_has_no_entry() -> void:
	var graph: Dictionary = _graph({"r1": _node("round", {"set_counters": {"ammo": 1}})})
	assert_int(int(JourneyData.counter_use_counts(graph).get("stress", 0))).is_equal(0)


# ── Flags ────────────────────────────────────────────────────────────────────


func test_every_place_a_flag_is_set_cleared_or_checked_counts() -> void:
	var graph: Dictionary = _graph(
		{
			# A list counts once per list however often it repeats the name — it is cleaned first.
			"r1": _node("round", {"set_flags": ["met_her", "met_her"], "clear_flags": ["door"]}),
			"f1":
			_node(
				"fork",
				{},
				[
					{"to": "r1", "required_flag": "met_her", "set_flags": ["door"]},
					{"to": "r1", "required_flag": "", "clear_flags": ["met_her"]},
				]
			),
			"l1": _node("loop_end", {"loop_conditions": [{"kind": "flag", "flag": "door"}]}),
		}
	)
	var counts: Dictionary = JourneyData.flag_use_counts(graph)
	# r1 sets it; f1's first choice requires it; f1's second choice clears it.
	assert_int(int(counts["met_her"])).is_equal(3)
	# r1 clears it; f1's first choice sets it; l1 checks it.
	assert_int(int(counts["door"])).is_equal(3)
	assert_bool(counts.has("")).is_false()


func test_flag_counts_name_the_same_flags_the_pickers_list() -> void:
	# The rows and the pickers read the same places, so a flag one of them knows the other does too.
	var graph: Dictionary = _graph(
		{
			"r1": _node("round", {"set_flags": ["a"], "clear_flags": ["b"]}),
			"f1": _node("fork", {}, [{"to": "r1", "required_flag": "c", "set_flags": ["d"]}]),
		}
	)
	var counted: Array = JourneyData.flag_use_counts(graph).keys()
	counted.sort()
	assert_array(counted).is_equal(JourneyData.flag_names_in_graph(graph))
