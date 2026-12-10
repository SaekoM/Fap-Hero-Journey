class_name DiagnosticsExport
extends RefCounted

## Writes a player's diagnostics to one .zip they can attach to a message (OPTIONS → ABOUT → SUPPORT): the
## logs of the last sessions, the settings without their keys, a summary of the system and the devices, and
## the record of the run played last. The app sends nothing anywhere: the player does, if they choose to.
##
## DiagnosticsReport holds the rules (what is taken out, how the pages read); this reads the files, asks the
## services, and writes the zip.

const LOGS_DIR: String = "user://logs"
const SUMMARY_FILE: String = "summary.txt"
const SETTINGS_FILE: String = "settings.cfg"
const LAST_RUN_FILE: String = "last_run.json"


# Writes the zip into `folder_abs`. {ok: bool, path: String (the zip), error: String}.
static func write_to(folder_abs: String) -> Dictionary:
	var path: String = folder_abs.path_join(
		DiagnosticsReport.zip_name(Time.get_datetime_dict_from_system())
	)
	var user_name: String = _user_name()
	var zip: ZIPPacker = ZIPPacker.new()
	if zip.open(path) != OK:
		return {"ok": false, "path": path, "error": "The file could not be created."}
	var wrote_all: bool = _add(zip, SUMMARY_FILE, _summary(user_name))
	wrote_all = (
		_add(
			zip,
			SETTINGS_FILE,
			DiagnosticsReport.without_user_name(
				DiagnosticsReport.settings_without_secrets(_text_of(SettingsService.SETTINGS_PATH)),
				user_name
			)
		)
		and wrote_all
	)
	wrote_all = (
		_add(
			zip,
			LAST_RUN_FILE,
			DiagnosticsReport.without_user_name(JSON.stringify(_last_run(), "\t"), user_name)
		)
		and wrote_all
	)
	for log_name: String in _log_names():
		wrote_all = (
			_add(
				zip,
				"logs/" + log_name,
				DiagnosticsReport.without_user_name(
					DiagnosticsReport.without_keys_in_addresses(
						_text_of(LOGS_DIR.path_join(log_name))
					),
					user_name
				)
			)
			and wrote_all
		)
	zip.close()
	if not wrote_all:
		return {"ok": false, "path": path, "error": "Part of the file could not be written."}
	return {"ok": true, "path": path, "error": ""}


# Where the zip goes: the player's Downloads folder, or Documents, or FHJ's own data folder when the system
# names neither.
static func destination_folder() -> String:
	for place: OS.SystemDir in [OS.SYSTEM_DIR_DOWNLOADS, OS.SYSTEM_DIR_DOCUMENTS]:
		var folder: String = OS.get_system_dir(place)
		if folder != "" and DirAccess.dir_exists_absolute(folder):
			return folder
	return OS.get_user_data_dir()


static func _add(zip: ZIPPacker, name_in_zip: String, text: String) -> bool:
	if zip.start_file(name_in_zip) != OK:
		return false
	var written: Error = zip.write_file(text.to_utf8_buffer())
	zip.close_file()
	return written == OK


static func _text_of(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


static func _log_names() -> Array:
	var names: Array = []
	for file_name: String in DirAccess.get_files_at(LOGS_DIR):
		if file_name.get_extension() == "log":
			names.append(file_name)
	names.sort()
	return names


static func _user_name() -> String:
	for variable: String in ["USERNAME", "USER"]:
		if OS.get_environment(variable) != "":
			return OS.get_environment(variable)
	return ""


static func _summary(user_name: String) -> String:
	var memory_gb: float = float(OS.get_memory_info().get("physical", 0)) / 1073741824.0
	var screen: Vector2i = DisplayServer.screen_get_size()
	var window: Vector2i = DisplayServer.window_get_size()
	var facts: Array = [
		["Fap Hero Journey", UpdateService.current_version()],
		["Exported", Time.get_datetime_string_from_system(false, true)],
		["System", DiagnosticsReport.system_name(OS.get_name(), OS.get_version())],
		["Processor", "%s (%d threads)" % [OS.get_processor_name(), OS.get_processor_count()]],
		["Memory", "%.1f GB" % memory_gb],
		[
			"Graphics card",
			(
				"%s (%s)"
				% [
					RenderingServer.get_video_adapter_name(),
					RenderingServer.get_video_adapter_vendor(),
				]
			)
		],
		[
			"Renderer",
			(
				"%s, %s %s"
				% [
					RenderingServer.get_current_rendering_method(),
					RenderingServer.get_current_rendering_driver_name(),
					RenderingServer.get_video_adapter_api_version(),
				]
			)
		],
		["Screen", "%d x %d" % [screen.x, screen.y]],
		["Window", "%d x %d" % [window.x, window.y]],
		["Language", TranslationServer.get_locale()],
		["Journeys folder", SettingsService.get_journeys_dir()],
		["Serial device", _yes_or_no(SerialDeviceService.SerialConnected)],
		["Intiface", _yes_or_no(ButtplugService.BpConnected)],
		["Handy (WiFi)", _yes_or_no(HandyService.is_connected_ok())],
		[
			"Autoblow",
			(
				"connected (%s)" % AutoblowService.device_name()
				if AutoblowService.is_connected_ok()
				else "not connected"
			)
		],
	]
	return DiagnosticsReport.without_user_name(DiagnosticsReport.summary_text(facts), user_name)


static func _yes_or_no(connected: bool) -> String:
	return "connected" if connected else "not connected"


# The run played last on this PC, with the journey it was a run of and whether a run is saved there:
# {journey_folder, title, revision, run, saved_run: {exists, saved_at, current_node}}. {} when no run has
# been recorded.
static func _last_run() -> Dictionary:
	var boards: Array = []
	for file_name: String in DirAccess.get_files_at(ScoreboardService.SCOREBOARD_DIR):
		if file_name.get_extension() != "json":
			continue
		var board: Variant = JSON.parse_string(
			_text_of(ScoreboardService.SCOREBOARD_DIR.path_join(file_name))
		)
		if board is Dictionary:
			(
				boards
				. append(
					{
						"folder": str((board as Dictionary).get("journey_folder", "")),
						"runs": (board as Dictionary).get("runs", []),
					}
				)
			)
	var latest: Dictionary = DiagnosticsReport.latest_run(boards)
	if latest.is_empty():
		return {}
	var folder: String = str(latest["folder"])
	var journey_data: Dictionary = {}
	if folder != "":
		journey_data = JourneyScanner._read_raw_json(
			SettingsService.get_journeys_dir().path_join(folder)
		)
	var saved_run: Dictionary = JourneySaveService.read_save(folder)
	return {
		"journey_folder": folder,
		"title": str(journey_data.get("Name", "")),
		"revision": JourneyRelease.revision_in(journey_data),
		"run": DiagnosticsReport.with_whole_numbers(latest["run"]),
		"saved_run":
		{
			"exists": not saved_run.is_empty(),
			"saved_at": str(saved_run.get("saved_at", "")),
			"current_node": str(saved_run.get("current_node", "")),
		},
	}
