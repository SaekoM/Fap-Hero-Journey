extends GdUnitTestSuite

# Double or Nothing's wheel: the slices show the real odds, and the wheel rests on the result it was told.


func _win_share(slice_list: Array[Dictionary]) -> float:
	var share: float = 0.0
	for slice: Dictionary in slice_list:
		if bool(slice["win"]):
			share += float(slice["end"]) - float(slice["start"])
	return share


func test_win_slices_cover_exactly_the_odds() -> void:
	for odds: int in [10, 35, 50, 90]:
		assert_float(_win_share(LuckWheel.slices(odds))).is_equal_approx(odds / 100.0, 0.0001)


func test_slices_alternate_round_the_whole_wheel() -> void:
	var slice_list: Array[Dictionary] = LuckWheel.slices(50)
	assert_int(slice_list.size()).is_equal(LuckWheel.PAIRS * 2)
	assert_float(float(slice_list[0]["start"])).is_equal(0.0)
	assert_float(float(slice_list[-1]["end"])).is_equal_approx(1.0, 0.0001)
	for i in slice_list.size():
		assert_bool(bool(slice_list[i]["win"])).is_equal(i % 2 == 0)


func test_the_wheel_rests_on_the_result_it_was_told() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9
	var slice_list: Array[Dictionary] = LuckWheel.slices(30)
	for _i in 200:
		(
			assert_bool(
				LuckWheel.is_win_at(slice_list, LuckWheel.resting_turn(slice_list, true, rng))
			)
			. is_true()
		)
		(
			assert_bool(
				LuckWheel.is_win_at(slice_list, LuckWheel.resting_turn(slice_list, false, rng))
			)
			. is_false()
		)


func test_positions_wrap_round_the_wheel() -> void:
	var slice_list: Array[Dictionary] = LuckWheel.slices(50)
	assert_int(LuckWheel.slice_index_at(slice_list, 0.01)).is_equal(0)
	assert_int(LuckWheel.slice_index_at(slice_list, 1.01)).is_equal(0)
	assert_int(LuckWheel.slice_index_at(slice_list, -0.01)).is_equal(slice_list.size() - 1)


# ── The wheel's look ─────────────────────────────────────────────────────────


func test_every_look_has_a_name() -> void:
	for look: String in LuckWheel.LOOKS:
		assert_bool(LuckWheel.LOOK_NAMES.has(look)).is_true()


# A new game starts on the plain ring, which takes the journey's style.
func test_a_new_game_starts_on_the_ring() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(DoubleOrNothingGame.KIND)
	assert_str(definition["wheel"]).is_equal(LuckWheel.LOOK_RING)
	var loaded: Dictionary = MiniGameLibrary.parse_library([definition])[0]
	assert_str(loaded["wheel"]).is_equal(LuckWheel.LOOK_RING)


# No game saved before the ring has a look stored, so one with none reads as the prize wheel it always was.
func test_a_game_made_before_the_ring_keeps_its_prize_wheel() -> void:
	var saved_before: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": DoubleOrNothingGame.KIND}
	)
	assert_str(saved_before["wheel"]).is_equal(LuckWheel.LOOK_WHEEL)


func test_an_unknown_look_falls_back_to_the_prize_wheel() -> void:
	var damaged: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": DoubleOrNothingGame.KIND, "wheel": "roulette"}
	)
	assert_str(damaged["wheel"]).is_equal(LuckWheel.LOOK_WHEEL)


# Both looks draw at every odds, turned part way and gold, in every material. Nothing here reads the picture: it's
# here so a draw call the engine refuses shows up as an error in the run.
func test_both_looks_draw_in_every_material() -> void:
	for look: String in LuckWheel.LOOKS:
		for material: String in MiniGameStyle.MATERIALS:
			for odds: int in [10, 50, 90]:
				var wheel: DoubleOrNothingView.LuckWheelView = auto_free(
					DoubleOrNothingView.LuckWheelView.new()
				)
				wheel.look = look
				wheel.style = MiniGameStyle.resolve(
					{"preset": MiniGameStyle.PRESET_CUSTOM, "material": material},
					{},
					UITheme.COLOUR_MODE_OFF
				)
				wheel.slices = LuckWheel.slices(odds)
				wheel.rotation_turn = 0.37
				wheel.gold = 0.5
				wheel.size = Vector2(260.0, 260.0)
				add_child(wheel)
				await await_idle_frame()
				assert_str(wheel.look).is_equal(look)
