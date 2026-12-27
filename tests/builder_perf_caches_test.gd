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
# Each node stands in as its content hash: the node minus its position, every other key included.
func test_warning_inputs_drop_only_layout_furniture() -> void:
	var model: Dictionary = _badge_model()
	var inputs: Dictionary = JourneyBuilder._warning_inputs_of_model(model)
	assert_array(inputs.keys()).contains_exactly_in_any_order(["start", "nodes", "some_future_key"])
	var node_a: Dictionary = model["nodes"]["a"]
	var before: int = int(inputs["nodes"]["a"])
	node_a["pos"] = Vector2(-77, 5)
	assert_int(GraphView.node_content_hash(node_a)).is_equal(before)
	node_a["some_future_field"] = 2  # a key nobody listed still counts
	assert_int(GraphView.node_content_hash(node_a)).is_not_equal(before)
	# The model itself is untouched.
	assert_bool(model.has("comments") and model.has("groups")).is_true()
	assert_bool((model["nodes"]["a"] as Dictionary).has("pos")).is_true()


# Hashes handed in by the canvas stand in for the nodes, and give the same signature as hashing here.
func test_warning_inputs_take_the_canvas_hashes() -> void:
	var model: Dictionary = _badge_model()
	var hashes: Dictionary = {}
	for id: String in model["nodes"]:
		hashes[id] = GraphView.node_content_hash(model["nodes"][id])
	assert_int(JourneyBuilder._warning_inputs_of_model(model, hashes).hash()).is_equal(
		JourneyBuilder._warning_inputs_of_model(model).hash()
	)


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


# ── Editor normal form ───────────────────────────────────────────────────────
# Nodes as journey.json loads them: numbers as floats, and none of the keys the save leaves out.


func _loaded_nodes() -> Dictionary:
	return {
		"sb":
		{
			"type": "storyboard",
			"data":
			{
				"name": "Intro",
				"coins": 5.0,
				"lines": [{"speaker": "A", "text": "hi", "image": ""}, {"text": "x", "stage": []}],
			},
		},
		"sb_on":
		{
			"type": "storyboard",
			"data": {"lines": [], "filler": {"enabled": true, "lo": 80.0, "hi": 20.0}},
		},
		"shop":
		{
			"type": "shop",
			"data": {"title": "S", "mode": "fixed", "count": 4.0, "items": ["a"], "guaranteed": []},
		},
		"round": {"type": "round", "data": {"name": "R", "coins": 3.0}},
		"pool":
		{
			"type": "round",
			"data":
			{
				"round_type": "pool",
				"pool_entries":
				[
					{"name": "e1", "weight": 2.0},
					{"name": "e2", "round_type": "boss", "boss_modifiers": [{"kind": "SPEED"}]},
				],
			},
		},
		"fork": {"type": "fork", "data": {"title": "F"}, "out": [{"to": ""}]},
	}


func _normalized(nodes: Dictionary) -> Dictionary:
	var copy: Dictionary = nodes.duplicate(true)
	for id: String in copy:
		JourneyData.normalize_node_for_editor(copy[id])
	return copy


func test_normalizing_twice_equals_once() -> void:
	var once: Dictionary = _normalized(_loaded_nodes())
	var twice: Dictionary = _normalized(once)
	assert_int(twice.hash()).is_equal(once.hash())  # hash, not ==: a float turned int must show


# What the editors used to write on first open is now in place, so opening one writes nothing.
func test_normal_form_holds_the_keys_the_editors_write() -> void:
	var nodes: Dictionary = _normalized(_loaded_nodes())
	var sb: Dictionary = nodes["sb"]["data"]
	assert_bool(sb["filler"] is Dictionary).is_true()
	for line: Dictionary in sb["lines"]:
		assert_bool(line["stage"] is Array).is_true()
	var shop: Dictionary = nodes["shop"]["data"]
	assert_bool(shop["count"] is int).is_true()
	assert_int(int(shop["count"])).is_equal(4)
	assert_str(str(shop["mode"])).is_equal("fixed")
	assert_bool(shop.has("excluded") and shop.has("price_multiplier")).is_true()
	var rnd: Dictionary = nodes["round"]["data"]
	for key: String in [
		"is_warmup", "round_type", "boss_modifiers", "sensory", "axis_scripts", "vib_scripts"
	]:
		assert_bool(rnd.has(key)).is_true()
	for entry: Dictionary in nodes["pool"]["data"]["pool_entries"]:
		for key: String in [
			"axis_scripts", "vib_scripts", "round_type", "boss_modifiers", "sensory"
		]:
			assert_bool(entry.has(key)).is_true()
	# An authored boss entry keeps its own modifiers; a fork is not touched at all.
	var boss_entry: Dictionary = nodes["pool"]["data"]["pool_entries"][1]
	assert_int((boss_entry["boss_modifiers"] as Array).size()).is_equal(1)
	assert_int(nodes["fork"].hash()).is_equal(_loaded_nodes()["fork"].hash())


# The save cannot tell a normalised node from the one loaded: coerce_node_save_data (and coerce_pool_entry
# inside it) gives the same result, except the keys the media save overwrites from scratch whatever the
# model holds — a round's axis / vib maps and a storyboard's lines (rebuilt per line, stage dropped when
# empty), which are checked separately below.
func test_a_normalised_node_saves_the_same() -> void:
	var raw: Dictionary = _loaded_nodes()
	var normal: Dictionary = _normalized(raw)
	for id: String in raw:
		var type: String = str(raw[id]["type"])
		var saved_raw: Dictionary = JourneyData.coerce_node_save_data(type, raw[id]["data"])
		var saved_normal: Dictionary = JourneyData.coerce_node_save_data(type, normal[id]["data"])
		for overwritten: String in ["axis_scripts", "vib_scripts", "lines"]:
			saved_raw.erase(overwritten)
			saved_normal.erase(overwritten)
		# Keys sorted, as the save writes journey.json (JSON.stringify sorts by default): normalising adds
		# keys in an order of its own, which the file never shows.
		assert_str(JSON.stringify(saved_normal, "", true)).is_equal(
			JSON.stringify(saved_raw, "", true)
		)
	# The storyboard line save keeps a stage only when clean_stage leaves something; [] and absent agree.
	assert_array(JourneyData.clean_stage([])).is_equal(JourneyData.clean_stage(null))


func test_funscript_stats_missing_file_is_zero() -> void:
	var stats: Dictionary = JourneyData.read_funscript_stats(TEST_DIR + "/absent.funscript")
	assert_int(int(stats["length_ms"])).is_equal(0)
	assert_int(int(stats["count"])).is_equal(0)
	assert_int(int(JourneyData.read_funscript_stats("").get("count", -1))).is_equal(0)
