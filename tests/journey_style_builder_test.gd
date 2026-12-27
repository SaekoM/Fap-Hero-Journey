extends GdUnitTestSuite

# Mini-game styles in the builder: the picker's choices and what each stores, and the names it shows.


func _stone() -> Dictionary:
	return {"preset": JourneyStyle.PRESET_STONE}


# ── The picker's choices ─────────────────────────────────────────────────────


func test_a_journeys_picker_offers_each_preset_and_custom() -> void:
	var ids: Array[String] = JourneyStylePicker.option_ids(false)
	assert_int(ids.size()).is_equal(JourneyStyle.PRESETS.size() + 1)
	assert_str(ids[0]).is_equal(JourneyStyle.PRESET_APP)
	assert_str(ids[-1]).is_equal(JourneyStyle.PRESET_CUSTOM)


func test_a_places_picker_offers_the_journeys_style_first() -> void:
	var ids: Array[String] = JourneyStylePicker.option_ids(true)
	assert_str(ids[0]).is_equal(JourneyStylePicker.OPTION_INHERIT)
	assert_int(ids.size()).is_equal(JourneyStyle.PRESETS.size() + 2)


func test_no_style_shows_as_inherited_where_it_can_be() -> void:
	assert_str(JourneyStylePicker.option_of({}, true)).is_equal(JourneyStylePicker.OPTION_INHERIT)
	assert_str(JourneyStylePicker.option_of({}, false)).is_equal(JourneyStyle.PRESET_APP)
	assert_str(JourneyStylePicker.option_of(_stone(), true)).is_equal(JourneyStyle.PRESET_STONE)


# A journey that picks the app's own stores nothing, so it saves exactly as it did before styles.
func test_a_journey_on_the_apps_own_stores_no_style() -> void:
	var stored: Dictionary = JourneyStylePicker.style_for_option(JourneyStyle.PRESET_APP, false, {})
	assert_dict(stored).is_empty()


# A place can pick the app's own to stand apart from a styled journey, so there it is stored.
func test_a_place_on_the_apps_own_stores_it() -> void:
	var stored: Dictionary = JourneyStylePicker.style_for_option(JourneyStyle.PRESET_APP, true, {})
	assert_dict(stored).is_equal({"preset": JourneyStyle.PRESET_APP})
	var inherited: Dictionary = JourneyStylePicker.style_for_option(
		JourneyStylePicker.OPTION_INHERIT, true, {}
	)
	assert_dict(inherited).is_empty()


func test_a_preset_stores_only_its_name() -> void:
	var stored: Dictionary = JourneyStylePicker.style_for_option(
		JourneyStyle.PRESET_NEON, false, JourneyStyle.parts_of(_stone())
	)
	assert_dict(stored).is_equal({"preset": JourneyStyle.PRESET_NEON})


# Choosing custom starts from whatever was showing, so the author changes one part, not five.
func test_custom_starts_from_what_was_showing() -> void:
	var stored: Dictionary = JourneyStylePicker.style_for_option(
		JourneyStyle.PRESET_CUSTOM, false, JourneyStyle.parts_of(_stone())
	)
	assert_str(stored["preset"]).is_equal(JourneyStyle.PRESET_CUSTOM)
	assert_dict(JourneyStyle.parts_of(stored)).is_equal(JourneyStyle.parts_of(_stone()))


# ── The picker itself ────────────────────────────────────────────────────────


func _picker(
	stored: Dictionary, inherit_label: String = "", inherited: Dictionary = {}
) -> JourneyStylePicker:
	var picker: JourneyStylePicker = auto_free(JourneyStylePicker.new())
	add_child(picker)
	picker.setup(stored, inherit_label, inherited)
	return picker


func test_the_picker_shows_the_stored_preset() -> void:
	var picker: JourneyStylePicker = _picker(_stone())
	assert_str(picker._options[picker._preset.selected]).is_equal(JourneyStyle.PRESET_STONE)
	assert_bool(picker._parts_box.visible).is_false()
	assert_str(picker._sample.style.palette).is_equal(JourneyStyle.PRESET_STONE)


func test_a_game_with_no_style_samples_the_journeys() -> void:
	var picker: JourneyStylePicker = _picker({}, "The journey's style", _stone())
	assert_str(picker._options[picker._preset.selected]).is_equal(JourneyStylePicker.OPTION_INHERIT)
	assert_str(picker._sample.style.palette).is_equal(JourneyStyle.PRESET_STONE)


func test_choosing_a_preset_stores_and_reports_it() -> void:
	var picker: JourneyStylePicker = _picker({})
	var reported: Array[Dictionary] = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_BRASS))
	assert_int(reported.size()).is_equal(1)
	# A preset is stored with the layout it starts with.
	assert_dict(reported[0]).is_equal(
		{"preset": JourneyStyle.PRESET_BRASS, "layout": JourneyStyle.LAYOUT_FRAMED}
	)
	assert_str(picker._sample.style.palette).is_equal(JourneyStyle.PRESET_BRASS)


func test_custom_shows_the_five_parts_and_changing_one_keeps_the_rest() -> void:
	var picker: JourneyStylePicker = _picker(_stone())
	var reported: Array[Dictionary] = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_CUSTOM))
	assert_bool(picker._parts_box.visible).is_true()
	var glossy: int = JourneyStyle.MATERIALS.find(JourneyStyle.MATERIAL_GLOSSY)
	picker._on_part_selected(glossy, JourneyStyle.PART_MATERIAL)
	var stored: Dictionary = reported[-1]
	assert_str(stored["preset"]).is_equal(JourneyStyle.PRESET_CUSTOM)
	assert_str(stored["material"]).is_equal(JourneyStyle.MATERIAL_GLOSSY)
	assert_str(stored["palette"]).is_equal(JourneyStyle.PRESET_STONE)
	assert_str(stored["frame"]).is_equal(JourneyStyle.FRAME_NOTCHED)


# A game's saved style is only replaced after the picker reports a change, so the sample mustn't be drawn from it.
func test_a_games_sample_follows_every_change_not_the_style_saved_on_the_game() -> void:
	var game: Dictionary = {"kind": StopTheBarGame.KIND}
	var picker: JourneyStylePicker = auto_free(JourneyStylePicker.new())
	add_child(picker)
	picker.setup(_stone(), "The journey's style", {}, game)
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_CUSTOM))
	var neon: int = JourneyStyle.PALETTES.find(JourneyStyle.PRESET_NEON)
	picker._on_part_selected(neon, JourneyStyle.PART_PALETTE)
	assert_str(picker._sample.style.palette).is_equal(JourneyStyle.PRESET_NEON)
	var paper: int = JourneyStyle.PALETTES.find(JourneyStyle.PRESET_PAPER)
	picker._on_part_selected(paper, JourneyStyle.PART_PALETTE)
	assert_str(picker._sample.style.palette).is_equal(JourneyStyle.PRESET_PAPER)
	picker._on_preset_selected(picker._options.find(JourneyStylePicker.OPTION_INHERIT))
	assert_str(picker._sample.style.palette).is_equal(JourneyStyle.PRESET_APP)


func test_a_journeys_sample_follows_its_palette() -> void:
	var picker: JourneyStylePicker = _picker({})
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_CUSTOM))
	for palette: String in JourneyStyle.PALETTES:
		if palette == JourneyStyle.PALETTE_OWN:
			continue  # has no colours of its own to compare: see the tests of the author's own colours
		picker._on_part_selected(JourneyStyle.PALETTES.find(palette), JourneyStyle.PART_PALETTE)
		assert_str(picker._sample.style.palette).is_equal(palette)
		assert_that(picker._sample.style.surface).is_equal(
			JourneyStyle.resolve({"preset": palette}, {}, UITheme.colour_mode).surface
		)


func test_a_games_sample_follows_its_accent_colour() -> void:
	var game: Dictionary = {"kind": StopTheBarGame.KIND, "accent_color": "ff0000"}
	var picker: JourneyStylePicker = auto_free(JourneyStylePicker.new())
	add_child(picker)
	picker.setup({}, "The journey's style", _stone(), game)
	assert_that(picker._sample.style.accent).is_equal(Color.html("ff0000"))
	game["accent_color"] = "00ff00"
	picker.refresh_sample()
	assert_that(picker._sample.style.accent).is_equal(Color.html("00ff00"))


func test_the_sample_draws_and_bursts_in_every_preset() -> void:
	for preset: String in JourneyStyle.PRESETS:
		var picker: JourneyStylePicker = _picker({"preset": preset})
		picker.size = Vector2(300.0, 200.0)
		await await_idle_frame()
		picker._on_sample_clicked()
		await await_idle_frame()
		assert_str(picker._sample.style.palette).is_equal(preset)


# ── Names ────────────────────────────────────────────────────────────────────


func test_every_choice_of_every_part_has_a_name() -> void:
	for part: String in JourneyStyle.PARTS:
		assert_bool(JourneyStylePicker.PART_LABELS.has(part)).is_true()
		assert_bool(JourneyStylePicker.PART_TIPS.has(part)).is_true()
		for choice: String in JourneyStyle.PART_CHOICES[part]:
			var shown: String = JourneyStyle.part_choice_name(part, choice)
			assert_bool(shown != "" and shown != choice).is_true()


# ── The author's own colours ─────────────────────────────────────────────────


func _picker_on_own_colours_from(preset: String) -> JourneyStylePicker:
	var picker: JourneyStylePicker = _picker({"preset": preset})
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_CUSTOM))
	picker._on_part_selected(
		JourneyStyle.PALETTES.find(JourneyStyle.PALETTE_OWN), JourneyStyle.PART_PALETTE
	)
	return picker


func test_own_colours_start_as_the_palette_that_was_showing() -> void:
	var picker: JourneyStylePicker = _picker_on_own_colours_from(JourneyStyle.PRESET_STONE)
	var stone: JourneyStyle = JourneyStyle.resolve(_stone(), {}, UITheme.colour_mode)
	assert_str(picker._stored["palette"]).is_equal(JourneyStyle.PALETTE_OWN)
	assert_bool(picker._sample.style.surface.is_equal_approx(stone.surface)).is_true()
	assert_bool(picker._sample.style.accent.is_equal_approx(stone.accent)).is_true()
	assert_bool(picker._own_colours_box.visible).is_true()
	# The rest of the style is still Stone's.
	assert_str(picker._stored["frame"]).is_equal(JourneyStyle.FRAME_NOTCHED)


func test_the_colour_pickers_only_show_for_own_colours() -> void:
	var picker: JourneyStylePicker = _picker(_stone())
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_CUSTOM))
	assert_bool(picker._own_colours_box.visible).is_false()


func test_picking_a_colour_stores_it_reports_it_and_shows_in_the_sample() -> void:
	var picker: JourneyStylePicker = _picker_on_own_colours_from(JourneyStyle.PRESET_STONE)
	var reported: Array = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_own_colour_changed(Color.html("#102030"), JourneyStyle.OWN_SURFACE)
	assert_str(reported[-1]["colours"]["surface"]).is_equal("#102030")
	assert_bool(picker._sample.style.surface.is_equal_approx(Color.html("#102030"))).is_true()
	# The other three are as they were.
	var stone: Dictionary = JourneyStyle.own_colours_from(JourneyStyle.PRESET_STONE)
	assert_str(reported[-1]["colours"]["accent"]).is_equal(stone["accent"])


func test_an_accent_near_a_meaning_colour_is_warned_about_and_still_stored() -> void:
	var picker: JourneyStylePicker = _picker_on_own_colours_from(JourneyStyle.PRESET_STONE)
	assert_bool(picker._accent_warning.visible).is_false()
	var vivid_red: Color = Color.html("#e02020")
	picker._on_own_colour_changed(vivid_red, JourneyStyle.OWN_ACCENT)
	assert_bool(picker._accent_warning.visible).is_true()
	assert_str(picker._accent_warning.text).contains("danger")
	assert_bool(picker._sample.style.accent.is_equal_approx(vivid_red)).is_true()
	assert_str(JourneyStylePicker.accent_warning(Color.html("#29f0ff"))).is_empty()


func test_every_own_colour_has_a_label_and_a_tip() -> void:
	for role: String in JourneyStyle.OWN_COLOUR_ROLES:
		assert_bool(JourneyStylePicker.OWN_COLOUR_LABELS.has(role)).is_true()
		assert_bool(JourneyStylePicker.OWN_COLOUR_TIPS.has(role)).is_true()


func test_the_journeys_editor_can_ask_for_a_larger_sample() -> void:
	var picker: JourneyStylePicker = auto_free(JourneyStylePicker.new())
	add_child(picker)
	picker.sample_height = 180.0
	picker.setup({})
	assert_float(picker._sample.custom_minimum_size.y).is_equal(180.0)


# The journey's editor shows the sample beside the choices, and the picker still draws it there.
func test_a_sample_shown_elsewhere_still_follows_the_picker() -> void:
	var picker: JourneyStylePicker = _picker({})
	var sample: Control = picker.detach_sample()
	var elsewhere: Control = auto_free(Control.new())
	add_child(elsewhere)
	elsewhere.add_child(sample)
	assert_bool(picker.is_ancestor_of(sample)).is_false()
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_BRASS))
	assert_str(picker._sample.style.palette).is_equal(JourneyStyle.PRESET_BRASS)
	assert_object(sample).is_same(picker._sample)


func test_journey_info_says_what_the_style_is() -> void:
	assert_str(MiniGameEditor.style_summary_text({})).is_equal("The app's own")
	assert_str(MiniGameEditor.style_summary_text(_stone())).is_equal("Stone")


# ── The button to try ────────────────────────────────────────────────────────


func _try_box(picker: JourneyStylePicker, state: String) -> StyleBoxFlat:
	return picker._try_button.get_theme_stylebox(state) as StyleBoxFlat


# The picker holds one real button, so an author can feel how the style's buttons answer the pointer.
func test_the_button_to_try_has_the_feel_of_the_style_showing() -> void:
	# Gothic underlines; Stone lifts.
	var picker: JourneyStylePicker = _picker({"preset": JourneyStyle.PRESET_GOTHIC})
	assert_int(_try_box(picker, "hover").border_width_bottom).is_equal(
		StylePanel.FEEL_UNDERLINE_WIDTH
	)
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_STONE))
	assert_int(_try_box(picker, "normal").border_width_bottom).is_equal(
		StylePanel.FEEL_LIFT_RESTING_LEDGE
	)
	assert_int(_try_box(picker, "hover").border_width_bottom).is_equal(
		StylePanel.FEEL_LIFT_RAISED_LEDGE
	)
	assert_bool(_try_box(picker, "normal").shadow_size > 0).is_true()


func test_the_button_to_try_follows_the_feel_picked_for_a_custom_style() -> void:
	var picker: JourneyStylePicker = _picker(_stone())
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_CUSTOM))
	var invert: int = JourneyStyle.BUTTON_FEELS.find(JourneyStyle.BUTTONS_INVERT)
	picker._on_part_selected(invert, JourneyStyle.PART_BUTTONS)
	var style: JourneyStyle = JourneyStyle.resolve(
		picker.effective_style(), {}, UITheme.colour_mode
	)
	assert_str(style.buttons).is_equal(JourneyStyle.BUTTONS_INVERT)
	(
		assert_bool(_try_box(picker, "hover").bg_color.is_equal_approx(Color(style.accent, 1.0)))
		. is_true()
	)


# It stands on the style's own surface, and keeps its words however often it is restyled.
func test_the_button_to_try_stands_on_the_styles_surface() -> void:
	var picker: JourneyStylePicker = _picker(_stone())
	var stone: JourneyStyle = JourneyStyle.resolve(_stone(), {}, UITheme.colour_mode)
	var ground: StyleBoxFlat = picker._try_panel.get_theme_stylebox("panel") as StyleBoxFlat
	assert_bool(ground.bg_color.is_equal_approx(stone.surface)).is_true()
	picker.refresh_sample()
	picker.refresh_sample()
	assert_str(picker._try_button.text).is_equal(JourneyStylePicker.TRY_BUTTON_TEXT)


# ── The layout of the shop and the end screen ────────────────────────────────


func test_the_layout_is_only_offered_with_a_look() -> void:
	assert_bool(_picker({})._layout_box.visible).is_false()
	assert_bool(_picker(_stone())._layout_box.visible).is_true()


func test_a_style_stored_before_layouts_shows_the_framed_panel() -> void:
	var picker: JourneyStylePicker = _picker({"preset": JourneyStyle.PRESET_NEON})
	var shown: String = JourneyStyle.LAYOUTS[picker._layout_picker.selected]
	assert_str(shown).is_equal(JourneyStyle.LAYOUT_FRAMED)


func test_picking_a_layout_stores_it_and_keeps_the_preset() -> void:
	var picker: JourneyStylePicker = _picker(_stone())
	var reported: Array[Dictionary] = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_layout_selected(JourneyStyle.LAYOUTS.find(JourneyStyle.LAYOUT_PAGE))
	assert_dict(reported[-1]).is_equal(
		{"preset": JourneyStyle.PRESET_STONE, "layout": JourneyStyle.LAYOUT_PAGE}
	)


func test_a_custom_style_keeps_the_layout_that_was_showing() -> void:
	var picker: JourneyStylePicker = _picker(
		{"preset": JourneyStyle.PRESET_STONE, "layout": JourneyStyle.LAYOUT_PAGE}
	)
	var reported: Array[Dictionary] = []
	picker.changed.connect(func(style: Dictionary) -> void: reported.append(style))
	picker._on_preset_selected(picker._options.find(JourneyStyle.PRESET_CUSTOM))
	assert_str(str(reported[-1]["layout"])).is_equal(JourneyStyle.LAYOUT_PAGE)
	var glossy: int = JourneyStyle.MATERIALS.find(JourneyStyle.MATERIAL_GLOSSY)
	picker._on_part_selected(glossy, JourneyStyle.PART_MATERIAL)
	assert_str(str(reported[-1]["layout"])).is_equal(JourneyStyle.LAYOUT_PAGE)
