class_name PauseKeys
extends RefCounted

# The in-run keys listed on the pause card, extracted from GameLoop so the list can be tested on its own.
# Pure: the caller passes in what is true of the round right now, and gets back only the keys that do
# something in it. Each row mirrors a branch of GameLoop._input; when a hotkey there changes, change it
# here too, or the card will teach the player a key that does nothing.
#
# `facts` keys (a missing one counts as false / empty):
#   map_enabled        the journey shows its map (M)
#   items_allowed      the inventory can be opened this round (Tab)
#   finish_offered     "I came" is offered this round (hold F)
#   finish_label       the journey's own name for "I came"
#   serial_connected   a serial device is connected, so [ ] has a delay to move
#   intiface_connected Intiface is connected, so ; ' has a delay to move
#   delay_step_ms      how far one press of a delay key moves it
#
# Each row is {"key": what to press, "action": what it does}, both already in the card's ALL CAPS.


static func rows(facts: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append(_row("SPACE", "RESUME"))
	out.append(_row("S", "QUICK SETTINGS"))
	if bool(facts.get("items_allowed", false)):
		out.append(_row("TAB", "INVENTORY"))
	if bool(facts.get("map_enabled", false)):
		out.append(_row("M", "JOURNEY MAP"))
	var finish_label: String = str(facts.get("finish_label", "")).strip_edges()
	if bool(facts.get("finish_offered", false)) and finish_label != "":
		out.append(_row("HOLD F", finish_label.to_upper()))
	out.append(_row("HOLD ESC", "EXIT TO MENU"))
	var step: int = int(facts.get("delay_step_ms", 0))
	if bool(facts.get("serial_connected", false)):
		out.append(_row("[  ]", "SERIAL DELAY −/+ %d MS" % step))
	if bool(facts.get("intiface_connected", false)):
		out.append(_row(";  '", "INTIFACE DELAY −/+ %d MS" % step))
	return out


static func _row(key: String, action: String) -> Dictionary:
	return {"key": key, "action": action}
