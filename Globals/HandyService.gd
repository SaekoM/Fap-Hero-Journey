extends Node

# ---------------------------------------------------------------------------
# HandyService  (autoload)
#
# Direct WiFi support for The Handy via the official API **v3 / HSP** (Handy
# Streaming Protocol) — no Intiface required.
#
# Unlike the old v2 HSSP "upload the whole script to a public URL and play it",
# HSP STREAMS the script into a small rolling on-device buffer, ≤100 points per
# add. We are the producer: convert the round's funscript to points, feed them
# a few seconds ahead of the video clock, and top the buffer up as the device
# consumes it. `pause_on_starving` means a late refill just pauses the device
# instead of drifting. Native pause/resume/stop; drift handled by re-`play`
# on seek. No third-party file hosting — points transit Handy's relay per batch.
#
# CONSEQUENCES (disclosed in Options):
#   • Motion commands route through Handy's cloud (needs internet). No script
#     FILE is uploaded/hosted anymore — a softer story than v2.
#   • Stroke-modifying items / curses / boss modifiers DO reach the device: we
#     feed the TRANSFORMED script (set_effects bakes them in; a mid-round change
#     flush-refeeds via seek, landing a fraction of a second later).
#   • Stroke RANGE does apply — mapped to the device slider stroke zone.
#
# AUTH (v3, two credentials): the app's registered APPLICATION ID goes in
# X-Api-Key (verified: the ID authenticates device calls directly; the separate
# "application key" only mints bearer tokens via /auth/token/issue, which we
# don't use). Plus the user's CONNECTION key in X-Connection-Key. Both headers
# on every device call. Set the ID via [handy] app_id or DEFAULT_APP_ID.
# ---------------------------------------------------------------------------

signal connection_changed(connected: bool)
## The round's stream has taken nothing for DROP_AFTER_FAILING_MS: the Handy has dropped. `reason` is a
## DeviceHealth.REASON_*. Only a report: the stream goes on being fed and recovered exactly as before, and
## came_back follows when it takes points again. `needs_reseating`: it came back by taking a top-up, so
## what was sent while it took nothing is lost and it should be seated again where the video is (a
## stream that came back by being played afresh is already there).
signal dropped(reason: String)
signal came_back(needs_reseating: bool)

const API_V3: String = "https://www.handyfeeling.com/api/handy-rest/v3"
# The app's registered application ID (the X-Api-Key value). SAFE to ship in
# source — per Handy's docs the Application ID is the non-privileged credential
# meant to be embedded in client code (extractable, but grants only
# non-privileged endpoints and still needs a user's connection key to touch a
# device). The privileged application *key* is the one that must NEVER ship —
# it's server-side only and we don't use it. Override via [handy] app_id.
const DEFAULT_APP_ID: String = "YGD4P0FfNHPeqgAskoT-4aRfK~zdEWhm"

const LOOKAHEAD_MS: int = 8000  # keep the buffer filled this far ahead of the clock
const FEED_INTERVAL_MS: int = 1000  # min gap between refill calls (GameLoop drives feed)
const SERVERTIME_SAMPLES: int = 5  # /servertime probes for the client-clock estimate
const REQUEST_TIMEOUT_S: float = 10.0
# How long the round's stream may take nothing before the Handy is said to have dropped. Longer than a
# WiFi blip, which the stream rides out on what the device has buffered.
const DROP_AFTER_FAILING_MS: int = 5000
# The one question asked about a drop (is the device connected?) does not wait long for its answer.
const WHY_TIMEOUT_S: float = 4.0
# Re-run the (slow) clock sync only when the cached one is older than this. The clocks are
# session-stable, so ensure_ready() reuses the cache round-to-round — killing the per-round
# ~9-call handshake that delayed the device by several seconds at every round start.
const RESYNC_AFTER_MS: int = 600000  # 10 min
const RECOVER_AFTER_FAILURES: int = 2  # consecutive stream-call failures before a full re-establish
const OVERRIDE_BRIDGE_MS: int = 200  # ease-in window prepended to an override so it doesn't snap-jump

var _connected: bool = false
var _clock_offset_ms: int = 0  # device/server clock offset from /hstp/clocksync
# CLIENT→server clock offset (server_now ≈ local_ticks + this), from /servertime.
# Distinct from _clock_offset_ms (device↔server): this is OUR estimate of server
# time, sent as /hsp/play's server_time so the device can compensate transit lag.
var _server_offset_ms: int = 0
var _server_synced: bool = false
var _last_sync_ms: int = -100000000  # when the clock sync last succeeded (for ensure_ready's cache)
# Current round's RAW script as HSP points [{t:int ms, x:int 0-100}], time-sorted.
var _points: Array = []
# The script with active stroke effects (items / curses / boss) baked in — this
# is what actually streams. Equals _points when no stroke effects are active.
var _transformed: Array = []
var _effects: Array = []  # active stroke effects (InventoryService.GetActiveEffects shape)
var _hold_pos: int = 50  # device neutral, used as the flat line under a "block" effect
var _send_idx: int = 0  # index of the next point to stream (also the tail stream index)
var _playing: bool = false
var _last_feed_ms: int = -100000
var _last_video_ms: int = 0  # most recent video clock (for a delay-change resync)
var _feed_inflight: bool = false
# Deferred play: when a round opens with a long no-action intro, the first stroke can be beyond LOOKAHEAD,
# so the opening /hsp/play window is empty. Sending it anyway starves the device (pause_on_starving) and it
# recovers ~LOOKAHEAD behind. Instead we DEFER the play — feed() fires the anchored /hsp/play once the first
# stroke comes within reach. `_video_ms_source` is start()'s live position Callable, reused by that engage.
var _deferred_play: bool = false
var _video_ms_source: Callable = Callable()
# Prewarm: a fresh /hsp/setup done ahead of the round so start() only needs /hsp/play. `_session_ready`
# means one exists and hasn't been consumed yet; `_setup_inflight` means a prewarm's setup is in progress.
var _session_ready: bool = false
var _setup_inflight: bool = false
# Resilience: a run of failed stream calls triggers a full re-establish from the current position.
var _consecutive_failures: int = 0
var _recovering: bool = false
# When the round's stream began taking nothing (0 while it is taking points), and whether that has gone
# on long enough to be reported as a drop.
var _failing_since_ms: int = 0
# When the top-up now waiting for an answer was sent; 0 while none is. A Handy that has lost power is not
# refused: the servers hold the request until it times out (10 s), so one that has waited long is, for the
# report, a stream taking nothing. The request itself is left to finish, since a slow one may still land.
var _add_sent_at_ms: int = 0
# Counts the streams set up on the device by device_answers. A top-up sent before one is set up and answered
# after it is for a session that is gone: its answer is ignored.
var _stream_generation: int = 0
# Counts the times the stream took points, so that the report can tell whether it did while it was asking.
var _times_taken: int = 0
var _dropped: bool = false
var _reporting_a_drop: bool = false
# Counts the streams this service has played, so that an answer which arrives after its round has ended
# is not taken for the next round's.
var _stream_run: int = 0
# Whether the last request got no answer at all (no connection, a timeout), as against an answer that
# refused it, and the HTTP status of a refusal. What tells "FHJ can't reach the servers" from "the device
# isn't there".
var _last_request_got_no_answer: bool = false
var _last_refusal_status: int = 0
# How each endpoint was last answered ("ok", "no answer", "HTTP 400 …"). A line is printed whenever that
# changes, so the output shows what the servers say when a device drops, without a line per second.
var _last_outcome_of: Dictionary = {}


func is_connected_ok() -> bool:
	return _connected


func has_key() -> bool:
	return _connection_key() != "" and _app_id() != ""


func _connection_key() -> String:
	return SettingsService.get_handy_connection_key().strip_edges()


func _app_id() -> String:
	var s: String = SettingsService.get_handy_app_id().strip_edges()
	return s if s != "" else DEFAULT_APP_ID


# ── Connection ───────────────────────────────────────────────────────────────


# Verifies the device is reachable and syncs the server/device clock. Emits
# connection_changed on state flips. Returns false (with a distinct log) when
# the app key is missing — that's a build/config error, not a user one.
func connect_and_sync() -> bool:
	if _app_id() == "":
		printerr("HandyService: no application ID set (DEFAULT_APP_ID / [handy] app_id).")
		_set_connected(false)
		return false
	if _connection_key() == "":
		_set_connected(false)
		return false
	var res: Dictionary = await _api_get("/connected")
	var ok: bool = bool((res.get("result", res) as Dictionary).get("connected", false))
	if ok:
		await _clocksync()  # syncs the DEVICE clock to the server
		await _estimate_server_offset()  # syncs OUR clock to the server (for server_time)
		_last_sync_ms = Time.get_ticks_msec()
		# The device answered: a drop reported before this is over. If the stream still takes nothing,
		# that is found and reported anew.
		_dropped = false
		_failing_since_ms = 0
	_set_connected(ok)
	return ok


# The per-round entry point: reuse the cached session sync when it's fresh, so a round start costs only
# /hsp/setup + /hsp/play instead of re-running the whole ~9-call connect handshake (the several-second
# per-round startup lag). Falls back to a full connect_and_sync when never synced, stale (>RESYNC_AFTER_MS),
# or disconnected. A stale device that dropped since the last sync just fails at start() → deviceless, which
# is the same graceful path as before.
func ensure_ready() -> bool:
	if _app_id() == "" or _connection_key() == "":
		_set_connected(false)
		return false
	if _connected and _server_synced and Time.get_ticks_msec() - _last_sync_ms < RESYNC_AFTER_MS:
		return true
	return await connect_and_sync()


func _set_connected(ok: bool) -> void:
	if ok == _connected:
		return
	_connected = ok
	connection_changed.emit(ok)


# /hstp/clocksync (GET) returns the device/server clock offset directly (v3
# replaces the manual /servertime sampling the v2 client did). s=true makes the
# sync synchronous so the result comes back in this response.
func _clocksync() -> void:
	var res: Dictionary = await _api_get("/hstp/clocksync?s=true")
	var r: Dictionary = res.get("result", res)
	if r.has("clock_offset"):
		_clock_offset_ms = int(r["clock_offset"])


# Samples /servertime a few times to estimate the CLIENT→server clock offset
# (lowest-RTT sample wins; pure math in HandyPoints.best_offset_from_samples).
# Feeds _server_now(), which fills /hsp/play's server_time so the device can
# compensate transit latency instead of treating "command received" as t=now
# (the cause of a consistent ~0.5–1s lag when server_time is omitted).
func _estimate_server_offset() -> void:
	var samples: Array = []
	for _i: int in SERVERTIME_SAMPLES:
		var sent: int = Time.get_ticks_msec()
		var res: Dictionary = await _api_get("/servertime")
		var recv: int = Time.get_ticks_msec()
		var r: Dictionary = res.get("result", res)
		if r.has("server_time"):
			samples.append({"sent": sent, "recv": recv, "server_time": int(r["server_time"])})
	if not samples.is_empty():
		_server_offset_ms = HandyPoints.best_offset_from_samples(samples)
		_server_synced = true


# Our current estimate of the server clock (ms), for /hsp/play's server_time.
func _server_now() -> int:
	return Time.get_ticks_msec() + _server_offset_ms


# ── Script → HSP points ──────────────────────────────────────────────────────


# Loads the round's funscript actions (Vector2(at_ms, pos), time-sorted — what
# JourneyData.read_funscript_actions returns) as the point stream for the next
# HSP session. Resets the feed cursor + effects. Pure conversion in HandyPoints.
func load_actions(actions: Array) -> void:
	_points = HandyPoints.actions_to_points(actions)
	_effects = []
	_rebuild_transformed()
	_send_idx = 0


# Sets the active stroke effects and rebuilds the streamed (transformed) script
# so items / curses / boss modifiers reach the device. `hold_pos` is the device
# neutral used as the flat line under a "block" effect. Does NOT touch the
# device — the caller flush-refeeds (seek) so the change lands from the current
# position. Non-stroke kinds are ignored by the transform.
func set_effects(effects: Array, hold_pos: int = 50) -> void:
	if _override_active:
		# An effect changed while an override owns the device — stash it for the round so it lands on
		# restore; the live override buffer is left as-is (immune plays raw; non-immune keeps its snapshot).
		_saved_effects = effects
		_saved_hold_pos = hold_pos
		return
	_effects = effects
	_hold_pos = hold_pos
	_rebuild_transformed()


# Rebuilds the streamed script: stroke effects baked in, then the Handy delay as a timestamp
# shift. Either input can change mid-round (an item fires; the delay slider moves); the caller
# flush-refeeds via seek() so the device picks it up from the current position.
func _rebuild_transformed() -> void:
	_transformed = HandyPoints.offset_points(
		HandyPoints.apply_effects(_points, _effects, _hold_pos),
		SettingsService.get_handy_delay_ms()
	)


# ── HSP playback ─────────────────────────────────────────────────────────────


# Opens the HSP session AHEAD of the round (fire-and-forget from GameLoop when a round loads) so start()
# only has to fire the anchored /hsp/play — the setup round-trip overlaps the intro card / video load
# instead of adding to the round-start delay. /hsp/setup takes no script, so it's safe this early. No-op when
# a session is already ready or a prewarm is inflight; silently does nothing if the device isn't reachable.
func prewarm() -> void:
	if _session_ready or _setup_inflight:
		return
	if not await ensure_ready():
		return
	if _session_ready or _setup_inflight:  # state may have changed across the await
		return
	_setup_inflight = true
	_filler_session_open = false
	var setup: Dictionary = await _api_put("/hsp/setup", {})
	_setup_inflight = false
	_session_ready = not setup.is_empty()


# Opens a fresh HSP session and starts playback at the CURRENT video position, seeding the buffer with the
# first batch (embedded in /hsp/play). Returns false on setup failure; the caller drops to a toast and plays
# without the device.
#
# `video_ms_source` is a Callable returning the live video position (ms). It's read AFTER /hsp/setup so the
# anchor (start_time) and server_time are captured in the SAME instant — otherwise the ~1 setup-RTT between
# them leaves the device anchored that far behind the video for the whole round (the "plays ~1s late" lag).
func start(video_ms_source: Callable) -> bool:
	if _points.is_empty():
		return false
	# Reuse a prewarmed session when one's ready; wait out an inflight prewarm; otherwise set up now. Either
	# way the session is consumed here (the next round prewarms a fresh one).
	if not _session_ready:
		var guard: int = 0
		while _setup_inflight and not _session_ready and guard < 600:
			await get_tree().process_frame
			guard += 1
	if _session_ready:
		_session_ready = false
	else:
		var setup: Dictionary = await _api_put("/hsp/setup", {})
		if setup.is_empty():
			return false
	_playing = true
	_filler_session_open = false
	_last_feed_ms = -100000
	_video_ms_source = video_ms_source  # kept for the deferred engage in feed()
	var video_ms: int = int(video_ms_source.call())  # live, paired with _server_now() in _send_play
	_last_video_ms = video_ms
	# If the first stroke is beyond the lookahead (a long no-action intro), DON'T play into an empty window —
	# that starves the device. Defer; feed() fires the anchored play once a stroke comes into reach.
	if (
		HandyPoints
		. points_in_window(
			_transformed,
			HandyPoints.index_at_or_after(_transformed, video_ms),
			video_ms + LOOKAHEAD_MS
		)["batch"]
		. is_empty()
	):
		_deferred_play = true
		return true  # session is set up; the real /hsp/play waits for strokes
	_deferred_play = false
	var played: Dictionary = await _send_play(video_ms)
	if played.is_empty():
		return false
	_note_stream_ok()  # clear the failure counter on a clean (re)start
	_stream_took(not played.has("error"), true)
	return true


# Builds the point window from `video_ms` and sends one anchored /hsp/play (flush + server_time). Assumes an
# HSP session already exists (setup done). Shared by start(), seek(), and the deferred engage. Window starts
# at the CURRENT position (not index 0) so the device isn't handed the opening seconds while it plays here.
func _send_play(video_ms: int) -> Dictionary:
	_last_video_ms = video_ms
	_last_feed_ms = Time.get_ticks_msec()
	var from_idx: int = HandyPoints.index_at_or_after(_transformed, video_ms)
	var win: Dictionary = HandyPoints.points_in_window(
		_transformed, from_idx, video_ms + LOOKAHEAD_MS
	)
	_send_idx = int(win["next_idx"])
	var play: Dictionary = {
		"start_time": _anchor(video_ms),
		"playback_rate": 1.0,
		"pause_on_starving": true,
		"loop": false,
		"add":
		{"points": win["batch"], "flush": true, "tail_point_stream_index": maxi(1, _send_idx)},
	}
	# Anchor to the server clock so the device compensates transit lag (only when synced — a bad estimate
	# would desync worse than omitting it).
	if _server_synced:
		play["server_time"] = _server_now()
	return await _api_put("/hsp/play", play)


# Tops the buffer up to LOOKAHEAD_MS ahead of `video_ms`. Called every frame by
# GameLoop; self-throttles to FEED_INTERVAL_MS and never overlaps a request.
# Fire-and-forget (no await at the call site).
func feed(video_ms: int) -> void:
	_last_video_ms = video_ms  # kept fresh even when we don't send, so recovery anchors to the live clock
	_report_a_drop_when_due()
	# Deferred engage: no stroke is within lookahead yet — either a long no-action INTRO (round start) or a
	# long no-action GAP mid-round (the empty-window arm below sets the flag). Once the next unsent stroke
	# (`_send_idx`) comes within reach, fire the real anchored play now — a FRESH /hsp/setup (the prior one
	# may have gone stale idling through the gap) + the anchored play at the live position. The automatic
	# version of the user's "pause when the strokes start → it syncs".
	if _deferred_play:
		if not _playing or _recovering or _feed_inflight:
			return
		if (
			HandyPoints
			. points_in_window(_transformed, _send_idx, video_ms + LOOKAHEAD_MS)["batch"]
			. is_empty()
		):
			return  # still nothing to stroke within reach
		_deferred_play = false
		_feed_inflight = true
		var setup: Dictionary = await _api_put("/hsp/setup", {})
		if not setup.is_empty():
			var eng_ms: int = (
				int(_video_ms_source.call()) if _video_ms_source.is_valid() else video_ms
			)
			if not (await _send_play(eng_ms)).is_empty():
				_note_stream_ok()
				_stream_took(true, true)
		_feed_inflight = false
		return
	if not _playing or _recovering or _feed_inflight or _send_idx >= _transformed.size():
		return
	var now: int = Time.get_ticks_msec()
	if now - _last_feed_ms < FEED_INTERVAL_MS:
		return
	var win: Dictionary = HandyPoints.points_in_window(
		_transformed, _send_idx, video_ms + LOOKAHEAD_MS
	)
	if (win["batch"] as Array).is_empty():
		# Entering a long no-action GAP: the next unsent stroke is beyond lookahead, so the device plays out
		# its buffer and starves. Defer — the branch above re-engages with a fresh anchored play when that
		# stroke comes back into reach, instead of a bare /hsp/add that can't lift the device cleanly out of
		# the starving-pause (leaving it ~LOOKAHEAD behind — the mid-round desync).
		_deferred_play = true
		return
	_last_feed_ms = now
	var next_idx: int = int(win["next_idx"])  # NOT committed until the add succeeds — a dropped packet
	_feed_inflight = true  # would otherwise skip these points forever, starving the device
	_add_sent_at_ms = Time.get_ticks_msec()
	var generation: int = _stream_generation
	var res: Dictionary = await _api_put(
		"/hsp/add", {"points": win["batch"], "flush": false, "tail_point_stream_index": next_idx}
	)
	if generation != _stream_generation:
		return  # sent before the device dropped and came back: device_answers has moved on from it
	_add_sent_at_ms = 0
	_feed_inflight = false
	if res.is_empty():
		_stream_took(false)
		_note_stream_failure()  # keep _send_idx; the same batch retries next feed
	else:
		_send_idx = next_idx
		_note_stream_ok()
		# An answer that carries an error took no points: the servers are there and the device is not.
		# Noted for the report only; the stream itself is fed as it always was.
		_stream_took(not res.has("error"))


# ── Reporting a drop ─────────────────────────────────────────────────────────
# Nothing here changes what is sent. The stream is fed, and re-established when it fails, exactly as
# below; this only watches whether it is taking points, and says so when it has not for a while.


# The stream took points (`took`), or was refused or got no answer. `by_a_fresh_play`: what it took was a
# whole new play at the video's position, not a top-up.
func _stream_took(took: bool, by_a_fresh_play: bool = false) -> void:
	if not took:
		if _failing_since_ms == 0:
			_failing_since_ms = Time.get_ticks_msec()
			print(
				(
					"HandyService: the stream is taking nothing; a drop is reported after %d s of this"
					% (DROP_AFTER_FAILING_MS / 1000)
				)
			)
		return
	_failing_since_ms = 0
	_times_taken += 1
	if _dropped:
		_dropped = false
		print("HandyService: the stream is taking points again")
		came_back.emit(not by_a_fresh_play)


# Called every frame a round plays: once the stream has taken nothing for long enough, asks why and says
# the Handy has dropped.
func _report_a_drop_when_due() -> void:
	if _dropped or _reporting_a_drop or not _playing:
		return
	var taking_nothing_since: int = _taking_nothing_since_ms()
	if taking_nothing_since == 0:
		return
	if Time.get_ticks_msec() - taking_nothing_since < DROP_AFTER_FAILING_MS:
		return
	_reporting_a_drop = true
	print("HandyService: still taking nothing; asking the servers whether the device is connected")
	var run: int = _stream_run
	var times_taken: int = _times_taken
	var reason: String = await _why_it_dropped()
	_reporting_a_drop = false
	# The round ended, or the stream took points again, while the servers were being asked.
	if run != _stream_run or times_taken != _times_taken:
		return
	_dropped = true
	print("HandyService: dropped mid-round (%s)" % reason)
	dropped.emit(reason)


# Whether the Handy itself answers now, asked without moving it: an HSP session is set up on it, which only
# the device can answer, since the servers go on listing a Handy that has lost power. On an answer the clocks
# are synced again (a Handy that was switched off has a new clock), and the session is kept for the round's
# start to use, as prewarm keeps one. One call while the device stays gone, so it can be asked every few
# seconds.
func device_answers() -> bool:
	if _app_id() == "" or _connection_key() == "":
		return false
	_filler_session_open = false
	var setup: Dictionary = await _request(
		"/hsp/setup", HTTPClient.METHOD_PUT, JSON.stringify({}).to_utf8_buffer(), WHY_TIMEOUT_S
	)
	if setup.is_empty() or setup.has("error"):
		return false
	if not await connect_and_sync():
		return false
	_session_ready = true
	# A top-up still waiting from before the drop belongs to the old session: it is let go.
	_stream_generation += 1
	_add_sent_at_ms = 0
	_feed_inflight = false
	return true


# Since when the stream has taken nothing, as far as can be told now: the first of its failures, or the
# top-up that has waited longest for an answer. 0 while it is taking points.
func _taking_nothing_since_ms() -> int:
	if _add_sent_at_ms == 0:
		return _failing_since_ms
	if _failing_since_ms == 0:
		return _add_sent_at_ms
	return mini(_failing_since_ms, _add_sent_at_ms)


# Asks the servers once whether the device is connected. The one call made about a drop, and only after
# the stream has already been failing for seconds, so it is not a heartbeat.
func _why_it_dropped() -> String:
	var res: Dictionary = await _request(
		"/connected", HTTPClient.METHOD_GET, PackedByteArray(), WHY_TIMEOUT_S
	)
	if _last_request_got_no_answer:
		return DeviceHealth.REASON_NETWORK
	if res.is_empty():
		# The servers answered and refused: their fault (5xx) says nothing of the device.
		return (
			DeviceHealth.REASON_UNKNOWN
			if _last_refusal_status >= 500
			else DeviceHealth.REASON_DEVICE
		)
	# Answered either way, so FHJ reaches the servers: it is the device that does not answer them. They go on
	# listing a Handy that has lost power for a while (seen 2026-12-03), so "connected" is no sign it is there.
	return DeviceHealth.REASON_DEVICE


# Why the last attempt to reach the Handy failed, for a round that could not start on it.
func why_unreachable() -> String:
	return (
		DeviceHealth.REASON_NETWORK if _last_request_got_no_answer else DeviceHealth.REASON_DEVICE
	)


func has_dropped() -> bool:
	return _dropped


# ── Resilience / recovery ─────────────────────────────────────────────────────


func _note_stream_ok() -> void:
	_consecutive_failures = 0


func _note_stream_failure() -> void:
	_consecutive_failures += 1
	if _consecutive_failures >= RECOVER_AFTER_FAILURES:
		_recover()  # fire-and-forget


# A run of stream failures escalated (WiFi blip / device sleep): re-establish the session and re-seat
# playback at the CURRENT video position, so it self-heals in ~a second instead of going silent until the
# next seek. feed() no-ops while this runs (the _recovering guard) so it can't fight the re-establish.
func _recover() -> void:
	if _recovering or not _playing:
		return
	_recovering = true
	if await ensure_ready():
		_session_ready = false  # force a fresh /hsp/setup inside start()
		await start(func() -> int: return _last_video_ms)  # reads the live clock after setup
	_consecutive_failures = 0
	_recovering = false


func pause() -> void:
	if _playing:
		await _api_put("/hsp/pause", {})


# (No resume() — GameLoop resumes by seek()ing to the video position, which re-anchors the device
# to the clock instead of continuing from where the bare /hsp/resume left it drifted.)


func stop() -> void:
	_session_ready = false  # the session is gone — the next round prewarms a fresh one
	_deferred_play = false  # drop any pending deferred engage
	_filler_session_open = false
	_override_active = false  # a stop cancels any active override
	_saved_points = []
	_saved_effects = []
	_consecutive_failures = 0
	_recovering = false
	# A drop belongs to the round it happened in: the next round finds out afresh.
	_stream_run += 1
	_failing_since_ms = 0
	_add_sent_at_ms = 0
	_dropped = false
	if _playing:
		_playing = false
		await _api_put("/hsp/stop", {})


# ── Storyboard filler ─────────────────────────────────────────────────────────
# The plain up/down stroke that keeps a device alive through a storyboard. FunscriptPlayer drives
# serial and Buttplug devices for this by sending one "go to X over N ms" command per half-stroke,
# and a Handy on direct WiFi has no such path — it takes a streamed POINT SCRIPT — so the filler
# never reached one at all, in a storyboard or in the builder's test. The same stroke is expressed
# here as the smallest script that can say it: two points, played on loop by the device itself. No
# feeding, so nothing has to keep ticking it, and it survives the app being busy.
#
# A change reaches the device one round trip after it is asked for, so each is kept to a single request. The
# session is set up once and then reused: a new script goes in one /hsp/play that flushes the old one (as a
# round's seek does). A loop that only changes pace takes no script at all, just /hsp/playbackrate, so the stroke
# carries on from where it is without a restart. What a game knows ahead it sends ahead (start_filler_timed,
# start_filler_notes), and then nothing trails.
#
# A caller can ask for changes far faster than a round trip, so requests run one at a time, no closer than
# FILLER_MIN_UPLOAD_GAP_MS, and only the newest is sent.

const FILLER_MIN_UPLOAD_GAP_MS: int = 100
# A loop's pace is changed in place only within these rates of the script the device holds; beyond them the
# stroke is sent again as a script.
const FILLER_SLOWEST_RATE: float = 0.25
const FILLER_QUICKEST_RATE: float = 4.0
const FILLER_EASE_HOME_MS: int = 700
const FILLER_HOME_POSITION: int = 50

# A stroke is wanted. Stays true through a failed upload, so the next change still gets sent.
var _filler_active: bool = false
# Bumped only by a stop. A stop can land while an upload is in flight, and the upload then has to stop the
# device again. A newer stroke must never do this: that stop could land after the newer script.
var _filler_gen: int = 0
# Builds the script to send next, read at the moment of sending so it reflects where the device is by then.
var _filler_next_script: Callable = Callable()
var _filler_uploading: bool = false
var _filler_last_upload_ms: int = -FILLER_MIN_UPLOAD_GAP_MS
# The script the device is playing, as {points, loop, start_time}; a looping stroke also has {bottom, top, half}.
var _filler_live: Dictionary = {}
# The rate it is playing at, and what its clock read at a moment we know (`..._at_ms`, in ticks): its clock runs on
# from there at that rate.
var _filler_live_rate: float = 1.0
var _filler_clock_base_ms: int = 0
var _filler_clock_base_at_ms: int = 0
# The filler has set up a session on the device that is still its own, so a new script needs no set-up first.
# Anything else that uses the device (a round, the test stroke, a stop) ends it.
var _filler_session_open: bool = false


func is_filler_active() -> bool:
	return _filler_active


## Starts (or re-aims) the looping filler stroke. `lo`/`hi` are 0-100 positions, `half_cycle_ms` one
## stroke in one direction. Does nothing when there's no Handy to drive, or a round owns it.
func start_filler(lo: int, hi: int, half_cycle_ms: int) -> void:
	if not _can_fill():
		return
	var half: int = maxi(50, half_cycle_ms)
	var bottom: int = clampi(mini(lo, hi), 0, 100)
	var top: int = clampi(maxi(lo, hi), 0, 100)
	_filler_active = true
	_queue_filler_script(_looping_script.bind(bottom, top, half))


## Small strokes walking up and down the range, slowing from `fastest_ms` to `slowest_ms` across `slowdown_ms`.
func start_filler_walk(fastest_ms: int, slowest_ms: int, slowdown_ms: int) -> void:
	if not _can_fill():
		return
	_filler_active = true
	_queue_filler_script(_walk_script.bind(fastest_ms, slowest_ms, slowdown_ms))


## A rhythm of notes as one script: `points` as HandyPoints.notes builds them.
func start_filler_notes(points: Array) -> void:
	if not _can_fill():
		return
	_filler_active = true
	_queue_filler_script(_notes_script.bind(points, Time.get_ticks_msec()))


## A stroke whose changes are known ahead, as one script. `strokes` are [half_cycle_ms, lasts_ms] in order: full
## strokes at that pace for that long, and after the last of them the device is still. It starts from wherever the
## stroke is, and joins as far in as it was sent late, as a rhythm of notes does.
func start_filler_timed(strokes: Array) -> void:
	if not _can_fill():
		return
	_filler_active = true
	_queue_filler_script(_timed_script.bind(strokes, Time.get_ticks_msec()))


## Ends the stroke by gliding from wherever it is to the middle. With no stroke playing yet there's nothing to
## glide from, so it stops instead.
func ease_filler_home() -> void:
	if not _filler_active:
		return
	if _filler_live.is_empty():
		stop_filler()
		return
	_filler_active = false
	_session_ready = false  # that session is spent; the next round prewarms a fresh one
	_queue_filler_script(_ease_home_script)


## Stops the filler loop. Sends the stop UNCONDITIONALLY — it is one cheap idempotent call, and the
## cost of skipping one that was actually needed (a device left stroking after the app moved on) is far
## worse than the cost of one too many. A round's own playback is never at risk: start_filler refuses
## while one owns the device, so there is never a round to interrupt when this runs.
func stop_filler() -> void:
	_filler_gen += 1  # any upload in flight sends a stop of its own when it lands
	_filler_active = false
	_filler_next_script = Callable()
	_filler_live = {}
	_filler_session_open = false
	_session_ready = false  # that session is spent; the next round prewarms a fresh one
	await _api_put("/hsp/stop", {})


func _can_fill() -> bool:
	return _connected and not _playing and not _override_active


func _queue_filler_script(build_script: Callable) -> void:
	_filler_next_script = build_script
	_upload_filler_scripts()


# Sends queued scripts until none are left. Only one of these runs at a time; requests arriving meanwhile
# replace the queued one, so the loop always moves on to the newest.
func _upload_filler_scripts() -> void:
	if _filler_uploading:
		return
	_filler_uploading = true
	while _filler_next_script.is_valid():
		var wait_ms: int = _filler_last_upload_ms + FILLER_MIN_UPLOAD_GAP_MS - Time.get_ticks_msec()
		if wait_ms > 0:
			await get_tree().create_timer(wait_ms / 1000.0).timeout
			continue
		_filler_last_upload_ms = Time.get_ticks_msec()
		await _upload_next_filler_script()
	_filler_uploading = false


func _upload_next_filler_script() -> void:
	var gen: int = _filler_gen
	if not _filler_session_open:
		var setup: Dictionary = await _api_put("/hsp/setup", {})
		if gen != _filler_gen:
			return  # stopped on the way; anything queued since is newer than that stop
		if setup.is_empty():
			_filler_next_script = Callable()  # dropped, not retried: the next change tries again
			return
		_filler_session_open = true
	var script: Dictionary = _filler_next_script.call()
	_filler_next_script = Callable()
	if script.has("playback_rate"):
		await _change_filler_pace(script, gen)
		return
	var sent_ms: int = Time.get_ticks_msec()
	var res: Dictionary = await _send_filler_play(script)
	if gen != _filler_gen:
		# The stop went out before this play, so the device would be left looping.
		await _api_put("/hsp/stop", {})
		return
	if res.is_empty():
		_filler_session_open = false  # the next change sets a session up afresh
		return
	_filler_live = script
	_filler_live_rate = 1.0
	_filler_clock_base_ms = int(script["start_time"])
	_filler_clock_base_at_ms = sent_ms
	if not _filler_active:
		_filler_session_open = false  # that was the glide home, the session's last script


# Changes the pace of the loop the device is playing with one small request and no new script, so the stroke
# carries on from where it is. `change` is what _looping_script gave for it. If the device won't take it, the
# stroke is sent as a whole script instead.
func _change_filler_pace(change: Dictionary, gen: int) -> void:
	var rate: float = float(change["playback_rate"])
	var clock_ms: int = _filler_clock_ms()
	var sent_ms: int = Time.get_ticks_msec()
	var res: Dictionary = await _api_put("/hsp/playbackrate", {"playback_rate": rate})
	if gen != _filler_gen:
		return  # stopped on the way, and a change of pace starts nothing again
	if not res.is_empty():
		_filler_live_rate = rate
		_filler_clock_base_ms = clock_ms
		_filler_clock_base_at_ms = sent_ms
		return
	_filler_session_open = false
	if _filler_active and not _filler_next_script.is_valid():
		var send_whole: bool = true
		_filler_next_script = _looping_script.bind(
			int(change["bottom"]), int(change["top"]), int(change["half"]), send_whole
		)


func _send_filler_play(script: Dictionary) -> Dictionary:
	var points: Array = script["points"]
	var play: Dictionary = {
		"start_time": script["start_time"],
		"playback_rate": 1.0,
		"pause_on_starving": true,
		"loop": script["loop"],
		"add": {"points": points, "flush": true, "tail_point_stream_index": points.size()},
	}
	if _server_synced:
		play["server_time"] = _server_now()
	return await _api_put("/hsp/play", play)


# The next looping stroke. Where the device already loops the same stroke at another pace, this is only a change of
# rate, {playback_rate, bottom, top, half}; otherwise, or with `as_a_whole_script`, it is a script.
func _looping_script(
	bottom: int, top: int, half: int, as_a_whole_script: bool = false
) -> Dictionary:
	if not as_a_whole_script and _live_loop_differs_only_in_pace(bottom, top, half):
		return {
			"playback_rate": float(_filler_live["half"]) / half,
			"bottom": bottom,
			"top": top,
			"half": half,
		}
	var start_time: int = 0
	if not _filler_live.is_empty():
		var points: Array = _filler_live["points"]
		var clock_ms: int = _filler_clock_ms()
		start_time = HandyPoints.cycle_time_at(
			HandyPoints.sample_pos(points, clock_ms),
			HandyPoints.is_rising_at(points, clock_ms),
			bottom,
			top,
			half
		)
	return {
		"points": HandyPoints.stroke_cycle(bottom, top, half),
		"loop": true,
		"start_time": start_time,
		"bottom": bottom,
		"top": top,
		"half": half,
	}


# Whether the device is looping a stroke between `bottom` and `top` already, at a pace near enough to `half` for a
# change of rate to reach it.
func _live_loop_differs_only_in_pace(bottom: int, top: int, half: int) -> bool:
	if top <= bottom or not _filler_live.has("half"):
		return false
	if int(_filler_live["bottom"]) != bottom or int(_filler_live["top"]) != top:
		return false
	var rate: float = float(_filler_live["half"]) / half
	return rate >= FILLER_SLOWEST_RATE and rate <= FILLER_QUICKEST_RATE


func _walk_script(fastest_ms: int, slowest_ms: int, slowdown_ms: int) -> Dictionary:
	var from_position: int = 0
	if not _filler_live.is_empty():
		from_position = HandyPoints.sample_pos(_filler_live["points"], _filler_clock_ms())
	return {
		"points": HandyPoints.walking_strokes(from_position, fastest_ms, slowest_ms, slowdown_ms),
		"loop": false,
		"start_time": 0,
	}


# A rhythm asked for at `asked_ms`. It is built at the moment it is sent, which is later by the device's set-up
# round trip, so it starts that far in: the device joins the rhythm where the screen has got to, rather than
# playing the whole of it late.
func _notes_script(points: Array, asked_ms: int) -> Dictionary:
	return {
		"points": points,
		"loop": false,
		"start_time": HandyPoints.catch_up_ms(points, Time.get_ticks_msec() - asked_ms),
	}


# A stroke told ahead at `asked_ms` (start_filler_timed), from wherever the device is. Like a rhythm, it is built
# as it is sent and starts as far in as that is late.
func _timed_script(strokes: Array, asked_ms: int) -> Dictionary:
	var from_position: int = 0
	if not _filler_live.is_empty():
		from_position = HandyPoints.sample_pos(_filler_live["points"], _filler_clock_ms())
	var points: Array = HandyPoints.timed_strokes(from_position, strokes)
	return {
		"points": points,
		"loop": false,
		"start_time": HandyPoints.catch_up_ms(points, Time.get_ticks_msec() - asked_ms),
	}


func _ease_home_script() -> Dictionary:
	var from_position: int = FILLER_HOME_POSITION
	if not _filler_live.is_empty():
		from_position = HandyPoints.sample_pos(_filler_live["points"], _filler_clock_ms())
	return {
		"points":
		[{"t": 0, "x": from_position}, {"t": FILLER_EASE_HOME_MS, "x": FILLER_HOME_POSITION}],
		"loop": false,
		"start_time": 0,
	}


# Where the live script's clock should be by now. An estimate: the device has no way to report it.
func _filler_clock_ms() -> int:
	var since_base_ms: int = Time.get_ticks_msec() - _filler_clock_base_at_ms
	return HandyPoints.script_time(
		_filler_live["points"],
		_filler_clock_base_ms + roundi(since_base_ms * _filler_live_rate),
		bool(_filler_live["loop"])
	)


# ── Override takeover ──────────────────────────────────────────────────────────
# The Handy half of the source-agnostic override (see OVERRIDE_ITEMS_DESIGN.md). Handy is stroke-only, so
# only the override's MAIN points stream (axes/vibes are ignored here). The override runs on its OWN clock
# (override_ms_source) from t=0; on stop we re-anchor to the live video position. While active, GameLoop
# feeds the override clock and the round's own re-anchors are suppressed (seek() no-ops on _override_active).

var _override_active: bool = false
var _saved_points: Array = []
var _saved_effects: Array = []
var _saved_hold_pos: int = 50
var _saved_video_ms_source: Callable = Callable()


func is_override_active() -> bool:
	return _override_active


# Begins — or, while already active, REPLACES — an override. On the FIRST takeover it stashes the round's
# script + video clock (a replace keeps that stash). It then installs the override's MAIN points (raw when
# `immune`, else with the round's active effects baked in) and re-anchors playback to the override's own
# clock at t=0 via a fresh session. `override_ms_source` returns override-elapsed ms; false on setup fail.
func start_override(main_points: Array, immune: bool, override_ms_source: Callable) -> bool:
	if not _playing:
		return false
	# Where the device is RIGHT NOW (end of the outgoing round / override) — read from the current stream
	# before we swap it, so the new override eases in from there instead of the device snapping to the new
	# script's first point (the jerk when one override flush-replaces another).
	var from_pos: int = (
		HandyPoints.sample_pos(_transformed, _last_video_ms) if not _transformed.is_empty() else -1
	)
	if not _override_active:  # first takeover — a REPLACE keeps the existing round stash
		_saved_points = _points
		_saved_effects = _effects
		_saved_hold_pos = _hold_pos
		_saved_video_ms_source = _video_ms_source

	_points = HandyPoints.actions_to_points(main_points)
	_effects = [] if immune else _saved_effects.duplicate()
	_rebuild_transformed()
	_transformed = HandyPoints.bridge_from(_transformed, from_pos, OVERRIDE_BRIDGE_MS)
	_send_idx = 0
	_video_ms_source = override_ms_source
	_deferred_play = false
	_override_active = true

	# Fresh session + anchored play from the override's t=0 (the round's session was mid-stream). A short,
	# dense override normally strokes immediately; if it opens quiet, defer like start() rather than starve.
	# _feed_inflight blocks a concurrent feed() from firing an /hsp/add before this play lands.
	_feed_inflight = true
	var setup: Dictionary = await _api_put("/hsp/setup", {})
	if setup.is_empty():
		_feed_inflight = false
		return false
	var ov_ms: int = int(override_ms_source.call())
	if (
		HandyPoints
		. points_in_window(
			_transformed, HandyPoints.index_at_or_after(_transformed, ov_ms), ov_ms + LOOKAHEAD_MS
		)["batch"]
		. is_empty()
	):
		_deferred_play = true
		_feed_inflight = false
		return true
	var res: Dictionary = await _send_play(ov_ms)
	_feed_inflight = false
	if res.is_empty():
		return false
	_note_stream_ok()
	return true


# Ends the override, restores the round's streamed script (rebuilt so an effect that changed mid-override
# lands), and re-anchors playback to where the video is NOW (`resume_video_ms`) — it kept playing under the
# override — via seek(). The cursor is pointed at the live position first so a deferred re-engage streams
# from HERE, not the stale pre-override index.
func stop_override(resume_video_ms: int) -> void:
	if not _override_active:
		return
	_points = _saved_points
	_effects = _saved_effects
	_hold_pos = _saved_hold_pos
	_video_ms_source = _saved_video_ms_source
	_saved_points = []
	_saved_effects = []
	_override_active = false
	_deferred_play = false
	_rebuild_transformed()
	_send_idx = HandyPoints.index_at_or_after(_transformed, resume_video_ms)
	await seek(resume_video_ms)


# Play/seek anchor: the device's script clock sits level with the video clock. The Handy delay
# is NOT applied here — it lives in the streamed timestamps (HandyPoints.offset_points).
#
# 0.6.0 applied it here as `maxi(0, video_ms - delay)`. start_time can't go negative, so at a
# round start (video_ms only as large as the connect handshake took) the clamp ate the delay —
# by an amount that varied with network latency, which is why it worked for some users only.
func _anchor(video_ms: int) -> int:
	return maxi(0, video_ms)


# Re-seats playback at a new position: flush the buffer and replay from `video_ms` (used on unpause/seek so
# the device lands where the video is). If there's no stroke within reach (still a no-action stretch), it
# defers like start() instead of sending an empty window that would starve the device.
func seek(video_ms: int) -> void:
	if not _playing or _override_active:
		return  # the override owns the device on its own clock — suppress round re-anchors until it ends
	if (
		HandyPoints
		. points_in_window(
			_transformed,
			HandyPoints.index_at_or_after(_transformed, video_ms),
			video_ms + LOOKAHEAD_MS
		)["batch"]
		. is_empty()
	):
		_deferred_play = true
		_last_video_ms = video_ms
		return
	_deferred_play = false
	await _send_play(video_ms)


# Re-times the stream for a live delay change (Quick Settings) and re-seats
# playback at the current video position so it takes effect immediately. The
# rebuild is what actually moves the points; the seek flushes the device's buffer
# of the old timings. No-op unless a session is live.
func resync_timing() -> void:
	if _playing:
		_rebuild_transformed()
		await seek(_last_video_ms)


# Fires a short, self-contained stroke so the user can physically confirm the WiFi connection is live
# (there's no other feedback that a cloud "connected" actually reaches the device). Two full strokes over
# ~1.6s via the proven /hsp/setup + /hsp/play path — no clock sync needed (immediate, start_time 0). Skipped
# mid-round so it can't disrupt a live session. Returns false if not connected or setup fails.
func test_stroke() -> bool:
	if not _connected or _playing:
		return false
	_filler_session_open = false
	var setup: Dictionary = await _api_put("/hsp/setup", {})
	if setup.is_empty():
		return false
	var pts: Array = [
		{"t": 0, "x": 50},
		{"t": 350, "x": 5},
		{"t": 700, "x": 95},
		{"t": 1050, "x": 5},
		{"t": 1400, "x": 95},
		{"t": 1600, "x": 50},
	]
	var res: Dictionary = await _api_put(
		"/hsp/play",
		{
			"start_time": 0,
			"playback_rate": 1.0,
			"pause_on_starving": true,
			"loop": false,
			"add": {"points": pts, "flush": true, "tail_point_stream_index": pts.size()},
		}
	)
	return not res.is_empty()


# Maps the stroke range (0–100) onto the device slider stroke zone (v3 uses
# relative [0,1] floats).
func set_slider(range_min: int, range_max: int) -> void:
	await _api_put(
		"/slider/stroke",
		{
			"min": clampf(range_min / 100.0, 0.0, 1.0),
			"max": clampf(range_max / 100.0, 0.0, 1.0),
		}
	)


# Debounced slider for live drags — one call per ~300ms, latest value wins.
var _slider_pending: Vector2i = Vector2i(-1, -1)
var _slider_inflight: bool = false


func set_slider_debounced(range_min: int, range_max: int) -> void:
	_slider_pending = Vector2i(range_min, range_max)
	if _slider_inflight:
		return
	_slider_inflight = true
	await get_tree().create_timer(0.3).timeout
	_slider_inflight = false
	await set_slider(_slider_pending.x, _slider_pending.y)


# ── HTTP plumbing ────────────────────────────────────────────────────────────


func _headers() -> PackedStringArray:
	return PackedStringArray(
		[
			"X-Api-Key: " + _app_id(),
			"X-Connection-Key: " + _connection_key(),
			"Content-Type: application/json",
		]
	)


func _api_get(endpoint: String) -> Dictionary:
	return await _request(endpoint, HTTPClient.METHOD_GET, PackedByteArray())


func _api_put(endpoint: String, payload: Dictionary) -> Dictionary:
	return await _request(endpoint, HTTPClient.METHOD_PUT, JSON.stringify(payload).to_utf8_buffer())


# One request on a transient HTTPRequest node. Returns the parsed JSON object,
# or {} on transport/HTTP/parse failure (the API always answers with an object).
#
# Whether a failure got no answer at all, or an answer that refused it, is kept in
# _last_request_got_no_answer: the first is the network, the second the device or the request. It is
# true of the request that finished last, so it is read straight after the await of the one asked about.
func _request(
	endpoint: String,
	method: HTTPClient.Method,
	body: PackedByteArray,
	timeout_s: float = REQUEST_TIMEOUT_S
) -> Dictionary:
	var req: HTTPRequest = HTTPRequest.new()
	req.timeout = timeout_s
	add_child(req)
	var asked_at_ms: int = Time.get_ticks_msec()
	var err: Error = req.request_raw(API_V3 + endpoint, _headers(), method, body)
	if err != OK:
		req.queue_free()
		_last_request_got_no_answer = true
		_note_outcome(endpoint, "not sent (error %d)" % err, 0)
		return {}
	var result: Array = await req.request_completed
	req.queue_free()
	var took_ms: int = Time.get_ticks_msec() - asked_at_ms
	# result: [result_code, response_code, headers, body]
	var body_text: String = (result[3] as PackedByteArray).get_string_from_utf8()
	_last_request_got_no_answer = int(result[0]) != HTTPRequest.RESULT_SUCCESS
	if _last_request_got_no_answer:
		_note_outcome(endpoint, "no answer (HTTPRequest result %d)" % int(result[0]), took_ms)
		return {}
	if int(result[1]) >= 400:
		_last_refusal_status = int(result[1])
		_note_outcome(endpoint, "HTTP %d: %s" % [int(result[1]), body_text.left(300)], took_ms)
		return {}
	var parser: JSON = JSON.new()
	if parser.parse(body_text) != OK:
		_note_outcome(endpoint, "unreadable answer: %s" % body_text.left(300), took_ms)
		return {}
	var answer: Dictionary = parser.data if parser.data is Dictionary else {}
	# Written down, since what the API says when a device is gone is what a drop is told by.
	if answer.has("error"):
		_note_outcome(endpoint, "answered with an error: %s" % str(answer["error"]), took_ms)
	else:
		_note_outcome(endpoint, "ok", took_ms)
	return answer


# Prints how `endpoint` was answered when that is not how it was answered last time.
func _note_outcome(endpoint: String, outcome: String, took_ms: int) -> void:
	if str(_last_outcome_of.get(endpoint, "")) == outcome:
		return
	_last_outcome_of[endpoint] = outcome
	print("HandyService: %s -> %s (%d ms)" % [endpoint, outcome, took_ms])
