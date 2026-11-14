extends GdUnitTestSuite

# The panel a mini-game plays in (MiniGamePanel), and what a style gives to draw on it: text, marks and the frame.
# Nothing here reaches hardware.

const RecordingDevice = preload("res://tests/recording_device.gd")


func _style_of(preset: String) -> MiniGameStyle:
	return MiniGameStyle.resolve({"preset": preset}, {}, UITheme.COLOUR_MODE_OFF)


func _custom_frame(frame: String) -> MiniGameStyle:
	return MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_CUSTOM, "frame": frame}, {}, UITheme.COLOUR_MODE_OFF
	)


# ── The panel ────────────────────────────────────────────────────────────────


# With no style, the panel is the one every game had before styles.
func test_the_apps_own_panel_is_the_one_games_always_had() -> void:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(MiniGameStyle.app_style())
	assert_bool(box.bg_color.is_equal_approx(UITheme.PANEL_BG_FORK)).is_true()
	assert_bool(box.border_color.is_equal_approx(Color(UITheme.MINIGAME, 0.6))).is_true()
	assert_int(box.border_width_left).is_equal(2)
	assert_int(box.corner_radius_top_left).is_equal(UITheme.CORNER_RADIUS)
	assert_float(box.content_margin_left).is_equal(28.0)
	assert_bool(MiniGamePanel.has_drawn_frame(MiniGameStyle.FRAME_PLAIN)).is_false()


func test_the_apps_own_panel_is_edged_in_a_games_accent() -> void:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(
		MiniGameStyle.app_style({"accent_color": "#ff0000"})
	)
	assert_bool(box.border_color.is_equal_approx(Color(Color.html("#ff0000"), 0.6))).is_true()


func test_a_styled_panel_takes_the_palettes_surface_and_edge() -> void:
	var style: MiniGameStyle = _style_of(MiniGameStyle.PRESET_STONE)
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	assert_bool(box.bg_color.is_equal_approx(style.surface)).is_true()
	assert_bool(box.border_color.is_equal_approx(Color(style.edge, 0.6))).is_true()


func test_every_frame_keeps_the_same_room_for_the_game() -> void:
	for frame: String in MiniGameStyle.FRAMES:
		var box: StyleBoxFlat = MiniGamePanel.stylebox(_custom_frame(frame))
		assert_float(box.content_margin_left).is_equal(float(MiniGamePanel.CONTENT_MARGIN))
		assert_float(box.content_margin_top).is_equal(float(MiniGamePanel.CONTENT_MARGIN))


func test_a_thin_frame_has_a_thinner_border() -> void:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(_custom_frame(MiniGameStyle.FRAME_THIN))
	assert_int(box.border_width_left).is_equal(MiniGamePanel.THIN_BORDER_WIDTH)


func test_a_notched_frame_cuts_its_corners_straight() -> void:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(_custom_frame(MiniGameStyle.FRAME_NOTCHED))
	assert_int(box.corner_detail).is_equal(1)
	assert_int(box.corner_radius_top_left).is_equal(MiniGamePanel.NOTCH_SIZE)


func test_a_brackets_frame_has_no_border_of_its_own() -> void:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(_custom_frame(MiniGameStyle.FRAME_BRACKETS))
	assert_int(box.border_width_left).is_equal(0)
	assert_bool(MiniGamePanel.has_drawn_frame(MiniGameStyle.FRAME_BRACKETS)).is_true()
	assert_bool(MiniGamePanel.has_drawn_frame(MiniGameStyle.FRAME_DOUBLE)).is_true()


# Each bracket is an L whose corner sits just inside the panel and whose arms point at its middle.
func test_brackets_sit_in_the_corners_and_point_inwards() -> void:
	var panel_size: Vector2 = Vector2(640.0, 400.0)
	var lines: Array[PackedVector2Array] = MiniGamePanel.bracket_lines(panel_size)
	assert_int(lines.size()).is_equal(4)
	var middle: Vector2 = panel_size / 2.0
	for line: PackedVector2Array in lines:
		assert_int(line.size()).is_equal(3)
		var corner: Vector2 = line[1]
		for arm_end: Vector2 in [line[0], line[2]]:
			assert_float(arm_end.distance_to(corner)).is_equal_approx(
				MiniGamePanel.BRACKET_LENGTH, 0.001
			)
			assert_bool(arm_end.distance_to(middle) < corner.distance_to(middle)).is_true()
			assert_bool(Rect2(Vector2.ZERO, panel_size).has_point(arm_end)).is_true()


# ── Text and marks on the surface ────────────────────────────────────────────


func test_only_paper_has_a_light_surface() -> void:
	for preset: String in MiniGameStyle.PRESETS:
		assert_bool(_style_of(preset).is_light()).is_equal(preset == MiniGameStyle.PRESET_PAPER)


# On the app's own surface a label gets exactly the colour UITheme.style_label has always given it.
func test_text_on_the_apps_own_surface_is_unchanged() -> void:
	var style: MiniGameStyle = MiniGameStyle.app_style()
	for colour: Color in [UITheme.AMBER, UITheme.DANGER, UITheme.MINIGAME, UITheme.TEXT_HINT]:
		var before: Color = UITheme.readable(colour, UITheme.PANEL_BG)
		assert_bool(style.text_colour(colour).is_equal_approx(before)).is_true()


func test_marks_on_a_dark_surface_are_left_alone() -> void:
	for preset: String in [MiniGameStyle.PRESET_APP, MiniGameStyle.PRESET_STONE]:
		var style: MiniGameStyle = _style_of(preset)
		assert_bool(style.mark_colour(UITheme.DANGER).is_equal_approx(UITheme.DANGER)).is_true()
		assert_bool(style.mark_colour(UITheme.AMBER).is_equal_approx(UITheme.AMBER)).is_true()


# Amber and soft white vanish on cream, so on Paper they are darkened until they can be read.
func test_text_on_paper_is_darkened_until_readable() -> void:
	var paper: MiniGameStyle = _style_of(MiniGameStyle.PRESET_PAPER)
	var ground: Color = Color(paper.surface, 1.0)
	for colour: Color in [UITheme.AMBER, UITheme.DANGER, UITheme.WHITE_SOFT, paper.accent]:
		var shown: Color = paper.text_colour(colour)
		assert_bool(UITheme.contrast_ratio(shown, ground) >= UITheme.MIN_TEXT_CONTRAST).is_true()
	var mark_contrast: float = UITheme.contrast_ratio(paper.mark_colour(UITheme.AMBER), ground)
	assert_bool(mark_contrast >= UITheme.MIN_UI_CONTRAST).is_true()


func test_every_palettes_own_text_can_be_read_on_its_surface() -> void:
	for preset: String in MiniGameStyle.PRESETS:
		var style: MiniGameStyle = _style_of(preset)
		var ground: Color = Color(style.surface, 1.0)
		var text_contrast: float = UITheme.contrast_ratio(style.text, ground)
		var dim_contrast: float = UITheme.contrast_ratio(style.text_dim, ground)
		assert_bool(text_contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()
		assert_bool(dim_contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


func test_a_style_colours_a_label_for_its_surface() -> void:
	var paper: MiniGameStyle = _style_of(MiniGameStyle.PRESET_PAPER)
	var label: Label = auto_free(Label.new())
	paper.style_label(label, UITheme.WHITE_SOFT, 18)
	var shown: Color = label.get_theme_color("font_color")
	assert_bool(shown.is_equal_approx(paper.text_colour(UITheme.WHITE_SOFT))).is_true()
	assert_int(label.get_theme_font_size("font_size")).is_equal(18)


# ── HIGH CONTRAST ────────────────────────────────────────────────────────────


# The app's own look is what HIGH CONTRAST players already see, so it isn't touched.
func test_high_contrast_leaves_the_apps_own_look_alone() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve({}, {}, UITheme.COLOUR_MODE_HIGH_CONTRAST)
	assert_bool(style.surface.is_equal_approx(UITheme.PANEL_BG_FORK)).is_true()
	assert_bool(style.edge.is_equal_approx(UITheme.MINIGAME)).is_true()


# Paper's dark ink would vanish on HIGH CONTRAST's black surface, so its text goes back to the app's.
func test_high_contrast_gives_a_light_palette_light_text() -> void:
	var style: MiniGameStyle = MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_PAPER}, {}, UITheme.COLOUR_MODE_HIGH_CONTRAST
	)
	assert_bool(style.is_light()).is_false()
	assert_bool(style.text.is_equal_approx(UITheme.WHITE_SOFT)).is_true()


# ── The views ────────────────────────────────────────────────────────────────


# A turn game built without a style (as the device tests build one) plays in the app's own.
func test_a_turn_view_without_a_style_plays_in_the_apps_own() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(StopTheBarGame.KIND)
	var view: StopTheBarView = auto_free(StopTheBarView.new())
	add_child(view)
	view.set_process(false)
	view.setup(definition, StopTheBarGame.new(definition["knobs"], 1), RecordingDevice.new(), null)
	assert_str(view._style.palette).is_equal(MiniGameStyle.PRESET_APP)
	assert_bool(view._accent.is_equal_approx(UITheme.MINIGAME)).is_true()


func test_a_turn_view_hands_its_style_to_its_lamps_stage_and_meter() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(StopTheBarGame.KIND)
	var stone: MiniGameStyle = _style_of(MiniGameStyle.PRESET_STONE)
	var view: StopTheBarView = auto_free(StopTheBarView.new())
	add_child(view)
	view.set_process(false)
	view.setup(
		definition, StopTheBarGame.new(definition["knobs"], 1), RecordingDevice.new(), null, stone
	)
	assert_object(view._lamps.style).is_same(stone)
	assert_object(view._stage.style).is_same(stone)
	assert_object(view._meter.style).is_same(stone)
	assert_bool(view._accent.is_equal_approx(stone.accent)).is_true()
