class_name JourneySplit
extends RefCounted

## SPLIT INTO A SEQUEL: nodes the author selected on the builder's canvas become a new journey that
## continues this one. See RENDITION_SERIES_DESIGN.md section 5.2.
##
## Everything here is pure: no file is read or written, and nothing of the builder is touched. It works
## on a graph ({start, nodes}, the builder's or one read from journey.json) and on a journey's saved
## journey.json. The builder saves the journey first, then builds both journeys from the file it just
## saved, with one plan (plan_of) for both: the new journey (sequel_journey) and this journey without the
## moved nodes (journey_without).
##
## What the split does to the edges that lead into the selection from the nodes left behind:
## - a fork choice now leads to a HAND-OFF CARD in this journey, a storyboard titled
##   "Continues in <new journey> — <choice>", which ends the run. Two choices of one fork into the same
##   node share one card;
## - any other edge is removed, and the node it came from ends the run.
## The new journey continues from each of those endings, at the node the edge led to, and from no other
## ending of this journey.

# Why a selection can't be split (check).
const REFUSED_NOTHING_SELECTED: String = "nothing_selected"
const REFUSED_HOLDS_START: String = "holds_start"
const REFUSED_HOLDS_DEFAULT_AFTERCARE: String = "holds_default_aftercare"
const REFUSED_LEADS_BACK: String = "leads_back"
const REFUSED_LOOP_CUT: String = "loop_cut"
const REFUSED_AFTERCARE_CUT: String = "aftercare_cut"
const REFUSED_OWN_STARTS_FROM: String = "own_starts_from"

# Why a whole journey can't be split (can_split_journey).
const REFUSED_LOCKED: String = "locked"
const REFUSED_RENDITION: String = "rendition"
const REFUSED_OLD_FORMAT: String = "old_format"

# A hand-off card is put where the node it stands in for was; several for one node go one under another.
const HAND_OFF_SPACING: Vector2 = Vector2(0.0, 140.0)

# ── Can it be split? ─────────────────────────────────────────────────────────


# Why the journey whose saved journey.json is `journey_data` can't be split at all, or "" when it can. A
# locked journey can't be edited, an old rendition is retired, and a journey in the old tree format has
# to be saved once in the builder first.
static func can_split_journey(journey_data: Dictionary) -> String:
	if (
		bool(journey_data.get(JourneySeal.LOCKED_MARK, false))
		or JourneySeal.is_sealed(journey_data)
	):
		return REFUSED_LOCKED
	if JourneyRendition.is_rendition(journey_data):
		return REFUSED_RENDITION
	if not JourneyGraph.is_graph_json(journey_data):
		return REFUSED_OLD_FORMAT
	return ""


# Why the nodes `selection` (ids) of `graph` can't be split off, as [{why, node, other}]: `node` is the
# node that causes it, `other` the node on the far side of the cut (or, for REFUSED_OWN_STARTS_FROM, the
# name of the STARTS FROM row); "" when there is none. Empty when the selection can be split.
# `default_aftercare` is the journey's default aftercare node ("" for none), and `own_link` the journey's
# own sequel link (JourneySequel), for a journey that continues another one itself.
static func check(
	graph: Dictionary, selection: Array, default_aftercare: String, own_link: Dictionary
) -> Array:
	var nodes: Dictionary = graph.get("nodes", {})
	var selected: Dictionary = selected_set(graph, selection)
	if selected.is_empty():
		return [_refusal(REFUSED_NOTHING_SELECTED, "", "")]
	var refusals: Array = []
	var start: String = str(graph.get("start", ""))
	if selected.has(start):
		refusals.append(_refusal(REFUSED_HOLDS_START, start, ""))
	if default_aftercare != "" and selected.has(default_aftercare):
		refusals.append(_refusal(REFUSED_HOLDS_DEFAULT_AFTERCARE, default_aftercare, ""))
	# Nodes only "I came" plays: those of an aftercare sequence the journey itself never reaches.
	var aftercare: Dictionary = JourneyGraph.aftercare_ids(graph, default_aftercare)
	var played_by_the_journey: Dictionary = JourneyGraph.journey_ids(
		graph, JourneySequel.continued_start_nodes(own_link)
	)
	for id: String in played_by_the_journey:
		aftercare.erase(id)
	for id: String in nodes:
		var node: Dictionary = nodes[id]
		var inside: bool = selected.has(id)
		for edge: Variant in _as_array(node.get("out")):
			var leads_to: String = _edge_target(edge)
			if not nodes.has(leads_to) or selected.has(leads_to) == inside:
				continue
			if inside:
				# A sequel can't come back into the journey it continues.
				refusals.append(_refusal(REFUSED_LEADS_BACK, id, leads_to))
			elif aftercare.has(id):
				# Aftercare is where a run ends: it can't hand a run over to a sequel.
				refusals.append(_refusal(REFUSED_AFTERCARE_CUT, id, leads_to))
		# The end of a loop names the node it goes back to in its own data, not by an edge.
		var loops_to: String = str(_as_dictionary(node.get("data")).get("loop_to", ""))
		if nodes.has(loops_to) and selected.has(loops_to) != inside:
			refusals.append(_refusal(REFUSED_LOOP_CUT, id, loops_to))
		var aftercare_to: String = JourneyGraph.aftercare_of(graph, id)
		if nodes.has(aftercare_to) and selected.has(aftercare_to) != inside:
			refusals.append(_refusal(REFUSED_AFTERCARE_CUT, id, aftercare_to))
	# A journey that is a sequel itself begins continued runs at nodes its own STARTS FROM names: those
	# have to stay in it.
	for row: Dictionary in JourneySequel.start_rows_of(own_link):
		if selected.has(str(row["start"])):
			refusals.append(
				_refusal(REFUSED_OWN_STARTS_FROM, str(row["start"]), JourneySequel.row_label(row))
			)
	var other_endings_start: String = str(JourneySequel.other_endings_of(own_link)["start"])
	if selected.has(other_endings_start):
		refusals.append(
			_refusal(REFUSED_OWN_STARTS_FROM, other_endings_start, _bottom_row_name_of(own_link))
		)
	return refusals


static func _refusal(why: String, node: String, other: String) -> Dictionary:
	return {"why": why, "node": node, "other": other}


# What the builder calls the STARTS FROM row for every ending with no row of its own: "All endings" while
# no ending is listed, "Every other ending" once one is.
static func _bottom_row_name_of(link: Dictionary) -> String:
	if (
		JourneySequel.start_rows_of(link).is_empty()
		and JourneySequel.endings_not_followed(link).is_empty()
	):
		return "All endings"
	return "Every other ending"


# The refusals as rows for the builder's list of problems (its save-error rows: {cause, item, detail,
# hint, node_id}), one per refusal, each naming its node so a click goes to it. `nodes` and `minigames`
# are the journey's, for the nodes' names.
static func refusal_rows(refusals: Array, nodes: Dictionary, minigames: Array) -> Array:
	var rows: Array = []
	for refusal: Dictionary in refusals:
		var node: String = str(refusal["node"])
		var other: String = str(refusal["other"])
		var other_label: String = JourneyData.graph_node_label(nodes, other, minigames)
		var detail: String = ""
		var hint: String = ""
		match str(refusal["why"]):
			REFUSED_NOTHING_SELECTED:
				detail = "No node is selected."
				hint = "Select the nodes to move into the new journey, then split again."
			REFUSED_HOLDS_START:
				detail = "This is the journey's START, and it has to stay in this journey."
				hint = "Leave it out of the selection."
			REFUSED_HOLDS_DEFAULT_AFTERCARE:
				detail = "This is the journey's default aftercare, and it has to stay in this journey."
				hint = "Leave it out of the selection."
			REFUSED_LEADS_BACK:
				detail = (
					"It leads to %s, which stays in this journey. The new journey can't lead back into this one."
					% other_label
				)
				hint = "Add %s to the selection, or connect this node elsewhere." % other_label
			REFUSED_LOOP_CUT:
				detail = (
					"Its loop goes back to %s, on the other side of the cut. A loop can't be cut in two."
					% other_label
				)
				hint = "Select both loop markers and everything between them, or neither."
			REFUSED_AFTERCARE_CUT:
				detail = (
					"Its aftercare link to %s crosses the cut. A round and its aftercare stay together."
					% other_label
				)
				hint = "Select the round and its whole aftercare sequence, or neither."
			REFUSED_OWN_STARTS_FROM:
				detail = (
					'This journey continues another one, and its STARTS FROM row "%s" begins here. Moving this node would leave that row with no node.'
					% other
				)
				hint = "Pick another node for that row under ⏭ CONTINUES FROM, or leave this node out."
		var row: Dictionary = {
			"cause": str(refusal["why"]),
			"item":
			"Selection" if node == "" else JourneyData.graph_node_label(nodes, node, minigames),
			"detail": detail,
			"hint": hint,
		}
		if node != "":
			row["node_id"] = node
		rows.append(row)
	return rows


# ── What a split makes ───────────────────────────────────────────────────────


# The ids of `selection` that are nodes of `graph`, as a set.
static func selected_set(graph: Dictionary, selection: Array) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var selected: Dictionary = {}
	for id: Variant in selection:
		if nodes.has(str(id)):
			selected[str(id)] = true
	return selected


# What splitting `selection` off `graph` makes, worked out once and used for both journeys (check first):
#   moving        the selected nodes' ids, in the graph's order
#   entries       the selected nodes an edge from a node left behind leads to, in the graph's order
#   hand_offs     [{id, fork, entry, choices, choice_names}]: one hand-off card per fork and node it
#                 leads into. `id` is the card's new node id, `choices` the fork's choices (places in its
#                 out-edges) that now lead to it, `choice_names` what they are called
#   endings       [{node, entry}]: a node left behind that is not a fork, whose edge into the selection
#                 (to `entry`) is removed, so it ends the run
#   start_choices the nodes the new journey's START can be: the entries, or with none (nothing leads into
#                 the selection) the selected nodes no other selected node leads to. The first is the
#                 default; with exactly one there is nothing to pick.
static func plan_of(graph: Dictionary, selection: Array) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var selected: Dictionary = selected_set(graph, selection)
	var entered: Dictionary = {}
	var led_to_from_inside: Dictionary = {}
	var hand_offs: Array = []
	var hand_off_of: Dictionary = {}  # fork + entry → its place in hand_offs
	var endings: Array = []
	var taken_ids: Dictionary = nodes.duplicate()  # every id in use, so a card's new id is free
	for id: String in nodes:
		var node: Dictionary = nodes[id]
		var out: Array = _as_array(node.get("out"))
		if selected.has(id):
			for edge: Variant in out:
				led_to_from_inside[_edge_target(edge)] = true
			continue
		if str(node.get("type", "")) != JourneyGraph.FORK_TYPE:
			# Any other node moves along its first edge only (GameState.Advance).
			var next: String = _edge_target(out[0]) if not out.is_empty() else ""
			if selected.has(next):
				entered[next] = true
				endings.append({"node": id, "entry": next})
			continue
		for index: int in out.size():
			var entry: String = _edge_target(out[index])
			if not selected.has(entry):
				continue
			entered[entry] = true
			var key: String = JSON.stringify([id, entry])
			if not hand_off_of.has(key):
				hand_off_of[key] = hand_offs.size()
				var card_id: String = _free_node_id(taken_ids)
				(
					hand_offs
					. append(
						{
							"id": card_id,
							"fork": id,
							"entry": entry,
							"choices": [],
							"choice_names": [],
						}
					)
				)
			var hand_off: Dictionary = hand_offs[int(hand_off_of[key])]
			(hand_off["choices"] as Array).append(index)
			(hand_off["choice_names"] as Array).append(_choice_name(out[index], index))
	var moving: Array = []
	var entries: Array = []
	var roots: Array = []
	for id: String in nodes:
		if not selected.has(id):
			continue
		moving.append(id)
		if entered.has(id):
			entries.append(id)
		if not led_to_from_inside.has(id):
			roots.append(id)
	return {
		"moving": moving,
		"entries": entries,
		"hand_offs": hand_offs,
		"endings": endings,
		"start_choices": entries if not entries.is_empty() else roots,
	}


static func _free_node_id(taken_ids: Dictionary) -> String:
	var id: String = JourneyData.new_node_id()
	while taken_ids.has(id):
		id = JourneyData.new_node_id()
	taken_ids[id] = true
	return id


# A fork choice's name, or "Choice <n>" as the builder's audit calls an unnamed one.
static func _choice_name(edge: Variant, index: int) -> String:
	var name: String = str(_as_dictionary(edge).get("name", "")).strip_edges()
	return name if name != "" else "Choice %d" % (index + 1)


# The title of a hand-off card: "Continues in <new journey> — <choice>", or the choices' names joined with
# " / " when two choices of one fork share the card.
static func hand_off_title(new_name: String, choice_names: Array) -> String:
	return (
		"Continues in %s — %s"
		% [new_name.strip_edges(), " / ".join(PackedStringArray(choice_names))]
	)


# The name the split dialog offers for the new journey: "<name> — Part 2", or the next part's number for a
# name that already ends in "Part <n>".
static func default_name(journey_name: String) -> String:
	var name: String = journey_name.strip_edges()
	var numbered: RegExMatch = RegEx.create_from_string("^(.*\\bPart )(\\d+)$").search(name)
	if numbered != null:
		return "%s%d" % [numbered.get_string(1), int(numbered.get_string(2)) + 1]
	return "%s — Part 2" % name if name != "" else "Part 2"


# How the split dialog lists a hand-off: "Fork — Escape → Supporter branch".
static func describe_hand_off(hand_off: Dictionary, nodes: Dictionary, minigames: Array) -> String:
	return (
		"%s → %s"
		% [
			JourneyData.graph_node_label(nodes, str(hand_off["fork"]), minigames),
			" / ".join(PackedStringArray(hand_off["choice_names"])),
		]
	)


# The hand-off cards a plan adds to this journey, {card id: node}, each a storyboard with one line that
# ends the run. Every card's title is its own: a title two cards would share gets " (2)", " (3)"... so a
# sequel's STARTS FROM can still find a card by its name when an update of this journey makes it again
# (RENDITION_SERIES_DESIGN.md section 8, R1). `graph` is the journey before the split, for where the cards
# go: each where the node it stands in for was.
static func hand_off_cards(plan: Dictionary, new_name: String, graph: Dictionary) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var cards: Dictionary = {}
	var titles_used: Dictionary = {}
	var cards_at_entry: Dictionary = {}  # entry → cards placed for it so far
	for hand_off: Dictionary in plan.get("hand_offs", []):
		var title: String = hand_off_title(new_name, hand_off["choice_names"])
		var repeat: int = 1
		var distinct_title: String = title
		while titles_used.has(distinct_title):
			repeat += 1
			distinct_title = "%s (%d)" % [title, repeat]
		titles_used[distinct_title] = true
		var entry: String = str(hand_off["entry"])
		var placed_before: int = int(cards_at_entry.get(entry, 0))
		cards_at_entry[entry] = placed_before + 1
		var spot: Vector2 = _spot_of(nodes, entry, str(hand_off["fork"]))
		cards[str(hand_off["id"])] = _hand_off_card(
			distinct_title, new_name, spot + HAND_OFF_SPACING * float(placed_before)
		)
	return cards


static func _hand_off_card(title: String, new_name: String, position: Vector2) -> Dictionary:
	var data: Dictionary = JourneyData.new_item("storyboard")
	data["name"] = title
	data["lines"] = [
		{"speaker": "", "text": "Continues in %s." % new_name.strip_edges(), "image": ""}
	]
	return {
		"type": "storyboard",
		"data": JourneyData.coerce_node_save_data("storyboard", data),
		"out": [],
		"pos": position,
	}


# Where a hand-off card goes: where the entry node was, else under its fork, else at the origin.
static func _spot_of(nodes: Dictionary, entry: String, fork: String) -> Vector2:
	var entry_node: Dictionary = _as_dictionary(nodes.get(entry))
	if entry_node.get("pos") is Vector2:
		return entry_node["pos"]
	var fork_node: Dictionary = _as_dictionary(nodes.get(fork))
	if fork_node.get("pos") is Vector2:
		return (fork_node["pos"] as Vector2) + HAND_OFF_SPACING
	return Vector2.ZERO


# This journey after the split: its saved journey.json `journey_data` without the selected nodes, with
# the plan's hand-off cards in their place and its other edges into the selection removed. Builder notes
# moving to the new journey (overlay_split) are taken out too. Everything else is kept as saved.
static func journey_without(
	journey_data: Dictionary,
	selection: Array,
	moving_notes: Array,
	plan: Dictionary,
	new_name: String,
	moving_groups: Array = []
) -> Dictionary:
	var journey: Dictionary = journey_data.duplicate(true)
	var graph: Dictionary = JourneyGraph.from_json(journey_data.duplicate(true))
	var nodes: Dictionary = graph["nodes"]
	var selected: Dictionary = selected_set(graph, selection)
	var cards: Dictionary = hand_off_cards(plan, new_name, graph)
	var overlay: Dictionary = overlay_split(
		journey_data, graph, selected, moving_notes, moving_groups
	)
	for hand_off: Dictionary in plan.get("hand_offs", []):
		var fork_out: Array = _as_array(_as_dictionary(nodes.get(str(hand_off["fork"]))).get("out"))
		for index: Variant in hand_off["choices"]:
			if int(index) < fork_out.size() and fork_out[int(index)] is Dictionary:
				(fork_out[int(index)] as Dictionary)["to"] = str(hand_off["id"])
	# Every other edge into the selection goes: a plan's ending's, which made it lead on, and any a run
	# never takes (a node that is not a fork moves along its first edge only).
	for id: String in nodes:
		var node: Dictionary = nodes[id]
		if selected.has(id) or str(node.get("type", "")) == JourneyGraph.FORK_TYPE:
			continue
		node["out"] = _as_array(node.get("out")).filter(
			func(edge: Variant) -> bool: return not selected.has(_edge_target(edge))
		)
	for id: String in selected:
		nodes.erase(id)
	for card_id: String in cards:
		nodes[card_id] = cards[card_id]
	journey.merge(JourneyGraph.to_json(graph), true)
	journey["Comments"] = overlay["kept_comments"]
	journey["Groups"] = overlay["kept_groups"]
	return journey


# The new journey: the selected nodes of this journey's saved journey.json `journey_data`, as a journey
# of their own that continues this one. It keeps this journey's look, settings and difficulty, declares
# all of its flags, counters and items (used or not, so state a middle part never touches still reaches
# the part after it, and every flag or counter either part uses undeclared), and of its places, cast and
# mini-games the ones the moved nodes use. ⏭ CONTINUES FROM is this journey, with every kind of carry-over
# and GO STRAIGHT ON; it continues from each hand-off card and each ending the plan makes, at the node it
# led to, and from no other ending.
# `start` is its START (one of the plan's start_choices), `new_id` its JourneyId (JourneyData
# .new_journey_id), `new_name` its name. `moving_notes` are the places in this journey's Comments of the
# unpinned notes that go with the nodes, `moving_groups` the places in its Groups of the group frames picked
# with them.
static func sequel_journey(
	journey_data: Dictionary,
	selection: Array,
	moving_notes: Array,
	plan: Dictionary,
	start: String,
	new_id: String,
	new_name: String,
	moving_groups: Array = []
) -> Dictionary:
	var journey: Dictionary = journey_data.duplicate(true)
	RenditionConverter._give_a_counter_registry(journey)
	var graph: Dictionary = JourneyGraph.from_json(journey_data.duplicate(true))
	var selected: Dictionary = selected_set(graph, selection)
	var own_nodes: Dictionary = {}
	for id: String in graph["nodes"]:
		if selected.has(id):
			own_nodes[id] = graph["nodes"][id]
	var own_graph: Dictionary = {"start": start, "nodes": own_nodes}
	journey.merge(JourneyGraph.to_json(own_graph), true)

	# Flags, counters and items: all of them. Places, cast and mini-games: the ones the nodes use.
	RenditionConverter._declare_what_is_used_undeclared(journey, [graph])
	for list_key: String in RenditionConverter.LISTS_TAKEN_BY_USE:
		journey[list_key] = []
	RenditionConverter._keep_what_is_used(journey, journey_data, {})

	var overlay: Dictionary = overlay_split(
		journey_data, graph, selected, moving_notes, moving_groups
	)
	journey["Comments"] = overlay["moved_comments"]
	journey["Groups"] = overlay["moved_groups"]
	journey["Name"] = new_name.strip_edges()
	# The default aftercare stays in this journey (check refuses to move it).
	journey["FinishNode"] = ""
	journey["AllowFinish"] = false
	journey.erase("Redirects")

	var link: Dictionary = link_to(journey_data, plan, graph, new_name)
	JourneySequel.write_link(journey, link)
	var minigames: Array = _as_array(journey_data.get("MiniGames"))
	var floor_of_content: String = JourneyData.content_min_version(
		false,
		JourneyData.graph_has_minigames(own_graph),
		JourneyData.graph_needs_newer_build(own_graph, minigames),
		JourneyData.graph_places_a_game_of(own_graph, minigames, MiniGameLibrary.KINDS_FROM_1_0_0),
		JourneySequel.begins_beyond_start(link, own_graph),
		JourneySequel.leaves_out_endings(link),
		LoopRules.graph_needs_1_0_0(own_graph)
	)
	RenditionConverter._make_a_new_journey(journey, new_id)
	# This journey's own floor covers what only its save could tell, such as video kept in a codec older
	# builds can't play; the new journey's content and link can only raise it.
	var min_version: String = RenditionConverter._newer_version(
		str(journey_data.get("MinVersion", "")), floor_of_content
	)
	journey["MinVersion"] = (
		min_version if min_version != "" else JourneyData.JOURNEY_MIN_APP_VERSION
	)
	_move_start_to_the_opening_view(journey, start)
	return journey


# The builder opens looking at the canvas origin, with a journey's START at the top centre when it was built
# from scratch (GraphView._center_initial_view). The moved nodes keep the places they had in this journey,
# often far from there, so the new journey would open on empty canvas. Its nodes, notes, group frames and
# map backdrops all move by one step, kept on the snap grid, so its START sits where a new journey's does.
static func _move_start_to_the_opening_view(journey: Dictionary, start: String) -> void:
	var start_place: Vector2 = Vector2.INF
	for node: Variant in _as_array(journey.get("Nodes")):
		if str(_as_dictionary(node).get("id", "")) == start:
			start_place = _place_in(_as_dictionary(node), "pos")
	if start_place == Vector2.INF:
		return
	var top_centre_start: Vector2 = Vector2(-GraphView.NODE_WIDTH * 0.5, 0.0)
	var step: Vector2 = GraphLayout.snap(top_centre_start - start_place)
	if step == Vector2.ZERO:
		return
	for node: Variant in _as_array(journey.get("Nodes")):
		_move_place(_as_dictionary(node), "pos", step)
	for key: String in ["Comments", "Groups"]:
		for entry: Variant in _as_array(journey.get(key)):
			_move_place(_as_dictionary(entry), "Pos", step)
	for backdrop: Variant in _as_array(journey.get("MapBackdrops")):
		var layer: Dictionary = _as_dictionary(backdrop)
		if layer.has("X") and layer.has("Y"):
			layer["X"] = float(layer["X"]) + step.x
			layer["Y"] = float(layer["Y"]) + step.y


# The [x, y] place under `key` in a saved entry, or Vector2.INF when it has none.
static func _place_in(entry: Dictionary, key: String) -> Vector2:
	var place: Array = _as_array(entry.get(key))
	if place.size() < 2:
		return Vector2.INF
	return Vector2(float(place[0]), float(place[1]))


static func _move_place(entry: Dictionary, key: String, step: Vector2) -> void:
	var place: Vector2 = _place_in(entry, key)
	if place != Vector2.INF:
		entry[key] = [place.x + step.x, place.y + step.y]


# The new journey's link to this one (JourneySequel's link): every kind of carry-over, GO STRAIGHT ON, a
# STARTS FROM row from each hand-off card and each ending the plan makes to the node it led to, and every
# other ending "doesn't continue". `journey_data` is this journey's saved journey.json, `graph` its graph
# before the split.
static func link_to(
	journey_data: Dictionary, plan: Dictionary, graph: Dictionary, new_name: String
) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var minigames: Array = _as_array(journey_data.get("MiniGames"))
	var cards: Dictionary = hand_off_cards(plan, new_name, graph)
	var link: Dictionary = JourneySequel.no_link()
	link["id"] = str(journey_data.get("JourneyId", ""))
	link["name"] = str(journey_data.get("Name", ""))
	link["carry_over"] = JourneySequel.CARRY_KINDS.duplicate()
	link["straight_on"] = true
	# Each row's ending is named as the builder names an ending it lists (JourneySequel.endings_of), so a
	# finished run's record of it matches the row by name too.
	for hand_off: Dictionary in plan.get("hand_offs", []):
		var card_id: String = str(hand_off["id"])
		link = JourneySequel.with_start(
			link,
			card_id,
			JourneyData.graph_node_label(cards, card_id, minigames),
			str(hand_off["entry"])
		)
	for ending: Dictionary in plan.get("endings", []):
		var ending_id: String = str(ending["node"])
		link = JourneySequel.with_start(
			link,
			ending_id,
			JourneyData.graph_node_label(nodes, ending_id, minigames),
			str(ending["entry"])
		)
	return JourneySequel.with_other_endings(link, true)


# The builder notes of `journey_data` (its saved Comments and Groups, as on disk) divided between the two
# journeys: {kept_comments, moved_comments, kept_groups, moved_groups}.
# - A note pinned to a node goes where its node goes. An unpinned note goes with the new journey when its
#   place in Comments is one of `moving_notes` (the notes selected on the canvas with the nodes).
# - A group frame goes with the new journey when its place in Groups is one of `moving_groups` (the groups
#   picked on the canvas with the nodes), or when every node it holds is selected, and it holds one at
#   least: a collapsed frame's members, an expanded frame's nodes whose middle is inside it (as the builder
#   counts them). A collapsed frame keeps only the nodes and frames of its own journey among those it
#   pushed down, the frames re-numbered.
# `graph` is the journey's graph before the split, `selected` the selection as a set.
static func overlay_split(
	journey_data: Dictionary,
	graph: Dictionary,
	selected: Dictionary,
	moving_notes: Array,
	moving_groups: Array = []
) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var notes_picked: Dictionary = {}
	for place: Variant in moving_notes:
		notes_picked[int(place)] = true
	var kept_comments: Array = []
	var moved_comments: Array = []
	var comments: Array = _as_array(journey_data.get("Comments"))
	for place: int in comments.size():
		var note: Variant = comments[place]
		var pinned_to: String = str(_as_dictionary(note).get("NodeId", ""))
		var moves: bool = (
			selected.has(pinned_to) if nodes.has(pinned_to) else notes_picked.has(place)
		)
		(moved_comments if moves else kept_comments).append(_copy_of(note))

	var groups: Array = _as_array(journey_data.get("Groups"))
	var groups_picked: Dictionary = {}
	for place: Variant in moving_groups:
		groups_picked[int(place)] = true
	var group_moves: Array = []
	for place: int in groups.size():
		var members: Array = _members_of_group(_as_dictionary(groups[place]), nodes)
		group_moves.append(
			(
				groups_picked.has(place)
				or (
					not members.is_empty()
					and members.all(func(id: String) -> bool: return selected.has(id))
				)
			)
		)
	var place_in_kept: Dictionary = {}
	var place_in_moved: Dictionary = {}
	for place: int in groups.size():
		if bool(group_moves[place]):
			place_in_moved[place] = place_in_moved.size()
		else:
			place_in_kept[place] = place_in_kept.size()
	var kept_groups: Array = []
	var moved_groups: Array = []
	for place: int in groups.size():
		var moves: bool = bool(group_moves[place])
		var group: Variant = _copy_of(groups[place])
		if group is Dictionary:
			_keep_own_pushed_down(
				group, nodes, selected, moves, place_in_moved if moves else place_in_kept
			)
		(moved_groups if moves else kept_groups).append(group)
	return {
		"kept_comments": kept_comments,
		"moved_comments": moved_comments,
		"kept_groups": kept_groups,
		"moved_groups": moved_groups,
	}


# The nodes a saved group frame holds: a collapsed frame's Members, else the nodes whose middle is inside
# its rectangle (JourneyBuilder._frame_members).
static func _members_of_group(group: Dictionary, nodes: Dictionary) -> Array:
	if bool(group.get("Collapsed", false)):
		var members: Array = []
		for id: Variant in _as_array(group.get("Members")):
			if nodes.has(str(id)):
				members.append(str(id))
		return members
	var place: Array = _as_array(group.get("Pos"))
	var size: Array = _as_array(group.get("Size"))
	if place.size() < 2 or size.size() < 2:
		return []
	var rect: Rect2 = Rect2(float(place[0]), float(place[1]), float(size[0]), float(size[1]))
	var half_node: Vector2 = Vector2(GraphView.NODE_WIDTH, GraphView.NODE_HEIGHT) * 0.5
	var inside: Array = []
	for id: String in nodes:
		var node_place: Variant = _as_dictionary(nodes[id]).get("pos", Vector2.ZERO)
		if node_place is Vector2 and rect.has_point((node_place as Vector2) + half_node):
			inside.append(id)
	return inside


# A collapsed frame keeps, of the nodes and frames it pushed down, only those of its own journey
# (`moves`: the new journey's), with each frame's place re-numbered by `new_place` {old place: new}.
static func _keep_own_pushed_down(
	group: Dictionary, nodes: Dictionary, selected: Dictionary, moves: bool, new_place: Dictionary
) -> void:
	for key: String in ["Members", "ShiftIds"]:
		if not group.has(key):
			continue
		var own: Array = []
		for id: Variant in _as_array(group[key]):
			if nodes.has(str(id)) and selected.has(str(id)) == moves:
				own.append(str(id))
		group[key] = own
	if group.has("FrameShiftIdxs"):
		var places: Array = []
		for place: Variant in _as_array(group["FrameShiftIdxs"]):
			if new_place.has(int(place)):
				places.append(new_place[int(place)])
		group["FrameShiftIdxs"] = places


# ── Around the split ─────────────────────────────────────────────────────────


# The installed sequels of this journey that continue from an ending moving into the new journey, as
# [{name, endings}]: each sequel's name and the names of the endings it loses (it would no longer find
# them in this journey). `sequels` are [{name, sequel_link}]; `moving_endings` are the entries of
# JourneySequel.endings_of for this journey whose node is selected.
static func sequels_losing_endings(sequels: Array, moving_endings: Array) -> Array:
	var losing: Array = []
	for sequel: Dictionary in sequels:
		var link: Dictionary = _as_dictionary(sequel.get("sequel_link"))
		var lost: Array = []
		for ending: Dictionary in moving_endings:
			if JourneySequel.follows(link, {"reached_node": str(ending.get("id", ""))}):
				lost.append(JourneySequel.label_of_ending(ending))
		if not lost.is_empty():
			losing.append({"name": str(sequel.get("name", "")), "endings": lost})
	return losing


# The files in this journey's folder that only the moved nodes named, to take out of it once the new
# journey holds them: named by the journey as it was saved (`journey_before`), not by the journey after the
# split, and copied into the new journey (`sequel`). Without this a release of this journey, which packs its
# whole folder, would carry the new journey's media. `copies` are the folder's files as
# RenditionConverter.plan_files lists them ({from, to}, `to` relative to the folder).
static func files_left_behind(
	copies: Array, journey_before: Dictionary, journey_after: Dictionary, sequel: Dictionary
) -> Array:
	var still_named: Dictionary = _names_of(
		RenditionConverter.copies_a_journey_names(copies, journey_after)
	)
	var in_the_sequel: Dictionary = _names_of(
		RenditionConverter.copies_a_journey_names(copies, sequel)
	)
	var removable: Array = []
	for copy: Dictionary in RenditionConverter.copies_a_journey_names(copies, journey_before):
		var name: String = str(copy["to"])
		if not still_named.has(name) and in_the_sequel.has(name):
			removable.append(name)
	return removable


static func _names_of(copies: Array) -> Dictionary:
	var names: Dictionary = {}
	for copy: Dictionary in copies:
		names[str(copy["to"])] = true
	return names


# `value` with every text that is a path into the folder `from_folder` pointed at the same file in
# `to_folder`. A split moves files the moved nodes named into the new journey; the builder's undo step
# that puts the nodes back finds them there.
static func repointed(value: Variant, from_folder: String, to_folder: String) -> Variant:
	var prefix: String = from_folder.trim_suffix("/") + "/"
	if value is String:
		var text: String = value
		if text.begins_with(prefix):
			return to_folder.trim_suffix("/") + "/" + text.substr(prefix.length())
		return text
	if value is Array:
		var items: Array = []
		for item: Variant in value:
			items.append(repointed(item, from_folder, to_folder))
		return items
	if value is Dictionary:
		var entries: Dictionary = {}
		for key: Variant in value:
			entries[key] = repointed((value as Dictionary)[key], from_folder, to_folder)
		return entries
	return value


# ── Shared ───────────────────────────────────────────────────────────────────


static func _edge_target(edge: Variant) -> String:
	return str((edge as Dictionary).get("to", "")) if edge is Dictionary else ""


static func _copy_of(value: Variant) -> Variant:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value


static func _as_array(value: Variant) -> Array:
	return value if value is Array else []


static func _as_dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}
