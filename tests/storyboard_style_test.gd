extends GdUnitTestSuite

# How a storyboard takes the journey's style: StoryboardStyle's rules, the screen's layout, and the style editor's
# picture of it (StoryboardSample).

const StoryboardScene = preload("res://scenes/storyboard_screen/StoryboardScreen.tscn")

const GOTHIC: Dictionary = {"preset": JourneyStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": JourneyStyle.PRESET_GIRLY}


func _style_of(stored: Dictionary) -> JourneyStyle:
	return JourneyStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _storyboard(journey_style: Dictionary) -> StoryboardScreen:
	var screen: StoryboardScreen = auto_free(StoryboardScene.instantiate())
	screen.journey_style = journey_style
	add_child(screen)
	return screen


# ── The rules ────────────────────────────────────────────────────────────────


func test_only_a_styled_bar_floats() -> void:
	assert_int(StoryboardStyle.bar_margin(_style_of({}))).is_equal(0)
	assert_int(StoryboardStyle.bar_margin(_style_of(GOTHIC))).is_equal(
		StoryboardStyle.FLOATING_MARGIN
	)


# The app's own bar is docked and has no edge at all: it fades up into the picture, which a style's bar never does.
func test_the_apps_own_bar_is_docked_and_fades_into_the_picture() -> void:
	var apps_own: JourneyStyle = _style_of({})
	var box: StyleBoxFlat = StoryboardStyle.bar_box(apps_own)
	assert_bool(box.bg_color.is_equal_approx(UITheme.BAR_BG)).is_true()
	assert_int(box.border_width_top).is_equal(0)
	assert_int(box.border_width_left).is_equal(0)
	assert_int(StoryboardStyle.bar_fade_height(apps_own)).is_greater(0)
	assert_int(StoryboardStyle.bar_fade_height(_style_of(GOTHIC))).is_equal(0)
	assert_bool(StoryboardStyle.speaker_colour(apps_own).is_equal_approx(UITheme.CYAN)).is_true()


func test_the_bar_takes_the_styles_surface_and_frame_and_adds_no_margin() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var box: StyleBoxFlat = StoryboardStyle.bar_box(gothic)
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	assert_int(box.corner_radius_top_left).is_equal(0)  # Ornate is square
	assert_float(box.content_margin_left).is_equal(0.0)
	var girly: StyleBoxFlat = StoryboardStyle.bar_box(_style_of(GIRLY))
	assert_int(girly.corner_radius_top_left).is_equal(StylePanel.ROUNDED_RADIUS)


func test_the_speaker_and_the_line_can_be_read_on_every_presets_bar() -> void:
	for preset: String in JourneyStyle.PRESETS:
		var style: JourneyStyle = _style_of({"preset": preset})
		var ground: Color = Color(style.surface, 1.0)
		var speaker: float = UITheme.contrast_ratio(StoryboardStyle.speaker_colour(style), ground)
		assert_bool(speaker >= UITheme.MIN_TEXT_CONTRAST).is_true()
		(
			assert_bool(UITheme.contrast_ratio(style.text, ground) >= UITheme.MIN_TEXT_CONTRAST)
			. is_true()
		)


func test_a_corner_button_is_a_small_panel_that_can_be_read() -> void:
	for preset: String in [JourneyStyle.PRESET_HORROR, JourneyStyle.PRESET_GIRLY]:
		var style: JourneyStyle = _style_of({"preset": preset})
		var button: Button = auto_free(Button.new())
		StoryboardStyle.style_corner_button(button, style.text_dim, style)
		var box: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
		assert_bool(box.bg_color.is_equal_approx(style.surface_deep)).is_true()
		assert_int(box.border_width_left).is_equal(StoryboardStyle.CORNER_BUTTON_BORDER)
		var lettering: Color = button.get_theme_color("font_color")
		var contrast: float = UITheme.contrast_ratio(lettering, Color(box.bg_color, 1.0))
		assert_bool(contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


# ── The screen ───────────────────────────────────────────────────────────────


# A journey with no style has the app's own storyboard: docked edge to edge with no line along its top (it
# fades into the picture instead), and a cyan speaker.
func test_without_a_style_the_bar_is_docked_as_it_always_was() -> void:
	var screen: StoryboardScreen = _storyboard({})
	assert_float(screen._vn_bar.offset_left).is_equal(0.0)
	assert_float(screen._vn_bar.offset_bottom).is_equal(0.0)
	assert_float(screen._vn_bar.offset_top).is_equal(-float(StoryboardScreen.VN_BAR_HEIGHT))
	var box: StyleBoxFlat = screen._vn_bar.get_theme_stylebox("panel") as StyleBoxFlat
	assert_bool(box.bg_color.is_equal_approx(UITheme.BAR_BG)).is_true()
	assert_int(box.border_width_top).is_equal(0)
	(
		assert_bool(screen._speaker.get_theme_color("font_color").is_equal_approx(UITheme.CYAN))
		. is_true()
	)
	assert_float(screen._hint.offset_bottom).is_equal(
		-float(StoryboardScreen.VN_BAR_HEIGHT + StoryboardScreen.HINT_BAND_GAP)
	)


func test_under_a_style_the_bar_floats_in_its_frame() -> void:
	var screen: StoryboardScreen = _storyboard(GOTHIC)
	var gothic: JourneyStyle = JourneyStyle.resolve(GOTHIC, {}, UITheme.colour_mode)
	var margin: float = StoryboardStyle.FLOATING_MARGIN
	assert_float(screen._vn_bar.offset_left).is_equal(margin)
	assert_float(screen._vn_bar.offset_right).is_equal(-margin)
	assert_float(screen._vn_bar.offset_bottom).is_equal(-margin)
	# The bar keeps its height, lifted off the bottom of the screen.
	assert_float(screen._vn_bar.offset_bottom - screen._vn_bar.offset_top).is_equal(
		float(StoryboardScreen.VN_BAR_HEIGHT)
	)
	var box: StyleBoxFlat = screen._vn_bar.get_theme_stylebox("panel") as StyleBoxFlat
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	var line_colour: Color = screen._dialogue.get_theme_color("font_color")
	assert_bool(line_colour.is_equal_approx(gothic.text)).is_true()


# The hints stay just above the bar wherever it sits, and keep the look that reads over a picture.
func test_the_hints_rise_with_a_floating_bar_and_keep_their_own_look() -> void:
	var docked: StoryboardScreen = _storyboard({})
	var floating: StoryboardScreen = _storyboard(GIRLY)
	assert_float(docked._hint.offset_bottom - floating._hint.offset_bottom).is_equal(
		float(StoryboardStyle.FLOATING_MARGIN)
	)
	var hint_colour: Color = floating._hint.get_theme_color("font_color")
	assert_bool(hint_colour.is_equal_approx(UITheme.DARK_TEXT)).is_true()


func test_an_unknown_style_is_no_style() -> void:
	var screen: StoryboardScreen = _storyboard({"preset": "chrome"})
	assert_float(screen._vn_bar.offset_left).is_equal(0.0)


# A place can pick the app's own in a styled journey, and gets the storyboard the app has always had.
func test_the_apps_own_chosen_outright_brings_no_look() -> void:
	assert_bool(StyleInEffect.brings_a_look({})).is_false()
	assert_bool(StyleInEffect.brings_a_look({"preset": JourneyStyle.PRESET_APP})).is_false()
	assert_bool(StyleInEffect.brings_a_look(GOTHIC)).is_true()
	assert_bool(StyleInEffect.brings_a_look({"preset": JourneyStyle.PRESET_CUSTOM})).is_true()
	var screen: StoryboardScreen = _storyboard({"preset": JourneyStyle.PRESET_APP})
	assert_float(screen._vn_bar.offset_left).is_equal(0.0)


# ── The style editor's picture of it ─────────────────────────────────────────


func _sample(stored: Dictionary) -> StoryboardSample:
	var sample: StoryboardSample = auto_free(StoryboardSample.new())
	add_child(sample)
	sample.size = Vector2(560.0, 420.0)
	sample.show_style(stored)
	return sample


func test_the_sample_docks_the_bar_without_a_style_and_floats_it_with_one() -> void:
	var docked: Rect2 = _sample({}).bar_rect()
	assert_float(docked.position.x).is_equal(0.0)
	assert_float(docked.end.y).is_equal(420.0)
	assert_float(docked.size.x).is_equal(560.0)
	var floating: Rect2 = _sample(GOTHIC).bar_rect()
	var margin: float = StoryboardStyle.FLOATING_MARGIN
	assert_float(floating.position.x).is_equal(margin)
	assert_float(floating.end.y).is_equal(420.0 - margin)
	assert_float(floating.size.x).is_equal(560.0 - 2.0 * margin)


func test_the_sample_knows_a_style_from_none() -> void:
	for preset: String in JourneyStyle.PRESETS:
		var is_the_apps_own: bool = preset == JourneyStyle.PRESET_APP
		assert_bool(_sample({"preset": preset}).is_styled()).is_equal(not is_the_apps_own)
	assert_bool(_sample({}).is_styled()).is_false()
	assert_bool(_sample({"preset": "chrome"}).is_styled()).is_false()
