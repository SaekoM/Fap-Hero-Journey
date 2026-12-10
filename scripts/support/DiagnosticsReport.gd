class_name DiagnosticsReport
extends RefCounted

## The rules of a diagnostics export (OPTIONS → ABOUT → SUPPORT): what is taken out of a player's files before
## they leave the PC, and how the report's own pages read. Pure: no files, no autoloads. DiagnosticsExport
## gathers the files and writes the zip.

# What a removed value is replaced with.
const REMOVED: String = "<removed>"
# What stands in for the player's user name in a path.
const USER_PLACEHOLDER: String = "<user>"
# A setting holds a secret when its name is one of these, ends in "_" + one of them, or contains one of the
# longer words. The Handy connection key and the Stash API key are the two there are today; the rule is by
# name so that a key added later is taken out without anyone remembering this file.
const SECRET_NAME_ENDINGS: Array[String] = ["key", "token", "password", "secret"]
const WINDOWS_11_FIRST_BUILD: int = 22000


# The settings file with every secret's value replaced. Section headers, comments and every other line are
# kept as they are.
static func settings_without_secrets(settings_text: String) -> String:
	var kept: PackedStringArray = PackedStringArray()
	for line: String in settings_text.split("\n"):
		var equals_at: int = line.find("=")
		if equals_at > 0 and is_secret_name(line.substr(0, equals_at)):
			kept.append('%s="%s"' % [line.substr(0, equals_at), REMOVED])
		else:
			kept.append(line)
	return "\n".join(kept)


# Whether a setting called `setting_name` holds a secret.
static func is_secret_name(setting_name: String) -> bool:
	var name: String = setting_name.strip_edges().to_lower()
	for ending: String in SECRET_NAME_ENDINGS:
		if name == ending or name.ends_with("_" + ending):
			return true
	return false


# `text` with the player's user name taken out of every path in it: the folder after "Users" (Windows,
# macOS) or "home" (Linux), whichever way its slashes lean and however often a log doubled them. The name
# anywhere else (a journey called after it, say) is left alone.
static func without_user_name(text: String, user_name: String) -> String:
	var name: String = user_name.strip_edges()
	if name == "":
		return text
	var pattern: RegEx = RegEx.create_from_string(
		"(?i)((?:users|home)[\\\\/]+)%s(?=[\\\\/\"'\\s]|$)" % _literal_in_a_pattern(name)
	)
	if pattern == null or not pattern.is_valid():
		return text
	return pattern.sub(text, "$1" + USER_PLACEHOLDER, true)


# `text` with the value of any key carried in a web address taken out ("...?apikey=abc" becomes
# "...?apikey=<removed>"). FHJ does not log such addresses; this is for the day something does.
static func without_keys_in_addresses(text: String) -> String:
	var pattern: RegEx = RegEx.create_from_string(
		"(?i)([?&](?:api_?key|key|token|password|secret)=)[^&\\s\"']+"
	)
	return pattern.sub(text, "$1" + REMOVED, true)


# The summary page: one "Label: value" line for each [label, value] pair, in their order.
static func summary_text(facts: Array) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for fact: Array in facts:
		lines.append("%s: %s" % [str(fact[0]), str(fact[1])])
	return "\n".join(lines) + "\n"


# The run played last among the scoreboards' runs: {folder, run}, or {} when nothing has been played.
# `boards` is [{folder: String, runs: Array}]; a run's date is a sortable date and time.
static func latest_run(boards: Array) -> Dictionary:
	var latest: Dictionary = {}
	var latest_date: String = ""
	for board: Dictionary in boards:
		for run: Variant in board.get("runs", []):
			if not (run is Dictionary):
				continue
			var date: String = str((run as Dictionary).get("date", ""))
			if date > latest_date:
				latest_date = date
				latest = {"folder": str(board.get("folder", "")), "run": run}
	return latest


# The system as a player would name it. Windows 11 still calls itself version 10.0; it is told apart by its
# build number (22000 and up).
static func system_name(os_name: String, os_version: String) -> String:
	var parts: PackedStringArray = os_version.split(".")
	if os_name == "Windows" and parts.size() >= 3 and parts[0] == "10":
		var release: String = "11" if int(parts[2]) >= WINDOWS_11_FIRST_BUILD else "10"
		return "Windows %s (%s)" % [release, os_version]
	return "%s %s" % [os_name, os_version]


# `record` with its whole numbers whole again: a scoreboard file hands every number back as a fraction, and
# a score of "1596.0" reads as a mistake.
static func with_whole_numbers(record: Dictionary) -> Dictionary:
	var whole: Dictionary = {}
	for key: Variant in record:
		var value: Variant = record[key]
		whole[key] = int(value) if value is float and value == floorf(value) else value
	return whole


# The export's file name: "FHJ diagnostics 2026-12-10 14.05.07.zip" (no colons, which Windows refuses).
static func zip_name(date_and_time: Dictionary) -> String:
	return (
		"FHJ diagnostics %04d-%02d-%02d %02d.%02d.%02d.zip"
		% [
			int(date_and_time.get("year", 0)),
			int(date_and_time.get("month", 0)),
			int(date_and_time.get("day", 0)),
			int(date_and_time.get("hour", 0)),
			int(date_and_time.get("minute", 0)),
			int(date_and_time.get("second", 0)),
		]
	)


# `text` written so that a pattern matches it letter for letter.
static func _literal_in_a_pattern(text: String) -> String:
	var literal: String = ""
	for character: String in text:
		literal += ("\\" + character) if "\\^$.|?*+()[]{}".contains(character) else character
	return literal
