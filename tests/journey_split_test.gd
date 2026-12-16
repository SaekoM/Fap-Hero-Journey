extends GdUnitTestSuite

# JourneySplit: SPLIT INTO A SEQUEL in the builder. What stops a split, the plan it makes (hand-off cards,
# endings, the new journey's START), and the journey data of both journeys afterwards: this journey
# without the moved nodes, and the new journey that continues it. Everything here is the saved shape of
# journey.json or the graph read from it; no file is read or written.


func _node(
	id: String,
	type: String,
	leads_to: Array = [],
	data: Dictionary = {},
	place: Vector2 = Vector2.ZERO
) -> Dictionary:
	var out: Array = []
	for target: String in leads_to:
		out.append({"to": target})
	return {"id": id, "type": type, "data": data, "out": out, "pos": [place.x, place.y]}


# START → a fork with four choices: Fight and an unnamed third choice into the arena, Flee onto the bridge,
# Stay into the keep, which leads onto the bridge too. Arena and bridge meet at the castle, the last
# round. The default aftercare is a storyboard off to the side.
func _journey() -> Dictionary:
	return {
		"Name": "Denizen",
		"Author": "Ada",
		"JourneyId": "j_one",
		"MinVersion": "0.9.2",
		"Revision": 3,
		"RevisionLabel": "1.2",
		"EstimatedDurationMs": 600000,
		"Format": 2,
		"Start": "n_start",
		"Nodes":
		[
			_node(
				"n_start",
				"round",
				["n_fork"],
				{"name": "Opening", "setting": "set_hall", "set_flags": ["met_the_cook"]},
				Vector2(0, 100)
			),
			{
				"id": "n_fork",
				"type": "fork",
				"data": {"title": "Crossroads"},
				"out":
				[
					{"to": "n_arena", "name": "Fight"},
					{"to": "n_bridge", "name": "Flee"},
					{"to": "n_arena", "name": ""},
					{"to": "n_keep", "name": "Stay"},
				],
				"pos": [200, 100],
			},
			_node(
				"n_arena",
				"round",
				["n_castle"],
				{"name": "Arena", "character": "chr_guard"},
				Vector2(400, 0)
			),
			_node(
				"n_bridge",
				"round",
				["n_castle"],
				{"name": "Bridge", "setting": "set_yard", "set_counters": {"grit": 2}},
				Vector2(400, 200)
			),
			_node("n_castle", "round", [], {"name": "Castle"}, Vector2(700, 100)),
			_node("n_keep", "round", ["n_bridge"], {"name": "Keep"}, Vector2(200, 300)),
			_node(
				"n_care",
				"storyboard",
				[],
				{"name": "Aftercare", "lines": [{"speaker": "", "text": "Rest.", "image": ""}]},
				Vector2(0, 400)
			),
		],
		"Items":
		[
			{"Id": "itm_key", "Name": "House Key", "Image": ""},
			{"Id": "itm_coin", "Name": "Old Coin", "Image": "media/coin.png"},
		],
		"Characters":
		[
			{"Id": "chr_guard", "Name": "Guard", "Portraits": [{"Path": "media/guard.png"}]},
			{"Id": "chr_cook", "Name": "Cook", "Portraits": [{"Path": "media/cook.png"}]},
		],
		"Settings":
		[
			{"Id": "set_hall", "Name": "Hall", "Backgrounds": [{"Path": "media/hall.png"}]},
			{"Id": "set_yard", "Name": "Yard", "Backgrounds": [{"Path": "media/yard.png"}]},
		],
		"MiniGames": [{"id": "mg_vault", "name": "The Vault"}],
		"Counters": [{"Name": "trust", "Shown": true}],
		"Flags": [{"Name": "spared_the_guard"}],
		"Comments":
		[
			{"Pos": [0, 0], "Text": "pinned to the castle", "NodeId": "n_castle"},
			{"Pos": [0, 0], "Text": "pinned to the opening", "NodeId": "n_start"},
			{"Pos": [500, 500], "Text": "picked with the nodes"},
			{"Pos": [-500, 500], "Text": "left alone"},
		],
		"Groups":
		[
			{"Pos": [-20, 80], "Size": [260, 120], "Label": "Start"},
			{"Pos": [380, -20], "Size": [600, 320], "Label": "Second half"},
		],
		"FinishNode": "n_care",
		"AllowFinish": true,
		"Tags": ["story"],
	}


const SELECTION: Array = ["n_arena", "n_bridge", "n_castle"]
# The unpinned note picked on the canvas with the nodes: its place in Comments.
const PICKED_NOTES: Array = [2]


func _graph(journey: Dictionary = _journey()) -> Dictionary:
	return JourneyGraph.from_json(journey.duplicate(true))


func _check(journey: Dictionary, selection: Array, own_link: Dictionary = {}) -> Array:
	return JourneySplit.check(
		_graph(journey),
		selection,
		str(journey.get("FinishNode", "")),
		own_link if not own_link.is_empty() else JourneySequel.no_link()
	)


func _reasons(refusals: Array) -> Array:
	var reasons: Array = []
	for refusal: Dictionary in refusals:
		reasons.append(str(refusal["why"]))
	return reasons


func _nodes_of(journey: Dictionary) -> Dictionary:
	var nodes: Dictionary = {}
	for node: Dictionary in journey["Nodes"]:
		nodes[str(node["id"])] = node
	return nodes


func _ids(entries: Array, key: String = "Id") -> Array:
	var ids: Array = []
	for entry: Dictionary in entries:
		ids.append(str(entry[key]))
	return ids


func _plan() -> Dictionary:
	return JourneySplit.plan_of(_graph(), SELECTION)


func _without() -> Dictionary:
	return JourneySplit.journey_without(_journey(), SELECTION, PICKED_NOTES, _plan(), "Denizen 2")


func _sequel(plan: Dictionary = _plan()) -> Dictionary:
	return JourneySplit.sequel_journey(
		_journey(), SELECTION, PICKED_NOTES, plan, "n_arena", "j_two", "Denizen 2"
	)


# A link of a journey that continues an earlier one itself.
func _own_link() -> Dictionary:
	var link: Dictionary = JourneySequel.no_link()
	link["id"] = "j_zero"
	link["name"] = "Prologue"
	return link


# ── What stops a split ───────────────────────────────────────────────────────


func test_a_selection_that_can_be_split_has_no_refusal() -> void:
	assert_array(_check(_journey(), SELECTION)).is_empty()


func test_nothing_selected_is_refused() -> void:
	assert_array(_reasons(_check(_journey(), []))).is_equal([JourneySplit.REFUSED_NOTHING_SELECTED])
	# Ids that are no node count as nothing.
	assert_array(_reasons(_check(_journey(), ["n_gone"]))).is_equal(
		[JourneySplit.REFUSED_NOTHING_SELECTED]
	)


func test_the_start_is_refused() -> void:
	var refusals: Array = _check(_journey(), ["n_start", "n_fork"] + SELECTION + ["n_keep"])
	assert_array(_reasons(refusals)).contains([JourneySplit.REFUSED_HOLDS_START])
	assert_str(str(refusals[0]["node"])).is_equal("n_start")


func test_the_default_aftercare_is_refused() -> void:
	var refusals: Array = _check(_journey(), SELECTION + ["n_care"])
	assert_array(_reasons(refusals)).contains([JourneySplit.REFUSED_HOLDS_DEFAULT_AFTERCARE])


func test_an_edge_from_the_selection_back_into_this_journey_is_refused() -> void:
	var journey: Dictionary = _journey()
	(_nodes_of(journey)["n_castle"] as Dictionary)["out"] = [{"to": "n_keep"}]
	var refusals: Array = _check(journey, SELECTION)
	assert_array(_reasons(refusals)).is_equal([JourneySplit.REFUSED_LEADS_BACK])
	assert_str(str(refusals[0]["node"])).is_equal("n_castle")
	assert_str(str(refusals[0]["other"])).is_equal("n_keep")


# START → loop start → body → loop end (back to the loop start, or on to the end).
func _loop_journey() -> Dictionary:
	return {
		"JourneyId": "j_loop",
		"Format": 2,
		"Start": "n_start",
		"Nodes":
		[
			_node("n_start", "round", ["n_loop_start"]),
			_node("n_loop_start", "loop_start", ["n_body"]),
			_node("n_body", "round", ["n_loop_end"]),
			_node("n_loop_end", "loop_end", ["n_end"], {"loop_to": "n_loop_start"}),
			_node("n_end", "round"),
		],
	}


func test_a_loop_end_whose_loop_goes_back_across_the_cut_is_refused() -> void:
	var refusals: Array = _check(_loop_journey(), ["n_loop_end", "n_end"])
	assert_array(_reasons(refusals)).is_equal([JourneySplit.REFUSED_LOOP_CUT])
	assert_str(str(refusals[0]["node"])).is_equal("n_loop_end")
	assert_str(str(refusals[0]["other"])).is_equal("n_loop_start")


func test_a_loop_cut_in_two_is_refused() -> void:
	var reasons: Array = _reasons(_check(_loop_journey(), ["n_loop_start", "n_body"]))
	# The body leads back to the loop end left behind, whose loop goes into the selection.
	assert_array(reasons).contains_exactly_in_any_order(
		[JourneySplit.REFUSED_LEADS_BACK, JourneySplit.REFUSED_LOOP_CUT]
	)


func test_a_whole_loop_can_be_split() -> void:
	(
		assert_array(_check(_loop_journey(), ["n_loop_start", "n_body", "n_loop_end", "n_end"]))
		. is_empty()
	)


func test_a_moved_rounds_aftercare_left_behind_is_refused() -> void:
	var journey: Dictionary = _journey()
	(_nodes_of(journey)["n_castle"] as Dictionary)[JourneyGraph.AFTERCARE_KEY] = "n_care"
	journey["FinishNode"] = ""
	var refusals: Array = _check(journey, SELECTION)
	assert_array(_reasons(refusals)).is_equal([JourneySplit.REFUSED_AFTERCARE_CUT])
	assert_str(str(refusals[0]["node"])).is_equal("n_castle")


func test_a_round_left_behind_whose_aftercare_moves_is_refused() -> void:
	var journey: Dictionary = _journey()
	journey["FinishNode"] = ""
	(_nodes_of(journey)["n_keep"] as Dictionary)[JourneyGraph.AFTERCARE_KEY] = "n_care"
	var refusals: Array = _check(journey, SELECTION + ["n_care"])
	assert_array(_reasons(refusals)).is_equal([JourneySplit.REFUSED_AFTERCARE_CUT])
	assert_str(str(refusals[0]["node"])).is_equal("n_keep")


func test_an_aftercare_sequence_cut_in_two_is_refused() -> void:
	var journey: Dictionary = _journey()
	# The aftercare leads on into the bridge: it can't hand a run to the new journey.
	(_nodes_of(journey)["n_care"] as Dictionary)["out"] = [{"to": "n_bridge"}]
	var refusals: Array = _check(journey, SELECTION)
	assert_array(_reasons(refusals)).is_equal([JourneySplit.REFUSED_AFTERCARE_CUT])
	assert_str(str(refusals[0]["node"])).is_equal("n_care")


func test_a_node_this_journeys_own_starts_from_row_names_is_refused() -> void:
	var link: Dictionary = JourneySequel.with_start(
		_own_link(), "n_prologue_end", "Round — The Gate", "n_bridge"
	)
	var refusals: Array = _check(_journey(), SELECTION, link)
	assert_array(_reasons(refusals)).is_equal([JourneySplit.REFUSED_OWN_STARTS_FROM])
	assert_str(str(refusals[0]["node"])).is_equal("n_bridge")
	assert_str(str(refusals[0]["other"])).is_equal("Round — The Gate")


func test_the_node_every_other_ending_starts_at_is_refused() -> void:
	var link: Dictionary = JourneySequel.with_other_endings(_own_link(), false, "n_arena")
	var refusals: Array = _check(_journey(), SELECTION, link)
	assert_array(_reasons(refusals)).is_equal([JourneySplit.REFUSED_OWN_STARTS_FROM])
	assert_str(str(refusals[0]["node"])).is_equal("n_arena")
	assert_str(str(refusals[0]["other"])).is_equal("All endings")
	# Called as the builder calls it once an ending is listed above it.
	link = JourneySequel.with_start(link, "n_prologue_end", "Round — The Gate", "n_start")
	assert_str(str(_check(_journey(), SELECTION, link)[0]["other"])).is_equal("Every other ending")


func test_each_refusal_is_a_row_that_goes_to_its_node() -> void:
	var journey: Dictionary = _journey()
	(_nodes_of(journey)["n_castle"] as Dictionary)["out"] = [{"to": "n_keep"}]
	var graph: Dictionary = _graph(journey)
	var rows: Array = JourneySplit.refusal_rows(
		JourneySplit.check(graph, SELECTION, "n_care", JourneySequel.no_link()), graph["nodes"], []
	)
	assert_int(rows.size()).is_equal(1)
	assert_str(str(rows[0]["node_id"])).is_equal("n_castle")
	assert_str(str(rows[0]["item"])).is_equal("Round — Castle")
	assert_str(str(rows[0]["detail"])).contains("Round — Keep")
	# A refusal with no node has no row to go to.
	var nothing: Array = JourneySplit.refusal_rows(
		JourneySplit.check(graph, [], "", JourneySequel.no_link()), graph["nodes"], []
	)
	assert_bool((nothing[0] as Dictionary).has("node_id")).is_false()


func test_a_locked_journey_or_old_rendition_cant_be_split() -> void:
	assert_str(JourneySplit.can_split_journey(_journey())).is_equal("")
	var locked: Dictionary = _journey()
	locked[JourneySeal.LOCKED_MARK] = true
	assert_str(JourneySplit.can_split_journey(locked)).is_equal(JourneySplit.REFUSED_LOCKED)
	var rendition: Dictionary = _journey()
	rendition["Type"] = JourneyRendition.RENDITION_TYPE
	assert_str(JourneySplit.can_split_journey(rendition)).is_equal(JourneySplit.REFUSED_RENDITION)
	assert_str(JourneySplit.can_split_journey({"Name": "Old", "Items": []})).is_equal(
		JourneySplit.REFUSED_OLD_FORMAT
	)


# ── The plan ─────────────────────────────────────────────────────────────────


func test_two_choices_of_one_fork_into_one_node_share_a_hand_off() -> void:
	var hand_offs: Array = _plan()["hand_offs"]
	assert_int(hand_offs.size()).is_equal(2)
	assert_str(str(hand_offs[0]["fork"])).is_equal("n_fork")
	assert_str(str(hand_offs[0]["entry"])).is_equal("n_arena")
	assert_array(hand_offs[0]["choices"]).is_equal([0, 2])
	# An unnamed choice is called by its place, as the audit calls it.
	assert_array(hand_offs[0]["choice_names"]).is_equal(["Fight", "Choice 3"])
	assert_str(str(hand_offs[1]["entry"])).is_equal("n_bridge")
	assert_array(hand_offs[1]["choice_names"]).is_equal(["Flee"])
	assert_str(str(hand_offs[0]["id"])).is_not_equal(str(hand_offs[1]["id"]))


func test_an_edge_from_a_node_that_is_not_a_fork_makes_an_ending() -> void:
	var plan: Dictionary = _plan()
	assert_array(plan["endings"]).is_equal([{"node": "n_keep", "entry": "n_bridge"}])
	assert_array(plan["moving"]).is_equal(SELECTION)
	assert_array(plan["entries"]).is_equal(["n_arena", "n_bridge"])
	assert_array(plan["start_choices"]).is_equal(["n_arena", "n_bridge"])


func test_with_nothing_leading_in_the_start_choices_are_the_first_selected_nodes() -> void:
	var journey: Dictionary = _journey()
	# Only the aftercare is selected, with a storyboard of its own after it; nothing leads into it.
	(_nodes_of(journey)["n_care"] as Dictionary)["out"] = [{"to": "n_after"}]
	(journey["Nodes"] as Array).append(_node("n_after", "storyboard"))
	journey["FinishNode"] = ""
	var plan: Dictionary = JourneySplit.plan_of(_graph(journey), ["n_care", "n_after"])
	assert_array(plan["entries"]).is_empty()
	assert_array(plan["start_choices"]).is_equal(["n_care"])


func test_a_hand_off_is_titled_by_the_new_journey_and_its_choices() -> void:
	assert_str(JourneySplit.hand_off_title(" Denizen 2 ", ["Flee"])).is_equal(
		"Continues in Denizen 2 — Flee"
	)
	assert_str(JourneySplit.hand_off_title("Denizen 2", ["Fight", "Choice 3"])).is_equal(
		"Continues in Denizen 2 — Fight / Choice 3"
	)


func test_hand_off_cards_never_share_a_title() -> void:
	var plan: Dictionary = {
		"hand_offs":
		[
			{"id": "n_h1", "fork": "n_f1", "entry": "n_x", "choices": [0], "choice_names": ["Run"]},
			{"id": "n_h2", "fork": "n_f2", "entry": "n_x", "choices": [1], "choice_names": ["Run"]},
		],
	}
	var cards: Dictionary = JourneySplit.hand_off_cards(plan, "Part 2", {"nodes": {}})
	assert_str(str(cards["n_h1"]["data"]["name"])).is_equal("Continues in Part 2 — Run")
	assert_str(str(cards["n_h2"]["data"]["name"])).is_equal("Continues in Part 2 — Run (2)")


func test_the_offered_name_is_the_next_part() -> void:
	assert_str(JourneySplit.default_name("Denizen of Evil 3")).is_equal(
		"Denizen of Evil 3 — Part 2"
	)
	assert_str(JourneySplit.default_name("Denizen — Part 2")).is_equal("Denizen — Part 3")
	assert_str(JourneySplit.default_name("Heist Part 9")).is_equal("Heist Part 10")
	assert_str(JourneySplit.default_name("")).is_equal("Part 2")


# ── This journey afterwards ──────────────────────────────────────────────────


func test_the_forks_choices_lead_to_hand_off_cards_that_end_the_run() -> void:
	var plan: Dictionary = _plan()
	var without: Dictionary = JourneySplit.journey_without(
		_journey(), SELECTION, PICKED_NOTES, plan, "Denizen 2"
	)
	var nodes: Dictionary = _nodes_of(without)
	var shared_card: String = str(plan["hand_offs"][0]["id"])
	var flee_card: String = str(plan["hand_offs"][1]["id"])
	var choices: Array = nodes["n_fork"]["out"]
	assert_str(str(choices[0]["to"])).is_equal(shared_card)
	assert_str(str(choices[1]["to"])).is_equal(flee_card)
	assert_str(str(choices[2]["to"])).is_equal(shared_card)
	assert_str(str(choices[3]["to"])).is_equal("n_keep")
	# A choice keeps its name and everything else.
	assert_str(str(choices[0]["name"])).is_equal("Fight")
	var card: Dictionary = nodes[shared_card]
	assert_str(str(card["type"])).is_equal("storyboard")
	assert_str(str(card["data"]["name"])).is_equal("Continues in Denizen 2 — Fight / Choice 3")
	assert_array(card["out"]).is_empty()
	# One line, so the save does not refuse an empty storyboard; the author edits it afterwards.
	assert_int((card["data"]["lines"] as Array).size()).is_equal(1)
	# Where the node it stands in for was.
	assert_array(card["pos"]).is_equal([400.0, 0.0])


func test_a_node_that_is_not_a_fork_loses_its_edge_and_ends_the_run() -> void:
	assert_array(_nodes_of(_without())["n_keep"]["out"]).is_empty()


func test_the_moved_nodes_leave_and_everything_else_stays() -> void:
	var without: Dictionary = _without()
	var nodes: Dictionary = _nodes_of(without)
	for id: String in SELECTION:
		assert_bool(nodes.has(id)).is_false()
	for id: String in ["n_start", "n_fork", "n_keep", "n_care"]:
		assert_bool(nodes.has(id)).is_true()
	assert_int(nodes.size()).is_equal(6)  # four kept and two cards
	assert_str(str(without["Start"])).is_equal("n_start")
	assert_str(str(without["JourneyId"])).is_equal("j_one")
	assert_int(int(without["Revision"])).is_equal(3)
	assert_str(str(without["FinishNode"])).is_equal("n_care")
	assert_array(_ids(without["Characters"])).is_equal(["chr_guard", "chr_cook"])


func test_notes_and_frames_go_with_their_nodes() -> void:
	var without: Dictionary = _without()
	var sequel: Dictionary = _sequel()
	assert_array(_ids(without["Comments"], "Text")).is_equal(
		["pinned to the opening", "left alone"]
	)
	assert_array(_ids(sequel["Comments"], "Text")).is_equal(
		["pinned to the castle", "picked with the nodes"]
	)
	assert_array(_ids(without["Groups"], "Label")).is_equal(["Start"])
	assert_array(_ids(sequel["Groups"], "Label")).is_equal(["Second half"])


func test_a_group_picked_with_the_nodes_goes_even_without_moved_nodes_in_it() -> void:
	var journey: Dictionary = _journey()
	(journey["Groups"] as Array).append({"Pos": [2000, 2000], "Size": [100, 100], "Label": "Empty"})
	(journey["Groups"] as Array).append(
		{"Pos": [3000, 3000], "Size": [100, 100], "Label": "Not picked"}
	)
	# Picked: the empty group, and "Start", which holds a node that stays.
	var picked_groups: Array = [0, 2]
	var without: Dictionary = JourneySplit.journey_without(
		journey, SELECTION, PICKED_NOTES, _plan(), "Denizen 2", picked_groups
	)
	var sequel: Dictionary = JourneySplit.sequel_journey(
		journey, SELECTION, PICKED_NOTES, _plan(), "n_arena", "j_two", "Denizen 2", picked_groups
	)
	assert_array(_ids(sequel["Groups"], "Label")).is_equal(["Start", "Second half", "Empty"])
	assert_array(_ids(without["Groups"], "Label")).is_equal(["Not picked"])


func test_a_collapsed_frame_keeps_only_its_own_journeys_pushed_down_nodes() -> void:
	var journey: Dictionary = _journey()
	journey["Groups"] = [
		{"Pos": [0, 0], "Size": [10, 10], "Label": "Other"},
		{
			"Pos": [380, -20],
			"Size": [600, 60],
			"Label": "Folded",
			"Collapsed": true,
			"Members": ["n_arena", "n_bridge", "n_castle"],
			"ShiftIds": ["n_castle", "n_keep"],
			"FrameShiftIdxs": [0],
		},
	]
	var overlay: Dictionary = JourneySplit.overlay_split(
		journey, _graph(journey), JourneySplit.selected_set(_graph(journey), SELECTION), []
	)
	var folded: Dictionary = overlay["moved_groups"][0]
	assert_array(folded["ShiftIds"]).is_equal(["n_castle"])
	# The frame it pushed down stays in this journey.
	assert_array(folded["FrameShiftIdxs"]).is_empty()


# ── The new journey ──────────────────────────────────────────────────────────


func test_the_new_journey_is_the_moved_nodes_from_the_chosen_start() -> void:
	var sequel: Dictionary = _sequel()
	assert_array(_nodes_of(sequel).keys()).contains_exactly_in_any_order(SELECTION)
	assert_str(str(sequel["Start"])).is_equal("n_arena")
	assert_str(str(sequel["Name"])).is_equal("Denizen 2")
	assert_str(str(sequel["JourneyId"])).is_equal("j_two")
	assert_int(int(sequel["Revision"])).is_equal(JourneyRelease.FIRST_REVISION)
	for key: String in ["RevisionLabel", "EstimatedDurationMs", "Redirects"]:
		assert_bool(sequel.has(key)).is_false()
	# The default aftercare stays behind.
	assert_str(str(sequel["FinishNode"])).is_equal("")
	assert_bool(sequel["AllowFinish"]).is_false()
	# This journey's settings carry over.
	assert_str(str(sequel["Author"])).is_equal("Ada")
	assert_array(sequel["Tags"]).is_equal(["story"])


# The builder opens on the canvas origin: the new journey's START is moved to where a journey built from
# scratch has it, and everything else on its canvas moves by the same step, so the layout looks the same.
func test_the_new_journeys_canvas_moves_so_it_opens_on_its_start() -> void:
	var journey: Dictionary = _journey()
	journey["MapBackdrops"] = [{"Image": "map_1.png", "X": 300.0, "Y": -40.0, "Scale": 1.0}]
	var sequel: Dictionary = JourneySplit.sequel_journey(
		journey, SELECTION, PICKED_NOTES, _plan(), "n_arena", "j_two", "Denizen 2"
	)
	# n_arena was at (400, 0).
	var step: Vector2 = GraphLayout.snap(
		Vector2(-GraphView.NODE_WIDTH * 0.5, 0.0) - Vector2(400.0, 0.0)
	)
	var nodes: Dictionary = _nodes_of(sequel)
	assert_array(nodes["n_arena"]["pos"]).is_equal([400.0 + step.x, 0.0 + step.y])
	assert_array(nodes["n_bridge"]["pos"]).is_equal([400.0 + step.x, 200.0 + step.y])
	assert_array(nodes["n_castle"]["pos"]).is_equal([700.0 + step.x, 100.0 + step.y])
	var picked_note: Dictionary = sequel["Comments"][1]
	assert_array(picked_note["Pos"]).is_equal([500.0 + step.x, 500.0 + step.y])
	var frame: Dictionary = sequel["Groups"][0]
	assert_array(frame["Pos"]).is_equal([380.0 + step.x, -20.0 + step.y])
	var backdrop: Dictionary = sequel["MapBackdrops"][0]
	assert_float(float(backdrop["X"])).is_equal(300.0 + step.x)
	assert_float(float(backdrop["Y"])).is_equal(-40.0 + step.y)
	# This journey keeps its own places.
	var without: Dictionary = _without()
	assert_array(_nodes_of(without)["n_start"]["pos"]).is_equal([0.0, 100.0])


func test_the_new_journey_declares_all_flags_counters_and_items() -> void:
	var sequel: Dictionary = _sequel()
	assert_array(_ids(sequel["Items"])).is_equal(["itm_key", "itm_coin"])
	# Declared, and set undeclared in the part left behind: a finished run's values still arrive.
	assert_array(_ids(sequel["Flags"], "Name")).contains_exactly_in_any_order(
		["spared_the_guard", "met_the_cook"]
	)
	assert_array(_ids(sequel["Counters"], "Name")).contains_exactly_in_any_order(["trust", "grit"])


func test_the_new_journey_takes_only_the_places_cast_and_games_its_nodes_use() -> void:
	var sequel: Dictionary = _sequel()
	assert_array(_ids(sequel["Settings"])).is_equal(["set_yard"])
	assert_array(_ids(sequel["Characters"])).is_equal(["chr_guard"])
	assert_array(sequel["MiniGames"]).is_empty()


func test_the_new_journey_continues_this_one_from_each_hand_off_and_ending() -> void:
	var plan: Dictionary = _plan()
	var link: Dictionary = JourneySequel.parse_link(_sequel(plan))
	assert_str(str(link["id"])).is_equal("j_one")
	assert_str(str(link["name"])).is_equal("Denizen")
	assert_array(link["carry_over"]).is_equal(JourneySequel.CARRY_KINDS)
	assert_bool(link["straight_on"]).is_true()
	# Every other ending doesn't continue.
	assert_bool(JourneySequel.other_endings_of(link)["stop"]).is_true()
	var rows: Array = JourneySequel.start_rows_of(link)
	assert_int(rows.size()).is_equal(3)
	# The row whose node is the new journey's START is kept: it names the ending the run goes on from.
	assert_str(str(rows[0]["ending"])).is_equal(str(plan["hand_offs"][0]["id"]))
	assert_str(str(rows[0]["start"])).is_equal("n_arena")
	assert_str(str(rows[0]["ending_title"])).is_equal(
		"Storyboard — Continues in Denizen 2 — Fight / Choice 3"
	)
	assert_str(str(rows[1]["ending"])).is_equal(str(plan["hand_offs"][1]["id"]))
	assert_str(str(rows[1]["start"])).is_equal("n_bridge")
	assert_str(str(rows[2]["ending"])).is_equal("n_keep")
	assert_str(str(rows[2]["ending_title"])).is_equal("Round — Keep")
	assert_str(str(rows[2]["start"])).is_equal("n_bridge")


# The rows name this journey's endings as it is after the split: a finished run of it continues.
func test_a_finished_run_of_each_hand_off_and_ending_continues() -> void:
	var plan: Dictionary = _plan()
	var link: Dictionary = JourneySequel.parse_link(_sequel(plan))
	var without: Dictionary = _without_from(plan)
	var graph: Dictionary = JourneyGraph.from_json(without)
	var endings: Array = JourneySequel.endings_of(
		{"start": graph["start"], "nodes": graph["nodes"], "minigames": [], "sequel_link": {}}
	)
	var ending_ids: Array = []
	for ending: Dictionary in endings:
		ending_ids.append(str(ending["id"]))
	for row: Dictionary in JourneySequel.start_rows_of(link):
		assert_array(ending_ids).contains([str(row["ending"])])
		assert_bool(JourneySequel.follows(link, {"reached_node": str(row["ending"])})).is_true()
	# The castle was this journey's ending before; now it is the new journey's.
	assert_bool(JourneySequel.follows(link, {"reached_node": "n_castle"})).is_false()


func _without_from(plan: Dictionary) -> Dictionary:
	return JourneySplit.journey_without(_journey(), SELECTION, PICKED_NOTES, plan, "Denizen 2")


func test_the_new_journey_needs_the_build_that_reads_its_link() -> void:
	# Its other endings don't continue, which older builds can't read.
	assert_str(str(_sequel()["MinVersion"])).is_equal(
		JourneyData.JOURNEY_MIN_APP_VERSION_SEQUEL_STOPS
	)
	# Never below this journey's own floor.
	var journey: Dictionary = _journey()
	journey["MinVersion"] = "9.0.0"
	var sequel: Dictionary = JourneySplit.sequel_journey(
		journey, SELECTION, [], _plan(), "n_arena", "j_two", "Denizen 2"
	)
	assert_str(str(sequel["MinVersion"])).is_equal("9.0.0")


func test_building_both_journeys_leaves_the_saved_journey_as_it_was() -> void:
	var journey: Dictionary = _journey()
	var before: String = JSON.stringify(journey)
	var plan: Dictionary = JourneySplit.plan_of(_graph(journey), SELECTION)
	JourneySplit.journey_without(journey, SELECTION, PICKED_NOTES, plan, "Denizen 2")
	JourneySplit.sequel_journey(
		journey, SELECTION, PICKED_NOTES, plan, "n_arena", "j_two", "Denizen 2"
	)
	assert_str(JSON.stringify(journey)).is_equal(before)


# ── Around the split ─────────────────────────────────────────────────────────


func test_an_installed_sequel_that_continues_from_a_moving_ending_is_named() -> void:
	var castle: Dictionary = {
		"id": "n_castle", "title": "Round — Castle", "open_choice": false, "choice_names": []
	}
	var follows_all: Dictionary = _own_link()
	follows_all["name"] = "Denizen"
	var follows_others: Dictionary = JourneySequel.with_other_endings(follows_all, true)
	follows_others = JourneySequel.with_start(follows_others, "n_keep", "Round — Keep", "n_x")
	var losing: Array = (
		JourneySplit
		. sequels_losing_endings(
			[
				{"name": "Epilogue", "sequel_link": follows_all},
				{"name": "Side story", "sequel_link": follows_others},
			],
			[castle]
		)
	)
	assert_int(losing.size()).is_equal(1)
	assert_str(str(losing[0]["name"])).is_equal("Epilogue")
	assert_array(losing[0]["endings"]).is_equal(["Round — Castle"])


func test_only_files_no_longer_named_here_and_held_by_the_new_journey_leave() -> void:
	var copies: Array = []
	for name: String in [
		"content/arena.mp4", "content/shared.mp4", "content/keep.mp4", "media/cover.png"
	]:
		copies.append({"layer": 0, "from": name, "to": name})
	var before: Dictionary = {
		"Nodes":
		[{"data": {"v": "content/arena.mp4", "w": "content/shared.mp4", "k": "content/keep.mp4"}}]
	}
	var after: Dictionary = {
		"Nodes": [{"data": {"w": "content/shared.mp4", "k": "content/keep.mp4"}}]
	}
	var sequel: Dictionary = {
		"Nodes": [{"data": {"v": "content/arena.mp4", "w": "content/shared.mp4"}}]
	}
	assert_array(JourneySplit.files_left_behind(copies, before, after, sequel)).is_equal(
		["content/arena.mp4"]
	)


func test_paths_into_this_journeys_folder_are_pointed_at_the_new_one() -> void:
	var node: Dictionary = {
		"data":
		{
			"video_path": "user://journeys/Denizen/content/a.mp4",
			"lines": [{"image": "user://journeys/Denizen/media/b.png"}]
		},
		"pos": Vector2(1, 2),
	}
	var moved: Dictionary = JourneySplit.repointed(
		node, "user://journeys/Denizen", "user://journeys/Denizen_2"
	)
	assert_str(str(moved["data"]["video_path"])).is_equal("user://journeys/Denizen_2/content/a.mp4")
	assert_str(str(moved["data"]["lines"][0]["image"])).is_equal(
		"user://journeys/Denizen_2/media/b.png"
	)
	assert_that(moved["pos"]).is_equal(Vector2(1, 2))
	# A folder whose name only begins the same is another folder.
	(
		assert_str(
			str(
				JourneySplit.repointed(
					"user://journeys/Denizen_old/x.png", "user://journeys/Denizen", "y"
				)
			)
		)
		. is_equal("user://journeys/Denizen_old/x.png")
	)
