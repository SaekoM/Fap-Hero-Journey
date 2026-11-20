class_name SequelStart
extends RefCounted

## Finding and starting the journey that continues another one, from wherever the player is: the
## sequel's own page (▶ CONTINUE FROM) or the end screen of the journey it continues (▶ CONTINUE TO).
##
## JourneySequel holds the rules and stays free of files and autoloads; this is the part that reads the
## journeys folder, the player's finished run, and starts the run. See RENDITIONS_DESIGN.md section 4.2.


# The journeys installed in `journeys_dir` that continue the journey `earlier_id`, by title. Each is
# {folder, folder_name, title, min_version, sequel_link, straight_on}: what the catalogue's own entry has
# of these, so either can be handed to start_continued. Reads every journey.json once.
static func installed_sequels_of(earlier_id: String, journeys_dir: String) -> Array:
	var sequels: Array = []
	if earlier_id.strip_edges() == "":
		return sequels
	for folder_name: String in DirAccess.get_directories_at(journeys_dir):
		if folder_name.begins_with("."):
			continue  # a staging folder left by an interrupted save or import
		var folder: String = journeys_dir.path_join(folder_name)
		var sequel: Dictionary = sequel_entry(
			JourneyScanner._read_raw_json(folder), folder, folder_name, earlier_id
		)
		if not sequel.is_empty():
			sequels.append(sequel)
	sequels.sort_custom(
		func(first: Dictionary, second: Dictionary) -> bool:
			return str(first["title"]).naturalnocasecmp_to(str(second["title"])) < 0
	)
	return sequels


# The first installed sequel, by title, of the journey `finished_id` that its author set to GO STRAIGHT ON
# and that this version of the app can play; {} for none. A player who finishes the journey goes straight
# into it (GameLoop._go_straight_into).
static func sequel_that_goes_straight_on(finished_id: String, journeys_dir: String) -> Dictionary:
	for sequel: Dictionary in installed_sequels_of(finished_id, journeys_dir):
		if (
			bool(sequel.get("straight_on", false))
			and UpdateService.app_meets(str(sequel.get("min_version", "")))
		):
			return sequel
	return {}


# The entry for the journey whose journey.json is `journey_data`, when it continues the journey
# `earlier_id`; {} when it does not, or is an old rendition (which is not a journey of its own).
static func sequel_entry(
	journey_data: Dictionary, folder: String, folder_name: String, earlier_id: String
) -> Dictionary:
	if journey_data.is_empty() or JourneyRendition.is_rendition(journey_data):
		return {}
	var link: Dictionary = JourneySequel.parse_link(journey_data)
	if not JourneySequel.has_link(link) or str(link["id"]) != earlier_id:
		return {}
	return {
		"folder": folder,
		"folder_name": folder_name,
		"title": str(journey_data.get("Name", folder_name)),
		"min_version": str(journey_data.get("MinVersion", "")),
		"sequel_link": link,
		"straight_on": JourneySequel.goes_straight_on(link),
	}


# Starts the journey `sequel` as a fresh run, and leaves GameLoop what to give the run before its first
# node loads ("_carried_start"): what the sequel's author chose to carry over from the player's last
# finished run of the earlier journey. A start, not a resume: the score, items and effects begin clean
# before the carried ones are added, and a run saved in the sequel is replaced. With no finished run to
# continue from, it is an ordinary fresh start. The finished run is not used up.
#
# The run begins at the node the sequel's STARTS FROM names for the ending the finished run reached, or
# at START (JourneySequel.start_node_for). The walker is moved before GameLoop applies the carried start,
# since moving it clears the run's flags and counters.
#
# Returns false, having started nothing, when the sequel's file cannot be read. The caller changes to
# the game's scene.
static func start_continued(sequel: Dictionary) -> bool:
	var folder: String = str(sequel.get("folder", ""))
	var folder_name: String = str(sequel.get("folder_name", ""))
	var play_journey: Dictionary = JourneyScanner.parse_graph(folder, folder_name)
	if play_journey.is_empty():
		return false
	var link: Dictionary = sequel.get("sequel_link", {})
	var finished_run: Dictionary = {}
	if JourneySequel.has_link(link):
		finished_run = JourneySaveService.read_carryover(str(link["id"]))
	JourneySaveService.delete_save(folder_name)
	if not finished_run.is_empty():
		GameState.set_meta(
			"_carried_start", JourneySequel.carried_start(finished_run, link, play_journey)
		)
		GameState.set_meta("_continued_run", true)
	GameState.StartJourney(play_journey)
	var start_node: String = JourneySequel.start_node_for(
		link, str(finished_run.get("reached_node", "")), play_journey.get("nodes", {})
	)
	if start_node != "":
		GameState.BeginAtNode(start_node)
	return true
