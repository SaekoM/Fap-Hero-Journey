class_name JourneySequel
extends RefCounted

## A sequel: an ordinary journey that continues another one.
##
## The sequel names the earlier journey by its JourneyId, and lists which parts of a player's finished
## run of that journey it accepts: coins, score, items, flags, counters. Nothing is composed and nothing
## is shared: the sequel has its own card, save and scores, and plays without the earlier journey
## installed. See RENDITIONS_DESIGN.md section 4.2.
##
## journey.json keys, both absent on a journey that continues nothing:
##   "ContinuesFrom": {"JourneyId": String, "Name": String}
##   "CarryOver":     [String]   from CARRY_KINDS
##
## A link held in memory is {id, name, carry_over}; `id` is "" for no link.

const CARRY_COINS: String = "coins"
const CARRY_SCORE: String = "score"
const CARRY_ITEMS: String = "items"
const CARRY_FLAGS: String = "flags"
const CARRY_COUNTERS: String = "counters"
# In the order the builder lists them.
const CARRY_KINDS: Array[String] = [
	CARRY_COINS, CARRY_SCORE, CARRY_ITEMS, CARRY_FLAGS, CARRY_COUNTERS
]

# Why a journey cannot be picked as the earlier part (can_continue_from).
const REFUSED_LOCKED: String = "locked"
const REFUSED_NO_ID: String = "no_id"
const REFUSED_ITSELF: String = "itself"
const REFUSED_RENDITION: String = "rendition"

# ── The link ─────────────────────────────────────────────────────────────────


static func no_link() -> Dictionary:
	return {"id": "", "name": "", "carry_over": []}


# Reads a journey.json's link. Unknown carry-over kinds are dropped, and a link with no id is no link.
static func parse_link(journey_data: Dictionary) -> Dictionary:
	var raw: Variant = journey_data.get("ContinuesFrom", {})
	if not (raw is Dictionary):
		return no_link()
	var earlier_id: String = str((raw as Dictionary).get("JourneyId", "")).strip_edges()
	if earlier_id == "":
		return no_link()
	return {
		"id": earlier_id,
		"name": str((raw as Dictionary).get("Name", "")),
		"carry_over": known_kinds(journey_data.get("CarryOver", [])),
	}


# The carry-over kinds in `raw` that exist, once each, in the builder's order.
static func known_kinds(raw: Variant) -> Array:
	var kinds: Array = []
	if not (raw is Array):
		return kinds
	for kind: String in CARRY_KINDS:
		if (raw as Array).has(kind):
			kinds.append(kind)
	return kinds


# Writes a link into a journey.json dict, in place. A journey that continues nothing gets neither key,
# so it saves exactly as it did before sequels existed.
static func write_link(journey_data: Dictionary, link: Dictionary) -> void:
	journey_data.erase("ContinuesFrom")
	journey_data.erase("CarryOver")
	if not has_link(link):
		return
	journey_data["ContinuesFrom"] = {
		"JourneyId": str(link.get("id", "")), "Name": str(link.get("name", ""))
	}
	journey_data["CarryOver"] = known_kinds(link.get("carry_over", []))


static func has_link(link: Dictionary) -> bool:
	return str(link.get("id", "")).strip_edges() != ""


static func carries(link: Dictionary, kind: String) -> bool:
	return has_link(link) and (link.get("carry_over", []) as Array).has(kind)


# A link with one carry-over kind switched on or off; the original is left as it was.
static func with_kind(link: Dictionary, kind: String, carried: bool) -> Dictionary:
	var kinds: Array = (link.get("carry_over", []) as Array).duplicate()
	if carried and not kinds.has(kind):
		kinds.append(kind)
	elif not carried:
		kinds.erase(kind)
	var changed: Dictionary = link.duplicate(true)
	changed["carry_over"] = known_kinds(kinds)
	return changed


# ── Which journeys can be continued ──────────────────────────────────────────


# Whether `candidate` can be picked as the earlier part of the journey whose id is `own_id`.
# `candidate` is {journey_id, locked, is_rendition}. Returns {ok, refused}.
#
# A locked journey cannot be continued: its author asked for it not to be built on. Like the edit-lock
# this is a gate in the builder, a request the app honours, not protection.
static func can_continue_from(candidate: Dictionary, own_id: String) -> Dictionary:
	var candidate_id: String = str(candidate.get("journey_id", "")).strip_edges()
	if bool(candidate.get("is_rendition", false)):
		return {"ok": false, "refused": REFUSED_RENDITION}
	if candidate_id == "":
		return {"ok": false, "refused": REFUSED_NO_ID}
	if own_id != "" and candidate_id == own_id:
		return {"ok": false, "refused": REFUSED_ITSELF}
	if bool(candidate.get("locked", false)):
		return {"ok": false, "refused": REFUSED_LOCKED}
	return {"ok": true, "refused": ""}


# ── Finding the other part ───────────────────────────────────────────────────


# The installed journey a link points at, from the catalogue's journeys (each with "journey_id"), or {}
# when it is not installed.
static func earlier_part(link: Dictionary, journeys: Array) -> Dictionary:
	if not has_link(link):
		return {}
	for journey: Variant in journeys:
		if (
			journey is Dictionary
			and str((journey as Dictionary).get("journey_id", "")) == link["id"]
		):
			return journey
	return {}


# The installed journeys that continue the journey `journey_id` (each has a "sequel_link").
static func sequels_of(journey_id: String, journeys: Array) -> Array:
	var sequels: Array = []
	if journey_id.strip_edges() == "":
		return sequels
	for journey: Variant in journeys:
		if not (journey is Dictionary):
			continue
		var link: Dictionary = (journey as Dictionary).get("sequel_link", {})
		if str(link.get("id", "")) == journey_id:
			sequels.append(journey)
	return sequels


# ── What a continued run starts with ─────────────────────────────────────────

# Every custom item's id starts with this (JourneyData.new_item_id); a built-in item's does not.
const CUSTOM_ITEM_ID_PREFIX: String = "itm_"


# The state a run of the sequel starts in when it continues from a finished run of the earlier
# journey: {coins, score, inventory, flags, counters}. GameLoop gives it to the run before its first node
# loads. The score is the points only; the earlier journey's stroke counts stay with that journey.
#
# `finished_run` is the earlier journey's record of the player's last finished run. `link` is the
# sequel's link, and `sequel` the sequel as it is played (its "flags", "counters" and "items").
# Only what the link's author ticked is taken; a kind left unticked is absent, so the run starts at the
# sequel's own value for it. Flags and counters arrive by name, and only those the sequel declares. A
# custom item arrives only when the sequel defines an item with the same id; a built-in item always does.
static func carried_start(
	finished_run: Dictionary, link: Dictionary, sequel: Dictionary
) -> Dictionary:
	var start: Dictionary = {"flags": [], "counters": {}, "inventory": []}
	if carries(link, CARRY_COINS):
		start["coins"] = int(finished_run.get("coins", 0))
	if carries(link, CARRY_SCORE):
		start["score"] = int(finished_run.get("score", 0))
	if carries(link, CARRY_FLAGS):
		var declared_flags: Array = names_in(sequel.get("flags", []))
		for flag: Variant in _as_array(finished_run.get("flags", [])):
			if declared_flags.has(str(flag)):
				(start["flags"] as Array).append(str(flag))
	if carries(link, CARRY_COUNTERS):
		var declared_counters: Array = names_in(sequel.get("counters", []))
		var finished_counters: Variant = finished_run.get("counters", {})
		if finished_counters is Dictionary:
			for counter: Variant in finished_counters:
				if declared_counters.has(str(counter)):
					start["counters"][str(counter)] = int(
						(finished_counters as Dictionary)[counter]
					)
	if carries(link, CARRY_ITEMS):
		var sequel_item_ids: Array = names_in(sequel.get("items", []), "id")
		for owned: Variant in _as_array(finished_run.get("inventory", [])):
			if not (owned is Dictionary):
				continue
			var item_id: String = str((owned as Dictionary).get("id", ""))
			if item_id == "":
				continue
			if not item_id.begins_with(CUSTOM_ITEM_ID_PREFIX) or sequel_item_ids.has(item_id):
				(start["inventory"] as Array).append(owned)
	return start


# The `key` of every definition in a list: the names of declared flags or counters, the ids of items.
static func names_in(definitions: Variant, key: String = "name") -> Array:
	var names: Array = []
	for definition: Variant in _as_array(definitions):
		if definition is Dictionary and str((definition as Dictionary).get(key, "")) != "":
			names.append(str((definition as Dictionary).get(key, "")))
	return names


static func _as_array(value: Variant) -> Array:
	return value if value is Array else []


# ── The builder's picker ─────────────────────────────────────────────────────


# The earlier journey's own flags, counters and custom items, in the shapes the builder holds them:
# {flags, counters, items}. An item's picture is a path into the earlier journey's folder; the sequel's
# save copies the file. `candidate` is one of list_candidates' entries. Everything is empty for a locked
# journey: what cannot be continued cannot be copied from either.
static func declarations_of(candidate: Dictionary) -> Dictionary:
	var nothing: Dictionary = {"flags": [], "counters": [], "items": []}
	if not bool(can_continue_from(candidate, "")["ok"]):
		return nothing
	var folder: String = str(candidate.get("folder", ""))
	var journey_data: Dictionary = JourneyScanner._read_raw_json(folder)
	if journey_data.is_empty():
		return nothing
	return {
		"flags": JourneyData.parse_flag_defs(_as_array(journey_data.get("Flags", []))),
		"counters": JourneyData.counter_defs_from_disk(journey_data),
		"items": JourneyScanner._journey_items_resolved(journey_data, folder),
	}


# Every journey folder in `journeys_dir` as {journey_id, folder, folder_name, name, locked,
# is_rendition}, by name. Reads
# each journey.json once; the builder calls it when the picker is first shown.
static func list_candidates(journeys_dir: String) -> Array:
	var candidates: Array = []
	for folder_name: String in DirAccess.get_directories_at(journeys_dir):
		if folder_name.begins_with("."):
			continue  # a staging folder left by an interrupted save or import
		var journey_data: Dictionary = JourneyScanner._read_raw_json(
			journeys_dir.path_join(folder_name)
		)
		if journey_data.is_empty():
			continue
		(
			candidates
			. append(
				{
					"journey_id": str(journey_data.get("JourneyId", "")),
					"folder": journeys_dir.path_join(folder_name),
					"folder_name": folder_name,
					"name": str(journey_data.get("Name", folder_name)),
					"locked": bool(journey_data.get("Locked", false)),
					"is_rendition": JourneyRendition.is_rendition(journey_data),
				}
			)
		)
	candidates.sort_custom(
		func(first: Dictionary, second: Dictionary) -> bool:
			return str(first["name"]).naturalnocasecmp_to(str(second["name"])) < 0
	)
	return candidates
