class_name JourneyRendition
extends RefCounted

## Rendition data model (0.7.2): the on-disk journey.json shape for an OVERLAY, and the two conversions
## around it — coerce (authoring model → journey.json) and parse (journey.json → the runtime delta that
## JourneyCompose.compose_graph consumes). Pure, no autoloads/IO — the JourneyData pattern.
##
## A rendition folder looks like any journey folder (journey.json + content/ + media/), but its
## journey.json is marked `Type: "rendition"` and carries the DELTA instead of a full playable graph:
##   {
##     "Type": "rendition", "JourneyId": "j_…" (the rendition's OWN id),
##     "ParentId": "j_…", "ParentMinVersion": "",   # which base it overlays
##     "Name", "Author", "Description", + the usual identity stamps,
##     "Format": 2, "Start": "", "Nodes": [ …new nodes… ],   # reuses the journey Nodes format
##     "Anchors": [ {"Anchor": <existing node id>, "Edge": {to, …}, "Slot"?: <fork choice idx>} ],
##     "SlotFills": [ {"Node", "Field", "Channel"?, "Path"} ],
##     "AftercareLinks": [ {"Node": <existing round id>, "To": <node id>, "Text"?: <hold text>} ],
##     "Settings": [ …the rendition's OWN places… ], "Characters": [ …its OWN cast… ],
##     "Counters": [ …its OWN declared counters… ], "Flags": [ …its OWN declared flags… ],
##     "Items": [ …its OWN custom items… ],
##     "ItemImages": [ {"Item": <a base item id>, "Path"} ],   # art for a base item that has none
##   }
## Envelope keys are PascalCase (journey.json convention); node data + out-edges stay lowercase, exactly
## as a normal journey stores them — so Anchors' `Edge` is a plain out-edge dict.
##
## Items are additive too (0.9.2), and a rendition may also give a base item that has NO image one of
## its own (ItemImages) — filling a gap, never replacing art the base chose, the same rule as SlotFills.
## Settings, Characters, Counters and Flags are ADDITIVE (0.8.6): a rendition brings its own places,
## people, counters and flags, pooled
## in its own folder, and the composed journey is the base's list followed by each rendition's, first
## id wins (JourneyData.merge_by_id). A rendition never edits or removes the base's — the same contract
## as nodes — so it can be discarded, merged or stacked without the base changing underneath another
## rendition. The builder writes three more editor-only overlay keys beside this envelope, parsed by
## the scanner rather than here: MapBackdrops, Comments and Groups (its own map art, notes and frames).

const RENDITION_TYPE: String = "rendition"


# True when a parsed journey.json is a rendition overlay rather than a full journey. Lets the scanner
# and loader route the two differently.
static func is_rendition(data: Dictionary) -> bool:
	return str(data.get("Type", "")) == RENDITION_TYPE


# ── Anchors / slot-fills (envelope PascalCase ↔ runtime snake_case) ──────────


static func _parse_anchors(raw: Array) -> Array:
	var out: Array = []
	for a: Variant in raw:
		if a is Dictionary:
			var d: Dictionary = a
			var rec: Dictionary = {"anchor": str(d.get("Anchor", "")), "edge": d.get("Edge", {})}
			if d.has("Slot"):  # fork open-slot fill — the base choice index it populates
				rec["slot"] = int(d["Slot"])
			out.append(rec)
	return out


static func _parse_slot_fills(raw: Array) -> Array:
	var out: Array = []
	for s: Variant in raw:
		if s is Dictionary:
			var sf: Dictionary = s
			(
				out
				. append(
					{
						"node": str(sf.get("Node", "")),
						"field": str(sf.get("Field", "")),
						"channel": str(sf.get("Channel", "")),
						"path": str(sf.get("Path", "")),
					}
				)
			)
	return out


static func _parse_aftercare_links(raw: Array) -> Array:
	var out: Array = []
	for l: Variant in raw:
		if l is Dictionary:
			var d: Dictionary = l
			(
				out
				. append(
					{
						"node": str(d.get("Node", "")),
						"to": str(d.get("To", "")),
						"text": str(d.get("Text", "")),
					}
				)
			)
	return out
