extends GdUnitTestSuite

# The journey's look on its detail page in the journey list (JourneyDetailStyle).

const GOTHIC: Dictionary = {"preset": JourneyStyle.PRESET_GOTHIC}
const OFF: String = UITheme.COLOUR_MODE_OFF


func _plain_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.content_margin_left = 20
	box.content_margin_top = 28
	return box


func test_the_page_takes_the_journeys_style() -> void:
	assert_bool(JourneyDetailStyle.look_for(GOTHIC, true, OFF).is_apps_own).is_false()
	assert_bool(JourneyDetailStyle.look_for({}, true, OFF).is_apps_own).is_true()


# A player with journey styles off, or on HIGH CONTRAST, sees every journey's page as the app's.
func test_the_page_is_the_apps_with_styles_off_or_under_high_contrast() -> void:
	assert_bool(JourneyDetailStyle.look_for(GOTHIC, false, OFF).is_apps_own).is_true()
	var high_contrast: JourneyStyle = JourneyDetailStyle.look_for(
		GOTHIC, true, UITheme.COLOUR_MODE_HIGH_CONTRAST
	)
	assert_bool(high_contrast.is_apps_own).is_true()


func test_the_apps_own_page_is_given_back_as_it_was() -> void:
	var apps_own: JourneyStyle = JourneyDetailStyle.look_for({}, true, OFF)
	var plain: StyleBoxFlat = _plain_box()
	assert_object(JourneyDetailStyle.panel_box(apps_own, plain)).is_same(plain)
	assert_object(JourneyDetailStyle.divider_box(apps_own, plain)).is_same(plain)


func test_a_styled_panel_keeps_the_room_the_page_has() -> void:
	var gothic: JourneyStyle = JourneyDetailStyle.look_for(GOTHIC, true, OFF)
	var box: StyleBoxFlat = JourneyDetailStyle.panel_box(gothic, _plain_box())
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	assert_float(box.content_margin_left).is_equal(20.0)
	assert_float(box.content_margin_top).is_equal(28.0)
	var rule: StyleBoxFlat = JourneyDetailStyle.divider_box(gothic, _plain_box())
	assert_bool(Color(rule.bg_color, 1.0).is_equal_approx(Color(gothic.edge, 1.0))).is_true()


# The page's buttons are kept from one journey to the next: a typeface the last one gave is not left behind,
# and the button is back in the app's own button font.
func test_a_button_loses_the_last_journeys_typeface() -> void:
	var button: Button = auto_free(Button.new())
	var last_journeys: Font = SystemFont.new()
	button.add_theme_font_override("font", last_journeys)
	var apps_own: JourneyStyle = JourneyDetailStyle.look_for({}, true, OFF)
	JourneyDetailStyle.style_button(button, UITheme.PURPLE_MID, apps_own.second, apps_own)
	assert_object(button.get_theme_font("font")).is_not_same(last_journeys)
	assert_object(button.get_theme_font("font")).is_same(UITheme.button_font())
	var title: Label = auto_free(Label.new())
	title.add_theme_font_override("font", SystemFont.new())
	JourneyDetailStyle.give_heading_font(title, apps_own)
	assert_bool(title.has_theme_font_override("font")).is_false()


# Browsing many journeys must not hold every typeface they bring.
func test_only_the_last_few_typefaces_are_kept() -> void:
	for index: int in StyleFiles.KEPT_FILES + 3:
		var style: JourneyStyle = JourneyStyle.resolve(
			{"preset": "gothic", "font": "user://no_such_font_%d.ttf" % index}, {}, OFF
		)
		assert_object(StyleFiles.heading_font(style)).is_null()
	assert_bool(StyleFiles._fonts.size() <= StyleFiles.KEPT_FILES).is_true()
	assert_int(StyleFiles._font_paths_by_age.size()).is_equal(StyleFiles._fonts.size())
