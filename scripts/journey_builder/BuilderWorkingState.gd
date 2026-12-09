class_name BuilderWorkingState
extends RefCounted

## The Journey Builder's whole working state as one value: everything an author can change, gathered in
## one place so that "is there unsaved work", a draft (JourneyDraft) and the change view all read the same
## thing. See DRAFTS_DESIGN.md section 2.
##
## A state is {graph, fields, cover, map_backdrops}:
##   graph          {start, nodes, comments, groups, finish_node}, the builder's graph snapshot
##   fields         {<name>: value} for every builder field whose name begins with "_journey_"
##   cover          the cover image's path
##   map_backdrops  the stack of map backdrop layers
##
## The fields are gathered by REFLECTION, not from a hand-written list. There are some forty of them and
## every release adds more; a field left off a list would make an edit to it invisible: not unsaved, not in
## the draft, not in the change view. That is the one failure here that silently destroys work.

const FIELD_PREFIX: String = "_journey_"


# The state of `builder` (the JourneyBuilder, or anything with "_journey_" fields), with the parts that
# are not fields handed in: its graph snapshot, cover path and map backdrops. The fields are copied here;
# `graph` and `map_backdrops` must already be copies of the builder's own (the builder's snapshot is one),
# so that the state stays as it was while the builder goes on being edited. They are not copied again:
# this runs on every autosave tick, over the whole journey.
static func capture(
	builder: Object, graph: Dictionary, cover: String, map_backdrops: Array
) -> Dictionary:
	return {
		"graph": graph,
		"fields": fields_of(builder),
		"cover": cover,
		"map_backdrops": map_backdrops,
	}


# Every "_journey_" field of `builder` and a copy of its value.
#
# A field holding a node or a resource is left out: it has no value that can be compared or written to a
# file. None of the fields should hold one, but a future one might.
static func fields_of(builder: Object) -> Dictionary:
	var fields: Dictionary = {}
	for property: Dictionary in builder.get_property_list():
		var field: String = str(property.get("name", ""))
		if not field.begins_with(FIELD_PREFIX):
			continue
		var value: Variant = builder.get(field)
		if value is Object:
			continue
		fields[field] = _copy_of(value)
	return fields


# Puts `fields` back on `builder`: each one the builder still has. A field the builder no longer has (a
# draft written by another version) is left out, and one the draft lacks keeps the value it has now.
static func apply_fields(builder: Object, fields: Dictionary) -> void:
	var own_fields: Dictionary = fields_of(builder)
	for field: String in fields:
		if own_fields.has(field):
			builder.set(field, _copy_of(fields[field]))


# A state as one comparable string: two states are the same work exactly when their signatures are equal.
# Keys are written in sorted order, so the order fields were gathered in does not matter.
static func signature_of(state: Dictionary) -> String:
	return JSON.stringify(state)


static func _copy_of(value: Variant) -> Variant:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value
