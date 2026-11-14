extends GdUnitTestSuite

# Safe-Cracker's stage: which art each style gets, where its dial sits, and the rules for skipping an ending.


func _released_view() -> LockView:
	var view: LockView = auto_free(LockView.new())
	add_child(view)
	view.setup(LockArt.STYLE_SAFE, 3, 40)
	view.size = LockView.STAGE_SIZE
	view.play_released(1.0)
	return view


func test_every_style_has_its_own_art() -> void:
	assert_object(LockView.art_for(LockArt.STYLE_RINGS)).is_instanceof(RingsLockArt)
	assert_object(LockView.art_for(LockArt.STYLE_SAFE)).is_instanceof(SafeLockArt)
	assert_object(LockView.art_for(LockArt.STYLE_DOOR)).is_instanceof(DoorLockArt)
	assert_object(LockView.art_for(LockArt.STYLE_HANDCUFFS)).is_instanceof(HandcuffsLockArt)
	assert_object(LockView.art_for(LockArt.STYLE_PADLOCK)).is_instanceof(PadlockLockArt)


func test_every_style_has_a_name_for_the_editor() -> void:
	for style: String in LockArt.STYLES:
		assert_bool(LockArt.STYLE_NAMES.has(style)).is_true()


# The whole dial, with its pointer, has to fit on the stage on every lock.
func test_every_dial_fits_on_the_stage() -> void:
	const RING_AND_POINTER: float = 18.0
	for style: String in LockArt.STYLES:
		var art: LockArt = LockView.art_for(style)
		var center: Vector2 = art.dial_transform(LockView.STAGE_SIZE).origin
		var reach: float = art.dial_radius() + RING_AND_POINTER
		assert_bool(center.x - reach >= 0.0 and center.x + reach <= LockView.STAGE_SIZE.x).is_true()
		assert_bool(center.y - reach >= 0.0 and center.y + reach <= LockView.STAGE_SIZE.y).is_true()


func test_only_the_door_clips_to_the_stage() -> void:
	for style: String in LockArt.STYLES:
		assert_bool(LockView.art_for(style).clips_to_stage()).is_equal(style == LockArt.STYLE_DOOR)


# A key press spamming through the last number must not throw away the ending it just earned.
func test_a_press_just_after_the_ending_starts_does_not_skip_it() -> void:
	var view: LockView = _released_view()
	var finished: Array[bool] = [false]
	view.finale_finished.connect(func() -> void: finished[0] = true)
	view.skip_finale()
	assert_bool(finished[0]).is_false()


func test_a_later_press_runs_the_ending_to_its_end() -> void:
	var view: LockView = _released_view()
	var finished: Array[bool] = [false]
	view.finale_finished.connect(func() -> void: finished[0] = true)
	view._finale_started_ms -= roundi(LockView.SKIP_GUARD_SECS * 1000.0) + 1
	view.skip_finale()
	assert_bool(finished[0]).is_true()
	assert_float(view._art.release).is_equal_approx(1.0, 0.001)


func test_skipping_with_no_ending_playing_does_nothing() -> void:
	var view: LockView = auto_free(LockView.new())
	add_child(view)
	view.setup(LockArt.STYLE_PADLOCK, 1, 40)
	view.skip_finale()
	assert_float(view._art.release).is_equal(0.0)


# ── The rings ────────────────────────────────────────────────────────────────


func _rings(number_count: int) -> RingsLockArt:
	var art: RingsLockArt = LockView.art_for(LockArt.STYLE_RINGS)
	art.numbers = number_count
	return art


# A new game starts on plain rings, which take the journey's style.
func test_a_new_game_starts_on_the_rings() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(SafeCrackerGame.KIND)
	assert_str(definition["lock"]).is_equal(LockArt.STYLE_RINGS)
	var loaded: Dictionary = MiniGameLibrary.parse_library([definition])[0]
	assert_str(loaded["lock"]).is_equal(LockArt.STYLE_RINGS)


# A game saved before the rings has its lock stored, and one with none stored reads as the safe, so neither changes
# its look.
func test_a_game_made_before_the_rings_keeps_its_lock() -> void:
	var stored: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": SafeCrackerGame.KIND, "lock": LockArt.STYLE_PADLOCK}
	)
	assert_str(stored["lock"]).is_equal(LockArt.STYLE_PADLOCK)
	var unstored: Dictionary = MiniGameLibrary.normalize_definition({"kind": SafeCrackerGame.KIND})
	assert_str(unstored["lock"]).is_equal(LockArt.STYLE_SAFE)


# Only the rings take the journey's style; the drawn locks keep their own steel and their dial.
func test_only_the_rings_take_the_style() -> void:
	for style: String in LockArt.STYLES:
		var takes: bool = LockView.art_for(style).takes_style()
		assert_bool(takes).is_equal(style == LockArt.STYLE_RINGS)


func test_a_drawn_lock_keeps_the_dial_it_always_had() -> void:
	var stone: MiniGameStyle = MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_STONE}, {}, UITheme.COLOUR_MODE_OFF
	)
	var safe: LockArt = LockView.art_for(LockArt.STYLE_SAFE)
	safe.style = stone
	assert_bool(safe.dial_rim_colour().is_equal_approx(LockArt.STEEL_DARK)).is_true()
	assert_bool(safe.dial_face_colour().is_equal_approx(UITheme.PANEL_BG_DEEP)).is_true()
	assert_bool(safe.signal_colour(UITheme.DANGER).is_equal_approx(UITheme.DANGER)).is_true()
	var rings: LockArt = LockView.art_for(LockArt.STYLE_RINGS)
	rings.style = stone
	assert_bool(rings.dial_face_colour().is_equal_approx(stone.surface_deep)).is_true()
	assert_bool(rings.dial_mark_colour().is_equal_approx(stone.text)).is_true()


func test_the_view_hands_the_games_style_to_its_lock() -> void:
	var stone: MiniGameStyle = MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_STONE}, {}, UITheme.COLOUR_MODE_OFF
	)
	var view: LockView = auto_free(LockView.new())
	add_child(view)
	view.setup(LockArt.STYLE_RINGS, 3, 40, stone)
	assert_object(view._art.style).is_same(stone)


# One arc for each number, in order round the dial, with a gap between each and the next and none overlapping.
func test_the_rings_have_an_arc_for_each_number() -> void:
	for number_count: int in [1, 2, 3, 6]:
		var art: RingsLockArt = _rings(number_count)
		var covered: float = 0.0
		for index: int in number_count:
			var arc: Vector2 = art.arc_angles(index)
			assert_bool(arc.y > arc.x).is_true()
			covered += arc.y - arc.x
			if index > 0:
				var gap: float = arc.x - art.arc_angles(index - 1).y
				assert_float(gap).is_equal_approx(RingsLockArt.ARC_GAP, 0.0001)
		assert_float(covered).is_equal_approx(TAU - RingsLockArt.ARC_GAP * number_count, 0.0001)


func test_the_first_arc_starts_under_the_pointer() -> void:
	var start: float = _rings(4).arc_angles(0).x
	assert_float(start).is_equal_approx(-PI / 2.0 + RingsLockArt.ARC_GAP / 2.0, 0.0001)


# The ring sits outside the dial and inside the stage while the lock is shut, and spreads as it releases.
func test_the_ring_fits_round_the_dial_on_the_stage() -> void:
	var art: RingsLockArt = _rings(3)
	var inner_edge: float = art.ring_radius() - RingsLockArt.RING_WIDTH / 2.0
	var outer_edge: float = art.ring_radius() + RingsLockArt.RING_WIDTH / 2.0
	const DIAL_RIM: float = 10.0
	assert_bool(inner_edge > art.dial_radius() + DIAL_RIM).is_true()
	assert_bool(outer_edge <= LockView.STAGE_SIZE.y / 2.0).is_true()
	var shut: float = art.ring_radius()
	art.release = 1.0
	assert_bool(art.ring_radius() > shut).is_true()


# Every lock draws shut, part open, rattling, open and released, and the rings in every material. Nothing here reads
# the picture: it's here so a draw call the engine refuses shows up as an error in the run.
func test_every_lock_draws_in_every_state() -> void:
	for style: String in LockArt.STYLES:
		for material: String in MiniGameStyle.MATERIALS:
			var view: LockView = auto_free(LockView.new())
			add_child(view)
			view.setup(
				style,
				4,
				40,
				MiniGameStyle.resolve(
					{"preset": MiniGameStyle.PRESET_CUSTOM, "material": material},
					{},
					UITheme.COLOUR_MODE_OFF
				)
			)
			view.size = LockView.STAGE_SIZE
			for state: Array in [
				[0.0, 0.0, 0.0], [1.5, 1.0, 0.0], [4.0, 0.0, 0.5], [4.0, 0.0, 1.0]
			]:
				view._art.opened = state[0]
				view._art.rattle = state[1]
				view._art.release = state[2]
				view._stage.queue_redraw()
				await await_idle_frame()
			assert_str(view._art.style.material).is_equal(material)
