extends GdUnitTestSuite

# JourneySeal: a locked journey's data is kept sealed, an altered seal is refused, and the author's
# password turns a sealed copy back into an ordinary journey.

const TEST_FOLDER: String = "user://test_journey_seal"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_FOLDER))


func after_test() -> void:
	JourneyData.delete_dir_recursive(ProjectSettings.globalize_path(TEST_FOLDER))


func _journey() -> Dictionary:
	return {
		"Name": "Part One",
		"JourneyId": "j_part1",
		"Format": 2,
		"Start": "n_start",
		"Nodes": {"n_start": {"type": "round", "data": {"name": "Warm Up"}, "out": []}},
	}


func _sealed_journey(password: String = "") -> Dictionary:
	var journey: Dictionary = _journey()
	JourneySeal.mark_sealed(journey, JourneySeal.password_record(password))
	return journey


func _journey_path() -> String:
	return TEST_FOLDER.path_join("journey.json")


# Flips one character of the envelope's sealed text, leaving it valid base64 of the same length.
func _with_one_character_changed(envelope_text: String) -> String:
	var envelope: Dictionary = JSON.parse_string(envelope_text)
	var sealed_text: String = str(envelope[JourneySeal.ENVELOPE_DATA])
	var middle: int = sealed_text.length() / 2
	var replacement: String = "A" if sealed_text[middle] != "A" else "B"
	envelope[JourneySeal.ENVELOPE_DATA] = (
		sealed_text.substr(0, middle) + replacement + sealed_text.substr(middle + 1)
	)
	return JSON.stringify(envelope)


# ── Sealing bytes ────────────────────────────────────────────────────────────


func test_sealed_bytes_open_to_what_was_sealed() -> void:
	var plain: PackedByteArray = "the journey's data, in full".to_utf8_buffer()
	var sealed: PackedByteArray = JourneySeal.seal_bytes(plain)
	assert_bool(sealed.is_empty()).is_false()
	assert_that(JourneySeal.open_bytes(sealed)).is_equal(plain)


func test_every_length_around_a_block_survives() -> void:
	for length: int in range(1, 40):
		var plain: PackedByteArray = "x".repeat(length).to_utf8_buffer()
		assert_that(JourneySeal.open_bytes(JourneySeal.seal_bytes(plain))).is_equal(plain)


func test_sealing_the_same_bytes_twice_gives_different_bytes() -> void:
	var plain: PackedByteArray = "same".to_utf8_buffer()
	assert_that(JourneySeal.seal_bytes(plain)).is_not_equal(JourneySeal.seal_bytes(plain))


func test_one_changed_byte_anywhere_is_refused() -> void:
	var sealed: PackedByteArray = JourneySeal.seal_bytes("the journey's data".to_utf8_buffer())
	for position: int in [0, 15, 16, sealed.size() / 2, sealed.size() - 33, sealed.size() - 1]:
		var altered: PackedByteArray = sealed.duplicate()
		altered[position] = altered[position] ^ 1
		assert_bool(JourneySeal.open_bytes(altered).is_empty()).is_true()


func test_bytes_that_are_not_sealed_bytes_are_refused() -> void:
	assert_bool(JourneySeal.open_bytes(PackedByteArray()).is_empty()).is_true()
	assert_bool(JourneySeal.open_bytes("far too short".to_utf8_buffer()).is_empty()).is_true()
	var cut_short: PackedByteArray = JourneySeal.seal_bytes("the journey's data".to_utf8_buffer())
	cut_short.resize(cut_short.size() - 16)
	assert_bool(JourneySeal.open_bytes(cut_short).is_empty()).is_true()
	assert_bool(JourneySeal.seal_bytes(PackedByteArray()).is_empty()).is_true()


# ── The journey file ─────────────────────────────────────────────────────────


func test_an_ordinary_journey_is_written_and_read_as_plain_json() -> void:
	var text: String = JourneySeal.text_for_file(_journey())
	assert_str(text).contains("Warm Up")
	var read: Dictionary = JourneySeal.data_from_text(text)
	assert_bool(read["broken"]).is_false()
	assert_str(str(read["data"]["Name"])).is_equal("Part One")
	assert_bool(JourneySeal.is_sealed(read["data"])).is_false()
	assert_bool((read["data"] as Dictionary).has("Locked")).is_false()


func test_a_sealed_journey_shows_nothing_of_itself_on_disk() -> void:
	var text: String = JourneySeal.text_for_file(_sealed_journey())
	assert_str(text).not_contains("Warm Up")
	assert_str(text).not_contains("Part One")
	assert_str(text).not_contains("Locked")
	var on_disk: Dictionary = JSON.parse_string(text)
	assert_bool(JourneySeal.is_envelope(on_disk)).is_true()
	assert_array(on_disk.keys()).contains_exactly_in_any_order(["Sealed", "Data"])


func test_a_sealed_journey_reads_back_whole_locked_and_sealed() -> void:
	var read: Dictionary = JourneySeal.data_from_text(JourneySeal.text_for_file(_sealed_journey()))
	assert_bool(read["broken"]).is_false()
	var journey: Dictionary = read["data"]
	assert_str(str(journey["Name"])).is_equal("Part One")
	assert_str(str(journey["Nodes"]["n_start"]["data"]["name"])).is_equal("Warm Up")
	assert_bool(bool(journey["Locked"])).is_true()
	assert_bool(JourneySeal.is_sealed(journey)).is_true()
	# Written again, it is sealed again.
	assert_str(JourneySeal.text_for_file(journey)).not_contains("Warm Up")


func test_an_altered_sealed_journey_is_broken_and_gives_no_data() -> void:
	var altered: String = _with_one_character_changed(JourneySeal.text_for_file(_sealed_journey()))
	var read: Dictionary = JourneySeal.data_from_text(altered)
	assert_bool(read["broken"]).is_true()
	assert_bool((read["data"] as Dictionary).is_empty()).is_true()
	# An envelope with its sealed text removed is broken too, not an unlocked journey.
	var emptied: Dictionary = JourneySeal.data_from_text('{"Sealed": 1, "Data": ""}')
	assert_bool(emptied["broken"]).is_true()


func test_text_that_is_not_a_journey_is_empty_and_not_broken() -> void:
	for text: String in ["", "not json", "[1, 2]"]:
		var read: Dictionary = JourneySeal.data_from_text(text)
		assert_bool(read["broken"]).is_false()
		assert_bool((read["data"] as Dictionary).is_empty()).is_true()


# The old lock is a line in plain text. It keeps working as it did, and is not a seal.
func test_a_journey_locked_with_the_old_flag_stays_plain() -> void:
	var flagged: Dictionary = _journey()
	flagged["Locked"] = true
	var read: Dictionary = JourneySeal.data_from_text(JourneySeal.text_for_file(flagged))
	assert_bool(bool(read["data"]["Locked"])).is_true()
	assert_bool(JourneySeal.is_sealed(read["data"])).is_false()


# Only an envelope makes a journey sealed. A line typed into a plain file does not.
func test_a_plain_file_cannot_claim_to_be_sealed_or_carry_a_password() -> void:
	var forged: Dictionary = _journey()
	forged["Sealed"] = true
	forged[JourneySeal.PASSWORD_KEY] = {"Salt": "00", "Hash": "00", "Rounds": 1}
	var read: Dictionary = JourneySeal.data_from_text(JSON.stringify(forged))
	assert_bool(JourneySeal.is_sealed(read["data"])).is_false()
	assert_bool((read["data"] as Dictionary).has(JourneySeal.PASSWORD_KEY)).is_false()


func test_a_password_record_asking_for_absurd_work_is_refused() -> void:
	var record: Dictionary = JourneySeal.password_record("open sesame")
	record["Rounds"] = JourneySeal.MOST_PASSWORD_ROUNDS + 1
	assert_bool(JourneySeal.password_matches(record, "open sesame")).is_false()


func test_a_sealed_journey_file_is_written_and_read() -> void:
	assert_bool(JourneySeal.write_file(_journey_path(), _sealed_journey())).is_true()
	var read: Dictionary = JourneySeal.read_file(_journey_path())
	assert_bool(read["broken"]).is_false()
	assert_bool(JourneySeal.is_sealed(read["data"])).is_true()
	var missing: Dictionary = JourneySeal.read_file(TEST_FOLDER.path_join("none.json"))
	assert_bool(missing["broken"]).is_false()
	assert_bool((missing["data"] as Dictionary).is_empty()).is_true()


func test_unlocked_data_has_no_lock_seal_or_password() -> void:
	var sealed: Dictionary = _sealed_journey("open sesame")
	var plain: Dictionary = JourneySeal.unlocked(sealed)
	assert_bool(plain.has("Locked")).is_false()
	assert_bool(plain.has("Sealed")).is_false()
	assert_bool(plain.has(JourneySeal.PASSWORD_KEY)).is_false()
	assert_str(str(plain["Name"])).is_equal("Part One")
	# The sealed data it was made from is left as it was.
	assert_bool(JourneySeal.is_sealed(sealed)).is_true()


# ── The password ─────────────────────────────────────────────────────────────


# Checked against the published PBKDF2-HMAC-SHA256 values for "password" and "salt".
func test_the_password_hash_is_standard_pbkdf2() -> void:
	var salt: PackedByteArray = "salt".to_utf8_buffer()
	assert_str(JourneySeal.stretched_hash("password", salt, 1).hex_encode()).is_equal(
		"120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"
	)
	assert_str(JourneySeal.stretched_hash("password", salt, 2).hex_encode()).is_equal(
		"ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43"
	)
	assert_str(JourneySeal.stretched_hash("password", salt, 4096).hex_encode()).is_equal(
		"c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a"
	)


func test_a_password_record_holds_no_password_and_matches_only_it() -> void:
	var record: Dictionary = JourneySeal.password_record("open sesame")
	assert_str(JSON.stringify(record)).not_contains("open sesame")
	assert_bool(JourneySeal.password_matches(record, "open sesame")).is_true()
	assert_bool(JourneySeal.password_matches(record, "Open Sesame")).is_false()
	assert_bool(JourneySeal.password_matches(record, "")).is_false()
	# The same password twice gives two different records.
	assert_str(str(JourneySeal.password_record("open sesame")["Hash"])).is_not_equal(
		str(record["Hash"])
	)


func test_no_password_gives_no_record_and_nothing_matches_one() -> void:
	assert_bool(JourneySeal.password_record("").is_empty()).is_true()
	assert_bool(JourneySeal.password_matches({}, "anything")).is_false()
	assert_bool(JourneySeal.password_matches({"Salt": "00", "Hash": "00"}, "anything")).is_false()
	assert_bool(JourneySeal.has_password(_sealed_journey())).is_false()
	assert_bool(JourneySeal.has_password(_sealed_journey("open sesame"))).is_true()


# ── Unlocking ────────────────────────────────────────────────────────────────


func test_the_right_password_turns_a_sealed_copy_into_an_ordinary_journey() -> void:
	JourneySeal.write_file(_journey_path(), _sealed_journey("open sesame"))
	assert_str(JourneySeal.unlock_file(_journey_path(), "open sesame")).is_equal(
		JourneySeal.UNLOCKED
	)
	var journey: Dictionary = JourneySeal.read_file(_journey_path())["data"]
	assert_str(str(journey["Name"])).is_equal("Part One")
	assert_bool(JourneySeal.is_sealed(journey)).is_false()
	assert_bool(journey.has("Locked")).is_false()
	assert_bool(journey.has(JourneySeal.PASSWORD_KEY)).is_false()


func test_a_wrong_password_leaves_the_copy_sealed() -> void:
	JourneySeal.write_file(_journey_path(), _sealed_journey("open sesame"))
	assert_str(JourneySeal.unlock_file(_journey_path(), "guess")).is_equal(
		JourneySeal.REFUSED_WRONG_PASSWORD
	)
	assert_bool(JourneySeal.is_sealed(JourneySeal.read_file(_journey_path())["data"])).is_true()


func test_a_copy_sealed_without_a_password_cannot_be_unlocked() -> void:
	JourneySeal.write_file(_journey_path(), _sealed_journey())
	assert_str(JourneySeal.unlock_file(_journey_path(), "anything")).is_equal(
		JourneySeal.REFUSED_NO_PASSWORD
	)
	JourneySeal.write_file(_journey_path(), _journey())
	assert_str(JourneySeal.unlock_file(_journey_path(), "anything")).is_equal(
		JourneySeal.REFUSED_NOT_SEALED
	)


# ── A sealed package ─────────────────────────────────────────────────────────


func test_a_sealed_package_needs_a_build_that_reads_seals() -> void:
	assert_str(JourneySeal.min_version_for_sealed("")).is_equal(JourneySeal.MIN_APP_VERSION)
	assert_str(JourneySeal.min_version_for_sealed("0.6.0")).is_equal(JourneySeal.MIN_APP_VERSION)
	assert_str(JourneySeal.min_version_for_sealed("1.2.0")).is_equal("1.2.0")


func test_versions_are_compared_number_by_number() -> void:
	assert_bool(JourneySeal.is_version_newer("0.10", "0.9.4")).is_true()
	assert_bool(JourneySeal.is_version_newer("0.9.4", "0.9.4")).is_false()
	assert_bool(JourneySeal.is_version_newer("v0.9", "0.9.0")).is_false()
