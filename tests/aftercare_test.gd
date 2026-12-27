extends GdUnitTestSuite

# Per-round aftercare: a round's own "I came" target (JourneyGraph.AFTERCARE_KEY), beside the journey's
# default aftercare. Covers the validation that keeps aftercare off the main journey, the journey.json
# round-trip, and the hold text. Pure graph rules. (journey_compose_test covers the links an old
# rendition adds.)


func _n(type: String, outs: Array, aftercare: String = "") -> Dictionary:
	var out: Array = []
	for t: String in outs:
		out.append({"to": t})
	var n: Dictionary = {"type": type, "data": {}, "out": out}
	if aftercare != "":
		n[JourneyGraph.AFTERCARE_KEY] = aftercare
	return n


# start → a → boss → b (end). The boss links its own aftercare chain care1 → care2; "soft" is an
# unlinked aftercare storyboard used as the journey default in some tests.
func _journey() -> Dictionary:
	return {
		"start": "a",
		"nodes":
		{
			"a": _n("round", ["boss"]),
			"boss": _n("round", ["b"], "care1"),
			"b": _n("round", []),
			"care1": _n("storyboard", ["care2"]),
			"care2": _n("round", []),
			"soft": _n("storyboard", []),
		},
	}


func _kinds(graph: Dictionary, finish_id: String = "") -> Array:
	var kinds: Array = []
	for i: Dictionary in JourneyGraph.validate_graph(graph, finish_id):
		kinds.append(str(i["kind"]))
	return kinds


func _issues_of(graph: Dictionary, kind: String, finish_id: String = "") -> Array:
	return JourneyGraph.validate_graph(graph, finish_id).filter(
		func(i: Dictionary) -> bool: return str(i["kind"]) == kind
	)


# ── Queries ──────────────────────────────────────────────────────────────────


# Cut a round and paste it: it was moved, so it keeps its aftercare link.
func test_a_cut_round_keeps_its_aftercare() -> void:
	var pasted: Dictionary = {"boss": "boss_copy", "care1": "care1_copy"}
	var only_the_round: Dictionary = {"boss": "boss_copy"}
	var aftercare_left_behind: Dictionary = {"care1": _n("round", [])}
	# Cut together with its aftercare round: the link follows to the pasted aftercare.
	assert_str(JourneyGraph.pasted_aftercare_link("care1", pasted, {}, true)).is_equal("care1_copy")
	# Cut on its own: it keeps the aftercare that stayed in the journey.
	(
		assert_str(
			JourneyGraph.pasted_aftercare_link("care1", only_the_round, aftercare_left_behind, true)
		)
		. is_equal("care1")
	)
	# Cut on its own, and the aftercare deleted since: nothing to link to.
	assert_str(JourneyGraph.pasted_aftercare_link("care1", only_the_round, {}, true)).is_empty()
	assert_str(JourneyGraph.pasted_aftercare_link("", pasted, {}, true)).is_empty()


# Copy a round and paste it: a copy starts unlinked, unless its aftercare was copied with it.
func test_a_copied_round_links_only_to_aftercare_copied_with_it() -> void:
	var pasted: Dictionary = {"boss": "boss_copy", "care1": "care1_copy"}
	var only_the_round: Dictionary = {"boss": "boss_copy"}
	var original_still_there: Dictionary = {"care1": _n("round", [])}
	# Copied together with its aftercare: the pair works, the copy links to the copied aftercare.
	(
		assert_str(JourneyGraph.pasted_aftercare_link("care1", pasted, original_still_there, false))
		. is_equal("care1_copy")
	)
	# Copied on its own: unlinked, though the original's aftercare is still there.
	(
		assert_str(
			JourneyGraph.pasted_aftercare_link("care1", only_the_round, original_still_there, false)
		)
		. is_empty()
	)


func test_a_round_a_storyboard_or_a_silent_fork_can_begin_aftercare() -> void:
	assert_bool(JourneyGraph.can_begin_aftercare({"type": "round"})).is_true()
	assert_bool(JourneyGraph.can_begin_aftercare({"type": "storyboard"})).is_true()
	var silent_fork: Dictionary = {
		"type": "fork", "data": {"resolution": "conditional", "silent": true}
	}
	assert_bool(JourneyGraph.can_begin_aftercare(silent_fork)).is_true()


func test_a_fork_that_shows_its_screen_cannot_begin_aftercare() -> void:
	var shown_fork: Dictionary = {"type": "fork", "data": {"resolution": "conditional"}}
	assert_bool(JourneyGraph.can_begin_aftercare(shown_fork)).is_false()
	# A player's choice needs its screen, so a stray silent flag on one does not count.
	var choice_fork: Dictionary = {"type": "fork", "data": {"resolution": "choice", "silent": true}}
	assert_bool(JourneyGraph.can_begin_aftercare(choice_fork)).is_false()
	assert_bool(JourneyGraph.can_begin_aftercare({"type": "shop"})).is_false()
	assert_bool(JourneyGraph.can_begin_aftercare({})).is_false()


func test_aftercare_of_reads_rounds_only() -> void:
	var g := _journey()
	assert_str(JourneyGraph.aftercare_of(g, "boss")).is_equal("care1")
	assert_str(JourneyGraph.aftercare_of(g, "a")).is_equal("")
	# A link left on a non-round is ignored — the button only exists during rounds.
	g["nodes"]["soft"][JourneyGraph.AFTERCARE_KEY] = "care2"
	assert_str(JourneyGraph.aftercare_of(g, "soft")).is_equal("")


func test_aftercare_ids_cover_every_sequence_and_the_default() -> void:
	var ids := JourneyGraph.aftercare_ids(_journey(), "soft")
	assert_bool(ids.has("care1")).is_true()
	assert_bool(ids.has("care2")).is_true()  # reached through the sequence's out-edge
	assert_bool(ids.has("soft")).is_true()  # the default entry
	assert_bool(ids.has("boss")).is_false()


# ── Validation ───────────────────────────────────────────────────────────────


func test_a_rounds_own_aftercare_is_not_unreachable() -> void:
	var kinds := _kinds(_journey(), "soft")
	assert_bool(kinds.has("unreachable")).is_false()  # care1, care2 (link) and soft (default) are exempt
	assert_bool(kinds.has("aftercare_in_journey")).is_false()
	assert_bool(kinds.has("aftercare_rejoins")).is_false()


func test_unlinked_aftercare_island_is_still_unreachable() -> void:
	var issues := _issues_of(_journey(), "unreachable")  # no default given → "soft" is just an island
	assert_int(issues.size()).is_equal(1)
	assert_str(str(issues[0]["id"])).is_equal("soft")


func test_link_into_the_journey_is_flagged_at_the_round() -> void:
	var g := _journey()
	g["nodes"]["boss"][JourneyGraph.AFTERCARE_KEY] = "b"  # b is a journey node
	var issues := _issues_of(g, "aftercare_in_journey")
	assert_int(issues.size()).is_equal(1)
	assert_str(str(issues[0]["id"])).is_equal("boss")
	assert_str(str(issues[0]["to"])).is_equal("b")


func test_default_aftercare_in_the_journey_is_flagged() -> void:
	var issues := _issues_of(_journey(), "default_aftercare_in_journey", "b")
	assert_int(issues.size()).is_equal(1)
	assert_str(str(issues[0]["id"])).is_equal("b")


func test_aftercare_leading_back_into_the_journey_is_flagged() -> void:
	var g := _journey()
	g["nodes"]["care2"]["out"] = [{"to": "b"}]  # the aftercare chain rejoins the journey
	var issues := _issues_of(g, "aftercare_rejoins")
	assert_int(issues.size()).is_equal(1)
	assert_str(str(issues[0]["id"])).is_equal("care2")
	assert_str(str(issues[0]["to"])).is_equal("b")


func test_shared_aftercare_is_fine() -> void:
	var g := _journey()
	g["nodes"]["a"][JourneyGraph.AFTERCARE_KEY] = "care1"  # two rounds share one sequence
	assert_array(JourneyGraph.validate_graph(g, "soft")).is_empty()


func test_dangling_aftercare_link_is_flagged() -> void:
	var g := _journey()
	g["nodes"]["boss"][JourneyGraph.AFTERCARE_KEY] = "gone"
	var issues := _issues_of(g, "dangling")
	assert_int(issues.size()).is_equal(1)
	assert_str(str(issues[0]["to"])).is_equal("gone")


# ── journey.json round-trip ──────────────────────────────────────────────────


func test_link_survives_to_json_and_back() -> void:
	var json := JourneyGraph.to_json(_journey())
	var back := JourneyGraph.from_json(json)
	assert_str(JourneyGraph.aftercare_of(back, "boss")).is_equal("care1")
	assert_bool((back["nodes"]["a"] as Dictionary).has(JourneyGraph.AFTERCARE_KEY)).is_false()


# ── The hold text ────────────────────────────────────────────────────────────


# The hold text travels with the link through journey.json.
func test_hold_text_round_trips() -> void:
	var g := _journey()
	JourneyGraph.set_aftercare_link(g["nodes"]["boss"], "care1", "Submit to Mira")
	var back := JourneyGraph.from_json(JourneyGraph.to_json(g))
	assert_str(JourneyGraph.aftercare_text_of(back, "boss")).is_equal("Submit to Mira")


# Dropping a link drops its text with it.
func test_drop_aftercare_link_drops_its_text() -> void:
	var n := _n("round", [])
	JourneyGraph.set_aftercare_link(n, "care1", "Submit")
	JourneyGraph.drop_aftercare_link(n)
	assert_bool(n.has(JourneyGraph.AFTERCARE_TEXT_KEY)).is_false()
