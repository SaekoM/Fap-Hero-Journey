class_name JourneySeries
extends RefCounted

## A series: a journey and the installed journeys that continue it, shown on one catalogue card with a
## carousel of its parts. Pure: built from the catalogue's journeys (each with "journey_id", "title",
## "folder" and "sequel_link"), no files read. See SERIES_DESIGN.md section 2.
##
## A series is {root: <journey>, parts: [<journey>, ...], depths: [int, ...]}: `parts` in the order the
## carousel shows them, the root first; `depths[i]` is how many links `parts[i]` is from the root (0 for
## the root), so "Part N" is depth + 1.


# Every journey in exactly one series, in the order of `journeys`' roots.
#
# The root of a series is a journey that continues nothing, or whose earlier journey is not installed.
# Its parts follow depth first, each part's own sequels by title (then folder, so the order is the same on
# every scan). Journeys caught in a loop of links (only a hand-edited file can make one) have no root:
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
		if earlier_id == "" or earlier_id == _id_of(journeys[index]):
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
				return _comes_first(journeys[first], journeys[second])
		)

	var series: Array = []
	var placed: PackedByteArray = PackedByteArray()
	placed.resize(journeys.size())
	for index: int in journeys.size():
		if not _is_root(journeys[index], index_with_id):
			continue
		var parts: Array = []
		var depths: Array = []
		_add_with_sequels(journeys, index, 0, sequels_of, parts, depths, placed)
		series.append({"root": journeys[index], "parts": parts, "depths": depths})
	# What no root reached is in a loop: each on a card of its own, as before series.
	for index: int in journeys.size():
		if placed[index] == 0:
			placed[index] = 1
			series.append({"root": journeys[index], "parts": [journeys[index]], "depths": [0]})
	return series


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


static func _id_of(journey: Dictionary) -> String:
	return str(journey.get("journey_id", ""))


static func _earlier_id_of(journey: Dictionary) -> String:
	var link: Dictionary = journey.get("sequel_link", {})
	return str(link.get("id", "")) if JourneySequel.has_link(link) else ""


static func _comes_first(first: Dictionary, second: Dictionary) -> bool:
	var by_title: int = str(first.get("title", "")).naturalnocasecmp_to(
		str(second.get("title", ""))
	)
	if by_title != 0:
		return by_title < 0
	return str(first.get("folder", "")) < str(second.get("folder", ""))
