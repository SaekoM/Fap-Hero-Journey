class_name JourneyUpdate
extends RefCounted

## Update packages, and the record an installed copy keeps of where it came from.
##
## An update package holds a journey's new journey.json and only the files an older revision did not
## have. A pooled file's NAME changes on every builder save, so a file is identified by its size and
## portable hash (JourneyPackage.portable_hash), never by its name.
##
## Every install writes installed.json beside journey.json: the revision, which packs are installed, and
## each installed file's name, size and hash. It is what an update is planned against, and its presence
## is what tells an installed copy from a journey made on this machine.
##
## See RENDITIONS_DESIGN.md section 4.1. The rules are plain functions; the rest reads and writes
## installed.json.

const INSTALLED_FILE: String = "installed.json"

# Characters no listed file name may hold (is_safe_name): the ones Windows forbids in a file name, with
# the backslash, which would make the name a path of its own.
const FORBIDDEN_IN_A_NAME: String = '\\:"|<>?*'
# Characters that are legal in a file name but special to the Windows command line.
const SPECIAL_ON_THE_COMMAND_LINE: String = "%^&!"

# Where a journey folder came from.
const ORIGIN_INSTALLED: String = "installed"  # from a package: it has an installed.json
const ORIGIN_MASTER: String = "master"  # made on this machine, and saved or exported since revisions
const ORIGIN_UNKNOWN: String = "unknown"  # from before revisions: nothing says whose it is

# Why an update cannot be applied (check_applies).
const REFUSED_NOT_INSTALLED: String = "not_installed"
const REFUSED_MASTER: String = "master"
const REFUSED_EDITED: String = "edited"
const REFUSED_WRONG_PACK: String = "wrong_pack"
const REFUSED_TOO_OLD: String = "too_old"
const REFUSED_UP_TO_DATE: String = "up_to_date"

# ── Files by content ─────────────────────────────────────────────────────────


# What identifies a file's bytes: {Name, Size, Hash} → "size:hash". Blank when the hash is missing, so
# an unreadable file never matches anything.
static func content_key(file: Dictionary) -> String:
	var content_hash: String = str(file.get("Hash", ""))
	if content_hash == "":
		return ""
	return "%d:%s" % [int(file.get("Size", 0)), content_hash]


# The files of the new revision an update has to carry: those whose bytes are missing from at least one
# of the older revisions it supports. `older_listings` holds one file list per supported revision; a
# player may be on any of them.
static func files_to_ship(new_files: Array, older_listings: Array) -> Array:
	var keys_per_revision: Array = []
	for listing: Array in older_listings:
		var keys: Dictionary = {}
		for file: Dictionary in listing:
			keys[content_key(file)] = true
		keys_per_revision.append(keys)
	var to_ship: Array = []
	for file: Dictionary in new_files:
		var key: String = content_key(file)
		var everyone_has_it: bool = key != "" and not keys_per_revision.is_empty()
		for keys: Dictionary in keys_per_revision:
			if not keys.has(key):
				everyone_has_it = false
		if not everyone_has_it:
			to_ship.append(file)
	return to_ship


# How each file of the new revision is to be had when an update is installed:
#   reuse   [{name, from}]  the same bytes are installed, under `from` (often a different name)
#   extract [name]          taken from the package
#   missing [name]          neither: the update cannot be applied
static func plan_install(
	installed_files: Array, new_files: Array, packaged_names: Array
) -> Dictionary:
	var installed_name_of: Dictionary = {}  # content key → an installed name holding those bytes
	var installed_key_of: Dictionary = {}  # installed name → its content key
	for file: Dictionary in installed_files:
		var key: String = content_key(file)
		# An installed name that could point outside the folder is never read from.
		if key == "" or not is_safe_name(str(file.get("Name", ""))):
			continue
		installed_key_of[str(file.get("Name", ""))] = key
		if not installed_name_of.has(key):
			installed_name_of[key] = str(file.get("Name", ""))
	var plan: Dictionary = {"reuse": [], "extract": [], "missing": []}
	for file: Dictionary in new_files:
		var name: String = str(file.get("Name", ""))
		var key: String = content_key(file)
		if packaged_names.has(name):
			(plan["extract"] as Array).append(name)
		elif key != "" and installed_key_of.get(name, "") == key:
			(plan["reuse"] as Array).append({"name": name, "from": name})
		elif key != "" and installed_name_of.has(key):
			(plan["reuse"] as Array).append({"name": name, "from": installed_name_of[key]})
		else:
			(plan["missing"] as Array).append(name)
	return plan


# Whether a listed file name can only ever be a path inside the journey's folder. A name that is
# empty, absolute, has a drive or a scheme in it, or climbs out with ".." is not.
#
# Nor is one with a character Windows forbids in a file name, or a control character: no file this app
# wrote has one, and the name is handed to the system's link command when an update is installed.
static func is_safe_name(name: String) -> bool:
	if name == "" or name.contains("..") or name.begins_with("/"):
		return false
	for index: int in name.length():
		if name.unicode_at(index) < 32 or FORBIDDEN_IN_A_NAME.contains(name[index]):
			return false
	return true


# Whether a path can be handed to the system's link command as it is. A percent sign, caret, ampersand
# or exclamation mark is legal in a file name but means something to the Windows command line, so a file
# with one in its path is copied instead of linked.
static func is_plain_for_the_command_line(path: String) -> bool:
	for index: int in path.length():
		if SPECIAL_ON_THE_COMMAND_LINE.contains(path[index]):
			return false
	return true


# The names in a file list that appear more than once, compared without regard to case: on Windows
# two such names are one file, and the second would be written over the first.
static func repeated_names(files: Array) -> Array:
	var seen: Dictionary = {}
	var repeated: Array = []
	for file: Variant in files:
		if not (file is Dictionary):
			continue
		var name: String = str((file as Dictionary).get("Name", ""))
		if seen.has(name.to_lower()) and not repeated.has(name):
			repeated.append(name)
		seen[name.to_lower()] = true
	return repeated


# The total size of the named files, from a file list. What an update has to write to disk.
static func size_of(files: Array, names: Array) -> int:
	var total: int = 0
	for file: Dictionary in files:
		if names.has(str(file.get("Name", ""))):
			total += int(file.get("Size", 0))
	return total


# ── Whether an update applies ────────────────────────────────────────────────


# Whether the update described by `manifest` (parse_manifest's shape) can be applied to a copy.
# `origin` is origin_of's answer for it and `installed` its installed.json ({} when it has none).
# Returns {ok, refused}; `refused` is one of the REFUSED_ reasons.
static func check_applies(
	origin: String, installed: Dictionary, manifest: Dictionary
) -> Dictionary:
	if origin == ORIGIN_MASTER:
		return _refused(REFUSED_MASTER)
	if origin != ORIGIN_INSTALLED:
		return _refused(REFUSED_NOT_INSTALLED)
	if bool(installed.get("Edited", false)):
		return _refused(REFUSED_EDITED)
	if not (installed.get("Packs", []) as Array).has(str(manifest.get("pack", "full"))):
		return _refused(REFUSED_WRONG_PACK)
	var installed_revision: int = JourneyRelease.revision_in(installed)
	if installed_revision >= int(manifest.get("revision", 0)):
		return _refused(REFUSED_UP_TO_DATE)
	if installed_revision < int(manifest.get("update_from", 0)):
		return _refused(REFUSED_TOO_OLD)
	return {"ok": true, "refused": ""}


static func _refused(reason: String) -> Dictionary:
	return {"ok": false, "refused": reason}


# The installed copy an update applies to, from the catalogue's journeys (each with "journey_id",
# "origin" and "installed"). A copy counts when it is the update's journey or was imported as a copy of
# it. Returns {ok, journey, refused}: when no copy takes the update, `refused` is why the first one
# found does not, or REFUSED_NOT_INSTALLED when there is none at all.
static func find_target(journeys: Array, manifest: Dictionary) -> Dictionary:
	var journey_id: String = str(manifest.get("journey_id", ""))
	var first_refusal: String = ""
	for candidate: Variant in journeys:
		if not (candidate is Dictionary) or journey_id == "":
			continue
		var journey: Dictionary = candidate
		var installed: Dictionary = journey.get("installed", {})
		var is_this_journey: bool = (
			str(journey.get("journey_id", "")) == journey_id
			or str(installed.get("JourneyId", "")) == journey_id
		)
		if not is_this_journey:
			continue
		var verdict: Dictionary = check_applies(
			str(journey.get("origin", ORIGIN_UNKNOWN)), installed, manifest
		)
		if bool(verdict["ok"]):
			return {"ok": true, "journey": journey, "refused": ""}
		if first_refusal == "":
			first_refusal = str(verdict["refused"])
	return {
		"ok": false,
		"journey": {},
		"refused": first_refusal if first_refusal != "" else REFUSED_NOT_INSTALLED,
	}


# What the player is told when an update is refused.
static func refusal_message(reason: String, manifest: Dictionary) -> String:
	match reason:
		REFUSED_MASTER:
			return "This is an update for a journey you made on this computer. Your own copy is never changed by a package. To try the update, import the earlier release as a copy and apply the update to that."
		REFUSED_NOT_INSTALLED:
			return "This file is an update, not a whole journey. Import the journey's full package first."
		REFUSED_EDITED:
			return "Your copy of this journey was edited in the builder, so an update can't be applied to it. Import the journey's full package."
		REFUSED_WRONG_PACK:
			return "This update is for a different kind of install of this journey than the one you have. Import the journey's full package."
		REFUSED_UP_TO_DATE:
			return "You already have this revision or a newer one. Nothing was changed."
		REFUSED_TOO_OLD:
			return (
				"This update starts from revision %d and your copy is older. Import the journey's full package."
				% int(manifest.get("update_from", 0))
			)
	return "This update can't be applied."


# ── installed.json ───────────────────────────────────────────────────────────


# The record an install writes. `manifest` is the package's manifest as written (PascalCase), `packs`
# the kinds of pack now installed. The JourneyId kept is the package's own: an import-as-copy gives the
# journey a new id, and this is how an update for the original still finds the copy.
static func build_installed(manifest: Dictionary, packs: Array) -> Dictionary:
	return {
		"JourneyId": str(manifest.get("JourneyId", "")),
		"Revision": JourneyRelease.revision_in(manifest),
		"Packs": packs,
		"Files": manifest.get("Files", []),
		# A scripts pack does not hold its journey's scene videos, but it lists them, so a video pack
		# of any revision can be matched to them by content. Empty for a self-contained install.
		"VideoFiles": manifest.get("VideoFiles", []),
		"Edited": false,
	}


# How a video pack fills an installed split journey. `wanted` is the journey's own list of its scene
# videos, `pack_files` the pack's list of what it holds (both [{Name, Size, Hash}]), `present_names` the
# wanted files already on disk. A video is matched by content, because the pack may come from another
# revision, where the same video had another name.
#   place   [{name, from}]  write the pack's file `from` under the journey's name for it
#   lacking [name]          wanted, not on disk, and not in this pack
static func plan_video_fill(wanted: Array, pack_files: Array, present_names: Array) -> Dictionary:
	var pack_name_of: Dictionary = {}  # content key → the pack's name for those bytes
	for file: Dictionary in pack_files:
		var key: String = content_key(file)
		if key != "" and not pack_name_of.has(key):
			pack_name_of[key] = str(file.get("Name", ""))
	var plan: Dictionary = {"place": [], "lacking": []}
	for file: Dictionary in wanted:
		var name: String = str(file.get("Name", ""))
		if present_names.has(name):
			continue
		var key: String = content_key(file)
		if key != "" and pack_name_of.has(key):
			(plan["place"] as Array).append({"name": name, "from": pack_name_of[key]})
		else:
			(plan["lacking"] as Array).append(name)
	return plan


# The entries of `files` whose Name is in `names`.
static func files_named(files: Array, names: Array) -> Array:
	var found: Array = []
	for file: Dictionary in files:
		if names.has(str(file.get("Name", ""))):
			found.append(file)
	return found


# A file list with `added` laid over it: an added file replaces one of the same name.
static func files_with(files: Array, added: Array) -> Array:
	var added_names: Array = []
	for file: Dictionary in added:
		added_names.append(str(file.get("Name", "")))
	var merged: Array = []
	for file: Dictionary in files:
		if not added_names.has(str(file.get("Name", ""))):
			merged.append(file)
	merged.append_array(added)
	return merged


# An installed copy saved in the builder: it is still an installed copy, but its files are no longer the
# package's, so nothing is listed and no update will be planned against it.
static func marked_edited(installed: Dictionary) -> Dictionary:
	var edited: Dictionary = installed.duplicate(true)
	edited["Edited"] = true
	edited["Files"] = []
	return edited


static func read_installed(folder_abs: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(folder_abs.path_join(INSTALLED_FILE), FileAccess.READ)
	if file == null:
		return {}
	var parser: JSON = JSON.new()
	var parsed_ok: bool = parser.parse(file.get_as_text()) == OK
	file.close()
	return parser.data if parsed_ok and parser.data is Dictionary else {}


static func write_installed(folder_abs: String, installed: Dictionary) -> bool:
	var text: String = JSON.stringify(installed, "\t")
	var file: FileAccess = FileAccess.open(folder_abs.path_join(INSTALLED_FILE), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true


static func has_installed(folder_abs: String) -> bool:
	return FileAccess.file_exists(folder_abs.path_join(INSTALLED_FILE))


# ── Making an installed copy one's own ───────────────────────────────────────
# An installed copy that was edited in the builder cannot be exported as it stands: it would go out
# under a revision number that is already out, with different content. The exporter asks which of two
# things it is, and the copy stops being an installed copy either way.


# The revision an edited installed copy takes when its author claims it: one past every revision it
# could already be out under.
static func revision_after_claim(
	installed_revision: int, saved_revision: int, latest_released: int
) -> int:
	return maxi(maxi(installed_revision, saved_revision), latest_released) + 1


# "An update to the original": the person exporting is the journey's author (on a new machine, or after
# importing their own package). The journey keeps its id, moves to its next revision, and becomes a
# journey made here. Returns false when journey.json could not be read or written.
static func claim_as_the_original(folder_abs: String) -> bool:
	var journey_data: Dictionary = _read_journey(folder_abs)
	if journey_data.is_empty():
		return false
	journey_data[JourneyRelease.REVISION_KEY] = revision_after_claim(
		JourneyRelease.revision_in(read_installed(folder_abs)),
		JourneyRelease.revision_in(journey_data),
		JourneyRelease.latest_released(folder_abs)
	)
	# The label and note belong to the release this copy was installed from.
	journey_data.erase(JourneyRelease.LABEL_KEY)
	journey_data.erase(JourneyRelease.NOTE_KEY)
	if not _write_journey(folder_abs, journey_data):
		return false
	DirAccess.remove_absolute(folder_abs.path_join(INSTALLED_FILE))
	return true


# "My own journey": a new journey based on someone else's. It gets an id of its own and starts at
# revision 1 with no release history. Returns false when journey.json could not be read or written.
static func claim_as_a_new_journey(folder_abs: String, new_journey_id: String) -> bool:
	var journey_data: Dictionary = _read_journey(folder_abs)
	if journey_data.is_empty() or new_journey_id.strip_edges() == "":
		return false
	journey_data["JourneyId"] = new_journey_id
	journey_data[JourneyRelease.REVISION_KEY] = JourneyRelease.FIRST_REVISION
	journey_data.erase(JourneyRelease.LABEL_KEY)
	journey_data.erase(JourneyRelease.NOTE_KEY)
	journey_data.erase(JourneyRelease.RESET_KEY)
	if not _write_journey(folder_abs, journey_data):
		return false
	DirAccess.remove_absolute(folder_abs.path_join(INSTALLED_FILE))
	# Release records in the folder are the original journey's, not this one's.
	for revision: int in JourneyRelease.released_revisions(folder_abs):
		DirAccess.remove_absolute(JourneyRelease.record_path(folder_abs, revision))
	# So are the remembered release choices, the original's lock password among them.
	DirAccess.remove_absolute(JourneyReleasePlan.choices_path(folder_abs))
	return true


# Both go through JourneySeal, so a sealed journey is read and stays sealed when written back.
static func _read_journey(folder_abs: String) -> Dictionary:
	return JourneySeal.read_file(folder_abs.path_join("journey.json"))["data"]


static func _write_journey(folder_abs: String, journey_data: Dictionary) -> bool:
	return JourneySeal.write_file(folder_abs.path_join("journey.json"), journey_data)


# Where the journey in `folder_abs` came from. A folder with no installed.json is the author's own once
# it has a revision or a release record; before that nothing tells an old installed journey from an old
# journey of the player's own making.
static func origin_of(folder_abs: String, journey_data: Dictionary) -> String:
	if has_installed(folder_abs):
		return ORIGIN_INSTALLED
	if (
		JourneyRelease.revision_in(journey_data) > JourneyRelease.NO_REVISION
		or JourneyRelease.latest_released(folder_abs) > JourneyRelease.NO_REVISION
	):
		return ORIGIN_MASTER
	return ORIGIN_UNKNOWN
