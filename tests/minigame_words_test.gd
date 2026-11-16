extends GdUnitTestSuite

# A game's own words (MiniGameWords) and its character's lines (GameCharacterView): what is kept, what the game then
# shows, and that a game left alone shows exactly what it always did.

const RecordingDevice = preload("res://tests/recording_device.gd")


func _game(kind: String, words: Dictionary = {}) -> Dictionary:
	return MiniGameLibrary.normalize_definition({"id": "mg_test", "kind": kind, "words": words})


func _with_character(kind: String, moments: Dictionary) -> Dictionary:
	return (
		MiniGameLibrary
		. normalize_definition(
			# With an id, because the library drops a game that has none.
			{
				"id": "mg_spoken",
				"kind": kind,
				"game_character": {"character": "c_vex", "moments": moments}
			}
		)
	)


# ── The table ────────────────────────────────────────────────────────────────


func test_every_game_has_words() -> void:
	for kind: String in MiniGameLibrary.KINDS:
		assert_bool(MiniGameWords.keys_for(kind).size() > 0).is_true()


func test_every_word_is_in_capitals_fits_its_place_and_says_where_it_shows() -> void:
	for kind: String in MiniGameWords.WORDS:
		var seen: Dictionary = {}
		for key: String in MiniGameWords.keys_for(kind):
			assert_bool(seen.has(key)).is_false()
			seen[key] = true
			var own: String = MiniGameWords.default_word(kind, key)
			assert_str(own).is_not_empty()
			assert_str(own).is_equal(own.to_upper())
			assert_bool(own.length() <= MiniGameWords.limit(kind, key)).is_true()
			assert_str(MiniGameWords.where_shown(kind, key)).is_not_empty()


func test_a_word_a_game_doesnt_have_is_nothing() -> void:
	assert_str(MiniGameWords.default_word(StopTheBarGame.KIND, "jackpot")).is_empty()
	assert_int(MiniGameWords.limit(StopTheBarGame.KIND, "jackpot")).is_equal(0)


# ── What is kept ─────────────────────────────────────────────────────────────


func test_only_a_games_own_changed_words_are_kept() -> void:
	var words: Dictionary = MiniGameWords.normalize(
		{"traps": "  Curses ", "bank": "", "jackpot": "Glory", "shields": "shields", "junk": 4},
		PushYourLuckGame.KIND
	)
	assert_dict(words).is_equal({"traps": "Curses"})


func test_a_word_is_cut_to_where_it_is_drawn() -> void:
	var words: Dictionary = MiniGameWords.normalize(
		{"bank": "Run for your life now"}, PushYourLuckGame.KIND
	)
	assert_str(words["bank"]).is_equal("Run for your")
	assert_int(str(words["bank"]).length()).is_equal(MiniGameWords.SLOT_LIMITS["button"])


func test_words_that_arent_a_dictionary_are_none() -> void:
	assert_dict(MiniGameWords.normalize("curses", PushYourLuckGame.KIND)).is_empty()
	assert_dict(MiniGameWords.normalize(null, PushYourLuckGame.KIND)).is_empty()


func test_a_games_words_survive_the_library() -> void:
	var definition: Dictionary = _game(DoubleOrNothingGame.KIND, {"jackpot": "Glory", "junk": "x"})
	assert_dict(definition["words"]).is_equal({"jackpot": "Glory"})
	var loaded: Dictionary = MiniGameLibrary.parse_library([definition])[0]
	assert_dict(loaded["words"]).is_equal({"jackpot": "Glory"})


func test_a_new_game_has_no_words_of_its_own() -> void:
	for kind: String in MiniGameLibrary.KINDS:
		var definition: Dictionary = MiniGameLibrary.new_definition(kind)
		assert_dict(definition["words"]).is_empty()
		assert_bool(MiniGameWords.has_own(definition)).is_false()


# ── What the game shows ──────────────────────────────────────────────────────


func test_a_changed_word_is_shown_in_capitals() -> void:
	var definition: Dictionary = _game(PushYourLuckGame.KIND, {"traps": "Curses"})
	assert_str(MiniGameWords.word(definition, "traps")).is_equal("CURSES")
	assert_str(MiniGameWords.word(definition, "shields")).is_equal("SHIELDS")


func test_a_quick_time_event_picks_from_the_words_it_is_handed() -> void:
	var kind: String = QuickTimeEventGame.KIND
	assert_str(MiniGameWords.pick({"dodged": "Parried"}, kind, "dodged")).is_equal("PARRIED")
	assert_str(MiniGameWords.pick({}, kind, "hit")).is_equal("HIT")


# With no words changed, a game's rules are the sentences it always had.
func test_rules_stay_as_they_were_with_no_words_changed() -> void:
	var screen: MiniGameScreen = auto_free(MiniGameScreen.new())
	add_child(screen)
	screen.set_process(false)
	screen._definition = _game(PushYourLuckGame.KIND)
	assert_str(screen._instructions()).starts_with("You start with a small pot. Bank it to keep it")
	screen._definition = _game(DoubleOrNothingGame.KIND)
	assert_str(screen._instructions()).contains("Cash out to keep it, or risk it")


# With a word changed, the rules name things as the screen does.
func test_rules_use_the_games_own_words_once_any_is_changed() -> void:
	var screen: MiniGameScreen = auto_free(MiniGameScreen.new())
	add_child(screen)
	screen.set_process(false)
	screen._definition = _game(PushYourLuckGame.KIND, {"traps": "Curses", "bank": "Flee"})
	var bag_rules: String = screen._instructions()
	assert_str(bag_rules).contains("FLEE keeps it")
	assert_str(bag_rules).contains("CURSES")
	assert_bool(bag_rules.contains("TRAPS")).is_false()
	assert_bool(bag_rules.contains("%")).is_false()
	screen._definition = _game(DoubleOrNothingGame.KIND, {"spin": "Dare"})
	var ladder_rules: String = screen._instructions()
	assert_str(ladder_rules).contains("DARE risks it")
	assert_str(ladder_rules).contains("50% chance of WIN")


func test_stop_the_bar_calls_its_stops_by_the_games_own_words() -> void:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": StopTheBarGame.KIND, "words": {"dead_on": "Bullseye", "flawless": "Untouchable"}}
	)
	var view: StopTheBarView = auto_free(StopTheBarView.new())
	add_child(view)
	view.set_process(false)
	view.setup(definition, StopTheBarGame.new(definition["knobs"], 1), RecordingDevice.new(), null)
	assert_str(view._dead_on_word(1.0)).is_equal("BULLSEYE")
	assert_str(view._word("flawless")).is_equal("UNTOUCHABLE")
	assert_str(view._word("missed")).is_equal("MISSED")


func test_double_or_nothing_puts_its_own_words_on_its_buttons_and_tower() -> void:
	var definition: Dictionary = (
		MiniGameLibrary
		. normalize_definition(
			{
				"kind": DoubleOrNothingGame.KIND,
				"words": {"cash_out": "Leave", "spin": "Dare", "rung": "Step", "holding": "Yours"},
			}
		)
	)
	var view: DoubleOrNothingView = auto_free(DoubleOrNothingView.new())
	add_child(view)
	var game: DoubleOrNothingGame = DoubleOrNothingGame.new(3, 50, 1)
	view.setup(definition, game, RecordingDevice.new(), null)
	assert_str(view._cash_btn.text).is_equal("LEAVE")
	assert_str(view._spin_btn.text).is_equal("DARE  (E)")
	var held_row: Label = view._row_for(1).get_child(0)
	assert_str(held_row.text).contains("STEP 1")
	assert_str(held_row.text).contains("◀ YOURS")


func test_push_your_luck_names_its_tokens_and_buttons_in_its_own_words() -> void:
	var definition: Dictionary = (
		MiniGameLibrary
		. normalize_definition(
			{
				"kind": PushYourLuckGame.KIND,
				"words": {"bank": "Flee", "push": "Delve", "pot": "Haul", "risk": "Doom"},
			}
		)
	)
	var view: PushYourLuckView = auto_free(PushYourLuckView.new())
	add_child(view)
	view.set_process(false)
	view.setup(
		definition, PushYourLuckGame.new(definition["knobs"], 1), RecordingDevice.new(), null
	)
	assert_str(view._bank_btn.text).is_equal("FLEE")
	assert_str(view._push_btn.text).is_equal("DELVE  (E)")
	assert_str(view._risk_label.text).starts_with("DOOM  ")


# ── Character lines ──────────────────────────────────────────────────────────


func test_a_moment_keeps_up_to_three_lines() -> void:
	var lines: Array = GameCharacterView.normalize_lines(["  One ", "", "Two", "Three", "Four"])
	assert_array(lines).is_equal(["One", "Two", "Three"])
	assert_array(GameCharacterView.normalize_lines("One")).is_empty()


func test_a_line_is_cut_to_its_limit() -> void:
	var long_line: String = "x".repeat(GameCharacterView.LONGEST_LINE + 40)
	var lines: Array = GameCharacterView.normalize_lines([long_line])
	assert_int(str(lines[0]).length()).is_equal(GameCharacterView.LONGEST_LINE)


func test_lines_survive_the_library_on_their_own_moment() -> void:
	var definition: Dictionary = _with_character(
		SafeCrackerGame.KIND, {"wrong": {"lines": ["Try again.", "Cold."]}}
	)
	var moments: Dictionary = definition["game_character"]["moments"]
	assert_array(moments["wrong"]["lines"]).is_equal(["Try again.", "Cold."])
	var loaded: Dictionary = MiniGameLibrary.parse_library([definition])[0]
	assert_array(loaded["game_character"]["moments"]["wrong"]["lines"]).is_equal(
		["Try again.", "Cold."]
	)
	assert_bool(GameCharacterView.has_lines(definition)).is_true()


# A moment with nothing to say stores no lines, so a character from before lines saves exactly as it did.
func test_a_moment_with_nothing_to_say_stores_no_lines() -> void:
	var definition: Dictionary = _with_character(
		SafeCrackerGame.KIND, {"wrong": {"lines": ["", "  "]}}
	)
	(
		assert_bool((definition["game_character"]["moments"]["wrong"] as Dictionary).has("lines"))
		. is_false()
	)
	assert_bool(GameCharacterView.has_lines(definition)).is_false()
	(
		assert_bool(
			GameCharacterView.has_lines(MiniGameLibrary.new_definition(SafeCrackerGame.KIND))
		)
		. is_false()
	)


func _speaking_view(moments: Dictionary) -> GameCharacterView:
	var view: GameCharacterView = auto_free(GameCharacterView.new())
	view._character = {"name": "Vex"}
	view._moments = moments
	return view


func test_a_moments_lines_take_turns_and_start_again() -> void:
	var view: GameCharacterView = _speaking_view({"wrong": {"lines": ["One.", "Two."]}})
	var said: Array[String] = []
	view.spoke.connect(
		func(speaker: String, line: String) -> void: said.append(speaker + ": " + line)
	)
	for _turn: int in 5:
		view.speak("wrong")
	assert_array(said).is_equal(["Vex: One.", "Vex: Two.", "Vex: One.", "Vex: Two.", "Vex: One."])


func test_a_moment_with_no_lines_says_nothing() -> void:
	var view: GameCharacterView = _speaking_view({"wrong": {}})
	var said: Array[String] = []
	view.spoke.connect(func(_speaker: String, line: String) -> void: said.append(line))
	view.speak("wrong")
	view.speak("never_heard_of_it")
	assert_array(said).is_empty()


func test_a_longer_line_stays_up_longer() -> void:
	var short_secs: float = MiniGameScreen.line_read_secs("No.")
	var long_secs: float = MiniGameScreen.line_read_secs("You'll have to do far better than that.")
	assert_bool(long_secs > short_secs).is_true()
	assert_bool(short_secs >= MiniGameScreen.LINE_READ_BASE_SECS).is_true()


# ── The editor's summary ─────────────────────────────────────────────────────


func test_the_editor_says_how_many_words_were_changed() -> void:
	assert_str(MiniGameEditor.words_summary(_game(PushYourLuckGame.KIND))).is_equal("the app's own")
	var one: Dictionary = _game(PushYourLuckGame.KIND, {"traps": "Curses"})
	assert_str(MiniGameEditor.words_summary(one)).is_equal("1 changed")
	var two: Dictionary = _game(PushYourLuckGame.KIND, {"traps": "Curses", "bank": "Flee"})
	assert_str(MiniGameEditor.words_summary(two)).is_equal("2 changed")
