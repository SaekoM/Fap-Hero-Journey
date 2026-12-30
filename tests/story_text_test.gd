extends GdUnitTestSuite
# StoryText: the run's numbers written into a storyboard line.


func _now() -> Dictionary:
	return {
		"counters": {"laps": 4},
		"counter_names": ["laps", "Grit", "coins left"],
		"coins": 120,
		"score": 9000,
		"item_names": ["Key", "Safe Word"],
		"held_items": ["Key", "Key", "Safe Word"],
	}


func test_a_counter_in_brackets_shows_its_number() -> void:
	assert_str(StoryText.fill("That was lap {laps}.", _now())).is_equal("That was lap 4.")
	assert_str(StoryText.fill("{ laps } and {LAPS}", _now())).is_equal("4 and 4")


func test_a_counter_nothing_has_moved_yet_shows_zero() -> void:
	assert_str(StoryText.fill("Grit: {grit}", _now())).is_equal("Grit: 0")


func test_coins_score_and_items_show_their_numbers() -> void:
	var line: String = "{coins} coins, {score} points, {item:key} keys, {item: Safe Word} word"
	assert_str(StoryText.fill(line, _now())).is_equal("120 coins, 9000 points, 2 keys, 1 word")


func test_an_item_the_player_does_not_hold_shows_zero() -> void:
	var now: Dictionary = _now()
	now["held_items"] = []
	assert_str(StoryText.fill("{item:Key}", now)).is_equal("0")


func test_a_counter_of_the_journey_called_coins_wins_over_the_purse() -> void:
	var now: Dictionary = _now()
	now["counter_names"] = ["coins"]
	now["counters"] = {"coins": 7}
	assert_str(StoryText.fill("{coins}", now)).is_equal("7")


func test_brackets_around_anything_else_stay_as_typed() -> void:
	var line: String = "{sigh} She {laughs}. {item:Sword} {} {two\nlines}"
	assert_str(StoryText.fill(line, _now())).is_equal(line)
	assert_str(StoryText.fill("No brackets here.", _now())).is_equal("No brackets here.")
	assert_str(StoryText.fill("", {})).is_equal("")


func test_the_builder_hears_which_names_nothing_answers_to() -> void:
	var line: String = "{laps} {lpas} {coins} {item:Key} {item:Sword} {lpas}"
	var unread: Array = StoryText.unread_names(line, ["laps"], ["Key"])
	assert_array(unread).is_equal(["{lpas}", "{item:Sword}"])
	assert_array(StoryText.unread_names("plain", ["laps"], [])).is_empty()
