extends GdUnitTestSuite

# PackCopy: the part of writing a package that copies the journey's files in, which runs on a thread of
# its own. Run here on the test's own thread: what it writes and reports is the same either way.

const TEST_DIR: String = "user://test_pack_copy"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))


func after_test() -> void:
	JourneyData.delete_dir_recursive(ProjectSettings.globalize_path(TEST_DIR))


func _source(file_name: String, text: String) -> Dictionary:
	var path: String = ProjectSettings.globalize_path(TEST_DIR.path_join(file_name))
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return {"rel": "content/" + file_name, "abs": path, "size": text.length()}


func _package() -> FileAccess:
	return FileAccess.open(
		ProjectSettings.globalize_path(TEST_DIR.path_join("out.fhj")), FileAccess.WRITE_READ
	)


func test_each_file_is_copied_where_the_index_says() -> void:
	var package: FileAccess = _package()
	package.store_string("HEAD")  # whatever the package starts with: offsets count from its start
	var copy: PackCopy = PackCopy.new(
		package, [_source("a.txt", "alpha"), _source("b.txt", "bravo!")]
	)
	var result: Dictionary = copy.run()
	assert_bool(bool(result["ok"])).is_true()
	assert_int(copy.copied_bytes()).is_equal(11)
	var files: Array = result["files"]
	assert_array(files).has_size(2)
	assert_dict(files[0]).is_equal({"name": "content/a.txt", "offset": 4, "size": 5})
	assert_dict(files[1]).is_equal({"name": "content/b.txt", "offset": 9, "size": 6})
	package.seek(9)
	assert_str(package.get_buffer(6).get_string_from_utf8()).is_equal("bravo!")
	package.close()


# A file that vanished between listing and copying is left out, not an error.
func test_a_file_gone_since_it_was_listed_is_left_out() -> void:
	var package: FileAccess = _package()
	var gone: Dictionary = {"rel": "content/gone.txt", "abs": "C:/no/such/file.txt", "size": 10}
	var result: Dictionary = PackCopy.new(package, [gone, _source("a.txt", "alpha")]).run()
	assert_bool(bool(result["ok"])).is_true()
	assert_array(result["files"]).has_size(1)
	package.close()


# A file that shrank after it was measured is listed at the size that was written.
func test_a_file_that_shrank_is_listed_at_its_written_size() -> void:
	var package: FileAccess = _package()
	var shrunk: Dictionary = _source("a.txt", "abc")
	shrunk["size"] = 100
	var result: Dictionary = PackCopy.new(package, [shrunk]).run()
	assert_bool(bool(result["ok"])).is_true()
	assert_int(int((result["files"][0] as Dictionary)["size"])).is_equal(3)
	package.close()


# The way an export runs it: on a thread, polled until it is done, then finished once.
func test_a_copy_on_its_own_thread_finishes_with_the_same_result() -> void:
	var package: FileAccess = _package()
	var copy: PackCopy = PackCopy.new(package, [_source("a.txt", "alpha")])
	assert_int(copy.start()).is_equal(OK)
	var waited_ms: int = 0
	while copy.is_running() and waited_ms < 5000:
		await await_millis(10)
		waited_ms += 10
	var result: Dictionary = copy.finish()
	assert_bool(bool(result["ok"])).is_true()
	assert_array(result["files"]).has_size(1)
	# Finishing again gives the same result rather than waiting on a thread that is gone.
	assert_dict(copy.finish()).is_equal(result)
	package.close()


func test_a_cancelled_copy_stops_and_says_so() -> void:
	var package: FileAccess = _package()
	var copy: PackCopy = PackCopy.new(package, [_source("a.txt", "alpha")])
	copy.cancel()
	var result: Dictionary = copy.run()
	assert_bool(bool(result["ok"])).is_false()
	assert_bool(bool(result["cancelled"])).is_true()
	assert_int(copy.copied_bytes()).is_equal(0)
	package.close()
