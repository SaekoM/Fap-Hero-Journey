class_name StoryboardStyle
extends RefCounted

# How a storyboard takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Journey style", step 2.
#
# StoryboardScreen always draws through these rules. In the app's own look (JourneyStyle.is_apps_own) the
# storyboard's bar is docked edge to edge along the bottom, and fades up into the scene's picture instead of
# ending in a line. Under a style the bar floats, set in from the screen's edges, so the style's whole frame shows; SKIP
# and MAP become small panels in the style, so they read on any picture. The continue hint and the countdown are
# left alone: light text with a dark shadow is what keeps them readable over a photo.

# How far a styled bar is set in from the sides and the bottom of the screen.
const FLOATING_MARGIN: int = 24

const CORNER_BUTTON_FONT_SIZE: int = 11
const APPS_CORNER_BUTTON_FONT_SIZE: int = 12
const CORNER_BUTTON_PAD_X: int = 10
const CORNER_BUTTON_PAD_Y: int = 4
const CORNER_BUTTON_BORDER: int = 1

# The app's own SKIP and MAP sit on a dark plate, so they read on any picture; under the pointer the plate
# takes some of the button's own colour.
const APPS_CORNER_PLATE_ALPHA: float = 0.55
const APPS_SKIP_HOVER_FILL: float = 0.15
const APPS_MAP_HOVER_FILL: float = 0.28
# How far the app's own bar fades up into the picture above it.
const APPS_BAR_FADE_HEIGHT: int = 96


# How far the bar is set in from the screen's edges: a style's bar floats (the owner's choice), the app's own is
# docked.
static func bar_margin(style: JourneyStyle) -> int:
	return 0 if style.is_apps_own else FLOATING_MARGIN


# The bar's surface and border. The bar's own inner margins hold its text, so the box adds none.
static func bar_box(style: JourneyStyle) -> StyleBoxFlat:
	if style.is_apps_own:
		var docked: StyleBoxFlat = StyleBoxFlat.new()
		docked.bg_color = UITheme.BAR_BG
		docked.set_content_margin_all(0)
		return docked
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	box.set_content_margin_all(0)
	return box


# How tall the fade above the bar is: the app's own bar melts into the picture, a style's bar has a frame.
static func bar_fade_height(style: JourneyStyle) -> int:
	return APPS_BAR_FADE_HEIGHT if style.is_apps_own else 0


# The picture of that fade: nothing at the top, the bar's own colour where it meets the bar.
static func bar_fade_texture() -> GradientTexture2D:
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(UITheme.BAR_BG, 0.0))
	fade.set_color(1, UITheme.BAR_BG)
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.gradient = fade
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0)
	return texture


# The speaker's name is a heading: the style's typeface where it has one, the app's heading font in its own look.
static func letter_speaker(label: Label, style: JourneyStyle) -> void:
	label.add_theme_color_override("font_color", speaker_colour(style))
	if style.is_apps_own:
		label.add_theme_font_override("font", UITheme.heading_font())
	else:
		StyleFiles.give_heading_font(label, style)


# The colour of the speaker's name on the bar: the style's accent, made readable on its surface.
static func speaker_colour(style: JourneyStyle) -> Color:
	return style.accent_words(UITheme.CYAN)


# Styles SKIP: quiet, so it doesn't compete with the line being read, and brighter under the pointer.
static func style_skip_button(button: Button, style: JourneyStyle) -> void:
	if not style.is_apps_own:
		style_corner_button(button, style.text_dim, style)
		return
	var quiet: Color = UITheme.PURPLE_TEXT
	_style_apps_own_corner_button(button, quiet)
	button.add_theme_color_override("font_pressed_color", UITheme.BG)
	var hovered: StyleBoxFlat = _apps_own_corner_box(
		UITheme.WHITE_SOFT, UITheme.WHITE_SOFT, APPS_SKIP_HOVER_FILL
	)
	button.add_theme_stylebox_override("hover", hovered)
	var pressed: StyleBoxFlat = _apps_own_corner_box(quiet, quiet, 1.0)
	button.add_theme_stylebox_override("pressed", pressed)


# Styles MAP, beside SKIP.
static func style_map_button(button: Button, style: JourneyStyle) -> void:
	if not style.is_apps_own:
		style_corner_button(button, style.second, style)
		return
	var accent: Color = UITheme.PURPLE_BRIGHT
	_style_apps_own_corner_button(button, accent)
	button.add_theme_stylebox_override(
		"hover", _apps_own_corner_box(accent, accent, APPS_MAP_HOVER_FILL)
	)


# What the app's own SKIP and MAP share: lettered and edged in `colour`, on a dark plate.
static func _style_apps_own_corner_button(button: Button, colour: Color) -> void:
	button.add_theme_color_override("font_color", colour)
	button.add_theme_color_override("font_hover_color", UITheme.WHITE_SOFT)
	button.add_theme_font_size_override("font_size", APPS_CORNER_BUTTON_FONT_SIZE)
	button.add_theme_font_override("font", UITheme.button_font())
	button.add_theme_stylebox_override(
		"normal", _apps_own_corner_box(colour, UITheme.BG, APPS_CORNER_PLATE_ALPHA)
	)
	button.add_theme_stylebox_override("focus", UITheme.focus_ring_style())


# One state of the app's own SKIP or MAP: edged in `edge`, and filled with `fill` as strongly as `fill_alpha`.
static func _apps_own_corner_box(edge: Color, fill: Color, fill_alpha: float) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(fill, fill_alpha)
	box.border_color = edge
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
