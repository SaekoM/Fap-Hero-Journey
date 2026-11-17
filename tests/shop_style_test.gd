extends GdUnitTestSuite

# How the shop, the inventory and the checkpoint's card take the journey's style: the rules of ShopStyle,
# InventoryStyle and CheckpointStyle, and the style editor's picture of a shop (ShopSample).

const GOTHIC: Dictionary = {"preset": MiniGameStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": MiniGameStyle.PRESET_GIRLY}


func _style_of(stored: Dictionary) -> MiniGameStyle:
	return MiniGameStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _can_be_read(colour: Color, ground: Color) -> bool:
	return UITheme.contrast_ratio(colour, Color(ground, 1.0)) >= UITheme.MIN_TEXT_CONTRAST


# ── The shop ─────────────────────────────────────────────────────────────────


func test_the_shops_panel_is_the_styles_with_the_room_it_always_had() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var box: StyleBoxFlat = ShopStyle.panel_box(gothic)
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	assert_float(box.content_margin_left).is_equal(float(ShopStyle.PANEL_PAD_X))
	assert_float(box.content_margin_top).is_equal(float(ShopStyle.PANEL_PAD_Y))


# An owned card sits deeper and is edged in the colour that means owned, not the style's edge.
func test_an_owned_card_is_told_apart() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var offered: StyleBoxFlat = ShopStyle.card_box(gothic, false)
	var owned: StyleBoxFlat = ShopStyle.card_box(gothic, true)
	assert_bool(offered.bg_color.is_equal_approx(gothic.surface_card)).is_true()
	assert_bool(owned.bg_color.is_equal_approx(gothic.surface_deep)).is_true()
	assert_bool(owned.border_color.is_equal_approx(offered.border_color)).is_false()
	assert_float(offered.content_margin_left).is_equal(0.0)


func test_a_card_takes_the_frames_corners() -> void:
	var girly: StyleBoxFlat = ShopStyle.card_box(_style_of(GIRLY), false)
	assert_int(girly.corner_radius_top_left).is_equal(MiniGamePanel.ROUNDED_RADIUS)


# Coins, owned, insufficient and success keep their colours, readable where they sit, on every preset.
func test_meaning_colours_can_be_read_on_every_presets_deep_surface() -> void:
	var meanings: Array[Color] = [
		UITheme.COIN, UITheme.TOXIC_GREEN, UITheme.DANGER, UITheme.SUCCESS
	]
	for preset: String in MiniGameStyle.PRESETS:
		if preset == MiniGameStyle.PRESET_APP:
			continue  # the app's own look keeps the colours it has always had
		var style: MiniGameStyle = _style_of({"preset": preset})
		for meaning: Color in meanings:
			var shown: Color = ShopStyle.on_deep(meaning, style)
			assert_bool(_can_be_read(shown, style.surface_deep)).is_true()


# On a dark style a meaning colour that already reads is left exactly as it is.
func test_a_meaning_colour_that_reads_is_left_alone() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	assert_bool(ShopStyle.on_deep(UITheme.COIN, gothic).is_equal_approx(UITheme.COIN)).is_true()


func test_the_coin_badge_and_the_banner_sit_on_the_deep_surface() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var badge: StyleBoxFlat = ShopStyle.coin_badge_box(girly)
	assert_bool(badge.bg_color.is_equal_approx(girly.surface_deep)).is_true()
	var toast: StyleBoxFlat = ShopStyle.toast_box(girly)
	assert_bool(toast.bg_color.is_equal_approx(girly.surface_deep)).is_true()
	assert_int(toast.border_width_left).is_equal(ShopStyle.TOAST_BORDER)


# ── Buttons that can be disabled ─────────────────────────────────────────────


func test_a_disabled_button_can_still_be_read() -> void:
	for preset: String in MiniGameStyle.PRESETS:
		if preset == MiniGameStyle.PRESET_APP:
			continue  # the app's own buttons are UITheme's
		var style: MiniGameStyle = _style_of({"preset": preset})
		var button: Button = auto_free(Button.new())
		MiniGamePanel.style_disableable_button(button, style.accent, style)
		var box: StyleBoxFlat = button.get_theme_stylebox("disabled") as StyleBoxFlat
		(
			assert_bool(_can_be_read(button.get_theme_color("font_disabled_color"), box.bg_color))
			. is_true()
		)


func test_dressing_a_panel_gives_it_the_box() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var panel: PanelContainer = auto_free(PanelContainer.new())
	var box: StyleBoxFlat = ShopStyle.panel_box(gothic)
	MiniGamePanel.dress(panel, box, gothic)
	assert_object(panel.get_theme_stylebox("panel")).is_same(box)
	# Ornate draws over its box, so the panel is told to.
	assert_bool(panel.draw.get_connections().size() > 0).is_true()
	var plain: PanelContainer = auto_free(PanelContainer.new())
	var stone: MiniGameStyle = _style_of({"preset": MiniGameStyle.PRESET_STONE})
	MiniGamePanel.dress(plain, ShopStyle.panel_box(stone), stone)
	assert_int(plain.draw.get_connections().size()).is_equal(0)


# ── The inventory ────────────────────────────────────────────────────────────


# The drawer is docked to the side of the screen, so it takes the style's colours but no frame.
func test_the_drawer_is_solid_and_edged_down_one_side() -> void:
	var girly: MiniGameStyle = _style_of(GIRLY)
	var box: StyleBoxFlat = InventoryStyle.drawer_box(girly)
	assert_float(box.bg_color.a).is_equal(1.0)
	assert_int(box.border_width_left).is_equal(InventoryStyle.DRAWER_EDGE_WIDTH)
	assert_int(box.border_width_right).is_equal(0)
	assert_int(box.corner_radius_top_left).is_equal(0)


# An item's class keeps its colour on its row's stripe, whatever the style.
func test_a_row_is_striped_in_its_class_colour() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var buff: StyleBoxFlat = InventoryStyle.row_box(UITheme.TOXIC_GREEN, gothic)
	var debuff: StyleBoxFlat = InventoryStyle.row_box(UITheme.ERROR_SOFT, gothic)
	assert_int(buff.border_width_left).is_equal(InventoryStyle.ROW_STRIPE_WIDTH)
	assert_bool(buff.border_color.is_equal_approx(debuff.border_color)).is_false()
	assert_bool(buff.bg_color.is_equal_approx(gothic.surface_card)).is_true()
	var contrast: float = UITheme.contrast_ratio(buff.border_color, Color(buff.bg_color, 1.0))
	assert_bool(contrast >= UITheme.MIN_UI_CONTRAST).is_true()


# ── The checkpoint ───────────────────────────────────────────────────────────


func test_the_checkpoints_card_is_dressed_in_the_style() -> void:
	var gothic: MiniGameStyle = _style_of(GOTHIC)
	var panel: PanelContainer = auto_free(PanelContainer.new())
	var title: Label = auto_free(Label.new())
	CheckpointStyle.dress_card(panel, title, gothic)
	var box: StyleBoxFlat = panel.get_theme_stylebox("panel") as StyleBoxFlat
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	assert_float(box.content_margin_left).is_equal(float(CheckpointStyle.PAD_X))
	assert_bool(_can_be_read(title.get_theme_color("font_color"), gothic.surface)).is_true()


# ── The style editor's picture of a shop ─────────────────────────────────────


func _sample(stored: Dictionary) -> ShopSample:
	var sample: ShopSample = auto_free(ShopSample.new())
	add_child(sample)
	sample.size = Vector2(560.0, 420.0)
	sample.show_style(stored)
	return sample


func test_the_sample_knows_a_style_from_none_and_builds_for_each() -> void:
	assert_bool(_sample({}).is_styled()).is_false()
	var sample: ShopSample = _sample(GOTHIC)
	assert_bool(sample.is_styled()).is_true()
	for preset: String in MiniGameStyle.PRESETS:
		sample.show_style({"preset": preset})
		assert_object(sample._content).is_not_null()
		assert_bool(sample._content is PanelContainer).is_true()


# The picture shows the three things a buy button can say.
func test_the_sample_shows_buy_owned_and_insufficient() -> void:
	var said: Array = []
	var sample: ShopSample = _sample(GIRLY)
	for item: Dictionary in ShopSample.ITEMS:
		var button: Button = auto_free(sample._make_buy_button(item))
		said.append(button.text)
	assert_array(said).contains_exactly(["> BUY", "✕ INSUFFICIENT", "✓ OWNED"])
