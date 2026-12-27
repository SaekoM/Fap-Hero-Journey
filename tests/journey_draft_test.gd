extends GdUnitTestSuite

# JourneyDraft: the builder's working state kept in a file of its own, with a few backups behind it.

const JOURNEY_FOLDER: String = "G:/journeys/Night_Shift"

var _drafts_dir: String = ""


func before_test() -> void:
	_drafts_dir = "user://test_drafts_%d" % Time.get_ticks_usec()


func after_test() -> void:
	if not DirAccess.dir_exists_absolute(_drafts_dir):
		return
	for draft_id: String in DirAccess.get_directories_at(_drafts_dir):
		JourneyDraft.delete(draft_id, _drafts_dir)
	DirAccess.remove_absolute(_drafts_dir)


func _state(name: String = "Night Shift") -> Dictionary:
	return {
		"graph":
		{
			"start": "a",
			"nodes":
			{
				"a":
				{
					"type": "round",
					"pos": Vector2(120, -40),
					"data":
					{
						"video_path": JOURNEY_FOLDER + "/content/intro__abc.mp4",
						"funscript_path": "D:/sources/intro.funscript",
					},
					"out": [],
				},
			},
		},
		"fields": {"_journey_name": name, "_journey_difficulty_idx": 2, "_journey_tags": ["slow"]},
		"cover": JOURNEY_FOLDER + "/media/cover.png",
		"map_backdrops": [],
	}


func _base() -> Dictionary:
	return {
		"journey_id": "j_night",
		"folder_name": "Night_Shift",
		"folder": JOURNEY_FOLDER,
		"stamp": "512:1700000000",
	}


func _write(draft_id: String, saved_at: int, name: String = "Night Shift") -> void:
	var record: Dictionary = JourneyDraft.record_of(draft_id, _state(name), {}, saved_at)
	assert_int(JourneyDraft.write(record, _drafts_dir)).is_equal(OK)


func _name_in(draft_id: String, slot: int) -> String:
	return str(JourneyDraft.read(draft_id, slot, _drafts_dir).get("Name", ""))


# ── Which draft is whose ─────────────────────────────────────────────────────


# By its folder, not its journey id: a folder copied by hand keeps the id, and must not share the draft.
func test_a_saved_journeys_draft_is_named_for_its_folder() -> void:
	assert_str(JourneyDraft.id_for_folder("Night_Shift")).is_equal("of_Night_Shift")
	# Whatever the name holds, the result is safe as a folder name.
	assert_str(JourneyDraft.id_for_folder("a/b:c..")).starts_with("of_a_b_c___")
	assert_bool(JourneyDraft.id_for_folder("a/b:c..").contains("/")).is_false()
	# Two folders that would read the same once made safe still have a draft each.
	assert_str(JourneyDraft.id_for_folder("Night Shift")).is_not_equal(
		JourneyDraft.id_for_folder("Night_Shift")
	)
	assert_str(JourneyDraft.id_for_folder("夜班")).is_not_equal(JourneyDraft.id_for_folder("白班"))
	# A journey never saved has an id of another kind, which no folder's name can look like.
	assert_str(JourneyDraft.new_id()).starts_with(JourneyDraft.NEW_DRAFT_PREFIX)
	assert_bool(JourneyDraft.id_for_folder("new_123_abcd").begins_with("new_")).is_false()


# ── The record ───────────────────────────────────────────────────────────────


func test_a_record_says_what_it_is_a_draft_of() -> void:
	var record: Dictionary = JourneyDraft.record_of("j_night", _state(), _base(), 1000)
	assert_int(int(record["Format"])).is_equal(JourneyDraft.FORMAT)
	assert_str(str(record["Name"])).is_equal("Night Shift")
	assert_int(int(record["NodeCount"])).is_equal(1)
	assert_bool(JourneyDraft.is_of_a_new_journey(record)).is_false()
	assert_str(str(record["Base"]["JourneyId"])).is_equal("j_night")
	var of_a_new_journey: Dictionary = JourneyDraft.record_of("new_1", _state(), {}, 1000)
	assert_bool(JourneyDraft.is_of_a_new_journey(of_a_new_journey)).is_true()


func test_a_summary_has_what_a_list_shows() -> void:
	var summary: Dictionary = JourneyDraft.summary_of(
		JourneyDraft.record_of("j_night", _state(), _base(), 1000)
	)
	assert_str(str(summary["draft_id"])).is_equal("j_night")
	assert_str(str(summary["name"])).is_equal("Night Shift")
	assert_int(int(summary["saved_at"])).is_equal(1000)
	assert_bool(bool(summary["is_new"])).is_false()
	assert_str(str(summary["folder_name"])).is_equal("Night_Shift")
	assert_int(int(summary["difficulty_idx"])).is_equal(2)
	assert_array(summary["tags"]).is_equal(["slow"])


func test_a_draft_knows_when_its_saved_journey_was_changed() -> void:
	var record: Dictionary = JourneyDraft.record_of("j_night", _state(), _base(), 1000)
	assert_bool(JourneyDraft.base_has_changed(record, "512:1700000000")).is_false()
	assert_bool(JourneyDraft.base_has_changed(record, "640:1700009999")).is_true()
	# A new journey has no saved journey to have changed.
	var of_a_new_journey: Dictionary = JourneyDraft.record_of("new_1", _state(), {}, 1000)
	assert_bool(JourneyDraft.base_has_changed(of_a_new_journey, "640:1700009999")).is_false()


func test_a_record_from_a_later_format_is_told_apart() -> void:
	var record: Dictionary = JourneyDraft.record_of("j_night", _state(), _base(), 1000)
	assert_bool(JourneyDraft.is_from_a_newer_app(record)).is_false()
	record["Format"] = JourneyDraft.FORMAT + 1
	assert_bool(JourneyDraft.is_from_a_newer_app(record)).is_true()


# ── Paths inside the base journey's own folder ──────────────────────────────


func test_paths_inside_the_journeys_folder_are_kept_relative() -> void:
	var record: Dictionary = JourneyDraft.record_of("j_night", _state(), _base(), 1000)
	var stored_round: Dictionary = record["State"]["graph"]["nodes"]["a"]["data"]
	assert_str(str(stored_round["video_path"])).is_equal("journey://content/intro__abc.mp4")
	assert_str(str(record["State"]["cover"])).is_equal("journey://media/cover.png")
	# The author's own source file, elsewhere on disk, is named where it is.
	assert_str(str(stored_round["funscript_path"])).is_equal("D:/sources/intro.funscript")
	# The state handed in is left as it was.
	assert_str(str(_state()["cover"])).is_equal(JOURNEY_FOLDER + "/media/cover.png")


func test_relative_paths_follow_the_journeys_folder_to_where_it_is_now() -> void:
	var record: Dictionary = JourneyDraft.record_of("j_night", _state(), _base(), 1000)
	var moved: Dictionary = JourneyDraft.state_of(record, "E:/moved/Night_Shift")
	var moved_round: Dictionary = moved["graph"]["nodes"]["a"]["data"]
	assert_str(str(moved_round["video_path"])).is_equal(
		"E:/moved/Night_Shift/content/intro__abc.mp4"
	)
	assert_str(str(moved["cover"])).is_equal("E:/moved/Night_Shift/media/cover.png")
	assert_str(str(moved_round["funscript_path"])).is_equal("D:/sources/intro.funscript")
	# Positions and numbers come through untouched.
	assert_vector(moved["graph"]["nodes"]["a"]["pos"]).is_equal(Vector2(120, -40))


func test_a_folder_written_with_backslashes_is_the_same_folder() -> void:
	var with_backslashes: String = "G:\\journeys\\Night_Shift\\content\\clip.mp4"
	(
		assert_str(
			str(JourneyDraft.with_own_paths_relative(with_backslashes, JOURNEY_FOLDER + "/"))
		)
		. is_equal("journey://content/clip.mp4")
	)
	# A folder whose name only begins the same is another folder.
	var neighbour: String = "G:/journeys/Night_Shift_2/content/clip.mp4"
	assert_str(str(JourneyDraft.with_own_paths_relative(neighbour, JOURNEY_FOLDER))).is_equal(
		neighbour
	)


# With its saved journey gone, a draft's paths into it stay relative, and read as missing files.
func test_without_a_folder_paths_are_left_as_they_are() -> void:
	var record: Dictionary = JourneyDraft.record_of("j_night", _state(), _base(), 1000)
	var orphaned: Dictionary = JourneyDraft.state_of(record, "")
	assert_str(str(orphaned["cover"])).is_equal("journey://media/cover.png")
	var of_a_new_journey: Dictionary = JourneyDraft.record_of("new_1", _state(), {}, 1000)
	assert_str(str(of_a_new_journey["State"]["cover"])).is_equal(
		JOURNEY_FOLDER + "/media/cover.png"
	)
	# Still a copy: changing what was read never reaches into the record.
	(orphaned["fields"] as Dictionary)["_journey_name"] = "Changed"
	assert_str(str(record["State"]["fields"]["_journey_name"])).is_equal("Night Shift")


# ── Files ────────────────────────────────────────────────────────────────────


func test_a_draft_is_written_and_read_back_whole() -> void:
	var record: Dictionary = JourneyDraft.record_of("j_night", _state(), _base(), 1000)
	assert_bool(JourneyDraft.has_draft("j_night", _drafts_dir)).is_false()
	assert_int(JourneyDraft.write(record, _drafts_dir)).is_equal(OK)
	assert_bool(JourneyDraft.has_draft("j_night", _drafts_dir)).is_true()
	var read_back: Dictionary = JourneyDraft.read("j_night", 0, _drafts_dir)
	assert_int(int(read_back["SavedAt"])).is_equal(1000)
	var state: Dictionary = JourneyDraft.state_of(read_back, JOURNEY_FOLDER)
	assert_vector(state["graph"]["nodes"]["a"]["pos"]).is_equal(Vector2(120, -40))
	assert_int(int(state["fields"]["_journey_difficulty_idx"])).is_equal(2)
	assert_str(str(state["cover"])).is_equal(JOURNEY_FOLDER + "/media/cover.png")
	# Nothing is left beside it from the writing, the first time or when replacing.
	assert_int(JourneyDraft.write(record, _drafts_dir)).is_equal(OK)
	(
		assert_bool(
			FileAccess.file_exists(JourneyDraft.file_of("j_night", 0, _drafts_dir) + ".old")
		)
		. is_false()
	)
	(
		assert_bool(
			FileAccess.file_exists(JourneyDraft.file_of("j_night", 0, _drafts_dir) + ".tmp")
		)
		. is_false()
	)


func test_writing_again_replaces_the_draft() -> void:
	_write("new_1", 1000, "First")
	_write("new_1", 2000, "Second")
	assert_str(_name_in("new_1", 0)).is_equal("Second")


func test_a_missing_or_broken_draft_reads_as_none() -> void:
	assert_dict(JourneyDraft.read("nothing_here", 0, _drafts_dir)).is_empty()
	assert_dict(JourneyDraft.read("", 0, _drafts_dir)).is_empty()
	DirAccess.make_dir_recursive_absolute(_drafts_dir.path_join("broken"))
	var broken: FileAccess = FileAccess.open(
		JourneyDraft.file_of("broken", 0, _drafts_dir), FileAccess.WRITE
	)
	broken.store_var("not a record", false)
	broken.close()
	assert_dict(JourneyDraft.read("broken", 0, _drafts_dir)).is_empty()
	assert_int(JourneyDraft.write({"State": {}}, _drafts_dir)).is_equal(ERR_INVALID_PARAMETER)


func test_drafts_are_listed_the_last_written_first() -> void:
	assert_array(JourneyDraft.list(_drafts_dir)).is_empty()
	_write("new_1", 1000, "Older")
	_write("new_2", 3000, "Newest")
	_write("new_3", 2000, "Middle")
	var names: Array = []
	for summary: Dictionary in JourneyDraft.list(_drafts_dir):
		names.append(str(summary["name"]))
	assert_array(names).is_equal(["Newest", "Middle", "Older"])


func test_a_deleted_draft_is_gone_with_its_backups() -> void:
	_write("new_1", 1000)
	JourneyDraft.take_backup("new_1", _drafts_dir)
	JourneyDraft.delete("new_1", _drafts_dir)
	assert_bool(JourneyDraft.has_draft("new_1", _drafts_dir)).is_false()
	assert_array(JourneyDraft.backups_of("new_1", _drafts_dir)).is_empty()
	assert_array(JourneyDraft.list(_drafts_dir)).is_empty()


# ── Backups ──────────────────────────────────────────────────────────────────


func test_a_backup_is_a_copy_of_the_draft_and_the_draft_stays() -> void:
	_write("new_1", 1000, "One")
	JourneyDraft.take_backup("new_1", _drafts_dir)
	_write("new_1", 2000, "Two")
	assert_str(_name_in("new_1", 0)).is_equal("Two")
	assert_str(_name_in("new_1", 1)).is_equal("One")


func test_only_the_newest_backups_are_kept() -> void:
	for turn: int in range(1, 6):
		_write("new_1", turn * 1000, "Draft %d" % turn)
		JourneyDraft.take_backup("new_1", _drafts_dir)
	var names: Array = []
	for backup: Dictionary in JourneyDraft.backups_of("new_1", _drafts_dir):
		names.append(str(backup["name"]))
	assert_array(names).is_equal(["Draft 5", "Draft 4", "Draft 3"])
	assert_int(int(JourneyDraft.backups_of("new_1", _drafts_dir)[0]["slot"])).is_equal(1)


# The time is the backup's taking, carried in the draft's record: not when the backed-up work was
# written, which after a long pause would make every autosave take another.
func test_a_draft_remembers_when_its_last_backup_was_taken() -> void:
	var first: Dictionary = JourneyDraft.record_of("new_1", _state(), {}, 1000)
	assert_int(JourneyDraft.last_backup_time(first)).is_equal(1000)
	var later: Dictionary = JourneyDraft.record_of("new_1", _state(), {}, 9000, 4000)
	assert_int(JourneyDraft.last_backup_time(later)).is_equal(4000)
	# A record from before the time was kept goes by when it was written.
	assert_int(JourneyDraft.last_backup_time({"SavedAt": 700})).is_equal(700)


func test_a_backup_is_due_when_the_last_one_is_old_enough() -> void:
	assert_bool(JourneyDraft.is_backup_due(0, 5000)).is_true()
	(
		assert_bool(JourneyDraft.is_backup_due(5000, 5000 + JourneyDraft.BACKUP_EVERY_SECS - 1))
		. is_false()
	)
	assert_bool(JourneyDraft.is_backup_due(5000, 5000 + JourneyDraft.BACKUP_EVERY_SECS)).is_true()


# Restoring swaps: the backup becomes the draft and the draft the newest backup, so it can be taken back.
func test_a_restored_backup_becomes_the_draft_and_the_draft_a_backup() -> void:
	_write("new_1", 1000, "Old")
	JourneyDraft.take_backup("new_1", _drafts_dir)
	_write("new_1", 2000, "Middle")
	JourneyDraft.take_backup("new_1", _drafts_dir)
	_write("new_1", 3000, "Now")
	# Backups: 1 = Middle, 2 = Old.
	assert_bool(JourneyDraft.restore("new_1", 2, _drafts_dir)).is_true()
	assert_str(_name_in("new_1", 0)).is_equal("Old")
	assert_str(_name_in("new_1", 1)).is_equal("Now")
	assert_str(_name_in("new_1", 2)).is_equal("Middle")
	assert_dict(JourneyDraft.read("new_1", 3, _drafts_dir)).is_empty()
	# A backup that is not there restores nothing.
	assert_bool(JourneyDraft.restore("new_1", 3, _drafts_dir)).is_false()
	assert_bool(JourneyDraft.restore("new_1", 0, _drafts_dir)).is_false()
	assert_str(_name_in("new_1", 0)).is_equal("Old")
	(
		assert_bool(
			FileAccess.file_exists(JourneyDraft.file_of("new_1", 0, _drafts_dir) + ".restoring")
		)
		. is_false()
	)


# Opening the saved journey instead of its draft: the draft is kept, as a backup, and is not listed.
func test_a_draft_set_aside_is_no_longer_a_draft_but_can_be_restored() -> void:
	_write("j_night", 1000, "Work in progress")
	JourneyDraft.set_aside("j_night", _drafts_dir)
	assert_bool(JourneyDraft.has_draft("j_night", _drafts_dir)).is_false()
	assert_array(JourneyDraft.list(_drafts_dir)).is_empty()
	assert_str(_name_in("j_night", 1)).is_equal("Work in progress")
	assert_bool(JourneyDraft.restore("j_night", 1, _drafts_dir)).is_true()
	assert_str(_name_in("j_night", 0)).is_equal("Work in progress")
	assert_array(JourneyDraft.backups_of("j_night", _drafts_dir)).is_empty()


# ── The saved journey a draft is work on ─────────────────────────────────────


func test_a_journeys_stamp_changes_when_its_file_does() -> void:
	assert_str(JourneyDraft.stamp_of(_drafts_dir.path_join("no_such_file.json"))).is_equal("")
	DirAccess.make_dir_recursive_absolute(_drafts_dir.path_join("stamped"))
	var journey_file: String = _drafts_dir.path_join("stamped").path_join("journey.json")
	var file: FileAccess = FileAccess.open(journey_file, FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	var first: String = JourneyDraft.stamp_of(journey_file)
	assert_str(first).starts_with("2:")
	file = FileAccess.open(journey_file, FileAccess.WRITE)
	file.store_string('{"Name": "longer"}')
	file.close()
	assert_str(JourneyDraft.stamp_of(journey_file)).is_not_equal(first)


# ── When a draft is written ──────────────────────────────────────────────────


func test_work_the_draft_does_not_hold_is_written() -> void:
	assert_str(JourneyDraft.next_step("work", "saved", "")).is_equal(JourneyDraft.STEP_WRITE)
	assert_str(JourneyDraft.next_step("more work", "saved", "work")).is_equal(
		JourneyDraft.STEP_WRITE
	)


func test_nothing_is_done_when_the_draft_holds_the_work_or_there_is_none() -> void:
	assert_str(JourneyDraft.next_step("work", "saved", "work")).is_equal(JourneyDraft.STEP_NOTHING)
	# An untouched journey with no draft gets none.
	assert_str(JourneyDraft.next_step("saved", "saved", "")).is_equal(JourneyDraft.STEP_NOTHING)


# Undoing everything back to the saved journey leaves nothing to have a draft of.
func test_work_that_is_back_to_the_saved_journey_removes_the_draft() -> void:
	assert_str(JourneyDraft.next_step("saved", "saved", "work")).is_equal(JourneyDraft.STEP_REMOVE)
	# Also a draft that itself holds exactly the saved journey.
	assert_str(JourneyDraft.next_step("saved", "saved", "saved")).is_equal(JourneyDraft.STEP_REMOVE)


func test_a_drafts_time_reads_as_a_date_and_a_time() -> void:
	var written: String = JourneyDraft.when_text(1_700_000_000)
	assert_int(written.length()).is_equal(16)
	assert_str(written.substr(0, 3)).is_equal("202")
	assert_str(written.substr(10, 1)).is_equal(" ")
	assert_str(written.substr(13, 1)).is_equal(":")


# ── Drafts in the catalogue ──────────────────────────────────────────────────


func _summary(draft_id: String, folder_name: String) -> Dictionary:
	return {"draft_id": draft_id, "is_new": folder_name == "", "folder_name": folder_name}


# A draft of an installed journey is reached from that journey, so it has no card of its own.
func test_a_draft_has_a_card_when_its_journey_was_never_saved_or_is_gone() -> void:
	var drafts: Array = [
		_summary("new_1", ""),
		_summary("of_Night_Shift", "Night_Shift"),
		_summary("of_Gone", "Gone")
	]
	var ids: Array = []
	for card: Dictionary in JourneyDraft.cards_among(drafts, ["Night_Shift", "Other"]):
		ids.append(str(card["draft_id"]))
	assert_array(ids).is_equal(["new_1", "of_Gone"])
	assert_array(JourneyDraft.cards_among([], ["Night_Shift"])).is_empty()


func test_the_saved_journeys_that_have_a_draft_are_known_by_folder() -> void:
	var drafts: Array = [_summary("new_1", ""), _summary("of_Night_Shift", "Night_Shift")]
	var folders: Dictionary = JourneyDraft.folders_with_a_draft(drafts)
	assert_bool(folders.has("Night_Shift")).is_true()
	assert_int(folders.size()).is_equal(1)


func test_a_draft_knows_whether_earlier_ones_are_kept() -> void:
	assert_bool(JourneyDraft.has_backups("new_1", _drafts_dir)).is_false()
	_write("new_1", 1000)
	assert_bool(JourneyDraft.has_backups("new_1", _drafts_dir)).is_false()
	JourneyDraft.take_backup("new_1", _drafts_dir)
	assert_bool(JourneyDraft.has_backups("new_1", _drafts_dir)).is_true()
	# Set aside, the draft is gone and an earlier one is kept.
	JourneyDraft.set_aside("new_1", _drafts_dir)
	assert_bool(JourneyDraft.has_draft("new_1", _drafts_dir)).is_false()
	assert_bool(JourneyDraft.has_backups("new_1", _drafts_dir)).is_true()
	assert_bool(JourneyDraft.has_backups("", _drafts_dir)).is_false()
	# A backup that can't be read is not one that could be restored.
	DirAccess.make_dir_recursive_absolute(_drafts_dir.path_join("broken"))
	var unreadable: FileAccess = FileAccess.open(
		JourneyDraft.file_of("broken", 1, _drafts_dir), FileAccess.WRITE
	)
	unreadable.store_var("not a record", false)
	unreadable.close()
	assert_bool(JourneyDraft.has_backups("broken", _drafts_dir)).is_false()


# A draft of a journey that is no longer installed keeps saying whose it is when it is written again.
func test_a_record_keeps_its_journey_when_that_journey_has_no_folder() -> void:
	var missing: Dictionary = {
		"journey_id": "j_night", "folder_name": "Night_Shift", "folder": "", "stamp": "512:1"
	}
	var stored: Dictionary = JourneyDraft.record_of("of_Night_Shift", _state(), {}, 1000)
	stored["State"]["cover"] = "journey://media/cover.png"
	var record: Dictionary = JourneyDraft.record_of(
		"of_Night_Shift", stored["State"], missing, 2000
	)
	assert_bool(JourneyDraft.is_of_a_new_journey(record)).is_false()
	assert_str(str(record["Base"]["FolderName"])).is_equal("Night_Shift")
	# With no folder to be relative to, its paths into that journey are left as they are.
	assert_str(str(record["State"]["cover"])).is_equal("journey://media/cover.png")
