class_name JourneyStyle
extends RefCounted

# Which style is in effect for the player, inside the journey they are playing. A journey's style (MiniGameStyle) is
# the creator's, and a place in it may have a look of its own; whether any of it shows is the player's, by
# OPTIONS → ACCESSIBILITY → JOURNEY STYLES. With that off, every journey looks and sounds as the app does.
# MINIGAMES_DESIGN.md → "Journey style".

# The node the journey is playing now, told by GameLoop as it arrives at each one. A journey made of parts (a
# base with renditions laid over it) gives each part's nodes that part's own style, so this is what says which
# part's style is in effect. "" before the first node.
static var _played_node_id: String = ""


# GameLoop arrives at the node `node_id`, or starts a journey with "".
static func arrive_at(node_id: String) -> void:
	_played_node_id = node_id


# The stored style of the part of the journey being played, or {} with the player's journey styles off.
static func in_effect() -> Dictionary:
	return shown_to_player(_style_of_the_part_played(), SettingsService.get_journey_styles())


# The style of the part that the node being played belongs to.
static func _style_of_the_part_played() -> Dictionary:
	return part_style(GameState.Journey, _played_node_id)


# The style of the part of `journey` that the node `node_id` belongs to: the style of the rendition that added
# the node, where that differs from the base's, otherwise the journey's own.
static func part_style(journey: Dictionary, node_id: String) -> Dictionary:
	var part_styles: Dictionary = journey.get("part_styles", {})
	return part_styles.get(node_id, journey.get("journey_style", {}))


# The stored style in effect at the node being played, given its data: the look of the place the node is in,
# where that place has one, with its part's typeface, picture and sounds; otherwise its part's style. {} with the
# player's journey styles off.
static func in_effect_at(node_data: Dictionary) -> Dictionary:
	return at_place(
		_style_of_the_part_played(),
		GameState.Journey.get("settings", []),
		node_data,
		SettingsService.get_journey_styles()
	)


# in_effect_at, from its parts. `settings` are the journey's places, and `node_data` names one by "setting".
static func at_place(
	journey_style: Dictionary, settings: Array, node_data: Dictionary, styles_on: bool
) -> Dictionary:
	if not styles_on:
		return {}
	var journeys: Dictionary = MiniGameStyle.normalize(journey_style)
	var place: Dictionary = JourneyData.setting_by_id(settings, str(node_data.get("setting", "")))
	var places_look: Dictionary = MiniGameStyle.look_only(place.get("style", {}))
	if places_look.is_empty():
		return journeys
	return MiniGameStyle.with_files_of(places_look, journeys)


# The style the player's mini-game `definition` draws and sounds with, in a journey whose style is `journey_style`.
static func for_game(journey_style: Dictionary, definition: Dictionary) -> MiniGameStyle:
	var styles_on: bool = SettingsService.get_journey_styles()
	return MiniGameStyle.resolve(
		shown_to_player(journey_style, styles_on),
		game_shown_to_player(definition, styles_on),
		UITheme.colour_mode
	)


# The style a screen of the journey draws with, when `shown_style` is what in_effect() gave: the journey's, or the
# app's own where it brings no look. Screens have no accent of their own, so it is the palette's. A typeface, a
# picture and sounds only come with a look, so the app's own has none.
static func for_screen(shown_style: Dictionary) -> MiniGameStyle:
	var with_a_look: Dictionary = shown_style if brings_a_look(shown_style) else {}
	return MiniGameStyle.resolve(with_a_look, {}, UITheme.colour_mode)


# The style the screen of the node with `node_data` draws with: its place's look, else its part's.
static func for_screen_at(node_data: Dictionary) -> MiniGameStyle:
	return for_screen(in_effect_at(node_data))


# The style a display shared by the whole run draws with (the HUD, the map, the end screen): the style of the
# part being played.
static func for_shared_display() -> MiniGameStyle:
	return for_screen(in_effect())


# Whether `shown_style` gives a screen a look other than the app's own. Without one a screen is left exactly as it
# was before styles; a rendition that picks the app's own over a styled parent counts as without.
static func brings_a_look(shown_style: Dictionary) -> bool:
	return MiniGameStyle.is_a_look(shown_style)


# `journey_style` as a player sees it: itself, or no style at all with their journey styles off.
static func shown_to_player(journey_style: Dictionary, styles_on: bool) -> Dictionary:
	return MiniGameStyle.normalize(journey_style) if styles_on else {}


# `definition` as a player sees it: itself, or without its accent colour with their journey styles off.
static func game_shown_to_player(definition: Dictionary, styles_on: bool) -> Dictionary:
	if styles_on:
		return definition
	var plain: Dictionary = definition.duplicate()
	plain.erase("accent_color")
	return plain
