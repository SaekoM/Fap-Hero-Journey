class_name DeviceHealth
extends RefCounted

## What the game knows of the devices a run is routed to: which is the stroker, which are extras, and
## whether each is working or has dropped, and why. Pure: no service is asked and nothing is sent. The
## services tell it what happened (a command went through, one failed, a disconnect event), and it
## answers with what that means. See DEVICE_REMEDIATION_DESIGN.md section 2.
##
## One instance lives for a run. The banner, the notices and the card a round pauses under all read it,
## so they cannot disagree about what is connected.
##
## A device is {id, name, role, state, reason, failures, was_working}:
##   id           what the routing calls it: "serial", "handy", "autoblow", or an Intiface actuator's id
##   name         what the player calls it, for the card and the banner
##   role         ROLE_STROKER (one at most) or ROLE_EXTRA (a vibrator, constrict, oscillate, e-stim)
##   state        STATE_UNKNOWN until it is heard of, then STATE_WORKING or STATE_DROPPED
##   reason       why it dropped (REASON_*), "" while it has not
##   was_working  it has worked at some point in this run

const ROLE_STROKER: String = "stroker"
const ROLE_EXTRA: String = "extra"

const STATE_UNKNOWN: String = "unknown"
const STATE_WORKING: String = "working"
const STATE_DROPPED: String = "dropped"

## Why a device dropped, as far as can be told.
const REASON_DEVICE: String = "device"  # unplugged, switched off, out of battery or out of range
const REASON_SERVER: String = "server"  # Intiface closed the connection
const REASON_NETWORK: String = "network"  # the device's online service can't be reached
const REASON_UNKNOWN: String = "unknown"

## What a report changed.
const EVENT_NONE: String = ""
const EVENT_DROPPED: String = "dropped"
const EVENT_BACK: String = "back"

## While a round is held for a dropped stroker, the connection is tried again this often: soon at first,
## then less often once it has been gone a while.
const RETRY_EVERY_SECS: float = 3.0
const RETRY_EVERY_SECS_LATER: float = 10.0
const RETRY_SLOWS_AFTER_SECS: float = 60.0

## The ids of the devices that are not Intiface's: every other id is an Intiface device's ("Edge 2#0").
const SERIAL_ID: String = "serial"
const HANDY_ID: String = "handy"
const AUTOBLOW_ID: String = "autoblow"
const RESTIM_ID: String = "restim"

var _devices: Dictionary = {}  # id -> device
var _order: Array[String] = []  # ids in the order they were routed, the stroker's first

# ── Which devices ────────────────────────────────────────────────────────────


# The devices this run is routed to, [{id, name, role}], replacing the ones before. A device that is
# still routed keeps what is known of it; one that no longer is, is forgotten.
func set_devices(devices: Array) -> void:
	var kept: Dictionary = {}
	_order.clear()
	for routed: Variant in devices:
		if not (routed is Dictionary):
			continue
		var id: String = str((routed as Dictionary).get("id", ""))
		if id == "" or kept.has(id):
			continue
		var known: Dictionary = _devices.get(id, _new_device(id))
		known["name"] = str((routed as Dictionary).get("name", id))
		known["role"] = (
			ROLE_STROKER
			if str((routed as Dictionary).get("role", ROLE_EXTRA)) == ROLE_STROKER
			else ROLE_EXTRA
		)
		kept[id] = known
		if known["role"] == ROLE_STROKER:
			_order.push_front(id)
		else:
			_order.append(id)
	_devices = kept


static func _new_device(id: String) -> Dictionary:
	return {
		"id": id,
		"name": id,
		"role": ROLE_EXTRA,
		"state": STATE_UNKNOWN,
		"reason": "",
		"was_working": false,
	}


# The devices a run is routed to, [{id, name, role}], from the player's routing as it is SAVED, whether
# or not each is connected: a device that has dropped is still one the run is routed to. `stroke_target`
# and the three route maps are as SettingsService holds them (DeviceRouting): a sentinel or an actuator
# id for the stroker, and actuator ids as the maps' keys. `restim_in_use`: restim is connected, which is
# all it takes for it to be driven.
static func routed_devices(
	stroke_target: String,
	vibration_routes: Dictionary,
	constrict_routes: Dictionary,
	oscillate_routes: Dictionary,
	restim_in_use: bool
) -> Array:
	var devices: Array = []
	var routed: Dictionary = {}
	var stroker_id: String = _device_id_of(stroke_target)
	if stroker_id != "":
		routed[stroker_id] = true
		devices.append({"id": stroker_id, "name": name_of(stroker_id), "role": ROLE_STROKER})
	for routes: Dictionary in [vibration_routes, constrict_routes, oscillate_routes]:
		for actuator_id: Variant in routes:
			var extra_id: String = _device_id_of(str(actuator_id))
			# A toy that strokes and also vibrates is one device, and it is the stroker.
			if extra_id == "" or routed.has(extra_id):
				continue
			routed[extra_id] = true
			devices.append({"id": extra_id, "name": name_of(extra_id), "role": ROLE_EXTRA})
	if restim_in_use:
		devices.append({"id": RESTIM_ID, "name": name_of(RESTIM_ID), "role": ROLE_EXTRA})
	return devices


# The device a stroke target or an actuator id belongs to: the sentinel itself, or the Intiface device's
# id ("Edge 2#0" of "Edge 2#0:vibrate:1"). "" for nothing, or for an id that can't be read.
static func _device_id_of(target: String) -> String:
	if target == "" or [SERIAL_ID, HANDY_ID, AUTOBLOW_ID].has(target):
		return target
	return str(DeviceRouting.parse_actuator_id(target).get("device", ""))


# What the player knows a device by.
static func name_of(id: String) -> String:
	match id:
		SERIAL_ID:
			return "The serial device"
		HANDY_ID:
			return "The Handy"
		AUTOBLOW_ID:
			return "The Autoblow"
		RESTIM_ID:
			return "restim"
	# An Intiface device's id is its name and which of that name it is: "Edge 2#0".
	var numbered_from: int = id.rfind("#")
	return id.substr(0, numbered_from) if numbered_from > 0 else id


static func is_intiface_id(id: String) -> bool:
	return id != "" and not [SERIAL_ID, HANDY_ID, AUTOBLOW_ID, RESTIM_ID].has(id)


func has_device(id: String) -> bool:
	return _devices.has(id)


# The ids of the routed devices, the stroker's first.
func ids() -> Array:
	return _order.duplicate()


# A copy of what is known of one device, {} for one that is not routed.
func device(id: String) -> Dictionary:
	return (_devices[id] as Dictionary).duplicate() if _devices.has(id) else {}


# The stroker, {} when none is routed.
func stroker() -> Dictionary:
	for id: String in _order:
		if (_devices[id] as Dictionary)["role"] == ROLE_STROKER:
			return device(id)
	return {}


# ── What the services report ─────────────────────────────────────────────────


# A command reached the device, or it reported itself connected. EVENT_BACK when it had dropped after
# working in this run: a device that was missing from the start and now turns up has not come "back".
func heard_from(id: String) -> String:
	if not _devices.has(id):
		return EVENT_NONE
	var known: Dictionary = _devices[id]
	var is_back: bool = known["state"] == STATE_DROPPED and bool(known["was_working"])
	known["state"] = STATE_WORKING
	known["reason"] = ""
	known["was_working"] = true
	return EVENT_BACK if is_back else EVENT_NONE


# The device disconnected: its service said so. EVENT_DROPPED, or EVENT_NONE for one already known to
# have dropped, which keeps the first reason it was given.
func dropped(id: String, reason: String = REASON_UNKNOWN) -> String:
	if not _devices.has(id):
		return EVENT_NONE
	var known: Dictionary = _devices[id]
	if known["state"] == STATE_DROPPED:
		return EVENT_NONE
	known["state"] = STATE_DROPPED
	known["reason"] = reason
	return EVENT_DROPPED


# ── What that means for the round ────────────────────────────────────────────


func is_dropped(id: String) -> bool:
	return _devices.has(id) and (_devices[id] as Dictionary)["state"] == STATE_DROPPED


# Whether a round should be held for the stroker: it has dropped, and it was working earlier in this
# run. A stroker that was never there is not waited for: a journey can be played with no device.
func stroker_needs_the_round_held() -> bool:
	var the_stroker: Dictionary = stroker()
	if the_stroker.is_empty():
		return false
	return the_stroker["state"] == STATE_DROPPED and bool(the_stroker["was_working"])


# The extras that have dropped after working in this run, in the order they were routed: named in a
# notice, while the round carries on.
func dropped_extras() -> Array:
	var extras: Array = []
	for id: String in _order:
		var known: Dictionary = _devices[id]
		if (
			known["role"] == ROLE_EXTRA
			and known["state"] == STATE_DROPPED
			and bool(known["was_working"])
		):
			extras.append(known.duplicate())
	return extras


# What the banner at the top of a round says, "" for nothing to say: the stroker that dropped and what
# to check, or else the extras that did.
func banner_text() -> String:
	if stroker_needs_the_round_held():
		var the_stroker: Dictionary = stroker()
		return (
			"✕  %s  —  %s"
			% [title_of(str(the_stroker["name"])), advice_for(str(the_stroker["reason"]))]
		)
	var extras: Array = dropped_extras()
	if extras.is_empty():
		return ""
	var named: String = title_of(str((extras[0] as Dictionary)["name"]))
	if extras.size() > 1:
		named += "  (+%d MORE)" % (extras.size() - 1)
	return "✕  %s" % named


# ── Words for the card, the banner and the notices ───────────────────────────


# "THE HANDY DISCONNECTED", from the name the player knows the device by.
static func title_of(device_name: String) -> String:
	return "%s DISCONNECTED" % device_name.strip_edges().to_upper()


# What to check, for the reason a device dropped.
static func advice_for(reason: String) -> String:
	match reason:
		REASON_DEVICE:
			return "The device is not answering. Check that it is switched on, charged and in range."
		REASON_SERVER:
			return "Intiface closed the connection. Check that Intiface Central is still running."
		REASON_NETWORK:
			return "FHJ can't reach the device's online service. Check your internet connection."
	return "FHJ lost contact with the device."


# ── Trying again ─────────────────────────────────────────────────────────────


# How long to wait before the next try at reconnecting, for a device that dropped `secs_since_the_drop` ago.
static func retry_delay_secs(secs_since_the_drop: float) -> float:
	if secs_since_the_drop >= RETRY_SLOWS_AFTER_SECS:
		return RETRY_EVERY_SECS_LATER
	return RETRY_EVERY_SECS
