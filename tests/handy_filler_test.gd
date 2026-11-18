extends GdUnitTestSuite

# The filler's trip to a WiFi Handy: a stroke can change far faster than the network can carry it, so uploads
# run one at a time and only the newest counts. Spinning Double or Nothing's wheel used to flood the device,
# and a superseded upload could send a stop that landed after the newest one.

const UPLOAD_SETTLE_MS: int = 1200
const FULL_LOOP_HALF_MS: int = 400
const PACE_ENDPOINT: String = "/hsp/playbackrate"


# HandyService with the network replaced: records every call and answers a frame later.
class FakeHandy:
	extends "res://Globals/HandyService.gd"

	var endpoints: Array[String] = []
	var plays: Array[Dictionary] = []
	var rates: Array[float] = []  # each change of pace asked of the device
	var answer_with_failure: bool = false
	var refuse_changes_of_pace: bool = false

	func _ready() -> void:
		_connected = true

	func _api_put(endpoint: String, payload: Dictionary) -> Dictionary:
		endpoints.append(endpoint)
		if endpoint == "/hsp/play":
			plays.append(payload)
		var changes_pace: bool = endpoint == "/hsp/playbackrate"
		if changes_pace:
			rates.append(float(payload["playback_rate"]))
		await get_tree().process_frame
		if changes_pace and refuse_changes_of_pace:
			return {}
		return {} if answer_with_failure else {"result": "ok"}


func _handy() -> FakeHandy:
	var handy: FakeHandy = auto_free(FakeHandy.new())
	add_child(handy)
	return handy


func _first_half_stroke_ms(play: Dictionary) -> int:
	var points: Array = play["add"]["points"]
	return int(points[1]["t"]) - int(points[0]["t"])


func test_a_burst_of_changes_uploads_the_newest_and_never_stops_the_device() -> void:
	var handy: FakeHandy = _handy()
	for half_ms: int in range(1000, 500, -10):
		handy.start_filler(0, 100, half_ms)
		await get_tree().process_frame
	handy.start_filler(0, 100, FULL_LOOP_HALF_MS)
	await await_millis(UPLOAD_SETTLE_MS)

	assert_bool(handy.endpoints.has("/hsp/stop")).is_false()
	# One script, then changes of pace: far fewer than were asked for, and the last of them is the newest.
	assert_int(handy.plays.size()).is_equal(1)
	assert_int(handy.rates.size()).is_less_equal(20)
	var half_stroke_now_ms: float = _first_half_stroke_ms(handy.plays[0]) / handy.rates[-1]
	assert_float(half_stroke_now_ms).is_equal_approx(float(FULL_LOOP_HALF_MS), 0.5)


func test_a_failed_upload_does_not_block_the_next_change() -> void:
	var handy: FakeHandy = _handy()
	handy.answer_with_failure = true
	handy.start_filler(0, 100, 1000)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_bool(handy.is_filler_active()).is_true()

	handy.answer_with_failure = false
	handy.start_filler(0, 100, FULL_LOOP_HALF_MS)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_int(_first_half_stroke_ms(handy.plays[-1])).is_equal(FULL_LOOP_HALF_MS)


# The stop goes out before the play in flight lands, so the device needs a second one after it.
func test_a_stop_during_an_upload_still_leaves_the_device_stopped() -> void:
	var handy: FakeHandy = _handy()
	handy.start_filler(0, 100, 1000)
	await get_tree().process_frame  # the setup has answered; the play is on its way
	await get_tree().process_frame
	handy.stop_filler()
	await await_millis(UPLOAD_SETTLE_MS)

	assert_bool(handy.is_filler_active()).is_false()
	assert_str(handy.endpoints[-1]).is_equal("/hsp/stop")


func test_easing_home_glides_to_the_middle_from_where_the_stroke_is() -> void:
	var handy: FakeHandy = _handy()
	handy.start_filler(0, 100, 1000)
	await await_millis(UPLOAD_SETTLE_MS)
	handy.ease_filler_home()
	await await_millis(UPLOAD_SETTLE_MS)

	var ease: Dictionary = handy.plays[-1]
	var points: Array = ease["add"]["points"]
	assert_bool(ease["loop"]).is_false()
	assert_int(points.size()).is_equal(2)
	assert_int(int(points[1]["x"])).is_equal(50)
	assert_bool(handy.is_filler_active()).is_false()
	assert_bool(handy.endpoints.has("/hsp/stop")).is_false()


# With nothing landed yet there's no stroke to glide from, so it simply stops.
func test_easing_home_before_anything_has_played_just_stops() -> void:
	var handy: FakeHandy = _handy()
	handy.start_filler(0, 100, 1000)
	handy.ease_filler_home()
	await await_millis(UPLOAD_SETTLE_MS)
	assert_str(handy.endpoints[-1]).is_equal("/hsp/stop")
	assert_bool(handy.is_filler_active()).is_false()


func test_a_walk_is_one_upload() -> void:
	var handy: FakeHandy = _handy()
	handy.start_filler(0, 100, 1000)
	await await_millis(UPLOAD_SETTLE_MS)
	var plays_before: int = handy.plays.size()
	handy.start_filler_walk(100, 260, 3400)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_int(handy.plays.size()).is_equal(plays_before + 1)
	assert_bool(handy.plays[-1]["loop"]).is_false()


func test_nothing_is_uploaded_while_a_round_owns_the_device() -> void:
	var handy: FakeHandy = _handy()
	handy._playing = true
	handy.start_filler(0, 100, 1000)
	handy.start_filler_walk(100, 260, 3400)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_array(handy.endpoints).is_empty()


# ── One request a change ─────────────────────────────────────────────────────


func _started(handy: FakeHandy, bottom: int, top: int, half_ms: int) -> void:
	handy.start_filler(bottom, top, half_ms)
	await await_millis(UPLOAD_SETTLE_MS)
	handy.endpoints.clear()


# The same stroke at another pace needs no script: the device is only told the rate, and carries on from where it is.
func test_a_change_of_pace_alone_is_one_small_request() -> void:
	var handy: FakeHandy = _handy()
	await _started(handy, 0, 100, 1000)
	handy.start_filler(0, 100, 500)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_array(handy.endpoints).is_equal([PACE_ENDPOINT])
	assert_float(handy.rates[-1]).is_equal_approx(2.0, 0.001)
	# The rate is always against the script the device holds, not against the pace before.
	handy.start_filler(0, 100, 2000)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_float(handy.rates[-1]).is_equal_approx(0.5, 0.001)
	assert_int(handy.plays.size()).is_equal(1)


func test_a_change_of_length_is_one_request_with_no_new_set_up() -> void:
	var handy: FakeHandy = _handy()
	await _started(handy, 40, 60, 1000)
	handy.start_filler(20, 80, 1000)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_array(handy.endpoints).is_equal(["/hsp/play"])
	assert_int(int(handy.plays[-1]["add"]["points"][1]["x"])).is_equal(80)


func test_a_pace_too_far_from_the_scripts_own_is_sent_as_a_script() -> void:
	var handy: FakeHandy = _handy()
	await _started(handy, 0, 100, 4000)
	handy.start_filler(0, 100, 400)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_array(handy.endpoints).is_equal(["/hsp/play"])
	assert_int(_first_half_stroke_ms(handy.plays[-1])).is_equal(400)


# A device that won't take the rate still ends up at the pace asked for.
func test_a_refused_change_of_pace_sends_the_whole_stroke() -> void:
	var handy: FakeHandy = _handy()
	await _started(handy, 0, 100, 1000)
	handy.refuse_changes_of_pace = true
	handy.start_filler(0, 100, 500)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_array(handy.endpoints).is_equal([PACE_ENDPOINT, "/hsp/setup", "/hsp/play"])
	assert_int(_first_half_stroke_ms(handy.plays[-1])).is_equal(500)


# The stroke's place is reckoned at the rate it has been playing, so a later script carries on from the right spot.
func test_the_clock_runs_at_the_rate_the_device_was_told() -> void:
	var handy: FakeHandy = _handy()
	handy._filler_live = {"points": HandyPoints.stroke_cycle(0, 100, 1000), "loop": true}
	handy._filler_live_rate = 2.0
	handy._filler_clock_base_ms = 100
	handy._filler_clock_base_at_ms = Time.get_ticks_msec() - 300
	assert_int(handy._filler_clock_ms()).is_between(700, 760)


func test_a_stroke_told_ahead_is_one_script_that_ends_still() -> void:
	var handy: FakeHandy = _handy()
	await _started(handy, 0, 100, 1000)
	handy.start_filler_timed([[600, 2000]])
	await await_millis(UPLOAD_SETTLE_MS)
	assert_array(handy.endpoints).is_equal(["/hsp/play"])
	var told: Dictionary = handy.plays[-1]
	assert_bool(told["loop"]).is_false()
	assert_int(int(told["add"]["points"][-1]["t"])).is_equal(2000)
	assert_bool(handy.is_filler_active()).is_true()


# A round's own session is not the filler's: after one, the filler sets up again.
func test_after_a_stop_the_next_stroke_sets_up_again() -> void:
	var handy: FakeHandy = _handy()
	await _started(handy, 0, 100, 1000)
	handy.stop_filler()
	await await_millis(UPLOAD_SETTLE_MS)
	handy.endpoints.clear()
	handy.start_filler(0, 100, 1000)
	await await_millis(UPLOAD_SETTLE_MS)
	assert_array(handy.endpoints).is_equal(["/hsp/setup", "/hsp/play"])
