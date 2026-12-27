class_name LastPlayed
extends RefCounted

# Remembers the journey the player last started from the catalogue, so the main menu can show it.
# One small file; nothing here knows about saves or scores.

const RECORD_PATH: String = "user://last_played.json"


# Records `journey` (a catalogue journey: folder, folder_name, title, cover_path) as the last played.
static func remember(journey: Dictionary) -> void:
	var folder: String = str(journey.get("folder", ""))
	if folder == "":
		return
	var record: Dictionary = {
		"folder": folder,
		"folder_name": str(journey.get("folder_name", "")),
		"title": str(journey.get("title", "")),
		"cover_path": str(journey.get("cover_path", "")),
	}
	var file: FileAccess = FileAccess.open(RECORD_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(record))


# The last-played journey's record, or {} when nothing was played yet or its folder is gone.
static func read() -> Dictionary:
	if not FileAccess.file_exists(RECORD_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECORD_PATH))
	if not parsed is Dictionary:
		return {}
	var record: Dictionary = parsed
	if not DirAccess.dir_exists_absolute(str(record.get("folder", ""))):
		return {}
	return record
