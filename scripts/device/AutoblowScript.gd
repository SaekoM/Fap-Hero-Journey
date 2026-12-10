class_name AutoblowScript
extends RefCounted

# Pure helpers for AutoblowService: the script a device is sent, the multipart body that carries it, which API a
# device answers on, how fast filler runs, and how long a rate limit asks us to wait. Kept off the autoload so it's
# unit-testable without one, like HandyPoints for the Handy.
#
# Autoblow's API (developers.autoblow.com, HTTP API v1) takes a WHOLE funscript per round rather than a stream. It
# has no stroke-range setting for scripts, so the player's range is baked into the positions here.

const DEVICE_ULTRA: String = "autoblow-ultra"
const DEVICE_VACUGLIDE: String = "vacuglide"
# The path each device's API lives under, keyed by the deviceType its /connected answers with.
const API_PREFIXES: Dictionary = {DEVICE_ULTRA: "/autoblow", DEVICE_VACUGLIDE: "/vacuglide"}
const DEVICE_NAMES: Dictionary = {DEVICE_ULTRA: "Autoblow Ultra", DEVICE_VACUGLIDE: "Vacuglide"}
# Every cluster is a host under this domain.
const CLUSTER_DOMAIN: String = ".autoblowapi.com"

# The API's limits on a sync script.
const MAX_ACTIONS: int = 100000
const MAX_LAST_ACTION_MS: int = 16777214

# Filler speed: the API takes 0-100 % with no stated stroke rate, so this is a guess to tune on a real device.
# A half-stroke this long or shorter runs at 100 %; this long or longer at the slowest speed that still moves.
const FASTEST_HALF_STROKE_MS: int = 150
const SLOWEST_HALF_STROKE_MS: int = 1500
const SLOWEST_SPEED: int = 5
# How much a stroke's travel counts toward the speed of a device that only has a speed, as points to draw a line
# through: (share of the full stroke, weight). The same curve an Intiface oscillator reads (FunscriptPlayer), so a
# short stroke is gentle and a full one is the whole speed of its rhythm.
const TRAVEL_WEIGHTS: Array = [[0.0, 0.0], [0.2, 0.3], [0.5, 0.7], [1.0, 1.0]]
# A rhythm of notes (Echo) on a device that only has a speed: it idles, and jumps to the beat speed on each note
# for this long, or for half the wait before the next note if that is shorter.
const NOTE_IDLE_SPEED: int = 10
const NOTE_BEAT_SPEED: int = 85
const NOTE_BEAT_MS: int = 220
# The Ultra's oscillator needs its low and high points at least this far apart.
const MIN_OSCILLATE_SPAN: int = 10

const RATE_LIMIT_FALLBACK_WAIT_MS: int = 2000  # a 429 without a usable reset header
const RATE_LIMIT_LONGEST_WAIT_MS: int = 30000


# The script as sent: HSP-style points ({t, x}) squeezed into the player's stroke range, cut to the API's limits,
# as funscript JSON bytes.
static func funscript_bytes(points: Array, range_min: int, range_max: int) -> PackedByteArray:
	var actions: Array = []
	for point: Dictionary in points:
		var at: int = int(point["t"])
		if at > MAX_LAST_ACTION_MS or actions.size() >= MAX_ACTIONS:
			break
		actions.append({"at": at, "pos": in_range(int(point["x"]), range_min, range_max)})
	return (
		JSON
		. stringify({"version": "1.0", "inverted": false, "range": 100, "actions": actions})
		. to_utf8_buffer()
	)


# A 0-100 position placed inside the player's stroke range (range_min..range_max), so 0 lands on the bottom of the
# range and 100 on its top.
static func in_range(pos: int, range_min: int, range_max: int) -> int:
	var low: int = clampi(mini(range_min, range_max), 0, 100)
	var high: int = clampi(maxi(range_min, range_max), 0, 100)
	return roundi(lerpf(low, high, clampi(pos, 0, 100) / 100.0))


# A multipart/form-data body carrying one file field named "file". Returns {content_type, body}.
static func multipart_file(
	file_name: String, file_bytes: PackedByteArray, boundary: String
) -> Dictionary:
	var body: PackedByteArray = PackedByteArray()
	var head: String = (
		(
			'--%s\r\nContent-Disposition: form-data; name="file"; filename="%s"\r\n'
			% [boundary, file_name]
		)
		+ "Content-Type: application/json\r\n\r\n"
	)
	body.append_array(head.to_utf8_buffer())
	body.append_array(file_bytes)
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	return {"content_type": "multipart/form-data; boundary=" + boundary, "body": body}


# The host of the cluster a device is on, from what /connected names: a whole host
# ("eu-central-1.autoblowapi.com") or a bare region ("eu-central-1"). "" for anything else, so the device's
# token is only ever sent to a host of Autoblow's own. (The check is HiddenAddict's, from pull request 18.)
static func cluster_host(named_cluster: String) -> String:
	var region: String = named_cluster.strip_edges().to_lower().trim_suffix(CLUSTER_DOMAIN)
	var region_pattern: RegEx = RegEx.create_from_string("^[a-z0-9]+(-[a-z0-9]+)+$")
	if region_pattern.search(region) == null:
		return ""
	return region + CLUSTER_DOMAIN


# The base URL of the cluster at `host_name` (as cluster_host gives it), or "" for none.
static func cluster_base_url(host_name: String) -> String:
	var host: String = host_name.strip_edges()
	return "https://" + host if host != "" else ""


# The API path prefix for a device type, or "" for one this build doesn't drive (the VacuPump, by decision).
static func api_prefix(device_type: String) -> String:
	return str(API_PREFIXES.get(device_type, ""))


# A filler stroke's half-cycle as the API's 0-100 % speed: shorter half-strokes are faster.
static func filler_speed(half_cycle_ms: int) -> int:
	var share: float = inverse_lerp(
		float(SLOWEST_HALF_STROKE_MS), float(FASTEST_HALF_STROKE_MS), float(half_cycle_ms)
	)
	return clampi(roundi(lerpf(SLOWEST_SPEED, 100.0, clampf(share, 0.0, 1.0))), SLOWEST_SPEED, 100)


# The speed of a device that has no stroke length, for a filler stroke that travels `travel` (0-100) each
# half-cycle: the rhythm's speed, weighed by how far the stroke goes. So a game that deepens its stroke as the
# player gets closer speeds such a device up, as it does a stroker's hand. A stroke that goes nowhere is 0: stopped.
static func stroke_speed(half_cycle_ms: int, travel: int) -> int:
	var share: float = clampf(travel / 100.0, 0.0, 1.0)
	if share <= 0.0:
		return 0
	var weight: float = 1.0
	for index: int in range(1, TRAVEL_WEIGHTS.size()):
		var below: Array = TRAVEL_WEIGHTS[index - 1]
		var above: Array = TRAVEL_WEIGHTS[index]
		if share <= float(above[0]):
			weight = remap(
				share, float(below[0]), float(above[0]), float(below[1]), float(above[1])
			)
			break
	return clampi(roundi(filler_speed(half_cycle_ms) * weight), SLOWEST_SPEED, 100)


# A rhythm of notes as speeds to set and when: [[at_ms, speed]] in order, from now. `times_ms` are the notes'
# times from now; each is aimed `lead_ms` early, the time a command takes to arrive. The device idles from the
# start, jumps to the beat speed on each note, and stops after the last.
static func note_pulses(times_ms: Array, lead_ms: int) -> Array:
	var pulses: Array = []
	if times_ms.is_empty():
		return pulses
	pulses.append([0, NOTE_IDLE_SPEED])
	for index: int in times_ms.size():
		var at_ms: int = maxi(0, int(times_ms[index]) - lead_ms)
		var is_last: bool = index + 1 >= times_ms.size()
		var lasts_ms: int = NOTE_BEAT_MS
		if not is_last:
			lasts_ms = mini(lasts_ms, (int(times_ms[index + 1]) - int(times_ms[index])) / 2)
		pulses.append([at_ms, NOTE_BEAT_SPEED])
		pulses.append([at_ms + lasts_ms, 0 if is_last else NOTE_IDLE_SPEED])
	return pulses


# The Ultra oscillator's low and high points for a filler stroke, kept the API's minimum distance apart.
static func oscillate_span(bottom: int, top: int) -> Vector2i:
	var low: int = clampi(mini(bottom, top), 0, 100)
	var high: int = clampi(maxi(bottom, top), 0, 100)
	if high - low < MIN_OSCILLATE_SPAN:
		high = mini(100, low + MIN_OSCILLATE_SPAN)
		low = high - MIN_OSCILLATE_SPAN
	return Vector2i(low, high)


# How long a 429 asks us to wait, from the response headers. x-ratelimit-reset may be seconds to wait or a Unix time
# in seconds (the docs don't say which); both are read, and anything unusable waits the fallback.
static func rate_limit_wait_ms(headers: PackedStringArray, now_unix_s: float) -> int:
	var reset: float = header_value(headers, "x-ratelimit-reset").to_float()
	if reset <= 0.0:
		return RATE_LIMIT_FALLBACK_WAIT_MS
	var wait_s: float = reset - now_unix_s if reset > 1000000000.0 else reset
	return clampi(roundi(wait_s * 1000.0), 0, RATE_LIMIT_LONGEST_WAIT_MS)


# One response header's value by name (case-insensitive), or "" when it's absent.
static func header_value(headers: PackedStringArray, name: String) -> String:
	for header: String in headers:
		var split: int = header.find(":")
		if split > 0 and header.substr(0, split).strip_edges().to_lower() == name.to_lower():
			return header.substr(split + 1).strip_edges()
	return ""
