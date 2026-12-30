extends Control

# ---------------------------------------------------------------------------
# JourneySelect.gd
# Purple matrix theme. Scrollable catalogue grid of journey cards. Clicking
# a card opens a detail modal with stats parsed from journey.json and
# funscript files found in user://journeys/<folder>/<round-name>/.
# ---------------------------------------------------------------------------

const TOP_BAR_HEIGHT: int = UITheme.HEADER_HEIGHT
# The row under the header: difficulty and tag filters on the left, the sort on the right.
const FILTER_BAR_HEIGHT: int = 52
const FILTER_BAR_GAP: int = 6
const GRID_TOP_MARGIN: int = 8
const GRID_TOP: int = TOP_BAR_HEIGHT + FILTER_BAR_HEIGHT + GRID_TOP_MARGIN
const FILTER_ALL_DIFFICULTIES: String = "ALL"
const GRID_PADDING: int = 40
const GRID_SEPARATION: int = 24
const CARD_MIN_WIDTH: int = 280
# Inset around the card grid so hover-scaled cards on the outer edge have room
# to expand without being clipped by the scroll viewport.
const HOVER_MARGIN: int = 12
# Gap between the lone "Get More Journeys" card and the empty-library message printed beneath it.
const EMPTY_LIBRARY_TEXT_GAP: int = 32
# _run_install's "this install replaces nothing": the journey is new to the catalogue.
const NOT_A_REPLACE: int = -1
const CoverBackdrop: GDScript = preload("res://scripts/main/CoverBackdrop.gd")
# The journey's page fills the window: its cover in a card on the left, its words and rounds on the right.
const PAGE_SIDE_MARGIN: int = 64
const PAGE_TOP_MARGIN: int = 12
const PAGE_BOTTOM_MARGIN: int = 36
const PAGE_ROW_GAP: int = 8
const PAGE_COLUMN_GAP: int = 56
const PAGE_TITLE_SIZE: int = 44
const PAGE_BACKDROP_SHADE: float = 0.45  # how much of the app's black is laid over the blurred cover
const PAGE_FADE_IN_SECS: float = 0.16
const PAGE_FADE_OUT_SECS: float = 0.12
const COVER_CARD_WIDTH_PART: float = 0.34  # of the window
const COVER_CARD_HEIGHT_PART: float = 0.72
const COVER_CARD_BORDER: int = 2
const COVER_CARD_GLOW: int = 18
const PAGE_TAB_ROUNDS: int = 0
const PAGE_TAB_SCORES: int = 1
const PAGE_TAB_NAMES: Array[String] = ["ROUNDS", "HIGH SCORES"]
const PAGE_TAB_IN_USE_MARK: String = "◆ "
const PAGE_STATS_GAP: int = 28
# A journey with no cover shows the app's mark, faint, in a square card, so the page keeps its two columns.
const NO_COVER_MARK_PATH: String = "res://assets/brand/gem_mark.png"
const NO_COVER_MARK_ALPHA: float = 0.35
const NO_COVER_CARD_PART: float = 0.7  # of the room a cover's card may take
# A part with no cover of its own shows the first part's, muted, so it reads as borrowed.
const BORROWED_COVER_TINT: Color = Color(0.55, 0.55, 0.62, 1.0)
const BORDER_WIDTH: int = 3

# Journeys root is configurable via Options → Journey Storage Location.
# Read via SettingsService.get_journeys_dir() so changes take effect next scan.

# Difficulty list is owned by JourneyData (canonical schema) — JourneyData.DIFFICULTIES; their colours
# by the colour mode — UITheme.difficulty_color.

const JourneyCardScene = preload("res://scenes/journey_select/JourneyCard.tscn")
const OptionsScene = preload("res://scenes/options/Options.tscn")
# Read for the card's height, which places the empty-library message beneath the lone forum card.
const JourneyCardScript = preload("res://scripts/journey_select/JourneyCard.gd")

# Where new journeys come from is AppLinks.FORUM_URL (shared with Options → ABOUT). Nothing on this screen
# said where to look, and a catalogue is only as good as what the player has managed to find.

@onready var _bg: ColorRect = $Background
@onready var _top_bar: HBoxContainer = $TopBar
@onready var _back_btn: Button = $TopBar/BackButton
@onready var _title_lbl: Label = $TopBar/TitleLabel
@onready var _sort_lbl: Label = $TopBar/SortContainer/SortLabel
@onready var _sort_name: Button = $TopBar/SortContainer/SortNameBtn
@onready var _sort_duration: Button = $TopBar/SortContainer/SortDurationBtn
@onready var _sort_actions: Button = $TopBar/SortContainer/SortActionsBtn
@onready var _scroll: ScrollContainer = $ScrollContainer
@onready var _grid: GridContainer = $ScrollContainer/Grid
@onready var _empty_lbl: Label = $EmptyLabel
@onready var _modal: Control = $DetailModal
@onready var _backdrop: ColorRect = $DetailModal/Backdrop
@onready var _modal_panel: PanelContainer = $DetailModal/ModalPanel
@onready var _modal_layout: HBoxContainer = $DetailModal/ModalPanel/ModalLayout
@onready var _cover_img: TextureRect = $DetailModal/ModalPanel/ModalLayout/CoverImage
@onready var _details_col: VBoxContainer = $DetailModal/ModalPanel/ModalLayout/DetailsColumn
@onready var _modal_title: Label = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/ModalTitle
@onready var _modal_author: Label = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/ModalAuthor
@onready var _modal_diff: Label = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/ModalDifficulty
@onready var _modal_desc: Label = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/ModalDescription
@onready
var _stat_rounds: Label = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/StatsRow/StatRounds
@onready
var _stat_actions: Label = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/StatsRow/StatActions
@onready
var _stat_length: Label = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/StatsRow/StatLength
# One line under the stats when the journey offers "I came" — the early ending exists, without saying what
# it plays (aftercare is kept out of the round list so it isn't spoiled). Built in code, below StatsRow.
var _stat_finish: Label = null
@onready var _rounds_hdr: Label = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/RoundsHeader
@onready
var _round_scroll: ScrollContainer = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/RoundListScroll
@onready
var _round_list: VBoxContainer = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/RoundListScroll/RoundList
@onready
var _play_btn: Button = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/ActionRow/PlayButton
@onready
var _edit_btn: Button = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/ActionRow/EditButton
# The EDIT button's normal label, captured at setup so _refresh_edit_lock can swap in a locked variant.
var _edit_btn_base_text: String = ""
@onready
var _delete_btn: Button = $DetailModal/ModalPanel/ModalLayout/DetailsColumn/ActionRow/DeleteButton

# How far DELETE sits from the safe actions beside it. Wide enough that reaching it is a decision.
const DESTRUCTIVE_GAP: int = 40

# Dynamically created in _populate_modal when the current journey has a save.
# Inserted as the first child of the ActionRow so it sits before Play. Removed
# (and Play recoloured) when the modal switches to a journey without a save.
var _resume_btn: Button = null
# "▶ CONTINUE FROM …": shown on a sequel's page when the player has finished the journey it continues.
var _continue_btn: Button = null
# In its place, under PLAY, when that finished run ended where the sequel doesn't continue; else null.
var _does_not_continue_note: Label = null
# "Continues: … (not installed)" under the description (_refresh_earlier_part_note); null when the
# journey continues nothing, or its earlier journey is installed (then both are parts of one series).
var _earlier_part_note: Label = null

# EXPORT button — created once in _connect_signals, lives at the end of the modal ActionRow. Packages
# the selected journey to a shareable .fhj. No version gate (packaging only copies what's on disk).
var _export_btn: Button = null

# IMPORT button — created once in _connect_signals, lives in the top bar (a global action, not tied to
# a selected journey). Reads a .fhj, previews it, then installs it into the journeys folder.
var _import_btn: Button = null

# The release screen while it is open (_open_release_screen).
var _release_screen: ReleaseScreen = null
# The author's password for the locked export in progress (_ask_lock_password); "" for none.
var _lock_password: String = ""
# Folders already reported as having damaged locked data (_tell_of_broken_seals). Static, so it is once
# per run of the app and not once per visit to this screen.
static var _broken_seals_told: Array = []
# Set by the main menu's CONTINUE / PLAY AGAIN button: the folder of the journey whose page opens as
# soon as the catalogue does. Used once, then cleared.
static var journey_to_open: String = ""
# The files of a multi-file import that are still to come, in the order they will be imported.
var _import_queue: Array[String] = []
# The catalogue's series (JourneySeries): one card each. Rebuilt with every _sort_and_populate.
var _series: Array = []
# Every draft there is (JourneyDraft summaries), read once for each time the catalogue is shown and again
# after one is deleted or restored (_forget_drafts): the grid is rebuilt on every keystroke of a search.
var _draft_summaries: Array = []
var _draft_summaries_read: bool = false
# How many drafts have a card of their own, whatever the filters show: for the header's count.
var _draft_card_count: int = 0
# The series whose page is open ({} when none), and the tabs for its parts under the title. The tabs are
# shown only for a series of more than one part.
var _current_series: Dictionary = {}
var _part_tabs: SeriesTabs = null
# What happened to the saved run and high scores of each journey a multi-journey zip replaced, told
# together once the whole zip has been gone through ("Name: what happened").
var _zip_progress_notes: PackedStringArray = PackedStringArray()
# How many themed dialogs and progress bars are open (_make_modal_overlay).
var _open_modal_count: int = 0

# Separate scoreboard panel, floated to the right of the detail modal. Built once
# (lazily) and repositioned against the modal's right edge when the modal opens
# or the viewport resizes. _scoreboard_content holds the per-journey rows.
var _scoreboard_panel: PanelContainer = null
# The style the detail page is drawn in: that of the journey it shows, or the app's own
# (JourneyDetailStyle). Everything on the page takes its colours and boxes from it.
var _page_look: JourneyStyle = JourneyStyle.app_style()
var _page_dividers: Array[HSeparator] = []
var _scoreboard_content: VBoxContainer = null
const SCOREBOARD_PAD_X: int = 18
const SCOREBOARD_PAD_Y: int = 16
var _page_backdrop: TextureRect = null
var _page_glow: TextureRect = null
var _page_back_btn: Button = null
var _cover_card: PanelContainer = null
var _page_tabs: Array[Button] = []
var _page_tab_shown: int = PAGE_TAB_ROUNDS
var _cover_is_placeholder: bool = false

var _journeys: Array = []
var _sort_field: String = "name"
var _sort_asc: bool = true
var _current_journey: Dictionary = {}

# Mystery-preview state for the open modal: whether the journey opted in, and the persistent set of node
# ids the player has ever discovered (node_id -> true). Undiscovered rows / the totals are blurred.
var _preview_mystery: bool = false
var _preview_discovered: Dictionary = {}
# The fork choices this player won't be offered, because they lead into a sequel that isn't installed
# (SERIES_DESIGN 3.9): {fork id: {choice index: true when shown locked, false when hidden}}. The list
# leaves the hidden ones off and marks the locked ones, as the fork screen and the map do.
var _preview_choices_not_offered: Dictionary = {}
var _blur_material: ShaderMaterial = null

# Set true for one call when the user chose "Open Anyway" past the newer-version warning, so
# the re-invoked play/resume/edit handler skips the gate instead of looping the dialog.
var _bypass_version_gate: bool = false
# The player chose to play although their stroker is not connected (_warn_no_stroker_then).
var _bypass_stroker_gate: bool = false

# Search / filter state
var _search_text: String = ""
var _diff_filter_idx: int = 0  # 0 = all, 1+ = DIFFICULTIES[idx-1]
var _tag_filter_idx: int = 0  # 0 = all, 1+ = TagRegistry.all()[idx-1]

# Dynamically-created filter widgets (added to _top_bar in _apply_layout)
var _search_field: LineEdit = null
# The difficulty filter: ALL, then one button per difficulty, in _diff_filter_idx order.
var _diff_buttons: Array[Button] = []
var _filter_bar: HBoxContainer = null
var _tag_filter: OptionButton = null
var _count_label: Label = null


func _ready() -> void:
	MusicService.play()
	_apply_layout()
	_apply_theme()
	_connect_signals()
	_scan_journeys()
	_sort_and_populate()
	_modal.visible = false
	_open_the_asked_journey.call_deferred()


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

	_top_bar.anchor_right = 1.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.offset_left = 16
	_top_bar.offset_right = -16
	_top_bar.offset_bottom = TOP_BAR_HEIGHT
	_top_bar.add_theme_constant_override("separation", 10)

	# Header background strip — a dark, slightly translucent panel with an accent
	# underline that grounds the bar and separates it from the grid below.
	var bar_bg: Panel = Panel.new()
	bar_bg.add_theme_stylebox_override("panel", UITheme.header_box())
	bar_bg.anchor_right = 1.0
	bar_bg.anchor_bottom = 0.0
	bar_bg.offset_bottom = TOP_BAR_HEIGHT
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_bg)
	# Place just before the TopBar so it renders behind the controls.
	move_child(bar_bg, _top_bar.get_index())

	# Journey count — sits right after the title; reflects the active filter.
	_count_label = Label.new()
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_top_bar.add_child(_count_label)
	_top_bar.move_child(_count_label, 2)

	# Search field — expands to fill space between the title and sort controls.
	# We create it here so it's available for _apply_theme(); move_child positions
	# it after BackButton(0) + TitleLabel(1) + CountLabel(2).
	_search_field = LineEdit.new()
	_search_field.placeholder_text = "Search journeys…"
	_search_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_field.custom_minimum_size = Vector2(180, 0)
	_top_bar.add_child(_search_field)
	_top_bar.move_child(_search_field, 3)

	_build_filter_bar()

	_scroll.anchor_right = 1.0
	_scroll.anchor_bottom = 1.0
	_scroll.offset_top = GRID_TOP
	_scroll.offset_left = GRID_PADDING
	_scroll.offset_right = -GRID_PADDING
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	_grid.add_theme_constant_override("h_separation", GRID_SEPARATION)
	_grid.add_theme_constant_override("v_separation", GRID_SEPARATION)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# Wrap the grid in a MarginContainer so hover-scaled cards along the grid's
	# outer edge expand into this inset instead of being clipped by the scroll.
	var grid_mc: MarginContainer = MarginContainer.new()
	grid_mc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_mc.add_theme_constant_override("margin_left", HOVER_MARGIN)
	grid_mc.add_theme_constant_override("margin_right", HOVER_MARGIN)
	grid_mc.add_theme_constant_override("margin_top", HOVER_MARGIN)
	grid_mc.add_theme_constant_override("margin_bottom", HOVER_MARGIN)
	_scroll.remove_child(_grid)
	grid_mc.add_child(_grid)
	_scroll.add_child(grid_mc)

	_empty_lbl.anchor_right = 1.0
	_empty_lbl.anchor_bottom = 1.0
	_empty_lbl.offset_top = GRID_TOP

	_scroll.resized.connect(_update_grid_columns)
	get_viewport().size_changed.connect(_update_grid_columns)
	_update_grid_columns.call_deferred()

	_modal.anchor_right = 1.0
	_modal.anchor_bottom = 1.0

	_backdrop.anchor_right = 1.0
	_backdrop.anchor_bottom = 1.0

	_build_page_backdrop()
	_modal_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_page_frame()
	get_viewport().size_changed.connect(_fit_cover_card)  # the cover keeps its share of the window

	_modal_layout.add_theme_constant_override("separation", PAGE_COLUMN_GAP)

	_part_tabs = SeriesTabs.new()
	_part_tabs.visible = false
	_part_tabs.selected_changed.connect(_on_series_part_picked)
	_part_tabs.dress_tab = _dress_part_tab
	# ← / → step the parts, but not while a dialog or the release screen is over the page.
	_part_tabs.may_take_keys = func() -> bool:
		return _open_modal_count == 0 and not is_instance_valid(_release_screen)
	_details_col.add_child(_part_tabs)
	_details_col.move_child(_part_tabs, _modal_author.get_index() + 1)

	_details_col.add_theme_constant_override("separation", 10)
	_details_col.size_flags_vertical = Control.SIZE_EXPAND_FILL

	_round_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_round_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# Wrap the round list in a MarginContainer so the rightmost column (coins)
	# always has breathing room and is never crowded by the vertical scrollbar.
	var round_list_mc: MarginContainer = MarginContainer.new()
	round_list_mc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	round_list_mc.add_theme_constant_override("margin_right", 12)
	_round_scroll.remove_child(_round_list)
	round_list_mc.add_child(_round_list)
	_round_scroll.add_child(round_list_mc)
	_order_page_details()


# The row under the header: a button per difficulty and the tag list on the left, the sort (moved here
# from the header) on the right.
func _build_filter_bar() -> void:
	_filter_bar = HBoxContainer.new()
	_filter_bar.anchor_right = 1.0
	_filter_bar.offset_left = GRID_PADDING + HOVER_MARGIN
	_filter_bar.offset_right = -(GRID_PADDING + HOVER_MARGIN)
	_filter_bar.offset_top = TOP_BAR_HEIGHT
	_filter_bar.offset_bottom = TOP_BAR_HEIGHT + FILTER_BAR_HEIGHT
	_filter_bar.add_theme_constant_override("separation", FILTER_BAR_GAP)
	add_child(_filter_bar)
	move_child(_filter_bar, _top_bar.get_index() + 1)

	var difficulty_names: Array = [FILTER_ALL_DIFFICULTIES]
	difficulty_names.append_array(JourneyData.DIFFICULTIES)
	for index: int in difficulty_names.size():
		var button: Button = Button.new()
		button.text = str(difficulty_names[index])
		button.pressed.connect(_on_difficulty_picked.bind(index))
		_filter_bar.add_child(button)
		_diff_buttons.append(button)

	_tag_filter = OptionButton.new()
	_tag_filter.custom_minimum_size = Vector2(150, 0)
	_tag_filter.add_item("ALL TAGS")
	for tag_def: Dictionary in TagRegistry.all():
		_tag_filter.add_item((tag_def["label"] as String).to_upper())
	_filter_bar.add_child(_tag_filter)

	var gap: Control = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_bar.add_child(gap)
	var sort_row: Control = _sort_lbl.get_parent()
	sort_row.get_parent().remove_child(sort_row)
	_filter_bar.add_child(sort_row)
	_centre_in_their_row(_filter_bar)


# Keeps a bar's controls at their own height, centred, instead of stretched to the bar's.
func _centre_in_their_row(bar: Control) -> void:
	for child: Node in bar.get_children():
		if child is Control:
			(child as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _on_difficulty_picked(index: int) -> void:
	_diff_filter_idx = index
	_show_difficulty_in_use()
	_sort_and_populate()


func _show_difficulty_in_use() -> void:
	for index: int in _diff_buttons.size():
		UITheme.style_button_choice(_diff_buttons[index], index == _diff_filter_idx)


# What is behind the journey's page: the cover blurred, or the app's glow for a journey without one. Under a
# journey's own style the page's panel covers both. Unlike the main menu's, this backdrop keeps still: the
# page is for reading.
func _build_page_backdrop() -> void:
	_page_glow = UITheme.make_backdrop_glow()
	_page_backdrop = CoverBackdrop.make_picture()
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(UITheme.BG, PAGE_BACKDROP_SHADE)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_backdrop.add_child(shade)
	for picture: TextureRect in [_page_glow, _page_backdrop]:
		_modal.add_child(picture)
		_modal.move_child(picture, _backdrop.get_index() + 1)


# The page's own column: BACK on a row of its own, and under it the cover in a card of its own with the
# details to its right.
func _build_page_frame() -> void:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", PAGE_ROW_GAP)
	_modal_panel.remove_child(_modal_layout)
	_modal_panel.add_child(column)

	_page_back_btn = Button.new()
	_page_back_btn.text = "< BACK"
	_page_back_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_page_back_btn.pressed.connect(_close_modal)
	column.add_child(_page_back_btn)
	_modal_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_modal_layout)

	_cover_card = PanelContainer.new()
	_cover_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_cover_card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_modal_layout.remove_child(_cover_img)
	_cover_card.add_child(_cover_img)
	_modal_layout.add_child(_cover_card)
	_modal_layout.move_child(_cover_card, 0)


# The order the page reads in: how hard, the name, who made it, what it is, how long, the buttons, and then
# the rounds or the high scores under their two tabs.
func _order_page_details() -> void:
	_modal_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details_col.move_child(_modal_diff, 0)
	var stats_row: Control = _stat_length.get_parent()
	_details_col.move_child(stats_row, _modal_desc.get_index() + 1)
	var action_row: Control = _play_btn.get_parent()
	_details_col.move_child(action_row, stats_row.get_index() + 1)
	# The totals sit together at the left, and each button is as wide as its words.
	stats_row.add_theme_constant_override("separation", PAGE_STATS_GAP)
	for packed: Control in [
		_stat_rounds, _stat_actions, _stat_length, _play_btn, _edit_btn, _delete_btn
	]:
		packed.size_flags_horizontal = Control.SIZE_FILL
	# The two tabs name what is under them, and the buttons no longer end the page.
	for unused: Control in [
		_rounds_hdr, _details_col.get_node("StatsDivider"), _details_col.get_node("ActionDivider")
	]:
		unused.visible = false
	_build_page_tabs()


# ROUNDS and HIGH SCORES share the lower part of the page; these two buttons pick which is shown.
func _build_page_tabs() -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", FILTER_BAR_GAP)
	for index: int in PAGE_TAB_NAMES.size():
		var tab: Button = Button.new()
		tab.text = PAGE_TAB_NAMES[index]
		tab.pressed.connect(_show_page_tab.bind(index))
		row.add_child(tab)
		_page_tabs.append(tab)
	_details_col.add_child(row)
	_details_col.move_child(row, _round_scroll.get_index())


func _show_page_tab(index: int) -> void:
	_page_tab_shown = index
	_round_scroll.visible = index == PAGE_TAB_ROUNDS
	if _scoreboard_panel != null:
		_scoreboard_panel.visible = index == PAGE_TAB_SCORES
	_dress_page_tabs()


# The tab in use is filled in the app's own look. Under a style it takes the style's accent and a mark, so
# it is not told apart by colour alone.
func _dress_page_tabs() -> void:
	for index: int in _page_tabs.size():
		var is_shown: bool = index == _page_tab_shown
		var tab: Button = _page_tabs[index]
		tab.remove_theme_font_override("font")
		tab.text = PAGE_TAB_NAMES[index]
		if _page_look.is_apps_own:
			UITheme.style_button_choice(tab, is_shown)
			continue
		if is_shown:
			tab.text = PAGE_TAB_IN_USE_MARK + tr(PAGE_TAB_NAMES[index])
		StylePanel.style_button(
			tab, _page_look.accent if is_shown else _page_look.second, _page_look
		)


# Sizes the cover's card to the cover's own shape, inside its share of the window. The mark that stands in
# for a missing cover gets a smaller, square card.
func _fit_cover_card() -> void:
	var cover: Texture2D = _cover_img.texture
	_cover_card.visible = cover != null
	if cover == null:
		return
	var window: Vector2 = get_viewport_rect().size
	var room: Vector2 = Vector2(window.x * COVER_CARD_WIDTH_PART, window.y * COVER_CARD_HEIGHT_PART)
	if _cover_is_placeholder:
		var side: float = floorf(minf(room.x, room.y) * NO_COVER_CARD_PART)
		_cover_img.custom_minimum_size = Vector2(side, side)
		return
	var cover_size: Vector2 = cover.get_size()
	var fit: float = minf(room.x / cover_size.x, room.y / cover_size.y)
	_cover_img.custom_minimum_size = (cover_size * fit).floor()


# The blurred cover is the backdrop of the app's own look, and the app's glow stands in for a journey with
# no cover. HIGH CONTRAST keeps the page on plain black.
func _show_page_backdrop() -> void:
	var is_plain: bool = UITheme.colour_mode == UITheme.COLOUR_MODE_HIGH_CONTRAST
	var has_picture: bool = _page_backdrop.texture != null
	_page_backdrop.visible = has_picture and not is_plain
	_page_glow.visible = not has_picture and not is_plain


func _update_grid_columns() -> void:
	# Subtract the margin inset on both sides — the grid no longer spans the
	# full scroll width now that it lives inside a MarginContainer.
	var available: float = _scroll.size.x - 2.0 * HOVER_MARGIN
	if available <= 0:
		return
	var cols: int = max(1, int((available + GRID_SEPARATION) / (CARD_MIN_WIDTH + GRID_SEPARATION)))
	_grid.columns = cols


# ---------------------------------------------------------------------------
# Theme
# ---------------------------------------------------------------------------


func _apply_theme() -> void:
	_bg.color = UITheme.BG
	theme = UITheme.scroll_bar_theme()  # the list, the page and every dialog; a styled page takes them back off

	# TopBar background via a Panel behind the HBoxContainer would need an extra
	# node; instead we apply a dark strip by styling the scroll container top offset.
	UITheme.style_heading(_title_lbl, 20)
	_title_lbl.uppercase = true
	# Title no longer expands — the search field takes the flexible slot instead.
	_title_lbl.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

	_style_label(_sort_lbl, UITheme.PURPLE_TEXT, 13, true)
	_style_label(_empty_lbl, UITheme.PURPLE_TEXT, 15, true)
	_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	UITheme.style_button_quiet(_back_btn)
	_set_active_sort()
	_show_difficulty_in_use()
	_style_button(_play_btn, UITheme.PURPLE_BRIGHT)
	_style_button(_edit_btn, UITheme.PURPLE_MID)
	_edit_btn_base_text = _edit_btn.text
	_style_button(_delete_btn, UITheme.DANGER)
	_explain_actions()

	UITheme.style_line_edit(_search_field)
	UITheme.style_option_button(_tag_filter)
	_style_label(_count_label, UITheme.PURPLE_TEXT, 12, true)

	_modal_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stat_finish = Label.new()
	_stat_finish.visible = false
	var stats_row: Control = _stat_length.get_parent()
	stats_row.get_parent().add_child(_stat_finish)
	stats_row.get_parent().move_child(_stat_finish, stats_row.get_index() + 1)

	for rule_name: String in ["StatsDivider", "RoundsDivider", "ActionDivider"]:
		var rule: HSeparator = _details_col.get_node_or_null(rule_name)
		if rule:
			_page_dividers.append(rule)

	_backdrop.color = UITheme.BG  # the page covers the list whole
	# Connected once; what it draws follows the look of whichever journey the page shows.
	_modal_panel.draw.connect(_draw_over_page_panel.bind(_modal_panel))
	_dress_page()


# "Actions" is funscript language. Both places that show the count say what it is: the points of the
# script, each one a move of the device, counted along the way through with the most rounds (that is
# what JourneyScanner totals and what the sort reads).
func _explain_actions() -> void:
	var what_they_are: String = (
		"the moves in a journey's script, each one sending the device to a new position, counted along "
		+ "the longest way through. A higher number is a busier journey."
	)
	_sort_actions.tooltip_text = UITheme.wrap_tip("Sorts by actions: " + what_they_are)
	_stat_actions.tooltip_text = UITheme.wrap_tip("Actions are " + what_they_are)
	# A Label ignores the mouse by default, which also hides its tooltip. PASS shows it and still lets a
	# click through to whatever is behind the stats row.
	_stat_actions.mouse_filter = Control.MOUSE_FILTER_PASS


# ── The journey's look on its detail page ────────────────────────────────────


# Dresses the detail page in the style of the journey it shows: its panels,
# its words, its rules and its buttons (JourneyDetailStyle). The page is built once and kept, so this runs each
# time what it shows changes; what is rebuilt for each journey (the round list, the scoreboard's rows) takes its
# colours from _page_look as it is built. The list behind the page and the app's sounds are left alone.
func _dress_page() -> void:
	_page_look = JourneyDetailStyle.look_for(
		_page_style_stored(), SettingsService.get_journey_styles(), UITheme.colour_mode
	)
	var look: JourneyStyle = _page_look
	_modal.theme = null if look.is_apps_own else UITheme.plain_scroll_bar_theme()
	_modal_panel.add_theme_stylebox_override(
		"panel", JourneyDetailStyle.panel_box(look, _plain_modal_box())
	)
	_modal_panel.queue_redraw()
	_dress_scoreboard_panel()

	# The name is shown as its author wrote it, large, in the app's heading typeface or the style's.
	_style_label(_modal_title, UITheme.WHITE_SOFT, PAGE_TITLE_SIZE, false)
	StylePanel.reletter(_modal_title, look.accent_words(UITheme.PURPLE_BRIGHT), look)
	JourneyDetailStyle.give_heading_font(_modal_title, look)
	if look.is_apps_own:
		_modal_title.add_theme_font_override("font", UITheme.heading_font())
	_style_label(_modal_author, UITheme.PURPLE_TEXT, 14, false)
	StylePanel.reletter(_modal_author, look.text_dim, look)
	_style_label(_modal_desc, UITheme.WHITE_SOFT, 15, false)
	StylePanel.reletter(_modal_desc, look.text, look)
	for stat: Label in [_stat_rounds, _stat_actions, _stat_length]:
		_letter_page_label(stat, UITheme.WHITE_SOFT, look.text, 14)
	_letter_page_label(
		_stat_finish, UITheme.AFTERCARE_EDGE, look.meaning_words(UITheme.AFTERCARE_EDGE), 11
	)
	_letter_page_label(_rounds_hdr, UITheme.TEXT_HINT, look.text_dim, 11)
	_colour_difficulty()

	var plain_rule: StyleBoxFlat = StyleBoxFlat.new()
	plain_rule.bg_color = UITheme.SEPARATOR
	for divider: HSeparator in _page_dividers:
		divider.add_theme_stylebox_override(
			"separator", JourneyDetailStyle.divider_box(look, plain_rule)
		)

	_style_page_button(_edit_btn, UITheme.PURPLE_MID, look.second)
	# DELETE's red is what it means, under any style.
	_style_page_button(_delete_btn, UITheme.DANGER, UITheme.DANGER)
	if _export_btn != null:
		_style_page_button(_export_btn, UITheme.PURPLE_MID, look.second)
	_style_run_buttons()
	_dress_page_chrome()


# BACK, the two tabs and the cover's card.
func _dress_page_chrome() -> void:
	_page_back_btn.remove_theme_font_override("font")
	if _page_look.is_apps_own:
		UITheme.style_button_quiet(_page_back_btn)
	else:
		StylePanel.style_button(_page_back_btn, _page_look.second, _page_look)
	_dress_page_tabs()
	_cover_card.add_theme_stylebox_override(
		"panel", JourneyDetailStyle.panel_box(_page_look, _plain_cover_box())
	)
	_show_page_backdrop()


# The cover's card in the app's own look: the main menu's, a bright edge with a soft glow.
func _plain_cover_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = UITheme.panel_box(UITheme.PURPLE_BRIGHT)
	box.set_border_width_all(COVER_CARD_BORDER)
	box.set_content_margin_all(COVER_CARD_BORDER)
	box.shadow_color = Color(UITheme.MAGENTA, 0.35)
	box.shadow_size = COVER_CARD_GLOW
	return box


# The stored style the page shows: the open journey's.
func _page_style_stored() -> Dictionary:
	return _current_journey.get("journey_style", {})


# An upper-case label on the page: `apps_own` in the app's own look, `styled` under a style.
func _letter_page_label(label: Label, apps_own: Color, styled: Color, font_size: int) -> void:
	_style_label(label, apps_own, font_size, true)
	StylePanel.reletter(label, styled, _page_look)


func _style_page_button(button: Button, apps_own: Color, styled: Color) -> void:
	JourneyDetailStyle.style_button(button, apps_own, styled, _page_look)


# PLAY, and the buttons that resume a run. With a run to resume, RESUME is the main button and PLAY, which would
# start over, is the lesser one.
func _style_run_buttons() -> void:
	if _resume_btn != null:
		_style_page_main_button(_resume_btn)
		_style_page_button(_play_btn, UITheme.PURPLE_MID, _page_look.second)
	else:
		_style_page_main_button(_play_btn)


# The page's one main button: solid amber in the app's own look, the style's accent under a style.
func _style_page_main_button(button: Button) -> void:
	if not _page_look.is_apps_own:
		_style_page_button(button, UITheme.AMBER, _page_look.accent)
		return
	button.remove_theme_font_override("font")
	UITheme.style_button_primary(
		button, JourneyDetailStyle.APPS_BUTTON_PAD_X, JourneyDetailStyle.APPS_BUTTON_PAD_Y
	)


# The difficulty keeps the colour that says how hard the journey is, made readable on a style's surface.
func _colour_difficulty() -> void:
	var difficulty: String = _current_journey.get("difficulty", "Unknown")
	_style_label(_modal_diff, UITheme.MAGENTA, 15, true)
	_modal_diff.add_theme_color_override(
		"font_color", _page_look.meaning_words(UITheme.difficulty_color(difficulty))
	)


# The style's picture and the lines of its frame, over the box of one of the page's two panels. It draws
# nothing in the app's own look.
func _draw_over_page_panel(panel: Control) -> void:
	StylePanel.draw_over_box(panel, _page_look)


func _dress_scoreboard_panel() -> void:
	if _scoreboard_panel == null:
		return
	_scoreboard_panel.add_theme_stylebox_override(
		"panel", JourneyDetailStyle.panel_box(_page_look, _plain_scoreboard_box())
	)
	_scoreboard_panel.queue_redraw()


# The page's panel in the app's own look: no box at all, only the room around the page, so the backdrop
# shows through. A style gives it its surface.
func _plain_modal_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color.TRANSPARENT
	box.content_margin_left = PAGE_SIDE_MARGIN
	box.content_margin_right = PAGE_SIDE_MARGIN
	box.content_margin_top = PAGE_TOP_MARGIN
	box.content_margin_bottom = PAGE_BOTTOM_MARGIN
	return box


# Thin delegates to UITheme — the canonical styling lives there. Args preserve this screen's padding.
func _style_label(label: Label, color: Color, size: int, uppercase: bool = false) -> void:
	UITheme.style_label(label, color, size, uppercase)


func _style_button(btn: Button, accent: Color) -> void:
	UITheme.style_button(btn, accent, 18, 12)


func _set_active_sort() -> void:
	var arrow: String = " ▲" if _sort_asc else " ▼"
	UITheme.style_button_choice(_sort_name, _sort_field == "name")
	UITheme.style_button_choice(_sort_duration, _sort_field == "duration")
	UITheme.style_button_choice(_sort_actions, _sort_field == "actions")
	_sort_name.text = (tr("NAME") + arrow) if _sort_field == "name" else tr("NAME")
	_sort_duration.text = (tr("DURATION") + arrow) if _sort_field == "duration" else tr("DURATION")
	_sort_actions.text = (tr("ACTIONS") + arrow) if _sort_field == "actions" else tr("ACTIONS")


# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------


# Esc closes what is on top, one layer at a time: never the journey's page from under a dialog or the
# release screen. With nothing on top of the list, it goes back to the main menu, as < BACK does.
func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _open_modal_count > 0:
		# A dialog or a progress bar is up. It is answered with its own buttons, so Esc does nothing.
		get_viewport().set_input_as_handled()
	elif is_instance_valid(_release_screen):
		_release_screen.queue_free()
		_release_screen = null
		get_viewport().set_input_as_handled()
	elif _modal.visible:
		_close_modal()
		get_viewport().set_input_as_handled()
	else:
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _connect_signals() -> void:
	_back_btn.pressed.connect(_on_back_pressed)
	_sort_name.pressed.connect(_on_sort_pressed.bind("name"))
	_sort_duration.pressed.connect(_on_sort_pressed.bind("duration"))
	_sort_actions.pressed.connect(_on_sort_pressed.bind("actions"))
	_backdrop.gui_input.connect(_on_backdrop_input)
	_play_btn.pressed.connect(_on_play_pressed)
	# Play plays start_journey at the embark point (not on press — a New Run shows
	# an overwrite confirm first), so mute its default click.
	UISound.mute_button(_play_btn)
	_edit_btn.pressed.connect(_on_edit_pressed)
	_delete_btn.pressed.connect(_on_delete_pressed)
	_search_field.text_changed.connect(
		func(text: String) -> void:
			_search_text = text.strip_edges()
			_sort_and_populate()
	)
	_tag_filter.item_selected.connect(
		func(idx: int) -> void:
			_tag_filter_idx = idx
			_sort_and_populate()
	)
	_build_export_button()
	_build_import_button()
	_isolate_delete_button()


func _on_sort_pressed(field: String) -> void:
	if _sort_field == field:
		_sort_asc = not _sort_asc
	else:
		_sort_field = field
		_sort_asc = true
	_sort_and_populate()


func _on_back_pressed() -> void:
	Transition.change_scene("res://scenes/main/Main.tscn")


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_close_modal()


# Version gate: true when the running app is new enough for the selected journey (journeys
# stamp a MinVersion at save; older/unstamped ones always pass). See UpdateService.app_meets.
func _app_supports_current() -> bool:
	return UpdateService.app_meets(str(_current_journey.get("min_version", "")))


# Pops a "made for a newer version" warning. On "Open Anyway", sets the one-shot bypass and
# re-runs `retry` (the originating play/resume/edit handler), which then skips the gate.
# Whether the player is about to start a run with the stroker they set up not connected. A player with no
# stroker set up at all is not asked: they may have none.
func _stroker_is_missing() -> bool:
	return SettingsService.get_stroke_target() != "" and not StrokerChoice.stroker_is_connected()


# Says the stroker is not connected before a run starts, where it can still be put right. PLAY WITHOUT IT
# re-runs `retry` (the play / resume / continue handler), which then skips this.
func _warn_no_stroker_then(retry: Callable) -> void:
	_themed_modal(
		"Your Stroker Is Not Connected",
		(
			tr(
				"%s is set as your stroker, and it is not connected.\n\nConnect it under OPTIONS → CONNECTION, or play without it."
			)
			% DeviceHealth.name_of(_stroker_device_id())
		),
		[
			{
				"text": "CANCEL",
				"accent": UITheme.PURPLE_MID,
				"on_press": _on_no_stroker_warning_cancelled,
			},
			{"text": "OPEN OPTIONS", "accent": UITheme.CYAN, "on_press": _open_options},
			{
				"text": "PLAY WITHOUT IT",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _on_play_without_the_stroker.bind(retry),
			},
		]
	)


func _on_no_stroker_warning_cancelled() -> void:
	_bypass_version_gate = false  # nothing started: the next journey is asked afresh


func _on_play_without_the_stroker(retry: Callable) -> void:
	_bypass_stroker_gate = true
	retry.call()


func _open_options() -> void:
	Transition.change_scene("res://scenes/options/Options.tscn")


# Whether to ask, once ever, a player with no device set up whether they want to connect one before
# their first run. Exclusive with the stroker warning above: that one is for a stroker that was set up
# and is now missing, this one for a player who has never set one up, so the two can never stack.
# A Handy key or an Autoblow token counts as set up even before StrokerChoice has picked it.
func _should_offer_device_setup() -> bool:
	if SettingsService.get_no_device_prompt_seen():
		return false
	return (
		SettingsService.get_stroke_target() == ""
		and not StrokerChoice.stroker_is_connected()
		and SettingsService.get_handy_connection_key() == ""
		and SettingsService.get_autoblow_token() == ""
	)


# The one-time question itself. Either answer marks it seen, so it is never asked again. PLAY WITHOUT
# re-runs `retry` (the play / resume / continue handler), which then goes on exactly as it did before
# this prompt existed; CONNECT A DEVICE opens Options on its CONNECTION tab over this screen, so the
# player comes back to the journey they picked.
func _offer_device_setup_then(retry: Callable) -> void:
	_themed_modal(
		"No Device Set Up",
		"No device is set up, so this journey will play as video only.\n\nConnect one now, or play without.",
		[
			{
				"text": "CONNECT A DEVICE",
				"accent": UITheme.CYAN,
				"on_press": _on_connect_a_device_chosen,
			},
			{
				"text": "PLAY WITHOUT",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _on_play_without_a_device.bind(retry),
			},
		]
	)


func _on_connect_a_device_chosen() -> void:
	_mark_device_prompt_seen()
	_bypass_version_gate = false  # nothing started: the next press asks afresh
	_open_options_over_this_screen("CONNECTION")


func _on_play_without_a_device(retry: Callable) -> void:
	_mark_device_prompt_seen()
	retry.call()


func _mark_device_prompt_seen() -> void:
	SettingsService.set_no_device_prompt_seen(true)
	SettingsService.save()


# Options as an overlay on this screen, opened on `tab` (one of Options.TAB_NAMES). Counted as an open
# modal while it is up, so Esc and the part-tab arrow keys leave the page behind it alone.
func _open_options_over_this_screen(tab: String) -> void:
	var options: Control = OptionsScene.instantiate()
	options.overlay_mode = true
	options.initial_tab = tab
	add_child(options)
	_open_modal_count += 1
	options.tree_exited.connect(_on_modal_closed)


# The stroker as DeviceHealth names devices: a backend's own id, or the Intiface device's.
func _stroker_device_id() -> String:
	var target: String = SettingsService.get_stroke_target()
	if DeviceRouting.stroke_backend(target) != DeviceRouting.BP_BACKEND:
		return target
	return str(DeviceRouting.parse_actuator_id(target).get("device", target))


func _warn_version_then(retry: Callable) -> void:
	var need: String = str(_current_journey.get("min_version", ""))
	_ask_before_a_risky_step(
		"Newer Version Needed",
		(
			tr(
				"This journey was made for FHJ v%s or newer. You're on v%s, so it may not open or play correctly.\n\nUpdate from the main menu to be safe."
			)
			% [need, UpdateService.current_version()]
		),
		"OPEN ANYWAY",
		_open_despite_the_version.bind(retry)
	)


func _open_despite_the_version(retry: Callable) -> void:
	_bypass_version_gate = true
	retry.call()


# A question before something that can't be taken back, in the app's own panel: CANCEL, and the step itself
# in the colour of danger. `on_confirm` runs when the player goes ahead.
func _ask_before_a_risky_step(
	title: String, body: String, confirm_text: String, on_confirm: Callable
) -> void:
	_themed_modal(
		title,
		body,
		[
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
			{"text": confirm_text, "accent": UITheme.DANGER, "on_press": on_confirm},
		]
	)


func _on_play_pressed() -> void:
	if _current_journey.is_empty():
		return
	if not _bypass_version_gate and not _app_supports_current():
		_warn_version_then(_on_play_pressed)
		return
	if not _bypass_stroker_gate and _stroker_is_missing():
		_bypass_version_gate = true  # already answered: not asked again when this runs once more
		_warn_no_stroker_then(_on_play_pressed)
		return
	if _should_offer_device_setup():
		_bypass_version_gate = true  # already answered: not asked again when this runs once more
		_offer_device_setup_then(_on_play_pressed)
		return
	_bypass_version_gate = false
	_bypass_stroker_gate = false
	# When a save exists, "Play" means New Run — confirm overwrite first so
	# the user doesn't lose progress they may have forgotten about.
	var folder_name: String = _current_journey.get("folder_name", "")
	if JourneySaveService.has_save(folder_name):
		var title: String = _current_journey.get("title", "this journey")
		_ask_before_a_risky_step(
			"Start a New Run?",
			(
				tr(
					'You have a saved run for "%s". Starting a new run will permanently delete that save.\n\nUse the Resume button instead to continue where you left off.'
				)
				% title
			),
			"DELETE SAVE & PLAY",
			_on_play_pressed_unguarded
		)
		return
	_on_play_pressed_unguarded()


func _on_edit_pressed() -> void:
	if _current_journey.is_empty():
		return
	if not _bypass_version_gate and not _app_supports_current():
		_warn_version_then(_on_edit_pressed)
		return
	_bypass_version_gate = false
	if bool(_current_journey.get("locked", false)):
		_show_locked_message()
		return
	var draft_id: String = JourneyDraft.id_for_folder(str(_current_journey.get("folder_name", "")))
	# A draft that can't be read is not offered: the builder opens the saved journey and sets it aside.
	if not JourneyDraft.read(draft_id).is_empty() or JourneyDraft.has_backups(draft_id):
		_ask_which_to_open(_current_journey, draft_id)
		return
	_open_in_the_builder(_current_journey, "")


# Opens `journey` in the builder: as saved, or with its draft `draft_id` on top ("" for none).
func _open_in_the_builder(journey: Dictionary, draft_id: String) -> void:
	JourneyBuilder.edit_journey = journey
	JourneyBuilder.draft_to_open = draft_id
	JourneyBuilder.opened_from_the_catalogue = true
	Transition.change_scene("res://scenes/journey_builder/JourneyBuilder.tscn")


# EDIT on a journey that has a draft: the draft, or the journey as saved. Opening the saved journey does
# not destroy the draft: the builder sets it aside among its backups.
#
# It is also asked when there is no draft but earlier ones are kept (the saved journey was opened instead,
# or the work was undone back to it): they can still be restored, until a save removes them.
func _ask_which_to_open(journey: Dictionary, draft_id: String) -> void:
	var record: Dictionary = JourneyDraft.read(draft_id)
	var buttons: Array = []
	var body: String = ""
	if record.is_empty():
		body = tr("This journey has no draft now, but earlier drafts of it are kept.")
	else:
		var written: String = JourneyDraft.when_text(int(record.get("SavedAt", 0)))
		body = tr("This journey has a draft: unsaved work from %s.") % written
		var journey_file: String = str(journey.get("folder", "")).path_join("journey.json")
		if JourneyDraft.base_has_changed(record, JourneyDraft.stamp_of(journey_file)):
			body += (
				"\n\n"
				+ tr(
					"The saved journey has changed since the draft was written. Files the draft names inside it may be gone, and will show as missing."
				)
			)
		body += "\n\n" + tr("Opening the saved journey keeps the draft as a backup.")
		buttons.append(
			{
				"text": "OPEN DRAFT",
				"accent": UITheme.CYAN,
				"on_press": func() -> void: _open_draft_in_the_builder(journey, record, draft_id),
			}
		)
	if JourneyDraft.has_backups(draft_id):
		buttons.append(
			{
				"text": "EARLIER DRAFTS",
				"accent": UITheme.PURPLE_MID,
				"on_press": func() -> void: _show_earlier_drafts(draft_id, journey),
			}
		)
	buttons.append(
		{
			"text": "OPEN SAVED",
			"accent": UITheme.PURPLE_MID,
			"on_press": func() -> void: _open_in_the_builder(journey, ""),
		}
	)
	# The way to be rid of a draft without opening it: the saved journey is left as it is.
	var journey_title: String = str(journey.get("title", ""))
	(
		buttons
		. append(
			{
				"text": "DELETE DRAFT",
				"accent": UITheme.DANGER,
				"on_press": _confirm_deleting_draft.bind(draft_id, journey_title, true),
			}
		)
	)
	buttons.append({"text": "CANCEL", "accent": UITheme.PURPLE_MID})
	_themed_modal("Open the Draft?", body, buttons)


# Opens the draft whose record is `record` in the builder, over `journey` ({} for a journey never saved).
# One written by a newer FHJ can't be opened by this one, and is left as it is.
func _open_draft_in_the_builder(journey: Dictionary, record: Dictionary, draft_id: String) -> void:
	if JourneyDraft.is_from_a_newer_app(record):
		_show_message(
			"Can't Open the Draft",
			"This draft was written by a newer version of FHJ. Update FHJ to open it."
		)
		return
	_open_in_the_builder(journey, draft_id)


# ── Drafts in the catalogue (JourneyDraft; DRAFTS_DESIGN.md 3.6) ─────────────


func _drafts() -> Array:
	if not _draft_summaries_read:
		_draft_summaries = JourneyDraft.list()
		_draft_summaries_read = true
	return _draft_summaries


# A draft was deleted or restored, or a journey was: the drafts are read again when next asked for.
func _forget_drafts() -> void:
	_draft_summaries_read = false


# The drafts that get a card of their own (JourneyDraft.cards_among).
func _draft_cards() -> Array:
	var installed: Array = []
	for journey: Dictionary in _journeys:
		installed.append(str(journey.get("folder_name", "")))
	return JourneyDraft.cards_among(_drafts(), installed)


# A draft in the shape the search and the filters read a journey in: {title, difficulty, tags}.
func _draft_as_a_journey(draft: Dictionary) -> Dictionary:
	var difficulty_idx: int = int(draft.get("difficulty_idx", -1))
	var difficulty: String = ""
	if difficulty_idx >= 0 and difficulty_idx < JourneyData.DIFFICULTIES.size():
		difficulty = JourneyData.DIFFICULTIES[difficulty_idx]
	return {
		"title": _name_of_draft(draft),
		"difficulty": difficulty,
		"tags": draft.get("tags", []),
	}


# What a draft is called: its journey's name, or "Untitled draft" while it has none. The one name it is
# shown under, sorted by and found by in a search.
func _name_of_draft(draft: Dictionary) -> String:
	var journey_name: String = str(draft.get("name", "")).strip_edges()
	return journey_name if journey_name != "" else tr("Untitled draft")


# A draft's cover, when it is a file the card can draw: "" for none, for one inside a journey that is no
# longer installed, and for an animated one (a GIF becomes a still picture only when the journey is saved).
func _cover_of_draft(draft: Dictionary) -> String:
	var cover: String = str(draft.get("cover", ""))
	if cover == "" or cover.get_extension().to_lower() == "gif":
		return ""
	return cover if FileAccess.file_exists(cover) else ""


# A draft's card was clicked. It has no page like a journey's: nothing to play, no scores, nothing to
# export. Only what can be done with unsaved work.
func _show_draft_page(draft: Dictionary) -> void:
	UISound.journey()
	var draft_id: String = str(draft.get("draft_id", ""))
	var name_shown: String = _name_of_draft(draft)
	var body: String = (
		tr("A journey that has not been saved yet.")
		if bool(draft.get("is_new", false))
		else tr(
			"A draft of a journey that is no longer installed. Files it used from that journey will show as missing."
		)
	)
	body += (
		"\n\n"
		+ (
			tr("%d nodes  ·  edited %s")
			% [
				int(draft.get("node_count", 0)),
				JourneyDraft.when_text(int(draft.get("saved_at", 0)))
			]
		)
	)
	var buttons: Array = [
		{
			"text": "CONTINUE EDITING",
			"accent": UITheme.CYAN,
			"on_press": _continue_draft.bind(draft_id),
		}
	]
	if JourneyDraft.has_backups(draft_id):
		buttons.append(
			{
				"text": "EARLIER DRAFTS",
				"accent": UITheme.PURPLE_MID,
				"on_press": func() -> void: _show_earlier_drafts(draft_id, {}),
			}
		)
	buttons.append(
		{
			"text": "DELETE DRAFT",
			"accent": UITheme.DANGER,
			"on_press": func() -> void: _confirm_deleting_draft(draft_id, name_shown),
		}
	)
	buttons.append({"text": "CLOSE", "accent": UITheme.PURPLE_MID})
	_themed_modal(tr("Draft: %s") % name_shown, body, buttons)


# CONTINUE EDITING on a draft's card: opens it in the builder, as a journey never saved.
func _continue_draft(draft_id: String) -> void:
	_open_draft_in_the_builder({}, JourneyDraft.read(draft_id), draft_id)


# DELETE DRAFT, asked a second time. `of_a_saved_journey`: the draft is unsaved work on a journey that is
# saved, which stays as it is; otherwise the draft is all there is of the journey.
func _confirm_deleting_draft(
	draft_id: String, name_shown: String, of_a_saved_journey: bool = false
) -> void:
	var what_goes: String = (
		tr(
			'Your unsaved work on "%s" is deleted, with its earlier drafts. This cannot be undone. The saved journey, its scores and your video and script files are not touched.'
		)
		if of_a_saved_journey
		else tr(
			'"%s" and its earlier drafts are deleted. This cannot be undone. Your video and script files are not touched.'
		)
	)
	_themed_modal(
		"Delete the Draft?",
		what_goes % name_shown,
		[
			{
				"text": "DELETE DRAFT",
				"accent": UITheme.DANGER,
				"on_press": _delete_draft.bind(draft_id),
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _delete_draft(draft_id: String) -> void:
	JourneyDraft.delete(draft_id)
	_forget_drafts()
	_sort_and_populate()
	# A journey's page is open when its own draft was deleted: its EDIT button no longer says DRAFT.
	if not _current_journey.is_empty():
		_refresh_edit_lock()


# The earlier drafts kept behind a draft (its backups), newest first, each with OPEN: that one becomes the
# draft and opens in the builder, over `journey` ({} for a journey never saved). The draft it replaces is
# kept as the newest of them, so this can be taken back.
func _show_earlier_drafts(draft_id: String, journey: Dictionary) -> void:
	var made: Dictionary = _make_modal_overlay(520)
	var column: VBoxContainer = made["body"]
	var overlay: Node = made["overlay"]

	var heading: Label = Label.new()
	_style_label(heading, UITheme.PURPLE_BRIGHT, 18)
	heading.text = "Earlier Drafts"
	column.add_child(heading)

	var note: Label = Label.new()
	_style_label(note, UITheme.WHITE_SOFT, 13)
	note.text = tr(
		"Opening one makes it the draft. The draft it replaces is kept as the newest of these."
	)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(120, 0)  # a wrapping Label needs a width, or grows very tall
	column.add_child(note)

	for backup: Dictionary in JourneyDraft.backups_of(draft_id):
		var slot: int = int(backup["slot"])
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var written: Label = Label.new()
		_style_label(written, UITheme.WHITE_SOFT, 13)
		written.text = (
			tr("%s  ·  %d nodes")
			% [JourneyDraft.when_text(int(backup["saved_at"])), int(backup["node_count"])]
		)
		written.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(written)
		var open_btn: Button = Button.new()
		open_btn.text = "OPEN"
		_style_button(open_btn, UITheme.CYAN)
		open_btn.pressed.connect(
			func() -> void:
				overlay.queue_free()
				_restore_and_open(draft_id, slot, journey)
		)
		row.add_child(open_btn)
		column.add_child(row)

	var close_row: HBoxContainer = HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_END
	var close_btn: Button = Button.new()
	close_btn.text = "CLOSE"
	_style_button(close_btn, UITheme.PURPLE_MID)
	close_btn.pressed.connect(func() -> void: overlay.queue_free())
	close_row.add_child(close_btn)
	column.add_child(close_row)


func _restore_and_open(draft_id: String, slot: int, journey: Dictionary) -> void:
	var record: Dictionary = JourneyDraft.read(draft_id, slot)
	if JourneyDraft.is_from_a_newer_app(record):
		_open_draft_in_the_builder(journey, record, draft_id)  # says why it can't, restoring nothing
		return
	if not JourneyDraft.restore(draft_id, slot):
		_show_message("Can't Restore", "That earlier draft could not be read.")
		return
	_forget_drafts()
	_open_in_the_builder(journey, draft_id)


# The lock stops the recipient of a locked export (or a paid split's scripts half) opening it in the
# builder. A locked journey's data is sealed (JourneySeal), which deters editing; it is not copy
# protection, so the message says what happened without overpromising. A copy whose author set a
# password is offered the unlock.
func _show_locked_message() -> void:
	if bool(_current_journey.get("unlockable", false)):
		_ask_unlock_password(_current_journey)
		return
	_show_message(
		"Locked",
		"This journey is locked — its creator locked it when they shared it. It can be played, but not opened in the builder or exported."
	)


# Asks for the author's password of a locked copy. The right one turns the copy back into an ordinary
# journey that can be edited and exported. `locked_copy` is the catalogue's entry for it.
func _ask_unlock_password(locked_copy: Dictionary) -> void:
	var modal: Dictionary = _make_modal_overlay(520)
	var overlay: Node = modal["overlay"]
	var column: VBoxContainer = modal["body"]

	var header: Label = Label.new()
	_style_label(header, UITheme.PURPLE_BRIGHT, 18)
	header.text = "🔒 LOCKED"
	column.add_child(header)

	var info: Label = Label.new()
	_style_label(info, UITheme.WHITE_SOFT, 13)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "This journey is locked: its creator locked it when they shared it. It can be played, but not opened in the builder, exported, or built on.\n\nIts creator set a password. With it, this copy can be unlocked and becomes an ordinary journey you can edit."
	column.add_child(info)

	var password_field: LineEdit = LineEdit.new()
	password_field.secret = true
	password_field.placeholder_text = "Author's password"
	column.add_child(password_field)

	var refusal: Label = Label.new()
	_style_label(refusal, UITheme.AMBER, 13)
	refusal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	refusal.visible = false
	column.add_child(refusal)

	column.add_child(HSeparator.new())
	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.add_theme_constant_override("separation", 10)
	button_row.alignment = BoxContainer.ALIGNMENT_END
	var cancel_button: Button = Button.new()
	cancel_button.text = "CANCEL"
	_style_button(cancel_button, UITheme.PURPLE_MID)
	cancel_button.pressed.connect(overlay.queue_free)
	button_row.add_child(cancel_button)
	var unlock_button: Button = Button.new()
	unlock_button.text = "UNLOCK"
	_style_button(unlock_button, UITheme.CYAN)
	button_row.add_child(unlock_button)
	column.add_child(button_row)

	var try_to_unlock: Callable = func() -> void:
		var journey_file: String = (
			ProjectSettings
			. globalize_path(str(locked_copy.get("folder", "")))
			. path_join("journey.json")
		)
		var outcome: String = JourneySeal.unlock_file(journey_file, password_field.text)
		if outcome == JourneySeal.UNLOCKED:
			overlay.queue_free()
			_on_copy_unlocked(locked_copy)
			return
		refusal.text = _unlock_refusal(outcome)
		refusal.visible = true
		password_field.select_all()
	unlock_button.pressed.connect(try_to_unlock)
	password_field.text_submitted.connect(func(_text: String) -> void: try_to_unlock.call())
	password_field.grab_focus()


func _unlock_refusal(outcome: String) -> String:
	match outcome:
		JourneySeal.REFUSED_WRONG_PASSWORD:
			return "That is not the password."
		JourneySeal.REFUSED_NOT_WRITTEN:
			return "The password is right, but the journey's file could not be written. Nothing was changed."
		_:
			return "This copy can't be unlocked."


# The copy on disk is now an ordinary journey; the catalogue's entry for it is brought in line, so EDIT
# and EXPORT work at once without a rescan.
func _on_copy_unlocked(unlocked_copy: Dictionary) -> void:
	unlocked_copy["locked"] = false
	unlocked_copy["unlockable"] = false
	_refresh_edit_lock()
	_show_message(
		"Unlocked",
		"This copy is unlocked. It is now an ordinary journey: you can open it in the builder and export it."
	)


# Journeys whose locked data was altered or damaged are left out of the catalogue. The player is told
# once per folder, so a rescan after every import does not repeat it.
func _tell_of_broken_seals() -> void:
	var newly_found: PackedStringArray = PackedStringArray()
	for folder_name: Variant in JourneyScanner.folders_with_a_broken_seal:
		if not _broken_seals_told.has(folder_name):
			_broken_seals_told.append(folder_name)
			newly_found.append(str(folder_name))
	if newly_found.is_empty():
		return
	_show_message(
		"Locked Journey Damaged",
		(
			"The locked data of %s has been altered or damaged, so it can't be loaded:\n\n%s\n\nImport the journey again from its package. The damaged copy stays in your journeys folder, under the name above, until you delete it there."
			% [
				"this journey" if newly_found.size() == 1 else "these journeys",
				"\n".join(newly_found),
			]
		)
	)


func _on_delete_pressed() -> void:
	if _current_journey.is_empty():
		return
	var title: String = _current_journey.get("title", "this journey")
	var body: String = (
		'Permanently delete "%s"?\n\nAll videos, funscripts, and cover images in the journey folder will be removed. This cannot be undone.'
		% title
	)
	# Its sequels are journeys of their own: DELETE keeps them, DELETE WITH SEQUELS takes them too.
	var later_parts: Array = _later_parts_of(_current_journey)
	if not later_parts.is_empty():
		var sequel_titles: PackedStringArray = PackedStringArray()
		for part: Dictionary in later_parts:
			sequel_titles.append("• " + str(part.get("title", "")))
		body += (
			"\n\nIts sequels:\n%s\n\nDELETE keeps them in your catalogue. DELETE WITH SEQUELS deletes them too, with their saved runs, scores and drafts."
			% "\n".join(sequel_titles)
		)
	# A base with old renditions takes them with it: none can be converted without it.
	var rends: Array = _current_journey.get("renditions", [])
	if not rends.is_empty():
		body += (
			"\n\n⚠ %s built on this journey will be deleted too. They can't be converted without it:\n%s"
			% [_rendition_count_text(rends), _rendition_name_list(rends)]
		)
	var draft_id: String = JourneyDraft.id_for_folder(str(_current_journey.get("folder_name", "")))
	if JourneyDraft.has_draft(draft_id) or JourneyDraft.has_backups(draft_id):
		body += "\n\nIts draft, your unsaved work on it, is deleted too."
	if later_parts.is_empty():
		_ask_before_a_risky_step("Delete Journey", body, "DELETE", _confirm_delete)
		return
	_themed_modal(
		"Delete Journey",
		body,
		[
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
			{"text": "DELETE", "accent": UITheme.DANGER, "on_press": _confirm_delete},
			{
				"text": "DELETE WITH SEQUELS",
				"accent": UITheme.DANGER,
				"on_press": _confirm_delete.bind(later_parts)
			},
		]
	)


# Every installed journey that continues `journey`, and every one that continues those, and so on: its
# sequels, their sequels and further, in that order (Part 2 before Part 3). A journey reached twice, or a
# hand-edited link that leads back round, is listed once.
func _later_parts_of(journey: Dictionary) -> Array:
	var later_parts: Array = []
	var seen_ids: Dictionary = {str(journey.get("journey_id", "")): true}
	var to_visit: Array = [journey]
	while not to_visit.is_empty():
		var earlier: Dictionary = to_visit.pop_front()
		for sequel: Dictionary in JourneySequel.sequels_of(
			str(earlier.get("journey_id", "")), _journeys
		):
			var sequel_id: String = str(sequel.get("journey_id", ""))
			if seen_ids.has(sequel_id):
				continue
			seen_ids[sequel_id] = true
			later_parts.append(sequel)
			to_visit.append(sequel)
	return later_parts


# Deletes the open journey, and the journeys in `later_parts` with it (DELETE WITH SEQUELS).
func _confirm_delete(later_parts: Array = []) -> void:
	_delete_journey_files(_current_journey)
	_journeys.erase(_current_journey)
	for part: Dictionary in later_parts:
		_delete_journey_files(part)
		_journeys.erase(part)
	_forget_drafts()
	_current_journey = {}
	_current_series = {}
	_close_modal()
	_sort_and_populate()


# A journey's folder and everything kept for it elsewhere: its old renditions, saved run, scoreboard,
# finished-run record and draft.
func _delete_journey_files(journey: Dictionary) -> void:
	var base_folder_name: String = str(journey.get("folder_name", ""))
	for rend: Dictionary in journey.get("renditions", []):
		_delete_rendition_files(rend, base_folder_name)
	var folder: String = journey.get("folder", "")
	if folder != "":
		JourneyData.delete_dir_recursive(folder)
	# Also drop the save file and scoreboard — a deleted journey shouldn't leave
	# orphan data in user:// that would resurface if the user creates a new
	# journey with the same folder name.
	JourneySaveService.delete_save(base_folder_name)
	ScoreboardService.clear(base_folder_name)
	# The record of the player's last finished run, which a sequel continues from, goes with the journey.
	JourneySaveService.delete_carryover(str(journey.get("journey_id", "")))
	# So does its draft: left behind it would turn up as a draft card naming files that are gone.
	JourneyDraft.delete(JourneyDraft.id_for_folder(base_folder_name))


# ---------------------------------------------------------------------------
# Export (.fhj packaging)
# ---------------------------------------------------------------------------


# Puts DELETE at the far end of the action row, behind a gap.
#
# It sat between EDIT JOURNEY and EXPORT — the one irreversible action in the middle of a row of safe
# ones, the same width and weight as its neighbours, reachable by a misjudged click aimed at either. The
# row is built by appending, and DELETE happens to be defined in the scene before EXPORT
# exists, so its position was an accident of construction rather than a decision.
func _isolate_delete_button() -> void:
	if not is_instance_valid(_delete_btn):
		return
	var row: Node = _delete_btn.get_parent()
	if row == null:
		return
	var gap: Control = Control.new()
	gap.custom_minimum_size.x = DESTRUCTIVE_GAP
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(gap)
	row.move_child(_delete_btn, row.get_child_count() - 1)


func _build_export_button() -> void:
	_export_btn = Button.new()
	_export_btn.text = "⬆  EXPORT"
	_style_button(_export_btn, UITheme.PURPLE_MID)
	_export_btn.pressed.connect(_on_export_pressed)
	_play_btn.get_parent().add_child(_export_btn)


func _on_export_pressed() -> void:
	# Not while a dialog or a progress bar is up: a second press reaching here from the keyboard would
	# open a second release screen.
	if _current_journey.is_empty() or _open_modal_count > 0:
		return
	# Re-packaging a paid import is the same leak the lock guards against, so export is blocked too.
	if bool(_current_journey.get("locked", false)):
		_show_locked_message()
		return
	_read_standing_from_disk(_current_journey)
	var installed_record: Dictionary = _current_journey.get("installed", {})
	if (
		str(_current_journey.get("origin", "")) == JourneyUpdate.ORIGIN_INSTALLED
		and bool(installed_record.get("Edited", false))
	):
		_ask_whose_edited_copy_this_is()
	else:
		_open_release_screen()


# An installed copy that was edited in the builder is about to be exported. It cannot go out under the
# revision it was installed as, because its content is no longer that revision's. The author of the
# journey continues its revisions; anyone else exports a new journey of their own.
func _ask_whose_edited_copy_this_is() -> void:
	_themed_modal(
		"Whose Journey Is This?",
		(
			'"%s" was installed from a package and then edited in the builder.\n\n•  An update to the original — you are its author. It keeps its identity and moves to its next revision, so players who have it can update.\n•  My own journey — a new journey based on it, with an identity of its own, starting at revision 1.\n\nEither way FHJ treats it as a journey made on this computer from now on.'
			% str(_current_journey.get("title", ""))
		),
		[
			{
				"text": "AN UPDATE TO THE ORIGINAL",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _claim_edited_copy.bind(true)
			},
			{
				"text": "MY OWN JOURNEY",
				"accent": UITheme.CYAN,
				"on_press": _claim_edited_copy.bind(false)
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _claim_edited_copy(as_the_original: bool) -> void:
	var folder_abs: String = ProjectSettings.globalize_path(str(_current_journey.get("folder", "")))
	var claimed: bool = (
		JourneyUpdate.claim_as_the_original(folder_abs)
		if as_the_original
		else JourneyUpdate.claim_as_a_new_journey(folder_abs, JourneyData.new_journey_id())
	)
	if not claimed:
		_show_message("Export Failed", "The journey's journey.json could not be read or written.")
		return
	_read_standing_from_disk(_current_journey)
	_modal_author.text = _author_and_revision_line(_current_journey)
	_open_release_screen()


# ── Release ──────────────────────────────────────────────────────────────────
# A journey is released from one screen (ReleaseScreen): the revision's label and note, the format, the
# lock, what a split sells, the update file, and the preflight. The screen gathers; the functions here
# write the files.


# Opens the release screen for the open journey. The journey's files are read and hashed first, for the
# preflight; that is what the progress bar is for.
func _open_release_screen() -> void:
	if is_instance_valid(_release_screen):
		return  # already open
	var folder: String = str(_current_journey.get("folder", ""))
	var progress: Dictionary = _show_progress_overlay("Checking the journey's files…")
	(progress["bar"] as ProgressBar).indeterminate = true
	var survey: Dictionary = await JourneyPackager.survey_for_release(folder)
	(progress["overlay"] as Node).queue_free()
	if not bool(survey.get("ok", false)):
		_show_message("Export Failed", str(survey.get("error", "Unknown error.")))
		return
	_release_screen = ReleaseScreen.new()
	_release_screen.offers_master_backup = (
		str(_current_journey.get("origin", "")) == JourneyUpdate.ORIGIN_MASTER
	)
	add_child(_release_screen)
	_release_screen.open(
		_export_default_name().get_basename(),
		ProjectSettings.globalize_path(folder),
		_current_journey.get("release", {}),
		survey
	)
	_release_screen.password_wanted.connect(_ask_lock_password.bind(_give_release_its_password))
	_release_screen.master_backup_wanted.connect(_pick_master_backup_location)
	_release_screen.release_confirmed.connect(_pick_release_folder)


# The password the author just typed goes to the release screen as its record; the text is not kept.
func _give_release_its_password() -> void:
	if is_instance_valid(_release_screen):
		_release_screen.set_password_record(JourneySeal.password_record(_lock_password))
	_lock_password = ""


# The revision the open journey's next release writes.
func _revision_to_release() -> int:
	var release: Dictionary = _current_journey.get("release", {})
	return maxi(int(release.get("revision", 0)), JourneyRelease.FIRST_REVISION)


func _pick_release_folder(release: Dictionary, choices: Dictionary) -> void:
	var dialog: FileDialog = FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.title = "Choose the folder for this release's files"
	SettingsService.remember_browse_dir(dialog)
	dialog.dir_selected.connect(
		func(out_dir: String) -> void:
			dialog.queue_free()
			_confirm_release_into(out_dir, release, choices)
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


# A release writes files under fixed names, so releasing a revision twice into one folder would replace
# the first files. That is asked about before anything is written.
func _confirm_release_into(out_dir: String, release: Dictionary, choices: Dictionary) -> void:
	# The release screen names the files. With it closed, nothing is written: the question about
	# replacing files could not be asked.
	if not is_instance_valid(_release_screen):
		return
	var already_there: PackedStringArray = PackedStringArray()
	for file_name: String in _release_screen.planned_file_names():
		if FileAccess.file_exists(out_dir.path_join(file_name)):
			already_there.append(file_name)
	if already_there.is_empty():
		_run_release(out_dir, release, choices)
		return
	_themed_modal(
		"Replace Existing Files?",
		(
			"This folder already has %d of the files this release writes:\n\n%s\n\nReplace them?"
			% [already_there.size(), "\n".join(already_there)]
		),
		[
			{
				"text": "REPLACE",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _run_release.bind(out_dir, release, choices)
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


# Writes every file of the release into `out_dir`: the full package (or the two packs of a split), then
# the update file(s) when the author chose a revision to update from. The choices are remembered for the
# journey's next release.
func _run_release(out_dir: String, release: Dictionary, choices: Dictionary) -> void:
	var folder: String = str(_current_journey.get("folder", ""))
	var folder_abs: String = ProjectSettings.globalize_path(folder)
	var journey_name: String = _export_default_name().get_basename()
	var revision: int = _revision_to_release()
	if is_instance_valid(_release_screen):
		_release_screen.queue_free()
	JourneyReleasePlan.write_choices(folder_abs, choices)

	var is_split: bool = JourneyReleasePlan.pack_of(choices) == "scripts"
	var update_from: int = JourneyReleasePlan.update_from(
		choices,
		JourneyRelease.revisions_released_as(
			folder_abs, JourneyReleasePlan.pack_of(choices), revision
		)
	)
	var progress: Dictionary = _show_progress_overlay("Releasing revision %d…" % revision)
	var bar: ProgressBar = progress["bar"]
	# The full files fill the first half of the bar when an update follows them.
	var share_of_full_files: float = 0.5 if update_from > 0 else 1.0
	var full_progress: Callable = func(fraction: float) -> void:
		bar.value = fraction * share_of_full_files * 100.0
	var update_progress: Callable = func(fraction: float) -> void:
		bar.value = (share_of_full_files + fraction * (1.0 - share_of_full_files)) * 100.0

	var written: PackedStringArray = PackedStringArray()
	var full_result: Dictionary
	if is_split:
		full_result = await JourneyPackager.export_split(
			folder,
			out_dir.path_join(JourneyReleasePlan.split_base_name(journey_name, revision)),
			choices["PaidRoles"],
			full_progress,
			Callable(),
			release
		)
		written.append(str(full_result.get("scripts", "")).get_file())
		written.append(str(full_result.get("video", "")).get_file())
	else:
		var full_name: String = JourneyReleasePlan.file_name(
			journey_name, JourneyReleasePlan.KIND_FULL, revision
		)
		full_result = await JourneyPackager.export_journey(
			folder,
			out_dir.path_join(full_name),
			"embedded",
			full_progress,
			Callable(),
			bool(choices["Lock"]),
			release
		)
		written.append(full_name)
	if not bool(full_result.get("ok", false)):
		(progress["overlay"] as Node).queue_free()
		# A journey from before ids may have been given one before the export failed: the page and the
		# builder have to see it, or the next save would take the journey for a new one.
		_refresh_release_of_current_journey()
		_show_message("Release Failed", str(full_result.get("error", "Unknown error.")))
		return

	var update_result: Dictionary = {"ok": true}
	# The update takes its lock and password from the record the full files just wrote. Without that
	# record a locked release could get an unlocked update, so no update is written.
	if update_from > 0 and not bool(full_result.get("release_recorded", false)):
		update_result = {
			"ok": false,
			"error": "the release record could not be written to the journey's folder.",
		}
	elif update_from > 0 and is_split:
		update_result = await JourneyPackager.export_split_update(
			folder,
			out_dir.path_join(
				JourneyReleasePlan.split_base_name(journey_name, revision, update_from)
			),
			update_from,
			choices["PaidRoles"],
			update_progress,
			Callable(),
			release
		)
		for update_file: String in ["scripts", "video"]:
			if str(update_result.get(update_file, "")) != "":
				written.append(str(update_result[update_file]).get_file())
	elif update_from > 0:
		var update_name: String = JourneyReleasePlan.file_name(
			journey_name, JourneyReleasePlan.KIND_UPDATE, revision, update_from
		)
		update_result = await JourneyPackager.export_update(
			folder,
			out_dir.path_join(update_name),
			update_from,
			update_progress,
			Callable(),
			release
		)
		if bool(update_result.get("ok", false)):
			written.append(update_name)
	(progress["overlay"] as Node).queue_free()

	var update_trouble: String = ""
	if not bool(update_result.get("ok", false)):
		update_trouble = (
			"\n\n⚠ The update file could not be written: %s\nThe full files above were written."
			% str(update_result.get("error", "Unknown error."))
		)
	_show_message(
		"Revision %d Released" % revision,
		(
			"Written to %s:\n\n%s%s%s"
			% [out_dir, "\n".join(written), update_trouble, _release_summary(full_result)]
		)
	)
	_refresh_release_of_current_journey()


# ── Master backup ────────────────────────────────────────────────────────────


func _pick_master_backup_location() -> void:
	var dialog: FileDialog = FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.title = "Export Master Backup"
	dialog.add_filter("*.fhj", "FHJ Journey Package")
	dialog.current_file = (
		"%s r%d (master backup).fhj"
		% [_export_default_name().get_basename(), _revision_to_release()]
	)
	SettingsService.remember_browse_dir(dialog)
	dialog.file_selected.connect(
		func(path: String) -> void:
			dialog.queue_free()
			_run_master_backup(path)
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


func _run_master_backup(out_path: String) -> void:
	if not out_path.to_lower().ends_with(".fhj"):
		out_path += ".fhj"
	var progress: Dictionary = _show_progress_overlay("Writing the master backup…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await JourneyPackager.export_master(
		_export_folder(), out_path, func(fraction: float) -> void: bar.value = fraction * 100.0
	)
	(progress["overlay"] as Node).queue_free()
	if bool(result.get("ok", false)):
		_show_message(
			"Master Backup Written",
			(
				"Saved to:\n%s\n\nThis file is your own editable journey, unlocked, with your builder notes and release history. Keep it private: don't give it to players. Nothing was released."
				% out_path
			)
		)
	else:
		_show_message("Backup Failed", str(result.get("error", "Unknown error.")))


# The folder and the default file name of the open journey's export.
func _export_folder() -> String:
	return str(_current_journey.get("folder", ""))


func _export_default_name() -> String:
	var title: String = str(_current_journey.get("title", "journey"))
	return JourneyReleasePlan.name_for_a_file(title) + ".fhj"


# Asks for the optional author's password of a locked export, keeps it in _lock_password, then calls
# `then`. With a password, whoever knows it can unlock their copy in the builder; without one nobody can.
func _ask_lock_password(then: Callable) -> void:
	_lock_password = ""
	var modal: Dictionary = _make_modal_overlay(520)
	var overlay: Node = modal["overlay"]
	var column: VBoxContainer = modal["body"]

	var header: Label = Label.new()
	_style_label(header, UITheme.PURPLE_BRIGHT, 18)
	header.text = "🔒 AUTHOR'S PASSWORD (OPTIONAL)"
	column.add_child(header)

	var info: Label = Label.new()
	_style_label(info, UITheme.WHITE_SOFT, 13)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "With a password, anyone who knows it can unlock their copy: they press 🔒 LOCKED on the journey's page and type it, and the copy becomes an ordinary journey.\n\nLeave both boxes empty and nobody can unlock a copy. Your own copy stays editable either way. The password of a file can't be changed or recovered once it is exported."
	column.add_child(info)

	var password_field: LineEdit = LineEdit.new()
	password_field.secret = true
	password_field.placeholder_text = "Password (optional)"
	column.add_child(password_field)
	var repeat_field: LineEdit = LineEdit.new()
	repeat_field.secret = true
	repeat_field.placeholder_text = "The same password again"
	column.add_child(repeat_field)

	var refusal: Label = Label.new()
	_style_label(refusal, UITheme.AMBER, 13)
	refusal.text = "The two boxes don't match."
	refusal.visible = false
	column.add_child(refusal)

	column.add_child(HSeparator.new())
	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.add_theme_constant_override("separation", 10)
	button_row.alignment = BoxContainer.ALIGNMENT_END
	var cancel_button: Button = Button.new()
	cancel_button.text = "CANCEL"
	_style_button(cancel_button, UITheme.PURPLE_MID)
	cancel_button.pressed.connect(overlay.queue_free)
	button_row.add_child(cancel_button)
	var continue_button: Button = Button.new()
	continue_button.text = "CONTINUE ▸"
	_style_button(continue_button, UITheme.CYAN)
	continue_button.pressed.connect(
		func() -> void:
			if password_field.text != repeat_field.text:
				refusal.visible = true
				return
			_lock_password = password_field.text
			overlay.queue_free()
			then.call()
	)
	button_row.add_child(continue_button)
	column.add_child(button_row)


# What an export's result says about the release it made, for the "exported" message. Blank for an
# export with no revision.
func _release_summary(export_result: Dictionary) -> String:
	var revision: int = int(export_result.get("revision", JourneyRelease.NO_REVISION))
	if revision <= JourneyRelease.NO_REVISION:
		return ""
	if not bool(export_result.get("release_recorded", false)):
		return (
			"\n\nReleased as revision %d, but its release record could not be written to the journey's folder."
			% revision
		)
	return (
		"\n\nReleased as revision %d. Your next save in the builder starts revision %d."
		% [revision, revision + 1]
	)


# After an export the open journey has a new release record; read its state again so the detail page
# and the next export show it.
func _refresh_release_of_current_journey() -> void:
	if _current_journey.is_empty():
		return
	_read_standing_from_disk(_current_journey)
	_modal_author.text = _author_and_revision_line(_current_journey)


# The catalogue's journey with this id, with its standing read fresh from disk, or {} when there is
# none. What every import asks before it decides whether a journey may be replaced.
func _installed_copy_of(journey_id: String) -> Dictionary:
	var copy: Dictionary = JourneyPackage.find_id_collision(journey_id, _journeys)
	if not copy.is_empty():
		_read_standing_from_disk(copy)
	return copy


# Reads again, from the journey's folder, which revision a catalogue entry is and whose it is, and
# writes them into the entry. The catalogue is scanned when the screen opens and after an install, but
# an export in between changes both: a journey's first export is what makes it its author's own. Every
# decision that could overwrite a journey reads this first, so it never acts on what was true earlier.
func _read_standing_from_disk(journey: Dictionary) -> void:
	var folder: String = str(journey.get("folder", ""))
	if folder == "":
		return
	var journey_data: Dictionary = JourneyScanner._read_raw_json(folder)
	if journey_data.is_empty():
		return
	journey["journey_id"] = str(journey_data.get("JourneyId", journey.get("journey_id", "")))
	journey["release"] = JourneyRelease.state_of(folder, journey_data)
	journey["origin"] = JourneyUpdate.origin_of(folder, journey_data)
	journey["installed"] = JourneyUpdate.read_installed(folder)


# The detail page's line under the title: the author, then which revision this copy is.
func _author_and_revision_line(journey: Dictionary) -> String:
	var line: String = tr("by ") + (journey.get("author", tr("Unknown")) as String)
	var release: Dictionary = journey.get("release", {})
	var revision_text: String = JourneyRelease.describe(
		int(release.get("revision", JourneyRelease.NO_REVISION)), str(release.get("label", ""))
	)
	if revision_text == "":
		return line
	line += "  ·  " + revision_text
	# Only the author's own copy has release records, so only it can be "not released yet".
	if bool(release.get("has_releases", false)) and not bool(release.get("released", false)):
		line += " (not released yet)"
	return line


# ── Themed modal overlays ────────────────────────────────────────────────────
# Native AcceptDialog/ConfirmationDialog render in Godot's gray default theme, so every export/import
# dialog uses these instead: a dim full-screen overlay with an app-themed panel, CENTERED via a
# CenterContainer. (Anchoring an auto-sized panel with PRESET_CENTER pins its top-left to the middle,
# which is why the split modal appeared off-centre.)


# Dim overlay + centered themed panel, already added to the tree. Returns {overlay, body}; fill `body`
# (a VBox) and free `overlay` when done.
func _make_modal_overlay(min_width: int = 480) -> Dictionary:
	# The overlay stops the mouse, but the button that opened it would keep the keyboard: Enter or Space
	# would press it again from underneath. So nothing keeps the focus.
	get_viewport().gui_release_focus()
	var overlay: ColorRect = ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.6)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	var ps: StyleBoxFlat = StyleBoxFlat.new()
	ps.bg_color = UITheme.PANEL_BG
	ps.border_color = UITheme.PURPLE_BRIGHT
	ps.set_border_width_all(2)
	ps.set_corner_radius_all(6)
	ps.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", ps)
	center.add_child(panel)

	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.custom_minimum_size = Vector2(min_width, 0)
	panel.add_child(body)

	add_child(overlay)
	# Counted so a multi-file import knows when one file's dialogs are done.
	_open_modal_count += 1
	overlay.tree_exited.connect(_on_modal_closed)
	return {"overlay": overlay, "body": body}


# A themed message / confirmation modal: title, wrapped body, and a right-aligned button row. Each
# button = {"text": String, "accent": Color, "on_press": Callable}; pressing one frees the overlay then
# calls its on_press (an absent/invalid Callable just dismisses).
func _themed_modal(title: String, body_text: String, buttons: Array) -> void:
	var m: Dictionary = _make_modal_overlay()
	var col: VBoxContainer = m["body"]
	var overlay: Node = m["overlay"]

	var hdr: Label = Label.new()
	# Capitals, as UITheme.build_centered_modal draws every other modal title.
	_style_label(hdr, UITheme.PURPLE_BRIGHT, 18, true)
	hdr.text = title
	col.add_child(hdr)

	if body_text != "":
		var lbl: Label = Label.new()
		_style_label(lbl, UITheme.WHITE_SOFT, 14)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(480, 0)
		lbl.text = body_text
		col.add_child(lbl)

	col.add_child(HSeparator.new())
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	for b: Dictionary in buttons:
		var btn: Button = Button.new()
		btn.text = str(b["text"])
		_style_button(btn, b.get("accent", UITheme.PURPLE_MID))
		var cb: Callable = b.get("on_press", Callable())
		btn.pressed.connect(
			func() -> void:
				overlay.queue_free()
				if cb.is_valid():
					cb.call()
		)
		row.add_child(btn)
	col.add_child(row)


# Progress overlay (themed, centered). Returns {overlay, bar}; caller updates bar.value (0–100) and
# frees overlay when done.
func _show_progress_overlay(title: String) -> Dictionary:
	var m: Dictionary = _make_modal_overlay(420)
	var col: VBoxContainer = m["body"]
	var lbl: Label = Label.new()
	_style_label(lbl, UITheme.PURPLE_BRIGHT, 18, true)
	lbl.text = title
	col.add_child(lbl)
	var bar: ProgressBar = ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 0.0
	col.add_child(bar)
	return {"overlay": m["overlay"], "bar": bar}


func _show_message(title: String, body: String) -> void:
	_themed_modal(title, body, [{"text": "OK", "accent": UITheme.PURPLE_BRIGHT}])


# ---------------------------------------------------------------------------
# Import (.fhj packaging)
# ---------------------------------------------------------------------------


func _build_import_button() -> void:
	_import_btn = Button.new()
	_import_btn.text = "⬇  IMPORT"
	_style_button(_import_btn, UITheme.PURPLE_BRIGHT)
	_import_btn.pressed.connect(_on_import_pressed)
	_top_bar.add_child(_import_btn)
	_centre_in_their_row(_top_bar)


func _on_import_pressed() -> void:
	# One import at a time: a second one started while the first still has files or questions waiting
	# would replace its list and open two files' dialogs at once.
	if _open_modal_count > 0 or not _import_queue.is_empty():
		return
	var dialog: FileDialog = FileDialog.new()
	# Several files can be chosen at once: a split journey is two, and an update may come with them.
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.title = "Import Journey"
	dialog.add_filter("*.fhj, *.zip", "Journey Package or Folder Zip")
	dialog.add_filter("*.fhj", "FHJ Journey Package")
	# Journeys were shared as plain zips of the journey folder before .fhj existed, and those are
	# still in circulation — the button that says IMPORT should take them.
	dialog.add_filter("*.zip", "Journey Folder Zip (legacy)")
	SettingsService.remember_browse_dir(dialog)
	dialog.files_selected.connect(
		func(paths: PackedStringArray) -> void:
			dialog.queue_free()
			_import_files(paths)
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


# Imports the chosen files one after another, in the order they depend on each other
# (JourneyPackage.import_order), whatever order they were picked in. Each file goes through the same
# preview and questions as a file imported alone; the next starts when the last dialog of the one
# before has closed.
func _import_files(paths: PackedStringArray) -> void:
	var files: Array = []
	for path: String in paths:
		var manifest: Dictionary = (
			{} if path.to_lower().ends_with(".zip") else JourneyPackager.read_manifest(path)
		)
		files.append({"path": path, "manifest": manifest})
	_import_queue.assign(JourneyPackage.import_order(files))
	_import_next_in_queue()


func _import_next_in_queue() -> void:
	if _import_queue.is_empty():
		return
	var path: String = _import_queue.pop_front()
	if path.to_lower().ends_with(".zip"):
		_open_journey_zip(path)
	else:
		_open_package(path)
	if not _import_queue.is_empty():
		_import_next_when_dialogs_have_closed()


# Waits until no import dialog or progress bar is open, then starts the next file. One dialog hands
# over to the next within a frame, so "closed" means none open for two frames running.
func _import_next_when_dialogs_have_closed() -> void:
	var quiet_frames: int = 0
	while quiet_frames < 2:
		await get_tree().process_frame
		quiet_frames = quiet_frames + 1 if _open_modal_count == 0 else 0
	_import_next_in_queue()


func _on_modal_closed() -> void:
	_open_modal_count -= 1


# A legacy journey zip: somebody's journey folder, zipped, from before .fhj packaging. Each journey.json
# inside is its own install, offered one after another.
#
# The preview, the id-collision prompt and the installer are the package flow's, reached through a
# manifest derived from the journey.json inside (see JourneyPackager.read_zip_journeys). Only the
# extraction differs.
func _open_journey_zip(zip_abs: String) -> void:
	_zip_progress_notes = PackedStringArray()
	var found: Dictionary = JourneyPackager.read_zip_journeys(zip_abs)
	if not bool(found.get("ok", false)):
		_show_message("Import Failed", str(found.get("error", "Unrecognized file.")))
		return
	var journeys: Array = found.get("journeys", [])
	if bool(found.get("large", false)):
		# Godot reads a zip entry whole into memory, so a big archive may simply run out. Warned rather
		# than refused: it depends on the machine, and refusing an import that would have worked is its
		# own kind of wrong.
		_themed_modal(
			"Large Zip",
			(
				"This zip is %s. Older zips are unpacked a whole file at a time, so a very large one can run out of memory — unlike an .fhj, which streams.\n\nIt may work; if it fails, ask whoever shared it for an .fhj export."
				% String.humanize_size(int(found.get("archive_bytes", 0)))
			),
			[
				{
					"text": "IMPORT ANYWAY",
					"accent": UITheme.PURPLE_BRIGHT,
					"on_press": _zip_import_next.bind(zip_abs, journeys, 0)
				},
				{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
			]
		)
		return
	_zip_import_next(zip_abs, journeys, 0)


# Walks the journeys found in a zip, previewing each in turn. Sequential rather than all-at-once so each
# keeps the confirmation and the id-collision choice a single import gets; `index` is where we are.
func _zip_import_next(zip_abs: String, journeys: Array, index: int) -> void:
	if index >= journeys.size():
		if journeys.size() > 1:
			var finished: String = "Went through all %d journeys in the zip." % journeys.size()
			if not _zip_progress_notes.is_empty():
				finished += "\n\n" + "\n".join(_zip_progress_notes)
			_show_message("Import Finished", finished)
		return
	var entry: Dictionary = journeys[index]
	var manifest: Dictionary = entry["manifest"]
	var more: String = ""
	if journeys.size() > 1:
		more = "\n\nJourney %d of %d in this zip." % [index + 1, journeys.size()]
	_show_zip_import_preview(zip_abs, journeys, index, str(entry["root"]), manifest, more)


func _show_zip_import_preview(
	zip_abs: String, journeys: Array, index: int, root: String, manifest: Dictionary, extra: String
) -> void:
	var counts: Dictionary = manifest.get("counts", {})
	var body: String = (
		"%s\nby %s\n\n%d rounds · %d forks · %d shops · %d storyboards"
		% [
			str(manifest.get("name", "Untitled")),
			str(manifest.get("author", "Unknown")),
			int(counts.get("rounds", 0)),
			int(counts.get("forks", 0)),
			int(counts.get("shops", 0)),
			int(counts.get("storyboards", 0)),
		]
	)
	var need: String = str(manifest.get("min_version", ""))
	if need != "" and not UpdateService.app_meets(need):
		body += (
			"\n\n⚠ Made for FHJ v%s or newer (you're on v%s). It may not open or play correctly."
			% [need, UpdateService.current_version()]
		)
	# Which revision this is, and whether it resets players' progress, as in a package's preview.
	body += _revision_lines_for_import(manifest)
	body += extra

	_themed_modal(
		"Import Journey",
		body,
		[
			{
				"text": "IMPORT",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _begin_zip_import.bind(zip_abs, journeys, index, root, manifest)
			},
			{
				"text": "SKIP" if journeys.size() > 1 else "CANCEL",
				"accent": UITheme.PURPLE_MID,
				"on_press": _zip_import_next.bind(zip_abs, journeys, index + 1)
			},
		]
	)


# The same id-collision question a package import asks, in the same words: the archive may hold a
# journey already in the catalogue, and overwriting or copying is the player's call.
func _begin_zip_import(
	zip_abs: String, journeys: Array, index: int, root: String, manifest: Dictionary
) -> void:
	var collision: Dictionary = _installed_copy_of(str(manifest.get("journey_id", "")))
	if collision.is_empty():
		_run_zip_install(
			zip_abs,
			journeys,
			index,
			root,
			_unique_folder_name(str(manifest.get("name", "journey"))),
			"",
			NOT_A_REPLACE
		)
		return
	# The same protection a package import gives: a journey made on this computer is never replaced.
	if str(collision.get("origin", "")) == JourneyUpdate.ORIGIN_MASTER:
		_themed_modal(
			"This Is Your Own Journey",
			(
				'"%s" was made on this computer, and an imported file never replaces your own copy of a journey.\n\nYou can add this one as a separate copy.'
				% str(collision.get("title", ""))
			),
			[
				{
					"text": "IMPORT AS COPY",
					"accent": UITheme.CYAN,
					"on_press": _zip_import_as_copy.bind(zip_abs, journeys, index, root, manifest)
				},
				{
					"text": "SKIP",
					"accent": UITheme.PURPLE_MID,
					"on_press": _zip_import_next.bind(zip_abs, journeys, index + 1)
				},
			]
		)
		return

	_themed_modal(
		"Already Installed",
		(
			'A journey with this ID is already installed ("%s").\n\nOverwrite it, or import as a separate copy?%s'
			% [str(collision.get("title", "")), _overwrite_caution(collision)]
		),
		[
			{
				"text": "OVERWRITE",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press":
				_run_zip_install.bind(
					zip_abs,
					journeys,
					index,
					root,
					str(collision.get("folder_name", "")),
					"",
					_revision_being_replaced(collision)
				)
			},
			{
				"text": "IMPORT AS COPY",
				"accent": UITheme.CYAN,
				"on_press": _zip_import_as_copy.bind(zip_abs, journeys, index, root, manifest)
			},
			{
				"text": "SKIP",
				"accent": UITheme.PURPLE_MID,
				"on_press": _zip_import_next.bind(zip_abs, journeys, index + 1)
			},
		]
	)


# A journey from a zip installed beside the one already there: a folder and a JourneyId of its own.
func _zip_import_as_copy(
	zip_abs: String, journeys: Array, index: int, root: String, manifest: Dictionary
) -> void:
	_run_zip_install(
		zip_abs,
		journeys,
		index,
		root,
		_unique_folder_name(str(manifest.get("name", "journey")) + " copy"),
		JourneyData.new_journey_id(),
		NOT_A_REPLACE
	)


# `replaced_revision` is as for a package (_run_install): the revision of the copy an OVERWRITE replaces,
# or NOT_A_REPLACE. It decides what becomes of the player's saved run and high scores.
func _run_zip_install(
	zip_abs: String,
	journeys: Array,
	index: int,
	root: String,
	folder_name: String,
	new_id: String,
	replaced_revision: int
) -> void:
	var progress: Dictionary = _show_progress_overlay("Importing journey…")
	var bar: ProgressBar = progress["bar"]
	# The room a journey needs is checked against the archive's size, which is only a fair floor when
	# the zip holds that one journey; for a zip of several it would refuse journeys that fit.
	var bytes_needed: int = (
		JourneyPackager.ZIP_SIZE_UNKNOWN
		if journeys.size() > 1
		else JourneyPackager.file_size_of(zip_abs)
	)
	var result: Dictionary = await JourneyPackager.install_from_zip(
		zip_abs,
		root,
		folder_name,
		new_id,
		func(frac: float) -> void: bar.value = frac * 100.0,
		bytes_needed
	)
	(progress["overlay"] as Node).queue_free()
	var journey_name: String = str((journeys[index] as Dictionary)["manifest"].get("name", ""))
	if bool(result.get("ok", false)):
		# The same rule as a package: an overwrite keeps the saved run and high scores that still fit.
		# A zip from before revisions says nothing about what changed, so it clears them.
		var progress_note: String = _settle_progress_after_install(folder_name, replaced_revision)
		_scan_journeys()
		_sort_and_populate()
		if journeys.size() > 1:
			if progress_note != "":
				_zip_progress_notes.append("%s: %s" % [journey_name, progress_note.strip_edges()])
			_zip_import_next(zip_abs, journeys, index + 1)
		else:
			_show_message("Journey Imported", "Added to your catalogue." + progress_note)
		return
	var error: String = str(result.get("error", "Unknown error."))
	if index + 1 >= journeys.size():
		_show_message("Import Failed", error)
		return
	# One journey of several could not be installed: the others may still go in.
	_themed_modal(
		"Import Failed",
		'"%s" could not be imported.\n\n%s' % [journey_name, error],
		[
			{
				"text": "CONTINUE WITH THE NEXT",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _zip_import_next.bind(zip_abs, journeys, index + 1)
			},
			{"text": "STOP", "accent": UITheme.PURPLE_MID},
		]
	)


# Reads the manifest and either rejects the file (corrupt, from a newer app, or a rendition) or sends it
# the way its kind goes: an update, a video pack, or a journey's preview.
func _open_package(fhj_abs: String) -> void:
	var manifest: Dictionary = JourneyPackager.read_manifest(fhj_abs)
	if not bool(manifest.get("ok", false)):
		var why: String = str(manifest.get("error", "Unrecognized file."))
		if str(manifest.get("error", "")) == "newer_format":
			why = "This package was made by a newer version of FHJ. Update to import it."
		_show_message("Import Failed", why)
		return
	# An update holds only part of a journey, so it never goes down the install path.
	if int(manifest.get("update_from", 0)) > 0:
		_import_update(fhj_abs, manifest)
		return
	var pack: String = str(manifest.get("pack", "full"))
	# A video pack carries no journey.json and is added to what is installed. It is routed before the
	# rendition refusal on purpose: an old rendition installed without its video can still be given its
	# video pack, and then be converted.
	if pack == "video":
		_import_video_pack(fhj_abs, manifest)
		return
	if str(manifest.get("type", "journey")) == "rendition":
		_show_message(
			"Renditions Are No Longer Supported",
			(
				'"%s" is a rendition, an add-on from an older version of FHJ, and can no longer be imported.\n\nAsk its author for it as an ordinary journey. Authors now share new content as a sequel, and changes to a journey as an update.'
				% str(manifest.get("name", "This file"))
			)
		)
		return
	# "full" and "scripts" both carry journey.json → install as a journey. A "full" pack marked lean is
	# the 0.7.2 user-sourced re-link case (not the split scripts half), which isn't supported yet.
	if pack == "full" and str(manifest.get("mode", "embedded")) == "lean":
		_show_message(
			"Not Supported Yet",
			"This package ships without its video and needs re-linking — that arrives in a later update."
		)
		return
	_show_import_preview(fhj_abs, manifest)


func _show_import_preview(fhj_abs: String, manifest: Dictionary) -> void:
	var counts: Dictionary = manifest.get("counts", {})
	var body: String = (
		"%s\nby %s\n\n%d rounds · %d forks · %d shops · %d storyboards"
		% [
			str(manifest.get("name", "Untitled")),
			str(manifest.get("author", "Unknown")),
			int(counts.get("rounds", 0)),
			int(counts.get("forks", 0)),
			int(counts.get("shops", 0)),
			int(counts.get("storyboards", 0)),
		]
	)
	var need: String = str(manifest.get("min_version", ""))
	if need != "" and not UpdateService.app_meets(need):
		body += (
			"\n\n⚠ Made for FHJ v%s or newer (you're on v%s). It may not open or play correctly."
			% [need, UpdateService.current_version()]
		)
	body += _revision_lines_for_import(manifest)
	if str(manifest.get("pack", "full")) == "scripts":
		body += "\n\nℹ Scripts-only pack — after importing, add its companion video pack to play with video."
	if str(manifest.get("pack", "full")) == JourneyPackager.MASTER_PACK:
		body += "\n\nℹ Master backup — it restores the author's own editable journey, with its builder notes and release history."
	if bool(manifest.get("sealed", false)):
		body += "\n\n🔒 Locked for editing by its creator."

	_themed_modal(
		"Import Journey",
		body,
		[
			{
				"text": "IMPORT",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _begin_import.bind(fhj_abs, manifest)
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


# What the import preview says about a package's revision: which one it is, the author's line on what
# changed, and how it stands against the copy already installed. Blank for a package made before
# revisions existed.
func _revision_lines_for_import(manifest: Dictionary) -> String:
	var revision: int = int(manifest.get("revision", JourneyRelease.NO_REVISION))
	var label: String = str(manifest.get("revision_label", ""))
	var incoming: Dictionary = {"revision": revision, "label": label}
	var revision_text: String = JourneyRelease.describe(revision, label)
	if revision_text == "":
		return ""
	var lines: String = "\n\nThis package: %s" % revision_text
	var note: String = str(manifest.get("revision_note", ""))
	if note != "":
		lines += "\nWhat changed: %s" % note
	var installed_copy: Dictionary = _installed_copy_of(str(manifest.get("journey_id", "")))
	var comparison: String = JourneyRelease.import_comparison(
		installed_copy.get("release", {}), incoming
	)
	if comparison != "":
		lines += "\n" + comparison
	if (
		not installed_copy.is_empty()
		and JourneyRelease.author_reset_applies(
			_revision_being_replaced(installed_copy),
			int(manifest.get("reset_revision", JourneyRelease.NO_REVISION))
		)
	):
		lines += "\n⚠ Overwriting your copy resets your saved run and high scores: the author asked for that with this revision."
	return lines


# Resolves a JourneyId collision (or installs straight away when the id is new). Overwrite replaces the
# existing journey's folder (keeping the id); Import as copy installs to a fresh folder with a new id;
# Skip cancels.
func _begin_import(fhj_abs: String, manifest: Dictionary) -> void:
	var collision: Dictionary = _installed_copy_of(str(manifest.get("journey_id", "")))
	# A paid (scripts-only) pack is what a buyer receives — install it edit-locked.
	var lock: bool = str(manifest.get("pack", "full")) == "scripts"
	if collision.is_empty():
		_run_install(fhj_abs, _unique_folder_name(str(manifest.get("name", "journey"))), "", lock)
		return

	# A journey made on this computer is never replaced from a package: the package may be a locked or
	# older release of it, and the author's folder is the only copy of their work.
	if str(collision.get("origin", "")) == JourneyUpdate.ORIGIN_MASTER:
		_themed_modal(
			"This Is Your Own Journey",
			(
				'"%s" was made on this computer, and a package never replaces your own copy of a journey.\n\nYou can import the package as a separate copy.'
				% str(collision.get("title", ""))
			),
			[
				{
					"text": "IMPORT AS COPY",
					"accent": UITheme.CYAN,
					"on_press": _import_journey_as_copy.bind(fhj_abs, manifest)
				},
				{"text": "SKIP", "accent": UITheme.PURPLE_MID},
			]
		)
		return

	_themed_modal(
		"Already Installed",
		(
			'A journey with this ID is already installed ("%s").\n\nOverwrite it, or import as a separate copy?%s'
			% [str(collision.get("title", "")), _overwrite_caution(collision)]
		),
		[
			{
				"text": "OVERWRITE",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press":
				_run_install.bind(
					fhj_abs,
					str(collision.get("folder_name", "")),
					"",
					lock,
					_revision_being_replaced(collision)
				)
			},
			{
				"text": "IMPORT AS COPY",
				"accent": UITheme.CYAN,
				"on_press": _import_journey_as_copy.bind(fhj_abs, manifest)
			},
			{"text": "SKIP", "accent": UITheme.PURPLE_MID},
		]
	)


# Import-as-copy: a fresh folder + a new JourneyId so the copy is independent of the original. Broken
# out as a method (rather than an inline lambda) so it stays parser- and formatter-safe inside the
# button dict — a multi-line lambda there previously tripped the formatter and corrupted the file.
func _import_journey_as_copy(fhj_abs: String, manifest: Dictionary) -> void:
	_run_install(
		fhj_abs,
		_unique_folder_name(str(manifest.get("name", "journey")) + " copy"),
		JourneyData.new_journey_id(),
		str(manifest.get("pack", "full")) == "scripts"
	)


# `replaced_revision` is the revision of the installed copy this install replaces, or NOT_A_REPLACE for
# a journey that is new to the catalogue (a first import, or a copy). It decides what becomes of the
# player's saved run and high scores.
func _run_install(
	fhj_abs: String,
	folder_name: String,
	new_id: String,
	lock: bool = false,
	replaced_revision: int = NOT_A_REPLACE
) -> void:
	var progress: Dictionary = _show_progress_overlay("Importing journey…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await JourneyPackager.install(
		fhj_abs,
		folder_name,
		new_id,
		func(frac: float) -> void: bar.value = frac * 100.0,
		Callable(),
		lock
	)
	(progress["overlay"] as Node).queue_free()
	if bool(result.get("ok", false)):
		var progress_note: String = _settle_progress_after_install(folder_name, replaced_revision)
		_scan_journeys()
		_sort_and_populate()
		_show_message(
			"Journey Imported",
			(
				"Added to your catalogue."
				+ _video_still_to_come(
					int(result.get("videos_missing", 0)), int(result.get("videos_kept", 0))
				)
				+ progress_note
			)
		)
	else:
		_show_message("Import Failed", str(result.get("error", "Unknown error.")))


# What an install of a scripts pack adds about its scene videos: none when it has them all. When the copy
# it replaced had some of them, those were kept and only the rest are missing.
func _video_still_to_come(videos_missing: int, videos_kept: int) -> String:
	if videos_missing <= 0:
		return ""
	if videos_kept <= 0:
		return "\n\nImport its video pack to add the videos."
	return (
		"\n\nThe videos you had are kept. %d video file(s) are new in this revision: import its video pack to add them."
		% videos_missing
	)


# What the "Already Installed" question adds when overwriting could lose something of the player's own.
func _overwrite_caution(installed_journey: Dictionary) -> String:
	if str(installed_journey.get("origin", "")) == JourneyUpdate.ORIGIN_UNKNOWN:
		return "\n\n⚠ If you made this journey yourself, overwriting replaces your own work with the package's."
	if bool((installed_journey.get("installed", {}) as Dictionary).get("Edited", false)):
		return "\n\n⚠ You edited this copy in the builder. Overwriting loses those edits."
	return ""


# ── Update packages ───────────────────────────────────────────────────────────


# Imports an update: finds the installed copy it applies to, shows what it will do, and applies it.
func _import_update(fhj_abs: String, manifest: Dictionary) -> void:
	# Whose each copy is may have changed since the catalogue was scanned (an export in between).
	var journey_id: String = str(manifest.get("journey_id", ""))
	for entry: Variant in _journeys:
		if not (entry is Dictionary):
			continue
		var journey: Dictionary = entry
		var installed_record: Dictionary = journey.get("installed", {})
		if (
			str(journey.get("journey_id", "")) == journey_id
			or str(installed_record.get("JourneyId", "")) == journey_id
		):
			_read_standing_from_disk(journey)
	var found: Dictionary = JourneyUpdate.find_target(_journeys, manifest)
	if not bool(found["ok"]):
		_show_message(
			"Update Not Applied", JourneyUpdate.refusal_message(str(found["refused"]), manifest)
		)
		return
	var target: Dictionary = found["journey"]
	var release: Dictionary = target.get("release", {})
	var body: String = (
		"%s\nby %s\n\nAn update for the copy you have.\nYou have %s. This is %s."
		% [
			str(target.get("title", manifest.get("name", "Untitled"))),
			str(manifest.get("author", "Unknown")),
			JourneyRelease.describe(int(release.get("revision", 0)), str(release.get("label", ""))),
			JourneyRelease.describe(
				int(manifest.get("revision", 0)), str(manifest.get("revision_label", ""))
			),
		]
	)
	var note: String = str(manifest.get("revision_note", ""))
	if note != "":
		body += "\nWhat changed: %s" % note
	var need: String = str(manifest.get("min_version", ""))
	if need != "" and not UpdateService.app_meets(need):
		body += (
			"\n\n⚠ Made for FHJ v%s or newer (you're on v%s). It may not open or play correctly."
			% [need, UpdateService.current_version()]
		)
	if JourneyRelease.author_reset_applies(
		_revision_being_replaced(target),
		int(manifest.get("reset_revision", JourneyRelease.NO_REVISION))
	):
		body += "\n\n⚠ The author resets saved runs and high scores with this revision."
	_themed_modal(
		"Update Journey",
		body,
		[
			{
				"text": "UPDATE",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _run_update_install.bind(fhj_abs, target)
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _run_update_install(fhj_abs: String, target: Dictionary) -> void:
	var folder_name: String = str(target.get("folder_name", ""))
	var replaced_revision: int = _revision_being_replaced(target)
	var progress: Dictionary = _show_progress_overlay("Updating journey…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await JourneyPackager.install_update(
		fhj_abs, folder_name, func(frac: float) -> void: bar.value = frac * 100.0
	)
	(progress["overlay"] as Node).queue_free()
	if not bool(result.get("ok", false)):
		_show_message("Update Failed", str(result.get("error", "Unknown error.")))
		return
	var progress_note: String = _settle_progress_after_install(folder_name, replaced_revision)
	_scan_journeys()
	_sort_and_populate()
	var videos_missing: int = int(result.get("videos_missing", 0))
	var video_note: String = (
		(
			"\n\n%d scene video file(s) changed with this revision. Import its video update to get them."
			% videos_missing
		)
		if videos_missing > 0
		else ""
	)
	_show_message("Journey Updated", "The update was applied." + video_note + progress_note)


# The revision of an installed journey that is about to be replaced.
func _revision_being_replaced(installed_journey: Dictionary) -> int:
	var release: Dictionary = installed_journey.get("release", {})
	return int(release.get("revision", JourneyRelease.NO_REVISION))


# Keeps or clears the saved run and high scores stored under `folder_name` now that a journey has been
# installed there, and returns the line that tells the player (blank when there was nothing to tell).
# A replace keeps what still fits the new revision (JourneyRelease.progress_after_replace). Anything else
# clears the folder name's progress: it could only belong to a journey that is no longer there.
func _settle_progress_after_install(folder_name: String, replaced_revision: int) -> String:
	if replaced_revision == NOT_A_REPLACE:
		JourneySaveService.delete_save(folder_name)
		ScoreboardService.clear(folder_name)
		return ""
	var had_save: bool = JourneySaveService.has_save(folder_name)
	var had_scores: bool = ScoreboardService.has_runs(folder_name)
	var installed: Dictionary = JourneyScanner._read_raw_json(
		SettingsService.get_journeys_dir() + "/" + folder_name
	)
	var saved_node: String = (
		str(JourneySaveService.read_save(folder_name).get("current_node", "")) if had_save else ""
	)
	var outcome: Dictionary = JourneyRelease.progress_after_replace(
		replaced_revision,
		JourneyRelease.revision_in(installed),
		JourneyRelease.reset_revision_in(installed),
		saved_node,
		JourneyRelease.node_ids_in(installed)
	)
	if not bool(outcome["keep_save"]):
		JourneySaveService.delete_save(folder_name)
	if not bool(outcome["keep_scores"]):
		ScoreboardService.clear(folder_name)
	if not had_save and not had_scores:
		return ""  # the player had no progress in this journey, so there is nothing to report
	return "\n\n" + JourneyRelease.progress_message(str(outcome["reason"]))


# A journeys-folder name that doesn't collide with an existing folder (appends " 2", " 3", … before
# re-slugging). Used for a fresh import and for import-as-copy.
func _unique_folder_name(base_name: String) -> String:
	var root: String = SettingsService.get_journeys_dir()
	var candidate: String = JourneyData.sanitize_folder_name(base_name)
	if candidate == "":
		candidate = "journey"
	var n: int = 2
	while DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(root + "/" + candidate)):
		candidate = JourneyData.sanitize_folder_name(base_name + " " + str(n))
		if candidate == "":
			candidate = "journey_" + str(n)
		n += 1
	return candidate


# ── Old renditions still installed ────────────────────────────────────────────────────────


# An installed rendition (across every base's grouped list) with this JourneyId, or {}.
func _find_installed_rendition(journey_id: String) -> Dictionary:
	if journey_id == "":
		return {}
	for j: Dictionary in _journeys:
		for r: Variant in j.get("renditions", []):
			if r is Dictionary and str((r as Dictionary).get("journey_id", "")) == journey_id:
				return r
	return {}


# A video pack carries no journey.json — it fills in the footage its scripts pack left out, for ONE
# specific journey. Match strictly on the pack's JourneyId (its "script portion"); it's never offered to
# an unrelated journey. Not installed → tell the user to import the scripts pack first; already complete
# → say so; missing its video → confirm the merge. (A re-imported COPY has a fresh id, so it isn't a
# match — the video belongs to the original id. Overwrite instead of copy if you want the video there.)
func _import_video_pack(fhj_abs: String, manifest: Dictionary) -> void:
	var id: String = str(manifest.get("journey_id", ""))
	# An installed split copy of the journey comes first, even one imported as a copy (which has an id
	# of its own): it is what a video pack is for.
	var target: Dictionary = _split_copy_waiting_for_video(id)
	if target.is_empty():
		target = _installed_copy_of(id)
		# The author's own journey has its video already. A pack of another revision would only add
		# files nothing refers to, and those would then travel in the next export.
		if str(target.get("origin", "")) == JourneyUpdate.ORIGIN_MASTER:
			_show_message(
				"This Is Your Own Journey",
				(
					'"%s" was made on this computer and has its own video. A video pack is only added to a copy installed from a scripts pack.'
					% str(target.get("title", ""))
				)
			)
			return
	if target.is_empty():
		# A rendition's own video pack matches the installed rendition (its id lives under a base's renditions,
		# not in _journeys). Give it a "title" for the merge dialogs, which are written for base journeys.
		var rend: Dictionary = _find_installed_rendition(id)
		if not rend.is_empty():
			target = rend.duplicate()
			if not target.has("title"):
				target["title"] = str(target.get("name", "rendition"))
	if target.is_empty():
		_show_message(
			"No Matching Journey",
			"This video pack belongs to a journey that isn't installed. Import its scripts pack first, then add this video pack."
		)
		return
	var provides: Array = JourneyPackager.pack_file_names(fhj_abs)
	if provides.is_empty():
		_show_message("Import Failed", "This video pack is empty or couldn't be read.")
		return
	if not _journey_missing_any(target, provides):
		_show_message(
			"Already Complete", '"%s" already has its video.' % str(target.get("title", ""))
		)
		return
	_confirm_video_merge(fhj_abs, target)


# The catalogue's copy of journey `journey_id` that was installed from a scripts pack and so lists the
# scene videos it needs, or {} when there is none. Found by the id its installed record remembers, which
# is the package's own even for a copy.
func _split_copy_waiting_for_video(journey_id: String) -> Dictionary:
	if journey_id == "":
		return {}
	for entry: Variant in _journeys:
		if not (entry is Dictionary):
			continue
		var journey: Dictionary = entry
		var installed_record: Dictionary = journey.get("installed", {})
		if (
			str(journey.get("origin", "")) == JourneyUpdate.ORIGIN_INSTALLED
			and str(installed_record.get("JourneyId", "")) == journey_id
			and not (installed_record.get("VideoFiles", []) as Array).is_empty()
		):
			return journey
	return {}


# True when `journey`'s folder is missing any of `provides` (rel paths) on disk — i.e. it's waiting for
# a video pack to fill those slots.
func _journey_missing_any(journey: Dictionary, provides: Array) -> bool:
	var folder_abs: String = ProjectSettings.globalize_path(str(journey.get("folder", "")))
	for rel: String in provides:
		if not FileAccess.file_exists(folder_abs.path_join(rel)):
			return true
	return false


func _confirm_video_merge(fhj_abs: String, target: Dictionary) -> void:
	_themed_modal(
		"Add Video to Journey",
		(
			'Add the video for "%s"?\n\nIt fills in the footage its scripts pack left out.'
			% str(target.get("title", ""))
		),
		[
			{
				"text": "ADD VIDEO",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _run_video_merge.bind(fhj_abs, target)
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _run_video_merge(fhj_abs: String, target: Dictionary) -> void:
	var progress: Dictionary = _show_progress_overlay("Adding video…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await JourneyPackager.merge_video(
		fhj_abs, str(target.get("folder", "")), func(frac: float) -> void: bar.value = frac * 100.0
	)
	(progress["overlay"] as Node).queue_free()
	if not bool(result.get("ok", false)):
		_show_message("Import Failed", str(result.get("error", "Unknown error.")))
		return
	# Additive (video only), so structure is unchanged — no save/scoreboard invalidation needed.
	_scan_journeys()
	_sort_and_populate()
	var title: String = str(target.get("title", ""))
	if not bool(result.get("by_content", false)):
		_show_message("Video Added", 'The video for "%s" is now installed.' % title)
		return
	var placed: int = int(result.get("placed", 0))
	var lacking: int = int(result.get("lacking", 0))
	if placed == 0 and lacking == 0:
		_show_message("Already Complete", '"%s" already has its video.' % title)
	elif placed == 0:
		_show_message(
			"No Video Added",
			(
				'This video pack has none of the %d video file(s) "%s" is missing. It may be for an older revision; get the video pack or video update for the revision you have.'
				% [lacking, title]
			)
		)
	elif lacking > 0:
		_show_message(
			"Video Added",
			(
				'%d video file(s) were added to "%s". %d are still missing: this revision changed them, so import its video update too.'
				% [placed, title, lacking]
			)
		)
	else:
		_show_message("Video Added", 'The video for "%s" is now installed.' % title)


# ---------------------------------------------------------------------------
# Journey scanning
# ---------------------------------------------------------------------------


# Scanning + journey.json parsing lives in JourneyScanner (RefCounted helper).
func _scan_journeys() -> void:
	_journeys = JourneyScanner.scan_all(SettingsService.get_journeys_dir())
	# Deferred: the first scan runs before this screen is ready to show a message.
	_tell_of_broken_seals.call_deferred()


# ---------------------------------------------------------------------------
# Grid population
# ---------------------------------------------------------------------------


func _sort_and_populate() -> void:
	_set_active_sort()
	# One card per series (a journey and the sequels that continue it). A series is shown when any of its
	# parts matches the search and filters, and its page then opens on the first part that matched. The
	# sort goes by each series' first part's name, and by the length and actions its card shows: those of
	# the longest way through its parts.
	_series = JourneySeries.series_of(_journeys)
	var filtered: Array = []  # [{series, open_at}], and {draft} for a draft's card
	for series: Dictionary in _series:
		var parts: Array = series["parts"]
		for index: int in parts.size():
			if _passes_filter(parts[index]):
				filtered.append({"series": series, "open_at": index})
				break
	# Drafts with a card of their own: of a journey never saved, or of one no longer installed. They
	# sort by name among the journeys, and come last under the other sorts, having no length or actions.
	var draft_cards: Array = _draft_cards()
	_draft_card_count = draft_cards.size()
	var draft_entries: Array = []
	for draft: Dictionary in draft_cards:
		if _passes_filter(_draft_as_a_journey(draft)):
			draft_entries.append({"draft": draft})
	draft_entries.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return _title_of_entry(a).naturalnocasecmp_to(_title_of_entry(b)) < 0
	)
	var asc: bool = _sort_asc
	match _sort_field:
		"name":
			filtered.append_array(draft_entries)
			draft_entries = []
			filtered.sort_custom(
				func(a: Dictionary, b: Dictionary) -> bool:
					var cmp: int = _title_of_entry(a).naturalnocasecmp_to(_title_of_entry(b))
					return cmp < 0 if asc else cmp > 0
			)
		"duration":
			filtered.sort_custom(
				func(a: Dictionary, b: Dictionary) -> bool:
					var va: int = _longest_route_of(a)["length_ms"]
					var vb: int = _longest_route_of(b)["length_ms"]
					return va < vb if asc else va > vb
			)
		"actions":
			filtered.sort_custom(
				func(a: Dictionary, b: Dictionary) -> bool:
					var va: int = _longest_route_of(a)["actions"]
					var vb: int = _longest_route_of(b)["actions"]
					return va < vb if asc else va > vb
			)
	filtered.append_array(draft_entries)
	_populate_grid(filtered)


# The first part of the series a grid entry ({series, open_at}) stands for.
func _root_of(entry: Dictionary) -> Dictionary:
	return (entry["series"] as Dictionary)["root"]


# What a grid entry is called: its series' first part's title, or its draft's name.
func _title_of_entry(entry: Dictionary) -> String:
	if entry.has("draft"):
		return _name_of_draft(entry["draft"])
	return str(_root_of(entry)["title"])


# The totals of the longest way through the series a grid entry stands for: {rounds, length_ms, actions}.
func _longest_route_of(entry: Dictionary) -> Dictionary:
	return (entry["series"] as Dictionary)["longest_route"]


# Returns true when journey `j` matches the current search text, difficulty
# filter, and tag filter.
func _passes_filter(j: Dictionary) -> bool:
	if _search_text != "":
		var title: String = (j.get("title", "") as String).to_lower()
		if not title.contains(_search_text.to_lower()):
			return false
	if _diff_filter_idx > 0:
		var required: String = JourneyData.DIFFICULTIES[_diff_filter_idx - 1]
		if j.get("difficulty", "") != required:
			return false
	if _tag_filter_idx > 0:
		var tags_all: Array = TagRegistry.all()
		if _tag_filter_idx - 1 < tags_all.size():
			var required_tag: String = tags_all[_tag_filter_idx - 1]["id"]
			if required_tag not in (j.get("tags", []) as Array):
				return false
	return true


# `entries` are the cards to show, [{series, open_at}] (_sort_and_populate).
func _populate_grid(entries: Array) -> void:
	for child in _grid.get_children():
		child.queue_free()
	# A filter that matched nothing, as opposed to a catalogue that is simply empty: they get different
	# messages, and the empty one also keeps the link card below (see _show_empty_state).
	var filtering: bool = entries.size() != _series.size() + _draft_card_count
	_show_empty_state(entries.is_empty(), filtering)

	# Header count — the journeys' cards in the catalogue (a series is one, however many parts it has),
	# or "shown OF total" while filtering; then the drafts, which are not journeys yet.
	if _count_label != null:
		var total: int = _series.size()
		var shown: int = (
			entries.filter(func(entry: Dictionary) -> bool: return not entry.has("draft")).size()
		)
		var count_text: String = (
			(tr("%d JOURNEY") % total if total == 1 else tr("%d JOURNEYS") % total)
			if shown == total
			else tr("%d OF %d") % [shown, total]
		)
		if _draft_card_count > 0:
			count_text += (
				"  ·  "
				+ (
					tr("%d DRAFT") % _draft_card_count
					if _draft_card_count == 1
					else tr("%d DRAFTS") % _draft_card_count
				)
			)
		_count_label.text = count_text

	var with_a_draft: Dictionary = JourneyDraft.folders_with_a_draft(_drafts())
	var idx: int = 0
	for entry: Dictionary in entries:
		var card: PanelContainer = JourneyCardScene.instantiate()
		_grid.add_child(card)
		if entry.has("draft"):
			var draft: Dictionary = entry["draft"]
			card.setup_draft(
				draft, str(_draft_as_a_journey(draft)["difficulty"]), _cover_of_draft(draft)
			)
			card.selected.connect(_show_draft_page.bind(draft))
			card.animate_in(min(idx, 16) * 0.022)
			idx += 1
			continue
		var series: Dictionary = entry["series"]
		# The card is the first part's; when another part is what matched, it says which.
		var matched: int = int(entry["open_at"])
		var match_note: String = JourneySeries.match_note(series, matched)
		var has_draft: bool = (series["parts"] as Array).any(
			func(part: Dictionary) -> bool:
				return with_a_draft.has(str(part.get("folder_name", "")))
		)
		card.setup(
			series["root"],
			(series["parts"] as Array).size(),
			series["longest_route"],
			match_note,
			has_draft
		)
		if match_note != "":
			card.tooltip_text = (
				tr("Matches %s")
				% JourneySeries.tab_label(
					int((series["depths"] as Array)[matched]),
					str(((series["parts"] as Array)[matched] as Dictionary).get("title", "")),
					JourneySeries.MARK_NONE
				)
			)
		card.selected.connect(_on_series_selected.bind(series, int(entry["open_at"])))
		# Staggered fade/scale-in so the catalogue builds in. The per-card delay
		# is capped so a large catalogue still finishes quickly.
		card.animate_in(min(idx, 16) * 0.022)
		idx += 1

	# The last slot in the grid leads to where more journeys live. Hidden while filtering: it matches no
	# filter, so leaving it would make "0 OF 12" show a card.
	if not filtering:
		var link: PanelContainer = JourneyCardScene.instantiate()
		_grid.add_child(link)
		link.setup_link("Get More Journeys", "COMMUNITY FORUM", "+", UITheme.CYAN)
		link.selected.connect(_confirm_open_forum)
		link.animate_in(min(idx, 16) * 0.022)


# The message over an empty grid. A filter that matched nothing only needs saying so. A library with no
# journeys at all is a new player's first look at the app, so it names the ways forward, using the
# buttons' on-screen names. That case keeps the "Get More Journeys" card in the grid's first slot, so the
# text is moved down below the card instead of being centred over it.
func _show_empty_state(nothing_shown: bool, filtering: bool) -> void:
	_empty_lbl.visible = nothing_shown
	if not nothing_shown:
		return
	if filtering:
		_empty_lbl.text = "No journeys match your filter."
		_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_empty_lbl.offset_top = GRID_TOP
		return
	_empty_lbl.text = (
		"No journeys yet.\n\n"
		+ "Press ⬇ IMPORT to add a .fhj file, open Get More Journeys above to find more on the"
		+ " forum, or go < BACK and choose BUILD JOURNEY to make your own."
	)
	_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_empty_lbl.offset_top = (
		GRID_TOP + HOVER_MARGIN + JourneyCardScript.CARD_MIN_HEIGHT + EMPTY_LIBRARY_TEXT_GAP
	)


# Leaving the app for the browser is worth asking about first: the player may be somewhere they would
# rather a forum did not open, and the card sits one slot away from the journeys they meant to click.
func _confirm_open_forum() -> void:
	UISound.journey()
	_themed_modal(
		"Open the Forum?",
		(
			"This opens your browser at the community journey board, where new journeys are posted:\n\n%s"
			% AppLinks.FORUM_URL
		),
		[
			{"text": "OPEN FORUM", "accent": UITheme.CYAN, "on_press": _open_forum},
			{"text": "STAY HERE", "accent": UITheme.PURPLE_MID},
		]
	)


func _open_forum() -> void:
	OS.shell_open(AppLinks.FORUM_URL)


# Opens the page of the journey the main menu asked for (journey_to_open), if it is in the catalogue.
func _open_the_asked_journey() -> void:
	var asked_folder: String = journey_to_open
	journey_to_open = ""
	if asked_folder == "":
		return
	for series: Dictionary in _series:
		var parts: Array = series.get("parts", [])
		for index: int in parts.size():
			if str((parts[index] as Dictionary).get("folder", "")) == asked_folder:
				_on_series_selected(series, index)
				return


# Opens a series' page on its part `open_at`.
func _on_series_selected(series: Dictionary, open_at: int) -> void:
	UISound.journey()
	_current_series = series
	_current_journey = (series["parts"] as Array)[open_at]
	_populate_modal(_current_journey)
	_refresh_series_tabs(open_at)
	# The search box (or a button) would otherwise keep the keyboard, and ← / → would never reach the
	# tabs.
	get_viewport().gui_release_focus()
	_open_modal()


# Shows a tab for each part of the open series, `selected` the one shown, or none for a series of one.
# Each tab says whether the player has finished that part or can continue into it now. The finished runs
# are looked up here, once for each time the tabs are shown, not on every step between them.
func _refresh_series_tabs(selected: int) -> void:
	var parts: Array = _current_series.get("parts", [])
	if parts.size() <= 1:
		_part_tabs.visible = false
		_part_tabs.set_parts([], 0)
		return
	var finished_runs: Dictionary = {}
	var title_of_id: Dictionary = {}
	for part: Dictionary in parts:
		var id: String = str(part.get("journey_id", ""))
		if id == "":
			continue  # nothing continues a journey with no id, and it keeps no finished run
		title_of_id[id] = str(part.get("title", ""))
		# Read, not only found: the check ▶ CONTINUE FROM makes, so the mark never promises what the
		# button then doesn't offer (a record this version can't read, or an ending not continued from).
		var finished_run: Dictionary = JourneySaveService.read_carryover(id)
		if not finished_run.is_empty():
			finished_runs[id] = finished_run
	# The first part may continue a journey that isn't installed any more, whose finished run is kept.
	var missing_earlier: String = str((_root_link_of(parts)).get("id", ""))
	if missing_earlier != "" and not title_of_id.has(missing_earlier):
		var missing_run: Dictionary = JourneySaveService.read_carryover(missing_earlier)
		if not missing_run.is_empty():
			finished_runs[missing_earlier] = missing_run
	var marks: Array = JourneySeries.part_marks(parts, finished_runs)
	var depths: Array = _current_series["depths"]
	var tabs: Array = []
	for index: int in parts.size():
		var part: Dictionary = parts[index]
		var title: String = str(part.get("title", ""))
		var link: Dictionary = part.get("sequel_link", {})
		# The earlier part's title; the name the link recorded when that part isn't installed.
		var earlier_title: String = str(
			title_of_id.get(str(link.get("id", "")), link.get("name", ""))
		)
		(
			tabs
			. append(
				{
					"label": JourneySeries.tab_label(int(depths[index]), title, str(marks[index])),
					"tooltip": JourneySeries.tab_tooltip(title, str(marks[index]), earlier_title),
				}
			)
		)
	_part_tabs.set_parts(tabs, selected)
	_part_tabs.visible = true


# The link of a series' first part: {} for a Part 1, which continues nothing.
func _root_link_of(parts: Array) -> Dictionary:
	if parts.is_empty() or not (parts[0] is Dictionary):
		return {}
	return (parts[0] as Dictionary).get("sequel_link", {})


# One of the series' tabs, dressed like the page's buttons: the selected one in the colour of the page's
# main button, the others in that of its lesser ones. The selected tab is held down, which fills it in.
func _dress_part_tab(tab: Button, is_selected: bool) -> void:
	if is_selected:
		_style_page_button(tab, UITheme.PURPLE_BRIGHT, _page_look.accent)
	else:
		_style_page_button(tab, UITheme.PURPLE_MID, _page_look.second)


# Another tab was picked: the page shows that part.
func _on_series_part_picked(index: int) -> void:
	var parts: Array = _current_series.get("parts", [])
	if index < 0 or index >= parts.size() or is_same(parts[index], _current_journey):
		return
	UISound.journey()
	_current_journey = parts[index]
	_populate_modal(_current_journey)


# Fades the journey's page in over the list, on its ROUNDS tab.
func _open_modal() -> void:
	_show_page_tab(PAGE_TAB_ROUNDS)
	_modal.visible = true
	_modal.modulate.a = 0.0
	create_tween().tween_property(_modal, "modulate:a", 1.0, PAGE_FADE_IN_SECS)


# Fades the page out, then hides it.
func _close_modal() -> void:
	if not _modal.visible:
		return
	var fade: Tween = create_tween()
	fade.tween_property(_modal, "modulate:a", 0.0, PAGE_FADE_OUT_SECS)
	await fade.finished
	_modal.visible = false
	_modal.modulate.a = 1.0


# ---------------------------------------------------------------------------
# Detail modal
# ---------------------------------------------------------------------------


func _populate_modal(journey: Dictionary) -> void:
	_dress_page()
	_part_tabs.restyle()  # the tabs follow the style of the part shown, like the page's buttons
	_modal_title.text = journey.get("title", "Unknown")
	_modal_author.text = _author_and_revision_line(journey)

	var diff: String = journey.get("difficulty", "Unknown")
	_modal_diff.text = "◆  " + diff.to_upper()

	# Tag chips — rebuilt each time the modal opens (named so the prior row,
	# if any, can be removed first).
	var old_tag_row: Node = _details_col.get_node_or_null("ModalTagRow")
	if old_tag_row:
		old_tag_row.free()
	var tag_ids: Array = journey.get("tags", [])
	if not tag_ids.is_empty():
		var tag_row: HFlowContainer = HFlowContainer.new()
		tag_row.name = "ModalTagRow"
		tag_row.add_theme_constant_override("h_separation", 6)
		tag_row.add_theme_constant_override("v_separation", 6)
		for id: String in tag_ids:
			tag_row.add_child(
				UITheme.make_tag_chip(TagRegistry.label_of(id), TagRegistry.color_of(id))
			)
		_details_col.add_child(tag_row)
		_details_col.move_child(tag_row, _part_tabs.get_index() + 1)

	_set_modal_desc(str(journey.get("description", "")))

	_show_cover_of(journey)

	# Stats and the round, fork and shop list.
	_update_node_view(journey)

	# Old renditions still installed for this journey, each to convert or delete.
	_refresh_old_renditions_notice(journey)
	# The journey this one continues, when it is not installed. Built after the notice so it sits
	# directly under the description, above it.
	_refresh_earlier_part_note(journey)
	# ▶ CONTINUE FROM, when this journey is a sequel and the earlier one has been finished.
	_refresh_continue_button()

	_refresh_edit_lock()

	# Resume vs Play UI. When a save exists for this journey, surface a Resume
	# button as the primary action and recolour Play to make it clear it'll
	# start a fresh run (overwriting the save). When no save exists, the
	# button row is the original Play / Edit / Delete trio.
	_refresh_resume_button(journey)

	# Local scoreboard — ranked past runs for this journey.
	_populate_scoreboard(journey)


const SCORE_MONTHS: Array = [
	"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
]


# Builds the HIGH SCORES panel when it is first needed: a card at the foot of the page's details, shown
# under its tab.
func _ensure_scoreboard_panel() -> void:
	if _scoreboard_panel != null:
		return
	_scoreboard_panel = PanelContainer.new()
	_scoreboard_panel.name = "ScoreboardPanel"
	_scoreboard_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scoreboard_panel.visible = _page_tab_shown == PAGE_TAB_SCORES
	_scoreboard_panel.draw.connect(_draw_over_page_panel.bind(_scoreboard_panel))
	_dress_scoreboard_panel()

	_scoreboard_content = VBoxContainer.new()
	_scoreboard_content.add_theme_constant_override("separation", 6)
	_scoreboard_content.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_scoreboard_panel.add_child(_scoreboard_content)

	_details_col.add_child(_scoreboard_panel)


# The scoreboard's panel in the app's own look.
func _plain_scoreboard_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = UITheme.panel_box()
	box.content_margin_left = SCOREBOARD_PAD_X
	box.content_margin_right = SCOREBOARD_PAD_X
	box.content_margin_top = SCOREBOARD_PAD_Y
	box.content_margin_bottom = SCOREBOARD_PAD_Y
	return box


# Rebuilds the HIGH SCORES panel from the journey's recorded runs
# (ranked by score). Called each modal open and after the player clears the board.
func _populate_scoreboard(journey: Dictionary) -> void:
	_ensure_scoreboard_panel()
	for child in _scoreboard_content.get_children():
		child.queue_free()

	var folder: String = journey.get("folder_name", "")
	var runs: Array = ScoreboardService.read_runs(folder)

	# The tab above names the panel. With runs to clear, a row of its own holds CLEAR at the right.
	var hdr: HBoxContainer = HBoxContainer.new()
	hdr.alignment = BoxContainer.ALIGNMENT_END
	hdr.visible = not runs.is_empty()
	if not runs.is_empty():
		var clear_btn: Button = Button.new()
		clear_btn.text = "CLEAR"
		clear_btn.focus_mode = Control.FOCUS_NONE
		clear_btn.add_theme_font_size_override("font_size", 10)
		clear_btn.add_theme_color_override("font_color", _page_look.meaning_words(UITheme.DANGER))
		clear_btn.flat = true
		clear_btn.pressed.connect(_on_clear_scores_pressed)
		hdr.add_child(clear_btn)
	_scoreboard_content.add_child(hdr)

	var hdr_line: HSeparator = HSeparator.new()
	hdr_line.visible = not runs.is_empty()
	_scoreboard_content.add_child(hdr_line)

	if runs.is_empty():
		var empty: Label = Label.new()
		empty.text = "No runs yet — play it!"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", _page_look.quiet_words(UITheme.PURPLE_TEXT))
		empty.add_theme_font_size_override("font_size", 14)
		_scoreboard_content.add_child(empty)
	else:
		for i in runs.size():
			_scoreboard_content.add_child(_make_score_row(i + 1, runs[i]))


# One ranked run row: rank · score · outcome badge · date.
func _make_score_row(rank: int, run: Dictionary) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var rank_lbl: Label = Label.new()
	rank_lbl.text = "%d." % rank
	rank_lbl.custom_minimum_size = Vector2(22, 0)
	rank_lbl.add_theme_color_override("font_color", _page_look.quiet_words(UITheme.TEXT_HINT))
	rank_lbl.add_theme_font_size_override("font_size", 12)
	row.add_child(rank_lbl)

	var score_lbl: Label = Label.new()
	score_lbl.text = _format_score(int(run.get("score", 0)))
	score_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_lbl.add_theme_color_override("font_color", _page_look.text)
	score_lbl.add_theme_font_size_override("font_size", 12)
	row.add_child(score_lbl)

	var outcome_lbl: Label = Label.new()
	if bool(run.get("completed", false)):
		outcome_lbl.text = "✓ COMPLETE"
		outcome_lbl.add_theme_color_override(
			"font_color", _page_look.meaning_words(UITheme.SUCCESS)
		)
	else:
		outcome_lbl.text = (
			tr("✗ ROUND %d/%d") % [int(run.get("rounds_done", 0)), int(run.get("rounds_total", 0))]
		)
		outcome_lbl.add_theme_color_override(
			"font_color", _page_look.meaning_words(UITheme.ERROR_SOFT)
		)
		# Recorded when a run is left for the menu, or ended early with the journey's finish button.
		_explain_score_mark(
			outcome_lbl,
			(
				tr(
					"This run did not reach the end of the journey. It stopped at round %d of %d: left for the menu, or ended early."
				)
				% [int(run.get("rounds_done", 0)), int(run.get("rounds_total", 0))]
			)
		)
	outcome_lbl.add_theme_font_size_override("font_size", 11)
	row.add_child(outcome_lbl)

	# A run that began with a score carried over from the earlier journey does not compare with one
	# that began at nothing.
	if bool(run.get("continued", false)):
		var continued_lbl: Label = Label.new()
		continued_lbl.text = "CONTINUED"
		continued_lbl.add_theme_color_override(
			"font_color", _page_look.quiet_words(UITheme.TEXT_HINT)
		)
		continued_lbl.add_theme_font_size_override("font_size", 11)
		_explain_score_mark(
			continued_lbl,
			"Continued from the earlier journey: this run began with what a finished run of that journey carried over, so it does not compare with a run started fresh."
		)
		row.add_child(continued_lbl)

	if bool(run.get("assisted", false)):
		var assisted_lbl: Label = Label.new()
		assisted_lbl.text = "ASSISTED"
		assisted_lbl.add_theme_color_override(
			"font_color", _page_look.quiet_words(UITheme.TEXT_HINT)
		)
		assisted_lbl.add_theme_font_size_override("font_size", 11)
		_explain_score_mark(
			assisted_lbl,
			"A mini-game in this run was played with MINI-GAME ASSIST on (OPTIONS → ACCESSIBILITY), which gives more time on anything timed."
		)
		row.add_child(assisted_lbl)

	# Rounds played again after a device dropped: a second go at what the round asked.
	var restarted: String = ScoreboardService.restarted_mark(int(run.get("restarts", 0)))
	if restarted != "":
		var restarted_lbl: Label = Label.new()
		restarted_lbl.text = restarted
		restarted_lbl.add_theme_color_override(
			"font_color", _page_look.quiet_words(UITheme.TEXT_HINT)
		)
		restarted_lbl.add_theme_font_size_override("font_size", 11)
		_explain_score_mark(
			restarted_lbl,
			"Rounds of this run were played again from their start with RESTART ROUND, which is offered when the stroker drops. The number is how many restarts."
		)
		row.add_child(restarted_lbl)

	# Rounds that played on with the stroker dropped.
	var strokerless: String = ScoreboardService.strokerless_mark(
		int(run.get("strokerless_rounds", 0))
	)
	if strokerless != "":
		var strokerless_lbl: Label = Label.new()
		strokerless_lbl.text = strokerless
		strokerless_lbl.add_theme_color_override(
			"font_color", _page_look.quiet_words(UITheme.TEXT_HINT)
		)
		strokerless_lbl.add_theme_font_size_override("font_size", 11)
		_explain_score_mark(
			strokerless_lbl,
			"Rounds of this run played on while the stroker was disconnected, so the device did not play them. The number is how many rounds."
		)
		row.add_child(strokerless_lbl)

	var date_lbl: Label = Label.new()
	date_lbl.text = _format_short_date(str(run.get("date", "")))
	date_lbl.custom_minimum_size = Vector2(56, 0)
	date_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	date_lbl.add_theme_color_override("font_color", _page_look.quiet_words(UITheme.TEXT_HINT))
	date_lbl.add_theme_font_size_override("font_size", 11)
	row.add_child(date_lbl)

	return row


# Gives a scoreboard mark its plain explanation on hover. A Label ignores the mouse by default, which hides
# its tooltip too; PASS shows it and still lets the wheel through to the scrolling list behind.
func _explain_score_mark(mark: Label, explanation: String) -> void:
	mark.tooltip_text = UITheme.wrap_tip(explanation)
	mark.mouse_filter = Control.MOUSE_FILTER_PASS


# Thousands-separated score, e.g. 14200 → "14,200".
func _format_score(n: int) -> String:
	var s: String = str(absi(n))
	var out: String = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	out = s + out
	return ("-" + out) if n < 0 else out


# ISO datetime ("2026-06-12T14:30:25") → "Jun 12". Falls back to the raw date
# portion if parsing fails.
func _format_short_date(iso: String) -> String:
	if iso.is_empty():
		return ""
	var dt: Dictionary = Time.get_datetime_dict_from_datetime_string(iso, false)
	var month: int = int(dt.get("month", 0))
	var day: int = int(dt.get("day", 0))
	if month >= 1 and month <= 12 and day >= 1:
		return "%s %d" % [SCORE_MONTHS[month - 1], day]
	return iso.split("T")[0]


# Confirms, then wipes the current journey's recorded runs and refreshes the
# section in place.
func _on_clear_scores_pressed() -> void:
	if _current_journey.is_empty():
		return
	var title: String = _current_journey.get("title", "this journey")
	_ask_before_a_risky_step(
		"Clear Run History",
		tr('Clear all recorded runs for "%s"?\n\nThis cannot be undone.') % title,
		"CLEAR",
		_clear_the_scores_of_this_journey
	)


func _clear_the_scores_of_this_journey() -> void:
	ScoreboardService.clear(_current_journey.get("folder_name", ""))
	_populate_scoreboard(_current_journey)


# Fills the stats row and the round, fork, shop and storyboard list for `journey`.
func _update_node_view(journey: Dictionary) -> void:
	var rounds: Array = journey.get("rounds", [])
	var total_rounds: int = journey.get("total_rounds", rounds.size())
	_stat_rounds.text = str(total_rounds) + tr(" ROUNDS")
	_stat_actions.text = str(journey.get("total_actions", 0)) + tr(" ACTIONS")
	var total_secs: int = (journey.get("total_length_ms", 0) as int) / 1000
	_stat_length.text = "~" + _format_duration(total_secs)  # expected runtime — an estimate
	var finish_label: String = str(journey.get("finish_label", "")).strip_edges()
	if finish_label == "":
		finish_label = JourneyData.DEFAULT_FINISH_LABEL
	_stat_finish.text = tr("💧  %s available — you can end the run early") % finish_label
	_stat_finish.visible = bool(journey.get("offers_finish", false))

	# Mystery preview: load the persistent discovered set and blur the totals until every round is seen.
	_preview_mystery = bool(journey.get("mystery_preview", false))
	_preview_discovered = {}
	if _preview_mystery:
		for nid: Variant in ScoreboardService.read_discovered(str(journey.get("folder_name", ""))):
			_preview_discovered[str(nid)] = true
	_set_node_blurred(
		_stat_length.get_parent() as Control,
		_preview_mystery and not _all_rounds_discovered(journey)
	)
	_preview_choices_not_offered = _choices_not_offered_in(journey)

	for child in _round_list.get_children():
		child.queue_free()

	var hdr: HBoxContainer = HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	_round_list.add_child(hdr)
	for col in [
		["", 36, false],
		["ROUND", -1, false],
		["DURATION", 56, true],
		["ACTIONS", 72, true],
		["COINS", 72, true]
	]:
		var lbl: Label = Label.new()
		lbl.text = col[0]
		if col[1] == -1:
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			lbl.custom_minimum_size = Vector2(col[1], 0)
		if col[2]:
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lbl.add_theme_color_override("font_color", _page_look.quiet_words(UITheme.TEXT_HINT))
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.uppercase = true
		hdr.add_child(lbl)
	var hdr_line: HSeparator = HSeparator.new()
	var hdr_style: StyleBoxFlat = StyleBoxFlat.new()
	hdr_style.bg_color = Color(UITheme.SEPARATOR.r, UITheme.SEPARATOR.g, UITheme.SEPARATOR.b, 0.3)
	hdr_line.add_theme_stylebox_override(
		"separator", JourneyDetailStyle.divider_box(_page_look, hdr_style)
	)
	_round_list.add_child(hdr_line)

	_add_seq_to_list(
		_round_list,
		rounds,
		journey.get("shops", []),
		journey.get("storyboards", []),
		journey.get("forks", []),
		0
	)
	var names_the_endings: bool = not _earlier_endings_are_a_secret(journey)
	for continued: Dictionary in journey.get("continued_starts", []):
		_add_continued_start_to_list(_round_list, continued, names_the_endings)


# Whether the endings of the journey that `journey` continues are not to be named on its page: the earlier
# journey keeps its nodes a mystery (mystery preview) and the player has not finished it yet. Not when it
# isn't installed: there is no telling what it hides.
func _earlier_endings_are_a_secret(journey: Dictionary) -> bool:
	var link: Dictionary = journey.get("sequel_link", {})
	var earlier: Dictionary = JourneySequel.earlier_part(link, _journeys)
	if earlier.is_empty() or not bool(earlier.get("mystery_preview", false)):
		return false
	return JourneySaveService.read_carryover(str(link.get("id", ""))).is_empty()


# A sequel's other place to begin (STARTS FROM): a heading naming the earlier journey's endings that lead
# there (`names_the_endings`; else only that there is one), then what a run continued from them plays,
# numbered from the top like the journey's own start.
func _add_continued_start_to_list(
	list: VBoxContainer, continued: Dictionary, names_the_endings: bool = true
) -> void:
	var endings: PackedStringArray = PackedStringArray()
	for ending: Variant in continued.get("endings", []):
		if str(ending) != "":
			endings.append(str(ending).to_upper())
	var heading: Label = Label.new()
	if not names_the_endings:
		heading.text = tr("⏭  CONTINUED FROM AN ENDING")
	elif endings.is_empty():
		heading.text = tr("⏭  CONTINUED FROM THE EARLIER JOURNEY")
	else:
		heading.text = tr("⏭  CONTINUED FROM: %s") % " / ".join(endings)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.custom_minimum_size = Vector2(120, 0)  # a wrapping Label needs a width, or grows very tall
	heading.add_theme_color_override("font_color", _page_look.accent_words(UITheme.MAGENTA))
	heading.add_theme_font_size_override("font_size", 11)
	list.add_child(_maybe_blur(heading, str(continued.get("start", ""))))
	_add_seq_to_list(
		list,
		continued.get("rounds", []),
		continued.get("shops", []),
		continued.get("storyboards", []),
		continued.get("forks", []),
		1
	)


# ── Mystery preview: per-node reveal + frosted blur ──────────────────────────


# True when the journey hides node `id` in the current preview (mystery on, player hasn't reached it yet).
func _node_hidden(id: String) -> bool:
	return _preview_mystery and id != "" and not _preview_discovered.has(id)


# The totals aggregate the rounds, so they stay hidden only until EVERY round node has been discovered.
func _all_rounds_discovered(journey: Dictionary) -> bool:
	for nid: String in journey.get("nodes", {}):
		var n: Dictionary = journey["nodes"][nid]
		if str(n.get("type", "")) == "round" and not _preview_discovered.has(nid):
			return false
	return true


func _blur_mat() -> ShaderMaterial:
	if _blur_material == null:
		_blur_material = ShaderMaterial.new()
		_blur_material.shader = preload("res://scenes/journey_select/mystery_blur.gdshader")
	return _blur_material


# Frosted-blur overlay: wraps `content` in a MarginContainer (which sizes to it) and lays an opaque blur
# ColorRect on top, so the content keeps its layout but reads as hidden. Returns the wrapper.
func _blur_wrap(content: Control) -> Control:
	var wrap: MarginContainer = MarginContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(content)
	var blur: ColorRect = ColorRect.new()
	blur.material = _blur_mat()
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(blur)
	return wrap


# A freshly-built row, blurred if its node is still hidden (rows are rebuilt each refresh, so no unwrap).
func _maybe_blur(ctrl: Control, id: String) -> Control:
	return _blur_wrap(ctrl) if _node_hidden(id) else ctrl


# Blurs (or restores) a PERSISTENT node — the stats row — by reparenting it through a blur wrap, tracked
# with a meta flag so it's idempotent across modal refreshes.
func _set_node_blurred(node: Control, blurred: bool) -> void:
	var parent: Node = node.get_parent()
	var wrapped: bool = parent is MarginContainer and parent.has_meta("_mystery_blur")
	if blurred == wrapped:
		return
	if blurred:
		var at: int = node.get_index()
		parent.remove_child(node)
		var wrap: Control = _blur_wrap(node)
		wrap.set_meta("_mystery_blur", true)
		parent.add_child(wrap)
		parent.move_child(wrap, at)
	else:
		var host: Node = parent.get_parent()
		var at: int = parent.get_index()
		parent.remove_child(node)
		host.add_child(node)
		host.move_child(node, at)
		parent.queue_free()


# The folders of a rendition and of every rendition it is built on, the nearest to the base first.
# Empty for no rendition.
func _chain_of(rendition: Dictionary) -> Array:
	if rendition.is_empty():
		return []
	var chain: Array = rendition.get("chain_folders", [])
	if not chain.is_empty():
		return chain
	var folder: String = str(rendition.get("folder", ""))
	return [folder] if folder != "" else []


# Shows `journey`'s cover on the page. A part of a series with no cover of its own shows the first
# part's, muted, so it reads as borrowed rather than as the same picture.
func _show_cover_of(journey: Dictionary) -> void:
	var cover_path: String = str(journey.get("cover_path", ""))
	var borrowed: bool = false
	var parts: Array = _current_series.get("parts", [])
	if cover_path == "" and JourneySeries.index_of(_current_series, journey) > 0:
		cover_path = str((parts[0] as Dictionary).get("cover_path", ""))
		borrowed = cover_path != ""
	_set_modal_cover(cover_path)
	_cover_img.modulate = BORROWED_COVER_TINT if borrowed else Color.WHITE


# Sets the page's cover and backdrop from a cover_path (blank / unreadable → the app's mark and glow).
func _set_modal_cover(cover_path: String) -> void:
	var img: Image = JourneyData.load_image_smart(cover_path)
	_cover_is_placeholder = img == null
	if img:
		_cover_img.texture = ImageTexture.create_from_image(img)
	else:
		_cover_img.texture = (
			load(NO_COVER_MARK_PATH) if ResourceLoader.exists(NO_COVER_MARK_PATH) else null
		)
	_cover_img.self_modulate.a = NO_COVER_MARK_ALPHA if _cover_is_placeholder else 1.0
	_page_backdrop.texture = CoverBackdrop.blurred(img) if img else null
	_fit_cover_card()
	_show_page_backdrop()


# Sets the detail-modal description, hiding the label when empty.
func _set_modal_desc(desc: String) -> void:
	_modal_desc.text = desc
	_modal_desc.visible = desc != ""


# Under the description, the journey this one continues when it is not installed, in plain words. An
# installed earlier part and the journey's sequels are parts of its series, shown as its tabs.
func _refresh_earlier_part_note(journey: Dictionary) -> void:
	if _earlier_part_note != null:
		_earlier_part_note.queue_free()
		_earlier_part_note = null
	var link: Dictionary = journey.get("sequel_link", {})
	if (
		not JourneySequel.has_link(link)
		or not JourneySequel.earlier_part(link, _journeys).is_empty()
	):
		return
	_earlier_part_note = Label.new()
	_earlier_part_note.text = tr("Continues: %s (not installed)") % str(link.get("name", ""))
	_earlier_part_note.clip_text = true
	_earlier_part_note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_style_label(_earlier_part_note, UITheme.WHITE_SOFT, 12, false)
	StylePanel.reletter(_earlier_part_note, _page_look.text, _page_look)
	_details_col.add_child(_earlier_part_note)
	_details_col.move_child(_earlier_part_note, _modal_desc.get_index() + 1)


# Reflect the lock on the EDIT button: a 🔒 label and a hover cue. Left clickable — the click explains
# why (see _show_locked_message).
func _refresh_edit_lock() -> void:
	var locked: bool = bool(_current_journey.get("locked", false))
	_edit_btn.text = "🔒 LOCKED" if locked else _edit_btn_base_text
	_edit_btn.tooltip_text = "🔒 Locked by its creator — can't be edited" if locked else ""
	# Unsaved work on this journey is kept as a draft: the button says so, and asks which to open.
	var draft_id: String = JourneyDraft.id_for_folder(str(_current_journey.get("folder_name", "")))
	if not locked and not JourneyDraft.read(draft_id).is_empty():
		_edit_btn.text = tr(_edit_btn_base_text) + tr("  ·  DRAFT")
		_edit_btn.tooltip_text = tr("This journey has a draft: unsaved work you can go on with.")


const OLD_RENDITIONS_NOTICE: String = "OldRenditionsNotice"
# More old renditions than this are listed in a box of a fixed height that scrolls.
const OLD_RENDITION_ROWS_BEFORE_SCROLLING: int = 3
const OLD_RENDITIONS_SCROLL_HEIGHT: int = 120
const OLD_RENDITIONS_NOTICE_LEAST_WIDTH: float = 320.0


# Renditions are retired: one that is still installed no longer plays. The page of its base journey
# lists each under the description, to be converted into an ordinary journey or deleted. Nothing is
# shown for a journey with none.
func _refresh_old_renditions_notice(journey: Dictionary) -> void:
	var earlier_notice: Node = _details_col.get_node_or_null(OLD_RENDITIONS_NOTICE)
	if earlier_notice != null:
		earlier_notice.free()
	var renditions: Array = journey.get("renditions", [])
	if renditions.is_empty():
		return

	var notice: VBoxContainer = VBoxContainer.new()
	notice.name = OLD_RENDITIONS_NOTICE
	notice.add_theme_constant_override("separation", 6)

	var explanation: Label = Label.new()
	explanation.text = (
		"⚠ This journey has %s from an older version of FHJ. Renditions no longer play. Convert one into an ordinary journey to keep it, or delete it."
		% _rendition_count_text(renditions)
	)
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A wrapped label that starts with no width wraps at every letter and asks for a height of hundreds
	# of lines, and the page, which is not in a container, grows to that and never shrinks back. So it
	# is given a least width, and the column's real width to start from.
	explanation.custom_minimum_size = Vector2(OLD_RENDITIONS_NOTICE_LEAST_WIDTH, 0)
	explanation.size = Vector2(maxf(_details_col.size.x, OLD_RENDITIONS_NOTICE_LEAST_WIDTH), 0)
	_style_label(explanation, UITheme.AMBER, 12, false)
	# Amber says "warning", so a journey's style keeps the colour and only makes it readable.
	StylePanel.reletter(explanation, _page_look.meaning_words(UITheme.AMBER), _page_look)
	notice.add_child(explanation)

	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for rendition: Dictionary in renditions:
		rows.add_child(_old_rendition_row(rendition))
	if renditions.size() <= OLD_RENDITION_ROWS_BEFORE_SCROLLING:
		notice.add_child(rows)
	else:
		# A long list scrolls in place, so it cannot push the round list off the page.
		var scroll: ScrollContainer = ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size = Vector2(0, OLD_RENDITIONS_SCROLL_HEIGHT)
		scroll.add_child(rows)
		notice.add_child(scroll)

	_details_col.add_child(notice)
	_details_col.move_child(notice, _modal_desc.get_index() + 1)


# One old rendition in the notice: its name, CONVERT and a delete button.
func _old_rendition_row(rendition: Dictionary) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var name_label: Label = Label.new()
	name_label.text = str(rendition.get("name", rendition.get("folder_name", "Rendition")))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.tooltip_text = name_label.text
	name_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_style_label(name_label, UITheme.WHITE_SOFT, 12, false)
	StylePanel.reletter(name_label, _page_look.text, _page_look)
	row.add_child(name_label)

	var convert_button: Button = Button.new()
	convert_button.text = "⇄  CONVERT"
	convert_button.tooltip_text = "Turn this rendition into an ordinary journey: a sequel, or a journey merged with its base. The base is not changed."
	_style_page_button(convert_button, UITheme.CYAN, _page_look.accent)
	convert_button.pressed.connect(_on_convert_pressed.bind(rendition))
	UISound.mute_button(convert_button)
	row.add_child(convert_button)

	var delete_button: Button = Button.new()
	delete_button.text = "🗑"
	delete_button.tooltip_text = "Delete this rendition"
	_style_page_button(delete_button, UITheme.MAGENTA, _page_look.second)
	delete_button.pressed.connect(_confirm_delete_rendition.bind(rendition))
	row.add_child(delete_button)
	return row


# Creates or removes the Resume button based on whether the current journey
# has a save. Idempotent — safe to call every time the modal opens.
func _refresh_resume_button(journey: Dictionary) -> void:
	var folder_name: String = journey.get("folder_name", "")
	var has_save: bool = JourneySaveService.has_save(folder_name)

	if has_save:
		if _resume_btn == null:
			_resume_btn = Button.new()
			_resume_btn.text = "▶  RESUME"
			_resume_btn.pressed.connect(_on_resume_pressed)
			var action_row: HBoxContainer = _play_btn.get_parent()
			action_row.add_child(_resume_btn)
			action_row.move_child(_resume_btn, _play_btn.get_index())
			# Resume plays start_journey at the embark point; mute its default click
			# (after add_child, which is where the global wiring hooks it).
			UISound.mute_button(_resume_btn)
		_play_btn.text = "↻  NEW RUN"
	else:
		if _resume_btn != null:
			_resume_btn.queue_free()
			_resume_btn = null
		_play_btn.text = "▶  PLAY"
	_style_run_buttons()


# Loads the save file for the current journey, restores game state into the
# autoload services, and transitions to the gameplay scene. Bypasses the
# normal StartJourney path so the saved sequence (including any fork choices
# already made) is preserved.
#
# Saves are single-use by design: the file is deleted as part of the resume
# so the player has to actively earn a new save point (reach a checkpoint
# round or use The Safe Word) before they can quit-and-resume again. This
# keeps the save model thematically consistent — checkpoints are recoveries
# you commit to, not safety nets you indefinitely fall back on.
func _on_resume_pressed() -> void:
	if _current_journey.is_empty():
		return
	if not _bypass_version_gate and not _app_supports_current():
		_warn_version_then(_on_resume_pressed)
		return
	if not _bypass_stroker_gate and _stroker_is_missing():
		_bypass_version_gate = true  # already answered: not asked again when this runs once more
		_warn_no_stroker_then(_on_resume_pressed)
		return
	if _should_offer_device_setup():
		_bypass_version_gate = true  # already answered: not asked again when this runs once more
		_offer_device_setup_then(_on_resume_pressed)
		return
	_bypass_version_gate = false
	_bypass_stroker_gate = false
	var folder_name: String = _current_journey.get("folder_name", "")
	var save_data: Dictionary = JourneySaveService.read_save(folder_name)
	if save_data.is_empty():
		# Save vanished between modal open and Resume click (deleted in another
		# window?). Fall back to a fresh start so the user isn't stuck.
		push_warning("JourneySelect: save missing or unreadable — starting fresh")
		_on_play_pressed_unguarded()
		return

	# The runtime walks the journey GRAPH (parse_graph migrates legacy journeys on the
	# fly); _current_journey stays the catalogue model for the detail panel.
	var play_journey: Dictionary = JourneyScanner.parse_graph(
		_current_journey.get("folder", ""), _current_journey.get("folder_name", "")
	)
	GameState.LoadFromSave(play_journey, save_data)
	CoinService.SetBalance(int(save_data.get("coins", 0)))
	# A save from before finished rounds were kept holds the totals only.
	var totals_only: Dictionary = {
		"score": save_data.get("score", 0),
		"strokes": save_data.get("total_actions", 0),
	}
	var score_record: Variant = save_data.get("score_record")
	ScoreService.LoadFromSave(score_record if score_record is Dictionary else totals_only)
	# Inventory restoration — owned items only. Active effects are not
	# carried (deliberate; see InventoryService.LoadFromSave). Old saves
	# missing the field load as empty, which is the right pre-feature default.
	# The journey's own items are loaded first, or the custom ones would be dropped as unknown.
	InventoryService.LoadJourneyItems(play_journey.get("items", []))
	InventoryService.LoadFromSave(save_data.get("inventory", []) as Array)
	# A run that began as a continuation stays one after a checkpoint, for the scoreboard.
	if bool(save_data.get("continued", false)):
		GameState.set_meta("_continued_run", true)
		GameState.set_meta(
			RunParts.GAME_LOOP_META, RunParts.as_parts(save_data.get("earlier_parts"))
		)
	# So do the rounds it restarted before the save.
	var restarts_before_the_save: int = int(save_data.get("restarts", 0))
	if restarts_before_the_save > 0:
		GameState.set_meta("_restarts_so_far", restarts_before_the_save)
	# And its id, so a fork it reached before the save is not counted as visited a second time.
	var run_id: String = str(save_data.get("run_id", ""))
	if run_id != "":
		GameState.set_meta(ScoreboardService.RUN_ID_SO_FAR_META, run_id)
	var strokerless_rounds_before_the_save: int = int(save_data.get("strokerless_rounds", 0))
	if strokerless_rounds_before_the_save > 0:
		GameState.set_meta(
			ScoreboardService.STROKERLESS_ROUNDS_SO_FAR_META, strokerless_rounds_before_the_save
		)
	# A save made in the middle of a round (a Safe Word) resumes at that round, already restarted this often.
	var restarts_of_the_saved_round: int = int(save_data.get("restarts_of_round", 0))
	if restarts_of_the_saved_round > 0:
		GameState.set_meta("_restarts_of_round_so_far", restarts_of_the_saved_round)
	# Restore the log of what was played and its round names, so the end screen lists the whole run.
	# The names are numbered along the log, so a save from before the log was kept restores neither:
	# its end screen lists the rounds played after the resume, each under its own name.
	var names: PackedStringArray = PackedStringArray()
	var saved_log: Variant = save_data.get("play_log")
	if saved_log is Array:
		GameState.RestorePlayLog(saved_log)
		for n in save_data.get("round_names", []) as Array:
			names.append(str(n))
	GameState.set_meta("_round_names", names)
	# Restore the route trail so the end-screen route recap spans the whole
	# run, not just the resumed half (old saves load as an empty trail).
	var trail: Array = []
	for t in save_data.get("route_trail", []) as Array:
		trail.append(str(t))
	GameState.set_meta("_route_trail", trail)

	# Consume the save NOW (before the transition). If the player quits at any
	# point in the resumed run without writing a fresh save, the journey is
	# back to fresh-start state in the catalogue.
	JourneySaveService.delete_save(folder_name)

	# Handshake with GameLoop._ready — without this, GameLoop would treat
	# the scene change as a fresh start and Reset() each service, wiping
	# all the state we just restored from the save record.
	GameState.set_meta("_resuming", true)
	LastPlayed.remember(_current_journey)
	UISound.start_journey()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Internal: starts a fresh journey without any save-overwrite check. Used by
# both the new-run path (after the user confirms overwrite) and the fallback
# path when a save is unreadable.
func _on_play_pressed_unguarded() -> void:
	JourneySaveService.delete_save(_current_journey.get("folder_name", ""))
	var play_journey: Dictionary = JourneyScanner.parse_graph(
		_current_journey.get("folder", ""), _current_journey.get("folder_name", "")
	)
	GameState.StartJourney(play_journey)
	LastPlayed.remember(_current_journey)
	UISound.start_journey()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Confirm-then-delete a rendition, and every rendition built on it. The base journey is untouched.
func _confirm_delete_rendition(rendition: Dictionary) -> void:
	if rendition.is_empty():
		return
	var name: String = str(rendition.get("name", "this rendition"))
	var body: String = (
		'Delete the rendition "%s"?\n\nIt, its saved progress and its high scores are removed. The base journey is untouched. This can\'t be undone.'
		% name
	)
	var dependents: Array = JourneyScanner.renditions_built_on(
		_current_journey.get("renditions", []), str(rendition.get("folder", ""))
	)
	if not dependents.is_empty():
		body += (
			"\n\n⚠ %s built on it will be deleted too. They can't be converted without it:\n%s"
			% [_rendition_count_text(dependents), _rendition_name_list(dependents)]
		)
	_themed_modal(
		"Delete Rendition",
		body,
		[
			{
				"text": "DELETE",
				"accent": UITheme.MAGENTA,
				"on_press": _do_delete_rendition.bind(rendition)
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _do_delete_rendition(rend: Dictionary) -> void:
	if rend.is_empty():
		return
	var base_folder_name: String = str(_current_journey.get("folder_name", ""))
	var dependents: Array = JourneyScanner.renditions_built_on(
		_current_journey.get("renditions", []), str(rend.get("folder", ""))
	)
	for dependent: Dictionary in dependents:
		_delete_rendition_files(dependent, base_folder_name)
	_delete_rendition_files(rend, base_folder_name)
	_rescan_keeping_the_open_journey()
	var removed: String = 'Removed "%s".' % str(rend.get("name", ""))
	if not dependents.is_empty():
		removed += " Also removed %s built on it." % _rendition_count_text(dependents)
	_show_message("Rendition Deleted", removed)


# A rendition's folder plus the isolated save and scoreboard its composed runs kept, which are keyed
# "<base>__rend_<rendition>".
func _delete_rendition_files(rend: Dictionary, base_folder_name: String) -> void:
	var folder: String = str(rend.get("folder", ""))
	if folder != "":
		JourneyData.delete_dir_recursive(folder)
	var folder_name: String = str(rend.get("folder_name", ""))
	if folder_name != "":
		var run_key: String = JourneyData.sanitize_folder_name(
			base_folder_name + "__rend_" + folder_name
		)
		JourneySaveService.delete_save(run_key)
		ScoreboardService.clear(run_key)


func _rendition_count_text(rends: Array) -> String:
	return "%d rendition%s" % [rends.size(), "s" if rends.size() != 1 else ""]


# One "• Name" line per rendition, for a delete warning to say exactly what goes.
func _rendition_name_list(rends: Array) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for rend: Dictionary in rends:
		lines.append("• " + str(rend.get("name", rend.get("folder_name", "?"))))
	return "\n".join(lines)


# ── Converting a rendition into an ordinary journey ──────────────────────────
# Renditions are retired. One still installed is listed on its base journey's page
# (_refresh_old_renditions_notice) and can be turned into a sequel or into a journey merged with its base
# (RenditionConverter). The base is never changed, and the rendition stays until the player removes it.


# What a rendition of the open journey would become, from the files as they are: RenditionConverter.fit's
# result, or {} when the base or the rendition cannot be read.
func _fit_of_the_rendition(rendition: Dictionary) -> Dictionary:
	var base: Dictionary = JourneyScanner._read_raw_json(str(_current_journey.get("folder", "")))
	var rendition_data: Dictionary = JourneyScanner._read_raw_json(str(rendition.get("folder", "")))
	if base.is_empty() or rendition_data.is_empty():
		return {}
	return RenditionConverter.fit(base, rendition_data, _chain_of(rendition).size() > 1)


func _on_convert_pressed(rendition: Dictionary) -> void:
	if rendition.is_empty():
		return
	var fitted: Dictionary = _fit_of_the_rendition(rendition)
	if fitted.is_empty():
		_show_message("Can't Convert", "The base journey or the rendition could not be read.")
		return
	_themed_modal(
		"Convert Rendition",
		(
			'"%s" can be turned into an ordinary journey that plays without renditions.\n\n%s\n\nThe base journey is not changed, and the rendition stays until you remove it.'
			% [str(rendition.get("name", "")), RenditionConverter.describe(fitted)]
		),
		[
			{
				"text": "CONVERT",
				"accent": UITheme.CYAN,
				"on_press": _run_conversion.bind(rendition, str(fitted["fit"]))
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _run_conversion(rendition: Dictionary, expected_fit: String) -> void:
	var rendition_name: String = str(rendition.get("name", "rendition"))
	# A sequel is named after the rendition; a merged journey after both.
	var new_name: String = rendition_name
	var base_name: String = str(_current_journey.get("title", ""))
	if expected_fit != RenditionConverter.FIT_SEQUEL and not rendition_name.begins_with(base_name):
		new_name = "%s %s" % [base_name, rendition_name]
	var new_folder_name: String = _unique_folder_name(new_name)
	var progress: Dictionary = _show_progress_overlay("Converting…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await RenditionConverter.convert(
		str(_current_journey.get("folder", "")),
		_chain_of(rendition),
		new_folder_name,
		func(fraction: float) -> void: bar.value = fraction * 100.0
	)
	(progress["overlay"] as Node).queue_free()
	if not bool(result.get("ok", false)):
		_show_message("Conversion Failed", str(result.get("error", "Unknown error.")))
		return
	# A merged journey is the same play as base and rendition together, so it keeps those scores. A
	# sequel is a different run and starts its own board.
	var kept_scores: bool = false
	if str(result["fit"]) == RenditionConverter.FIT_MERGED:
		kept_scores = ScoreboardService.copy_board(_rendition_run_key(rendition), new_folder_name)
	_offer_to_remove_the_converted(rendition, result, kept_scores)


# The key a rendition's composed runs kept their save and scoreboard under.
func _rendition_run_key(rendition: Dictionary) -> String:
	return JourneyData.sanitize_folder_name(
		(
			str(_current_journey.get("folder_name", ""))
			+ "__rend_"
			+ str(rendition.get("folder_name", ""))
		)
	)


func _offer_to_remove_the_converted(
	rendition: Dictionary, result: Dictionary, kept_scores: bool
) -> void:
	var made: String = (
		'"%s" is now in your catalogue as %s.%s'
		% [
			str(result.get("name", "")),
			(
				"a sequel"
				if str(result["fit"]) == RenditionConverter.FIT_SEQUEL
				else "a merged journey"
			),
			" It keeps the rendition's high scores." if kept_scores else "",
		]
	)
	var dependents: Array = JourneyScanner.renditions_built_on(
		_current_journey.get("renditions", []), str(rendition.get("folder", ""))
	)
	if not dependents.is_empty():
		_rescan_keeping_the_open_journey()
		_show_message(
			"Converted",
			(
				"%s\n\nThe rendition can't be removed yet: %s built on it and could not be converted without it.\n%s\n\nConvert those first, then delete this one."
				% [made, _rendition_count_text(dependents), _rendition_name_list(dependents)]
			)
		)
		return
	_themed_modal(
		"Converted",
		(
			'%s\n\nRemove the rendition "%s" now? Its saved run is discarded. The new journey and the base are kept.'
			% [made, str(rendition.get("name", ""))]
		),
		[
			{
				"text": "REMOVE THE RENDITION",
				"accent": UITheme.MAGENTA,
				"on_press": _do_delete_rendition.bind(rendition)
			},
			{
				"text": "KEEP IT FOR NOW",
				"accent": UITheme.PURPLE_MID,
				"on_press": _rescan_keeping_the_open_journey
			},
		]
	)


# Reads the catalogue again (a journey was added, or a rendition deleted) and keeps the open journey's
# page as it is, with its list of old renditions brought up to date. The journey is found by its folder:
# a copy can share another journey's id.
func _rescan_keeping_the_open_journey() -> void:
	var open_folder: String = str(_current_journey.get("folder", ""))
	_scan_journeys()
	_sort_and_populate()
	for journey: Dictionary in _journeys:
		if str(journey.get("folder", "")) != open_folder:
			continue
		_current_journey = journey
		_refresh_old_renditions_notice(journey)
		_refresh_earlier_part_note(journey)
		# A rendition converted into a sequel joins this journey's series.
		for series: Dictionary in _series:
			var at: int = JourneySeries.index_of(series, journey)
			if at >= 0:
				_current_series = series
				_refresh_series_tabs(at)
		break


# ── Continuing a sequel from the earlier journey ──────────────────────────────


# The player's last finished run of the journey the open one continues, or {} when the open journey is
# not a sequel or there is no such run.
func _finished_run_to_continue_from() -> Dictionary:
	if _current_journey.is_empty():
		return {}
	var link: Dictionary = _current_journey.get("sequel_link", {})
	if not JourneySequel.has_link(link):
		return {}
	return JourneySaveService.read_carryover(str(link["id"]))


# Adds or removes "▶ CONTINUE FROM <earlier journey>" beside PLAY, to match the journey shown. Not when the
# player's last finished run of the earlier journey ended where this one doesn't continue
# (JourneySequel.follows): a line under PLAY says so instead.
func _refresh_continue_button() -> void:
	if _continue_btn != null:
		_continue_btn.queue_free()
		_continue_btn = null
	if _does_not_continue_note != null:
		_does_not_continue_note.queue_free()
		_does_not_continue_note = null
	var finished_run: Dictionary = _finished_run_to_continue_from()
	if finished_run.is_empty():
		return
	var link: Dictionary = _current_journey.get("sequel_link", {})
	# The catalogue's entry for the earlier journey is the journey as installed, nodes and all.
	var earlier: Dictionary = JourneySequel.earlier_part(link, _journeys)
	var earlier_title: String = str(earlier.get("title", link.get("name", "")))
	if not JourneySequel.follows(link, finished_run, earlier):
		_add_does_not_continue_note(earlier_title)
		return
	_continue_btn = Button.new()
	_continue_btn.text = tr("▶  CONTINUE FROM %s") % earlier_title.to_upper()
	_continue_btn.tooltip_text = "Start this journey with what you finished the earlier one with. Your run is marked CONTINUED on the scoreboard."
	_style_page_button(_continue_btn, UITheme.CYAN, _page_look.accent)
	_continue_btn.pressed.connect(_on_continue_pressed)
	var action_row: HBoxContainer = _play_btn.get_parent()
	action_row.add_child(_continue_btn)
	action_row.move_child(_continue_btn, _play_btn.get_index())
	UISound.mute_button(_continue_btn)


# The line under PLAY on a sequel's page when the player's last finished run of the earlier journey,
# `earlier_title`, ended where this journey doesn't continue, in place of ▶ CONTINUE FROM.
func _add_does_not_continue_note(earlier_title: String) -> void:
	_does_not_continue_note = Label.new()
	_does_not_continue_note.text = (
		tr("Your last run of %s ended where this part doesn't continue.") % earlier_title
	)
	_does_not_continue_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_label(_does_not_continue_note, UITheme.WHITE_SOFT, 12, false)
	StylePanel.reletter(_does_not_continue_note, _page_look.text, _page_look)
	var action_row: HBoxContainer = _play_btn.get_parent()
	_details_col.add_child(_does_not_continue_note)
	_details_col.move_child(_does_not_continue_note, action_row.get_index() + 1)


# Starts the open sequel at its START with what its author chose to carry over from the player's last
# finished run of the earlier journey (JourneySequel.carried_start). The finished run is not used up:
# it can be continued from again, and a fresh PLAY ignores it.
func _on_continue_pressed() -> void:
	if not _bypass_version_gate and not _app_supports_current():
		_warn_version_then(_on_continue_pressed)
		return
	if not _bypass_stroker_gate and _stroker_is_missing():
		_bypass_version_gate = true  # already answered: not asked again when this runs once more
		_warn_no_stroker_then(_on_continue_pressed)
		return
	if _should_offer_device_setup():
		_bypass_version_gate = true  # already answered: not asked again when this runs once more
		_offer_device_setup_then(_on_continue_pressed)
		return
	_bypass_version_gate = false
	_bypass_stroker_gate = false
	# A continued run is a new run, so it replaces a saved one. Ask first, as PLAY does.
	var folder_name: String = _current_journey.get("folder_name", "")
	if JourneySaveService.has_save(folder_name):
		_ask_before_a_risky_step(
			"Start a New Run?",
			(
				tr(
					'You have a saved run for "%s". Continuing from the earlier journey starts a new run and permanently deletes that save.\n\nUse the Resume button instead to go on where you left off.'
				)
				% str(_current_journey.get("title", "this journey"))
			),
			"DELETE SAVE & CONTINUE",
			_start_continued_run
		)
		return
	_start_continued_run()


# Starts the sequel exactly as PLAY does, and hands GameLoop what to give the run before its first node
# loads ("_carried_start"). A start, not a resume: the START node is entered as on any fresh run, and
# the score, items and effects begin clean before the carried ones are added.
func _start_continued_run() -> void:
	# The earlier journey as installed, so a finished run of another revision still finds its ending.
	var earlier: Dictionary = JourneySequel.earlier_part(
		_current_journey.get("sequel_link", {}), _journeys
	)
	var earlier_graph: Dictionary = {}
	if not earlier.is_empty():
		earlier_graph = JourneyScanner.parse_graph(
			str(earlier.get("folder", "")), str(earlier.get("folder_name", ""))
		)
	if not SequelStart.start_continued(_current_journey, earlier_graph):
		_show_message("Can't Start", "This journey's file could not be read.")
		return
	LastPlayed.remember(_current_journey)
	UISound.start_journey()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# ---------------------------------------------------------------------------
# Recursive sequence renderer
# ---------------------------------------------------------------------------

# Builds and inserts interleaved rows for rounds/shops/storyboards/forks into
# `list`. `indent` is the nesting depth (0 = top level); each level adds
# INDENT_PX pixels of left margin via a MarginContainer wrapper.
const INDENT_PX: int = 16


func _add_seq_to_list(
	list: VBoxContainer, rounds: Array, shops: Array, storyboards: Array, forks: Array, indent: int
) -> void:
	var seq: Array = []
	for rd: Dictionary in rounds:
		seq.append({"type": "round", "data": rd, "key": (rd.get("order", 0) as int) * 3})
	for sb: Dictionary in storyboards:
		seq.append({"type": "storyboard", "data": sb, "key": (sb.get("order", 0) as int) * 3})
	for sh: Dictionary in shops:
		seq.append({"type": "shop", "data": sh, "key": (sh.get("after_order", 0) as int) * 3 + 1})
	for fk: Dictionary in forks:
		seq.append({"type": "fork", "data": fk, "key": (fk.get("after_order", 0) as int) * 3 + 2})
	seq.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return (a["key"] as int) < (b["key"] as int)
	)

	for item: Dictionary in seq:
		match item["type"]:
			"fork":
				_add_fork_to_list(list, item["data"], indent)
			"shop":
				var shop: Dictionary = item["data"]
				var shop_row: HBoxContainer = HBoxContainer.new()
				shop_row.add_theme_constant_override("separation", 8)
				var shop_lbl: Label = Label.new()
				var shop_title: String = shop.get("title", "")
				if shop_title != "":
					shop_lbl.text = tr("  ◆  SHOP: %s") % shop_title.to_upper()
				else:
					shop_lbl.text = "  ◆  SHOP"
				shop_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				shop_lbl.add_theme_color_override(
					"font_color", _page_look.accent_words(UITheme.MAGENTA)
				)
				shop_lbl.add_theme_font_size_override("font_size", 11)
				shop_row.add_child(shop_lbl)
				list.add_child(_maybe_blur(_indent_wrap(shop_row, indent), str(shop.get("id", ""))))
			"storyboard":
				var storyboard_data: Dictionary = item["data"]
				var sb_row: HBoxContainer = HBoxContainer.new()
				sb_row.add_theme_constant_override("separation", 8)
				var sb_lbl: Label = Label.new()
				var sb_line_count: int = (storyboard_data.get("lines", []) as Array).size()
				sb_lbl.text = (
					"  ◈  STORYBOARD  (%d LINE%s)"
					% [sb_line_count, "S" if sb_line_count != 1 else ""]
				)
				sb_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				sb_lbl.add_theme_color_override("font_color", Color(0.10, 0.85, 0.90, 1.0))
				sb_lbl.add_theme_font_size_override("font_size", 11)
				sb_row.add_child(sb_lbl)
				var sb_coins: int = storyboard_data.get("coins", 0)
				if sb_coins > 0:
					var sb_coins_lbl: Label = Label.new()
					sb_coins_lbl.text = "♦ %d" % sb_coins
					sb_coins_lbl.custom_minimum_size = Vector2(72, 0)
					sb_coins_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
					sb_coins_lbl.add_theme_color_override(
						"font_color", _page_look.accent_words(UITheme.MAGENTA)
					)
					sb_coins_lbl.add_theme_font_size_override("font_size", 12)
					sb_row.add_child(sb_coins_lbl)
				list.add_child(
					_maybe_blur(_indent_wrap(sb_row, indent), str(storyboard_data.get("id", "")))
				)
			"round":
				var round_data: Dictionary = item["data"]
				var order: int = round_data.get("order", 0)
				var is_boss: bool = round_data.get("round_type", "normal") == "boss"
				var row: HBoxContainer = HBoxContainer.new()
				row.add_theme_constant_override("separation", 12)
				var order_lbl: Label = Label.new()
				order_lbl.text = "%02d." % order
				order_lbl.custom_minimum_size = Vector2(36, 0)
				order_lbl.add_theme_color_override(
					"font_color", _page_look.quiet_words(UITheme.PURPLE_TEXT)
				)
				order_lbl.add_theme_font_size_override("font_size", 12)
				row.add_child(order_lbl)
				var name_lbl: Label = Label.new()
				var round_name_text: String = (round_data.get("name", "") as String).to_upper()
				name_lbl.text = ("⚔  " + round_name_text) if is_boss else round_name_text
				name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				name_lbl.add_theme_color_override(
					"font_color",
					_page_look.meaning_words(UITheme.DANGER) if is_boss else _page_look.text
				)
				name_lbl.add_theme_font_size_override("font_size", 13)
				row.add_child(name_lbl)
				var is_pool: bool = str(round_data.get("round_type", "normal")) == "pool"
				var dur_secs: int = (round_data.get("length_ms", 0) as int) / 1000
				var dur_lbl: Label = Label.new()
				# A pool's duration is the weighted-average of its entries — mark it as an estimate.
				dur_lbl.text = ("~" if is_pool else "") + _format_duration(dur_secs)
				dur_lbl.custom_minimum_size = Vector2(56, 0)
				dur_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				dur_lbl.add_theme_color_override("font_color", _page_look.text)
				dur_lbl.add_theme_font_size_override("font_size", 12)
				row.add_child(dur_lbl)
				var acts_lbl: Label = Label.new()
				acts_lbl.text = str(round_data.get("action_count", 0)) + tr(" actions")
				acts_lbl.custom_minimum_size = Vector2(72, 0)
				acts_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				acts_lbl.add_theme_color_override(
					"font_color", _page_look.quiet_words(UITheme.PURPLE_TEXT)
				)
				acts_lbl.add_theme_font_size_override("font_size", 12)
				row.add_child(acts_lbl)
				var coins_lbl: Label = Label.new()
				coins_lbl.text = "♦ " + str(round_data.get("coins", 0))
				coins_lbl.custom_minimum_size = Vector2(72, 0)
				coins_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				coins_lbl.add_theme_color_override(
					"font_color", _page_look.accent_words(UITheme.MAGENTA)
				)
				coins_lbl.add_theme_font_size_override("font_size", 12)
				row.add_child(coins_lbl)
				list.add_child(
					_maybe_blur(_indent_wrap(row, indent), str(round_data.get("id", "")))
				)


# The choices of `journey`'s forks that need a sequel this player hasn't installed, in the shape of
# _preview_choices_not_offered. Asked the same way a run asks as it starts, so the page and the fork screen
# agree; a journey that ticks no choice answers without reading the journeys folder.
func _choices_not_offered_in(journey: Dictionary) -> Dictionary:
	var missing: Dictionary = SequelStart.choices_missing_their_sequel(
		journey, SettingsService.get_journeys_dir()
	)
	var nodes: Dictionary = journey.get("nodes", {})
	var not_offered: Dictionary = {}
	for fork_id: Variant in missing:
		var out: Array = (nodes.get(fork_id, {}) as Dictionary).get("out", [])
		var shown_locked_by_index: Dictionary = {}
		for index: Variant in missing[fork_id]:
			var edge: Variant = out[int(index)] if int(index) < out.size() else {}
			shown_locked_by_index[int(index)] = (
				edge is Dictionary and JourneySequel.locked_without_sequel(edge as Dictionary)
			)
		not_offered[str(fork_id)] = shown_locked_by_index
	return not_offered


# Renders a fork header + each path (with path header + recursed items).
func _add_fork_to_list(list: VBoxContainer, fork: Dictionary, indent: int) -> void:
	# A silent fork never shows itself in play, so the catalogue must not show it either — its title
	# is usually the question it asks, and its path names are the answers. Both would be handed to the
	# player before they pressed START.
	#
	# The paths' CONTENTS still list, inline at this level. The preview already shows every branch of
	# every fork rather than a route, so flattening one reveals nothing it was not showing and hides
	# nothing it was.
	if bool(fork.get("silent", false)):
		for p: Dictionary in fork.get("paths", []):
			_add_seq_to_list(
				list,
				p.get("rounds", []),
				p.get("shops", []),
				p.get("storyboards", []),
				p.get("forks", []),
				indent
			)
		return

	# Fork header row
	var fork_row: HBoxContainer = HBoxContainer.new()
	fork_row.add_theme_constant_override("separation", 8)
	var fork_lbl: Label = Label.new()
	var fork_id: String = str(fork.get("id", ""))
	var paths: Array = fork.get("paths", [])
	# Choices hidden from this player (their sequel isn't installed) are left off and not counted.
	var not_offered: Dictionary = _preview_choices_not_offered.get(fork_id, {})
	var shown_indexes: Array = []
	for pi: int in paths.size():
		if not not_offered.has(pi) or bool(not_offered[pi]):
			shown_indexes.append(pi)
	var fork_title: String = fork.get("title", "")
	if fork_title != "":
		fork_lbl.text = (
			tr("⑂  FORK: %s  (%d PATHS)") % [fork_title.to_upper(), shown_indexes.size()]
		)
	else:
		fork_lbl.text = tr("⑂  FORK  (%d PATHS)") % shown_indexes.size()
	fork_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fork_lbl.add_theme_color_override("font_color", _page_look.accent_words(UITheme.MAGENTA))
	fork_lbl.add_theme_font_size_override("font_size", 11)
	fork_row.add_child(fork_lbl)
	list.add_child(_maybe_blur(_indent_wrap(fork_row, indent), fork_id))

	# Each path, numbered as the player sees them
	for place: int in shown_indexes.size():
		var pi: int = shown_indexes[place]
		var path: Dictionary = paths[pi]
		var path_name: String = path.get("name", "Path %d" % (pi + 1))

		# Path header. A choice shown locked to a player without its sequel carries the fork screen's padlock.
		var path_row: HBoxContainer = HBoxContainer.new()
		path_row.add_theme_constant_override("separation", 8)
		var path_lbl: Label = Label.new()
		path_lbl.text = tr("▸  PATH %d: %s") % [place + 1, path_name.to_upper()]
		if not_offered.has(pi):
			path_lbl.text += tr("  🔒 NEEDS THE SEQUEL")
		path_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		path_lbl.add_theme_color_override(
			"font_color", _page_look.second_words(UITheme.PURPLE_BRIGHT)
		)
		path_lbl.add_theme_font_size_override("font_size", 11)
		path_row.add_child(path_lbl)
		list.add_child(_maybe_blur(_indent_wrap(path_row, indent + 1), fork_id))

		# Path contents (recurse)
		_add_seq_to_list(
			list,
			path.get("rounds", []),
			path.get("shops", []),
			path.get("storyboards", []),
			path.get("forks", []),
			indent + 2
		)


# Wraps a control in a MarginContainer that adds `indent * INDENT_PX` of left padding.
func _indent_wrap(child: Control, indent: int) -> Control:
	if indent == 0:
		return child
	var mc: MarginContainer = MarginContainer.new()
	mc.add_theme_constant_override("margin_left", indent * INDENT_PX)
	mc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mc.add_child(child)
	return mc


func _format_duration(total_seconds: int) -> String:
	var h: int = total_seconds / 3600
	var m: int = (total_seconds % 3600) / 60
	var s: int = total_seconds % 60
	if h > 0:
		return "%d:%02d:%02d" % [h, m, s]
	return "%d:%02d" % [m, s]
