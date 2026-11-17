class_name MiniGameDraw
extends RefCounted

# The shapes a mini-game is drawn from, each drawn in the game's material (JourneyStyle.material). A game says what
# a shape is (a well, a slab, a disc) and never how it looks, so one material here reaches every game.
# MINIGAMES_DESIGN.md → "Game style".
#
# Flat is how every game was drawn before styles: each shape under it is the single call it replaced.
#
#   well       a track or trough set into the panel; well_edge outlines it once its contents are drawn
#   slab       a solid filled piece: a meter's fill, a block
#   disc       a round filled piece: a lamp, a token
#   ring_segment  an arc of a thick ring: a slice of a wheel
#
# The materials: flat, rough, bevelled, glowing, drawn, glossy, brushed, hatched, halftone, outline, banded and
# frosted. Whatever a material lays over a shape (specks, dots, lines, bands) sits on a grid fixed to the canvas
# wherever it can, so it stays put while a meter's fill grows over it.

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

# Brushed: fine lines across, alternately a little lighter and darker, like metal drawn under a wire brush.
const BRUSH_GAP: float = 3.0
const BRUSH_ALPHA: float = 0.13

# Hatched: pen strokes slanting across, with an ink outline.
const HATCH_GAP: float = 6.0
const HATCH_ALPHA: float = 0.45
# On a ring the strokes run from its inner edge to its outer one, this far apart round it, in radians.
const HATCH_ANGLE: float = 0.1

# Halftone: printed dots in rows, every other row set half a step along, fixed to the canvas like rough's specks.
const HALFTONE_CELL: float = 8.0
const HALFTONE_DOT: float = 2.0
const HALFTONE_DARKEN: float = 0.4

# Outline: hollow, with a crisp edge and only a breath of colour inside.
const OUTLINE_WIDTH: float = 2.0
const OUTLINE_FILL_ALPHA: float = 0.1

# Banded: every other band a shade darker. Upright bands on a slab, rings on a disc, slices round a ring.
const BAND_WIDTH: float = 10.0
const BAND_ALPHA: float = 0.18
const BAND_ANGLE: float = 0.16

# Frosted: see-through colour under a pale haze, with a light edge.
const FROST_FILL_ALPHA: float = 0.72
const FROST_HAZE_ALPHA: float = 0.12
const FROST_EDGE_ALPHA: float = 0.4
const FROST_EDGE_WIDTH: float = 1.0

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
static func well(canvas: CanvasItem, rect: Rect2, style: JourneyStyle) -> void:
	canvas.draw_rect(rect, style.surface_deep)
	match style.material:
		JourneyStyle.MATERIAL_ROUGH:
			_draw_flecks(canvas, fleck_points(rect), style.surface_deep)
		JourneyStyle.MATERIAL_BEVELLED:
			# Sunk: the shadow falls inside the top and left.
			_draw_bevel(canvas, rect, style.surface_deep, false)
		JourneyStyle.MATERIAL_GLOSSY:
			canvas.draw_rect(_gloss_band(rect), Color(Color.WHITE, GLOSS_ALPHA * 0.5))
		JourneyStyle.MATERIAL_BRUSHED:
			_draw_brushing(canvas, rect, 1.0)
		JourneyStyle.MATERIAL_HALFTONE:
			_draw_halftone(canvas, halftone_points(rect), style.surface_deep)
		JourneyStyle.MATERIAL_BANDED:
			_draw_bands(canvas, rect, 1.0)
		JourneyStyle.MATERIAL_FROSTED:
			canvas.draw_rect(rect, Color(Color.WHITE, FROST_HAZE_ALPHA * 0.5))


# The outline of a well, over whatever it holds.
static func well_edge(canvas: CanvasItem, rect: Rect2, style: JourneyStyle) -> void:
	match style.material:
		JourneyStyle.MATERIAL_ROUGH:
			canvas.draw_rect(rect, style.edge, false, ROUGH_EDGE_WIDTH)
		JourneyStyle.MATERIAL_GLOWING:
			_draw_rect_glow(canvas, rect, style.edge_light)
		JourneyStyle.MATERIAL_DRAWN:
			_draw_rect_ink(canvas, rect, style.edge)
		JourneyStyle.MATERIAL_HATCHED:
			canvas.draw_rect(rect, style.edge, false, INK_WIDTH)
		JourneyStyle.MATERIAL_OUTLINE:
			canvas.draw_rect(rect, style.edge_light, false, OUTLINE_WIDTH)
		JourneyStyle.MATERIAL_FROSTED:
			canvas.draw_rect(
				rect, Color(style.edge_light, FROST_EDGE_ALPHA), false, FROST_EDGE_WIDTH
			)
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
static func slab(canvas: CanvasItem, rect: Rect2, colour: Color, style: JourneyStyle) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	match style.material:
		JourneyStyle.MATERIAL_ROUGH:
			canvas.draw_rect(rect, colour)
			_draw_flecks(canvas, fleck_points(rect), colour)
		JourneyStyle.MATERIAL_BEVELLED:
			canvas.draw_rect(rect, colour)
			_draw_bevel(canvas, rect, colour, true)
		JourneyStyle.MATERIAL_GLOWING:
			canvas.draw_rect(rect, Color(colour, colour.a * GLOW_FILL_ALPHA))
			_draw_rect_glow(canvas, rect, colour)
		JourneyStyle.MATERIAL_DRAWN:
			canvas.draw_rect(rect, colour)
			# The ink and the gloss fade with the piece they are on.
			_draw_rect_ink(canvas, rect, Color(style.edge, style.edge.a * colour.a))
		JourneyStyle.MATERIAL_GLOSSY:
			canvas.draw_rect(rect, colour)
			canvas.draw_rect(_gloss_band(rect), Color(Color.WHITE, GLOSS_ALPHA * colour.a))
		JourneyStyle.MATERIAL_BRUSHED:
			canvas.draw_rect(rect, colour)
			_draw_brushing(canvas, rect, colour.a)
		JourneyStyle.MATERIAL_HATCHED:
			canvas.draw_rect(rect, colour)
			var ink: Color = Color(style.edge, style.edge.a * colour.a)
			var stroke: Color = Color(ink, ink.a * HATCH_ALPHA)
			for hatch: PackedVector2Array in rect_hatches(rect, HATCH_GAP):
				canvas.draw_line(hatch[0], hatch[1], stroke, INK_WIDTH)
			canvas.draw_rect(rect, ink, false, INK_WIDTH)
		JourneyStyle.MATERIAL_HALFTONE:
			canvas.draw_rect(rect, colour)
			_draw_halftone(canvas, halftone_points(rect), colour)
		JourneyStyle.MATERIAL_OUTLINE:
			canvas.draw_rect(rect, Color(colour, colour.a * OUTLINE_FILL_ALPHA))
			canvas.draw_rect(rect, colour, false, OUTLINE_WIDTH)
		JourneyStyle.MATERIAL_BANDED:
			canvas.draw_rect(rect, colour)
			_draw_bands(canvas, rect, colour.a)
		JourneyStyle.MATERIAL_FROSTED:
			canvas.draw_rect(rect, Color(colour, colour.a * FROST_FILL_ALPHA))
			canvas.draw_rect(rect, Color(Color.WHITE, FROST_HAZE_ALPHA * colour.a))
			canvas.draw_rect(
				rect, Color(Color.WHITE, FROST_EDGE_ALPHA * colour.a), false, FROST_EDGE_WIDTH
			)
		_:
			canvas.draw_rect(rect, colour)


# ── Discs ────────────────────────────────────────────────────────────────────


# A round piece in `colour`.
static func disc(
	canvas: CanvasItem, centre: Vector2, radius: float, colour: Color, style: JourneyStyle
) -> void:
	if radius <= 0.0:
		return
	match style.material:
		JourneyStyle.MATERIAL_ROUGH:
			canvas.draw_circle(centre, radius, colour)
			var box: Rect2 = Rect2(centre - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
			_draw_flecks(canvas, points_within(fleck_points(box), centre, radius), colour)
		JourneyStyle.MATERIAL_BEVELLED:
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
		JourneyStyle.MATERIAL_GLOWING:
			canvas.draw_circle(centre, radius, Color(colour, colour.a * GLOW_FILL_ALPHA))
			for halo: int in GLOW_HALO_WIDTHS.size():
				var faint: Color = Color(colour, colour.a * GLOW_HALO_ALPHAS[halo])
				canvas.draw_arc(
					centre, radius, 0.0, TAU, DISC_POINTS, faint, GLOW_HALO_WIDTHS[halo], true
				)
			canvas.draw_arc(centre, radius, 0.0, TAU, DISC_POINTS, colour, GLOW_LINE_WIDTH, true)
		JourneyStyle.MATERIAL_DRAWN:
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
		JourneyStyle.MATERIAL_GLOSSY:
			canvas.draw_circle(centre, radius, colour)
			var spot_at: Vector2 = centre - Vector2(radius, radius) * GLOSS_SPOT_OFFSET
			canvas.draw_circle(spot_at, radius * GLOSS_SPOT_SIZE, Color(Color.WHITE, GLOSS_ALPHA))
		JourneyStyle.MATERIAL_BRUSHED:
			canvas.draw_circle(centre, radius, colour)
			var chords: Array[PackedVector2Array] = disc_chords(centre, radius, BRUSH_GAP)
			for index: int in chords.size():
				canvas.draw_line(
					chords[index][0], chords[index][1], _brush_colour(index, colour.a), 1.0
				)
		JourneyStyle.MATERIAL_HATCHED:
			canvas.draw_circle(centre, radius, colour)
			var ink: Color = Color(style.edge, style.edge.a * colour.a)
			var stroke: Color = Color(ink, ink.a * HATCH_ALPHA)
			for hatch: PackedVector2Array in disc_hatches(centre, radius, HATCH_GAP):
				canvas.draw_line(hatch[0], hatch[1], stroke, INK_WIDTH)
			canvas.draw_arc(centre, radius, 0.0, TAU, DISC_POINTS, ink, INK_WIDTH, true)
		JourneyStyle.MATERIAL_HALFTONE:
			canvas.draw_circle(centre, radius, colour)
			var around: Rect2 = Rect2(
				centre - Vector2(radius, radius), Vector2(radius, radius) * 2.0
			)
			_draw_halftone(canvas, points_within(halftone_points(around), centre, radius), colour)
		JourneyStyle.MATERIAL_OUTLINE:
			canvas.draw_circle(centre, radius, Color(colour, colour.a * OUTLINE_FILL_ALPHA))
			canvas.draw_arc(centre, radius, 0.0, TAU, DISC_POINTS, colour, OUTLINE_WIDTH, true)
		JourneyStyle.MATERIAL_BANDED:
			canvas.draw_circle(centre, radius, colour)
			var darker: Color = Color(Color.BLACK, BAND_ALPHA * colour.a)
			for band_radius: float in disc_band_radii(radius):
				canvas.draw_arc(
					centre, band_radius, 0.0, TAU, DISC_POINTS, darker, BAND_WIDTH / 2.0, true
				)
		JourneyStyle.MATERIAL_FROSTED:
			canvas.draw_circle(centre, radius, Color(colour, colour.a * FROST_FILL_ALPHA))
			canvas.draw_circle(centre, radius, Color(Color.WHITE, FROST_HAZE_ALPHA * colour.a))
			canvas.draw_arc(
				centre,
				radius - FROST_EDGE_WIDTH / 2.0,
				0.0,
				TAU,
				DISC_POINTS,
				Color(Color.WHITE, FROST_EDGE_ALPHA * colour.a),
				FROST_EDGE_WIDTH,
				true
			)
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
	style: JourneyStyle
) -> void:
	if to <= from or width <= 0.0 or radius <= 0.0:
		return
	var points: int = maxi(RING_FEWEST_POINTS, ceili((to - from) / RING_STEP))
	var outer: float = radius + width / 2.0
	var inner: float = radius - width / 2.0
	match style.material:
		JourneyStyle.MATERIAL_ROUGH:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var stone_edge: Color = Color(style.edge, style.edge.a * colour.a)
			canvas.draw_arc(centre, outer, from, to, points, stone_edge, ROUGH_EDGE_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, stone_edge, ROUGH_EDGE_WIDTH, true)
		JourneyStyle.MATERIAL_BEVELLED:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var light: Color = Color(colour.lightened(BEVEL_LIGHTEN), colour.a)
			var dark: Color = Color(colour.darkened(BEVEL_DARKEN), colour.a)
			var lip: float = BEVEL_WIDTH / 2.0
			canvas.draw_arc(centre, outer - lip, from, to, points, light, BEVEL_WIDTH, true)
			canvas.draw_arc(centre, inner + lip, from, to, points, dark, BEVEL_WIDTH, true)
		JourneyStyle.MATERIAL_GLOWING:
			var faint: Color = Color(colour, colour.a * GLOW_FILL_ALPHA)
			canvas.draw_arc(centre, radius, from, to, points, faint, width, true)
			canvas.draw_arc(centre, outer, from, to, points, colour, GLOW_LINE_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, colour, GLOW_LINE_WIDTH, true)
		JourneyStyle.MATERIAL_DRAWN:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var ink: Color = Color(style.edge, style.edge.a * colour.a)
			canvas.draw_arc(centre, outer, from, to, points, ink, INK_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, ink, INK_WIDTH, true)
		JourneyStyle.MATERIAL_GLOSSY:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var shine: Color = Color(Color.WHITE, GLOSS_ALPHA * colour.a)
			var shine_at: float = radius + width * RING_GLOSS_OFFSET
			canvas.draw_arc(
				centre, shine_at, from, to, points, shine, width * RING_GLOSS_WIDTH, true
			)
		JourneyStyle.MATERIAL_BRUSHED:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			# The brush follows the ring round.
			var brushed_at: float = inner + BRUSH_GAP / 2.0
			var stroke_index: int = 0
			while brushed_at < outer:
				canvas.draw_arc(
					centre,
					brushed_at,
					from,
					to,
					points,
					_brush_colour(stroke_index, colour.a),
					1.0,
					true
				)
				brushed_at += BRUSH_GAP
				stroke_index += 1
		JourneyStyle.MATERIAL_HATCHED:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var ink: Color = Color(style.edge, style.edge.a * colour.a)
			var stroke: Color = Color(ink, ink.a * HATCH_ALPHA)
			for angle: float in angles_between(from, to, HATCH_ANGLE):
				var outwards: Vector2 = Vector2.from_angle(angle)
				canvas.draw_line(
					centre + outwards * inner, centre + outwards * outer, stroke, INK_WIDTH
				)
			canvas.draw_arc(centre, outer, from, to, points, ink, INK_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, ink, INK_WIDTH, true)
		JourneyStyle.MATERIAL_HALFTONE:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var around: Rect2 = Rect2(centre - Vector2(outer, outer), Vector2(outer, outer) * 2.0)
			_draw_halftone(
				canvas,
				points_on_ring(halftone_points(around), centre, inner, outer, from, to),
				colour
			)
		JourneyStyle.MATERIAL_OUTLINE:
			var breath: Color = Color(colour, colour.a * OUTLINE_FILL_ALPHA)
			canvas.draw_arc(centre, radius, from, to, points, breath, width, true)
			canvas.draw_arc(centre, outer, from, to, points, colour, OUTLINE_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, colour, OUTLINE_WIDTH, true)
		JourneyStyle.MATERIAL_BANDED:
			canvas.draw_arc(centre, radius, from, to, points, colour, width, true)
			var darker: Color = Color(Color.BLACK, BAND_ALPHA * colour.a)
			for slice: Vector2 in ring_band_slices(from, to):
				canvas.draw_arc(
					centre, radius, slice.x, slice.y, RING_FEWEST_POINTS, darker, width, true
				)
		JourneyStyle.MATERIAL_FROSTED:
			var frosted: Color = Color(colour, colour.a * FROST_FILL_ALPHA)
			var haze: Color = Color(Color.WHITE, FROST_HAZE_ALPHA * colour.a)
			var light_edge: Color = Color(Color.WHITE, FROST_EDGE_ALPHA * colour.a)
			canvas.draw_arc(centre, radius, from, to, points, frosted, width, true)
			canvas.draw_arc(centre, radius, from, to, points, haze, width, true)
			canvas.draw_arc(centre, outer, from, to, points, light_edge, FROST_EDGE_WIDTH, true)
			canvas.draw_arc(centre, inner, from, to, points, light_edge, FROST_EDGE_WIDTH, true)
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


# Where halftone's dots fall inside `rect`: rows on a grid fixed to the canvas, every other row half a step along.
static func halftone_points(rect: Rect2) -> PackedVector2Array:
	var points: PackedVector2Array = PackedVector2Array()
	var first: Vector2i = Vector2i((rect.position / HALFTONE_CELL).floor()) - Vector2i.ONE
	var last: Vector2i = Vector2i((rect.end / HALFTONE_CELL).floor())
	var room: Rect2 = rect.grow(-HALFTONE_DOT)
	for row: int in range(first.y, last.y + 1):
		var along: float = HALFTONE_CELL / 2.0 if posmod(row, 2) == 1 else 0.0
		for column: int in range(first.x, last.x + 1):
			var at: Vector2 = Vector2(column * HALFTONE_CELL + along, row * HALFTONE_CELL)
			if room.has_point(at):
				points.append(at)
	return points


# The `points` that lie on the arc of a ring between the radii `inner` and `outer` and the angles `from` and `to`,
# less a dot's own size.
static func points_on_ring(
	points: PackedVector2Array, centre: Vector2, inner: float, outer: float, from: float, to: float
) -> PackedVector2Array:
	var kept: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in points:
		var out_from_centre: float = point.distance_to(centre)
		if out_from_centre < inner + HALFTONE_DOT or out_from_centre > outer - HALFTONE_DOT:
			continue
		if fposmod((point - centre).angle() - from, TAU) <= to - from:
			kept.append(point)
	return kept


# The level lines brushed across a disc, `gap` apart, each as its two ends on the disc's edge.
static func disc_chords(centre: Vector2, radius: float, gap: float) -> Array[PackedVector2Array]:
	var chords: Array[PackedVector2Array] = []
	var below_centre: float = -radius + gap / 2.0
	while below_centre < radius:
		var half: float = sqrt(radius * radius - below_centre * below_centre)
		chords.append(
			PackedVector2Array(
				[centre + Vector2(-half, below_centre), centre + Vector2(half, below_centre)]
			)
		)
		below_centre += gap
	return chords


# The slanting strokes hatched across a disc, `gap` apart, each as its two ends on the disc's edge.
static func disc_hatches(centre: Vector2, radius: float, gap: float) -> Array[PackedVector2Array]:
	var along_stroke: Vector2 = Vector2(1.0, -1.0).normalized()
	var across_strokes: Vector2 = Vector2(1.0, 1.0).normalized()
	var hatches: Array[PackedVector2Array] = []
	var off_centre: float = -radius + gap / 2.0
	while off_centre < radius:
		var half: float = sqrt(radius * radius - off_centre * off_centre)
		var middle: Vector2 = centre + across_strokes * off_centre
		hatches.append(
			PackedVector2Array([middle - along_stroke * half, middle + along_stroke * half])
		)
		off_centre += gap
	return hatches


# The slanting strokes hatched across `rect`, `gap` apart measured along its sides, each as its two ends on the
# rect's edge: every stroke runs from the left or bottom side up to the top or right one.
static func rect_hatches(rect: Rect2, gap: float) -> Array[PackedVector2Array]:
	var hatches: Array[PackedVector2Array] = []
	var width: float = rect.size.x
	var height: float = rect.size.y
	var along_sides: float = gap
	while along_sides < width + height:
		var lower: Vector2 = (
			Vector2(0.0, along_sides)
			if along_sides <= height
			else Vector2(along_sides - height, height)
		)
		var upper: Vector2 = (
			Vector2(along_sides, 0.0)
			if along_sides <= width
			else Vector2(width, along_sides - width)
		)
		hatches.append(PackedVector2Array([rect.position + lower, rect.position + upper]))
		along_sides += gap
	return hatches


# The angles from `from` round to `to` that fall on a grid of `step`, so that the marks at them stay put while an
# arc grows.
static func angles_between(from: float, to: float, step: float) -> PackedFloat32Array:
	var angles: PackedFloat32Array = PackedFloat32Array()
	var angle: float = ceilf(from / step) * step
	while angle < to:
		angles.append(angle)
		angle += step
	return angles


# The radii of the darker rings banded across a disc of `radius`, from the outside in, leaving its rim and every
# other ring the disc's own colour.
static func disc_band_radii(radius: float) -> PackedFloat32Array:
	var radii: PackedFloat32Array = PackedFloat32Array()
	var band_radius: float = radius - BAND_WIDTH * 0.75
	while band_radius > BAND_WIDTH / 4.0:
		radii.append(band_radius)
		band_radius -= BAND_WIDTH
	return radii


# The darker slices banded round a ring between the angles `from` and `to`, each as (start, end): every other
# slice of a grid of BAND_ANGLE, cut short where the arc ends.
static func ring_band_slices(from: float, to: float) -> PackedVector2Array:
	var slices: PackedVector2Array = PackedVector2Array()
	var slice: int = floori(from / BAND_ANGLE)
	while slice * BAND_ANGLE < to:
		if posmod(slice, 2) == 0:
			var start: float = maxf(from, slice * BAND_ANGLE)
			var end: float = minf(to, (slice + 1) * BAND_ANGLE)
			if end > start:
				slices.append(Vector2(start, end))
		slice += 1
	return slices


# The colour of the `index`th line of brushing on something `opacity` solid: lighter and darker by turns.
static func _brush_colour(index: int, opacity: float) -> Color:
	var shade: Color = Color.WHITE if index % 2 == 0 else Color.BLACK
	return Color(shade, BRUSH_ALPHA * opacity)


# Fine level lines across `rect`, on a grid fixed to the canvas so they stay put while the rect grows.
static func _draw_brushing(canvas: CanvasItem, rect: Rect2, opacity: float) -> void:
	var line: int = ceili(rect.position.y / BRUSH_GAP)
	while line * BRUSH_GAP < rect.end.y:
		var down: float = line * BRUSH_GAP
		canvas.draw_line(
			Vector2(rect.position.x, down),
			Vector2(rect.end.x, down),
			_brush_colour(posmod(line, 2), opacity),
			1.0
		)
		line += 1


# Dots a shade darker than `ground`.
static func _draw_halftone(canvas: CanvasItem, points: PackedVector2Array, ground: Color) -> void:
	var dot_colour: Color = Color(ground.darkened(HALFTONE_DARKEN), ground.a)
	var dot: Vector2 = Vector2(HALFTONE_DOT, HALFTONE_DOT)
	for point: Vector2 in points:
		canvas.draw_rect(Rect2(point - dot / 2.0, dot), dot_colour)


# Every other upright band of `rect` a shade darker, on a grid fixed to the canvas.
static func _draw_bands(canvas: CanvasItem, rect: Rect2, opacity: float) -> void:
	var darker: Color = Color(Color.BLACK, BAND_ALPHA * opacity)
	var band: int = floori(rect.position.x / BAND_WIDTH)
	while band * BAND_WIDTH < rect.end.x:
		if posmod(band, 2) == 0:
			var left: float = maxf(rect.position.x, band * BAND_WIDTH)
			var right: float = minf(rect.end.x, (band + 1) * BAND_WIDTH)
			if right > left:
				canvas.draw_rect(Rect2(left, rect.position.y, right - left, rect.size.y), darker)
		band += 1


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
