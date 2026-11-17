class_name EndScreenStyle
extends RefCounted

# How the end screen takes the journey's style (MiniGameStyle). MINIGAMES_DESIGN.md → "Journey style", step 7.
#
# Under a style its ground is the style's deep surface, its panel takes the style's surface and frame, its words
# the style's text and accent, its route the styled map (MapStyle), and its confetti the style's colours and the
# shape of its particles. In the app's own look each rule gives back `plain`, what the end screen has always had,
# so that look is exactly as it was. The words take their colours from MiniGameStyle as the screen builds them.

const DIVIDER_ALPHA: float = 0.6
const ROUTE_EDGE_ALPHA: float = 0.8
# Confetti falls in four colours, a quarter of it in each.
const CONFETTI_OFFSETS: Array[float] = [0.0, 0.25, 0.5, 0.75]


# The screen behind the panel.
static func ground(look: MiniGameStyle) -> Color:
	return UITheme.BG if look.is_apps_own else Color(look.surface_deep, 1.0)


# The panel, with the room `plain` (the app's own box for it) has.
static func panel_box(plain: StyleBoxFlat, look: MiniGameStyle) -> StyleBoxFlat:
	return HudStyle.card_box(plain, look, false)


# A rule between two parts of the panel.
static func divider_box(look: MiniGameStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if look.is_apps_own and plain != null:
		return plain
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(look.edge, DIVIDER_ALPHA)
	box.content_margin_top = 1
	box.content_margin_bottom = 1
	return box


# The pane the run's route is drawn in: the map's own ground, with the frame's corners.
static func route_pane_box(look: MiniGameStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if look.is_apps_own and plain != null:
		return plain
	var box: StyleBoxFlat = MiniGamePanel.button_box(
		Color(look.edge, ROUTE_EDGE_ALPHA), Color(look.surface_deep, 1.0), look
	)
	box.set_border_width_all(1)
	box.set_content_margin_all(0)
	return box


# The four colours confetti falls in: the style's accent, glow, second colour and light edge.
static func confetti_colours(look: MiniGameStyle) -> PackedColorArray:
	return PackedColorArray([look.accent, look.glow, look.second, look.edge_light])


# Gives `confetti` the style's colours, and the shape of the style's particles where they have one (hearts fall
# as hearts). How it falls is the end screen's own, and is not changed. The app's own confetti is left as built.
static func dress_confetti(confetti: CPUParticles2D, look: MiniGameStyle) -> void:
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
