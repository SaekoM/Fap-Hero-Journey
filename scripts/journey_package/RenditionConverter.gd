class_name RenditionConverter
extends RefCounted

## Turns an installed rendition into an ordinary journey, so the rendition overlay can be retired.
## See RENDITIONS_DESIGN.md section 5.
##
## A rendition becomes one of two things:
##   a SEQUEL          when it only extends endings of the base, is entered at one node, and never leads
##                     back into the base. Its own nodes become a journey that continues the base, with
##                     every kind of carry-over on.
##   a MERGED JOURNEY  anything else, or a rendition built on another rendition: the base and the whole
##                     chain of renditions laid together into one standalone journey.
## Either way the result has an id of its own and the base is left exactly as it was.
##
## It works on the journey files as saved (journey.json's own shape, paths relative to the folder), not
## on the play-time model: a saved journey can be merged and written back without the builder's save.
## Only the node graph goes through the play-time composer (JourneyCompose), which is path-agnostic.

const FIT_SEQUEL: String = "sequel"
const FIT_MERGED: String = "merged"

# Why a rendition cannot be a sequel, for the message that says what it becomes.
const WHY_BUILT_ON_A_RENDITION: String = "built_on_a_rendition"
const WHY_CHANGES_THE_BASE: String = "changes_the_base"
const WHY_SEVERAL_ENTRIES: String = "several_entries"
const WHY_LEADS_BACK: String = "leads_back"
const WHY_BASE_FINISH: String = "base_finish"

# Journey-level lists and the key that identifies an entry in each, in journey.json's own spelling.
const LISTS_BY_ID: Dictionary = {
	"Items": "Id",
	"Characters": "Id",
	"Settings": "Id",
	"MiniGames": "id",
	"Counters": "Name",
	"Flags": "Name",
}
# Of those, the ones a sequel takes from the base only where it uses them. Items, counters and flags it
# takes whole: a carried item, flag or counter arrives only when the sequel has it too.
const LISTS_TAKEN_BY_USE: Array[String] = ["Characters", "Settings", "MiniGames"]

const COVER_STEM: String = "media/cover."
const BACKDROP_FOLDER: String = "media/"
# Stamped by a release or an install; a converted journey is a new journey at its first revision.
const KEYS_OF_ANOTHER_JOURNEYS_HISTORY: Array[String] = [
	"RevisionLabel", "RevisionNote", "ResetRevision", "EstimatedDurationMs"
]

# ── Which of the two a rendition becomes ─────────────────────────────────────


# {fit, entry, why}: FIT_SEQUEL with the node the sequel starts at, or FIT_MERGED with why it is not a
# sequel. `base` and `rendition` are their journey.json data; `built_on_a_rendition` is true when the
# rendition's parent is another rendition.
static func fit(base: Dictionary, rendition: Dictionary, built_on_a_rendition: bool) -> Dictionary:
	if built_on_a_rendition:
		return _merged(WHY_BUILT_ON_A_RENDITION)
	# The base's own "I came" ending is a base node the rendition's rounds lead back to.
	if str(base.get("FinishNode", "")) != "":
		return _merged(WHY_BASE_FINISH)
	if not _as_array(rendition.get("SlotFills")).is_empty():
		return _merged(WHY_CHANGES_THE_BASE)
	if not _as_array(rendition.get("AftercareLinks")).is_empty():
		return _merged(WHY_CHANGES_THE_BASE)

	# Read from copies: reading a graph also brings an old journey's data up to date, in place.
	var base_nodes: Dictionary = JourneyGraph.from_json(base.duplicate(true))["nodes"]
	var own_nodes: Dictionary = JourneyGraph.from_json(rendition.duplicate(true))["nodes"]
	var entry: String = ""
	for anchor: Variant in _as_array(rendition.get("Anchors")):
		if not (anchor is Dictionary):
			continue
		# Filling a fork's open choice changes a fork in the middle of the base.
		if (anchor as Dictionary).has("Slot"):
			return _merged(WHY_CHANGES_THE_BASE)
		var anchored_to: String = str((anchor as Dictionary).get("Anchor", ""))
		if not _is_an_ending(base_nodes.get(anchored_to, {})):
			return _merged(WHY_CHANGES_THE_BASE)
		var edge: Variant = (anchor as Dictionary).get("Edge", {})
		var leads_to: String = str((edge as Dictionary).get("to", "")) if edge is Dictionary else ""
		if leads_to == "" or not own_nodes.has(leads_to):
			return _merged(WHY_LEADS_BACK)
		if entry != "" and leads_to != entry:
			return _merged(WHY_SEVERAL_ENTRIES)
		entry = leads_to
	if entry == "":
		return _merged(WHY_CHANGES_THE_BASE)

	for node_id: Variant in own_nodes:
		var node: Dictionary = own_nodes[node_id]
		for edge: Variant in _as_array(node.get("out")):
			var leads_to: String = (
				str((edge as Dictionary).get("to", "")) if edge is Dictionary else ""
			)
			if leads_to != "" and not own_nodes.has(leads_to):
				return _merged(WHY_LEADS_BACK)
		var aftercare: String = str(node.get(JourneyGraph.AFTERCARE_KEY, ""))
		if aftercare != "" and not own_nodes.has(aftercare):
			return _merged(WHY_LEADS_BACK)
		# The end of a loop names the node it goes back to in its own data.
		var loops_to: String = str((node.get("data", {}) as Dictionary).get("loop_to", ""))
		if loops_to != "" and not own_nodes.has(loops_to):
			return _merged(WHY_LEADS_BACK)
	return {"fit": FIT_SEQUEL, "entry": entry, "why": ""}


static func _merged(why: String) -> Dictionary:
	return {"fit": FIT_MERGED, "entry": "", "why": why}


# An ending: a node of the base that leads nowhere. A fork is never one: an edge added to it is a new
# choice of that fork, with its own price and conditions, and a sequel would lose the fork.
static func _is_an_ending(node: Variant) -> bool:
	if not (node is Dictionary) or (node as Dictionary).is_empty():
		return false
	if str((node as Dictionary).get("type", "")) == "fork":
		return false
	for edge: Variant in _as_array((node as Dictionary).get("out")):
		if edge is Dictionary and str((edge as Dictionary).get("to", "")) != "":
			return false
	return true


# What the player is told the rendition becomes, and why when it is not a sequel.
static func describe(fitted: Dictionary) -> String:
	if str(fitted.get("fit", "")) == FIT_SEQUEL:
		return "It becomes a sequel: its own journey, which continues the base with your coins, score, items, flags and counters."
	var reason: String = ""
	match str(fitted.get("why", "")):
		WHY_BUILT_ON_A_RENDITION:
			reason = "it is built on another rendition"
		WHY_SEVERAL_ENTRIES:
			reason = "it is entered at more than one place"
		WHY_LEADS_BACK:
			reason = "it leads back into the base"
		WHY_BASE_FINISH:
			reason = "its rounds use the base's own finish"
		_:
			reason = "it changes the middle of the base, not only its endings"
	return (
		"It becomes a merged journey: the base and the rendition together as one standalone journey, because %s. The whole journey has the base's look; a look of the rendition's own is not carried over."
		% reason
	)


# ── Files ────────────────────────────────────────────────────────────────────


# Where every file of the base and the renditions goes in the new journey's folder.
#
# `layers` is one file list per source folder, the base first: [[{Name, Size, Hash}]]. Each layer's files
# keep their names unless a different file of that name is already there, in which case the later one is
# renamed. The same file twice is copied once. A later layer's cover replaces an earlier one.
#
# Returns {copies: [{layer, from, to}], renames: [{old name: new name}]}, with one rename map per layer
# for the journey data of that layer to be re-pointed with (remapped).
static func plan_files(layers: Array) -> Dictionary:
	var copies: Array = []
	var renames: Array = []
	var content_at: Dictionary = {}  # destination name → the content key of the file going there
	for layer: int in layers.size():
		var renamed: Dictionary = {}
		for file: Variant in _as_array(layers[layer]):
			if not (file is Dictionary):
				continue
			var name: String = str((file as Dictionary).get("Name", ""))
			if name == "":
				continue
			var content: String = JourneyUpdate.content_key(file)
			if _is_a_cover(name):
				# One cover, whatever its picture format: the newest layer's.
				copies = copies.filter(
					func(copy: Dictionary) -> bool: return not _is_a_cover(str(copy["to"]))
				)
				for taken: Variant in content_at.keys():
					if _is_a_cover(str(taken)):
						content_at.erase(taken)
			elif content_at.has(name):
				if content_at[name] == content and content != "":
					continue
				var free_name: String = _free_name(name, layer, content_at)
				renamed[name] = free_name
				name = free_name
			content_at[name] = content
			copies.append({"layer": layer, "from": str((file as Dictionary)["Name"]), "to": name})
		renames.append(renamed)
	return {"copies": copies, "renames": renames}


# "content/clip.mp4" taken → "content/clip~2.mp4", then "~2b", "~2c"… for the layer it comes from.
static func _free_name(name: String, layer: int, taken: Dictionary) -> String:
	var stem: String = name.get_basename()
	var extension: String = name.get_extension()
	var suffix: String = "~%d" % (layer + 1)
	var candidate: String = stem + suffix + ("." + extension if extension != "" else "")
	var attempt: int = 0
	while taken.has(candidate):
		attempt += 1
		candidate = (
			"%s%s_%d%s" % [stem, suffix, attempt, "." + extension if extension != "" else ""]
		)
	return candidate


# Journey data with every mention of a renamed file re-pointed: a copy in which each text that is exactly
# an old name is the new one. Map backdrops name their picture without its folder, so those are matched
# with the folder put back. `renames` is {old name: new name}; an empty one returns the data as it is.
static func remapped(journey_data: Dictionary, renames: Dictionary) -> Dictionary:
	if renames.is_empty():
		return journey_data
	var result: Dictionary = _with_texts_replaced(journey_data, renames)
	var backdrops: Array = []
	for backdrop: Variant in _as_array(result.get("MapBackdrops")):
		if backdrop is Dictionary:
			var picture: String = BACKDROP_FOLDER + str((backdrop as Dictionary).get("Image", ""))
			if renames.has(picture):
				backdrop = (backdrop as Dictionary).duplicate()
				backdrop["Image"] = str(renames[picture]).trim_prefix(BACKDROP_FOLDER)
		backdrops.append(backdrop)
	if result.has("MapBackdrops"):
		result["MapBackdrops"] = backdrops
	return result


static func _with_texts_replaced(value: Variant, replacements: Dictionary) -> Variant:
	if value is String:
		return replacements.get(value, value)
	if value is Array:
		var items: Array = []
		for item: Variant in value:
			items.append(_with_texts_replaced(item, replacements))
		return items
	if value is Dictionary:
		var entries: Dictionary = {}
		for key: Variant in value:
			entries[key] = _with_texts_replaced((value as Dictionary)[key], replacements)
		return entries
	return value


# ── A merged journey ─────────────────────────────────────────────────────────


# The base and a chain of renditions as one standalone journey's data.
#
# `base` is the base's journey.json; `chain` is the renditions' journey.json, the one nearest the base
# first, each already remapped. Returns {ok, error, journey_data}. It fails when a rendition does not
# fit the base as installed (the base changed since the rendition was made).
#
# A rendition built on another one may carry copies of the anchors of the one below it (Denizen of Evil 3's
# second rendition repeats the first one's five). An anchor a lower layer already applied is skipped, so
# each supporter choice is there once, not once per layer (_without_repeated_anchors).
static func merged_journey(base: Dictionary, chain: Array, new_id: String) -> Dictionary:
	var graph: Dictionary = JourneyGraph.from_json(base.duplicate(true))
	var journey: Dictionary = base.duplicate(true)
	_give_a_counter_registry(journey)
	var name: String = str(base.get("Name", ""))
	var anchors_applied: Dictionary = {}  # anchor_key → true, for every layer merged so far
	for layer: Variant in chain:
		var rendition: Dictionary = (layer as Dictionary).duplicate(true)
		# A collapsed group frame remembers which frames it pushed down by their place in the list,
		# and the rendition's frames come after the journey's.
		_shift_frame_places(rendition, _as_array(journey.get("Groups")).size())
		var changes: Dictionary = _graph_changes_of(rendition)
		changes["anchors"] = _without_repeated_anchors(changes["anchors"], anchors_applied)
		var composed: Dictionary = JourneyCompose.compose_graph(graph, changes)
		if not (composed["errors"] as Array).is_empty():
			return {
				"ok": false,
				"error": _does_not_fit(str(rendition.get("Name", "")), composed["errors"]),
				"journey_data": {},
			}
		graph = composed["graph"]
		for anchor: Dictionary in changes["anchors"]:
			anchors_applied[anchor_key(anchor)] = true
		_add_what_a_rendition_brings(journey, rendition)
		for key: String in ["MapBackdrops", "Comments", "Groups"]:
			journey[key] = _as_array(journey.get(key)) + _as_array(rendition.get(key))
		if str(rendition.get("Description", "")).strip_edges() != "":
			journey["Description"] = str(rendition["Description"])
		journey["MinVersion"] = _newer_version(
			str(journey.get("MinVersion", "")), str(rendition.get("MinVersion", ""))
		)
		name = _name_with(name, str(rendition.get("Name", "")))
	journey.merge(JourneyGraph.to_json(graph), true)
	journey["Name"] = name
	_make_a_new_journey(journey, new_id)
	return {"ok": true, "error": "", "journey_data": journey}


# "Base — Rendition"; a rendition already named after what it is laid on keeps just its own name.
static func _name_with(name_so_far: String, rendition_name: String) -> String:
	if rendition_name.strip_edges() == "":
		return name_so_far
	if name_so_far != "" and rendition_name.begins_with(name_so_far):
		return rendition_name
	return "%s — %s" % [name_so_far, rendition_name]


# A journey saved before counters were declared lists only the names the player sees. That list is
# rebuilt from the declarations below, so the journey is given the declarations those names stand for.
static func _give_a_counter_registry(journey: Dictionary) -> void:
	if _as_array(journey.get("Counters")).is_empty():
		journey["Counters"] = JourneyData.coerce_counter_defs(
			JourneyData.counter_defs_from_disk(journey)
		)


static func _shift_frame_places(rendition: Dictionary, by: int) -> void:
	if by == 0:
		return
	for group: Variant in _as_array(rendition.get("Groups")):
		if not (group is Dictionary) or not ((group as Dictionary).get("FrameShiftIdxs") is Array):
			continue
		var shifted: Array = []
		for place: Variant in (group as Dictionary)["FrameShiftIdxs"]:
			shifted.append(int(place) + by)
		(group as Dictionary)["FrameShiftIdxs"] = shifted


# What a rendition does to the graph it is laid on, in the shape the composer takes: its own nodes, and
# the edges, slot fills and aftercare links it attaches to the nodes below. Paths stay as saved.
static func _graph_changes_of(rendition: Dictionary) -> Dictionary:
	return {
		"nodes": JourneyGraph.from_json(rendition)["nodes"],
		"anchors": JourneyRendition._parse_anchors(_as_array(rendition.get("Anchors"))),
		"slot_fills": JourneyRendition._parse_slot_fills(_as_array(rendition.get("SlotFills"))),
		"aftercare_links":
		JourneyRendition._parse_aftercare_links(_as_array(rendition.get("AftercareLinks"))),
	}


# A layer's anchors without those a lower layer already applied (`anchors_applied`, by anchor_key). The
# layer's own anchors are kept as they are, repeats among them included: only a copy of a lower layer's is
# dropped.
static func _without_repeated_anchors(anchors: Array, anchors_applied: Dictionary) -> Array:
	return anchors.filter(
		func(anchor: Dictionary) -> bool: return not anchors_applied.has(anchor_key(anchor))
	)


# What makes two anchors (the composer's shape, {anchor, edge, slot?}) the same one: the node they attach
# to, the fork choice they fill (-1 for none), where the edge leads and the choice's name.
static func anchor_key(anchor: Dictionary) -> String:
	var edge: Variant = anchor.get("edge", {})
	var edge_fields: Dictionary = edge if edge is Dictionary else {}
	return (
		JSON
		. stringify(
			[
				str(anchor.get("anchor", "")),
				int(anchor.get("slot", -1)),
				str(edge_fields.get("to", "")),
				str(edge_fields.get("name", "")),
			]
		)
	)


static func _does_not_fit(rendition_name: String, errors: Array) -> String:
	var kinds: PackedStringArray = PackedStringArray()
	for error: Variant in errors:
		var kind: String = (
			str((error as Dictionary).get("kind", "?")) if error is Dictionary else "?"
		)
		if not kinds.has(kind):
			kinds.append(kind)
	return (
		"\"%s\" doesn't fit the installed base, so it can't be converted. The base may have changed since the rendition was made. (%s)"
		% [rendition_name, ", ".join(kinds)]
	)


# Adds a rendition's own places, cast, items, mini-games, counters and flags to a journey's, the
# journey's own first and never replaced; and gives a journey item with no picture the one the rendition
# brings for it.
static func _add_what_a_rendition_brings(journey: Dictionary, rendition: Dictionary) -> void:
	for list_key: String in LISTS_BY_ID:
		journey[list_key] = JourneyData.merge_by_id(
			_as_array(journey.get(list_key)),
			_as_array(rendition.get(list_key)),
			str(LISTS_BY_ID[list_key])
		)
	for picture: Variant in _as_array(rendition.get("ItemImages")):
		if not (picture is Dictionary):
			continue
		for item: Variant in journey["Items"]:
			if (
				item is Dictionary
				and (
					str((item as Dictionary).get("Id", ""))
					== str((picture as Dictionary).get("Item"))
				)
				and str((item as Dictionary).get("Image", "")) == ""
			):
				(item as Dictionary)["Image"] = str((picture as Dictionary).get("Path", ""))
	# Written for builds older than the counter registry; derived from it, never read back.
	var shown: Array = []
	for counter: Variant in journey["Counters"]:
		if counter is Dictionary and bool((counter as Dictionary).get("Shown", false)):
			shown.append(str((counter as Dictionary).get("Name", "")))
	journey["ShownCounters"] = shown


# ── A sequel ─────────────────────────────────────────────────────────────────


# A rendition's own nodes as a journey that continues the base.
#
# `base` and `rendition` are their journey.json (the rendition's already remapped); `entry` is the node
# fit() found. The sequel keeps the base's journey-wide settings, takes all of its items, counters and
# flags, and of its places, cast and mini-games the ones the sequel's nodes use. Every kind of carry-over
# is on, as it was when the rendition was resumed from a finished run of the base.
static func sequel_journey(
	base: Dictionary, rendition: Dictionary, entry: String, new_id: String
) -> Dictionary:
	var journey: Dictionary = base.duplicate(true)
	_give_a_counter_registry(journey)
	var own: Dictionary = rendition.duplicate(true)
	var own_graph: Dictionary = JourneyGraph.from_json(own)
	own_graph["start"] = entry
	journey.merge(JourneyGraph.to_json(own_graph), true)

	_add_what_a_rendition_brings(journey, own)
	_declare_what_is_used_undeclared(
		journey, [JourneyGraph.from_json(base.duplicate(true)), own_graph]
	)
	for list_key: String in LISTS_TAKEN_BY_USE:
		journey[list_key] = []
	_keep_what_is_used(journey, base, own)

	journey["Name"] = str(own.get("Name", journey.get("Name", "")))
	if str(own.get("Author", "")).strip_edges() != "":
		journey["Author"] = str(own["Author"])
	journey["Description"] = str(own.get("Description", ""))
	# The rendition's own look when it has one; otherwise the base's, which the copy already holds.
	var own_style: Dictionary = JourneyStyle.stored_in(own)
	if not own_style.is_empty():
		journey.erase(JourneyStyle.FORMER_JOURNEY_KEY)
		journey[JourneyStyle.JOURNEY_KEY] = own_style
	for key: String in ["MapBackdrops", "Comments", "Groups"]:
		journey[key] = _as_array(own.get(key))
	# These point at nodes of the base, which the sequel does not have.
	journey["FinishNode"] = ""
	journey["AllowFinish"] = false
	journey.erase("Redirects")
	journey["MinVersion"] = _newer_version(
		str(base.get("MinVersion", "")), str(own.get("MinVersion", ""))
	)
	(
		JourneySequel
		. write_link(
			journey,
			{
				"id": str(base.get("JourneyId", "")),
				"name": str(base.get("Name", "")),
				"carry_over": JourneySequel.CARRY_KINDS.duplicate(),
			}
		)
	)
	_make_a_new_journey(journey, new_id)
	return journey


# A finished run's flags and counters arrive in a sequel only where the sequel declares them, but a
# journey may set and test names it never declared, and a rendition resumed from the base kept those too.
# So every flag and counter the graphs touch is declared: a counter unbounded and unseen, as an
# undeclared one behaves. `graphs` are the base's and the sequel's own.
static func _declare_what_is_used_undeclared(journey: Dictionary, graphs: Array) -> void:
	var flags: Array = []
	var counters: Array = []
	for graph: Dictionary in graphs:
		for flag_name: Variant in JourneyData.flag_names_in_graph(graph):
			flags.append({"name": str(flag_name)})
		for counter_name: Variant in JourneyData.counter_names_in_graph(graph):
			var undeclared: Dictionary = JourneyData.new_counter_def(str(counter_name))
			undeclared["has_min"] = false
			counters.append(undeclared)
	journey["Flags"] = JourneyData.merge_by_id(
		_as_array(journey.get("Flags")), JourneyData.coerce_flag_defs(flags), "Name"
	)
	journey["Counters"] = JourneyData.merge_by_id(
		_as_array(journey.get("Counters")), JourneyData.coerce_counter_defs(counters), "Name"
	)


# Fills the sequel's places, cast and mini-games: each of the base's that something in the sequel
# mentions by its id, then every one the rendition brought itself. Found by reading every text in the
# sequel's nodes and items, then in whatever that brought in, until nothing more is mentioned. Where
# both have an entry of one id the base's is kept, as it is when the rendition is played over the base.
static func _keep_what_is_used(sequel: Dictionary, base: Dictionary, rendition: Dictionary) -> void:
	var mentioned: Dictionary = {}
	_note_every_text(sequel.get("Nodes"), mentioned)
	_note_every_text(sequel.get("Items"), mentioned)
	_note_every_text(sequel.get(JourneyStyle.JOURNEY_KEY), mentioned)
	var waiting: Dictionary = {}  # list key → the base's entries not taken yet
	var taken: Dictionary = {}  # list key → the base's entries taken
	for list_key: String in LISTS_TAKEN_BY_USE:
		_note_every_text(rendition.get(list_key), mentioned)
		waiting[list_key] = JourneyData.merge_by_id(
			[], _as_array(base.get(list_key)), str(LISTS_BY_ID[list_key])
		)
		taken[list_key] = []
	var took_one: bool = true
	while took_one:
		took_one = false
		for list_key: String in LISTS_TAKEN_BY_USE:
			var id_key: String = str(LISTS_BY_ID[list_key])
			var still_waiting: Array = []
			for entry: Variant in waiting[list_key]:
				var id: String = (
					str((entry as Dictionary).get(id_key, "")) if entry is Dictionary else ""
				)
				if id == "" or not mentioned.has(id):
					still_waiting.append(entry)
					continue
				(taken[list_key] as Array).append(entry)
				_note_every_text(entry, mentioned)
				took_one = true
			waiting[list_key] = still_waiting
	for list_key: String in LISTS_TAKEN_BY_USE:
		sequel[list_key] = JourneyData.merge_by_id(
			taken[list_key], _as_array(rendition.get(list_key)), str(LISTS_BY_ID[list_key])
		)


# The planned copies a journey needs: every file its data names anywhere, its map backdrops (named
# without their folder), its cover (which no journey names), and the companion scripts the player looks
# for by name beside a script it does name ("clip.funscript" brings "clip.alpha.funscript").
# The package exporter's asset list is not used: it sorts files into roles for a split and was never a
# complete list, because every export takes whole folders.
static func copies_a_journey_names(copies: Array, journey: Dictionary) -> Array:
	var named: Dictionary = {}
	_note_every_text(journey, named)
	for backdrop: Variant in _as_array(journey.get("MapBackdrops")):
		if backdrop is Dictionary:
			named[BACKDROP_FOLDER + str((backdrop as Dictionary).get("Image", ""))] = true
	var script_stems: Array = []
	for copy: Dictionary in copies:
		var to: String = str(copy["to"])
		if named.has(to) and to.get_extension().to_lower() in JourneyData.FUNSCRIPT_EXTENSIONS:
			script_stems.append(to.get_basename())
	return copies.filter(
		func(copy: Dictionary) -> bool:
			var to: String = str(copy["to"])
			if named.has(to) or _is_a_cover(to):
				return true
			for stem: String in script_stems:
				if to.begins_with(stem + ".") or to.begins_with(stem + "_"):
					return true
			return false
	)


static func _is_a_cover(file_name: String) -> bool:
	return file_name.to_lower().begins_with(COVER_STEM)


# Adds every text found anywhere in `value`, keys included, to `texts` (used as a set).
static func _note_every_text(value: Variant, texts: Dictionary) -> void:
	if value is String:
		texts[value] = true
	elif value is Array:
		for item: Variant in value:
			_note_every_text(item, texts)
	elif value is Dictionary:
		for key: Variant in value:
			_note_every_text(key, texts)
			_note_every_text((value as Dictionary)[key], texts)


# ── Shared ───────────────────────────────────────────────────────────────────


# Makes journey data a journey in its own right: its own id, its first revision, nothing of a rendition
# or of the releases and lock of the journey it was made from. (The caller locks the result again when
# what it was made from was locked.)
static func _make_a_new_journey(journey: Dictionary, new_id: String) -> void:
	journey["JourneyId"] = new_id
	journey[JourneyRelease.REVISION_KEY] = JourneyRelease.FIRST_REVISION
	for key: String in KEYS_OF_ANOTHER_JOURNEYS_HISTORY:
		journey.erase(key)
	for key: String in [
		"Type",
		"ParentId",
		"ParentMinVersion",
		"Anchors",
		"SlotFills",
		"AftercareLinks",
		"ItemImages"
	]:
		journey.erase(key)
	journey["CreatedWith"] = str(ProjectSettings.get_setting("application/config/version", ""))


static func _newer_version(first: String, second: String) -> String:
	return second if JourneySeal.is_version_newer(second, first) else first


static func _as_array(value: Variant) -> Array:
	return value if value is Array else []


# ── Doing it ─────────────────────────────────────────────────────────────────


# Converts the rendition at the end of `chain_folders` (the folders of the renditions it is built on,
# nearest the base first, then its own) into a journey in journeys_dir/<folder_name>.
#
# Nothing of the base or the renditions is changed. Files are linked into the new folder where the
# drive allows it, so a merged journey does not take the base's videos a second time. The new folder is
# built aside and moved into place only when it is whole.
# Returns {ok, error, fit, why, folder, name}.
static func convert(
	base_folder: String,
	chain_folders: Array,
	folder_name: String,
	on_progress: Callable = Callable()
) -> Dictionary:
	var base: Dictionary = JourneyScanner._read_raw_json(base_folder)
	if base.is_empty() or chain_folders.is_empty():
		return _failed("The base journey or the rendition could not be read.")
	if not JourneyGraph.is_graph_json(base):
		return _failed(
			"The base journey is in an old format. Open it in the builder and save it once, then convert."
		)
	var folders: Array = [base_folder] + chain_folders
	var layers_data: Array = [base]
	for rendition_folder: Variant in chain_folders:
		var rendition: Dictionary = JourneyScanner._read_raw_json(str(rendition_folder))
		if rendition.is_empty() or not JourneyRendition.is_rendition(rendition):
			return _failed("A rendition this one is built on could not be read.")
		layers_data.append(rendition)

	var lock: Dictionary = lock_of_the_result(layers_data)
	for index: int in layers_data.size():
		layers_data[index] = JourneySeal.unlocked(layers_data[index])
	base = layers_data[0]

	var layers_files: Array = []
	for folder: Variant in folders:
		var folder_abs: String = ProjectSettings.globalize_path(str(folder))
		var entries: Array = []
		JourneyPackager._collect_dir(folder_abs, "content", entries)
		JourneyPackager._collect_dir(folder_abs, "media", entries)
		var files: Array = await JourneyPackager._list_files(entries)
		layers_files.append(files)
	var plan: Dictionary = plan_files(layers_files)
	var chain: Array = []
	for index: int in range(1, layers_data.size()):
		chain.append(remapped(layers_data[index], plan["renames"][index]))

	var fitted: Dictionary = fit(base, chain[-1], chain.size() > 1)
	var new_id: String = JourneyData.new_journey_id()
	var journey: Dictionary = {}
	if str(fitted["fit"]) == FIT_SEQUEL:
		journey = sequel_journey(base, chain[0], str(fitted["entry"]), new_id)
	else:
		var merged: Dictionary = merged_journey(base, chain, new_id)
		if not bool(merged["ok"]):
			return _failed(str(merged["error"]))
		journey = merged["journey_data"]

	# A sequel takes only the files it names; a merged journey takes them all.
	var copies: Array = plan["copies"]
	if str(fitted["fit"]) == FIT_SEQUEL:
		copies = copies_a_journey_names(copies, journey)

	var journeys_root: String = SettingsService.get_journeys_dir()
	var staging_abs: String = ProjectSettings.globalize_path(
		journeys_root + "/.~import_" + folder_name
	)
	if DirAccess.dir_exists_absolute(staging_abs):
		JourneyData.delete_dir_recursive(staging_abs)
	DirAccess.make_dir_recursive_absolute(staging_abs)
	var not_copied: String = await copy_files_into(copies, folders, staging_abs, on_progress)
	if not_copied != "":
		return _failed("Could not copy %s (drive full?). Nothing was changed." % not_copied)

	if bool(lock["sealed"]):
		JourneySeal.mark_sealed(journey, lock["password"])
	elif bool(lock["locked"]):
		journey["Locked"] = true
	if not JourneySeal.write_file(staging_abs.path_join("journey.json"), journey):
		JourneyData.delete_dir_recursive(staging_abs)
		return _failed("The new journey's file could not be written. Nothing was changed.")
	var final_abs: String = ProjectSettings.globalize_path(journeys_root + "/" + folder_name)
	if not JourneyPackager._swap_into_place(staging_abs, final_abs):
		JourneyData.delete_dir_recursive(staging_abs)
		return _failed("The new journey's folder could not be created. Nothing was changed.")
	return {
		"ok": true,
		"error": "",
		"fit": str(fitted["fit"]),
		"why": str(fitted["why"]),
		"folder": journeys_root + "/" + folder_name,
		"name": str(journey.get("Name", "")),
	}


# Puts each planned file into the folder `staging_abs`, being built for a new journey. `copies` are
# [{layer, from, to}] as plan_files makes them, and `folders` the folder each layer's files come from.
# Video is hard-linked where the drive allows it, so the new journey does not take the room a second
# time; anything else is copied. Also used by the builder's SPLIT INTO A SEQUEL (JourneySplit).
# Returns "" when every file is in place, else the name of the file that could not be copied, after
# deleting the staging folder.
static func copy_files_into(
	copies: Array, folders: Array, staging_abs: String, on_progress: Callable = Callable()
) -> String:
	for index: int in copies.size():
		var copy: Dictionary = copies[index]
		var from_abs: String = (
			ProjectSettings
			. globalize_path(str(folders[int(copy["layer"])]))
			. path_join(str(copy["from"]))
		)
		var to_abs: String = staging_abs.path_join(str(copy["to"]))
		DirAccess.make_dir_recursive_absolute(to_abs.get_base_dir())
		# Only video is linked, as in the builder's save: it is what takes the room, and nobody edits
		# it in place. A script or picture is copied, so one changed later in the base's folder does
		# not change the new journey with it.
		var linked: bool = (
			to_abs.get_extension().to_lower() in JourneyData.VIDEO_EXTENSIONS
			and JourneyUpdate.is_plain_for_the_command_line(from_abs)
			and JourneyUpdate.is_plain_for_the_command_line(to_abs)
			and MediaPoolService.try_hardlink(from_abs, to_abs)
		)
		if not linked and DirAccess.copy_absolute(from_abs, to_abs) != OK:
			JourneyData.delete_dir_recursive(staging_abs)
			return str(copy["from"])
		if on_progress.is_valid():
			on_progress.call(float(index + 1) / float(maxi(copies.size(), 1)))
		await (Engine.get_main_loop() as SceneTree).process_frame
	return ""


# How the result is locked, given the journey data of everything it is made from (as read, with the
# marks of a sealed file): {locked, sealed, password}. Converting must not unlock anything, so the
# result is locked when any part was, and sealed when any part was sealed. It can be unlocked with a
# password only when every locked part was sealed with that same password; otherwise one author's
# password would open another's content, and the result has none.
static func lock_of_the_result(layers_data: Array) -> Dictionary:
	var lock: Dictionary = {"locked": false, "sealed": false, "password": {}}
	var passwords: Array = []
	for layer_data: Variant in layers_data:
		if (
			not (layer_data is Dictionary)
			or not bool((layer_data as Dictionary).get("Locked", false))
		):
			continue
		lock["locked"] = true
		lock["sealed"] = bool(lock["sealed"]) or JourneySeal.is_sealed(layer_data)
		passwords.append(
			JourneySeal.password_record_of(layer_data) if JourneySeal.is_sealed(layer_data) else {}
		)
	var shared: Dictionary = passwords[0] if not passwords.is_empty() else {}
	for password: Dictionary in passwords:
		if password != shared:
			shared = {}
	lock["password"] = shared
	return lock


static func _failed(message: String) -> Dictionary:
	return {"ok": false, "error": message, "fit": "", "why": "", "folder": "", "name": ""}
