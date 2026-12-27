extends GdUnitTestSuite

# DeviceHealth: what the game knows of the devices a run is routed to, and what a report about one means.


func _health() -> DeviceHealth:
	var health: DeviceHealth = DeviceHealth.new()
	(
		health
		. set_devices(
			[
				{"id": "toy#0:vibrate:0", "name": "Lovense Hush", "role": DeviceHealth.ROLE_EXTRA},
				{"id": "handy", "name": "The Handy", "role": DeviceHealth.ROLE_STROKER},
			]
		)
	)
	return health


# ── Which devices ────────────────────────────────────────────────────────────


func test_the_stroker_is_found_whatever_order_the_devices_were_routed_in() -> void:
	var health: DeviceHealth = _health()
	assert_str(str(health.stroker()["id"])).is_equal("handy")
	assert_str(str(health.stroker()["state"])).is_equal(DeviceHealth.STATE_UNKNOWN)
	assert_bool(health.has_device("toy#0:vibrate:0")).is_true()
	assert_dict(health.device("nothing")).is_empty()
	assert_dict(DeviceHealth.new().stroker()).is_empty()


func test_what_is_known_of_a_device_is_kept_while_it_stays_routed() -> void:
	var health: DeviceHealth = _health()
	health.heard_from("handy")
	health.heard_from("toy#0:vibrate:0")
	# The next round routes the stroker again, and no longer the vibrator.
	health.set_devices([{"id": "handy", "name": "The Handy", "role": DeviceHealth.ROLE_STROKER}])
	assert_bool(bool(health.device("handy")["was_working"])).is_true()
	assert_bool(health.has_device("toy#0:vibrate:0")).is_false()
	# Routed again later, the vibrator starts from nothing known.
	health.set_devices(
		[{"id": "toy#0:vibrate:0", "name": "Lovense Hush", "role": DeviceHealth.ROLE_EXTRA}]
	)
	assert_bool(bool(health.device("toy#0:vibrate:0")["was_working"])).is_false()


func test_what_is_read_of_a_device_is_a_copy() -> void:
	var health: DeviceHealth = _health()
	var read: Dictionary = health.device("handy")
	read["state"] = DeviceHealth.STATE_DROPPED
	assert_bool(health.is_dropped("handy")).is_false()


# ── What the services report ─────────────────────────────────────────────────


func test_a_disconnect_drops_a_device_at_once_and_only_once() -> void:
	var health: DeviceHealth = _health()
	health.heard_from("handy")
	assert_str(health.dropped("handy", DeviceHealth.REASON_NETWORK)).is_equal(
		DeviceHealth.EVENT_DROPPED
	)
	assert_bool(health.is_dropped("handy")).is_true()
	assert_str(str(health.device("handy")["reason"])).is_equal(DeviceHealth.REASON_NETWORK)
	# Told again, nothing new happened, and the first reason stands.
	assert_str(health.dropped("handy", DeviceHealth.REASON_DEVICE)).is_equal(
		DeviceHealth.EVENT_NONE
	)
	assert_str(str(health.device("handy")["reason"])).is_equal(DeviceHealth.REASON_NETWORK)


func test_a_dropped_device_that_is_heard_from_is_back() -> void:
	var health: DeviceHealth = _health()
	assert_str(health.heard_from("handy")).is_equal(DeviceHealth.EVENT_NONE)
	health.dropped("handy", DeviceHealth.REASON_DEVICE)
	assert_str(health.heard_from("handy")).is_equal(DeviceHealth.EVENT_BACK)
	assert_bool(health.is_dropped("handy")).is_false()
	assert_str(str(health.device("handy")["reason"])).is_equal("")
	assert_str(health.heard_from("handy")).is_equal(DeviceHealth.EVENT_NONE)


# A device that was missing from the start and turns up later has not come "back": nothing to announce.
func test_a_device_that_turns_up_for_the_first_time_is_not_back() -> void:
	var health: DeviceHealth = _health()
	health.dropped("toy#0:vibrate:0", DeviceHealth.REASON_SERVER)
	assert_str(health.heard_from("toy#0:vibrate:0")).is_equal(DeviceHealth.EVENT_NONE)
	assert_bool(bool(health.device("toy#0:vibrate:0")["was_working"])).is_true()


func test_a_device_that_is_not_routed_is_ignored() -> void:
	var health: DeviceHealth = _health()
	assert_str(health.heard_from("serial")).is_equal(DeviceHealth.EVENT_NONE)
	assert_str(health.dropped("serial")).is_equal(DeviceHealth.EVENT_NONE)
	assert_bool(health.is_dropped("serial")).is_false()


# ── What that means for the round ────────────────────────────────────────────


func test_a_round_is_held_for_a_stroker_that_dropped_after_working() -> void:
	var health: DeviceHealth = _health()
	assert_bool(health.stroker_needs_the_round_held()).is_false()
	health.heard_from("handy")
	health.dropped("handy", DeviceHealth.REASON_DEVICE)
	assert_bool(health.stroker_needs_the_round_held()).is_true()
	health.heard_from("handy")
	assert_bool(health.stroker_needs_the_round_held()).is_false()


# A journey can be played with no device: a stroker that was never there is not waited for.
func test_a_round_is_not_held_for_a_stroker_that_never_worked() -> void:
	var health: DeviceHealth = _health()
	health.dropped("handy", DeviceHealth.REASON_NETWORK)
	assert_bool(health.is_dropped("handy")).is_true()
	assert_bool(health.stroker_needs_the_round_held()).is_false()
	assert_bool(DeviceHealth.new().stroker_needs_the_round_held()).is_false()


func test_an_extra_that_drops_is_named_and_does_not_hold_the_round() -> void:
	var health: DeviceHealth = _health()
	health.heard_from("handy")
	health.heard_from("toy#0:vibrate:0")
	health.dropped("toy#0:vibrate:0", DeviceHealth.REASON_DEVICE)
	assert_bool(health.stroker_needs_the_round_held()).is_false()
	var extras: Array = health.dropped_extras()
	assert_int(extras.size()).is_equal(1)
	assert_str(str(extras[0]["name"])).is_equal("Lovense Hush")
	# The stroker is never listed among the extras, and an extra that never worked is not listed.
	health.dropped("handy", DeviceHealth.REASON_DEVICE)
	assert_int(health.dropped_extras().size()).is_equal(1)
	var never_worked: DeviceHealth = _health()
	never_worked.dropped("toy#0:vibrate:0")
	assert_array(never_worked.dropped_extras()).is_empty()


# ── Words, and trying again ──────────────────────────────────────────────────


func test_the_card_names_the_device_and_says_what_to_check() -> void:
	assert_str(DeviceHealth.title_of(" The Handy ")).is_equal("THE HANDY DISCONNECTED")
	var reasons: Array = [
		DeviceHealth.REASON_DEVICE,
		DeviceHealth.REASON_SERVER,
		DeviceHealth.REASON_NETWORK,
		DeviceHealth.REASON_UNKNOWN,
	]
	var advice: Array = []
	for reason: String in reasons:
		var words: String = DeviceHealth.advice_for(reason)
		assert_str(words).is_not_empty()
		assert_bool(advice.has(words)).is_false()  # each reason has advice of its own
		advice.append(words)
	assert_str(DeviceHealth.advice_for("something new")).is_equal(
		DeviceHealth.advice_for(DeviceHealth.REASON_UNKNOWN)
	)


func test_retries_come_often_at_first_and_less_often_later() -> void:
	assert_float(DeviceHealth.retry_delay_secs(0.0)).is_equal(DeviceHealth.RETRY_EVERY_SECS)
	assert_float(DeviceHealth.retry_delay_secs(59.0)).is_equal(DeviceHealth.RETRY_EVERY_SECS)
	assert_float(DeviceHealth.retry_delay_secs(60.0)).is_equal(DeviceHealth.RETRY_EVERY_SECS_LATER)
	assert_float(DeviceHealth.retry_delay_secs(600.0)).is_equal(DeviceHealth.RETRY_EVERY_SECS_LATER)


# ── Which devices a run is routed to ─────────────────────────────────────────


func _ids_and_roles(devices: Array) -> Array:
	var read: Array = []
	for routed: Dictionary in devices:
		read.append("%s=%s" % [routed["id"], routed["role"]])
	return read


func test_the_routed_devices_come_from_the_saved_routing() -> void:
	var devices: Array = DeviceHealth.routed_devices(
		"handy",
		{"Lovense Hush#0:vibrate:0": "vibe1"},
		{},
		{"Machine#0:oscillate:0": "stroke_rate"},
		true
	)
	assert_array(_ids_and_roles(devices)).is_equal(
		["handy=stroker", "Lovense Hush#0=extra", "Machine#0=extra", "restim=extra"]
	)
	assert_str(str(devices[0]["name"])).is_equal("The Handy")
	assert_str(str(devices[1]["name"])).is_equal("Lovense Hush")


# One toy with a stroker and two motors routed is one device: the stroker.
func test_a_toy_routed_several_ways_is_one_device() -> void:
	var devices: Array = DeviceHealth.routed_devices(
		"Edge 2#0:linear:0",
		{
			"Edge 2#0:vibrate:0": "vibe1",
			"Edge 2#0:vibrate:1": "vibe2",
			"Hush#1:vibrate:0": "stroke"
		},
		{},
		{},
		false
	)
	assert_array(_ids_and_roles(devices)).is_equal(["Edge 2#0=stroker", "Hush#1=extra"])


func test_no_routing_is_no_devices_and_an_unreadable_route_is_left_out() -> void:
	assert_array(DeviceHealth.routed_devices("", {}, {}, {}, false)).is_empty()
	var devices: Array = DeviceHealth.routed_devices(
		"serial", {"not an actuator id": "vibe1"}, {}, {}, false
	)
	assert_array(_ids_and_roles(devices)).is_equal(["serial=stroker"])


func test_a_device_is_called_what_the_player_knows_it_by() -> void:
	assert_str(DeviceHealth.name_of("serial")).is_equal("The serial device")
	assert_str(DeviceHealth.name_of("autoblow")).is_equal("The Autoblow")
	assert_str(DeviceHealth.name_of("The Handy#2")).is_equal("The Handy")
	assert_bool(DeviceHealth.is_intiface_id("Edge 2#0")).is_true()
	assert_bool(DeviceHealth.is_intiface_id("handy")).is_false()
	assert_bool(DeviceHealth.is_intiface_id("restim")).is_false()
	assert_array(_health().ids()).is_equal(["handy", "toy#0:vibrate:0"])


# ── The banner ───────────────────────────────────────────────────────────────


func test_the_banner_names_the_stroker_that_dropped_and_what_to_check() -> void:
	var health: DeviceHealth = _health()
	assert_str(health.banner_text()).is_equal("")
	health.heard_from("handy")
	health.dropped("handy", DeviceHealth.REASON_NETWORK)
	assert_str(health.banner_text()).contains("THE HANDY DISCONNECTED")
	assert_str(health.banner_text()).contains(DeviceHealth.advice_for(DeviceHealth.REASON_NETWORK))
	health.heard_from("handy")
	assert_str(health.banner_text()).is_equal("")


func test_the_banner_names_an_extra_when_the_stroker_is_fine() -> void:
	var health: DeviceHealth = DeviceHealth.new()
	(
		health
		. set_devices(
			[
				{"id": "serial", "name": "The serial device", "role": DeviceHealth.ROLE_STROKER},
				{"id": "Hush#0", "name": "Hush", "role": DeviceHealth.ROLE_EXTRA},
				{"id": "Edge#1", "name": "Edge", "role": DeviceHealth.ROLE_EXTRA},
			]
		)
	)
	for id: String in health.ids():
		health.heard_from(id)
	health.dropped("Hush#0", DeviceHealth.REASON_DEVICE)
	assert_str(health.banner_text()).is_equal("✕  HUSH DISCONNECTED")
	health.dropped("Edge#1", DeviceHealth.REASON_DEVICE)
	assert_str(health.banner_text()).is_equal("✕  HUSH DISCONNECTED  (+1 MORE)")
	# A device that was never there says nothing: a journey can be played without it.
	var never_there: DeviceHealth = _health()
	never_there.dropped("handy", DeviceHealth.REASON_DEVICE)
	assert_str(never_there.banner_text()).is_equal("")
