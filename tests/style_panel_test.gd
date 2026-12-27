extends GdUnitTestSuite

# The panel a mini-game plays in (StylePanel), and what a style gives to draw on it: text, marks and the frame.
# Nothing here reaches hardware.

const RecordingDevice = preload("res://tests/recording_device.gd")


func _style_of(preset: String) -> JourneyStyle:
	return JourneyStyle.resolve({"preset": preset}, {}, UITheme.COLOUR_MODE_OFF)


func _custom_frame(frame: String) -> JourneyStyle:
	return JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_CUSTOM, "frame": frame}, {}, UITheme.COLOUR_MODE_OFF
	)


# ── The panel ────────────────────────────────────────────────────────────────


# With no style, the panel is the one every game had before styles.
func test_the_apps_own_panel_is_the_one_games_always_had() -> void:
	var box: StyleBoxFlat = StylePanel.stylebox(JourneyStyle.app_style())
	assert_bool(box.bg_color.is_equal_approx(UITheme.PANEL_BG_FORK)).is_true()
	assert_bool(box.border_color.is_equal_approx(Color(UITheme.MINIGAME, 0.6))).is_true()
	assert_int(box.border_width_left).is_equal(2)
	assert_int(box.corner_radius_top_left).is_equal(UITheme.CORNER_RADIUS)
	assert_float(box.content_margin_left).is_equal(28.0)
	assert_bool(StylePanel.has_drawn_frame(JourneyStyle.FRAME_PLAIN)).is_false()


func test_the_apps_own_panel_is_edged_in_a_games_accent() -> void:
	var box: StyleBoxFlat = StylePanel.stylebox(JourneyStyle.app_style({"accent_color": "#ff0000"}))
	assert_bool(box.border_color.is_equal_approx(Color(Color.html("#ff0000"), 0.6))).is_true()


func test_a_styled_panel_takes_the_palettes_surface_and_edge() -> void:
	var style: JourneyStyle = _style_of(JourneyStyle.PRESET_STONE)
	var box: StyleBoxFlat = StylePanel.stylebox(style)
	assert_bool(box.bg_color.is_equal_approx(style.surface)).is_true()
	assert_bool(box.border_color.is_equal_approx(Color(style.edge, 0.6))).is_true()


func test_every_frame_keeps_the_same_room_for_the_game() -> void:
	for frame: String in JourneyStyle.FRAMES:
		var box: StyleBoxFlat = StylePanel.stylebox(_custom_frame(frame))
		assert_float(box.content_margin_left).is_equal(float(StylePanel.CONTENT_MARGIN))
		assert_float(box.content_margin_top).is_equal(float(StylePanel.CONTENT_MARGIN))


func test_a_thin_frame_has_a_thinner_border() -> void:
	var box: StyleBoxFlat = StylePanel.stylebox(_custom_frame(JourneyStyle.FRAME_THIN))
	assert_int(box.border_width_left).is_equal(StylePanel.THIN_BORDER_WIDTH)


func test_a_notched_frame_cuts_its_corners_straight() -> void:
	var box: StyleBoxFlat = StylePanel.stylebox(_custom_frame(JourneyStyle.FRAME_NOTCHED))
	assert_int(box.corner_detail).is_equal(1)
	assert_int(box.corner_radius_top_left).is_equal(StylePanel.NOTCH_SIZE)


func test_a_brackets_frame_has_no_border_of_its_own() -> void:
	var box: StyleBoxFlat = StylePanel.stylebox(_custom_frame(JourneyStyle.FRAME_BRACKETS))
	assert_int(box.border_width_left).is_equal(0)
	assert_bool(StylePanel.has_drawn_frame(JourneyStyle.FRAME_BRACKETS)).is_true()
	assert_bool(StylePanel.has_drawn_frame(JourneyStyle.FRAME_DOUBLE)).is_true()


# Each bracket is an L whose corner sits just inside the panel and whose arms point at its middle.
func test_brackets_sit_in_the_corners_and_point_inwards() -> void:
	var panel_size: Vector2 = Vector2(640.0, 400.0)
	var lines: Array[PackedVector2Array] = StylePanel.bracket_lines(panel_size)
	assert_int(lines.size()).is_equal(4)
	var middle: Vector2 = panel_size / 2.0
	for line: PackedVector2Array in lines:
		assert_int(line.size()).is_equal(3)
		var corner: Vector2 = line[1]
		for arm_end: Vector2 in [line[0], line[2]]:
			assert_float(arm_end.distance_to(corner)).is_equal_approx(
				StylePanel.BRACKET_LENGTH, 0.001
			)
			assert_bool(arm_end.distance_to(middle) < corner.distance_to(middle)).is_true()
			assert_bool(Rect2(Vector2.ZERO, panel_size).has_point(arm_end)).is_true()


# ── Text and marks on the surface ────────────────────────────────────────────


func test_only_paper_girly_and_pastel_have_a_light_surface() -> void:
	var light: Array[String] = [
		JourneyStyle.PRESET_PAPER, JourneyStyle.PRESET_GIRLY, JourneyStyle.PRESET_PASTEL
	]
	for preset: String in JourneyStyle.PRESETS:
		assert_bool(_style_of(preset).is_light()).is_equal(preset in light)


# On the app's own surface a label gets exactly the colour UITheme.style_label has always given it.
func test_text_on_the_apps_own_surface_is_unchanged() -> void:
	var style: JourneyStyle = JourneyStyle.app_style()
	for colour: Color in [UITheme.AMBER, UITheme.DANGER, UITheme.MINIGAME, UITheme.TEXT_HINT]:
		var before: Color = UITheme.readable(colour, UITheme.PANEL_BG)
		assert_bool(style.text_colour(colour).is_equal_approx(before)).is_true()


func test_marks_on_a_dark_surface_are_left_alone() -> void:
	for preset: String in [JourneyStyle.PRESET_APP, JourneyStyle.PRESET_STONE]:
		var style: JourneyStyle = _style_of(preset)
		assert_bool(style.mark_colour(UITheme.DANGER).is_equal_approx(UITheme.DANGER)).is_true()
		assert_bool(style.mark_colour(UITheme.AMBER).is_equal_approx(UITheme.AMBER)).is_true()


# Amber and soft white vanish on cream, so on Paper they are darkened until they can be read.
func test_text_on_paper_is_darkened_until_readable() -> void:
	var paper: JourneyStyle = _style_of(JourneyStyle.PRESET_PAPER)
	var ground: Color = Color(paper.surface, 1.0)
	for colour: Color in [UITheme.AMBER, UITheme.DANGER, UITheme.WHITE_SOFT, paper.accent]:
		var shown: Color = paper.text_colour(colour)
		assert_bool(UITheme.contrast_ratio(shown, ground) >= UITheme.MIN_TEXT_CONTRAST).is_true()
	var mark_contrast: float = UITheme.contrast_ratio(paper.mark_colour(UITheme.AMBER), ground)
	assert_bool(mark_contrast >= UITheme.MIN_UI_CONTRAST).is_true()


func test_every_palettes_own_text_can_be_read_on_its_surface() -> void:
	for preset: String in JourneyStyle.PRESETS:
		var style: JourneyStyle = _style_of(preset)
		var ground: Color = Color(style.surface, 1.0)
		var text_contrast: float = UITheme.contrast_ratio(style.text, ground)
		var dim_contrast: float = UITheme.contrast_ratio(style.text_dim, ground)
		assert_bool(text_contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()
		assert_bool(dim_contrast >= UITheme.MIN_TEXT_CONTRAST).is_true()


func test_a_style_colours_a_label_for_its_surface() -> void:
	var paper: JourneyStyle = _style_of(JourneyStyle.PRESET_PAPER)
	var label: Label = auto_free(Label.new())
	paper.style_label(label, UITheme.WHITE_SOFT, 18)
	var shown: Color = label.get_theme_color("font_color")
	assert_bool(shown.is_equal_approx(paper.text_colour(UITheme.WHITE_SOFT))).is_true()
	assert_int(label.get_theme_font_size("font_size")).is_equal(18)


# ── HIGH CONTRAST ────────────────────────────────────────────────────────────


# The app's own look is what HIGH CONTRAST players already see, so it isn't touched.
func test_high_contrast_leaves_the_apps_own_look_alone() -> void:
	var style: JourneyStyle = JourneyStyle.resolve({}, {}, UITheme.COLOUR_MODE_HIGH_CONTRAST)
	assert_bool(style.surface.is_equal_approx(UITheme.PANEL_BG_FORK)).is_true()
	assert_bool(style.edge.is_equal_approx(UITheme.MINIGAME)).is_true()


# Paper's dark ink would vanish on HIGH CONTRAST's black surface, so its text goes back to the app's.
func test_high_contrast_gives_a_light_palette_light_text() -> void:
	var style: JourneyStyle = JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_PAPER}, {}, UITheme.COLOUR_MODE_HIGH_CONTRAST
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
	assert_str(view._style.palette).is_equal(JourneyStyle.PRESET_APP)
	assert_bool(view._accent.is_equal_approx(UITheme.MINIGAME)).is_true()


func test_a_turn_view_hands_its_style_to_its_lamps_stage_and_meter() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(StopTheBarGame.KIND)
	var stone: JourneyStyle = _style_of(JourneyStyle.PRESET_STONE)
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


# ── Buttons ──────────────────────────────────────────────────────────────────


func _styled_button(colour: Color, style: JourneyStyle) -> Button:
	var button: Button = auto_free(Button.new())
	button.text = "Spin"
	StylePanel.style_button(button, colour, style)
	return button


func _box(button: Button, state: String) -> StyleBoxFlat:
	return button.get_theme_stylebox(state) as StyleBoxFlat


# With no style, a game's button is the app's own button, state for state.
func test_the_apps_own_button_is_the_one_games_always_had() -> void:
	var styled: Button = _styled_button(UITheme.MINIGAME, JourneyStyle.app_style())
	var plain: Button = auto_free(Button.new())
	plain.text = "Spin"
	UITheme.style_button(plain, UITheme.MINIGAME)
	assert_str(styled.text).is_equal(plain.text)
	for state: String in ["normal", "hover", "pressed"]:
		var styled_box: StyleBoxFlat = _box(styled, state)
		var plain_box: StyleBoxFlat = _box(plain, state)
		assert_bool(styled_box.bg_color.is_equal_approx(plain_box.bg_color)).is_true()
		assert_bool(styled_box.border_color.is_equal_approx(plain_box.border_color)).is_true()
	for colour_name: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		var styled_colour: Color = styled.get_theme_color(colour_name)
		assert_bool(styled_colour.is_equal_approx(plain.get_theme_color(colour_name))).is_true()


# The lesser button and the dial's arrows keep the purples they always had under the app's own style.
func test_the_apps_own_lesser_buttons_keep_their_purples() -> void:
	var style: JourneyStyle = JourneyStyle.app_style()
	assert_bool(style.second.is_equal_approx(UITheme.PURPLE_BRIGHT)).is_true()
	assert_bool(style.edge_light.is_equal_approx(UITheme.PURPLE_MID)).is_true()


func test_a_styled_button_sits_on_the_palettes_surfaces() -> void:
	var stone: JourneyStyle = _style_of(JourneyStyle.PRESET_STONE)
	var button: Button = _styled_button(stone.accent, stone)
	assert_str(button.text).is_equal("SPIN")
	assert_bool(_box(button, "normal").bg_color.is_equal_approx(stone.surface_deep)).is_true()
	assert_bool(_box(button, "pressed").bg_color.is_equal_approx(stone.accent)).is_true()
	var hovered: Color = StylePanel.button_hover_fill(stone.accent, stone)
	assert_bool(_box(button, "hover").bg_color.is_equal_approx(hovered)).is_true()


# On every palette, in each state, a button's words can be read on its fill and its edge shows on the panel.
func test_a_styled_button_can_be_read_in_every_state() -> void:
	for preset: String in JourneyStyle.PRESETS:
		var style: JourneyStyle = _style_of(preset)
		for colour: Color in [style.accent, style.second, style.edge_light]:
			var button: Button = _styled_button(colour, style)
			var words: Dictionary = {
				"normal": "font_color", "hover": "font_hover_color", "pressed": "font_pressed_color"
			}
			for state: String in words:
				var fill: Color = Color(_box(button, state).bg_color, 1.0)
				var contrast: float = UITheme.contrast_ratio(
					button.get_theme_color(words[state]), fill
				)
				assert_bool(contrast >= UITheme.MIN_UI_CONTRAST).is_true()


func test_a_button_takes_its_frames_corners() -> void:
	var notched: StyleBoxFlat = StylePanel.button_box(
		Color.WHITE, Color.BLACK, _custom_frame(JourneyStyle.FRAME_NOTCHED)
	)
	assert_int(notched.corner_detail).is_equal(1)
	var brackets: StyleBoxFlat = StylePanel.button_box(
		Color.WHITE, Color.BLACK, _custom_frame(JourneyStyle.FRAME_BRACKETS)
	)
	assert_int(brackets.corner_radius_top_left).is_equal(0)
	var thin: StyleBoxFlat = StylePanel.button_box(
		Color.WHITE, Color.BLACK, _custom_frame(JourneyStyle.FRAME_THIN)
	)
	assert_int(thin.border_width_left).is_equal(StylePanel.THIN_BORDER_WIDTH)


func test_only_the_glowing_material_gives_a_button_a_glow() -> void:
	for material: String in JourneyStyle.MATERIALS:
		var style: JourneyStyle = JourneyStyle.resolve(
			{"preset": JourneyStyle.PRESET_CUSTOM, "material": material},
			{},
			UITheme.COLOUR_MODE_OFF
		)
		var box: StyleBoxFlat = StylePanel.button_box(Color.WHITE, Color.BLACK, style)
		assert_bool(box.shadow_size > 0).is_equal(material == JourneyStyle.MATERIAL_GLOWING)


func test_readable_on_works_on_light_and_dark_grounds() -> void:
	var cream: Color = Color.html("#efe6d2")
	var night: Color = Color.html("#07080f")
	for colour: Color in [UITheme.AMBER, UITheme.WHITE_SOFT, Color.html("#3b3329")]:
		for ground: Color in [cream, night]:
			var shown: Color = JourneyStyle.readable_on(colour, ground, UITheme.MIN_TEXT_CONTRAST)
			(
				assert_bool(UITheme.contrast_ratio(shown, ground) >= UITheme.MIN_TEXT_CONTRAST)
				. is_true()
			)


# ── Ornate and rounded ───────────────────────────────────────────────────────


func test_an_ornate_frame_is_square_with_a_diamond_on_each_corner() -> void:
	var box: StyleBoxFlat = StylePanel.stylebox(_custom_frame(JourneyStyle.FRAME_ORNATE))
	assert_int(box.corner_radius_top_left).is_equal(0)
	assert_bool(StylePanel.has_drawn_frame(JourneyStyle.FRAME_ORNATE)).is_true()
	var panel_size: Vector2 = Vector2(400.0, 300.0)
	var diamonds: Array[PackedVector2Array] = StylePanel.ornate_diamonds(panel_size)
	assert_int(diamonds.size()).is_equal(4)
	# Every diamond stays inside the panel, in the room its content leaves at the edge.
	for diamond: PackedVector2Array in diamonds:
		assert_int(diamond.size()).is_equal(4)
		for point: Vector2 in diamond:
			assert_bool(Rect2(Vector2.ZERO, panel_size).has_point(point)).is_true()
			var from_edge: float = minf(
				minf(point.x, panel_size.x - point.x), minf(point.y, panel_size.y - point.y)
			)
			assert_bool(from_edge < StylePanel.CONTENT_MARGIN).is_true()


func test_a_rounded_frame_has_the_softest_corners_on_its_panel_and_buttons() -> void:
	var rounded: JourneyStyle = _custom_frame(JourneyStyle.FRAME_ROUNDED)
	var box: StyleBoxFlat = StylePanel.stylebox(rounded)
	assert_int(box.corner_radius_top_left).is_equal(StylePanel.ROUNDED_RADIUS)
	assert_bool(box.corner_radius_top_left > UITheme.CORNER_RADIUS).is_true()
	assert_bool(StylePanel.has_drawn_frame(JourneyStyle.FRAME_ROUNDED)).is_false()
	var button: StyleBoxFlat = StylePanel.button_box(Color.WHITE, Color.BLACK, rounded)
	assert_int(button.corner_radius_top_left).is_equal(StylePanel.BUTTON_ROUNDED_RADIUS)


# ── The frames added later ───────────────────────────────────────────────────


func test_every_frame_that_draws_over_its_box_says_so() -> void:
	for frame: String in [
		JourneyStyle.FRAME_BEVELLED, JourneyStyle.FRAME_STITCHED, JourneyStyle.FRAME_RIVETED
	]:
		assert_bool(StylePanel.has_drawn_frame(frame)).is_true()
	for frame: String in [
		JourneyStyle.FRAME_CHAMFERED, JourneyStyle.FRAME_BANNER, JourneyStyle.FRAME_PILL
	]:
		assert_bool(StylePanel.has_drawn_frame(frame)).is_false()


func test_a_chamfered_frame_cuts_two_opposite_corners() -> void:
	var chamfered: JourneyStyle = _custom_frame(JourneyStyle.FRAME_CHAMFERED)
	var box: StyleBoxFlat = StylePanel.stylebox(chamfered)
	assert_int(box.corner_radius_top_left).is_equal(StylePanel.CHAMFER_SIZE)
	assert_int(box.corner_radius_bottom_right).is_equal(StylePanel.CHAMFER_SIZE)
	assert_int(box.corner_radius_top_right).is_equal(0)
	assert_int(box.corner_radius_bottom_left).is_equal(0)
	assert_int(box.corner_detail).is_equal(1)
	var button: StyleBoxFlat = StylePanel.button_box(Color.WHITE, Color.BLACK, chamfered)
	assert_int(button.corner_radius_top_left).is_equal(StylePanel.BUTTON_CHAMFER_SIZE)
	assert_int(button.corner_radius_top_right).is_equal(0)


func test_a_banner_frame_has_a_heavy_bar_along_its_top_only() -> void:
	var box: StyleBoxFlat = StylePanel.stylebox(_custom_frame(JourneyStyle.FRAME_BANNER))
	assert_int(box.border_width_top).is_equal(StylePanel.BANNER_BAR_WIDTH)
	assert_int(box.border_width_left).is_equal(StylePanel.BORDER_WIDTH)
	assert_int(box.border_width_bottom).is_equal(StylePanel.BORDER_WIDTH)
	assert_int(box.corner_radius_top_left).is_equal(0)


func test_a_pill_frame_is_rounder_than_a_rounded_one() -> void:
	var pill: JourneyStyle = _custom_frame(JourneyStyle.FRAME_PILL)
	(
		assert_bool(StylePanel.stylebox(pill).corner_radius_top_left > StylePanel.ROUNDED_RADIUS)
		. is_true()
	)
	var button: StyleBoxFlat = StylePanel.button_box(Color.WHITE, Color.BLACK, pill)
	assert_bool(button.corner_radius_top_left > StylePanel.BUTTON_ROUNDED_RADIUS).is_true()


# What a frame draws over its box stays in the room the panel's content leaves at its edge.
func test_stitches_and_rivets_stay_in_the_margin() -> void:
	var panel_size: Vector2 = Vector2(400.0, 300.0)
	var marks: PackedVector2Array = StylePanel.rivet_centres(panel_size)
	assert_int(marks.size()).is_equal(4)
	var sides: Array[PackedVector2Array] = StylePanel.inner_sides(
		panel_size, StylePanel.STITCH_INSET
	)
	assert_int(sides.size()).is_equal(4)
	for side: PackedVector2Array in sides:
		marks.append_array(side)
	for mark: Vector2 in marks:
		assert_bool(Rect2(Vector2.ZERO, panel_size).has_point(mark)).is_true()
		var from_edge: float = minf(
			minf(mark.x, panel_size.x - mark.x), minf(mark.y, panel_size.y - mark.y)
		)
		assert_bool(from_edge < StylePanel.CONTENT_MARGIN).is_true()


# The four sides go round the panel in order, each starting where the last one ended.
func test_inner_sides_join_up_all_the_way_round() -> void:
	var sides: Array[PackedVector2Array] = StylePanel.inner_sides(Vector2(200.0, 100.0), 10.0)
	for side: int in sides.size():
		var next_side: PackedVector2Array = sides[(side + 1) % sides.size()]
		assert_bool(sides[side][1].is_equal_approx(next_side[0])).is_true()
	assert_bool(sides[0][0].is_equal_approx(Vector2(10.0, 10.0))).is_true()
	assert_bool(sides[0][1].is_equal_approx(Vector2(190.0, 10.0))).is_true()


# A picture keeps clear of a frame's widest border and its largest corner, wherever on the panel those are.
func test_a_picture_clears_a_frames_heaviest_side_and_corner() -> void:
	var panel_size: Vector2 = Vector2(400.0, 300.0)
	var under_a_banner: Rect2 = StylePanel.picture_area(
		panel_size, _custom_frame(JourneyStyle.FRAME_BANNER)
	)
	assert_bool(under_a_banner.position.y >= StylePanel.BANNER_BAR_WIDTH).is_true()
	var chamfered: Rect2 = StylePanel.picture_area(
		panel_size, _custom_frame(JourneyStyle.FRAME_CHAMFERED)
	)
	assert_bool(chamfered.position.x > StylePanel.BORDER_WIDTH).is_true()


# ── The materials added later ────────────────────────────────────────────────


func _custom_material(material: String) -> JourneyStyle:
	return JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_CUSTOM, "material": material}, {}, UITheme.COLOUR_MODE_OFF
	)


class DrawnInEveryMaterial:
	extends Control

	var styles: Array[JourneyStyle] = []

	func _draw() -> void:
		for style: JourneyStyle in styles:
			var track: Rect2 = Rect2(10.0, 10.0, 180.0, 24.0)
			MiniGameDraw.well(self, track, style)
			MiniGameDraw.slab(self, Rect2(10.0, 10.0, 90.0, 24.0), style.accent, style)
			MiniGameDraw.well_edge(self, track, style)
			MiniGameDraw.disc(self, Vector2(60.0, 80.0), 18.0, style.glow, style)
			MiniGameDraw.ring_segment(
				self, Vector2(140.0, 80.0), 26.0, 14.0, 0.3, 4.1, style.accent, style
			)


# Every material draws every shape without an error: how each looks can only be judged by eye.
func test_every_material_draws_every_shape() -> void:
	var canvas: DrawnInEveryMaterial = auto_free(DrawnInEveryMaterial.new())
	canvas.size = Vector2(200.0, 120.0)
	for material: String in JourneyStyle.MATERIALS:
		canvas.styles.append(_custom_material(material))
	add_child(canvas)
	canvas.queue_redraw()
	await await_idle_frame()
	await await_idle_frame()
	assert_int(canvas.styles.size()).is_equal(JourneyStyle.MATERIALS.size())


func test_brushing_and_hatching_stay_on_a_disc() -> void:
	var centre: Vector2 = Vector2(50.0, 40.0)
	var radius: float = 20.0
	var lines: Array[PackedVector2Array] = MiniGameDraw.disc_chords(
		centre, radius, MiniGameDraw.BRUSH_GAP
	)
	lines.append_array(MiniGameDraw.disc_hatches(centre, radius, MiniGameDraw.HATCH_GAP))
	assert_bool(lines.size() > 10).is_true()
	for line: PackedVector2Array in lines:
		for end: Vector2 in line:
			assert_float(end.distance_to(centre)).is_equal_approx(radius, 0.01)


func test_hatching_stays_on_a_slab() -> void:
	var slab: Rect2 = Rect2(30.0, 20.0, 120.0, 18.0)
	var hatches: Array[PackedVector2Array] = MiniGameDraw.rect_hatches(slab, MiniGameDraw.HATCH_GAP)
	assert_bool(hatches.size() > 10).is_true()
	for hatch: PackedVector2Array in hatches:
		for end: Vector2 in hatch:
			assert_bool(slab.grow(0.01).has_point(end)).is_true()
		# Every stroke slants the same way: up and to the right.
		assert_bool(hatch[1].x > hatch[0].x and hatch[1].y < hatch[0].y).is_true()


func test_halftone_dots_stay_put_and_stay_on_their_shape() -> void:
	var small: Rect2 = Rect2(16.0, 16.0, 40.0, 40.0)
	var grown: Rect2 = Rect2(16.0, 16.0, 120.0, 40.0)
	var before: PackedVector2Array = MiniGameDraw.halftone_points(small)
	var after: PackedVector2Array = MiniGameDraw.halftone_points(grown)
	assert_bool(before.size() > 0 and after.size() > before.size()).is_true()
	# A dot that is clear of the growing edge is where it was.
	for dot: Vector2 in before:
		assert_bool(small.has_point(dot)).is_true()
		if dot.x < small.end.x - MiniGameDraw.HALFTONE_CELL:
			assert_bool(after.has(dot)).is_true()
	var centre: Vector2 = Vector2(80.0, 80.0)
	var around: Rect2 = Rect2(centre - Vector2(40.0, 40.0), Vector2(80.0, 80.0))
	var on_ring: PackedVector2Array = MiniGameDraw.points_on_ring(
		MiniGameDraw.halftone_points(around), centre, 20.0, 40.0, 0.0, PI / 2.0
	)
	assert_bool(on_ring.size() > 0).is_true()
	for dot: Vector2 in on_ring:
		var out_from_centre: float = dot.distance_to(centre)
		assert_bool(out_from_centre >= 20.0 and out_from_centre <= 40.0).is_true()
		# The first quarter turn from the right is down and to the right on a canvas.
		assert_bool(dot.x >= centre.x and dot.y >= centre.y).is_true()


func test_bands_and_hatch_marks_round_a_ring_stay_inside_its_arc() -> void:
	var from: float = 0.37
	var to: float = 2.9
	var slices: PackedVector2Array = MiniGameDraw.ring_band_slices(from, to)
	assert_bool(slices.size() > 3).is_true()
	# A slice's ends are kept at half the precision the arc's are given at, so they can sit a hair outside it.
	var hair: float = 0.00001
	for slice: Vector2 in slices:
		assert_bool(slice.x >= from - hair and slice.y <= to + hair).is_true()
		assert_bool(slice.y > slice.x).is_true()
	var angles: PackedFloat32Array = MiniGameDraw.angles_between(from, to, MiniGameDraw.HATCH_ANGLE)
	assert_bool(angles.size() > 10).is_true()
	for angle: float in angles:
		assert_bool(angle >= from - hair and angle < to + hair).is_true()
	# A longer arc keeps every mark the shorter one had.
	var longer: PackedFloat32Array = MiniGameDraw.angles_between(
		from, to + 1.0, MiniGameDraw.HATCH_ANGLE
	)
	for index: int in angles.size():
		assert_float(longer[index]).is_equal_approx(angles[index], 0.0001)


func test_a_discs_bands_stay_inside_it() -> void:
	var radii: PackedFloat32Array = MiniGameDraw.disc_band_radii(30.0)
	assert_bool(radii.size() >= 2).is_true()
	for band_radius: float in radii:
		assert_bool(band_radius > 0.0).is_true()
		assert_bool(band_radius + MiniGameDraw.BAND_WIDTH / 4.0 <= 30.0).is_true()


# ── How a button answers the pointer ─────────────────────────────────────────


func _custom_feel(feel: String, palette: String = JourneyStyle.PRESET_STONE) -> JourneyStyle:
	return JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_CUSTOM, "palette": palette, "buttons": feel},
		{},
		UITheme.COLOUR_MODE_OFF
	)


func _button_with(feel: String, palette: String = JourneyStyle.PRESET_STONE) -> Button:
	var style: JourneyStyle = _custom_feel(feel, palette)
	return _styled_button(style.accent, style)


# Tint is what every style's buttons did before feels: nothing about it may have moved.
func test_tint_leaves_a_button_exactly_as_it_was() -> void:
	var style: JourneyStyle = _custom_feel(JourneyStyle.BUTTONS_TINT)
	var button: Button = _styled_button(style.accent, style)
	for state: String in ["normal", "hover", "pressed"]:
		var box: StyleBoxFlat = _box(button, state)
		var plain: StyleBoxFlat = StylePanel.button_box(box.border_color, box.bg_color, style)
		assert_int(box.shadow_size).is_equal(plain.shadow_size)
		assert_int(box.border_width_bottom).is_equal(plain.border_width_bottom)
	(
		assert_bool(
			_box(button, "hover").bg_color.is_equal_approx(
				StylePanel.button_hover_fill(style.accent, style)
			)
		)
		. is_true()
	)


func test_a_style_with_no_feel_stored_has_tint() -> void:
	var older: Dictionary = {
		"preset": JourneyStyle.PRESET_CUSTOM, "palette": JourneyStyle.PRESET_STONE
	}
	assert_str(str(JourneyStyle.normalize(older)["buttons"])).is_equal(JourneyStyle.BUTTONS_TINT)
	assert_str(JourneyStyle.app_style().buttons).is_equal(JourneyStyle.BUTTONS_TINT)


# Every feel but Lift and Ghost leaves a button at rest as it was: only the pointer brings it out.
func test_only_lift_and_ghost_change_a_button_at_rest() -> void:
	var plain: StyleBoxFlat = _box(_button_with(JourneyStyle.BUTTONS_TINT), "normal")
	for feel: String in JourneyStyle.BUTTON_FEELS:
		var resting: StyleBoxFlat = _box(_button_with(feel), "normal")
		assert_bool(resting.bg_color.is_equal_approx(plain.bg_color)).is_equal(
			feel != JourneyStyle.BUTTONS_GHOST
		)
		assert_bool(resting.border_width_bottom > plain.border_width_bottom).is_equal(
			feel == JourneyStyle.BUTTONS_LIFT
		)
		assert_bool(resting.shadow_size > plain.shadow_size).is_equal(
			feel == JourneyStyle.BUTTONS_LIFT
		)


func test_glow_is_a_halo_that_grows_when_pressed() -> void:
	var button: Button = _button_with(JourneyStyle.BUTTONS_GLOW)
	var under_pointer: StyleBoxFlat = _box(button, "hover")
	var pressed: StyleBoxFlat = _box(button, "pressed")
	assert_int(under_pointer.shadow_size).is_equal(StylePanel.FEEL_GLOW_SIZE)
	assert_bool(pressed.shadow_size > under_pointer.shadow_size).is_true()
	# A halo sits all round the button, not below it.
	assert_bool(under_pointer.shadow_offset.is_equal_approx(Vector2.ZERO)).is_true()


func test_lift_rises_under_the_pointer_and_sits_flat_when_pressed() -> void:
	var button: Button = _button_with(JourneyStyle.BUTTONS_LIFT)
	var plain: StyleBoxFlat = _box(_button_with(JourneyStyle.BUTTONS_TINT), "normal")
	var resting: StyleBoxFlat = _box(button, "normal")
	var under_pointer: StyleBoxFlat = _box(button, "hover")
	var pressed: StyleBoxFlat = _box(button, "pressed")
	assert_bool(resting.shadow_offset.y > 0.0).is_true()
	assert_bool(under_pointer.shadow_offset.y > resting.shadow_offset.y).is_true()
	assert_bool(under_pointer.shadow_size > resting.shadow_size).is_true()
	assert_int(pressed.shadow_size).is_equal(0)
	# What shows on any surface, however dark: the ledge, and the box and its words moving.
	assert_int(resting.border_width_bottom).is_equal(StylePanel.FEEL_LIFT_RESTING_LEDGE)
	assert_bool(under_pointer.border_width_bottom > resting.border_width_bottom).is_true()
	assert_int(pressed.border_width_bottom).is_equal(plain.border_width_bottom)
	assert_bool(under_pointer.expand_margin_top > 0.0).is_true()
	assert_bool(under_pointer.content_margin_top < resting.content_margin_top).is_true()
	assert_bool(pressed.content_margin_top > resting.content_margin_top).is_true()


# Moving a button's words must not change how much room the button takes, or it would jump as the pointer
# crosses it.
func test_no_feel_changes_the_room_a_button_takes() -> void:
	for feel: String in JourneyStyle.BUTTON_FEELS:
		var button: Button = _button_with(feel)
		var resting: StyleBoxFlat = _box(button, "normal")
		var room: float = resting.content_margin_top + resting.content_margin_bottom
		for state: String in ["hover", "pressed"]:
			var box: StyleBoxFlat = _box(button, state)
			assert_float(box.content_margin_top + box.content_margin_bottom).is_equal_approx(
				room, 0.001
			)
			assert_float(box.content_margin_left).is_equal(resting.content_margin_left)


# The HUD bar gives its buttons a smaller padding of its own, and keeps the way Lift moves their words.
func test_a_bar_button_keeps_the_way_lift_moves_its_words() -> void:
	var style: JourneyStyle = _custom_feel(JourneyStyle.BUTTONS_LIFT)
	var button: Button = auto_free(Button.new())
	HudStyle.style_bar_button(button, style.accent, style)
	var resting: StyleBoxFlat = _box(button, "normal")
	assert_float(resting.content_margin_top).is_equal(resting.content_margin_bottom)
	assert_bool(_box(button, "hover").content_margin_top < resting.content_margin_top).is_true()
	assert_bool(_box(button, "pressed").content_margin_top > resting.content_margin_top).is_true()


func test_underline_is_a_heavy_bar_along_the_bottom_only() -> void:
	var button: Button = _button_with(JourneyStyle.BUTTONS_UNDERLINE)
	var under_pointer: StyleBoxFlat = _box(button, "hover")
	assert_int(under_pointer.border_width_bottom).is_equal(StylePanel.FEEL_UNDERLINE_WIDTH)
	assert_bool(under_pointer.border_width_bottom > under_pointer.border_width_top).is_true()
	assert_int(_box(button, "pressed").border_width_bottom).is_equal(
		StylePanel.FEEL_UNDERLINE_WIDTH
	)


func test_invert_fills_with_the_buttons_colour_under_the_pointer() -> void:
	var style: JourneyStyle = _custom_feel(JourneyStyle.BUTTONS_INVERT)
	var button: Button = _styled_button(style.accent, style)
	assert_bool(_box(button, "hover").bg_color.is_equal_approx(Color(style.accent, 1.0))).is_true()
	(
		assert_bool(
			_box(button, "pressed").bg_color.is_equal_approx(_box(button, "hover").bg_color)
		)
		. is_false()
	)


# Under every feel, on a dark surface and a light one, a button's words can be read on its fill in each state.
func test_a_button_can_be_read_under_every_feel() -> void:
	var words: Dictionary = {
		"normal": "font_color", "hover": "font_hover_color", "pressed": "font_pressed_color"
	}
	for palette: String in [JourneyStyle.PRESET_STONE, JourneyStyle.PRESET_PAPER]:
		for feel: String in JourneyStyle.BUTTON_FEELS:
			var style: JourneyStyle = _custom_feel(feel, palette)
			for colour: Color in [style.accent, style.second]:
				var button: Button = _styled_button(colour, style)
				for state: String in words:
					var fill: Color = Color(_box(button, state).bg_color, 1.0)
					var contrast: float = UITheme.contrast_ratio(
						button.get_theme_color(words[state]), fill
					)
					assert_bool(contrast >= UITheme.MIN_UI_CONTRAST).is_true()


# A button that may be disabled, and SKIP and MAP on a storyboard, take the feel like any other.
func test_a_disableable_button_and_a_corner_button_take_the_feel() -> void:
	var style: JourneyStyle = _custom_feel(JourneyStyle.BUTTONS_UNDERLINE)
	var may_be_disabled: Button = auto_free(Button.new())
	StylePanel.style_disableable_button(may_be_disabled, style.accent, style)
	assert_int(_box(may_be_disabled, "hover").border_width_bottom).is_equal(
		StylePanel.FEEL_UNDERLINE_WIDTH
	)
	var skip: Button = auto_free(Button.new())
	StoryboardStyle.style_corner_button(skip, style.accent, style)
	assert_int(_box(skip, "hover").border_width_bottom).is_equal(StylePanel.FEEL_UNDERLINE_WIDTH)


func test_every_preset_has_the_feel_the_owner_picked() -> void:
	var picked: Dictionary = {
		JourneyStyle.BUTTONS_TINT: [JourneyStyle.PRESET_APP],
		JourneyStyle.BUTTONS_LIFT:
		[
			JourneyStyle.PRESET_STONE,
			JourneyStyle.PRESET_BRASS,
			JourneyStyle.PRESET_GIRLY,
			JourneyStyle.PRESET_TAVERN,
			JourneyStyle.PRESET_PASTEL,
		],
		JourneyStyle.BUTTONS_GLOW:
		[
			JourneyStyle.PRESET_NEON,
			JourneyStyle.PRESET_GLASS,
			JourneyStyle.PRESET_VAPORWAVE,
			JourneyStyle.PRESET_ROYAL,
			JourneyStyle.PRESET_OCEAN,
		],
		JourneyStyle.BUTTONS_UNDERLINE:
		[
			JourneyStyle.PRESET_PAPER,
			JourneyStyle.PRESET_GOTHIC,
			JourneyStyle.PRESET_CONSOLE,
			JourneyStyle.PRESET_WINTER,
		],
		JourneyStyle.BUTTONS_INVERT:
		[JourneyStyle.PRESET_HORROR, JourneyStyle.PRESET_CYBERPUNK, JourneyStyle.PRESET_NOIR],
	}
	var presets_seen: int = 0
	for feel: String in picked:
		for preset: String in picked[feel]:
			assert_str(_style_of(preset).buttons).is_equal(feel)
			presets_seen += 1
	assert_int(presets_seen).is_equal(JourneyStyle.PRESETS.size())


# ── The feels added later ────────────────────────────────────────────────────


func test_heavy_edge_thickens_the_whole_border() -> void:
	var button: Button = _button_with(JourneyStyle.BUTTONS_HEAVY)
	var resting: StyleBoxFlat = _box(button, "normal")
	for state: String in ["hover", "pressed"]:
		var box: StyleBoxFlat = _box(button, state)
		assert_int(box.border_width_left).is_equal(StylePanel.FEEL_HEAVY_EDGE_WIDTH)
		assert_int(box.border_width_top).is_equal(StylePanel.FEEL_HEAVY_EDGE_WIDTH)
		assert_bool(box.border_width_left > resting.border_width_left).is_true()


# At rest a ghost is its words alone, set against the panel; the pointer brings its box out as it would be.
func test_a_ghost_is_only_its_words_until_the_pointer_finds_it() -> void:
	for palette: String in [JourneyStyle.PRESET_STONE, JourneyStyle.PRESET_PAPER]:
		var style: JourneyStyle = _custom_feel(JourneyStyle.BUTTONS_GHOST, palette)
		var button: Button = _styled_button(style.accent, style)
		var resting: StyleBoxFlat = _box(button, "normal")
		assert_float(resting.bg_color.a).is_equal(0.0)
		assert_float(resting.border_color.a).is_equal(0.0)
		var on_the_panel: float = UITheme.contrast_ratio(
			button.get_theme_color("font_color"), Color(style.surface, 1.0)
		)
		assert_bool(on_the_panel >= UITheme.MIN_TEXT_CONTRAST).is_true()
		assert_float(_box(button, "hover").bg_color.a).is_equal(1.0)
		assert_bool(_box(button, "hover").border_color.a > 0.0).is_true()


func test_grow_swells_under_the_pointer_and_is_its_own_size_when_pressed() -> void:
	var button: Button = _button_with(JourneyStyle.BUTTONS_GROW)
	var under_pointer: StyleBoxFlat = _box(button, "hover")
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		assert_float(under_pointer.get_expand_margin(side)).is_equal(StylePanel.FEEL_GROW_BY)
		assert_float(_box(button, "pressed").get_expand_margin(side)).is_equal(0.0)
		assert_float(_box(button, "normal").get_expand_margin(side)).is_equal(0.0)


func test_tab_is_a_heavy_bar_down_the_left_side_only() -> void:
	var button: Button = _button_with(JourneyStyle.BUTTONS_TAB)
	var under_pointer: StyleBoxFlat = _box(button, "hover")
	assert_int(under_pointer.border_width_left).is_equal(StylePanel.FEEL_TAB_WIDTH)
	assert_bool(under_pointer.border_width_left > under_pointer.border_width_right).is_true()
	assert_int(_box(button, "pressed").border_width_left).is_equal(StylePanel.FEEL_TAB_WIDTH)


# Even a frame that cuts a button's corners straight has them rounded off under the pointer.
func test_soften_rounds_a_buttons_corners_whatever_its_frame() -> void:
	for frame: String in [JourneyStyle.FRAME_PLAIN, JourneyStyle.FRAME_NOTCHED]:
		var style: JourneyStyle = (
			JourneyStyle
			. resolve(
				{
					"preset": JourneyStyle.PRESET_CUSTOM,
					"palette": JourneyStyle.PRESET_STONE,
					"frame": frame,
					"buttons": JourneyStyle.BUTTONS_SOFTEN,
				},
				{},
				UITheme.COLOUR_MODE_OFF
			)
		)
		var button: Button = _styled_button(style.accent, style)
		var resting: StyleBoxFlat = _box(button, "normal")
		var under_pointer: StyleBoxFlat = _box(button, "hover")
		assert_int(under_pointer.corner_radius_top_left).is_equal(StylePanel.FEEL_SOFTEN_RADIUS)
		assert_bool(under_pointer.corner_radius_top_left > resting.corner_radius_top_left).is_true()
		assert_bool(under_pointer.corner_detail > 1).is_true()


func test_every_feel_has_a_name_and_no_two_share_one() -> void:
	var names_seen: Dictionary = {}
	for feel: String in JourneyStyle.BUTTON_FEELS:
		var shown_name: String = str(JourneyStyle.BUTTON_FEEL_NAMES[feel])
		assert_bool(names_seen.has(shown_name)).is_false()
		names_seen[shown_name] = true
