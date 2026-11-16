class_name MiniGameDraw
extends RefCounted

# The shapes a mini-game is drawn from, each drawn in the game's material (MiniGameStyle.material). A game says what
# a shape is (a well, a slab, a disc) and never how it looks, so one material here reaches every game.
# MINIGAMES_DESIGN.md → "Game style".
#
# Flat is how every game was drawn before styles: each shape under it is the single call it replaced.
#
#   well       a track or trough set into the panel; well_edge outlines it once its contents are drawn
#   slab       a solid filled piece: a meter's fill, a block
#   disc       a round filled piece: a lamp, a token
#   ring_segment  an arc of a thick ring: a slice of a wheel

# Rough: specks scattered on a grid fixed to the canvas, so they stay put while a shape grows or moves over them.
const FLECK_CELL: float = 12.0
const FLECK_SIZE: float = 2.0
const FLECK_LIGHTEN: float = 0.22
const FLECK_DARKEN: float = 0.35
# Two primes that spread a cell's column and row into an even scatter.
const FLECK_COLUMN_PRIME: int = 73856093
const FLECK_ROW_PRIME: int = 19349663

# Bevelled: light from the top left.
const BEVEL_WIDTH: float = 2.0
const BEVEL_LIGHTEN: float = 0.35
const BEVEL_DARKEN: float = 0.4

# Glowing: an outline with wider, fainter ones around it, over a faint fill.
const GLOW_FILL_ALPHA: float = 0.22
const GLOW_LINE_WIDTH: float = 2.0
const GLOW_HALO_WIDTHS: Array[float] = [5.0, 9.0]
const GLOW_HALO_ALPHAS: Array[float] = [0.28, 0.12]

# Drawn: an ink line, with a second pass slightly off it like a pen gone over twice.
const INK_WIDTH: float = 1.5
const INK_SECOND_PASS_OFFSET: Vector2 = Vector2(1.0, 1.0)
const INK_SECOND_PASS_ALPHA: float = 0.35

# Glossy: a band of light across the upper part.
const GLOSS_SHARE: float = 0.42
const GLOSS_ALPHA: float = 0.22
const GLOSS_SPOT_OFFSET: float = 0.35
const GLOSS_SPOT_SIZE: float = 0.32

const WELL_EDGE_WIDTH: float = 1.0
const ROUGH_EDGE_WIDTH: float = 2.0
const DISC_POINTS: int = 32
# A ring segment is drawn with a point about this often round it, in radians.
const RING_STEP: float = 0.06
const RING_FEWEST_POINTS: int = 4
const RING_GLOSS_OFFSET: float = 0.22  # how far towards the outer edge the band of light sits, as a share of the width
const RING_GLOSS_WIDTH: float = 0.3

# ── Wells ────────────────────────────────────────────────────────────────────


# The ground of a track set into the panel. Draw its contents next, then well_edge.
static func well(canvas: CanvasItem, rect: Rect2, style: MiniGameStyle) -> void:
	canvas.draw_rect(rect, style.surface_deep)
	match style.material:
		MiniGameStyle.MATERIAL_ROUGH:
			_draw_flecks(canvas, fleck_points(rect), style.surface_deep)
		MiniGameStyle.MATERIAL_BEVELLED:
			# Sunk: the shadow falls inside the top and left.
			_draw_bevel(canvas, rect, style.surface_deep, false)
		MiniGameStyle.MATERIAL_GLOSSY:
			canvas.draw_rect(_gloss_band(rect), Color(Color.WHITE, GLOSS_ALPHA * 0.5))


# The outline of a well, over whatever it holds.
static func well_edge(canvas: CanvasItem, rect: Rect2, style: MiniGameStyle) -> void:
	match style.material:
		MiniGameStyle.MATERIAL_ROUGH:
			canvas.draw_rect(rect, style.edge, false, ROUGH_EDGE_WIDTH)
		MiniGameStyle.MATERIAL_GLOWING:
			_draw_rect_glow(canvas, rect, style.edge_light)
		MiniGameStyle.MATERIAL_DRAWN:
			_draw_rect_ink(canvas, rect, style.edge)
		_:
			canvas.draw_rect(rect, style.edge_light, false, WELL_EDGE_WIDTH)


# ── Slabs ────────────────────────────────────────────────────────────────────

# ── Pictures ─────────────────────────────────────────────────────────────────


# The largest part of a picture of `picture_size`, taken from its middle, that has the shape of `shape`. Drawing
# that part fills the shape without stretching the picture.
static func centre_crop(picture_size: Vector2, shape: Vector2) -> Rect2:
	if picture_size.x <= 0.0 or picture_size.y <= 0.0 or shape.x <= 0.0 or shape.y <= 0.0:
		return Rect2(Vector2.ZERO, picture_size)
	var kept: Vector2 = picture_size
	if picture_size.aspect() > shape.aspect():
		kept.x = picture_size.y * shape.aspect()
	else:
		kept.y = picture_size.x / shape.aspect()
	return Rect2((picture_size - kept) / 2.0, kept)


# A solid piece in `colour`.
static func slab(canvas: CanvasItem, rect: Rect2, colour: Color, style: MiniGameStyle) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	match style.material:
		MiniGameStyle.MATERIAL_ROUGH:
			canvas.draw_rect(rect, colour)
			_draw_flecks(canvas, fleck_points(rect), colour)
		MiniGameStyle.MATERIAL_BEVELLED:
			canvas.draw_rect(rect, colour)
			_draw_bevel(canvas, rect, colour, true)
		MiniGameStyle.MATERIAL_GLOWING:
			canvas.draw_rect(rect, Color(colour, colour.a * GLOW_FILL_ALPHA))
			_draw_rect_glow(canvas, rect, colour)
		MiniGameStyle.MATERIAL_DRAWN:
			canvas.draw_rect(rect, colour)
			# The ink and the gloss fade with the piece they are on.
			_draw_rect_ink(canvas, rect, Color(style.edge, style.edge.a * colour.a))
		MiniGameStyle.MATERIAL_GLOSSY:
			canvas.draw_rect(rect, colour)
			canvas.draw_rect(_gloss_band(rect), Color(Color.WHITE, GLOSS_ALPHA * colour.a))
		_:
			canvas.draw_rect(rect, colour)


# ── Discs ────────────────────────────────────────────────────────────────────


# A round piece in `colour`.
static func disc(
	canvas: CanvasItem, centre: Vector2, radius: float, colour: Color, style: MiniGameStyle
) -> void:
	if radius <= 0.0:
		return
	match style.material:
		MiniGameStyle.MATERIAL_ROUGH:
			canvas.draw_circle(centre, radius, colour)
			var box: Rect2 = Rect2(centre - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
			_draw_flecks(canvas, points_within(fleck_points(box), centre, radius), colour)
		MiniGameStyle.MATERIAL_BEVELLED:
			canvas.draw_circle(centre, radius, colour)
			var rim: float = radius - BEVEL_WIDTH / 2.0
			var light: Color = Color(colour.lightened(BEVEL_LIGHTEN), colour.a)
			var dark: Color = Color(colour.darkened(BEVEL_DARKEN), colour.a)
			# Angles run clockwise from the right, so the upper-left half is from 3/4 pi round to 7/4 pi.
			canvas.draw_arc(
				centre, rim, PI * 0.75, PI * 1.75, DISC_POINTS, light, BEVEL_WIDTH, true
			)
			canvas.draw_arc(
				centre, rim, -PI * 0.25, PI * 0.75, DISC_POINTS, dark, BEVEL_WIDTH, true
			)
		MiniGameStyle.MATERIAL_GLOWING:
			canvas.draw_circle(centre, radius, Color(colour, colour.a * GLOW_FILL_ALPHA))
			for halo: int in GLOW_HALO_WIDTHS.size():
				var faint: Color = Color(colour, colour.a * GLOW_HALO_ALPHAS[halo])
				canvas.draw_arc(
					centre, radius, 0.0, TAU, DISC_POINTS, faint, GLOW_HALO_WIDTHS[halo], true
				)
			canvas.draw_arc(centre, radius, 0.0, TAU, DISC_POINTS, colour, GLOW_LINE_WIDTH, true)
		MiniGameStyle.MATERIAL_DRAWN:
			canvas.draw_circle(centre, radius, colour)
			var second_pass: Color = Color(style.edge, INK_SECOND_PASS_ALPHA)
			canvas.draw_arc(
				centre + INK_SECOND_PASS_OFFSET,
				radius,
				0.0,
				TAU,
				DISC_POINTS,
				second_pass,
				INK_WIDTH,
				true
			)
			canvas.draw_arc(centre, radius, 0.0, TAU, DISC_POINTS, style.edge, INK_WIDTH, true)
		MiniGameStyle.MATERIAL_GLOSSY:
			canvas.draw_circle(centre, radius, colour)
			var spot_at: Vector2 = centre - Vector2(radius, radius) * GLOSS_SPOT_OFFSET
			canvas.draw_circle(spot_at, radius * GLOSS_SPOT_SIZE, Color(Color.WHITE, GLOSS_ALPHA))
		_:
			canvas.draw_circle(centre, radius, colour)


# ── Ring segments ────────────────────────────────────────────────────────────


# An arc of a ring in `colour`: `width` thick, centred on `radius`, from the angle `from` round to `to`.
static func ring_segment(
	canvas: CanvasItem,
	centre: Vector2,
	radius: float,
	width: float,
	from: float,
	to: float,
	colour: Color,
	style: MiniGameStyle
) -> void:
	if to <= from or width <= 0.0 or radius <= 0.0:
		return
	var points: int = maxi(RING_FEWEST_POINTS, ceili((to - from) / RING_STEP))
	var outer: float = radius + width / 2.0
	var inner: float = radius - width / 2.0
	match style.material:
		MiniGameStyle.MATERIAL_ROUGH:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var stone_edge: Color = Color(style.edge, style.edge.a * colour.a)
			canvas.draw_arc(centre, outer, from, to, points, stone_edge, ROUGH_EDGE_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, stone_edge, ROUGH_EDGE_WIDTH, true)
		MiniGameStyle.MATERIAL_BEVELLED:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var light: Color = Color(colour.lightened(BEVEL_LIGHTEN), colour.a)
			var dark: Color = Color(colour.darkened(BEVEL_DARKEN), colour.a)
			var lip: float = BEVEL_WIDTH / 2.0
			canvas.draw_arc(centre, outer - lip, from, to, points, light, BEVEL_WIDTH, true)
			canvas.draw_arc(centre, inner + lip, from, to, points, dark, BEVEL_WIDTH, true)
		MiniGameStyle.MATERIAL_GLOWING:
			var faint: Color = Color(colour, colour.a * GLOW_FILL_ALPHA)
			canvas.draw_arc(centre, radius, from, to, points, faint, width, true)
			canvas.draw_arc(centre, outer, from, to, points, colour, GLOW_LINE_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, colour, GLOW_LINE_WIDTH, true)
		MiniGameStyle.MATERIAL_DRAWN:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var ink: Color = Color(style.edge, style.edge.a * colour.a)
			canvas.draw_arc(centre, outer, from, to, points, ink, INK_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, ink, INK_WIDTH, true)
		MiniGameStyle.MATERIAL_GLOSSY:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var shine: Color = Color(Color.WHITE, GLOSS_ALPHA * colour.a)
			var shine_at: float = radius + width * RING_GLOSS_OFFSET
			canvas.draw_arc(
				centre, shine_at, from, to, points, shine, width * RING_GLOSS_WIDTH, true
			)
		_:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)


# ── What the materials are made of ───────────────────────────────────────────


# Where rough's specks fall inside `rect`. Each cell of a grid fixed to the canvas holds one speck at a place worked
# out from the cell alone, so the same specks show however the rect is sized or wherever it has moved to.
static func fleck_points(rect: Rect2) -> PackedVector2Array:
	var points: PackedVector2Array = PackedVector2Array()
	var first: Vector2i = Vector2i((rect.position / FLECK_CELL).floor())
	var last: Vector2i = Vector2i((rect.end / FLECK_CELL).floor())
	var room: Rect2 = rect.grow(-FLECK_SIZE)
	for column: int in range(first.x, last.x + 1):
		for row: int in range(first.y, last.y + 1):
			var scatter: int = absi((column * FLECK_COLUMN_PRIME) ^ (row * FLECK_ROW_PRIME))
			var within_cell: Vector2 = (
				Vector2(scatter % 97, (scatter >> 7) % 89) / Vector2(97.0, 89.0)
			)
			var at: Vector2 = (Vector2(column, row) + within_cell) * FLECK_CELL
			if room.has_point(at):
				points.append(at)
	return points


# The `points` no further than `radius` from `centre`, less a speck's own size.
static func points_within(
	points: PackedVector2Array, centre: Vector2, radius: float
) -> PackedVector2Array:
	var kept: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in points:
		if point.distance_to(centre) <= radius - FLECK_SIZE:
			kept.append(point)
	return kept


# The band of light glossy lays across the upper part of `rect`.
static func _gloss_band(rect: Rect2) -> Rect2:
	return Rect2(rect.position, Vector2(rect.size.x, rect.size.y * GLOSS_SHARE))


# Specks alternately lighter and darker than `ground`.
static func _draw_flecks(canvas: CanvasItem, points: PackedVector2Array, ground: Color) -> void:
	var light: Color = Color(ground.lightened(FLECK_LIGHTEN), ground.a)
	var dark: Color = Color(ground.darkened(FLECK_DARKEN), ground.a)
	var speck: Vector2 = Vector2(FLECK_SIZE, FLECK_SIZE)
	for index: int in points.size():
		canvas.draw_rect(Rect2(points[index], speck), light if index % 2 == 0 else dark)


# Lit edges inside `rect`. Raised: light along the top and left. Sunk: the other way round.
static func _draw_bevel(canvas: CanvasItem, rect: Rect2, ground: Color, raised: bool) -> void:
	var light: Color = Color(ground.lightened(BEVEL_LIGHTEN), ground.a)
	var dark: Color = Color(ground.darkened(BEVEL_DARKEN), ground.a)
	var top_left: Color = light if raised else dark
	var bottom_right: Color = dark if raised else light
	var width: float = minf(BEVEL_WIDTH, minf(rect.size.x, rect.size.y) / 2.0)
	canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, width)), top_left)
	canvas.draw_rect(Rect2(rect.position, Vector2(width, rect.size.y)), top_left)
	canvas.draw_rect(
		Rect2(Vector2(rect.position.x, rect.end.y - width), Vector2(rect.size.x, width)),
		bottom_right
	)
	canvas.draw_rect(
		Rect2(Vector2(rect.end.x - width, rect.position.y), Vector2(width, rect.size.y)),
		bottom_right
	)


static func _draw_rect_glow(canvas: CanvasItem, rect: Rect2, colour: Color) -> void:
	for halo: int in GLOW_HALO_WIDTHS.size():
		var faint: Color = Color(colour, colour.a * GLOW_HALO_ALPHAS[halo])
		canvas.draw_rect(rect, faint, false, GLOW_HALO_WIDTHS[halo])
	canvas.draw_rect(rect, colour, false, GLOW_LINE_WIDTH)


static func _draw_rect_ink(canvas: CanvasItem, rect: Rect2, ink: Color) -> void:
	var second_pass: Rect2 = Rect2(rect.position + INK_SECOND_PASS_OFFSET, rect.size)
	canvas.draw_rect(second_pass, Color(ink, INK_SECOND_PASS_ALPHA), false, INK_WIDTH)
	canvas.draw_rect(rect, ink, false, INK_WIDTH)
