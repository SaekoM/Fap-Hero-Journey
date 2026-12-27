class_name RunParts
extends RefCounted

## The parts of a series a run has been through, for its end screen: a run continued from an earlier
## journey lists that journey's rounds too, and the one before it, back to where the player began.
##
## A part's record is made when its run is finished and is kept with the finished run a sequel continues
## from (JourneySaveService's carryover, under "parts_played"), so it is there whether the sequel follows
## at once (GO STRAIGHT ON) or is continued another day. Pure: no files, no autoloads.
##
## Record: {part: int, title, folder, folder_name, play_log: Array, rounds: Array (one score breakdown
## per round that was not skipped), round_names: Array, route_trail: Array}.

# Where a finished run's records are kept in its carryover.
const CARRYOVER_KEY: String = "parts_played"
# A run's earlier parts on their way into GameLoop (from SequelStart, or from a save by JourneySelect).
const GAME_LOOP_META: String = "_earlier_parts"
# The same on their way from GameLoop to the end screen, which reads them once.
const END_SCREEN_META: String = "_run_earlier_parts"


static func record(
	part: int,
	journey: Dictionary,
	play_log: Array,
	rounds: Array,
	round_names: Array,
	route_trail: Array
) -> Dictionary:
	return {
		"part": part,
		"title": str(journey.get("title", "")),
		"folder": str(journey.get("folder", "")),
		"folder_name": str(journey.get("folder_name", "")),
		"play_log": play_log.duplicate(true),
		"rounds": rounds.duplicate(true),
		"round_names": round_names.duplicate(),
		"route_trail": route_trail.duplicate(),
	}


# Records as they come back from a file, made safe to read: anything that is not a record is dropped, lists
# that are missing are empty, and whole numbers are whole again (a file hands every number back as a
# fraction, and "326.0 PTS" is not a score).
static func as_parts(saved: Variant) -> Array:
	var parts: Array = []
	if not (saved is Array):
		return parts
	for entry: Variant in saved:
		if not (entry is Dictionary):
			continue
		var part: Dictionary = entry
		(
			parts
			. append(
				{
					"part": int(part.get("part", 0)),
					"title": str(part.get("title", "")),
					"folder": str(part.get("folder", "")),
					"folder_name": str(part.get("folder_name", "")),
					"play_log": _records_with_whole_numbers(part.get("play_log", [])),
					"rounds": _records_with_whole_numbers(part.get("rounds", [])),
					"round_names": _strings_in(part.get("round_names", [])),
					"route_trail": _strings_in(part.get("route_trail", [])),
				}
			)
		)
	return parts


# The number of the part a run is in when it began there: 1 for a journey that continues nothing, and one
# more for each journey back along its links. A link to a journey that is not installed still counts as a
# part, as the catalogue counts it (JourneySeries). `links_by_id` is every installed journey's link under
# its journey id.
static func part_number(own_link: Dictionary, links_by_id: Dictionary) -> int:
	var number: int = 1
	var link: Dictionary = own_link
	var walked: Dictionary = {}  # a loop of links (a hand-edited file) is walked once
	while JourneySequel.has_link(link):
		number += 1
		var earlier_id: String = str(link.get("id", ""))
		if walked.has(earlier_id) or not links_by_id.has(earlier_id):
			break
		walked[earlier_id] = true
		link = links_by_id[earlier_id]
	return number


# The number of the part that follows `earlier_parts` in a run (1 with none before it).
static func next_part_number(earlier_parts: Array) -> int:
	if earlier_parts.is_empty():
		return 1
	return int((earlier_parts[-1] as Dictionary).get("part", earlier_parts.size())) + 1


# What `parts` add to a run's totals: {rounds, actions, length_ms}. A skipped round counts as a round, as it
# does for the part on screen.
static func totals(parts: Array) -> Dictionary:
	var rounds: int = 0
	var actions: int = 0
	var length_ms: int = 0
	for part: Dictionary in parts:
		for entry: Dictionary in part.get("play_log", []):
			if str(entry.get("type", "")) == "round":
				rounds += 1
				length_ms += int(entry.get("length_ms", 0))
		for breakdown: Dictionary in part.get("rounds", []):
			actions += int(breakdown.get("actions", 0))
	return {"rounds": rounds, "actions": actions, "length_ms": length_ms}


static func _records_with_whole_numbers(saved: Variant) -> Array:
	var records: Array = []
	if not (saved is Array):
		return records
	for entry: Variant in saved:
		if not (entry is Dictionary):
			continue
		var whole: Dictionary = {}
		for key: Variant in entry:
			var value: Variant = (entry as Dictionary)[key]
			whole[key] = int(value) if value is float and value == floorf(value) else value
		records.append(whole)
	return records


static func _strings_in(saved: Variant) -> Array:
	var strings: Array = []
	if saved is Array or saved is PackedStringArray:
		for entry: Variant in saved:
			strings.append(str(entry))
	return strings
