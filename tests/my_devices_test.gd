extends GdUnitTestSuite

# Which device families Options shows in full (MyDevices), and the ticks a player starts from.


func _shown_families(ticked: Array, in_use: Array) -> Array:
	var shown: Dictionary = MyDevices.shown(ticked, in_use)
	var result: Array = []
	for family: String in MyDevices.FAMILIES:
		if shown[family]:
			result.append(family)
	return result


func test_nothing_ticked_shows_every_family() -> void:
	assert_array(_shown_families([], [])).is_equal(MyDevices.FAMILIES)


func test_only_the_ticked_families_show() -> void:
	assert_array(_shown_families([MyDevices.HANDY], [])).is_equal([MyDevices.HANDY])


func test_a_family_in_use_shows_even_unticked() -> void:
	var shown: Array = _shown_families([MyDevices.HANDY], [MyDevices.SERIAL])
	assert_array(shown).is_equal([MyDevices.SERIAL, MyDevices.HANDY])


func test_an_unknown_tick_does_not_count_as_a_tick() -> void:
	assert_array(_shown_families(["gone"], [])).is_equal(MyDevices.FAMILIES)


func test_in_use_takes_connected_and_the_stroker() -> void:
	var families: Array = MyDevices.in_use([MyDevices.RESTIM], MyDevices.INTIFACE)
	assert_array(families).is_equal([MyDevices.INTIFACE, MyDevices.RESTIM])


func test_in_use_is_empty_when_nothing_is_set_up() -> void:
	assert_array(MyDevices.in_use([], "")).is_empty()


func test_a_saved_key_ticks_a_family_the_first_time_only() -> void:
	var first_ticks: Array = MyDevices.derive([], [], [MyDevices.AUTOBLOW])
	assert_array(first_ticks).is_equal([MyDevices.AUTOBLOW])
	# Later, with only the Handy ticked, the Autoblow's saved token no longer keeps it on the page.
	assert_array(_shown_families([MyDevices.HANDY], MyDevices.in_use([], ""))).is_equal(
		[MyDevices.HANDY]
	)


func test_each_stroke_target_belongs_to_its_family() -> void:
	assert_str(MyDevices.family_of_stroke_target("")).is_equal("")
	assert_str(MyDevices.family_of_stroke_target(DeviceRouting.SERIAL_TARGET)).is_equal(
		MyDevices.SERIAL
	)
	assert_str(MyDevices.family_of_stroke_target(DeviceRouting.HANDY_TARGET)).is_equal(
		MyDevices.HANDY
	)
	assert_str(MyDevices.family_of_stroke_target(DeviceRouting.AUTOBLOW_TARGET)).is_equal(
		MyDevices.AUTOBLOW
	)
	var actuator: String = DeviceRouting.make_actuator_id("Launch#0", "linear", 0)
	assert_str(MyDevices.family_of_stroke_target(actuator)).is_equal(MyDevices.INTIFACE)


func test_derive_ticks_what_is_set_up() -> void:
	var ticks: Array = MyDevices.derive([MyDevices.HANDY], [MyDevices.SERIAL])
	assert_array(ticks).is_equal([MyDevices.SERIAL, MyDevices.HANDY])


func test_derive_ticks_nothing_when_nothing_is_set_up() -> void:
	assert_array(MyDevices.derive([], [])).is_empty()
