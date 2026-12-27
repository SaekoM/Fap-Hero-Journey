extends GdUnitTestSuite

# What a round's card on the canvas says about its kind (GraphView.round_card_face). The builder names a
# pool and an authored boss fight; the player's map must keep both looking like they always did, so it
# never gives away that the next round is a roll, or what it can roll.

const BUILDER: bool = false
const PLAYER_MAP: bool = true


func _pool(entry_types: Array) -> Dictionary:
	var entries: Array = []
	for round_type: String in entry_types:
		entries.append({"name": "clip", "weight": 1, "round_type": round_type})
	return {"type": "round", "round_type": "pool", "pool_entries": entries}


# A timeline the encounter model does not count as empty: one with a named boss.
func _fight() -> Dictionary:
	var timeline: Dictionary = RoundTimeline.empty()
	timeline["boss_name"] = "The Warden"
	return timeline


func test_a_plain_round_says_round_with_its_usual_glyph() -> void:
	var face: Dictionary = GraphView.round_card_face({"type": "round"}, BUILDER)
	assert_str(str(face["label"])).is_equal("ROUND")
	assert_str(str(face["icon"])).is_equal("")


func test_a_pool_names_itself_and_counts_its_encounters_in_the_builder() -> void:
	var face: Dictionary = GraphView.round_card_face(_pool(["normal", "effect", "normal"]), BUILDER)
	assert_str(str(face["label"])).is_equal("ENCOUNTER POOL · 3")
	assert_str(str(face["icon"])).is_equal("🎲")


func test_a_pool_that_can_roll_a_boss_says_so_in_the_builder() -> void:
	var face: Dictionary = GraphView.round_card_face(_pool(["normal", "boss"]), BUILDER)
	assert_str(str(face["label"])).is_equal("ENCOUNTER POOL · 2 · ⚔")


func test_an_empty_pool_still_reads() -> void:
	var face: Dictionary = GraphView.round_card_face(_pool([]), BUILDER)
	assert_str(str(face["label"])).is_equal("ENCOUNTER POOL · 0")


func test_the_player_map_never_shows_a_pool() -> void:
	var face: Dictionary = GraphView.round_card_face(_pool(["normal", "boss"]), PLAYER_MAP)
	assert_str(str(face["label"])).is_equal("ROUND")
	assert_str(str(face["icon"])).is_equal("")


func test_a_boss_with_an_authored_fight_says_boss_fight_in_the_builder() -> void:
	var boss: Dictionary = {"type": "round", "round_type": "boss", "timeline": _fight()}
	var face: Dictionary = GraphView.round_card_face(boss, BUILDER)
	assert_str(str(face["label"])).is_equal("BOSS FIGHT")
	assert_str(str(face["icon"])).is_equal("⚔")


func test_a_boss_without_a_fight_stays_a_boss_round() -> void:
	var no_timeline: Dictionary = {"type": "round", "round_type": "boss"}
	var empty_timeline: Dictionary = {
		"type": "round", "round_type": "boss", "timeline": RoundTimeline.empty()
	}
	assert_str(str(GraphView.round_card_face(no_timeline, BUILDER)["label"])).is_equal("BOSS ROUND")
	assert_str(str(GraphView.round_card_face(empty_timeline, BUILDER)["label"])).is_equal(
		"BOSS ROUND"
	)


func test_the_player_map_shows_a_boss_fight_as_it_always_did() -> void:
	var boss: Dictionary = {"type": "round", "round_type": "boss", "timeline": _fight()}
	assert_str(str(GraphView.round_card_face(boss, PLAYER_MAP)["label"])).is_equal("BOSS ROUND")


func test_effect_rounds_keep_their_label_and_their_own_glyph() -> void:
	for round_type: String in ["effect", "cursed", "blessed"]:
		var face: Dictionary = GraphView.round_card_face(
			{"type": "round", "round_type": round_type}, BUILDER
		)
		assert_str(str(face["label"])).is_equal("✦ EFFECT ROUND")
		assert_str(str(face["icon"])).is_equal("")
