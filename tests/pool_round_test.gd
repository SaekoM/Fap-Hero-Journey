extends GdUnitTestSuite

# Pool round (random encounter) — the pure schema + weighted-pick foundation:
# entry coercion, weight extraction, the round-data round-trip, and selection via
# the shared ForkResolver.weighted_pick.


func test_coerce_pool_entry_canonical_shape() -> void:
	var e: Dictionary = JourneyData.coerce_pool_entry({"name": "Goblin", "video_path": "g.mp4"})
	assert_str(str(e["name"])).is_equal("Goblin")
	assert_str(str(e["video_path"])).is_equal("g.mp4")
	assert_str(str(e["funscript_path"])).is_equal("")  # defaulted
	assert_int(int(e["weight"])).is_equal(1)  # default weight
	assert_bool((e["axis_scripts"] as Dictionary).is_empty()).is_true()


func test_coerce_pool_entry_clamps_weight() -> void:
	assert_int(int(JourneyData.coerce_pool_entry({"weight": 0})["weight"])).is_equal(1)
	assert_int(int(JourneyData.coerce_pool_entry({"weight": -5})["weight"])).is_equal(1)
	assert_int(int(JourneyData.coerce_pool_entry({"weight": 4})["weight"])).is_equal(4)


# A pool entry defaults to a normal encounter and carries no boss config.
func test_coerce_pool_entry_defaults_normal() -> void:
	var e: Dictionary = JourneyData.coerce_pool_entry({"name": "A"})
	assert_str(str(e["round_type"])).is_equal("normal")
	assert_bool(e.has("boss_modifiers")).is_false()  # only boss entries carry it


# A boss entry keeps its type + forced-modifier / tagline / image config through coercion.
func test_coerce_pool_entry_boss_carries_config() -> void:
	var e: Dictionary = (
		JourneyData
		. coerce_pool_entry(
			{
				"name": "Ogre",
				"round_type": "boss",
				"boss_tagline": "IT AWAKENS",
				"boss_image": "ogre.png",
				"boss_modifiers": [{"kind": "scale", "value": 2.0}],
			}
		)
	)
	assert_str(str(e["round_type"])).is_equal("boss")
	assert_str(str(e["boss_tagline"])).is_equal("IT AWAKENS")
	assert_str(str(e["boss_image"])).is_equal("ogre.png")
	assert_int((e["boss_modifiers"] as Array).size()).is_equal(1)


func test_coerce_pool_entry_deep_copies_channels() -> void:
	var axis: Dictionary = {"L1": "a.funscript"}
	var e: Dictionary = JourneyData.coerce_pool_entry({"axis_scripts": axis})
	axis["L1"] = "MUTATED"  # mutate the source afterward
	assert_str(str((e["axis_scripts"] as Dictionary)["L1"])).is_equal("a.funscript")


func test_pool_entry_weights() -> void:
	var w: Array = JourneyData.pool_entry_weights([{"weight": 1}, {"weight": 3}, {}])
	assert_array(w).is_equal([1, 3, 1])  # missing weight → 1


# ── pool_draw_weights (no-repeat pool draw) ──────────────────────────────────


func test_pool_draw_weights_none_played_is_base() -> void:
	var entries := [{"video_path": "a", "weight": 2}, {"video_path": "b"}]
	assert_array(JourneyData.pool_draw_weights(entries, {})).is_equal([2, 1])


# A played clip's entry is zeroed (skipped); the rest keep their weight.
func test_pool_draw_weights_zeros_played_entry() -> void:
	var entries := [{"video_path": "a", "weight": 3}, {"video_path": "b"}]
	assert_array(JourneyData.pool_draw_weights(entries, {"a": true})).is_equal([0, 1])


# Every clip already played → fall back to the full weights rather than dead-ending on all-zero.
func test_pool_draw_weights_all_played_falls_back() -> void:
	var entries := [{"video_path": "a", "weight": 2}, {"video_path": "b"}]
	assert_array(JourneyData.pool_draw_weights(entries, {"a": true, "b": true})).is_equal([2, 1])


# An entry with no video_path is treated as unplayed (kept), never matched against the played set.
func test_pool_draw_weights_empty_path_kept() -> void:
	var entries := [{"video_path": ""}, {"video_path": "b"}]
	assert_array(JourneyData.pool_draw_weights(entries, {"b": true})).is_equal([1, 0])


func test_pool_round_coercion_keeps_entries() -> void:
	var data: Dictionary = {
		"round_type": "pool",
		"pool_entries": [{"name": "A", "video_path": "a.mp4", "weight": 2}, {"name": "B"}],
	}
	var out: Dictionary = JourneyData.coerce_node_save_data("round", data)
	assert_str(str(out["round_type"])).is_equal("pool")
	assert_int((out["pool_entries"] as Array).size()).is_equal(2)
	assert_int(int((out["pool_entries"][0] as Dictionary)["weight"])).is_equal(2)
	assert_str(str((out["pool_entries"][1] as Dictionary)["name"])).is_equal("B")


func test_non_pool_round_drops_entries() -> void:
	# A normal round must not carry a pool_entries key (schema stays lean).
	var data: Dictionary = {"round_type": "normal", "pool_entries": [{"name": "stray"}]}
	var out: Dictionary = JourneyData.coerce_node_save_data("round", data)
	assert_bool(out.has("pool_entries")).is_false()


func test_pool_round_show_encounter_toggle() -> void:
	# Defaults on; an explicit off persists; non-pool rounds never carry the flag.
	var on: Dictionary = JourneyData.coerce_node_save_data("round", {"round_type": "pool"})
	assert_bool(bool(on["show_encounter"])).is_true()
	var off_data: Dictionary = {"round_type": "pool", "show_encounter": false}
	var off: Dictionary = JourneyData.coerce_node_save_data("round", off_data)
	assert_bool(bool(off["show_encounter"])).is_false()
	var normal: Dictionary = JourneyData.coerce_node_save_data(
		"round", {"round_type": "normal", "show_encounter": true}
	)
	assert_bool(normal.has("show_encounter")).is_false()


func test_pool_entry_paths_resolve_on_scan() -> void:
	# The scan side (JourneyGraph.resolve_paths) must make each entry's media
	# absolute, not just the round's own fields.
	var entry: Dictionary = {
		"name": "A",
		"video_path": "content/m_a.mp4",
		"funscript_path": "content/m_a.funscript",
		"boss_image": "content/m_a.png",
		"axis_scripts": {"L1": "content/m_a.L1.funscript"},
	}
	var graph: Dictionary = {
		"start": "n1",
		"nodes":
		{
			"n1":
			{"type": "round", "data": {"round_type": "pool", "pool_entries": [entry]}, "out": []}
		},
	}
	JourneyGraph.resolve_paths(graph, "/base")
	var e: Dictionary = graph["nodes"]["n1"]["data"]["pool_entries"][0]
	assert_str(str(e["video_path"])).is_equal("/base/content/m_a.mp4")
	assert_str(str(e["funscript_path"])).is_equal("/base/content/m_a.funscript")
	assert_str(str(e["boss_image"])).is_equal("/base/content/m_a.png")  # boss entry's intro image
	assert_str(str((e["axis_scripts"] as Dictionary)["L1"])).is_equal(
		"/base/content/m_a.L1.funscript"
	)


func test_weighted_pick_favors_heavy_entry() -> void:
	# weights [1,3]: r=0 → index 0; r in {1,2,3} → index 1 (the heavier entry).
	var weights: Array = JourneyData.pool_entry_weights([{"weight": 1}, {"weight": 3}])
	assert_int(ForkResolver.weighted_pick(weights, 0)).is_equal(0)
	assert_int(ForkResolver.weighted_pick(weights, 1)).is_equal(1)
	assert_int(ForkResolver.weighted_pick(weights, 3)).is_equal(1)


# ── Per-entry encounters ───────────────────────────────────────
# A pool entry can be a boss with its OWN authored encounter — the builder offers the same boss
# expander per entry, and JourneyData.boss_timelines has always claimed "its own, plus one per pool
# entry". Coercion dropped it: the entry dict was rebuilt field by field with no `timeline` among
# them, so an author's encounter was destroyed by the save that was meant to keep it.


func _entry_timeline() -> Dictionary:
	# Named, with an outcome flag — enough to be non-empty without depending on the event schema.
	return {"name": "The Duel", "won_flag": "beat_her", "damage_target": 40}


func test_coerce_pool_entry_keeps_its_own_encounter() -> void:
	var e: Dictionary = JourneyData.coerce_pool_entry(
		{"name": "Ogre", "round_type": "boss", "timeline": _entry_timeline()}
	)
	assert_bool(e.has("timeline")).is_true()
	assert_str(str((e["timeline"] as Dictionary)["won_flag"])).is_equal("beat_her")


# Canonicalized on the way through, exactly as a round's own timeline is, so a hand-edited or legacy
# entry lands in the same shape a freshly authored one does.
func test_coerce_pool_entry_normalizes_the_encounter() -> void:
	var e: Dictionary = JourneyData.coerce_pool_entry(
		{"round_type": "boss", "timeline": {"won_flag": "  beat_her  "}}
	)
	assert_str(str((e["timeline"] as Dictionary)["won_flag"])).is_equal("beat_her")


# An empty encounter is dropped rather than written — the rule the round-level timeline follows, so a
# journey.json doesn't carry a dead block per entry.
func test_coerce_pool_entry_drops_an_empty_encounter() -> void:
	(
		assert_bool(
			JourneyData.coerce_pool_entry({"round_type": "boss", "timeline": {}}).has("timeline")
		)
		. is_false()
	)


# A normal entry has no fight to author, so it never carries one even if the data holds a leftover
# from an entry that used to be a boss.
func test_a_normal_entry_carries_no_encounter() -> void:
	var e: Dictionary = JourneyData.coerce_pool_entry(
		{"round_type": "normal", "timeline": _entry_timeline()}
	)
	assert_bool(e.has("timeline")).is_false()


func test_a_malformed_entry_timeline_is_ignored_not_fatal() -> void:
	var e: Dictionary = JourneyData.coerce_pool_entry({"round_type": "boss", "timeline": "nope"})
	assert_bool(e.has("timeline")).is_false()


# The whole point of the fix: an entry's encounter survives the node save. This is the path a real
# save takes (coerce_node_save_data → pool_entries → coerce_pool_entry).
func test_an_entry_encounter_survives_the_node_round_trip() -> void:
	var saved: Dictionary = (
		JourneyData
		. coerce_node_save_data(
			"round",
			{
				"round_type": "pool",
				"pool_entries":
				[{"name": "Ogre", "round_type": "boss", "timeline": _entry_timeline()}],
			}
		)
	)
	var entry: Dictionary = (saved["pool_entries"] as Array)[0]
	assert_str(str((entry["timeline"] as Dictionary)["won_flag"])).is_equal("beat_her")


# What the audit and the flag pickers read. It always collected per-entry timelines; until the
# coercion carried them, that collection could only ever see an encounter the author had not yet
# saved — which is why a pool boss's outcome flag vanished from every list after a reload.
func test_boss_outcome_flags_include_a_pool_entrys_own() -> void:
	var data: Dictionary = {
		"round_type": "pool",
		"pool_entries":
		[
			{"round_type": "boss", "timeline": {"won_flag": "beat_ogre"}},
			{
				"round_type": "boss",
				"timeline": {"won_flag": "beat_troll", "lost_flag": "troll_won"}
			},
		],
	}
	var flags: Array = JourneyData.boss_outcome_flags(data)
	assert_array(flags).contains_exactly_in_any_order(["beat_ogre", "beat_troll", "troll_won"])


# ── An encounter's own effects ──


func test_an_effect_encounter_keeps_its_own_effect_round() -> void:
	var entry: Dictionary = (
		JourneyData
		. coerce_pool_entry(
			{
				"video_path": "a.mp4",
				"round_type": "effect",
				"effects": ["Toll"],
				"card_header": "AMBUSH",
				"show_border": true,
			}
		)
	)
	assert_str(str(entry["round_type"])).is_equal("effect")
	assert_array(entry["effects"]).is_equal(["Toll"])
	assert_str(str(entry["card_header"])).is_equal("AMBUSH")
	assert_bool(bool(entry["show_border"])).is_true()


func test_a_boss_encounter_keeps_its_forced_effects() -> void:
	var entry: Dictionary = JourneyData.coerce_pool_entry(
		{"video_path": "a.mp4", "round_type": "boss", "effects": ["Toll"]}
	)
	assert_array(entry["effects"]).is_equal(["Toll"])
	assert_bool(entry.has("card_header")).is_false()


func test_a_normal_encounter_carries_no_effects() -> void:
	var entry: Dictionary = JourneyData.coerce_pool_entry(
		{"video_path": "a.mp4", "effects": ["Toll"], "card_header": "LEFT OVER"}
	)
	assert_bool(entry.has("effects")).is_false()
	assert_bool(entry.has("card_header")).is_false()


# ── Replacement audio ──


func test_only_an_effect_round_or_a_boss_keeps_replacement_audio() -> void:
	for kept_by: String in ["effect", "boss"]:
		var kept: Dictionary = JourneyData.normalize_effect_round(
			{"round_type": kept_by, "replacement_audio": "voice.ogg"}
		)
		assert_str(str(kept["replacement_audio"])).is_equal("voice.ogg")
	var normal: Dictionary = JourneyData.normalize_effect_round(
		{"round_type": "normal", "replacement_audio": "voice.ogg"}
	)
	assert_str(str(normal["replacement_audio"])).is_empty()


func test_a_boss_encounter_keeps_its_replacement_audio() -> void:
	var entry: Dictionary = JourneyData.coerce_pool_entry(
		{"video_path": "a.mp4", "round_type": "boss", "replacement_audio": "voice.ogg"}
	)
	assert_str(str(entry["replacement_audio"])).is_equal("voice.ogg")


# ── Chances shown beside a WEIGHT (pool_entry_chances / chance_text) ──


func test_chances_follow_the_weights_and_sum_to_100() -> void:
	var chances: Array = JourneyData.pool_entry_chances([{"weight": 1}, {"weight": 3}])
	assert_float(float(chances[0])).is_equal_approx(25.0, 0.0001)
	assert_float(float(chances[1])).is_equal_approx(75.0, 0.0001)


func test_all_zero_weights_roll_every_entry_equally_as_the_runtime_does() -> void:
	# pool_entry_weights counts a weight below 1 as 1, so the draw is even, not stuck on one entry.
	var entries: Array = [{"weight": 0}, {"weight": 0}, {}, {"weight": -4}]
	var chances: Array = JourneyData.pool_entry_chances(entries)
	for chance: Variant in chances:
		assert_float(float(chance)).is_equal_approx(25.0, 0.0001)


func test_an_empty_pool_has_no_chances() -> void:
	assert_array(JourneyData.pool_entry_chances([])).is_empty()


func test_a_lone_entry_is_certain() -> void:
	assert_float(float(JourneyData.pool_entry_chances([{"weight": 7}])[0])).is_equal_approx(
		100.0, 0.0001
	)


func test_chance_text_rounds_and_never_reads_zero_for_a_real_chance() -> void:
	assert_str(JourneyData.chance_text(25.0)).is_equal("≈ 25%")
	assert_str(JourneyData.chance_text(33.3333)).is_equal("≈ 33%")
	assert_str(JourneyData.chance_text(66.6667)).is_equal("≈ 67%")
	assert_str(JourneyData.chance_text(100.0)).is_equal("≈ 100%")
	assert_str(JourneyData.chance_text(0.3)).is_equal("< 1%")


# ── The name the "ENCOUNTER!" card shows (authored_encounter_name) ──


func test_an_authored_encounter_name_is_shown() -> void:
	var entry: Dictionary = {"name": "The Warden", "video_path": "C:/clips/warden_take3.mp4"}
	assert_str(JourneyData.authored_encounter_name(entry)).is_equal("The Warden")


func test_an_unnamed_encounter_shows_nothing() -> void:
	assert_str(JourneyData.authored_encounter_name({"video_path": "C:/clips/a.mp4"})).is_empty()
	var blank: Dictionary = {"name": "   ", "video_path": "C:/clips/a.mp4"}
	assert_str(JourneyData.authored_encounter_name(blank)).is_empty()


func test_a_name_filled_in_from_the_file_is_not_an_authored_name() -> void:
	# What the builder writes when a video is dropped on an unnamed entry: the file's own name.
	var dropped: Dictionary = {"name": "Warden Take 3", "video_path": "C:/clips/Warden Take 3.mp4"}
	assert_str(JourneyData.authored_encounter_name(dropped)).is_empty()


func test_a_file_name_is_still_recognised_once_the_journey_is_saved() -> void:
	# Saving pools the video as content/<cleaned file name>__<fingerprint>.<ext>.
	var saved: Dictionary = {
		"name": "Warden Take 3", "video_path": "content/Warden_Take_3__0123456789abcdef.mp4"
	}
	assert_str(JourneyData.authored_encounter_name(saved)).is_empty()


func test_a_file_name_differing_only_in_case_is_not_an_authored_name() -> void:
	var entry: Dictionary = {"name": "warden", "video_path": "C:/clips/Warden.mp4"}
	assert_str(JourneyData.authored_encounter_name(entry)).is_empty()
