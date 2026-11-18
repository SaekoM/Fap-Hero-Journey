class_name HandyPoints
extends RefCounted

# Pure HSP point math for HandyService — funscript actions → Handy Streaming
# Protocol points, and the lookahead-window batching that streams them into the
# device buffer. Kept a `class_name` (not on the HandyService autoload) so it's
# statically resolvable and unit-testable without standing up the singleton —
# the same split the project uses for DeviceRouting / ForkResolver / JourneyAudit.

const MAX_POINTS_PER_ADD: int = 100  # HSP hard cap per /hsp/add
# Walking strokes (walking_strokes): how long each small stroke is, and how far the band it sits in moves along
# the 0-100 range per stroke.
const WALK_STROKE_LENGTH: int = 26
const WALK_STEP_PER_STROKE: int = 6
# How long the slowest strokes run on after the slowdown, until a new stroke replaces them.
const WALK_TAIL_MS: int = 6000
# A note's upstroke keeps one speed: this long a rise covers the whole range, and no stroke is shorter than the
# shortest.
const NOTE_FULL_RISE_MS: int = 350
const NOTE_SHORTEST_STROKE: int = 12


# Vector2(at_ms, pos) → [{t:int ms, x:int 0-100}], clamped and int-coerced.
# `actions` is the time-sorted shape JourneyData.read_funscript_actions returns.
static func actions_to_points(actions: Array) -> Array:
	var out: Array = []
	for a: Vector2 in actions:
		out.append({"t": maxi(0, roundi(a.x)), "x": clampi(roundi(a.y), 0, 100)})
	return out


# First index whose point time is ≥ `t` (points are time-sorted), or points.size() when every
# point is before t. Binary search. Used to seed a play/seek window at the CURRENT position:
# start_time is video_ms, so the batch must begin at video_ms too — sending from index 0 hands
# the device the OPENING seconds of the script while it plays from the middle, so it starves and
# the per-second feed has to grind forward for seconds before anything lands.
static func index_at_or_after(points: Array, t: int) -> int:
	var lo: int = 0
	var hi: int = points.size()
	while lo < hi:
		var mid: int = (lo + hi) / 2
		if int((points[mid] as Dictionary)["t"]) < t:
			lo = mid + 1
		else:
			hi = mid
	return lo


# The next batch to stream: points from `from_idx` whose t ≤ until_t, capped at
# MAX_POINTS_PER_ADD. Returns {batch, next_idx} — next_idx is the cursor to
# resume from (and doubles as the HSP tail-point stream index).
static func points_in_window(points: Array, from_idx: int, until_t: int) -> Dictionary:
	var batch: Array = []
	var i: int = from_idx
	while i < points.size() and int((points[i] as Dictionary)["t"]) <= until_t:
		batch.append(points[i])
		i += 1
		if batch.size() >= MAX_POINTS_PER_ADD:
			break
	return {"batch": batch, "next_idx": i}


# Interpolated position (0-100) at time `t` across a time-sorted point stream; clamped to the ends.
# Used to read where the device currently is so a replacing override can ease in from there.
static func sample_pos(points: Array, t: int) -> int:
	if points.is_empty():
		return 50
	if t <= int((points[0] as Dictionary)["t"]):
		return int((points[0] as Dictionary)["x"])
	var last: Dictionary = points[points.size() - 1]
	if t >= int(last["t"]):
		return int(last["x"])
	var i: int = index_at_or_after(points, t)  # first point at/after t → bracket is [i-1, i]
	var a: Dictionary = points[i - 1]
	var b: Dictionary = points[i]
	var ta: int = int(a["t"])
	var tb: int = int(b["t"])
	if tb <= ta:
		return int(b["x"])
	var f: float = float(t - ta) / float(tb - ta)
	return clampi(roundi(lerpf(float(a["x"]), float(b["x"]), f)), 0, 100)


# Where a script's clock stands `elapsed_ms` after it began. A looping script wraps; another stays on its end.
static func script_time(points: Array, elapsed_ms: int, looping: bool) -> int:
	if points.is_empty():
		return 0
	var length: int = int((points[points.size() - 1] as Dictionary)["t"])
	if length <= 0:
		return 0
	return posmod(elapsed_ms, length) if looping else mini(elapsed_ms, length)


# Whether the stroke is on its way up at time `t`. False past the script's last point.
static func is_rising_at(points: Array, t: int) -> bool:
	var i: int = index_at_or_after(points, t + 1)
	if i <= 0 or i >= points.size():
		return false
	return int((points[i] as Dictionary)["x"]) > int((points[i - 1] as Dictionary)["x"])


# One full cycle of a stroke, bottom to top and back. Looping it is an endless alternating stroke.
static func stroke_cycle(bottom: int, top: int, half_cycle_ms: int) -> Array:
	return [
		{"t": 0, "x": bottom},
		{"t": half_cycle_ms, "x": top},
		{"t": half_cycle_ms * 2, "x": bottom},
	]


# The time in a stroke_cycle at which the device is at `pos` and heading the same way, so a new stroke can
# carry on from an old one instead of going back to the bottom.
static func cycle_time_at(pos: int, rising: bool, bottom: int, top: int, half_cycle_ms: int) -> int:
	if top <= bottom:
		return 0
	var along_stroke: float = clampf(float(pos - bottom) / float(top - bottom), 0.0, 1.0)
	var time_up: int = roundi(along_stroke * half_cycle_ms)
	return time_up if rising else (half_cycle_ms * 2 - time_up) % (half_cycle_ms * 2)


# How high the stroke rises ahead of a note, given `rise_ms` to rise in. The rise keeps one speed, so a longer wait
# is a longer stroke, up to the whole range.
static func note_height(rise_ms: int) -> int:
	return clampi(roundi(100.0 * rise_ms / NOTE_FULL_RISE_MS), NOTE_SHORTEST_STROKE, 100)


# A rhythm of notes from the bottom of the stroke. The stroke reaches the bottom at each note's time, one of
# `times_ms` (rising), and its top halfway through the wait before it, so it rises and falls evenly, as a scripted
# video's strokes do. The first note needs its time to be later than 0, to have a wait to stroke in; a note with no
# wait before it is left out.
static func notes(times_ms: Array) -> Array:
	var points: Array = [{"t": 0, "x": 0}]
	for time_ms: int in times_ms:
		var wait_ms: int = time_ms - int((points[-1] as Dictionary)["t"])
		if wait_ms < 2:
			continue
		var rise_ms: int = rise_ms_in(wait_ms)
		points.append({"t": time_ms - wait_ms + rise_ms, "x": note_height(rise_ms)})
		points.append({"t": time_ms, "x": 0})
	return points


# Full strokes whose pace changes at times known ahead, from `from_pos`, and then stillness. `strokes` are
# [half_cycle_ms, lasts_ms] in order: at that pace (one stroke in one direction taking `half_cycle_ms`) for that
# long. A stroke under way when the pace changes carries on at the new pace, and the one under way at the very end
# stops where it has got to, on time.
static func timed_strokes(from_pos: int, strokes: Array) -> Array:
	var points: Array = [{"t": 0, "x": clampi(from_pos, 0, 100)}]
	var time_ms: float = 0.0
	var position: float = clampf(from_pos, 0.0, 100.0)
	var rising: bool = position < 50.0
	for stroke: Array in strokes:
		var half_cycle_ms: float = maxf(1.0, float(stroke[0]))
		var pace_ends_ms: float = time_ms + float(stroke[1])
		while pace_ends_ms - time_ms >= 1.0:
			var target: float = 100.0 if rising else 0.0
			var to_the_end_ms: float = half_cycle_ms * absf(target - position) / 100.0
			if to_the_end_ms < 1.0:
				rising = not rising
				continue
			var move_ms: float = minf(to_the_end_ms, pace_ends_ms - time_ms)
			position = move_toward(position, target, 100.0 * move_ms / half_cycle_ms)
			time_ms += move_ms
			var point: Dictionary = {"t": roundi(time_ms), "x": roundi(position)}
			if int(points[-1]["t"]) == int(point["t"]):
				points[-1] = point  # too short a move to have a time of its own
			else:
				points.append(point)
			if move_ms >= to_the_end_ms:
				rising = not rising
	return points


# How far into the script `points` a device should start when it is sent `late_ms` after it was asked for: that
# far in, so it is level with the screen, and never past the script's end.
static func catch_up_ms(points: Array, late_ms: int) -> int:
	if points.is_empty():
		return 0
	return clampi(late_ms, 0, int((points[-1] as Dictionary)["t"]))


# How long the upstroke takes in a wait of `wait_ms` between two notes: half of it, the downstroke taking the rest.
static func rise_ms_in(wait_ms: int) -> int:
	return wait_ms / 2


# Small quick strokes whose band walks up the 0-100 range and back down, from `from_pos`. Each stroke takes
# from `fastest_ms` to `slowest_ms` as the slowdown runs across `slowdown_ms`, then WALK_TAIL_MS more at the
# slowest. It's all one script, because a WiFi Handy can't take a new one as often as the stroke changes.
static func walking_strokes(
	from_pos: int, fastest_ms: int, slowest_ms: int, slowdown_ms: int
) -> Array:
	var half_stroke: int = WALK_STROKE_LENGTH / 2
	var lowest_centre: int = half_stroke
	var highest_centre: int = 100 - half_stroke
	var centre: int = clampi(from_pos, lowest_centre, highest_centre)
	var climbing: bool = from_pos < 50
	var stroke_goes_up: bool = true
	var points: Array = [{"t": 0, "x": from_pos}]
	var t: int = 0
	while t < slowdown_ms + WALK_TAIL_MS:
		var progress: float = clampf(float(t) / float(maxi(1, slowdown_ms)), 0.0, 1.0)
		t += maxi(1, roundi(lerpf(fastest_ms, slowest_ms, progress)))
		centre += WALK_STEP_PER_STROKE if climbing else -WALK_STEP_PER_STROKE
		if centre >= highest_centre or centre <= lowest_centre:
			centre = clampi(centre, lowest_centre, highest_centre)
			climbing = not climbing
		points.append({"t": t, "x": centre + (half_stroke if stroke_goes_up else -half_stroke)})
		stroke_goes_up = not stroke_goes_up
	return points


# Prepends a bridge point at `from_pos` (where the device currently is) and shifts the stream back by
# `bridge_ms`, so the device eases from its current position into the script over that window instead of
# snapping to the script's first point — the jerk when one override flush-replaces another (or a round).
static func bridge_from(points: Array, from_pos: int, bridge_ms: int) -> Array:
	if points.is_empty() or bridge_ms <= 0 or from_pos < 0:
		return points
	var out: Array = [{"t": 0, "x": clampi(from_pos, 0, 100)}]
	for p: Variant in points:
		out.append({"t": int((p as Dictionary)["t"]) + bridge_ms, "x": int((p as Dictionary)["x"])})
	return out


# Applies the active stroke effects to a point stream so the Handy plays the
# MODIFIED script (items / curses / boss modifiers reach the device). `effects`
# is InventoryService.GetActiveEffects()'s shape — [{kind, factor?/min?/max?}];
# non-stroke kinds are ignored. Timestamps are untouched (only x changes), so
# the streamed points stay aligned to the video clock.
#
# IMPORTANT: the mirror→scale→clamp order + formulas MUST stay in lockstep with
# FunscriptPlayer.TransformPos (C#, the runtime source of truth) and its
# GDScript twin FunscriptPreview._transform_pos_at. Change one → change all.
# `block` = the device ignores the script: a flat hold line at `hold_pos`.
static func apply_effects(points: Array, effects: Array, hold_pos: int = 50) -> Array:
	if points.is_empty():
		return []
	if _has_kind(effects, "block"):
		var held: Array = []
		for p: Dictionary in points:
			held.append({"t": int(p["t"]), "x": clampi(hold_pos, 0, 100)})
		return held

	# Precompute the composed scale factor + mirror parity once (they're global).
	var mirrored: bool = _count_kind(effects, "reverse") % 2 == 1
	var scale_factor: float = 1.0
	for e: Dictionary in effects:
		if str(e.get("kind", "")) == "scale" and e.has("factor"):
			scale_factor *= float(e["factor"])

	var out: Array = []
	for i: int in points.size():
		var pos: float = _mirror(float((points[i] as Dictionary)["x"]), mirrored)
		# Scale around each stroke's local centre (neighbour midpoint).
		if not is_equal_approx(scale_factor, 1.0):
			var prev: float = _mirror(float((points[maxi(0, i - 1)] as Dictionary)["x"]), mirrored)
			var nxt: float = _mirror(
				float((points[mini(points.size() - 1, i + 1)] as Dictionary)["x"]), mirrored
			)
			var center: float = (prev + nxt) * 0.5
			pos = center + (pos - center) * scale_factor
		# Clamp into a sub-range (stacks successively).
		for e: Dictionary in effects:
			if str(e.get("kind", "")) == "clamp":
				var mn: float = float(e.get("min", 0))
				var mx: float = float(e.get("max", 100))
				pos = mn + clampf(pos, 0.0, 100.0) / 100.0 * (mx - mn)
		out.append({"t": int((points[i] as Dictionary)["t"]), "x": clampi(roundi(pos), 0, 100)})
	return out


static func _mirror(v: float, mirrored: bool) -> float:
	return 100.0 - v if mirrored else v


# Shifts every timestamp by `offset_ms` — how the Handy delay is expressed. A point at t now
# plays `offset` ms later relative to the video, so POSITIVE = more delay.
#
# NOT on /hsp/play's start_time, which is what 0.6.0 did: that anchor was `maxi(0, video_ms -
# delay)` and start_time can't go negative, so at a round start (where video_ms is small) the
# clamp silently ate the delay. A timestamp shift has no such floor.
#
# A negative offset moves points earlier; any landing before 0 are dropped — already past, and
# t < 0 isn't a legal HSP timestamp. Costs at most |offset| ms (≤2s) off the front.
static func offset_points(points: Array, offset_ms: int) -> Array:
	if offset_ms == 0:
		return points
	var out: Array = []
	for p: Dictionary in points:
		var t: int = int(p["t"]) + offset_ms
		if t >= 0:
			out.append({"t": t, "x": int(p["x"])})
	return out


# Estimates the client→server clock offset from a set of /servertime samples
# (each {sent, recv, server_time}, all ms). Keeps the lowest-round-trip sample
# (least queueing noise) and assumes the server stamped at the round-trip
# midpoint. Returns `offset` such that server_time_now ≈ local_now + offset —
# used to fill /hsp/play's server_time so the device can compensate transit lag.
static func best_offset_from_samples(samples: Array) -> int:
	var best_rtt: int = 1 << 62
	var best_offset: int = 0
	for s: Dictionary in samples:
		var rtt: int = int(s["recv"]) - int(s["sent"])
		if rtt < best_rtt:
			best_rtt = rtt
			best_offset = int(s["server_time"]) + rtt / 2 - int(s["recv"])
	return best_offset


static func _has_kind(effects: Array, kind: String) -> bool:
	for e: Dictionary in effects:
		if str(e.get("kind", "")) == kind:
			return true
	return false


static func _count_kind(effects: Array, kind: String) -> int:
	var n: int = 0
	for e: Dictionary in effects:
		if str(e.get("kind", "")) == kind:
			n += 1
	return n
