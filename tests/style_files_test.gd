extends GdUnitTestSuite

# The files a journey's style carries (a typeface, a panel picture, its own sounds): how they are stored and made
# safe, how a save, a load, a rendition and a package carry them, and how each reaches the screen or the speakers.
# No real font, picture or sound is read here: a path that isn't there is simply a file the style doesn't have.

const FILES: Dictionary = {
	"font": "fonts/Blackletter.ttf",
	"picture": {"path": "art/parchment.png", "fit": "tile", "strength": 0.4},
	"own_sounds": {"click": "sfx/click.wav", "win": "sfx/win.ogg"},
}


func _gothic_with_files() -> Dictionary:
	var style: Dictionary = FILES.duplicate(true)
	style["preset"] = MiniGameStyle.PRESET_GOTHIC
	return style


# ── Stored and made safe ─────────────────────────────────────────────────────


func test_a_preset_can_carry_files() -> void:
	var style: Dictionary = MiniGameStyle.normalize(_gothic_with_files())
	assert_str(style["preset"]).is_equal(MiniGameStyle.PRESET_GOTHIC)
	assert_str(style["font"]).is_equal("fonts/Blackletter.ttf")
	assert_str(style["picture"]["fit"]).is_equal(MiniGameStyle.PICTURE_FIT_TILE)
	assert_float(style["picture"]["strength"]).is_equal_approx(0.4, 0.001)
	assert_dict(style["own_sounds"]).is_equal({"click": "sfx/click.wav", "win": "sfx/win.ogg"})


# A style with no files stores exactly what it did before files.
func test_a_style_with_no_files_stores_none() -> void:
	assert_dict(MiniGameStyle.normalize({"preset": MiniGameStyle.PRESET_STONE})).is_equal(
		{"preset": MiniGameStyle.PRESET_STONE}
	)
	var emptied: Dictionary = MiniGameStyle.normalize(
		{"preset": MiniGameStyle.PRESET_STONE, "font": "", "picture": {}, "own_sounds": {}}
	)
	assert_dict(emptied).is_equal({"preset": MiniGameStyle.PRESET_STONE})


func test_no_style_carries_no_files() -> void:
	assert_dict(MiniGameStyle.normalize(FILES)).is_empty()


func test_a_picture_is_made_safe() -> void:
	var picture: Dictionary = MiniGameStyle.normalize_picture(
		{"path": "a.png", "fit": "sideways", "strength": 7.0}
	)
	assert_str(picture["fit"]).is_equal(MiniGameStyle.PICTURE_FIT_STRETCH)
	assert_float(picture["strength"]).is_equal(1.0)
	var plain: Dictionary = MiniGameStyle.normalize_picture({"path": "a.png"})
	assert_float(plain["strength"]).is_equal(MiniGameStyle.DEFAULT_PICTURE_STRENGTH)
	assert_dict(MiniGameStyle.normalize_picture({"fit": "tile"})).is_empty()


func test_only_the_slots_there_are_keep_a_sound() -> void:
	var sounds: Dictionary = MiniGameStyle.normalize_own_sounds(
		{"click": "c.wav", "explosion": "boom.wav", "hover": ""}
	)
	assert_dict(sounds).is_equal({"click": "c.wav"})
	for slot: String in MiniGameStyle.SOUND_SLOTS:
		assert_bool(MiniGameStyle.SOUND_SLOT_NAMES.has(slot)).is_true()
		assert_bool(StyleFilesPicker.SOUND_TIPS.has(slot)).is_true()


# ── Carried: save, load, rendition, package ──────────────────────────────────


func test_every_file_a_style_names_is_listed() -> void:
	var paths: Array[String] = MiniGameStyle.file_paths(_gothic_with_files())
	assert_array(paths).contains_exactly_in_any_order(
		["fonts/Blackletter.ttf", "art/parchment.png", "sfx/click.wav", "sfx/win.ogg"]
	)
	assert_array(MiniGameStyle.file_paths({"preset": MiniGameStyle.PRESET_STONE})).is_empty()


# A save makes the paths journey-relative and a load makes them absolute: both are one mapping.
func test_every_files_path_can_be_remapped() -> void:
	var moved: Dictionary = MiniGameStyle.with_file_paths(
		_gothic_with_files(), func(path: String) -> String: return "C:/journey/" + path
	)
	assert_str(moved["font"]).is_equal("C:/journey/fonts/Blackletter.ttf")
	assert_str(moved["picture"]["path"]).is_equal("C:/journey/art/parchment.png")
	assert_str(moved["picture"]["fit"]).is_equal(MiniGameStyle.PICTURE_FIT_TILE)
	assert_str(moved["own_sounds"]["win"]).is_equal("C:/journey/sfx/win.ogg")
	assert_str(moved["preset"]).is_equal(MiniGameStyle.PRESET_GOTHIC)


# A file that couldn't be stored is left out, not kept as an empty name.
func test_a_file_that_maps_to_nothing_is_dropped() -> void:
	var kept: Dictionary = MiniGameStyle.with_file_paths(
		_gothic_with_files(),
		func(path: String) -> String: return path if path.ends_with(".ttf") else ""
	)
	assert_str(kept["font"]).is_equal("fonts/Blackletter.ttf")
	assert_bool(kept.has("picture")).is_false()
	assert_bool(kept.has("own_sounds")).is_false()


func test_a_rendition_round_trips_its_styles_files() -> void:
	var disk: Dictionary = JourneyRendition.coerce_rendition(
		{"name": "Extra", "nodes": {}, "journey_style": _gothic_with_files()}
	)
	assert_str(disk[MiniGameStyle.JOURNEY_KEY]["font"]).is_equal("fonts/Blackletter.ttf")
	var back: Dictionary = JourneyRendition.parse_rendition(disk)
	assert_dict(back["journey_style"]["own_sounds"]).is_equal(FILES["own_sounds"])


func test_a_loaded_journeys_style_files_are_made_absolute() -> void:
	var loaded: Dictionary = JourneyScanner._journey_style_resolved(
		{"Style": _gothic_with_files()}, "user://journeys/castle"
	)
	assert_str(loaded["font"]).is_equal("user://journeys/castle/fonts/Blackletter.ttf")
	assert_str(loaded["picture"]["path"]).is_equal("user://journeys/castle/art/parchment.png")


# A typeface and a picture are the author's art; a style's sounds are audio.
func test_a_package_lists_the_styles_files_by_what_they_are() -> void:
	var roles: Dictionary = {}
	for asset: Dictionary in JourneyPackage.enumerate_assets({"Style": _gothic_with_files()}):
		roles[asset["rel"]] = asset["role"]
	assert_str(roles["fonts/Blackletter.ttf"]).is_equal(JourneyPackage.ROLE_IMAGE)
	assert_str(roles["art/parchment.png"]).is_equal(JourneyPackage.ROLE_IMAGE)
	assert_str(roles["sfx/click.wav"]).is_equal(JourneyPackage.ROLE_AUDIO)


# ── Checked before a save ────────────────────────────────────────────────────


func test_a_missing_file_and_a_wrong_kind_of_file_are_reported() -> void:
	var style: Dictionary = (
		MiniGameStyle
		. normalize(
			{
				"preset": MiniGameStyle.PRESET_GOTHIC,
				"font": "fonts/Blackletter.woff",
				"own_sounds": {"click": "sfx/click.flac"},
			}
		)
	)
	var everything_exists: Callable = func(_path: String) -> bool: return true
	var problems: Array[Dictionary] = JourneyBuilder.style_file_problems(style, everything_exists)
	assert_int(problems.size()).is_equal(2)
	assert_str(problems[0]["detail"]).contains("TTF or OTF")
	assert_str(problems[1]["detail"]).contains("CLICK")
	var nothing_exists: Callable = func(_path: String) -> bool: return false
	var gone: Array[Dictionary] = JourneyBuilder.style_file_problems(
		MiniGameStyle.normalize(_gothic_with_files()), nothing_exists
	)
	assert_int(gone.size()).is_equal(4)


func test_a_style_with_good_files_has_no_problems() -> void:
	var everything_exists: Callable = func(_path: String) -> bool: return true
	(
		assert_array(
			JourneyBuilder.style_file_problems(
				MiniGameStyle.normalize(_gothic_with_files()), everything_exists
			)
		)
		. is_empty()
	)


# ── Reaching the screen ──────────────────────────────────────────────────────


func test_a_resolved_style_knows_its_files() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve(
		_gothic_with_files(), {}, UITheme.COLOUR_MODE_OFF
	)
	assert_str(style.font_path).is_equal("fonts/Blackletter.ttf")
	assert_str(style.picture_path).is_equal("art/parchment.png")
	assert_str(style.picture_fit).is_equal(MiniGameStyle.PICTURE_FIT_TILE)
	assert_float(style.picture_strength).is_equal_approx(0.4, 0.001)
	assert_str(style.own_sound_paths["click"]).is_equal("sfx/click.wav")
	var plain: MiniGameStyle = MiniGameStyle.resolve({}, {}, UITheme.COLOUR_MODE_OFF)
	assert_str(plain.font_path).is_empty()
	assert_dict(plain.own_sound_paths).is_empty()


# A picture behind the words is exactly what high contrast is there to take away.
func test_high_contrast_takes_the_picture_away_and_keeps_the_typeface() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve(
		_gothic_with_files(), {}, UITheme.COLOUR_MODE_HIGH_CONTRAST
	)
	assert_str(style.picture_path).is_empty()
	assert_str(style.font_path).is_equal("fonts/Blackletter.ttf")


# A file that isn't there is not an error: the app's own takes its place.
func test_files_that_cant_be_read_are_simply_not_there() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve(
		_gothic_with_files(), {}, UITheme.COLOUR_MODE_OFF
	)
	assert_object(StyleFiles.heading_font(style)).is_null()
	assert_object(StyleFiles.panel_picture(style)).is_null()
	assert_object(StyleFiles.sound("sfx/click.wav")).is_null()
	assert_object(StyleFiles.heading_font(null)).is_null()
	var label: Label = auto_free(Label.new())
	StyleFiles.give_heading_font(label, style)
	assert_bool(label.has_theme_font_override("font")).is_false()
	assert_bool(MiniGamePanel.draws_over_its_box(MiniGameStyle.app_style())).is_false()


# The picture stays inside the border and clear of a rounded or cut corner, which it can't follow.
func test_the_picture_keeps_clear_of_the_frames_corners() -> void:
	var panel_size: Vector2 = Vector2(400.0, 200.0)
	var girly: MiniGameStyle = MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_GIRLY}, {}, UITheme.COLOUR_MODE_OFF
	)
	var rounded: Rect2 = MiniGamePanel.picture_area(panel_size, girly)
	var expected_inset: float = (
		MiniGamePanel.BORDER_WIDTH
		+ ceilf(MiniGamePanel.ROUNDED_RADIUS * MiniGamePanel.PICTURE_CORNER_CLEARANCE)
	)
	assert_float(rounded.position.x).is_equal(expected_inset)
	assert_float(rounded.size.x).is_equal(400.0 - 2.0 * expected_inset)
	var gothic: MiniGameStyle = MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_GOTHIC}, {}, UITheme.COLOUR_MODE_OFF
	)
	# Ornate is square, so its picture only has to clear the border.
	assert_float(MiniGamePanel.picture_area(panel_size, gothic).position.x).is_equal(
		float(MiniGamePanel.BORDER_WIDTH)
	)


# A heading is given the style's colour and, where it has one, its typeface, by the screen that builds it.
func test_a_heading_takes_the_colour_it_is_given() -> void:
	var gothic: MiniGameStyle = MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_GOTHIC}, {}, UITheme.COLOUR_MODE_OFF
	)
	var title: Label = auto_free(Label.new())
	HudStyle.make_heading(title, gothic.text, gothic)
	assert_bool(title.get_theme_color("font_color").is_equal_approx(gothic.text)).is_true()
	# Gothic brings no typeface of its own, so the label keeps the app's font.
	assert_bool(title.has_theme_font_override("font")).is_false()


# ── Reaching the speakers ────────────────────────────────────────────────────


func test_every_slot_stands_in_for_at_least_one_of_the_apps_sounds() -> void:
	var covered: Array = UISound.JOURNEY_SOUND_SLOTS.values()
	for slot: String in MiniGameStyle.SOUND_SLOTS:
		assert_bool(covered.has(slot)).is_true()
	for slot: Variant in covered:
		assert_bool(MiniGameStyle.SOUND_SLOTS.has(slot)).is_true()


# With no recordings, or with ones that can't be read, every sound is the app's.
func test_a_journey_with_no_sounds_of_its_own_plays_the_apps() -> void:
	UISound.use_journey_sounds({"click": "sfx/not_there.wav"})
	assert_object(UISound.journey_sound_for("click")).is_null()
	UISound.use_the_apps_own_sounds()
	assert_object(UISound.journey_sound_for("click")).is_null()
	assert_object(UISound.journey_sound_for("item_use")).is_null()


# ── Picking them in the builder ──────────────────────────────────────────────


func test_a_file_is_listed_by_its_name() -> void:
	assert_str(StyleFilesPicker.file_label("C:/art/parchment.png")).is_equal("parchment.png")
	assert_str(StyleFilesPicker.file_label("")).is_equal(StyleFilesPicker.NO_FILE)


func test_picking_and_clearing_each_kind_of_file() -> void:
	var files: Dictionary = StyleFilesPicker.with_font({}, "a.ttf")
	assert_str(files["font"]).is_equal("a.ttf")
	files = StyleFilesPicker.with_picture(files, "p.png")
	assert_float(files["picture"]["strength"]).is_equal(MiniGameStyle.DEFAULT_PICTURE_STRENGTH)
	files = StyleFilesPicker.with_picture_option(files, "fit", MiniGameStyle.PICTURE_FIT_TILE)
	files = StyleFilesPicker.with_picture_option(files, "strength", 0.6)
	# Another picture keeps how the last one was fitted.
	files = StyleFilesPicker.with_picture(files, "q.png")
	assert_str(files["picture"]["path"]).is_equal("q.png")
	assert_str(files["picture"]["fit"]).is_equal(MiniGameStyle.PICTURE_FIT_TILE)
	assert_float(files["picture"]["strength"]).is_equal_approx(0.6, 0.001)
	files = StyleFilesPicker.with_sound(files, "tick", "t.wav")
	files = StyleFilesPicker.with_sound(files, "win", "w.ogg")
	files = StyleFilesPicker.with_sound(files, "tick", "")
	assert_dict(files["own_sounds"]).is_equal({"win": "w.ogg"})
	files = StyleFilesPicker.with_font(files, "")
	files = StyleFilesPicker.with_picture(files, "")
	assert_bool(files.has("font")).is_false()
	assert_bool(files.has("picture")).is_false()
	# A fit with no picture to fit changes nothing.
	assert_bool(StyleFilesPicker.with_picture_option({}, "fit", "tile").has("picture")).is_false()


func _journey_picker(stored: Dictionary) -> MiniGameStylePicker:
	var picker: MiniGameStylePicker = auto_free(MiniGameStylePicker.new())
	picker.offers_files = true
	add_child(picker)
	picker.setup(stored)
	return picker


# Changing a style's look doesn't drop its typeface, its picture or its sounds.
func test_changing_the_preset_keeps_the_files() -> void:
	var picker: MiniGameStylePicker = _journey_picker(_gothic_with_files())
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_HORROR))
	assert_str(picker._stored["preset"]).is_equal(MiniGameStyle.PRESET_HORROR)
	assert_str(picker._stored["font"]).is_equal("fonts/Blackletter.ttf")
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_CUSTOM))
	assert_dict(picker._stored["own_sounds"]).is_equal(FILES["own_sounds"])


# The app's own look stores no style, so there is nothing to carry files, and the picker says so.
func test_the_apps_own_look_carries_no_files() -> void:
	var picker: MiniGameStylePicker = _journey_picker(_gothic_with_files())
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_APP))
	assert_dict(picker._stored).is_empty()
	assert_bool(picker._files_picker._unavailable_hint.visible).is_true()
	picker._on_files_changed({"font": "a.ttf"})
	assert_dict(picker._stored).is_empty()


func test_a_picked_file_is_stored_and_reported() -> void:
	var picker: MiniGameStylePicker = _journey_picker({"preset": MiniGameStyle.PRESET_STONE})
	var reported: Array = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_files_changed(StyleFilesPicker.with_font({}, "a.ttf"))
	assert_str(reported[-1]["font"]).is_equal("a.ttf")
	assert_str(reported[-1]["preset"]).is_equal(MiniGameStyle.PRESET_STONE)
	assert_str(picker._files_picker._font_name.text).is_equal("a.ttf")


# A single game's picker offers no files: a game takes the journey's.
func test_a_games_picker_offers_no_files() -> void:
	var picker: MiniGameStylePicker = auto_free(MiniGameStylePicker.new())
	add_child(picker)
	picker.setup({}, "The journey's style", {"preset": MiniGameStyle.PRESET_STONE})
	assert_object(picker._files_picker).is_null()
