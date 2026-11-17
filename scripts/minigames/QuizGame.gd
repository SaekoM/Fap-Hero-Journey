class_name QuizGame
extends TurnScoreGame

# Quiz (node host, skill): the creator's questions, each with two to four answers on buttons. A SCORED question has
# one right answer. An ASK has none: what the player picks sets a flag or changes a counter, so a later fork can
# turn on what they said. Rules and scoring: MINIGAMES_DESIGN.md → "Quiz".
#
# Pure state machine. Which questions are asked, in what order, and how each one's answers are laid out all come
# from the seed before the first is shown.
#
# Only scored questions are turns (TurnScoreGame): the lamps count them and the score is the share of them the
# player got right. An ask moves the quiz on without being one.

const KIND: String = "quiz"

const QUESTION_SCORED: String = "scored"
const QUESTION_ASK: String = "ask"
const QUESTION_KINDS: Array[String] = [QUESTION_SCORED, QUESTION_ASK]

const ORDER_AUTHORED: String = "authored"
const ORDER_SHUFFLED: String = "shuffled"
const ORDERS: Array[String] = [ORDER_AUTHORED, ORDER_SHUFFLED]

const MOST_QUESTIONS: int = 10
const FEWEST_ANSWERS: int = 2
const MOST_ANSWERS: int = 4
const QUESTION_CHARS: int = 200
const ANSWER_CHARS: int = 60

# {knob: [min, max, default]}
const KNOB_RANGES: Dictionary = {
	"draw": [0, MOST_QUESTIONS, 0],
	"time_limit_s": [0, 60, 0],
}
# A time limit is none at all, or long enough to read a question in.
const SHORTEST_TIME_LIMIT_S: int = 5

# What the editor's estimate counts for a question with no time limit, and the hold after any answer.
const TYPICAL_ANSWER_MS: int = 6000
const AFTER_ANSWER_MS: int = 900

# What answering the question in play came to.
const RIGHT: float = 1.0
const WRONG: float = 0.0

var _asked: Array[Dictionary] = []  # the questions this game asks, in order, their answers as they are laid out
var _position: int = 0  # the question in play
var _time_limit_ms: int = 0
var _kept_changes: Array[Dictionary] = []  # what the player's answers to asks change, in the order given

# ── The creator's settings ───────────────────────────────────────────────────


static func normalize_knobs(raw: Dictionary) -> Dictionary:
	var knobs: Dictionary = {}
	for knob: String in KNOB_RANGES:
		var bounds: Array = KNOB_RANGES[knob]
		knobs[knob] = clampi(int(raw.get(knob, bounds[2])), int(bounds[0]), int(bounds[1]))
	if knobs["time_limit_s"] > 0:
		knobs["time_limit_s"] = maxi(SHORTEST_TIME_LIMIT_S, int(knobs["time_limit_s"]))
	var order: String = str(raw.get("order", ORDER_AUTHORED))
	knobs["order"] = order if order in ORDERS else ORDER_AUTHORED
	knobs["show_right_answer"] = bool(raw.get("show_right_answer", true))
	knobs["show_tiers"] = bool(raw.get("show_tiers", true))
	knobs["questions"] = normalize_questions(raw.get("questions", []))
	return knobs


# The creator's questions made safe to store. One still being written (no words yet, one answer) is kept, so the
# editor gives back what was typed; whether it can be asked is playable()'s to say.
static func normalize_questions(raw: Variant) -> Array:
	var questions: Array = []
	if not raw is Array:
		return questions
	for entry: Variant in raw:
		if entry is Dictionary and questions.size() < MOST_QUESTIONS:
			questions.append(normalize_question(entry as Dictionary))
	return questions


static func normalize_question(raw: Dictionary) -> Dictionary:
	var kind: String = str(raw.get("kind", QUESTION_SCORED))
	var question: Dictionary = {
		"kind": kind if kind in QUESTION_KINDS else QUESTION_SCORED,
		"text": str(raw.get("text", "")).strip_edges().left(QUESTION_CHARS),
		"picture": str(raw.get("picture", "")).strip_edges(),
		"shuffle_answers": bool(raw.get("shuffle_answers", true)),
		"answers": [],
	}
	var raw_answers: Array = raw.get("answers", []) if raw.get("answers") is Array else []
	for entry: Variant in raw_answers:
		if entry is Dictionary and (question["answers"] as Array).size() < MOST_ANSWERS:
			(question["answers"] as Array).append(normalize_answer(entry as Dictionary))
	return question


static func normalize_answer(raw: Dictionary) -> Dictionary:
	return {
		"text": str(raw.get("text", "")).strip_edges().left(ANSWER_CHARS),
		"right": bool(raw.get("right", false)),
		"changes": normalize_changes(raw.get("changes", {})),
	}


# What picking an ask's answer changes: flags set or cleared, and counters changed (the owner's choice). Coins,
# items and effects belong to the game's tiers.
static func normalize_changes(raw: Variant) -> Dictionary:
	var source: Dictionary = raw if raw is Dictionary else {}
	var changes: Dictionary = {}
	for key: String in ["set_flags", "clear_flags"]:
		var names: Array = JourneyData.clean_flag_list(source.get(key, []))
		if not names.is_empty():
			changes[key] = names
	var counters: Dictionary = JourneyData.clean_counter_deltas(source.get("set_counters", {}))
	if not counters.is_empty():
		changes["set_counters"] = counters
	return changes


# A new, empty question of `kind` for the editor to start from, with two answers.
static func new_question(kind: String = QUESTION_SCORED) -> Dictionary:
	return normalize_question(
		{"kind": kind, "answers": [{"text": "", "right": true}, {"text": "", "right": false}]}
	)


# ── What can be asked ────────────────────────────────────────────────────────


# What stops `question` from being asked, as a sentence for its creator, or "" when it can be.
static func problem_with(question: Dictionary) -> String:
	if str(question.get("text", "")) == "":
		return "It has no question."
	var written: int = 0
	var right: int = 0
	for answer: Dictionary in question.get("answers", []):
		if str(answer.get("text", "")) != "":
			written += 1
			if bool(answer.get("right", false)):
				right += 1
	if written < FEWEST_ANSWERS:
		return "It needs at least %d answers." % FEWEST_ANSWERS
	if str(question.get("kind", "")) == QUESTION_SCORED and right != 1:
		return "It needs exactly one right answer."
	return ""


# The questions in `raw_knobs` that can be asked, each without the answers left blank.
static func playable(raw_knobs: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for question: Dictionary in normalize_knobs(raw_knobs)["questions"]:
		if problem_with(question) != "":
			continue
		var asked: Dictionary = question.duplicate(true)
		asked["answers"] = (question["answers"] as Array).filter(
			func(answer: Dictionary) -> bool: return str(answer["text"]) != ""
		)
		out.append(asked)
	return out


# How many questions a game with these knobs asks.
static func question_count(raw_knobs: Dictionary) -> int:
	var playable_count: int = playable(raw_knobs).size()
	var draw: int = int(normalize_knobs(raw_knobs)["draw"])
	return mini(draw, playable_count) if draw > 0 else playable_count


# Every score a game with these knobs can end on, as {score: true}. With some questions drawn at random, how many
# of them are scored can differ from one play to the next.
static func reachable_scores(raw_knobs: Dictionary) -> Dictionary:
	var questions: Array[Dictionary] = playable(raw_knobs)
	var scored_in_all: int = 0
	for question: Dictionary in questions:
		if str(question["kind"]) == QUESTION_SCORED:
			scored_in_all += 1
	var asks_in_all: int = questions.size() - scored_in_all
	var asked: int = question_count(raw_knobs)
	var scores: Dictionary = {}
	for scored: int in range(maxi(0, asked - asks_in_all), mini(asked, scored_in_all) + 1):
		if scored == 0:
			scores[100] = true
			continue
		for right: int in scored + 1:
			scores[roundi(100.0 * right / scored)] = true
	if scores.is_empty():
		scores[100] = true
	return scores


# About how long a game with these knobs takes to play, in seconds.
static func estimated_secs(raw_knobs: Dictionary) -> int:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	var each_ms: int = TYPICAL_ANSWER_MS
	if int(knobs["time_limit_s"]) > 0:
		each_ms = mini(TYPICAL_ANSWER_MS, int(knobs["time_limit_s"]) * 1000)
	return roundi(question_count(raw_knobs) * (each_ms + AFTER_ANSWER_MS) / 1000.0)


# ── A question's picture ─────────────────────────────────────────────────────


# Every picture the questions in `knobs` show.
static func picture_paths(knobs: Dictionary) -> Array[String]:
	var paths: Array[String] = []
	for question: Variant in knobs.get("questions", []):
		if question is Dictionary and str((question as Dictionary).get("picture", "")) != "":
			paths.append(str((question as Dictionary)["picture"]))
	return paths


# A copy of `knobs` with each question's picture replaced by what `new_path` (path -> String) returns for it.
static func with_picture_paths(knobs: Dictionary, new_path: Callable) -> Dictionary:
	var copy: Dictionary = knobs.duplicate(true)
	for question: Variant in copy.get("questions", []):
		if question is Dictionary and str((question as Dictionary).get("picture", "")) != "":
			(question as Dictionary)["picture"] = str(
				new_path.call(str((question as Dictionary)["picture"]))
			)
	return copy


# ── Play ─────────────────────────────────────────────────────────────────────


# `time_scale` is the player's assist: a time limit is that much longer.
func _init(raw_knobs: Dictionary, rng_seed: int, time_scale: float = 1.0) -> void:
	var knobs: Dictionary = normalize_knobs(raw_knobs)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed
	_time_limit_ms = roundi(int(knobs["time_limit_s"]) * 1000.0 * time_scale)
	var questions: Array[Dictionary] = playable(knobs)
	var picked: Array[int] = _pick_questions(questions.size(), knobs, rng)
	for index: int in picked:
		var question: Dictionary = questions[index]
		if bool(question["shuffle_answers"]):
			question["answers"] = _shuffled(question["answers"], rng)
		_asked.append(question)
		if str(question["kind"]) == QUESTION_SCORED:
			turn_count += 1


# Which of `count` questions are asked, in the order they are asked.
func _pick_questions(count: int, knobs: Dictionary, rng: RandomNumberGenerator) -> Array[int]:
	var all: Array = range(count)
	var shuffled: Array = _shuffled(all, rng)
	var asked: int = count
	if int(knobs["draw"]) > 0:
		asked = mini(int(knobs["draw"]), count)
	var picked: Array[int] = []
	for index: int in shuffled.slice(0, asked):
		picked.append(index)
	# Drawn at random but asked in the creator's order, unless they wanted the order shuffled too.
	if str(knobs["order"]) == ORDER_AUTHORED:
		picked.sort()
	return picked


# `items` in an order drawn from `rng`.
func _shuffled(items: Array, rng: RandomNumberGenerator) -> Array:
	var out: Array = items.duplicate()
	for index: int in range(out.size() - 1, 0, -1):
		var other: int = rng.randi_range(0, index)
		var held: Variant = out[index]
		out[index] = out[other]
		out[other] = held
	return out


func is_finished() -> bool:
	return _position >= _asked.size()


# Whether the game is over with every scored question right. A quiz with none to score has nothing to be flawless at.
func is_flawless() -> bool:
	return turn_count > 0 and super()


# 0–100: the share of scored questions the player got right, with those not yet answered counting as wrong. A
# quiz that scores nothing is always 100.
func score() -> int:
	if turn_count == 0:
		return 100
	return super()


# How many questions this game asks, and which one is in play, counting from 0.
func asked_count() -> int:
	return _asked.size()


func position() -> int:
	return _position


# The question in play: {kind, text, picture, answers}. {} once the quiz is over.
func current_question() -> Dictionary:
	return _asked[_position] if not is_finished() else {}


func current_is_ask() -> bool:
	return str(current_question().get("kind", "")) == QUESTION_ASK


# Which answer of the question in play is right, as it is laid out. -1 for an ask, or once the quiz is over.
func current_right_answer() -> int:
	if current_is_ask():
		return -1
	var answers: Array = current_question().get("answers", [])
	for index: int in answers.size():
		if bool(answers[index]["right"]):
			return index
	return -1


# How long the player has for the question in play, or 0 for as long as they like. An ask never has a limit.
func current_time_limit_ms() -> int:
	return 0 if current_is_ask() else _time_limit_ms


# The player's answer to the question in play, and on to the next. Returns RIGHT or WRONG for a scored question,
# RIGHT for an ask (there is no wrong thing to say), and -1.0 for an answer there isn't or a quiz that is over.
func answer(index: int) -> float:
	var answers: Array = current_question().get("answers", [])
	if is_finished() or index < 0 or index >= answers.size():
		return -1.0
	if current_is_ask():
		var changes: Dictionary = answers[index]["changes"]
		if not changes.is_empty():
			_kept_changes.append(changes.duplicate(true))
		_position += 1
		return RIGHT
	var result: float = RIGHT if index == current_right_answer() else WRONG
	accuracies.append(result)
	_position += 1
	return result


# The time for the question in play ran out: it is wrong. Returns WRONG, or -1.0 where there was nothing to time.
func time_out() -> float:
	if is_finished() or current_is_ask():
		return -1.0
	accuracies.append(WRONG)
	_position += 1
	return WRONG


# What the player's answers to asks change in the journey, in the order they gave them: each a dictionary of
# set_flags, clear_flags and set_counters.
func kept_changes() -> Array[Dictionary]:
	return _kept_changes
