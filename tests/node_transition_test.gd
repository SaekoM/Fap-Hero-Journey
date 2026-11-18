extends GdUnitTestSuite

# The move between two nodes (NodeTransition): the cover, and the clip's picture and sound under it, walked a
# step at a time. Driven here through advance(), which is all a frame does.

const WIPE: Dictionary = {
	"preset": JourneyStyle.PRESET_CUSTOM,
	"palette": JourneyStyle.PRESET_STONE,
	"transition": JourneyStyle.TRANSITION_WIPE,
}
const STEP: float = NodeTransition.LONGEST_STEP_SECS
const SILENT: float = NodeTransition.SILENT_DB

var _cover: ColorRect = null
var _clip: VideoStreamPlayer = null
var _steps_in_the_dark: int = 0


func _style_of(stored: Dictionary) -> JourneyStyle:
	return JourneyStyle.resolve(stored, {}, UITheme.COLOUR_MODE_OFF)


# A transition over a cover and a clip of its own, dressed in the style stored as `stored`.
func _transition(stored: Dictionary = {}) -> NodeTransition:
	_cover = auto_free(ColorRect.new())
	_cover.size = Vector2(1600.0, 900.0)
	_clip = auto_free(VideoStreamPlayer.new())
	_steps_in_the_dark = 0
	var transition: NodeTransition = auto_free(NodeTransition.new())
	transition.set_up(_cover, _clip)
	transition.dress(_style_of(stored))
	return transition


func _run(transition: NodeTransition, secs: float) -> void:
	for _i in int(round(secs / STEP)):
		transition.advance(STEP)


func _light() -> float:
	return _clip.modulate.v


func _note_the_step_in_the_dark() -> void:
	_steps_in_the_dark += 1


func _end_the_round_in_the_dark(transition: NodeTransition) -> void:
	_steps_in_the_dark += 1
	transition.keep_clip_from_rising()


func _start_closing_in_the_dark(transition: NodeTransition) -> void:
	_steps_in_the_dark += 1
	transition.start_closing()


# ── The cover ────────────────────────────────────────────────────────────────


func test_a_fade_closes_at_a_steady_pace() -> void:
	var transition: NodeTransition = _transition()
	transition.start_closing()
	_run(transition, 0.2)
	assert_float(_cover.modulate.a).is_equal_approx(0.2 / NodeTransition.COVER_SECS, 0.01)
	assert_bool(transition.is_shut()).is_false()
	_run(transition, 0.3)
	assert_bool(transition.is_shut()).is_true()
	assert_float(_cover.modulate.a).is_equal(1.0)


# The fault this was built for: one slow frame as a clip starts used to throw the cover most of the way open.
func test_a_slow_frame_cannot_throw_the_cover_open() -> void:
	var transition: NodeTransition = _transition()
	transition.shut_now()
	transition.start_opening(false)
	transition.advance(0.4)
	assert_float(_cover.modulate.a).is_equal_approx(1.0 - STEP / NodeTransition.COVER_SECS, 0.001)


func test_the_cover_takes_and_gives_back_the_mouse() -> void:
	var transition: NodeTransition = _transition()
	transition.close()
	assert_int(_cover.mouse_filter).is_equal(Control.MOUSE_FILTER_STOP)
	_run(transition, 0.5)
	transition.open(false)
	assert_int(_cover.mouse_filter).is_equal(Control.MOUSE_FILTER_STOP)
	_run(transition, 0.5)
	assert_int(_cover.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	assert_float(_cover.modulate.a).is_equal(0.0)


func test_a_cover_shut_at_once_is_whole() -> void:
	var transition: NodeTransition = _transition(WIPE)
	transition.shut_now()
	assert_bool(transition.is_shut()).is_true()
	assert_float(_cover.modulate.a).is_equal(1.0)
	var progress: float = float(
		(_cover.material as ShaderMaterial).get_shader_parameter("progress")
	)
	assert_float(progress).is_equal(1.0)


# ── Closing over the clip ────────────────────────────────────────────────────


func test_a_fade_takes_the_picture_and_the_sound_down_with_it() -> void:
	var transition: NodeTransition = _transition()
	transition.close()
	_run(transition, 0.2)
	assert_float(_light()).is_equal_approx(1.0 - 0.2 / NodeTransition.COVER_SECS, 0.01)
	assert_float(_clip.volume_db).is_less(-10.0)
	_run(transition, 0.3)
	assert_float(_light()).is_equal(0.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)


func test_a_wipe_closes_over_a_lit_picture_and_leaves_it_dark_once_shut() -> void:
	var transition: NodeTransition = _transition(WIPE)
	transition.close()
	_run(transition, 0.4)
	assert_bool(transition.is_shut()).is_false()
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_less(-30.0)
	_run(transition, 0.1)
	assert_bool(transition.is_shut()).is_true()
	assert_float(_light()).is_equal(0.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)


# ── Opening on the clip ──────────────────────────────────────────────────────


func test_a_fade_opens_on_a_picture_rising_from_black() -> void:
	var transition: NodeTransition = _transition()
	transition.shut_now()
	transition.start_opening(true)
	assert_float(_light()).is_equal(0.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)
	_run(transition, 0.2)
	assert_float(_light()).is_equal_approx(0.2 / NodeTransition.CLIP_FADE_SECS, 0.01)
	_run(transition, 0.3)
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(NodeTransition.FULL_DB, 0.01)


func test_a_wipe_opens_on_a_picture_already_lit() -> void:
	var transition: NodeTransition = _transition(WIPE)
	transition.shut_now()
	transition.cut_clip_dark()
	transition.start_opening(true)
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)
	_run(transition, 0.5)
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(NodeTransition.FULL_DB, 0.01)


# A storyboard, a fork or a shop: no clip is playing, and the idle clip is left as the close left it.
func test_opening_on_a_node_with_no_clip_leaves_the_clip_dark() -> void:
	var transition: NodeTransition = _transition(WIPE)
	transition.shut_now()
	transition.cut_clip_dark()
	transition.start_opening(false)
	_run(transition, 0.5)
	assert_float(_light()).is_equal(0.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)


# ── A round's tail ───────────────────────────────────────────────────────────


func test_a_rounds_tail_fades_to_black_under_a_fade() -> void:
	var transition: NodeTransition = _transition()
	transition.fade_clip_tail()
	_run(transition, 0.45)
	assert_float(_light()).is_equal(0.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)


func test_a_rounds_tail_keeps_its_picture_under_a_wipe() -> void:
	var transition: NodeTransition = _transition(WIPE)
	transition.fade_clip_tail()
	_run(transition, 0.45)
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)


# A narration cue has stepped the sound back: the fade carries on from there and never jumps back up first.
func test_a_fade_carries_on_from_where_the_sound_stands() -> void:
	var transition: NodeTransition = _transition()
	_clip.volume_db = -12.0
	transition.fade_clip_tail()
	transition.advance(STEP)
	assert_float(_clip.volume_db).is_less(-12.0)
	assert_float(_clip.volume_db).is_greater(-20.0)


# ── A dip for a skip ─────────────────────────────────────────────────────────


func test_a_dip_does_its_step_in_the_dark_once_and_comes_back() -> void:
	var transition: NodeTransition = _transition()
	transition.dip_clip(_note_the_step_in_the_dark, true)
	_run(transition, 0.2)
	assert_int(_steps_in_the_dark).is_equal(0)
	_run(transition, 0.3)
	assert_int(_steps_in_the_dark).is_equal(1)
	_run(transition, 0.5)
	assert_int(_steps_in_the_dark).is_equal(1)
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(NodeTransition.FULL_DB, 0.01)


func test_a_dip_that_ends_the_clip_stays_dark() -> void:
	var transition: NodeTransition = _transition()
	transition.dip_clip(_note_the_step_in_the_dark, false)
	_run(transition, 1.0)
	assert_int(_steps_in_the_dark).is_equal(1)
	assert_float(_light()).is_equal(0.0)


# The step in the dark landed on the clip's end and the round ended inside it.
func test_a_round_that_ends_in_the_dark_is_not_lifted_again() -> void:
	var transition: NodeTransition = _transition()
	transition.dip_clip(_end_the_round_in_the_dark.bind(transition), true)
	_run(transition, 1.0)
	assert_int(_steps_in_the_dark).is_equal(1)
	assert_float(_light()).is_equal(0.0)


# And when the round's end went straight on to the next transition, that transition keeps the clip.
func test_a_transition_started_in_the_dark_keeps_the_clip() -> void:
	var transition: NodeTransition = _transition()
	transition.dip_clip(_start_closing_in_the_dark.bind(transition), true)
	_run(transition, 1.0)
	assert_bool(transition.is_shut()).is_true()
	assert_float(_light()).is_equal(0.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)


func test_a_lift_on_its_way_can_be_stopped() -> void:
	var transition: NodeTransition = _transition()
	transition.cut_clip_dark()
	transition.lift_darkened_clip()
	_run(transition, 0.1)
	var reached: float = _light()
	assert_float(reached).is_greater(0.0)
	transition.keep_clip_from_rising()
	_run(transition, 0.5)
	assert_float(_light()).is_equal_approx(reached, 0.001)


# ── A clip left dark ─────────────────────────────────────────────────────────


func test_a_lit_clip_needs_no_lifting() -> void:
	var transition: NodeTransition = _transition()
	_clip.volume_db = -6.0
	transition.lift_darkened_clip()
	_run(transition, 0.5)
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(-6.0, 0.01)


func test_a_dark_clip_is_lifted_from_black_and_silence() -> void:
	var transition: NodeTransition = _transition()
	transition.cut_clip_dark()
	assert_bool(transition.clip_is_dark()).is_true()
	transition.lift_darkened_clip()
	_run(transition, 0.2)
	assert_float(_light()).is_equal_approx(0.5, 0.01)
	_run(transition, 0.3)
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(NodeTransition.FULL_DB, 0.01)


# Behind a shut cover that will show the picture by itself, the picture is simply lit; in the open it rises.
func test_a_lift_behind_a_shut_wipe_lights_the_picture_at_once() -> void:
	var transition: NodeTransition = _transition(WIPE)
	transition.shut_now()
	transition.cut_clip_dark()
	transition.lift_darkened_clip()
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)
	var in_the_open: NodeTransition = _transition(WIPE)
	in_the_open.cut_clip_dark()
	in_the_open.lift_darkened_clip()
	assert_float(_light()).is_equal(0.0)


func test_the_clip_can_be_silenced_and_restored_at_once() -> void:
	var transition: NodeTransition = _transition()
	transition.silence_clip()
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(SILENT, 0.01)
	transition.cut_clip_dark()
	transition.restore_clip()
	assert_float(_light()).is_equal(1.0)
	assert_float(_clip.volume_db).is_equal_approx(NodeTransition.FULL_DB, 0.01)


# ── With no clip: the end screen's cover ─────────────────────────────────────


# The end screen opens a cover the run closed, and has no clip under it.
func test_a_cover_with_no_clip_starts_shut_and_opens() -> void:
	var cover: ColorRect = auto_free(ColorRect.new())
	cover.size = Vector2(1600.0, 900.0)
	var transition: NodeTransition = auto_free(NodeTransition.new())
	var no_clip: VideoStreamPlayer = null
	transition.set_up(cover, no_clip)
	transition.dress(_style_of(WIPE))
	transition.shut_now()
	assert_bool(transition.is_shut()).is_true()
	transition.start_opening(false)
	_run(transition, NodeTransition.COVER_SECS + 0.1)
	assert_bool(transition.is_shut()).is_false()
	assert_float(transition._cover_amount).is_equal(0.0)


func test_the_cover_into_the_end_screen_is_the_styles_colour() -> void:
	var look: JourneyStyle = _style_of(WIPE)
	assert_bool(look.is_apps_own).is_false()
	var styled_cover: Color = TransitionStyle.cover_colour(look)
	assert_bool(styled_cover.is_equal_approx(Color(look.surface_deep, 1.0))).is_true()
	var apps_own_cover: Color = TransitionStyle.cover_colour(_style_of({}))
	assert_bool(apps_own_cover.is_equal_approx(Color.BLACK)).is_true()
