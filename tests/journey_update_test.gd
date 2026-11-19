extends GdUnitTestSuite

# JourneyUpdate: what an update package carries, how it is laid over an installed copy, when it is
# refused, and the record an installed copy keeps. The rules are plain functions; installed.json is a
# small file written here into a test folder.

const TEST_DIR := "user://test_journey_update"


func _folder(name: String) -> String:
	var folder_abs: String = ProjectSettings.globalize_path(TEST_DIR).path_join(name)
	DirAccess.make_dir_recursive_absolute(folder_abs)
	return folder_abs


func _file(name: String, size: int, content_hash: String) -> Dictionary:
	return {"Name": name, "Size": size, "Hash": content_hash}


func _names(files: Array) -> Array:
	var names: Array = []
	for file: Dictionary in files:
		names.append(file["Name"])
	return names


# An update manifest in parse_manifest's shape.
func _update(revision: int, update_from: int, pack: String = "full") -> Dictionary:
	return {"journey_id": "j_demo", "revision": revision, "update_from": update_from, "pack": pack}


func _installed(revision: int, packs: Array = ["full"], edited: bool = false) -> Dictionary:
	return {"JourneyId": "j_demo", "Revision": revision, "Packs": packs, "Edited": edited}


func after() -> void:
	JourneyData.delete_dir_recursive(TEST_DIR)


# ── What an update carries ───────────────────────────────────────────────────


# The builder renames every pooled file on every save, so an unchanged file comes back under a new name.
func test_a_file_that_only_changed_its_name_is_not_shipped() -> void:
	var older: Array = [_file("content/clip__aaaa.mp4", 900, "h_clip")]
	var newer: Array = [_file("content/clip__bbbb.mp4", 900, "h_clip")]
	assert_array(JourneyUpdate.files_to_ship(newer, [older])).is_empty()


func test_a_changed_file_and_a_new_file_are_shipped() -> void:
	var older: Array = [_file("a.funscript", 10, "h_old"), _file("clip.mp4", 900, "h_clip")]
	var newer: Array = [
		_file("a.funscript", 12, "h_new"),
		_file("clip.mp4", 900, "h_clip"),
		_file("b.png", 5, "h_b"),
	]
	assert_array(_names(JourneyUpdate.files_to_ship(newer, [older]))).contains_exactly_in_any_order(
		["a.funscript", "b.png"]
	)


# Same size, different bytes: still a different file.
func test_two_files_of_one_size_are_told_apart_by_hash() -> void:
	var older: Array = [_file("a.png", 10, "h_one")]
	var newer: Array = [_file("a.png", 10, "h_two")]
	assert_int(JourneyUpdate.files_to_ship(newer, [older]).size()).is_equal(1)


# A file revision 1 had, revision 2 dropped and revision 3 brings back: a player on 2 lacks it.
func test_a_file_is_shipped_unless_every_supported_revision_has_it() -> void:
	var first: Array = [_file("boss.png", 7, "h_boss"), _file("clip.mp4", 900, "h_clip")]
	var second: Array = [_file("clip.mp4", 900, "h_clip")]
	var third: Array = [_file("boss.png", 7, "h_boss"), _file("clip.mp4", 900, "h_clip")]
	assert_array(_names(JourneyUpdate.files_to_ship(third, [first, second]))).contains_exactly(
		["boss.png"]
	)


func test_everything_is_shipped_when_there_is_nothing_to_compare_with() -> void:
	var newer: Array = [_file("a.png", 10, "h_a")]
	assert_int(JourneyUpdate.files_to_ship(newer, []).size()).is_equal(1)


# A file whose hash could not be read matches nothing, so it is always shipped.
func test_a_file_with_no_hash_is_always_shipped() -> void:
	var older: Array = [_file("a.png", 10, "")]
	var newer: Array = [_file("a.png", 10, "")]
	assert_int(JourneyUpdate.files_to_ship(newer, [older]).size()).is_equal(1)
	assert_str(JourneyUpdate.content_key(_file("a.png", 10, ""))).is_equal("")


# ── Laying an update over an installed copy ──────────────────────────────────


func test_an_update_reuses_keeps_and_extracts() -> void:
	var installed_files: Array = [
		_file("content/clip__aaaa.mp4", 900, "h_clip"),
		_file("media/cover.png", 30, "h_cover"),
		_file("content/old__cccc.funscript", 10, "h_old"),
	]
	var new_files: Array = [
		_file("content/clip__bbbb.mp4", 900, "h_clip"),  # same bytes, new name
		_file("media/cover.png", 30, "h_cover"),  # untouched
		_file("content/new__dddd.funscript", 12, "h_new"),  # in the package
	]
	var plan: Dictionary = JourneyUpdate.plan_install(
		installed_files, new_files, ["journey.json", "content/new__dddd.funscript"]
	)
	assert_array(plan["extract"]).contains_exactly(["content/new__dddd.funscript"])
	assert_array(plan["missing"]).is_empty()
	(
		assert_array(plan["reuse"])
		. contains_exactly_in_any_order(
			[
				{"name": "content/clip__bbbb.mp4", "from": "content/clip__aaaa.mp4"},
				{"name": "media/cover.png", "from": "media/cover.png"},
			]
		)
	)


# Two map backdrops that swapped their bytes: each new name is filled from the OTHER old name.
func test_files_that_swapped_names_are_each_taken_from_the_other() -> void:
	var installed_files: Array = [
		_file("media/map_1.png", 5, "h_a"), _file("media/map_2.png", 6, "h_b")
	]
	var new_files: Array = [_file("media/map_1.png", 6, "h_b"), _file("media/map_2.png", 5, "h_a")]
	var plan: Dictionary = JourneyUpdate.plan_install(installed_files, new_files, ["journey.json"])
	(
		assert_array(plan["reuse"])
		. contains_exactly_in_any_order(
			[
				{"name": "media/map_1.png", "from": "media/map_2.png"},
				{"name": "media/map_2.png", "from": "media/map_1.png"},
			]
		)
	)


func test_a_file_that_is_nowhere_makes_the_update_impossible() -> void:
	var plan: Dictionary = JourneyUpdate.plan_install(
		[_file("a.png", 5, "h_a")], [_file("b.png", 6, "h_b")], ["journey.json"]
	)
	assert_array(plan["missing"]).contains_exactly(["b.png"])


func test_one_installed_file_can_fill_two_new_names() -> void:
	var plan: Dictionary = JourneyUpdate.plan_install(
		[_file("a.png", 5, "h_a")],
		[_file("b.png", 5, "h_a"), _file("c.png", 5, "h_a")],
		["journey.json"]
	)
	assert_int((plan["reuse"] as Array).size()).is_equal(2)
	assert_array(plan["missing"]).is_empty()


# Every listed name becomes a path inside the journey's folder, so one that could leave it is refused.
func test_a_listed_name_must_stay_inside_the_journeys_folder() -> void:
	assert_bool(JourneyUpdate.is_safe_name("content/clip__aaaa.mp4")).is_true()
	assert_bool(JourneyUpdate.is_safe_name("media/map_1.png")).is_true()
	for unsafe: String in ["", "../outside.png", "content/../../x", "/etc/x", "C:/x", "a\\b"]:
		assert_bool(JourneyUpdate.is_safe_name(unsafe)).is_false()
	# Characters Windows forbids in a file name, and control characters: no file this app wrote has one.
	for forbidden: String in [
		'a"b.png', "a|b.png", "a<b.png", "a>b.png", "a?b.png", "a*b.png", "a\nb"
	]:
		assert_bool(JourneyUpdate.is_safe_name(forbidden)).is_false()
	# Legal in a file name, so allowed; such a file is copied rather than linked.
	assert_bool(JourneyUpdate.is_safe_name("content/100% done & dusted!__aaaa.mp4")).is_true()


func test_a_path_with_a_command_line_character_is_copied_not_linked() -> void:
	(
		assert_bool(
			JourneyUpdate.is_plain_for_the_command_line("C:/journeys/a/content/clip (1).mp4")
		)
		. is_true()
	)
	for special: String in ["a%b", "a^b", "a&b", "a!b"]:
		assert_bool(JourneyUpdate.is_plain_for_the_command_line(special)).is_false()


func test_a_name_listed_twice_is_found_whatever_its_case() -> void:
	var files: Array = [
		_file("media/A.png", 1, "h"), _file("media/a.png", 2, "h2"), _file("b", 3, "h3")
	]
	assert_array(JourneyUpdate.repeated_names(files)).contains_exactly(["media/a.png"])
	assert_array(JourneyUpdate.repeated_names([_file("a", 1, "h"), _file("b", 1, "h")])).is_empty()


# An installed name that points outside the folder is never used as the source of a file.
func test_an_unsafe_installed_name_is_never_reused() -> void:
	var plan: Dictionary = JourneyUpdate.plan_install(
		[_file("../secret.png", 5, "h_a")], [_file("media/a.png", 5, "h_a")], ["journey.json"]
	)
	assert_array(plan["reuse"]).is_empty()
	assert_array(plan["missing"]).contains_exactly(["media/a.png"])


func test_the_size_of_what_an_update_writes() -> void:
	var files: Array = [_file("a", 10, "h"), _file("b", 20, "h2"), _file("c", 40, "h3")]
	assert_int(JourneyUpdate.size_of(files, ["a", "c"])).is_equal(50)


# ── A video pack, matched by content ─────────────────────────────────────────


# The journey is on revision 2, where its videos have new names; the video pack is revision 1's.
func test_a_video_pack_from_another_revision_fills_the_journey_by_content() -> void:
	var wanted: Array = [
		_file("content/a__2222.mp4", 900, "h_a"), _file("media/cover.png", 30, "h_c")
	]
	var pack: Array = [
		_file("content/a__1111.mp4", 900, "h_a"), _file("media/cover.png", 30, "h_c")
	]
	var plan: Dictionary = JourneyUpdate.plan_video_fill(wanted, pack, [])
	assert_array(plan["lacking"]).is_empty()
	(
		assert_array(plan["place"])
		. contains_exactly_in_any_order(
			[
				{"name": "content/a__2222.mp4", "from": "content/a__1111.mp4"},
				{"name": "media/cover.png", "from": "media/cover.png"},
			]
		)
	)


func test_a_video_the_journey_already_has_is_left_alone() -> void:
	var wanted: Array = [_file("a.mp4", 900, "h_a"), _file("b.mp4", 800, "h_b")]
	var pack: Array = [_file("a.mp4", 900, "h_a"), _file("b.mp4", 800, "h_b")]
	var plan: Dictionary = JourneyUpdate.plan_video_fill(wanted, pack, ["a.mp4"])
	assert_array(plan["place"]).contains_exactly([{"name": "b.mp4", "from": "b.mp4"}])
	assert_array(plan["lacking"]).is_empty()


# Revision 2 replaced one video. Revision 1's pack has the old one, which nothing uses any more.
func test_a_changed_video_is_lacking_and_an_unused_one_is_not_placed() -> void:
	var wanted: Array = [_file("kept.mp4", 900, "h_kept"), _file("new.mp4", 700, "h_new")]
	var pack: Array = [_file("kept.mp4", 900, "h_kept"), _file("old.mp4", 600, "h_old")]
	var plan: Dictionary = JourneyUpdate.plan_video_fill(wanted, pack, [])
	assert_array(plan["place"]).contains_exactly([{"name": "kept.mp4", "from": "kept.mp4"}])
	assert_array(plan["lacking"]).contains_exactly(["new.mp4"])


func test_files_are_picked_by_name_and_laid_over_a_list() -> void:
	var files: Array = [_file("a", 1, "h_a"), _file("b", 2, "h_b")]
	assert_array(_names(JourneyUpdate.files_named(files, ["b", "zzz"]))).contains_exactly(["b"])
	var merged: Array = JourneyUpdate.files_with(
		files, [_file("b", 9, "h_new"), _file("c", 3, "h_c")]
	)
	assert_array(_names(merged)).contains_exactly_in_any_order(["a", "b", "c"])
	assert_int(JourneyUpdate.size_of(merged, ["b"])).is_equal(9)  # the added "b" replaced the old one


# A scripts pack lists the scene videos it does not hold, and the installed copy remembers them.
func test_an_installed_scripts_pack_remembers_the_videos_it_needs() -> void:
	var manifest: Dictionary = {
		"JourneyId": "j_demo",
		"Revision": 2,
		"Files": [_file("a.funscript", 5, "h_a")],
		"VideoFiles": [_file("a.mp4", 900, "h_v")],
	}
	var installed: Dictionary = JourneyUpdate.build_installed(manifest, ["scripts"])
	assert_array(_names(installed["VideoFiles"])).contains_exactly(["a.mp4"])
	assert_array(_names(installed["Files"])).contains_exactly(["a.funscript"])
	# A self-contained install has none.
	(
		assert_array(JourneyUpdate.build_installed({"JourneyId": "j"}, ["full"])["VideoFiles"])
		. is_empty()
	)


# ── When an update is refused ────────────────────────────────────────────────


func test_an_update_applies_to_any_revision_from_its_start_up() -> void:
	var update: Dictionary = _update(5, 3)
	for revision: int in [3, 4]:
		(
			assert_bool(
				(
					JourneyUpdate
					. check_applies(JourneyUpdate.ORIGIN_INSTALLED, _installed(revision), update)["ok"]
				)
			)
			. is_true()
		)


func test_an_update_is_refused_for_a_copy_that_is_too_old_or_already_there() -> void:
	var update: Dictionary = _update(5, 3)
	var origin: String = JourneyUpdate.ORIGIN_INSTALLED
	assert_str(str(JourneyUpdate.check_applies(origin, _installed(2), update)["refused"])).is_equal(
		JourneyUpdate.REFUSED_TOO_OLD
	)
	assert_str(str(JourneyUpdate.check_applies(origin, _installed(5), update)["refused"])).is_equal(
		JourneyUpdate.REFUSED_UP_TO_DATE
	)
	assert_str(str(JourneyUpdate.check_applies(origin, _installed(6), update)["refused"])).is_equal(
		JourneyUpdate.REFUSED_UP_TO_DATE
	)
	# A copy installed before revisions existed reads as revision 0: always too old.
	assert_str(str(JourneyUpdate.check_applies(origin, _installed(0), update)["refused"])).is_equal(
		JourneyUpdate.REFUSED_TOO_OLD
	)


func test_an_update_never_touches_the_authors_own_journey() -> void:
	var verdict: Dictionary = JourneyUpdate.check_applies(
		JourneyUpdate.ORIGIN_MASTER, {}, _update(5, 3)
	)
	assert_str(str(verdict["refused"])).is_equal(JourneyUpdate.REFUSED_MASTER)


func test_an_update_is_refused_for_an_edited_copy_and_for_another_kind_of_install() -> void:
	var update: Dictionary = _update(5, 3)
	var origin: String = JourneyUpdate.ORIGIN_INSTALLED
	(
		assert_str(
			str(
				(
					JourneyUpdate
					. check_applies(origin, _installed(4, ["full"], true), update)["refused"]
				)
			)
		)
		. is_equal(JourneyUpdate.REFUSED_EDITED)
	)
	(
		assert_str(
			str(JourneyUpdate.check_applies(origin, _installed(4, ["scripts"]), update)["refused"])
		)
		. is_equal(JourneyUpdate.REFUSED_WRONG_PACK)
	)
	(
		assert_str(
			str(JourneyUpdate.check_applies(JourneyUpdate.ORIGIN_UNKNOWN, {}, update)["refused"])
		)
		. is_equal(JourneyUpdate.REFUSED_NOT_INSTALLED)
	)


func test_every_refusal_has_something_to_say() -> void:
	for reason: String in [
		JourneyUpdate.REFUSED_MASTER,
		JourneyUpdate.REFUSED_NOT_INSTALLED,
		JourneyUpdate.REFUSED_EDITED,
		JourneyUpdate.REFUSED_WRONG_PACK,
		JourneyUpdate.REFUSED_UP_TO_DATE,
		JourneyUpdate.REFUSED_TOO_OLD,
	]:
		assert_str(JourneyUpdate.refusal_message(reason, _update(5, 3))).is_not_empty()
	(
		assert_str(JourneyUpdate.refusal_message(JourneyUpdate.REFUSED_TOO_OLD, _update(5, 3)))
		. contains("revision 3")
	)


# ── Finding the copy an update is for ────────────────────────────────────────


# The author testing on one machine: their own journey, and an earlier release imported as a copy. The
# copy has a new id of its own, and is found by the id its installed.json remembers.
func test_an_update_goes_to_the_copy_not_to_the_authors_journey() -> void:
	var master: Dictionary = {
		"journey_id": "j_demo", "origin": JourneyUpdate.ORIGIN_MASTER, "installed": {}
	}
	var copy: Dictionary = {
		"journey_id": "j_copy", "origin": JourneyUpdate.ORIGIN_INSTALLED, "installed": _installed(3)
	}
	var found: Dictionary = JourneyUpdate.find_target([master, copy], _update(5, 3))
	assert_bool(found["ok"]).is_true()
	assert_str(str((found["journey"] as Dictionary)["journey_id"])).is_equal("j_copy")


func test_an_update_for_a_journey_that_is_not_installed_says_so() -> void:
	var other: Dictionary = {
		"journey_id": "j_other", "origin": JourneyUpdate.ORIGIN_INSTALLED, "installed": {}
	}
	var found: Dictionary = JourneyUpdate.find_target([other], _update(5, 3))
	assert_bool(found["ok"]).is_false()
	assert_str(str(found["refused"])).is_equal(JourneyUpdate.REFUSED_NOT_INSTALLED)


func test_an_update_that_fits_no_copy_reports_why() -> void:
	var master: Dictionary = {
		"journey_id": "j_demo", "origin": JourneyUpdate.ORIGIN_MASTER, "installed": {}
	}
	var found: Dictionary = JourneyUpdate.find_target([master], _update(5, 3))
	assert_str(str(found["refused"])).is_equal(JourneyUpdate.REFUSED_MASTER)


# ── installed.json ───────────────────────────────────────────────────────────


func test_an_install_records_the_packages_own_id_revision_and_files() -> void:
	var manifest: Dictionary = {
		"JourneyId": "j_demo", "Revision": 3.0, "Files": [_file("a.png", 5, "h_a")]
	}
	var installed: Dictionary = JourneyUpdate.build_installed(manifest, ["full"])
	assert_str(str(installed["JourneyId"])).is_equal("j_demo")
	assert_int(int(installed["Revision"])).is_equal(3)
	assert_array(installed["Packs"]).contains_exactly(["full"])
	assert_int((installed["Files"] as Array).size()).is_equal(1)
	assert_bool(installed["Edited"]).is_false()


func test_the_record_is_written_and_read_back() -> void:
	var folder_abs: String = _folder("installed_copy")
	assert_bool(JourneyUpdate.has_installed(folder_abs)).is_false()
	assert_bool(JourneyUpdate.read_installed(folder_abs).is_empty()).is_true()
	assert_bool(JourneyUpdate.write_installed(folder_abs, _installed(4))).is_true()
	assert_bool(JourneyUpdate.has_installed(folder_abs)).is_true()
	assert_int(JourneyRelease.revision_in(JourneyUpdate.read_installed(folder_abs))).is_equal(4)


func test_an_edited_copy_lists_no_files_and_leaves_the_original_record_alone() -> void:
	var installed: Dictionary = _installed(4)
	installed["Files"] = [_file("a.png", 5, "h_a")]
	var edited: Dictionary = JourneyUpdate.marked_edited(installed)
	assert_bool(edited["Edited"]).is_true()
	assert_array(edited["Files"]).is_empty()
	assert_int(int(edited["Revision"])).is_equal(4)
	assert_bool(installed["Edited"]).is_false()
	assert_int((installed["Files"] as Array).size()).is_equal(1)


# ── Making an edited installed copy one's own ────────────────────────────────


func _write_journey_json(folder_abs: String, journey: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(folder_abs.path_join("journey.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(journey, "\t"))
	file.close()


func _read_journey_json(folder_abs: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(folder_abs.path_join("journey.json")))


# An edited copy must never go out under a revision that is already out.
func test_a_claimed_copy_moves_past_every_revision_it_could_be_out_under() -> void:
	assert_int(JourneyUpdate.revision_after_claim(1, 1, 1)).is_equal(2)
	assert_int(JourneyUpdate.revision_after_claim(3, 3, 0)).is_equal(4)
	assert_int(JourneyUpdate.revision_after_claim(0, 0, 0)).is_equal(1)
	assert_int(JourneyUpdate.revision_after_claim(2, 2, 5)).is_equal(6)


# The author imported their own package over their journey, edited it, and exports again.
func test_claiming_a_copy_as_the_original_keeps_its_id_and_history() -> void:
	var folder_abs: String = _folder("claimed_as_original")
	_write_journey_json(
		folder_abs,
		{"JourneyId": "j_demo", "Revision": 1, "RevisionLabel": "1.0", "Name": "Demo", "Nodes": []}
	)
	JourneyUpdate.write_installed(folder_abs, _installed(1, ["full"], true))
	_release_as(folder_abs, 1, "full", [])
	assert_bool(JourneyUpdate.claim_as_the_original(folder_abs)).is_true()
	var journey: Dictionary = _read_journey_json(folder_abs)
	assert_str(str(journey["JourneyId"])).is_equal("j_demo")
	assert_int(JourneyRelease.revision_in(journey)).is_equal(2)
	assert_bool(journey.has("RevisionLabel")).is_false()
	assert_str(str(journey["Name"])).is_equal("Demo")
	assert_str(JourneyUpdate.origin_of(folder_abs, journey)).is_equal(JourneyUpdate.ORIGIN_MASTER)
	# Its release history stays, so an update can start from revision 1.
	assert_array(JourneyRelease.revisions_released_as(folder_abs, "full", 2)).contains_exactly([1])


func test_claiming_a_copy_as_a_new_journey_gives_it_an_id_and_a_clean_start() -> void:
	var folder_abs: String = _folder("claimed_as_new")
	_write_journey_json(
		folder_abs, {"JourneyId": "j_demo", "Revision": 4, "ResetRevision": 2, "Name": "Demo"}
	)
	JourneyUpdate.write_installed(folder_abs, _installed(4, ["full"], true))
	_release_as(folder_abs, 4, "full", [])
	assert_bool(JourneyUpdate.claim_as_a_new_journey(folder_abs, "j_mine")).is_true()
	var journey: Dictionary = _read_journey_json(folder_abs)
	assert_str(str(journey["JourneyId"])).is_equal("j_mine")
	assert_int(JourneyRelease.revision_in(journey)).is_equal(1)
	assert_bool(journey.has("ResetRevision")).is_false()
	assert_bool(JourneyUpdate.has_installed(folder_abs)).is_false()
	assert_array(JourneyRelease.released_revisions(folder_abs)).is_empty()
	assert_str(JourneyUpdate.origin_of(folder_abs, journey)).is_equal(JourneyUpdate.ORIGIN_MASTER)


func test_a_claim_changes_nothing_when_the_journey_cannot_be_read() -> void:
	var folder_abs: String = _folder("claim_nothing")
	JourneyUpdate.write_installed(folder_abs, _installed(1, ["full"], true))
	assert_bool(JourneyUpdate.claim_as_the_original(folder_abs)).is_false()
	assert_bool(JourneyUpdate.claim_as_a_new_journey(folder_abs, "j_mine")).is_false()
	assert_bool(JourneyUpdate.has_installed(folder_abs)).is_true()


# ── Whose folder it is ───────────────────────────────────────────────────────


func test_a_folder_with_an_installed_record_is_an_installed_copy() -> void:
	var folder_abs: String = _folder("origin_installed")
	JourneyUpdate.write_installed(folder_abs, _installed(2))
	assert_str(JourneyUpdate.origin_of(folder_abs, {"Revision": 2})).is_equal(
		JourneyUpdate.ORIGIN_INSTALLED
	)


func test_a_folder_with_a_revision_and_no_record_is_the_authors_own() -> void:
	assert_str(JourneyUpdate.origin_of(_folder("origin_master"), {"Revision": 1})).is_equal(
		JourneyUpdate.ORIGIN_MASTER
	)


# A journey from before revisions that was exported once has a release record and no revision of its own.
func test_a_folder_with_a_release_record_is_the_authors_own() -> void:
	var folder_abs: String = _folder("origin_released")
	var journey := {"JourneyId": "j_demo"}
	JourneyRelease.stamp_release(journey, 1, "", "")
	JourneyRelease.write_record(folder_abs, JourneyRelease.build_record(journey, "", []))
	assert_str(JourneyUpdate.origin_of(folder_abs, {})).is_equal(JourneyUpdate.ORIGIN_MASTER)


func test_a_folder_from_before_revisions_could_be_anyones() -> void:
	assert_str(JourneyUpdate.origin_of(_folder("origin_unknown"), {})).is_equal(
		JourneyUpdate.ORIGIN_UNKNOWN
	)


# ── Which earlier releases an update can start from ──────────────────────────


func _release_as(folder_abs: String, revision: int, pack: String, files: Array) -> void:
	var journey := {"JourneyId": "j_demo"}
	JourneyRelease.stamp_release(journey, revision, "", "")
	JourneyRelease.write_record(
		folder_abs,
		JourneyRelease.build_record(journey, "", [{"Pack": pack, "Locked": false, "Files": files}])
	)


func test_an_update_can_start_from_earlier_releases_of_the_same_kind_only() -> void:
	var folder_abs: String = _folder("released_three_times")
	_release_as(folder_abs, 1, "full", [])
	_release_as(folder_abs, 2, "scripts", [])
	_release_as(folder_abs, 3, "full", [])
	assert_array(JourneyRelease.revisions_released_as(folder_abs, "full", 3)).contains_exactly([1])
	assert_array(JourneyRelease.revisions_released_as(folder_abs, "full", 4)).contains_exactly(
		[1, 3]
	)
	assert_array(JourneyRelease.revisions_released_as(folder_abs, "full", 1)).is_empty()


func test_the_file_lists_of_the_supported_revisions_are_gathered() -> void:
	var folder_abs: String = _folder("listings")
	_release_as(folder_abs, 1, "full", [_file("a.png", 5, "h_a")])
	_release_as(folder_abs, 2, "full", [_file("b.png", 6, "h_b")])
	_release_as(folder_abs, 3, "full", [_file("c.png", 7, "h_c")])
	var listings: Array = JourneyRelease.listings_between(folder_abs, 2, 3, "full")
	assert_int(listings.size()).is_equal(2)
	assert_str(str(((listings[0] as Array)[0] as Dictionary)["Name"])).is_equal("b.png")
	# Starting from a revision that was never released that way cannot be planned.
	assert_array(JourneyRelease.listings_between(folder_abs, 4, 5, "full")).is_empty()
	assert_array(JourneyRelease.listings_between(folder_abs, 1, 3, "scripts")).is_empty()


func test_a_manifest_carries_what_an_update_needs() -> void:
	var manifest: Dictionary = (
		JourneyPackage
		. parse_manifest(
			{
				"PackageFormat": JourneyPackage.UPDATE_PACKAGE_FORMAT,
				"UpdateFrom": 3,
				"Files": [_file("a.png", 5, "h_a")],
			}
		)
	)
	assert_bool(manifest["ok"]).is_true()
	assert_int(int(manifest["update_from"])).is_equal(3)
	assert_int((manifest["files"] as Array).size()).is_equal(1)
	# A whole journey is not an update.
	assert_int(int(JourneyPackage.parse_manifest({"PackageFormat": 1})["update_from"])).is_equal(0)
