extends GdUnitTestSuite

# How the round's own display takes the journey's style: HudStyle's rules, the beat bar's colours and the boss's
# bar. The display itself lives in GameLoop, which a test can't stand up, so these cover the rules it calls.

const GOTHIC: Dictionary = {"preset": JourneyStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": JourneyStyle.PRESET_GIRLY}
const HORROR: Dictionary = {"preset": JourneyStyle.PRESET_HORROR}


func _style_of(stored: Dictionary) -> JourneyStyle:
	return JourneyStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _can_be_read(colour: Color, ground: Color) -> bool:
	return UITheme.contrast_ratio(colour, Color(ground, 1.0)) >= UITheme.MIN_TEXT_CONTRAST


# ── The HUD bar ──────────────────────────────────────────────────────────────


# Docked under the video for the whole round, so it takes the style's colours and no frame.
func test_the_hud_bar_is_solid_and_edged_along_its_top() -> void:
	var girly: JourneyStyle = _style_of(GIRLY)
	var box: StyleBoxFlat = HudStyle.bar_box(girly)
	assert_float(box.bg_color.a).is_equal(1.0)
	assert_int(box.border_width_top).is_equal(HudStyle.BAR_EDGE_WIDTH)
	assert_int(box.border_width_left).is_equal(0)
	assert_int(box.corner_radius_top_left).is_equal(0)
	assert_float(box.content_margin_left).is_equal(float(HudStyle.BAR_PAD_X))


func test_coins_and_gains_can_be_read_on_every_presets_bar() -> void:
	var meanings: Array[Color] = [UITheme.COIN, UITheme.PAIR_GAIN, UITheme.PAIR_LOSS]
	for preset: String in JourneyStyle.PRESETS:
		if preset == JourneyStyle.PRESET_APP:
			continue  # the app's own look keeps the colours it has always had
		var style: JourneyStyle = _style_of({"preset": preset})
		for meaning: Color in meanings:
			assert_bool(_can_be_read(HudStyle.on_bar(meaning, style), style.surface)).is_true()


func test_the_progress_fill_shows_on_its_track() -> void:
	for preset: String in JourneyStyle.PRESETS:
		var style: JourneyStyle = _style_of({"preset": preset})
		var track: StyleBoxFlat = HudStyle.progress_track_box(style)
		var fill: StyleBoxFlat = HudStyle.progress_fill_box(style)
		var contrast: float = UITheme.contrast_ratio(fill.bg_color, Color(track.bg_color, 1.0))
		assert_bool(contrast >= UITheme.MIN_UI_CONTRAST).is_true()


func test_a_bar_button_is_the_styles_at_the_bars_size() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var button: Button = auto_free(Button.new())
	HudStyle.style_bar_button(button, gothic.accent, gothic)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var box: StyleBoxFlat = button.get_theme_stylebox(state) as StyleBoxFlat
		assert_float(box.content_margin_left).is_equal(float(HudStyle.BAR_BUTTON_PAD_X))
		assert_float(box.content_margin_top).is_equal(float(HudStyle.BAR_BUTTON_PAD_Y))
	assert_int(button.get_theme_font_size("font_size")).is_equal(HudStyle.BAR_BUTTON_FONT_SIZE)


# ── Plates over the video ────────────────────────────────────────────────────


# A chip keeps the colour that says what kind of effect it is, on a plate of the style.
func test_a_chip_is_a_plate_edged_in_what_the_effect_means() -> void:
	var girly: JourneyStyle = _style_of(GIRLY)
	var buff: StyleBoxFlat = HudStyle.chip_box(UITheme.SUCCESS, girly)
	var curse: StyleBoxFlat = HudStyle.chip_box(UITheme.DANGER, girly)
	assert_bool(Color(buff.bg_color, 1.0).is_equal_approx(Color(girly.surface_deep, 1.0))).is_true()
	assert_float(buff.bg_color.a).is_equal_approx(HudStyle.PLATE_ALPHA, 0.001)
	assert_bool(buff.border_color.is_equal_approx(curse.border_color)).is_false()
	assert_bool(_can_be_read(buff.border_color, girly.surface_deep)).is_true()


func test_a_toast_and_a_pop_are_heavier_plates() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	assert_int(HudStyle.toast_box(gothic).border_width_left).is_equal(HudStyle.POP_BORDER)
	var pop: StyleBoxFlat = HudStyle.pop_box(UITheme.PAIR_GAIN, gothic)
	assert_int(pop.border_width_left).is_equal(HudStyle.POP_BORDER)
	assert_float(pop.content_margin_left).is_equal(float(HudStyle.POP_PAD))


# ── Cards over the video ─────────────────────────────────────────────────────


func _plain_card_box() -> StyleBoxFlat:
	var plain: StyleBoxFlat = StyleBoxFlat.new()
	plain.border_color = UITheme.DANGER
	plain.content_margin_left = 48.0
	plain.content_margin_top = 30.0
	return plain


func test_a_card_keeps_the_room_it_had() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var box: StyleBoxFlat = HudStyle.card_box(_plain_card_box(), gothic, false)
	assert_float(box.content_margin_left).is_equal(48.0)
	assert_float(box.content_margin_top).is_equal(30.0)
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	assert_bool(box.border_color.is_equal_approx(UITheme.DANGER)).is_false()


# The boss's card is the style's, and its red edge stays red.
func test_a_boss_card_keeps_its_red_edge() -> void:
	var box: StyleBoxFlat = HudStyle.card_box(_plain_card_box(), _style_of(GOTHIC), true)
	assert_bool(box.border_color.is_equal_approx(UITheme.DANGER)).is_true()


func test_the_apps_words_become_the_styles_and_meanings_are_kept() -> void:
	var girly: JourneyStyle = _style_of(GIRLY)
	assert_bool(girly.quiet_words(UITheme.TEXT_HINT).is_equal_approx(girly.text_dim)).is_true()
	var accent: Color = girly.text_colour(girly.accent)
	assert_bool(girly.accent_words(UITheme.MAGENTA).is_equal_approx(accent)).is_true()
	# A colour that means something is not swapped for the style's, only made readable.
	var danger: Color = girly.meaning_words(UITheme.DANGER)
	assert_bool(danger.is_equal_approx(accent)).is_false()
	assert_bool(_can_be_read(danger, girly.surface)).is_true()
	assert_bool(danger.r > danger.g and danger.r > danger.b).is_true()


# The app's own look is a style like any other, and its rules give back exactly what the round has always had.
func test_the_apps_own_look_keeps_every_box_and_colour_it_had() -> void:
	var apps_own: JourneyStyle = _style_of({})
	assert_bool(apps_own.is_apps_own).is_true()
	assert_bool(_style_of(GOTHIC).is_apps_own).is_false()
	var plain: StyleBoxFlat = _plain_card_box()
	assert_object(HudStyle.card_box(plain, apps_own, false)).is_same(plain)
	assert_object(HudStyle.bar_box(apps_own, plain)).is_same(plain)
	assert_object(HudStyle.chip_box(UITheme.SUCCESS, apps_own, plain)).is_same(plain)
	assert_object(HudStyle.toast_box(apps_own, plain)).is_same(plain)
	assert_object(HudStyle.pop_box(UITheme.SUCCESS, apps_own, plain)).is_same(plain)
	assert_object(HudStyle.progress_track_box(apps_own, plain)).is_same(plain)
	assert_object(HudStyle.progress_fill_box(apps_own, plain)).is_same(plain)
	# Its words are the colours the app has always used, whatever shade that is.
	assert_bool(apps_own.text.is_equal_approx(UITheme.WHITE_SOFT)).is_true()
	(
		assert_bool(apps_own.quiet_words(UITheme.DARK_TEXT).is_equal_approx(UITheme.DARK_TEXT))
		. is_true()
	)
	assert_bool(apps_own.accent_words(UITheme.CYAN).is_equal_approx(UITheme.CYAN)).is_true()
	assert_bool(apps_own.second_words(UITheme.AMBER).is_equal_approx(UITheme.AMBER)).is_true()
	assert_bool(apps_own.meaning_words(UITheme.DANGER).is_equal_approx(UITheme.DANGER)).is_true()
	assert_bool(HudStyle.on_bar(UITheme.COIN, apps_own).is_equal_approx(UITheme.COIN)).is_true()
	assert_bool(HudStyle.on_plate(UITheme.COIN, apps_own).is_equal_approx(UITheme.COIN)).is_true()


# A style that only picks the app's own preset, or a player with journey styles off, is the app's own look.
func test_picking_the_apps_own_preset_is_the_apps_own_look() -> void:
	assert_bool(_style_of({"preset": JourneyStyle.PRESET_APP}).is_apps_own).is_true()
	(
		assert_bool(
			StyleInEffect.for_screen(StyleInEffect.shown_to_player(GOTHIC, false)).is_apps_own
		)
		. is_true()
	)
	(
		assert_bool(
			StyleInEffect.for_screen(StyleInEffect.shown_to_player(GOTHIC, true)).is_apps_own
		)
		. is_false()
	)


# ── The beat bar ─────────────────────────────────────────────────────────────


func test_without_a_style_the_beat_bar_keeps_its_colours() -> void:
	var apps_own: JourneyStyle = _style_of({})
	assert_bool(BeatBar.track_colour(apps_own).is_equal_approx(UITheme.PURPLE_MID)).is_true()
	assert_bool(BeatBar.hit_line_colour(apps_own).is_equal_approx(UITheme.MAGENTA)).is_true()
	var bar: BeatBar = auto_free(BeatBar.new())
	assert_bool(bar.journey_look.is_apps_own).is_true()


# Horror's accent is a dark red: on the bar's dark scrim it is lifted until it shows.
func test_the_hit_line_shows_on_the_dark_scrim_under_every_preset() -> void:
	for preset: String in JourneyStyle.PRESETS:
		var style: JourneyStyle = _style_of({"preset": preset})
		var contrast: float = UITheme.contrast_ratio(BeatBar.hit_line_colour(style), Color.BLACK)
		assert_bool(contrast >= UITheme.MIN_UI_CONTRAST).is_true()
	var horror: JourneyStyle = _style_of(HORROR)
	assert_bool(BeatBar.hit_line_colour(horror).is_equal_approx(horror.accent)).is_false()


func test_the_beat_bar_draws_under_a_style() -> void:
	var bar: BeatBar = auto_free(BeatBar.new())
	bar.journey_look = _style_of(GOTHIC)
	bar.size = Vector2(800.0, 64.0)
	add_child(bar)
	bar.set_beats([Vector2(400.0, 80.0), Vector2(900.0, 20.0)])
	bar.set_time(100.0)
	await await_idle_frame()
	assert_bool(is_instance_valid(bar)).is_true()


# ── The boss's bar ───────────────────────────────────────────────────────────


# A boss's display is her own colour, which means something: a style gives the bar its trough and its corners only.
func test_a_boss_bar_takes_the_styles_trough_and_corners_and_keeps_her_colour() -> void:
	var girly: JourneyStyle = _style_of(GIRLY)
	var hud: BossHud = auto_free(BossHud.new())
	hud.journey_look = girly
	add_child(hud)
	hud.setup("The Warden", [], 80.0, UITheme.DANGER)
	(
		assert_bool(
			Color(hud._bg_style.bg_color, 1.0).is_equal_approx(Color(girly.surface_deep, 1.0))
		)
		. is_true()
	)
	assert_int(hud._bg_style.corner_radius_top_left).is_equal(StylePanel.BUTTON_ROUNDED_RADIUS)
	assert_bool(hud._fill_base.is_equal_approx(UITheme.DANGER)).is_true()


# ── The cover between nodes ──────────────────────────────────────────────────


# Under a style the cover between two nodes is the style's deep surface; the app's own stays black.
func test_the_cover_between_nodes_takes_the_styles_colour() -> void:
	assert_bool(TransitionStyle.cover_colour(_style_of({})).is_equal_approx(Color.BLACK)).is_true()
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var cover: Color = TransitionStyle.cover_colour(gothic)
	assert_bool(cover.is_equal_approx(Color(gothic.surface_deep, 1.0))).is_true()
	# Never see-through: it has to hide the node behind it.
	assert_float(cover.a).is_equal(1.0)
