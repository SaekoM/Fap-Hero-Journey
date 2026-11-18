class_name ButtonLetters
extends RefCounted

# Keeps the letters of a row of buttons on one line.
#
# A button centres its text by the height of the whole line. A symbol such as ◇ or ▤ comes from a fallback font
# whose line is taller or sits differently, so a label with one has its letters pushed up or down, and "◇ MAP"
# ends up off the line of "< MENU" beside it. This moves each button's text back by exactly that much, by taking
# from one of its box's margins and giving to the other, so the letters are centred whatever stands beside them.

const BOX_STATES: Array[String] = ["normal", "hover", "pressed", "disabled"]


# How far a line's baseline sits below where it would with letters alone, given the ascent and descent of the
# whole line and of the letters' own font. Negative when the letters were pushed up.
static func baseline_shift(
	line_ascent: float, line_descent: float, letters_ascent: float, letters_descent: float
) -> float:
	return ((line_ascent - line_descent) - (letters_ascent - letters_descent)) / 2.0


# The same for `button`'s text as it is drawn now, in whole pixels.
static func shift_of(button: Button) -> int:
	var font: Font = button.get_theme_font("font")
	var font_size: int = button.get_theme_font_size("font_size")
	if font == null or button.text == "":
		return 0
	var line: TextLine = TextLine.new()
	line.add_string(button.text, font, font_size)
	return roundi(
		baseline_shift(
			line.get_line_ascent(),
			line.get_line_descent(),
			font.get_ascent(font_size),
			font.get_descent(font_size)
		)
	)


# Centres `button`'s letters. `pad_top` and `pad_bottom` are the margins its boxes have above and below the text
# before any correction, so this can be called again after its text or its style changes.
static func centre(button: Button, pad_top: int, pad_bottom: int) -> void:
	var margins: Vector2i = corrected_margins(shift_of(button), pad_top, pad_bottom)
	# Read for every state before any is written, since each is measured against the button at rest.
	var moved_down: Dictionary = {}
	for state: String in BOX_STATES:
		moved_down[state] = moved_by_its_feel(button, state)
	for state: String in BOX_STATES:
		if not button.has_theme_stylebox_override(state):
			continue
		var box: StyleBox = button.get_theme_stylebox(state)
		box.content_margin_top = margins.x + float(moved_down[state])
		box.content_margin_bottom = margins.y - float(moved_down[state])


# How far `button`'s style has moved its words down in `state` compared with the button at rest (up, for a
# negative number): a style's button feel may lift them under the pointer or sink them when pressed
# (StylePanel.give_feel). Measured against the resting box, so it comes out the same however often the letters
# have been centred.
static func moved_by_its_feel(button: Button, state: String) -> float:
	if (
		not button.has_theme_stylebox_override(state)
		or not button.has_theme_stylebox_override("normal")
	):
		return 0.0
	var box: StyleBox = button.get_theme_stylebox(state)
	var resting: StyleBox = button.get_theme_stylebox("normal")
	var leans: float = box.content_margin_top - box.content_margin_bottom
	var resting_leans: float = resting.content_margin_top - resting.content_margin_bottom
	return (leans - resting_leans) / 2.0


# The top and bottom margins that undo `shift`: the text moves up by what it was pushed down, or down by what it
# was pushed up, and never further than there is margin to take from. The two still add up to what they did.
static func corrected_margins(shift: int, pad_top: int, pad_bottom: int) -> Vector2i:
	var undo: int = clampi(shift, -pad_bottom, pad_top)
	return Vector2i(pad_top - undo, pad_bottom + undo)
