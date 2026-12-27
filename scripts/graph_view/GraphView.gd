class_name GraphView
extends Control

# ---------------------------------------------------------------------------
# GraphView.gd
# Renders a free-form journey graph: each node placed at its saved pos, edges
# drawn from every node's out-list. The builder drives editing (select / drag /
# wire) and the player-facing journey map reuses it read-only (map_mode).
#
# Public API:
#   set_graph(graph: Dictionary)   — sets the graph model and rebuilds
#   refresh()                      — rebuilds from the current model
# Signals (see declarations below):
#   graph_selection_changed(ids)   — the selected-node set changed
#   connect_target_picked(node_id) — a node was clicked while wiring an edge
# ---------------------------------------------------------------------------

const NODE_WIDTH: float = 200.0
const NODE_HEIGHT: float = 64.0
# Marker badges sit just above the node's top border — this far clear of it, and in from its right end —
# so they never cover the node's title.
const MARKER_BADGE_GAP: float = 3.0
const MARKER_BADGE_INSET: float = 10.0
# Badge glyphs at the size of the node's own title, so they stay readable when the canvas is zoomed out.
const MARKER_GLYPH_SIZE: int = 15
const V_GAP: float = 40.0
const H_GAP: float = 36.0
const PATH_LABEL_HEIGHT: float = 32.0
const ZOOM_MIN: float = 0.15
const ZOOM_MAX: float = 4.0
const ZOOM_STEP: float = 0.1
# Screen-space top margin when framing the graph at the top-center of the view.
const VIEW_TOP_MARGIN: float = 40.0
# Padding kept around the content when fit-to-view frames the whole graph.
const FIT_PADDING: float = 60.0
# Minimum canvas extent, and extra margin added around the laid-out content. The
# canvas is grown to fit tall/wide journeys so its draw (the edges) is never
# culled — see the cull rect notes in GraphCanvas.
const CANVAS_MIN_SIZE: float = 8000.0
const CANVAS_CONTENT_MARGIN: float = 600.0

# Builder performance probe. Flip to true to print one "[builder-perf]" line per editor layout (and one
# per side-panel rebuild, from JourneyBuilder) to the Godot output, split into the sections worth
# watching on a big journey, plus one "canvas draw" line a second while the canvas is redrawing (pan, zoom,
# hover restyles). Leave it false for normal use — when off nothing is printed.
const PERF_PROBE: bool = false
# A/B switch for pan / zoom redraws. false: a pan or zoom step only moves and scales the canvas — its drawn
# edges, bands and backdrops are kept by the renderer, which applies the new transform to them. true: every
# step also redraws the whole canvas, as the builder always used to. Flip it to true if edges ever flicker
# or vanish while panning or zooming (and say so — that would mean the cull rect in GraphCanvas is wrong).
const REDRAW_CANVAS_ON_PAN: bool = false
# Time spent tearing the canvas down in refresh(), carried over to the deferred layout that follows so
# the probe line can report it. Summed when several refreshes queue up before one layout runs.
var _perf_teardown_usec: int = 0

# Escape hatch for control reuse. true: a layout keeps every node, frame, comment and handle control whose
# inputs have not changed (only its position is re-applied) and rebuilds just the rest. false: every layout
# tears the whole canvas down and builds it again, exactly as before reuse existed — flip it to rule reuse
# in or out when the canvas shows something stale. The one-layout-per-frame guard applies either way.
const REUSE_NODE_CONTROLS: bool = true
# One deferred layout per frame. refresh() marks a layout as wanted and queues _do_layout only if none is
# queued yet, so several refreshes in one frame (create-then-select; set_graph + set_fog) lay out once.
# _rebuild_now() lays out on the spot and clears the want, which turns an already-queued call into a no-op.
var _layout_pending: bool = false
var _layout_call_queued: bool = false
# What each kept control was built from, as a hash of every input its build reads (see _layout_graph). A
# control is reused while its signature still matches. Never includes positions — those are re-applied.
var _node_signatures: Dictionary = {}  # node_id -> int, parallel to _node_ctrls
var _frame_signatures: Array = []  # parallel to _frame_ctrls
var _comment_signatures: Array = []  # parallel to _comment_ctrls
# node_id -> {signature: int, handles: Array, aftercare: Panel or null}. `handles` is the node's out-handles
# then its aftercare handle, in the order they sit on the canvas; each carries its offset from the node.
var _node_handles: Dictionary = {}
const HANDLE_OFFSET_META: StringName = &"node_offset"
var _line_chip_ctrls: Array = []  # the ± STATE chip stacks on lines — rebuilt with the edges
# The overlay a node control currently wears (see _apply_node_overlay), kept ON the control so a rebuilt
# control starts with nothing applied: the hash of what was applied, and the chips it added to the card.
const OVERLAY_SIGNATURE_META: StringName = &"overlay_signature"
const OVERLAY_CHIPS_META: StringName = &"overlay_chips"
# Every key of a graph node that node_content_hash leaves out. Only the position: it is re-applied to a kept
# control every layout, edges and bands are measured from the controls, and no warning checker reads it.
const NODE_HASH_IGNORED_KEYS: Array = ["pos"]
# node_id -> node_content_hash, worked out once at the start of each layout and shared with the builder's
# warning signature (node_content_hashes_for) while that layout runs. Empty outside a layout.
var _layout_node_hashes: Dictionary = {}
var _layout_node_hashes_live: bool = false
# What the edge list, the loop bands and the ± STATE line chips were last built from (_edge_inputs_signature).
# While it holds, a layout keeps all three as they are and the canvas is not redrawn for them.
var _edges_signature: int = 0
var _edges_signature_known: bool = false
# Loop bodies kept across layouts while the graph's structure holds (see _loop_structure_signature):
# End id -> {start, body}, and the predecessor map they were walked with, built on first need.
var _loop_body_cache: Dictionary = {}
var _loop_body_structure: int = 0
var _loop_body_structure_known: bool = false
var _loop_predecessors: Dictionary = {}
var _loop_predecessors_built: bool = false

# Read-only "map mode" (player-facing journey map): suppresses editing affordances
# (node selection / drag wiring) while keeping pan/zoom. Set before set_graph().
# Adds the "you are here" marker API.
var map_mode: bool = false
# The journey's style, for the player's map only (MapStyle), or null: the builder's canvas and an exported picture
# of the map are never given one, and stay the app's. Set before set_graph.
var journey_look: JourneyStyle = JourneyStyle.app_style()

# Pan / zoom state
var _pan_offset: Vector2 = Vector2(40, 40)
var _zoom: float = 1.0
var _panning: bool = false
# Keyboard panning (builder only — the map/end-screen leave it off). Arrows or WASD scroll the
# canvas at a steady on-screen rate; screen-space so the feel is the same at any zoom.
var keyboard_pan_enabled: bool = false
const KEY_PAN_SPEED: float = 1100.0  # screen px / second
var _last_mouse: Vector2 = Vector2.ZERO
var _has_initial_center: bool = false

# Auto-layout artefacts (rebuilt on refresh).
# Edges: list of {from: Vector2, to: Vector2, color: Color, dashed?: bool}
var _edges: Array = []

# Region bands drawn beneath the edges/nodes — one per Loop pair: {rect: Rect2, color: Color}.
var _bands: Array = []

# Map backdrops (a journey's location images, a stack drawn beneath everything in canvas-local space). The
# editor can toggle a reposition mode on ONE layer: a full-view catcher turns left-drag into "move that
# layer" without disturbing the nodes. Emits backdrop_moved(index, offset) on release so the builder can
# persist it. _backdrops mirrors what's on the canvas so drags/transforms can mutate in place.
signal backdrop_moved(index: int, offset: Vector2)
var _backdrops: Array = []  # [{texture, offset, scale, opacity}]
var _backdrop_catcher: Control = null
var _backdrop_dragging: bool = false
var _reposition_index: int = -1  # which layer the catcher drags; -1 = off

# The free-form graph model (GRAPH_EDITOR_OVERHAUL.md): {start, nodes:{id:{type,data,pos,out}}}.
# Rendered by _layout_graph — nodes at their saved pos, edges from each node's out-list.
var _graph_model: Dictionary = {}
# Fog of war (player map only): when on, visited nodes render in full, nodes within _fog_depth out-edge
# hops of the visited trail render as "?" ghosts, and everything else is hidden. Recomputed each layout.
var _fog_enabled: bool = false
var _fog_depth: int = 1  # ghost levels revealed beyond the visited trail (< 0 = whole structure)
var _fog_revealed: Dictionary = {}  # node_id -> true (discovered this run; full render)
var _fog_ghost: Dictionary = {}  # node_id -> true (within _fog_depth of the trail; "?" ghost render)
var _selected_ids: Array = []  # selected node ids (graph mode) — drives the highlight + group ops
var _current_layout_node_id: String = ""  # transient: the node _make_node is building (graph mode)
var _node_ctrls: Dictionary = {}  # node_id -> Control (graph mode), for live drag moves
var _node_warnings: Dictionary = {}  # node_id -> soft-validation summary (author badge); pulled per layout
var warning_provider: Callable = Callable()  # builder hook → {node_id: warning}; called each layout (editor only)
var finish_id_provider: Callable = Callable()  # builder hook → the FINISH aftercare-entry node id; badged each layout
# Builder hook → the other nodes a run can begin at (a sequel's STARTS FROM nodes): what they lead to is
# journey, not an island, on the journey/aftercare divide. Called each layout (editor only).
var entry_points_provider: Callable = Callable()
# Builder hook → the nodes that are new or changed since the last save, {node_id: CHANGE_ADDED or
# CHANGE_CHANGED}, marked on their top edge (the change view). {} while its marks are off. Called each
# layout (editor only).
var change_provider: Callable = Callable()
const CHANGE_ADDED: String = "added"
const CHANGE_CHANGED: String = "changed"
var _node_changes: Dictionary = {}  # node_id -> its change mark; pulled per layout
# Traffic heatmap (audit Monte-Carlo results): {nodes: {id: pct}, edges: {"id:ei": pct}}.
# Non-empty → editor edges are tinted/thickened by traffic share and nodes get a % chip.
# Never rendered in map_mode (player map / image export). Set via set_traffic({}) to clear.
var _traffic: Dictionary = {}
# ± STATE overlay: where counters and flags change and are checked (JourneyData.state_marks_in_graph).
# The builder hands back {marks, focus} each layout, so it follows every edit live; `focus` is "" for
# ALL, or one "kind:name" whose untouched nodes and edges are dimmed. Never rendered in map_mode.
var state_provider: Callable = Callable()

# The journey's mini-game library as {definition id: {name, kind}}, so a mini-game node (which stores
# only the id of the game it plays) can show that game's name. Refreshed from minigame_provider on every
# layout when one is set (the builder, where the library changes under the canvas); otherwise set once
# by whoever shows the graph (the player map).
var minigame_lookup: Dictionary = {}
var minigame_provider: Callable = Callable()
const MINIGAME_KIND_LABELS: Dictionary = {
	SafeCrackerGame.KIND: "SAFE-CRACKER",
	DoubleOrNothingGame.KIND: "DOUBLE OR NOTHING",
	QuickTimeEventGame.KIND: "QUICK-TIME EVENT",
	StopTheBarGame.KIND: "STOP THE BAR",
	HoldReleaseGame.KIND: "HOLD & RELEASE",
	PushYourLuckGame.KIND: "PUSH YOUR LUCK",
	ShellGame.KIND: "SHELL GAME",
	EchoGame.KIND: "ECHO",
	MemoryPairsGame.KIND: "MEMORY PAIRS",
	SlidePuzzleGame.KIND: "SLIDE PUZZLE",
	QuizGame.KIND: "QUIZ",
	RedLightGame.KIND: "RED LIGHT, GREEN LIGHT",
}
var _state_marks: Dictionary = {}
var _state_focus: String = ""
# Route recap overlay (end-of-run ceremony): the run's taken path renders
# bright + thick, everything off it ghosted. Unlike the traffic heatmap this
# DOES render in map_mode — the end screen is a map-mode consumer.
var _route_nodes: Dictionary = {}  # node_id -> true (visited)
var _route_edges: Dictionary = {}  # "src_id>to_id" -> true (taken)
var _connect_mode: bool = false  # builder is wiring an edge — a node click is a target, not a drag

# Node-drag state. A plain press on a node arms a drag of the whole selection; _input tracks
# motion/release globally so it survives the cursor leaving the node.
var _dragging_node: String = ""  # the pressed node, or "" when no drag is armed
var _drag_moved: bool = false  # did the drag actually move (vs a plain click)?
var _drag_started: bool = false  # has the drag emitted nodes_drag_started yet (one undo per drag)?

# Comment (sticky-note) drag state — mirrors the node-drag model above.
var _comment_ctrls: Array = []  # index -> Control, rebuilt each layout
var _dragging_comment: int = -1  # the pressed comment index, or -1 when none
var _comment_drag_moved: bool = false
var _comment_drag_started: bool = false
var _selected_comments: Array = []  # comment indices grabbed by a marquee — move + delete with the nodes
var _selected_frames: Array = []  # group indices picked into the selection (get_selected_frames)

# Group-frame drag/resize state — a labelled rectangle that moves the nodes inside it.
var _frame_ctrls: Array = []  # index -> Control, rebuilt each layout
var _collapsed_frame_of: Dictionary = {}  # node_id -> its collapsed group's bar Control (edges reroute to it)
var _dragging_frame: int = -1  # the frame being moved (by its header), or -1
var _frame_drag_moved: bool = false
var _frame_drag_started: bool = false
var _frame_drag_node_ids: Array = []  # nodes captured inside the frame at drag start
var _frame_drag_comment_indices: Array = []  # sticky-notes inside the frame at drag start — move with it
var _resizing_frame: int = -1  # the frame being resized (by its corner grip), or -1
var _frame_resize_started: bool = false
var _drag_collapse_to: String = ""  # plain-press on a multi-selected node → collapse to it on release-no-move

# Drag-to-connect state (dragging from a node's out-handle to a target node). _input tracks the
# motion/release globally, like the node drag; _draw renders the rubber-band line.
const HANDLE_SIZE: float = 16.0
var _connect_drag_active: bool = false
var _connect_drag_source: String = ""  # the node the edge starts from
var _connect_drag_edge_idx: int = -1  # fork choice index, or -1 for a regular node's single out-edge
var _connect_drag_from: Vector2 = Vector2.ZERO  # canvas-space handle position (line start)
var _connect_drag_to: Vector2 = Vector2.ZERO  # canvas-space cursor position (line end)
var _connect_drag_target: String = ""  # node under the cursor (the drop target), or ""
var _connect_drag_invalid: Dictionary = {}  # node ids that can't be targets (source + ancestors → would cycle)

# Aftercare links (a round's "I came" target — JourneyGraph.AFTERCARE_KEY). Each round gets a second handle
# on its RIGHT side for them, revealed on hover / selection and kept once wired; the links draw dashed
# rose and faint, lighting up while either end is hovered or selected. Editor only — never on the map.
# A press and release on an out-handle closer together than this, in canvas pixels, is a click, not a drag.
const HANDLE_CLICK_SLOP: float = 6.0
const AFTERCARE_EDGE_IDX: int = -2  # edge_drawn's edge_idx for a drag from an aftercare handle
const AFTERCARE_FAINT_ALPHA: float = 0.25  # an unfocused aftercare link's opacity
var _aftercare_handles: Dictionary = {}  # round id -> its aftercare handle (rebuilt each layout)
# node id -> the aftercare link edges touching it, as either end (rebuilt with the edges each layout), so a
# hover change restyles just those instead of scanning every edge on the canvas.
var _aftercare_edges_of: Dictionary = {}
var _hovered_node: String = ""  # node under the cursor — reveals its handle, lights its links
var _hovered_aftercare_handle: String = ""  # round whose aftercare handle is under the cursor
var _journey_ids: Dictionary = {}  # nodes the main journey reaches (rebuilt each layout)
var _aftercare_set: Dictionary = {}  # nodes inside an aftercare sequence (rebuilt each layout)

# Marquee (box-select) state. The corner it was started from is kept on the canvas, not the screen, so the box
# stays anchored there while the view scrolls (edge scroll, wheel, middle-drag, keys); the other corner is the
# cursor, in GraphView-local (screen) space.
var _marquee_active: bool = false
var _marquee_additive: bool = false  # Ctrl/Shift held at drag start → add to the selection
var _marquee_start_on_canvas: Vector2 = Vector2.ZERO
var _marquee_end: Vector2 = Vector2.ZERO
const MARQUEE_DRAG_THRESHOLD: float = 6.0
# A marquee dragged within this many screen px of an edge (or past it) scrolls the view that way, faster the
# further in, up to twice the speed once the cursor is a whole zone past the edge.
const MARQUEE_EDGE_ZONE: float = 48.0
const MARQUEE_EDGE_SCROLL_SPEED: float = 900.0  # screen px / second at the edge itself

# Emitted when the selected-node set changes (click / ctrl-click / shift-click / marquee / clear /
# programmatic select). The builder mirrors it + drives the side panel (0 → journey info, 1 → node
# editor, 2+ → multi-select panel).
signal graph_selection_changed(ids: Array)
# A node was clicked while connect mode is armed — the builder wires the edge to it.
signal connect_target_picked(node_id: String)
# A node drag actually started moving — the builder snapshots for undo (one entry per drag).
signal nodes_drag_started
# An out-handle was dragged onto a target node — the builder wires source→target (edge_idx = fork
# choice, or -1 for a regular node's single out-edge), reusing its connect validation + undo.
# A fork choice's out-handle was clicked rather than dragged: the builder opens that choice's editor.
signal fork_choice_clicked(fork_id: String, edge_idx: int)
signal edge_drawn(source_id: String, edge_idx: int, target_id: String)  # edge_idx AFTERCARE_EDGE_IDX = an aftercare link

# A sticky-note comment was clicked (a press with no drag) — the builder shows its editor.
signal comment_clicked(index: int)

# A group frame was clicked or dragged — the builder shows its editor.
signal frame_clicked(index: int)

# A group frame's collapse chevron was pressed — the builder toggles it (undoable).
signal frame_toggle_collapse(index: int)

# Right-click on empty canvas — the builder opens a context menu (add node/note/group at the cursor).
# Carries the world-space position under the cursor so created items land where the author clicked.
signal canvas_context_menu_requested(world_position: Vector2)

# Right-click on a node → the builder shows that node's context menu (e.g. Set as start).
signal node_context_menu_requested(node_id: String)

# "You are here" marker (map mode). A glowing ring around the current node, child
# of _canvas so it pans/zooms with the graph.
const MARKER_PAD: float = 9.0
var _marker: Panel = null
var _marker_color: Color = UITheme.PURPLE_BRIGHT

# Background grid + edges live on _canvas. Nodes are added as children of _canvas
# so they pan/zoom together with edges.
@onready var _canvas: Control = $Canvas

# Centered onboarding hint, shown only while the journey is empty. Lives on the
# GraphView (not _canvas) so it stays put regardless of pan/zoom.
var _empty_hint: Label = null


func _ready() -> void:
	clip_contents = true
	# Make sure we receive input events for pan/zoom.
	mouse_filter = Control.MOUSE_FILTER_PASS
	# Start with a large bounding rect; _resize_canvas_to_content grows it to fit
	# the actual layout so the edge draw is never culled on tall/wide journeys.
	# (A canvas item whose rect leaves the viewport is skipped entirely, which
	# would drop every edge at once while the per-node child controls survive.)
	_canvas.custom_minimum_size = Vector2(CANVAS_MIN_SIZE, CANVAS_MIN_SIZE)
	_canvas.size = Vector2(CANVAS_MIN_SIZE, CANVAS_MIN_SIZE)

	_empty_hint = Label.new()
	_empty_hint.text = "Drop videos or a folder here to auto-create rounds,\nor use  ADD NODE  in the side panel."
	_empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_hint.anchor_right = 1.0
	_empty_hint.anchor_bottom = 1.0
	_empty_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	_empty_hint.add_theme_font_size_override("font_size", 16)
	_empty_hint.visible = false
	add_child(_empty_hint)


# Render entry: set the graph model and rebuild — nodes at their saved positions,
# edges from out-lists. See _layout_graph.
func set_graph(graph: Dictionary) -> void:
	_graph_model = graph
	refresh()


# Player-map fog of war: reveal `discovered` nodes (full) plus every node within `depth` out-edge hops of
# them ("?" ghosts), hiding the rest. depth < 0 ghosts the whole structure. Re-renders; call again with a
# grown `discovered` set as the player progresses. The ghost set is derived at layout time by BFS.
func set_fog(enabled: bool, discovered: Array, depth: int = 1) -> void:
	_fog_enabled = enabled
	_fog_depth = depth
	_fog_revealed = {}
	for id in discovered:
		_fog_revealed[str(id)] = true
	refresh()


func refresh() -> void:
	_prepare_canvas_for_layout()

	# Onboarding hint only while the graph has no nodes (else it overlays the graph).
	if _empty_hint:
		_empty_hint.visible = (_graph_model.get("nodes", {}) as Dictionary).is_empty()

	# Apply pan/zoom transform to the canvas.
	_apply_transform()

	# Lay out the graph deferred: this often runs from inside a canvas control's own input callback, and
	# every refresh in the rest of this frame folds into the same layout.
	_layout_pending = true
	if not _layout_call_queued:
		_layout_call_queued = true
		call_deferred("_do_layout")


func _do_layout() -> void:
	_layout_call_queued = false
	if not _layout_pending:
		return  # _rebuild_now() already laid out everything asked for since this was queued
	_layout_pending = false
	_layout_graph()


# What has to happen before any layout. Without reuse that is the full teardown. With it, only the "you are
# here" marker goes, as it always did on a refresh — map callers place it again afterwards (set_marker_at);
# everything else is reconciled by the layout itself.
func _prepare_canvas_for_layout() -> void:
	var teardown_start: int = Time.get_ticks_usec()
	if REUSE_NODE_CONTROLS:
		if is_instance_valid(_marker):
			_marker.queue_free()
	else:
		_tear_down_canvas()
	_perf_teardown_usec += Time.get_ticks_usec() - teardown_start


# Frees every control on the canvas and forgets what pointed at them. queue_free rather than an
# immediate free, because this can run from inside one of those controls' own input callbacks (a
# selection click, a connect click that pushes undo); they are gone before the next frame draws.
func _tear_down_canvas() -> void:
	for c in _canvas.get_children():
		c.queue_free()
	_edges.clear()
	# The controls that reported the hover are being freed and won't report leaving.
	_hovered_node = ""
	_hovered_aftercare_handle = ""
	_aftercare_handles = {}
	_aftercare_edges_of = {}
	_node_handles = {}
	_line_chip_ctrls = []
	_edges_signature_known = false  # the edges were just cleared and their line chips freed


# A control from the previous layout that this one may keep: reuse is on, it is still on the canvas and
# not already on its way out, and it was built from exactly the same inputs. null when it must be rebuilt.
func _reusable_ctrl(candidate: Variant, old_signature: Variant, signature: int) -> Control:
	if not REUSE_NODE_CONTROLS or not is_instance_valid(candidate):
		return null
	var ctrl: Control = candidate
	if ctrl.is_queued_for_deletion() or ctrl.get_parent() != _canvas:
		return null
	if old_signature == null or int(old_signature) != signature:
		return null
	return ctrl


# Frees the previous layout's controls that this one did not keep. A control is only ever kept under its
# own key, so anything not at the same node id (or the same list index) in `current` goes.
func _free_unclaimed(previous: Dictionary, current: Dictionary) -> void:
	for key: Variant in previous:
		if not is_same(current.get(key), previous[key]):
			_free_ctrl(previous[key])


func _free_unclaimed_list(previous: Array, current: Array) -> void:
	for i: int in previous.size():
		if i >= current.size() or not is_same(current[i], previous[i]):
			_free_ctrl(previous[i])


func _free_ctrl(candidate: Variant) -> void:
	if is_instance_valid(candidate) and not (candidate as Node).is_queued_for_deletion():
		(candidate as Node).queue_free()


# Puts `ordered` first among the canvas's children, in that order — the draw and click order the full
# rebuild produced: frames, comments, node panels in model order, then the handles on top. Anything else
# still on the canvas (controls queued for deletion, the "you are here" marker) ends up after them. A
# reused control already in place costs one index check; only rebuilt ones actually move.
func _restore_canvas_order(ordered: Array) -> void:
	for i: int in ordered.size():
		var ctrl: Control = ordered[i]
		if ctrl.get_index() != i:
			_canvas.move_child(ctrl, i)


# Grows _canvas so its own rect roughly covers the laid-out content, which keeps its minimum size
# honest. This used to be what kept the edges from being culled, and it was never quite enough: it
# measures only forward from the origin, while node positions run negative and a drag can carry one
# past the extent measured at layout time. GraphCanvas now sets an explicit cull rect around whatever
# it actually draws (see the cull rect notes there), so visibility no longer depends on this.
func _resize_canvas_to_content(content_size: Vector2) -> void:
	var w: float = maxf(CANVAS_MIN_SIZE, content_size.x + CANVAS_CONTENT_MARGIN)
	var h: float = maxf(CANVAS_MIN_SIZE, content_size.y + CANVAS_CONTENT_MARGIN)
	_canvas.custom_minimum_size = Vector2(w, h)
	_canvas.size = Vector2(w, h)


# ── Graph-editor layout (L1) ─────────────────────────────────────────────────


# Renders the free-form graph: each node at its saved pos, edges drawn from every node's
# out-list. Reuses _make_node via a tree-item-shaped display adapter.
func _layout_graph() -> void:
	var t_start: int = Time.get_ticks_usec()  # PERF_PROBE section marks (t_*); cheap enough to keep
	var nodes: Dictionary = _graph_model.get("nodes", {})
	# The previous layout's node controls, offered for reuse below; whatever this layout does not keep is
	# freed once it is done. Under a full teardown they are all queued for deletion already, so none is kept.
	var previous_node_ctrls: Dictionary = _node_ctrls
	var previous_node_signatures: Dictionary = _node_signatures
	_node_ctrls = {}  # node_id -> Control
	_node_signatures = {}
	# Every node's content hashed once, for the node, handle and edge signatures below and for the
	# builder's warning signature (asked for through node_content_hashes_for while this layout runs).
	var t_hash: int = Time.get_ticks_usec()
	_layout_node_hashes = {}
	for id: String in nodes:
		_layout_node_hashes[id] = node_content_hash(nodes[id])
	_layout_node_hashes_live = true
	t_hash = Time.get_ticks_usec() - t_hash
	# Fog of war (player map): BFS out from the visited trail along out-edges, marking ghosts up to
	# _fog_depth hops away (unlimited when _fog_depth < 0 → the whole structure, since every node is
	# reachable from the always-visited start). Nodes neither revealed nor ghost are hidden below.
	_fog_ghost = {}
	if _fog_enabled:
		var ring: Array = _fog_revealed.keys()
		var seen: Dictionary = _fog_revealed.duplicate()
		var hops: int = 0
		while not ring.is_empty() and (_fog_depth < 0 or hops < _fog_depth):
			hops += 1
			var next_ring: Array = []
			for nid: String in ring:
				if not nodes.has(nid):
					continue
				for fe: Dictionary in (nodes[nid] as Dictionary).get("out", []):
					var fto: String = str(fe.get("to", ""))
					if fto != "" and not seen.has(fto):
						seen[fto] = true
						_fog_ghost[fto] = true
						next_ring.append(fto)
			ring = next_ring
	# Pull fresh soft-validation badges from the builder once per layout, so EVERY render path (edit,
	# selection, create / paste / import) shows them. No provider on the player map / export → no badges.
	var t_warnings: int = Time.get_ticks_usec()
	_node_warnings = (
		warning_provider.call() if (not map_mode and warning_provider.is_valid()) else {}
	)
	t_warnings = Time.get_ticks_usec() - t_warnings
	_node_changes = (
		change_provider.call() if (not map_mode and change_provider.is_valid()) else {}
	)
	if minigame_provider.is_valid():
		minigame_lookup = minigame_provider.call()
	var finish_node_id: String = (
		str(finish_id_provider.call()) if (not map_mode and finish_id_provider.is_valid()) else ""
	)
	var t_state: int = Time.get_ticks_usec()
	var state: Dictionary = (
		state_provider.call() if (not map_mode and state_provider.is_valid()) else {}
	)
	t_state = Time.get_ticks_usec() - t_state
	_state_marks = state.get("marks", {})
	_state_focus = str(state.get("focus", ""))
	# Which side of the journey/aftercare divide each node is on — drives where the aftercare handles go
	# and which drop targets a connect-drag refuses. The map draws no aftercare, so it skips this.
	_journey_ids = {}
	_aftercare_set = {}
	_aftercare_handles = {}
	var entry_points: Array = []  # a sequel's STARTS FROM nodes, tagged ⏭ START below
	if not map_mode:
		entry_points = entry_points_provider.call() if entry_points_provider.is_valid() else []
		_journey_ids = JourneyGraph.journey_ids(_graph_model, entry_points)
		_aftercare_set = JourneyGraph.aftercare_ids(_graph_model, finish_node_id)
	# Inputs every control's look shares, folded into each signature below: the mode, the colour-blind
	# palette (UITheme's mode colours are vars that follow it), the mini-game names a node shows, and the
	# locale a sticky note's placeholder is translated into.
	var shared_inputs: int = (
		[
			map_mode,
			UITheme.colour_mode,
			minigame_lookup,
			TranslationServer.get_locale(),
			MapStyle.signature(journey_look),
		]
		. hash()
	)
	# Group frames render at the very back, then sticky-note comments, then the nodes on top. Both are
	# editor furniture the player map never has; image export shows them static (map_mode → no gui_input).
	var t_nodes: int = Time.get_ticks_usec()
	var nodes_rebuilt: int = 0
	var nodes_reused: int = 0
	var overlays_reapplied: int = 0  # kept cards whose overlay changed (chips / dimming swapped in place)
	var previous_frame_ctrls: Array = _frame_ctrls
	var previous_frame_signatures: Array = _frame_signatures
	_frame_ctrls = []
	_frame_signatures = []
	_collapsed_frame_of = {}
	var groups: Array = _graph_model.get("groups", [])
	for gi: int in groups.size():
		var g: Dictionary = groups[gi]
		# _make_frame reads the index (bound into its signals), the group's look, its rect's SIZE and whether
		# it is picked into the selection.
		var frame_signature: int = (
			[shared_inputs, gi, _frame_look(g), _selected_frames.has(gi)].hash()
		)
		var fc: Control = _reusable_ctrl(
			previous_frame_ctrls[gi] if gi < previous_frame_ctrls.size() else null,
			previous_frame_signatures[gi] if gi < previous_frame_signatures.size() else null,
			frame_signature
		)
		var frame_is_new: bool = fc == null
		if frame_is_new:
			fc = _make_frame(gi, g)
		else:
			fc.size = _frame_size(g)  # a live resize leaves it at the unsnapped size it was dragged to
		fc.position = (g.get("rect", Rect2()) as Rect2).position
		if frame_is_new:
			_canvas.add_child(fc)
		_frame_ctrls.append(fc)
		_frame_signatures.append(frame_signature)
		if g.get("collapsed", false):
			# Hide the members FROZEN at collapse time, not whatever's under the rect now — otherwise
			# dragging a collapsed bar over an unrelated node would swallow it.
			for hid: String in g.get("members", []):
				if nodes.has(hid):
					_collapsed_frame_of[hid] = fc  # hidden node → its bar; crossing edges reroute to it
	_free_unclaimed_list(previous_frame_ctrls, _frame_ctrls)
	var previous_comment_ctrls: Array = _comment_ctrls
	var previous_comment_signatures: Array = _comment_signatures
	_comment_ctrls = []
	_comment_signatures = []
	var comments: Array = _graph_model.get("comments", [])
	for ci: int in comments.size():
		var comment: Dictionary = comments[ci]
		# _make_comment reads the index (bound into its input), the note minus its position, and whether
		# a marquee holds it.
		var comment_look: Dictionary = comment.duplicate()
		comment_look.erase("pos")
		var comment_signature: int = (
			[shared_inputs, ci, comment_look, _selected_comments.has(ci)].hash()
		)
		var cc: Control = _reusable_ctrl(
			previous_comment_ctrls[ci] if ci < previous_comment_ctrls.size() else null,
			previous_comment_signatures[ci] if ci < previous_comment_signatures.size() else null,
			comment_signature
		)
		var comment_is_new: bool = cc == null
		if comment_is_new:
			cc = _make_comment(ci, comment)
		cc.position = comment.get("pos", Vector2.ZERO)
		# A note inside a collapsed group hides with it (still positioned + tracked, so it moves with a
		# group drag and reappears on expand — kept in _comment_ctrls so its index stays aligned).
		cc.visible = not _comment_in_collapsed_group(comment)
		if comment_is_new:
			_canvas.add_child(cc)
		_comment_ctrls.append(cc)
		_comment_signatures.append(comment_signature)
	_free_unclaimed_list(previous_comment_ctrls, _comment_ctrls)
	# Per-type ordinals so a node can show its number (e.g. "STORYBOARD 4") matching save-error text.
	var ord_map: Dictionary = JourneyGraph.type_ordinals(nodes)
	for id: String in nodes:
		if _collapsed_frame_of.has(id):  # inside a collapsed group — drawn as the collapsed bar instead
			continue
		var node_pos: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
		if _fog_enabled and not _fog_revealed.has(id):
			# Not yet reached: render a "?" ghost if it's within the reveal depth, else nothing at all
			# (no control → its edges drop out too, keeping the unknown unknown).
			if _fog_ghost.has(id):
				var ghost_signature: int = [shared_inputs, "fog", id].hash()
				var ghost: Control = _reusable_ctrl(
					previous_node_ctrls.get(id), previous_node_signatures.get(id), ghost_signature
				)
				var ghost_is_new: bool = ghost == null
				if ghost_is_new:
					nodes_rebuilt += 1
					ghost = _make_fog_node()
				else:
					nodes_reused += 1
				ghost.position = node_pos
				if ghost_is_new:
					ghost.set_meta("graph_node_id", id)
					_canvas.add_child(ghost)
				_node_ctrls[id] = ghost
				_node_signatures[id] = ghost_signature
			continue
		var n: Dictionary = nodes[id]
		_current_layout_node_id = id  # read by _make_node to mark the selected node
		# Author-only badges (never on the player map):
		# [warning, is_start, is_finish, type_ordinal, is_sequel_start, change_mark].
		var badges: Array = []
		if not map_mode:
			badges = [
				str(_node_warnings.get(id, "")),
				id == str(_graph_model.get("start", "")),
				finish_node_id != "" and id == finish_node_id,
				int(ord_map.get(id, 0)),
				entry_points.has(id),
				str(_node_changes.get(id, "")),
			]
		var is_terminal: bool = JourneyGraph.is_end(_graph_model, id)
		var overlay: Dictionary = _node_overlay(id, n)
		# Everything the card is built from: the node's content hash (its type, data and out-edges — all a
		# display item is made of), the badges above, the end-of-run flag and selection. With shared_inputs
		# that is every input _make_node and its helpers
		# read — see the note on _make_node. The rest of the overlay is not in it: _apply_node_overlay puts
		# that on and takes it off a kept card.
		var node_signature: int = (
			[
				shared_inputs,
				id,
				_layout_node_hashes[id],
				badges,
				is_terminal,
				_selected_ids.has(id),
			]
			. hash()
		)
		var ctrl: Control = _reusable_ctrl(
			previous_node_ctrls.get(id), previous_node_signatures.get(id), node_signature
		)
		var is_new: bool = ctrl == null
		if is_new:
			nodes_rebuilt += 1
			ctrl = _build_graph_node(id, n, _graph_display_item(n, badges), is_terminal)
		else:
			nodes_reused += 1
			ctrl.position = node_pos
		if _apply_node_overlay(ctrl, overlay, shared_inputs) and not is_new:
			overlays_reapplied += 1
		_node_ctrls[id] = ctrl
		_node_signatures[id] = node_signature
	_free_unclaimed(previous_node_ctrls, _node_ctrls)
	# A hovered node whose control was just replaced or dropped won't report the mouse leaving; a kept one
	# under a still mouse is still hovered, so it keeps lighting its handle and links.
	if (
		_hovered_node != ""
		and not is_same(_node_ctrls.get(_hovered_node), previous_node_ctrls.get(_hovered_node))
	):
		_hovered_node = ""
	var t_handles: int = Time.get_ticks_usec()
	t_nodes = t_handles - t_nodes
	# Out-handles in a second pass so they're the topmost (always-clickable) children.
	var previous_handles: Dictionary = _node_handles
	_node_handles = {}
	var handles_moved: int = 0  # nodes whose handles were built or moved (the rest stayed put)
	if not map_mode:
		for id: String in nodes:
			if _node_ctrls.has(id):
				if _place_node_handles(
					id,
					nodes[id],
					(_node_ctrls[id] as Control).position,
					previous_handles.get(id, {}),
					shared_inputs
				):
					handles_moved += 1
	for id: String in previous_handles:
		if not is_same(_node_handles.get(id), previous_handles[id]):
			_free_unclaimed_list(previous_handles[id]["handles"], [])
	if _hovered_aftercare_handle != "" and not _aftercare_handles.has(_hovered_aftercare_handle):
		_hovered_aftercare_handle = ""  # its round lost its handle (deleted, collapsed, now aftercare)
	var t_order: int = Time.get_ticks_usec()
	t_handles = t_order - t_handles
	if REUSE_NODE_CONTROLS:
		# Rebuilt controls were appended at the top of the canvas; put everything back in the order a full
		# rebuild creates, so a rebuilt node never covers a handle or jumps above a node it overlaps.
		var ordered: Array = _frame_ctrls + _comment_ctrls + _node_ctrls.values()
		for id: String in _node_handles:
			ordered.append_array(_node_handles[id]["handles"])
		_restore_canvas_order(ordered)
	var t_edges: int = Time.get_ticks_usec()
	t_order = t_edges - t_order
	# Edges, loop bands and ± STATE line chips are kept whole while nothing they are built from changed —
	# a selection click or a panel edit that moves nothing — and the canvas is then not redrawn for them.
	# Under a full teardown (REUSE_NODE_CONTROLS false) they were just cleared, so they are always rebuilt.
	var edges_signature: int = _edge_inputs_signature(nodes, shared_inputs)
	var edges_kept: bool = (
		REUSE_NODE_CONTROLS
		and _edges_signature_known
		and edges_signature == _edges_signature
		and _line_chips_intact()
	)
	var t_bands: int = 0
	if edges_kept:
		_restyle_aftercare_edges()  # the selection lights its own aftercare links
	else:
		t_bands = _build_edges_and_bands(nodes)
		_edges_signature = edges_signature
		_edges_signature_known = true
	t_edges = Time.get_ticks_usec() - t_edges - t_bands
	_resize_canvas_to_content(_graph_content_size(_node_ctrls))
	if not _has_initial_center:
		_has_initial_center = true
		call_deferred("_center_initial_view")
	# The canvas reports its own redraw cost (pan / zoom), summed once a second.
	_canvas.set_perf_probe(PERF_PROBE and not map_mode)
	if PERF_PROBE and not map_mode:
		_print_layout_perf(
			nodes.size(),
			Time.get_ticks_usec() - t_start,
			[t_hash, t_warnings, t_state, t_nodes, t_handles, t_order, t_edges, t_bands],
			[nodes_rebuilt, nodes_reused, overlays_reapplied, handles_moved],
			edges_kept
		)
	_perf_teardown_usec = 0
	_layout_node_hashes_live = false
	_layout_node_hashes = {}


# Builds the edge list, the loop bands and the ± STATE line chips from scratch and hands them to the canvas
# (one redraw). Returns the time spent on the loop bands, in microseconds, for the probe line.
func _build_edges_and_bands(nodes: Dictionary) -> int:
	_edges.clear()  # the canvas holds this same array; it is refilled below
	_free_unclaimed_list(_line_chip_ctrls, [])
	_line_chip_ctrls = []
	_aftercare_edges_of = {}
	var drawn: Dictionary = {}  # dedup edges that resolve to the same control pair (collapsed bars)
	# ± STATE chips per drawn line. Gathered by control pair rather than per edge, because two choices
	# into the same node share one line and both their chips belong on it.
	var line_marks: Dictionary = {}  # control-pair key → {src, tgt, marks}
	for id: String in nodes:
		# In fog mode, hidden nodes have no control so _edge_endpoint_ctrl returns null and their edges
		# drop out below; edges among shown nodes (visited + ghosts) draw, so the revealed structure
		# (up to the reveal depth) is visible — including ghost→ghost links at depth ≥ 2.
		var src_ctrl: Control = _edge_endpoint_ctrl(id)
		if src_ctrl == null:
			continue
		var n: Dictionary = nodes[id]
		var is_fork: bool = n.get("type", "") == "fork"
		var out: Array = n.get("out", [])
		for ei: int in out.size():
			var e: Dictionary = out[ei]
			var to: String = str(e.get("to", ""))
			if to == "":
				continue
			var tgt_ctrl: Control = _edge_endpoint_ctrl(to)
			if tgt_ctrl == null or tgt_ctrl == src_ctrl:
				continue  # missing target, or both ends collapse into the same bar (an internal edge)
			var key: String = "%d>%d" % [src_ctrl.get_instance_id(), tgt_ctrl.get_instance_id()]
			var edge_marks: Array = []
			if not _state_marks.is_empty():
				edge_marks = _focused_marks(
					(_state_marks.get("edges", {}) as Dictionary).get("%s:%d" % [id, ei], [])
				)
				if not edge_marks.is_empty():
					if not line_marks.has(key):
						line_marks[key] = {"src": src_ctrl, "tgt": tgt_ctrl, "marks": []}
					(line_marks[key]["marks"] as Array).append_array(edge_marks)
			var sequel_mark: Dictionary = _sequel_choice_mark(is_fork, n, e, nodes)
			if not sequel_mark.is_empty():
				if not line_marks.has(key):
					line_marks[key] = {"src": src_ctrl, "tgt": tgt_ctrl, "marks": []}
				(line_marks[key]["marks"] as Array).append(sequel_mark)
			if drawn.has(key):
				continue
			drawn[key] = true
			var color: Color = _path_colour(UITheme.FORK_EDGE if is_fork else UITheme.EDGE)
			var width: float = 2.0
			if not map_mode and not _traffic.is_empty():
				# Heatmap: the edge's traffic share replaces its type color —
				# hot = bright + thick, cold = ghostly dim + thin.
				var pct: float = float(
					(_traffic.get("edges", {}) as Dictionary).get("%s:%d" % [id, ei], 0.0)
				)
				color = _traffic_color(pct)
				width = lerpf(1.5, 5.0, sqrt(clampf(pct / 100.0, 0.0, 1.0)))
			if not _route_edges.is_empty():
				# Route recap: the taken path glows; roads not taken go ghostly.
				if _route_edges.has("%s>%s" % [id, to]):
					color = UITheme.CYAN
					width = 4.0
				else:
					color = Color(color, color.a * 0.22)
			if _state_focus != "" and edge_marks.is_empty():
				color = Color(color, color.a * 0.25)  # the picked counter/flag isn't touched here
			_add_edge_between(src_ctrl, tgt_ctrl, color, width)
	for key: String in line_marks:
		var line: Dictionary = line_marks[key]
		_attach_line_state_chips(line["src"], line["tgt"], line["marks"])
	# Loop pairs: the End's loop_to is a special back-jump (not an out-edge), drawn dashed in the loop
	# colour so the replayed stretch reads as distinct from forward flow — and a faint band is laid behind
	# the whole Start→body→End region so the looped stretch is legible at a glance.
	var t_bands: int = Time.get_ticks_usec()
	_bands.clear()
	# Whether the cached loop bodies still fit this graph, settled on the first band that needs it — most
	# journeys have no loop at all.
	var loop_cache_checked: bool = false
	for id: String in nodes:
		var ln: Dictionary = nodes[id]
		if str(ln.get("type", "")) != "loop_end":
			continue
		var back: String = str((ln.get("data", {}) as Dictionary).get("loop_to", ""))
		if back == "":
			continue
		var lsrc: Control = _edge_endpoint_ctrl(id)
		var ltgt: Control = _edge_endpoint_ctrl(back)
		if lsrc == null or ltgt == null or lsrc == ltgt:
			continue
		if not map_mode:  # the region band is an editor aid — skip it on the player's (fogged) map
			if not loop_cache_checked:
				_check_loop_body_cache(nodes)
				loop_cache_checked = true
			_add_loop_band(back, id, nodes)
		_add_edge_between(lsrc, ltgt, UITheme.TOXIC_GREEN, 2.0, true)
	t_bands = Time.get_ticks_usec() - t_bands
	if not map_mode:
		_add_aftercare_edges(nodes)
	_canvas.set_bands(_bands)
	_canvas.set_edges(_edges)
	return t_bands


# Everything _build_edges_and_bands reads, hashed. Per node: its content hash (type, out-edges, loop_to,
# aftercare link — and the rest of the node, which only makes this stricter) and the control its edges
# attach to, as that control's rect — or, for a node folded into a collapsed group, the group's index and
# its bar's rect, so members of one bar still dedupe onto one line. A node with no control (fogged, or
# gone) is null. Then what colours and chips the lines: the traffic heatmap (editor only), the route recap,
# the ± STATE marks and focus, and the shared inputs (map mode, the colour-blind palette). Hover and
# selection only restyle aftercare links, which _restyle_aftercare_edges does in place on a kept list.
func _edge_inputs_signature(nodes: Dictionary, shared_inputs: int) -> int:
	var frame_index: Dictionary = {}
	for fi: int in _frame_ctrls.size():
		frame_index[_frame_ctrls[fi]] = fi
	var ends: Array = []
	for id: String in nodes:
		var ctrl: Control = _edge_endpoint_ctrl(id)
		if ctrl == null:
			ends.append(null)
		elif _node_ctrls.has(id):
			ends.append([ctrl.position, ctrl.size])
		else:
			ends.append([frame_index.get(ctrl, -1), ctrl.position, ctrl.size])
	return (
		[
			shared_inputs,
			_layout_node_hashes,
			ends,
			{} if map_mode else _traffic,
			_route_edges,
			_state_marks,
			_state_focus,
		]
		. hash()
	)


# Whether every ± STATE line chip of the kept edges is still on the canvas (a teardown frees them).
func _line_chips_intact() -> bool:
	for chip: Variant in _line_chip_ctrls:
		if not is_instance_valid(chip):
			return false
		var ctrl: Control = chip
		if ctrl.is_queued_for_deletion() or ctrl.get_parent() != _canvas:
			return false
	return true


# Re-colours the aftercare links of a kept edge list for the current selection and hover, and redraws the
# canvas only when one of them actually changed.
func _restyle_aftercare_edges() -> void:
	var restyled: bool = false
	for e: Dictionary in _edges:
		if not e.has("aftercare_from"):
			continue
		var color: Color = _aftercare_edge_color(str(e["aftercare_from"]), str(e["aftercare_to"]))
		if color != (e["color"] as Color):
			e["color"] = color
			restyled = true
	if restyled:
		_canvas.queue_redraw()


# The builder's warning signature asks for this layout's node hashes (see _layout_node_hashes) so the
# graph is hashed once per layout rather than twice. Answers only while a layout of `model` — the very
# same dictionary — is running; otherwise {} and the caller hashes for itself.
func node_content_hashes_for(model: Dictionary) -> Dictionary:
	if _layout_node_hashes_live and is_same(model, _graph_model):
		return _layout_node_hashes
	return {}


# A graph node's content hashed in place: every key and value except NODE_HASH_IGNORED_KEYS, in the node's
# own key order, so a key added to nodes later is in it without anyone listing it. Walks the values as deep
# as Array.hash() does (data, out-edges), without copying the node first.
static func node_content_hash(node: Variant) -> int:
	if not (node is Dictionary):
		return [node].hash()
	var parts: Array = []
	for key: Variant in node as Dictionary:
		if key is String and NODE_HASH_IGNORED_KEYS.has(key):
			continue
		parts.append(key)
		parts.append((node as Dictionary)[key])
	return parts.hash()


# PERF_PROBE output: one line per editor layout. `sections` is [hash, warnings, state, nodes, handles, order,
# edges, loop bands] in microseconds — "hash" is the one content hash of every node the layout and the
# warning signature share, "nodes" covers frames, comments and node panels, "handles" the
# out/aftercare handle pass, "order" putting rebuilt controls back in draw order. `counts` is [node controls
# rebuilt, reused, kept cards whose overlay was swapped, nodes whose handles moved]. `edges_kept` says the
# edge list, bands and line chips were kept from the last layout (no canvas redraw for them). The teardown
# comes from the refresh() that queued this layout, and is added to the total so the headline is what the
# author waited for. Teardown is only the queue_free pass — the engine frees those controls at the end of
# the frame, which this cannot see.
func _print_layout_perf(
	node_count: int, layout_usec: int, sections: Array, counts: Array, edges_kept: bool
) -> void:
	var ms: Array = []
	for usec: int in [_perf_teardown_usec] + sections:
		ms.append(usec / 1000.0)
	var values: Array = [node_count, _edges.size(), (layout_usec + _perf_teardown_usec) / 1000.0]
	values.append_array(ms.slice(0, 5))  # teardown, hash, warnings, state, nodes
	values.append_array(counts.slice(0, 3))  # rebuilt, reused, overlays re-applied
	values.append(ms[5])  # handles
	values.append(counts[3])  # handles moved
	values.append_array(ms.slice(6, 8))  # order, edges
	values.append("kept" if edges_kept else "rebuilt")
	values.append(ms[8])  # loop bands
	print(
		(
			"[builder-perf] layout %d nodes / %d edges: %.1f ms  (teardown %.1f · hash %.1f · warnings %.1f · state %.1f · nodes %.1f [%d rebuilt, %d reused, %d overlays re-applied] · handles %.1f [%d moved] · order %.1f · edges %.1f [%s] · loop bands %.1f)"
			% values
		)
	)


# What is laid over node `id`'s card once _make_node has built it, as plain values: the traffic chip, the
# ± STATE chips or focus dimming, and route-recap dimming. _apply_node_overlay puts it on a card and takes
# the previous one off, so toggling an overlay rebuilds no card.
func _node_overlay(id: String, node: Dictionary) -> Dictionary:
	var overlay: Dictionary = {
		"traffic_shown": not map_mode and not _traffic.is_empty(),
		"traffic_pct": 0.0,
		"state_marks": [],
		"focus_dimmed": false,
		"route_dimmed": not _route_nodes.is_empty() and not _route_nodes.has(id),
	}
	if overlay["traffic_shown"]:
		overlay["traffic_pct"] = float((_traffic.get("nodes", {}) as Dictionary).get(id, 0.0))
	if not _state_marks.is_empty():
		var marks: Array = _focused_marks((_state_marks.get("nodes", {}) as Dictionary).get(id, []))
		overlay["state_marks"] = marks
		overlay["focus_dimmed"] = (
			marks.is_empty() and _state_focus != "" and not _node_touches_focus(id, node)
		)
	return overlay


# Builds node `id`'s control and adds it to the canvas: the card from _make_node and its input wiring.
# The caller puts the overlay on it afterwards (_apply_node_overlay), exactly as on a kept card.
func _build_graph_node(
	id: String, node: Dictionary, disp: Dictionary, is_terminal: bool
) -> Control:
	var ctrl: Control = _make_node(disp, is_terminal)
	ctrl.position = node.get("pos", Vector2.ZERO)
	ctrl.set_meta("graph_node_id", id)
	# The player-facing map is read-only.
	if not map_mode:
		ctrl.gui_input.connect(_on_graph_node_gui_input.bind(id))
		ctrl.mouse_entered.connect(_set_hovered_node.bind(id))
		ctrl.mouse_exited.connect(_clear_hovered_node.bind(id))
	_canvas.add_child(ctrl)
	return ctrl


# Puts `overlay` (from _node_overlay) on node control `ctrl`: takes off the chips the previous overlay added,
# sets the card's opacity, and adds this overlay's traffic chip and ± STATE chips — in that order, after the
# card's own children, as a freshly built card gets them. Nothing is done when the control already wears
# exactly this overlay. Returns whether anything was (re)applied.
func _apply_node_overlay(ctrl: Control, overlay: Dictionary, shared_inputs: int) -> bool:
	# The chips' colours follow the colour-blind palette, which shared_inputs carries.
	var signature: int = [shared_inputs, overlay].hash()
	if (
		ctrl.has_meta(OVERLAY_SIGNATURE_META)
		and int(ctrl.get_meta(OVERLAY_SIGNATURE_META)) == signature
	):
		return false
	# Only the chips this function added: the card's own children (content, marker badges) stay.
	for chip: Variant in ctrl.get_meta(OVERLAY_CHIPS_META, []) as Array:
		if is_instance_valid(chip):
			ctrl.remove_child(chip)
			(chip as Node).queue_free()
	# The card is a container: chips can widen or heighten it (the traffic chip asks for the full node width
	# on top of the border), and a container never shrinks back by itself. Back to the size _make_node gives
	# a fresh card, so the chips below grow it exactly as they grow a new one.
	ctrl.size = Vector2(NODE_WIDTH, NODE_HEIGHT)
	ctrl.modulate = Color(1, 1, 1, overlay_alpha(overlay))
	var chips: Array = []
	if overlay["traffic_shown"]:
		chips.append(_attach_traffic_chip(ctrl, float(overlay["traffic_pct"])))
	var marks: Array = overlay["state_marks"]
	if not marks.is_empty():
		chips.append(_attach_state_chips(ctrl, marks))
	ctrl.set_meta(OVERLAY_SIGNATURE_META, signature)
	ctrl.set_meta(OVERLAY_CHIPS_META, chips)
	return true


# A node card's opacity under `overlay`. One value, with the precedence the overlays have always had:
# route-recap dimming (0.35) over ± STATE focus dimming (0.3, only for a card with no chips of its own);
# fully opaque otherwise.
static func overlay_alpha(overlay: Dictionary) -> float:
	if bool(overlay.get("route_dimmed", false)):
		return 0.35
	if (
		bool(overlay.get("focus_dimmed", false))
		and (overlay.get("state_marks", []) as Array).is_empty()
	):
		return 0.3
	return 1.0


# Gives node `id` its out-handles and aftercare handle: the previous layout's (`previous`, its
# _node_handles entry) moved to follow the node when they were built from the same inputs, else new ones.
# Records them in _node_handles, and the aftercare handle in _aftercare_handles. Returns whether any handle
# was built or moved; kept handles of a node that did not move are left exactly where they are.
func _place_node_handles(
	id: String, node: Dictionary, node_pos: Vector2, previous: Dictionary, shared_inputs: int
) -> bool:
	# Everything _add_out_handles, _add_aftercare_handle and _make_handle read besides the position: the
	# node's type and out-edges — taken from the node's content hash, which covers both and more — the id
	# the handles are bound to, and whether it sits in an aftercare sequence (no aftercare handle there).
	var signature: int = (
		[
			shared_inputs,
			id,
			# Not .get(id, default): GDScript would hash the node for the default every time.
			_layout_node_hashes[id] if _layout_node_hashes.has(id) else node_content_hash(node),
			_aftercare_set.has(id),
		]
		. hash()
	)
	if _handles_reusable(previous, signature):
		var moved: bool = previous.get("node_pos") != node_pos
		if moved:
			for handle: Control in previous["handles"]:
				handle.position = node_pos + (handle.get_meta(HANDLE_OFFSET_META) as Vector2)
			previous["node_pos"] = node_pos
		if previous["aftercare"] != null:
			_aftercare_handles[id] = previous["aftercare"]
			_update_aftercare_handle(id)  # selection, hover or the link itself may have changed since
		_node_handles[id] = previous
		return moved
	if _hovered_aftercare_handle == id:
		_hovered_aftercare_handle = ""  # its handle is being replaced and won't report the mouse leaving
	var handles: Array = _add_out_handles(id, node, node_pos)
	var aftercare: Panel = _add_aftercare_handle(id, node, node_pos)
	if aftercare != null:
		handles.append(aftercare)
	for handle: Control in handles:
		handle.set_meta(HANDLE_OFFSET_META, handle.position - node_pos)
	_node_handles[id] = {
		"signature": signature, "handles": handles, "aftercare": aftercare, "node_pos": node_pos
	}
	return true


# Whether a node's previous handles (its _node_handles entry) can stay: reuse is on, they were built from
# `signature`, and every one of them is still on the canvas and not on its way out.
func _handles_reusable(entry: Dictionary, signature: int) -> bool:
	if not REUSE_NODE_CONTROLS or entry.is_empty() or int(entry["signature"]) != signature:
		return false
	for handle: Variant in entry["handles"]:
		if not is_instance_valid(handle):
			return false
		var ctrl: Control = handle
		if ctrl.is_queued_for_deletion() or ctrl.get_parent() != _canvas:
			return false
	return true


# A group's look as _make_frame builds it: everything but where its rect sits, which is re-applied.
func _frame_look(group: Dictionary) -> Dictionary:
	var look: Dictionary = group.duplicate()
	look["rect"] = _frame_rect(group).size
	return look


func _frame_rect(group: Dictionary) -> Rect2:
	return group.get("rect", Rect2(0, 0, 360, 240))


# A frame control's size: the whole rect, or just its header bar while collapsed.
func _frame_size(group: Dictionary) -> Vector2:
	var rect: Rect2 = _frame_rect(group)
	if bool(group.get("collapsed", false)):
		return Vector2(rect.size.x, FRAME_HEADER_H)
	return rect.size


# Tree-item shape _make_node expects, built from a graph node (type at top level; a fork's
# sublabel reads paths.size(), which maps to its out-edge count). `badges` is the layout's author-only
# [warning, is_start, is_finish, type_ordinal, is_sequel_start, change_mark], or [] on the player map, which shows
# none of them. Built only when a card is (re)built — whether one is needed is decided from the node's content hash.
func _graph_display_item(n: Dictionary, badges: Array = []) -> Dictionary:
	var d: Dictionary = (n.get("data", {}) as Dictionary).duplicate()
	d["type"] = n.get("type", "round")
	if d["type"] == "fork":
		d["paths"] = n.get("out", [])
	if not badges.is_empty():
		d["warning"] = badges[0]
		d["is_start"] = badges[1]
		d["is_finish"] = badges[2]
		d["type_ordinal"] = badges[3]
		d["is_sequel_start"] = badges[4]
		d["change_mark"] = badges[5]
	return d


# Fog-of-war placeholder for a not-yet-reached node one step ahead: a dim "?" box the same size as a real
# node (so the layout + the edge into it line up). Carries no type / name, so it never spoils what's next.
func _make_fog_node() -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(NODE_WIDTH, NODE_HEIGHT)
	panel.size = Vector2(NODE_WIDTH, NODE_HEIGHT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(UITheme.PANEL_BG.r, UITheme.PANEL_BG.g, UITheme.PANEL_BG.b, 0.45)
	sb.border_color = Color(UITheme.SEPARATOR.r, UITheme.SEPARATOR.g, UITheme.SEPARATOR.b, 0.55)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	panel.add_theme_stylebox_override("panel", MapStyle.fog_box(journey_look, sb))
	var lbl: Label = Label.new()
	lbl.text = "?"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override("font_color", journey_look.quiet_words(UITheme.TEXT_HINT))
	lbl.add_theme_font_size_override("font_size", 28)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lbl)
	return panel


# Bounding size of the placed graph nodes (for canvas sizing). Uses the fixed node size rather
# than c.size, which may not be laid out yet at this point.
func _graph_content_size(ctrls: Dictionary) -> Vector2:
	var size: Vector2 = Vector2(NODE_WIDTH, NODE_HEIGHT)
	for id: String in ctrls:
		var c: Control = ctrls[id]
		size.x = maxf(size.x, c.position.x + NODE_WIDTH)
		size.y = maxf(size.y, c.position.y + NODE_HEIGHT)
	return size


# A press on a graph node: wires the edge (connect mode), or updates the selection and arms a drag
# of the whole selection. Modifiers: Ctrl = toggle this node, Shift = add it; plain = select just it
# (or keep a multi-selection for a group drag, collapsing to this node on a release with no move).
func _on_graph_node_gui_input(event: InputEvent, node_id: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		# Right-click → node context menu (the builder owns the popup). Connect-drag/selection unaffected.
		node_context_menu_requested.emit(node_id)
		accept_event()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	if _connect_mode:
		# Wiring an edge: this click is the target — let the builder finish the connect; no drag.
		connect_target_picked.emit(node_id)
		accept_event()
		return
	if mb.ctrl_pressed:
		_toggle_in_selection(node_id)
		accept_event()
		return
	if mb.shift_pressed:
		_add_to_selection(node_id)
		accept_event()
		return
	# Plain press → arm a drag. Keep an existing multi-selection that already includes this node
	# (so the drag moves the group); otherwise select just this node.
	_drag_collapse_to = ""
	if node_id in _selected_ids:
		if _selected_ids.size() > 1:
			_drag_collapse_to = node_id
	else:
		_set_selection([node_id])
	_dragging_node = node_id
	_drag_moved = false
	_drag_started = false
	accept_event()


# Drives a node drag armed by _on_graph_node_gui_input. Global (not gui_input) so it keeps tracking
# when the cursor leaves the node. Moves the WHOLE selection live; grid-snaps each on release. A
# press with no motion collapses a kept multi-selection to the pressed node. No-op when no drag.
func _input(event: InputEvent) -> void:
	if _connect_drag_active:
		_handle_connect_drag_input(event)
		return
	if _dragging_frame >= 0:
		_handle_frame_drag(event)
		return
	if _resizing_frame >= 0:
		_handle_frame_resize(event)
		return
	if _dragging_comment >= 0:
		_handle_comment_drag(event)
		return
	if _dragging_node == "":
		return
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if event is InputEventMouseMotion:
		if not _drag_started:
			_drag_started = true
			nodes_drag_started.emit()  # builder snapshots the pre-drag state for undo
		var delta: Vector2 = (event as InputEventMouseMotion).relative / _zoom
		for id: String in _selected_ids:
			var n: Dictionary = nodes.get(id, {})
			if not n.is_empty():
				n["pos"] = (n.get("pos", Vector2.ZERO) as Vector2) + delta
				if _node_ctrls.has(id):
					(_node_ctrls[id] as Control).position = n["pos"]
		_move_selected_comments(delta)  # pinned + marquee-selected notes move with the drag
		_drag_moved = true
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_dragging_node = ""
			if _drag_moved:
				for id: String in _selected_ids:
					var n2: Dictionary = nodes.get(id, {})
					if not n2.is_empty():
						n2["pos"] = GraphLayout.snap(n2.get("pos", Vector2.ZERO))
				var moved_cmts: Array = _graph_model.get("comments", [])
				for ci: int in moved_cmts.size():
					var c2: Dictionary = moved_cmts[ci]
					if _selected_ids.has(str(c2.get("node_id", ""))) or _selected_comments.has(ci):
						c2["pos"] = GraphLayout.snap(c2.get("pos", Vector2.ZERO))
				refresh()  # re-render: highlights, grid-snapped positions, edges reconnected
			elif _drag_collapse_to != "":
				_set_selection([_drag_collapse_to])  # plain click on a multi-selected node → just it
			_drag_collapse_to = ""
			get_viewport().set_input_as_handled()


# ── Drag-to-connect (out-handles) ────────────────────────────────────────────


# Adds the out-handle nub(s) to a node's bottom edge: one centred handle for a regular node (its
# single out-edge), one per choice for a fork (spread along the bottom, tinted like fork edges). Returns
# the handles made, in canvas order. The handle pass reuses them while _place_node_handles' signature
# holds, so anything new read here must be part of it.
func _add_out_handles(node_id: String, node: Dictionary, node_pos: Vector2) -> Array:
	var handles: Array = []
	if node.get("type", "") == "fork":
		var out: Array = node.get("out", [])
		var count: int = maxi(1, out.size())
		for ei in count:
			var fx: float = NODE_WIDTH * float(ei + 1) / float(count + 1)
			handles.append(
				_make_handle(node_id, ei, node_pos + Vector2(fx, NODE_HEIGHT), UITheme.FORK_EDGE)
			)
		return handles
	handles.append(
		_make_handle(node_id, -1, node_pos + Vector2(NODE_WIDTH * 0.5, NODE_HEIGHT), UITheme.EDGE)
	)
	return handles


# One out-handle nub (a small circle straddling a node edge). Dragging it starts a connect-drag.
func _make_handle(node_id: String, edge_idx: int, center: Vector2, color: Color) -> Panel:
	var h: Panel = Panel.new()
	h.size = Vector2(HANDLE_SIZE, HANDLE_SIZE)
	h.position = center - Vector2(HANDLE_SIZE * 0.5, HANDLE_SIZE * 0.5)
	h.mouse_filter = Control.MOUSE_FILTER_STOP
	h.tooltip_text = (
		'Drag onto this round\'s aftercare — what "I came" plays from here'
		if edge_idx == AFTERCARE_EDGE_IDX
		else "Drag to connect this node to another"
	)
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0.04, 0.0, 0.06, 0.98)
	s.border_color = color
	s.border_width_left = 2
	s.border_width_right = 2
	s.border_width_top = 2
	s.border_width_bottom = 2
	var rad: int = int(HANDLE_SIZE * 0.5)
	s.corner_radius_top_left = rad
	s.corner_radius_top_right = rad
	s.corner_radius_bottom_left = rad
	s.corner_radius_bottom_right = rad
	h.add_theme_stylebox_override("panel", s)
	# The handle itself is bound rather than its centre: a reused handle moves with its node, so the drag
	# reads where it is when pressed.
	h.gui_input.connect(_on_handle_gui_input.bind(h, node_id, edge_idx))
	_canvas.add_child(h)
	return h


# The aftercare handle on a round's RIGHT edge — where its "I came" link starts. Only journey rounds get
# one: a round inside an aftercare sequence never shows the button (the run is already ending). Invisible
# (alpha 0, still hoverable) until the round is hovered or selected; always shown once wired. Returns the
# handle, or null when the node gets none.
func _add_aftercare_handle(node_id: String, node: Dictionary, node_pos: Vector2) -> Panel:
	if str(node.get("type", "")) != "round" or _aftercare_set.has(node_id):
		return null
	var center: Vector2 = node_pos + Vector2(NODE_WIDTH, NODE_HEIGHT * 0.5)
	var h: Panel = _make_handle(node_id, AFTERCARE_EDGE_IDX, center, UITheme.AFTERCARE_EDGE)
	h.mouse_entered.connect(_set_hovered_aftercare_handle.bind(node_id))
	h.mouse_exited.connect(_clear_hovered_aftercare_handle.bind(node_id))
	_aftercare_handles[node_id] = h
	_update_aftercare_handle(node_id)
	return h


func _update_aftercare_handle(node_id: String) -> void:
	var h: Variant = _aftercare_handles.get(node_id)
	if not is_instance_valid(h):
		return
	var shown: bool = (
		JourneyGraph.aftercare_of(_graph_model, node_id) != ""
		or _aftercare_focused(node_id)
		or (_connect_drag_active and _connect_drag_source == node_id)
	)
	var handle: Panel = h
	handle.modulate.a = 1.0 if shown else 0.0


# Hovered or selected — the state that reveals a round's aftercare handle and lights the links at it.
func _aftercare_focused(node_id: String) -> bool:
	return (
		node_id == _hovered_node
		or node_id == _hovered_aftercare_handle
		or _selected_ids.has(node_id)
	)


func _set_hovered_node(node_id: String) -> void:
	var previous: String = _hovered_node
	_hovered_node = node_id
	_refresh_aftercare_focus([previous, node_id])


func _clear_hovered_node(node_id: String) -> void:
	if _hovered_node == node_id:
		_hovered_node = ""
		_refresh_aftercare_focus([node_id])


func _set_hovered_aftercare_handle(node_id: String) -> void:
	var previous: String = _hovered_aftercare_handle
	_hovered_aftercare_handle = node_id
	_refresh_aftercare_focus([previous, node_id])


func _clear_hovered_aftercare_handle(node_id: String) -> void:
	if _hovered_aftercare_handle == node_id:
		_hovered_aftercare_handle = ""
		_refresh_aftercare_focus([node_id])


# Re-applies hover focus for just the nodes whose hover state changed (`ids`): their handles, and the
# aftercare links touching them. Hover changes far too often to rebuild the canvas for — or even to walk
# it — so this only redraws when one of those nodes has a link whose colour changed. Selection changes
# relayout anyway, which restyles the links (_restyle_aftercare_edges on a kept edge list).
func _refresh_aftercare_focus(ids: Array) -> void:
	var restyled: bool = false
	for id: String in ids:
		if id == "":
			continue
		_update_aftercare_handle(id)
		for e: Dictionary in _aftercare_edges_of.get(id, []):
			var color: Color = _aftercare_edge_color(
				str(e["aftercare_from"]), str(e["aftercare_to"])
			)
			# Only a colour that actually changed is worth a redraw: hovering a selected round, or the
			# card a click just rebuilt under a still mouse, lights nothing that was not already lit.
			if color != (e["color"] as Color):
				e["color"] = color
				restyled = true
	if restyled:
		_canvas.queue_redraw()


func _aftercare_edge_color(from_id: String, to_id: String) -> Color:
	var c: Color = UITheme.AFTERCARE_EDGE
	if not (_aftercare_focused(from_id) or _aftercare_focused(to_id)):
		c.a *= AFTERCARE_FAINT_ALPHA
	return c


# One dashed link per round that has an aftercare entry, leaving from its right-side handle.
func _add_aftercare_edges(nodes: Dictionary) -> void:
	for id: String in nodes:
		var to: String = JourneyGraph.aftercare_of(_graph_model, id)
		if to == "":
			continue
		var src_ctrl: Control = _edge_endpoint_ctrl(id)
		var tgt_ctrl: Control = _edge_endpoint_ctrl(to)
		if src_ctrl == null or tgt_ctrl == null or src_ctrl == tgt_ctrl:
			continue
		var route: Dictionary = _aftercare_route(src_ctrl, tgt_ctrl)
		var edge: Dictionary = {
			"points": route["points"],
			"arrow_dir": route["arrow_dir"],
			"color": _aftercare_edge_color(id, to),
			"width": 2.0,
			"dashed": true,
			"aftercare_from": id,
			"aftercare_to": to,
		}
		_edges.append(edge)
		# Indexed under both ends — hovering either one lights the link.
		for end_id: String in [id, to]:
			if not _aftercare_edges_of.has(end_id):
				_aftercare_edges_of[end_id] = []
			(_aftercare_edges_of[end_id] as Array).append(edge)


# Orthogonal route for an aftercare link: out of the source's right side, then into the target's left
# face when it lies to the right, otherwise down (or up) a lane beside the source and into its top (or
# bottom) face. Same {points, arrow_dir} shape as _edge_route.
func _aftercare_route(src: Control, tgt: Control) -> Dictionary:
	var stub: float = 24.0  # how far the link runs out of the handle before its first turn
	var approach: float = 20.0  # how far before the entry face the route makes its final turn
	var from: Vector2 = Vector2(src.position.x + src.size.x, src.position.y + src.size.y * 0.5)
	var tc: Vector2 = tgt.position + tgt.size * 0.5
	var pts: PackedVector2Array = PackedVector2Array([from])
	var lane_x: float = from.x + stub
	if tgt.position.x - approach >= lane_x:
		var to: Vector2 = Vector2(tgt.position.x, tc.y)
		var bend_x: float = to.x - approach
		pts.append(Vector2(bend_x, from.y))
		pts.append(Vector2(bend_x, to.y))
		pts.append(to)
		return {"points": pts, "arrow_dir": Vector2(1, 0)}
	var target_above: bool = tc.y < from.y
	var entry_y: float = tgt.position.y + (tgt.size.y if target_above else 0.0)
	var dir_y: float = -1.0 if target_above else 1.0
	var turn_y: float = entry_y - dir_y * approach
	pts.append(Vector2(lane_x, from.y))
	pts.append(Vector2(lane_x, turn_y))
	pts.append(Vector2(tc.x, turn_y))
	pts.append(Vector2(tc.x, entry_y))
	return {"points": pts, "arrow_dir": Vector2(0, dir_y)}


# Press on an out-handle → begin a connect-drag from it. _input then tracks the rubber-band.
func _on_handle_gui_input(
	event: InputEvent, handle: Control, node_id: String, edge_idx: int
) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var center: Vector2 = handle.position + handle.size * 0.5
			_connect_drag_active = true
			_connect_drag_source = node_id
			_connect_drag_edge_idx = edge_idx
			_connect_drag_from = center
			_connect_drag_to = center
			_connect_drag_target = ""
			if edge_idx == AFTERCARE_EDGE_IDX:
				_connect_drag_invalid = _aftercare_drop_invalid(node_id)
				_update_aftercare_handle(node_id)  # keep it visible while dragging off it
				accept_event()
				return
			_connect_drag_invalid = _ancestors_and_self(node_id)
			_connect_drag_invalid.merge(_cross_divide_targets(node_id))
			# A fork can't point two choices at the same node — block any node another of this fork's
			# choices already targets (one choice per target).
			if edge_idx >= 0:
				var node_d: Dictionary = (_graph_model.get("nodes", {}) as Dictionary).get(
					node_id, {}
				)
				var out: Array = node_d.get("out", [])
				for j in out.size():
					if j != edge_idx:
						var t: String = str((out[j] as Dictionary).get("to", ""))
						if t != "":
							_connect_drag_invalid[t] = true
			accept_event()


# Drop targets an aftercare link refuses: the round itself, every node the main journey plays (aftercare
# sits off the journey), and anything an aftercare sequence cannot begin with
# (JourneyGraph.can_begin_aftercare; the default aftercare follows the same rule).
func _aftercare_drop_invalid(source: String) -> Dictionary:
	var invalid: Dictionary = _journey_ids.duplicate()
	invalid[source] = true
	var nodes: Dictionary = _graph_model.get("nodes", {})
	for id: String in nodes:
		if not JourneyGraph.can_begin_aftercare(nodes[id]):
			invalid[id] = true
	return invalid


# A regular edge may not cross between the journey and an aftercare sequence: a journey node can't lead
# into aftercare (it would play it as part of the run), and aftercare can't lead back into the journey.
# Nodes on neither side (unwired islands) stay valid targets from both.
func _cross_divide_targets(source: String) -> Dictionary:
	if _journey_ids.has(source):
		var blocked: Dictionary = {}
		for id: String in _aftercare_set:
			if not _journey_ids.has(id):
				blocked[id] = true
		return blocked
	if _aftercare_set.has(source):
		return _journey_ids.duplicate()
	return {}


# Drives the connect-drag (global, so it survives leaving the handle): tracks the cursor for the
# rubber-band + hovered target, and on release wires a valid target via the edge_drawn signal.
func _handle_connect_drag_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_connect_drag_to = _canvas.get_local_mouse_position()
		_connect_drag_target = _node_at_canvas_point(_connect_drag_to)
		queue_redraw()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			var target: String = _node_at_canvas_point(_canvas.get_local_mouse_position())
			var src: String = _connect_drag_source
			var eidx: int = _connect_drag_edge_idx
			_connect_drag_active = false
			_connect_drag_source = ""
			_connect_drag_target = ""
			_update_aftercare_handle(src)  # an unwired handle hides again once the drag ends
			queue_redraw()
			# Valid drop only: a node, not the source, not an ancestor (which would form a cycle).
			if target != "" and target != src and not _connect_drag_invalid.has(target):
				edge_drawn.emit(src, eidx, target)
			elif (
				eidx >= 0
				and (
					_connect_drag_from.distance_to(_canvas.get_local_mouse_position())
					< HANDLE_CLICK_SLOP
				)
			):
				fork_choice_clicked.emit(src, eidx)
			get_viewport().set_input_as_handled()


# The node id whose laid-out rect contains canvas-space point `p`, or "".
func _node_at_canvas_point(p: Vector2) -> String:
	for id: String in _node_ctrls:
		var c: Control = _node_ctrls[id]
		if Rect2(c.position, c.size).has_point(p):
			return id
	return ""


# Set of node ids that must NOT be wire targets for `source` — the source itself plus every node that
# can reach it (an edge source→ancestor would close a cycle). Reverse BFS over the out-edges.
func _ancestors_and_self(source: String) -> Dictionary:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var preds: Dictionary = {}
	for id: String in nodes:
		preds[id] = []
	for id: String in nodes:
		for e: Dictionary in (nodes[id] as Dictionary).get("out", []):
			var to: String = str(e.get("to", ""))
			if to != "" and nodes.has(to):
				(preds[to] as Array).append(id)
	var invalid: Dictionary = {source: true}
	var queue: Array = [source]
	var qi: int = 0
	while qi < queue.size():
		var cur: String = queue[qi]
		qi += 1
		for p: String in preds.get(cur, []) as Array:
			if not invalid.has(p):
				invalid[p] = true
				queue.append(p)
	return invalid


# Replaces the selection set, re-renders, and notifies the builder. The internal click/marquee
# helpers and the public select/clear all funnel through here so there's one emit path.
# `keep_selected_notes`: Ctrl/Shift+click adds to the selection, so the notes already in it stay.
func _set_selection(ids: Array, keep_selected_notes: bool = false) -> void:
	_selected_ids = ids.duplicate()
	if not keep_selected_notes:
		_selected_comments = []  # a node click / clear resets any marquee note-selection (marquee re-sets it after)
		_selected_frames = []  # and the group frames picked with it, the same way
	refresh()
	graph_selection_changed.emit(_selected_ids)


# The comment indices grabbed by a marquee (for the builder's multi-delete).
func get_selected_comments() -> Array:
	return _selected_comments.duplicate()


# The group frames picked into the selection (Ctrl/Shift+click on a header, or a marquee around a whole
# frame), by their place in the journey's groups. SPLIT INTO A SEQUEL takes them along.
func get_selected_frames() -> Array:
	return _selected_frames.duplicate()


func clear_selected_comments() -> void:
	if not _selected_comments.is_empty():
		_selected_comments = []
		refresh()


# Ctrl+click: toggle a node in/out of the selection.
func _toggle_in_selection(node_id: String) -> void:
	var ids: Array = _selected_ids.duplicate()
	if ids.has(node_id):
		ids.erase(node_id)
	else:
		ids.append(node_id)
	_set_selection(ids, true)


# Shift+click: add a node to the selection (no-op if already in).
func _add_to_selection(node_id: String) -> void:
	if node_id in _selected_ids:
		return
	var ids: Array = _selected_ids.duplicate()
	ids.append(node_id)
	_set_selection(ids, true)


# Ctrl+click on a note toggles it in the selection and Shift+click adds it, as on a node. The selected nodes
# stay selected, so notes can be gathered with them to move, delete or split together.
func _add_note_to_selection(idx: int, toggles: bool) -> void:
	var notes: Array = _selected_comments.duplicate()
	if notes.has(idx):
		if not toggles:
			return
		notes.erase(idx)
	else:
		notes.append(idx)
	_selected_comments = notes
	refresh()
	graph_selection_changed.emit(_selected_ids)


# Ctrl+click on a group's header toggles the group in the selection and Shift+click adds it, as on a note.
# The selected nodes and notes stay selected.
func _add_frame_to_selection(idx: int, toggles: bool) -> void:
	var frames: Array = _selected_frames.duplicate()
	if frames.has(idx):
		if not toggles:
			return
		frames.erase(idx)
	else:
		frames.append(idx)
	_selected_frames = frames
	refresh()
	graph_selection_changed.emit(_selected_ids)


# Selects one node programmatically (e.g. after a create / wire) — single-node selection.
func select_graph_node(node_id: String) -> void:
	_set_selection([node_id])


# Selects an explicit set of nodes (e.g. restoring after undo). Drops any id not in the graph.
func set_selection(ids: Array) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var valid: Array = []
	for id: String in ids:
		if nodes.has(id):
			valid.append(id)
	_set_selection(valid)


# Clears the selection (e.g. after a delete) and re-renders.
func clear_graph_selection() -> void:
	_set_selection([])


# Builder sets this while wiring an edge (click-to-connect): a node press becomes a target click
# (emit selection, no move-drag) instead of starting a drag.
func set_connect_mode(on: bool) -> void:
	_connect_mode = on


# Graph-editor seed: records {node_id: top-left Vector2} for a builder item tree by running a
# tree-style layout (fork packing, centering, rejoin handling) — without making any Controls. The
# builder seeds a migrated (legacy) journey from this so it opens compact and centered on x=0
# (which is what _center_initial_view frames).
func tree_positions(items: Array) -> Dictionary:
	var pos: Dictionary = {}
	_tree_positions(items, 0.0, 0.0, pos)
	return pos


# Computes tree-style positions, storing pos[node_id] instead of instantiating nodes (no edges or
# labels). Returns Vector2(width, bottom_y) the items occupy.
func _tree_positions(items: Array, x_center: float, y: float, pos: Dictionary) -> Vector2:
	var cur_y: float = y
	var max_w: float = NODE_WIDTH
	if items.is_empty():
		return Vector2(NODE_WIDTH, y)
	for item: Dictionary in items:
		var nid: String = str(item.get("node_id", ""))
		if item.get("type", "round") == "fork":
			if nid != "":
				pos[nid] = Vector2(x_center - NODE_WIDTH * 0.5, cur_y)
			cur_y += NODE_HEIGHT + V_GAP
			var paths: Array = item.get("paths", [])
			var path_widths: Array = []
			for path: Dictionary in paths:
				path_widths.append(maxf(_measure_items_width(path.get("items", [])), NODE_WIDTH))
			var total_w: float = 0.0
			for w in path_widths:
				total_w += w
			if paths.size() > 1:
				total_w += (paths.size() - 1) * H_GAP
			max_w = maxf(max_w, total_w)
			var col_x: float = x_center - total_w * 0.5
			var max_branch_y: float = cur_y
			for pi in paths.size():
				var pw: float = path_widths[pi]
				var path_cx: float = col_x + pw * 0.5
				var sub: Vector2 = _tree_positions(
					(paths[pi] as Dictionary).get("items", []),
					path_cx,
					cur_y + PATH_LABEL_HEIGHT + V_GAP,
					pos
				)
				max_branch_y = maxf(max_branch_y, sub.y)
				col_x += pw + H_GAP
			cur_y = max_branch_y
		else:
			if nid != "":
				pos[nid] = Vector2(x_center - NODE_WIDTH * 0.5, cur_y)
			cur_y += NODE_HEIGHT + V_GAP
	return Vector2(max_w, cur_y)


# Aligns the top-center of the graph (where the first item sits, at x=0, y=0
# in canvas-local space) with the top-center of the visible area.
func _center_initial_view() -> void:
	# In case size hasn't been finalised yet, wait one more frame.
	if size.x <= 0.0:
		await get_tree().process_frame
	_pan_offset = Vector2(size.x * 0.5, VIEW_TOP_MARGIN)
	_apply_transform()


# Recursively measures the width an items[] array will consume at layout time.
func _measure_items_width(items: Array) -> float:
	var max_w: float = NODE_WIDTH
	for item in items:
		if item.get("type", "round") == "fork":
			var paths: Array = item.get("paths", [])
			var sub_total: float = 0.0
			for path in paths:
				sub_total += max(_measure_items_width(path.get("items", [])), NODE_WIDTH)
			if paths.size() > 1:
				sub_total += (paths.size() - 1) * H_GAP
			max_w = max(max_w, sub_total)
	return max_w


# ---------------------------------------------------------------------------
# Node makers
# ---------------------------------------------------------------------------


# is_terminal: true when this node ends the run (no path leads beyond it).
# A node's control is rebuilt only when its signature in _layout_graph changes. That signature covers the
# whole display item (through the node's content hash and the badges), is_terminal, whether the node is
# selected, map_mode, the colour mode and the mini-game lookup. Anything else this function or its helpers come to read must be added to it, or an edit to it
# will not show until something else about the node changes.
func _make_node(item: Dictionary, is_terminal: bool = false) -> Control:
	var item_type: String = item.get("type", "round")
	var round_type: String = item.get("round_type", "normal") if item_type == "round" else ""
	# Effect rounds (incl. un-migrated legacy cursed/blessed) take their node accent + glyph
	# straight from the round's author-set visuals (see _effect_look).
	var effect_look: Dictionary = (
		_effect_look(item) if round_type in ["effect", "cursed", "blessed"] else {}
	)
	# A fork whose other choices lead on can still end the run on one left unconnected. The builder shows it as
	# it shows any ending, so it is not left that way by accident; the player's map keeps it to itself.
	var ending_choices: Array = []
	if item_type == "fork" and not map_mode and not is_terminal:
		ending_choices = JourneyGraph.choices_that_end_the_run(item.get("paths", []))
	var ends_the_run: bool = is_terminal or not ending_choices.is_empty()
	# Nodes that end the run use AMBER; boss / effect rounds get their own accent; else the type colour.
	var accent: Color
	if ends_the_run:
		accent = UITheme.AMBER
	elif round_type == "boss":
		accent = UITheme.DANGER
	elif not effect_look.is_empty():
		accent = effect_look["color"]
	else:
		accent = _type_color(item_type)
	# A round's own glyph (boss, pool) comes from round_card_face, the same place as its sublabel.
	var round_icon: String = (
		str(round_card_face(item, map_mode)["icon"]) if item_type == "round" else ""
	)
	var icon: String
	if round_icon != "":
		icon = round_icon
	elif not effect_look.is_empty():
		icon = effect_look["icon"]
	else:
		icon = _type_icon(item_type)
	var primary: String = _type_label(item)
	var secondary: String = _type_sublabel(item)
	if is_terminal:
		secondary = secondary + ("  ·  " if secondary != "" else "") + "END OF RUN"
	elif not ending_choices.is_empty():
		secondary = (
			secondary
			+ ("  ·  " if secondary != "" else "")
			+ JourneyGraph.ending_choices_text(ending_choices)
		)

	var panel: PanelContainer = PanelContainer.new()
	panel.size = Vector2(NODE_WIDTH, NODE_HEIGHT)
	panel.custom_minimum_size = Vector2(NODE_WIDTH, NODE_HEIGHT)
	# Map mode: nodes ignore the mouse so clicks pass through to pan/zoom.
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE if map_mode else Control.MOUSE_FILTER_STOP

	# The full name on hover, since the label may be trimmed. Only when the node has no warning of its
	# own to explain — that text is the more urgent thing to read, and it owns the same tooltip.
	if not map_mode and str(item.get("warning", "")) == "" and primary != "":
		panel.tooltip_text = primary

	# Selected nodes get a heavier border via _node_stylebox.
	var is_selected: bool = _current_layout_node_id in _selected_ids
	panel.add_theme_stylebox_override("panel", _node_stylebox(accent, is_selected, ends_the_run))

	# Stash the display item so content_bounds / fit-to-view can identify node panels.
	panel.set_meta("graph_item", item)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(margin)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	# Icon
	var icon_lbl: Label = Label.new()
	icon_lbl.text = icon
	icon_lbl.add_theme_color_override("font_color", MapStyle.on_node(accent, journey_look))
	icon_lbl.add_theme_font_size_override("font_size", 22)
	icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon_lbl)

	# Start-of-journey marker — a bright "START" tag pinned to the front of the row so the entry point
	# is obvious at a glance (the structural sibling of END OF RUN on the terminal node). The flag is
	# set in _layout_graph for author mode only, so it never shows on the player map.
	if item.get("is_start", false):
		var start_lbl: Label = Label.new()
		start_lbl.text = "START"
		start_lbl.add_theme_color_override(
			"font_color", MapStyle.on_node(UITheme.CYAN, journey_look)
		)
		start_lbl.add_theme_font_size_override("font_size", 11)
		start_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		start_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(start_lbl)
		row.move_child(start_lbl, 0)

	# A sequel's STARTS FROM node: where a run continued from an ending of the earlier journey begins
	# (JourneySequel). The same tag as START, marked ⏭ like CONTINUES FROM, so a branch that only a
	# continued run reaches doesn't look like an orphan.
	if item.get("is_sequel_start", false):
		var sequel_start_lbl: Label = Label.new()
		sequel_start_lbl.text = "⏭ START"
		sequel_start_lbl.add_theme_color_override(
			"font_color", MapStyle.on_node(UITheme.CYAN, journey_look)
		)
		sequel_start_lbl.add_theme_font_size_override("font_size", 11)
		sequel_start_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sequel_start_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(sequel_start_lbl)
		row.move_child(sequel_start_lbl, 0)

	# FINISH marker — the aftercare-sequence entry played by the FINISH button (off the main graph).
	if item.get("is_finish", false):
		var finish_lbl: Label = Label.new()
		finish_lbl.text = "🏁 DEFAULT"  # the journey's default aftercare entry
		finish_lbl.add_theme_color_override(
			"font_color", MapStyle.on_node(UITheme.MAGENTA, journey_look)
		)
		finish_lbl.add_theme_font_size_override("font_size", 11)
		finish_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		finish_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(finish_lbl)
		row.move_child(finish_lbl, 0)

	# Labels column
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var primary_lbl: Label = Label.new()
	primary_lbl.text = primary
	primary_lbl.add_theme_color_override(
		"font_color", MapStyle.on_node(journey_look.text, journey_look)
	)
	primary_lbl.add_theme_font_size_override("font_size", 13)
	# Ellipsis rather than a hard clip: a name cut mid-word with no mark reads as the name itself, so an
	# author cannot tell "Trading with the Comn" from a typo. The panel already stops the mouse in the
	# editor, so the full text is one hover away.
	primary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	primary_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(primary_lbl)

	var secondary_lbl: Label = Label.new()
	secondary_lbl.text = secondary
	secondary_lbl.add_theme_color_override(
		"font_color", MapStyle.on_node(journey_look.quiet_words(UITheme.DARK_TEXT), journey_look)
	)
	secondary_lbl.add_theme_font_size_override("font_size", 10)
	secondary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	secondary_lbl.uppercase = true
	secondary_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(secondary_lbl)

	# Soft validation: an author-facing ⚠ at the right edge of a node with a problem (a round with no
	# funscript, a moved source file, an unreachable island, …). The builder supplies the text via
	# warning_provider; never present in map mode. Added to `row` (a real container child, so it always
	# lays out); the glyph ignores the mouse like the rest of the node, and the detail shows as the
	# node's hover tooltip (the panel already stops the mouse in the editor).
	var warning: String = str(item.get("warning", ""))
	if warning != "":
		panel.tooltip_text = warning
		var warn_lbl: Label = Label.new()
		warn_lbl.text = "⚠"
		warn_lbl.add_theme_color_override(
			"font_color", MapStyle.on_node(UITheme.STATUS_WARNING, journey_look)
		)
		warn_lbl.add_theme_font_size_override("font_size", 18)
		warn_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		warn_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(warn_lbl)

	_add_marker_badges(panel, _node_markers(item), accent)
	return panel


# What sets this node apart that the subtitle has no room for, as [{glyph, tip}] — each drawn as a badge
# on the node's top edge (_add_marker_badges), its tip shown on hover.
func _node_markers(item: Dictionary) -> Array:
	var markers: Array = []
	# The change view's mark (the builder's change_provider): on any type of node, and first, so it is
	# always in the same place.
	match str(item.get("change_mark", "")):
		CHANGE_ADDED:
			markers.append({"glyph": "＋", "tip": "New since the last save."})
		CHANGE_CHANGED:
			markers.append({"glyph": "●", "tip": "Changed since the last save."})
	match str(item.get("type", "round")):
		"round":
			if item.get("is_warmup", false):
				markers.append({"glyph": "⏭", "tip": "Warmup round — the player can skip it."})
			# Pending segments (editor only by construction: saved journeys never carry segment keys —
			# the save consumes them into the media). One reads as the trim it is; several, the count.
			var segs: Array = JourneyData.normalize_segments(item)
			if segs.size() == 1:
				var seg: Dictionary = segs[0]
				var seg_out: int = int(seg.get("out_ms", 0))
				var window: String = (
					"%s–%s"
					% [
						JourneyData.ms_to_mmss(int(seg.get("in_ms", 0))),
						JourneyData.ms_to_mmss(seg_out) if seg_out > 0 else "end",
					]
				)
				markers.append({"glyph": "✂", "tip": "Trimmed to %s on save." % window})
			elif segs.size() > 1:
				markers.append({"glyph": "✂", "tip": "%d segments, joined on save." % segs.size()})
		"fork":
			# A silent fork routes on arrival without a screen. Never on the player's map, which keeps
			# a silent fork anonymous.
			if not map_mode and JourneyData.fork_is_silent(item):
				(
					markers
					. append(
						{
							"glyph": "🔇",
							"tip": "Silent — routes on arrival. The player never sees this fork.",
						}
					)
				)
			# A ticked choice connected to nothing has no line to carry its ⏭ (_sequel_choice_mark), so the
			# fork carries it. With no nodes given, only those choices count.
			var open_ticked: Array = JourneySequel.choices_needing_sequel(
				item, item.get("paths", []), {}
			)
			if not map_mode and not open_ticked.is_empty():
				var numbers: Array = open_ticked.map(
					func(index: int) -> String: return str(index + 1)
				)
				(
					markers
					. append(
						{
							"glyph": "⏭",
							"tip":
							(
								"Choice %s (connected to nothing) is only offered with a sequel installed."
								% ", ".join(PackedStringArray(numbers))
							),
						}
					)
				)
	return markers


# Pins `markers` as small badges just above the node's top border at its right end, so they take none of
# the node's own room. They sit on a plain Control laid over the node, because the node's own container
# would stretch any direct child to fill it.
func _add_marker_badges(panel: PanelContainer, markers: Array, accent: Color) -> void:
	if markers.is_empty():
		return
	var layer: Control = Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(layer)
	var strip: HBoxContainer = HBoxContainer.new()
	strip.add_theme_constant_override("separation", 3)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	# Grows up and left from the node's top-right, its bottom resting just above the border.
	strip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	strip.offset_bottom = -MARKER_BADGE_GAP - panel.get_theme_stylebox("panel").get_margin(SIDE_TOP)
	strip.offset_top = strip.offset_bottom
	strip.offset_right = -MARKER_BADGE_INSET
	layer.add_child(strip)
	for marker: Dictionary in markers:
		strip.add_child(_marker_badge(str(marker["glyph"]), str(marker["tip"]), accent))


func _marker_badge(glyph: String, tip: String, accent: Color) -> PanelContainer:
	var badge: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.0, 0.06, 1.0)
	style.border_color = accent
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	badge.add_theme_stylebox_override("panel", MapStyle.badge_box(accent, journey_look, style))
	# Hover explains it in the editor; the player's map lets the mouse through, as every node there does.
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE if map_mode else Control.MOUSE_FILTER_PASS
	badge.tooltip_text = tip
	var label: Label = Label.new()
	label.text = glyph
	label.add_theme_font_size_override("font_size", MARKER_GLYPH_SIZE)
	label.add_theme_color_override("font_color", MapStyle.on_node(journey_look.text, journey_look))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(label)
	return badge


# The colour a path is drawn in: the app's `plain`, or what the journey's style makes of it on the player's map.
func _path_colour(plain: Color) -> Color:
	return MapStyle.path_colour(plain, journey_look)


func _node_stylebox(accent: Color, selected: bool, terminal: bool = false) -> StyleBoxFlat:
	return MapStyle.node_box(
		accent, terminal, journey_look, _plain_node_box(accent, selected, terminal)
	)


# A node's card in the app's own look, which is also the builder's canvas: the only place a node is ever selected.
func _plain_node_box(accent: Color, selected: bool, terminal: bool) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0.04, 0.0, 0.06, 0.96)
	# Selection is WHITE, not more of the node's own colour. Every node type already glows in its accent
	# — two amber storyboards side by side both looked lit, and the selected one was only slightly more
	# so. A colour no node owns is unambiguous at any zoom.
	s.border_color = UITheme.WHITE_SOFT if selected else accent
	# Border: thicker when selected; slightly heavier than default when terminal.
	var w: int = 3 if selected else (2 if terminal else 1)
	s.border_width_left = w
	s.border_width_right = w
	s.border_width_top = w
	s.border_width_bottom = w
	s.corner_radius_top_left = 6
	s.corner_radius_top_right = 6
	s.corner_radius_bottom_left = 6
	s.corner_radius_bottom_right = 6
	if selected:
		s.shadow_color = Color(UITheme.WHITE_SOFT, 0.35)
		s.shadow_size = 8
	elif terminal:
		# Warm amber glow to signal "this is where the run ends".
		s.shadow_color = Color(accent.r, accent.g, accent.b, 0.55)
		s.shadow_size = 14
	return s


func _type_color(item_type: String) -> Color:
	match item_type:
		"round":
			return UITheme.PURPLE_BRIGHT
		"shop":
			return UITheme.AMBER
		"storyboard":
			return UITheme.CYAN
		"fork":
			return UITheme.MAGENTA
		"checkpoint":
			return UITheme.SUCCESS
		"minigame":
			return UITheme.MINIGAME
		"loop_start", "loop_end":
			return UITheme.TOXIC_GREEN
	return UITheme.PURPLE_MID


func _type_icon(item_type: String) -> String:
	match item_type:
		"round":
			return "▶"
		"shop":
			return "◆"
		"storyboard":
			return "◈"
		"fork":
			return "⑂"
		"checkpoint":
			return "⚑"
		"minigame":
			return "◎"
		"loop_start":
			return "▸"
		"loop_end":
			return "↺"
	return "•"


# Node accent colour + glyph for an effect round: the author's border colour + card icon,
# or the baked look for a legacy cursed/blessed round that hasn't been re-saved yet.
func _effect_look(item: Dictionary) -> Dictionary:
	match str(item.get("round_type", "")):
		"cursed":
			return {"color": UITheme.PAIR_CURSE, "icon": "☠"}
		"blessed":
			return {"color": UITheme.PAIR_BOON, "icon": "✦"}
		_:
			var hex: String = str(item.get("frame_color", ""))
			var color: Color = (
				Color.html(hex)
				if (hex != "" and Color.html_is_valid(hex))
				else Color.html(JourneyData.EFFECT_COLOR_NEUTRAL)
			)
			var glyph: String = str(item.get("card_icon", ""))
			return {"color": UITheme.effect_colour(color), "icon": glyph if glyph != "" else "✦"}


func _type_label(item: Dictionary) -> String:
	var item_type: String = item.get("type", "round")
	match item_type:
		"round":
			var n: String = item.get("name", "")
			return n if n != "" else "Round"
		"shop":
			var n2: String = item.get("title", "")
			return n2 if n2 != "" else "Shop"
		"storyboard":
			# The author's title first, exactly as a round uses its name. Falling back to the first
			# SPEAKER was a guess that read as a character list rather than as a map — every scene the
			# same character opens looked identical, which is the whole problem a title solves. Kept as
			# the fallback so an untitled storyboard still says something.
			var sb_title: String = str(item.get("name", "")).strip_edges()
			if sb_title != "":
				return sb_title
			var first_speaker: String = ""
			var lines: Array = item.get("lines", [])
			if lines.size() > 0:
				first_speaker = lines[0].get("speaker", "")
			return first_speaker if first_speaker != "" else "Storyboard"
		"fork":
			# A silent fork resolves on arrival and is never shown, so on the PLAYER's map it is a
			# marker and nothing else — its title is the decision being made, which is the one thing
			# it must not announce. The author still sees what they named it in the builder.
			if map_mode and JourneyData.fork_is_silent(item):
				return "Fork"
			var n3: String = item.get("title", "")
			return n3 if n3 != "" else "Fork"
		"checkpoint":
			var cn: String = item.get("name", "")
			return cn if cn != "" else "Checkpoint"
		"minigame":
			var game_name: String = str(_minigame_info(item).get("name", ""))
			return game_name if game_name != "" else "Mini-game"
		"loop_start":
			return "Loop Start"
		"loop_end":
			return "Loop End"
	return "?"


# {name, kind} of the game a mini-game node plays, or {} when it plays none (or one no longer in the
# library).
func _minigame_info(item: Dictionary) -> Dictionary:
	return minigame_lookup.get(str(item.get("game", "")), {})


func _type_sublabel(item: Dictionary) -> String:
	var item_type: String = item.get("type", "round")
	match item_type:
		"round":
			var c: int = item.get("coins", 0)
			var rlabel: String = str(round_card_face(item, map_mode)["label"])
			# Warmup and pending segments are badges on the node's edge (_node_markers), not text here.
			return "%s   ♦ %d" % [rlabel, c] if c > 0 else rlabel
		"shop":
			return "SHOP"
		"storyboard":
			var n: int = (item.get("lines", []) as Array).size()
			# Show the storyboard's number (matches "Storyboard N" in save errors) when known.
			var ord: int = int(item.get("type_ordinal", 0))
			var head: String = "STORYBOARD %d" % ord if ord > 0 else "STORYBOARD"
			var sub: String = "%s   %d LINE%s" % [head, n, "S" if n != 1 else ""]
			var rewards: Array = []
			if int(item.get("coins", 0)) > 0:
				rewards.append("♦ %d" % int(item.get("coins", 0)))
			if str(item.get("item", "")) != "":
				rewards.append("+ ITEM")
			if not rewards.is_empty():
				sub += "   " + "  ".join(rewards)
			return sub
		"fork":
			var paths: Array = item.get("paths", [])
			return (
				"%s   %d PATHS" % [_fork_type_label(item.get("resolution", "choice")), paths.size()]
			)
		"checkpoint":
			return "SAVE POINT"
		"minigame":
			var kind: String = str(_minigame_info(item).get("kind", ""))
			return MINIGAME_KIND_LABELS.get(kind, "MINI-GAME — NO GAME PICKED")
		"loop_start":
			return "TOP OF THE LOOP"
		"loop_end":
			var conds: Array = item.get("loop_conditions", [])
			if conds.is_empty():
				return "LOOP   (PLAYS ONCE)"
			if conds.size() == 1:
				return "LOOP   " + _loop_cond_short(conds[0])  # show the actual rule, not "1 condition"
			var combine: String = "ALL" if str(item.get("loop_combine", "any")) == "all" else "ANY"
			return "LOOP   EXIT %s OF %d" % [combine, conds.size()]
	return ""


# What a round's card says about its kind: {icon, label}. `icon` "" means the card's usual glyph (the round
# arrow, or an effect round's own icon); `label` is the sublabel before the coin count. Pure, so the
# builder's wording is tested without a canvas.
#
# The builder tells the author what a pool can roll and whether a boss has an authored fight. The player's
# map (and the image export, which renders the same way) keeps both looking as they always did: a pool
# card that said ENCOUNTER POOL, or showed a ⚔ inside it, would tell the player the next round is a roll
# and that a boss is among the outcomes.
#
# Everything read here is in the node's data, so the card's content hash in _layout_graph already changes
# when an entry, an entry's type or a boss's timeline does.
static func round_card_face(item: Dictionary, on_player_map: bool) -> Dictionary:
	match str(item.get("round_type", "normal")):
		"boss":
			var timeline: Variant = item.get("timeline", {})
			var has_fight: bool = (
				not on_player_map
				and timeline is Dictionary
				and not RoundTimeline.is_empty(timeline as Dictionary)
			)
			return {"icon": "⚔", "label": "BOSS FIGHT" if has_fight else "BOSS ROUND"}
		"effect", "cursed", "blessed":
			return {"icon": "", "label": "✦ EFFECT ROUND"}
		"pool":
			if on_player_map:
				return {"icon": "", "label": "ROUND"}
			var entries: Array = item.get("pool_entries", []) as Array
			var label: String = "ENCOUNTER POOL · %d" % entries.size()
			if _pool_can_roll_a_boss(entries):
				label += " · ⚔"
			return {"icon": "🎲", "label": label}
	return {"icon": "", "label": "ROUND"}


static func _pool_can_roll_a_boss(entries: Array) -> bool:
	for entry: Variant in entries:
		if entry is Dictionary and str((entry as Dictionary).get("round_type", "normal")) == "boss":
			return true
	return false


# A compact one-line description of a single loop exit condition, for the Loop End node sublabel.
func _loop_cond_short(c: Dictionary) -> String:
	match str(c.get("kind", "repeats")):
		"repeats":
			return "×%d" % int(c.get("count", 1))
		"counter":
			var cn: String = str(c.get("counter", "")).strip_edges()
			var op: String = "≤" if str(c.get("cmp", "gte")) == "lte" else "≥"
			return (
				"UNTIL %s %s %d" % [cn if cn != "" else "COUNTER", op, int(c.get("threshold", 0))]
			)
		"flag":
			var fn: String = str(c.get("flag", "")).strip_edges()
			return "UNTIL %s SET" % (fn if fn != "" else "FLAG")
		"item":
			return "UNTIL HAS ITEM"
	return "EXIT"


# Sublabel prefix for a fork node, by resolution: "FORK" (choice), "RANDOM FORK",
# "CONDITIONAL FORK", "SACRIFICE FORK".
func _fork_type_label(resolution: String) -> String:
	match resolution:
		"random":
			return "RANDOM FORK"
		"conditional":
			return "CONDITIONAL FORK"
		"sacrifice":
			return "SACRIFICE FORK"
	return "FORK"


# ---------------------------------------------------------------------------
# Loop region bands
# ---------------------------------------------------------------------------


# Appends a faint region band behind a Loop pair: the bounding box of the Start, the End, and every body
# node between them, padded a little. Canvas-local coords — drawn on _canvas beneath the edges and cards.
func _add_loop_band(start_id: String, end_id: String, nodes: Dictionary) -> void:
	var body: Dictionary = _loop_body_for(start_id, end_id, nodes)
	var min_p: Vector2 = Vector2(INF, INF)
	var max_p: Vector2 = Vector2(-INF, -INF)
	var found: bool = false
	for nid: String in body:
		if not _node_ctrls.has(nid):
			continue
		var c: Control = _node_ctrls[nid]
		found = true
		min_p.x = minf(min_p.x, c.position.x)
		min_p.y = minf(min_p.y, c.position.y)
		max_p.x = maxf(max_p.x, c.position.x + c.size.x)
		max_p.y = maxf(max_p.y, c.position.y + c.size.y)
	if not found:
		return
	var pad: float = 14.0
	var rect: Rect2 = Rect2(min_p - Vector2(pad, pad), (max_p - min_p) + Vector2(pad, pad) * 2.0)
	_bands.append({"rect": rect, "color": UITheme.TOXIC_GREEN})


# Drops the cached loop bodies (and the predecessor map they were walked with) when the graph's structure
# is no longer the one they were found in. A selection click or a drag leaves the structure alone, so its
# layout reuses every body and only measures the band rects again.
func _check_loop_body_cache(nodes: Dictionary) -> void:
	var structure: int = _loop_structure_signature(nodes)
	if _loop_body_structure_known and structure == _loop_body_structure:
		return
	_loop_body_structure = structure
	_loop_body_structure_known = true
	_loop_body_cache = {}
	_loop_predecessors = {}
	_loop_predecessors_built = false


# The body of the Loop pair start_id → end_id, from the cache when this structure already walked it.
# Callers check the cache against the current graph first (_check_loop_body_cache).
func _loop_body_for(start_id: String, end_id: String, nodes: Dictionary) -> Dictionary:
	var cached: Dictionary = _loop_body_cache.get(end_id, {})
	if not cached.is_empty() and str(cached["start"]) == start_id:
		return cached["body"]
	if not _loop_predecessors_built:
		_loop_predecessors = _predecessor_map(nodes)
		_loop_predecessors_built = true
	var body: Dictionary = _loop_body_ids(start_id, end_id, nodes, _loop_predecessors)
	_loop_body_cache[end_id] = {"start": start_id, "body": body}
	return body


# What a loop body depends on, hashed. _loop_body_ids walks out-edges forwards from the Start and
# predecessors backwards from the End, so a body is decided by which node ids exist and where each one's
# out-edges point. Each node's type and loop_to are in too: they decide which Start/End pairs exist. Nothing
# else is — positions, sizes and the rest of a node's data only move a band's rect, which is measured from
# the controls every layout. Values are hashed as stored (no str()), so any change to them still shows.
static func _loop_structure_signature(nodes: Dictionary) -> int:
	var structure: Array = []
	for id: String in nodes:
		var n: Dictionary = nodes[id]
		var targets: Array = []
		for e: Dictionary in n.get("out", []):
			targets.append(e.get("to", ""))
		var loop_to: Variant = (n.get("data", {}) as Dictionary).get("loop_to", "")
		structure.append([id, n.get("type", ""), loop_to, targets])
	return structure.hash()


# Body node ids of a Loop pair: the Start, the End, and every node on a path from Start to End. A forward
# walk from the Start intersected with the End's ancestors (loop_to isn't an edge, so the exit branch past
# the End is excluded). Local to the display graph — no dependency on the editor model.
# `predecessors` is _predecessor_map(nodes), passed in so a journey with several loops builds it once:
# finding a node's predecessors by scanning every node's out-edges, per visited node, per loop, was
# quadratic and showed on big journeys.
static func _loop_body_ids(
	start_id: String, end_id: String, nodes: Dictionary, predecessors: Dictionary
) -> Dictionary:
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
		stack.append_array(predecessors.get(id, []))
	var body: Dictionary = {start_id: true, end_id: true}
	for id: String in forward:
		if reaches_end.has(id):
			body[id] = true
	return body


# {target id: [ids of the nodes with an out-edge to it]}, one entry per edge (a node with two edges to the
# same target is listed twice, as the old per-edge scan pushed it twice). Every target is keyed as written,
# dangling and "" included; the walk in _loop_body_ids skips those exactly as it skips any unknown id.
static func _predecessor_map(nodes: Dictionary) -> Dictionary:
	var predecessors: Dictionary = {}
	for pid: String in nodes:
		for e: Dictionary in (nodes[pid] as Dictionary).get("out", []):
			var to: String = str(e.get("to", ""))
			if not predecessors.has(to):
				predecessors[to] = []
			(predecessors[to] as Array).append(pid)
	return predecessors


# ---------------------------------------------------------------------------
# Map backdrop
# ---------------------------------------------------------------------------


# Sets the full backdrop stack (empty clears), forwarding to the canvas. Each entry is
# {texture, offset, scale, opacity}. Offsets/scales are canvas-local — the same space as node positions —
# so the same values give identical alignment in the editor and the in-game map.
func set_backdrops(list: Array) -> void:
	_backdrops = list
	_canvas.set_backdrops(list)


# Updates just one layer's placement, reusing the loaded texture — for live slider edits without reload.
func set_backdrop_transform(
	index: int, offset: Vector2, image_scale: float, opacity: float, rotation: float
) -> void:
	if index < 0 or index >= _backdrops.size():
		return
	var b: Dictionary = _backdrops[index]
	b["offset"] = offset
	b["scale"] = image_scale
	b["opacity"] = opacity
	b["rotation"] = rotation
	_canvas.set_backdrops(_backdrops)


# Editor only: reposition mode on layer `index` (-1 = off). While on, a full-view catcher turns left-drag
# into "move that layer" (wheel still zooms) so the author can slide it under the nodes. Persists on release.
func set_backdrop_reposition(index: int) -> void:
	_reposition_index = index
	if index >= 0 and _backdrop_catcher == null:
		_backdrop_catcher = Control.new()
		_backdrop_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
		_backdrop_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
		_backdrop_catcher.gui_input.connect(_on_backdrop_catcher_input)
		var hint: Label = Label.new()
		hint.text = "REPOSITIONING BACKDROP — DRAG TO MOVE, SCROLL TO ZOOM. TURN OFF WHEN DONE."
		hint.add_theme_color_override("font_color", UITheme.CYAN)
		hint.add_theme_font_size_override("font_size", 12)
		hint.position = Vector2(12, 12)
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_backdrop_catcher.add_child(hint)
		add_child(_backdrop_catcher)
	elif index < 0 and _backdrop_catcher != null:
		_backdrop_catcher.queue_free()
		_backdrop_catcher = null


func _on_backdrop_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, _zoom + ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, _zoom - ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_backdrop_dragging = true
				_last_mouse = mb.position
			elif _backdrop_dragging:
				_backdrop_dragging = false
				if _reposition_index >= 0 and _reposition_index < _backdrops.size():
					backdrop_moved.emit(
						_reposition_index, (_backdrops[_reposition_index] as Dictionary)["offset"]
					)
		_backdrop_catcher.accept_event()
	elif event is InputEventMouseMotion and _backdrop_dragging:
		if _reposition_index >= 0 and _reposition_index < _backdrops.size():
			var mm := event as InputEventMouseMotion
			var b: Dictionary = _backdrops[_reposition_index]
			b["offset"] = (b["offset"] as Vector2) + (mm.position - _last_mouse) / _zoom
			_last_mouse = mm.position
			_canvas.set_backdrops(_backdrops)
		_backdrop_catcher.accept_event()


# ---------------------------------------------------------------------------
# Edges
# ---------------------------------------------------------------------------


# The control an edge endpoint attaches to: the node itself, or — when it's inside a collapsed group —
# that group's bar (so a boundary-crossing edge reroutes to the bar instead of vanishing). null when
# it resolves to nothing (a deleted target).
func _edge_endpoint_ctrl(id: String) -> Control:
	if _node_ctrls.has(id):
		return _node_ctrls[id]
	if _collapsed_frame_of.has(id):
		return _collapsed_frame_of[id]
	return null


# Appends an orthogonal edge that leaves the source and enters the target on whichever faces point
# toward each other (top / bottom / left / right) — so a sideways or upward connection lands on the
# side or bottom of the node instead of always routing into its top.
func _add_edge_between(
	src: Control, tgt: Control, color: Color, width: float = 2.0, dashed: bool = false
) -> void:
	var route: Dictionary = _edge_route(src, tgt)
	(
		_edges
		. append(
			{
				"points": route["points"],
				"arrow_dir": route["arrow_dir"],
				"color": color,
				"width": width,
				"dashed": dashed,
			}
		)
	)


# ── Traffic heatmap (audit overlay) ──────────────────────────────────────────


# Applies (or clears, with {}) the audit's Monte-Carlo traffic overlay:
# {nodes: {id: pct}, edges: {"id:edge_idx": pct}}. Re-renders immediately.
func set_traffic(traffic: Dictionary) -> void:
	_traffic = traffic
	_rebuild_now()


# Applies (or clears, with []) the route-recap overlay from an ordered trail
# of visited node ids. Re-renders immediately.
func set_route(trail: Array) -> void:
	_route_nodes = {}
	_route_edges = {}
	for i: int in trail.size():
		_route_nodes[str(trail[i])] = true
		if i > 0:
			_route_edges["%s>%s" % [str(trail[i - 1]), str(trail[i])]] = true
	_rebuild_now()


# Tears the canvas down and lays it out again in this same call, for the overlay setters above. They
# used to lay out on top of whatever was there, stacking a second set of node controls, edges and
# traffic chips until the next refresh(). Not refresh() itself: that defers the layout, and the end
# screen reads the new node controls straight after set_route (set_marker_at).
# It also answers any refresh() still waiting on its deferred layout, so that queued call does nothing;
# a refresh() after this, in the same frame, still gets a layout of its own.
func _rebuild_now() -> void:
	_prepare_canvas_for_layout()
	_layout_pending = false
	_layout_graph()


# Traffic share → color: a temperature ramp — light green (extremely rare)
# through amber to red (extremely common). sqrt spreads the low end so 5% vs
# 25% is still visibly different.
func _traffic_color(pct: float) -> Color:
	var t: float = sqrt(clampf(pct / 100.0, 0.0, 1.0))
	var cold: Color = Color(0.6, 1.0, 0.6)  # light green — extremely rare
	var mid: Color = Color(1.0, 0.75, 0.2)  # amber — moderate traffic
	var hot: Color = Color(1.0, 0.2, 0.15)  # red — extremely common
	if t < 0.5:
		return cold.lerp(mid, t * 2.0)
	return mid.lerp(hot, (t - 0.5) * 2.0)


# A small "N%" chip floated above a node's top-right corner (editor heatmap only). Returns the chip, so the
# overlay can take it off again.
func _attach_traffic_chip(ctrl: Control, pct: float) -> Control:
	var chip: Label = Label.new()
	chip.text = ("%.1f%%" if pct > 0.0 and pct < 1.0 else "%.0f%%") % pct
	chip.custom_minimum_size = Vector2(NODE_WIDTH, 0)
	chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	chip.position = Vector2(0, -14)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_font_size_override("font_size", 10)
	chip.add_theme_color_override("font_color", _traffic_color(pct))
	ctrl.add_child(chip)
	return chip


# ── ± STATE overlay ──────────────────────────────────────────────────────────

# Above this many items, a shop's stock shows as one "🛒 N items" chip in the ALL view. A pool shop can
# stock nearly every item, and a chip per item would bury the node. Picking one item still shows it.
const STATE_SHOP_CHIP_LIMIT: int = 3


# The marks to show: all of them (shop stock folded when long), or only the picked name's.
func _focused_marks(marks: Array) -> Array:
	if _state_focus == "":
		var stock: int = 0
		for mark: Dictionary in marks:
			if str(mark.get("group", "")) == "shop":
				stock += 1
		if stock <= STATE_SHOP_CHIP_LIMIT:
			return marks
		var folded: Array = marks.filter(
			func(mark: Dictionary) -> bool: return str(mark.get("group", "")) != "shop"
		)
		folded.push_front({"tone": "set", "text": "🛒 %d items" % stock})
		return folded
	var out: Array = []
	for mark: Dictionary in marks:
		if JourneyData.state_focus_key(str(mark["kind"]), str(mark["name"])) == _state_focus:
			out.append(mark)
	return out


# Whether a node changes or checks the picked name through one of its choices, which keeps it lit even
# though the chips sit on the line rather than under the node.
func _node_touches_focus(id: String, node: Dictionary) -> bool:
	var edges: Dictionary = _state_marks.get("edges", {})
	for ei: int in (node.get("out", []) as Array).size():
		if not _focused_marks(edges.get("%s:%d" % [id, ei], [])).is_empty():
			return true
	return false


# One chip: the mark's text on a dark pill, so it stays readable over lines and the grid. The + / − / ⚑ /
# ⚐ / 🔒 in the text carry the meaning, so the colour is a second cue rather than the only one.
func _make_state_chip(mark: Dictionary) -> Control:
	var tint: Color = UITheme.CYAN
	match str(mark.get("tone", "")):
		"up":
			tint = UITheme.OK
		"down":
			tint = UITheme.ERROR_SOFT
		"set":
			tint = UITheme.AMBER
		"clear":
			tint = UITheme.TEXT_HINT
	var chip: PanelContainer = PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.0, 0.05, 0.88)
	sb.border_color = Color(tint, 0.7)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	chip.add_theme_stylebox_override("panel", sb)
	var label: Label = Label.new()
	label.text = str(mark.get("text", ""))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 10)
	label.add_theme_color_override("font_color", tint)
	chip.add_child(label)
	return chip


# A node's chips, wrapped in rows under its card. Children of the card, so they move with a drag and
# fade with it. Returns the row container, so the overlay can take it off again.
func _attach_state_chips(ctrl: Control, marks: Array) -> Control:
	var flow: HFlowContainer = HFlowContainer.new()
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow.add_theme_constant_override("h_separation", 3)
	flow.add_theme_constant_override("v_separation", 3)
	flow.position = Vector2(0, NODE_HEIGHT + 4)
	flow.size = Vector2(NODE_WIDTH, 0)
	for mark: Dictionary in marks:
		flow.add_child(_make_state_chip(mark))
	ctrl.add_child(flow)
	return flow


# The chip on a fork choice's line for ONLY WITH A SEQUEL THAT CONTINUES FROM HERE (SERIES_DESIGN.md 3.9.4),
# or {}: on the builder's canvas ⏭ on every ticked choice, so the author sees which depend on a sequel; on
# the player's map 🔒 on one shown locked to this player (JourneySequel.map_without_missing_choices marks it).
func _sequel_choice_mark(
	is_fork: bool, fork: Dictionary, edge: Dictionary, nodes: Dictionary
) -> Dictionary:
	if not is_fork:
		return {}
	if map_mode:
		if bool(edge.get(JourneySequel.LOCKED_ON_MAP_KEY, false)):
			return {"tone": "clear", "text": "🔒"}
		return {}
	if JourneySequel.choice_needs_sequel(fork.get("data", {}), edge, nodes):
		return {"tone": "", "text": "⏭"}
	return {}


# A fork choice's chips, stacked on the middle of its line.
func _attach_line_state_chips(src: Control, tgt: Control, marks: Array) -> void:
	var points: PackedVector2Array = _edge_route(src, tgt)["points"]
	if points.is_empty():
		return
	var middle: Vector2 = (
		(points[1] + points[2]) * 0.5
		if points.size() >= 4
		else (points[0] + points[points.size() - 1]) * 0.5
	)
	var stack: VBoxContainer = VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 2)
	for mark: Dictionary in marks:
		var chip: Control = _make_state_chip(mark)
		chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		stack.add_child(chip)
	_canvas.add_child(stack)  # in the tree first, so the labels can measure their text
	_line_chip_ctrls.append(stack)  # line routes change with any move, so these go every layout
	stack.reset_size()
	stack.position = middle - stack.get_combined_minimum_size() * 0.5


# Builds an orthogonal 3-segment route between two node rects. The exit/entry faces are chosen by
# which face the centre-to-centre line crosses (aspect-ratio aware, so wide nodes still prefer a
# vertical exit); the route leaves straight out of the exit face, runs perpendicular, then turns
# straight into the entry face. arrow_dir is the unit heading at the entry (for the arrowhead).
func _edge_route(src: Control, tgt: Control) -> Dictionary:
	var ss: Vector2 = src.size
	var ts: Vector2 = tgt.size
	var sc: Vector2 = src.position + ss * 0.5
	var tc: Vector2 = tgt.position + ts * 0.5
	var delta: Vector2 = tc - sc
	var approach: float = 20.0  # how far before the entry face the route makes its final turn
	var from: Vector2
	var to: Vector2
	var arrow_dir: Vector2
	var pts: PackedVector2Array = PackedVector2Array()
	# Vertical when the centre line exits the top/bottom face rather than a side: compare slopes
	# scaled by the half-extents, i.e. |dy|/halfH vs |dx|/halfW → |dy|*W vs |dx|*H.
	if absf(delta.y) * ss.x >= absf(delta.x) * ss.y:
		if delta.y >= 0.0:  # target below → leave bottom, enter top
			from = Vector2(sc.x, src.position.y + ss.y)
			to = Vector2(tc.x, tgt.position.y)
			arrow_dir = Vector2(0, 1)
		else:  # target above → leave top, enter bottom
			from = Vector2(sc.x, src.position.y)
			to = Vector2(tc.x, tgt.position.y + ts.y)
			arrow_dir = Vector2(0, -1)
		var bend_y: float = clampf(
			to.y - arrow_dir.y * approach, minf(from.y, to.y), maxf(from.y, to.y)
		)
		pts.append(from)
		pts.append(Vector2(from.x, bend_y))
		pts.append(Vector2(to.x, bend_y))
		pts.append(to)
	else:
		if delta.x >= 0.0:  # target right → leave right, enter left
			from = Vector2(src.position.x + ss.x, sc.y)
			to = Vector2(tgt.position.x, tc.y)
			arrow_dir = Vector2(1, 0)
		else:  # target left → leave left, enter right
			from = Vector2(src.position.x, sc.y)
			to = Vector2(tgt.position.x + ts.x, tc.y)
			arrow_dir = Vector2(-1, 0)
		var bend_x: float = clampf(
			to.x - arrow_dir.x * approach, minf(from.x, to.x), maxf(from.x, to.x)
		)
		pts.append(from)
		pts.append(Vector2(bend_x, from.y))
		pts.append(Vector2(bend_x, to.y))
		pts.append(to)
	return {"points": pts, "arrow_dir": arrow_dir}


# ── Canvas comments (sticky notes) ───────────────────────────────────────────
# Author-only annotations stored on the journey (_graph_model.comments). Rendered behind the nodes,
# editable in the side panel, draggable like a node. The player map never has them (comment-less
# model); image export shows them static (map_mode → no gui_input).

const COMMENT_WIDTH: float = 220.0


# A note is rebuilt only when its signature in _layout_graph changes (its index, the note minus its pos,
# its marquee selection, and the shared inputs): anything new read here must be part of it.
func _make_comment(_idx: int, comment: Dictionary) -> Control:
	var color: Color = comment.get("color", UITheme.AMBER)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(COMMENT_WIDTH, 0)
	panel.add_theme_stylebox_override(
		"panel", _comment_stylebox(color, _selected_comments.has(_idx))
	)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE if map_mode else Control.MOUSE_FILTER_STOP
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(margin)
	var lbl: Label = Label.new()
	var text: String = str(comment.get("text", ""))
	var has_text: bool = text.strip_edges() != ""
	var pinned: bool = str(comment.get("node_id", "")) != ""  # 📌 marks a note that follows a node
	lbl.text = ("📌 " if pinned else "") + (text if has_text else tr("(empty note)"))
	lbl.add_theme_color_override("font_color", color if has_text else UITheme.DARK_TEXT)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(COMMENT_WIDTH - 20.0, 0)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(lbl)
	if not map_mode:
		panel.gui_input.connect(_on_comment_gui_input.bind(_idx))
	return panel


func _comment_stylebox(color: Color, selected: bool = false) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(color.r * 0.18, color.g * 0.18, color.b * 0.18, 0.92)
	# Marquee-selected notes get a full bright border (like a selected node) instead of the usual tab.
	if selected:
		s.border_color = UITheme.CYAN
		s.border_width_left = 2
		s.border_width_right = 2
		s.border_width_top = 2
		s.border_width_bottom = 2
		s.corner_radius_top_left = 3
		s.corner_radius_top_right = 3
		s.corner_radius_bottom_left = 3
		s.corner_radius_bottom_right = 3
		return s
	s.border_color = Color(color.r, color.g, color.b, 0.7)
	s.border_width_left = 3  # a sticky-note "tab" down the left edge
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 1
	s.corner_radius_top_left = 3
	s.corner_radius_top_right = 3
	s.corner_radius_bottom_left = 3
	s.corner_radius_bottom_right = 3
	return s


# A press on a comment arms a drag; _input tracks motion/release globally (mirrors the node drag).
func _on_comment_gui_input(event: InputEvent, idx: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if mb.ctrl_pressed or mb.shift_pressed:
				_add_note_to_selection(idx, mb.ctrl_pressed)
				get_viewport().set_input_as_handled()
				return
			# Pressing a note that's part of a marquee group keeps the group (drag moves them all); pressing
			# any other note starts a fresh single-note drag.
			if not _selected_comments.has(idx):
				_selected_comments = []
			_dragging_comment = idx
			_comment_drag_moved = false
			_comment_drag_started = false
			get_viewport().set_input_as_handled()


func _handle_comment_drag(event: InputEvent) -> void:
	var comments: Array = _graph_model.get("comments", [])
	if _dragging_comment >= comments.size():
		_dragging_comment = -1
		return
	# A group drag: the pressed note belongs to a marquee selection, so move every selected note together.
	var group: bool = _selected_comments.has(_dragging_comment)
	if event is InputEventMouseMotion:
		if not _comment_drag_started:
			_comment_drag_started = true
			nodes_drag_started.emit()  # one undo entry per drag (the builder snapshots comments too)
		var delta: Vector2 = (event as InputEventMouseMotion).relative / _zoom
		var move_idxs: Array = _selected_comments if group else [_dragging_comment]
		for mi: int in move_idxs:
			if mi < comments.size():
				var mc: Dictionary = comments[mi]
				mc["pos"] = (mc.get("pos", Vector2.ZERO) as Vector2) + delta
				if mi < _comment_ctrls.size():
					(_comment_ctrls[mi] as Control).position = mc["pos"]
		_comment_drag_moved = true
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			var idx: int = _dragging_comment
			_dragging_comment = -1
			if group and _comment_drag_moved:
				# Snap the whole group; keep it selected (no single-select, no pin-on-drop for a group).
				for gi: int in _selected_comments:
					if gi < comments.size():
						var gc: Dictionary = comments[gi]
						gc["pos"] = GraphLayout.snap(gc.get("pos", Vector2.ZERO))
				refresh()
				get_viewport().set_input_as_handled()
				return
			if _comment_drag_moved:
				var cd: Dictionary = comments[idx]
				cd["pos"] = GraphLayout.snap(cd.get("pos", Vector2.ZERO))
				# Dropped onto a node → pin to it (the note then follows that node). Dropping over empty space
				# keeps any existing pin, so a pinned note can be nudged; unpin from the note editor.
				var over: String = _node_at_canvas_point(cd.get("pos", Vector2.ZERO))
				if over != "":
					cd["node_id"] = over
			_selected_comments = []  # a single-note click/drag drops any marquee group
			_selected_ids = []  # drop node highlights; the note becomes the active selection
			refresh()
			comment_clicked.emit(idx)  # select it (click or drag) so the side panel + Delete target it
			get_viewport().set_input_as_handled()


# Moves the sticky notes that should travel with a node drag by `delta`: notes pinned to a dragged node, plus
# any grabbed by a marquee. One pass, so a note that's both pinned AND marquee-selected only moves once.
func _move_selected_comments(delta: Vector2) -> void:
	var comments: Array = _graph_model.get("comments", [])
	for ci: int in comments.size():
		var c: Dictionary = comments[ci]
		if _selected_ids.has(str(c.get("node_id", ""))) or _selected_comments.has(ci):
			c["pos"] = (c.get("pos", Vector2.ZERO) as Vector2) + delta
			if ci < _comment_ctrls.size():
				(_comment_ctrls[ci] as Control).position = c["pos"]


# Canvas-space point at the centre of the current view (for placing a new comment).
func view_center_world() -> Vector2:
	return (size * 0.5 - _canvas.position) / _zoom


# Clears the node selection WITHOUT emitting graph_selection_changed — used when a frame becomes the
# active selection (so it doesn't bounce the side panel back to the journey-info panel).
func deselect_nodes_silent() -> void:
	_selected_ids = []


# ── Group frames ─────────────────────────────────────────────────────────────
# Free-form labelled rectangles drawn behind everything. Dragging the header moves the frame AND the
# nodes inside it; the bottom-right grip resizes. Editor furniture only (the player map has no groups).

const FRAME_HEADER_H: float = 24.0
const FRAME_GRIP: float = 16.0
const FRAME_MIN: Vector2 = Vector2(140, 100)


# A frame is rebuilt only when its signature in _layout_graph changes: anything new read here must be part
# of _frame_look (the group minus its rect position) or that signature.
func _make_frame(idx: int, group: Dictionary) -> Control:
	var color: Color = group.get("color", UITheme.PURPLE_BRIGHT)
	var collapsed: bool = group.get("collapsed", false)
	var selected: bool = _selected_frames.has(idx)
	var frame: Control = Control.new()
	# Collapsed: just the header bar (the body and the nodes inside it are hidden). No custom_minimum_size
	# so a live resize is free to shrink (FRAME_MIN clamps it).
	frame.size = _frame_size(group)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE  # body passes clicks through to the nodes in front

	if not collapsed:
		var fill: Panel = Panel.new()
		fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fill.add_theme_stylebox_override("panel", _frame_stylebox(color, selected))
		frame.add_child(fill)

	var header: PanelContainer = PanelContainer.new()
	header.anchor_right = 1.0
	header.offset_bottom = FRAME_HEADER_H
	header.add_theme_stylebox_override("panel", _frame_header_stylebox(color, selected))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE if map_mode else Control.MOUSE_FILTER_STOP
	var hmargin: MarginContainer = MarginContainer.new()
	hmargin.add_theme_constant_override("margin_left", 6)
	hmargin.add_theme_constant_override("margin_right", 8)
	hmargin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hrow: HBoxContainer = HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 4)
	hrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hmargin.add_child(hrow)
	header.add_child(hmargin)
	if not map_mode:
		var tbtn: Button = Button.new()  # collapse / expand chevron (the rest of the header drags)
		tbtn.text = "▸" if collapsed else "▾"
		tbtn.focus_mode = Control.FOCUS_NONE
		tbtn.flat = true
		tbtn.add_theme_color_override("font_color", UITheme.BG)
		tbtn.add_theme_color_override("font_hover_color", UITheme.WHITE_SOFT)
		tbtn.add_theme_font_size_override("font_size", 12)
		tbtn.tooltip_text = "Collapse / expand this group"
		tbtn.pressed.connect(func() -> void: frame_toggle_collapse.emit(idx))
		hrow.add_child(tbtn)
	var hlbl: Label = Label.new()
	var ltext: String = str(group.get("label", ""))
	hlbl.text = (ltext if ltext.strip_edges() != "" else "GROUP").to_upper()
	hlbl.add_theme_color_override("font_color", UITheme.BG)
	hlbl.add_theme_font_size_override("font_size", 11)
	hlbl.clip_text = true
	hlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hlbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(hlbl)
	frame.add_child(header)

	if not map_mode:
		header.gui_input.connect(_on_frame_header_gui_input.bind(idx))
		if not collapsed:
			var grip: Panel = Panel.new()
			grip.anchor_left = 1.0
			grip.anchor_top = 1.0
			grip.anchor_right = 1.0
			grip.anchor_bottom = 1.0
			grip.offset_left = -FRAME_GRIP
			grip.offset_top = -FRAME_GRIP
			grip.mouse_filter = Control.MOUSE_FILTER_STOP
			grip.tooltip_text = "Drag to resize the frame"
			var gs: StyleBoxFlat = StyleBoxFlat.new()
			gs.bg_color = Color(color.r, color.g, color.b, 0.8)
			gs.corner_radius_top_left = 4
			grip.add_theme_stylebox_override("panel", gs)
			grip.gui_input.connect(_on_frame_resize_gui_input.bind(idx))
			frame.add_child(grip)
	return frame


# A group picked into the selection gets a bright border, as a selected note does.
func _frame_stylebox(color: Color, selected: bool = false) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(color.r, color.g, color.b, 0.05)
	s.border_color = UITheme.CYAN if selected else Color(color.r, color.g, color.b, 0.5)
	s.border_width_left = 2
	s.border_width_right = 2
	s.border_width_top = 2
	s.border_width_bottom = 2
	s.corner_radius_top_left = 6
	s.corner_radius_top_right = 6
	s.corner_radius_bottom_left = 6
	s.corner_radius_bottom_right = 6
	return s


func _frame_header_stylebox(color: Color, selected: bool = false) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(color.r, color.g, color.b, 0.85)
	s.corner_radius_top_left = 6
	s.corner_radius_top_right = 6
	if selected:
		# The header is all a collapsed group shows, so it carries the selected border too.
		s.border_color = UITheme.CYAN
		s.border_width_left = 2
		s.border_width_right = 2
		s.border_width_top = 2
		s.border_width_bottom = 2
	return s


func _on_frame_header_gui_input(event: InputEvent, idx: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if mb.ctrl_pressed or mb.shift_pressed:
				_add_frame_to_selection(idx, mb.ctrl_pressed)
				get_viewport().set_input_as_handled()
				return
			var groups: Array = _graph_model.get("groups", [])
			if idx < groups.size():
				_dragging_frame = idx
				_frame_drag_moved = false
				_frame_drag_started = false
				var g: Dictionary = groups[idx]
				# A collapsed frame drags exactly its frozen members; an expanded one takes whatever's inside.
				_frame_drag_node_ids = (
					(g.get("members", []) as Array).duplicate()
					if g.get("collapsed", false)
					else _nodes_in_frame_rect(g.get("rect", Rect2()))
				)
				# Notes inside the frame ride along too, like the nodes.
				_frame_drag_comment_indices = _comments_in_frame_rect(g.get("rect", Rect2()))
				get_viewport().set_input_as_handled()


func _on_frame_resize_gui_input(event: InputEvent, idx: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_resizing_frame = idx
			_frame_resize_started = false
			get_viewport().set_input_as_handled()


# Node ids whose centre falls inside `rect` — captured when a frame drag begins, to move with it.
func _nodes_in_frame_rect(rect: Rect2) -> Array:
	var ids: Array = []
	var half: Vector2 = Vector2(NODE_WIDTH, NODE_HEIGHT) * 0.5
	for id: String in _graph_model.get("nodes", {}):
		var pos: Vector2 = (_graph_model["nodes"][id] as Dictionary).get("pos", Vector2.ZERO)
		if rect.has_point(pos + half):
			ids.append(id)
	return ids


# Sticky-note indices sitting inside `rect` — captured when a frame drag begins so notes move with the
# group just like the nodes do.
func _comments_in_frame_rect(rect: Rect2) -> Array:
	var indices: Array = []
	var comments: Array = _graph_model.get("comments", [])
	for ci: int in comments.size():
		if rect.has_point((comments[ci] as Dictionary).get("pos", Vector2.ZERO)):
			indices.append(ci)
	return indices


# True when a note sits inside any COLLAPSED group's (full) rect — it hides with the group. The rect keeps
# its expanded size while collapsed, and a group drag moves the note with it, so containment stays correct.
func _comment_in_collapsed_group(comment: Dictionary) -> bool:
	var pos: Vector2 = comment.get("pos", Vector2.ZERO)
	for g: Dictionary in _graph_model.get("groups", []):
		if bool(g.get("collapsed", false)) and (g.get("rect", Rect2()) as Rect2).has_point(pos):
			return true
	return false


func _handle_frame_drag(event: InputEvent) -> void:
	var groups: Array = _graph_model.get("groups", [])
	if _dragging_frame >= groups.size():
		_dragging_frame = -1
		return
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if event is InputEventMouseMotion:
		if not _frame_drag_started:
			_frame_drag_started = true
			nodes_drag_started.emit()
		var delta: Vector2 = (event as InputEventMouseMotion).relative / _zoom
		var g: Dictionary = groups[_dragging_frame]
		var r: Rect2 = g.get("rect", Rect2())
		r.position += delta
		g["rect"] = r
		if _dragging_frame < _frame_ctrls.size():
			(_frame_ctrls[_dragging_frame] as Control).position = r.position
		for id: String in _frame_drag_node_ids:
			if nodes.has(id):
				var n: Dictionary = nodes[id]
				n["pos"] = (n.get("pos", Vector2.ZERO) as Vector2) + delta
				if _node_ctrls.has(id):
					(_node_ctrls[id] as Control).position = n["pos"]
		var comments: Array = _graph_model.get("comments", [])
		for ci: int in _frame_drag_comment_indices:
			if ci < comments.size():
				var c: Dictionary = comments[ci]
				c["pos"] = (c.get("pos", Vector2.ZERO) as Vector2) + delta
				if ci < _comment_ctrls.size():
					(_comment_ctrls[ci] as Control).position = c["pos"]
		_frame_drag_moved = true
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			var idx: int = _dragging_frame
			_dragging_frame = -1
			if _frame_drag_moved:
				var g: Dictionary = groups[idx]
				var r: Rect2 = g.get("rect", Rect2())
				r.position = GraphLayout.snap(r.position)
				g["rect"] = r
				for id: String in _frame_drag_node_ids:
					if nodes.has(id):
						(nodes[id] as Dictionary)["pos"] = GraphLayout.snap(
							(nodes[id] as Dictionary).get("pos", Vector2.ZERO)
						)
				var rel_comments: Array = _graph_model.get("comments", [])
				for ci: int in _frame_drag_comment_indices:
					if ci < rel_comments.size():
						(rel_comments[ci] as Dictionary)["pos"] = GraphLayout.snap(
							(rel_comments[ci] as Dictionary).get("pos", Vector2.ZERO)
						)
			_frame_drag_node_ids = []
			_frame_drag_comment_indices = []
			_selected_ids = []
			_selected_frames = []  # a plain click on a header makes this group the one being edited
			refresh()
			frame_clicked.emit(idx)
			get_viewport().set_input_as_handled()


func _handle_frame_resize(event: InputEvent) -> void:
	var groups: Array = _graph_model.get("groups", [])
	if _resizing_frame >= groups.size():
		_resizing_frame = -1
		return
	if event is InputEventMouseMotion:
		if not _frame_resize_started:
			_frame_resize_started = true
			nodes_drag_started.emit()
		var delta: Vector2 = (event as InputEventMouseMotion).relative / _zoom
		var g: Dictionary = groups[_resizing_frame]
		var r: Rect2 = g.get("rect", Rect2())
		r.size = Vector2(
			maxf(FRAME_MIN.x, r.size.x + delta.x), maxf(FRAME_MIN.y, r.size.y + delta.y)
		)
		g["rect"] = r
		if _resizing_frame < _frame_ctrls.size():
			(_frame_ctrls[_resizing_frame] as Control).size = r.size
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			var idx: int = _resizing_frame
			_resizing_frame = -1
			var g: Dictionary = groups[idx]
			var r: Rect2 = g.get("rect", Rect2())
			r.size = GraphLayout.snap(r.size)
			g["rect"] = r
			refresh()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Pan + zoom
# ---------------------------------------------------------------------------


# Continuous keyboard pan (builder only). Polled rather than event-driven so a held key scrolls
# smoothly. Stands down while a text field is focused (so typing a node name doesn't pan) and
# while a modifier is held (so Ctrl+S / Ctrl+D and friends don't also scroll).
func _process(delta: float) -> void:
	if _marquee_active:
		_scroll_with_the_marquee(delta)
	if not keyboard_pan_enabled or not is_visible_in_tree():
		return
	if _text_focused():
		return
	if (
		Input.is_key_pressed(KEY_CTRL)
		or Input.is_key_pressed(KEY_ALT)
		or Input.is_key_pressed(KEY_META)
	):
		return
	var dir: Vector2 = Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		dir.y += 1.0
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		dir.y -= 1.0
	if dir != Vector2.ZERO:
		_pan_offset += dir.normalized() * KEY_PAN_SPEED * delta
		_apply_transform()


# While a marquee is dragged, follows the cursor every frame (it may be held still at an edge, sending no
# motion) and scrolls the view when the cursor is near or past an edge, so the box can reach nodes off screen.
# A press that hasn't become a drag yet doesn't scroll: it may still be a click that clears the selection.
func _scroll_with_the_marquee(delta: float) -> void:
	_marquee_end = get_local_mouse_position()
	queue_redraw()
	if _marquee_rect().size.length() < MARQUEE_DRAG_THRESHOLD:
		return
	var push: Vector2 = Vector2(
		_edge_push(_marquee_end.x, size.x), _edge_push(_marquee_end.y, size.y)
	)
	if push != Vector2.ZERO:
		# The cursor near the left edge wants to see what's left of the view: the canvas moves right.
		_pan_offset -= push * MARQUEE_EDGE_SCROLL_SPEED * delta
		_apply_transform()


# How hard a cursor at `at` (one axis, screen px) pushes against the edges of a view `length` long: -1..-2
# toward the start edge, 1..2 toward the end one, 0 away from both.
func _edge_push(at: float, length: float) -> float:
	if at < MARQUEE_EDGE_ZONE:
		return -minf((MARQUEE_EDGE_ZONE - at) / MARQUEE_EDGE_ZONE, 2.0)
	if at > length - MARQUEE_EDGE_ZONE:
		return minf((at - (length - MARQUEE_EDGE_ZONE)) / MARQUEE_EDGE_ZONE, 2.0)
	return 0.0


# The marquee box on screen: from the canvas point it started at, wherever the view has scrolled it, to the
# cursor.
func _marquee_rect() -> Rect2:
	var start_on_screen: Vector2 = _pan_offset + _marquee_start_on_canvas * _zoom
	return Rect2(start_on_screen, Vector2.ZERO).expand(_marquee_end)


# True when a text-entry control has focus — pan/keys must yield to typing. A dialog is its own
# Window, i.e. its own viewport: a LineEdit inside it holds focus THERE, so our viewport reports no
# focus owner and typing a template name used to pan the canvas behind the dialog. Any open dialog
# stands the pan down, whatever is focused inside it — nothing typed at a dialog is meant for us.
# Likewise when the app itself isn't the focused window.
func _text_focused() -> bool:
	var f: Control = get_viewport().gui_get_focus_owner()
	if f is LineEdit or f is TextEdit:
		return true
	if not get_window().has_focus():
		return true
	return not get_viewport().get_embedded_subwindows().is_empty()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = mb.pressed
			_last_mouse = mb.position
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, _zoom + ZOOM_STEP)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, _zoom - ZOOM_STEP)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and not map_mode:
			# Right-click on empty canvas (a node consumes its own input) → context menu. Hand the
			# builder the world position so it can drop the chosen item under the cursor.
			canvas_context_menu_requested.emit((mb.position - _canvas.position) / _zoom)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			# Map mode, or the space-bar "hand tool" in the builder: left-drag pans (like the
			# middle button) instead of box-selecting.
			var want_pan: bool = map_mode or Input.is_key_pressed(KEY_SPACE)
			if mb.pressed and want_pan:
				_panning = true
				_last_mouse = mb.position
				accept_event()
			elif not mb.pressed and _marquee_active:
				# Before the pan release below: a middle-drag pan may still be held while the marquee ends.
				_finish_marquee()
				accept_event()
			elif not mb.pressed and _panning:
				_panning = false  # end a left-drag pan on release (space may already be released)
				accept_event()
			elif mb.pressed:
				# Left press on empty canvas (not a node) → start a marquee box-select. A press+release
				# with no real drag collapses to "clear selection".
				_marquee_active = true
				_marquee_additive = mb.ctrl_pressed or mb.shift_pressed
				_marquee_start_on_canvas = (mb.position - _pan_offset) / _zoom
				_marquee_end = mb.position
				accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			var delta: Vector2 = mm.position - _last_mouse
			_last_mouse = mm.position
			_pan_offset += delta
			_apply_transform()
			if _marquee_active:
				_marquee_end = mm.position  # a middle-drag pan during a marquee: the box follows
				queue_redraw()
		elif _marquee_active:
			_marquee_end = mm.position
			queue_redraw()
			accept_event()


# Draws the marquee box (screen space, over the graph).
func _draw() -> void:
	if _marquee_active:
		var rect: Rect2 = _marquee_rect()
		var accent: Color = UITheme.PURPLE_BRIGHT
		draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.12), true)
		draw_rect(rect, accent, false, 1.5)
	if _connect_drag_active:
		# Rubber-band from the handle to the cursor, in GraphView-screen space (canvas-local × zoom +
		# pan). Red over an invalid target (the source or an ancestor → would loop), else edge colour.
		var bad: bool = (
			_connect_drag_target != ""
			and (
				_connect_drag_target == _connect_drag_source
				or _connect_drag_invalid.has(_connect_drag_target)
			)
		)
		var col: Color = UITheme.EDGE
		if bad:
			col = UITheme.ERROR_SOFT
		elif _connect_drag_edge_idx == AFTERCARE_EDGE_IDX:
			col = UITheme.AFTERCARE_EDGE
		elif _connect_drag_edge_idx >= 0:
			col = UITheme.FORK_EDGE
		var from_s: Vector2 = _canvas.position + _connect_drag_from * _zoom
		var to_s: Vector2 = _canvas.position + _connect_drag_to * _zoom
		draw_line(from_s, to_s, col, 2.0)
		draw_circle(to_s, 4.0, col)
		if _connect_drag_target != "" and _node_ctrls.has(_connect_drag_target):
			var tc: Control = _node_ctrls[_connect_drag_target]
			draw_rect(
				Rect2(_canvas.position + tc.position * _zoom, tc.size * _zoom), col, false, 2.0
			)


# Finalizes a marquee: selects every node whose on-screen rect intersects the box (additive when
# Ctrl/Shift was held at start). A drag too small to count is a click on empty canvas → clear.
func _finish_marquee() -> void:
	var rect: Rect2 = _marquee_rect()  # while still active: the view may have scrolled since the press
	_marquee_active = false
	queue_redraw()
	if rect.size.length() < MARQUEE_DRAG_THRESHOLD:
		if not _marquee_additive:
			_set_selection([])
		return
	var prev_cmts: Array = _selected_comments.duplicate()  # _set_selection clears it; keep for additive
	var prev_frames: Array = _selected_frames.duplicate()
	var ids: Array = _selected_ids.duplicate() if _marquee_additive else []
	for id: String in _node_ctrls:
		var c: Control = _node_ctrls[id]
		var screen_rect: Rect2 = Rect2(_canvas.position + c.position * _zoom, c.size * _zoom)
		if rect.intersects(screen_rect) and not ids.has(id):
			ids.append(id)
	_set_selection(ids)
	# Sticky notes inside the box join the selection so they highlight, then move / delete with the nodes.
	var cmts: Array = prev_cmts if _marquee_additive else []
	for ci: int in _comment_ctrls.size():
		var cc: Control = _comment_ctrls[ci]
		var crect: Rect2 = Rect2(_canvas.position + cc.position * _zoom, cc.size * _zoom)
		if rect.intersects(crect) and not cmts.has(ci):
			cmts.append(ci)
	# A group joins when the box holds its whole frame (just the bar, while collapsed): a box only passing
	# over a big frame, to reach nodes inside it, leaves the group out.
	var frames: Array = prev_frames if _marquee_additive else []
	for fi: int in _frame_ctrls.size():
		var fc: Control = _frame_ctrls[fi]
		var frect: Rect2 = Rect2(_canvas.position + fc.position * _zoom, fc.size * _zoom)
		if rect.encloses(frect) and not frames.has(fi):
			frames.append(fi)
	if not cmts.is_empty() or not frames.is_empty():
		_selected_comments = cmts
		_selected_frames = frames
		refresh()  # re-render to draw the note and group highlights


func _zoom_at(focus: Vector2, new_zoom: float) -> void:
	new_zoom = clamp(new_zoom, ZOOM_MIN, ZOOM_MAX)
	if abs(new_zoom - _zoom) < 0.001:
		return
	# Preserve the canvas point under the cursor.
	var world_before: Vector2 = (focus - _pan_offset) / _zoom
	_zoom = new_zoom
	_pan_offset = focus - world_before * _zoom
	_apply_transform()


func _apply_transform() -> void:
	_canvas.position = _pan_offset
	_canvas.scale = Vector2(_zoom, _zoom)
	# This used to redraw the canvas every step, because the edges flickered out while panning. That was
	# the canvas being culled whole by a rect that did not cover what it draws (see GraphCanvas's cull
	# rect): a canvas item keeps its draw commands across transform changes, and nothing GraphCanvas draws
	# depends on pan or zoom (widths are canvas-local and scale with it). GraphView's own _draw (marquee,
	# connect rubber band) is screen space and redraws on its own input, as before.
	if REDRAW_CANVAS_ON_PAN:
		_canvas.queue_redraw()


# Frames the whole graph: zooms/pans so every node fits in the viewport with a
# margin. Falls back to the default view when there's nothing to frame.
# Bounding box of all laid-out node widgets in canvas-local space, as
# {min, max, size}, or {} when there are no nodes. Shared by fit_to_view and the
# image-capture path so both frame the exact same extent.
func content_bounds() -> Dictionary:
	var min_p: Vector2 = Vector2(INF, INF)
	var max_p: Vector2 = Vector2(-INF, -INF)
	var found: bool = false
	for c: Node in _canvas.get_children():
		if not (c is Control) or not c.has_meta("graph_item"):
			continue
		if c.is_queued_for_deletion():
			continue  # a replaced or removed node still on the canvas until the frame ends
		found = true
		var node: Control = c as Control
		min_p.x = min(min_p.x, node.position.x)
		min_p.y = min(min_p.y, node.position.y)
		max_p.x = max(max_p.x, node.position.x + node.size.x)
		max_p.y = max(max_p.y, node.position.y + node.size.y)
	if not found:
		return {}
	return {"min": min_p, "max": max_p, "size": max_p - min_p}


func fit_to_view() -> void:
	var b: Dictionary = content_bounds()
	if b.is_empty():
		reset_view()
		return
	var content: Vector2 = b["size"]
	if content.x <= 0.0 or content.y <= 0.0:
		reset_view()
		return

	var avail: Vector2 = size - Vector2(FIT_PADDING * 2.0, FIT_PADDING * 2.0)
	var z: float = clamp(min(avail.x / content.x, avail.y / content.y), ZOOM_MIN, ZOOM_MAX)
	_zoom = z
	# Map the content's center to the viewport center.
	var content_center: Vector2 = (b["min"] + b["max"]) * 0.5
	_pan_offset = size * 0.5 - content_center * _zoom
	_apply_transform()


# Frames the ENTIRE graph for an offscreen image capture: pins the content at
# `margin` px from the top-left at `scale`× zoom, with no interactive centering.
# Returns the pixel size the render target needs (content×scale + 2×margin), or
# Vector2.ZERO when the graph is empty. Used by the builder's "export image".
func frame_for_capture(scale: float, margin: float) -> Vector2:
	var b: Dictionary = content_bounds()
	if b.is_empty():
		return Vector2.ZERO
	_has_initial_center = true  # block any pending _center_initial_view re-pan
	_zoom = scale
	_pan_offset = Vector2(margin, margin) - (b["min"] as Vector2) * scale
	_apply_transform()
	return (b["size"] as Vector2) * scale + Vector2(margin, margin) * 2.0


# ── Journey-map marker (map mode) ────────────────────────────────────────────


# Finds the laid-out node for a stable map key. In the graph the key IS the node id,
# so resolve it directly against the node controls (ids are unique).
func _find_map_node(key: String) -> Control:
	if key == "":
		return null
	return _node_ctrls.get(key, null)


# Canvas-space centre of the node for `key`, or Vector2.INF when not found.
func node_center(key: String) -> Vector2:
	var n: Control = _find_map_node(key)
	if n == null:
		return Vector2.INF
	return n.position + n.size * 0.5


func set_marker_color(c: Color) -> void:
	_marker_color = c
	if is_instance_valid(_marker):
		_apply_marker_style()


# Snaps the marker onto the node for `key` (no animation).
func set_marker_at(key: String) -> void:
	var n: Control = _find_map_node(key)
	if n == null:
		return
	_ensure_marker()
	_marker.visible = true
	_marker.position = n.position - Vector2(MARKER_PAD, MARKER_PAD)


# Pans (no zoom change) so the node for `key` sits at the viewport centre.
func center_on(key: String) -> void:
	var ctr: Vector2 = node_center(key)
	if ctr == Vector2.INF:
		return
	_center_on_canvas_point(ctr)


# Selects the note at `index` on its own and pans to it (🔍 FIND).
func focus_note(index: int) -> void:
	if index < 0 or index >= _comment_ctrls.size():
		return
	_selected_ids = []
	_selected_frames = []
	_selected_comments = [index]
	refresh()
	graph_selection_changed.emit(_selected_ids)
	var note: Variant = _comment_ctrls[index]
	if not (note is Control and is_instance_valid(note)):
		return  # inside a collapsed group: selected, but not drawn to pan to
	_center_on_canvas_point(note.position + note.size * 0.5)


# Selects the group at `index` on its own and pans to its top, where its name is (🔍 FIND). A large group
# would put its header off screen if centred on its middle.
func focus_frame(index: int) -> void:
	if index < 0 or index >= _frame_ctrls.size():
		return
	_selected_ids = []
	_selected_comments = []
	_selected_frames = [index]
	refresh()
	graph_selection_changed.emit(_selected_ids)
	var frame: Variant = _frame_ctrls[index]
	if not (frame is Control and is_instance_valid(frame)):
		return
	var top_middle: Vector2 = frame.position + Vector2(frame.size.x * 0.5, 0.0)
	_center_on_canvas_point(
		top_middle + Vector2(0.0, minf(frame.size.y * 0.5, size.y * 0.3 / _zoom))
	)


func _center_on_canvas_point(canvas_point: Vector2) -> void:
	_has_initial_center = true
	_pan_offset = size * 0.5 - canvas_point * _zoom
	_apply_transform()


func _ensure_marker() -> void:
	if is_instance_valid(_marker):
		return
	_marker = Panel.new()
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.size = Vector2(NODE_WIDTH + MARKER_PAD * 2.0, NODE_HEIGHT + MARKER_PAD * 2.0)
	_marker.z_index = 5  # above the node panels
	_apply_marker_style()
	_canvas.add_child(_marker)


func _apply_marker_style() -> void:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(_marker_color.r, _marker_color.g, _marker_color.b, 0.10)
	s.border_color = _marker_color
	s.border_width_left = 3
	s.border_width_right = 3
	s.border_width_top = 3
	s.border_width_bottom = 3
	s.corner_radius_top_left = 12
	s.corner_radius_top_right = 12
	s.corner_radius_bottom_left = 12
	s.corner_radius_bottom_right = 12
	s.shadow_color = Color(_marker_color.r, _marker_color.g, _marker_color.b, 0.6)
	s.shadow_size = 16
	_marker.add_theme_stylebox_override("panel", s)


# Restores the default zoom + top-center framing.
# Where the author is looking and what they have selected, for restore_view_state to put back on a canvas
# built later from the same journey (the builder is rebuilt after a test play).
func view_state() -> Dictionary:
	return {"pan": _pan_offset, "zoom": _zoom, "selected": _selected_ids.duplicate()}


# Puts back a view_state. A node no longer in the graph drops out of the selection (set_selection).
func restore_view_state(state: Dictionary) -> void:
	_has_initial_center = true  # block any pending _center_initial_view re-pan
	_zoom = clampf(float(state.get("zoom", 1.0)), ZOOM_MIN, ZOOM_MAX)
	_pan_offset = state.get("pan", _pan_offset)
	_apply_transform()
	set_selection(state.get("selected", []))


func reset_view() -> void:
	_zoom = 1.0
	_pan_offset = Vector2(size.x * 0.5, VIEW_TOP_MARGIN)
	_apply_transform()
