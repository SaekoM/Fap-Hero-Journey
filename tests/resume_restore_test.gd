extends GdUnitTestSuite

# What a checkpoint RESUME puts back besides the score (score_service_test covers that): the owned
# items, a clean slate of item effects, and the log the end screen lists the run from.

const CUSTOM_ITEM_ID: String = "itm_0000aaaa0000bbbb"


func before_test() -> void:
	InventoryService.Reset()
	InventoryService.LoadJourneyItems([])


func after_test() -> void:
	InventoryService.Reset()
	InventoryService.LoadJourneyItems([])
	GameState.RestorePlayLog([])


func _custom_item() -> Dictionary:
	return {
		"id": CUSTOM_ITEM_ID,
		"name": "House Key",
		"category": "modifier",
		"duration_ms": 30000,
		"effects": [{"kind": "reverse"}],
	}


func _owned_ids() -> Array:
	var ids: Array = []
	for owned: Dictionary in InventoryService.GetItems():
		ids.append(owned["id"])
	return ids


# ── Items ────────────────────────────────────────────────────────────────────


func test_a_resumed_run_keeps_built_in_and_custom_items() -> void:
	InventoryService.LoadJourneyItems([_custom_item()])
	InventoryService.LoadFromSave([{"id": "long_game"}, {"id": CUSTOM_ITEM_ID}])
	assert_array(_owned_ids()).contains_exactly(["long_game", CUSTOM_ITEM_ID])


func test_an_item_that_no_longer_exists_is_dropped() -> void:
	InventoryService.LoadFromSave([{"id": "long_game"}, {"id": CUSTOM_ITEM_ID}, "junk", {}])
	assert_array(_owned_ids()).contains_exactly(["long_game"])


func test_a_resumed_run_starts_with_no_item_effects_running() -> void:
	InventoryService.AddItem("long_game")
	InventoryService.ActivateItem(0)
	assert_int(InventoryService.GetActiveEffects().size()).is_equal(1)
	InventoryService.LoadFromSave([{"id": "mirror"}])
	assert_array(InventoryService.GetActiveEffects()).is_empty()
	assert_array(_owned_ids()).contains_exactly(["mirror"])


# ── The play log ─────────────────────────────────────────────────────────────


func test_the_play_log_survives_a_save_and_a_resume() -> void:
	GameState.RestorePlayLog([])
	GameState.LogRound({"name": "Warm Up", "video": "content/a.mp4"}, "Warm Up", 60000, false, 0)
	GameState.LogMiniGame("The Vault", "Perfect")
	GameState.LogRound({"name": "Sprint"}, "Sprint", 30000, true, 0)

	# The save file is JSON, which hands every number back as a float.
	var saved: Array = JSON.parse_string(JSON.stringify(GameState.CapturePlayLog()))
	# The round's whole definition is not written to the save.
	assert_bool((saved[0] as Dictionary).has("data")).is_false()

	GameState.RestorePlayLog([])
	assert_array(GameState.GetPlayLog()).is_empty()
	GameState.RestorePlayLog(saved)

	var log: Array = GameState.GetPlayLog()
	assert_int(log.size()).is_equal(3)
	assert_str(str(log[0]["type"])).is_equal("round")
	assert_str(str(log[0]["name"])).is_equal("Warm Up")
	assert_int(int(log[0]["length_ms"])).is_equal(60000)
	assert_bool(bool(log[0]["skipped"])).is_false()
	assert_str(str(log[1]["type"])).is_equal("minigame")
	assert_str(str(log[1]["tier"])).is_equal("Perfect")
	assert_bool(bool(log[2]["skipped"])).is_true()


func test_entries_that_are_not_log_entries_are_left_out() -> void:
	GameState.RestorePlayLog(["junk", {}, {"type": ""}, {"type": "round", "name": "Kept"}])
	assert_int(GameState.GetPlayLog().size()).is_equal(1)
