class_name NodeSearch
extends RefCounted

# 🔍 FIND in the builder (Ctrl+F): everything on the canvas a search can go to, in CatalogPicker's shape. Each
# node, note and group is one entry, under a heading for its kind. The entry's label is what the canvas calls
# it ("Round 12 — Nemesis"), and `also_matches` holds the words inside it a search should find too: fork
# choice names, storyboard lines, the file names of its media, the flags and counters it sets or checks.
# CatalogPicker shows the one that matched under the label.
#
# Pure: reads the builder's graph model ({nodes, comments, groups}) and writes nothing.

const NODE_ID_PREFIX: String = "node:"
const NOTE_ID_PREFIX: String = "note:"
const GROUP_ID_PREFIX: String = "group:"

# Kinds in the order the list shows them, with each kind's heading and the word its label starts with.
const KINDS: Array = [
	{"type": "round", "heading": "Rounds", "word": "Round"},
	{"type": "storyboard", "heading": "Storyboards", "word": "Storyboard"},
	{"type": "fork", "heading": "Forks", "word": "Fork"},
	{"type": "shop", "heading": "Shops", "word": "Shop"},
	{"type": "checkpoint", "heading": "Checkpoints", "word": "Checkpoint"},
	{"type": "minigame", "heading": "Mini-games", "word": "Mini-Game"},
	{"type": "loop_start", "heading": "Loops", "word": "Loop Start"},
	{"type": "loop_end", "heading": "Loops", "word": "Loop End"},
]

# Keys whose text is worth finding, matched as parts of a key name: "name" finds "name" and "speaker_name",
# "flag" finds "set_flags" and "requires_flag". A string under any other key is left out, since most of
# them are settings words ("normal", "gte", "all") that would match almost any search.
const FINDABLE_KEY_PARTS: Array[String] = [
	"name",
	"title",
	"label",
	"text",
	"line",
	"speaker",
	"tagline",
	"flag",
	"counter",
	"item",
	"path",
	"image",
	"clip",
	"audio",
	"video",
	"funscript",
	"script",
]
# How deep the walk into a node's data goes. A node is a few levels deep at most; this stops a malformed one.
const MAX_DEPTH: int = 8
# Longest label a note's first line makes, so a long note doesn't fill the list.
const MAX_SHOWN_CHARACTERS: int = 80


# The groups CatalogPicker lists: [{title, entries: [{id, label, desc, also_matches}]}].
static func groups_of(graph_model: Dictionary, minigames: Array) -> Array:
	var nodes: Dictionary = graph_model.get("nodes", {})
	var ordinals: Dictionary = JourneyGraph.type_ordinals(nodes)
	var entries_by_heading: Dictionary = {}
	var headings: Array = []
	for kind: Dictionary in KINDS:
		if not entries_by_heading.has(kind["heading"]):
			entries_by_heading[kind["heading"]] = []
			headings.append(kind["heading"])
	for node_id: String in nodes:
		var node: Dictionary = nodes[node_id]
		var kind: Dictionary = _kind_of(str(node.get("type", "")))
		if kind.is_empty():
			continue
		(
			(entries_by_heading[kind["heading"]] as Array)
			. append(
				{
					"id": NODE_ID_PREFIX + node_id,
					"label": _node_label(node, kind, int(ordinals.get(node_id, 0)), minigames),
					"desc": "",
					"also_matches": words_in_node(node),
				}
			)
		)
	var groups: Array = []
	for heading: String in headings:
		groups.append({"title": heading, "entries": entries_by_heading[heading]})
	groups.append({"title": "Notes", "entries": _note_entries(graph_model.get("comments", []))})
	groups.append({"title": "Groups", "entries": _group_entries(graph_model.get("groups", []))})
	return groups


# The findable words of one node: its data's text, its choices' names, and its media files by name.
static func words_in_node(node: Dictionary) -> Array:
	var words: Array = []
	_collect_words(node.get("data", {}), "", words, 0)
	_collect_words(node.get("out", []), "", words, 0)
	return words


# What a picked entry's id points at: {kind: "node" | "note" | "group", key: node id or place in its list}.
# {} for an id this search never made.
static func target_of(id: String) -> Dictionary:
	if id.begins_with(NODE_ID_PREFIX):
		return {"kind": "node", "key": id.trim_prefix(NODE_ID_PREFIX)}
	if id.begins_with(NOTE_ID_PREFIX):
		return {"kind": "note", "key": int(id.trim_prefix(NOTE_ID_PREFIX))}
	if id.begins_with(GROUP_ID_PREFIX):
		return {"kind": "group", "key": int(id.trim_prefix(GROUP_ID_PREFIX))}
	return {}


static func _kind_of(type: String) -> Dictionary:
	for kind: Dictionary in KINDS:
		if kind["type"] == type:
			return kind
	return {}


# "Round 12 — Nemesis", as the canvas numbers and names it; "Round 12" when it has no name.
static func _node_label(
	node: Dictionary, kind: Dictionary, ordinal: int, minigames: Array
) -> String:
	var data: Dictionary = node.get("data", {})
	var name: String = ""
	match str(node.get("type", "")):
		"round", "storyboard", "checkpoint":
			name = str(data.get("name", ""))
		"shop", "fork":
			name = str(data.get("title", ""))
		"minigame":
			name = str(MiniGameLibrary.find(minigames, str(data.get("game", ""))).get("name", ""))
	var numbered: String = "%s %d" % [kind["word"], ordinal]
	name = name.strip_edges()
	return "%s — %s" % [numbered, name] if name != "" else numbered


static func _note_entries(comments: Array) -> Array:
	var entries: Array = []
	for index: int in comments.size():
		if not (comments[index] is Dictionary):
			continue
		var text: String = str((comments[index] as Dictionary).get("text", "")).strip_edges()
		var first_line: String = text.get_slice("\n", 0).strip_edges()
		(
			entries
			. append(
				{
					"id": NOTE_ID_PREFIX + str(index),
					"label":
					"Note — %s" % _shortened(first_line) if first_line != "" else "Note (empty)",
					"desc": "",
					"also_matches": [text.replace("\n", " ")] if text != "" else [],
				}
			)
		)
	return entries


static func _group_entries(groups: Array) -> Array:
	var entries: Array = []
	for index: int in groups.size():
		if not (groups[index] is Dictionary):
			continue
		var label: String = str((groups[index] as Dictionary).get("label", "")).strip_edges()
		(
			entries
			. append(
				{
					"id": GROUP_ID_PREFIX + str(index),
					"label": "Group — %s" % label if label != "" else "Group (unnamed)",
					"desc": "",
					"also_matches": [],
				}
			)
		)
	return entries


# Walks `value` and adds the text under a findable key to `words`, once each. A file path adds only its file
# name: the folders are the same for every node and would match every search.
#
# `under_findable` is true inside a findable key, so a file kept a level down ("scripts": {"main": path},
# "axis_scripts": {"L1": path}) is found too. Only a path counts there: the other words a level down
# (a storyboard line's effect, a setting's id) are settings, not text.
static func _collect_words(
	value: Variant, key: String, words: Array, depth: int, under_findable: bool = false
) -> void:
	if depth > MAX_DEPTH:
		return
	var findable: bool = _is_findable_key(key)
	if value is Dictionary:
		for child_key: Variant in value:
			_collect_words(
				value[child_key], str(child_key), words, depth + 1, under_findable or findable
			)
	elif value is Array:
		for item: Variant in value:
			# A list's items are findable as its key is.
			_collect_words(item, key, words, depth + 1, under_findable)
	elif value is String:
		var text: String = (value as String).replace("\n", " ").strip_edges()
		var is_path: bool = _looks_like_a_path(text)
		if not (findable or (under_findable and is_path)):
			return
		if is_path:
			text = text.get_file()
		if text != "" and not words.has(text):
			words.append(text)


static func _is_findable_key(key: String) -> bool:
	var lowered: String = key.to_lower()
	if lowered == "id" or lowered.ends_with("_id"):
		return false  # ids are the builder's own, never words an author typed
	for part: String in FINDABLE_KEY_PARTS:
		if lowered.contains(part):
			return true
	return false


static func _looks_like_a_path(text: String) -> bool:
	return (text.contains("/") or text.contains("\\")) and text.get_extension() != ""


static func _shortened(text: String) -> String:
	var one_line: String = text.replace("\n", " ").strip_edges()
	if one_line.length() <= MAX_SHOWN_CHARACTERS:
		return one_line
	return one_line.left(MAX_SHOWN_CHARACTERS - 1) + "…"
