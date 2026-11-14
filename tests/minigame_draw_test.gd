extends GdUnitTestSuite

# The shapes mini-games are drawn from (MiniGameDraw). What a material looks like can only be judged on screen, so
# this covers what can be checked: where rough's specks fall, and that every shape draws in every material.


func _material(material: String) -> MiniGameStyle:
	return MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_CUSTOM, "material": material}, {}, UITheme.COLOUR_MODE_OFF
	)


func _has_point_near(points: PackedVector2Array, wanted: Vector2) -> bool:
	for point: Vector2 in points:
		if point.is_equal_approx(wanted):
			return true
	return false


# ── Rough's specks ───────────────────────────────────────────────────────────


func test_specks_fall_inside_their_shape() -> void:
	var rect: Rect2 = Rect2(40.0, 10.0, 300.0, 56.0)
	var points: PackedVector2Array = MiniGameDraw.fleck_points(rect)
	assert_bool(points.size() > 0).is_true()
	for point: Vector2 in points:
		assert_bool(rect.has_point(point)).is_true()
		assert_bool(rect.has_point(point + Vector2.ONE * MiniGameDraw.FLECK_SIZE)).is_true()


func test_the_same_shape_always_gets_the_same_specks() -> void:
	var rect: Rect2 = Rect2(0.0, 10.0, 200.0, 56.0)
	assert_array(Array(MiniGameDraw.fleck_points(rect))).is_equal(
		Array(MiniGameDraw.fleck_points(rect))
	)


# A meter's fill grows across specks that stay where they are, rather than dragging them along.
func test_specks_stay_put_as_a_shape_grows() -> void:
	var short: Rect2 = Rect2(0.0, 0.0, 120.0, 22.0)
	var long: Rect2 = Rect2(0.0, 0.0, 400.0, 22.0)
	var long_points: PackedVector2Array = MiniGameDraw.fleck_points(long)
	# A speck right at the short shape's growing edge may not have fitted yet, so look clear of it.
	var settled: Rect2 = short.grow_individual(0.0, 0.0, -MiniGameDraw.FLECK_CELL, 0.0)
	var checked: int = 0
	for point: Vector2 in MiniGameDraw.fleck_points(short):
		if settled.has_point(point):
			checked += 1
			assert_bool(_has_point_near(long_points, point)).is_true()
	assert_bool(checked > 0).is_true()


func test_specks_spread_across_a_shape() -> void:
	var rect: Rect2 = Rect2(0.0, 0.0, 480.0, 48.0)
	var left: int = 0
	var right: int = 0
	for point: Vector2 in MiniGameDraw.fleck_points(rect):
		if point.x < rect.size.x / 2.0:
			left += 1
		else:
			right += 1
	assert_bool(left > 10).is_true()
	assert_bool(right > 10).is_true()


func test_a_shape_too_small_for_a_speck_has_none() -> void:
	assert_int(MiniGameDraw.fleck_points(Rect2(5.0, 5.0, 3.0, 3.0)).size()).is_equal(0)


func test_a_discs_specks_stay_inside_the_circle() -> void:
	var centre: Vector2 = Vector2(100.0, 100.0)
	var radius: float = 40.0
	var box: Rect2 = Rect2(centre - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	var inside: PackedVector2Array = MiniGameDraw.points_within(
		MiniGameDraw.fleck_points(box), centre, radius
	)
	assert_bool(inside.size() > 0).is_true()
	for point: Vector2 in inside:
		assert_bool(point.distance_to(centre) <= radius).is_true()


# ── Every shape in every material ────────────────────────────────────────────


class Canvas:
	extends Control

	var style: MiniGameStyle
	var drew: bool = false

	func _draw() -> void:
		var track: Rect2 = Rect2(0.0, 0.0, 300.0, 56.0)
		MiniGameDraw.well(self, track, style)
		MiniGameDraw.slab(self, Rect2(0.0, 0.0, 120.0, 56.0), style.accent, style)
		MiniGameDraw.slab(self, Rect2(0.0, 0.0, 0.0, 56.0), style.accent, style)
		MiniGameDraw.slab(self, Rect2(0.0, 0.0, 1.0, 1.0), style.accent, style)
		MiniGameDraw.well_edge(self, track, style)
		MiniGameDraw.disc(self, Vector2(40.0, 100.0), 13.0, style.accent, style)
		MiniGameDraw.disc(self, Vector2(80.0, 100.0), 0.0, style.accent, style)
		drew = true


func test_every_shape_draws_in_every_material() -> void:
	for material: String in MiniGameStyle.MATERIALS:
		var canvas: Canvas = auto_free(Canvas.new())
		canvas.style = _material(material)
		canvas.size = Vector2(300.0, 140.0)
		add_child(canvas)
		await await_idle_frame()
		await await_idle_frame()
		assert_bool(canvas.drew).is_true()


# The lamps, the score meter and Stop the Bar's track are the first to be drawn from the shapes.
func test_stop_the_bar_draws_in_every_material() -> void:
	var definition: Dictionary = MiniGameLibrary.new_definition(StopTheBarGame.KIND)
	for material: String in MiniGameStyle.MATERIALS:
		var view: StopTheBarView = auto_free(StopTheBarView.new())
		add_child(view)
		view.set_process(false)
		view.setup(
			definition,
			StopTheBarGame.new(definition["knobs"], 1),
			preload("res://tests/recording_device.gd").new(),
			null,
			_material(material)
		)
		await await_idle_frame()
		await await_idle_frame()
		assert_str(view._stage.style.material).is_equal(material)
