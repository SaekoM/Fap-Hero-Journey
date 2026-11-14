class_name MiniGamePanel
extends RefCounted

# The panel a mini-game plays in, drawn in the game's style: its surface and edge from the palette, and one of five
# frames. A frame is a stylebox plus, for some, lines drawn over it (draw_frame). MINIGAMES_DESIGN.md → "Game style".

const CONTENT_MARGIN: int = 28
# The app's own panel has always had a soft edge, so every frame's border shares it.
const EDGE_ALPHA: float = 0.6
const BORDER_WIDTH: int = 2
const THIN_BORDER_WIDTH: int = 1

const NOTCH_SIZE: int = 14
# The fewest points a corner can have, which turns a rounded corner into a straight cut.
const NOTCH_CORNER_DETAIL: int = 1

const DOUBLE_INSET: float = 7.0
const DOUBLE_INNER_WIDTH: float = 1.0

const BRACKET_LENGTH: float = 30.0
const BRACKET_WIDTH: float = 3.0


# The panel's surface and border for `style`.
static func stylebox(style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = style.surface
	box.border_color = Color(style.edge, EDGE_ALPHA)
	box.set_content_margin_all(CONTENT_MARGIN)
	match style.frame:
		MiniGameStyle.FRAME_THIN:
			box.set_border_width_all(THIN_BORDER_WIDTH)
			box.set_corner_radius_all(UITheme.CORNER_RADIUS)
		MiniGameStyle.FRAME_NOTCHED:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(NOTCH_SIZE)
			box.corner_detail = NOTCH_CORNER_DETAIL
		MiniGameStyle.FRAME_BRACKETS:
			# Only the corners are marked, by draw_frame.
			box.set_border_width_all(0)
			box.set_corner_radius_all(0)
		_:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	return box


# Whether `frame` draws lines of its own over its stylebox.
static func has_drawn_frame(frame: String) -> bool:
	return frame == MiniGameStyle.FRAME_DOUBLE or frame == MiniGameStyle.FRAME_BRACKETS


# Draws what `style`'s frame adds over the panel's stylebox. Call from `panel`'s draw signal: the lines sit inside
# the panel's content margin, so they never cross what the panel holds.
static func draw_frame(panel: Control, style: MiniGameStyle) -> void:
	match style.frame:
		MiniGameStyle.FRAME_DOUBLE:
			var inner: Rect2 = Rect2(Vector2.ZERO, panel.size).grow(-DOUBLE_INSET)
			panel.draw_rect(inner, Color(style.edge_light, EDGE_ALPHA), false, DOUBLE_INNER_WIDTH)
		MiniGameStyle.FRAME_BRACKETS:
			for corner: PackedVector2Array in bracket_lines(panel.size):
				panel.draw_polyline(corner, style.edge, BRACKET_WIDTH)


# The four corner brackets of a panel of `panel_size`, each as the three points of an L.
static func bracket_lines(panel_size: Vector2) -> Array[PackedVector2Array]:
	var inset: float = BRACKET_WIDTH / 2.0
	var near: Vector2 = Vector2(inset, inset)
	var far: Vector2 = panel_size - near
	var lines: Array[PackedVector2Array] = []
	for corner: Vector2 in [near, Vector2(far.x, near.y), far, Vector2(near.x, far.y)]:
		# Each arm runs from the corner towards the middle of the panel.
		var along_x: float = BRACKET_LENGTH if corner.x < panel_size.x / 2.0 else -BRACKET_LENGTH
		var along_y: float = BRACKET_LENGTH if corner.y < panel_size.y / 2.0 else -BRACKET_LENGTH
		lines.append(
			PackedVector2Array(
				[corner + Vector2(along_x, 0.0), corner, corner + Vector2(0.0, along_y)]
			)
		)
	return lines
