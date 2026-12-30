class_name JourneyPackager
extends RefCounted

## I/O driver for .fhj packages: writes a journey folder out to a single file, and reads / installs one
## back. The pure decisions (manifest shape, routing, hashing) live in JourneyPackage; this file only
## moves bytes.
##
## CONTAINER — a custom format, NOT a zip. Journeys routinely carry multi-GB video, and a standard zip
## caps at 4 GB (no ZIP64 in Godot's ZIPPacker), while ZIPReader loads whole entries into RAM. So the
## .fhj is: [header] then each file's raw bytes concatenated, then a JSON index (manifest + a
## {name, offset, size} table) in a trailer — like a zip's central directory, but with 64-bit offsets.
## All reads/writes are chunked, so memory stays flat regardless of file size. Async (yields on the
## main-loop frame between chunks) so a big export/import never freezes the app.
##
## Layout:  [MAGIC(8)][format(u32)] [file bytes …] [index JSON] [index_offset(u64)][index_len(u64)][MAGIC(8)]

const CHUNK: int = 8 * 1024 * 1024  # bytes moved per read/write call
const YIELD_BYTES: int = 32 * 1024 * 1024  # yield to the frame roughly this often
const MAGIC: String = "FHJPACK1"  # 8 ASCII bytes, written at head and tail
const CONTAINER_FORMAT: int = 1
const TRAILER_SIZE: int = 24  # index_offset(8) + index_len(8) + MAGIC(8)

const COVER_EXTS: Array[String] = ["png", "jpg", "jpeg", "webp"]

# ── Export ─────────────────────────────────────────────────────────────────


# Packs `journey_folder` (a user:// journey dir) into a single .fhj at `out_abs`. Writes journey.json
# from the parsed dict (so a minted JourneyId lands in it) plus every file under content/ and media/.
# Nothing is re-encoded. Returns {ok, error}.
# `lock` seals the PACKAGED journey data (JourneySeal; the source folder is untouched, so the author's
# own copy stays editable): the recipient can play it, not open it in the builder, re-export it or
# build on it. `lock_password`, when set, lets whoever knows it unlock their copy in the builder.
static func export_journey(
	journey_folder: String,
	out_abs: String,
	mode: String = "embedded",
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable(),
	lock: bool = false,
	release: Dictionary = {},
	lock_password: String = ""
) -> Dictionary:
	var folder_abs: String = ProjectSettings.globalize_path(journey_folder)
	var journey_json_abs: String = folder_abs.path_join("journey.json")
	if not FileAccess.file_exists(journey_json_abs):
		return _err("This journey has no journey.json to export.")
	var journey_data: Dictionary = _read_json(journey_json_abs)
	if journey_data.is_empty():
		return _err("journey.json is empty or malformed.")
	if JourneyRendition.is_rendition(journey_data):
		return _err(RENDITION_NOT_EXPORTED)

	# A package must be self-identifying: a journey with no JourneyId can't be de-duplicated on
	# re-import. One from before ids is given one here (_give_the_journey_an_id).
	var id_refusal: String = _give_the_journey_an_id(journey_data, folder_abs)
	if id_refusal != "":
		return _err(id_refusal)
	_stamp_release(journey_data, folder_abs, release)

	var cover_rel: String = _find_cover_rel(folder_abs)
	var assets: Array = JourneyPackage.enumerate_assets(journey_data, cover_rel)
	var manifest: Dictionary = JourneyPackage.build_manifest(
		journey_data, assets, cover_rel, mode, "full"
	)
	var password_record: Dictionary = _password_record_for(release, lock_password) if lock else {}
	if lock:
		_seal_for_package(journey_data, manifest, password_record)

	var entries: Array = []
	_collect_dir(folder_abs, "content", entries)
	_collect_dir(folder_abs, "media", entries)
	var files: Array = await _list_files(entries)
	manifest["Files"] = files
	var written: Dictionary = await _write_pack(
		out_abs, manifest, journey_data, entries, on_progress, should_cancel
	)
	if not bool(written["ok"]):
		return written
	return _record_release(
		written,
		folder_abs,
		journey_data,
		[{"pack": "full", "locked": lock, "password": password_record, "files": files}]
	)


# Turns a package into a locked one: the journey data is marked to be written sealed, and the manifest
# says so and asks for a build that can read it. `password_record` is JourneySeal.password_record's, or
# {} for a package nobody can unlock.
static func _seal_for_package(
	journey_data: Dictionary, manifest: Dictionary, password_record: Dictionary
) -> void:
	JourneySeal.mark_sealed(journey_data, password_record)
	manifest["Sealed"] = true
	manifest["PackageFormat"] = maxi(
		int(manifest.get("PackageFormat", 0)), JourneyPackage.SEALED_PACKAGE_FORMAT
	)
	manifest["MinVersion"] = JourneySeal.min_version_for_sealed(str(manifest.get("MinVersion", "")))


# ── Update export ────────────────────────────────────────────────────────────


# Exports an UPDATE for a self-contained journey: the new journey.json and only the files a player on
# any released revision from `update_from` up does not already have. The manifest lists every file of
# the new revision, so the installer knows what to keep, rename, take from the package and remove.
# Releases the current revision, exactly as a full export does. Returns {ok, error, revision, shipped}.
static func export_update(
	journey_folder: String,
	out_abs: String,
	update_from: int,
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable(),
	release: Dictionary = {}
) -> Dictionary:
	var folder_abs: String = ProjectSettings.globalize_path(journey_folder)
	var journey_data: Dictionary = _read_json(folder_abs.path_join("journey.json"))
	if journey_data.is_empty():
		return _err("journey.json is missing, empty or malformed.")
	if JourneyRendition.is_rendition(journey_data):
		return _err("A rendition has no revisions, so it can't be exported as an update.")
	if str(journey_data.get("JourneyId", "")).strip_edges() == "":
		return _err("This journey has no ID yet. Save it in the builder once, then export.")
	_stamp_release(journey_data, folder_abs, release)
	var revision: int = JourneyRelease.revision_in(journey_data)
	var older_listings: Array = JourneyRelease.listings_between(
		folder_abs, update_from, revision - 1, "full"
	)
	if update_from >= revision or older_listings.is_empty():
		return _err("There is no earlier self-contained release of this journey to update from.")

	var cover_rel: String = _find_cover_rel(folder_abs)
	var manifest: Dictionary = JourneyPackage.build_manifest(
		journey_data,
		JourneyPackage.enumerate_assets(journey_data, cover_rel),
		cover_rel,
		"embedded",
		"full"
	)
	var entries: Array = []
	_collect_dir(folder_abs, "content", entries)
	_collect_dir(folder_abs, "media", entries)
	var files: Array = await _list_files(entries)
	manifest["Files"] = files
	manifest["UpdateFrom"] = update_from
	manifest["PackageFormat"] = JourneyPackage.UPDATE_PACKAGE_FORMAT
	# An update holds the whole journey's data, so it is locked when any release it updates was. That
	# includes this revision itself when it was already released locked: an update that carried it in
	# plain text would hand it, unlocked, to a player on an earlier free release.
	var lock: Dictionary = JourneyRelease.lock_between(folder_abs, update_from, revision, "full")
	if bool(lock["locked"]):
		_seal_for_package(journey_data, manifest, lock["password"])

	var names_to_ship: Array = []
	for file: Dictionary in JourneyUpdate.files_to_ship(files, older_listings):
		names_to_ship.append(str(file["Name"]))
	var shipped_entries: Array = entries.filter(
		func(entry: Dictionary) -> bool: return names_to_ship.has(str(entry["rel"]))
	)
	var written: Dictionary = await _write_pack(
		out_abs, manifest, journey_data, shipped_entries, on_progress, should_cancel
	)
	if not bool(written["ok"]):
		return written
	written["shipped"] = shipped_entries.size()
	written["locked"] = bool(lock["locked"])
	return _record_release(
		written,
		folder_abs,
		journey_data,
		[
			{
				"pack": "full",
				"locked": bool(lock["locked"]),
				"password": lock["password"],
				"files": files,
			}
		]
	)


# ── Split export (free video pack + paid scripts pack) ───────────────────────


# Exports a journey as TWO packages: "<base> (scripts).fhj" (journey.json + the paid assets, video slots
# left empty) and "<base> (video).fhj" (the free scene video + cover, no journey.json). `role_overrides`
# (role → "free"/"paid") moves whole asset groups between the halves; scene footage and the cover are
# always free regardless. The scripts pack is always locked: its journey data is sealed, and
# `lock_password`, when set, lets whoever knows it unlock their copy. Returns {ok, error, scripts, video}.
static func export_split(
	journey_folder: String,
	base_out_abs: String,
	role_overrides: Dictionary = {},
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable(),
	release: Dictionary = {},
	lock_password: String = ""
) -> Dictionary:
	var folder_abs: String = ProjectSettings.globalize_path(journey_folder)
	var journey_json_abs: String = folder_abs.path_join("journey.json")
	if not FileAccess.file_exists(journey_json_abs):
		return _err("This journey has no journey.json to export.")
	var journey_data: Dictionary = _read_json(journey_json_abs)
	if journey_data.is_empty():
		return _err("journey.json is empty or malformed.")
	if JourneyRendition.is_rendition(journey_data):
		return _err(RENDITION_NOT_EXPORTED)
	var id_refusal: String = _give_the_journey_an_id(journey_data, folder_abs)
	if id_refusal != "":
		return _err(id_refusal)
	_stamp_release(journey_data, folder_abs, release)

	var cover_rel: String = _find_cover_rel(folder_abs)
	var assets: Array = JourneyPackage.enumerate_assets(journey_data, cover_rel)

	# Role toggles → per-asset overrides (apply_overrides still refuses to paywall a scene).
	var overrides: Dictionary = {}
	for asset: Dictionary in assets:
		var role: String = str(asset["role"])
		if role_overrides.has(role):
			overrides[str(asset["rel"])] = str(role_overrides[role])
	JourneyPackage.apply_overrides(assets, overrides)
	if not JourneyPackage.paid_pack_is_clean(assets):
		return _err("Internal error: scene video was routed into the paid pack.")

	# Index the pooled files on disk so each pack can pull its own by rel.
	var disk: Dictionary = {}
	var disk_list: Array = []
	_collect_dir(folder_abs, "content", disk_list)
	_collect_dir(folder_abs, "media", disk_list)
	for e: Dictionary in disk_list:
		disk[str(e["rel"])] = e

	var paid_assets: Array = assets.filter(func(a: Dictionary) -> bool: return a["pack"] == "paid")
	var free_assets: Array = assets.filter(func(a: Dictionary) -> bool: return a["pack"] == "free")

	var base: String = base_out_abs
	if base.to_lower().ends_with(".fhj"):
		base = base.substr(0, base.length() - 4)
	var scripts_out: String = base + " (scripts).fhj"
	var video_out: String = base + " (video).fhj"

	var scripts_manifest: Dictionary = JourneyPackage.build_manifest(
		journey_data, paid_assets, "", "lean", "scripts"
	)
	var scripts_progress: Callable = func(f: float) -> void:
		if on_progress.is_valid():
			on_progress.call(f * 0.5)  # scripts pack drives the first half of the bar
	var scripts_entries: Array = _entries_for(paid_assets, disk)
	var video_entries: Array = _entries_for(free_assets, disk)
	var scripts_files: Array = await _list_files(scripts_entries)
	var video_files: Array = await _list_files(video_entries)
	scripts_manifest["Files"] = scripts_files
	scripts_manifest["VideoFiles"] = video_files
	# The video pack's manifest is made first: it holds no journey data and is not locked.
	var video_manifest: Dictionary = JourneyPackage.build_manifest(
		journey_data, free_assets, cover_rel, "embedded", "video"
	)
	var password_record: Dictionary = _password_record_for(release, lock_password)
	_seal_for_package(journey_data, scripts_manifest, password_record)
	var r1: Dictionary = await _write_pack(
		scripts_out,
		scripts_manifest,
		journey_data,
		scripts_entries,
		scripts_progress,
		should_cancel
	)
	if not bool(r1["ok"]):
		return r1

	video_manifest["Files"] = video_files
	var video_progress: Callable = func(f: float) -> void:
		if on_progress.is_valid():
			on_progress.call(0.5 + f * 0.5)  # video pack drives the second half
	var r2: Dictionary = await _write_pack(
		video_out, video_manifest, {}, video_entries, video_progress, should_cancel
	)
	if not bool(r2["ok"]):
		return r2
	return _record_release(
		{"ok": true, "error": "", "scripts": scripts_out, "video": video_out},
		folder_abs,
		journey_data,
		[
			# The scripts pack is always locked.
			{
				"pack": "scripts",
				"locked": true,
				"password": password_record,
				"files": scripts_files,
			},
			{"pack": "video", "locked": false, "files": video_files},
		]
	)


# ── Split update export ──────────────────────────────────────────────────────


# Exports an UPDATE for a split journey as up to two files, mirroring the split:
#   "<base> (scripts update).fhj"  the new journey.json and the changed files of the paid half
#   "<base> (video update).fhj"    the changed scene videos and cover, only when there are any
# A file is left out when every released revision from `update_from` up already has its bytes in the same
# half. Scene video can no more go into the paid file than in a split export. The video update is an
# ordinary video pack that holds fewer files; it is placed by content like any other.
# Returns {ok, error, scripts, video ("" when no video changed), revision, shipped}.
static func export_split_update(
	journey_folder: String,
	base_out_abs: String,
	update_from: int,
	role_overrides: Dictionary = {},
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable(),
	release: Dictionary = {}
) -> Dictionary:
	var folder_abs: String = ProjectSettings.globalize_path(journey_folder)
	var journey_data: Dictionary = _read_json(folder_abs.path_join("journey.json"))
	if journey_data.is_empty():
		return _err("journey.json is missing, empty or malformed.")
	if JourneyRendition.is_rendition(journey_data):
		return _err("A rendition has no revisions, so it can't be exported as an update.")
	if str(journey_data.get("JourneyId", "")).strip_edges() == "":
		return _err("This journey has no ID yet. Save it in the builder once, then export.")
	_stamp_release(journey_data, folder_abs, release)
	var revision: int = JourneyRelease.revision_in(journey_data)
	var older_scripts: Array = JourneyRelease.listings_between(
		folder_abs, update_from, revision - 1, "scripts"
	)
	var older_video: Array = JourneyRelease.listings_between(
		folder_abs, update_from, revision - 1, "video"
	)
	if update_from >= revision or older_scripts.is_empty():
		return _err("There is no earlier split release of this journey to update from.")

	var halves: Dictionary = _split_halves(folder_abs, journey_data, role_overrides)
	if not bool(halves["ok"]):
		return halves
	var scripts_entries: Array = halves["scripts_entries"]
	var video_entries: Array = halves["video_entries"]
	var scripts_files: Array = await _list_files(scripts_entries)
	var video_files: Array = await _list_files(video_entries)

	var base: String = base_out_abs
	if base.to_lower().ends_with(".fhj"):
		base = base.substr(0, base.length() - 4)
	var scripts_out: String = base + " (scripts update).fhj"
	var video_out: String = base + " (video update).fhj"

	var scripts_manifest: Dictionary = JourneyPackage.build_manifest(
		journey_data, halves["paid_assets"], "", "lean", "scripts"
	)
	scripts_manifest["Files"] = scripts_files
	scripts_manifest["VideoFiles"] = video_files
	scripts_manifest["UpdateFrom"] = update_from
	scripts_manifest["PackageFormat"] = JourneyPackage.UPDATE_PACKAGE_FORMAT
	# The video update's manifest is made before the journey data is marked sealed; it is not locked.
	var video_manifest: Dictionary = JourneyPackage.build_manifest(
		journey_data, halves["free_assets"], halves["cover_rel"], "embedded", "video"
	)
	# A scripts update is always locked, like the scripts pack, with the password that pack was given.
	var password_record: Dictionary = (
		JourneyRelease.lock_between(folder_abs, update_from, revision, "scripts")["password"]
	)
	_seal_for_package(journey_data, scripts_manifest, password_record)
	var shipped_scripts: Array = _entries_named(
		scripts_entries, JourneyUpdate.files_to_ship(scripts_files, older_scripts)
	)
	var scripts_progress: Callable = func(fraction: float) -> void:
		if on_progress.is_valid():
			on_progress.call(fraction * 0.5)
	var scripts_written: Dictionary = await _write_pack(
		scripts_out,
		scripts_manifest,
		journey_data,
		shipped_scripts,
		scripts_progress,
		should_cancel
	)
	if not bool(scripts_written["ok"]):
		return scripts_written

	var changed_videos: Array = JourneyUpdate.files_to_ship(video_files, older_video)
	var shipped_videos: Array = _entries_named(video_entries, changed_videos)
	if shipped_videos.is_empty():
		video_out = ""
	else:
		# A video pack lists what it holds, and this one holds only what changed.
		video_manifest["Files"] = changed_videos
		var video_progress: Callable = func(fraction: float) -> void:
			if on_progress.is_valid():
				on_progress.call(0.5 + fraction * 0.5)
		var video_written: Dictionary = await _write_pack(
			video_out, video_manifest, {}, shipped_videos, video_progress, should_cancel
		)
		if not bool(video_written["ok"]):
			return video_written
	if on_progress.is_valid():
		on_progress.call(1.0)
	return _record_release(
		{
			"ok": true,
			"error": "",
			"scripts": scripts_out,
			"video": video_out,
			"shipped": shipped_scripts.size() + shipped_videos.size(),
		},
		folder_abs,
		journey_data,
		[
			{
				"pack": "scripts",
				"locked": true,
				"password": password_record,
				"files": scripts_files,
			},
			{"pack": "video", "locked": false, "files": video_files},
		]
	)


# The two halves of a split of the journey in `folder_abs`: which assets and which files on disk go
# into the paid scripts pack and which into the free video pack. `role_overrides` (role → "free"/"paid")
# moves whole groups of assets; scene video and the cover are free whatever it says.
# Returns {ok, error, cover_rel, paid_assets, free_assets, scripts_entries, video_entries}.
static func _split_halves(
	folder_abs: String, journey_data: Dictionary, role_overrides: Dictionary
) -> Dictionary:
	var cover_rel: String = _find_cover_rel(folder_abs)
	var assets: Array = JourneyPackage.enumerate_assets(journey_data, cover_rel)
	var overrides: Dictionary = {}
	for asset: Dictionary in assets:
		var role: String = str(asset["role"])
		if role_overrides.has(role):
			overrides[str(asset["rel"])] = str(role_overrides[role])
	JourneyPackage.apply_overrides(assets, overrides)
	if not JourneyPackage.paid_pack_is_clean(assets):
		return _err("Internal error: scene video was routed into the paid pack.")

	var on_disk: Dictionary = {}  # rel → {rel, abs, size}
	var disk_entries: Array = []
	_collect_dir(folder_abs, "content", disk_entries)
	_collect_dir(folder_abs, "media", disk_entries)
	for entry: Dictionary in disk_entries:
		on_disk[str(entry["rel"])] = entry
	var paid_assets: Array = assets.filter(
		func(asset: Dictionary) -> bool: return asset["pack"] == "paid"
	)
	var free_assets: Array = assets.filter(
		func(asset: Dictionary) -> bool: return asset["pack"] == "free"
	)
	return {
		"ok": true,
		"error": "",
		"cover_rel": cover_rel,
		"paid_assets": paid_assets,
		"free_assets": free_assets,
		"scripts_entries": _entries_for(paid_assets, on_disk),
		"video_entries": _entries_for(free_assets, on_disk),
	}


# The disk entries ({rel, abs, size}) whose file is in `files` ([{Name, …}]).
static func _entries_named(entries: Array, files: Array) -> Array:
	var names: Array = []
	for file: Dictionary in files:
		names.append(str(file["Name"]))
	return entries.filter(func(entry: Dictionary) -> bool: return names.has(str(entry["rel"])))


# ── Release ────────────────────────────────────────────────────────────────


# Stamps the revision this export releases, with the author's label and note, into the journey data that
# goes into the package. The journey's own folder is left as it is: its record of the release is written
# by _record_release once the package exists.
#
# `release` is what the author chose for it: {label, note, resets_progress, keep_notes,
# password_record}. A release that does not ask for players' progress to be reset still carries the
# newest reset an earlier release asked for.
#
# Every export also leaves the builder's notes (canvas comments, group frames) out of the packaged data
# unless the author asked to keep them; the journey's own folder keeps them either way.
static func _stamp_release(
	journey_data: Dictionary, folder_abs: String, release: Dictionary
) -> void:
	if not bool(release.get("keep_notes", false)):
		JourneyReleasePlan.leave_out_builder_notes(journey_data)
	var revision: int = JourneyRelease.revision_to_release(
		JourneyRelease.revision_in(journey_data), JourneyRelease.latest_released(folder_abs)
	)
	var reset_revision: int = (
		revision
		if bool(release.get("resets_progress", false))
		# Up to and including this revision: releasing it again must not take back a reset it was
		# already released with.
		else JourneyRelease.reset_revision_before(folder_abs, revision + 1)
	)
	JourneyRelease.stamp_release(
		journey_data,
		revision,
		str(release.get("label", "")),
		str(release.get("note", "")),
		reset_revision
	)


# The password record a locked package is sealed with: the one the release remembers
# (`release["password_record"]`, so every release of a journey unlocks with the same password without
# its author retyping it), else one made from a password typed for this export; {} for no password.
static func _password_record_for(release: Dictionary, typed_password: String) -> Dictionary:
	var remembered: Variant = release.get("password_record", {})
	if remembered is Dictionary and not (remembered as Dictionary).is_empty():
		return remembered
	return JourneySeal.password_record(typed_password)


# ── Release survey ───────────────────────────────────────────────────────────


# Reads what the release screen's preflight needs from a journey's folder, writing nothing:
# {ok, error, journey_data, files: [{Name, Size, Hash}], assets: [{rel, role, pack}], journey_bytes}.
# `files` is every file under content/ and media/; hashing them is what takes the time.
static func survey_for_release(journey_folder: String) -> Dictionary:
	var folder_abs: String = ProjectSettings.globalize_path(journey_folder)
	var journey_data: Dictionary = _read_json(folder_abs.path_join("journey.json"))
	if journey_data.is_empty():
		return _err("journey.json is missing, empty or malformed.")
	var entries: Array = []
	_collect_dir(folder_abs, "content", entries)
	_collect_dir(folder_abs, "media", entries)
	var files: Array = await _list_files(entries)
	# The journey data's size as it usually goes out, without the builder's notes. It is a small part
	# of any file's size, so the difference when notes are kept or the data is sealed is not shown.
	var as_packaged: Dictionary = journey_data.duplicate()
	JourneyReleasePlan.leave_out_builder_notes(as_packaged)
	return {
		"ok": true,
		"error": "",
		"journey_data": journey_data,
		"files": files,
		"assets": JourneyPackage.enumerate_assets(journey_data, _find_cover_rel(folder_abs)),
		"journey_bytes": JourneySeal.text_for_file(as_packaged).to_utf8_buffer().size(),
	}


# ── Master backup ────────────────────────────────────────────────────────────

const MASTER_PACK: String = "master"


# A journey from before ids has none until it is released or saved in the builder. Released first, it
# gets one here, written into its own file as well as the package: the builder then keeps it, and its
# later releases and updates carry the id the players' copies have. Leaves `journey_data` with its id.
# Returns "" or why the journey's file could not be given one (then nothing is released).
#
# One released by an older build already went out with an id the package was given and its own file
# never was; the release record kept it, and it is that id the journey takes, so players' copies match.
static func _give_the_journey_an_id(journey_data: Dictionary, folder_abs: String) -> String:
	if str(journey_data.get("JourneyId", "")).strip_edges() != "":
		return ""
	var journey_json_abs: String = folder_abs.path_join("journey.json")
	var on_disk: Dictionary = _read_json(journey_json_abs)
	if on_disk.is_empty():
		return "This journey's file could not be read. Nothing was released."
	var new_id: String = id_already_released(folder_abs)
	if new_id == "":
		new_id = JourneyData.new_journey_id()
	on_disk["JourneyId"] = new_id
	if not JourneySeal.write_file(journey_json_abs, on_disk):
		return "This journey's file could not be given its ID (is it open in another program?). Nothing was released."
	journey_data["JourneyId"] = new_id
	return ""


# The id the journey's newest release record went out with, or "" when there is none.
static func id_already_released(folder_abs: String) -> String:
	var released: Array[int] = JourneyRelease.released_revisions(folder_abs)
	for index: int in range(released.size() - 1, -1, -1):
		var record: Dictionary = JourneyRelease.read_record(folder_abs, released[index])
		var released_id: String = str(record.get("JourneyId", "")).strip_edges()
		if released_id != "":
			return released_id
	return ""


# Renditions are retired: one still installed is converted into an ordinary journey, never exported.
const RENDITION_NOT_EXPORTED: String = "A rendition can no longer be exported. Convert it into an ordinary journey first."


# Why a journey of this origin (JourneyUpdate.ORIGIN_*) cannot be backed up as a master, or "" when it
# can. A master backup restores the journey as its maker's own, so only the maker's copy has one.
static func master_backup_refusal(origin: String) -> String:
	match origin:
		JourneyUpdate.ORIGIN_MASTER:
			return ""
		JourneyUpdate.ORIGIN_INSTALLED:
			return "A master backup is only for a journey you made. This one was installed from a package."
	return "FHJ can't tell whether this journey was made here. Save it in the builder once, then back it up."


# Writes the author's own safekeeping copy of a journey: one unlocked file with everything in its
# folder, the builder's notes and the release records (and the remembered release choices) included.
# Importing it gives a journey made on that computer, with its release history, not an installed copy.
# It releases nothing: no revision is stamped and no record is written. Returns {ok, error}.
# Refused for a journey that was not made on this computer (master_backup_refusal).
static func export_master(
	journey_folder: String,
	out_abs: String,
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable()
) -> Dictionary:
	var folder_abs: String = ProjectSettings.globalize_path(journey_folder)
	var journey_data: Dictionary = _read_json(folder_abs.path_join("journey.json"))
	if journey_data.is_empty():
		return _err("journey.json is missing, empty or malformed.")
	if JourneyRendition.is_rendition(journey_data):
		return _err(RENDITION_NOT_EXPORTED)
	if bool(journey_data.get("Locked", false)):
		return _err("A locked journey can't be backed up as a master.")
	if str(journey_data.get("JourneyId", "")).strip_edges() == "":
		return _err("This journey has no ID yet. Save it in the builder once, then back it up.")
	var refusal: String = master_backup_refusal(JourneyUpdate.origin_of(folder_abs, journey_data))
	if refusal != "":
		return _err(refusal)

	var cover_rel: String = _find_cover_rel(folder_abs)
	var manifest: Dictionary = JourneyPackage.build_manifest(
		journey_data,
		JourneyPackage.enumerate_assets(journey_data, cover_rel),
		cover_rel,
		"embedded",
		MASTER_PACK
	)
	# A format an FHJ from before master backups refuses, so that build never installs one as an
	# ordinary copy with stray files in it.
	manifest["PackageFormat"] = JourneyPackage.UPDATE_PACKAGE_FORMAT
	var entries: Array = []
	_collect_dir(folder_abs, "content", entries)
	_collect_dir(folder_abs, "media", entries)
	manifest["Files"] = await _list_files(entries)
	_collect_dir(folder_abs, JourneyRelease.RECORDS_FOLDER, entries)
	return await _write_pack(out_abs, manifest, journey_data, entries, on_progress, should_cancel)


# Lists files as [{Name, Size, Hash}] from disk entries ({rel, abs, size}). The size and portable hash
# are how a file is recognised across revisions: a pooled file's name changes on every save, so the name
# cannot. The list goes into the package's manifest and into the release record.
static func _list_files(entries: Array) -> Array:
	var files: Array = []
	for entry: Dictionary in entries:
		(
			files
			. append(
				{
					"Name": str(entry["rel"]),
					"Size": int(entry["size"]),
					"Hash": JourneyPackage.portable_hash(str(entry["abs"])),
				}
			)
		)
		# Hashing reads up to 16 MB of each file, so let the window breathe between files.
		await (Engine.get_main_loop() as SceneTree).process_frame
	return files


# Writes the release record into the journey's folder and adds {revision, release_recorded} to an
# export's result. `packages` is [{pack, locked, files}], one per kind of pack written, with `files`
# from _list_files.
static func _record_release(
	export_result: Dictionary, folder_abs: String, journey_data: Dictionary, packages: Array
) -> Dictionary:
	var listed_packages: Array = []
	for package: Dictionary in packages:
		var listed: Dictionary = {
			"Pack": str(package["pack"]),
			"Locked": bool(package["locked"]),
			"Files": package["files"],
		}
		var password_record: Variant = package.get("password", {})
		if password_record is Dictionary and not (password_record as Dictionary).is_empty():
			listed["Password"] = password_record
		listed_packages.append(listed)
	var record: Dictionary = JourneyRelease.build_record(
		journey_data, Time.get_datetime_string_from_system(true), listed_packages
	)
	export_result["revision"] = JourneyRelease.revision_in(journey_data)
	export_result["release_recorded"] = JourneyRelease.write_record(folder_abs, record)
	return export_result


# ── Import ─────────────────────────────────────────────────────────────────


# Reads just the manifest (from the trailer index) without extracting anything, for the preview +
# dedupe. Returns JourneyPackage.parse_manifest's result, or an ok:false container-level error.
static func read_manifest(fhj_abs: String) -> Dictionary:
	var idx: Dictionary = _read_index(fhj_abs)
	if not bool(idx["ok"]):
		return idx
	var manifest: Variant = idx["manifest"]
	if not (manifest is Dictionary) or (manifest as Dictionary).is_empty():
		return _err("This file isn't an FHJ package (no manifest).")
	return JourneyPackage.parse_manifest(manifest)


# The rel paths a pack carries ("content/…", "media/…", "journey.json") — used to find which installed
# journey is missing a video pack's files, so recombination can target it even when a re-imported copy
# carries a different JourneyId.
static func pack_file_names(fhj_abs: String) -> Array:
	var idx: Dictionary = _read_index(fhj_abs)
	if not bool(idx["ok"]):
		return []
	var names: Array = []
	for fe: Variant in idx["files"]:
		if fe is Dictionary:
			names.append(str((fe as Dictionary)["name"]))
	return names


# Extracts an .fhj into a hidden staging folder, then atomically swaps it into journeys_dir/<folder_name>
# (mirrors the builder's stage-then-swap so a mid-extract failure never corrupts an existing journey).
# `new_id`, when set, restamps the installed journey.json's JourneyId (import-as-copy). Returns
# {ok, error, folder}.
static func install(
	fhj_abs: String,
	folder_name: String,
	new_id: String = "",
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable(),
	lock: bool = false
) -> Dictionary:
	var idx: Dictionary = _read_index(fhj_abs)
	if not bool(idx["ok"]):
		return idx

	var journeys_root: String = SettingsService.get_journeys_dir()
	# The whole journey is written beside the one it may replace before anything is swapped, so the
	# drive has to hold both for a moment.
	var bytes_to_write: int = 0
	for listed: Dictionary in idx["files"]:
		bytes_to_write += int(listed["size"])
	var space_left: int = _space_left_in(journeys_root)
	if space_left > 0 and space_left < bytes_to_write:
		return _err(
			(
				"Not enough disk space to install this journey: it needs %s and %s is free. Nothing was changed."
				% [String.humanize_size(bytes_to_write), String.humanize_size(space_left)]
			)
		)
	# Dot-prefixed so JourneyScanner skips a leftover staging folder if the app dies mid-extract.
	var staging: String = journeys_root + "/.~import_" + folder_name
	var staging_abs: String = ProjectSettings.globalize_path(staging)
	if DirAccess.dir_exists_absolute(staging_abs):
		JourneyData.delete_dir_recursive(staging_abs)
	DirAccess.make_dir_recursive_absolute(staging_abs)

	var r: Dictionary = await _extract_files(
		fhj_abs, idx["files"], staging_abs, on_progress, should_cancel
	)
	if not bool(r["ok"]):
		JourneyData.delete_dir_recursive(staging_abs)
		return r
	if _staged_seal_is_broken(staging_abs, idx["manifest"]):
		JourneyData.delete_dir_recursive(staging_abs)
		return _err(BROKEN_SEAL_IN_PACKAGE)

	# A scripts pack holds no scene video. Overwriting a copy that has its video keeps the videos the new
	# revision still uses, found by content as an update finds them; only new or changed ones are missing.
	var final_abs: String = ProjectSettings.globalize_path(journeys_root + "/" + folder_name)
	var video_files: Array = (
		(idx["manifest"] as Dictionary).get("VideoFiles", [])
		if idx["manifest"] is Dictionary
		else []
	)
	var carried_videos: Array = []
	if new_id == "" and not video_files.is_empty() and DirAccess.dir_exists_absolute(final_abs):
		# Every name becomes a path in the journey's folder, as for an update's list.
		for listed: Variant in video_files:
			if (
				not (listed is Dictionary)
				or not JourneyUpdate.is_safe_name(str((listed as Dictionary).get("Name", "")))
			):
				JourneyData.delete_dir_recursive(staging_abs)
				return _err("This package's list of its videos is damaged. Nothing was changed.")
		if not JourneyUpdate.repeated_names(video_files).is_empty():
			JourneyData.delete_dir_recursive(staging_abs)
			return _err("This package lists a video twice. Nothing was changed.")
		var still_used: Array = videos_still_used(
			final_abs, JourneyUpdate.read_installed(final_abs), video_files
		)
		for reused: Dictionary in still_used:
			carried_videos.append(str(reused["name"]))
		var carry_failure: String = await _carry_files(final_abs, staging_abs, still_used)
		if carry_failure != "":
			JourneyData.delete_dir_recursive(staging_abs)
			return _err(carry_failure)

	# Finalize the staged journey.json before it goes live: import-as-copy restamps the JourneyId; a paid
	# pack from before the sealed lock gets the old edit-lock flag. One read/write for both.
	_finalize_journey_json(staging_abs.path_join("journey.json"), new_id, lock, {}, new_id != "")
	_write_installed_record(staging_abs, idx["manifest"])
	if new_id != "":
		_mark_imported_as_a_copy(staging_abs)
	if not carried_videos.is_empty():
		# The copy's record lists the videos it kept, as a video pack's would, so a later update or
		# video pack knows they are there.
		var record: Dictionary = JourneyUpdate.read_installed(staging_abs)
		var packs: Array = record.get("Packs", [])
		if not packs.has("video"):
			packs.append("video")
		record["Packs"] = packs
		record["Files"] = JourneyUpdate.files_with(
			record.get("Files", []), JourneyUpdate.files_named(video_files, carried_videos)
		)
		JourneyUpdate.write_installed(staging_abs, record)
	# A master backup imported as a copy is a new journey with an id of its own. The release history
	# in the backup is the original's: updates made from it would carry the new id, and no player's
	# copy would accept them. So the copy starts with none.
	if new_id != "" and _is_master_backup(idx["manifest"]):
		JourneyData.delete_dir_recursive(staging_abs.path_join(JourneyRelease.RECORDS_FOLDER))

	# Swap the staging folder in. An installed journey it replaces is deleted only once the new one is
	# in place, so a replace that cannot go through leaves the old journey as it was.
	if not _swap_into_place(staging_abs, final_abs):
		JourneyData.delete_dir_recursive(staging_abs)
		return _err(
			"The journey's folder could not be written or replaced (is one of its files open in another program?). Nothing was changed."
		)
	return {
		"ok": true,
		"error": "",
		"folder": journeys_root + "/" + folder_name,
		# Scene videos a scripts pack's revision uses that the copy does not have: a video pack brings them.
		"videos_missing": video_files.size() - carried_videos.size(),
		# The ones the copy it replaced had, and that came along.
		"videos_kept": carried_videos.size(),
	}


# The videos of the installed copy at `final_abs` that a scripts pack listing `video_files` still uses,
# as [{name, from}] for _carry_files. Found by content in the copy's record of its files; failing that, a
# file on disk with the listed name and size is taken to be it: a video pack from before 1.0.0, or a
# copy from before installed records, left no list.
static func videos_still_used(final_abs: String, replaced: Dictionary, video_files: Array) -> Array:
	var still_used: Array = []
	var placed: Array = []
	var by_content: Dictionary = JourneyUpdate.plan_install(
		replaced.get("Files", []), video_files, []
	)
	for reused: Dictionary in by_content["reuse"]:
		if FileAccess.file_exists(final_abs.path_join(str(reused["from"]))):
			still_used.append(reused)
			placed.append(str(reused["name"]))
	for listed: Dictionary in video_files:
		var name: String = str(listed.get("Name", ""))
		var on_disk: String = final_abs.path_join(name)
		if (
			not placed.has(name)
			and FileAccess.file_exists(on_disk)
			and _file_size(on_disk) == int(listed.get("Size", -1))
		):
			still_used.append({"name": name, "from": name})
			placed.append(name)
	return still_used


# Puts files of the installed journey at `final_abs` into the staging folder of the one replacing it:
# `reused` is [{name, from}], the staged name and the installed name holding the same bytes. Each is
# linked where the drive allows it, copied otherwise. Returns "" or what went wrong; the caller deletes
# the staging folder on a failure.
static func _carry_files(final_abs: String, staging_abs: String, reused: Array) -> String:
	for carried: Dictionary in reused:
		var from_abs: String = final_abs.path_join(str(carried["from"]))
		var to_abs: String = staging_abs.path_join(str(carried["name"]))
		DirAccess.make_dir_recursive_absolute(to_abs.get_base_dir())
		# Never write onto a file that is already there: it could be a link made a moment ago, and a
		# copy onto a link writes through it into the installed journey.
		if FileAccess.file_exists(to_abs):
			return "This package names %s twice. Nothing was changed." % str(carried["name"])
		var linked: bool = (
			JourneyUpdate.is_plain_for_the_command_line(from_abs)
			and JourneyUpdate.is_plain_for_the_command_line(to_abs)
			and MediaPoolService.try_hardlink(from_abs, to_abs)
		)
		if not linked and DirAccess.copy_absolute(from_abs, to_abs) != OK:
			return (
				"Could not carry %s over (drive full?). Nothing was changed." % str(carried["name"])
			)
		await (Engine.get_main_loop() as SceneTree).process_frame
	return ""


static func _is_master_backup(raw_manifest: Variant) -> bool:
	return (
		raw_manifest is Dictionary
		and str((raw_manifest as Dictionary).get("Pack", "full")) == MASTER_PACK
	)


# Writes installed.json into a freshly installed journey folder: which revision it is, which pack it
# came from, and the package's own list of its files. A rendition's package is refused before this, and
# the check here keeps one from ever being recorded as an installed journey.
static func _write_installed_record(folder_abs: String, raw_manifest: Variant) -> void:
	if not (raw_manifest is Dictionary):
		return
	var manifest: Dictionary = raw_manifest
	if str(manifest.get("Type", "journey")) == "rendition":
		return
	# A master backup restores the author's own journey, which has no installed.json: that absence is
	# what makes it a journey made here and not an installed copy.
	if _is_master_backup(manifest):
		return
	JourneyUpdate.write_installed(
		folder_abs, JourneyUpdate.build_installed(manifest, [str(manifest.get("Pack", "full"))])
	)


# ── Update install ───────────────────────────────────────────────────────────


# Applies an update package to the installed journey in journeys_dir/<folder_name>. The caller has
# already checked that it applies (JourneyUpdate.check_applies).
#
# The new revision is assembled in a hidden staging folder: a file the copy already has is linked in
# from the installed folder (under its new name when the name changed), the rest come out of the package.
# Only then is the staging folder swapped in, so an update that fails or is interrupted leaves the
# installed revision as it was. The copy keeps its own JourneyId and its edit-lock.
# Returns {ok, error, folder}.
static func install_update(
	fhj_abs: String,
	folder_name: String,
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable()
) -> Dictionary:
	var idx: Dictionary = _read_index(fhj_abs)
	if not bool(idx["ok"]):
		return idx
	if not (idx["manifest"] is Dictionary):
		return _err("This file isn't an FHJ package (no manifest).")
	var manifest: Dictionary = idx["manifest"]
	var new_files: Array = manifest.get("Files", [])
	# Every listed name becomes a path inside the journey's folder. One that could point outside it
	# means the package is not one this app wrote.
	# A scripts update also lists the scene videos its revision uses, which it does not hold.
	var video_files: Array = manifest.get("VideoFiles", [])
	var every_listed_file: Array = new_files + video_files
	for listed: Variant in every_listed_file:
		if (
			not (listed is Dictionary)
			or not JourneyUpdate.is_safe_name(str((listed as Dictionary).get("Name", "")))
		):
			return _err("This update's file list is damaged. Import the journey's full package.")
	if not JourneyUpdate.repeated_names(every_listed_file).is_empty():
		return _err("This update lists a file twice. Import the journey's full package.")

	var journeys_root: String = SettingsService.get_journeys_dir()
	var final_abs: String = ProjectSettings.globalize_path(journeys_root + "/" + folder_name)
	var installed: Dictionary = JourneyUpdate.read_installed(final_abs)
	var installed_journey: Dictionary = _read_json(final_abs.path_join("journey.json"))
	if installed.is_empty() or installed_journey.is_empty():
		return _err("The installed journey could not be read.")

	var packaged_names: Array = []
	var packaged_files: Array = []  # the index entries to extract: journey.json and the new files
	for index_entry: Variant in idx["files"]:
		if index_entry is Dictionary:
			packaged_names.append(str((index_entry as Dictionary)["name"]))
			packaged_files.append(index_entry)
	if not packaged_names.has("journey.json"):
		return _err("This update has no journey.json in it.")

	var plan: Dictionary = JourneyUpdate.plan_install(
		installed.get("Files", []), new_files, packaged_names
	)
	for reused: Dictionary in plan["reuse"]:
		if not FileAccess.file_exists(final_abs.path_join(str(reused["from"]))):
			(plan["missing"] as Array).append(str(reused["name"]))
	if not (plan["missing"] as Array).is_empty():
		return _err(
			(
				"This update needs %d file(s) that your copy doesn't have. Import the journey's full package instead."
				% (plan["missing"] as Array).size()
			)
		)

	# A split journey's scene videos are not in its scripts update. The ones the copy already has are
	# carried over like any other file, under their new names; the rest wait for a video pack.
	var carried_videos: Array = []
	var video_plan: Dictionary = JourneyUpdate.plan_install(
		installed.get("Files", []), video_files, []
	)
	for reused: Dictionary in video_plan["reuse"]:
		if FileAccess.file_exists(final_abs.path_join(str(reused["from"]))):
			(plan["reuse"] as Array).append(reused)
			carried_videos.append(str(reused["name"]))

	var bytes_to_write: int = JourneyUpdate.size_of(new_files, plan["extract"])
	var space_left: int = _space_left_in(journeys_root)
	if space_left > 0 and space_left < bytes_to_write:
		return _err(
			(
				"Not enough disk space for this update: it needs %s and %s is free."
				% [String.humanize_size(bytes_to_write), String.humanize_size(space_left)]
			)
		)

	var staging_abs: String = ProjectSettings.globalize_path(
		journeys_root + "/.~import_" + folder_name
	)
	if DirAccess.dir_exists_absolute(staging_abs):
		JourneyData.delete_dir_recursive(staging_abs)
	DirAccess.make_dir_recursive_absolute(staging_abs)

	var extracted: Dictionary = await _extract_files(
		fhj_abs, packaged_files, staging_abs, on_progress, should_cancel
	)
	if not bool(extracted["ok"]):
		JourneyData.delete_dir_recursive(staging_abs)
		return extracted
	if _staged_seal_is_broken(staging_abs, manifest):
		JourneyData.delete_dir_recursive(staging_abs)
		return _err(BROKEN_SEAL_IN_PACKAGE)

	var carry_failure: String = await _carry_files(final_abs, staging_abs, plan["reuse"])
	if carry_failure != "":
		JourneyData.delete_dir_recursive(staging_abs)
		return _err(carry_failure)

	# The copy stays the copy it was: its own id (an import-as-copy has one of its own), its lock, and
	# for an import-as-copy the "(copy)" on its name. Its installed record says whether it was one.
	var imported_as_a_copy: bool = bool(installed.get(IMPORTED_AS_A_COPY_KEY, false))
	_finalize_journey_json(
		staging_abs.path_join("journey.json"),
		str(installed_journey.get("JourneyId", "")),
		bool(installed_journey.get("Locked", false)),
		installed_journey,
		imported_as_a_copy
	)
	var new_installed: Dictionary = JourneyUpdate.build_installed(
		manifest, installed.get("Packs", ["full"])
	)
	new_installed["Files"] = (new_files + JourneyUpdate.files_named(video_files, carried_videos))
	if imported_as_a_copy:
		new_installed[IMPORTED_AS_A_COPY_KEY] = true
	JourneyUpdate.write_installed(staging_abs, new_installed)

	if not _swap_into_place(staging_abs, final_abs):
		JourneyData.delete_dir_recursive(staging_abs)
		return _err(
			"The installed journey could not be replaced (is one of its files open in another program?). Nothing was changed."
		)
	return {
		"ok": true,
		"error": "",
		"folder": journeys_root + "/" + folder_name,
		# Scene videos this revision uses that the copy did not have: they come with a video pack.
		"videos_missing": video_files.size() - carried_videos.size(),
	}


# Puts a finished staging folder where a journey folder is (or is to be). The old folder is first moved
# aside, and deleted only once the new one is in place, so a folder that cannot be moved or replaced is
# left exactly as it was. Returns false when nothing was changed.
static func _swap_into_place(staging_abs: String, final_abs: String) -> bool:
	if not DirAccess.dir_exists_absolute(final_abs):
		return DirAccess.rename_absolute(staging_abs, final_abs) == OK
	# Dot-prefixed, like the staging folder, so the catalogue never lists it.
	var aside_abs: String = final_abs.get_base_dir().path_join(".~old_" + final_abs.get_file())
	if DirAccess.dir_exists_absolute(aside_abs):
		JourneyData.delete_dir_recursive(aside_abs)
	if DirAccess.rename_absolute(final_abs, aside_abs) != OK:
		return false
	if DirAccess.rename_absolute(staging_abs, final_abs) != OK:
		DirAccess.rename_absolute(aside_abs, final_abs)
		return false
	JourneyData.delete_dir_recursive(aside_abs)
	return true


# The free bytes on the drive holding `folder` (a user:// or absolute path). 0 or less means it can't
# be told: the engine answers 0 when the system will not say, and a drive that really is full fails
# at the first write, which the extractor reports.
static func _space_left_in(folder: String) -> int:
	var dir: DirAccess = DirAccess.open(folder)
	return -1 if dir == null else int(dir.get_space_left())


# ── Legacy ZIP import ────────────────────────────────────────────────────────
# Journeys were shared as plain zips of the journey folder before .fhj existed, and those archives are
# still out there. They carry no manifest, so one is DERIVED from the journey.json inside: that gives
# the import preview, the id-collision check and the installer the same shape they get from a real
# package, and none of that code needs to know a zip was involved.
#
# The engine's zip support is why .fhj is not a zip (see the header): ZIPReader has no streaming API and
# no ZIP64, so every entry is read whole into memory. That is survivable for the script-and-image
# journeys these archives tend to be, and is why `read_zip_journeys` reports the archive size for the
# caller to warn on.


# What is inside a journey zip: {ok, error, journeys: [{root, manifest}], archive_bytes, large}.
# One entry per journey.json found, each with a manifest built from that journey's own data.
static func read_zip_journeys(zip_abs: String) -> Dictionary:
	var reader: ZIPReader = ZIPReader.new()
	if reader.open(zip_abs) != OK:
		return _err("Could not open the zip (is the file complete?).")
	var files: PackedStringArray = reader.get_files()
	var roots: Array = JourneyZip.find_roots(files)
	if roots.is_empty():
		reader.close()
		return _err("No journey.json inside — this zip isn't a journey folder.")

	var journeys: Array = []
	for root: String in roots:
		var raw_json: PackedByteArray = reader.read_file(root + JourneyZip.JOURNEY_FILE)
		var journey_data: Dictionary = (
			JourneySeal.data_from_text(raw_json.get_string_from_utf8())["data"]
		)
		if journey_data.is_empty():
			continue  # a journey.json we can't read is not a journey we can offer
		# A rendition can no longer be imported, from any kind of file.
		if JourneyRendition.is_rendition(journey_data):
			continue
		# A manifest of its own, so the rest of the import flow sees a package like any other. Assets are
		# enumerated from the journey data exactly as an export would, which also means the preview's
		# counts come from the same code that produces them for .fhj.
		var cover_rel: String = _zip_cover_rel(files, root)
		var assets: Array = JourneyPackage.enumerate_assets(journey_data, cover_rel)
		var manifest: Dictionary = JourneyPackage.build_manifest(
			journey_data, assets, cover_rel, "embedded", "full"
		)
		var parsed: Dictionary = JourneyPackage.parse_manifest(manifest)
		if not bool(parsed.get("ok", false)):
			continue
		journeys.append({"root": root, "manifest": parsed})
	reader.close()
	if journeys.is_empty():
		return _err("The journey.json inside this zip could not be read.")

	var bytes: int = 0
	var f: FileAccess = FileAccess.open(zip_abs, FileAccess.READ)
	if f != null:
		bytes = f.get_length()
		f.close()
	return {
		"ok": true,
		"error": "",
		"journeys": journeys,
		"archive_bytes": bytes,
		"large": bytes >= JourneyZip.LARGE_ARCHIVE_BYTES,
	}


# The cover's path relative to a journey root, or "" — media/cover.<ext>, the same name find_cover_image
# looks for on disk.
static func _zip_cover_rel(files: PackedStringArray, root: String) -> String:
	for ext: String in COVER_EXTS:
		var rel: String = "media/cover." + ext
		for f: String in files:
			if f.replace("\\", "/") == root + rel:
				return rel
	return ""


# The engine cannot say how big a zip's files are unpacked. Video, which is most of a journey, hardly
# shrinks in a zip, so a zip holding one journey needs at least the archive's own size; for a zip of
# several, nothing tells how much of it one journey is, and the room is not checked beforehand.
const ZIP_SIZE_UNKNOWN: int = -1


# The size of the file at `abs_path` in bytes, or 0 when it can't be read.
static func file_size_of(abs_path: String) -> int:
	var file: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
	if file == null:
		return 0
	var size: int = file.get_length()
	file.close()
	return size


# Installs one journey out of a zip, staging then swapping exactly as `install` does so a failure part
# way through can never leave a half-written journey where a good one was. `root` comes from
# read_zip_journeys. Returns {ok, error, folder}.
# `bytes_needed` is the least room it needs on the drive, or ZIP_SIZE_UNKNOWN.
static func install_from_zip(
	zip_abs: String,
	root: String,
	folder_name: String,
	new_id: String = "",
	on_progress: Callable = Callable(),
	bytes_needed: int = ZIP_SIZE_UNKNOWN
) -> Dictionary:
	var reader: ZIPReader = ZIPReader.new()
	if reader.open(zip_abs) != OK:
		return _err("Could not open the zip (is the file complete?).")
	var entries: Array = JourneyZip.entries_under(reader.get_files(), root).filter(
		func(entry: Dictionary) -> bool: return is_installed_from_a_zip(str(entry["rel"]))
	)
	if entries.is_empty():
		reader.close()
		return _err("That journey's folder is empty inside the zip.")

	var journeys_root: String = SettingsService.get_journeys_dir()
	# `bytes_needed` is the caller's floor for the unpacked size (see ZIP_SIZE_UNKNOWN); a write that
	# still fails stops below.
	var space_left: int = _space_left_in(journeys_root)
	if bytes_needed > 0 and space_left > 0 and space_left < bytes_needed:
		reader.close()
		return _err(
			(
				"Not enough disk space to install this journey: it needs at least %s and %s is free. Nothing was changed."
				% [String.humanize_size(bytes_needed), String.humanize_size(space_left)]
			)
		)
	var staging: String = journeys_root + "/.~import_" + folder_name
	var staging_abs: String = ProjectSettings.globalize_path(staging)
	if DirAccess.dir_exists_absolute(staging_abs):
		JourneyData.delete_dir_recursive(staging_abs)
	DirAccess.make_dir_recursive_absolute(staging_abs)

	var done: int = 0
	for e: Dictionary in entries:
		var dst: String = staging_abs.path_join(str(e["rel"]))
		DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
		# Whole-entry read: the engine offers nothing else, which is the limitation the caller warned
		# about. A failure here is far more likely to be memory than disk.
		var data: PackedByteArray = reader.read_file(str(e["zip_path"]))
		if data.is_empty() and JourneyZip.must_have_bytes(str(e["rel"])):
			reader.close()
			JourneyData.delete_dir_recursive(staging_abs)
			return _err(UNREADABLE_IN_ZIP % str(e["rel"]))
		var out: FileAccess = FileAccess.open(dst, FileAccess.WRITE)
		var written: bool = out != null and out.store_buffer(data)
		if out != null:
			out.close()
		if not written:
			reader.close()
			JourneyData.delete_dir_recursive(staging_abs)
			return _err(
				(
					"Could not write %s (out of memory, or the drive is full?). Nothing was changed."
					% str(e["rel"])
				)
			)
		done += 1
		if on_progress.is_valid():
			on_progress.call(float(done) / float(entries.size()))
		if done % 8 == 0:
			await (Engine.get_main_loop() as SceneTree).process_frame
	reader.close()
	if _staged_seal_is_broken(staging_abs):
		JourneyData.delete_dir_recursive(staging_abs)
		return _err(BROKEN_SEAL_IN_PACKAGE)

	# An archive shared between two people can carry the same JourneyId twice; import-as-copy restamps it
	# through the same path a package does. No lock: these predate paid packs.
	# The journey.json stands in for a manifest here: it has the id and revision the record needs, read
	# before a copy is given its new id.
	_write_installed_record(staging_abs, _read_json(staging_abs.path_join("journey.json")))
	if new_id != "":
		_mark_imported_as_a_copy(staging_abs)
	_finalize_journey_json(staging_abs.path_join("journey.json"), new_id, false, {}, new_id != "")

	# The installed journey it replaces is removed only once the new one is in place, as for a package.
	var final_abs: String = ProjectSettings.globalize_path(journeys_root + "/" + folder_name)
	if not _swap_into_place(staging_abs, final_abs):
		JourneyData.delete_dir_recursive(staging_abs)
		return _err(
			"The journey's folder could not be written or replaced (is one of its files open in another program?). Nothing was changed."
		)
	return {"ok": true, "error": "", "folder": journeys_root + "/" + folder_name}


# A file the zip reader gave nothing for (JourneyZip.must_have_bytes). Written as it came, it would be an
# empty video or script in a journey that looks installed.
const UNREADABLE_IN_ZIP: String = "%s could not be read from the zip: it is over 2 GB, or packed in a way the app cannot unpack. Nothing was changed.\n\nUnpack the zip into your journeys folder with your usual archive tool, or ask the author for an .fhj."


# Whether a file found in a journey's folder inside a zip is installed with it. The release records (and
# the release choices kept with them) and the installed record are the zipping computer's account of
# the journey, not the journey: a copy installed here gets an installed record of its own, and release
# history moves between computers only in a master backup.
static func is_installed_from_a_zip(rel: String) -> bool:
	if rel == JourneyUpdate.INSTALLED_FILE:
		return false
	return not rel.begins_with(JourneyRelease.RECORDS_FOLDER + "/")


# Merges a VIDEO pack's files directly into an already-installed journey folder — the recombination
# step: the scripts pack installed the journey with empty video slots, this drops the free video +
# cover into the same content/ + media/ (matched by their shared pooled rel paths). Additive; it never
# touches journey.json (a video pack has none). Returns {ok, error}.
static func merge_media(
	fhj_abs: String,
	target_folder: String,
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable()
) -> Dictionary:
	var idx: Dictionary = _read_index(fhj_abs)
	if not bool(idx["ok"]):
		return idx
	var target_abs: String = ProjectSettings.globalize_path(target_folder)
	if not DirAccess.dir_exists_absolute(target_abs):
		return _err("The target journey folder is missing.")
	return await _extract_files(fhj_abs, idx["files"], target_abs, on_progress, should_cancel)


# Adds a VIDEO pack to an installed split journey, matching each video to the journey's own list of its
# scene videos BY CONTENT. A pooled file's name changes with every save, so a video pack from another
# revision holds the same videos under other names; each is written under the name the installed
# revision uses. Videos the journey does not use are left in the pack.
#
# Falls back to merge_media (match by name) when either side has no file list: a pack or an install
# from before revisions, or a rendition.
# Returns {ok, error, by_content, placed, lacking}: `placed` videos written, `lacking` videos the
# journey uses that are still not on disk.
static func merge_video(
	fhj_abs: String,
	target_folder: String,
	on_progress: Callable = Callable(),
	should_cancel: Callable = Callable()
) -> Dictionary:
	var idx: Dictionary = _read_index(fhj_abs)
	if not bool(idx["ok"]):
		return idx
	var target_abs: String = ProjectSettings.globalize_path(target_folder)
	if not DirAccess.dir_exists_absolute(target_abs):
		return _err("The target journey folder is missing.")
	var installed: Dictionary = JourneyUpdate.read_installed(target_abs)
	var wanted: Array = installed.get("VideoFiles", [])
	var raw_manifest: Variant = idx["manifest"]
	var pack_files: Array = (
		(raw_manifest as Dictionary).get("Files", []) if raw_manifest is Dictionary else []
	)
	if wanted.is_empty() or pack_files.is_empty():
		var by_name: Dictionary = await merge_media(
			fhj_abs, target_folder, on_progress, should_cancel
		)
		by_name["by_content"] = false
		return by_name

	var present_names: Array = []
	for file: Dictionary in wanted:
		var name: String = str(file.get("Name", ""))
		if not JourneyUpdate.is_safe_name(name):
			return _err("The installed journey's list of its videos is damaged. Import it again.")
		if (
			FileAccess.file_exists(target_abs.path_join(name))
			and _file_size(target_abs.path_join(name)) == int(file.get("Size", -1))
		):
			present_names.append(name)
	var plan: Dictionary = JourneyUpdate.plan_video_fill(wanted, pack_files, present_names)

	var index_entry_of: Dictionary = {}  # the pack's name for a file → its index entry
	for index_entry: Variant in idx["files"]:
		if index_entry is Dictionary:
			index_entry_of[str((index_entry as Dictionary)["name"])] = index_entry
	var to_extract: Array = []
	var placed_names: Array = []
	for placement: Dictionary in plan["place"]:
		if not index_entry_of.has(str(placement["from"])):
			(plan["lacking"] as Array).append(str(placement["name"]))
			continue
		var renamed_entry: Dictionary = (
			(index_entry_of[str(placement["from"])] as Dictionary).duplicate()
		)
		renamed_entry["name"] = str(placement["name"])
		to_extract.append(renamed_entry)
		placed_names.append(str(placement["name"]))

	var extracted: Dictionary = await _extract_files(
		fhj_abs, to_extract, target_abs, on_progress, should_cancel
	)
	if not bool(extracted["ok"]):
		return extracted
	# The copy's record lists every video it now holds, so a later update knows it can carry them over.
	var held_names: Array = present_names + placed_names
	if not held_names.is_empty():
		var packs: Array = installed.get("Packs", [])
		if not packs.has("video"):
			packs.append("video")
		installed["Packs"] = packs
		installed["Files"] = JourneyUpdate.files_with(
			installed.get("Files", []), JourneyUpdate.files_named(wanted, held_names)
		)
		JourneyUpdate.write_installed(target_abs, installed)
	return {
		"ok": true,
		"error": "",
		"by_content": true,
		"placed": placed_names.size(),
		"lacking": (plan["lacking"] as Array).size(),
	}


# Streams each indexed file out of the pack into dest_abs/<name> (chunked, low memory). Shared by
# install (into a staging folder) and merge_media (into a live journey folder).
static func _extract_files(
	fhj_abs: String, files: Array, dest_abs: String, on_progress: Callable, should_cancel: Callable
) -> Dictionary:
	var pack: FileAccess = FileAccess.open(fhj_abs, FileAccess.READ)
	if pack == null:
		return _err("Could not open the package.")

	var total: int = 0
	for fe: Dictionary in files:
		total += int(fe["size"])
	total = maxi(1, total)

	var done: int = 0
	var since_yield: int = 0
	for fe: Dictionary in files:
		if should_cancel.is_valid() and should_cancel.call():
			pack.close()
			return _err("cancelled")
		var name: String = str(fe["name"])
		if name.begins_with("/") or name.contains(".."):
			continue  # path-traversal guard — a package entry can only land inside the target folder
		var dst_abs: String = dest_abs.path_join(name)
		DirAccess.make_dir_recursive_absolute(dst_abs.get_base_dir())
		var out: FileAccess = FileAccess.open(dst_abs, FileAccess.WRITE)
		if out == null:
			pack.close()
			return _err("Could not write %s (drive full or write-protected?)." % name)
		pack.seek(int(fe["offset"]))
		var remaining: int = int(fe["size"])
		while remaining > 0:
			var n: int = mini(CHUNK, remaining)
			var chunk: PackedByteArray = pack.get_buffer(n)
			# A short read is a damaged package; a failed write is a full or failing drive. Either
			# way the file being written is incomplete, and the caller must not put it into use.
			var failure: String = ""
			if chunk.size() != n:
				failure = "The package is damaged: %s is cut short." % name
			elif not out.store_buffer(chunk):
				failure = "Could not write %s (drive full or write-protected?)." % name
			if failure != "":
				out.close()
				pack.close()
				# Half a file must not be left looking like a whole one.
				DirAccess.remove_absolute(dst_abs)
				return _err(failure)
			remaining -= n
			done += n
			since_yield += n
			if on_progress.is_valid():
				on_progress.call(float(done) / float(total))
			if since_yield >= YIELD_BYTES:
				since_yield = 0
				await (Engine.get_main_loop() as SceneTree).process_frame
		out.close()
	pack.close()
	if on_progress.is_valid():
		on_progress.call(1.0)
	return {"ok": true, "error": ""}


# Post-install touch-ups to an on-disk journey.json: `new_id` restamps the JourneyId (import-as-copy, and an
# update keeping the copy's own id); `lock` keeps the copy locked; `as_a_copy` names it "<name> (copy)"
# (copy_name). Reads/writes once; a no-op when none applies.
#
# A sealed journey is written back sealed. A plain one that is to be locked is sealed like `locked_like`
# (the installed copy an update replaces) when that copy was sealed, with the same password; otherwise
# it gets the old plain-text lock flag, which is what a scripts pack from before the sealed lock, and
# an update to a copy locked that way, have always had.
static func _finalize_journey_json(
	journey_json_abs: String,
	new_id: String,
	lock: bool,
	locked_like: Dictionary = {},
	as_a_copy: bool = false
) -> void:
	if new_id == "" and not lock and not as_a_copy:
		return
	var data: Dictionary = _read_json(journey_json_abs)
	if data.is_empty():
		return
	if new_id != "":
		data["JourneyId"] = new_id
	if as_a_copy:
		data["Name"] = copy_name(str(data.get("Name", "")))
	if lock and not JourneySeal.is_sealed(data):
		if JourneySeal.is_sealed(locked_like):
			JourneySeal.mark_sealed(data, JourneySeal.password_record_of(locked_like))
		else:
			data["Locked"] = true
	JourneySeal.write_file(journey_json_abs, data)


# The name a journey imported as a copy is given, so its card can be told from the original's. A name
# that already says so (a package made from a copy) is left as it is.
static func copy_name(name: String) -> String:
	var trimmed: String = name.strip_edges()
	if trimmed.ends_with(COPY_SUFFIX):
		return trimmed
	return (trimmed if trimmed != "" else "Journey") + COPY_SUFFIX


const COPY_SUFFIX: String = " (copy)"
# Set in installed.json on a journey imported as a copy, so its updates keep its "(copy)" name.
const IMPORTED_AS_A_COPY_KEY: String = "ImportedAsCopy"


static func _mark_imported_as_a_copy(folder_abs: String) -> void:
	var installed: Dictionary = JourneyUpdate.read_installed(folder_abs)
	if installed.is_empty():
		return  # a master backup keeps no installed record
	installed[IMPORTED_AS_A_COPY_KEY] = true
	JourneyUpdate.write_installed(folder_abs, installed)


# Whether the journey.json just taken out of a package is a sealed one that was altered or damaged, or
# a plain one in a package whose manifest says it is locked (the sealed data was swapped for plain).
static func _staged_seal_is_broken(staging_abs: String, raw_manifest: Variant = {}) -> bool:
	var staged: Dictionary = JourneySeal.read_file(staging_abs.path_join("journey.json"))
	if bool(staged["broken"]):
		return true
	var package_is_locked: bool = (
		raw_manifest is Dictionary and bool((raw_manifest as Dictionary).get("Sealed", false))
	)
	return package_is_locked and not JourneySeal.is_sealed(staged["data"])


const BROKEN_SEAL_IN_PACKAGE: String = "This package's locked journey data has been altered or damaged, so it was not installed. Download the package again."

# ── Container I/O ────────────────────────────────────────────────────────────


# Writes one .fhj: header, journey.json (from `journey_data`; skipped when empty — the video pack),
# each entry's raw bytes (chunked), then the JSON index + trailer. `on_progress` reports 0–1 of this
# file. Shared by the self-contained and split exports.
static func _write_pack(
	out_abs: String,
	manifest: Dictionary,
	journey_data: Dictionary,
	entries: Array,
	on_progress: Callable,
	should_cancel: Callable
) -> Dictionary:
	var journey_bytes: PackedByteArray = PackedByteArray()
	if not journey_data.is_empty():
		# Sealed when the data is marked sealed (a locked package), plain JSON otherwise.
		journey_bytes = JourneySeal.text_for_file(journey_data).to_utf8_buffer()
		if journey_bytes.is_empty():
			return _err("The journey's data could not be written into the package.")

	var total: int = journey_bytes.size()
	for e: Dictionary in entries:
		total += int(e["size"])
	total = maxi(1, total)

	var pack: FileAccess = FileAccess.open(out_abs, FileAccess.WRITE)
	if pack == null:
		return _err("Could not create %s (drive full or write-protected?)." % out_abs.get_file())

	pack.store_buffer(MAGIC.to_utf8_buffer())  # head magic (identification; trailer magic is authoritative)
	pack.store_32(CONTAINER_FORMAT)

	var files: Array = []  # [{name, offset, size}]
	var done: int = 0

	if not journey_bytes.is_empty():
		var joff: int = pack.get_position()
		pack.store_buffer(journey_bytes)
		files.append({"name": "journey.json", "offset": joff, "size": journey_bytes.size()})
		done += journey_bytes.size()
		if on_progress.is_valid():
			on_progress.call(float(done) / float(total))

	# The files themselves, which is nearly all the bytes, are copied on a thread of their own (PackCopy)
	# so the app keeps drawing; this waits a frame at a time, moving the progress bar, until it is done.
	var copy: PackCopy = PackCopy.new(pack, entries, out_abs)
	if copy.start() != OK:
		pack.close()
		DirAccess.remove_absolute(out_abs)
		return _err("The package could not be written (no thread to copy with).")
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	while copy.is_running():
		await tree.process_frame
		if should_cancel.is_valid() and should_cancel.call():
			copy.cancel()
		if on_progress.is_valid():
			on_progress.call(float(done + copy.copied_bytes()) / float(total))
	var copied: Dictionary = copy.finish()
	if not bool(copied["ok"]):
		pack.close()
		DirAccess.remove_absolute(out_abs)
		return _err(str(copied["error"]))
	files.append_array(copied["files"])

	# Trailer: the index (manifest + file table) at a recorded offset, then offset/len/magic so a reader
	# can find it from the end without scanning.
	var index_bytes: PackedByteArray = (
		JSON.stringify({"manifest": manifest, "files": files}).to_utf8_buffer()
	)
	var index_offset: int = pack.get_position()
	pack.store_buffer(index_bytes)
	pack.store_64(index_offset)
	pack.store_64(index_bytes.size())
	pack.store_buffer(MAGIC.to_utf8_buffer())
	# The head, the journey data and the index are written here; a write of any of them that failed
	# leaves a package that can't be read.
	var write_failed: bool = pack.get_error() != OK
	pack.close()
	if write_failed:
		DirAccess.remove_absolute(out_abs)
		return _err("Could not write the package (is the drive full?).")
	if on_progress.is_valid():
		on_progress.call(1.0)
	return {"ok": true, "error": ""}


# Reads the trailer index of an .fhj. Returns {ok, manifest, files} or {ok:false, error}.
static func _read_index(fhj_abs: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(fhj_abs, FileAccess.READ)
	if f == null:
		return _err("Could not open the package (is it a valid .fhj file?).")
	var size: int = f.get_length()
	if size < TRAILER_SIZE:
		f.close()
		return _err("This file isn't an FHJ package.")
	f.seek(size - TRAILER_SIZE)
	var index_offset: int = f.get_64()
	var index_len: int = f.get_64()
	var magic: PackedByteArray = f.get_buffer(8)
	if magic != MAGIC.to_utf8_buffer():
		f.close()
		return _err("This file isn't an FHJ package.")
	if index_offset < 0 or index_len < 0 or index_offset + index_len > size - TRAILER_SIZE:
		f.close()
		return _err("The package index is out of range (file corrupt or truncated).")
	f.seek(index_offset)
	var index_bytes: PackedByteArray = f.get_buffer(index_len)
	f.close()
	var parser: JSON = JSON.new()
	if parser.parse(index_bytes.get_string_from_utf8()) != OK or not (parser.data is Dictionary):
		return _err("The package index is corrupt.")
	var index: Dictionary = parser.data
	# The files are stored before the index. An entry that says otherwise would have the extractor read
	# past the file's end for as many bytes as it claims.
	if not index_entries_are_in_range(index.get("files", []), index_offset):
		return _err("The package index is out of range (file corrupt or truncated).")
	return {"ok": true, "manifest": index.get("manifest", {}), "files": index.get("files", [])}


# Whether every entry of a package's file list ([{name, offset, size}]) lies inside the part of the
# package that holds the files: the bytes before `data_end`, where its index starts.
static func index_entries_are_in_range(files: Variant, data_end: int) -> bool:
	if not (files is Array):
		return false
	for entry: Variant in files:
		if not (entry is Dictionary):
			return false
		var listed: Dictionary = entry
		if not (listed.get("name") is String):
			return false
		var offset: Variant = listed.get("offset")
		var size: Variant = listed.get("size")
		if not (offset is int or offset is float) or not (size is int or size is float):
			return false
		# Compared without adding the two, so a pair of enormous numbers cannot wrap round to a small one.
		if int(offset) < 0 or int(size) < 0:
			return false
		if int(offset) > data_end or int(size) > data_end - int(offset):
			return false
	return true


# ── Helpers ────────────────────────────────────────────────────────────────


# The disk entries ({rel, abs, size}) for a set of assets, skipping any whose file isn't on disk.
static func _entries_for(assets: Array, disk: Dictionary) -> Array:
	var out: Array = []
	for a: Dictionary in assets:
		var rel: String = str(a["rel"])
		if disk.has(rel):
			out.append(disk[rel])
	return out


# The journey's cover rel ("media/cover.<ext>") or "" — cover isn't stored in journey.json, it's the
# file JourneyScanner.find_cover_image globs for, so packaging finds it the same way.
static func _find_cover_rel(folder_abs: String) -> String:
	var media_abs: String = folder_abs.path_join("media")
	for ext: String in COVER_EXTS:
		if FileAccess.file_exists(media_abs.path_join("cover." + ext)):
			return "media/cover." + ext
	return ""


# Appends {rel, abs, size} for every file directly under folder_abs/<sub>. No-op if the dir is absent
# (a storyboard-only journey may have no content/, etc.).
static func _collect_dir(folder_abs: String, sub: String, entries: Array) -> void:
	var dir_abs: String = folder_abs.path_join(sub)
	var d: DirAccess = DirAccess.open(dir_abs)
	if d == null:
		return
	d.list_dir_begin()
	var name: String = d.get_next()
	while name != "":
		if not d.current_is_dir():
			var abs: String = dir_abs.path_join(name)
			entries.append({"rel": sub + "/" + name, "abs": abs, "size": _file_size(abs)})
		name = d.get_next()
	d.list_dir_end()


static func _file_size(abs: String) -> int:
	var f: FileAccess = FileAccess.open(abs, FileAccess.READ)
	if f == null:
		return 0
	var s: int = f.get_length()
	f.close()
	return s


# Reads a journey.json, sealed or plain. {} when it is missing, malformed, or a sealed one that was
# altered.
static func _read_json(abs: String) -> Dictionary:
	return JourneySeal.read_file(abs)["data"]


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}
