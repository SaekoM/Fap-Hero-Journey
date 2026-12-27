class_name RedLightGame
extends RefCounted

# Red Light, Green Light (node host, skill): a track runs from start to finish under a light. While the light is
# green, holding moves the player along; when it turns red they must have let go. Being caught costs ground and
# play goes on (the owner's choices). It ends at the finish or when the time runs out. Rules and scoring:
# MINIGAMES_DESIGN.md → "Red Light, Green Light".
#
# Pure state machine, driven by tick(). Fair by rule: the first light is green for at least a second; a red is
# never shorter than the grace plus a margin; and how long each light lasts is drawn from the seed, one draw a
# light, so the same seed gives the same lights whatever the player does.

const KIND: String = "red_light"

const GREEN: String = "green"
const AMBER: String = "amber"
const RED: String = "red"

const END_NONE: String = ""
const END_FINISHED: String = "finished"
const END_TIME_UP: String = "time_up"

# {knob: [min, max, default]}
const KNOB_RANGES: Dictionary = {
	"distance_s": [8, 60, 20],
	"time_limit_s": [20, 180, 45],
	"green_min_ms": [1000, 6000, 1500],
	"green_max_ms": [1000, 6000, 4000],
	"red_min_ms": [1000, 5000, 1500],
	"red_max_ms": [1000, 5000, 3000],
	"grace_ms": [150, 600, 350],
	"warning_ms": [0, 1000, 0],
	"setback_pct": [5, 100, 15],
}

const FIRST_GREEN_AT_LEAST_MS: int = 1000
# A red lasts at least this much longer than the grace, so there is always time to be seen standing still.
const RED_MARGIN_MS: int = 300
# After a catch nothing the player does counts for this long, so one mistake can't be counted twice.
const CATCH_FREEZE_MS: int = 600
# With `quickens` on, a light drawn while the player is in the last third of the track lasts this share as long.
const QUICKENS_FROM: float = 2.0 / 3.0
const QUICKENED_SHARE: float = 0.7
# The clock moves in steps no longer than this, so a slow frame can't carry a held key through a red unseen.
const STEP_MS: float = 10.0

const FINISHED_SCORE: int = 100
const CATCH_COST: int = 10
const LOWEST_FINISHED_SCORE: int = 50
const UNFINISHED_SHARE: float = 0.5

# What happened during a tick, for the view to show.
const EVENT_LIGHT: String = "light"
const EVENT_CAUGHT: String = "caught"
const EVENT_ENDED: String = "ended"

var light: String = GREEN
var catches: int = 0
var end_reason: String = END_NONE

var _knobs: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _distance_ms: float = 0.0
var _time_limit_ms: float = 0.0
var _grace_ms: float = 0.0
var _setback_ms: float = 0.0

var _played_ms: float = 0.0
var _position_ms: float = 0.0  # how far along the track, as the holding it has taken
var _light_left_ms: float = 0.0
var _grace_left_ms: float = 0.0
var _freeze_left_ms: float = 0.0
# After a catch the player has to let go before holding counts again: a key still down is not a second mistake,
# and not a way to creep forward either.
var _must_let_go: bool = false
var _held_last_step: bool = false  # whether holding counted on the step before, to tell a fresh press


static func normalize_knobs(raw: Dictionary) -> Dictionary:
	var knobs: Dictionary = {}
	for knob: String in KNOB_RANGES:
		var bounds: Array = KNOB_RANGES[knob]
		knobs[knob] = clampi(int(raw.get(knob, bounds[2])), int(bounds[0]), int(bounds[1]))
	knobs["green_max_ms"] = maxi(int(knobs["green_max_ms"]), int(knobs["green_min_ms"]))
	knobs["red_max_ms"] = maxi(int(knobs["red_max_ms"]), int(knobs["red_min_ms"]))
	knobs["quickens"] = bool(raw.get("quickens", false))
	knobs["show_tiers"] = bool(raw.get("show_tiers", true))
	return knobs


# The score for a game that ended at `position_share` of the track (0–1) with `catch_count` catches. Reaching the
# finish always beats not reaching it (the owner approved this, 2026-11-16).
static func score_for(finished: bool, position_share: float, catch_count: int) -> int:
	if finished:
		return maxi(LOWEST_FINISHED_SCORE, FINISHED_SCORE - CATCH_COST * catch_count)
	return roundi(100.0 * UNFINISHED_SHARE * clampf(position_share, 0.0, 1.0))


# About how long a game with these knobs takes to play, in seconds: its time limit at most, and never less than
# the holding the track takes.
static func estimated_secs(raw_knobs: Dictionary) -> int:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	var greens: float = (int(knobs["green_min_ms"]) + int(knobs["green_max_ms"])) / 2.0
	var reds: float = (int(knobs["red_min_ms"]) + int(knobs["red_max_ms"])) / 2.0
	# The lights are green for this share of the time, so the track takes that much longer than its holding.
	var green_share: float = greens / (greens + reds)
	var likely: float = int(knobs["distance_s"]) / green_share
	return roundi(minf(likely, float(knobs["time_limit_s"])))


# Whether the track can be finished in the time at all, holding through every green.
static func can_be_finished(raw_knobs: Dictionary) -> bool:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	var greens: float = (int(knobs["green_min_ms"]) + int(knobs["green_max_ms"])) / 2.0
	var reds: float = (int(knobs["red_min_ms"]) + int(knobs["red_max_ms"])) / 2.0
	return int(knobs["distance_s"]) <= int(knobs["time_limit_s"]) * greens / (greens + reds)


# `time_scale` is the player's assist: half as much grace again, and half the setback.
func _init(raw_knobs: Dictionary, rng_seed: int, time_scale: float = 1.0) -> void:
	_knobs = normalize_knobs(raw_knobs)
	_rng.seed = rng_seed
	_distance_ms = int(_knobs["distance_s"]) * 1000.0
	_time_limit_ms = int(_knobs["time_limit_s"]) * 1000.0
	_grace_ms = int(_knobs["grace_ms"]) * time_scale
	var setback_share: float = int(_knobs["setback_pct"]) / 100.0
	if time_scale > 1.0:
		setback_share /= 2.0
	_setback_ms = _distance_ms * setback_share
	_begin_green(true)


# ── The clock ────────────────────────────────────────────────────────────────


# Moves the game on by `delta_ms` with the key `holding` or not. Returns what happened, in order: EVENT_LIGHT each
# time the light changed, EVENT_CAUGHT for a catch, EVENT_ENDED once it is over.
func tick(delta_ms: float, holding: bool) -> Array[String]:
	var events: Array[String] = []
	var left: float = delta_ms
	while left > 0.0 and not is_finished():
		var step: float = minf(left, STEP_MS)
		left -= step
		_step(step, holding, events)
	return events


func _step(step_ms: float, holding: bool, events: Array[String]) -> void:
	_played_ms += step_ms
	if not holding:
		_must_let_go = false
	var counts_as_holding: bool = holding and _freeze_left_ms <= 0.0 and not _must_let_go
	_freeze_left_ms = maxf(0.0, _freeze_left_ms - step_ms)
	var pressed_just_now: bool = counts_as_holding and not _held_last_step
	_held_last_step = counts_as_holding
	if light == RED:
		_grace_left_ms = maxf(0.0, _grace_left_ms - step_ms)
		# Still holding when the grace runs out, or pressing at any time during a red, grace or not.
		if counts_as_holding and (_grace_left_ms <= 0.0 or pressed_just_now):
			_catch(events)
	elif counts_as_holding:
		_position_ms += step_ms
		if _position_ms >= _distance_ms:
			_position_ms = _distance_ms
			_end(END_FINISHED, events)
			return
	if _played_ms >= _time_limit_ms:
		_end(END_TIME_UP, events)
		return
	_light_left_ms -= step_ms
	if light == GREEN and warning_ms() > 0.0 and _light_left_ms <= warning_ms():
		light = AMBER
		events.append(EVENT_LIGHT)
	if _light_left_ms <= 0.0:
		if light == RED:
			_begin_green(false)
		else:
			_begin_red()
		events.append(EVENT_LIGHT)


func _catch(events: Array[String]) -> void:
	catches += 1
	_position_ms = maxf(0.0, _position_ms - _setback_ms)
	_freeze_left_ms = CATCH_FREEZE_MS
	_must_let_go = true
	_held_last_step = false
	events.append(EVENT_CAUGHT)


func _end(reason: String, events: Array[String]) -> void:
	end_reason = reason
	events.append(EVENT_ENDED)


# ── The lights ───────────────────────────────────────────────────────────────


# A green, with its warning at the end where the creator set one: the warning is part of the green, so the
# player may still be moving through it.
func _begin_green(is_first: bool) -> void:
	light = GREEN
	var lasts: float = _draw_ms("green_min_ms", "green_max_ms")
	if is_first:
		lasts = maxf(lasts, FIRST_GREEN_AT_LEAST_MS)
	_light_left_ms = maxf(lasts, warning_ms())


func _begin_red() -> void:
	light = RED
	_grace_left_ms = _grace_ms
	_light_left_ms = maxf(_draw_ms("red_min_ms", "red_max_ms"), _grace_ms + RED_MARGIN_MS)


# How much of the end of each green is its warning; 0 with none.
func warning_ms() -> float:
	return float(_knobs["warning_ms"])


# How long the light that is on has left. A light's length is settled as it comes on.
func light_left_ms() -> float:
	return _light_left_ms


# How long the next light lasts: between the creator's least and most, and shorter once the player nears the
# finish if the lights quicken. One draw from the seed for each light, whatever the player has done.
func _draw_ms(least_knob: String, most_knob: String) -> float:
	var drawn: float = lerpf(float(_knobs[least_knob]), float(_knobs[most_knob]), _rng.randf())
	if bool(_knobs["quickens"]) and position_share() >= QUICKENS_FROM:
		drawn *= QUICKENED_SHARE
	return drawn


# ── Reading the game ─────────────────────────────────────────────────────────


func is_finished() -> bool:
	return end_reason != END_NONE


# How far along the track the player is, 0–1.
func position_share() -> float:
	return clampf(_position_ms / _distance_ms, 0.0, 1.0) if _distance_ms > 0.0 else 1.0


func time_left_ms() -> float:
	return maxf(0.0, _time_limit_ms - _played_ms)


# Whether the player is moving along the track right now, given whether the key is `holding`: the light lets
# them, and no catch is holding them back.
func is_moving(holding: bool) -> bool:
	return (
		holding
		and not is_finished()
		and light != RED
		and _freeze_left_ms <= 0.0
		and not _must_let_go
	)


# Whether the player is being held still after a catch.
func is_frozen() -> bool:
	return _freeze_left_ms > 0.0


# 0–100 (score_for).
func score() -> int:
	return score_for(end_reason == END_FINISHED, position_share(), catches)
