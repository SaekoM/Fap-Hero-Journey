extends GdUnitTestSuite

# RESTART ROUND puts back what a round began from (DEVICE_REMEDIATION_DESIGN.md section 4): the run's flags,
# counters, pool clips and mini-game attempts (GameState), the owned items and running effects with their
# time left (InventoryService), and the bonus score (ScoreService).


func before_test() -> void:
	InventoryService.Reset()
	InventoryService.LoadJourneyItems([])


func after_test() -> void:
	InventoryService.Reset()
	InventoryService.LoadJourneyItems([])
	ScoreService.Reset()


func _journey() -> Dictionary:
	return {
		"start": "a",
		"nodes": {"a": {"type": "round", "data": {"name": "A"}, "out": []}},
		"counters": [],
	}


func _owned_ids() -> Array:
	var ids: Array = []
	for owned: Dictionary in InventoryService.GetItems():
		ids.append(owned["id"])
	return ids


func test_the_run_state_a_round_changes_is_put_back() -> void:
	GameState.StartJourney(_journey())
	GameState.SetFlag("met_her")
	GameState.SetCounterValue("ammo", 3)
	GameState.MarkPoolClipPlayed("C:/v/first.mp4")
	GameState.BeginMiniGameAttempt("a/qte_1")
	var start: Dictionary = GameState.CaptureRoundStart()
	# What the round did before it was restarted.
	GameState.SetFlag("saw_the_ending")
	GameState.SetCounterValue("ammo", 9)
	GameState.SetCounterValue("boss_damage", 40)
	GameState.MarkPoolClipPlayed("C:/v/second.mp4")
	GameState.BeginMiniGameAttempt("a/qte_1")
	GameState.RestoreRoundStart(start)
	assert_bool(GameState.HasFlag("met_her")).is_true()
	assert_bool(GameState.HasFlag("saw_the_ending")).is_false()
	assert_int(GameState.CounterValue("ammo")).is_equal(3)
	assert_int(GameState.CounterValue("boss_damage")).is_equal(0)
	assert_array(GameState.PlayedPoolClips().keys()).contains_exactly(["C:/v/first.mp4"])
	# The same quick-time event gets the same attempt number, so the same seed, again.
	assert_int(GameState.MiniGameAttempts("a/qte_1")).is_equal(1)


func test_items_used_in_the_round_are_owned_again_and_its_effects_go() -> void:
	InventoryService.AddItem("long_game")
	InventoryService.AddItem("mirror")
	InventoryService.ActivateItem(0)  # long_game, used before the round: its effect runs into it
	var before: Array = InventoryService.GetActiveEffects()
	assert_int(before.size()).is_equal(1)
	var start: Dictionary = InventoryService.CaptureRoundStart()
	InventoryService.ActivateItem(0)  # mirror, used in the round
	assert_array(_owned_ids()).is_empty()
	InventoryService.RestoreRoundStart(start)
	assert_array(_owned_ids()).contains_exactly(["mirror"])
	var after: Array = InventoryService.GetActiveEffects()
	assert_int(after.size()).is_equal(1)
	assert_str(str((after[0] as Dictionary)["id"])).is_equal("long_game")
	# Its time left is what it had as the round began.
	assert_float(InventoryService.GetRemainingSeconds(after[0])).is_equal_approx(
		InventoryService.GetRemainingSeconds(before[0]), 0.01
	)


func test_what_is_put_back_is_a_copy_of_the_start() -> void:
	InventoryService.AddItem("mirror")
	var start: Dictionary = InventoryService.CaptureRoundStart()
	InventoryService.RestoreRoundStart(start)
	InventoryService.ActivateItem(0)
	# Restarted twice, the round begins from the same start both times.
	InventoryService.RestoreRoundStart(start)
	assert_array(_owned_ids()).contains_exactly(["mirror"])


func test_bonus_score_earned_in_the_round_is_taken_back() -> void:
	ScoreService.Reset()
	ScoreService.AddBonusScore(50)
	var start: int = ScoreService.BonusScore
	ScoreService.AddBonusScore(200)
	ScoreService.RestoreBonusScore(start)
	assert_int(ScoreService.BonusScore).is_equal(50)
	assert_int(ScoreService.TotalScore).is_equal(50)
	ScoreService.RestoreBonusScore(-5)
	assert_int(ScoreService.BonusScore).is_equal(0)


# A Wildcard used in the round is owned again, and draws what it drew before: a restart is no second roll.
func test_a_wildcard_used_again_after_a_restart_draws_the_same() -> void:
	InventoryService.AddItem("wildcard")
	var start: Dictionary = InventoryService.CaptureRoundStart()
	InventoryService.ActivateItem(0)
	# Some draws run no timed effect (a score bonus): what is compared is whatever the draw left running.
	var first: Array = _active_names()
	for _restart: int in 5:
		InventoryService.RestoreRoundStart(start)
		assert_array(_owned_ids()).contains_exactly(["wildcard"])
		InventoryService.ActivateItem(0)
		assert_array(_active_names()).is_equal(first)


func _active_names() -> Array:
	var names: Array = []
	for effect: Dictionary in InventoryService.GetActiveEffects():
		names.append(str(effect.get("name", "")))
	return names


# A run that restarted rounds carries the mark with its count on the scoreboard and the end screen; one that
# restarted none, or a record from before restarts were counted, carries nothing.
func test_only_a_run_with_restarts_is_marked() -> void:
	assert_str(ScoreboardService.restarted_mark(0)).is_empty()
	assert_str(ScoreboardService.restarted_mark(-1)).is_empty()
	assert_str(ScoreboardService.restarted_mark(int({}.get("restarts", 0)))).is_empty()
	assert_str(ScoreboardService.restarted_mark(1)).is_equal("↺ RESTARTED ×1")
	assert_str(ScoreboardService.restarted_mark(3)).is_equal("↺ RESTARTED ×3")


# So does a run with rounds that played on while the stroker was dropped.
func test_only_a_run_with_strokerless_rounds_is_marked() -> void:
	assert_str(ScoreboardService.strokerless_mark(0)).is_empty()
	assert_str(ScoreboardService.strokerless_mark(int({}.get("strokerless_rounds", 0)))).is_empty()
	assert_str(ScoreboardService.strokerless_mark(2)).is_equal("⊘ NO STROKER ×2")


# The record lists the rounds that were restarted, numbered as the end screen numbers them; other entries in
# the log (mini-games, forks) do not count as rounds, and a round the run was quit in is the next one.
func test_the_record_lists_the_restarted_rounds() -> void:
	var play_log: Array = [
		{"type": "round", "name": "Warm up", "restarts": 0},
		{"type": "minigame", "name": "Safe"},
		{"type": "round", "name": "Boss", "restarts": 2},
		{"type": "round", "name": "From an older save"},
	]
	assert_array(ScoreboardService.restarted_rounds(play_log, 0, "")).is_equal(
		[{"round": 2, "name": "Boss", "restarts": 2}]
	)
	(
		assert_array(ScoreboardService.restarted_rounds(play_log, 1, "Finale"))
		. is_equal(
			[
				{"round": 2, "name": "Boss", "restarts": 2},
				{"round": 4, "name": "Finale", "restarts": 1},
			]
		)
	)
	assert_array(ScoreboardService.restarted_rounds([], 0, "")).is_empty()


func test_a_restarted_rounds_line_shows_the_count_past_one() -> void:
	assert_str(ScoreboardService.restarted_round_mark(0)).is_empty()
	assert_str(ScoreboardService.restarted_round_mark(1)).is_equal("↺ RESTARTED")
	assert_str(ScoreboardService.restarted_round_mark(3)).is_equal("↺ RESTARTED ×3")


# The log keeps how often each round was restarted, through a save as well.
func test_the_play_log_keeps_a_rounds_restarts() -> void:
	GameState.StartJourney(_journey())
	GameState.LogRound({}, "A", 1000, false, 2)
	var saved: Array = GameState.CapturePlayLog()
	GameState.RestorePlayLog(saved)
	assert_int(int((GameState.GetPlayLog()[0] as Dictionary).get("restarts", 0))).is_equal(2)
