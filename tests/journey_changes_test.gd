extends GdUnitTestSuite

# JourneyChanges: what differs between the journey as saved and the work on screen.


func _round(round_name: String, out: Array = [], pos: Vector2 = Vector2.ZERO) -> Dictionary:
	return {
		"type": "round",
		"pos": pos,
		"data":
		{
			"name": round_name,
			"video_path": "C:/v/%s.mp4" % round_name,
			"funscript_path": "C:/s/a.funscript"
		},
		"out": out,
	}


func _state(nodes: Dictionary, fields: Dictionary = {}, start: String = "a") -> Dictionary:
	return {
		"graph": {"start": start, "nodes": nodes, "comments": [], "groups": [], "finish_node": ""},
		"fields": fields,
		"cover": "",
		"map_backdrops": [],
	}


func _two_rounds() -> Dictionary:
	return {"a": _round("Intro", [{"to": "b"}]), "b": _round("Finale")}


func _ids(rows: Array) -> Array:
	var ids: Array = []
	for row: Dictionary in rows:
		ids.append(str(row["id"]))
	return ids


func _groups(changes: Dictionary) -> Array:
	var groups: Array = []
	for row: Dictionary in changes["journey"]:
		groups.append(str(row["group"]))
	return groups


func test_the_same_work_has_no_changes() -> void:
	var changes: Dictionary = JourneyChanges.between(_state(_two_rounds()), _state(_two_rounds()))
	assert_bool(JourneyChanges.is_none(changes)).is_true()
	assert_int(int(changes["count"])).is_equal(0)


# ── Nodes ────────────────────────────────────────────────────────────────────


func test_nodes_added_and_removed_are_listed_by_what_they_are_called() -> void:
	var now_nodes: Dictionary = _two_rounds()
	now_nodes.erase("b")
	now_nodes["c"] = _round("Bonus")
	(now_nodes["a"] as Dictionary)["out"] = [{"to": "c"}]
	var changes: Dictionary = JourneyChanges.between(_state(_two_rounds()), _state(now_nodes))
	assert_array(_ids(changes["added"])).is_equal(["c"])
	assert_array(_ids(changes["removed"])).is_equal(["b"])
	assert_str(str(changes["added"][0]["label"])).contains("Bonus")
	# A removed node is called what it was called when saved.
	assert_str(str(changes["removed"][0]["label"])).contains("Finale")
	# The round that led to the removed one now leads elsewhere.
	assert_array(_ids(changes["changed"])).is_equal(["a"])
	assert_array(changes["changed"][0]["what"]).is_equal(["connections"])
	assert_int(int(changes["count"])).is_equal(3)


func test_a_changed_node_says_what_changed_each_word_once() -> void:
	var now_nodes: Dictionary = _two_rounds()
	var data: Dictionary = (now_nodes["a"] as Dictionary)["data"]
	data["name"] = "Opening"
	data["video_path"] = "C:/v/new.mp4"
	data["funscript_path"] = "C:/s/new.funscript"
	data["action_count"] = 400  # follows the script: no second "script"
	var changes: Dictionary = JourneyChanges.between(_state(_two_rounds()), _state(now_nodes))
	assert_array(_ids(changes["changed"])).is_equal(["a"])
	assert_array(changes["changed"][0]["what"]).is_equal(["name", "video", "script"])
	assert_str(str(changes["changed"][0]["label"])).contains("Opening")


# A key nobody gave a word to still shows, so a key added to nodes later is never left out.
func test_a_key_with_no_word_of_its_own_is_still_a_change() -> void:
	var now_nodes: Dictionary = _two_rounds()
	(now_nodes["a"] as Dictionary)["data"]["a_key_from_the_future"] = true
	var changes: Dictionary = JourneyChanges.between(_state(_two_rounds()), _state(now_nodes))
	assert_array(changes["changed"][0]["what"]).is_equal([JourneyChanges.WORD_FOR_THE_REST])
	# And one only the builder keeps for itself.
	var internal_only: Dictionary = _two_rounds()
	(internal_only["a"] as Dictionary)["data"]["order"] = 7
	var internal: Dictionary = JourneyChanges.between(_state(_two_rounds()), _state(internal_only))
	assert_array(internal["changed"][0]["what"]).is_equal([JourneyChanges.WORD_FOR_THE_REST])


func test_a_forks_edges_are_its_choices_and_a_nodes_own_keys_have_words() -> void:
	var fork: Dictionary = {"type": "fork", "data": {"title": "Which"}, "out": [{"to": "a"}]}
	var fork_now: Dictionary = fork.duplicate(true)
	(fork_now["out"] as Array).append({"to": "b", "name": "Other"})
	assert_array(JourneyChanges.what_changed(fork, fork_now)).is_equal(["choices"])
	var linked: Dictionary = _round("Intro")
	linked["aftercare"] = "cool_down"
	assert_array(JourneyChanges.what_changed(_round("Intro"), linked)).is_equal(["aftercare"])
	var retyped: Dictionary = _round("Intro")
	retyped["type"] = "storyboard"
	assert_array(JourneyChanges.what_changed(_round("Intro"), retyped)).is_equal(["type"])


# Where a node sits is not a change to the node: moved nodes are counted on one line.
func test_a_node_that_only_moved_is_counted_not_listed() -> void:
	var now_nodes: Dictionary = _two_rounds()
	(now_nodes["a"] as Dictionary)["pos"] = Vector2(300, 40)
	(now_nodes["b"] as Dictionary)["pos"] = Vector2(600, 40)
	var changes: Dictionary = JourneyChanges.between(_state(_two_rounds()), _state(now_nodes))
	assert_array(changes["changed"]).is_empty()
	assert_int(int(changes["moved"])).is_equal(2)
	assert_int(int(changes["count"])).is_equal(1)
	# A node that moved and changed is a changed node, not a moved one.
	(now_nodes["a"] as Dictionary)["data"]["name"] = "Opening"
	var both: Dictionary = JourneyChanges.between(_state(_two_rounds()), _state(now_nodes))
	assert_int(int(both["moved"])).is_equal(1)
	assert_array(_ids(both["changed"])).is_equal(["a"])


func test_everything_in_a_journey_never_saved_is_new() -> void:
	var never_saved: Dictionary = _state({}, {}, "")
	var changes: Dictionary = JourneyChanges.between(never_saved, _state(_two_rounds()))
	assert_array(_ids(changes["added"])).is_equal(["a", "b"])
	# Its start is not a start that moved.
	assert_array(_groups(changes)).is_empty()


# ── Beside the nodes ─────────────────────────────────────────────────────────


func test_the_start_the_default_aftercare_and_the_notes_each_have_a_row() -> void:
	var now: Dictionary = _state(_two_rounds(), {}, "b")
	(now["graph"] as Dictionary)["finish_node"] = "a"
	(now["graph"] as Dictionary)["comments"] = [{"text": "Remember the cut"}]
	var changes: Dictionary = JourneyChanges.between(_state(_two_rounds()), now)
	assert_array(_groups(changes)).is_equal(["START", "Default aftercare", "Notes and frames"])
	assert_str(str(changes["journey"][0]["detail"])).contains("Finale")
	assert_str(str(changes["journey"][1]["detail"])).contains("Intro")
	# Taking the default aftercare away says so.
	var cleared: Dictionary = JourneyChanges.between(now, _state(_two_rounds(), {}, "b"))
	assert_str(str(cleared["journey"][0]["detail"])).is_equal("Now none")


func test_the_cover_and_the_map_backdrops_each_have_a_row() -> void:
	var now: Dictionary = _state(_two_rounds())
	now["cover"] = "C:/art/cover.png"
	now["map_backdrops"] = [{"path": "C:/art/map.png"}]
	var changes: Dictionary = JourneyChanges.between(_state(_two_rounds()), now)
	assert_array(_groups(changes)).is_equal(["Cover", "Map backdrops"])
	assert_int(int(changes["count"])).is_equal(2)


func test_fields_are_listed_one_row_a_group() -> void:
	var saved_fields: Dictionary = {
		"_journey_name": "Night Shift",
		"_journey_desc": "",
		"_journey_map_fog": false,
		"_journey_mystery_preview": false,
		"_journey_id": "",
	}
	var now_fields: Dictionary = {
		"_journey_name": "Day Shift",
		"_journey_desc": "Rewritten.",
		"_journey_map_fog": true,
		"_journey_mystery_preview": true,
		"_journey_id": "j_given_at_save",
	}
	var changes: Dictionary = JourneyChanges.between(
		_state(_two_rounds(), saved_fields), _state(_two_rounds(), now_fields)
	)
	# Two fields of one group are one row, and the id a save gives is not the author's change.
	assert_array(_groups(changes)).is_equal(["Name and description", "Options"])


# A field added to the builder later, which no group names, still gets a row.
func test_a_field_in_no_group_is_listed_under_its_own_name() -> void:
	var changes: Dictionary = JourneyChanges.between(
		_state(_two_rounds(), {"_journey_brand_new_thing": 1}),
		_state(_two_rounds(), {"_journey_brand_new_thing": 2})
	)
	assert_array(_groups(changes)).is_equal(["Brand New Thing"])


func test_a_list_of_named_things_says_which_were_added_changed_and_removed() -> void:
	var saved_fields: Dictionary = {
		"_journey_items":
		[
			{"id": "itm_1", "name": "Key"},
			{"id": "itm_2", "name": "Map"},
			{"id": "itm_3", "name": "Rope"}
		]
	}
	var now_fields: Dictionary = {
		"_journey_items":
		[
			{"id": "itm_1", "name": "Key"},
			{"id": "itm_2", "name": "Old Map"},
			{"id": "itm_4", "name": "Lamp"}
		]
	}
	var changes: Dictionary = JourneyChanges.between(
		_state(_two_rounds(), saved_fields), _state(_two_rounds(), now_fields)
	)
	assert_array(_groups(changes)).is_equal(["Items"])
	assert_str(str(changes["journey"][0]["detail"])).is_equal(
		"Added: Lamp. Changed: Old Map. Removed: Rope."
	)
	# Counters and flags are told apart by name.
	var counters: Dictionary = JourneyChanges.between(
		_state(_two_rounds(), {"_journey_counters": [{"name": "ammo", "start": 3}]}),
		_state(_two_rounds(), {"_journey_counters": [{"name": "ammo", "start": 5}]})
	)
	assert_str(str(counters["journey"][0]["detail"])).is_equal("Changed: ammo.")


func test_a_list_put_in_another_order_says_so() -> void:
	var one: Dictionary = {"id": "itm_1", "name": "Key"}
	var two: Dictionary = {"id": "itm_2", "name": "Map"}
	var changes: Dictionary = JourneyChanges.between(
		_state(_two_rounds(), {"_journey_items": [one, two]}),
		_state(_two_rounds(), {"_journey_items": [two, one]})
	)
	assert_str(str(changes["journey"][0]["detail"])).is_equal("Order changed.")


func test_a_trim_and_a_pools_own_card_are_called_what_they_are() -> void:
	var trimmed: Dictionary = _round("Intro")
	(trimmed["data"] as Dictionary)["segments"] = [{"in_ms": 0, "out_ms": 9000}]
	assert_array(JourneyChanges.what_changed(_round("Intro"), trimmed)).is_equal(["trim"])
	var pool: Dictionary = _round("Intro")
	(pool["data"] as Dictionary)["show_encounter"] = true
	assert_array(JourneyChanges.what_changed(_round("Intro"), pool)).is_equal(["pool"])


# Picking a video gives an older round its empty map of e-stim scripts: that is not the author's change.
func test_an_empty_default_the_builder_filled_in_has_no_word() -> void:
	var with_video: Dictionary = _round("Intro")
	(with_video["data"] as Dictionary)["video_path"] = "C:/v/new.mp4"
	(with_video["data"] as Dictionary)["estim_scripts"] = {}
	assert_array(JourneyChanges.what_changed(_round("Intro"), with_video)).is_equal(["video"])
	# One with something in it is a change.
	(with_video["data"] as Dictionary)["estim_scripts"] = {"a": "C:/s/a.estim"}
	assert_array(JourneyChanges.what_changed(_round("Intro"), with_video)).is_equal(
		["video", "e-stim scripts"]
	)
	# And an empty default alone still counts as a change, since the builder calls the work unsaved.
	var only_default: Dictionary = _round("Intro")
	(only_default["data"] as Dictionary)["estim_scripts"] = {}
	assert_array(JourneyChanges.what_changed(_round("Intro"), only_default)).is_equal(
		[JourneyChanges.WORD_FOR_THE_REST]
	)


# A damaged file can hold nodes and name no start: giving it one is a change that must be listed.
func test_a_start_given_to_a_journey_saved_without_one_has_a_row() -> void:
	var changes: Dictionary = JourneyChanges.between(
		_state(_two_rounds(), {}, ""), _state(_two_rounds(), {}, "a")
	)
	assert_array(_groups(changes)).is_equal(["START"])
	assert_int(int(changes["count"])).is_equal(1)
