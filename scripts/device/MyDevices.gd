class_name MyDevices
extends RefCounted

# Which device families Options shows in full (CONNECTION → MY DEVICES). The player ticks what they own;
# the rest of CONNECTION folds away under OTHER DEVICES, and DEVICES and TIMING leave out the rows that
# only those families use. Display only: nothing here connects, disconnects or changes a setting.
#
# Pure: the caller passes in what is ticked, connected and saved, so the rules are tested without a
# device or the settings file.

const INTIFACE: String = "intiface"
const SERIAL: String = "serial"
const HANDY: String = "handy"
const AUTOBLOW: String = "autoblow"
const RESTIM: String = "restim"

# Every family, in the order CONNECTION lists their sections.
const FAMILIES: Array = [INTIFACE, SERIAL, HANDY, AUTOBLOW, RESTIM]

# The name each family's tick carries in the MY DEVICES row.
const TICK_LABELS: Dictionary = {
	INTIFACE: "INTIFACE",
	SERIAL: "SERIAL T-CODE",
	HANDY: "THE HANDY",
	AUTOBLOW: "AUTOBLOW",
	RESTIM: "RESTIM",
}


# {family: true} for every family shown in full. `ticked` is what the player ticked; `in_use` the
# families that must never be hidden whatever the ticks say: connected right now, or the current
# stroker's. A saved key or token is not enough: with only the Handy ticked, an Autoblow token typed in
# once would keep the Autoblow's section on the page for good. Nothing ticked shows everything, so a
# fresh install never opens on an empty page.
static func shown(ticked: Array, in_use: Array) -> Dictionary:
	var result: Dictionary = {}
	var nothing_ticked: bool = true
	for family: String in FAMILIES:
		if ticked.has(family):
			nothing_ticked = false
	for family: String in FAMILIES:
		result[family] = nothing_ticked or ticked.has(family) or in_use.has(family)
	return result


# The family a stroke target (SettingsService stroke_target) belongs to; "" for none. Anything that is
# not one of the named single-device targets is a Buttplug actuator id, which is Intiface's.
static func family_of_stroke_target(target: String) -> String:
	if target == "":
		return ""
	if target == DeviceRouting.SERIAL_TARGET:
		return SERIAL
	if target == DeviceRouting.HANDY_TARGET:
		return HANDY
	if target == DeviceRouting.AUTOBLOW_TARGET:
		return AUTOBLOW
	return INTIFACE


# The families in use right now, for shown(): `connected` (families connected now) and the stroker's
# family.
static func in_use(connected: Array, stroke_family: String) -> Array:
	var result: Array = []
	for family: String in FAMILIES:
		if connected.has(family) or family == stroke_family:
			result.append(family)
	return result


# The ticks to start from, for a player who has never touched them: every family something shows is set
# up — in use (see in_use), set to connect at launch (`auto_connect`), or with a key or token saved
# (`with_saved_key`). Empty when nothing is, which shows everything (see shown).
static func derive(in_use_now: Array, auto_connect: Array, with_saved_key: Array = []) -> Array:
	var result: Array = []
	for family: String in FAMILIES:
		if in_use_now.has(family) or auto_connect.has(family) or with_saved_key.has(family):
			result.append(family)
	return result
