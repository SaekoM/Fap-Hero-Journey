class_name NodeTransition
extends Node

# The move from one node of a journey to the next, as one thing: the cover that closes and opens over the screen
# with the sound it makes, and the picture and the sound of the clip under it. MINIGAMES_DESIGN.md → "Transitions between nodes".
#
# The game loop says what should happen (close, open, a round's tail, a dip for a skip); this decides how the
# three move, and it is the only thing that moves them. Each has somewhere it is heading and is walked there a
# step per frame, so a new order simply turns it from wherever it stands: there is nothing in flight to stop
# first, and no two movements can fight over the same clip.
#
# A step is never longer than LONGEST_STEP_SECS. A slow frame, which a clip starting to decode often brings, then
# holds the movement back for a moment where it used to jump it ahead: the cover could be most of the way open in
# one frame, and with the picture kept lit under it (TransitionStyle.keeps_the_picture_lit) that showed the whole
# picture before the opening had been seen to start.
#
# The clip's light and loudness are read from the clip itself at every step and never remembered here, so
# anything else that sets them (a narration cue stepping the sound back) is carried on from, not undone.

# The cover has finished closing or opening.
signal cover_settled

# How long the cover takes to close, and to open.
const COVER_SECS: float = 0.45
# How long a clip's picture and sound take to die away or to come up, on their own.
const CLIP_FADE_SECS: float = 0.4
const SILENT_DB: float = -40.0
const FULL_DB: float = 0.0
# A clip this dark is already black to the eye. A skip that lands a frame into the fade back up from the skip
# before it (regions chained end to start) must not dip again from 1% brightness.
const CLIP_DARK_ENOUGH: float = 0.05
const LONGEST_STEP_SECS: float = 1.0 / 30.0

var _cover: ColorRect = null
var _clip: VideoStreamPlayer = null
# The style the cover is dressed in. It also decides whether the picture fades with the cover or stays lit.
var _look: JourneyStyle = null

# How far the cover is closed, 0 (open) to 1 (closed), where it is heading, and whether it is on its way open.
var _cover_amount: float = 0.0
var _cover_target: float = 0.0
var _cover_is_opening: bool = false

var _light_is_moving: bool = false
var _light_target: float = 1.0
var _light_per_sec: float = 0.0
var _sound_is_moving: bool = false
var _sound_target_db: float = FULL_DB
var _sound_db_per_sec: float = 0.0

# A dip (dip_clip): what to do once the clip is dark, and whether it comes back up afterwards.
var _when_dark: Callable = Callable()
var _comes_back_after: bool = false
# Counts the orders given for the clip, so a dip can tell that something else took the clip over while its own
# step in the dark was running, and leave it alone.
var _clip_orders: int = 0


func set_up(cover: ColorRect, clip: VideoStreamPlayer) -> void:
	_cover = cover
	_clip = clip
	_look = JourneyStyle.app_style()


func _process(delta: float) -> void:
	advance(delta)


# Walks the cover and the clip one step towards where they are heading.
func advance(delta: float) -> void:
	var step: float = minf(delta, LONGEST_STEP_SECS)
	_step_the_cover(step)
	_step_the_clip(step)


# ── The cover ────────────────────────────────────────────────────────────────


# Dresses the cover in `look`, where it stands. Done at the node being left before it closes, and again, unseen
# behind the closed cover, at the node arrived at.
func dress(look: JourneyStyle) -> void:
	_look = look
	TransitionStyle.dress(_cover, look)
	_show_the_cover()
	# So the cover's sound is ready in this style's voice by the time it moves.
	UISound.prepare_voice(look.sounds)


func is_shut() -> bool:
	return _cover_amount >= 1.0


func keeps_the_picture_lit() -> bool:
	return TransitionStyle.keeps_the_picture_lit(_look)


# Shuts the cover at once, with nothing to watch. For a screen that is already black some other way.
func shut_now() -> void:
	_cover_amount = 1.0
	_cover_target = 1.0
	_show_the_cover()


# Closes the cover over the node being left, and returns once it is shut. The clip's sound dies away under it,
# and its picture with it unless the style keeps the picture lit. Shut, the clip is dark and silent either way,
# so everything that runs behind the cover finds the same thing whatever the style.
func close() -> void:
	start_closing()
	if not is_shut():
		await cover_settled
	cut_clip_dark()


func start_closing() -> void:
	# A cover that is already shut has nothing to close, and makes no sound of closing.
	if not is_shut():
		TransitionStyle.play_sound(_look, false)
	_cover.mouse_filter = Control.MOUSE_FILTER_STOP
	_cover_is_opening = false
	_cover_target = 1.0
	_take_the_clip_over()
	_move_sound_to(SILENT_DB, COVER_SECS)
	if not keeps_the_picture_lit():
		_move_light_to(0.0, COVER_SECS)


# Opens the cover on the node arrived at, and returns once it is open. `onto_a_playing_clip` is whether a clip
# is playing under it: its sound comes up as the cover lifts, and its picture comes up from black with it, or is
# already lit where the style keeps the picture lit. A node with no clip playing leaves the clip as it is.
func open(onto_a_playing_clip: bool) -> void:
	start_opening(onto_a_playing_clip)
	if _cover_amount > 0.0:
		await cover_settled
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE


func start_opening(onto_a_playing_clip: bool) -> void:
	if onto_a_playing_clip:
		_take_the_clip_over()
		_bring_the_clip_up(keeps_the_picture_lit())
	if _cover_amount > 0.0:
		TransitionStyle.play_sound(_look, true)
	_cover_is_opening = true
	_cover_target = 0.0


# ── The clip under it ────────────────────────────────────────────────────────


func clip_is_dark() -> bool:
	return _clip.modulate.v <= CLIP_DARK_ENOUGH


# A round's last moments: the sound dies away, and the picture with it unless the style keeps it lit for the
# cover to close over.
func fade_clip_tail() -> void:
	_take_the_clip_over()
	_move_sound_to(SILENT_DB, CLIP_FADE_SECS)
	if not keeps_the_picture_lit():
		_move_light_to(0.0, CLIP_FADE_SECS)


# Lifts a clip that was left dark, now that a new one is playing. Nothing to do for a clip that is lit. Behind a
# shut cover in a style that keeps the picture lit, the picture is simply lit: the cover is what will show it.
func lift_darkened_clip() -> void:
	if _clip.modulate.v >= 1.0:
		return
	_take_the_clip_over()
	_bring_the_clip_up(keeps_the_picture_lit() and is_shut())


# Fades the clip down, calls `then` while it is dark, and brings it back up afterwards if `comes_back`. For a
# skip inside a round: the playhead moves in the dark.
func dip_clip(then: Callable, comes_back: bool) -> void:
	_take_the_clip_over()
	_when_dark = then
	_comes_back_after = comes_back
	_move_sound_to(SILENT_DB, CLIP_FADE_SECS)
	_move_light_to(0.0, CLIP_FADE_SECS)


# Stops the clip from coming back up: a dip's return, or a lift already on its way. Whatever is taking it down
# carries on.
func keep_clip_from_rising() -> void:
	_clip_orders += 1
	_when_dark = Callable()
	if _light_target > 0.0:
		_light_is_moving = false
	if _sound_target_db > SILENT_DB:
		_sound_is_moving = false


# Dark and silent, at once.
func cut_clip_dark() -> void:
	_take_the_clip_over()
	_set_light(0.0)
	_clip.volume_db = SILENT_DB


# Silent at once, with the picture left as it stands.
func silence_clip() -> void:
	_take_the_clip_over()
	_clip.volume_db = SILENT_DB


# Lit and at full sound, at once.
func restore_clip() -> void:
	_take_the_clip_over()
	_set_light(1.0)
	_clip.volume_db = FULL_DB


# ── One step ─────────────────────────────────────────────────────────────────


func _step_the_cover(step: float) -> void:
	if _cover_amount == _cover_target:
		return
	_cover_amount = move_toward(_cover_amount, _cover_target, step / COVER_SECS)
	_show_the_cover()
	if _cover_amount == _cover_target:
		cover_settled.emit()


func _step_the_clip(step: float) -> void:
	if _light_is_moving:
		var light: float = move_toward(_clip.modulate.v, _light_target, _light_per_sec * step)
		_set_light(light)
		_light_is_moving = light != _light_target
	if _sound_is_moving:
		var loudness: float = move_toward(
			_clip.volume_db, _sound_target_db, _sound_db_per_sec * step
		)
		_clip.volume_db = loudness
		_sound_is_moving = loudness != _sound_target_db
	if _when_dark.is_valid() and not _light_is_moving and not _sound_is_moving:
		_do_the_step_in_the_dark()


# The middle of a dip. What it calls can end the round, and with it start the next transition, all before it
# returns: the clip is only brought back up if nothing has given it another order meanwhile.
func _do_the_step_in_the_dark() -> void:
	var step_in_the_dark: Callable = _when_dark
	var comes_back: bool = _comes_back_after
	_when_dark = Callable()
	var orders_before: int = _clip_orders
	step_in_the_dark.call()
	if comes_back and _clip_orders == orders_before:
		_move_light_to(1.0, CLIP_FADE_SECS)
		_move_sound_to(FULL_DB, CLIP_FADE_SECS)


# Draws the cover where it stands. A fade is shown as it is; the other kinds ease in and out of their movement.
func _show_the_cover() -> void:
	TransitionStyle.set_covered(
		_cover, TransitionStyle.shown_amount(_look, _cover_amount), _cover_is_opening
	)


# A new order for the clip: whatever it was doing is dropped where it stands.
func _take_the_clip_over() -> void:
	_clip_orders += 1
	_when_dark = Callable()
	_light_is_moving = false
	_sound_is_moving = false


# Starts the clip from silence, and from black too unless `already_lit`.
func _bring_the_clip_up(already_lit: bool) -> void:
	_clip.volume_db = SILENT_DB
	_move_sound_to(FULL_DB, CLIP_FADE_SECS)
	if already_lit:
		_set_light(1.0)
	else:
		_set_light(0.0)
		_move_light_to(1.0, CLIP_FADE_SECS)


# `secs` is how long the whole way, dark to lit, would take; from part of the way it takes that much less.
func _move_light_to(light: float, secs: float) -> void:
	_light_target = light
	_light_per_sec = 1.0 / secs
	_light_is_moving = true


func _move_sound_to(loudness_db: float, secs: float) -> void:
	_sound_target_db = loudness_db
	_sound_db_per_sec = (FULL_DB - SILENT_DB) / secs
	_sound_is_moving = true


func _set_light(light: float) -> void:
	_clip.modulate = Color(light, light, light, 1.0)
