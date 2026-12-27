extends GdUnitTestSuite

# RenditionConverter: which of the two a rendition becomes, where the files of base and rendition go,
# and the journey data of a sequel and of a merged journey. Everything here is the saved shape of
# journey.json; no file is read or written.


func _node(id: String, type: String, leads_to: Array = [], data: Dictionary = {}) -> Dictionary:
	var out: Array = []
	for target: String in leads_to:
		out.append({"to": target})
	return {"id": id, "type": type, "data": data, "out": out}


# A base with a start, a fork with an open second choice, and two endings.
func _base() -> Dictionary:
	return {
		"Name": "Part One",
		"Author": "Ada",
		"Description": "The first part.",
		"JourneyId": "j_base",
		"MinVersion": "0.8.4",
		"Revision": 4,
		"RevisionLabel": "1.3",
		"Format": 2,
		"Start": "n_start",
		"Nodes":
		[
			_node("n_start", "round", ["n_fork"], {"name": "Opening", "setting": "set_hall"}),
			{
				"id": "n_fork",
				"type": "fork",
				"data": {},
				"out": [{"to": "n_end_a", "label": "Left"}, {"to": "", "label": "Right"}]
			},
			_node("n_end_a", "round", [], {"name": "Ending A"}),
			_node("n_end_b", "storyboard", [], {"name": "Ending B"}),
		],
		"Items":
		[
			{"Id": "itm_key", "Name": "House Key", "Image": ""},
			{"Id": "itm_coin", "Name": "Old Coin", "Image": "media/coin.png"},
		],
		"Characters":
		[
			{"Id": "chr_guard", "Name": "Guard", "Portraits": [{"Path": "media/guard.png"}]},
			{"Id": "chr_cook", "Name": "Cook", "Portraits": [{"Path": "media/cook.png"}]},
		],
		"Settings":
		[
			{"Id": "set_hall", "Name": "Hall", "Backgrounds": [{"Path": "media/hall.png"}]},
			{"Id": "set_yard", "Name": "Yard", "Backgrounds": [{"Path": "media/yard.png"}]},
		],
		"MiniGames": [{"id": "mg_vault", "name": "The Vault"}],
		"Counters": [{"Name": "trust", "Shown": true}, {"Name": "wounds", "Shown": false}],
		"Flags": [{"Name": "spared_the_guard"}],
		"MapBackdrops": [{"Image": "map_0.png"}],
		"Comments": [{"text": "base note"}],
		"Groups": [],
		"FinishNode": "",
		"AllowFinish": false,
		"Tags": ["story"],
	}


# A rendition that carries on from both endings, through one entry, and stays in itself.
func _sequel_rendition() -> Dictionary:
	return {
		"Type": "rendition",
		"Name": "Part Two",
		"Author": "Bea",
		"Description": "What happened next.",
		"JourneyId": "j_rend",
		"ParentId": "j_base",
		"MinVersion": "0.9.2",
		"Format": 2,
		"Start": "",
		"Nodes":
		[
			_node(
				"n_two_start",
				"storyboard",
				["n_two_end"],
				{"cast": ["chr_guard"], "game": "mg_vault"}
			),
			_node("n_two_end", "round", [], {"name": "The End", "video_path": "content/end.mp4"}),
		],
		"Anchors":
		[
			{"Anchor": "n_end_a", "Edge": {"to": "n_two_start"}},
			{"Anchor": "n_end_b", "Edge": {"to": "n_two_start"}},
		],
		"SlotFills": [],
		"Settings": [{"Id": "set_cellar", "Name": "Cellar", "Backgrounds": []}],
		"Characters": [],
		"Items": [{"Id": "itm_map", "Name": "Map", "Image": "media/map_item.png"}],
		"Counters": [{"Name": "fear", "Shown": true}],
		"Flags": [{"Name": "found_the_cellar"}],
		"ItemImages": [{"Item": "itm_key", "Path": "media/key.png"}],
		"MapBackdrops": [{"Image": "map_0.png"}],
		"Comments": [{"text": "rendition note"}],
		"Groups": [],
	}


func _ids(entries: Array, key: String = "Id") -> Array:
	var ids: Array = []
	for entry: Dictionary in entries:
		ids.append(entry[key])
	return ids


func _node_ids(journey: Dictionary) -> Array:
	return _ids(journey["Nodes"], "id")


func _file(name: String, size: int, content_hash: String) -> Dictionary:
	return {"Name": name, "Size": size, "Hash": content_hash}


# ── What is a rendition ──────────────────────────────────────────────────────


func test_is_rendition() -> void:
	assert_bool(JourneyRendition.is_rendition({"Type": "rendition"})).is_true()
	assert_bool(JourneyRendition.is_rendition({"Name": "A normal journey"})).is_false()
	assert_bool(JourneyRendition.is_rendition({})).is_false()


# ── Which of the two ─────────────────────────────────────────────────────────


func test_a_rendition_that_only_carries_on_from_endings_is_a_sequel() -> void:
	var fitted: Dictionary = RenditionConverter.fit(_base(), _sequel_rendition(), false)
	assert_str(str(fitted["fit"])).is_equal(RenditionConverter.FIT_SEQUEL)
	assert_str(str(fitted["entry"])).is_equal("n_two_start")


func test_a_rendition_built_on_a_rendition_is_merged() -> void:
	var fitted: Dictionary = RenditionConverter.fit(_base(), _sequel_rendition(), true)
	assert_str(str(fitted["fit"])).is_equal(RenditionConverter.FIT_MERGED)
	assert_str(str(fitted["why"])).is_equal(RenditionConverter.WHY_BUILT_ON_A_RENDITION)


func test_a_rendition_that_fills_a_forks_open_choice_is_merged() -> void:
	var rendition: Dictionary = _sequel_rendition()
	rendition["Anchors"] = [{"Anchor": "n_fork", "Edge": {"to": "n_two_start"}, "Slot": 1}]
	var fitted: Dictionary = RenditionConverter.fit(_base(), rendition, false)
	assert_str(str(fitted["why"])).is_equal(RenditionConverter.WHY_CHANGES_THE_BASE)


func test_a_rendition_that_branches_off_the_middle_of_the_base_is_merged() -> void:
	var rendition: Dictionary = _sequel_rendition()
	rendition["Anchors"] = [{"Anchor": "n_start", "Edge": {"to": "n_two_start"}}]
	var fitted: Dictionary = RenditionConverter.fit(_base(), rendition, false)
	assert_str(str(fitted["why"])).is_equal(RenditionConverter.WHY_CHANGES_THE_BASE)


func test_a_rendition_that_fills_a_slot_or_relinks_aftercare_is_merged() -> void:
	var filling: Dictionary = _sequel_rendition()
	filling["SlotFills"] = [{"Node": "n_start", "Field": "video_path", "Path": "content/v.mp4"}]
	var filled: Dictionary = RenditionConverter.fit(_base(), filling, false)
	assert_str(str(filled["fit"])).is_equal(RenditionConverter.FIT_MERGED)
	assert_str(str(filled["why"])).is_equal(RenditionConverter.WHY_CHANGES_THE_BASE)
	var relinking: Dictionary = _sequel_rendition()
	relinking["AftercareLinks"] = [{"Node": "n_start", "To": "n_two_end"}]
	var relinked: Dictionary = RenditionConverter.fit(_base(), relinking, false)
	assert_str(str(relinked["fit"])).is_equal(RenditionConverter.FIT_MERGED)
	assert_str(str(relinked["why"])).is_equal(RenditionConverter.WHY_CHANGES_THE_BASE)


func test_a_rendition_entered_at_two_places_is_merged() -> void:
	var rendition: Dictionary = _sequel_rendition()
	rendition["Anchors"][1] = {"Anchor": "n_end_b", "Edge": {"to": "n_two_end"}}
	var fitted: Dictionary = RenditionConverter.fit(_base(), rendition, false)
	assert_str(str(fitted["why"])).is_equal(RenditionConverter.WHY_SEVERAL_ENTRIES)


func test_a_rendition_that_leads_back_into_the_base_is_merged() -> void:
	var by_an_edge: Dictionary = _sequel_rendition()
	((by_an_edge["Nodes"][1] as Dictionary)["out"] as Array).append({"to": "n_start"})
	assert_str(str(RenditionConverter.fit(_base(), by_an_edge, false)["why"])).is_equal(
		RenditionConverter.WHY_LEADS_BACK
	)
	var by_its_aftercare: Dictionary = _sequel_rendition()
	(by_its_aftercare["Nodes"][1] as Dictionary)["aftercare"] = "n_end_b"
	assert_str(str(RenditionConverter.fit(_base(), by_its_aftercare, false)["why"])).is_equal(
		RenditionConverter.WHY_LEADS_BACK
	)
	# The base's own finish is a base node every round can lead to.
	var base_with_a_finish: Dictionary = _base()
	base_with_a_finish["FinishNode"] = "n_end_b"
	(
		assert_str(
			str(RenditionConverter.fit(base_with_a_finish, _sequel_rendition(), false)["why"])
		)
		. is_equal(RenditionConverter.WHY_BASE_FINISH)
	)


# An edge added to a fork is a new choice of that fork, with its own price and conditions.
func test_a_rendition_that_adds_a_choice_to_a_fork_is_merged() -> void:
	var base: Dictionary = _base()
	(base["Nodes"] as Array).append(
		{"id": "n_open_fork", "type": "fork", "data": {}, "out": [{"to": "", "label": "Open"}]}
	)
	var rendition: Dictionary = _sequel_rendition()
	rendition["Anchors"] = [{"Anchor": "n_open_fork", "Edge": {"to": "n_two_start", "cost": 5}}]
	var fitted: Dictionary = RenditionConverter.fit(base, rendition, false)
	assert_str(str(fitted["why"])).is_equal(RenditionConverter.WHY_CHANGES_THE_BASE)


func test_a_loop_that_goes_back_into_the_base_is_merged() -> void:
	var rendition: Dictionary = _sequel_rendition()
	(rendition["Nodes"][1]["data"] as Dictionary)["loop_to"] = "n_start"
	assert_str(str(RenditionConverter.fit(_base(), rendition, false)["why"])).is_equal(
		RenditionConverter.WHY_LEADS_BACK
	)
	(rendition["Nodes"][1]["data"] as Dictionary)["loop_to"] = "n_two_start"
	assert_str(str(RenditionConverter.fit(_base(), rendition, false)["fit"])).is_equal(
		RenditionConverter.FIT_SEQUEL
	)


func test_deciding_changes_neither_the_base_nor_the_rendition() -> void:
	var base: Dictionary = _base()
	var rendition: Dictionary = _sequel_rendition()
	RenditionConverter.fit(base, rendition, false)
	assert_that(base).is_equal(_base())
	assert_that(rendition).is_equal(_sequel_rendition())


func test_both_outcomes_are_described_to_the_player() -> void:
	assert_str(RenditionConverter.describe({"fit": RenditionConverter.FIT_SEQUEL})).contains(
		"sequel"
	)
	(
		assert_str(
			RenditionConverter.describe(
				{"fit": RenditionConverter.FIT_MERGED, "why": RenditionConverter.WHY_LEADS_BACK}
			)
		)
		. contains("leads back into the base")
	)


# ── Files ────────────────────────────────────────────────────────────────────


func test_files_keep_their_names_when_nothing_clashes() -> void:
	var plan: Dictionary = RenditionConverter.plan_files(
		[[_file("content/a.mp4", 10, "a")], [_file("content/b.mp4", 20, "b")]]
	)
	assert_int((plan["copies"] as Array).size()).is_equal(2)
	assert_that(plan["renames"]).is_equal([{}, {}])
	assert_that(plan["copies"][1]).is_equal(
		{"layer": 1, "from": "content/b.mp4", "to": "content/b.mp4"}
	)


func test_the_same_file_in_both_is_copied_once() -> void:
	var plan: Dictionary = RenditionConverter.plan_files(
		[[_file("content/a.mp4", 10, "a")], [_file("content/a.mp4", 10, "a")]]
	)
	assert_int((plan["copies"] as Array).size()).is_equal(1)
	assert_that(plan["renames"][1]).is_equal({})


func test_a_different_file_of_the_same_name_is_renamed() -> void:
	var plan: Dictionary = (
		RenditionConverter
		. plan_files(
			[
				[_file("media/map_0.png", 10, "base-map")],
				[_file("media/map_0.png", 12, "rendition-map")],
				[_file("media/map_0.png", 14, "third-map")],
			]
		)
	)
	assert_that(plan["renames"][1]).is_equal({"media/map_0.png": "media/map_0~2.png"})
	assert_that(plan["renames"][2]).is_equal({"media/map_0.png": "media/map_0~3.png"})
	var destinations: Array = []
	for copy: Dictionary in plan["copies"]:
		destinations.append(copy["to"])
	assert_array(destinations).contains_exactly(
		["media/map_0.png", "media/map_0~2.png", "media/map_0~3.png"]
	)


func test_the_newest_cover_replaces_the_others_whatever_their_format() -> void:
	var plan: Dictionary = (
		RenditionConverter
		. plan_files(
			[
				[_file("media/cover.png", 10, "base-cover"), _file("content/a.mp4", 5, "a")],
				[_file("media/cover.jpg", 12, "rendition-cover")],
			]
		)
	)
	var destinations: Array = []
	for copy: Dictionary in plan["copies"]:
		destinations.append(copy["to"])
	assert_array(destinations).contains_exactly(["content/a.mp4", "media/cover.jpg"])
	assert_that(plan["renames"][1]).is_equal({})


func test_a_cover_is_one_whatever_its_letter_case() -> void:
	var plan: Dictionary = RenditionConverter.plan_files(
		[[_file("media/Cover.PNG", 10, "base-cover")], [_file("media/cover.jpg", 12, "rend-cover")]]
	)
	assert_int((plan["copies"] as Array).size()).is_equal(1)
	assert_str(str(plan["copies"][0]["to"])).is_equal("media/cover.jpg")


func test_journey_data_is_re_pointed_at_renamed_files() -> void:
	var rendition: Dictionary = _sequel_rendition()
	var renames: Dictionary = {
		"content/end.mp4": "content/end~2.mp4", "media/map_0.png": "media/map_0~2.png"
	}
	var moved: Dictionary = RenditionConverter.remapped(rendition, renames)
	assert_str(str(moved["Nodes"][1]["data"]["video_path"])).is_equal("content/end~2.mp4")
	# A map backdrop names its picture without the folder.
	assert_str(str(moved["MapBackdrops"][0]["Image"])).is_equal("map_0~2.png")
	# Text that only contains a name is left alone, and so is the data it was made from.
	assert_str(str(moved["Description"])).is_equal("What happened next.")
	assert_that(rendition).is_equal(_sequel_rendition())
	assert_that(RenditionConverter.remapped(rendition, {})).is_equal(rendition)


# ── A sequel ─────────────────────────────────────────────────────────────────


func test_a_sequel_is_the_renditions_own_nodes_starting_at_its_entry() -> void:
	var sequel: Dictionary = RenditionConverter.sequel_journey(
		_base(), _sequel_rendition(), "n_two_start", "j_new"
	)
	assert_array(_node_ids(sequel)).contains_exactly(["n_two_start", "n_two_end"])
	assert_str(str(sequel["Start"])).is_equal("n_two_start")
	assert_str(str(sequel["Name"])).is_equal("Part Two")
	assert_str(str(sequel["Author"])).is_equal("Bea")
	assert_str(str(sequel["JourneyId"])).is_equal("j_new")
	# The base's journey-wide settings carry over.
	assert_array(sequel["Tags"]).is_equal(["story"])


func test_a_sequel_continues_the_base_with_every_kind_of_carry_over() -> void:
	var sequel: Dictionary = RenditionConverter.sequel_journey(
		_base(), _sequel_rendition(), "n_two_start", "j_new"
	)
	var link: Dictionary = JourneySequel.parse_link(sequel)
	assert_str(str(link["id"])).is_equal("j_base")
	assert_str(str(link["name"])).is_equal("Part One")
	assert_array(link["carry_over"]).is_equal(JourneySequel.CARRY_KINDS)


func test_a_sequel_takes_all_items_counters_and_flags_so_they_can_arrive() -> void:
	var sequel: Dictionary = RenditionConverter.sequel_journey(
		_base(), _sequel_rendition(), "n_two_start", "j_new"
	)
	assert_array(_ids(sequel["Items"])).contains_exactly(["itm_key", "itm_coin", "itm_map"])
	assert_array(_ids(sequel["Counters"], "Name")).contains_exactly(["trust", "wounds", "fear"])
	assert_array(_ids(sequel["Flags"], "Name")).contains_exactly(
		["spared_the_guard", "found_the_cellar"]
	)
	assert_array(sequel["ShownCounters"]).contains_exactly(["trust", "fear"])
	# The rendition gave a base item with no picture one of its own.
	assert_str(str(sequel["Items"][0]["Image"])).is_equal("media/key.png")
	assert_str(str(sequel["Items"][1]["Image"])).is_equal("media/coin.png")


func test_a_sequel_takes_only_the_places_cast_and_games_it_uses() -> void:
	var sequel: Dictionary = RenditionConverter.sequel_journey(
		_base(), _sequel_rendition(), "n_two_start", "j_new"
	)
	# Its own place always; of the base's, none: no sequel node is set anywhere of the base's.
	assert_array(_ids(sequel["Settings"])).contains_exactly(["set_cellar"])
	# The guard is in its cast; the cook is not.
	assert_array(_ids(sequel["Characters"])).contains_exactly(["chr_guard"])
	assert_array(_ids(sequel["MiniGames"], "id")).contains_exactly(["mg_vault"])


# The guard's portrait is drawn in the yard, so taking the guard takes the yard.
func test_what_a_taken_entry_mentions_is_taken_too() -> void:
	var base: Dictionary = _base()
	(base["Characters"][0] as Dictionary)["Home"] = "set_yard"
	var sequel: Dictionary = RenditionConverter.sequel_journey(
		base, _sequel_rendition(), "n_two_start", "j_new"
	)
	assert_array(_ids(sequel["Settings"])).contains_exactly_in_any_order(["set_cellar", "set_yard"])


func test_a_sequel_has_nothing_of_the_bases_nodes_history_or_overlay() -> void:
	var base: Dictionary = _base()
	base["FinishNode"] = "n_end_b"
	base["AllowFinish"] = true
	base["Redirects"] = {"n_start": "n_end_a"}
	var sequel: Dictionary = RenditionConverter.sequel_journey(
		base, _sequel_rendition(), "n_two_start", "j_new"
	)
	assert_str(str(sequel["FinishNode"])).is_equal("")
	assert_bool(sequel["AllowFinish"]).is_false()
	assert_bool(sequel.has("Redirects")).is_false()
	assert_int(int(sequel["Revision"])).is_equal(1)
	for key: String in ["RevisionLabel", "Type", "ParentId", "Anchors", "SlotFills", "ItemImages"]:
		assert_bool(sequel.has(key)).is_false()
	# Its own map art and notes, not the base's.
	assert_int((sequel["MapBackdrops"] as Array).size()).is_equal(1)
	assert_str(str(sequel["Comments"][0]["text"])).is_equal("rendition note")
	# It needs the newer of the two builds.
	assert_str(str(sequel["MinVersion"])).is_equal("0.9.2")


# A finished run's flags and counters arrive in a sequel only where the sequel declares them, and a
# journey may use names it never declared.
func test_a_sequel_declares_every_flag_and_counter_either_part_uses() -> void:
	var base: Dictionary = _base()
	(base["Nodes"][0]["data"] as Dictionary)["set_flags"] = ["met_the_cook"]
	(base["Nodes"][0]["data"] as Dictionary)["set_counters"] = {"grit": 2}
	var rendition: Dictionary = _sequel_rendition()
	(rendition["Nodes"][1]["data"] as Dictionary)["cond_counter"] = "nerve"
	var sequel: Dictionary = RenditionConverter.sequel_journey(
		base, rendition, "n_two_start", "j_new"
	)
	assert_array(_ids(sequel["Flags"], "Name")).contains(["met_the_cook", "spared_the_guard"])
	assert_array(_ids(sequel["Counters"], "Name")).contains(["grit", "nerve", "trust"])
	# A counter nobody declared stays unbounded and unseen, as it behaved.
	for counter: Dictionary in sequel["Counters"]:
		if counter["Name"] == "grit":
			assert_bool(bool(counter["HasMin"])).is_false()
			assert_bool(bool(counter["HasMax"])).is_false()
			assert_bool(bool(counter["Shown"])).is_false()
	# A declared counter keeps its own declaration.
	assert_bool(bool(sequel["Counters"][0]["Shown"])).is_true()


func test_where_both_have_a_place_of_one_id_the_bases_is_kept() -> void:
	var rendition: Dictionary = _sequel_rendition()
	(rendition["Nodes"][0]["data"] as Dictionary)["setting"] = "set_hall"
	(rendition["Settings"] as Array).append({"Id": "set_hall", "Name": "A Different Hall"})
	var sequel: Dictionary = RenditionConverter.sequel_journey(
		_base(), rendition, "n_two_start", "j_new"
	)
	for setting: Dictionary in sequel["Settings"]:
		if setting["Id"] == "set_hall":
			assert_str(str(setting["Name"])).is_equal("Hall")
	assert_array(_ids(sequel["Settings"])).contains_exactly_in_any_order(["set_hall", "set_cellar"])


func _copy(to: String) -> Dictionary:
	return {"layer": 0, "from": to, "to": to}


# A sequel takes the files its data names anywhere, not only the ones a package export sorts into roles.
func test_a_sequel_keeps_every_file_its_data_names() -> void:
	var journey: Dictionary = {
		"Nodes":
		[
			{
				"id": "n_boss",
				"type": "round",
				"data":
				{
					"funscript_path": "content/boss.funscript",
					"timeline":
					{"events": [{"image": "media/taunt.png", "clip": "content/taunt.ogg"}]},
				},
				"out": [],
			}
		],
		"Items": [{"Id": "itm_over", "Scripts": {"Main": "content/override.funscript"}}],
		"Settings":
		[
			{
				"Id": "set_hall",
				"Backgrounds": [{"Path": "media/hall.png"}],
				"Bgm": "content/hall.ogg"
			}
		],
		"Bgm": ["content/score.ogg"],
		"MapBackdrops": [{"Image": "map_0.png"}],
	}
	var copies: Array = []
	for name: String in [
		"content/boss.funscript",
		"content/boss.alpha.funscript",
		"content/boss_estim.funscript",
		"content/bossy.funscript",
		"media/taunt.png",
		"content/taunt.ogg",
		"content/override.funscript",
		"media/hall.png",
		"content/hall.ogg",
		"content/score.ogg",
		"media/map_0.png",
		"media/Cover.JPG",
		"content/unused.mp4",
		"media/unused.png",
	]:
		copies.append(_copy(name))
	var kept: Array = []
	for copy: Dictionary in RenditionConverter.copies_a_journey_names(copies, journey):
		kept.append(copy["to"])
	(
		assert_array(kept)
		. contains_exactly(
			[
				"content/boss.funscript",
				"content/boss.alpha.funscript",
				"content/boss_estim.funscript",
				"media/taunt.png",
				"content/taunt.ogg",
				"content/override.funscript",
				"media/hall.png",
				"content/hall.ogg",
				"content/score.ogg",
				"media/map_0.png",
				"media/Cover.JPG",
			]
		)
	)


# ── A merged journey ─────────────────────────────────────────────────────────


func test_a_merged_journey_is_the_base_with_the_rendition_attached() -> void:
	var merged: Dictionary = RenditionConverter.merged_journey(
		_base(), [_sequel_rendition()], "j_new"
	)
	assert_bool(merged["ok"]).is_true()
	var journey: Dictionary = merged["journey_data"]
	assert_array(_node_ids(journey)).contains_exactly(
		["n_start", "n_fork", "n_end_a", "n_end_b", "n_two_start", "n_two_end"]
	)
	assert_str(str(journey["Start"])).is_equal("n_start")
	# Both endings now lead on into the rendition.
	assert_str(str(journey["Nodes"][2]["out"][0]["to"])).is_equal("n_two_start")
	assert_str(str(journey["Nodes"][3]["out"][0]["to"])).is_equal("n_two_start")
	assert_str(str(journey["Name"])).is_equal("Part One — Part Two")
	assert_str(str(journey["Author"])).is_equal("Ada")
	assert_str(str(journey["Description"])).is_equal("What happened next.")


func test_a_merged_journey_has_everything_of_both_and_is_a_journey_of_its_own() -> void:
	var journey: Dictionary = (
		RenditionConverter.merged_journey(_base(), [_sequel_rendition()], "j_new")["journey_data"]
	)
	assert_array(_ids(journey["Settings"])).contains_exactly(["set_hall", "set_yard", "set_cellar"])
	assert_array(_ids(journey["Characters"])).contains_exactly(["chr_guard", "chr_cook"])
	assert_array(_ids(journey["Items"])).contains_exactly(["itm_key", "itm_coin", "itm_map"])
	assert_str(str(journey["Items"][0]["Image"])).is_equal("media/key.png")
	assert_int((journey["MapBackdrops"] as Array).size()).is_equal(2)
	assert_int((journey["Comments"] as Array).size()).is_equal(2)
	assert_str(str(journey["JourneyId"])).is_equal("j_new")
	assert_int(int(journey["Revision"])).is_equal(1)
	assert_str(str(journey["MinVersion"])).is_equal("0.9.2")
	for key: String in ["RevisionLabel", "Type", "ParentId", "Anchors", "ContinuesFrom"]:
		assert_bool(journey.has(key)).is_false()


func test_a_fork_choice_the_base_left_open_is_filled_in_place() -> void:
	var rendition: Dictionary = _sequel_rendition()
	rendition["Anchors"] = [{"Anchor": "n_fork", "Edge": {"to": "n_two_start"}, "Slot": 1}]
	var journey: Dictionary = (
		RenditionConverter.merged_journey(_base(), [rendition], "j_new")["journey_data"]
	)
	var fork_choices: Array = journey["Nodes"][1]["out"]
	assert_int(fork_choices.size()).is_equal(2)
	assert_str(str(fork_choices[1]["to"])).is_equal("n_two_start")
	# The base keeps the choice's own label.
	assert_str(str(fork_choices[1]["label"])).is_equal("Right")


func test_a_rendition_built_on_a_rendition_is_merged_with_the_whole_chain() -> void:
	var third: Dictionary = {
		"Type": "rendition",
		"Name": "Part Three",
		"JourneyId": "j_third",
		"ParentId": "j_rend",
		"Format": 2,
		"Start": "",
		"Nodes": [_node("n_three", "round", [], {"name": "Epilogue"})],
		"Anchors": [{"Anchor": "n_two_end", "Edge": {"to": "n_three"}}],
	}
	var merged: Dictionary = RenditionConverter.merged_journey(
		_base(), [_sequel_rendition(), third], "j_new"
	)
	assert_bool(merged["ok"]).is_true()
	var journey: Dictionary = merged["journey_data"]
	assert_array(_node_ids(journey)).contains(["n_two_end", "n_three"])
	assert_str(str(journey["Name"])).is_equal("Part One — Part Two — Part Three")


# A rendition built on another may carry copies of the one below's anchors (RENDITION_SERIES_DESIGN.md
# 5.1): each is applied once, so a choice is not doubled. An anchor of its own is still added.
func test_an_anchor_a_lower_layer_already_applied_is_not_applied_again() -> void:
	var first: Dictionary = _sequel_rendition()
	first["Anchors"] = [
		{"Anchor": "n_fork", "Edge": {"to": "n_two_start", "name": "Supporter branch"}},
		{"Anchor": "n_end_a", "Edge": {"to": "n_two_start"}},
	]
	var second: Dictionary = {
		"Type": "rendition",
		"Name": "Part Three",
		"JourneyId": "j_third",
		"ParentId": "j_rend",
		"Format": 2,
		"Start": "",
		"Nodes": [_node("n_three", "round", [], {"name": "Epilogue"})],
		"Anchors":
		[
			# Copies of the first rendition's anchors.
			{"Anchor": "n_fork", "Edge": {"to": "n_two_start", "name": "Supporter branch"}},
			{"Anchor": "n_end_a", "Edge": {"to": "n_two_start"}},
			# The same node and target under another choice name is a choice of its own.
			{"Anchor": "n_fork", "Edge": {"to": "n_two_start", "name": "Another way"}},
			{"Anchor": "n_two_end", "Edge": {"to": "n_three"}},
		],
	}
	var merged: Dictionary = RenditionConverter.merged_journey(_base(), [first, second], "j_new")
	assert_bool(merged["ok"]).is_true()
	var nodes_by_id: Dictionary = {}
	for node: Dictionary in merged["journey_data"]["Nodes"]:
		nodes_by_id[str(node["id"])] = node
	# The base's two choices, the first rendition's one, and the second's own one: four, not five.
	var fork_names: Array = []
	for edge: Dictionary in nodes_by_id["n_fork"]["out"]:
		fork_names.append(str(edge.get("name", "")))
	assert_array(fork_names).is_equal(["", "", "Supporter branch", "Another way"])
	assert_int((nodes_by_id["n_end_a"]["out"] as Array).size()).is_equal(1)
	assert_str(str(nodes_by_id["n_two_end"]["out"][0]["to"])).is_equal("n_three")


func test_what_makes_two_anchors_the_same() -> void:
	var anchor: Dictionary = {"anchor": "n_fork", "edge": {"to": "n_x", "name": "Go"}}
	var copy: Dictionary = {"anchor": "n_fork", "edge": {"to": "n_x", "name": "Go", "price": 0}}
	assert_str(RenditionConverter.anchor_key(copy)).is_equal(RenditionConverter.anchor_key(anchor))
	for other: Dictionary in [
		{"anchor": "n_other", "edge": {"to": "n_x", "name": "Go"}},
		{"anchor": "n_fork", "edge": {"to": "n_y", "name": "Go"}},
		{"anchor": "n_fork", "edge": {"to": "n_x", "name": "Stay"}},
		{"anchor": "n_fork", "edge": {"to": "n_x", "name": "Go"}, "slot": 1},
	]:
		assert_str(RenditionConverter.anchor_key(other)).is_not_equal(
			RenditionConverter.anchor_key(anchor)
		)


func test_a_rendition_that_no_longer_fits_the_base_is_refused() -> void:
	var rendition: Dictionary = _sequel_rendition()
	rendition["Anchors"] = [{"Anchor": "n_gone", "Edge": {"to": "n_two_start"}}]
	var merged: Dictionary = RenditionConverter.merged_journey(_base(), [rendition], "j_new")
	assert_bool(merged["ok"]).is_false()
	assert_str(str(merged["error"])).contains("doesn't fit")
	assert_bool((merged["journey_data"] as Dictionary).is_empty()).is_true()


func test_merging_changes_neither_the_base_nor_the_rendition() -> void:
	var base: Dictionary = _base()
	var rendition: Dictionary = _sequel_rendition()
	RenditionConverter.merged_journey(base, [rendition], "j_new")
	RenditionConverter.sequel_journey(base, rendition, "n_two_start", "j_other")
	assert_that(base).is_equal(_base())
	assert_that(rendition).is_equal(_sequel_rendition())


# A base saved before counters were declared lists only the names the player sees.
func test_a_base_with_no_counter_declarations_keeps_its_shown_counters() -> void:
	var base: Dictionary = _base()
	base.erase("Counters")
	base["ShownCounters"] = ["trust"]
	var journey: Dictionary = (
		RenditionConverter.merged_journey(base, [_sequel_rendition()], "j_new")["journey_data"]
	)
	assert_array(_ids(journey["Counters"], "Name")).contains_exactly(["trust", "fear"])
	assert_array(journey["ShownCounters"]).contains_exactly(["trust", "fear"])


func test_a_rendition_named_after_its_base_keeps_just_its_own_name() -> void:
	var rendition: Dictionary = _sequel_rendition()
	rendition["Name"] = "Part One — extract"
	var journey: Dictionary = (
		RenditionConverter.merged_journey(_base(), [rendition], "j_new")["journey_data"]
	)
	assert_str(str(journey["Name"])).is_equal("Part One — extract")


# ── The lock of the result ───────────────────────────────────────────────────


func _sealed(password_record: Dictionary = {}) -> Dictionary:
	var journey: Dictionary = {"Name": "Sealed"}
	JourneySeal.mark_sealed(journey, password_record)
	return journey


func test_nothing_locked_gives_an_unlocked_result() -> void:
	var lock: Dictionary = RenditionConverter.lock_of_the_result([{"Name": "a"}, {"Name": "b"}])
	assert_bool(lock["locked"]).is_false()
	assert_bool(lock["sealed"]).is_false()


func test_a_flag_locked_part_gives_a_flag_locked_result() -> void:
	var lock: Dictionary = RenditionConverter.lock_of_the_result(
		[{"Name": "a"}, {"Name": "b", "Locked": true}]
	)
	assert_bool(lock["locked"]).is_true()
	assert_bool(lock["sealed"]).is_false()
	assert_bool((lock["password"] as Dictionary).is_empty()).is_true()


func test_a_sealed_part_gives_a_sealed_result() -> void:
	var password: Dictionary = {"Salt": "aa", "Hash": "bb", "Rounds": 1}
	var lock: Dictionary = RenditionConverter.lock_of_the_result([_sealed(password), {"Name": "b"}])
	assert_bool(lock["sealed"]).is_true()
	# The only locked part's password unlocks the result.
	assert_str(str(lock["password"]["Salt"])).is_equal("aa")


func test_one_authors_password_never_opens_anothers_content() -> void:
	var password: Dictionary = {"Salt": "aa", "Hash": "bb", "Rounds": 1}
	var other: Dictionary = {"Salt": "cc", "Hash": "dd", "Rounds": 1}
	for parts: Array in [
		[_sealed(password), _sealed(other)],
		[_sealed(password), _sealed()],
		[_sealed(password), {"Name": "flag-locked", "Locked": true}],
	]:
		var lock: Dictionary = RenditionConverter.lock_of_the_result(parts)
		assert_bool(lock["sealed"]).is_true()
		assert_bool((lock["password"] as Dictionary).is_empty()).is_true()
	# Both sealed with the same password: it opens the result.
	var same: Dictionary = RenditionConverter.lock_of_the_result(
		[_sealed(password), _sealed(password.duplicate())]
	)
	assert_str(str(same["password"]["Salt"])).is_equal("aa")
