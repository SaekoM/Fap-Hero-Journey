extends GdUnitTestSuite

# Journey balance auditor — pins the pure analysis: baseline scoring, the coin
# interval walk (incl. curse/boon economics), fork gate findings (coins / score /
# item / flag), shop-sourced item availability, and the seeded Monte-Carlo pass.

const ITEMS: Dictionary = {
	"key": {"price": 30, "kind": "key"}, "cleanse": {"price": 25, "kind": "cleanse"}
}


func _round(coins: int, extra: Dictionary = {}) -> Dictionary:
	var data: Dictionary = {"coins": coins, "round_type": "normal"}
	data.merge(extra, true)
	return {"type": "round", "data": data, "out": []}


func _edge(to: String, extra: Dictionary = {}) -> Dictionary:
	var e: Dictionary = {"to": to}
	e.merge(extra, true)
	return e


func _audit(graph: Dictionary, ctx_extra: Dictionary = {}) -> Dictionary:
	var ctx: Dictionary = {"items": ITEMS, "round_scores": {}, "mc_runs": 400, "rng_seed": 7}
	ctx.merge(ctx_extra, true)
	return JourneyAudit.audit(graph, ctx)


func _findings_of_kind(result: Dictionary, kind: String, severity: String = "") -> Array:
	return (result["findings"] as Array).filter(
		func(f: Dictionary) -> bool:
			return f["kind"] == kind and (severity == "" or f["severity"] == severity)
	)


# ScoreService bucket mirror: deltas of 10 → 1pt, 70 → 3pt, 71 → 5pt. Actions
# are the Vector2(at_ms, pos) points read_funscript_actions produces.
func test_baseline_score_buckets() -> void:
	var actions := [Vector2(0, 0), Vector2(100, 10), Vector2(200, 80), Vector2(300, 9)]
	assert_int(JourneyAudit.baseline_score(actions)).is_equal(1 + 3 + 5)


# Linear graph: round payout and storyboard coins accumulate into the next
# node's entry interval.
func test_coin_interval_linear() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"coins": 100}, "out": [_edge("sb")]},
			"sb": {"type": "storyboard", "data": {"coins": 5}, "out": [_edge("r2")]},
			"r2": _round(0),
		}
	}
	var coins: Dictionary = _audit(graph)["coins"]
	assert_int(int((coins["r2"] as Dictionary)["lo"])).is_equal(105)
	assert_int(int((coins["r2"] as Dictionary)["hi"])).is_equal(105)


# Fixed Toll curse: endure = payout + reward - 40; cleanse = payout - cost - 40.
# The next node's entry spans [cleanse, endure].
func test_cursed_round_interval() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1":
			{
				"type": "round",
				"data":
				{
					"coins": 100,
					"round_type": "cursed",
					"curses": ["Toll"],
					"curse_random": false,
					"curse_reward": 20,
					"cleanse_cost": 50,
				},
				"out": [_edge("r2")]
			},
			"r2": _round(0),
		}
	}
	var coins: Dictionary = _audit(graph)["coins"]
	assert_int(int((coins["r2"] as Dictionary)["lo"])).is_equal(10)  # 100-50-40
	assert_int(int((coins["r2"] as Dictionary)["hi"])).is_equal(80)  # 100+20-40


# An effect round with no ticked effects applies nothing (a pure-visual round): the next
# node's entry coins equal the plain payout — no random effect is rolled.
func test_effect_round_no_effects_is_noop() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1":
			{
				"type": "round",
				"data": {"coins": 100, "round_type": "effect", "effects": []},
				"out": [_edge("r2")]
			},
			"r2": _round(0),
		}
	}
	var coins: Dictionary = _audit(graph)["coins"]
	assert_int(int((coins["r2"] as Dictionary)["lo"])).is_equal(100)
	assert_int(int((coins["r2"] as Dictionary)["hi"])).is_equal(100)


# A tuned Toll (amount override) shifts the coin interval by the tuned value, not the
# catalog default of 40 — proving the auditor reads effect_overrides.
func test_effect_tuned_toll_interval() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1":
			{
				"type": "round",
				"data":
				{
					"coins": 100,
					"round_type": "effect",
					"effects": ["Toll"],
					"effect_random": false,
					"effect_overrides": {"Toll": {"amount": 10}},
				},
				"out": [_edge("r2")]
			},
			"r2": _round(0),
		}
	}
	var coins: Dictionary = _audit(graph)["coins"]
	assert_int(int((coins["r2"] as Dictionary)["lo"])).is_equal(90)  # 100 − 10 tuned toll
	assert_int(int((coins["r2"] as Dictionary)["hi"])).is_equal(90)


# Sacrifice gates: a cost above the best-case balance is dead; a cost above the
# worst case (but below best) only warns.
func test_sacrifice_cost_findings() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"coins": 100}, "out": [_edge("f")]},
			"f":
			{
				"type": "fork",
				"data": {"resolution": "sacrifice"},
				"out":
				[
					_edge("a", {"name": "Free", "cost": 0}),
					_edge("b", {"name": "Pricey", "cost": 999}),
				]
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var result := _audit(graph)
	var dead: Array = _findings_of_kind(result, "sacrifice_cost", "dead")
	assert_int(dead.size()).is_equal(1)
	assert_int(int((dead[0] as Dictionary)["edge_idx"])).is_equal(1)


# A fork the player picks from gets a note past MANY_FORK_CHOICES; one the game decides doesn't.
func test_a_long_player_fork_gets_a_note() -> void:
	for resolution: String in ["choice", "random"]:
		var nodes: Dictionary = {"r1": {"type": "round", "data": {}, "out": [_edge("f")]}}
		var out: Array = []
		for i: int in JourneyAudit.MANY_FORK_CHOICES + 1:
			out.append(_edge("p%d" % i, {"name": "Path %d" % i}))
			nodes["p%d" % i] = _round(0)
		nodes["f"] = {"type": "fork", "data": {"resolution": resolution}, "out": out}
		var found: Array = _findings_of_kind(
			_audit({"start": "r1", "nodes": nodes}), "many_fork_choices"
		)
		assert_int(found.size()).is_equal(1 if resolution == "choice" else 0)


# Conditional score gates compare against the preceding round's baseline score.
func test_conditional_score_gate() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"coins": 0}, "out": [_edge("f")]},
			"f":
			{
				"type": "fork",
				"data": {"resolution": "conditional", "cond_metric": "score", "default_path": 0},
				"out":
				[
					_edge("a", {"name": "High road", "threshold": 60}),
					_edge("b", {"name": "Default", "threshold": 0}),
				]
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var result := _audit(graph, {"round_scores": {"r1": 50}})
	var dead: Array = _findings_of_kind(result, "score_gate", "dead")
	assert_int(dead.size()).is_equal(1)
	assert_int(int((dead[0] as Dictionary)["edge_idx"])).is_equal(0)

	# Reachable threshold → no dead finding.
	var ok := _audit(graph, {"round_scores": {"r1": 70}})
	assert_int(_findings_of_kind(ok, "score_gate", "dead").size()).is_equal(0)


# Flag gates are upstream-aware: dead when nothing on a route in sets the flag,
# clean when an upstream node sets it.
func test_flag_gate_upstream_aware() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"coins": 0}, "out": [_edge("f")]},
			"f":
			{
				"type": "fork",
				"data": {"resolution": "conditional", "cond_metric": "flag", "default_path": 1},
				"out":
				[
					_edge("a", {"name": "Secret", "required_flag": "opened"}),
					_edge("b", {"name": "Default"}),
				]
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var result := _audit(graph)
	assert_int(_findings_of_kind(result, "flag_gate", "dead").size()).is_equal(1)

	(graph["nodes"]["r1"]["data"] as Dictionary)["set_flags"] = ["opened"]
	var ok := _audit(graph)
	assert_int(_findings_of_kind(ok, "flag_gate", "dead").size()).is_equal(0)


# Item gates ride shop availability: a fixed-lineup shop upstream (affordable in
# the worst case) makes the item guaranteed; no source at all is dead; a
# pool-mode shop without a guarantee is possible-only → warn.
func test_item_gate_shop_sources() -> void:
	var fork := {
		"type": "fork",
		"data": {"resolution": "sacrifice"},
		"out":
		[
			_edge("a", {"name": "Free", "cost": 0}),
			_edge("b", {"name": "Locked", "required_item": "key"}),
		]
	}
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"coins": 100}, "out": [_edge("shop")]},
			"shop":
			{
				"type": "shop",
				"data": {"mode": "fixed", "items": ["key"], "price_multiplier": 1.0},
				"out": [_edge("f")]
			},
			"f": fork,
			"a": _round(0),
			"b": _round(0),
		}
	}
	var ok := _audit(graph)
	assert_int(_findings_of_kind(ok, "item_gate").size()).is_equal(0)

	# Pool mode, not guaranteed → possible only → warn.
	(graph["nodes"]["shop"] as Dictionary)["data"] = {
		"mode": "pool", "count": 1, "guaranteed": [], "price_multiplier": 1.0
	}
	var possible := _audit(graph)
	assert_int(_findings_of_kind(possible, "item_gate", "warn").size()).is_equal(1)

	# No shop at all → the item can never be owned → dead.
	(graph["nodes"]["r1"] as Dictionary)["out"] = [_edge("f")]
	(graph["nodes"] as Dictionary).erase("shop")
	var dead := _audit(graph)
	assert_int(_findings_of_kind(dead, "item_gate", "dead").size()).is_equal(1)


# Seeded Monte-Carlo: a 9:1 weighted random fork routes ~90/10, and a heavily
# lopsided fork surfaces a cold-path finding on the rare edge.
func test_monte_carlo_weighted_traffic() -> void:
	var graph := {
		"start": "f",
		"nodes":
		{
			"f":
			{
				"type": "fork",
				"data": {"resolution": "random"},
				"out":
				[
					_edge("a", {"name": "Common", "weight": 9}),
					_edge("b", {"name": "Rare", "weight": 1}),
				]
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var result := _audit(graph, {"mc_runs": 1000})
	var edges: Dictionary = (result["visits"] as Dictionary)["edges"]
	var common: int = int(edges.get("f:0", 0))
	var rare: int = int(edges.get("f:1", 0))
	assert_int(common + rare).is_equal(1000)
	assert_bool(common > 800).is_true()
	assert_bool(rare > 20).is_true()

	(graph["nodes"]["f"]["out"][0] as Dictionary)["weight"] = 999
	var lopsided := _audit(graph, {"mc_runs": 1000})
	assert_int(_findings_of_kind(lopsided, "cold_path").size()).is_equal(1)


# Statistics: route bounds for total score / rounds / duration, the end-coin
# range, MC averages inside the analytical bounds, and a ~50/50 ending split.
func test_statistics() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"coins": 100}, "out": [_edge("f")]},
			"f":
			{
				"type": "fork",
				"data": {"resolution": "random"},
				"out": [_edge("a", {"weight": 1}), _edge("b", {"weight": 1})]
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var result := _audit(
		graph,
		{
			"round_scores": {"r1": 50, "a": 10, "b": 30},
			"round_lengths": {"r1": 60000, "a": 30000, "b": 90000},
			"mc_runs": 1000,
		}
	)
	var stats: Dictionary = result["stats"]
	assert_int(int((stats["total_score"] as Dictionary)["lo"])).is_equal(60)
	assert_int(int((stats["total_score"] as Dictionary)["hi"])).is_equal(80)
	assert_int(int((stats["rounds"] as Dictionary)["lo"])).is_equal(2)
	assert_int(int((stats["rounds"] as Dictionary)["hi"])).is_equal(2)
	assert_int(int((stats["duration_ms"] as Dictionary)["lo"])).is_equal(90000)
	assert_int(int((stats["duration_ms"] as Dictionary)["hi"])).is_equal(150000)
	assert_int(int((stats["end_coins"] as Dictionary)["lo"])).is_equal(100)
	assert_int(int((stats["end_coins"] as Dictionary)["hi"])).is_equal(100)
	assert_str(str((stats["best_round"] as Dictionary)["node_id"])).is_equal("r1")

	var avg: float = float((stats["total_score"] as Dictionary)["avg"])
	assert_bool(avg >= 60.0 and avg <= 80.0).is_true()

	# Expected (Monte-Carlo) duration: r1 (60s) + a 50/50 pick of a (30s) / b (90s) ≈ 120s, inside [lo, hi].
	var dur_avg: float = float((stats["duration_ms"] as Dictionary)["avg"])
	assert_bool(dur_avg >= 100000.0 and dur_avg <= 140000.0).is_true()

	var endings: Array = stats["endings"]
	assert_int(endings.size()).is_equal(2)
	for e: Dictionary in endings:
		assert_bool(float(e["pct"]) > 30.0).is_true()

	# Arrival averages (the ⚖ ON ARRIVAL block): every run reaches "a" or "b"
	# carrying exactly r1's 100-coin payout and its 50-point round score.
	var visits: Dictionary = result["visits"]
	var arrive_coins: Dictionary = visits["avg_arrival_coins"]
	var arrive_score: Dictionary = visits["avg_arrival_score"]
	for id: String in ["a", "b"]:
		assert_float(float(arrive_coins[id])).is_equal_approx(100.0, 0.01)
		assert_float(float(arrive_score[id])).is_equal_approx(50.0, 0.01)


# A pool ("encounter") round's score/length is a RANGE — the runtime rolls one entry — so the
# interval walk must bound it with round_score_bounds / round_length_bounds rather than collapse
# it to the flat mean. (Before this, a pool round had no round-level funscript and audited as a
# zero-score, zero-length round.)
func test_pool_round_score_and_length_bounds() -> void:
	var graph := {
		"start": "p",
		"nodes": {"p": {"type": "round", "data": {"coins": 0, "round_type": "pool"}, "out": []}},
	}
	var result := _audit(
		graph,
		{
			"round_scores": {"p": 40},  # weighted mean (what the MC pass models)
			"round_lengths": {"p": 60000},
			"round_score_bounds": {"p": {"lo": 10, "hi": 90}},
			"round_length_bounds": {"p": {"lo": 30000, "hi": 120000}},
		}
	)
	var stats: Dictionary = result["stats"]
	assert_int(int((stats["total_score"] as Dictionary)["lo"])).is_equal(10)
	assert_int(int((stats["total_score"] as Dictionary)["hi"])).is_equal(90)
	assert_int(int((stats["duration_ms"] as Dictionary)["lo"])).is_equal(30000)
	assert_int(int((stats["duration_ms"] as Dictionary)["hi"])).is_equal(120000)


# The bounds keys are optional: an ordinary round supplies none, and its flat score/length must
# still bound itself (the new ctx keys must not disturb existing journeys).
func test_round_without_bounds_uses_flat_value() -> void:
	var graph := {
		"start": "r1", "nodes": {"r1": {"type": "round", "data": {"coins": 0}, "out": []}}
	}
	var result := _audit(graph, {"round_scores": {"r1": 50}, "round_lengths": {"r1": 60000}})
	var stats: Dictionary = result["stats"]
	assert_int(int((stats["total_score"] as Dictionary)["lo"])).is_equal(50)
	assert_int(int((stats["total_score"] as Dictionary)["hi"])).is_equal(50)
	assert_int(int((stats["duration_ms"] as Dictionary)["lo"])).is_equal(60000)
	assert_int(int((stats["duration_ms"] as Dictionary)["hi"])).is_equal(60000)


# Coverage: a flag set but never required by any fork choice is an orphan;
# adding a checker clears the finding.
func test_flag_unused_coverage() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1":
			{"type": "round", "data": {"coins": 0, "set_flags": ["secret"]}, "out": [_edge("f")]},
			"f":
			{
				"type": "fork",
				"data": {"resolution": "conditional", "cond_metric": "flag", "default_path": 1},
				"out": [_edge("a", {"name": "Gated"}), _edge("b", {"name": "Default"})]
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var orphan := _audit(graph)
	assert_int(_findings_of_kind(orphan, "flag_unused").size()).is_equal(1)

	(graph["nodes"]["f"]["out"][0] as Dictionary)["required_flag"] = "secret"
	var checked := _audit(graph)
	assert_int(_findings_of_kind(checked, "flag_unused").size()).is_equal(0)


# Coverage: a granted key-kind item nothing requires is flagged; a self-useful
# item (Cleanse) granted without a gate is NOT — it has its own effect.
func test_item_unused_coverage() -> void:
	var graph := {
		"start": "sb",
		"nodes":
		{
			"sb": {"type": "storyboard", "data": {"coins": 0, "item": "key"}, "out": [_edge("r")]},
			"r": _round(0),
		}
	}
	var unused := _audit(graph)
	assert_int(_findings_of_kind(unused, "item_unused").size()).is_equal(1)

	(graph["nodes"]["sb"]["data"] as Dictionary)["item"] = "cleanse"
	var self_useful := _audit(graph)
	assert_int(_findings_of_kind(self_useful, "item_unused").size()).is_equal(0)


# A content-less checkpoint node (the graph shape the migration produces).
func _checkpoint(to: String) -> Dictionary:
	return {"type": "checkpoint", "data": {"name": ""}, "out": [_edge(to)]}


# Checkpoint spacing: two 20-min rounds with no save point exceed the 30-min threshold; a
# checkpoint node before each round caps every stretch at one round.
func test_checkpoint_gap() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"coins": 0}, "out": [_edge("r2")]},
			"r2": _round(0),
		}
	}
	var lengths := {"round_lengths": {"r1": 1_200_000, "r2": 1_200_000}}
	var gap := _audit(graph, lengths)
	var found: Array = _findings_of_kind(gap, "checkpoint_gap")
	assert_int(found.size()).is_equal(1)
	assert_str(str((found[0] as Dictionary)["node_id"])).is_equal("r2")

	# Splice a checkpoint node before each round → each round is its own stretch.
	var saved_graph := {
		"start": "c1",
		"nodes":
		{
			"c1": _checkpoint("r1"),
			"r1": {"type": "round", "data": {"coins": 0}, "out": [_edge("c2")]},
			"c2": _checkpoint("r2"),
			"r2": _round(0),
		}
	}
	var saved := _audit(saved_graph, lengths)
	assert_int(_findings_of_kind(saved, "checkpoint_gap").size()).is_equal(0)


# Gate-purchase policy: a shop selling a key that a fork ahead requires gets
# bought, so the locked branch receives real traffic (~50% — both paths
# qualify) and the purchase price shows up in the fork's arrival coins.
func test_simulation_buys_gate_items() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"coins": 100}, "out": [_edge("shop")]},
			"shop":
			{
				"type": "shop",
				"data": {"mode": "fixed", "items": ["key"], "price_multiplier": 1.0},
				"out": [_edge("f")]
			},
			"f":
			{
				"type": "fork",
				"data": {"resolution": "sacrifice"},
				"out":
				[
					_edge("a", {"name": "Free", "cost": 0}),
					_edge("b", {"name": "Locked", "required_item": "key"}),
				]
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var result := _audit(graph, {"mc_runs": 1000})
	var edges: Dictionary = (result["visits"] as Dictionary)["edges"]
	# Every run owns the key at the fork → both paths qualify → roughly even.
	assert_bool(int(edges.get("f:1", 0)) > 300).is_true()
	assert_bool(int(edges.get("f:0", 0)) > 300).is_true()
	# The ♦30 key purchase is visible in the fork's arrival coins.
	var arrive: Dictionary = (result["visits"] as Dictionary)["avg_arrival_coins"]
	assert_float(float(arrive["f"])).is_equal_approx(70.0, 0.01)


# Checkpoint statistics + the save-spacing bar: a checkpoint node before each of two 20-min
# rounds → every stretch is exactly one round, and the spacing bar splits the route into two
# equal segments.
func test_checkpoint_stats_and_bar() -> void:
	var graph := {
		"start": "c1",
		"nodes":
		{
			"c1": _checkpoint("r1"),
			"r1": {"type": "round", "data": {"coins": 0}, "out": [_edge("c2")]},
			"c2": _checkpoint("r2"),
			"r2": _round(0),
		}
	}
	var lengths := {"round_lengths": {"r1": 1_200_000, "r2": 1_200_000}}
	var stats: Dictionary = _audit(graph, lengths)["stats"]

	var cp: Dictionary = stats["checkpoints"]
	assert_int(int(cp["count"])).is_equal(2)
	assert_int(int(cp["shortest_ms"])).is_equal(1_200_000)
	assert_int(int(cp["longest_ms"])).is_equal(1_200_000)
	# Every simulated stretch is exactly one 20-min round.
	assert_float(float(cp["avg_ms"])).is_equal_approx(1_200_000.0, 1.0)

	var bar: Dictionary = stats["cp_bar"]
	assert_int(int(bar["total_ms"])).is_equal(2_400_000)
	var segments: Array = bar["segments"]
	assert_int(segments.size()).is_equal(2)
	assert_int(int((segments[0] as Dictionary)["ms"])).is_equal(1_200_000)
	assert_int(int((segments[1] as Dictionary)["rounds"])).is_equal(1)


# A loop_end repeats its body: a fixed "repeats" count of 3 plays the body round 3x per run, so its
# length counts 3x toward the expected duration (regression for loop-aware runtime).
func test_loop_repeats_count_body_each_iteration() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1": {"type": "round", "data": {"round_type": "normal"}, "out": [_edge("le")]},
			"le":
			{
				"type": "loop_end",
				"data": {"loop_to": "r1", "loop_conditions": [{"kind": "repeats", "count": 10}]},
				"out": [_edge("end")],
			},
			"end": _round(0),
		}
	}
	var result := _audit(
		graph, {"round_scores": {"r1": 0, "end": 0}, "round_lengths": {"r1": 10000, "end": 0}}
	)
	var dur_avg: float = float((result["stats"] as Dictionary)["duration_ms"]["avg"])
	# 10× the 10s body. Also guards the step-cap: 10 iterations far exceed the old nodes×4 budget, so a
	# too-small cap would have left every run incomplete (excluded → 0), not 100s.
	assert_bool(dur_avg >= 99000.0 and dur_avg <= 101000.0).is_true()


# A counter-exit loop: the body bumps a counter (+1 each pass) and the loop exits when it reaches the
# threshold. The sim now tracks counters, so the body's rounds are counted the right number of times.
func test_loop_counter_threshold_counts_body() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1":
			{
				"type": "round",
				"data": {"round_type": "normal", "set_counters": {"belt": 1}},
				"out": [_edge("le")],
			},
			"le":
			{
				"type": "loop_end",
				"data":
				{
					"loop_to": "r1",
					"loop_conditions":
					[{"kind": "counter", "counter": "belt", "threshold": 3, "cmp": "gte"}],
				},
				"out": [_edge("end")],
			},
			"end": _round(0),
		}
	}
	var result := _audit(
		graph, {"round_scores": {"r1": 0, "end": 0}, "round_lengths": {"r1": 10000, "end": 0}}
	)
	var dur_avg: float = float((result["stats"] as Dictionary)["duration_ms"]["avg"])
	assert_bool(dur_avg >= 29500.0 and dur_avg <= 30500.0).is_true()  # belt hits 3 after 3x body


# One loop around one 10 s round worth 300 points, with the Loop Start a real journey has.
func _loop_around_a_round(rules: Array, loop_end_extra: Dictionary = {}) -> Dictionary:
	var loop_end: Dictionary = {"loop_to": "top", "loop_conditions": rules}
	loop_end.merge(loop_end_extra, true)
	return {
		"start": "top",
		"nodes":
		{
			"top": {"type": "loop_start", "data": {}, "out": [_edge("r1")]},
			"r1": {"type": "round", "data": {"round_type": "normal"}, "out": [_edge("le")]},
			"le": {"type": "loop_end", "data": loop_end, "out": [_edge("end")]},
			"end": _round(0),
		}
	}


func _average_seconds(graph: Dictionary) -> float:
	var result := _audit(
		graph, {"round_scores": {"r1": 300, "end": 0}, "round_lengths": {"r1": 10000, "end": 0}}
	)
	return float((result["stats"] as Dictionary)["duration_ms"]["avg"]) / 1000.0


# A loop whose rules the run never meets leaves at its safety limit, as it does in the game, so its body
# counts that many times and no more.
func test_a_loop_that_never_meets_its_rules_runs_to_its_limit() -> void:
	var never: Array = [{"kind": "flag", "flag": "never_set"}]
	assert_float(_average_seconds(_loop_around_a_round(never, {"loop_cap": 4}))).is_equal_approx(
		40.0, 0.5
	)
	assert_float(_average_seconds(_loop_around_a_round(never))).is_equal_approx(
		10.0 * LoopRules.DEFAULT_CAP, 0.5
	)


# The score rule reads one pass: 300 a pass never reaches 500 however many passes add up, and reaches 300
# on the first.
func test_a_loop_score_rule_reads_one_pass_of_the_body() -> void:
	var out_of_reach: Array = [{"kind": "score", "threshold": 500}]
	(
		assert_float(_average_seconds(_loop_around_a_round(out_of_reach, {"loop_cap": 3})))
		. is_equal_approx(30.0, 0.5)
	)
	var first_pass: Array = [{"kind": "score", "threshold": 300}]
	assert_float(_average_seconds(_loop_around_a_round(first_pass))).is_equal_approx(10.0, 0.5)


# A random number of loops between 2 and 4 averages 3 passes over many runs.
func test_a_loop_with_a_random_count_averages_the_middle_of_its_range() -> void:
	var between: Array = [{"kind": "repeats_range", "min": 2, "max": 4}]
	assert_float(_average_seconds(_loop_around_a_round(between))).is_equal_approx(30.0, 2.0)


# A loop that waits for a flag to be off. While the Loop Start raises the flag again on every pass, only
# the limit ends the loop; once the round clears it, the first pass does.
func test_a_loop_waiting_for_a_flag_to_be_off_sees_the_body_clear_it() -> void:
	var graph: Dictionary = _loop_around_a_round(
		[{"kind": "flag", "flag": "cursed", "when": "not_set"}], {"loop_cap": 6}
	)
	var nodes: Dictionary = graph["nodes"]
	((nodes["top"] as Dictionary)["data"] as Dictionary)["set_flags"] = ["cursed"]
	assert_float(_average_seconds(graph)).is_equal_approx(60.0, 0.5)  # set again on every pass
	((nodes["r1"] as Dictionary)["data"] as Dictionary)["clear_flags"] = ["cursed"]
	assert_float(_average_seconds(graph)).is_equal_approx(10.0, 0.5)


# ── Declared counters ──────────────────────────────────────────
# The simulation has to clamp exactly as the runtime does, or every number it reports is about a
# journey the player never gets to play.


func _counter(name: String, lo: Variant, hi: Variant, start: int = 0) -> Dictionary:
	var d: Dictionary = JourneyData.new_counter_def(name)
	d["has_min"] = lo != null
	d["min"] = int(lo) if lo != null else 0
	d["has_max"] = hi != null
	d["max"] = int(hi) if hi != null else 0
	d["start"] = start
	return d


func _counter_row(result: Dictionary, name: String) -> Dictionary:
	for row: Variant in result.get("counters", []):
		if row is Dictionary and str((row as Dictionary)["name"]) == name:
			return row
	return {}


# A pistol issued full, fired dry, never refilled. The clamp holds it at 0 however many more shots
# the journey takes, and the peak still remembers the 12 it began with.
func test_a_declared_counter_starts_loaded_and_stops_at_its_floor() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{
			"a":
			{
				"type": "round",
				"data": {"coins": 0, "set_counters": {"ammo": -5}},
				"out": [_edge("b")]
			},
			"b": {"type": "round", "data": {"coins": 0, "set_counters": {"ammo": -20}}, "out": []},
		}
	}
	var result: Dictionary = _audit(graph, {"counters": [_counter("ammo", 0, 12, 12)]})
	var row: Dictionary = _counter_row(result, "ammo")
	assert_int(int(row["lo"])).is_equal(0)  # −13 would be the unclamped total
	assert_int(int(row["hi"])).is_equal(0)
	assert_int(int(row["peak"])).is_equal(12)


# The compatibility promise, proved through the whole audit: an undeclared counter is reported on by
# nobody and clamped by nothing.
func test_an_undeclared_counter_is_not_tracked_or_clamped() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{"a": {"type": "round", "data": {"coins": 0, "set_counters": {"stress": -40}}, "out": []}}
	}
	var result: Dictionary = _audit(graph)
	assert_array(result.get("counters", [])).is_empty()
	assert_array(_findings_of_kind(result, "counter_pinned")).is_empty()


# Every run pushes past the ceiling, so most of what the journey adds is thrown away — the case the
# warning exists for, and one that looks perfectly correct node by node.
func test_a_counter_pinned_at_its_ceiling_is_flagged() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{
			"a":
			{
				"type": "round",
				"data": {"coins": 0, "set_counters": {"arousal": 80}},
				"out": [_edge("b")]
			},
			"b":
			{"type": "round", "data": {"coins": 0, "set_counters": {"arousal": 80}}, "out": []},
		}
	}
	var result: Dictionary = _audit(graph, {"counters": [_counter("arousal", 0, 100)]})
	assert_int(int(_counter_row(result, "arousal")["hi"])).is_equal(100)
	assert_int(_findings_of_kind(result, "counter_pinned", JourneyAudit.SEV_WARN).size()).is_equal(
		1
	)


func test_a_ceiling_nothing_comes_near_is_flagged() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{"a": {"type": "round", "data": {"coins": 0, "set_counters": {"arousal": 10}}, "out": []}}
	}
	var result: Dictionary = _audit(graph, {"counters": [_counter("arousal", 0, 100)]})
	assert_int(_findings_of_kind(result, "counter_headroom").size()).is_equal(1)


# Spending a counter all the way back down must NOT read as "never climbed": the run ends at 0 having
# used the entire range, which is why the peak is tracked and not just the final value.
func test_a_counter_spent_back_to_zero_is_not_called_unreachable() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{"a": {"type": "round", "data": {"coins": 0, "set_counters": {"ammo": -12}}, "out": []}}
	}
	var result: Dictionary = _audit(graph, {"counters": [_counter("ammo", 0, 12, 12)]})
	assert_int(int(_counter_row(result, "ammo")["hi"])).is_equal(0)
	assert_array(_findings_of_kind(result, "counter_headroom")).is_empty()
	assert_array(_findings_of_kind(result, "counter_pinned")).is_empty()


# The typo case: the row says "ammo", the node says "amo", and both halves look right on their own.
func test_a_declared_counter_nothing_touches_is_flagged() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{"a": {"type": "round", "data": {"coins": 0, "set_counters": {"amo": -1}}, "out": []}}
	}
	var result: Dictionary = _audit(graph, {"counters": [_counter("ammo", 0, 12, 12)]})
	assert_int(_findings_of_kind(result, "counter_unused").size()).is_equal(1)


# Counter findings are about the journey, not a place in it, so they carry no node to jump to — the
# report renders those without a node label.
func test_counter_findings_carry_no_node() -> void:
	var graph := {
		"start": "a",
		"nodes": {"a": {"type": "round", "data": {"coins": 0, "set_counters": {"x": 1}}, "out": []}}
	}
	var result: Dictionary = _audit(graph, {"counters": [_counter("ghost", 0, 100)]})
	var found: Array = _findings_of_kind(result, "counter_unused")
	assert_int(found.size()).is_equal(1)
	assert_str(str((found[0] as Dictionary)["node_id"])).is_equal("")


# A gate reads the CLAMPED value, so a fork asking for more than the ceiling allows can never be
# taken — the simulation must agree with the runtime about that, or its traffic is fiction.
func test_a_gate_above_the_ceiling_is_never_taken() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{
			"a":
			{
				"type": "round",
				"data": {"coins": 0, "set_counters": {"ammo": 99}},
				"out": [_edge("gate")],
			},
			"gate":
			{
				"type": "fork",
				"data":
				{"resolution": "conditional", "cond_metric": "counter", "cond_counter": "ammo"},
				"out": [_edge("rich", {"threshold": 50}), _edge("poor", {"threshold": 0})],
			},
			"rich": _round(0),
			"poor": _round(0),
		}
	}
	var result: Dictionary = _audit(graph, {"counters": [_counter("ammo", 0, 12)]})
	var nodes: Dictionary = (result["visits"] as Dictionary)["nodes"]
	assert_int(int(nodes.get("rich", 0))).is_equal(0)
	assert_int(int(nodes.get("poor", 0))).is_greater(0)


# A fork gating on ITS OWN counter, with choices that name none, must resolve against that counter's
# real value — the substitution the runtime makes before resolving. The audit used to read counter ""
# here, which is always 0, so a journey's main counter gate simulated as if nothing ever set it.
func test_a_fork_level_counter_gate_reaches_its_choices() -> void:
	var graph := {
		"start": "gate",
		"nodes":
		{
			"gate":
			{
				"type": "fork",
				"data":
				{
					"resolution": "conditional",
					"cond_metric": "counter",
					"cond_counter": "ammo",
					"default_path": 1,
				},
				"out": [_edge("armed", {"threshold": 10}), _edge("overflowing", {"threshold": 20})],
			},
			"armed": _round(0),
			"overflowing": _round(0),
		}
	}
	# Starts at 12: only the armed path's gate is met, so every run takes it — and only because the choice
	# reads the fork's counter. (A met path is picked at random among all met ones, so the other gate is
	# set out of reach rather than below the armed one.)
	var result: Dictionary = _audit(graph, {"counters": [_counter("ammo", 0, 12, 12)]})
	var nodes: Dictionary = (result["visits"] as Dictionary)["nodes"]
	assert_int(int(nodes.get("armed", 0))).is_greater(0)
	assert_int(int(nodes.get("overflowing", 0))).is_equal(0)


# A declared flag nothing mentions is the typo case: the row says "spared_boss", the fork asks for
# "spared_bos", and the branch simply never unlocks.
func test_a_declared_flag_nothing_touches_is_flagged() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{"a": {"type": "round", "data": {"coins": 0, "set_flags": ["spared_bos"]}, "out": []}}
	}
	var result: Dictionary = _audit(graph, {"flags": [JourneyData.new_flag_def("spared_boss")]})
	assert_int(_findings_of_kind(result, "flag_declared_unused").size()).is_equal(1)


func test_a_declared_flag_the_journey_uses_is_not_flagged() -> void:
	var graph := {
		"start": "a",
		"nodes":
		{"a": {"type": "round", "data": {"coins": 0, "set_flags": ["spared_boss"]}, "out": []}}
	}
	var result: Dictionary = _audit(graph, {"flags": [JourneyData.new_flag_def("spared_boss")]})
	assert_array(_findings_of_kind(result, "flag_declared_unused")).is_empty()


# A flag only ever READ still counts as used — nothing setting it is a different finding, anchored to
# the choice that requires it, and reporting both would say the same thing twice.
func test_a_flag_that_is_only_required_counts_as_used() -> void:
	var graph := {
		"start": "f",
		"nodes":
		{
			"f":
			{
				"type": "fork",
				"data": {"resolution": "conditional", "cond_metric": "flag"},
				"out": [_edge("a", {"required_flag": "spared_boss"}), _edge("b")],
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var result: Dictionary = _audit(graph, {"flags": [JourneyData.new_flag_def("spared_boss")]})
	assert_array(_findings_of_kind(result, "flag_declared_unused")).is_empty()


# ── Multi-Axis tag nudge ─────────────────────────────────────────────────────


func _tag_findings(axes: Array, tags: Array) -> Array:
	return JourneyAudit.multi_axis_tag_findings({"journey_axes": axes, "tags": tags})


# Axis content without the tag: the nudge names the axes, in plain words, so the author sees why.
func test_axis_content_without_the_tag_is_flagged() -> void:
	var found: Array = _tag_findings(["R0", "R2"], ["animated"])
	assert_int(found.size()).is_equal(1)
	assert_str(str(found[0]["severity"])).is_equal(JourneyAudit.SEV_INFO)
	assert_str(str(found[0]["node_id"])).is_empty()  # journey-wide: no node to jump to
	assert_str(str(found[0]["msg"])).contains("twist, pitch")


func test_the_tag_without_axis_content_is_flagged() -> void:
	var found: Array = _tag_findings([], [JourneyAudit.MULTI_AXIS_TAG])
	assert_int(found.size()).is_equal(1)
	assert_str(str(found[0]["msg"])).contains("Tagged Multi-Axis")


func test_matching_tag_and_content_raise_nothing() -> void:
	assert_array(_tag_findings(["R1"], [JourneyAudit.MULTI_AXIS_TAG])).is_empty()
	assert_array(_tag_findings([], [])).is_empty()


# A flag only an item sets, when used, is not a dead gate: the player can open it. It is noted instead,
# because they may never use the item.
func test_a_flag_only_an_item_sets_is_reachable_with_a_note() -> void:
	var graph := {
		"start": "r1",
		"nodes":
		{
			"r1":
			{"type": "storyboard", "data": {"coins": 0, "item": "it_keycard"}, "out": [_edge("f")]},
			"f":
			{
				"type": "fork",
				"data": {"resolution": "conditional", "cond_metric": "flag", "default_path": 1},
				"out":
				[
					_edge("a", {"name": "Locked door", "required_flag": "has_key"}),
					_edge("b", {"name": "Default"}),
				]
			},
			"a": _round(0),
			"b": _round(0),
		}
	}
	var items: Dictionary = ITEMS.duplicate(true)
	items["it_keycard"] = {
		"name": "Keycard", "price": 0, "kind": "", "effects": [{"kind": "flag", "flag": "has_key"}]
	}
	var result := _audit(graph, {"items": items})
	assert_int(_findings_of_kind(result, "flag_gate", "dead").size()).is_equal(0)
	var notes: Array = _findings_of_kind(result, "flag_gate", "info")
	assert_int(notes.size()).is_equal(1)
	assert_str(str((notes[0] as Dictionary)["msg"])).contains('"Keycard"')


func test_a_declared_flag_only_an_item_sets_is_not_unused() -> void:
	var graph := {"start": "r1", "nodes": {"r1": _round(0)}}
	var items: Dictionary = {
		"it_keycard": {"name": "Keycard", "effects": [{"kind": "flag", "flag": "has_key"}]}
	}
	var result := _audit(graph, {"items": items, "flags": [{"name": "has_key"}]})
	assert_int(_findings_of_kind(result, "flag_declared_unused").size()).is_equal(0)


# ── Mini-games ───────────────────────────────────────────────────────────────


# A library of one game: its only tier sets a flag, gives a key and pays coins.
func _minigame_library() -> Array:
	return [
		(
			MiniGameLibrary
			. normalize_definition(
				{
					"id": "g",
					"name": "The Vault",
					"kind": SafeCrackerGame.KIND,
					"tiers":
					[
						{
							"name": "All",
							"min_score": 0,
							"rewards": {"set_flags": ["opened"], "item": "key", "coins": 40},
						}
					],
				}
			)
		)
	]


func _kinds(found: Array) -> Array:
	return found.map(func(finding: Dictionary) -> String: return str(finding["kind"]))


# A mini-game node, then a fork gated on the flag its tier sets.
func _graph_with_fork_on_tier_flag() -> Dictionary:
	return {
		"start": "game",
		"nodes":
		{
			"game":
			{
				"type": "minigame",
				"data": {"game": "g"},
				"out": [_edge("fork")],
			},
			"fork":
			{
				"type": "fork",
				"data": {"resolution": "conditional", "cond_metric": "flag"},
				"out": [_edge("end"), _edge("end", {"required_flag": "opened"})],
			},
			"end": _round(0),
		},
	}


# The control for the test below: with no library to read, the same fork really is a dead branch.
func test_a_fork_on_a_flag_nothing_sets_is_dead() -> void:
	var result: Dictionary = _audit(_graph_with_fork_on_tier_flag())
	var messages: String = " ".join(
		PackedStringArray(
			(result["findings"] as Array).map(
				func(finding: Dictionary) -> String: return str(finding["msg"])
			)
		)
	)
	assert_str(messages).contains('flag "opened"')


# The bug this guards: a fork on a flag set by a tier read as a branch nothing could ever satisfy.
func test_a_fork_on_a_flag_set_by_a_tier_is_not_dead() -> void:
	var result: Dictionary = _audit(
		_graph_with_fork_on_tier_flag(), {"minigames": _minigame_library()}
	)
	for finding: Dictionary in result["findings"]:
		assert_str(str(finding["msg"])).not_contains('flag "opened"')


func test_a_flag_on_a_tier_that_nothing_reads_is_reported() -> void:
	var graph: Dictionary = _graph_with_fork_on_tier_flag()
	graph["nodes"]["fork"]["out"] = [_edge("end")]
	var result: Dictionary = _audit(graph, {"minigames": _minigame_library()})
	assert_array(_kinds(result["findings"])).contains(["flag_unused"])


func test_a_tiers_coins_reach_the_routes_bounds() -> void:
	var result: Dictionary = _audit(
		_graph_with_fork_on_tier_flag(), {"minigames": _minigame_library()}
	)
	assert_int(int(result["coins"]["fork"]["hi"])).is_equal(40)


func test_a_declared_flag_used_only_on_a_tier_counts_as_used() -> void:
	var graph: Dictionary = _graph_with_fork_on_tier_flag()
	graph["nodes"]["fork"]["out"] = [_edge("end")]
	var result: Dictionary = _audit(
		graph, {"minigames": _minigame_library(), "flags": [{"name": "opened"}]}
	)
	assert_array(_findings_of_kind(result, "flag_declared_unused")).is_empty()


func test_an_unreachable_tier_is_a_warning_on_its_node() -> void:
	var library: Array = [
		(
			MiniGameLibrary
			. normalize_definition(
				{
					"id": "g",
					"name": "The Vault",
					"kind": SafeCrackerGame.KIND,
					"knobs": {"numbers": 1, "time_limit_s": 30},
					"tiers":
					[
						{"id": "low", "name": "Low", "min_score": 0},
						{"id": "gap", "name": "Near Miss", "min_score": 90},
						{"id": "top", "name": "Top", "min_score": 100},
					],
				}
			)
		)
	]
	var found: Array = JourneyAudit._minigame_tier_findings(
		_graph_with_fork_on_tier_flag(), {"minigames": library}
	)
	assert_int(found.size()).is_equal(1)
	assert_str(str(found[0]["severity"])).is_equal(JourneyAudit.SEV_WARN)
	assert_str(str(found[0]["node_id"])).is_equal("game")
	assert_str(str(found[0]["msg"])).contains("Near Miss")


func test_a_tier_only_auto_advance_can_give_says_so() -> void:
	var library: Array = [
		(
			MiniGameLibrary
			. normalize_definition(
				{
					"id": "g",
					"name": "The Vault",
					"kind": SafeCrackerGame.KIND,
					"knobs": {"time_limit_s": 0, "max_wrong": 0},
				}
			)
		)
	]
	var found: Array = JourneyAudit._minigame_tier_findings(
		_graph_with_fork_on_tier_flag(), {"minigames": library}
	)
	assert_int(found.size()).is_equal(1)
	assert_str(str(found[0]["msg"])).contains("auto-advance")


func test_mini_games_without_the_tag_are_nudged() -> void:
	var found: Array = JourneyAudit.minigame_tag_findings(
		_graph_with_fork_on_tier_flag(), {"tags": []}
	)
	assert_int(found.size()).is_equal(1)
	assert_str(str(found[0]["severity"])).is_equal(JourneyAudit.SEV_INFO)
	assert_str(str(found[0]["msg"])).contains("tagged Mini-Games")


func test_the_tag_without_mini_games_is_nudged() -> void:
	var found: Array = JourneyAudit.minigame_tag_findings(
		{"nodes": {}}, {"tags": [JourneyAudit.MINIGAMES_TAG]}
	)
	assert_int(found.size()).is_equal(1)
	assert_str(str(found[0]["msg"])).contains("nothing in it plays one")


func test_a_matching_tag_raises_nothing() -> void:
	var graph: Dictionary = _graph_with_fork_on_tier_flag()
	var tagged: Dictionary = {"tags": [JourneyAudit.MINIGAMES_TAG]}
	assert_array(JourneyAudit.minigame_tag_findings(graph, tagged)).is_empty()
	assert_array(JourneyAudit.minigame_tag_findings({"nodes": {}}, {"tags": []})).is_empty()


func _library_with_character() -> Array:
	return [
		(
			MiniGameLibrary
			. normalize_definition(
				{
					"id": "g",
					"name": "The Vault",
					"kind": SafeCrackerGame.KIND,
					"game_character":
					{
						"character": "warden",
						"moments": {"idle": {"portrait": "smirk"}},
					},
				}
			)
		)
	]


func _character_findings(cast: Array) -> Array:
	return JourneyAudit._minigame_character_findings(
		_graph_with_fork_on_tier_flag(),
		{"minigames": _library_with_character(), "characters": cast}
	)


func test_a_game_character_no_longer_in_cast_is_reported() -> void:
	var found: Array = _character_findings([])
	assert_int(found.size()).is_equal(1)
	assert_str(str(found[0]["node_id"])).is_equal("game")
	assert_str(str(found[0]["msg"])).contains("no longer in CAST")


func test_a_portrait_that_has_gone_is_reported() -> void:
	var found: Array = _character_findings(
		[{"id": "warden", "name": "The Warden", "portraits": [{"id": "plain", "path": "/a.png"}]}]
	)
	assert_int(found.size()).is_equal(1)
	assert_str(str(found[0]["msg"])).contains("idle")


func test_a_game_character_that_is_all_there_raises_nothing() -> void:
	var found: Array = _character_findings(
		[{"id": "warden", "name": "The Warden", "portraits": [{"id": "smirk", "path": "/a.png"}]}]
	)
	assert_array(found).is_empty()
