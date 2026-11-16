extends GdUnitTestSuite

# Mini-game styles in the builder: the picker's choices and what each stores, and the names it shows.


func _stone() -> Dictionary:
	return {"preset": MiniGameStyle.PRESET_STONE}


# ── The picker's choices ─────────────────────────────────────────────────────


func test_a_journeys_picker_offers_each_preset_and_custom() -> void:
	var ids: Array[String] = MiniGameStylePicker.option_ids(false)
	assert_int(ids.size()).is_equal(MiniGameStyle.PRESETS.size() + 1)
	assert_str(ids[0]).is_equal(MiniGameStyle.PRESET_APP)
	assert_str(ids[-1]).is_equal(MiniGameStyle.PRESET_CUSTOM)


func test_a_games_picker_offers_the_journeys_style_first() -> void:
	var ids: Array[String] = MiniGameStylePicker.option_ids(true)
	assert_str(ids[0]).is_equal(MiniGameStylePicker.OPTION_INHERIT)
	assert_int(ids.size()).is_equal(MiniGameStyle.PRESETS.size() + 2)


func test_no_style_shows_as_inherited_where_it_can_be() -> void:
	assert_str(MiniGameStylePicker.option_of({}, true)).is_equal(MiniGameStylePicker.OPTION_INHERIT)
	assert_str(MiniGameStylePicker.option_of({}, false)).is_equal(MiniGameStyle.PRESET_APP)
	assert_str(MiniGameStylePicker.option_of(_stone(), true)).is_equal(MiniGameStyle.PRESET_STONE)


# A journey that picks the app's own stores nothing, so it saves exactly as it did before styles.
func test_a_journey_on_the_apps_own_stores_no_style() -> void:
	var stored: Dictionary = MiniGameStylePicker.style_for_option(
		MiniGameStyle.PRESET_APP, false, {}
	)
	assert_dict(stored).is_empty()


# A game can pick the app's own to stand apart from a styled journey, so there it is stored.
func test_a_game_on_the_apps_own_stores_it() -> void:
	var stored: Dictionary = MiniGameStylePicker.style_for_option(
		MiniGameStyle.PRESET_APP, true, {}
	)
	assert_dict(stored).is_equal({"preset": MiniGameStyle.PRESET_APP})
	var inherited: Dictionary = MiniGameStylePicker.style_for_option(
		MiniGameStylePicker.OPTION_INHERIT, true, {}
	)
	assert_dict(inherited).is_empty()


func test_a_preset_stores_only_its_name() -> void:
	var stored: Dictionary = MiniGameStylePicker.style_for_option(
		MiniGameStyle.PRESET_NEON, false, MiniGameStyle.parts_of(_stone())
	)
	assert_dict(stored).is_equal({"preset": MiniGameStyle.PRESET_NEON})


# Choosing custom starts from whatever was showing, so the author changes one part, not five.
func test_custom_starts_from_what_was_showing() -> void:
	var stored: Dictionary = MiniGameStylePicker.style_for_option(
		MiniGameStyle.PRESET_CUSTOM, false, MiniGameStyle.parts_of(_stone())
	)
	assert_str(stored["preset"]).is_equal(MiniGameStyle.PRESET_CUSTOM)
	assert_dict(MiniGameStyle.parts_of(stored)).is_equal(MiniGameStyle.parts_of(_stone()))


# ── The picker itself ────────────────────────────────────────────────────────


func _picker(
	stored: Dictionary, inherit_label: String = "", inherited: Dictionary = {}
) -> MiniGameStylePicker:
	var picker: MiniGameStylePicker = auto_free(MiniGameStylePicker.new())
	add_child(picker)
	picker.setup(stored, inherit_label, inherited)
	return picker


func test_the_picker_shows_the_stored_preset() -> void:
	var picker: MiniGameStylePicker = _picker(_stone())
	assert_str(picker._options[picker._preset.selected]).is_equal(MiniGameStyle.PRESET_STONE)
	assert_bool(picker._parts_box.visible).is_false()
	assert_str(picker._sample.style.palette).is_equal(MiniGameStyle.PRESET_STONE)


func test_a_game_with_no_style_samples_the_journeys() -> void:
	var picker: MiniGameStylePicker = _picker({}, "The journey's style", _stone())
	assert_str(picker._options[picker._preset.selected]).is_equal(
		MiniGameStylePicker.OPTION_INHERIT
	)
	assert_str(picker._sample.style.palette).is_equal(MiniGameStyle.PRESET_STONE)


func test_choosing_a_preset_stores_and_reports_it() -> void:
	var picker: MiniGameStylePicker = _picker({})
	var reported: Array[Dictionary] = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_BRASS))
	assert_int(reported.size()).is_equal(1)
	assert_dict(reported[0]).is_equal({"preset": MiniGameStyle.PRESET_BRASS})
	assert_str(picker._sample.style.palette).is_equal(MiniGameStyle.PRESET_BRASS)


func test_custom_shows_the_five_parts_and_changing_one_keeps_the_rest() -> void:
	var picker: MiniGameStylePicker = _picker(_stone())
	var reported: Array[Dictionary] = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_CUSTOM))
	assert_bool(picker._parts_box.visible).is_true()
	var glossy: int = MiniGameStyle.MATERIALS.find(MiniGameStyle.MATERIAL_GLOSSY)
	picker._on_part_selected(glossy, MiniGameStyle.PART_MATERIAL)
	var stored: Dictionary = reported[-1]
	assert_str(stored["preset"]).is_equal(MiniGameStyle.PRESET_CUSTOM)
	assert_str(stored["material"]).is_equal(MiniGameStyle.MATERIAL_GLOSSY)
	assert_str(stored["palette"]).is_equal(MiniGameStyle.PRESET_STONE)
	assert_str(stored["frame"]).is_equal(MiniGameStyle.FRAME_NOTCHED)


# A game's saved style is only replaced after the picker reports a change, so the sample mustn't be drawn from it.
func test_a_games_sample_follows_every_change_not_the_style_saved_on_the_game() -> void:
	var game: Dictionary = {"kind": StopTheBarGame.KIND, "style": _stone()}
	var picker: MiniGameStylePicker = auto_free(MiniGameStylePicker.new())
	add_child(picker)
	picker.setup(game["style"], "The journey's style", {}, game)
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_CUSTOM))
	var neon: int = MiniGameStyle.PALETTES.find(MiniGameStyle.PRESET_NEON)
	picker._on_part_selected(neon, MiniGameStyle.PART_PALETTE)
	assert_str(picker._sample.style.palette).is_equal(MiniGameStyle.PRESET_NEON)
	var paper: int = MiniGameStyle.PALETTES.find(MiniGameStyle.PRESET_PAPER)
	picker._on_part_selected(paper, MiniGameStyle.PART_PALETTE)
	assert_str(picker._sample.style.palette).is_equal(MiniGameStyle.PRESET_PAPER)
	picker._on_preset_selected(picker._options.find(MiniGameStylePicker.OPTION_INHERIT))
	assert_str(picker._sample.style.palette).is_equal(MiniGameStyle.PRESET_APP)


func test_a_journeys_sample_follows_its_palette() -> void:
	var picker: MiniGameStylePicker = _picker({})
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_CUSTOM))
	for palette: String in MiniGameStyle.PALETTES:
		if palette == MiniGameStyle.PALETTE_OWN:
			continue  # has no colours of its own to compare: see the tests of the author's own colours
		picker._on_part_selected(MiniGameStyle.PALETTES.find(palette), MiniGameStyle.PART_PALETTE)
		assert_str(picker._sample.style.palette).is_equal(palette)
		assert_that(picker._sample.style.surface).is_equal(
			MiniGameStyle.resolve({"preset": palette}, {}, UITheme.colour_mode).surface
		)


func test_a_games_sample_follows_its_accent_colour() -> void:
	var game: Dictionary = {"kind": StopTheBarGame.KIND, "accent_color": "ff0000"}
	var picker: MiniGameStylePicker = auto_free(MiniGameStylePicker.new())
	add_child(picker)
	picker.setup({}, "The journey's style", _stone(), game)
	assert_that(picker._sample.style.accent).is_equal(Color.html("ff0000"))
	game["accent_color"] = "00ff00"
	picker.refresh_sample()
	assert_that(picker._sample.style.accent).is_equal(Color.html("00ff00"))


func test_the_sample_draws_and_bursts_in_every_preset() -> void:
	for preset: String in MiniGameStyle.PRESETS:
		var picker: MiniGameStylePicker = _picker({"preset": preset})
		picker.size = Vector2(300.0, 200.0)
		await await_idle_frame()
		picker._on_sample_clicked()
		await await_idle_frame()
		assert_str(picker._sample.style.palette).is_equal(preset)


# ── Names ────────────────────────────────────────────────────────────────────


func test_every_choice_of_every_part_has_a_name() -> void:
	for part: String in MiniGameStyle.PARTS:
		assert_bool(MiniGameStylePicker.PART_LABELS.has(part)).is_true()
		assert_bool(MiniGameStylePicker.PART_TIPS.has(part)).is_true()
		for choice: String in MiniGameStyle.PART_CHOICES[part]:
			var shown: String = MiniGameStyle.part_choice_name(part, choice)
			assert_bool(shown != "" and shown != choice).is_true()


# ── The author's own colours ─────────────────────────────────────────────────


func _picker_on_own_colours_from(preset: String) -> MiniGameStylePicker:
	var picker: MiniGameStylePicker = _picker({"preset": preset})
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_CUSTOM))
	picker._on_part_selected(
		MiniGameStyle.PALETTES.find(MiniGameStyle.PALETTE_OWN), MiniGameStyle.PART_PALETTE
	)
	return picker


func test_own_colours_start_as_the_palette_that_was_showing() -> void:
	var picker: MiniGameStylePicker = _picker_on_own_colours_from(MiniGameStyle.PRESET_STONE)
	var stone: MiniGameStyle = MiniGameStyle.resolve(_stone(), {}, UITheme.colour_mode)
	assert_str(picker._stored["palette"]).is_equal(MiniGameStyle.PALETTE_OWN)
	assert_bool(picker._sample.style.surface.is_equal_approx(stone.surface)).is_true()
	assert_bool(picker._sample.style.accent.is_equal_approx(stone.accent)).is_true()
	assert_bool(picker._own_colours_box.visible).is_true()
	# The rest of the style is still Stone's.
	assert_str(picker._stored["frame"]).is_equal(MiniGameStyle.FRAME_NOTCHED)


func test_the_colour_pickers_only_show_for_own_colours() -> void:
	var picker: MiniGameStylePicker = _picker(_stone())
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_CUSTOM))
	assert_bool(picker._own_colours_box.visible).is_false()


func test_picking_a_colour_stores_it_reports_it_and_shows_in_the_sample() -> void:
	var picker: MiniGameStylePicker = _picker_on_own_colours_from(MiniGameStyle.PRESET_STONE)
	var reported: Array = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_own_colour_changed(Color.html("#102030"), MiniGameStyle.OWN_SURFACE)
	assert_str(reported[-1]["colours"]["surface"]).is_equal("#102030")
	assert_bool(picker._sample.style.surface.is_equal_approx(Color.html("#102030"))).is_true()
	# The other three are as they were.
	var stone: Dictionary = MiniGameStyle.own_colours_from(MiniGameStyle.PRESET_STONE)
	assert_str(reported[-1]["colours"]["accent"]).is_equal(stone["accent"])


func test_an_accent_near_a_meaning_colour_is_warned_about_and_still_stored() -> void:
	var picker: MiniGameStylePicker = _picker_on_own_colours_from(MiniGameStyle.PRESET_STONE)
	assert_bool(picker._accent_warning.visible).is_false()
	var vivid_red: Color = Color.html("#e02020")
	picker._on_own_colour_changed(vivid_red, MiniGameStyle.OWN_ACCENT)
	assert_bool(picker._accent_warning.visible).is_true()
	assert_str(picker._accent_warning.text).contains("danger")
	assert_bool(picker._sample.style.accent.is_equal_approx(vivid_red)).is_true()
	assert_str(MiniGameStylePicker.accent_warning(Color.html("#29f0ff"))).is_empty()


func test_every_own_colour_has_a_label_and_a_tip() -> void:
	for role: String in MiniGameStyle.OWN_COLOUR_ROLES:
		assert_bool(MiniGameStylePicker.OWN_COLOUR_LABELS.has(role)).is_true()
		assert_bool(MiniGameStylePicker.OWN_COLOUR_TIPS.has(role)).is_true()


func test_the_journeys_editor_can_ask_for_a_larger_sample() -> void:
	var picker: MiniGameStylePicker = auto_free(MiniGameStylePicker.new())
	add_child(picker)
	picker.sample_height = 180.0
	picker.setup({})
	assert_float(picker._sample.custom_minimum_size.y).is_equal(180.0)


# The journey's editor shows the sample beside the choices, and the picker still draws it there.
func test_a_sample_shown_elsewhere_still_follows_the_picker() -> void:
	var picker: MiniGameStylePicker = _picker({})
	var sample: Control = picker.detach_sample()
	var elsewhere: Control = auto_free(Control.new())
	add_child(elsewhere)
	elsewhere.add_child(sample)
	assert_bool(picker.is_ancestor_of(sample)).is_false()
	picker._on_preset_selected(picker._options.find(MiniGameStyle.PRESET_BRASS))
	assert_str(picker._sample.style.palette).is_equal(MiniGameStyle.PRESET_BRASS)
	assert_object(sample).is_same(picker._sample)


func test_journey_info_says_what_the_style_is() -> void:
	assert_str(MiniGameEditor.style_summary_text({}, false, {})).is_equal("The app's own")
	assert_str(MiniGameEditor.style_summary_text(_stone(), false, {})).is_equal("Stone")
	assert_str(MiniGameEditor.style_summary_text({}, true, _stone())).is_equal(
		"The parent's style (Stone)"
	)
	assert_str(MiniGameEditor.style_summary_text(_stone(), true, {})).is_equal("Stone")
