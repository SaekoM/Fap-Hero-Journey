extends Control

# ---------------------------------------------------------------------------
# Options.gd
# Purple matrix theme. Audio, display, and Intiface/Buttplug settings.
# Reads/writes all settings through the SettingsService autoload.
# ---------------------------------------------------------------------------

const SideTabs: GDScript = preload("res://scripts/options/SideTabs.gd")
const TOP_BAR_HEIGHT: int = UITheme.HEADER_HEIGHT
# The tabs run down the left side, and the panel takes the rest of the window.
const PAGE_MARGIN: int = 28
const SIDE_TABS_WIDTH: int = 220
const SIDE_TABS_GAP: int = 16
const PANEL_PAD_V: int = 24
const PANEL_PAD_X: int = 32
# The settings keep to a width a row still reads across; a wider panel leaves the rest of its room empty.
const CONTENT_MAX_WIDTH: int = 1180
const CONTENT_RIGHT_MARGIN: int = 24
const BORDER_WIDTH: int = 3
const ROW_LABEL_W: int = 260
const ROW_LABEL_SIZE: int = 14
const HOME_EASE_MIN_MS: int = 100
const HOME_EASE_MAX_MS: int = 5000
# The 0 ms mark on a delay slider: a thin bar as tall as the track _style_slider draws (4 + 4 margin, 1 + 1
# border).
const ZERO_MARK_SIZE: Vector2i = Vector2i(2, 10)
# An oscillate channel's source dropdown, in item order ("" = Off).
const OSCILLATE_SOURCE_CHOICES: Array = ["", "stroke_rate", "vibe1", "vibe2"]

# The ffmpeg pack lives on its own permanent tag rather than riding each release.
# UpdateService.release_url() resolves to the LATEST game release, so a pack attached to one
# version's release would become unreachable the moment the next version ships.
const FFMPEG_PACK_URL: String = "https://github.com/%s/releases/tag/ffmpeg-tools"
const SLIDER_MIN_W: int = 260
const VALUE_LABEL_W: int = 64
const HINT_FONT_SIZE: int = 12
# A switch's explanation sits on its row when it is this short or shorter; a longer one goes under the row.
const HINT_BESIDE_MAX_CHARS: int = 130
const HINT_BESIDE_MIN_W: int = 180
# A sound's volume, on the same row as the switch for that sound.
const SOUND_SLIDER_W: int = 260
const MERGED_ROW_GAP: int = 40

# Tab categories. Each groups a set of sections; only one tab is shown at a time.
# GENERAL: the app. CONNECTION: how each device connects. DEVICES: what the devices do. TIMING: when
# they do it (sync and delays). ABOUT: updates and credits.
const TAB_NAMES: Array = ["GENERAL", "CONNECTION", "DEVICES", "TIMING", "ABOUT"]

const DEFAULT_BP_ADDRESS: String = "ws://localhost:12345"
const DEFAULT_BAUD_RATE: int = 115200
# A device section's status while nothing has been tried, or after the player disconnected it: neutral
# colour and no ✕, so a device the player does not own never reads as an error. A connect that failed or a
# connection that dropped keeps the red "✕ …" wording, so the two differ in words and glyph, not colour alone.
const STATUS_NOT_CONNECTED: String = "NOT CONNECTED"
# The meta a DEVICE ROUTING card carries its MyDevices family under, so a tick can show or hide it in place.
const ROUTING_CARD_FAMILY_META: StringName = &"device_family"

const RESOLUTIONS: Array = [
	Vector2i(1280, 720),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]

@onready var _bg: ColorRect = $Background
@onready var _top_bar: HBoxContainer = $TopBar
@onready var _back_btn: Button = $TopBar/BackButton
@onready var _title_lbl: Label = $TopBar/TitleLabel
@onready var _content_panel: PanelContainer = $ContentPanel
@onready var _content_vbox: VBoxContainer = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox
@onready
var _master_slider: HSlider = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection/MasterRow/MasterSlider
@onready
var _master_value: Label = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection/MasterRow/MasterValue
@onready
var _fs_toggle: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/FullscreenRow/FsToggle
@onready
var _res_dropdown: OptionButton = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/ResolutionRow/ResDropdown
@onready
var _address_input: LineEdit = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/AddressRow/AddressInput
@onready
var _auto_toggle: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/AutoConnectRow/AutoConnectToggle
@onready
var _connect_btn: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/ConnectionRow/ConnectBtn
@onready
var _scan_btn: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/ConnectionRow/ScanBtn
@onready
var _status_lbl: Label = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/ConnectionRow/StatusLabel
@onready
var _device_dropdown: OptionButton = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/DeviceRow/DeviceDropdown

@onready
var _open_folder_btn: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/JourneysSection/JourneysRow/OpenFolderBtn

# Built dynamically in _build_journey_location_row(). The path label shows the
# current storage location and updates when the user picks a new folder.
var _journeys_path_label: Label = null
var _journeys_browse_btn: Button = null
var _journeys_reset_btn: Button = null

# Built dynamically in _build_transcode_section().
var _ffmpeg_path_label: Label = null
var _ffmpeg_status_label: Label = null
var _ffmpeg_available_label: Label = null
var _auto_transcode_toggle: Button = null

@onready
var _serial_port_dropdown: OptionButton = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialPortRow/SerialPortDropdown
@onready
var _serial_refresh_btn: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialPortRow/SerialRefreshBtn
@onready
var _serial_baud_input: LineEdit = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialBaudRow/SerialBaudInput
@onready
var _serial_auto_toggle: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialAutoRow/SerialAutoToggle
@onready
var _serial_connect_btn: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialConnRow/SerialConnectBtn
@onready
var _serial_test_btn: Button = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialConnRow/SerialTestBtn
@onready
var _serial_status_lbl: Label = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialConnRow/SerialStatusLabel

# The two scene-built connection sections, held here because MY DEVICES may move them under OTHER DEVICES,
# after which their path from the scene root no longer holds.
@onready
var _intiface_section: VBoxContainer = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection
@onready
var _serial_section: VBoxContainer = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection

# MY DEVICES (top of CONNECTION): one tick per device family (MyDevices). Families not shown have their
# CONNECTION section moved into OTHER DEVICES' body, and their DEVICES sections, TIMING rows and routing
# cards hidden. Display only.
var _my_devices_section: VBoxContainer = null
var _my_device_ticks: Dictionary = {}  # family → its tick Button
var _other_devices_section: VBoxContainer = null
var _other_devices_toggle: Button = null
var _other_devices_body: VBoxContainer = null
var _family_timing_rows: Dictionary = {}  # family → [VBoxContainer] holding its rows under TIMING
var _shown_families: Dictionary = {}  # family → true when shown in full (MyDevices.shown)

var _is_connected: bool = false
# Set when the player presses DISCONNECT, so the disconnect that follows reads as idle rather than as a
# drop. One per connection kind that can drop on its own (Intiface, serial, restim).
var _intiface_disconnect_requested: bool = false
var _serial_disconnect_requested: bool = false
var _restim_disconnect_requested: bool = false
var overlay_mode: bool = false
# The tab to open on, by its TAB_NAMES name. Set before the screen enters the tree; blank = the first tab.
var initial_tab: String = ""
var _loading: bool = false

var _music_slider: HSlider = null
var _music_value_lbl: Label = null

var _range_slider: RangeSlider = null

# Secondary positional axes (T-code id, human name) — each gets its own range row.
const SECONDARY_AXES: Array = [
	["L1", "Surge"],
	["L2", "Sway"],
	["R0", "Twist"],
	["R1", "Roll"],
	["R2", "Pitch"],
]
const AUTO_TWIST_AXIS: String = "R0"  # the one axis Auto Twist drives
var _axis_range_sliders: Dictionary = {}  # axis id → RangeSlider
var _axis_range_rows: Dictionary = {}  # axis id → its row, shown only for a device with that axis
var _axis_ranges_hint: Label = null
var _auto_twist_hint: Label = null

var _home_slider: HSlider = null
var _home_value_lbl: Label = null
var _home_ease_slider: HSlider = null
var _home_ease_value_lbl: Label = null

var _vibe_slider: HSlider = null
var _vibe_value_lbl: Label = null
var _max_speed_slider: HSlider = null
var _auto_twist_dd: OptionButton = null
var _auto_twist_row: HBoxContainer = null
var _auto_twist_note: Label = null
var _device_profile_dd: OptionButton = null
var _oscillate_section: VBoxContainer = null  # the full-speed setting, shown with an oscillating device
# The oscillating device a HOLD TO TEST is running, {device_index, dev_id, channels}, or {} when none.
# Kept so every way out of the test stops the motor, not just letting go of the button.
var _oscillate_test: Dictionary = {}
var _oscillate_test_timer: SceneTreeTimer = null
# The longest a HOLD TO TEST runs, even with the button still held: a stuck button, a dropped mouse-up
# or a lost window must never leave a machine running.
const OSCILLATE_TEST_MAX_S: float = 5.0
var _device_profile_row: HBoxContainer = null
var _device_profile_note: Label = null
var _max_speed_value_lbl: Label = null
var _hud_delay_slider: HSlider = null
var _hud_delay_value_lbl: Label = null
var _sensory_slider: HSlider = null
var _sensory_value_lbl: Label = null
var _ui_scale_slider: HSlider = null
var _ui_scale_value_lbl: Label = null
var _beat_bar_toggle: Button = null
var _beat_shape_dd: OptionButton = null
var _round_timer_toggle: Button = null
var _builder_bg_toggle: Button = null
var _story_text_slider: HSlider = null
var _story_text_value_lbl: Label = null
var _tooltip_text_slider: HSlider = null
var _tooltip_text_value_lbl: Label = null
var _handy_status_lbl: Label = null
var _handy_delay_slider: HSlider = null
var _handy_delay_lbl: Label = null
var _update_check_toggle: Button = null
var _ui_sound_toggle: Button = null
var _ui_sound_slider: HSlider = null
var _ui_sound_value_lbl: Label = null
var _game_sound_toggle: Button = null
var _game_sound_slider: HSlider = null
var _game_sound_value_lbl: Label = null

var _filler_toggle: Button = null
var _allow_journey_filler_toggle: Button = null
var _filler_speed_input: LineEdit = null
var _filler_range_slider: RangeSlider = null

# Tab bar + references to the three code-built sections, needed so tab
# switching can toggle their visibility alongside the scene-built sections.
var _tab_bar: VBoxContainer = null  # a SideTabs
var _range_section: VBoxContainer = null  # STROKE: range, home, ease, max speed
var _multi_axis_section: VBoxContainer = null  # MULTI-AXIS: your device, axis ranges, Auto Twist
var _vibration_section: VBoxContainer = null  # VIBRATION: intensity
var _hud_section: VBoxContainer = null  # HUD: auto-hide, beat bar, round timer
var _updates_section: VBoxContainer = null  # UPDATES (ABOUT)
var _timing_section: VBoxContainer = null  # TIMING: calibrate sync, every delay, serial smoothing
# The "reaches max at N strokes/s" line under each oscillate channel's speed limits, kept so the
# FULL SPEED AT slider can update them as it moves.
var _oscillate_rate_notes: Array = []
var _full_rate_dragging: bool = false
var _filler_section: VBoxContainer = null

# Device-routing section (built in code) — device cards + per-actuator source assignment.
var _routing_section: VBoxContainer = null
var _routing_cards_vbox: VBoxContainer = null
var _autoblow_section: VBoxContainer = null  # only built where AutoblowService.available()
var _autoblow_status_lbl: Label = null
var _autoblow_delay_slider: HSlider = null
var _autoblow_delay_lbl: Label = null
var _handy_section: VBoxContainer = null  # The Handy (WiFi) connection block — lives on the CONNECTION tab
var _stroker_summary_lbl: Label = null
var _serial_delay_slider: HSlider = null
var _serial_delay_lbl: Label = null
var _serial_interp_slider: HSlider = null
var _serial_interp_lbl: Label = null
var _intiface_delay_slider: HSlider = null
var _intiface_delay_lbl: Label = null
var _zero_mark: ImageTexture = null  # the delay sliders' centre tick, made once (_zero_mark_texture)
var _transcode_section: VBoxContainer = null
var _builder_section: VBoxContainer = null  # JOURNEY BUILDER: what only a creator needs
# SUPPORT (ABOUT tab): EXPORT DIAGNOSTICS and the line that says how it went.
var _support_section: VBoxContainer = null
var _diagnostics_status_lbl: Label = null
# Top of ABOUT: the app's name and the version running.
var _about_heading: VBoxContainer = null
# LINKS (ABOUT tab): COMMUNITY FORUM and WHAT'S NEW.
var _links_section: VBoxContainer = null
# ACCESSIBILITY, right after DISPLAY: colour mode with its preview, text sizes, sensory strength.
var _accessibility_section: VBoxContainer = null
var _language_section: VBoxContainer = null
var _credits_section: VBoxContainer = null

# restim (e-stim), split across two tabs: the connection block (server/path/
# auto-connect) sits on CONNECTION next to the other transports, while the
# per-axis levels are device tuning and live on DEVICE beside the T-code ranges.
var _restim_section: VBoxContainer = null
var _restim_axes_section: VBoxContainer = null
var _restim_axes_toggle: Button = null
var _restim_axis_count: int = 0
var _restim_axes_body: VBoxContainer = null
var _restim_server_input: LineEdit = null
var _restim_path_input: LineEdit = null
var _restim_auto_toggle: Button = null
var _restim_connect_btn: Button = null
var _restim_status_lbl: Label = null
var _restim_axis_sliders: Dictionary = {}  # axis id → HSlider
var _restim_axis_value_lbls: Dictionary = {}  # axis id → value Label

# The 18 "E-Stim Full" axes, grouped for the UI. [axis id, friendly label].
# Motion axes (L0/L1/C0/P0/V1/V2) note their driving funscript; those sliders are the
# fallback used only when the round has no such script.
const RESTIM_AXIS_GROUPS: Array = [
	["MASTER", [["V0", "Volume"]]],
	["POSITION", [["L0", "Alpha ← stroke"], ["L1", "Beta ← surge"]]],
	["CARRIER", [["C0", "Carrier freq ← twist"]]],
	[
		"PULSE",
		[
			["P0", "Pulse freq ← pitch"],
			["P1", "Pulse width"],
			["P2", "Pulse interval random"],
			["P3", "Pulse rise time"],
		]
	],
	[
		"VIBRATION 1",
		[
			["V1", "Vib1 freq ← sway"],
			["V2", "Vib1 strength ← roll"],
			["V3", "Vib1 random"],
			["V6", "Vib1 L/R bias"],
			["V7", "Vib1 up/down bias"],
		]
	],
	[
		"VIBRATION 2",
		[
			["V4", "Vib2 freq"],
			["V5", "Vib2 strength"],
			["W1", "Vib2 random"],
			["V8", "Vib2 L/R bias"],
			["V9", "Vib2 up/down bias"],
		]
	],
]


func _ready() -> void:
	_leave_the_wheel_to_the_page()
	_apply_layout()
	_apply_theme()
	_merge_short_rows()
	_populate_resolution_dropdown()
	_refresh_serial_ports()
	_load_settings()
	_connect_signals()
	_sync_buttplug_state()
	_sync_serial_state()
	_order_sections()
	_apply_device_families()  # after the order is set: it moves sections MY DEVICES folds away
	_on_tab_changed(_tab_bar.current_tab)
	# Keyboard: Tab walks the controls (the page scrolls to follow), and it starts on the tabs, so
	# ←/→ pick a page straight away.
	($ContentPanel/ContentScroll as ScrollContainer).follow_focus = true
	_tab_bar.take_focus.call_deferred()


# Esc closes Options, the same as BACK — unless something opened on top of it (a dialog, the sync
# calibration) has it first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	for child: Node in get_children():
		if child is Window or child is SyncCalibrationScreen or child.is_in_group("ui_modal"):
			return
	get_viewport().set_input_as_handled()
	_on_back_pressed()


# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------


func _apply_layout() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0

	_bg.anchor_right = 1.0
	_bg.anchor_bottom = 1.0
	_bg.offset_left = 0
	_bg.offset_top = 0
	_bg.offset_right = 0
	_bg.offset_bottom = 0

	var glow: TextureRect = UITheme.make_backdrop_glow()
	add_child(glow)
	move_child(glow, _bg.get_index() + 1)
	var bar: PanelContainer = PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.header_box())
	bar.anchor_right = 1.0
	bar.offset_bottom = TOP_BAR_HEIGHT
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	move_child(bar, glow.get_index() + 1)

	_top_bar.anchor_right = 1.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.offset_left = 16
	_top_bar.offset_right = -16
	_top_bar.offset_bottom = TOP_BAR_HEIGHT
	_top_bar.add_theme_constant_override("separation", 14)
	for in_the_bar: Control in [_back_btn, _title_lbl]:
		in_the_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_content_panel.anchor_left = 0.0
	_content_panel.anchor_right = 1.0
	_content_panel.anchor_top = 0.0
	_content_panel.anchor_bottom = 1.0
	_content_panel.offset_left = PAGE_MARGIN + SIDE_TABS_WIDTH + SIDE_TABS_GAP
	_content_panel.offset_right = -PAGE_MARGIN
	_content_panel.offset_top = TOP_BAR_HEIGHT + PANEL_PAD_V
	_content_panel.offset_bottom = -PANEL_PAD_V
	_content_panel.resized.connect(_keep_content_readable)
	_keep_content_readable()

	# Wider inter-section spacing — the old fixed gap spacer nodes are hidden
	# below now that each tab shows only a few sections at a time.
	_content_vbox.add_theme_constant_override("separation", 28)

	for section_path in [
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/JourneysSection",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/OutputSection",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection",
	]:
		var section: VBoxContainer = get_node(section_path)
		section.add_theme_constant_override("separation", 12)

	for row_path in [
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/JourneysSection/JourneysRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/OutputSection/OutputModeRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection/MasterRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/FullscreenRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/ResolutionRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/AddressRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/AutoConnectRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/ConnectionRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/DeviceRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialPortRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialBaudRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialAutoRow",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialConnRow",
	]:
		var row: HBoxContainer = get_node(row_path)
		row.add_theme_constant_override("separation", 16)

	# Hide the fixed gap spacers — sections are now grouped into tabs, so the
	# old single-scroll inter-section padding is no longer needed.
	for gap_path in [
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/JourneysGap",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/OutputGap",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SectionGap",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SectionGap2",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialGap",
	]:
		(get_node(gap_path) as Control).visible = false

	var master_lbl: Label = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection/MasterRow/MasterLabel
	master_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_master_slider.custom_minimum_size = Vector2(SLIDER_MIN_W, 0)
	_master_value.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)

	# ── Music Volume row (code-generated, appended to AudioSection) ───────────
	var audio_section: VBoxContainer = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection
	var music_row: HBoxContainer = HBoxContainer.new()
	music_row.add_theme_constant_override("separation", 16)
	audio_section.add_child(music_row)

	var music_lbl: Label = Label.new()
	music_lbl.text = "Music Volume"
	music_lbl.text = music_lbl.text.to_upper()
	music_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(music_lbl, UITheme.WHITE_SOFT, 14, false)
	music_row.add_child(music_lbl)

	_music_slider = HSlider.new()
	_music_slider.min_value = 0.0
	_music_slider.max_value = 1.0
	_music_slider.step = 0.01
	_music_slider.value = 0.5
	_music_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_music_slider.custom_minimum_size = Vector2(SLIDER_MIN_W, 0)
	_style_slider(_music_slider)
	music_row.add_child(_music_slider)

	_music_value_lbl = Label.new()
	_music_value_lbl.text = "50%"
	_music_value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(_music_value_lbl, UITheme.PURPLE_BRIGHT, 14, false)
	music_row.add_child(_music_value_lbl)

	_music_slider.value_changed.connect(
		func(v: float) -> void:
			_music_value_lbl.text = "%d%%" % roundi(v * 100.0)
			MusicService.set_volume(v)
			_save_settings()
	)

	# ── UI Sounds toggle (code-generated, appended to AudioSection) ───────────
	var ui_sound_row: HBoxContainer = HBoxContainer.new()
	ui_sound_row.add_theme_constant_override("separation", 16)
	audio_section.add_child(ui_sound_row)

	var ui_sound_lbl: Label = Label.new()
	ui_sound_lbl.text = "UI SOUNDS"
	ui_sound_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(ui_sound_lbl, UITheme.WHITE_SOFT, 14, false)
	ui_sound_row.add_child(ui_sound_lbl)

	_ui_sound_toggle = Button.new()
	_ui_sound_toggle.toggle_mode = true
	_style_toggle(_ui_sound_toggle, false)
	ui_sound_row.add_child(_ui_sound_toggle)
	_ui_sound_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_ui_sound_toggle, pressed)
			_save_settings()
			if pressed:
				UISound.confirm()  # audible cue when enabling (disabling is cued by the click itself)
	)

	var ui_sound_hint: Label = Label.new()
	ui_sound_hint.text = "Click feedback blips on menus and buttons."
	ui_sound_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(ui_sound_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_place_switch_hint(ui_sound_row, audio_section, ui_sound_hint)

	# ── UI sound volume, at the end of the UI SOUNDS row ──────────────────────
	_ui_sound_slider = HSlider.new()
	_ui_sound_slider.min_value = 0.0
	_ui_sound_slider.max_value = 1.0
	_ui_sound_slider.step = 0.01
	_ui_sound_slider.value = 0.6

	_ui_sound_value_lbl = Label.new()
	_ui_sound_value_lbl.text = "60%"
	_ui_sound_value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(_ui_sound_value_lbl, UITheme.PURPLE_BRIGHT, 14, false)
	_add_volume_to_row(ui_sound_row, _ui_sound_slider, _ui_sound_value_lbl, "UI sound volume")

	_ui_sound_slider.value_changed.connect(
		func(v: float) -> void:
			_ui_sound_value_lbl.text = "%d%%" % roundi(v * 100.0)
			_save_settings()
	)
	# Audible preview when the drag finishes (not on every tick).
	_ui_sound_slider.drag_ended.connect(func(_changed: bool) -> void: UISound.click())

	# ── Game Sounds: in-play events and mini-game feedback, apart from the menu blips ──
	var game_sound_row: HBoxContainer = HBoxContainer.new()
	game_sound_row.add_theme_constant_override("separation", 16)
	audio_section.add_child(game_sound_row)

	var game_sound_lbl: Label = Label.new()
	game_sound_lbl.text = "GAME SOUNDS"
	game_sound_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(game_sound_lbl, UITheme.WHITE_SOFT, 14, false)
	game_sound_row.add_child(game_sound_lbl)

	_game_sound_toggle = Button.new()
	_game_sound_toggle.toggle_mode = true
	_style_toggle(_game_sound_toggle, false)
	game_sound_row.add_child(_game_sound_toggle)
	_game_sound_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_game_sound_toggle, pressed)
			_save_settings()
			if pressed:
				UISound.dial_open()  # audible cue when enabling
	)

	var game_sound_hint: Label = Label.new()
	game_sound_hint.text = (
		"Sounds during play: using an item, finishing a journey, and mini-games. The safe dial's "
		+ "click is a hint in itself."
	)
	game_sound_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(game_sound_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_place_switch_hint(game_sound_row, audio_section, game_sound_hint)

	# Game sound volume, at the end of the GAME SOUNDS row.
	_game_sound_slider = HSlider.new()
	_game_sound_slider.min_value = 0.0
	_game_sound_slider.max_value = 1.0
	_game_sound_slider.step = 0.01
	_game_sound_slider.value = SettingsService.DEFAULT_GAME_SOUND_VOLUME

	_game_sound_value_lbl = Label.new()
	_game_sound_value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(_game_sound_value_lbl, UITheme.PURPLE_BRIGHT, 14, false)
	_add_volume_to_row(
		game_sound_row, _game_sound_slider, _game_sound_value_lbl, "Game sound volume"
	)

	_game_sound_slider.value_changed.connect(
		func(v: float) -> void:
			_game_sound_value_lbl.text = "%d%%" % roundi(v * 100.0)
			_save_settings()
	)
	# Preview with the dial's click — the game sound a player most needs to judge the level of.
	_game_sound_slider.drag_ended.connect(func(_changed: bool) -> void: UISound.dial_tick(1.0))

	# ── HUD section: what shows over the video while playing ─────────────────
	var display_section: VBoxContainer = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection
	_hud_section = _make_section("HUD")
	var hud_delay_row: HBoxContainer = HBoxContainer.new()
	hud_delay_row.add_theme_constant_override("separation", 16)
	_hud_section.add_child(hud_delay_row)

	var hud_delay_lbl: Label = Label.new()
	hud_delay_lbl.text = "HUD AUTO-HIDE"
	hud_delay_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(hud_delay_lbl, UITheme.WHITE_SOFT, 14, false)
	hud_delay_row.add_child(hud_delay_lbl)

	_hud_delay_slider = HSlider.new()
	_hud_delay_slider.min_value = 1.0
	_hud_delay_slider.max_value = 10.0
	_hud_delay_slider.step = 0.5
	_hud_delay_slider.value = 3.0
	_hud_delay_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_delay_slider.custom_minimum_size = Vector2(SLIDER_MIN_W, 0)
	_style_slider(_hud_delay_slider)
	hud_delay_row.add_child(_hud_delay_slider)

	_hud_delay_value_lbl = Label.new()
	_hud_delay_value_lbl.text = "3.0s"
	_hud_delay_value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(_hud_delay_value_lbl, UITheme.PURPLE_BRIGHT, 14, false)
	hud_delay_row.add_child(_hud_delay_value_lbl)

	_hud_delay_slider.value_changed.connect(
		func(v: float) -> void:
			_hud_delay_value_lbl.text = "%.1fs" % v
			_save_settings()
	)

	var access_section: VBoxContainer = _build_accessibility_section(display_section)

	_build_language_section(display_section)

	# ── Sensory Strength row (ACCESSIBILITY) ─────────────────────────────────
	# Scales every visual/audio round effect. Softens rather than disables — which effects a
	# round uses stays the author's call; this is how strongly they land.
	var sensory_row: HBoxContainer = HBoxContainer.new()
	sensory_row.add_theme_constant_override("separation", 16)
	access_section.add_child(sensory_row)

	var sensory_lbl: Label = Label.new()
	sensory_lbl.text = "SENSORY STRENGTH"
	sensory_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(sensory_lbl, UITheme.WHITE_SOFT, 14, false)
	sensory_row.add_child(sensory_lbl)

	_sensory_slider = HSlider.new()
	_sensory_slider.min_value = 0.1
	_sensory_slider.max_value = 1.0
	_sensory_slider.step = 0.05
	_sensory_slider.value = 0.50
	_sensory_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sensory_slider.custom_minimum_size = Vector2(SLIDER_MIN_W, 0)
	_style_slider(_sensory_slider)
	sensory_row.add_child(_sensory_slider)

	_sensory_value_lbl = Label.new()
	_sensory_value_lbl.text = "50%"
	_sensory_value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(_sensory_value_lbl, UITheme.PURPLE_BRIGHT, 14, false)
	sensory_row.add_child(_sensory_value_lbl)

	_sensory_slider.value_changed.connect(
		func(v: float) -> void:
			_sensory_value_lbl.text = "%d%%" % roundi(v * 100.0)
			_save_settings()
	)

	# ── UI Scale row (code-generated, appended to DisplaySection) ────────────
	# Scales all GUI via Window.content_scale_factor — for high-DPI / 4K displays
	# where the native 1080p layout looks small. Applied live as the slider moves.
	var ui_scale_row: HBoxContainer = HBoxContainer.new()
	ui_scale_row.add_theme_constant_override("separation", 16)
	display_section.add_child(ui_scale_row)

	var ui_scale_lbl: Label = Label.new()
	ui_scale_lbl.text = "UI SCALE"
	ui_scale_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(ui_scale_lbl, UITheme.WHITE_SOFT, 14, false)
	ui_scale_row.add_child(ui_scale_lbl)

	_ui_scale_slider = HSlider.new()
	_ui_scale_slider.min_value = 0.75
	_ui_scale_slider.max_value = 2.5
	_ui_scale_slider.step = 0.05
	_ui_scale_slider.value = 1.0
	_ui_scale_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ui_scale_slider.custom_minimum_size = Vector2(SLIDER_MIN_W, 0)
	_style_slider(_ui_scale_slider)
	ui_scale_row.add_child(_ui_scale_slider)

	_ui_scale_value_lbl = Label.new()
	_ui_scale_value_lbl.text = "100%"
	_ui_scale_value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(_ui_scale_value_lbl, UITheme.PURPLE_BRIGHT, 14, false)
	ui_scale_row.add_child(_ui_scale_value_lbl)

	_ui_scale_slider.value_changed.connect(
		func(v: float) -> void:
			_ui_scale_value_lbl.text = "%d%%" % roundi(v * 100.0)
			# Apply live so the author sees the change immediately.
			var w: Window = get_window()
			if w != null:
				w.content_scale_factor = v
			_save_settings()
	)

	# ── Readability rows (ACCESSIBILITY) ────────────────────────────────────
	# Text-only scales, distinct from DISPLAY's UI SCALE (which resizes layout too).
	var story_row: HBoxContainer = HBoxContainer.new()
	story_row.add_theme_constant_override("separation", 16)
	access_section.add_child(story_row)

	var story_lbl: Label = Label.new()
	story_lbl.text = "STORY TEXT"
	story_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(story_lbl, UITheme.WHITE_SOFT, 14, false)
	story_row.add_child(story_lbl)

	_story_text_slider = HSlider.new()
	_story_text_slider.min_value = 1.0
	_story_text_slider.max_value = 2.0
	_story_text_slider.step = 0.05
	_story_text_slider.value = 1.0
	_story_text_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_story_text_slider.custom_minimum_size = Vector2(SLIDER_MIN_W, 0)
	_style_slider(_story_text_slider)
	story_row.add_child(_story_text_slider)

	_story_text_value_lbl = Label.new()
	_story_text_value_lbl.text = "100%"
	_story_text_value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(_story_text_value_lbl, UITheme.PURPLE_BRIGHT, 14, false)
	story_row.add_child(_story_text_value_lbl)

	_story_text_slider.value_changed.connect(
		func(v: float) -> void:
			_story_text_value_lbl.text = "%d%%" % roundi(v * 100.0)
			_save_settings()
	)

	var story_hint: Label = Label.new()
	story_hint.text = "Enlarges fork, boss-intro and storyboard text only — the HUD and buttons keep their size. Applies to the next screen that opens."
	story_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(story_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	access_section.add_child(story_hint)

	var tip_row: HBoxContainer = HBoxContainer.new()
	tip_row.add_theme_constant_override("separation", 16)
	access_section.add_child(tip_row)

	var tip_lbl: Label = Label.new()
	tip_lbl.text = "TOOLTIP TEXT"
	tip_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(tip_lbl, UITheme.WHITE_SOFT, 14, false)
	tip_row.add_child(tip_lbl)

	_tooltip_text_slider = HSlider.new()
	_tooltip_text_slider.min_value = 1.0
	_tooltip_text_slider.max_value = 2.0
	_tooltip_text_slider.step = 0.05
	_tooltip_text_slider.value = 1.0
	_tooltip_text_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tooltip_text_slider.custom_minimum_size = Vector2(SLIDER_MIN_W, 0)
	_style_slider(_tooltip_text_slider)
	tip_row.add_child(_tooltip_text_slider)

	_tooltip_text_value_lbl = Label.new()
	_tooltip_text_value_lbl.text = "100%"
	_tooltip_text_value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(_tooltip_text_value_lbl, UITheme.PURPLE_BRIGHT, 14, false)
	tip_row.add_child(_tooltip_text_value_lbl)

	_tooltip_text_slider.value_changed.connect(
		func(v: float) -> void:
			_tooltip_text_value_lbl.text = "%d%%" % roundi(v * 100.0)
			_save_settings()
			UITheme.apply_tooltip_scale()  # live: the next hover shows the new size
	)

	var tip_hint: Label = Label.new()
	tip_hint.text = "Enlarges every tooltip, including the journey builder's."
	tip_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(tip_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	access_section.add_child(tip_hint)

	var ui_scale_hint: Label = Label.new()
	ui_scale_hint.text = "Scales the entire interface. Raise it if menus look small on a high-resolution or 4K display."
	ui_scale_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(ui_scale_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	display_section.add_child(ui_scale_hint)

	# ── Beat Bar row (code-generated, appended to DisplaySection) ────────────
	var beat_row: HBoxContainer = HBoxContainer.new()
	beat_row.add_theme_constant_override("separation", 16)
	_hud_section.add_child(beat_row)

	var beat_lbl: Label = Label.new()
	beat_lbl.text = "BEAT BAR"
	beat_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(beat_lbl, UITheme.WHITE_SOFT, 14, false)
	beat_row.add_child(beat_lbl)

	_beat_bar_toggle = Button.new()
	_beat_bar_toggle.toggle_mode = true
	_style_toggle(_beat_bar_toggle, false)
	beat_row.add_child(_beat_bar_toggle)
	_beat_bar_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_beat_bar_toggle, pressed)
			_save_settings()
	)

	# Marker shape. Order matches BeatBar.SHAPES so the index maps straight to the id.
	_beat_shape_dd = OptionButton.new()
	_beat_shape_dd.add_item("♥ Heart")
	_beat_shape_dd.add_item("● Orb")
	_beat_shape_dd.add_item("◆ Diamond")
	_beat_shape_dd.add_item("★ Star")
	UITheme.style_option_button(_beat_shape_dd)
	beat_row.add_child(_beat_shape_dd)
	_beat_shape_dd.item_selected.connect(func(_i: int) -> void: _save_settings())

	var beat_hint: Label = Label.new()
	beat_hint.text = "Shows upcoming stroke beats scrolling toward a hit-line during play. Pick the marker shape on the right."
	beat_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(beat_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_place_switch_hint(beat_row, _hud_section, beat_hint)

	# ── Round Timer row ─────────────────────────────────────────────────────
	var timer_row: HBoxContainer = HBoxContainer.new()
	timer_row.add_theme_constant_override("separation", 16)
	_hud_section.add_child(timer_row)

	var timer_lbl: Label = Label.new()
	timer_lbl.text = "ROUND TIMER"
	timer_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(timer_lbl, UITheme.WHITE_SOFT, 14, false)
	timer_row.add_child(timer_lbl)

	_round_timer_toggle = Button.new()
	_round_timer_toggle.toggle_mode = true
	_style_toggle(_round_timer_toggle, false)
	timer_row.add_child(_round_timer_toggle)
	_round_timer_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_round_timer_toggle, pressed)
			_save_settings()
	)

	var timer_hint: Label = Label.new()
	timer_hint.text = "Shows the time left in the current round on the HUD. Hidden along with the rest of the HUD by effects that conceal it."
	timer_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(timer_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_place_switch_hint(timer_row, _hud_section, timer_hint)

	# ── JOURNEY BUILDER section: kept apart from the rows a player needs ─────────
	_builder_section = _make_section("JOURNEY BUILDER")
	var bldbg_row: HBoxContainer = HBoxContainer.new()
	bldbg_row.add_theme_constant_override("separation", 16)
	_builder_section.add_child(bldbg_row)

	var bldbg_lbl: Label = Label.new()
	bldbg_lbl.text = "ANIMATED BUILDER BACKGROUND"
	bldbg_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(bldbg_lbl, UITheme.WHITE_SOFT, 14, false)
	bldbg_row.add_child(bldbg_lbl)

	_builder_bg_toggle = Button.new()
	_builder_bg_toggle.toggle_mode = true
	_style_toggle(_builder_bg_toggle, true)
	bldbg_row.add_child(_builder_bg_toggle)
	_builder_bg_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_builder_bg_toggle, pressed)
			_save_settings()
	)

	var bldbg_hint: Label = Label.new()
	bldbg_hint.text = "Animated orbs behind the journey builder canvas. Turn off for a plain black background (less motion, lighter on the GPU). Applies next time the builder opens."
	bldbg_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(bldbg_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_place_switch_hint(bldbg_row, _builder_section, bldbg_hint)

	_add_accessibility_toggle(
		display_section,
		"HARDWARE VIDEO DECODING",
		SettingsService.get_hardware_video_decoding(),
		SettingsService.set_hardware_video_decoding,
		(
			"Decodes video on your graphics chip, which keeps large videos (4K, 60 fps) smooth on laptops and "
			+ "lighter on the processor. If the graphics chip can't play a video, it switches to the processor by "
			+ "itself. Turn this off only if videos show glitches or won't play. Applies from the next video."
		)
	)
	if OS.get_name() == "Windows":
		_add_renderer_row(display_section)
	_add_accessibility_toggle(
		display_section,
		"COVER ON THE MAIN MENU",
		SettingsService.get_menu_cover_shown(),
		SettingsService.set_menu_cover_shown,
		(
			"Shows the cover of the journey you last played behind the main menu. Turn this off to keep the "
			+ "main menu plain. Applies the next time the main menu opens."
		)
	)
	_add_accessibility_toggle(
		display_section,
		"MENU MOTION",
		SettingsService.get_menu_motion_enabled(),
		SettingsService.set_menu_motion_enabled,
		(
			"The main menu's backdrop moves slowly: it drifts, soft lights wander over it and specks of light "
			+ "rise. Turn this off for a still menu. Applies the next time the main menu opens."
		)
	)

	# ── Update Check row (code-generated, appended to DisplaySection) ─────────
	_updates_section = _make_section("UPDATES")
	var upd_row: HBoxContainer = HBoxContainer.new()
	upd_row.add_theme_constant_override("separation", 16)
	_updates_section.add_child(upd_row)

	var upd_lbl: Label = Label.new()
	upd_lbl.text = "CHECK FOR UPDATES ON LAUNCH"
	upd_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(upd_lbl, UITheme.WHITE_SOFT, 14, false)
	upd_row.add_child(upd_lbl)

	_update_check_toggle = Button.new()
	_update_check_toggle.toggle_mode = true
	_style_toggle(_update_check_toggle, false)
	upd_row.add_child(_update_check_toggle)
	_update_check_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_update_check_toggle, pressed)
			_save_settings()
	)

	var upd_hint: Label = Label.new()
	upd_hint.text = "Pings GitHub once per launch for a newer build and shows a banner. Off = no network call."
	upd_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(upd_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_place_switch_hint(upd_row, _updates_section, upd_hint)

	for label_path in [
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/OutputSection/OutputModeRow/OutputModeLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/FullscreenRow/FsLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/ResolutionRow/ResLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/AddressRow/AddressLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/DeviceRow/DeviceLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialPortRow/SerialPortLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialBaudRow/SerialBaudLabel",
	]:
		(get_node(label_path) as Label).custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	# The ON/OFF toggles and the dropdown made in the scene sit in the same column as every other control,
	# not pushed far right by a label that fills the row.
	for label_path in [
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/FullscreenRow/FsLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/ResolutionRow/ResLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/AutoConnectRow/AutoConnectLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialAutoRow/SerialAutoLabel",
	]:
		var row_label: Label = get_node_or_null(label_path) as Label
		if row_label != null:
			row_label.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
			row_label.size_flags_horizontal = Control.SIZE_FILL

	_res_dropdown.custom_minimum_size = Vector2(220, 0)
	_device_dropdown.custom_minimum_size = Vector2(220, 0)
	_serial_port_dropdown.custom_minimum_size = Vector2(180, 0)

	# ── STROKE, MULTI-AXIS and VIBRATION (built entirely in code) ──────────────
	# Once one "T-CODE DEVICE" section, though most of it reaches every device; split by what each
	# setting shapes, and each hint says which devices it reaches.
	var range_section: VBoxContainer = _make_section("STROKE")
	_range_section = range_section
	var multi_axis_section: VBoxContainer = _make_section("MULTI-AXIS")
	_multi_axis_section = multi_axis_section
	var vibration_section: VBoxContainer = _make_section("VIBRATION")
	_vibration_section = vibration_section

	var range_row: HBoxContainer = HBoxContainer.new()
	range_row.add_theme_constant_override("separation", 16)
	range_section.add_child(range_row)

	var range_lbl: Label = Label.new()
	range_lbl.text = "Stroke Range"
	range_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(range_lbl, UITheme.WHITE_SOFT, 14, false)
	range_row.add_child(range_lbl)

	# Slider + value labels stacked vertically
	var slider_col: VBoxContainer = VBoxContainer.new()
	slider_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_col.add_theme_constant_override("separation", 4)
	range_row.add_child(slider_col)

	_range_slider = RangeSlider.new()
	_range_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_col.add_child(_range_slider)

	# Push live into the player and auto-save whenever a handle is moved.
	_range_slider.range_changed.connect(
		func(lo: float, hi: float) -> void:
			FunscriptPlayer.SetRangeClamp(roundi(lo), roundi(hi))
			# Handy-direct maps the range to the device slider zone (debounced).
			if SettingsService.get_stroke_target() == DeviceRouting.HANDY_TARGET:
				HandyService.set_slider_debounced(roundi(lo), roundi(hi))
			_save_settings()
			# The Autoblow has the range baked into its script, so a change re-sends it once the drag settles.
			if SettingsService.get_stroke_target() == DeviceRouting.AUTOBLOW_TARGET:
				AutoblowService.range_changed()
	)

	# Hint beneath the slider
	var hint: Label = Label.new()
	hint.text = "Hard-clamps the stroke to this range. Reaches every stroker: serial, Intiface and the Handy."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	range_section.add_child(hint)

	# ── Your device (declared axis profile) ─────────────────────────────────
	# Which motion axes the player owns, picked by the name on the box. It decides what the game offers
	# (multi-axis curses and items, Auto Twist) and never what is sent — see DeviceProfile.
	_device_profile_row = HBoxContainer.new()
	_device_profile_row.add_theme_constant_override("separation", 16)
	multi_axis_section.add_child(_device_profile_row)

	var profile_lbl: Label = Label.new()
	profile_lbl.text = "Your device"
	profile_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(profile_lbl, UITheme.WHITE_SOFT, 14, false)
	_device_profile_row.add_child(profile_lbl)

	_device_profile_dd = OptionButton.new()
	for preset: Dictionary in DeviceProfile.PRESETS:
		_device_profile_dd.add_item(str(preset["name"]))
	UITheme.style_option_button(_device_profile_dd)
	_device_profile_row.add_child(_device_profile_dd)
	_device_profile_dd.item_selected.connect(func(_i: int) -> void: _on_device_profile_selected())

	var profile_hint: Label = Label.new()
	profile_hint.text = (
		"The device you own. Decides which multi-axis curses and items can turn up and whether Auto "
		+ "Twist is offered, so you never get one you can't feel. It doesn't change what is sent."
	)
	profile_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(profile_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	multi_axis_section.add_child(profile_hint)

	_device_profile_note = Label.new()
	_device_profile_note.text = (
		"Counting as Stroke only: the stroke isn't set to a serial device, and only serial carries the "
		+ "other axes. Make Serial the stroker under Device Routing to use it."
	)
	_device_profile_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(_device_profile_note, UITheme.AMBER, 11, false)
	_device_profile_note.visible = false
	multi_axis_section.add_child(_device_profile_note)

	# ── Secondary-axis ranges (one per positional T-code axis) ────────────────
	# L1/L2/R0/R1/R2 → surge/sway/twist/roll/pitch. Each axis has its own travel
	# window, independent of the stroke range. These are bipolar (home to centre
	# 50), so a symmetric range narrows the swing around centre. Only axes with a
	# loaded script on a multi-axis device actually move (OSR2: roll + pitch; SR6: all).
	var axis_hint: Label = Label.new()
	axis_hint.text = "Per-axis range for multi-axis devices (OSR2, SR6), serial only. The stroke uses STROKE RANGE under STROKE."
	axis_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(axis_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	multi_axis_section.add_child(axis_hint)
	_axis_ranges_hint = axis_hint

	for axis_def: Array in SECONDARY_AXES:
		var axis_id: String = axis_def[0]
		var axis_name: String = axis_def[1]

		var ax_row: HBoxContainer = HBoxContainer.new()
		ax_row.add_theme_constant_override("separation", 16)
		multi_axis_section.add_child(ax_row)
		_axis_range_rows[axis_id] = ax_row

		var ax_lbl: Label = Label.new()
		ax_lbl.text = "%s (%s)" % [axis_name, axis_id]
		ax_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
		_style_label(ax_lbl, UITheme.WHITE_SOFT, 14, false)
		ax_row.add_child(ax_lbl)

		var ax_col: VBoxContainer = VBoxContainer.new()
		ax_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ax_col.add_theme_constant_override("separation", 4)
		ax_row.add_child(ax_col)

		var ax_slider: RangeSlider = RangeSlider.new()
		ax_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ax_col.add_child(ax_slider)
		_axis_range_sliders[axis_id] = ax_slider

		# Live-push this axis's window and autosave on drag (mirrors Stroke Range).
		ax_slider.range_changed.connect(
			func(lo: float, hi: float) -> void:
				FunscriptPlayer.SetAxisRangeClamp(axis_id, roundi(lo), roundi(hi))
				_save_settings()
		)

	# ── Auto Twist (synthesised R0 for stroke-only content) ──────────────────
	# Beside the per-axis ranges because it is one: it only ever drives R0, through R0's window above.
	var twist_row: HBoxContainer = HBoxContainer.new()
	twist_row.add_theme_constant_override("separation", 16)
	multi_axis_section.add_child(twist_row)
	_auto_twist_row = twist_row

	var twist_lbl: Label = Label.new()
	twist_lbl.text = "Auto Twist (R0)"
	twist_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(twist_lbl, UITheme.WHITE_SOFT, 14, false)
	twist_row.add_child(twist_lbl)

	_auto_twist_dd = OptionButton.new()
	_auto_twist_dd.custom_minimum_size = Vector2(160, 0)  # room for "Medium" / "Strong" untruncated
	for step_name: String in SettingsService.AUTO_TWIST_STEPS:
		_auto_twist_dd.add_item(step_name)
	UITheme.style_option_button(_auto_twist_dd)
	twist_row.add_child(_auto_twist_dd)
	_auto_twist_dd.item_selected.connect(func(_i: int) -> void: _save_settings())

	var twist_hint: Label = Label.new()
	twist_hint.text = (
		"Twists with the stroke on content that has no twist script of its own — for a serial device "
		+ "with a twist axis (SR6, or an OSR2 with the twist add-on). A scripted twist always plays "
		+ "instead. Scaled by the Twist range above, so a narrow window makes even Strong subtle."
	)
	twist_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(twist_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	multi_axis_section.add_child(twist_hint)
	_auto_twist_hint = twist_hint

	_auto_twist_note = Label.new()
	_auto_twist_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(_auto_twist_note, UITheme.AMBER, 11, false)
	_auto_twist_note.visible = false
	multi_axis_section.add_child(_auto_twist_note)

	# ── Home Position row ────────────────────────────────────────────────────
	var home_row: HBoxContainer = HBoxContainer.new()
	home_row.add_theme_constant_override("separation", 16)
	range_section.add_child(home_row)

	var home_lbl: Label = Label.new()
	home_lbl.text = "Home Position"
	home_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(home_lbl, UITheme.WHITE_SOFT, 14, false)
	home_row.add_child(home_lbl)

	var home_slider_col: VBoxContainer = VBoxContainer.new()
	home_slider_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_slider_col.add_theme_constant_override("separation", 4)
	home_row.add_child(home_slider_col)

	_home_slider = HSlider.new()
	_home_slider.min_value = 0
	_home_slider.max_value = 100
	_home_slider.step = 1
	_home_slider.value = 50
	_home_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(_home_slider)
	home_slider_col.add_child(_home_slider)

	_home_value_lbl = Label.new()
	_home_value_lbl.text = "50"
	_style_label(_home_value_lbl, UITheme.PURPLE_TEXT, 11, true)
	home_slider_col.add_child(_home_value_lbl)

	_home_slider.value_changed.connect(
		func(v: float) -> void:
			_home_value_lbl.text = str(roundi(v))
			_save_settings()
	)

	# ── Home Ease row ────────────────────────────────────────────────────────
	var home_ease_row: HBoxContainer = HBoxContainer.new()
	home_ease_row.add_theme_constant_override("separation", 16)
	range_section.add_child(home_ease_row)

	var home_ease_lbl: Label = Label.new()
	home_ease_lbl.text = "Home ease"
	home_ease_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(home_ease_lbl, UITheme.WHITE_SOFT, 14, false)
	home_ease_row.add_child(home_ease_lbl)

	var home_ease_col: VBoxContainer = VBoxContainer.new()
	home_ease_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_ease_col.add_theme_constant_override("separation", 4)
	home_ease_row.add_child(home_ease_col)

	_home_ease_slider = HSlider.new()
	_home_ease_slider.min_value = HOME_EASE_MIN_MS
	_home_ease_slider.max_value = HOME_EASE_MAX_MS
	_home_ease_slider.step = 100
	_home_ease_slider.value = 2000
	_home_ease_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(_home_ease_slider)
	home_ease_col.add_child(_home_ease_slider)

	_home_ease_value_lbl = Label.new()
	_home_ease_value_lbl.text = "2000 ms"
	_style_label(_home_ease_value_lbl, UITheme.PURPLE_TEXT, 11, true)
	home_ease_col.add_child(_home_ease_value_lbl)

	_home_ease_slider.value_changed.connect(
		func(v: float) -> void:
			_home_ease_value_lbl.text = "%d ms" % roundi(v)
			_save_settings()
	)

	var home_hint: Label = Label.new()
	home_hint.text = "Where the stroke rests when playback pauses or stops, and how long it takes to get there. Other axes always return to centre."
	home_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(home_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	range_section.add_child(home_hint)

	# ── Vibration Intensity row ──────────────────────────────────────────────
	var vibe_row: HBoxContainer = HBoxContainer.new()
	vibe_row.add_theme_constant_override("separation", 16)
	vibration_section.add_child(vibe_row)

	var vibe_lbl: Label = Label.new()
	vibe_lbl.text = "Vibration Intensity"
	vibe_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(vibe_lbl, UITheme.WHITE_SOFT, 14, false)
	vibe_row.add_child(vibe_lbl)

	var vibe_col: VBoxContainer = VBoxContainer.new()
	vibe_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vibe_col.add_theme_constant_override("separation", 4)
	vibe_row.add_child(vibe_col)

	_vibe_slider = HSlider.new()
	_vibe_slider.min_value = 0
	_vibe_slider.max_value = 100
	_vibe_slider.step = 1
	_vibe_slider.value = 100
	_vibe_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(_vibe_slider)
	vibe_col.add_child(_vibe_slider)

	_vibe_value_lbl = Label.new()
	_vibe_value_lbl.text = "100%"
	_style_label(_vibe_value_lbl, UITheme.PURPLE_TEXT, 11, true)
	vibe_col.add_child(_vibe_value_lbl)

	_vibe_slider.value_changed.connect(
		func(v: float) -> void:
			_vibe_value_lbl.text = "%d%%" % roundi(v)
			_save_settings()
	)

	var vibe_hint: Label = Label.new()
	vibe_hint.text = "Scales output strength for vibrators connected through Intiface. No effect on strokers."
	vibe_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(vibe_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	vibration_section.add_child(vibe_hint)

	# ── Max Stroke Speed row ─────────────────────────────────────────────────
	var speed_row: HBoxContainer = HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 16)
	range_section.add_child(speed_row)

	var speed_lbl: Label = Label.new()
	speed_lbl.text = "Max Stroke Speed"
	speed_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(speed_lbl, UITheme.WHITE_SOFT, 14, false)
	speed_row.add_child(speed_lbl)

	var speed_col: VBoxContainer = VBoxContainer.new()
	speed_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_col.add_theme_constant_override("separation", 4)
	speed_row.add_child(speed_col)

	_max_speed_slider = HSlider.new()
	_max_speed_slider.min_value = 0
	_max_speed_slider.max_value = 1000
	_max_speed_slider.step = 25
	_max_speed_slider.value = 0
	_max_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(_max_speed_slider)
	speed_col.add_child(_max_speed_slider)

	_max_speed_value_lbl = Label.new()
	_max_speed_value_lbl.text = "Off"
	_style_label(_max_speed_value_lbl, UITheme.PURPLE_TEXT, 11, true)
	speed_col.add_child(_max_speed_value_lbl)

	_max_speed_slider.value_changed.connect(
		func(v: float) -> void:
			_max_speed_value_lbl.text = _max_speed_text(roundi(v))
			_save_settings()
	)

	var speed_hint: Label = Label.new()
	speed_hint.text = "Caps how fast strokers move: faster strokes are slowed to this limit. Measured in units per second, where a stroke runs 0–100 units from end to end, so 200 units/s is one full stroke down and back up each second. Off = unlimited."
	speed_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(speed_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	range_section.add_child(speed_hint)

	# ── Storyboard Filler section (built entirely in code) ────────────────────
	var filler_section: VBoxContainer = VBoxContainer.new()
	filler_section.add_theme_constant_override("separation", 12)
	_content_vbox.add_child(filler_section)
	_filler_section = filler_section

	_build_routing_section()
	_build_handy_section()
	if AutoblowService.available():
		_build_autoblow_section()
	_build_restim_section()
	_build_restim_axes_section()
	_build_my_devices_sections()

	var filler_header: Label = Label.new()
	filler_header.text = "STORYBOARD FILLER"
	_style_label(filler_header, UITheme.PURPLE_BRIGHT, 13, true)
	filler_section.add_child(filler_header)

	var filler_divider: HSeparator = HSeparator.new()
	filler_divider.add_theme_stylebox_override("separator", _make_separator_style())
	filler_section.add_child(filler_divider)

	# Enable row
	var filler_enable_row: HBoxContainer = HBoxContainer.new()
	filler_enable_row.add_theme_constant_override("separation", 16)
	filler_section.add_child(filler_enable_row)

	var filler_enable_lbl: Label = Label.new()
	filler_enable_lbl.text = "Enable Filler"
	filler_enable_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(filler_enable_lbl, UITheme.WHITE_SOFT, 14, false)
	filler_enable_row.add_child(filler_enable_lbl)

	_filler_toggle = Button.new()
	_filler_toggle.toggle_mode = true
	_style_toggle(_filler_toggle, false)
	filler_enable_row.add_child(_filler_toggle)

	# Journeys may set the filler's range and tempo for one of their storyboards, which is the point
	# of the authored version — but a player who wants nothing deciding for their device gets one
	# switch that refuses all of it, and their own settings above decide instead.
	var allow_row: HBoxContainer = HBoxContainer.new()
	allow_row.add_theme_constant_override("separation", 16)
	filler_section.add_child(allow_row)

	var allow_lbl: Label = Label.new()
	allow_lbl.text = "Let Journeys Set It"
	allow_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(allow_lbl, UITheme.WHITE_SOFT, 14, false)
	allow_row.add_child(allow_lbl)

	_allow_journey_filler_toggle = Button.new()
	_allow_journey_filler_toggle.toggle_mode = true
	_style_toggle(_allow_journey_filler_toggle, true)
	allow_row.add_child(_allow_journey_filler_toggle)

	var allow_hint: Label = Label.new()
	allow_hint.text = "a scene may use its own range + speed"
	_style_label(allow_hint, UITheme.TEXT_HINT, 12, false)
	allow_row.add_child(allow_hint)

	# Speed row
	var filler_speed_row: HBoxContainer = HBoxContainer.new()
	filler_speed_row.add_theme_constant_override("separation", 16)
	filler_section.add_child(filler_speed_row)

	var filler_speed_lbl: Label = Label.new()
	filler_speed_lbl.text = "Stroke Speed (ms)"
	filler_speed_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(filler_speed_lbl, UITheme.WHITE_SOFT, 14, false)
	filler_speed_row.add_child(filler_speed_lbl)

	_filler_speed_input = LineEdit.new()
	_filler_speed_input.text = "2000"
	_filler_speed_input.custom_minimum_size = Vector2(100, 0)
	_filler_speed_input.placeholder_text = "2000"
	_style_line_edit(_filler_speed_input)
	filler_speed_row.add_child(_filler_speed_input)

	var filler_speed_hint: Label = Label.new()
	filler_speed_hint.text = "ms per half-stroke"
	_style_label(filler_speed_hint, UITheme.TEXT_HINT, 12, false)
	filler_speed_row.add_child(filler_speed_hint)

	# Range row
	var filler_range_row: HBoxContainer = HBoxContainer.new()
	filler_range_row.add_theme_constant_override("separation", 16)
	filler_section.add_child(filler_range_row)

	var filler_range_lbl: Label = Label.new()
	filler_range_lbl.text = "Stroke Range"
	filler_range_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(filler_range_lbl, UITheme.WHITE_SOFT, 14, false)
	filler_range_row.add_child(filler_range_lbl)

	var filler_slider_col: VBoxContainer = VBoxContainer.new()
	filler_slider_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filler_slider_col.add_theme_constant_override("separation", 4)
	filler_range_row.add_child(filler_slider_col)

	_filler_range_slider = RangeSlider.new()
	_filler_range_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filler_slider_col.add_child(_filler_range_slider)

	_filler_range_slider.range_changed.connect(
		func(lo: float, hi: float) -> void:
			# Apply live so an active storyboard's filler picks up the new range
			# immediately, not just on the next storyboard.
			DeviceFiller.set_params(roundi(lo), roundi(hi), _filler_speed_input.text.to_int())
			_save_settings()
	)
	_filler_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_filler_toggle, pressed)
			_save_settings()
	)
	_allow_journey_filler_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_allow_journey_filler_toggle, pressed)
			_save_settings()
	)
	_filler_speed_input.text_changed.connect(
		func(_t: String) -> void:
			# Same live-apply for half-cycle changes.
			DeviceFiller.set_params(
				roundi(_filler_range_slider.lo),
				roundi(_filler_range_slider.hi),
				_filler_speed_input.text.to_int()
			)
			_save_settings()
	)

	var filler_hint: Label = Label.new()
	filler_hint.text = "Keeps the device active during storyboard scenes with a repeating alternating stroke. Stays inside STROKE RANGE. A scene that sets its own range and speed uses those instead, unless you switch that off."
	filler_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(filler_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	filler_section.add_child(filler_hint)

	# ── Journey storage location row (inserted into JourneysSection) ──────────
	_build_journey_location_row()

	# ── Transcoding section (built entirely in code) ─────────────────────────
	_build_transcode_section()
	_build_about_heading()
	_build_support_section()
	_build_links_section()

	# ── Credits section ───────────────────────────────────────────────────────
	var credits_section: VBoxContainer = VBoxContainer.new()
	credits_section.add_theme_constant_override("separation", 12)
	_content_vbox.add_child(credits_section)
	_credits_section = credits_section

	var credits_header: Label = Label.new()
	credits_header.text = "CREDITS"
	_style_label(credits_header, UITheme.PURPLE_BRIGHT, 13, true)
	credits_section.add_child(credits_header)

	var credits_divider: HSeparator = HSeparator.new()
	credits_divider.add_theme_stylebox_override("separator", _make_separator_style())
	credits_section.add_child(credits_divider)

	var credits_music_lbl: Label = Label.new()
	credits_music_lbl.text = "Music by Karl Casey @ White Bat Audio"
	_style_label(credits_music_lbl, UITheme.WHITE_SOFT, 13, false)
	credits_section.add_child(credits_music_lbl)

	# ── Tab bar — groups all sections above into navigable categories ─────────
	_build_tabs()


# ---------------------------------------------------------------------------
# Sections
# ---------------------------------------------------------------------------


# A titled section (header + divider) added to the content column. Where it sits among the others is
# _order_sections' job, so a section can be made wherever its rows are built.
func _make_section(title: String) -> VBoxContainer:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 12)
	_content_vbox.add_child(section)
	var header: Label = Label.new()
	header.text = title
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)
	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)
	return section


# Each tab's sections, top to bottom.
func _tab_pages() -> Array:
	var vbox: String = "ContentPanel/ContentScroll/MarginWrapper/ContentVBox/"
	return [
		# GENERAL
		[
			get_node(vbox + "JourneysSection"),
			get_node(vbox + "AudioSection"),
			get_node(vbox + "DisplaySection"),
			_hud_section,
			_language_section,
			_accessibility_section,
			_builder_section,
			_transcode_section,
		],
		# CONNECTION (the family sections may sit inside OTHER DEVICES; see _apply_device_families)
		[
			_my_devices_section,
			_intiface_section,
			_serial_section,
			_handy_section,
			_autoblow_section,
			_restim_section,
			_other_devices_section,
		],
		# DEVICES
		[
			_routing_section,
			_multi_axis_section,
			_range_section,
			_vibration_section,
			_oscillate_section,
			_restim_axes_section,
			_filler_section,
		],
		# TIMING
		[_timing_section],
		# ABOUT
		[_about_heading, _updates_section, _support_section, _links_section, _credits_section],
	]


# MAX STROKE SPEED's readout: Off, or the cap in units per second.
func _max_speed_text(units_per_second: int) -> String:
	return "Off" if units_per_second <= 0 else "%d units/s" % units_per_second


# Puts the sections in tab order in the content column, so each tab reads top to bottom as listed in
# _tab_pages however the build order went.
func _order_sections() -> void:
	for page: Array in _tab_pages():
		for section: Control in page:
			if section != null:
				_content_vbox.move_child(section, -1)


# ---------------------------------------------------------------------------
# Accessibility
# ---------------------------------------------------------------------------


# The ACCESSIBILITY section, placed right after `display_section`, with the colour mode and its live
# preview. The caller adds the text-size and sensory rows below. See COLOUR_MODES_DESIGN.md.
func _build_accessibility_section(display_section: VBoxContainer) -> VBoxContainer:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	var parent: Node = display_section.get_parent()
	parent.add_child(section)
	parent.move_child(section, display_section.get_index() + 1)
	_accessibility_section = section

	var header: Label = Label.new()
	header.text = "ACCESSIBILITY"
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)

	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	section.add_child(row)

	var label: Label = Label.new()
	label.text = "COLOUR MODE"
	label.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(label, UITheme.WHITE_SOFT, 14, false)
	row.add_child(label)

	var dropdown: OptionButton = OptionButton.new()
	for mode: String in UITheme.COLOUR_MODES:
		dropdown.add_item(str(UITheme.COLOUR_MODE_NAMES[mode]))
	dropdown.selected = maxi(0, UITheme.COLOUR_MODES.find(SettingsService.get_colour_mode()))
	dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_option_button(dropdown)
	dropdown.item_selected.connect(_on_colour_mode_selected)
	row.add_child(dropdown)

	var hint: Label = Label.new()
	hint.text = (
		"Red-green and blue-yellow safe swap the colours that carry meaning (worked or failed, curse "
		+ "or boon, how intense) for ones that stay apart with that kind of colour blindness. High "
		+ "contrast is for low vision: whiter text, brighter edges, less glow. The preview changes at "
		+ "once; each screen takes the new colours as it opens."
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(hint)

	section.add_child(ColourModePreview.new())

	_add_accessibility_toggle(
		section,
		"REDUCE FLASHING",
		SettingsService.get_reduce_flashing(),
		SettingsService.set_reduce_flashing,
		(
			"Slows the Flicker effect to under three dark flashes a second and makes them lighter, and "
			+ "fades in boss cues that would otherwise snap onto the screen. For players sensitive to "
			+ "flashing light. Applies from the next effect or cue."
		)
	)
	_add_accessibility_toggle(
		section,
		"JOURNEY STYLES",
		SettingsService.get_journey_styles(),
		SettingsService.set_journey_styles,
		(
			"A journey can bring its own colours, panel shapes, effects and sounds. Turn this off and every "
			+ "journey looks and sounds as the app does. Your colour mode above always wins over a "
			+ "journey's colours, on or off. Applies from the next screen."
		)
	)
	_add_accessibility_toggle(
		section,
		"STORY TEXT IN JOURNEY FONTS",
		SettingsService.get_story_fonts(),
		SettingsService.set_story_fonts,
		(
			"A journey can show its story text in a typeface of its own. Turn this off and story text is "
			+ "always in the app's font, while the rest of the journey's style stays. Applies from the next "
			+ "screen."
		)
	)
	_add_accessibility_toggle(
		section,
		"MINI-GAME ASSIST",
		SettingsService.get_minigame_assist(),
		SettingsService.set_minigame_assist,
		(
			"Quick-Time Events get slower rings and a wider hit window, and timed Safe-Crackers get more "
			+ "time: half as much again. A run that plays a mini-game with this on is marked ASSISTED on "
			+ "its end screen and in its high scores. Applies from the next game."
		)
	)
	return section


# RENDERER — Direct3D 12 or Vulkan, Windows only. Godot chooses its renderer at launch, so the hint says which one
# is running now and that a change applies after a restart.
func _add_renderer_row(section: VBoxContainer) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	section.add_child(row)

	var label: Label = Label.new()
	label.text = "RENDERER"
	label.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(label, UITheme.WHITE_SOFT, 14, false)
	row.add_child(label)

	var dropdown: OptionButton = OptionButton.new()
	for renderer: String in SettingsService.RENDERERS:
		dropdown.add_item(str(SettingsService.RENDERER_NAMES[renderer]))
	dropdown.selected = SettingsService.RENDERERS.find(SettingsService.get_renderer())
	dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_option_button(dropdown)
	dropdown.item_selected.connect(
		func(index: int) -> void: SettingsService.set_renderer(SettingsService.RENDERERS[index])
	)
	row.add_child(dropdown)

	var running: String = SettingsService.running_renderer()
	var hint: Label = Label.new()
	hint.text = (
		"How the game draws to the screen. Try Vulkan if the picture looks grainy or grey, or if menus or "
		+ "video stutter; switch back if Vulkan gives trouble. Applies after you restart the game. Running now: "
		+ str(SettingsService.RENDERER_NAMES.get(running, running))
		+ "."
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(hint)


func _on_colour_mode_selected(index: int) -> void:
	var mode: String = UITheme.COLOUR_MODES[index]
	SettingsService.set_colour_mode(mode)
	SettingsService.save()
	UITheme.set_colour_mode(mode)


# UI LANGUAGE — dropdown over the translations bundled with the app. Lives on the GENERAL tab,
# directly under Display. Godot re-translates plain text at once, but tooltips and formatted text were translated
# when their screen was built, so _on_language_selected rebuilds this screen. Other screens build afresh when opened.
func _build_language_section(display_section: VBoxContainer) -> VBoxContainer:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	var parent: Node = display_section.get_parent()
	parent.add_child(section)
	parent.move_child(section, display_section.get_index() + 1)
	_language_section = section

	var header: Label = Label.new()
	header.text = "LANGUAGE"
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)

	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	section.add_child(row)

	var label: Label = Label.new()
	label.text = "UI LANGUAGE"
	label.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(label, UITheme.WHITE_SOFT, 14, false)
	row.add_child(label)

	var dropdown: OptionButton = OptionButton.new()
	for language: String in SettingsService.LANGUAGES:
		dropdown.add_item(str(SettingsService.LANGUAGE_NAMES[language]))
	dropdown.selected = maxi(0, SettingsService.LANGUAGES.find(SettingsService.get_language()))
	dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_option_button(dropdown)
	dropdown.item_selected.connect(_on_language_selected)
	row.add_child(dropdown)

	var hint: Label = Label.new()
	hint.text = (
		"Switches the whole interface at once — menus, the builder, tooltips and in-game text. "
		+ "Names, tags and writing inside your journeys always show as you authored them."
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(hint)
	return section


func _on_language_selected(index: int) -> void:
	var language: String = SettingsService.LANGUAGES[index]
	SettingsService.set_language(language)
	SettingsService.save()
	# "auto" returns to Godot's boot behaviour — the OS locale, standardized the same way —
	# while a specific id pins that translation.
	TranslationServer.set_locale(
		(
			TranslationServer.standardize_locale(OS.get_locale())
			if language == SettingsService.LANGUAGE_AUTO
			else language
		)
	)
	UITheme.install_glyph_fallbacks()
	# Opened from a round, this is an overlay on the run, which a rebuild would throw away. There, the text
	# already built catches up as each screen next opens.
	if get_tree().current_scene == self:
		Transition.change_scene("res://scenes/options/Options.tscn")


# ---------------------------------------------------------------------------
# Tabs
# ---------------------------------------------------------------------------


# Builds the category tabs, down the left side of the panel, and shows the first one. Switching tabs
# toggles the visibility of each section rather than reparenting (the rest of this file addresses
# sections by absolute node path, which reparenting would break).
func _build_tabs() -> void:
	_tab_bar = SideTabs.new()
	_tab_bar.offset_left = PAGE_MARGIN
	_tab_bar.offset_right = PAGE_MARGIN + SIDE_TABS_WIDTH
	_tab_bar.offset_top = TOP_BAR_HEIGHT + PANEL_PAD_V
	add_child(_tab_bar)
	for tab_name: String in TAB_NAMES:
		_tab_bar.add_tab(tab_name)

	# A caller sending the player somewhere specific (the first-run device prompt → CONNECTION) names the
	# tab before adding the screen; anything else, or an unknown name, opens on the first tab as before.
	var first_tab: int = maxi(0, TAB_NAMES.find(initial_tab))
	_tab_bar.current_tab = first_tab
	_tab_bar.tab_changed.connect(_on_tab_changed)
	_on_tab_changed(first_tab)


# Holds the settings to a width a row still reads across, however wide the panel is.
func _keep_content_readable() -> void:
	var spare: float = _content_panel.size.x - 2.0 * PANEL_PAD_X - CONTENT_MAX_WIDTH
	($ContentPanel/ContentScroll/MarginWrapper as MarginContainer).add_theme_constant_override(
		"margin_right", maxi(CONTENT_RIGHT_MARGIN, roundi(spare))
	)


# Shows the sections that belong to tab `idx` and hides all others.
func _on_tab_changed(idx: int) -> void:
	_show_sections_of_tab(idx)
	# Reset the scroll so each tab opens at its top.
	($ContentPanel/ContentScroll as ScrollContainer).scroll_vertical = 0


# Shows the sections that belong to tab `idx` (less any MY DEVICES leaves out) and hides all others. No
# scroll reset, so a tick can call it without moving the page.
func _show_sections_of_tab(idx: int) -> void:
	var pages: Array = _tab_pages()
	for page_idx: int in pages.size():
		var on_this_tab: bool = page_idx == idx
		for section: Control in pages[page_idx]:
			if section != null:
				section.visible = on_this_tab and _section_wanted(section)


# Whether MY DEVICES keeps `section` on its tab: a DEVICES section of a family not shown is left out, and
# OTHER DEVICES only appears with something folded inside it. A CONNECTION section of a family not shown
# stays visible: it is inside OTHER DEVICES, whose toggle opens and closes it.
func _section_wanted(section: Control) -> bool:
	if section == _other_devices_section:
		return _other_devices_body != null and _other_devices_body.get_child_count() > 0
	var family: String = _devices_tab_family(section)
	return family == "" or bool(_shown_families.get(family, true))


# The family a DEVICES-tab section belongs to, or "" for one every device uses (STROKE, DEVICE ROUTING,
# STORYBOARD FILLER).
func _devices_tab_family(section: Control) -> String:
	if section == _multi_axis_section:
		return MyDevices.SERIAL  # the per-axis ranges and Auto Twist reach a serial device only
	if section == _vibration_section or section == _oscillate_section:
		return MyDevices.INTIFACE  # vibrators and oscillating devices come through Intiface
	if section == _restim_axes_section:
		return MyDevices.RESTIM
	return ""


# ---------------------------------------------------------------------------
# Theme
# ---------------------------------------------------------------------------


func _apply_theme() -> void:
	_bg.color = UITheme.BG
	theme = UITheme.scroll_bar_theme()

	UITheme.style_heading(_title_lbl, 20)
	_title_lbl.uppercase = true
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

	UITheme.style_button_quiet(_back_btn)
	_style_button(_open_folder_btn, UITheme.PURPLE_MID)
	_style_connect_button(_connect_btn, false)
	_scan_btn.text = "SCAN"
	_style_device_button(_scan_btn, UITheme.PURPLE_BRIGHT)

	_style_panel()

	for header_path in [
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/JourneysSection/JourneysHeader",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/OutputSection/OutputHeader",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection/AudioHeader",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/DisplayHeader",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/IntifaceHeader",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialHeader",
	]:
		_style_label(get_node(header_path), UITheme.PURPLE_BRIGHT, 13, true)

	var sep_style: StyleBoxFlat = _make_separator_style()
	for sep_path in [
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/JourneysSection/JourneysDivider",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/OutputSection/OutputDivider",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection/AudioDivider",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/DisplayDivider",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/IntifaceDivider",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialDivider",
	]:
		(get_node(sep_path) as HSeparator).add_theme_stylebox_override("separator", sep_style)

	for row_label_path in [
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/OutputSection/OutputModeRow/OutputModeLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/AudioSection/MasterRow/MasterLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/FullscreenRow/FsLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection/ResolutionRow/ResLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/AddressRow/AddressLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/AutoConnectRow/AutoConnectLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/IntifaceSection/DeviceRow/DeviceLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialPortRow/SerialPortLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialBaudRow/SerialBaudLabel",
		"ContentPanel/ContentScroll/MarginWrapper/ContentVBox/SerialSection/SerialAutoRow/SerialAutoLabel",
	]:
		_style_label(get_node(row_label_path), UITheme.WHITE_SOFT, 14, false)

	_style_label(_master_value, UITheme.PURPLE_BRIGHT, 14, false)
	_style_label(_status_lbl, UITheme.TEXT_HINT, 13, false)
	_style_label(_serial_status_lbl, UITheme.TEXT_HINT, 13, false)

	_style_slider(_master_slider)
	_style_option_button(_res_dropdown)
	_style_option_button(_device_dropdown)
	_style_option_button(_serial_port_dropdown)
	_style_line_edit(_address_input)
	_style_line_edit(_serial_baud_input)
	_style_toggle(_fs_toggle, false)
	_style_toggle(_auto_toggle, false)
	_style_toggle(_serial_auto_toggle, false)
	_style_button(_serial_refresh_btn, UITheme.PURPLE_MID)
	_style_connect_button(_serial_connect_btn, false)
	_serial_test_btn.text = "TEST"
	_style_device_button(_serial_test_btn, UITheme.PURPLE_BRIGHT)


func _style_panel() -> void:
	var box: StyleBoxFlat = UITheme.panel_box()
	box.content_margin_left = PANEL_PAD_X
	box.content_margin_right = PANEL_PAD_X
	box.content_margin_top = 28
	box.content_margin_bottom = 28
	_content_panel.add_theme_stylebox_override("panel", box)


func _make_separator_style() -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.SEPARATOR
	return s


# Thin delegates to UITheme — the canonical styling lives there. Args preserve this screen's padding.
# A row's label (white, 14px) is always ALL CAPS, so every row reads the same whatever its source text.
func _style_label(label: Label, color: Color, size: int, uppercase: bool = false) -> void:
	var is_row_label: bool = size == ROW_LABEL_SIZE and color == UITheme.WHITE_SOFT
	UITheme.style_label(label, color, size, uppercase or is_row_label)


func _style_button(btn: Button, accent: Color) -> void:
	UITheme.style_button(btn, accent, 18, 10)


func _make_btn_style(border: Color, fill: Color) -> StyleBoxFlat:
	return UITheme.make_btn_style(border, fill, 18, 10)


# An on/off setting is the kit's switch.
func _style_toggle(btn: Button, pressed: bool) -> void:
	UITheme.style_switch(btn, pressed)


# Where a switch's explanation goes: on the row itself, after the switch, when it is short enough to read there;
# otherwise under the row, in `section`.
func _place_switch_hint(row: HBoxContainer, section: Control, hint: Label) -> void:
	if hint.text.length() > HINT_BESIDE_MAX_CHARS:
		section.add_child(hint)
		return
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint.custom_minimum_size.x = HINT_BESIDE_MIN_W
	row.add_child(hint)


# Puts a sound's volume slider and its figure at the end of that sound's own row.
func _add_volume_to_row(
	row: HBoxContainer, slider: HSlider, value_label: Label, tip: String
) -> void:
	slider.custom_minimum_size = Vector2(SOUND_SLIDER_W, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.tooltip_text = tip
	_style_slider(slider)
	row.add_child(slider)
	row.add_child(value_label)


# Rows that are short enough to share a line do: RESOLUTION follows FULLSCREEN, and the journeys folder's own
# button ends the STORAGE LOCATION row. Runs once, after the theme, which still finds these by their first places.
func _merge_short_rows() -> void:
	var display: Node = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/DisplaySection
	var fullscreen_row: HBoxContainer = display.get_node("FullscreenRow")
	var resolution_row: HBoxContainer = display.get_node("ResolutionRow")
	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(MERGED_ROW_GAP, 0)
	fullscreen_row.add_child(gap)
	var resolution_label: Label = resolution_row.get_node("ResLabel")
	resolution_label.custom_minimum_size = Vector2.ZERO
	for moved: Node in resolution_row.get_children():
		moved.reparent(fullscreen_row)
	resolution_row.visible = false

	var journeys: Node = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/JourneysSection
	var open_row: HBoxContainer = journeys.get_node("JourneysRow")
	_open_folder_btn.reparent(_journeys_browse_btn.get_parent())
	UITheme.style_button_quiet(_open_folder_btn)
	open_row.visible = false


# A MY DEVICES tick keeps a button's look, since it carries a name: white text on a filled purple button with a
# bright edge when ticked, readable purple on the dark fill when not.
func _style_tick_button(btn: Button, pressed: bool) -> void:
	var edge: Color = UITheme.PURPLE_BRIGHT if pressed else UITheme.BORDER
	var fill: Color = UITheme.PURPLE_MID if pressed else UITheme.PURPLE_DARK
	btn.add_theme_color_override(
		"font_color", UITheme.WHITE_SOFT if pressed else UITheme.PURPLE_TEXT
	)
	btn.add_theme_color_override("font_hover_color", UITheme.WHITE_SOFT)
	btn.add_theme_color_override("font_pressed_color", UITheme.text_on(UITheme.PURPLE_BRIGHT))
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_stylebox_override("normal", _make_btn_style(edge, fill))
	btn.add_theme_stylebox_override("hover", _make_btn_style(edge, UITheme.PURPLE_MID))
	btn.add_theme_stylebox_override(
		"pressed", _make_btn_style(UITheme.PURPLE_BRIGHT, UITheme.PURPLE_BRIGHT)
	)
	btn.add_theme_stylebox_override("focus", UITheme.focus_ring_style())
	btn.text = "ON" if pressed else "OFF"


func _style_slider(slider: HSlider) -> void:
	var track: StyleBoxFlat = StyleBoxFlat.new()
	track.bg_color = UITheme.PURPLE_DARK
	track.border_color = UITheme.BORDER
	track.border_width_left = 1
	track.border_width_right = 1
	track.border_width_top = 1
	track.border_width_bottom = 1
	track.content_margin_top = 4
	track.content_margin_bottom = 4

	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = UITheme.PURPLE_BRIGHT
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4

	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("focus", UITheme.focus_ring_style())
	slider.add_theme_color_override("grabber_color", UITheme.MAGENTA)
	slider.custom_minimum_size.y = 24


func _style_option_button(opt: OptionButton) -> void:
	opt.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	opt.add_theme_color_override("font_hover_color", UITheme.PURPLE_BRIGHT)
	opt.add_theme_font_size_override("font_size", 14)
	opt.add_theme_stylebox_override("normal", _make_btn_style(UITheme.BORDER, UITheme.PURPLE_DARK))
	opt.add_theme_stylebox_override(
		"hover", _make_btn_style(UITheme.PURPLE_BRIGHT, UITheme.PURPLE_MID)
	)
	opt.add_theme_stylebox_override("focus", UITheme.focus_ring_style())


func _style_line_edit(edit: LineEdit) -> void:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.PURPLE_DARK
	s.border_color = UITheme.PURPLE_MID

	s.border_width_left = 2
	s.border_width_right = 2
	s.border_width_top = 2
	s.border_width_bottom = 2

	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 8
	s.content_margin_bottom = 8

	edit.add_theme_stylebox_override("normal", s)
	edit.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	edit.add_theme_color_override("font_placeholder_color", UITheme.PURPLE_TEXT)
	edit.add_theme_color_override("caret_color", UITheme.PURPLE_BRIGHT)
	edit.add_theme_color_override(
		"selection_color",
		Color(UITheme.PURPLE_BRIGHT.r, UITheme.PURPLE_BRIGHT.g, UITheme.PURPLE_BRIGHT.b, 0.4)
	)
	edit.add_theme_font_size_override("font_size", 14)


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------


func _populate_resolution_dropdown() -> void:
	_res_dropdown.clear()
	for res: Vector2i in RESOLUTIONS:
		_res_dropdown.add_item("%d × %d" % [res.x, res.y])


func _refresh_serial_ports() -> void:
	var current: String = ""
	if _serial_port_dropdown.item_count > 0 and _serial_port_dropdown.selected >= 0:
		current = _serial_port_dropdown.get_item_text(_serial_port_dropdown.selected)
	_serial_port_dropdown.clear()
	for p: String in SerialDeviceService.GetAvailablePorts():
		_serial_port_dropdown.add_item(p)
	if current != "":
		for i: int in _serial_port_dropdown.item_count:
			if _serial_port_dropdown.get_item_text(i) == current:
				_serial_port_dropdown.selected = i
				return


func _load_settings() -> void:
	# Guard against code-generated slider signals firing _save_settings() before
	# all values have been populated — that would overwrite saved settings with
	# the controls' initial/default values.
	_loading = true
	# All reads go through SettingsService, which returns canonical defaults for
	# any key that has never been written — so this works on a fresh install too.
	var vol: float = SettingsService.get_master_volume()
	_master_slider.value = vol
	_update_volume_label(vol)
	AudioServer.set_bus_volume_db(0, linear_to_db(vol))

	var music_vol: float = SettingsService.get_music_volume()
	if _music_slider != null:
		_music_slider.value = music_vol
		_music_value_lbl.text = "%d%%" % roundi(music_vol * 100.0)

	_res_dropdown.selected = clampi(
		SettingsService.get_resolution_index(), 0, RESOLUTIONS.size() - 1
	)

	var fullscreen: bool = SettingsService.get_fullscreen()
	_fs_toggle.button_pressed = fullscreen
	_style_toggle(_fs_toggle, fullscreen)
	# Do NOT call _apply_fullscreen() here — SettingsService._ready() already
	# applied it at boot. Re-applying it every time Options opens would force
	# the window out of maximized / windowed-fullscreen mode.

	_address_input.text = SettingsService.get_intiface_address()

	var auto_connect: bool = SettingsService.get_intiface_auto_connect()
	_auto_toggle.button_pressed = auto_connect
	_style_toggle(_auto_toggle, auto_connect)

	_restore_device_selection(SettingsService.get_selected_device())

	var saved_port: String = SettingsService.get_serial_port()
	if saved_port != "":
		for i: int in _serial_port_dropdown.item_count:
			if _serial_port_dropdown.get_item_text(i) == saved_port:
				_serial_port_dropdown.selected = i
				break

	_serial_baud_input.text = str(SettingsService.get_serial_baud())

	var serial_auto: bool = SettingsService.get_serial_auto_connect()
	_serial_auto_toggle.button_pressed = serial_auto
	_style_toggle(_serial_auto_toggle, serial_auto)

	var range_lo: float = float(SettingsService.get_range_min())
	var range_hi: float = float(SettingsService.get_range_max())
	if _range_slider != null:
		_range_slider.set_range_values(range_lo, range_hi)

	for axis_def: Array in SECONDARY_AXES:
		var axis_id: String = axis_def[0]
		var ax_slider: RangeSlider = _axis_range_sliders.get(axis_id) as RangeSlider
		if ax_slider != null:
			var ax_lo: float = float(SettingsService.get_axis_range_min(axis_id))
			var ax_hi: float = float(SettingsService.get_axis_range_max(axis_id))
			ax_slider.set_range_values(ax_lo, ax_hi)

	var home_pos: int = SettingsService.get_home_position()
	var home_ease: int = SettingsService.get_home_ease_ms()
	if _home_slider != null:
		_home_slider.value = home_pos
		_home_value_lbl.text = str(home_pos)
	if _home_ease_slider != null:
		_home_ease_slider.set_value_no_signal(home_ease)
		_home_ease_value_lbl.text = "%d ms" % home_ease
	FunscriptPlayer.SetHomePosition(home_pos, home_ease)

	var vibe: int = SettingsService.get_vibe_intensity()
	if _vibe_slider != null:
		_vibe_slider.value = vibe
		_vibe_value_lbl.text = "%d%%" % vibe
	FunscriptPlayer.SetVibeIntensity(vibe)

	var max_speed: int = SettingsService.get_max_stroke_speed()
	if _max_speed_slider != null:
		_max_speed_slider.value = max_speed
		_max_speed_value_lbl.text = _max_speed_text(max_speed)
	FunscriptPlayer.SetMaxStrokeSpeed(max_speed)

	if _device_profile_dd != null:
		_device_profile_dd.selected = DeviceProfile.index_of(SettingsService.get_device_profile())
	if _auto_twist_dd != null:
		_auto_twist_dd.selected = SettingsService.get_auto_twist()
	FunscriptPlayer.SetAutoTwist(SettingsService.get_auto_twist_gain())
	_refresh_device_profile_state()

	var hud_delay: float = SettingsService.get_hud_hide_delay()
	if _hud_delay_slider != null:
		_hud_delay_slider.value = hud_delay
		_hud_delay_value_lbl.text = "%.1fs" % hud_delay

	var sensory: float = SettingsService.get_sensory_strength()
	if _sensory_slider != null:
		_sensory_slider.set_value_no_signal(sensory)
		_sensory_value_lbl.text = "%d%%" % roundi(sensory * 100.0)

	var ui_scale: float = SettingsService.get_ui_scale()
	if _ui_scale_slider != null:
		_ui_scale_slider.set_value_no_signal(ui_scale)
		_ui_scale_value_lbl.text = "%d%%" % roundi(ui_scale * 100.0)

	if _beat_bar_toggle != null:
		var beat_on: bool = SettingsService.get_beat_bar_enabled()
		_beat_bar_toggle.button_pressed = beat_on
		_style_toggle(_beat_bar_toggle, beat_on)

	if _beat_shape_dd != null:
		var shape_i: int = BeatBar.SHAPES.find(SettingsService.get_beat_bar_shape())
		_beat_shape_dd.selected = shape_i if shape_i >= 0 else 0

	if _story_text_slider != null:
		var story_scale: float = SettingsService.get_story_text_scale()
		_story_text_slider.set_value_no_signal(story_scale)
		_story_text_value_lbl.text = "%d%%" % roundi(story_scale * 100.0)

	if _tooltip_text_slider != null:
		var tip_scale: float = SettingsService.get_tooltip_text_scale()
		_tooltip_text_slider.set_value_no_signal(tip_scale)
		_tooltip_text_value_lbl.text = "%d%%" % roundi(tip_scale * 100.0)

	if _round_timer_toggle != null:
		var timer_on: bool = SettingsService.get_round_timer_enabled()
		_round_timer_toggle.button_pressed = timer_on
		_style_toggle(_round_timer_toggle, timer_on)

	if _builder_bg_toggle != null:
		var bldbg_on: bool = SettingsService.get_builder_animated_bg_enabled()
		_builder_bg_toggle.button_pressed = bldbg_on
		_style_toggle(_builder_bg_toggle, bldbg_on)

	if _update_check_toggle != null:
		var upd_on: bool = SettingsService.get_update_check_enabled()
		_update_check_toggle.button_pressed = upd_on
		_style_toggle(_update_check_toggle, upd_on)

	if _ui_sound_toggle != null:
		var ui_snd_on: bool = SettingsService.get_ui_sound_enabled()
		# no_signal so opening Options doesn't fire the toggled handler (which would
		# play a confirm blip every time the screen loads).
		_ui_sound_toggle.set_pressed_no_signal(ui_snd_on)
		_style_toggle(_ui_sound_toggle, ui_snd_on)
	if _ui_sound_slider != null:
		var ui_snd_vol: float = SettingsService.get_ui_sound_volume()
		_ui_sound_slider.set_value_no_signal(ui_snd_vol)
		_ui_sound_value_lbl.text = "%d%%" % roundi(ui_snd_vol * 100.0)
	if _game_sound_toggle != null:
		var game_snd_on: bool = SettingsService.get_game_sound_enabled()
		_game_sound_toggle.set_pressed_no_signal(game_snd_on)
		_style_toggle(_game_sound_toggle, game_snd_on)
	if _game_sound_slider != null:
		var game_snd_vol: float = SettingsService.get_game_sound_volume()
		_game_sound_slider.set_value_no_signal(game_snd_vol)
		_game_sound_value_lbl.text = "%d%%" % roundi(game_snd_vol * 100.0)

	# Load the filler range slider FIRST so that if the toggle or speed-input
	# signals fire _save_settings() below, the slider already holds the correct
	# values and won't overwrite them with the initialisation defaults (0/100).
	var filler_lo: float = float(SettingsService.get_filler_lo())
	var filler_hi: float = float(SettingsService.get_filler_hi())
	if _filler_range_slider != null:
		_filler_range_slider.set_range_values(filler_lo, filler_hi)

	var filler_enabled: bool = SettingsService.get_filler_enabled()
	if _filler_toggle != null:
		_filler_toggle.button_pressed = filler_enabled
		_style_toggle(_filler_toggle, filler_enabled)

	var allow_journey: bool = SettingsService.get_allow_journey_filler()
	if _allow_journey_filler_toggle != null:
		_allow_journey_filler_toggle.button_pressed = allow_journey
		_style_toggle(_allow_journey_filler_toggle, allow_journey)

	if _filler_speed_input != null:
		_filler_speed_input.text = str(SettingsService.get_filler_half_cycle_ms())

	_loading = false


func _save_settings() -> void:
	if _loading:
		return
	SettingsService.set_master_volume(_master_slider.value)
	if _music_slider != null:
		SettingsService.set_music_volume(_music_slider.value)
	SettingsService.set_fullscreen(_fs_toggle.button_pressed)
	SettingsService.set_resolution_index(_res_dropdown.selected)
	SettingsService.set_intiface_address(_address_input.text)
	SettingsService.set_intiface_auto_connect(_auto_toggle.button_pressed)
	if _device_dropdown.selected >= 0 and _device_dropdown.item_count > 0:
		SettingsService.set_selected_device(
			_device_dropdown.get_item_text(_device_dropdown.selected)
		)

	if _serial_port_dropdown.selected >= 0 and _serial_port_dropdown.item_count > 0:
		SettingsService.set_serial_port(
			_serial_port_dropdown.get_item_text(_serial_port_dropdown.selected)
		)
	var baud: int = _serial_baud_input.text.to_int()
	if baud <= 0:
		baud = DEFAULT_BAUD_RATE
	SettingsService.set_serial_baud(baud)
	SettingsService.set_serial_auto_connect(_serial_auto_toggle.button_pressed)

	if _range_slider != null:
		SettingsService.set_range_min(roundi(_range_slider.lo))
		SettingsService.set_range_max(roundi(_range_slider.hi))

	for axis_def: Array in SECONDARY_AXES:
		var axis_id: String = axis_def[0]
		var ax_slider: RangeSlider = _axis_range_sliders.get(axis_id) as RangeSlider
		if ax_slider != null:
			SettingsService.set_axis_range_min(axis_id, roundi(ax_slider.lo))
			SettingsService.set_axis_range_max(axis_id, roundi(ax_slider.hi))

	if _home_slider != null:
		var home_position: int = roundi(_home_slider.value)
		var home_ease_ms: int = roundi(_home_ease_slider.value)
		SettingsService.set_home_position(home_position)
		SettingsService.set_home_ease_ms(home_ease_ms)
		FunscriptPlayer.SetHomePosition(home_position, home_ease_ms)

	if _vibe_slider != null:
		var vib: int = roundi(_vibe_slider.value)
		SettingsService.set_vibe_intensity(vib)
		FunscriptPlayer.SetVibeIntensity(vib)

	if _max_speed_slider != null:
		var max_speed: int = roundi(_max_speed_slider.value)
		SettingsService.set_max_stroke_speed(max_speed)
		FunscriptPlayer.SetMaxStrokeSpeed(max_speed)

	# The profile before Auto Twist: the gain pushed below is 0 unless the profile has twist.
	if _device_profile_dd != null:
		SettingsService.set_device_profile(DeviceProfile.id_at(_device_profile_dd.selected))
	if _auto_twist_dd != null:
		SettingsService.set_auto_twist(_auto_twist_dd.selected)
		FunscriptPlayer.SetAutoTwist(SettingsService.get_auto_twist_gain())

	if _hud_delay_slider != null:
		SettingsService.set_hud_hide_delay(_hud_delay_slider.value)

	if _sensory_slider != null:
		SettingsService.set_sensory_strength(_sensory_slider.value)

	if _ui_scale_slider != null:
		SettingsService.set_ui_scale(_ui_scale_slider.value)

	if _beat_bar_toggle != null:
		SettingsService.set_beat_bar_enabled(_beat_bar_toggle.button_pressed)

	if _beat_shape_dd != null:
		SettingsService.set_beat_bar_shape(BeatBar.SHAPES[_beat_shape_dd.selected])

	if _round_timer_toggle != null:
		SettingsService.set_round_timer_enabled(_round_timer_toggle.button_pressed)

	if _builder_bg_toggle != null:
		SettingsService.set_builder_animated_bg_enabled(_builder_bg_toggle.button_pressed)

	if _story_text_slider != null:
		SettingsService.set_story_text_scale(_story_text_slider.value)
	if _tooltip_text_slider != null:
		SettingsService.set_tooltip_text_scale(_tooltip_text_slider.value)

	if _update_check_toggle != null:
		SettingsService.set_update_check_enabled(_update_check_toggle.button_pressed)

	if _ui_sound_toggle != null:
		SettingsService.set_ui_sound_enabled(_ui_sound_toggle.button_pressed)
	if _ui_sound_slider != null:
		SettingsService.set_ui_sound_volume(_ui_sound_slider.value)
	if _game_sound_toggle != null:
		SettingsService.set_game_sound_enabled(_game_sound_toggle.button_pressed)
	if _game_sound_slider != null:
		SettingsService.set_game_sound_volume(_game_sound_slider.value)
	# Push the new enabled/volume straight to the live service.
	UISound.reload_settings()

	if _filler_toggle != null:
		SettingsService.set_filler_enabled(_filler_toggle.button_pressed)
		if _allow_journey_filler_toggle != null:
			SettingsService.set_allow_journey_filler(_allow_journey_filler_toggle.button_pressed)
		var filler_spd: int = _filler_speed_input.text.to_int()
		if filler_spd <= 0:
			filler_spd = 2000
		SettingsService.set_filler_half_cycle_ms(filler_spd)
		SettingsService.set_filler_lo(roundi(_filler_range_slider.lo))
		SettingsService.set_filler_hi(roundi(_filler_range_slider.hi))

	SettingsService.save()


func _sync_buttplug_state() -> void:
	_is_connected = ButtplugService.BpConnected
	if _is_connected:
		_set_connected_ui(true)
		_device_dropdown.clear()
		for name: String in ButtplugService.GetDeviceNames():
			_device_dropdown.add_item(name)
		_device_dropdown.disabled = _device_dropdown.item_count == 0
	else:
		_set_connected_ui(false)
		_set_status(STATUS_NOT_CONNECTED, UITheme.TEXT_HINT)


# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------


func _connect_signals() -> void:
	_back_btn.pressed.connect(_on_back_pressed)
	_open_folder_btn.pressed.connect(_on_open_journeys_folder_pressed)
	_master_slider.value_changed.connect(_on_volume_changed)
	_fs_toggle.toggled.connect(_on_fullscreen_toggled)
	_res_dropdown.item_selected.connect(_on_resolution_selected)
	_auto_toggle.toggled.connect(_on_auto_connect_toggled)
	_connect_btn.pressed.connect(_on_connect_pressed)
	_scan_btn.pressed.connect(_on_scan_pressed)
	_device_dropdown.item_selected.connect(_on_device_selected)
	_serial_refresh_btn.pressed.connect(_refresh_serial_ports)
	_serial_connect_btn.pressed.connect(_on_serial_connect_pressed)
	_serial_test_btn.pressed.connect(_on_serial_test_pressed)
	_serial_auto_toggle.toggled.connect(_on_serial_auto_toggled)

	ButtplugService.connect("Connected", _on_bp_connected)
	StrokerChoice.changed.connect(_on_stroker_changed)
	ButtplugService.connect("Disconnected", _on_bp_disconnected)
	ButtplugService.connect("DeviceAdded", _on_bp_device_added)
	ButtplugService.connect("DeviceRemoved", _on_bp_device_removed)
	ButtplugService.connect("ScanFinished", _on_bp_scan_finished)
	ButtplugService.connect("ErrorOccurred", _on_bp_error)

	SerialDeviceService.connect("Connected", _on_serial_connected)
	SerialDeviceService.connect("Disconnected", _on_serial_disconnected)
	SerialDeviceService.connect("ErrorOccurred", _on_serial_error)


func _on_open_journeys_folder_pressed() -> void:
	var abs_path: String = ProjectSettings.globalize_path(SettingsService.get_journeys_dir())
	if not DirAccess.dir_exists_absolute(abs_path):
		DirAccess.make_dir_recursive_absolute(abs_path)
	OS.shell_open(abs_path)


# ---------------------------------------------------------------------------
# Journey storage location
# ---------------------------------------------------------------------------


# Builds the "STORAGE LOCATION" row showing the current journeys folder with
# Browse + Reset buttons, then slots it into JourneysSection above the
# existing "Open Journeys Folder" row.
# Builds the Transcoding section: a custom ffmpeg-folder picker (with a Test
# button), and the auto-transcode master toggle. Appended to the
# content column like the other code-built sections.
# The mouse wheel scrolls the page and nothing else. A slider would otherwise take the wheel whenever the
# pointer happened to be over it, so scrolling down GENERAL changed the UI scale, a volume or a delay on the way.
# Sliders are still dragged, clicked, and moved with the arrow keys.
func _leave_the_wheel_to_the_page() -> void:
	for slider: Node in find_children("*", "Slider", true, false):
		(slider as Slider).scrollable = false
	get_tree().node_added.connect(_on_node_added_anywhere)


# Most of Options is built in code, and device cards are rebuilt as devices come and go: every slider that
# joins it later is told the same.
func _on_node_added_anywhere(node: Node) -> void:
	if node is Slider and is_ancestor_of(node):
		(node as Slider).scrollable = false


# SUPPORT: one button that saves a player's diagnostics as a .zip to attach to a bug report
# (DiagnosticsExport). The words under it say what is in the file before anyone saves it.
func _build_support_section() -> void:
	_support_section = _make_section("SUPPORT")
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_support_section.add_child(row)
	var export_btn: Button = Button.new()
	export_btn.text = "EXPORT DIAGNOSTICS"
	export_btn.tooltip_text = "Save a .zip to send with a bug report. Nothing is sent by FHJ."
	_style_button(export_btn, UITheme.PURPLE_BRIGHT)
	export_btn.pressed.connect(_on_export_diagnostics_pressed)
	row.add_child(export_btn)
	_diagnostics_status_lbl = Label.new()
	_diagnostics_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diagnostics_status_lbl.clip_text = true
	_style_label(_diagnostics_status_lbl, UITheme.TEXT_HINT, 12, false)
	row.add_child(_diagnostics_status_lbl)
	var what_it_holds: Label = Label.new()
	what_it_holds.text = (
		"Saves one .zip to your Downloads folder to send with a bug report: the logs of your last"
		+ " sessions, your settings without the Handy and Stash keys, a summary of your system and"
		+ " devices, and the record of your last run. Your user name is taken out of file paths;"
		+ " journey and file names are kept. FHJ sends nothing anywhere."
	)
	what_it_holds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	what_it_holds.custom_minimum_size = Vector2(400, 0)  # an autowrap label with no width grows tall
	_style_label(what_it_holds, UITheme.TEXT_HINT, 12, false)
	_support_section.add_child(what_it_holds)


func _on_export_diagnostics_pressed() -> void:
	var result: Dictionary = DiagnosticsExport.write_to(DiagnosticsExport.destination_folder())
	if not bool(result.get("ok", false)):
		_diagnostics_status_lbl.text = (tr("✕  Not saved: %s") % tr(str(result.get("error", ""))))
		return
	_diagnostics_status_lbl.text = tr("✓  Saved %s") % str(result.get("path", "")).get_file()
	OS.shell_show_in_file_manager(str(result.get("path", "")))


# The top of ABOUT: the app's name and the version running, read as the main menu's corner label reads it
# (project.godot's application/config/version), so a bug report can say which build it is about.
func _build_about_heading() -> void:
	_about_heading = VBoxContainer.new()
	_about_heading.add_theme_constant_override("separation", 4)
	_content_vbox.add_child(_about_heading)
	var app_name: Label = Label.new()
	app_name.text = str(ProjectSettings.get_setting("application/config/name", "Fap Hero Journey"))
	_style_label(app_name, UITheme.PURPLE_BRIGHT, 18, true)
	_about_heading.add_child(app_name)
	var version: String = str(ProjectSettings.get_setting("application/config/version", ""))
	if version != "":
		var version_lbl: Label = Label.new()
		version_lbl.text = tr("VERSION %s") % version
		_style_label(version_lbl, UITheme.PURPLE_TEXT, 13, false)
		_about_heading.add_child(version_lbl)


# LINKS: the community forum (asked about first, as the catalogue's "Get More Journeys" card does) and
# the release notes (opened as the main menu's update banner opens them).
func _build_links_section() -> void:
	_links_section = _make_section("LINKS")
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_links_section.add_child(row)
	var forum_btn: Button = Button.new()
	forum_btn.text = "COMMUNITY FORUM"
	forum_btn.tooltip_text = UITheme.wrap_tip(
		"The community journey board, where new journeys are posted. Opens in your browser."
	)
	_style_button(forum_btn, UITheme.CYAN)
	forum_btn.pressed.connect(_confirm_open_forum)
	row.add_child(forum_btn)
	var notes_btn: Button = Button.new()
	notes_btn.text = "WHAT'S NEW"
	notes_btn.tooltip_text = UITheme.wrap_tip("The release notes on GitHub. Opens in your browser.")
	_style_button(notes_btn, UITheme.PURPLE_BRIGHT)
	notes_btn.pressed.connect(_open_release_notes)
	row.add_child(notes_btn)


# The same question the catalogue's forum card asks: leaving the app for a forum is worth a confirm.
func _confirm_open_forum() -> void:
	var parts: Dictionary = UITheme.build_centered_modal(
		"OPEN THE FORUM?", UITheme.CYAN, Vector2i(560, 260)
	)
	var modal: Control = parts["modal"]
	var body: VBoxContainer = parts["vbox"]
	var text: Label = Label.new()
	text.text = (
		"This opens your browser at the community journey board, where new journeys are posted:\n\n%s"
		% AppLinks.FORUM_URL
	)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(480, 0)  # an autowrap label with no width grows tall
	_style_label(text, UITheme.WHITE_SOFT, 14, false)
	body.add_child(text)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(buttons)
	var open_btn: Button = Button.new()
	open_btn.text = "OPEN FORUM"
	_style_button(open_btn, UITheme.CYAN)
	open_btn.pressed.connect(_on_open_forum_confirmed.bind(modal))
	buttons.add_child(open_btn)
	var stay_btn: Button = Button.new()
	stay_btn.text = "STAY HERE"
	_style_button(stay_btn, UITheme.PURPLE_MID)
	stay_btn.pressed.connect(modal.queue_free)
	buttons.add_child(stay_btn)
	add_child(modal)
	stay_btn.grab_focus.call_deferred()  # Enter on the focused button stays; leaving takes a deliberate press


func _on_open_forum_confirmed(modal: Control) -> void:
	modal.queue_free()
	OS.shell_open(AppLinks.FORUM_URL)


func _open_release_notes() -> void:
	OS.shell_open(UpdateService.release_url())


func _build_transcode_section() -> void:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 12)
	_content_vbox.add_child(section)
	_transcode_section = section

	var header: Label = Label.new()
	header.text = "TRANSCODING"
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)

	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)

	# ffmpeg folder row: label · path · Browse · Test · Use Bundled
	var path_row: HBoxContainer = HBoxContainer.new()
	path_row.add_theme_constant_override("separation", 12)
	section.add_child(path_row)

	var path_lbl: Label = Label.new()
	path_lbl.text = "FFMPEG FOLDER"
	path_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(path_lbl, UITheme.WHITE_SOFT, 14, false)
	path_row.add_child(path_lbl)

	_ffmpeg_path_label = Label.new()
	_ffmpeg_path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ffmpeg_path_label.clip_text = true
	_style_label(_ffmpeg_path_label, UITheme.PURPLE_BRIGHT, 12, false)
	path_row.add_child(_ffmpeg_path_label)

	var browse_btn: Button = Button.new()
	browse_btn.text = "📁 BROWSE"
	_style_button(browse_btn, UITheme.PURPLE_MID)
	browse_btn.pressed.connect(_on_ffmpeg_browse_pressed)
	path_row.add_child(browse_btn)

	var test_btn: Button = Button.new()
	test_btn.text = "TEST"
	_style_button(test_btn, UITheme.PURPLE_MID)
	test_btn.pressed.connect(_run_ffmpeg_test)
	path_row.add_child(test_btn)

	var clear_btn: Button = Button.new()
	clear_btn.text = "↺ USE BUNDLED"
	_style_button(clear_btn, UITheme.PURPLE_MID)
	clear_btn.pressed.connect(
		func() -> void:
			SettingsService.set_ffmpeg_dir("")
			SettingsService.save()
			_refresh_ffmpeg_path_label()
			if _ffmpeg_status_label != null:
				_ffmpeg_status_label.text = ""
	)
	path_row.add_child(clear_btn)

	_refresh_ffmpeg_path_label()

	_ffmpeg_status_label = Label.new()
	_ffmpeg_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(_ffmpeg_status_label, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(_ffmpeg_status_label)

	# Whether ffmpeg is actually present, stated up front rather than only after pressing TEST.
	# A missing ffmpeg is the reason a save fails, and an author shouldn't have to discover that
	# from a failed save.
	var get_row: HBoxContainer = HBoxContainer.new()
	get_row.add_theme_constant_override("separation", 12)
	section.add_child(get_row)

	var avail_lbl: Label = Label.new()
	avail_lbl.text = "FFMPEG"
	avail_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(avail_lbl, UITheme.WHITE_SOFT, 14, false)
	get_row.add_child(avail_lbl)

	_ffmpeg_available_label = Label.new()
	_ffmpeg_available_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ffmpeg_available_label.clip_text = true
	_style_label(_ffmpeg_available_label, UITheme.WHITE_SOFT, 12, false)
	get_row.add_child(_ffmpeg_available_label)

	var get_btn: Button = Button.new()
	get_btn.text = "⭳ GET FFMPEG"
	_style_button(get_btn, UITheme.PURPLE_MID)
	get_btn.pressed.connect(func() -> void: OS.shell_open(FFMPEG_PACK_URL % UpdateService.REPO))
	get_row.add_child(get_btn)

	var install_btn: Button = Button.new()
	install_btn.text = "📁 INSTALL FOLDER"
	_style_button(install_btn, UITheme.PURPLE_MID)
	install_btn.pressed.connect(_on_open_ffmpeg_install_folder)
	get_row.add_child(install_btn)

	_refresh_ffmpeg_available_label()

	var get_hint: Label = Label.new()
	get_hint.text = "Needed to build journeys and to play randomizer runs — playing a downloaded journey doesn't need it. Unzip the download into the install folder above: that folder lives in your user data and survives game updates, whereas a copy placed beside the game's .exe is replaced by every new build."
	get_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(get_hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(get_hint)

	# Auto-transcode master toggle.
	var auto_row: HBoxContainer = HBoxContainer.new()
	auto_row.add_theme_constant_override("separation", 16)
	section.add_child(auto_row)

	var auto_lbl: Label = Label.new()
	auto_lbl.text = "AUTO-TRANSCODE VIDEOS"
	auto_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(auto_lbl, UITheme.WHITE_SOFT, 14, false)
	auto_row.add_child(auto_lbl)

	_auto_transcode_toggle = Button.new()
	_auto_transcode_toggle.toggle_mode = true
	var auto_on: bool = SettingsService.get_auto_transcode()
	_auto_transcode_toggle.button_pressed = auto_on
	_style_toggle(_auto_transcode_toggle, auto_on)
	_auto_transcode_toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(_auto_transcode_toggle, pressed)
			SettingsService.set_auto_transcode(pressed)
			SettingsService.save()
	)
	auto_row.add_child(_auto_transcode_toggle)

	var hint: Label = Label.new()
	hint.text = "On (recommended): videos are converted on save so they'll play — a codec the player can't decode is transcoded, H.264 in a format it can't sample cheaply (10-bit, 4:2:2) is re-encoded, and a playable stream in a container it can't open (.ts, .ogv, .wmv) is remuxed. Off: videos are copied as-is and ffmpeg isn't needed — only use this if you prepare compatible videos yourself. Leave FFmpeg Folder empty to use the bundled copy; set it only if the bundled ffmpeg won't run (e.g. under Wine)."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_place_switch_hint(auto_row, section, hint)


func _refresh_ffmpeg_path_label() -> void:
	if _ffmpeg_path_label == null:
		return
	var dir: String = SettingsService.get_ffmpeg_dir()
	if dir == "":
		_ffmpeg_path_label.text = "(bundled / system PATH)"
		_ffmpeg_path_label.tooltip_text = ""
	else:
		_ffmpeg_path_label.text = dir
		_ffmpeg_path_label.tooltip_text = dir


func _on_ffmpeg_browse_pressed() -> void:
	var dialog: FileDialog = FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dialog.title = "Select Folder Containing ffmpeg and ffprobe"
	var cur: String = SettingsService.get_ffmpeg_dir()
	if cur != "" and DirAccess.dir_exists_absolute(cur):
		dialog.current_dir = cur
	add_child(dialog)
	dialog.popup_centered(Vector2i(900, 600))
	dialog.dir_selected.connect(
		func(picked: String) -> void:
			dialog.queue_free()
			SettingsService.set_ffmpeg_dir(picked)
			SettingsService.save()
			_refresh_ffmpeg_path_label()
			_run_ffmpeg_test()
	)
	dialog.canceled.connect(func() -> void: dialog.queue_free())


# Runs `ffprobe -version` from the resolved location and reports the result, so
# users (especially on Wine) can confirm their ffmpeg actually launches.
func _run_ffmpeg_test() -> void:
	if _ffmpeg_status_label == null:
		return
	var out: Array = []
	# Same resolver the builder's save path uses, so the test reflects reality.
	var code: int = OS.execute(
		SettingsService.resolve_ffmpeg_binary("ffprobe"), ["-version"], out, true, false
	)
	if code == 0:
		var ver: String = ""
		if not out.is_empty():
			ver = (out[0] as String).strip_edges().split("\n")[0]
		_ffmpeg_status_label.add_theme_color_override("font_color", UITheme.SUCCESS)
		_ffmpeg_status_label.text = tr("✓ ffmpeg works.  %s") % ver
	else:
		_ffmpeg_status_label.add_theme_color_override("font_color", UITheme.ERROR_SOFT)
		_ffmpeg_status_label.text = "✗ Could not run ffprobe from this location. Pick the folder that contains ffmpeg and ffprobe (or install ffmpeg on your PATH)."
	_refresh_ffmpeg_available_label()


# Reports whether ffmpeg can actually be run, reusing MediaPoolService's cached probe so opening
# Options doesn't spawn a process every time.
func _refresh_ffmpeg_available_label() -> void:
	if _ffmpeg_available_label == null:
		return
	if MediaPoolService.is_available():
		_ffmpeg_available_label.add_theme_color_override("font_color", UITheme.SUCCESS)
		_ffmpeg_available_label.text = (
			tr("✓ Installed  ·  %s") % SettingsService.resolve_ffmpeg_binary("ffmpeg")
		)
	else:
		_ffmpeg_available_label.add_theme_color_override("font_color", UITheme.ERROR_SOFT)
		_ffmpeg_available_label.text = "✗ Not installed — journeys can't be saved and randomizer runs can't bake"


# Where a shipped build looks first for a user-supplied copy: resolve_ffmpeg_binary checks
# user://bin BEFORE the folder beside the executable, and user:// survives game updates. The
# editor uses the bundled res://bin instead, so point there rather than opening a folder this
# build would never read.
func _ffmpeg_install_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://bin")
	return ProjectSettings.globalize_path("user://bin")


func _on_open_ffmpeg_install_folder() -> void:
	var dir: String = _ffmpeg_install_dir()
	DirAccess.make_dir_recursive_absolute(dir)  # first run: it doesn't exist yet
	OS.shell_open(dir)


func _build_journey_location_row() -> void:
	var journeys_section: VBoxContainer = $ContentPanel/ContentScroll/MarginWrapper/ContentVBox/JourneysSection

	var loc_row: HBoxContainer = HBoxContainer.new()
	loc_row.add_theme_constant_override("separation", 12)
	journeys_section.add_child(loc_row)

	var loc_label: Label = Label.new()
	loc_label.text = "STORAGE LOCATION"
	loc_label.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(loc_label, UITheme.WHITE_SOFT, 14, false)
	loc_row.add_child(loc_label)

	_journeys_path_label = Label.new()
	_journeys_path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_journeys_path_label.clip_text = true
	_style_label(_journeys_path_label, UITheme.PURPLE_BRIGHT, 12, false)
	loc_row.add_child(_journeys_path_label)
	_refresh_journeys_path_label()

	_journeys_browse_btn = Button.new()
	_journeys_browse_btn.text = "📁 BROWSE"
	_style_button(_journeys_browse_btn, UITheme.PURPLE_MID)
	_journeys_browse_btn.pressed.connect(_on_journeys_browse_pressed)
	loc_row.add_child(_journeys_browse_btn)

	_journeys_reset_btn = Button.new()
	_journeys_reset_btn.text = "↺ RESET"
	_style_button(_journeys_reset_btn, UITheme.PURPLE_MID)
	_journeys_reset_btn.pressed.connect(_on_journeys_reset_pressed)
	loc_row.add_child(_journeys_reset_btn)

	# Slot above the existing Open-Folder row so the location text is visible
	# first (the open button is the action that uses it).
	var open_row: Node = journeys_section.get_node("JourneysRow")
	journeys_section.move_child(loc_row, open_row.get_index())


func _refresh_journeys_path_label() -> void:
	if _journeys_path_label == null:
		return
	var path: String = ProjectSettings.globalize_path(SettingsService.get_journeys_dir())
	_journeys_path_label.text = path
	_journeys_path_label.tooltip_text = path


func _on_journeys_browse_pressed() -> void:
	var dialog: FileDialog = FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dialog.title = "Select Journey Storage Folder"
	var current_abs: String = ProjectSettings.globalize_path(SettingsService.get_journeys_dir())
	if DirAccess.dir_exists_absolute(current_abs):
		dialog.current_dir = current_abs
	add_child(dialog)
	dialog.popup_centered(Vector2i(900, 600))
	dialog.dir_selected.connect(
		func(picked: String) -> void:
			dialog.queue_free()
			_apply_new_journeys_dir(picked)
	)
	dialog.canceled.connect(func() -> void: dialog.queue_free())


func _on_journeys_reset_pressed() -> void:
	_apply_new_journeys_dir(ProjectSettings.globalize_path(SettingsService.DEFAULT_JOURNEYS_DIR))


# Confirms the change with the user, moves any existing journeys from the old
# location to the new one, and persists the setting. Same-volume moves use a
# fast directory rename; cross-volume moves fall back to recursive copy + delete.
func _apply_new_journeys_dir(new_dir_abs: String) -> void:
	var old_dir_abs: String = ProjectSettings.globalize_path(SettingsService.get_journeys_dir())
	if new_dir_abs == old_dir_abs:
		return  # No-op when the user picks the same folder.

	# Guard against picking a folder nested inside the current one (or vice
	# versa) — moving a tree into itself would create infinite recursion and
	# clobber the source as we copy. globalize_path returns forward-slash form.
	if new_dir_abs.begins_with(old_dir_abs + "/") or old_dir_abs.begins_with(new_dir_abs + "/"):
		var alert: Dictionary = _open_dialog_modal(
			"INVALID FOLDER",
			"Cannot move journeys into a folder nested inside the current location (or vice versa).\n\nPlease choose a separate folder."
		)
		var alert_modal: Control = alert["modal"]
		var ok_btn: Button = _add_dialog_button(alert, "OK", UITheme.PURPLE_BRIGHT)
		ok_btn.pressed.connect(alert_modal.queue_free)
		UITheme.cancel_on_escape(alert_modal, alert_modal.queue_free)
		ok_btn.grab_focus.call_deferred()
		return

	# Ensure the new folder exists (and its parents).
	DirAccess.make_dir_recursive_absolute(new_dir_abs)

	var existing: Array = _list_journey_subfolders(old_dir_abs)
	if existing.is_empty():
		# Nothing to move — just persist the setting.
		SettingsService.set_journeys_dir(new_dir_abs)
		SettingsService.save()
		_refresh_journeys_path_label()
		return

	# Confirm with the user before moving — cross-volume moves can take a while.
	var msg: String = (
		"Move %d journey%s\nfrom %s\nto %s?\n\nLarge journeys may take a while if the drive is different."
		% [
			existing.size(),
			"s" if existing.size() != 1 else "",
			old_dir_abs,
			new_dir_abs,
		]
	)
	var confirmed: bool = await _show_move_confirm(msg)
	if not confirmed:
		return

	# Show modal while moving.
	var modal: Control = _create_move_modal()
	add_child(modal)

	var moved: int = 0
	var skipped: int = 0
	var idx: int = 0
	for sub_name: String in existing:
		idx += 1
		_update_move_modal(modal, "Moving %d / %d — %s" % [idx, existing.size(), sub_name])
		await get_tree().process_frame
		var src: String = old_dir_abs + "/" + sub_name
		var dst: String = new_dir_abs + "/" + sub_name
		# Collision-safe: don't clobber a journey already at the destination.
		if DirAccess.dir_exists_absolute(dst):
			skipped += 1
			continue
		if _move_dir(src, dst):
			moved += 1
		else:
			skipped += 1

	modal.queue_free()

	SettingsService.set_journeys_dir(new_dir_abs)
	SettingsService.save()
	_refresh_journeys_path_label()


# Returns subfolder names in `dir_abs` that look like journey folders —
# directories, excluding dot-prefixed staging temps and hidden entries.
func _list_journey_subfolders(dir_abs: String) -> Array:
	var result: Array = []
	if not DirAccess.dir_exists_absolute(dir_abs):
		return result
	var dir: DirAccess = DirAccess.open(dir_abs)
	if dir == null:
		return result
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if dir.current_is_dir() and not fname.begins_with("."):
			result.append(fname)
		fname = dir.get_next()
	dir.list_dir_end()
	return result


# Fast rename when possible (same volume), otherwise recursive copy + delete.
func _move_dir(src_abs: String, dst_abs: String) -> bool:
	if DirAccess.rename_absolute(src_abs, dst_abs) == OK:
		return true
	# Cross-volume rename fails — fall back to a streaming copy.
	if not _copy_dir_recursive(src_abs, dst_abs):
		# Partial copy left behind — clean it up so we don't leave junk.
		JourneyData.delete_dir_recursive(dst_abs)
		return false
	JourneyData.delete_dir_recursive(src_abs)
	return true


# Recursively copies src_abs → dst_abs. Returns false on any I/O failure.
func _copy_dir_recursive(src_abs: String, dst_abs: String) -> bool:
	DirAccess.make_dir_recursive_absolute(dst_abs)
	var dir: DirAccess = DirAccess.open(src_abs)
	if dir == null:
		return false
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		var src_child: String = src_abs + "/" + fname
		var dst_child: String = dst_abs + "/" + fname
		if dir.current_is_dir():
			if not _copy_dir_recursive(src_child, dst_child):
				dir.list_dir_end()
				return false
		else:
			if DirAccess.copy_absolute(src_child, dst_child) != OK:
				dir.list_dir_end()
				return false
		fname = dir.get_next()
	dir.list_dir_end()
	return true


# Confirmation dialog for the move action. Returns true on Move, false on Cancel.
func _show_move_confirm(message: String) -> bool:
	var popup: Dictionary = _open_dialog_modal("MOVE JOURNEYS", message)
	var popup_modal: Control = popup["modal"]
	var done: Array = [false]  # boxed so the button handlers can mutate via reference
	var result: Array = [false]
	var move_btn: Button = _add_dialog_button(popup, "MOVE", UITheme.PURPLE_BRIGHT)
	move_btn.pressed.connect(_answer_move_confirm.bind(true, done, result))
	var cancel_btn: Button = _add_dialog_button(popup, "CANCEL", UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(_answer_move_confirm.bind(false, done, result))
	UITheme.cancel_on_escape(popup_modal, _answer_move_confirm.bind(false, done, result))
	move_btn.grab_focus.call_deferred()
	while not done[0]:
		await get_tree().process_frame
	popup_modal.queue_free()
	return result[0]


func _answer_move_confirm(move: bool, done: Array, result: Array) -> void:
	result[0] = move
	done[0] = true


# A themed message modal in place of the engine's grey dialogs: title and body text, with an empty button
# row for _add_dialog_button. Returned already added to the screen, as {modal, buttons}. The modal blocks
# the mouse but not the keyboard, so focus is released here and the caller gives one of its buttons focus.
func _open_dialog_modal(title: String, body_text: String) -> Dictionary:
	get_viewport().gui_release_focus()
	var parts: Dictionary = UITheme.build_centered_modal(
		title, UITheme.PURPLE_BRIGHT, Vector2i(600, 320)
	)
	var modal: Control = parts["modal"]
	var column: VBoxContainer = parts["vbox"]
	var body: Label = Label.new()
	body.text = body_text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(520, 0)  # an autowrap label with no width grows tall
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UITheme.style_label(body, UITheme.WHITE_SOFT, 14)
	column.add_child(body)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	add_child(modal)
	return {"modal": modal, "buttons": buttons}


func _add_dialog_button(dialog: Dictionary, text: String, accent: Color) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	_style_button(btn, accent)
	(dialog["buttons"] as HBoxContainer).add_child(btn)
	return btn


# Builds the "MOVING JOURNEYS" modal shown during a move operation. The status
# label inside is updated via _update_move_modal as each journey is processed.
func _create_move_modal() -> Control:
	var parts: Dictionary = UITheme.build_centered_modal(
		"MOVING JOURNEYS", UITheme.PURPLE_BRIGHT, Vector2i(600, 160)
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	vbox.add_theme_constant_override("separation", 14)

	var status: Label = Label.new()
	status.name = "Status"
	status.text = "Starting…"
	_style_label(status, UITheme.WHITE_SOFT, 13, false)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(status)

	return modal


func _update_move_modal(modal: Control, status_text: String) -> void:
	if modal == null:
		return
	var lbl: Label = modal.find_child("Status", true, false) as Label
	if lbl:
		lbl.text = status_text


func _on_back_pressed() -> void:
	_save_settings()
	if overlay_mode:
		queue_free()
	else:
		Transition.change_scene("res://scenes/main/Main.tscn")


func _on_volume_changed(value: float) -> void:
	_update_volume_label(value)
	AudioServer.set_bus_volume_db(0, linear_to_db(value))
	_save_settings()


func _on_fullscreen_toggled(pressed: bool) -> void:
	_style_toggle(_fs_toggle, pressed)
	_apply_fullscreen(pressed)
	_save_settings()


func _on_resolution_selected(index: int) -> void:
	if not _fs_toggle.button_pressed:
		var res: Vector2i = RESOLUTIONS[index]
		DisplayServer.window_set_size(res)
	_save_settings()


func _on_auto_connect_toggled(pressed: bool) -> void:
	_style_toggle(_auto_toggle, pressed)
	_save_settings()


func _on_connect_pressed() -> void:
	if _is_connected:
		_intiface_disconnect_requested = true
		ButtplugService.DisconnectFromIntiface()
	else:
		var address: String = _address_input.text.strip_edges()
		if address.is_empty():
			address = DEFAULT_BP_ADDRESS
		_set_status("● CONNECTING…", UITheme.PURPLE_TEXT)
		_connect_btn.disabled = true
		ButtplugService.ConnectToIntiface(address)


func _on_scan_pressed() -> void:
	_set_status("● SCANNING…", UITheme.PURPLE_TEXT)
	_scan_btn.disabled = true
	ButtplugService.StartScan()


func _on_bp_connected() -> void:
	_is_connected = true
	_set_connected_ui(true)
	_apply_device_families()  # a connected device always shows in full


func _on_bp_disconnected() -> void:
	_is_connected = false
	_device_dropdown.clear()
	_device_dropdown.disabled = true
	_set_connected_ui(false)
	_show_disconnect_status(_set_status, _intiface_disconnect_requested)
	_intiface_disconnect_requested = false
	_refresh_routing_cards()


func _on_bp_device_added(name: String, _index: int) -> void:
	_device_dropdown.add_item(name)
	_device_dropdown.disabled = false
	if name == SettingsService.get_selected_device():
		_device_dropdown.selected = _device_dropdown.item_count - 1
	_refresh_routing_cards()


func _on_device_selected(index: int) -> void:
	var name: String = _device_dropdown.get_item_text(index)
	SettingsService.set_selected_device(name)
	SettingsService.save()


func _restore_device_selection(device_name: String) -> void:
	if device_name.is_empty():
		return
	for i: int in _device_dropdown.item_count:
		if _device_dropdown.get_item_text(i) == device_name:
			_device_dropdown.selected = i
			return


func _on_bp_device_removed(index: int) -> void:
	for i: int in _device_dropdown.item_count:
		if _device_dropdown.get_item_id(i) == index:
			_device_dropdown.remove_item(i)
			break
	var no_devices: bool = _device_dropdown.item_count == 0
	_device_dropdown.disabled = no_devices
	_refresh_routing_cards()


func _on_bp_scan_finished() -> void:
	_scan_btn.disabled = false
	var count: int = _device_dropdown.item_count
	if count > 0:
		_set_status(
			(
				"✓ %d DEVICE%s FOUND" % [count, "S" if count > 1 else ""]
				+ _stroker_note(DeviceRouting.BP_BACKEND)
			),
			UITheme.OK
		)
	else:
		_set_status("✕ NO DEVICES FOUND", UITheme.ERROR)


func _on_bp_error(message: String) -> void:
	_connect_btn.disabled = false
	_set_status("✕ ERROR: " + message.left(60).to_upper(), UITheme.ERROR)
	_is_connected = false
	_set_connected_ui(false)


# ---------------------------------------------------------------------------
# Device routing (multi-device): device cards + per-actuator source assignment.
# ---------------------------------------------------------------------------


# IF THE STROKER DISCONNECTS: whether a round pauses by itself when the stroker drops, or plays on.
func _stroker_drop_setting_row() -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label: Label = Label.new()
	label.text = "IF THE STROKER DISCONNECTS"
	_style_label(label, UITheme.WHITE_SOFT, 12, false)
	row.add_child(label)
	var choice: OptionButton = OptionButton.new()
	choice.add_item("Pause the round")
	choice.add_item("Keep playing")
	choice.selected = 0 if SettingsService.get_pause_on_stroker_drop() else 1
	choice.tooltip_text = (
		UITheme
		. wrap_tip(
			"Pause the round: when your stroker drops mid-round, the round stops by itself until it is back, at no cost to your score. Keep playing: the round carries on, and a banner names the device."
		)
	)
	UITheme.style_option_button(choice)
	choice.item_selected.connect(_on_stroker_drop_setting_picked)
	row.add_child(choice)
	return row


func _on_stroker_drop_setting_picked(index: int) -> void:
	SettingsService.set_pause_on_stroker_drop(index == 0)
	SettingsService.save()


func _build_routing_section() -> void:
	# The routing UI supersedes the old output-mode dropdown + single device picker.
	var vbox_path: String = "ContentPanel/ContentScroll/MarginWrapper/ContentVBox/"
	(get_node(vbox_path + "OutputSection") as Control).visible = false
	(get_node(vbox_path + "IntifaceSection/DeviceRow") as Control).visible = false

	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	_content_vbox.add_child(section)
	_routing_section = section

	var header: Label = Label.new()
	header.text = "DEVICE ROUTING"
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)

	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)

	_stroker_summary_lbl = Label.new()
	_style_label(_stroker_summary_lbl, UITheme.CYAN, 12, false)
	section.add_child(_stroker_summary_lbl)
	section.add_child(_stroker_drop_setting_row())

	# TIMING gathers sync calibration and every device's delay, once spread over three sections.
	_timing_section = _make_section("TIMING")
	var timing: VBoxContainer = _timing_section

	# The delay sliders below are the only settings on this screen that can't be judged by looking at
	# them. This opens something to judge them against.
	var calibrate: Button = Button.new()
	calibrate.text = "◎  CALIBRATE SYNC"
	calibrate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	# The page's main action, so it wears the primary look (bright accent, full size) that SAVE JOURNEY
	# and PLAY use, not the small secondary one.
	_style_button(calibrate, UITheme.PURPLE_BRIGHT)
	calibrate.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"Plays a slow, full-range stroke on your stroker and draws the same stroke on screen, so "
				+ "the delay can be set by comparing the two instead of guessing at it."
			)
		)
	)
	calibrate.pressed.connect(_open_sync_calibration)
	timing.add_child(calibrate)

	var d_intiface: Dictionary = _add_delay_row(
		_timing_rows_of(timing, MyDevices.INTIFACE),
		"Intiface delay",
		(
			tr(
				"Timing offset for Buttplug / Intiface devices, in milliseconds. Positive = the device "
			)
			+ tr(
				"fires later, negative = earlier. Adjust until the device lines up with the video. "
			)
			+ tr("Can also be nudged live during play.")
		)
	)
	_intiface_delay_slider = d_intiface["slider"]
	_intiface_delay_lbl = d_intiface["value"]
	var d_serial: Dictionary = _add_delay_row(
		_timing_rows_of(timing, MyDevices.SERIAL),
		"Serial delay",
		(
			tr(
				"Timing offset for the serial (T-code) stroker, in milliseconds. Positive = the device "
			)
			+ tr(
				"fires later, negative = earlier. Adjust until the stroker lines up with the video. "
			)
			+ tr("Can also be nudged live during play.")
		)
	)
	_serial_delay_slider = d_serial["slider"]
	_serial_delay_lbl = d_serial["value"]

	# Kept on the instance, not local: the sync calibration writes this same setting and
	# _reread_delay_sliders has to be able to put the new value back on the slider when it closes.
	var d_handy: Dictionary = _add_delay_row(
		_timing_rows_of(timing, MyDevices.HANDY),
		"Handy delay",
		(
			tr(
				"Timing offset for the Handy over WiFi, in milliseconds. Positive = the device fires "
			)
			+ tr("later, negative = earlier.")
		)
	)
	_handy_delay_slider = d_handy["slider"]
	_handy_delay_lbl = d_handy["value"]
	_handy_delay_slider.value = SettingsService.get_handy_delay_ms()
	_handy_delay_lbl.text = "%d ms" % SettingsService.get_handy_delay_ms()
	_handy_delay_slider.value_changed.connect(
		func(v: float) -> void:
			_handy_delay_lbl.text = "%d ms" % roundi(v)
			SettingsService.set_handy_delay_ms(roundi(v))
			SettingsService.save()
	)

	if AutoblowService.available():
		var d_autoblow: Dictionary = _add_delay_row(
			_timing_rows_of(timing, MyDevices.AUTOBLOW),
			"Autoblow delay",
			"Timing offset for an Autoblow over WiFi, in milliseconds. Positive = the device fires later, negative = earlier."
		)
		_autoblow_delay_slider = d_autoblow["slider"]
		_autoblow_delay_lbl = d_autoblow["value"]
		_autoblow_delay_slider.value = SettingsService.get_autoblow_delay_ms()
		_autoblow_delay_lbl.text = "%d ms" % SettingsService.get_autoblow_delay_ms()
		_autoblow_delay_slider.value_changed.connect(
			func(v: float) -> void:
				_autoblow_delay_lbl.text = "%d ms" % roundi(v)
				SettingsService.set_autoblow_delay_ms(roundi(v))
				SettingsService.save()
				AutoblowService.apply_delay()
		)

	# Serial stroke smoothing (the T-code interp interval factor) — a per-device/firmware tuning for
	# the OSR/SR6 stream. Same row shape as the delays, but a ×factor rather than milliseconds.
	var d_interp: Dictionary = _add_factor_row(
		_timing_rows_of(timing, MyDevices.SERIAL),
		"Serial smoothing",
		(
			tr(
				"How smoothly motion is streamed to a T-code stroker (OSR2 / SR6). Higher = smoother, "
			)
			+ tr(
				"more fluid strokes; lower = snappier but can look steppy on fast sections. The best "
			)
			+ tr(
				"value depends on your device — raise it if the motion looks choppy, lower it if it "
			)
			+ tr("feels laggy or soft.")
		)
	)
	_serial_interp_slider = d_interp["slider"]
	_serial_interp_lbl = d_interp["value"]

	_routing_cards_vbox = VBoxContainer.new()
	_routing_cards_vbox.add_theme_constant_override("separation", 8)
	section.add_child(_routing_cards_vbox)

	var hint: Label = Label.new()
	hint.text = "The stroker you connect is used by itself; with more than one connected, press USE AS STROKER on the one to use. Map each vibrator below; constrict runs automatically from stroke activity."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(hint)
	_build_oscillate_section()

	# Seed sliders BEFORE connecting so setup doesn't fire the change handlers.
	_intiface_delay_slider.value = SettingsService.get_intiface_delay_ms()
	_intiface_delay_lbl.text = "%d ms" % SettingsService.get_intiface_delay_ms()
	_serial_delay_slider.value = SettingsService.get_serial_delay_ms()
	_serial_delay_lbl.text = "%d ms" % SettingsService.get_serial_delay_ms()
	_serial_interp_slider.value = SettingsService.get_serial_interp_factor()
	_serial_interp_lbl.text = "%.1f×" % SettingsService.get_serial_interp_factor()
	_intiface_delay_slider.value_changed.connect(_on_intiface_delay_changed)
	_serial_delay_slider.value_changed.connect(_on_serial_delay_changed)
	_serial_interp_slider.value_changed.connect(_on_serial_interp_changed)
	_refresh_routing_cards()


# Opens the sync calibration over the whole Options screen. Parented here rather than to a tab so it
# survives a tab switch and can cover everything behind it.
func _open_sync_calibration() -> void:
	var screen: SyncCalibrationScreen = SyncCalibrationScreen.new()
	screen.closed.connect(_reread_delay_sliders)
	add_child(screen)


# The calibration writes the very settings these sliders display, so they have to be re-read when it
# closes — otherwise Options shows a number that is no longer the one in use. Signal-free, so a
# refreshed value can't fire the change handlers back at the device.
func _reread_delay_sliders() -> void:
	_intiface_delay_slider.set_value_no_signal(SettingsService.get_intiface_delay_ms())
	_intiface_delay_lbl.text = "%d ms" % SettingsService.get_intiface_delay_ms()
	_serial_delay_slider.set_value_no_signal(SettingsService.get_serial_delay_ms())
	_serial_delay_lbl.text = "%d ms" % SettingsService.get_serial_delay_ms()
	if _handy_delay_slider != null:
		_handy_delay_slider.set_value_no_signal(SettingsService.get_handy_delay_ms())
		_handy_delay_lbl.text = "%d ms" % SettingsService.get_handy_delay_ms()
	if _autoblow_delay_slider != null:
		_autoblow_delay_slider.set_value_no_signal(SettingsService.get_autoblow_delay_ms())
		_autoblow_delay_lbl.text = "%d ms" % SettingsService.get_autoblow_delay_ms()


# ── The Handy (direct WiFi) ──────────────────────────────────────────────────


# Connection-key setup for driving The Handy through its official v3 streaming
# API (HSP) — no Intiface needed. Includes the plain-language disclosure this
# mode demands: motion routes through Handy's cloud (needs internet, FW4+).
func _build_handy_section() -> void:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	_content_vbox.add_child(section)
	_handy_section = section  # tracked so _on_tab_changed can scope it to CONNECTION

	var header: Label = Label.new()
	header.text = "THE HANDY (WIFI — NO INTIFACE)"
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)

	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)

	var key_row: HBoxContainer = HBoxContainer.new()
	key_row.add_theme_constant_override("separation", 16)
	section.add_child(key_row)

	var key_lbl: Label = Label.new()
	key_lbl.text = "Connection key"
	key_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(key_lbl, UITheme.WHITE_SOFT, 14, false)
	key_row.add_child(key_lbl)

	var key_edit: LineEdit = LineEdit.new()
	key_edit.placeholder_text = "From the Handy app: Settings → Connection Key"
	key_edit.text = SettingsService.get_handy_connection_key()
	key_edit.secret = true  # the key controls the device, so mask it like the Autoblow token
	key_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_line_edit(key_edit)
	key_row.add_child(key_edit)

	_handy_status_lbl = Label.new()
	_style_label(_handy_status_lbl, UITheme.PURPLE_TEXT, 11, true)  # size + uppercase; colour set per state
	key_row.add_child(_handy_status_lbl)
	# Reflect the LIVE connection state (the service holds it across rounds) instead of always starting at
	# "Not checked" — reopening Options mid-session now shows you're still connected.
	_refresh_handy_status()
	# Keep it live while Options is open (connection_changed fires on connect / test / round start). The node
	# frees on close, so Godot drops this connection automatically; the guard avoids a double-connect on a
	# tab rebuild.
	if not HandyService.connection_changed.is_connected(_on_handy_connection_changed):
		HandyService.connection_changed.connect(_on_handy_connection_changed)

	var connect_btn: Button = UITheme.make_icon_btn("CONNECT", false, UITheme.CYAN)
	connect_btn.tooltip_text = "Save the key and check the device through Handy's servers"
	key_row.add_child(connect_btn)
	connect_btn.pressed.connect(
		func() -> void:
			SettingsService.set_handy_connection_key(key_edit.text)
			SettingsService.save()
			_refresh_routing_cards()  # the routing card appears once a key exists
			_apply_device_families()
			_set_handy_status("Checking…", UITheme.PURPLE_TEXT)
			var ok: bool = await HandyService.connect_and_sync()
			(
				_refresh_handy_status()
				if ok
				else _set_handy_status("✕ Not reachable", UITheme.STATUS_ERROR)
			)
	)

	# Fires a quick stroke so you can physically confirm the device is reachable (a cloud "connected" alone
	# tells you nothing reached the hardware).
	var test_btn: Button = UITheme.make_icon_btn("TEST", false, UITheme.PURPLE_BRIGHT)
	test_btn.tooltip_text = "Send a short stroke to confirm the device responds"
	key_row.add_child(test_btn)
	test_btn.pressed.connect(
		func() -> void:
			if not HandyService.is_connected_ok():
				_set_handy_status("Connect first", UITheme.PURPLE_TEXT)
				return
			_set_handy_status("Testing…", UITheme.PURPLE_TEXT)
			var ok: bool = await HandyService.test_stroke()
			if ok:
				_set_handy_status("✓ Stroke sent", UITheme.SUCCESS)
			else:
				_set_handy_status("✕ Test failed", UITheme.STATUS_ERROR)
	)

	# Its delay is under TIMING, with the other devices'.

	var disclosure: Label = Label.new()
	disclosure.text = (
		"Direct Handy mode streams motion through Handy's cloud service "
		+ "(handyfeeling.com) and needs an internet connection. Requires Handy "
		+ "firmware 4+. Stroke-modifying items, curses, boss effects, and your "
		+ "stroke range all reach the device; a change made mid-round takes effect "
		+ "a fraction of a second later."
	)
	disclosure.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(disclosure, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(disclosure)


# ── Autoblow Ultra / Vacuglide (WiFi, experimental) ─────────────────────────


func _build_autoblow_section() -> void:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	_content_vbox.add_child(section)
	_autoblow_section = section

	var header: Label = Label.new()
	header.text = "AUTOBLOW ULTRA / VACUGLIDE (WIFI)"
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)

	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)

	var token_row: HBoxContainer = HBoxContainer.new()
	token_row.add_theme_constant_override("separation", 16)
	section.add_child(token_row)

	var token_lbl: Label = Label.new()
	token_lbl.text = "Device token"
	token_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(token_lbl, UITheme.WHITE_SOFT, 14, false)
	token_row.add_child(token_lbl)

	var token_edit: LineEdit = LineEdit.new()
	token_edit.placeholder_text = "From Autoblow's online setup for your device"
	token_edit.text = SettingsService.get_autoblow_token()
	token_edit.secret = true  # a device token controls the device; it isn't shown over a shoulder
	token_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_line_edit(token_edit)
	token_row.add_child(token_edit)

	_autoblow_status_lbl = Label.new()
	_style_label(_autoblow_status_lbl, UITheme.PURPLE_TEXT, 11, true)
	token_row.add_child(_autoblow_status_lbl)
	_refresh_autoblow_status()
	if not AutoblowService.connection_changed.is_connected(_on_autoblow_connection_changed):
		AutoblowService.connection_changed.connect(_on_autoblow_connection_changed)

	var connect_btn: Button = UITheme.make_icon_btn("CONNECT", false, UITheme.CYAN)
	connect_btn.tooltip_text = "Save the token and look for the device through Autoblow's servers"
	token_row.add_child(connect_btn)
	connect_btn.pressed.connect(
		func() -> void:
			SettingsService.set_autoblow_token(token_edit.text)
			SettingsService.save()
			_refresh_routing_cards()  # the routing card appears once a token exists
			_apply_device_families()
			_set_autoblow_status("Checking…", UITheme.PURPLE_TEXT)
			var ok: bool = await AutoblowService.connect_and_check()
			(
				_refresh_autoblow_status()
				if ok
				else _set_autoblow_status("✕ Not reachable", UITheme.STATUS_ERROR)
			)
	)

	var test_btn: Button = UITheme.make_icon_btn("TEST", false, UITheme.PURPLE_BRIGHT)
	test_btn.tooltip_text = "Run the device briefly to confirm it responds"
	token_row.add_child(test_btn)
	test_btn.pressed.connect(
		func() -> void:
			if not AutoblowService.is_connected_ok():
				_set_autoblow_status("Connect first", UITheme.PURPLE_TEXT)
				return
			_set_autoblow_status("Testing…", UITheme.PURPLE_TEXT)
			if await AutoblowService.test_stroke():
				_set_autoblow_status("✓ Sent", UITheme.SUCCESS)
			else:
				_set_autoblow_status("✕ Test failed", UITheme.STATUS_ERROR)
	)

	var disclosure: Label = Label.new()
	disclosure.text = (
		"Plays each round's script through Autoblow's cloud "
		+ "service (autoblowapi.com) and needs an internet connection; turn on the device's online mode first. "
		+ "The whole script is uploaded at the start of a round, so the device joins a moment after the video. "
		+ "Stroke items, curses and your stroke range reach it, landing a second or two after a change."
	)
	disclosure.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(disclosure, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(disclosure)


func _set_autoblow_status(text: String, color: Color) -> void:
	if is_instance_valid(_autoblow_status_lbl):
		_autoblow_status_lbl.text = text
		_autoblow_status_lbl.add_theme_color_override("font_color", color)


func _refresh_autoblow_status() -> void:
	# Idle lines (no token, a token not yet checked) are neutral, like the other sections' NOT CONNECTED.
	if SettingsService.get_autoblow_token() == "":
		_set_autoblow_status("No token set", UITheme.TEXT_HINT)
	elif AutoblowService.is_connected_ok():
		_set_autoblow_status(
			"✓ " + AutoblowService.device_name() + _stroker_note(DeviceRouting.AUTOBLOW_TARGET),
			UITheme.SUCCESS
		)
	else:
		_set_autoblow_status("Not connected · token saved", UITheme.TEXT_HINT)


func _on_autoblow_connection_changed(connected: bool) -> void:
	if connected:
		_refresh_autoblow_status()
		_apply_device_families()  # a connected device always shows in full
	else:
		_set_autoblow_status("✕ Not reachable", UITheme.STATUS_ERROR)


# ---------------------------------------------------------------------------
# restim (e-stim) section — network T-code over WebSocket
# ---------------------------------------------------------------------------


func _build_restim_section() -> void:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	_content_vbox.add_child(section)
	_restim_section = section

	var header: Label = Label.new()
	header.text = "RESTIM (E-STIM)"
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)

	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)

	# Address is two fields (server + path) so the endpoint path can't be missed.
	_restim_server_input = _add_restim_text_row(section, "Server", "ws://127.0.0.1:12346")
	_restim_path_input = _add_restim_text_row(section, "Path", "/tcode")

	var auto_row: HBoxContainer = HBoxContainer.new()
	auto_row.add_theme_constant_override("separation", 16)
	section.add_child(auto_row)
	var auto_lbl: Label = Label.new()
	auto_lbl.text = "Auto-connect on launch"
	auto_lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(auto_lbl, UITheme.WHITE_SOFT, 14, false)
	auto_row.add_child(auto_lbl)
	_restim_auto_toggle = Button.new()
	_restim_auto_toggle.toggle_mode = true
	auto_row.add_child(_restim_auto_toggle)

	var conn_row: HBoxContainer = HBoxContainer.new()
	conn_row.add_theme_constant_override("separation", 16)
	section.add_child(conn_row)
	_restim_connect_btn = Button.new()
	_style_connect_button(_restim_connect_btn, false)
	conn_row.add_child(_restim_connect_btn)
	_restim_status_lbl = Label.new()
	_style_label(_restim_status_lbl, UITheme.TEXT_HINT, 12, true)
	conn_row.add_child(_restim_status_lbl)

	var hint: Label = Label.new()
	hint.text = "Streams the round's funscripts to restim as E-Stim Full T-code over WebSocket. Connecting turns the serial device off. Per-axis levels (Volume, Alpha/Beta, Carrier, Pulse, Vibration) live under E-STIM DEVICE on the Device tab."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(hint)

	# Seed controls BEFORE connecting handlers so setup doesn't fire saves.
	_restim_server_input.text = SettingsService.get_restim_server()
	_restim_path_input.text = SettingsService.get_restim_path()
	var auto_on: bool = SettingsService.get_restim_auto_connect()
	_restim_auto_toggle.button_pressed = auto_on
	_style_toggle(_restim_auto_toggle, auto_on)

	_restim_server_input.text_changed.connect(
		func(t: String) -> void:
			SettingsService.set_restim_server(t)
			SettingsService.save()
	)
	_restim_path_input.text_changed.connect(
		func(t: String) -> void:
			SettingsService.set_restim_path(t)
			SettingsService.save()
	)
	_restim_auto_toggle.toggled.connect(_on_restim_auto_toggled)
	_restim_connect_btn.pressed.connect(_on_restim_connect_pressed)

	RestimService.connect("Connected", _on_restim_connected)
	RestimService.connect("Disconnected", _on_restim_disconnected)
	RestimService.connect("ErrorOccurred", _on_restim_error)

	_sync_restim_state()


# Per-axis e-stim levels. Deliberately on the DEVICES tab rather than CONNECTION:
# these are ongoing output tuning (the same kind of thing as the T-code ranges
# above them), not part of getting connected. Each row seeds and saves itself.
# Collapsed by default: it is 18 sliders only an e-stim owner needs, and left open it
# buried everything below it on the tab.
func _build_restim_axes_section() -> void:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	_content_vbox.add_child(section)
	_restim_axes_section = section

	var header: Label = Label.new()
	header.text = "E-STIM DEVICE"
	_style_label(header, UITheme.PURPLE_BRIGHT, 13, true)
	section.add_child(header)

	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", _make_separator_style())
	section.add_child(divider)

	# Always visible, so a player without restim can tell at a glance this isn't for them.
	var summary: Label = Label.new()
	summary.text = (
		"Output levels for restim: Volume, Alpha/Beta, Carrier, Pulse and Vibration. Only needed "
		+ "with an e-stim device connected."
	)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(summary, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	section.add_child(summary)

	# Full-width and bordered — the builder's expander look — so the closed section is still obvious.
	for group: Array in RESTIM_AXIS_GROUPS:
		_restim_axis_count += (group[1] as Array).size()
	_restim_axes_toggle = Button.new()
	_restim_axes_toggle.toggle_mode = true
	_restim_axes_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_restim_axes_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_child(_restim_axes_toggle)

	_restim_axes_body = VBoxContainer.new()
	_restim_axes_body.add_theme_constant_override("separation", 10)
	section.add_child(_restim_axes_body)
	_restim_axes_toggle.toggled.connect(_set_restim_axes_open)
	_set_restim_axes_open(false)

	var hint: Label = Label.new()
	hint.text = "Motion axes (Alpha/Beta/Carrier/Pulse-freq/Vib1) follow their funscripts when a round provides them; these sliders set every other axis. Raise Volume — at 0 restim is silent. Changes apply live to a connected session."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_restim_axes_body.add_child(hint)

	for group: Array in RESTIM_AXIS_GROUPS:
		var group_lbl: Label = Label.new()
		group_lbl.text = str(group[0])
		_style_label(group_lbl, UITheme.CYAN, 11, true)
		_restim_axes_body.add_child(group_lbl)
		for entry: Array in group[1]:
			_add_restim_axis_row(_restim_axes_body, str(entry[0]), str(entry[1]))


# ── MY DEVICES / OTHER DEVICES ───────────────────────────────────────────────


# MY DEVICES at the top of CONNECTION (one tick per family) and OTHER DEVICES at its bottom: a closed
# expander, the restim levels' look, that holds the sections of the families not shown. Where each
# section sits, and what DEVICES and TIMING show, is _apply_device_families' job.
func _build_my_devices_sections() -> void:
	_my_devices_section = _make_section("MY DEVICES")
	var ticks_row: HFlowContainer = HFlowContainer.new()
	ticks_row.add_theme_constant_override("h_separation", 10)
	ticks_row.add_theme_constant_override("v_separation", 8)
	_my_devices_section.add_child(ticks_row)
	var ticked: Array = _my_device_ticks_on_open()
	for family: String in MyDevices.FAMILIES:
		if family == MyDevices.AUTOBLOW and not AutoblowService.available():
			continue  # this build drives no Autoblow, so it has no section to fold
		var tick: Button = Button.new()
		tick.toggle_mode = true
		tick.button_pressed = ticked.has(family)
		tick.focus_mode = Control.FOCUS_ALL
		_style_my_device_tick(tick, family)
		tick.toggled.connect(_on_my_device_ticked.bind(tick, family))
		ticks_row.add_child(tick)
		_my_device_ticks[family] = tick
	var hint: Label = Label.new()
	hint.text = "Tick what you own. The rest is folded away under OTHER DEVICES."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(400, 0)  # an autowrap label with no width grows tall
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_my_devices_section.add_child(hint)

	_other_devices_section = VBoxContainer.new()
	_other_devices_section.add_theme_constant_override("separation", 10)
	_content_vbox.add_child(_other_devices_section)
	_other_devices_toggle = Button.new()
	_other_devices_toggle.toggle_mode = true
	_other_devices_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_other_devices_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_other_devices_section.add_child(_other_devices_toggle)
	_other_devices_body = VBoxContainer.new()
	# The gap the content column leaves between sections, so folded sections read as they do outside.
	_other_devices_body.add_theme_constant_override(
		"separation", _content_vbox.get_theme_constant("separation")
	)
	_other_devices_section.add_child(_other_devices_body)
	_other_devices_toggle.toggled.connect(_set_other_devices_open)
	_set_other_devices_open(false)


# The ticks Options opens with. A player who has never touched them gets them worked out once from what
# is set up, and saved; with nothing set up they stay unsaved and empty, which shows everything, and are
# worked out again next time.
func _my_device_ticks_on_open() -> Array:
	if SettingsService.has_my_devices():
		return SettingsService.get_my_devices()
	var auto_connect: Array = []
	if SettingsService.get_intiface_auto_connect():
		auto_connect.append(MyDevices.INTIFACE)
	if SettingsService.get_serial_auto_connect():
		auto_connect.append(MyDevices.SERIAL)
	if SettingsService.get_restim_auto_connect():
		auto_connect.append(MyDevices.RESTIM)
	var derived: Array = MyDevices.derive(
		_families_in_use(), auto_connect, _families_with_a_saved_key()
	)
	if not derived.is_empty():
		SettingsService.set_my_devices(derived)
		SettingsService.save()
	return derived


# Families that must show whatever the ticks say: connected now, or the current stroker's.
func _families_in_use() -> Array:
	var connected: Array = []
	if ButtplugService.BpConnected:
		connected.append(MyDevices.INTIFACE)
	if SerialDeviceService.SerialConnected:
		connected.append(MyDevices.SERIAL)
	if HandyService.is_connected_ok():
		connected.append(MyDevices.HANDY)
	if AutoblowService.available() and AutoblowService.is_connected_ok():
		connected.append(MyDevices.AUTOBLOW)
	if RestimService.RestimConnected:
		connected.append(MyDevices.RESTIM)
	var stroke_family: String = MyDevices.family_of_stroke_target(
		SettingsService.get_stroke_target()
	)
	return MyDevices.in_use(connected, stroke_family)


# The cloud devices whose key or token is saved. They count as set up when the ticks are first worked
# out, but a saved key alone does not keep an unticked section on the page.
func _families_with_a_saved_key() -> Array:
	var with_saved_key: Array = []
	if SettingsService.get_handy_connection_key() != "":
		with_saved_key.append(MyDevices.HANDY)
	if AutoblowService.available() and SettingsService.get_autoblow_token() != "":
		with_saved_key.append(MyDevices.AUTOBLOW)
	return with_saved_key


# A tick is a button with the family's name on it; ✓ marks a ticked one, so it does not rest on colour alone.
func _style_my_device_tick(tick: Button, family: String) -> void:
	_style_tick_button(tick, tick.button_pressed)
	var family_label: String = str(MyDevices.TICK_LABELS.get(family, family.to_upper()))
	tick.text = ("✓ " + family_label) if tick.button_pressed else family_label


func _on_my_device_ticked(_pressed: bool, tick: Button, family: String) -> void:
	_style_my_device_tick(tick, family)
	var ticked: Array = []
	for each_family: String in _my_device_ticks:
		if (_my_device_ticks[each_family] as Button).button_pressed:
			ticked.append(each_family)
	SettingsService.set_my_devices(ticked)
	SettingsService.save()
	_apply_device_families()


func _set_other_devices_open(open: bool) -> void:
	_other_devices_body.visible = open
	var folded: int = _other_devices_body.get_child_count()
	_other_devices_toggle.text = (
		tr("▾  OTHER DEVICES") if open else tr("▸  OTHER DEVICES (%d)") % folded
	)
	UITheme.style_button(
		_other_devices_toggle, UITheme.PURPLE_BRIGHT if open else UITheme.PURPLE_MID
	)


# Puts what MY DEVICES says on screen, without rebuilding anything (status labels the services update stay
# the same nodes): each family's CONNECTION section moves into OTHER DEVICES or back out, in CONNECTION's
# order; its DEVICES sections, TIMING rows and routing cards show or hide. Display only — nothing is
# connected, disconnected or changed. Called on open, on a tick, and when a device connects (a working
# device is never hidden; one that disconnects stays where it is until the next open or tick).
func _apply_device_families() -> void:
	if _my_devices_section == null:
		return
	var ticked: Array = SettingsService.get_my_devices() if SettingsService.has_my_devices() else []
	_shown_families = MyDevices.shown(ticked, _families_in_use())
	var shown_sections: Array = []
	var folded_sections: Array = []
	for family: String in MyDevices.FAMILIES:
		var section: Control = _connection_section_of(family)
		if section == null:
			continue
		if bool(_shown_families[family]):
			shown_sections.append(section)
		else:
			folded_sections.append(section)
	# Shown sections straight after MY DEVICES, then OTHER DEVICES; folded ones inside it, same order.
	var next_index: int = _my_devices_section.get_index() + 1
	for section: Control in shown_sections + [_other_devices_section]:
		if section.get_parent() != _content_vbox:
			section.reparent(_content_vbox, false)
		_content_vbox.move_child(section, next_index)
		next_index += 1
	for index: int in folded_sections.size():
		var folded: Control = folded_sections[index]
		if folded.get_parent() != _other_devices_body:
			folded.reparent(_other_devices_body, false)
		_other_devices_body.move_child(folded, index)
	_set_other_devices_open(_other_devices_toggle.button_pressed)
	for family: String in _family_timing_rows:
		for rows: Control in _family_timing_rows[family]:
			rows.visible = bool(_shown_families.get(family, true))
	if _routing_cards_vbox != null:
		for card: Node in _routing_cards_vbox.get_children():
			if card is Control and card.has_meta(ROUTING_CARD_FAMILY_META):
				var family: String = str(card.get_meta(ROUTING_CARD_FAMILY_META))
				(card as Control).visible = bool(_shown_families.get(family, true))
	if _tab_bar != null:
		_show_sections_of_tab(_tab_bar.current_tab)


# A family's section on CONNECTION, or null where this build has none (Autoblow).
func _connection_section_of(family: String) -> Control:
	var sections: Dictionary = {
		MyDevices.INTIFACE: _intiface_section,
		MyDevices.SERIAL: _serial_section,
		MyDevices.HANDY: _handy_section,
		MyDevices.AUTOBLOW: _autoblow_section,
		MyDevices.RESTIM: _restim_section,
	}
	return sections.get(family) as Control


func _set_restim_axes_open(open: bool) -> void:
	_restim_axes_body.visible = open
	_restim_axes_toggle.text = (
		tr("▾  HIDE E-STIM LEVELS")
		if open
		else tr("▸  SHOW E-STIM LEVELS (%d)") % _restim_axis_count
	)
	UITheme.style_button(_restim_axes_toggle, UITheme.PURPLE_BRIGHT if open else UITheme.PURPLE_MID)


func _add_restim_text_row(
	parent: VBoxContainer, label_text: String, placeholder: String
) -> LineEdit:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(lbl, UITheme.WHITE_SOFT, 14, false)
	row.add_child(lbl)

	var edit: LineEdit = LineEdit.new()
	edit.placeholder_text = placeholder
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_line_edit(edit)
	row.add_child(edit)
	return edit


func _add_restim_axis_row(parent: VBoxContainer, axis: String, label_text: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(lbl, UITheme.WHITE_SOFT, 13, false)
	row.add_child(lbl)

	var slider: HSlider = HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 1
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(slider)
	row.add_child(slider)

	var value_lbl: Label = Label.new()
	value_lbl.custom_minimum_size = Vector2(VALUE_LABEL_W, 0)
	_style_label(value_lbl, UITheme.PURPLE_TEXT, 11, true)
	row.add_child(value_lbl)

	var initial: int = SettingsService.get_restim_axis(axis)
	slider.value = initial
	value_lbl.text = "%d%%" % initial

	slider.value_changed.connect(
		func(v: float) -> void:
			var iv: int = roundi(v)
			value_lbl.text = "%d%%" % iv
			SettingsService.set_restim_axis(axis, iv)
			SettingsService.save()
			FunscriptPlayer.SetRestimAxisValue(axis, iv)
	)

	_restim_axis_sliders[axis] = slider
	_restim_axis_value_lbls[axis] = value_lbl


func _on_restim_auto_toggled(pressed: bool) -> void:
	_style_toggle(_restim_auto_toggle, pressed)
	SettingsService.set_restim_auto_connect(pressed)
	SettingsService.save()


func _on_restim_connect_pressed() -> void:
	if RestimService.RestimConnected:
		_restim_disconnect_requested = true
		RestimService.Disconnect()
		return

	var server: String = _restim_server_input.text.strip_edges()
	if server.is_empty():
		_set_restim_status("✕ NO SERVER", UITheme.ERROR)
		return
	var path: String = _restim_path_input.text.strip_edges()
	var addr: String = server.trim_suffix("/")
	if not path.is_empty():
		if not path.begins_with("/"):
			path = "/" + path
		addr += path

	_set_restim_status("● CONNECTING…", UITheme.PURPLE_TEXT)
	_restim_connect_btn.disabled = true
	RestimService.Connect(addr)


func _on_restim_connected() -> void:
	_restim_connect_btn.disabled = false
	_set_restim_status("✓ CONNECTED", UITheme.OK)
	_style_connect_button(_restim_connect_btn, true)
	FunscriptPlayer.SendRestimManualState()
	# restim turns the serial device off on connect — refresh the serial UI to match.
	_sync_serial_state()
	_apply_device_families()  # a connected device always shows in full


func _on_restim_disconnected() -> void:
	_restim_connect_btn.disabled = false
	_show_disconnect_status(_set_restim_status, _restim_disconnect_requested)
	_restim_disconnect_requested = false
	_style_connect_button(_restim_connect_btn, false)


func _on_restim_error(message: String) -> void:
	_restim_connect_btn.disabled = false
	_set_restim_status("✕ ERROR: " + message.left(60).to_upper(), UITheme.ERROR)


func _set_restim_status(text: String, color: Color) -> void:
	_restim_status_lbl.text = text
	_restim_status_lbl.add_theme_color_override("font_color", color)


func _sync_restim_state() -> void:
	if RestimService.RestimConnected:
		_set_restim_status("✓ CONNECTED", UITheme.OK)
		_style_connect_button(_restim_connect_btn, true)
	else:
		_set_restim_status(STATUS_NOT_CONNECTED, UITheme.TEXT_HINT)
		_style_connect_button(_restim_connect_btn, false)


# Sets the Handy status line's text + colour together (green ● for good, red ✕ for bad, neutral purple for
# pending). Central point so every state stays consistent.
func _set_handy_status(text: String, color: Color) -> void:
	if is_instance_valid(_handy_status_lbl):
		_handy_status_lbl.text = text
		_handy_status_lbl.add_theme_color_override("font_color", color)


# Paints the status line from the LIVE state: no key → prompt; connected → green ● Connected; else unverified.
func _refresh_handy_status() -> void:
	# Idle lines (no key, a key not yet checked) are neutral, like the other sections' NOT CONNECTED.
	if SettingsService.get_handy_connection_key() == "":
		_set_handy_status("No key set", UITheme.TEXT_HINT)
	elif HandyService.is_connected_ok():
		_set_handy_status(
			"✓ Connected" + _stroker_note(DeviceRouting.HANDY_TARGET), UITheme.SUCCESS
		)
	else:
		_set_handy_status("Not connected · key saved", UITheme.TEXT_HINT)


# Keeps the Options status label in step with the live connection (connect / test / round-start all flip it).
func _on_handy_connection_changed(connected: bool) -> void:
	if connected:
		_refresh_handy_status()
		_apply_device_families()  # a connected device always shows in full
	else:
		_set_handy_status("✕ Not reachable", UITheme.STATUS_ERROR)


# A new holder under TIMING for rows that only `family` uses (a row and its hint go in together), so MY
# DEVICES can hide them as one. Spaced like the section itself, so the page reads exactly as before.
func _timing_rows_of(timing: VBoxContainer, family: String) -> VBoxContainer:
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override("separation", timing.get_theme_constant("separation"))
	timing.add_child(rows)
	if not _family_timing_rows.has(family):
		_family_timing_rows[family] = []
	(_family_timing_rows[family] as Array).append(rows)
	return rows


func _add_delay_row(parent: VBoxContainer, label_text: String, tip: String = "") -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = label_text
	if tip != "":
		lbl.tooltip_text = UITheme.wrap_tip(tip)
	lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(lbl, UITheme.WHITE_SOFT, 14, false)
	row.add_child(lbl)

	var slider: HSlider = HSlider.new()
	slider.min_value = -2000
	slider.max_value = 2000
	slider.step = 10
	if tip != "":
		slider.tooltip_text = UITheme.wrap_tip(tip)  # on the slider too — a Label often won't show a tooltip
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(slider)
	# The range is symmetric around 0, so the middle of three ticks marks "no delay"; the end ticks are
	# left off.
	slider.tick_count = 3
	slider.ticks_on_borders = false
	slider.add_theme_icon_override("tick", _zero_mark_texture())
	row.add_child(slider)

	var value_lbl: Label = Label.new()
	value_lbl.text = "0 ms"
	value_lbl.custom_minimum_size = Vector2(60, 0)
	_style_label(value_lbl, UITheme.PURPLE_TEXT, 11, true)
	row.add_child(value_lbl)
	_add_row_hint(parent, tip)

	return {"slider": slider, "value": value_lbl}


# The tick drawn at a delay slider's 0, in the theme's text colour so it reads on the dark track and on the
# bright fill alike, instead of the engine's default tick picture.
func _zero_mark_texture() -> ImageTexture:
	if _zero_mark == null:
		var image: Image = Image.create_empty(
			ZERO_MARK_SIZE.x, ZERO_MARK_SIZE.y, false, Image.FORMAT_RGBA8
		)
		image.fill(UITheme.WHITE_SOFT)
		_zero_mark = ImageTexture.create_from_image(image)
	return _zero_mark


# A row's explanation, visible under it (hover tooltips alone hide it from keyboard and touch users).
func _add_row_hint(parent: VBoxContainer, text: String) -> void:
	if text == "":
		return
	var hint: Label = Label.new()
	hint.text = text
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	parent.add_child(hint)


# A labelled 1.0–4.0 ×factor slider row (mirrors _add_delay_row's shape). Returns {slider, value};
# the caller seeds the value, formats the label, and wires value_changed.
func _add_factor_row(parent: VBoxContainer, label_text: String, tip: String) -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.tooltip_text = UITheme.wrap_tip(tip)
	lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(lbl, UITheme.WHITE_SOFT, 14, false)
	row.add_child(lbl)

	var slider: HSlider = HSlider.new()
	slider.min_value = 1.0
	slider.max_value = 4.0
	slider.step = 0.1
	slider.tooltip_text = UITheme.wrap_tip(tip)  # on the slider too — a Label often won't show a tooltip
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(slider)
	row.add_child(slider)

	var value_lbl: Label = Label.new()
	value_lbl.text = "1.0×"
	value_lbl.custom_minimum_size = Vector2(60, 0)
	_style_label(value_lbl, UITheme.PURPLE_TEXT, 11, true)
	row.add_child(value_lbl)

	_add_row_hint(parent, tip)
	return {"slider": slider, "value": value_lbl}


# Rebuilds the device cards from the live Buttplug catalog. Cheap — called on connect / scan / add / remove.
func _refresh_routing_cards() -> void:
	if _routing_cards_vbox == null:
		return
	_stop_oscillate_test()  # the button running it is about to be freed, and never sends its mouse-up
	_oscillate_rate_notes.clear()
	for c in _routing_cards_vbox.get_children():
		c.queue_free()

	# Serial (T-code) — a single-device stroker option, always offered.
	var serial_body: VBoxContainer = _make_routing_card(
		"SERIAL (T-CODE)", UITheme.AMBER, MyDevices.SERIAL
	)
	_add_stroker_row(serial_body, DeviceRouting.SERIAL_TARGET, "Linear (T-code stroke)")

	# The Handy (direct WiFi) — offered once a connection key is configured in
	# its section below. Stroke role only (single-axis device, cloud-synced).
	if SettingsService.get_handy_connection_key() != "":
		var handy_body: VBoxContainer = _make_routing_card(
			"THE HANDY (WIFI)", UITheme.CYAN, MyDevices.HANDY
		)
		_add_stroker_row(handy_body, DeviceRouting.HANDY_TARGET, "Linear (cloud sync)")
		var handy_note: Label = Label.new()
		handy_note.text = "Stroke items, curses & range all reach this device."
		handy_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_style_label(handy_note, UITheme.TEXT_HINT, 10, false)
		handy_body.add_child(handy_note)

	# Autoblow Ultra / Vacuglide — offered once a token is saved, where this build drives them at all.
	if AutoblowService.available() and SettingsService.get_autoblow_token() != "":
		var autoblow_body: VBoxContainer = _make_routing_card(
			"AUTOBLOW (WIFI)", UITheme.CYAN, MyDevices.AUTOBLOW
		)
		_add_stroker_row(autoblow_body, DeviceRouting.AUTOBLOW_TARGET, "Linear (cloud script)")
		var autoblow_note: Label = Label.new()
		autoblow_note.text = ("Stroke items, curses & range reach it; a change mid-round lands a second or two later.")
		autoblow_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_style_label(autoblow_note, UITheme.TEXT_HINT, 10, false)
		autoblow_body.add_child(autoblow_note)

	var catalog: Array = ButtplugService.GetDeviceCatalog()
	if catalog.is_empty():
		var none_body: VBoxContainer = _make_routing_card(
			"BUTTPLUG", UITheme.PURPLE_MID, MyDevices.INTIFACE
		)
		var lbl: Label = Label.new()
		lbl.text = "No devices — connect Intiface and Scan."
		_style_label(lbl, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
		none_body.add_child(lbl)
	else:
		for entry: Dictionary in catalog:
			var dev_id: String = str(entry.get("id", ""))
			var body: VBoxContainer = _make_routing_card(
				str(entry.get("name", dev_id)).to_upper(), UITheme.PURPLE_BRIGHT, MyDevices.INTIFACE
			)
			if bool(entry.get("linear", false)):
				_add_stroker_row(
					body, DeviceRouting.make_actuator_id(dev_id, "linear", 0), "Linear"
				)
			for ch in int(entry.get("vibrate_channels", 0)):
				_add_vibe_row(
					body,
					DeviceRouting.make_actuator_id(dev_id, "vibrate", ch),
					"Vibrate %d" % (ch + 1)
				)
			for ch in int(entry.get("constrict_channels", 0)):
				_add_constrict_row(
					body,
					DeviceRouting.make_actuator_id(dev_id, "constrict", ch),
					"Constrict %d" % (ch + 1)
				)
			for ch in int(entry.get("oscillate_channels", 0)):
				_add_oscillate_row(
					body,
					DeviceRouting.make_actuator_id(dev_id, "oscillate", ch),
					"Oscillate %d" % (ch + 1)
				)
			_add_device_test_row(body, entry)

	_update_stroker_summary()


# A titled, accent-bordered card added to the cards container; returns its body VBox for the caller to fill.
# `family` is the MyDevices family the card's device belongs to: a family not shown hides its cards.
func _make_routing_card(title: String, accent: Color, family: String) -> VBoxContainer:
	var card: PanelContainer = PanelContainer.new()
	card.set_meta(ROUTING_CARD_FAMILY_META, family)
	card.visible = bool(_shown_families.get(family, true))
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.PANEL_BG
	style.border_color = Color(accent.r, accent.g, accent.b, 0.4)
	style.set_border_width_all(1)
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", style)
	_routing_cards_vbox.add_child(card)

	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	card.add_child(body)

	var title_lbl: Label = Label.new()
	title_lbl.text = title
	_style_label(title_lbl, accent, 12, true)
	body.add_child(title_lbl)
	return body


func _add_stroker_row(body: VBoxContainer, target_id: String, label_text: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(lbl, UITheme.WHITE_SOFT, 12, false)
	row.add_child(lbl)

	var is_stroker: bool = SettingsService.get_stroke_target() == target_id
	var btn: Button = Button.new()
	btn.toggle_mode = true
	btn.button_pressed = is_stroker
	# Unchosen, it says what pressing it does; chosen, what the device now is.
	btn.text = "◉ STROKER" if is_stroker else "USE AS STROKER"
	UITheme.style_button_subtle(btn, UITheme.CYAN)
	btn.pressed.connect(func() -> void: _set_stroker(target_id))
	row.add_child(btn)


func _add_vibe_row(body: VBoxContainer, actuator_id: String, label_text: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(lbl, UITheme.WHITE_SOFT, 12, false)
	row.add_child(lbl)

	var dd: OptionButton = OptionButton.new()
	dd.custom_minimum_size = Vector2(160, 0)
	dd.add_item("Off")
	dd.add_item("vibe1")
	dd.add_item("vibe2")
	dd.add_item("Follow stroke")
	UITheme.style_option_button(dd)
	var cur: String = str(SettingsService.get_vibration_routes().get(actuator_id, ""))
	dd.selected = {"": 0, "vibe1": 1, "vibe2": 2, "stroke": 3}.get(cur, 0)
	dd.item_selected.connect(func(idx: int) -> void: _on_vibe_source_selected(actuator_id, idx))
	row.add_child(dd)


func _add_constrict_row(body: VBoxContainer, actuator_id: String, label_text: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(lbl, UITheme.WHITE_SOFT, 12, false)
	row.add_child(lbl)

	var on: bool = bool(SettingsService.get_constrict_routes().get(actuator_id, false))
	var btn: Button = Button.new()
	btn.toggle_mode = true
	btn.button_pressed = on
	btn.text = "AUTO" if on else "OFF"
	UITheme.style_button_subtle(btn, Color(0.45, 0.95, 0.30))
	btn.pressed.connect(func() -> void: _on_constrict_toggled(actuator_id, btn.button_pressed))
	row.add_child(btn)


# An oscillating channel (a thrusting machine's motor): what sets its speed, and the slowest and fastest
# it may run. The device's TEST button runs it at the fastest. See OSCILLATE_DESIGN.md.
func _add_oscillate_row(body: VBoxContainer, actuator_id: String, label_text: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(lbl, UITheme.WHITE_SOFT, 12, false)
	row.add_child(lbl)

	var dd: OptionButton = OptionButton.new()
	dd.custom_minimum_size = Vector2(160, 0)
	dd.add_item("Off")
	dd.add_item("Stroke rate")
	dd.add_item("vibe1")
	dd.add_item("vibe2")
	dd.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"Stroke rate: runs faster the faster the script strokes, and stops when it holds still. "
				+ "vibe1 / vibe2: a round's vibration script sets the speed."
			)
		)
	)
	UITheme.style_option_button(dd)
	var cur: String = str(SettingsService.get_oscillate_routes().get(actuator_id, ""))
	dd.selected = maxi(0, OSCILLATE_SOURCE_CHOICES.find(cur))
	dd.item_selected.connect(
		func(idx: int) -> void: _on_oscillate_source_selected(actuator_id, idx)
	)
	row.add_child(dd)

	var limits_row: HBoxContainer = HBoxContainer.new()
	limits_row.add_theme_constant_override("separation", 10)
	body.add_child(limits_row)
	var limits_lbl: Label = Label.new()
	limits_lbl.text = "Speed limits"
	limits_lbl.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"The slowest it runs while the script is moving (some machines stall when too slow), and the "
				+ "fastest it ever runs. It still stops when the script holds still."
			)
		)
	)
	limits_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	_style_label(limits_lbl, UITheme.DARK_TEXT, 11, false)
	limits_row.add_child(limits_lbl)
	var limits: Dictionary = DeviceRouting.oscillate_limits_for(
		SettingsService.get_oscillate_limits(), actuator_id
	)
	var slider: RangeSlider = RangeSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_format = func(v: float) -> String: return "%d%%" % roundi(v)
	slider.set_range_values(float(limits["min"]), float(limits["max"]))
	slider.range_changed.connect(
		func(lo: float, hi: float) -> void: _on_oscillate_limits_changed(actuator_id, lo, hi)
	)
	limits_row.add_child(slider)
	var rate_note: Label = Label.new()
	rate_note.text = _oscillate_rate_note_text(SettingsService.get_oscillate_full_rate())
	rate_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(rate_note, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	body.add_child(rate_note)
	_oscillate_rate_notes.append(rate_note)


func _on_oscillate_source_selected(actuator_id: String, idx: int) -> void:
	var routes: Dictionary = SettingsService.get_oscillate_routes()
	var source: String = OSCILLATE_SOURCE_CHOICES[idx]
	if source == "":
		routes.erase(actuator_id)
	else:
		routes[actuator_id] = source
	SettingsService.set_oscillate_routes(routes)
	SettingsService.save()


func _on_oscillate_limits_changed(actuator_id: String, lo: float, hi: float) -> void:
	var limits: Dictionary = SettingsService.get_oscillate_limits()
	limits[actuator_id] = {"min": roundi(lo), "max": roundi(hi)}
	SettingsService.set_oscillate_limits(limits)
	SettingsService.save()


# Runs each of a device's oscillate channels at its saved max limit while HOLD TO TEST is held.
# Independent of the routing, like the other device tests. It stops on release, and also when the
# pointer leaves the button, the cards are rebuilt, the window loses focus, Options closes, or
# OSCILLATE_TEST_MAX_S passes, whichever comes first.
func _start_oscillate_test(device_index: int, dev_id: String, channels: int) -> void:
	if not ButtplugService.BpConnected or device_index < 0:
		return
	_stop_oscillate_test()
	_oscillate_test = {"device_index": device_index, "dev_id": dev_id, "channels": channels}
	_send_oscillate_test(true)
	var timer: SceneTreeTimer = get_tree().create_timer(OSCILLATE_TEST_MAX_S)
	_oscillate_test_timer = timer
	timer.timeout.connect(
		func() -> void:
			if _oscillate_test_timer == timer:
				_stop_oscillate_test()
	)


func _stop_oscillate_test() -> void:
	if _oscillate_test.is_empty():
		return
	_send_oscillate_test(false)
	_oscillate_test = {}
	_oscillate_test_timer = null


func _send_oscillate_test(run: bool) -> void:
	if not ButtplugService.BpConnected:
		return
	var device_index: int = int(_oscillate_test["device_index"])
	var dev_id: String = str(_oscillate_test["dev_id"])
	var all_limits: Dictionary = SettingsService.get_oscillate_limits()
	for ch: int in int(_oscillate_test["channels"]):
		var actuator_id: String = DeviceRouting.make_actuator_id(dev_id, "oscillate", ch)
		var limits: Dictionary = DeviceRouting.oscillate_limits_for(all_limits, actuator_id)
		var speed: float = float(limits["max"]) / 100.0 if run else 0.0
		ButtplugService.SendOscillateChannel(device_index, ch, speed)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_EXIT_TREE:
			_stop_oscillate_test()


# One setting for every oscillating device, under its own header like the other device sections: the
# stroke rate that means full speed (the max limit). Slower scripts scale down toward the min limit.
# Shown by _refresh_routing_cards while an oscillating device is connected.
func _build_oscillate_section() -> void:
	_oscillate_section = _make_section("OSCILLATING DEVICES")

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_oscillate_section.add_child(row)

	var tip: String = (
		tr(
			"How fast the script has to stroke, in strokes per second, for an oscillating device to reach "
		)
		+ tr(
			"its max speed limit. Slower strokes run it slower, down to its min limit, and shallow strokes "
		)
		+ tr(
			"count for less than full ones. Lower it if the machine rarely gets going; raise it if it's "
		)
		+ tr("always flat out.")
	)
	var lbl: Label = Label.new()
	lbl.text = "Full speed at"
	lbl.tooltip_text = UITheme.wrap_tip(tip)
	lbl.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(lbl, UITheme.WHITE_SOFT, 14, false)
	row.add_child(lbl)

	var slider: HSlider = HSlider.new()
	slider.min_value = SettingsService.OSCILLATE_FULL_RATE_MIN
	slider.max_value = SettingsService.OSCILLATE_FULL_RATE_MAX
	slider.step = 0.25
	slider.value = SettingsService.get_oscillate_full_rate()
	slider.tooltip_text = UITheme.wrap_tip(tip)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(slider)
	row.add_child(slider)

	var value_lbl: Label = Label.new()
	value_lbl.custom_minimum_size = Vector2(150, 0)  # wide enough that no value changes the row's size
	_style_label(value_lbl, UITheme.PURPLE_TEXT, 11, true)
	value_lbl.text = _strokes_per_second_text(slider.value)
	row.add_child(value_lbl)
	_add_row_hint(_oscillate_section, tip)

	# The rate notes under each channel are wrapped text: rewriting them on every step of a drag made
	# the whole page re-lay out and the scroll jump. They follow when the drag ends (or at once for a
	# keyboard change, which is a single step), and the setting is saved then too.
	slider.drag_started.connect(func() -> void: _full_rate_dragging = true)
	slider.drag_ended.connect(
		func(_changed: bool) -> void:
			_full_rate_dragging = false
			_commit_full_rate(slider.value)
	)
	slider.value_changed.connect(
		func(v: float) -> void:
			value_lbl.text = _strokes_per_second_text(v)
			FunscriptPlayer.SetOscillateFullRate(v)
			if not _full_rate_dragging:
				_commit_full_rate(v)
	)


# Saves FULL SPEED AT and brings each channel's "reaches max at" note up to date.
func _commit_full_rate(rate: float) -> void:
	SettingsService.set_oscillate_full_rate(rate)
	SettingsService.save()
	for note: Variant in _oscillate_rate_notes:
		if is_instance_valid(note):
			(note as Label).text = _oscillate_rate_note_text(rate)


# Under each oscillate channel's speed limits: when it reaches the max one.
func _oscillate_rate_note_text(rate: float) -> String:
	return (
		tr(
			"Runs at the slowest limit while the script moves and stops when it holds; reaches the max "
		)
		+ (
			tr("limit at %s (FULL SPEED AT, under OSCILLATING DEVICES).")
			% _strokes_per_second_text(rate)
		)
	)


func _strokes_per_second_text(rate: float) -> String:
	return tr("%s strokes/s") % String.num(rate, 2)


# The device's TEST button. A stroker sweeps and a vibrator pulses on a press; an oscillating device
# runs every oscillate channel at its max speed limit for as long as the button is held, which is how
# the limits get set without starting a round.
func _add_device_test_row(body: VBoxContainer, entry: Dictionary) -> void:
	var device_index: int = int(entry.get("index", -1))
	var is_linear: bool = bool(entry.get("linear", false))
	var oscillate_channels: int = int(entry.get("oscillate_channels", 0))
	var btn: Button = Button.new()
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	if oscillate_channels > 0 and not is_linear:
		var dev_id: String = str(entry.get("id", ""))
		btn.text = "HOLD TO TEST"
		btn.tooltip_text = UITheme.wrap_tip("Runs at the max speed limit while held.")
		btn.button_down.connect(
			func() -> void: _start_oscillate_test(device_index, dev_id, oscillate_channels)
		)
		btn.button_up.connect(_stop_oscillate_test)
		btn.mouse_exited.connect(_stop_oscillate_test)
	else:
		btn.text = "TEST"
		btn.pressed.connect(func() -> void: _test_bp_device(device_index, is_linear, btn))
	UITheme.style_button_subtle(btn, UITheme.PURPLE_MID)
	body.add_child(btn)


# Exercises one Buttplug device by its live index — a stroke sweep for linear devices, a vibe pulse
# otherwise. Independent of the routing config, so it verifies the device is alive and correctly mapped.
func _test_bp_device(device_index: int, is_linear: bool, btn: Button) -> void:
	if not ButtplugService.BpConnected or device_index < 0:
		return
	btn.disabled = true
	if is_linear:
		ButtplugService.SendLinear(device_index, 600, 1.0)
		await get_tree().create_timer(0.7).timeout
		ButtplugService.SendLinear(device_index, 600, 0.0)
		await get_tree().create_timer(0.7).timeout
		ButtplugService.SendLinear(device_index, 400, 0.5)
	else:
		ButtplugService.SendVibrate(device_index, 1.0)
		await get_tree().create_timer(0.7).timeout
		ButtplugService.SendVibrate(device_index, 0.0)
	if is_instance_valid(btn):
		btn.disabled = false


# The player's own pick among the strokers. One is always the stroker: pressing the one in use changes nothing.
func _set_stroker(target_id: String) -> void:
	StrokerChoice.choose(target_id)  # the page follows through _on_stroker_changed


# The stroker changed, by the player's pick or because FHJ took the device that just connected.
func _on_stroker_changed() -> void:
	_refresh_routing_cards()
	# Only serial carries axes beyond the stroke, so moving the stroke on or off serial changes what the
	# device profile counts as.
	_refresh_device_profile_state()
	_refresh_connection_statuses()


# Each connection row says so when its device is the stroker, so a player with one device never needs the
# routing cards.
func _refresh_connection_statuses() -> void:
	if _is_connected:
		_set_status("✓ CONNECTED" + _stroker_note(DeviceRouting.BP_BACKEND), UITheme.OK)
	_sync_serial_state()
	_refresh_handy_status()
	_refresh_autoblow_status()


# What a connected row adds to its status when its device is the stroker.
func _stroker_note(backend: String) -> String:
	return "  ·  YOUR STROKER" if StrokerChoice.stroker_is_on(backend) else ""


func _on_device_profile_selected() -> void:
	_save_settings()
	_refresh_device_profile_state()


# Grey out what the device profile rules out: the profile itself while the stroke isn't on serial, and
# Auto Twist while the profile has no twist. The saved choices are kept — only what the game counts on
# changes — so switching back restores them.
func _refresh_device_profile_state() -> void:
	if _device_profile_dd == null or _auto_twist_dd == null:
		return
	var limited: bool = DeviceProfile.is_limited_by_target(SettingsService.get_stroke_target())
	_set_dropdown_row_enabled(_device_profile_row, _device_profile_dd, not limited)
	_device_profile_note.visible = limited

	var has_twist: bool = SettingsService.device_has_axis(AUTO_TWIST_AXIS)
	_set_dropdown_row_enabled(_auto_twist_row, _auto_twist_dd, has_twist)
	var owned_axes: Array = _show_rows_of_owned_axes()
	# With no twist on the device there is no Auto Twist row to explain; the note is for a twist device
	# whose stroke is not on serial.
	_auto_twist_note.visible = owned_axes.has(AUTO_TWIST_AXIS) and not has_twist
	_auto_twist_note.text = (
		"Off: only a serial device carries twist."
		if limited
		else "Off: needs a device with twist. Pick OSR2 + twist or SR6 under Your device."
	)


# Shows the range row of each axis the device picked under Your device has, and Auto Twist when it has a
# twist, so a stroke-only device is one row. It goes by the device picked, not by what the game counts on
# right now, so the ranges can be set before the stroke is moved to serial. Only what is shown changes:
# every saved range stays. Returns the device's axes.
func _show_rows_of_owned_axes() -> Array:
	var owned_axes: Array = DeviceProfile.declared_axes(
		DeviceProfile.id_at(_device_profile_dd.selected)
	)
	var any_range_shown: bool = false
	for axis_id: String in _axis_range_rows:
		var owned: bool = owned_axes.has(axis_id)
		(_axis_range_rows[axis_id] as Control).visible = owned
		any_range_shown = any_range_shown or owned
	_axis_ranges_hint.visible = any_range_shown
	var has_twist_axis: bool = owned_axes.has(AUTO_TWIST_AXIS)
	_auto_twist_row.visible = has_twist_axis
	_auto_twist_hint.visible = has_twist_axis
	return owned_axes


func _set_dropdown_row_enabled(row: Control, dropdown: OptionButton, enabled: bool) -> void:
	dropdown.disabled = not enabled
	row.modulate.a = 1.0 if enabled else 0.45


func _on_vibe_source_selected(actuator_id: String, idx: int) -> void:
	var routes: Dictionary = SettingsService.get_vibration_routes()
	var source: String = ["", "vibe1", "vibe2", "stroke"][idx]
	if source == "":
		routes.erase(actuator_id)
	else:
		routes[actuator_id] = source
	SettingsService.set_vibration_routes(routes)
	SettingsService.save()


func _on_constrict_toggled(actuator_id: String, on: bool) -> void:
	var routes: Dictionary = SettingsService.get_constrict_routes()
	if on:
		routes[actuator_id] = true
	else:
		routes.erase(actuator_id)
	SettingsService.set_constrict_routes(routes)
	SettingsService.save()


func _on_intiface_delay_changed(v: float) -> void:
	_intiface_delay_lbl.text = "%d ms" % roundi(v)
	SettingsService.set_intiface_delay_ms(roundi(v))
	SettingsService.save()
	FunscriptPlayer.SetIntifaceDelay(roundi(v))


func _on_serial_delay_changed(v: float) -> void:
	_serial_delay_lbl.text = "%d ms" % roundi(v)
	SettingsService.set_serial_delay_ms(roundi(v))
	SettingsService.save()
	FunscriptPlayer.SetSerialDelay(roundi(v))


func _on_serial_interp_changed(v: float) -> void:
	_serial_interp_lbl.text = "%.1f×" % v
	SettingsService.set_serial_interp_factor(v)
	SettingsService.save()
	FunscriptPlayer.SetSerialInterpFactor(v)


func _update_stroker_summary() -> void:
	if _stroker_summary_lbl == null:
		return
	var target: String = SettingsService.get_stroke_target()
	if target == DeviceRouting.SERIAL_TARGET:
		_stroker_summary_lbl.text = "Stroker: Serial (T-code)"
	elif target == DeviceRouting.HANDY_TARGET:
		_stroker_summary_lbl.text = "Stroker: The Handy (WiFi)"
	elif target == DeviceRouting.AUTOBLOW_TARGET:
		_stroker_summary_lbl.text = "Stroker: Autoblow (WiFi)"
	elif target != "":
		_stroker_summary_lbl.text = (
			"Stroker: %s" % str(DeviceRouting.parse_actuator_id(target).get("device", target))
		)
	else:
		_stroker_summary_lbl.text = "Stroker: (none set)"


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


# The button and SCAN for a connected or unconnected Intiface. Connected also writes the status; the
# unconnected status depends on why (never tried, disconnected on purpose, dropped, failed), so the caller
# writes it.
func _set_connected_ui(connected: bool) -> void:
	_connect_btn.disabled = false
	_scan_btn.disabled = not connected
	_scan_btn.tooltip_text = "" if connected else UITheme.wrap_tip("Connect to Intiface first")
	_style_connect_button(_connect_btn, connected)
	if connected:
		_set_status("✓ CONNECTED" + _stroker_note(DeviceRouting.BP_BACKEND), UITheme.OK)


# CONNECT / DISCONNECT, TEST and SCAN look the same in every device section (the Handy and Autoblow rows'
# look, UITheme.make_icon_btn): CONNECT in cyan, DISCONNECT in magenta, the rest in purple.
func _style_device_button(btn: Button, accent: Color) -> void:
	UITheme.style_button(btn, accent)


func _style_connect_button(btn: Button, connected: bool) -> void:
	btn.text = "DISCONNECT" if connected else "CONNECT"
	_style_device_button(btn, UITheme.MAGENTA if connected else UITheme.CYAN)


# The status a section shows once its connection has gone: back to the neutral idle line when the player
# disconnected it themselves, a red ✕ when it dropped or a connect failed. `set_status` is the section's
# own status setter (text, colour).
func _show_disconnect_status(set_status: Callable, player_asked: bool) -> void:
	if player_asked:
		set_status.call(STATUS_NOT_CONNECTED, UITheme.TEXT_HINT)
	else:
		set_status.call("✕ DISCONNECTED", UITheme.ERROR)


func _set_status(text: String, color: Color) -> void:
	_status_lbl.text = text
	_status_lbl.add_theme_color_override("font_color", color)


func _update_volume_label(value: float) -> void:
	_master_value.text = "%d%%" % roundi(value * 100.0)


func _apply_fullscreen(enabled: bool) -> void:
	var mode: DisplayServer.WindowMode = (
		DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		if enabled
		else DisplayServer.WINDOW_MODE_WINDOWED
	)
	DisplayServer.window_set_mode(mode)


# ---------------------------------------------------------------------------
# Output mode + Serial
# ---------------------------------------------------------------------------


func _on_serial_auto_toggled(pressed: bool) -> void:
	_style_toggle(_serial_auto_toggle, pressed)
	_save_settings()


func _on_serial_connect_pressed() -> void:
	if SerialDeviceService.SerialConnected:
		_serial_disconnect_requested = true
		SerialDeviceService.Disconnect()
		return
	if _serial_port_dropdown.selected < 0 or _serial_port_dropdown.item_count == 0:
		_set_serial_status("✕ NO PORT SELECTED", UITheme.ERROR)
		return
	var port: String = _serial_port_dropdown.get_item_text(_serial_port_dropdown.selected)
	var baud: int = _serial_baud_input.text.to_int()
	if baud <= 0:
		baud = DEFAULT_BAUD_RATE
	_set_serial_status("● CONNECTING…", UITheme.PURPLE_TEXT)
	_serial_connect_btn.disabled = true
	SerialDeviceService.Connect(port, baud)


func _on_serial_test_pressed() -> void:
	if not SerialDeviceService.SerialConnected:
		_set_serial_status("CONNECT FIRST", UITheme.PURPLE_TEXT)  # a prompt, as on the Handy's TEST
		return
	# Quick stroke: top in 600ms, bottom in 600ms, midpoint in 400ms.
	SerialDeviceService.SendLinear(600, 1.0)
	await get_tree().create_timer(0.7).timeout
	SerialDeviceService.SendLinear(600, 0.0)
	await get_tree().create_timer(0.7).timeout
	SerialDeviceService.SendLinear(400, 0.5)


func _on_serial_connected() -> void:
	_serial_connect_btn.disabled = false
	_set_serial_status("✓ CONNECTED" + _stroker_note(DeviceRouting.SERIAL_TARGET), UITheme.OK)
	_style_connect_button(_serial_connect_btn, true)
	_apply_device_families()  # a connected device always shows in full


func _on_serial_disconnected() -> void:
	_serial_connect_btn.disabled = false
	_show_disconnect_status(_set_serial_status, _serial_disconnect_requested)
	_serial_disconnect_requested = false
	_style_connect_button(_serial_connect_btn, false)


func _on_serial_error(message: String) -> void:
	_serial_connect_btn.disabled = false
	_set_serial_status("✕ ERROR: " + message.left(60).to_upper(), UITheme.ERROR)


func _set_serial_status(text: String, color: Color) -> void:
	_serial_status_lbl.text = text
	_serial_status_lbl.add_theme_color_override("font_color", color)


func _sync_serial_state() -> void:
	if SerialDeviceService.SerialConnected:
		_set_serial_status("✓ CONNECTED" + _stroker_note(DeviceRouting.SERIAL_TARGET), UITheme.OK)
		_style_connect_button(_serial_connect_btn, true)
	else:
		_set_serial_status(STATUS_NOT_CONNECTED, UITheme.TEXT_HINT)
		_style_connect_button(_serial_connect_btn, false)


# One on/off setting with its explanation underneath. Each change saves at once.
func _add_accessibility_toggle(
	section: Control, title: String, is_on: bool, set_value: Callable, explanation: String
) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	section.add_child(row)
	var label: Label = Label.new()
	label.text = title
	label.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	_style_label(label, UITheme.WHITE_SOFT, 14, false)
	row.add_child(label)
	var toggle: Button = Button.new()
	toggle.toggle_mode = true
	toggle.button_pressed = is_on
	_style_toggle(toggle, is_on)
	toggle.toggled.connect(
		func(pressed: bool) -> void:
			_style_toggle(toggle, pressed)
			set_value.call(pressed)
			SettingsService.save()
	)
	row.add_child(toggle)
	var hint: Label = Label.new()
	hint.text = explanation
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(hint, UITheme.TEXT_HINT, HINT_FONT_SIZE, false)
	_place_switch_hint(row, section, hint)
