extends Control

# Child of GraphView. Holds the auto-laid-out node widgets as children, and
# draws the edges that connect them via _draw(). Pan/zoom transform is applied
# by the parent GraphView to this control's position + scale, so node positions
# and edge coordinates share the same canvas-local space.

# Edges: list of { points: PackedVector2Array, color: Color, arrow_dir: Vector2 }
# plus optional dashed: bool and width: float (traffic heatmap thickens hot edges).
var edges: Array = []

# Region bands (Loop pairs): list of { rect: Rect2, color: Color }. Drawn first, beneath the edges and
# the node cards, as a faint tinted rounded rect so the repeated stretch reads as one enclosed region.
var bands: Array = []

# Map backdrops (a journey's location images): a STACK drawn FIRST — under bands, edges and nodes — in
# list order (first = bottom), in canvas-local space so they pan/zoom locked to the graph. Each entry is
# { texture: Texture2D, offset: Vector2, scale: float, opacity: float }.
var backdrops: Array = []


func _init() -> void:
	# Connected here rather than in _ready so the children GraphView adds before this enters the tree are
	# seen too: they enter it with us, and child_entered_tree fires for each.
	child_entered_tree.connect(_on_child_entered_tree)
	child_exiting_tree.connect(_on_child_exiting_tree)
	resized.connect(_on_own_size_changed)


func _ready() -> void:
	_mark_cull_rect_stale()


func set_edges(e: Array) -> void:
	edges = e
	_mark_cull_rect_stale()
	queue_redraw()


func set_bands(b: Array) -> void:
	bands = b
	_mark_cull_rect_stale()
	queue_redraw()


# Sets the full backdrop stack (empty clears). Offsets/scales are canvas-local — the same space as node
# positions — so alignment holds at any pan/zoom.
func set_backdrops(list: Array) -> void:
	backdrops = list
	_mark_cull_rect_stale()
	queue_redraw()


# ── Cull rect ────────────────────────────────────────────────────────────────
#
# Godot culls a CanvasItem by its own rect, and this one deliberately draws outside it: node positions
# run NEGATIVE (the tree layout centres on x = 0) and a hand-placed node can sit thousands of pixels
# past the far edge. Once the drawn area no longer overlapped the rect the WHOLE item was culled, so
# every edge vanished at once at particular pan/zoom combinations while the node cards stayed — they
# are separate items with rects of their own. A custom cull rect covering what we actually draw fixes
# it for good.
#
# It used to be recomputed on every draw, and GraphView redrew on every pan/zoom step, so panning walked
# every child and every edge point each frame. Now it is kept between draws and only follows what it
# covers:
#   - edges, bands or backdrops replaced (set_*): marked stale, rebuilt from scratch once this frame;
#   - a child added, or a child moved or resized (live node / comment / frame drags, frame resizes, a
#     layout re-placing kept controls, a panel sizing itself after it enters): the rect GROWS to cover
#     that child, at once and without a walk. It never shrinks between rebuilds — too big only costs
#     culling efficiency, too small is the every-edge-vanishes bug — and the next layout's set_edges
#     rebuilds it tight;
#   - this control resized (GraphView grows it to fit the content): grows the same way.
# A pan or zoom changes none of that — it is our own transform, which the rect is not expressed in.

# Slack added around the drawn extent, so an edge sticking a little past what was measured (a drag that
# carries a node out while its edges still run to the old place) is never on the wrong side of it.
const CULL_MARGIN: float = 512.0
# Each child's item_rect_changed connection, kept on the child so the same Callable disconnects it.
const CULL_WATCH_META: StringName = &"cull_rect_watch"

var _content_rect: Rect2 = Rect2()  # what we draw and hold, before CULL_MARGIN
var _cull_rect_stale: bool = false  # set_* replaced what is drawn: walk everything again
var _cull_rect_push_queued: bool = false  # a deferred _flush_cull_rect is on its way

# PERF_PROBE (GraphView switches it on for the editor only): canvas redraws counted and timed, one
# summary line a second while they are happening, so pan / zoom cost shows without a line per frame.
var _perf_probe: bool = false
var _perf_draws: int = 0
var _perf_draw_usec: int = 0
var _perf_worst_usec: int = 0
var _perf_rect_rebuilds: int = 0
var _perf_window_open: bool = false


func set_perf_probe(enabled: bool) -> void:
	_perf_probe = enabled


func _mark_cull_rect_stale() -> void:
	_cull_rect_stale = true
	_queue_cull_rect_flush()


func _queue_cull_rect_flush() -> void:
	if _cull_rect_push_queued:
		return
	_cull_rect_push_queued = true
	_flush_cull_rect.call_deferred()


# Grows the content rect to cover `rect` (canvas-local). Nothing to do when a full rebuild is already on
# its way (it will see the child itself) or the rect already covers it — the common case for a layout
# putting kept controls back where they were.
func _grow_cull_rect(rect: Rect2) -> void:
	if _cull_rect_stale or _content_rect.encloses(rect):
		return
	_content_rect = _content_rect.merge(rect)
	_queue_cull_rect_flush()


# The deferred push queued by _queue_cull_rect_flush, which lands before the frame is drawn. Nothing when
# _draw has already pushed.
func _flush_cull_rect() -> void:
	if not _cull_rect_push_queued:
		return  # _draw already pushed what this was queued for
	_push_cull_rect()


# Rebuilds the rect if it is stale and hands it to the renderer. _draw calls it on EVERY redraw, not only
# when something changed: Control resets its own cull rect to its size each time it draws (just before
# our _draw runs), so a redraw that didn't push ours left the canvas culled by its plain size, and every
# edge vanished at some pans and zooms after any hover or selection redraw.
func _push_cull_rect() -> void:
	_cull_rect_push_queued = false
	if _cull_rect_stale:
		_rebuild_content_rect()
	RenderingServer.canvas_item_set_custom_rect(
		get_canvas_item(), true, _content_rect.grow(CULL_MARGIN)
	)


func _rebuild_content_rect() -> void:
	_cull_rect_stale = false
	if _perf_probe:
		_perf_rect_rebuilds += 1
		_open_perf_window()
	var r: Rect2 = Rect2(Vector2.ZERO, size)
	for c: Node in get_children():
		if c is Control and not c.is_queued_for_deletion():  # a freed control is gone before it draws
			r = r.merge(Rect2((c as Control).position, (c as Control).size))
	for e: Dictionary in edges:
		for pt: Vector2 in e.get("points", PackedVector2Array()) as PackedVector2Array:
			r = r.expand(pt)
	for b: Dictionary in bands:
		r = r.merge(b.get("rect", Rect2()) as Rect2)
	for bd: Dictionary in backdrops:
		var tex: Texture2D = bd.get("texture")
		if tex == null:
			continue
		# A rotated backdrop sweeps beyond its own box; its diagonal is the safe bound either way.
		var drawn: Vector2 = tex.get_size() * maxf(0.01, float(bd.get("scale", 1.0)))
		var reach: float = drawn.length() * 0.5
		var centre: Vector2 = (bd.get("offset", Vector2.ZERO) as Vector2) + drawn * 0.5
		r = r.merge(Rect2(centre - Vector2(reach, reach), Vector2(reach, reach) * 2.0))
	_content_rect = r


func _on_child_entered_tree(child: Node) -> void:
	if not (child is Control):
		return
	var ctrl: Control = child
	if not ctrl.has_meta(CULL_WATCH_META):
		var watch: Callable = _on_child_rect_changed.bind(ctrl)
		ctrl.set_meta(CULL_WATCH_META, watch)
		ctrl.item_rect_changed.connect(watch)
	_grow_cull_rect(Rect2(ctrl.position, ctrl.size))


# A leaving child stops being watched. The rect is left as it is (too big is safe); the layout that
# removed the child rebuilds it anyway.
func _on_child_exiting_tree(child: Node) -> void:
	if not child.has_meta(CULL_WATCH_META):
		return
	var watch: Callable = child.get_meta(CULL_WATCH_META)
	var ctrl: Control = child as Control
	if ctrl != null and ctrl.item_rect_changed.is_connected(watch):
		ctrl.item_rect_changed.disconnect(watch)
	child.remove_meta(CULL_WATCH_META)


func _on_child_rect_changed(ctrl: Control) -> void:
	_grow_cull_rect(Rect2(ctrl.position, ctrl.size))


func _on_own_size_changed() -> void:
	_grow_cull_rect(Rect2(Vector2.ZERO, size))


# ── Drawing ──────────────────────────────────────────────────────────────────


func _draw() -> void:
	var draw_start: int = Time.get_ticks_usec() if _perf_probe else 0
	_push_cull_rect()  # always: Control has just reset the cull rect to its own size
	_draw_contents()
	if _perf_probe:
		var spent: int = Time.get_ticks_usec() - draw_start
		_perf_draws += 1
		_perf_draw_usec += spent
		_perf_worst_usec = maxi(_perf_worst_usec, spent)
		_open_perf_window()


func _draw_contents() -> void:
	for bd in backdrops:
		var tex: Texture2D = bd.get("texture")
		var op: float = clampf(float(bd.get("opacity", 0.6)), 0.0, 1.0)
		if tex == null or op <= 0.0:
			continue
		var scl: float = maxf(0.01, float(bd.get("scale", 1.0)))
		var rot: float = deg_to_rad(float(bd.get("rotation", 0.0)))
		var tex_size: Vector2 = tex.get_size()
		var offset: Vector2 = bd.get("offset", Vector2.ZERO)
		if is_zero_approx(rot):
			draw_texture_rect(tex, Rect2(offset, tex_size * scl), false, Color(1, 1, 1, op))
		else:
			# Rotate around the placed image's centre: translate there, rotate + scale, draw centred.
			var center: Vector2 = offset + tex_size * scl * 0.5
			draw_set_transform(center, rot, Vector2(scl, scl))
			draw_texture_rect(tex, Rect2(-tex_size * 0.5, tex_size), false, Color(1, 1, 1, op))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # reset for bands/edges below
	for b in bands:
		var rect: Rect2 = b["rect"]
		var bc: Color = b["color"]
		draw_rect(rect, Color(bc.r, bc.g, bc.b, 0.07), true)
		_draw_band_border(rect, Color(bc.r, bc.g, bc.b, 0.4))
	for e in edges:
		var points: PackedVector2Array = e["points"]
		var color: Color = e["color"]
		var dashed: bool = e.get("dashed", false)
		var width: float = float(e.get("width", 2.0))
		# The route is pre-computed by GraphView (orthogonal, entering the target on whichever face
		# points back toward the source). Draw each segment, then an arrowhead along the entry heading.
		for i in range(points.size() - 1):
			_edge_seg(points[i], points[i + 1], color, dashed, width)
		if points.size() > 0:
			_draw_arrowhead(points[points.size() - 1], e.get("arrow_dir", Vector2(0, 1)), color)


# A dashed rectangle outline for a region band — four dashed sides in the band colour.
func _draw_band_border(rect: Rect2, color: Color) -> void:
	var tl: Vector2 = rect.position
	var tr: Vector2 = rect.position + Vector2(rect.size.x, 0)
	var br: Vector2 = rect.position + rect.size
	var bl: Vector2 = rect.position + Vector2(0, rect.size.y)
	draw_dashed_line(tl, tr, color, 1.5, 6.0)
	draw_dashed_line(tr, br, color, 1.5, 6.0)
	draw_dashed_line(br, bl, color, 1.5, 6.0)
	draw_dashed_line(bl, tl, color, 1.5, 6.0)


# A small arrowhead at `tip` pointing along `dir` (the unit heading into the node). The two barbs
# splay back from the tip, so it reads correctly whether the edge enters from the top, bottom, or a side.
func _draw_arrowhead(tip: Vector2, dir: Vector2, color: Color) -> void:
	var a: float = 6.0
	var back: Vector2 = -dir * a
	var perp: Vector2 = Vector2(-dir.y, dir.x) * a
	draw_line(tip, tip + back + perp, color, 2.0, true)
	draw_line(tip, tip + back - perp, color, 2.0, true)


# One edge segment, solid for normal flow or dashed for a redirect (a non-default jump).
func _edge_seg(a: Vector2, b: Vector2, color: Color, dashed: bool, width: float = 2.0) -> void:
	if dashed:
		draw_dashed_line(a, b, color, width, 6.0)
	else:
		draw_line(a, b, color, width, true)


# ── PERF_PROBE ───────────────────────────────────────────────────────────────


# Starts a one-second window on the first draw or rect rebuild after a quiet spell; the summary prints
# when it closes. Nothing is scheduled while the canvas is idle.
func _open_perf_window() -> void:
	if _perf_window_open or not is_inside_tree():
		return
	_perf_window_open = true
	get_tree().create_timer(1.0).timeout.connect(_print_draw_perf)


func _print_draw_perf() -> void:
	_perf_window_open = false
	if _perf_probe:
		print(
			(
				"[builder-perf] canvas draw: %d draws, %.1f ms total, %.1f ms worst · cull rect rebuilt %d×"
				% [
					_perf_draws,
					_perf_draw_usec / 1000.0,
					_perf_worst_usec / 1000.0,
					_perf_rect_rebuilds,
				]
			)
		)
	_perf_draws = 0
	_perf_draw_usec = 0
	_perf_worst_usec = 0
	_perf_rect_rebuilds = 0
