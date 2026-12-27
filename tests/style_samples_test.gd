extends GdUnitTestSuite

# The style editor's pictures of the round's display, the map and the end screen (HudSample, MapSample,
# EndScreenSample), and what they share (StyleSampleBase).

const GOTHIC: Dictionary = {"preset": JourneyStyle.PRESET_GOTHIC}
const GIRLY: Dictionary = {"preset": JourneyStyle.PRESET_GIRLY}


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
		for preset: String in JourneyStyle.PRESETS:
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
	var gothic: JourneyStyle = JourneyStyle.resolve(GOTHIC, {}, UITheme.colour_mode)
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
	var gothic: JourneyStyle = JourneyStyle.resolve(GOTHIC, {}, UITheme.colour_mode)
	var sample: StyleSampleBase = _shown(auto_free(EndScreenSample.new()), GOTHIC)
	var high_score_lines: int = 0
	for label: Label in _labels_of(sample):
		if label.text.contains("HIGH SCORE"):
			high_score_lines += 1
			var gold: Color = label.get_theme_color("font_color")
			assert_bool(gold.is_equal_approx(gothic.text_colour(UITheme.AMBER))).is_true()
			assert_bool(gold.is_equal_approx(gothic.text_colour(gothic.accent))).is_false()
	assert_int(high_score_lines).is_equal(1)


# ── The style's typeface ─────────────────────────────────────────────────────

# Any typeface that can be read stands in for an author's own.
const A_TYPEFACE: String = "res://assets/fonts/NotoSansSymbols2-Regular.ttf"
const WITH_A_TYPEFACE: Dictionary = {"preset": JourneyStyle.PRESET_GOTHIC, "font": A_TYPEFACE}
const WITH_IT_FOR_STORY_TEXT_TOO: Dictionary = {
	"preset": JourneyStyle.PRESET_GOTHIC, "font": A_TYPEFACE, "font_story": true
}


# A preview of `kind`, in the tree and showing `stored`.
func _preview(kind: GDScript, stored: Dictionary) -> Control:
	var preview: Control = auto_free(kind.new())
	add_child(preview)
	preview.size = Vector2(560.0, 420.0)
	preview.call("show_style", stored)
	return preview


# The label under `root` that reads `text`, or null.
func _label_reading(root: Node, text: String) -> Label:
	for child: Node in root.get_children():
		var label: Label = child as Label
		if label != null and label.text == text:
			return label
		var deeper: Label = _label_reading(child, text)
		if deeper != null:
			return deeper
	return null


func _is_in_the_typeface(preview: Control, text: String) -> bool:
	var label: Label = _label_reading(preview, text)
	assert_object(label).is_not_null()
	return label != null and label.has_theme_font_override("font")


func test_the_typeface_can_be_read() -> void:
	assert_bool(StyleFiles.font_can_be_read(A_TYPEFACE)).is_true()


# The fork's title and its cards' names are headings on the real screen, so they are here.
func test_the_fork_preview_shows_the_typeface_on_its_headings() -> void:
	var preview: Control = _preview(ForkSample, WITH_A_TYPEFACE)
	assert_bool(_is_in_the_typeface(preview, ForkSample.TITLE)).is_true()
	assert_bool(_is_in_the_typeface(preview, ForkSample.CARD_NAMES[0])).is_true()
	# Its line under the title is story text, which the author has not chosen the typeface for.
	assert_bool(_is_in_the_typeface(preview, ForkSample.SUBTITLE)).is_false()


func test_the_shop_preview_shows_the_typeface_on_its_headings() -> void:
	var preview: Control = _preview(ShopSample, WITH_A_TYPEFACE)
	assert_bool(_is_in_the_typeface(preview, ShopSample.TITLE)).is_true()
	assert_bool(_is_in_the_typeface(preview, ShopSample.SUBTITLE)).is_false()


func test_story_text_in_the_previews_takes_the_typeface_when_the_author_chose_that() -> void:
	(
		assert_bool(
			_is_in_the_typeface(
				_preview(ForkSample, WITH_IT_FOR_STORY_TEXT_TOO), ForkSample.SUBTITLE
			)
		)
		. is_true()
	)
	(
		assert_bool(
			_is_in_the_typeface(
				_preview(ShopSample, WITH_IT_FOR_STORY_TEXT_TOO), ShopSample.SUBTITLE
			)
		)
		. is_true()
	)


func test_the_end_screen_preview_shows_the_typeface_on_its_score() -> void:
	var preview: Control = _preview(EndScreenSample, WITH_A_TYPEFACE)
	assert_bool(_is_in_the_typeface(preview, "JOURNEY COMPLETE")).is_true()
	assert_bool(_is_in_the_typeface(preview, "4250 PTS")).is_true()
	assert_bool(_is_in_the_typeface(preview, "★  NEW HIGH SCORE  ★")).is_true()


func test_a_preview_with_no_typeface_stays_in_the_apps_font() -> void:
	var preview: Control = _preview(ForkSample, GOTHIC)
	assert_bool(_is_in_the_typeface(preview, ForkSample.TITLE)).is_false()
