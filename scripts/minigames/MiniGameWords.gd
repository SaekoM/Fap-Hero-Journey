class_name MiniGameWords
extends RefCounted

# The words a mini-game shows that its creator may change: callouts, the names of things, and the words on its
# buttons. A trap can become a CURSE and BANK can become FLEE, so a game reads like part of its journey.
# MINIGAMES_DESIGN.md → "A game's own words".
#
# A definition's `words` holds only the ones the creator changed, as {key: text}. Everything else is the app's own.
# A word is always shown in capitals, and never carries a placeholder: where a callout has a number or a name with
# it ("BANKED 120"), the game joins the two, so nobody types a %d.
#
# What isn't here can't be changed, because it tells the player how the app works and has to read the same in every
# journey: ATTEMPT 1 OF 3, SCORE, TIME'S UP, the controls, a Quick-Time Event's HOLD and MASH.

# How long a word may be, by where it is drawn.
const SLOT_BANNER: String = "banner"  # right across the screen
const SLOT_STAMP: String = "stamp"  # stamped over the game
const SLOT_BUTTON: String = "button"
const SLOT_NOUN: String = "noun"  # the name of a thing, often beside a number
const SLOT_LINE: String = "line"  # a line of its own under the game
const SLOT_LIMITS: Dictionary = {
	SLOT_BANNER: 16,
	SLOT_STAMP: 14,
	SLOT_BUTTON: 12,
	SLOT_NOUN: 12,
	SLOT_LINE: 28,
}

# Every word of every game, in the order its editor lists them: [key, the app's own word, slot, where it shows].
const WORDS: Dictionary = {
	SafeCrackerGame.KIND:
	[
		["try", "TRY", SLOT_BUTTON, "The button that tries the number on the dial."],
		["cold", "COLD", SLOT_NOUN, "The warmth meter, far from the number."],
		["warm", "WARM", SLOT_NOUN, "The warmth meter, getting closer."],
		["hot", "HOT", SLOT_NOUN, "The warmth meter, nearly on the number."],
		["opened", "CLICK — IT GIVES.", SLOT_LINE, "When a try opens a number."],
		["nothing", "NOTHING.", SLOT_LINE, "When a try is wrong."],
		["jammed", "THE DIAL JAMMED", SLOT_LINE, "When the wrong tries run out, before the score."],
	],
	DoubleOrNothingGame.KIND:
	[
		["cash_out", "CASH OUT", SLOT_BUTTON, "The button that keeps the prize held."],
		["spin", "SPIN", SLOT_BUTTON, "The button that risks it."],
		["win", "WIN", SLOT_NOUN, "A winning slice, in the odds under the wheel."],
		["bust", "BUST", SLOT_NOUN, "A losing slice, and what a lost risk is called."],
		["rung", "RUNG", SLOT_NOUN, "A step of the ladder, before its number."],
		["holding", "HOLDING", SLOT_NOUN, "Marks the rung the player holds."],
		["next", "NEXT", SLOT_NOUN, "Marks the rung a win would reach."],
		["spinning", "SPINNING…", SLOT_LINE, "While the wheel turns."],
		["climbed", "WIN — UP A RUNG", SLOT_LINE, "After a win."],
		["banked", "BANKED", SLOT_LINE, "After cashing out."],
		["top", "THE TOP RUNG", SLOT_LINE, "On reaching the top rung."],
		["jackpot", "JACKPOT", SLOT_BANNER, "The banner across the screen on the top rung."],
		["won_all", "YOU WON IT ALL", SLOT_LINE, "The result's headline on the top rung."],
	],
	StopTheBarGame.KIND:
	[
		["in_zone", "IN THE ZONE", SLOT_LINE, "A stop inside the zone."],
		["dead_on", "DEAD ON", SLOT_LINE, "A stop at 90% or better."],
		["missed", "MISSED", SLOT_LINE, "A stop outside the zone."],
		["flawless", "FLAWLESS", SLOT_BANNER, "The banner when every stop is dead on."],
	],
	HoldReleaseGame.KIND:
	[
		["in_zone", "IN THE ZONE", SLOT_LINE, "A release inside the zone."],
		["dead_on", "DEAD ON", SLOT_LINE, "A release at 90% or better."],
		["on_edge", "ON THE EDGE", SLOT_LINE, "A release at 98% or better."],
		["too_early", "TOO EARLY", SLOT_LINE, "A release below the zone."],
		["just_over", "JUST OVER", SLOT_LINE, "A release barely past the zone's top edge."],
		["overfilled", "OVERFILLED", SLOT_LINE, "A release well past the zone."],
		["burst", "BURST", SLOT_LINE, "The gauge filled completely."],
		["flawless", "FLAWLESS", SLOT_BANNER, "The banner when every hold is dead on."],
	],
	PushYourLuckGame.KIND:
	[
		["bank", "BANK", SLOT_BUTTON, "The button that keeps the pot."],
		["push", "PUSH", SLOT_BUTTON, "The button that draws a token."],
		["pot", "POT", SLOT_NOUN, "What the player has won so far, before its amount."],
		[
			"value",
			"VALUE",
			SLOT_NOUN,
			"The tokens that add to the pot. Write it as the name of the kind."
		],
		["traps", "TRAPS", SLOT_NOUN, "The tokens that lose the pot. Write it in the plural."],
		["shields", "SHIELDS", SLOT_NOUN, "The tokens that take a trap. Write it in the plural."],
		[
			"doublers",
			"DOUBLERS",
			SLOT_NOUN,
			"The tokens that double the pot. Write it in the plural."
		],
		[
			"risk",
			"BUST RISK",
			SLOT_NOUN,
			"The chance the next push loses the pot, before its percent."
		],
		[
			"next_value",
			"NEXT VALUE",
			SLOT_NOUN,
			"What the next value token would add, before its range."
		],
		["shield_up", "SHIELD UP", SLOT_NOUN, "Shown beside the risk while a shield is held."],
		["shield", "SHIELD", SLOT_NOUN, "Rises from the stack when a shield is drawn."],
		["shield_drawn", "SHIELD!", SLOT_LINE, "After drawing a shield."],
		["doubled", "DOUBLED!", SLOT_LINE, "After drawing a doubler."],
		["tier_up", "TIER UP", SLOT_LINE, "On reaching a new tier, before its name."],
		["close_call", "CLOSE CALL!", SLOT_LINE, "After surviving a push at 50% risk or more."],
		["big_draw", "BIG DRAW!", SLOT_LINE, "After a value near the top of its range."],
		["shield_held", "TRAP!  THE SHIELD HELD", SLOT_LINE, "When a shield takes a trap."],
		["no_value", "NO VALUE LEFT IN THE BAG", SLOT_LINE, "When every value token is drawn."],
		["only_traps", "NOTHING LEFT BUT TRAPS", SLOT_LINE, "When only traps are left."],
		[
			"banked",
			"BANKED",
			SLOT_STAMP,
			"The stamp on banking, and before the amount on the result."
		],
		["bust", "BUST", SLOT_STAMP, "The stamp on a bust, and on the result."],
		["lost", "LOST", SLOT_NOUN, "On a bust's result, before the amount lost."],
		["cleared", "BAG CLEARED", SLOT_BANNER, "The banner when nothing but traps is left."],
	],
	ShellGame.KIND:
	[
		[
			"watch",
			"WATCH THE MARKED CARD",
			SLOT_LINE,
			"While the marked card is shown and the cards swap."
		],
		["choose", "WHERE IS IT?", SLOT_LINE, "While the player picks."],
		["right", "RIGHT", SLOT_LINE, "A right pick."],
		["wrong", "WRONG", SLOT_LINE, "A wrong pick."],
		["flawless", "FLAWLESS", SLOT_BANNER, "The banner when every pick is right."],
	],
	EchoGame.KIND:
	[
		["listen", "LISTEN", SLOT_LINE, "While the rhythm plays."],
		["your_turn", "YOUR TURN", SLOT_LINE, "While the player taps it back."],
		["in_time", "IN TIME", SLOT_LINE, "A round at 90% or better."],
		["close", "CLOSE", SLOT_LINE, "A round that scored something."],
		["off", "OFF THE BEAT", SLOT_LINE, "A round that scored nothing."],
		["flawless", "FLAWLESS", SLOT_BANNER, "The banner when every round is in time."],
	],
	QuizGame.KIND:
	[
		["question", "QUESTION", SLOT_NOUN, "Under the answers, before which question it is."],
		["correct", "CORRECT", SLOT_LINE, "A right answer."],
		["wrong", "WRONG", SLOT_LINE, "A wrong answer."],
		["times_up", "TIME'S UP", SLOT_LINE, "When the time for a question runs out."],
		["noted", "NOTED", SLOT_LINE, "After an answer to a question with no right answer."],
		["flawless", "FLAWLESS", SLOT_BANNER, "The banner when every scored question is right."],
	],
	MemoryPairsGame.KIND:
	[
		["pairs", "PAIRS", SLOT_NOUN, "Above the cards, before how many are found."],
		["mistakes", "MISTAKES", SLOT_NOUN, "Above the cards, before how many were made."],
		["match", "A MATCH", SLOT_LINE, "When two cards match."],
		["mistake", "YOU HAD SEEN THOSE", SLOT_LINE, "A failed turn that costs score."],
		["no_match", "NO MATCH", SLOT_LINE, "A failed turn that was only bad luck."],
		["all_found", "ALL FOUND", SLOT_LINE, "When every pair is found, before the score."],
		[
			"too_many",
			"TOO MANY MISTAKES",
			SLOT_LINE,
			"When the mistakes run out, before the score."
		],
		[
			"flawless",
			"FLAWLESS",
			SLOT_BANNER,
			"The banner when every pair is found without a mistake."
		],
	],
	SlidePuzzleGame.KIND:
	[
		["moves", "MOVES", SLOT_NOUN, "Above the board, before how many the player has made."],
		["in_place", "IN PLACE", SLOT_NOUN, "Above the board, before how many tiles are home."],
		[
			"solved",
			"SOLVED",
			SLOT_BANNER,
			"The banner when the picture is whole, and on the result."
		],
	],
	RedLightGame.KIND:
	[
		["go", "GO", SLOT_NOUN, "Under the lamp while the light is green."],
		["ready", "READY", SLOT_NOUN, "Under the lamp during the warning before a red."],
		["stop", "STOP", SLOT_NOUN, "Under the lamp while the light is red."],
		[
			"catches",
			"CATCHES",
			SLOT_NOUN,
			"Above the track, before how many times the player was caught."
		],
		["caught", "CAUGHT", SLOT_LINE, "When the player is caught moving on red."],
		["finish", "FINISH", SLOT_BANNER, "The banner on reaching the finish, and on the result."],
		["times_up", "TIME'S UP", SLOT_LINE, "When the time runs out, and on the result."],
	],
	QuickTimeEventGame.KIND:
	[
		["perfect", "PERFECT", SLOT_NOUN, "A press right on time."],
		["good", "GOOD", SLOT_NOUN, "A press inside the window."],
		["miss", "MISS", SLOT_NOUN, "A press outside the window, or none."],
		["dodged", "DODGED", SLOT_STAMP, "The stamp when the event is passed."],
		["hit", "HIT", SLOT_STAMP, "The stamp when it is failed."],
	],
}

const _KEY: int = 0
const _DEFAULT: int = 1
const _SLOT: int = 2
const _WHERE: int = 3


# The keys of the words a game of `kind` has, in the order its editor lists them.
static func keys_for(kind: String) -> Array[String]:
	var keys: Array[String] = []
	for entry: Array in WORDS.get(kind, []):
		keys.append(str(entry[_KEY]))
	return keys


# The app's own word for `key`, or "" for a word the game doesn't have.
static func default_word(kind: String, key: String) -> String:
	var entry: Array = _entry(kind, key)
	return "" if entry.is_empty() else str(entry[_DEFAULT])


# The most characters `key` may have.
static func limit(kind: String, key: String) -> int:
	var entry: Array = _entry(kind, key)
	return 0 if entry.is_empty() else int(SLOT_LIMITS[entry[_SLOT]])


# Where `key` shows in the game, for its editor.
static func where_shown(kind: String, key: String) -> String:
	var entry: Array = _entry(kind, key)
	return "" if entry.is_empty() else str(entry[_WHERE])


# A stored `words` made safe to use: only this game's own keys, each trimmed to its limit, and nothing kept that is
# blank or the same as the app's own word.
static func normalize(raw: Variant, kind: String) -> Dictionary:
	var words: Dictionary = {}
	if not raw is Dictionary:
		return words
	for key: String in keys_for(kind):
		var typed: String = str((raw as Dictionary).get(key, "")).strip_edges().left(
			limit(kind, key)
		)
		typed = typed.strip_edges()
		if typed != "" and typed.to_upper() != default_word(kind, key).to_upper():
			words[key] = typed
	return words


# The word a game of `kind` shows for `key`: the creator's from `words` if they changed it, otherwise the app's own.
# Always in capitals.
static func pick(words: Dictionary, kind: String, key: String) -> String:
	var own: String = str(words.get(key, "")).strip_edges()
	return (own if own != "" else default_word(kind, key)).to_upper()


# The word `definition` shows for `key`.
static func word(definition: Dictionary, key: String) -> String:
	var words: Dictionary = definition.get("words", {})
	return pick(words, str(definition.get("kind", "")), key)


# Whether the creator has changed any of `definition`'s words.
static func has_own(definition: Dictionary) -> bool:
	return not (definition.get("words", {}) as Dictionary).is_empty()


static func _entry(kind: String, key: String) -> Array:
	for entry: Array in WORDS.get(kind, []):
		if str(entry[_KEY]) == key:
			return entry
	return []
