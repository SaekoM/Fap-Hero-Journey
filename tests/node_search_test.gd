extends GdUnitTestSuite

# NodeSearch: what the builder's 🔍 FIND (Ctrl+F) lists and finds, and CatalogPicker.matching_snippet, the
# line it shows when a search matched a word the entry doesn't show. Pure: a graph model in, lists out.


func _graph() -> Dictionary:
	return {
		"nodes":
		{
			"r1":
			{
				"type": "round",
				"data":
				{
					"name": "Nemesis",
					"round_type": "boss",
					"video_path": "C:/Videos/clips/nemesis_chase.mp4",
					"funscript_path": "C:/Videos/clips/nemesis_chase.funscript",
					"set_flags": ["met_nemesis"],
					"timeline":
					{
						"events":
						[
							{
								"id": "e1",
								"track": "attack",
								"scripts": {"main": "C:/x/bite.funscript"}
							}
						]
					},
				},
				"out": [{"to": "f1"}],
			},
			"f1":
			{
				"type": "fork",
				"data": {"title": "Which way?", "mode": "player"},
				"out":
				[{"to": "s1", "name": "Take the subway"}, {"to": "r2", "name": "Climb the roof"}],
			},
			"s1":
			{
				"type": "storyboard",
				"data":
				{
					"name": "",
					"lines":
					[{"speaker": "Carlos", "text": "The train is still running.", "anim": "fade"}],
				},
				"out": [],
			},
			"r2": {"type": "round", "data": {"name": ""}, "out": []},
			"l1": {"type": "loop_start", "data": {}, "out": [{"to": "l2"}]},
			"l2": {"type": "loop_end", "data": {}, "out": []},
		},
		"comments": [{"pos": Vector2.ZERO, "text": "Fix the timing here\nbefore release"}],
		"groups": [{"rect": Rect2(), "label": "Act 2"}, {"rect": Rect2(), "label": ""}],
	}


func _entries_under(groups: Array, title: String) -> Array:
	for group: Dictionary in groups:
		if group["title"] == title:
			return group["entries"]
	return []


func _entry(groups: Array, id: String) -> Dictionary:
	for group: Dictionary in groups:
		for entry: Dictionary in group["entries"]:
			if entry["id"] == id:
				return entry
	return {}


func test_nodes_are_listed_under_their_kind_numbered_as_the_canvas_numbers_them() -> void:
	var groups: Array = NodeSearch.groups_of(_graph(), [])
	var rounds: Array = _entries_under(groups, "Rounds")
	assert_int(rounds.size()).is_equal(2)
	assert_str(rounds[0]["label"]).is_equal("Round 1 — Nemesis")
	assert_str(rounds[1]["label"]).is_equal("Round 2")  # no name: the number alone
	assert_str(_entry(groups, "node:f1")["label"]).is_equal("Fork 1 — Which way?")


func test_both_loop_markers_list_under_one_heading() -> void:
	var loops: Array = _entries_under(NodeSearch.groups_of(_graph(), []), "Loops")
	assert_int(loops.size()).is_equal(2)


func test_the_kinds_come_in_a_fixed_order_with_notes_and_groups_last() -> void:
	var titles: Array = []
	for group: Dictionary in NodeSearch.groups_of(_graph(), []):
		titles.append(group["title"])
	assert_int(titles.find("Rounds")).is_less(titles.find("Forks"))
	assert_str(titles[-2]).is_equal("Notes")
	assert_str(titles[-1]).is_equal("Groups")


func test_a_fork_is_found_by_its_choice_names() -> void:
	var words: Array = _entry(NodeSearch.groups_of(_graph(), []), "node:f1")["also_matches"]
	assert_array(words).contains(["Take the subway", "Climb the roof"])


func test_a_storyboard_is_found_by_its_lines_and_speakers_but_not_their_settings() -> void:
	var words: Array = _entry(NodeSearch.groups_of(_graph(), []), "node:s1")["also_matches"]
	assert_array(words).contains(["The train is still running.", "Carlos"])
	assert_array(words).not_contains(["fade"])


func test_media_is_found_by_file_name_without_its_folders() -> void:
	var words: Array = _entry(NodeSearch.groups_of(_graph(), []), "node:r1")["also_matches"]
	assert_array(words).contains(["nemesis_chase.mp4", "nemesis_chase.funscript"])
	for word: Variant in words:
		assert_bool(str(word).contains("/")).is_false()


func test_a_file_kept_a_level_down_is_found_too() -> void:
	var words: Array = _entry(NodeSearch.groups_of(_graph(), []), "node:r1")["also_matches"]
	assert_array(words).contains(["bite.funscript"])


func test_flags_are_found_and_ids_and_settings_words_are_not() -> void:
	var words: Array = _entry(NodeSearch.groups_of(_graph(), []), "node:r1")["also_matches"]
	assert_array(words).contains(["met_nemesis"])
	assert_array(words).not_contains(["e1", "attack", "boss", "f1"])


func test_notes_list_by_their_first_line_and_are_found_by_all_of_it() -> void:
	var note: Dictionary = _entry(NodeSearch.groups_of(_graph(), []), "note:0")
	assert_str(note["label"]).is_equal("Note — Fix the timing here")
	assert_array(note["also_matches"]).contains(["Fix the timing here before release"])


func test_groups_list_by_their_name() -> void:
	var groups: Array = NodeSearch.groups_of(_graph(), [])
	assert_str(_entry(groups, "group:0")["label"]).is_equal("Group — Act 2")
	assert_str(_entry(groups, "group:1")["label"]).is_equal("Group (unnamed)")


func test_a_picked_id_says_what_to_go_to() -> void:
	assert_dict(NodeSearch.target_of("node:r1")).is_equal({"kind": "node", "key": "r1"})
	assert_dict(NodeSearch.target_of("note:3")).is_equal({"kind": "note", "key": 3})
	assert_dict(NodeSearch.target_of("group:0")).is_equal({"kind": "group", "key": 0})
	assert_dict(NodeSearch.target_of("something else")).is_empty()


func test_an_empty_canvas_lists_nothing() -> void:
	for group: Dictionary in NodeSearch.groups_of({}, []):
		assert_array(group["entries"]).is_empty()


func test_the_snippet_is_the_whole_word_when_it_is_short() -> void:
	assert_str(CatalogPicker.matching_snippet(["Climb the roof"], "roof")).is_equal(
		"Climb the roof"
	)


func test_the_snippet_of_a_long_line_is_cut_around_the_match() -> void:
	var line: String = "Jill runs past the burning tram, the street behind her full of the dead, and finds the roof door open at last."
	var snippet: String = CatalogPicker.matching_snippet([line], "roof door")
	assert_str(snippet).contains("roof door")
	assert_str(snippet).starts_with("…")
	assert_int(snippet.length()).is_less_equal(CatalogPicker.SNIPPET_LENGTH + 2)


func test_no_snippet_without_a_match_or_a_search() -> void:
	assert_str(CatalogPicker.matching_snippet(["Climb the roof"], "subway")).is_empty()
	assert_str(CatalogPicker.matching_snippet(["Climb the roof"], "")).is_empty()
