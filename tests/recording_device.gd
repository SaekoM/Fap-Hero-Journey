extends MiniGameDevice

# Records what a mini-game view asks of the device, without any hardware. Shared by the view tests.

var calls: Array[String] = []
var held_half_cycles_ms: Array[int] = []
var streamed_axes: Array[Dictionary] = []
var axis_moves: Array = []
var rhythms_played: Array = []  # each the times a play_notes was given
var strokes: Array = []  # each stroke_once asked for, as [height, rise_ms, fall_ms]
var stroke_moves: Array = []  # each move_stroke asked for, as [position, duration_ms]
var moved_axes: Array[Dictionary] = []  # each move_axes asked for
var stroke_followers: Array = []  # the path each follow_stroke was given
var strokes_told_ahead: Array = []  # what each stroke_ahead was given


func stream_axes(positions: Dictionary) -> void:
	streamed_axes.append(positions)


func move_axes(positions: Dictionary, _duration_ms: int) -> void:
	moved_axes.append(positions)


func play_axis_moves(steps: Array) -> void:
	axis_moves.append(steps)


func stroke_ahead(strokes: Array) -> void:
	strokes_told_ahead.append(strokes)


func follow_stroke(path: Dictionary) -> void:
	stroke_followers.append(path)


func stop_following_stroke() -> void:
	calls.append("stop_following_stroke")


func hold(_lo: int, _hi: int, half_cycle_ms: int) -> void:
	calls.append("hold")
	held_half_cycles_ms.append(half_cycle_ms)


func move_stroke(position: int, duration_ms: int) -> void:
	stroke_moves.append([position, duration_ms])


func stroke_once(height: int, rise_ms: int, fall_ms: int) -> void:
	strokes.append([height, rise_ms, fall_ms])


func play_notes(times_ms: Array) -> void:
	rhythms_played.append(times_ms)


func walk(_fastest_ms: int, _slowest_ms: int, _secs: float) -> void:
	calls.append("walk")


func ease_out() -> void:
	calls.append("ease_out")


func stop() -> void:
	calls.append("stop")
