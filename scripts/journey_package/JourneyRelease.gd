class_name JourneyRelease
extends RefCounted

## A journey's revision, and the record kept of each release.
##
## A revision is a whole number the app counts and compares. Exporting a journey releases its current
## revision, and the first builder save after that moves to the next one, so two packages with the same
## revision always hold the same journey. The author may give a release a label ("1.2", "Halloween
## update") and one line saying what changed; players see those, the app never compares them.
##
## journey.json keys: "Revision" (written by the builder's save and by export), "RevisionLabel" and
## "RevisionNote" (written by export into the PACKAGED journey.json only). The author's own folder keeps
## one record per release in releases/<revision>.json, outside content/ and media/, so it is never
## packaged. An installed copy has no records; its label and note come from its journey.json.
##
## See RENDITIONS_DESIGN.md section 4.1. No autoloads and no nodes: the rules are plain functions, and
## the rest only reads and writes the records folder.

const REVISION_KEY: String = "Revision"
const LABEL_KEY: String = "RevisionLabel"
const NOTE_KEY: String = "RevisionNote"
# The newest revision whose author ticked "reset players' saves and high scores". Carried forward into
# every later release, so a player who skips revisions cannot skip a reset.
const RESET_KEY: String = "ResetRevision"

# Why a player's progress was kept or cleared when a package replaced their copy.
const PROGRESS_KEPT: String = "kept"
const PROGRESS_NO_SAVE: String = "no_save"
const PROGRESS_SAVE_LOST_ITS_PLACE: String = "save_lost_its_place"
const PROGRESS_RESET_BY_AUTHOR: String = "reset_by_author"
const PROGRESS_RESET_UNKNOWN: String = "reset_unknown"

const RECORDS_FOLDER: String = "releases"
const FIRST_REVISION: int = 1
# A journey saved before revisions existed has none, and reads as this.
const NO_REVISION: int = 0

# How a package's revision stands against the installed copy's.
const NEWER: String = "newer"
const SAME: String = "same"
const OLDER: String = "older"
const UNKNOWN: String = "unknown"

# ── The rules ────────────────────────────────────────────────────────────────


static func revision_in(journey_data: Dictionary) -> int:
	return maxi(NO_REVISION, int(journey_data.get(REVISION_KEY, NO_REVISION)))


# The revision a builder save writes. `saved_revision` is the one in the journey.json being replaced
# (NO_REVISION for a new journey), `latest_released` the newest one with a release record. A released
# revision is never written again: the save after a release moves on.
static func revision_for_next_save(saved_revision: int, latest_released: int) -> int:
	return maxi(maxi(saved_revision, FIRST_REVISION), latest_released + 1)


# The revision an export releases. Exporting twice without saving in between releases the same revision
# twice, which is right: the journey has not changed.
static func revision_to_release(saved_revision: int, latest_released: int) -> int:
	return maxi(maxi(saved_revision, latest_released), FIRST_REVISION)


# Writes a release's revision, label and note into journey data, in place. The note is one line.
# `reset_revision` is the newest revision whose author asked for players' progress to be reset
# (NO_REVISION when none ever did); see progress_after_replace.
static func stamp_release(
	journey_data: Dictionary,
	revision: int,
	label: String,
	note: String,
	reset_revision: int = NO_REVISION
) -> void:
	journey_data[REVISION_KEY] = revision
	journey_data[LABEL_KEY] = one_line(label)
	journey_data[NOTE_KEY] = one_line(note)
	journey_data[RESET_KEY] = clampi(reset_revision, NO_REVISION, revision)


static func reset_revision_in(journey_data: Dictionary) -> int:
	return maxi(NO_REVISION, int(journey_data.get(RESET_KEY, NO_REVISION)))


# What becomes of a player's progress when a package replaces their installed copy of a journey:
# {keep_scores, keep_save, reason}. `saved_node` is the node their saved run stands on ("" with no saved
# run), `incoming_node_ids` the nodes of the journey being installed.
#
# High scores are kept and the saved run is kept while its node still exists. Everything is reset when
# the author asked for it in a revision the player has not had yet, or when the package was made before
# revisions existed and nothing is known about it.
static func progress_after_replace(
	installed_revision: int,
	incoming_revision: int,
	incoming_reset_revision: int,
	saved_node: String,
	incoming_node_ids: Array
) -> Dictionary:
	if incoming_revision <= NO_REVISION:
		return {"keep_scores": false, "keep_save": false, "reason": PROGRESS_RESET_UNKNOWN}
	if incoming_reset_revision > installed_revision:
		return {"keep_scores": false, "keep_save": false, "reason": PROGRESS_RESET_BY_AUTHOR}
	if saved_node == "":
		return {"keep_scores": true, "keep_save": false, "reason": PROGRESS_NO_SAVE}
	if incoming_node_ids.has(saved_node):
		return {"keep_scores": true, "keep_save": true, "reason": PROGRESS_KEPT}
	return {"keep_scores": true, "keep_save": false, "reason": PROGRESS_SAVE_LOST_ITS_PLACE}


# What the player is told after a replace, for each reason above.
static func progress_message(reason: String) -> String:
	match reason:
		PROGRESS_RESET_BY_AUTHOR:
			return "The author reset saves and high scores with this revision, so yours were cleared."
		PROGRESS_RESET_UNKNOWN:
			return "Your saved run and high scores for this journey were cleared."
		PROGRESS_KEPT:
			return "Your high scores and your saved run were kept."
		PROGRESS_SAVE_LOST_ITS_PLACE:
			return "Your high scores were kept. Your saved run was cleared: the place it stood at is no longer in the journey."
	return "Your high scores were kept."


# True when installing `incoming_reset_revision` over `installed_revision` will reset progress because
# the author asked. For the import preview, before anything is installed.
static func author_reset_applies(installed_revision: int, incoming_reset_revision: int) -> bool:
	return incoming_reset_revision > installed_revision


# The ids of every node in a journey.json.
static func node_ids_in(journey_data: Dictionary) -> Array:
	var ids: Array = []
	for node: Variant in journey_data.get("Nodes", []):
		if node is Dictionary and str((node as Dictionary).get("id", "")) != "":
			ids.append(str((node as Dictionary).get("id", "")))
	return ids


static func one_line(text: String) -> String:
	return " ".join(text.split("\n", false)).replace("\r", "").strip_edges()


# What a player is shown for a revision: the author's label, or "revision N" without one. Blank for a
# journey with no revision.
static func describe(revision: int, label: String) -> String:
	if label.strip_edges() != "":
		return label.strip_edges()
	if revision > NO_REVISION:
		return "revision %d" % revision
	return ""


# How an incoming package's revision stands against the installed copy's. UNKNOWN when either side was
# made before revisions existed.
static func compare(installed_revision: int, incoming_revision: int) -> String:
	if installed_revision <= NO_REVISION or incoming_revision <= NO_REVISION:
		return UNKNOWN
	if incoming_revision > installed_revision:
		return NEWER
	if incoming_revision < installed_revision:
		return OLDER
	return SAME


# The lines the import preview adds when the journey is already installed. `installed` and `incoming`
# are {revision, label}. Blank when there is nothing to compare.
static func import_comparison(installed: Dictionary, incoming: Dictionary) -> String:
	var installed_revision: int = int(installed.get("revision", NO_REVISION))
	var incoming_revision: int = int(incoming.get("revision", NO_REVISION))
	var standing: String = compare(installed_revision, incoming_revision)
	if standing == UNKNOWN:
		return ""
	var text: String = (
		"You have %s. This is %s."
		% [
			describe(installed_revision, str(installed.get("label", ""))),
			describe(incoming_revision, str(incoming.get("label", ""))),
		]
	)
	if standing == OLDER:
		text += "\n⚠ This package is OLDER than the one you have."
	elif standing == SAME:
		text += "\nThis is the revision you already have."
	return text


# The record of one release. `packages` is [{Pack, Locked, Files: [{Name, Size, Hash}]}], one per file
# written; a locked package with an author's password also has Password, the password's record (a salted
# hash, never the password), so a later update can carry the same one.
static func build_record(journey_data: Dictionary, date: String, packages: Array) -> Dictionary:
	return {
		"JourneyId": str(journey_data.get("JourneyId", "")),
		"Revision": revision_in(journey_data),
		"Label": str(journey_data.get(LABEL_KEY, "")),
		"Note": str(journey_data.get(NOTE_KEY, "")),
		"ResetRevision": reset_revision_in(journey_data),
		"Date": date,
		"CreatedWith": str(journey_data.get("CreatedWith", "")),
		"Packages": packages,
	}


# A revision can be exported more than once (self-contained, then as a split). The newer record wins,
# and keeps the listing of any kind of pack only the earlier export wrote.
static func merged_record(earlier: Dictionary, newer: Dictionary) -> Dictionary:
	var merged: Dictionary = newer.duplicate(true)
	if revision_in(earlier) != revision_in(newer):
		return merged
	var written_now: Dictionary = {}  # kind of pack → its entry in the newer record
	for package: Variant in merged.get("Packages", []):
		if package is Dictionary:
			written_now[str((package as Dictionary).get("Pack", ""))] = package
	for package: Variant in earlier.get("Packages", []):
		if not (package is Dictionary):
			continue
		var pack: String = str((package as Dictionary).get("Pack", ""))
		if not written_now.has(pack):
			(merged["Packages"] as Array).append((package as Dictionary).duplicate(true))
		elif bool((package as Dictionary).get("Locked", false)):
			# A revision once released locked stays recorded as locked: copies of it are out there,
			# and an update for them must be locked too. A newer password replaces the earlier one.
			var rewritten: Dictionary = written_now[pack]
			if not bool(rewritten.get("Locked", false)):
				rewritten["Locked"] = true
				if (package as Dictionary).has("Password"):
					rewritten["Password"] = (package as Dictionary)["Password"]
	return merged


# ── The records folder ───────────────────────────────────────────────────────


static func record_path(folder_abs: String, revision: int) -> String:
	return folder_abs.path_join(RECORDS_FOLDER).path_join("%d.json" % revision)


# Every revision of the journey in `folder_abs` that has a release record, lowest first.
static func released_revisions(folder_abs: String) -> Array[int]:
	var revisions: Array[int] = []
	var records: DirAccess = DirAccess.open(folder_abs.path_join(RECORDS_FOLDER))
	if records == null:
		return revisions
	for file_name: String in records.get_files():
		if (
			file_name.get_extension().to_lower() == "json"
			and file_name.get_basename().is_valid_int()
		):
			var revision: int = int(file_name.get_basename())
			if revision > NO_REVISION:
				revisions.append(revision)
	revisions.sort()
	return revisions


static func latest_released(folder_abs: String) -> int:
	var revisions: Array[int] = released_revisions(folder_abs)
	return NO_REVISION if revisions.is_empty() else revisions[-1]


static func read_record(folder_abs: String, revision: int) -> Dictionary:
	var file: FileAccess = FileAccess.open(record_path(folder_abs, revision), FileAccess.READ)
	if file == null:
		return {}
	var parser: JSON = JSON.new()
	var parsed_ok: bool = parser.parse(file.get_as_text()) == OK
	file.close()
	return parser.data if parsed_ok and parser.data is Dictionary else {}


# Writes a release's record into the journey's folder, merged with an earlier record of the same
# revision. Returns false when it could not be written.
static func write_record(folder_abs: String, record: Dictionary) -> bool:
	var revision: int = revision_in(record)
	if revision <= NO_REVISION:
		return false
	var text: String = JSON.stringify(
		merged_record(read_record(folder_abs, revision), record), "\t"
	)
	DirAccess.make_dir_recursive_absolute(folder_abs.path_join(RECORDS_FOLDER))
	var file: FileAccess = FileAccess.open(record_path(folder_abs, revision), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true


# Copies every release record from one journey folder to another. The builder's save writes a fresh
# folder and swaps it in, so the records have to be taken across or the save would lose them.
static func carry_records(from_folder_abs: String, to_folder_abs: String) -> void:
	var from_records: String = from_folder_abs.path_join(RECORDS_FOLDER)
	var records: DirAccess = DirAccess.open(from_records)
	if records == null:
		return
	var to_records: String = to_folder_abs.path_join(RECORDS_FOLDER)
	DirAccess.make_dir_recursive_absolute(to_records)
	for file_name: String in records.get_files():
		DirAccess.copy_absolute(from_records.path_join(file_name), to_records.path_join(file_name))


# Where the journey in `folder_abs` stands, for the catalogue: {revision, label, note, released,
# has_releases}. `journey_data` is its journey.json. For the author's own copy the label and note come
# from the release record, because the builder's save does not write them.
static func state_of(folder_abs: String, journey_data: Dictionary) -> Dictionary:
	var saved_revision: int = revision_in(journey_data)
	var latest: int = latest_released(folder_abs)
	var revision: int = maxi(saved_revision, latest)
	var released: bool = revision > NO_REVISION and latest == revision
	var label: String = str(journey_data.get(LABEL_KEY, ""))
	var note: String = str(journey_data.get(NOTE_KEY, ""))
	var reset_revision: int = reset_revision_in(journey_data)
	if released:
		var record: Dictionary = read_record(folder_abs, revision)
		label = str(record.get("Label", label))
		note = str(record.get("Note", note))
		reset_revision = maxi(reset_revision, int(record.get("ResetRevision", NO_REVISION)))
	return {
		"revision": revision,
		"label": label,
		"note": note,
		"reset_revision": reset_revision,
		"released": released,
		"has_releases": latest > NO_REVISION,
	}


# The file list of one kind of pack in a release record, or [] when that release did not write one.
static func listing_in(record: Dictionary, pack: String) -> Array:
	for package: Variant in record.get("Packages", []):
		if package is Dictionary and str((package as Dictionary).get("Pack", "")) == pack:
			return (package as Dictionary).get("Files", [])
	return []


# Whether a release record lists a kind of pack at all (its file list may be empty).
static func has_pack(record: Dictionary, pack: String) -> bool:
	for package: Variant in record.get("Packages", []):
		if package is Dictionary and str((package as Dictionary).get("Pack", "")) == pack:
			return true
	return false


# The revisions below `revision` that were released as `pack`, lowest first: the ones an update of that
# kind can start from.
static func revisions_released_as(folder_abs: String, pack: String, revision: int) -> Array[int]:
	var revisions: Array[int] = []
	for released: int in released_revisions(folder_abs):
		if released < revision and has_pack(read_record(folder_abs, released), pack):
			revisions.append(released)
	return revisions


# One file list per release of `pack` from `first_revision` to `last_revision`: what a player on each of
# those revisions has. Empty when `first_revision` itself was not released as that kind of pack, because
# an update that claims to start there could then not be planned.
static func listings_between(
	folder_abs: String, first_revision: int, last_revision: int, pack: String
) -> Array:
	if not has_pack(read_record(folder_abs, first_revision), pack):
		return []
	var listings: Array = []
	for released: int in released_revisions(folder_abs):
		if released < first_revision or released > last_revision:
			continue
		var record: Dictionary = read_record(folder_abs, released)
		if has_pack(record, pack):
			listings.append(listing_in(record, pack))
	return listings


# Whether an update for players on any release of `pack` from `first_revision` to `last_revision` must
# be locked, and the password it then carries: {locked, password}. It is locked when any of those
# releases was, because the update holds the whole journey's data and a player on a locked release must
# not get it in plain text. The password record is the newest locked release's ({} for none).
static func lock_between(
	folder_abs: String, first_revision: int, last_revision: int, pack: String
) -> Dictionary:
	var lock: Dictionary = {"locked": false, "password": {}}
	for released: int in released_revisions(folder_abs):
		if released < first_revision or released > last_revision:
			continue
		for package: Variant in read_record(folder_abs, released).get("Packages", []):
			if not (package is Dictionary) or str((package as Dictionary).get("Pack", "")) != pack:
				continue
			if bool((package as Dictionary).get("Locked", false)):
				var password: Variant = (package as Dictionary).get("Password", {})
				lock = {"locked": true, "password": password if password is Dictionary else {}}
	return lock


# The newest reset an earlier release of the journey in `folder_abs` asked for: the value a release of
# `revision` carries forward when its own author does not ask for one.
static func reset_revision_before(folder_abs: String, revision: int) -> int:
	var newest_reset: int = NO_REVISION
	for released: int in released_revisions(folder_abs):
		if released < revision:
			var record: Dictionary = read_record(folder_abs, released)
			newest_reset = maxi(newest_reset, int(record.get("ResetRevision", NO_REVISION)))
	return newest_reset
