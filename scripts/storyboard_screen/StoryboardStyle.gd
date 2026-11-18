class_name StoryboardStyle
extends RefCounted

# How a storyboard takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Journey style", step 2.
#
# StoryboardScreen always draws through these rules. In the app's own look (JourneyStyle.is_apps_own) the
# storyboard is exactly as it has always been: a bar docked edge to edge along the bottom, with one line across
# its top. Under a style the bar floats, set in from the screen's edges, so the style's whole frame shows; SKIP
# and MAP become small panels in the style, so they read on any picture. The continue hint and the countdown are
# left alone: light text with a dark shadow is what keeps them readable over a photo.

# How far a styled bar is set in from the sides and the bottom of the screen.
const FLOATING_MARGIN: int = 24

const CORNER_BUTTON_FONT_SIZE: int = 11
const CORNER_BUTTON_PAD_X: int = 10
const CORNER_BUTTON_PAD_Y: int = 4
const CORNER_BUTTON_BORDER: int = 1

# The app's own SKIP and MAP: a faint fill that deepens under the pointer.
const APPS_SKIP_FILL: float = 0.08
const APPS_SKIP_HOVER_FILL: float = 0.15
const APPS_MAP_FILL: float = 0.10
const APPS_MAP_HOVER_FILL: float = 0.28
const APPS_BAR_TOP_LINE: int = 2


# How far the bar is set in from the screen's edges: a style's bar floats (the owner's choice), the app's own is
# docked.
static func bar_margin(style: JourneyStyle) -> int:
	return 0 if style.is_apps_own else FLOATING_MARGIN


# The bar's surface and border. The bar's own inner margins hold its text, so the box adds none.
static func bar_box(style: JourneyStyle) -> StyleBoxFlat:
	if style.is_apps_own:
		var docked: StyleBoxFlat = StyleBoxFlat.new()
		docked.bg_color = UITheme.BAR_BG
		docked.border_color = UITheme.CYAN
		docked.border_width_top = APPS_BAR_TOP_LINE
		docked.set_content_margin_all(0)
		return docked
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	box.set_content_margin_all(0)
	return box


# The colour of the speaker's name on the bar: the style's accent, made readable on its surface.
static func speaker_colour(style: JourneyStyle) -> Color:
	return style.accent_words(UITheme.CYAN)


# Styles SKIP: quiet, so it doesn't compete with the line being read, and brighter under the pointer.
static func style_skip_button(button: Button, style: JourneyStyle) -> void:
	if not style.is_apps_own:
		style_corner_button(button, style.text_dim, style)
		return
	var quiet: Color = UITheme.DARK_TEXT
	_style_apps_own_corner_button(button, quiet, APPS_SKIP_FILL)
	button.add_theme_color_override("font_pressed_color", UITheme.BG)
	var hovered: StyleBoxFlat = _apps_own_corner_box(UITheme.WHITE_SOFT, APPS_SKIP_HOVER_FILL)
	button.add_theme_stylebox_override("hover", hovered)
	var pressed: StyleBoxFlat = _apps_own_corner_box(quiet, 1.0)
	button.add_theme_stylebox_override("pressed", pressed)


# Styles MAP, beside SKIP.
static func style_map_button(button: Button, style: JourneyStyle) -> void:
	if not style.is_apps_own:
		style_corner_button(button, style.second, style)
		return
	var accent: Color = UITheme.PURPLE_BRIGHT
	_style_apps_own_corner_button(button, accent, APPS_MAP_FILL)
	button.add_theme_stylebox_override("hover", _apps_own_corner_box(accent, APPS_MAP_HOVER_FILL))


# What the app's own SKIP and MAP share: lettered and edged in `colour` over a faint fill of it.
static func _style_apps_own_corner_button(button: Button, colour: Color, fill: float) -> void:
	button.add_theme_color_override("font_color", colour)
	button.add_theme_color_override("font_hover_color", UITheme.WHITE_SOFT)
	button.add_theme_font_size_override("font_size", CORNER_BUTTON_FONT_SIZE)
	button.add_theme_stylebox_override("normal", _apps_own_corner_box(colour, fill))
	button.add_theme_stylebox_override("focus", UITheme.focus_ring_style())


# One state of the app's own SKIP or MAP: edged in `colour`, and filled with it as strongly as `fill`.
static func _apps_own_corner_box(colour: Color, fill: float) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(colour.r, colour.g, colour.b, fill)
	box.border_color = colour
	box.set_border_width_all(CORNER_BUTTON_BORDER)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	box.content_margin_left = CORNER_BUTTON_PAD_X
	box.content_margin_right = CORNER_BUTTON_PAD_X
	box.content_margin_top = CORNER_BUTTON_PAD_Y
	box.content_margin_bottom = CORNER_BUTTON_PAD_Y
	return box


# Styles SKIP or MAP as a small panel in `style`, lettered and edged in `colour`.
static func style_corner_button(button: Button, colour: Color, style: JourneyStyle) -> void:
	var resting: Color = style.surface_deep
	var hovered: Color = StylePanel.button_hover_fill(colour, style)
	var edge: Color = JourneyStyle.readable_on(colour, resting, UITheme.MIN_UI_CONTRAST)
	button.add_theme_font_size_override("font_size", CORNER_BUTTON_FONT_SIZE)
	StyleFiles.give_heading_font(button, style)
	button.add_theme_color_override(
		"font_color", JourneyStyle.readable_on(colour, resting, UITheme.MIN_TEXT_CONTRAST)
	)
	button.add_theme_color_override(
		"font_hover_color", JourneyStyle.readable_on(style.text, hovered, UITheme.MIN_TEXT_CONTRAST)
	)
	button.add_theme_color_override("font_pressed_color", UITheme.text_on(colour))
	button.add_theme_stylebox_override("normal", corner_button_box(edge, resting, style))
	button.add_theme_stylebox_override("hover", corner_button_box(edge, hovered, style))
	button.add_theme_stylebox_override("pressed", corner_button_box(edge, colour, style))
	button.add_theme_stylebox_override("focus", UITheme.focus_ring_style())
	StylePanel.give_feel(button, colour, style)


# One state of SKIP or MAP: a game's button box, made small enough for the corner of the screen.
static func corner_button_box(edge: Color, fill: Color, style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StylePanel.button_box(edge, fill, style)
	box.set_border_width_all(CORNER_BUTTON_BORDER)
	box.content_margin_left = CORNER_BUTTON_PAD_X
	box.content_margin_right = CORNER_BUTTON_PAD_X
	box.content_margin_top = CORNER_BUTTON_PAD_Y
	box.content_margin_bottom = CORNER_BUTTON_PAD_Y
	return box
