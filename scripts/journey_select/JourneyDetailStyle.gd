class_name JourneyDetailStyle
extends RefCounted

# How a journey's detail page, in the journey list, takes that journey's style (JourneyStyle), so a player sees
# its look before they play it. MINIGAMES_DESIGN.md → "The journey's look on its detail page".
#
# The page's panel and the scoreboard beside it take the style's surface, frame and picture; the title takes its
# accent and typeface; the words and buttons are the style's. The list behind the page, its cards and the app's
# sounds stay the app's (the owner's choices). Colours that mean something are kept and only made readable: a
# difficulty, DELETE's red, a run that was completed or cut short.
#
# JourneySelect always draws the page through these rules. In the app's own look (JourneyStyle.is_apps_own) each
# gives back what the page has always had.

const APPS_BUTTON_PAD_X: int = 18
const APPS_BUTTON_PAD_Y: int = 12
const DIVIDER_ALPHA: float = 0.6


# The style the page is drawn in, given the stored style of the journey shown. It is the app's own for a player
# with journey styles off, and under HIGH CONTRAST, where the list has to read the same for every journey.
static func look_for(stored: Dictionary, styles_on: bool, colour_mode: String) -> JourneyStyle:
	var shown: Dictionary = StyleInEffect.shown_to_player(stored, styles_on)
	if colour_mode == UITheme.COLOUR_MODE_HIGH_CONTRAST:
		shown = {}
	return StyleInEffect.for_screen(shown)


# The page's panel, or the scoreboard's: the style's surface and frame, with the room `plain` (the app's own box
# for it) has.
static func panel_box(look: JourneyStyle, plain: StyleBoxFlat) -> StyleBoxFlat:
	return HudStyle.card_box(plain, look, false)


# A rule between two parts of the page.
static func divider_box(look: JourneyStyle, plain: StyleBoxFlat) -> StyleBoxFlat:
	if look.is_apps_own:
		return plain
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(look.edge, DIVIDER_ALPHA)
	return box


# Styles one of the page's buttons: lettered in `apps_own` in the app's own look, in `styled` under a style. The
# page's buttons are kept from one journey to the next, so a typeface the last journey gave one is taken away
# first.
static func style_button(
	button: Button, apps_own: Color, styled: Color, look: JourneyStyle
) -> void:
	button.remove_theme_font_override("font")
	if look.is_apps_own:
		UITheme.style_button(button, apps_own, APPS_BUTTON_PAD_X, APPS_BUTTON_PAD_Y)
		return
	StylePanel.style_button(button, styled, look)


# Gives a heading on the page the style's typeface, or takes away the one the last journey shown gave it.
static func give_heading_font(label: Control, look: JourneyStyle) -> void:
	label.remove_theme_font_override("font")
	StyleFiles.give_heading_font(label, look)
