extends GdUnitTestSuite

# The cover between two nodes (TransitionStyle): the kind of transition a style asks for, and how the cover is
# drawn for it. Its colour is tested with the round's display (hud_style_test).

# Styles that differ in nothing but their transition, so a test of a kind doesn't depend on what a preset picks.
const IRIS: Dictionary = {
	"preset": JourneyStyle.PRESET_CUSTOM,
	"palette": JourneyStyle.PRESET_STONE,
	"transition": JourneyStyle.TRANSITION_IRIS,
}
const WIPE: Dictionary = {
	"preset": JourneyStyle.PRESET_CUSTOM,
	"palette": JourneyStyle.PRESET_STONE,
	"transition": JourneyStyle.TRANSITION_WIPE,
}
const DISSOLVE: Dictionary = {
	"preset": JourneyStyle.PRESET_CUSTOM,
	"palette": JourneyStyle.PRESET_STONE,
	"transition": JourneyStyle.TRANSITION_DISSOLVE,
}


func _style_of(stored: Dictionary) -> JourneyStyle:
	return JourneyStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _cover() -> ColorRect:
	var cover: ColorRect = auto_free(ColorRect.new())
	cover.size = Vector2(1600.0, 900.0)
	return cover


func _progress_of(cover: ColorRect) -> float:
	return float((cover.material as ShaderMaterial).get_shader_parameter("progress"))


# ── The kind a style asks for ────────────────────────────────────────────────


func test_every_preset_has_the_transition_the_owner_picked() -> void:
	var picked: Dictionary = {
		JourneyStyle.PRESET_APP: JourneyStyle.TRANSITION_FADE,
		JourneyStyle.PRESET_STONE: JourneyStyle.TRANSITION_FADE,
		JourneyStyle.PRESET_BRASS: JourneyStyle.TRANSITION_CLOCK,
		JourneyStyle.PRESET_NEON: JourneyStyle.TRANSITION_SCANLINES,
		JourneyStyle.PRESET_PAPER: JourneyStyle.TRANSITION_PAGE_TURN,
		JourneyStyle.PRESET_GLASS: JourneyStyle.TRANSITION_SHATTER,
		JourneyStyle.PRESET_GOTHIC: JourneyStyle.TRANSITION_BURN,
		JourneyStyle.PRESET_HORROR: JourneyStyle.TRANSITION_DRIP,
		JourneyStyle.PRESET_GIRLY: JourneyStyle.TRANSITION_IRIS_HEART,
		JourneyStyle.PRESET_CYBERPUNK: JourneyStyle.TRANSITION_GLITCH,
	}
	for preset: String in picked:
		assert_str(_style_of({"preset": preset}).transition).is_equal(picked[preset])


func test_the_apps_own_look_always_fades() -> void:
	assert_str(TransitionStyle.kind_of(_style_of({}))).is_equal(JourneyStyle.TRANSITION_FADE)
	assert_str(TransitionStyle.kind_of(_style_of(IRIS))).is_equal(JourneyStyle.TRANSITION_IRIS)


# A custom style saved before transitions were a part has none stored, and fades.
func test_a_custom_style_saved_without_a_transition_fades() -> void:
	var older: Dictionary = {
		"preset": JourneyStyle.PRESET_CUSTOM,
		"palette": JourneyStyle.PRESET_STONE,
		"frame": "notched"
	}
	var stored: Dictionary = JourneyStyle.normalize(older)
	assert_str(str(stored[JourneyStyle.PART_TRANSITION])).is_equal(JourneyStyle.TRANSITION_FADE)
	assert_str(_style_of(older).transition).is_equal(JourneyStyle.TRANSITION_FADE)


func test_a_custom_style_keeps_the_transition_it_picks() -> void:
	var custom: Dictionary = {
		"preset": JourneyStyle.PRESET_CUSTOM,
		"palette": JourneyStyle.PRESET_STONE,
		"transition": JourneyStyle.TRANSITION_WIPE,
	}
	assert_str(_style_of(custom).transition).is_equal(JourneyStyle.TRANSITION_WIPE)
	var unknown: Dictionary = custom.duplicate()
	unknown["transition"] = "spiral"
	assert_str(_style_of(unknown).transition).is_equal(JourneyStyle.TRANSITION_FADE)


# A place's look is a look and no files, and a transition is part of a look.
func test_a_places_look_brings_its_own_transition() -> void:
	var journey: Dictionary = DISSOLVE
	var settings: Array = [{"id": "club", "style": WIPE}]
	var in_the_club: Dictionary = StyleInEffect.at_place(
		journey, settings, {"setting": "club"}, true
	)
	assert_str(_style_of(in_the_club).transition).is_equal(JourneyStyle.TRANSITION_WIPE)
	var elsewhere: Dictionary = StyleInEffect.at_place(journey, settings, {}, true)
	assert_str(_style_of(elsewhere).transition).is_equal(JourneyStyle.TRANSITION_DISSOLVE)


# A fade blends with the clip's own fade to and from black; the other kinds would read as a second effect, so
# under them the picture is left lit.
func test_only_a_fade_dims_the_picture_under_it() -> void:
	assert_bool(TransitionStyle.keeps_the_picture_lit(_style_of({}))).is_false()
	(
		assert_bool(
			TransitionStyle.keeps_the_picture_lit(_style_of({"preset": JourneyStyle.PRESET_STONE}))
		)
		. is_false()
	)
	for stored: Dictionary in [IRIS, WIPE, DISSOLVE]:
		assert_bool(TransitionStyle.keeps_the_picture_lit(_style_of(stored))).is_true()


# A fade is drawn as far closed as it is, as it always was. The other kinds ease into their movement and out of
# it, and still start open, end shut and pass the middle at the middle.
func test_only_the_kinds_that_move_ease_their_movement() -> void:
	var fade: JourneyStyle = _style_of({})
	for amount: float in [0.0, 0.25, 0.5, 0.75, 1.0]:
		assert_float(TransitionStyle.shown_amount(fade, amount)).is_equal(amount)
	for stored: Dictionary in [IRIS, WIPE, DISSOLVE]:
		var look: JourneyStyle = _style_of(stored)
		assert_float(TransitionStyle.shown_amount(look, 0.0)).is_equal(0.0)
		assert_float(TransitionStyle.shown_amount(look, 1.0)).is_equal(1.0)
		assert_float(TransitionStyle.shown_amount(look, 0.5)).is_equal_approx(0.5, 0.001)
		assert_float(TransitionStyle.shown_amount(look, 0.25)).is_less(0.25)
		assert_float(TransitionStyle.shown_amount(look, 0.75)).is_greater(0.75)


# ── Every kind ───────────────────────────────────────────────────────────────


# A kind is a name for the picker, a number for the shader and a rule in the shader for that number. One left
# out would show in a journey as a kind that does nothing, or as the wrong one.
func test_every_kind_has_a_name_a_number_and_a_rule_in_the_shader() -> void:
	var numbers_seen: Dictionary = {}
	for kind: String in JourneyStyle.TRANSITIONS:
		assert_bool(JourneyStyle.TRANSITION_NAMES.has(kind)).is_true()
		if kind == JourneyStyle.TRANSITION_FADE:
			assert_bool(TransitionStyle.KIND_NUMBERS.has(kind)).is_false()
			continue
		assert_bool(TransitionStyle.KIND_NUMBERS.has(kind)).is_true()
		var number: int = int(TransitionStyle.KIND_NUMBERS[kind])
		assert_bool(numbers_seen.has(number)).is_false()
		numbers_seen[number] = true
	assert_int(TransitionStyle.KIND_NUMBERS.size()).is_equal(JourneyStyle.TRANSITIONS.size() - 1)
	# The last number is the shader's final `else`; every other one is asked for by name.
	var last_number: int = TransitionStyle.KIND_NUMBERS.size()
	for number: int in numbers_seen:
		assert_bool(number >= 1 and number <= last_number).is_true()
		if number != last_number:
			assert_bool(TransitionStyle.SHADER_CODE.contains("kind == %d)" % number)).is_true()


func test_no_two_kinds_share_a_name() -> void:
	var names_seen: Dictionary = {}
	for kind: String in JourneyStyle.TRANSITIONS:
		var shown_name: String = str(JourneyStyle.TRANSITION_NAMES[kind])
		assert_bool(names_seen.has(shown_name)).is_false()
		names_seen[shown_name] = true


func test_a_custom_style_keeps_any_kind_it_picks() -> void:
	for kind: String in JourneyStyle.TRANSITIONS:
		var custom: Dictionary = WIPE.duplicate()
		custom["transition"] = kind
		assert_str(_style_of(custom).transition).is_equal(kind)


# ── The sound it makes ───────────────────────────────────────────────────────


# Every kind but a fade makes one of the app's sounds, and each of those exists closing and opening.
func test_every_kind_but_a_fade_makes_a_sound_the_app_has() -> void:
	for kind: String in JourneyStyle.TRANSITIONS:
		var custom: Dictionary = WIPE.duplicate()
		custom["transition"] = kind
		var cover_sound: String = TransitionStyle.sound_of(_style_of(custom))
		if kind == JourneyStyle.TRANSITION_FADE:
			assert_str(cover_sound).is_equal(UISound.TRANSITION_SILENT)
			continue
		assert_bool(TransitionStyle.SOUNDS.has(cover_sound)).is_true()
	for cover_sound: String in TransitionStyle.SOUNDS:
		var closing: String = UISound.TRANSITION_SOUND + cover_sound
		assert_bool(UISound.GAME_BLIPS.has(closing)).is_true()
		assert_bool(UISound.GAME_BLIPS.has(closing + UISound.TRANSITION_OPENING)).is_true()


# A journey with no style sounds as it always has.
func test_the_apps_own_look_makes_no_sound() -> void:
	assert_str(TransitionStyle.sound_of(_style_of({}))).is_equal(UISound.TRANSITION_SILENT)
	(
		assert_bool(UISound.GAME_BLIPS.has(UISound.TRANSITION_SOUND + UISound.TRANSITION_SILENT))
		. is_false()
	)


# The opening is the softer of the two.
func test_a_cover_opens_more_quietly_than_it_closes() -> void:
	for cover_sound: String in TransitionStyle.SOUNDS:
		var closing: Array = UISound.GAME_BLIPS[UISound.TRANSITION_SOUND + cover_sound]
		var opening: Array = UISound.GAME_BLIPS[
			UISound.TRANSITION_SOUND + cover_sound + UISound.TRANSITION_OPENING
		]
		assert_bool(float(opening[2]) < float(closing[2])).is_true()
	assert_bool(UISound.TRANSITION_OPENING_OWN_DB < 0.0).is_true()


# A journey's own TRANSITION recording stands in for every one of them, the silent one of a fade included.
func test_a_journeys_own_recording_stands_in_for_every_transition_sound() -> void:
	var every_sound: Array[String] = TransitionStyle.SOUNDS.duplicate()
	every_sound.append(UISound.TRANSITION_SILENT)
	for cover_sound: String in every_sound:
		for ending: String in ["", UISound.TRANSITION_OPENING]:
			var kind: String = UISound.TRANSITION_SOUND + cover_sound + ending
			assert_str(str(UISound.JOURNEY_SOUND_SLOTS.get(kind, ""))).is_equal(
				JourneyStyle.SOUND_TRANSITION
			)
			assert_bool(kind in UISound.GAME_SOUNDS).is_true()


# ── How the cover is drawn ───────────────────────────────────────────────────


# A fade is the cover's opacity and nothing else, exactly as it was before there were kinds.
func test_a_fade_is_only_the_covers_opacity() -> void:
	var cover: ColorRect = _cover()
	TransitionStyle.dress(cover, _style_of({}))
	assert_object(cover.material).is_null()
	TransitionStyle.set_covered(cover, 0.4)
	assert_float(cover.modulate.a).is_equal_approx(0.4, 0.001)
	TransitionStyle.set_covered(cover, 1.0)
	assert_float(cover.modulate.a).is_equal(1.0)
	TransitionStyle.set_covered(cover, 0.0)
	assert_float(cover.modulate.a).is_equal(0.0)


func test_the_other_kinds_are_drawn_by_a_shader() -> void:
	for stored: Dictionary in [IRIS, WIPE, DISSOLVE]:
		var cover: ColorRect = _cover()
		var look: JourneyStyle = _style_of(stored)
		TransitionStyle.dress(cover, look)
		var drawn_by: ShaderMaterial = cover.material as ShaderMaterial
		assert_object(drawn_by).is_not_null()
		assert_int(int(drawn_by.get_shader_parameter("kind"))).is_equal(
			int(TransitionStyle.KIND_NUMBERS[look.transition])
		)


# The shader decides what is hidden, so the rect is simply there or not: fully open, it must not be drawn at all.
func test_a_shaders_cover_is_gone_when_open_and_whole_when_closed() -> void:
	var cover: ColorRect = _cover()
	TransitionStyle.dress(cover, _style_of(WIPE))
	TransitionStyle.set_covered(cover, 0.0)
	assert_float(cover.modulate.a).is_equal(0.0)
	TransitionStyle.set_covered(cover, 0.3)
	assert_float(cover.modulate.a).is_equal(1.0)
	assert_float(_progress_of(cover)).is_equal_approx(0.3, 0.001)
	TransitionStyle.set_covered(cover, 1.0, true)
	assert_float(_progress_of(cover)).is_equal(1.0)
	assert_bool(bool((cover.material as ShaderMaterial).get_shader_parameter("opening"))).is_true()
	# Past either end is held at the end.
	TransitionStyle.set_covered(cover, 1.7)
	assert_float(_progress_of(cover)).is_equal(1.0)


# Crossing from a place that wipes to one that fades, the cover gives up its shader and stays closed.
func test_a_cover_changes_kind_while_it_is_closed() -> void:
	var cover: ColorRect = _cover()
	TransitionStyle.dress(cover, _style_of(WIPE))
	TransitionStyle.set_covered(cover, 1.0)
	TransitionStyle.dress(cover, _style_of({}))
	TransitionStyle.set_covered(cover, 1.0)
	assert_object(cover.material).is_null()
	assert_float(cover.modulate.a).is_equal(1.0)
	# And back again: the shader is given the new kind.
	TransitionStyle.dress(cover, _style_of(IRIS))
	TransitionStyle.set_covered(cover, 1.0)
	assert_int(int((cover.material as ShaderMaterial).get_shader_parameter("kind"))).is_equal(
		int(TransitionStyle.KIND_NUMBERS[JourneyStyle.TRANSITION_IRIS])
	)
	assert_float(_progress_of(cover)).is_equal(1.0)


func test_the_cover_knows_the_screens_shape_for_a_round_iris() -> void:
	var cover: ColorRect = _cover()
	TransitionStyle.dress(cover, _style_of(IRIS))
	TransitionStyle.set_covered(cover, 0.5)
	var aspect: float = float((cover.material as ShaderMaterial).get_shader_parameter("aspect"))
	assert_float(aspect).is_equal_approx(1600.0 / 900.0, 0.001)


# The shader is drawn once before it is needed, by a rect nobody can see.
func test_the_shader_is_warmed_up_by_a_rect_with_no_colour() -> void:
	var host: Control = auto_free(Control.new())
	add_child(host)
	TransitionStyle.warm_up(host)
	assert_int(host.get_child_count()).is_equal(1)
	var warmer: ColorRect = host.get_child(0) as ColorRect
	assert_float(warmer.color.a).is_equal(0.0)
	assert_object((warmer.material as ShaderMaterial).shader).is_not_null()
	assert_int(warmer.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
