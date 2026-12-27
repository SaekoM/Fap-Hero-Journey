class_name ShopStyle
extends RefCounted

# How a shop takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Journey style", step 4.
#
# ShopScreen always draws through these rules. Under a style its panel, its cards, its coin badge, its buttons and
# its "added to inventory" banner are the style's. Colours that mean something stay the colour mode's, only made
# readable on the style's surfaces: coins, OWNED and the banner's success.
#
# The shop has two layouts (JourneyStyle.fills_the_page). A whole page has a header across the top and a footer
# that holds CONTINUE, with the stock between them; the app's own look is always one. A framed panel holds it
# all in the middle of the screen, inside the style's frame. In the app's own look each box rule gives back
# `plain`, the app's own box, and a preview with no `plain` to give is drawn by the style's rule in the app's
# palette.

const PANEL_PAD_X: int = 28
const PANEL_PAD_Y: int = 22
const BADGE_PAD_X: int = 14
const BADGE_PAD_Y: int = 6
const TOAST_PAD: int = 12
const TOAST_BORDER: int = 2
const CHIP_PAD_X: int = 8
const CHIP_PAD_Y: int = 3
const PAGE_PAD_X: int = 28
const PAGE_PAD_Y: int = 22
const FOOTER_PAD_Y: int = 12
const STRIP_LINE_WIDTH: int = 1
const CHIP_FILL_ALPHA: float = 0.5
# How much of itself a card the player can't afford keeps: it steps back, and its button says how much is missing.
const OUT_OF_REACH_ALPHA: float = 0.6


# Whether the shop is a whole page or a framed panel in the middle of the screen.
static func fills_the_page(style: JourneyStyle) -> bool:
	return style.fills_the_page()


# What a style's page stands on where its place has no picture: the style's deep surface, which its cards and
# strips are made to be laid on.
static func page_ground(style: JourneyStyle) -> Color:
	return Color(style.surface_deep, 1.0)


# The page's header: the one every app screen has, or under a style a strip of its surface over a line of its
# edge.
static func header_box(style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = UITheme.header_box()
	if not style.is_apps_own:
		box = _strip_box(style)
		box.border_width_bottom = STRIP_LINE_WIDTH
	box.content_margin_left = PAGE_PAD_X
	box.content_margin_right = PAGE_PAD_X
	return box


# A strip of the style's surface across the page, edged by the caller on the side that faces the stock. It is
# the surface itself, so the style's words are as readable on it as on a panel.
static func _strip_box(style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(style.surface, 1.0)
	box.border_color = style.edge
	return box


# The page's footer: the bar's colour under a line, with room for CONTINUE. Under a style, a strip of its
# surface under a line of its edge.
static func footer_box(style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = UITheme.BAR_BG
	box.border_color = UITheme.BORDER
	if not style.is_apps_own:
		box = _strip_box(style)
	box.border_width_top = STRIP_LINE_WIDTH
	box.content_margin_left = PAGE_PAD_X
	box.content_margin_right = PAGE_PAD_X
	box.content_margin_top = FOOTER_PAD_Y
	box.content_margin_bottom = FOOTER_PAD_Y
	return box


# The small plate an item's category sits on, on a page's card: the app's own, or the style's deep surface
# inside its edge, with its frame's corners.
static func chip_box(style: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(UITheme.PURPLE_DARK, 0.5)
	box.border_color = UITheme.BORDER
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	if not style.is_apps_own:
		box = StylePanel.button_box(style.edge, Color(style.surface_deep, CHIP_FILL_ALPHA), style)
	box.set_border_width_all(1)
	box.content_margin_left = CHIP_PAD_X
	box.content_margin_right = CHIP_PAD_X
	box.content_margin_top = CHIP_PAD_Y
	box.content_margin_bottom = CHIP_PAD_Y
	return box


# Styles CONTINUE: the app's one solid button on its own page, the style's accent under a style.
static func style_continue_button(button: Button, style: JourneyStyle) -> void:
	if style.is_apps_own:
		UITheme.style_button_primary(button, 28, 12, 15)
		return
	StylePanel.style_button(button, style.accent, style)


# The shop's panel: the style's surface, border and frame.
static func panel_box(style: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	box.content_margin_left = PANEL_PAD_X
	box.content_margin_right = PANEL_PAD_X
	box.content_margin_top = PANEL_PAD_Y
	box.content_margin_bottom = PANEL_PAD_Y
	return box


# An item's card: a smaller panel of the style laid on the shop's. One the player owns sits deeper and is edged
# in the colour that means owned.
static func card_box(style: JourneyStyle, owned: bool, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	box.set_content_margin_all(0)
	box.bg_color = style.surface_deep if owned else style.surface_card
	if owned:
		box.border_color = on_deep(UITheme.TOXIC_GREEN, style)
	return box


# The badge the coin balance sits in, edged in the colour of coins.
static func coin_badge_box(style: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = StylePanel.button_box(
		on_deep(UITheme.COIN, style), style.surface_deep, style
	)
	box.set_border_width_all(1)
	box.content_margin_left = BADGE_PAD_X
	box.content_margin_right = BADGE_PAD_X
	box.content_margin_top = BADGE_PAD_Y
	box.content_margin_bottom = BADGE_PAD_Y
	return box


# The banner that says an item was added to the inventory, edged in the colour that means success.
static func toast_box(style: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = StylePanel.button_box(
		on_deep(UITheme.SUCCESS, style), style.surface_deep, style
	)
	box.set_border_width_all(TOAST_BORDER)
	box.set_content_margin_all(TOAST_PAD)
	return box


# `colour` made readable on the style's deep surface: what a button, the coin badge and the banner are filled with.
static func on_deep(colour: Color, style: JourneyStyle) -> Color:
	if style.is_apps_own:
		return colour
	return JourneyStyle.readable_on(colour, style.surface_deep, UITheme.MIN_TEXT_CONTRAST)


# Styles one of the shop's buttons: lettered in `apps_own` in the app's own look, in `styled` under a style. One
# that can be disabled (BUY) is given a look for that too.
static func style_button(
	button: Button,
	apps_own: Color,
	styled: Color,
	style: JourneyStyle,
	can_be_disabled: bool = true
) -> void:
	if style.is_apps_own:
		UITheme.style_button_subtle(button, apps_own)
		button.add_theme_font_override("font", UITheme.button_font())
	elif can_be_disabled:
		StylePanel.style_disableable_button(button, styled, style)
	else:
		StylePanel.style_button(button, styled, style)


# Whether a rule hands back `plain`, the app's own box: in the app's own look, where it was given one.
static func _keeps(plain: StyleBoxFlat, style: JourneyStyle) -> bool:
	return style.is_apps_own and plain != null
