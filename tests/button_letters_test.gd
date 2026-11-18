extends GdUnitTestSuite

# ButtonLetters: keeping a row of buttons' letters on one line when some labels carry a symbol from a fallback
# font. The font metrics themselves are the engine's; these cover the sums and what is done with them.


func test_letters_alone_are_not_shifted() -> void:
	assert_float(ButtonLetters.baseline_shift(12.0, 4.0, 12.0, 4.0)).is_equal(0.0)


# A symbol that hangs lower than the letters makes the line deeper, which pushes the letters up.
func test_a_deeper_line_pushes_the_letters_up() -> void:
	assert_float(ButtonLetters.baseline_shift(12.0, 10.0, 12.0, 4.0)).is_equal(-3.0)


func test_a_taller_line_pushes_the_letters_down() -> void:
	assert_float(ButtonLetters.baseline_shift(18.0, 4.0, 12.0, 4.0)).is_equal(3.0)


# Letters pushed up are moved back down: more margin above, less below, and the same in all.
func test_the_margins_undo_the_shift_and_still_add_up() -> void:
	assert_that(ButtonLetters.corrected_margins(-3, 8, 8)).is_equal(Vector2i(11, 5))
	assert_that(ButtonLetters.corrected_margins(3, 8, 8)).is_equal(Vector2i(5, 11))
	assert_that(ButtonLetters.corrected_margins(0, 8, 8)).is_equal(Vector2i(8, 8))


func test_a_shift_never_takes_more_than_the_margin_there_is() -> void:
	assert_that(ButtonLetters.corrected_margins(-20, 8, 8)).is_equal(Vector2i(16, 0))
	assert_that(ButtonLetters.corrected_margins(20, 8, 8)).is_equal(Vector2i(0, 16))


func _button(text: String) -> Button:
	var button: Button = auto_free(Button.new())
	button.text = text
	for state: String in ButtonLetters.BOX_STATES:
		var box: StyleBoxFlat = StyleBoxFlat.new()
		box.content_margin_top = 8.0
		box.content_margin_bottom = 8.0
		button.add_theme_stylebox_override(state, box)
	add_child(button)
	return button


# Whatever the label, every state's box ends with the same pair of margins, and they still add up to sixteen.
func test_every_state_of_a_button_gets_the_same_corrected_margins() -> void:
	for text: String in ["< MENU", "◇ MAP", "▤ INVENTORY", ""]:
		var button: Button = _button(text)
		ButtonLetters.centre(button, 8, 8)
		var first: StyleBox = button.get_theme_stylebox("normal")
		for state: String in ButtonLetters.BOX_STATES:
			var box: StyleBox = button.get_theme_stylebox(state)
			assert_float(box.content_margin_top).is_equal(first.content_margin_top)
			assert_float(box.content_margin_top + box.content_margin_bottom).is_equal(16.0)


# Called again, it starts from the margins it is given, not from what it left last time.
func test_centring_twice_is_the_same_as_once() -> void:
	var button: Button = _button("◇ MAP")
	ButtonLetters.centre(button, 8, 8)
	var once: float = button.get_theme_stylebox("normal").content_margin_top
	ButtonLetters.centre(button, 8, 8)
	assert_float(button.get_theme_stylebox("normal").content_margin_top).is_equal(once)


func test_a_button_with_no_boxes_of_its_own_is_left_alone() -> void:
	var button: Button = auto_free(Button.new())
	button.text = "◇ MAP"
	add_child(button)
	ButtonLetters.centre(button, 8, 8)
	assert_bool(button.has_theme_stylebox_override("normal")).is_false()


# A style's button feel may move a button's words up under the pointer and down when pressed. Centring the
# letters keeps that, on top of its own correction, however often it is done.
func test_centring_keeps_the_way_a_buttons_feel_moves_its_words() -> void:
	var button: Button = _button("◇ MAP")
	var under_pointer: StyleBox = button.get_theme_stylebox("hover")
	under_pointer.content_margin_top = 6.0
	under_pointer.content_margin_bottom = 10.0
	var pressed: StyleBox = button.get_theme_stylebox("pressed")
	pressed.content_margin_top = 9.0
	pressed.content_margin_bottom = 7.0
	for _again: int in 3:
		ButtonLetters.centre(button, 8, 8)
		var resting: StyleBox = button.get_theme_stylebox("normal")
		assert_float(under_pointer.content_margin_top).is_equal(resting.content_margin_top - 2.0)
		assert_float(pressed.content_margin_top).is_equal(resting.content_margin_top + 1.0)
		for state: String in ButtonLetters.BOX_STATES:
			var box: StyleBox = button.get_theme_stylebox(state)
			assert_float(box.content_margin_top + box.content_margin_bottom).is_equal(16.0)
