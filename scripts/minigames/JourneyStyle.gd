class_name JourneyStyle
extends RefCounted

# Which style is in effect for the player, inside the journey they are playing. A journey's style (MiniGameStyle) is
# the creator's; whether it shows is the player's, by OPTIONS → ACCESSIBILITY → JOURNEY STYLES. With that off, every
# journey looks and sounds as the app does, and so does a mini-game with a style of its own.
# MINIGAMES_DESIGN.md → "Journey style".


# The stored style of the journey being played, or {} with the player's journey styles off.
static func in_effect() -> Dictionary:
	return shown_to_player(
		GameState.Journey.get("journey_style", {}), SettingsService.get_journey_styles()
	)


# The style the player's mini-game `definition` draws and sounds with, in a journey whose style is `journey_style`.
static func for_game(journey_style: Dictionary, definition: Dictionary) -> MiniGameStyle:
	var styles_on: bool = SettingsService.get_journey_styles()
	return MiniGameStyle.resolve(
		shown_to_player(journey_style, styles_on),
		game_shown_to_player(definition, styles_on),
		UITheme.colour_mode
	)


# The style a screen of the journey draws with, when `shown_style` is what in_effect() gave: the journey's, or the
# app's own for {}. Screens have no accent of their own, so it is the palette's.
static func for_screen(shown_style: Dictionary) -> MiniGameStyle:
	return MiniGameStyle.resolve(shown_style, {}, UITheme.colour_mode)


# Whether `shown_style` gives a screen a look other than the app's own. Without one a screen is left exactly as it
# was before styles; a rendition that picks the app's own over a styled parent counts as without.
static func brings_a_look(shown_style: Dictionary) -> bool:
	var style: Dictionary = MiniGameStyle.normalize(shown_style)
	return not style.is_empty() and style["preset"] != MiniGameStyle.PRESET_APP


# `journey_style` as a player sees it: itself, or no style at all with their journey styles off.
static func shown_to_player(journey_style: Dictionary, styles_on: bool) -> Dictionary:
	return MiniGameStyle.normalize(journey_style) if styles_on else {}


# `definition` as a player sees it: itself, or without its own style and accent colour with their journey styles
# off.
static func game_shown_to_player(definition: Dictionary, styles_on: bool) -> Dictionary:
	if styles_on:
		return definition
	var plain: Dictionary = definition.duplicate()
	plain.erase("style")
	plain.erase("accent_color")
	return plain
