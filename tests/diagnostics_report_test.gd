extends GdUnitTestSuite

# What a diagnostics export takes out of a player's files, and how its pages read (DiagnosticsReport).


func test_a_keys_value_is_removed_from_the_settings() -> void:
	var settings: String = (
		"\n"
		. join(
			[
				"[handy]",
				'connection_key="AbC123"',
				"delay_ms=40",
				"[stash]",
				'api_key="eyJhbGciOi"',
				'address="http://192.168.1.5:9999"',
			]
		)
	)
	var cleaned: String = DiagnosticsReport.settings_without_secrets(settings)
	assert_str(cleaned).not_contains("AbC123")
	assert_str(cleaned).not_contains("eyJhbGciOi")
	assert_str(cleaned).contains('connection_key="<removed>"')
	assert_str(cleaned).contains('api_key="<removed>"')
	assert_str(cleaned).contains("delay_ms=40")
	assert_str(cleaned).contains("[stash]")
	assert_str(cleaned).contains('address="http://192.168.1.5:9999"')


# By name, so a key added later is removed too; a setting that merely has "key" in it is not one.
func test_a_secret_is_told_by_its_name() -> void:
	for secret: String in ["connection_key", "api_key", "key", "access_token", "password"]:
		assert_bool(DiagnosticsReport.is_secret_name(secret)).is_true()
	for plain: String in ["hotkey", "keyboard_layout", "delay_ms", "address", "tokens_shown"]:
		assert_bool(DiagnosticsReport.is_secret_name(plain)).is_false()


func test_the_user_name_is_taken_out_of_paths() -> void:
	var cleaned: String = DiagnosticsReport.without_user_name(
		"opened C:/Users/Mason/Videos/a.mp4 and C:\\Users\\Mason\\b.mp4 and /home/mason/c.mp4",
		"Mason"
	)
	assert_str(cleaned).is_equal(
		"opened C:/Users/<user>/Videos/a.mp4 and C:\\Users\\<user>\\b.mp4 and /home/<user>/c.mp4"
	)


# Only the folder after Users or home: a journey or a file that happens to carry the name stays.
func test_the_name_elsewhere_is_left_alone() -> void:
	var line: String = "G:/journeys/Mason's Journey/Masonry.mp4"
	assert_str(DiagnosticsReport.without_user_name(line, "Mason")).is_equal(line)
	assert_str(DiagnosticsReport.without_user_name("C:/Users/Masonry/a", "Mason")).is_equal(
		"C:/Users/Masonry/a"
	)
	assert_str(DiagnosticsReport.without_user_name("C:/Users/Mason/a", "")).is_equal(
		"C:/Users/Mason/a"
	)


func test_a_name_with_marks_in_it_is_matched_letter_for_letter() -> void:
	assert_str(DiagnosticsReport.without_user_name("C:/Users/a.b (c)/x", "a.b (c)")).is_equal(
		"C:/Users/<user>/x"
	)
	assert_str(DiagnosticsReport.without_user_name("C:/Users/aXb (c)/x", "a.b (c)")).is_equal(
		"C:/Users/aXb (c)/x"
	)


func test_a_key_in_a_logged_address_is_removed() -> void:
	var cleaned: String = DiagnosticsReport.without_keys_in_addresses(
		"GET http://host:9999/scene/4/stream?apikey=SECRET1&start=0 then ?token=SECRET2"
	)
	assert_str(cleaned).not_contains("SECRET1")
	assert_str(cleaned).not_contains("SECRET2")
	assert_str(cleaned).contains("apikey=<removed>&start=0")


func test_the_summary_is_one_line_a_fact() -> void:
	(
		assert_str(DiagnosticsReport.summary_text([["Version", "1.0"], ["Screen", "1920 x 1080"]]))
		. is_equal("Version: 1.0\nScreen: 1920 x 1080\n")
	)


func test_the_last_run_is_the_latest_by_date() -> void:
	var boards: Array = [
		{"folder": "first", "runs": [{"date": "2026-12-01T10:00:00", "score": 1}]},
		{
			"folder": "second",
			"runs":
			[
				{"date": "2026-12-09T09:00:00", "score": 2},
				{"date": "2026-12-10T08:00:00", "score": 3}
			],
		},
	]
	var latest: Dictionary = DiagnosticsReport.latest_run(boards)
	assert_str(latest["folder"]).is_equal("second")
	assert_int(int((latest["run"] as Dictionary)["score"])).is_equal(3)
	assert_dict(DiagnosticsReport.latest_run([])).is_empty()
	assert_dict(DiagnosticsReport.latest_run([{"folder": "none", "runs": []}])).is_empty()


func test_the_file_name_has_nothing_windows_refuses() -> void:
	var name: String = DiagnosticsReport.zip_name(
		{"year": 2026, "month": 12, "day": 10, "hour": 9, "minute": 5, "second": 7}
	)
	assert_str(name).is_equal("FHJ diagnostics 2026-12-10 09.05.07.zip")
	assert_bool(name.is_valid_filename()).is_true()


func test_windows_11_is_named_by_its_build() -> void:
	assert_str(DiagnosticsReport.system_name("Windows", "10.0.26200")).is_equal(
		"Windows 11 (10.0.26200)"
	)
	assert_str(DiagnosticsReport.system_name("Windows", "10.0.19045")).is_equal(
		"Windows 10 (10.0.19045)"
	)
	assert_str(DiagnosticsReport.system_name("Linux", "6.8")).is_equal("Linux 6.8")


func test_a_runs_whole_numbers_are_whole() -> void:
	var run: Dictionary = DiagnosticsReport.with_whole_numbers(
		{"score": 1596.0, "completed": true, "date": "2026-12-10", "ratio": 0.5}
	)
	assert_str(str(run["score"])).is_equal("1596")
	assert_bool(run["completed"]).is_true()
	assert_float(run["ratio"]).is_equal(0.5)
