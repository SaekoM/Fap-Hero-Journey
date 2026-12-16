extends GdUnitTestSuite

# A fork choice only for players who have the sequel (SERIES_DESIGN.md section 3.9): which choices may be
# ticked, the check made as a run starts, hidden and locked choices on the fork screen and the map, the timer,
# the save's refusals and the path keys on disk.

const ForkScene = preload("res://scenes/fork_screen/ForkScreen.tscn")
const EARLIER_ID: String = "j_part1"
const JOURNEYS_DIR: String = "user://sequel_choice_test_journeys"

const STAY: int = 0  # leads on into the journey
const LEAVE: int = 1  # connected to nothing: its ending is the fork
const FOLLOW: int = 2  # leads straight to a hand-off card


# Part 1: a fork whose first choice leads on to a bad end, whose second is connected to nothing, and whose
# third leads to a hand-off card. The last two are ticked; the third shows locked, with a line.
func _part_one() -> Dictionary:
	return {
		"journey_id": EARLIER_ID,
		"start": "intro",
		"nodes":
		{
			"intro": {"type": "storyboard", "data": {"name": "Intro"}, "out": [{"to": "fork"}]},
			"fork":
			{
				"type": "fork",
				"data": {"title": "Which way", "resolution": "choice", "timeout_path": -1},
				"out":
				[
					{"to": "onward", "name": "Stay"},
					{"to": "", "name": "Leave", "needs_sequel": true},
					{
						"to": "hand_off",
						"name": "Follow",
						"needs_sequel": true,
						"locked_without_sequel": true,
						"locked_line": "Supporters: Part 2 on Patreon",
					},
				],
			},
			"onward": {"type": "round", "data": {"name": "Onward"}, "out": [{"to": "bad_end"}]},
			"bad_end": {"type": "storyboard", "data": {"name": "Bad End"}, "out": []},
			"hand_off": {"type": "storyboard", "data": {"name": "To Be Continued"}, "out": []},
		},
	}


func _fork_of(journey: Dictionary) -> Dictionary:
	return journey["nodes"]["fork"]


func _choice(journey: Dictionary, index: int) -> Dictionary:
	return (_fork_of(journey)["out"] as Array)[index]


# A sequel's link, as its journey.json would give it.
func _link(continues_from: Dictionary = {}) -> Dictionary:
	var raw: Dictionary = {"JourneyId": EARLIER_ID, "Name": "Part One"}
	raw.merge(continues_from, true)
	return JourneySequel.parse_link({"ContinuesFrom": raw})


# ── Which choices may be ticked ──────────────────────────────────────────────


func test_only_a_choice_that_ends_the_run_can_be_ticked() -> void:
	var journey: Dictionary = _part_one()
	var nodes: Dictionary = journey["nodes"]
	var fork_data: Dictionary = _fork_of(journey)["data"]
	(
		assert_bool(JourneySequel.choice_can_need_sequel(fork_data, _choice(journey, STAY), nodes))
		. is_false()
	)
	(
		assert_bool(JourneySequel.choice_can_need_sequel(fork_data, _choice(journey, LEAVE), nodes))
		. is_true()
	)
	(
		assert_bool(
			JourneySequel.choice_can_need_sequel(fork_data, _choice(journey, FOLLOW), nodes)
		)
		. is_true()
	)
	# The ending each one stands for: the fork itself for an open choice, the hand-off card for the other.
	assert_str(JourneySequel.ending_of_choice("fork", _choice(journey, LEAVE), nodes)).is_equal(
		"fork"
	)
	assert_str(JourneySequel.ending_of_choice("fork", _choice(journey, FOLLOW), nodes)).is_equal(
		"hand_off"
	)
	assert_str(JourneySequel.ending_of_choice("fork", _choice(journey, STAY), nodes)).is_equal("")


# A fork has ways on of its own, so a choice into one doesn't end the run, even an empty one.
func test_a_choice_into_another_fork_cannot_be_ticked() -> void:
	var nodes: Dictionary = {"next_fork": {"type": "fork", "data": {}, "out": []}}
	var edge: Dictionary = {"to": "next_fork", "needs_sequel": true}
	(
		assert_bool(JourneySequel.choice_can_need_sequel({"resolution": "choice"}, edge, nodes))
		. is_false()
	)


# Only a player-choice fork: the others resolve without a player to show the choice to.
func test_only_a_player_choice_fork_offers_the_tick() -> void:
	var journey: Dictionary = _part_one()
	var nodes: Dictionary = journey["nodes"]
	for resolution: String in ["random", "conditional", "sacrifice"]:
		var fork_data: Dictionary = {"resolution": resolution}
		(
			assert_bool(
				JourneySequel.choice_can_need_sequel(fork_data, _choice(journey, LEAVE), nodes)
			)
			. is_false()
		)
		# A tick left from when it was a choice fork counts for nothing.
		(
			assert_bool(
				JourneySequel.choice_needs_sequel(fork_data, _choice(journey, LEAVE), nodes)
			)
			. is_false()
		)


# A tick left on a choice that was connected onward since counts for nothing.
func test_a_tick_on_a_choice_that_now_leads_on_counts_for_nothing() -> void:
	var journey: Dictionary = _part_one()
	var nodes: Dictionary = journey["nodes"]
	_choice(journey, LEAVE)["to"] = "onward"
	var fork_data: Dictionary = _fork_of(journey)["data"]
	(
		assert_bool(JourneySequel.choice_needs_sequel(fork_data, _choice(journey, LEAVE), nodes))
		. is_false()
	)
	(
		assert_array(
			JourneySequel.choices_needing_sequel(fork_data, _fork_of(journey)["out"], nodes)
		)
		. is_equal([FOLLOW])
	)


# ── The check as a run starts ────────────────────────────────────────────────


func test_with_no_sequel_installed_every_ticked_choice_is_missing() -> void:
	var missing: Dictionary = JourneySequel.choices_missing_their_sequel(_part_one(), [])
	assert_array(missing.get("fork", [])).is_equal([LEAVE, FOLLOW])
	assert_int(missing.size()).is_equal(1)


# A sequel saved before 3.8 (no rows) continues from every ending: both ticked choices are offered.
func test_one_sequel_that_follows_every_ending_offers_both() -> void:
	assert_dict(JourneySequel.choices_missing_their_sequel(_part_one(), [_link()])).is_empty()


# The sequel doesn't continue from the open choice's ending (the fork), only from the hand-off card.
func test_one_sequel_that_follows_only_the_hand_off_offers_only_that_choice() -> void:
	var only_hand_off: Dictionary = _link(
		{"DoesNotFollow": [{"Ending": "fork", "EndingTitle": "Fork — Which way"}]}
	)
	var missing: Dictionary = JourneySequel.choices_missing_their_sequel(
		_part_one(), [only_hand_off]
	)
	assert_array(missing.get("fork", [])).is_equal([LEAVE])


# A sequel installed, but one that continues only from the bad end: neither ticked choice is offered.
func test_a_sequel_that_does_not_follow_their_endings_offers_neither() -> void:
	var only_bad_end: Dictionary = _link(
		{
			"StartsFrom": [{"Ending": "bad_end", "EndingTitle": "Bad End", "Start": "p2_start"}],
			"OtherEndings": {"Stop": true},
		}
	)
	var missing: Dictionary = JourneySequel.choices_missing_their_sequel(
		_part_one(), [only_bad_end]
	)
	assert_array(missing.get("fork", [])).is_equal([LEAVE, FOLLOW])


# Two sequels, each following one of the endings: between them both choices are offered.
func test_two_sequels_between_them_offer_both() -> void:
	var only_hand_off: Dictionary = _link({"DoesNotFollow": [{"Ending": "fork"}]})
	var only_the_fork: Dictionary = _link({"DoesNotFollow": [{"Ending": "hand_off"}]})
	(
		assert_dict(
			JourneySequel.choices_missing_their_sequel(_part_one(), [only_hand_off, only_the_fork])
		)
		. is_empty()
	)
	# Two that both follow only the hand-off leave the open choice missing.
	var missing: Dictionary = JourneySequel.choices_missing_their_sequel(
		_part_one(), [only_hand_off, only_hand_off.duplicate(true)]
	)
	assert_array(missing.get("fork", [])).is_equal([LEAVE])


# A journey with no ticked choice asks nothing.
func test_a_journey_without_ticks_misses_nothing() -> void:
	var journey: Dictionary = _part_one()
	_choice(journey, LEAVE).erase("needs_sequel")
	_choice(journey, FOLLOW).erase("needs_sequel")
	assert_dict(JourneySequel.choices_missing_their_sequel(journey, [])).is_empty()


func _write_journey(folder_name: String, data: Dictionary) -> void:
	var folder: String = JOURNEYS_DIR.path_join(folder_name)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var file: FileAccess = FileAccess.open(folder.path_join("journey.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _remove_journeys() -> void:
	var root: String = ProjectSettings.globalize_path(JOURNEYS_DIR)
	if not DirAccess.dir_exists_absolute(root):
		return
	for folder_name: String in DirAccess.get_directories_at(root):
		DirAccess.remove_absolute(root.path_join(folder_name).path_join("journey.json"))
		DirAccess.remove_absolute(root.path_join(folder_name))
	DirAccess.remove_absolute(root)


# Read from the journeys folder: only sequels this app can play count, and a journey with no id (a
# randomized run) has none.
func test_the_run_start_check_reads_the_installed_sequels() -> void:
	_remove_journeys()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(JOURNEYS_DIR))
	(
		assert_array(
			SequelStart.choices_missing_their_sequel(_part_one(), JOURNEYS_DIR).get("fork", [])
		)
		. is_equal([LEAVE, FOLLOW])
	)

	var too_new: Dictionary = {
		"Name": "Part Two (needs a newer app)",
		"JourneyId": "j_part2_new",
		"MinVersion": "999.0.0",
		"ContinuesFrom": {"JourneyId": EARLIER_ID, "Name": "Part One"},
	}
	_write_journey("too_new", too_new)
	(
		assert_array(
			SequelStart.choices_missing_their_sequel(_part_one(), JOURNEYS_DIR).get("fork", [])
		)
		. is_equal([LEAVE, FOLLOW])
	)

	var part_two: Dictionary = {
		"Name": "Part Two",
		"JourneyId": "j_part2",
		"ContinuesFrom": {"JourneyId": EARLIER_ID, "Name": "Part One"},
	}
	_write_journey("part_two", part_two)
	assert_dict(SequelStart.choices_missing_their_sequel(_part_one(), JOURNEYS_DIR)).is_empty()

	var no_id: Dictionary = _part_one()
	no_id["journey_id"] = ""
	(
		assert_array(SequelStart.choices_missing_their_sequel(no_id, JOURNEYS_DIR).get("fork", []))
		. is_equal([LEAVE, FOLLOW])
	)
	_remove_journeys()


# ── The fork screen ──────────────────────────────────────────────────────────


func _fork_screen(missing: Array, timeout_path: int = -1) -> ForkScreen:
	var screen: ForkScreen = auto_free(ForkScene.instantiate())
	screen.choices_missing_their_sequel = missing
	add_child(screen)
	var paths: Array = []
	for edge: Dictionary in _fork_of(_part_one())["out"]:
		var path: Dictionary = edge.duplicate()
		path.erase("to")
		path["round_count"] = 1
		paths.append(path)
	(
		screen
		. setup(
			{
				"title": "Which way",
				"resolution": "choice",
				"timeout_path": timeout_path,
				"paths": paths,
			}
		)
	)
	return screen


func test_a_hidden_choice_is_not_shown_and_a_locked_one_cannot_be_chosen() -> void:
	var screen: ForkScreen = _fork_screen([LEAVE, FOLLOW])
	# LEAVE is hidden (its author's default); FOLLOW shows locked with its line.
	assert_bool((screen._cards[LEAVE] as Control).visible).is_false()
	assert_bool((screen._cards[FOLLOW] as Control).visible).is_true()
	assert_bool((screen._choose_buttons[FOLLOW] as Button).disabled).is_true()
	assert_str((screen._choose_buttons[FOLLOW] as Button).text).is_equal("✕ LOCKED")
	assert_str(screen._sequel_locked_line(FOLLOW)).is_equal("Supporters: Part 2 on Patreon")
	assert_bool(screen._is_selectable(STAY)).is_true()
	assert_bool(screen._is_selectable(LEAVE)).is_false()
	assert_bool(screen._is_selectable(FOLLOW)).is_false()


# With the sequel installed (nothing missing) every choice is an ordinary one, as before the tick existed.
func test_with_the_sequel_every_choice_is_offered() -> void:
	var screen: ForkScreen = _fork_screen([])
	for index: int in [STAY, LEAVE, FOLLOW]:
		assert_bool((screen._cards[index] as Control).visible).is_true()
		assert_bool(screen._is_selectable(index)).is_true()
		assert_bool((screen._choose_buttons[index] as Button).disabled).is_false()


func test_a_locked_choice_with_no_line_says_the_default_one() -> void:
	var screen: ForkScreen = _fork_screen([FOLLOW])
	(screen._paths[FOLLOW] as Dictionary).erase("locked_line")
	assert_str(screen._sequel_locked_line(FOLLOW)).is_equal(JourneySequel.LOCKED_LINE_DEFAULT)


# The timer never takes a missing choice, even when the author set it as the timeout choice.
func test_the_timer_never_takes_a_missing_choice() -> void:
	for timeout_path: int in [-1, LEAVE, FOLLOW]:
		var screen: ForkScreen = _fork_screen([LEAVE, FOLLOW], timeout_path)
		for attempt: int in 20:
			assert_int(screen._resolve_timeout_index()).is_equal(STAY)


# ── The player's map ─────────────────────────────────────────────────────────


func test_the_map_leaves_off_a_hidden_choice_and_marks_a_locked_one() -> void:
	var map_graph: Dictionary = _part_one().duplicate(true)
	JourneySequel.map_without_missing_choices(map_graph, {"fork": [LEAVE, FOLLOW]})
	var out: Array = map_graph["nodes"]["fork"]["out"]
	assert_int(out.size()).is_equal(2)  # LEAVE is left off
	assert_str(str(out[1]["name"])).is_equal("Follow")
	assert_bool(bool(out[1].get(JourneySequel.LOCKED_ON_MAP_KEY, false))).is_true()
	assert_bool(bool(out[0].get(JourneySequel.LOCKED_ON_MAP_KEY, false))).is_false()
	assert_bool((map_graph["nodes"] as Dictionary).has("hand_off")).is_true()


# A hidden choice's hand-off card goes with it, unless something else leads there too.
func test_a_hidden_hand_off_card_is_left_off_with_its_choice() -> void:
	var map_graph: Dictionary = _part_one().duplicate(true)
	_choice(map_graph, FOLLOW).erase("locked_without_sequel")
	JourneySequel.map_without_missing_choices(map_graph, {"fork": [FOLLOW]})
	assert_int((map_graph["nodes"]["fork"]["out"] as Array).size()).is_equal(2)
	assert_bool((map_graph["nodes"] as Dictionary).has("hand_off")).is_false()

	var shared: Dictionary = _part_one().duplicate(true)
	_choice(shared, FOLLOW).erase("locked_without_sequel")
	shared["nodes"]["bad_end"]["out"] = [{"to": "hand_off"}]
	JourneySequel.map_without_missing_choices(shared, {"fork": [FOLLOW]})
	assert_bool((shared["nodes"] as Dictionary).has("hand_off")).is_true()


# ── The save ─────────────────────────────────────────────────────────────────


# A player without the sequel must have a choice left: a fork with every choice ticked is refused.
func test_a_fork_with_every_choice_ticked_is_refused() -> void:
	var nodes: Dictionary = {"hand_off": {"type": "storyboard", "data": {}, "out": []}}
	var fork_data: Dictionary = {"resolution": "choice"}
	var out: Array = [{"to": "", "needs_sequel": true}, {"to": "hand_off", "needs_sequel": true}]
	assert_bool(JourneySequel.every_choice_needs_sequel(fork_data, out, nodes)).is_true()
	out[0].erase("needs_sequel")
	assert_bool(JourneySequel.every_choice_needs_sequel(fork_data, out, nodes)).is_false()


func test_a_ticked_timeout_choice_is_warned_about() -> void:
	var journey: Dictionary = _part_one()
	var nodes: Dictionary = journey["nodes"]
	var fork_data: Dictionary = _fork_of(journey)["data"]
	var out: Array = _fork_of(journey)["out"]
	assert_bool(JourneySequel.timeout_choice_needs_sequel(fork_data, out, nodes)).is_false()
	fork_data["timeout_path"] = STAY
	assert_bool(JourneySequel.timeout_choice_needs_sequel(fork_data, out, nodes)).is_false()
	fork_data["timeout_path"] = FOLLOW
	assert_bool(JourneySequel.timeout_choice_needs_sequel(fork_data, out, nodes)).is_true()


# The keys a choice saves for its tick, each only when it is not its default.
func test_the_tick_is_written_only_when_set() -> void:
	var journey: Dictionary = _part_one()
	var nodes: Dictionary = journey["nodes"]
	var fork_data: Dictionary = _fork_of(journey)["data"]
	(
		assert_dict(JourneySequel.sequel_tick_on_disk(fork_data, _choice(journey, STAY), nodes))
		. is_empty()
	)
	(
		assert_dict(JourneySequel.sequel_tick_on_disk(fork_data, _choice(journey, LEAVE), nodes))
		. is_equal({"needs_sequel": true})
	)
	(
		assert_dict(JourneySequel.sequel_tick_on_disk(fork_data, _choice(journey, FOLLOW), nodes))
		. is_equal(
			{
				"needs_sequel": true,
				"locked_without_sequel": true,
				"locked_line": "Supporters: Part 2 on Patreon",
			}
		)
	)
	# A locked choice left with no line, and a hidden one with a line left over from being locked.
	var no_line: Dictionary = _choice(journey, FOLLOW).duplicate()
	no_line["locked_line"] = "  "
	assert_dict(JourneySequel.sequel_tick_on_disk(fork_data, no_line, nodes)).is_equal(
		{"needs_sequel": true, "locked_without_sequel": true}
	)
	var hidden_again: Dictionary = _choice(journey, FOLLOW).duplicate()
	hidden_again.erase("locked_without_sequel")
	assert_dict(JourneySequel.sequel_tick_on_disk(fork_data, hidden_again, nodes)).is_equal(
		{"needs_sequel": true}
	)
	# A stray tick (the fork became random) is dropped.
	(
		assert_dict(
			JourneySequel.sequel_tick_on_disk(
				{"resolution": "random"}, _choice(journey, LEAVE), nodes
			)
		)
		. is_empty()
	)


# Saved, written to journey.json and read back: the keys survive, and an unticked choice has none.
func test_the_path_keys_round_trip_through_journey_json() -> void:
	var journey: Dictionary = _part_one()
	var nodes: Dictionary = journey["nodes"]
	var fork_data: Dictionary = _fork_of(journey)["data"]
	var saved_out: Array = []
	for edge: Dictionary in _fork_of(journey)["out"]:
		var saved_edge: Dictionary = {"to": str(edge["to"]), "name": str(edge["name"])}
		saved_edge.merge(JourneySequel.sequel_tick_on_disk(fork_data, edge, nodes))
		saved_out.append(saved_edge)
	var graph: Dictionary = journey.duplicate(true)
	graph["nodes"]["fork"]["out"] = saved_out
	var on_disk: String = JSON.stringify(JourneyGraph.to_json(graph))
	var read_back: Dictionary = JourneyGraph.from_json(JSON.parse_string(on_disk))
	var out: Array = read_back["nodes"]["fork"]["out"]
	assert_bool((out[STAY] as Dictionary).has("needs_sequel")).is_false()
	assert_bool((out[STAY] as Dictionary).has("locked_without_sequel")).is_false()
	assert_bool((out[STAY] as Dictionary).has("locked_line")).is_false()
	assert_bool(bool(out[LEAVE]["needs_sequel"])).is_true()
	assert_bool((out[LEAVE] as Dictionary).has("locked_without_sequel")).is_false()
	assert_bool(JourneySequel.locked_without_sequel(out[FOLLOW])).is_true()
	assert_str(JourneySequel.locked_line(out[FOLLOW])).is_equal("Supporters: Part 2 on Patreon")
	# And the journey read back asks exactly as the one saved.
	assert_array(JourneySequel.choices_needing_sequel(fork_data, out, read_back["nodes"])).is_equal(
		[LEAVE, FOLLOW]
	)


# ── The audit ────────────────────────────────────────────────────────────────


func test_the_audit_says_how_many_choices_need_a_sequel() -> void:
	var findings: Array = JourneyAudit.sequel_choice_findings(_part_one())
	assert_int(findings.size()).is_equal(1)
	assert_str(str(findings[0]["severity"])).is_equal(JourneyAudit.SEV_INFO)
	assert_str(str(findings[0]["msg"])).starts_with("2 choices are only offered")
	var unticked: Dictionary = _part_one()
	_choice(unticked, LEAVE).erase("needs_sequel")
	_choice(unticked, FOLLOW).erase("needs_sequel")
	assert_array(JourneyAudit.sequel_choice_findings(unticked)).is_empty()
