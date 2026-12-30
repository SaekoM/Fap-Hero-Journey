class_name LoopRules
extends RefCounted
# The exit rules of a Loop End, in one place: the kinds there are, what a new rule starts as, how each
# reads to an author, when each is met, and whether a loop's body can ever meet it.
#
# A rule is a Dictionary with a `kind` and that kind's own keys:
#   repeats        {count}                       after N loops
#   repeats_range  {min, max}                    after a number of loops drawn between the two
#   counter        {counter, threshold, cmp}     a counter reaches (gte) or drops to (lte) a value
#   flag           {flag, when}                  a flag is set, or (when: not_set) is not
#   item           {item, when}                  an item is held, or (when: gone) is no longer
#   score          {threshold, cmp}              the rounds of one pass scored at least / at most a value
#   coins          {threshold, cmp}              the coin balance is at least / at most a value
#
# GameState.LoopRuleMet is what a real run plays by. rule_met here is its mirror for the route audit; the
# two must be changed together.

const REPEATS: String = "repeats"
const REPEATS_RANGE: String = "repeats_range"
const COUNTER: String = "counter"
const FLAG: String = "flag"
const ITEM: String = "item"
const SCORE: String = "score"
const COINS: String = "coins"

# In the order the editor's picker lists them.
const KINDS: Array[String] = [REPEATS, REPEATS_RANGE, COUNTER, FLAG, ITEM, SCORE, COINS]
const KIND_LABELS: Dictionary = {
	REPEATS: "After N loops",
	REPEATS_RANGE: "After a random number of loops",
	COUNTER: "Counter",
	FLAG: "Flag",
	ITEM: "Item",
	SCORE: "Score of one pass",
	COINS: "Coins",
}

const AT_LEAST: String = "gte"
const AT_MOST: String = "lte"
const WHEN_SET: String = "set"
const WHEN_NOT_SET: String = "not_set"
const WHEN_HELD: String = "held"
const WHEN_GONE: String = "gone"

# The most passes a loop takes when its Loop End names no limit (GameState.DefaultLoopCap mirrors it).
const DEFAULT_CAP: int = 50
const HIGHEST_CAP: int = 9999


# A fresh rule of `kind`, filled in far enough to save.
static func new_rule(kind: String) -> Dictionary:
	match kind:
		REPEATS_RANGE:
			return {"kind": REPEATS_RANGE, "min": 2, "max": 5}
		COUNTER:
			return {"kind": COUNTER, "counter": "", "threshold": 1}
		FLAG:
			return {"kind": FLAG, "flag": ""}
		ITEM:
			return {"kind": ITEM, "item": ""}
		SCORE:
			return {"kind": SCORE, "threshold": 1000}
		COINS:
			return {"kind": COINS, "threshold": 100}
	return {"kind": REPEATS, "count": 3}


static func kind_of(rule: Dictionary) -> String:
	return str(rule.get("kind", REPEATS))


static func is_at_most(rule: Dictionary) -> bool:
	return str(rule.get("cmp", AT_LEAST)) == AT_MOST


static func waits_for_flag_off(rule: Dictionary) -> bool:
	return str(rule.get("when", WHEN_SET)) == WHEN_NOT_SET


static func waits_for_item_gone(rule: Dictionary) -> bool:
	return str(rule.get("when", WHEN_HELD)) == WHEN_GONE


# The fewest and most loops a "random number of loops" rule can draw, put in order and kept at 1 or more.
static func range_of(rule: Dictionary) -> Vector2i:
	var fewest: int = maxi(1, int(rule.get("min", 1)))
	return Vector2i(fewest, maxi(fewest, int(rule.get("max", fewest))))


# The most passes a loop may take: its Loop End's own limit, or the default when it names none. Never below
# a number of loops one of its own rules asks for, so the limit cannot cut short a count the author wrote.
static func cap_of(loop_end: Dictionary) -> int:
	var cap: int = clampi(int(loop_end.get("loop_cap", DEFAULT_CAP)), 1, HIGHEST_CAP)
	for rule: Variant in loop_end.get("loop_conditions", []):
		if not (rule is Dictionary):
			continue
		match kind_of(rule as Dictionary):
			REPEATS:
				cap = maxi(cap, int((rule as Dictionary).get("count", 1)))
			REPEATS_RANGE:
				cap = maxi(cap, range_of(rule as Dictionary).y)
	return cap


# Whether a build from before 1.0.0 would play a loop of this graph wrongly. Such a build knows a count of
# loops, a counter, a flag that is set and an item that is held; it reads any other rule as never met, and
# it has no limit. A loop that leans on a newer rule, or names a limit of its own, could hold its player
# there for good, so the journey has to say it needs 1.0.0 (JourneyData.content_min_version).
static func graph_needs_1_0_0(graph: Dictionary) -> bool:
	for node: Variant in (graph.get("nodes", {}) as Dictionary).values():
		if not (node is Dictionary) or str((node as Dictionary).get("type", "")) != "loop_end":
			continue
		var loop_end: Dictionary = (node as Dictionary).get("data", {})
		if loop_end.has("loop_cap"):
			return true
		for rule: Variant in loop_end.get("loop_conditions", []):
			if rule is Dictionary and _is_from_1_0_0(rule as Dictionary):
				return true
	return false


static func _is_from_1_0_0(rule: Dictionary) -> bool:
	match kind_of(rule):
		REPEATS_RANGE, SCORE, COINS:
			return true
		FLAG:
			return waits_for_flag_off(rule)
		ITEM:
			return waits_for_item_gone(rule)
	return false


# ── How a rule reads ─────────────────────────────────────────────────────────


# The rule as the end of "Replays from Loop Start until …". `item_name` is the shown name of the rule's item.
static func phrase(rule: Dictionary, item_name: String = "an item") -> String:
	match kind_of(rule):
		REPEATS:
			var count: int = int(rule.get("count", 1))
			return "the player has looped %d %s" % [count, "time" if count == 1 else "times"]
		REPEATS_RANGE:
			var loops: Vector2i = range_of(rule)
			return (
				"the player has looped %d to %d times (drawn anew each time the loop is entered)"
				% [loops.x, loops.y]
			)
		COUNTER:
			var counter: String = str(rule.get("counter", "")).strip_edges()
			var verb: String = "drops to" if is_at_most(rule) else "reaches"
			return (
				"%s %s %d"
				% [counter if counter != "" else "a counter", verb, int(rule.get("threshold", 0))]
			)
		FLAG:
			var flag: String = str(rule.get("flag", "")).strip_edges()
			var state: String = "is not set" if waits_for_flag_off(rule) else "is set"
			return "%s %s" % [flag if flag != "" else "a flag", state]
		ITEM:
			if waits_for_item_gone(rule):
				return "the player no longer has %s" % item_name
			return "the player has %s" % item_name
		SCORE:
			if is_at_most(rule):
				return "a pass scores %d or less" % int(rule.get("threshold", 0))
			return "a pass scores %d or more" % int(rule.get("threshold", 0))
		COINS:
			if is_at_most(rule):
				return "the player has %d coins or fewer" % int(rule.get("threshold", 0))
			return "the player has %d coins or more" % int(rule.get("threshold", 0))
	return "its rule is met"


# The rule in a few capitals, for the Loop End's card on the canvas.
static func short_label(rule: Dictionary) -> String:
	var symbol: String = "≤" if is_at_most(rule) else "≥"
	match kind_of(rule):
		REPEATS:
			return "×%d" % int(rule.get("count", 1))
		REPEATS_RANGE:
			var loops: Vector2i = range_of(rule)
			return "×%d–%d" % [loops.x, loops.y]
		COUNTER:
			var counter: String = str(rule.get("counter", "")).strip_edges()
			return (
				"UNTIL %s %s %d"
				% [counter if counter != "" else "COUNTER", symbol, int(rule.get("threshold", 0))]
			)
		FLAG:
			var flag: String = str(rule.get("flag", "")).strip_edges()
			var state: String = "NOT SET" if waits_for_flag_off(rule) else "SET"
			return "UNTIL %s %s" % [flag if flag != "" else "FLAG", state]
		ITEM:
			return "UNTIL ITEM GONE" if waits_for_item_gone(rule) else "UNTIL HAS ITEM"
		SCORE:
			return "UNTIL PASS SCORE %s %d" % [symbol, int(rule.get("threshold", 0))]
		COINS:
			return "UNTIL COINS %s %d" % [symbol, int(rule.get("threshold", 0))]
	return "EXIT"


# The rule as the save check names it in a warning.
static func plain_label(rule: Dictionary) -> String:
	var symbol: String = "≤" if is_at_most(rule) else "≥"
	match kind_of(rule):
		REPEATS:
			return "after %d loops" % int(rule.get("count", 1))
		REPEATS_RANGE:
			var loops: Vector2i = range_of(rule)
			return "after %d to %d loops" % [loops.x, loops.y]
		COUNTER:
			return (
				"counter '%s' %s %d"
				% [str(rule.get("counter", "?")), symbol, int(rule.get("threshold", 0))]
			)
		FLAG:
			var state: String = "not set" if waits_for_flag_off(rule) else "set"
			return "flag '%s' %s" % [str(rule.get("flag", "?")), state]
		ITEM:
			var wanted: String = "no longer has item" if waits_for_item_gone(rule) else "has item"
			return "%s '%s'" % [wanted, str(rule.get("item", "?"))]
		SCORE:
			return "pass score %s %d" % [symbol, int(rule.get("threshold", 0))]
		COINS:
			return "coins %s %d" % [symbol, int(rule.get("threshold", 0))]
	return "condition"


# ── When a rule is met (the route audit's mirror of GameState) ────────────────


# The count each "random number of loops" rule of this Loop End draws for one stay in the loop:
# {rule index: count}.
static func draw_counts(loop_end: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var drawn: Dictionary = {}
	var rules: Array = loop_end.get("loop_conditions", [])
	for rule_index: int in rules.size():
		if rules[rule_index] is Dictionary and kind_of(rules[rule_index]) == REPEATS_RANGE:
			var loops: Vector2i = range_of(rules[rule_index])
			drawn[rule_index] = rng.randi_range(loops.x, loops.y)
	return drawn


# Whether a run leaves the loop on this pass: its rules are met under its combine mode, or it is at its
# limit. `now` is the run as it stands at the Loop End:
#   passes        passes of the body played, this one included
#   flags         {flag: true} for every flag that is set
#   owned         {item id: count}
#   counters      {counter: value}
#   coins         the coin balance
#   pass_score    the points of the rounds played in this pass
#   drawn_counts  draw_counts() for this stay in the loop
static func exit_ready(loop_end: Dictionary, now: Dictionary) -> bool:
	var rules: Array = loop_end.get("loop_conditions", [])
	if rules.is_empty() or _rules_met(loop_end, rules, now):
		return true
	return int(now.get("passes", 0)) >= cap_of(loop_end)


static func _rules_met(loop_end: Dictionary, rules: Array, now: Dictionary) -> bool:
	var needs_all: bool = str(loop_end.get("loop_combine", "")) == "all"
	for rule_index: int in rules.size():
		var met: bool = (
			rules[rule_index] is Dictionary and rule_met(rules[rule_index], rule_index, now)
		)
		if needs_all and not met:
			return false
		if met and not needs_all:
			return true
	return needs_all


static func rule_met(rule: Dictionary, rule_index: int, now: Dictionary) -> bool:
	var passes: int = int(now.get("passes", 0))
	match str(rule.get("kind", "")):
		REPEATS:
			return passes >= int(rule.get("count", 1))
		REPEATS_RANGE:
			var drawn: Dictionary = now.get("drawn_counts", {})
			return passes >= int(drawn.get(rule_index, range_of(rule).y))
		COUNTER:
			var counters: Dictionary = now.get("counters", {})
			return _reaches_threshold(int(counters.get(str(rule.get("counter", "")), 0)), rule)
		FLAG:
			var flags: Dictionary = now.get("flags", {})
			var is_set: bool = bool(flags.get(str(rule.get("flag", "")), false))
			return not is_set if waits_for_flag_off(rule) else is_set
		ITEM:
			var owned: Dictionary = now.get("owned", {})
			var is_held: bool = int(owned.get(str(rule.get("item", "")), 0)) > 0
			return not is_held if waits_for_item_gone(rule) else is_held
		SCORE:
			return _reaches_threshold(int(now.get("pass_score", 0)), rule)
		COINS:
			return _reaches_threshold(int(now.get("coins", 0)), rule)
	return false


static func _reaches_threshold(value: int, rule: Dictionary) -> bool:
	var threshold: int = int(rule.get("threshold", 0))
	return value <= threshold if is_at_most(rule) else value >= threshold


# ── Whether a body can ever meet a rule (the save check) ──────────────────────


# Whether the body of a loop can ever meet `rule`. Errs towards yes: this decides a warning, and a warning
# about a loop that does exit teaches an author to stop reading them. `body` is what the body can do:
#   counters        {counter: net change of one pass through every node}
#   may_raise       {counter: true} where something optional (a choice, an item's use) raises it
#   may_lower       {counter: true} where something optional lowers it
#   flags           {flag: true} for every flag the body can set
#   cleared_flags   {flag: true} for every flag the body can clear
#   items           {item id: true} for every item the body can hand over
#   taken_items     {item id: true} for every item the body can take away
#   usable_items    {item id: true} for every item the player can use up themself
#   has_round      the body holds a round
#   cannot_tell     the body holds something whose effects are not read here (a mini-game)
static func can_be_met(rule: Dictionary, body: Dictionary) -> bool:
	var cannot_tell: bool = bool(body.get("cannot_tell", false))
	match kind_of(rule):
		COUNTER:
			var counter: String = str(rule.get("counter", ""))
			var net_change: int = int((body.get("counters", {}) as Dictionary).get(counter, 0))
			if cannot_tell:
				return true
			# Counters have no floor of their own, so a steady fall reaches any value, as a steady climb does.
			if is_at_most(rule):
				return net_change < 0 or (body.get("may_lower", {}) as Dictionary).has(counter)
			return (
				int(rule.get("threshold", 0)) <= 0
				or net_change > 0
				or (body.get("may_raise", {}) as Dictionary).has(counter)
			)
		FLAG:
			var changed_by_the_body: String = (
				"cleared_flags" if waits_for_flag_off(rule) else "flags"
			)
			return (
				cannot_tell
				or (body.get(changed_by_the_body, {}) as Dictionary).has(str(rule.get("flag", "")))
			)
		ITEM:
			var item: String = str(rule.get("item", ""))
			# Any way of losing the item counts, the player using it up included. Only a key, which the
			# player cannot use, has to be taken by the body.
			if waits_for_item_gone(rule):
				return (
					cannot_tell
					or (body.get("usable_items", {}) as Dictionary).has(item)
					or (body.get("taken_items", {}) as Dictionary).has(item)
				)
			return cannot_tell or (body.get("items", {}) as Dictionary).has(item)
		SCORE:
			if is_at_most(rule) or int(rule.get("threshold", 0)) <= 0:
				return true
			return bool(body.get("has_round", false))
	# A number of loops always comes; coins move with play, shops and items in ways not read here.
	return true
