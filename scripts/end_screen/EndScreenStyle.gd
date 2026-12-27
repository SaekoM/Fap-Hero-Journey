class_name EndScreenStyle
extends RefCounted

# How the end screen takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Journey style", step 7.
#
# Under a style its words are the style's text and accent, its route the styled map (MapStyle), and its confetti
# the style's colours and the shape of its particles. The words take their colours from JourneyStyle as the
# screen builds them.
#
# The end screen has two layouts (JourneyStyle.fills_the_page). A whole page has no box round it: the score is
# the one large thing, the totals are tiles, and the rounds and the route each sit in a panel; the app's own
# look is always one. Under a style the page is the style's surface, and the panel of rounds carries its frame.
# A framed panel holds everything inside the style's frame, on a ground of the style's deep surface.

const DIVIDER_ALPHA: float = 0.6
const ROUTE_EDGE_ALPHA: float = 0.8
# Confetti falls in four colours, a quarter of it in each.
const CONFETTI_OFFSETS: Array[float] = [0.0, 0.25, 0.5, 0.75]
const PAGE_PAD_X: int = 64
const PAGE_PAD_Y: int = 44
const TILE_PAD_X: int = 16
const TILE_PAD_Y: int = 10
const LIST_PAD: int = 14
# Enough to clear the lines a frame draws inside its panel's edge.
const FRAMED_LIST_PAD: int = 18


# Whether the end screen is a whole page or a framed panel.
static func fills_the_page(look: JourneyStyle) -> bool:
	return look.fills_the_page()


# The page itself: nothing drawn, only its margins.
static func page_box() -> StyleBoxEmpty:
	var box: StyleBoxEmpty = StyleBoxEmpty.new()
	box.content_margin_left = PAGE_PAD_X
	box.content_margin_right = PAGE_PAD_X
	box.content_margin_top = PAGE_PAD_Y
	box.content_margin_bottom = PAGE_PAD_Y
	return box


# One of the run's totals (rounds, actions, time) on the page: a small card of the style, with its frame's
# corners.
static func tile_box(look: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = UITheme.panel_box()
	if not look.is_apps_own:
		box = StylePanel.button_box(look.edge, Color(look.surface_card, 1.0), look)
		box.set_border_width_all(1)
	box.content_margin_left = TILE_PAD_X
	box.content_margin_right = TILE_PAD_X
	box.content_margin_top = TILE_PAD_Y
	box.content_margin_bottom = TILE_PAD_Y
	return box


# The panel the page's list of rounds sits in: a plain one, or a card of the style in its frame, with room for
# what the frame draws inside its edge (StylePanel.dress it).
static func list_box(look: JourneyStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = UITheme.panel_box()
	box.set_content_margin_all(LIST_PAD)
	if not look.is_apps_own:
		box = StylePanel.stylebox(look)
		box.bg_color = Color(look.surface_card, 1.0)
		box.set_content_margin_all(FRAMED_LIST_PAD)
	return box


# The pane the page's route is drawn in.
static func page_route_box(look: JourneyStyle) -> StyleBoxFlat:
	return UITheme.panel_box() if look.is_apps_own else route_pane_box(look)


# The screen behind everything. A framed panel stands on the style's deep surface; a page is the style's surface
# itself, so its words are as readable there as on a panel.
static func ground(look: JourneyStyle) -> Color:
	if look.is_apps_own:
		return UITheme.BG
	return Color(look.surface if look.fills_the_page() else look.surface_deep, 1.0)


# The panel, with the room `plain` (the app's own box for it) has.
static func panel_box(plain: StyleBoxFlat, look: JourneyStyle) -> StyleBoxFlat:
	return HudStyle.card_box(plain, look, false)


# A rule between two parts of the panel.
static func divider_box(look: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if look.is_apps_own and plain != null:
		return plain
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(look.edge, DIVIDER_ALPHA)
	box.content_margin_top = 1
	box.content_margin_bottom = 1
	return box


# The pane the run's route is drawn in: the map's own ground, with the frame's corners.
static func route_pane_box(look: JourneyStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if look.is_apps_own and plain != null:
		return plain
	var box: StyleBoxFlat = StylePanel.button_box(
		Color(look.edge, ROUTE_EDGE_ALPHA), Color(look.surface_deep, 1.0), look
	)
	box.set_border_width_all(1)
	box.set_content_margin_all(0)
	return box


# The four colours confetti falls in: the style's accent, glow, second colour and light edge.
static func confetti_colours(look: JourneyStyle) -> PackedColorArray:
	return PackedColorArray([look.accent, look.glow, look.second, look.edge_light])


# Gives `confetti` the style's colours, and the shape of the style's particles where they have one (hearts fall
# as hearts). How it falls is the end screen's own, and is not changed. The app's own confetti is left as built.
static func dress_confetti(confetti: CPUParticles2D, look: JourneyStyle) -> void:
	if look.is_apps_own:
		return
	var colours: Gradient = Gradient.new()
	colours.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	colours.offsets = PackedFloat32Array(CONFETTI_OFFSETS)
	colours.colors = confetti_colours(look)
	confetti.color_initial_ramp = colours
	var shape: Texture2D = MiniGameFx.particle_texture(
		MiniGameFx.PARTICLE_MOTION[MiniGameFx.particle_kind(look)]
	)
	if shape == null:
		return
	# A piece of confetti with no picture is one pixel across, so its scale is its size in pixels. With a picture
	# its scale is a share of the picture, so it is brought back to the same size.
	confetti.texture = shape
	confetti.scale_amount_min /= shape.get_width()
	confetti.scale_amount_max /= shape.get_width()
