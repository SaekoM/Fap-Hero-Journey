class_name JourneySeries
extends RefCounted

## A series: a journey and the installed journeys that continue it, shown on one catalogue card, with a
## tab for each part on its page. Pure: built from the catalogue's journeys (each with "journey_id",
## "title", "folder" and "sequel_link"), no files read. See SERIES_DESIGN.md section 2.
##
## A series is {root: <journey>, parts: [<journey>, ...], depths: [int, ...], longest_route: {...}}:
## `parts` in the order the tabs show them, the root first; `depths[i]` is how many links `parts[i]` is
## from Part 1, so "Part N" is depth + 1. That is 0 for the root, or 1 for a root that is itself a sequel
## whose earlier journey isn't installed: it is at least a Part 2. `longest_route` is {rounds, length_ms,
## actions}: what the catalogue card shows, the totals of the longest way through the parts.


# Every journey in exactly one series, in the order of `journeys`' roots.
#
# The root of a series is a journey that continues nothing, or whose earlier journey is not installed.
# Its parts follow by part number: every Part 2, then every Part 3, and so on, so two sequels of one part
# sit side by side. Within a number they keep the order of the parts they continue, each part's own sequels
# by title (then folder, so the order is the same on every scan). Journeys caught in a loop of links (only a hand-edited file can make one) have no root:
# each is a series of its own. Journeys are told apart by their place in `journeys`, since two may be
# equal dictionaries.
static func series_of(journeys: Array) -> Array:
	var index_with_id: Dictionary = {}  # journey id -> the first journey's index with it
	for index: int in journeys.size():
		var id: String = _id_of(journeys[index])
		if id != "" and not index_with_id.has(id):
			index_with_id[id] = index
	var sequels_of: Dictionary = {}  # an earlier journey's index -> the indices of its sequels
	for index: int in journeys.size():
		var earlier_id: String = _earlier_id_of(journeys[index])
		var link: Dictionary = (journeys[index] as Dictionary).get("sequel_link", {})
		if not JourneySequel.continues(link, _id_of(journeys[index]), earlier_id):
			continue
		if not index_with_id.has(earlier_id):
			continue
		var earlier: int = index_with_id[earlier_id]
		if not sequels_of.has(earlier):
			sequels_of[earlier] = []
		(sequels_of[earlier] as Array).append(index)
	for earlier: int in sequels_of:
		(sequels_of[earlier] as Array).sort_custom(
			func(first: int, second: int) -> bool:
				return JourneySequel.comes_before(journeys[first], journeys[second])
		)

	var series: Array = []
	var placed: PackedByteArray = PackedByteArray()
	placed.resize(journeys.size())
	for index: int in journeys.size():
		if not _is_root(journeys[index], index_with_id):
			continue
		var walked: Array = []  # journeys, in the order a walk down each storyline meets them
		var walked_depths: Array = []
		# A root that continues a journey which isn't installed is not a Part 1.
		var root_depth: int = 1 if _continues_a_missing_part(journeys[index]) else 0
		_add_with_sequels(journeys, index, root_depth, sequels_of, walked, walked_depths, placed)
		var parts: Array = []
		var depths: Array = []
		for depth: int in int(walked_depths.max()) + 1:
			for at: int in walked.size():
				if int(walked_depths[at]) == depth:
					parts.append(walked[at])
					depths.append(depth)
		(
			series
			. append(
				{
					"root": journeys[index],
					"parts": parts,
					"depths": depths,
					"longest_route": _longest_route_from(journeys, index, sequels_of, {}),
				}
			)
		)
	# What no root reached is in a loop: each on a card of its own, as before series.
	for index: int in journeys.size():
		if placed[index] == 0:
			placed[index] = 1
			(
				series
				. append(
					{
						"root": journeys[index],
						"parts": [journeys[index]],
						"depths": [0],
						"longest_route": _totals_of(journeys[index]),
					}
				)
			)
	return series


# The totals of the longest way through a series from the part at `index`: its own rounds, length and
# actions plus those of the longest way on through one of its sequels. Longest by length, then by rounds:
# what a player who plays the series to its end gets at most, as ROUNDS is the most one run plays.
# `on_the_way` stops a loop of links from being walked twice.
static func _longest_route_from(
	journeys: Array, index: int, sequels_of: Dictionary, on_the_way: Dictionary
) -> Dictionary:
	var totals: Dictionary = _totals_of(journeys[index])
	var further: Dictionary = on_the_way.duplicate()
	further[index] = true
	var longest_on: Dictionary = {"rounds": 0, "length_ms": 0, "actions": 0}
	for sequel: int in sequels_of.get(index, []):
		if further.has(sequel):
			continue
		var on: Dictionary = _longest_route_from(journeys, sequel, sequels_of, further)
		var is_longer: bool = (
			int(on["length_ms"]) > int(longest_on["length_ms"])
			or (
				int(on["length_ms"]) == int(longest_on["length_ms"])
				and int(on["rounds"]) > int(longest_on["rounds"])
			)
		)
		if is_longer:
			longest_on = on
	for key: String in totals:
		totals[key] = int(totals[key]) + int(longest_on[key])
	return totals


# One journey's own {rounds, length_ms, actions}, as the scanner counted them.
static func _totals_of(journey: Dictionary) -> Dictionary:
	return {
		"rounds": int(journey.get("total_rounds", (journey.get("rounds", []) as Array).size())),
		"length_ms": int(journey.get("total_length_ms", 0)),
		"actions": int(journey.get("total_actions", 0)),
	}


# The index in `series.parts` of `journey` (the very same dictionary), or -1.
static func index_of(series: Dictionary, journey: Dictionary) -> int:
	var parts: Array = series.get("parts", [])
	for index: int in parts.size():
		if is_same(parts[index], journey):
			return index
	return -1


# "Part 2" for a part `depth` links from its root.
static func part_label(depth: int) -> String:
	return TranslationServer.translate("Part %d") % (depth + 1)


# ── Where the player is in a series ──────────────────────────────────────────

# A part the player has finished: a finished run of it is kept (what ▶ CONTINUE FROM continues from).
const MARK_FINISHED: String = "finished"
# A part not yet finished whose earlier part is: the player can continue into it now.
const MARK_READY: String = "ready"
const MARK_NONE: String = ""


# The mark of each of `parts`, in their order: MARK_FINISHED, MARK_READY or MARK_NONE. `finished_runs`
# holds the player's finished run of each journey that has one, under its journey id: the record ▶
# CONTINUE FROM continues from. Finished wins over ready: a part played to its end says so, whatever came
# before it. Ready only when the part continues from the ending that finished run reached
# (JourneySequel.follows, with the earlier part as listed in `parts`), the check ▶ CONTINUE FROM makes.
static func part_marks(parts: Array, finished_runs: Dictionary) -> Array:
	var marks: Array = []
	for part: Variant in parts:
		var journey: Dictionary = part if part is Dictionary else {}
		var id: String = _id_of(journey)
		var earlier_id: String = _earlier_id_of(journey)
		if id != "" and finished_runs.has(id):
			marks.append(MARK_FINISHED)
		elif earlier_id != "" and _continues_from(journey, finished_runs.get(earlier_id), parts):
			marks.append(MARK_READY)
		else:
			marks.append(MARK_NONE)
	return marks


# Whether `journey` continues from `finished_run`, its earlier part's finished run (null for none).
static func _continues_from(journey: Dictionary, finished_run: Variant, parts: Array) -> bool:
	if not (finished_run is Dictionary):
		return false
	var link: Dictionary = journey.get("sequel_link", {})
	return JourneySequel.follows(link, finished_run, JourneySequel.earlier_part(link, parts))


# What a part's tab says: "Part 2 · <title>", with ✓ when finished and ▶ when it can be continued into.
static func tab_label(depth: int, title: String, mark: String) -> String:
	var label: String = "%s · %s" % [part_label(depth), title]
	if mark == MARK_FINISHED:
		return label + "  ✓"
	if mark == MARK_READY:
		return label + "  ▶"
	return label


# A tab's tooltip: the part's whole title, and its mark in words. `earlier_title` is the title of the part
# it continues ("" for the first).
static func tab_tooltip(title: String, mark: String, earlier_title: String) -> String:
	if mark == MARK_FINISHED:
		return TranslationServer.translate("%s\nFinished") % title
	if mark == MARK_READY:
		return (
			TranslationServer.translate("%s\nYou can continue into it from %s")
			% [title, earlier_title]
		)
	# With two sequels of one part side by side, the tab says which storyline a later part belongs to.
	if earlier_title != "":
		return TranslationServer.translate("%s\nContinues %s") % [title, earlier_title]
	return title


static func _add_with_sequels(
	journeys: Array,
	index: int,
	depth: int,
	sequels_of: Dictionary,
	parts: Array,
	depths: Array,
	placed: PackedByteArray
) -> void:
	if placed[index] != 0:
		return
	placed[index] = 1
	parts.append(journeys[index])
	depths.append(depth)
	for sequel: int in sequels_of.get(index, []):
		_add_with_sequels(journeys, sequel, depth + 1, sequels_of, parts, depths, placed)


static func _is_root(journey: Dictionary, index_with_id: Dictionary) -> bool:
	var earlier_id: String = _earlier_id_of(journey)
	return earlier_id == "" or earlier_id == _id_of(journey) or not index_with_id.has(earlier_id)


# Whether a root is a sequel of a journey that isn't installed (a root with a link to another journey is
# only ever that: with its earlier journey installed it would not be a root).
static func _continues_a_missing_part(root: Dictionary) -> bool:
	var earlier_id: String = _earlier_id_of(root)
	return earlier_id != "" and earlier_id != _id_of(root)


# What a series' card says when the part that matched the search or the filters is not the one the card
# shows (its first): "MATCH: PART 2". "" when it is the first part that matched (`matched` = 0).
static func match_note(series: Dictionary, matched: int) -> String:
	var depths: Array = series.get("depths", [])
	if matched <= 0 or matched >= depths.size():
		return ""
	return TranslationServer.translate("MATCH: %s") % part_label(int(depths[matched])).to_upper()


static func _id_of(journey: Dictionary) -> String:
	return str(journey.get("journey_id", ""))


static func _earlier_id_of(journey: Dictionary) -> String:
	var link: Dictionary = journey.get("sequel_link", {})
	return str(link.get("id", "")) if JourneySequel.has_link(link) else ""
