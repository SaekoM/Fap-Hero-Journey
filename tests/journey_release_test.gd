extends GdUnitTestSuite

# JourneyRelease: a journey's revision and the record kept of each release. The rules are plain
# functions; the records are small files in the journey's own folder, written here into a test folder.

const TEST_DIR := "user://test_journey_release"


func _folder(name: String) -> String:
	var folder_abs: String = ProjectSettings.globalize_path(TEST_DIR).path_join(name)
	DirAccess.make_dir_recursive_absolute(folder_abs)
	return folder_abs


func _release(folder_abs: String, revision: int, label: String = "", packs: Array = []) -> void:
	var journey := {"JourneyId": "j_demo"}
	JourneyRelease.stamp_release(journey, revision, label, "")
	var packages: Array = []
	for pack: String in packs:
		packages.append({"Pack": pack, "Locked": false, "Files": []})
	JourneyRelease.write_record(
		folder_abs, JourneyRelease.build_record(journey, "2026-11-18T00:00:00", packages)
	)


func after() -> void:
	JourneyData.delete_dir_recursive(TEST_DIR)


# ── The revision a save writes ───────────────────────────────────────────────


func test_a_new_journey_is_revision_one() -> void:
	assert_int(JourneyRelease.revision_for_next_save(JourneyRelease.NO_REVISION, 0)).is_equal(1)


func test_a_journey_keeps_its_revision_until_it_is_released() -> void:
	assert_int(JourneyRelease.revision_for_next_save(1, 0)).is_equal(1)
	assert_int(JourneyRelease.revision_for_next_save(3, 2)).is_equal(3)


func test_the_first_save_after_a_release_moves_on() -> void:
	assert_int(JourneyRelease.revision_for_next_save(1, 1)).is_equal(2)
	assert_int(JourneyRelease.revision_for_next_save(3, 3)).is_equal(4)


# A journey from before revisions is given revision 1 by its first export, in the package only. Its own
# journey.json still says nothing, and the next save must not write revision 1 a second time.
func test_a_save_never_reuses_a_revision_only_an_export_gave() -> void:
	assert_int(JourneyRelease.revision_for_next_save(JourneyRelease.NO_REVISION, 1)).is_equal(2)


# ── The revision an export releases ──────────────────────────────────────────


func test_an_export_releases_the_saved_revision() -> void:
	assert_int(JourneyRelease.revision_to_release(2, 1)).is_equal(2)


func test_a_journey_from_before_revisions_is_released_as_revision_one() -> void:
	assert_int(JourneyRelease.revision_to_release(JourneyRelease.NO_REVISION, 0)).is_equal(1)


func test_exporting_twice_without_saving_releases_the_same_revision() -> void:
	assert_int(JourneyRelease.revision_to_release(2, 2)).is_equal(2)
	assert_int(JourneyRelease.revision_to_release(JourneyRelease.NO_REVISION, 1)).is_equal(1)


func test_a_release_is_stamped_with_a_one_line_label_and_note() -> void:
	var journey := {"Name": "Demo"}
	JourneyRelease.stamp_release(journey, 4, "  1.2 ", "Two new rounds.\nA fixed fork.\r\n")
	assert_int(JourneyRelease.revision_in(journey)).is_equal(4)
	assert_str(str(journey["RevisionLabel"])).is_equal("1.2")
	assert_str(str(journey["RevisionNote"])).is_equal("Two new rounds. A fixed fork.")


func test_a_journey_with_no_revision_reads_as_none() -> void:
	assert_int(JourneyRelease.revision_in({})).is_equal(JourneyRelease.NO_REVISION)
	assert_int(JourneyRelease.revision_in({"Revision": -3})).is_equal(JourneyRelease.NO_REVISION)
	assert_int(JourneyRelease.revision_in({"Revision": 2.0})).is_equal(2)  # JSON reads numbers as floats


# ── What the player is shown ─────────────────────────────────────────────────


func test_a_revision_is_shown_by_its_label_or_its_number() -> void:
	assert_str(JourneyRelease.describe(3, "Halloween update")).is_equal("Halloween update")
	assert_str(JourneyRelease.describe(3, "  ")).is_equal("revision 3")
	assert_str(JourneyRelease.describe(JourneyRelease.NO_REVISION, "")).is_equal("")


func test_a_package_is_compared_with_the_installed_copy_by_number() -> void:
	assert_str(JourneyRelease.compare(1, 3)).is_equal(JourneyRelease.NEWER)
	assert_str(JourneyRelease.compare(3, 3)).is_equal(JourneyRelease.SAME)
	assert_str(JourneyRelease.compare(3, 1)).is_equal(JourneyRelease.OLDER)
	assert_str(JourneyRelease.compare(JourneyRelease.NO_REVISION, 3)).is_equal(
		JourneyRelease.UNKNOWN
	)
	assert_str(JourneyRelease.compare(3, JourneyRelease.NO_REVISION)).is_equal(
		JourneyRelease.UNKNOWN
	)


func test_the_import_preview_names_both_revisions_and_warns_of_an_older_package() -> void:
	var newer: String = JourneyRelease.import_comparison(
		{"revision": 1, "label": "1.1"}, {"revision": 3, "label": "1.3"}
	)
	assert_str(newer).is_equal("You have 1.1. This is 1.3.")
	var older: String = JourneyRelease.import_comparison(
		{"revision": 3, "label": ""}, {"revision": 1, "label": ""}
	)
	assert_str(older).contains("You have revision 3. This is revision 1.")
	assert_str(older).contains("OLDER")
	assert_str(JourneyRelease.import_comparison({}, {"revision": 2, "label": ""})).is_equal("")


# ── Release records ──────────────────────────────────────────────────────────


func test_a_folder_with_no_records_has_released_nothing() -> void:
	var folder_abs: String = _folder("never_released")
	assert_array(JourneyRelease.released_revisions(folder_abs)).is_empty()
	assert_int(JourneyRelease.latest_released(folder_abs)).is_equal(JourneyRelease.NO_REVISION)
	assert_bool(JourneyRelease.read_record(folder_abs, 1).is_empty()).is_true()


func test_a_written_record_is_found_and_read_back() -> void:
	var folder_abs: String = _folder("released_twice")
	_release(folder_abs, 1, "1.0", ["full"])
	_release(folder_abs, 2, "1.1", ["full"])
	assert_array(JourneyRelease.released_revisions(folder_abs)).contains_exactly([1, 2])
	assert_int(JourneyRelease.latest_released(folder_abs)).is_equal(2)
	var record: Dictionary = JourneyRelease.read_record(folder_abs, 2)
	assert_str(str(record["Label"])).is_equal("1.1")
	assert_str(str(record["JourneyId"])).is_equal("j_demo")


func test_a_record_with_no_revision_is_not_written() -> void:
	var folder_abs: String = _folder("no_revision")
	assert_bool(JourneyRelease.write_record(folder_abs, {"Revision": 0})).is_false()
	assert_array(JourneyRelease.released_revisions(folder_abs)).is_empty()


# Exporting one revision self-contained and then as a split must leave both listings in its record.
func test_a_second_export_of_a_revision_keeps_the_first_exports_packs() -> void:
	var folder_abs: String = _folder("exported_two_ways")
	_release(folder_abs, 1, "first label", ["full"])
	_release(folder_abs, 1, "second label", ["scripts", "video"])
	var record: Dictionary = JourneyRelease.read_record(folder_abs, 1)
	assert_str(str(record["Label"])).is_equal("second label")
	var packs: Array = []
	for package: Dictionary in record["Packages"]:
		packs.append(package["Pack"])
	assert_array(packs).contains_exactly_in_any_order(["full", "scripts", "video"])


# The builder's save writes a fresh folder and swaps it in, so the records are copied across first.
func test_records_are_carried_into_the_folder_a_save_writes() -> void:
	var old_abs: String = _folder("before_save")
	var staging_abs: String = _folder("staging")
	_release(old_abs, 1)
	_release(old_abs, 2)
	JourneyRelease.carry_records(old_abs, staging_abs)
	assert_array(JourneyRelease.released_revisions(staging_abs)).contains_exactly([1, 2])
	# A journey that was never released has nothing to carry, and that is not an error.
	JourneyRelease.carry_records(_folder("never_released_2"), _folder("staging_2"))
	assert_array(JourneyRelease.released_revisions(_folder("staging_2"))).is_empty()


# ── Which earlier releases an update can start from ──────────────────────────


func _file(name: String, size: int, content_hash: String) -> Dictionary:
	return {"Name": name, "Size": size, "Hash": content_hash}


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


# ── Where a copy stands ──────────────────────────────────────────────────────


# The author's own copy: the builder's save writes only the number, so the label comes from the record.
func test_the_authors_copy_takes_its_label_from_the_release_record() -> void:
	var folder_abs: String = _folder("authors_copy")
	_release(folder_abs, 2, "1.1")
	var state: Dictionary = JourneyRelease.state_of(folder_abs, {"Revision": 2})
	assert_int(int(state["revision"])).is_equal(2)
	assert_str(str(state["label"])).is_equal("1.1")
	assert_bool(state["released"]).is_true()
	assert_bool(state["has_releases"]).is_true()


func test_the_authors_copy_is_unreleased_after_a_save() -> void:
	var folder_abs: String = _folder("saved_since")
	_release(folder_abs, 2, "1.1")
	var state: Dictionary = JourneyRelease.state_of(folder_abs, {"Revision": 3})
	assert_int(int(state["revision"])).is_equal(3)
	assert_str(str(state["label"])).is_equal("")
	assert_bool(state["released"]).is_false()
	assert_bool(state["has_releases"]).is_true()


# An installed copy has no records: everything comes from its journey.json.
func test_an_installed_copy_takes_everything_from_its_journey_data() -> void:
	var state: Dictionary = JourneyRelease.state_of(
		_folder("installed"),
		{"Revision": 5, "RevisionLabel": "2.0", "RevisionNote": "A new ending."}
	)
	assert_int(int(state["revision"])).is_equal(5)
	assert_str(str(state["label"])).is_equal("2.0")
	assert_str(str(state["note"])).is_equal("A new ending.")
	assert_bool(state["has_releases"]).is_false()


# A journey from before revisions, exported once: the record is the only thing that says revision 1.
func test_an_old_journey_exported_once_is_revision_one_released() -> void:
	var folder_abs: String = _folder("old_exported")
	_release(folder_abs, 1)
	var state: Dictionary = JourneyRelease.state_of(folder_abs, {})
	assert_int(int(state["revision"])).is_equal(1)
	assert_bool(state["released"]).is_true()


# ── In a package's manifest ──────────────────────────────────────────────────


func test_a_manifest_carries_the_release() -> void:
	var journey := {"JourneyId": "j_demo", "Name": "Demo"}
	JourneyRelease.stamp_release(journey, 3, "1.2", "Two new rounds.")
	var manifest: Dictionary = JourneyPackage.parse_manifest(
		JourneyPackage.build_manifest(journey, [], "")
	)
	assert_int(int(manifest["revision"])).is_equal(3)
	assert_str(str(manifest["revision_label"])).is_equal("1.2")
	assert_str(str(manifest["revision_note"])).is_equal("Two new rounds.")


func test_a_manifest_from_before_revisions_has_none() -> void:
	var manifest: Dictionary = JourneyPackage.parse_manifest({"PackageFormat": 1})
	assert_int(int(manifest["revision"])).is_equal(JourneyRelease.NO_REVISION)
	assert_str(str(manifest["revision_label"])).is_equal("")


# ── A player's progress when their copy is replaced ──────────────────────────


func test_scores_and_a_saved_run_are_kept_when_its_place_still_exists() -> void:
	var outcome: Dictionary = JourneyRelease.progress_after_replace(
		1, 2, 0, "n_boss", ["n_a", "n_boss"]
	)
	assert_bool(outcome["keep_scores"]).is_true()
	assert_bool(outcome["keep_save"]).is_true()
	assert_str(str(outcome["reason"])).is_equal(JourneyRelease.PROGRESS_KEPT)


func test_a_saved_run_is_cleared_when_its_place_is_gone_but_scores_stay() -> void:
	var outcome: Dictionary = JourneyRelease.progress_after_replace(1, 2, 0, "n_gone", ["n_a"])
	assert_bool(outcome["keep_scores"]).is_true()
	assert_bool(outcome["keep_save"]).is_false()
	assert_str(str(outcome["reason"])).is_equal(JourneyRelease.PROGRESS_SAVE_LOST_ITS_PLACE)


func test_scores_are_kept_when_there_is_no_saved_run() -> void:
	var outcome: Dictionary = JourneyRelease.progress_after_replace(1, 2, 0, "", ["n_a"])
	assert_bool(outcome["keep_scores"]).is_true()
	assert_str(str(outcome["reason"])).is_equal(JourneyRelease.PROGRESS_NO_SAVE)


func test_the_authors_reset_clears_everything_for_a_player_who_has_not_had_it() -> void:
	var outcome: Dictionary = JourneyRelease.progress_after_replace(1, 3, 2, "n_a", ["n_a"])
	assert_bool(outcome["keep_scores"]).is_false()
	assert_bool(outcome["keep_save"]).is_false()
	assert_str(str(outcome["reason"])).is_equal(JourneyRelease.PROGRESS_RESET_BY_AUTHOR)


# The reset was asked for in revision 2. A player already on 2 or later has had it.
func test_the_authors_reset_is_not_applied_twice() -> void:
	(
		assert_bool(JourneyRelease.progress_after_replace(2, 3, 2, "n_a", ["n_a"])["keep_scores"])
		. is_true()
	)
	(
		assert_bool(JourneyRelease.progress_after_replace(3, 4, 2, "n_a", ["n_a"])["keep_save"])
		. is_true()
	)
	assert_bool(JourneyRelease.author_reset_applies(1, 2)).is_true()
	assert_bool(JourneyRelease.author_reset_applies(2, 2)).is_false()


# Skipping revision 2, which asked for the reset, must not skip the reset.
func test_a_reset_is_carried_into_later_releases() -> void:
	var folder_abs: String = _folder("reset_once")
	var second := {"JourneyId": "j_demo"}
	JourneyRelease.stamp_release(second, 2, "", "", 2)
	JourneyRelease.write_record(folder_abs, JourneyRelease.build_record(second, "", []))
	assert_int(JourneyRelease.reset_revision_before(folder_abs, 3)).is_equal(2)
	# Exporting revision 2 again without the tick takes the tick back.
	assert_int(JourneyRelease.reset_revision_before(folder_abs, 2)).is_equal(0)


func test_a_package_from_before_revisions_clears_progress_as_it_always_did() -> void:
	var outcome: Dictionary = JourneyRelease.progress_after_replace(
		0, JourneyRelease.NO_REVISION, 0, "n_a", ["n_a"]
	)
	assert_bool(outcome["keep_scores"]).is_false()
	assert_bool(outcome["keep_save"]).is_false()
	assert_str(str(outcome["reason"])).is_equal(JourneyRelease.PROGRESS_RESET_UNKNOWN)


func test_a_reset_cannot_be_stamped_ahead_of_its_revision() -> void:
	var journey := {}
	JourneyRelease.stamp_release(journey, 2, "", "", 9)
	assert_int(JourneyRelease.reset_revision_in(journey)).is_equal(2)


func test_node_ids_are_read_from_journey_data() -> void:
	var journey := {"Nodes": [{"id": "n_a"}, {"id": ""}, "junk", {"id": "n_b"}]}
	assert_array(JourneyRelease.node_ids_in(journey)).contains_exactly(["n_a", "n_b"])
	assert_array(JourneyRelease.node_ids_in({})).is_empty()


# ── Whether an update must be locked ─────────────────────────────────────────


func _release_one_pack(
	folder_abs: String, revision: int, locked: bool, password: Dictionary = {}
) -> void:
	var journey := {"JourneyId": "j_demo"}
	JourneyRelease.stamp_release(journey, revision, "", "")
	var package := {"Pack": "full", "Locked": locked, "Files": []}
	if not password.is_empty():
		package["Password"] = password
	JourneyRelease.write_record(
		folder_abs, JourneyRelease.build_record(journey, "2026-11-19T00:00:00", [package])
	)


func test_an_update_of_unlocked_releases_is_not_locked() -> void:
	var folder_abs: String = _folder("lock_none")
	_release_one_pack(folder_abs, 1, false)
	_release_one_pack(folder_abs, 2, false)
	var lock: Dictionary = JourneyRelease.lock_between(folder_abs, 1, 2, "full")
	assert_bool(lock["locked"]).is_false()
	assert_bool((lock["password"] as Dictionary).is_empty()).is_true()


func test_an_update_is_locked_when_any_release_it_updates_was() -> void:
	var folder_abs: String = _folder("lock_some")
	_release_one_pack(folder_abs, 1, true, {"Salt": "aa", "Hash": "bb", "Rounds": 1})
	_release_one_pack(folder_abs, 2, false)
	var lock: Dictionary = JourneyRelease.lock_between(folder_abs, 1, 2, "full")
	assert_bool(lock["locked"]).is_true()
	assert_str(str(lock["password"]["Salt"])).is_equal("aa")
	# A locked release older than the update reaches does not lock it.
	assert_bool(JourneyRelease.lock_between(folder_abs, 2, 2, "full")["locked"]).is_false()
	# Nor does a locked release of the other kind of pack.
	assert_bool(JourneyRelease.lock_between(folder_abs, 1, 2, "scripts")["locked"]).is_false()


# Copies of a revision released locked are out there, so a later unlocked export of the same revision
# must not make its updates plain.
func test_a_revision_once_released_locked_stays_recorded_as_locked() -> void:
	var folder_abs: String = _folder("lock_kept")
	_release_one_pack(folder_abs, 1, false)
	_release_one_pack(folder_abs, 2, true, {"Salt": "aa", "Hash": "bb", "Rounds": 1})
	_release_one_pack(folder_abs, 2, false)
	var lock: Dictionary = JourneyRelease.lock_between(folder_abs, 1, 2, "full")
	assert_bool(lock["locked"]).is_true()
	assert_str(str(lock["password"]["Salt"])).is_equal("aa")
	# Locked again with another password, the newer password is the one kept.
	_release_one_pack(folder_abs, 2, true, {"Salt": "cc", "Hash": "dd", "Rounds": 1})
	(
		assert_str(str(JourneyRelease.lock_between(folder_abs, 1, 2, "full")["password"]["Salt"]))
		. is_equal("cc")
	)


func test_a_locked_update_carries_the_newest_locked_releases_password() -> void:
	var folder_abs: String = _folder("lock_newest")
	_release_one_pack(folder_abs, 1, true, {"Salt": "old", "Hash": "x", "Rounds": 1})
	_release_one_pack(folder_abs, 2, true, {"Salt": "new", "Hash": "y", "Rounds": 1})
	_release_one_pack(folder_abs, 3, true)
	(
		assert_str(str(JourneyRelease.lock_between(folder_abs, 1, 2, "full")["password"]["Salt"]))
		. is_equal("new")
	)
	# The newest locked release set no password, so the update has none either.
	var lock: Dictionary = JourneyRelease.lock_between(folder_abs, 1, 3, "full")
	assert_bool(lock["locked"]).is_true()
	assert_bool((lock["password"] as Dictionary).is_empty()).is_true()
