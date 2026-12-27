extends GdUnitTestSuite

# How the end screen takes the journey's style: EndScreenStyle's rules. The screen itself reads the run just played
# from the game's state, so these cover what it calls.

const GOTHIC: Dictionary = {"preset": JourneyStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": JourneyStyle.PRESET_GIRLY}


func _style_of(stored: Dictionary) -> JourneyStyle:
	return JourneyStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _plain_panel_box() -> StyleBoxFlat:
	var plain: StyleBoxFlat = StyleBoxFlat.new()
	plain.set_content_margin_all(48)
	return plain


func test_the_screen_stands_on_the_styles_deep_surface() -> void:
	var girly: JourneyStyle = _style_of(GIRLY)
	(
		assert_bool(EndScreenStyle.ground(girly).is_equal_approx(Color(girly.surface_deep, 1.0)))
		. is_true()
	)


func test_the_panel_is_the_styles_and_keeps_its_room() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var box: StyleBoxFlat = EndScreenStyle.panel_box(_plain_panel_box(), gothic)
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	assert_float(box.content_margin_left).is_equal(48.0)
	assert_float(box.content_margin_bottom).is_equal(48.0)


func test_the_route_pane_is_the_maps_ground_with_the_frames_corners() -> void:
	var girly: JourneyStyle = _style_of(GIRLY)
	var box: StyleBoxFlat = EndScreenStyle.route_pane_box(girly)
	assert_bool(box.bg_color.is_equal_approx(Color(girly.surface_deep, 1.0))).is_true()
	assert_int(box.corner_radius_top_left).is_equal(StylePanel.BUTTON_ROUNDED_RADIUS)
	assert_float(box.content_margin_left).is_equal(0.0)


func test_a_divider_is_a_thin_rule_in_the_styles_edge() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var box: StyleBoxFlat = EndScreenStyle.divider_box(gothic)
	assert_bool(Color(box.bg_color, 1.0).is_equal_approx(Color(gothic.edge, 1.0))).is_true()


# The words keep what they mean: the gold of a new high score is not swapped for the style's accent.
func test_a_high_scores_gold_is_kept_and_the_apps_accents_become_the_styles() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var accent: Color = gothic.text_colour(gothic.accent)
	assert_bool(gothic.accent_words(UITheme.MAGENTA).is_equal_approx(accent)).is_true()
	assert_bool(gothic.accent_words(UITheme.PURPLE_BRIGHT).is_equal_approx(accent)).is_true()
	assert_bool(gothic.meaning_words(UITheme.AMBER).is_equal_approx(accent)).is_false()
	assert_bool(gothic.quiet_words(UITheme.PURPLE_TEXT).is_equal_approx(gothic.text_dim)).is_true()


# With no style the end screen's ground, rules and panel are the ones it has always had.
func test_the_apps_own_end_screen_is_given_back_as_it_was() -> void:
	var apps_own: JourneyStyle = _style_of({})
	var plain: StyleBoxFlat = StyleBoxFlat.new()
	assert_bool(EndScreenStyle.ground(apps_own).is_equal_approx(UITheme.BG)).is_true()
	assert_object(EndScreenStyle.panel_box(plain, apps_own)).is_same(plain)
	assert_object(EndScreenStyle.divider_box(apps_own, plain)).is_same(plain)
	assert_object(EndScreenStyle.route_pane_box(apps_own, plain)).is_same(plain)
	assert_bool(apps_own.accent_words(UITheme.MAGENTA).is_equal_approx(UITheme.MAGENTA)).is_true()


# ── Confetti ─────────────────────────────────────────────────────────────────


func _confetti() -> CPUParticles2D:
	var confetti: CPUParticles2D = auto_free(CPUParticles2D.new())
	confetti.scale_amount_min = 5.0
	confetti.scale_amount_max = 11.0
	return confetti


func test_confetti_falls_in_four_of_the_styles_colours() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var colours: PackedColorArray = EndScreenStyle.confetti_colours(gothic)
	assert_int(colours.size()).is_equal(EndScreenStyle.CONFETTI_OFFSETS.size())
	var confetti: CPUParticles2D = _confetti()
	EndScreenStyle.dress_confetti(confetti, gothic)
	assert_int(confetti.color_initial_ramp.get_point_count()).is_equal(4)
	assert_bool(confetti.color_initial_ramp.get_color(0).is_equal_approx(gothic.accent)).is_true()


# Girly throws hearts, so its confetti is hearts, the size confetti has always been.
func test_confetti_takes_the_shape_of_the_styles_particles_at_the_same_size() -> void:
	var confetti: CPUParticles2D = _confetti()
	EndScreenStyle.dress_confetti(confetti, _style_of(GIRLY))
	assert_object(confetti.texture).is_not_null()
	assert_float(confetti.scale_amount_max * confetti.texture.get_width()).is_equal_approx(
		11.0, 0.001
	)


# A style whose particles are plain squares leaves confetti as the squares it has always been.
func test_square_particles_leave_confetti_square() -> void:
	var sparks: JourneyStyle = (
		JourneyStyle
		. resolve(
			{
				"preset": JourneyStyle.PRESET_CUSTOM,
				"palette": JourneyStyle.PRESET_STONE,
				"particles": JourneyStyle.PARTICLES_SPARKS,
			},
			{},
			UITheme.COLOUR_MODE_OFF
		)
	)
	var confetti: CPUParticles2D = _confetti()
	EndScreenStyle.dress_confetti(confetti, sparks)
	assert_object(confetti.texture).is_null()
	assert_float(confetti.scale_amount_max).is_equal(11.0)


# A style's page is its surface, so its words read there as on a panel; a framed panel stands on the deep one.
func test_a_styled_page_stands_on_the_styles_surface() -> void:
	var page: JourneyStyle = JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_GIRLY, "layout": JourneyStyle.LAYOUT_PAGE},
		{},
		UITheme.COLOUR_MODE_OFF
	)
	assert_bool(EndScreenStyle.fills_the_page(page)).is_true()
	assert_bool(EndScreenStyle.ground(page).is_equal_approx(Color(page.surface, 1.0))).is_true()
	var tile: StyleBoxFlat = EndScreenStyle.tile_box(page)
	assert_bool(tile.bg_color.is_equal_approx(Color(page.surface_card, 1.0))).is_true()
