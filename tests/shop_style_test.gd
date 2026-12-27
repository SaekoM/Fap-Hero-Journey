extends GdUnitTestSuite

# How the shop, the inventory and the checkpoint's card take the journey's style: the rules of ShopStyle,
# InventoryStyle and CheckpointStyle, and the style editor's picture of a shop (ShopSample).

const GOTHIC: Dictionary = {"preset": JourneyStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": JourneyStyle.PRESET_GIRLY}


func _style_of(stored: Dictionary) -> JourneyStyle:
	return JourneyStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


func _can_be_read(colour: Color, ground: Color) -> bool:
	return UITheme.contrast_ratio(colour, Color(ground, 1.0)) >= UITheme.MIN_TEXT_CONTRAST


# ── The shop ─────────────────────────────────────────────────────────────────


func test_the_shops_panel_is_the_styles_with_the_room_it_always_had() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var box: StyleBoxFlat = ShopStyle.panel_box(gothic)
	assert_bool(box.bg_color.is_equal_approx(gothic.surface)).is_true()
	assert_float(box.content_margin_left).is_equal(float(ShopStyle.PANEL_PAD_X))
	assert_float(box.content_margin_top).is_equal(float(ShopStyle.PANEL_PAD_Y))


# An owned card sits deeper and is edged in the colour that means owned, not the style's edge.
func test_an_owned_card_is_told_apart() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var offered: StyleBoxFlat = ShopStyle.card_box(gothic, false)
	var owned: StyleBoxFlat = ShopStyle.card_box(gothic, true)
	assert_bool(offered.bg_color.is_equal_approx(gothic.surface_card)).is_true()
	assert_bool(owned.bg_color.is_equal_approx(gothic.surface_deep)).is_true()
	assert_bool(owned.border_color.is_equal_approx(offered.border_color)).is_false()
	assert_float(offered.content_margin_left).is_equal(0.0)


func test_a_card_takes_the_frames_corners() -> void:
	var girly: StyleBoxFlat = ShopStyle.card_box(_style_of(GIRLY), false)
	assert_int(girly.corner_radius_top_left).is_equal(StylePanel.ROUNDED_RADIUS)


# Coins, owned, insufficient and success keep their colours, readable where they sit, on every preset.
func test_meaning_colours_can_be_read_on_every_presets_deep_surface() -> void:
	var meanings: Array[Color] = [
		UITheme.COIN, UITheme.TOXIC_GREEN, UITheme.DANGER, UITheme.SUCCESS
	]
	for preset: String in JourneyStyle.PRESETS:
		if preset == JourneyStyle.PRESET_APP:
			continue  # the app's own look keeps the colours it has always had
		var style: JourneyStyle = _style_of({"preset": preset})
		for meaning: Color in meanings:
			var shown: Color = ShopStyle.on_deep(meaning, style)
			assert_bool(_can_be_read(shown, style.surface_deep)).is_true()


# On a dark style a meaning colour that already reads is left exactly as it is.
func test_a_meaning_colour_that_reads_is_left_alone() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	assert_bool(ShopStyle.on_deep(UITheme.COIN, gothic).is_equal_approx(UITheme.COIN)).is_true()


func test_the_coin_badge_and_the_banner_sit_on_the_deep_surface() -> void:
	var girly: JourneyStyle = _style_of(GIRLY)
	var badge: StyleBoxFlat = ShopStyle.coin_badge_box(girly)
	assert_bool(badge.bg_color.is_equal_approx(girly.surface_deep)).is_true()
	var toast: StyleBoxFlat = ShopStyle.toast_box(girly)
	assert_bool(toast.bg_color.is_equal_approx(girly.surface_deep)).is_true()
	assert_int(toast.border_width_left).is_equal(ShopStyle.TOAST_BORDER)


# ── Buttons that can be disabled ─────────────────────────────────────────────


func test_a_disabled_button_can_still_be_read() -> void:
	for preset: String in JourneyStyle.PRESETS:
		if preset == JourneyStyle.PRESET_APP:
			continue  # the app's own buttons are UITheme's
		var style: JourneyStyle = _style_of({"preset": preset})
		var button: Button = auto_free(Button.new())
		StylePanel.style_disableable_button(button, style.accent, style)
		var box: StyleBoxFlat = button.get_theme_stylebox("disabled") as StyleBoxFlat
		(
			assert_bool(_can_be_read(button.get_theme_color("font_disabled_color"), box.bg_color))
			. is_true()
		)


func test_dressing_a_panel_gives_it_the_box() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var panel: PanelContainer = auto_free(PanelContainer.new())
	var box: StyleBoxFlat = ShopStyle.panel_box(gothic)
	StylePanel.dress(panel, box, gothic)
	assert_object(panel.get_theme_stylebox("panel")).is_same(box)
	# Ornate draws over its box, so the panel is told to.
	assert_bool(panel.draw.get_connections().size() > 0).is_true()
	var plain: PanelContainer = auto_free(PanelContainer.new())
	var stone: JourneyStyle = _style_of({"preset": JourneyStyle.PRESET_STONE})
	StylePanel.dress(plain, ShopStyle.panel_box(stone), stone)
	assert_int(plain.draw.get_connections().size()).is_equal(0)


# ── The inventory ────────────────────────────────────────────────────────────


# The drawer is docked to the side of the screen, so it takes the style's colours but no frame.
func test_the_drawer_is_solid_and_edged_down_one_side() -> void:
	var girly: JourneyStyle = _style_of(GIRLY)
	var box: StyleBoxFlat = InventoryStyle.drawer_box(girly)
	assert_float(box.bg_color.a).is_equal(1.0)
	assert_int(box.border_width_left).is_equal(InventoryStyle.DRAWER_EDGE_WIDTH)
	assert_int(box.border_width_right).is_equal(0)
	assert_int(box.corner_radius_top_left).is_equal(0)


# An item's class keeps its colour on its row's stripe, whatever the style.
func test_a_row_is_striped_in_its_class_colour() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var buff: StyleBoxFlat = InventoryStyle.row_box(UITheme.TOXIC_GREEN, gothic)
	var debuff: StyleBoxFlat = InventoryStyle.row_box(UITheme.ERROR_SOFT, gothic)
	assert_int(buff.border_width_left).is_equal(InventoryStyle.ROW_STRIPE_WIDTH)
	assert_bool(buff.border_color.is_equal_approx(debuff.border_color)).is_false()
	assert_bool(buff.bg_color.is_equal_approx(gothic.surface_card)).is_true()
	var contrast: float = UITheme.contrast_ratio(buff.border_color, Color(buff.bg_color, 1.0))
	assert_bool(contrast >= UITheme.MIN_UI_CONTRAST).is_true()


# A style whose buttons have `feel`, on the Stone palette.
func _style_with_feel(feel: String) -> JourneyStyle:
	return _style_of(
		{
			"preset": JourneyStyle.PRESET_CUSTOM,
			"palette": JourneyStyle.PRESET_STONE,
			"buttons": feel,
		}
	)


func _row_in(feel: String, state: String) -> StyleBoxFlat:
	return InventoryStyle.row_boxes(UITheme.TOXIC_GREEN, _style_with_feel(feel))[state]


# With no style a row is the one box it has always been, and never answers the pointer.
func test_the_apps_own_row_is_one_box_in_every_state() -> void:
	var plain: StyleBoxFlat = StyleBoxFlat.new()
	var boxes: Dictionary = InventoryStyle.row_boxes(
		UITheme.TOXIC_GREEN, JourneyStyle.app_style(), plain
	)
	for state: String in InventoryStyle.ROW_STATES:
		assert_object(boxes[state]).is_same(plain)
	assert_int(InventoryStyle.gap_between_rows(JourneyStyle.app_style())).is_equal(
		InventoryStyle.APPS_OWN_GAP_BETWEEN_ROWS
	)
	(
		assert_bool(
			InventoryStyle.room_inside_a_row(JourneyStyle.app_style()) == InventoryStyle.ROW_PAD
		)
		. is_true()
	)


# A row is clicked, so under any style it answers the pointer, and at rest it is the row it was.
func test_a_styled_row_tints_towards_its_class_under_the_pointer() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var boxes: Dictionary = InventoryStyle.row_boxes(UITheme.TOXIC_GREEN, gothic)
	var resting: StyleBoxFlat = boxes["normal"]
	var under_pointer: StyleBoxFlat = boxes["hover"]
	var pressed: StyleBoxFlat = boxes["pressed"]
	assert_bool(resting.bg_color.is_equal_approx(gothic.surface_card)).is_true()
	assert_bool(under_pointer.bg_color.is_equal_approx(resting.bg_color)).is_false()
	assert_bool(pressed.bg_color.is_equal_approx(under_pointer.bg_color)).is_false()
	for state: String in InventoryStyle.ROW_STATES:
		var box: StyleBoxFlat = boxes[state]
		assert_bool(box.border_width_left >= InventoryStyle.ROW_STRIPE_WIDTH).is_true()


func test_a_row_takes_the_styles_button_feel() -> void:
	assert_int(_row_in(JourneyStyle.BUTTONS_UNDERLINE, "hover").border_width_bottom).is_equal(
		StylePanel.FEEL_UNDERLINE_WIDTH
	)
	assert_int(_row_in(JourneyStyle.BUTTONS_LIFT, "normal").border_width_bottom).is_equal(
		StylePanel.FEEL_LIFT_RESTING_LEDGE
	)
	assert_bool(_row_in(JourneyStyle.BUTTONS_GLOW, "hover").shadow_size > 0).is_true()
	assert_float(_row_in(JourneyStyle.BUTTONS_GROW, "hover").expand_margin_left).is_equal(
		StylePanel.FEEL_GROW_BY
	)
	assert_int(_row_in(JourneyStyle.BUTTONS_SOFTEN, "hover").corner_radius_top_left).is_equal(
		StylePanel.FEEL_SOFTEN_RADIUS
	)


# A feel moves a row's words by moving its box's margins, which only works while they stay real margins: a
# negative one means "none set" to Godot. And the row must not change size as the pointer crosses it.
func test_no_feel_changes_the_room_a_row_takes() -> void:
	for feel: String in JourneyStyle.BUTTON_FEELS:
		var room: float = float(InventoryStyle.ROW_PAD.y) * 2.0
		for state: String in InventoryStyle.ROW_STATES:
			var box: StyleBoxFlat = _row_in(feel, state)
			(
				assert_bool(box.content_margin_top >= 0.0 and box.content_margin_bottom >= 0.0)
				. is_true()
			)
			assert_float(box.content_margin_top + box.content_margin_bottom).is_equal_approx(
				room, 0.001
			)
			assert_float(box.content_margin_left).is_equal(float(InventoryStyle.ROW_PAD.x))


# Invert fills a row with its class colour, and every kind of word on it must still be read there.
func test_under_invert_a_rows_words_are_readable_on_its_class_colour() -> void:
	var style: JourneyStyle = _style_with_feel(JourneyStyle.BUTTONS_INVERT)
	var boxes: Dictionary = InventoryStyle.row_boxes(UITheme.TOXIC_GREEN, style)
	var stripe: Color = InventoryStyle.stripe_colour(UITheme.TOXIC_GREEN, style)
	assert_bool((boxes["hover"] as StyleBoxFlat).bg_color.is_equal_approx(stripe)).is_true()
	for state: String in ["hover", "pressed"]:
		var box: StyleBoxFlat = boxes[state]
		for words: Color in [style.text, style.text_dim, style.accent, stripe]:
			var shown: Color = InventoryStyle.words_on(words, box, style)
			assert_bool(_can_be_read(shown, box.bg_color)).is_true()


# On the card's own surface a row's words are left exactly as they were.
func test_a_rows_words_are_left_alone_at_rest() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var resting: StyleBoxFlat = InventoryStyle.row_boxes(UITheme.TOXIC_GREEN, gothic)["normal"]
	var shown: Color = InventoryStyle.words_on(gothic.text_dim, resting, gothic)
	assert_bool(shown.is_equal_approx(gothic.text_dim)).is_true()


# Ghost leaves a button only its words. A row keeps its stripe too, since that is how its class is told, and its
# words are then read against the drawer behind it.
func test_under_ghost_a_row_at_rest_is_its_stripe_and_its_words() -> void:
	var style: JourneyStyle = _style_with_feel(JourneyStyle.BUTTONS_GHOST)
	var resting: StyleBoxFlat = _row_in(JourneyStyle.BUTTONS_GHOST, "normal")
	assert_float(resting.bg_color.a).is_equal(0.0)
	assert_int(resting.border_width_left).is_equal(InventoryStyle.ROW_STRIPE_WIDTH)
	assert_int(resting.border_width_top).is_equal(0)
	assert_float(resting.border_color.a).is_equal(1.0)
	assert_float(_row_in(JourneyStyle.BUTTONS_GHOST, "hover").bg_color.a).is_equal(1.0)
	var shown: Color = InventoryStyle.words_on(style.text_dim, resting, style)
	assert_bool(_can_be_read(shown, style.surface)).is_true()


# A frame that sets a piece in each corner gives a row more room, so its words clear them.
func test_a_row_under_a_frame_with_corner_pieces_has_more_room() -> void:
	var riveted: JourneyStyle = _style_of(
		{
			"preset": JourneyStyle.PRESET_CUSTOM,
			"palette": JourneyStyle.PRESET_STONE,
			"frame": JourneyStyle.FRAME_RIVETED,
		}
	)
	var box: StyleBoxFlat = InventoryStyle.row_box(UITheme.AMBER, riveted)
	assert_float(box.content_margin_left).is_equal(
		float(InventoryStyle.ROW_PAD_ROUND_CORNER_PIECES.x)
	)
	# The studs sit wholly inside that room.
	var reach: float = StylePanel.RIVET_INSET + StylePanel.RIVET_RADIUS
	assert_bool(reach <= box.content_margin_left and reach <= box.content_margin_top).is_true()
	assert_bool(InventoryStyle.row_has_drawn_frame(riveted)).is_true()
	assert_bool(InventoryStyle.row_has_drawn_frame(JourneyStyle.app_style())).is_false()
	(
		assert_bool(
			InventoryStyle.row_has_drawn_frame(_style_of({"preset": JourneyStyle.PRESET_STONE}))
		)
		. is_false()
	)


# Room is kept clear round a styled row for what its feel adds outside its box, and the rows end up as far apart
# as they always were.
func test_a_styled_row_goes_into_the_list_with_room_round_it() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
	var card: PanelContainer = PanelContainer.new()
	var placed: Control = auto_free(InventoryStyle.with_room_round_it(card, gothic))
	assert_object(placed).is_not_same(card)
	assert_object(card.get_parent()).is_same(placed)
	assert_int(placed.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	(
		assert_int(
			InventoryStyle.gap_between_rows(gothic) + InventoryStyle.ROW_ROOM_ABOVE_AND_BELOW * 2
		)
		. is_equal(InventoryStyle.APPS_OWN_GAP_BETWEEN_ROWS)
	)
	var plain_card: PanelContainer = auto_free(PanelContainer.new())
	assert_object(InventoryStyle.with_room_round_it(plain_card, JourneyStyle.app_style())).is_same(
		plain_card
	)


func test_the_close_button_is_the_styles_at_the_size_it_always_had() -> void:
	var style: JourneyStyle = _style_with_feel(JourneyStyle.BUTTONS_LIFT)
	var button: Button = auto_free(Button.new())
	button.text = "✕"
	InventoryStyle.style_close_button(button, style)
	var resting: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
	var edge: Color = JourneyStyle.readable_on(style.second, style.surface, UITheme.MIN_UI_CONTRAST)
	assert_bool(resting.border_color.is_equal_approx(edge)).is_true()
	assert_int(button.get_theme_font_size("font_size")).is_equal(InventoryStyle.CLOSE_FONT_SIZE)
	assert_float(resting.content_margin_left).is_equal(float(InventoryStyle.CLOSE_PAD.x))
	assert_float(resting.content_margin_top).is_equal(float(InventoryStyle.CLOSE_PAD.y))
	# Its feel is kept under that padding: Lift still raises its words under the pointer.
	var under_pointer: StyleBoxFlat = button.get_theme_stylebox("hover") as StyleBoxFlat
	assert_bool(under_pointer.content_margin_top < resting.content_margin_top).is_true()
	assert_bool(under_pointer.content_margin_top >= 0.0).is_true()


# In the app's own look the drawer's close button is the kit's quiet one, at the size it has always had.
func test_the_apps_own_close_button_is_the_kits_quiet_one() -> void:
	var closes: Button = auto_free(Button.new())
	var quiet: Button = auto_free(Button.new())
	InventoryStyle.style_close_button(closes, JourneyStyle.app_style())
	UITheme.style_button_quiet(
		quiet,
		InventoryStyle.CLOSE_PAD.x,
		InventoryStyle.CLOSE_PAD.y,
		InventoryStyle.CLOSE_FONT_SIZE
	)
	(
		assert_bool(
			closes.get_theme_color("font_color").is_equal_approx(
				quiet.get_theme_color("font_color")
			)
		)
		. is_true()
	)
	assert_int(closes.get_theme_font_size("font_size")).is_equal(InventoryStyle.CLOSE_FONT_SIZE)


# ── The checkpoint ───────────────────────────────────────────────────────────


func test_the_checkpoints_card_is_dressed_in_the_style() -> void:
	var gothic: JourneyStyle = _style_of(GOTHIC)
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
	for preset: String in JourneyStyle.PRESETS:
		sample.show_style({"preset": preset})
		assert_object(sample._content).is_not_null()
		assert_bool(sample._content is PanelContainer).is_true()


# The picture shows the three things a buy button can say: the price, how much is missing, and owned.
func test_the_sample_shows_buy_short_and_owned() -> void:
	var said: Array = []
	var sample: ShopSample = _sample(GIRLY)
	for item: Dictionary in ShopSample.ITEMS:
		var button: Button = auto_free(sample._make_buy_button(item))
		said.append(button.text)
	assert_array(said).contains_exactly(["BUY  ·  ♦ 40", "♦ 150  ·  30 SHORT", "✓ OWNED"])


# ── The two layouts ──────────────────────────────────────────────────────────


func test_a_style_says_whether_the_shop_is_a_page() -> void:
	var framed: JourneyStyle = JourneyStyle.resolve(GOTHIC, {}, UITheme.COLOUR_MODE_OFF)
	assert_bool(ShopStyle.fills_the_page(framed)).is_false()
	var page: JourneyStyle = JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_GOTHIC, "layout": JourneyStyle.LAYOUT_PAGE},
		{},
		UITheme.COLOUR_MODE_OFF
	)
	assert_bool(ShopStyle.fills_the_page(page)).is_true()
	assert_bool(ShopStyle.fills_the_page(JourneyStyle.app_style())).is_true()


func test_a_styled_pages_strips_are_the_styles_surface() -> void:
	var page: JourneyStyle = JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_GIRLY, "layout": JourneyStyle.LAYOUT_PAGE},
		{},
		UITheme.COLOUR_MODE_OFF
	)
	for strip: StyleBoxFlat in [ShopStyle.header_box(page), ShopStyle.footer_box(page)]:
		assert_bool(strip.bg_color.is_equal_approx(Color(page.surface, 1.0))).is_true()
	assert_int(ShopStyle.header_box(page).border_width_bottom).is_equal(1)
	assert_int(ShopStyle.footer_box(page).border_width_top).is_equal(1)
