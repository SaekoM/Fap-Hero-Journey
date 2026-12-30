class_name StoryText
extends RefCounted
# Fills the run's numbers into a storyboard line. An author writes a name in curly brackets and the
# player sees its number as it stands when the line is shown:
#   {laps}        the counter called "laps"
#   {coins}       the player's coins
#   {score}       the run's score so far
#   {item:Key}    how many of the item called "Key" the player holds
# Brackets around anything else stay exactly as typed, so a line that uses them for another reason
# reads as it always did. A build from before this shows every bracket as typed.

const COINS: String = "coins"
const SCORE: String = "score"
const ITEM_PREFIX: String = "item:"

# What stands between a pair of curly brackets on one line.
const _BRACKETED: String = "\\{([^{}\\n]+)\\}"


# `text` with every name it can read replaced by its number. `now` is what the run holds:
# {counters: {name: value}, counter_names: [every counter of the journey], coins, score,
# item_names: [every item of the journey], held_items: [the name of each copy held]}.
static func fill(text: String, now: Dictionary) -> String:
	if not ("{" in text):
		return text
	var filled: String = ""
	var read_up_to: int = 0
	for found: RegExMatch in _bracketed().search_all(text):
		var number: Variant = _number_for(found.get_string(1), now)
		filled += text.substr(read_up_to, found.get_start() - read_up_to)
		filled += found.get_string() if number == null else str(int(number))
		read_up_to = found.get_end()
	return filled + text.substr(read_up_to)


# The bracketed names in `text` that nothing answers to, brackets included, each once. The builder
# warns about them at save: most are a counter's name mistyped.
static func unread_names(text: String, counter_names: Array, item_names: Array) -> Array:
	var unread: Array = []
	if not ("{" in text):
		return unread
	var now: Dictionary = {"counter_names": counter_names, "item_names": item_names}
	for found: RegExMatch in _bracketed().search_all(text):
		if _number_for(found.get_string(1), now) == null and not unread.has(found.get_string()):
			unread.append(found.get_string())
	return unread


# The number a bracketed name stands for, or null when it names nothing the run holds. A counter is
# looked for first, so a journey with a counter of its own called "coins" or "score" prints that.
static func _number_for(written: String, now: Dictionary) -> Variant:
	var name: String = written.strip_edges()
	if name.to_lower().begins_with(ITEM_PREFIX):
		return _copies_held(name.substr(ITEM_PREFIX.length()).strip_edges(), now)
	var counter: String = _matching(name, now.get("counter_names", []))
	if counter != "":
		return int((now.get("counters", {}) as Dictionary).get(counter, 0))
	match name.to_lower():
		COINS:
			return int(now.get("coins", 0))
		SCORE:
			return int(now.get("score", 0))
	return null


static func _copies_held(item_name: String, now: Dictionary) -> Variant:
	if _matching(item_name, now.get("item_names", [])) == "":
		return null
	var copies: int = 0
	for held: Variant in now.get("held_items", []):
		if str(held).to_lower() == item_name.to_lower():
			copies += 1
	return copies


# The entry of `names` that `written` means: the same spelling, or else the same letters in another
# case. "" when there is none.
static func _matching(written: String, names: Array) -> String:
	if written == "":
		return ""
	if names.has(written):
		return written
	for candidate: Variant in names:
		if str(candidate).to_lower() == written.to_lower():
			return str(candidate)
	return ""


static func _bracketed() -> RegEx:
	return RegEx.create_from_string(_BRACKETED)
