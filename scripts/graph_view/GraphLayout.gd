class_name GraphLayout
extends RefCounted

# ---------------------------------------------------------------------------
# GraphLayout — position helpers for the graph editor: `snap` (the one place the drag grid is
# applied, so it stays consistent everywhere) and `seed_positions`, a fallback layout for a graph
# that carries no authored positions.
#
# seed_positions is a FALLBACK: a freshly-migrated legacy journey has no positions, so this lays it
# out simply — row = longest-path depth from start, columns spread within a row (id-sorted). The
# builder seeds from GraphView.tree_positions (a port of the real tree layout, compact + centered)
# and authors drag from there; seed_positions' main live consumer is the runtime journey map of a
# legacy journey. A rough but non-overlapping start — not meant to reproduce the tree layout exactly.
#
# Keeping position decisions behind this seam (plus tree_positions) leaves room for the optional
# auto-layout (Sugiyama — GRAPH_EDITOR_OVERHAUL.md §9 / L5) to slot in later.
# ---------------------------------------------------------------------------

const COL_W: float = 320.0  # horizontal spacing between columns within a layer
const ROW_H: float = 140.0  # vertical spacing between layers
const GRID: float = 24.0  # snap grid for author drags (kept here as the layout authority)


# Assigns a "pos" (Vector2) to every node in `graph`, IN PLACE. A simple layered placement: each
# node's row is its longest-path depth from start (so a converged node sits below all of its
# predecessors), and within a row nodes spread left-to-right in a stable (id-sorted) order so the
# layout is the same run to run. Non-overlapping by construction (one column per node per row).
static func seed_positions(graph: Dictionary) -> void:
	var nodes: Dictionary = graph.get("nodes", {})
	var depth: Dictionary = _depths(graph)
	# Bucket node ids by row (= depth; unreachable nodes default to row 0), id-sorted for stability.
	var rows: Dictionary = {}  # int row -> Array[String]
	var ids: Array = nodes.keys()
	ids.sort()
	for id: String in ids:
		var r: int = int(depth.get(id, 0))
		if not rows.has(r):
			rows[r] = []
		(rows[r] as Array).append(id)
	# Each node: x = its column index within its row, y = its row.
	for r: int in rows:
		var layer: Array = rows[r]
		for c in layer.size():
			(nodes[layer[c]] as Dictionary)["pos"] = Vector2(float(c) * COL_W, float(r) * ROW_H)


# Snaps a position to the editor grid. The one place the grid size is applied, so it stays
# consistent between drag and seed/auto-layout.
static func snap(p: Vector2) -> Vector2:
	return Vector2(roundi(p.x / GRID) * GRID, roundi(p.y / GRID) * GRID)


# Longest-path depth (in nodes) from start to each node. DAG → terminates; `seen` backstops a
# malformed cycle. Longest (not shortest) so a node never sits at or above one that feeds it.
# The usual case, everything reachable from start being acyclic, is answered in topological order: in a
# DAG the pruned DFS below ends with every reached node at its longest-path depth, which is exactly what
# the topological pass computes, in linear time (the DFS re-walks a node's whole tail each time a longer
# path reaches it, which grows exponentially along a chain of uneven forks). Only a graph with a cycle
# reachable from start falls back to the DFS, whose answer there depends on its visiting order.
static func _depths(graph: Dictionary) -> Dictionary:
	var depth: Dictionary = _acyclic_depths(graph)
	if depth.is_empty():
		_depth_dfs(graph, str(graph.get("start", "")), 0, depth, {})
	return depth


# The longest-path depth of every node reachable from start, by Kahn's topological order over that
# reachable part; {} when start isn't a node or a cycle is reachable from it (the caller then runs the DFS).
static func _acyclic_depths(graph: Dictionary) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var start: String = str(graph.get("start", ""))
	if start == "" or not nodes.has(start):
		return {}
	var reach: Dictionary = JourneyGraph.reachable_ids(graph, start)
	var successors: Dictionary = {}  # id -> [target ids], one per edge (a repeated target repeats)
	var in_degree: Dictionary = {}
	for id: String in reach:
		if not nodes.has(id):
			continue  # a dangling edge target: not a node, so never given a depth
		successors[id] = []
		in_degree[id] = 0
	for id: String in successors:
		for e: Dictionary in JourneyGraph.out_edges(graph, id):
			var to: String = str(e.get("to", ""))
			if successors.has(to):
				(successors[id] as Array).append(to)
				in_degree[to] = int(in_degree[to]) + 1
	if int(in_degree[start]) != 0:
		return {}  # an edge back onto start closes a cycle
	var depth: Dictionary = {start: 0}
	var queue: Array[String] = [start]
	var head: int = 0  # the queue is walked, never shrunk
	while head < queue.size():
		var id: String = queue[head]
		head += 1
		for to: String in successors[id] as Array:
			depth[to] = maxi(int(depth.get(to, 0)), int(depth[id]) + 1)
			in_degree[to] = int(in_degree[to]) - 1
			if int(in_degree[to]) == 0:
				queue.append(to)
	if queue.size() != successors.size():
		return {}  # some reachable node never ran out of predecessors → it sits on a cycle
	return depth


# The pruned DFS, kept for graphs with a reachable cycle. Iterative: a recursive walk needs one GDScript
# frame per node on the path and overflowed the 1024-frame stack on a 1,000+ node journey. The explicit
# stack visits nodes and edges in the order the recursion did, so `depth` comes out the same.
static func _depth_dfs(
	graph: Dictionary, id: String, d: int, depth: Dictionary, seen: Dictionary
) -> void:
	var nodes: Dictionary = graph.get("nodes", {})
	if not _enter_depth(nodes, id, d, depth, seen):
		return
	# One entry per node on the current path: its id, its out-edges and the next edge to follow.
	var path_ids: Array[String] = [id]
	var path_edges: Array[Array] = [JourneyGraph.out_edges(graph, id)]
	var path_next_edge: Array[int] = [0]
	while not path_ids.is_empty():
		var top: int = path_ids.size() - 1
		var edges: Array = path_edges[top]
		var edge_index: int = path_next_edge[top]
		if edge_index >= edges.size():
			seen.erase(path_ids[top])
			path_ids.pop_back()
			path_edges.pop_back()
			path_next_edge.pop_back()
			continue
		path_next_edge[top] = edge_index + 1
		var edge: Dictionary = edges[edge_index]
		var to: String = str(edge.get("to", ""))
		# The node's depth is the one recorded on entry: nothing can raise it while it is on the path,
		# because any path back to it would pass through `seen`.
		if _enter_depth(nodes, to, int(depth[path_ids[top]]) + 1, depth, seen):
			path_ids.append(to)
			path_edges.append(JourneyGraph.out_edges(graph, to))
			path_next_edge.append(0)


# The DFS's entry test and bookkeeping for reaching `id` at depth `d`: false (and nothing recorded) for an
# end, a missing node, a node already on the path, or one already reached by an equal-or-longer path.
static func _enter_depth(
	nodes: Dictionary, id: String, d: int, depth: Dictionary, seen: Dictionary
) -> bool:
	if id == "" or not nodes.has(id) or seen.has(id):
		return false
	if depth.has(id) and int(depth[id]) >= d:
		return false  # already reached by an equal-or-longer path
	depth[id] = d
	seen[id] = true
	return true


# ── Auto-layout (Sugiyama-style "Arrange") ───────────────────────────────────
# Assigns every node a tidy layered position IN PLACE, replacing manual positions (the builder's
# "Arrange" action; undoable there). Rows = longest-path depth; in-row order is chosen to reduce edge
# crossings (median heuristic); x is aligned to each node's neighbours (iterative barycenter with
# overlap removal) and the whole graph is centred on x=0. Deterministic (id-sorted seeds), so
# re-arranging twice gives the same result.
const LAYOUT_PASSES: int = 4


static func auto_layout(graph: Dictionary) -> void:
	var nodes: Dictionary = graph.get("nodes", {})
	if nodes.is_empty():
		return
	var adj: Dictionary = _adjacency(graph)
	var layer: Dictionary = _assign_layers(graph, adj)
	var layers: Array = _build_layers(nodes, layer)
	# Loop-aware: each Loop's body (Start + End + the nodes between them) shares a cluster id, so crossing
	# reduction keeps the whole body together in every row instead of scattering a fork's branches — that
	# keeps the drawn Loop band tight around its own nodes and off unrelated ones.
	var cluster: Dictionary = _loop_clusters(graph, adj)
	_reduce_crossings(layers, adj, cluster)
	var x: Dictionary = _assign_x(layers, adj)
	for l_idx in layers.size():
		for id: String in layers[l_idx]:
			(nodes[id] as Dictionary)["pos"] = Vector2(float(x[id]), float(l_idx) * ROW_H)


# Arranges only the nodes `ids`, by the links among them, and keeps the group where it was: the arranged block's
# horizontal centre and top edge land where the selection's were, moved by whole grid steps so the layout inside it
# stays exact. Every other node stays put, so the block can end up overlapping one. Fewer than two nodes: no change.
static func auto_layout_nodes(graph: Dictionary, ids: Array) -> void:
	var nodes: Dictionary = graph.get("nodes", {})
	var chosen: Dictionary = {}  # the same node dictionaries, so the layout writes their positions in place
	for id: Variant in ids:
		if nodes.has(str(id)):
			chosen[str(id)] = nodes[str(id)]
	if chosen.size() < 2:
		return
	var before: Rect2 = _position_bounds(chosen)
	# Links to nodes outside the selection are ignored: _adjacency drops edges to targets it wasn't given.
	auto_layout({"nodes": chosen})
	var after: Rect2 = _position_bounds(chosen)
	var shift: Vector2 = snap(
		Vector2(before.get_center().x - after.get_center().x, before.position.y - after.position.y)
	)
	for id: String in chosen:
		var node: Dictionary = chosen[id]
		node["pos"] = (node.get("pos", Vector2.ZERO) as Vector2) + shift


# The box around the nodes' positions (their top-left corners).
static func _position_bounds(nodes: Dictionary) -> Rect2:
	var bounds: Rect2 = Rect2()
	var first: bool = true
	for id: String in nodes:
		var pos: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
		if first:
			bounds = Rect2(pos, Vector2.ZERO)
			first = false
		else:
			bounds = bounds.expand(pos)
	return bounds


# Predecessor + successor id lists per node (edges to missing/empty targets ignored).
static func _adjacency(graph: Dictionary) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var preds: Dictionary = {}
	var succ: Dictionary = {}
	for id: String in nodes:
		preds[id] = []
		succ[id] = []
	for id: String in nodes:
		for e: Dictionary in JourneyGraph.out_edges(graph, id):
			var to: String = str(e.get("to", ""))
			if to != "" and nodes.has(to):
				(succ[id] as Array).append(to)
				(preds[to] as Array).append(id)
	return {"preds": preds, "succ": succ}


# Longest-path layer per node (sources at 0) via Kahn's topological order. A node left unreached
# (only if a cycle slipped past the draw-time guard) defaults to layer 0.
static func _assign_layers(graph: Dictionary, adj: Dictionary) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var succ: Dictionary = adj["succ"]
	var indeg: Dictionary = {}
	for id: String in nodes:
		indeg[id] = (adj["preds"][id] as Array).size()
	var queue: Array = []
	for id: String in nodes:
		if int(indeg[id]) == 0:
			queue.append(id)
	queue.sort()
	var layer: Dictionary = {}
	var qi: int = 0
	while qi < queue.size():
		var id: String = queue[qi]
		qi += 1
		if not layer.has(id):
			layer[id] = 0
		for to: String in succ[id] as Array:
			layer[to] = maxi(int(layer.get(to, 0)), int(layer[id]) + 1)
			indeg[to] = int(indeg[to]) - 1
			if int(indeg[to]) == 0:
				queue.append(to)
	for id: String in nodes:
		if not layer.has(id):
			layer[id] = 0
	return layer


# Groups node ids into per-layer arrays (index = layer), id-sorted for a deterministic start order.
static func _build_layers(nodes: Dictionary, layer: Dictionary) -> Array:
	var max_layer: int = 0
	for id: String in nodes:
		max_layer = maxi(max_layer, int(layer[id]))
	var layers: Array = []
	for _i in max_layer + 1:
		layers.append([])
	var ids: Array = nodes.keys()
	ids.sort()
	for id: String in ids:
		(layers[int(layer[id])] as Array).append(id)
	return layers


# Median-heuristic crossing reduction: a few down+up passes, each ordering a layer by the median
# position of its neighbours in the adjacent (already-ordered) layer. `cluster` keeps Loop bodies grouped.
static func _reduce_crossings(layers: Array, adj: Dictionary, cluster: Dictionary) -> void:
	for _i in LAYOUT_PASSES:
		for l_idx in range(1, layers.size()):
			_order_layer(layers, l_idx, l_idx - 1, adj["preds"], cluster)
		for l_idx in range(layers.size() - 2, -1, -1):
			_order_layer(layers, l_idx, l_idx + 1, adj["succ"], cluster)


static func _order_layer(
	layers: Array, l_idx: int, ref_idx: int, neigh: Dictionary, cluster: Dictionary
) -> void:
	var ref_pos: Dictionary = {}
	var ref_layer: Array = layers[ref_idx]
	for i in ref_layer.size():
		ref_pos[ref_layer[i]] = i
	var keyed: Array = []
	var cur: Array = layers[l_idx]
	for i in cur.size():
		var id: String = cur[i]
		var positions: Array = []
		for n: String in neigh[id] as Array:
			if ref_pos.has(n):
				positions.append(int(ref_pos[n]))
		positions.sort()
		var key: float = _median(positions) if not positions.is_empty() else float(i)
		keyed.append({"id": id, "key": key, "idx": i})
	# A Loop body's nodes share a cluster id; the whole cluster moves as one block (keyed on its members'
	# smallest median in this row) so its nodes stay contiguous instead of being split by outside nodes.
	# Non-clustered nodes are their own singleton cluster, so they still order by their own median.
	var group_key: Dictionary = {}
	for k: Dictionary in keyed:
		var cid: String = str(cluster.get(k["id"], k["id"]))
		if not group_key.has(cid) or k["key"] < float(group_key[cid]):
			group_key[cid] = k["key"]
	keyed.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var ca: String = str(cluster.get(a["id"], a["id"]))
			var cb: String = str(cluster.get(b["id"], b["id"]))
			var ga: float = float(group_key[ca])
			var gb: float = float(group_key[cb])
			if not is_equal_approx(ga, gb):
				return ga < gb
			if ca != cb:
				return ca < cb  # different clusters, same block position → stable by cluster id
			if not is_equal_approx(float(a["key"]), float(b["key"])):
				return a["key"] < b["key"]
			return a["idx"] < b["idx"]
	)
	var ordered: Array = []
	for k: Dictionary in keyed:
		ordered.append(k["id"])
	layers[l_idx] = ordered


# Cluster id per node for loop-aware layout: every node in a Loop's body (Start + End + the nodes on a
# path between them) maps to that Loop's End id; nodes in no loop are absent (they cluster as singletons).
# loop_to is data, not an edge, so the body is found purely from forward flow — descendants of the Start
# that are also ancestors of the End.
static func _loop_clusters(graph: Dictionary, adj: Dictionary) -> Dictionary:
	var nodes: Dictionary = graph.get("nodes", {})
	var succ: Dictionary = adj["succ"]
	var preds: Dictionary = adj["preds"]
	var cluster: Dictionary = {}
	for end_id: String in nodes:
		if str((nodes[end_id] as Dictionary).get("type", "")) != "loop_end":
			continue
		var start_id: String = str(
			((nodes[end_id] as Dictionary).get("data", {}) as Dictionary).get("loop_to", "")
		)
		if start_id == "" or not nodes.has(start_id):
			continue
		var down: Dictionary = _reach(start_id, succ)
		var up: Dictionary = _reach(end_id, preds)
		cluster[start_id] = end_id
		cluster[end_id] = end_id
		for nid: String in down:
			if up.has(nid):
				cluster[nid] = end_id
	return cluster


# Set (Dictionary-as-set) of node ids reachable from `from_id` along the given adjacency (succ or preds).
static func _reach(from_id: String, adjmap: Dictionary) -> Dictionary:
	var seen: Dictionary = {}
	var stack: Array = [from_id]
	while not stack.is_empty():
		var id: String = str(stack.pop_back())
		if seen.has(id):
			continue
		seen[id] = true
		for n: Variant in adjmap.get(id, []):
			stack.append(str(n))
	return seen


static func _median(sorted_positions: Array) -> float:
	var n: int = sorted_positions.size()
	if n == 0:
		return 0.0
	if n % 2 == 1:
		return float(sorted_positions[n / 2])
	return (float(sorted_positions[n / 2 - 1]) + float(sorted_positions[n / 2])) * 0.5


# X per node: start at order-index spacing, then a few barycenter passes (toward the neighbour
# average, then push right to keep COL_W spacing in order), then centre the graph on x=0.
static func _assign_x(layers: Array, adj: Dictionary) -> Dictionary:
	var x: Dictionary = {}
	for l_idx in layers.size():
		var lay: Array = layers[l_idx]
		for i in lay.size():
			x[lay[i]] = float(i) * COL_W
	for _i in LAYOUT_PASSES:
		for l_idx in range(1, layers.size()):
			_align_layer(layers[l_idx], adj["preds"], x)
		for l_idx in range(layers.size() - 2, -1, -1):
			_align_layer(layers[l_idx], adj["succ"], x)
	_center_x(layers, x)
	return x


static func _align_layer(layer: Array, neigh: Dictionary, x: Dictionary) -> void:
	for i in layer.size():
		var id: String = layer[i]
		var ns: Array = neigh[id]
		var want: float = float(x[id])
		if not ns.is_empty():
			var total: float = 0.0
			for n: String in ns:
				total += float(x[n])
			want = total / float(ns.size())
		if i > 0:
			want = maxf(want, float(x[layer[i - 1]]) + COL_W)
		x[id] = want


static func _center_x(layers: Array, x: Dictionary) -> void:
	var min_x: float = INF
	var max_x: float = -INF
	for l_idx in layers.size():
		for id: String in layers[l_idx]:
			min_x = minf(min_x, float(x[id]))
			max_x = maxf(max_x, float(x[id]))
	if min_x == INF:
		return
	var shift: float = -(min_x + max_x) * 0.5
	for id: String in x:
		x[id] = float(x[id]) + shift
