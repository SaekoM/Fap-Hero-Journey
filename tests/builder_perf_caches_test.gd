extends GdUnitTestSuite

# The pure pieces of the builder performance pass:
#  - GraphView._loop_body_ids now walks backwards through a predecessor map built once per layout
#    instead of scanning every node's out-edges per visited node. It must return exactly what the old
#    scan did — same ids, same key order — for every shape, malformed ones included.
#  - JourneyData.read_funscript_stats is memoised by path + modified time. A repeat read must answer the
#    same, a caller editing its copy must not change the memo, and a file rewritten on disk must be read
#    again.
#  - JourneyBuilder's warning-badge signature hashes the graph model minus node positions, sticky notes
#    and group frames (no checker reads them), and keeps every other key, listed or not.

const TEST_DIR := "user://test_builder_perf_caches"


func before() -> void:
	DirAccess.make_dir_recursive_absolute(TEST_DIR)


func after() -> void:
	JourneyData.delete_dir_recursive(TEST_DIR)


# ── Loop body ────────────────────────────────────────────────────────────────


# The pre-change implementation, kept verbatim as the reference the new walk must match.
func _reference_loop_body_ids(start_id: String, end_id: String, nodes: Dictionary) -> Dictionary:
	var forward: Dictionary = {}
	var stack: Array = [start_id]
	while not stack.is_empty():
		var id: String = str(stack.pop_back())
		if id == "" or forward.has(id) or not nodes.has(id):
			continue
		forward[id] = true
		for e: Dictionary in (nodes[id] as Dictionary).get("out", []):
			stack.append(str(e.get("to", "")))
	var reaches_end: Dictionary = {}
	stack = [end_id]
	while not stack.is_empty():
		var id: String = str(stack.pop_back())
		if id == "" or reaches_end.has(id) or not nodes.has(id):
			continue
		reaches_end[id] = true
		for pid: String in nodes:
			for e: Dictionary in (nodes[pid] as Dictionary).get("out", []):
				if str(e.get("to", "")) == id:
					stack.append(pid)
	var body: Dictionary = {start_id: true, end_id: true}
	for id: String in forward:
		if reaches_end.has(id):
			body[id] = true
	return body


func _node(targets: Array) -> Dictionary:
	var out: Array = []
	for t: Variant in targets:
		out.append({"to": t})
	return {"type": "round", "out": out}


func _assert_same_body(start_id: String, end_id: String, nodes: Dictionary) -> void:
	var expected: Dictionary = _reference_loop_body_ids(start_id, end_id, nodes)
	var actual: Dictionary = GraphView._loop_body_ids(
		start_id, end_id, nodes, GraphView._predecessor_map(nodes)
	)
	assert_array(actual.keys()).is_equal(expected.keys())


func test_loop_body_simple_chain() -> void:
	var nodes: Dictionary = {
		"S": _node(["A"]),
		"A": _node(["E"]),
		"E": _node(["X"]),
		"X": _node([]),
	}
	_assert_same_body("S", "E", nodes)
	var body: Dictionary = GraphView._loop_body_ids(
		"S", "E", nodes, GraphView._predecessor_map(nodes)
	)
	assert_array(body.keys()).contains_exactly_in_any_order(["S", "A", "E"])


# A fork whose one branch dead-ends (a "" target and a dangling id), a node outside the loop that feeds
# into it, an edge with no "to" key at all, and the exit past the End.
func test_loop_body_malformed_edges() -> void:
	var nodes: Dictionary = {
		"S": _node(["A", "B"]),
		"A": _node(["E"]),
		"B": _node(["", "ghost"]),
		"C": _node(["A"]),
		"D": {"type": "round", "out": [{}]},
		"E": _node(["X"]),
		"X": _node([]),
	}
	_assert_same_body("S", "E", nodes)


# Self-loops, duplicate edges to the same target, and a back-edge inside the body.
func test_loop_body_duplicates_and_cycles() -> void:
	var nodes: Dictionary = {
		"S": _node(["A", "A"]),
		"A": _node(["A", "B", "E", "E"]),
		"B": _node(["S", "E"]),
		"E": _node([]),
	}
	_assert_same_body("S", "E", nodes)


# Ids that are not in `nodes`: a missing Start, a missing End, both, and Start == End.
func test_loop_body_missing_and_degenerate_ids() -> void:
	var nodes: Dictionary = {
		"S": _node(["A"]),
		"A": _node(["E"]),
		"E": _node([]),
	}
	_assert_same_body("nope", "E", nodes)
	_assert_same_body("S", "nope", nodes)
	_assert_same_body("nope", "gone", nodes)
	_assert_same_body("S", "S", nodes)
	_assert_same_body("", "", nodes)
	_assert_same_body("S", "E", {})


# ── Warning badge inputs ─────────────────────────────────────────────────────


func _badge_model() -> Dictionary:
	return {
		"start": "a",
		"nodes":
		{
			"a":
			{
				"type": "round",
				"data": {"name": "A"},
				"pos": Vector2(0, 0),
				"out": [{"to": "b"}],
				"some_future_field": 1,
			},
			"b": {"type": "round", "data": {"name": "B"}, "pos": Vector2(0, 120), "out": []},
		},
		"comments": [{"pos": Vector2(300, 0), "text": "note"}],
		"groups": [{"rect": Rect2(0, 0, 400, 300), "label": "G"}],
		"some_future_key": "kept",
	}


# Positions, notes and frames are left out; everything else — including keys nobody listed — stays in.
func test_warning_inputs_drop_only_layout_furniture() -> void:
	var model: Dictionary = _badge_model()
	var inputs: Dictionary = JourneyBuilder._warning_inputs_of_model(model)
	assert_array(inputs.keys()).contains_exactly_in_any_order(["start", "nodes", "some_future_key"])
	assert_array((inputs["nodes"]["a"] as Dictionary).keys()).contains_exactly_in_any_order(
		["type", "data", "out", "some_future_field"]
	)
	# The model itself is untouched.
	assert_bool(model.has("comments") and model.has("groups")).is_true()
	assert_bool((model["nodes"]["a"] as Dictionary).has("pos")).is_true()


func test_warning_inputs_ignore_a_drag_but_not_an_edit() -> void:
	var model: Dictionary = _badge_model()
	var before: int = JourneyBuilder._warning_inputs_of_model(model).hash()
	(model["nodes"]["a"] as Dictionary)["pos"] = Vector2(900, 40)
	(model["comments"][0] as Dictionary)["pos"] = Vector2(-50, 75)
	(model["groups"][0] as Dictionary)["rect"] = Rect2(10, 10, 500, 300)
	assert_int(JourneyBuilder._warning_inputs_of_model(model).hash()).is_equal(before)
	(model["nodes"]["b"]["data"] as Dictionary)["name"] = ""
	assert_int(JourneyBuilder._warning_inputs_of_model(model).hash()).is_not_equal(before)
	var after_rename: int = JourneyBuilder._warning_inputs_of_model(model).hash()
	(model["nodes"]["a"] as Dictionary)["out"] = []
	assert_int(JourneyBuilder._warning_inputs_of_model(model).hash()).is_not_equal(after_rename)


# ── Funscript stats memo ─────────────────────────────────────────────────────


func _write_funscript(path: String, last_at: int, count: int) -> void:
	var actions: Array = []
	for i: int in count:
		actions.append({"at": int(last_at * (i + 1) / count), "pos": 50})
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"actions": actions}))
	f.close()


func test_funscript_stats_memo_rereads_changed_file() -> void:
	var path: String = TEST_DIR + "/memo.funscript"
	_write_funscript(path, 1000, 2)
	var first: Dictionary = JourneyData.read_funscript_stats(path)
	assert_int(int(first["length_ms"])).is_equal(1000)
	assert_int(int(first["count"])).is_equal(2)

	# A caller scribbling on its result must not change what the next caller is told.
	first["length_ms"] = 99
	var second: Dictionary = JourneyData.read_funscript_stats(path)
	assert_int(int(second["length_ms"])).is_equal(1000)

	# Modified times are whole seconds, so wait past one before rewriting — otherwise the rewrite can
	# land in the same second and legitimately look unchanged.
	await await_millis(1100)
	_write_funscript(path, 5000, 3)
	var third: Dictionary = JourneyData.read_funscript_stats(path)
	assert_int(int(third["length_ms"])).is_equal(5000)
	assert_int(int(third["count"])).is_equal(3)


func test_funscript_stats_missing_file_is_zero() -> void:
	var stats: Dictionary = JourneyData.read_funscript_stats(TEST_DIR + "/absent.funscript")
	assert_int(int(stats["length_ms"])).is_equal(0)
	assert_int(int(stats["count"])).is_equal(0)
	assert_int(int(JourneyData.read_funscript_stats("").get("count", -1))).is_equal(0)
