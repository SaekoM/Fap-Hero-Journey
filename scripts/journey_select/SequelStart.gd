class_name SequelStart
extends RefCounted

## Finding and starting the journey that continues another one, from wherever the player is: the
## sequel's own page (▶ CONTINUE FROM) or the end screen of the journey it continues (▶ CONTINUE TO).
##
## JourneySequel holds the rules and stays free of files and autoloads; this is the part that reads the
## journeys folder, the player's finished run, and starts the run. See RENDITIONS_DESIGN.md section 4.2.

# GameState meta holding the run's choices_missing_their_sequel, set by GameLoop as the run starts, for the
# end screen's map of the route.
const CHOICES_MISSING_META: String = "_choices_missing_their_sequel"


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
	sequels.sort_custom(JourneySequel.comes_before)
	return sequels


# Every installed journey's link to the journey it continues, under its own journey id: what
# RunParts.part_number walks to number a part. Reads every journey.json once.
static func installed_links(journeys_dir: String) -> Dictionary:
	var links: Dictionary = {}
	for folder_name: String in DirAccess.get_directories_at(journeys_dir):
		if folder_name.begins_with("."):
			continue  # a staging folder left by an interrupted save or import
		var journey_data: Dictionary = JourneyScanner._read_raw_json(
			journeys_dir.path_join(folder_name)
		)
		var journey_id: String = str(journey_data.get("JourneyId", ""))
		if journey_id == "" or JourneyRendition.is_rendition(journey_data):
			continue
		links[journey_id] = JourneySequel.parse_link(journey_data)
	return links


# The installed sequels of the journey `finished_id` (installed_sequels_of) that continue from the ending
# `finished_run` reached: the player's finished run of it, as the journey's record keeps it
# (JourneySequel.follows). `earlier` is the finished journey as installed or as played, for telling which
# ending a run of another revision reached; {} when it isn't at hand.
static func sequels_following(
	finished_id: String, journeys_dir: String, finished_run: Dictionary, earlier: Dictionary = {}
) -> Array:
	return installed_sequels_of(finished_id, journeys_dir).filter(
		func(sequel: Dictionary) -> bool:
			return JourneySequel.follows(sequel.get("sequel_link", {}), finished_run, earlier)
	)


# The installed sequel of the journey `finished_id` that continues from the ending `finished_run` reached
# (sequels_following), that its author set to GO STRAIGHT ON, and that this version of the app can play: a
# player who finishes the journey goes straight into it (GameLoop._go_straight_into). {} for none, and
# also when two or more ask for it: the app does not guess between them, and the end screen offers each
# with ▶ CONTINUE TO.
static func sequel_that_goes_straight_on(
	finished_id: String, journeys_dir: String, finished_run: Dictionary, earlier: Dictionary = {}
) -> Dictionary:
	var asking: Array = sequels_following(finished_id, journeys_dir, finished_run, earlier).filter(
		func(sequel: Dictionary) -> bool:
			return (
				bool(sequel.get("straight_on", false))
				and UpdateService.app_meets(str(sequel.get("min_version", "")))
			)
	)
	return asking[0] if asking.size() == 1 else {}


# The links of the installed sequels of the journey `earlier_id` that this version of the app can play
# (installed_sequels_of, UpdateService.app_meets): the sequels a fork choice ticked ONLY WITH A SEQUEL THAT
# CONTINUES FROM HERE asks about (SERIES_DESIGN.md section 3.9). [] for a journey with no id.
static func playable_sequel_links(earlier_id: String, journeys_dir: String) -> Array:
	var links: Array = []
	for sequel: Dictionary in installed_sequels_of(earlier_id, journeys_dir):
		if UpdateService.app_meets(str(sequel.get("min_version", ""))):
			links.append(sequel.get("sequel_link", {}))
	return links


# The ticked fork choices of `journey` (as played: GameState.Journey) that no installed sequel continues
# from, read from the journeys folder: {fork id: [choice index, ...]} (JourneySequel
# .choices_missing_their_sequel). A journey with no id (a randomized run) has no sequels, so every ticked
# choice is missing. Asked once as a run starts or resumes, a builder test play included (GameLoop._ready).
static func choices_missing_their_sequel(journey: Dictionary, journeys_dir: String) -> Dictionary:
	# Most journeys tick no choice: those don't read the folder at all.
	if JourneySequel.choices_missing_their_sequel(journey, []).is_empty():
		return {}
	return JourneySequel.choices_missing_their_sequel(
		journey, playable_sequel_links(str(journey.get("journey_id", "")), journeys_dir)
	)


# The entry for the journey whose journey.json is `journey_data`, when it continues the journey
# `earlier_id`; {} when it does not, or is an old rendition (which is not a journey of its own), or names
# itself (only a hand-edited file can: it would go straight on into itself for ever).
static func sequel_entry(
	journey_data: Dictionary, folder: String, folder_name: String, earlier_id: String
) -> Dictionary:
	if journey_data.is_empty() or JourneyRendition.is_rendition(journey_data):
		return {}
	var link: Dictionary = JourneySequel.parse_link(journey_data)
	if not JourneySequel.continues(link, str(journey_data.get("JourneyId", "")), earlier_id):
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
# continue from, it is an ordinary fresh start, and so it is when the finished run ended where the sequel
# doesn't continue (JourneySequel.run_to_continue_from): every caller asks first, and this is the gate a
# caller that forgets still meets. The finished run is not used up.
#
# The run begins at the node the sequel's STARTS FROM names for the ending the finished run reached, or
# at START (JourneySequel.start_node_for_run). The walker is moved before GameLoop applies the carried
# start, since moving it clears the run's flags and counters.
#
# `earlier` is the earlier journey as it is installed (JourneyScanner.parse_graph; on its own end screen,
# the journey in play), for telling which ending a finished run of another revision reached
# (JourneySequel.start_node_for_run). {} when it isn't installed: then only the node's id is gone by.
#
# Returns false, having started nothing, when the sequel's file cannot be read. The caller changes to
# the game's scene.
static func start_continued(sequel: Dictionary, earlier: Dictionary = {}) -> bool:
	var folder: String = str(sequel.get("folder", ""))
	var folder_name: String = str(sequel.get("folder_name", ""))
	var play_journey: Dictionary = JourneyScanner.parse_graph(folder, folder_name)
	if play_journey.is_empty():
		return false
	var link: Dictionary = sequel.get("sequel_link", {})
	var finished_run: Dictionary = {}
	if JourneySequel.has_link(link):
		finished_run = JourneySequel.run_to_continue_from(
			link, JourneySaveService.read_carryover(str(link["id"])), earlier
		)
	JourneySaveService.delete_save(folder_name)
	if not finished_run.is_empty():
		GameState.set_meta(
			"_carried_start", JourneySequel.carried_start(finished_run, link, play_journey)
		)
		GameState.set_meta("_continued_run", true)
		# The parts the finished run went through, itself included, for this run's end screen.
		GameState.set_meta(
			RunParts.GAME_LOOP_META, RunParts.as_parts(finished_run.get(RunParts.CARRYOVER_KEY))
		)
	GameState.StartJourney(play_journey)
	if finished_run.is_empty():
		return true  # a fresh run, at START
	var start_node: String = JourneySequel.start_node_for_run(
		link, finished_run, play_journey.get("nodes", {}), earlier
	)
	if start_node != "":
		GameState.BeginAtNode(start_node)
	return true
