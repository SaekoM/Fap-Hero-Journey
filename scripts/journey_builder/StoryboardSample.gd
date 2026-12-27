class_name StoryboardSample
extends Control

# A small picture of a storyboard line in a journey's style, for the style editor: the scene, the bar with a speaker
# and a line, and SKIP and MAP in the corner. It draws what StoryboardScreen builds (StoryboardStyle), at a size
# that fits the editor: floating and framed under a style, docked edge to edge without one.

const SCENE_TOP: Color = Color(0.20, 0.22, 0.30)
const SCENE_BOTTOM: Color = Color(0.08, 0.08, 0.12)
const BAR_HEIGHT_SHARE: float = 0.34
# The sample is a share of a screen's size, so the bar's margin and the frame keep their real sizes and only the
# text is set smaller.
const TEXT_INSET: float = 26.0
const SPEAKER_FONT_SIZE: int = 12
const LINE_FONT_SIZE: int = 15
const LINE_GAP: float = 8.0
const CORNER_INSET: float = 10.0
const CORNER_BUTTON_SIZE: Vector2 = Vector2(58.0, 22.0)
const CORNER_BUTTON_GAP: float = 8.0
const CORNER_FONT_SIZE: int = 10
const DOCKED_LINE_WIDTH: float = 2.0
const SPEAKER: String = "SPEAKER"
const LINE: String = "A line of the story, as your players will read it."

var _stored: Dictionary = {}
var _style: JourneyStyle = JourneyStyle.app_style()


# Shows `stored`, a journey's style as it is saved: {} is the app's own.
func show_style(stored: Dictionary) -> void:
	_stored = JourneyStyle.normalize(stored)
	_style = StyleInEffect.for_screen(_stored)
	queue_redraw()


func is_styled() -> bool:
	return StyleInEffect.brings_a_look(_stored)


# Where the bar is in the sample.
func bar_rect() -> Rect2:
	var margin: float = StoryboardStyle.bar_margin(_style)
	var height: float = size.y * BAR_HEIGHT_SHARE
	return Rect2(margin, size.y - margin - height, size.x - 2.0 * margin, height)


func _draw() -> void:
	_draw_scene()
	var bar: Rect2 = bar_rect()
	if is_styled():
		draw_style_box(StoryboardStyle.bar_box(_style), bar)
		draw_set_transform(bar.position)
		StylePanel.draw_picture_in(self, StylePanel.picture_area(bar.size, _style), _style)
		StylePanel.draw_frame_in(self, bar.size, _style)
		draw_set_transform(Vector2.ZERO)
		_draw_text(bar, StoryboardStyle.speaker_colour(_style), _style.text)
	else:
		draw_rect(bar, UITheme.BAR_BG)
		draw_line(bar.position, bar.position + Vector2(bar.size.x, 0.0), UITheme.CYAN, 2.0)
		_draw_text(bar, UITheme.CYAN, UITheme.WHITE_SOFT)
	_draw_corner_buttons()


# A stand-in for the scene's picture: dusk, top to bottom.
func _draw_scene() -> void:
	var corners: PackedVector2Array = PackedVector2Array(
		[Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y)]
	)
	var colours: PackedColorArray = PackedColorArray(
		[SCENE_TOP, SCENE_TOP, SCENE_BOTTOM, SCENE_BOTTOM]
	)
	draw_polygon(corners, colours)


func _draw_text(bar: Rect2, speaker_colour: Color, line_colour: Color) -> void:
	var font: Font = get_theme_font("font", "Label")
	# The speaker's name is a heading, so it is in the style's typeface where there is one. The line is story
	# text, and is in it only where the author ticked that.
	var speaker_font: Font = StyleFiles.heading_font(_style) if is_styled() else null
	if speaker_font == null:
		speaker_font = font
	var line_font: Font = StyleFiles.story_font(_style) if is_styled() else null
	if line_font == null:
		line_font = font
	var left: float = bar.position.x + TEXT_INSET
	var speaker_baseline: float = bar.position.y + TEXT_INSET + SPEAKER_FONT_SIZE
	var room: float = bar.size.x - 2.0 * TEXT_INSET
	draw_string(
		speaker_font,
		Vector2(left, speaker_baseline),
		SPEAKER,
		HORIZONTAL_ALIGNMENT_LEFT,
		room,
		SPEAKER_FONT_SIZE,
		speaker_colour
	)
	draw_string(
		line_font,
		Vector2(left, speaker_baseline + LINE_GAP + LINE_FONT_SIZE),
		LINE,
		HORIZONTAL_ALIGNMENT_LEFT,
		room,
		LINE_FONT_SIZE,
		line_colour
	)


# SKIP in the top right corner, and MAP to its left.
func _draw_corner_buttons() -> void:
	var skip: Rect2 = Rect2(
		Vector2(size.x - CORNER_INSET - CORNER_BUTTON_SIZE.x, CORNER_INSET), CORNER_BUTTON_SIZE
	)
	var map: Rect2 = Rect2(
		skip.position - Vector2(CORNER_BUTTON_SIZE.x + CORNER_BUTTON_GAP, 0.0), CORNER_BUTTON_SIZE
	)
	if is_styled():
		_draw_corner_button(skip, "SKIP", _style.text_dim)
		_draw_corner_button(map, "MAP", _style.second)
	else:
		_draw_plain_corner_button(skip, "SKIP", UITheme.DARK_TEXT)
		_draw_plain_corner_button(map, "MAP", UITheme.PURPLE_BRIGHT)


func _draw_corner_button(button: Rect2, text: String, colour: Color) -> void:
	var resting: Color = _style.surface_deep
	var edge: Color = JourneyStyle.readable_on(colour, resting, UITheme.MIN_UI_CONTRAST)
	draw_style_box(StoryboardStyle.corner_button_box(edge, resting, _style), button)
	_draw_button_text(
		button, text, JourneyStyle.readable_on(colour, resting, UITheme.MIN_TEXT_CONTRAST)
	)


func _draw_plain_corner_button(button: Rect2, text: String, colour: Color) -> void:
	draw_rect(button, Color(colour, 0.1))
	draw_rect(button, colour, false, 1.0)
	_draw_button_text(button, text, colour)


func _draw_button_text(button: Rect2, text: String, colour: Color) -> void:
	var font: Font = get_theme_font("font", "Label")
	var baseline: float = button.position.y + (button.size.y + CORNER_FONT_SIZE) / 2.0 - 2.0
	draw_string(
		font,
		Vector2(button.position.x, baseline),
		text,
		HORIZONTAL_ALIGNMENT_CENTER,
		button.size.x,
		CORNER_FONT_SIZE,
		colour
	)
