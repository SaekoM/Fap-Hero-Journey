extends GdUnitTestSuite

# How the player's journey map takes the journey's style: MapStyle's rules, and that a map given no style (the
# builder's canvas, an exported picture) is drawn exactly as before.

const GraphViewScene = preload("res://scenes/graph_view/GraphView.tscn")

const GOTHIC: Dictionary = {"preset": MiniGameStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": MiniGameStyle.PRESET_GIRLY}


func _style_of(stored: Dictionary) -> MiniGameStyle:
	return MiniGameStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _shows_on(colour: Color, ground: Color, least: float) -> bool:
	return UITheme.contrast_ratio(colour, Color(ground, 1.0)) >= least


# ── Nodes ────────────────────────────────────────────────────────────────────


# Every kind of node keeps its own colour as its edge, on a card of the style.
func test_a_node_is_a_card_of_the_style_edged_in_its_kinds_colour() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var shop: StyleBoxFlat = MapStyle.node_box(UITheme.AMBER, false, gothic)
	var fork: StyleBoxFlat = MapStyle.node_box(UITheme.CYAN, false, gothic)
	(
		assert_bool(Color(shop.bg_color, 1.0).is_equal_approx(Color(gothic.surface_card, 1.0)))
		. is_true()
	)
	assert_bool(shop.border_color.is_equal_approx(UITheme.AMBER)).is_true()
	assert_bool(shop.border_color.is_equal_approx(fork.border_color)).is_false()
	assert_int(shop.corner_radius_top_left).is_equal(0)  # Ornate is square


func test_a_kinds_colour_shows_on_every_presets_card() -> void:
	var kinds: Array[Color] = [
		UITheme.PURPLE_BRIGHT, UITheme.AMBER, UITheme.CYAN, UITheme.MAGENTA, UITheme.DANGER
	]
	for preset: String in MiniGameStyle.PRESETS:
		var style: MiniGameStyle = _style_of({"preset": preset})
		for kind: Color in kinds:
			var box: StyleBoxFlat = MapStyle.node_box(kind, false, style)
			(
				assert_bool(
					_shows_on(box.border_color, style.surface_card, UITheme.MIN_UI_CONTRAST)
				)
				. is_true()
			)


func test_the_first_and_last_nodes_are_edged_more_heavily_and_glow() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var middle: StyleBoxFlat = MapStyle.node_box(UITheme.AMBER, false, gothic)
	var terminal: StyleBoxFlat = MapStyle.node_box(UITheme.AMBER, true, gothic)
	assert_bool(terminal.border_width_left > middle.border_width_left).is_true()
	assert_bool(terminal.shadow_size > 0).is_true()
	assert_int(middle.shadow_size).is_equal(0)


func test_an_unreached_node_is_a_faint_card() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var fog: StyleBoxFlat = MapStyle.fog_box(girly)
	assert_float(fog.bg_color.a).is_equal_approx(MapStyle.FOG_ALPHA, 0.001)
	assert_int(fog.corner_radius_top_left).is_equal(MiniGamePanel.BUTTON_ROUNDED_RADIUS)


# The app's white and grey become the style's text; a kind's colour is kept and only made readable.
func test_a_nodes_words_take_the_styles_text_and_keep_its_kinds_colour() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var name_colour: Color = MapStyle.on_node(girly.text, girly)
	var kind: Color = MapStyle.on_node(UITheme.CYAN, girly)
	assert_bool(kind.is_equal_approx(name_colour)).is_false()
	var quiet: Color = MapStyle.on_node(girly.quiet_words(UITheme.DARK_TEXT), girly)
	for shown: Color in [name_colour, kind, quiet]:
		assert_bool(_shows_on(shown, girly.surface_card, UITheme.MIN_TEXT_CONTRAST)).is_true()


# In the app's own look a node's words and boxes are the ones the map has always had.
func test_the_apps_own_map_is_given_back_as_it_was() -> void:
	var apps_own: MiniGameStyle = _style_of({})
	var plain: StyleBoxFlat = StyleBoxFlat.new()
	assert_bool(MapStyle.on_node(UITheme.CYAN, apps_own).is_equal_approx(UITheme.CYAN)).is_true()
	assert_object(MapStyle.node_box(UITheme.AMBER, false, apps_own, plain)).is_same(plain)
	assert_object(MapStyle.fog_box(apps_own, plain)).is_same(plain)
	assert_object(MapStyle.badge_box(UITheme.AMBER, apps_own, plain)).is_same(plain)
	(
		assert_bool(MapStyle.path_colour(UITheme.EDGE, apps_own).is_equal_approx(UITheme.EDGE))
		. is_true()
	)
	assert_bool(MapStyle.sits_in_a_panel(apps_own)).is_false()
	assert_bool(MapStyle.sits_in_a_panel(_style_of(GOTHIC))).is_true()
	assert_int(MapStyle.signature(apps_own)).is_equal(0)


# ── Paths, the marker and the panel ──────────────────────────────────────────


func test_paths_take_the_styles_colours_and_show_on_the_maps_ground() -> void:
	for preset: String in MiniGameStyle.PRESETS:
		if preset == MiniGameStyle.PRESET_APP:
			continue  # the app's own look keeps the colours it has always had
		var style: MiniGameStyle = _style_of({"preset": preset})
		for plain: Color in [UITheme.EDGE, UITheme.FORK_EDGE, UITheme.TOXIC_GREEN]:
			var shown: Color = MapStyle.path_colour(plain, style)
			assert_bool(_shows_on(shown, style.surface_deep, UITheme.MIN_UI_CONTRAST)).is_true()
		assert_bool(_shows_on(MapStyle.marker_colour(style), style.surface_deep, 3.0)).is_true()


# A plain path and a fork's path stay different colours, and a loop's keeps its own.
func test_a_forks_path_is_told_from_a_plain_one() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var plain: Color = MapStyle.path_colour(UITheme.EDGE, gothic)
	var fork: Color = MapStyle.path_colour(UITheme.FORK_EDGE, gothic)
	assert_bool(plain.is_equal_approx(fork)).is_false()
	var loop: Color = MapStyle.path_colour(UITheme.TOXIC_GREEN, gothic)
	assert_bool(loop.is_equal_approx(UITheme.TOXIC_GREEN)).is_true()


func test_the_map_sits_in_a_panel_of_the_styles_deep_surface() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var box: StyleBoxFlat = MapStyle.panel_box(girly)
	assert_bool(box.bg_color.is_equal_approx(Color(girly.surface_deep, 1.0))).is_true()
	assert_int(box.corner_radius_top_left).is_equal(MiniGamePanel.ROUNDED_RADIUS)
	assert_float(box.content_margin_left).is_equal(0.0)


# ── A map with no style ──────────────────────────────────────────────────────


func test_no_style_has_no_signature_and_two_styles_differ() -> void:
	assert_int(MapStyle.signature(null)).is_equal(0)
	var gothic: int = MapStyle.signature(_style_of(GOTHIC))
	assert_int(gothic).is_not_equal(0)
	assert_int(gothic).is_not_equal(MapStyle.signature(_style_of(GIRLY)))
	assert_int(gothic).is_equal(MapStyle.signature(_style_of(GOTHIC)))


# The builder's canvas and an exported picture are never given a style, and draw as they always have.
func test_a_graph_view_given_no_style_draws_the_apps_own_nodes() -> void:
	var view: Control = auto_free(GraphViewScene.instantiate())
	add_child(view)
	assert_bool(view.journey_look.is_apps_own).is_true()
	var box: StyleBoxFlat = view._node_stylebox(UITheme.AMBER, false)
	assert_bool(box.bg_color.is_equal_approx(Color(0.04, 0.0, 0.06, 0.96))).is_true()
	assert_bool(view._path_colour(UITheme.EDGE).is_equal_approx(UITheme.EDGE)).is_true()


func test_a_graph_view_given_a_style_draws_the_styles_nodes() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var view: Control = auto_free(GraphViewScene.instantiate())
	view.journey_look = gothic
	add_child(view)
	var box: StyleBoxFlat = view._node_stylebox(UITheme.AMBER, false)
	assert_bool(Color(box.bg_color, 1.0).is_equal_approx(Color(gothic.surface_card, 1.0))).is_true()
	assert_bool(view._path_colour(UITheme.EDGE).is_equal_approx(UITheme.EDGE)).is_false()
