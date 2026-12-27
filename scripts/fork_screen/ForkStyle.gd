class_name ForkStyle
extends RefCounted

# How a fork takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Journey style", step 3.
#
# ForkScreen always draws through these rules. In the app's own look (JourneyStyle.is_apps_own) the card the
# player is on has a heavy frame and the one solid button, and the others are quiet. Under a style:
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

# The app's own look.
const APPS_CARD_GROUND: Color = Color(0.055, 0.008, 0.086, 1.0)
const APPS_FADE_STRENGTH: float = 0.90
const APPS_BUTTON_PAD_X: int = 14
const APPS_BUTTON_PAD_Y: int = 10
const APPS_BUTTON_FONT_SIZE: int = 14
const APPS_MARKED_FRAME_WIDTH: int = 3
const APPS_BUTTON_PLATE_ALPHA: float = 0.55
const TAG_PAD_X: int = 9
const TAG_PAD_Y: int = 5


# Whether the title and the line under it sit on a panel of their own. Under a style they do (the owner's
# choice), so they can be read over any backdrop; the app's own stand straight on the screen.
static func has_a_header_panel(style: JourneyStyle) -> bool:
	return not style.is_apps_own


# Whether a card's picture is cut to the shape of its frame. The app's own card is a plain rectangle.
static func cuts_a_card_to_its_frame(style: JourneyStyle) -> bool:
	return not style.is_apps_own


# What a card is filled with behind its picture.
static func card_ground(style: JourneyStyle) -> Color:
	return style.apps_own_or(APPS_CARD_GROUND, style.surface_card)


# The header panel's surface and border.
static func header_box(style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	box.content_margin_left = HEADER_PAD_X
	box.content_margin_right = HEADER_PAD_X
	box.content_margin_top = HEADER_PAD_Y
	box.content_margin_bottom = HEADER_PAD_Y
	return box


# The fork's title on the header: the style's accent, made readable on its surface.
static func title_colour(style: JourneyStyle) -> Color:
	return style.text_colour(style.accent)


# What a card's words stand on: the style's surface, rising out of nothing over the choice's picture.
static func card_fade(style: JourneyStyle) -> Gradient:
	var ground: Color = style.apps_own_or(Color.BLACK, style.surface)
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(ground, 0.0))
	fade.set_color(1, Color(ground, APPS_FADE_STRENGTH if style.is_apps_own else FADE_STRENGTH))
	return fade


# The outline laid over a card: the style's frame, with nothing inside it. `is_marked` is the card the player is
# on, which the app's own look frames heavily; a style's frame is the same on every card.
static func card_frame_box(style: JourneyStyle, is_marked: bool = false) -> StyleBoxFlat:
	if style.is_apps_own:
		var plain: StyleBoxFlat = StyleBoxFlat.new()
		plain.draw_center = false
		plain.border_color = UITheme.PURPLE_BRIGHT if is_marked else UITheme.PURPLE_MID
		plain.set_border_width_all(APPS_MARKED_FRAME_WIDTH if is_marked else 1)
		return plain
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	box.draw_center = false
	box.set_content_margin_all(0)
	return box


# The small plate a card's round count sits on, so it reads over any picture.
static func tag_box(style: JourneyStyle) -> StyleBoxFlat:
	if not style.is_apps_own:
		return HudStyle.plate_box(style.edge, TAG_PAD_X, TAG_PAD_Y, style)
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(UITheme.BG, APPS_BUTTON_PLATE_ALPHA)
	box.border_color = UITheme.BORDER
	box.set_border_width_all(1)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	box.content_margin_left = TAG_PAD_X
	box.content_margin_right = TAG_PAD_X
	box.content_margin_top = TAG_PAD_Y
	box.content_margin_bottom = TAG_PAD_Y
	return box


# The shape a card's picture is cut to, so it never shows outside the frame's corners: the frame's own shape,
# solid and without its border.
static func card_mask_box(style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	box.bg_color = Color.WHITE
	box.set_border_width_all(0)
	box.set_content_margin_all(0)
	return box


# Styles a card's CHOOSE button, which may be disabled for a choice the player can't take. `is_marked` is the
# button of the card the player is on: the app's own look makes it the one solid button.
static func style_choose_button(
	button: Button, style: JourneyStyle, is_marked: bool = false
) -> void:
	if not style.is_apps_own:
		StylePanel.style_disableable_button(button, style.accent, style)
		return
	if button.disabled:
		_style_apps_own_button(button)
		return
	if is_marked:
		UITheme.style_button_primary(
			button, APPS_BUTTON_PAD_X, APPS_BUTTON_PAD_Y, APPS_BUTTON_FONT_SIZE
		)
		return
	# Left from the last time it was the marked one: dark letters meant for the solid button.
	button.remove_theme_color_override("font_focus_color")
	UITheme.style_button(
		button, UITheme.PURPLE_BRIGHT, APPS_BUTTON_PAD_X, APPS_BUTTON_PAD_Y, APPS_BUTTON_FONT_SIZE
	)
	button.add_theme_stylebox_override(
		"normal",
		UITheme.make_btn_style(
			UITheme.PURPLE_BRIGHT,
			Color(UITheme.BG, APPS_BUTTON_PLATE_ALPHA),
			APPS_BUTTON_PAD_X,
			APPS_BUTTON_PAD_Y
		)
	)


# Styles the MAP button in the corner.
static func style_map_button(button: Button, style: JourneyStyle) -> void:
	if style.is_apps_own:
		_style_apps_own_button(button)
		return
	StylePanel.style_button(button, style.second, style)


static func _style_apps_own_button(button: Button) -> void:
	UITheme.style_button_subtle(
		button, UITheme.PURPLE_BRIGHT, APPS_BUTTON_PAD_X, APPS_BUTTON_PAD_Y, APPS_BUTTON_FONT_SIZE
	)


# Styles a row of the list layout. A selected row is told by a tinted fill and a heavier edge in the accent,
# rather than the solid fill of a pressed button, so its words stay readable.
static func style_list_row(row: Button, style: JourneyStyle) -> void:
	if style.is_apps_own:
		_style_apps_own_list_row(row)
		return
	var accent: Color = JourneyStyle.readable_on(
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


static func _style_apps_own_list_row(row: Button) -> void:
	var idle: StyleBoxFlat = StyleBoxFlat.new()
	idle.bg_color = Color(UITheme.PURPLE_BRIGHT, 0.08)
	idle.border_color = Color(UITheme.PURPLE_MID, 0.8)
	idle.set_border_width_all(1)
	idle.set_corner_radius_all(UITheme.CORNER_RADIUS)
	var hover: StyleBoxFlat = idle.duplicate()
	hover.bg_color = Color(UITheme.PURPLE_BRIGHT, 0.18)
	var selected: StyleBoxFlat = idle.duplicate()
	selected.bg_color = Color(UITheme.PURPLE_BRIGHT, 0.3)
	selected.border_color = UITheme.PURPLE_BRIGHT
	selected.set_border_width_all(2)
	var focus: StyleBoxFlat = StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = UITheme.WHITE_SOFT
	focus.set_border_width_all(1)
	focus.set_corner_radius_all(UITheme.CORNER_RADIUS)
	row.add_theme_stylebox_override("normal", idle)
	row.add_theme_stylebox_override("hover", hover)
	row.add_theme_stylebox_override("pressed", selected)
	row.add_theme_stylebox_override("hover_pressed", selected)
	row.add_theme_stylebox_override("focus", focus)


# One state of a list row: the style's deep surface, moved `tint` of the way towards its accent.
static func row_box(edge: Color, tint: float, style: JourneyStyle) -> StyleBoxFlat:
	var accent: Color = Color(style.accent, 1.0)
	var box: StyleBoxFlat = StylePanel.button_box(
		edge, style.surface_deep.lerp(accent, tint), style
	)
	box.set_border_width_all(1)
	box.set_content_margin_all(0)
	return box
