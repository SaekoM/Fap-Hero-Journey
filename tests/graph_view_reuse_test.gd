extends GdUnitTestSuite

# GraphView keeps a node's control across layouts while nothing it is built from has changed, and rebuilds
# only the nodes that did: a selection click rebuilds the nodes whose highlight changed, a drag release
# rebuilds none. Also: any number of refreshes in one frame lay out once, so the canvas never holds two
# controls for one node. Loop bodies are reused across a move and walked again after a structural change,
# and the canvas's cull rect covers everything it draws, including a node dragged far out between layouts.

const GraphViewScene: PackedScene = preload("res://scenes/graph_view/GraphView.tscn")

# What the view's warning provider answers; tests edit it to badge a node.
var _warnings: Dictionary = {}


func _round(title: String, pos: Vector2, to: String) -> Dictionary:
	return {
		"type": "round",
		"data": {"name": title},
		"pos": pos,
		"out": [{"to": to}] if to != "" else [],
	}


func _graph() -> Dictionary:
	return {
		"start": "a",
		"nodes":
		{
			"a": _round("A", Vector2(0, 0), "b"),
			"b": _round("B", Vector2(0, 120), "c"),
			"c": _round("C", Vector2(0, 240), ""),
		},
	}


# A builder-style (editor mode) view showing `graph`, laid out.
func _view(graph: Dictionary) -> GraphView:
	var view: GraphView = auto_free(GraphViewScene.instantiate())
	add_child(view)
	_warnings = {}
	var warnings_source: Callable = func() -> Dictionary: return _warnings
	view.warning_provider = warnings_source
	view.set_graph(graph)
	await _settle()
	return view


# Long enough for the deferred layout to run and anything it freed to be gone.
func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _ctrls(view: GraphView) -> Dictionary:
	return view._node_ctrls.duplicate()


func _live_node_panels(view: GraphView) -> int:
	var count: int = 0
	for child: Node in view._canvas.get_children():
		if child.has_meta("graph_item") and not child.is_queued_for_deletion():
			count += 1
	return count


func test_an_unchanged_node_keeps_its_control() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var view: GraphView = await _view(_graph())
	var before: Dictionary = _ctrls(view)
	view.refresh()
	await _settle()
	for id: String in ["a", "b", "c"]:
		assert_bool(is_same(view._node_ctrls[id], before[id])).is_true()


func test_a_moved_node_keeps_its_control_at_the_new_place() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var graph: Dictionary = _graph()
	var view: GraphView = await _view(graph)
	var before: Dictionary = _ctrls(view)
	(graph["nodes"]["b"] as Dictionary)["pos"] = Vector2(300, 120)  # as a drag release leaves it
	view.refresh()
	await _settle()
	assert_bool(is_same(view._node_ctrls["b"], before["b"])).is_true()
	assert_vector((view._node_ctrls["b"] as Control).position).is_equal(Vector2(300, 120))


func test_a_data_change_rebuilds_only_that_node() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var graph: Dictionary = _graph()
	var view: GraphView = await _view(graph)
	var before: Dictionary = _ctrls(view)
	(graph["nodes"]["b"]["data"] as Dictionary)["name"] = "Renamed"
	view.refresh()
	await _settle()
	assert_bool(is_same(view._node_ctrls["a"], before["a"])).is_true()
	assert_bool(is_same(view._node_ctrls["b"], before["b"])).is_false()
	assert_bool(is_same(view._node_ctrls["c"], before["c"])).is_true()
	assert_bool(is_instance_valid(before["b"])).is_false()


func test_selection_rebuilds_only_the_nodes_whose_highlight_changed() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var view: GraphView = await _view(_graph())
	var before: Dictionary = _ctrls(view)
	view.select_graph_node("a")
	await _settle()
	assert_bool(is_same(view._node_ctrls["a"], before["a"])).is_false()
	assert_bool(is_same(view._node_ctrls["b"], before["b"])).is_true()
	assert_bool(is_same(view._node_ctrls["c"], before["c"])).is_true()
	var after_first: Dictionary = _ctrls(view)
	view.select_graph_node("b")
	await _settle()
	assert_bool(is_same(view._node_ctrls["a"], after_first["a"])).is_false()
	assert_bool(is_same(view._node_ctrls["b"], after_first["b"])).is_false()
	assert_bool(is_same(view._node_ctrls["c"], after_first["c"])).is_true()


func test_a_warning_rebuilds_only_that_node() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var view: GraphView = await _view(_graph())
	var before: Dictionary = _ctrls(view)
	_warnings["c"] = "No funscript"
	view.refresh()
	await _settle()
	assert_bool(is_same(view._node_ctrls["a"], before["a"])).is_true()
	assert_bool(is_same(view._node_ctrls["b"], before["b"])).is_true()
	assert_bool(is_same(view._node_ctrls["c"], before["c"])).is_false()
	assert_str((view._node_ctrls["c"] as Control).tooltip_text).is_equal("No funscript")


func test_a_removed_node_frees_its_control() -> void:
	var graph: Dictionary = _graph()
	var view: GraphView = await _view(graph)
	var removed: Control = view._node_ctrls["c"]
	(graph["nodes"] as Dictionary).erase("c")
	(graph["nodes"]["b"] as Dictionary)["out"] = []
	view.refresh()
	await _settle()
	assert_bool(view._node_ctrls.has("c")).is_false()
	assert_bool(is_instance_valid(removed)).is_false()
	assert_int(_live_node_panels(view)).is_equal(2)


func test_two_refreshes_in_one_frame_leave_one_control_per_node() -> void:
	var view: GraphView = await _view(_graph())
	view.refresh()
	view.select_graph_node("a")  # create-then-select refreshes twice in one frame
	await _settle()
	assert_int(_live_node_panels(view)).is_equal(3)
	assert_int(view._canvas.get_child_count()).is_equal(_child_count_after_rebuild(view))


func test_an_immediate_rebuild_and_a_refresh_in_one_frame_lay_out_once_each_way() -> void:
	var view: GraphView = await _view(_graph())
	view.refresh()
	view.set_traffic({})  # lays out on the spot; the queued layout must not add a second set
	assert_int(_live_node_panels(view)).is_equal(3)
	await _settle()
	assert_int(_live_node_panels(view)).is_equal(3)
	view.set_traffic({})
	view.refresh()  # after the immediate layout, a refresh still gets one of its own
	await _settle()
	assert_int(_live_node_panels(view)).is_equal(3)
	assert_int(view._canvas.get_child_count()).is_equal(_child_count_after_rebuild(view))


# Rebuilt nodes go back between the nodes around them, and never above the handles.
func test_a_rebuilt_node_keeps_its_place_in_the_draw_order() -> void:
	var view: GraphView = await _view(_graph())
	view.select_graph_node("b")
	await _settle()
	var index_a: int = (view._node_ctrls["a"] as Control).get_index()
	var index_b: int = (view._node_ctrls["b"] as Control).get_index()
	var index_c: int = (view._node_ctrls["c"] as Control).get_index()
	assert_bool(index_a < index_b and index_b < index_c).is_true()
	for id: String in view._node_handles:
		for handle: Control in view._node_handles[id]["handles"]:
			assert_bool(handle.get_index() > index_c).is_true()


# ── Loop bands and the canvas cull rect ──────────────────────────────────────


# Loop Start s → b → Loop End e (looping back to s) → x past the exit.
func _loop_graph() -> Dictionary:
	return {
		"start": "s",
		"nodes":
		{
			"s": {"type": "loop_start", "data": {}, "pos": Vector2(0, 0), "out": [{"to": "b"}]},
			"b": _round("B", Vector2(0, 120), "e"),
			"e":
			{
				"type": "loop_end",
				"data": {"loop_to": "s"},
				"pos": Vector2(0, 240),
				"out": [{"to": "x"}],
			},
			"x": _round("X", Vector2(0, 360), ""),
		},
	}


func _encloses_ctrl(rect: Rect2, ctrl: Control) -> bool:
	return rect.encloses(Rect2(ctrl.position, ctrl.size))


# GraphView types its canvas as a plain Control, so its script members are read by name.
func _cull_content_rect(view: GraphView) -> Rect2:
	return view._canvas.get("_content_rect")


func _canvas_edges(view: GraphView) -> Array:
	return view._canvas.get("edges")


func test_a_move_reuses_the_loop_body_and_measures_the_band_again() -> void:
	var graph: Dictionary = _loop_graph()
	var view: GraphView = await _view(graph)
	assert_int(view._bands.size()).is_equal(1)
	var body_entry: Dictionary = view._loop_body_cache["e"]
	assert_array((body_entry["body"] as Dictionary).keys()).contains_exactly_in_any_order(
		["s", "b", "e"]
	)
	(graph["nodes"]["b"] as Dictionary)["pos"] = Vector2(900, 120)  # as a drag release leaves it
	view.refresh()
	await _settle()
	assert_bool(is_same(view._loop_body_cache["e"], body_entry)).is_true()
	assert_int(view._bands.size()).is_equal(1)
	var band: Rect2 = view._bands[0]["rect"]
	assert_bool(_encloses_ctrl(band, view._node_ctrls["b"])).is_true()


func test_a_structural_change_walks_the_loop_body_again() -> void:
	var graph: Dictionary = _loop_graph()
	var view: GraphView = await _view(graph)
	var body_entry: Dictionary = view._loop_body_cache["e"]
	(graph["nodes"] as Dictionary)["m"] = _round("M", Vector2(-600, 180), "e")
	(graph["nodes"]["b"] as Dictionary)["out"] = [{"to": "m"}]
	view.refresh()
	await _settle()
	var rewalked: Dictionary = view._loop_body_cache["e"]
	assert_bool(is_same(rewalked, body_entry)).is_false()
	assert_array((rewalked["body"] as Dictionary).keys()).contains_exactly_in_any_order(
		["s", "b", "m", "e"]
	)
	var band: Rect2 = view._bands[0]["rect"]
	assert_bool(_encloses_ctrl(band, view._node_ctrls["m"])).is_true()


func test_the_cull_rect_covers_every_edge_and_node_after_a_layout() -> void:
	var view: GraphView = await _view(_loop_graph())
	var covered: Rect2 = _cull_content_rect(view).grow(1.0)  # has_point excludes the far sides
	for edge: Dictionary in _canvas_edges(view):
		for point: Vector2 in edge["points"] as PackedVector2Array:
			assert_bool(covered.has_point(point)).is_true()
	for id: String in view._node_ctrls:
		assert_bool(_encloses_ctrl(covered, view._node_ctrls[id])).is_true()


# A live drag moves the control and nothing else — no layout, no redraw — and the rect must follow at once.
func test_the_cull_rect_covers_a_node_dragged_far_outside_it() -> void:
	var view: GraphView = await _view(_graph())
	var dragged: Control = view._node_ctrls["c"]
	assert_bool(_cull_content_rect(view).has_point(Vector2(-25000, 40000))).is_false()
	dragged.position = Vector2(-25000, 40000)
	assert_bool(_encloses_ctrl(_cull_content_rect(view), dragged)).is_true()
	# ...and still after the frame, once the pending flush has run.
	await get_tree().process_frame
	assert_bool(_encloses_ctrl(_cull_content_rect(view), dragged)).is_true()


# ── Overlays on kept cards ───────────────────────────────────────────────────
# Traffic, ± STATE and route recap are put on and taken off a kept card in place. Whatever was toggled, a
# card must end up looking exactly like one a fresh view builds with the same overlay from the start.

# What the view's state provider answers ({marks, focus}); tests edit it to show ± STATE.
var _state: Dictionary = {}


func _state_view(graph: Dictionary) -> GraphView:
	var view: GraphView = await _view(graph)
	_state = {}
	var state_source: Callable = func() -> Dictionary: return _state
	view.state_provider = state_source
	view.refresh()
	await _settle()
	return view


func _mark(kind: String, name: String, text: String) -> Dictionary:
	return {"kind": kind, "name": name, "tone": "up", "text": text}


func _marks() -> Dictionary:
	return {
		"nodes": {"a": [_mark("counter", "belt", "+1 belt")], "c": [_mark("flag", "key", "⚑ key")]},
		"edges": {},
	}


func _traffic() -> Dictionary:
	return {"nodes": {"a": 100.0, "b": 0.5, "c": 40.0}, "edges": {"a:0": 100.0, "b:0": 40.0}}


# A card as it looks: its opacity, and every descendant's class and label text in tree order.
func _describe(ctrl: Control) -> Array:
	var out: Array = [ctrl.modulate]
	var stack: Array = [ctrl]
	while not stack.is_empty():
		var n: Node = stack.pop_front()
		for child: Node in n.get_children():
			if child.is_queued_for_deletion():
				continue
			out.append(child.get_class())
			if child is Label:
				out.append((child as Label).text)
			stack.append(child)
	return out


# A view laid out from scratch with these overlays already set — the reference a toggled view must match.
func _fresh_view(
	graph: Dictionary, traffic: Dictionary, state: Dictionary, trail: Array
) -> GraphView:
	var view: GraphView = auto_free(GraphViewScene.instantiate())
	add_child(view)
	var no_warnings: Callable = func() -> Dictionary: return {}
	var state_source: Callable = func() -> Dictionary: return state
	view.warning_provider = no_warnings
	view.state_provider = state_source
	view.set_graph(graph)
	view.set_route(trail)
	view.set_traffic(traffic)
	await _settle()
	return view


func _assert_cards_match(view: GraphView, fresh: GraphView) -> void:
	for id: String in fresh._node_ctrls:
		assert_array(_describe(view._node_ctrls[id])).is_equal(_describe(fresh._node_ctrls[id]))


func test_toggling_traffic_rebuilds_no_card_and_matches_a_fresh_build() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var graph: Dictionary = _graph()
	var view: GraphView = await _state_view(graph)
	var before: Dictionary = _ctrls(view)
	view.set_traffic(_traffic())
	await _settle()
	for id: String in before:
		assert_bool(is_same(view._node_ctrls[id], before[id])).is_true()
	_assert_cards_match(view, await _fresh_view(graph, _traffic(), {}, []))
	view.set_traffic({})
	await _settle()
	for id: String in before:
		assert_bool(is_same(view._node_ctrls[id], before[id])).is_true()
	_assert_cards_match(view, await _fresh_view(graph, {}, {}, []))


func test_state_marks_and_focus_rebuild_no_card_and_match_a_fresh_build() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var graph: Dictionary = _graph()
	var view: GraphView = await _state_view(graph)
	var before: Dictionary = _ctrls(view)
	_state = {"marks": _marks(), "focus": ""}
	view.refresh()
	await _settle()
	_assert_cards_match(view, await _fresh_view(graph, {}, _state.duplicate(true), []))
	# Focus on one counter: "a" keeps its chip, "b" and "c" dim (c's flag chip is filtered out).
	_state = {"marks": _marks(), "focus": JourneyData.state_focus_key("counter", "belt")}
	view.refresh()
	await _settle()
	_assert_cards_match(view, await _fresh_view(graph, {}, _state.duplicate(true), []))
	assert_float((view._node_ctrls["b"] as Control).modulate.a).is_equal_approx(0.3, 0.001)
	_state = {}
	view.refresh()
	await _settle()
	_assert_cards_match(view, await _fresh_view(graph, {}, {}, []))
	for id: String in before:
		assert_bool(is_same(view._node_ctrls[id], before[id])).is_true()


func test_route_and_traffic_together_rebuild_no_card_and_match_a_fresh_build() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var graph: Dictionary = _graph()
	var view: GraphView = await _state_view(graph)
	var before: Dictionary = _ctrls(view)
	view.set_route(["a", "b"])
	view.set_traffic(_traffic())
	await _settle()
	_assert_cards_match(view, await _fresh_view(graph, _traffic(), {}, ["a", "b"]))
	assert_float((view._node_ctrls["c"] as Control).modulate.a).is_equal_approx(0.35, 0.001)
	view.set_route([])
	await _settle()
	_assert_cards_match(view, await _fresh_view(graph, _traffic(), {}, []))
	for id: String in before:
		assert_bool(is_same(view._node_ctrls[id], before[id])).is_true()


# The opacity precedence the overlays have always had, in every combination.
func test_overlay_alpha_precedence() -> void:
	for ghosted: bool in [false, true]:
		for focus_dimmed: bool in [false, true]:
			for has_marks: bool in [false, true]:
				for route_dimmed: bool in [false, true]:
					var overlay: Dictionary = {
						"ghosted": ghosted,
						"focus_dimmed": focus_dimmed,
						"state_marks": [_mark("flag", "k", "⚑ k")] if has_marks else [],
						"route_dimmed": route_dimmed,
					}
					# The old build order: ghost, then focus (only without chips), then route — last wins.
					var expected: float = 1.0
					if ghosted:
						expected = 0.4
					if focus_dimmed and not has_marks:
						expected = 0.3
					if route_dimmed:
						expected = 0.35
					assert_float(GraphView.overlay_alpha(overlay)).is_equal_approx(expected, 0.0001)


# ── Edge list reuse ──────────────────────────────────────────────────────────


func test_an_unchanged_layout_keeps_the_edge_list() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var view: GraphView = await _view(_graph())
	var before: Array = view._edges.duplicate()  # the same edge dicts, by reference
	view.select_graph_node("a")  # rebuilds a card, moves nothing
	await _settle()
	assert_int(view._edges.size()).is_equal(before.size())
	for i: int in before.size():
		assert_bool(is_same(view._edges[i], before[i])).is_true()


func test_a_move_or_an_edge_change_rebuilds_the_edge_list() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var graph: Dictionary = _graph()
	var view: GraphView = await _view(graph)
	var before: Array = view._edges.duplicate()
	(graph["nodes"]["b"] as Dictionary)["pos"] = Vector2(300, 120)  # as a drag release leaves it
	view.refresh()
	await _settle()
	assert_bool(is_same(view._edges[0], before[0])).is_false()
	var after_move: Array = view._edges.duplicate()
	(graph["nodes"]["c"] as Dictionary)["out"] = [{"to": "a"}]
	view.refresh()
	await _settle()
	assert_int(view._edges.size()).is_equal(after_move.size() + 1)
	assert_bool(is_same(view._edges[0], after_move[0])).is_false()


# A kept edge list is exactly what a fresh view draws for the same graph.
func test_a_kept_edge_list_matches_a_fresh_build() -> void:
	if not GraphView.REUSE_NODE_CONTROLS:
		return
	var graph: Dictionary = _graph()
	var view: GraphView = await _view(graph)
	view.select_graph_node("b")
	await _settle()
	var fresh: GraphView = await _fresh_view(graph, {}, {}, [])
	assert_int(view._edges.size()).is_equal(fresh._edges.size())
	for i: int in fresh._edges.size():
		assert_array(Array(view._edges[i]["points"])).is_equal(Array(fresh._edges[i]["points"]))
		assert_that(view._edges[i]["color"]).is_equal(fresh._edges[i]["color"])


# Every canvas child a full rebuild of this little graph makes: three node panels and each round's
# out-handle and aftercare handle (no frames, comments or chips here).
func _child_count_after_rebuild(view: GraphView) -> int:
	var handles: int = 0
	for id: String in view._node_handles:
		handles += (view._node_handles[id]["handles"] as Array).size()
	return view._node_ctrls.size() + handles
