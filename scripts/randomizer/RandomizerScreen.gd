extends Control
## The randomizer entry point: manage the clip library, tune generation settings,
## then Generate & Play — which builds a temp journey and launches it through the
## normal GameLoop path. UI is built programmatically (like Options) so the scene
## is just a root Control + this script.
##
## First-pass UI: functional loop (add clips → tune → play). Visual polish + the
## preview-map / re-roll / presets adds are follow-ups.

const VIDEO_EXTS: Array[String] = [
	"mp4", "mkv", "mov", "avi", "webm", "m4v", "wmv", "flv", "ts", "mpg", "mpeg"
]

# RangeSlider is hard-wired to [0,100]; the round-length range is mapped onto that
# track logarithmically (contract §8.2) so the 60-180s default sits mid-track instead
# of bunched in the left quarter.
const PART_RANGE_MIN_S: float = 15.0
const PART_RANGE_MAX_S: float = 600.0

# FLOOR for the start buffer (see _buffer_round_count): Play now pre-bakes rounds by playtime,
# not by a fixed count, but never fewer than this — a single very long first round should still
# leave a clip of slack behind it. The encode usually runs faster than playback, so
# RandomizerBaker builds a lead during play; the time target keeps that lead from being too thin
# on runs of short high-intensity rounds, which was catching the player up to the encoder.
const START_BUFFER_ROUNDS: int = 2
# The page: a header, two flat panels side by side, and a footer that holds GENERATE.
const PAGE_MARGIN: int = 28
const BAR_PAD_X: int = 16
const PANEL_GAP: int = 16
const PANEL_PAD: int = 18
const FOOTER_PAD_Y: int = 12
const LIBRARY_PANEL_SHARE: float = 2.0
const SETTINGS_PANEL_SHARE: float = 1.0
const DROP_AREA_HEIGHT: int = 220

# Reused for the per-card "attach a funscript" affordance (drop + browse).
const DropZoneScript := preload("res://scripts/journey_builder/DropZone.gd")

# Read-only map render for the pre-launch preview (same view the player map uses).
const GraphViewScene := preload("res://scenes/graph_view/GraphView.tscn")

var _lib_list: VBoxContainer
var _lib_count: Label
var _status: Label
var _generate_btn: Button
# The progress card over the screen while a run's clips are prepared ({} when none is up).
var _prep_modal: Dictionary = {}
var _busy: bool = false
# The Cancel flag lives in a Dictionary so a running encode can hold the DICTIONARY rather than this
# screen: MediaPoolService polls its cancel check every 0.4 s from its own loop, and a check that reads
# a member of a screen the player has since left errors on every poll ("lambda with an invalid
# instance"). _exit_tree raises it, so leaving by any route stops the bake instead.
var _cancel_flag: Dictionary = {"requested": false}
var _cancel_requested: bool:
	get:
		return bool(_cancel_flag["requested"])
	set(value):
		_cancel_flag["requested"] = value
var _back_btn: Button

# The most recently generated run, held while the preview overlay is up (Play uses
# it; Re-roll replaces it). Empty when no preview is open.
var _pending_run: Dictionary = {}
var _preview_overlay: Control = null

# id → (pseudo-)entry of the most recently generated run, parallel to _pending_run.
# Needed because part pseudo-entries aren't in RandomizerLibrary — only the video
# they were cut from is.
var _pending_entries: Dictionary = {}

# Settings controls (read at generate time).
var _preset_opt: OptionButton
var _mode_opt: OptionButton
var _count_spin: SpinBox
var _time_spin: SpinBox
var _effect_slider: HSlider
var _effect_val: Label
var _boss_check: CheckButton
var _intensity_check: CheckButton
var _shop_spin: SpinBox
var _seed_field: LineEdit
var _cut_parts_check: CheckButton
var _part_range: RangeSlider
var _part_range_lbl: Label
var _coupling_slider: HSlider
var _coupling_lbl: Label
var _unique_sources_check: CheckButton
var _include_vib_only_check: CheckButton

# Tags are how a player keeps "libraries" (CH, PMV, JOI…) inside the one clip library: a run draws
# from the tags it is told to, and a clip can sit in several at once. Each chip on the run settings
# cycles either-way → only these → never these; a tag absent from this map is either-way.
const TAG_ONLY: int = 1
const TAG_NEVER: int = 2
var _tag_filter: Dictionary = {}  # tag → TAG_ONLY | TAG_NEVER
var _tag_chips: HFlowContainer
# Shown in place of the chips while no clip has a tag. Its own row, NOT a child of _tag_chips: a
# word-wrapping Label inside a flow container gets almost no width, wraps after every letter and grows
# hundreds of pixels tall — which pushed every setting below it off the screen.
var _no_tags_lbl: Label
var _tag_match_lbl: Label

# Library column: narrow the list by name or tag, and tag imports on the way in.
var _lib_search: LineEdit
var _import_tags: LineEdit
var _shown_ids: Array = []  # ids of the rows currently listed, in list order

# Select-then-tag. Clips are ticked (shift-click for a range, or every shown clip at once) and the
# selection bar tags them all in one click. The selection survives list rebuilds and searches, so a
# set can be gathered across several searches before tagging.
var _selected_ids: Dictionary = {}  # id → true
var _last_checked_id: String = ""  # the anchor a shift-click range runs from
var _row_checks: Dictionary = {}  # id → CheckBox, for the rows currently built
var _select_shown_btn: Button
var _selection_bar: PanelContainer
var _selection_lbl: Label
var _selection_chips: HFlowContainer
var _selection_new_tag: LineEdit

# Ids of library rows whose script-details panel is expanded. Persisted across the library refreshes
# that follow every script edit, so editing a clip's channels doesn't collapse its panel each time.
var _expanded_ids: Dictionary = {}

# The STASH panel while it's open (Esc closes it before leaving the screen).
var _stash_panel: StashPanel = null
# The open confirm modal (save preset, clear library, remove flagged), so Esc answers it first.
var _confirm_modal: Control = null
var _sync_btn: Button  # shown once the library has clips from Stash


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	theme = UITheme.scroll_bar_theme()
	_build_ui()
	# Back-fill "parts" on entries imported before the cutting feature existed. Runs
	# here and not at app start so only opening the randomizer pays for the funscript
	# analysis (contract §6.4), and before the library_changed hookup so the migration's
	# save doesn't fire a refresh on top of the explicit one below.
	RandomizerLibrary.ensure_parts_migrated()
	RandomizerLibrary.library_changed.connect(_refresh_library)
	# OS file drag-and-drop (videos or whole folders) — same signal DropZone uses.
	get_viewport().files_dropped.connect(_on_files_dropped)
	_refresh_library()


func _exit_tree() -> void:
	_cancel_requested = true  # nothing is left to finish a bake still in flight — stop it
	var vp: Viewport = get_viewport()
	if vp and vp.files_dropped.is_connected(_on_files_dropped):
		vp.files_dropped.disconnect(_on_files_dropped)


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or _busy:
		return
	if is_instance_valid(_confirm_modal):
		return  # left for the modal, which cancels itself on Esc (UITheme.cancel_on_escape)
	get_viewport().set_input_as_handled()
	# Esc closes the STASH panel or the preview first; otherwise leaves the screen.
	if is_instance_valid(_stash_panel):
		_stash_panel.close()
	elif _preview_overlay != null:
		_close_preview()
	else:
		Transition.change_scene("res://scenes/main/Main.tscn")


# ── Layout ───────────────────────────────────────────────────────────────────

const FFMPEG_NOTICE_TEXT_MIN_W: int = 360  # an autowrap label made in code needs a width to wrap at


# Without ffmpeg no clip can be prepared for a run: a part is a cut, which only ffmpeg can make, and an
# uncut clip that cannot be probed is assumed to need converting (RandomizerLibrary.prepare_entry_media
# returns "ffmpeg_unavailable" for both). Said up front instead, in a slim strip under the header with a
# ✕ to hide it. There is no Options route on this screen, so it names the way in words.
func _add_ffmpeg_notice(column: VBoxContainer) -> void:
	if MediaPoolService.is_available():
		return
	var notice := PanelContainer.new()
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(UITheme.PANEL_BG.r, UITheme.PANEL_BG.g, UITheme.PANEL_BG.b, 0.94)
	plate.border_color = UITheme.AMBER
	plate.set_border_width_all(1)
	plate.set_content_margin_all(8)
	notice.add_theme_stylebox_override("panel", plate)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	notice.add_child(row)

	var text := Label.new()
	text.text = (
		"Preparing a run needs ffmpeg, and it wasn't found. Get it from the main menu:"
		+ " > OPTIONS → GENERAL → TRANSCODING → ⭳ GET FFMPEG."
	)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(FFMPEG_NOTICE_TEXT_MIN_W, 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UITheme.style_label(text, UITheme.WHITE_SOFT, 13, false)
	row.add_child(text)

	var close_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_TEXT)
	close_btn.tooltip_text = "Hide this notice"
	close_btn.pressed.connect(notice.queue_free)
	row.add_child(close_btn)

	column.add_child(notice)


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = UITheme.BG
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	add_child(bg)
	add_child(UITheme.make_backdrop_glow())

	# Top to bottom: the header, the two panels, the footer.
	var page := VBoxContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override("separation", 0)
	add_child(page)
	page.add_child(_build_header())

	var margin := MarginContainer.new()
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, PAGE_MARGIN)
	page.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", PANEL_GAP)
	margin.add_child(root)
	_add_ffmpeg_notice(root)

	# Two panels: library (left, wider) + settings (right).
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", PANEL_GAP)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)
	cols.add_child(_in_a_panel(_build_library_column(), LIBRARY_PANEL_SHARE))
	# The settings column is taller than a 1080p window. Unscrolled, it forced the whole page taller
	# than the window and pushed GENERATE off the bottom, so it scrolls on its own and the page
	# always fits.
	var settings_scroll := ScrollContainer.new()
	settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Right-hand gutter so the scrollbar sits clear of the controls instead of over their edge.
	var settings_gutter := MarginContainer.new()
	settings_gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_gutter.add_theme_constant_override("margin_right", 16)
	settings_gutter.add_child(_build_settings_column())
	settings_scroll.add_child(settings_gutter)
	cols.add_child(_in_a_panel(settings_scroll, SETTINGS_PANEL_SHARE))

	page.add_child(_build_footer())


# The bar every screen has: BACK, then the screen's name.
func _build_header() -> Control:
	var bar := PanelContainer.new()
	var box: StyleBoxFlat = UITheme.header_box()
	box.content_margin_left = BAR_PAD_X
	box.content_margin_right = BAR_PAD_X
	bar.add_theme_stylebox_override("panel", box)
	bar.custom_minimum_size.y = UITheme.HEADER_HEIGHT
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	bar.add_child(row)

	_back_btn = Button.new()
	_back_btn.text = "< BACK"
	UITheme.style_button_quiet(_back_btn)
	_back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_back_btn.pressed.connect(_leave_to_main_menu)
	row.add_child(_back_btn)
	var title := Label.new()
	title.text = "🎲 RANDOMIZER"
	UITheme.style_heading(title, 20)
	title.uppercase = true
	row.add_child(title)
	return bar


# The bar along the bottom: what last happened on the left, GENERATE (the screen's one main button) on
# the right. It stays in view however long the two panels grow.
func _build_footer() -> Control:
	var bar := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = UITheme.BAR_BG
	box.border_color = UITheme.BORDER
	box.border_width_top = 1
	box.content_margin_left = PAGE_MARGIN
	box.content_margin_right = PAGE_MARGIN
	box.content_margin_top = FOOTER_PAD_Y
	box.content_margin_bottom = FOOTER_PAD_Y
	bar.add_theme_stylebox_override("panel", box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", PANEL_GAP)
	bar.add_child(row)

	_status = Label.new()
	UITheme.style_label(_status, UITheme.TEXT_HINT, 14)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	row.add_child(_status)

	_generate_btn = Button.new()
	_generate_btn.text = "⚡ GENERATE"
	UITheme.style_button_primary(_generate_btn, 28, 14, 16)
	_generate_btn.pressed.connect(_on_generate_pressed)
	row.add_child(_generate_btn)
	return bar


# `content` inside one of the screen's two flat panels, which takes `share` of the width between them.
func _in_a_panel(content: Control, share: float) -> PanelContainer:
	var panel := PanelContainer.new()
	var box: StyleBoxFlat = UITheme.panel_box()
	box.set_content_margin_all(PANEL_PAD)
	panel.add_theme_stylebox_override("panel", box)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = share
	panel.add_child(content)
	return panel


func _leave_to_main_menu() -> void:
	Transition.change_scene("res://scenes/main/Main.tscn")


# What an empty library shows in place of its list: a plain area that says where clips come from.
func _make_drop_area() -> Control:
	var area := PanelContainer.new()
	var box: StyleBoxFlat = UITheme.panel_box(UITheme.BORDER, Color(UITheme.PURPLE_DARK, 0.35))
	box.set_border_width_all(2)
	area.add_theme_stylebox_override("panel", box)
	area.custom_minimum_size.y = DROP_AREA_HEIGHT
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lines := VBoxContainer.new()
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	lines.add_theme_constant_override("separation", 8)
	area.add_child(lines)
	var headline := Label.new()
	headline.text = "Drop videos or folders here"
	UITheme.style_heading(headline, 20)
	var detail := Label.new()
	detail.text = "No clips yet. Each video's .funscript is paired by file name."
	UITheme.style_label(detail, UITheme.TEXT_HINT, 14)
	for line: Label in [headline, detail]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lines.add_child(line)
	return area


func _build_library_column() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)

	var bar := HBoxContainer.new()
	_lib_count = Label.new()
	UITheme.style_heading(_lib_count, 15)
	_lib_count.uppercase = true
	_lib_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_lib_count)
	var folder_btn := Button.new()
	folder_btn.text = "+ FOLDER"
	UITheme.style_button(folder_btn, UITheme.PURPLE_BRIGHT)
	folder_btn.pressed.connect(_on_folder_pressed)
	bar.add_child(folder_btn)
	var add_btn := Button.new()
	add_btn.text = "+ FILES"
	UITheme.style_button(add_btn, UITheme.PURPLE_BRIGHT)
	add_btn.pressed.connect(_on_add_pressed)
	bar.add_child(add_btn)
	var stash_btn := Button.new()
	stash_btn.text = "+ STASH"
	stash_btn.tooltip_text = UITheme.wrap_tip(
		"Import the interactive scenes from a Stash library on this PC or your network."
	)
	UITheme.style_button(stash_btn, UITheme.PURPLE_BRIGHT)
	stash_btn.pressed.connect(_on_stash_pressed)
	bar.add_child(stash_btn)
	_sync_btn = Button.new()
	_sync_btn.text = "⟳ SYNC STASH"
	_sync_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"Bring the clips from Stash up to date: new scenes are added, tags follow Stash, and clips "
				+ "whose scene is gone are flagged."
			)
		)
	)
	UITheme.style_button(_sync_btn, UITheme.PURPLE_BRIGHT)
	_sync_btn.pressed.connect(_sync_stash)
	_sync_btn.visible = false
	bar.add_child(_sync_btn)
	var clear_btn := Button.new()
	clear_btn.text = "CLEAR ALL"
	UITheme.style_button(clear_btn, UITheme.DANGER)
	clear_btn.pressed.connect(_on_clear_all_pressed)
	bar.add_child(clear_btn)
	col.add_child(bar)

	var hint := Label.new()
	hint.text = "Drag videos or folders anywhere to import (funscripts pair by filename)."
	UITheme.style_label(hint, UITheme.TEXT_HINT, 13)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(hint)

	# Tags every clip added from here on carries — import a CH folder with "ch" typed here and the
	# whole batch lands already sorted.
	_import_tags = LineEdit.new()
	_import_tags.placeholder_text = "e.g. ch, pmv"
	_import_tags.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_labeled("Tags for new clips", _import_tags))

	# Search narrows the list; SELECT SHOWN then ticks exactly what it shows.
	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 6)
	_lib_search = LineEdit.new()
	_lib_search.placeholder_text = "Search name or tag…"
	_lib_search.clear_button_enabled = true
	_lib_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lib_search.text_changed.connect(func(_t: String) -> void: _refresh_library())
	search_row.add_child(_lib_search)
	_select_shown_btn = Button.new()
	_select_shown_btn.text = "SELECT SHOWN"
	_select_shown_btn.tooltip_text = UITheme.wrap_tip(
		"Tick every clip the list is showing (or untick them, if they all are)."
	)
	UITheme.style_button(_select_shown_btn, UITheme.PURPLE_MID, 12, 8, 12)
	_select_shown_btn.pressed.connect(_on_select_shown_pressed)
	search_row.add_child(_select_shown_btn)
	col.add_child(search_row)
	col.add_child(_build_selection_bar())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_lib_list = VBoxContainer.new()
	_lib_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lib_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_lib_list)
	col.add_child(scroll)
	return col


func _build_settings_column() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 12)

	var heading := Label.new()
	heading.text = "SETTINGS"
	UITheme.style_heading(heading, 15)
	heading.uppercase = true
	col.add_child(heading)

	# Presets row: load a saved combo, or save/delete the current one.
	_preset_opt = OptionButton.new()
	_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_opt.item_selected.connect(_on_preset_selected)
	var save_preset_btn := Button.new()
	save_preset_btn.text = "SAVE"
	UITheme.style_button(save_preset_btn, UITheme.PURPLE_MID, 12, 8, 12)
	save_preset_btn.pressed.connect(_on_save_preset_pressed)
	var del_preset_btn := Button.new()
	del_preset_btn.text = "DELETE"
	UITheme.style_button(del_preset_btn, UITheme.PURPLE_MID, 12, 8, 12)
	del_preset_btn.pressed.connect(_on_delete_preset_pressed)
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 6)
	preset_row.add_child(_preset_opt)
	preset_row.add_child(save_preset_btn)
	preset_row.add_child(del_preset_btn)
	col.add_child(_labeled("Presets", preset_row))

	_tag_chips = HFlowContainer.new()
	_tag_chips.add_theme_constant_override("h_separation", 6)
	_tag_chips.add_theme_constant_override("v_separation", 6)
	var tag_hint := Label.new()
	tag_hint.text = "Click a tag: ✓ only clips with it · ✕ never clips with it · again to clear."
	tag_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(tag_hint, UITheme.DARK_TEXT, 11)
	_tag_match_lbl = Label.new()
	_tag_match_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_no_tags_lbl = Label.new()
	_no_tags_lbl.text = "No tags yet — give clips tags in the library to build runs from them."
	_no_tags_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(_no_tags_lbl, UITheme.DARK_TEXT, 12)
	var tag_box := VBoxContainer.new()
	tag_box.add_theme_constant_override("separation", 4)
	tag_box.add_child(_no_tags_lbl)
	tag_box.add_child(_tag_chips)
	tag_box.add_child(tag_hint)
	tag_box.add_child(_tag_match_lbl)
	col.add_child(_labeled("Clip tags", tag_box))

	# Length mode + values.
	_mode_opt = OptionButton.new()
	_mode_opt.add_item("By round count")
	_mode_opt.add_item("By session time")
	_mode_opt.item_selected.connect(func(_i: int) -> void: _sync_mode_rows())
	col.add_child(_labeled("Length mode", _mode_opt))

	_count_spin = _make_spin(1, 100, 10, 1)
	col.add_child(_labeled("Round count", _count_spin))

	_time_spin = _make_spin(1, 240, 20, 1)
	col.add_child(_labeled("Target minutes", _time_spin))

	# Round length (in-parts cutting): a checkbox to enable it plus the log-mapped
	# range slider that picks the target window. Off = today's whole-clip behavior.
	_cut_parts_check = CheckButton.new()
	_cut_parts_check.text = "CUT INTO PARTS"
	_cut_parts_check.button_pressed = true  # feature is opt-out for new users (§8.1)
	col.add_child(_cut_parts_check)

	_part_range = RangeSlider.new()
	_part_range.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The handles show SECONDS — their raw 0–100 track positions (e.g. "38" for 60 s) read as a
	# different range from the "Aim" line beneath them.
	_part_range.value_format = func(v: float) -> String: return "%d s" % _slider_to_secs(v)
	_part_range.range_changed.connect(_on_part_range_changed)
	_part_range_lbl = Label.new()
	UITheme.style_label(_part_range_lbl, UITheme.DARK_TEXT, 12)
	# Via the helper rather than a hand-written literal: it is the one place that reads
	# the seconds back out of the slider, so the initial label can't disagree with what
	# _read_settings will report.
	_set_part_range(60, 180)
	var part_range_box := VBoxContainer.new()
	part_range_box.add_theme_constant_override("separation", 3)
	part_range_box.add_child(_part_range)
	part_range_box.add_child(_part_range_lbl)
	# The handles are a target, not a hard cut: rounds are stitched from whole script beats and
	# the intense ones aim shorter, so actual length varies. Say so, so "15 s" that lands at 45 s
	# reads as expected behaviour rather than a bug.
	var part_range_hint := Label.new()
	part_range_hint.text = (
		"A target, not a cut: rounds are built from whole stretches of script and aim shorter when "
		+ "intense, so length varies. A round can end early where the intensity changes or the script "
		+ "pauses (over 5 s — or 20 s while it's still under the low handle), and a video's last round "
		+ "can be short."
	)
	part_range_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(part_range_hint, UITheme.DARK_TEXT, 11)
	part_range_box.add_child(part_range_hint)
	col.add_child(_labeled("Target round length", part_range_box))

	# How hard intensity pulls a round's target length (RandomizerParts.target_length_ms). Signed:
	# right = intense rounds aim shorter (the classic feel), centre = length ignores intensity,
	# left = intense rounds aim longer (endurance). Stored as a fraction in [-1, 1].
	_coupling_slider = HSlider.new()
	_coupling_slider.min_value = -100
	_coupling_slider.max_value = 100
	_coupling_slider.step = 5
	_coupling_slider.value = 50  # softened default (+0.5): hard → shorter, but not to the floor
	_coupling_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_coupling_lbl = Label.new()
	UITheme.style_label(_coupling_lbl, UITheme.DARK_TEXT, 12)
	_coupling_slider.value_changed.connect(
		func(v: float) -> void: _coupling_lbl.text = _coupling_text(v)
	)
	_coupling_lbl.text = _coupling_text(_coupling_slider.value)
	var coupling_box := VBoxContainer.new()
	coupling_box.add_theme_constant_override("separation", 3)
	coupling_box.add_child(_coupling_slider)
	coupling_box.add_child(_coupling_lbl)
	col.add_child(_labeled("Intensity → length", coupling_box))

	# One clip per video: with cutting on, a long video is split into several parts and more than
	# one could be drawn into a run — this caps it at a single part per source video.
	_unique_sources_check = CheckButton.new()
	_unique_sources_check.text = "ONE CLIP PER VIDEO"
	_unique_sources_check.tooltip_text = UITheme.wrap_tip(
		"Never play two clips cut from the same source video in one run."
	)
	col.add_child(_unique_sources_check)

	# Vibrator-only clips (a vibration script, no stroke). On by default; turn off on a stroker-only
	# device where they'd feel like dead rounds.
	_include_vib_only_check = CheckButton.new()
	_include_vib_only_check.text = "INCLUDE VIBRATOR-ONLY CLIPS"
	_include_vib_only_check.button_pressed = true
	_include_vib_only_check.tooltip_text = UITheme.wrap_tip(
		"Include clips that have only a vibration script (no stroke funscript) in runs."
	)
	col.add_child(_include_vib_only_check)

	# Effect chance slider.
	_effect_slider = HSlider.new()
	_effect_slider.min_value = 0
	_effect_slider.max_value = 100
	_effect_slider.step = 5
	_effect_slider.value = 0
	_effect_slider.custom_minimum_size = Vector2(140, 0)
	_effect_val = Label.new()
	UITheme.style_label(_effect_val, UITheme.DARK_TEXT, 13)
	_effect_slider.value_changed.connect(func(v: float) -> void: _effect_val.text = "%d%%" % int(v))
	_effect_val.text = "0%"
	var eff_row := HBoxContainer.new()
	_effect_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	eff_row.add_child(_effect_slider)
	eff_row.add_child(_effect_val)
	col.add_child(_labeled("Effect-round chance", eff_row))

	_shop_spin = _make_spin(0, 20, 0, 1)
	col.add_child(_labeled("Shop every N rounds (0=off)", _shop_spin))

	_boss_check = CheckButton.new()
	_boss_check.text = "BOSS FINALE"
	col.add_child(_boss_check)

	_intensity_check = CheckButton.new()
	_intensity_check.text = "INTENSITY BUILD-UP"
	col.add_child(_intensity_check)

	_seed_field = LineEdit.new()
	_seed_field.placeholder_text = "random"
	col.add_child(_labeled("Seed (blank = random)", _seed_field))

	_sync_mode_rows()
	_refresh_presets()
	return col


# ── Presets ──────────────────────────────────────────────────────────────────


# Rebuilds the dropdown from disk. Item 0 is a non-preset placeholder.
func _refresh_presets() -> void:
	_preset_opt.clear()
	_preset_opt.add_item("— Load preset —")
	for p: Dictionary in RandomizerPresets.load_all():
		_preset_opt.add_item(str(p.get("name", "")))


func _on_preset_selected(idx: int) -> void:
	if idx <= 0:
		return  # the placeholder
	var presets: Array = RandomizerPresets.load_all()
	if idx - 1 < presets.size():
		_apply_settings((presets[idx - 1] as Dictionary).get("settings", {}))


func _on_save_preset_pressed() -> void:
	var field := LineEdit.new()
	field.placeholder_text = "Preset name"
	field.custom_minimum_size = Vector2(260, 0)
	UITheme.style_line_edit(field)
	# Prefill with the current preset's name if one is selected (overwrite it).
	if _preset_opt.selected > 0:
		field.text = _preset_opt.get_item_text(_preset_opt.selected)
	_open_confirm_modal(
		"Save Preset", "", "SAVE", UITheme.PURPLE_BRIGHT, _save_preset_named.bind(field), field
	)


func _save_preset_named(field: LineEdit) -> void:
	var preset_name: String = field.text.strip_edges()
	if preset_name != "":
		RandomizerPresets.add(preset_name, _preset_settings())
		_refresh_presets()
		_select_preset(preset_name)


# A themed confirm modal in place of the engine's grey ConfirmationDialog: an optional body line, an
# optional text field (Enter in it confirms), then the confirm and cancel buttons. The confirm button runs
# `on_confirm` and closes the modal; cancel, or Esc, only closes it. Focus goes to the field when there is
# one, else to the confirm button, as the engine's dialog did.
func _open_confirm_modal(
	title: String,
	body_text: String,
	confirm_text: String,
	confirm_accent: Color,
	on_confirm: Callable,
	field: LineEdit = null,
	cancel_text: String = "CANCEL"
) -> void:
	_close_confirm_modal()
	var parts: Dictionary = UITheme.build_centered_modal(
		title, UITheme.PURPLE_BRIGHT, Vector2i(560, 320 if body_text != "" else 200)
	)
	_confirm_modal = parts["modal"]
	var column: VBoxContainer = parts["vbox"]
	if body_text != "":
		var body: Label = Label.new()
		body.text = body_text
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.custom_minimum_size = Vector2(480, 0)  # an autowrap label with no width grows tall
		UITheme.style_label(body, UITheme.WHITE_SOFT, 14)
		column.add_child(body)
	if field != null:
		field.text_submitted.connect(_on_confirm_field_submitted.bind(on_confirm))
		column.add_child(field)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var confirm_btn: Button = Button.new()
	confirm_btn.text = confirm_text
	UITheme.style_button(confirm_btn, confirm_accent)
	confirm_btn.pressed.connect(_on_confirm_modal_confirmed.bind(on_confirm))
	buttons.add_child(confirm_btn)
	var cancel_btn: Button = Button.new()
	cancel_btn.text = cancel_text
	UITheme.style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(_close_confirm_modal)
	buttons.add_child(cancel_btn)
	UITheme.cancel_on_escape(_confirm_modal, _close_confirm_modal)
	add_child(_confirm_modal)
	# The modal blocks the mouse but not the keyboard; taking focus keeps Enter off the buttons beneath.
	# A confirm that destroys something (the danger accent) starts on the safe button, so a stray Enter
	# does nothing.
	if field != null:
		field.grab_focus.call_deferred()
	elif confirm_accent == UITheme.DANGER:
		cancel_btn.grab_focus.call_deferred()
	else:
		confirm_btn.grab_focus.call_deferred()


func _on_confirm_modal_confirmed(on_confirm: Callable) -> void:
	on_confirm.call()
	_close_confirm_modal()


func _on_confirm_field_submitted(_text: String, on_confirm: Callable) -> void:
	_on_confirm_modal_confirmed(on_confirm)


func _close_confirm_modal() -> void:
	if is_instance_valid(_confirm_modal):
		_confirm_modal.queue_free()
	_confirm_modal = null


func _on_delete_preset_pressed() -> void:
	var idx: int = _preset_opt.selected
	if idx <= 0:
		return
	RandomizerPresets.remove(_preset_opt.get_item_text(idx))
	_refresh_presets()


# Selects the dropdown item matching `name` (no-op if not present).
func _select_preset(name: String) -> void:
	for i: int in _preset_opt.item_count:
		if _preset_opt.get_item_text(i) == name:
			_preset_opt.selected = i
			return


# Current settings minus the seed — a preset is a style, not a specific roll.
func _preset_settings() -> Dictionary:
	var s: Dictionary = _read_settings()
	s.erase("seed")
	return s


# Applies a stored preset to the controls (leaves the seed field untouched).
func _apply_settings(s: Dictionary) -> void:
	_mode_opt.selected = 1 if str(s.get("length_mode", "count")) == "time" else 0
	_count_spin.value = int(s.get("round_count", 10))
	_time_spin.value = float(s.get("target_minutes", 20.0))
	_effect_slider.value = float(s.get("effect_pct", 0.0)) * 100.0
	_boss_check.button_pressed = bool(s.get("boss_finale", false))
	_intensity_check.button_pressed = bool(s.get("intensity_order", false))
	_shop_spin.value = int(s.get("shop_every", 0))
	# Fallback false: a preset saved before this feature existed describes the old
	# whole-clip behavior and must reproduce it exactly (unlike the UI's initial
	# state, which defaults to true — see _build_settings_column).
	_cut_parts_check.button_pressed = bool(s.get("cut_parts", false))
	_set_part_range(int(s.get("part_min_s", 60)), int(s.get("part_max_s", 180)))
	# Fallback +0.5 matches RandomizerParts.DEFAULT_CFG: a preset saved before this control existed
	# reproduces the softened default, not full strength.
	_coupling_slider.value = float(s.get("intensity_length_coupling", 0.5)) * 100.0
	_unique_sources_check.button_pressed = bool(s.get("unique_sources", false))
	_include_vib_only_check.button_pressed = bool(s.get("include_vib_only", true))
	# A preset saved before tags could be filtered has neither list, and so draws from everything —
	# exactly what it did when it was saved.
	_tag_filter.clear()
	for t: Variant in RandomizerLibrary.normalize_tags(s.get("tags_include", [])):
		_tag_filter[t] = TAG_ONLY
	for t: Variant in RandomizerLibrary.normalize_tags(s.get("tags_exclude", [])):
		_tag_filter[t] = TAG_NEVER
	if _lib_list != null:
		_refresh_library()  # rebuilds the chips too
	else:
		_refresh_tag_chips()
	_sync_mode_rows()


# A label above a control, returned as a small VBox.
func _labeled(text: String, control: Control) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var lbl := Label.new()
	lbl.text = text
	UITheme.style_label(lbl, UITheme.DARK_TEXT, 12)
	box.add_child(lbl)
	box.add_child(control)
	return box


func _make_spin(lo: float, hi: float, val: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = val
	return s


# Show only the value control relevant to the chosen length mode.
func _sync_mode_rows() -> void:
	var by_time: bool = _mode_opt.selected == 1
	_count_spin.get_parent().visible = not by_time
	_time_spin.get_parent().visible = by_time


# ── Round-length range (RangeSlider ↔ seconds, log-mapped per contract §8.2) ────


# Slider [0,100] → seconds (logarithmic — a linear map would bunch the 60-180s
# default in the track's left quarter and make it unusable).
func _slider_to_secs(v: float) -> int:
	return roundi(
		PART_RANGE_MIN_S * pow(PART_RANGE_MAX_S / PART_RANGE_MIN_S, clampf(v, 0.0, 100.0) / 100.0)
	)


# Seconds → slider [0,100]. log() in GDScript is natural log; the base cancels out.
func _secs_to_slider(s: float) -> float:
	var x: float = clampf(s, PART_RANGE_MIN_S, PART_RANGE_MAX_S)
	return clampf(
		100.0 * log(x / PART_RANGE_MIN_S) / log(PART_RANGE_MAX_S / PART_RANGE_MIN_S), 0.0, 100.0
	)


# Moves the handles without emitting range_changed, then updates the seconds label
# (the slider's own labels only ever show 0-100). The label is read back OUT of the
# slider instead of echoing the request: set_range_values clamps to hi >= lo + 1, so a
# narrow request lands somewhere else — and _read_settings reports the slider, not the
# request. Same source for both, no drift.
func _set_part_range(lo_s: int, hi_s: int) -> void:
	_part_range.set_range_values(_secs_to_slider(float(lo_s)), _secs_to_slider(float(hi_s)))
	_part_range_lbl.text = _part_range_text(
		_slider_to_secs(_part_range.lo), _slider_to_secs(_part_range.hi)
	)


func _on_part_range_changed(lo: float, hi: float) -> void:
	_part_range_lbl.text = _part_range_text(_slider_to_secs(lo), _slider_to_secs(hi))


# The value line under the slider. "Aim" rather than a bare range on purpose: the handles are a
# TARGET the generator biases each round toward, not a guaranteed clip length (see the hint below
# the slider and _buffer_round_count / RandomizerParts._tile).
func _part_range_text(lo_secs: int, hi_secs: int) -> String:
	return "Aim: %d–%d s per round" % [lo_secs, hi_secs]


# The value line under the intensity→length slider. Names the DIRECTION in words so the signed
# handle reads at a glance; magnitude is the pull strength as a percentage.
func _coupling_text(v: float) -> String:
	if v > 0:
		return "Hard rounds aim shorter · %d%%" % int(v)
	if v < 0:
		return "Hard rounds aim longer · %d%%" % int(absf(v))
	return "Length ignores intensity"


# ── Library list ─────────────────────────────────────────────────────────────


func _refresh_library() -> void:
	if _lib_list == null:
		return
	for c: Node in _lib_list.get_children():
		c.queue_free()
	var entries: Array = RandomizerLibrary.get_all()
	_sync_btn.visible = not RandomizerLibrary.stash_entries().is_empty()
	_refresh_tag_chips()
	_prune_selection(entries)
	_row_checks.clear()
	_shown_ids = []
	var query: String = _lib_search.text.strip_edges().to_lower() if _lib_search != null else ""
	# The run's tag filter narrows the list too, so ticking a tag shows the clips a run would draw from
	# and ✕-ing one hides them.
	var include: Array = _filtered_tags(TAG_ONLY)
	var exclude: Array = _filtered_tags(TAG_NEVER)
	var shown: Array = entries.filter(
		func(e: Dictionary) -> bool:
			return (
				_matches_search(e, query)
				and RandomizerGenerator.matches_tags(e.get("tags", []), include, exclude)
			)
	)
	for e: Dictionary in shown:
		_shown_ids.append(str(e["id"]))
	_lib_count.text = (
		tr("CLIP LIBRARY  (%d)") % entries.size()
		if shown.size() == entries.size()
		else tr("CLIP LIBRARY  (%d of %d shown)") % [shown.size(), entries.size()]
	)
	if entries.is_empty():
		_lib_list.add_child(_make_drop_area())
		_refresh_selection_bar()
		return
	if shown.is_empty():
		var empty := Label.new()
		empty.text = (
			'No clips match "%s".' % query
			if query != "" and _tag_filter.is_empty()
			else "No clips match the search and tag filter."
		)
		UITheme.style_label(empty, UITheme.TEXT_HINT, 14)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lib_list.add_child(empty)
		_refresh_selection_bar()
		return
	for entry: Dictionary in shown:
		_lib_list.add_child(_make_row(entry))
	_refresh_selection_bar()


# A clip is shown when the search is empty, or appears in its name or any of its tags.
func _matches_search(entry: Dictionary, query: String) -> bool:
	if query == "" or str(entry.get("name", "")).to_lower().contains(query):
		return true
	for t: Variant in entry.get("tags", []):
		if str(t).contains(query):
			return true
	return false


# ── Tag filter (run settings) ────────────────────────────────────────────────


# Rebuilds the chips from the library's tags. A tag the filter names but no clip carries any more
# (a preset from before a retag) still gets a chip, at 0, so it can be seen and cleared rather than
# silently emptying every run.
func _refresh_tag_chips() -> void:
	if _tag_chips == null:
		return
	for c: Node in _tag_chips.get_children():
		c.queue_free()
	var counts: Dictionary = RandomizerLibrary.tag_counts()
	var tags: Array = counts.keys()
	for t: Variant in _tag_filter:
		if not tags.has(t):
			tags.append(t)
	tags.sort()
	_no_tags_lbl.visible = tags.is_empty()
	for t: Variant in tags:
		_tag_chips.add_child(_make_tag_chip(str(t), int(counts.get(t, 0))))
	_update_tag_match()


func _make_tag_chip(tag: String, count: int) -> Button:
	var state: int = int(_tag_filter.get(tag, 0))
	var chip := Button.new()
	chip.focus_mode = Control.FOCUS_NONE
	var mark: String = "✓ " if state == TAG_ONLY else ("✕ " if state == TAG_NEVER else "")
	chip.text = "%s%s  %d" % [mark, tag, count]
	var accent: Color = UITheme.PURPLE_MID
	if state == TAG_ONLY:
		accent = UITheme.CYAN
	elif state == TAG_NEVER:
		accent = UITheme.MAGENTA
	UITheme.style_button_subtle(chip, accent, 10, 4, 12)
	chip.pressed.connect(_cycle_tag.bind(tag))
	return chip


func _cycle_tag(tag: String) -> void:
	match int(_tag_filter.get(tag, 0)):
		0:
			_tag_filter[tag] = TAG_ONLY
		TAG_ONLY:
			_tag_filter[tag] = TAG_NEVER
		_:
			_tag_filter.erase(tag)
	_refresh_library()  # rebuilds the chips too


func _filtered_tags(state: int) -> Array:
	var out: Array = []
	for t: Variant in _tag_filter:
		if int(_tag_filter[t]) == state:
			out.append(t)
	out.sort()
	return out


# How much of the library the current filter leaves — by the generator's own rule, so the number
# here is the pool a run will actually draw from (before part cutting and the vibrator-only switch).
func _update_tag_match() -> void:
	var entries: Array = RandomizerLibrary.get_all()
	if _tag_filter.is_empty():
		_tag_match_lbl.text = tr("Runs draw from all %d clips.") % entries.size()
		UITheme.style_label(_tag_match_lbl, UITheme.DARK_TEXT, 12)
		return
	var include: Array = _filtered_tags(TAG_ONLY)
	var exclude: Array = _filtered_tags(TAG_NEVER)
	var matching: int = 0
	for e: Dictionary in entries:
		if RandomizerGenerator.matches_tags(e.get("tags", []), include, exclude):
			matching += 1
	_tag_match_lbl.text = tr("%d of %d clips match.") % [matching, entries.size()]
	UITheme.style_label(
		_tag_match_lbl, UITheme.STATUS_WARNING if matching == 0 else UITheme.STATUS_INFO, 12
	)


# ── Tagging (library) ────────────────────────────────────────────────────────


# The panel that acts on the selection: how many clips are ticked, a chip per library tag showing how
# many of them carry it, and a box for a brand-new tag. Hidden while nothing is ticked.
func _build_selection_bar() -> Control:
	_selection_bar = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = UITheme.CARD_BG
	style.border_color = UITheme.CYAN
	style.set_border_width_all(1)
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.set_content_margin_all(10)
	_selection_bar.add_theme_stylebox_override("panel", style)
	_selection_bar.visible = false

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_selection_bar.add_child(box)

	var head := HBoxContainer.new()
	_selection_lbl = Label.new()
	_selection_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_label(_selection_lbl, UITheme.CYAN, 13, true)
	head.add_child(_selection_lbl)
	var clear_btn := Button.new()
	clear_btn.text = "CLEAR"
	UITheme.style_button(clear_btn, UITheme.PURPLE_MID, 10, 4, 11)
	clear_btn.pressed.connect(_clear_selection)
	head.add_child(clear_btn)
	box.add_child(head)

	var hint := Label.new()
	hint.text = "Click a tag to add it to every selected clip — or, if they all have it, to remove it."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(hint, UITheme.DARK_TEXT, 11)
	box.add_child(hint)

	_selection_chips = HFlowContainer.new()
	_selection_chips.add_theme_constant_override("h_separation", 6)
	_selection_chips.add_theme_constant_override("v_separation", 6)
	box.add_child(_selection_chips)

	_selection_new_tag = LineEdit.new()
	_selection_new_tag.placeholder_text = "+ new tag for the selected clips (Enter)"
	_selection_new_tag.text_submitted.connect(_on_selection_new_tag)
	box.add_child(_selection_new_tag)
	return _selection_bar


# A row's tick. Shift-click ticks (or unticks) every listed clip between the last one clicked and this.
func _on_row_checked(on: bool, id: String) -> void:
	var ids: Array = [id]
	if Input.is_key_pressed(KEY_SHIFT) and _shown_ids.has(_last_checked_id):
		var a: int = _shown_ids.find(_last_checked_id)
		var b: int = _shown_ids.find(id)
		ids = _shown_ids.slice(mini(a, b), maxi(a, b) + 1)
	for rid: Variant in ids:
		_set_selected(str(rid), on)
	_last_checked_id = id
	_refresh_selection_bar()


func _on_select_shown_pressed() -> void:
	var select: bool = not _all_shown_selected()
	for id: Variant in _shown_ids:
		_set_selected(str(id), select)
	_refresh_selection_bar()


func _clear_selection() -> void:
	for id: Variant in _selected_ids.keys():
		_set_selected(str(id), false)
	_refresh_selection_bar()


func _set_selected(id: String, on: bool) -> void:
	if on:
		_selected_ids[id] = true
	else:
		_selected_ids.erase(id)
	var check: CheckBox = _row_checks.get(id)
	if check != null and is_instance_valid(check):
		check.set_pressed_no_signal(on)


func _all_shown_selected() -> bool:
	if _shown_ids.is_empty():
		return false
	for id: Variant in _shown_ids:
		if not _selected_ids.has(id):
			return false
	return true


# A removed clip can't stay selected — it would count toward the bar and receive tags it can't hold.
func _prune_selection(entries: Array) -> void:
	var present: Dictionary = {}
	for e: Dictionary in entries:
		present[str(e["id"])] = true
	for id: Variant in _selected_ids.keys():
		if not present.has(id):
			_selected_ids.erase(id)


# Shows the bar when anything is ticked, with a chip per library tag: ✓ when every selected clip has
# it (click removes it from all), "k/n" when some do and plain when none do (click adds it to all).
func _refresh_selection_bar() -> void:
	if _selection_bar == null:
		return
	var ids: Array = _selected_ids.keys()
	_select_shown_btn.text = "DESELECT SHOWN" if _all_shown_selected() else "SELECT SHOWN"
	_selection_bar.visible = not ids.is_empty()
	if ids.is_empty():
		return
	var hidden: int = 0
	for id: Variant in ids:
		if not _shown_ids.has(id):
			hidden += 1
	_selection_lbl.text = (
		tr("%d SELECTED") % ids.size()
		if hidden == 0
		else tr("%d SELECTED  (%d NOT SHOWN)") % [ids.size(), hidden]
	)

	for c: Node in _selection_chips.get_children():
		c.queue_free()
	var have: Dictionary = {}  # tag → how many selected clips carry it
	for e: Dictionary in RandomizerLibrary.get_all():
		if not _selected_ids.has(str(e["id"])):
			continue
		for t: Variant in e.get("tags", []):
			have[t] = int(have.get(t, 0)) + 1
	var tags: Array = RandomizerLibrary.tag_counts().keys()
	tags.sort()
	for t: Variant in tags:
		_selection_chips.add_child(_make_selection_chip(str(t), int(have.get(t, 0)), ids.size()))


func _make_selection_chip(tag: String, count: int, total: int) -> Button:
	var chip := Button.new()
	chip.focus_mode = Control.FOCUS_NONE
	var everywhere: bool = count == total
	if everywhere:
		chip.text = "✓ %s" % tag
		chip.tooltip_text = UITheme.wrap_tip(tr('Remove "%s" from all %d selected.') % [tag, total])
	else:
		chip.text = tag if count == 0 else "%s  %d/%d" % [tag, count, total]
		chip.tooltip_text = UITheme.wrap_tip(tr('Add "%s" to all %d selected.') % [tag, total])
	var accent: Color = UITheme.PURPLE_MID
	if everywhere:
		accent = UITheme.CYAN
	elif count > 0:
		accent = UITheme.PURPLE_BRIGHT
	UITheme.style_button_subtle(chip, accent, 10, 4, 12)
	chip.pressed.connect(_toggle_tag_on_selection.bind(tag, everywhere))
	return chip


func _toggle_tag_on_selection(tag: String, remove: bool) -> void:
	var ids: Array = _selected_ids.keys()
	if remove:
		RandomizerLibrary.remove_tag(ids, tag)
	else:
		RandomizerLibrary.add_tag(ids, tag)
	_status.text = (
		'%s "%s" %s %d clip%s.'
		% [
			"Removed" if remove else "Added",
			tag,
			"from" if remove else "to",
			ids.size(),
			"" if ids.size() == 1 else "s",
		]
	)


func _on_selection_new_tag(text: String) -> void:
	var tags: Array = _parse_tags(text)
	if tags.is_empty():
		return
	for t: Variant in tags:
		_toggle_tag_on_selection(str(t), false)
	_selection_new_tag.text = ""


# Saves a row's tag box. Runs on Enter AND when the box loses focus: Enter alone meant tags typed and
# then clicked away from were quietly dropped. update_entry doesn't refresh the list (that would free
# the box mid-edit), so the chips are refreshed here.
func _commit_row_tags(id: String, field: LineEdit) -> void:
	var tags: Array = _parse_tags(field.text)
	if tags == RandomizerLibrary.get_entry(id).get("tags", []):
		return
	RandomizerLibrary.update_entry(id, {"tags": tags})
	field.text = ", ".join(PackedStringArray(tags))
	_refresh_tag_chips()


func _make_row(entry: Dictionary) -> Control:
	var id: String = str(entry["id"])
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = UITheme.CARD_BG
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	panel.add_child(outer)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	outer.add_child(row)

	var check := CheckBox.new()
	check.focus_mode = Control.FOCUS_NONE
	check.button_pressed = _selected_ids.has(id)
	check.tooltip_text = UITheme.wrap_tip("Select for tagging. Shift-click selects a range.")
	check.toggled.connect(_on_row_checked.bind(id))
	row.add_child(check)
	_row_checks[id] = check

	# Caret → reveal a panel to view AND edit the scripts attached to this video (per-channel drop +
	# clear). Content is built on demand and the expanded/collapsed state survives a library refresh,
	# so editing a channel doesn't fold the panel back up each time.
	var details := MarginContainer.new()
	details.add_theme_constant_override("margin_left", 26)
	var expanded: bool = _expanded_ids.has(id)
	details.visible = expanded
	if expanded:
		details.add_child(_build_script_details(entry))
	var caret := Button.new()
	caret.text = "▾" if expanded else "▸"
	caret.focus_mode = Control.FOCUS_NONE
	caret.custom_minimum_size = Vector2(26, 0)
	caret.tooltip_text = UITheme.wrap_tip("View / edit the scripts attached to this clip")
	UITheme.style_button_subtle(caret, UITheme.PURPLE_MID, 6, 2, 14)
	caret.pressed.connect(
		func() -> void:
			if details.get_child_count() == 0:
				details.add_child(_build_script_details(entry))
			var now_visible: bool = not details.visible
			details.visible = now_visible
			caret.text = "▾" if now_visible else "▸"
			if now_visible:
				_expanded_ids[id] = true
			else:
				_expanded_ids.erase(id)
	)
	row.add_child(caret)

	var name_box := VBoxContainer.new()
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_lbl := Label.new()
	name_lbl.text = str(entry["name"])
	UITheme.style_label(name_lbl, UITheme.WHITE_SOFT, 14)
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_box.add_child(name_lbl)
	var has_fs: bool = str(entry.get("funscript_src", "")) != ""
	var vib_only: bool = bool(entry.get("vib_only", false))
	var meta_lbl := Label.new()
	var secs: int = int(entry.get("duration_ms", 0)) / 1000
	var fs_note: String
	var note_color: Color
	if has_fs:
		fs_note = "%d acts" % int(entry.get("action_count", 0))
		note_color = UITheme.DARK_TEXT
	elif vib_only:
		fs_note = "♪ vibrator only · %d acts" % int(entry.get("action_count", 0))
		note_color = UITheme.CYAN
	else:
		fs_note = "⚠ needs funscript"
		note_color = UITheme.AMBER
	meta_lbl.text = "%d:%02d  •  %s" % [secs / 60, secs % 60, fs_note]
	UITheme.style_label(meta_lbl, note_color, 11)
	name_box.add_child(meta_lbl)
	var flag_note: String = StashSync.flag_text(str(entry.get("stash_flag", "")))
	if flag_note != "":
		var flag_lbl := Label.new()
		flag_lbl.text = flag_note
		flag_lbl.tooltip_text = (
			UITheme
			. wrap_tip(
				"The last SYNC didn't find this clip's Stash scene. SYNC again once it's back, or remove it."
			)
		)
		flag_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		UITheme.style_label(flag_lbl, UITheme.STATUS_WARNING, 11)
		name_box.add_child(flag_lbl)

	# Parts line: shows the stored beats (from import-time analysis), not the
	# tiling that only exists once Generate runs with a live rng — the card can't
	# know that in advance.
	var parts_lbl := Label.new()
	var beats: Array = entry.get("parts", [])
	if not beats.is_empty():
		var total_ms: int = 0
		for b: Dictionary in beats:
			total_ms += int(b.get("out_ms", 0)) - int(b.get("in_ms", 0))
		var avg_s: int = roundi(float(total_ms) / float(beats.size()) / 1000.0)
		parts_lbl.text = tr("%d parts · ø %d s") % [beats.size(), avg_s]
	elif has_fs:
		parts_lbl.text = "whole clip (no parts found)"
	else:
		parts_lbl.text = "whole clip"
	UITheme.style_label(parts_lbl, UITheme.DARK_TEXT, 11)
	name_box.add_child(parts_lbl)
	row.add_child(name_box)

	# Scripts are attached / cleared inside the caret-expanded details panel now (per channel), so a
	# clip that already has a stroke script can still gain vibration or axis scripts.

	# Tags.
	var tags_field := LineEdit.new()
	tags_field.placeholder_text = "tags,comma"
	tags_field.text = ", ".join(PackedStringArray(entry.get("tags", [])))
	tags_field.custom_minimum_size = Vector2(140, 0)
	tags_field.text_submitted.connect(func(_t: String) -> void: _commit_row_tags(id, tags_field))
	tags_field.focus_exited.connect(_commit_row_tags.bind(id, tags_field))
	row.add_child(_labeled("tags", tags_field))

	# Intensity 1-5.
	var inten := _make_spin(1, 5, int(entry.get("intensity", 3)), 1)
	inten.value_changed.connect(
		func(v: float) -> void: RandomizerLibrary.update_entry(id, {"intensity": int(v)})
	)
	row.add_child(_labeled("intensity", inten))

	# Weight.
	var weight := _make_spin(0.1, 10.0, float(entry.get("weight", 1.0)), 0.1)
	weight.value_changed.connect(
		func(v: float) -> void: RandomizerLibrary.update_entry(id, {"weight": v})
	)
	row.add_child(_labeled("weight", weight))

	var del := UITheme.make_icon_btn("✕", false, UITheme.DANGER)
	del.pressed.connect(func() -> void: RandomizerLibrary.remove_entry(id))
	row.add_child(del)

	outer.add_child(details)
	return panel


# The caret-expanded script editor: one drop-zone-and-clear row per channel — the main stroke, then
# each attached axis and vibration channel — plus an "add" row that routes NEW files to their channel
# by filename suffix. A per-channel zone here means a clip that already has a stroke script can still
# gain vibration/axis scripts (which the old top-row zone couldn't do).
func _build_script_details(entry: Dictionary) -> Control:
	var id: String = str(entry["id"])
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	# Main stroke: always shown so it can be attached, replaced, or cleared.
	box.add_child(_channel_row(id, "main", "", str(entry.get("funscript_src", ""))))
	var axis: Dictionary = entry.get("axis_src", {})
	for code: Variant in axis:
		box.add_child(_channel_row(id, "axis", str(code), str(axis[code])))
	var vib: Dictionary = entry.get("vib_src", {})
	for ch: Variant in vib:
		box.add_child(_channel_row(id, "vib", str(ch), str(vib[ch])))

	# Add-more: a multi zone that routes NEW files to their channels by filename suffix — the way to
	# add channels the clip doesn't have yet (e.g. a vibration script onto a stroke-only clip).
	var add_line := HBoxContainer.new()
	add_line.add_theme_constant_override("separation", 8)
	var add_tag := Label.new()
	add_tag.text = "+ ADD"
	add_tag.custom_minimum_size = Vector2(90, 0)
	UITheme.style_label(add_tag, UITheme.PURPLE_BRIGHT, 11, true)
	add_line.add_child(add_tag)
	var add_dz := DropZoneScript.new()
	add_dz.accepted_extensions = JourneyData.FUNSCRIPT_EXTENSIONS
	add_dz.multi = true
	add_dz.picker_title = "Select funscripts (routed by filename suffix)"
	add_dz.picker_filters = ["*.funscript ; Funscripts"]
	add_dz.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_dz.custom_minimum_size = Vector2(200, 0)
	add_dz.files_dropped.connect(func(paths: PackedStringArray) -> void: _attach_scripts(id, paths))
	add_line.add_child(add_dz)
	box.add_child(add_line)
	return box


# One channel's editor row: a tag, a single-file drop zone showing the current script (drop replaces
# this exact channel), and a clear button (disabled when empty).
func _channel_row(id: String, kind: String, channel: String, current_path: String) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)

	var tag := Label.new()
	tag.text = _channel_tag(kind, channel)
	tag.custom_minimum_size = Vector2(90, 0)
	UITheme.style_label(tag, UITheme.CYAN, 11, true)
	line.add_child(tag)

	var dz := DropZoneScript.new()
	dz.accepted_extensions = JourneyData.FUNSCRIPT_EXTENSIONS
	dz.picker_title = "Select a funscript for %s" % _channel_tag(kind, channel)
	dz.picker_filters = ["*.funscript ; Funscripts"]
	dz.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dz.custom_minimum_size = Vector2(200, 0)
	if current_path != "":
		dz.set_file(current_path, false)  # show the attached file without re-triggering
	dz.file_dropped.connect(
		func(path: String) -> void: RandomizerLibrary.set_channel_script(id, kind, channel, path)
	)
	line.add_child(dz)

	var clear := UITheme.make_icon_btn("✕", false, UITheme.DANGER)
	clear.disabled = current_path == ""
	clear.tooltip_text = UITheme.wrap_tip("Remove this script")
	clear.pressed.connect(func() -> void: RandomizerLibrary.clear_channel_script(id, kind, channel))
	line.add_child(clear)
	return line


# The label for a channel row: "STROKE" for the main script, "AXIS <code>" / "VIB <channel>" otherwise.
func _channel_tag(kind: String, channel: String) -> String:
	match kind:
		"axis":
			return tr("AXIS %s") % channel
		"vib":
			return tr("VIB %s") % channel
		_:
			return tr("STROKE")


# Routes a dropped/multi-selected batch of funscripts to a clip's channels by filename suffix (main /
# axis / vibration), then attaches the whole bundle in one call — so a user completes a clip's scripts
# by selecting them all at once instead of a file at a time.
func _attach_scripts(id: String, paths: PackedStringArray) -> void:
	var routed: Dictionary = ImportScanner.classify_script_paths(paths)
	RandomizerLibrary.set_scripts(
		id, str(routed["funscript"]), routed["axis"] as Dictionary, routed["vib"] as Dictionary
	)


func _parse_tags(text: String) -> Array:
	return RandomizerLibrary.normalize_tags(Array(text.split(",")))


# ── Add clips ────────────────────────────────────────────────────────────────


func _on_add_pressed() -> void:
	if _busy:
		return
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = _video_filters()
	SettingsService.remember_browse_dir(dialog)  # reopen where the last picker left off
	dialog.files_selected.connect(
		func(paths: PackedStringArray) -> void:
			dialog.queue_free()
			_import_paths(paths)
	)
	dialog.close_requested.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.7)


func _on_folder_pressed() -> void:
	if _busy:
		return
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	SettingsService.remember_browse_dir(dialog)  # reopen where the last picker left off
	dialog.dir_selected.connect(
		func(dir: String) -> void:
			dialog.queue_free()
			_import_paths(PackedStringArray([dir]))
	)
	dialog.close_requested.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.7)


func _on_files_dropped(files: PackedStringArray) -> void:
	if _busy or not is_visible_in_tree() or is_instance_valid(_stash_panel):
		return
	_import_paths(files)


func _on_clear_all_pressed() -> void:
	if _busy or RandomizerLibrary.size() == 0:
		return
	var body_text: String = (
		tr(
			"Remove all %d clips from the randomizer library?\n\nThis also deletes their pooled / transcoded files. Your original video files are NOT touched."
		)
		% RandomizerLibrary.size()
	)
	_open_confirm_modal("Clear Library", body_text, "CLEAR ALL", UITheme.DANGER, _clear_library)


func _clear_library() -> void:
	RandomizerLibrary.clear_all()
	_status.text = "Library cleared."


# Shared import for files, folders, and drops. Expands folders, groups each video
# with its paired funscript + axis/vib scripts (ImportScanner), and pools each into
# the library. Video-less groups are reported as skipped.
func _import_paths(paths: PackedStringArray) -> void:
	if _busy:
		return
	var files: PackedStringArray = ImportScanner.expand_dropped_paths(paths)
	# A drop with no video at all is almost certainly a funscript aimed at a card's
	# drop zone (which handles it separately) — stay silent rather than error.
	if not _has_video(files):
		return
	var res: Dictionary = ImportScanner.build_rounds(files)
	var rounds: Array = res["rounds"]
	if rounds.is_empty():
		_status.text = "No videos found to import."
		return

	_set_busy(true)
	_cancel_requested = false
	# A modal with a progress bar: each add_clip probes the file (an ffprobe subprocess) and
	# segments its funscript, which blocks the frame. Yielding a frame between clips lets the bar
	# repaint and the Cancel button respond, so a big folder no longer freezes the whole app.
	var modal: Dictionary = _show_progress_modal("IMPORTING CLIPS", rounds.size())
	var added: int = 0
	var failed: int = 0
	var cancelled: bool = false
	for i: int in rounds.size():
		var r: Dictionary = rounds[i]
		var nm: String = str(r.get("name", ""))
		_update_import_modal(modal, i, rounds.size(), nm)
		# Paint the "processing clip i" state BEFORE the blocking work, and give Cancel a chance.
		await get_tree().process_frame
		if _cancel_requested:
			cancelled = true
			break
		# Import is fast now — probe only; transcoding is deferred to Generate.
		var add_res: Dictionary = await RandomizerLibrary.add_clip(
			str(r.get("video_path", "")),
			str(r.get("funscript_path", "")),
			r.get("axis_scripts", {}),
			r.get("vib_scripts", {}),
			_parse_tags(_import_tags.text),
			1.0,
			3,
			nm
		)
		if bool(add_res["ok"]):
			added += 1
		else:
			failed += 1
			push_warning("RandomizerScreen: add failed (%s): %s" % [nm, add_res["reason"]])

	_update_import_modal(modal, rounds.size(), rounds.size(), "")
	_close_progress_modal(modal)
	_set_busy(false)
	var msg: String = "Added %d clip%s" % [added, "" if added == 1 else "s"]
	if failed > 0:
		msg += ", %d failed" % failed
	var skipped: int = int(res["skipped_no_video"])
	if skipped > 0:
		msg += ", %d skipped (no video)" % skipped
	if cancelled:
		msg += " (cancelled)"
	_status.text = msg + "."


func _on_stash_pressed() -> void:
	if _busy or is_instance_valid(_stash_panel):
		return
	_stash_panel = StashPanel.new()
	_stash_panel.import_requested.connect(_import_from_stash)
	add_child(_stash_panel)


# Imports the interactive scenes Stash has under `tag_ids` (all when empty), each through
# _apply_stash_scene. A scene already in the library is brought up to date rather than doubled.
func _import_from_stash(tag_ids: Array) -> void:
	var run: Dictionary = await _run_stash_scenes("IMPORTING FROM STASH", tag_ids)
	if not run.is_empty():
		_status.text = _stash_summary(run, tr("from Stash")) + "."


# SYNC: the same pass over the saved tag filter, then a flag on every Stash clip whose scene it no
# longer found, with REMOVE offered for them. Nothing is flagged after a cancelled or failed pass,
# since a partial list would wrongly flag every scene it didn't get to.
func _sync_stash() -> void:
	var tag_ids: Array = SettingsService.get_stash_tag_filter()
	var run: Dictionary = await _run_stash_scenes("SYNCING WITH STASH", tag_ids)
	if run.is_empty():
		return
	var summary: String = _stash_summary(run, "")
	if bool(run["cancelled"]):
		_status.text = summary + "."
		return

	var matched: Dictionary = run["matched"]
	var linked: Array = []
	var unmatched: Array = []
	for entry: Dictionary in RandomizerLibrary.stash_entries():
		var scene_id: String = str(entry["stash"]["scene_id"])
		linked.append(scene_id)
		if not matched.has(scene_id):
			unmatched.append(scene_id)
	# Without a tag filter every interactive scene was fetched, so anything missing is gone. With one,
	# Stash is asked which of the rest it still has.
	var still_present: Dictionary = {}
	if not tag_ids.is_empty() and not unmatched.is_empty():
		var present: Dictionary = await _stash_client().fetch_present_ids(unmatched)
		if not present["ok"]:
			_status.text = summary + ". " + StashClient.error_text(present)
			return
		still_present = present["ids"]
	var flags: Dictionary = StashSync.flags(linked, matched, still_present)
	var flagged: int = 0
	for entry: Dictionary in RandomizerLibrary.stash_entries():
		var flag: String = str(flags.get(str(entry["stash"]["scene_id"]), ""))
		RandomizerLibrary.set_stash_flag(str(entry["id"]), flag)
		if flag != "":
			flagged += 1
	_refresh_library()  # flags change rows' badges, and update_entry doesn't refresh on its own
	_status.text = summary + "."
	if flagged > 0:
		_offer_remove_flagged(flagged)


# Fetches the scenes under `tag_ids` and applies each, behind a progress card titled `title`. Returns
# the tallies ({added, updated, unchanged, failed, unreachable, first_unreachable, cancelled, matched:
# {scene_id: true}}), or {} when the fetch failed or was cancelled (the status line says so).
func _run_stash_scenes(title: String, tag_ids: Array) -> Dictionary:
	if _busy:
		return {}
	_set_busy(true)
	_cancel_requested = false
	var modal: Dictionary = _show_progress_modal(title, 1)
	_update_import_modal(modal, 0, 1, "Asking Stash for its scenes…")
	var fetched: Dictionary = await _stash_client().fetch_scenes(tag_ids)
	if not fetched["ok"] or _cancel_requested:
		_close_progress_modal(modal)
		_set_busy(false)
		_status.text = StashClient.error_text(fetched) if not fetched["ok"] else "Cancelled."
		return {}

	var scenes: Array = fetched["scenes"]
	(modal["bar"] as ProgressBar).max_value = maxi(1, scenes.size())
	var mappings: Array = SettingsService.get_stash_path_mappings()
	var listings: Dictionary = {}  # each folder is listed once for sibling scripts
	var run: Dictionary = {
		"added": 0,
		"updated": 0,
		"unchanged": 0,
		"failed": 0,
		"unreachable": 0,
		"first_unreachable": "",
		"cancelled": false,
		"matched": {},
	}
	for i: int in scenes.size():
		var scene: Dictionary = scenes[i]
		_update_import_modal(modal, i, scenes.size(), str(scene["name"]))
		await get_tree().process_frame
		if _cancel_requested:
			run["cancelled"] = true
			break
		(run["matched"] as Dictionary)[str(scene["id"])] = true
		var outcome: String = await _apply_stash_scene(scene, mappings, listings)
		run[outcome] = int(run[outcome]) + 1
		if outcome == "unreachable" and str(run["first_unreachable"]) == "":
			run["first_unreachable"] = str(scene["path"])

	_update_import_modal(modal, scenes.size(), scenes.size(), "")
	_close_progress_modal(modal)
	_set_busy(false)
	return run


# Brings one Stash scene into the library: imported as a folder import would (multi-axis scripts
# beside it included) when it's new, imported again when its file moved, changed or has new scripts
# (StashSync.needs_reimport), and otherwise just retagged. Returns "added", "updated", "unchanged",
# "failed" or "unreachable" (this PC can't see its file).
func _apply_stash_scene(scene: Dictionary, mappings: Array, listings: Dictionary) -> String:
	var scene_id: String = str(scene["id"])
	var stash_tags: Array = scene["tags"]
	var existing: Dictionary = RandomizerLibrary.find_by_stash_scene(scene_id)
	var local: String = StashClient.local_path(str(scene["path"]), mappings)
	if local == "":
		return "unreachable"
	var siblings: Dictionary = ImportScanner.find_sibling_scripts(
		local.get_base_dir(), local.get_file().get_basename(), listings
	)
	var fingerprint: String = str(scene["fingerprint"])
	if (
		not existing.is_empty()
		and not StashSync.needs_reimport(existing, local, fingerprint, siblings)
	):
		RandomizerLibrary.link_to_stash(str(existing["id"]), scene_id, fingerprint, stash_tags)
		return "unchanged"

	# "Tags for new clips" is for new clips: a clip being updated keeps the tags it has.
	var tags: Array = _parse_tags(_import_tags.text) if existing.is_empty() else []
	var add_res: Dictionary = await RandomizerLibrary.add_clip(
		local,
		str(siblings["funscript"]),
		siblings["axis"],
		siblings["vib"],
		tags + stash_tags,
		1.0,
		3,
		str(scene["name"])
	)
	if not bool(add_res["ok"]):
		push_warning(
			"RandomizerScreen: Stash add failed (%s): %s" % [scene["name"], add_res["reason"]]
		)
		return "failed"
	var id: String = str(add_res["entry"]["id"])
	# A moved file is a new clip id: the old clip's weight, tags and freshness move across first.
	if not existing.is_empty() and str(existing["id"]) != id:
		RandomizerLibrary.carry_over(str(existing["id"]), id)
		RandomizerLibrary.remove_entry(str(existing["id"]))
	RandomizerLibrary.link_to_stash(id, scene_id, fingerprint, stash_tags)
	return "added" if existing.is_empty() else "updated"


# The status line for a pass: what changed, what failed, and what this PC couldn't reach.
func _stash_summary(run: Dictionary, source: String) -> String:
	var added: int = int(run["added"])
	var parts: PackedStringArray = [
		(
			tr("Added %d clip%s" if added == 1 else "Added %d clips%s")
			% [added, (" " + tr(source)) if source != "" else ""]
		)
	]
	if int(run["updated"]) > 0:
		parts.append(tr("updated %d") % int(run["updated"]))
	if int(run["failed"]) > 0:
		parts.append(tr("%d failed") % int(run["failed"]))
	var text: String = ", ".join(parts)
	if int(run["unreachable"]) > 0:
		text += (
			". %d not found from this PC (e.g. %s): add its folder under + STASH"
			% [int(run["unreachable"]), run["first_unreachable"]]
		)
	if bool(run["cancelled"]):
		text += " (cancelled)"
	return text


# After a SYNC that flagged clips: remove them now, or keep them (still skipped) until a later SYNC
# finds their scenes again.
func _offer_remove_flagged(count: int) -> void:
	var body_text: String = (
		tr(
			"Clips from Stash no longer found: %d. Deleted from Stash, or without the tags you import. Generate skips them until a SYNC finds them again.\n\nRemove them from the library? Your video files are NOT touched."
		)
		% count
	)
	_open_confirm_modal(
		"Clips Missing From Stash",
		body_text,
		"REMOVE FLAGGED",
		UITheme.DANGER,
		_remove_flagged_clips,
		null,
		"KEEP"
	)


func _remove_flagged_clips() -> void:
	var removed: int = RandomizerLibrary.remove_stash_flagged()
	_status.text = "Removed %d clip%s." % [removed, "" if removed == 1 else "s"]


func _stash_client() -> StashClient:
	return StashClient.new(
		self, SettingsService.get_stash_address(), SettingsService.get_stash_api_key()
	)


# Full-screen progress card: a title, a bar over `total` steps, a count line, the current clip's name,
# an optional line saying why to wait, and a Cancel button (sets _cancel_requested, checked by the
# caller's loop). It covers the screen, so nothing behind it can be clicked while the work runs.
# Shared by importing and by preparing a run. Returns the node refs the caller refreshes.
func _show_progress_modal(title_text: String, total: int, hint_text: String = "") -> Dictionary:
	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.82)
	overlay.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := PanelContainer.new()
	var ps := StyleBoxFlat.new()
	ps.bg_color = UITheme.PANEL_BG_DEEP
	ps.border_color = UITheme.PURPLE_MID
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(6)
	ps.set_content_margin_all(26)
	panel.add_theme_stylebox_override("panel", ps)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.custom_minimum_size = Vector2(420, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(title, UITheme.PURPLE_BRIGHT, 20, true)
	vbox.add_child(title)

	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = maxi(1, total)
	bar.value = 0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(420, 16)
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = UITheme.CARD_BG_DIM
	bar_bg.border_color = UITheme.PURPLE_DARK
	bar_bg.set_border_width_all(1)
	bar_bg.set_corner_radius_all(4)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = UITheme.PURPLE_BRIGHT
	bar_fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bar_bg)
	bar.add_theme_stylebox_override("fill", bar_fill)
	vbox.add_child(bar)

	var count := Label.new()
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(count, UITheme.WHITE_SOFT, 14, false)
	vbox.add_child(count)

	var name_lbl := Label.new()
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.custom_minimum_size = Vector2(420, 0)
	UITheme.style_label(name_lbl, UITheme.DARK_TEXT, 12, false)
	vbox.add_child(name_lbl)

	if hint_text != "":
		var hint := Label.new()
		hint.text = hint_text
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.custom_minimum_size = Vector2(420, 0)
		UITheme.style_label(hint, UITheme.CYAN, 12, false)
		vbox.add_child(hint)

	var cancel := Button.new()
	cancel.text = "✕ CANCEL"
	UITheme.style_button(cancel, UITheme.MAGENTA)
	cancel.pressed.connect(func() -> void: _cancel_requested = true)
	var brow := HBoxContainer.new()
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	brow.add_child(cancel)
	vbox.add_child(brow)

	return {"overlay": overlay, "bar": bar, "count": count, "name": name_lbl}


func _update_import_modal(refs: Dictionary, done: int, total: int, nm: String) -> void:
	(refs["bar"] as ProgressBar).value = done
	(refs["count"] as Label).text = "%d / %d" % [done, total]
	(refs["name"] as Label).text = nm


func _close_progress_modal(refs: Dictionary) -> void:
	var overlay: Variant = refs.get("overlay")
	if is_instance_valid(overlay):
		(overlay as Control).queue_free()


# Takes the run-preparation card down, on every way out of a Play or Keep.
func _close_prep_modal() -> void:
	_close_progress_modal(_prep_modal)
	_prep_modal = {}


func _video_filters() -> PackedStringArray:
	var globs: String = ""
	for ext: String in VIDEO_EXTS:
		globs += "*." + ext + ","
	return PackedStringArray([globs.trim_suffix(",") + " ; Video files"])


# ── Generate & play ──────────────────────────────────────────────────────────


func _on_generate_pressed() -> void:
	if _busy or _preview_overlay != null:
		return
	if RandomizerLibrary.size() == 0:
		_status.text = "Add at least one clip first."
		return
	_generate_and_preview(false)


# Generates a run (nothing on disk yet — no transcode) and shows the preview
# overlay. `force_random` ignores the seed field so Re-roll always differs.
func _generate_and_preview(force_random: bool) -> void:
	var settings: Dictionary = _read_settings()
	if force_random:
		settings["seed"] = 0
	# Resolve the seed here, not in the generator: the expansion (part cutting) and
	# the generator (round selection) each get their own RandomNumberGenerator, and
	# both must see the identical seed for a run to be reproducible. Formula copied
	# 1:1 from RandomizerGenerator.generate so an explicit seed is unaffected and an
	# empty one draws from the same distribution.
	var seed_val: int = int(settings["seed"])
	if seed_val == 0:
		seed_val = int(Time.get_unix_time_from_system()) ^ (randi() | 1)
	settings["seed"] = seed_val
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	# The pending index belongs to the run, not to the preview overlay: this is the ONLY
	# place it is replaced. Clearing it in _close_preview would empty it before it is
	# ever read, because Play/Keep close the overlay before baking (see _close_preview).
	_pending_entries = {}
	# Clips SYNC flagged as missing from Stash sit out until a SYNC finds them again.
	var lib: Array = RandomizerLibrary.get_all().filter(
		func(e: Dictionary) -> bool: return str(e["stash_flag"]) == ""
	)
	var entries: Array = RandomizerParts.expand(lib, settings, rng)
	# Cutting is on but nothing survived it. The generator can only answer "no_matches"
	# here — its inputs were already dropped before it saw them — which reads like a tag
	# filter problem. Name the real cause instead, and don't bother generating.
	if entries.is_empty() and not lib.is_empty():
		_close_preview()
		_status.text = "No clip produced any parts — turn off CUT INTO PARTS or re-import."
		return
	for e: Dictionary in entries:
		_pending_entries[str(e["id"])] = e
	var res: Dictionary = RandomizerGenerator.generate(entries, settings)
	if not bool(res["ok"]):
		_close_preview()
		_status.text = _reason_text(str(res["reason"]))
		return
	_show_preview(res)


# Plays the previewed run: transcodes only the used clips (deferred from import;
# cached, so a re-rolled repeat skips it), materializes the temp journey, and
# launches it through the normal GameLoop path.
func _play_pending() -> void:
	if _pending_run.is_empty() or _busy:
		return
	var res: Dictionary = _pending_run
	_close_preview()
	_set_busy(true)
	var mat: Dictionary = await _prepare_and_materialize(res, true)
	if mat.is_empty():
		return  # helper set the status + cleared busy

	var play: Dictionary = JourneyScanner.parse_graph(mat["folder"], mat["folder_name"])
	if play.is_empty():
		_close_prep_modal()
		_set_busy(false)
		_status.text = "Generated run failed to load."
		return

	GameState.StartJourney(play)
	UISound.start_journey()
	# The rest of the run keeps baking during the session. Hand it off BEFORE the scene
	# change: this screen does not survive it, the autoload does.
	RandomizerBaker.begin(res, _pending_entries, mat["folder"])
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Keeps the previewed run as a permanent, self-contained catalogue journey (via
# RandomizerRun.keep) without launching it. Still transcodes the used clips (needed
# to materialize), then copies the run into the journeys folder.
func _keep_pending() -> void:
	if _pending_run.is_empty() or _busy:
		return
	var res: Dictionary = _pending_run
	# Same identity the end-screen Save uses — read straight off the journey Name.
	var run_name: String = str((res["journey"] as Dictionary).get("Name", "Random Run"))
	_close_preview()
	_set_busy(true)
	var mat: Dictionary = await _prepare_and_materialize(res)
	if mat.is_empty():
		return

	var kept: Dictionary = RandomizerRun.keep(mat["folder"], run_name)
	_close_prep_modal()
	_set_busy(false)
	if bool(kept["ok"]):
		_status.text = tr('Saved to your library as "%s".') % run_name
	else:
		_status.text = tr("Could not save the run (%s).") % str(kept["reason"])


# Transcodes the run's used clips (deferred; cached) and materializes the temp
# journey. Returns the materialize dict on success, or {} on failure/cancel (status
# + busy already handled). Shared by Play and Keep.
# `partial` = the Play path: only the parts of the start-buffer rounds (see _buffer_round_count)
# are visibly baked, the run folder is materialized partially, and RandomizerBaker takes over the
# rest. Keep stays full-bake (default false) — nobody is waiting to play there.
func _prepare_and_materialize(res: Dictionary, partial: bool = false) -> Dictionary:
	var all_ids: Array = res["used_ids"] as Array
	var ids: Array = all_ids
	if partial:
		ids = all_ids.slice(0, _buffer_round_count(all_ids))
	var title_text: String = "PREPARING RUN" if partial else "SAVING RUN"
	var hint_text: String = (
		"Encoding the first rounds — the rest keep encoding while you play."
		if partial
		else "Encoding every clip so the run can be saved. Stay on this screen — leaving cancels the save."
	)
	if not await _prepare_used_media(ids, title_text, hint_text):
		return {}  # _prepare_used_media set the status, took the card down and cleared busy
	# The copy below blocks for a moment; say so first, and let the card repaint.
	if not _prep_modal.is_empty():
		(_prep_modal["count"] as Label).text = "Writing the run…"
		(_prep_modal["name"] as Label).text = ""
		(_prep_modal["bar"] as ProgressBar).value = ids.size()
	await get_tree().process_frame
	RandomizerRun.clear_all()  # wipe prior temp runs
	var mat: Dictionary = {}
	if partial:
		mat = RandomizerRun.materialize_partial(
			res["journey"], res["content_rels"], RandomizerLibrary.STORE_DIR
		)
	else:
		mat = RandomizerRun.materialize(
			res["journey"], res["content_rels"], RandomizerLibrary.STORE_DIR
		)
	if not bool(mat["ok"]):
		_close_prep_modal()
		_set_busy(false)
		_status.text = tr("Could not prepare the run (%s).") % str(mat["reason"])
		return {}
	# ALWAYS the full list: freshness applies to the whole run, not just its start buffer.
	RandomizerLibrary.mark_used(all_ids)
	return mat


# How many whole rounds Play pre-bakes before it launches the session. A TIME target, not a
# fixed count: walk the rounds in play order accumulating their playtime until it covers the
# lead RandomizerBaker asks for (deepened automatically on a machine that encodes slower than it
# plays), so short high-intensity rounds buffer more clips and long ones fewer. Floored at
# START_BUFFER_ROUNDS and, of course, capped at the run length.
func _buffer_round_count(all_ids: Array) -> int:
	var run_ms: int = 0
	for id: Variant in all_ids:
		run_ms += _round_ms(id)
	var lead_ms: int = RandomizerBaker.suggested_lead_ms(RandomizerBaker.BASE_LEAD_MS, run_ms)
	var acc: int = 0
	var n: int = 0
	for id: Variant in all_ids:
		n += 1
		acc += _round_ms(id)
		if acc >= lead_ms:
			break
	return clampi(n, mini(START_BUFFER_ROUNDS, all_ids.size()), all_ids.size())


# A used-id's playtime, read off the pending part/entry the run was generated from. Parts carry
# their own cut length; whole-clip entries carry the video's — both correct for a single round.
func _round_ms(id: Variant) -> int:
	var e: Dictionary = _pending_entries.get(str(id), {})
	return int(e.get("duration_ms", e.get("length_ms", 0)))


# ── Preview overlay ──────────────────────────────────────────────────────────


# Full-screen preview of a generated run: a read-only map of the journey + a
# summary line, with Play / Re-roll / Back. Rebuilt on each Re-roll.
func _show_preview(res: Dictionary) -> void:
	_close_preview()  # clears _pending_run — reassign it below for Play
	_pending_run = res
	_preview_overlay = Control.new()
	_preview_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_preview_overlay)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.92)
	_preview_overlay.add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	_preview_overlay.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "◇ RUN PREVIEW"
	UITheme.style_label(title, UITheme.PURPLE_BRIGHT, 22, true)
	vbox.add_child(title)

	# Map — a Control holder that expands; GraphView fills it via full-rect anchors.
	var holder := Control.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.custom_minimum_size = Vector2(0, 300)
	holder.clip_contents = true
	vbox.add_child(holder)

	var gv: GraphView = GraphViewScene.instantiate()
	gv.map_mode = true
	gv.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(gv)
	gv.set_marker_color(UITheme.PURPLE_BRIGHT)
	gv.set_graph(JourneyGraph.from_json(res["journey"]))

	var summary := Label.new()
	summary.text = _summary_text(res["summary"])
	UITheme.style_label(summary, UITheme.WHITE_SOFT, 14)
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(summary)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 14)
	vbox.add_child(btns)

	var play_btn := Button.new()
	play_btn.text = "▶ PLAY"
	UITheme.style_button(play_btn, UITheme.PURPLE_BRIGHT, 24, 12, 16)
	play_btn.pressed.connect(_play_pending)
	btns.add_child(play_btn)

	var keep_btn := Button.new()
	keep_btn.text = "★ KEEP"
	keep_btn.tooltip_text = "Save this run to your journey library to replay later"
	UITheme.style_button(keep_btn, UITheme.AMBER, 20, 12, 16)
	keep_btn.pressed.connect(_keep_pending)
	btns.add_child(keep_btn)

	var reroll_btn := Button.new()
	reroll_btn.text = "🎲 RE-ROLL"
	UITheme.style_button(reroll_btn, UITheme.CYAN, 20, 12, 16)
	reroll_btn.pressed.connect(func() -> void: _generate_and_preview(true))
	btns.add_child(reroll_btn)

	var back_btn := Button.new()
	back_btn.text = "< BACK"
	UITheme.style_button(back_btn, UITheme.PURPLE_MID, 20, 12, 16)
	back_btn.pressed.connect(_close_preview)
	btns.add_child(back_btn)

	# Frame the whole graph once the holder has its real size (after layout).
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(gv):
		gv.fit_to_view()


# Tears down the overlay and the run it showed. Deliberately does NOT touch
# _pending_entries: Play and Keep close the overlay before they bake, and
# _prepare_used_media still has to resolve this run's part ids at that point. The index
# is replaced in _generate_and_preview and nowhere else.
func _close_preview() -> void:
	_pending_run = {}
	if _preview_overlay != null:
		_preview_overlay.queue_free()
		_preview_overlay = null


func _summary_text(s: Dictionary) -> String:
	var total_s: int = int(s.get("est_length_ms", 0)) / 1000
	var parts: Array = ["%d rounds" % int(s.get("rounds", 0))]
	if int(s.get("effects", 0)) > 0:
		parts.append("%d effect" % int(s["effects"]))
	if int(s.get("bosses", 0)) > 0:
		parts.append("boss finale")
	if int(s.get("shops", 0)) > 0:
		parts.append("%d shop" % int(s["shops"]))
	parts.append("~%d:%02d of video" % [total_s / 60, total_s % 60])
	return "%s     •     seed %d" % [" · ".join(parts), int(s.get("seed", 0))]


# Pools (transcoding as needed) every clip the generated run uses. On any failure,
# aborts with a message naming the offenders (usually a moved/deleted source, since
# pooling is deferred to now). Returns true when all are ready. Keeps _busy set on
# success (the caller proceeds to launch); clears it on failure.
func _prepare_used_media(used_ids: Array, title_text: String, hint_text: String) -> bool:
	_cancel_requested = false
	var failures: Array = []
	var total: int = used_ids.size()
	_prep_modal = _show_progress_modal(title_text, total, hint_text)
	var bar_ref: WeakRef = weakref(_prep_modal["bar"])
	var count_ref: WeakRef = weakref(_prep_modal["count"])
	var name_ref: WeakRef = weakref(_prep_modal["name"])
	for idx: int in total:
		var uid: Variant = used_ids[idx]
		if _cancel_requested:
			return _abort_prepare("Cancelled.")
		# Part pseudo-entries only exist in this run's index — get_entry() only knows
		# whole-clip videos — so the pending index is checked first; the library lookup
		# is both the fallback and the unchanged whole-clip path. has() rather than
		# get(sid, fallback): the default argument is evaluated eagerly, so every part
		# would pay for a linear scan plus a deep duplicate that is then thrown away.
		var sid: String = str(uid)
		var entry: Dictionary = {}
		if _pending_entries.has(sid):
			entry = _pending_entries[sid]
		else:
			entry = RandomizerLibrary.get_entry(sid)
		if entry.is_empty():
			# An id that resolves in neither place means run and index fell out of sync.
			# Report it — swallowing it silently is what turned that desync into a vague
			# missing_pooled_file much further down the pipeline.
			failures.append("%s (unknown_id)" % sid)
			continue
		var nm: String = str(entry.get("name", ""))
		_show_prep_step(idx, total, nm, 0.0)
		# Both callbacks run from MediaPoolService's encode loop, which can outlive this screen, so
		# neither may touch `self`: the card's controls are held weakly and the cancel check reads the
		# shared flag. The bar runs over the WHOLE job (this clip's fraction on top of those done).
		var cancel_flag: Dictionary = _cancel_flag
		var on_progress: Callable = func(frac: float, _c: float, _t: float, _s: String) -> void:
			var bar: ProgressBar = bar_ref.get_ref() as ProgressBar
			var count: Label = count_ref.get_ref() as Label
			if bar == null or count == null:
				return
			bar.value = idx + clampf(frac, 0.0, 1.0)
			count.text = tr("Clip %d of %d  ·  %d%%") % [idx + 1, total, int(frac * 100.0)]
		var should_cancel: Callable = func() -> bool: return bool(cancel_flag["requested"])
		# The name is set here, once per clip, rather than from the callback (it doesn't change).
		var name_lbl: Label = name_ref.get_ref() as Label
		if name_lbl != null:
			name_lbl.text = nm
		var pr: Dictionary = await RandomizerLibrary.prepare_entry_media(
			entry, on_progress, should_cancel
		)
		if _cancel_requested:
			return _abort_prepare("Cancelled.")
		if not bool(pr["ok"]):
			failures.append("%s (%s)" % [nm, str(pr["reason"])])
	if not failures.is_empty():
		_close_prep_modal()
		_set_busy(false)
		_status.text = (
			tr("Couldn't prepare: %s. Remove or re-import those clips.") % ", ".join(failures)
		)
		return false
	return true


# Refreshes the card between clips: the bar at the clips already done, the count line, and the name.
func _show_prep_step(idx: int, total: int, nm: String, frac: float) -> void:
	if _prep_modal.is_empty():
		return
	(_prep_modal["bar"] as ProgressBar).value = idx + frac
	(_prep_modal["count"] as Label).text = tr("Clip %d of %d") % [idx + 1, total]
	(_prep_modal["name"] as Label).text = nm


# Common exit when preparation is cancelled: take the card down, clear busy,
# and show `msg`. Returns false so the caller bails out of the run.
func _abort_prepare(msg: String) -> bool:
	_close_prep_modal()
	_set_busy(false)
	_status.text = msg
	return false


func _has_video(files: PackedStringArray) -> bool:
	for f: String in files:
		if f.get_extension().to_lower() in VIDEO_EXTS:
			return true
	return false


func _read_settings() -> Dictionary:
	var seed_val: int = 0
	var seed_txt: String = _seed_field.text.strip_edges()
	if seed_txt != "" and seed_txt.is_valid_int():
		seed_val = seed_txt.to_int()
	return {
		"seed": seed_val,
		"length_mode": "time" if _mode_opt.selected == 1 else "count",
		"round_count": int(_count_spin.value),
		"target_minutes": float(_time_spin.value),
		"effect_pct": _effect_slider.value / 100.0,
		"boss_finale": _boss_check.button_pressed,
		"intensity_order": _intensity_check.button_pressed,
		"shop_every": int(_shop_spin.value),
		"cut_parts": _cut_parts_check.button_pressed,
		"part_min_s": _slider_to_secs(_part_range.lo),
		"part_max_s": _slider_to_secs(_part_range.hi),
		"intensity_length_coupling": _coupling_slider.value / 100.0,
		"unique_sources": _unique_sources_check.button_pressed,
		"include_vib_only": _include_vib_only_check.button_pressed,
		"tags_include": _filtered_tags(TAG_ONLY),
		"tags_exclude": _filtered_tags(TAG_NEVER),
	}


func _reason_text(reason: String) -> String:
	match reason:
		"empty_library":
			return "The library is empty."
		"no_matches":
			# Two filters can empty the pool; name the one that did.
			if not _tag_filter.is_empty():
				return "No clips match the tag filter — clear a ✓ or ✕ tag to widen it."
			return "Every clip is vibrator-only — switch on INCLUDE VIBRATOR-ONLY CLIPS."
		_:
			return "Could not generate a run (%s)." % reason


func _set_busy(busy: bool) -> void:
	_busy = busy
	_generate_btn.disabled = busy
	# Esc already refuses while busy; BACK didn't, so a Keep could be walked away from mid-bake and
	# silently never save. CANCEL is the way out of a bake.
	_back_btn.disabled = busy
