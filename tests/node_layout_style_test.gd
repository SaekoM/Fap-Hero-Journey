extends GdUnitTestSuite

# How a control arranged on a backdrop (NodeLayout) takes the journey's style: the style's plate, words and
# outline for a slot whose author gave it no colours, the author's own where they did, and nothing changed at all
# without a style.

const GOTHIC: Dictionary = {"preset": MiniGameStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": MiniGameStyle.PRESET_GIRLY}
const PLAIN_SLOT: Dictionary = {"backing": true, "show_outline": true}
const CHOICE: Dictionary = {"key": "choice_0", "label": "Left", "accent": Color(1.0, 0.0, 1.0)}


func _style_of(stored: Dictionary) -> MiniGameStyle:
	return MiniGameStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _same_box(a: StyleBoxFlat, b: StyleBoxFlat) -> bool:
	return (
		a.bg_color.is_equal_approx(b.bg_color)
		and a.border_color.is_equal_approx(b.border_color)
		and a.border_width_left == b.border_width_left
		and a.corner_radius_top_left == b.corner_radius_top_left
	)


# ── Without a style ──────────────────────────────────────────────────────────


# A journey with no style has the arranged controls it always had: UITheme's box, white words, a dark halo.
func test_without_a_style_a_control_is_exactly_uithemes() -> void:
	var accent: Color = CHOICE["accent"]
	for hovered: bool in [false, true]:
		var was: StyleBoxFlat = UITheme.layout_hotspot_style(accent, accent, true, hovered, true)
		(
			assert_bool(_same_box(NodeLayout.hotspot_box(PLAIN_SLOT, CHOICE, null, hovered), was))
			. is_true()
		)
	assert_bool(NodeLayout.has_style_plate(PLAIN_SLOT, null)).is_false()
	var words: Color = NodeLayout.words_colour(PLAIN_SLOT, null)
	assert_bool(words.is_equal_approx(UITheme.WHITE_SOFT)).is_true()


# ── Under a style ────────────────────────────────────────────────────────────


func test_a_slot_with_no_colours_takes_the_styles_plate_words_and_edge() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	assert_bool(NodeLayout.has_style_plate(PLAIN_SLOT, girly)).is_true()
	var box: StyleBoxFlat = NodeLayout.hotspot_box(PLAIN_SLOT, CHOICE, girly, false)
	assert_bool(Color(box.bg_color, 1.0).is_equal_approx(Color(girly.surface, 1.0))).is_true()
	assert_float(box.bg_color.a).is_equal_approx(NodeLayout.STYLE_PLATE_ALPHA, 0.001)
	assert_bool(Color(box.border_color, 1.0).is_equal_approx(Color(girly.edge, 1.0))).is_true()
	assert_int(box.corner_radius_top_left).is_equal(MiniGamePanel.BUTTON_ROUNDED_RADIUS)
	# Dark ink on a light plate.
	assert_bool(NodeLayout.words_colour(PLAIN_SLOT, girly).is_equal_approx(girly.text)).is_true()
	var contrast: float = UITheme.contrast_ratio(girly.text, Color(girly.surface, 1.0))
	assert_bool(contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


func test_under_the_pointer_the_outline_lights_to_the_accent() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var lit: StyleBoxFlat = NodeLayout.hotspot_box(PLAIN_SLOT, CHOICE, gothic, true)
	assert_bool(Color(lit.border_color, 1.0).is_equal_approx(Color(gothic.accent, 1.0))).is_true()
	assert_float(lit.bg_color.a).is_equal_approx(NodeLayout.STYLE_PLATE_HOVER_ALPHA, 0.001)


# A colour the author set on a slot still wins over the style.
func test_an_authors_own_colours_win() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var own: Dictionary = {
		"backing": true, "plate": "#336699", "outline": "#ffcc00", "text": "#ff0000"
	}
	assert_bool(NodeLayout.has_style_plate(own, gothic)).is_false()
	var box: StyleBoxFlat = NodeLayout.hotspot_box(own, CHOICE, gothic, true)
	var was: StyleBoxFlat = UITheme.layout_hotspot_style(
		Color.html("#336699"), Color.html("#ffcc00"), true, true, true
	)
	assert_bool(box.bg_color.is_equal_approx(was.bg_color)).is_true()
	assert_bool(box.border_color.is_equal_approx(was.border_color)).is_true()
	var words: Color = NodeLayout.words_colour(own, gothic)
	assert_bool(words.is_equal_approx(Color.html("#ff0000"))).is_true()


# A plate of the author's own colour is the app's dark plate, so the words on it stay white.
func test_words_on_an_authors_own_plate_stay_white() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var own_plate: Dictionary = {"backing": true, "plate": "#336699"}
	var words: Color = NodeLayout.words_colour(own_plate, girly)
	assert_bool(words.is_equal_approx(UITheme.WHITE_SOFT)).is_true()


# A slot with no plate sits straight on the painting: white words, and no plate for the style to colour.
func test_a_slot_with_no_plate_keeps_white_words() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var bare: Dictionary = {"backing": false, "show_outline": true}
	assert_bool(NodeLayout.has_style_plate(bare, girly)).is_false()
	var words: Color = NodeLayout.words_colour(bare, girly)
	assert_bool(words.is_equal_approx(UITheme.WHITE_SOFT)).is_true()
	assert_float(NodeLayout.hotspot_box(bare, CHOICE, girly, false).bg_color.a).is_equal(0.0)


# A shop slot's outline says owned, affordable or not: a style leaves it in that colour.
func test_an_accent_that_means_something_keeps_the_outline() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var owned: Dictionary = {
		"key": "slot_0", "accent": UITheme.TOXIC_GREEN, "accent_means_something": true
	}
	var outline: Color = NodeLayout.outline_colour(PLAIN_SLOT, owned, gothic, false)
	assert_bool(outline.is_equal_approx(UITheme.TOXIC_GREEN)).is_true()
	var decorative: Color = NodeLayout.outline_colour(PLAIN_SLOT, CHOICE, gothic, false)
	assert_bool(decorative.is_equal_approx(gothic.edge)).is_true()


func test_a_control_that_cant_be_pressed_is_quieter() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var resting: StyleBoxFlat = NodeLayout.hotspot_box(PLAIN_SLOT, CHOICE, gothic, false)
	var disabled: StyleBoxFlat = NodeLayout.disabled_hotspot_box(PLAIN_SLOT, CHOICE, gothic)
	assert_bool(disabled.border_color.a < resting.border_color.a).is_true()
	assert_int(disabled.border_width_left).is_equal(1)
	(
		assert_bool(Color(disabled.bg_color, 1.0).is_equal_approx(Color(gothic.surface_deep, 1.0)))
		. is_true()
	)


func test_dressing_a_control_gives_it_every_state() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var button: Button = auto_free(Button.new())
	NodeLayout.dress_hotspot(button, PLAIN_SLOT, CHOICE, gothic)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		assert_bool(button.has_theme_stylebox_override(state)).is_true()


# ── The words inside ─────────────────────────────────────────────────────────


func _lines_of(content: Control) -> Array:
	return content.find_children("*", "Label", true, false)


# On the style's plate the words need no halo; on a painting or the app's dark plate they keep it.
func test_words_on_the_styles_plate_have_no_halo() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var element: Dictionary = {"key": "a", "label": "Left", "sub": "2 rounds"}
	var plain: Control = auto_free(NodeLayout.make_hotspot_content(element, Color.WHITE))
	for line: Label in _lines_of(plain):
		var halo: Color = line.get_theme_color("font_outline_color")
		assert_bool(halo.is_equal_approx(NodeLayout.WORDS_OUTLINE)).is_true()
	var styled: Control = auto_free(NodeLayout.make_hotspot_content(element, girly.text, girly))
	assert_int(_lines_of(styled).size()).is_equal(2)
	for line: Label in _lines_of(styled):
		assert_float(line.get_theme_color("font_outline_color").a).is_equal(0.0)


func test_a_lock_line_can_be_read_on_a_light_plate() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var element: Dictionary = {"key": "a", "label": "Left", "locked_text": "REQUIRES KEY"}
	var content: Control = auto_free(NodeLayout.make_hotspot_content(element, girly.text, girly))
	var lock_line: Label = _lines_of(content)[-1]
	var contrast: float = UITheme.contrast_ratio(
		lock_line.get_theme_color("font_color"), Color(girly.surface, 1.0)
	)
	assert_bool(contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


func test_a_button_takes_its_frames_corners_through_one_rule() -> void:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.set_corner_radius_all(4)
	MiniGamePanel.give_button_corners(box, _style_of({"preset": MiniGameStyle.PRESET_STONE}))
	assert_int(box.corner_radius_top_left).is_equal(MiniGamePanel.BUTTON_NOTCH_SIZE)
	MiniGamePanel.give_button_corners(box, _style_of(GOTHIC))
	assert_int(box.corner_radius_top_left).is_equal(0)
