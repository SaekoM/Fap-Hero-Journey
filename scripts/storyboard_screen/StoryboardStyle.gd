class_name StoryboardStyle
extends RefCounted

# How a storyboard takes the journey's style (MiniGameStyle). MINIGAMES_DESIGN.md → "Journey style", step 2.
#
# With no style the storyboard is exactly as it has always been: a bar docked edge to edge along the bottom, with
# one line across its top. Under a style the bar floats, set in from the screen's edges, so the style's whole
# frame shows; SKIP and MAP become small panels in the style, so they read on any picture. The continue hint and
# the countdown are left alone: light text with a dark shadow is what keeps them readable over a photo.

# How far a styled bar is set in from the sides and the bottom of the screen.
const FLOATING_MARGIN: int = 24

const CORNER_BUTTON_FONT_SIZE: int = 11
const CORNER_BUTTON_PAD_X: int = 10
const CORNER_BUTTON_PAD_Y: int = 4
const CORNER_BUTTON_BORDER: int = 1


# How far the bar is set in from the screen's edges: not at all without a style.
static func bar_margin(is_styled: bool) -> int:
	return FLOATING_MARGIN if is_styled else 0


# The floating bar's surface and border in `style`. The bar's own inner margins hold its text, so the box adds none.
static func bar_box(style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	box.set_content_margin_all(0)
	return box


# The colour of the speaker's name on the bar: the style's accent, made readable on its surface.
static func speaker_colour(style: MiniGameStyle) -> Color:
	return style.text_colour(style.accent)


# Styles SKIP or MAP as a small panel in `style`, lettered and edged in `colour`.
static func style_corner_button(button: Button, colour: Color, style: MiniGameStyle) -> void:
	var resting: Color = style.surface_deep
	var hovered: Color = MiniGamePanel.button_hover_fill(colour, style)
	var edge: Color = MiniGameStyle.readable_on(colour, resting, UITheme.MIN_UI_CONTRAST)
	button.add_theme_font_size_override("font_size", CORNER_BUTTON_FONT_SIZE)
	button.add_theme_color_override(
		"font_color", MiniGameStyle.readable_on(colour, resting, UITheme.MIN_TEXT_CONTRAST)
	)
	button.add_theme_color_override(
		"font_hover_color",
		MiniGameStyle.readable_on(style.text, hovered, UITheme.MIN_TEXT_CONTRAST)
	)
	button.add_theme_color_override("font_pressed_color", UITheme.text_on(colour))
	button.add_theme_stylebox_override("normal", corner_button_box(edge, resting, style))
	button.add_theme_stylebox_override("hover", corner_button_box(edge, hovered, style))
	button.add_theme_stylebox_override("pressed", corner_button_box(edge, colour, style))
	button.add_theme_stylebox_override("focus", UITheme.focus_ring_style())


# One state of SKIP or MAP: a game's button box, made small enough for the corner of the screen.
static func corner_button_box(edge: Color, fill: Color, style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.button_box(edge, fill, style)
	box.set_border_width_all(CORNER_BUTTON_BORDER)
	box.content_margin_left = CORNER_BUTTON_PAD_X
	box.content_margin_right = CORNER_BUTTON_PAD_X
	box.content_margin_top = CORNER_BUTTON_PAD_Y
	box.content_margin_bottom = CORNER_BUTTON_PAD_Y
	return box
