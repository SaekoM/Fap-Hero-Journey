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
##   "ContinuesFrom": {"JourneyId": String, "Name": String, "GoStraightOn"?: true,
##                     "StartsFrom"?: [{"Ending": String, "EndingTitle": String, "Start": String}],
##                     "DoesNotFollow"?: [{"Ending": String, "EndingTitle": String}],
##                     "OtherEndings"?: {"Stop": true} or {"Start": String}}
##   "CarryOver":     [String]   from CARRY_KINDS
## GoStraightOn: a player who finishes the earlier journey goes straight into this one, as into a next node,
## with no end screen between (GameLoop._go_straight_into), rather than being offered ▶ CONTINUE TO there.
## Absent = false.
## StartsFrom: where a continued run begins, per ending of the earlier journey. `Ending` is a node id of
## the earlier journey, `Start` one of this journey's; an ending with no row goes by OtherEndings. Absent
## when no row is set. `EndingTitle` is kept only to show the row while the earlier journey is not
## installed. See SERIES_DESIGN.md section 3.
## DoesNotFollow: the earlier journey's endings this journey doesn't continue from. A run of the earlier
## journey that ended on one is not offered this journey, and does not go straight on into it. An ending is
## in StartsFrom or in DoesNotFollow, never in both. Absent when there is none.
## OtherEndings: what every ending with no row in either list does: doesn't continue ("Stop"), or starts at
## a node of this journey ("Start"). Absent = START, so a sequel saved before it continues from every
## ending, as it always did. See SERIES_DESIGN.md section 3.8.
## A row of either list may also say "OpenChoice": true, when its ending is a fork's open choice.
##
## A link held in memory is {id, name, carry_over, straight_on, starts_from, does_not_follow,
## other_endings}; `id` is "" for no link, `starts_from` is [{ending, ending_title, open_choice, start}],
## `does_not_follow` is [{ending, ending_title, open_choice}] and `other_endings` is {stop, start}.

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
	return {
		"id": "",
		"name": "",
		"carry_over": [],
		"straight_on": false,
		"starts_from": [],
		"does_not_follow": [],
		"other_endings": every_other_ending_at_start(),
	}


# What every ending with no row of its own does when the author has said nothing: it starts at START.
static func every_other_ending_at_start() -> Dictionary:
	return {"stop": false, "start": ""}


# Reads a journey.json's link. Unknown carry-over kinds are dropped, and a link with no id is no link.
static func parse_link(journey_data: Dictionary) -> Dictionary:
	var raw: Variant = journey_data.get("ContinuesFrom", {})
	if not (raw is Dictionary):
		return no_link()
	var earlier_id: String = str((raw as Dictionary).get("JourneyId", "")).strip_edges()
	if earlier_id == "":
		return no_link()
	var start_rows: Array = _start_rows_from_disk((raw as Dictionary).get("StartsFrom", []))
	return {
		"id": earlier_id,
		"name": str((raw as Dictionary).get("Name", "")),
		"carry_over": known_kinds(journey_data.get("CarryOver", [])),
		"straight_on": bool((raw as Dictionary).get("GoStraightOn", false)),
		"starts_from": start_rows,
		"does_not_follow":
		_not_followed_from_disk((raw as Dictionary).get("DoesNotFollow", []), start_rows),
		"other_endings": _other_endings_from_disk((raw as Dictionary).get("OtherEndings", {})),
	}


# The StartsFrom rows of a journey.json as the link holds them. A row naming no ending or no start is
# dropped (START needs no row), and an ending named twice keeps its first row.
static func _start_rows_from_disk(raw: Variant) -> Array:
	var rows: Array = []
	var endings_seen: Dictionary = {}
	for entry: Variant in _as_array(raw):
		if not (entry is Dictionary):
			continue
		var ending: String = str((entry as Dictionary).get("Ending", "")).strip_edges()
		var start: String = str((entry as Dictionary).get("Start", "")).strip_edges()
		if ending == "" or start == "" or endings_seen.has(ending):
			continue
		endings_seen[ending] = true
		(
			rows
			. append(
				{
					"ending": ending,
					"ending_title": str((entry as Dictionary).get("EndingTitle", "")),
					"open_choice": bool((entry as Dictionary).get("OpenChoice", false)),
					"start": start,
				}
			)
		)
	return rows


# The DoesNotFollow rows of a journey.json as the link holds them. A row naming no ending is dropped, and
# an ending named twice keeps its first row. An ending one of `start_rows` already names is dropped too:
# an ending is in one list at most, and a file that names it in both (only a hand-edited one can) starts
# there, as a build from before this list would.
static func _not_followed_from_disk(raw: Variant, start_rows: Array) -> Array:
	var rows: Array = []
	var endings_seen: Dictionary = {}
	for row: Dictionary in start_rows:
		endings_seen[str(row["ending"])] = true
	for entry: Variant in _as_array(raw):
		if not (entry is Dictionary):
			continue
		var ending: String = str((entry as Dictionary).get("Ending", "")).strip_edges()
		if ending == "" or endings_seen.has(ending):
			continue
		endings_seen[ending] = true
		rows.append(
			_not_followed_row(
				ending,
				str((entry as Dictionary).get("EndingTitle", "")),
				bool((entry as Dictionary).get("OpenChoice", false))
			)
		)
	return rows


# The OtherEndings of a journey.json as the link holds them: {stop, start}. Anything else, or nothing,
# is START.
static func _other_endings_from_disk(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return every_other_ending_at_start()
	if bool((raw as Dictionary).get("Stop", false)):
		return {"stop": true, "start": ""}
	return {"stop": false, "start": str((raw as Dictionary).get("Start", "")).strip_edges()}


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
	# Written only when set, so a sequel without it saves as it did before the choice existed.
	if goes_straight_on(link):
		(journey_data["ContinuesFrom"] as Dictionary)["GoStraightOn"] = true
	# The same: written only when the author has set a row.
	var start_rows: Array = []
	for row: Dictionary in start_rows_of(link):
		var on_disk: Dictionary = {
			"Ending": row["ending"], "EndingTitle": row["ending_title"], "Start": row["start"]
		}
		if bool(row.get("open_choice", false)):
			on_disk["OpenChoice"] = true  # written only when set
		start_rows.append(on_disk)
	if not start_rows.is_empty():
		(journey_data["ContinuesFrom"] as Dictionary)["StartsFrom"] = start_rows
	# Which endings it doesn't continue from, and what every other ending does: the same, written only
	# when set, so a sequel that continues from every ending at START saves as it did before.
	var not_followed_rows: Array = []
	for row: Dictionary in endings_not_followed(link):
		var not_followed_on_disk: Dictionary = {
			"Ending": row["ending"], "EndingTitle": row["ending_title"]
		}
		if bool(row.get("open_choice", false)):
			not_followed_on_disk["OpenChoice"] = true  # written only when set
		not_followed_rows.append(not_followed_on_disk)
	if not not_followed_rows.is_empty():
		(journey_data["ContinuesFrom"] as Dictionary)["DoesNotFollow"] = not_followed_rows
	var other_endings: Dictionary = other_endings_of(link)
	if bool(other_endings["stop"]):
		(journey_data["ContinuesFrom"] as Dictionary)["OtherEndings"] = {"Stop": true}
	elif str(other_endings["start"]) != "":
		(journey_data["ContinuesFrom"] as Dictionary)["OtherEndings"] = {
			"Start": str(other_endings["start"])
		}
	journey_data["CarryOver"] = known_kinds(link.get("carry_over", []))


static func has_link(link: Dictionary) -> bool:
	return str(link.get("id", "")).strip_edges() != ""


static func carries(link: Dictionary, kind: String) -> bool:
	return has_link(link) and (link.get("carry_over", []) as Array).has(kind)


# Whether a player who finishes the earlier journey goes straight into this one.
static func goes_straight_on(link: Dictionary) -> bool:
	return has_link(link) and bool(link.get("straight_on", false))


# A link with going straight on switched on or off; the original is left as it was.
static func with_straight_on(link: Dictionary, straight_on: bool) -> Dictionary:
	var changed: Dictionary = link.duplicate(true)
	changed["straight_on"] = straight_on
	return changed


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


# ── Where a continued run starts ─────────────────────────────────────────────


# The link's STARTS FROM rows, [{ending, ending_title, open_choice, start}]; none for no link.
static func start_rows_of(link: Dictionary) -> Array:
	if not has_link(link):
		return []
	return _as_array(link.get("starts_from", []))


# The node of this journey a run continued from the earlier journey's `ending` starts at, as the author
# set it; "" for START (no row).
static func start_for_ending(link: Dictionary, ending: String) -> String:
	for row: Dictionary in start_rows_of(link):
		if str(row["ending"]) == ending:
			return str(row["start"])
	return ""


# A link whose run, continued from `ending`, starts at the node `start`; "" for START, which removes the
# ending's row. A row already set keeps its place in the list. The ending is taken out of DoesNotFollow
# either way: it is in one list at most. The original is left as it was.
# `ending_title` is the ending node's own name and `open_choice` whether it is a fork's open choice: the
# row is worded from the two when it is shown (ending_label), in the language of whoever reads it.
static func with_start(
	link: Dictionary, ending: String, ending_title: String, start: String, open_choice: bool = false
) -> Dictionary:
	var changed: Dictionary = link.duplicate(true)
	var rows: Array = start_rows_of(changed).duplicate(true)
	var at: int = _row_of_ending(rows, ending)
	if start == "":
		if at >= 0:
			rows.remove_at(at)
	elif at >= 0:
		rows[at] = _start_row(ending, ending_title, open_choice, start)
	else:
		rows.append(_start_row(ending, ending_title, open_choice, start))
	changed["starts_from"] = rows
	changed["does_not_follow"] = _without_ending(endings_not_followed(changed), ending)
	return changed


static func _start_row(
	ending: String, ending_title: String, open_choice: bool, start: String
) -> Dictionary:
	return {
		"ending": ending, "ending_title": ending_title, "open_choice": open_choice, "start": start
	}


static func _not_followed_row(
	ending: String, ending_title: String, open_choice: bool
) -> Dictionary:
	return {"ending": ending, "ending_title": ending_title, "open_choice": open_choice}


# Where `ending`'s row is in `rows` (of either list), or -1.
static func _row_of_ending(rows: Array, ending: String) -> int:
	for index: int in rows.size():
		if str((rows[index] as Dictionary)["ending"]) == ending:
			return index
	return -1


# A copy of `rows` (of either list) without `ending`'s row.
static func _without_ending(rows: Array, ending: String) -> Array:
	var kept: Array = []
	for row: Dictionary in rows:
		if str(row["ending"]) != ending:
			kept.append(row.duplicate(true))
	return kept


# The nodes of this journey a continued run can begin at besides START, as the link names them: each
# STARTS FROM row's node, then every other ending's, once each. Whether each is still a node of the journey
# is for the caller to check.
static func continued_start_nodes(link: Dictionary) -> Array:
	var starts: Array = []
	for row: Dictionary in start_rows_of(link):
		if not starts.has(str(row["start"])):
			starts.append(str(row["start"]))
	var other_start: String = str(other_endings_of(link)["start"])
	if other_start != "" and not starts.has(other_start):
		starts.append(other_start)
	return starts


# Whether a continued run of the journey `graph` ({start, nodes}) can begin at a node its START does not
# lead to: a STARTS FROM node (or every other ending's), still in the graph, that only a continued run
# plays. Such a journey needs a build that knows STARTS FROM
# (JourneyData.JOURNEY_MIN_APP_VERSION_SEQUEL_STARTS).
static func begins_beyond_start(link: Dictionary, graph: Dictionary) -> bool:
	var nodes: Dictionary = graph.get("nodes", {})
	var from_start: Dictionary = JourneyGraph.journey_ids(graph, [])
	for start: String in continued_start_nodes(link):
		if nodes.has(start) and not from_start.has(start):
			return true
	return false


# ── Which endings it follows (SERIES_DESIGN.md section 3.8) ─────────────────


# The earlier journey's endings this journey doesn't continue from (DoesNotFollow), as
# [{ending, ending_title, open_choice}]; none for no link.
static func endings_not_followed(link: Dictionary) -> Array:
	if not has_link(link):
		return []
	return _as_array(link.get("does_not_follow", []))


# Whether the link names `ending` as one this journey doesn't continue from.
static func is_not_followed(link: Dictionary, ending: String) -> bool:
	return _row_of_ending(endings_not_followed(link), ending) >= 0


# What every ending with no row of its own does (OtherEndings): {stop, start}, `stop` true when this
# journey doesn't continue from those endings, else `start` the node a run continued from one begins at
# ("" for START). START for no link and for a link that says nothing, as before the choice existed.
static func other_endings_of(link: Dictionary) -> Dictionary:
	var other: Variant = link.get("other_endings", {}) if has_link(link) else {}
	if not (other is Dictionary):
		return every_other_ending_at_start()
	var stop: bool = bool((other as Dictionary).get("stop", false))
	return {"stop": stop, "start": "" if stop else str((other as Dictionary).get("start", ""))}


# A link that doesn't continue from the earlier journey's `ending`. Its STARTS FROM row, if it had one, is
# removed (an ending is in one list at most); a DoesNotFollow row already set keeps its place. The original
# is left as it was. `ending_title` and `open_choice` as for with_start.
static func with_stop(
	link: Dictionary, ending: String, ending_title: String, open_choice: bool = false
) -> Dictionary:
	var changed: Dictionary = link.duplicate(true)
	changed["starts_from"] = _without_ending(start_rows_of(changed), ending)
	var rows: Array = endings_not_followed(changed).duplicate(true)
	var at: int = _row_of_ending(rows, ending)
	if at >= 0:
		rows[at] = _not_followed_row(ending, ending_title, open_choice)
	else:
		rows.append(_not_followed_row(ending, ending_title, open_choice))
	changed["does_not_follow"] = rows
	return changed


# A link whose every other ending doesn't continue (`stop`), or starts at the node `start` ("" for START).
# The original is left as it was.
static func with_other_endings(link: Dictionary, stop: bool, start: String = "") -> Dictionary:
	var changed: Dictionary = link.duplicate(true)
	changed["other_endings"] = {"stop": stop, "start": "" if stop else start}
	return changed


# Whether the link leaves any ending out: a DoesNotFollow row, or every other ending set to doesn't
# continue. Such a sequel needs a build that knows it (JourneyData.JOURNEY_MIN_APP_VERSION_SEQUEL_STOPS):
# an older one would continue from every ending.
static func leaves_out_endings(link: Dictionary) -> bool:
	return not endings_not_followed(link).is_empty() or bool(other_endings_of(link)["stop"])


# Whether the link follows no ending at all: every other ending doesn't continue and no STARTS FROM row
# names an ending. Players can then only start the journey with ▶ PLAY.
static func follows_no_ending(link: Dictionary) -> bool:
	return (
		has_link(link) and bool(other_endings_of(link)["stop"]) and start_rows_of(link).is_empty()
	)


# Whether this journey continues from `finished_run`, the earlier journey's record of a finished run
# ({reached_node, reached_title, ...}, see finished_on). SERIES_DESIGN.md section 3.8.1: the row for the
# ending the run reached decides (a STARTS FROM row: yes; a DoesNotFollow row: no), found by the node's id
# and else by the ending's title exactly as start_node_for_run finds it (_row_deciding); with no row, every
# other ending decides. A run that recorded no ending goes by every other ending. `earlier` as for
# start_node_for_run. False for no link.
static func follows(link: Dictionary, finished_run: Dictionary, earlier: Dictionary = {}) -> bool:
	if not has_link(link):
		return false
	var deciding: Dictionary = _row_deciding(link, finished_run, earlier)
	if not deciding.is_empty():
		return not bool(deciding["stop"])
	return not bool(other_endings_of(link)["stop"])


# The finished run a continued run of this journey takes over: `finished_run` itself when the journey
# follows its ending (follows), else {}, which starts an ordinary fresh run with nothing carried over.
static func run_to_continue_from(
	link: Dictionary, finished_run: Dictionary, earlier: Dictionary = {}
) -> Dictionary:
	if finished_run.is_empty() or not follows(link, finished_run, earlier):
		return {}
	return finished_run


# The record of a finished run that ▶ TEST AS CONTINUED stands in for the earlier journey's: the builder's
# test seeds, in the shape carried_start reads, so the test starts with exactly what a real continued run
# would be given from them (only the kinds the link ticks, only what the sequel declares).
static func finished_run_from_seeds(
	score: int, coins: int, flags: Array, item_ids: Array, counters: Dictionary
) -> Dictionary:
	var inventory: Array = []
	for item_id: Variant in item_ids:
		inventory.append({"id": str(item_id)})
	return {
		"score": score,
		"coins": coins,
		"flags": flags.duplicate(),
		"counters": counters.duplicate(),
		"inventory": inventory,
	}


# What an ending is called where it is shown: its node's name, and for a fork's open choice that it is one.
# `choice_names` are the names of the fork's choices that end the run (endings_of): shown after the fork's
# name, so two forks, or two choices, with no video can be told apart.
static func ending_label(title: String, open_choice: bool, choice_names: Array = []) -> String:
	if open_choice and not choice_names.is_empty():
		return "%s → %s" % [title, " / ".join(PackedStringArray(choice_names))]
	if open_choice:
		return TranslationServer.translate("%s (an open choice)") % title
	return title


# What `ending` (one of endings_of) is called where it is shown.
static func label_of_ending(ending: Dictionary) -> String:
	return ending_label(
		str(ending.get("title", "")),
		bool(ending.get("open_choice", false)),
		_as_array(ending.get("choice_names", []))
	)


# What a STARTS FROM row's ending is called where it is shown.
static func row_label(row: Dictionary) -> String:
	return ending_label(str(row.get("ending_title", "")), bool(row.get("open_choice", false)))


# The STARTS FROM rows whose node is no longer one of this journey's `nodes`: runs continued from those
# endings start at START (start_node_for), which the builder warns the author about at save.
static func rows_without_their_start(link: Dictionary, nodes: Dictionary) -> Array:
	return start_rows_of(link).filter(
		func(row: Dictionary) -> bool: return not nodes.has(str(row["start"]))
	)


# Where a run of this journey starts when it continues from a finished run of the earlier journey that
# ended on `reached_node`: the row's node, or "" for START, also when the row's node is no longer one of
# this journey's `nodes` or the finished run recorded no ending.
static func start_node_for(link: Dictionary, reached_node: String, nodes: Dictionary) -> String:
	if reached_node == "":
		return ""
	var start: String = start_for_ending(link, reached_node)
	return start if nodes.has(start) else ""


# Where a run of this journey starts when it continues from `finished_run`, the earlier journey's record
# of a finished run ({reached_node, reached_title, ...}, see finished_on): the node of the row for the
# ending the run reached, found by the node's id and else by the ending's title (_row_deciding); with no
# row, every other ending's node. "" for START, also when that node is no longer one of this journey's
# `nodes`, and for an ending this journey doesn't continue from (callers ask follows first).
# `earlier` is the earlier journey as it is installed now ({start, nodes, minigames, sequel_link}), or {}
# when it isn't installed: the title is only trusted when it can be checked against it.
static func start_node_for_run(
	link: Dictionary, finished_run: Dictionary, nodes: Dictionary, earlier: Dictionary = {}
) -> String:
	var deciding: Dictionary = _row_deciding(link, finished_run, earlier)
	var start: String = ""
	if deciding.is_empty():
		start = str(other_endings_of(link)["start"])
	else:
		start = str(deciding["start"])
	return start if nodes.has(start) else ""


# The row that decides how a run continued from `finished_run` begins, as {stop, start}: the STARTS FROM
# row ({stop: false, start}) or the DoesNotFollow row ({stop: true, start: ""}) that names the ending the
# run reached, else the one row of either list with that ending's title (_row_by_title). {} when no row
# decides, and every other ending does; always for a run that recorded no ending. follows and
# start_node_for_run both go by it, so the two can never disagree.
static func _row_deciding(
	link: Dictionary, finished_run: Dictionary, earlier: Dictionary
) -> Dictionary:
	var reached_node: String = str(finished_run.get("reached_node", ""))
	if reached_node == "":
		return {}
	for row: Dictionary in start_rows_of(link):
		if str(row["ending"]) == reached_node:
			return {"stop": false, "start": str(row["start"])}
	if is_not_followed(link, reached_node):
		return {"stop": true, "start": ""}
	return _row_by_title(link, reached_node, str(finished_run.get("reached_title", "")), earlier)


# As _row_deciding, for the one row of either list whose ending has the title `reached_title`, for a
# finished run whose node no row names; {} when there is none, or it can't be told. The earlier journey's
# ending node was re-made since the row was picked, or since the run was finished: its id changed, its
# name did not.
#
# A title is weaker than an id, so it is only used when it can't mislead:
# - the run or the row is from another revision (its node is not in the earlier journey as installed). A
#   run and a row that both name nodes of the installed journey are two different endings, whatever
#   they are called;
# - one row at most, of both lists together, has that title, and so does one ending at most of the
#   earlier journey as installed.
static func _row_by_title(
	link: Dictionary, reached_node: String, reached_title: String, earlier: Dictionary
) -> Dictionary:
	if reached_title == "" or earlier.is_empty():
		return {}
	var earlier_nodes: Dictionary = earlier.get("nodes", {})
	var endings_so_called: Array = endings_of(earlier).filter(
		func(ending: Dictionary) -> bool: return str(ending["title"]) == reached_title
	)
	if endings_so_called.size() > 1:
		return {}
	var run_is_of_this_revision: bool = earlier_nodes.has(reached_node)
	var is_so_called: Callable = func(row: Dictionary) -> bool:
		return (
			str(row["ending_title"]) == reached_title
			and not (run_is_of_this_revision and earlier_nodes.has(str(row["ending"])))
		)
	var rows_so_called: Array = []
	for row: Dictionary in start_rows_of(link).filter(is_so_called):
		rows_so_called.append({"stop": false, "start": str(row["start"])})
	for _not_followed: Dictionary in endings_not_followed(link).filter(is_so_called):
		rows_so_called.append({"stop": true, "start": ""})
	return rows_so_called[0] if rows_so_called.size() == 1 else {}


# The earlier journey's endings: where a finished run of it can stop, which is what it records as its
# `reached_node`. `journey` is the earlier journey as JourneyScanner.parse_graph reads it ({start, nodes,
# minigames, sequel_link}). An ending is a node the journey reaches, from its START or from its own STARTS
# FROM nodes (and every other ending's) when it is a sequel too, that has no way on, or a fork with an open
# choice, which ends the run when picked. Aftercare is left out by the same rule: nothing on the journey's
# own way leads into it. Returns [{id, title, open_choice, choice_names}] in the graph's order; `title` is
# the node's own name, and `choice_names` a fork's choices that end the run (label_of_ending words the two
# for showing; only `title` is matched against a finished run's).
static func endings_of(journey: Dictionary) -> Array:
	var endings: Array = []
	var nodes: Dictionary = journey.get("nodes", {})
	var start: String = str(journey.get("start", ""))
	if not nodes.has(start):
		return endings
	var own_starts: Array = continued_start_nodes(journey.get("sequel_link", {}))
	var reached: Dictionary = JourneyGraph.journey_ids(journey, own_starts)
	for id: String in nodes:
		if not reached.has(id):
			continue
		var out: Array = _as_array((nodes[id] as Dictionary).get("out", []))
		var is_fork: bool = str((nodes[id] as Dictionary).get("type", "")) == JourneyGraph.FORK_TYPE
		# A fork moves along the choice picked; any other node along its first edge (GameState.Advance).
		var ends_here: bool = false
		if is_fork:
			ends_here = (
				out.is_empty() or out.any(func(edge: Variant) -> bool: return _leads_nowhere(edge))
			)
		else:
			ends_here = out.is_empty() or _leads_nowhere(out[0])
		if not ends_here:
			continue
		var title: String = JourneyData.graph_node_label(
			nodes, id, _as_array(journey.get("minigames", []))
		)
		(
			endings
			. append(
				{
					"id": id,
					"title": title,
					"open_choice": is_fork,
					"choice_names": _names_of_choices_that_end_the_run(out) if is_fork else [],
				}
			)
		)
	return endings


# The names of a fork's choices that are connected to nothing, in their order: each choice's own name, or
# "Choice <n>" as the builder's audit calls an unnamed one.
static func _names_of_choices_that_end_the_run(out: Array) -> Array:
	var names: Array = []
	for index: int in out.size():
		if not _leads_nowhere(out[index]):
			continue
		var name: String = ""
		if out[index] is Dictionary:
			name = str((out[index] as Dictionary).get("name", "")).strip_edges()
		names.append(name if name != "" else "Choice %d" % (index + 1))
	return names


# What a finished run of `journey` records about where it ended, beside what it carries over:
# {reached_node, reached_title, reached_choice, journey_revision}. `journey` is the journey as played
# ({nodes, minigames, release}); `reached_node` the node the run ended on ("" when it recorded none);
# `reached_choice` which of a fork's choices ended it, when it ended on one that leads nowhere, else -1
# (nothing reads it yet: kept so a sequel can one day start per choice).
#
# A sequel's STARTS FROM names the ending by `reached_node`, the node's id. The title and the revision are
# kept so a record can still be told apart, and matched, once that journey is changed: an id alone says
# nothing when the node behind it is gone. The title is the node's label, in no language's wording, and
# only for a node its author named: "(unnamed)" is what every unnamed node is called, so it tells none
# apart and is not recorded.
static func finished_on(
	journey: Dictionary, reached_node: String, reached_choice: int = -1
) -> Dictionary:
	var nodes: Dictionary = journey.get("nodes", {})
	var minigames: Array = _as_array(journey.get("minigames", []))
	var title: String = ""
	if JourneyData.graph_node_own_name(nodes, reached_node, minigames) != "":
		title = JourneyData.graph_node_label(nodes, reached_node, minigames)
	var release: Variant = journey.get("release", {})
	return {
		"reached_node": reached_node,
		"reached_title": title,
		"reached_choice": reached_choice,
		"journey_revision":
		int((release as Dictionary).get("revision", 0)) if release is Dictionary else 0,
	}


static func _leads_nowhere(edge: Variant) -> bool:
	return JourneyGraph.edge_leads_nowhere(edge)


# ── A fork choice only for players who have the sequel (SERIES_DESIGN.md section 3.9) ──
#
# The earlier part never names a sequel. A choice the author ticks ONLY WITH A SEQUEL THAT CONTINUES FROM
# HERE asks "does anything installed continue from the ending this choice leads to", and the sequels' own
# files answer it (follows). A choice's keys, each written only when it is not its default:
#   "needs_sequel": true           offered only when an installed sequel continues from its ending
#   "locked_without_sequel": true  without one it shows locked, with a line; absent = hidden
#   "locked_line": String          that line; absent = LOCKED_LINE_DEFAULT

const NEEDS_SEQUEL_KEY: String = "needs_sequel"
const LOCKED_WITHOUT_SEQUEL_KEY: String = "locked_without_sequel"
const LOCKED_LINE_KEY: String = "locked_line"
# What a locked choice says when its author wrote nothing.
const LOCKED_LINE_DEFAULT: String = "Continues in a part you don't have"
# Set only on the player's map's own copy of the graph (map_without_missing_choices): this choice shows
# locked there. Never saved.
const LOCKED_ON_MAP_KEY: String = "locked_on_map"


# The node a run ends on when it takes `edge`, a choice of the fork `fork_id`, when taking it ends the run:
# the fork itself for a choice connected to nothing (a finished run then records the fork as its
# reached_node), or the node the choice leads straight to when that node has no way on (a hand-off card).
# "" when the choice leads on.
static func ending_of_choice(fork_id: String, edge: Variant, nodes: Dictionary) -> String:
	if _leads_nowhere(edge):
		return fork_id
	var target_id: String = str((edge as Dictionary).get("to", ""))
	return target_id if _has_no_way_on(nodes.get(target_id)) else ""


# Whether taking `edge`, a fork's choice, ends the run (ending_of_choice).
static func choice_ends_the_run(edge: Variant, nodes: Dictionary) -> bool:
	return (
		_leads_nowhere(edge) or _has_no_way_on(nodes.get(str((edge as Dictionary).get("to", ""))))
	)


# Whether `node` is a node a run stops at: not a fork, and nothing after it. As endings_of reads a node that
# is not a fork: it moves along its first edge only.
static func _has_no_way_on(node: Variant) -> bool:
	if not (node is Dictionary):
		return false  # a choice into a node that is gone: the save refuses it before this matters
	if str((node as Dictionary).get("type", "")) == JourneyGraph.FORK_TYPE:
		return false
	var out: Array = _as_array((node as Dictionary).get("out", []))
	return out.is_empty() or _leads_nowhere(out[0])


# Whether the author may tick ONLY WITH A SEQUEL THAT CONTINUES FROM HERE on `edge`, a choice of the fork
# whose data is `fork_data`. Only on a player-choice fork: a random, conditional or sacrifice fork resolves
# by rules a hidden choice would have to be masked from. And only on a choice that ends the run, so the
# ending it stands for is never a guess.
static func choice_can_need_sequel(fork_data: Dictionary, edge: Variant, nodes: Dictionary) -> bool:
	if not (edge is Dictionary) or str(fork_data.get("resolution", "choice")) != "choice":
		return false
	return choice_ends_the_run(edge, nodes)


# Whether `edge` is ticked and may be (choice_can_need_sequel). A tick left on a choice that can no longer
# have it (its fork became random, or the choice was connected onward) counts for nothing, and the save drops
# it.
static func choice_needs_sequel(fork_data: Dictionary, edge: Variant, nodes: Dictionary) -> bool:
	return (
		edge is Dictionary
		and bool((edge as Dictionary).get(NEEDS_SEQUEL_KEY, false))
		and choice_can_need_sequel(fork_data, edge, nodes)
	)


# Whether a ticked choice shows locked to a player without the sequel, rather than not at all.
static func locked_without_sequel(edge: Dictionary) -> bool:
	return bool(edge.get(LOCKED_WITHOUT_SEQUEL_KEY, false))


# The line the author wrote for a locked choice; "" when they wrote none (the screen shows
# LOCKED_LINE_DEFAULT, in the player's language).
static func locked_line(edge: Dictionary) -> String:
	return str(edge.get(LOCKED_LINE_KEY, "")).strip_edges()


# The keys a fork choice is saved with for its tick, each only when it is not its default: none for a
# choice that is not ticked or can't be, so every other choice saves byte for byte as before. `edge` is the
# choice as the builder holds it, `fork_data` its fork's data and `nodes` the journey's.
static func sequel_tick_on_disk(
	fork_data: Dictionary, edge: Dictionary, nodes: Dictionary
) -> Dictionary:
	var keys: Dictionary = {}
	if not choice_needs_sequel(fork_data, edge, nodes):
		return keys
	keys[NEEDS_SEQUEL_KEY] = true
	if locked_without_sequel(edge):
		keys[LOCKED_WITHOUT_SEQUEL_KEY] = true
		if locked_line(edge) != "":
			keys[LOCKED_LINE_KEY] = locked_line(edge)
	return keys


# The places in `out` (a fork's choices) of the choices that are ticked and may be.
static func choices_needing_sequel(fork_data: Dictionary, out: Array, nodes: Dictionary) -> Array:
	var ticked: Array = []
	for index: int in out.size():
		if choice_needs_sequel(fork_data, out[index], nodes):
			ticked.append(index)
	return ticked


# Whether every choice of a fork is ticked: a player without the sequel would have nothing to pick. The save
# refuses it.
static func every_choice_needs_sequel(fork_data: Dictionary, out: Array, nodes: Dictionary) -> bool:
	return not out.is_empty() and choices_needing_sequel(fork_data, out, nodes).size() == out.size()


# Whether the fork's ON AUTO-ADVANCE TIMEOUT choice is ticked. For a player without the sequel the timer
# never takes it (ForkScreen._is_selectable) and takes another choice at random; the save warns.
static func timeout_choice_needs_sequel(
	fork_data: Dictionary, out: Array, nodes: Dictionary
) -> bool:
	var timeout_index: int = int(fork_data.get("timeout_path", -1))
	return (
		timeout_index >= 0
		and timeout_index < out.size()
		and choice_needs_sequel(fork_data, out[timeout_index], nodes)
	)


# The ticked choices of `journey` a player can't take, because no installed sequel continues from the ending
# each one leads to: {fork id: [choice index, ...]}, with only the forks that have one. `journey` is the
# journey as played ({nodes, minigames, release, start, sequel_link}); `sequel_links` are the links of its
# installed sequels this app can play (SequelStart.playable_sequel_links), [] for none. Each choice's ending is
# put to every link as the finished run that ended there would be (finished_on, then follows), so a choice is
# offered exactly when taking it leads into a sequel. GameLoop asks once, as a run starts or resumes.
static func choices_missing_their_sequel(journey: Dictionary, sequel_links: Array) -> Dictionary:
	var missing: Dictionary = {}
	var nodes: Dictionary = journey.get("nodes", {})
	for fork_id: String in nodes:
		var fork: Dictionary = nodes[fork_id]
		if str(fork.get("type", "")) != JourneyGraph.FORK_TYPE:
			continue
		var fork_data: Dictionary = fork.get("data", {})
		var out: Array = _as_array(fork.get("out", []))
		for index: int in choices_needing_sequel(fork_data, out, nodes):
			# As GameLoop records a run that ended on it: an open choice ends on its fork, with its place.
			var ended_here: Dictionary = finished_on(
				journey,
				ending_of_choice(fork_id, out[index], nodes),
				index if _leads_nowhere(out[index]) else -1
			)
			var followed: bool = sequel_links.any(
				func(link: Variant) -> bool:
					return link is Dictionary and follows(link, ended_here, journey)
			)
			if followed:
				continue
			if not missing.has(fork_id):
				missing[fork_id] = []
			(missing[fork_id] as Array).append(index)
	return missing


# The player's map without what the player can't take (SERIES_DESIGN.md section 3.9.4), in place on the
# map's own copy of the graph, `map_graph` ({start, nodes}): a hidden choice is left off, and so is the node
# it leads to when nothing else leads there; a locked one is marked LOCKED_ON_MAP_KEY. `missing` is
# choices_missing_their_sequel's answer.
static func map_without_missing_choices(map_graph: Dictionary, missing: Dictionary) -> void:
	var nodes: Dictionary = map_graph.get("nodes", {})
	var left_off_targets: Array = []
	for fork_id: Variant in missing:
		if not nodes.has(fork_id):
			continue
		var out: Array = _as_array((nodes[fork_id] as Dictionary).get("out", []))
		var indexes: Array = _as_array(missing[fork_id]).duplicate()
		indexes.sort()
		indexes.reverse()  # from the last, so taking one out leaves the places of the rest as they were
		for index: Variant in indexes:
			if int(index) < 0 or int(index) >= out.size() or not (out[int(index)] is Dictionary):
				continue
			var edge: Dictionary = out[int(index)]
			if locked_without_sequel(edge):
				edge[LOCKED_ON_MAP_KEY] = true
			else:
				left_off_targets.append(str(edge.get("to", "")))
				out.remove_at(int(index))
	var start: String = str(map_graph.get("start", ""))
	for target: String in left_off_targets:
		if target != "" and target != start and nodes.has(target) and not _is_led_to(nodes, target):
			nodes.erase(target)


# Whether any node's out-edge leads to `target`.
static func _is_led_to(nodes: Dictionary, target: String) -> bool:
	for id: Variant in nodes:
		for edge: Variant in _as_array((nodes[id] as Dictionary).get("out", [])):
			if edge is Dictionary and str((edge as Dictionary).get("to", "")) == target:
				return true
	return false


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


# Whether the journey `own_id`, whose link is `link`, continues the journey `earlier_id`. The one rule for
# it, shared by the catalogue's series (JourneySeries), the end screen's ▶ CONTINUE TO (SequelStart) and
# sequels_of. A journey never continues itself: only a hand-edited file can say so, and it would go
# straight on into itself for ever.
static func continues(link: Dictionary, own_id: String, earlier_id: String) -> bool:
	if not has_link(link) or earlier_id.strip_edges() == "":
		return false
	return str(link["id"]) == earlier_id and own_id != earlier_id


# The order sequels of one journey are shown in, everywhere: by title, then by folder so that two with
# one title keep their order from scan to scan. Each is a dictionary with "title" and "folder".
static func comes_before(first: Dictionary, second: Dictionary) -> bool:
	var by_title: int = str(first.get("title", "")).naturalnocasecmp_to(
		str(second.get("title", ""))
	)
	if by_title != 0:
		return by_title < 0
	return str(first.get("folder", "")) < str(second.get("folder", ""))


# The installed journeys that continue the journey `journey_id` (each has a "sequel_link"), in the order
# they are shown (comes_before).
static func sequels_of(journey_id: String, journeys: Array) -> Array:
	var sequels: Array = []
	for journey: Variant in journeys:
		if not (journey is Dictionary):
			continue
		var link: Dictionary = (journey as Dictionary).get("sequel_link", {})
		var own_id: String = str((journey as Dictionary).get("journey_id", ""))
		if continues(link, own_id, journey_id):
			sequels.append(journey)
	sequels.sort_custom(comes_before)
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
