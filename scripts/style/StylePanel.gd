class_name StylePanel
extends RefCounted

# The panel a mini-game plays in, drawn in the game's style: its surface and edge from the palette, and one of
# its frames (JourneyStyle.FRAMES). A frame is a stylebox plus, for some, lines drawn over it (draw_frame). MINIGAMES_DESIGN.md → "Game style".
# Its buttons too (style_button), which take the palette, the frame's corners and a glow under the glowing material.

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

# Ornate: a square panel with an inner line and a pointed diamond set on each of its corners.
const ORNATE_INSET: float = 9.0
const ORNATE_INNER_WIDTH: float = 1.0
const ORNATE_DIAMOND_SIZE: float = 7.0

const ROUNDED_RADIUS: int = 22

# Bevelled: a square panel lit along its top and left and shadowed along its bottom and right, just inside its
# border.
const FRAME_BEVEL_WIDTH: float = 2.0
const FRAME_BEVEL_DARKEN: float = 0.55
# Stitched: a dashed line run round inside the border.
const STITCH_INSET: float = 8.0
const STITCH_WIDTH: float = 1.5
const STITCH_LENGTH: float = 7.0
# Riveted: a stud in each corner, with a dot of shade on it.
const RIVET_INSET: float = 11.0
const RIVET_RADIUS: float = 3.5
const RIVET_SHADE_OFFSET: Vector2 = Vector2(1.0, 1.0)
const RIVET_SHADE_SIZE: float = 0.45
# Chamfered: the top left and bottom right corners cut straight, the other two square.
const CHAMFER_SIZE: int = 18
const BUTTON_CHAMFER_SIZE: int = 8
# Banner: a square panel with a heavy bar along its top.
const BANNER_BAR_WIDTH: int = 8
# Pill: rounder than rounded; a button's ends are whole half circles.
const PILL_RADIUS: int = 36
const BUTTON_PILL_RADIUS: int = 40
# A picture stays this share of a corner's radius away from the panel's edge, which clears a cut corner exactly
# and a rounded one with a little to spare.
const PICTURE_CORNER_CLEARANCE: float = 0.5
const BUTTON_ROUNDED_RADIUS: int = 14

const BUTTON_FONT_SIZE: int = 14
# How far a button's fill moves towards its own colour while the pointer is over it.
const BUTTON_HOVER_TINT: float = 0.25
const BUTTON_NOTCH_SIZE: int = 7
const BUTTON_GLOW_SIZE: int = 6
const BUTTON_GLOW_ALPHA: float = 0.4
const DISABLED_EDGE_ALPHA: float = 0.8

# How each button feel shows (give_feel).
# Glow: a soft halo in the button's colour, wider and stronger while pressed.
const FEEL_GLOW_SIZE: int = 7
const FEEL_GLOW_ALPHA: float = 0.45
const FEEL_GLOW_PRESSED_SIZE: int = 11
const FEEL_GLOW_PRESSED_ALPHA: float = 0.7
# Lift: the button is a raised key. At rest it stands on a ledge (a thicker bottom edge) over a shadow. Under the
# pointer it rises: the ledge deepens, the box grows upwards, its words go up with it and the shadow lengthens.
# Pressed, it is pushed flat: no ledge, no shadow, its words a touch lower.
# The shadow alone was the first version, and on a dark surface a dark shadow can't be seen: the owner found Lift
# and Tint looked exactly the same (2026-11-17). The ledge and the movement show on any surface.
const FEEL_LIFT_SHADE_ALPHA: float = 0.7
const FEEL_LIFT_RESTING_SIZE: int = 3
const FEEL_LIFT_RESTING_DROP: float = 3.0
const FEEL_LIFT_RAISED_SIZE: int = 7
const FEEL_LIFT_RAISED_DROP: float = 6.0
const FEEL_LIFT_RESTING_LEDGE: int = 4
const FEEL_LIFT_RAISED_LEDGE: int = 6
const FEEL_LIFT_RISE: float = 2.0
const FEEL_LIFT_PRESS: float = 1.0
# Underline: a heavy bar along the bottom edge.
const FEEL_UNDERLINE_WIDTH: int = 5
# Invert: filled with its colour under the pointer, and a shade darker while pressed.
const FEEL_INVERT_PRESSED_DARKEN: float = 0.25
# Heavy edge: the whole border thickens.
const FEEL_HEAVY_EDGE_WIDTH: int = 4
# Ghost: at rest only its words are there, on the panel itself; the pointer brings its box out.
# Grow: the box swells this far every way under the pointer, and is its own size again when pressed.
const FEEL_GROW_BY: float = 3.0
# Tab: a heavy bar down its left side.
const FEEL_TAB_WIDTH: int = 6
# Soften: its corners round off.
const FEEL_SOFTEN_RADIUS: int = 16
const FEEL_SOFTEN_CORNER_DETAIL: int = 8


# The panel's surface and border for `style`.
static func stylebox(style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = style.surface
	box.border_color = Color(style.edge, EDGE_ALPHA)
	box.set_content_margin_all(CONTENT_MARGIN)
	match style.frame:
		JourneyStyle.FRAME_THIN:
			box.set_border_width_all(THIN_BORDER_WIDTH)
			box.set_corner_radius_all(UITheme.CORNER_RADIUS)
		JourneyStyle.FRAME_NOTCHED:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(NOTCH_SIZE)
			box.corner_detail = NOTCH_CORNER_DETAIL
		JourneyStyle.FRAME_BRACKETS:
			# Only the corners are marked, by draw_frame.
			box.set_border_width_all(0)
			box.set_corner_radius_all(0)
		JourneyStyle.FRAME_ORNATE:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(0)
		JourneyStyle.FRAME_ROUNDED:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(ROUNDED_RADIUS)
		JourneyStyle.FRAME_BEVELLED:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(0)
		JourneyStyle.FRAME_CHAMFERED:
			box.set_border_width_all(BORDER_WIDTH)
			give_chamfer(box, CHAMFER_SIZE)
		JourneyStyle.FRAME_BANNER:
			box.set_border_width_all(BORDER_WIDTH)
			box.border_width_top = BANNER_BAR_WIDTH
			box.set_corner_radius_all(0)
		JourneyStyle.FRAME_PILL:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(PILL_RADIUS)
		_:
			# Plain, double line, stitched and riveted: the app's own border and corners.
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	return box


# Cuts the top left and bottom right corners of `box` straight, `size` across, and leaves the other two square.
static func give_chamfer(box: StyleBoxFlat, size: int) -> void:
	box.corner_radius_top_left = size
	box.corner_radius_bottom_right = size
	box.corner_radius_top_right = 0
	box.corner_radius_bottom_left = 0
	box.corner_detail = NOTCH_CORNER_DETAIL


# Whether `frame` draws lines of its own over its stylebox.
static func has_drawn_frame(frame: String) -> bool:
	return (
		frame
		in [
			JourneyStyle.FRAME_DOUBLE,
			JourneyStyle.FRAME_BRACKETS,
			JourneyStyle.FRAME_ORNATE,
			JourneyStyle.FRAME_BEVELLED,
			JourneyStyle.FRAME_STITCHED,
			JourneyStyle.FRAME_RIVETED,
		]
	)


# Draws what `style`'s frame adds over the panel's stylebox. Call from `panel`'s draw signal: the lines sit inside
# the panel's content margin, so they never cross what the panel holds.
static func draw_frame(panel: Control, style: JourneyStyle) -> void:
	draw_frame_in(panel, panel.size, style)


# The same for a panel of `panel_size` drawn on `canvas` with its top left corner at the canvas's origin: for a
# picture of a panel rather than a panel itself.
static func draw_frame_in(canvas: CanvasItem, panel_size: Vector2, style: JourneyStyle) -> void:
	match style.frame:
		JourneyStyle.FRAME_DOUBLE:
			var inner: Rect2 = Rect2(Vector2.ZERO, panel_size).grow(-DOUBLE_INSET)
			canvas.draw_rect(inner, Color(style.edge_light, EDGE_ALPHA), false, DOUBLE_INNER_WIDTH)
		JourneyStyle.FRAME_BRACKETS:
			for corner: PackedVector2Array in bracket_lines(panel_size):
				canvas.draw_polyline(corner, style.edge, BRACKET_WIDTH)
		JourneyStyle.FRAME_ORNATE:
			var inner: Rect2 = Rect2(Vector2.ZERO, panel_size).grow(-ORNATE_INSET)
			canvas.draw_rect(inner, Color(style.edge_light, EDGE_ALPHA), false, ORNATE_INNER_WIDTH)
			for diamond: PackedVector2Array in ornate_diamonds(panel_size):
				canvas.draw_colored_polygon(diamond, style.edge_light)
		JourneyStyle.FRAME_BEVELLED:
			var lit: Color = style.edge_light
			var shaded: Color = style.edge.darkened(FRAME_BEVEL_DARKEN)
			var sides: Array[PackedVector2Array] = inner_sides(
				panel_size, BORDER_WIDTH + FRAME_BEVEL_WIDTH / 2.0
			)
			# Top and left first, so the shade laps over the light where they meet.
			canvas.draw_line(sides[0][0], sides[0][1], lit, FRAME_BEVEL_WIDTH)
			canvas.draw_line(sides[3][0], sides[3][1], lit, FRAME_BEVEL_WIDTH)
			canvas.draw_line(sides[1][0], sides[1][1], shaded, FRAME_BEVEL_WIDTH)
			canvas.draw_line(sides[2][0], sides[2][1], shaded, FRAME_BEVEL_WIDTH)
		JourneyStyle.FRAME_STITCHED:
			var thread: Color = Color(style.edge_light, EDGE_ALPHA)
			for side: PackedVector2Array in inner_sides(panel_size, STITCH_INSET):
				canvas.draw_dashed_line(side[0], side[1], thread, STITCH_WIDTH, STITCH_LENGTH)
		JourneyStyle.FRAME_RIVETED:
			for centre: Vector2 in rivet_centres(panel_size):
				canvas.draw_circle(centre, RIVET_RADIUS, style.edge_light)
				canvas.draw_circle(
					centre + RIVET_SHADE_OFFSET,
					RIVET_RADIUS * RIVET_SHADE_SIZE,
					style.edge.darkened(FRAME_BEVEL_DARKEN)
				)


# The four sides of the rectangle `inset` inside a panel of `panel_size`, each as its two ends: top, right, bottom,
# left.
static func inner_sides(panel_size: Vector2, inset: float) -> Array[PackedVector2Array]:
	var near: Vector2 = Vector2(inset, inset)
	var far: Vector2 = panel_size - near
	var corners: Array[Vector2] = [near, Vector2(far.x, near.y), far, Vector2(near.x, far.y)]
	var sides: Array[PackedVector2Array] = []
	for corner: int in corners.size():
		sides.append(PackedVector2Array([corners[corner], corners[(corner + 1) % corners.size()]]))
	return sides


# Where the four studs of a riveted panel of `panel_size` sit: one in each corner, in the room its content leaves.
static func rivet_centres(panel_size: Vector2) -> PackedVector2Array:
	var near: Vector2 = Vector2(RIVET_INSET, RIVET_INSET)
	var far: Vector2 = panel_size - near
	return PackedVector2Array([near, Vector2(far.x, near.y), far, Vector2(near.x, far.y)])


# The four corner diamonds of an ornate panel of `panel_size`, each as its four points, set on the corners of the
# inner line.
static func ornate_diamonds(panel_size: Vector2) -> Array[PackedVector2Array]:
	var near: Vector2 = Vector2(ORNATE_INSET, ORNATE_INSET)
	var far: Vector2 = panel_size - near
	var diamonds: Array[PackedVector2Array] = []
	for centre: Vector2 in [near, Vector2(far.x, near.y), far, Vector2(near.x, far.y)]:
		(
			diamonds
			. append(
				PackedVector2Array(
					[
						centre + Vector2(0.0, -ORNATE_DIAMOND_SIZE),
						centre + Vector2(ORNATE_DIAMOND_SIZE, 0.0),
						centre + Vector2(0.0, ORNATE_DIAMOND_SIZE),
						centre + Vector2(-ORNATE_DIAMOND_SIZE, 0.0),
					]
				)
			)
		)
	return diamonds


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


# Makes `panel` a panel of `style` drawn with `box` (one of this style's boxes): the box, and whatever the frame
# draws over it.
static func dress(panel: Control, box: StyleBoxFlat, style: JourneyStyle) -> void:
	panel.add_theme_stylebox_override("panel", box)
	if draws_over_its_box(style):
		panel.draw.connect(func() -> void: draw_over_box(panel, style))


# Letters `control` in `colour` under a style. The app's own look keeps the lettering UITheme has just given it,
# which is worked out for the app's own ground.
static func reletter(control: Control, colour: Color, style: JourneyStyle) -> void:
	if not style.is_apps_own:
		control.add_theme_color_override("font_color", colour)


# ── The panel picture ────────────────────────────────────────────────────────


# Whether a panel of `style` has anything to draw over its box: the style's picture, or lines of its frame.
static func draws_over_its_box(style: JourneyStyle) -> bool:
	return has_drawn_frame(style.frame) or StyleFiles.panel_picture(style) != null


# Draws what `style` lays over a panel's box: its picture, then its frame's lines. Call from `panel`'s draw
# signal. A panel draws before what it holds, so both end up behind the panel's contents.
static func draw_over_box(panel: Control, style: JourneyStyle) -> void:
	draw_picture_in(panel, picture_area(panel.size, style), style)
	draw_frame(panel, style)


# Where the picture goes on a panel of `panel_size`: inside the border, and far enough in to clear a rounded or
# cut corner, which a picture can't follow.
static func picture_area(panel_size: Vector2, style: JourneyStyle) -> Rect2:
	var box: StyleBoxFlat = stylebox(style)
	# The widest border and the largest corner, since a frame may have one side or one corner unlike the rest.
	var border: int = maxi(
		maxi(box.border_width_left, box.border_width_top),
		maxi(box.border_width_right, box.border_width_bottom)
	)
	var corner: int = maxi(
		maxi(box.corner_radius_top_left, box.corner_radius_top_right),
		maxi(box.corner_radius_bottom_left, box.corner_radius_bottom_right)
	)
	var inset: float = border + ceilf(corner * PICTURE_CORNER_CLEARANCE)
	return Rect2(Vector2.ZERO, panel_size).grow(-inset)


# Draws the style's picture across `area` of `canvas`, as faintly as its strength says, tiled or stretched to fill
# (cropped evenly, never squashed). Nothing is drawn for a style with no picture.
static func draw_picture_in(canvas: CanvasItem, area: Rect2, style: JourneyStyle) -> void:
	var picture: Texture2D = StyleFiles.panel_picture(style)
	if picture == null or area.size.x <= 0.0 or area.size.y <= 0.0:
		return
	var faintly: Color = Color(1.0, 1.0, 1.0, style.picture_strength)
	if style.picture_fit == JourneyStyle.PICTURE_FIT_TILE:
		canvas.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		canvas.draw_texture_rect(picture, area, true, faintly)
		return
	var shown: Rect2 = MiniGameDraw.centre_crop(picture.get_size(), area.size)
	canvas.draw_texture_rect_region(picture, area, shown, faintly)


# ── Buttons ──────────────────────────────────────────────────────────────────


# Styles `button` in `colour` for a game in `style`. Under the app's own palette it is UITheme.style_button exactly,
# so nothing changes for a journey with no style. Under any other it sits on the palette's surfaces: edged and
# lettered in `colour`, filled with `colour` while pressed, with the frame's corners.
static func style_button(button: Button, colour: Color, style: JourneyStyle) -> void:
	# A button's lettering is a heading, so it takes the style's typeface where there is one.
	StyleFiles.give_heading_font(button, style)
	if style.palette == JourneyStyle.PRESET_APP:
		UITheme.style_button(button, colour)
		give_feel(button, colour, style)
		return
	var resting: Color = style.surface_deep
	var hovered: Color = button_hover_fill(colour, style)
	var edge: Color = JourneyStyle.readable_on(colour, style.surface, UITheme.MIN_UI_CONTRAST)
	button.text = button.text.to_upper()
	button.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	button.add_theme_color_override(
		"font_color", JourneyStyle.readable_on(colour, resting, UITheme.MIN_TEXT_CONTRAST)
	)
	button.add_theme_color_override(
		"font_hover_color", JourneyStyle.readable_on(style.text, hovered, UITheme.MIN_TEXT_CONTRAST)
	)
	button.add_theme_color_override("font_pressed_color", UITheme.text_on(colour))
	button.add_theme_stylebox_override("normal", button_box(edge, resting, style))
	button.add_theme_stylebox_override("hover", button_box(edge, hovered, style))
	button.add_theme_stylebox_override("pressed", button_box(edge, colour, style))
	button.add_theme_stylebox_override("focus", UITheme.focus_ring_style())
	give_feel(button, colour, style)


# Gives a button that already has its three boxes (normal, hover, pressed) the feel of `style`: how it answers
# the pointer. Tint, the app's own, is the boxes as they are, so a journey with no style is untouched. Every
# other feel changes only what the pointer brings: a button at rest looks the same under all of them but Lift,
# which stands it on a ledge and a shadow, and Ghost, which leaves only its words.
static func give_feel(button: Button, colour: Color, style: JourneyStyle) -> void:
	if style.buttons == JourneyStyle.BUTTONS_TINT:
		return
	var resting: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
	var under_pointer: StyleBoxFlat = button.get_theme_stylebox("hover") as StyleBoxFlat
	var pressed: StyleBoxFlat = button.get_theme_stylebox("pressed") as StyleBoxFlat
	if resting == null or under_pointer == null or pressed == null:
		return
	give_feel_to_boxes(resting, under_pointer, pressed, colour, style)
	# The feels that change a box's fill change the words on it to match.
	match style.buttons:
		JourneyStyle.BUTTONS_INVERT:
			button.add_theme_color_override(
				"font_hover_color", UITheme.text_on(under_pointer.bg_color)
			)
			button.add_theme_color_override("font_pressed_color", UITheme.text_on(pressed.bg_color))
		JourneyStyle.BUTTONS_GHOST:
			button.add_theme_color_override(
				"font_color",
				JourneyStyle.readable_on(
					Color(colour.r, colour.g, colour.b, 1.0),
					style.surface,
					UITheme.MIN_TEXT_CONTRAST
				)
			)


# The feel of `style` for anything that answers the pointer with three boxes in `colour`: a button's, or an
# inventory item's card (InventoryStyle.row_boxes). The boxes only; whoever owns them sees to the words on them.
static func give_feel_to_boxes(
	resting: StyleBoxFlat,
	under_pointer: StyleBoxFlat,
	pressed: StyleBoxFlat,
	colour: Color,
	style: JourneyStyle
) -> void:
	var solid: Color = Color(colour.r, colour.g, colour.b, 1.0)
	match style.buttons:
		JourneyStyle.BUTTONS_GLOW:
			_give_shadow(under_pointer, Color(solid, FEEL_GLOW_ALPHA), FEEL_GLOW_SIZE, 0.0)
			_give_shadow(
				pressed, Color(solid, FEEL_GLOW_PRESSED_ALPHA), FEEL_GLOW_PRESSED_SIZE, 0.0
			)
		JourneyStyle.BUTTONS_LIFT:
			var shade: Color = Color(Color.BLACK, FEEL_LIFT_SHADE_ALPHA)
			_give_shadow(resting, shade, FEEL_LIFT_RESTING_SIZE, FEEL_LIFT_RESTING_DROP)
			resting.border_width_bottom = FEEL_LIFT_RESTING_LEDGE
			_give_shadow(under_pointer, shade, FEEL_LIFT_RAISED_SIZE, FEEL_LIFT_RAISED_DROP)
			under_pointer.border_width_bottom = FEEL_LIFT_RAISED_LEDGE
			under_pointer.expand_margin_top = FEEL_LIFT_RISE
			_move_words(under_pointer, -FEEL_LIFT_RISE)
			_give_shadow(pressed, shade, 0, 0.0)
			_move_words(pressed, FEEL_LIFT_PRESS)
		JourneyStyle.BUTTONS_UNDERLINE:
			under_pointer.border_width_bottom = FEEL_UNDERLINE_WIDTH
			pressed.border_width_bottom = FEEL_UNDERLINE_WIDTH
		JourneyStyle.BUTTONS_INVERT:
			var pressed_fill: Color = solid.darkened(FEEL_INVERT_PRESSED_DARKEN)
			under_pointer.bg_color = solid
			pressed.bg_color = pressed_fill
		JourneyStyle.BUTTONS_HEAVY:
			under_pointer.set_border_width_all(FEEL_HEAVY_EDGE_WIDTH)
			pressed.set_border_width_all(FEEL_HEAVY_EDGE_WIDTH)
		JourneyStyle.BUTTONS_GHOST:
			# Nothing of the box shows at rest, so its words have to be readable on the panel behind it. The
			# fill keeps the panel's colour under its full transparency, which is what its words are set against.
			resting.bg_color = Color(style.surface, 0.0)
			resting.border_color = Color(resting.border_color, 0.0)
			resting.shadow_size = 0
		JourneyStyle.BUTTONS_GROW:
			under_pointer.set_expand_margin_all(FEEL_GROW_BY)
		JourneyStyle.BUTTONS_TAB:
			under_pointer.border_width_left = FEEL_TAB_WIDTH
			pressed.border_width_left = FEEL_TAB_WIDTH
		JourneyStyle.BUTTONS_SOFTEN:
			for softened: StyleBoxFlat in [under_pointer, pressed]:
				softened.set_corner_radius_all(FEEL_SOFTEN_RADIUS)
				softened.corner_detail = FEEL_SOFTEN_CORNER_DETAIL


# Gives every box of `button` `pad_x` and `pad_y` of room round its words, in place of the room its style gave
# it. How far the style's button feel has moved each state's words up or down is kept under the new room.
static func give_button_padding(button: Button, pad_x: int, pad_y: int) -> void:
	for state: String in ButtonLetters.BOX_STATES:
		if not button.has_theme_stylebox_override(state):
			continue
		var box: StyleBox = button.get_theme_stylebox(state)
		var moved_down: float = (box.content_margin_top - box.content_margin_bottom) / 2.0
		box.content_margin_left = pad_x
		box.content_margin_right = pad_x
		box.content_margin_top = pad_y + moved_down
		box.content_margin_bottom = pad_y - moved_down


# Moves what `box` holds `down` pixels (up, for a negative number) without changing how much room it takes.
static func _move_words(box: StyleBoxFlat, down: float) -> void:
	box.content_margin_top += down
	box.content_margin_bottom -= down


# A shadow of `size` in `colour` under `box`, dropped `drop` pixels below it. With no size there is none.
static func _give_shadow(box: StyleBoxFlat, colour: Color, size: int, drop: float) -> void:
	box.shadow_color = colour
	box.shadow_size = size
	box.shadow_offset = Vector2(0.0, drop)


# style_button for a button that may be disabled: it then sits quiet on the style's deep surface, still readable.
static func style_disableable_button(button: Button, colour: Color, style: JourneyStyle) -> void:
	style_button(button, colour, style)
	var quiet: Color = JourneyStyle.readable_on(
		style.text_dim, style.surface_deep, UITheme.MIN_TEXT_CONTRAST
	)
	button.add_theme_color_override("font_disabled_color", quiet)
	button.add_theme_stylebox_override(
		"disabled", button_box(Color(style.edge, DISABLED_EDGE_ALPHA), style.surface_deep, style)
	)


# Gives `box` the corners a button has under `style`'s frame: cut, square, soft, or left as they were.
static func give_button_corners(box: StyleBoxFlat, style: JourneyStyle) -> void:
	match style.frame:
		JourneyStyle.FRAME_NOTCHED:
			box.set_corner_radius_all(BUTTON_NOTCH_SIZE)
			box.corner_detail = NOTCH_CORNER_DETAIL
		JourneyStyle.FRAME_BRACKETS, JourneyStyle.FRAME_ORNATE:
			box.set_corner_radius_all(0)
		JourneyStyle.FRAME_BEVELLED, JourneyStyle.FRAME_BANNER:
			box.set_corner_radius_all(0)
		JourneyStyle.FRAME_ROUNDED:
			box.set_corner_radius_all(BUTTON_ROUNDED_RADIUS)
		JourneyStyle.FRAME_CHAMFERED:
			give_chamfer(box, BUTTON_CHAMFER_SIZE)
		JourneyStyle.FRAME_PILL:
			box.set_corner_radius_all(BUTTON_PILL_RADIUS)


# What a button in `colour` is filled with while the pointer is over it.
static func button_hover_fill(colour: Color, style: JourneyStyle) -> Color:
	var tint: Color = Color(colour.r, colour.g, colour.b, 1.0)
	return style.surface_deep.lerp(tint, BUTTON_HOVER_TINT)


# One state of a button: the app's own button box, with the corners of the style's frame and, under the glowing
# material, a soft glow in the edge's colour.
static func button_box(edge: Color, fill: Color, style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = UITheme.make_btn_style(edge, fill)
	if style.frame == JourneyStyle.FRAME_THIN:
		box.set_border_width_all(THIN_BORDER_WIDTH)
	give_button_corners(box, style)
	if style.material == JourneyStyle.MATERIAL_GLOWING:
		box.shadow_color = Color(edge, BUTTON_GLOW_ALPHA)
		box.shadow_size = BUTTON_GLOW_SIZE
	return box
