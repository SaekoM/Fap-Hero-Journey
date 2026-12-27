extends GdUnitTestSuite

# ForkResolver — the pure fork path-picking logic extracted from GameLoop /
# ForkScreen. All deterministic: the random draw (r), score/coins value, and item
# ownership are passed in, so no RNG or autoload is involved here.


# Builds an is_owned Callable backed by a fixed owned-items list.
func _owns(items: Array) -> Callable:
	return func(id: String) -> bool: return id in items


# ── weighted_pick ────────────────────────────────────────────────────────────


# r lands in the cumulative bracket of its index. weights [1,2,1] → [1,3,4):
# r 0 → idx0, r 1-2 → idx1, r 3 → idx2.
func test_weighted_pick_brackets() -> void:
	assert_int(ForkResolver.weighted_pick([1, 2, 1], 0)).is_equal(0)
	assert_int(ForkResolver.weighted_pick([1, 2, 1], 1)).is_equal(1)
	assert_int(ForkResolver.weighted_pick([1, 2, 1], 2)).is_equal(1)
	assert_int(ForkResolver.weighted_pick([1, 2, 1], 3)).is_equal(2)


func test_weighted_pick_single_and_empty() -> void:
	assert_int(ForkResolver.weighted_pick([5], 0)).is_equal(0)
	assert_int(ForkResolver.weighted_pick([5], 4)).is_equal(0)
	assert_int(ForkResolver.weighted_pick([], 0)).is_equal(0)


# Zero-weight paths are never picked — r falls through them to the next bracket.
func test_weighted_pick_skips_zero_weights() -> void:
	assert_int(ForkResolver.weighted_pick([0, 0, 3], 0)).is_equal(2)
	assert_int(ForkResolver.weighted_pick([0, 0, 3], 2)).is_equal(2)


# ── conditional_path: a random one of the met paths ──────────────────────────
# Every metric picks among ALL the paths whose condition is met, with equal odds (owner, 2026-10-17);
# `r` is the caller's draw, r mod the met count indexing the met paths in order.


# Builds a counter_of Callable backed by a fixed {name: value} map (missing counter = 0).
func _counters(values: Dictionary) -> Callable:
	return func(counter_name: String) -> int: return int(values.get(counter_name, 0))


func _pick(paths: Array, metric: String, value: int, r: int, owned: Array = []) -> int:
	return ForkResolver.conditional_path(paths, metric, 0, value, _owns(owned), Callable(), r)


# Several thresholds met: any of them can come up — no longer always the highest.
func test_any_met_threshold_can_be_picked() -> void:
	var paths := [{"threshold": 0}, {"threshold": 100}, {"threshold": 200}]
	assert_int(_pick(paths, "score", 250, 0)).is_equal(0)
	assert_int(_pick(paths, "score", 250, 1)).is_equal(1)
	assert_int(_pick(paths, "score", 250, 2)).is_equal(2)
	# Only the ≥0 and ≥100 paths are met at 150, so the draw cycles between those two.
	assert_int(_pick(paths, "score", 150, 2)).is_equal(0)
	assert_int(_pick(paths, "score", 150, 3)).is_equal(1)


func test_coins_use_the_same_rule() -> void:
	var paths := [{"threshold": 50}, {"threshold": 0}]
	assert_int(_pick(paths, "coins", 25, 0)).is_equal(1)  # only ≥0 is met
	assert_int(_pick(paths, "coins", 75, 0)).is_equal(0)


# Several unlocked flags: a random one, not the first — the bug that made one path win every time.
func test_any_unlocked_flag_can_be_picked() -> void:
	var paths := [
		{"required_flag": "met_a"}, {"required_flag": "met_b"}, {"required_flag": "met_c"}
	]
	var owned: Array = ["met_a", "met_c"]
	assert_int(_pick(paths, "flag", 0, 0, owned)).is_equal(0)
	assert_int(_pick(paths, "flag", 0, 1, owned)).is_equal(2)


func test_any_owned_item_path_can_be_picked() -> void:
	var paths := [{"required_item": ""}, {"required_item": "key"}, {"required_item": "gem"}]
	assert_int(_pick(paths, "item", 0, 0, ["key", "gem"])).is_equal(1)
	assert_int(_pick(paths, "item", 0, 1, ["key", "gem"])).is_equal(2)
	# A path naming no item is never met — it only comes up as the default.
	assert_int(_pick(paths, "item", 0, 5, ["gem"])).is_equal(2)


# Each choice gates on ITS OWN counter.
func test_counter_paths_gate_on_their_own_counter() -> void:
	var paths := [
		{"cond_counter": "prod", "threshold": 2},
		{"cond_counter": "test", "threshold": 3},
	]
	var both: Callable = _counters({"prod": 5, "test": 4})
	assert_int(ForkResolver.conditional_path(paths, "counter", 0, 0, _owns([]), both, 0)).is_equal(
		0
	)
	assert_int(ForkResolver.conditional_path(paths, "counter", 0, 0, _owns([]), both, 1)).is_equal(
		1
	)
	var only_prod: Callable = _counters({"prod": 2, "test": 0})
	(
		assert_int(ForkResolver.conditional_path(paths, "counter", 0, 0, _owns([]), only_prod, 1))
		. is_equal(0)
	)


# Nothing met → the default path, clamped into range.
func test_nothing_met_uses_the_default() -> void:
	var paths := [{"threshold": 100}, {"threshold": 200}]
	assert_int(ForkResolver.conditional_path(paths, "score", 1, 50, _owns([]))).is_equal(1)
	assert_int(ForkResolver.conditional_path(paths, "score", 99, 50, _owns([]))).is_equal(1)
	var counters: Callable = _counters({"prod": 1})
	var gated := [
		{"cond_counter": "prod", "threshold": 2}, {"cond_counter": "prod", "threshold": 3}
	]
	(
		assert_int(ForkResolver.conditional_path(gated, "counter", 1, 0, _owns([]), counters, 7))
		. is_equal(1)
	)


# A negative draw still lands on a met path.
func test_a_negative_draw_is_tolerated() -> void:
	var paths := [{"threshold": 0}, {"threshold": 0}]
	assert_int(_pick(paths, "score", 10, -1)).is_equal(1)


func test_conditional_empty_paths() -> void:
	assert_int(ForkResolver.conditional_path([], "score", 0, 100, _owns([]))).is_equal(0)


# ── conditional_path with PICK_HIGHEST: the best met path, for tiers ──────────


func _highest(
	paths: Array, metric: String, value: int, owned: Array = [], counter_of: Callable = Callable()
) -> int:
	return ForkResolver.conditional_path(
		paths, metric, 0, value, _owns(owned), counter_of, 7, ForkResolver.PICK_HIGHEST
	)


# Overlapping thresholds: the highest one met wins, whatever the draw and wherever it sits in the list.
func test_highest_takes_the_highest_threshold_met() -> void:
	var paths := [{"threshold": 100}, {"threshold": 0}, {"threshold": 200}]
	assert_int(_highest(paths, "score", 250)).is_equal(2)
	assert_int(_highest(paths, "score", 150)).is_equal(0)
	assert_int(_highest(paths, "coins", 50)).is_equal(1)


# Equal thresholds: the path nearer the top of the list.
func test_highest_breaks_a_threshold_tie_by_list_order() -> void:
	var paths := [{"threshold": 0}, {"threshold": 50}, {"threshold": 50}]
	assert_int(_highest(paths, "score", 60)).is_equal(1)


# Each counter path compares its own threshold.
func test_highest_ranks_counter_paths_by_threshold() -> void:
	var paths := [
		{"cond_counter": "prod", "threshold": 2},
		{"cond_counter": "test", "threshold": 3},
	]
	assert_int(_highest(paths, "counter", 0, [], _counters({"prod": 5, "test": 4}))).is_equal(1)
	assert_int(_highest(paths, "counter", 0, [], _counters({"prod": 5, "test": 0}))).is_equal(0)


# Flags and items have no threshold: the met path highest in the list wins.
func test_highest_on_flags_and_items_takes_the_top_met_path() -> void:
	var flags := [
		{"required_flag": "perfect"}, {"required_flag": "pass"}, {"required_flag": "tried"}
	]
	assert_int(_highest(flags, "flag", 0, ["pass", "tried"])).is_equal(1)
	assert_int(_highest(flags, "flag", 0, ["perfect", "pass", "tried"])).is_equal(0)
	var items := [{"required_item": "gem"}, {"required_item": "key"}]
	assert_int(_highest(items, "item", 0, ["key", "gem"])).is_equal(0)


# Nothing met still falls back to the default.
func test_highest_with_nothing_met_uses_the_default() -> void:
	var paths := [{"threshold": 100}, {"threshold": 200}]
	(
		assert_int(
			ForkResolver.conditional_path(
				paths, "score", 1, 50, _owns([]), Callable(), 0, ForkResolver.PICK_HIGHEST
			)
		)
		. is_equal(1)
	)


# ── path_affordable (Sacrifice gating) ──────────────────────────────────────


func test_affordable_free_path() -> void:
	assert_bool(ForkResolver.path_affordable(0, "", 0, _owns([]))).is_true()


func test_affordable_coin_cost() -> void:
	assert_bool(ForkResolver.path_affordable(50, "", 100, _owns([]))).is_true()
	assert_bool(ForkResolver.path_affordable(50, "", 50, _owns([]))).is_true()  # exact
	assert_bool(ForkResolver.path_affordable(50, "", 30, _owns([]))).is_false()  # short


func test_affordable_required_item() -> void:
	assert_bool(ForkResolver.path_affordable(0, "key", 0, _owns(["key"]))).is_true()
	assert_bool(ForkResolver.path_affordable(0, "key", 0, _owns([]))).is_false()


# Both gates must pass.
func test_affordable_coins_and_item() -> void:
	assert_bool(ForkResolver.path_affordable(50, "key", 100, _owns(["key"]))).is_true()
	assert_bool(ForkResolver.path_affordable(50, "key", 100, _owns([]))).is_false()  # has coins, no item
	assert_bool(ForkResolver.path_affordable(50, "key", 30, _owns(["key"]))).is_false()  # has item, no coins


# ── timeout_pick (auto-advance) ─────────────────────────────────────────────
# `selectable` is a per-path affordability mask; `r` is the caller's random draw. All deterministic.


# Conditional forks ignore timeout_path and take their default fallback (clamped into range).
func test_timeout_conditional_uses_default() -> void:
	assert_int(ForkResolver.timeout_pick("conditional", [true, true, true], -1, 1, 0)).is_equal(1)
	assert_int(ForkResolver.timeout_pick("conditional", [true, true, true], 2, 0, 5)).is_equal(0)
	assert_int(ForkResolver.timeout_pick("conditional", [true, true], -1, 99, 0)).is_equal(1)  # clamped


# An author-set timeout path is taken verbatim when it's selectable, regardless of r.
func test_timeout_uses_author_path_when_selectable() -> void:
	assert_int(ForkResolver.timeout_pick("choice", [true, true, true], 2, 0, 0)).is_equal(2)
	assert_int(ForkResolver.timeout_pick("sacrifice", [true, false, true], 2, 0, 0)).is_equal(2)


# No author path (-1) → a random SELECTABLE path, indexed by r % pool.size().
func test_timeout_random_over_selectable_pool() -> void:
	# choice: every path selectable → pool [0,1,2].
	assert_int(ForkResolver.timeout_pick("choice", [true, true, true], -1, 0, 0)).is_equal(0)
	assert_int(ForkResolver.timeout_pick("choice", [true, true, true], -1, 0, 1)).is_equal(1)
	assert_int(ForkResolver.timeout_pick("choice", [true, true, true], -1, 0, 3)).is_equal(0)  # wraps
	# sacrifice: only paths 0 and 2 affordable → pool [0,2].
	assert_int(ForkResolver.timeout_pick("sacrifice", [true, false, true], -1, 0, 0)).is_equal(0)
	assert_int(ForkResolver.timeout_pick("sacrifice", [true, false, true], -1, 0, 1)).is_equal(2)


# An author path that isn't selectable (e.g. now unaffordable) is skipped for the random pool.
func test_timeout_unselectable_author_path_falls_to_pool() -> void:
	assert_int(ForkResolver.timeout_pick("sacrifice", [true, false, true], 1, 0, 1)).is_equal(2)


# A sacrifice fork with nothing affordable, or an empty fork, can't be auto-resolved → -1.
func test_timeout_no_selectable_returns_negative() -> void:
	assert_int(ForkResolver.timeout_pick("sacrifice", [false, false], -1, 0, 0)).is_equal(-1)
	assert_int(ForkResolver.timeout_pick("choice", [], -1, 0, 0)).is_equal(-1)


# A negative random draw still lands on a valid pool index (defensive modulo).
func test_timeout_tolerates_negative_r() -> void:
	assert_int(ForkResolver.timeout_pick("choice", [true, true, true], -1, 0, -1)).is_equal(2)


# ── Silent forks ──────────────────────────────────────────────
# A fork that routes on arrival and shows nothing. Only the resolutions that can decide without the
# player are eligible — the flag is ignored on the rest rather than trusted, so a stray one can never
# turn an authored set of choices into a fixed route.


func test_only_forks_that_need_no_player_can_be_silent() -> void:
	assert_bool(JourneyData.fork_can_be_silent({"resolution": "random"})).is_true()
	assert_bool(JourneyData.fork_can_be_silent({"resolution": "sacrifice"})).is_true()
	assert_bool(JourneyData.fork_can_be_silent({"resolution": "conditional"})).is_true()
	assert_bool(JourneyData.fork_can_be_silent({"resolution": "choice"})).is_false()


# A conditional fork the PLAYER resolves is an interactive screen like any other — it is the decider,
# not the resolution, that decides whether anyone has to be asked.
func test_a_player_decided_conditional_cannot_be_silent() -> void:
	(
		assert_bool(
			JourneyData.fork_can_be_silent({"resolution": "conditional", "cond_decider": "player"})
		)
		. is_false()
	)
	(
		assert_bool(
			JourneyData.fork_can_be_silent({"resolution": "conditional", "cond_decider": "game"})
		)
		. is_true()
	)


# ── Arranging a fork on its background ──────────────────────────
# Offered in the builder for exactly the forks ForkScreen applies an arrangement to. The builder once
# offered it for choice and sacrifice only, so a player-decided conditional — which the game DOES
# arrange — could keep an old arrangement but never be given a new one.


func test_the_forks_a_player_resolves_can_be_arranged() -> void:
	assert_bool(JourneyData.fork_player_resolves({"resolution": "choice"})).is_true()
	assert_bool(JourneyData.fork_player_resolves({"resolution": "sacrifice"})).is_true()
	(
		assert_bool(
			JourneyData.fork_player_resolves(
				{"resolution": "conditional", "cond_decider": "player"}
			)
		)
		. is_true()
	)


func test_a_fork_that_resolves_itself_has_nothing_to_arrange() -> void:
	assert_bool(JourneyData.fork_player_resolves({"resolution": "random"})).is_false()
	(
		assert_bool(
			JourneyData.fork_player_resolves({"resolution": "conditional", "cond_decider": "game"})
		)
		. is_false()
	)
	# The game decides a conditional unless the author says otherwise.
	assert_bool(JourneyData.fork_player_resolves({"resolution": "conditional"})).is_false()


func test_fork_is_silent_needs_both_the_flag_and_the_eligibility() -> void:
	assert_bool(JourneyData.fork_is_silent({"resolution": "random"})).is_false()  # not ticked
	assert_bool(JourneyData.fork_is_silent({"resolution": "random", "silent": true})).is_true()
	# Ticked but ineligible: ignored, so an authored choice screen still opens.
	assert_bool(JourneyData.fork_is_silent({"resolution": "choice", "silent": true})).is_false()


# The flag is written only where it can take effect. Switching a silent fork to Player Choice drops
# it at save rather than leaving it lurking to take hold again if the resolution is switched back.
func test_a_silent_flag_is_dropped_when_the_fork_stops_being_eligible() -> void:
	var kept: Dictionary = JourneyData.coerce_node_save_data(
		"fork", {"resolution": "random", "silent": true}
	)
	assert_bool(bool(kept["silent"])).is_true()

	var dropped: Dictionary = JourneyData.coerce_node_save_data(
		"fork", {"resolution": "choice", "silent": true}
	)
	assert_bool(dropped.has("silent")).is_false()


# An ordinary fork carries no silent key at all, so the schema stays lean — the same rule set_flags
# and the pool fields follow.
func test_an_ordinary_fork_carries_no_silent_key() -> void:
	(
		assert_bool(
			JourneyData.coerce_node_save_data("fork", {"resolution": "random"}).has("silent")
		)
		. is_false()
	)


# parse_journey rebuilds each fork field by field, so anything not named there is silently lost on
# the way into the builder — which is how a saved flag comes back as unticked and gets written away.
func test_parse_journey_forwards_the_silent_flag() -> void:
	var parsed: Dictionary = JourneyData.parse_journey(
		{"forks": [{"resolution": "random", "silent": true, "paths": []}]}
	)
	# Forks come back interleaved into the node sequence, not as a list of their own.
	var items: Array = parsed.get("items", [])
	assert_int(items.size()).is_equal(1)
	var fork: Dictionary = items[0]
	assert_str(str(fork["type"])).is_equal("fork")
	assert_bool(bool(fork["silent"])).is_true()


# ── A Random fork the player picks at after enough visits ────────────────────


func test_choice_after_visits_is_read_only_from_a_random_fork_with_a_screen() -> void:
	assert_int(ForkResolver.choice_after_visits({"resolution": "random"})).is_equal(0)
	(
		assert_int(
			ForkResolver.choice_after_visits({"resolution": "random", "choice_after_visits": 2})
		)
		. is_equal(2)
	)
	# A JSON number comes back as a float.
	(
		assert_int(
			ForkResolver.choice_after_visits({"resolution": "random", "choice_after_visits": 3.0})
		)
		. is_equal(3)
	)
	# Another resolution, or a silent fork with no screen to pick on, never hands the choice over.
	(
		assert_int(
			ForkResolver.choice_after_visits({"resolution": "choice", "choice_after_visits": 2})
		)
		. is_equal(0)
	)
	(
		assert_int(
			ForkResolver.choice_after_visits(
				{"resolution": "random", "silent": true, "choice_after_visits": 2}
			)
		)
		. is_equal(0)
	)
	(
		assert_int(
			ForkResolver.choice_after_visits({"resolution": "random", "choice_after_visits": -4})
		)
		. is_equal(0)
	)


func test_the_player_picks_once_enough_earlier_runs_reached_the_fork() -> void:
	var fork: Dictionary = {"resolution": "random", "choice_after_visits": 2}
	assert_bool(ForkResolver.player_may_choose(fork, 0)).is_false()
	assert_bool(ForkResolver.player_may_choose(fork, 1)).is_false()
	assert_bool(ForkResolver.player_may_choose(fork, 2)).is_true()
	assert_bool(ForkResolver.player_may_choose(fork, 9)).is_true()


func test_a_fork_without_the_setting_always_rolls() -> void:
	assert_bool(ForkResolver.player_may_choose({"resolution": "random"}, 50)).is_false()
	(
		assert_bool(
			ForkResolver.player_may_choose({"resolution": "choice", "choice_after_visits": 1}, 50)
		)
		. is_false()
	)


# Written only where it takes effect, as the silent flag is.
func test_choice_after_visits_is_saved_only_on_a_random_fork_with_a_screen() -> void:
	var kept: Dictionary = JourneyData.coerce_node_save_data(
		"fork", {"resolution": "random", "choice_after_visits": 2}
	)
	assert_int(int(kept["choice_after_visits"])).is_equal(2)

	var not_set: Dictionary = JourneyData.coerce_node_save_data("fork", {"resolution": "random"})
	assert_bool(not_set.has("choice_after_visits")).is_false()

	var not_random: Dictionary = JourneyData.coerce_node_save_data(
		"fork", {"resolution": "choice", "choice_after_visits": 2}
	)
	assert_bool(not_random.has("choice_after_visits")).is_false()

	var silent: Dictionary = JourneyData.coerce_node_save_data(
		"fork", {"resolution": "random", "silent": true, "choice_after_visits": 2}
	)
	assert_bool(silent.has("choice_after_visits")).is_false()
	assert_bool(bool(silent["silent"])).is_true()
