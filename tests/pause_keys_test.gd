extends GdUnitTestSuite

# PauseKeys — the key list on the in-run pause card. Round facts go in as a plain dictionary; the test
# checks that a key is listed exactly when it does something in that round.


func _keys(rows: Array[Dictionary]) -> Array:
	var keys: Array = []
	for row: Dictionary in rows:
		keys.append(str(row["key"]))
	return keys


func _action_of(rows: Array[Dictionary], key: String) -> String:
	for row: Dictionary in rows:
		if str(row["key"]) == key:
			return str(row["action"])
	return ""


# With nothing extra offered, only the keys every round has are listed.
func test_a_bare_round_lists_only_the_keys_every_round_has() -> void:
	assert_array(_keys(PauseKeys.rows({}))).is_equal(["SPACE", "S", "HOLD ESC"])


func test_every_key_is_listed_when_the_round_offers_everything() -> void:
	var everything: Dictionary = {
		"map_enabled": true,
		"items_allowed": true,
		"finish_offered": true,
		"finish_label": "I came",
		"serial_connected": true,
		"intiface_connected": true,
		"delay_step_ms": 10,
	}
	var rows: Array[Dictionary] = PauseKeys.rows(everything)
	assert_array(_keys(rows)).is_equal(
		["SPACE", "S", "TAB", "M", "HOLD F", "HOLD ESC", "[  ]", ";  '"]
	)


func test_a_sealed_boss_room_does_not_list_the_inventory() -> void:
	assert_array(_keys(PauseKeys.rows({"items_allowed": false}))).not_contains(["TAB"])


func test_the_finish_key_uses_the_journeys_own_label() -> void:
	var rows: Array[Dictionary] = PauseKeys.rows(
		{"finish_offered": true, "finish_label": "  Done for now "}
	)
	assert_str(_action_of(rows, "HOLD F")).is_equal("DONE FOR NOW")


# A blank label would print an empty row, so the key is left off rather than shown with no action.
func test_a_finish_with_no_label_is_not_listed() -> void:
	assert_array(_keys(PauseKeys.rows({"finish_offered": true, "finish_label": " "}))).not_contains(
		["HOLD F"]
	)


func test_the_delay_keys_follow_their_own_device_and_name_the_step() -> void:
	var serial_only: Array[Dictionary] = PauseKeys.rows(
		{"serial_connected": true, "delay_step_ms": 10}
	)
	assert_array(_keys(serial_only)).contains(["[  ]"])
	assert_array(_keys(serial_only)).not_contains([";  '"])
	assert_str(_action_of(serial_only, "[  ]")).is_equal("SERIAL DELAY −/+ 10 MS")
