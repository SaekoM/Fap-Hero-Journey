class_name ShellGame
extends TurnScoreGame

# Shell Game (Memory family, node host, skill): one card is marked, every card turns face down, and they swap places.
# The player picks where the marked card ended up, once a round, for several rounds. Rules and scoring:
# MINIGAMES_DESIGN.md → "Shell Game".
#
# Pure state machine, and fair by construction: every swap comes from the seed before the round is shown, the marked
# card really is wherever the swaps carried it, and a swap is drawn the same way whether or not the marked card is in
# it. Places on the table are slots, numbered from 0 at the left.

const KIND: String = "shell_game"

# {knob: [min, max, default]}
const KNOB_RANGES: Dictionary = {
	"rounds": [1, 10, 3],
	"cards": [3, 6, 4],
	"swaps": [3, 20, 6],
	"swap_ms": [150, 1200, 500],
	"harder_pct": [0, 50, 0],
}

# Two pairs can swap at once only when there are cards enough for two pairs.
const DOUBLE_SWAP_FEWEST_CARDS: int = 4
const DOUBLE_SWAP_CHANCE: float = 0.5
# A swap that would only undo the one before it is drawn again, this many times at most.
const SWAP_DRAW_TRIES: int = 16

# The staging around the swaps, which the view plays and the editor's estimate counts: the marked card on show, the
# cards turning face down, and how long a player typically takes to pick.
const SHOW_MS: int = 1200
const TURN_DOWN_MS: int = 400
const TYPICAL_PICK_MS: int = 2000
const AFTER_PICK_MS: int = 900

var card_count: int = 0

var _marked_starts: Array[int] = []  # one per round: the slot the marked card is shown in
var _marked_ends: Array[int] = []  # one per round: the slot the swaps carry it to
var _swaps: Array[Array] = []  # one per round: its swaps in order, each the pairs of slots that trade places
var _swap_ms: Array[int] = []  # one per round


static func normalize_knobs(raw: Dictionary) -> Dictionary:
	var knobs: Dictionary = {}
	for knob: String in KNOB_RANGES:
		var bounds: Array = KNOB_RANGES[knob]
		knobs[knob] = clampi(int(raw.get(knob, bounds[2])), int(bounds[0]), int(bounds[1]))
	knobs["double_swaps"] = bool(raw.get("double_swaps", false))
	knobs["show_tiers"] = bool(raw.get("show_tiers", true))
	return knobs


# Where a card in `slot` is after `swap`, which is the pairs of slots trading places.
static func slot_after(slot: int, swap: Array) -> int:
	for pair: Vector2i in swap:
		if slot == pair.x:
			return pair.y
		if slot == pair.y:
			return pair.x
	return slot


# Every score a game with these knobs can end on, as {score: true}: each round is right or wrong.
static func reachable_scores(raw_knobs: Dictionary) -> Dictionary:
	var rounds: int = int(normalize_knobs(raw_knobs)["rounds"])
	var scores: Dictionary = {}
	for right: int in rounds + 1:
		scores[roundi(100.0 * right / rounds)] = true
	return scores


# The chance, 0–1, that a player who never watches and picks at random still scores `min_score` or better.
static func blind_guess_chance(raw_knobs: Dictionary, min_score: int) -> float:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	var rounds: int = int(knobs["rounds"])
	var right_chance: float = 1.0 / int(knobs["cards"])
	var chance: float = 0.0
	var ways: float = 1.0  # how many ways there are to get `right` rounds right out of `rounds`
	for right: int in rounds + 1:
		if roundi(100.0 * right / rounds) >= min_score:
			chance += ways * pow(right_chance, right) * pow(1.0 - right_chance, rounds - right)
		ways = ways * (rounds - right) / (right + 1)
	return chance


# About how long a game with these knobs takes to play, in seconds.
static func estimated_secs(raw_knobs: Dictionary) -> int:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	var rounds: int = int(knobs["rounds"])
	var total_ms: float = 0.0
	for index: int in rounds:
		var kept_share: float = difficulty_left(index, rounds, int(knobs["harder_pct"]))
		total_ms += SHOW_MS + TURN_DOWN_MS + TYPICAL_PICK_MS + AFTER_PICK_MS
		total_ms += int(knobs["swaps"]) * int(knobs["swap_ms"]) * kept_share
	return roundi(total_ms / 1000.0)


# `time_scale` is the player's assist: every swap takes that much longer.
func _init(raw_knobs: Dictionary, rng_seed: int, time_scale: float = 1.0) -> void:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	turn_count = int(knobs["rounds"])
	card_count = int(knobs["cards"])
	var may_double: bool = bool(knobs["double_swaps"]) and card_count >= DOUBLE_SWAP_FEWEST_CARDS
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed
	for index: int in turn_count:
		var kept_share: float = difficulty_left(index, turn_count, int(knobs["harder_pct"]))
		_swap_ms.append(maxi(1, roundi(int(knobs["swap_ms"]) * time_scale * kept_share)))
		var marked: int = rng.randi_range(0, card_count - 1)
		_marked_starts.append(marked)
		var round_swaps: Array = []
		var previous: Array[Vector2i] = []
		for _swap in int(knobs["swaps"]):
			var swap: Array[Vector2i] = _draw_swap(rng, may_double, previous)
			round_swaps.append(swap)
			marked = slot_after(marked, swap)
			previous = swap
		_swaps.append(round_swaps)
		_marked_ends.append(marked)


# One swap: a pair of slots, or two pairs at once. Never the same as the swap before it, which would just put the
# cards back.
func _draw_swap(
	rng: RandomNumberGenerator, may_double: bool, previous: Array[Vector2i]
) -> Array[Vector2i]:
	var swap: Array[Vector2i] = _draw_pairs(rng, may_double)
	for _try in SWAP_DRAW_TRIES:
		if swap != previous:
			break
		swap = _draw_pairs(rng, may_double)
	return swap


func _draw_pairs(rng: RandomNumberGenerator, may_double: bool) -> Array[Vector2i]:
	var first: Vector2i = _draw_pair(rng)
	var pairs: Array[Vector2i] = [first]
	if may_double and rng.randf() < DOUBLE_SWAP_CHANCE:
		var others: Array[Vector2i] = _pairs_that_can_swap_beside(first)
		if not others.is_empty():
			pairs.append(others[rng.randi_range(0, others.size() - 1)])
			pairs.sort()
	return pairs


# Two different slots, the lower first.
func _draw_pair(rng: RandomNumberGenerator) -> Vector2i:
	var one: int = rng.randi_range(0, card_count - 1)
	var other: int = rng.randi_range(0, card_count - 2)
	if other >= one:
		other += 1
	return Vector2i(mini(one, other), maxi(one, other))


# Every pair that can swap at the same moment as `first`: it shares no slot with it, and neither pair sits inside
# the other. Cards moving the same way travel on the same arc, and only a pair inside another could meet on it.
func _pairs_that_can_swap_beside(first: Vector2i) -> Array[Vector2i]:
	var pairs: Array[Vector2i] = []
	for low: int in card_count:
		for high: int in range(low + 1, card_count):
			var shares_a_slot: bool = (
				low == first.x or low == first.y or high == first.x or high == first.y
			)
			var one_inside_the_other: bool = (
				(low > first.x and high < first.y) or (low < first.x and high > first.y)
			)
			if not shares_a_slot and not one_inside_the_other:
				pairs.append(Vector2i(low, high))
	return pairs


# ── Input ────────────────────────────────────────────────────────────────────


# The player's one pick for this round. Returns 1.0 if the marked card is in `slot` and 0.0 if not, and moves on to
# the next round. -1.0 once every round is played.
func pick(slot: int) -> float:
	if is_finished():
		return -1.0
	var accuracy: float = 1.0 if slot == current_marked_end() else 0.0
	accuracies.append(accuracy)
	return accuracy


# ── Reading the game ─────────────────────────────────────────────────────────


# The slot the marked card is shown in as this round begins.
func current_marked_start() -> int:
	return _marked_starts[current_turn()]


# The slot the marked card is in once this round's swaps are done.
func current_marked_end() -> int:
	return _marked_ends[current_turn()]


# This round's swaps in order, each an Array[Vector2i] of the pairs of slots that trade places.
func current_swaps() -> Array:
	return _swaps[current_turn()]


# How long one swap takes this round.
func current_swap_ms() -> int:
	return _swap_ms[current_turn()]
