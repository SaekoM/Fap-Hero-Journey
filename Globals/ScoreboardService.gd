extends Node

# ---------------------------------------------------------------------------
# ScoreboardService  (autoload)
#
# Per-journey local run history. One file per journey at
# `user://scoreboards/<journey_folder_name>.json`, keyed the same way as
# JourneySaveService so the two stay in lockstep (a journey rebuild or deletion
# clears both). Pure file I/O — callers hand in a run entry, this stamps the
# date and keeps the list ranked + capped.
#
# A "run" is recorded when a journey ends: completed (reached the end screen) or
# abandoned (quit to menu mid-journey). Save & Quit at a checkpoint is NOT a run
# — it's intent to resume. Test plays never record.
#
# File schema:
#   {
#     "version": int,
#     "journey_folder": String,
#     "runs": [
#       { "score": int, "completed": bool, "rounds_done": int,
#         "rounds_total": int, "date": String (ISO), "assisted": bool (absent on older runs),
#         "continued": bool, "restarts": int, "strokerless_rounds": int, "restarted_rounds": [{round, name, restarts}],
#         "app_version": String, "journey_revision": int
#         (each absent on runs recorded before it was kept) },
#       ...
#     ]   # ranked by score desc, capped to MAX_RUNS
#     "discovered": [node id, ...],   # every node the player ever reached
#     "fork_visits": { fork node id: { "runs": int, "last_run": String } }   # see count_fork_visit
#   }
#
# C# callers reach this via the autoload node:
#   GetNode("/root/ScoreboardService").Call("add_run", folder, entry)
# ---------------------------------------------------------------------------

# How the count of rounds played without the stroker crosses a scene change: to the end screen, and into a run
# resumed from a save.
const RUN_STROKERLESS_ROUNDS_META: String = "_run_strokerless_rounds"
const STROKERLESS_ROUNDS_SO_FAR_META: String = "_strokerless_rounds_so_far"
# How a run's id crosses the scene change into a run resumed from a save (see new_run_id).
const RUN_ID_SO_FAR_META: String = "_run_id_so_far"
const SCOREBOARD_DIR: String = "user://scoreboards"
const SCHEMA_VERSION: int = 1
const MAX_RUNS: int = 10  # the board keeps the top N runs by score


func _ready() -> void:
	var dir_abs: String = ProjectSettings.globalize_path(SCOREBOARD_DIR)
	if not DirAccess.dir_exists_absolute(dir_abs):
		DirAccess.make_dir_recursive_absolute(dir_abs)


func _path_for(journey_folder_name: String) -> String:
	return SCOREBOARD_DIR + "/" + JourneyData.sanitize_folder_name(journey_folder_name) + ".json"


# The whole per-journey record ({version, journey_folder, runs, discovered}). {} when missing/malformed
# or an unsupported version. The single reader so runs and the discovered set share one file safely.
func _read_file(journey_folder_name: String) -> Dictionary:
	if journey_folder_name.is_empty():
		return {}
	var path: String = _path_for(journey_folder_name)
	if not FileAccess.file_exists(path):
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text: String = f.get_as_text()
	f.close()
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK or not (parser.data is Dictionary):
		printerr("ScoreboardService: malformed scoreboard at %s" % path)
		return {}
	var data: Dictionary = parser.data
	if int(data.get("version", 0)) != SCHEMA_VERSION:
		printerr("ScoreboardService: unsupported version in %s" % path)
		return {}
	return data


# Stamps version + folder and writes the whole record. Creates the dir if needed.
func _write_file(journey_folder_name: String, data: Dictionary) -> void:
	var dir_abs: String = ProjectSettings.globalize_path(SCOREBOARD_DIR)
	if not DirAccess.dir_exists_absolute(dir_abs):
		DirAccess.make_dir_recursive_absolute(dir_abs)
	data["version"] = SCHEMA_VERSION
	data["journey_folder"] = journey_folder_name
	var path: String = _path_for(journey_folder_name)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("ScoreboardService: cannot open %s for write" % path)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


# The journey's runs, ranked by score (highest first). Empty array when there's
# no scoreboard yet, the file is missing/malformed, or the version is unsupported.
func read_runs(journey_folder_name: String) -> Array:
	var runs: Array = _read_file(journey_folder_name).get("runs", [])
	runs.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.get("score", 0)) > int(b.get("score", 0))
	)
	return runs


# Records one run for the journey. The caller supplies score / completed /
# rounds_done / rounds_total; this stamps the date, ranks by score, and caps the
# list to MAX_RUNS. Empty folder name is a no-op (e.g. a malformed journey).
# Returns the run's 1-based rank on the board (1 = new best), or 0 when the run
# didn't make the top MAX_RUNS — the end screen's high-score flash reads this.
# The mark a run with restarted rounds carries on the scoreboard and the end screen
# (DEVICE_REMEDIATION_DESIGN.md section 5), or "" for a run that restarted none.
func restarted_mark(restarts: int) -> String:
	if restarts <= 0:
		return ""
	return tr("↺ RESTARTED ×%d") % restarts


# The mark a run carries when rounds of it played on with the stroker dropped, with how many, or "" for a run
# the stroker played all of.
func strokerless_mark(strokerless_rounds: int) -> String:
	if strokerless_rounds <= 0:
		return ""
	return tr("⊘ NO STROKER ×%d") % strokerless_rounds


# Which rounds of a run were restarted, for its record: [{"round", "name", "restarts"}], numbered as the
# end screen numbers them (R1, R2, ... along the play log). `under_way_restarts` and `under_way_name` are
# for a round the run ended in before it was logged (a quit): it counts as the next round.
func restarted_rounds(play_log: Array, under_way_restarts: int, under_way_name: String) -> Array:
	var restarted: Array = []
	var round_number: int = 0
	for entry: Variant in play_log:
		if not (entry is Dictionary) or str((entry as Dictionary).get("type", "")) != "round":
			continue
		round_number += 1
		var restarts: int = int((entry as Dictionary).get("restarts", 0))
		if restarts > 0:
			restarted.append(
				{
					"round": round_number,
					"name": str((entry as Dictionary).get("name", "")),
					"restarts": restarts
				}
			)
	if under_way_restarts > 0:
		restarted.append(
			{"round": round_number + 1, "name": under_way_name, "restarts": under_way_restarts}
		)
	return restarted


# The mark on a restarted round's own line on the end screen: the count only when it is more than one.
func restarted_round_mark(restarts: int) -> String:
	if restarts <= 0:
		return ""
	return tr("↺ RESTARTED") if restarts == 1 else tr("↺ RESTARTED ×%d") % restarts


func add_run(journey_folder_name: String, entry: Dictionary) -> int:
	if journey_folder_name.is_empty():
		return 0
	var data: Dictionary = _read_file(journey_folder_name)  # keep the discovered set alongside
	var runs: Array = data.get("runs", [])
	var record: Dictionary = entry.duplicate()
	record["date"] = Time.get_datetime_string_from_system()
	runs.append(record)
	runs.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.get("score", 0)) > int(b.get("score", 0))
	)
	# Rank by identity (is_same), before the cap trims the tail.
	var rank: int = 0
	for i: int in runs.size():
		if is_same(runs[i], record):
			rank = i + 1
			break
	if runs.size() > MAX_RUNS:
		runs = runs.slice(0, MAX_RUNS)
	if rank > MAX_RUNS:
		rank = 0

	data["runs"] = runs
	_write_file(journey_folder_name, data)
	return rank


# The persistent set of node ids the player has EVER reached in this journey (across all playthroughs) —
# drives the previewer's mystery-reveal. Distinct from the per-run fog set, which resets each run.
func read_discovered(journey_folder_name: String) -> Array:
	return _read_file(journey_folder_name).get("discovered", [])


# Unions `node_ids` into the journey's persistent discovered set, preserving the run history. No-op for an
# empty folder / id list or when nothing is new; returns true when the set grew (a node seen for the
# first time), so a caller can refresh a preview.
func merge_discovered(journey_folder_name: String, node_ids: Array) -> bool:
	if journey_folder_name.is_empty() or node_ids.is_empty():
		return false
	var data: Dictionary = _read_file(journey_folder_name)
	var discovered: Array = data.get("discovered", [])
	var seen: Dictionary = {}
	for d: Variant in discovered:
		seen[str(d)] = true
	var added: bool = false
	for n: Variant in node_ids:
		var nid: String = str(n)
		if nid != "" and not seen.has(nid):
			seen[nid] = true
			discovered.append(nid)
			added = true
	if not added:
		return false
	data["discovered"] = discovered
	_write_file(journey_folder_name, data)
	return true


# ── Fork visits ──────────────────────────────────────────────────────────────
# How many of the player's runs reached each fork, for a Random fork that hands its choice to the player
# after enough of them (ForkResolver.player_may_choose). Kept in the journey's record, so clearing the run
# history sets every fork back to rolling.


# An id for one run of a journey, the same from its start to its end through any checkpoint save. It is what
# makes a fork count once for a run however often the run comes to it.
func new_run_id() -> String:
	return "%d-%08x" % [int(Time.get_unix_time_from_system()), randi()]


# The runs BEFORE the one asking that reached this fork. The asking run's own visit is left out, so a fork
# met a second time in one run (a loop, or a resume) is told the same as the first time.
func fork_visits_before(journey_folder_name: String, fork_id: String, run_id: String) -> int:
	var visit: Dictionary = _fork_visit(_read_file(journey_folder_name), fork_id)
	var runs: int = int(visit.get("runs", 0))
	if _is_the_run_counted_last(visit, run_id):
		runs -= 1
	return maxi(0, runs)


# Counts this run's visit to the fork, once. Returns true when it was counted, false when this run had
# been counted for the fork already or there is nothing to count it against.
func count_fork_visit(journey_folder_name: String, fork_id: String, run_id: String) -> bool:
	if journey_folder_name.is_empty() or fork_id.is_empty():
		return false
	var data: Dictionary = _read_file(journey_folder_name)
	var visit: Dictionary = _fork_visit(data, fork_id)
	if _is_the_run_counted_last(visit, run_id):
		return false
	var visits: Dictionary = {}
	if data.get("fork_visits") is Dictionary:
		visits = data["fork_visits"]
	visits[fork_id] = {"runs": int(visit.get("runs", 0)) + 1, "last_run": run_id}
	data["fork_visits"] = visits
	_write_file(journey_folder_name, data)
	return true


# One fork's entry in a journey's record; {} for a fork no run has reached.
func _fork_visit(data: Dictionary, fork_id: String) -> Dictionary:
	var visits: Variant = data.get("fork_visits")
	if not (visits is Dictionary):
		return {}
	var visit: Variant = (visits as Dictionary).get(fork_id)
	return visit if visit is Dictionary else {}


func _is_the_run_counted_last(visit: Dictionary, run_id: String) -> bool:
	return run_id != "" and str(visit.get("last_run", "")) == run_id


# Wipes the journey's run history. Idempotent. Called when the player clears it
# manually, when the journey is deleted, and when the author rebuilds it.
func clear(journey_folder_name: String) -> void:
	if journey_folder_name.is_empty():
		return
	var path: String = _path_for(journey_folder_name)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# Gives the journey `to_folder_name` the whole board of `from_folder_name`: its runs, with their dates,
# and the places discovered. Used when a journey is made out of another one's content and should keep the
# scores earned on it. A board already at `to_folder_name` is replaced; nothing happens when there is
# none to copy. Returns true when a board was copied.
func copy_board(from_folder_name: String, to_folder_name: String) -> bool:
	if to_folder_name.is_empty():
		return false
	var board: Dictionary = _read_file(from_folder_name)
	if board.is_empty():
		return false
	_write_file(to_folder_name, board.duplicate(true))
	return true


# True when the journey has at least one recorded run.
func has_runs(journey_folder_name: String) -> bool:
	return not read_runs(journey_folder_name).is_empty()
