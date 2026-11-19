extends Control

# ---------------------------------------------------------------------------
# JourneySelect.gd
# Purple matrix theme. Scrollable catalogue grid of journey cards. Clicking
# a card opens a detail modal with stats parsed from journey.json and
# funscript files found in user://journeys/<folder>/<round-name>/.
# ---------------------------------------------------------------------------

const TOP_BAR_HEIGHT: int = 64
const GRID_TOP_MARGIN: int = 16
const GRID_PADDING: int = 40
const GRID_SEPARATION: int = 24
const CARD_MIN_WIDTH: int = 280
# Inset around the card grid so hover-scaled cards on the outer edge have room
# to expand without being clipped by the scroll viewport.
const HOVER_MARGIN: int = 12
# _run_install's "this install replaces nothing": the journey is new to the catalogue.
const NOT_A_REPLACE: int = -1
const MODAL_MIN_WIDTH: int = 980
const MODAL_MIN_HEIGHT: int = 600
const MODAL_COVER_W: int = 280
# The carousel's column is wider than the plain cover's: it shows the art full-bleed, so the
# width IS the picture. Fixed rather than shaped to each cover — a modal that resized itself as
# you stepped through versions was more distracting than a letterboxed banner.
const MODAL_CAROUSEL_SHARE: float = 0.40
const MODAL_CAROUSEL_MAX_W: int = 680
const BORDER_WIDTH: int = 3

# Journeys root is configurable via Options → Journey Storage Location.
# Read via SettingsService.get_journeys_dir() so changes take effect next scan.

# Difficulty list is owned by JourneyData (canonical schema) — JourneyData.DIFFICULTIES; their colours
# by the colour mode — UITheme.difficulty_color.

const JourneyCardScene = preload("res://scenes/journey_select/JourneyCard.tscn")

## Where new journeys come from. Nothing on this screen said where to look, and a catalogue is only as
## good as what the player has managed to find.
const FORUM_URL: String = "https://discuss.eroscripts.com/c/software/journeys/45"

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
# "RESUME PART 2" — appears only when a rendition is selected in VERSION and a Part-1 carryover exists for
# an ending that rendition extends (feature #5). Rebuilt on every VERSION change.
var _rend_resume_btn: Button = null
# "▶ CONTINUE FROM …": shown on a sequel's page when the player has finished the journey it continues.
var _continue_btn: Button = null
# "⇄ CONVERT", beside PLAY while a rendition is picked in VERSION (_refresh_convert_button).
var _convert_btn: Button = null
# Delete-rendition button in the VERSION row; visible only when a rendition (not Base) is selected.
var _rend_delete_btn: Button = null

# EXPORT button — created once in _connect_signals, lives at the end of the modal ActionRow. Packages
# the selected journey to a shareable .fhj. No version gate (packaging only copies what's on disk).
var _export_btn: Button = null

# IMPORT button — created once in _connect_signals, lives in the top bar (a global action, not tied to
# a selected journey). Reads a .fhj, previews it, then installs it into the journeys folder.
var _import_btn: Button = null

# Rendition (overlay) version selector — built per-modal when the selected journey has installed
# renditions. `_selected_rendition` is {} for the plain base, or the chosen rendition summary dict.
# The cover area while a journey has renditions: base + rendition covers as a carousel, the centred
# card being the selected version. Hidden (plain cover shown) for a journey with none.
var _carousel: RenditionCarousel = null
var _selected_rendition: Dictionary = {}
# The release details passed with a rendition's export. Always empty: a rendition has no revisions, and
# a journey's release details come from the release screen.
var _release_choices: Dictionary = {}
# The release screen while it is open (_open_release_screen).
var _release_screen: ReleaseScreen = null
# The author's password for the locked export in progress (_ask_lock_password); "" for none.
var _lock_password: String = ""
# Folders already reported as having damaged locked data (_tell_of_broken_seals). Static, so it is once
# per run of the app and not once per visit to this screen.
static var _broken_seals_told: Array = []
# The files of a multi-file import that are still to come, in the order they will be imported.
var _import_queue: Array[String] = []
# How many themed dialogs and progress bars are open (_make_modal_overlay).
var _open_modal_count: int = 0

# ＋ RENDITION button — a per-journey action (modal ActionRow) that opens the builder in overlay mode.
var _rendition_btn: Button = null

# Separate scoreboard panel, floated to the right of the detail modal. Built once
# (lazily) and repositioned against the modal's right edge when the modal opens
# or the viewport resizes. _scoreboard_content holds the per-journey rows.
var _scoreboard_panel: PanelContainer = null
# The style the detail page is drawn in: that of the journey (or rendition) it shows, or the app's own
# (JourneyDetailStyle). Everything on the page takes its colours and boxes from it.
var _page_look: JourneyStyle = JourneyStyle.app_style()
var _page_dividers: Array[HSeparator] = []
var _scoreboard_content: VBoxContainer = null
const SCOREBOARD_PANEL_W: int = 300
const SCOREBOARD_PANEL_GAP: int = 16

var _journeys: Array = []
var _sort_field: String = "name"
var _sort_asc: bool = true
var _current_journey: Dictionary = {}

# Mystery-preview state for the open modal: whether the journey opted in, and the persistent set of node
# ids the player has ever discovered (node_id -> true). Undiscovered rows / the totals are blurred.
var _preview_mystery: bool = false
var _preview_discovered: Dictionary = {}
var _blur_material: ShaderMaterial = null

# Set true for one call when the user chose "Open Anyway" past the newer-version warning, so
# the re-invoked play/resume/edit handler skips the gate instead of looping the dialog.
var _bypass_version_gate: bool = false

# Search / filter state
var _search_text: String = ""
var _diff_filter_idx: int = 0  # 0 = all, 1+ = DIFFICULTIES[idx-1]
var _tag_filter_idx: int = 0  # 0 = all, 1+ = TagRegistry.all()[idx-1]

# Dynamically-created filter widgets (added to _top_bar in _apply_layout)
var _search_field: LineEdit = null
var _diff_filter: OptionButton = null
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
	# Keep the floating scoreboard glued to the modal's right edge across resizes.
	get_viewport().size_changed.connect(_position_scoreboard_panel)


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

	var animated_bg: Control = $AnimatedBackground
	animated_bg.anchor_right = 1.0
	animated_bg.anchor_bottom = 1.0

	_top_bar.anchor_right = 1.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.offset_left = 16
	_top_bar.offset_right = -16
	_top_bar.offset_bottom = TOP_BAR_HEIGHT
	_top_bar.add_theme_constant_override("separation", 10)

	# Header background strip — a dark, slightly translucent panel with an accent
	# underline that grounds the bar and separates it from the grid below.
	var bar_bg: Panel = Panel.new()
	var bar_style: StyleBoxFlat = StyleBoxFlat.new()
	bar_style.bg_color = UITheme.BAR_BG
	bar_style.border_width_bottom = 2
	bar_style.border_color = UITheme.PURPLE_MID
	bar_bg.add_theme_stylebox_override("panel", bar_style)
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

	# Difficulty filter dropdown
	_diff_filter = OptionButton.new()
	_diff_filter.custom_minimum_size = Vector2(172, 0)
	_diff_filter.add_item("ALL DIFFICULTIES")
	for d: String in JourneyData.DIFFICULTIES:
		_diff_filter.add_item(d.to_upper())
	_top_bar.add_child(_diff_filter)
	_top_bar.move_child(_diff_filter, 4)

	# Tag filter dropdown
	_tag_filter = OptionButton.new()
	_tag_filter.custom_minimum_size = Vector2(150, 0)
	_tag_filter.add_item("ALL TAGS")
	for tag_def: Dictionary in TagRegistry.all():
		_tag_filter.add_item((tag_def["label"] as String).to_upper())
	_top_bar.add_child(_tag_filter)
	_top_bar.move_child(_tag_filter, 5)

	_scroll.anchor_right = 1.0
	_scroll.anchor_bottom = 1.0
	_scroll.offset_top = TOP_BAR_HEIGHT + GRID_TOP_MARGIN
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
	_empty_lbl.offset_top = TOP_BAR_HEIGHT + GRID_TOP_MARGIN

	_scroll.resized.connect(_update_grid_columns)
	get_viewport().size_changed.connect(_update_grid_columns)
	_update_grid_columns.call_deferred()

	_modal.anchor_right = 1.0
	_modal.anchor_bottom = 1.0

	_backdrop.anchor_right = 1.0
	_backdrop.anchor_bottom = 1.0

	_modal_panel.anchor_left = 0.5
	_modal_panel.anchor_right = 0.5
	_modal_panel.anchor_top = 0.5
	_modal_panel.anchor_bottom = 0.5
	_modal_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_modal_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_apply_modal_size()
	get_viewport().size_changed.connect(_apply_modal_size)  # keep filling the window as it resizes
	# Keep the floating scoreboard glued to the modal panel's actual rect. The
	# panel re-lays-out (and re-centres) for a frame or two after the modal opens
	# with fresh content, so positioning it once off a single-frame size read was
	# racy — it would intermittently latch a stale/huge size and stretch off
	# screen until reopened. Tracking item_rect_changed self-corrects every pass.
	_modal_panel.item_rect_changed.connect(_position_scoreboard_panel)

	_modal_layout.add_theme_constant_override("separation", 20)

	_cover_img.size_flags_vertical = Control.SIZE_EXPAND_FILL  # width is set proportionally in _apply_modal_size
	_carousel = RenditionCarousel.new()
	_carousel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_carousel.visible = false
	_carousel.selected_changed.connect(_on_carousel_selected)
	_modal_layout.add_child(_carousel)
	_modal_layout.move_child(_carousel, _cover_img.get_index() + 1)
	_apply_modal_size()  # ran above before the carousel existed; it takes the cover's width from here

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

	# TopBar background via a Panel behind the HBoxContainer would need an extra
	# node; instead we apply a dark strip by styling the scroll container top offset.
	_style_label(_title_lbl, UITheme.PURPLE_BRIGHT, 18, true)
	# Title no longer expands — the search field takes the flexible slot instead.
	_title_lbl.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

	_style_label(_sort_lbl, UITheme.PURPLE_TEXT, 13, true)
	_style_label(_empty_lbl, UITheme.PURPLE_TEXT, 15, true)
	_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_style_button(_back_btn, UITheme.MAGENTA)
	_style_button(_sort_name, UITheme.PURPLE_BRIGHT)
	_style_button(_sort_duration, UITheme.PURPLE_MID)
	_style_button(_sort_actions, UITheme.PURPLE_MID)
	_style_button(_play_btn, UITheme.PURPLE_BRIGHT)
	_style_button(_edit_btn, UITheme.PURPLE_MID)
	_edit_btn_base_text = _edit_btn.text
	_style_button(_delete_btn, UITheme.DANGER)

	UITheme.style_line_edit(_search_field)
	UITheme.style_option_button(_diff_filter)
	UITheme.style_option_button(_tag_filter)
	_style_label(_count_label, UITheme.PURPLE_TEXT, 12, true)

	_modal_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stat_finish = Label.new()
	_stat_finish.visible = false
	var stats_row: Control = _stat_length.get_parent()
	stats_row.get_parent().add_child(_stat_finish)
	stats_row.get_parent().move_child(_stat_finish, stats_row.get_index() + 1)

	for sep_path in [
		"DetailModal/ModalPanel/ModalLayout/DetailsColumn/StatsDivider",
		"DetailModal/ModalPanel/ModalLayout/DetailsColumn/RoundsDivider",
		"DetailModal/ModalPanel/ModalLayout/DetailsColumn/ActionDivider",
	]:
		var sep: HSeparator = get_node_or_null(sep_path)
		if sep:
			_page_dividers.append(sep)

	_backdrop.color = Color(0.0, 0.0, 0.0, 0.85)
	# Connected once; what it draws follows the look of whichever journey the page shows.
	_modal_panel.draw.connect(_draw_over_page_panel.bind(_modal_panel))
	_dress_page()


# ── The journey's look on its detail page ────────────────────────────────────


# Dresses the detail page in the style of the journey it shows, or of the rendition picked on it: its panels,
# its words, its rules and its buttons (JourneyDetailStyle). The page is built once and kept, so this runs each
# time what it shows changes; what is rebuilt for each journey (the round list, the scoreboard's rows) takes its
# colours from _page_look as it is built. The list behind the page and the app's sounds are left alone.
func _dress_page() -> void:
	_page_look = JourneyDetailStyle.look_for(
		_page_style_stored(), SettingsService.get_journey_styles(), UITheme.colour_mode
	)
	var look: JourneyStyle = _page_look
	_modal_panel.add_theme_stylebox_override(
		"panel", JourneyDetailStyle.panel_box(look, _plain_modal_box())
	)
	_modal_panel.queue_redraw()
	_dress_scoreboard_panel()

	_letter_page_label(
		_modal_title, UITheme.PURPLE_BRIGHT, look.accent_words(UITheme.PURPLE_BRIGHT), 22
	)
	JourneyDetailStyle.give_heading_font(_modal_title, look)
	_style_label(_modal_author, UITheme.PURPLE_TEXT, 13, false)
	StylePanel.reletter(_modal_author, look.text_dim, look)
	_style_label(_modal_desc, UITheme.WHITE_SOFT, 12, false)
	StylePanel.reletter(_modal_desc, look.text, look)
	for stat: Label in [_stat_rounds, _stat_actions, _stat_length]:
		_letter_page_label(stat, UITheme.WHITE_SOFT, look.text, 13)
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
		_style_page_button(_export_btn, UITheme.CYAN, look.second)
	if _rendition_btn != null:
		_style_page_button(_rendition_btn, UITheme.PURPLE_MID, look.second)
	_style_run_buttons()


# The stored style the page shows: the rendition's own where one is picked and has one, otherwise the journey's.
func _page_style_stored() -> Dictionary:
	var renditions_own: Dictionary = JourneyStyle.normalize(
		_selected_rendition.get("journey_style", {})
	)
	if not renditions_own.is_empty():
		return renditions_own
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
	var look: JourneyStyle = _page_look
	if _resume_btn != null:
		_style_page_button(_resume_btn, UITheme.AMBER, look.accent)
		_style_page_button(_play_btn, UITheme.PURPLE_MID, look.second)
	else:
		_style_page_button(_play_btn, UITheme.PURPLE_BRIGHT, look.accent)
	if _rend_resume_btn != null:
		_style_page_button(_rend_resume_btn, UITheme.CYAN, look.accent)
	if is_instance_valid(_rend_delete_btn):
		_style_page_button(_rend_delete_btn, UITheme.MAGENTA, look.second)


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


# The detail page's panel in the app's own look.
func _plain_modal_box() -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.PANEL_BG
	s.border_color = UITheme.PURPLE_BRIGHT
	s.border_width_left = BORDER_WIDTH
	s.border_width_right = BORDER_WIDTH
	s.border_width_top = BORDER_WIDTH
	s.border_width_bottom = BORDER_WIDTH
	s.corner_radius_top_left = 4
	s.corner_radius_top_right = 4
	s.corner_radius_bottom_left = 4
	s.corner_radius_bottom_right = 4
	s.shadow_color = Color(UITheme.MAGENTA.r, UITheme.MAGENTA.g, UITheme.MAGENTA.b, 0.5)
	s.shadow_size = 16
	s.content_margin_left = 20
	s.content_margin_right = 28
	s.content_margin_top = 28
	s.content_margin_bottom = 28
	return s


# Thin delegates to UITheme — the canonical styling lives there. Args preserve this screen's padding.
func _style_label(label: Label, color: Color, size: int, uppercase: bool = false) -> void:
	UITheme.style_label(label, color, size, uppercase)


func _style_button(btn: Button, accent: Color) -> void:
	UITheme.style_button(btn, accent, 18, 12)


func _set_active_sort() -> void:
	var arrow: String = " ▲" if _sort_asc else " ▼"
	_style_button(
		_sort_name, UITheme.PURPLE_BRIGHT if _sort_field == "name" else UITheme.PURPLE_MID
	)
	_style_button(
		_sort_duration, UITheme.PURPLE_BRIGHT if _sort_field == "duration" else UITheme.PURPLE_MID
	)
	_style_button(
		_sort_actions, UITheme.PURPLE_BRIGHT if _sort_field == "actions" else UITheme.PURPLE_MID
	)
	_sort_name.text = (tr("NAME") + arrow) if _sort_field == "name" else tr("NAME")
	_sort_duration.text = (tr("DURATION") + arrow) if _sort_field == "duration" else tr("DURATION")
	_sort_actions.text = (tr("ACTIONS") + arrow) if _sort_field == "actions" else tr("ACTIONS")


# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _modal.visible:
		_close_modal()
		get_viewport().set_input_as_handled()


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
	_diff_filter.item_selected.connect(
		func(idx: int) -> void:
			_diff_filter_idx = idx
			_sort_and_populate()
	)
	_tag_filter.item_selected.connect(
		func(idx: int) -> void:
			_tag_filter_idx = idx
			_sort_and_populate()
	)
	_build_export_button()
	_build_import_button()
	_build_rendition_button()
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
func _warn_version_then(retry: Callable) -> void:
	var need: String = str(_current_journey.get("min_version", ""))
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = "Newer Version Needed"
	dialog.dialog_text = (
		tr(
			"This journey was made for FHJ v%s or newer. You're on v%s, so it may not open or play correctly.\n\nUpdate from the main menu to be safe."
		)
		% [need, UpdateService.current_version()]
	)
	dialog.ok_button_text = "OPEN ANYWAY"
	dialog.cancel_button_text = "CANCEL"
	dialog.get_ok_button().add_theme_color_override("font_color", UITheme.DANGER)
	dialog.confirmed.connect(
		func() -> void:
			_bypass_version_gate = true
			dialog.queue_free()
			retry.call()
	)
	dialog.canceled.connect(func() -> void: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()


func _on_play_pressed() -> void:
	if _current_journey.is_empty():
		return
	if not _bypass_version_gate and not _app_supports_current():
		_warn_version_then(_on_play_pressed)
		return
	_bypass_version_gate = false
	# A rendition run is isolated (its own save key) and always starts fresh, so it skips the base-save
	# overwrite confirm below.
	if not _selected_rendition.is_empty():
		_on_play_pressed_unguarded()
		return
	# When a save exists, "Play" means New Run — confirm overwrite first so
	# the user doesn't lose progress they may have forgotten about.
	var folder_name: String = _current_journey.get("folder_name", "")
	if JourneySaveService.has_save(folder_name):
		var title: String = _current_journey.get("title", "this journey")
		var dialog: ConfirmationDialog = ConfirmationDialog.new()
		dialog.title = "Start a New Run?"
		dialog.dialog_text = (
			tr(
				'You have a saved run for "%s". Starting a new run will permanently delete that save.\n\nUse the Resume button instead to continue where you left off.'
			)
			% title
		)
		dialog.ok_button_text = "DELETE SAVE & PLAY"
		dialog.cancel_button_text = "CANCEL"
		dialog.get_ok_button().add_theme_color_override("font_color", UITheme.DANGER)
		dialog.confirmed.connect(_on_play_pressed_unguarded)
		dialog.canceled.connect(func() -> void: dialog.queue_free())
		add_child(dialog)
		dialog.popup_centered()
		return
	_on_play_pressed_unguarded()


func _on_edit_pressed() -> void:
	if _current_journey.is_empty():
		return
	if not _bypass_version_gate and not _app_supports_current():
		_warn_version_then(_on_edit_pressed)
		return
	_bypass_version_gate = false
	# A rendition selected in the VERSION dropdown → edit the overlay (base ghosted, its delta re-loaded);
	# otherwise edit the base journey.
	if not _selected_rendition.is_empty():
		if bool(_selected_rendition.get("locked", false)):
			_show_locked_message("rendition")
			return
		# A rendition that stacks on ANOTHER rendition must ghost the composed base ⊕ ancestor chain — else
		# its anchors onto the ancestor's nodes have nothing to attach to (disconnected graph) and its
		# ParentId would be reset to the base on save. A rendition anchored straight to the base needs none.
		if not _setup_rendition_ancestors_for_edit():
			return
		JourneyBuilder.rendition_parent = _current_journey
		JourneyBuilder.edit_rendition = _selected_rendition
	else:
		if bool(_current_journey.get("locked", false)):
			_show_locked_message("journey")
			return
		JourneyBuilder.edit_journey = _current_journey
	Transition.change_scene("res://scenes/journey_builder/JourneyBuilder.tscn")


# The lock stops the recipient of a locked export (or a paid split's scripts half) opening it in the
# builder. A locked journey's data is sealed (JourneySeal), which deters editing; it is not copy
# protection, so the message says what happened without overpromising. A copy whose author set a
# password is offered the unlock.
func _show_locked_message(kind: String) -> void:
	var locked_copy: Dictionary = _selected_rendition if kind == "rendition" else _current_journey
	if bool(locked_copy.get("unlockable", false)):
		_ask_unlock_password(locked_copy, kind)
		return
	_show_message(
		"Locked",
		(
			"This %s is locked — its creator locked it when they shared it. It can be played, but not opened in the builder, exported, or built on with a rendition."
			% kind
		)
	)


# Asks for the author's password of a locked copy. The right one turns the copy back into an ordinary
# journey that can be edited and exported. `locked_copy` is the catalogue's entry for it (a journey or a
# rendition); `kind` is the word the messages use for it.
func _ask_unlock_password(locked_copy: Dictionary, kind: String) -> void:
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
	info.text = (
		"This %s is locked: its creator locked it when they shared it. It can be played, but not opened in the builder, exported, or built on.\n\nIts creator set a password. With it, this copy can be unlocked and becomes an ordinary %s you can edit."
		% [kind, kind]
	)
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
			_on_copy_unlocked(locked_copy, kind)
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
func _on_copy_unlocked(unlocked_copy: Dictionary, kind: String) -> void:
	unlocked_copy["locked"] = false
	unlocked_copy["unlockable"] = false
	_refresh_edit_lock()
	_show_message(
		"Unlocked",
		(
			"This copy is unlocked. It is now an ordinary %s: you can open it in the builder and export it."
			% kind
		)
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
	# A base with renditions takes them with it: every one composes over this journey, so none can play
	# without it.
	var rends: Array = _current_journey.get("renditions", [])
	if not rends.is_empty():
		body += (
			"\n\n⚠ %s built on this journey will be deleted too — they can't play without it:\n%s"
			% [_rendition_count_text(rends), _rendition_name_list(rends)]
		)
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = "Delete Journey"
	dialog.dialog_text = body
	dialog.ok_button_text = "DELETE"
	dialog.get_ok_button().add_theme_color_override("font_color", UITheme.DANGER)
	dialog.confirmed.connect(
		func() -> void:
			_confirm_delete()
			dialog.queue_free()
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()


func _confirm_delete() -> void:
	var base_folder_name: String = str(_current_journey.get("folder_name", ""))
	for rend: Dictionary in _current_journey.get("renditions", []):
		_delete_rendition_files(rend, base_folder_name)
	var folder: String = _current_journey.get("folder", "")
	if folder != "":
		JourneyData.delete_dir_recursive(folder)
	# Also drop the save file and scoreboard — a deleted journey shouldn't leave
	# orphan data in user:// that would resurface if the user creates a new
	# journey with the same folder name.
	JourneySaveService.delete_save(_current_journey.get("folder_name", ""))
	ScoreboardService.clear(_current_journey.get("folder_name", ""))
	# The record of the player's last finished run, which a sequel continues from, goes with the journey.
	JourneySaveService.delete_carryover(str(_current_journey.get("journey_id", "")))
	_journeys.erase(_current_journey)
	_current_journey = {}
	_close_modal()
	_sort_and_populate()


# ---------------------------------------------------------------------------
# Export (.fhj packaging)
# ---------------------------------------------------------------------------


# Puts DELETE at the far end of the action row, behind a gap.
#
# It sat between EDIT JOURNEY and EXPORT — the one irreversible action in the middle of a row of safe
# ones, the same width and weight as its neighbours, reachable by a misjudged click aimed at either. The
# row is built by appending, and DELETE happens to be defined in the scene before EXPORT and RENDITION
# exist, so its position was an accident of construction rather than a decision.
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
	_style_button(_export_btn, UITheme.CYAN)
	_export_btn.pressed.connect(_on_export_pressed)
	_play_btn.get_parent().add_child(_export_btn)


func _build_rendition_button() -> void:
	_rendition_btn = Button.new()
	_rendition_btn.text = "＋  RENDITION"
	_style_button(_rendition_btn, UITheme.PURPLE_MID)
	_rendition_btn.pressed.connect(_on_rendition_pressed)
	_play_btn.get_parent().add_child(_rendition_btn)


# Opens the builder in overlay-authoring mode against the selected journey. Requires the base to have a
# stable JourneyId (the overlay's ParentId) — a pre-id journey must be re-saved once in the builder first.
func _on_rendition_pressed() -> void:
	if _current_journey.is_empty():
		return
	# A locked base is play-only. A rendition is authored against the base's structure, so letting one
	# be built here would hand back most of what the lock withholds.
	if bool(_current_journey.get("locked", false)):
		_show_locked_message("journey")
		return
	if str(_current_journey.get("journey_id", "")) == "":
		_show_message(
			"Can't Add a Rendition",
			"This journey has no stable ID yet. Open it in the builder and save once to give it an ID, then renditions can target it."
		)
		return
	JourneyBuilder.rendition_parent = _current_journey
	JourneyBuilder.rendition_over = {}
	# With a rendition SELECTED in VERSION, the new overlay targets IT (sibling-dependency) rather than the
	# base: compose base ⊕ its chain as the ghosted parent, and stamp its id as the new overlay's ParentId.
	if not _selected_rendition.is_empty():
		JourneyBuilder.rendition_over = JourneyScanner.rendition_over_handoff(
			_current_journey, _selected_chain(), _selected_rendition
		)
		if JourneyBuilder.rendition_over.is_empty():
			_show_message(
				"Can't Overlay That",
				"The selected rendition didn't compose cleanly, so it can't be a parent. Fix it first."
			)
			return
	Transition.change_scene("res://scenes/journey_builder/JourneyBuilder.tscn")


func _on_export_pressed() -> void:
	if _current_journey.is_empty():
		return
	# Re-packaging a paid import is the same leak the lock guards against, so export is blocked too.
	if _selection_locked():
		_show_locked_message("rendition" if not _selected_rendition.is_empty() else "journey")
		return
	# A rendition has no revisions, so it goes straight to the format.
	if not _selected_rendition.is_empty():
		_release_choices = {}
		_ask_export_format()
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
# write the files. A rendition has no revisions and keeps the step-by-step dialogs further down.


# Opens the release screen for the open journey. The journey's files are read and hashed first, for the
# preflight; that is what the progress bar is for.
func _open_release_screen() -> void:
	var folder: String = str(_current_journey.get("folder", ""))
	var progress: Dictionary = _show_progress_overlay("Checking the journey's files…")
	(progress["bar"] as ProgressBar).indeterminate = true
	var survey: Dictionary = await JourneyPackager.survey_for_release(folder)
	(progress["overlay"] as Node).queue_free()
	if not bool(survey.get("ok", false)):
		_show_message("Export Failed", str(survey.get("error", "Unknown error.")))
		return
	_release_screen = ReleaseScreen.new()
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
	var already_there: PackedStringArray = PackedStringArray()
	if is_instance_valid(_release_screen):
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


# The export dialogs from here on are a RENDITION's: a journey is released from the release screen.
func _ask_export_format() -> void:
	# A rendition (selected in the VERSION dropdown) can split into a free video
	# pack + a paid scripts pack — but only when there's actually scene video to give away. A scripts-only
	# overlay (e.g. a multi-axis rendition) has none, so a split would just emit an empty video pack: offer
	# self-contained only, with a note. `_export_folder`/`_export_default_name` target whichever is selected.
	var has_scene: bool = _export_has_scene_assets()
	var body: String = "Choose an export format:\n\n•  Self-contained — everything in one .fhj file, with the option to lock it for editing."
	var buttons: Array = [
		{
			"text": "SELF-CONTAINED",
			"accent": UITheme.PURPLE_BRIGHT,
			"on_press": _ask_selfcontained_lock
		},
	]
	if has_scene:
		body += "\n•  Split — a free video pack + a paid scripts pack (for selling scripts)."
		buttons.append(
			{
				"text": "SPLIT: VIDEO + SCRIPTS",
				"accent": UITheme.CYAN,
				"on_press": _open_split_router
			}
		)
	else:
		body += "\n\n(Split is unavailable — this has no scene video to distribute for free.)"
	buttons.append({"text": "CANCEL", "accent": UITheme.PURPLE_MID})
	_themed_modal("Export Journey", body, buttons)


# True when the export target (the selected rendition, else the base) carries any SCENE video — the free
# side of a split. Without it, a split would produce an empty video pack, so the SPLIT option is withheld.
func _export_has_scene_assets() -> bool:
	var data: Dictionary = JourneyScanner._read_raw_json(_export_folder())
	if data.is_empty():
		return true  # can't read it — don't suppress the option
	for a: Dictionary in JourneyPackage.enumerate_assets(data):
		if str(a.get("role", "")) == "scene":
			return true
	return false


# The folder + default filename to export — the selected rendition's when one is chosen, else the base.
func _export_folder() -> String:
	if _selected_rendition.is_empty():
		return str(_current_journey.get("folder", ""))
	return str(_selected_rendition.get("folder", ""))


func _export_default_name() -> String:
	var title: String = (
		str(_current_journey.get("title", "journey"))
		if _selected_rendition.is_empty()
		else str(_selected_rendition.get("name", "rendition"))
	)
	return JourneyData.sanitize_folder_name(title) + ".fhj"


# Lock is an author's choice per export, not a property of the journey: the local copy stays editable
# whatever is chosen, and only the .fhj is locked. Asked here rather than as a toggle on the
# format modal so the consequence is spelled out at the moment it matters.
func _ask_selfcontained_lock() -> void:
	_lock_password = ""
	var what: String = "rendition" if not _selected_rendition.is_empty() else "journey"
	_themed_modal(
		"Lock for Editing?",
		(
			"Whoever installs a locked %s can play it, but can't open it in the builder, export it again, or build on it. Its structure is stored sealed, not as text that can be edited. Scripts and video stay ordinary files.\n\nYour own copy stays editable either way. A locked package needs FHJ 0.9.4 or newer."
			% what
		),
		[
			{
				"text": "EXPORT UNLOCKED",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _pick_selfcontained_location.bind(false)
			},
			{
				"text": "🔒 EXPORT LOCKED",
				"accent": UITheme.CYAN,
				"on_press": _ask_lock_password.bind(_pick_selfcontained_location.bind(true))
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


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
	info.text = "With a password, anyone who knows it can unlock their copy: they press the locked EDIT button and type it, and the copy becomes an ordinary journey.\n\nLeave both boxes empty and nobody can unlock a copy. Your own copy stays editable either way. The password of a file can't be changed or recovered once it is exported."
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


func _pick_selfcontained_location(lock: bool) -> void:
	var default_name: String = _export_default_name()
	var dialog: FileDialog = FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.title = "Export Journey Package"
	dialog.add_filter("*.fhj", "FHJ Journey Package")
	dialog.current_file = default_name
	SettingsService.remember_browse_dir(dialog)
	dialog.file_selected.connect(
		func(path: String) -> void:
			dialog.queue_free()
			_run_export(path, lock)
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


func _run_export(out_path: String, lock: bool = false) -> void:
	if not out_path.to_lower().ends_with(".fhj"):
		out_path += ".fhj"
	var folder: String = _export_folder()
	var progress: Dictionary = _show_progress_overlay("Exporting journey…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await JourneyPackager.export_journey(
		folder,
		out_path,
		"embedded",
		func(frac: float) -> void: bar.value = frac * 100.0,
		Callable(),
		lock,
		_release_choices,
		_lock_password if lock else ""
	)
	(progress["overlay"] as Node).queue_free()
	if bool(result.get("ok", false)):
		var lock_note: String = ""
		if lock:
			lock_note = (
				"\n\nLocked for editing, with a password to unlock it."
				if _lock_password != ""
				else "\n\nLocked for editing. No password was set, so no copy can be unlocked."
			)
		_lock_password = ""
		_show_message(
			"Journey Exported",
			"Saved to:\n%s%s%s" % [out_path, lock_note, _release_summary(result)]
		)
		_refresh_release_of_current_journey()
	else:
		_show_message("Export Failed", str(result.get("error", "Unknown error.")))


# The split-export routing modal: per-group Free/Paid choice (scene video + cover are always free).
# Scripts/Images/Audio default to Paid. Collects role → "free"/"paid" and hands off to the save picker.
func _open_split_router() -> void:
	var m: Dictionary = _make_modal_overlay(500)
	var overlay: Node = m["overlay"]
	var col: VBoxContainer = m["body"]

	var header: Label = Label.new()
	_style_label(header, UITheme.PURPLE_BRIGHT, 18)
	header.text = "SPLIT EXPORT — WHAT DO YOU SELL?"
	col.add_child(header)

	var info: Label = Label.new()
	_style_label(info, UITheme.WHITE_SOFT, 13)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "Video and cover are always free. Anything set to Paid goes into the scripts pack; everything free goes into the video pack."
	col.add_child(info)

	# role → the group's OptionButton (Paid=index 0, Free=index 1); several roles can share one group.
	var opt_by_role: Dictionary = {}
	var groups: Array = [
		["📜 Scripts (funscript + axis/vibe)", ["funscript", "axis", "vibe"]],
		["🖼 Images (portraits, boss/fork art, backgrounds)", ["image"]],
		["🔊 Audio (music + accents)", ["audio"]],
	]
	for g: Array in groups:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var lbl: Label = Label.new()
		_style_label(lbl, UITheme.WHITE_SOFT, 14)
		lbl.text = str(g[0])
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var opt: OptionButton = OptionButton.new()
		opt.add_item("Paid", 0)
		opt.add_item("Free", 1)
		opt.selected = 0
		row.add_child(opt)
		col.add_child(row)
		for role: String in g[1] as Array:
			opt_by_role[role] = opt

	col.add_child(HSeparator.new())
	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	_style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(overlay.queue_free)
	btn_row.add_child(cancel_btn)
	var go_btn: Button = Button.new()
	go_btn.text = "EXPORT ▸"
	_style_button(go_btn, UITheme.CYAN)
	go_btn.pressed.connect(
		func() -> void:
			var role_overrides: Dictionary = {}
			for role: String in opt_by_role:
				var opt: OptionButton = opt_by_role[role]
				role_overrides[role] = "free" if opt.selected == 1 else "paid"
			overlay.queue_free()
			# The scripts pack is always locked, so its password is asked for here.
			_ask_lock_password(_pick_split_location.bind(role_overrides))
	)
	btn_row.add_child(go_btn)
	col.add_child(btn_row)


func _pick_split_location(role_overrides: Dictionary) -> void:
	var default_name: String = _export_default_name()  # the selected rendition's name, else the base's
	var dialog: FileDialog = FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.title = "Export Split Packs (choose a base name)"
	dialog.add_filter("*.fhj", "FHJ Journey Package")
	dialog.current_file = default_name
	SettingsService.remember_browse_dir(dialog)
	dialog.file_selected.connect(
		func(path: String) -> void:
			dialog.queue_free()
			_run_split_export(path, role_overrides)
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


func _run_split_export(base_path: String, role_overrides: Dictionary) -> void:
	var folder: String = _export_folder()  # the selected rendition's folder, else the base's
	var progress: Dictionary = _show_progress_overlay("Exporting split packs…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await JourneyPackager.export_split(
		folder,
		base_path,
		role_overrides,
		func(frac: float) -> void: bar.value = frac * 100.0,
		Callable(),
		_release_choices,
		_lock_password
	)
	(progress["overlay"] as Node).queue_free()
	if bool(result.get("ok", false)):
		var lock_note: String = (
			"\n\nThe scripts pack is locked, with a password to unlock it."
			if _lock_password != ""
			else "\n\nThe scripts pack is locked. No password was set, so no copy can be unlocked."
		)
		_lock_password = ""
		_show_message(
			"Split Exported",
			(
				"Created two files:\n%s\n%s%s%s"
				% [
					str(result.get("scripts", "")).get_file(),
					str(result.get("video", "")).get_file(),
					lock_note,
					_release_summary(result),
				]
			)
		)
		_refresh_release_of_current_journey()
	else:
		_show_message("Export Failed", str(result.get("error", "Unknown error.")))


# What an export's result says about the release it made, for the "exported" message. Blank for a
# rendition, which has no revisions.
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
	if _current_journey.is_empty() or not _selected_rendition.is_empty():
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
	_style_label(hdr, UITheme.PURPLE_BRIGHT, 18)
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
	_style_label(lbl, UITheme.PURPLE_BRIGHT, 18)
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
	_style_button(_import_btn, UITheme.CYAN)
	_import_btn.pressed.connect(_on_import_pressed)
	_top_bar.add_child(_import_btn)
	_top_bar.move_child(_import_btn, _back_btn.get_index() + 1)


func _on_import_pressed() -> void:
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
# inside is its own install, offered one after another — these archives predate renditions, so there is
# no parent/overlay relationship to preserve between them.
#
# The preview, the id-collision prompt and the installer are the package flow's, reached through a
# manifest derived from the journey.json inside (see JourneyPackager.read_zip_journeys). Only the
# extraction differs.
func _open_journey_zip(zip_abs: String) -> void:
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
			_show_message(
				"Import Finished", "Went through all %d journeys in the zip." % journeys.size()
			)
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


# The same id-collision question a package import asks: the archive may hold a journey already in the
# catalogue, and overwriting or copying is the player's call.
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
			""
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
					"text": "KEEP BOTH",
					"accent": UITheme.PURPLE_BRIGHT,
					"on_press":
					_run_zip_install.bind(
						zip_abs,
						journeys,
						index,
						root,
						_unique_folder_name(str(manifest.get("name", "journey")) + " copy"),
						JourneyData.new_journey_id()
					)
				},
				{
					"text": "CANCEL",
					"accent": UITheme.PURPLE_MID,
					"on_press": _zip_import_next.bind(zip_abs, journeys, index + 1)
				},
			]
		)
		return

	_themed_modal(
		"Already Installed",
		(
			'"%s" is already in your catalogue. Replace it, or add this one as a separate copy?%s'
			% [str(collision.get("title", "")), _overwrite_caution(collision)]
		),
		[
			{
				"text": "REPLACE",
				"accent": UITheme.DANGER,
				"on_press":
				_run_zip_install.bind(
					zip_abs, journeys, index, root, str(collision.get("folder_name", "")), ""
				)
			},
			{
				"text": "KEEP BOTH",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press":
				_run_zip_install.bind(
					zip_abs,
					journeys,
					index,
					root,
					_unique_folder_name(str(manifest.get("name", "journey")) + " copy"),
					JourneyData.new_journey_id()
				)
			},
			{
				"text": "CANCEL",
				"accent": UITheme.PURPLE_MID,
				"on_press": _zip_import_next.bind(zip_abs, journeys, index + 1)
			},
		]
	)


func _run_zip_install(
	zip_abs: String, journeys: Array, index: int, root: String, folder_name: String, new_id: String
) -> void:
	var progress: Dictionary = _show_progress_overlay("Importing journey…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await JourneyPackager.install_from_zip(
		zip_abs, root, folder_name, new_id, func(frac: float) -> void: bar.value = frac * 100.0
	)
	(progress["overlay"] as Node).queue_free()
	if bool(result.get("ok", false)):
		# Same write-barrier as a package import: a save or scoreboard left in this folder points at
		# content that has just been replaced.
		JourneySaveService.delete_save(folder_name)
		ScoreboardService.clear(folder_name)
		_scan_journeys()
		_sort_and_populate()
		if journeys.size() > 1:
			_zip_import_next(zip_abs, journeys, index + 1)
		else:
			_show_message("Journey Imported", "Added to your catalogue.")
		return
	_show_message("Import Failed", str(result.get("error", "Unknown error.")))


# Reads the manifest and either rejects (corrupt / not-yet-supported package kinds) or shows the
# preview. Lean + rendition packages are 0.7.2 — refuse them clearly rather than half-installing.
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
	# A video pack (base OR rendition) carries no journey.json and always recombines via media-merge, so
	# route it by pack BEFORE the rendition-type check — a rendition's video pack is also type:rendition.
	if pack == "video":
		_import_video_pack(fhj_abs, manifest)
		return
	if str(manifest.get("type", "journey")) == "rendition":
		_import_rendition_package(fhj_abs, manifest)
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
		_show_message("Journey Imported", "Added to your catalogue." + progress_note)
	else:
		_show_message("Import Failed", str(result.get("error", "Unknown error.")))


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


# ── Rendition packages ────────────────────────────────────────────────────────


# Import an overlay package: preview it, flag whether its base is installed, then install into a folder
# the scanner groups under that base (or leaves as an orphan until the base arrives).
func _import_rendition_package(fhj_abs: String, manifest: Dictionary) -> void:
	var parent: Dictionary = JourneyPackage.find_id_collision(
		str(manifest.get("parent_id", "")), _journeys
	)
	var parent_note: String = (
		"\n\nFor base: %s" % str(parent.get("title", ""))
		if not parent.is_empty()
		else "\n\n⚠ Its base journey isn't installed — import the base first, or this overlay won't appear until you do."
	)
	var body: String = (
		"%s\nby %s\n\nAn overlay (rendition) that adds content to a base journey.%s"
		% [
			str(manifest.get("name", "Untitled")),
			str(manifest.get("author", "Unknown")),
			parent_note
		]
	)
	if str(manifest.get("pack", "full")) == "scripts":
		body += "\n\nℹ Scripts-only pack — after importing, add its companion video pack to play with video."
	_themed_modal(
		"Import Rendition",
		body,
		[
			{
				"text": "IMPORT",
				"accent": UITheme.PURPLE_BRIGHT,
				"on_press": _run_rendition_install.bind(fhj_abs, manifest)
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _run_rendition_install(fhj_abs: String, manifest: Dictionary) -> void:
	# Re-importing the same overlay overwrites its folder (matched by its own JourneyId when its base is
	# installed); otherwise it lands in a fresh folder.
	var existing: Dictionary = _find_installed_rendition(str(manifest.get("journey_id", "")))
	var folder: String = (
		str(existing.get("folder_name", ""))
		if not existing.is_empty()
		else _unique_folder_name(str(manifest.get("name", "rendition")))
	)
	# A paid (scripts-only) rendition is a bought overlay — install it edit-locked.
	var lock: bool = str(manifest.get("pack", "full")) == "scripts"
	var progress: Dictionary = _show_progress_overlay("Importing rendition…")
	var bar: ProgressBar = progress["bar"]
	var result: Dictionary = await JourneyPackager.install(
		fhj_abs, folder, "", func(frac: float) -> void: bar.value = frac * 100.0, Callable(), lock
	)
	(progress["overlay"] as Node).queue_free()
	if bool(result.get("ok", false)):
		_scan_journeys()
		_sort_and_populate()
		_show_message(
			"Rendition Imported", "Added — it appears in its base journey's VERSION list."
		)
	else:
		_show_message("Import Failed", str(result.get("error", "Unknown error.")))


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
		# A rendition's own video pack matches its installed OVERLAY (its id lives under a base's renditions,
		# not in _journeys). Give it a "title" for the merge dialogs, which are written for base journeys.
		var rend: Dictionary = _find_installed_rendition(id)
		if not rend.is_empty():
			target = rend.duplicate()
			if not target.has("title"):
				target["title"] = str(target.get("name", "rendition"))
	if target.is_empty():
		_show_message(
			"No Matching Journey",
			"This video pack belongs to a journey or rendition that isn't installed. Import its scripts pack first, then add this video pack."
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
	# Apply search + difficulty filter first, then sort the surviving subset.
	var filtered: Array = _journeys.filter(func(j: Dictionary) -> bool: return _passes_filter(j))
	var asc: bool = _sort_asc
	match _sort_field:
		"name":
			filtered.sort_custom(
				func(a: Dictionary, b: Dictionary) -> bool:
					var cmp: int = (a["title"] as String).naturalnocasecmp_to(b["title"] as String)
					return cmp < 0 if asc else cmp > 0
			)
		"duration":
			filtered.sort_custom(
				func(a: Dictionary, b: Dictionary) -> bool:
					var va: int = a["total_length_ms"]
					var vb: int = b["total_length_ms"]
					return va < vb if asc else va > vb
			)
		"actions":
			filtered.sort_custom(
				func(a: Dictionary, b: Dictionary) -> bool:
					var va: int = a["total_actions"]
					var vb: int = b["total_actions"]
					return va < vb if asc else va > vb
			)
	_populate_grid(filtered)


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


func _populate_grid(journeys: Array) -> void:
	for child in _grid.get_children():
		child.queue_free()
	# A filter that matched nothing, as opposed to a catalogue that is simply empty: the empty one gets
	# the link card below, and this label is anchored across the whole grid area, so showing both would
	# stack them on top of each other.
	var filtering: bool = journeys.size() != _journeys.size()
	_empty_lbl.text = "No journeys match your filter."
	_empty_lbl.visible = journeys.is_empty() and filtering

	# Header count — total catalogue size, or "shown OF total" while filtering.
	if _count_label != null:
		var total: int = _journeys.size()
		var shown: int = journeys.size()
		_count_label.text = (
			(tr("%d JOURNEY") % total if total == 1 else tr("%d JOURNEYS") % total)
			if shown == total
			else tr("%d OF %d") % [shown, total]
		)

	var idx: int = 0
	for journey: Dictionary in journeys:
		var card: PanelContainer = JourneyCardScene.instantiate()
		_grid.add_child(card)
		card.setup(journey)
		card.selected.connect(_on_journey_selected.bind(journey))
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


# Leaving the app for the browser is worth asking about first: the player may be somewhere they would
# rather a forum did not open, and the card sits one slot away from the journeys they meant to click.
func _confirm_open_forum() -> void:
	UISound.journey()
	_themed_modal(
		"Open the Forum?",
		(
			"This opens your browser at the community journey board, where new journeys are posted:\n\n%s"
			% FORUM_URL
		),
		[
			{"text": "OPEN FORUM", "accent": UITheme.CYAN, "on_press": _open_forum},
			{"text": "STAY HERE", "accent": UITheme.PURPLE_MID},
		]
	)


func _open_forum() -> void:
	OS.shell_open(FORUM_URL)


func _on_journey_selected(journey: Dictionary) -> void:
	UISound.journey()
	_current_journey = journey
	_populate_modal(journey)
	_open_modal()


# Fades the backdrop in and scales the panel up from 95% with a slight overshoot.
func _open_modal() -> void:
	_modal.visible = true
	_backdrop.modulate.a = 0.0
	_modal_panel.modulate.a = 0.0
	if _scoreboard_panel != null:
		_scoreboard_panel.modulate.a = 0.0
	# Wait one frame so the panel has its final size before computing the pivot.
	await get_tree().process_frame
	_modal_panel.pivot_offset = _modal_panel.size / 2.0
	_modal_panel.scale = Vector2(0.95, 0.95)
	_position_scoreboard_panel()
	var t: Tween = create_tween().set_parallel(true)
	t.tween_property(_backdrop, "modulate:a", 1.0, 0.16)
	t.tween_property(_modal_panel, "modulate:a", 1.0, 0.16)
	t.tween_property(_modal_panel, "scale", Vector2.ONE, 0.18).set_ease(Tween.EASE_OUT).set_trans(
		Tween.TRANS_BACK
	)
	if _scoreboard_panel != null:
		t.tween_property(_scoreboard_panel, "modulate:a", 1.0, 0.16)


# Fades + shrinks the modal out, then hides it and resets the transform.
func _close_modal() -> void:
	if not _modal.visible:
		return
	var t: Tween = create_tween().set_parallel(true)
	t.tween_property(_backdrop, "modulate:a", 0.0, 0.12)
	t.tween_property(_modal_panel, "modulate:a", 0.0, 0.12)
	t.tween_property(_modal_panel, "scale", Vector2(0.96, 0.96), 0.12)
	if _scoreboard_panel != null:
		t.tween_property(_scoreboard_panel, "modulate:a", 0.0, 0.12)
	await t.finished
	_modal.visible = false
	_modal_panel.scale = Vector2.ONE
	_modal_panel.modulate.a = 1.0
	_backdrop.modulate.a = 1.0


# ---------------------------------------------------------------------------
# Detail modal
# ---------------------------------------------------------------------------


# Sizes the detail modal to fill most of the window (capped), floored at its old minimum — so larger
# journeys scroll far less. Reserves room on the RIGHT for the high-score panel and shifts the modal left
# so the modal + scoreboard sit centred as a group (the scoreboard is glued to the modal's right edge).
# Recomputed on window resize.
func _apply_modal_size() -> void:
	var vp: Vector2 = get_viewport_rect().size
	var reserve: float = SCOREBOARD_PANEL_W + SCOREBOARD_PANEL_GAP
	var w: int = maxi(MODAL_MIN_WIDTH, mini(1600, int(vp.x * 0.92) - int(reserve)))
	var h: int = maxi(MODAL_MIN_HEIGHT, mini(1040, int(vp.y * 0.92)))
	_modal_panel.custom_minimum_size = Vector2(w, h)
	# The cover grows with the modal (a share of its width), floored at the old size and capped so the
	# details column still has room.
	_cover_img.custom_minimum_size = Vector2(clampi(int(w * 0.34), MODAL_COVER_W, 560), 0)
	if _carousel != null:
		_carousel.custom_minimum_size = Vector2(
			clampi(int(w * MODAL_CAROUSEL_SHARE), MODAL_COVER_W, MODAL_CAROUSEL_MAX_W), 0
		)
	# Move the modal's centre-anchor left by half the reserved width so the pair is balanced on screen.
	var shift: float = 0.5 - (reserve * 0.5) / maxf(1.0, vp.x)
	_modal_panel.anchor_left = shift
	_modal_panel.anchor_right = shift


func _populate_modal(journey: Dictionary) -> void:
	# A journey opens on its base, so the page starts in the journey's own style.
	_selected_rendition = {}
	_dress_page()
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
		_details_col.move_child(tag_row, _modal_diff.get_index() + 1)

	_set_modal_desc(str(journey.get("description", "")), journey)

	_set_modal_cover(str(journey.get("cover_path", "")))

	# Stats + the round/fork/shop list — recomputed on VERSION change (base ⊕ rendition when one's picked).
	_update_node_view(journey)

	# Rendition (overlay) version picker — only when this base has installed renditions.
	_refresh_rendition_selector(journey)

	# Reflect the base's lock on the EDIT button (the selector just reset the selection to Base).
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


# Lazily builds the floating scoreboard panel (a styled card with a header and a
# scrollable content column) as a sibling of the modal panel under DetailModal.
func _ensure_scoreboard_panel() -> void:
	if _scoreboard_panel != null:
		return
	_scoreboard_panel = PanelContainer.new()
	_scoreboard_panel.name = "ScoreboardPanel"
	_scoreboard_panel.custom_minimum_size = Vector2(SCOREBOARD_PANEL_W, 0)
	_scoreboard_panel.draw.connect(_draw_over_page_panel.bind(_scoreboard_panel))
	_dress_scoreboard_panel()

	_scoreboard_content = VBoxContainer.new()
	_scoreboard_content.add_theme_constant_override("separation", 6)
	_scoreboard_content.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_scoreboard_panel.add_child(_scoreboard_content)

	_modal.add_child(_scoreboard_panel)


# The scoreboard's panel in the app's own look.
func _plain_scoreboard_box() -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.PANEL_BG
	s.border_color = UITheme.PURPLE_BRIGHT
	s.border_width_left = BORDER_WIDTH
	s.border_width_right = BORDER_WIDTH
	s.border_width_top = BORDER_WIDTH
	s.border_width_bottom = BORDER_WIDTH
	s.corner_radius_top_left = 4
	s.corner_radius_top_right = 4
	s.corner_radius_bottom_left = 4
	s.corner_radius_bottom_right = 4
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 20
	s.content_margin_bottom = 20
	return s


# Rebuilds the floating HIGH SCORES panel from the journey's recorded runs
# (ranked by score). Called each modal open and after the player clears the board.
func _populate_scoreboard(journey: Dictionary) -> void:
	_ensure_scoreboard_panel()
	for child in _scoreboard_content.get_children():
		child.queue_free()

	var folder: String = journey.get("folder_name", "")
	var runs: Array = ScoreboardService.read_runs(folder)

	# Header: title + a Clear button (only when there's something to clear).
	var hdr: HBoxContainer = HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	var title: Label = Label.new()
	title.text = "HIGH SCORES"
	title.uppercase = true
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", _page_look.text)
	title.add_theme_font_size_override("font_size", 13)
	StyleFiles.give_heading_font(title, _page_look)
	hdr.add_child(title)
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
	_scoreboard_content.add_child(hdr_line)

	if runs.is_empty():
		var empty: Label = Label.new()
		empty.text = "No runs yet — play it!"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", _page_look.quiet_words(UITheme.PURPLE_TEXT))
		empty.add_theme_font_size_override("font_size", 11)
		_scoreboard_content.add_child(empty)
	else:
		for i in runs.size():
			_scoreboard_content.add_child(_make_score_row(i + 1, runs[i]))


# Places the scoreboard panel against the modal panel's right edge, matching its
# height. Driven by the modal panel's item_rect_changed (so it tracks every
# layout/centre pass), plus viewport resize and the initial open.
func _position_scoreboard_panel() -> void:
	if _scoreboard_panel == null or not _modal.visible:
		return
	_scoreboard_panel.custom_minimum_size = Vector2(SCOREBOARD_PANEL_W, _modal_panel.size.y)
	_scoreboard_panel.size = Vector2(SCOREBOARD_PANEL_W, _modal_panel.size.y)
	_scoreboard_panel.position = (
		_modal_panel.position + Vector2(_modal_panel.size.x + SCOREBOARD_PANEL_GAP, 0.0)
	)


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
		row.add_child(continued_lbl)

	if bool(run.get("assisted", false)):
		var assisted_lbl: Label = Label.new()
		assisted_lbl.text = "ASSISTED"
		assisted_lbl.add_theme_color_override(
			"font_color", _page_look.quiet_words(UITheme.TEXT_HINT)
		)
		assisted_lbl.add_theme_font_size_override("font_size", 11)
		row.add_child(assisted_lbl)

	var date_lbl: Label = Label.new()
	date_lbl.text = _format_short_date(str(run.get("date", "")))
	date_lbl.custom_minimum_size = Vector2(56, 0)
	date_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	date_lbl.add_theme_color_override("font_color", _page_look.quiet_words(UITheme.TEXT_HINT))
	date_lbl.add_theme_font_size_override("font_size", 11)
	row.add_child(date_lbl)

	return row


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
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = "Clear Run History"
	dialog.dialog_text = tr('Clear all recorded runs for "%s"?\n\nThis cannot be undone.') % title
	dialog.ok_button_text = "CLEAR"
	dialog.get_ok_button().add_theme_color_override("font_color", UITheme.DANGER)
	dialog.confirmed.connect(
		func() -> void:
			ScoreboardService.clear(_current_journey.get("folder_name", ""))
			_populate_scoreboard(_current_journey)
			dialog.queue_free()
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()


# Builds a "VERSION" dropdown (Base + each installed rendition) in the detail column when this journey
# has renditions, and clears the current selection. Removes any prior row first (idempotent per modal).
# Fills the stats row + the round/fork/shop/storyboard list for `journey`. Split out of _populate_modal
# so the VERSION picker can recompute it for a composed base⊕rendition without rebuilding the whole modal.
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
# with a meta flag so it's idempotent across modal refreshes / version swaps.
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


# Recomputes the node view for the current VERSION selection: the composed base⊕rendition when a
# rendition is picked (via compose_play_journey, which rebuilds the catalogue lists), else the base.
# The ordered rendition folders to compose for the current VERSION selection (the selected rendition's full
# ancestor chain, base-ward). Empty when Base is selected. Falls back to [folder] for older summaries.
func _selected_chain() -> Array:
	if _selected_rendition.is_empty():
		return []
	var chain: Array = _selected_rendition.get("chain_folders", [])
	if not chain.is_empty():
		return chain
	var f: String = str(_selected_rendition.get("folder", ""))
	return [f] if f != "" else []


# Sets the detail-modal cover image from a cover_path (blank / unreadable → no cover).
func _set_modal_cover(cover_path: String) -> void:
	var img: Image = JourneyData.load_image_smart(cover_path)
	_cover_img.texture = ImageTexture.create_from_image(img) if img else null


# Sets the detail-modal description, hiding the label when empty. Shared by the initial populate and the
# VERSION swap (a rendition shows its own description, falling back to the base's).
# `journey` is the catalogue entry the page shows; its links to an earlier part and to sequels are listed
# under the description.
func _set_modal_desc(desc: String, journey: Dictionary = _current_journey) -> void:
	var links: String = _sequel_lines(journey)
	var text: String = desc
	if links != "":
		text = links if desc == "" else desc + "\n\n" + links
	_modal_desc.text = text
	_modal_desc.visible = text != ""


# What a journey's page says about the journeys it belongs with: the one it continues (installed or
# not), and each installed journey that continues it. Blank for a journey with neither.
func _sequel_lines(journey: Dictionary) -> String:
	var lines: PackedStringArray = PackedStringArray()
	var link: Dictionary = journey.get("sequel_link", {})
	if JourneySequel.has_link(link):
		var earlier: Dictionary = JourneySequel.earlier_part(link, _journeys)
		if earlier.is_empty():
			lines.append("Continues: %s (not installed)" % str(link.get("name", "")))
		else:
			lines.append("Continues: %s" % str(earlier.get("title", link.get("name", ""))))
	for sequel: Dictionary in JourneySequel.sequels_of(
		str(journey.get("journey_id", "")), _journeys
	):
		lines.append("Sequel: %s" % str(sequel.get("title", "")))
	return "\n".join(lines)


# The soft edit-lock state of whatever's selected — the rendition when one's picked in VERSION, else the
# base journey. Drives the EDIT and EXPORT gates (both target the same selection).
func _selection_locked() -> bool:
	return (
		bool(_selected_rendition.get("locked", false))
		if not _selected_rendition.is_empty()
		else bool(_current_journey.get("locked", false))
	)


# When editing a rendition that stacks on other renditions, ghost the composed base + ancestor chain in the
# builder (via rendition_over) so its anchors resolve and its ParentId is preserved on save. Returns false
# (and explains why) if the ancestor chain won't compose. A rendition anchored straight to the base composes
# nothing and returns true — the builder's base-only ghost path handles it.
func _setup_rendition_ancestors_for_edit() -> bool:
	var chain: Array = _selected_chain()  # [..ancestors.., self]
	if chain.size() <= 1:
		JourneyBuilder.rendition_over = {}  # parent is the base — nothing to compose
		return true
	var ancestors: Array = chain.slice(0, chain.size() - 1)
	JourneyBuilder.rendition_over = JourneyScanner.rendition_over_handoff(
		_current_journey, ancestors, _rendition_by_id(str(_selected_rendition.get("parent_id", "")))
	)
	if JourneyBuilder.rendition_over.is_empty():
		_show_message(
			"Can't Edit That",
			"This rendition builds on another rendition that didn't compose cleanly. Fix the parent rendition first."
		)
		return false
	return true


# An installed rendition of the current base, by its JourneyId ({} if none).
func _rendition_by_id(journey_id: String) -> Dictionary:
	for r: Dictionary in _current_journey.get("renditions", []):
		if str(r.get("journey_id", "")) == journey_id:
			return r
	return {}


# Reflect the soft edit-lock on the EDIT button for whatever's selected (base or a rendition): swap in a
# 🔒 label + hover cue. Left clickable — the click explains why (see _show_locked_message).
func _refresh_edit_lock() -> void:
	var locked: bool = _selection_locked()
	_edit_btn.text = "🔒 LOCKED" if locked else _edit_btn_base_text
	_edit_btn.tooltip_text = "🔒 Locked by its creator — can't be edited" if locked else ""
	# New renditions key off the BASE's lock, whatever VERSION is selected (see _on_rendition_pressed).
	if _rendition_btn != null:
		var base_locked: bool = bool(_current_journey.get("locked", false))
		_rendition_btn.text = "🔒 RENDITION" if base_locked else "＋  RENDITION"
		_rendition_btn.tooltip_text = (
			"🔒 Locked by its creator — renditions can't be built on it" if base_locked else ""
		)


func _update_node_view_for_selection() -> void:
	_refresh_edit_lock()  # base vs the selected rendition may differ in lock state
	_refresh_rend_resume_button()  # a Part-1 carryover may continue into the newly selected rendition
	# Show the selected rendition's OWN cover + description when it has them, else fall back to the base's.
	var base_cover: String = str(_current_journey.get("cover_path", ""))
	var base_desc: String = str(_current_journey.get("description", ""))
	if _selected_rendition.is_empty():
		_set_modal_cover(base_cover)
		_set_modal_desc(base_desc)
		_update_node_view(_current_journey)
		return
	var rend_cover: String = str(_selected_rendition.get("cover_path", ""))
	var rend_desc: String = str(_selected_rendition.get("description", ""))
	_set_modal_cover(rend_cover if rend_cover != "" else base_cover)
	_set_modal_desc(rend_desc if rend_desc != "" else base_desc)
	var composed: Dictionary = JourneyScanner.compose_play_journey(
		str(_current_journey.get("folder", "")),
		str(_current_journey.get("folder_name", "")),
		_selected_chain()
	)
	_update_node_view(composed if not composed.is_empty() else _current_journey)


func _refresh_rendition_selector(journey: Dictionary) -> void:
	_selected_rendition = {}
	_rend_delete_btn = null
	_refresh_rend_resume_button()  # drop any stale Part-2 button from the previously shown journey
	var rends: Array = journey.get("renditions", [])
	if rends.is_empty():
		# No versions to choose between: the plain cover, as before.
		_carousel.visible = false
		_carousel.set_entries([], 0)
		_carousel.set_side_control(null)
		_cover_img.visible = true
		return

	# One card per version, the base first. A rendition without a cover of its own borrows the base's,
	# muted, so it still reads as that journey without pretending to be identical.
	var base_cover: String = str(journey.get("cover_path", ""))
	var entries: Array = [{"label": "Base", "cover_path": base_cover, "dimmed": false}]
	for r: Dictionary in rends:
		var own: String = str(r.get("cover_path", ""))
		(
			entries
			. append(
				{
					"label": str(r.get("name", "Rendition")),
					"cover_path": own if own != "" else base_cover,
					"dimmed": own == "",
				}
			)
		)
	_carousel.set_entries(entries, 0)

	# Delete the selected rendition (base journeys are untouched). Hidden while "Base" is centred.
	var del_btn: Button = Button.new()
	del_btn.text = "🗑"
	del_btn.tooltip_text = "Delete this rendition"
	_style_page_button(del_btn, UITheme.MAGENTA, _page_look.second)
	del_btn.visible = false
	del_btn.pressed.connect(_confirm_delete_rendition)
	_carousel.set_side_control(del_btn)
	_rend_delete_btn = del_btn

	_cover_img.visible = false
	_carousel.visible = true


# The carousel centred a different version. Index 0 = base; otherwise the rendition summary.
func _on_carousel_selected(idx: int) -> void:
	var rends: Array = _current_journey.get("renditions", [])
	_selected_rendition = {} if idx <= 0 or idx > rends.size() else (rends[idx - 1] as Dictionary)
	if _rend_delete_btn != null:
		_rend_delete_btn.visible = idx != 0
	# A rendition with a style of its own shows the page in it.
	_dress_page()
	_update_node_view_for_selection()
	_populate_scoreboard(_current_journey)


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
	_bypass_version_gate = false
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
	UISound.start_journey()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Internal: starts a fresh journey without any save-overwrite check. Used by
# both the new-run path (after the user confirms overwrite) and the fallback
# path when a save is unreadable.
func _on_play_pressed_unguarded() -> void:
	var play_journey: Dictionary
	if _selected_rendition.is_empty():
		JourneySaveService.delete_save(_current_journey.get("folder_name", ""))
		play_journey = JourneyScanner.parse_graph(
			_current_journey.get("folder", ""), _current_journey.get("folder_name", "")
		)
	else:
		play_journey = _prepare_rendition_run()
		if play_journey.is_empty():
			return  # load/compose error already surfaced
	GameState.StartJourney(play_journey)
	UISound.start_journey()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Confirm-then-delete the selected rendition, and every rendition built on it. The base journey is untouched.
func _confirm_delete_rendition() -> void:
	if _selected_rendition.is_empty():
		return
	var name: String = str(_selected_rendition.get("name", "this rendition"))
	var body: String = (
		'Delete the rendition "%s"?\n\nIt and its saved progress are removed. The base journey is untouched. This can\'t be undone.'
		% name
	)
	var dependents: Array = JourneyScanner.renditions_built_on(
		_current_journey.get("renditions", []), str(_selected_rendition.get("folder", ""))
	)
	if not dependents.is_empty():
		body += (
			"\n\n⚠ %s built on it will be deleted too — they can't play without it:\n%s"
			% [_rendition_count_text(dependents), _rendition_name_list(dependents)]
		)
	_themed_modal(
		"Delete Rendition",
		body,
		[
			{"text": "DELETE", "accent": UITheme.MAGENTA, "on_press": _do_delete_rendition},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _do_delete_rendition() -> void:
	if _selected_rendition.is_empty():
		return
	var rend: Dictionary = _selected_rendition
	var base_folder_name: String = str(_current_journey.get("folder_name", ""))
	var dependents: Array = JourneyScanner.renditions_built_on(
		_current_journey.get("renditions", []), str(rend.get("folder", ""))
	)
	for dependent: Dictionary in dependents:
		_delete_rendition_files(dependent, base_folder_name)
	_delete_rendition_files(rend, base_folder_name)
	# Rescan, then keep the detail modal open by re-finding the base and rebuilding its VERSION list.
	var base_id: String = str(_current_journey.get("journey_id", ""))
	_selected_rendition = {}
	_scan_journeys()
	_sort_and_populate()
	for j: Dictionary in _journeys:
		if str(j.get("journey_id", "")) == base_id:
			_current_journey = j
			_refresh_rendition_selector(j)
			_update_node_view_for_selection()
			break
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


# Feature #5: the composed entry node a Part-1 carryover resumes INTO for the currently selected rendition,
# or "" when there's no rendition selected, no carryover for the base, or this rendition doesn't extend the
# ending the player reached (precise match — see JourneyRendition.resume_entry).
func _rendition_resume_entry() -> String:
	if _selected_rendition.is_empty():
		return ""
	var base_id: String = str(_current_journey.get("journey_id", ""))
	if base_id == "":
		return ""
	var carry: Dictionary = JourneySaveService.read_carryover(base_id)
	if carry.is_empty():
		return ""
	var delta: Dictionary = JourneyScanner.load_rendition_delta(
		str(_selected_rendition.get("folder", ""))
	)
	return JourneyRendition.resume_entry(
		delta.get("anchors", []), str(carry.get("reached_node", ""))
	)


# Adds/removes the "RESUME PART 2" button to match the VERSION selection. Called whenever the selection
# changes (base ↔ a rendition), so the button only shows when a Part-1 carryover actually continues into
# the selected rendition.
func _refresh_rend_resume_button() -> void:
	_refresh_continue_button()
	_refresh_convert_button()
	var can_resume: bool = _rendition_resume_entry() != ""
	if can_resume:
		if _rend_resume_btn == null:
			_rend_resume_btn = Button.new()
			_rend_resume_btn.text = "▶  RESUME PART 2"
			_style_page_button(_rend_resume_btn, UITheme.CYAN, _page_look.accent)
			_rend_resume_btn.pressed.connect(_on_rend_resume_pressed)
			var action_row: HBoxContainer = _play_btn.get_parent()
			action_row.add_child(_rend_resume_btn)
			action_row.move_child(_rend_resume_btn, _play_btn.get_index())
			UISound.mute_button(_rend_resume_btn)
	elif _rend_resume_btn != null:
		_rend_resume_btn.queue_free()
		_rend_resume_btn = null


# ── Converting a rendition into an ordinary journey ──────────────────────────
# Renditions are being retired. One picked in VERSION can be turned into a sequel or into a journey
# merged with its base (RenditionConverter). The base is never changed, and the rendition stays until the
# player removes it.


# Adds or removes the CONVERT button to match the VERSION selection: it is there for a rendition.
func _refresh_convert_button() -> void:
	if _convert_btn != null:
		_convert_btn.queue_free()
		_convert_btn = null
	if _selected_rendition.is_empty():
		return
	_convert_btn = Button.new()
	_convert_btn.text = "⇄  CONVERT"
	_convert_btn.tooltip_text = "Renditions are being retired. Turn this one into an ordinary journey: a sequel, or a journey merged with its base. The base is not changed."
	_style_page_button(_convert_btn, UITheme.CYAN, _page_look.accent)
	_convert_btn.pressed.connect(_on_convert_pressed)
	(_play_btn.get_parent() as HBoxContainer).add_child(_convert_btn)
	UISound.mute_button(_convert_btn)


# What the selected rendition would become, from the files as they are: RenditionConverter.fit's
# result, or {} when the base or the rendition cannot be read.
func _fit_of_the_selected_rendition() -> Dictionary:
	var base: Dictionary = JourneyScanner._read_raw_json(str(_current_journey.get("folder", "")))
	var rendition: Dictionary = JourneyScanner._read_raw_json(
		str(_selected_rendition.get("folder", ""))
	)
	if base.is_empty() or rendition.is_empty():
		return {}
	return RenditionConverter.fit(base, rendition, _selected_chain().size() > 1)


func _on_convert_pressed() -> void:
	if _selected_rendition.is_empty():
		return
	var fitted: Dictionary = _fit_of_the_selected_rendition()
	if fitted.is_empty():
		_show_message("Can't Convert", "The base journey or the rendition could not be read.")
		return
	_themed_modal(
		"Convert Rendition",
		(
			'Renditions are being retired. "%s" can be turned into an ordinary journey that plays without them.\n\n%s\n\nThe base journey is not changed, and the rendition stays until you remove it.'
			% [str(_selected_rendition.get("name", "")), RenditionConverter.describe(fitted)]
		),
		[
			{
				"text": "CONVERT",
				"accent": UITheme.CYAN,
				"on_press": _run_conversion.bind(str(fitted["fit"]))
			},
			{"text": "CANCEL", "accent": UITheme.PURPLE_MID},
		]
	)


func _run_conversion(expected_fit: String) -> void:
	var rendition: Dictionary = _selected_rendition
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
		_selected_chain(),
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


# The key a rendition's composed runs keep their save and scoreboard under.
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
				"%s\n\nThe rendition can't be removed yet: %s built on it and would stop working.\n%s\n\nConvert those first, then delete this one."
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
				"on_press": _remove_the_converted.bind(rendition)
			},
			{
				"text": "KEEP IT FOR NOW",
				"accent": UITheme.PURPLE_MID,
				"on_press": _rescan_keeping_the_open_journey
			},
		]
	)


# Removes the rendition that was converted: that one, whatever VERSION shows by now.
func _remove_the_converted(rendition: Dictionary) -> void:
	_selected_rendition = rendition
	_do_delete_rendition()


# Reads the catalogue again (a journey was just added) and keeps the open journey's page as it is.
func _rescan_keeping_the_open_journey() -> void:
	var open_id: String = str(_current_journey.get("journey_id", ""))
	# By folder: a rendition from before ids existed has a blank one.
	var selected_folder: String = str(_selected_rendition.get("folder", ""))
	_scan_journeys()
	_sort_and_populate()
	for journey: Dictionary in _journeys:
		if str(journey.get("journey_id", "")) != open_id:
			continue
		_current_journey = journey
		# The selection is an entry of the old scan; find the same rendition in the new one.
		for rendition: Dictionary in journey.get("renditions", []):
			if selected_folder != "" and str(rendition.get("folder", "")) == selected_folder:
				_selected_rendition = rendition
		break


# ── Continuing a sequel from the earlier journey ──────────────────────────────


# The player's last finished run of the journey the open one continues, or {} when the open journey is
# not a sequel, a rendition is selected, or there is no such run.
func _finished_run_to_continue_from() -> Dictionary:
	if _current_journey.is_empty() or not _selected_rendition.is_empty():
		return {}
	var link: Dictionary = _current_journey.get("sequel_link", {})
	if not JourneySequel.has_link(link):
		return {}
	return JourneySaveService.read_carryover(str(link["id"]))


# Adds or removes "▶ CONTINUE FROM <earlier journey>" beside PLAY, to match the journey shown.
func _refresh_continue_button() -> void:
	if _continue_btn != null:
		_continue_btn.queue_free()
		_continue_btn = null
	if _finished_run_to_continue_from().is_empty():
		return
	var link: Dictionary = _current_journey.get("sequel_link", {})
	var earlier: Dictionary = JourneySequel.earlier_part(link, _journeys)
	_continue_btn = Button.new()
	_continue_btn.text = (
		"▶  CONTINUE FROM %s" % str(earlier.get("title", link.get("name", ""))).to_upper()
	)
	_continue_btn.tooltip_text = "Start this journey with what you finished the earlier one with. Your run is marked CONTINUED on the scoreboard."
	_style_page_button(_continue_btn, UITheme.CYAN, _page_look.accent)
	_continue_btn.pressed.connect(_on_continue_pressed)
	var action_row: HBoxContainer = _play_btn.get_parent()
	action_row.add_child(_continue_btn)
	action_row.move_child(_continue_btn, _play_btn.get_index())
	UISound.mute_button(_continue_btn)


# Starts the open sequel at its START with what its author chose to carry over from the player's last
# finished run of the earlier journey (JourneySequel.carried_start). The finished run is not used up:
# it can be continued from again, and a fresh PLAY ignores it.
func _on_continue_pressed() -> void:
	if not _bypass_version_gate and not _app_supports_current():
		_warn_version_then(_on_continue_pressed)
		return
	_bypass_version_gate = false
	# A continued run is a new run, so it replaces a saved one. Ask first, as PLAY does.
	var folder_name: String = _current_journey.get("folder_name", "")
	if JourneySaveService.has_save(folder_name):
		var dialog: ConfirmationDialog = ConfirmationDialog.new()
		dialog.title = "Start a New Run?"
		dialog.dialog_text = (
			tr(
				'You have a saved run for "%s". Continuing from the earlier journey starts a new run and permanently deletes that save.\n\nUse the Resume button instead to go on where you left off.'
			)
			% str(_current_journey.get("title", "this journey"))
		)
		dialog.ok_button_text = "DELETE SAVE & CONTINUE"
		dialog.cancel_button_text = "CANCEL"
		dialog.get_ok_button().add_theme_color_override("font_color", UITheme.DANGER)
		dialog.confirmed.connect(_start_continued_run)
		dialog.canceled.connect(func() -> void: dialog.queue_free())
		add_child(dialog)
		dialog.popup_centered()
		return
	_start_continued_run()


# Starts the sequel exactly as PLAY does, and hands GameLoop what to give the run before its first node
# loads ("_carried_start"). A start, not a resume: the START node is entered as on any fresh run, and
# the score, items and effects begin clean before the carried ones are added.
func _start_continued_run() -> void:
	var finished_run: Dictionary = _finished_run_to_continue_from()
	JourneySaveService.delete_save(_current_journey.get("folder_name", ""))
	var play_journey: Dictionary = JourneyScanner.parse_graph(
		_current_journey.get("folder", ""), _current_journey.get("folder_name", "")
	)
	if not finished_run.is_empty():
		GameState.set_meta(
			"_carried_start",
			JourneySequel.carried_start(
				finished_run, _current_journey.get("sequel_link", {}), play_journey
			)
		)
		GameState.set_meta("_continued_run", true)
	GameState.StartJourney(play_journey)
	UISound.start_journey()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Feature #5: start the selected rendition seeded with the base's Part-1 carryover, jumping straight to the
# rendition's attach point (the sequel's entry) so Part 1 isn't replayed. Coins / score / items / flags /
# counters carry over. The carryover is consumed when the Part-2 run COMPLETES (see GameLoop), so bailing
# out early lets you retry from Part 1, but finishing the sequel retires "Resume Part 2".
func _on_rend_resume_pressed() -> void:
	if not _bypass_version_gate and not _app_supports_current():
		_warn_version_then(_on_rend_resume_pressed)
		return
	_bypass_version_gate = false
	var entry: String = _rendition_resume_entry()
	var base_id: String = str(_current_journey.get("journey_id", ""))
	var carry: Dictionary = JourneySaveService.read_carryover(base_id)
	if entry == "" or carry.is_empty():
		return  # carryover vanished or the rendition changed between open and click
	var play_journey: Dictionary = _prepare_rendition_run()  # composes + isolates the run's save folder
	if play_journey.is_empty():
		return  # compose error already surfaced
	# Resume position = the sequel's attach point, not Part 1's ending.
	carry["current_node"] = entry
	GameState.LoadFromSave(play_journey, carry)  # restores flags / counters / position into the composed graph
	CoinService.SetBalance(int(carry.get("coins", 0)))
	ScoreService.LoadFromSave(
		{"score": carry.get("score", 0), "strokes": carry.get("total_actions", 0)}
	)
	# The composed journey's own items are loaded first, or the custom ones would be dropped as unknown.
	InventoryService.LoadJourneyItems(play_journey.get("items", []))
	InventoryService.LoadFromSave(carry.get("inventory", []) as Array)
	# Part 2 lists its own rounds and route: without this the end screen would number its rounds along
	# whatever names and trail the last run in this session left behind.
	GameState.set_meta("_round_names", PackedStringArray())
	GameState.set_meta("_route_trail", [])
	GameState.set_meta("_resuming", true)  # handshake: GameLoop keeps the seeded state instead of Reset()
	UISound.start_journey()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Composes the selected rendition onto its base into a play-ready journey, isolated from the base's
# save/scoreboard by a distinct folder_name key. Returns {} (after showing a message) when the base or
# rendition can't load, or the overlay doesn't fit the installed base (break-loudly).
func _prepare_rendition_run() -> Dictionary:
	var play_journey: Dictionary = JourneyScanner.compose_play_journey(
		_current_journey.get("folder", ""),
		_current_journey.get("folder_name", ""),
		_selected_chain()
	)
	if play_journey.is_empty():
		_show_message("Couldn't Load", "Failed to load the rendition or its base journey.")
		return {}
	var errors: Array = play_journey.get("compose_errors", [])
	if not errors.is_empty():
		_show_message("Rendition Doesn't Fit", _compose_error_summary(errors))
		return {}
	# Isolate this run's save + scoreboard from the base (both key off folder_name), and label it.
	var run_key: String = JourneyData.sanitize_folder_name(
		(
			str(_current_journey.get("folder_name", ""))
			+ "__rend_"
			+ str(_selected_rendition.get("folder_name", ""))
		)
	)
	play_journey["folder_name"] = run_key
	play_journey["title"] = (
		str(play_journey.get("title", "")) + " — " + str(_selected_rendition.get("name", ""))
	)
	JourneySaveService.delete_save(run_key)
	return play_journey


# Human summary of compose break-loudly errors — the overlay references base content that's gone or
# conflicts, usually because the installed base changed since the rendition was authored.
func _compose_error_summary(errors: Array) -> String:
	var kinds: Array = []
	for e: Dictionary in errors:
		kinds.append(str(e.get("kind", "?")))
	return (
		"This add-on doesn't fit the installed base — the base may have changed since the add-on was made.\n\nIssues: %s"
		% ", ".join(kinds)
	)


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
	var paths: Array = fork.get("paths", [])
	var fork_title: String = fork.get("title", "")
	if fork_title != "":
		fork_lbl.text = tr("⑂  FORK: %s  (%d PATHS)") % [fork_title.to_upper(), paths.size()]
	else:
		fork_lbl.text = tr("⑂  FORK  (%d PATHS)") % paths.size()
	fork_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fork_lbl.add_theme_color_override("font_color", _page_look.accent_words(UITheme.MAGENTA))
	fork_lbl.add_theme_font_size_override("font_size", 11)
	fork_row.add_child(fork_lbl)
	var fork_id: String = str(fork.get("id", ""))
	list.add_child(_maybe_blur(_indent_wrap(fork_row, indent), fork_id))

	# Each path
	for pi: int in paths.size():
		var path: Dictionary = paths[pi]
		var path_name: String = path.get("name", "Path %d" % (pi + 1))

		# Path header
		var path_row: HBoxContainer = HBoxContainer.new()
		path_row.add_theme_constant_override("separation", 8)
		var path_lbl: Label = Label.new()
		path_lbl.text = tr("▸  PATH %d: %s") % [pi + 1, path_name.to_upper()]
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
