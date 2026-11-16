class_name MapStyle
extends RefCounted

# How the player's journey map takes the journey's style (MiniGameStyle). MINIGAMES_DESIGN.md → "Journey style",
# step 6.
#
# The map is drawn by GraphView, which is also the builder's canvas and the picture a creator exports. Those stay
# the app's: only a GraphView handed a style (GraphView.journey_look) uses any of this.
#
# Every kind of node keeps its own colour (the owner's choice): a player reads the map by them. The style gives a
# node's card its surface, its corners and its words, colours the paths between nodes, and frames the whole map
# in a panel.

const NODE_ALPHA: float = 0.96
const TERMINAL_BORDER: int = 2
const TERMINAL_GLOW_ALPHA: float = 0.55
const TERMINAL_GLOW_SIZE: int = 14
const FOG_ALPHA: float = 0.45
const FOG_EDGE_ALPHA: float = 0.55


# A node's card: the style's card surface with the frame's corners, edged in the colour of the node's kind. A
# journey's first and last nodes are edged more heavily and glow, as they always have.
static func node_box(kind_colour: Color, terminal: bool, look: MiniGameStyle) -> StyleBoxFlat:
	var edge: Color = MiniGameStyle.readable_on(
		kind_colour, look.surface_card, UITheme.MIN_UI_CONTRAST
	)
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(look.surface_card, NODE_ALPHA)
	box.border_color = edge
	box.set_border_width_all(TERMINAL_BORDER if terminal else 1)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	MiniGamePanel.give_button_corners(box, look)
	if terminal:
		box.shadow_color = Color(edge, TERMINAL_GLOW_ALPHA)
		box.shadow_size = TERMINAL_GLOW_SIZE
	return box


# A node the player hasn't reached: a faint card of the style's deep surface.
static func fog_box(look: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(look.surface_deep, FOG_ALPHA)
	box.border_color = Color(look.edge, FOG_EDGE_ALPHA)
	box.set_border_width_all(1)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	MiniGamePanel.give_button_corners(box, look)
	return box


# `colour` made readable on a node's card.
static func on_node(colour: Color, look: MiniGameStyle) -> Color:
	return MiniGameStyle.readable_on(colour, look.surface_card, UITheme.MIN_TEXT_CONTRAST)


# What a word in the app's `plain` colour becomes on a node of `look`. The app's white is the style's text and
# its greys the dim text. Anything else is the colour of a kind of node, or of its start or finish mark, and is
# kept, only made readable on the card.
static func word_colour(plain: Color, look: MiniGameStyle) -> Color:
	if plain.is_equal_approx(UITheme.WHITE_SOFT):
		return on_node(look.text, look)
	if plain.is_equal_approx(UITheme.DARK_TEXT) or plain.is_equal_approx(UITheme.TEXT_HINT):
		return on_node(look.text_dim, look)
	return on_node(plain, look)


# Recolours every label of a node card for `look` (word_colour), once the card is built.
static func recolour_words(node_card: Node, look: MiniGameStyle) -> void:
	for found: Node in node_card.find_children("*", "Label", true, false):
		var label: Label = found as Label
		if label.has_theme_color_override("font_color"):
			var plain: Color = label.get_theme_color("font_color")
			label.add_theme_color_override("font_color", word_colour(plain, look))


# The colour of a path between two nodes. The app's plain path is the style's light edge and a fork's path its
# accent; any other (a loop, a rendition's overlay) says something and is kept. All are made to show on the map's
# ground.
static func path_colour(plain: Color, look: MiniGameStyle) -> Color:
	var styled: Color = plain
	if plain.is_equal_approx(UITheme.EDGE):
		styled = look.edge_light
	elif plain.is_equal_approx(UITheme.FORK_EDGE):
		styled = look.accent
	return MiniGameStyle.readable_on(styled, look.surface_deep, UITheme.MIN_UI_CONTRAST)


# The colour of the mark that shows where the player is: the style's glow, made to show on the map's ground.
static func marker_colour(look: MiniGameStyle) -> Color:
	return MiniGameStyle.readable_on(look.glow, look.surface_deep, UITheme.MIN_UI_CONTRAST)


# The panel the whole map sits in: the style's frame around its deep surface, which is the map's ground.
static func panel_box(look: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(look)
	box.bg_color = Color(look.surface_deep, 1.0)
	box.set_content_margin_all(0)
	return box


# A number that changes whenever `look` would draw a node differently, for GraphView to tell when the cards it
# has kept can't be reused. 0 for no style.
static func signature(look: MiniGameStyle) -> int:
	if look == null:
		return 0
	return (
		[
			look.frame,
			look.surface_card.to_html(),
			look.surface_deep.to_html(),
			look.edge.to_html(),
			look.edge_light.to_html(),
			look.accent.to_html(),
			look.text.to_html(),
			look.text_dim.to_html(),
		]
		. hash()
	)
