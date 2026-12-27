extends GdUnitTestSuite

# BuilderWorkingState: the Journey Builder's whole working state as one value, which unsaved-work
# tracking, drafts and the change view all read.


# Stands in for the builder: fields an author changes, one that holds an object, and one that is not a
# journey field at all.
class StandInBuilder:
	extends RefCounted
	var _journey_name: String = "Night Shift"
	var _journey_tags: Array = ["slow"]
	var _journey_style: Dictionary = {"font": "plain"}
	var _journey_holder: RefCounted = RefCounted.new()
	var _selected_node: String = "n_1"


func _state_of(builder: StandInBuilder, cover: String = "", backdrops: Array = []) -> Dictionary:
	return BuilderWorkingState.capture(builder, {"start": "a", "nodes": {}}, cover, backdrops)


func test_every_journey_field_is_gathered_and_nothing_else() -> void:
	var fields: Dictionary = BuilderWorkingState.fields_of(StandInBuilder.new())
	assert_str(str(fields["_journey_name"])).is_equal("Night Shift")
	assert_array(fields["_journey_tags"]).is_equal(["slow"])
	assert_bool(fields.has("_selected_node")).is_false()
	# A field holding an object has no value to compare or write down.
	assert_bool(fields.has("_journey_holder")).is_false()


func test_a_state_does_not_change_when_the_builder_does() -> void:
	var builder: StandInBuilder = StandInBuilder.new()
	var state: Dictionary = _state_of(builder)
	builder._journey_tags.append("fast")
	builder._journey_style["font"] = "bold"
	assert_array(state["fields"]["_journey_tags"]).is_equal(["slow"])
	assert_str(str(state["fields"]["_journey_style"]["font"])).is_equal("plain")


func test_the_same_work_has_the_same_signature() -> void:
	var first: String = BuilderWorkingState.signature_of(_state_of(StandInBuilder.new()))
	var second: String = BuilderWorkingState.signature_of(_state_of(StandInBuilder.new()))
	assert_str(first).is_equal(second)


# The cover and the map backdrops are not fields, and used to be left out: changing only them did not
# count as unsaved work.
func test_a_change_to_a_field_the_cover_or_a_backdrop_changes_the_signature() -> void:
	var builder: StandInBuilder = StandInBuilder.new()
	var before: String = BuilderWorkingState.signature_of(_state_of(builder))
	(
		assert_str(BuilderWorkingState.signature_of(_state_of(builder, "C:/art/cover.png")))
		. is_not_equal(before)
	)
	var backdrop: Array = [{"path": "C:/art/map.png", "offset": Vector2(4, 2), "scale": 1.0}]
	assert_str(BuilderWorkingState.signature_of(_state_of(builder, "", backdrop))).is_not_equal(
		before
	)
	builder._journey_name = "Day Shift"
	assert_str(BuilderWorkingState.signature_of(_state_of(builder))).is_not_equal(before)


func test_fields_are_put_back_and_unknown_ones_are_left_out() -> void:
	var builder: StandInBuilder = StandInBuilder.new()
	var holder: RefCounted = builder._journey_holder
	var fields: Dictionary = {
		"_journey_name": "Restored",
		"_journey_tags": ["a", "b"],
		"_journey_from_another_version": 7,
		"_journey_holder": "not an object",
	}
	BuilderWorkingState.apply_fields(builder, fields)
	assert_str(builder._journey_name).is_equal("Restored")
	assert_array(builder._journey_tags).is_equal(["a", "b"])
	# A field the draft lacks keeps its value; one that holds an object is never written to.
	assert_str(str(builder._journey_style["font"])).is_equal("plain")
	assert_object(builder._journey_holder).is_same(holder)
	# What was put back is a copy: changing the builder does not reach into the draft's fields.
	builder._journey_tags.append("c")
	assert_array(fields["_journey_tags"]).is_equal(["a", "b"])
