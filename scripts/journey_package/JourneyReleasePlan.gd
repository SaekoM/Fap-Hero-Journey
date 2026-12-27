class_name JourneyReleasePlan
extends RefCounted

## One release of a journey: the choices the author made for it, the files it writes, and the preflight
## the author reads before anything is written. See RENDITIONS_DESIGN.md section 4.3, "One release action".
##
## The choices are remembered between releases in the journey's own folder, beside its release records
## (releases/choices.json), so the next release starts from them. The builder's save carries the whole
## releases folder across, and no export ever packs it, except the master backup.
##
## Choices, as held in memory and on disk:
##   Format      "full" (self-contained) or "split" (paid scripts pack and free video pack)
##   Lock        whether a self-contained package is locked; a scripts pack always is
##   Password    the lock password's record (JourneySeal.password_record), {} for none
##   PaidRoles   for a split, which kinds of asset are sold: {"funscript": "paid", "image": "free", …}
##   UpdateFrom  the oldest revision an update file is also written for; 0 writes no update file
##   KeepNotes   whether canvas comments and group frames stay in the exported journey data

const CHOICES_FILE: String = "choices.json"

const FORMAT_FULL: String = "full"
const FORMAT_SPLIT: String = "split"

# The kinds of asset the author can sell or give away in a split. Scene video and the cover are always
# free and are not listed.
const SOLD_ROLES: Array[String] = ["funscript", "axis", "vibe", "image", "audio"]

# Builder notes: saved in the journey data for the author, of no use to a player.
const BUILDER_NOTE_KEYS: Array[String] = ["Comments", "Groups"]

# ── The choices ──────────────────────────────────────────────────────────────


static func default_choices() -> Dictionary:
	var paid_roles: Dictionary = {}
	for role: String in SOLD_ROLES:
		paid_roles[role] = "paid"
	return {
		"Format": FORMAT_FULL,
		"Lock": false,
		"Password": {},
		"PaidRoles": paid_roles,
		"UpdateFrom": 0,
		"KeepNotes": false,
	}


# Choices read from a file or built by hand, made whole: anything missing or of the wrong kind takes its
# default, and nothing unknown is kept.
static func normalised(raw: Variant) -> Dictionary:
	var choices: Dictionary = default_choices()
	if not (raw is Dictionary):
		return choices
	var given: Dictionary = raw
	if str(given.get("Format", "")) == FORMAT_SPLIT:
		choices["Format"] = FORMAT_SPLIT
	choices["Lock"] = _is_ticked(given.get("Lock", false))
	if given.get("Password") is Dictionary:
		choices["Password"] = (given["Password"] as Dictionary).duplicate(true)
	if given.get("PaidRoles") is Dictionary:
		for role: String in SOLD_ROLES:
			if str((given["PaidRoles"] as Dictionary).get(role, "paid")) == "free":
				choices["PaidRoles"][role] = "free"
	choices["UpdateFrom"] = maxi(0, int(given.get("UpdateFrom", 0)))
	choices["KeepNotes"] = _is_ticked(given.get("KeepNotes", false))
	return choices


# A yes/no read from a file that may have been edited by hand: true, or a number other than 0. Text and
# anything else are a no, where bool() would stop the app.
static func _is_ticked(value: Variant) -> bool:
	if value is bool:
		return value
	if value is int or value is float:
		return value != 0
	return false


static func choices_path(folder_abs: String) -> String:
	return folder_abs.path_join(JourneyRelease.RECORDS_FOLDER).path_join(CHOICES_FILE)


# The choices remembered for the journey in `folder_abs`, or the defaults for a first release.
static func read_choices(folder_abs: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(choices_path(folder_abs), FileAccess.READ)
	if file == null:
		return default_choices()
	var parser: JSON = JSON.new()
	var parsed_ok: bool = parser.parse(file.get_as_text()) == OK
	file.close()
	return normalised(parser.data if parsed_ok else {})


# Remembers the choices for the journey's next release. False when they could not be written.
static func write_choices(folder_abs: String, choices: Dictionary) -> bool:
	var text: String = JSON.stringify(normalised(choices), "\t")
	DirAccess.make_dir_recursive_absolute(folder_abs.path_join(JourneyRelease.RECORDS_FOLDER))
	var file: FileAccess = FileAccess.open(choices_path(folder_abs), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true


# Which kind of pack holds the journey data in a release of this format: the one updates are made for.
static func pack_of(choices: Dictionary) -> String:
	return "scripts" if str(choices.get("Format", "")) == FORMAT_SPLIT else "full"


# Whether the package holding the journey data is locked: the author's choice for a self-contained
# package, always for a scripts pack.
static func is_locked(choices: Dictionary) -> bool:
	return str(choices.get("Format", "")) == FORMAT_SPLIT or bool(choices.get("Lock", false))


# The update's starting revision the choices ask for, when an update can start there: `startable` is the
# revisions released as this format's pack (JourneyRelease.revisions_released_as). 0 when it cannot, so a
# remembered revision that was released in the other format writes no update and breaks nothing.
static func update_from(choices: Dictionary, startable: Array) -> int:
	var wanted: int = int(choices.get("UpdateFrom", 0))
	return wanted if wanted > 0 and startable.has(wanted) else 0


# ── What an export leaves out ────────────────────────────────────────────────


# Takes the builder's notes (canvas comments and group frames) out of journey data, in place. The
# author's own journey keeps them; this is run on the data that goes into a package.
static func leave_out_builder_notes(journey_data: Dictionary) -> void:
	for key: String in BUILDER_NOTE_KEYS:
		journey_data.erase(key)


# How many builder notes the journey data holds, for the preflight.
static func builder_note_count(journey_data: Dictionary) -> int:
	var count: int = 0
	for key: String in BUILDER_NOTE_KEYS:
		var notes: Variant = journey_data.get(key, [])
		if notes is Array:
			count += (notes as Array).size()
	return count


# ── The files a release writes ───────────────────────────────────────────────

# What each written file is, for the preflight and the result message.
const KIND_FULL: String = "full"
const KIND_UPDATE: String = "update"
const KIND_SCRIPTS: String = "scripts"
const KIND_VIDEO: String = "video"
const KIND_SCRIPTS_UPDATE: String = "scripts_update"
const KIND_VIDEO_UPDATE: String = "video_update"


# A journey's title as the start of a file name: as the author wrote it, spaces included, with only
# what Windows forbids in a file name taken out (and the dots and spaces it can't end with). Players see
# the file where they download it, so it reads like the journey's name. "journey" when nothing is left.
static func name_for_a_file(title: String) -> String:
	const FORBIDDEN: String = '\\/:*?"<>|'
	var kept: String = ""
	for character: String in title.strip_edges():
		if character in FORBIDDEN or character.unicode_at(0) < 32:
			continue
		kept += character
	kept = kept.strip_edges()
	while kept.ends_with(".") or kept.ends_with(" "):
		kept = kept.substr(0, kept.length() - 1)
	while kept.begins_with("."):
		kept = kept.substr(1)
	return kept if kept != "" else "journey"


# The name of one file of a release. `journey_name` is already safe for a file name.
#   Name r5.fhj                         Name r3 to r5 (update).fhj
#   Name r5 (scripts).fhj               Name r3 to r5 (scripts update).fhj
#   Name r5 (video).fhj                 Name r3 to r5 (video update).fhj
static func file_name(
	journey_name: String, kind: String, revision: int, from_revision: int = 0
) -> String:
	var whole: String = "%s r%d" % [journey_name, revision]
	var step: String = "%s r%d to r%d" % [journey_name, from_revision, revision]
	match kind:
		KIND_UPDATE:
			return step + " (update).fhj"
		KIND_SCRIPTS:
			return whole + " (scripts).fhj"
		KIND_VIDEO:
			return whole + " (video).fhj"
		KIND_SCRIPTS_UPDATE:
			return step + " (scripts update).fhj"
		KIND_VIDEO_UPDATE:
			return step + " (video update).fhj"
		_:
			return whole + ".fhj"


# The name the packager is given for a pair of split files; it adds " (scripts).fhj" and the rest itself.
static func split_base_name(journey_name: String, revision: int, from_revision: int = 0) -> String:
	if from_revision > 0:
		return "%s r%d to r%d" % [journey_name, from_revision, revision]
	return "%s r%d" % [journey_name, revision]


# ── Preflight ────────────────────────────────────────────────────────────────


# Everything the author is shown before a release is written.
#
# `survey` is what was read from the journey's folder (JourneyPackager.survey_for_release):
#   {journey_data, files: [{Name, Size, Hash}], assets: [{rel, role, pack}], journey_bytes}
# `standing` is where the journey's revisions stand:
#   {revision, released_before, last_released, last_listing: [{Name, Size, Hash}]}
# with `revision` the one this release writes, `last_released` the newest revision released before it
# (0 for none) and `last_listing` every file of that release, whichever packs it was written as.
# `older_listings` is {pack: [[{Name, Size, Hash}]]}: for each kind of pack, the file list of every
# release an update from the chosen revision must work for (JourneyRelease.listings_between); {} when no
# update is written.
#
# Returns {revision, files: [{kind, name, bytes, file_count}], changed_since_last, missing: [names],
#          scene_video_in_paid, notes_left_out, released_before, last_released, update_from}.
static func preflight(
	journey_name: String,
	choices: Dictionary,
	survey: Dictionary,
	standing: Dictionary,
	older_listings: Dictionary
) -> Dictionary:
	var revision: int = int(standing.get("revision", JourneyRelease.FIRST_REVISION))
	var files: Array = survey.get("files", [])
	var journey_bytes: int = int(survey.get("journey_bytes", 0))
	var halves: Dictionary = split_halves(survey.get("assets", []), choices, files)
	var starts_from: int = int(choices.get("UpdateFrom", 0)) if not older_listings.is_empty() else 0
	# What goes out: a self-contained file takes everything in the folder, a split only the files the
	# journey names. "Changed since the last release" is counted over the same files.
	var released_files: Array = files
	if str(choices.get("Format", "")) == FORMAT_SPLIT:
		released_files = (halves["paid"] as Array) + (halves["free"] as Array)

	var written: Array = []
	if str(choices.get("Format", "")) == FORMAT_SPLIT:
		written.append(
			_written(journey_name, KIND_SCRIPTS, revision, 0, halves["paid"], journey_bytes)
		)
		written.append(_written(journey_name, KIND_VIDEO, revision, 0, halves["free"], 0))
		if starts_from > 0:
			var changed_scripts: Array = JourneyUpdate.files_to_ship(
				halves["paid"], older_listings.get("scripts", [])
			)
			written.append(
				_written(
					journey_name,
					KIND_SCRIPTS_UPDATE,
					revision,
					starts_from,
					changed_scripts,
					journey_bytes
				)
			)
			var changed_videos: Array = JourneyUpdate.files_to_ship(
				halves["free"], older_listings.get("video", [])
			)
			# A video update is written only when a scene video or the cover changed.
			if not changed_videos.is_empty():
				written.append(
					_written(
						journey_name, KIND_VIDEO_UPDATE, revision, starts_from, changed_videos, 0
					)
				)
	else:
		written.append(_written(journey_name, KIND_FULL, revision, 0, files, journey_bytes))
		if starts_from > 0:
			var changed: Array = JourneyUpdate.files_to_ship(files, older_listings.get("full", []))
			written.append(
				_written(journey_name, KIND_UPDATE, revision, starts_from, changed, journey_bytes)
			)

	var last_released: int = int(standing.get("last_released", 0))
	return {
		"revision": revision,
		"files": written,
		"changed_since_last":
		(
			JourneyUpdate.files_to_ship(released_files, [standing.get("last_listing", [])]).size()
			if last_released > 0
			else 0
		),
		"missing": missing_files(survey.get("assets", []), files),
		"scene_video_in_paid": not JourneyPackage.paid_pack_is_clean(halves["assets"]),
		"notes_left_out":
		(
			0
			if bool(choices.get("KeepNotes", false))
			else builder_note_count(survey.get("journey_data", {}))
		),
		"released_before": bool(standing.get("released_before", false)),
		"last_released": last_released,
		"update_from": starts_from,
	}


static func _written(
	journey_name: String,
	kind: String,
	revision: int,
	from_revision: int,
	files: Array,
	journey_bytes: int
) -> Dictionary:
	return {
		"kind": kind,
		"name": file_name(journey_name, kind, revision, from_revision),
		"bytes": JourneyUpdate.size_of(files, _names_of(files)) + journey_bytes,
		"file_count": files.size(),
	}


static func _names_of(files: Array) -> Array:
	var names: Array = []
	for file: Variant in files:
		if file is Dictionary:
			names.append(str((file as Dictionary).get("Name", "")))
	return names


# The two halves of a split under the author's choices: {assets, paid: [files], free: [files]}.
# `assets` is a copy of the journey's assets with each one's pack decided; `paid` and `free` are the
# files on disk each half holds. A file on disk that the journey does not name goes into neither, as in
# the split export itself.
static func split_halves(assets: Array, choices: Dictionary, files: Array) -> Dictionary:
	var decided: Array = assets.duplicate(true)
	var paid_roles: Dictionary = choices.get("PaidRoles", {})
	var overrides: Dictionary = {}
	for asset: Variant in decided:
		var role: String = str((asset as Dictionary).get("role", ""))
		if paid_roles.has(role):
			overrides[str((asset as Dictionary).get("rel", ""))] = str(paid_roles[role])
	JourneyPackage.apply_overrides(decided, overrides)
	var pack_of_file: Dictionary = {}
	for asset: Variant in decided:
		pack_of_file[str((asset as Dictionary).get("rel", ""))] = str(
			(asset as Dictionary).get("pack", "paid")
		)
	var halves: Dictionary = {"assets": decided, "paid": [], "free": []}
	for file: Variant in files:
		if not (file is Dictionary):
			continue
		var name: String = str((file as Dictionary).get("Name", ""))
		if pack_of_file.has(name):
			(halves["free" if pack_of_file[name] == "free" else "paid"] as Array).append(file)
	return halves


# The files the journey names that are not on disk.
static func missing_files(assets: Array, files: Array) -> Array:
	var on_disk: Array = _names_of(files)
	var missing: Array = []
	for asset: Variant in assets:
		var name: String = str((asset as Dictionary).get("rel", "")) if asset is Dictionary else ""
		if name != "" and not on_disk.has(name) and not missing.has(name):
			missing.append(name)
	return missing


# The preflight as the lines the author reads. Sizes are given by `size_text` (String.humanize_size in
# the app; a plain function in a test).
static func preflight_lines(report: Dictionary, choices: Dictionary, size_text: Callable) -> Array:
	var lines: Array = ["THIS RELEASE WRITES"]
	for written: Dictionary in report.get("files", []):
		var line: String = (
			"    %s  ·  %s" % [written["name"], size_text.call(int(written["bytes"]))]
		)
		if str(written["kind"]) in [KIND_UPDATE, KIND_SCRIPTS_UPDATE, KIND_VIDEO_UPDATE]:
			line += "  ·  %d changed file(s)" % int(written["file_count"])
		lines.append(line)
	lines.append("")
	lines.append("CHECKS")
	var missing: Array = report.get("missing", [])
	if missing.is_empty():
		lines.append("    ✓ Every file the journey names is in its folder.")
	else:
		lines.append(
			(
				(
					"    ⚠ %d file(s) the journey names are missing and will be left out: %s"
					% [missing.size(), ", ".join(PackedStringArray(missing.slice(0, 3)))]
				)
				+ (" …" if missing.size() > 3 else "")
			)
		)
	if str(choices.get("Format", "")) == FORMAT_SPLIT:
		lines.append(
			(
				"    ⚠ Scene video is routed into the paid file. The release will be refused."
				if bool(report.get("scene_video_in_paid", false))
				else "    ✓ The paid files hold no scene video."
			)
		)
	if int(report.get("last_released", 0)) > 0:
		lines.append(
			(
				"    •  %d file(s) changed since revision %d, the last release."
				% [int(report.get("changed_since_last", 0)), int(report["last_released"])]
			)
		)
	else:
		lines.append("    •  This is the journey's first release.")
	if bool(report.get("released_before", false)):
		(
			lines
			. append(
				(
					"    ⚠ Revision %d was released before. Releasing it again writes the same revision; save in the builder first if the journey changed."
					% int(report.get("revision", 0))
				)
			)
		)
	if int(report.get("notes_left_out", 0)) > 0:
		lines.append(
			"    •  %d builder note(s) are left out of the files." % int(report["notes_left_out"])
		)
	if bool(report.get("update_locked_by_an_earlier_release", false)):
		(
			lines
			. append(
				"    🔒 The update file will be locked all the same: a release it updates was locked, and its players must not get the journey unlocked."
			)
		)
	if int(choices.get("UpdateFrom", 0)) > 0 and int(report.get("update_from", 0)) == 0:
		lines.append(
			"    ⚠ No update file: the revision chosen for it was not released in this format."
		)
	lines.append(
		(
			(
				"    🔒 The journey's structure is locked"
				+ (
					", with a password to unlock it."
					if not (choices.get("Password", {}) as Dictionary).is_empty()
					else ". No password is set, so no copy can be unlocked."
				)
			)
			if is_locked(choices)
			else "    •  Not locked: anyone can open it in the builder."
		)
	)
	return lines
