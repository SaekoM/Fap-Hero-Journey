class_name HudStyle
extends RefCounted

# How the round's own display takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Journey style",
# step 5.
#
# The HUD bar stays docked edge to edge under the video, so it takes the style's colours but no frame (the
# owner's choice: it is on screen the whole round). What floats over the video (effect chips, toasts, the pops that
# report a gain) becomes a small plate of the style, so it reads on any frame of any video. Colours that mean
# something keep their meaning, and are only made readable where they sit: coins, a gain or a loss, a buff or a
# curse, the boss's red.
#
# GameLoop always draws through these. Each takes `plain`, the box the app's own look has always used there, and
# gives it back for the app's own look (JourneyStyle.is_apps_own); a preview with no `plain` to give is drawn by
# the style's rule in the app's palette.

const BAR_PAD_X: int = 20
const BAR_PAD_Y: int = 10
const BAR_EDGE_WIDTH: int = 1
const BAR_BUTTON_PAD_X: int = 14
const BAR_BUTTON_PAD_Y: int = 8
const BAR_BUTTON_FONT_SIZE: int = 13
const BAR_FIGURE_FONT_SIZE: int = 15
const BAR_ROUND_FONT_SIZE: int = 14

# A plate over the video is nearly solid: the video moves behind it.
const PLATE_ALPHA: float = 0.92
const CHIP_PAD_X: int = 10
const CHIP_PAD_Y: int = 4
const TOAST_PAD_X: int = 20
const TOAST_PAD_Y: int = 8
const POP_PAD: int = 10
const POP_BORDER: int = 2


# The HUD bar: the style's surface, with its edge along the top, where it meets the video.
static func bar_box(style: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(style.surface, 1.0)
	box.border_color = style.edge
	box.border_width_top = BAR_EDGE_WIDTH
	box.content_margin_left = BAR_PAD_X
	box.content_margin_right = BAR_PAD_X
	box.content_margin_top = BAR_PAD_Y
	box.content_margin_bottom = BAR_PAD_Y
	return box


# A colour for words on the HUD bar: `colour` made readable on the style's surface.
static func on_bar(colour: Color, style: JourneyStyle) -> Color:
	return style.meaning_words(colour)


# A colour for words or an edge on a plate over the video: `colour` made readable on the style's deep surface.
static func on_plate(colour: Color, style: JourneyStyle) -> Color:
	if style.is_apps_own:
		return colour
	return JourneyStyle.readable_on(colour, style.surface_deep, UITheme.MIN_TEXT_CONTRAST)


# Whether a rule hands back `plain`, the app's own box: under the app's own look, where it was given one.
static func _keeps(plain: StyleBoxFlat, style: JourneyStyle) -> bool:
	return style.is_apps_own and plain != null


# The round's progress: a track set into the bar, and its fill in the accent.
static func progress_track_box(style: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	return _progress_box(style.surface_deep, style)


static func progress_fill_box(style: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	return _progress_box(
		JourneyStyle.readable_on(style.accent, style.surface_deep, UITheme.MIN_UI_CONTRAST), style
	)


static func _progress_box(colour: Color, style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = colour
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	StylePanel.give_button_corners(box, style)
	return box


# Styles one of the HUD bar's buttons, at the bar's own smaller size. The app's own look letters each in a
# colour of its own, `apps_own`; a style has its accent and its lesser accent to share between them, `colour`.
static func style_bar_button(
	button: Button, colour: Color, style: JourneyStyle, apps_own: Variant = null
) -> void:
	if style.is_apps_own and apps_own != null:
		UITheme.style_button_subtle(button, apps_own, BAR_BUTTON_PAD_X, BAR_BUTTON_PAD_Y, 13, true)
		button.add_theme_font_override("font", UITheme.button_font())
		return
	StylePanel.style_disableable_button(button, colour, style)
	button.add_theme_font_size_override("font_size", BAR_BUTTON_FONT_SIZE)
	# The bar's own smaller padding, laid over whatever the style's button feel moved.
	StylePanel.give_button_padding(button, BAR_BUTTON_PAD_X, BAR_BUTTON_PAD_Y)


# The HUD bar's way out (MENU): words only under the app's own look, so it is the one button of lesser rank.
# A style has already made its ways out quieter, through its lesser accent.
static func style_bar_leave_button(button: Button, style: JourneyStyle) -> void:
	if not style.is_apps_own:
		style_bar_button(button, style.second, style)
		return
	UITheme.style_button_quiet(button, BAR_BUTTON_PAD_X, BAR_BUTTON_PAD_Y, BAR_BUTTON_FONT_SIZE)


# A number on the HUD bar that changes as the round runs (coins, score, timer). The app's own look letters
# it in the heading font with digits of one width; a style keeps the app's font, as for any figure that counts.
static func letter_bar_figure(label: Label, style: JourneyStyle) -> void:
	label.add_theme_font_size_override("font_size", BAR_FIGURE_FONT_SIZE)
	if style.is_apps_own:
		label.add_theme_font_override("font", BrandFont.figures())
	else:
		label.remove_theme_font_override("font")


# A card shown over the video, in the style's surface and frame, with the room `plain` (the app's own box for
# it) has. An edge whose colour means something is kept.
static func card_box(
	plain: StyleBoxFlat, style: JourneyStyle, keeps_its_edge: bool
) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	box.content_margin_left = plain.content_margin_left
	box.content_margin_right = plain.content_margin_right
	box.content_margin_top = plain.content_margin_top
	box.content_margin_bottom = plain.content_margin_bottom
	if keeps_its_edge:
		box.border_color = plain.border_color
	return box


# Styles a button on a card or over the video, lettered and edged in `colour`, with the room the app's own look
# gives it there.
static func style_card_button(
	button: Button, colour: Color, style: JourneyStyle, pad_x: int = 16, pad_y: int = 10
) -> void:
	if style.is_apps_own:
		UITheme.style_button(button, colour, pad_x, pad_y)
		return
	StylePanel.style_button(button, colour, style)


# A heading on a card or a screen: lettered in `colour`, which the caller has already taken from the style, and in
# the style's typeface where it has one. The app's own look letters it in the app's heading font. A figure that
# counts up is not a heading and stays in the app's font.
static func make_heading(label: Label, colour: Color, style: JourneyStyle) -> void:
	label.add_theme_color_override("font_color", colour)
	if style.is_apps_own:
		label.add_theme_font_override("font", UITheme.heading_font())
		return
	StyleFiles.give_heading_font(label, style)


# A small plate over the video, edged in `edge`: an effect's chip, a toast, a pop.
static func plate_box(edge: Color, pad_x: int, pad_y: int, style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StylePanel.button_box(
		on_plate(edge, style), Color(style.surface_deep, PLATE_ALPHA), style
	)
	box.set_border_width_all(1)
	box.content_margin_left = pad_x
	box.content_margin_right = pad_x
	box.content_margin_top = pad_y
	box.content_margin_bottom = pad_y
	return box


# An active effect's chip, edged and lettered in the colour that says what kind of effect it is.
static func chip_box(
	meaning: Color, style: JourneyStyle, plain: StyleBoxFlat = null
) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	return plate_box(meaning, CHIP_PAD_X, CHIP_PAD_Y, style)


# A toast across the top of the screen, edged in the style's accent.
static func toast_box(style: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = plate_box(style.accent, TOAST_PAD_X, TOAST_PAD_Y, style)
	box.set_border_width_all(POP_BORDER)
	return box


# A pop that reports a gain or a loss, edged in the colour of what happened.
static func pop_box(
	what_happened: Color, style: JourneyStyle, plain: StyleBoxFlat = null
) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = plate_box(what_happened, POP_PAD, POP_PAD, style)
	box.set_border_width_all(POP_BORDER)
	return box
