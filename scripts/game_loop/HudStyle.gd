class_name HudStyle
extends RefCounted

# How the round's own display takes the journey's style (MiniGameStyle). MINIGAMES_DESIGN.md → "Journey style",
# step 5.
#
# The HUD bar stays docked edge to edge under the video, so it takes the style's colours but no frame (the
# owner's choice: it is on screen the whole round). What floats over the video (effect chips, toasts, the pops that
# report a gain) becomes a small plate of the style, so it reads on any frame of any video. Colours that mean
# something keep their meaning, and are only made readable where they sit: coins, a gain or a loss, a buff or a
# curse, the boss's red.

const BAR_PAD_X: int = 20
const BAR_PAD_Y: int = 14
const BAR_EDGE_WIDTH: int = 1
const BAR_BUTTON_PAD_X: int = 14
const BAR_BUTTON_PAD_Y: int = 8
const BAR_BUTTON_FONT_SIZE: int = 13

# A plate over the video is nearly solid: the video moves behind it.
const PLATE_ALPHA: float = 0.92
const CHIP_PAD_X: int = 10
const CHIP_PAD_Y: int = 4
const TOAST_PAD_X: int = 20
const TOAST_PAD_Y: int = 8
const POP_PAD: int = 10
const POP_BORDER: int = 2


# The HUD bar: the style's surface, with its edge along the top, where it meets the video.
static func bar_box(style: MiniGameStyle) -> StyleBoxFlat:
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
static func on_bar(colour: Color, style: MiniGameStyle) -> Color:
	return style.text_colour(colour)


# A colour for words or an edge on a plate over the video: `colour` made readable on the style's deep surface.
static func on_plate(colour: Color, style: MiniGameStyle) -> Color:
	return MiniGameStyle.readable_on(colour, style.surface_deep, UITheme.MIN_TEXT_CONTRAST)


# The round's progress: a track set into the bar, and its fill in the accent.
static func progress_track_box(style: MiniGameStyle) -> StyleBoxFlat:
	return _progress_box(style.surface_deep, style)


static func progress_fill_box(style: MiniGameStyle) -> StyleBoxFlat:
	return _progress_box(
		MiniGameStyle.readable_on(style.accent, style.surface_deep, UITheme.MIN_UI_CONTRAST), style
	)


static func _progress_box(colour: Color, style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = colour
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	MiniGamePanel.give_button_corners(box, style)
	return box


# Styles one of the HUD bar's buttons, at the bar's own smaller size.
static func style_bar_button(button: Button, colour: Color, style: MiniGameStyle) -> void:
	MiniGamePanel.style_disableable_button(button, colour, style)
	button.add_theme_font_size_override("font_size", BAR_BUTTON_FONT_SIZE)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var box: StyleBoxFlat = button.get_theme_stylebox(state) as StyleBoxFlat
		box.content_margin_left = BAR_BUTTON_PAD_X
		box.content_margin_right = BAR_BUTTON_PAD_X
		box.content_margin_top = BAR_BUTTON_PAD_Y
		box.content_margin_bottom = BAR_BUTTON_PAD_Y


# A card shown over the video, in the style's surface and frame, with the room `plain` (the app's own box for
# it) has. An edge whose colour means something is kept.
static func card_box(
	plain: StyleBoxFlat, style: MiniGameStyle, keeps_its_edge: bool
) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	box.content_margin_left = plain.content_margin_left
	box.content_margin_right = plain.content_margin_right
	box.content_margin_top = plain.content_margin_top
	box.content_margin_bottom = plain.content_margin_bottom
	if keeps_its_edge:
		box.border_color = plain.border_color
	return box


# What a word in the app's `plain` colour becomes on a card of `style`. The app's white is the style's text and
# its greys the dim text; its decorative accents are the style's accent; anything else means something (success,
# a curse, the boss's red) and is kept, only made readable on the surface.
static func word_colour(plain: Color, style: MiniGameStyle) -> Color:
	if _is_one_of(plain, [UITheme.WHITE_SOFT]):
		return style.text
	if _is_one_of(plain, [UITheme.DARK_TEXT, UITheme.TEXT_HINT, UITheme.PURPLE_TEXT]):
		return style.text_dim
	if _is_one_of(plain, [UITheme.MAGENTA, UITheme.PURPLE_BRIGHT, UITheme.CYAN]):
		return style.text_colour(style.accent)
	return style.text_colour(plain)


# Recolours every label under `card` for `style` (word_colour). For a card whose words were coloured as the app's
# own while it was built.
static func recolour_words(card: Node, style: MiniGameStyle) -> void:
	if not is_instance_valid(card):
		return
	for found: Node in card.find_children("*", "Label", true, false):
		var label: Label = found as Label
		if label.has_theme_color_override("font_color"):
			var plain: Color = label.get_theme_color("font_color")
			label.add_theme_color_override("font_color", word_colour(plain, style))


static func _is_one_of(colour: Color, candidates: Array) -> bool:
	for candidate: Color in candidates:
		if colour.is_equal_approx(candidate):
			return true
	return false


# A small plate over the video, edged in `edge`: an effect's chip, a toast, a pop.
static func plate_box(edge: Color, pad_x: int, pad_y: int, style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.button_box(
		on_plate(edge, style), Color(style.surface_deep, PLATE_ALPHA), style
	)
	box.set_border_width_all(1)
	box.content_margin_left = pad_x
	box.content_margin_right = pad_x
	box.content_margin_top = pad_y
	box.content_margin_bottom = pad_y
	return box


# An active effect's chip, edged and lettered in the colour that says what kind of effect it is.
static func chip_box(meaning: Color, style: MiniGameStyle) -> StyleBoxFlat:
	return plate_box(meaning, CHIP_PAD_X, CHIP_PAD_Y, style)


# A toast across the top of the screen, edged in the style's accent.
static func toast_box(style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = plate_box(style.accent, TOAST_PAD_X, TOAST_PAD_Y, style)
	box.set_border_width_all(POP_BORDER)
	return box


# A pop that reports a gain or a loss, edged in the colour of what happened.
static func pop_box(what_happened: Color, style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = plate_box(what_happened, POP_PAD, POP_PAD, style)
	box.set_border_width_all(POP_BORDER)
	return box
