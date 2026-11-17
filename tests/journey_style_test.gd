extends GdUnitTestSuite

# The mini-games' style (JourneyStyle): what a stored style normalizes to, which style a game ends up with, and
# what a resolved style holds.


func test_nothing_stored_is_no_style() -> void:
	assert_dict(JourneyStyle.normalize({})).is_empty()
	assert_dict(JourneyStyle.normalize(null)).is_empty()
	assert_dict(JourneyStyle.normalize("stone")).is_empty()


func test_a_preset_keeps_only_its_name() -> void:
	var style: Dictionary = JourneyStyle.normalize(
		{"preset": JourneyStyle.PRESET_STONE, "material": "glossy", "junk": 1}
	)
	assert_dict(style).is_equal({"preset": JourneyStyle.PRESET_STONE})


func test_an_unknown_preset_is_no_style() -> void:
	assert_dict(JourneyStyle.normalize({"preset": "chrome"})).is_empty()


func test_a_custom_style_keeps_all_five_parts() -> void:
	var style: Dictionary = (
		JourneyStyle
		. normalize(
			{
				"preset": JourneyStyle.PRESET_CUSTOM,
				"palette": JourneyStyle.PRESET_NEON,
				"material": JourneyStyle.MATERIAL_ROUGH,
				"frame": JourneyStyle.FRAME_DOUBLE,
				"particles": JourneyStyle.PARTICLES_PETALS,
				"sounds": JourneyStyle.SOUNDS_HIGH,
			}
		)
	)
	assert_str(style["preset"]).is_equal(JourneyStyle.PRESET_CUSTOM)
	assert_str(style["palette"]).is_equal(JourneyStyle.PRESET_NEON)
	assert_str(style["material"]).is_equal(JourneyStyle.MATERIAL_ROUGH)
	assert_str(style["frame"]).is_equal(JourneyStyle.FRAME_DOUBLE)
	assert_str(style["particles"]).is_equal(JourneyStyle.PARTICLES_PETALS)
	assert_str(style["sounds"]).is_equal(JourneyStyle.SOUNDS_HIGH)


func test_a_custom_style_fills_a_bad_part_from_the_apps_own() -> void:
	var style: Dictionary = JourneyStyle.normalize(
		{"preset": JourneyStyle.PRESET_CUSTOM, "material": "chrome"}
	)
	assert_str(style["material"]).is_equal(JourneyStyle.MATERIAL_FLAT)
	assert_str(style["palette"]).is_equal(JourneyStyle.PRESET_APP)
	assert_str(style["sounds"]).is_equal(JourneyStyle.SOUNDS_APP)


func test_every_preset_names_a_valid_choice_for_every_part() -> void:
	for preset: String in JourneyStyle.PRESETS:
		assert_bool(JourneyStyle.PRESET_NAMES.has(preset)).is_true()
		var parts: Dictionary = JourneyStyle.PRESET_PARTS[preset]
		for part: String in JourneyStyle.PARTS:
			assert_bool(parts[part] in JourneyStyle.PART_CHOICES[part]).is_true()


func test_no_style_comes_to_the_apps_own_parts() -> void:
	assert_dict(JourneyStyle.parts_of({})).is_equal(
		JourneyStyle.PRESET_PARTS[JourneyStyle.PRESET_APP]
	)


func test_a_game_without_a_style_takes_the_journeys() -> void:
	var journey_style: Dictionary = {"preset": JourneyStyle.PRESET_BRASS}
	var style: JourneyStyle = JourneyStyle.resolve(journey_style, {}, UITheme.COLOUR_MODE_OFF)
	assert_str(style.palette).is_equal(JourneyStyle.PRESET_BRASS)
	assert_str(style.material).is_equal(JourneyStyle.MATERIAL_BEVELLED)
	assert_str(style.frame).is_equal(JourneyStyle.FRAME_DOUBLE)


# With no style anywhere, a game resolves to the colours its screen has always used.
func test_no_style_resolves_to_the_look_games_had_before_styles() -> void:
	var style: JourneyStyle = JourneyStyle.resolve({}, {}, UITheme.COLOUR_MODE_OFF)
	assert_str(style.material).is_equal(JourneyStyle.MATERIAL_FLAT)
	assert_str(style.sounds).is_equal(JourneyStyle.SOUNDS_APP)
	assert_bool(style.surface.is_equal_approx(UITheme.PANEL_BG_FORK)).is_true()
	assert_bool(style.accent.is_equal_approx(UITheme.MINIGAME)).is_true()
	assert_bool(style.edge.is_equal_approx(UITheme.MINIGAME)).is_true()


func test_a_games_accent_colour_replaces_the_palettes() -> void:
	var definition: Dictionary = {"accent_color": "#ff0000"}
	var styled: JourneyStyle = JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_STONE}, definition, UITheme.COLOUR_MODE_OFF
	)
	assert_bool(styled.accent.is_equal_approx(Color.html("#ff0000"))).is_true()
	# Stone has an edge of its own, so only the accent changes.
	var stone: Dictionary = JourneyStyle.palette_colours(JourneyStyle.PRESET_STONE)
	assert_bool(styled.edge.is_equal_approx(stone["edge"])).is_true()


# The app's own panel has always been edged in the game's accent, so its edge follows a custom one.
func test_the_apps_own_edge_follows_a_games_accent() -> void:
	var style: JourneyStyle = JourneyStyle.resolve(
		{}, {"accent_color": "#ff0000"}, UITheme.COLOUR_MODE_OFF
	)
	assert_bool(style.edge.is_equal_approx(Color.html("#ff0000"))).is_true()


func test_a_bad_accent_colour_is_ignored() -> void:
	var style: JourneyStyle = JourneyStyle.resolve(
		{}, {"accent_color": "not a colour"}, UITheme.COLOUR_MODE_OFF
	)
	assert_bool(style.accent.is_equal_approx(UITheme.MINIGAME)).is_true()


# A style can't undo HIGH CONTRAST: its surfaces and edges give way, while its other parts stay.
func test_high_contrast_replaces_a_styles_surfaces_and_edges() -> void:
	var style: JourneyStyle = JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_PAPER}, {}, UITheme.COLOUR_MODE_HIGH_CONTRAST
	)
	assert_bool(style.surface.is_equal_approx(JourneyStyle.HIGH_CONTRAST_SURFACE)).is_true()
	assert_bool(style.surface_deep.is_equal_approx(JourneyStyle.HIGH_CONTRAST_SURFACE)).is_true()
	assert_bool(style.edge.is_equal_approx(JourneyStyle.HIGH_CONTRAST_EDGE)).is_true()
	assert_str(style.material).is_equal(JourneyStyle.MATERIAL_DRAWN)
	assert_str(style.particles).is_equal(JourneyStyle.PARTICLES_PETALS)


func test_every_palette_has_every_role() -> void:
	for palette: String in JourneyStyle.PALETTES:
		var colours: Dictionary = JourneyStyle.palette_colours(palette)
		for role: String in ["surface", "surface_deep", "edge", "edge_light", "accent", "glow"]:
			assert_bool(colours[role] is Color).is_true()


# ── In the journey format ────────────────────────────────────────────────────

# ── In a rendition ───────────────────────────────────────────────────────────


func test_a_rendition_round_trips_its_own_style() -> void:
	var rendition: Dictionary = {
		"name": "Extra",
		"parent_id": "j_parent",
		"nodes": {},
		"journey_style": {"preset": JourneyStyle.PRESET_NEON},
	}
	var disk: Dictionary = JourneyRendition.coerce_rendition(rendition)
	assert_dict(disk[JourneyStyle.JOURNEY_KEY]).is_equal({"preset": JourneyStyle.PRESET_NEON})
	var back: Dictionary = JourneyRendition.parse_rendition(disk)
	assert_dict(back["journey_style"]).is_equal({"preset": JourneyStyle.PRESET_NEON})


# A rendition with no style of its own writes nothing, so it saves exactly as it did before styles.
func test_a_rendition_without_a_style_writes_none() -> void:
	var disk: Dictionary = JourneyRendition.coerce_rendition({"name": "Plain", "nodes": {}})
	assert_bool(disk.has(JourneyStyle.JOURNEY_KEY)).is_false()
	assert_dict(JourneyRendition.parse_rendition(disk)["journey_style"]).is_empty()


func test_a_renditions_own_style_replaces_its_parents() -> void:
	var parents: Dictionary = {"preset": JourneyStyle.PRESET_STONE}
	var delta: Dictionary = {"journey_style": {"preset": JourneyStyle.PRESET_GLASS}}
	assert_dict(JourneyRendition.style_over(parents, delta)).is_equal(
		{"preset": JourneyStyle.PRESET_GLASS}
	)


func test_a_rendition_without_a_style_plays_with_its_parents() -> void:
	var parents: Dictionary = {"preset": JourneyStyle.PRESET_STONE}
	assert_dict(JourneyRendition.style_over(parents, {})).is_equal(parents)
	(
		assert_dict(JourneyRendition.style_over(parents, {"journey_style": {"preset": "chrome"}}))
		. is_equal(parents)
	)


# Through a chain, the last rendition to set a style wins, and one that sets none passes it on.
func test_the_last_style_in_a_chain_wins() -> void:
	var style: Dictionary = {"preset": JourneyStyle.PRESET_STONE}
	for delta: Dictionary in [
		{"journey_style": {"preset": JourneyStyle.PRESET_BRASS}},
		{},
		{"journey_style": {"preset": JourneyStyle.PRESET_PAPER}},
		{},
	]:
		style = JourneyRendition.style_over(style, delta)
	assert_dict(style).is_equal({"preset": JourneyStyle.PRESET_PAPER})


# ── The journey style: new presets, the author's own colours, the file's key ──


func test_the_four_newer_presets_bring_their_new_frames_and_particles() -> void:
	var gothic: Dictionary = JourneyStyle.PRESET_PARTS[JourneyStyle.PRESET_GOTHIC]
	assert_str(gothic["frame"]).is_equal(JourneyStyle.FRAME_ORNATE)
	assert_str(gothic["particles"]).is_equal(JourneyStyle.PARTICLES_ASH)
	var horror: Dictionary = JourneyStyle.PRESET_PARTS[JourneyStyle.PRESET_HORROR]
	assert_str(horror["particles"]).is_equal(JourneyStyle.PARTICLES_DRIPS)
	var girly: Dictionary = JourneyStyle.PRESET_PARTS[JourneyStyle.PRESET_GIRLY]
	assert_str(girly["frame"]).is_equal(JourneyStyle.FRAME_ROUNDED)
	assert_str(girly["particles"]).is_equal(JourneyStyle.PARTICLES_HEARTS)
	var cyberpunk: Dictionary = JourneyStyle.PRESET_PARTS[JourneyStyle.PRESET_CYBERPUNK]
	assert_str(cyberpunk["particles"]).is_equal(JourneyStyle.PARTICLES_GLITCH)


func test_every_palette_has_a_name() -> void:
	for palette: String in JourneyStyle.PALETTES:
		assert_bool(JourneyStyle.PALETTE_NAMES.has(palette)).is_true()


func test_own_colours_are_kept_only_with_the_own_palette() -> void:
	var own: Dictionary = (
		JourneyStyle
		. normalize(
			{
				"preset": JourneyStyle.PRESET_CUSTOM,
				"palette": JourneyStyle.PALETTE_OWN,
				"colours": {"surface": "FFEEDD", "edge": "#123456", "accent": "not a colour"},
			}
		)
	)
	assert_str(own["colours"]["surface"]).is_equal("#ffeedd")
	assert_str(own["colours"]["edge"]).is_equal("#123456")
	# A colour that can't be read, and one never given, take their defaults.
	assert_str(own["colours"]["accent"]).is_equal(JourneyStyle.DEFAULT_OWN_COLOURS["accent"])
	assert_str(own["colours"]["glow"]).is_equal(JourneyStyle.DEFAULT_OWN_COLOURS["glow"])
	var stone: Dictionary = (
		JourneyStyle
		. normalize(
			{
				"preset": JourneyStyle.PRESET_CUSTOM,
				"palette": JourneyStyle.PRESET_STONE,
				"colours": {"surface": "#ffeedd"},
			}
		)
	)
	assert_bool(stone.has("colours")).is_false()


func _own_style(colours: Dictionary) -> JourneyStyle:
	return (
		JourneyStyle
		. resolve(
			{
				"preset": JourneyStyle.PRESET_CUSTOM,
				"palette": JourneyStyle.PALETTE_OWN,
				"colours": colours,
			},
			{},
			UITheme.COLOUR_MODE_OFF
		)
	)


func test_own_colours_become_the_styles_surface_edge_accent_and_glow() -> void:
	var style: JourneyStyle = _own_style(
		{"surface": "#102030", "edge": "#405060", "accent": "#ff8800", "glow": "#00ffaa"}
	)
	assert_bool(style.surface.is_equal_approx(Color.html("#102030"))).is_true()
	assert_bool(style.edge.is_equal_approx(Color.html("#405060"))).is_true()
	assert_bool(style.accent.is_equal_approx(Color.html("#ff8800"))).is_true()
	assert_bool(style.glow.is_equal_approx(Color.html("#00ffaa"))).is_true()
	# The deeper surface is worked out, and is darker.
	assert_bool(style.surface_deep.get_luminance() < style.surface.get_luminance()).is_true()


# Whatever surface an author picks, the text on it can be read.
func test_text_can_be_read_on_any_surface_an_author_picks() -> void:
	for surface: String in ["#000000", "#ffffff", "#808080", "#ffe3ee", "#3355aa", "#aa3333"]:
		var style: JourneyStyle = _own_style({"surface": surface})
		var ground: Color = Color.html(surface)
		var text_contrast: float = UITheme.contrast_ratio(style.text, ground)
		var dim_contrast: float = UITheme.contrast_ratio(style.text_dim, ground)
		assert_bool(text_contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()
		assert_bool(dim_contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


func test_high_contrast_replaces_an_authors_own_surface_too() -> void:
	var style: JourneyStyle = (
		JourneyStyle
		. resolve(
			{
				"preset": JourneyStyle.PRESET_CUSTOM,
				"palette": JourneyStyle.PALETTE_OWN,
				"colours": {"surface": "#ffe3ee"},
			},
			{},
			UITheme.COLOUR_MODE_HIGH_CONTRAST
		)
	)
	assert_bool(style.surface.is_equal_approx(JourneyStyle.HIGH_CONTRAST_SURFACE)).is_true()


func test_a_presets_colours_can_be_taken_as_an_authors_own() -> void:
	var own: Dictionary = JourneyStyle.own_colours_from(JourneyStyle.PRESET_NEON)
	var neon: Dictionary = JourneyStyle.palette_colours(JourneyStyle.PRESET_NEON)
	for role: String in JourneyStyle.OWN_COLOUR_ROLES:
		assert_bool(Color.html(own[role]).is_equal_approx(neon[role])).is_true()


func test_a_vivid_colour_near_a_meaning_colour_is_named() -> void:
	assert_str(JourneyStyle.meaning_near(UITheme.DANGER)).is_equal("danger")
	assert_str(JourneyStyle.meaning_near(UITheme.SUCCESS)).is_equal("success")
	assert_str(JourneyStyle.meaning_near(Color.html("#29f0ff"))).is_empty()
	# Too grey or too dark to be taken for anything.
	assert_str(JourneyStyle.meaning_near(Color.html("#8a7f7f"))).is_empty()
	assert_str(JourneyStyle.meaning_near(Color.html("#200000"))).is_empty()


func test_a_style_is_summed_up_by_its_preset_or_by_what_it_is_made_of() -> void:
	assert_str(JourneyStyle.summary({})).is_equal("The app's own")
	assert_str(JourneyStyle.summary({"preset": JourneyStyle.PRESET_GOTHIC})).is_equal("Gothic")
	var custom: String = (
		JourneyStyle
		. summary(
			{
				"preset": JourneyStyle.PRESET_CUSTOM,
				"palette": JourneyStyle.PALETTE_OWN,
				"frame": JourneyStyle.FRAME_ORNATE,
			}
		)
	)
	assert_str(custom).starts_with("Custom: Your own colours")
	assert_str(custom).contains("Ornate")


func test_a_journeys_style_is_read_from_its_new_key_or_its_former_one() -> void:
	var neon: Dictionary = {"preset": JourneyStyle.PRESET_NEON}
	var brass: Dictionary = {"preset": JourneyStyle.PRESET_BRASS}
	assert_dict(JourneyStyle.stored_in({"Style": neon})).is_equal(neon)
	assert_dict(JourneyStyle.stored_in({"GameStyle": brass})).is_equal(brass)
	assert_dict(JourneyStyle.stored_in({"Style": neon, "GameStyle": brass})).is_equal(neon)
	assert_dict(JourneyStyle.stored_in({})).is_empty()


func test_a_rendition_saved_with_the_former_key_keeps_its_style() -> void:
	var disk: Dictionary = JourneyRendition.coerce_rendition({"name": "Older", "nodes": {}})
	disk[JourneyStyle.FORMER_JOURNEY_KEY] = {"preset": JourneyStyle.PRESET_NEON}
	var back: Dictionary = JourneyRendition.parse_rendition(disk)
	assert_dict(back["journey_style"]).is_equal({"preset": JourneyStyle.PRESET_NEON})


# ── The player's switch ──────────────────────────────────────────────────────


func test_with_journey_styles_off_a_journey_has_no_style() -> void:
	var stone: Dictionary = {"preset": JourneyStyle.PRESET_STONE}
	assert_dict(StyleInEffect.shown_to_player(stone, true)).is_equal(stone)
	assert_dict(StyleInEffect.shown_to_player(stone, false)).is_empty()


# ── A mini-game has no style of its own ──────────────────────────────────────


# A game takes the style it is resolved with. A style left on it by an earlier build is ignored.
func test_a_style_left_on_a_game_is_ignored() -> void:
	var game: Dictionary = {"style": {"preset": JourneyStyle.PRESET_GLASS}}
	var style: JourneyStyle = JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_BRASS}, game, UITheme.COLOUR_MODE_OFF
	)
	assert_str(style.palette).is_equal(JourneyStyle.PRESET_BRASS)
	var loaded: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": SafeCrackerGame.KIND, "style": {"preset": JourneyStyle.PRESET_NEON}}
	)
	assert_bool(loaded.has("style")).is_false()


func test_with_journey_styles_off_a_game_loses_its_accent() -> void:
	var game: Dictionary = {"kind": SafeCrackerGame.KIND, "accent_color": "#ff0000"}
	assert_dict(StyleInEffect.game_shown_to_player(game, true)).is_equal(game)
	var plain: Dictionary = StyleInEffect.game_shown_to_player(game, false)
	assert_bool(plain.has("accent_color")).is_false()
	assert_str(plain["kind"]).is_equal(SafeCrackerGame.KIND)
	# The game the journey holds is left as it was.
	assert_bool(game.has("accent_color")).is_true()


# ── A place's own look ───────────────────────────────────────────────────────

const CRYPT: Dictionary = {"id": "crypt", "name": "The crypt", "style": {"preset": "gothic"}}
const GARDEN: Dictionary = {"id": "garden", "name": "The garden", "style": {}}


func _journey_with_files() -> Dictionary:
	return {
		"preset": JourneyStyle.PRESET_STONE,
		"font": "fonts/Blackletter.ttf",
		"own_sounds": {"click": "sfx/click.wav"},
	}


func test_a_node_in_a_place_with_a_look_takes_it() -> void:
	var shown: Dictionary = StyleInEffect.at_place(
		{"preset": JourneyStyle.PRESET_STONE}, [CRYPT, GARDEN], {"setting": "crypt"}, true
	)
	assert_str(shown["preset"]).is_equal(JourneyStyle.PRESET_GOTHIC)


func test_a_node_in_a_place_without_a_look_or_in_no_place_takes_the_journeys() -> void:
	var journeys: Dictionary = {"preset": JourneyStyle.PRESET_STONE}
	for node: Dictionary in [{"setting": "garden"}, {"setting": "gone"}, {}]:
		var shown: Dictionary = StyleInEffect.at_place(journeys, [CRYPT, GARDEN], node, true)
		assert_dict(shown).is_equal(journeys)


# A place has a look only: the typeface and the sounds heard there are still the journey's.
func test_a_places_look_keeps_the_journeys_files() -> void:
	var shown: Dictionary = StyleInEffect.at_place(
		_journey_with_files(), [CRYPT], {"setting": "crypt"}, true
	)
	assert_str(shown["preset"]).is_equal(JourneyStyle.PRESET_GOTHIC)
	assert_str(shown["font"]).is_equal("fonts/Blackletter.ttf")
	assert_dict(shown["own_sounds"]).is_equal({"click": "sfx/click.wav"})


func test_with_journey_styles_off_a_place_has_no_look_either() -> void:
	var shown: Dictionary = StyleInEffect.at_place(
		_journey_with_files(), [CRYPT], {"setting": "crypt"}, false
	)
	assert_dict(shown).is_empty()


# A place can pick the app's own look in a styled journey, and its screens are then the app's.
func test_a_place_can_be_the_apps_own_in_a_styled_journey() -> void:
	var plain_place: Dictionary = {"id": "office", "style": {"preset": JourneyStyle.PRESET_APP}}
	var shown: Dictionary = StyleInEffect.at_place(
		{"preset": JourneyStyle.PRESET_STONE}, [plain_place], {"setting": "office"}, true
	)
	assert_bool(StyleInEffect.brings_a_look(shown)).is_false()


func test_a_look_only_style_carries_no_files() -> void:
	var look: Dictionary = JourneyStyle.look_only(_journey_with_files())
	assert_dict(look).is_equal({"preset": JourneyStyle.PRESET_STONE})
	assert_dict(JourneyStyle.look_only({})).is_empty()
	assert_dict(JourneyStyle.look_only(null)).is_empty()


func test_a_places_look_is_saved_and_loaded_without_files() -> void:
	var place: Dictionary = {
		"id": "crypt",
		"name": "The crypt",
		"style": {"preset": JourneyStyle.PRESET_GOTHIC, "font": "fonts/Blackletter.ttf"},
	}
	var disk: Dictionary = JourneyData.coerce_journey_setting(place)
	assert_dict(disk["Style"]).is_equal({"preset": JourneyStyle.PRESET_GOTHIC})
	var back: Dictionary = JourneyData.parse_journey_setting(disk)
	assert_dict(back["style"]).is_equal({"preset": JourneyStyle.PRESET_GOTHIC})


# A place without a look saves exactly as it did before places had one.
func test_a_place_without_a_look_writes_none() -> void:
	var disk: Dictionary = JourneyData.coerce_journey_setting(
		{"id": "garden", "name": "The garden"}
	)
	assert_bool(disk.has("Style")).is_false()
	assert_dict(JourneyData.parse_journey_setting(disk)["style"]).is_empty()


# ── A journey made of parts: each rendition's style belongs to its own nodes ──

const STONE_BASE: Dictionary = {"preset": "stone"}
const GOTHIC_PART: Dictionary = {"preset": "gothic"}


func test_only_the_nodes_a_rendition_adds_take_its_style() -> void:
	var part_styles: Dictionary = {}
	var nodes_below: Dictionary = {"gate": {}, "stall": {}}
	var nodes_now: Dictionary = {"gate": {}, "stall": {}, "crypt": {}, "altar": {}}
	JourneyRendition.note_part_style(part_styles, nodes_now, nodes_below, GOTHIC_PART, STONE_BASE)
	assert_dict(part_styles).is_equal({"crypt": GOTHIC_PART, "altar": GOTHIC_PART})


# A rendition with no style of its own looks like the base, so its nodes need no record.
func test_a_part_that_looks_like_the_base_records_nothing() -> void:
	var part_styles: Dictionary = {}
	JourneyRendition.note_part_style(
		part_styles, {"gate": {}, "crypt": {}}, {"gate": {}}, STONE_BASE, STONE_BASE
	)
	assert_dict(part_styles).is_empty()


# Part 1 keeps part 1's look when part 2 is laid over it.
func test_a_node_takes_the_style_of_the_part_it_belongs_to() -> void:
	var journey: Dictionary = {"journey_style": STONE_BASE, "part_styles": {"crypt": GOTHIC_PART}}
	assert_dict(StyleInEffect.part_style(journey, "gate")).is_equal(STONE_BASE)
	assert_dict(StyleInEffect.part_style(journey, "crypt")).is_equal(GOTHIC_PART)
	# Before any node is played, and in a journey that isn't made of parts, it is the journey's.
	assert_dict(StyleInEffect.part_style(journey, "")).is_equal(STONE_BASE)
	assert_dict(StyleInEffect.part_style({"journey_style": STONE_BASE}, "gate")).is_equal(
		STONE_BASE
	)


# A third part with no style of its own carries on the second's; a part can also go back to the app's own.
func test_parts_stack_and_each_keeps_its_own() -> void:
	var part_styles: Dictionary = {}
	var tip: Dictionary = JourneyRendition.style_over(STONE_BASE, {"journey_style": GOTHIC_PART})
	JourneyRendition.note_part_style(part_styles, {"a": {}, "b": {}}, {"a": {}}, tip, STONE_BASE)
	tip = JourneyRendition.style_over(tip, {})
	JourneyRendition.note_part_style(
		part_styles, {"a": {}, "b": {}, "c": {}}, {"a": {}, "b": {}}, tip, STONE_BASE
	)
	assert_dict(part_styles["c"]).is_equal(GOTHIC_PART)
	var plain: Dictionary = {"preset": JourneyStyle.PRESET_APP}
	tip = JourneyRendition.style_over(tip, {"journey_style": plain})
	JourneyRendition.note_part_style(
		part_styles,
		{"a": {}, "b": {}, "c": {}, "d": {}},
		{"a": {}, "b": {}, "c": {}},
		tip,
		STONE_BASE
	)
	assert_dict(part_styles["d"]).is_equal(plain)
	assert_bool(part_styles.has("a")).is_false()


# ── The presets added later ──────────────────────────────────────────────────

const NEWER_PRESETS: Array[String] = [
	JourneyStyle.PRESET_NOIR,
	JourneyStyle.PRESET_VAPORWAVE,
	JourneyStyle.PRESET_TAVERN,
	JourneyStyle.PRESET_CONSOLE,
	JourneyStyle.PRESET_PASTEL,
	JourneyStyle.PRESET_ROYAL,
	JourneyStyle.PRESET_OCEAN,
	JourneyStyle.PRESET_WINTER,
]


func test_every_preset_has_a_name_a_palette_and_its_parts() -> void:
	for preset: String in JourneyStyle.PRESETS:
		assert_bool(JourneyStyle.PRESET_NAMES.has(preset)).is_true()
		assert_bool(JourneyStyle.PALETTES.has(preset)).is_true()
		assert_bool(JourneyStyle.PRESET_PARTS.has(preset)).is_true()
		assert_str(str(JourneyStyle.PRESET_PARTS[preset][JourneyStyle.PART_PALETTE])).is_equal(
			preset
		)


# A preset that fell through to the app's own colours would look like no style at all.
func test_every_newer_preset_has_colours_of_its_own() -> void:
	var apps_own: Dictionary = JourneyStyle.palette_colours(JourneyStyle.PRESET_APP)
	var surfaces_seen: Dictionary = {}
	for preset: String in NEWER_PRESETS:
		var colours: Dictionary = JourneyStyle.palette_colours(preset)
		assert_bool((colours["surface"] as Color).is_equal_approx(apps_own["surface"])).is_false()
		var surface: String = (colours["surface"] as Color).to_html(false)
		assert_bool(surfaces_seen.has(surface)).is_false()
		surfaces_seen[surface] = true


# Between them the newer presets show every material, frame and kind of particle that came with them.
func test_the_newer_presets_show_every_part_that_came_with_them() -> void:
	var used: Dictionary = {}
	for preset: String in NEWER_PRESETS:
		for part: String in JourneyStyle.PARTS:
			used[str(JourneyStyle.PRESET_PARTS[preset][part])] = true
	for choice: String in [
		JourneyStyle.MATERIAL_BRUSHED,
		JourneyStyle.MATERIAL_HATCHED,
		JourneyStyle.MATERIAL_HALFTONE,
		JourneyStyle.MATERIAL_OUTLINE,
		JourneyStyle.MATERIAL_BANDED,
		JourneyStyle.MATERIAL_FROSTED,
		JourneyStyle.FRAME_BEVELLED,
		JourneyStyle.FRAME_STITCHED,
		JourneyStyle.FRAME_RIVETED,
		JourneyStyle.FRAME_CHAMFERED,
		JourneyStyle.FRAME_BANNER,
		JourneyStyle.FRAME_PILL,
		JourneyStyle.PARTICLES_SNOW,
		JourneyStyle.PARTICLES_RAIN,
		JourneyStyle.PARTICLES_CONFETTI,
		JourneyStyle.PARTICLES_STARS,
		JourneyStyle.PARTICLES_SMOKE,
		JourneyStyle.PARTICLES_FEATHERS,
		JourneyStyle.PARTICLES_FIREFLIES,
		JourneyStyle.PARTICLES_LIGHTNING,
	]:
		assert_bool(used.has(choice)).is_true()
