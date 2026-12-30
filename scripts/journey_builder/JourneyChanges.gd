class_name JourneyChanges
extends RefCounted

## What differs between two working states of the Journey Builder (BuilderWorkingState): the journey as
## it was last saved, and the work on screen. Pure: no files, no nodes. See DRAFTS_DESIGN.md section 4.
##
## between() returns:
##   added    [{id, label}]         nodes that are new
##   changed  [{id, label, what}]   nodes that differ; `what` is words an author reads (WORDS_OF_DATA)
##   removed  [{id, label}]         nodes that are gone (label: as they were called when saved)
##   moved    int                   nodes whose place on the map is all that changed
##   journey  [{group, detail}]     what differs outside the nodes, one row a group (GROUP_OF_FIELD)
##   count    int                   how many rows that is in a list: what the CHANGES button shows
##
## Two values are the same when they are written the same (JSON), the rule the builder's unsaved-work
## signature uses: a change is listed here exactly when the builder calls the work unsaved.

## What a change to one key of a node's data is called. Several keys share a word, and a word is listed
## once. A key that is not here reads as WORD_FOR_THE_REST, so a key added later is never left out.
const WORDS_OF_DATA: Dictionary = {
	"name": "name",
	"title": "name",
	"description": "description",
	"video_path": "video",
	"funscript_path": "script",
	"action_count": "script",
	"length_ms": "script",
	"segments": "trim",
	"trim_start_ms": "trim",
	"trim_end_ms": "trim",
	"loop_in_ms": "trim",
	"loop_out_ms": "trim",
	"loop_count": "trim",
	"axis_scripts": "axis scripts",
	"vib_scripts": "vibration scripts",
	"estim_scripts": "e-stim scripts",
	"round_type": "round type",
	"effects": "twist",
	"effect_overrides": "twist",
	"effect_random": "twist",
	"resolvable": "twist",
	"cleanse_cost": "twist",
	"endure_reward": "twist",
	"boss_image": "boss",
	"boss_modifiers": "boss",
	"boss_tagline": "boss",
	"timeline": "boss",
	"show_boss_frame": "boss",
	"show_intro_card": "boss",
	"pool_entries": "pool",
	"no_repeat": "pool",
	"show_encounter": "pool",
	"sensory": "sensory",
	"sensory_in_pool": "sensory",
	"replacement_audio": "sensory",
	"sensory_intensity": "sensory",
	"sensory_rate": "sensory",
	"card_accent": "card",
	"card_header": "card",
	"card_icon": "card",
	"frame_color": "card",
	"show_border": "card",
	"show_reveal": "card",
	"is_warmup": "warm-up",
	"is_checkpoint": "checkpoint",
	"coins": "rewards",
	"award_item": "rewards",
	"gift_item": "rewards",
	"item": "rewards",
	"set_flags": "flags",
	"clear_flags": "flags",
	"set_counters": "counters",
	"remove_items": "items taken",
	"lines": "lines",
	"image": "picture and layout",
	"image_fit": "picture and layout",
	"layout": "picture and layout",
	"bgm": "sound",
	"bgm_volume": "sound",
	"audio": "sound",
	"audio_loop": "sound",
	"audio_volume": "sound",
	"setting": "setting",
	"setting_bg": "setting",
	"filler": "filler",
	"cond_counter": "fork rules",
	"cond_decider": "fork rules",
	"cond_metric": "fork rules",
	"cond_pick": "fork rules",
	"choice_after_visits": "fork rules",
	"default_path": "fork rules",
	"timeout_path": "fork rules",
	"resolution": "fork rules",
	"silent": "fork rules",
	"items": "shop stock",
	"count": "shop stock",
	"excluded": "shop stock",
	"guaranteed": "shop stock",
	"mode": "shop stock",
	"price_multiplier": "shop stock",
	"game": "game",
	"loop_to": "loop rules",
	"loop_combine": "loop rules",
	"loop_conditions": "loop rules",
	"loop_cap": "loop rules",
}
const WORD_FOR_THE_REST: String = "settings"
## Keys of a node's data the builder keeps for itself: a change to one of these alone is not worth a word.
const INTERNAL_DATA_KEYS: Array[String] = ["order", "after_order", "folder"]

## The group a journey-level field's change is listed under. A field that is not here gets a row under its
## own name (_plain_name), again so that nothing is left out.
const GROUP_OF_FIELD: Dictionary = {
	"_journey_name": "Name and description",
	"_journey_author": "Name and description",
	"_journey_desc": "Name and description",
	"_journey_tags": "Tags and difficulty",
	"_journey_difficulty_idx": "Tags and difficulty",
	"_journey_items": "Items",
	"_journey_characters": "Characters",
	"_journey_settings": "Settings",
	"_journey_minigames": "Mini-games",
	"_journey_style": "Style",
	"_journey_bgm": "Music",
	"_journey_bgm_volume": "Music",
	"_journey_counters": "Counters",
	"_journey_flags": "Flags",
	"_journey_sequel_link": "Sequel link",
	"_journey_map_enabled": "Options",
	"_journey_show_fork_counts": "Options",
	"_journey_show_loops_on_map": "Options",
	"_journey_map_fog": "Options",
	"_journey_map_fog_reveal": "Options",
	"_journey_mystery_preview": "Options",
	"_journey_auto_advance_enabled": "Options",
	"_journey_auto_advance_storyboard_secs": "Options",
	"_journey_auto_advance_fork_secs": "Options",
	"_journey_finish_label": "Options",
	"_journey_finish_hold_text": "Options",
}
## Fields that are lists of things an author named: the key their entries are told apart by. Their row
## says which were added, changed and removed.
const KEY_OF_LIST_FIELD: Dictionary = {
	"_journey_items": "id",
	"_journey_characters": "id",
	"_journey_settings": "id",
	"_journey_minigames": "id",
	"_journey_counters": "name",
	"_journey_flags": "name",
}
## Not an author's change: the id is given at the first save, and the default aftercare is told from the
## graph, where it is kept too.
const FIELDS_NOT_LISTED: Array[String] = ["_journey_id", "_journey_finish_node"]


# Everything that differs between `saved` and `now`, two working states. See the top of the file.
static func between(saved: Dictionary, now: Dictionary) -> Dictionary:
	var saved_graph: Dictionary = saved.get("graph", {})
	var now_graph: Dictionary = now.get("graph", {})
	var saved_nodes: Dictionary = saved_graph.get("nodes", {})
	var now_nodes: Dictionary = now_graph.get("nodes", {})
	var saved_games: Array = _as_array(
		(saved.get("fields", {}) as Dictionary).get("_journey_minigames")
	)
	var now_games: Array = _as_array(
		(now.get("fields", {}) as Dictionary).get("_journey_minigames")
	)

	var added: Array = []
	var changed: Array = []
	var removed: Array = []
	var moved: int = 0
	for id: String in now_nodes:
		var label: String = JourneyData.graph_node_label(now_nodes, id, now_games)
		if not saved_nodes.has(id):
			added.append({"id": id, "label": label})
			continue
		var what: Array = what_changed(saved_nodes[id], now_nodes[id])
		if not what.is_empty():
			changed.append({"id": id, "label": label, "what": what})
		elif not _same(_place_of(saved_nodes[id]), _place_of(now_nodes[id])):
			moved += 1
	for id: String in saved_nodes:
		if not now_nodes.has(id):
			removed.append(
				{"id": id, "label": JourneyData.graph_node_label(saved_nodes, id, saved_games)}
			)

	var journey: Array = _graph_rows(saved_graph, now_graph, now_games)
	journey.append_array(_journey_rows(saved, now))
	return {
		"added": added,
		"changed": changed,
		"removed": removed,
		"moved": moved,
		"journey": journey,
		"count":
		added.size() + changed.size() + removed.size() + journey.size() + (1 if moved > 0 else 0),
	}


static func is_none(changes: Dictionary) -> bool:
	return int(changes.get("count", 0)) == 0


# What differs between a node as saved and as it is now, as the words an author reads, each once, in the
# order of the node's keys. [] when nothing does but its place on the map, which is not a change to it.
static func what_changed(saved_node: Variant, now_node: Variant) -> Array:
	var saved: Dictionary = saved_node if saved_node is Dictionary else {}
	var now: Dictionary = now_node if now_node is Dictionary else {}
	var words: Array = []
	var differs: bool = false
	for key: String in _keys_of_both(saved, now):
		if key == "pos" or _same(saved.get(key), now.get(key)):
			continue
		differs = true
		match key:
			"data":
				for word: String in _words_for_data(saved.get("data"), now.get("data")):
					_add_once(words, word)
			"out":
				var is_fork: bool = str(now.get("type", saved.get("type", ""))) == "fork"
				_add_once(words, "choices" if is_fork else "connections")
			"type":
				_add_once(words, "type")
			_:
				_add_once(words, "aftercare" if key.contains("aftercare") else WORD_FOR_THE_REST)
	# Only keys the builder keeps for itself differ: still a change, with no better word for it.
	if differs and words.is_empty():
		words.append(WORD_FOR_THE_REST)
	return words


static func _words_for_data(saved_data: Variant, now_data: Variant) -> Array:
	var saved: Dictionary = saved_data if saved_data is Dictionary else {}
	var now: Dictionary = now_data if now_data is Dictionary else {}
	var words: Array = []
	for key: String in _keys_of_both(saved, now):
		if INTERNAL_DATA_KEYS.has(key) or _same(saved.get(key), now.get(key)):
			continue
		# A key the builder filled in with nothing (picking a video gives an older round its empty map of
		# e-stim scripts) is not something the author changed: no word of its own.
		if _is_an_empty_default(saved, now, key):
			continue
		_add_once(words, str(WORDS_OF_DATA.get(key, WORD_FOR_THE_REST)))
	return words


# Whether `key` differs only in being absent on one side and empty on the other.
static func _is_an_empty_default(saved: Dictionary, now: Dictionary, key: String) -> bool:
	if saved.has(key) == now.has(key):
		return false
	var value: Variant = now.get(key) if now.has(key) else saved.get(key)
	if value == null:
		return true
	if value is String or value is Array or value is Dictionary:
		return value.is_empty()
	return value is bool and not value


# The rows for what the graph holds beside its nodes: where the journey starts, its default aftercare,
# and the notes and frames on the map.
static func _graph_rows(saved_graph: Dictionary, now_graph: Dictionary, now_games: Array) -> Array:
	var rows: Array = []
	var now_nodes: Dictionary = now_graph.get("nodes", {})
	var saved_start: String = str(saved_graph.get("start", ""))
	var now_start: String = str(now_graph.get("start", ""))
	# A journey saved with no nodes had no start to move: everything in it is listed as added already.
	# (One saved with nodes and no start, a damaged file, gets its row like any other.)
	var had_nodes: bool = not (saved_graph.get("nodes", {}) as Dictionary).is_empty()
	if now_start != saved_start and (saved_start != "" or had_nodes):
		rows.append({"group": "START", "detail": _named(now_nodes, now_start, now_games)})
	var saved_finish: String = str(saved_graph.get("finish_node", ""))
	var now_finish: String = str(now_graph.get("finish_node", ""))
	if now_finish != saved_finish:
		(
			rows
			. append(
				{
					"group": "Default aftercare",
					"detail": _named(now_nodes, now_finish, now_games),
				}
			)
		)
	var notes_differ: bool = (
		not _same(saved_graph.get("comments", []), now_graph.get("comments", []))
		or not _same(saved_graph.get("groups", []), now_graph.get("groups", []))
	)
	if notes_differ:
		rows.append({"group": "Notes and frames", "detail": ""})
	return rows


# "Now <node>", or "Now none" for a place that names no node.
static func _named(nodes: Dictionary, id: String, games: Array) -> String:
	if id == "" or not nodes.has(id):
		return "Now none"
	return "Now %s" % JourneyData.graph_node_label(nodes, id, games)


# The rows for the cover, the map backdrops and every journey-level field that differs, one row a group,
# in the order the groups are first met.
static func _journey_rows(saved: Dictionary, now: Dictionary) -> Array:
	var rows: Array = []
	if not _same(saved.get("cover", ""), now.get("cover", "")):
		rows.append({"group": "Cover", "detail": ""})
	if not _same(saved.get("map_backdrops", []), now.get("map_backdrops", [])):
		rows.append({"group": "Map backdrops", "detail": ""})
	var saved_fields: Dictionary = saved.get("fields", {})
	var now_fields: Dictionary = now.get("fields", {})
	var row_of_group: Dictionary = {}
	for field: String in _keys_of_both(saved_fields, now_fields):
		if FIELDS_NOT_LISTED.has(field) or _same(saved_fields.get(field), now_fields.get(field)):
			continue
		var group: String = str(GROUP_OF_FIELD.get(field, _plain_name(field)))
		if not row_of_group.has(group):
			row_of_group[group] = {"group": group, "detail": ""}
			rows.append(row_of_group[group])
		if KEY_OF_LIST_FIELD.has(field):
			(row_of_group[group] as Dictionary)["detail"] = _list_detail(
				saved_fields.get(field), now_fields.get(field), str(KEY_OF_LIST_FIELD[field])
			)
	return rows


# What happened to the entries of a list an author named things in: "Added: A, B. Changed: C. Removed: D."
static func _list_detail(saved_list: Variant, now_list: Variant, key: String) -> String:
	var saved_by_key: Dictionary = _by_key(saved_list, key)
	var now_by_key: Dictionary = _by_key(now_list, key)
	var added: PackedStringArray = PackedStringArray()
	var changed: PackedStringArray = PackedStringArray()
	var removed: PackedStringArray = PackedStringArray()
	for entry_key: String in now_by_key:
		if not saved_by_key.has(entry_key):
			added.append(_name_of(now_by_key[entry_key], entry_key))
		elif not _same(saved_by_key[entry_key], now_by_key[entry_key]):
			changed.append(_name_of(now_by_key[entry_key], entry_key))
	for entry_key: String in saved_by_key:
		if not now_by_key.has(entry_key):
			removed.append(_name_of(saved_by_key[entry_key], entry_key))
	var parts: PackedStringArray = PackedStringArray()
	if not added.is_empty():
		parts.append("Added: %s." % ", ".join(added))
	if not changed.is_empty():
		parts.append("Changed: %s." % ", ".join(changed))
	if not removed.is_empty():
		parts.append("Removed: %s." % ", ".join(removed))
	# Nothing was added, changed or removed, yet the lists differ: they are in another order.
	return " ".join(parts) if not parts.is_empty() else "Order changed."


static func _by_key(list: Variant, key: String) -> Dictionary:
	var by_key: Dictionary = {}
	for entry: Variant in _as_array(list):
		if entry is Dictionary:
			by_key[str((entry as Dictionary).get(key, ""))] = entry
	return by_key


static func _name_of(entry: Dictionary, fallback: String) -> String:
	var named: String = str(entry.get("name", entry.get("label", ""))).strip_edges()
	return named if named != "" else fallback


# "_journey_show_fork_counts" as "Show fork counts".
static func _plain_name(field: String) -> String:
	return field.trim_prefix(BuilderWorkingState.FIELD_PREFIX).replace("_", " ").capitalize()


# The keys of either dictionary: the first's in its order, then those only the second has.
static func _keys_of_both(first: Dictionary, second: Dictionary) -> Array:
	var keys: Array = []
	for key: Variant in first:
		keys.append(str(key))
	for key: Variant in second:
		if not first.has(key):
			keys.append(str(key))
	return keys


static func _place_of(node: Variant) -> Variant:
	return (node as Dictionary).get("pos") if node is Dictionary else null


static func _same(first: Variant, second: Variant) -> bool:
	return JSON.stringify(first) == JSON.stringify(second)


static func _add_once(words: Array, word: String) -> void:
	if not words.has(word):
		words.append(word)


static func _as_array(value: Variant) -> Array:
	return value if value is Array else []
