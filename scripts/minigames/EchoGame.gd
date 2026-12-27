class_name EchoGame
extends TurnScoreGame

# Echo (Rhythm family, node host, skill): a rhythm plays, and the player taps it back on one key, for several
# rounds. Rules and scoring: MINIGAMES_DESIGN.md → "Echo".
#
# Pure state machine. A rhythm is the times of its taps in milliseconds, the first at 0. A round is scored by the
# gaps between the player's taps, never by when the taps fell on the clock: a constant delay (Bluetooth audio, a slow
# display) cancels out, and one slip costs only the gaps beside it, not every tap after it.

const KIND: String = "echo"

# {knob: [min, max, default]}
const KNOB_RANGES: Dictionary = {
	"rounds": [1, 10, 3],
	"beats": [3, 12, 5],
	"tempo_bpm": [60, 180, 100],
	"replays": [0, 3, 1],
	"tolerance_ms": [60, 300, 150],
}

# Where the rhythms come from: drawn from the seed, or tapped in by the creator.
const SOURCE_RANDOM: String = "random"
const SOURCE_AUTHORED: String = "authored"
const SOURCES: Array[String] = [SOURCE_RANDOM, SOURCE_AUTHORED]

# How uneven a drawn rhythm's gaps are.
const RHYTHM_STRAIGHT: String = "straight"
const RHYTHM_MIXED: String = "mixed"
const RHYTHM_SYNCOPATED: String = "syncopated"
const RHYTHM_KINDS: Array[String] = [RHYTHM_STRAIGHT, RHYTHM_MIXED, RHYTHM_SYNCOPATED]
# The gaps each kind draws from, in beats. A length listed twice is drawn twice as often.
const GAP_BEATS: Dictionary = {
	RHYTHM_STRAIGHT: [1.0],
	RHYTHM_MIXED: [0.5, 1.0, 1.0, 2.0],
	RHYTHM_SYNCOPATED: [0.5, 0.75, 1.0, 1.5],
}
# No two taps of any rhythm are closer than this: nobody can tap faster, and a device couldn't follow.
const SHORTEST_GAP_MS: int = 150

# A rhythm the creator taps in.
const MOST_RHYTHMS: int = 10
const FEWEST_TAPS: int = 3
const MOST_TAPS: int = 16
const LONGEST_RHYTHM_MS: int = 10000

# The player's assist adds this many replays, beside widening the tolerance.
const ASSIST_EXTRA_REPLAYS: int = 1

# The staging around a rhythm, which the view plays and the editor's estimate counts: a breath before it, a breath
# after it, and how long a player typically waits before tapping.
const LEAD_IN_MS: int = 800
const AFTER_RHYTHM_MS: int = 400
const TYPICAL_WAIT_MS: int = 1200
const AFTER_ROUND_MS: int = 900

var tolerance_ms: float = 150.0
var replays_left: int = 0
# The round just scored: the player's taps, the first at 0, and how each gap between them did.
var last_taps: Array[int] = []
var last_gap_accuracies: Array[float] = []

var _rhythms: Array[Array] = []  # one per round
var _replays_allowed: int = 0
var _taps: Array[int] = []  # this round's so far, as they were clocked


static func normalize_knobs(raw: Dictionary) -> Dictionary:
	var knobs: Dictionary = {}
	for knob: String in KNOB_RANGES:
		var bounds: Array = KNOB_RANGES[knob]
		knobs[knob] = clampi(int(raw.get(knob, bounds[2])), int(bounds[0]), int(bounds[1]))
	var source: String = str(raw.get("source", SOURCE_RANDOM))
	knobs["source"] = source if source in SOURCES else SOURCE_RANDOM
	var rhythm: String = str(raw.get("rhythm", RHYTHM_MIXED))
	knobs["rhythm"] = rhythm if rhythm in RHYTHM_KINDS else RHYTHM_MIXED
	knobs["grows"] = bool(raw.get("grows", false))
	knobs["show_rhythm"] = bool(raw.get("show_rhythm", false))
	knobs["show_tiers"] = bool(raw.get("show_tiers", true))
	knobs["rhythms"] = normalize_rhythms(raw.get("rhythms", []))
	return knobs


# The creator's rhythms made safe to play: each starts at 0 and runs forward, keeps no two taps closer than a
# player can tap, and stops at its longest length and its most taps. One left with too few taps is dropped.
static func normalize_rhythms(raw: Variant) -> Array:
	var rhythms: Array = []
	if not raw is Array:
		return rhythms
	for entry: Variant in raw:
		var rhythm: Array[int] = normalize_rhythm(entry)
		if rhythm.size() >= FEWEST_TAPS and rhythms.size() < MOST_RHYTHMS:
			rhythms.append(rhythm)
	return rhythms


static func normalize_rhythm(raw: Variant) -> Array[int]:
	var rhythm: Array[int] = []
	if not raw is Array or (raw as Array).is_empty():
		return rhythm
	var times: Array[int] = []
	for time: Variant in raw:
		times.append(int(time))
	times.sort()
	var first: int = times[0]
	for time: int in times:
		var since_first: int = time - first
		var too_close: bool = not rhythm.is_empty() and since_first - rhythm[-1] < SHORTEST_GAP_MS
		if too_close or since_first > LONGEST_RHYTHM_MS or rhythm.size() >= MOST_TAPS:
			continue
		rhythm.append(since_first)
	return rhythm


# Whether a game with these knobs plays the creator's rhythms. With none recorded it falls back to drawn ones, so
# the game is never unplayable.
static func plays_authored(knobs: Dictionary) -> bool:
	return str(knobs["source"]) == SOURCE_AUTHORED and not (knobs["rhythms"] as Array).is_empty()


# How many rounds a game with these knobs has: one per rhythm the creator tapped in, or as many as they set.
static func round_count(raw_knobs: Dictionary) -> int:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	return (knobs["rhythms"] as Array).size() if plays_authored(knobs) else int(knobs["rounds"])


# How each gap between `taps` did against the same gap of `rhythm`, 0–1: 1.0 for the same length, falling to 0.0
# once it is `tolerance` milliseconds out. A gap the player never tapped scores 0.0.
static func gap_accuracies(rhythm: Array, taps: Array, tolerance: float) -> Array[float]:
	var scored: Array[float] = []
	for index: int in range(1, rhythm.size()):
		if index >= taps.size():
			scored.append(0.0)
			continue
		var wanted_gap: int = int(rhythm[index]) - int(rhythm[index - 1])
		var tapped_gap: int = int(taps[index]) - int(taps[index - 1])
		scored.append(clampf(1.0 - absf(tapped_gap - wanted_gap) / maxf(1.0, tolerance), 0.0, 1.0))
	return scored


# About how long a game with these knobs takes to play, in seconds: each rhythm is heard once and tapped back once.
static func estimated_secs(raw_knobs: Dictionary) -> int:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	var total_ms: float = 0.0
	if plays_authored(knobs):
		for rhythm: Array in knobs["rhythms"]:
			total_ms += _round_ms(float(rhythm[-1]))
		return roundi(total_ms / 1000.0)
	var beat_ms: float = 60000.0 / int(knobs["tempo_bpm"])
	var lengths: Array = GAP_BEATS[knobs["rhythm"]]
	var typical_gap_ms: float = 0.0
	for beats: float in lengths:
		typical_gap_ms += maxf(SHORTEST_GAP_MS, beat_ms * beats) / lengths.size()
	for index: int in int(knobs["rounds"]):
		var gaps: int = int(knobs["beats"]) - 1 + (index if bool(knobs["grows"]) else 0)
		total_ms += _round_ms(gaps * typical_gap_ms)
	return roundi(total_ms / 1000.0)


static func _round_ms(rhythm_ms: float) -> float:
	return LEAD_IN_MS + AFTER_RHYTHM_MS + TYPICAL_WAIT_MS + AFTER_ROUND_MS + 2.0 * rhythm_ms


# `time_scale` is the player's assist: the tolerance is that much wider, and there is one more replay.
func _init(raw_knobs: Dictionary, rng_seed: int, time_scale: float = 1.0) -> void:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	tolerance_ms = int(knobs["tolerance_ms"]) * time_scale
	_replays_allowed = int(knobs["replays"]) + (ASSIST_EXTRA_REPLAYS if time_scale > 1.0 else 0)
	replays_left = _replays_allowed
	if plays_authored(knobs):
		for rhythm: Array in knobs["rhythms"]:
			_rhythms.append(rhythm.duplicate())
	else:
		_draw_rhythms(knobs, rng_seed)
	turn_count = _rhythms.size()


func _draw_rhythms(knobs: Dictionary, rng_seed: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed
	var beat_ms: float = 60000.0 / int(knobs["tempo_bpm"])
	var lengths: Array = GAP_BEATS[knobs["rhythm"]]
	for index: int in int(knobs["rounds"]):
		# A growing game keeps the last round's rhythm and adds one beat to its end.
		var rhythm: Array[int] = [0]
		if bool(knobs["grows"]) and index > 0:
			rhythm.assign(_rhythms[index - 1])
		var taps_wanted: int = int(knobs["beats"]) + (index if bool(knobs["grows"]) else 0)
		while rhythm.size() < taps_wanted:
			var beats: float = lengths[rng.randi_range(0, lengths.size() - 1)]
			rhythm.append(rhythm[-1] + maxi(SHORTEST_GAP_MS, roundi(beat_ms * beats)))
		_rhythms.append(rhythm)


# ── Input ────────────────────────────────────────────────────────────────────


# Spends one of this round's replays. Returns whether there was one, and the echo hadn't begun.
func use_replay() -> bool:
	if is_finished() or replays_left <= 0 or has_begun_echo():
		return false
	replays_left -= 1
	return true


# One tap, clocked at `at_ms` on any steady clock. The first begins the echo. Returns whether it was the rhythm's
# last, which scores the round and moves on to the next.
func tap(at_ms: int) -> bool:
	if is_finished():
		return false
	_taps.append(at_ms)
	if _taps.size() < current_rhythm().size():
		return false
	_score_round()
	return true


# The player stopped tapping partway: the round is scored on the taps made, and the rest count for nothing.
func end_echo() -> void:
	if not is_finished() and has_begun_echo():
		_score_round()


func _score_round() -> void:
	last_taps = []
	for at_ms: int in _taps:
		last_taps.append(at_ms - _taps[0])
	last_gap_accuracies = gap_accuracies(current_rhythm(), _taps, tolerance_ms)
	var total: float = 0.0
	for accuracy: float in last_gap_accuracies:
		total += accuracy
	_taps = []
	replays_left = _replays_allowed
	# Appended last: it is what moves current_rhythm() on to the next round.
	accuracies.append(total / last_gap_accuracies.size())


# ── Reading the game ─────────────────────────────────────────────────────────


# This round's rhythm: the times of its taps in milliseconds, the first at 0.
func current_rhythm() -> Array:
	return _rhythms[current_turn()]


# Drops the taps of an echo that was interrupted, so the player begins it again.
func forget_the_echo() -> void:
	if not is_finished():
		_taps.clear()


func has_begun_echo() -> bool:
	return not _taps.is_empty()


# How many of this round's taps the player has made.
func taps_made() -> int:
	return _taps.size()


# When the last tap was clocked. Only meaningful once the echo has begun.
func last_tap_ms() -> int:
	return _taps[-1] if has_begun_echo() else 0


# How long the player may go without tapping before the echo is taken as over: the rhythm's longest gap, and
# twice the tolerance on top.
func echo_timeout_ms() -> int:
	var rhythm: Array = current_rhythm()
	var longest_gap: int = 0
	for index: int in range(1, rhythm.size()):
		longest_gap = maxi(longest_gap, int(rhythm[index]) - int(rhythm[index - 1]))
	return longest_gap + roundi(2.0 * tolerance_ms)
