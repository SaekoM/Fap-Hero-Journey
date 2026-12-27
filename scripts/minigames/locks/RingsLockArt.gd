class_name RingsLockArt
extends LockArt

# Plain rings: the lock new games start with. It is no particular object, so it suits any journey. A ring of arcs
# surrounds the dial, one arc for each number in the combination, and an arc fills as its number opens. The arcs are
# drawn from the shared shapes (MiniGameDraw) and the dial takes the palette, so the whole lock follows the journey's
# style. On the release the ring turns, spreads outward and fades into the light.

# From the dial's edge out to the middle of the ring.
const RING_FROM_DIAL: float = 30.0
const RING_WIDTH: float = 16.0
# Between one arc and the next, in radians.
const ARC_GAP: float = 0.09
# The first arc starts at the top, under the pointer, and they run clockwise.
const FIRST_ARC_ANGLE: float = -PI / 2.0
# An arc not yet opened is a faint track, so the player can count what is left.
const TRACK_ALPHA: float = 0.35
const RATTLE_TURN: float = 0.07  # radians, at the widest of a wrong try's rattle
const RELEASE_SPREAD: float = 70.0
const RELEASE_TURN: float = 0.9
const FADE_FROM: float = 0.3  # how far through the release the ring starts to fade


func takes_style() -> bool:
	return true


func dial_rim_colour() -> Color:
	return style.edge


func dial_knurl_colour() -> Color:
	return style.edge_light


func dial_face_colour() -> Color:
	return style.surface_deep


func dial_mark_colour() -> Color:
	return style.text


func dial_minor_colour() -> Color:
	return style.text_dim


func hub_colour() -> Color:
	return style.surface


func hub_edge_colour() -> Color:
	return style.edge_light


func signal_colour(colour: Color) -> Color:
	return style.mark_colour(colour)


func draw_lock(canvas: CanvasItem, area: Vector2) -> void:
	var showing: float = 1.0 - smoothstep(FADE_FROM, 1.0, release)
	if showing <= 0.0:
		return
	var centre: Vector2 = area / 2.0
	var radius: float = ring_radius()
	var turned: float = rattle * RATTLE_TURN + release * RELEASE_TURN
	var track: Color = Color(style.text_dim, TRACK_ALPHA * showing)
	var filled: Color = Color(style.accent, style.accent.a * showing)
	for index: int in numbers:
		var arc: Vector2 = arc_angles(index)
		var from: float = arc.x + turned
		var to: float = arc.y + turned
		MiniGameDraw.ring_segment(canvas, centre, radius, RING_WIDTH, from, to, track, style)
		var open: float = _part_open(index)
		if open > 0.0:
			var filled_to: float = lerpf(from, to, open)
			MiniGameDraw.ring_segment(
				canvas, centre, radius, RING_WIDTH, from, filled_to, filled, style
			)


# How far the middle of the ring is from the dial's centre: just outside the dial, and further as the lock releases.
func ring_radius() -> float:
	return dial_radius() + RING_FROM_DIAL + RELEASE_SPREAD * release


# Where number `index`'s arc starts and ends (x, y), in radians, before any rattle or release turns the ring.
func arc_angles(index: int) -> Vector2:
	var share: float = TAU / maxi(1, numbers)
	var from: float = FIRST_ARC_ANGLE + share * index + ARC_GAP / 2.0
	return Vector2(from, from + share - ARC_GAP)
