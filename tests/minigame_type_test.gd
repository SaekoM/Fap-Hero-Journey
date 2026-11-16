extends GdUnitTestSuite

# Changing a mini-game's type in its editor: what the game keeps, what becomes the new type's own, and which types
# a game already in use may become.


func _safe() -> Dictionary:
	var definition: Dictionary = MiniGameLibrary.new_definition(SafeCrackerGame.KIND)
	definition["name"] = MiniGameEditor.KIND_NAMES[SafeCrackerGame.KIND]
	return definition


func test_a_game_keeps_what_is_not_about_one_particular_game() -> void:
	var definition: Dictionary = _safe()
	definition["name"] = "The Vault"
	definition["intro_text"] = "It hums."
	definition["accent_color"] = "ff8800"
	definition["attempts"] = 3
	definition["retry_cost"] = {"coins": 5}
	definition["style"] = {"preset": MiniGameStyle.PRESET_STONE}
	var changed: Dictionary = MiniGameEditor.as_type(definition, ShellGame.KIND)
	assert_str(changed["kind"]).is_equal(ShellGame.KIND)
	assert_str(changed["id"]).is_equal(definition["id"])
	assert_str(changed["name"]).is_equal("The Vault")
	assert_str(changed["intro_text"]).is_equal("It hums.")
	assert_str(changed["accent_color"]).is_equal("ff8800")
	assert_int(changed["attempts"]).is_equal(3)
	assert_int(changed["retry_cost"]["coins"]).is_equal(5)
	assert_str(changed["style"]["preset"]).is_equal(MiniGameStyle.PRESET_STONE)


func test_the_settings_become_the_new_types_own() -> void:
	var changed: Dictionary = MiniGameEditor.as_type(_safe(), ShellGame.KIND)
	assert_bool((changed["knobs"] as Dictionary).has("cards")).is_true()
	assert_bool((changed["knobs"] as Dictionary).has("dial_size")).is_false()
	assert_bool(changed.has("lock")).is_false()
	# And it starts on the look a newly made game of that type has.
	var gauge: Dictionary = MiniGameEditor.as_type(_safe(), HoldReleaseGame.KIND)
	assert_str(gauge["container"]).is_equal(GaugeArt.NEW_GAME_STYLE)


func test_a_game_still_named_after_its_type_takes_the_new_types_name() -> void:
	var changed: Dictionary = MiniGameEditor.as_type(_safe(), EchoGame.KIND)
	assert_str(changed["name"]).is_equal(MiniGameEditor.KIND_NAMES[EchoGame.KIND])


# A Slide Puzzle's two tiers are not a Safe-Cracker's three, so tiers nobody touched give way.
func test_untouched_tiers_give_way_and_the_creators_own_are_kept() -> void:
	var puzzle: Dictionary = MiniGameEditor.as_type(_safe(), SlidePuzzleGame.KIND)
	(
		assert_array(puzzle["tiers"].map(func(tier: Dictionary) -> String: return tier["id"]))
		. is_equal(["fail", "solved"])
	)
	var definition: Dictionary = _safe()
	definition["tiers"][1]["rewards"] = {"coins": 25}
	var kept: Dictionary = MiniGameEditor.as_type(definition, StopTheBarGame.KIND)
	assert_int(kept["tiers"][1]["rewards"]["coins"]).is_equal(25)
	# Tiers on a score mean nothing to a game of chance, which builds its own from its ladder.
	var ladder: Dictionary = MiniGameEditor.as_type(definition, DoubleOrNothingGame.KIND)
	assert_bool((ladder["tiers"][0] as Dictionary).has("min_score")).is_false()


func test_the_character_stays_and_takes_the_new_types_moments() -> void:
	var definition: Dictionary = _safe()
	definition["game_character"] = {"character": "warden", "placement": "left"}
	var changed: Dictionary = MiniGameEditor.as_type(definition, MemoryPairsGame.KIND)
	assert_str(changed["game_character"]["character"]).is_equal("warden")
	assert_str(changed["game_character"]["placement"]).is_equal("left")
	assert_array((changed["game_character"]["moments"] as Dictionary).keys()).is_equal(
		MiniGameLibrary.GAME_CHARACTER_MOMENTS[MemoryPairsGame.KIND]
	)


# Switching back is not a loss: the settings come back as they were left.
func test_going_back_to_a_type_restores_how_it_was_left() -> void:
	var as_safe: Dictionary = _safe()
	as_safe["knobs"]["numbers"] = 5
	as_safe["name"] = "The Vault"
	var as_shell: Dictionary = MiniGameEditor.as_type(as_safe, ShellGame.KIND)
	as_shell["name"] = "The Vault, renamed"
	var back: Dictionary = MiniGameEditor.as_type(as_shell, SafeCrackerGame.KIND, as_safe)
	assert_int(back["knobs"]["numbers"]).is_equal(5)
	assert_str(back["name"]).is_equal("The Vault, renamed")  # what was changed since is kept


func test_the_same_type_changes_nothing() -> void:
	var definition: Dictionary = _safe()
	definition["knobs"]["numbers"] = 4
	assert_dict(MiniGameEditor.as_type(definition, SafeCrackerGame.KIND)).is_equal(
		MiniGameLibrary.normalize_definition(definition)
	)


func test_an_unused_game_may_become_any_type() -> void:
	assert_array(MiniGameEditor.types_offered(SafeCrackerGame.KIND, 0, 0)).is_equal(
		MiniGameEditor.LIBRARY_KINDS
	)
	assert_str(MiniGameEditor.why_types_are_limited(0, 0)).is_empty()


# A node would be left playing a game with no screen of its own.
func test_a_game_a_node_plays_cannot_become_a_quick_time_event() -> void:
	var offered: Array[String] = MiniGameEditor.types_offered(SafeCrackerGame.KIND, 2, 0)
	assert_bool(QuickTimeEventGame.KIND in offered).is_false()
	assert_bool(SlidePuzzleGame.KIND in offered).is_true()
	assert_str(MiniGameEditor.why_types_are_limited(2, 0)).is_not_empty()


func test_a_game_an_encounter_plays_stays_a_quick_time_event() -> void:
	assert_array(MiniGameEditor.types_offered(QuickTimeEventGame.KIND, 0, 1)).is_equal(
		[QuickTimeEventGame.KIND]
	)
	assert_str(MiniGameEditor.why_types_are_limited(0, 1)).is_not_empty()


func test_every_type_has_a_name_and_is_offered_once() -> void:
	for kind: String in MiniGameLibrary.KINDS:
		assert_bool(MiniGameEditor.KIND_NAMES.has(kind)).is_true()
		assert_int(MiniGameEditor.LIBRARY_KINDS.count(kind)).is_equal(1)
