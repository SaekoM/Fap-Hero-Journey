class_name MemoryGlyphs
extends RefCounted

# The built-in faces of Memory Pairs' cards: twelve plain shapes, one per pair, so the game needs no pictures. Each
# is told from the others by its shape alone; the two colours a table draws them in only help.

const COUNT: int = 12
const STAR_POINTS: int = 5
const STAR_INNER_SHARE: float = 0.45
const HEXAGON_SIDES: int = 6
const BAR_SHARE: float = 0.32  # how thick the arms of the plus, the cross and the bars are
const HOLE_SHARE: float = 0.5
const DOT_SHARE: float = 0.36


# Draws glyph number `glyph` (0 to COUNT - 1) at `centre`, reaching `radius` from it, in `colour`. A glyph with a
# hole shows `ground` through it.
static func draw(
	canvas: CanvasItem, glyph: int, centre: Vector2, radius: float, colour: Color, ground: Color
) -> void:
	match posmod(glyph, COUNT):
		0:
			canvas.draw_circle(centre, radius, colour)
		1:
			canvas.draw_rect(_square(centre, radius * 0.85), colour)
		2:
			canvas.draw_colored_polygon(_regular(centre, radius, 3, -PI / 2.0), colour)
		3:
			canvas.draw_colored_polygon(_regular(centre, radius, 4, -PI / 2.0), colour)
		4:
			_draw_plus(canvas, centre, radius, colour)
		5:
			canvas.draw_colored_polygon(_star(centre, radius), colour)
		6:
			canvas.draw_circle(centre, radius, colour)
			canvas.draw_circle(centre, radius * HOLE_SHARE, ground)
		7:
			canvas.draw_colored_polygon(_regular(centre, radius, HEXAGON_SIDES, 0.0), colour)
		8:
			for corner: Vector2 in _regular(centre, radius * (1.0 - DOT_SHARE), 3, -PI / 2.0):
				canvas.draw_circle(corner, radius * DOT_SHARE, colour)
		9:
			_draw_cross(canvas, centre, radius, colour)
		10:
			_draw_bars(canvas, centre, radius, colour)
		11:
			canvas.draw_rect(_square(centre, radius * 0.85), colour)
			canvas.draw_rect(_square(centre, radius * 0.85 * HOLE_SHARE), ground)


static func _square(centre: Vector2, half: float) -> Rect2:
	return Rect2(centre - Vector2(half, half), Vector2(half, half) * 2.0)


# A regular shape of `sides` corners, the first at `first_angle`.
static func _regular(
	centre: Vector2, radius: float, sides: int, first_angle: float
) -> PackedVector2Array:
	var points: PackedVector2Array = []
	for corner: int in sides:
		points.append(centre + Vector2.from_angle(first_angle + TAU * corner / sides) * radius)
	return points


static func _star(centre: Vector2, radius: float) -> PackedVector2Array:
	var points: PackedVector2Array = []
	for corner: int in STAR_POINTS * 2:
		var reach: float = radius if corner % 2 == 0 else radius * STAR_INNER_SHARE
		var angle: float = -PI / 2.0 + PI * corner / STAR_POINTS
		points.append(centre + Vector2.from_angle(angle) * reach)
	return points


static func _draw_plus(canvas: CanvasItem, centre: Vector2, radius: float, colour: Color) -> void:
	var arm: float = radius * BAR_SHARE
	canvas.draw_rect(Rect2(centre - Vector2(radius, arm), Vector2(radius, arm) * 2.0), colour)
	canvas.draw_rect(Rect2(centre - Vector2(arm, radius), Vector2(arm, radius) * 2.0), colour)


# An X: two thick strokes from corner to corner.
static func _draw_cross(canvas: CanvasItem, centre: Vector2, radius: float, colour: Color) -> void:
	var reach: Vector2 = Vector2(radius, radius) * 0.75
	var width: float = radius * BAR_SHARE * 1.6
	canvas.draw_line(centre - reach, centre + reach, colour, width)
	canvas.draw_line(
		centre + Vector2(-reach.x, reach.y), centre + Vector2(reach.x, -reach.y), colour, width
	)


# Two bars, one above the other.
static func _draw_bars(canvas: CanvasItem, centre: Vector2, radius: float, colour: Color) -> void:
	var bar: Vector2 = Vector2(radius * 1.8, radius * BAR_SHARE * 1.5)
	for side: float in [-1.0, 1.0]:
		var middle: Vector2 = centre + Vector2(0.0, side * radius * 0.45)
		canvas.draw_rect(Rect2(middle - bar / 2.0, bar), colour)
