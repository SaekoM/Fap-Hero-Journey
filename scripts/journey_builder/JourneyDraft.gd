class_name JourneyDraft
extends RefCounted

## A draft: the Journey Builder's working state (BuilderWorkingState) kept in a file of its own, so that
## unfinished work survives leaving the builder, or a crash, without going through SAVE. See
## DRAFTS_DESIGN.md section 3.
##
## A draft holds no media. It names the author's source files where they are, so writing one is instant,
## checks nothing, and never touches a journey's folder, saved run or scores. It is not portable and is
## never exported.
##
## On disk, under DRAFTS_DIR:
##   <draft id>/draft.dat       the draft
##   <draft id>/backup-1.dat    earlier copies of it, 1 the newest, up to BACKUP_COUNT
##
## A file is one record, written with FileAccess.store_var (no objects):
##   Format      int     FORMAT when written
##   AppVersion  String  the app that wrote it
##   DraftId     String  its folder's name
##   SavedAt     int     unix time
##   LastBackupAt int    unix time a backup of this draft was last taken (when it was first written, for a
##                       draft with none yet): what autosave's next backup is timed from
##   Name        String  the journey's name, for listing
##   NodeCount   int     how many nodes it has, for listing
##   Base        {}      for a draft of a new journey, else the saved journey it is work on:
##                       {JourneyId, FolderName, Stamp} (Stamp: stamp_of its journey file when written)
##   State       the working state, with the paths inside the base journey's own folder made relative
##               (OWN_FOLDER_PREFIX), so the journeys folder can move without breaking the draft
##
## Every function that touches files takes the drafts folder last, so tests can use one of their own.

const DRAFTS_DIR: String = "user://drafts"
const FORMAT: int = 1
const DRAFT_FILE: String = "draft.dat"
const BACKUP_COUNT: int = 3
## Autosave takes a backup of the draft it is about to replace when the newest backup is this old.
const BACKUP_EVERY_SECS: int = 600
## What a path inside the base journey's own folder begins with while it is in a draft.
const OWN_FOLDER_PREFIX: String = "journey://"
## What the id of a draft begins with: of a journey never saved, and of a saved journey (its folder's
## name follows). Two prefixes, so that no folder's name can make one look like the other.
const NEW_DRAFT_PREFIX: String = "new_"
const SAVED_DRAFT_PREFIX: String = "of_"

## What to do about the draft, given the work on screen (next_step).
const STEP_NOTHING: String = "nothing"
const STEP_WRITE: String = "write"
const STEP_REMOVE: String = "remove"

# ── Which draft is whose ─────────────────────────────────────────────────────


# The id of the one draft a saved journey has, from the name of its folder. Safe as a folder name.
#
# The folder, not the journey's id: a journey's folder copied by hand keeps the id, and the copy must not
# be offered the original's draft; and a journey saved before ids existed is given one by its first
# release, which must not orphan its draft. A folder is renamed only by a save, which removes the draft.
static func id_for_folder(folder_name: String) -> String:
	return _as_folder_name(SAVED_DRAFT_PREFIX + folder_name.strip_edges())


# A fresh id for the draft of a journey that has never been saved.
static func new_id() -> String:
	return "%s%d_%04x" % [NEW_DRAFT_PREFIX, int(Time.get_unix_time_from_system()), randi() & 0xFFFF]


static func _as_folder_name(key: String) -> String:
	var folder_name: String = ""
	for character: String in key:
		var is_plain: bool = (
			(character >= "a" and character <= "z")
			or (character >= "A" and character <= "Z")
			or (character >= "0" and character <= "9")
			or character == "_"
			or character == "-"
		)
		folder_name += character if is_plain else "_"
	if folder_name == key:
		return folder_name if folder_name != "" else "draft"
	# Something was replaced, so two keys could now read the same ("Night Shift" and "Night_Shift", or two
	# names in another script): what was lost is put back as a short hash of the whole key.
	return "%s_%s" % [folder_name, key.sha256_text().substr(0, 8)]


# ── When a draft is written ──────────────────────────────────────────────────


# What to do about the draft, from three signatures (BuilderWorkingState.signature_of): the work on
# screen `now`, the journey as `saved` (the empty builder for a new journey), and the work the draft on
# disk holds, `written` ("" for no draft).
#   STEP_NOTHING  the draft already holds this work, or there is no work and no draft
#   STEP_WRITE    there is work the draft does not hold
#   STEP_REMOVE   the work is back to exactly the saved journey: a draft of it would be a draft of nothing
static func next_step(now: String, saved: String, written: String) -> String:
	# The saved journey first: a draft that holds exactly the saved journey is a draft of nothing too.
	if now == saved:
		return STEP_REMOVE if written != "" else STEP_NOTHING
	if now == written:
		return STEP_NOTHING
	return STEP_WRITE


# When a draft was written, as an author reads it, in their own time zone: "2026-11-26 14:02".
static func when_text(saved_at: int) -> String:
	var minutes_from_utc: int = int(Time.get_time_zone_from_system().get("bias", 0))
	var local: String = Time.get_datetime_string_from_unix_time(
		saved_at + minutes_from_utc * 60, true
	)
	return local.substr(0, 16)


# ── The record ───────────────────────────────────────────────────────────────


# The record to write for `state` (a BuilderWorkingState state). `base` says which saved journey the
# draft is work on, {journey_id, folder_name, folder, stamp} with `folder` its absolute path, or {} for a
# journey that has never been saved. `last_backup_at` is carried over from the draft this one replaces
# (last_backup_time), or the time a backup was just taken; left out, it is `saved_at`: a first draft has
# nothing older to keep, so its first backup is due a while after it began.
static func record_of(
	draft_id: String, state: Dictionary, base: Dictionary, saved_at: int, last_backup_at: int = -1
) -> Dictionary:
	var fields: Dictionary = state.get("fields", {})
	var graph: Dictionary = state.get("graph", {})
	var stored_base: Dictionary = {}
	if not base.is_empty():
		stored_base = {
			"JourneyId": str(base.get("journey_id", "")),
			"FolderName": str(base.get("folder_name", "")),
			"Stamp": str(base.get("stamp", "")),
		}
	return {
		"Format": FORMAT,
		"AppVersion": str(ProjectSettings.get_setting("application/config/version", "")),
		"DraftId": draft_id,
		"SavedAt": saved_at,
		"LastBackupAt": last_backup_at if last_backup_at >= 0 else saved_at,
		"Name": str(fields.get("_journey_name", "")),
		"NodeCount": (graph.get("nodes", {}) as Dictionary).size(),
		"Base": stored_base,
		"State": with_own_paths_relative(state, str(base.get("folder", ""))),
	}


# The working state a record holds, with its relative paths joined onto `own_folder`: the absolute path
# of the base journey's folder as it is now, or "" when there is none (a new journey, or a base that is
# gone, whose paths then stay relative and read as missing files).
static func state_of(record: Dictionary, own_folder: String) -> Dictionary:
	var stored: Variant = record.get("State", {})
	if not (stored is Dictionary):
		return {}
	return with_own_paths_absolute(stored, own_folder)


static func is_of_a_new_journey(record: Dictionary) -> bool:
	var base: Variant = record.get("Base", {})
	return not (base is Dictionary) or (base as Dictionary).is_empty()


# Whether a record can be opened by this version: one written in a later format cannot, and says so
# rather than opening with parts of it unread.
static func is_from_a_newer_app(record: Dictionary) -> bool:
	return int(record.get("Format", 0)) > FORMAT


# Whether the saved journey a draft is work on has been changed since the draft was written (an update
# installed, imported again, replaced by hand). `stamp_now` is stamp_of the journey's file now.
static func base_has_changed(record: Dictionary, stamp_now: String) -> bool:
	if is_of_a_new_journey(record):
		return false
	return str((record["Base"] as Dictionary).get("Stamp", "")) != stamp_now


# What a list of drafts shows of one: {draft_id, name, saved_at, node_count, is_new, journey_id,
# folder_name, newer_app, cover, difficulty_idx, tags}. The cover is as stored: relative for a file
# inside the base journey's folder.
static func summary_of(record: Dictionary) -> Dictionary:
	var base: Dictionary = {} if is_of_a_new_journey(record) else record["Base"]
	var stored: Variant = record.get("State", {})
	var state: Dictionary = stored if stored is Dictionary else {}
	var fields: Dictionary = state.get("fields", {})
	return {
		"draft_id": str(record.get("DraftId", "")),
		"name": str(record.get("Name", "")),
		"saved_at": int(record.get("SavedAt", 0)),
		"node_count": int(record.get("NodeCount", 0)),
		"is_new": base.is_empty(),
		"journey_id": str(base.get("JourneyId", "")),
		"folder_name": str(base.get("FolderName", "")),
		"newer_app": is_from_a_newer_app(record),
		"cover": str(state.get("cover", "")),
		"difficulty_idx": int(fields.get("_journey_difficulty_idx", 0)),
		"tags": fields.get("_journey_tags", []),
	}


# ── Drafts in the catalogue ──────────────────────────────────────────────────


# The drafts (summaries) that get a card of their own in the catalogue: of a journey never saved, and of
# a saved journey that is no longer installed (`installed_folder_names`: the journeys' folder names). A
# draft of an installed journey has none: it is reached from that journey, which wears a DRAFT mark.
static func cards_among(summaries: Array, installed_folder_names: Array) -> Array:
	return summaries.filter(
		func(summary: Dictionary) -> bool:
			return (
				bool(summary.get("is_new", false))
				or not installed_folder_names.has(str(summary.get("folder_name", "")))
			)
	)


# The folder names of the saved journeys that have a draft, as a set ({folder name: true}).
static func folders_with_a_draft(summaries: Array) -> Dictionary:
	var folders: Dictionary = {}
	for summary: Dictionary in summaries:
		if not bool(summary.get("is_new", false)):
			folders[str(summary.get("folder_name", ""))] = true
	return folders


# ── Paths inside the base journey's own folder ──────────────────────────────


# `value` (a state, or any part of one) with every path inside `own_folder` made relative to it. A path
# is any text that begins with the folder's path; the author's own source files, anywhere else on disk,
# are left as they are. With no folder, nothing changes.
static func with_own_paths_relative(value: Variant, own_folder: String) -> Variant:
	if own_folder.strip_edges() == "":
		return _copy_of(value)
	return _with_texts_mapped(value, _own_folder_start(own_folder), OWN_FOLDER_PREFIX)


# The other way: every relative path joined onto `own_folder`. With no folder, they stay relative.
# Either way the result is a copy: changing it never reaches into what was handed in.
static func with_own_paths_absolute(value: Variant, own_folder: String) -> Variant:
	if own_folder.strip_edges() == "":
		return _copy_of(value)
	return _with_texts_mapped(value, OWN_FOLDER_PREFIX, _own_folder_start(own_folder))


static func _copy_of(value: Variant) -> Variant:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value


# What every path inside `folder` begins with: its path with forward slashes and one at the end.
static func _own_folder_start(folder: String) -> String:
	return folder.replace("\\", "/").trim_suffix("/") + "/"


# A copy of `value` in which every text beginning with `from_start` begins with `to_start` instead.
# Dictionaries and arrays are walked all the way down; a dictionary's keys are ids and are left alone.
static func _with_texts_mapped(value: Variant, from_start: String, to_start: String) -> Variant:
	if value is String:
		var with_forward_slashes: String = (value as String).replace("\\", "/")
		if with_forward_slashes.begins_with(from_start):
			return to_start + with_forward_slashes.substr(from_start.length())
		return value
	if value is Dictionary:
		var mapped: Dictionary = {}
		for key: Variant in value:
			mapped[key] = _with_texts_mapped((value as Dictionary)[key], from_start, to_start)
		return mapped
	if value is Array:
		var mapped_items: Array = []
		for item: Variant in value:
			mapped_items.append(_with_texts_mapped(item, from_start, to_start))
		return mapped_items
	return value


# ── Files ────────────────────────────────────────────────────────────────────


# The file a draft (`slot` 0) or one of its backups (1 the newest) is kept in.
static func file_of(draft_id: String, slot: int = 0, drafts_dir: String = DRAFTS_DIR) -> String:
	var file_name: String = DRAFT_FILE if slot <= 0 else "backup-%d.dat" % slot
	return drafts_dir.path_join(draft_id).path_join(file_name)


static func has_draft(draft_id: String, drafts_dir: String = DRAFTS_DIR) -> bool:
	return draft_id != "" and FileAccess.file_exists(file_of(draft_id, 0, drafts_dir))


# Writes a record as the draft it names (its DraftId). The record goes to a file beside the draft first
# and takes its place only once it is whole and on disk: a crash, a full disk or a file held open by
# another program leaves the draft that was there. Anything but OK means the draft was not replaced.
static func write(record: Dictionary, drafts_dir: String = DRAFTS_DIR) -> Error:
	var draft_id: String = str(record.get("DraftId", ""))
	if draft_id == "":
		return ERR_INVALID_PARAMETER
	var folder: String = drafts_dir.path_join(draft_id)
	var made: Error = DirAccess.make_dir_recursive_absolute(folder)
	if made != OK:
		return made
	var draft_path: String = file_of(draft_id, 0, drafts_dir)
	var being_written: String = draft_path + ".tmp"
	var file: FileAccess = FileAccess.open(being_written, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_var(record, false)
	file.flush()
	var written: Error = file.get_error()
	var written_length: int = file.get_length()
	file.close()
	if written != OK or written_length == 0:
		DirAccess.remove_absolute(being_written)
		return written if written != OK else ERR_FILE_CANT_WRITE
	return _put_in_place(being_written, draft_path)


# Moves the file `arriving` to `place`, replacing what is there. Where the system won't rename onto an
# existing file, the one there steps aside first and comes back if the move still fails, so `place` is
# never left empty by a move that did not happen.
static func _put_in_place(arriving: String, place: String) -> Error:
	var moved: Error = DirAccess.rename_absolute(arriving, place)
	if moved == OK or not FileAccess.file_exists(place):
		if moved != OK:
			DirAccess.remove_absolute(arriving)
		return moved
	var stepped_aside: String = place + ".old"
	if FileAccess.file_exists(stepped_aside):
		DirAccess.remove_absolute(stepped_aside)
	if DirAccess.rename_absolute(place, stepped_aside) != OK:
		DirAccess.remove_absolute(arriving)
		return moved
	moved = DirAccess.rename_absolute(arriving, place)
	if moved == OK:
		DirAccess.remove_absolute(stepped_aside)
	else:
		DirAccess.rename_absolute(stepped_aside, place)
		DirAccess.remove_absolute(arriving)
	return moved


# The record of a draft (`slot` 0) or of one of its backups; {} when there is none or it can't be read.
static func read(draft_id: String, slot: int = 0, drafts_dir: String = DRAFTS_DIR) -> Dictionary:
	var path: String = file_of(draft_id, slot, drafts_dir)
	if draft_id == "" or not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() == 0:
		return {}
	var stored: Variant = file.get_var(false)
	file.close()
	if not (stored is Dictionary) or not (stored as Dictionary).has("State"):
		return {}
	return stored


# Every draft there is, as summaries (summary_of), the one written last first. A folder with backups
# but no draft is not one: its draft was set aside (set_aside).
static func list(drafts_dir: String = DRAFTS_DIR) -> Array:
	var summaries: Array = []
	if not DirAccess.dir_exists_absolute(drafts_dir):
		return summaries  # no draft was ever written
	for draft_id: String in DirAccess.get_directories_at(drafts_dir):
		var record: Dictionary = read(draft_id, 0, drafts_dir)
		if not record.is_empty():
			summaries.append(summary_of(record))
	summaries.sort_custom(
		func(first: Dictionary, second: Dictionary) -> bool:
			return int(first["saved_at"]) > int(second["saved_at"])
	)
	return summaries


# Deletes a draft and its backups.
static func delete(draft_id: String, drafts_dir: String = DRAFTS_DIR) -> void:
	if draft_id == "":
		return
	var folder: String = drafts_dir.path_join(draft_id)
	if not DirAccess.dir_exists_absolute(folder):
		return
	for file_name: String in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file_name))
	DirAccess.remove_absolute(folder)


# ── Backups ──────────────────────────────────────────────────────────────────


# The backups a draft has, as summaries (summary_of) with their `slot` added, newest first.
static func backups_of(draft_id: String, drafts_dir: String = DRAFTS_DIR) -> Array:
	var backups: Array = []
	for slot: int in range(1, BACKUP_COUNT + 1):
		var record: Dictionary = read(draft_id, slot, drafts_dir)
		if record.is_empty():
			continue
		var summary: Dictionary = summary_of(record)
		summary["slot"] = slot
		backups.append(summary)
	return backups


# When a backup of a draft was last taken (unix time), from its record. Not when the newest backup's
# own work was written: after a long pause that is old however recently the backup was taken, and every
# autosave would take another.
static func last_backup_time(record: Dictionary) -> int:
	return int(record.get("LastBackupAt", record.get("SavedAt", 0)))


# Whether autosave should keep the draft it is about to replace: long enough has passed since a backup
# was last taken.
static func is_backup_due(last_backup_at: int, now: int) -> bool:
	return now - last_backup_at >= BACKUP_EVERY_SECS


# Whether earlier drafts are kept that can be listed and restored: files that can be read, as backups_of
# lists them, so that nothing offers a list that would turn out empty.
static func has_backups(draft_id: String, drafts_dir: String = DRAFTS_DIR) -> bool:
	return not backups_of(draft_id, drafts_dir).is_empty()


# Keeps a copy of the draft as its newest backup. The backups it had move one place back and the oldest
# is dropped. Nothing happens for a draft that is not there.
static func take_backup(draft_id: String, drafts_dir: String = DRAFTS_DIR) -> void:
	if not has_draft(draft_id, drafts_dir):
		return
	_make_room_for_a_backup(draft_id, drafts_dir)
	DirAccess.copy_absolute(file_of(draft_id, 0, drafts_dir), file_of(draft_id, 1, drafts_dir))


# Sets the draft aside: it becomes the newest backup and there is no draft any more (the author opened
# the saved journey instead). It can still be restored.
static func set_aside(draft_id: String, drafts_dir: String = DRAFTS_DIR) -> void:
	if not has_draft(draft_id, drafts_dir):
		return
	_make_room_for_a_backup(draft_id, drafts_dir)
	DirAccess.rename_absolute(file_of(draft_id, 0, drafts_dir), file_of(draft_id, 1, drafts_dir))


# Makes the backup in `slot` the draft. The draft it replaces becomes the newest backup, so restoring
# can itself be taken back. False, changing nothing, when that backup can't be read. The backup's file is
# moved, never rewritten, so it exists on disk at every moment of this.
static func restore(draft_id: String, slot: int, drafts_dir: String = DRAFTS_DIR) -> bool:
	if slot < 1 or read(draft_id, slot, drafts_dir).is_empty():
		return false
	var draft_path: String = file_of(draft_id, 0, drafts_dir)
	# Out of the backups first, to a place of its own, and the gap it leaves is closed.
	var coming_back: String = draft_path + ".restoring"
	if FileAccess.file_exists(coming_back):
		DirAccess.remove_absolute(coming_back)
	if DirAccess.rename_absolute(file_of(draft_id, slot, drafts_dir), coming_back) != OK:
		return false
	for later: int in range(slot + 1, BACKUP_COUNT + 1):
		_move_backup(draft_id, later, later - 1, drafts_dir)
	# Then the present draft goes in at the front of the backups, and the restored one takes its place.
	if has_draft(draft_id, drafts_dir):
		set_aside(draft_id, drafts_dir)
	return DirAccess.rename_absolute(coming_back, draft_path) == OK


# Frees slot 1: every backup moves one place back, and the one in the last slot is dropped.
static func _make_room_for_a_backup(draft_id: String, drafts_dir: String) -> void:
	var oldest: String = file_of(draft_id, BACKUP_COUNT, drafts_dir)
	if FileAccess.file_exists(oldest):
		DirAccess.remove_absolute(oldest)
	for slot: int in range(BACKUP_COUNT - 1, 0, -1):
		_move_backup(draft_id, slot, slot + 1, drafts_dir)


static func _move_backup(
	draft_id: String, from_slot: int, to_slot: int, drafts_dir: String
) -> void:
	var from_path: String = file_of(draft_id, from_slot, drafts_dir)
	if FileAccess.file_exists(from_path):
		DirAccess.rename_absolute(from_path, file_of(draft_id, to_slot, drafts_dir))


# ── The saved journey a draft is work on ─────────────────────────────────────


# What tells one saving of a journey's file from another: its size and when it was last written. "" for a
# file that is not there.
static func stamp_of(journey_file: String) -> String:
	if not FileAccess.file_exists(journey_file):
		return ""
	var file: FileAccess = FileAccess.open(journey_file, FileAccess.READ)
	var size: int = file.get_length() if file != null else 0
	return "%d:%d" % [size, FileAccess.get_modified_time(journey_file)]
