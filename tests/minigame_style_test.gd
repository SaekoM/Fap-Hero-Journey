extends GdUnitTestSuite

# The mini-games' style (MiniGameStyle): what a stored style normalizes to, which style a game ends up with, and
# what a resolved style holds.


func test_nothing_stored_is_no_style() -> void:
	assert_dict(MiniGameStyle.normalize({})).is_empty()
	assert_dict(MiniGameStyle.normalize(null)).is_empty()
	assert_dict(MiniGameStyle.normalize("stone")).is_empty()


func test_a_preset_keeps_only_its_name() -> void:
	var style: Dictionary = MiniGameStyle.normalize(
		{"preset": MiniGameStyle.PRESET_STONE, "material": "glossy", "junk": 1}
	)
	assert_dict(style).is_equal({"preset": MiniGameStyle.PRESET_STONE})


func test_an_unknown_preset_is_no_style() -> void:
	assert_dict(MiniGameStyle.normalize({"preset": "chrome"})).is_empty()


func test_a_custom_style_keeps_all_five_parts() -> void:
	var style: Dictionary = (
		MiniGameStyle
		. normalize(
			{
				"preset": MiniGameStyle.PRESET_CUSTOM,
				"palette": MiniGameStyle.PRESET_NEON,
				"material": MiniGameStyle.MATERIAL_ROUGH,
				"frame": MiniGameStyle.FRAME_DOUBLE,
				"particles": MiniGameStyle.PARTICLES_PETALS,
				"sounds": MiniGameStyle.SOUNDS_HIGH,
			}
		)
	)
	assert_str(style["preset"]).is_equal(MiniGameStyle.PRESET_CUSTOM)
	assert_str(style["palette"]).is_equal(MiniGameStyle.PRESET_NEON)
	assert_str(style["material"]).is_equal(MiniGameStyle.MATERIAL_ROUGH)
	assert_str(style["frame"]).is_equal(MiniGameStyle.FRAME_DOUBLE)
	assert_str(style["particles"]).is_equal(MiniGameStyle.PARTICLES_PETALS)
	assert_str(style["sounds"]).is_equal(MiniGameStyle.SOUNDS_HIGH)


func test_a_custom_style_fills_a_bad_part_from_the_apps_own() -> void:
	var style: Dictionary = MiniGameStyle.normalize(
		{"preset": MiniGameStyle.PRESET_CUSTOM, "material": "chrome"}
	)
	assert_str(style["material"]).is_equal(MiniGameStyle.MATERIAL_FLAT)
	assert_str(style["palette"]).is_equal(MiniGameStyle.PRESET_APP)
	assert_str(style["sounds"]).is_equal(MiniGameStyle.SOUNDS_APP)


func test_every_preset_names_a_valid_choice_for_every_part() -> void:
	for preset: String in MiniGameStyle.PRESETS:
		assert_bool(MiniGameStyle.PRESET_NAMES.has(preset)).is_true()
		var parts: Dictionary = MiniGameStyle.PRESET_PARTS[preset]
		for part: String in MiniGameStyle.PARTS:
			assert_bool(parts[part] in MiniGameStyle.PART_CHOICES[part]).is_true()


func test_no_style_comes_to_the_apps_own_parts() -> void:
	assert_dict(MiniGameStyle.parts_of({})).is_equal(
		MiniGameStyle.PRESET_PARTS[MiniGameStyle.PRESET_APP]
	)


func test_a_game_without_a_style_takes_the_journeys() -> void:
	var journey_style: Dictionary = {"preset": MiniGameStyle.PRESET_BRASS}
	var style: MiniGameStyle = MiniGameStyle.resolve(journey_style, {}, UITheme.COLOUR_MODE_OFF)
	assert_str(style.palette).is_equal(MiniGameStyle.PRESET_BRASS)
	assert_str(style.material).is_equal(MiniGameStyle.MATERIAL_BEVELLED)
	assert_str(style.frame).is_equal(MiniGameStyle.FRAME_DOUBLE)


func test_a_games_own_style_wins_over_the_journeys() -> void:
	var journey_style: Dictionary = {"preset": MiniGameStyle.PRESET_BRASS}
	var definition: Dictionary = {"style": {"preset": MiniGameStyle.PRESET_GLASS}}
	var style: MiniGameStyle = MiniGameStyle.resolve(
		journey_style, definition, UITheme.COLOUR_MODE_OFF
	)
	assert_str(style.palette).is_equal(MiniGameStyle.PRESET_GLASS)
	assert_str(style.particles).is_equal(MiniGameStyle.PARTICLES_BUBBLES)


# A game can ask for the app's own look inside a journey that uses another style.
func test_a_game_can_choose_the_apps_own_in_a_styled_journey() -> void:
	var journey_style: Dictionary = {"preset": MiniGameStyle.PRESET_STONE}
	var definition: Dictionary = {"style": {"preset": MiniGameStyle.PRESET_APP}}
	var style: MiniGameStyle = MiniGameStyle.resolve(
		journey_style, definition, UITheme.COLOUR_MODE_OFF
	)
	assert_str(style.palette).is_equal(MiniGameStyle.PRESET_APP)


# With no style anywhere, a game resolves to the colours its screen has always used.
func test_no_style_resolves_to_the_look_games_had_before_styles() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve({}, {}, UITheme.COLOUR_MODE_OFF)
	assert_str(style.material).is_equal(MiniGameStyle.MATERIAL_FLAT)
	assert_str(style.sounds).is_equal(MiniGameStyle.SOUNDS_APP)
	assert_bool(style.surface.is_equal_approx(UITheme.PANEL_BG_FORK)).is_true()
	assert_bool(style.accent.is_equal_approx(UITheme.MINIGAME)).is_true()
	assert_bool(style.edge.is_equal_approx(UITheme.MINIGAME)).is_true()


func test_a_games_accent_colour_replaces_the_palettes() -> void:
	var definition: Dictionary = {"accent_color": "#ff0000"}
	var styled: MiniGameStyle = MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_STONE}, definition, UITheme.COLOUR_MODE_OFF
	)
	assert_bool(styled.accent.is_equal_approx(Color.html("#ff0000"))).is_true()
	# Stone has an edge of its own, so only the accent changes.
	var stone: Dictionary = MiniGameStyle.palette_colours(MiniGameStyle.PRESET_STONE)
	assert_bool(styled.edge.is_equal_approx(stone["edge"])).is_true()


# The app's own panel has always been edged in the game's accent, so its edge follows a custom one.
func test_the_apps_own_edge_follows_a_games_accent() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve(
		{}, {"accent_color": "#ff0000"}, UITheme.COLOUR_MODE_OFF
	)
	assert_bool(style.edge.is_equal_approx(Color.html("#ff0000"))).is_true()


func test_a_bad_accent_colour_is_ignored() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve(
		{}, {"accent_color": "not a colour"}, UITheme.COLOUR_MODE_OFF
	)
	assert_bool(style.accent.is_equal_approx(UITheme.MINIGAME)).is_true()


# A style can't undo HIGH CONTRAST: its surfaces and edges give way, while its other parts stay.
func test_high_contrast_replaces_a_styles_surfaces_and_edges() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_PAPER}, {}, UITheme.COLOUR_MODE_HIGH_CONTRAST
	)
	assert_bool(style.surface.is_equal_approx(MiniGameStyle.HIGH_CONTRAST_SURFACE)).is_true()
	assert_bool(style.surface_deep.is_equal_approx(MiniGameStyle.HIGH_CONTRAST_SURFACE)).is_true()
	assert_bool(style.edge.is_equal_approx(MiniGameStyle.HIGH_CONTRAST_EDGE)).is_true()
	assert_str(style.material).is_equal(MiniGameStyle.MATERIAL_DRAWN)
	assert_str(style.particles).is_equal(MiniGameStyle.PARTICLES_PETALS)


func test_every_palette_has_every_role() -> void:
	for palette: String in MiniGameStyle.PALETTES:
		var colours: Dictionary = MiniGameStyle.palette_colours(palette)
		for role: String in ["surface", "surface_deep", "edge", "edge_light", "accent", "glow"]:
			assert_bool(colours[role] is Color).is_true()


# ── In the journey format ────────────────────────────────────────────────────


func test_a_game_definition_keeps_its_own_style() -> void:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": SafeCrackerGame.KIND, "style": {"preset": MiniGameStyle.PRESET_NEON}}
	)
	assert_dict(definition["style"]).is_equal({"preset": MiniGameStyle.PRESET_NEON})


func test_a_game_definition_without_a_style_takes_the_journeys() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(SafeCrackerGame.KIND)
	assert_dict(definition["style"]).is_empty()


# A Quick-Time Event has no panel, but takes the style's particles and sounds.
func test_a_quick_time_event_keeps_its_style_too() -> void:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": QuickTimeEventGame.KIND, "style": {"preset": MiniGameStyle.PRESET_BRASS}}
	)
	assert_dict(definition["style"]).is_equal({"preset": MiniGameStyle.PRESET_BRASS})


func test_a_games_style_survives_the_library_round_trip() -> void:
	var custom: Dictionary = {
		"preset": MiniGameStyle.PRESET_CUSTOM,
		"palette": MiniGameStyle.PRESET_GLASS,
		"material": MiniGameStyle.MATERIAL_GLOWING,
		"frame": MiniGameStyle.FRAME_THIN,
		"particles": MiniGameStyle.PARTICLES_EMBERS,
		"sounds": MiniGameStyle.SOUNDS_LOW,
	}
	var saved: Array = MiniGameLibrary.parse_library(
		[{"id": "mg_a", "kind": StopTheBarGame.KIND, "style": custom}]
	)
	var loaded: Array = MiniGameLibrary.parse_library(saved)
	assert_dict(loaded[0]["style"]).is_equal(custom)


# ── In a rendition ───────────────────────────────────────────────────────────


func test_a_rendition_round_trips_its_own_style() -> void:
	var rendition: Dictionary = {
		"name": "Extra",
		"parent_id": "j_parent",
		"nodes": {},
		"game_style": {"preset": MiniGameStyle.PRESET_NEON},
	}
	var disk: Dictionary = JourneyRendition.coerce_rendition(rendition)
	assert_dict(disk["GameStyle"]).is_equal({"preset": MiniGameStyle.PRESET_NEON})
	var back: Dictionary = JourneyRendition.parse_rendition(disk)
	assert_dict(back["game_style"]).is_equal({"preset": MiniGameStyle.PRESET_NEON})


# A rendition with no style of its own writes nothing, so it saves exactly as it did before styles.
func test_a_rendition_without_a_style_writes_none() -> void:
	var disk: Dictionary = JourneyRendition.coerce_rendition({"name": "Plain", "nodes": {}})
	assert_bool(disk.has("GameStyle")).is_false()
	assert_dict(JourneyRendition.parse_rendition(disk)["game_style"]).is_empty()


func test_a_renditions_own_style_replaces_its_parents() -> void:
	var parents: Dictionary = {"preset": MiniGameStyle.PRESET_STONE}
	var delta: Dictionary = {"game_style": {"preset": MiniGameStyle.PRESET_GLASS}}
	assert_dict(JourneyRendition.style_over(parents, delta)).is_equal(
		{"preset": MiniGameStyle.PRESET_GLASS}
	)


func test_a_rendition_without_a_style_plays_with_its_parents() -> void:
	var parents: Dictionary = {"preset": MiniGameStyle.PRESET_STONE}
	assert_dict(JourneyRendition.style_over(parents, {})).is_equal(parents)
	(
		assert_dict(JourneyRendition.style_over(parents, {"game_style": {"preset": "chrome"}}))
		. is_equal(parents)
	)


# Through a chain, the last rendition to set a style wins, and one that sets none passes it on.
func test_the_last_style_in_a_chain_wins() -> void:
	var style: Dictionary = {"preset": MiniGameStyle.PRESET_STONE}
	for delta: Dictionary in [
		{"game_style": {"preset": MiniGameStyle.PRESET_BRASS}},
		{},
		{"game_style": {"preset": MiniGameStyle.PRESET_PAPER}},
		{},
	]:
		style = JourneyRendition.style_over(style, delta)
	assert_dict(style).is_equal({"preset": MiniGameStyle.PRESET_PAPER})
