extends GdUnitTestSuite

# The graph walks that used to recurse once per node on a path: JourneyGraph's cycle check
# (_find_cycle_nodes / _cycle_dfs), longest_round_path and max_nodes_on_path, and GraphLayout's
# longest-path depths (_depths / _depth_dfs). GDScript's call stack holds 1024 frames, so a journey
# whose longest path ran past ~1,000 nodes stopped with "Stack overflow" (first seen in the catalogue,
# on a 2,000-node stress journey). They are iterative now. Two things are checked here:
#   1. each one gives the right answer on a 5,000-node straight chain, far past the old limit;
#   2. each one gives exactly what the old recursive version gave — including the order of the cycle
#      report and the answers on malformed graphs (cycles, self-loops, dangling and "" targets, missing
#      ids, islands) — against verbatim copies of the old code kept at the bottom of this file.

const CHAIN_LENGTH: int = 5000

# ── Fixtures ─────────────────────────────────────────────────────────────────


func _node(type: String, targets: Array) -> Dictionary:
	var out: Array = []
	for to: String in targets:
		out.append({"to": to})
	return {"type": type, "data": {}, "out": out}


# A straight chain c0 → c1 → … → c(length-1) of rounds; `loop_back` adds an edge from the last node
# back to the first, closing one long cycle.
func _chain(length: int, loop_back: bool = false) -> Dictionary:
	var nodes: Dictionary = {}
	for i in length:
		var targets: Array = ["c%d" % (i + 1)] if i + 1 < length else []
		if loop_back and i + 1 == length:
			targets = ["c0"]
		nodes["c%d" % i] = _node("round", targets)
	return {"start": "c0", "nodes": nodes}


# The small hand-made graphs the comparisons run on. Each covers a case the walks guard against.
func _small_graphs() -> Array:
	return [
		# Diamond: two branches of different length meet again.
		{
			"start": "a",
			"nodes":
			{
				"a": _node("fork", ["b", "c"]),
				"b": _node("round", ["d"]),
				"c": _node("storyboard", ["e"]),
				"e": _node("round", ["d"]),
				"d": _node("round", []),
			}
		},
		# Forks that rejoin, one nested inside a branch of the other, then a shared tail.
		{
			"start": "s",
			"nodes":
			{
				"s": _node("round", ["f1"]),
				"f1": _node("fork", ["x", "f2", "y"]),
				"x": _node("round", ["m"]),
				"f2": _node("fork", ["p", "q"]),
				"p": _node("round", ["r"]),
				"q": _node("storyboard", ["r"]),
				"r": _node("round", ["m"]),
				"y": _node("shop", ["m"]),
				"m": _node("round", ["t"]),
				"t": _node("round", []),
			}
		},
		# A cycle a → b → c → a, entered from s, with an exit out of c.
		{
			"start": "s",
			"nodes":
			{
				"s": _node("round", ["a"]),
				"a": _node("round", ["b"]),
				"b": _node("storyboard", ["c"]),
				"c": _node("fork", ["a", "z"]),
				"z": _node("round", []),
			}
		},
		# A self-loop, and a second cycle reachable only from a later node.
		{
			"start": "a",
			"nodes":
			{
				"a": _node("round", ["a", "b"]),
				"b": _node("round", ["c"]),
				"c": _node("round", ["d"]),
				"d": _node("fork", ["c", "e"]),
				"e": _node("round", []),
			}
		},
		# Dangling and empty targets, a fork edge repeated, and a start that is not first in the dict.
		{
			"start": "a",
			"nodes":
			{
				"z": _node("round", ["ghost", ""]),
				"a": _node("fork", ["b", "b", "", "ghost"]),
				"b": _node("round", ["z"]),
			}
		},
		# An unreachable island (with its own cycle) beside a short journey.
		{
			"start": "a",
			"nodes":
			{
				"a": _node("round", ["b"]),
				"b": _node("round", []),
				"i1": _node("round", ["i2"]),
				"i2": _node("storyboard", ["i1", "b"]),
				"i3": _node("round", []),
			}
		},
		# A start id that is not a node, and an empty start.
		{"start": "missing", "nodes": {"a": _node("round", ["b"]), "b": _node("round", [])}},
		{"start": "", "nodes": {"a": _node("round", [])}},
		# No nodes at all.
		{"start": "", "nodes": {}},
	]


# Seeded random graphs of up to 8 nodes: half acyclic (edges only point forward), half free (cycles,
# self-loops), with sprinkled "" and dangling targets and a shuffled insertion order.
func _random_graphs(count: int) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2000
	var types: Array = ["round", "storyboard", "fork"]
	var edge_counts: Array = [0, 1, 1, 2, 3]  # most nodes have one out-edge, as in a real journey
	var graphs: Array = []
	for _g in count:
		var size: int = rng.randi_range(0, 8)
		var ids: Array = []
		for i in size:
			ids.append("n%d" % i)
		var acyclic: bool = rng.randf() < 0.5
		var built: Dictionary = {}
		for i in size:
			var targets: Array = []
			for _e in int(edge_counts[rng.randi_range(0, edge_counts.size() - 1)]):
				var roll: float = rng.randf()
				if roll < 0.08:
					targets.append("")
				elif roll < 0.15:
					targets.append("ghost")
				else:
					var first: int = i + 1 if acyclic else 0
					if first < size:
						targets.append(ids[rng.randi_range(first, size - 1)])
			built[ids[i]] = _node(types[rng.randi_range(0, 2)], targets)
		var order: Array = ids.duplicate()
		for i in range(order.size() - 1, 0, -1):  # Fisher–Yates with the seeded rng
			var j: int = rng.randi_range(0, i)
			var held: Variant = order[i]
			order[i] = order[j]
			order[j] = held
		var nodes: Dictionary = {}
		for id: String in order:
			nodes[id] = built[id]
		var starts: Array = ids + ["", "ghost"]
		graphs.append({"start": starts[rng.randi_range(0, starts.size() - 1)], "nodes": nodes})
	return graphs


# Every graph the comparisons run on: the hand-made ones plus the seeded random ones.
func _comparison_graphs() -> Array:
	return _small_graphs() + _random_graphs(400)


# Every id worth starting a walk from: each node, plus "" and an id that isn't a node.
func _start_ids(graph: Dictionary) -> Array:
	return (graph["nodes"] as Dictionary).keys() + ["", "ghost"]


# A target set for max_nodes_on_path: every other node, plus the dangling "ghost" id.
func _alternate_targets(graph: Dictionary) -> Dictionary:
	var targets: Dictionary = {"ghost": true}
	var keep: bool = true
	for id: String in graph["nodes"]:
		if keep:
			targets[id] = true
		keep = not keep
	return targets


# Asserts two {id: int} results hold the same entries, whatever order they were written in.
func _assert_same_entries(actual: Dictionary, expected: Dictionary, context: String) -> void:
	var actual_keys: Array = actual.keys()
	var expected_keys: Array = expected.keys()
	actual_keys.sort()
	expected_keys.sort()
	assert_array(actual_keys).override_failure_message(context).is_equal(expected_keys)
	for id: String in expected_keys:
		assert_int(int(actual[id])).override_failure_message(context).is_equal(int(expected[id]))


# ── 5,000-node chains: past the old 1024-frame limit ─────────────────────────


func test_longest_round_path_on_long_chain() -> void:
	var chain: Dictionary = _chain(CHAIN_LENGTH)
	assert_int(JourneyGraph.longest_round_path(chain, "c0")).is_equal(CHAIN_LENGTH)
	assert_int(JourneyGraph.longest_round_path(chain, "c4000")).is_equal(CHAIN_LENGTH - 4000)


func test_longest_round_path_on_long_cycle() -> void:
	# The back-edge onto the walk counts 0, so the whole ring is counted once.
	var ring: Dictionary = _chain(CHAIN_LENGTH, true)
	assert_int(JourneyGraph.longest_round_path(ring, "c0")).is_equal(CHAIN_LENGTH)


func test_max_nodes_on_path_on_long_chain() -> void:
	var chain: Dictionary = _chain(CHAIN_LENGTH)
	var targets: Dictionary = {}
	for i in range(0, CHAIN_LENGTH, 2):
		targets["c%d" % i] = true
	assert_int(JourneyGraph.max_nodes_on_path(chain, "c0", targets)).is_equal(targets.size())


func test_cycle_check_on_long_chain() -> void:
	assert_bool(JourneyGraph._find_cycle_nodes(_chain(CHAIN_LENGTH)).is_empty()).is_true()
	assert_array(JourneyGraph.validate_graph(_chain(CHAIN_LENGTH))).is_empty()


func test_cycle_check_on_long_cycle() -> void:
	var ring: Dictionary = _chain(CHAIN_LENGTH, true)
	assert_array(JourneyGraph._find_cycle_nodes(ring).keys()).is_equal(["c0"])
	var cycle_ids: Array = []
	for issue: Dictionary in JourneyGraph.validate_graph(ring):
		if issue["kind"] == "cycle":
			cycle_ids.append(issue["id"])
	assert_array(cycle_ids).is_equal(["c0"])


func test_layout_depths_on_long_chain() -> void:
	var chain: Dictionary = _chain(CHAIN_LENGTH)
	var depth: Dictionary = GraphLayout._depths(chain)
	assert_int(depth.size()).is_equal(CHAIN_LENGTH)
	assert_int(int(depth["c%d" % (CHAIN_LENGTH - 1)])).is_equal(CHAIN_LENGTH - 1)
	# The DFS fallback on its own (the topological pass answers an acyclic graph before it runs).
	var dfs_depth: Dictionary = {}
	GraphLayout._depth_dfs(chain, "c0", 0, dfs_depth, {})
	assert_int(int(dfs_depth["c%d" % (CHAIN_LENGTH - 1)])).is_equal(CHAIN_LENGTH - 1)


func test_layout_depths_on_long_cycle() -> void:
	# A reachable cycle sends _depths to the DFS, which must not overflow either.
	var depth: Dictionary = GraphLayout._depths(_chain(CHAIN_LENGTH, true))
	assert_int(depth.size()).is_equal(CHAIN_LENGTH)
	assert_int(int(depth["c%d" % (CHAIN_LENGTH - 1)])).is_equal(CHAIN_LENGTH - 1)


func test_seed_positions_on_long_chain() -> void:
	var chain: Dictionary = _chain(CHAIN_LENGTH)
	GraphLayout.seed_positions(chain)
	var last: Vector2 = chain["nodes"]["c%d" % (CHAIN_LENGTH - 1)]["pos"]
	assert_float(last.y).is_equal(float(CHAIN_LENGTH - 1) * GraphLayout.ROW_H)


# ── Same answers as the old recursive code ───────────────────────────────────


func test_longest_round_path_matches_recursive() -> void:
	for graph: Dictionary in _comparison_graphs():
		for from_id: String in _start_ids(graph):
			var expected: int = _old_longest_round_path(graph, from_id, {}, {})
			(
				assert_int(JourneyGraph.longest_round_path(graph, from_id))
				. override_failure_message("%s from '%s'" % [graph, from_id])
				. is_equal(expected)
			)


func test_max_nodes_on_path_matches_recursive() -> void:
	for graph: Dictionary in _comparison_graphs():
		var targets: Dictionary = _alternate_targets(graph)
		for from_id: String in _start_ids(graph):
			var expected: int = _old_max_nodes_on_path(graph, from_id, targets, {}, {})
			(
				assert_int(JourneyGraph.max_nodes_on_path(graph, from_id, targets))
				. override_failure_message("%s from '%s'" % [graph, from_id])
				. is_equal(expected)
			)


func test_find_cycle_nodes_matches_recursive_in_order() -> void:
	for graph: Dictionary in _comparison_graphs():
		var expected: Array = _old_find_cycle_nodes(graph).keys()
		(
			assert_array(JourneyGraph._find_cycle_nodes(graph).keys())
			. override_failure_message(str(graph))
			. is_equal(expected)
		)


# validate_graph appends its cycle issues in _find_cycle_nodes' order: the whole issue list must match a
# validate_graph whose cycle pass is the old recursive one.
func test_validate_graph_cycle_order_matches_recursive() -> void:
	for graph: Dictionary in _comparison_graphs():
		var expected_cycles: Array = []
		for id: String in _old_find_cycle_nodes(graph):
			expected_cycles.append(id)
		var actual_cycles: Array = []
		for issue: Dictionary in JourneyGraph.validate_graph(graph):
			if issue["kind"] == "cycle":
				actual_cycles.append(issue["id"])
		assert_array(actual_cycles).override_failure_message(str(graph)).is_equal(expected_cycles)


func test_layout_depths_match_recursive() -> void:
	for graph: Dictionary in _comparison_graphs():
		var expected: Dictionary = {}
		_old_depth_dfs(graph, str(graph.get("start", "")), 0, expected, {})
		_assert_same_entries(GraphLayout._depths(graph), expected, str(graph))


# The DFS on its own, from every start: same depths, written in the same order.
func test_depth_dfs_matches_recursive_in_order() -> void:
	for graph: Dictionary in _comparison_graphs():
		for from_id: String in _start_ids(graph):
			var expected: Dictionary = {}
			_old_depth_dfs(graph, from_id, 0, expected, {})
			var actual: Dictionary = {}
			GraphLayout._depth_dfs(graph, from_id, 0, actual, {})
			var context: String = "%s from '%s'" % [graph, from_id]
			assert_array(actual.keys()).override_failure_message(context).is_equal(expected.keys())
			assert_array(actual.values()).override_failure_message(context).is_equal(
				expected.values()
			)


# ── Reference: the old recursive versions ────────────────────────────────────
# Verbatim apart from their names and the JourneyGraph. prefix on node() / out_edges(). Kept only to
# compare against. They recurse once per node on a path, so never feed them a long chain.


static func _old_find_cycle_nodes(graph: Dictionary) -> Dictionary:
	var color: Dictionary = {}  # id -> 1 gray (on stack) · 2 black (finished)
	var found: Dictionary = {}
	for id: String in graph.get("nodes", {}):
		if not color.has(id):
			_old_cycle_dfs(graph, id, color, found)
	return found


static func _old_cycle_dfs(
	graph: Dictionary, id: String, color: Dictionary, found: Dictionary
) -> void:
	color[id] = 1
	for e: Dictionary in JourneyGraph.out_edges(graph, id):
		var to: String = str(e.get("to", ""))
		if to == "" or not (graph.get("nodes", {}) as Dictionary).has(to):
			continue
		if color.get(to, 0) == 1:
			found[to] = true  # back-edge onto a node still on the stack → cycle
		elif not color.has(to):
			_old_cycle_dfs(graph, to, color, found)
	color[id] = 2


static func _old_longest_round_path(
	graph: Dictionary, from_id: String, memo: Dictionary, seen: Dictionary
) -> int:
	if from_id == "" or seen.has(from_id):
		return 0
	if memo.has(from_id):
		return memo[from_id]
	seen[from_id] = true
	var here: int = (
		1 if (JourneyGraph.node(graph, from_id) as Dictionary).get("type", "") == "round" else 0
	)
	var best_rest: int = 0
	for e: Dictionary in JourneyGraph.out_edges(graph, from_id):
		best_rest = maxi(
			best_rest, _old_longest_round_path(graph, str(e.get("to", "")), memo, seen)
		)
	seen.erase(from_id)
	var total: int = here + best_rest
	memo[from_id] = total
	return total


static func _old_max_nodes_on_path(
	graph: Dictionary, from_id: String, targets: Dictionary, memo: Dictionary, seen: Dictionary
) -> int:
	if from_id == "" or seen.has(from_id):
		return 0
	if memo.has(from_id):
		return memo[from_id]
	seen[from_id] = true
	var here: int = 1 if targets.has(from_id) else 0
	var best_rest: int = 0
	for e: Dictionary in JourneyGraph.out_edges(graph, from_id):
		best_rest = maxi(
			best_rest, _old_max_nodes_on_path(graph, str(e.get("to", "")), targets, memo, seen)
		)
	seen.erase(from_id)
	var total: int = here + best_rest
	memo[from_id] = total
	return total


static func _old_depth_dfs(
	graph: Dictionary, id: String, d: int, depth: Dictionary, seen: Dictionary
) -> void:
	if id == "" or not (graph.get("nodes", {}) as Dictionary).has(id) or seen.has(id):
		return
	if depth.has(id) and int(depth[id]) >= d:
		return  # already reached by an equal-or-longer path
	depth[id] = d
	seen[id] = true
	for e: Dictionary in JourneyGraph.out_edges(graph, id):
		_old_depth_dfs(graph, str(e.get("to", "")), d + 1, depth, seen)
	seen.erase(id)


# ── Fork choices that end the run ──


func test_a_choice_connected_to_nothing_ends_the_run() -> void:
	var out: Array = [{"to": "n2"}, {"to": ""}, {}]
	assert_array(JourneyGraph.choices_that_end_the_run(out)).is_equal([1, 2])
	assert_array(JourneyGraph.choices_that_end_the_run([{"to": "n2"}])).is_empty()


func test_the_ending_choices_are_named_as_the_author_counts_them() -> void:
	assert_str(JourneyGraph.ending_choices_text([])).is_empty()
	assert_str(JourneyGraph.ending_choices_text([1])).is_equal("CHOICE 2 ENDS THE RUN")
	assert_str(JourneyGraph.ending_choices_text([0, 2])).is_equal("CHOICES 1, 3 END THE RUN")
