class_name MiniGamePanel
extends RefCounted

# The panel a mini-game plays in, drawn in the game's style: its surface and edge from the palette, and one of
# seven frames. A frame is a stylebox plus, for some, lines drawn over it (draw_frame). MINIGAMES_DESIGN.md → "Game style".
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
		MiniGameStyle.FRAME_ORNATE:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(0)
		MiniGameStyle.FRAME_ROUNDED:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(ROUNDED_RADIUS)
		_:
			box.set_border_width_all(BORDER_WIDTH)
			box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	return box


# Whether `frame` draws lines of its own over its stylebox.
static func has_drawn_frame(frame: String) -> bool:
	return (
		frame
		in [MiniGameStyle.FRAME_DOUBLE, MiniGameStyle.FRAME_BRACKETS, MiniGameStyle.FRAME_ORNATE]
	)


# Draws what `style`'s frame adds over the panel's stylebox. Call from `panel`'s draw signal: the lines sit inside
# the panel's content margin, so they never cross what the panel holds.
static func draw_frame(panel: Control, style: MiniGameStyle) -> void:
	draw_frame_in(panel, panel.size, style)


# The same for a panel of `panel_size` drawn on `canvas` with its top left corner at the canvas's origin: for a
# picture of a panel rather than a panel itself.
static func draw_frame_in(canvas: CanvasItem, panel_size: Vector2, style: MiniGameStyle) -> void:
	match style.frame:
		MiniGameStyle.FRAME_DOUBLE:
			var inner: Rect2 = Rect2(Vector2.ZERO, panel_size).grow(-DOUBLE_INSET)
			canvas.draw_rect(inner, Color(style.edge_light, EDGE_ALPHA), false, DOUBLE_INNER_WIDTH)
		MiniGameStyle.FRAME_BRACKETS:
			for corner: PackedVector2Array in bracket_lines(panel_size):
				canvas.draw_polyline(corner, style.edge, BRACKET_WIDTH)
		MiniGameStyle.FRAME_ORNATE:
			var inner: Rect2 = Rect2(Vector2.ZERO, panel_size).grow(-ORNATE_INSET)
			canvas.draw_rect(inner, Color(style.edge_light, EDGE_ALPHA), false, ORNATE_INNER_WIDTH)
			for diamond: PackedVector2Array in ornate_diamonds(panel_size):
				canvas.draw_colored_polygon(diamond, style.edge_light)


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
static func dress(panel: Control, box: StyleBoxFlat, style: MiniGameStyle) -> void:
	panel.add_theme_stylebox_override("panel", box)
	if draws_over_its_box(style):
		panel.draw.connect(func() -> void: draw_over_box(panel, style))


# Letters `control` in `colour` under a style. The app's own look keeps the lettering UITheme has just given it,
# which is worked out for the app's own ground.
static func reletter(control: Control, colour: Color, style: MiniGameStyle) -> void:
	if not style.is_apps_own:
		control.add_theme_color_override("font_color", colour)


# ── The panel picture ────────────────────────────────────────────────────────


# Whether a panel of `style` has anything to draw over its box: the style's picture, or lines of its frame.
static func draws_over_its_box(style: MiniGameStyle) -> bool:
	return has_drawn_frame(style.frame) or StyleFiles.panel_picture(style) != null


# Draws what `style` lays over a panel's box: its picture, then its frame's lines. Call from `panel`'s draw
# signal. A panel draws before what it holds, so both end up behind the panel's contents.
static func draw_over_box(panel: Control, style: MiniGameStyle) -> void:
	draw_picture_in(panel, picture_area(panel.size, style), style)
	draw_frame(panel, style)


# Where the picture goes on a panel of `panel_size`: inside the border, and far enough in to clear a rounded or
# cut corner, which a picture can't follow.
static func picture_area(panel_size: Vector2, style: MiniGameStyle) -> Rect2:
	var box: StyleBoxFlat = stylebox(style)
	var inset: float = (
		box.border_width_left + ceilf(box.corner_radius_top_left * PICTURE_CORNER_CLEARANCE)
	)
	return Rect2(Vector2.ZERO, panel_size).grow(-inset)


# Draws the style's picture across `area` of `canvas`, as faintly as its strength says, tiled or stretched to fill
# (cropped evenly, never squashed). Nothing is drawn for a style with no picture.
static func draw_picture_in(canvas: CanvasItem, area: Rect2, style: MiniGameStyle) -> void:
	var picture: Texture2D = StyleFiles.panel_picture(style)
	if picture == null or area.size.x <= 0.0 or area.size.y <= 0.0:
		return
	var faintly: Color = Color(1.0, 1.0, 1.0, style.picture_strength)
	if style.picture_fit == MiniGameStyle.PICTURE_FIT_TILE:
		canvas.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		canvas.draw_texture_rect(picture, area, true, faintly)
		return
	var shown: Rect2 = MiniGameDraw.centre_crop(picture.get_size(), area.size)
	canvas.draw_texture_rect_region(picture, area, shown, faintly)


# ── Buttons ──────────────────────────────────────────────────────────────────


# Styles `button` in `colour` for a game in `style`. Under the app's own palette it is UITheme.style_button exactly,
# so nothing changes for a journey with no style. Under any other it sits on the palette's surfaces: edged and
# lettered in `colour`, filled with `colour` while pressed, with the frame's corners.
static func style_button(button: Button, colour: Color, style: MiniGameStyle) -> void:
	# A button's lettering is a heading, so it takes the style's typeface where there is one.
	StyleFiles.give_heading_font(button, style)
	if style.palette == MiniGameStyle.PRESET_APP:
		UITheme.style_button(button, colour)
		return
	var resting: Color = style.surface_deep
	var hovered: Color = button_hover_fill(colour, style)
	var edge: Color = MiniGameStyle.readable_on(colour, style.surface, UITheme.MIN_UI_CONTRAST)
	button.text = button.text.to_upper()
	button.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	button.add_theme_color_override(
		"font_color", MiniGameStyle.readable_on(colour, resting, UITheme.MIN_TEXT_CONTRAST)
	)
	button.add_theme_color_override(
		"font_hover_color",
		MiniGameStyle.readable_on(style.text, hovered, UITheme.MIN_TEXT_CONTRAST)
	)
	button.add_theme_color_override("font_pressed_color", UITheme.text_on(colour))
	button.add_theme_stylebox_override("normal", button_box(edge, resting, style))
	button.add_theme_stylebox_override("hover", button_box(edge, hovered, style))
	button.add_theme_stylebox_override("pressed", button_box(edge, colour, style))
	button.add_theme_stylebox_override("focus", UITheme.focus_ring_style())


# style_button for a button that may be disabled: it then sits quiet on the style's deep surface, still readable.
static func style_disableable_button(button: Button, colour: Color, style: MiniGameStyle) -> void:
	style_button(button, colour, style)
	var quiet: Color = MiniGameStyle.readable_on(
		style.text_dim, style.surface_deep, UITheme.MIN_TEXT_CONTRAST
	)
	button.add_theme_color_override("font_disabled_color", quiet)
	button.add_theme_stylebox_override(
		"disabled", button_box(Color(style.edge, DISABLED_EDGE_ALPHA), style.surface_deep, style)
	)


# Gives `box` the corners a button has under `style`'s frame: cut, square, soft, or left as they were.
static func give_button_corners(box: StyleBoxFlat, style: MiniGameStyle) -> void:
	match style.frame:
		MiniGameStyle.FRAME_NOTCHED:
			box.set_corner_radius_all(BUTTON_NOTCH_SIZE)
			box.corner_detail = NOTCH_CORNER_DETAIL
		MiniGameStyle.FRAME_BRACKETS, MiniGameStyle.FRAME_ORNATE:
			box.set_corner_radius_all(0)
		MiniGameStyle.FRAME_ROUNDED:
			box.set_corner_radius_all(BUTTON_ROUNDED_RADIUS)


# What a button in `colour` is filled with while the pointer is over it.
static func button_hover_fill(colour: Color, style: MiniGameStyle) -> Color:
	var tint: Color = Color(colour.r, colour.g, colour.b, 1.0)
	return style.surface_deep.lerp(tint, BUTTON_HOVER_TINT)


# One state of a button: the app's own button box, with the corners of the style's frame and, under the glowing
# material, a soft glow in the edge's colour.
static func button_box(edge: Color, fill: Color, style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = UITheme.make_btn_style(edge, fill)
	if style.frame == MiniGameStyle.FRAME_THIN:
		box.set_border_width_all(THIN_BORDER_WIDTH)
	give_button_corners(box, style)
	if style.material == MiniGameStyle.MATERIAL_GLOWING:
		box.shadow_color = Color(edge, BUTTON_GLOW_ALPHA)
		box.shadow_size = BUTTON_GLOW_SIZE
	return box
