extends GdUnitTestSuite

# How a fork takes the journey's style: ForkStyle's rules, the screen's header and cards, and the style editor's
# picture of it (ForkSample).

const ForkScene = preload("res://scenes/fork_screen/ForkScreen.tscn")

const GOTHIC: Dictionary = {"preset": MiniGameStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": MiniGameStyle.PRESET_GIRLY}
const TWO_PATHS: Dictionary = {
	"title": "The crossroads",
	"paths": [{"name": "Left", "round_count": 2}, {"name": "Right", "round_count": 3}],
}


func _style_of(stored: Dictionary) -> MiniGameStyle:
	return MiniGameStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _fork(journey_style: Dictionary, fork_data: Dictionary = TWO_PATHS) -> Control:
	var screen: Control = auto_free(ForkScene.instantiate())
	screen.journey_style = journey_style
	screen.show_map_button = false
	add_child(screen)
	screen.setup(fork_data.duplicate(true))
	return screen


# ── The rules ────────────────────────────────────────────────────────────────


func test_the_header_is_a_panel_in_the_styles_frame() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var box: StyleBoxFlat = ForkStyle.header_box(gothic)
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	assert_float(box.content_margin_left).is_equal(float(ForkStyle.HEADER_PAD_X))
	var ground: Color = Color(gothic.surface, 1.0)
	var contrast: float = UITheme.contrast_ratio(ForkStyle.title_colour(gothic), ground)
	assert_bool(contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


# The words on a card stand on the style's surface, rising out of nothing over the picture.
func test_a_cards_fade_is_the_styles_surface() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var fade: Gradient = ForkStyle.card_fade(girly)
	assert_float(fade.get_color(0).a).is_equal(0.0)
	assert_float(fade.get_color(1).a).is_equal_approx(ForkStyle.FADE_STRENGTH, 0.001)
	assert_bool(Color(fade.get_color(1), 1.0).is_equal_approx(Color(girly.surface, 1.0))).is_true()


func test_a_cards_outline_is_the_frame_with_nothing_inside() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var outline: StyleBoxFlat = ForkStyle.card_frame_box(girly)
	assert_bool(outline.draw_center).is_false()
	assert_int(outline.corner_radius_top_left).is_equal(MiniGamePanel.ROUNDED_RADIUS)
	# The picture is cut to the same shape, solid and without the border.
	var shape: StyleBoxFlat = ForkStyle.card_mask_box(girly)
	assert_int(shape.corner_radius_top_left).is_equal(MiniGamePanel.ROUNDED_RADIUS)
	assert_int(shape.border_width_left).is_equal(0)
	assert_float(shape.bg_color.a).is_equal(1.0)


func test_a_choose_button_can_be_read_when_it_cant_be_pressed() -> void:
	for preset: String in [MiniGameStyle.PRESET_HORROR, MiniGameStyle.PRESET_GIRLY]:
		var style: MiniGameStyle = _style_of({"preset": preset})
		var button: Button = auto_free(Button.new())
		ForkStyle.style_choose_button(button, style)
		var box: StyleBoxFlat = button.get_theme_stylebox("disabled") as StyleBoxFlat
		var lettering: Color = button.get_theme_color("font_disabled_color")
		var contrast: float = UITheme.contrast_ratio(lettering, Color(box.bg_color, 1.0))
		assert_bool(contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


func test_a_selected_row_is_tinted_and_edged_more_heavily() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var row: Button = auto_free(Button.new())
	ForkStyle.style_list_row(row, gothic)
	var idle: StyleBoxFlat = row.get_theme_stylebox("normal") as StyleBoxFlat
	var selected: StyleBoxFlat = row.get_theme_stylebox("pressed") as StyleBoxFlat
	assert_bool(idle.bg_color.is_equal_approx(gothic.surface_deep)).is_true()
	assert_bool(selected.bg_color.is_equal_approx(gothic.surface_deep)).is_false()
	assert_bool(selected.border_width_left > idle.border_width_left).is_true()


# ── The screen ───────────────────────────────────────────────────────────────


# A journey with no style has the fork it always had: the title straight on the backdrop, in the app's colours.
func test_without_a_style_the_title_stays_where_it_was() -> void:
	var screen: Control = _fork({})
	assert_object(screen._fork_title.get_parent()).is_same(screen._center_box)
	var title_colour: Color = screen._fork_title.get_theme_color("font_color")
	assert_bool(title_colour.is_equal_approx(UITheme.WHITE_SOFT)).is_true()
	assert_int(screen._cards[0].clip_children).is_equal(CanvasItem.CLIP_CHILDREN_DISABLED)


func test_under_a_style_the_title_sits_on_a_header_panel() -> void:
	var screen: Control = _fork(GOTHIC)
	var gothic: MiniGameStyle = MiniGameStyle.resolve(GOTHIC, {}, UITheme.colour_mode)
	var header: PanelContainer = screen._center_box.get_child(0) as PanelContainer
	assert_object(header).is_not_null()
	assert_bool(header.is_ancestor_of(screen._fork_title)).is_true()
	assert_bool(header.is_ancestor_of(screen._fork_sub)).is_true()
	assert_str(screen._fork_title.text).is_equal("THE CROSSROADS")
	var title_colour: Color = screen._fork_title.get_theme_color("font_color")
	assert_bool(title_colour.is_equal_approx(ForkStyle.title_colour(gothic))).is_true()
	# The cards are still the row under it.
	assert_bool(screen._center_box.is_ancestor_of(screen._cards_row)).is_true()
	assert_bool(screen._cards_row.get_index() > header.get_index()).is_true()


func test_under_a_style_a_card_is_cut_to_the_frame_and_its_button_is_the_styles() -> void:
	var screen: Control = _fork(GIRLY)
	var girly: MiniGameStyle = MiniGameStyle.resolve(GIRLY, {}, UITheme.colour_mode)
	assert_int(screen._cards.size()).is_equal(2)
	assert_int(screen._cards[0].clip_children).is_equal(CanvasItem.CLIP_CHILDREN_ONLY)
	var button: Button = screen._choose_buttons[0]
	var box: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
	assert_bool(box.bg_color.is_equal_approx(girly.surface_deep)).is_true()
	assert_int(box.corner_radius_top_left).is_equal(MiniGamePanel.BUTTON_ROUNDED_RADIUS)


# What a colour means is kept: it is only made readable on the style's surface.
func test_meaning_colours_are_kept_and_made_readable() -> void:
	var plain: Control = _fork({})
	assert_bool(plain._meaning_colour(UITheme.SUCCESS).is_equal_approx(UITheme.SUCCESS)).is_true()
	var screen: Control = _fork(GIRLY)
	var girly: MiniGameStyle = MiniGameStyle.resolve(GIRLY, {}, UITheme.colour_mode)
	var shown: Color = screen._meaning_colour(UITheme.COIN)
	var contrast: float = UITheme.contrast_ratio(shown, Color(girly.surface, 1.0))
	assert_bool(contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


# ── The style editor's picture of it ─────────────────────────────────────────


func _sample(stored: Dictionary) -> ForkSample:
	var sample: ForkSample = auto_free(ForkSample.new())
	add_child(sample)
	sample.size = Vector2(560.0, 420.0)
	sample.show_style(stored)
	return sample


func test_the_sample_puts_the_title_on_a_panel_only_under_a_style() -> void:
	var styled: ForkSample = _sample(GOTHIC)
	assert_bool(styled.is_styled()).is_true()
	assert_bool(styled._content.get_child(0) is PanelContainer).is_true()
	var plain: ForkSample = _sample({})
	assert_bool(plain.is_styled()).is_false()
	assert_bool(plain._content.get_child(0) is PanelContainer).is_false()


func test_the_sample_shows_three_cards_and_rebuilds_for_each_style() -> void:
	var sample: ForkSample = _sample(GOTHIC)
	var cards: Node = sample._content.get_child(1)
	assert_int(cards.get_child_count()).is_equal(ForkSample.CARD_NAMES.size())
	var first_content: Node = sample._content
	sample.show_style(GIRLY)
	assert_object(sample._content).is_not_same(first_content)
	for preset: String in MiniGameStyle.PRESETS:
		sample.show_style({"preset": preset})
		assert_int(sample._content.get_child(1).get_child_count()).is_equal(3)
