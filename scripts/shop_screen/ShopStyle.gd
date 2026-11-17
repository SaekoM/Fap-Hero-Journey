class_name ShopStyle
extends RefCounted

# How a shop takes the journey's style (MiniGameStyle). MINIGAMES_DESIGN.md → "Journey style", step 4.
#
# ShopScreen always draws through these rules. Under a style its panel, its cards, its coin badge, its buttons and
# its "added to inventory" banner are the style's. Colours that mean something stay the colour mode's, only made
# readable on the style's surfaces: coins, OWNED, INSUFFICIENT and the banner's success. In the app's own look
# (MiniGameStyle.is_apps_own) each rule gives back `plain`, the box the shop has always had, so that look is
# exactly as it was; a preview with no `plain` to give is drawn by the style's rule in the app's palette.

const PANEL_PAD_X: int = 28
const PANEL_PAD_Y: int = 22
const BADGE_PAD_X: int = 14
const BADGE_PAD_Y: int = 6
const TOAST_PAD: int = 12
const TOAST_BORDER: int = 2


# The shop's panel: the style's surface, border and frame.
static func panel_box(style: MiniGameStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	box.content_margin_left = PANEL_PAD_X
	box.content_margin_right = PANEL_PAD_X
	box.content_margin_top = PANEL_PAD_Y
	box.content_margin_bottom = PANEL_PAD_Y
	return box


# An item's card: a smaller panel of the style laid on the shop's. One the player owns sits deeper and is edged
# in the colour that means owned.
static func card_box(style: MiniGameStyle, owned: bool, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	box.set_content_margin_all(0)
	box.bg_color = style.surface_deep if owned else style.surface_card
	if owned:
		box.border_color = on_deep(UITheme.TOXIC_GREEN, style)
	return box


# The badge the coin balance sits in, edged in the colour of coins.
static func coin_badge_box(style: MiniGameStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = MiniGamePanel.button_box(
		on_deep(UITheme.COIN, style), style.surface_deep, style
	)
	box.set_border_width_all(1)
	box.content_margin_left = BADGE_PAD_X
	box.content_margin_right = BADGE_PAD_X
	box.content_margin_top = BADGE_PAD_Y
	box.content_margin_bottom = BADGE_PAD_Y
	return box


# The banner that says an item was added to the inventory, edged in the colour that means success.
static func toast_box(style: MiniGameStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if _keeps(plain, style):
		return plain
	var box: StyleBoxFlat = MiniGamePanel.button_box(
		on_deep(UITheme.SUCCESS, style), style.surface_deep, style
	)
	box.set_border_width_all(TOAST_BORDER)
	box.set_content_margin_all(TOAST_PAD)
	return box


# `colour` made readable on the style's deep surface: what a button, the coin badge and the banner are filled with.
static func on_deep(colour: Color, style: MiniGameStyle) -> Color:
	if style.is_apps_own:
		return colour
	return MiniGameStyle.readable_on(colour, style.surface_deep, UITheme.MIN_TEXT_CONTRAST)


# Styles one of the shop's buttons: lettered in `apps_own` in the app's own look, in `styled` under a style. One
# that can be disabled (BUY) is given a look for that too.
static func style_button(
	button: Button,
	apps_own: Color,
	styled: Color,
	style: MiniGameStyle,
	can_be_disabled: bool = true
) -> void:
	if style.is_apps_own:
		UITheme.style_button_subtle(button, apps_own)
	elif can_be_disabled:
		MiniGamePanel.style_disableable_button(button, styled, style)
	else:
		MiniGamePanel.style_button(button, styled, style)


# Whether a rule hands back `plain`, the app's own box: in the app's own look, where it was given one.
static func _keeps(plain: StyleBoxFlat, style: MiniGameStyle) -> bool:
	return style.is_apps_own and plain != null
