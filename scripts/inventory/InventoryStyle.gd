class_name InventoryStyle
extends RefCounted

# How the inventory takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Journey style", step 4.
#
# With no style the inventory is exactly as it has always been. Under a style it is still a drawer docked to the
# side of the screen, so the drawer takes the style's colours and has no frame of its own. An item's row is a card
# of the style: it takes the frame's corners and the lines the frame draws, and since it is clicked, it answers
# the pointer with the style's button feel. An item's class (buff, debuff, modifier) keeps its colour: that colour
# is what the class means, on its row's stripe and its tag.

const DRAWER_EDGE_WIDTH: int = 3
const DRAWER_PAD: int = 18
const ROW_STRIPE_WIDTH: int = 4

# The room round a row's words. The app's own row has always had it from a margin inside its box.
const ROW_PAD: Vector2i = Vector2i(14, 10)
# More of it under a frame that sets something in each corner (a diamond, a stud), so the words clear it.
const ROW_PAD_ROUND_CORNER_PIECES: Vector2i = Vector2i(20, 16)
# How far a row's fill moves towards its class colour while it is pressed (under the pointer it moves
# StylePanel.BUTTON_HOVER_TINT). Never all the way, as a button's does: a row holds sentences, not one word.
const ROW_PRESSED_TINT: float = 0.4
# The room kept clear round each styled row, for what a button feel adds outside its box (a glow, a shadow, the
# box grown or risen). Without it the list's own edge would cut those off. Above and below, two rows' room adds
# up to the gap the list has always had between rows.
const ROW_ROOM_BESIDE: int = 6
const ROW_ROOM_ABOVE_AND_BELOW: int = 5
const APPS_OWN_GAP_BETWEEN_ROWS: int = 10

const ROW_STATES: Array[String] = ["normal", "hover", "pressed"]

const CLOSE_FONT_SIZE: int = 16
const CLOSE_PAD: Vector2i = Vector2i(10, 4)


# The drawer: the style's surface, with its edge down the side that faces the screen.
static func drawer_box(style: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if style.is_apps_own and plain != null:
		return plain
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(style.surface, 1.0)
	box.border_color = style.edge
	box.border_width_left = DRAWER_EDGE_WIDTH
	box.set_content_margin_all(DRAWER_PAD)
	return box


# An item's row at rest: a card of the style, striped down its left in the colour of the item's class.
static func row_box(
	class_colour: Color, style: JourneyStyle, plain: StyleBoxFlat = null
) -> StyleBoxFlat:
	if style.is_apps_own and plain != null:
		return plain
	var box: StyleBoxFlat = StylePanel.button_box(
		stripe_colour(class_colour, style), style.surface_card, style
	)
	box.set_border_width_all(1)
	box.border_width_left = ROW_STRIPE_WIDTH
	var pad: Vector2i = row_pad(style)
	box.content_margin_left = pad.x
	box.content_margin_right = pad.x
	box.content_margin_top = pad.y
	box.content_margin_bottom = pad.y
	return box


# An item's row in each of ROW_STATES: at rest, under the pointer and pressed, with the style's button feel. The
# app's own look has one box for all three, since its rows have never answered the pointer.
static func row_boxes(
	class_colour: Color, style: JourneyStyle, plain: StyleBoxFlat = null
) -> Dictionary:
	if style.is_apps_own and plain != null:
		return {"normal": plain, "hover": plain, "pressed": plain}
	var stripe: Color = stripe_colour(class_colour, style)
	var resting: StyleBoxFlat = row_box(class_colour, style)
	var under_pointer: StyleBoxFlat = row_box(class_colour, style)
	under_pointer.bg_color = style.surface_card.lerp(stripe, StylePanel.BUTTON_HOVER_TINT)
	var pressed: StyleBoxFlat = row_box(class_colour, style)
	pressed.bg_color = style.surface_card.lerp(stripe, ROW_PRESSED_TINT)
	StylePanel.give_feel_to_boxes(resting, under_pointer, pressed, stripe, style)
	if style.buttons == JourneyStyle.BUTTONS_GHOST:
		_leave_only_the_stripe(resting, stripe)
	return {"normal": resting, "hover": under_pointer, "pressed": pressed}


# The colour of an item's class as its row's stripe shows it: readable against the card.
static func stripe_colour(class_colour: Color, style: JourneyStyle) -> Color:
	return JourneyStyle.readable_on(class_colour, style.surface_card, UITheme.MIN_UI_CONTRAST)


# Ghost leaves a button nothing but its words until the pointer comes. A row keeps its stripe as well, since the
# stripe is how an item's class is told at a glance (the owner's choice, 2026-11-18).
static func _leave_only_the_stripe(box: StyleBoxFlat, stripe: Color) -> void:
	box.border_color = stripe
	box.set_border_width_all(0)
	box.border_width_left = ROW_STRIPE_WIDTH


# The room a styled row's box keeps round its words.
static func row_pad(style: JourneyStyle) -> Vector2i:
	if style.frame in [JourneyStyle.FRAME_ORNATE, JourneyStyle.FRAME_RIVETED]:
		return ROW_PAD_ROUND_CORNER_PIECES
	return ROW_PAD


# The room the panel still has to add inside a row's box. The app's own box has none of its own; a styled box
# holds it all, so that a button feel can move the row's words by moving the box's margins.
static func room_inside_a_row(style: JourneyStyle) -> Vector2i:
	return ROW_PAD if style.is_apps_own else Vector2i.ZERO


# `colour`, which words on a row have at rest, as they should be on `box`: the same on the card's own surface,
# and otherwise made readable on whatever the box is filled with (a tint, the class colour under Invert, or the
# drawer showing through under Ghost).
static func words_on(colour: Color, box: StyleBoxFlat, style: JourneyStyle) -> Color:
	if style.is_apps_own or box.bg_color.is_equal_approx(style.surface_card):
		return colour
	var ground: Color = style.surface if box.bg_color.a == 0.0 else box.bg_color
	return JourneyStyle.readable_on(colour, ground, UITheme.MIN_TEXT_CONTRAST)


# Whether rows of `style` have lines of its frame drawn over them.
static func row_has_drawn_frame(style: JourneyStyle) -> bool:
	return not style.is_apps_own and StylePanel.has_drawn_frame(style.frame)


# Draws the lines of `style`'s frame over the row `card`. Call from its draw signal. A row with no box showing
# (Ghost, at rest) has no frame either. The style's picture is left to the drawer behind: a row is too small for it.
static func draw_row_frame(card: Control, style: JourneyStyle) -> void:
	var box: StyleBoxFlat = card.get_theme_stylebox("panel") as StyleBoxFlat
	if box != null and box.bg_color.a == 0.0:
		return
	StylePanel.draw_frame(card, style)


# The gap the list itself keeps between rows: the app's own, or none where each styled row brings its room.
static func gap_between_rows(style: JourneyStyle) -> int:
	return APPS_OWN_GAP_BETWEEN_ROWS if style.is_apps_own else 0


# `card` as it goes into the list: itself in the app's own look, and otherwise with room kept clear round it
# (ROW_ROOM_BESIDE). What comes back never takes the pointer from the card.
static func with_room_round_it(card: Control, style: JourneyStyle) -> Control:
	if style.is_apps_own:
		return card
	var room: MarginContainer = MarginContainer.new()
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room.add_theme_constant_override("margin_left", ROW_ROOM_BESIDE)
	room.add_theme_constant_override("margin_right", ROW_ROOM_BESIDE)
	room.add_theme_constant_override("margin_top", ROW_ROOM_ABOVE_AND_BELOW)
	room.add_theme_constant_override("margin_bottom", ROW_ROOM_ABOVE_AND_BELOW)
	room.add_child(card)
	return room


# The drawer's close button: plain, quiet words in the app's own look, and under a style a button of the style
# in its second colour (the lesser button's; the owner's choice, 2026-11-18), at the size and padding it has
# always had.
static func style_close_button(button: Button, style: JourneyStyle) -> void:
	UITheme.style_close_button(button)
	if style.is_apps_own:
		UITheme.style_button_quiet(button, CLOSE_PAD.x, CLOSE_PAD.y, CLOSE_FONT_SIZE)
		return
	StylePanel.style_button(button, style.second, style)
	button.add_theme_font_size_override("font_size", CLOSE_FONT_SIZE)
	StylePanel.give_button_padding(button, CLOSE_PAD.x, CLOSE_PAD.y)
