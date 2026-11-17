extends GdUnitTestSuite

# The style editor's pictures of the round's display, the map and the end screen (HudSample, MapSample,
# EndScreenSample), and what they share (StyleSampleBase).

const GOTHIC: Dictionary = {"preset": MiniGameStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": MiniGameStyle.PRESET_GIRLY}


func _shown(sample: StyleSampleBase, stored: Dictionary) -> StyleSampleBase:
	add_child(sample)
	sample.size = Vector2(720.0, 520.0)
	sample.show_style(stored)
	return sample


func _labels_of(sample: StyleSampleBase) -> Array:
	return sample._content.find_children("*", "Label", true, false)


func test_every_preview_builds_for_every_preset_and_for_none() -> void:
	var samples: Array[StyleSampleBase] = [
		auto_free(HudSample.new()), auto_free(MapSample.new()), auto_free(EndScreenSample.new())
	]
	for sample: StyleSampleBase in samples:
		_shown(sample, {})
		assert_bool(sample.is_styled()).is_false()
		for preset: String in MiniGameStyle.PRESETS:
			sample.show_style({"preset": preset})
			assert_object(sample._content).is_not_null()
			assert_bool(_labels_of(sample).size() > 0).is_true()
		assert_bool(sample.is_styled()).is_true()


# Showing another style rebuilds the picture rather than adding to it.
func test_showing_another_style_replaces_the_picture() -> void:
	var sample: StyleSampleBase = _shown(auto_free(EndScreenSample.new()), GOTHIC)
	var first: Control = sample._content
	sample.show_style(GIRLY)
	assert_object(sample._content).is_not_same(first)
	assert_bool(first.is_queued_for_deletion()).is_true()


func test_the_rounds_bar_shows_the_score_in_the_accent_and_coins_in_their_own_colour() -> void:
	var gothic: MiniGameStyle = MiniGameStyle.resolve(GOTHIC, {}, UITheme.colour_mode)
	var sample: StyleSampleBase = _shown(auto_free(HudSample.new()), GOTHIC)
	var colours: Dictionary = {}
	for label: Label in _labels_of(sample):
		colours[label.text] = label.get_theme_color("font_color")
	var score: Color = colours["4,250 PTS"]
	assert_bool(score.is_equal_approx(HudStyle.on_bar(gothic.accent, gothic))).is_true()
	var coins: Color = colours["♦ 120"]
	assert_bool(coins.is_equal_approx(HudStyle.on_bar(UITheme.COIN, gothic))).is_true()


# Each kind of node on the map keeps a colour of its own.
func test_the_maps_kinds_have_colours_of_their_own() -> void:
	var seen: Array = []
	for node: Dictionary in MapSample.NODES:
		var colour: Color = MapSample.kind_colour(node["kind"])
		assert_bool(seen.has(colour)).is_false()
		seen.append(colour)
	assert_bool(MapSample.kind_colour("BOSS").is_equal_approx(UITheme.DANGER)).is_true()


func test_the_maps_nodes_are_placed_inside_its_panel() -> void:
	var sample: MapSample = _shown(auto_free(MapSample.new()), GOTHIC)
	var panel: Rect2 = sample._panel_rect()
	var placed: int = 0
	for child: Node in sample._content.get_children():
		var control: Control = child as Control
		if control != null and control.has_meta("at"):
			placed += 1
			assert_bool(panel.has_point(control.position + control.size / 2.0)).is_true()
	# Four nodes, the one not yet reached, and the mark for where the player is.
	assert_int(placed).is_equal(MapSample.NODES.size() + 2)


# The end screen's new high score keeps its gold under a style.
func test_the_end_screens_high_score_keeps_its_gold() -> void:
	var gothic: MiniGameStyle = MiniGameStyle.resolve(GOTHIC, {}, UITheme.colour_mode)
	var sample: StyleSampleBase = _shown(auto_free(EndScreenSample.new()), GOTHIC)
	var high_score_lines: int = 0
	for label: Label in _labels_of(sample):
		if label.text.contains("HIGH SCORE"):
			high_score_lines += 1
			var gold: Color = label.get_theme_color("font_color")
			assert_bool(gold.is_equal_approx(gothic.text_colour(UITheme.AMBER))).is_true()
			assert_bool(gold.is_equal_approx(gothic.text_colour(gothic.accent))).is_false()
	assert_int(high_score_lines).is_equal(1)
