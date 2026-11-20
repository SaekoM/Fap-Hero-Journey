extends GdUnitTestSuite

# JourneyReleasePlan: the choices a release remembers, what an export leaves out, the names of the files
# a release writes, and the preflight the author reads first.

const TEST_FOLDER: String = "user://test_journey_release_plan"


func after_test() -> void:
	JourneyData.delete_dir_recursive(ProjectSettings.globalize_path(TEST_FOLDER))


func _file(name: String, size: int, content_hash: String) -> Dictionary:
	return {"Name": name, "Size": size, "Hash": content_hash}


# A journey with one scene video, one script, one portrait and a cover, all on disk.
func _survey() -> Dictionary:
	return {
		"journey_data": {"Comments": [{"text": "fix this"}, {"text": "and this"}], "Groups": [{}]},
		"journey_bytes": 1000,
		"files":
		[
			_file("content/scene.mp4", 500000, "video-a"),
			_file("content/scene.funscript", 2000, "script-a"),
			_file("media/portrait.png", 30000, "art-a"),
			_file("media/cover.png", 40000, "cover-a"),
		],
		"assets":
		[
			{"rel": "content/scene.mp4", "role": "scene", "pack": "free"},
			{"rel": "content/scene.funscript", "role": "funscript", "pack": "paid"},
			{"rel": "media/portrait.png", "role": "image", "pack": "paid"},
			{"rel": "media/cover.png", "role": "cover", "pack": "free"},
		],
	}


func _split_choices() -> Dictionary:
	var choices: Dictionary = JourneyReleasePlan.default_choices()
	choices["Format"] = JourneyReleasePlan.FORMAT_SPLIT
	return choices


func _first_release() -> Dictionary:
	return {"revision": 1, "released_before": false, "last_released": 0, "last_listing": []}


func _written_named(report: Dictionary, kind: String) -> Dictionary:
	for written: Dictionary in report["files"]:
		if written["kind"] == kind:
			return written
	return {}


func _plain_size(bytes: int) -> String:
	return "%d bytes" % bytes


# ── The choices ──────────────────────────────────────────────────────────────


# Release files are named after the journey as its author wrote it, so players read its name where they
# download it. Only what Windows forbids in a file name is taken out.
func test_a_release_file_keeps_the_journeys_name_with_its_spaces() -> void:
	assert_str(JourneyReleasePlan.name_for_a_file("My Journey")).is_equal("My Journey")
	assert_str(JourneyReleasePlan.name_for_a_file("  Denizen of Evil 3 - Prologue  ")).is_equal(
		"Denizen of Evil 3 - Prologue"
	)
	assert_str(JourneyReleasePlan.name_for_a_file('What? "Now": A/B <1>|*')).is_equal(
		"What Now AB 1"
	)
	# Windows can't open a name that ends in a dot or a space, and a leading dot hides the file.
	assert_str(JourneyReleasePlan.name_for_a_file(".Part 2...")).is_equal("Part 2")
	assert_str(JourneyReleasePlan.name_for_a_file("???")).is_equal("journey")
	(
		assert_str(JourneyReleasePlan.file_name("My Journey", JourneyReleasePlan.KIND_SCRIPTS, 1))
		. is_equal("My Journey r1 (scripts).fhj")
	)


func test_a_first_release_starts_from_plain_defaults() -> void:
	var choices: Dictionary = JourneyReleasePlan.default_choices()
	assert_str(str(choices["Format"])).is_equal(JourneyReleasePlan.FORMAT_FULL)
	assert_bool(choices["Lock"]).is_false()
	assert_bool(choices["KeepNotes"]).is_false()
	assert_int(int(choices["UpdateFrom"])).is_equal(0)
	assert_str(str(choices["PaidRoles"]["funscript"])).is_equal("paid")


func test_choices_of_the_wrong_kind_fall_back_to_their_defaults() -> void:
	var odd: Dictionary = {
		"Format": "nonsense",
		"Lock": 1,
		"Password": "not a record",
		"PaidRoles": {"image": "free", "scene": "paid", "audio": "whatever"},
		"UpdateFrom": -4,
		"KeepNotes": "yes",
		"Stray": true,
	}
	var choices: Dictionary = JourneyReleasePlan.normalised(odd)
	assert_str(str(choices["Format"])).is_equal(JourneyReleasePlan.FORMAT_FULL)
	assert_bool(choices["Lock"]).is_true()
	# Text where a yes/no belongs is a no, not an error.
	assert_bool(choices["KeepNotes"]).is_false()
	assert_bool((choices["Password"] as Dictionary).is_empty()).is_true()
	assert_str(str(choices["PaidRoles"]["image"])).is_equal("free")
	assert_str(str(choices["PaidRoles"]["audio"])).is_equal("paid")
	# Scene video is never the author's to sell, so it is not a choice at all.
	assert_bool((choices["PaidRoles"] as Dictionary).has("scene")).is_false()
	assert_int(int(choices["UpdateFrom"])).is_equal(0)
	assert_bool(choices.has("Stray")).is_false()
	assert_str(str(JourneyReleasePlan.normalised("junk")["Format"])).is_equal("full")


func test_choices_are_remembered_in_the_journeys_folder() -> void:
	var folder_abs: String = ProjectSettings.globalize_path(TEST_FOLDER)
	# Nothing remembered yet: the defaults.
	assert_bool(JourneyReleasePlan.read_choices(folder_abs)["Lock"]).is_false()
	var choices: Dictionary = _split_choices()
	choices["Password"] = {"Salt": "aa", "Hash": "bb", "Rounds": 1}
	choices["UpdateFrom"] = 3
	choices["KeepNotes"] = true
	choices["PaidRoles"]["audio"] = "free"
	assert_bool(JourneyReleasePlan.write_choices(folder_abs, choices)).is_true()
	var remembered: Dictionary = JourneyReleasePlan.read_choices(folder_abs)
	assert_str(str(remembered["Format"])).is_equal(JourneyReleasePlan.FORMAT_SPLIT)
	assert_str(str(remembered["Password"]["Salt"])).is_equal("aa")
	assert_int(int(remembered["UpdateFrom"])).is_equal(3)
	assert_bool(remembered["KeepNotes"]).is_true()
	assert_str(str(remembered["PaidRoles"]["audio"])).is_equal("free")
	# The remembered choices sit beside the release records and are not taken for one.
	assert_array(JourneyRelease.released_revisions(folder_abs)).is_empty()


func test_the_journey_data_goes_in_the_full_file_or_the_scripts_pack() -> void:
	assert_str(JourneyReleasePlan.pack_of(JourneyReleasePlan.default_choices())).is_equal("full")
	assert_str(JourneyReleasePlan.pack_of(_split_choices())).is_equal("scripts")


func test_a_scripts_pack_is_locked_whatever_the_lock_box_says() -> void:
	var full: Dictionary = JourneyReleasePlan.default_choices()
	assert_bool(JourneyReleasePlan.is_locked(full)).is_false()
	full["Lock"] = true
	assert_bool(JourneyReleasePlan.is_locked(full)).is_true()
	assert_bool(JourneyReleasePlan.is_locked(_split_choices())).is_true()


func test_an_update_starts_only_from_a_revision_released_in_this_format() -> void:
	var choices: Dictionary = JourneyReleasePlan.default_choices()
	choices["UpdateFrom"] = 3
	assert_int(JourneyReleasePlan.update_from(choices, [2, 3, 4])).is_equal(3)
	assert_int(JourneyReleasePlan.update_from(choices, [4])).is_equal(0)
	choices["UpdateFrom"] = 0
	assert_int(JourneyReleasePlan.update_from(choices, [2, 3])).is_equal(0)


# ── What an export leaves out ────────────────────────────────────────────────


func test_builder_notes_are_counted_and_left_out() -> void:
	var journey: Dictionary = {"Name": "Part One", "Comments": [{}, {}], "Groups": [{}]}
	assert_int(JourneyReleasePlan.builder_note_count(journey)).is_equal(3)
	JourneyReleasePlan.leave_out_builder_notes(journey)
	assert_bool(journey.has("Comments")).is_false()
	assert_bool(journey.has("Groups")).is_false()
	assert_str(str(journey["Name"])).is_equal("Part One")
	assert_int(JourneyReleasePlan.builder_note_count(journey)).is_equal(0)


# ── File names ───────────────────────────────────────────────────────────────


func test_every_file_of_a_release_has_a_plain_name() -> void:
	assert_str(JourneyReleasePlan.file_name("Deep One", JourneyReleasePlan.KIND_FULL, 5)).is_equal(
		"Deep One r5.fhj"
	)
	(
		assert_str(JourneyReleasePlan.file_name("Deep One", JourneyReleasePlan.KIND_UPDATE, 5, 3))
		. is_equal("Deep One r3 to r5 (update).fhj")
	)
	(
		assert_str(JourneyReleasePlan.file_name("Deep One", JourneyReleasePlan.KIND_SCRIPTS, 5))
		. is_equal("Deep One r5 (scripts).fhj")
	)
	assert_str(JourneyReleasePlan.file_name("Deep One", JourneyReleasePlan.KIND_VIDEO, 5)).is_equal(
		"Deep One r5 (video).fhj"
	)
	(
		assert_str(
			JourneyReleasePlan.file_name("Deep One", JourneyReleasePlan.KIND_SCRIPTS_UPDATE, 5, 3)
		)
		. is_equal("Deep One r3 to r5 (scripts update).fhj")
	)
	(
		assert_str(
			JourneyReleasePlan.file_name("Deep One", JourneyReleasePlan.KIND_VIDEO_UPDATE, 5, 3)
		)
		. is_equal("Deep One r3 to r5 (video update).fhj")
	)


# The packager adds " (scripts).fhj" and the rest to the name it is given for a split.
func test_a_splits_base_name_gives_the_same_file_names() -> void:
	assert_str(JourneyReleasePlan.split_base_name("Deep One", 5) + " (scripts).fhj").is_equal(
		JourneyReleasePlan.file_name("Deep One", JourneyReleasePlan.KIND_SCRIPTS, 5)
	)
	(
		assert_str(JourneyReleasePlan.split_base_name("Deep One", 5, 3) + " (video update).fhj")
		. is_equal(
			JourneyReleasePlan.file_name("Deep One", JourneyReleasePlan.KIND_VIDEO_UPDATE, 5, 3)
		)
	)


# ── The halves of a split ────────────────────────────────────────────────────


func test_a_split_sells_what_the_author_chose_and_never_scene_video() -> void:
	var survey: Dictionary = _survey()
	var choices: Dictionary = _split_choices()
	choices["PaidRoles"]["image"] = "free"
	# Asking to sell scene video changes nothing.
	choices["PaidRoles"]["scene"] = "paid"
	var halves: Dictionary = JourneyReleasePlan.split_halves(
		survey["assets"], choices, survey["files"]
	)
	var paid: Array = []
	for file: Dictionary in halves["paid"]:
		paid.append(file["Name"])
	var free: Array = []
	for file: Dictionary in halves["free"]:
		free.append(file["Name"])
	assert_array(paid).contains_exactly_in_any_order(["content/scene.funscript"])
	assert_array(free).contains_exactly_in_any_order(
		["content/scene.mp4", "media/portrait.png", "media/cover.png"]
	)
	assert_bool(JourneyPackage.paid_pack_is_clean(halves["assets"])).is_true()
	# The journey's own asset list is left as it was.
	assert_str(str(survey["assets"][2]["pack"])).is_equal("paid")


func test_a_file_the_journey_names_but_does_not_have_is_missing() -> void:
	var survey: Dictionary = _survey()
	(survey["assets"] as Array).append({"rel": "content/lost.mp4", "role": "scene", "pack": "free"})
	assert_array(JourneyReleasePlan.missing_files(survey["assets"], survey["files"])).is_equal(
		["content/lost.mp4"]
	)
	(
		assert_array(JourneyReleasePlan.missing_files(_survey()["assets"], _survey()["files"]))
		. is_empty()
	)


# ── Preflight ────────────────────────────────────────────────────────────────


func test_a_first_self_contained_release_writes_one_file_with_everything() -> void:
	var report: Dictionary = JourneyReleasePlan.preflight(
		"Deep One", JourneyReleasePlan.default_choices(), _survey(), _first_release(), {}
	)
	assert_int((report["files"] as Array).size()).is_equal(1)
	var full: Dictionary = report["files"][0]
	assert_str(str(full["name"])).is_equal("Deep One r1.fhj")
	assert_int(int(full["bytes"])).is_equal(500000 + 2000 + 30000 + 40000 + 1000)
	assert_array(report["missing"]).is_empty()
	assert_int(int(report["notes_left_out"])).is_equal(3)
	assert_int(int(report["update_from"])).is_equal(0)


func test_keeping_builder_notes_leaves_none_out() -> void:
	var choices: Dictionary = JourneyReleasePlan.default_choices()
	choices["KeepNotes"] = true
	var report: Dictionary = JourneyReleasePlan.preflight(
		"Deep One", choices, _survey(), _first_release(), {}
	)
	assert_int(int(report["notes_left_out"])).is_equal(0)


# Revision 1 had the same video and cover, an older script and no portrait.
func test_an_update_carries_only_what_the_older_release_lacks() -> void:
	var choices: Dictionary = JourneyReleasePlan.default_choices()
	choices["UpdateFrom"] = 1
	var revision_one: Array = [
		_file("content/old_name.mp4", 500000, "video-a"),
		_file("content/scene.funscript", 1900, "script-old"),
		_file("media/cover.png", 40000, "cover-a"),
	]
	var standing: Dictionary = {
		"revision": 2, "released_before": false, "last_released": 1, "last_listing": revision_one
	}
	var report: Dictionary = JourneyReleasePlan.preflight(
		"Deep One", choices, _survey(), standing, {"full": [revision_one]}
	)
	assert_int((report["files"] as Array).size()).is_equal(2)
	var update: Dictionary = _written_named(report, JourneyReleasePlan.KIND_UPDATE)
	assert_str(str(update["name"])).is_equal("Deep One r1 to r2 (update).fhj")
	# The script and the portrait changed; the video only changed its name.
	assert_int(int(update["file_count"])).is_equal(2)
	assert_int(int(update["bytes"])).is_equal(2000 + 30000 + 1000)
	assert_int(int(report["changed_since_last"])).is_equal(2)
	assert_int(int(report["update_from"])).is_equal(1)


func test_a_split_release_writes_two_files_and_a_video_update_only_when_video_changed() -> void:
	var choices: Dictionary = _split_choices()
	choices["UpdateFrom"] = 1
	var older: Dictionary = {
		"scripts": [[_file("content/scene.funscript", 1900, "script-old")]],
		"video":
		[
			[
				_file("content/scene.mp4", 500000, "video-a"),
				_file("media/cover.png", 40000, "cover-a")
			]
		],
	}
	var standing: Dictionary = {
		"revision": 2, "released_before": false, "last_released": 1, "last_listing": []
	}
	var report: Dictionary = JourneyReleasePlan.preflight(
		"Deep One", choices, _survey(), standing, older
	)
	var kinds: Array = []
	for written: Dictionary in report["files"]:
		kinds.append(written["kind"])
	(
		assert_array(kinds)
		. contains_exactly(
			[
				JourneyReleasePlan.KIND_SCRIPTS,
				JourneyReleasePlan.KIND_VIDEO,
				JourneyReleasePlan.KIND_SCRIPTS_UPDATE,
			]
		)
	)
	var scripts: Dictionary = _written_named(report, JourneyReleasePlan.KIND_SCRIPTS)
	assert_int(int(scripts["bytes"])).is_equal(2000 + 30000 + 1000)
	var video: Dictionary = _written_named(report, JourneyReleasePlan.KIND_VIDEO)
	assert_int(int(video["bytes"])).is_equal(500000 + 40000)
	assert_bool(report["scene_video_in_paid"]).is_false()

	# With a changed scene video, the free video update is written too.
	(older["video"] as Array)[0] = [_file("content/scene.mp4", 400000, "video-old")]
	var with_new_video: Dictionary = JourneyReleasePlan.preflight(
		"Deep One", choices, _survey(), standing, older
	)
	var video_update: Dictionary = _written_named(
		with_new_video, JourneyReleasePlan.KIND_VIDEO_UPDATE
	)
	assert_str(str(video_update["name"])).is_equal("Deep One r1 to r2 (video update).fhj")
	assert_int(int(video_update["file_count"])).is_equal(2)


func test_the_preflight_reads_as_lines_the_author_can_check() -> void:
	var survey: Dictionary = _survey()
	(survey["assets"] as Array).append({"rel": "content/lost.mp4", "role": "scene", "pack": "free"})
	var choices: Dictionary = JourneyReleasePlan.default_choices()
	choices["Lock"] = true
	var standing: Dictionary = {
		"revision": 2, "released_before": true, "last_released": 2, "last_listing": survey["files"]
	}
	var report: Dictionary = JourneyReleasePlan.preflight("Deep One", choices, survey, standing, {})
	var text: String = "\n".join(
		PackedStringArray(JourneyReleasePlan.preflight_lines(report, choices, _plain_size))
	)
	assert_str(text).contains("Deep One r2.fhj")
	assert_str(text).contains("573000 bytes")
	assert_str(text).contains("content/lost.mp4")
	assert_str(text).contains("0 file(s) changed since revision 2")
	assert_str(text).contains("was released before")
	assert_str(text).contains("3 builder note(s) are left out")
	assert_str(text).contains("No password is set")
	# A first, unlocked release with nothing missing says so as plainly.
	var first: Dictionary = JourneyReleasePlan.preflight(
		"Deep One", JourneyReleasePlan.default_choices(), _survey(), _first_release(), {}
	)
	var first_text: String = "\n".join(
		PackedStringArray(
			JourneyReleasePlan.preflight_lines(
				first, JourneyReleasePlan.default_choices(), _plain_size
			)
		)
	)
	assert_str(first_text).contains("Every file the journey names is in its folder")
	assert_str(first_text).contains("first release")
	assert_str(first_text).contains("Not locked")
