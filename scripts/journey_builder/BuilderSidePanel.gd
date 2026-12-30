class_name BuilderSidePanel
extends RefCounted

# ---------------------------------------------------------------------------
# BuilderSidePanel
# Renders the journey-builder's right-hand editor panel. Owns no state of its
# own — reads from and mutates the JourneyBuilder it was constructed with.
#
# Public entry points:
#   show_journey_info_panel()                 – default view, journey metadata
#   show_graph_node_editor(node_id)           – per-node editor for the selected graph node
#
# Everything else is internal. The owner (JourneyBuilder) is accessed via
# `_owner.<field>` / `_owner.<method>()`.
# ---------------------------------------------------------------------------

const COVER_HEIGHT: int = 280
const ROW_SEP: int = 8
# What the DEFAULT AFTERCARE list calls each kind of node an aftercare sequence can begin with.
const FINISH_NODE_KIND_NAMES: Dictionary = {
	"round": "Round", "storyboard": "Storyboard", "fork": "Silent fork"
}

# Difficulty list and file-extension sets are owned by JourneyData — the single
# canonical schema. Referenced here as JourneyData.<NAME>.

const DropZoneScript = preload("res://scripts/journey_builder/DropZone.gd")

# The collapsible groups in the journey panel: how far their body is inset from the header's edges,
# and the border that ties the two together.
# The journey panel (nothing picked) is three tabs, so each is a short list and not one long scroll.
#   [id, the tab's name, what it holds]
const TAB_JOURNEY: String = "journey"
const TAB_STATE: String = "state"
const TAB_LIBRARY: String = "library"
const JOURNEY_TABS: Array[Array] = [
	[
		TAB_JOURNEY,
		"JOURNEY",
		"Name, cover and tags, the player's map, auto-advance, aftercare and what this journey continues from."
	],
	[TAB_STATE, "STATE", "Counters and flags."],
	[
		TAB_LIBRARY,
		"LIBRARY",
		"Custom items, mini-games, the journey's style, music, settings and cast."
	],
]
const JOURNEY_TAB_GAP: int = 4

const GROUP_BODY_PAD: int = 10
const GROUP_BODY_BORDER: int = 2

## The dropdown id for "declare a new one and use it here", past the end of the name ids. Shared by
## the counter and flag pickers, which are the same menu over different registries.
const NEW_ENTRY_ID: int = 9000

# T-code secondary axes shown in the collapsible expander for each round.
const EXTRA_AXES_INFO: Array = [
	{"axis": "L1", "label": "L1  —  SURGE  (in / out)"},
	{"axis": "L2", "label": "L2  —  SWAY  (left / right)"},
	{"axis": "R0", "label": "R0  —  TWIST  (rotate)"},
	{"axis": "R1", "label": "R1  —  ROLL  (tilt side)"},
	{"axis": "R2", "label": "R2  —  PITCH  (tilt fwd / back)"},
]

# Vibrator channel drop zones shown in the collapsible expander for each round.
# key matches the vib_scripts dict key used by JourneyBuilder and GameLoop.
const VIB_CHANNELS_INFO: Array = [
	{"key": "vib1", "label": "VIB1  —  CHANNEL 0  (primary motor)"},
	{"key": "vib2", "label": "VIB2  —  CHANNEL 1  (secondary motor)"},
]

# Gameplay forced-modifier kinds a boss round can impose. Visual/audio effects
# (incl. the old BLACKOUT) now live in the "Non-gameplay modifiers" picker.
const BOSS_MODIFIER_KINDS: Array = [
	"scale",
	"clamp",
	"reverse",
	"score_multiplier",
	"axis_scale",
	"axis_clamp",
	"axis_reverse",
	"axis_block",
	"pose",
	"vortex",
]

# A list modal sized to its contents: chrome (title, footer buttons, padding) plus a row each, clamped so
# a long list still scrolls and a short one does not open onto a void.
const ITEMS_MODAL_CHROME: int = 260
const ITEMS_MODAL_ROW: int = 64
const ITEMS_MODAL_MIN: int = 340
const ITEMS_MODAL_MAX: int = 640

# The audition button beside an audio field. Wide enough to read, narrow enough to stay a utility.

var _owner: JourneyBuilder
# Which switched groups stand open, by _switched_group_key. Kept for as long as the builder is open, so a group
# closed to get past it stays closed when the panel is rebuilt.
# Which tab of the journey panel is open. Kept here because the panel is rebuilt on every selection change and on
# most edits.
var _journey_tab: String = TAB_JOURNEY
var _open_switched_groups: Dictionary = {}

# The selected pool round's bulk drop target: {zone, arr, idx, list, reselect}. Registered by
# _make_pool_expander and consumed by try_handle_pool_drop (JourneyBuilder routes OS drops to
# it). Cleared whenever the panel is rebuilt, so it never points at a freed control.
var _pool_drop: Dictionary = {}
# Effect picker rows whose editor the author left open, by effect name — kept across panel rebuilds.
var _effect_editors_open: Dictionary = {}
# A fork's choices fold to one summary line each, with one open at a time: fork node id → the open choice's index,
# kept across panel rebuilds. A fork not in here opens its first choice.
var _open_fork_choice: Dictionary = {}
# The shown fork's choice blocks, [{body, refresh_header}] by index, so a header click can fold the others in place without a
# rebuild, which would jump the panel's scroll. Rebuilt with the panel.
var _fork_choice_blocks: Array[Dictionary] = []
# Set when a choice is opened from outside the panel (its canvas handle, or + ADD CHOICE), so the rebuilt panel scrolls
# it into view.
var _scroll_to_open_choice: bool = false
# An override's play length tops out at ten minutes — far past any sensible item — so a typo can't unroll
# an hour of points.
const MAX_OVERRIDE_PLAY_SECS: int = 600
# A loop seam jumping further than this (0–100) gets a warning under the play length.
const OVERRIDE_SEAM_JUMP: float = 25.0

# The custom-items list container, tracked so the editor modal can refresh it after the
# side panel is rebuilt underneath it (e.g. a save mid-edit frees the old container). The
# modal never holds a direct reference; it rebuilds through this, guarded by validity.
var _custom_items_list: VBoxContainer = null
# The open item editor's name field — rebuilt with the editor body, so NAME IT can focus the live one —
# and its NO NAME YET prompt while that is up, so a second close can't stack another. The prompt lives
# inside the item modal, so anything that frees the modal frees the prompt and nothing is left stuck.
var _item_name_edit: LineEdit = null
var _item_prompt: Control = null
# The open counter editor's name field — its body rebuilds, so the NO NAME YET prompt asks for the live
# one. (A flag editor never rebuilds, so it hands its field over directly.)
var _counter_name_edit: LineEdit = null
# Where a flag or counter editor keeps its NO NAME YET prompt while it is up (modal meta).
const NAME_PROMPT_META: StringName = &"name_prompt"
# A STARTS FROM dropdown's "Doesn't continue", told apart from node ids (which never hold "<").
const SEQUEL_STOP_CHOICE: String = "<doesn't continue>"
# ▶ TEST AS CONTINUED's "Any other ending", told apart from the earlier journey's node ids the same way.
const ANY_OTHER_ENDING_TEST: String = "<any other ending>"
# The side panel shows only a "Manage Items (N)" button; the list itself lives in a modal. Kept so the
# count stays live as items are added/removed. _custom_items_list points at the open modal's container.
var _manage_items_btn: Button = null
var _characters_list: VBoxContainer = null  # same live-container pattern as _custom_items_list
var _settings_list: VBoxContainer = null  # journey-level reusable places (backgrounds + music)
var _counters_list: VBoxContainer = null  # journey-level declared counters (bounds + start + label)
var _flags_list: VBoxContainer = null  # journey-level declared flags (name + label + note)
var _shown_node_id: String = ""  # the graph node this panel is currently editing
var _journey_bgm_list: VBoxContainer = null  # the journey-wide score, one row per track


func _init(owner: JourneyBuilder) -> void:
	_owner = owner


# ── Panel builds: memo scope + PERF_PROBE ───────────────────────────────────
# Every selection change throws the panel away and builds it again, and several of its parts ask the
# same whole-graph question more than once on the way: each flag or counter picker lists every name the
# graph uses, each library row counts its uses across every node. Within ONE build the graph cannot
# change underneath those answers, so they are worked out once per build and handed to every asker.
#
# The memo lives exactly as long as the build. A rebuild of one section afterwards (an edit refilling its
# own rows) runs outside a build and asks the graph afresh, so nothing here can outlive what it read.
var _build_depth: int = 0  # >0 while a show_* build runs; nested builds (a fallback) share the outer one
var _build_frame: int = -1  # the frame the build started on — a second guard that the memo is current
var _build_memo: Dictionary = {}  # memo key -> value, cleared at the start and end of every build

# PERF_PROBE (GraphView's switch): one "[builder-perf] side panel" line per build, the time split into
# the sections each panel marks, then a second line from a deferred call for the work left to later in
# the frame. Sections are consecutive slices: each mark closes the time since the previous one.
var _perf_panel: String = ""  # which panel this build is, for the line
var _perf_start_usec: int = 0
var _perf_mark_usec: int = 0
var _perf_sections: PackedStringArray = []


func _begin_panel_build(panel: String) -> void:
	if _build_depth == 0:
		_build_memo.clear()
		_build_frame = Engine.get_process_frames()
		if GraphView.PERF_PROBE:
			_perf_panel = panel
			_perf_sections.clear()
			_perf_start_usec = Time.get_ticks_usec()
			_perf_mark_usec = _perf_start_usec
	_build_depth += 1


func _end_panel_build() -> void:
	_build_depth -= 1
	if _build_depth > 0:
		return
	_build_memo.clear()
	if not GraphView.PERF_PROBE:
		return
	var end_usec: int = Time.get_ticks_usec()
	var total_ms: float = (end_usec - _perf_start_usec) / 1000.0
	print(
		(
			"[builder-perf] side panel · %s: %.1f ms  (%s)"
			% [_perf_panel, total_ms, " · ".join(_perf_sections)]
		)
	)
	_report_deferred_panel_cost.call_deferred(_perf_panel, end_usec)


# Renames the panel being probed once the build knows more than its entry point did (the node's type).
func _perf_set_panel(panel: String) -> void:
	if GraphView.PERF_PROBE and _build_depth > 0:
		_perf_panel = panel


# Closes the current section: everything since the previous mark is charged to `section`.
func _perf_mark(section: String) -> void:
	if not GraphView.PERF_PROBE or _build_depth == 0:
		return
	var now: int = Time.get_ticks_usec()
	_perf_sections.append("%s %.1f" % [section, (now - _perf_mark_usec) / 1000.0])
	_perf_mark_usec = now


# Runs in the same frame's deferred-call flush, after the build: DropZones' deferred set_file, any scroll
# request, and container sorts queued before this call. The canvas layout for the same click is queued
# BEFORE the panel build (GraphView.refresh runs ahead of the selection signal), so it lands inside this
# gap too — its own "layout" line, printed just above, is the part of this number that is not the panel.
func _report_deferred_panel_cost(panel: String, build_end_usec: int) -> void:
	var gap_ms: float = (Time.get_ticks_usec() - build_end_usec) / 1000.0
	print(
		(
			"[builder-perf] side panel · %s · deferred: +%.1f ms after the build (includes any canvas layout queued before it)"
			% [panel, gap_ms]
		)
	)


# `compute`'s answer, worked out once per panel build under `key` and shared by every asker in it.
# Outside a build — a section refilling itself after an edit — it is simply computed. Callers that
# mutate what they get back must copy it first.
func _build_memo_get(key: String, compute: Callable) -> Variant:
	if _build_depth == 0 or _build_frame != Engine.get_process_frames():
		return compute.call()
	if not _build_memo.has(key):
		_build_memo[key] = compute.call()
	return _build_memo[key]


# ── Public API ──────────────────────────────────────────────────────────────


# Default side-panel view (no node selected). Shows journey metadata + quick-add.
func show_journey_info_panel() -> void:
	_begin_panel_build("journey info")
	_build_journey_info_panel()
	_end_panel_build()


func _build_journey_info_panel() -> void:
	var side_vbox: VBoxContainer = _owner._side_vbox
	if side_vbox == null:
		return
	_pool_drop = {}  # the panel is being rebuilt — drop the stale pool drop-zone registration
	for c in side_vbox.get_children():
		c.queue_free()
	_clear_pinned_rows()
	_perf_mark("clear")

	var hdr: Label = Label.new()
	hdr.text = "// JOURNEY INFO //"
	UITheme.style_heading(hdr, 14, UITheme.PURPLE_BRIGHT)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	side_vbox.add_child(hdr)
	side_vbox.add_child(_make_journey_tabs())

	match _journey_tab:
		TAB_STATE:
			_build_state_tab(side_vbox)
		TAB_LIBRARY:
			_build_library_tab(side_vbox)
		_:
			_build_journey_tab(side_vbox)

	side_vbox.add_child(_side_section_separator())
	side_vbox.add_child(_make_graph_add_buttons())
	_perf_mark("add buttons")


# The row of tabs under the panel's heading. The one in use is outlined; the others are words only.
func _make_journey_tabs() -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", JOURNEY_TAB_GAP)
	for tab: Array in JOURNEY_TABS:
		var button: Button = Button.new()
		button.text = tab[1]
		button.tooltip_text = UITheme.wrap_tip(tab[2])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button_choice(button, _journey_tab == tab[0])
		button.pressed.connect(_show_journey_tab.bind(tab[0]))
		row.add_child(button)
	return row


# Opens one of the journey panel's tabs, from its top.
func _show_journey_tab(tab: String) -> void:
	_journey_tab = tab
	show_journey_info_panel()
	if is_instance_valid(_owner._side_scroll):
		_owner._side_scroll.set_deferred("scroll_vertical", 0)


# JOURNEY: what the journey is called and looks like in the list, and the choices that hold for the whole of it.
func _build_journey_tab(side_vbox: VBoxContainer) -> void:
	# Open-folder shortcut — jumps to this journey's media/ folder on disk (only
	# once it has been saved, since the folder won't exist before then).
	var open_folder_btn: Button = Button.new()
	open_folder_btn.text = "📁 OPEN MEDIA FOLDER"
	open_folder_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(open_folder_btn, UITheme.PURPLE_MID)
	open_folder_btn.pressed.connect(_owner._open_journey_folder)
	side_vbox.add_child(open_folder_btn)

	# Cover preview + button
	side_vbox.add_child(_side_field_label("COVER IMAGE"))
	var cover_border: PanelContainer = PanelContainer.new()
	cover_border.custom_minimum_size = Vector2(0, COVER_HEIGHT * 0.9)
	var cb_style: StyleBoxFlat = StyleBoxFlat.new()
	cb_style.bg_color = UITheme.PURPLE_DARK
	cb_style.border_color = UITheme.PURPLE_MID
	cb_style.border_width_left = 2
	cb_style.border_width_right = 2
	cb_style.border_width_top = 2
	cb_style.border_width_bottom = 2
	cover_border.add_theme_stylebox_override("panel", cb_style)
	side_vbox.add_child(cover_border)

	var cover_preview: TextureRect = TextureRect.new()
	cover_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cover_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cover_preview.clip_contents = true
	if _owner._cover_texture != null:
		cover_preview.texture = _owner._cover_texture
	cover_border.add_child(cover_preview)

	if _owner._cover_path != "":
		var cover_row: HBoxContainer = HBoxContainer.new()
		cover_row.add_theme_constant_override("separation", 6)
		var change_btn: Button = Button.new()
		change_btn.text = "CHANGE COVER"
		change_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button(change_btn, UITheme.PURPLE_MID)
		change_btn.pressed.connect(_owner._on_cover_pressed)
		cover_row.add_child(change_btn)
		var cover_rm_btn: Button = Button.new()
		cover_rm_btn.text = "✕ REMOVE"
		cover_rm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button(cover_rm_btn, UITheme.PURPLE_MID)
		cover_rm_btn.pressed.connect(
			func() -> void:
				_owner._cover_path = ""
				_owner._cover_texture = null
				show_journey_info_panel()
		)
		cover_row.add_child(cover_rm_btn)
		side_vbox.add_child(cover_row)
	else:
		var cover_btn: Button = Button.new()
		cover_btn.text = "DROP IMAGE OR CLICK TO BROWSE"
		UITheme.style_button(cover_btn, UITheme.PURPLE_MID)
		cover_btn.pressed.connect(_owner._on_cover_pressed)
		side_vbox.add_child(cover_btn)

	side_vbox.add_child(_side_section_separator())

	# Name
	side_vbox.add_child(_side_field_label("JOURNEY NAME"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "Journey name..."
	name_edit.text = _owner._journey_name
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(val: String) -> void: _owner._journey_name = val)
	side_vbox.add_child(name_edit)

	# Author
	side_vbox.add_child(_side_field_label("AUTHOR"))
	var author_edit: LineEdit = LineEdit.new()
	author_edit.placeholder_text = "Author name..."
	author_edit.text = _owner._journey_author
	UITheme.style_line_edit(author_edit)
	author_edit.text_changed.connect(func(val: String) -> void: _owner._journey_author = val)
	side_vbox.add_child(author_edit)

	# Difficulty
	side_vbox.add_child(_side_field_label("DIFFICULTY"))
	var diff_btn: OptionButton = OptionButton.new()
	for diff: String in JourneyData.DIFFICULTIES:
		diff_btn.add_item(diff)
	diff_btn.selected = _owner._journey_difficulty_idx
	UITheme.style_option_button(diff_btn)
	diff_btn.item_selected.connect(func(idx: int) -> void: _owner._journey_difficulty_idx = idx)
	side_vbox.add_child(diff_btn)

	# Description
	side_vbox.add_child(_side_field_label("DESCRIPTION"))
	var desc_edit: TextEdit = TextEdit.new()
	desc_edit.placeholder_text = "Optional description..."
	desc_edit.text = _owner._journey_desc
	desc_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_edit.custom_minimum_size = Vector2(0, 90)
	desc_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	UITheme.style_text_edit(desc_edit)
	desc_edit.text_changed.connect(func() -> void: _owner._journey_desc = desc_edit.text)
	side_vbox.add_child(desc_edit)

	# Tags — toggle chips, one per definition in tags.json.
	side_vbox.add_child(_side_field_label("TAGS"))
	var tag_flow: HFlowContainer = HFlowContainer.new()
	tag_flow.add_theme_constant_override("h_separation", 6)
	tag_flow.add_theme_constant_override("v_separation", 6)
	side_vbox.add_child(tag_flow)
	for tag_def: Dictionary in TagRegistry.all():
		tag_flow.add_child(_make_tag_toggle(tag_def))
	_perf_mark("cover + fields + tags")

	side_vbox.add_child(_side_section_separator())

	# Everything about the player's map, in one group: whether they get one at all, how much of
	# it they see, and the art behind it. Four toggles and a stack of images is a lot of panel
	# for a journey that just wants the default map, so it collapses.
	side_vbox.add_child(
		_make_collapsible_group(
			"map", "PLAYER MAP", "🗺", show_journey_info_panel, _build_map_settings_section
		)
	)
	_perf_mark("map + backdrops")

	# Fork choices: show or hide the "N ROUNDS" tag on each choice (rounds distinct to that path).
	side_vbox.add_child(_side_section_separator())
	side_vbox.add_child(_side_field_label("FORK CHOICES"))
	var fork_counts_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(fork_counts_toggle)
	fork_counts_toggle.text = "SHOW ROUND COUNTS"
	fork_counts_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			'Show the "N ROUNDS" tag on each fork choice — how many rounds are down that path before it rejoins another. Turn off to hide it and keep each choice a mystery.'
		)
	)
	fork_counts_toggle.add_theme_font_size_override("font_size", 12)
	fork_counts_toggle.button_pressed = _owner._journey_show_fork_counts
	side_vbox.add_child(fork_counts_toggle)
	fork_counts_toggle.toggled.connect(
		func(on: bool) -> void: _owner._journey_show_fork_counts = on
	)

	# Mystery preview: blur the journey-select preview's totals + round flow until the player has
	# DISCOVERED nodes (persistent across playthroughs), keeping length/structure a surprise.
	side_vbox.add_child(_side_section_separator())
	side_vbox.add_child(_side_field_label("JOURNEY PREVIEW"))
	var mystery_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(mystery_toggle)
	mystery_toggle.text = "MYSTERY PREVIEW  (BLUR UNTIL DISCOVERED)"
	mystery_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			"On the journey-select screen, blur the totals (rounds · duration · actions) and the round-by-round flow. Each un-blurs once the player has ever reached that node, so length and structure stay a surprise until explored."
		)
	)
	mystery_toggle.add_theme_font_size_override("font_size", 12)
	mystery_toggle.button_pressed = _owner._journey_mystery_preview
	side_vbox.add_child(mystery_toggle)
	mystery_toggle.toggled.connect(func(on: bool) -> void: _owner._journey_mystery_preview = on)

	side_vbox.add_child(_side_section_separator())
	side_vbox.add_child(
		_make_collapsible_group(
			"auto_advance",
			"AUTO-ADVANCE",
			"⏱",
			show_journey_info_panel,
			_build_auto_advance_section
		)
	)

	side_vbox.add_child(_side_section_separator())
	side_vbox.add_child(
		_make_collapsible_group(
			"finish", "AFTERCARE", "🏁", show_journey_info_panel, _build_finish_section
		)
	)
	side_vbox.add_child(_side_section_separator())
	side_vbox.add_child(
		_make_collapsible_group(
			"sequel", "CONTINUES FROM", "⏭", show_journey_info_panel, _build_sequel_section
		)
	)
	_perf_mark("toggles + auto-advance + aftercare")


# STATE: what the journey keeps count of and remembers.
func _build_state_tab(side_vbox: VBoxContainer) -> void:
	# Counters — journey-level. Was a comma-separated list of names to show the player; it now holds
	# everything a counter IS, because the bounds are what stop an author tracking them by hand.
	side_vbox.add_child(
		_make_collapsible_group(
			"counters", "COUNTERS", "🔢", show_journey_info_panel, _build_counters_section
		)
	)
	_perf_mark("counters")
	# Flags — the boolean half of the same idea. Declaring one buys no rules (there is nothing to bound)
	# but it is what lets every field that names a flag offer a list instead of a text box.
	side_vbox.add_child(
		_make_collapsible_group(
			"flags", "FLAGS", "⚑", show_journey_info_panel, _build_flags_section
		)
	)
	_perf_mark("flags")


# LIBRARY: what the journey owns and its nodes pick from.
func _build_library_tab(side_vbox: VBoxContainer) -> void:
	# The journey's libraries, in the order an author fills them: the things it hands out, the music
	# under all of it, the places it happens in, and the people in them. Music sits with the journey-
	# wide media rather than after the settings, where it read as a property of the last one.
	side_vbox.add_child(_make_custom_items_section())
	side_vbox.add_child(_minigame_editor().make_library_section())
	side_vbox.add_child(_minigame_editor().make_style_section())
	_perf_mark("items + mini-games")
	side_vbox.add_child(_make_journey_bgm_section())
	_perf_mark("music")

	side_vbox.add_child(_side_section_separator())
	side_vbox.add_child(_make_settings_section())
	_perf_mark("settings")
	side_vbox.add_child(_make_characters_section())
	_perf_mark("cast")


# ── Fold rows ────────────────────────────────────────────────────────────────
# A part of the panel that opens and closes. Its title is plain lettering behind an arrow, on a row of its own under
# a thin line, so it is never taken for a button that does something. The right end of the row says what the section
# holds, or carries the switch of a section that can be turned off.
const FOLD_OPEN_META: StringName = &"fold_open"
const FOLD_ARROW_ROOM: int = 16  # left of a header's lettering, where its arrow is drawn
const FOLD_ARROW_HALF: float = 3.5
const ROW_BTN_FONT_SIZE: int = 12
const ARRIVAL_GROUP_KEY: String = "arrival"
const FOLD_SUMMARY_META: StringName = &"fold_summary"
# A section's title row is a filled band, so one section is told from the next at a glance; what an open
# section holds sits in a faintly filled box that hangs off its band.
const FOLD_ROW_PAD: int = 7
const FOLD_ROW_SIDE_PAD: int = 8
const FOLD_BODY_INDENT: int = 10
const FOLD_FONT_SIZE: int = 13
const FOLD_BAND_FILL: float = 0.22  # how much of the panel's purple a band is filled with
const FOLD_BODY_FILL: float = 0.07
const HINT_FONT_SIZE: int = 12

# The Random forks (node ids) whose author switched LET ME CHOOSE IN TESTS on. Not part of the journey: it is
# how a test play is told to show such a fork as a player who has been there before sees it. Static because the
# builder is rebuilt after a test play, and the switch should still be where the author left it.
static var forks_picked_at_in_tests: Dictionary = {}
# A storyboard line's DIALOGUE box is as tall as its text, between these; a longer text scrolls.
const DIALOGUE_MIN_LINES: int = 3
const INSERT_NUMBER_TIP: String = (
	"Writes a tag at the cursor that shows the player a number of the run: a counter, their coins,"
	+ " the score so far, or how many of an item they hold. {laps} shows the counter called laps."
)
const DIALOGUE_MAX_LINES: int = 12


# The title of a section, as a toggle: pressed is open. Callers connect `toggled` for what opening does.
func _make_fold_header(title: String, is_open: bool) -> Button:
	var header: Button = Button.new()
	header.toggle_mode = true
	header.button_pressed = is_open
	header.text = title
	header.add_theme_font_size_override("font_size", FOLD_FONT_SIZE)
	_give_fold_look(header, UITheme.button_font(), is_open)
	header.toggled.connect(_set_fold_open.bind(header))
	return header


# The title of one thing in a list that opens one at a time (a storyboard line, a pool encounter): ordinary
# lettering, since it shows what the thing holds. Not a toggle: callers connect `pressed` and call _set_fold_open.
func _make_item_header(is_open: bool) -> Button:
	var header: Button = Button.new()
	header.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	_give_fold_look(header, null, is_open)
	return header


# What every header that opens and closes something shares: left-aligned lettering on no box, behind an arrow.
func _give_fold_look(header: Button, font: Font, is_open: bool) -> void:
	header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.clip_text = true
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if font != null:
		header.add_theme_font_override("font", font)
	for colour_name: String in ["font_color", "font_pressed_color", "font_focus_color"]:
		header.add_theme_color_override(colour_name, UITheme.WHITE_SOFT)
	for colour_name: String in ["font_hover_color", "font_hover_pressed_color"]:
		header.add_theme_color_override(colour_name, UITheme.PURPLE_BRIGHT)
	header.add_theme_color_override("font_disabled_color", UITheme.TEXT_HINT)
	var no_box: StyleBoxEmpty = StyleBoxEmpty.new()
	no_box.content_margin_left = FOLD_ARROW_ROOM
	for box_name: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		header.add_theme_stylebox_override(box_name, no_box)
	header.add_theme_stylebox_override("focus", UITheme.focus_ring_style())
	header.set_meta(FOLD_OPEN_META, is_open)
	header.draw.connect(_draw_fold_arrow.bind(header))


func _set_fold_open(is_open: bool, header: Button) -> void:
	header.set_meta(FOLD_OPEN_META, is_open)
	header.queue_redraw()


# A header's arrow: pointing right when closed, down when open. Drawn, so it is the same size on every row.
func _draw_fold_arrow(header: Button) -> void:
	var centre: Vector2 = Vector2(FOLD_ARROW_HALF + 1.0, header.size.y / 2.0)
	var reach: float = FOLD_ARROW_HALF
	var arrow: PackedVector2Array = (
		PackedVector2Array(
			[Vector2(-reach, -reach / 2.0), Vector2(0, reach / 2.0), Vector2(reach, -reach / 2.0)]
		)
		if bool(header.get_meta(FOLD_OPEN_META, false))
		else PackedVector2Array(
			[Vector2(-reach / 2.0, -reach), Vector2(reach / 2.0, 0), Vector2(-reach / 2.0, reach)]
		)
	)
	for point_at: int in arrow.size():
		arrow[point_at] += centre
	var colour: Color = UITheme.TEXT_HINT if header.disabled else UITheme.PURPLE_BRIGHT
	header.draw_polyline(arrow, colour, 1.5, true)


# The box one thing in such a list sits in.
func _make_list_item_panel() -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = UITheme.CARD_BG
	box.border_color = UITheme.BORDER
	box.set_border_width_all(1)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", box)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return panel


# A small button for the end of a row or beside a field. `tip` says what it does when its text is only a sign.
func _make_row_btn(text: String, tip: String = "", is_disabled: bool = false) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.disabled = is_disabled
	UITheme.style_button(btn, UITheme.PURPLE_MID, 8, 3, ROW_BTN_FONT_SIZE)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if tip != "":
		btn.tooltip_text = UITheme.wrap_tip(tip)
	return btn


# A row for a drop zone and the small buttons that act on what it holds.
func _make_zone_row(zone: Control) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(zone)
	return row


# A section's whole title row: its header, then `summary` (what the section holds, shown open or closed), then
# `end_control` when the row has one: the switch of a section that can be turned off, or a button that acts on it.
func _make_fold_row(header: Button, summary: String = "", end_control: Button = null) -> Control:
	var row: PanelContainer = PanelContainer.new()
	row.add_theme_stylebox_override("panel", _fold_row_box())
	var parts: HBoxContainer = HBoxContainer.new()
	parts.add_theme_constant_override("separation", ROW_SEP)
	row.add_child(parts)
	parts.add_child(header)
	var holds: Label = Label.new()
	holds.text = summary
	holds.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	holds.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	parts.add_child(holds)
	header.set_meta(FOLD_SUMMARY_META, holds)
	if end_control != null:
		parts.add_child(end_control)
	return row


# The filled band a title row sits on, with a little room around its lettering.
func _fold_row_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(UITheme.PURPLE_MID, FOLD_BAND_FILL)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	box.content_margin_left = FOLD_ROW_SIDE_PAD
	box.content_margin_right = FOLD_ROW_SIDE_PAD
	box.content_margin_top = FOLD_ROW_PAD
	box.content_margin_bottom = FOLD_ROW_PAD
	return box


func _set_fold_summary(header: Button, summary: String) -> void:
	(header.get_meta(FOLD_SUMMARY_META) as Label).text = summary


# What a row says about a section that holds `count` things.
static func _count_summary(count: int) -> String:
	return "none" if count == 0 else "%d set" % count


# How many of `scripts` ({channel: file path}) have a file.
static func _filled_count(scripts: Dictionary) -> int:
	var filled: int = 0
	for path: Variant in scripts.values():
		if str(path) != "":
			filled += 1
	return filled


# A row for something that is simply on or off, lettered like a section's title: its name, then a switch.
func _make_switch_row(
	title: String, is_on: bool, on_switched: Callable, tip: String = ""
) -> Control:
	var row: PanelContainer = PanelContainer.new()
	row.add_theme_stylebox_override("panel", _fold_row_box())
	var parts: HBoxContainer = HBoxContainer.new()
	parts.add_theme_constant_override("separation", ROW_SEP)
	row.add_child(parts)
	var name: Label = Label.new()
	name.text = title
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.add_theme_font_override("font", UITheme.button_font())
	name.add_theme_font_size_override("font_size", FOLD_FONT_SIZE)
	name.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	parts.add_child(name)
	var switch: Button = Button.new()
	switch.toggle_mode = true
	switch.button_pressed = is_on
	if tip != "":
		switch.tooltip_text = UITheme.wrap_tip(tip)
	UITheme.style_switch(switch, is_on)
	switch.toggled.connect(_on_row_switched.bind(switch, on_switched))
	parts.add_child(switch)
	return row


func _on_row_switched(is_on: bool, switch: Button, on_switched: Callable) -> void:
	UITheme.style_switch(switch, is_on)
	on_switched.call(is_on)


# A collapsible group in the side panel. Whole stretches of this panel are things a given journey or
# node leaves alone, and scrolling past them to reach what you came for was the cost of that. Each
# group is one line closed.
#
# Open/closed is keyed by name on the builder rather than held here: the panel is rebuilt on every
# selection change and on most edits, and a section that snapped shut each time would be worse than no
# section at all. Keyed by GROUP rather than by node, too — "I want to see rewards" is a preference
# about the tool, not about the node that happens to be selected.
#
# `rebuild` re-renders whatever panel this group lives in; `build` fills the body, and is only called
# when the group is open.
func _make_collapsible_group(
	key: String,
	title: String,
	icon: String,
	rebuild: Callable,
	build: Callable,
	summary: String = ""
) -> Control:
	var open: bool = bool((_owner._side_groups_open as Dictionary).get(key, false))

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	# The icon makes a group findable at a glance when you already know what you came for.
	var header: Button = _make_fold_header("%s  %s" % [icon, title], open)
	header.toggled.connect(
		func(pressed: bool) -> void:
			(_owner._side_groups_open as Dictionary)[key] = pressed
			rebuild.call()
	)
	wrapper.add_child(_make_fold_row(header, summary))

	if not open:
		return wrapper

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	wrapper.add_child(_wrap_group_body(inner))
	build.call(inner)
	return wrapper


# A group that is switched on or off (DEVICE FILLER, BOSS ROUND, POOL, EFFECT ROUND). Its title only opens and
# closes it; the switch at the end of the same row turns it on and off. They used to be one button, so closing a
# group to get past it switched the thing off. Adds the title row to `wrapper`, and the body when the group is open.
# Returns the body to fill in when the group is on and open, else null: there is nothing more to build.
#   `key`        which group of which node, for remembering whether it stands open
#   `set_on`     func(on: bool): writes the switch to the node
#   `show_again` func(): rebuilds the panel for the node
#   `on_closed`  optional func(): something to stop when the group is closed
func _add_switched_group(
	wrapper: VBoxContainer,
	key: String,
	title: String,
	is_on: bool,
	set_on: Callable,
	show_again: Callable,
	on_closed: Callable = Callable()
) -> VBoxContainer:
	# A group that is on stands open until it is closed, so what it holds is never out of sight. One that is off
	# has nothing to open.
	var is_open: bool = is_on and bool(_open_switched_groups.get(key, true))
	var header: Button = _make_fold_header(title, is_open)
	header.disabled = not is_on
	header.tooltip_text = (
		"Open or close this group. Closing it changes nothing: the switch beside it turns it on and off."
		if is_on
		else "Off. Turn the switch on to set it up."
	)
	header.toggled.connect(_on_switched_group_opened.bind(key, show_again, on_closed))
	var switch: Button = Button.new()
	switch.toggle_mode = true
	switch.button_pressed = is_on
	UITheme.style_switch(switch, is_on)
	switch.toggled.connect(_on_switched_group_switched.bind(key, set_on, show_again))
	wrapper.add_child(_make_fold_row(header, "", switch))
	if not is_open:
		return null

	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	wrapper.add_child(_wrap_group_body(body))
	return body


func _on_switched_group_opened(
	is_open: bool, key: String, show_again: Callable, on_closed: Callable
) -> void:
	_open_switched_groups[key] = is_open
	if not is_open and on_closed.is_valid():
		on_closed.call()
	show_again.call()


func _on_switched_group_switched(
	is_on: bool, key: String, set_on: Callable, show_again: Callable
) -> void:
	_open_switched_groups.erase(key)  # switched on, it opens; switched off, there is nothing to remember
	set_on.call(is_on)
	show_again.call()


# The key a node's group is remembered under: the node's id, or its place in the list when it has none.
static func _switched_group_key(group: String, node: Dictionary, index: int) -> String:
	return "%s/%s" % [group, str(node.get("id", index))]


# What an open section holds: a faintly filled box in the band's colour, so it reads as hanging off the title
# above it and ends where the box ends.
#
# Takes the contents rather than returning an empty shell, so the caller keeps a direct reference to
# the node it fills — and so hiding the RESULT hides the border with it, which a toggled expander
# needs and an early-returning one doesn't care about.
func _wrap_group_body(content: Control) -> PanelContainer:
	var body: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(UITheme.PURPLE_MID, FOLD_BODY_FILL)
	style.border_color = Color(UITheme.PURPLE_MID, FOLD_BAND_FILL)  # the band's own colour, carried round the box
	style.border_width_left = GROUP_BODY_BORDER
	style.border_width_right = GROUP_BODY_BORDER
	style.border_width_bottom = GROUP_BODY_BORDER
	style.corner_radius_bottom_left = UITheme.CORNER_RADIUS
	style.corner_radius_bottom_right = UITheme.CORNER_RADIUS
	style.content_margin_left = FOLD_BODY_INDENT
	style.content_margin_right = FOLD_BODY_INDENT
	style.content_margin_top = ROW_SEP
	style.content_margin_bottom = GROUP_BODY_PAD
	body.add_theme_stylebox_override("panel", style)
	body.add_child(content)
	return body


# The player's map: whether they get one, how much of it the fog reveals, and the art behind it.
# Grouped because the two halves are one decision — a backdrop only matters if there is a map to
# draw it on.
func _build_map_settings_section(side_vbox: VBoxContainer) -> void:
	# The switch itself. Off enforces "surprise": the player can't open the in-play journey map
	# (◇ MAP / M) for this journey at all.
	var map_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(map_toggle)
	map_toggle.text = "ALLOW JOURNEY MAP"
	map_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			"Let the player open the read-only journey map during play (◇ MAP button / M key). Turn off to keep the journey's layout a surprise."
		)
	)
	map_toggle.add_theme_font_size_override("font_size", 12)
	map_toggle.button_pressed = _owner._journey_map_enabled
	side_vbox.add_child(map_toggle)

	# Loops on the map: hidden by default (the markers are spliced out so the flow reads as a clean run);
	# the author opts in to reveal them. Only offered when the journey actually has a loop.
	var loops_toggle: CheckButton = null
	if _journey_has_loops():
		loops_toggle = CheckButton.new()
		loops_toggle.text = "SHOW LOOPS ON MAP"
		loops_toggle.tooltip_text = (
			UITheme
			. wrap_tip(
				"Show Loop Start / Loop End markers on the player's map. Off (the default) hides them, so the map shows the looped rounds as one straight run."
			)
		)
		loops_toggle.add_theme_font_size_override("font_size", 12)
		loops_toggle.button_pressed = _owner._journey_show_loops_on_map
		side_vbox.add_child(loops_toggle)
		loops_toggle.toggled.connect(func(on: bool) -> void: _owner._journey_show_loops_on_map = on)

	# Fog of war + how far ahead it reveals — its own group, NOT under the map switch: fog also shapes
	# the route map at the end of the journey, which shows whether or not the player could open the map
	# during play. The step count greys out under "whole structure". Declared before the wiring so the
	# shared refresh closure can reach them all.
	side_vbox.add_child(_side_section_separator())
	var fog_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(fog_toggle)
	fog_toggle.text = "FOG OF WAR  (REVEAL ON DISCOVERY)"
	fog_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			"Reveal the journey as the player plays: visited nodes shown in full, the steps ahead ghosted as '?', everything beyond hidden. Covers the in-play map and the route map at the end of the journey, whether or not the in-play map is allowed. Discovery resets each run."
		)
	)
	fog_toggle.add_theme_font_size_override("font_size", 12)
	fog_toggle.button_pressed = _owner._journey_map_fog
	side_vbox.add_child(fog_toggle)

	var reveal_row: HBoxContainer = HBoxContainer.new()
	reveal_row.add_theme_constant_override("separation", 8)
	var reveal_lbl: Label = Label.new()
	reveal_lbl.text = "STEPS REVEALED AHEAD"
	reveal_lbl.add_theme_font_size_override("font_size", 11)
	reveal_lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	reveal_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reveal_row.add_child(reveal_lbl)
	var reveal_spin: SpinBox = SpinBox.new()
	reveal_spin.min_value = 0
	reveal_spin.max_value = 20
	reveal_spin.step = 1
	reveal_spin.value = maxi(0, _owner._journey_map_fog_reveal)
	reveal_spin.tooltip_text = UITheme.wrap_tip(
		"How many steps of '?' ghosts to show beyond the visited trail. 0 = trail only."
	)
	UITheme.style_spin_box(reveal_spin)
	reveal_row.add_child(reveal_spin)
	side_vbox.add_child(reveal_row)

	var whole_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(whole_toggle)
	whole_toggle.text = "REVEAL WHOLE STRUCTURE"
	whole_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			"Show EVERY node as a '?' ghost so the player sees the journey's shape without learning what each node is. Overrides the step count."
		)
	)
	whole_toggle.add_theme_font_size_override("font_size", 12)
	whole_toggle.button_pressed = _owner._journey_map_fog_reveal < 0
	side_vbox.add_child(whole_toggle)

	# Shared enable-state refresh: reveal controls need fog on; the step spin also greys out under "whole
	# structure"; the loops toggle needs the map on.
	var refresh_fog: Callable = func() -> void:
		var fog_on: bool = _owner._journey_map_fog
		whole_toggle.disabled = not fog_on
		reveal_spin.editable = fog_on and not whole_toggle.button_pressed
		if loops_toggle != null:
			loops_toggle.disabled = not _owner._journey_map_enabled
	refresh_fog.call()

	reveal_spin.value_changed.connect(
		func(v: float) -> void:
			if not whole_toggle.button_pressed:
				_owner._journey_map_fog_reveal = int(v)
	)
	whole_toggle.toggled.connect(
		func(on: bool) -> void:
			_owner._journey_map_fog_reveal = -1 if on else int(reveal_spin.value)
			refresh_fog.call()
	)
	fog_toggle.toggled.connect(
		func(on: bool) -> void:
			_owner._journey_map_fog = on
			refresh_fog.call()
	)
	map_toggle.toggled.connect(
		func(on: bool) -> void:
			_owner._journey_map_enabled = on
			refresh_fog.call()
	)

	# Map backdrop — an image behind the graph (editor + in-game map) to align nodes to locations.
	side_vbox.add_child(_side_section_separator())
	_build_map_backdrop_section(side_vbox)


# Auto-advance: a countdown on storyboards (per line) and interactive forks so a player can't park
# there to "rest". The seconds spins grey out until it is enabled.
func _build_auto_advance_section(side_vbox: VBoxContainer) -> void:
	var aa_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(aa_toggle)
	aa_toggle.text = "AUTO-ADVANCE STORYBOARDS & FORKS"
	aa_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			"Show a countdown on storyboards (per dialogue line) and interactive forks so players can't linger to rest. When a fork's timer runs out it takes the author's timeout choice (set per fork), or a random affordable path if none is set."
		)
	)
	aa_toggle.add_theme_font_size_override("font_size", 12)
	aa_toggle.button_pressed = _owner._journey_auto_advance_enabled
	side_vbox.add_child(aa_toggle)

	# Separate durations: a dialogue line is quick to read; a fork can need longer to decide.
	var sb_spin: SpinBox = _make_seconds_row(
		side_vbox,
		"STORYBOARD LINE SECONDS",
		_owner._journey_auto_advance_storyboard_secs,
		"How long each storyboard dialogue line shows before it auto-advances."
	)
	var fork_spin: SpinBox = _make_seconds_row(
		side_vbox,
		"FORK / SHOP SECONDS",
		_owner._journey_auto_advance_fork_secs,
		"How long an interactive fork waits before it auto-resolves, and how long a shop stays open before it auto-continues."
	)
	sb_spin.editable = _owner._journey_auto_advance_enabled
	fork_spin.editable = _owner._journey_auto_advance_enabled

	aa_toggle.toggled.connect(
		func(on: bool) -> void:
			_owner._journey_auto_advance_enabled = on
			sb_spin.editable = on
			fork_spin.editable = on
	)
	sb_spin.value_changed.connect(
		func(v: float) -> void: _owner._journey_auto_advance_storyboard_secs = int(v)
	)
	fork_spin.value_changed.connect(
		func(v: float) -> void: _owner._journey_auto_advance_fork_secs = int(v)
	)


# The MAP BACKDROPS section of the journey-info panel: a stack of location images. The journey's layers
# (opacity/scale/reposition/remove each), then an "add" drop-zone. Live edits push straight to the graph
# view.
func _build_map_backdrop_section(side_vbox: VBoxContainer) -> void:
	side_vbox.add_child(_side_field_label("MAP BACKDROPS"))
	var hint: Label = Label.new()
	hint.text = "Images drawn behind the graph — and behind the in-game map — so you can align nodes to places. Stack several; each has its own placement + rotation. Top of the list is in FRONT. Static images only."
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side_vbox.add_child(hint)

	# Front layer at the TOP of the list (image-editor convention).
	for i: int in range(_owner._map_backdrops.size() - 1, -1, -1):
		side_vbox.add_child(_make_backdrop_row(i))

	var add_zone: PanelContainer = DropZoneScript.new()
	add_zone.accepted_extensions = ["png", "jpg", "jpeg", "webp", "bmp"]
	add_zone.picker_title = "Add Map Backdrop"
	add_zone.picker_filters = ["*.png,*.jpg,*.jpeg,*.webp,*.bmp ; Image Files"]
	add_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_vbox.add_child(add_zone)
	add_zone.file_dropped.connect(
		func(p: String) -> void:
			_owner._map_backdrops.append(
				{"path": p, "offset": Vector2.ZERO, "scale": 1.0, "opacity": 0.6}
			)
			_owner._push_backdrops()
			show_journey_info_panel()  # rebuild so the new layer's controls appear
	)


# A card StyleBoxFlat for a backdrop layer: dark fill + a tinted accent border, rounded, padded — so each
# layer reads as its own item in the list.
func _backdrop_card_style(accent: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.05, 0.11, 0.85)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	return sb


# A small square image preview for a backdrop layer, so cards are told apart at a glance.
func _backdrop_thumb(path: String) -> Control:
	var frame: PanelContainer = PanelContainer.new()
	var fs: StyleBoxFlat = StyleBoxFlat.new()
	fs.bg_color = Color(0, 0, 0, 0.45)
	fs.set_corner_radius_all(5)
	frame.add_theme_stylebox_override("panel", fs)
	frame.custom_minimum_size = Vector2(46, 46)
	var tr: TextureRect = TextureRect.new()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.clip_contents = true
	tr.custom_minimum_size = Vector2(46, 46)
	tr.texture = _owner._backdrop_texture(path)
	frame.add_child(tr)
	return frame


# An editable CARD for this journey's own backdrop layer `i`: header (thumbnail + label + remove), then
# opacity + scale sliders and a reposition toggle (only one layer repositions at a time).
func _make_backdrop_row(i: int) -> Control:
	var b: Dictionary = _owner._map_backdrops[i]
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _backdrop_card_style(UITheme.CYAN))
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	card.add_child(body)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(_backdrop_thumb(str(b.get("path", ""))))
	var titles: VBoxContainer = VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var t1: Label = Label.new()
	t1.text = tr("LAYER %d") % (i + 1)
	t1.add_theme_color_override("font_color", UITheme.CYAN)
	t1.add_theme_font_size_override("font_size", 12)
	t1.uppercase = true
	titles.add_child(t1)
	titles.add_child(_backdrop_filename_label(str(b.get("path", ""))))
	head.add_child(titles)
	# Z-order: ▲ brings this layer toward the FRONT (drawn on top), ▼ sends it toward the back.
	var last: int = _owner._map_backdrops.size() - 1
	var up: Button = UITheme.make_icon_btn("▲", i >= last, UITheme.PURPLE_MID)
	up.tooltip_text = UITheme.wrap_tip("Bring forward (overlay the layer in front of it)")
	up.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	up.pressed.connect(
		func() -> void:
			_owner._move_backdrop(i, 1)
			show_journey_info_panel()
	)
	head.add_child(up)
	var down: Button = UITheme.make_icon_btn("▼", i <= 0, UITheme.PURPLE_MID)
	down.tooltip_text = UITheme.wrap_tip("Send back (behind the next layer)")
	down.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	down.pressed.connect(
		func() -> void:
			_owner._move_backdrop(i, -1)
			show_journey_info_panel()
	)
	head.add_child(down)
	var rm: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	rm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rm.pressed.connect(
		func() -> void:
			_owner._map_backdrops.remove_at(i)
			_owner._backdrop_reposition_idx = -1
			if is_instance_valid(_owner._graph):
				_owner._graph.set_backdrop_reposition(-1)
			_owner._push_backdrops()
			show_journey_info_panel()
	)
	head.add_child(rm)
	body.add_child(head)

	body.add_child(_side_field_label("OPACITY"))
	var op: HSlider = HSlider.new()
	op.min_value = 0.05
	op.max_value = 1.0
	op.step = 0.05
	op.value = float(b.get("opacity", 0.6))
	op.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(op)
	op.value_changed.connect(
		func(v: float) -> void:
			b["opacity"] = v
			_owner._push_backdrop_transform(i)
	)

	body.add_child(_side_field_label("SCALE"))
	var sc: HSlider = HSlider.new()
	sc.min_value = 0.1
	sc.max_value = 4.0
	sc.step = 0.05
	sc.value = float(b.get("scale", 1.0))
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(sc)
	sc.value_changed.connect(
		func(v: float) -> void:
			b["scale"] = v
			_owner._push_backdrop_transform(i)
	)

	body.add_child(_side_field_label("ROTATION"))
	var ro: HSlider = HSlider.new()
	ro.min_value = -180.0
	ro.max_value = 180.0
	ro.step = 1.0
	ro.value = float(b.get("rotation", 0.0))
	ro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(ro)
	ro.value_changed.connect(
		func(v: float) -> void:
			b["rotation"] = v
			_owner._push_backdrop_transform(i)
	)

	var repos: CheckButton = CheckButton.new()
	UITheme.style_check_switch(repos)
	repos.text = "REPOSITION  (DRAG ON CANVAS)"
	repos.tooltip_text = (
		UITheme
		. wrap_tip(
			"Turn on, then drag on the canvas to slide THIS layer under your nodes (scroll still zooms)."
		)
	)
	repos.add_theme_font_size_override("font_size", 11)
	repos.button_pressed = _owner._backdrop_reposition_idx == i
	repos.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repos.toggled.connect(
		func(on: bool) -> void:
			_owner._backdrop_reposition_idx = i if on else -1
			if is_instance_valid(_owner._graph):
				_owner._graph.set_backdrop_reposition(i if on else -1)
			show_journey_info_panel()  # rebuild so only the active layer's toggle reads on
	)
	body.add_child(repos)
	return card


# A small muted filename label (ellipsised) for a backdrop card.
func _backdrop_filename_label(path: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = path.get_file() if path != "" else "—"
	lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.clip_text = true
	return lbl


# A labelled seconds SpinBox row (5–600, step 1) added to `parent`; returns the spin so the caller
# wires editability + value_changed. Used for the two auto-advance durations.
func _make_seconds_row(
	parent: VBoxContainer, label_text: String, value: int, tip: String
) -> SpinBox:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var spin: SpinBox = SpinBox.new()
	spin.min_value = 5
	spin.max_value = 600
	spin.step = 1
	spin.value = clampi(value, 5, 600)
	spin.tooltip_text = UITheme.wrap_tip(tip)
	UITheme.style_spin_box(spin)
	row.add_child(spin)
	parent.add_child(row)
	return spin


# The effect kinds an item can bundle, as its add menu groups them. Timed: stroke modifiers, score and
# coin multipliers, Fog. One-shot (fire once on use, then consumed): score_add, toll, interest, flag,
# counter. The multi-axis and sensory (visual / audio) groups are added after these. Still NOT offered:
# gift / lingering / no_pause.
const _ITEM_EFFECT_GROUPS: Array = [
	["Stroke", ["scale", "clamp", "reverse", "block"]],
	[
		"Score & coins",
		["score_multiplier", "score_add", "coin_jackpot", "coin_penalty", "toll", "interest"]
	],
	["The run", ["flag", "counter", "hud_hide"]],
]
# Multi-axis kinds an item can bundle, listed under their own heading. Same kinds and defaults as a boss's
# forced modifiers; at use they go through the round's substitution like any curse (GameLoop
# _express_item_effects), so a player without the axes gets the stroke version.
const _ITEM_AXIS_EFFECT_KINDS: Array = [
	"axis_scale", "axis_clamp", "axis_reverse", "axis_block", "pose", "vortex"
]
# The line under each one in the item editor. An item can be used in any round, so it can't say whether
# THIS round lets the effect act — only what it needs, and what plays when it can't.
const _ITEM_AXIS_NOTES: Dictionary = {
	"axis_scale":
	"Needs those axes on the device and moving this round — otherwise it scales the stroke instead.",
	"axis_clamp":
	"Needs those axes on the device and moving this round — otherwise it clamps the stroke instead.",
	"axis_reverse":
	"Needs those axes on the device and moving this round — otherwise it reverses the stroke instead.",
	"axis_block":
	"Needs those axes on the device and moving this round — otherwise it freezes the stroke instead.",
	"pose": "Needs roll or pitch on the device — otherwise it plays as Choked.",
	"vortex":
	"Needs twist, roll or pitch the round leaves unscripted — otherwise it plays as Surge.",
}


# AFTERCARE — the "I came" button, which ends the run early from a round into an aftercare sequence
# (off-graph) before the end screen. There is no on/off switch: a round offers the button when it links
# its own aftercare (the rose handle on its right side) or when a DEFAULT aftercare is picked here.
# CONTINUES FROM: makes this journey a sequel. The author picks the earlier journey from the ones
# installed here, and ticks what a player's finished run of it brings along (JourneySequel).
func _build_sequel_section(box: VBoxContainer) -> void:
	var hint: Label = Label.new()
	hint.text = (
		"Make this journey a sequel. A player who finished the earlier journey can start this one with "
		+ "what you tick below carried over. Anything left unticked starts at this journey's own values. "
		+ "It still plays on its own, from its START. STARTS FROM can begin a continued run elsewhere."
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	box.add_child(hint)

	if not _owner._sequel_candidates_read:
		_owner._sequel_candidates = JourneySequel.list_candidates(
			SettingsService.get_journeys_dir()
		)
		_owner._sequel_candidates_read = true
	var link: Dictionary = _owner._journey_sequel_link

	box.add_child(
		_side_field_label(
			"EARLIER JOURNEY",
			"A locked journey (🔒) can't be continued: its author asked for it not to be built on."
		)
	)
	var picker: OptionButton = OptionButton.new()
	picker.add_item("None — this journey stands alone")
	var offered: Array = [JourneySequel.no_link()]  # by item index: the link each item stands for
	for candidate: Dictionary in _owner._sequel_candidates:
		var verdict: Dictionary = JourneySequel.can_continue_from(candidate, _owner._journey_id)
		var refused: String = str(verdict["refused"])
		if not bool(verdict["ok"]) and refused != JourneySequel.REFUSED_LOCKED:
			continue  # itself, a rendition, or a journey with no id: never offered
		var locked: bool = refused == JourneySequel.REFUSED_LOCKED
		picker.add_item(("🔒 " if locked else "") + str(candidate["name"]))
		picker.set_item_disabled(picker.item_count - 1, locked)
		(
			offered
			. append(
				{
					"id": str(candidate["journey_id"]),
					"name": str(candidate["name"]),
					"carry_over": link.get("carry_over", []),
				}
			)
		)
	var selected: int = 0
	for index: int in offered.size():
		# The first match, as _installed_earlier_journey takes, should two folders share an id.
		if (
			selected == 0
			and JourneySequel.has_link(link)
			and str(offered[index]["id"]) == str(link["id"])
		):
			selected = index
	# The earlier journey is linked but not installed here: keep the link, and say so.
	if JourneySequel.has_link(link) and selected == 0:
		picker.add_item("%s (not installed)" % str(link.get("name", "")))
		offered.append(link)
		selected = offered.size() - 1
	picker.selected = selected
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(picker)
	picker.item_selected.connect(
		func(index: int) -> void:
			var chosen: Dictionary = (offered[index] as Dictionary).duplicate(true)
			# The ticks are the author's as they stand now, not as they were when the panel was built.
			# A journey linked for the first time starts with everything carried over.
			var current: Dictionary = _owner._journey_sequel_link
			if not JourneySequel.has_link(chosen):
				chosen = JourneySequel.no_link()
			elif JourneySequel.has_link(current):
				chosen["carry_over"] = (current.get("carry_over", []) as Array).duplicate()
				chosen["straight_on"] = JourneySequel.goes_straight_on(current)
				# STARTS FROM names the endings of one earlier journey: kept only while it stays the same,
				# and so are the endings it doesn't continue from and what every other ending does.
				var same_earlier: bool = str(current["id"]) == str(chosen["id"])
				chosen["starts_from"] = (
					JourneySequel.start_rows_of(current).duplicate(true) if same_earlier else []
				)
				chosen["does_not_follow"] = (
					JourneySequel.endings_not_followed(current).duplicate(true)
					if same_earlier
					else []
				)
				chosen["other_endings"] = (
					JourneySequel.other_endings_of(current)
					if same_earlier
					else JourneySequel.every_other_ending_at_start()
				)
			else:
				chosen["carry_over"] = JourneySequel.CARRY_KINDS.duplicate()
				chosen["straight_on"] = false
			_owner._journey_sequel_link = chosen
			show_journey_info_panel()
	)
	box.add_child(picker)

	if not JourneySequel.has_link(link):
		return
	_add_copy_from_earlier_button(box, link)
	var straight_on: CheckBox = CheckBox.new()
	straight_on.text = "GO STRAIGHT ON from the earlier journey's ending"
	straight_on.tooltip_text = (
		UITheme
		. wrap_tip(
			"A player who finishes the earlier journey goes straight into this one, as if into its next node: no end screen in between. With a run saved in this journey the end screen shows instead, and ▶ CONTINUE TO asks before replacing it. Unticked, the end screen offers ▶ CONTINUE TO."
		)
	)
	straight_on.button_pressed = JourneySequel.goes_straight_on(link)
	straight_on.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	straight_on.toggled.connect(
		func(on: bool) -> void:
			_owner._journey_sequel_link = JourneySequel.with_straight_on(
				_owner._journey_sequel_link, on
			)
	)
	box.add_child(straight_on)
	if JourneySequel.follows_no_ending(link):
		# Nothing to go straight on from: STARTS FROM says why (_add_starts_from_group).
		var no_effect: Label = _side_field_label(
			"No effect: this journey doesn't continue from any ending."
		)
		no_effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		no_effect.uppercase = false
		no_effect.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
		box.add_child(no_effect)
	box.add_child(
		_side_field_label("CARRIES OVER", "What a finished run of the earlier journey brings.")
	)
	var kind_labels: Dictionary = {
		JourneySequel.CARRY_COINS: "COINS",
		JourneySequel.CARRY_SCORE: "SCORE",
		JourneySequel.CARRY_ITEMS: "ITEMS — the ones this journey also has",
		JourneySequel.CARRY_FLAGS: "FLAGS — the ones this journey declares",
		JourneySequel.CARRY_COUNTERS: "COUNTERS — the ones this journey declares",
	}
	for kind: String in JourneySequel.CARRY_KINDS:
		var carried: CheckBox = CheckBox.new()
		carried.text = str(kind_labels[kind])
		carried.button_pressed = JourneySequel.carries(link, kind)
		carried.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
		carried.toggled.connect(
			func(on: bool) -> void:
				_owner._journey_sequel_link = JourneySequel.with_kind(
					_owner._journey_sequel_link, kind, on
				)
		)
		box.add_child(carried)
	_add_starts_from_group(box, link)


# STARTS FROM: for each ending of the earlier journey, the node of this journey a continued run begins at,
# or that it doesn't continue from there (JourneySequel starts_from and does_not_follow; SERIES_DESIGN.md
# sections 3 and 3.8), then the same for every other ending. The endings are read from the earlier journey
# as installed here; without it, the rows already set are shown as saved and can't be changed. Ends with
# ▶ TEST AS CONTINUED.
func _add_starts_from_group(box: VBoxContainer, link: Dictionary) -> void:
	(
		box
		. add_child(
			_side_field_label(
				"STARTS FROM",
				"Where a run continued from each of the earlier journey's endings begins, or that this journey doesn't continue from it. START unless you pick otherwise. ▶ PLAY always starts at START."
			)
		)
	)
	var earlier: Dictionary = _installed_earlier_journey(link)
	var endings: Array = _owner._sequel_endings_of(earlier)
	# [{id, label}]: START (""), doesn't continue (SEQUEL_STOP_CHOICE), then the nodes.
	var row_choices: Array = _sequel_row_choices()
	var saved_rows: Array = JourneySequel.start_rows_of(link)
	var not_followed_rows: Array = JourneySequel.endings_not_followed(link)
	if earlier.is_empty():
		_add_saved_starts_from_rows(box, link, row_choices)
		return
	if endings.is_empty():
		var no_endings: Label = _side_field_label(
			"The earlier journey has no ending to start from."
		)
		no_endings.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		no_endings.uppercase = false
		box.add_child(no_endings)
	# Only the endings the author added as exceptions are listed, in the earlier journey's order; every
	# other ending goes by the row at the bottom.
	var ending_ids: Array = []
	var endings_to_add: Array = []
	for ending: Dictionary in endings:
		ending_ids.append(str(ending["id"]))
		if _is_an_exception(link, str(ending["id"])):
			_add_start_row(box, link, ending, row_choices)
		else:
			endings_to_add.append(ending)
	# A row whose ending the earlier journey no longer has: shown so it can be removed.
	for row: Dictionary in saved_rows + not_followed_rows:
		if ending_ids.has(str(row["ending"])):
			continue
		var gone_row: HBoxContainer = HBoxContainer.new()
		var gone: Label = Label.new()
		gone.text = "%s  (no longer in the earlier journey)" % JourneySequel.row_label(row)
		gone.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gone.custom_minimum_size = Vector2(120, 0)  # a wrapping Label needs a width, or grows very tall
		gone.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
		gone.add_theme_font_size_override("font_size", 11)
		gone_row.add_child(gone)
		var remove_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
		remove_btn.tooltip_text = "Remove this row"
		var gone_ending: String = str(row["ending"])
		remove_btn.pressed.connect(
			func() -> void: _set_start_for_ending(gone_ending, "", false, "")
		)
		gone_row.add_child(remove_btn)
		box.add_child(gone_row)
	if not endings.is_empty():
		_add_ending_picker(box, link, endings_to_add)
	_add_other_endings_row(box, link, row_choices)
	if JourneySequel.follows_no_ending(link):
		var follows_none: Label = _side_field_label(
			"This journey doesn't continue from any ending; players can only start it with ▶ PLAY."
		)
		follows_none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		follows_none.uppercase = false
		follows_none.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
		box.add_child(follows_none)
	if not endings.is_empty():
		_add_test_as_continued(box, link, endings)


# STARTS FROM while the earlier journey isn't installed here: the rows already set, as saved, which can't
# be changed until it is.
func _add_saved_starts_from_rows(box: VBoxContainer, link: Dictionary, row_choices: Array) -> void:
	var saved_rows: Array = JourneySequel.start_rows_of(link)
	var not_followed_rows: Array = JourneySequel.endings_not_followed(link)
	var other_choice: String = _other_endings_choice(link)
	var anything_set: bool = (
		not saved_rows.is_empty() or not not_followed_rows.is_empty() or other_choice != ""
	)
	var note: Label = _side_field_label(
		(
			"Install the earlier journey here to change these."
			if anything_set
			else "Install the earlier journey here to pick where each of its endings starts."
		)
	)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.uppercase = false
	box.add_child(note)
	for row: Dictionary in saved_rows:
		_add_saved_row_line(
			box,
			JourneySequel.row_label(row),
			_choice_label(row_choices, _as_row_choice(str(row["start"])))
		)
	for row: Dictionary in not_followed_rows:
		_add_saved_row_line(
			box, JourneySequel.row_label(row), _choice_label(row_choices, SEQUEL_STOP_CHOICE)
		)
	if other_choice != "":
		_add_saved_row_line(box, "Every other ending", _choice_label(row_choices, other_choice))


func _add_saved_row_line(box: VBoxContainer, ending_text: String, choice_text: String) -> void:
	var shown: Label = Label.new()
	shown.text = "%s  →  %s" % [ending_text, choice_text]
	shown.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	shown.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	shown.add_theme_font_size_override("font_size", 11)
	box.add_child(shown)


# One exception: the earlier journey's ending, where a run continued from it begins (or that this journey
# doesn't continue from it), and ✕ to take the exception away, so the ending goes by every other ending
# again.
func _add_start_row(
	box: VBoxContainer, link: Dictionary, ending: Dictionary, row_choices: Array
) -> void:
	var ending_id: String = str(ending["id"])
	var ending_title: String = str(ending["title"])
	var open_choice: bool = bool(ending.get("open_choice", false))
	var title: Label = Label.new()
	title.text = JourneySequel.label_of_ending(ending)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size = Vector2(120, 0)  # a wrapping Label needs a width, or grows very tall
	title.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	title.add_theme_font_size_override("font_size", 11)
	box.add_child(title)
	var choice_row: HBoxContainer = HBoxContainer.new()
	var picker: Button = _row_choice_picker(
		row_choices,
		_ending_row_choice(link, ending_id),
		func(choice: Variant) -> void:
			_set_choice_for_ending(ending_id, ending_title, open_choice, str(choice))
	)
	choice_row.add_child(picker)
	var remove_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	remove_btn.tooltip_text = "Remove this exception: the ending goes by Every other ending again."
	remove_btn.pressed.connect(func() -> void: _set_start_for_ending(ending_id, "", false, ""))
	choice_row.add_child(remove_btn)
	box.add_child(choice_row)


# Whether the link names `ending` in either list: an ending the author set apart from every other ending.
func _is_an_exception(link: Dictionary, ending: String) -> bool:
	if JourneySequel.is_not_followed(link, ending):
		return true
	return JourneySequel.start_rows_of(link).any(
		func(row: Dictionary) -> bool: return str(row["ending"]) == ending
	)


# ADD AN ENDING: a searchable list of the earlier journey's endings that are not exceptions yet, in its
# order. Picking one lists it above with its own picker (_add_exception). Set apart from the listed endings
# by a gap and a heading of its own, so it doesn't read as one more of them.
func _add_ending_picker(box: VBoxContainer, link: Dictionary, endings_to_add: Array) -> void:
	box.add_child(_side_section_separator())
	box.add_child(
		_side_field_label(
			"ADD AN ENDING",
			"List an ending here to give it its own start, apart from the row below."
		)
	)
	var entries: Array = []
	for place: int in endings_to_add.size():
		entries.append({"id": place, "label": JourneySequel.label_of_ending(endings_to_add[place])})
	var picker: Button = _searchable_picker(
		[{"title": "", "entries": entries}],
		"Pick an ending…",
		"Search endings…",
		func(place: Variant) -> void: _add_exception(link, endings_to_add[int(place)])
	)
	picker.disabled = endings_to_add.is_empty()
	picker.tooltip_text = (
		"Every ending is listed above."
		if endings_to_add.is_empty()
		else "Pick an ending that should not do what Every other ending does. Type to find one."
	)
	box.add_child(picker)


# A dropdown-looking button for a long list: it shows `shown_text` and opens the list under it with a search
# box (CatalogPicker), so an ending or a node among hundreds is found by typing a few letters; Enter takes
# the first one listed. `groups` are CatalogPicker's; `on_pick` gets the picked entry's id.
func _searchable_picker(
	groups: Array, shown_text: String, search_hint: String, on_pick: Callable
) -> Button:
	var button: Button = Button.new()
	button.text = "▾  " + shown_text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.clip_text = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_dropdown_button(button)
	button.pressed.connect(
		func() -> void: CatalogPicker.open(button, groups, on_pick, search_hint, "Nothing to pick.")
	)
	return button


# Lists `ending` as an exception, set to the opposite of every other ending, the reason it was added:
# START when every other ending doesn't continue, else doesn't continue. The author picks a node from there.
func _add_exception(link: Dictionary, ending: Dictionary) -> void:
	var choice: String = (
		"" if bool(JourneySequel.other_endings_of(link)["stop"]) else SEQUEL_STOP_CHOICE
	)
	_set_choice_for_ending(
		str(ending["id"]), str(ending["title"]), bool(ending.get("open_choice", false)), choice
	)


# The row for every ending that is not an exception, below the exceptions: START, doesn't continue, or a
# node. Called "All endings" while there is no exception.
func _add_other_endings_row(box: VBoxContainer, link: Dictionary, row_choices: Array) -> void:
	var has_exceptions: bool = (
		not JourneySequel.start_rows_of(link).is_empty()
		or not JourneySequel.endings_not_followed(link).is_empty()
	)
	box.add_child(_side_section_separator())
	(
		box
		. add_child(
			_side_field_label(
				"Every other ending" if has_exceptions else "All endings",
				"Covers every ending not listed above, including endings a later update of the earlier journey adds."
			)
		)
	)
	var picker: Button = _row_choice_picker(
		row_choices,
		_other_endings_choice(link),
		func(choice: Variant) -> void: _set_choice_for_other_endings(str(choice))
	)
	box.add_child(picker)


# A searchable picker of `row_choices` showing `chosen` (✓ in the list); `on_pick` gets the picked choice.
# START and Doesn't continue come first, then the nodes under a heading. A node that is no longer one a run
# can start at shows as such until another is picked.
func _row_choice_picker(row_choices: Array, chosen: String, on_pick: Callable) -> Button:
	var first_choices: Array = []
	var node_choices: Array = []
	var chosen_label: String = ""
	for choice: Dictionary in row_choices:
		var id: String = str(choice["id"])
		var label: String = str(choice["label"])
		if id == chosen:
			chosen_label = label
		var entry: Dictionary = {"id": id, "label": ("✓ " if id == chosen else "") + label}
		var is_a_node: bool = id != "" and id != SEQUEL_STOP_CHOICE
		(node_choices if is_a_node else first_choices).append(entry)
	var picker: Button = _searchable_picker(
		[{"title": "", "entries": first_choices}, {"title": "Nodes", "entries": node_choices}],
		chosen_label,
		"Search nodes…",
		on_pick
	)
	picker.tooltip_text = "Click, then type part of a node's name to find it."
	if chosen_label == "":
		# The node was deleted (the run starts at START), or became aftercare (the save refuses it).
		picker.text = "▾  ⚠ Not a node a run can start at — pick another"
		picker.tooltip_text = "The node this ending started at was deleted, or is now aftercare. Pick another, or START."
	return picker


# What an exception's dropdown shows: its own row's choice (every other ending's only for an ending with no
# row, which the panel no longer lists).
func _ending_row_choice(link: Dictionary, ending: String) -> String:
	if JourneySequel.is_not_followed(link, ending):
		return SEQUEL_STOP_CHOICE
	for row: Dictionary in JourneySequel.start_rows_of(link):
		if str(row["ending"]) == ending:
			return _as_row_choice(str(row["start"]))
	return _other_endings_choice(link)


# What the "Every other ending" dropdown shows.
func _other_endings_choice(link: Dictionary) -> String:
	var other_endings: Dictionary = JourneySequel.other_endings_of(link)
	if bool(other_endings["stop"]):
		return SEQUEL_STOP_CHOICE
	return _as_row_choice(str(other_endings["start"]))


# A row's start node as a dropdown choice: this journey's START node is START ("").
func _as_row_choice(start: String) -> String:
	return "" if start == str(_owner._graph_model.get("start", "")) else start


# Sets what a run continued from `ending` does: start at a node, at START (""), or not continue at all
# (SEQUEL_STOP_CHOICE).
func _set_choice_for_ending(
	ending: String, ending_title: String, open_choice: bool, choice: String
) -> void:
	if choice == SEQUEL_STOP_CHOICE:
		_owner._journey_sequel_link = JourneySequel.with_stop(
			_owner._journey_sequel_link, ending, ending_title, open_choice
		)
		_owner._forget_the_audit()
		_owner._refresh_graph()
		show_journey_info_panel()
		return
	var start: String = choice
	if start == "":
		# An exception set to START stays listed: its row names START's node, shown as START.
		start = str(_owner._graph_model.get("start", ""))
	_set_start_for_ending(ending, ending_title, open_choice, start)


# Sets what every ending with no row of its own does, and redraws as _set_start_for_ending does.
func _set_choice_for_other_endings(choice: String) -> void:
	if choice == SEQUEL_STOP_CHOICE:
		_owner._journey_sequel_link = JourneySequel.with_other_endings(
			_owner._journey_sequel_link, true
		)
	else:
		_owner._journey_sequel_link = JourneySequel.with_other_endings(
			_owner._journey_sequel_link, false, choice
		)
	_owner._forget_the_audit()
	_owner._refresh_graph()
	show_journey_info_panel()


# Sets where a run continued from `ending` begins ("" = START, which removes its row) and redraws: the
# canvas, since a node a run begins at is part of the journey for the save checks, and this panel.
func _set_start_for_ending(
	ending: String, ending_title: String, open_choice: bool, start: String
) -> void:
	_owner._journey_sequel_link = JourneySequel.with_start(
		_owner._journey_sequel_link, ending, ending_title, start, open_choice
	)
	_owner._forget_the_audit()  # the places a run begins changed: the audit may be of one that is gone
	_owner._refresh_graph()
	show_journey_info_panel()


# ▶ TEST AS CONTINUED: saves, then test-plays this journey as a run continued from the picked ending:
# from the node its row names, with counters at their starting values and the TEST FROM HERE seeds
# standing in for what a finished run would carry over. Only the endings this journey continues from are
# offered, then "Any other ending" when every other ending continues. Nothing when it follows none.
func _add_test_as_continued(box: VBoxContainer, link: Dictionary, endings: Array) -> void:
	var ending_ids: Array = []
	var ending_labels: Array = []
	for ending: Dictionary in endings:
		if JourneySequel.follows(link, {"reached_node": str(ending["id"])}):
			ending_ids.append(str(ending["id"]))
			ending_labels.append(JourneySequel.label_of_ending(ending))
	if not bool(JourneySequel.other_endings_of(link)["stop"]):
		ending_ids.append(ANY_OTHER_ENDING_TEST)
		ending_labels.append("Any other ending")
	if ending_ids.is_empty():
		return
	(
		box
		. add_child(
			_side_field_label(
				"TEST AS CONTINUED FROM",
				"It starts with the seeds under TEST FROM HERE (on any node), given as a finished run would give them: only the kinds ticked in CARRIES OVER, and only flags, counters and items this journey has."
			)
		)
	)
	var picker: OptionButton = OptionButton.new()
	for label: String in ending_labels:
		picker.add_item(label)
	picker.selected = maxi(0, ending_ids.find(_owner._sequel_test_ending))
	_owner._sequel_test_ending = str(ending_ids[picker.selected])
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(picker)
	picker.item_selected.connect(
		func(index: int) -> void: _owner._sequel_test_ending = str(ending_ids[index])
	)
	box.add_child(picker)
	var test_btn: Button = UITheme.make_icon_btn(
		"▶  TEST AS CONTINUED", false, UITheme.PURPLE_BRIGHT
	)
	test_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	test_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			"Save the journey and play it as a run continued from that ending: from the node STARTS FROM names for it."
		)
	)
	test_btn.pressed.connect(_test_as_continued_from_the_picked_ending)
	box.add_child(test_btn)


# ▶ TEST AS CONTINUED pressed: "Any other ending" is a run whose ending has no row ("", none recorded).
func _test_as_continued_from_the_picked_ending() -> void:
	var ending: String = _owner._sequel_test_ending
	_owner._save_and_test_as_continued("" if ending == ANY_OTHER_ENDING_TEST else ending)


# The earlier journey as installed here (one of the builder's sequel candidates), or {} when it isn't
# installed or can't be continued.
func _installed_earlier_journey(link: Dictionary) -> Dictionary:
	for candidate: Dictionary in _owner._sequel_candidates:
		if str(candidate["journey_id"]) != str(link.get("id", "")):
			continue
		if bool(JourneySequel.can_continue_from(candidate, "")["ok"]):
			return candidate
	return {}


# What a STARTS FROM dropdown offers, as [{id, label}]: START first (id ""), then "Doesn't continue from
# here" (SEQUEL_STOP_CHOICE), then every other node in the graph's order except aftercare, which is where
# a run ends.
func _sequel_row_choices() -> Array:
	var nodes: Dictionary = _owner._graph_model.get("nodes", {})
	var start: String = str(_owner._graph_model.get("start", ""))
	var choices: Array = [
		{"id": "", "label": "START"},
		{"id": SEQUEL_STOP_CHOICE, "label": "Doesn't continue"},
	]
	var from_start: Dictionary = (
		JourneyGraph.reachable_ids(_owner._graph_model, start) if nodes.has(start) else {}
	)
	var aftercare: Dictionary = JourneyGraph.aftercare_ids(
		_owner._graph_model, _owner._journey_finish_node
	)
	for id: String in nodes:
		if id == start or (aftercare.has(id) and not from_start.has(id)):
			continue
		(
			choices
			. append(
				{
					"id": id,
					"label": JourneyData.graph_node_label(nodes, id, _owner._journey_minigames),
				}
			)
		)
	return choices


# What a STARTS FROM row's choice is called among `row_choices` (_sequel_row_choices). Doesn't continue
# reads "doesn't continue" in a row shown as "<ending>  →  <choice>".
func _choice_label(row_choices: Array, choice: String) -> String:
	if choice == SEQUEL_STOP_CHOICE:
		return "doesn't continue"
	for row_choice: Dictionary in row_choices:
		if str(row_choice["id"]) == choice:
			return str(row_choice["label"])
	return "⚠ not a node a run can start at"


# The button that copies the earlier journey's flags, counters and custom items into this one. A flag or
# counter is carried over only when this journey declares it, and a custom item only when this journey
# has the very same item, so without the copy little of a finished run would arrive. Nothing this
# journey already has is replaced.
func _add_copy_from_earlier_button(box: VBoxContainer, link: Dictionary) -> void:
	var earlier: Dictionary = {}
	for candidate: Dictionary in _owner._sequel_candidates:
		if str(candidate["journey_id"]) == str(link["id"]):
			earlier = candidate
	var copy_btn: Button = UITheme.make_icon_btn(
		"⧉ COPY ITS FLAGS, COUNTERS, ITEMS", false, UITheme.PURPLE_MID
	)
	copy_btn.tooltip_text = "Adds the earlier journey's flags, counters and custom items (with their pictures) to this journey. What this journey already has is left as it is."
	copy_btn.disabled = (
		earlier.is_empty() or not bool(JourneySequel.can_continue_from(earlier, "")["ok"])
	)
	var result: Label = _side_field_label(
		(
			"The earlier journey isn't installed here, so there is nothing to copy."
			if earlier.is_empty()
			else ""
		)
	)
	copy_btn.pressed.connect(
		func() -> void:
			var declared: Dictionary = JourneySequel.declarations_of(earlier)
			var before: int = (
				_owner._journey_flags.size()
				+ _owner._journey_counters.size()
				+ _owner._journey_items.size()
			)
			_owner._journey_flags = JourneyData.merge_by_id(
				_owner._journey_flags, declared["flags"], "name"
			)
			_owner._journey_counters = JourneyData.merge_by_id(
				_owner._journey_counters, declared["counters"], "name"
			)
			_owner._journey_items = JourneyData.merge_by_id(
				_owner._journey_items, declared["items"]
			)
			var added: int = (
				_owner._journey_flags.size()
				+ _owner._journey_counters.size()
				+ _owner._journey_items.size()
				- before
			)
			_owner._sequel_copy_note = (
				"Copied %d flag(s), counter(s) and item(s)." % added
				if added > 0
				else "Nothing to copy: this journey already has them all."
			)
			show_journey_info_panel()
	)
	box.add_child(copy_btn)
	if _owner._sequel_copy_note != "":
		result.text = _owner._sequel_copy_note
		_owner._sequel_copy_note = ""
	if result.text != "":
		box.add_child(result)
	else:
		result.free()  # never shown, so it is not left behind outside the tree


func _build_finish_section(box: VBoxContainer) -> void:
	var hint: Label = Label.new()
	hint.text = (
		'A button the player can press during a round to end the run early ("I came" — the F key). '
		+ "It plays an aftercare SEQUENCE (e.g. a winding-down storyboard → a gentle round) before the "
		+ "end screen. A round with its own aftercare link (drag the rose handle on its right side) "
		+ "offers it and plays that. Pick a DEFAULT below and every other round offers it too. A round "
		+ "with neither has no button. Aftercare sits off the main graph and ends in a node with no exit."
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	box.add_child(hint)

	box.add_child(
		_side_field_label(
			"BUTTON LABEL  (OPTIONAL)",
			(
				'What the button and its confirm card say. Blank says "%s".'
				% JourneyData.DEFAULT_FINISH_LABEL
			)
		)
	)
	var label_edit: LineEdit = LineEdit.new()
	label_edit.placeholder_text = JourneyData.DEFAULT_FINISH_LABEL
	label_edit.text = _owner._journey_finish_label
	label_edit.max_length = 24  # it sits in the HUD bar beside the other buttons
	UITheme.style_line_edit(label_edit)
	label_edit.text_changed.connect(func(v: String) -> void: _owner._journey_finish_label = v)
	box.add_child(label_edit)

	box.add_child(
		_side_field_label(
			"HOLD TEXT  (OPTIONAL)",
			(
				"What the overlay says while the player holds the button. A round's own aftercare "
				+ (
					'link can say something else. Blank says "%s".'
					% JourneyData.DEFAULT_FINISH_HOLD_TEXT
				)
			)
		)
	)
	var hold_edit: LineEdit = LineEdit.new()
	hold_edit.placeholder_text = JourneyData.DEFAULT_FINISH_HOLD_TEXT
	hold_edit.text = _owner._journey_finish_hold_text
	hold_edit.max_length = 40
	UITheme.style_line_edit(hold_edit)
	hold_edit.text_changed.connect(func(v: String) -> void: _owner._journey_finish_hold_text = v)
	box.add_child(hold_edit)

	box.add_child(_side_field_label("DEFAULT AFTERCARE — FIRST NODE  (OPTIONAL)"))
	var dd: OptionButton = OptionButton.new()
	var node_ids: Array = [""]  # index 0 = None
	dd.add_item("None — only rounds with their own link offer it")
	# The ENTRY to the aftercare sequence: a round, a storyboard or a silent fork
	# (JourneyGraph.can_begin_aftercare). Whatever the author wires off it, off the main graph, plays in
	# turn until a node with no exit → the end screen. Numbered per type in insertion order, with an
	# identifying stub to spot the node.
	var nodes: Dictionary = _owner._graph_model.get("nodes", {})
	var counts: Dictionary = {"round": 0, "storyboard": 0, "fork": 0}
	for id: String in nodes:
		var node: Dictionary = nodes[id]
		var ntype: String = str(node.get("type", ""))
		if not JourneyGraph.can_begin_aftercare(node):
			continue
		counts[ntype] += 1
		var stub: String = _finish_node_hint(ntype, node.get("data", {}))
		var label: String = FINISH_NODE_KIND_NAMES[ntype]
		dd.add_item("%s %d%s" % [label, counts[ntype], (" — " + stub) if stub != "" else ""])
		node_ids.append(id)
	dd.selected = maxi(0, node_ids.find(_owner._journey_finish_node))
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A long round name in the list must not widen the whole panel: the button shortens what it shows.
	dd.fit_to_longest_item = false
	dd.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UITheme.style_option_button(dd)

	# The default aftercare has no edge leading to it — nothing in the journey connects to it — so it
	# can sit anywhere, far from the main graph. This finds it: selects it and centres the canvas on it.
	var locate_btn: Button = UITheme.make_icon_btn("◎ SHOW", false, UITheme.PURPLE_MID)
	locate_btn.tooltip_text = "Select the default aftercare node and centre the graph on it"
	locate_btn.disabled = _owner._journey_finish_node == ""
	locate_btn.pressed.connect(
		func() -> void: _owner._locate_graph_node(_owner._journey_finish_node)
	)

	dd.item_selected.connect(
		func(i: int) -> void:
			# Undoable, as on a node's menu: undo restores the default aftercare with the graph. The
			# author has chosen, so a default that was cut is no longer taken back by a paste.
			_owner._push_undo()
			_owner._clip_default_aftercare = ""
			_owner._journey_finish_node = str(node_ids[i])
			locate_btn.disabled = _owner._journey_finish_node == ""
			_owner._refresh_graph()  # move the 🏁 DEFAULT badge to the new node live
	)
	var dd_row: HBoxContainer = HBoxContainer.new()
	dd_row.add_theme_constant_override("separation", 6)
	dd_row.add_child(dd)
	dd_row.add_child(locate_btn)
	box.add_child(dd_row)


# A short identifying stub for a finish-node dropdown entry: a round's name, or a storyboard's first
# speaker / start of its first line. "" when there's nothing to show.
func _finish_node_hint(ntype: String, data: Dictionary) -> String:
	if ntype == "round":
		return str(data.get("name", "")).strip_edges()
	if ntype == "fork":
		return str(data.get("title", "")).strip_edges()
	var lines: Array = data.get("lines", [])
	if lines.size() > 0 and lines[0] is Dictionary:
		var l: Dictionary = lines[0]
		var speaker: String = str(l.get("speaker", "")).strip_edges()
		if speaker != "":
			return speaker
		var text: String = str(l.get("text", "")).strip_edges()
		if text != "":
			return text.substr(0, 24)
	return ""


# Journey-scoped custom item manager (Slice 1: name/description/type/price + a stroke-effect bundle
# for modifiers). Items mutate _owner._journey_items in place; the list re-renders on structural change.
func _make_custom_items_section() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var header: Label = Label.new()
	header.text = "CUSTOM ITEMS"
	header.add_theme_color_override("font_color", UITheme.PURPLE_BRIGHT)
	header.add_theme_font_size_override("font_size", 13)
	box.add_child(header)
	var hint: Label = Label.new()
	hint.text = "Journey-specific items that bundle tuned effects or an override stroke. They appear in the item dropdowns."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	box.add_child(hint)

	# The list itself opens in a modal (it can get long); the side panel keeps only this entry point.
	var manage_btn: Button = Button.new()
	manage_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(manage_btn, UITheme.PURPLE_MID)
	manage_btn.pressed.connect(_open_items_manager_modal)
	_manage_items_btn = manage_btn
	_update_manage_items_label()
	box.add_child(manage_btn)
	return box


# The custom-item LIST lives in its own modal (not the cramped side panel) so a journey can define many
# items without crowding the builder. Rows edit/delete; ＋ ADD appends and opens the editor on top.
# _custom_items_list points at this modal's container while it's open, so any edit refreshes the list.
# Tall enough for what is actually in the list, capped so a long one still scrolls rather than running
# off the screen.
func _items_modal_height() -> int:
	var rows: int = (_owner._journey_items as Array).size()
	return clampi(ITEMS_MODAL_CHROME + rows * ITEMS_MODAL_ROW, ITEMS_MODAL_MIN, ITEMS_MODAL_MAX)


func _open_items_manager_modal() -> void:
	# Height follows the list instead of always reserving room for ten items. A journey with one item
	# used to open a 640px panel with a single row at the top and a void beneath it.
	var parts: Dictionary = UITheme.build_centered_modal(
		"CUSTOM ITEMS", UITheme.PURPLE_BRIGHT, Vector2i(560, _items_modal_height())
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	_owner.add_child(modal)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_custom_items_list = list
	_rebuild_custom_items_list()

	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD ITEM"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			_owner._journey_items.append(_default_custom_item())
			_rebuild_custom_items_list()
			_open_item_editor_modal(_owner._journey_items.size() - 1, true)
	)
	vbox.add_child(add_btn)

	var close_btn: Button = Button.new()
	close_btn.text = "DONE"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(close_btn, UITheme.PURPLE_BRIGHT)
	# Drop the container reference so a stray rebuild after close no-ops (the guard checks validity).
	var on_close: Callable = func() -> void:
		_custom_items_list = null
		_update_manage_items_label()
		modal.queue_free()
	close_btn.pressed.connect(on_close)
	vbox.add_child(close_btn)

	var backdrop: Control = modal.get_child(0) as Control
	if backdrop:
		backdrop.gui_input.connect(
			func(event: InputEvent) -> void:
				if UITheme.is_backdrop_click(event):
					on_close.call()
		)


func _update_manage_items_label() -> void:
	if is_instance_valid(_manage_items_btn):
		_manage_items_btn.text = tr("⚙ MANAGE ITEMS (%d)") % _owner._journey_items.size()


# Re-renders the custom-items rows into the tracked list container (the open modal's). No-op if no modal
# is up (the container is null/freed); always refreshes the side button's count.
func _rebuild_custom_items_list() -> void:
	_update_manage_items_label()
	if not is_instance_valid(_custom_items_list):
		return
	for c: Node in _custom_items_list.get_children():
		c.queue_free()
	if _owner._journey_items.is_empty():
		var empty: Label = Label.new()
		empty.text = "No custom items yet — add one below."
		empty.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		empty.add_theme_font_size_override("font_size", 11)
		_custom_items_list.add_child(empty)
		return
	for i: int in _owner._journey_items.size():
		_custom_items_list.add_child(_make_custom_item_row(i))


# A volume control and its audition button on one line, which is how they are used: set a level, hear
# it, adjust. They were stacked, and the button spanned the panel — the utility outweighing the setting.
#
# Volume reads as a PERCENTAGE everywhere now. The three storyboard/fork fields showed a raw "vol 0.60"
# while the item editor showed "VOLUME 60%", which is one idea wearing two faces.
func _make_volume_row(
	host: Node, target: Dictionary, key: String, default: float, read_path: Callable
) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var spin: SpinBox = SpinBox.new()
	spin.min_value = 0
	spin.max_value = 100
	spin.step = 1
	spin.suffix = "%"
	spin.value = 100.0 * float(target.get(key, default))
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(spin)
	spin.value_changed.connect(func(v: float) -> void: target[key] = v / 100.0)
	row.add_child(spin)

	row.add_child(
		_make_audio_test_button(
			host, read_path, func() -> float: return float(target.get(key, default))
		)
	)
	return row


# An audition button for an audio drop zone: press to hear the clip at the volume set beside it, press
# again to stop. Every audio field in the builder had a drop zone and no way to hear what landed in it,
# so a level was something an author set by eye and found out about in a round.
#
# Reads through CALLABLES rather than being handed values, because both the path and the volume change
# after this is built — dropping a different file or nudging the level has to affect the next press.
#
# The player is parented to the caller's container, so it is freed with the panel and nothing is left
# playing over a screen that has gone.
func _make_audio_test_button(host: Node, read_path: Callable, read_volume: Callable) -> Button:
	# The control itself is UITheme's — three editors offer it now. This wrapper only supplies how THIS
	# panel reports a problem, which is its status line.
	return UITheme.make_audio_test_button(
		host,
		read_path,
		read_volume,
		func(message: String) -> void: _owner._show_status(message, true)
	)


# The sound this item makes when it is used, INSTEAD of the standard click. A gunshot on a bullet or a
# thud on a punch is most of what makes an authored item feel like the thing it is named after, and the
# click is generic by design — layering both would only muddy it.
#
# Optional: an item without one keeps the click. Volume is stored alongside because an author's clip is
# whatever level it was recorded at, and the game cannot normalise it for them — which is also why it
# can be auditioned here. Setting a level by eye and finding out in a round is not a workflow.
func _add_item_sound_fields(body: VBoxContainer, item: Dictionary) -> void:
	body.add_child(_side_field_label("USE SOUND  (OPTIONAL)"))

	var zone: Control = load("res://scripts/journey_builder/DropZone.gd").new()
	zone.accepted_extensions = JourneyAudio.AUDIO_EXTENSIONS
	zone.picker_title = "Item use sound"
	if str(item.get("sound", "")) != "":
		zone.call_deferred("set_file", str(item["sound"]), false)
	zone.file_dropped.connect(func(path: String) -> void: item["sound"] = path)
	body.add_child(zone)

	var readout: Label = _side_field_label(
		"VOLUME  %d%%" % roundi(float(item.get("sound_volume", 1.0)) * 100.0)
	)
	body.add_child(readout)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var volume: HSlider = HSlider.new()
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.05
	volume.value = float(item.get("sound_volume", 1.0))
	volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	volume.value_changed.connect(
		func(v: float) -> void:
			item["sound_volume"] = v
			readout.text = tr("VOLUME  %d%%") % roundi(v * 100.0)
	)
	row.add_child(volume)
	row.add_child(
		_make_audio_test_button(
			row,
			func() -> String: return str(item.get("sound", "")),
			func() -> float: return float(item.get("sound_volume", 1.0))
		)
	)
	body.add_child(row)


func _default_custom_item() -> Dictionary:
	# Name starts blank so an untouched item reads as incomplete and cancels silently when the author
	# adds one and immediately dismisses the modal (see _close_item_editor).
	return {
		"id": JourneyData.new_item_id(),
		"name": "",
		"description": "",
		"category": "modifier",
		"price": 30,
		"duration_ms": JourneyData.ITEM_DEFAULT_DURATION_MS,
		"effects": [],
		"sound": "",
		"sound_volume": 1.0,
	}


func _default_item_effect(kind: String) -> Dictionary:
	if kind in _ITEM_AXIS_EFFECT_KINDS:
		return _default_boss_modifier(kind)
	match kind:
		"scale":
			return {"kind": "scale", "factor": 1.0}
		"clamp":
			return {"kind": "clamp", "min": 0, "max": 100}
		"score_multiplier":
			return {"kind": "score_multiplier", "factor": 2.0}
		"score_add":
			return {"kind": "score_add", "amount": 250}  # points awarded the instant it is used
		"coin_jackpot":
			return {"kind": "coin_jackpot", "factor": 2.0}
		"coin_penalty":
			return {"kind": "coin_penalty", "factor": 0.5}  # fraction of the round's coins KEPT
		"toll":
			return {"kind": "toll", "amount": 40}  # coins deducted on use
		"interest":
			return {"kind": "interest", "pct": 0.25}  # fraction of balance granted on use
		"flag":
			return {"kind": "flag", "flag": ""}  # run flag set on use (gates forks)
		"counter":
			return {"kind": "counter", "counter": "", "delta": 1}  # counter change on use
		"hud_hide":
			return {"kind": "hud_hide"}  # timed Fog — no tuning
		_:
			# Sensory (visual/audio) effects carry a 0.1–1.0 intensity (mapped through the catalog's
			# imin/imax at runtime); a few are binary (Blinded/Silence) and carry no tuning.
			var sensory: Dictionary = JourneyData.sensory_entry_by_kind(kind)
			if not sensory.is_empty() and sensory.has("idef"):
				return {"kind": kind, "intensity": float(sensory["idef"])}
			return {"kind": kind}  # reverse / block / blackout / binary sensory — no tuning


# Compact list row for one custom item: name + type badge, with EDIT (opens the editor
# modal) and DELETE. The full field set lives in _open_item_editor_modal so the journey
# panel stays short no matter how many items a journey defines.
func _make_custom_item_row(item_idx: int) -> Control:
	var item: Dictionary = _owner._journey_items[item_idx]
	var category: String = str(item.get("category", "modifier"))

	var card: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.PANEL_BG
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", style)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)

	var info: VBoxContainer = VBoxContainer.new()
	info.add_theme_constant_override("separation", 1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var name_lbl: Label = Label.new()
	var item_name: String = str(item.get("name", "")).strip_edges()
	name_lbl.text = item_name if item_name != "" else "(unnamed)"
	name_lbl.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	name_lbl.add_theme_font_size_override("font_size", 12)
	info.add_child(name_lbl)

	var badge: Label = Label.new()
	var fx_count: int = (item.get("effects", []) as Array).size()
	var fx_suffix: String = (
		(" · %d effect%s" % [fx_count, "" if fx_count == 1 else "s"]) if fx_count > 0 else ""
	)
	var badge_color: Color = UITheme.PURPLE_BRIGHT
	match category:
		"key":
			badge.text = "KEY"
			badge_color = UITheme.CYAN
		"override":
			badge.text = tr("OVERRIDE") + fx_suffix
			badge_color = UITheme.TOXIC_GREEN
		_:
			badge.text = "MODIFIER · %d effect%s" % [fx_count, "" if fx_count == 1 else "s"]
	badge.add_theme_color_override("font_color", badge_color)
	badge.add_theme_font_size_override("font_size", 10)
	info.add_child(badge)

	var edit_btn: Button = Button.new()
	edit_btn.text = "✎ EDIT"
	UITheme.style_button(edit_btn, UITheme.PURPLE_MID)
	edit_btn.pressed.connect(func() -> void: _open_item_editor_modal(item_idx))
	row.add_child(edit_btn)

	var del_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	del_btn.pressed.connect(
		func() -> void:
			_owner._journey_items.remove_at(item_idx)
			_rebuild_custom_items_list()
	)
	row.add_child(del_btn)
	return card


# Full editor for one custom item, in a centered modal. Everything mutates the live item
# dict in _owner._journey_items (mutate-in-place, like the rest of the builder — there is
# no cancel path). Closing re-renders the side list so the row's name/badge reflect edits.
func _open_item_editor_modal(item_idx: int, is_new: bool = false) -> void:
	if item_idx < 0 or item_idx >= _owner._journey_items.size():
		return
	var item: Dictionary = _owner._journey_items[item_idx]

	# Fill most of the window so the override timeline has room to show real script detail; a modifier/key
	# just leaves the extra space unused. Capped so it doesn't get absurd on very large monitors.
	var vp: Vector2 = _owner.get_viewport_rect().size
	var modal_size: Vector2i = Vector2i(mini(1400, int(vp.x * 0.94)), mini(980, int(vp.y * 0.92)))
	var parts: Dictionary = UITheme.build_centered_modal(
		"CUSTOM ITEM", UITheme.PURPLE_BRIGHT, modal_size
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	_owner.add_child(modal)

	# Fields scroll so a long effect bundle can't push DONE off the panel.
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	# Right-hand gutter so the scrollbar sits clear of the fields, as on the Stash panel.
	var gutter: MarginContainer = MarginContainer.new()
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 16)
	scroll.add_child(gutter)

	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_child(body)
	_fill_item_editor_body(body, item)

	var close_btn: Button = Button.new()
	close_btn.text = "DONE"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(close_btn, UITheme.PURPLE_BRIGHT)
	close_btn.pressed.connect(func() -> void: _close_item_editor(modal, item_idx, item, is_new))
	vbox.add_child(close_btn)

	# Backdrop click also dismisses (the backdrop is the modal's first child).
	var backdrop: Control = modal.get_child(0) as Control
	if backdrop:
		backdrop.gui_input.connect(
			func(event: InputEvent) -> void:
				if UITheme.is_backdrop_click(event):
					_close_item_editor(modal, item_idx, item, is_new)
		)


# Closes the item editor, then frees the modal and re-renders the list. A NEWLY-ADDED item that is
# still incomplete is discarded — so clicking ＋ ADD ITEM and then dismissing an untouched item leaves
# nothing behind. One with work in it but no name asks first, like a new character or setting. Editing
# an EXISTING item never deletes it, even if edited to be incomplete. Complete = has a name, and (unless
# it is a key, which needs none) at least one effect.
func _close_item_editor(modal: Control, item_idx: int, item: Dictionary, is_new: bool) -> void:
	if is_instance_valid(_item_prompt):
		return
	var unnamed: bool = str(item.get("name", "")).strip_edges() == ""
	if is_new and unnamed and not _journey_item_blank(item):
		_confirm_discard_unnamed_item(modal, item_idx, item)
		return
	if is_new and not _journey_item_complete(item):
		_discard_journey_item(item_idx, item)
		# Unnamed, it reached here blank — a bare Add-then-dismiss, a silent cancel. Named, the author
		# put work in, so say why it vanished rather than dropping it silently.
		if not unnamed:
			var is_override: bool = str(item.get("category", "modifier")) == "override"
			var reason: String = (
				"an override needs a main funscript"
				if is_override
				else "a modifier needs at least one effect"
			)
			_owner._show_status("Discarded incomplete item — %s." % reason, true)
	modal.queue_free()
	_rebuild_custom_items_list()


# Nothing put into a new item yet: still the type, price and duration ＋ ADD ITEM gave it, and no
# description, effect, script, image or sound. Closing one like this was backing out, so it goes without
# asking.
func _journey_item_blank(item: Dictionary) -> bool:
	var fresh: Dictionary = _default_custom_item()
	return (
		str(item.get("category", "")) == str(fresh["category"])
		and int(item.get("price", 0)) == int(fresh["price"])
		and int(item.get("duration_ms", 0)) == int(fresh["duration_ms"])
		and str(item.get("description", "")).strip_edges() == ""
		and (item.get("effects", []) as Array).is_empty()
		and str((item.get("scripts", {}) as Dictionary).get("main", "")) == ""
		and str(item.get("image", "")) == ""
		and str(item.get("sound", "")) == ""
	)


# Asks before a new, unnamed item with work in it is thrown away (UITheme.show_name_or_discard).
func _confirm_discard_unnamed_item(modal: Control, item_idx: int, item: Dictionary) -> void:
	var keep: Callable = func() -> void:
		if is_instance_valid(_item_name_edit):
			_item_name_edit.grab_focus()
	var discard: Callable = func() -> void:
		_discard_journey_item(item_idx, item)
		modal.queue_free()
		_rebuild_custom_items_list()
		_owner._show_status("Discarded the unnamed item — items need a name.", true)
	_item_prompt = UITheme.show_name_or_discard(
		modal,
		(
			"An item needs a name to be kept — it's what the shop and the inventory show. Name "
			+ "this one, or discard it?"
		),
		keep,
		discard
	)


# An item is complete enough to keep: it has a name, plus whatever its type needs to function — a key
# needs nothing more, an override needs a main funscript, a modifier needs at least one effect.
func _journey_item_complete(item: Dictionary) -> bool:
	if str(item.get("name", "")).strip_edges() == "":
		return false
	match str(item.get("category", "modifier")):
		"key":
			return true
		"override":
			return str((item.get("scripts", {}) as Dictionary).get("main", "")) != ""
		_:
			return not (item.get("effects", []) as Array).is_empty()


func _discard_journey_item(item_idx: int, item: Dictionary) -> void:
	_remove_same(_owner._journey_items, item_idx, item)


# Removes `entry` from `list`: at the index captured when its editor opened if it is still there, else
# wherever it now is — the list can't shift while an editor is up, but a rebuild underneath could.
static func _remove_same(list: Array, captured_idx: int, entry: Variant) -> void:
	if captured_idx >= 0 and captured_idx < list.size() and is_same(list[captured_idx], entry):
		list.remove_at(captured_idx)
		return
	for i: int in list.size():
		if is_same(list[i], entry):
			list.remove_at(i)
			return


# What a checkpoint can place on its backdrop. Its whole interface is two choices, which is why it goes
# first: the editor, the storage format and the image-anchoring maths get proved on the case with no
# dynamic content to complicate them.
func _checkpoint_layout_elements(data: Dictionary) -> Array:
	# The author's label is OPTIONAL but placeable: arranging hides the card it lived on, so without a
	# spot of its own it would vanish from a checkpoint that had one. The two actions are essential —
	# a save point you cannot leave is a trap.
	var label: String = str(data.get("name", "")).strip_edges()
	return [
		{
			"key": "name",
			"label": label.to_upper() if label != "" else "(checkpoint label)",
			"optional": true,
		},
		{"key": "save", "label": "💾  SAVE & QUIT", "accent": UITheme.AMBER},
		{"key": "continue", "label": "▶  CONTINUE", "accent": UITheme.PURPLE_BRIGHT},
	]


# What a shop can place on its backdrop: a slot per item it can ever offer, plus its title, the purse
# and the way out.
#
# The slots are how many items this shop CAN show, not how many it happens to draw — a pool shop picks
# different stock each visit, so an arrangement has to have room for a full draw or some of it has
# nowhere to go. The preview names them by position because which item lands in slot 1 is decided at
# play time and no arrangement can know it.
func _shop_layout_elements(shop_data: Dictionary) -> Array:
	var title: String = str(shop_data.get("title", "")).strip_edges()
	var elements: Array = [
		{
			"key": "title",
			"label": "// %s //" % title.to_upper() if title != "" else "(shop title)",
			"optional": true,
		},
		{"key": "coins", "label": "♦ COINS", "optional": true},
	]
	# What this shop can actually stock — the pinning dropdown offers these rather than every item in
	# the journey, since a slot reserved for something the shop never sells is a slot that stays empty.
	var stock: Array = []
	for id: String in JourneyData.shop_stock_candidates(shop_data, _all_item_ids()):
		stock.append({"value": id, "label": _item_display_name(id), "image": _item_image_path(id)})

	var slots: int = JourneyData.shop_offer_size(shop_data, _all_item_ids())
	for i: int in slots:
		var pinned: String = str(JourneyData.layout_slot(shop_data, "slot_%d" % i).get("item", ""))
		(
			elements
			. append(
				{
					"key": "slot_%d" % i,
					# A pinned slot shows what it is reserved for; an open one is named by position,
					# because which item lands there is decided when the shop is visited.
					"label": _item_display_name(pinned) if pinned != "" else "ITEM %d" % (i + 1),
					"sub": "♦ price",
					# A pinned slot previews its item's art, framed by the slot's own fit; an open one
					# has no item to show until the shop is visited.
					"image": _item_image_path(pinned) if pinned != "" else "",
					"items": stock,
					# What a pin actually means here depends on how this shop stocks itself, so the
					# editor is told rather than left to guess. The shop itself rather than a copy of
					# its guaranteed list: the editor can add to that list, and a snapshot would still
					# be warning about a pin that had just been made safe.
					"pool_mode": str(shop_data.get("mode", "pool")) != "fixed",
					"shop_target": shop_data,
					# Crop / fit / stretch for whatever item lands here, kept with this placement.
					"fit_in_layout": true,
				}
			)
		)
	elements.append({"key": "leave", "label": "▶ CONTINUE"})
	return elements


# What a fork can place on its backdrop: every choice, plus its title and description.
#
# Choices are keyed by INDEX, matching how default_path and timeout_path already refer to them — so
# reordering choices reassigns their positions, exactly as it reassigns those. Title and description are
# optional; the choices are not, because an arranged fork hides its card and a choice with nowhere to
# go would be a branch the player cannot reach.
func _fork_layout_elements(data: Dictionary, out: Array) -> Array:
	# The author's OWN words and art, not captions naming the fields. Arranging is a judgement about how
	# a real screen looks, and a box reading "DESCRIPTION" cannot tell anyone whether their sentence
	# fits over a door. A field left empty falls back to naming itself, so an unwritten title is still
	# something to position.
	var title: String = str(data.get("title", "")).strip_edges()
	var desc: String = str(data.get("description", "")).strip_edges()
	var elements: Array = [
		{"key": "title", "label": title.to_upper() if title != "" else "(title)", "optional": true},
		{"key": "description", "label": desc if desc != "" else "(description)", "optional": true},
	]
	for i: int in out.size():
		var edge: Dictionary = out[i] if out[i] is Dictionary else {}
		var name: String = str(edge.get("name", "")).strip_edges()
		(
			elements
			. append(
				{
					"key": "choice_%d" % i,
					"label": name if name != "" else "Path %d" % (i + 1),
					"sub": str(edge.get("description", "")).strip_edges(),
					"image": str(edge.get("image_path", "")),
					"image_fit": str(edge.get("image_fit", "")),
					# The LIVE edge, so the arrangement editor can change how this choice's art is
					# framed without the author leaving the picture to go and find the field. It is the
					# same property the choice's card uses — one image, one fit.
					"fit_target": edge,
				}
			)
		)
	return elements


# Opens the arrangement editor for a node, against whatever backdrop its setting resolves to. The
# button says what state the node is in, because "arrange" alone does not tell an author whether this
# node already has a layout or is still using its default card.
func _make_arrange_button(node: Dictionary, elements_source: Callable) -> Control:
	var button: Button = Button.new()
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var placed: int = (
		(node.get("layout", {}) as Dictionary).size()
		if node.get("layout", null) is Dictionary
		else 0
	)
	button.text = (
		"⛶ ARRANGE ON BACKGROUND  (%d placed)" % placed if placed > 0 else "⛶ ARRANGE ON BACKGROUND"
	)
	UITheme.style_button(button, UITheme.PURPLE_BRIGHT if placed > 0 else UITheme.PURPLE_MID)
	button.tooltip_text = (
		UITheme
		. wrap_tip(
			"Put this node's controls where they belong in the picture — a campfire to save at, a doorway to carry on through. Anything left unplaced keeps its usual position."
		)
	)
	button.pressed.connect(
		func() -> void:
			var editor: NodeLayoutEditor = NodeLayoutEditor.new()
			editor.journey_style = _arrangement_style(node)
			_owner.add_child(editor)
			# Asked for HERE, not when the button was built. A shop's slot count follows its item list,
			# and a fork's choices follow its edges — both can change while this panel is up, and a list
			# captured at build time showed the arrangement the node had one edit ago.
			editor.setup(
				node.get("layout", {}) if node.get("layout", null) is Dictionary else {},
				elements_source.call(),
				_builder_background_view(node)
			)
			# Re-show THIS node, not whatever the data happens to name. Reading node_id out of the data
			# gave "" for every graph node, and show_graph_node_editor("") falls through to the journey
			# panel — so closing the editor looked like it had deselected the node.
			var showing: String = _shown_node_id
			editor.done.connect(
				func(layout: Dictionary) -> void:
					node["layout"] = layout
					_owner._refresh_graph()
					show_graph_node_editor(showing)  # the button's placed-count changed
			)
	)
	return button


# The backdrop a node will actually show, resolved against the BUILDER's settings library rather than
# GameState's — the journey being edited is not the one loaded for play.
# The style the arrangement editor draws `node`'s boxes in: the look of the place the node is in, or the journey's,
# as the builder holds them now; null when that brings no look of its own. A player's JOURNEY STYLES switch has no
# say here: this is the creator's view.
func _arrangement_style(node: Dictionary) -> JourneyStyle:
	var stored: Dictionary = StyleInEffect.at_place(
		_owner.journey_style_in_effect(), _owner._journey_settings, node, true
	)
	return StyleInEffect.for_screen(stored)


func _builder_background_view(node: Dictionary) -> Dictionary:
	return JourneyData.resolved_background_view(_owner._journey_settings, node)


# This node's OWN backdrop and music, overriding whatever its setting supplies.
#
# For the one-off: a single checkpoint in a place that appears nowhere else does not deserve a whole
# setting minted for it. A setting is still the right answer for anywhere the story returns to, which is
# why this sits UNDER the picker rather than replacing it.
#
# Both are separate overrides, not a pair — a node may take its setting's music and its own picture, or
# the reverse. The precedence is already the runtime's: a node's own always wins over its setting's.
func _make_scene_override_section(node: Dictionary) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(_side_divider_line())

	var header: Label = Label.new()
	header.text = "JUST THIS NODE  (OPTIONAL)"
	header.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	header.add_theme_font_size_override("font_size", 10)
	header.tooltip_text = (
		UITheme
		. wrap_tip(
			"Overrides the setting above, for this node only. Leave empty to use the setting's backdrop and music."
		)
	)
	box.add_child(header)

	box.add_child(_make_override_image_row(node))
	box.add_child(_make_override_music_row(node))
	return box


func _make_override_image_row(node: Dictionary) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label("BACKGROUND"))

	var zone: PanelContainer = DropZoneScript.new()
	zone.accepted_extensions = JourneyData.ANIMATED_IMAGE_EXTENSIONS.duplicate()
	zone.picker_title = "Select Background Image"
	zone.picker_filters = [
		"*.png,*.jpg,*.jpeg,*.webp,*.gif,*.apng,*.mp4,*.m4v,*.webm,*.mkv,*.mov ; Background (image or animation)"
	]
	zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(zone)
	if str(node.get("image", "")) != "":
		# emit:false — set_file fires file_dropped by default, and this is a restore, not a drop.
		zone.call_deferred("set_file", str(node.get("image", "")), false)

	var fit: Control = _make_image_fit_field(node, "crop")
	var clear: Button = Button.new()
	clear.text = "✕ USE THE SETTING'S BACKGROUND"
	clear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button_subtle(clear, UITheme.DARK_TEXT, 9, 4, 10)

	var show_fields: Callable = func() -> void:
		var has_image: bool = str(node.get("image", "")) != ""
		fit.visible = has_image
		clear.visible = has_image
	show_fields.call()

	zone.file_dropped.connect(
		func(path: String) -> void:
			node["image"] = path
			show_fields.call()
	)
	clear.pressed.connect(
		func() -> void:
			node["image"] = ""
			zone.set_file("", false)
			show_fields.call()
	)
	col.add_child(fit)
	col.add_child(clear)
	return col


func _make_override_music_row(node: Dictionary) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	(
		col
		. add_child(
			_side_field_label(
				"SCENE MUSIC  (CONTINUES BETWEEN NODES)",
				(
					"The score under this node, in place of its setting's. It crossfades with whatever was "
					+ "playing, and keeps playing into the next node when that node asks for the same music — "
					+ "so a run of scenes can share one track without it restarting. For a one-off sting that "
					+ "plays over the music instead, use the audio accent."
				)
			)
		)
	)

	var zone: PanelContainer = DropZoneScript.new()
	zone.accepted_extensions = JourneyAudio.AUDIO_EXTENSIONS.duplicate()
	zone.picker_title = "Select Music"
	zone.picker_filters = ["*.ogg,*.mp3,*.wav ; Audio Files"]
	zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(zone)
	if str(node.get("bgm", "")) != "":
		zone.call_deferred("set_file", str(node.get("bgm", "")), false)

	var volume: Control = _make_volume_row(
		col,
		node,
		"bgm_volume",
		JourneyData.DEFAULT_BGM_VOLUME,
		func() -> String: return str(node.get("bgm", ""))
	)
	var clear: Button = Button.new()
	clear.text = "✕ USE THE SETTING'S MUSIC"
	clear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button_subtle(clear, UITheme.DARK_TEXT, 9, 4, 10)

	var show_fields: Callable = func() -> void:
		var has_clip: bool = str(node.get("bgm", "")) != ""
		volume.visible = has_clip
		clear.visible = has_clip
	show_fields.call()

	zone.file_dropped.connect(
		func(path: String) -> void:
			node["bgm"] = path
			show_fields.call()
	)
	clear.pressed.connect(
		func() -> void:
			node["bgm"] = ""
			zone.set_file("", false)
			show_fields.call()
	)
	col.add_child(volume)
	col.add_child(clear)
	return col


# A setting reference: which place, and which of its backgrounds. Used by every surface that can carry
# one — a storyboard node, one of its lines, a shop, a checkpoint, a fork.
#
# "(none)" is always first and always available, so a node can opt out of settings entirely and keep
# whatever image it already had. The variant picker only appears once a place is chosen, because a
# variant of nothing is not a thing an author can reason about.
func _make_setting_picker(holder: Dictionary, on_change: Callable = Callable()) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label("SETTING"))

	var settings: Array = _owner._journey_settings
	var place: OptionButton = OptionButton.new()
	place.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	place.clip_text = true
	UITheme.style_option_button(place)
	place.add_item("(none)")
	place.set_item_metadata(0, "")
	var current: String = str(holder.get("setting", ""))
	var selected: int = 0
	for i: int in settings.size():
		var setting: Dictionary = settings[i]
		var sname: String = str(setting.get("name", "")).strip_edges()
		place.add_item(sname if sname != "" else "(unnamed)")
		place.set_item_metadata(place.item_count - 1, str(setting.get("id", "")))
		if str(setting.get("id", "")) == current:
			selected = place.item_count - 1
	# A setting the journey no longer has still has to round-trip: dropping it from the list would
	# quietly rewrite the author's reference to whatever sat at index 0.
	if current != "" and selected == 0:
		place.add_item(tr("%s  (missing)") % current)
		place.set_item_metadata(place.item_count - 1, current)
		selected = place.item_count - 1
	place.selected = selected
	col.add_child(place)

	var variant_holder: VBoxContainer = VBoxContainer.new()
	variant_holder.add_theme_constant_override("separation", 4)
	col.add_child(variant_holder)

	var fill_variants: Callable = func() -> void:
		for c: Node in variant_holder.get_children():
			c.queue_free()
		var setting: Dictionary = JourneyData.setting_by_id(
			_owner._journey_settings, str(holder.get("setting", ""))
		)
		var backgrounds: Array = setting.get("backgrounds", [])
		if backgrounds.size() < 2:
			return  # one variant is the default and needs no choosing
		variant_holder.add_child(_side_field_label("BACKGROUND"))
		var variant: OptionButton = OptionButton.new()
		variant.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		variant.clip_text = true
		var want: String = str(holder.get("setting_bg", ""))
		var pick: int = 0
		for i: int in backgrounds.size():
			var bg: Dictionary = backgrounds[i]
			var bname: String = str(bg.get("name", "")).strip_edges()
			variant.add_item(bname if bname != "" else "Background %d" % (i + 1))
			variant.set_item_metadata(i, str(bg.get("id", "")))
			if str(bg.get("id", "")) == want:
				pick = i
		variant.selected = pick
		variant.item_selected.connect(
			func(i: int) -> void:
				holder["setting_bg"] = str(variant.get_item_metadata(i))
				if on_change.is_valid():
					on_change.call()
		)
		variant_holder.add_child(variant)
	fill_variants.call()

	place.item_selected.connect(
		func(i: int) -> void:
			holder["setting"] = str(place.get_item_metadata(i))
			# The old variant id belongs to the old place, so it would resolve to that place's default
			# rather than this one's. Clear it and let the new setting's first background stand.
			holder["setting_bg"] = ""
			fill_variants.call()
			if on_change.is_valid():
				on_change.call()
	)
	return col


# The journey's own score: several tracks, shuffled at runtime, under every non-playable node that does
# not override it. A playlist rather than one loop so a long journey does not wear a single track out.
func _make_journey_bgm_section() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var header: Label = Label.new()
	header.text = "JOURNEY MUSIC"
	header.add_theme_color_override("font_color", UITheme.CYAN)
	header.add_theme_font_size_override("font_size", 13)
	box.add_child(header)
	var hint: Label = Label.new()
	hint.text = (
		"Plays under storyboards, shops, checkpoints and forks — anything that is not a round. "
		+ "A setting's music or a storyboard's own overrides it. Several tracks shuffle; it pauses "
		+ "for a round and picks up where it left off."
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	box.add_child(hint)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	box.add_child(list)
	_journey_bgm_list = list
	_rebuild_journey_bgm_list()

	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD TRACK"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			_owner._journey_bgm.append("")
			_rebuild_journey_bgm_list()
	)
	box.add_child(add_btn)
	return box


func _rebuild_journey_bgm_list() -> void:
	if not is_instance_valid(_journey_bgm_list):
		return
	for c: Node in _journey_bgm_list.get_children():
		c.queue_free()
	for i: int in _owner._journey_bgm.size():
		_journey_bgm_list.add_child(_make_journey_bgm_row(i))
	if _owner._journey_bgm.is_empty():
		return
	# One volume for the whole playlist: a per-track level would be a mastering job, not an authoring
	# one. Built inline rather than through _make_volume_row, which writes into a Dictionary — the
	# journey volume is a plain field on the builder, and a carrier dict to bridge them would be more
	# machinery than the eight lines it saves.
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label: Label = Label.new()
	label.text = "VOLUME"
	label.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	label.add_theme_font_size_override("font_size", 10)
	row.add_child(label)
	var spin: SpinBox = SpinBox.new()
	spin.min_value = 0
	spin.max_value = 100
	spin.step = 1
	spin.suffix = "%"
	spin.value = roundi(_owner._journey_bgm_volume * 100.0)
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(spin)
	spin.value_changed.connect(
		func(value: float) -> void: _owner._journey_bgm_volume = clampf(value / 100.0, 0.0, 1.0)
	)
	row.add_child(spin)
	row.add_child(
		_make_audio_test_button(
			_journey_bgm_list,
			func() -> String:
				return str(_owner._journey_bgm[0]) if _owner._journey_bgm.size() > 0 else "",
			func() -> float: return _owner._journey_bgm_volume
		)
	)
	_journey_bgm_list.add_child(row)


func _make_journey_bgm_row(idx: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var zone: PanelContainer = DropZoneScript.new()
	zone.accepted_extensions = JourneyAudio.AUDIO_EXTENSIONS.duplicate()
	zone.picker_title = "Select Journey Music"
	zone.picker_filters = ["*.ogg,*.mp3,*.wav ; Audio Files"]
	zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(zone)
	if str(_owner._journey_bgm[idx]) != "":
		zone.call_deferred("set_file", str(_owner._journey_bgm[idx]), false)
	zone.file_dropped.connect(func(path: String) -> void: _owner._journey_bgm[idx] = path)
	var rm: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	rm.pressed.connect(
		func() -> void:
			_owner._journey_bgm.remove_at(idx)
			_rebuild_journey_bgm_list()
	)
	row.add_child(rm)
	return row


# ── Settings (journey-level reusable places) ────────────────────────────
# Same shape as the cast: a short list of rows in the journey panel, each setting's full field set in a
# modal. A setting is a PLACE — its backgrounds are variants of that place the way a character's
# portraits are expressions, and its music is what plays while the story is there. Storyboards, shops,
# checkpoints and forks reference one by id.
func _make_settings_section() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var header: Label = Label.new()
	header.text = "SETTINGS"
	header.add_theme_color_override("font_color", UITheme.CYAN)
	header.add_theme_font_size_override("font_size", 13)
	box.add_child(header)
	var hint: Label = Label.new()
	hint.text = (
		tr("Reusable places: a background and the music that belongs to it, defined once and ")
		+ tr("picked per node or per storyboard line. Consecutive scenes sharing a setting keep ")
		+ tr("the same track playing instead of restarting it.")
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	box.add_child(hint)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	box.add_child(list)
	_settings_list = list
	_rebuild_settings_list()

	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD SETTING"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			_owner._journey_settings.append(_default_setting())
			_rebuild_settings_list()
			_open_setting_editor_modal(_owner._journey_settings.size() - 1, true)
	)
	box.add_child(add_btn)
	return box


func _rebuild_settings_list() -> void:
	if not is_instance_valid(_settings_list):
		return
	for c: Node in _settings_list.get_children():
		c.queue_free()
	for i: int in _owner._journey_settings.size():
		_settings_list.add_child(_make_setting_row(i))


func _default_setting() -> Dictionary:
	# One empty background to start: a setting with none has nothing to show, and an author adding a
	# place almost always has its picture to hand.
	return {
		"id": JourneyData.new_setting_id(),
		"name": "",
		"backgrounds": [{"id": JourneyData.new_background_id(), "name": "", "path": ""}],
		"bgm": "",
		"bgm_volume": JourneyData.DEFAULT_BGM_VOLUME,
	}


func _make_setting_row(setting_idx: int) -> Control:
	var setting: Dictionary = _owner._journey_settings[setting_idx]

	var card: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.PANEL_BG
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", style)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)

	var info: VBoxContainer = VBoxContainer.new()
	info.add_theme_constant_override("separation", 1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var name_lbl: Label = Label.new()
	var sname: String = str(setting.get("name", "")).strip_edges()
	name_lbl.text = sname if sname != "" else "(unnamed)"
	name_lbl.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	name_lbl.add_theme_font_size_override("font_size", 12)
	info.add_child(name_lbl)

	var badge: Label = Label.new()
	var n_bg: int = (setting.get("backgrounds", []) as Array).size()
	var music: String = "  ·  ♪" if str(setting.get("bgm", "")) != "" else ""
	# Usage on the row, not just in the audit: it is what makes deleting a setting a decision rather
	# than a guess, and it says which of a grown library is safe to tidy away.
	var uses: int = _setting_uses(str(setting.get("id", "")))
	var used: String = "  ·  used %d×" % uses if uses > 0 else "  ·  unused"
	badge.text = "%d background%s%s%s" % [n_bg, "" if n_bg == 1 else "s", music, used]
	badge.add_theme_color_override("font_color", UITheme.CYAN if uses > 0 else UITheme.TEXT_HINT)
	badge.add_theme_font_size_override("font_size", 10)
	info.add_child(badge)

	var edit_btn: Button = Button.new()
	edit_btn.text = "✎ EDIT"
	UITheme.style_button(edit_btn, UITheme.PURPLE_MID)
	edit_btn.pressed.connect(func() -> void: _open_setting_editor_modal(setting_idx))
	row.add_child(edit_btn)

	var del_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	del_btn.pressed.connect(func() -> void: _confirm_delete_setting(setting_idx))
	row.add_child(del_btn)
	return card


func _setting_uses(setting_id: String) -> int:
	if setting_id == "":
		return 0
	# One walk of the graph counts every setting at once; per row it was a walk per setting.
	var count_all: Callable = func() -> Dictionary:
		return JourneyData.setting_reference_counts(_owner._graph_model.get("nodes", {}))
	var counts: Dictionary = _build_memo_get("setting_uses", count_all)
	return int(counts.get(setting_id, 0))


# Deleting an UNUSED setting is instant — there is nothing to lose and a confirmation for every tidy-up
# trains people to click through it. Deleting one that scenes point at asks first, because those
# references break silently: the scenes keep playing, just without the backdrop and music they were
# written around, and this editor has no undo to walk it back.
func _confirm_delete_setting(setting_idx: int) -> void:
	if setting_idx < 0 or setting_idx >= _owner._journey_settings.size():
		return
	var setting: Dictionary = _owner._journey_settings[setting_idx]
	var uses: int = _setting_uses(str(setting.get("id", "")))
	if uses == 0:
		_owner._journey_settings.remove_at(setting_idx)
		_rebuild_settings_list()
		return

	var name: String = str(setting.get("name", "")).strip_edges()
	_owner._show_builder_confirm(
		"DELETE SETTING",
		(
			'"%s" is used by %d place%s in this journey. Deleting it leaves them with no backdrop and no music.'
			% [name if name != "" else "(unnamed)", uses, "" if uses == 1 else "s"]
		),
		"DELETE ANYWAY",
		func() -> void:
			_owner._journey_settings.remove_at(setting_idx)
			_rebuild_settings_list()
	)


# Opens the full-screen editor for one setting. Replaces the modal that used to hold these fields: a
# setting is almost entirely about its art, and how a background is framed cannot be judged from a
# thumbnail in a 520px window. The editor edits the live dictionary, so closing needs no save step.
func _open_setting_editor_modal(setting_idx: int, is_new: bool = false) -> void:
	if setting_idx < 0 or setting_idx >= _owner._journey_settings.size():
		return
	var setting: Dictionary = _owner._journey_settings[setting_idx]
	var editor: SettingEditor = SettingEditor.new()
	editor.journey_style = _owner.journey_style_in_effect()
	_owner.add_child(editor)
	editor.setup(setting, is_new)
	editor.closed.connect(func() -> void: _close_setting_editor(setting_idx, setting, is_new))


# A NEWLY-ADDED setting leaving without a name is dropped. Blank, the author was just backing out, so it
# goes quietly; with something in it, the editor has already asked and this is the answer. A named
# setting is kept, art or not. Re-renders the row either way — the editor can change its name and
# variant count.
func _close_setting_editor(setting_idx: int, setting: Dictionary, is_new: bool) -> void:
	if is_new and str(setting.get("name", "")).strip_edges() == "":
		_remove_same(_owner._journey_settings, setting_idx, setting)
		if not SettingEditor.is_blank(setting):
			_owner._show_status("Discarded the unnamed setting — settings need a name.", true)
	_rebuild_settings_list()


# ── Counters (journey-level named numbers) ────────────────────────
# A counter has always existed just by being named in a node's SETS COUNTERS field. Declaring one here
# is optional and adds what a name alone cannot say: where it starts, how low and how high it can go,
# and what the player should see it called. Same shape as the cast and items sections — a row each,
# the fields in a modal.


func _build_counters_section(side_vbox: VBoxContainer) -> void:
	var hint: Label = Label.new()
	hint.text = (
		"Declare a counter to give it bounds: ammo that stops at 0, arousal that stops at 100. "
		+ "The clamp holds everywhere the counter is written — nodes, fork choices, items — so the "
		+ "journey can add and subtract freely without going out of range. Counters you never "
		+ "declare keep working exactly as before, unbounded and hidden."
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	side_vbox.add_child(hint)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	side_vbox.add_child(list)
	_counters_list = list
	_rebuild_counters_list()

	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD COUNTER"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			_owner._journey_counters.append(JourneyData.new_counter_def())
			_rebuild_counters_list()
			_open_counter_modal(_owner._journey_counters.size() - 1, true)
	)
	side_vbox.add_child(add_btn)

	# Most journeys reach this panel with counters already scattered through their nodes. Offering to
	# collect them beats asking the author to remember every name they typed months ago.
	var undeclared: Array = _undeclared_counter_names()
	if undeclared.is_empty():
		return
	var find_btn: Button = Button.new()
	find_btn.text = (
		"⌕ ADD THE %d COUNTER%s THIS JOURNEY USES"
		% [undeclared.size(), "" if undeclared.size() == 1 else "S"]
	)
	find_btn.tooltip_text = UITheme.wrap_tip(
		tr("Found in nodes, fork choices and loop conditions: %s") % ", ".join(undeclared)
	)
	find_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(find_btn, UITheme.PURPLE_MID)
	find_btn.pressed.connect(
		func() -> void:
			for name: String in undeclared:
				var def: Dictionary = JourneyData.new_counter_def(name)
				# Collected, not changed: these counters are already running unbounded, and a floor a
				# new row would have defaulted to is a rule the author never wrote.
				def["has_min"] = false
				_owner._journey_counters.append(def)
			show_journey_info_panel()
	)
	side_vbox.add_child(find_btn)


# Counter names the graph uses that no row covers yet — what ⌕ ADD THE N offers to declare.
func _undeclared_counter_names() -> Array:
	var out: Array = []
	for name: String in _counter_names_in_graph():
		if JourneyData.counter_def(_owner._journey_counters, name).is_empty():
			out.append(name)
	return out


func _rebuild_counters_list() -> void:
	if not is_instance_valid(_counters_list):
		return
	for c: Node in _counters_list.get_children():
		c.queue_free()
	for i: int in _owner._journey_counters.size():
		_counters_list.add_child(_make_counter_row(i))


func _make_counter_row(counter_idx: int) -> Control:
	var def: Dictionary = _owner._journey_counters[counter_idx]

	var card: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.PANEL_BG
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", style)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)

	var info: VBoxContainer = VBoxContainer.new()
	info.add_theme_constant_override("separation", 1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var name_lbl: Label = Label.new()
	var cname: String = str(def.get("name", "")).strip_edges()
	var label: String = str(def.get("label", "")).strip_edges()
	name_lbl.text = cname if cname != "" else "(unnamed)"
	if label != "":
		name_lbl.text += "  “%s”" % label
	name_lbl.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	name_lbl.add_theme_font_size_override("font_size", 12)
	info.add_child(name_lbl)

	# The range and the start are the whole point of declaring it, so they belong on the row rather
	# than behind a click — and an undeclared name the journey uses is worth saying out loud.
	var badge: Label = Label.new()
	var uses: int = _counter_uses(cname)
	badge.text = (
		"%s  ·  starts %d  ·  %s"
		% [
			JourneyData.counter_range_text(def),
			int(def.get("start", 0)),
			"used %d×" % uses if uses > 0 else "unused",
		]
	)
	if bool(def.get("shown", false)):
		badge.text += tr("  ·  👁 shown")
	badge.add_theme_color_override("font_color", UITheme.CYAN if uses > 0 else UITheme.TEXT_HINT)
	badge.add_theme_font_size_override("font_size", 10)
	info.add_child(badge)

	var edit_btn: Button = Button.new()
	edit_btn.text = "✎ EDIT"
	UITheme.style_button(edit_btn, UITheme.PURPLE_MID)
	edit_btn.pressed.connect(_open_counter_modal.bind(counter_idx))
	row.add_child(edit_btn)

	var del_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	del_btn.pressed.connect(_confirm_delete_counter.bind(counter_idx))
	row.add_child(del_btn)
	return card


# How many nodes and fork choices write or read this counter — the same "is this in use" answer the
# settings and cast rows give, and the check that catches a name typed two different ways.
func _counter_uses(name: String) -> int:
	if name == "":
		return 0
	# Every counter's tally from one walk of the graph (JourneyData.counter_use_counts), shared by the
	# rows of one panel build — a walk per row made the section cost counters × nodes.
	var count_all: Callable = func() -> Dictionary:
		return JourneyData.counter_use_counts(_owner._graph_model)
	var counts: Dictionary = _build_memo_get("counter_uses", count_all)
	return int(counts.get(name, 0))


# Every counter name a node, gate or loop uses — the graph half of the picker's list. Shared by the
# pickers of one panel build; read-only for callers.
func _counter_names_in_graph() -> Array:
	var list_all: Callable = func() -> Array:
		return JourneyData.counter_names_in_graph(_owner._graph_model)
	return _build_memo_get("counter_names_in_graph", list_all)


# Deleting a counter row deletes its RULES, never the counter: the nodes keep setting it and the gates
# keep reading it, unbounded again. That is mild enough to do without a prompt when nothing uses the
# name, and worth spelling out when something does.
func _confirm_delete_counter(counter_idx: int) -> void:
	if counter_idx < 0 or counter_idx >= _owner._journey_counters.size():
		return
	var def: Dictionary = _owner._journey_counters[counter_idx]
	var name: String = str(def.get("name", "")).strip_edges()
	var uses: int = _counter_uses(name)
	if uses == 0:
		_owner._journey_counters.remove_at(counter_idx)
		_rebuild_counters_list()
		return
	_owner._show_builder_confirm(
		"DELETE COUNTER",
		(
			(
				'"%s" is used %d× in this journey. Deleting the row drops its limits, starting value and '
				% [name, uses]
			)
			+ "label — the counter itself keeps working, unbounded and hidden, exactly as an undeclared "
			+ "counter always has."
		),
		"DELETE",
		func() -> void:
			_owner._journey_counters.remove_at(counter_idx)
			_rebuild_counters_list()
	)


func _open_counter_modal(counter_idx: int, is_new: bool = false) -> void:
	if counter_idx < 0 or counter_idx >= _owner._journey_counters.size():
		return
	var def: Dictionary = _owner._journey_counters[counter_idx]
	var parts: Dictionary = UITheme.build_centered_modal(
		"COUNTER", UITheme.PURPLE_BRIGHT, Vector2i(560, 640)
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	_owner.add_child(modal)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	_fill_counter_editor_body(body, def)

	var close_btn: Button = Button.new()
	close_btn.text = "DONE"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(close_btn, UITheme.PURPLE_BRIGHT)
	var name_field: Callable = func() -> LineEdit: return _counter_name_edit
	var close: Callable = func() -> void:
		_close_definition_editor(
			modal,
			"counter",
			_owner._journey_counters,
			counter_idx,
			def,
			is_new,
			JourneyData.new_counter_def(),
			"A counter needs a name to be kept — it's how nodes and gates change and test it.",
			name_field,
			_rebuild_counters_list
		)
	close_btn.pressed.connect(close)
	vbox.add_child(close_btn)

	var backdrop: Control = modal.get_child(0) as Control
	if backdrop:
		backdrop.gui_input.connect(
			func(event: InputEvent) -> void:
				if UITheme.is_backdrop_click(event):
					close.call()
		)


# Redraws itself on a change that moves the fields below it — ticking a bound on reveals its number,
# and a preset moves both at once.
func _fill_counter_editor_body(body: VBoxContainer, def: Dictionary) -> void:
	var rebuild: Callable = func() -> void: _fill_counter_editor_body(body, def)
	for c: Node in body.get_children():
		c.queue_free()

	body.add_child(
		_side_field_label(
			"NAME",
			"The name nodes and fork gates use — it must match what SETS COUNTERS writes, exactly."
		)
	)
	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "e.g. ammo"
	name_edit.text = str(def.get("name", ""))
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(v: String) -> void: def["name"] = v.strip_edges())
	body.add_child(name_edit)
	_focus_if_blank(name_edit)
	_counter_name_edit = name_edit

	body.add_child(
		_side_field_label("LABEL (OPTIONAL)", "What the player sees. Blank shows the name itself.")
	)
	var label_edit: LineEdit = LineEdit.new()
	label_edit.placeholder_text = "e.g. Handgun Ammo"
	label_edit.text = str(def.get("label", ""))
	UITheme.style_line_edit(label_edit)
	label_edit.text_changed.connect(func(v: String) -> void: def["label"] = v)
	body.add_child(label_edit)

	body.add_child(_side_section_separator())

	# The presets are the request in one click; the two fields below are the same thing, spelled out.
	body.add_child(
		_side_field_label(
			"LIMITS", "The counter can never leave this range, however it is changed."
		)
	)
	var presets: HBoxContainer = HBoxContainer.new()
	presets.add_theme_constant_override("separation", 6)
	for preset: Array in [
		["PERCENT", "percent", "0 to 100."],
		["RESOURCE", "resource", "Never below 0, no ceiling — ammo, keys, charges."],
		["FREE", "free", "No floor, no ceiling. How every counter behaved before."],
	]:
		var btn: Button = Button.new()
		btn.text = str(preset[0])
		btn.tooltip_text = UITheme.wrap_tip(str(preset[2]))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button(btn, UITheme.PURPLE_MID)
		btn.pressed.connect(
			func() -> void:
				def.merge(JourneyData.COUNTER_PRESETS[str(preset[1])], true)
				rebuild.call()
		)
		presets.add_child(btn)
	body.add_child(presets)

	_add_counter_bound_field(body, def, rebuild, true)
	_add_counter_bound_field(body, def, rebuild, false)

	body.add_child(_side_section_separator())

	body.add_child(
		_side_field_label(
			"STARTS AT", "The value every run begins with, before any node has changed it."
		)
	)
	var start_spin: SpinBox = SpinBox.new()
	start_spin.min_value = -999999
	start_spin.max_value = 999999
	start_spin.value = int(def.get("start", 0))
	UITheme.style_spin_box(start_spin)
	start_spin.value_changed.connect(func(v: float) -> void: def["start"] = int(v))
	body.add_child(start_spin)

	var shown_chk: CheckBox = CheckBox.new()
	shown_chk.text = "Show this counter to the player"
	shown_chk.tooltip_text = (
		UITheme
		. wrap_tip(
			"A pop in the corner when it changes, and a line in the inventory panel. Unshown counters still gate forks — silently."
		)
	)
	shown_chk.button_pressed = bool(def.get("shown", false))
	shown_chk.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	shown_chk.toggled.connect(func(on: bool) -> void: def["shown"] = on)
	body.add_child(shown_chk)

	body.add_child(_side_field_label("NOTE (OPTIONAL)", "For you, not the player."))
	var note_edit: LineEdit = LineEdit.new()
	note_edit.placeholder_text = "e.g. spent by the pistol fork, refilled at the shop"
	note_edit.text = str(def.get("note", ""))
	UITheme.style_line_edit(note_edit)
	note_edit.text_changed.connect(func(v: String) -> void: def["note"] = v)
	body.add_child(note_edit)


# One bound: the switch that turns it on, and the number it holds when it is on. Two fields rather
# than one with a magic "off" value, so "no ceiling" is a state rather than a number to guess.
func _add_counter_bound_field(
	body: VBoxContainer, def: Dictionary, rebuild: Callable, is_floor: bool
) -> void:
	var has_key: String = "has_min" if is_floor else "has_max"
	var value_key: String = "min" if is_floor else "max"
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var chk: CheckBox = CheckBox.new()
	chk.text = "FLOOR" if is_floor else "CEILING"
	chk.button_pressed = bool(def.get(has_key, false))
	chk.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	chk.custom_minimum_size = Vector2(110, 0)
	chk.toggled.connect(
		func(on: bool) -> void:
			def[has_key] = on
			rebuild.call()
	)
	row.add_child(chk)

	if bool(def.get(has_key, false)):
		var spin: SpinBox = SpinBox.new()
		spin.min_value = -999999
		spin.max_value = 999999
		spin.value = int(def.get(value_key, 0))
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_spin_box(spin)
		spin.value_changed.connect(func(v: float) -> void: def[value_key] = int(v))
		row.add_child(spin)
	else:
		var none: Label = Label.new()
		none.text = "no floor" if is_floor else "no ceiling"
		none.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		none.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		none.add_theme_font_size_override("font_size", 11)
		row.add_child(none)

	body.add_child(row)


# ── Flags (journey-level named booleans) ─────────────────────────
# The counter section's simpler twin: a flag is set or it is not, so a declaration is only its name,
# what to call it, and a note about why it exists. What declaring buys is the picker.


func _build_flags_section(side_vbox: VBoxContainer) -> void:
	var hint: Label = Label.new()
	hint.text = (
		"Flags remember that something happened — a door opened, a boss spared — and forks, loops "
		+ "and items read them later. Declaring one lists it wherever a flag is chosen, so a name is "
		+ "never typed twice and never typed wrong. Flags you never declare keep working as before."
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	side_vbox.add_child(hint)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	side_vbox.add_child(list)
	_flags_list = list
	_rebuild_flags_list()

	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD FLAG"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			_owner._journey_flags.append(JourneyData.new_flag_def())
			_rebuild_flags_list()
			_open_flag_modal(_owner._journey_flags.size() - 1, true)
	)
	side_vbox.add_child(add_btn)

	var undeclared: Array = _undeclared_flag_names()
	if undeclared.is_empty():
		return
	var find_btn: Button = Button.new()
	find_btn.text = (
		"⌕ ADD THE %d FLAG%s THIS JOURNEY USES"
		% [undeclared.size(), "" if undeclared.size() == 1 else "S"]
	)
	find_btn.tooltip_text = UITheme.wrap_tip(
		(
			tr("Found in nodes, fork choices, boss outcomes and loop conditions: %s")
			% ", ".join(undeclared)
		)
	)
	find_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(find_btn, UITheme.PURPLE_MID)
	find_btn.pressed.connect(
		func() -> void:
			for name: String in undeclared:
				_owner._journey_flags.append(JourneyData.new_flag_def(name))
			show_journey_info_panel()
	)
	side_vbox.add_child(find_btn)


# Flag names the graph uses that no row covers yet — what ⌕ ADD THE N offers to declare.
func _undeclared_flag_names() -> Array:
	var out: Array = []
	for name: String in _flag_names_in_use():
		if JourneyData.flag_def(_owner._journey_flags, name).is_empty():
			out.append(name)
	return out


func _rebuild_flags_list() -> void:
	if not is_instance_valid(_flags_list):
		return
	for c: Node in _flags_list.get_children():
		c.queue_free()
	for i: int in _owner._journey_flags.size():
		_flags_list.add_child(_make_flag_row(i))


func _make_flag_row(flag_idx: int) -> Control:
	var def: Dictionary = _owner._journey_flags[flag_idx]

	var card: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.PANEL_BG
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", style)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)

	var info: VBoxContainer = VBoxContainer.new()
	info.add_theme_constant_override("separation", 1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var name_lbl: Label = Label.new()
	var fname: String = str(def.get("name", "")).strip_edges()
	var label: String = str(def.get("label", "")).strip_edges()
	name_lbl.text = fname if fname != "" else "(unnamed)"
	if label != "":
		name_lbl.text += "  “%s”" % label
	name_lbl.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	name_lbl.add_theme_font_size_override("font_size", 12)
	info.add_child(name_lbl)

	var badge: Label = Label.new()
	var uses: int = _flag_uses(fname)
	badge.text = "used %d×" % uses if uses > 0 else "unused"
	var note: String = str(def.get("note", "")).strip_edges()
	if note != "":
		badge.text += "  ·  %s" % note
	badge.add_theme_color_override("font_color", UITheme.CYAN if uses > 0 else UITheme.TEXT_HINT)
	badge.add_theme_font_size_override("font_size", 10)
	info.add_child(badge)

	var edit_btn: Button = Button.new()
	edit_btn.text = "✎ EDIT"
	UITheme.style_button(edit_btn, UITheme.PURPLE_MID)
	edit_btn.pressed.connect(_open_flag_modal.bind(flag_idx))
	row.add_child(edit_btn)

	var del_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	del_btn.pressed.connect(_confirm_delete_flag.bind(flag_idx))
	row.add_child(del_btn)
	return card


# How many nodes, choices, boss outcomes and loops name this flag — the same "is this in use" answer
# the counter rows give, and the check that catches a name written two different ways.
func _flag_uses(name: String) -> int:
	if name == "":
		return 0
	# One walk for every flag (JourneyData.flag_use_counts) plus the mini-games' tiers, shared by the
	# rows of one panel build, as the counters are.
	var count_all: Callable = func() -> Dictionary:
		var tally: Dictionary = JourneyData.flag_use_counts(_owner._graph_model)
		for tier_flag: Variant in MiniGameLibrary.flag_names(_owner._journey_minigames):
			tally[str(tier_flag)] = int(tally.get(str(tier_flag), 0)) + 1
		return tally
	var counts: Dictionary = _build_memo_get("flag_uses", count_all)
	return int(counts.get(name, 0))


# Deleting a flag row deletes its NAME and note, never the flag: the nodes keep setting it and the
# gates keep reading it, just undeclared again.
func _confirm_delete_flag(flag_idx: int) -> void:
	if flag_idx < 0 or flag_idx >= _owner._journey_flags.size():
		return
	var def: Dictionary = _owner._journey_flags[flag_idx]
	var name: String = str(def.get("name", "")).strip_edges()
	var uses: int = _flag_uses(name)
	if uses == 0:
		_owner._journey_flags.remove_at(flag_idx)
		_rebuild_flags_list()
		return
	_owner._show_builder_confirm(
		"DELETE FLAG",
		(
			(
				'"%s" is used %d× in this journey. Deleting the row drops its label and note — the flag '
				% [name, uses]
			)
			+ "itself keeps working, and keeps appearing in the pickers because the journey still uses it."
		),
		"DELETE",
		func() -> void:
			_owner._journey_flags.remove_at(flag_idx)
			_rebuild_flags_list()
	)


# Closes a journey-panel flag or counter editor. A NEWLY-ADDED one leaving without a name is dropped: as
# it was made (still `fresh`, the name aside), quietly — the author was backing out; with anything set,
# after asking (UITheme.show_name_or_discard), the prompt living in the editor so the two close together.
# A named one is kept. `noun` names the kind ("flag"), `why` says what the name is for, and `name_field`
# returns the editor's live name field.
func _close_definition_editor(
	modal: Control,
	noun: String,
	list: Array,
	idx: int,
	def: Dictionary,
	is_new: bool,
	fresh: Dictionary,
	why: String,
	name_field: Callable,
	rebuild: Callable
) -> void:
	if modal.has_meta(NAME_PROMPT_META) and is_instance_valid(modal.get_meta(NAME_PROMPT_META)):
		return
	var unnamed: bool = str(def.get("name", "")).strip_edges() == ""
	var finish: Callable = func() -> void:
		modal.queue_free()
		rebuild.call()
	if not (is_new and unnamed):
		finish.call()
		return
	if _matches_fresh(def, fresh):
		_remove_same(list, idx, def)
		finish.call()
		return
	var keep: Callable = func() -> void:
		var field: LineEdit = name_field.call()
		if is_instance_valid(field):
			field.grab_focus()
	var discard: Callable = func() -> void:
		_remove_same(list, idx, def)
		finish.call()
		_owner._show_status("Discarded the unnamed %s — %ss need a name." % [noun, noun], true)
	var prompt: Control = UITheme.show_name_or_discard(
		modal, why + " Name this one, or discard it?", keep, discard
	)
	modal.set_meta(NAME_PROMPT_META, prompt)


# Whether a definition is still exactly as ＋ ADD made it, its (blank) name aside.
static func _matches_fresh(def: Dictionary, fresh: Dictionary) -> bool:
	for key: Variant in fresh:
		if str(key) == "name":
			continue
		var value: Variant = def.get(key, fresh[key])
		if value is String:
			if str(value).strip_edges() != str(fresh[key]):
				return false
		elif value != fresh[key]:
			return false
	return true


# A just-added flag or counter opens with its name field ready to type in. Deferred, because a field can
# only take focus once it is in the tree — and an existing one keeps the cursor out of its name.
func _focus_if_blank(name_edit: LineEdit) -> void:
	if name_edit.text.strip_edges() == "":
		name_edit.grab_focus.call_deferred()


func _open_flag_modal(flag_idx: int, is_new: bool = false) -> void:
	if flag_idx < 0 or flag_idx >= _owner._journey_flags.size():
		return
	var def: Dictionary = _owner._journey_flags[flag_idx]
	var parts: Dictionary = UITheme.build_centered_modal(
		"FLAG", UITheme.PURPLE_BRIGHT, Vector2i(560, 420)
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	_owner.add_child(modal)

	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(body)

	body.add_child(
		_side_field_label(
			"NAME", "The name nodes and gates use — it must match what sets the flag, exactly."
		)
	)
	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "e.g. found_key"
	name_edit.text = str(def.get("name", ""))
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(v: String) -> void: def["name"] = v.strip_edges())
	body.add_child(name_edit)
	_focus_if_blank(name_edit)

	body.add_child(_side_field_label("LABEL (OPTIONAL)", "A readable name for the pickers."))
	var label_edit: LineEdit = LineEdit.new()
	label_edit.placeholder_text = "e.g. Found the key"
	label_edit.text = str(def.get("label", ""))
	UITheme.style_line_edit(label_edit)
	label_edit.text_changed.connect(func(v: String) -> void: def["label"] = v)
	body.add_child(label_edit)

	body.add_child(_side_field_label("NOTE (OPTIONAL)", "For you, not the player."))
	var note_edit: LineEdit = LineEdit.new()
	note_edit.placeholder_text = "e.g. set by the mercy fork, read by the ending"
	note_edit.text = str(def.get("note", ""))
	UITheme.style_line_edit(note_edit)
	note_edit.text_changed.connect(func(v: String) -> void: def["note"] = v)
	body.add_child(note_edit)

	var close_btn: Button = Button.new()
	close_btn.text = "DONE"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(close_btn, UITheme.PURPLE_BRIGHT)
	var name_field: Callable = func() -> LineEdit: return name_edit
	var close: Callable = func() -> void:
		_close_definition_editor(
			modal,
			"flag",
			_owner._journey_flags,
			flag_idx,
			def,
			is_new,
			JourneyData.new_flag_def(),
			"A flag needs a name to be kept — it's what nodes set and gates check.",
			name_field,
			_rebuild_flags_list
		)
	close_btn.pressed.connect(close)
	vbox.add_child(close_btn)

	var backdrop: Control = modal.get_child(0) as Control
	if backdrop:
		backdrop.gui_input.connect(
			func(event: InputEvent) -> void:
				if UITheme.is_backdrop_click(event):
					close.call()
		)


# ── Cast roster (journey-level storyboard characters) ───────────────────────
# Same shape as the custom-items section: a short list of rows in the journey panel, each character's
# full field set (name / portrait / default side) living in a modal. Characters mutate
# _owner._journey_characters in place; a storyboard line's stage references them by id.
func _make_characters_section() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var header: Label = Label.new()
	header.text = "CAST"
	header.add_theme_color_override("font_color", UITheme.PURPLE_BRIGHT)
	header.add_theme_font_size_override("font_size", 13)
	box.add_child(header)
	var hint: Label = Label.new()
	hint.text = (
		tr("Characters for storyboards: define a portrait once, then pick it per line. ")
		+ tr(
			"Portraits show ~half-screen over the background; two can share the stage (left + right)."
		)
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	box.add_child(hint)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	box.add_child(list)
	_characters_list = list
	_rebuild_characters_list()

	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD CHARACTER"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			_owner._journey_characters.append(_default_character())
			_rebuild_characters_list()
			_open_character_editor_modal(_owner._journey_characters.size() - 1, true)
	)
	box.add_child(add_btn)
	return box


func _rebuild_characters_list() -> void:
	if not is_instance_valid(_characters_list):
		return
	for c: Node in _characters_list.get_children():
		c.queue_free()
	for i: int in _owner._journey_characters.size():
		_characters_list.add_child(_make_character_row(i))


func _default_character() -> Dictionary:
	# Blank name → reads as incomplete, cancels silently on dismiss. Starts with the three seeded
	# positions (draggable per character) and no portraits yet.
	return {
		"id": JourneyData.new_character_id(),
		"name": "",
		"portraits": [],
		"placements": JourneyData.default_character_placements(),
	}


# Compact row: name + default-side badge, with EDIT (opens the modal) and DELETE.
func _make_character_row(char_idx: int) -> Control:
	var chr: Dictionary = _owner._journey_characters[char_idx]

	var card: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.PANEL_BG
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", style)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)

	var info: VBoxContainer = VBoxContainer.new()
	info.add_theme_constant_override("separation", 1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var name_lbl: Label = Label.new()
	var cname: String = str(chr.get("name", "")).strip_edges()
	name_lbl.text = cname if cname != "" else "(unnamed)"
	name_lbl.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	name_lbl.add_theme_font_size_override("font_size", 12)
	info.add_child(name_lbl)

	var badge: Label = Label.new()
	var n_portraits: int = (chr.get("portraits", []) as Array).size()
	badge.text = "%d portrait%s" % [n_portraits, "" if n_portraits == 1 else "s"]
	badge.add_theme_color_override(
		"font_color", UITheme.PURPLE_BRIGHT if n_portraits > 0 else UITheme.TEXT_HINT
	)
	badge.add_theme_font_size_override("font_size", 10)
	info.add_child(badge)

	var edit_btn: Button = Button.new()
	edit_btn.text = "✎ EDIT"
	UITheme.style_button(edit_btn, UITheme.PURPLE_MID)
	edit_btn.pressed.connect(func() -> void: _open_character_editor_modal(char_idx))
	row.add_child(edit_btn)

	var del_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	del_btn.pressed.connect(
		func() -> void:
			_owner._journey_characters.remove_at(char_idx)
			_rebuild_characters_list()
	)
	row.add_child(del_btn)
	return card


# Opens the full-screen editor for one character. Replaces the modal that used to hold these fields,
# and the separate positions editor with it: a portrait and where it stands are one judgement, and
# splitting them meant choosing an expression, closing, opening positions, and remembering what you had
# just seen. The editor edits the live character, so closing needs no save step.
func _open_character_editor_modal(char_idx: int, is_new: bool = false) -> void:
	if char_idx < 0 or char_idx >= _owner._journey_characters.size():
		return
	var chr: Dictionary = _owner._journey_characters[char_idx]
	var editor: CharacterEditor = CharacterEditor.new()
	_owner.add_child(editor)
	# The settings library so the stage can be dressed: a portrait is judged against the room it will
	# stand in, not against flat grey.
	editor.setup(chr, _owner._journey_settings, is_new)
	editor.closed.connect(func() -> void: _close_character_editor(char_idx, chr, is_new))


# A NEWLY-ADDED character with no name is discarded on close — the editor has already asked, so this
# is the author's answer, and the status line records it. A named character is kept even without
# portraits — the author clearly meant it.
func _close_character_editor(char_idx: int, chr: Dictionary, is_new: bool) -> void:
	if is_new and str(chr.get("name", "")).strip_edges() == "":
		_remove_same(_owner._journey_characters, char_idx, chr)
		_owner._show_status("Discarded the unnamed character — characters need a name.", true)
	_rebuild_characters_list()


# A VBox filling a PanelContainer (helper for the compact card rows above).
func panel_col(panel: PanelContainer) -> VBoxContainer:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)
	return col


# Fills the item-editor modal body with the item's fields. Structural changes (type
# switch, add/remove effect) refill the body in place via a fresh `rebuild` Callable —
# built here rather than passed in so it can't capture a not-yet-assigned local.
func _fill_item_editor_body(body: VBoxContainer, item: Dictionary) -> void:
	var rebuild: Callable = func() -> void: _fill_item_editor_body(body, item)
	for c: Node in body.get_children():
		c.queue_free()

	body.add_child(_side_field_label("NAME"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.text = str(item.get("name", ""))
	name_edit.placeholder_text = "Item name..."
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(v: String) -> void: item["name"] = v)
	body.add_child(name_edit)
	_item_name_edit = name_edit

	body.add_child(_side_field_label("DESCRIPTION"))
	var desc_edit: LineEdit = LineEdit.new()
	desc_edit.text = str(item.get("description", ""))
	UITheme.style_line_edit(desc_edit)
	desc_edit.text_changed.connect(func(v: String) -> void: item["description"] = v)
	body.add_child(desc_edit)

	_add_item_sound_fields(body, item)

	body.add_child(_side_field_label("TYPE"))
	var type_dd: OptionButton = OptionButton.new()
	type_dd.add_item("Modifier (effect bundle)")  # 0
	type_dd.add_item("Key (fork gate)")  # 1
	type_dd.add_item("Override (funscript takeover)")  # 2
	type_dd.selected = ({"modifier": 0, "key": 1, "override": 2}).get(
		str(item.get("category", "modifier")), 0
	)
	type_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(type_dd)
	type_dd.item_selected.connect(
		func(i: int) -> void:
			item["category"] = ["modifier", "key", "override"][clampi(i, 0, 2)]
			if item["category"] == "modifier":
				if not item.has("effects"):
					item["effects"] = []
				if not item.has("duration_ms"):
					item["duration_ms"] = JourneyData.ITEM_DEFAULT_DURATION_MS
			elif item["category"] == "override":
				if not item.has("scripts"):
					item["scripts"] = {"main": "", "axes": {}, "vibes": {}}
				if not item.has("immune_to_effects"):
					item["immune_to_effects"] = true
			rebuild.call()
	)
	body.add_child(type_dd)

	body.add_child(_side_field_label("PRICE (♦)"))
	var price_spin: SpinBox = SpinBox.new()
	price_spin.min_value = 0
	price_spin.max_value = 9999
	price_spin.value = int(item.get("price", 0))
	UITheme.style_spin_box(price_spin)
	price_spin.value_changed.connect(func(v: float) -> void: item["price"] = int(v))
	body.add_child(price_spin)

	if str(item.get("category", "modifier")) == "modifier":
		body.add_child(_side_field_label("DURATION (SECONDS)"))
		var dur_spin: SpinBox = SpinBox.new()
		dur_spin.min_value = 1
		dur_spin.max_value = 600
		dur_spin.value = maxi(
			1, int(item.get("duration_ms", JourneyData.ITEM_DEFAULT_DURATION_MS)) / 1000
		)
		UITheme.style_spin_box(dur_spin)
		dur_spin.value_changed.connect(func(v: float) -> void: item["duration_ms"] = int(v) * 1000)
		body.add_child(dur_spin)

		_fill_item_effects_editor(body, item, rebuild, "EFFECTS")

	if str(item.get("category", "modifier")) == "override":
		_fill_item_override_section(body, item, rebuild)

	body.add_child(_side_field_label("ITEM IMAGE (OPTIONAL)"))
	var img_zone: PanelContainer = DropZoneScript.new()
	img_zone.accepted_extensions = ["png", "jpg", "jpeg", "webp"]
	img_zone.picker_title = "Select Item Image"
	img_zone.picker_filters = ["*.png,*.jpg,*.jpeg,*.webp ; Image Files"]
	img_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var img_zone_row: HBoxContainer = _make_zone_row(img_zone)
	body.add_child(img_zone_row)
	if str(item.get("image", "")) != "":
		img_zone.call_deferred("set_file", item["image"])
	var img_rm: Button = _make_row_btn("✕", "REMOVE IMAGE")
	img_rm.visible = str(item.get("image", "")) != ""
	img_rm.pressed.connect(
		func() -> void:
			item["image"] = ""
			img_zone.call_deferred("set_file", "")
			img_rm.visible = false
	)
	img_zone.file_dropped.connect(
		func(p: String) -> void:
			item["image"] = p
			img_rm.visible = p != ""
	)
	img_zone_row.add_child(img_rm)


# The shared EFFECTS bundle editor (existing rows + an add dropdown). Used by modifier items and — so a
# custom override can pack a punch beyond the stroke — by override items too. `label` heads the section.
func _fill_item_effects_editor(
	body: VBoxContainer,
	item: Dictionary,
	rebuild: Callable,
	label: String,
	on_tune: Callable = Callable()
) -> void:
	if not item.has("effects"):
		item["effects"] = []
	body.add_child(_side_field_label(label))
	var effects: Array = item.get("effects", [])
	for ei: int in effects.size():
		body.add_child(_make_item_effect_row(item, ei, rebuild, on_tune))
		var axis_note: String = str(
			_ITEM_AXIS_NOTES.get(str((effects[ei] as Dictionary).get("kind", "")), "")
		)
		if axis_note != "":
			body.add_child(_item_axis_note(axis_note))
	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD EFFECT"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button_subtle(add_btn, UITheme.PURPLE_MID, 8, 6, 11)
	var add_effect: Callable = func(kind: Variant) -> void:
		(item["effects"] as Array).append(_default_item_effect(str(kind)))
		rebuild.call()
	add_btn.pressed.connect(
		func() -> void:
			CatalogPicker.open(add_btn, _item_effect_groups(), add_effect, "Search effects…")
	)
	body.add_child(add_btn)


# ── Override item authoring (see OVERRIDE_ITEMS_DESIGN.md §7) ─────────────────
# An override item plays a bundled funscript over the round when used. The author drops a MAIN stroke
# funscript; sibling axis (.L1/.R1/…) and vib (.vib1/.vib2) files next to it are paired automatically,
# mirroring the round importer. A small curve preview + a read-back (duration + channels) shows what
# was imported, and a toggle sets whether it plays raw (immune to active effects/curses) or not.
func _fill_item_override_section(body: VBoxContainer, item: Dictionary, rebuild: Callable) -> void:
	var scripts: Dictionary = item.get("scripts", {})
	var main_path: String = str(scripts.get("main", ""))

	body.add_child(_side_field_label("MAIN FUNSCRIPT"))
	var main_zone: PanelContainer = DropZoneScript.new()
	main_zone.accepted_extensions = JourneyData.FUNSCRIPT_EXTENSIONS.duplicate()
	main_zone.picker_title = "Select Override Funscript"
	main_zone.picker_filters = ["*.funscript ; Funscript"]
	main_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(main_zone)
	if main_path != "":
		# Display only — pass emit=false so restoring the path on a rebuild doesn't re-fire file_dropped,
		# which would call rebuild again → set_file → file_dropped → … an infinite loop that crashes.
		main_zone.call_deferred("set_file", main_path, false)
	main_zone.file_dropped.connect(
		func(p: String) -> void:
			_set_override_main(item, p)
			rebuild.call()
	)

	var refresh_preview: Callable = Callable()  # re-applies the effect preview to the stroke, view-preserving
	if main_path != "":
		refresh_preview = _fill_override_timeline(body, item, scripts)
		var clear_btn: Button = Button.new()
		clear_btn.text = "✕ CLEAR BUNDLE"
		clear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button(clear_btn, UITheme.PURPLE_MID)
		clear_btn.pressed.connect(
			func() -> void:
				item["scripts"] = {"main": "", "axes": {}, "vibes": {}}
				item["duration_ms"] = 0
				item.erase("trim")
				rebuild.call()
		)
		body.add_child(clear_btn)
	else:
		(
			body
			. add_child(
				_side_hint(
					"Drop a .funscript. Sibling axis (.L1/.R1/…) and vib (.vib1/.vib2) files next to it are added automatically."
				)
			)
		)

	body.add_child(_side_section_separator())
	var immune_chk: CheckBox = CheckBox.new()
	immune_chk.text = "Ignore active effects / curses (play raw)"
	immune_chk.button_pressed = bool(item.get("immune_to_effects", true))
	immune_chk.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	# Refresh the preview on toggle — a stroke effect only shows on the stroke when it won't play raw.
	immune_chk.toggled.connect(
		func(on: bool) -> void:
			item["immune_to_effects"] = on
			if refresh_preview.is_valid():
				refresh_preview.call()
	)
	body.add_child(immune_chk)
	if main_path != "":
		body.add_child(_make_play_length_field(item, scripts))

	# An override can ALSO carry an effects bundle (score / sensory / modifier), applied while it plays.
	# `refresh_preview` (on_tune) repaints the stroke preview live as a stroke effect is tuned.
	body.add_child(_side_section_separator())
	_fill_item_effects_editor(
		body, item, rebuild, "EFFECTS  (OPTIONAL — APPLIED WHILE IT PLAYS)", refresh_preview
	)


# Sets the override's MAIN funscript and auto-pairs sibling axis/vib scripts by filename (like the round
# importer). Stores the derived bundle duration for shop display (the runtime recomputes it exactly).
func _set_override_main(item: Dictionary, path: String) -> void:
	var scripts: Dictionary = {"main": path, "axes": {}, "vibes": {}}
	var siblings: Dictionary = ImportScanner.find_sibling_scripts(
		path.get_base_dir(), ImportScanner.strip_script_suffix(path)
	)
	for axis_name: Variant in siblings.get("axis", {}):
		scripts["axes"][str(axis_name)] = str(siblings["axis"][axis_name])
	for vib_name: Variant in siblings.get("vib", {}):
		scripts["vibes"][0 if str(vib_name) == "vib1" else 1] = str(siblings["vib"][vib_name])
	item["scripts"] = scripts
	item.erase("trim")  # a freshly dropped script starts untrimmed
	item["duration_ms"] = _override_bundle_duration_ms(scripts)


# The override authoring timeline: a wide, seekable curve of every channel with draggable IN/OUT handles
# and exact Start/End fields (two-way synced), so a favourite script can be sliced to a section by feel or
# by number. Edits write the window straight onto the item — no panel rebuild, so focus/scroll hold.
# Returns a `refresh_preview` Callable: the effects editor / immune toggle call it to re-apply the effect
# preview to the main stroke in place (no panel rebuild, so zoom/window hold). Empty Callable if no script.
func _fill_override_timeline(
	body: VBoxContainer, item: Dictionary, scripts: Dictionary
) -> Callable:
	var full_ms: int = _override_bundle_duration_ms(scripts)  # untrimmed length bounds the window
	if full_ms <= 0:
		body.add_child(_side_hint("Couldn't read the funscript."))
		return Callable()
	var trim: Dictionary = item.get("trim", {})
	var in_ms0: int = clampi(int(trim.get("in_ms", 0)), 0, full_ms)
	var out_raw: int = int(trim.get("out_ms", 0))
	var out_ms0: int = out_raw if out_raw > 0 else full_ms

	var timeline: OverrideTimeline = OverrideTimeline.new()
	# A comfortable slice of the window height — tall enough to read, not so tall the stroke looks stretched.
	timeline.custom_minimum_size = Vector2(
		0, clampi(int(_owner.get_viewport_rect().size.y * 0.36), 240, 460)
	)
	var main_raw: Array = JourneyData.read_funscript_actions(str(scripts.get("main", "")))
	# When it won't play raw AND carries a stroke effect (scale/clamp/reverse/block), preview the TRANSFORMED
	# stroke — the same transform the device runs — with the raw stroke ghosted under it, so the author sees
	# what it will actually feel like. Reads item state live so tuning/immune changes refresh it.
	var refresh_preview: Callable = func() -> void:
		var immune: bool = bool(item.get("immune_to_effects", true))
		if not immune and _has_stroke_effect(item.get("effects", [])):
			timeline.set_main(
				_apply_stroke_effects_preview(main_raw, item.get("effects", [])),
				"MAIN + EFFECTS",
				main_raw
			)
		else:
			timeline.set_main(main_raw, "MAIN", [])
	timeline.setup(main_raw, _override_lane_data(scripts), full_ms, in_ms0, out_ms0)
	refresh_preview.call()  # apply the effect preview to the main stroke if applicable
	body.add_child(timeline)

	# A pan scrollbar under the timeline, two-way synced with its zoom/pan view. `page` = the visible span,
	# so its thumb shows how much of the clip is on screen; it fills (no scroll) at full zoom.
	var hscroll: HScrollBar = HScrollBar.new()
	hscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hscroll.min_value = 0
	hscroll.max_value = full_ms
	hscroll.page = full_ms
	hscroll.value = 0
	body.add_child(hscroll)
	var view_syncing: Array = [false]
	timeline.view_changed.connect(
		func(start_ms: int, span_ms: int) -> void:
			view_syncing[0] = true
			hscroll.page = span_ms
			hscroll.value = start_ms
			view_syncing[0] = false
	)
	hscroll.value_changed.connect(
		func(v: float) -> void:
			if not view_syncing[0]:
				timeline.set_view_start(int(v))
	)

	var summary: Label = _side_hint(_override_window_summary(scripts, in_ms0, out_ms0))

	body.add_child(_side_field_label("TRIM  (SECONDS — DRAG THE HANDLES OR TYPE)"))
	var full_s: float = full_ms / 1000.0
	var start_spin: SpinBox = _make_trim_spin("Start ", full_s, in_ms0 / 1000.0)
	var end_spin: SpinBox = _make_trim_spin("End ", full_s, out_ms0 / 1000.0)
	# Guards the field↔handle mirror so a programmatic value set doesn't loop back into the timeline.
	var syncing: Array = [false]
	var refresh_summary: Callable = func() -> void:
		summary.text = _override_window_summary(
			scripts, timeline.get_in_ms(), timeline.get_out_ms()
		)

	timeline.trim_changed.connect(
		func(in_ms: int, out_ms: int) -> void:
			_set_override_trim_ms(item, in_ms, out_ms, full_ms)
			syncing[0] = true
			start_spin.value = in_ms / 1000.0
			end_spin.value = out_ms / 1000.0
			syncing[0] = false
			refresh_summary.call()
	)
	var on_field: Callable = func(_v: float) -> void:
		if syncing[0]:
			return
		var typed_in: int = clampi(roundi(start_spin.value * 1000.0), 0, full_ms)
		var typed_out: int = clampi(roundi(end_spin.value * 1000.0), 0, full_ms)
		if typed_out <= typed_in:
			typed_out = full_ms
		timeline.set_window(typed_in, typed_out)
		_set_override_trim_ms(item, timeline.get_in_ms(), timeline.get_out_ms(), full_ms)
		refresh_summary.call()
	start_spin.value_changed.connect(on_field)
	end_spin.value_changed.connect(on_field)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(start_spin)
	row.add_child(end_spin)
	body.add_child(row)
	body.add_child(summary)

	# Test on device: play the current slice on the connected device (serial / Buttplug / Handy) so the
	# author can feel it. The player lives under the timeline, so closing the editor or rebuilding it stops
	# the device automatically. The playhead sweeps the lit window while it plays.
	var test_player: OverrideTestPlayer = OverrideTestPlayer.new()
	timeline.add_child(test_player)
	var test_btn: Button = Button.new()
	test_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(test_btn, UITheme.PURPLE_MID)
	var set_test_label: Callable = func(playing: bool) -> void:
		test_btn.text = "■ STOP TEST" if playing else "▶ TEST ON DEVICE"
	set_test_label.call(false)
	test_player.state_changed.connect(set_test_label)
	test_btn.pressed.connect(
		func() -> void:
			if test_player.is_playing():
				test_player.stop()
			else:
				var test_bundle: OverrideBundle = _build_override_test_bundle(item, scripts)
				var slice_ms: int = _override_slice_ms(item, scripts)
				test_player.start(
					test_bundle.played_for(int(item.get("play_ms", 0))),
					timeline,
					int((item.get("trim", {}) as Dictionary).get("in_ms", 0)),
					slice_ms  # the timeline shows one pass, so the playhead wraps on each repeat
				)
	)
	body.add_child(test_btn)
	return refresh_preview


# How long the override plays: blank (0) plays the slice once, as overrides always have; longer repeats
# it, shorter cuts it off. Under it, what that means for this slice — and a warning when a channel ends far
# from where it starts, since every repeat then jumps across that gap.
func _make_play_length_field(item: Dictionary, scripts: Dictionary) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(
		_side_field_label(
			"PLAYS FOR (SECONDS)",
			"Longer than the slice repeats it, shorter cuts it off. 0 plays the slice once."
		)
	)
	var spin: SpinBox = SpinBox.new()
	spin.min_value = 0
	spin.max_value = MAX_OVERRIDE_PLAY_SECS
	spin.step = 1
	spin.suffix = "s"
	spin.value = roundi(int(item.get("play_ms", 0)) / 1000.0)
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(spin)
	box.add_child(spin)
	var note: Label = _side_hint("")
	box.add_child(note)
	var refresh_note: Callable = func() -> void: note.text = _play_length_note(item, scripts)
	spin.value_changed.connect(
		func(seconds: float) -> void:
			if seconds <= 0.0:
				item.erase("play_ms")
			else:
				item["play_ms"] = int(seconds * 1000.0)
			refresh_note.call()
	)
	refresh_note.call()
	return box


# What the play length does to this slice, in words.
func _play_length_note(item: Dictionary, scripts: Dictionary) -> String:
	var slice_ms: int = _override_slice_ms(item, scripts)
	var play_ms: int = int(item.get("play_ms", 0))
	var slice_text: String = "%.1fs" % (slice_ms / 1000.0)
	if play_ms <= 0 or slice_ms <= 0:
		return "Plays the %s slice once." % slice_text
	if play_ms <= slice_ms:
		return "Plays the first %.1fs of the %s slice." % [play_ms / 1000.0, slice_text]
	var text: String = "Repeats the %s slice %.1f times." % [slice_text, float(play_ms) / slice_ms]
	var seams: PackedStringArray = _jumping_seams(item, scripts)
	if not seams.is_empty():
		text += (
			"\n⚠ %s end far from where they start, so each repeat jumps. End them near their start."
			% ", ".join(seams)
		)
	return text


# The channels whose trimmed slice ends more than OVERRIDE_SEAM_JUMP from where it begins — each loop
# would snap across that gap, which on the stroke is a lurch.
func _jumping_seams(item: Dictionary, scripts: Dictionary) -> PackedStringArray:
	var trim: Dictionary = item.get("trim", {})
	var channels: Dictionary = {"Stroke": str(scripts.get("main", ""))}
	for axis_name: Variant in scripts.get("axes", {}):
		channels[str(JourneyData.AXIS_SUFFIXES.get(str(axis_name), axis_name)).capitalize()] = str(
			scripts["axes"][axis_name]
		)
	var jumping: PackedStringArray = []
	for label: String in channels:
		var points: Array = JourneyData.apply_override_trim(
			JourneyData.read_funscript_actions(str(channels[label])), trim
		)
		if points.size() < 2:
			continue
		var gap: float = absf((points[-1] as Vector2).y - (points[0] as Vector2).y)
		if gap > OVERRIDE_SEAM_JUMP:
			jumping.append(label)
	return jumping


# The length of one pass: the trim window if set, else the whole bundle.
func _override_slice_ms(item: Dictionary, scripts: Dictionary) -> int:
	var full_ms: int = _override_bundle_duration_ms(scripts)
	var trim: Dictionary = item.get("trim", {})
	var in_ms: int = clampi(int(trim.get("in_ms", 0)), 0, full_ms)
	var out_ms: int = int(trim.get("out_ms", 0))
	if out_ms <= 0 or out_ms > full_ms:
		out_ms = full_ms
	return maxi(0, out_ms - in_ms)


# True if the bundle carries an effect that reshapes the stroke (vs. score / sensory / coin, which don't).
func _has_stroke_effect(effects: Array) -> bool:
	for e: Variant in effects:
		if str((e as Dictionary).get("kind", "")) in ["scale", "clamp", "reverse", "block"]:
			return true
	return false


# The main stroke with its stroke effects baked in, for the editor preview. Reuses HandyPoints.apply_effects
# (the exact transform the device runs), so the preview matches playback; non-stroke kinds are ignored there.
func _apply_stroke_effects_preview(actions: Array, effects: Array) -> Array:
	var transformed: Array = HandyPoints.apply_effects(
		HandyPoints.actions_to_points(actions), effects
	)
	var out: Array = []
	for p: Dictionary in transformed:
		out.append(Vector2(int(p["t"]), int(p["x"])))
	return out


# Builds the bundle the device test-play streams: the trimmed slice on every channel, with stroke effects
# baked into the main (when not immune) so the device matches the on-screen preview. Play-time immunity is
# therefore always "raw" — the effects are already in the points.
func _build_override_test_bundle(item: Dictionary, scripts: Dictionary) -> OverrideBundle:
	var trim: Dictionary = item.get("trim", {})
	var main: Array = JourneyData.apply_override_trim(
		JourneyData.read_funscript_actions(str(scripts.get("main", ""))), trim
	)
	if (
		not bool(item.get("immune_to_effects", true))
		and _has_stroke_effect(item.get("effects", []))
	):
		main = _apply_stroke_effects_preview(main, item.get("effects", []))
	var axes: Dictionary = {}
	for axis_name: Variant in scripts.get("axes", {}):
		var a: Array = JourneyData.apply_override_trim(
			JourneyData.read_funscript_actions(str(scripts["axes"][axis_name])), trim
		)
		if not a.is_empty():
			axes[str(axis_name)] = a
	var vibes: Dictionary = {}
	for channel: Variant in scripts.get("vibes", {}):
		var v: Array = JourneyData.apply_override_trim(
			JourneyData.read_funscript_actions(str(scripts["vibes"][channel])), trim
		)
		if not v.is_empty():
			vibes[int(channel)] = v
	return OverrideBundle.from_channels(main, axes, vibes)


# Axis + vib channels as timeline lanes (name + points + colour). Empty channels are skipped.
func _override_lane_data(scripts: Dictionary) -> Array:
	var lanes: Array = []
	for axis_name: Variant in scripts.get("axes", {}):
		var apts: Array = JourneyData.read_funscript_actions(str(scripts["axes"][axis_name]))
		if not apts.is_empty():
			lanes.append({"name": str(axis_name), "points": apts, "color": UITheme.CYAN})
	for channel: Variant in scripts.get("vibes", {}):
		var vpts: Array = JourneyData.read_funscript_actions(str(scripts["vibes"][channel]))
		if not vpts.is_empty():
			lanes.append(
				{"name": "vib%d" % (int(channel) + 1), "points": vpts, "color": UITheme.MAGENTA}
			)
	return lanes


func _make_trim_spin(prefix: String, max_s: float, value_s: float) -> SpinBox:
	var s: SpinBox = SpinBox.new()
	s.min_value = 0.0
	s.max_value = max_s
	s.step = 0.1
	s.prefix = prefix
	s.suffix = "s"
	s.value = clampf(value_s, 0.0, max_s)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(s)
	return s


# Writes the trim window (ms) onto the item. Inverted/empty picks fall back to "to end"; a full-range pick
# clears the trim (an untrimmed override carries no window). duration_ms tracks the section length for shop
# display; the runtime recomputes it exactly from the trimmed bundle.
func _set_override_trim_ms(item: Dictionary, in_ms: int, out_ms: int, full_ms: int) -> void:
	in_ms = clampi(in_ms, 0, full_ms)
	out_ms = clampi(out_ms, 0, full_ms)
	if out_ms <= in_ms:
		out_ms = full_ms
	if in_ms <= 0 and out_ms >= full_ms:
		item.erase("trim")
		item["duration_ms"] = full_ms
		return
	item["trim"] = {"in_ms": in_ms, "out_ms": out_ms}
	item["duration_ms"] = maxi(0, out_ms - in_ms)


# Exact bundle length (ms) across every channel — reuses the runtime OverrideBundle so the editor and
# the device agree. Reads the files fresh and applies the trim window; 0 when the main is missing/empty.
func _override_bundle_duration_ms(scripts: Dictionary, trim: Dictionary = {}) -> int:
	var main: Array = JourneyData.apply_override_trim(
		JourneyData.read_funscript_actions(str(scripts.get("main", ""))), trim
	)
	var axes: Dictionary = {}
	for axis_name: Variant in scripts.get("axes", {}):
		axes[str(axis_name)] = JourneyData.apply_override_trim(
			JourneyData.read_funscript_actions(str(scripts["axes"][axis_name])), trim
		)
	var vibes: Dictionary = {}
	for channel: Variant in scripts.get("vibes", {}):
		vibes[int(channel)] = JourneyData.apply_override_trim(
			JourneyData.read_funscript_actions(str(scripts["vibes"][channel])), trim
		)
	return OverrideBundle.from_channels(main, axes, vibes).duration_ms


# Read-back for the override editor: window duration + which axis/vib channels it carries. Uses the window
# LENGTH rather than re-reading every funscript, so it's cheap to refresh live while a handle is dragged.
func _override_window_summary(scripts: Dictionary, in_ms: int, out_ms: int) -> String:
	var parts: Array = ["Duration ~%.1fs" % ((out_ms - in_ms) / 1000.0)]
	var axes: Dictionary = scripts.get("axes", {})
	if not axes.is_empty():
		parts.append("Axes: " + ", ".join(axes.keys()))
	var vibes: Dictionary = scripts.get("vibes", {})
	if not vibes.is_empty():
		var labels: Array = []
		for channel: Variant in vibes:
			labels.append("vib%d" % (int(channel) + 1))
		parts.append("Vibes: " + ", ".join(labels))
	return "  ·  ".join(parts)


# A small wrapped hint label under a field (dimmer + smaller than a section label).
func _side_hint(text: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	lbl.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lbl


# One effect row in an item's bundle: kind label + magnitude field(s) + remove.
# `rebuild` refills the editor body after a removal; `on_tune` (optional) fires when a STROKE effect's
# magnitude changes, so the override editor can repaint its live stroke preview.
func _make_item_effect_row(
	item: Dictionary, fx_idx: int, rebuild: Callable, on_tune: Callable = Callable()
) -> Control:
	var fx: Dictionary = (item["effects"] as Array)[fx_idx]
	var kind: String = str(fx.get("kind", ""))
	var sensory: Dictionary = JourneyData.sensory_entry_by_kind(kind)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lbl: Label = Label.new()
	# Sensory effects show their catalog display name (Bleary, Muffled, …); gameplay kinds a short label.
	lbl.text = (
		str(sensory.get("name", kind)).to_upper()
		if not sensory.is_empty()
		else JourneyData.effect_kind_label(kind).to_upper()
	)
	lbl.custom_minimum_size = Vector2(64, 0)
	lbl.add_theme_color_override("font_color", UITheme.CYAN)
	lbl.add_theme_font_size_override("font_size", 11)
	row.add_child(lbl)

	match kind:
		"scale":
			row.add_child(_make_factor_spin(fx, "factor", 0.1, 3.0, 0.05, "×", 1.0, on_tune))
		"score_multiplier":
			row.add_child(_make_factor_spin(fx, "factor", 1.0, 10.0, 0.25, "score ×", 2.0))
		"score_add":
			row.add_child(_make_int_spin(fx, "amount", 0, 1000000, "+", 250))
		"coin_jackpot":
			row.add_child(_make_factor_spin(fx, "factor", 1.0, 10.0, 0.25, "coin ×", 2.0))
		"coin_penalty":
			row.add_child(_make_factor_spin(fx, "factor", 0.0, 1.0, 0.05, "keep ", 0.5))
		"clamp":
			var mn: SpinBox = SpinBox.new()
			mn.min_value = 0
			mn.max_value = 100
			mn.prefix = "min "
			mn.value = int(fx.get("min", 0))
			mn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			UITheme.style_spin_box(mn)
			mn.value_changed.connect(
				func(v: float) -> void:
					fx["min"] = int(v)
					if on_tune.is_valid():
						on_tune.call()
			)
			row.add_child(mn)
			var mx: SpinBox = SpinBox.new()
			mx.min_value = 0
			mx.max_value = 100
			mx.prefix = "max "
			mx.value = int(fx.get("max", 100))
			mx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			UITheme.style_spin_box(mx)
			mx.value_changed.connect(
				func(v: float) -> void:
					fx["max"] = int(v)
					if on_tune.is_valid():
						on_tune.call()
			)
			row.add_child(mx)
		"axis_scale", "axis_clamp":
			row.add_child(_axis_fields_on(fx, kind))
		"pose":
			row.add_child(_make_int_spin(fx, "pitch", -50, 50, "pitch tilt ", 25))
			row.add_child(_make_int_spin(fx, "roll", -50, 50, "roll tilt ", 0))
		"vortex":
			row.add_child(_make_factor_spin(fx, "gain", 0.1, 1.0, 0.05, "circle ×", 0.5))
		"toll":
			row.add_child(_make_int_spin(fx, "amount", 0, 9999, "lose ♦", 40))
		"interest":
			row.add_child(_make_factor_spin(fx, "pct", 0.0, 1.0, 0.05, "gain ", 0.25))
		"flag":
			row.add_child(_make_flag_picker(fx, "flag", "(pick a flag)", rebuild))
		"counter":
			row.add_child(_make_counter_picker(fx, "counter", "(pick a counter)", rebuild))
			row.add_child(_make_int_spin(fx, "delta", -999, 999, "Δ ", 1))
		_:
			if not sensory.is_empty() and sensory.has("idef"):
				# Sensory intensity 0.1–1.0 — mapped through the catalog's imin/imax at runtime.
				row.add_child(
					_make_factor_spin(
						fx,
						"intensity",
						0.1,
						1.0,
						0.05,
						"intensity ",
						float(sensory.get("idef", 0.5))
					)
				)
			else:
				var none: Label = Label.new()
				none.text = "(no tuning)"
				none.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				none.add_theme_color_override("font_color", UITheme.TEXT_HINT)
				none.add_theme_font_size_override("font_size", 10)
				row.add_child(none)

	var rm: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	rm.pressed.connect(
		func() -> void:
			(item["effects"] as Array).remove_at(fx_idx)
			rebuild.call()
	)
	row.add_child(rm)
	return row


# Per-axis fields editing an effect dictionary in place — a boss's forced modifier or an item's effect.
func _axis_fields_on(effect: Dictionary, kind: String) -> Control:
	var read: Callable = func(key: String) -> float:
		return JourneyData.effect_param_value(effect, key, 0.0)
	var write: Callable = func(key: String, value: Variant) -> void: effect[key] = value
	return AxisEffectFields.build(kind, read, write)


# Per-axis fields for a catalog effect on an effect round, kept as a diff: a value is read from the
# catalog entry with this round's overrides on top (older group overrides included), and stored only
# while it differs from what the axis would get without it.
func _axis_fields_as_overrides(
	arr: Array, idx: int, effect_name: String, kind: String, entry: Dictionary
) -> Control:
	var tuned: Callable = func() -> Dictionary:
		var merged: Dictionary = entry.duplicate()
		var overrides: Dictionary = arr[idx].get("effect_overrides", {})
		merged.merge(overrides.get(effect_name, {}) as Dictionary, true)
		return merged
	var read: Callable = func(key: String) -> float:
		return JourneyData.effect_param_value(tuned.call(), key, 0.0)
	var write: Callable = func(key: String, value: Variant) -> void:
		_set_effect_override(arr, idx, effect_name, key, null)
		var without: float = JourneyData.effect_param_value(tuned.call(), key, 0.0)
		if not is_equal_approx(float(value), without):
			_set_effect_override(arr, idx, effect_name, key, value)
	return AxisEffectFields.build(kind, read, write)


# Every effect an item can carry, grouped for its add menu. An item may carry the same kind twice, so
# nothing is filtered out.
func _item_effect_groups() -> Array:
	var groups: Array = []
	for group: Array in _ITEM_EFFECT_GROUPS:
		groups.append({"title": group[0], "entries": JourneyData.effect_kind_entries(group[1])})
	groups.append(
		{"title": "Multi-axis", "entries": JourneyData.effect_kind_entries(_ITEM_AXIS_EFFECT_KINDS)}
	)
	groups.append(
		{
			"title": "Visual",
			"entries": JourneyData.effect_kind_entries(JourneyData.sensory_kinds(false))
		}
	)
	groups.append(
		{
			"title": "Audio",
			"entries": JourneyData.effect_kind_entries(JourneyData.sensory_kinds(true))
		}
	)
	return groups


# The note under a multi-axis item effect (_ITEM_AXIS_NOTES).
func _item_axis_note(text: String) -> Label:
	var note: Label = Label.new()
	note.text = "↳ " + text
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 10)
	note.add_theme_color_override("font_color", UITheme.PURPLE_TEXT)
	return note


# Item ids offered in the journey's item dropdowns: BUILT-IN items + this journey's LIVE custom items.
# Uses GetBuiltinItemIds (not GetAllItemIds) so a test-play's leftover journey items in InventoryService
# don't get counted a second time on top of _owner._journey_items (the duplicate-in-dropdowns bug).
func _all_item_ids() -> Array:
	var ids: Array = []
	for k: String in InventoryService.GetBuiltinItemIds():
		ids.append(str(k))
	for it: Dictionary in _owner._journey_items:
		ids.append(str(it.get("id", "")))
	return ids


# Display name for an item id — this journey's LIVE custom items first (authoritative while editing),
# else the built-in registry. Journey items check first so a test-play's stale InventoryService copy
# never shadows the live name / "(custom)" tag.
# The art an item shows: a custom item's own image, else a built-in item's, else "".
func _item_image_path(id: String) -> String:
	for it: Dictionary in _owner._journey_items:
		if str(it.get("id", "")) == id:
			return str(it.get("image", ""))
	return str(InventoryService.GetItemData(id).get("image", ""))


func _item_display_name(id: String) -> String:
	for it: Dictionary in _owner._journey_items:
		if str(it.get("id", "")) == id:
			return "%s  (custom)" % str(it.get("name", id))
	var d: Dictionary = InventoryService.GetItemData(id)
	if not d.is_empty():
		return str(d.get("name", id))
	return id


# One float-parameter SpinBox for an effect (e.g. scale/score/coin factor), writing fx[key] live.
func _make_factor_spin(
	fx: Dictionary,
	key: String,
	lo: float,
	hi: float,
	step: float,
	prefix: String,
	default: float,
	on_change: Callable = Callable()
) -> SpinBox:
	var s: SpinBox = SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.prefix = prefix
	s.value = float(fx.get(key, default))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(s)
	s.value_changed.connect(
		func(v: float) -> void:
			fx[key] = v
			if on_change.is_valid():
				on_change.call()
	)
	return s


# Whole-number SpinBox for an effect param (toll amount, counter delta), writing fx[key] live as int.
func _make_int_spin(
	fx: Dictionary, key: String, lo: int, hi: int, prefix: String, default: int
) -> SpinBox:
	var s: SpinBox = SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.prefix = prefix
	s.value = int(fx.get(key, default))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(s)
	s.value_changed.connect(func(v: float) -> void: fx[key] = int(v))
	return s


# Toggle chip for one journey tag. Filled with the tag's colour when on,
# faintly tinted when off. Mutates _owner._journey_tags directly.
func _make_tag_toggle(tag_def: Dictionary) -> Button:
	var id: String = tag_def["id"]
	var color: Color = tag_def["color"]

	var btn: Button = Button.new()
	btn.text = tag_def["label"]
	btn.toggle_mode = true
	btn.button_pressed = id in _owner._journey_tags
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 11)

	var off_style: StyleBoxFlat = StyleBoxFlat.new()
	off_style.bg_color = Color(color.r, color.g, color.b, 0.06)
	off_style.border_color = Color(color.r, color.g, color.b, 0.45)
	off_style.border_width_left = 1
	off_style.border_width_right = 1
	off_style.border_width_top = 1
	off_style.border_width_bottom = 1
	off_style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	off_style.content_margin_left = 11
	off_style.content_margin_right = 11
	off_style.content_margin_top = 5
	off_style.content_margin_bottom = 5

	var on_style: StyleBoxFlat = off_style.duplicate()
	on_style.bg_color = color
	on_style.border_color = color

	btn.add_theme_stylebox_override("normal", off_style)
	btn.add_theme_stylebox_override("hover", off_style)
	btn.add_theme_stylebox_override("pressed", on_style)
	btn.add_theme_stylebox_override("hover_pressed", on_style)
	btn.add_theme_stylebox_override("focus", UITheme.focus_ring_style())
	btn.add_theme_color_override("font_color", color)
	btn.add_theme_color_override("font_hover_color", color)
	btn.add_theme_color_override("font_pressed_color", UITheme.BG)
	btn.add_theme_color_override("font_hover_pressed_color", UITheme.BG)

	btn.toggled.connect(
		func(on_state: bool) -> void:
			if on_state:
				if id not in _owner._journey_tags:
					_owner._journey_tags.append(id)
			else:
				_owner._journey_tags.erase(id)
	)
	return btn


# Graph-editor: the "ADD NODE" button row (round/shop/storyboard/fork → _create_graph_node). Shown
# in both the journey-info panel and the node editor so creating a node is always reachable.
func _make_graph_add_buttons() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_side_field_label("ADD NODE"))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	for spec: Array in [
		["▶ ROUND", "round"], ["◆ SHOP", "shop"], ["◈ STORY", "storyboard"], ["⑂ FORK", "fork"]
	]:
		var btn: Button = UITheme.make_icon_btn(spec[0], false, UITheme.PURPLE_MID)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var t: String = spec[1]
		btn.pressed.connect(func() -> void: _owner._create_graph_node(t))
		row.add_child(btn)
	box.add_child(row)
	return box


# ── Pinned rows ──────────────────────────────────────────────────────────────
# A node's panel keeps two rows in view while its settings scroll: above, the node's kind and name with TEST and
# a menu for the node itself; below, where the node leads and the button that connects it.
const NODE_KIND_NAMES: Dictionary = {
	"round": "ROUND",
	"shop": "SHOP",
	"storyboard": "STORYBOARD",
	"fork": "FORK",
	"checkpoint": "CHECKPOINT",
	"minigame": "MINI-GAME",
	"loop_start": "LOOP START",
	"loop_end": "LOOP END",
}
const NODE_MENU_DUPLICATE: int = 0
const NODE_MENU_DELETE: int = 1
const PINNED_NAME_FONT_SIZE: int = 15

var _pinned_name: Label = null  # the node's name in the pinned header, kept so typing a name shows there


# The colour a kind of node has on the canvas. In the panel it shows on the kind's chip and nowhere else.
func _node_kind_colour(node_type: String) -> Color:
	match node_type:
		"storyboard":
			return UITheme.STORYBOARD
		"checkpoint":
			return UITheme.AMBER
		"minigame":
			return UITheme.MINIGAME
		"loop_start", "loop_end":
			return UITheme.TOXIC_GREEN
		"fork":
			return UITheme.MAGENTA
	return UITheme.PURPLE_BRIGHT


# Empties both pinned rows and hides them. Every panel starts with this; only a node's fills them again.
func _clear_pinned_rows() -> void:
	_pinned_name = null
	for pinned: VBoxContainer in [_owner._side_header, _owner._side_footer]:
		if not is_instance_valid(pinned):
			continue
		for child in pinned.get_children():
			child.queue_free()
		pinned.visible = false


func _fill_pinned_header(node_id: String, node_type: String) -> void:
	var header: VBoxContainer = _owner._side_header
	if not is_instance_valid(header):
		return
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", ROW_SEP)
	header.add_child(row)

	var kind_name: String = str(NODE_KIND_NAMES.get(node_type, node_type.to_upper()))
	var chip: Control = UITheme.make_tag_chip(kind_name, _node_kind_colour(node_type))
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chip)

	_pinned_name = Label.new()
	_pinned_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pinned_name.clip_text = true
	_pinned_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_pinned_name.add_theme_font_override("font", UITheme.heading_font())
	_pinned_name.add_theme_font_size_override("font_size", PINNED_NAME_FONT_SIZE)
	_pinned_name.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	row.add_child(_pinned_name)
	_show_pinned_name()

	var test: Button = UITheme.make_icon_btn("▶ TEST", false, UITheme.PURPLE_BRIGHT)
	test.tooltip_text = UITheme.wrap_tip(
		"Save the journey and play it from this node, with the seeds set under TEST FROM HERE."
	)
	test.pressed.connect(func() -> void: _owner._save_and_test_from({"node_id": node_id}, []))
	row.add_child(test)

	var more: MenuButton = MenuButton.new()
	more.text = "⋯"
	more.flat = false
	more.tooltip_text = "Duplicate or delete this node"
	UITheme.style_button(more, UITheme.PURPLE_MID, 10, 10, 14)
	var menu: PopupMenu = more.get_popup()
	menu.add_item("⎘ DUPLICATE", NODE_MENU_DUPLICATE)
	menu.set_item_tooltip(menu.get_item_index(NODE_MENU_DUPLICATE), "Ctrl+D")
	menu.add_item("🗑 DELETE NODE", NODE_MENU_DELETE)
	menu.set_item_tooltip(menu.get_item_index(NODE_MENU_DELETE), "Delete")
	menu.id_pressed.connect(_on_node_menu_picked.bind(node_id))
	row.add_child(more)

	header.add_child(_side_divider_line())
	header.visible = true


func _on_node_menu_picked(item_id: int, node_id: String) -> void:
	match item_id:
		NODE_MENU_DUPLICATE:
			_owner._duplicate_selection()
		NODE_MENU_DELETE:
			_owner._delete_graph_node(node_id)


# Shows the shown node's name in the pinned header: its canvas label without the kind that leads it
# ("Round — Shrine" shows as "Shrine"), since the chip beside it already names the kind.
func _show_pinned_name() -> void:
	if not is_instance_valid(_pinned_name):
		return
	var label: String = _graph_node_label(_shown_node_id)
	var dash_at: int = label.find(" — ")
	if dash_at >= 0:
		label = label.substr(dash_at + 3)
	elif NODE_KIND_NAMES.values().has(label.to_upper()):
		label = ""
	_pinned_name.text = label


func _on_node_name_typed(_typed: String) -> void:
	_show_pinned_name()


func _fill_pinned_footer(node_id: String, node: Dictionary) -> void:
	var footer: VBoxContainer = _owner._side_footer
	if not is_instance_valid(footer):
		return
	footer.add_child(_side_divider_line())
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", ROW_SEP)
	footer.add_child(row)
	footer.visible = true

	var leads_to: Label = Label.new()
	leads_to.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leads_to.clip_text = true
	leads_to.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	leads_to.add_theme_font_size_override("font_size", 13)
	row.add_child(leads_to)

	var out: Array = node.get("out", [])
	if str(node.get("type", "")) == "fork":
		# A fork leads somewhere per choice, and each choice has its own CONNECT TO.
		leads_to.text = "→  %d of %d choices connected" % [_connected_count(out), out.size()]
		leads_to.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		return

	var next_id: String = str((out[0] as Dictionary).get("to", "")) if not out.is_empty() else ""
	leads_to.text = "→  %s" % (_graph_node_label(next_id) if next_id != "" else "ends here")
	leads_to.add_theme_color_override(
		"font_color", UITheme.WHITE_SOFT if next_id != "" else UITheme.TEXT_HINT
	)

	# Edge wiring: connect this node's flow to a target, or disconnect (end here).
	var connecting: bool = _owner._connecting_from == node_id and _owner._connecting_edge_idx == -1
	var connect_btn: Button = UITheme.make_icon_btn(
		"✕ CANCEL CONNECT" if connecting else "🔗 CONNECT TO…", false, UITheme.PURPLE_BRIGHT
	)
	connect_btn.pressed.connect(func() -> void: _owner._begin_connect(node_id))
	row.add_child(connect_btn)
	if next_id != "":
		var disconnect_btn: Button = UITheme.make_icon_btn("✂", false, UITheme.PURPLE_MID)
		disconnect_btn.tooltip_text = "DISCONNECT (END HERE)"
		disconnect_btn.pressed.connect(func() -> void: _owner._disconnect_graph_node(node_id))
		row.add_child(disconnect_btn)


# How many of a fork's choices lead somewhere.
static func _connected_count(out: Array) -> int:
	var connected: int = 0
	for edge: Variant in out:
		if str((edge as Dictionary).get("to", "")) != "":
			connected += 1
	return connected


# Graph-editor (L1 slice 2b/3b): the editor for a selected GRAPH node. Reuses the per-type field
# editors by pointing them at node.data (arr = [node.data], idx = 0), so edits mutate the node in
# place. Forks edit their out-edges (slice 3c), so they show a placeholder for now. Topped with the
# add-node row and tailed with a delete button. Field edits reflect on the canvas on the next
# refresh (re-selecting a node, or a structural change).
func show_graph_node_editor(node_id: String) -> void:
	_begin_panel_build("node editor")
	_build_graph_node_editor(node_id)
	_end_panel_build()


func _build_graph_node_editor(node_id: String) -> void:
	# Kept so anything opened FROM this panel can bring it back to the same node afterwards. A node's
	# data does not carry its own id — the graph's dict key is the id, and coerce_node_save_data strips
	# it — so a modal handed only the data has no way to ask.
	_shown_node_id = node_id
	var side_vbox: VBoxContainer = _owner._side_vbox
	# Leaving the journey-info panel to edit a node exits backdrop-reposition mode, so its drag-catcher
	# can never linger and block node editing (the toggles only live in the journey-info panel).
	if _owner._backdrop_reposition_idx >= 0:
		_owner._backdrop_reposition_idx = -1
		if is_instance_valid(_owner._graph):
			_owner._graph.set_backdrop_reposition(-1)
	_pool_drop = {}  # the panel is being rebuilt — drop the stale pool drop-zone registration
	for c in side_vbox.get_children():
		c.queue_free()
	_clear_pinned_rows()
	_perf_mark("clear")
	var node: Dictionary = (_owner._graph_model.get("nodes", {}) as Dictionary).get(node_id, {})
	if node.is_empty():
		_perf_set_panel("node editor → journey info (node missing)")
		show_journey_info_panel()
		return
	var node_type: String = node.get("type", "round")
	_perf_set_panel("node editor (%s)" % node_type)
	_fill_pinned_header(node_id, node_type)
	_fill_pinned_footer(node_id, node)
	_perf_mark("pinned rows")
	# Test From Here at the top — save + play the journey starting at this node (a synthetic
	# {node_id} item is all _save_and_test_from needs; the graph is node-id native).
	side_vbox.add_child(_make_test_controls({"node_id": node_id}, []))
	_perf_mark("test controls")
	# ⚖ ON ARRIVAL — what the audit says the player has when reaching this node.
	side_vbox.add_child(_make_arrival_audit_block(node_id))
	_perf_mark("arrival audit")
	if node_type == "fork":
		# Fork editing = out-edges as choices (3c-ii). reselect rebuilds the side panel after a
		# structural change (resolution toggle, add/remove choice) so per-choice fields match.
		var fork_reselect: Callable = func(_i: int) -> void:
			_owner._refresh_graph()
			show_graph_node_editor(node_id)
		side_vbox.add_child(_make_graph_fork_editor(node_id, node, fork_reselect))
		_perf_mark("type editor")
	else:
		var data: Dictionary = node.get("data", {})
		var display: Dictionary = data.duplicate()  # gives _build_side_panel_editor a "type" to dispatch on
		display["type"] = node_type
		var arr: Array = [data]  # arr[0] IS node.data — editors mutate the node
		var reselect: Callable = func(_new_idx: int) -> void:
			_owner._refresh_graph()  # structural change → re-render the canvas
			show_graph_node_editor(node_id)
		_build_side_panel_editor(side_vbox, display, arr, 0, reselect)
		_perf_mark("type editor")
		# Round and storyboard nodes build their own rewards group inside their editors, where their
		# coins and item sit with it. A shop awards none of those, so its group is added here with the
		# shared three alone. Loop markers are pure control nodes (no rewards) and checkpoints carry
		# theirs in the ON-CONTINUE block instead — for those the fields would be dead or duplicate.
		if node_type == "shop":
			side_vbox.add_child(
				_make_rewards_group(data, func() -> void: show_graph_node_editor(node_id))
			)
			_perf_mark("rewards")

	side_vbox.add_child(_side_divider_line())
	side_vbox.add_child(_make_graph_add_buttons())
	_perf_mark("add buttons")


# Graph editor: the side panel for a selected sticky-note comment — edit its text or delete it.
func show_comment_editor(idx: int) -> void:
	var side_vbox: VBoxContainer = _owner._side_vbox
	for c in side_vbox.get_children():
		c.queue_free()
	_clear_pinned_rows()
	var comments: Array = _owner._graph_model.get("comments", [])
	if idx < 0 or idx >= comments.size():
		show_journey_info_panel()
		return
	var hdr: Label = Label.new()
	hdr.text = "// NOTE //"
	hdr.add_theme_color_override("font_color", UITheme.AMBER)
	hdr.add_theme_font_size_override("font_size", 14)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	side_vbox.add_child(hdr)
	side_vbox.add_child(_side_field_label("TEXT"))
	var edit: TextEdit = TextEdit.new()
	edit.text = str((comments[idx] as Dictionary).get("text", ""))
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size = Vector2(0, 140)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	UITheme.style_text_edit(edit)
	edit.text_changed.connect(
		func() -> void:
			var cs: Array = _owner._graph_model.get("comments", [])
			if idx < cs.size():
				(cs[idx] as Dictionary)["text"] = edit.text
	)
	edit.focus_exited.connect(func() -> void: _owner._refresh_graph())
	side_vbox.add_child(edit)
	side_vbox.add_child(_side_field_label("COLOUR"))
	var swatch_row: HBoxContainer = HBoxContainer.new()
	swatch_row.add_theme_constant_override("separation", 6)
	for col: Color in [
		UITheme.AMBER, UITheme.CYAN, Color(0.45, 0.95, 0.30), UITheme.MAGENTA, UITheme.PURPLE_BRIGHT
	]:
		var sw: Button = Button.new()
		sw.custom_minimum_size = Vector2(30, 26)
		sw.focus_mode = Control.FOCUS_NONE
		sw.tooltip_text = UITheme.wrap_tip("Set note colour")
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = col
		sb.corner_radius_top_left = 4
		sb.corner_radius_top_right = 4
		sb.corner_radius_bottom_left = 4
		sb.corner_radius_bottom_right = 4
		sw.add_theme_stylebox_override("normal", sb)
		sw.add_theme_stylebox_override("hover", sb)
		sw.add_theme_stylebox_override("pressed", sb)
		sw.pressed.connect(
			func() -> void:
				var cs: Array = _owner._graph_model.get("comments", [])
				if idx < cs.size():
					_owner._push_undo()
					(cs[idx] as Dictionary)["color"] = col
					_owner._refresh_graph()
		)
		swatch_row.add_child(sw)
	side_vbox.add_child(swatch_row)
	side_vbox.add_child(_side_section_separator())

	# Pin status. A pinned note follows its node when the node is moved; pin by dragging the note onto a node.
	if str((comments[idx] as Dictionary).get("node_id", "")) != "":
		var unpin_btn: Button = UITheme.make_icon_btn(
			"📌 UNPIN FROM NODE", false, UITheme.PURPLE_MID
		)
		unpin_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		unpin_btn.pressed.connect(func() -> void: _owner._unpin_comment(idx))
		side_vbox.add_child(unpin_btn)
	else:
		var pin_hint: Label = Label.new()
		pin_hint.text = "Drag this note onto a node to pin it — it then moves with that node."
		pin_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pin_hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
		pin_hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		side_vbox.add_child(pin_hint)

	side_vbox.add_child(_side_section_separator())
	var del_btn: Button = UITheme.make_icon_btn("🗑 DELETE NOTE", false, UITheme.ERROR_SOFT)
	del_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	del_btn.pressed.connect(func() -> void: _owner._delete_comment(idx))
	side_vbox.add_child(del_btn)


# Graph editor: the side panel for a selected group frame — rename it, recolour it, or delete it.
func show_frame_editor(idx: int) -> void:
	var side_vbox: VBoxContainer = _owner._side_vbox
	for c in side_vbox.get_children():
		c.queue_free()
	_clear_pinned_rows()
	var groups: Array = _owner._graph_model.get("groups", [])
	if idx < 0 or idx >= groups.size():
		show_journey_info_panel()
		return
	var hdr: Label = Label.new()
	hdr.text = "// GROUP //"
	hdr.add_theme_color_override("font_color", UITheme.PURPLE_BRIGHT)
	hdr.add_theme_font_size_override("font_size", 14)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	side_vbox.add_child(hdr)
	side_vbox.add_child(_side_field_label("LABEL"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.text = str((groups[idx] as Dictionary).get("label", ""))
	name_edit.placeholder_text = "Group label..."
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(
		func(val: String) -> void:
			var gs: Array = _owner._graph_model.get("groups", [])
			if idx < gs.size():
				(gs[idx] as Dictionary)["label"] = val
	)
	name_edit.focus_exited.connect(func() -> void: _owner._refresh_graph())
	side_vbox.add_child(name_edit)
	side_vbox.add_child(_side_field_label("COLOUR"))
	var swatch_row: HBoxContainer = HBoxContainer.new()
	swatch_row.add_theme_constant_override("separation", 6)
	for col: Color in [
		UITheme.PURPLE_BRIGHT, UITheme.AMBER, UITheme.CYAN, Color(0.45, 0.95, 0.30), UITheme.MAGENTA
	]:
		var sw: Button = Button.new()
		sw.custom_minimum_size = Vector2(30, 26)
		sw.focus_mode = Control.FOCUS_NONE
		sw.tooltip_text = UITheme.wrap_tip("Set frame colour")
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = col
		sb.corner_radius_top_left = 4
		sb.corner_radius_top_right = 4
		sb.corner_radius_bottom_left = 4
		sb.corner_radius_bottom_right = 4
		sw.add_theme_stylebox_override("normal", sb)
		sw.add_theme_stylebox_override("hover", sb)
		sw.add_theme_stylebox_override("pressed", sb)
		sw.pressed.connect(
			func() -> void:
				var gs: Array = _owner._graph_model.get("groups", [])
				if idx < gs.size():
					_owner._push_undo()
					(gs[idx] as Dictionary)["color"] = col
					_owner._refresh_graph()
		)
		swatch_row.add_child(sw)
	side_vbox.add_child(swatch_row)
	side_vbox.add_child(_side_section_separator())
	var collapsed: bool = bool((groups[idx] as Dictionary).get("collapsed", false))
	var collapse_btn: Button = UITheme.make_icon_btn(
		"▸ EXPAND" if collapsed else "▾ COLLAPSE", false, UITheme.PURPLE_MID
	)
	collapse_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	collapse_btn.pressed.connect(func() -> void: _owner._on_frame_toggle_collapse(idx))
	side_vbox.add_child(collapse_btn)
	var del_btn: Button = UITheme.make_icon_btn("🗑 DELETE GROUP", false, UITheme.ERROR_SOFT)
	del_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	del_btn.pressed.connect(func() -> void: _owner._delete_frame(idx))
	side_vbox.add_child(del_btn)


# Graph editor: the side panel shown when 2+ nodes are selected. Group actions only (per-node field
# editing needs a single selection); the ADD NODE row stays so creating is always reachable.
func show_graph_multi_select_panel(ids: Array) -> void:
	_begin_panel_build("multi-select (%d)" % ids.size())
	_build_graph_multi_select_panel(ids)
	_end_panel_build()


func _build_graph_multi_select_panel(ids: Array) -> void:
	var side_vbox: VBoxContainer = _owner._side_vbox
	if side_vbox == null:
		return
	for c in side_vbox.get_children():
		c.queue_free()
	_clear_pinned_rows()
	_perf_mark("clear")

	var hdr: Label = Label.new()
	hdr.text = tr("// %d NODES SELECTED //") % ids.size()
	hdr.add_theme_color_override("font_color", UITheme.PURPLE_BRIGHT)
	hdr.add_theme_font_size_override("font_size", 14)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	side_vbox.add_child(hdr)

	var hint: Label = Label.new()
	hint.text = "Drag any selected node to move the group. Ctrl/Shift-click a node to adjust the selection; click empty space to clear."
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side_vbox.add_child(hint)

	side_vbox.add_child(_side_section_separator())
	var copy_btn: Button = UITheme.make_icon_btn(
		"⧉ COPY (%d)" % ids.size(), false, UITheme.PURPLE_BRIGHT
	)
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_btn.pressed.connect(func() -> void: _owner._copy_selection())
	side_vbox.add_child(copy_btn)
	var dup_btn: Button = UITheme.make_icon_btn(
		"⎘ DUPLICATE (%d)" % ids.size(), false, UITheme.PURPLE_MID
	)
	dup_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dup_btn.pressed.connect(func() -> void: _owner._duplicate_selection())
	side_vbox.add_child(dup_btn)
	var del_btn: Button = UITheme.make_icon_btn(
		"🗑 DELETE SELECTED (%d)" % ids.size(), false, UITheme.ERROR_SOFT
	)
	del_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	del_btn.pressed.connect(func() -> void: _owner._delete_selected_nodes())
	side_vbox.add_child(del_btn)

	# The selected nodes, and the notes selected with them, become a new journey that continues this one
	# (also on the node right-click menu, with SELECT EVERYTHING AFTER THIS).
	side_vbox.add_child(_side_section_separator())
	var split_btn: Button = UITheme.make_icon_btn(
		"⏭ SPLIT INTO A SEQUEL (%d)" % ids.size(), false, UITheme.PURPLE_MID
	)
	split_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			"Moves the selected nodes into a new journey that continues this one. Shows what it will do first."
		)
	)
	split_btn.pressed.connect(func() -> void: _owner._split_selection())
	side_vbox.add_child(split_btn)

	side_vbox.add_child(_side_section_separator())
	side_vbox.add_child(_make_graph_add_buttons())
	_perf_mark("buttons")


# Graph-editor fork editor (3c-ii): edits the fork's meta (title/description/resolution + the
# conditional sub-config) and its CHOICES — one per out-edge. Unlike the tree fork editor, a
# choice holds no nested items; it just carries its config and a `to` target wired by connect
# mode. Mutates node.data + node.out in place; structural changes go through `reselect`.
# ── Flag pickers ─────────────────────────────────────────────
# The counter pickers' boolean twin. A flag name used to be typed, and a name that matched nothing
# produced no error: the journey behaved as though the flag were simply never set, which looks exactly
# like a branch the player did not reach.


# Every flag this journey knows: the declared ones in the order the author listed them, then any name
# the graph already uses. A journey that has declared nothing still picks from its own flags.
func _known_flag_names() -> Array:
	var out: Array = []
	for d: Variant in _owner._journey_flags:
		if d is Dictionary and str((d as Dictionary).get("name", "")) != "":
			out.append(str((d as Dictionary)["name"]))
	for name: String in _flag_names_in_use():
		if not (name in out):
			out.append(name)
	return out


# The flags the journey uses, whether on its nodes or on its mini-games' tiers.
#
# Every flag picker asks, and a fork with several choices has several, so one panel build works it out
# once (_build_memo_get) and hands each a copy.
func _flag_names_in_use() -> Array:
	var list_all: Callable = func() -> Array:
		var names: Array = JourneyData.flag_names_in_graph(_owner._graph_model)
		for name: Variant in MiniGameLibrary.flag_names(_owner._journey_minigames):
			if not (str(name) in names):
				names.append(str(name))
		return names
	return (_build_memo_get("flag_names_in_use", list_all) as Array).duplicate()


# 'found_key  "Found the key"' for a declared flag, 'found_key  (undeclared)' for one that exists only
# because something sets it.
func _flag_option_text(name: String) -> String:
	var def: Dictionary = JourneyData.flag_def(_owner._journey_flags, name)
	if def.is_empty():
		return "%s  (undeclared)" % name
	var label: String = str(def.get("label", "")).strip_edges()
	return "%s  “%s”" % [name, label] if label != "" else name


# A dropdown over the journey's flags, writing the chosen name to target[key]. Mirrors
# _make_counter_picker, including the entry that declares a new flag without leaving the node.
func _make_flag_picker(
	target: Dictionary, key: String, blank_label: String, on_change: Callable
) -> OptionButton:
	var dd: OptionButton = OptionButton.new()
	var names: Array = _known_flag_names()
	var current: String = str(target.get(key, ""))
	if current != "" and not (current in names):
		names.append(current)

	dd.add_item(blank_label, 0)
	for i: int in names.size():
		dd.add_item(_flag_option_text(str(names[i])), i + 1)
	dd.add_separator()
	dd.add_item("＋ NEW FLAG…", NEW_ENTRY_ID)
	dd.selected = 0 if current == "" else names.find(current) + 1
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(dd)
	dd.item_selected.connect(
		func(idx: int) -> void:
			var id: int = dd.get_item_id(idx)
			if id == NEW_ENTRY_ID:
				dd.selected = 0 if current == "" else names.find(current) + 1
				_prompt_new_flag(target, key, on_change)
				return
			if id != 0 and (id < 1 or id > names.size()):
				return
			target[key] = "" if id == 0 else str(names[id - 1])
			on_change.call()
	)
	return dd


func _prompt_new_flag(target: Dictionary, key: String, on_change: Callable) -> void:
	_owner._show_builder_prompt(
		"NEW FLAG",
		"Name it as the journey will refer to it. Its label and note live in the journey panel — FLAGS.",
		"e.g. found_key",
		"DECLARE",
		func(name: String) -> void:
			if JourneyData.flag_def(_owner._journey_flags, name).is_empty():
				_owner._journey_flags.append(JourneyData.new_flag_def(name))
			target[key] = name
			on_change.call()
	)


# ── Flag changes (a node's / choice's effects) ───────────────────────
# Flags are set when the node plays or the choice is taken, and read by flag-conditional forks
# downstream. A node stores two lists — set_flags and clear_flags — which the author used to write as
# one line, a leading "-" marking a clear. A row per change says the same thing without the syntax.


# An "image fit" dropdown → target["image_fit"] (fit / crop / stretch) — how a fork-choice or boss image
# fills its frame. `default_fit` is the surface's historical default (fork = stretch, boss = fit), shown when
# the author hasn't set one so existing journeys read unchanged.
func _make_image_fit_field(target: Dictionary, default_fit: String) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label("IMAGE FIT"))
	var values: Array = ["fit", "crop", "stretch"]
	var labels: Array = [
		"Fit — whole image (letterbox)", "Crop — fill & crop", "Stretch — fill (distort)"
	]
	var dd: OptionButton = OptionButton.new()
	for i: int in values.size():
		dd.add_item(str(labels[i]), i)
	var cur: String = str(target.get("image_fit", ""))
	if cur == "":
		cur = default_fit
	dd.selected = maxi(0, values.find(cur))
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(dd)
	dd.item_selected.connect(func(i: int) -> void: target["image_fit"] = str(values[i]))
	col.add_child(dd)
	return col


func _make_set_flags_field(target: Dictionary) -> Control:
	return _make_flag_changes_field(
		target.get("set_flags", []),
		target.get("clear_flags", []),
		"SETS FLAGS",
		"Applied when this plays. A flag stays set for the rest of the run unless something clears it.",
		"＋ ADD FLAG CHANGE",
		true,
		func(lists: Dictionary) -> void:
			target["set_flags"] = lists["set_flags"]
			target["clear_flags"] = lists["clear_flags"]
	)


# The row editor behind every flag-list field. `allow_clear` false drops the SETS/CLEARS column, for a
# field that can only turn flags on (the test-play seed); `write` takes {set_flags, clear_flags}.
func _make_flag_changes_field(
	sets: Array,
	clears: Array,
	label: String,
	tip: String,
	add_text: String,
	allow_clear: bool,
	write: Callable
) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label(label, tip))
	# Rows are the editing model, as they are for counters: two lists cannot hold a row whose flag has
	# not been chosen yet, and cannot keep a row in place while it moves between set and clear.
	var rows: Array = []
	for f: Variant in JourneyData.clean_flag_list(sets):
		rows.append({"name": str(f), "mode": "set"})
	for f: Variant in JourneyData.clean_flag_list(clears):
		rows.append({"name": str(f), "mode": "clear"})
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	col.add_child(box)
	_fill_flag_change_rows(box, rows, add_text, allow_clear, write)
	return col


func _fill_flag_change_rows(
	box: VBoxContainer, rows: Array, add_text: String, allow_clear: bool, write: Callable
) -> void:
	var rebuild: Callable = func() -> void:
		_fill_flag_change_rows(box, rows, add_text, allow_clear, write)
	for c: Node in box.get_children():
		c.queue_free()

	for i: int in rows.size():
		var entry: Dictionary = rows[i]
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		# Hoisted: a multi-statement lambda in the argument list of a NESTED call is a parse error.
		var on_pick: Callable = func() -> void:
			write.call(JourneyData.flag_rows_to_lists(rows))
			rebuild.call()
		row.add_child(_make_flag_picker(entry, "name", "(pick a flag)", on_pick))

		if allow_clear:
			var mode: OptionButton = OptionButton.new()
			mode.add_item("SETS", 0)
			mode.add_item("CLEARS", 1)
			mode.selected = 1 if str(entry.get("mode", "set")) == "clear" else 0
			mode.custom_minimum_size = Vector2(104, 0)
			UITheme.style_option_button(mode)
			mode.item_selected.connect(
				func(idx: int) -> void:
					entry["mode"] = "clear" if idx == 1 else "set"
					write.call(JourneyData.flag_rows_to_lists(rows))
			)
			row.add_child(mode)

		var del: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
		del.pressed.connect(
			func() -> void:
				rows.remove_at(i)
				write.call(JourneyData.flag_rows_to_lists(rows))
				rebuild.call()
		)
		row.add_child(del)
		box.add_child(row)

	var add: Button = Button.new()
	add.text = add_text
	add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add, UITheme.PURPLE_MID)
	add.pressed.connect(
		func() -> void:
			rows.append({"name": "", "mode": "set"})
			rebuild.call()
	)
	box.add_child(add)


# A multi-select dropdown (built-in + journey custom items) → target["remove_items"] (array of ids). Each
# checked item has one held copy consumed when the node completes / the choice is taken. The item set mirrors
# the give-item picker; MultiSelectDropdown keeps the list open for picking several.
func _make_remove_items_field(target: Dictionary) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label("REMOVES ITEMS"))

	# [{id, label}] — built-ins then journey custom items. The same list for every one of these fields,
	# and a fork has one per choice, so a panel build asks the item registry once (MultiSelectDropdown
	# only reads the list it is given).
	var list_items: Callable = func() -> Array:
		var found: Array = []
		for k: String in InventoryService.GetBuiltinItemIds():
			found.append({"id": k, "label": str(InventoryService.GetItemData(k).get("name", k))})
		for it: Dictionary in _owner._journey_items:
			var iid: String = str(it.get("id", ""))
			if iid != "":
				found.append({"id": iid, "label": "%s  (custom)" % str(it.get("name", ""))})
		return found
	var entries: Array = _build_memo_get("remove_item_entries", list_items)

	var dd: MultiSelectDropdown = MultiSelectDropdown.new()
	dd.empty_text = "None"
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(dd)  # add first so _ready wires the popup, then populate
	dd.set_options(entries)
	dd.set_selected(target.get("remove_items", []))
	UITheme.style_menu_button(dd)
	dd.selection_changed.connect(func(ids: Array) -> void: target["remove_items"] = ids)
	return col


# ── Counter pickers ─────────────────────────────────────────
# Every field that names a counter picks one instead of spelling it. A typed name that matched nothing
# produced no error anywhere: a reward went to a counter nobody read, and a gate compared against a
# counter that is always 0 — both of which look right in the panel and do nothing in the run.


# Every counter this journey knows: the declared ones in the order the author listed them, then any
# name a node, gate or loop already uses that no row covers. A journey that has declared nothing still
# picks from its own counters, so the picker is never empty where the old text field would have worked.
func _known_counter_names() -> Array:
	var out: Array = []
	for d: Variant in _owner._journey_counters:
		if d is Dictionary and str((d as Dictionary).get("name", "")) != "":
			out.append(str((d as Dictionary)["name"]))
	for name: String in _counter_names_in_graph():
		if not (name in out):
			out.append(name)
	return out


# "ammo  (0 – 12)" for a declared counter, "stress  (undeclared)" for one that only exists because
# something sets it — so the list says which names carry rules and which are still loose.
func _counter_option_text(name: String) -> String:
	var def: Dictionary = JourneyData.counter_def(_owner._journey_counters, name)
	if def.is_empty():
		return "%s  (undeclared)" % name
	return "%s  (%s)" % [name, JourneyData.counter_range_text(def)]


# A dropdown over the journey's counters, writing the chosen name to target[key]. `blank_label` is what
# an empty value reads as, which differs per field: a choice with no counter falls back to the fork's,
# a loop with none is simply unset. The last entry declares a new counter and selects it, so one can be
# invented without leaving the node being edited.
#
# `on_change` must rebuild the section this lives in: declaring a counter changes what every other
# picker on screen can offer.
func _make_counter_picker(
	target: Dictionary, key: String, blank_label: String, on_change: Callable
) -> OptionButton:
	var dd: OptionButton = OptionButton.new()
	var names: Array = _known_counter_names()
	var current: String = str(target.get(key, ""))
	# A name that outlived whatever used to reference it still belongs in its own list, or selecting
	# this node would silently rewrite the field to blank.
	if current != "" and not (current in names):
		names.append(current)

	dd.add_item(blank_label, 0)
	for i: int in names.size():
		dd.add_item(_counter_option_text(str(names[i])), i + 1)
	dd.add_separator()
	dd.add_item("＋ NEW COUNTER…", NEW_ENTRY_ID)
	dd.selected = 0 if current == "" else names.find(current) + 1
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(dd)
	dd.item_selected.connect(
		func(idx: int) -> void:
			var id: int = dd.get_item_id(idx)
			if id == NEW_ENTRY_ID:
				# Put the menu back where it was first: a cancelled prompt must not leave the field
				# reading "＋ NEW COUNTER…" as though that were the counter.
				dd.selected = 0 if current == "" else names.find(current) + 1
				_prompt_new_counter(target, key, on_change)
				return
			# The separator carries an auto id of its own; nothing outside the name range names a
			# counter, and indexing on one would be a crash rather than a wrong value.
			if id != 0 and (id < 1 or id > names.size()):
				return
			target[key] = "" if id == 0 else str(names[id - 1])
			on_change.call()
	)
	return dd


# Declares a counter from wherever one was needed and points the field at it. A name the journey
# already uses is declared UNBOUNDED — it has been running without limits and a floor this dialog
# invented is a rule the author never wrote. A genuinely new one takes the usual "never below 0".
func _prompt_new_counter(target: Dictionary, key: String, on_change: Callable) -> void:
	var used: Array = JourneyData.counter_names_in_graph(_owner._graph_model)
	_owner._show_builder_prompt(
		"NEW COUNTER",
		"Name it as the journey will refer to it. Its limits, starting value and label live in the journey panel — COUNTERS.",
		"e.g. ammo",
		"DECLARE",
		func(name: String) -> void:
			if JourneyData.counter_def(_owner._journey_counters, name).is_empty():
				var def: Dictionary = JourneyData.new_counter_def(name)
				if name in used:
					def["has_min"] = false
				_owner._journey_counters.append(def)
			target[key] = name
			on_change.call()
	)


# ── Counter changes (a node's / choice's rewards) ─────────────────────
# The numeric sibling of _make_set_flags_field, writing a {name: delta} map to target["set_counters"].
# Applied when the node plays / the choice is taken (GameState.ApplyCounters); read by counter forks.
#
# Was one text field of "belt:1, arousal:2, stress:-1". It is a row per change now that the counters
# are declared: the name is picked rather than spelled, and the amount is a number rather than a
# fragment of syntax to get right.


func _make_set_counters_field(target: Dictionary) -> Control:
	return _make_counter_map_field(
		JourneyData.clean_counter_deltas(target.get("set_counters", {})),
		"SETS COUNTERS",
		"Applied when this plays. Negative spends, positive awards — a counter's own limits decide how far either can go.",
		"＋ ADD COUNTER CHANGE",
		func(map: Dictionary) -> void: target["set_counters"] = map
	)


# The row editor behind every {counter: number} field. `write` takes the finished map, so the field
# does not need to know whether it lives under a key in a node's data or on the builder itself.
func _make_counter_map_field(
	initial: Dictionary, label: String, tip: String, add_text: String, write: Callable
) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label(label, tip))
	# The rows are the editing model; the map is written from them. A map cannot hold a row whose
	# counter has not been chosen yet, and it cannot keep two rows apart while one is being repointed.
	var rows: Array = []
	for name: Variant in initial:
		rows.append({"name": str(name), "delta": int(initial[name])})
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	col.add_child(box)
	_fill_counter_change_rows(box, rows, add_text, write)
	return col


func _fill_counter_change_rows(
	box: VBoxContainer, rows: Array, add_text: String, write: Callable
) -> void:
	var rebuild: Callable = func() -> void: _fill_counter_change_rows(box, rows, add_text, write)
	for c: Node in box.get_children():
		c.queue_free()

	for i: int in rows.size():
		var entry: Dictionary = rows[i]
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		# Hoisted rather than written inline: a multi-statement lambda in the argument list of a
		# NESTED call is a parse error in Godot, which neither gdparse nor gdformat reports.
		var on_pick: Callable = func() -> void:
			write.call(JourneyData.counter_rows_to_map(rows))
			rebuild.call()
		row.add_child(_make_counter_picker(entry, "name", "(pick a counter)", on_pick))

		var spin: SpinBox = SpinBox.new()
		spin.min_value = -999999
		spin.max_value = 999999
		spin.step = 1
		spin.value = int(entry.get("delta", 1))
		spin.custom_minimum_size = Vector2(92, 0)
		UITheme.style_spin_box(spin)
		spin.value_changed.connect(
			func(v: float) -> void:
				entry["delta"] = int(v)
				write.call(JourneyData.counter_rows_to_map(rows))
		)

		row.add_child(spin)

		var del: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
		del.pressed.connect(
			func() -> void:
				rows.remove_at(i)
				write.call(JourneyData.counter_rows_to_map(rows))
				rebuild.call()
		)
		row.add_child(del)
		box.add_child(row)

	var add: Button = Button.new()
	add.text = add_text
	add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add, UITheme.PURPLE_MID)
	add.pressed.connect(
		func() -> void:
			rows.append({"name": "", "delta": 1})
			rebuild.call()
	)
	box.add_child(add)


# Says how the player will see a fork with `choice_count` choices: side-by-side cards up to ForkScreen.CARD_LAYOUT_MOST,
# a list with a large preview past that. Forks arranged on their picture place every choice themselves.
func _fork_layout_note(choice_count: int) -> Label:
	var note: Label = Label.new()
	note.text = (
		"Players see these as cards side by side (up to %d)." % ForkScreen.CARD_LAYOUT_MOST
		if choice_count <= ForkScreen.CARD_LAYOUT_MOST
		else (
			"More than %d choices: players see a list with a large preview."
			% ForkScreen.CARD_LAYOUT_MOST
		)
	)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	note.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	return note


# A Random fork's PLAYER CHOOSES AFTER n VISITS: the fork rolls until the player has reached it in n earlier
# runs, and from then on they pick its path. Under it, while it is on, the switch that shows the fork that way
# in a test play.
func _make_choice_after_visits_section(
	node_id: String, data: Dictionary, reselect: Callable
) -> Control:
	var key: String = ForkResolver.CHOICE_AFTER_VISITS_KEY
	var is_silent: bool = JourneyData.fork_is_silent(data)
	var visits_needed: int = int(data.get(key, 0))
	var is_on: bool = visits_needed > 0 and not is_silent

	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	section.add_child(row)

	var choose_switch: CheckButton = CheckButton.new()
	UITheme.style_check_switch(choose_switch)
	choose_switch.text = "PLAYER CHOOSES AFTER"
	choose_switch.button_pressed = is_on
	choose_switch.disabled = is_silent
	choose_switch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choose_switch.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"A silent fork has no screen to choose on. Turn SILENT off to use this."
				if is_silent
				else "The fork rolls until the player has reached it in this many earlier runs. From then on they pick the path themselves, and ROLL FOR ME stays on offer. Clearing the journey's run history starts the count again."
			)
		)
	)
	row.add_child(choose_switch)

	var visits_spin: SpinBox = SpinBox.new()
	visits_spin.min_value = 1
	visits_spin.max_value = ForkResolver.CHOICE_AFTER_VISITS_MOST
	visits_spin.step = 1
	visits_spin.value = maxi(ForkResolver.CHOICE_AFTER_VISITS_DEFAULT, visits_needed)
	visits_spin.editable = is_on
	UITheme.style_spin_box(visits_spin)
	row.add_child(visits_spin)
	var visits_label: Label = Label.new()
	visits_label.text = "VISITS"
	visits_label.add_theme_font_size_override("font_size", 11)
	visits_label.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	row.add_child(visits_label)

	choose_switch.toggled.connect(
		_on_choice_after_visits_toggled.bind(node_id, data, visits_spin, reselect)
	)
	visits_spin.value_changed.connect(_on_choice_after_visits_changed.bind(data))
	if not is_on:
		return section

	(
		section
		. add_child(
			_side_hint(
				"A visit is a run that reached this fork. Players are not told: say so in the fork's own text if you want them to know."
			)
		)
	)
	var test_switch: CheckButton = CheckButton.new()
	UITheme.style_check_switch(test_switch)
	test_switch.text = "LET ME CHOOSE IN TESTS"
	test_switch.button_pressed = forks_picked_at_in_tests.has(node_id)
	test_switch.tooltip_text = (
		UITheme
		. wrap_tip(
			"A test play counts no visits, so this fork rolls in it. Turn this on to see it as a player who has been here before does. Not saved with the journey."
		)
	)
	test_switch.toggled.connect(_on_pick_in_tests_toggled.bind(node_id))
	section.add_child(test_switch)
	return section


func _on_choice_after_visits_toggled(
	is_on: bool, node_id: String, data: Dictionary, visits_spin: SpinBox, reselect: Callable
) -> void:
	if is_on:
		data[ForkResolver.CHOICE_AFTER_VISITS_KEY] = int(visits_spin.value)
	else:
		data.erase(ForkResolver.CHOICE_AFTER_VISITS_KEY)
		forks_picked_at_in_tests.erase(node_id)  # its test switch goes with the setting
	reselect.call(0)  # the rows under the switch come and go with it


func _on_choice_after_visits_changed(visits: float, data: Dictionary) -> void:
	if data.has(ForkResolver.CHOICE_AFTER_VISITS_KEY):
		data[ForkResolver.CHOICE_AFTER_VISITS_KEY] = int(visits)


func _on_pick_in_tests_toggled(is_on: bool, node_id: String) -> void:
	if is_on:
		forks_picked_at_in_tests[node_id] = true
	else:
		forks_picked_at_in_tests.erase(node_id)


func _make_graph_fork_editor(node_id: String, node: Dictionary, reselect: Callable) -> Control:
	var data: Dictionary = node.get("data", {})
	var out: Array = node.get("out", [])

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.add_child(_make_setting_picker(data))
	# Only a fork the player resolves is worth arranging: a random one, or a conditional the game
	# decides, resolves itself while the player watches, so there is nothing on it to put anywhere. A
	# conditional handed to the PLAYER is a screen of choices like any other and arranges the same way.
	if JourneyData.fork_player_resolves(data):
		col.add_child(
			_make_arrange_button(data, func() -> Array: return _fork_layout_elements(data, out))
		)
	# Outside the branch above: a random fork still has a backdrop and a score, it just has nothing to
	# arrange on them.
	col.add_child(_make_scene_override_section(data))

	col.add_child(_side_field_label("TITLE"))
	var title_edit: LineEdit = LineEdit.new()
	title_edit.placeholder_text = "Fork title (optional)..."
	title_edit.text = data.get("title", "")
	UITheme.style_line_edit(title_edit)
	title_edit.text_changed.connect(func(v: String) -> void: data["title"] = v)
	title_edit.text_changed.connect(_on_node_name_typed)
	col.add_child(title_edit)

	col.add_child(_side_field_label("DESCRIPTION"))
	var desc_edit: LineEdit = LineEdit.new()
	desc_edit.placeholder_text = "Fork description (optional)..."
	desc_edit.text = data.get("description", "")
	UITheme.style_line_edit(desc_edit)
	desc_edit.text_changed.connect(func(v: String) -> void: data["description"] = v)
	col.add_child(desc_edit)

	# Resolution: how the journey picks a choice.
	col.add_child(_side_field_label("RESOLUTION"))
	var res_values: Array = ["choice", "random", "conditional", "sacrifice"]
	var res_dd: OptionButton = OptionButton.new()
	res_dd.add_item("Player Choice")
	res_dd.add_item("Random")
	res_dd.add_item("Conditional")
	res_dd.add_item("Sacrifice")
	res_dd.selected = max(0, res_values.find(data.get("resolution", "choice")))
	res_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(res_dd)
	res_dd.item_selected.connect(
		func(i: int) -> void:
			data["resolution"] = res_values[i]
			reselect.call(0)  # rebuild so per-choice fields match the new type
	)
	col.add_child(res_dd)

	var resolution: String = data.get("resolution", "choice")
	var metric: String = data.get("cond_metric", "score")

	# Conditional sub-config: which metric + the fallback choice.
	if resolution == "conditional":
		col.add_child(_side_field_label("CONDITION"))
		var metric_values: Array = ["score", "coins", "item", "flag", "counter"]
		var metric_dd: OptionButton = OptionButton.new()
		metric_dd.add_item("Last Round Score")
		metric_dd.add_item("Coin Balance")
		metric_dd.add_item("Item Owned")
		metric_dd.add_item("Flag Set")
		metric_dd.add_item("Counter Value")
		metric_dd.selected = max(0, metric_values.find(metric))
		metric_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_option_button(metric_dd)
		metric_dd.item_selected.connect(
			func(i: int) -> void:
				data["cond_metric"] = metric_values[i]
				reselect.call(0)
		)
		col.add_child(metric_dd)

		# A counter fork's DEFAULT counter — each choice's threshold compares against it, exactly like
		# score/coins. A choice can override this with its own counter (see the per-choice COUNTER field),
		# so one fork can gate different choices on different counters (e.g. prod ≥ 2 vs test ≥ 3).
		if metric == "counter":
			col.add_child(_side_field_label("DEFAULT COUNTER  (per-choice can override)"))
			col.add_child(
				_make_counter_picker(
					data,
					"cond_counter",
					"(none — gate can't resolve)",
					func() -> void: reselect.call(0)
				)
			)

		# Who resolves it: the game auto-spins to the best match, or the player picks among the paths
		# they've unlocked (the condition gates which choices are selectable).
		col.add_child(_side_field_label("RESOLVED BY"))
		var decider_values: Array = ["game", "player"]
		var decider_dd: OptionButton = OptionButton.new()
		decider_dd.add_item("Game (auto-spin)")
		decider_dd.add_item("Player (picks unlocked)")
		decider_dd.selected = max(0, decider_values.find(data.get("cond_decider", "game")))
		decider_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_option_button(decider_dd)
		decider_dd.item_selected.connect(
			func(i: int) -> void:
				data["cond_decider"] = decider_values[i]
				reselect.call(0)
		)
		col.add_child(decider_dd)

		# When the game decides and several paths are met: any of them at random, or the highest — the
		# way to build tiers (Pass / Great / Perfect) without making the thresholds stop overlapping.
		if str(data.get("cond_decider", "game")) != "player":
			col.add_child(_side_field_label("WHEN SEVERAL ARE MET"))
			var pick_values: Array = [ForkResolver.PICK_RANDOM, ForkResolver.PICK_HIGHEST]
			var pick_dd: OptionButton = OptionButton.new()
			pick_dd.add_item("One at random")
			pick_dd.add_item(
				(
					"The highest threshold"
					if ForkResolver.THRESHOLD_METRICS.has(metric)
					else "The one highest in the list"
				)
			)
			pick_dd.selected = max(
				0, pick_values.find(str(data.get("cond_pick", ForkResolver.PICK_RANDOM)))
			)
			pick_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			UITheme.style_option_button(pick_dd)
			pick_dd.item_selected.connect(
				func(i: int) -> void:
					data["cond_pick"] = pick_values[i]
					reselect.call(0)
			)
			col.add_child(pick_dd)

		col.add_child(_side_field_label("DEFAULT CHOICE (FALLBACK / ALWAYS AVAILABLE)"))
		var def_dd: OptionButton = OptionButton.new()
		for ej in out.size():
			var en: String = str((out[ej] as Dictionary).get("name", "")).strip_edges()
			def_dd.add_item("Choice %d%s" % [ej + 1, ("  " + en) if en != "" else ""])
		def_dd.selected = clampi(int(data.get("default_path", 0)), 0, max(0, out.size() - 1))
		def_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_option_button(def_dd)
		def_dd.item_selected.connect(
			func(i: int) -> void:
				data["default_path"] = i
				reselect.call(0)
		)
		col.add_child(def_dd)
		# The default is the fallback — always selectable, taken when nothing is met — so a
		# requirement on it never applies, and a "shoot" choice made default can be taken unarmed.
		if JourneyData.fork_default_ignores_requirement(data, out):
			var default_note: Label = Label.new()
			default_note.text = (
				"⚠ This choice has a requirement, but as the default it's always available, so "
				+ "the requirement never applies. Make a choice with no requirement the default."
			)
			default_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			default_note.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
			default_note.add_theme_font_size_override("font_size", 10)
			col.add_child(default_note)

	# Silent: resolve on arrival and show nothing. Offered only where the fork can route without the
	# player — a choice fork has nobody to make it, so the toggle would be a promise it cannot keep.
	if JourneyData.fork_can_be_silent(data):
		var silent_chk: CheckButton = CheckButton.new()
		UITheme.style_check_switch(silent_chk)
		silent_chk.text = "SILENT (NO FORK SCREEN)"
		silent_chk.button_pressed = bool(data.get("silent", false))
		silent_chk.tooltip_text = (
			UITheme
			. wrap_tip(
				"Routes on arrival and walks straight on — no screen, no reveal, and nothing in the end-of-run breakdown. The choice still sets its flags, counters and item removals. This fork's own title, backdrop, music and audio accent are never used."
			)
		)
		silent_chk.toggled.connect(
			func(on: bool) -> void:
				data["silent"] = on
				reselect.call(0)
		)
		col.add_child(silent_chk)

	var res_hint: Label = Label.new()
	res_hint.text = _fork_resolution_hint(
		resolution,
		metric,
		str(data.get("cond_decider", "game")),
		str(data.get("cond_pick", ForkResolver.PICK_RANDOM))
	)
	res_hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	res_hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	res_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(res_hint)

	if resolution == "random":
		col.add_child(_make_choice_after_visits_section(node_id, data, reselect))

	# Auto-advance timeout choice (used only when the journey enables auto-advance). Conditional forks
	# fall back to their DEFAULT CHOICE above, so this is offered only for choice / sacrifice forks.
	if resolution == "choice" or resolution == "sacrifice":
		col.add_child(_side_field_label("ON AUTO-ADVANCE TIMEOUT"))
		var to_dd: OptionButton = OptionButton.new()
		to_dd.add_item("Random affordable path")  # dropdown index 0 → timeout_path -1
		for ei in out.size():
			var en: String = str((out[ei] as Dictionary).get("name", "")).strip_edges()
			to_dd.add_item("Choice %d%s" % [ei + 1, ("  " + en) if en != "" else ""])
		var cur_to: int = int(data.get("timeout_path", -1))
		to_dd.selected = (cur_to + 1) if (cur_to >= 0 and cur_to < out.size()) else 0
		to_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		to_dd.tooltip_text = (
			UITheme
			. wrap_tip(
				"If the journey's auto-advance timer runs out on this fork, take this path. 'Random affordable path' picks one the player could afford."
			)
		)
		UITheme.style_option_button(to_dd)
		to_dd.item_selected.connect(func(i: int) -> void: data["timeout_path"] = i - 1)
		col.add_child(to_dd)

	(
		col
		. add_child(
			_side_field_label(
				"AUDIO ACCENT  (PLAYS ONCE, OVER THE MUSIC)",
				(
					"A one-off sound the moment this fork opens — a sting, a voice line, a heartbeat. It plays "
					+ "OVER whatever music is running and stops when the fork closes; it never becomes the "
					+ "scene's music. For a track that carries on into the next node, use SCENE MUSIC above."
				)
			)
		)
	)
	var fork_audio_zone: PanelContainer = DropZoneScript.new()
	fork_audio_zone.accepted_extensions = JourneyAudio.AUDIO_EXTENSIONS.duplicate()
	fork_audio_zone.picker_title = "Select Audio Accent"
	fork_audio_zone.picker_filters = ["*.ogg,*.mp3,*.wav ; Audio Files"]
	fork_audio_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fork_audio_zone_row: HBoxContainer = _make_zone_row(fork_audio_zone)
	col.add_child(fork_audio_zone_row)
	if str(data.get("audio", "")) != "":
		fork_audio_zone.call_deferred("set_file", data["audio"])
	var fork_loop_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(fork_loop_toggle)
	fork_loop_toggle.text = "LOOP WHILE THE FORK IS OPEN"
	fork_loop_toggle.add_theme_font_size_override("font_size", 11)
	fork_loop_toggle.button_pressed = bool(data.get("audio_loop", false))
	fork_loop_toggle.visible = str(data.get("audio", "")) != ""
	fork_loop_toggle.toggled.connect(func(on: bool) -> void: data["audio_loop"] = on)
	col.add_child(fork_loop_toggle)
	var fork_audio_vol: Control = _make_volume_row(
		col, data, "audio_volume", 1.0, func() -> String: return str(data.get("audio", ""))
	)
	fork_audio_vol.visible = str(data.get("audio", "")) != ""
	col.add_child(fork_audio_vol)
	var fork_audio_rm: Button = _make_row_btn("✕", "REMOVE ACCENT")
	fork_audio_rm.visible = str(data.get("audio", "")) != ""
	fork_audio_rm.pressed.connect(
		func() -> void:
			data["audio"] = ""
			fork_audio_zone.call_deferred("set_file", "")
			fork_audio_rm.visible = false
			fork_loop_toggle.visible = false
			fork_audio_vol.visible = false
	)
	fork_audio_zone.file_dropped.connect(
		func(p: String) -> void:
			data["audio"] = p
			fork_audio_rm.visible = p != ""
			fork_loop_toggle.visible = p != ""
			fork_audio_vol.visible = p != ""
	)
	fork_audio_zone_row.add_child(fork_audio_rm)
	_perf_mark("fork settings")

	col.add_child(_side_section_separator())
	col.add_child(_side_field_label("CHOICES"))

	_fork_choice_blocks.clear()
	# -1 is every choice folded; an index past the end (a choice was deleted) opens the last.
	var open_choice: int = mini(int(_open_fork_choice.get(node_id, 0)), out.size() - 1)
	for ei in out.size():
		var block: Control = _make_graph_choice_block(
			node_id, out, ei, resolution, metric, reselect, ei == open_choice
		)
		col.add_child(block)
		if ei == open_choice and _scroll_to_open_choice:
			_scroll_to_open_choice = false
			_scroll_side_panel_to.call_deferred(block)
	_perf_mark("%d choices" % out.size())

	var add_btn: Button = Button.new()
	add_btn.text = "+ ADD CHOICE"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(func() -> void: _owner._add_fork_edge(node_id))
	col.add_child(add_btn)
	col.add_child(_fork_layout_note(out.size()))

	return col


# The per-resolution gate field(s) + on-take effects (set flags / bump counters) for one fork choice.
# `resolution`/`metric` come from the fork; edits write into
# out[ei]. The gate fields reuse the tree path helpers, which index out[ei] just like a tree path.
# `rebuild` re-renders the choice — a counter picker that declares a new counter changes what every
# other picker on screen can offer.
func _add_choice_resolution_and_effects(
	sub: VBoxContainer, out: Array, ei: int, resolution: String, metric: String, rebuild: Callable
) -> void:
	var edge: Dictionary = out[ei]
	if resolution == "random":
		_add_path_int_field(sub, out, ei, "weight", "WEIGHT (RELATIVE ODDS)", 1000)
	elif resolution == "sacrifice":
		_add_path_int_field(sub, out, ei, "cost", "COIN COST", 999999)
		_add_required_item_field(sub, out, ei, edge, "REQUIRED ITEM (CONSUMED)")
	elif resolution == "conditional" and metric == "item":
		_add_required_item_field(sub, out, ei, edge, "REQUIRED ITEM")
	elif resolution == "conditional" and metric == "flag":
		sub.add_child(_side_field_label("REQUIRED FLAG"))
		sub.add_child(
			_make_flag_picker(out[ei], "required_flag", "(none — always available)", rebuild)
		)
	elif resolution == "conditional":
		var metric_word: String = "SCORE"
		if metric == "coins":
			metric_word = "COINS"
		elif metric == "counter":
			metric_word = "COUNTER"
			# Each choice can gate on its own counter (e.g. one on "prod", another on "test"); blank
			# falls back to the fork's default counter. This is the per-choice sibling of the threshold.
			sub.add_child(_side_field_label("COUNTER  (blank = fork default)"))
			sub.add_child(
				_make_counter_picker(out[ei], "cond_counter", "(the fork's counter)", rebuild)
			)
		var thr_label: String = "ACTIVATES AT ≥  (%s)" % metric_word
		_add_path_int_field(sub, out, ei, "threshold", thr_label, 999999)

	# A choice can set/clear flags, bump counters, and remove items when it's taken ("you chose mercy" /
	# "+1 resolve" / "hands over the key").
	sub.add_child(_make_set_flags_field(edge))
	sub.add_child(_make_set_counters_field(edge))
	sub.add_child(_make_remove_items_field(edge))


# One choice card inside the graph fork editor: name / description / card image, the per-
# resolution field (weight / threshold / cost / required item — reusing the tree helpers, which
# write to out[ei] just as they do for a tree path), and the "LEADS TO" wiring (connect / clear).
func _make_graph_choice_block(
	node_id: String,
	out: Array,
	ei: int,
	resolution: String,
	metric: String,
	reselect: Callable,
	is_open: bool
) -> Control:
	var edge: Dictionary = out[ei]

	var panel: PanelContainer = _make_list_item_panel()

	var sub: VBoxContainer = VBoxContainer.new()
	sub.add_theme_constant_override("separation", 4)
	panel.add_child(sub)

	var hdr: HBoxContainer = HBoxContainer.new()
	hdr.add_theme_constant_override("separation", ROW_SEP)
	sub.add_child(hdr)
	# The header is the choice's summary line, and clicking it opens this choice and folds the rest.
	var header: Button = _make_item_header(is_open)
	header.pressed.connect(func() -> void: _open_choice_block(node_id, ei))
	hdr.add_child(header)
	# A fork needs ≥2 choices (matches the tree's path minimum + ForkScreen).
	if out.size() > 2:
		var rm_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
		rm_btn.tooltip_text = UITheme.wrap_tip("Delete this choice")
		rm_btn.pressed.connect(func() -> void: _owner._remove_fork_edge(node_id, ei))
		hdr.add_child(rm_btn)

	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	body.visible = is_open
	sub.add_child(body)
	var refresh_header: Callable = func() -> void:
		_set_fold_open(body.visible, header)
		header.text = _choice_header_text(out[ei], ei, resolution, metric)
	refresh_header.call()
	_fork_choice_blocks.append({"body": body, "refresh_header": refresh_header})

	body.add_child(_side_field_label("NAME"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "Choice name..."
	name_edit.text = edge.get("name", "")
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(
		func(v: String) -> void:
			out[ei]["name"] = v
			refresh_header.call()
	)
	body.add_child(name_edit)

	body.add_child(_side_field_label("DESCRIPTION"))
	var cdesc_edit: LineEdit = LineEdit.new()
	cdesc_edit.placeholder_text = "Description (optional)..."
	cdesc_edit.text = edge.get("description", "")
	UITheme.style_line_edit(cdesc_edit)
	cdesc_edit.text_changed.connect(func(v: String) -> void: out[ei]["description"] = v)
	body.add_child(cdesc_edit)

	body.add_child(_side_field_label("CARD IMAGE"))
	var img_zone: PanelContainer = DropZoneScript.new()
	img_zone.accepted_extensions = JourneyData.ANIMATED_IMAGE_EXTENSIONS.duplicate()
	img_zone.picker_title = "Select Card Image for Choice %d" % (ei + 1)
	img_zone.picker_filters = ["*.png,*.jpg,*.jpeg,*.webp ; Image Files"]
	img_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var img_zone_row: HBoxContainer = _make_zone_row(img_zone)
	body.add_child(img_zone_row)
	if edge.get("image_path", "") != "":
		img_zone.call_deferred("set_file", edge["image_path"])
	var img_rm_btn: Button = _make_row_btn("✕", "REMOVE IMAGE")
	img_rm_btn.visible = edge.get("image_path", "") != ""
	img_rm_btn.pressed.connect(
		func() -> void:
			_owner._push_undo()
			out[ei]["image_path"] = ""
			img_zone.call_deferred("set_file", "")
			img_rm_btn.visible = false
	)
	img_zone.file_dropped.connect(
		func(p: String) -> void:
			out[ei]["image_path"] = p
			img_rm_btn.visible = true
	)
	img_zone_row.add_child(img_rm_btn)
	body.add_child(_make_image_fit_field(out[ei], "stretch"))

	# Per-resolution gate field(s) + on-take effects (flags/counters).
	_add_choice_resolution_and_effects(
		body, out, ei, resolution, metric, func() -> void: reselect.call(ei)
	)
	# LEADS TO — the choice's target node, wired via connect mode.
	body.add_child(_side_section_separator())
	body.add_child(_side_field_label("LEADS TO"))
	var to_id: String = str(edge.get("to", ""))
	var target_lbl: Label = Label.new()
	target_lbl.text = (
		_graph_node_label(to_id) if to_id != "" else "(not set — ends the run on this choice)"
	)
	target_lbl.add_theme_color_override(
		"font_color", UITheme.WHITE_SOFT if to_id != "" else UITheme.DARK_TEXT
	)
	target_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(target_lbl)

	var connecting: bool = _owner._connecting_from == node_id and _owner._connecting_edge_idx == ei
	var conn_btn: Button = UITheme.make_icon_btn(
		"✕ CANCEL CONNECT" if connecting else "🔗 CONNECT TO…", false, UITheme.PURPLE_BRIGHT
	)
	conn_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	conn_btn.pressed.connect(func() -> void: _owner._begin_connect_fork_edge(node_id, ei))
	body.add_child(conn_btn)
	if to_id != "":
		var clear_btn: Button = UITheme.make_icon_btn(
			"✂ CLEAR (END ON THIS CHOICE)", false, UITheme.PURPLE_MID
		)
		clear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		clear_btn.pressed.connect(func() -> void: _owner._clear_fork_edge(node_id, ei))
		body.add_child(clear_btn)
	_add_choice_sequel_tick(body, node_id, out, ei, func() -> void: reselect.call(ei))

	return panel


# ONLY WITH A SEQUEL THAT CONTINUES FROM HERE (SERIES_DESIGN.md section 3.9): the choice is offered only to
# a player with an installed sequel that continues from the ending it leads to; to anyone else it is hidden,
# or shown locked with a line. Offered only on a player-choice fork, on a choice that ends the run (connected
# to nothing, or leading straight to a node with no way on, such as a hand-off card), so the ending it stands
# for is never a guess. A fork keeps one choice without it: the last unticked choice can't be ticked.
func _add_choice_sequel_tick(
	body: VBoxContainer, node_id: String, out: Array, ei: int, rebuild: Callable
) -> void:
	var nodes: Dictionary = _owner._graph_model.get("nodes", {})
	var fork_data: Dictionary = (nodes.get(node_id, {}) as Dictionary).get("data", {})
	var edge: Dictionary = out[ei]
	if not JourneySequel.choice_can_need_sequel(fork_data, edge, nodes):
		return
	var ticked: bool = JourneySequel.choice_needs_sequel(fork_data, edge, nodes)
	var others_ticked: int = JourneySequel.choices_needing_sequel(fork_data, out, nodes).size()
	if ticked:
		others_ticked -= 1
	var last_unticked: bool = not ticked and others_ticked >= out.size() - 1

	body.add_child(_side_section_separator())
	var tick: CheckBox = CheckBox.new()
	tick.text = "ONLY WITH A SEQUEL THAT CONTINUES FROM HERE"
	tick.add_theme_font_size_override("font_size", 11)
	tick.button_pressed = ticked
	tick.disabled = last_unticked
	tick.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"Every other choice is ticked. A fork keeps one choice for players without the sequel."
				if last_unticked
				else "Offered only to players who have a sequel installed that continues from where this choice ends the run. Checked once when a run starts. Nothing names the sequel: its own STARTS FROM rows decide whether it continues from here."
			)
		)
	)
	tick.toggled.connect(
		func(on: bool) -> void:
			_owner._push_undo()
			if on:
				edge[JourneySequel.NEEDS_SEQUEL_KEY] = true
			else:
				edge.erase(JourneySequel.NEEDS_SEQUEL_KEY)
			rebuild.call()
	)
	body.add_child(tick)
	if not ticked:
		return

	body.add_child(_side_field_label("WITHOUT THE SEQUEL"))
	var shown_as: OptionButton = OptionButton.new()
	shown_as.add_item("Hidden")
	shown_as.add_item("Locked, with a line")
	shown_as.selected = 1 if JourneySequel.locked_without_sequel(edge) else 0
	shown_as.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shown_as.tooltip_text = (
		UITheme
		. wrap_tip(
			"Hidden: players without the sequel never see this choice, on the fork or the map. Locked: they see it dimmed with a padlock and your line, which tells them there is more."
		)
	)
	UITheme.style_option_button(shown_as)
	shown_as.item_selected.connect(
		func(i: int) -> void:
			if i == 1:
				edge[JourneySequel.LOCKED_WITHOUT_SEQUEL_KEY] = true
			else:
				edge.erase(JourneySequel.LOCKED_WITHOUT_SEQUEL_KEY)
			rebuild.call()
	)
	body.add_child(shown_as)
	if JourneySequel.locked_without_sequel(edge):
		var line_edit: LineEdit = LineEdit.new()
		line_edit.placeholder_text = JourneySequel.LOCKED_LINE_DEFAULT
		line_edit.text = JourneySequel.locked_line(edge)
		UITheme.style_line_edit(line_edit)
		line_edit.text_changed.connect(
			func(v: String) -> void: edge[JourneySequel.LOCKED_LINE_KEY] = v
		)
		body.add_child(line_edit)
	# The timer never takes a choice the player can't be given: it takes another one at random instead.
	if int(fork_data.get("timeout_path", -1)) == ei:
		var timeout_note: Label = Label.new()
		timeout_note.text = (
			"⚠ This is the fork's ON AUTO-ADVANCE TIMEOUT choice. A player without the sequel gets a "
			+ "random choice when the timer runs out. Pick another timeout choice."
		)
		timeout_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		timeout_note.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
		timeout_note.add_theme_font_size_override("font_size", 10)
		body.add_child(timeout_note)


# Opens choice `index` of the fork being shown and folds the others, in place. Clicking the open one folds it too.
func _open_choice_block(node_id: String, index: int) -> void:
	var opening: bool = not (_fork_choice_blocks[index]["body"] as Control).visible
	_open_fork_choice[node_id] = index if opening else -1
	for i: int in _fork_choice_blocks.size():
		var block: Dictionary = _fork_choice_blocks[i]
		(block["body"] as Control).visible = opening and i == index
		(block["refresh_header"] as Callable).call()


# Brings `control` into view in the side panel, once the rebuilt panel has been laid out.
func _scroll_side_panel_to(control: Control) -> void:
	if is_instance_valid(control) and is_instance_valid(_owner._side_scroll):
		_owner._side_scroll.ensure_control_visible(control)


# Shows choice `index` open the next time this fork's panel is built: for the canvas, when a choice's handle is
# clicked, and for a choice just added.
func open_fork_choice(node_id: String, index: int) -> void:
	_open_fork_choice[node_id] = index
	_scroll_to_open_choice = true


# A choice's one-line summary: open or folded, its number and name, what its fork weighs it by, and where it leads.
func _choice_header_text(
	edge: Dictionary, index: int, resolution: String, metric: String
) -> String:
	var parts: PackedStringArray = []
	var name: String = str(edge.get("name", "")).strip_edges()
	parts.append(name if name != "" else "(no name)")
	var gate: String = _choice_gate_summary(edge, resolution, metric)
	if gate != "":
		parts.append(gate)
	var to_id: String = str(edge.get("to", ""))
	parts.append("→ " + (_graph_node_label(to_id) if to_id != "" else "ends the run"))
	return "%d  ·  %s" % [index + 1, "  ·  ".join(parts)]


# What a folded choice shows of its gate: its weight, cost or requirement, as the fork resolves.
func _choice_gate_summary(edge: Dictionary, resolution: String, metric: String) -> String:
	match resolution:
		"random":
			return "weight %d" % int(edge.get("weight", 1))
		"sacrifice":
			var cost: int = int(edge.get("cost", 0))
			var item: String = str(edge.get("required_item", "")).strip_edges()
			if cost <= 0 and item == "":
				return "free"
			return " + ".join(
				PackedStringArray(
					(["♦%d" % cost] if cost > 0 else []) + (["needs an item"] if item != "" else [])
				)
			)
		"conditional":
			match metric:
				"item":
					return "needs an item" if str(edge.get("required_item", "")) != "" else ""
				"flag":
					var flag: String = str(edge.get("required_flag", ""))
					return "needs flag %s" % flag if flag != "" else ""
				_:
					var threshold: int = int(edge.get("threshold", 0))
					return "%s ≥ %d" % [metric, threshold] if threshold > 0 else ""
	return ""


# Whether `node_id` can carry an aftercare link: a journey round — not one inside an aftercare sequence,
# which never shows the "I came" button.
func _round_takes_aftercare(node_id: String) -> bool:
	var graph: Dictionary = _owner._graph_model
	var node: Dictionary = (graph.get("nodes", {}) as Dictionary).get(node_id, {})
	if str(node.get("type", "")) != "round":
		return false
	# A walk of every aftercare sequence, asked twice by an open AFTERCARE group — once per build is enough.
	var find_all: Callable = func() -> Dictionary:
		return JourneyGraph.aftercare_ids(graph, _owner._journey_finish_node)
	var aftercare: Dictionary = _build_memo_get("aftercare_ids", find_all)
	return not aftercare.has(node_id)


# The round editor's own collapsible AFTERCARE group (between POOL and TEMPLATES); its row says whose aftercare
# "I came" plays from this round. null where the round can't take one (see _round_takes_aftercare).
func _make_aftercare_group(node_id: String, rebuild: Callable) -> Control:
	if not _round_takes_aftercare(node_id):
		return null
	var linked: bool = JourneyGraph.aftercare_of(_owner._graph_model, node_id) != ""
	return _make_collapsible_group(
		"round_aftercare",
		'AFTERCARE ("I CAME")',
		"💧",
		rebuild,
		func(body: VBoxContainer) -> void:
			body.add_child(_make_aftercare_link_block(node_id, false)),
		_aftercare_summary(linked)
	)


# What the AFTERCARE row says: whether "I came" plays this round's own aftercare, the journey's, or is not offered.
func _aftercare_summary(has_its_own: bool) -> String:
	if has_its_own:
		return "its own"
	return "the journey's" if str(_owner._journey_finish_node) != "" else "none"


# A round's AFTERCARE link — what "I came" plays from it — with the click-to-connect twin of its rose
# canvas handle and a remove button. null for anything but a journey round: a round inside an aftercare
# sequence never shows the button.
func _make_aftercare_link_block(node_id: String, with_title: bool = true) -> Control:
	if not _round_takes_aftercare(node_id):
		return null
	var graph: Dictionary = _owner._graph_model
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	if with_title:  # inside the round editor's AFTERCARE group, the group header is the title
		var tip: String = (
			'What plays if the player presses "I came" during this round. Without a link of its own '
			+ "the round uses the journey's default aftercare (Journey settings → AFTERCARE)."
		)
		box.add_child(_side_field_label('AFTERCARE  ("I CAME" HERE)', tip))
	var own: String = JourneyGraph.aftercare_of(graph, node_id)
	var target_lbl: Label = Label.new()
	if own != "":
		target_lbl.text = _graph_node_label(own)
	elif _owner._journey_finish_node != "":
		target_lbl.text = tr("(default — %s)") % _graph_node_label(_owner._journey_finish_node)
	else:
		# No link and no journey default: there's no aftercare to play, so no button in this round.
		target_lbl.text = '(none — "I came" is not offered in this round)'
	target_lbl.add_theme_color_override(
		"font_color", UITheme.WHITE_SOFT if own != "" else UITheme.DARK_TEXT
	)
	target_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(target_lbl)

	var connecting: bool = (
		_owner._connecting_from == node_id
		and _owner._connecting_edge_idx == GraphView.AFTERCARE_EDGE_IDX
	)
	var link_btn: Button = UITheme.make_icon_btn(
		"✕ CANCEL CONNECT" if connecting else "💧 LINK AFTERCARE…", false, UITheme.PURPLE_BRIGHT
	)
	link_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	link_btn.pressed.connect(func() -> void: _owner._begin_connect_aftercare(node_id))
	box.add_child(link_btn)
	if own != "":
		# The link's own hold text.
		var journey_text: String = _owner._journey_finish_hold_text.strip_edges()
		box.add_child(
			_side_field_label(
				"HOLD TEXT  (OPTIONAL)",
				"What the hold overlay says in this round. Blank uses the journey's hold text."
			)
		)
		var hold_edit: LineEdit = LineEdit.new()
		hold_edit.placeholder_text = (
			journey_text if journey_text != "" else JourneyData.DEFAULT_FINISH_HOLD_TEXT
		)
		hold_edit.text = JourneyGraph.aftercare_text_of(_owner._graph_model, node_id)
		hold_edit.max_length = 40
		UITheme.style_line_edit(hold_edit)
		hold_edit.text_changed.connect(
			func(v: String) -> void: _owner._set_aftercare_text(node_id, v)
		)
		box.add_child(hold_edit)

		var remove_btn: Button = UITheme.make_icon_btn(
			"✂ REMOVE AFTERCARE LINK", false, UITheme.PURPLE_MID
		)
		remove_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		remove_btn.pressed.connect(func() -> void: _owner._remove_aftercare_link(node_id))
		box.add_child(remove_btn)
	return box


# Short readable label for a graph node (used by the fork choice "LEADS TO" line).
func _graph_node_label(node_id: String) -> String:
	return JourneyData.graph_node_label(
		_owner._graph_model.get("nodes", {}), node_id, _owner._journey_minigames
	)


# Test-play controls block: the "Test From Here" button plus the seed inputs.
# `item` carries the node_id to launch from; `arr` is vestigial (graph mode passes []),
# kept only for the shared _save_and_test_from signature.
func _make_test_controls(item: Dictionary, arr: Array) -> Control:
	# Collapsible "Test From Here" group: the play action plus its score / coin / flag seeds. Collapsed
	# by default to cut side-panel clutter; the open/closed state is persisted on the owner so it
	# survives the panel rebuild that fires on every node selection.
	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	var expanded: bool = bool(_owner._test_panel_expanded)
	var header: Button = _make_fold_header("TEST FROM HERE", expanded)
	header.tooltip_text = UITheme.wrap_tip(
		"Save the journey and play it from this node, with optional starting score / coins / flags."
	)
	wrapper.add_child(_make_fold_row(header, _test_seeds_summary()))

	var panel: VBoxContainer = VBoxContainer.new()
	panel.add_theme_constant_override("separation", 4)
	var body: PanelContainer = _wrap_group_body(panel)
	body.visible = expanded
	wrapper.add_child(body)
	# Filled when first opened, not on every selection: collapsed is the usual state, and its contents
	# (the item list, flag and counter pickers) were being built behind a closed header on each click.
	if expanded:
		_fill_test_controls(panel, item, arr)

	header.toggled.connect(
		func(pressed: bool) -> void:
			if pressed and panel.get_child_count() == 0:
				_fill_test_controls(panel, item, arr)
			body.visible = pressed
			_owner._test_panel_expanded = pressed
			_set_fold_summary(header, _test_seeds_summary())
	)
	return wrapper


# What the TEST FROM HERE row says about the seeds a test run would start with.
func _test_seeds_summary() -> String:
	var seeds: int = (
		(1 if int(_owner._test_seed_score) > 0 else 0)
		+ (1 if int(_owner._test_seed_coins) > 0 else 0)
		+ (_owner._test_seed_flags as Array).size()
		+ (_owner._test_seed_items as Array).size()
		+ (_owner._test_seed_counters as Dictionary).size()
	)
	if seeds == 0:
		return "no seeds"
	return "1 seed" if seeds == 1 else "%d seeds" % seeds


# The open TEST FROM HERE group's contents: the play button and the score / coin / flag / item /
# counter seeds, every one read from and written to the builder so it survives selection changes.
func _fill_test_controls(panel: VBoxContainer, item: Dictionary, arr: Array) -> void:
	# Primary action: save the journey and play the real runtime starting at this node.
	var btn: Button = UITheme.make_icon_btn("▶  PLAY FROM HERE", false, UITheme.PURPLE_BRIGHT)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.tooltip_text = UITheme.wrap_tip(
		"Save the journey and play it in the real runtime starting at this node."
	)
	btn.pressed.connect(func() -> void: _owner._save_and_test_from(item, arr))
	panel.add_child(btn)

	# Starting score / coins for the preview. Mainly for Conditional / Sacrifice
	# forks, which read last-round score and coin balance to resolve. Persist on
	# the owner so they survive selection changes.
	panel.add_child(_side_field_label("TEST SEEDS  (SCORE / COINS)"))
	var seed_row: HBoxContainer = HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 6)
	seed_row.add_child(
		_make_seed_spin(_owner._test_seed_score, func(v: int) -> void: _owner._test_seed_score = v)
	)
	seed_row.add_child(
		_make_seed_spin(_owner._test_seed_coins, func(v: int) -> void: _owner._test_seed_coins = v)
	)
	panel.add_child(seed_row)

	# Pre-set flags for the test run, so flag-gated forks can be exercised from a mid-journey node.
	# Flags the test run begins with already set. Only setting — a run starts with none, so there is
	# nothing for a clear to do.
	panel.add_child(
		_make_flag_changes_field(
			_owner._test_seed_flags,
			[],
			"SEED FLAGS",
			"Set before the test run reaches the node, so flag-gated choices downstream can be taken.",
			"＋ SEED A FLAG",
			false,
			func(lists: Dictionary) -> void: _owner._test_seed_flags = lists["set_flags"]
		)
	)

	# Pre-grant items for the run, so item-gated forks / shops can be exercised from a mid-journey node.
	panel.add_child(_side_field_label("SEED ITEMS"))
	var seed_item_entries: Array = []  # [{id, label}] — built-ins then journey custom items
	for k: String in _all_item_ids():
		seed_item_entries.append(
			{"id": k, "label": str(InventoryService.GetItemData(k).get("name", k))}
		)
	for it: Dictionary in _owner._journey_items:
		var iid: String = str(it.get("id", ""))
		if iid != "":
			seed_item_entries.append({"id": iid, "label": "%s  (custom)" % str(it.get("name", ""))})
	var seed_items_dd: MultiSelectDropdown = MultiSelectDropdown.new()
	seed_items_dd.empty_text = "None"
	seed_items_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(seed_items_dd)  # add first so _ready wires the popup, then populate
	seed_items_dd.set_options(seed_item_entries)
	seed_items_dd.set_selected(_owner._test_seed_items)
	UITheme.style_menu_button(seed_items_dd)
	seed_items_dd.selection_changed.connect(func(ids: Array) -> void: _owner._test_seed_items = ids)

	# Pre-set counters for the run, so counter-gated forks can be exercised from here. These are
	# absolute values rather than changes — where the run starts, not what it adds.
	panel.add_child(
		_make_counter_map_field(
			JourneyData.clean_counter_deltas(_owner._test_seed_counters),
			"SEED COUNTERS",
			"What each counter is set to when the test run begins. Still clamped to the counter's limits.",
			"＋ SEED A COUNTER",
			func(map: Dictionary) -> void: _owner._test_seed_counters = map
		)
	)


# One expanding integer SpinBox for the test-seed row, writing through `setter`.
func _make_seed_spin(value: int, setter: Callable) -> SpinBox:
	var spin: SpinBox = SpinBox.new()
	spin.min_value = 0
	spin.max_value = 9999999
	spin.step = 1
	spin.value = value
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(spin)
	spin.value_changed.connect(func(v: float) -> void: setter.call(int(v)))
	return spin


# Group-action panel shown when 2+ nodes are selected. Lists the selection and
# offers Copy / Cut / Delete and block Move Up / Down — all routed to the owner's
# set-based operations. No per-field editing while multiple are selected.

# ── Internal: per-type editors ──────────────────────────────────────────────


# Dispatches to the right inline editor based on item type. The editors work directly
# on the passed array reference (arr = [node.data]), so field edits persist into the
# graph node in place.
func _build_side_panel_editor(
	container: VBoxContainer,
	item: Dictionary,
	arr: Array,
	idx: int,
	reselect_override: Callable = Callable()
) -> void:
	var item_type: String = item.get("type", "round")

	# Called by the editors after a structural change (move / delete / add line) to re-show the
	# node (the graph editor passes a re-show-by-node-id callback).
	var reselect: Callable = reselect_override

	match item_type:
		"round":
			container.add_child(_make_side_round_editor(arr, idx, reselect))
		"shop":
			container.add_child(_make_side_shop_editor(arr, idx))
		"storyboard":
			container.add_child(_make_side_storyboard_editor(arr, idx, reselect))
		"checkpoint":
			container.add_child(_make_side_checkpoint_editor(arr, idx))
		"minigame":
			container.add_child(_minigame_editor().make_node_editor(arr[idx], reselect))
		"loop_start":
			container.add_child(_make_side_loop_start_editor())
		"loop_end":
			container.add_child(_make_side_loop_editor(arr, idx, reselect))


# The mini-game library and node editor (MiniGameEditor), made on first use and kept, so it can refresh
# its own JOURNEY INFO button.
var _minigames: MiniGameEditor = null


func _minigame_editor() -> MiniGameEditor:
	if _minigames == null:
		_minigames = MiniGameEditor.new(_owner, self)
	return _minigames


# A checkpoint node's editor: just an optional banner label. The save point itself needs no
# config — reaching the node offers Save & Quit / Continue at runtime.
func _make_side_checkpoint_editor(arr: Array, idx: int) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.add_child(_make_setting_picker(arr[idx]))
	col.add_child(
		_make_arrange_button(
			arr[idx], func() -> Array: return _checkpoint_layout_elements(arr[idx])
		)
	)
	col.add_child(_make_scene_override_section(arr[idx]))

	(
		col
		. add_child(
			_side_hint(
				"A save point between rounds. Players reaching it can save and quit to resume from here later, or continue. Place it before a round you want to act as a checkpoint."
			)
		)
	)

	col.add_child(_side_field_label("LABEL  (OPTIONAL)"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "e.g. End of Act 1"
	name_edit.text = str(arr[idx].get("name", ""))
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(val: String) -> void: arr[idx]["name"] = val)
	name_edit.text_changed.connect(_on_node_name_typed)
	col.add_child(name_edit)

	return col


# A Loop Start marker's editor: nothing to configure — it just names where its pair's replay begins.
# The exit rules live on the paired Loop End.
func _make_side_loop_start_editor() -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	(
		col
		. add_child(
			_side_hint(
				"Marks the top of a looped stretch. Everything wired from here down to its loop end plays again each time. The exit rules live on the loop end."
			)
		)
	)
	return col


# The Loop End editor. The End replays the body from its paired Loop Start (loop_to) until an exit
# condition is met, then continues down its out-edge. The pairing is automatic (created with the Start),
# so there's no back-target picker — just the exit rules, a plain-English read-back of the whole loop, and
# the wired REPLAY FROM / CONTINUES TO targets surfaced so nothing about the flow stays hidden.
func _make_side_loop_editor(arr: Array, idx: int, reselect: Callable) -> Control:
	var data: Dictionary = arr[idx]
	var loop_id: String = _find_node_id_for_data(data)
	var conds: Array = data.get("loop_conditions", [])
	var combine_all: bool = str(data.get("loop_combine", "any")) == "all"
	var exit_label: String = _loop_exit_target_label(loop_id)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)

	# Plain-English read-back of the whole loop, so the author can see what they built at a glance.
	col.add_child(_loop_readback_card(data, conds, combine_all, exit_label))

	# EXIT WHEN — the condition list. The ANY/ALL combine only means something with 2+ conditions, so it's
	# hidden until then (with 0–1 conditions it's just noise).
	col.add_child(_side_field_label("EXIT WHEN"))
	if conds.size() >= 2:
		var combine_dd: OptionButton = OptionButton.new()
		combine_dd.add_item("ANY condition is met", 0)
		combine_dd.add_item("ALL conditions are met", 1)
		combine_dd.selected = 1 if combine_all else 0
		combine_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_option_button(combine_dd)
		combine_dd.item_selected.connect(
			func(i: int) -> void:
				data["loop_combine"] = "all" if i == 1 else "any"
				reselect.call(0)
		)
		col.add_child(combine_dd)

	if conds.is_empty():
		var empty: Label = Label.new()
		empty.text = "No exit rule — the body plays once, then continues. Add a rule to loop it."
		empty.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		empty.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(empty)
	for ci: int in conds.size():
		col.add_child(_make_loop_condition_row(data, ci, reselect))

	var add_btn: Button = UITheme.make_icon_btn("＋ ADD CONDITION", false, UITheme.PURPLE_MID)
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(
		func() -> void:
			var list: Array = data.get("loop_conditions", [])
			list.append(LoopRules.new_rule(LoopRules.REPEATS))
			data["loop_conditions"] = list
			reselect.call(0)
	)
	col.add_child(add_btn)

	if not conds.is_empty():
		col.add_child(_loop_cap_field(data))

	col.add_child(_side_section_separator())

	# REPLAY FROM — the paired Start, read-only (the pairing is automatic).
	col.add_child(_side_field_label("REPLAY FROM"))
	col.add_child(UITheme.make_tag_chip("▸ " + _loop_paired_start_label(data), UITheme.TOXIC_GREEN))

	# CONTINUES TO — the wired exit, surfaced so it's never invisible. Warns when nothing is wired yet.
	col.add_child(_side_field_label("CONTINUES TO"))
	if exit_label == "":
		col.add_child(UITheme.make_tag_chip("⚠ not wired — journey ends here", UITheme.AMBER))
	else:
		col.add_child(UITheme.make_tag_chip("▷ " + exit_label, UITheme.PURPLE_BRIGHT))
	return col


# A green-tinted card holding the plain-English read-back sentence for a Loop End.
func _loop_readback_card(
	data: Dictionary, conds: Array, combine_all: bool, exit_label: String
) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(UITheme.TOXIC_GREEN.r, UITheme.TOXIC_GREEN.g, UITheme.TOXIC_GREEN.b, 0.08)
	sb.border_color = Color(
		UITheme.TOXIC_GREEN.r, UITheme.TOXIC_GREEN.g, UITheme.TOXIC_GREEN.b, 0.4
	)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	panel.add_theme_stylebox_override("panel", sb)
	var lbl: Label = Label.new()
	lbl.text = _loop_readback_text(data, conds, combine_all, exit_label)
	lbl.add_theme_color_override("font_color", Color(0.85, 1.0, 0.8))
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(lbl)
	return panel


# The read-back sentence: "Replays from Loop Start until <conditions>, then continues to <exit>."
func _loop_readback_text(
	data: Dictionary, conds: Array, combine_all: bool, exit_label: String
) -> String:
	var start: String = _loop_paired_start_label(data)
	var cont: String = ("continues to %s" % exit_label) if exit_label != "" else "the journey ends"
	if conds.is_empty():
		return "Plays the stretch from %s once, then %s." % [start, cont]
	return (
		"Replays from %s until %s, then %s."
		% [start, _loop_conditions_phrase(conds, combine_all), cont]
	)


# A natural-language phrase for the exit conditions, joined by "and" (ALL) or "or" (ANY).
func _loop_conditions_phrase(conds: Array, combine_all: bool) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for c: Dictionary in conds:
		parts.append(_loop_condition_phrase(c))
	return (" and " if combine_all else " or ").join(parts)


func _loop_condition_phrase(c: Dictionary) -> String:
	return LoopRules.phrase(c, _loop_item_name(str(c.get("item", ""))))


# The paired Loop Start's label (it carries no name, so just the marker name — or a note if unpaired).
func _loop_paired_start_label(data: Dictionary) -> String:
	var to: String = str(data.get("loop_to", ""))
	var nodes: Dictionary = _owner._graph_model.get("nodes", {})
	if to == "" or not nodes.has(to):
		return "Loop Start (unpaired)"
	return "Loop Start"


# The label of the End's wired exit target (its single out-edge), or "" when nothing is wired.
func _loop_exit_target_label(loop_id: String) -> String:
	var nodes: Dictionary = _owner._graph_model.get("nodes", {})
	var out: Array = (nodes.get(loop_id, {}) as Dictionary).get("out", [])
	if out.is_empty():
		return ""
	var to: String = str((out[0] as Dictionary).get("to", ""))
	if to == "" or not nodes.has(to):
		return ""
	return _graph_node_label(to)


# A readable item name (built-in or journey custom) for an item id, for the read-back phrasing.
func _loop_item_name(item_id: String) -> String:
	if item_id == "":
		return "an item"
	if item_id in InventoryService.GetBuiltinItemIds():
		return str(InventoryService.GetItemData(item_id).get("name", item_id))
	for it: Dictionary in _owner._journey_items:
		if str(it.get("id", "")) == item_id:
			return str(it.get("name", item_id))
	return item_id


# One row in a loop's exit-condition list: a KIND picker, the params that kind needs, and a ✕ to remove
# it. Switching kind swaps in that kind's default params. Edits write straight into conds[ci].
func _make_loop_condition_row(data: Dictionary, ci: int, reselect: Callable) -> Control:
	var conds: Array = data.get("loop_conditions", [])
	var cond: Dictionary = conds[ci]

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	var kinds: Array[String] = LoopRules.KINDS
	var kind_dd: OptionButton = OptionButton.new()
	for i: int in kinds.size():
		kind_dd.add_item(str(LoopRules.KIND_LABELS[kinds[i]]), i)
	kind_dd.selected = maxi(0, kinds.find(LoopRules.kind_of(cond)))
	kind_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(kind_dd)
	kind_dd.item_selected.connect(
		func(i: int) -> void:
			conds[ci] = LoopRules.new_rule(kinds[i])
			reselect.call(0)
	)
	head.add_child(kind_dd)
	var rm: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	rm.pressed.connect(
		func() -> void:
			conds.remove_at(ci)
			reselect.call(0)
	)
	head.add_child(rm)
	box.add_child(head)

	match LoopRules.kind_of(cond):
		LoopRules.REPEATS:
			box.add_child(_loop_int_field("LOOP COUNT", cond, "count", 1))
		LoopRules.REPEATS_RANGE:
			box.add_child(_loop_int_field("AT LEAST", cond, "min", 1))
			box.add_child(_loop_int_field("AT MOST", cond, "max", 1))
			(
				box
				. add_child(
					_side_hint(
						"A number of loops between the two is drawn each time the loop is entered. The player is not told it."
					)
				)
			)
		LoopRules.COUNTER:
			box.add_child(_side_field_label("COUNTER"))
			box.add_child(
				_make_counter_picker(
					cond,
					"counter",
					"(none — never exits on a count)",
					func() -> void: reselect.call(0)
				)
			)
			box.add_child(_loop_cmp_field(cond, reselect))
			box.add_child(_loop_int_field("VALUE", cond, "threshold", 0))
		LoopRules.FLAG:
			box.add_child(_side_field_label("FLAG"))
			box.add_child(
				_make_flag_picker(
					cond, "flag", "(none — never exits on a flag)", func() -> void: reselect.call(0)
				)
			)
			box.add_child(
				_loop_choice_field(
					"EXIT WHEN THE FLAG",
					cond,
					"when",
					LOOP_FLAG_STATES,
					LOOP_FLAG_STATE_LABELS,
					reselect
				)
			)
		LoopRules.ITEM:
			box.add_child(_loop_item_field(cond))
			box.add_child(
				_loop_choice_field(
					"EXIT WHEN THE PLAYER",
					cond,
					"when",
					LOOP_ITEM_STATES,
					LOOP_ITEM_STATE_LABELS,
					reselect
				)
			)
			if LoopRules.waits_for_item_gone(cond):
				(
					box
					. add_child(
						_side_hint(
							"Any way of losing it counts: a node that takes it, a sacrifice, or the player using it. A key cannot be used, so something has to take it."
						)
					)
				)
		LoopRules.SCORE:
			box.add_child(_loop_amount_cmp_field(cond, reselect))
			box.add_child(_loop_int_field("VALUE", cond, "threshold", 0))
			(
				box
				. add_child(
					_side_hint(
						"Adds up the points of every round played in one pass of the loop. A skipped round scores nothing."
					)
				)
			)
		LoopRules.COINS:
			box.add_child(_loop_amount_cmp_field(cond, reselect))
			box.add_child(_loop_int_field("VALUE", cond, "threshold", 0))
	return box


const LOOP_COMPARISONS: Array[String] = [LoopRules.AT_LEAST, LoopRules.AT_MOST]
const LOOP_COUNTER_COMPARISON_LABELS: Array[String] = [
	"Reaches (≥) the value", "Drops to (≤) the value"
]
const LOOP_AMOUNT_COMPARISON_LABELS: Array[String] = [
	"Is at least (≥) the value", "Is at most (≤) the value"
]
const LOOP_FLAG_STATES: Array[String] = [LoopRules.WHEN_SET, LoopRules.WHEN_NOT_SET]
const LOOP_FLAG_STATE_LABELS: Array[String] = ["Is set", "Is not set"]
const LOOP_ITEM_STATES: Array[String] = [LoopRules.WHEN_HELD, LoopRules.WHEN_GONE]
const LOOP_ITEM_STATE_LABELS: Array[String] = ["Has the item", "No longer has the item"]


# The ≥ / ≤ picker for a counter rule. "gte" (the default) exits when the counter climbs to the value;
# "lte" is a count-down — exit when it drops to the value.
func _loop_cmp_field(target: Dictionary, reselect: Callable) -> Control:
	return _loop_choice_field(
		"COMPARISON", target, "cmp", LOOP_COMPARISONS, LOOP_COUNTER_COMPARISON_LABELS, reselect
	)


# The same picker for an amount that is read rather than counted towards: a pass's score, the coins held.
func _loop_amount_cmp_field(target: Dictionary, reselect: Callable) -> Control:
	return _loop_choice_field(
		"COMPARISON", target, "cmp", LOOP_COMPARISONS, LOOP_AMOUNT_COMPARISON_LABELS, reselect
	)


# A labelled picker that writes one of `values` to target[key]; the first value is what an unset key
# means. Reselects so the read-back and the rows below re-render.
func _loop_choice_field(
	label: String,
	target: Dictionary,
	key: String,
	values: Array[String],
	labels: Array[String],
	reselect: Callable
) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label(label))
	var dd: OptionButton = OptionButton.new()
	for i: int in values.size():
		dd.add_item(labels[i], i)
	dd.selected = maxi(0, values.find(str(target.get(key, values[0]))))
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(dd)
	dd.item_selected.connect(_write_loop_choice.bind(target, key, values, reselect))
	col.add_child(dd)
	return col


func _write_loop_choice(
	picked: int, target: Dictionary, key: String, values: Array[String], reselect: Callable
) -> void:
	target[key] = values[picked]
	reselect.call(0)


# The loop's limit: the most passes it takes whatever its rules say. What makes it safe to save a loop
# whose exit cannot be proven (a body that branches, an item the player may never spend).
func _loop_cap_field(data: Dictionary) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label("SAFETY LIMIT"))
	var spin: SpinBox = SpinBox.new()
	spin.min_value = 1
	spin.max_value = LoopRules.HIGHEST_CAP
	spin.step = 1
	spin.value = float(int(data.get("loop_cap", LoopRules.DEFAULT_CAP)))
	UITheme.style_spin_box(spin)
	spin.value_changed.connect(func(passes: float) -> void: data["loop_cap"] = int(passes))
	col.add_child(spin)
	(
		col
		. add_child(
			_side_hint(
				"The loop always ends after this many passes, even if no rule above is met, and the player is not told. A rule that asks for more loops than this is still played in full."
			)
		)
	)
	return col


func _loop_int_field(label: String, target: Dictionary, key: String, min_v: int) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label(label))
	var spin: SpinBox = SpinBox.new()
	spin.min_value = min_v
	spin.max_value = 9999
	spin.step = 1
	spin.value = float(int(target.get(key, min_v)))
	UITheme.style_spin_box(spin)
	spin.value_changed.connect(func(v: float) -> void: target[key] = int(v))
	col.add_child(spin)
	return col


# The item picker for a "has item" loop condition — built-ins then journey custom items, same set as
# the give / remove pickers. Selecting writes the item id to cond["item"].
func _loop_item_field(target: Dictionary) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_side_field_label("ITEM"))
	var entries: Array = []
	for k: String in InventoryService.GetBuiltinItemIds():
		entries.append({"id": k, "label": str(InventoryService.GetItemData(k).get("name", k))})
	for it: Dictionary in _owner._journey_items:
		var iid: String = str(it.get("id", ""))
		if iid != "":
			entries.append({"id": iid, "label": "%s  (custom)" % str(it.get("name", ""))})
	var dd: OptionButton = OptionButton.new()
	var cur: String = str(target.get("item", ""))
	var sel: int = 0
	for i: int in entries.size():
		var e: Dictionary = entries[i]
		dd.add_item(str(e["label"]), i)
		dd.set_item_metadata(i, str(e["id"]))
		if str(e["id"]) == cur:
			sel = i
	dd.selected = sel
	if cur == "" and not entries.is_empty():
		target["item"] = str((entries[0] as Dictionary)["id"])  # default to first so save is valid
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(dd)
	dd.item_selected.connect(func(i: int) -> void: target["item"] = str(dd.get_item_metadata(i)))
	col.add_child(dd)
	return col


# The graph node id whose live data dict IS `data` (reference identity — arr[0] IS node.data, so two
# loop nodes with identical values never collide the way value-equality would).
func _find_node_id_for_data(data: Dictionary) -> String:
	var nodes: Dictionary = _owner._graph_model.get("nodes", {})
	for nid: String in nodes.keys():
		if is_same((nodes[nid] as Dictionary).get("data"), data):
			return str(nid)
	return ""


# Whether the journey has at least one Loop (a Loop End node) — gates the "show loops on map" toggle.
func _journey_has_loops() -> bool:
	for n: Dictionary in (_owner._graph_model.get("nodes", {}) as Dictionary).values():
		if str(n.get("type", "")) == "loop_end":
			return true
	return false


# ── Internal: small helpers ─────────────────────────────────────────────────


func _side_field_label(text: String, tip: String = "") -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.uppercase = true
	if tip != "":
		# A Label ignores the mouse by default, so a tooltip on one would never be seen.
		lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		lbl.tooltip_text = UITheme.wrap_tip(tip)
	return lbl


func _side_section_separator() -> Control:
	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	return spacer


# A visible horizontal divider line (thin, in the separator colour) marking a major break between
# side-panel groups — heavier than the subtle _side_section_separator spacer. Used between a node's
# content editor and its operations block (connect / duplicate / delete / add).
func _side_divider_line() -> HSeparator:
	var line: HSeparator = HSeparator.new()
	line.add_theme_constant_override("separation", 13)
	var sb: StyleBoxLine = StyleBoxLine.new()
	sb.color = UITheme.SEPARATOR
	sb.thickness = 1
	line.add_theme_stylebox_override("separator", sb)
	return line


# Fills `lbl` with a round's PLAYED funscript length + action count (e.g. "4:32 · 812 actions"), or flags
# an empty/missing script. Any pending segments — trims and section LOOPS — are baked in, so the readout is
# what will actually play (a looped section shows its repeated length, with the raw length for reference).
# Cleared when no funscript is set. Takes the round data so it can read those segments.
func _update_funscript_readout(lbl: Label, round_data: Dictionary) -> void:
	var path: String = str(round_data.get("funscript_path", ""))
	if path == "":
		lbl.text = ""
		return
	var stats: Dictionary = JourneyData.read_funscript_stats(path)
	if int(stats.get("count", 0)) <= 0:
		lbl.add_theme_color_override("font_color", UITheme.ERROR_SOFT)
		lbl.text = "⚠ funscript has no actions"
		return
	lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	var raw_ms: int = int(stats.get("length_ms", 0))
	var segments: Array = JourneyData.normalize_segments(round_data)
	if segments.is_empty():
		lbl.text = tr("%s  ·  %d actions") % [_format_duration(raw_ms), int(stats.get("count", 0))]
		return
	var played: Dictionary = _played_cut_stats(path, segments)
	lbl.text = (
		tr("%s  ·  %d actions  (from %s raw)")
		% [_format_duration(int(played["ms"])), int(played["count"]), _format_duration(raw_ms)]
	)


# What a round's pending cut leaves of its funscript: {ms, count}. Working it out parses the whole script
# and replays it through the cut, so the answer is kept per script + cut and reused on the next selection.
# The key holds the file's modified time and a hash of the segment list, so a re-saved script or an
# edited cut is a different key and is worked out again.
var _played_cut_memo: Dictionary = {}  # key -> {ms, count}
const PLAYED_CUT_MEMO_MAX: int = 64  # rounds with a pending cut are few; this only bounds a long session


func _played_cut_stats(path: String, segments: Array) -> Dictionary:
	var key: String = "%s|%d|%d" % [path, FileAccess.get_modified_time(path), segments.hash()]
	if _played_cut_memo.has(key):
		return _played_cut_memo[key]
	var played: Array = JourneyData.build_edl_action_points(
		JourneyData.read_funscript_actions(path), segments
	)
	var stats: Dictionary = {
		"ms": int((played[-1] as Vector2).x) if not played.is_empty() else 0,
		"count": played.size(),
	}
	if _played_cut_memo.size() >= PLAYED_CUT_MEMO_MAX:
		_played_cut_memo.clear()
	_played_cut_memo[key] = stats
	return stats


# Formats milliseconds as m:ss for the funscript readout.
func _format_duration(ms: int) -> String:
	var total_s: int = int(round(ms / 1000.0))
	return "%d:%02d" % [total_s / 60, total_s % 60]


# ── Internal: round / shop / storyboard / fork inline editors ──────────────


func _make_side_round_editor(arr: Array, idx: int, reselect: Callable) -> Control:
	var round_data: Dictionary = arr[idx]
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)

	# Multi-drop hint — shown at the top so it's the first thing the user sees.
	col.add_child(_side_hint("Tip: drop all scripts at once to route them by axis."))

	col.add_child(_side_field_label("ROUND NAME"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "Round name..."
	name_edit.text = round_data.get("name", "")
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(val: String) -> void: arr[idx]["name"] = val)
	name_edit.text_changed.connect(_on_node_name_typed)
	col.add_child(name_edit)

	# A pool round's media lives in its encounter entries; skip the round's own media
	# section (video / funscript / preview / trim / axis / vib) when it's a pool round.
	if str(arr[idx].get("round_type", "normal")) != "pool":
		# ── Media & scripts ─────────────────────────────────────────────────────────
		col.add_child(_side_divider_line())
		col.add_child(_side_field_label("VIDEO FILE"))
		var video_zone: PanelContainer = DropZoneScript.new()
		video_zone.accepted_extensions = JourneyData.VIDEO_EXTENSIONS.duplicate()
		video_zone.picker_title = "Select Video"
		video_zone.picker_filters = [
			"*.mp4,*.m4v,*.mkv,*.avi,*.mov,*.wmv,*.webm ; Video Files", "*.* ; All Files"
		]
		video_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(video_zone)
		if round_data.get("video_path", "") != "":
			video_zone.call_deferred("set_file", round_data["video_path"], false)
		video_zone.file_dropped.connect(
			func(p: String) -> void:
				arr[idx]["video_path"] = p
				if (arr[idx].get("name", "") as String).strip_edges() == "":
					arr[idx]["name"] = p.get_file().get_basename()
				# Auto-fill the funscript + any secondary axis / vib scripts from same-
				# named siblings on disk, then rebuild so the DropZones show them.
				if ImportScanner.autofill_round_siblings(arr[idx], p):
					_owner._show_status("Auto-filled matching scripts from file names.", false)
					reselect.call(idx)
					return
				name_edit.text = arr[idx].get("name", "")
				_show_pinned_name()
				_owner._refresh_graph()  # update the node's validation badge live
		)

		col.add_child(_side_section_separator())
		col.add_child(_side_field_label("FUNSCRIPT"))
		# Declared before the drop handler so the closure can refresh it in place.
		var fs_stats_lbl: Label = Label.new()
		fs_stats_lbl.add_theme_font_size_override("font_size", 11)
		fs_stats_lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		var fs_zone: PanelContainer = DropZoneScript.new()
		fs_zone.accepted_extensions = JourneyData.FUNSCRIPT_EXTENSIONS.duplicate()
		fs_zone.picker_title = "Select Funscript"
		fs_zone.picker_filters = ["*.funscript,*.json ; Funscript Files", "*.* ; All Files"]
		fs_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Zone + inline ✕ remove (disabled until a funscript is set).
		var fs_rm: Button = UITheme.make_icon_btn(
			"✕", round_data.get("funscript_path", "") == "", UITheme.PURPLE_MID
		)
		fs_rm.tooltip_text = UITheme.wrap_tip("Remove funscript")
		fs_rm.pressed.connect(func() -> void: fs_zone.set_file(""))
		var fs_row: HBoxContainer = HBoxContainer.new()
		fs_row.add_theme_constant_override("separation", 6)
		fs_row.add_child(fs_zone)
		fs_row.add_child(fs_rm)
		col.add_child(fs_row)
		if round_data.get("funscript_path", "") != "":
			fs_zone.call_deferred("set_file", round_data["funscript_path"], false)
		fs_zone.file_dropped.connect(
			func(p: String) -> void:
				arr[idx]["funscript_path"] = p
				_update_funscript_readout(fs_stats_lbl, arr[idx])
				fs_rm.disabled = (p == "")
				# Removal (cleared zone): nothing to auto-fill or rename — just refresh.
				if p == "":
					_owner._refresh_graph()
					return
				if (arr[idx].get("name", "") as String).strip_edges() == "":
					arr[idx]["name"] = p.get_file().get_basename()
				# Auto-fill the video + any secondary axis / vib scripts from same-named
				# siblings on disk, then rebuild so the DropZones show them.
				if ImportScanner.autofill_round_siblings(arr[idx], p):
					_owner._show_status("Auto-filled matching scripts from file names.", false)
					reselect.call(idx)
					return
				name_edit.text = arr[idx].get("name", "")
				_show_pinned_name()
				_owner._refresh_graph()  # update the node's validation badge live
		)
		# Length / action-count readout (sits just under the funscript zone).
		_update_funscript_readout(fs_stats_lbl, round_data)
		col.add_child(fs_stats_lbl)

		# Secondary device scripts (optional, collapsed) sit straight under the main script: every script
		# of the round in one place. Each section's title row carries its own line, so nothing more goes
		# between two of them.
		col.add_child(_make_axis_expander(arr, idx))
		col.add_child(_make_vib_expander(arr, idx))
		col.add_child(_side_section_separator())

		# Opens the round's clip editor: the funscript curve, any stroke modifiers the round
		# applies to it, the synced video, and the cut controls — one overlay
		# (_open_funscript_editor). Effect rounds also tune scale/clamp magnitudes live in
		# there, so the button advertises it. Enabled once a funscript is attached.
		var is_effect_round: bool = (
			JourneyData.normalize_effect_round(arr[idx]).get("round_type", "") == "effect"
		)
		var preview_btn: Button = UITheme.make_icon_btn(
			"📈 PREVIEW, CUT & TUNE" if is_effect_round else "📈 PREVIEW & CUT",
			round_data.get("funscript_path", "") == "",
			UITheme.PURPLE_BRIGHT
		)
		preview_btn.tooltip_text = (
			UITheme
			. wrap_tip(
				(
					"Preview the strokes against the video, set the cut window, and drag scale/clamp effects to tune them live."
					if is_effect_round
					else "Preview the strokes against the video and set the cut window."
				)
			)
		)
		preview_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preview_btn.pressed.connect(func() -> void: _open_funscript_editor(arr, idx, reselect))
		col.add_child(preview_btn)

		# ── Segments (pending; baked at save) ───────────────────────────────────────
		# One section where trim and section-loop used to be two: both are segment lists now. It sits
		# straight under the button that edits it.
		col.add_child(_make_segments_section(arr[idx]))
	_perf_mark("round media")

	# ── Rewards & state ─────────────────────────────────────────────────────────
	col.add_child(
		_make_rewards_group(
			arr[idx],
			reselect.bind(idx),
			int(round_data.get("coins", 0)) != 0 or str(round_data.get("award_item", "")) != "",
			func(body: VBoxContainer) -> void: _build_round_awards(body, arr, idx)
		)
	)
	_perf_mark("rewards")

	# ── Round behavior ───────────────────────────────────────────────────────────
	# (Checkpoints are their own node type now — added from the canvas, not a round flag.)
	col.add_child(_make_warmup_toggle(arr, idx))

	# Boss / Effect are the round's own twist and are mutually exclusive with each other. A POOL
	# round carries its type PER ENTRY instead (a rolled encounter can itself be a boss), so the
	# round-level Boss/Effect toggles are hidden for pool rounds — only the pool list is shown.
	if str(arr[idx].get("round_type", "normal")) != "pool":
		col.add_child(_make_boss_expander(arr, idx, reselect))
		col.add_child(_make_effect_expander(arr, idx, reselect))
	col.add_child(_make_pool_expander(arr, idx, reselect))
	_perf_mark("warmup + boss + effect + pool")

	# ── Aftercare (what "I came" plays from this round) ──────────────────────────
	var aftercare_group: Control = _make_aftercare_group(_shown_node_id, reselect.bind(idx))
	if aftercare_group != null:
		col.add_child(aftercare_group)
	_perf_mark("aftercare")

	# ── Templates (save this round's definition for reuse; apply a saved one) ─────
	col.add_child(
		_make_collapsible_group(
			"round_templates",
			"TEMPLATES",
			"★",
			reselect.bind(idx),
			_fill_templates_group.bind(arr, idx, reselect)
		)
	)
	_perf_mark("templates")
	return col


# What the open TEMPLATES section holds. A method, not a lambda in the call above: a lambda two calls deep there
# does not parse.
func _fill_templates_group(body: VBoxContainer, arr: Array, idx: int, reselect: Callable) -> void:
	body.add_child(_make_round_templates_section(arr, idx, reselect))


# Save-as-template + apply/delete for the current round. A template captures the round's SETUP
# (type, effects, modifiers, rewards, cards) and never its content — the clip, a pool's entries,
# the name — so it can be dropped on any round without touching what it plays. See RoundTemplates.
func _make_round_templates_section(arr: Array, idx: int, reselect: Callable) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var hint: Label = Label.new()
	hint.text = "Save this round's setup — type, effects, modifiers, rewards, cards — to reuse on other rounds. Applying replaces a round's setup and never its video, scripts, pool entries or name."
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	var save_btn: Button = Button.new()
	save_btn.text = "★ SAVE ROUND AS TEMPLATE"
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(save_btn, UITheme.PURPLE_MID)
	save_btn.pressed.connect(func() -> void: _prompt_save_round_template(arr, idx, reselect))
	box.add_child(save_btn)

	var tmpl_names: Array = _round_template_names()
	if tmpl_names.is_empty():
		return box

	# Selector + explicit Apply / Delete (the dropdown only picks a target — selecting it must
	# not apply, or you couldn't delete without first overwriting the round).
	var dd: OptionButton = OptionButton.new()
	dd.add_item("Select a template…")
	dd.set_item_disabled(0, true)
	for n: String in tmpl_names:
		dd.add_item(str(n))
	dd.selected = 0
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(dd)
	box.add_child(dd)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	var apply_btn: Button = Button.new()
	apply_btn.text = "⧉ APPLY"
	apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(apply_btn, UITheme.PURPLE_MID)
	apply_btn.pressed.connect(
		func() -> void:
			if dd.selected <= 0:
				return
			var tname: String = str(tmpl_names[dd.selected - 1])
			# One undo step: the node's data is part of the graph snapshot, so Ctrl+Z puts the
			# round's whole setup back (and the restore re-selects it, rebuilding this panel).
			_owner._push_undo()
			RoundTemplates.apply_to(arr[idx], RoundTemplates.get_data(tname))
			_owner._show_status(
				'Applied template "%s" — this round keeps its own clip and name.' % tname, false
			)
			reselect.call(idx)
	)
	btn_row.add_child(apply_btn)
	var del_btn: Button = Button.new()
	del_btn.text = "🗑 DELETE"
	del_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(del_btn, UITheme.PURPLE_MID)
	del_btn.pressed.connect(
		func() -> void:
			if dd.selected <= 0:
				return
			var tname: String = str(tmpl_names[dd.selected - 1])
			RoundTemplates.remove(tname)
			_round_template_names_memo = {}
			_owner._show_status('Deleted template "%s".' % tname, false)
			reselect.call(idx)
	)
	btn_row.add_child(del_btn)
	box.add_child(btn_row)

	return box


# The saved templates' names, read from disk only when the file has changed. RoundTemplates.names()
# reads and parses the whole template file, and every round selection asked. Keyed by the file's
# modified time, and dropped outright after this panel writes the file — the modified time only counts
# whole seconds, so a save and a delete inside one second would otherwise look like no change.
var _round_template_names_memo: Dictionary = {}  # {mtime, names}; {} = read on next ask


func _round_template_names() -> Array:
	var mtime: int = (
		FileAccess.get_modified_time(RoundTemplates.PATH)
		if FileAccess.file_exists(RoundTemplates.PATH)
		else -1
	)
	if _round_template_names_memo.is_empty() or int(_round_template_names_memo["mtime"]) != mtime:
		_round_template_names_memo = {"mtime": mtime, "names": RoundTemplates.names()}
	return (_round_template_names_memo["names"] as Array).duplicate()


# Small name-entry dialog for saving the current round as a template; rebuilds the panel on
# success so the new template shows in the apply selector.
func _prompt_save_round_template(arr: Array, idx: int, reselect: Callable) -> void:
	_owner._show_builder_prompt(
		"Save Round Template",
		"Template name:",
		"e.g. 3-clip encounter",
		"SAVE",
		_save_round_template.bind(arr, idx, reselect),
		str(arr[idx].get("name", ""))
	)


# The prompt only calls this with a name that is not blank.
func _save_round_template(template_name: String, arr: Array, idx: int, reselect: Callable) -> void:
	RoundTemplates.add(template_name, arr[idx])
	_round_template_names_memo = {}
	_owner._show_status('Saved template "%s".' % template_name, false)
	reselect.call(idx)


func _make_side_shop_editor(arr: Array, idx: int) -> Control:
	var shop_data: Dictionary = arr[idx]
	var setting_picker: Control = _make_setting_picker(shop_data)
	var arrange_button: Control = _make_arrange_button(
		shop_data, func() -> Array: return _shop_layout_elements(shop_data)
	)
	# Backfill config defaults so first-time edits have keys to write to.
	if not shop_data.has("mode"):
		shop_data["mode"] = "pool"
	if not shop_data.has("count"):
		shop_data["count"] = 3
	if not shop_data.has("items"):
		shop_data["items"] = []
	if not shop_data.has("guaranteed"):
		shop_data["guaranteed"] = []
	if not shop_data.has("excluded"):
		shop_data["excluded"] = []
	if not shop_data.has("price_multiplier"):
		shop_data["price_multiplier"] = 1.0

	# Item registry — also bounds the pool-draw count, since a draw can never
	# yield more distinct items than exist. Clamp any stale/out-of-range count.
	var all_item_ids: Array = _all_item_ids()
	var item_count: int = all_item_ids.size()
	var clamped_count: int = clampi(int(shop_data.get("count", 3)), 1, max(1, item_count))
	# Written only when it differs from what is stored (an int already, on a loaded journey): an unchanged
	# count left alone keeps opening the shop from changing the model.
	if not (shop_data.get("count") is int) or int(shop_data["count"]) != clamped_count:
		shop_data["count"] = clamped_count

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)

	col.add_child(setting_picker)
	col.add_child(arrange_button)
	col.add_child(_make_scene_override_section(shop_data))
	col.add_child(_side_field_label("SHOP TITLE"))
	var title_edit: LineEdit = LineEdit.new()
	title_edit.placeholder_text = "Shop title (optional)..."
	title_edit.text = shop_data.get("title", "")
	UITheme.style_line_edit(title_edit)
	title_edit.text_changed.connect(func(val: String) -> void: arr[idx]["title"] = val)
	title_edit.text_changed.connect(_on_node_name_typed)
	col.add_child(title_edit)

	# Selection mode — random pool draw vs. a fixed authored lineup.
	col.add_child(_side_section_separator())
	col.add_child(_side_field_label("ITEM SELECTION"))
	var mode_dd: OptionButton = OptionButton.new()
	mode_dd.add_item("RANDOM FROM POOL")  # index 0 → "pool"
	mode_dd.add_item("FIXED LINEUP")  # index 1 → "fixed"
	mode_dd.selected = 1 if shop_data.get("mode", "pool") == "fixed" else 0
	mode_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(mode_dd)
	col.add_child(mode_dd)

	# Item count — only consulted in pool mode; disabled in fixed mode where the
	# lineup length is the checklist itself. Clamped to [1, item registry size].
	col.add_child(_side_field_label("ITEMS SHOWN (POOL MODE)"))
	var count_spin: SpinBox = SpinBox.new()
	count_spin.min_value = 1
	count_spin.max_value = max(1, item_count)
	count_spin.step = 1
	count_spin.value = clampi(int(shop_data.get("count", 3)), 1, max(1, item_count))
	count_spin.editable = shop_data.get("mode", "pool") == "pool"
	count_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(count_spin)
	count_spin.value_changed.connect(func(v: float) -> void: arr[idx]["count"] = int(v))
	col.add_child(count_spin)

	# Two per-mode checklists over the same registry: fixed mode picks the exact
	# lineup ("items"); pool mode picks the always-included subset ("guaranteed" —
	# the rest of the lineup is drawn randomly). Both lists persist across mode
	# switches so toggling the dropdown is non-destructive.
	var item_entries: Array = _shop_item_entries(all_item_ids)
	var fixed_section: VBoxContainer = _shop_item_multiselect(
		arr, idx, "items", "ITEMS", "Pick the exact items this shop sells.", item_entries
	)
	fixed_section.visible = shop_data.get("mode", "pool") == "fixed"
	col.add_child(fixed_section)

	var pool_section: VBoxContainer = _shop_item_multiselect(
		arr,
		idx,
		"guaranteed",
		"GUARANTEED IN LINEUP",
		"Checked items always appear; the rest of the lineup is drawn randomly.",
		item_entries
	)
	pool_section.visible = shop_data.get("mode", "pool") == "pool"
	col.add_child(pool_section)

	# Exclusions bar items from the random draw. Pool mode only — in fixed mode the lineup IS
	# the authored list, so "never draw this" has nothing to act on.
	var excluded_section: VBoxContainer = _shop_item_multiselect(
		arr,
		idx,
		"excluded",
		"NEVER DRAWN",
		"Checked items are kept out of the random draw. An item that is also guaranteed still appears.",
		item_entries
	)
	excluded_section.visible = shop_data.get("mode", "pool") == "pool"
	col.add_child(excluded_section)

	mode_dd.item_selected.connect(
		func(sel: int) -> void:
			arr[idx]["mode"] = "fixed" if sel == 1 else "pool"
			fixed_section.visible = sel == 1
			pool_section.visible = sel == 0
			excluded_section.visible = sel == 0
			count_spin.editable = sel == 0
	)

	# Price multiplier — applied on top of each item's base price. 0 makes a free shop.
	col.add_child(_side_section_separator())
	col.add_child(_side_field_label("PRICE MULTIPLIER"))
	var mult_spin: SpinBox = SpinBox.new()
	mult_spin.min_value = 0.0
	mult_spin.tooltip_text = "Scales every price here. 0 makes everything free."
	mult_spin.max_value = 100.0
	mult_spin.step = 0.1
	mult_spin.value = float(shop_data.get("price_multiplier", 1.0))
	mult_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(mult_spin)
	mult_spin.value_changed.connect(func(v: float) -> void: arr[idx]["price_multiplier"] = v)
	col.add_child(mult_spin)
	return col


# ✂ SEGMENTS — read-only summary of the round's cut plus the way into the editor. Consumed by
# the next save: the video is cut to the list and every funscript rebased to match, so
# journey.json never carries segments. After a save the cut copy is the round's new baseline
# (tighter re-cuts possible, widening is not).
#
# No numeric fields here on purpose. The old ✂ TRIM / 🔁 LOOP SECTION blocks could express one
# window and one loop; a segment list can't be typed into two text boxes, and keeping partial
# fields beside the timeline would be two competing spellings of the same cut.
func _make_segments_section(round_data: Dictionary) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_side_field_label("✂ SEGMENTS  (BAKED AT SAVE)"))

	var segs: Array = JourneyData.normalize_segments(round_data)
	var readout: Label = Label.new()
	readout.add_theme_font_size_override("font_size", 11)
	readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if segs.is_empty():
		readout.text = "No cut: the full clip plays."
		readout.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	else:
		var total: int = JourneyData.segments_total_ms(segs, int(round_data.get("length_ms", 0)))
		var first: Dictionary = segs[0]
		var f_out: int = int(first.get("out_ms", 0))
		if segs.size() == 1:
			readout.text = (
				"CUT %s – %s"
				% [
					JourneyData.ms_to_mmss(int(first.get("in_ms", 0))),
					JourneyData.ms_to_mmss(f_out) if f_out > 0 else "END",
				]
			)
		else:
			readout.text = (
				"%d SEGMENTS%s"
				% [segs.size(), ("  —  %s" % JourneyData.ms_to_mmss(total)) if total > 0 else ""]
			)
		readout.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	box.add_child(readout)

	# No button here on purpose: the clip editor opens from 📈 PREVIEW & CUT directly above, and
	# a second button beside this summary was the same action under a different name.
	box.add_child(_side_hint("Edit in 📈 PREVIEW & CUT above."))
	return box


# Opens the round's clip editor — preview, cut and tune. ONE button opens it (📈 PREVIEW & CUT);
# the ✂ SEGMENTS block below is a read-only summary. There were briefly two buttons calling this
# with identical arguments under different names, which read as two different features.
#
# `reselect` rebuilds the side panel after the overlay writes back (the summary and the node
# badge both read the round's data).
func _open_funscript_editor(arr: Array, idx: int, reselect: Callable) -> void:
	# Effect rounds get live stroke tuning; the callback persists (and prunes to the catalog
	# default) as the author drags a magnitude in the preview.
	var on_tune: Callable = Callable()
	if JourneyData.normalize_effect_round(arr[idx]).get("round_type", "") == "effect":
		on_tune = func(ref_name: String, key: String, value: Variant) -> void:
			var def: Variant = JourneyData.effect_entry(ref_name).get(key, null)
			if def != null and is_equal_approx(float(value), float(def)):
				_set_effect_override(arr, idx, ref_name, key, null)
			else:
				_set_effect_override(arr, idx, ref_name, key, value)
	FunscriptPreview.new().open(
		_owner,
		str(arr[idx].get("funscript_path", "")),
		str(arr[idx].get("video_path", "")),
		_round_preview_modifiers(arr[idx]),
		str(arr[idx].get("name", "")),
		_round_preview_label(arr[idx]),
		# normalize_segments migrates a round still carrying the legacy trim / section-loop
		# fields, so opening the editor on an old round shows its cut as segments.
		JourneyData.normalize_segments(arr[idx]),
		func(segs: Array) -> void:
			arr[idx]["segments"] = segs
			# normalize_segments prefers `segments`, so leaving the legacy keys would leave
			# stale fields that silently do nothing.
			arr[idx].erase("trim_start_ms")
			arr[idx].erase("trim_end_ms")
			arr[idx].erase("loop_in_ms")
			arr[idx].erase("loop_out_ms")
			arr[idx].erase("loop_count")
			reselect.call(idx),
		on_tune,
		# Live sensory preview: the round's ticked sensory effects, their current intensities,
		# and a writer. The side panel keeps its own sliders — the editor needs a funscript to
		# open, so it can't be the only way in.
		JourneyData.catalog_subset(
			JourneyData.SENSORY_CATALOG,
			JourneyData.normalize_effect_round(arr[idx]).get("sensory", [])
		),
		arr[idx].get("sensory_intensity", {}),
		func(sname: String, value: float) -> void: _set_sensory_intensity(arr, idx, sname, value),
		arr[idx].get("sensory_rate", {}),
		func(sname: String, value: float) -> void: _set_sensory_rate(arr, idx, sname, value)
	)


# ⚖ ON ARRIVAL — the audit's view of the player state reaching this node:
# coins/last-round-score bounds (interval walk) + averages and reach share
# (Monte-Carlo). Reads the owner's cached audit; a structural edit invalidates
# it, so the block offers COMPUTE (no cache) or ⟳ REFRESH (stale-able cache).
func _make_arrival_audit_block(node_id: String) -> Control:
	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	var info: Dictionary = _owner.audit_arrival_info(node_id)
	var is_computed: bool = not info.is_empty()
	var groups_open: Dictionary = _owner._side_groups_open
	var is_open: bool = is_computed and bool(groups_open.get(ARRIVAL_GROUP_KEY, false))
	var header: Button = _make_fold_header("⚖ ON ARRIVAL", is_open)
	header.disabled = not is_computed
	var compute: Button = _make_row_btn(
		"⟳ REFRESH" if is_computed else "⚖ COMPUTE",
		"Compute the audit to see coins / score / counters arriving at this node."
	)
	compute.pressed.connect(func() -> void: _owner.refresh_arrival_audit(node_id))
	wrapper.add_child(_make_fold_row(header, _arrival_summary(info), compute))
	if not is_computed:
		return wrapper

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(
		_arrival_stat_row(
			"COINS",
			(
				"♦ %d – %d   (avg ≈ %d)"
				% [info["coins_lo"], info["coins_hi"], roundi(info["coins_avg"])]
			)
		)
	)
	box.add_child(
		_arrival_stat_row(
			"LAST SCORE",
			"%d – %d   (avg ≈ %d)" % [info["score_lo"], info["score_hi"], roundi(info["score_avg"])]
		)
	)
	box.add_child(
		_arrival_stat_row("REACHED IN", "%.0f%% OF SIMULATED RUNS" % float(info["seen_pct"]))
	)
	# Each declared counter the runs carried here. A gate further down the graph is authored
	# against a number, and this is where that number can be checked against what arrives.
	for c: Dictionary in info.get("counters", []):
		var cname: String = str(c["label"]).strip_edges()
		if cname == "":
			cname = str(c["name"])
		box.add_child(_arrival_stat_row(cname.to_upper(), "avg ≈ %.1f" % float(c["avg"])))

	var body: PanelContainer = _wrap_group_body(box)
	body.visible = is_open
	wrapper.add_child(body)
	header.toggled.connect(
		func(pressed: bool) -> void:
			body.visible = pressed
			groups_open[ARRIVAL_GROUP_KEY] = pressed
	)
	return wrapper


# What the ON ARRIVAL row says with the section closed: the averages, or that nothing is computed yet.
func _arrival_summary(info: Dictionary) -> String:
	if info.is_empty():
		return "not computed"
	return "avg ♦ %d · score %d" % [roundi(info["coins_avg"]), roundi(info["score_avg"])]


func _arrival_stat_row(key_text: String, value_text: String) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var key: Label = Label.new()
	key.text = key_text
	key.custom_minimum_size = Vector2(84, 0)
	key.add_theme_color_override("font_color", UITheme.PURPLE_TEXT)
	key.add_theme_font_size_override("font_size", 10)
	row.add_child(key)
	var value: Label = Label.new()
	value.text = value_text
	value.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	value.add_theme_font_size_override("font_size", 11)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.clip_text = true
	row.add_child(value)
	return row


# A labelled item-registry checklist section whose checked ids are written to
# shop_data[key]. Used twice by the shop editor: the fixed lineup ("items") and
# the pool-mode guaranteed subset ("guaranteed").
# Hover text for an item: what it does, what it costs, how long it lasts. Every item picker in
# the builder uses this — the registry has carried a `description` all along and none of them
# showed it, so authors were picking from names alone.
func _item_tooltip(item_id: String) -> String:
	var data: Dictionary = InventoryService.GetItemData(item_id)
	if data.is_empty():
		return ""
	var lines: Array = [str(data.get("name", item_id))]
	var desc: String = str(data.get("description", ""))
	if desc != "":
		lines.append(desc)
	var facts: Array = ["♦%d" % int(data.get("price", 0))]
	var ms: int = int(data.get("duration_ms", 0))
	if ms > 0:
		facts.append("lasts %ss" % String.num(ms / 1000.0, 1).trim_suffix(".0"))
	var cat: String = str(data.get("category", ""))
	if cat != "":
		facts.append(cat)
	lines.append("  ·  ".join(facts))
	return "\n".join(lines)


# The "{ } INSERT NUMBER" button of a storyboard line: a list of what a line can show the player
# (StoryText) — this journey's counters, coins, the score, and its items under a list of their own.
# Picking one writes its tag into `text_edit` at the cursor, so nobody has to remember a spelling.
func _insert_number_button(text_edit: TextEdit, line: Dictionary) -> MenuButton:
	var button: MenuButton = MenuButton.new()
	button.text = "{ } INSERT NUMBER"
	button.flat = false
	button.tooltip_text = UITheme.wrap_tip(INSERT_NUMBER_TIP)
	UITheme.style_button(button, UITheme.PURPLE_MID, 8, 3, ROW_BTN_FONT_SIZE)
	var menu: PopupMenu = button.get_popup()
	for counter: String in _known_counter_names():
		_add_number_tag(menu, counter, "{%s}" % counter)
	if menu.item_count > 0:
		menu.add_separator()
	_add_number_tag(menu, "Coins", "{%s}" % StoryText.COINS)
	_add_number_tag(menu, "Score so far", "{%s}" % StoryText.SCORE)
	var items: PopupMenu = PopupMenu.new()
	for item: Dictionary in _owner._audit_item_table().values():
		var item_name: String = str(item.get("name", ""))
		if item_name != "":
			_add_number_tag(items, item_name, "{%s%s}" % [StoryText.ITEM_PREFIX, item_name])
	menu.add_submenu_node_item("How many of an item", items)
	for list: PopupMenu in [menu, items]:
		list.index_pressed.connect(_write_number_tag.bind(list, text_edit, line))
	return button


func _add_number_tag(menu: PopupMenu, label: String, tag: String) -> void:
	menu.add_item(label)
	menu.set_item_metadata(menu.item_count - 1, tag)


func _write_number_tag(index: int, menu: PopupMenu, text_edit: TextEdit, line: Dictionary) -> void:
	var tag: Variant = menu.get_item_metadata(index)
	if not (tag is String):
		return
	text_edit.insert_text_at_caret(str(tag))
	line["text"] = text_edit.text
	text_edit.grab_focus()


# Fills an item OptionButton's per-entry tooltips. `values` is the parallel id list the dropdown
# was built from, where index 0 is the "None" entry.
func _apply_item_tooltips(dd: OptionButton, values: Array) -> void:
	var tips: PackedStringArray = []
	for value: Variant in values:
		tips.append(_item_tooltip(str(value)) if str(value) != "" else "")
	MenuTips.attach(dd.get_popup(), tips)  # not set_item_tooltip: wrong entry once the list scrolls


func _shop_item_multiselect(
	arr: Array, idx: int, key: String, label: String, hint_text: String, entries: Array
) -> VBoxContainer:
	var section: VBoxContainer = VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)

	section.add_child(_side_section_separator())
	section.add_child(_side_field_label(label))
	section.add_child(_side_hint(hint_text))

	# One MultiSelectDropdown over the registry (built-ins + this journey's custom items), name + price
	# per row — a compact picker in place of the old long checkbox column. `entries` comes from
	# _shop_item_entries, made once for all three of the shop's pickers.
	var dd: MultiSelectDropdown = MultiSelectDropdown.new()
	dd.empty_text = "None"
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_child(dd)  # add first so _ready wires the popup, then populate
	dd.set_options(entries)
	dd.set_selected(arr[idx].get(key, []))
	UITheme.style_menu_button(dd)
	dd.selection_changed.connect(func(ids: Array) -> void: arr[idx][key] = ids)
	return section


# The shop pickers' rows, [{id, label, tooltip}]: each item's name, price and hover text. The shop shows
# three pickers over the same list, and each row asks the item registry three times, so the list is made
# once per shop editor and shared (MultiSelectDropdown only reads it).
func _shop_item_entries(all_item_ids: Array) -> Array:
	var entries: Array = []
	for item_id: String in all_item_ids:
		(
			entries
			. append(
				{
					"id": item_id,
					"label": "%s  (♦%d)" % [_item_display_name(item_id), _shop_item_price(item_id)],
					"tooltip": UITheme.wrap_tip(_item_tooltip(item_id)),  # what it does / costs / lasts, on hover
				}
			)
		)
	return entries


# Price for a shop-picker row: built-in items from the registry, custom items from the journey's list.
func _shop_item_price(item_id: String) -> int:
	var data: Dictionary = InventoryService.GetItemData(item_id)
	if not data.is_empty():
		return int(data.get("price", 0))
	for it: Dictionary in _owner._journey_items:
		if str(it.get("id", "")) == item_id:
			return int(it.get("price", 0))
	return 0


# Everything a node HANDS OUT when it ends, in one collapsible block: coins, an item, the flags it
# raises or clears, the counters it moves, and any items it takes back. Most nodes hand out nothing, and
# inline that was a screenful of empty controls between the things an author is actually there to edit.
#
# `extra_build` adds whatever the node type awards beyond the shared three (a round's coins and award
# item, a storyboard's coins and item; a shop has neither), and `extra_set` says whether any of it is
# set — the header's tick has to tell the truth about a group you cannot see into.
#
# Unlike EFFECT ROUND and DEVICE FILLER the header is NOT a switch: rewards have no off state, so it
# only opens and closes.
func _make_rewards_group(
	data: Dictionary, rebuild: Callable, extra_set: bool = false, extra_build: Callable = Callable()
) -> Control:
	var set_count: int = (
		(1 if extra_set else 0)
		+ (data.get("set_flags", []) as Array).size()
		+ (data.get("clear_flags", []) as Array).size()
		+ (data.get("set_counters", {}) as Dictionary).size()
		+ (data.get("remove_items", []) as Array).size()
	)
	return _make_collapsible_group(
		"rewards",
		"REWARDS + FLAGS / COUNTERS",
		"◈",
		rebuild,
		func(body: VBoxContainer) -> void:
			if extra_build.is_valid():
				extra_build.call(body)
			# The same three fields every rewarding node uses, so they behave identically everywhere.
			body.add_child(_make_set_flags_field(data))
			body.add_child(_make_set_counters_field(data))
			body.add_child(_make_remove_items_field(data)),
		_count_summary(set_count)
	)


# What a round awards on its own: coins, and an optional item alongside them. Its picker carries the
# built-in items plus this journey's custom ones, which the storyboard's does not.
func _build_round_awards(body: VBoxContainer, arr: Array, idx: int) -> void:
	var round_data: Dictionary = arr[idx]
	body.add_child(_side_field_label("COINS AWARDED"))
	var coins_spin: SpinBox = SpinBox.new()
	coins_spin.min_value = 0
	coins_spin.max_value = 999999
	coins_spin.step = 1
	coins_spin.value = round_data.get("coins", 0)
	coins_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(coins_spin)
	coins_spin.value_changed.connect(func(v: float) -> void: arr[idx]["coins"] = int(v))
	body.add_child(coins_spin)

	# Optional item reward — granted (alongside coins) when the round ends. Same picker as the
	# storyboard reward; "None" clears it.
	body.add_child(_side_field_label("ITEM REWARD  (OPTIONAL)"))
	var item_values: Array = [""]
	var item_dd: OptionButton = OptionButton.new()
	item_dd.add_item("None")
	# Built-in items only (see _all_item_ids) so a test-play's leftover journey items don't duplicate.
	for k: String in InventoryService.GetBuiltinItemIds():
		item_values.append(k)
		item_dd.add_item(str(InventoryService.GetItemData(k).get("name", k)))
	# Journey-scoped custom items — the live edit model is authoritative.
	for it: Dictionary in _owner._journey_items:
		item_values.append(str(it.get("id", "")))
		item_dd.add_item(tr("%s  (custom)") % str(it.get("name", "")))
	item_dd.selected = max(0, item_values.find(str(round_data.get("award_item", ""))))
	item_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(item_dd)
	_apply_item_tooltips(item_dd, item_values)
	item_dd.item_selected.connect(func(i: int) -> void: arr[idx]["award_item"] = item_values[i])
	body.add_child(item_dd)


# What a storyboard awards on its own: coins, and an optional item alongside them.
func _build_storyboard_awards(body: VBoxContainer, arr: Array, idx: int) -> void:
	var data: Dictionary = arr[idx]
	body.add_child(_side_field_label("COINS AWARDED"))
	var coins_spin: SpinBox = SpinBox.new()
	coins_spin.min_value = 0
	coins_spin.max_value = 999999
	coins_spin.step = 1
	coins_spin.value = data.get("coins", 0)
	coins_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(coins_spin)
	coins_spin.value_changed.connect(func(v: float) -> void: arr[idx]["coins"] = int(v))
	body.add_child(coins_spin)

	# Optional item reward — granted (alongside coins) when the storyboard ends.
	body.add_child(_side_field_label("ITEM REWARD  (OPTIONAL)"))
	var item_values: Array = [""]
	var item_dd: OptionButton = OptionButton.new()
	item_dd.add_item("None")
	for k: String in _all_item_ids():
		item_values.append(k)
		item_dd.add_item(_item_display_name(k))
	item_dd.selected = max(0, item_values.find(str(data.get("item", ""))))
	item_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(item_dd)
	_apply_item_tooltips(item_dd, item_values)
	item_dd.item_selected.connect(func(i: int) -> void: arr[idx]["item"] = item_values[i])
	body.add_child(item_dd)


# A storyboard has no funscript, so the device idles through it unless the player switched on their own
# Storyboard Filler. This is the scene's own version of that stroke — the author's range and tempo, used
# in place of the player's — for a storyboard meant to be paced rather than read: a slow build over a
# set of images, without having to bake them into a video and script it.
#
# Collapsible (_add_switched_group): a storyboard that doesn't drive the device costs one line in the panel
# rather than a screenful of controls to scroll past. TEST drives the real device from here, because a stroke range is not something anyone can judge
# from two numbers.
func _switch_filler(is_on: bool, filler: Dictionary) -> void:
	filler["enabled"] = is_on
	if not is_on:
		_owner.stop_filler_test()


func _make_filler_expander(arr: Array, idx: int, reselect: Callable) -> Control:
	var filler: Dictionary = JourneyData.normalize_storyboard_filler(arr[idx].get("filler", {}))
	# Edited in place from here; the save drops it if it stays off. A node already in that form (a loaded
	# journey is — JourneyData.normalize_node_for_editor) keeps its own dict, so opening writes nothing.
	var stored: Variant = arr[idx].get("filler")
	if stored is Dictionary and (stored as Dictionary).hash() == filler.hash():
		filler = stored
	else:
		arr[idx]["filler"] = filler
	var is_on: bool = bool(filler["enabled"])

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	var body: VBoxContainer = _add_switched_group(
		wrapper,
		_switched_group_key("filler", arr[idx], idx),
		"◍  DEVICE FILLER",
		is_on,
		_switch_filler.bind(filler),
		reselect.bind(idx),
		_owner.stop_filler_test  # a closed group must never leave a device stroking
	)
	if body == null:
		return wrapper

	var hint: Label = Label.new()
	hint.text = "A plain up/down stroke while this storyboard is on screen, at your range and speed instead of the player's."
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)

	body.add_child(_side_field_label("STROKE RANGE"))
	var range_row: HBoxContainer = HBoxContainer.new()
	range_row.add_theme_constant_override("separation", 6)
	body.add_child(range_row)
	var lo_spin: SpinBox = SpinBox.new()
	var hi_spin: SpinBox = SpinBox.new()
	for spin: SpinBox in [lo_spin, hi_spin]:
		spin.min_value = 0
		spin.max_value = 100
		spin.step = 1
		spin.suffix = "%"
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_spin_box(spin)
	lo_spin.value = int(filler["lo"])
	hi_spin.value = int(filler["hi"])
	lo_spin.tooltip_text = UITheme.wrap_tip("Bottom of the stroke")
	hi_spin.tooltip_text = UITheme.wrap_tip("Top of the stroke")
	range_row.add_child(lo_spin)
	range_row.add_child(hi_spin)

	body.add_child(_side_field_label("HALF-STROKE (MS)"))
	var speed_spin: SpinBox = SpinBox.new()
	speed_spin.min_value = JourneyData.FILLER_MIN_HALF_CYCLE
	speed_spin.max_value = JourneyData.FILLER_MAX_HALF_CYCLE
	speed_spin.step = 50
	speed_spin.value = int(filler["half_cycle_ms"])
	speed_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_spin.tooltip_text = UITheme.wrap_tip(
		"One stroke in one direction. Bigger is slower — 2000 is a slow goon, 400 is frantic."
	)
	UITheme.style_spin_box(speed_spin)
	body.add_child(speed_spin)

	var test_btn: Button = Button.new()
	test_btn.text = "■ STOP TEST" if _owner.filler_test_active() else "▶ TEST ON DEVICE"
	test_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(test_btn, UITheme.PURPLE_MID)
	body.add_child(test_btn)

	# Live while testing: a change to any field re-seeds the running stroke, so the numbers can be
	# dialled in against what is actually being felt rather than by stopping and starting.
	var push: Callable = func() -> void:
		var lo: int = mini(int(lo_spin.value), int(hi_spin.value))
		var hi: int = maxi(int(lo_spin.value), int(hi_spin.value))
		filler["lo"] = lo
		filler["hi"] = hi
		filler["half_cycle_ms"] = int(speed_spin.value)
		if _owner.filler_test_active():
			DeviceFiller.set_params(lo, hi, int(speed_spin.value))
	lo_spin.value_changed.connect(func(_v: float) -> void: push.call())
	hi_spin.value_changed.connect(func(_v: float) -> void: push.call())
	speed_spin.value_changed.connect(func(_v: float) -> void: push.call())

	test_btn.pressed.connect(
		func() -> void:
			push.call()
			var running: bool = _owner.toggle_filler_test(
				int(filler["lo"]), int(filler["hi"]), int(filler["half_cycle_ms"])
			)
			test_btn.text = "■ STOP TEST" if running else "▶ TEST ON DEVICE"
	)
	return wrapper


func _make_side_storyboard_editor(arr: Array, idx: int, reselect: Callable) -> Control:
	var sb_data: Dictionary = arr[idx]
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)

	# First, because it is what the author looks for when they come back to this node. Builder-only: a
	# storyboard's on-screen content is its lines, and this never reaches a player.
	col.add_child(_side_field_label("NAME  (FOR YOUR MAP — PLAYERS NEVER SEE IT)"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.text = str(sb_data.get("name", ""))
	name_edit.placeholder_text = "e.g. Intro, The reveal, Bad end"
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(
		func(v: String) -> void:
			arr[idx]["name"] = v
			# The graph caption reads this, so the node relabels as it is typed rather than on reselect.
			_owner._refresh_graph()
			_show_pinned_name()
	)
	col.add_child(name_edit)

	# The two collapsible groups lead, so what an author comes here to edit — the place and the lines —
	# isn't pushed down the panel by settings most scenes never touch.
	col.add_child(
		_make_rewards_group(
			sb_data,
			reselect.bind(idx),
			int(sb_data.get("coins", 0)) != 0 or str(sb_data.get("item", "")) != "",
			func(body: VBoxContainer) -> void: _build_storyboard_awards(body, arr, idx)
		)
	)
	col.add_child(_make_filler_expander(arr, idx, reselect))
	_perf_mark("rewards + filler")

	# The scene's default place. Any line may name a different one; see the per-line picker.
	col.add_child(_make_setting_picker(sb_data))

	col.add_child(_side_section_separator())
	col.add_child(_side_field_label("DEFAULT IMAGE"))
	var img_zone: PanelContainer = DropZoneScript.new()
	img_zone.accepted_extensions = JourneyData.ANIMATED_IMAGE_EXTENSIONS.duplicate()
	img_zone.picker_title = "Select Default Image"
	img_zone.picker_filters = ["*.png,*.jpg,*.jpeg,*.webp ; Image Files"]
	img_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var img_zone_row: HBoxContainer = _make_zone_row(img_zone)
	col.add_child(img_zone_row)
	if sb_data.get("image", "") != "":
		img_zone.call_deferred("set_file", sb_data["image"])
	var sb_rm_btn: Button = _make_row_btn("✕", "REMOVE DEFAULT IMAGE")
	sb_rm_btn.visible = sb_data.get("image", "") != ""
	sb_rm_btn.pressed.connect(
		func() -> void:
			_owner._push_undo()
			arr[idx]["image"] = ""
			img_zone.call_deferred("set_file", "")
			sb_rm_btn.visible = false
	)
	img_zone.file_dropped.connect(
		func(p: String) -> void:
			arr[idx]["image"] = p
			sb_rm_btn.visible = true
	)
	img_zone_row.add_child(sb_rm_btn)

	# Overarching BGM — one looping track under EVERY line (its own volume, separate from line accents).
	col.add_child(_side_section_separator())
	col.add_child(_side_field_label("BACKGROUND MUSIC  (OPTIONAL — LOOPS UNDER ALL LINES)"))
	var bgm_zone: PanelContainer = DropZoneScript.new()
	bgm_zone.accepted_extensions = JourneyAudio.AUDIO_EXTENSIONS.duplicate()
	bgm_zone.picker_title = "Select Background Music"
	bgm_zone.picker_filters = ["*.ogg,*.mp3,*.wav ; Audio Files"]
	bgm_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bgm_zone_row: HBoxContainer = _make_zone_row(bgm_zone)
	col.add_child(bgm_zone_row)
	if str(sb_data.get("bgm", "")) != "":
		bgm_zone.call_deferred("set_file", sb_data["bgm"])
	var bgm_vol: Control = _make_volume_row(
		col, arr[idx], "bgm_volume", 0.6, func() -> String: return str(arr[idx].get("bgm", ""))
	)
	bgm_vol.visible = str(sb_data.get("bgm", "")) != ""
	col.add_child(bgm_vol)
	var bgm_rm_btn: Button = _make_row_btn("✕", "REMOVE MUSIC")
	bgm_rm_btn.visible = str(sb_data.get("bgm", "")) != ""
	bgm_rm_btn.pressed.connect(
		func() -> void:
			arr[idx]["bgm"] = ""
			bgm_zone.call_deferred("set_file", "")
			bgm_rm_btn.visible = false
			bgm_vol.visible = false
	)
	bgm_zone.file_dropped.connect(
		func(p: String) -> void:
			arr[idx]["bgm"] = p
			bgm_rm_btn.visible = p != ""
			bgm_vol.visible = p != ""
	)
	bgm_zone_row.add_child(bgm_rm_btn)
	_perf_mark("setting + image + music")

	col.add_child(_side_section_separator())
	col.add_child(_side_field_label("DIALOGUE LINES"))

	var lines_arr: Array = sb_data.get("lines", [])
	if not sb_data.has("lines"):
		arr[idx]["lines"] = lines_arr

	var lines_col: VBoxContainer = VBoxContainer.new()
	lines_col.add_theme_constant_override("separation", 6)
	col.add_child(lines_col)

	var refresh_self: Callable = func() -> void: reselect.call(idx)

	# One line stands open at a time, and a closed one is a single row: its number, who speaks and how it starts.
	# Only the open line's fields are built. There is a slot to insert a line before every line and one after the
	# last; the ones around the open line and the last one show.
	_story_line_blocks.clear()
	_story_line_slots.clear()
	var open_line: int = mini(int(_open_story_line.get(_shown_node_id, -1)), lines_arr.size() - 1)
	for li in lines_arr.size() + 1:
		var slot: Control = _make_insert_line_btn(lines_arr, li, refresh_self)
		_story_line_slots.append(slot)
		lines_col.add_child(slot)
		if li == lines_arr.size():
			break
		# Every line carried a stage list once its fields had been built; a line left closed still gets one.
		if not ((lines_arr[li] as Dictionary).get("stage", null) is Array):
			lines_arr[li]["stage"] = []
		lines_col.add_child(
			_make_side_storyboard_line_block(lines_arr, li, refresh_self, li == open_line)
		)
	_show_story_line_slots(open_line)

	var paste_btn: Button = Button.new()
	paste_btn.text = "⎘ PASTE LINES"
	paste_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(paste_btn, UITheme.PURPLE_MID)
	paste_btn.pressed.connect(func() -> void: _show_paste_lines_popup(lines_arr, refresh_self))
	col.add_child(paste_btn)
	_perf_mark("%d lines" % lines_arr.size())
	return col


# Opens a popup with a large TextEdit. Each non-empty line of the pasted text
# becomes a new dialogue line. Format: "SPEAKER: text" splits on the first
# colon; lines without a colon become narration (no speaker).
func _show_paste_lines_popup(lines_arr: Array, refresh_storyboard: Callable) -> void:
	var popup: PopupPanel = PopupPanel.new()
	_owner.add_child(popup)

	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = UITheme.PANEL_BG
	panel_style.border_color = UITheme.STORYBOARD
	panel_style.border_width_left = 2
	panel_style.border_width_right = 2
	panel_style.border_width_top = 2
	panel_style.border_width_bottom = 2
	panel_style.content_margin_left = 16
	panel_style.content_margin_right = 16
	panel_style.content_margin_top = 16
	panel_style.content_margin_bottom = 16
	popup.add_theme_stylebox_override("panel", panel_style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	popup.add_child(vbox)

	var hdr: Label = Label.new()
	hdr.text = "// PASTE DIALOGUE LINES //"
	hdr.add_theme_color_override("font_color", UITheme.STORYBOARD)
	hdr.add_theme_font_size_override("font_size", 14)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hdr)

	var hint: Label = Label.new()
	hint.text = "ONE LINE PER DIALOGUE.  FORMAT:  SPEAKER: text  (LINES WITHOUT A COLON BECOME NARRATION.)"
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", 10)
	hint.uppercase = true
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)

	var text_edit: TextEdit = TextEdit.new()
	text_edit.placeholder_text = "ARIA: Hello there.\nThe wind howled outside.\nKAI: It's getting cold."
	text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_edit.size_flags_vertical = Control.SIZE_FILL
	text_edit.custom_minimum_size = Vector2(0, 200)
	text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	UITheme.style_text_edit(text_edit)
	vbox.add_child(text_edit)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(func() -> void: popup.queue_free())
	btn_row.add_child(cancel_btn)

	var apply_btn: Button = Button.new()
	apply_btn.text = "+ APPEND LINES"
	apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(apply_btn, UITheme.PURPLE_MID)
	apply_btn.pressed.connect(
		func() -> void:
			var parsed: Array = _parse_pasted_lines(text_edit.text)
			for line: Dictionary in parsed:
				lines_arr.append(line)
			popup.queue_free()
			refresh_storyboard.call()
	)
	btn_row.add_child(apply_btn)

	popup.popup_centered_clamped(Vector2i(720, 560), 0.9)
	text_edit.grab_focus()


# Parses a pasted multi-line block into dialogue-line dicts.
# Format: "SPEAKER: text" → {speaker: "SPEAKER", text: "text"}.
# Lines without a colon become narration: {speaker: "", text: "<line>"}.
# Blank lines are skipped.
func _parse_pasted_lines(raw: String) -> Array:
	var result: Array = []
	for raw_line in raw.split("\n"):
		var line: String = (raw_line as String).strip_edges()
		if line == "":
			continue
		var colon_idx: int = line.find(":")
		if colon_idx > 0:
			var speaker: String = line.substr(0, colon_idx).strip_edges()
			var text: String = line.substr(colon_idx + 1).strip_edges()
			result.append({"speaker": speaker, "text": text, "image": ""})
		else:
			result.append({"speaker": "", "text": line, "image": ""})
	return result


# ── Storyboard lines: one open at a time ─────────────────────────────────────
const STORY_LINE_SUMMARY_MAX_CHARS: int = 90

# Which line stands open on each storyboard, by node id. -1, or no entry, is every line folded.
var _open_story_line: Dictionary = {}
# The shown storyboard's line blocks, in line order: {header, body, tools, fill, show_title}.
var _story_line_blocks: Array[Dictionary] = []
# Its insert slots: slot i inserts before line i, and the last one adds a line at the end.
var _story_line_slots: Array[Control] = []


# Per-line sub-block for the storyboard side editor: speaker, text (multi-line),
# optional per-line image override, and line move/remove buttons.
func _make_side_storyboard_line_block(
	lines_arr: Array, line_idx: int, refresh_storyboard: Callable, is_open: bool
) -> Control:
	var panel: PanelContainer = _make_list_item_panel()
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)

	var title_row: HBoxContainer = HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	col.add_child(title_row)
	var header: Button = _make_item_header(is_open)
	header.pressed.connect(_open_story_line_block.bind(line_idx))
	title_row.add_child(header)
	var tools: Control = _make_story_line_tools(lines_arr, line_idx, refresh_storyboard)
	tools.visible = is_open
	title_row.add_child(tools)

	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	body.visible = is_open
	col.add_child(body)

	var show_title: Callable = _show_story_line_title.bind(header, lines_arr, line_idx)
	show_title.call()
	var fill: Callable = _fill_story_line_body.bind(body, lines_arr, line_idx, refresh_storyboard)
	if is_open:
		fill.call()
	_story_line_blocks.append(
		{"header": header, "body": body, "tools": tools, "fill": fill, "show_title": show_title}
	)
	return panel


# A line's title: "LINE 2" while it is open, and what it holds while it is closed.
func _show_story_line_title(header: Button, lines_arr: Array, line_idx: int) -> void:
	if bool(header.get_meta(FOLD_OPEN_META, false)):
		header.text = tr("LINE %d") % (line_idx + 1)
		return
	header.text = story_line_summary(lines_arr[line_idx], line_idx)


# A closed line in one row: its number, who speaks, and how it starts.
static func story_line_summary(line: Dictionary, line_idx: int) -> String:
	var speaker: String = str(line.get("speaker", "")).strip_edges()
	var words: String = str(line.get("text", "")).strip_edges().replace("\n", " ")
	if words.length() > STORY_LINE_SUMMARY_MAX_CHARS:
		words = words.left(STORY_LINE_SUMMARY_MAX_CHARS) + "…"
	return (
		"%d  ·  %s  ·  %s"
		% [line_idx + 1, speaker if speaker != "" else "—", words if words != "" else "(empty)"]
	)


# Opens line `index` of the shown storyboard and folds the rest, or folds it when it is the open one. Done in
# place: a rebuild would jump the panel's scroll.
func _open_story_line_block(index: int) -> void:
	if index < 0 or index >= _story_line_blocks.size():
		return
	var opening: bool = not (_story_line_blocks[index]["body"] as Control).visible
	var open_line: int = index if opening else -1
	_open_story_line[_shown_node_id] = open_line
	for i: int in _story_line_blocks.size():
		var block: Dictionary = _story_line_blocks[i]
		var body: VBoxContainer = block["body"]
		var is_open: bool = i == open_line
		if is_open and body.get_child_count() == 0:
			(block["fill"] as Callable).call()
		body.visible = is_open
		(block["tools"] as Control).visible = is_open
		_set_fold_open(is_open, block["header"])
		(block["show_title"] as Callable).call()
	_show_story_line_slots(open_line)
	if opening:
		# The line that was open above this one has just closed, which moves this one up the panel.
		_owner.get_tree().process_frame.connect(
			_scroll_side_panel_to.bind(_story_line_blocks[index]["header"]), CONNECT_ONE_SHOT
		)


# Shows the insert slots around the open line, and the one after the last line.
func _show_story_line_slots(open_line: int) -> void:
	var last: int = _story_line_slots.size() - 1
	for i: int in _story_line_slots.size():
		var is_beside_open: bool = open_line >= 0 and (i == open_line or i == open_line + 1)
		_story_line_slots[i].visible = i == last or is_beside_open


# An open line's move-up, move-down and remove buttons, in its title row.
func _make_story_line_tools(
	lines_arr: Array, line_idx: int, refresh_storyboard: Callable
) -> Control:
	var tools: HBoxContainer = HBoxContainer.new()
	tools.add_theme_constant_override("separation", 4)
	var up: Button = _make_row_btn("↑", "Move this line up", line_idx == 0)
	up.pressed.connect(_move_story_line.bind(lines_arr, line_idx, -1, refresh_storyboard))
	tools.add_child(up)
	var down: Button = _make_row_btn("↓", "Move this line down", line_idx == lines_arr.size() - 1)
	down.pressed.connect(_move_story_line.bind(lines_arr, line_idx, 1, refresh_storyboard))
	tools.add_child(down)
	var remove: Button = _make_row_btn("✕", "Remove this line")
	remove.pressed.connect(_remove_story_line.bind(lines_arr, line_idx, refresh_storyboard))
	tools.add_child(remove)
	return tools


# Swaps a line with the one `step` away (-1 up, 1 down). The moved line stays the open one.
func _move_story_line(
	lines_arr: Array, line_idx: int, step: int, refresh_storyboard: Callable
) -> void:
	var swap_with: int = line_idx + step
	if swap_with < 0 or swap_with >= lines_arr.size():
		return
	var moved: Dictionary = lines_arr[line_idx]
	lines_arr[line_idx] = lines_arr[swap_with]
	lines_arr[swap_with] = moved
	_open_story_line[_shown_node_id] = swap_with
	refresh_storyboard.call()


func _remove_story_line(lines_arr: Array, line_idx: int, refresh_storyboard: Callable) -> void:
	lines_arr.remove_at(line_idx)
	_open_story_line[_shown_node_id] = -1
	refresh_storyboard.call()


# The fields of an open line.
func _fill_story_line_body(
	col: VBoxContainer, lines_arr: Array, line_idx: int, refresh_storyboard: Callable
) -> void:
	var line_data: Dictionary = lines_arr[line_idx]

	col.add_child(_side_field_label("SPEAKER"))
	var speaker_edit: LineEdit = LineEdit.new()
	speaker_edit.placeholder_text = "Speaker (optional)..."
	speaker_edit.text = line_data.get("speaker", "")
	UITheme.style_line_edit(speaker_edit)
	speaker_edit.text_changed.connect(
		func(val: String) -> void: lines_arr[line_idx]["speaker"] = val
	)
	col.add_child(speaker_edit)
	# Cast quick-pick: one chip per character sets the speaker in a click — so a back-and-forth doesn't
	# mean retyping names each line (the "use line above" button never helped there). It also stages the
	# character on their home side the first time they speak. The lit character at runtime is whichever
	# on-stage portrait's name matches this speaker.
	_add_speaker_chips(col, lines_arr, line_idx, speaker_edit, refresh_storyboard)

	# Per-line override of the scene's place — how a storyboard moves the story somewhere else mid-scene.
	# Left as "(none)" the line simply inherits the node's, which is the normal case.
	col.add_child(_make_setting_picker(lines_arr[line_idx]))

	var text_edit: TextEdit = TextEdit.new()
	var dialogue_row: HBoxContainer = HBoxContainer.new()
	var dialogue_label: Label = _side_field_label("DIALOGUE")
	dialogue_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dialogue_row.add_child(dialogue_label)
	dialogue_row.add_child(_insert_number_button(text_edit, lines_arr[line_idx]))
	col.add_child(dialogue_row)
	text_edit.placeholder_text = "Dialogue text..."
	text_edit.text = line_data.get("text", "")
	text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	UITheme.style_text_edit(text_edit)
	_fit_text_box_to_its_text(text_edit, DIALOGUE_MIN_LINES, DIALOGUE_MAX_LINES)
	text_edit.text_changed.connect(func() -> void: lines_arr[line_idx]["text"] = text_edit.text)
	col.add_child(text_edit)

	# Persistent stage: the list of characters on screen this line, each with a chosen portrait +
	# position. Carries forward from the line above (set when a line is inserted), so a back-and-forth
	# only changes the speaker chip. Shown only when the journey has a cast.
	_add_stage_editor(col, lines_arr, line_idx, refresh_storyboard)

	col.add_child(_side_field_label("BACKGROUND (THIS LINE, OPTIONAL)"))
	var img_zone: PanelContainer = DropZoneScript.new()
	img_zone.accepted_extensions = JourneyData.ANIMATED_IMAGE_EXTENSIONS.duplicate()
	img_zone.picker_title = "Select Background for Line %d" % (line_idx + 1)
	img_zone.picker_filters = ["*.png,*.jpg,*.jpeg,*.webp ; Image Files"]
	var img_row: HBoxContainer = _make_zone_row(img_zone)
	col.add_child(img_row)
	if line_data.get("image", "") != "":
		img_zone.call_deferred("set_file", line_data["image"])
	# "Use background from line above" — offered on every line except the first.
	if line_idx > 0:
		var use_above: Button = _make_row_btn("↑", "USE BACKGROUND FROM LINE ABOVE")
		use_above.pressed.connect(
			func() -> void:
				var prev_image: String = lines_arr[line_idx - 1].get("image", "")
				if prev_image == "":
					return
				img_zone.set_file(prev_image)  # emits file_dropped → updates dict + remove button
		)
		img_row.add_child(use_above)
	var line_rm_btn: Button = _make_row_btn("✕", "REMOVE BACKGROUND")
	line_rm_btn.visible = line_data.get("image", "") != ""
	line_rm_btn.pressed.connect(
		func() -> void:
			_owner._push_undo()
			lines_arr[line_idx]["image"] = ""
			img_zone.call_deferred("set_file", "")
			line_rm_btn.visible = false
	)
	img_zone.file_dropped.connect(
		func(p: String) -> void:
			lines_arr[line_idx]["image"] = p
			line_rm_btn.visible = p != ""
	)
	img_row.add_child(line_rm_btn)

	col.add_child(_side_field_label("LINE AUDIO (OPTIONAL)"))
	var audio_zone: PanelContainer = DropZoneScript.new()
	audio_zone.accepted_extensions = JourneyAudio.AUDIO_EXTENSIONS.duplicate()
	audio_zone.picker_title = "Select Audio for Line %d" % (line_idx + 1)
	audio_zone.picker_filters = ["*.ogg,*.mp3,*.wav ; Audio Files"]
	var audio_row: HBoxContainer = _make_zone_row(audio_zone)
	col.add_child(audio_row)
	if line_data.get("audio", "") != "":
		audio_zone.call_deferred("set_file", line_data["audio"])
	var audio_loop_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(audio_loop_toggle)
	audio_loop_toggle.text = "LOOP THIS AUDIO"
	audio_loop_toggle.add_theme_font_size_override("font_size", 11)
	audio_loop_toggle.button_pressed = bool(line_data.get("audio_loop", false))
	audio_loop_toggle.visible = line_data.get("audio", "") != ""
	audio_loop_toggle.toggled.connect(
		func(on: bool) -> void: lines_arr[line_idx]["audio_loop"] = on
	)
	col.add_child(audio_loop_toggle)
	var audio_duck_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(audio_duck_toggle)
	audio_duck_toggle.text = "LOWER MUSIC WHILE IT PLAYS"
	audio_duck_toggle.add_theme_font_size_override("font_size", 11)
	audio_duck_toggle.button_pressed = bool(line_data.get("audio_duck", false))
	audio_duck_toggle.visible = line_data.get("audio", "") != ""
	audio_duck_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"For a voiced line. The music steps back while this audio plays and comes straight back "
				+ "afterwards — whichever music it is, the journey's, the setting's or this storyboard's. "
				+ "Leave it off for a sound effect: a thud or a gunshot should land ON the music, not "
				+ "instead of it."
			)
		)
	)
	audio_duck_toggle.toggled.connect(
		func(on: bool) -> void: lines_arr[line_idx]["audio_duck"] = on
	)
	col.add_child(audio_duck_toggle)
	var audio_vol: Control = _make_volume_row(
		col,
		lines_arr[line_idx],
		"audio_volume",
		1.0,
		func() -> String: return str(lines_arr[line_idx].get("audio", ""))
	)
	audio_vol.visible = line_data.get("audio", "") != ""
	col.add_child(audio_vol)
	var audio_rm_btn: Button = _make_row_btn("✕", "REMOVE AUDIO")
	audio_rm_btn.visible = line_data.get("audio", "") != ""
	audio_rm_btn.pressed.connect(
		func() -> void:
			lines_arr[line_idx]["audio"] = ""
			audio_zone.call_deferred("set_file", "")
			audio_rm_btn.visible = false
			audio_loop_toggle.visible = false
			audio_duck_toggle.visible = false
			audio_vol.visible = false
	)
	audio_zone.file_dropped.connect(
		func(p: String) -> void:
			lines_arr[line_idx]["audio"] = p
			audio_rm_btn.visible = p != ""
			audio_loop_toggle.visible = p != ""
			audio_duck_toggle.visible = p != ""
			audio_vol.visible = p != ""
	)
	audio_row.add_child(audio_rm_btn)


# Cast quick-pick chips: one button per named character. A click sets this line's speaker AND, the
# first time they speak, adds them to the stage at their default position + portrait (non-destructive —
# see JourneyData.stage_with_speaker). Already-staged characters just get set as the speaker. No cast →
# nothing added. `refresh` re-renders the line block when a chip changes the stage.
func _add_speaker_chips(
	col: VBoxContainer, lines_arr: Array, line_idx: int, speaker_edit: LineEdit, refresh: Callable
) -> void:
	var named: Array = []
	for c: Variant in _owner._journey_characters:
		if c is Dictionary and str((c as Dictionary).get("name", "")).strip_edges() != "":
			named.append(c)
	if named.is_empty():
		return
	var flow: HFlowContainer = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	for c: Dictionary in named:
		var cname: String = str(c.get("name", "")).strip_edges()
		var cid: String = str(c.get("id", ""))
		var chip: Button = Button.new()
		chip.text = cname
		chip.focus_mode = Control.FOCUS_NONE
		chip.add_theme_font_size_override("font_size", 10)
		UITheme.style_button_subtle(chip, UITheme.PURPLE_MID)
		chip.pressed.connect(
			func() -> void:
				lines_arr[line_idx]["speaker"] = cname
				speaker_edit.text = cname
				# Bring them on stage on their first line; re-render so the STAGE rows reflect it. A
				# no-op (already staged) skips the rebuild — the back-and-forth case just sets speaker.
				if _auto_stage_speaker(lines_arr, line_idx, cid):
					refresh.call()
		)
		flow.add_child(chip)
	col.add_child(flow)


# Non-destructive first-entrance staging (JourneyData.stage_with_speaker) using the character's default
# position + portrait. Returns true only when a character was actually added (so the caller re-renders).
func _auto_stage_speaker(lines_arr: Array, line_idx: int, cid: String) -> bool:
	var chr: Dictionary = _character_by_id(cid)
	var cur: Array = lines_arr[line_idx].get("stage", [])
	if not (cur is Array):
		cur = []
	var updated: Array = JourneyData.stage_with_speaker(
		cur,
		cid,
		JourneyData.character_default_placement(chr),
		JourneyData.character_default_portrait(chr)
	)
	lines_arr[line_idx]["stage"] = updated
	return updated.size() > cur.size()


func _character_by_id(id: String) -> Dictionary:
	for c: Variant in _owner._journey_characters:
		if c is Dictionary and str((c as Dictionary).get("id", "")) == id:
			return c
	return {}


# Per-line STAGE editor: a list of on-stage entries (character + portrait + position), plus an add
# button. Carries forward from the previous line (done at insert time). No cast + no stage → skipped.
func _add_stage_editor(
	col: VBoxContainer, lines_arr: Array, line_idx: int, refresh: Callable
) -> void:
	var cast: Array = _owner._journey_characters
	if not (lines_arr[line_idx].get("stage", null) is Array):
		lines_arr[line_idx]["stage"] = []
	var stage: Array = lines_arr[line_idx]["stage"]
	if cast.is_empty() and stage.is_empty():
		return
	col.add_child(_side_field_label("STAGE  (characters over the background)"))
	for i: int in stage.size():
		col.add_child(_make_stage_entry_row(lines_arr, line_idx, i, refresh))
	if not cast.is_empty():
		var add_btn: Button = Button.new()
		add_btn.text = "＋ ADD TO STAGE"
		add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button_subtle(add_btn, UITheme.PURPLE_MID)
		add_btn.pressed.connect(
			func() -> void:
				stage.append({"character": str((cast[0] as Dictionary).get("id", ""))})
				refresh.call()
		)
		col.add_child(add_btn)


# One stage entry: pick the character, then their portrait (expression) and position — both drawn from
# that character's own lists, with "(default)" = their first. Changing the character refills the row.
func _make_stage_entry_row(
	lines_arr: Array, line_idx: int, entry_idx: int, refresh: Callable
) -> Control:
	var entry: Dictionary = (lines_arr[line_idx]["stage"] as Array)[entry_idx]
	var chr: Dictionary = _character_by_id(str(entry.get("character", "")))

	var panel: PanelContainer = PanelContainer.new()
	var ps: StyleBoxFlat = StyleBoxFlat.new()
	ps.bg_color = UITheme.PANEL_BG
	ps.set_corner_radius_all(UITheme.CORNER_RADIUS)
	ps.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", ps)
	var box: VBoxContainer = panel_col(panel)

	# Character + remove.
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	var char_dd: OptionButton = OptionButton.new()
	char_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var char_vals: Array = []
	for c: Variant in _owner._journey_characters:
		if c is Dictionary:
			char_vals.append(str((c as Dictionary).get("id", "")))
			var nm: String = str((c as Dictionary).get("name", "")).strip_edges()
			char_dd.add_item(nm if nm != "" else "(unnamed)")
	var csel: int = char_vals.find(str(entry.get("character", "")))
	if csel < 0:
		char_vals.append(str(entry.get("character", "")))
		char_dd.add_item("⚠ (missing)")
		csel = char_vals.size() - 1
	char_dd.selected = maxi(0, csel)
	UITheme.style_option_button(char_dd)
	char_dd.item_selected.connect(
		func(i: int) -> void:
			entry["character"] = str(char_vals[i])
			entry.erase("portrait")  # the new character's options differ — reset to defaults
			entry.erase("placement")
			refresh.call()
	)
	top.add_child(char_dd)
	var rm: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	rm.pressed.connect(
		func() -> void:
			(lines_arr[line_idx]["stage"] as Array).remove_at(entry_idx)
			refresh.call()
	)
	top.add_child(rm)
	box.add_child(top)

	# Portrait + position, from the chosen character's own lists ("(default)" = first).
	box.add_child(
		_stage_entry_dropdown(
			entry, "portrait", chr.get("portraits", []), "Expression", "default (first)"
		)
	)
	box.add_child(
		_stage_entry_dropdown(
			entry, "placement", chr.get("placements", []), "Position", "default (first)"
		)
	)
	(
		box
		. add_child(
			_stage_motion_dropdown(
				entry,
				"enter",
				"Enter/react",
				"Plays when this character arrives on this line, or when their expression changes on it."
			)
		)
	)
	box.add_child(
		_stage_motion_dropdown(
			entry, "exit", "Exit", "Plays when this character leaves the stage after this line."
		)
	)
	return panel


# A labelled dropdown of the cast's shared animations (CastMotion), writing to entry[key]. A Cut, the default, is
# stored as nothing at all.
func _stage_motion_dropdown(entry: Dictionary, key: String, label: String, tip: String) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lbl: Label = Label.new()
	lbl.text = label
	lbl.custom_minimum_size = Vector2(72, 0)
	lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	lbl.add_theme_font_size_override("font_size", 11)
	row.add_child(lbl)
	var dd: OptionButton = OptionButton.new()
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for motion: String in CastMotion.ALL:
		dd.add_item(CastMotion.NAMES[motion])
	dd.selected = maxi(
		0, CastMotion.ALL.find(CastMotion.normalize(entry.get(key, ""), CastMotion.CUT))
	)
	dd.tooltip_text = UITheme.wrap_tip(tip)
	UITheme.style_option_button(dd)
	dd.item_selected.connect(
		func(i: int) -> void:
			if CastMotion.ALL[i] == CastMotion.CUT:
				entry.erase(key)
			else:
				entry[key] = CastMotion.ALL[i]
	)
	row.add_child(dd)
	return row


# A labelled dropdown over a character's portraits/placements, writing the picked id to entry[key]
# ("" / omitted = the default first). `options` are {id, name} dicts.
func _stage_entry_dropdown(
	entry: Dictionary, key: String, options: Array, label: String, default_label: String
) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lbl: Label = Label.new()
	lbl.text = label
	lbl.custom_minimum_size = Vector2(72, 0)
	lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	lbl.add_theme_font_size_override("font_size", 11)
	row.add_child(lbl)

	var dd: OptionButton = OptionButton.new()
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var values: Array = [""]  # index → id ("" = default)
	dd.add_item("(%s)" % default_label)
	for o: Variant in options:
		if o is Dictionary:
			values.append(str((o as Dictionary).get("id", "")))
			var nm: String = str((o as Dictionary).get("name", "")).strip_edges()
			dd.add_item(nm if nm != "" else "(unnamed)")
	dd.selected = maxi(0, values.find(str(entry.get(key, ""))))
	UITheme.style_option_button(dd)
	dd.item_selected.connect(
		func(i: int) -> void:
			var id: String = str(values[i])
			if id == "":
				entry.erase(key)
			else:
				entry[key] = id
	)
	row.add_child(dd)
	return row


# Keeps a text box as tall as what is typed in it, between `min_lines` and `max_lines` of text, so a few
# sentences are read whole and only a long text scrolls.
func _fit_text_box_to_its_text(text_box: TextEdit, min_lines: int, max_lines: int) -> void:
	var fit: Callable = _size_text_box_to_its_text.bind(text_box, min_lines, max_lines)
	text_box.text_changed.connect(fit)
	text_box.resized.connect(fit)  # its width decides where the lines wrap
	fit.call()


func _size_text_box_to_its_text(text_box: TextEdit, min_lines: int, max_lines: int) -> void:
	var shown_lines: int = 0
	for line: int in text_box.get_line_count():
		shown_lines += text_box.get_line_wrap_count(line) + 1
	var frame_height: float = text_box.get_theme_stylebox("normal").get_minimum_size().y
	var height: float = (
		clampi(shown_lines, min_lines, max_lines) * text_box.get_line_height() + frame_height
	)
	if not is_equal_approx(text_box.custom_minimum_size.y, height):
		text_box.custom_minimum_size.y = height


# The "insert a new line here" button placed between line blocks in the storyboard editor. Lighter than the
# lines around it, but lettered and edged clearly enough to be found without hunting for it.
func _make_insert_line_btn(lines_arr: Array, insert_at: int, refresh: Callable) -> Control:
	var btn: Button = Button.new()
	btn.text = "╋  INSERT LINE"
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 28)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_override("font", UITheme.button_font())
	btn.add_theme_font_size_override("font_size", ROW_BTN_FONT_SIZE)

	var c: Color = UITheme.PURPLE_BRIGHT

	var s_n: StyleBoxFlat = StyleBoxFlat.new()
	s_n.bg_color = Color(c.r, c.g, c.b, 0.08)
	s_n.border_color = Color(c.r, c.g, c.b, 0.6)
	s_n.border_width_left = 1
	s_n.border_width_right = 1
	s_n.border_width_top = 1
	s_n.border_width_bottom = 1
	s_n.content_margin_top = 2
	s_n.content_margin_bottom = 2
	s_n.set_corner_radius_all(UITheme.CORNER_RADIUS)
	btn.add_theme_stylebox_override("normal", s_n)

	var s_h: StyleBoxFlat = s_n.duplicate()
	s_h.bg_color = Color(c.r, c.g, c.b, 0.15)
	s_h.border_color = c
	btn.add_theme_stylebox_override("hover", s_h)

	var s_p: StyleBoxFlat = s_n.duplicate()
	s_p.bg_color = Color(c.r, c.g, c.b, 0.28)
	btn.add_theme_stylebox_override("pressed", s_p)
	btn.add_theme_stylebox_override("focus", UITheme.focus_ring_style())

	btn.add_theme_color_override("font_color", UITheme.PURPLE_TEXT)
	btn.add_theme_color_override("font_hover_color", UITheme.WHITE_SOFT)
	btn.add_theme_color_override("font_pressed_color", c)

	btn.pressed.connect(
		func() -> void:
			# Carry the stage forward from the line above (persistent-stage default), so a new line in a
			# back-and-forth keeps the same characters and the author only sets who's now speaking.
			var carried: Array = []
			if insert_at > 0 and insert_at - 1 < lines_arr.size():
				var prev: Variant = lines_arr[insert_at - 1].get("stage", [])
				if prev is Array:
					carried = (prev as Array).duplicate(true)
					# Their exit carries on; an entrance belongs to the line it was set on. A held pose
					# (Silhouette, Lean in) carries too: a hold lasts only while each line keeps it, so a
					# line inserted mid-hold would otherwise break it.
					for kept: Variant in carried:
						if (
							kept is Dictionary
							and not CastMotion.holds(
								CastMotion.normalize(
									(kept as Dictionary).get("enter", ""), CastMotion.CUT
								)
							)
						):
							(kept as Dictionary).erase("enter")
			var new_line: Dictionary = {"speaker": "", "text": "", "image": ""}
			if not carried.is_empty():
				new_line["stage"] = carried
			lines_arr.insert(insert_at, new_line)
			_open_story_line[_shown_node_id] = insert_at
			refresh.call()
	)
	return btn


# Adds a labeled integer SpinBox to `container` that writes its value back to
# paths_arr[pi][key]. Shared by the per-path weight / cost / threshold fields.
func _add_path_int_field(
	container: VBoxContainer, paths_arr: Array, pi: int, key: String, label: String, max_value: int
) -> void:
	container.add_child(_side_field_label(label))
	var spin: SpinBox = SpinBox.new()
	spin.min_value = 0
	spin.max_value = max_value
	spin.step = 1
	spin.value = int(paths_arr[pi].get(key, 0))
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(spin)
	spin.value_changed.connect(func(v: float) -> void: paths_arr[pi][key] = int(v))
	container.add_child(spin)


# Adds a "required item" label + dropdown (with a None/free option) to `container`,
# writing the chosen item id (or "" for none) to paths_arr[pi].required_item.
# Shared by Sacrifice (consumed) and item-Conditional (checked).
func _add_required_item_field(
	container: VBoxContainer, paths_arr: Array, pi: int, path: Dictionary, label: String
) -> void:
	container.add_child(_side_field_label(label))
	var values: Array = [""]
	var item_ids: Array = _all_item_ids()
	var dd: OptionButton = OptionButton.new()
	dd.add_item("None (free)")
	for k: String in item_ids:
		values.append(k)
		dd.add_item(_item_display_name(k))
	dd.selected = max(0, values.find(str(path.get("required_item", ""))))
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(dd)
	_apply_item_tooltips(dd, values)
	dd.item_selected.connect(func(i: int) -> void: paths_arr[pi]["required_item"] = values[i])
	container.add_child(dd)


# Short human description of a fork resolution type for the editor.
func _fork_resolution_hint(
	resolution: String, metric: String, decider: String, pick: String
) -> String:
	match resolution:
		"choice":
			return "The player picks a path."
		"random":
			return "The game picks a path at random, weighted by each path's weight (reveal shown)."
		"conditional":
			if decider == "player":
				match metric:
					"score":
						return "The player picks — but only paths whose score threshold the last round met are selectable (plus the default, always available)."
					"coins":
						return "The player picks — but only paths whose coin threshold the balance meets are selectable (plus the default). Coins are NOT spent."
					"item":
						return "The player picks — but only paths whose required item the player owns are selectable (plus the default). The item is NOT consumed."
					"flag":
						return "The player picks — but only paths whose required flag is set are selectable (plus the default)."
				return "The player picks among the paths they qualify for (plus the default)."
			var which: String = "at random"
			if pick == ForkResolver.PICK_HIGHEST:
				which = (
					"taking the one with the highest threshold"
					if ForkResolver.THRESHOLD_METRICS.has(metric)
					else "taking the one highest in the list"
				)
			match metric:
				"score":
					return (
						"The game auto-picks one of the paths whose score threshold the last round met, %s, else the default path."
						% which
					)
				"coins":
					return (
						"The game auto-picks one of the paths whose coin threshold the player's balance meets, %s, else the default path. Coins are NOT spent."
						% which
					)
				"counter":
					return (
						"The game auto-picks one of the paths whose counter reaches its threshold, %s, else the default path."
						% which
					)
				"item":
					return (
						"The game auto-picks one of the paths whose required item the player owns, %s (a pure check — the item is NOT consumed), else the default path."
						% which
					)
				"flag":
					return (
						"The game auto-picks one of the paths whose required flag is set (by a node played or a choice taken earlier), %s, else the default path."
						% which
					)
		"sacrifice":
			return "The player picks a path and spends its cost — coins and/or an item (e.g. a Key), both consumed. Paths they can't afford are disabled, so include at least one free (0 coins, item None) path."
	return ""


# ── Extra axes expander ──────────────────────────────────────────────────────


# Collapsed "▶ EXTRA AXES (SERIAL ONLY)" expander with one DropZone per axis.
# Serial-only: Buttplug devices ignore all secondary axes.
func _make_axis_expander(arr: Array, idx: int) -> Control:
	# Ensure the dict key exists.
	if not arr[idx].has("axis_scripts"):
		arr[idx]["axis_scripts"] = {}

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	var header: Button = _make_fold_header("⇅  EXTRA AXES  (SERIAL ONLY)", false)
	wrapper.add_child(
		_make_fold_row(header, _count_summary(_filled_count(arr[idx]["axis_scripts"])))
	)

	var axes_panel: VBoxContainer = VBoxContainer.new()
	axes_panel.add_theme_constant_override("separation", 6)
	var axes_body: PanelContainer = _wrap_group_body(axes_panel)
	axes_body.visible = false
	wrapper.add_child(axes_body)

	# The five drop zones are filled in the first time the group opens. It always starts closed, so
	# building them up front put five hidden zones on every round (and every pool encounter) per click.
	header.toggled.connect(
		func(pressed: bool) -> void:
			if pressed and axes_panel.get_child_count() == 0:
				_fill_axis_zones(axes_panel, arr, idx)
			axes_body.visible = pressed
			_set_fold_summary(header, _count_summary(_filled_count(arr[idx]["axis_scripts"])))
	)

	return wrapper


# The EXTRA AXES group's contents: one drop zone per secondary axis, each with its remove button.
func _fill_axis_zones(axes_panel: VBoxContainer, arr: Array, idx: int) -> void:
	(
		axes_panel
		. add_child(
			_side_hint(
				"Secondary-axis .funscript files for T-code SR6 / OSR2+ devices. Serial output only: ignored for Buttplug."
			)
		)
	)

	for info: Dictionary in EXTRA_AXES_INFO:
		var axis: String = info["axis"]
		axes_panel.add_child(_side_field_label(info["label"]))
		var zone: PanelContainer = DropZoneScript.new()
		zone.accepted_extensions = JourneyData.FUNSCRIPT_EXTENSIONS.duplicate()
		zone.picker_title = "Select %s Funscript" % axis
		zone.picker_filters = ["*.funscript,*.json ; Funscript Files", "*.* ; All Files"]
		zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var current_path: String = (arr[idx]["axis_scripts"] as Dictionary).get(axis, "")
		# Zone + inline ✕ remove (disabled until this axis is set).
		var rm: Button = UITheme.make_icon_btn("✕", current_path == "", UITheme.PURPLE_MID)
		rm.tooltip_text = UITheme.wrap_tip(tr("Remove %s funscript") % axis)
		rm.pressed.connect(func() -> void: zone.set_file(""))
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.add_child(zone)
		row.add_child(rm)
		axes_panel.add_child(row)
		if current_path != "":
			zone.call_deferred("set_file", current_path, false)
		# Capture axis in closure.
		var captured_axis: String = axis
		zone.file_dropped.connect(
			func(p: String) -> void:
				rm.disabled = (p == "")
				if p == "":
					(arr[idx]["axis_scripts"] as Dictionary).erase(captured_axis)
				else:
					arr[idx]["axis_scripts"][captured_axis] = p
		)


# ── Vibrator channel expander ────────────────────────────────────────────────


# Collapsed "▶ VIBRATOR SCRIPTS (BUTTPLUG ONLY)" expander with one DropZone per
# vibration channel. Accepts .vib1 / .vib2 funscripts for multi-motor devices.
# When only vib1 is provided and the device has 2+ channels, FunscriptPlayer
# mirrors it automatically — no need to fill both unless you want distinct patterns.
func _make_vib_expander(arr: Array, idx: int) -> Control:
	# Ensure the dict key exists.
	if not arr[idx].has("vib_scripts"):
		arr[idx]["vib_scripts"] = {}

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	var header: Button = _make_fold_header("≋  VIBRATOR SCRIPTS  (BUTTPLUG ONLY)", false)
	wrapper.add_child(
		_make_fold_row(header, _count_summary(_filled_count(arr[idx]["vib_scripts"])))
	)

	var vib_panel: VBoxContainer = VBoxContainer.new()
	vib_panel.add_theme_constant_override("separation", 6)
	var vib_body: PanelContainer = _wrap_group_body(vib_panel)
	vib_body.visible = false
	wrapper.add_child(vib_body)

	# Filled in on first open, as EXTRA AXES is: it always starts closed.
	header.toggled.connect(
		func(pressed: bool) -> void:
			if pressed and vib_panel.get_child_count() == 0:
				_fill_vib_zones(vib_panel, arr, idx)
			vib_body.visible = pressed
			_set_fold_summary(header, _count_summary(_filled_count(arr[idx]["vib_scripts"])))
	)

	return wrapper


# The VIBRATOR SCRIPTS group's contents: one drop zone per vibration channel, each with its remove button.
func _fill_vib_zones(vib_panel: VBoxContainer, arr: Array, idx: int) -> void:
	(
		vib_panel
		. add_child(
			_side_hint(
				"Per-channel funscripts for multi-motor vibrators (e.g. We-Vibe, Lovense Nora). Leave empty to use the main funscript for all channels."
			)
		)
	)

	for info: Dictionary in VIB_CHANNELS_INFO:
		var ch_key: String = info["key"]
		vib_panel.add_child(_side_field_label(info["label"]))
		var zone: PanelContainer = DropZoneScript.new()
		zone.accepted_extensions = JourneyData.FUNSCRIPT_EXTENSIONS.duplicate()
		zone.picker_title = "Select %s Funscript" % ch_key.to_upper()
		zone.picker_filters = ["*.funscript,*.json ; Funscript Files", "*.* ; All Files"]
		zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var current_path: String = (arr[idx]["vib_scripts"] as Dictionary).get(ch_key, "")
		# Zone + inline ✕ remove (disabled until this channel is set).
		var rm: Button = UITheme.make_icon_btn("✕", current_path == "", UITheme.PURPLE_MID)
		rm.tooltip_text = UITheme.wrap_tip(tr("Remove %s funscript") % ch_key.to_upper())
		rm.pressed.connect(func() -> void: zone.set_file(""))
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.add_child(zone)
		row.add_child(rm)
		vib_panel.add_child(row)
		if current_path != "":
			zone.call_deferred("set_file", current_path, false)
		# Capture key in closure.
		var captured_key: String = ch_key
		zone.file_dropped.connect(
			func(p: String) -> void:
				rm.disabled = (p == "")
				if p == "":
					(arr[idx]["vib_scripts"] as Dictionary).erase(captured_key)
				else:
					arr[idx]["vib_scripts"][captured_key] = p
		)


# ── Checkpoint toggle ───────────────────────────────────────────────────────


# Author-marked save point. When this round starts during play, the game shows
# a CHECKPOINT REACHED banner offering Save & Quit so the player can resume the
# run later. Works on any round type, including bosses — the banner is shown
# before the boss intro card, so the player can save out before committing.
# A "WARMUP ROUND" toggle. A warmup plays like any other round — full payout if completed — but
# offers the player a free ⏭ SKIP button. Use for opening/easing rounds a returning player may
# not want again.
func _make_warmup_toggle(arr: Array, idx: int) -> Control:
	if not arr[idx].has("is_warmup"):
		arr[idx]["is_warmup"] = false

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)
	wrapper.add_child(
		_make_switch_row(
			"WARMUP ROUND",
			bool(arr[idx]["is_warmup"]),
			func(is_on: bool) -> void: arr[idx]["is_warmup"] = is_on
		)
	)
	(
		wrapper
		. add_child(
			_side_hint(
				"Players get a free skip button on this round. Completing it pays out normally; skipping pays nothing and is marked on the end-screen route."
			)
		)
	)
	return wrapper


# ── Boss round expander ──────────────────────────────────────────────────────

# Probed video durations, keyed by source path. ffprobe is a subprocess, and the side panel rebuilds on
# every selection — without this the encounter button would shell out each time.
var _clock_probe_cache: Dictionary = {}


# The round's length in ms — the clock the encounter's events are placed against. Tried in the order
# that matches what actually plays: the VIDEO first (the runtime scheduler measures against
# `_video.get_stream_length()`), then the saved `length_ms`, then the funscript's own span.
#
# `length_ms` alone is not enough: the save WRITES it, so an unsaved round has none, and gating on it
# left the button greyed out for every round the author had not saved yet.
func _round_clock_ms(data: Dictionary) -> int:
	var video: String = str(data.get("video_path", ""))
	if video != "":
		if _clock_probe_cache.has(video):
			return int(_clock_probe_cache[video])
		var seconds: float = MediaPoolService.probe_duration_seconds(video)
		var ms: int = int(round(seconds * 1000.0))
		_clock_probe_cache[video] = ms
		if ms > 0:
			return ms
	var saved: int = int(data.get("length_ms", 0))
	if saved > 0:
		return saved
	return int(
		JourneyData.read_funscript_stats(str(data.get("funscript_path", ""))).get("length_ms", 0)
	)


# Opens the encounter editor for this round, and reports what it already holds so the author can see at
# a glance whether one is authored. The round's VIDEO LENGTH is the clock the editor places events
# against; without one, end-anchored events could not be resolved, so the button says so rather than
# opening an editor that would quietly mis-place them.
# One boss-chrome switch. Absent means ON, matching the runtime's own default, so an existing journey
# keeps its chrome without needing a re-save to write the key.
func _make_chrome_toggle(arr: Array, idx: int, key: String, label: String, tip: String) -> Control:
	var toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(toggle)
	toggle.text = label
	toggle.add_theme_font_size_override("font_size", 12)
	toggle.tooltip_text = UITheme.wrap_tip(tip)
	toggle.button_pressed = bool(arr[idx].get(key, true))
	toggle.toggled.connect(func(pressed: bool) -> void: arr[idx][key] = pressed)
	return toggle


# Whether "I came" is offered in the round being edited — its own aftercare link, or a journey default.
# Feeds the encounter editor's note on give-in endings.
func _round_offers_finish() -> bool:
	var own: String = JourneyGraph.aftercare_of(_owner._graph_model, _shown_node_id)
	return own != "" or _owner._journey_finish_node != ""


# The round's authored encounter, type-checked. Read fresh every time it is needed.
func _round_timeline(data: Dictionary) -> Dictionary:
	var raw: Variant = data.get("timeline", {})
	return raw if raw is Dictionary else {}


# What the author should know about the round's length before editing its encounter, or "".
#
# A cut made in PREVIEW & CUT is only baked into the round's media when the journey is saved, so until
# then the encounter is placed against the full, uncut clip. And an encounter saved against one length
# and then cut lands its events somewhere else — nothing moves them, so the author has to look.
func _encounter_length_notice(round_data: Dictionary, length_ms: int) -> String:
	if not JourneyData.normalize_segments(round_data).is_empty():
		return (
			"This round has a cut that isn't applied yet. The boss fight shows the full video until you "
			+ "save the journey."
		)
	var built_for: int = int(_round_timeline(round_data).get("built_for_ms", 0))
	if built_for > 0 and absi(built_for - length_ms) > ENCOUNTER_LENGTH_TOLERANCE_MS:
		return (
			"This round's length changed after its boss fight was built (%s → %s). Check the event timing."
			% [_clock_text(built_for), _clock_text(length_ms)]
		)
	return ""


# Re-encoding the same clip can shift its probed length by a frame or two; that is not a cut.
const ENCOUNTER_LENGTH_TOLERANCE_MS: int = 500

# A pool entry's WEIGHT tooltip, shared by the label, its chance readout and the field.
const POOL_WEIGHT_TIP: String = "How often this encounter is rolled compared with the others: an encounter with weight 2 comes up twice as often as one with weight 1."


func _clock_text(ms: int) -> String:
	var seconds: int = roundi(ms / 1000.0)
	return "%d:%02d" % [seconds / 60, seconds % 60]


func _make_encounter_button(arr: Array, idx: int) -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	var button: Button = Button.new()
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var count: int = (_round_timeline(arr[idx]).get("events", []) as Array).size()
	button.text = "◆ EDIT BOSS FIGHT  (%d)" % count if count > 0 else "◆ BUILD BOSS FIGHT"
	UITheme.style_button(button, UITheme.PURPLE_BRIGHT)

	var length_ms: int = _round_clock_ms(arr[idx])
	if length_ms <= 0:
		button.disabled = true
		button.tooltip_text = (
			UITheme
			. wrap_tip(
				"Add this round's video (or its funscript) first — the boss fight is placed against the round's length."
			)
		)
		column.add_child(button)
		return column

	column.add_child(button)
	var notice: String = _encounter_length_notice(arr[idx], length_ms)
	if notice != "":
		var note: Label = _side_hint(notice)
		note.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
		column.add_child(note)

	button.pressed.connect(
		func() -> void:
			# A Node, so the tree owns it: open() parents it to the builder and closing frees it along
			# with its modal, preview stage and any running device test.
			var editor: BossTimelineEditor = BossTimelineEditor.new()
			editor.saved.connect(
				func(edited: Dictionary) -> void:
					# Dropped entirely when it would do nothing, matching what the save does, so an
					# emptied encounter leaves no dead block behind on the round.
					if RoundTimeline.is_empty(edited):
						arr[idx].erase("timeline")
					else:
						edited["built_for_ms"] = length_ms
						arr[idx]["timeline"] = edited
					# Relabel BEFORE refreshing: _refresh_graph can rebuild this panel, which frees the
					# very button being captured here — writing to it afterwards is a use-after-free.
					# Guarded as well, since a rebuild can also be triggered from elsewhere while the
					# encounter modal is open.
					if is_instance_valid(button):
						button.text = (
							tr("◆ EDIT BOSS FIGHT  (%d)")
							% (edited.get("events", []) as Array).size()
						)
					_owner._refresh_graph()
			)
			# The video and funscript drive the preview stage and the timeline's sync reference.
			(
				editor
				. open(
					_owner,
					# Re-read at CLICK time, not when the button was built: saving an encounter replaces the
					# round's timeline dict, and a value captured at build time would reopen the old one —
					# which looked exactly like the edits had been lost.
					_round_timeline(arr[idx]),
					length_ms,
					str(arr[idx].get("video_path", "")),
					str(arr[idx].get("funscript_path", "")),
					_owner._journey_characters,
					_owner._journey_items,
					_round_offers_finish(),
					_owner._journey_flags,
					_declare_flag_for,
					_encounter_length_notice(arr[idx], length_ms),
					_owner._journey_minigames,
					_minigame_editor()
				)
			)
	)
	return column


# Declares a flag on behalf of an editor that has no access to the journey — the boss encounter
# editor, whose WON / LOST pickers need to be able to invent a name. `accept` takes the new name.
func _declare_flag_for(accept: Callable) -> void:
	_owner._show_builder_prompt(
		"NEW FLAG",
		"Name it as the journey will refer to it. Its label and note live in the journey panel — FLAGS.",
		"e.g. beat_the_boss",
		"DECLARE",
		func(name: String) -> void:
			if JourneyData.flag_def(_owner._journey_flags, name).is_empty():
				_owner._journey_flags.append(JourneyData.new_flag_def(name))
			accept.call(name)
	)


# A "BOSS ROUND" toggle that, when on, marks the round as a boss and reveals its
# config: an optional intro image, an optional tagline, and a list of forced
# modifiers the player cannot remove. Toggling off reverts it to a normal round.
func _make_boss_expander(arr: Array, idx: int, reselect: Callable) -> Control:
	if not arr[idx].has("round_type"):
		arr[idx]["round_type"] = "normal"
	if not arr[idx].has("boss_modifiers"):
		arr[idx]["boss_modifiers"] = []
	_migrate_sensory_boss_modifiers(arr, idx)

	var is_boss: bool = arr[idx]["round_type"] == "boss"

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	# The panel is rebuilt on the switch so the round type stays consistent with the other round groups
	# (turning boss on turns effect and pool off, and the other way round: they share round_type).
	var boss_panel: VBoxContainer = _add_switched_group(
		wrapper,
		_switched_group_key("boss", arr[idx], idx),
		"☠  BOSS ROUND",
		is_boss,
		_switch_round_type.bind(arr[idx], "boss"),
		reselect.bind(idx)
	)

	# The switch rebuilds the panel, so the body below is only ever seen on a boss — the same rule the
	# effect and pool expanders already follow. It used to be built hidden on every round and every pool
	# encounter at each selection: a whole effect catalog, the sensory picker, the encounter button (which
	# probes the video's length) and an item list each time. The one thing that build did to the data is
	# kept here: the sensory picker gives the round an empty `sensory` list when it has none.
	if not arr[idx].has("sensory"):
		arr[idx]["sensory"] = []
	if boss_panel == null:
		return wrapper
	boss_panel.add_theme_constant_override("separation", 8)

	(
		boss_panel
		. add_child(
			_side_hint(
				"Boss rounds apply forced modifiers the player cannot remove and open with a telegraphed intro card. Items are locked out unless its boss fight allows them."
			)
		)
	)

	# Intro image (optional).
	boss_panel.add_child(_side_field_label("BOSS IMAGE  (OPTIONAL)"))
	var img_zone: PanelContainer = DropZoneScript.new()
	img_zone.accepted_extensions = JourneyData.ANIMATED_IMAGE_EXTENSIONS.duplicate()
	img_zone.picker_title = "Select Boss Image"
	img_zone.picker_filters = ["*.png,*.jpg,*.jpeg,*.webp ; Image Files"]
	img_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	boss_panel.add_child(img_zone)
	if arr[idx].get("boss_image", "") != "":
		img_zone.call_deferred("set_file", arr[idx]["boss_image"])
	img_zone.file_dropped.connect(func(p: String) -> void: arr[idx]["boss_image"] = p)
	boss_panel.add_child(_make_image_fit_field(arr[idx], "fit"))

	# Intro tagline (optional).
	boss_panel.add_child(_side_field_label("INTRO TAGLINE  (OPTIONAL)"))
	var tagline: LineEdit = LineEdit.new()
	tagline.placeholder_text = "A threat, a theme line..."
	tagline.text = arr[idx].get("boss_tagline", "")
	UITheme.style_line_edit(tagline)
	tagline.text_changed.connect(func(val: String) -> void: arr[idx]["boss_tagline"] = val)
	boss_panel.add_child(tagline)

	# The authored ENCOUNTER — attacks, cast cues, audio and windowed effects placed on this round's
	# video clock (BOSS_ROUND_DESIGN). Optional: a boss with no timeline plays exactly as it always has,
	# driven by the forced modifiers below.
	boss_panel.add_child(_side_field_label("BOSS FIGHT TIMELINE  (OPTIONAL)"))
	boss_panel.add_child(_make_encounter_button(arr, idx))

	# Boss CHROME. Both default ON, so a boss authored before these existed is untouched; an author who
	# builds their own opener and atmosphere out of the encounter turns them off for a clean canvas.
	(
		boss_panel
		. add_child(
			_make_chrome_toggle(
				arr,
				idx,
				"show_intro_card",
				"SHOW INTRO CARD",
				"The '⚔ BOSS ROUND' telegraph card, with its BEGIN gate. Off opens straight into the round."
			)
		)
	)
	boss_panel.add_child(
		_make_chrome_toggle(
			arr,
			idx,
			"show_boss_frame",
			"SHOW BOSS VIGNETTE",
			"The red border held over the video for the whole round."
		)
	)

	# Forced modifiers list.
	boss_panel.add_child(_side_field_label("FORCED MODIFIERS"))
	var mods_list: VBoxContainer = VBoxContainer.new()
	mods_list.add_theme_constant_override("separation", 6)
	boss_panel.add_child(mods_list)
	_rebuild_boss_modifiers(arr, idx, mods_list)

	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD MODIFIER"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	var add_modifier: Callable = func(kind: Variant) -> void:
		(arr[idx]["boss_modifiers"] as Array).append(_default_boss_modifier(str(kind)))
		_rebuild_boss_modifiers(arr, idx, mods_list)
	add_btn.pressed.connect(
		func() -> void:
			CatalogPicker.open(add_btn, _boss_modifier_groups(), add_modifier, "Search modifiers…")
	)
	boss_panel.add_child(add_btn)

	# Gameplay effects (hindrances/boons) the boss forces on top of its raw modifiers. Same
	# catalog and per-effect tuning as an effect round — but forced (all ticked apply, no roll,
	# no cleanse), consistent with a boss.
	boss_panel.add_child(HSeparator.new())
	boss_panel.add_child(_side_field_label("FORCED EFFECTS  (OPTIONAL)"))
	boss_panel.add_child(_build_effect_catalog_picker(arr, idx))

	# Optional non-gameplay (visual/audio) modifiers the boss imposes alongside its
	# forced modifiers. Explicit-pick only for boss rounds — no random pool.
	boss_panel.add_child(HSeparator.new())
	boss_panel.add_child(_build_sensory_picker(arr, idx))

	return wrapper


# Pool-round expander. A round type (mutually exclusive with Boss/Effect) holding a
# list of encounter entries; the runtime weighted-picks one each play behind a
# mystery "ENCOUNTER!" card. Each entry is its own media set (video + funscript +
# name + weight); the round's own Video/Funscript fields are ignored for pool rounds.
# Makes a round the `round_type` a group stands for, or a normal round again when the group is switched off.
# A round is one type at a time, so switching one group on switches the others off.
func _switch_round_type(is_on: bool, node: Dictionary, round_type: String) -> void:
	node["round_type"] = round_type if is_on else "normal"
	if is_on and round_type == "pool" and not node.has("pool_entries"):
		node["pool_entries"] = []


func _make_pool_expander(arr: Array, idx: int, reselect: Callable) -> Control:
	if not arr[idx].has("round_type"):
		arr[idx]["round_type"] = "normal"
	var is_pool: bool = arr[idx]["round_type"] == "pool"

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	var body: VBoxContainer = _add_switched_group(
		wrapper,
		_switched_group_key("pool", arr[idx], idx),
		"🎲  POOL (RANDOM ENCOUNTER)",
		is_pool,
		_switch_round_type.bind(arr[idx], "pool"),
		reselect.bind(idx)
	)
	if body == null:
		return wrapper

	if not arr[idx].has("pool_entries"):
		arr[idx]["pool_entries"] = []

	var hint: Label = Label.new()
	hint.text = "One encounter is picked at random (by weight) each play, behind a mystery card. Each encounter carries its own video + funscript — the round's own Video/Funscript fields above are ignored."
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)

	var card_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(card_toggle)
	card_toggle.text = 'SHOW "ENCOUNTER!" CARD'
	card_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			"Play the animated ENCOUNTER card before the round starts. Off = the chosen encounter just begins, no reveal."
		)
	)
	card_toggle.add_theme_font_size_override("font_size", 12)
	card_toggle.button_pressed = bool(arr[idx].get("show_encounter", true))
	card_toggle.toggled.connect(func(on: bool) -> void: arr[idx]["show_encounter"] = on)
	body.add_child(card_toggle)

	var norepeat_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(norepeat_toggle)
	norepeat_toggle.text = "DON'T REPEAT CLIPS ACROSS COPIES"
	norepeat_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			"If you copy this pool and it plays more than once in a run, skip clips it already showed. Once every clip has been shown it starts repeating again."
		)
	)
	norepeat_toggle.add_theme_font_size_override("font_size", 12)
	norepeat_toggle.button_pressed = bool(arr[idx].get("no_repeat", false))
	norepeat_toggle.toggled.connect(func(on: bool) -> void: arr[idx]["no_repeat"] = on)
	body.add_child(norepeat_toggle)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	body.add_child(list)
	_rebuild_pool_entries(arr, idx, list, reselect)

	var add_btn: Button = Button.new()
	add_btn.text = "+ ADD ENCOUNTER"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			(arr[idx]["pool_entries"] as Array).append(_default_pool_entry())
			_open_pool_entry[_shown_node_id] = (arr[idx]["pool_entries"] as Array).size() - 1
			_on_pool_entries_changed(arr, idx, list, reselect)
	)
	body.add_child(add_btn)

	# Bulk add: drop videos and/or whole folders here — one encounter per video, funscript /
	# axis / vib siblings matched by file name (the same importer the canvas uses). Registered
	# so JourneyBuilder can route the OS drop here first; see try_handle_pool_drop.
	var drop: PanelContainer = _make_pool_drop_zone()
	body.add_child(drop)
	_pool_drop = {"zone": drop, "arr": arr, "idx": idx, "list": list, "reselect": reselect}

	return wrapper


# The pool round's bulk drop target: a passive visual + hit-test rect. It deliberately does NOT
# listen for files_dropped itself — JourneyBuilder owns OS-drop routing (a folder drop would
# otherwise be claimed by the canvas bulk-importer before any side-panel handler ran).
func _make_pool_drop_zone() -> PanelContainer:
	var zone: PanelContainer = PanelContainer.new()
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.PANEL_BG
	s.border_color = UITheme.PURPLE_MID
	s.set_border_width_all(2)
	s.set_corner_radius_all(UITheme.CORNER_RADIUS)
	s.set_content_margin_all(12)
	zone.add_theme_stylebox_override("panel", s)
	zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zone.mouse_filter = Control.MOUSE_FILTER_STOP

	var lbl: Label = Label.new()
	lbl.text = "⧉  DROP VIDEOS OR FOLDERS HERE\nOne encounter per video · scripts matched by name"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_color_override("font_color", UITheme.PURPLE_TEXT)
	lbl.add_theme_font_size_override("font_size", 10)
	zone.add_child(lbl)
	return zone


# Consumes an OS file drop that landed on the pool round's drop zone, turning it into encounter
# entries; returns false when there's no live zone under the cursor (so the caller falls through
# to its normal routing). JourneyBuilder calls this FIRST — otherwise a dropped folder would be
# bulk-imported as new round nodes onto the canvas instead.
func try_handle_pool_drop(files: PackedStringArray) -> bool:
	if _pool_drop.is_empty():
		return false
	var zone: Control = _pool_drop.get("zone", null)
	if not is_instance_valid(zone) or not zone.is_visible_in_tree():
		return false
	if not zone.get_global_rect().has_point(zone.get_viewport().get_mouse_position()):
		return false
	# Claim the drop now, but add deferred: this runs inside the files_dropped emission, and the
	# add rebuilds the entry rows — whose per-field DropZones are listening to that same signal.
	_bulk_add_pool_entries.call_deferred(
		_pool_drop["arr"], _pool_drop["idx"], _pool_drop["list"], _pool_drop["reselect"], files
	)
	return true


# Expands the raw selection (recursing into folders), groups it into video+scripts sets via
# the shared importer, and appends one pool entry per video. Reports how many were added and
# how many funscripts were skipped for lacking a matching video.
func _bulk_add_pool_entries(
	arr: Array, idx: int, list: VBoxContainer, reselect: Callable, files: PackedStringArray
) -> void:
	var expanded: PackedStringArray = ImportScanner.expand_dropped_paths(files)
	var result: Dictionary = ImportScanner.build_rounds(expanded)
	var rounds: Array = result["rounds"]
	var skipped: int = int(result["skipped_no_video"])

	if rounds.is_empty():
		var msg: String = "No encounters added — no videos found in the selection."
		if skipped > 0:
			msg = (
				"No encounters added — found %d funscript%s with no matching video."
				% [skipped, "s" if skipped != 1 else ""]
			)
		_owner._show_status(msg, true)
		return

	var entries: Array = arr[idx]["pool_entries"]
	for r: Dictionary in rounds:
		(
			entries
			. append(
				{
					"name": str(r.get("name", "")),
					"video_path": str(r.get("video_path", "")),
					"funscript_path": str(r.get("funscript_path", "")),
					"axis_scripts": (r.get("axis_scripts", {}) as Dictionary).duplicate(),
					"vib_scripts": (r.get("vib_scripts", {}) as Dictionary).duplicate(),
					"weight": 1,
				}
			)
		)
	_on_pool_entries_changed(arr, idx, list, reselect)

	var note: String = "Added %d encounter%s." % [rounds.size(), "s" if rounds.size() != 1 else ""]
	if skipped > 0:
		note += (
			" Skipped %d funscript%s with no matching video."
			% [skipped, "s" if skipped != 1 else ""]
		)
	_owner._show_status(note, false)


func _default_pool_entry() -> Dictionary:
	return {
		"name": "",
		"video_path": "",
		"funscript_path": "",
		"axis_scripts": {},
		"vib_scripts": {},
		"weight": 1,
		"round_type": "normal",  # per-entry type: a rolled encounter can be normal or boss
	}


# Reorders (swaps) a pool entry by `delta` (±1); no-op at the ends.
func _move_pool_entry(arr: Array, idx: int, e_idx: int, delta: int) -> void:
	var entries: Array = arr[idx].get("pool_entries", [])
	var j: int = e_idx + delta
	if j < 0 or j >= entries.size():
		return
	var tmp: Variant = entries[e_idx]
	entries[e_idx] = entries[j]
	entries[j] = tmp


# An entry was added or removed, or its type changed: relist the entries and redraw the canvas, whose card
# for this round counts its entries and marks a boss among them (GraphView.round_card_face). Not part of
# _rebuild_pool_entries itself, which also runs while the panel is being built.
func _on_pool_entries_changed(
	arr: Array, idx: int, list: VBoxContainer, reselect: Callable
) -> void:
	_rebuild_pool_entries(arr, idx, list, reselect)
	_owner._refresh_graph()


func _rebuild_pool_entries(arr: Array, idx: int, list: VBoxContainer, reselect: Callable) -> void:
	for c: Node in list.get_children():
		c.queue_free()
	_pool_entry_blocks.clear()
	_pool_chance_labels.clear()
	var entries: Array = arr[idx].get("pool_entries", [])
	if entries.is_empty():
		list.add_child(_side_hint("No encounters yet — add at least one."))
		return
	# Aggregate readout: the runtime rolls ONE encounter by weight, so show the weighted average + the
	# min–max range across entries (mirrors the balance audit's pool bounds).
	var summary_text: String = _pool_entries_summary(entries)
	if summary_text != "":
		list.add_child(_side_hint(summary_text))
	# One encounter stands open at a time, and a closed one is a single row: its name, its clip's length and
	# its weight. Only the open encounter's fields are built.
	var open_entry: int = mini(int(_open_pool_entry.get(_shown_node_id, -1)), entries.size() - 1)
	for i: int in entries.size():
		list.add_child(_make_pool_entry_row(arr, idx, list, i, reselect, i == open_entry))
	_refresh_pool_chances(entries)


# Rewrites the open encounter's chance label, and every closed encounter's row, from the entries' current weights.
# In place: rebuilding the list on each keystroke would free the very SpinBox being typed in.
func _refresh_pool_chances(entries: Array) -> void:
	var chances: Array = JourneyData.pool_entry_chances(entries)
	for e_idx: Variant in _pool_chance_labels:
		var chance: Label = _pool_chance_labels[e_idx]
		if is_instance_valid(chance) and int(e_idx) < chances.size():
			chance.text = JourneyData.chance_text(float(chances[int(e_idx)]))
	for block: Dictionary in _pool_entry_blocks:
		(block["show_title"] as Callable).call()


# Aggregate readout for a pool round: the weighted-AVERAGE runtime + action count (the expected value), plus
# the min–max RANGE an actual roll can hit. Skips entries with no readable funscript; "" when none read yet.
func _pool_entries_summary(entries: Array) -> String:
	var len_lo: int = -1
	var len_hi: int = 0
	var cnt_lo: int = -1
	var cnt_hi: int = 0
	var len_wsum: float = 0.0
	var cnt_wsum: float = 0.0
	var wtotal: float = 0.0
	for e: Variant in entries:
		var p: String = str((e as Dictionary).get("funscript_path", ""))
		if p == "" or not FileAccess.file_exists(p):
			continue
		var st: Dictionary = JourneyData.read_funscript_stats(p)
		var ms: int = int(st.get("length_ms", 0))
		var c: int = int(st.get("count", 0))
		var w: float = float(maxi(1, int((e as Dictionary).get("weight", 1))))
		len_wsum += ms * w
		cnt_wsum += c * w
		wtotal += w
		len_lo = ms if len_lo < 0 else mini(len_lo, ms)
		len_hi = maxi(len_hi, ms)
		cnt_lo = c if cnt_lo < 0 else mini(cnt_lo, c)
		cnt_hi = maxi(cnt_hi, c)
	if wtotal <= 0.0:
		return ""
	var len_avg: int = int(len_wsum / wtotal)
	var cnt_avg: int = int(cnt_wsum / wtotal)
	if len_lo == len_hi and cnt_lo == cnt_hi:  # every encounter is the same size — no range to show
		return "Runtime %s  ·  %d actions" % [_format_duration(len_avg), cnt_avg]
	return (
		"Runtime %s–%s (avg %s)  ·  %d–%d actions (avg %d)"
		% [
			_format_duration(len_lo),
			_format_duration(len_hi),
			_format_duration(len_avg),
			cnt_lo,
			cnt_hi,
			cnt_avg,
		]
	)


# ── Pool encounters: one open at a time ──────────────────────────────────────
# Which encounter stands open on each pool round, by node id. -1, or no entry, is every encounter folded.
var _open_pool_entry: Dictionary = {}
# The shown pool's encounter blocks, in entry order: {header, body, tools, fill, show_title}.
var _pool_entry_blocks: Array[Dictionary] = []
# The chance label of each encounter whose fields are built, by entry index.
var _pool_chance_labels: Dictionary = {}


func _make_pool_entry_row(
	arr: Array, idx: int, list: VBoxContainer, e_idx: int, reselect: Callable, is_open: bool
) -> Control:
	var entries: Array = arr[idx]["pool_entries"]
	var panel: PanelContainer = _make_list_item_panel()
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)

	var title_row: HBoxContainer = HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	box.add_child(title_row)
	var header: Button = _make_item_header(is_open)
	header.pressed.connect(_open_pool_entry_block.bind(e_idx))
	title_row.add_child(header)
	var tools: Control = _make_pool_entry_tools(arr, idx, list, e_idx, reselect)
	tools.visible = is_open
	title_row.add_child(tools)

	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 5)
	body.visible = is_open
	box.add_child(body)

	var show_title: Callable = _show_pool_entry_title.bind(header, entries, e_idx)
	var fill: Callable = _fill_pool_entry_body.bind(body, arr, idx, list, e_idx, reselect)
	if is_open:
		fill.call()
	_pool_entry_blocks.append(
		{"header": header, "body": body, "tools": tools, "fill": fill, "show_title": show_title}
	)
	return panel


# An encounter's title: "ENCOUNTER 2" while it is open, and what it holds while it is closed.
func _show_pool_entry_title(header: Button, entries: Array, e_idx: int) -> void:
	if bool(header.get_meta(FOLD_OPEN_META, false)):
		header.text = tr("ENCOUNTER %d") % (e_idx + 1)
		return
	var chances: Array = JourneyData.pool_entry_chances(entries)
	var chance: String = (
		JourneyData.chance_text(float(chances[e_idx])) if e_idx < chances.size() else ""
	)
	header.text = pool_entry_summary(entries[e_idx], e_idx, chance)


# A closed encounter in one row: its number, name, clip length, weight and the chance that weight gives it.
static func pool_entry_summary(entry: Dictionary, e_idx: int, chance: String) -> String:
	var shown_name: String = str(entry.get("name", "")).strip_edges()
	var length_ms: int = int(
		JourneyData.read_funscript_stats(str(entry.get("funscript_path", ""))).get("length_ms", 0)
	)
	var total_secs: int = roundi(length_ms / 1000.0)
	var parts: PackedStringArray = [
		str(e_idx + 1),
		shown_name if shown_name != "" else "(unnamed)",
		"%d:%02d" % [total_secs / 60, total_secs % 60] if length_ms > 0 else "no script",
		("weight %d  %s" % [maxi(1, int(entry.get("weight", 1))), chance]).strip_edges(),
	]
	return "  ·  ".join(parts)


# Opens encounter `index` of the shown pool and folds the rest, or folds it when it is the open one. Done in
# place: a rebuild would jump the panel's scroll.
func _open_pool_entry_block(index: int) -> void:
	if index < 0 or index >= _pool_entry_blocks.size():
		return
	var opening: bool = not (_pool_entry_blocks[index]["body"] as Control).visible
	var open_entry: int = index if opening else -1
	_open_pool_entry[_shown_node_id] = open_entry
	for i: int in _pool_entry_blocks.size():
		var block: Dictionary = _pool_entry_blocks[i]
		var body: VBoxContainer = block["body"]
		var is_open: bool = i == open_entry
		if is_open and body.get_child_count() == 0:
			(block["fill"] as Callable).call()
		body.visible = is_open
		(block["tools"] as Control).visible = is_open
		_set_fold_open(is_open, block["header"])
		(block["show_title"] as Callable).call()
	if opening:
		# The encounter that was open above this one has just closed, which moves this one up the panel.
		_owner.get_tree().process_frame.connect(
			_scroll_side_panel_to.bind(_pool_entry_blocks[index]["header"]), CONNECT_ONE_SHOT
		)


# An open encounter's move-up, move-down and remove buttons, in its title row.
func _make_pool_entry_tools(
	arr: Array, idx: int, list: VBoxContainer, e_idx: int, reselect: Callable
) -> Control:
	var entries: Array = arr[idx]["pool_entries"]
	var tools: HBoxContainer = HBoxContainer.new()
	tools.add_theme_constant_override("separation", 4)
	var up: Button = _make_row_btn("↑", "Move this encounter up", e_idx == 0)
	up.pressed.connect(_step_pool_entry.bind(arr, idx, list, e_idx, -1, reselect))
	tools.add_child(up)
	var down: Button = _make_row_btn("↓", "Move this encounter down", e_idx >= entries.size() - 1)
	down.pressed.connect(_step_pool_entry.bind(arr, idx, list, e_idx, 1, reselect))
	tools.add_child(down)
	var remove: Button = _make_row_btn("✕", "Remove this encounter")
	remove.pressed.connect(_remove_pool_entry.bind(arr, idx, list, e_idx, reselect))
	tools.add_child(remove)
	return tools


# Moves an encounter one place (-1 up, 1 down) and relists. The moved encounter stays the open one.
func _step_pool_entry(
	arr: Array, idx: int, list: VBoxContainer, e_idx: int, delta: int, reselect: Callable
) -> void:
	var moved_to: int = e_idx + delta
	if moved_to < 0 or moved_to >= (arr[idx]["pool_entries"] as Array).size():
		return
	_move_pool_entry(arr, idx, e_idx, delta)
	_open_pool_entry[_shown_node_id] = moved_to
	_rebuild_pool_entries(arr, idx, list, reselect)


func _remove_pool_entry(
	arr: Array, idx: int, list: VBoxContainer, e_idx: int, reselect: Callable
) -> void:
	(arr[idx]["pool_entries"] as Array).remove_at(e_idx)
	_open_pool_entry[_shown_node_id] = -1
	_on_pool_entries_changed(arr, idx, list, reselect)


# The fields of an open encounter.
func _fill_pool_entry_body(
	box: VBoxContainer, arr: Array, idx: int, list: VBoxContainer, e_idx: int, reselect: Callable
) -> void:
	var entries: Array = arr[idx]["pool_entries"]
	var entry: Dictionary = entries[e_idx]

	# Name.
	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "Encounter name (optional)"
	name_edit.text = str(entry.get("name", ""))
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(v: String) -> void: entry["name"] = v)
	box.add_child(name_edit)

	# Video (drop or browse). Auto-fills the funscript + axis/vib from same-named
	# siblings on disk (reuses the round importer), then rebuilds to show them.
	var vzone: PanelContainer = DropZoneScript.new()
	vzone.accepted_extensions = JourneyData.VIDEO_EXTENSIONS.duplicate()
	vzone.picker_title = "Select Encounter Video"
	vzone.picker_filters = [
		"*.mp4,*.m4v,*.mkv,*.avi,*.mov,*.wmv,*.webm ; Video Files", "*.* ; All Files"
	]
	vzone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(vzone)
	if str(entry.get("video_path", "")) != "":
		vzone.call_deferred("set_file", entry["video_path"], false)
	vzone.file_dropped.connect(
		func(p: String) -> void:
			entry["video_path"] = p
			if str(entry.get("name", "")).strip_edges() == "":
				entry["name"] = p.get_file().get_basename()
			ImportScanner.autofill_round_siblings(entry, p)
			_rebuild_pool_entries(arr, idx, list, reselect)
	)

	# Funscript (drop or browse).
	box.add_child(_side_field_label("FUNSCRIPT"))
	var fzone: PanelContainer = DropZoneScript.new()
	fzone.accepted_extensions = JourneyData.FUNSCRIPT_EXTENSIONS.duplicate()
	fzone.picker_title = "Select Encounter Funscript"
	fzone.picker_filters = ["*.funscript,*.json ; Funscript Files", "*.* ; All Files"]
	fzone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(fzone)
	if str(entry.get("funscript_path", "")) != "":
		fzone.call_deferred("set_file", entry["funscript_path"], false)
	fzone.file_dropped.connect(func(p: String) -> void: entry["funscript_path"] = p)

	# Secondary device scripts — the round editor's own expanders, bound to THIS entry, so a
	# pooled encounter carries the same multi-axis / vibrator setup a normal round can. (The data
	# already round-tripped: dropping a video autofills these from same-named siblings, and
	# save/scan/runtime have always carried an entry's axis_scripts / vib_scripts — until now
	# there was just no way to see or edit them.)
	var entry_arr: Array = [entry]
	box.add_child(_make_axis_expander(entry_arr, 0))
	box.add_child(_make_vib_expander(entry_arr, 0))

	# Weight (spawn rarity).
	var wrow: HBoxContainer = HBoxContainer.new()
	wrow.add_theme_constant_override("separation", 6)
	var wlbl: Label = Label.new()
	wlbl.text = "WEIGHT"
	wlbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	wlbl.add_theme_font_size_override("font_size", 10)
	wlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wlbl.mouse_filter = Control.MOUSE_FILTER_STOP  # a Label ignores the mouse, so it shows no tooltip
	wrow.add_child(wlbl)
	# The chance this weight gives the entry, filled in (and kept current) by _refresh_pool_chances.
	var chance: Label = Label.new()
	chance.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	chance.add_theme_font_size_override("font_size", 10)
	chance.mouse_filter = Control.MOUSE_FILTER_STOP
	wrow.add_child(chance)
	_pool_chance_labels[e_idx] = chance
	var wspin: SpinBox = SpinBox.new()
	wspin.min_value = 1
	wspin.max_value = 100
	wspin.step = 1
	wspin.value = maxi(1, int(entry.get("weight", 1)))
	UITheme.style_spin_box(wspin)
	var weight_tip: String = UITheme.wrap_tip(POOL_WEIGHT_TIP)
	wlbl.tooltip_text = weight_tip
	chance.tooltip_text = weight_tip
	wspin.tooltip_text = weight_tip
	var on_weight_changed: Callable = func(v: float) -> void:
		entry["weight"] = int(v)
		_refresh_pool_chances(entries)
	wspin.value_changed.connect(on_weight_changed)
	wrow.add_child(wspin)
	box.add_child(wrow)
	_refresh_pool_chances(entries)

	# Per-entry type — reuse the round's Boss expander, bound to THIS entry. Switching it on sets the
	# entry's round_type; when this encounter is the one rolled at runtime, the round plays as a
	# boss (its own modifiers / tagline / image). With neither switched on, the entry plays as a normal round.
	var rebuild_entries: Callable = func(_i: int) -> void:
		_on_pool_entries_changed(arr, idx, list, reselect)  # a boss entry changes the canvas's ⚔
	box.add_child(_make_boss_expander(entry_arr, 0, rebuild_entries))
	# And the round's Effect expander, the same way: this encounter's own effects, intro card and border,
	# played when it is the one rolled. Boss and effect share the entry's round_type, so one switches the
	# other off.
	box.add_child(_make_effect_expander(entry_arr, 0, rebuild_entries))


# Effect-round expander. One round type (mutually exclusive with Boss) that applies a
# mix of gameplay hindrances and/or boons plus an optional sensory layer, framed by
# author-set visuals (border/accent colour pickers + header/icon), with an optional
# resolvable (cleanse/endure) layer. Replaces the
# retired cursed/blessed toggles; a legacy cursed/blessed node is migrated in place the
# first time it's edited so it shows — and next saves — as a generic effect round.
func _make_effect_expander(arr: Array, idx: int, reselect: Callable) -> Control:
	if not arr[idx].has("round_type"):
		arr[idx]["round_type"] = "normal"
	var rt: String = str(arr[idx]["round_type"])
	if rt == "cursed" or rt == "blessed":
		var norm: Dictionary = JourneyData.normalize_effect_round(arr[idx])
		for k: String in norm:
			arr[idx][k] = norm[k]
		for legacy: String in [
			"curses", "boons", "curse_random", "boon_random", "curse_reward", "theme"
		]:
			arr[idx].erase(legacy)
	var is_effect: bool = arr[idx]["round_type"] == "effect"

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	var body: VBoxContainer = _add_switched_group(
		wrapper,
		_switched_group_key("effect", arr[idx], idx),
		"✦  EFFECT ROUND",
		is_effect,
		_switch_round_type.bind(arr[idx], "effect"),
		reselect.bind(idx)
	)
	if body == null:
		return wrapper

	var hint: Label = Label.new()
	hint.text = "Applies a mix of gameplay effects (hindrances and/or boons) plus optional sensory modifiers at the start. Items stay usable. Add no effects for a pure visual round (intro card + border only)."
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)

	body.add_child(_make_reveal_toggle(arr, idx))

	# ── Framing (border on/off + colours + card header) ──
	body.add_child(HSeparator.new())
	body.add_child(_side_field_label("APPEARANCE"))

	# Screen border — an edge frame drawn around the play area for the round. Off by
	# default; the colour picker below only matters when it's on.
	var show_border: bool = bool(arr[idx].get("show_border", false))
	var border_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(border_toggle)
	border_toggle.text = "SHOW SCREEN BORDER"
	border_toggle.tooltip_text = UITheme.wrap_tip(
		"Draws a coloured edge frame around the play area for this round (no screen tint)."
	)
	border_toggle.add_theme_font_size_override("font_size", 12)
	border_toggle.button_pressed = show_border
	border_toggle.toggled.connect(
		func(on: bool) -> void:
			arr[idx]["show_border"] = on
			reselect.call(idx)
	)
	body.add_child(border_toggle)
	if show_border:
		body.add_child(
			_make_effect_color_field(
				arr, idx, "frame_color", "BORDER COLOUR", JourneyData.EFFECT_COLOR_NEUTRAL
			)
		)

	body.add_child(
		_make_effect_color_field(
			arr, idx, "card_accent", "INTRO CARD ACCENT", JourneyData.EFFECT_COLOR_NEUTRAL
		)
	)
	body.add_child(_make_effect_text_field(arr, idx, "card_header", "INTRO CARD HEADER", "EFFECT"))

	# ── Resolvable (cleanse / endure) layer — optional on any effect round ──
	body.add_child(HSeparator.new())
	var resolvable: bool = bool(arr[idx].get("resolvable", false))
	var res_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(res_toggle)
	res_toggle.text = "RESOLVABLE (pay to cleanse / endure for a reward)"
	res_toggle.add_theme_font_size_override("font_size", 12)
	res_toggle.button_pressed = resolvable
	res_toggle.toggled.connect(
		func(on: bool) -> void:
			arr[idx]["resolvable"] = on
			reselect.call(idx)
	)
	body.add_child(res_toggle)
	if resolvable:
		body.add_child(_make_effect_int_field(arr, idx, "cleanse_cost", "CLEANSE COST (COINS)", 50))
		body.add_child(
			_make_effect_int_field(arr, idx, "endure_reward", "ENDURE REWARD (COINS)", 0)
		)

	# ── Effect selection (hindrances + boons in one list) ──
	body.add_child(HSeparator.new())
	var rand_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(rand_toggle)
	rand_toggle.text = "RANDOM (roll the effect)"
	rand_toggle.add_theme_font_size_override("font_size", 12)
	rand_toggle.button_pressed = bool(arr[idx].get("effect_random", true))
	rand_toggle.toggled.connect(func(on: bool) -> void: arr[idx]["effect_random"] = on)
	body.add_child(rand_toggle)
	var rand_hint: Label = Label.new()
	rand_hint.text = (
		"Random rolls only from the effects you add below — add at least one, or the round "
		+ "applies no effect."
	)
	rand_hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	rand_hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	rand_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(rand_hint)

	body.add_child(_build_effect_catalog_picker(arr, idx))

	# ── Sensory layer (always-apply modifiers + optional random pool) ──
	body.add_child(HSeparator.new())
	var pool_toggle: CheckButton = CheckButton.new()
	UITheme.style_check_switch(pool_toggle)
	pool_toggle.text = "INCLUDE SENSORY IN RANDOM POOL"
	pool_toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			"When on, the random roll can also surface non-gameplay modifiers from the full sensory set (not just ticked ones)."
		)
	)
	pool_toggle.add_theme_font_size_override("font_size", 12)
	pool_toggle.button_pressed = bool(arr[idx].get("sensory_in_pool", false))
	pool_toggle.toggled.connect(func(on: bool) -> void: arr[idx]["sensory_in_pool"] = on)
	body.add_child(pool_toggle)
	body.add_child(_build_sensory_picker(arr, idx, true))  # effect rounds can rename sensory

	return wrapper


# The gameplay-effect picker: only the effects this round uses take up rows, each with an editor that
# opens to rename, reflavor or tune it, and an "add effect" button that opens a grouped, searchable menu
# of the rest (_show_add_effect_menu). The list used to show every catalog entry as a row whether ticked
# or not, and grew with the catalog; now the panel holds what the round does. Shared by the effect
# expander and the boss expander — a boss carries the full catalog on top of its raw modifiers.
# Reads/writes arr[idx]["effects"] (+ effect_overrides / gift_item).
func _build_effect_catalog_picker(arr: Array, idx: int) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var hint: Label = Label.new()
	hint.text = "Add the effects this round uses. Open one to rename it, reflavor it, or tune its strength."
	hint.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	box.add_child(list)

	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD EFFECT"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	box.add_child(add_btn)

	var gift_box: VBoxContainer = _make_gift_item_field(arr, idx)
	box.add_child(gift_box)

	var refill: Callable = func() -> void: _fill_effect_list(arr, idx, list, gift_box)
	add_btn.pressed.connect(func() -> void: _show_add_effect_menu(arr, idx, add_btn, refill))
	refill.call()
	return box


# Rebuilds the picker's rows in place — not the whole side panel, so adding or removing an effect
# doesn't throw the author back to the top of a long panel.
func _fill_effect_list(arr: Array, idx: int, list: VBoxContainer, gift_box: Control) -> void:
	for c: Node in list.get_children():
		c.queue_free()
	var selected: Array = arr[idx].get("effects", [])
	if selected.is_empty():
		var none: Label = Label.new()
		none.text = "No effects yet."
		none.add_theme_color_override("font_color", UITheme.DARK_TEXT)
		none.add_theme_font_size_override("font_size", 11)
		list.add_child(none)
	var refill: Callable = func() -> void: _fill_effect_list(arr, idx, list, gift_box)
	for nm: Variant in selected:
		list.add_child(_make_selected_effect_row(arr, idx, str(nm), refill))
	# The gift item only means something once the Gift boon is in the round.
	gift_box.visible = "Gift" in selected


# One added effect: its name (with tags for a boon / an other-axes effect), a toggle that opens its
# editor, and a remove button. The editor holds what the old ticked row did: name + flavor overrides,
# a magnitude for the non-stroke numeric kinds, the preview hint for stroke kinds, and the axis note.
func _make_selected_effect_row(arr: Array, idx: int, nm: String, refill: Callable) -> Control:
	var entry: Dictionary = JourneyData.effect_entry(nm)
	var kind: String = str(entry.get("kind", ""))
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	col.add_child(row)

	var open: bool = bool(_effect_editors_open.get(nm, false))
	var toggle: Button = Button.new()
	toggle.text = "%s  %s" % ["▾" if open else "▸", _effect_display_name(arr, idx, nm)]
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle.tooltip_text = UITheme.wrap_tip(str(entry.get("desc", "")))
	UITheme.style_button_subtle(
		toggle, UITheme.PURPLE_BRIGHT if open else UITheme.PURPLE_MID, 8, 6, 11
	)
	row.add_child(toggle)

	if JourneyData.effect_is_benefit(nm):
		row.add_child(_effect_tag("BOON", UITheme.SUCCESS))
	if JourneyData.is_axis_effect(kind):
		row.add_child(_effect_tag("AXES", UITheme.CYAN))

	var remove_btn: Button = Button.new()
	remove_btn.text = "✕"
	remove_btn.tooltip_text = "Remove this effect from the round"
	UITheme.style_button_subtle(remove_btn, UITheme.PURPLE_MID, 8, 6, 11)
	remove_btn.pressed.connect(
		func() -> void:
			_toggle_effect(arr, idx, nm, false)
			_effect_editors_open.erase(nm)
			refill.call()
	)
	row.add_child(remove_btn)

	var indent: MarginContainer = MarginContainer.new()
	indent.add_theme_constant_override("margin_left", 16)
	indent.visible = open
	col.add_child(indent)
	var editor: VBoxContainer = VBoxContainer.new()
	editor.add_theme_constant_override("separation", 3)
	indent.add_child(editor)
	if not entry.is_empty():
		editor.add_child(_effect_override_text(arr, idx, nm, "name", "NAME", nm))
		editor.add_child(
			_effect_override_text(arr, idx, nm, "desc", "FLAVOR", str(entry.get("desc", "")))
		)
		if AxisEffectFields.is_per_axis_kind(kind):
			editor.add_child(_axis_fields_as_overrides(arr, idx, nm, kind, entry))
		elif JourneyData.is_stroke_effect(kind):
			if not JourneyData.effect_param_specs(kind).is_empty():
				var h: Label = _side_field_label("↳ tune magnitude in the funscript preview")
				h.add_theme_color_override("font_color", UITheme.PURPLE_TEXT)
				editor.add_child(h)
		else:
			for spec: Dictionary in JourneyData.effect_param_specs(kind):
				editor.add_child(_effect_override_number(arr, idx, nm, spec, entry))
		if JourneyData.is_axis_effect(kind):
			editor.add_child(_axis_effect_note(arr[idx], kind, str(entry.get("substitute", ""))))

	toggle.pressed.connect(
		func() -> void:
			var now_open: bool = not indent.visible
			_effect_editors_open[nm] = now_open
			indent.visible = now_open
			toggle.text = "%s  %s" % ["▾" if now_open else "▸", _effect_display_name(arr, idx, nm)]
			UITheme.style_button_subtle(
				toggle, UITheme.PURPLE_BRIGHT if now_open else UITheme.PURPLE_MID, 8, 6, 11
			)
	)
	return col


# The name an added effect shows in the list: the author's rename, with the catalog name after it so
# the effect stays recognisable, or just the catalog name.
func _effect_display_name(arr: Array, idx: int, nm: String) -> String:
	var custom: String = str(_stored_override(arr, idx, nm, "name", "")).strip_edges()
	return "%s  (%s)" % [custom, nm] if custom != "" and custom != nm else nm


# A small coloured tag beside an effect's name.
func _effect_tag(text: String, color: Color) -> Label:
	var tag: Label = Label.new()
	tag.text = text
	tag.add_theme_color_override("font_color", color)
	tag.add_theme_font_size_override("font_size", 9)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return tag


# The Gift boon's item picker, as its own block so the picker can show it only while Gift is added.
func _make_gift_item_field(arr: Array, idx: int) -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_side_field_label("GIFT ITEM  (FOR THE GIFT BOON)"))
	var values: Array = [""]
	var gift_dd: OptionButton = OptionButton.new()
	gift_dd.add_item("None")
	for k: String in _all_item_ids():
		values.append(k)
		gift_dd.add_item(_item_display_name(k))
	gift_dd.selected = max(0, values.find(str(arr[idx].get("gift_item", ""))))
	gift_dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(gift_dd)
	_apply_item_tooltips(gift_dd, values)
	gift_dd.item_selected.connect(func(i: int) -> void: arr[idx]["gift_item"] = values[i])
	box.add_child(gift_dd)
	return box


# The "add effect" menu: every effect the round doesn't have yet, grouped as hindrances and boons, each
# split into stroke-and-general and other-axes (CatalogPicker). Picking one adds it and opens its editor.
func _show_add_effect_menu(arr: Array, idx: int, anchor: Control, refill: Callable) -> void:
	var selected: Array = arr[idx].get("effects", [])
	var groups: Array = []
	for section: Array in [
		["Hindrances", JourneyData.CURSE_CATALOG], ["Boons", JourneyData.BLESSING_CATALOG]
	]:
		for axes: bool in [false, true]:
			var entries: Array = []
			for entry: Dictionary in section[1]:
				var nm: String = str(entry.get("name", ""))
				if nm in selected or JourneyData.is_axis_effect(str(entry.get("kind", ""))) != axes:
					continue
				entries.append({"id": nm, "label": nm, "desc": str(entry.get("desc", ""))})
			var title: String = (
				"%s · %s" % [section[0], "Other axes" if axes else "Stroke & general"]
			)
			groups.append({"title": title, "entries": entries})
	var pick: Callable = func(nm: Variant) -> void:
		_toggle_effect(arr, idx, str(nm), true)
		_effect_editors_open[str(nm)] = true  # straight into its editor — tuning is usually next
		refill.call()
	CatalogPicker.open(
		anchor, groups, pick, "Search effects…", "Every effect is already in this round."
	)


# Labeled int SpinBox bound to arr[idx][key]. Used by the effect-round fields.
func _make_effect_int_field(arr: Array, idx: int, key: String, label: String, def: int) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_side_field_label(label))
	var spin: SpinBox = SpinBox.new()
	spin.min_value = 0
	spin.max_value = 999999
	spin.step = 1
	spin.value = int(arr[idx].get(key, def))
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(spin)
	spin.value_changed.connect(func(v: float) -> void: arr[idx][key] = int(v))
	box.add_child(spin)
	return box


# Labeled free-text LineEdit bound to arr[idx][key] (blank falls back to `placeholder`,
# baked in at save). Used by the effect-round card header / icon fields.
func _make_effect_text_field(
	arr: Array, idx: int, key: String, label: String, placeholder: String
) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_side_field_label(label))
	var edit: LineEdit = LineEdit.new()
	edit.text = str(arr[idx].get(key, ""))
	edit.placeholder_text = placeholder
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_line_edit(edit)
	edit.text_changed.connect(func(val: String) -> void: arr[idx][key] = val)
	box.add_child(edit)
	return box


# Labeled colour picker bound to arr[idx][key] as an "#rrggbb" string. Falls back to
# `default_hex` when the round has no stored colour yet (new round).
func _make_effect_color_field(
	arr: Array, idx: int, key: String, label: String, default_hex: String
) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_side_field_label(label))
	var stored: String = str(arr[idx].get(key, ""))
	var picker: ColorPickerButton = ColorPickerButton.new()
	picker.edit_alpha = false
	picker.color = (
		Color.html(stored)
		if (stored != "" and Color.html_is_valid(stored))
		else Color.html(default_hex)
	)
	picker.custom_minimum_size = Vector2(0, 28)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.color_changed.connect(func(c: Color) -> void: arr[idx][key] = "#" + c.to_html(false))
	box.add_child(picker)
	return box


# Free-text override (name / flavor) for one effect. Blank clears the override (the catalog
# default, shown as placeholder, is used). Kept as a diff in effect_overrides[name].
func _effect_override_text(
	arr: Array, idx: int, effect_name: String, key: String, label: String, placeholder: String
) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(_side_field_label(label))
	var edit: LineEdit = LineEdit.new()
	edit.text = str(_stored_override(arr, idx, effect_name, key, ""))
	edit.placeholder_text = placeholder
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_line_edit(edit)
	edit.text_changed.connect(
		func(val: String) -> void:
			_set_effect_override(arr, idx, effect_name, key, null if val == "" else val)
	)
	box.add_child(edit)
	return box


# Magnitude override for a non-stroke numeric effect (coin_penalty/coin_jackpot/
# score_multiplier/toll/interest). Shows the current value (override or catalog default);
# returning it to the default clears the override so the diff stays minimal.
func _effect_override_number(
	arr: Array, idx: int, effect_name: String, spec: Dictionary, entry: Dictionary
) -> Control:
	var key: String = str(spec.get("key", ""))
	var ctl: String = str(spec.get("ctl", ""))
	var view_scale: float = 100.0 if ctl == "pct" else 1.0  # store 0–1, show as %
	var default_val: float = float(entry.get(key, spec.get("min", 0)))

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(_side_field_label(str(spec.get("label", key))))
	var spin: SpinBox = SpinBox.new()
	spin.min_value = float(spec.get("min", 0)) * view_scale
	spin.max_value = float(spec.get("max", 1)) * view_scale
	spin.step = float(spec.get("step", 1)) * view_scale
	spin.suffix = "%" if ctl == "pct" else ("×" if ctl == "mult" else "")
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_spin_box(spin)
	var stored: Variant = _stored_override(arr, idx, effect_name, key, null)
	var current: float = float(stored) if stored != null else default_val
	spin.set_value_no_signal(current * view_scale)
	spin.value_changed.connect(
		func(v: float) -> void:
			var real: float = v / view_scale
			var store_val: Variant = int(round(real)) if ctl in ["coins", "tilt"] else real
			if is_equal_approx(float(store_val), default_val):
				_set_effect_override(arr, idx, effect_name, key, null)  # back to default → drop
			else:
				_set_effect_override(arr, idx, effect_name, key, store_val)
	)
	box.add_child(spin)
	return box


# The stored override value for effect_overrides[effect_name][key], or `default` if unset.
func _stored_override(
	arr: Array, idx: int, effect_name: String, key: String, default: Variant
) -> Variant:
	var ovs: Dictionary = arr[idx].get("effect_overrides", {})
	return (ovs.get(effect_name, {}) as Dictionary).get(key, default)


# Writes (or, when `value` is null, clears) one override key, pruning empty maps so the diff
# stays minimal (matching the runtime's "absent = catalog default" contract).
func _set_effect_override(
	arr: Array, idx: int, effect_name: String, key: String, value: Variant
) -> void:
	if not arr[idx].has("effect_overrides"):
		if value == null:
			return
		arr[idx]["effect_overrides"] = {}
	var ovs: Dictionary = arr[idx]["effect_overrides"]
	if not ovs.has(effect_name):
		if value == null:
			return
		ovs[effect_name] = {}
	var eff: Dictionary = ovs[effect_name]
	if value == null:
		eff.erase(key)
	else:
		eff[key] = value
	if eff.is_empty():
		ovs.erase(effect_name)
	if ovs.is_empty():
		arr[idx].erase("effect_overrides")


# Adds/removes an effect name from an effect round's selected-effects list.
func _toggle_effect(arr: Array, idx: int, effect_name: String, on: bool) -> void:
	if not arr[idx].has("effects"):
		arr[idx]["effects"] = []
	var list: Array = arr[idx]["effects"]
	if on:
		if effect_name not in list:
			list.append(effect_name)
	else:
		list.erase(effect_name)


# A "Non-gameplay modifiers" checklist bound to arr[idx]["sensory"], split into
# Visual and Audio subsections. Shared by the boss and cursed editors.
func _build_sensory_picker(arr: Array, idx: int, allow_rename: bool = false) -> Control:
	if not arr[idx].has("sensory"):
		arr[idx]["sensory"] = []
	var selected: Array = arr[idx]["sensory"]

	var wrapper: VBoxContainer = VBoxContainer.new()
	wrapper.add_theme_constant_override("separation", 0)  # the body tucks under the header

	# Collapsed by default to keep the panel tidy; auto-expanded when the round
	# already has modifiers so its setup is visible at a glance.
	var open: bool = not selected.is_empty() or str(arr[idx].get("replacement_audio", "")) != ""
	var header: Button = _make_fold_header("◐  NON-GAMEPLAY MODIFIERS", open)
	wrapper.add_child(_make_fold_row(header, _count_summary(selected.size())))

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	var content_body: PanelContainer = _wrap_group_body(content)
	content_body.visible = open
	wrapper.add_child(content_body)

	content.add_child(_side_field_label("VISUAL"))
	for entry: Dictionary in JourneyData.SENSORY_CATALOG:
		if str(entry.get("kind", "")) not in JourneyData.AUDIO_SENSORY_KINDS:
			content.add_child(_make_sensory_row(arr, idx, entry, selected, allow_rename))

	content.add_child(HSeparator.new())
	content.add_child(_side_field_label("AUDIO"))
	for entry: Dictionary in JourneyData.SENSORY_CATALOG:
		if str(entry.get("kind", "")) in JourneyData.AUDIO_SENSORY_KINDS:
			content.add_child(_make_sensory_row(arr, idx, entry, selected, allow_rename))
	content.add_child(_make_replacement_audio_row(arr[idx]))

	header.toggled.connect(
		func(on: bool) -> void:
			content_body.visible = on
			_set_fold_summary(header, _count_summary((arr[idx].get("sensory", []) as Array).size()))
	)
	return wrapper


# The round's replacement sound: an audio file the player hears in place of the video's own sound. It keeps
# time with the video (pause, seek, restart), loops when it is shorter and is cut off with the video when it
# is longer. `data` is the round, or the pool encounter, that owns it.
func _make_replacement_audio_row(data: Dictionary) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	(
		col
		. add_child(
			_side_field_label(
				"REPLACE THE VIDEO'S SOUND",
				(
					"An audio file played instead of the video's own sound for this round. It follows the "
					+ "video when the player pauses or seeks, loops if it is shorter than the video and stops "
					+ "with the video if it is longer."
				)
			)
		)
	)
	var zone: PanelContainer = DropZoneScript.new()
	zone.accepted_extensions = JourneyAudio.AUDIO_EXTENSIONS.duplicate()
	zone.picker_title = "Select Replacement Audio"
	zone.picker_filters = ["*.ogg,*.mp3,*.wav ; Audio Files"]
	zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var zone_row: HBoxContainer = _make_zone_row(zone)
	col.add_child(zone_row)
	var current: String = str(data.get("replacement_audio", ""))
	if current != "":
		zone.call_deferred("set_file", current)
	var remove: Button = _make_row_btn("✕", "REMOVE REPLACEMENT AUDIO")
	remove.visible = current != ""
	remove.pressed.connect(_on_replacement_audio_picked.bind("", data, zone, remove, true))
	zone.file_dropped.connect(_on_replacement_audio_picked.bind(data, zone, remove, false))
	zone_row.add_child(remove)
	return col


# `path` is the file dropped on the row, or "" from its remove button (which also empties the drop zone).
func _on_replacement_audio_picked(
	path: String, data: Dictionary, zone: PanelContainer, remove: Button, empty_the_zone: bool
) -> void:
	data["replacement_audio"] = path
	remove.visible = path != ""
	if empty_the_zone:
		zone.call_deferred("set_file", "")


# One non-gameplay-modifier row: a tick (bound to the round's sensory list) and,
# for effects with an adjustable strength, an intensity control on its own
# indented line below — a slider plus a synced % spin box for precise entry. The
# control is only editable while the modifier is ticked; binary effects
# (Blinded/Silence) show no control.
func _make_sensory_row(
	arr: Array, idx: int, entry: Dictionary, selected: Array, allow_rename: bool = false
) -> Control:
	var sname: String = str(entry.get("name", ""))
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)

	var cb: CheckButton = CheckButton.new()
	UITheme.style_check_switch(cb)
	cb.text = sname
	cb.tooltip_text = UITheme.wrap_tip(str(entry.get("desc", "")))
	cb.add_theme_font_size_override("font_size", 11)
	cb.button_pressed = sname in selected
	col.add_child(cb)

	# Rename / reflavor editor (effect rounds only), indented, shown while ticked. Shares the
	# effect_overrides map with gameplay effects — sensory keeps its own intensity control below.
	var rename_indent: MarginContainer = null
	if allow_rename:
		rename_indent = MarginContainer.new()
		rename_indent.add_theme_constant_override("margin_left", 28)
		rename_indent.visible = cb.button_pressed
		var ed: VBoxContainer = VBoxContainer.new()
		ed.add_theme_constant_override("separation", 3)
		ed.add_child(_effect_override_text(arr, idx, sname, "name", "NAME", sname))
		ed.add_child(
			_effect_override_text(arr, idx, sname, "desc", "FLAVOR", str(entry.get("desc", "")))
		)
		rename_indent.add_child(ed)
		col.add_child(rename_indent)

	if not entry.has("idef"):
		cb.toggled.connect(
			func(on: bool) -> void:
				_toggle_sensory(arr, idx, sname, on)
				if rename_indent != null:
					rename_indent.visible = on
		)
		return col

	# Intensity line, indented under the checkbox: slider (drag) + spin box (exact).
	var indent: MarginContainer = MarginContainer.new()
	indent.add_theme_constant_override("margin_left", 28)
	col.add_child(indent)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	indent.add_child(row)

	var slider: HSlider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.tooltip_text = UITheme.wrap_tip("Intensity")
	row.add_child(slider)

	var spin: SpinBox = SpinBox.new()
	spin.min_value = 0.0
	spin.max_value = 100.0
	spin.step = 1.0
	spin.suffix = "%"
	spin.custom_minimum_size = Vector2(68, 0)
	UITheme.style_spin_box(spin)
	row.add_child(spin)

	var pct: float = _sensory_intensity_pct(arr, idx, entry)
	slider.set_value_no_signal(pct)
	spin.set_value_no_signal(pct)
	slider.editable = cb.button_pressed
	spin.editable = cb.button_pressed

	# Keep the two in sync without re-triggering each other, and persist the value.
	slider.value_changed.connect(
		func(v: float) -> void:
			spin.set_value_no_signal(v)
			_set_sensory_intensity(arr, idx, sname, v / 100.0)
	)
	spin.value_changed.connect(
		func(v: float) -> void:
			slider.set_value_no_signal(v)
			_set_sensory_intensity(arr, idx, sname, v / 100.0)
	)
	# Rate line, for the effects with a beat of their own — same shape, real units on the spin box.
	var rate_slider: HSlider = null
	var rate_spin: SpinBox = null
	if JourneyData.sensory_has_rate(entry):
		var rate_indent: MarginContainer = MarginContainer.new()
		rate_indent.add_theme_constant_override("margin_left", 28)
		col.add_child(rate_indent)
		var rate_row: HBoxContainer = HBoxContainer.new()
		rate_row.add_theme_constant_override("separation", 6)
		rate_indent.add_child(rate_row)
		var unit: String = str(entry.get("runit", "s"))

		rate_slider = HSlider.new()
		rate_slider.min_value = 0.0
		rate_slider.max_value = 100.0
		rate_slider.step = 1.0
		rate_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rate_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		rate_slider.tooltip_text = UITheme.wrap_tip(tr("Rate — ") + str(entry.get("rdesc", "")))
		rate_row.add_child(rate_slider)

		rate_spin = SpinBox.new()
		rate_spin.min_value = float(entry.get("rmin", 0.0))
		rate_spin.max_value = float(entry.get("rmax", 1.0))
		rate_spin.step = 1.0 if unit == "Hz" else 0.1
		rate_spin.suffix = " " + unit
		rate_spin.custom_minimum_size = Vector2(68, 0)
		rate_spin.tooltip_text = rate_slider.tooltip_text
		UITheme.style_spin_box(rate_spin)
		rate_row.add_child(rate_spin)

		var rate01: float = _sensory_rate(arr, idx, entry)
		rate_slider.set_value_no_signal(rate01 * 100.0)
		rate_spin.set_value_no_signal(JourneyData.sensory_rate_value(entry, rate01))
		rate_slider.editable = cb.button_pressed
		rate_spin.editable = cb.button_pressed
		rate_slider.value_changed.connect(
			func(v: float) -> void:
				rate_spin.set_value_no_signal(JourneyData.sensory_rate_value(entry, v / 100.0))
				_set_sensory_rate(arr, idx, sname, v / 100.0)
		)
		rate_spin.value_changed.connect(
			func(v: float) -> void:
				var r: float = JourneyData.sensory_rate_from_value(entry, v)
				rate_slider.set_value_no_signal(r * 100.0)
				_set_sensory_rate(arr, idx, sname, r)
		)

	cb.toggled.connect(
		func(on: bool) -> void:
			_toggle_sensory(arr, idx, sname, on)
			slider.editable = on
			spin.editable = on
			if rate_slider != null:
				rate_slider.editable = on
				rate_spin.editable = on
			if rename_indent != null:
				rename_indent.visible = on
	)
	return col


# The stored intensity for a modifier as a 0–100 percentage (author override, or
# the catalog default when unset).
func _sensory_intensity_pct(arr: Array, idx: int, entry: Dictionary) -> float:
	var nm: String = str(entry.get("name", ""))
	var overrides: Dictionary = arr[idx].get("sensory_intensity", {})
	var v: float = float(overrides[nm]) if overrides.has(nm) else float(entry.get("idef", 0.5))
	return v * 100.0


# Stores a modifier's intensity override (normalized 0–1) on the round.
func _set_sensory_intensity(arr: Array, idx: int, sensory_name: String, value: float) -> void:
	if not arr[idx].has("sensory_intensity"):
		arr[idx]["sensory_intensity"] = {}
	(arr[idx]["sensory_intensity"] as Dictionary)[sensory_name] = clampf(value, 0.0, 1.0)


# The stored rate for a modifier, normalized 0–1 (author override, or the catalog default when unset).
func _sensory_rate(arr: Array, idx: int, entry: Dictionary) -> float:
	var nm: String = str(entry.get("name", ""))
	var overrides: Dictionary = arr[idx].get("sensory_rate", {})
	return float(overrides[nm]) if overrides.has(nm) else float(entry.get("rdef", 0.5))


# Stores a modifier's rate override (normalized 0–1) on the round, beside its intensity.
func _set_sensory_rate(arr: Array, idx: int, sensory_name: String, value: float) -> void:
	if not arr[idx].has("sensory_rate"):
		arr[idx]["sensory_rate"] = {}
	(arr[idx]["sensory_rate"] as Dictionary)[sensory_name] = clampf(value, 0.0, 1.0)


# Back-compat: older journeys could carry visual/audio kinds (e.g. BLACKOUT) as
# boss FORCED modifiers. Those kinds are now non-gameplay, so on load we move them
# into the round's sensory list and drop them from boss_modifiers. Idempotent.
func _migrate_sensory_boss_modifiers(arr: Array, idx: int) -> void:
	var mods: Array = arr[idx].get("boss_modifiers", [])
	if mods.is_empty():
		return
	var kept: Array = []
	for mod: Dictionary in mods:
		var mname: String = _sensory_name_for_kind(str(mod.get("kind", "")))
		if mname == "":
			kept.append(mod)  # genuine gameplay modifier — leave it
			continue
		if not arr[idx].has("sensory"):
			arr[idx]["sensory"] = []
		if mname not in (arr[idx]["sensory"] as Array):
			(arr[idx]["sensory"] as Array).append(mname)
	if kept.size() != mods.size():
		arr[idx]["boss_modifiers"] = kept


# The SENSORY_CATALOG display name for a kind, or "" if the kind isn't sensory.
func _sensory_name_for_kind(kind: String) -> String:
	for entry: Dictionary in JourneyData.SENSORY_CATALOG:
		if str(entry.get("kind", "")) == kind:
			return str(entry.get("name", ""))
	return ""


# Adds/removes a non-gameplay modifier name from a round's sensory list.
func _toggle_sensory(arr: Array, idx: int, sensory_name: String, on: bool) -> void:
	if not arr[idx].has("sensory"):
		arr[idx]["sensory"] = []
	var list: Array = arr[idx]["sensory"]
	if on:
		if sensory_name not in list:
			list.append(sensory_name)
	else:
		list.erase(sensory_name)


# A "Show intro card" toggle (default on) — whether an effect round plays its animated
# reveal card naming the effect(s) before the video starts. Off = surprise the player.
func _make_reveal_toggle(arr: Array, idx: int) -> CheckButton:
	var t: CheckButton = CheckButton.new()
	UITheme.style_check_switch(t)
	t.text = "SHOW INTRO CARD"
	t.tooltip_text = (
		UITheme
		. wrap_tip(
			"Play the animated card naming the effect(s) before the round starts. Off = no telegraph; the effect just hits."
		)
	)
	t.add_theme_font_size_override("font_size", 12)
	t.button_pressed = bool(arr[idx].get("show_reveal", true))
	t.toggled.connect(func(on: bool) -> void: arr[idx]["show_reveal"] = on)
	return t


# Stroke-affecting modifiers to preview for this round, by type: boss modifiers
# directly, or the round's selected effect catalog entries — filtered to the
# kinds that actually change the funscript curve (others don't show in a preview).
func _round_preview_modifiers(item: Dictionary) -> Array:
	if item.get("round_type", "normal") == "boss":
		return _stroke_only(item.get("boss_modifiers", []))
	# Effect rounds (incl. un-migrated legacy cursed/blessed): resolve each selected gameplay
	# effect against the round's overrides so the curve reflects current tuning, keep only the
	# stroke kinds, and carry `_ref` so the preview's live tuner can write overrides back.
	var nr: Dictionary = JourneyData.normalize_effect_round(item)
	if nr.get("round_type", "normal") != "effect":
		return []
	var overrides: Dictionary = nr.get("effect_overrides", {})
	var out: Array = []
	for nm: Variant in nr.get("effects", []):
		var e: Dictionary = JourneyData.resolved_effect(str(nm), overrides)
		if not e.is_empty() and JourneyData.is_stroke_effect(str(e.get("kind", ""))):
			out.append(e)
	return out


func _round_preview_label(item: Dictionary) -> String:
	if JourneyData.normalize_effect_round(item).get("round_type", "normal") == "effect":
		return "Effect modifiers"
	return "Boss modifiers"


# Keeps only modifiers whose kind changes the stroke curve.
func _stroke_only(mods: Array) -> Array:
	var out: Array = []
	for m: Dictionary in mods:
		if String(m.get("kind", "")) in ["scale", "clamp", "reverse", "block"]:
			out.append(m)
	return out


# Returns a fresh modifier dict for `kind` seeded with sensible default params.
func _default_boss_modifier(kind: String) -> Dictionary:
	match kind:
		"scale":
			return {"kind": "scale", "factor": 1.2}
		"clamp":
			return {"kind": "clamp", "min": 0, "max": 50}
		"score_multiplier":
			return {"kind": "score_multiplier", "factor": 2.0}
		"axis_scale", "axis_clamp":
			return JourneyData.default_axis_modifier(kind)
		"pose":
			return {"kind": "pose", "pitch": 25, "roll": 0}
		"vortex":
			return {"kind": "vortex", "gain": 0.5}
		_:
			return {"kind": kind}


# One labelled number on a forced modifier, written straight into its dict. Positions are whole 0–100;
# factors are free (≥ 0).
func _boss_modifier_number(
	arr: Array, idx: int, m_idx: int, key: String, label: String, is_position: bool
) -> Control:
	var box: HBoxContainer = HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_side_field_label(label))
	var edit: LineEdit = LineEdit.new()
	edit.text = str(arr[idx]["boss_modifiers"][m_idx].get(key, ""))
	edit.custom_minimum_size = Vector2(56, 0)
	UITheme.style_line_edit(edit)
	edit.text_changed.connect(
		func(val: String) -> void:
			arr[idx]["boss_modifiers"][m_idx][key] = (
				clampi(val.to_int(), 0, 100) if is_position else maxf(0.0, val.to_float())
			)
	)
	box.add_child(edit)
	return box


# One tilt on a forced Pose, whole steps from centre (−50 to +50), written straight into its dict.
func _boss_modifier_tilt(arr: Array, idx: int, m_idx: int, key: String, label: String) -> Control:
	var box: HBoxContainer = HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_side_field_label(label))
	var edit: LineEdit = LineEdit.new()
	edit.text = str(arr[idx]["boss_modifiers"][m_idx].get(key, 0))
	edit.custom_minimum_size = Vector2(56, 0)
	UITheme.style_line_edit(edit)
	edit.text_changed.connect(
		func(val: String) -> void:
			arr[idx]["boss_modifiers"][m_idx][key] = clampi(val.to_int(), -50, 50)
	)
	box.add_child(edit)
	return box


# The warning under a multi-axis modifier: who doesn't get it, and what they get instead. Louder when
# the round leaves it nothing to act on — the reshaping kinds with no axis scripts, where only an Auto
# Twist player feels them; Vortex when every turning axis is scripted — because an author testing on a
# fully kitted device would never notice. Pose needs no script at all, only roll or pitch on the device.
func _axis_effect_note(round_data: Dictionary, kind: String, substitute: String) -> Label:
	var note: Label = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 10)
	note.add_theme_color_override("font_color", UITheme.PURPLE_TEXT)
	# scripted_axes lists the funscript's folder on disk to find sibling axis scripts. One panel build can
	# show several of these notes for the same round, so they share one listing per folder for the build
	# (ImportScanner fills `listings` as it goes); outside a build each note lists afresh.
	var make_listings: Callable = func() -> Dictionary: return {}
	var listings: Dictionary = _build_memo_get("folder_listings", make_listings)
	var scripted: Array = ImportScanner.scripted_axes(round_data, listings)
	if kind == "pose":
		note.text = (
			tr("Needs a device with roll or pitch — players without them get %s instead.")
			% tr(substitute)
		)
	elif kind == "vortex":
		var free_turns: bool = JourneyData.VORTEX_AXES.any(
			func(axis: String) -> bool: return not scripted.has(axis)
		)
		if free_turns:
			note.text = (
				tr(
					"Needs a device with twist, roll or pitch this round leaves unscripted — players "
				)
				+ tr("without one get %s instead.") % tr(substitute)
			)
		else:
			note.text = (
				tr("⚠ This round scripts twist, roll and pitch, so Vortex has nothing to move. ")
				+ tr("Everyone gets %s.") % tr(substitute)
			)
			note.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
	elif scripted.is_empty():
		note.text = (
			tr(
				"⚠ This round has no axis scripts, so only players running Auto Twist feel this, on "
			)
			+ tr("twist. Everyone else gets %s.") % tr(substitute)
		)
		note.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
	else:
		note.text = (
			tr("Needs a device with these axes — players without them get %s instead.")
			% tr(substitute)
		)
	return note


# The forced modifiers a boss can add, grouped for the add menu: the stroke's, the score's, and the other
# axes'.
func _boss_modifier_groups() -> Array:
	var stroke: Array = []
	var score: Array = []
	var axes: Array = []
	for kind: String in BOSS_MODIFIER_KINDS:
		if JourneyData.is_axis_effect(kind):
			axes.append(kind)
		elif kind == "score_multiplier":
			score.append(kind)
		else:
			stroke.append(kind)
	return [
		{"title": "Stroke", "entries": JourneyData.effect_kind_entries(stroke)},
		{"title": "Score", "entries": JourneyData.effect_kind_entries(score)},
		{"title": "Multi-axis", "entries": JourneyData.effect_kind_entries(axes)},
	]


# Rebuilds the forced-modifier rows from scratch — called on add / remove / kind
# change so each row's parameter fields always match its kind.
func _rebuild_boss_modifiers(arr: Array, idx: int, list: VBoxContainer) -> void:
	for child in list.get_children():
		child.queue_free()
	var mods: Array = arr[idx].get("boss_modifiers", [])
	if mods.is_empty():
		list.add_child(_side_hint("No modifiers: the boss plays its script as-is."))
		return
	for m_idx: int in mods.size():
		list.add_child(_make_boss_modifier_row(arr, idx, list, m_idx))


# Builds one forced-modifier row: a kind dropdown, kind-specific parameter
# fields, and a remove button.
func _make_boss_modifier_row(arr: Array, idx: int, list: VBoxContainer, m_idx: int) -> Control:
	var mod: Dictionary = arr[idx]["boss_modifiers"][m_idx]
	var kind: String = mod.get("kind", "scale")

	var panel: PanelContainer = PanelContainer.new()
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.CARD_BG
	s.border_color = UITheme.PURPLE_MID
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 1
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", s)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)

	# Row 1 — kind dropdown + remove button.
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	col.add_child(head)

	# Its kind, named — chosen when it was added (＋ ADD MODIFIER); a different kind is a different row.
	var kind_lbl: Label = Label.new()
	kind_lbl.text = JourneyData.effect_kind_label(kind).to_upper()
	kind_lbl.tooltip_text = UITheme.wrap_tip(JourneyData.effect_kind_desc(kind))
	kind_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	kind_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_label(kind_lbl, UITheme.PURPLE_BRIGHT, 11, true)
	head.add_child(kind_lbl)

	var remove_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_MID)
	remove_btn.pressed.connect(
		func() -> void:
			(arr[idx]["boss_modifiers"] as Array).remove_at(m_idx)
			_rebuild_boss_modifiers(arr, idx, list)
	)
	head.add_child(remove_btn)

	# Row 2 — kind-specific parameters.
	match kind:
		"scale", "score_multiplier":
			var prow: HBoxContainer = HBoxContainer.new()
			prow.add_theme_constant_override("separation", 6)
			var plbl: Label = _side_field_label("FACTOR")
			plbl.custom_minimum_size = Vector2(60, 0)
			prow.add_child(plbl)
			var pedit: LineEdit = LineEdit.new()
			pedit.text = str(mod.get("factor", 1.0))
			pedit.custom_minimum_size = Vector2(70, 0)
			UITheme.style_line_edit(pedit)
			pedit.text_changed.connect(
				func(val: String) -> void:
					arr[idx]["boss_modifiers"][m_idx]["factor"] = maxf(0.0, val.to_float())
			)
			prow.add_child(pedit)
			col.add_child(prow)
		"clamp":
			var crow: HBoxContainer = HBoxContainer.new()
			crow.add_theme_constant_override("separation", 6)
			crow.add_child(_side_field_label("MIN"))
			var min_edit: LineEdit = LineEdit.new()
			min_edit.text = str(mod.get("min", 0))
			min_edit.custom_minimum_size = Vector2(56, 0)
			UITheme.style_line_edit(min_edit)
			min_edit.text_changed.connect(
				func(val: String) -> void:
					arr[idx]["boss_modifiers"][m_idx]["min"] = clampi(val.to_int(), 0, 100)
			)
			crow.add_child(min_edit)
			crow.add_child(_side_field_label("MAX"))
			var max_edit: LineEdit = LineEdit.new()
			max_edit.text = str(mod.get("max", 100))
			max_edit.custom_minimum_size = Vector2(56, 0)
			UITheme.style_line_edit(max_edit)
			max_edit.text_changed.connect(
				func(val: String) -> void:
					arr[idx]["boss_modifiers"][m_idx]["max"] = clampi(val.to_int(), 0, 100)
			)
			crow.add_child(max_edit)
			col.add_child(crow)
		"axis_scale":
			col.add_child(_axis_fields_on(arr[idx]["boss_modifiers"][m_idx], kind))
			col.add_child(_axis_effect_note(arr[idx], "axis_scale", "Shrunken"))
		"axis_clamp":
			col.add_child(_axis_fields_on(arr[idx]["boss_modifiers"][m_idx], kind))
			col.add_child(_axis_effect_note(arr[idx], "axis_clamp", "Choked"))
		"axis_reverse":
			col.add_child(_axis_effect_note(arr[idx], "axis_reverse", "Inverted"))
		"axis_block":
			col.add_child(_axis_effect_note(arr[idx], "axis_block", "Numbed"))
		"pose":
			var tilt_row: HBoxContainer = HBoxContainer.new()
			tilt_row.add_theme_constant_override("separation", 6)
			tilt_row.add_child(_boss_modifier_tilt(arr, idx, m_idx, "pitch", "PITCH TILT"))
			tilt_row.add_child(_boss_modifier_tilt(arr, idx, m_idx, "roll", "ROLL TILT"))
			col.add_child(tilt_row)
			col.add_child(_axis_effect_note(arr[idx], "pose", "Choked"))
		"vortex":
			col.add_child(_boss_modifier_number(arr, idx, m_idx, "gain", "CIRCLE SIZE ×", false))
			col.add_child(_axis_effect_note(arr[idx], "vortex", "Surge"))
		_:
			var none_lbl: Label = Label.new()
			none_lbl.text = "NO PARAMETERS"
			none_lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
			none_lbl.add_theme_font_size_override("font_size", 10)
			col.add_child(none_lbl)

	return panel

# Clearing an image is a MODEL change only — nothing on disk is touched here. A helper used to
# delete the pooled file the moment the reference was cleared, and that was a data-loss bug:
# pooled images are deduplicated by content hash, so one file backs every node using the same
# picture, and deleting it for one "remove image" broke the rest on the next load. Orphan cleanup
# is the SAVE's job (it stages a fresh folder holding only what is still referenced), and
# keeping the file until then is also what makes the removal undoable.
