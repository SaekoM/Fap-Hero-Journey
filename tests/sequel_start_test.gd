extends GdUnitTestSuite

# SequelStart.sequel_entry: which installed journeys are offered as "▶ CONTINUE TO" when a journey ends.

const EARLIER_ID: String = "j_part_one"


func _sequel_of(earlier_id: String) -> Dictionary:
	return {
		"Name": "Part Two",
		"JourneyId": "j_part_two",
		"MinVersion": "0.9.4",
		"ContinuesFrom": {"JourneyId": earlier_id, "Name": "Part One"},
		"CarryOver": ["coins", "flags"],
	}


func test_a_journey_that_continues_the_finished_one_is_offered() -> void:
	var entry: Dictionary = SequelStart.sequel_entry(
		_sequel_of(EARLIER_ID), "user://journeys/Part_Two", "Part_Two", EARLIER_ID
	)
	assert_str(str(entry["title"])).is_equal("Part Two")
	assert_str(str(entry["folder"])).is_equal("user://journeys/Part_Two")
	assert_str(str(entry["folder_name"])).is_equal("Part_Two")
	assert_str(str(entry["min_version"])).is_equal("0.9.4")
	# The link travels with the entry: it is what says which finished run to continue from and what
	# of it arrives.
	assert_str(str(entry["sequel_link"]["id"])).is_equal(EARLIER_ID)
	assert_array(entry["sequel_link"]["carry_over"]).contains_exactly(["coins", "flags"])


# The end screen goes straight on into a sequel whose author asked for it.
func test_a_sequel_says_whether_it_goes_straight_on() -> void:
	var plain: Dictionary = SequelStart.sequel_entry(
		_sequel_of(EARLIER_ID), "user://j/x", "x", EARLIER_ID
	)
	assert_bool(bool(plain["straight_on"])).is_false()
	var straight_on: Dictionary = _sequel_of(EARLIER_ID)
	(straight_on["ContinuesFrom"] as Dictionary)["GoStraightOn"] = true
	var entry: Dictionary = SequelStart.sequel_entry(straight_on, "user://j/x", "x", EARLIER_ID)
	assert_bool(bool(entry["straight_on"])).is_true()


func test_a_journey_that_continues_another_is_not_offered() -> void:
	(
		assert_dict(
			SequelStart.sequel_entry(_sequel_of("j_someone_elses"), "user://j/x", "x", EARLIER_ID)
		)
		. is_empty()
	)


func test_a_journey_that_continues_nothing_is_not_offered() -> void:
	var stands_alone: Dictionary = {"Name": "Alone", "JourneyId": "j_alone"}
	assert_dict(SequelStart.sequel_entry(stands_alone, "user://j/x", "x", EARLIER_ID)).is_empty()


func test_an_unreadable_journey_is_not_offered() -> void:
	assert_dict(SequelStart.sequel_entry({}, "user://j/x", "x", EARLIER_ID)).is_empty()


# An old rendition is not a journey of its own, whatever its file says it continues.
func test_an_old_rendition_is_not_offered() -> void:
	var rendition: Dictionary = _sequel_of(EARLIER_ID)
	rendition["Type"] = "rendition"
	assert_dict(SequelStart.sequel_entry(rendition, "user://j/x", "x", EARLIER_ID)).is_empty()


func test_a_journey_without_a_name_is_titled_by_its_folder() -> void:
	var nameless: Dictionary = _sequel_of(EARLIER_ID)
	nameless.erase("Name")
	var entry: Dictionary = SequelStart.sequel_entry(
		nameless, "user://j/Folder", "Folder", EARLIER_ID
	)
	assert_str(str(entry["title"])).is_equal("Folder")


# A journey with no id (a randomized run) has no sequels, and the journeys folder is not even read.
func test_a_journey_with_no_id_has_no_sequels() -> void:
	assert_array(SequelStart.installed_sequels_of("", "user://no_such_journeys_folder")).is_empty()
	(
		assert_array(SequelStart.installed_sequels_of("  ", "user://no_such_journeys_folder"))
		. is_empty()
	)


# ── Going straight on (GameLoop._go_straight_into) ───────────────────────────

const STRAIGHT_ON_DIR: String = "user://sequel_start_test_journeys"


func _write_journey(folder_name: String, data: Dictionary) -> void:
	var folder: String = STRAIGHT_ON_DIR.path_join(folder_name)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var file: FileAccess = FileAccess.open(folder.path_join("journey.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _remove_journeys() -> void:
	var root: String = ProjectSettings.globalize_path(STRAIGHT_ON_DIR)
	if not DirAccess.dir_exists_absolute(root):
		return
	for folder_name: String in DirAccess.get_directories_at(root):
		DirAccess.remove_absolute(root.path_join(folder_name).path_join("journey.json"))
		DirAccess.remove_absolute(root.path_join(folder_name))
	DirAccess.remove_absolute(root)


# The one sequel that goes straight on and that this app can play; none when no sequel asks to, and none
# when two do, since the app does not guess between them.
func test_the_sequel_a_finished_run_goes_straight_into() -> void:
	_remove_journeys()
	var plain: Dictionary = _sequel_of(EARLIER_ID)
	plain["Name"] = "A plain sequel"
	_write_journey("plain", plain)
	var too_new: Dictionary = _sequel_of(EARLIER_ID)
	too_new["Name"] = "B needs a newer app"
	too_new["MinVersion"] = "999.0.0"
	(too_new["ContinuesFrom"] as Dictionary)["GoStraightOn"] = true
	_write_journey("too_new", too_new)
	var finished_run: Dictionary = {"reached_node": "end_a"}
	(
		assert_dict(
			SequelStart.sequel_that_goes_straight_on(EARLIER_ID, STRAIGHT_ON_DIR, finished_run)
		)
		. is_empty()
	)

	var straight_on: Dictionary = _sequel_of(EARLIER_ID)
	straight_on["Name"] = "C goes straight on"
	(straight_on["ContinuesFrom"] as Dictionary)["GoStraightOn"] = true
	_write_journey("straight_on", straight_on)
	var chosen: Dictionary = SequelStart.sequel_that_goes_straight_on(
		EARLIER_ID, STRAIGHT_ON_DIR, finished_run
	)
	assert_str(str(chosen.get("folder_name", ""))).is_equal("straight_on")
	(
		assert_dict(
			SequelStart.sequel_that_goes_straight_on("j_other", STRAIGHT_ON_DIR, finished_run)
		)
		. is_empty()
	)

	var also_straight_on: Dictionary = _sequel_of(EARLIER_ID)
	also_straight_on["Name"] = "D goes straight on too"
	(also_straight_on["ContinuesFrom"] as Dictionary)["GoStraightOn"] = true
	_write_journey("also_straight_on", also_straight_on)
	(
		assert_dict(
			SequelStart.sequel_that_goes_straight_on(EARLIER_ID, STRAIGHT_ON_DIR, finished_run)
		)
		. is_empty()
	)
	_remove_journeys()


# SERIES_DESIGN.md 3.8.4: only the sequels that continue from the ending reached count. Two ask to go
# straight on; the ending each one doesn't continue from leaves the other as the one to go into, and an
# ending both continue from is two followers, so neither.
func test_going_straight_on_counts_only_the_sequels_that_follow_the_ending() -> void:
	_remove_journeys()
	var after_the_good_end: Dictionary = _sequel_of(EARLIER_ID)
	after_the_good_end["Name"] = "A follows the good end"
	(after_the_good_end["ContinuesFrom"] as Dictionary)["GoStraightOn"] = true
	(after_the_good_end["ContinuesFrom"] as Dictionary)["DoesNotFollow"] = [
		{"Ending": "end_bad", "EndingTitle": "Bad"}
	]
	_write_journey("after_the_good_end", after_the_good_end)
	var after_the_bad_end: Dictionary = _sequel_of(EARLIER_ID)
	after_the_bad_end["Name"] = "B follows the bad end"
	(after_the_bad_end["ContinuesFrom"] as Dictionary)["GoStraightOn"] = true
	(after_the_bad_end["ContinuesFrom"] as Dictionary)["DoesNotFollow"] = [
		{"Ending": "end_good", "EndingTitle": "Good"}
	]
	_write_journey("after_the_bad_end", after_the_bad_end)

	var after_good: Dictionary = SequelStart.sequel_that_goes_straight_on(
		EARLIER_ID, STRAIGHT_ON_DIR, {"reached_node": "end_good"}
	)
	assert_str(str(after_good.get("folder_name", ""))).is_equal("after_the_good_end")
	var after_bad: Dictionary = SequelStart.sequel_that_goes_straight_on(
		EARLIER_ID, STRAIGHT_ON_DIR, {"reached_node": "end_bad"}
	)
	assert_str(str(after_bad.get("folder_name", ""))).is_equal("after_the_bad_end")
	# The end screen offers the same: only the followers.
	var offered: Array = SequelStart.sequels_following(
		EARLIER_ID, STRAIGHT_ON_DIR, {"reached_node": "end_good"}
	)
	assert_int(offered.size()).is_equal(1)
	# An ending neither leaves out: both follow it, and the app does not guess between them.
	(
		assert_dict(
			SequelStart.sequel_that_goes_straight_on(
				EARLIER_ID, STRAIGHT_ON_DIR, {"reached_node": "end_other"}
			)
		)
		. is_empty()
	)
	var both_follow: Array = SequelStart.sequels_following(
		EARLIER_ID, STRAIGHT_ON_DIR, {"reached_node": "end_other"}
	)
	assert_int(both_follow.size()).is_equal(2)
	_remove_journeys()


# Only a hand-edited file can name itself; offered, it would go straight on into itself at every finish.
func test_a_journey_that_names_itself_is_not_its_own_sequel() -> void:
	var itself: Dictionary = _sequel_of(EARLIER_ID)
	itself["JourneyId"] = EARLIER_ID
	assert_dict(SequelStart.sequel_entry(itself, "user://j/x", "x", EARLIER_ID)).is_empty()
