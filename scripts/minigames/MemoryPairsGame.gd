class_name MemoryPairsGame
extends RefCounted

# Memory Pairs (Memory family, node host, skill): cards lie face down in a grid, and the player turns two at a time.
# A match stays up. Rules and scoring: MINIGAMES_DESIGN.md → "Memory Pairs".
#
# Pure state machine. Only an avoidable mistake costs score. A failed turn is one in two cases:
#   - the first card's partner had already been face up, so the match was there to be made (owner, 2026-11-15);
#   - both cards had already been face up, so the player had seen that they don't match (owner, 2026-11-16).
# Any other failed turn was a guess at a card nobody had seen, and costs nothing.
#
# Cards are numbered by their place in the grid, row by row from the top left. A card's face is the number of its
# pair.

const KIND: String = "memory_pairs"

# {knob: [min, max, default]}
const KNOB_RANGES: Dictionary = {
	"pairs": [3, 12, 6],
	"time_limit_s": [0, 300, 90],
	"peek_ms": [0, 5000, 0],
	"flip_back_ms": [400, 2000, 900],
	"max_mistakes": [0, 20, 0],
}

# Each mistake takes this share off the score earned, down to a floor, as a Safe-Cracker's wrong tries do.
const MISTAKE_PENALTY: float = 0.1
const LOWEST_SHARE_KEPT: float = 0.4

# How many columns the grid has, by how many cards are on it.
const GRID_COLUMNS: Dictionary = {
	6: 3, 8: 4, 10: 5, 12: 4, 14: 5, 16: 4, 18: 6, 20: 5, 22: 6, 24: 6
}

# What turning a card did.
const TURN_IGNORED: String = ""
const TURN_FIRST: String = "first"  # the first card of a turn
const TURN_MATCH: String = "match"
const TURN_MISTAKE: String = "mistake"  # no match, and the player could have known
const TURN_UNLUCKY: String = "unlucky"  # no match, and nobody could have known

const END_NONE: String = ""
const END_FOUND: String = "found"
const END_TIME: String = "time"
const END_MISTAKES: String = "mistakes"

const NO_CARD: int = -1

var faces: Array[int] = []  # the pair each card belongs to, by its place in the grid
var pairs_found: int = 0
var mistakes: int = 0
var end_reason: String = END_NONE
var flip_back_ms: int = 900  # how long a failed pair stays up, assist included
var peek_ms: int = 0

var _pair_count: int = 0
var _max_mistakes: int = 0
var _time_limit_ms: int = 0
var _matched: Array[bool] = []
var _seen: Array[bool] = []  # has been face up at some point
var _first_card: int = NO_CARD  # the turn's first card, waiting for its second
var _first_card_was_seen: bool = false  # whether it had been face up before this turn
var _failed_pair: Array[int] = []  # the two cards of a failed turn, still up


static func normalize_knobs(raw: Dictionary) -> Dictionary:
	var knobs: Dictionary = {}
	for knob: String in KNOB_RANGES:
		var bounds: Array = KNOB_RANGES[knob]
		knobs[knob] = clampi(int(raw.get(knob, bounds[2])), int(bounds[0]), int(bounds[1]))
	return knobs


# The grid's columns and rows for `pair_count` pairs, as (columns, rows). The last row may be short.
static func grid_size(pair_count: int) -> Vector2i:
	var cards: int = pair_count * 2
	var columns: int = int(GRID_COLUMNS.get(cards, ceili(sqrt(float(cards)))))
	return Vector2i(columns, ceili(float(cards) / columns))


# The score for `found` of `pair_count` pairs after `mistakes_made` mistakes, 0–100.
static func score_for(found: int, pair_count: int, mistakes_made: int) -> int:
	var share_kept: float = maxf(LOWEST_SHARE_KEPT, 1.0 - MISTAKE_PENALTY * mistakes_made)
	return roundi(100.0 * found / pair_count * share_kept)


# Every score a game with these knobs can end on, as {score: true}.
static func reachable_scores(raw_knobs: Dictionary) -> Dictionary:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	var pair_count: int = int(knobs["pairs"])
	var most_mistakes: int = int(knobs["max_mistakes"])
	# Past the floor, another mistake changes nothing.
	var mistakes_that_matter: int = ceili((1.0 - LOWEST_SHARE_KEPT) / MISTAKE_PENALTY)
	var most_counted: int = mistakes_that_matter
	if most_mistakes > 0:
		most_counted = mini(most_mistakes, mistakes_that_matter)
	# Without a time limit or a mistake limit, a game can only end with every pair found.
	var can_stop_early: bool = int(knobs["time_limit_s"]) > 0 or most_mistakes > 0
	var scores: Dictionary = {}
	for found: int in range(0 if can_stop_early else pair_count, pair_count + 1):
		for mistakes_made: int in most_counted + 1:
			scores[score_for(found, pair_count, mistakes_made)] = true
	return scores


# `time_scale` is the player's assist: more time, and a failed pair stays up longer.
func _init(raw_knobs: Dictionary, rng_seed: int, time_scale: float = 1.0) -> void:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	_pair_count = int(knobs["pairs"])
	_max_mistakes = int(knobs["max_mistakes"])
	_time_limit_ms = roundi(int(knobs["time_limit_s"]) * 1000.0 * time_scale)
	flip_back_ms = roundi(int(knobs["flip_back_ms"]) * time_scale)
	peek_ms = int(knobs["peek_ms"])
	for pair: int in _pair_count:
		faces.append(pair)
		faces.append(pair)
	# Shuffled by hand so the layout comes from this game's own seeded generator, not the global one.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed
	for index: int in range(faces.size() - 1, 0, -1):
		var other: int = rng.randi_range(0, index)
		var held: int = faces[index]
		faces[index] = faces[other]
		faces[other] = held
	_matched.resize(faces.size())
	_seen.resize(faces.size())
	# A peek shows every card, so from then on every match could be known.
	_seen.fill(peek_ms > 0)


# ── Input ────────────────────────────────────────────────────────────────────


# Turns `card` face up. A card already up, matched or off the grid is ignored. Turning one while a failed pair is
# still up turns that pair back first, so the player never has to wait for it.
func turn(card: int) -> String:
	if is_finished() or card < 0 or card >= faces.size() or _matched[card]:
		return TURN_IGNORED
	if card == _first_card or card in _failed_pair:
		return TURN_IGNORED
	flip_back()
	if _first_card == NO_CARD:
		_first_card = card
		_first_card_was_seen = _seen[card]
		_seen[card] = true
		return TURN_FIRST
	var first: int = _first_card
	_first_card = NO_CARD
	if faces[first] == faces[card]:
		_seen[card] = true
		_matched[first] = true
		_matched[card] = true
		pairs_found += 1
		if pairs_found >= _pair_count:
			end_reason = END_FOUND
		return TURN_MATCH
	# Judged before this turn's second card counts as seen: what matters is what the player knew when they chose.
	var match_was_known: bool = _seen[partner_of(first)]
	var mismatch_was_known: bool = _first_card_was_seen and _seen[card]
	var could_have_known: bool = match_was_known or mismatch_was_known
	_seen[card] = true
	_failed_pair = [first, card]
	if not could_have_known:
		return TURN_UNLUCKY
	mistakes += 1
	if _max_mistakes > 0 and mistakes >= _max_mistakes:
		end_reason = END_MISTAKES
	return TURN_MISTAKE


# Turns a failed pair face down again. Harmless when there isn't one.
func flip_back() -> void:
	_failed_pair = []


# Ends the game once its time is up. `elapsed_ms` is the time played, which doesn't include the peek.
func advance_to(elapsed_ms: int) -> void:
	if not is_finished() and _time_limit_ms > 0 and elapsed_ms >= _time_limit_ms:
		end_reason = END_TIME


# ── Reading the game ─────────────────────────────────────────────────────────


func card_count() -> int:
	return faces.size()


func pair_count() -> int:
	return _pair_count


func is_face_up(card: int) -> bool:
	return _matched[card] or card == _first_card or card in _failed_pair


func is_matched(card: int) -> bool:
	return _matched[card]


# Whether a failed pair is still up, waiting to be turned back.
func has_failed_pair() -> bool:
	return not _failed_pair.is_empty()


# The other card of `card`'s pair.
func partner_of(card: int) -> int:
	for other: int in faces.size():
		if other != card and faces[other] == faces[card]:
			return other
	return NO_CARD


func time_limit_ms() -> int:
	return _time_limit_ms


func max_mistakes() -> int:
	return _max_mistakes


func is_finished() -> bool:
	return end_reason != END_NONE


# 0–100: an equal share for each pair found, less a tenth for each mistake, never below 40% of what was earned.
func score() -> int:
	return score_for(pairs_found, _pair_count, mistakes)
