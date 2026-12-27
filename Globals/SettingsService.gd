extends Node

# ---------------------------------------------------------------------------
# SettingsService  (autoload)
# Single source of truth for user://settings.cfg. The schema — every section,
# key, type, and default value — is declared exactly once, here.
#
# All other code reads settings through the typed get_*() methods and writes
# through set_*() followed by save(). No other file should open settings.cfg
# directly.
#
# The ConfigFile is held in memory and kept consistent: every write goes
# through a setter, so getters always reflect the latest values without a
# disk round-trip.
#
# C# callers reach this via the autoload node, e.g.:
#   GetNode("/root/SettingsService").Call("get_output_mode").AsString()
# ---------------------------------------------------------------------------

const SETTINGS_PATH: String = "user://settings.cfg"

# ── Canonical defaults ──────────────────────────────────────────────────────
const DEFAULT_MASTER_VOLUME: float = 1.0
const DEFAULT_MUSIC_VOLUME: float = 0.5
const DEFAULT_FULLSCREEN: bool = false
const DEFAULT_RESOLUTION_INDEX: int = 1
const DEFAULT_INTIFACE_ADDRESS: String = "ws://localhost:12345"
const DEFAULT_INTIFACE_AUTO: bool = true
const DEFAULT_SELECTED_DEVICE: String = ""
const DEFAULT_OUTPUT_MODE: String = "buttplug"
const DEFAULT_SERIAL_PORT: String = ""
const DEFAULT_SERIAL_BAUD: int = 115200
const DEFAULT_SERIAL_AUTO: bool = false

# ── restim (e-stim, network T-code over WebSocket) ──
# Address is split into server + path so the endpoint path can't be missed. The restim
# in this workspace routes T-code on /tcode; a user on a build expecting /ws can edit it.
const DEFAULT_RESTIM_SERVER: String = "ws://127.0.0.1:12346"
const DEFAULT_RESTIM_PATH: String = "/tcode"
const DEFAULT_RESTIM_AUTO: bool = false
# Per-axis manual value (percent 0–100) for each of the 18 "E-Stim Full" axes. Motion
# axes (L0/L1/C0/P0/V1/V2) use this only as a fallback when the round has no matching
# funscript; the rest always send this value. Default 0 mirrors the profile's DefaultValue.
const DEFAULT_RESTIM_AXIS: int = 0
const DEFAULT_RANGE_MIN: int = 0
const DEFAULT_RANGE_MAX: int = 100
const DEFAULT_HOME_POSITION: int = 50
const DEFAULT_HOME_EASE_MS: int = 2000
const DEFAULT_LATENCY_OFFSET_MS: int = 0
const DEFAULT_VIBE_INTENSITY: int = 100
const DEFAULT_MAX_STROKE_SPEED: int = 0  # 0 = unlimited (units/sec)
# Auto Twist: R0 synthesised from the stroke for content with no twist script. The player picks a named
# step — nobody can judge a number for motion they haven't felt — and each step is a gain on the stroke:
# ±10 / ±25 / ±50 around centre at a full 0–100 stroke (Subtle was ±5 — too faint to feel on hardware). The two lists are index-aligned; Options builds
# its dropdown from AUTO_TWIST_STEPS so the order can't drift from the gains.
const DEFAULT_AUTO_TWIST: int = 0
const AUTO_TWIST_STEPS: Array = ["Off", "Subtle", "Medium", "Strong"]
const AUTO_TWIST_GAINS: Array = [0.0, 0.2, 0.5, 1.0]
# Serial (T-code) stroke smoothing: the interval FunscriptPlayer streams with, as a multiple of the
# output tick. >1 keeps the OSR gliding toward a fresh target instead of finishing early and
# dwelling. Best value varies by device/firmware, so it's tunable. See FunscriptPlayer._PhysicsProcess.
const DEFAULT_SERIAL_INTERP_FACTOR: float = 1.6

# ── Device routing (one stroker + per-actuator Buttplug vibe/constrict routes) ──
# Actuator id: "<name>#<occurrence>:<linear|vibrate|constrict>:<channel>". Stroke target is
# such an id (a Buttplug linear) or the sentinel "serial". Serial stays a single T-code device
# and is NOT part of the per-actuator mapping (Buttplug-only, by design).
const DEFAULT_STROKE_TARGET: String = ""
const DEFAULT_NO_DEVICE_PROMPT_SEEN: bool = false
# Whether a round pauses by itself when the stroker disconnects (DEVICE_REMEDIATION_DESIGN.md 3.4). Off,
# the round plays on and a banner names the device.
const DEFAULT_PAUSE_ON_STROKER_DROP: bool = true
# The device families the player ticked under CONNECTION → MY DEVICES (MyDevices.FAMILIES). Display only:
# Options folds the others away. Empty shows everything.
const DEFAULT_MY_DEVICES: Array = []
const DEFAULT_VIBRATION_ROUTES: Dictionary = {}  # { actuator_id: "vibe1"|"vibe2"|"stroke" }
const DEFAULT_CONSTRICT_ROUTES: Dictionary = {}  # { actuator_id: true }

# Oscillating devices: the stroke rate (strokes per second) that means full speed. 3 is a very fast
# script; the community tester tunes it (OSCILLATE_DESIGN.md).
const DEFAULT_OSCILLATE_FULL_RATE: float = 3.0
const OSCILLATE_FULL_RATE_MIN: float = 0.5
const OSCILLATE_FULL_RATE_MAX: float = 8.0

# Constrict auto state machine (activity-driven squeeze). WHICH actuators = constrict_routes above;
# these globals tune the level transitions. Activity is the stroke speed in funscript units/sec.
const DEFAULT_CONSTRICT_MAX_LEVEL: int = 1  # 1 or 2
const DEFAULT_CONSTRICT_L1_THRESHOLD: float = 45.0  # activity to engage level 1
const DEFAULT_CONSTRICT_L1_SUSTAIN_MS: int = 5000  # held above L1 this long → engage
const DEFAULT_CONSTRICT_RELEASE_THRESHOLD: float = 25.0  # activity below which it releases
const DEFAULT_CONSTRICT_RELEASE_SUSTAIN_MS: int = 10000  # held below this long → release
const DEFAULT_CONSTRICT_MIN_HOLD_MS: int = 12000  # minimum time engaged before a release is allowed
const DEFAULT_CONSTRICT_L2_ENABLED: bool = false
const DEFAULT_CONSTRICT_L2_THRESHOLD: float = 90.0
const DEFAULT_CONSTRICT_L2_SUSTAIN_MS: int = 8000
const DEFAULT_CONSTRICT_L2_FINAL_PCT: float = 12.0  # level 2 only within the final % of the script
const DEFAULT_CONSTRICT_HOLD_ON_PAUSE: bool = true
const DEFAULT_HUD_HIDE_DELAY: float = 3.0  # seconds
const DEFAULT_UI_SCALE: float = 1.0  # Window.content_scale_factor multiplier
const DEFAULT_BEAT_BAR_ENABLED: bool = false
const DEFAULT_ROUND_TIMER_ENABLED: bool = false  # opt-in, like the beat bar
const DEFAULT_MENU_COVER_SHOWN: bool = true  # the last-played journey's cover behind the main menu
const DEFAULT_MENU_MOTION_ENABLED: bool = true  # the slow movement of the main menu's backdrop
const DEFAULT_BUILDER_ANIMATED_BG: bool = true  # animated builder backdrop; off = plain black canvas
const DEFAULT_BEAT_BAR_SHAPE: String = "heart"  # see BeatBar.SHAPES
# Readability scales, separate from UI_SCALE (which resizes the whole interface, layout and all).
# These grow TEXT only, in the two places long-form reading actually happens.
const DEFAULT_STORY_TEXT_SCALE: float = 1.0  # fork / boss / storyboard prose
const DEFAULT_TOOLTIP_TEXT_SCALE: float = 1.0  # every tooltip, builder included
# Fraction of the funscript clip-editor's resizable area given to the video pane (the rest goes to
# the curve graph below it). Authors drag the divider to taste; the choice persists. See
# FunscriptPreview's VSplitContainer.
const DEFAULT_PREVIEW_VIDEO_SPLIT: float = 0.68
# Fraction of the clip-editor's WIDTH given to the left column (video + graph + playback controls);
# the rest is the segment-timeline column on the right. Draggable + persisted, like the video split.
const DEFAULT_PREVIEW_COLUMNS_SPLIT: float = 0.68
const DEFAULT_FILLER_ENABLED: bool = false
# Whether a journey may set the filler's range and tempo for one of its storyboards. On by
# default: an author tuning a scene is the point of the feature. Off refuses every authored
# filler outright — the player's own settings then decide, exactly as before the feature existed.
const DEFAULT_ALLOW_JOURNEY_FILLER: bool = true
const DEFAULT_FILLER_HALF_CYCLE: int = 2000
const DEFAULT_FILLER_LO: int = 0
const DEFAULT_FILLER_HI: int = 100
const DEFAULT_JOURNEYS_DIR: String = "user://journeys"
const DEFAULT_FFMPEG_DIR: String = ""  # "" = bundled binary / PATH
const DEFAULT_AUTO_TRANSCODE: bool = true
const DEFAULT_UPDATE_CHECK: bool = true  # check GitHub for a newer build on launch
const DEFAULT_UI_SOUND_ENABLED: bool = true  # click/hover feedback blips
const DEFAULT_UI_SOUND_VOLUME: float = 0.6  # linear, 0–1
# Game sounds: in-play events and mini-game feedback (UISound.GAME_SOUNDS), set apart from menu blips.
const DEFAULT_GAME_SOUND_ENABLED: bool = true
const DEFAULT_GAME_SOUND_VOLUME: float = 0.8  # linear, 0–1

# ── Language ────────────────────────────────────────────────────────────
# UI language. "auto" follows the OS locale (Godot's own boot behaviour); any
# other value pins a translation. LANGUAGES and LANGUAGE_NAMES travel together
# so Options' dropdown can't drift from the ids this file persists.
const LANGUAGE_AUTO: String = "auto"
const LANGUAGES: Array = [LANGUAGE_AUTO, "en", "zh_CN"]
const LANGUAGE_NAMES: Dictionary = {
	LANGUAGE_AUTO: "Auto (System)",
	"en": "English",
	"zh_CN": "简体中文",
}
const DEFAULT_LANGUAGE: String = LANGUAGE_AUTO

var _config: ConfigFile = ConfigFile.new()


func _ready() -> void:
	# A missing file is fine — getters fall back to the canonical defaults.
	_config.load(SETTINGS_PATH)

	# Apply boot-time audio / display settings.
	AudioServer.set_bus_volume_db(0, linear_to_db(get_master_volume()))
	var mode: DisplayServer.WindowMode = (
		DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		if get_fullscreen()
		else DisplayServer.WINDOW_MODE_WINDOWED
	)
	DisplayServer.window_set_mode(mode)

	apply_ui_scale()
	apply_hardware_video_decoding()
	UITheme.set_colour_mode(get_colour_mode())  # UITheme loads first, so the saved mode is applied here

	# UI language. "auto" keeps Godot's own OS-locale pick (the boot default); anything
	# else pins the locale here, before any scene builds its UI, so every screen starts
	# in the saved language without a first-frame flash of the wrong one.
	var language: String = get_language()
	if language != LANGUAGE_AUTO:
		TranslationServer.set_locale(language)
		UITheme.install_glyph_fallbacks()


# F11 toggles fullscreen everywhere. Handled here on the autoload so it works in every scene (menus,
# builder, game) without each one wiring it. F11 isn't a text key, so intercepting it in _input is safe.
func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key: InputEventKey = event
		if key.pressed and not key.echo and key.keycode == KEY_F11:
			toggle_fullscreen()
			get_viewport().set_input_as_handled()


# Flips between windowed and (exclusive) fullscreen and persists the choice. Reads the LIVE window mode so
# it stays correct even if it was changed elsewhere (the Options toggle, a boot mismatch).
func toggle_fullscreen() -> void:
	var mode: int = DisplayServer.window_get_mode()
	var is_fs: bool = (
		mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		or mode == DisplayServer.WINDOW_MODE_FULLSCREEN
	)
	set_fullscreen(not is_fs)
	DisplayServer.window_set_mode(
		(
			DisplayServer.WINDOW_MODE_WINDOWED
			if is_fs
			else DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		)
	)


# ── Getters ─────────────────────────────────────────────────────────────────


func get_master_volume() -> float:
	return float(_config.get_value("audio", "master_volume", DEFAULT_MASTER_VOLUME))


func get_music_volume() -> float:
	return float(_config.get_value("audio", "music_volume", DEFAULT_MUSIC_VOLUME))


func get_fullscreen() -> bool:
	return bool(_config.get_value("display", "fullscreen", DEFAULT_FULLSCREEN))


func get_resolution_index() -> int:
	return int(_config.get_value("display", "resolution_index", DEFAULT_RESOLUTION_INDEX))


# The Intiface server's address, or the default when none is set. Options saves its address field as it is,
# so a field left empty is saved empty: read back as "", connecting at launch and reconnecting after a drop
# had nothing to connect to, while Options' own CONNECT fell back to the default (seen 2026-12-04).
func get_intiface_address() -> String:
	var address: String = (
		str(_config.get_value("intiface", "address", DEFAULT_INTIFACE_ADDRESS)).strip_edges()
	)
	return address if address != "" else DEFAULT_INTIFACE_ADDRESS


func get_intiface_auto_connect() -> bool:
	return bool(_config.get_value("intiface", "auto_connect", DEFAULT_INTIFACE_AUTO))


func get_selected_device() -> String:
	return str(_config.get_value("intiface", "selected_device", DEFAULT_SELECTED_DEVICE))


func get_output_mode() -> String:
	return str(_config.get_value("output", "mode", DEFAULT_OUTPUT_MODE))


func get_serial_port() -> String:
	return str(_config.get_value("serial", "port", DEFAULT_SERIAL_PORT))


func get_serial_baud() -> int:
	return int(_config.get_value("serial", "baud_rate", DEFAULT_SERIAL_BAUD))


func get_serial_auto_connect() -> bool:
	return bool(_config.get_value("serial", "auto_connect", DEFAULT_SERIAL_AUTO))


# Player-side scale on every sensory (visual/audio) effect, 0.1–1.0. Multiplies the author's
# per-round intensity, so it softens without overriding which effects a round uses. Defaults
# below 1.0 — the catalog maxima were tuned harsher than most players want.
func get_sensory_strength() -> float:
	return clampf(float(_config.get_value("display", "sensory_strength", 0.50)), 0.1, 1.0)


func set_sensory_strength(value: float) -> void:
	_config.set_value("display", "sensory_strength", clampf(value, 0.1, 1.0))


# ── restim ──
func get_restim_server() -> String:
	return str(_config.get_value("restim", "server", DEFAULT_RESTIM_SERVER))


func get_restim_path() -> String:
	return str(_config.get_value("restim", "path", DEFAULT_RESTIM_PATH))


func get_restim_auto_connect() -> bool:
	return bool(_config.get_value("restim", "auto_connect", DEFAULT_RESTIM_AUTO))


# Manual value (percent 0–100) for one E-Stim Full axis, e.g. "V0", "P1", "C0".
func get_restim_axis(axis: String) -> int:
	return int(_config.get_value("restim", "axis_%s" % axis, DEFAULT_RESTIM_AXIS))


func get_range_min() -> int:
	return int(_config.get_value("device", "range_min", DEFAULT_RANGE_MIN))


func get_range_max() -> int:
	return int(_config.get_value("device", "range_max", DEFAULT_RANGE_MAX))


# Per-axis range for the secondary positional axes (T-code L1/L2/R0/R1/R2). Each
# axis has its own [min,max] travel window; the stroke axis uses range_min/range_max.
func get_axis_range_min(axis: String) -> int:
	return int(_config.get_value("device", "axis_%s_range_min" % axis, DEFAULT_RANGE_MIN))


func get_axis_range_max(axis: String) -> int:
	return int(_config.get_value("device", "axis_%s_range_max" % axis, DEFAULT_RANGE_MAX))


func get_home_position() -> int:
	return int(_config.get_value("device", "home_position", DEFAULT_HOME_POSITION))


func get_home_ease_ms() -> int:
	return int(_config.get_value("device", "home_ease_ms", DEFAULT_HOME_EASE_MS))


func get_latency_offset_ms() -> int:
	return int(_config.get_value("device", "latency_offset_ms", DEFAULT_LATENCY_OFFSET_MS))


func get_vibe_intensity() -> int:
	return int(_config.get_value("device", "vibe_intensity", DEFAULT_VIBE_INTENSITY))


func get_max_stroke_speed() -> int:
	return int(_config.get_value("device", "max_stroke_speed", DEFAULT_MAX_STROKE_SPEED))


# The saved Auto Twist step, 0 (Off) to 3 (Strong). A value out of range — a hand-edited file, or a
# step removed later — reads as Off rather than as whatever index it happens to land on.
func get_auto_twist() -> int:
	var step: int = int(_config.get_value("device", "auto_twist", DEFAULT_AUTO_TWIST))
	return step if step >= 0 and step < AUTO_TWIST_STEPS.size() else DEFAULT_AUTO_TWIST


# The gain FunscriptPlayer runs Auto Twist at: the saved step's, or 0 while the device profile has no
# twist. The step itself is kept either way, so switching back to a twist profile restores it.
func get_auto_twist_gain() -> float:
	if not device_has_axis("R0"):
		return 0.0
	return auto_twist_gain(get_auto_twist())


# A step's gain, with the same out-of-range rule as get_auto_twist.
static func auto_twist_gain(step: int) -> float:
	if step < 0 or step >= AUTO_TWIST_GAINS.size():
		return 0.0
	return float(AUTO_TWIST_GAINS[step])


# The declared device profile id (a DeviceProfile preset). Unknown ids read as the default.
func get_device_profile() -> String:
	var profile_id: String = str(_config.get_value("device", "profile", DeviceProfile.DEFAULT))
	return profile_id if DeviceProfile.index_of(profile_id) >= 0 else DeviceProfile.DEFAULT


# The axes the game may count on right now — the profile's, held to Stroke only unless the stroke goes
# to serial. Everything that decides by hardware (curses, items, the catalogue filter) asks this.
func get_device_axes() -> Array:
	return DeviceProfile.effective_axes(get_device_profile(), get_stroke_target())


func device_has_axis(axis: String) -> bool:
	return get_device_axes().has(axis)


# Serial stroke smoothing factor, clamped to a sane band (a value < 1 would make the OSR finish each
# move early and step; too high softens/lags the motion).
func get_serial_interp_factor() -> float:
	return clampf(
		float(_config.get_value("device", "serial_interp_factor", DEFAULT_SERIAL_INTERP_FACTOR)),
		1.0,
		4.0
	)


func set_serial_interp_factor(value: float) -> void:
	_config.set_value("device", "serial_interp_factor", clampf(value, 1.0, 4.0))


# ── Device routing ──
func get_stroke_target() -> String:
	return str(_config.get_value("routing", "stroke_target", DEFAULT_STROKE_TARGET))


# Whether the player has answered the one-time "no device set up" prompt before their first run (shown by
# JourneySelect, either answer counts). Defaults to false so a new install asks once.
func get_no_device_prompt_seen() -> bool:
	return bool(
		_config.get_value("routing", "no_device_prompt_seen", DEFAULT_NO_DEVICE_PROMPT_SEEN)
	)


func set_no_device_prompt_seen(value: bool) -> void:
	_config.set_value("routing", "no_device_prompt_seen", value)


# The stroker the player picked themselves (the STROKER button). StrokerChoice goes back to it whenever it is
# connected; "" until they pick one.
func get_preferred_stroke_target() -> String:
	return str(_config.get_value("routing", "preferred_stroke_target", ""))


# MY DEVICES ticks (see DEFAULT_MY_DEVICES). has_my_devices is false until they are first saved, which is
# how Options knows to derive them once from what is set up.
func get_my_devices() -> Array:
	var saved: Variant = _config.get_value("routing", "my_devices", DEFAULT_MY_DEVICES)
	return (saved as Array).duplicate() if saved is Array else DEFAULT_MY_DEVICES.duplicate()


func has_my_devices() -> bool:
	return _config.has_section_key("routing", "my_devices")


func set_my_devices(families: Array) -> void:
	_config.set_value("routing", "my_devices", families.duplicate())


func get_pause_on_stroker_drop() -> bool:
	return bool(
		_config.get_value("routing", "pause_on_stroker_drop", DEFAULT_PAUSE_ON_STROKER_DROP)
	)


func get_vibration_routes() -> Dictionary:
	var v: Variant = _config.get_value("routing", "vibration_routes", {})
	return (v as Dictionary).duplicate() if v is Dictionary else {}


func get_constrict_routes() -> Dictionary:
	var v: Variant = _config.get_value("routing", "constrict_routes", {})
	return (v as Dictionary).duplicate() if v is Dictionary else {}


# Oscillating devices (OSCILLATE_DESIGN.md): {actuator id: source} for each mapped channel.
func get_oscillate_routes() -> Dictionary:
	var v: Variant = _config.get_value("routing", "oscillate_routes", {})
	return (v as Dictionary).duplicate() if v is Dictionary else {}


# {actuator id: {min, max}}, each channel's speed limits in percent. DeviceRouting.oscillate_limits_for
# reads one with its defaults.
func get_oscillate_limits() -> Dictionary:
	var v: Variant = _config.get_value("routing", "oscillate_limits", {})
	return (v as Dictionary).duplicate(true) if v is Dictionary else {}


# The stroke rate, in strokes per second, that runs an oscillating device at its max limit.
func get_oscillate_full_rate() -> float:
	var rate: float = float(
		_config.get_value("routing", "oscillate_full_rate", DEFAULT_OSCILLATE_FULL_RATE)
	)
	return clampf(rate, OSCILLATE_FULL_RATE_MIN, OSCILLATE_FULL_RATE_MAX)


# Per-backend output delay (ms). Both default to the legacy single latency_offset_ms, so a
# setup's tuned value carries forward until the user overrides a backend explicitly.
# The Handy (direct WiFi) — cloud-API connection key + its own latency offset
# (applied as a script-time shift when starting synced playback).
func get_handy_connection_key() -> String:
	return str(_config.get_value("handy", "connection_key", ""))


# Handy API v3 APPLICATION ID — the X-Api-Key value that authenticates device
# calls (distinct from the user's per-device connection key, and from the
# "application key" which only mints tokens). Ships baked into the build; this
# override lets the dev supply it via settings instead of source. Empty falls
# back to HandyService.DEFAULT_APP_ID.
func get_handy_app_id() -> String:
	return str(_config.get_value("handy", "app_id", ""))


func get_handy_delay_ms() -> int:
	return int(_config.get_value("handy", "delay_ms", 0))


# Autoblow Ultra / Vacuglide (cloud API): the device token from
# Autoblow's online setup, and its own delay (positive = the device fires later).
func get_autoblow_token() -> String:
	return str(_config.get_value("autoblow", "device_token", ""))


func set_autoblow_token(value: String) -> void:
	_config.set_value("autoblow", "device_token", value.strip_edges())


func get_autoblow_delay_ms() -> int:
	return int(_config.get_value("autoblow", "delay_ms", 0))


func set_autoblow_delay_ms(value: int) -> void:
	_config.set_value("autoblow", "delay_ms", value)


func get_serial_delay_ms() -> int:
	return int(_config.get_value("device", "serial_delay_ms", get_latency_offset_ms()))


func get_intiface_delay_ms() -> int:
	return int(_config.get_value("device", "intiface_delay_ms", get_latency_offset_ms()))


# ── Constrict auto state machine (tuning; read by FunscriptPlayer) ──
func get_constrict_max_level() -> int:
	return int(_config.get_value("constrict", "max_level", DEFAULT_CONSTRICT_MAX_LEVEL))


func get_constrict_level1_threshold() -> float:
	return float(_config.get_value("constrict", "level1_threshold", DEFAULT_CONSTRICT_L1_THRESHOLD))


func get_constrict_level1_sustain_ms() -> int:
	return int(_config.get_value("constrict", "level1_sustain_ms", DEFAULT_CONSTRICT_L1_SUSTAIN_MS))


func get_constrict_release_threshold() -> float:
	return float(
		_config.get_value("constrict", "release_threshold", DEFAULT_CONSTRICT_RELEASE_THRESHOLD)
	)


func get_constrict_release_sustain_ms() -> int:
	return int(
		_config.get_value("constrict", "release_sustain_ms", DEFAULT_CONSTRICT_RELEASE_SUSTAIN_MS)
	)


func get_constrict_min_hold_ms() -> int:
	return int(_config.get_value("constrict", "min_hold_ms", DEFAULT_CONSTRICT_MIN_HOLD_MS))


func get_constrict_level2_enabled() -> bool:
	return bool(_config.get_value("constrict", "level2_enabled", DEFAULT_CONSTRICT_L2_ENABLED))


func get_constrict_level2_threshold() -> float:
	return float(_config.get_value("constrict", "level2_threshold", DEFAULT_CONSTRICT_L2_THRESHOLD))


func get_constrict_level2_sustain_ms() -> int:
	return int(_config.get_value("constrict", "level2_sustain_ms", DEFAULT_CONSTRICT_L2_SUSTAIN_MS))


func get_constrict_level2_final_percent() -> float:
	return float(
		_config.get_value("constrict", "level2_final_percent", DEFAULT_CONSTRICT_L2_FINAL_PCT)
	)


func get_constrict_hold_on_pause() -> bool:
	return bool(_config.get_value("constrict", "hold_on_pause", DEFAULT_CONSTRICT_HOLD_ON_PAUSE))


func get_hud_hide_delay() -> float:
	return float(_config.get_value("display", "hud_hide_delay", DEFAULT_HUD_HIDE_DELAY))


func get_ui_scale() -> float:
	return float(_config.get_value("display", "ui_scale", DEFAULT_UI_SCALE))


func get_beat_bar_enabled() -> bool:
	return bool(_config.get_value("display", "beat_bar_enabled", DEFAULT_BEAT_BAR_ENABLED))


# Shows time left in the round on the HUD bar. Off by default so the HUD doesn't change under
# existing players; it hides with the rest of the HUD under a Fog effect.
func get_round_timer_enabled() -> bool:
	return bool(_config.get_value("display", "round_timer_enabled", DEFAULT_ROUND_TIMER_ENABLED))


func set_round_timer_enabled(value: bool) -> void:
	_config.set_value("display", "round_timer_enabled", value)


# Animated backdrop in the journey builder. On by default; off gives a plain black canvas (less motion /
# GPU load). Read when the builder opens.
func get_builder_animated_bg_enabled() -> bool:
	return bool(_config.get_value("display", "builder_animated_bg", DEFAULT_BUILDER_ANIMATED_BG))


func set_builder_animated_bg_enabled(value: bool) -> void:
	_config.set_value("display", "builder_animated_bg", value)


# The last-played journey's cover behind the main menu. On by default; off keeps the menu plain, for a
# player who would rather the first screen showed no cover art.
func get_menu_cover_shown() -> bool:
	return bool(_config.get_value("display", "menu_cover_shown", DEFAULT_MENU_COVER_SHOWN))


func set_menu_cover_shown(value: bool) -> void:
	_config.set_value("display", "menu_cover_shown", value)


# The slow movement behind the main menu (BackdropMotion). On by default; off keeps the menu still, for a
# player who prefers that or a computer that would rather not draw it.
func get_menu_motion_enabled() -> bool:
	return bool(_config.get_value("display", "menu_motion", DEFAULT_MENU_MOTION_ENABLED))


func set_menu_motion_enabled(value: bool) -> void:
	_config.set_value("display", "menu_motion", value)


# Multiplies the font size of narrative text — fork titles/descriptions, boss intro cards,
# storyboard dialogue. Layout is unchanged, so very large values can crowd a card; 2.0 is the
# practical ceiling.
func get_story_text_scale() -> float:
	return clampf(
		float(_config.get_value("display", "story_text_scale", DEFAULT_STORY_TEXT_SCALE)), 1.0, 2.0
	)


func set_story_text_scale(value: float) -> void:
	_config.set_value("display", "story_text_scale", clampf(value, 1.0, 2.0))


# Multiplies tooltip font size app-wide (applied via UITheme.apply_tooltip_scale).
func get_tooltip_text_scale() -> float:
	return clampf(
		float(_config.get_value("display", "tooltip_text_scale", DEFAULT_TOOLTIP_TEXT_SCALE)),
		1.0,
		2.0
	)


func set_tooltip_text_scale(value: float) -> void:
	_config.set_value("display", "tooltip_text_scale", clampf(value, 1.0, 2.0))


# Marker shape on the beat bar — "heart" / "orb" / "diamond" / "star" (BeatBar.SHAPES).
# Unknown values fall back to the default rather than drawing nothing.
func get_beat_bar_shape() -> String:
	return str(_config.get_value("display", "beat_bar_shape", DEFAULT_BEAT_BAR_SHAPE))


func set_beat_bar_shape(value: String) -> void:
	_config.set_value("display", "beat_bar_shape", value)


# Video-vs-graph split of the clip editor, clamped to a usable band so a saved value can never
# hide either pane entirely (the graph also enforces its own pixel minimum at layout time).
func get_preview_video_split() -> float:
	return clampf(
		float(_config.get_value("builder", "preview_video_split", DEFAULT_PREVIEW_VIDEO_SPLIT)),
		0.2,
		0.9
	)


func set_preview_video_split(value: float) -> void:
	_config.set_value("builder", "preview_video_split", clampf(value, 0.2, 0.9))


# Left-column (video/graph) share of the clip editor's width, clamped so neither the video nor the
# timeline column can be dragged uselessly small.
func get_preview_columns_split() -> float:
	return clampf(
		float(_config.get_value("builder", "preview_columns_split", DEFAULT_PREVIEW_COLUMNS_SPLIT)),
		0.4,
		0.85
	)


func set_preview_columns_split(value: float) -> void:
	_config.set_value("builder", "preview_columns_split", clampf(value, 0.4, 0.85))


func get_filler_enabled() -> bool:
	return bool(_config.get_value("storyboard_filler", "enabled", DEFAULT_FILLER_ENABLED))


func get_allow_journey_filler() -> bool:
	return bool(
		_config.get_value("storyboard_filler", "allow_journey", DEFAULT_ALLOW_JOURNEY_FILLER)
	)


func get_filler_half_cycle_ms() -> int:
	return int(_config.get_value("storyboard_filler", "half_cycle_ms", DEFAULT_FILLER_HALF_CYCLE))


func get_filler_lo() -> int:
	return int(_config.get_value("storyboard_filler", "lo", DEFAULT_FILLER_LO))


func get_filler_hi() -> int:
	return int(_config.get_value("storyboard_filler", "hi", DEFAULT_FILLER_HI))


# Root folder for journey content. Either the default Godot user-data path
# (`user://journeys`) or an OS-absolute path the user picked via Options →
# Journey Storage Location. Consumers that need an OS path can pass the result
# through `ProjectSettings.globalize_path` — it's a no-op for absolute paths.
func get_journeys_dir() -> String:
	return str(_config.get_value("storage", "journeys_dir", DEFAULT_JOURNEYS_DIR))


# Optional folder holding ffmpeg + ffprobe. Empty = use the bundled binaries (or
# the system PATH). Lets users on Wine / unusual setups point at a working
# ffmpeg when the bundled one can't run.
func get_ffmpeg_dir() -> String:
	return str(_config.get_value("transcode", "ffmpeg_dir", DEFAULT_FFMPEG_DIR))


# Resolves an ffmpeg tool ("ffmpeg" / "ffprobe") to a runnable path: custom
# folder → bundled (res:// in the editor, user:// or next-to-app in exports) →
# bare name (system PATH). Pure lookup — no PCK extraction (the builder handles
# that). Single source of truth so the builder and the Options "Test" button
# can't drift apart.
func resolve_ffmpeg_binary(name: String) -> String:
	var exe: String = name + ".exe" if OS.get_name() == "Windows" else name
	var dir: String = get_ffmpeg_dir()
	if dir != "":
		# Try the platform-suffixed name and the bare name (covers a folder of
		# Linux-style binaries used from a Windows build).
		for cand_name: String in [exe, name]:
			var cand: String = dir.path_join(cand_name)
			if FileAccess.file_exists(cand):
				return cand
	if OS.has_feature("editor"):
		var bundled: String = ProjectSettings.globalize_path("res://bin/" + exe)
		if FileAccess.file_exists(bundled):
			return bundled
	else:
		var user_abs: String = ProjectSettings.globalize_path("user://bin/" + exe)
		if FileAccess.file_exists(user_abs):
			return user_abs
		var next_to_app: String = OS.get_executable_path().get_base_dir() + "/bin/" + exe
		if FileAccess.file_exists(next_to_app):
			return next_to_app
	return name  # last resort: PATH lookup


# When true (default), the builder automatically converts videos on save so they
# play: non-H.264 codecs are transcoded, and H.264 in a pixel format the runtime
# decoder can't handle (10-bit, 4:2:2/4:4:4) is re-encoded to 8-bit 4:2:0. When
# false, NO transcoding happens — videos are copied as-is (the author takes
# responsibility for compatibility, and ffmpeg isn't required).
func get_auto_transcode() -> bool:
	return bool(_config.get_value("transcode", "auto_transcode", DEFAULT_AUTO_TRANSCODE))


# When true (default), the main menu pings GitHub once per launch to see if a
# newer release exists and shows an update banner. Off = no network call, no
# banner — for players who'd rather the app never phone home.
func get_update_check_enabled() -> bool:
	return bool(_config.get_value("updates", "check_on_launch", DEFAULT_UPDATE_CHECK))


func get_ui_sound_enabled() -> bool:
	return bool(_config.get_value("audio", "ui_sound_enabled", DEFAULT_UI_SOUND_ENABLED))


func get_ui_sound_volume() -> float:
	return float(_config.get_value("audio", "ui_sound_volume", DEFAULT_UI_SOUND_VOLUME))


func get_game_sound_enabled() -> bool:
	return bool(_config.get_value("audio", "game_sound_enabled", DEFAULT_GAME_SOUND_ENABLED))


func get_game_sound_volume() -> float:
	return float(_config.get_value("audio", "game_sound_volume", DEFAULT_GAME_SOUND_VOLUME))


# ── Setters ─────────────────────────────────────────────────────────────────
# Setters mutate the in-memory config only. Call save() to persist.


func set_master_volume(value: float) -> void:
	_config.set_value("audio", "master_volume", value)


func set_music_volume(value: float) -> void:
	_config.set_value("audio", "music_volume", value)


func set_fullscreen(value: bool) -> void:
	_config.set_value("display", "fullscreen", value)


func set_resolution_index(value: int) -> void:
	_config.set_value("display", "resolution_index", value)


func set_intiface_address(value: String) -> void:
	_config.set_value("intiface", "address", value)


func set_intiface_auto_connect(value: bool) -> void:
	_config.set_value("intiface", "auto_connect", value)


func set_selected_device(value: String) -> void:
	_config.set_value("intiface", "selected_device", value)


func set_serial_port(value: String) -> void:
	_config.set_value("serial", "port", value)


func set_serial_baud(value: int) -> void:
	_config.set_value("serial", "baud_rate", value)


func set_serial_auto_connect(value: bool) -> void:
	_config.set_value("serial", "auto_connect", value)


# ── restim ──
func set_restim_server(value: String) -> void:
	_config.set_value("restim", "server", value)


func set_restim_path(value: String) -> void:
	_config.set_value("restim", "path", value)


func set_restim_auto_connect(value: bool) -> void:
	_config.set_value("restim", "auto_connect", value)


func set_restim_axis(axis: String, value: int) -> void:
	_config.set_value("restim", "axis_%s" % axis, value)


func set_range_min(value: int) -> void:
	_config.set_value("device", "range_min", value)


func set_range_max(value: int) -> void:
	_config.set_value("device", "range_max", value)


func set_axis_range_min(axis: String, value: int) -> void:
	_config.set_value("device", "axis_%s_range_min" % axis, value)


func set_axis_range_max(axis: String, value: int) -> void:
	_config.set_value("device", "axis_%s_range_max" % axis, value)


func set_home_position(value: int) -> void:
	_config.set_value("device", "home_position", value)


func set_home_ease_ms(value: int) -> void:
	_config.set_value("device", "home_ease_ms", value)


func set_vibe_intensity(value: int) -> void:
	_config.set_value("device", "vibe_intensity", value)


func set_max_stroke_speed(value: int) -> void:
	_config.set_value("device", "max_stroke_speed", value)


func set_auto_twist(step: int) -> void:
	_config.set_value("device", "auto_twist", clampi(step, 0, AUTO_TWIST_STEPS.size() - 1))


func set_device_profile(profile_id: String) -> void:
	var known: bool = DeviceProfile.index_of(profile_id) >= 0
	_config.set_value("device", "profile", profile_id if known else DeviceProfile.DEFAULT)


# ── Device routing ──
func set_stroke_target(value: String) -> void:
	_config.set_value("routing", "stroke_target", value)


func set_preferred_stroke_target(value: String) -> void:
	_config.set_value("routing", "preferred_stroke_target", value)


func set_pause_on_stroker_drop(value: bool) -> void:
	_config.set_value("routing", "pause_on_stroker_drop", value)


func set_vibration_routes(value: Dictionary) -> void:
	_config.set_value("routing", "vibration_routes", value)


func set_oscillate_routes(value: Dictionary) -> void:
	_config.set_value("routing", "oscillate_routes", value)


func set_oscillate_limits(value: Dictionary) -> void:
	_config.set_value("routing", "oscillate_limits", value)


func set_oscillate_full_rate(value: float) -> void:
	var rate: float = clampf(value, OSCILLATE_FULL_RATE_MIN, OSCILLATE_FULL_RATE_MAX)
	_config.set_value("routing", "oscillate_full_rate", rate)


func set_constrict_routes(value: Dictionary) -> void:
	_config.set_value("routing", "constrict_routes", value)


func set_handy_connection_key(value: String) -> void:
	_config.set_value("handy", "connection_key", value.strip_edges())


func set_handy_delay_ms(value: int) -> void:
	_config.set_value("handy", "delay_ms", value)


func set_serial_delay_ms(value: int) -> void:
	_config.set_value("device", "serial_delay_ms", value)


func set_intiface_delay_ms(value: int) -> void:
	_config.set_value("device", "intiface_delay_ms", value)


func set_hud_hide_delay(value: float) -> void:
	_config.set_value("display", "hud_hide_delay", value)


func set_ui_scale(value: float) -> void:
	_config.set_value("display", "ui_scale", value)


# Applies the stored UI scale to the root window. content_scale_factor multiplies
# all GUI content, so a higher value makes the whole interface bigger — useful on
# high-DPI / 4K displays where the native 1080p layout looks small. Safe to call
# any time (boot or live from Options).
func apply_ui_scale() -> void:
	var w: Window = get_window()
	if w != null:
		w.content_scale_factor = get_ui_scale()


func set_beat_bar_enabled(value: bool) -> void:
	_config.set_value("display", "beat_bar_enabled", value)


func set_filler_enabled(value: bool) -> void:
	_config.set_value("storyboard_filler", "enabled", value)


func set_allow_journey_filler(value: bool) -> void:
	_config.set_value("storyboard_filler", "allow_journey", value)


func set_filler_half_cycle_ms(value: int) -> void:
	_config.set_value("storyboard_filler", "half_cycle_ms", value)


func set_filler_lo(value: int) -> void:
	_config.set_value("storyboard_filler", "lo", value)


func set_filler_hi(value: int) -> void:
	_config.set_value("storyboard_filler", "hi", value)


func set_journeys_dir(value: String) -> void:
	_config.set_value("storage", "journeys_dir", value)


func set_ffmpeg_dir(value: String) -> void:
	_config.set_value("transcode", "ffmpeg_dir", value)


func set_auto_transcode(value: bool) -> void:
	_config.set_value("transcode", "auto_transcode", value)


func set_update_check_enabled(value: bool) -> void:
	_config.set_value("updates", "check_on_launch", value)


func set_ui_sound_enabled(value: bool) -> void:
	_config.set_value("audio", "ui_sound_enabled", value)


func set_ui_sound_volume(value: float) -> void:
	_config.set_value("audio", "ui_sound_volume", value)


func set_game_sound_enabled(value: bool) -> void:
	_config.set_value("audio", "game_sound_enabled", value)


func set_game_sound_volume(value: float) -> void:
	_config.set_value("audio", "game_sound_volume", value)


# ── Language ───────────────────────────────────────────────────────────────


# The saved UI language id (a LANGUAGES entry). Unknown ids read as "auto".
func get_language() -> String:
	var language: String = str(_config.get_value("locale", "language", DEFAULT_LANGUAGE))
	return language if LANGUAGES.has(language) else DEFAULT_LANGUAGE


func set_language(value: String) -> void:
	_config.set_value("locale", "language", value if LANGUAGES.has(value) else DEFAULT_LANGUAGE)


# ── Colour mode (COLOUR_MODES_DESIGN.md) ───────────────────────────────────────


# The player's colour mode (a UITheme.COLOUR_MODES id). Unknown ids read as Off.
func get_colour_mode() -> String:
	var mode: String = str(_config.get_value("display", "colour_mode", UITheme.COLOUR_MODE_OFF))
	return mode if UITheme.COLOUR_MODES.has(mode) else UITheme.COLOUR_MODE_OFF


# Reduce flashing (COLOUR_MODES_DESIGN.md): Flicker slowed below three dips a second and softened, and
# boss cues that would snap in fade in briefly instead. Off by default.
func get_reduce_flashing() -> bool:
	return bool(_config.get_value("display", "reduce_flashing", false))


func set_reduce_flashing(on: bool) -> void:
	_config.set_value("display", "reduce_flashing", on)


# Hardware video decoding: the video add-on decodes on the graphics chip when it can (D3D11VA / DXVA2 on Windows),
# falling back to the processor by itself if the hardware can't take a video. On by default; a player turns it off
# only if their graphics driver misbehaves. The add-on reads the project setting as each video opens.
const HARDWARE_VIDEO_DECODING_SETTING: String = "ffmpeg/hardware_decoding"


func get_hardware_video_decoding() -> bool:
	return bool(_config.get_value("display", "hardware_video_decoding", true))


func set_hardware_video_decoding(on: bool) -> void:
	_config.set_value("display", "hardware_video_decoding", on)
	apply_hardware_video_decoding()


func apply_hardware_video_decoding() -> void:
	ProjectSettings.set_setting(HARDWARE_VIDEO_DECODING_SETTING, get_hardware_video_decoding())


# Renderer (Windows only): Direct3D 12 or Vulkan. Godot picks its renderer before any script runs, so the choice is
# written to RENDERER_OVERRIDE_PATH, which project.godot names as its settings override file; it applies from the
# next launch. That file is the only place the choice lives. Some Intel graphics drivers show grey grain under
# Direct3D 12 that Vulkan doesn't. A --rendering-driver launch flag still wins over this.
const RENDERER_OVERRIDE_PATH: String = "user://override.cfg"
const RENDERER_SECTION: String = "rendering"
const RENDERER_KEY: String = "rendering_device/driver.windows"
const RENDERER_D3D12: String = "d3d12"
const RENDERER_VULKAN: String = "vulkan"
const RENDERERS: Array[String] = [RENDERER_D3D12, RENDERER_VULKAN]
const RENDERER_NAMES: Dictionary = {RENDERER_D3D12: "Direct3D 12", RENDERER_VULKAN: "Vulkan"}


func get_renderer() -> String:
	var override: ConfigFile = ConfigFile.new()
	override.load(RENDERER_OVERRIDE_PATH)  # missing file = the project's default
	var chosen: String = str(override.get_value(RENDERER_SECTION, RENDERER_KEY, RENDERER_D3D12))
	return chosen if RENDERERS.has(chosen) else RENDERER_D3D12


func set_renderer(renderer: String) -> void:
	if not RENDERERS.has(renderer):
		return
	var override: ConfigFile = ConfigFile.new()
	override.load(RENDERER_OVERRIDE_PATH)  # keep anything else that's in it
	override.set_value(RENDERER_SECTION, RENDERER_KEY, renderer)
	override.save(RENDERER_OVERRIDE_PATH)


# The renderer this session is actually running on, which can differ from the choice until the next launch.
func running_renderer() -> String:
	return RenderingServer.get_current_rendering_driver_name()


# Journey styles (StyleInEffect): whether a journey may bring its own look and sound. On by default; off, every
# journey looks and sounds as the app does.
func get_journey_styles() -> bool:
	return bool(_config.get_value("display", "journey_styles", true))


func set_journey_styles(on: bool) -> void:
	_config.set_value("display", "journey_styles", on)


# Story text in a journey's own typeface (StyleFiles.give_story_font), where its author chose that. On by
# default; off, story text is in the app's font and the rest of a journey's style stays.
func get_story_fonts() -> bool:
	return bool(_config.get_value("display", "story_fonts", true))


func set_story_fonts(on: bool) -> void:
	_config.set_value("display", "story_fonts", on)


# Mini-game assist (MiniGameAssist): more time on timed mini-games, and the run is marked ASSISTED. Off by default.
func get_minigame_assist() -> bool:
	return bool(_config.get_value("gameplay", "minigame_assist", false))


func set_minigame_assist(on: bool) -> void:
	_config.set_value("gameplay", "minigame_assist", on)


func set_colour_mode(mode: String) -> void:
	var known: bool = UITheme.COLOUR_MODES.has(mode)
	_config.set_value("display", "colour_mode", mode if known else UITheme.COLOUR_MODE_OFF)


# ── Stash (the randomizer's Stash import, STASH_DESIGN.md) ───────────────────


# The Stash instance's address as the player typed it; StashClient cleans it up.
func get_stash_address() -> String:
	return str(_config.get_value("stash", "address", ""))


func set_stash_address(value: String) -> void:
	_config.set_value("stash", "address", value.strip_edges())


# The Stash API key. Kept here like the Handy's connection key; the panel shows it masked, and it is
# never copied into the randomizer library or a log.
func get_stash_api_key() -> String:
	return str(_config.get_value("stash", "api_key", ""))


func set_stash_api_key(value: String) -> void:
	_config.set_value("stash", "api_key", value.strip_edges())


# Path mappings, [{from, to}]: a folder as Stash sees it → the same folder as this PC reaches it
# (a mapped drive or a network share). See StashClient.map_path.
func get_stash_path_mappings() -> Array:
	var raw: Variant = _config.get_value("stash", "path_mappings", [])
	var mappings: Array = []
	if raw is Array:
		for mapping: Variant in raw:
			if mapping is Dictionary:
				var pair: Dictionary = mapping
				mappings.append({"from": str(pair.get("from", "")), "to": str(pair.get("to", ""))})
	return mappings


func set_stash_path_mappings(mappings: Array) -> void:
	_config.set_value("stash", "path_mappings", mappings.duplicate(true))


# The Stash tag ids the last import was narrowed to, so the next import and SYNC start from them.
func get_stash_tag_filter() -> Array:
	var raw: Variant = _config.get_value("stash", "tag_filter", [])
	return (raw as Array).duplicate() if raw is Array else []


func set_stash_tag_filter(tag_ids: Array) -> void:
	_config.set_value("stash", "tag_filter", tag_ids.duplicate())


# ── Last browse directory (file pickers reopen where you left off) ──────────


# The folder the most recent file/folder picker landed in. Media pickers (media import, cover,
# image export, randomizer) seed from this and update it on selection, so browsing reopens where
# you were instead of the OS default. Options' storage/ffmpeg pickers opt out on purpose — they
# open at their own configured path, which is more useful than a generic recent folder.
func get_last_browse_dir() -> String:
	return str(_config.get_value("paths", "last_browse_dir", ""))


func set_last_browse_dir(value: String) -> void:
	_config.set_value("paths", "last_browse_dir", value)


# Seeds `dialog` at the last-used folder (if it still exists) and remembers the next folder picked.
# Call right after creating a FileDialog, before popup(). Works for file / files / dir modes and
# native dialogs; connecting all three selection signals is harmless for the ones a mode doesn't emit.
func remember_browse_dir(dialog: FileDialog) -> void:
	var last: String = get_last_browse_dir()
	if last != "" and DirAccess.dir_exists_absolute(last):
		dialog.current_dir = last
	dialog.file_selected.connect(func(p: String) -> void: _store_browse_dir(p.get_base_dir()))
	dialog.dir_selected.connect(func(p: String) -> void: _store_browse_dir(p))
	dialog.files_selected.connect(
		func(ps: PackedStringArray) -> void:
			if not ps.is_empty():
				_store_browse_dir(ps[0].get_base_dir())
	)


func _store_browse_dir(dir: String) -> void:
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return
	set_last_browse_dir(dir)
	save()


# ── Persistence ─────────────────────────────────────────────────────────────


func save() -> void:
	_config.save(SETTINGS_PATH)
