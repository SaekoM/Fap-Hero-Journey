extends Node

## The storyboard filler's one entry point: a plain alternating stroke sent to every connected device.
##
## There are two ways a stroke reaches hardware in this app, and the filler needs both. Serial and
## Buttplug devices take one "go to X over N ms" command per half-stroke, which FunscriptPlayer issues
## from its own tick. A Handy on direct WiFi takes a streamed point script instead, which is why the
## filler never reached one — FunscriptPlayer's filler has no path to it, so a storyboard (and the
## builder's test button) left a WiFi Handy sitting still.
##
## Neither backend minds being asked when it isn't there: each call no-ops on a device that isn't
## connected, so callers say "fill" once and every device that can hear it does.

const MIN_HALF_CYCLE_MS: int = 50
# How long a note lasts on a device that can't answer a single stroke (an Intiface oscillator): a jump in speed.
const BEAT_MS: int = 220

# The serial and Buttplug half of a running walk().
var _walk_tween: Tween = null
# A one-off movement of the secondary axes in progress (play_axis_moves).
var _axis_moves_tween: Tween = null
# The serial and Buttplug half of a rhythm of notes in progress (play_notes), or of one stroke (stroke_once).
var _notes_tween: Tween = null
# The same rhythm for the devices that take each note as a beat (play_notes).
var _beats_tween: Tween = null
# A Handy has been told ahead what the stroke will do (stroke_ahead), so start and set_params leave it alone.
var _handy_told_ahead: bool = false


## Starts the stroke on every connected device. `lo`/`hi` are 0-100 positions (either order),
## `half_cycle_ms` is one stroke in one direction.
func start(lo: int, hi: int, half_cycle_ms: int) -> void:
	_end_walk()
	_end_notes()
	var half: int = maxi(MIN_HALF_CYCLE_MS, half_cycle_ms)
	var bottom: int = clampi(mini(lo, hi), 0, 100)
	var top: int = clampi(maxi(lo, hi), 0, 100)
	FunscriptPlayer.StartFiller(bottom, top, half)
	# Fire-and-forget: the Handy path is HTTP, and a caller opening a storyboard shouldn't wait on a
	# round trip to show it. A failure there is already reported by HandyService.
	if not _handy_told_ahead:
		HandyService.start_filler(bottom, top, half)
	AutoblowService.start_filler(bottom, top, half)


## Re-aims a running stroke without restarting it, for a live edit while testing.
func set_params(lo: int, hi: int, half_cycle_ms: int) -> void:
	_end_walk()
	_end_notes()
	var half: int = maxi(MIN_HALF_CYCLE_MS, half_cycle_ms)
	var bottom: int = clampi(mini(lo, hi), 0, 100)
	var top: int = clampi(maxi(lo, hi), 0, 100)
	FunscriptPlayer.SetFillerParams(bottom, top, half)
	# The Handy is looping a script rather than taking commands, so a new aim IS a new script.
	if HandyService.is_filler_active() and not _handy_told_ahead:
		HandyService.start_filler(bottom, top, half)
	if AutoblowService.is_filler_active():
		AutoblowService.start_filler(bottom, top, half)


## Tells a Handy on WiFi what the stroke will do from now on, as one script, where a game knows it ahead: `strokes`
## are [half_cycle_ms, lasts_ms] in order, full strokes at that pace for that long, and then stillness. A change
## it is told ahead never trails by a round trip. Until the next stroke_ahead, or the stroke ends or becomes a walk
## or a rhythm, start and set_params reach only the other devices, which take each change as it comes.
func stroke_ahead(strokes: Array) -> void:
	_handy_told_ahead = true
	HandyService.start_filler_timed(strokes)


## Small strokes walking up and down the range, slowing from `fastest_ms` to `slowest_ms` over `secs`. A Handy
## gets it as one script. Serial and Buttplug devices stroke on their own timer, so they are steered along the
## same script: their stroke range and pace follow it as it plays.
func walk(fastest_ms: int, slowest_ms: int, secs: float) -> void:
	_handy_told_ahead = false
	_end_walk()
	var slowdown_ms: int = roundi(secs * 1000.0)
	var points: Array = HandyPoints.walking_strokes(0, fastest_ms, slowest_ms, slowdown_ms)
	var length_ms: float = float((points[points.size() - 1] as Dictionary)["t"])
	_walk_tween = create_tween()
	_walk_tween.tween_method(_steer_along.bind(points), 0.0, length_ms, length_ms / 1000.0)
	HandyService.start_filler_walk(fastest_ms, slowest_ms, slowdown_ms)
	AutoblowService.start_filler_walk(fastest_ms, slowest_ms, slowdown_ms)


# Sets the stroke to match the part of the script at `time_ms`.
func _steer_along(time_ms: float, points: Array) -> void:
	var next_index: int = clampi(
		HandyPoints.index_at_or_after(points, roundi(time_ms)), 1, points.size() - 1
	)
	var previous: Dictionary = points[next_index - 1]
	var next: Dictionary = points[next_index]
	var centre: int = (int(previous["x"]) + int(next["x"])) / 2
	var half_stroke: int = HandyPoints.WALK_STROKE_LENGTH / 2
	FunscriptPlayer.SetFillerParams(
		maxi(0, centre - half_stroke),
		mini(100, centre + half_stroke),
		int(next["t"]) - int(previous["t"])
	)


## Moves a resting stroke (start(0, 0, ...)) to `position`, 0-100, over `duration_ms`. Serial and Buttplug strokers
## only. A Handy on WiFi takes a script per change, which can't land in time for one move; it gets whole rhythms
## instead (play_notes).
func move_stroke(position: int, duration_ms: int) -> void:
	FunscriptPlayer.MoveFillerStroke(position, duration_ms)


## One stroke on a resting stroke, begun now: up to `height` over `rise_ms`, then down to the bottom over `fall_ms`.
## A new one replaces one still playing, from wherever it has got to. Serial and Buttplug strokers only, as
## move_stroke.
func stroke_once(height: int, rise_ms: int, fall_ms: int) -> void:
	_end_notes()
	move_stroke(height, rise_ms)
	# These have no single stroke: the tap is a jump in speed.
	AutoblowService.beat_once(rise_ms)
	FunscriptPlayer.BeatLevelDevices(maxi(rise_ms, BEAT_MS))
	_notes_tween = create_tween()
	_notes_tween.tween_interval(rise_ms / 1000.0)
	_notes_tween.tween_callback(move_stroke.bind(0, fall_ms))


## A rhythm of notes on a resting stroke: the stroke reaches the bottom at each of `times_ms` from now (rising),
## and its top halfway through the wait before each (HandyPoints.notes). A Handy gets it as one script; serial and
## Buttplug strokers get each move as it falls due. A new stroke, or a new rhythm, replaces one still playing.
func play_notes(times_ms: Array) -> void:
	_handy_told_ahead = false
	_end_notes()
	var points: Array = HandyPoints.notes(times_ms)
	if points.size() < 2:
		return
	_notes_tween = create_tween()
	for index: int in range(1, points.size()):
		var move_ms: int = int(points[index]["t"]) - int(points[index - 1]["t"])
		_notes_tween.tween_callback(move_stroke.bind(int(points[index]["x"]), move_ms))
		_notes_tween.tween_interval(move_ms / 1000.0)
	HandyService.start_filler_notes(points)
	AutoblowService.start_filler_notes(times_ms)
	_beat_at_each_of(times_ms)


# A beat on the oscillating devices and the vibrators at each of `times_ms` from now, each over before the next begins.
func _beat_at_each_of(times_ms: Array) -> void:
	_beats_tween = create_tween()
	var waited_ms: int = 0
	for index: int in times_ms.size():
		var note_ms: int = int(times_ms[index])
		var lasts_ms: int = BEAT_MS
		if index + 1 < times_ms.size():
			lasts_ms = mini(lasts_ms, (int(times_ms[index + 1]) - note_ms) / 2)
		_beats_tween.tween_interval(maxi(0, note_ms - waited_ms) / 1000.0)
		_beats_tween.tween_callback(FunscriptPlayer.BeatLevelDevices.bind(lasts_ms))
		waited_ms = maxi(waited_ms, note_ms)


## Moves secondary axes, {axis: position}, over `duration_ms`. Serial only: every other device ignores this.
func move_axes(positions: Dictionary, duration_ms: int) -> void:
	for axis: String in positions:
		FunscriptPlayer.MoveGameAxis(axis, float(positions[axis]), duration_ms)


## Makes secondary axes go with the stroke until it stops. `path` gives {axis: position} for each of
## MiniGameAxes.STROKE_PLACES (the stroke's bottom, halfway up, its top, halfway down), and each axis moves from one
## place to the next in step with the stroke. Call it as the stroke starts. Serial only, like move_axes.
func follow_stroke(path: Dictionary) -> void:
	FunscriptPlayer.ClearFillerFollowers()
	for axis: String in path[MiniGameAxes.STROKE_BOTTOM]:
		FunscriptPlayer.SetFillerFollower(
			axis,
			float(path[MiniGameAxes.STROKE_BOTTOM][axis]),
			float(path[MiniGameAxes.STROKE_RISING][axis]),
			float(path[MiniGameAxes.STROKE_TOP][axis]),
			float(path[MiniGameAxes.STROKE_FALLING][axis])
		)


## Leaves the axes that went with the stroke where they are, free for a movement of their own.
func stop_following_stroke() -> void:
	FunscriptPlayer.ClearFillerFollowers()


## Plays [{positions, ms}] steps in order, each moving the axes over its `ms`. A new one replaces one still playing.
func play_axis_moves(steps: Array) -> void:
	_end_axis_moves()
	_axis_moves_tween = create_tween()
	for step: Dictionary in steps:
		var duration_ms: int = int(step["ms"])
		_axis_moves_tween.tween_callback(move_axes.bind(step["positions"], duration_ms))
		_axis_moves_tween.tween_interval(duration_ms / 1000.0)


## Ends the stroke with every device gliding back to the middle.
func ease_out() -> void:
	_handy_told_ahead = false
	_end_walk()
	_end_notes()
	_end_axis_moves()
	FunscriptPlayer.StopFiller()  # already eases to neutral
	HandyService.ease_filler_home()
	AutoblowService.stop_filler()  # a live speed has no position to glide to: it just stops


## Stops every device. Both halves are idempotent and neither is conditional on this having started
## the stroke — a stop is the one call that must never be skipped on a guess about what is running.
func stop() -> void:
	_handy_told_ahead = false
	_end_walk()
	_end_notes()
	_end_axis_moves()
	FunscriptPlayer.StopFiller()
	HandyService.stop_filler()
	AutoblowService.stop_filler()


func _end_axis_moves() -> void:
	if _axis_moves_tween != null:
		_axis_moves_tween.kill()
		_axis_moves_tween = null


func _end_notes() -> void:
	if _notes_tween != null:
		_notes_tween.kill()
		_notes_tween = null
	if _beats_tween != null:
		_beats_tween.kill()
		_beats_tween = null


func _end_walk() -> void:
	if _walk_tween != null:
		_walk_tween.kill()
		_walk_tween = null
