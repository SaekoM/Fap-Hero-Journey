extends GdUnitTestSuite

# Red Light, Green Light: the pure game (RedLightGame), what its view asks of the device, and how it sits in the
# library. Nothing here reaches hardware.

const RecordingDevice = preload("res://tests/recording_device.gd")

const MANY_SEEDS: int = 40
# Lights of one fixed length each, so a test knows where it stands.
const STEADY: Dictionary = {
	"green_min_ms": 2000,
	"green_max_ms": 2000,
	"red_min_ms": 1500,
	"red_max_ms": 1500,
	"grace_ms": 300,
	"distance_s": 10,
	"time_limit_s": 60,
	"setback_pct": 20,
}


func _steady(changes: Dictionary = {}) -> RedLightGame:
	var knobs: Dictionary = STEADY.duplicate()
	knobs.merge(changes, true)
	return RedLightGame.new(knobs, 1)


# ── The creator's settings ───────────────────────────────────────────────────


func test_the_longest_light_is_never_shorter_than_the_shortest() -> void:
	var knobs: Dictionary = RedLightGame.normalize_knobs(
		{"green_min_ms": 4000, "green_max_ms": 2000, "red_min_ms": 3000, "red_max_ms": 1000}
	)
	assert_int(int(knobs["green_max_ms"])).is_equal(4000)
	assert_int(int(knobs["red_max_ms"])).is_equal(3000)


func test_a_setback_can_be_the_whole_track() -> void:
	assert_int(int(RedLightGame.normalize_knobs({"setback_pct": 100})["setback_pct"])).is_equal(100)
	assert_int(int(RedLightGame.normalize_knobs({"setback_pct": 400})["setback_pct"])).is_equal(100)
	assert_int(int(RedLightGame.normalize_knobs({"setback_pct": 0})["setback_pct"])).is_equal(5)


# ── The lights ───────────────────────────────────────────────────────────────


func test_the_game_opens_on_green_for_at_least_a_second() -> void:
	for seed_value: int in MANY_SEEDS:
		var game: RedLightGame = RedLightGame.new(
			{"green_min_ms": 1000, "green_max_ms": 1000, "warning_ms": 0}, seed_value
		)
		assert_str(game.light).is_equal(RedLightGame.GREEN)
		game.tick(RedLightGame.FIRST_GREEN_AT_LEAST_MS - 20.0, false)
		assert_str(game.light).is_equal(RedLightGame.GREEN)


func test_green_turns_red_and_red_turns_green() -> void:
	var game: RedLightGame = _steady()
	var events: Array[String] = game.tick(2010.0, false)
	assert_str(game.light).is_equal(RedLightGame.RED)
	assert_array(events).contains([RedLightGame.EVENT_LIGHT])
	game.tick(1510.0, false)
	assert_str(game.light).is_equal(RedLightGame.GREEN)


func test_a_warning_comes_at_the_end_of_a_green() -> void:
	var game: RedLightGame = _steady({"warning_ms": 500})
	game.tick(1400.0, false)
	assert_str(game.light).is_equal(RedLightGame.GREEN)
	game.tick(200.0, false)
	assert_str(game.light).is_equal(RedLightGame.AMBER)
	game.tick(500.0, false)
	assert_str(game.light).is_equal(RedLightGame.RED)


func test_the_same_seed_gives_the_same_lights_whatever_the_player_does() -> void:
	var knobs: Dictionary = {"green_min_ms": 1000, "green_max_ms": 4000, "time_limit_s": 30}
	var still: RedLightGame = RedLightGame.new(knobs, 5)
	var reckless: RedLightGame = RedLightGame.new(knobs, 5)
	for _step in 1500:
		still.tick(10.0, false)
		reckless.tick(10.0, true)
		assert_str(still.light).is_equal(reckless.light)
		if still.is_finished() or reckless.is_finished():
			break


# ── Moving and being caught ──────────────────────────────────────────────────


func test_holding_on_green_moves_the_player() -> void:
	var game: RedLightGame = _steady()
	game.tick(1000.0, true)
	assert_float(game.position_share()).is_equal_approx(0.1, 0.005)
	game.tick(500.0, false)
	assert_float(game.position_share()).is_equal_approx(0.1, 0.005)


func test_the_player_may_move_through_a_warning() -> void:
	var game: RedLightGame = _steady({"warning_ms": 1000})
	game.tick(1900.0, true)
	assert_str(game.light).is_equal(RedLightGame.AMBER)
	assert_float(game.position_share()).is_equal_approx(0.19, 0.005)
	assert_int(game.catches).is_equal(0)


func test_letting_go_within_the_grace_is_safe() -> void:
	var game: RedLightGame = _steady()
	game.tick(2000.0, true)
	game.tick(200.0, true)  # red has shown, and the player is still letting go
	assert_str(game.light).is_equal(RedLightGame.RED)
	game.tick(1000.0, false)
	assert_int(game.catches).is_equal(0)


func test_still_holding_when_the_grace_runs_out_is_caught() -> void:
	var game: RedLightGame = _steady()
	game.tick(2000.0, true)
	var before: float = game.position_share()
	var events: Array[String] = game.tick(400.0, true)
	assert_int(game.catches).is_equal(1)
	assert_array(events).contains([RedLightGame.EVENT_CAUGHT])
	assert_float(game.position_share()).is_equal_approx(maxf(0.0, before - 0.2), 0.01)


# A press that begins during a red is caught at once, grace or not.
func test_pressing_during_a_red_is_caught_at_once() -> void:
	var game: RedLightGame = _steady()
	game.tick(2050.0, false)
	assert_str(game.light).is_equal(RedLightGame.RED)
	game.tick(20.0, true)
	assert_int(game.catches).is_equal(1)


func test_one_mistake_is_one_catch() -> void:
	var game: RedLightGame = _steady()
	game.tick(2000.0, true)
	game.tick(1400.0, true)  # held right through the red
	assert_int(game.catches).is_equal(1)
	# Still held into the next green: nothing moves until the player has let go.
	var before: float = game.position_share()
	game.tick(600.0, true)
	assert_float(game.position_share()).is_equal_approx(before, 0.001)
	game.tick(20.0, false)
	game.tick(200.0, true)
	assert_bool(game.position_share() > before).is_true()


func test_a_setback_never_takes_the_player_behind_the_start() -> void:
	var game: RedLightGame = _steady({"setback_pct": 100})
	game.tick(2000.0, true)
	game.tick(400.0, true)
	assert_float(game.position_share()).is_equal(0.0)


func test_the_players_assist_gives_more_grace_and_half_the_setback() -> void:
	var assisted: RedLightGame = RedLightGame.new(STEADY, 1, 1.5)
	assisted.tick(2000.0, true)
	assisted.tick(400.0, true)  # past a 300 ms grace, inside a 450 ms one
	assert_int(assisted.catches).is_equal(0)
	var before: float = assisted.position_share()
	assisted.tick(100.0, true)
	assert_int(assisted.catches).is_equal(1)
	assert_float(assisted.position_share()).is_equal_approx(before - 0.1, 0.01)


# ── Ending and scoring ───────────────────────────────────────────────────────


func test_reaching_the_finish_ends_the_game() -> void:
	var game: RedLightGame = RedLightGame.new(
		{"green_min_ms": 6000, "green_max_ms": 6000, "distance_s": 8, "time_limit_s": 60}, 1
	)
	game.tick(5900.0, true)
	game.tick(200.0, false)
	while game.light != RedLightGame.GREEN:
		game.tick(50.0, false)
	var events: Array[String] = game.tick(3000.0, true)
	assert_bool(game.is_finished()).is_true()
	assert_str(game.end_reason).is_equal(RedLightGame.END_FINISHED)
	assert_array(events).contains([RedLightGame.EVENT_ENDED])
	assert_int(game.score()).is_equal(100)


func test_running_out_of_time_ends_the_game() -> void:
	var game: RedLightGame = _steady({"time_limit_s": 20})
	game.tick(21000.0, false)
	assert_str(game.end_reason).is_equal(RedLightGame.END_TIME_UP)
	assert_int(game.score()).is_equal(0)
	# Nothing more happens once it is over.
	assert_array(game.tick(1000.0, true)).is_empty()


func test_finishing_always_beats_not_finishing() -> void:
	assert_int(RedLightGame.score_for(true, 1.0, 0)).is_equal(100)
	assert_int(RedLightGame.score_for(true, 1.0, 2)).is_equal(80)
	assert_int(RedLightGame.score_for(true, 1.0, 30)).is_equal(RedLightGame.LOWEST_FINISHED_SCORE)
	assert_int(RedLightGame.score_for(false, 0.5, 0)).is_equal(25)
	var best_unfinished: int = RedLightGame.score_for(false, 0.999, 0)
	assert_bool(best_unfinished <= RedLightGame.LOWEST_FINISHED_SCORE).is_true()


func test_a_slow_frame_cannot_carry_a_hold_through_a_red() -> void:
	var game: RedLightGame = _steady()
	game.tick(5000.0, true)  # one long frame across a green, a whole red and into the next green
	assert_int(game.catches).is_equal(1)


# ── What a creator is told ───────────────────────────────────────────────────


func test_a_track_too_long_for_its_time_is_told() -> void:
	assert_bool(RedLightGame.can_be_finished({"distance_s": 20, "time_limit_s": 45})).is_true()
	assert_bool(RedLightGame.can_be_finished({"distance_s": 60, "time_limit_s": 20})).is_false()
	assert_bool(RedLightGame.estimated_secs({"distance_s": 60, "time_limit_s": 20}) <= 20).is_true()


# ── In the library ───────────────────────────────────────────────────────────


func test_it_is_saved_and_loaded_whole_with_its_watcher() -> void:
	var raw: Dictionary = {
		"id": "mg_light",
		"kind": RedLightGame.KIND,
		"knobs": {"distance_s": 30, "quickens": true, "setback_pct": 100},
		"watcher": ["C:/art/away.png", "C:/art/looking.png", "C:/art/extra.png"],
	}
	var loaded: Dictionary = MiniGameLibrary.parse_library([raw])[0]
	assert_dict(MiniGameLibrary.parse_library([loaded])[0]).is_equal(loaded)
	assert_bool(bool(loaded["knobs"]["quickens"])).is_true()
	assert_array(MiniGameLibrary.image_paths(loaded)).is_equal(
		["C:/art/away.png", "C:/art/looking.png"]
	)
	assert_array(MiniGameLibrary.KIND_HOSTS[RedLightGame.KIND]).is_equal(
		[MiniGameLibrary.HOST_NODE]
	)


func test_a_watcher_needs_both_pictures() -> void:
	assert_array(RedLightView.load_watcher([])).is_empty()
	assert_array(RedLightView.load_watcher(["user://no_such_picture.png"])).is_empty()


# ── The view and the device ──────────────────────────────────────────────────


func _view(device: MiniGameDevice, knobs: Dictionary) -> RedLightView:
	var definition: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": RedLightGame.KIND, "knobs": knobs}
	)
	var view: RedLightView = auto_free(RedLightView.new())
	add_child(view)
	view.setup(definition, RedLightGame.new(definition["knobs"], 1), device, null)
	return view


func test_the_device_strokes_on_green_and_is_still_on_red() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: RedLightView = _view(device, STEADY)
	assert_int(device.held_half_cycles_ms[-1]).is_equal(RedLightView.GREEN_HALF_CYCLE_MS)
	view._process(2.05)
	assert_str(view._game.light).is_equal(RedLightGame.RED)
	assert_int(device.held_half_cycles_ms[-1]).is_equal(MiniGameDevice.REST_HALF_CYCLE_MS)


func test_the_tilt_and_the_surge_scoop_with_the_stroke() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	_view(device, STEADY)
	assert_int(device.stroke_followers.size()).is_equal(1)
	assert_dict(device.stroke_followers[0]).is_equal(MiniGameAxes.stroke_scoop())


# They are asked for once, as the stroke starts: a red leaves them to stop with the stroke, with nothing sent anew.
func test_a_change_of_light_asks_nothing_new_of_the_tilt_and_the_surge() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: RedLightView = _view(device, STEADY)
	view._process(2.05)
	assert_str(view._game.light).is_equal(RedLightGame.RED)
	assert_int(device.stroke_followers.size()).is_equal(1)
	assert_bool(device.moved_axes.is_empty()).is_true()
	assert_bool(device.streamed_axes.is_empty()).is_true()


# An axis that goes with the stroke heads for the middle of each half stroke first, then for its end.
func test_an_axis_that_goes_with_the_stroke_passes_through_each_place_in_turn() -> void:
	var bottom: float = 1.0
	var halfway_up: float = 2.0
	var top: float = 3.0
	var halfway_down: float = 4.0
	var going_down: bool = true
	var past_middle: bool = true
	assert_float(_follower_target(not going_down, not past_middle)).is_equal(halfway_up)
	assert_float(_follower_target(not going_down, past_middle)).is_equal(top)
	assert_float(_follower_target(going_down, not past_middle)).is_equal(halfway_down)
	assert_float(_follower_target(going_down, past_middle)).is_equal(bottom)


# With the places numbered 1 to 4 from the bottom, up and round.
func _follower_target(going_down: bool, past_middle: bool) -> float:
	return FunscriptPlayer.FillerFollowerTarget(going_down, past_middle, 1.0, 2.0, 3.0, 4.0)


# The finish's nod uses the tilt, so the tilt stops going with the stroke before it plays.
func test_the_finish_frees_the_tilt_for_its_nod() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: RedLightView = _view(device, STEADY)
	view._end_on_the_device(true)
	assert_bool(device.calls.has("stop_following_stroke")).is_true()
	assert_array(device.axis_moves[-1]).is_equal(MiniGameAxes.solved_flourish())


func test_running_out_of_time_stops_the_device() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var view: RedLightView = _view(device, STEADY)
	view._end_on_the_device(false)
	assert_str(device.calls[-1]).is_equal("stop")


func test_the_moving_marker_throws_only_a_wisp() -> void:
	var view: RedLightView = _view(RecordingDevice.new(), STEADY)
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	view.handle_pointer(click)
	view._process(RedLightView.WISP_EVERY_MS / 1000.0)
	var thrown: Array = []
	for child: Node in view._stage.get_children():
		if child is CPUParticles2D:
			thrown.append(child)
	assert_int(thrown.size()).is_equal(1)
	assert_int((thrown[0] as CPUParticles2D).amount).is_equal(MiniGameFx.WISP_PARTICLES)


# A green's length is settled as it comes on, so a device that takes whole scripts is told all of it then.
func test_each_green_is_told_ahead_with_its_warning() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	var knobs: Dictionary = STEADY.duplicate()
	knobs["warning_ms"] = 500
	var view: RedLightView = _view(device, knobs)
	assert_array(device.strokes_told_ahead).is_equal(
		[[[RedLightView.GREEN_HALF_CYCLE_MS, 1500], [RedLightView.AMBER_HALF_CYCLE_MS, 500]]]
	)
	# The warning and the red tell nothing more; the next green does.
	view._process(2.05)
	assert_str(view._game.light).is_equal(RedLightGame.RED)
	assert_int(device.strokes_told_ahead.size()).is_equal(1)
	view._process(1.5)
	assert_str(view._game.light).is_equal(RedLightGame.GREEN)
	assert_int(device.strokes_told_ahead.size()).is_equal(2)


func test_a_green_with_no_warning_is_told_ahead_as_one_pace() -> void:
	var device: RecordingDevice = RecordingDevice.new()
	_view(device, STEADY)
	assert_array(device.strokes_told_ahead).is_equal([[[RedLightView.GREEN_HALF_CYCLE_MS, 2000]]])


func test_the_game_says_how_long_its_light_has_left() -> void:
	var game: RedLightGame = _steady({"warning_ms": 400})
	assert_float(game.light_left_ms()).is_equal_approx(2000.0, 0.01)
	assert_float(game.warning_ms()).is_equal_approx(400.0, 0.01)
	game.tick(500.0, false)
	assert_float(game.light_left_ms()).is_equal_approx(1500.0, 0.01)


func test_holding_is_a_key_or_the_mouse_button() -> void:
	var view: RedLightView = _view(RecordingDevice.new(), STEADY)
	var press: InputEventKey = InputEventKey.new()
	press.keycode = KEY_E
	press.pressed = true
	assert_bool(view.handle_input(press)).is_true()
	assert_bool(view.is_holding()).is_true()
	var release: InputEventKey = InputEventKey.new()
	release.keycode = KEY_E
	release.pressed = false
	view.handle_input(release)
	assert_bool(view.is_holding()).is_false()
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	view.handle_pointer(click)
	assert_bool(view.is_holding()).is_true()
	# Another key is not the hold, and is left for whoever wants it.
	var other: InputEventKey = InputEventKey.new()
	other.keycode = KEY_M
	other.pressed = true
	assert_bool(view.handle_input(other)).is_false()


# ── The stage ────────────────────────────────────────────────────────────────


func test_the_marker_only_moves_when_the_light_and_the_rules_let_it() -> void:
	var game: RedLightGame = _steady()
	assert_bool(game.is_moving(true)).is_true()
	assert_bool(game.is_moving(false)).is_false()
	game.tick(2000.0, true)
	game.tick(100.0, true)
	assert_str(game.light).is_equal(RedLightGame.RED)
	assert_bool(game.is_moving(true)).is_false()
	# Caught, and into the next green still holding: not moving until the player has let go.
	game.tick(1500.0, true)
	assert_str(game.light).is_equal(RedLightGame.GREEN)
	assert_bool(game.is_moving(true)).is_false()
	game.tick(20.0, false)
	assert_bool(game.is_moving(true)).is_true()


func test_the_signal_stands_in_the_middle_without_a_watcher() -> void:
	var view: RedLightView = _view(RecordingDevice.new(), STEADY)
	var stage: RedLightView.RedLightStage = view._stage
	stage.size = RedLightView.RedLightStage.SIZE
	var housing: Rect2 = stage._housing_rect()
	assert_float(housing.get_center().x).is_equal_approx(stage.size.x / 2.0, 0.5)
	# The track and the word under the signal fit on the stage.
	assert_bool(RedLightView.RedLightStage.TRACK_Y < RedLightView.RedLightStage.SIZE.y).is_true()
	(
		assert_bool(
			housing.end.y + RedLightView.RedLightStage.WORD_GAP < RedLightView.RedLightStage.TRACK_Y
		)
		. is_true()
	)


# With a watcher the signal moves aside, and the two don't overlap.
func test_the_signal_makes_room_for_the_watcher() -> void:
	var view: RedLightView = _view(RecordingDevice.new(), STEADY)
	var stage: RedLightView.RedLightStage = view._stage
	stage.size = RedLightView.RedLightStage.SIZE
	var picture: Texture2D = ImageTexture.create_from_image(
		Image.create(8, 8, false, Image.FORMAT_RGBA8)
	)
	var pictures: Array[Texture2D] = [picture, picture]
	stage.set_watcher(pictures)
	var housing: Rect2 = stage._housing_rect()
	assert_bool(housing.end.x < RedLightView.RedLightStage.WATCHER_AREA.position.x).is_true()
	assert_bool(housing.position.x >= 0.0).is_true()
	(
		assert_bool(
			RedLightView.RedLightStage.WATCHER_AREA.end.x <= RedLightView.RedLightStage.SIZE.x
		)
		. is_true()
	)
	(
		assert_bool(
			RedLightView.RedLightStage.WATCHER_AREA.end.y < RedLightView.RedLightStage.TRACK_Y
		)
		. is_true()
	)
