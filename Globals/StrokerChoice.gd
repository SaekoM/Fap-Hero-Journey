extends Node

# ---------------------------------------------------------------------------
# StrokerChoice  (autoload)
#
# Makes the device a player connects their stroker, so nobody has to find the STROKER button before anything
# moves (the commonest setup mistake by far). The rule is DeviceRouting.stroker_after_a_connect: the stroker the
# player picked themselves whenever it is connected, else the one in use, else the one that just connected.
# The STROKER button in Options only matters once two strokers are connected.
#
# It also saves two clicks of setup: Intiface is asked to scan as soon as it connects, and a saved Handy key or
# Autoblow token is checked at launch.
# ---------------------------------------------------------------------------

## The stroker changed (FHJ picked one, or the player did).
signal changed


func _ready() -> void:
	ButtplugService.connect("Connected", _on_intiface_connected)
	ButtplugService.connect("DeviceAdded", _on_intiface_device_added)
	SerialDeviceService.connect("Connected", _on_serial_connected)
	HandyService.connection_changed.connect(_on_handy_connection_changed)
	AutoblowService.connection_changed.connect(_on_autoblow_connection_changed)
	# A stroker marked before FHJ picked them was the player's own pick: it is kept as that, before anything
	# here can take another.
	if SettingsService.get_preferred_stroke_target() == "":
		SettingsService.set_preferred_stroke_target(SettingsService.get_stroke_target())
	# Devices that connected by themselves while the game was loading were missed by the signals above.
	_pick_after_a_connect.call_deferred("")
	_check_saved_cloud_devices.call_deferred()


## The stroke targets that can take a stroke now.
func connected_strokers() -> Array:
	var connected: Array = []
	if SerialDeviceService.SerialConnected:
		connected.append(DeviceRouting.SERIAL_TARGET)
	if HandyService.is_connected_ok():
		connected.append(DeviceRouting.HANDY_TARGET)
	if AutoblowService.is_connected_ok():
		connected.append(DeviceRouting.AUTOBLOW_TARGET)
	if ButtplugService.BpConnected:
		connected.append_array(
			DeviceRouting.intiface_stroke_targets(ButtplugService.GetDeviceCatalog())
		)
	return connected


## Whether the stroker is connected now.
func stroker_is_connected() -> bool:
	return connected_strokers().has(SettingsService.get_stroke_target())


## Whether `backend` (a DeviceRouting backend) is the one driving the stroker now.
func stroker_is_on(backend: String) -> bool:
	return (
		stroker_is_connected()
		and DeviceRouting.stroke_backend(SettingsService.get_stroke_target()) == backend
	)


## The player picked `target` themselves: it is the stroker now, and again whenever it connects.
func choose(target: String) -> void:
	SettingsService.set_preferred_stroke_target(target)
	_make_the_stroker(target)


func _on_intiface_connected() -> void:
	ButtplugService.StartScan()  # the devices are what the player connected for
	_pick_after_a_connect("")


func _on_intiface_device_added(_device_name: String, _index: int) -> void:
	var strokers: Array = DeviceRouting.intiface_stroke_targets(ButtplugService.GetDeviceCatalog())
	_pick_after_a_connect("" if strokers.is_empty() else str(strokers[-1]))


func _on_serial_connected() -> void:
	_pick_after_a_connect(DeviceRouting.SERIAL_TARGET)


func _on_handy_connection_changed(connected: bool) -> void:
	if connected:
		_pick_after_a_connect(DeviceRouting.HANDY_TARGET)


func _on_autoblow_connection_changed(connected: bool) -> void:
	if connected:
		_pick_after_a_connect(DeviceRouting.AUTOBLOW_TARGET)


func _pick_after_a_connect(just_connected: String) -> void:
	var current: String = SettingsService.get_stroke_target()
	var preferred: String = SettingsService.get_preferred_stroke_target()
	var stroker: String = DeviceRouting.stroker_after_a_connect(
		current, preferred, connected_strokers(), just_connected
	)
	if stroker != current:
		print("StrokerChoice: the stroker is now %s (was %s)" % [stroker, current])
		if preferred == "":
			# The first stroker a player connects is theirs until they pick another.
			SettingsService.set_preferred_stroke_target(stroker)
		_make_the_stroker(stroker)


func _make_the_stroker(target: String) -> void:
	SettingsService.set_stroke_target(target)
	SettingsService.save()
	# A round that is playing is routed again now; anything else is routed when it starts. Only serial
	# carries axes beyond the stroke, so which device strokes decides whether Auto Twist runs.
	FunscriptPlayer.ResolveOutputAgain()
	FunscriptPlayer.SetAutoTwist(SettingsService.get_auto_twist_gain())
	changed.emit()


# A saved Handy key or Autoblow token is checked at launch, so the device is ready (and can be picked as the
# stroker) without a visit to Options. Nothing is asked of a service with no key.
func _check_saved_cloud_devices() -> void:
	if HandyService.has_key() and not HandyService.is_connected_ok():
		HandyService.connect_and_sync()
	if AutoblowService.has_token() and not AutoblowService.is_connected_ok():
		AutoblowService.connect_and_check()
