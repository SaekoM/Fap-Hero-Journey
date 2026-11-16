class_name ForkStyle
extends RefCounted

# How a fork takes the journey's style (MiniGameStyle). MINIGAMES_DESIGN.md → "Journey style", step 3.
#
# With no style the fork is exactly as it has always been. Under a style:
#   the title and the line under it sit on a header panel in the style's frame, readable over any backdrop;
#   a card is cut to the frame's shape and edged in it, and the fade its words stand on is the style's surface;
#   a list row is a small panel of the style;
#   CHOOSE and MAP are the style's buttons.
# Colours that mean something (free, a cost, can't afford, the countdown's last seconds) stay the colour mode's,
# only made readable on the style's surface.

const HEADER_WIDTH: float = 620.0
const HEADER_PAD_X: int = 32
const HEADER_PAD_Y: int = 18

# The fade is nothing at the top of a card and nearly solid at the bottom, where the words are.
const FADE_STRENGTH: float = 0.94

const ROW_EDGE_ALPHA: float = 0.8
const ROW_HOVER_TINT: float = 0.18
const ROW_SELECTED_TINT: float = 0.34
const ROW_SELECTED_BORDER: int = 2


# The header panel's surface and border.
static func header_box(style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	box.content_margin_left = HEADER_PAD_X
	box.content_margin_right = HEADER_PAD_X
	box.content_margin_top = HEADER_PAD_Y
	box.content_margin_bottom = HEADER_PAD_Y
	return box


# The fork's title on the header: the style's accent, made readable on its surface.
static func title_colour(style: MiniGameStyle) -> Color:
	return style.text_colour(style.accent)


# What a card's words stand on: the style's surface, rising out of nothing over the choice's picture.
static func card_fade(style: MiniGameStyle) -> Gradient:
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(style.surface, 0.0))
	fade.set_color(1, Color(style.surface, FADE_STRENGTH))
	return fade


# The outline laid over a card: the style's frame, with nothing inside it.
static func card_frame_box(style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	box.draw_center = false
	box.set_content_margin_all(0)
	return box


# The shape a card's picture is cut to, so it never shows outside the frame's corners: the frame's own shape,
# solid and without its border.
static func card_mask_box(style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	box.bg_color = Color.WHITE
	box.set_border_width_all(0)
	box.set_content_margin_all(0)
	return box


# Styles a card's CHOOSE button, which may be disabled for a choice the player can't take.
static func style_choose_button(button: Button, style: MiniGameStyle) -> void:
	MiniGamePanel.style_disableable_button(button, style.accent, style)


# Styles a row of the list layout. A selected row is told by a tinted fill and a heavier edge in the accent,
# rather than the solid fill of a pressed button, so its words stay readable.
static func style_list_row(row: Button, style: MiniGameStyle) -> void:
	var accent: Color = MiniGameStyle.readable_on(
		style.accent, style.surface_deep, UITheme.MIN_UI_CONTRAST
	)
	var idle: StyleBoxFlat = row_box(Color(style.edge, ROW_EDGE_ALPHA), 0.0, style)
	var selected: StyleBoxFlat = row_box(accent, ROW_SELECTED_TINT, style)
	selected.set_border_width_all(ROW_SELECTED_BORDER)
	row.add_theme_stylebox_override("normal", idle)
	row.add_theme_stylebox_override(
		"hover", row_box(Color(style.edge, ROW_EDGE_ALPHA), ROW_HOVER_TINT, style)
	)
	row.add_theme_stylebox_override("pressed", selected)
	row.add_theme_stylebox_override("hover_pressed", selected)
	row.add_theme_stylebox_override("focus", UITheme.focus_ring_style())


# One state of a list row: the style's deep surface, moved `tint` of the way towards its accent.
static func row_box(edge: Color, tint: float, style: MiniGameStyle) -> StyleBoxFlat:
	var accent: Color = Color(style.accent, 1.0)
	var box: StyleBoxFlat = MiniGamePanel.button_box(
		edge, style.surface_deep.lerp(accent, tint), style
	)
	box.set_border_width_all(1)
	box.set_content_margin_all(0)
	return box
