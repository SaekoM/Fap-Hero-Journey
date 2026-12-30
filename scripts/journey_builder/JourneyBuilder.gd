class_name JourneyBuilder
extends Control

# ---------------------------------------------------------------------------
# JourneyBuilder.gd  –  Create and save custom journeys
# Users fill out journey metadata, add rounds by picking funscript + video
# files via OS file dialog or drag-and-drop. The folder structure is built
# automatically under user://journeys/ and all files are copied in.
# ---------------------------------------------------------------------------

# All shared colors and style helpers live in `UITheme` (autoload). See
# Globals/UITheme.gd. Local references use UITheme.<COLOR_NAME> / UITheme.style_*.

const TOP_BAR_HEIGHT: int = UITheme.HEADER_HEIGHT
# The top bar's buttons: words only, in three groups (view, tools, file) with a rule between groups.
const TOOLBAR_PAD_X: int = 10
const TOOLBAR_PAD_Y: int = 8
const TOOLBAR_GAP: int = 4
const TOOLBAR_RULE_HEIGHT: int = 24
const TOOLBAR_RULE_ROOM: int = 13  # the rule itself and the room either side of it
const DRAFT_NOTE_SIZE: int = 12

# Journeys root is configurable via Options → Journey Storage Location.
# Always read via SettingsService.get_journeys_dir() so a path change takes
# effect on the next save without restarting the scene.

# Difficulty list and file-extension sets live in JourneyData (canonical schema).
# Referenced here as JourneyData.DIFFICULTIES / JourneyData.IMAGE_EXTENSIONS etc.

# Codec/pixel-format probing, the transcode-need decision, and the actual ffmpeg
# encode live in MediaPoolService (shared with the randomizer library). This file
# owns only the graph walk that builds the plan and the save-progress modal.

const OptionsScene = preload("res://scenes/options/Options.tscn")

# ── Save error / copy result cause codes ────────────────────────────────────
# Every SaveError flowing through _show_save_error_modal carries one of these
# in its `cause` field, and every _copy_file_chunked result carries one in
# its `reason` field. Centralised as constants so typos surface at parse time
# (string-literal mismatches in match statements silently fall through to the
# default arm otherwise) and the full taxonomy is easy to grep.
const CAUSE_BAD_NAME: String = "bad_name"
const CAUSE_NAME_COLLISION: String = "name_collision"
const CAUSE_MISSING_SOURCE: String = "missing_source"
const CAUSE_NO_ROUNDS: String = "no_rounds"
const CAUSE_STORYBOARD_EMPTY: String = "storyboard_empty"
const CAUSE_ITEM_INVALID: String = "item_invalid"
const CAUSE_FORK_UNDERFILLED: String = "fork_underfilled"
const CAUSE_FFMPEG_MISSING: String = "ffmpeg_missing"
const CAUSE_CANCELLED: String = "cancelled"
const CAUSE_SRC_UNREADABLE: String = "src_unreadable"
const CAUSE_DST_UNWRITABLE: String = "dst_unwritable"
const CAUSE_TRANSCODE_FAILED: String = "transcode_failed"
const CAUSE_TRIM_INVALID: String = "trim_invalid"
const CAUSE_UNKNOWN_COPY_ERROR: String = "unknown_copy_error"
# Graph-editor structural causes (L4 validation).
const CAUSE_NO_START: String = "no_start"
const CAUSE_DANGLING_EDGE: String = "dangling_edge"
const CAUSE_CYCLE: String = "cycle"
const CAUSE_UNREACHABLE: String = "unreachable"
const CAUSE_AFTERCARE_IN_JOURNEY: String = "aftercare_in_journey"
const CAUSE_SEQUEL_START_GONE: String = "sequel_start_gone"
const CAUSE_LOOP_UNSATISFIABLE: String = "loop_unsatisfiable"
const CAUSE_LOOP_UNPAIRED: String = "loop_unpaired"
const CAUSE_STORY_TEXT_UNREAD: String = "story_text_unread"
const CAUSE_SETTING_MISSING: String = "setting_missing"
const CAUSE_SETTING_EMPTY: String = "setting_empty"
const CAUSE_SETTING_UNUSED: String = "setting_unused"
# Issues raised by the last presave pass that did NOT block it — reported once the save succeeds.
var _pending_save_warnings: Array = []
const CAUSE_SETTING_MEDIA_MISSING: String = "setting_media_missing"
# A mini-game's own picture is stored still, no larger than this.
const GAME_IMAGE_CAP: Vector2i = Vector2i(1024, 1024)
# A style's panel picture is stored no larger than this: it lies behind panels, tiled or stretched.
const STYLE_PICTURE_CAP: Vector2i = Vector2i(1024, 1024)
# What a mini-game's picture may be. A GIF keeps its first frame.
const GAME_IMAGE_EXTENSIONS: Array[String] = ["png", "jpg", "jpeg", "webp", "gif"]
const CAUSE_SHOP_SLOTS_SHORT: String = "shop_slots_short"
const CAUSE_LAYOUT_STALE: String = "layout_stale"
const CAUSE_MINIGAME_INVALID: String = "minigame_invalid"
# A boss encounter the encounter editor flags with ⚠ (RoundTimeline's checks). Never blocks a save.
const CAUSE_ENCOUNTER_ISSUE: String = "encounter_issue"

const GraphViewScene = preload("res://scenes/graph_view/GraphView.tscn")

@onready var _bg: ColorRect = $Background
@onready var _top_bar: HBoxContainer = $TopBar
@onready var _back_btn: Button = $TopBar/BackButton
@onready var _title_lbl: Label = $TopBar/TitleLabel
@onready var _status_lbl: Label = $TopBar/StatusLabel
@onready var _save_btn: Button = $TopBar/SaveButton
@onready var _main_layout: HBoxContainer = $MainLayout
@onready var _graph_host: Control = $MainLayout/GraphHost
@onready var _side_panel: PanelContainer = $MainLayout/SidePanel
@onready var _side_scroll: ScrollContainer = $MainLayout/SidePanel/SideScroll
@onready var _side_vbox: VBoxContainer = $MainLayout/SidePanel/SideScroll/SideVBox

static var edit_journey: Dictionary = {}
## The draft to open over the journey being opened (JourneyDraft id), or "" for none. Set by whoever opens
## the builder, beside edit_journey, and cleared once read. For a draft of a new journey, edit_journey is {}.
static var draft_to_open: String = ""
# Whether the builder was opened from the catalogue (EDIT, or a draft's card) and not from the main menu: leaving
# goes back to where the author came from. Kept through a test play, which comes back to the builder.
static var opened_from_the_catalogue: bool = false
# Set by a test play on its way back to the builder (GameLoop._exit_test_to_builder) and cleared once read:
# coming back from a test is not opening the journey, so the canvas is not framed again.
static var returning_from_a_test: bool = false
# The canvas's view and selection when a test play started (GraphView.view_state), put back on return so
# the author lands where they were working. Static because the builder is rebuilt after the test.
static var view_before_the_test: Dictionary = {}
# How long the open-time framing waits for the canvas's first layout before it gives up.
const OPEN_FIT_MAX_FRAMES: int = 30

const SIDE_PANEL_WIDTH: int = 480

# Journey metadata: stored as member vars since the side-panel editor widgets
# are created and destroyed dynamically when the user navigates the graph.
# What _dirty_signature() returned when this journey was last loaded or saved. Anything else means
# there is work on screen that is not on disk. Empty until the first baseline is taken.
var _saved_signature: String = ""
# The working state that signature is of (BuilderWorkingState): the journey as it is on disk, or the empty
# builder for a journey never saved. What the change view compares the work on screen against.
var _saved_state: Dictionary = {}

# ── The change view (JourneyChanges; DRAFTS_DESIGN.md section 4) ──
# A key or a click has landed since the CHANGES count was last worked out, so it may be out of date.
var _change_count_may_be_stale: bool = false
var _changes_btn: Button = null  # "CHANGES · 3", in the top bar
# Whether nodes that are new or changed since the last save are marked on the map.
var _change_marks_on: bool = false
# Each saved node's content hash (GraphView.node_content_hash), so the marks can tell an untouched node on
# every redraw without comparing it in full.
var _saved_node_hashes: Dictionary = {}

# ── This journey's draft (JourneyDraft; DRAFTS_DESIGN.md section 3) ──
# Autosave looks for work to keep this often; a look that comes at a bad moment (a drag in progress, a
# save running) comes back sooner.
const AUTOSAVE_EVERY_SECS: float = 60.0
const AUTOSAVE_RETRY_SECS: float = 5.0
# How often the CHANGES count is brought up to date while the author works.
const CHANGE_COUNT_EVERY_SECS: float = 1.5
# The id of this journey's one draft: from the journey for a saved one, minted when a new journey's work is
# first kept ("" until then).
var _draft_id: String = ""
# The signature of the work the draft on disk holds, "" when there is no draft.
var _draft_written_signature: String = ""
# When a backup of the draft was last taken (unix time); -1 before the first draft of this session.
var _draft_last_backup_at: int = -1
var _autosave_timer: Timer = null
# Set once the author has thrown their changes away and the builder is on its way out: nothing more is
# kept, or the fade to the next screen could write the discarded work back as a draft.
var _draft_keeping_is_over: bool = false
var _save_draft_btn: Button = null
var _draft_note: Label = null  # "Draft 14:02", beside the SAVE DRAFT button
# For a draft opened with no journey loaded although it is work on a saved one (that journey is no longer
# installed): the journey it names, {journey_id, folder_name, folder, stamp}. Written back with the draft,
# so that it is still that journey's draft if the journey is installed again. {} otherwise.
var _draft_of_a_missing_journey: Dictionary = {}
var _journey_name: String = ""
# The journey's stable id (JourneyData.stamp_journey_identity). Empty for a new journey - minted
# on first save. Loaded from disk when editing, so a re-save or rename never re-mints it.
var _journey_id: String = ""
var _journey_author: String = ""
var _journey_desc: String = ""
var _journey_difficulty_idx: int = 0
var _journey_tags: Array = []  # Array[String] of tag ids (see TagRegistry)
var _journey_map_enabled: bool = true  # author allows the in-play journey map (off = enforce surprise)
var _journey_show_fork_counts: bool = true  # show the "N ROUNDS" tag on fork choices (off = hide for mystery)
var _journey_show_loops_on_map: bool = false  # show Loop markers on the player's map (off = hide, the default)
# Map backdrops: a STACK of location images drawn behind the graph (editor + in-game map) so nodes align
# to places. Each entry is {path, offset, scale, opacity}; offset/scale are canvas-local (node) space, so
# the same values drive both views.
var _map_backdrops: Array = []
var _backdrop_reposition_idx: int = -1  # editable-layer index currently in drag-to-move mode (-1 = none)
var _backdrop_tex_cache: Dictionary = {}  # path -> ImageTexture, shared by the graph push + panel thumbs
var _journey_map_fog: bool = false  # fog of war: reveal the map as the player discovers it (map must be enabled)
var _journey_map_fog_reveal: int = 1  # fog reveal depth: ghost levels ahead of the trail (< 0 = whole structure)
var _journey_mystery_preview: bool = false  # blur the previewer's totals + flow until nodes are discovered
var _journey_auto_advance_enabled: bool = false  # countdown on storyboards / interactive forks (off = players self-pace)
var _journey_auto_advance_storyboard_secs: int = 20  # per-line storyboard countdown when enabled
var _journey_auto_advance_fork_secs: int = 45  # fork-decision countdown when enabled
var _journey_counters: Array = []  # Array[Dictionary] — declared counters: bounds, start, label, shown
var _journey_flags: Array = []  # Array[Dictionary] — declared flags: name, label, note
var _journey_finish_node: String = ""  # DEFAULT aftercare entry — played on "I came" by rounds with no aftercare link of their own (round/storyboard; optional)
var _journey_finish_label: String = ""  # what the give-up button says; "" = JourneyData.DEFAULT_FINISH_LABEL
var _journey_finish_hold_text: String = ""  # what its hold overlay says; "" = JourneyData.DEFAULT_FINISH_HOLD_TEXT
# The journey this one continues, what it accepts from a finished run of it and where such a run starts:
# {id, name, carry_over, straight_on, starts_from} (JourneySequel). `id` is "" for no link.
var _journey_sequel_link: Dictionary = JourneySequel.no_link()
# The journeys the CONTINUES FROM picker offers, read from disk the first time the picker is shown.
var _sequel_candidates: Array = []
var _sequel_candidates_read: bool = false
# What the last press of the copy button did, shown once under it when the panel is rebuilt.
var _sequel_copy_note: String = ""
# The earlier journey's endings for STARTS FROM (JourneySequel.endings_of), read from its folder once
# per folder: the panel is rebuilt on every change.
var _sequel_endings: Array = []
var _sequel_endings_folder: String = ""
# The ending ▶ TEST AS CONTINUED plays from, kept while the panel is rebuilt.
var _sequel_test_ending: String = ""
var _journey_items: Array = []  # author-defined journey-scoped items (runtime snake-case dicts)
var _journey_characters: Array = []  # storyboard cast (runtime dicts: id/name/portraits[]/placements[])
var _journey_minigames: Array = []  # the mini-game library (MiniGameLibrary definitions)
# The journey's style (JourneyStyle). {} = the app's own.
var _journey_style: Dictionary = {}
# Reusable places: {id, name, backgrounds[{id,name,path}], bgm, bgm_volume}. Referenced by id from
# storyboards, shops, checkpoints and forks so one backdrop and one theme are authored once.
var _journey_settings: Array = []
# The journey's own score under every non-playable node a setting does not override. Several tracks,
# shuffled and reshuffled at runtime so a long journey does not wear one loop out.
var _journey_bgm: Array = []
var _journey_bgm_volume: float = 0.6

# Folder the journey was loaded from when editing. If the journey is renamed,
# the save writes a new folder; this lets us delete the stale original.
var _original_journey_folder: String = ""
# The journey's name when it was opened. While it is unchanged the journey saves back to the folder it
# was opened from (_save_folder_name).
var _name_when_opened: String = ""

var _cover_path: String = ""
var _cover_texture: ImageTexture = null  # cached so the journey-info view can re-show the preview without re-reading from disk

var _graph: Control = null  # GraphView instance, host inside _graph_host

# The free-form GRAPH editor model (GRAPH_EDITOR_OVERHAUL.md) — the journey as nodes + edges.
var _graph_model: Dictionary = {}  # {start, nodes:{id:{type,data,pos,out}}}

# Live badge caches (_compute_node_warnings runs on every canvas layout). The save never uses them.
var _badge_pass_active: bool = false  # true only while _compute_node_warnings runs
var _badge_exists_cache: Dictionary = {}  # source path -> exists on disk, for the badge pass only
var _badge_cache_generation: int = 0  # bumped by _drop_badge_caches; part of the warnings signature
var _badge_warnings_signature: int = 0  # hash of every input the last warnings were computed from
var _badge_warnings: Dictionary = {}  # those warnings, reused while the signature still matches
var _badge_warnings_valid: bool = false  # false until the first computation

var _selected_graph_node_id: String = ""  # the lone selected node id, or "" when 0 or 2+ are selected
var _selected_graph_node_ids: Array = []  # the full selection set (mirrors GraphView; drives group ops)
var _arrange_btn: Button = null  # ⊞ ARRANGE: the whole graph, or just the selection when two or more are selected
var _find_btn: Button = null  # 🔍: find a node, note or group (also Ctrl+F); the search list opens under it
var _connecting_from: String = ""  # source node while wiring an edge (click-to-connect), else ""
var _connecting_edge_idx: int = -1  # while wiring: the fork choice index to wire, or -1 for a regular node's single out-edge

# Undo / redo of the graph STRUCTURE (not in-field text edits). Each entry is a deep _graph_model
# snapshot taken just before a structural mutation; recent last.
var _undo_stack: Array = []
var _redo_stack: Array = []
const UNDO_LIMIT: int = 50

# Clipboard (copy / cut / paste / duplicate). One clipboard, type-tagged by `_clip_kind`, since the
# selection is exclusive (nodes XOR a note). Nodes are deep [{id, node}] copies so paste can remap the
# edges between them; a note is a plain comment dict. _paste_count cascades the offset on repeat paste.
var _node_clipboard: Array = []
var _clip_comments: Array = []  # sticky notes pinned to the copied nodes — travel with them on paste
var _clip_comment: Dictionary = {}
var _clip_kind: String = ""  # "" | "nodes" | "comment"
# The id the default aftercare had when it was CUT with the nodes ("" otherwise): the pasted copy takes
# its place as the default. Not for a copy, whose original is still the default, and forgotten once the
# author picks a default (or none) themselves, so a paste never overrides that choice.
var _clip_default_aftercare: String = ""
# Whether the nodes on the clipboard were cut (moved) rather than copied: a cut round keeps its aftercare
# link to a node outside the clipboard, a copied one starts unlinked.
var _clip_was_cut: bool = false
var _paste_count: int = 0
const PASTE_OFFSET: Vector2 = Vector2(48, 48)

# Side panel renderer — owns no state of its own; reads/mutates this controller.
var _side_renderer: BuilderSidePanel = null

var _transcode_cancel: bool = false

# Set true when a media copy/transcode fails or is cancelled mid-save (by _copy_file or
# _save_round_node_media), so the _save_graph_nodes walk can stop and _on_save_pressed
# aborts the whole save cleanly.
var _save_aborted: bool = false

# Detailed failure info captured during a fork-path copy so the top-level
# handler can produce a specific error message instead of a generic "save
# cancelled". Shape: {"reason": String, "item": String, "detail": String}.
# Reset to {} at the start of every save.
var _save_abort_error: Dictionary = {}

# Save-wide counter that yields short, unique, filesystem-safe folder names
# for every round (top-level + every fork path at every nesting depth). Bounds
# the on-disk path length regardless of how long the user's round names are,
# and eliminates the round-name-collision bug where two rounds in different
# fork paths sharing a name landed in the same folder. The human-readable
# round name is preserved in journey.json's "Name" field; the slug ends up in
# the new "FolderName" field and is what the catalogue reads on load.
var _round_folder_counter: int = 0

# Save-wide map of non-H.264 video source paths → {codec, duration}. Built once by
# True when the last _build_transcode_plan decided to KEEP a video that isn't H.264 — the journey then
# needs a newer app floor (JourneyData.JOURNEY_MIN_APP_VERSION_WIDE_CODECS).
#
# With auto-transcode OFF nothing is probed at all, so this stays false and the floor stays put — the
# same "the author takes responsibility" bargain that switch has always been.
var _kept_wide_codec: bool = false

# _build_transcode_plan (walking the graph's round nodes), then consulted per round in
# _save_round_node_media.
var _transcode_plan: Dictionary = {}

# Shared content-pool state for the current save. Reset at the start of
# _save_graph_nodes. `_pooled_media` maps a source fingerprint → its journey-root-
# relative pooled path (content/m_<fp>.<ext>); the second+ round to reference a
# source reuses the path and skips the transcode/copy. `_pooled_fs_stats` caches
# funscript {count,length_ms} per fingerprint so a reused script isn't re-parsed.
var _pooled_media: Dictionary = {}
var _pooled_fs_stats: Dictionary = {}

# Filenames of animated images clipped to MediaPoolService.ANIM_MAX_SECS during the current save.
# Collected rather than raised: an over-long decoration is trimmed, not an error — but the author
# is told, so a silently shortened image can't be mistaken for a bug.
var _anim_truncated: Array = []

# Count of player run-saves invalidated by this builder save (typically 0 or
# 1, possibly 2 if both the renamed-from and renamed-to folders had saves).
# Drives the contextual "Existing run reset" message in the success status
# so the author isn't surprised that the Resume button disappeared from the
# catalogue. Reset in _reset_save_state.
var _invalidated_save_count: int = 0

# The node to test-play from after this save: {"node_id": <id>}, or {} for a normal
# save (which returns to the catalogue instead of launching a preview). The id is the
# selected node's stable node_id; the save persists it as NodeId, parse_graph keys the
# runtime graph by it, and _launch_test_play seeks GameState there.
# Set by _save_and_test_from, reset in _reset_save_state.
var _pending_test_location: Dictionary = {}

# Starting score / coin balance for a test play, applied by GameLoop before the
# first node loads. Lets the author exercise Conditional / Sacrifice forks (which
# read last-round score and coin balance) from a chosen node. Persist across
# selections so they aren't re-entered every time; edited via the test controls
# in the node editor side panel.
var _test_seed_score: int = 0
var _test_seed_coins: int = 0
var _test_seed_flags: Array = []  # flag names to pre-set for a Test-From-Here run (exercise flag forks)
var _test_seed_items: Array = []  # item ids to grant for a Test-From-Here run (exercise item forks / shops)
var _test_seed_counters: Dictionary = {}  # counter name->value to pre-set (exercise counter forks)
var _test_panel_expanded: bool = false  # side-panel "Test From Here" group open/closed, persisted across node selections (panel rebuilds)
# Collapsible side-panel groups (map / aftercare finish / auto-advance / rewards), by key. Same
# reasoning as above: the panel is rebuilt constantly, and which sections an author has open is
# theirs to keep. Keyed by group rather than by node — wanting to see rewards is a preference about
# the tool, not about whichever node happens to be selected.
var _side_groups_open: Dictionary = {}

# Streaming-copy tuning. Chunks are read/written 1 MB at a time; the main thread
# yields one frame only after COPY_FRAME_BUDGET_MS of accumulated work — frequent
# enough that the window stays responsive, rare enough that the frame-wait tax
# stays under ~1 s even on multi-GB videos.
# Space kept between the side panel's content and its scrollbar.
const SIDE_SCROLLBAR_GUTTER: int = 8
const SIDE_PINNED_ROW_GAP: int = 8
const COPY_CHUNK_SIZE: int = 1024 * 1024
const COPY_FRAME_BUDGET_MS: int = 100


func _ready() -> void:
	MusicService.play()
	_side_renderer = BuilderSidePanel.new(self)
	_apply_layout()
	_apply_theme()
	_setup_toolbar_buttons()
	_setup_changes_button()
	_setup_draft_controls()  # last, so SAVE DRAFT sits right beside SAVE JOURNEY
	_group_toolbar()  # after every button is in the bar
	_connect_signals()
	_setup_graph_view()
	if not edit_journey.is_empty():
		_original_journey_folder = edit_journey.get("folder", "")
		_load_graph(edit_journey)
		_name_when_opened = _journey_name.strip_edges()
		edit_journey = {}
	_side_renderer.show_journey_info_panel()
	if _saved_signature == "":
		# A journey never saved: the empty builder is what its work is measured against, so BACK asks
		# about that work as it does for any other journey. (_load_graph takes a loaded journey's.)
		_mark_clean()
	_begin_draft_keeping()
	# Frame the journey (or the draft just opened over it) once, as ⊡ FIT would. After a test play, put
	# back the view and selection the author left instead.
	var back_from_a_test: bool = returning_from_a_test
	returning_from_a_test = false
	var view_to_restore: Dictionary = view_before_the_test if back_from_a_test else {}
	view_before_the_test = {}
	if not back_from_a_test:
		_fit_graph_when_laid_out.call_deferred()
	elif not view_to_restore.is_empty():
		_restore_view_when_laid_out.call_deferred(view_to_restore)
	# Check for leftover staging folders from interrupted saves (crash, force-
	# kill, power loss). They take disk space and the user has no way to know
	# they exist otherwise — the dot prefix hides them from the catalogue.
	# Deferred so the dialog appears over the fully-rendered builder.
	call_deferred("_check_for_stale_staging_folders")
	call_deferred("_refresh_ffmpeg_notice")  # over the rendered canvas, like the staging check


# Builds the GraphView inside the GraphHost slot and wires its node-selected
# signal to the side panel.
func _setup_graph_view() -> void:
	_graph = GraphViewScene.instantiate()
	_graph.anchor_right = 1.0
	_graph.anchor_bottom = 1.0
	_graph.keyboard_pan_enabled = true  # arrows / WASD scroll the canvas (builder only)
	_graph_host.add_child(_graph)
	# Behind everything else in the host, so the status banner stays readable over the map. Tree order rather than
	# a z_index, which would also lift the banner over any window opened on top of the builder, such as Options.
	_graph_host.move_child(_graph, 0)
	# Rendered from _graph_model, populated IN PLACE by _load_graph (existing journey) before this
	# deferred call fires; empty for a new journey. Selection drives the side panel; a click while
	# wiring picks the edge target; a drag-start snapshots for undo.
	_graph.graph_selection_changed.connect(_on_graph_selection_changed)
	_graph.connect_target_picked.connect(_on_connect_target_picked)
	_graph.nodes_drag_started.connect(_push_undo)
	_graph.edge_drawn.connect(_on_edge_drawn)
	_graph.fork_choice_clicked.connect(_on_fork_choice_clicked)
	_graph.comment_clicked.connect(_on_comment_clicked)
	_graph.frame_clicked.connect(_on_frame_clicked)
	_graph.frame_toggle_collapse.connect(_on_frame_toggle_collapse)
	_graph.canvas_context_menu_requested.connect(_on_canvas_context_menu_requested)
	_graph.node_context_menu_requested.connect(_on_node_context_menu_requested)
	_graph.warning_provider = _compute_node_warnings  # GraphView pulls soft-validation badges each layout
	_graph.state_provider = _state_overlay  # ± STATE chips, recomputed each layout so edits show live
	_graph.minigame_provider = _minigame_lookup  # mini-game nodes show their game's name
	_graph.finish_id_provider = func() -> String: return _journey_finish_node  # badges the default aftercare
	_graph.entry_points_provider = _sequel_start_nodes  # a sequel's STARTS FROM nodes begin journey too
	_graph.change_provider = _change_marks  # ＋ / ● on nodes new or changed since the last save
	# Drag-to-reposition a backdrop layer writes its new offset back so the placement persists.
	_graph.backdrop_moved.connect(
		func(idx: int, off: Vector2) -> void:
			if idx >= 0 and idx < _map_backdrops.size():
				(_map_backdrops[idx] as Dictionary)["offset"] = off
	)
	_graph.call_deferred("set_graph", _graph_model)
	call_deferred("_push_backdrops")  # push any loaded backdrops once the graph exists


# Frames the whole journey when the builder opens one, exactly as ⊡ FIT does: the canvas's own first view
# only puts the origin at the top centre, and a journey's saved positions can sit anywhere, so it often
# opened off-centre and clipped at the side panel's edge. The canvas is the host beside the side panel,
# so its size already leaves the panel out. Waits for the canvas's first layout (set_graph is deferred,
# and so is the layout it queues) and for the canvas to have its real size.
func _fit_graph_when_laid_out() -> void:
	if (_graph_model.get("nodes", {}) as Dictionary).is_empty():
		return  # a new journey: nothing to frame, and the empty canvas keeps its onboarding view
	var frames_waited: int = 0
	while (
		frames_waited < OPEN_FIT_MAX_FRAMES
		and (_graph.size.x <= 0.0 or _graph.content_bounds().is_empty())
	):
		await get_tree().process_frame
		frames_waited += 1
	# One frame more, so the canvas's first centring (_center_initial_view, deferred from that same layout,
	# and waiting a frame itself while the canvas had no size) has run and does not land on top of this.
	await get_tree().process_frame
	if is_instance_valid(_graph) and not _graph.content_bounds().is_empty():
		_graph.fit_to_view()


# Puts the canvas back where a test play left it, once the canvas has laid the graph out (the same wait
# as _fit_graph_when_laid_out: a selection needs the nodes to exist, and the canvas's own first centring
# must not land on top).
func _restore_view_when_laid_out(view: Dictionary) -> void:
	var frames_waited: int = 0
	while (
		frames_waited < OPEN_FIT_MAX_FRAMES
		and (_graph.size.x <= 0.0 or _graph.content_bounds().is_empty())
	):
		await get_tree().process_frame
		frames_waited += 1
	await get_tree().process_frame
	if is_instance_valid(_graph):
		_graph.restore_view_state(view)


# Rebuilds the graph view from _graph_model. Called after a structural change.
# {definition id: {name, kind}} for the canvas, from the live library.
# The mini-game style this journey plays with.
func journey_style_in_effect() -> Dictionary:
	return _journey_style


func _minigame_lookup() -> Dictionary:
	return MiniGameLibrary.name_lookup(_journey_minigames)


func _refresh_graph() -> void:
	if not _graph:
		return
	_graph.set_graph(_graph_model)


# Per-node soft validation for the live editor badge (restores the tree builder's node alerts):
# content problems (a round with no funscript, a moved source file, an unnamed fork choice, …) plus
# structural ones (an unreachable island, a dangling edge). Reuses the exact presave checkers, so a
# node badges for precisely what would block a save — but soft: it never blocks editing. Returns
# {node_id: summary}; the summary is the node's ⚠ hover tooltip.
#
# Reused as-is while nothing it reads has changed — a selection click relays out the whole canvas and
# would otherwise re-run every checker. There is no reliable "model changed" signal (side-panel editors
# change node data in place), so the reuse is keyed on a signature of the inputs rather than on why
# the layout happened. File existence is cached for this pass only (see _save_source_exists).
func _compute_node_warnings() -> Dictionary:
	var signature: int = _node_warnings_signature()
	if _badge_warnings_valid and signature == _badge_warnings_signature:
		return _badge_warnings.duplicate()
	_badge_pass_active = true
	var warnings: Dictionary = _collect_node_warnings()
	_badge_pass_active = false
	_badge_warnings = warnings
	_badge_warnings_signature = signature
	_badge_warnings_valid = true
	return warnings.duplicate()


# Everything _collect_node_warnings reads, hashed: the graph model (nodes with their data and edges, the
# start, aftercare links), the default aftercare entry, the journey's settings, items and mini-game
# library, the built-in item ids, and the cache generation — which stands in for the disk, so regaining
# focus or saving forces a fresh pass. The model goes in whole except for what no checker reads (see
# _warning_inputs_of_model), so a drag or a sticky-note edit reuses the last pass.
func _node_warnings_signature() -> int:
	# The canvas hashes every node once per layout, and this runs inside that layout (it is the canvas's
	# warning provider), so it takes those hashes rather than walking the whole graph a second time. Asked
	# from anywhere else, the canvas answers {} and the nodes are hashed here.
	var node_hashes: Dictionary = {}
	if is_instance_valid(_graph):
		node_hashes = _graph.node_content_hashes_for(_graph_model)
	var inputs: Array = [
		_warning_inputs_of_model(_graph_model, node_hashes),
		_journey_finish_node,
		_sequel_start_nodes(),
		_journey_settings,
		_journey_items,
		_journey_minigames,
		InventoryService.GetBuiltinItemIds(),
		_badge_cache_generation,
	]
	return inputs.hash()


# Canvas furniture no warning checker reads: the model's sticky notes and group frames, and a node's
# position (GraphView.NODE_HASH_IGNORED_KEYS — the node hash shared with the canvas leaves exactly that
# out). Checked against _collect_node_warnings and everything it calls (the presave checkers,
# JourneyGraph.validate_graph, max_nodes_on_path); a checker that starts reading one of these must take it
# off its list.
const WARNING_IGNORED_MODEL_KEYS: Array = ["comments", "groups"]


# `model` minus the keys above, everything else left in — so a field added to the model or a node later
# is part of the signature without anyone remembering to list it. Each node stands in as its
# GraphView.node_content_hash: taken from `node_hashes` when the canvas already worked it out this layout,
# else hashed here. A shallow copy of the model only; no node is copied.
static func _warning_inputs_of_model(model: Dictionary, node_hashes: Dictionary = {}) -> Dictionary:
	var inputs: Dictionary = model.duplicate()
	for key: String in WARNING_IGNORED_MODEL_KEYS:
		inputs.erase(key)
	var nodes: Variant = model.get("nodes")
	if nodes is Dictionary:
		var hashed_nodes: Dictionary = {}
		for id: Variant in nodes:
			if node_hashes.has(id):
				hashed_nodes[id] = node_hashes[id]
			else:
				hashed_nodes[id] = GraphView.node_content_hash((nodes as Dictionary)[id])
		inputs["nodes"] = hashed_nodes
	return inputs


func _collect_node_warnings() -> Dictionary:
	var warnings: Dictionary = {}
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var known_flags: Dictionary = _all_set_flags()  # every flag any node/choice sets (for dead-flag detection)
	for id: String in nodes:
		var n: Dictionary = nodes[id]
		var issues: Array = []
		match str(n.get("type", "")):
			"round":
				_save_check_round(n.get("data", {}), "Round", issues)
			"storyboard":
				_save_check_storyboard(n.get("data", {}), "Storyboard", issues)
			"fork":
				_save_check_fork_graph(n, "Fork", issues)
				_check_dead_flag_paths(n, known_flags, issues)
			"minigame":
				_save_check_minigame(n.get("data", {}), "Mini-game", issues)
		# Any node type can carry a setting, so this sits outside the match.
		_save_check_settings(n, _node_audit_label(n), issues)
		_save_check_shop_layout(n, _node_audit_label(n), issues)
		_save_check_stale_layout(n, _node_audit_label(n), issues)
		if not issues.is_empty():
			var details: Array = []
			for it: Dictionary in issues:
				details.append(str(it.get("detail", "Problem")))
			warnings[id] = "\n".join(details)
	# Structural (whole-graph) problems, attached to the offending node.
	for gi: Dictionary in JourneyGraph.validate_graph(
		_graph_model, _journey_finish_node, _sequel_start_nodes()
	):
		var sid: String = str(gi.get("id", ""))
		if sid == "" or not nodes.has(sid):
			continue  # journey-level (e.g. no_start) — surfaced at save, not per node
		var msg: String = _structural_warning_text(str(gi.get("kind", "")))
		if msg != "":
			warnings[sid] = (str(warnings[sid]) + "\n" + msg) if warnings.has(sid) else msg
	_check_norepeat_pool_exhaustion(warnings)
	return warnings


# Advisory ⚠: flags no-repeat pool COPIES that are used more times on a single run-path than the pool
# has distinct clips — past that, the run-wide dedup is exhausted and a clip repeats. Copies are pools
# that share a clip set (so copy/paste groups them; editing one copy's clips de-groups it). Path-aware
# (max_nodes_on_path) so copies on exclusive fork branches, which never co-occur in one run, don't
# false-alarm. Doesn't block save — the runtime degrades gracefully to repeating.
func _check_norepeat_pool_exhaustion(warnings: Dictionary) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var groups: Dictionary = {}  # clip-set signature -> {ids: Array[node_id], clips: int}
	for id: String in nodes:
		var n: Dictionary = nodes[id]
		if str(n.get("type", "")) != "round":
			continue
		var data: Dictionary = n.get("data", {})
		if str(data.get("round_type", "")) != "pool" or not bool(data.get("no_repeat", false)):
			continue
		var clips: Array = _distinct_pool_clip_paths(data.get("pool_entries", []))
		var sig: String = "\n".join(clips)
		if not groups.has(sig):
			groups[sig] = {"ids": [], "clips": clips.size()}
		(groups[sig]["ids"] as Array).append(id)
	var start_id: String = str(_graph_model.get("start", ""))
	for sig: String in groups:
		var group: Dictionary = groups[sig]
		var ids: Array = group["ids"]
		var clip_count: int = int(group["clips"])
		# One copy never exhausts (single draw); zero clips is a separate missing-source issue.
		if ids.size() < 2 or clip_count <= 0:
			continue
		var targets: Dictionary = {}
		for gid: String in ids:
			targets[gid] = true
		var on_path: int = JourneyGraph.max_nodes_on_path(_graph_model, start_id, targets)
		if on_path <= clip_count:
			continue
		var msg: String = (
			"No-repeat pool used %d× on one run but has only %d clip%s — some plays will repeat."
			% [on_path, clip_count, "" if clip_count == 1 else "s"]
		)
		for gid: String in ids:
			warnings[gid] = (str(warnings[gid]) + "\n" + msg) if warnings.has(gid) else msg


# Sorted, distinct, non-empty video_paths of a pool's entries — its clip set, used to group copies
# and to count the no-repeat clip budget (dedup is by video_path, so distinct paths = unique clips).
func _distinct_pool_clip_paths(entries: Array) -> Array:
	var seen: Dictionary = {}
	for e: Variant in entries:
		var vp: String = str((e as Dictionary).get("video_path", ""))
		if vp != "":
			seen[vp] = true
	var paths: Array = seen.keys()
	paths.sort()
	return paths


# Every flag name any node's data or fork choice sets in this journey (for dead-flag detection).
func _all_set_flags() -> Dictionary:
	var flags: Dictionary = {}
	for id: String in _graph_model.get("nodes", {}):
		var n: Dictionary = _graph_model["nodes"][id]
		var d: Dictionary = n.get("data", {})
		for f: Variant in d.get("set_flags", []):
			flags[str(f)] = true
		for f: Variant in d.get("clear_flags", []):  # a cleared flag is part of the flag universe too
			flags[str(f)] = true
		# A boss encounter raises its own flags on the way out, and they live inside the round's timeline
		# rather than in the node's set_flags — a fork asking "did they beat her?" is asking about one of
		# these, so leaving them out made every such fork look like a typo and offered the author nothing
		# to type.
		for flag: String in JourneyData.boss_outcome_flags(d):
			flags[flag] = true
		for e: Dictionary in n.get("out", []):
			for f2: Variant in e.get("set_flags", []):
				flags[str(f2)] = true
			for f2: Variant in e.get("clear_flags", []):
				flags[str(f2)] = true
	# A mini-game's tiers set flags too, and those live in the library rather than on any node.
	for flag: Variant in MiniGameLibrary.flag_names(_journey_minigames):
		flags[str(flag)] = true
	return flags


# Soft badge: a conditional-flag choice requiring a flag nothing in the journey sets (a dead branch,
# usually a typo). Detail-only — doesn't block save.
func _check_dead_flag_paths(node: Dictionary, known_flags: Dictionary, issues: Array) -> void:
	var data: Dictionary = node.get("data", {})
	if (
		str(data.get("resolution", "")) != "conditional"
		or str(data.get("cond_metric", "")) != "flag"
	):
		return
	for ei in (node.get("out", []) as Array).size():
		var rf: String = (
			str(((node["out"][ei]) as Dictionary).get("required_flag", "")).strip_edges()
		)
		if rf != "" and not known_flags.has(rf):
			issues.append(
				{
					"detail":
					(
						'Choice %d requires flag "%s", which nothing in this journey sets (typo?).'
						% [ei + 1, rf]
					)
				}
			)


# Short per-node text for a structural validation issue (JourneyGraph.validate_graph kind).
func _structural_warning_text(kind: String) -> String:
	match kind:
		"unreachable":
			return "Unreachable — nothing leads here, so this node would never play."
		"dangling":
			return "A connection points to a node that no longer exists."
		"cycle":
			return "Part of a loop — a journey must flow forward (no cycles)."
		"aftercare_in_journey":
			return "Its aftercare link points at a node the journey already plays."
		"default_aftercare_in_journey":
			return "This is the default aftercare, but the journey already plays it."
		"aftercare_rejoins":
			return "Aftercare leads back into the journey — aftercare must end the run."
	return ""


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
	_apply_animated_background_setting()

	theme = UITheme.scroll_bar_theme()  # every scroll bar in the builder: the panel's, a text box's, a list's

	_top_bar.anchor_right = 1.0
	_top_bar.offset_left = 16
	_top_bar.offset_right = -16
	_top_bar.offset_top = 0
	_top_bar.offset_bottom = TOP_BAR_HEIGHT
	_top_bar.add_theme_constant_override("separation", TOOLBAR_GAP)

	_main_layout.anchor_right = 1.0
	_main_layout.anchor_bottom = 1.0
	_main_layout.offset_left = 16
	_main_layout.offset_right = -16
	_main_layout.offset_top = TOP_BAR_HEIGHT + 8
	_main_layout.offset_bottom = -16
	_main_layout.add_theme_constant_override("separation", 12)

	_graph_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_host.clip_contents = true

	_side_panel.custom_minimum_size = Vector2(SIDE_PANEL_WIDTH, 0)
	_side_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_side_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_add_side_scrollbar_gutter()
	_add_side_pinned_rows()
	_side_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

	_side_vbox.add_theme_constant_override("separation", 10)
	_side_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL


# ---------------------------------------------------------------------------
# Theme
# ---------------------------------------------------------------------------


func _apply_theme() -> void:
	_bg.color = UITheme.BG

	UITheme.style_heading(_title_lbl, 20)
	_title_lbl.uppercase = true
	_title_lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

	UITheme.style_button_quiet(_back_btn)
	UITheme.style_button_primary(_save_btn)

	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.visible = false
	# The status toast FLOATS as a centered banner at the top of the GRAPH area (reparented into the graph
	# host) rather than living in the top-bar HBox. That keeps it clear of the toolbar buttons AND confined
	# to the canvas, so it never overlaps the side-panel editor on the right.
	if _status_lbl.get_parent() != _graph_host:
		_status_lbl.reparent(_graph_host)
	_status_lbl.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_status_lbl.offset_top = 8
	_status_lbl.offset_bottom = 36
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var toast_bg: StyleBoxFlat = StyleBoxFlat.new()
	toast_bg.bg_color = Color(UITheme.PANEL_BG.r, UITheme.PANEL_BG.g, UITheme.PANEL_BG.b, 0.92)
	toast_bg.border_color = UITheme.PURPLE_MID
	toast_bg.set_border_width_all(1)
	toast_bg.set_content_margin_all(6)
	_status_lbl.add_theme_stylebox_override("normal", toast_bg)

	# Side panel background
	var sp_style: StyleBoxFlat = StyleBoxFlat.new()
	sp_style.bg_color = UITheme.PANEL_BG
	sp_style.border_color = UITheme.BORDER
	sp_style.set_border_width_all(1)
	sp_style.set_corner_radius_all(UITheme.PANEL_RADIUS)
	sp_style.content_margin_left = 14
	sp_style.content_margin_right = 14
	sp_style.content_margin_top = 14
	sp_style.content_margin_bottom = 14
	_side_panel.add_theme_stylebox_override("panel", sp_style)


# ---------------------------------------------------------------------------
# Toolbar (top bar) — Fit + Shortcuts buttons inserted before Save
# ---------------------------------------------------------------------------


# Adds the "Fit" (frame the whole graph) and "Shortcuts" (keybinding reference)
# buttons to the top bar, just left of Save. Created in code so the .tscn stays
# untouched.
# The scrollbar sits at the scroll container's right edge, and a full-width field ran flush into it —
# which reads as clipped content and leaves nothing to grab the bar by. Wraps the column in a margin so
# it stops short. Done in code rather than in the scene so the node the side panel renders into keeps
# its path and its identity.
func _add_side_scrollbar_gutter() -> void:
	var gutter: MarginContainer = MarginContainer.new()
	gutter.add_theme_constant_override("margin_right", SIDE_SCROLLBAR_GUTTER)
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side_scroll.remove_child(_side_vbox)
	_side_scroll.add_child(gutter)
	gutter.add_child(_side_vbox)


# The parts of the side panel that stay put while the rest scrolls: a node's kind, name and actions above, where it
# leads below. Both are empty and hidden for every panel but a node's. Built in code, as the gutter is, so the
# column the side panel renders into keeps its path.
var _side_header: VBoxContainer = null
var _side_footer: VBoxContainer = null


func _add_side_pinned_rows() -> void:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", SIDE_PINNED_ROW_GAP)
	_side_panel.remove_child(_side_scroll)
	_side_panel.add_child(column)
	_side_header = VBoxContainer.new()
	_side_header.visible = false
	column.add_child(_side_header)
	column.add_child(_side_scroll)
	_side_footer = VBoxContainer.new()
	_side_footer.visible = false
	column.add_child(_side_footer)


func _setup_toolbar_buttons() -> void:
	var fit_btn: Button = Button.new()
	fit_btn.text = "⊡ FIT"
	fit_btn.focus_mode = Control.FOCUS_NONE
	fit_btn.tooltip_text = UITheme.wrap_tip("Frame the whole journey in view")
	UITheme.style_button(fit_btn, UITheme.PURPLE_MID)
	fit_btn.pressed.connect(
		func() -> void:
			if _graph:
				_graph.fit_to_view()
	)
	_top_bar.add_child(fit_btn)
	_top_bar.move_child(fit_btn, _save_btn.get_index())

	# Icon only, beside FIT: both move the view, and the bar has little room left.
	_find_btn = Button.new()
	_find_btn.text = "🔍"
	_find_btn.focus_mode = Control.FOCUS_NONE
	_find_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			"Find a node, note or group (Ctrl+F). Searches names, fork choices, storyboard lines, media file names, flags and counters."
		)
	)
	UITheme.style_button(_find_btn, UITheme.PURPLE_MID)
	_find_btn.pressed.connect(_open_find)
	_top_bar.add_child(_find_btn)
	_top_bar.move_child(_find_btn, fit_btn.get_index())

	_arrange_btn = Button.new()
	_arrange_btn.focus_mode = Control.FOCUS_NONE
	UITheme.style_button(_arrange_btn, UITheme.PURPLE_MID)
	_arrange_btn.pressed.connect(_on_arrange_pressed)
	_top_bar.add_child(_arrange_btn)
	_top_bar.move_child(_arrange_btn, _save_btn.get_index())
	_refresh_arrange_button()

	var img_btn: Button = Button.new()
	img_btn.text = "📷 IMAGE"
	img_btn.focus_mode = Control.FOCUS_NONE
	img_btn.tooltip_text = UITheme.wrap_tip(
		"Export a high-res PNG of the whole journey layout (to share)"
	)
	UITheme.style_button(img_btn, UITheme.PURPLE_MID)
	img_btn.pressed.connect(_on_export_image_pressed)
	_top_bar.add_child(img_btn)
	_top_bar.move_child(img_btn, _save_btn.get_index())

	var audit_btn: Button = Button.new()
	audit_btn.text = "⚖ AUDIT"
	audit_btn.focus_mode = Control.FOCUS_NONE
	audit_btn.tooltip_text = UITheme.wrap_tip(
		(
			"Balance report: dead fork paths, unaffordable costs, unobtainable items,"
			+ " unset flags, and rarely-visited content"
		)
	)
	UITheme.style_button(audit_btn, UITheme.PURPLE_MID)
	_audit_btn = audit_btn
	audit_btn.pressed.connect(_on_audit_pressed)
	_top_bar.add_child(audit_btn)
	_top_bar.move_child(audit_btn, _save_btn.get_index())

	_traffic_btn = Button.new()
	_traffic_btn.text = "🔥 TRAFFIC"
	_traffic_btn.toggle_mode = true
	_traffic_btn.focus_mode = Control.FOCUS_NONE
	_traffic_btn.tooltip_text = UITheme.wrap_tip(
		(
			"Heatmap: tint the graph by how often simulated runs travel each path"
			+ " (red/thick = extremely common, light green/thin = extremely rare)."
			+ " Turns off on a structural edit."
		)
	)
	UITheme.style_button(_traffic_btn, UITheme.PURPLE_MID)
	_traffic_btn.toggled.connect(_on_traffic_toggled)
	_top_bar.add_child(_traffic_btn)
	_top_bar.move_child(_traffic_btn, _save_btn.get_index())

	_state_btn = Button.new()
	_state_btn.text = "± STATE"
	_state_btn.toggle_mode = true
	_state_btn.focus_mode = Control.FOCUS_NONE
	_state_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"Show where counters and flags change (+3 Ammo, ⚑ set, ⚐ cleared) and where they're checked"
				+ " (🔒 on a fork choice, ⟲ on a loop exit). 🎒 marks what an item handed out there"
				+ " does when used. Pick one in the list beside it to dim everything that doesn't touch"
				+ " it and list where it's used."
			)
		)
	)
	UITheme.style_button(_state_btn, UITheme.PURPLE_MID)
	_state_btn.toggled.connect(_on_state_toggled)
	_top_bar.add_child(_state_btn)
	_top_bar.move_child(_state_btn, _save_btn.get_index())

	_state_pick = OptionButton.new()
	_state_pick.focus_mode = Control.FOCUS_NONE
	_state_pick.visible = false
	_state_pick.tooltip_text = UITheme.wrap_tip("Which counter or flag to show — or all of them")
	UITheme.style_option_button(_state_pick)
	# Refilled every time it opens: counters and flags come and go as the journey is edited.
	_state_pick.get_popup().about_to_popup.connect(_fill_state_pick)
	_state_pick.item_selected.connect(
		func(i: int) -> void:
			_state_focus = str(_state_pick.get_item_metadata(i))
			_refresh_graph()
	)
	_top_bar.add_child(_state_pick)
	_top_bar.move_child(_state_pick, _save_btn.get_index())

	var options_btn: Button = Button.new()
	options_btn.text = "⚙ OPTIONS"
	options_btn.focus_mode = Control.FOCUS_NONE
	options_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			"Your own settings: devices, display, sound and more. Your journey stays open, unsaved changes included."
		)
	)
	UITheme.style_button(options_btn, UITheme.PURPLE_MID)
	options_btn.pressed.connect(_on_options_pressed)
	_top_bar.add_child(options_btn)
	_top_bar.move_child(options_btn, _save_btn.get_index())

	# 🗒 NOTE, ▭ GROUP and ⌨ SHORTCUTS moved off the toolbar into the canvas right-click context menu
	# (_show_canvas_context_menu) to cut top-bar clutter — they drop at the cursor instead of the view
	# centre. ⊡ FIT, ⊞ ARRANGE and 📷 IMAGE stay here as the frequent / global actions.


# Toggles the audit traffic heatmap overlay. Enabling computes (or reuses) the
# cached audit and paints the Monte-Carlo traffic onto the canvas; a structural
# edit turns it back off (_push_undo) since the percentages no longer match.
func _on_traffic_toggled(on: bool) -> void:
	if not _graph:
		return
	if not on:
		_graph.set_traffic({})
		return
	# Both recolour the canvas; together neither can be read.
	if _state_btn and _state_btn.button_pressed:
		_state_btn.set_pressed_no_signal(false)
		_state_pick.visible = false
	if (_graph_model.get("nodes", {}) as Dictionary).is_empty():
		_traffic_btn.set_pressed_no_signal(false)
		_show_status("Nothing to map — the journey is empty.", true)
		return
	if _audit_result.is_empty():
		_run_audit()
	var visits: Dictionary = _audit_result.get("visits", {})
	var runs: int = maxi(1, int(visits.get("runs", 1)))
	var traffic: Dictionary = {"nodes": {}, "edges": {}}
	for id: String in visits.get("nodes", {}):
		(traffic["nodes"] as Dictionary)[id] = (
			int((visits["nodes"] as Dictionary)[id]) * 100.0 / runs
		)
	for key: String in visits.get("edges", {}):
		(traffic["edges"] as Dictionary)[key] = (
			int((visits["edges"] as Dictionary)[key]) * 100.0 / runs
		)
	_graph.set_traffic(traffic)


# Toggles the ± STATE overlay. Nothing to compute up front: the graph asks _state_overlay for the marks
# on every layout, so they follow each edit without an audit run.
func _on_state_toggled(on: bool) -> void:
	if not _graph:
		return
	_state_pick.visible = on
	if on:
		if _traffic_btn and _traffic_btn.button_pressed:
			_traffic_btn.set_pressed_no_signal(false)
			_graph.set_traffic({})
		_fill_state_pick()
	_refresh_graph()


# What the graph draws for ± STATE: {} while it is off.
func _state_overlay() -> Dictionary:
	if not (_state_btn and _state_btn.button_pressed):
		_show_state_list({})
		return {}
	var marks: Dictionary = JourneyData.state_marks_in_graph(
		_graph_model, _audit_item_table(), _journey_minigames
	)
	# Deferred: this runs in the middle of the graph's layout, and the list is a separate panel.
	_show_state_list.call_deferred(marks)
	return {"marks": marks, "focus": _state_focus}


# ± STATE's where-used list: with one counter or flag picked, every node and fork choice that changes
# or checks it, in a panel over the map's corner. Clicking a row centres the map there — dimming says
# which nodes matter, but on a big journey they can still be screens apart.
func _show_state_list(marks: Dictionary) -> void:
	if is_instance_valid(_state_list):
		_state_list.queue_free()
	_state_list = null
	if marks.is_empty() or _state_focus == "" or not is_instance_valid(_graph_host):
		return
	var rows: Array = []  # [node_id, where, text]
	var node_marks: Dictionary = marks.get("nodes", {})
	for nid: String in node_marks:
		for mark: Dictionary in node_marks[nid]:
			if JourneyData.state_focus_key(str(mark["kind"]), str(mark["name"])) == _state_focus:
				rows.append([nid, _audit_node_label(nid), str(mark["text"])])
	var edge_marks: Dictionary = marks.get("edges", {})
	for key: String in edge_marks:
		var nid: String = key.get_slice(":", 0)
		var ei: int = int(key.get_slice(":", 1))
		for mark: Dictionary in edge_marks[key]:
			if JourneyData.state_focus_key(str(mark["kind"]), str(mark["name"])) == _state_focus:
				rows.append([nid, _state_choice_label(nid, ei), str(mark["text"])])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return str(a[1]) < str(b[1]))

	var panel: PanelContainer = PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -STATE_LIST_WIDTH - 12
	panel.offset_right = -12
	panel.offset_top = 12
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(UITheme.PANEL_BG, 0.94)
	style.border_color = UITheme.BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	var heading: Label = Label.new()
	var focus_name: String = _state_focus.get_slice(":", 1)
	if _state_focus.get_slice(":", 0) == "item":
		focus_name = _state_item_name(focus_name, _audit_item_table())  # ids mean nothing to an author
	heading.text = "%s — %d PLACE%s" % [focus_name, rows.size(), "" if rows.size() == 1 else "S"]
	UITheme.style_label(heading, UITheme.CYAN, 11, true)
	column.add_child(heading)
	if rows.is_empty():
		var none: Label = Label.new()
		none.text = "Nothing in this journey changes or checks it."
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UITheme.style_label(none, UITheme.TEXT_HINT, 11)
		column.add_child(none)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Grows with the list up to a cap, then scrolls; the map stays usable beneath it.
	scroll.custom_minimum_size = Vector2(
		0, mini(rows.size() * STATE_LIST_ROW_HEIGHT, STATE_LIST_MAX_HEIGHT)
	)
	column.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)
	for row: Array in rows:
		var button: Button = Button.new()
		button.text = "%s   %s" % [str(row[2]), str(row[1])]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = UITheme.wrap_tip("Show %s on the map" % str(row[1]))
		UITheme.style_button_subtle(button, UITheme.PURPLE_BRIGHT, 8, 3, 11)
		var node_id: String = str(row[0])
		button.pressed.connect(
			func() -> void:
				if _graph:
					_graph.select_graph_node(node_id)
					_graph.center_on(node_id)
		)
		list.add_child(button)
	_graph_host.add_child(panel)
	_state_list = panel


# An item's name for the ± STATE picker and list, or its id when the journey no longer has it.
func _state_item_name(id: String, items: Dictionary) -> String:
	var name: String = str((items.get(id, {}) as Dictionary).get("name", "")).strip_edges()
	return name if name != "" else id


# A fork choice as the where-used list names it: its fork, then the choice's own name or number.
func _state_choice_label(node_id: String, edge_index: int) -> String:
	var node: Dictionary = (_graph_model.get("nodes", {}) as Dictionary).get(node_id, {})
	var out: Array = node.get("out", [])
	var choice: String = ""
	if edge_index < out.size() and out[edge_index] is Dictionary:
		choice = str((out[edge_index] as Dictionary).get("name", "")).strip_edges()
	if choice == "":
		choice = "choice %d" % (edge_index + 1)
	return "%s → %s" % [_audit_node_label(node_id), choice]


# The picker's list: ALL, then every counter, then every flag — declared ones and any name the journey
# uses without declaring, which is marked so a misspelling stands out beside the real one.
func _fill_state_pick() -> void:
	_state_pick.clear()
	_state_pick.add_item("ALL")
	_state_pick.set_item_metadata(0, "")
	var entries: Array = []  # [label, focus key]
	var declared_counters: Array = []
	for def: Variant in _journey_counters:
		if def is Dictionary and str((def as Dictionary).get("name", "")) != "":
			declared_counters.append(str((def as Dictionary)["name"]))
	var counters: Array = declared_counters.duplicate()
	var item_effects: Array = []  # what each item does when used, for names only items change
	var items: Dictionary = _audit_item_table()
	for iid: String in items:
		item_effects.append(JourneyData.item_state_effects(items[iid]))
	var counter_names: Array = JourneyData.counter_uses_in_graph(_graph_model).keys()
	for effects: Dictionary in item_effects:
		counter_names.append_array((effects["counters"] as Dictionary).keys())
	for name: Variant in counter_names:
		if not counters.has(str(name)):
			counters.append(str(name))
	counters.sort()
	for name: String in counters:
		var undeclared: String = "" if declared_counters.has(name) else "  (undeclared)"
		entries.append(
			["# %s%s" % [name, undeclared], JourneyData.state_focus_key("counter", name)]
		)
	var declared_flags: Array = []
	for def: Variant in _journey_flags:
		if def is Dictionary and str((def as Dictionary).get("name", "")) != "":
			declared_flags.append(str((def as Dictionary)["name"]))
	var flags: Array = declared_flags.duplicate()
	var flag_names: Array = JourneyData.flag_names_in_graph(_graph_model)
	for effects: Dictionary in item_effects:
		flag_names.append_array(effects["flags"])
	for name: Variant in flag_names:
		if not flags.has(str(name)):
			flags.append(str(name))
	flags.sort()
	for name: String in flags:
		var undeclared: String = "" if declared_flags.has(name) else "  (undeclared)"
		entries.append(["⚑ %s%s" % [name, undeclared], JourneyData.state_focus_key("flag", name)])
	# Items: every one the journey gives, takes, sells or checks — not the whole registry.
	var touched: Dictionary = {}  # item id → true
	var marks: Dictionary = JourneyData.state_marks_in_graph(
		_graph_model, items, _journey_minigames
	)
	for group: String in ["nodes", "edges"]:
		for key: String in marks[group]:
			for mark: Dictionary in marks[group][key]:
				if str(mark["kind"]) == "item":
					touched[str(mark["name"])] = true
	var item_rows: Array = []
	for id: String in touched:
		item_rows.append([_state_item_name(id, items), id])
	item_rows.sort_custom(func(a: Array, b: Array) -> bool: return str(a[0]) < str(b[0]))
	for row: Array in item_rows:
		entries.append(["🎒 %s" % str(row[0]), JourneyData.state_focus_key("item", str(row[1]))])
	for entry: Array in entries:
		_state_pick.add_item(str(entry[0]))
		_state_pick.set_item_metadata(_state_pick.item_count - 1, str(entry[1]))
	# Keep the current pick selected; one that no longer exists falls back to ALL.
	var selected: int = 0
	for i: int in _state_pick.item_count:
		if str(_state_pick.get_item_metadata(i)) == _state_focus:
			selected = i
	_state_pick.select(selected)
	if selected == 0 and _state_focus != "":
		_state_focus = ""
		_refresh_graph()


# The nodes ⊞ ARRANGE works on alone: the selection, when it's two or more nodes. Empty means the whole graph.
func _arrange_selection() -> Array:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var selected: Array = _selected_graph_node_ids.filter(
		func(id: Variant) -> bool: return nodes.has(str(id))
	)
	return selected if selected.size() >= 2 else []


func _refresh_arrange_button() -> void:
	if _arrange_btn == null:
		return
	var selected: int = _arrange_selection().size()
	_arrange_btn.text = "⊞ ARRANGE %d" % selected if selected > 0 else "⊞ ARRANGE"
	_arrange_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				(
					"Arrange the %d selected nodes into tidy layers, by the links between them. They stay where they are; nothing else moves. Undoable with Ctrl+Z."
					% selected
				)
				if selected > 0
				else "Auto-arrange the graph into tidy layers (Sugiyama). Select two or more nodes to arrange just those. Undoable with Ctrl+Z."
			)
		)
	)


# Auto-arranges the graph into tidy Sugiyama layers (rows by depth, crossings reduced, x aligned to neighbours): the
# whole graph, or only the selected nodes when two or more are selected, which keep their place. One undo step; a
# whole-graph arrange frames the result. Manual positions are replaced — Ctrl+Z restores them.
func _on_arrange_pressed() -> void:
	if not _graph or (_graph_model.get("nodes", {}) as Dictionary).is_empty():
		return
	var selection: Array = _arrange_selection()
	_push_undo()
	# Capture each frame's current members BEFORE the relayout, so the frame can re-wrap them after.
	var groups: Array = _graph_model.get("groups", [])
	var members: Array = _frame_members()
	var frame_comments: Array = []  # note indices inside each frame — so the re-fit wraps them too
	for g: Dictionary in groups:
		frame_comments.append(_comments_in_rect(g.get("rect", Rect2())))
	# Snapshot node positions so pinned notes can follow their node through the relayout.
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var old_pos: Dictionary = {}
	for id: String in nodes:
		old_pos[id] = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
	if selection.is_empty():
		GraphLayout.auto_layout(_graph_model)
	else:
		GraphLayout.auto_layout_nodes(_graph_model, selection)
	# Pinned notes travel with their node: shift each by the delta its node moved.
	for c: Dictionary in _graph_model.get("comments", []):
		var nid: String = str(c.get("node_id", ""))
		if nid != "" and old_pos.has(nid) and nodes.has(nid):
			var moved: Vector2 = (nodes[nid] as Dictionary).get("pos", Vector2.ZERO) - old_pos[nid]
			c["pos"] = (c.get("pos", Vector2.ZERO) as Vector2) + moved
	# Re-fit each (non-empty) frame around its members' new positions — plus any notes inside it — so
	# nothing ends up outside the frame.
	for gi: int in groups.size():
		var ids: Array = members[gi]
		var cidx: Array = frame_comments[gi]
		if not (ids.is_empty() and cidx.is_empty()):
			(groups[gi] as Dictionary)["rect"] = _frame_rect_for(_content_bounds(ids, cidx))
	# Collapsed frames: re-apply their space-reclaim reflow against the fresh layout (nodes AND the other
	# frames below), so a later expand reverses against the arranged positions, not stale ones.
	for gi: int in groups.size():
		var g2: Dictionary = groups[gi]
		if g2.get("collapsed", false):
			g2["members"] = members[gi]
			_apply_frame_reflow(g2)
			_apply_frame_shift(g2, gi)
	_refresh_graph()
	if selection.is_empty():
		_graph.call_deferred("fit_to_view")
		_show_status("Arranged the graph into layers. Ctrl+Z to undo.", false)
	else:
		_graph.set_selection(selection)  # keep them selected, so arranging again or moving them is one click
		_show_status("Arranged the %d selected nodes. Ctrl+Z to undo." % selection.size(), false)


# ---------------------------------------------------------------------------
# Journey audit (⚖) — balance report
# ---------------------------------------------------------------------------

# The last audit result, reused by the side panel's ⚖ ON ARRIVAL block.
# Cleared on every structural mutation (_push_undo) — {} means "stale/none".
var _audit_result: Dictionary = {}
# Where the audited run begins: "" for START, or one of a sequel's STARTS FROM nodes, picked in the audit
# report. The report, the heatmap and ⚖ ON ARRIVAL all describe a run from there.
var _audit_start: String = ""
var _audit_btn: Button = null  # the first of the tools group, where the bar gets its first rule
var _traffic_btn: Button = null  # 🔥 heatmap toggle; forced off when the cache invalidates
var _state_btn: Button = null  # ± STATE overlay toggle; never on together with traffic
var _state_pick: OptionButton = null  # which counter or flag the overlay shows ("" = all)
var _state_focus: String = ""  # JourneyData.state_focus_key of the pick, or "" for ALL
var _state_list: Control = null  # the where-used panel over the map, while one name is picked
const STATE_LIST_WIDTH: float = 320.0
const STATE_LIST_ROW_HEIGHT: int = 26
const STATE_LIST_MAX_HEIGHT: int = 360


func _on_audit_pressed() -> void:
	if not _graph or (_graph_model.get("nodes", {}) as Dictionary).is_empty():
		_show_status("Nothing to audit — the journey is empty.", true)
		return
	_show_audit_modal(_run_audit())


# Every item a run of this journey can hold, as the audit and the ± STATE overlay read them:
# {item_id: {name, price, kind, effects}}. Built-ins from the registry, plus this journey's custom items
# from the live edit model — the registry only holds those after a test play, and then a stale copy.
# `kind` is "key" for a key item, which is what the audit's key checks look for.
func _audit_item_table() -> Dictionary:
	var items: Dictionary = {}
	for item_id: String in InventoryService.GetBuiltinItemIds():
		var data: Dictionary = InventoryService.GetItemData(item_id)
		items[item_id] = _audit_item_entry(data)
	for item: Dictionary in _journey_items:
		var id: String = str(item.get("id", ""))
		if id != "":
			items[id] = _audit_item_entry(item)
	return items


func _audit_item_entry(data: Dictionary) -> Dictionary:
	var is_key: bool = str(data.get("category", "")) == "key"
	return {
		"name": str(data.get("name", "")),
		"price": int(data.get("price", 0)),
		"kind": "key" if is_key else str(data.get("kind", "")),
		"effects": data.get("effects", []),
	}


# Runs JourneyAudit over the live graph model and caches the result. Baseline
# round scores/lengths are computed here (file I/O stays out of the pure core):
# each round's funscript is parsed once.
func _run_audit() -> Dictionary:
	_audit_result = JourneyAudit.audit(_audited_graph(), _audit_context())
	(_audit_result["findings"] as Array).append_array(_sequel_start_findings())
	return _audit_result


# A STARTS FROM row whose node is gone, as a finding: the audit report is where authors look for warnings, and
# before this the row's own menu and the save were the only places that said so.
func _sequel_start_findings() -> Array:
	var findings: Array = []
	var nodes: Dictionary = _graph_model.get("nodes", {})
	for row: Dictionary in JourneySequel.rows_without_their_start(_journey_sequel_link, nodes):
		(
			findings
			. append(
				(
					JourneyAudit
					. _finding(
						JourneyAudit.SEV_WARN,
						CAUSE_SEQUEL_START_GONE,
						"",
						-1,
						(
							'STARTS FROM: the node a run continued from "%s" starts at is gone, so that run starts at START. Pick another node under STARTS FROM in the journey\'s info, or clear the row.'
							% JourneySequel.row_label(row)
						)
					)
				)
			)
		)
	return findings


# The graph the audit walks: the journey from START, or from the STARTS FROM node picked in the report
# (_audit_start). A pick whose node is no longer a place a continued run begins falls back to START.
func _audited_graph() -> Dictionary:
	if not _sequel_start_nodes().has(_audit_start):
		_audit_start = ""
	if _audit_start == "":
		return _graph_model
	var from_there: Dictionary = _graph_model.duplicate()  # shallow: the same nodes, another start
	from_there["start"] = _audit_start
	return from_there


# Audits again from another place a run begins ("" = START) and shows that report in place of `showing`.
# The heatmap is of the run audited before, so it goes off, as it does when the graph changes.
func _audit_from(start: String, showing: Control) -> void:
	_audit_start = start
	if _traffic_btn and _traffic_btn.button_pressed:
		_traffic_btn.set_pressed_no_signal(false)
		if _graph:
			_graph.set_traffic({})
	showing.queue_free()
	_show_audit_modal(_run_audit())


# The audit report's picker of where the audited run begins: START, or a STARTS FROM node. Only a sequel
# with such a node has a choice to make; null for every other journey.
func _audit_start_picker(report: Control) -> Control:
	var starts: Array = _sequel_start_nodes()
	if starts.is_empty():
		return null
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	var label: Label = Label.new()
	label.text = "A RUN THAT BEGINS AT"
	UITheme.style_label(label, UITheme.DARK_TEXT, 11, false)
	row.add_child(label)
	var picker: OptionButton = OptionButton.new()
	var start_ids: Array = [""]
	picker.add_item("START")
	for start: String in starts:
		start_ids.append(start)
		picker.add_item(
			(
				"⏭ %s"
				% JourneyData.graph_node_label(
					_graph_model.get("nodes", {}), start, _journey_minigames
				)
			)
		)
	picker.selected = maxi(0, start_ids.find(_audit_start))
	picker.tooltip_text = (
		UITheme
		. wrap_tip(
			"START is where ▶ PLAY begins. A ⏭ node is where a run continued from the earlier journey begins (STARTS FROM). The findings, the heatmap and ON ARRIVAL are for the one picked."
		)
	)
	UITheme.style_option_button(picker)
	picker.item_selected.connect(
		func(index: int) -> void: _audit_from(str(start_ids[index]), report)
	)
	row.add_child(picker)
	return row


# What JourneyAudit needs besides the graph: the journey's items, counters and flags, and each round's
# baseline score and length, read from its funscript here so file I/O stays out of the pure core.
func _audit_context() -> Dictionary:
	var items: Dictionary = _audit_item_table()

	var round_scores: Dictionary = {}
	var round_lengths: Dictionary = {}
	var round_score_bounds: Dictionary = {}
	var round_length_bounds: Dictionary = {}
	for nid: String in _graph_model.get("nodes", {}):
		var node: Dictionary = _graph_model["nodes"][nid]
		if str(node.get("type", "")) != "round":
			continue
		var data: Dictionary = node.get("data", {})
		# A pool ("encounter") round has no funscript of its own — the runtime rolls one of its
		# entries — so scoring it off the round's (empty) funscript_path would count it as a
		# zero-score, zero-length round. Derive both from the entries instead.
		if str(data.get("round_type", "normal")) == "pool":
			var pstats: Dictionary = _pool_round_stats(data)
			if not pstats.is_empty():
				round_scores[nid] = int(pstats["score_avg"])
				round_lengths[nid] = int(pstats["len_avg"])
				round_score_bounds[nid] = {"lo": pstats["score_lo"], "hi": pstats["score_hi"]}
				round_length_bounds[nid] = {"lo": pstats["len_lo"], "hi": pstats["len_hi"]}
			continue
		var fs_path: String = str(data.get("funscript_path", ""))
		if fs_path != "" and FileAccess.file_exists(fs_path):
			var actions: Array = JourneyData.read_funscript_actions(fs_path)
			# Pending segments ship baked — score and time what will actually play.
			actions = JourneyData.build_edl_action_points(
				actions, JourneyData.normalize_segments(data)
			)
			round_scores[nid] = JourneyAudit.baseline_score(actions)
			if not actions.is_empty():
				round_lengths[nid] = int((actions[-1] as Vector2).x)

	return {
		"items": items,
		"counters": _journey_counters,
		"flags": _journey_flags,
		"round_scores": round_scores,
		"round_lengths": round_lengths,
		"round_score_bounds": round_score_bounds,
		"round_length_bounds": round_length_bounds,
		"journey_axes": _journey_axes(),
		"tags": _journey_tags,
		"minigames": _journey_minigames,
		"characters": _journey_characters,
	}


# How long a run is expected to take, for the journey's card and page: the audit's average for a run from
# START, or from any node a continued run begins at (a sequel's STARTS FROM), whichever is longest, to match
# the ROUNDS shown beside it (JourneyScanner._most_rounds_in_a_run). 0 for a graph that can't be audited.
func _estimated_duration_ms() -> int:
	var context: Dictionary = _audit_context()
	var from_start: Dictionary = JourneyAudit.audit(_graph_model, context)
	if _audit_start == "":
		_audit_result = from_start  # the same audit the report would run: kept for it
	var longest: int = _average_duration_ms(from_start)
	for start: String in _sequel_start_nodes():
		var from_there: Dictionary = _graph_model.duplicate()  # shallow: the same nodes, another start
		from_there["start"] = start
		longest = maxi(longest, JourneyAudit.average_duration_ms(from_there, context))
	return longest


func _average_duration_ms(audit: Dictionary) -> int:
	var duration: Dictionary = (audit.get("stats", {}) as Dictionary).get("duration_ms", {})
	return int(duration.get("avg", 0))


# Every secondary axis the journey carries a script for, in surge-to-pitch order: its rounds and pool
# entries (sibling files included), the boss attacks in their timelines, and its own override items.
# Built-in shop overrides don't count — a random shop can offer any of them, so they'd mark everything.
func _journey_axes() -> Array:
	var found: Dictionary = {}
	var listings: Dictionary = {}  # each folder listed once, however many rounds live in it
	for nid: String in _graph_model.get("nodes", {}):
		var node: Dictionary = _graph_model["nodes"][nid]
		if str(node.get("type", "")) != "round":
			continue
		var data: Dictionary = node.get("data", {})
		var holders: Array = [data]
		holders.append_array(data.get("pool_entries", []) as Array)
		for holder: Variant in holders:
			if not (holder is Dictionary):
				continue
			for axis: Variant in ImportScanner.scripted_axes(holder, listings):
				found[str(axis)] = true
			_note_attack_axes((holder as Dictionary).get("timeline", {}), found)
	for it: Dictionary in _journey_items:
		if str(it.get("category", "")) == "override":
			var item_axes: Dictionary = (it.get("scripts", {}) as Dictionary).get("axes", {})
			for axis: Variant in item_axes:
				if str(item_axes[axis]) != "":
					found[str(axis)] = true
	var ordered: Array = []
	for axis: String in JourneyData.AXIS_SUFFIXES:
		if found.has(axis):
			ordered.append(axis)
	return ordered


# Adds the axes a timeline's boss attacks carry scripts for to `found`.
func _note_attack_axes(timeline: Variant, found: Dictionary) -> void:
	if not (timeline is Dictionary):
		return
	for event: Variant in (timeline as Dictionary).get("events", []) as Array:
		if not (event is Dictionary) or str(event.get("track", "")) != RoundTimeline.TRACK_ATTACK:
			continue
		var axes: Dictionary = ((event as Dictionary).get("scripts", {}) as Dictionary).get(
			"axes", {}
		)
		for axis: Variant in axes:
			if str(axes[axis]) != "":
				found[str(axis)] = true


# Baseline score + funscript length across a pool round's entries. The runtime rolls ONE entry
# by weight, so the audit models the weighted MEAN (the expected value the Monte-Carlo pass
# uses) plus the min/max an actual run can hit (the interval walk's real bounds). An entry with
# a missing/unreadable funscript contributes 0, exactly as a round with no script would.
# Entries never carry a trim (the save bakes them untrimmed). Returns {} for an empty pool.
func _pool_round_stats(data: Dictionary) -> Dictionary:
	var entries: Array = data.get("pool_entries", [])
	if entries.is_empty():
		return {}
	var score_lo: int = -1
	var score_hi: int = 0
	var len_lo: int = -1
	var len_hi: int = 0
	var score_wsum: float = 0.0
	var len_wsum: float = 0.0
	var wtotal: float = 0.0
	for e: Dictionary in entries:
		var s: int = 0
		var ms: int = 0
		var p: String = str(e.get("funscript_path", ""))
		if p != "" and FileAccess.file_exists(p):
			var actions: Array = JourneyData.read_funscript_actions(p)
			s = JourneyAudit.baseline_score(actions)
			if not actions.is_empty():
				ms = int((actions[-1] as Vector2).x)
		var w: float = float(maxi(1, int(e.get("weight", 1))))
		score_wsum += s * w
		len_wsum += ms * w
		wtotal += w
		score_lo = s if score_lo < 0 else mini(score_lo, s)
		score_hi = maxi(score_hi, s)
		len_lo = ms if len_lo < 0 else mini(len_lo, ms)
		len_hi = maxi(len_hi, ms)
	if wtotal <= 0.0:
		return {}
	return {
		"score_avg": roundi(score_wsum / wtotal),
		"len_avg": roundi(len_wsum / wtotal),
		"score_lo": maxi(0, score_lo),
		"score_hi": score_hi,
		"len_lo": maxi(0, len_lo),
		"len_hi": len_hi,
	}


# Arrival-state summary at a node for the side panel: coins/score bounds from
# the interval walk, averages + reach share from the Monte-Carlo pass. Returns
# {} when no audit is cached (never run, or invalidated by a structural edit)
# or the node wasn't reachable in the analysis.
func audit_arrival_info(node_id: String) -> Dictionary:
	if _audit_result.is_empty():
		return {}
	var coins: Dictionary = (_audit_result.get("coins", {}) as Dictionary).get(node_id, {})
	if coins.is_empty():
		return {}
	var score: Dictionary = (_audit_result.get("last_score", {}) as Dictionary).get(node_id, {})
	var visits: Dictionary = _audit_result.get("visits", {})
	var runs: int = maxi(1, int(visits.get("runs", 1)))
	return {
		"coins_lo": int(coins["lo"]),
		"coins_hi": int(coins["hi"]),
		"coins_avg": float((visits.get("avg_arrival_coins", {}) as Dictionary).get(node_id, 0.0)),
		"score_lo": int(score.get("lo", 0)),
		"score_hi": int(score.get("hi", 0)),
		"score_avg": float((visits.get("avg_arrival_score", {}) as Dictionary).get(node_id, 0.0)),
		"seen_pct": int((visits.get("nodes", {}) as Dictionary).get(node_id, 0)) * 100.0 / runs,
		"counters": _arrival_counters(visits, node_id),
	}


# Each declared counter's average value on arrival at one node, as [{name, label, avg}] in the order
# they were declared. Only counters the node was actually reached with appear — a counter the sim
# never carried here has nothing to average.
func _arrival_counters(visits: Dictionary, node_id: String) -> Array:
	var per_counter: Dictionary = visits.get("avg_arrival_counters", {})
	var out: Array = []
	for def: Variant in _journey_counters:
		if not (def is Dictionary):
			continue
		var name: String = str((def as Dictionary).get("name", ""))
		if name == "" or not per_counter.has(name):
			continue
		var by_node: Dictionary = per_counter[name]
		if not by_node.has(node_id):
			continue
		(
			out
			. append(
				{
					"name": name,
					"label": str((def as Dictionary).get("label", "")),
					"avg": float(by_node[node_id]),
				}
			)
		)
	return out


# Side-panel refresh button: recompute the audit, then rebuild the panel so
# the ⚖ ON ARRIVAL block shows the fresh numbers.
func refresh_arrival_audit(node_id: String) -> void:
	_run_audit()
	_side_renderer.show_graph_node_editor(node_id)


# The audit report: findings grouped worst-first, each anchored to its node by
# display name. Advisory only — nothing here blocks saving.
# The audit report. Two columns: the SUMMARY (stat cards, then the counters table) on the left, the
# FINDINGS on the right, each scrolling on its own. It used to be one 760×560 stack with the summary
# fixed above the findings, so on a big journey — more counters, more cards — the findings list was
# squeezed to a couple of lines.
func _show_audit_modal(result: Dictionary) -> void:
	var vp: Vector2 = get_viewport_rect().size
	var modal_size: Vector2i = Vector2i(mini(1500, int(vp.x * 0.94)), mini(1000, int(vp.y * 0.92)))
	var parts: Dictionary = UITheme.build_centered_modal(
		"JOURNEY AUDIT", UITheme.PURPLE_BRIGHT, modal_size
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]

	var findings: Array = result.get("findings", [])
	var runs: int = int((result.get("visits", {}) as Dictionary).get("runs", 0))

	var start_picker: Control = _audit_start_picker(modal)
	if start_picker != null:
		vbox.add_child(start_picker)

	var columns: HBoxContainer = HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 16)
	vbox.add_child(columns)

	var summary: Control = _audit_summary_column(
		result.get("stats", {}), result.get("counters", [])
	)
	if summary != null:
		columns.add_child(summary)
		var divider: VSeparator = VSeparator.new()
		divider.add_theme_color_override("separator", UITheme.SEPARATOR)
		columns.add_child(divider)

	# Clicking a finding closes the report and locates its node on the canvas.
	var jump := func(node_id: String) -> void:
		if node_id == "" or not (_graph_model.get("nodes", {}) as Dictionary).has(node_id):
			return
		modal.queue_free()
		if _graph:
			_graph.select_graph_node(node_id)
			_graph.center_on(node_id)
	columns.add_child(_audit_findings_column(findings, jump))

	var foot: Label = Label.new()
	foot.text = (
		tr(
			"Baseline model: completes every round, endures curses, buys only what locked paths ahead require."
		)
		+ (tr(" Traffic from %d simulated runs.") % runs if runs > 0 else "")
	)
	UITheme.style_label(foot, UITheme.DARK_TEXT, 10, false)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(foot)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var close_btn: Button = Button.new()
	close_btn.text = "CLOSE"
	close_btn.custom_minimum_size = Vector2(120, 0)
	UITheme.style_button(close_btn, UITheme.PURPLE_MID)
	close_btn.pressed.connect(modal.queue_free)
	btn_row.add_child(close_btn)
	vbox.add_child(btn_row)

	add_child(modal)


# The report's left column: the journey-wide numbers, then the counters table. Null when the audit
# produced neither, so the findings take the whole width instead of sitting beside an empty column.
func _audit_summary_column(stats: Dictionary, counters: Array) -> Control:
	if stats.is_empty() and counters.is_empty():
		return null
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 0.85  # a little narrower than the findings, which are prose
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Right-hand gutter so the scrollbar sits clear of the cards.
	var gutter: MarginContainer = MarginContainer.new()
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 16)
	scroll.add_child(gutter)
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	gutter.add_child(column)

	var heading: Label = Label.new()
	heading.text = "SUMMARY"
	UITheme.style_label(heading, UITheme.CYAN, 11, true)
	column.add_child(heading)
	if not stats.is_empty():
		column.add_child(_audit_stats_strip(stats))
	if not counters.is_empty():
		var sep: HSeparator = HSeparator.new()
		sep.add_theme_color_override("separator", UITheme.SEPARATOR)
		column.add_child(sep)
		column.add_child(_audit_counters_block(counters))
	return scroll


# The report's right column: one toggle per severity with its count, then the findings, worst first.
# The toggles filter rather than jump — on a large journey the INFO notes can outnumber everything
# else, and hiding them is how an author gets to the handful of warnings that matter.
func _audit_findings_column(findings: Array, jump: Callable) -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)

	var heading: Label = Label.new()
	heading.text = "FINDINGS"
	UITheme.style_label(heading, UITheme.CYAN, 11, true)
	column.add_child(heading)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var gutter: MarginContainer = MarginContainer.new()
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 16)
	scroll.add_child(gutter)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	gutter.add_child(list)

	if findings.is_empty():
		column.add_child(scroll)
		var ok_lbl: Label = Label.new()
		ok_lbl.text = "NO ISSUES FOUND — every gate is reachable and affordable."
		UITheme.style_label(ok_lbl, UITheme.OK, 13, true)
		ok_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(ok_lbl)
		return column

	# Worst first: dead content, then per-route warnings, then info.
	var severities: Array = [
		{"key": JourneyAudit.SEV_DEAD, "text": "DEAD", "color": UITheme.ERROR_SOFT},
		{"key": JourneyAudit.SEV_WARN, "text": "WARN", "color": UITheme.AMBER},
		{"key": JourneyAudit.SEV_INFO, "text": "INFO", "color": UITheme.CYAN},
	]
	var shown: Dictionary = {}  # severity → whether its findings are listed
	var fill: Callable = func() -> void:
		for child: Node in list.get_children():
			child.queue_free()
		for sev: Dictionary in severities:
			if not bool(shown.get(sev["key"], false)):
				continue
			for f: Dictionary in findings:
				if str(f.get("severity", "")) == sev["key"]:
					list.add_child(_audit_finding_row(f, jump))

	var filters: HBoxContainer = HBoxContainer.new()
	filters.add_theme_constant_override("separation", 8)
	for sev: Dictionary in severities:
		var count: int = 0
		for f: Dictionary in findings:
			if str(f.get("severity", "")) == sev["key"]:
				count += 1
		shown[sev["key"]] = count > 0
		var toggle: Button = Button.new()
		toggle.text = "%s  %d" % [sev["text"], count]
		toggle.toggle_mode = true
		toggle.button_pressed = count > 0
		toggle.disabled = count == 0
		toggle.focus_mode = Control.FOCUS_NONE
		toggle.tooltip_text = UITheme.wrap_tip("Show or hide %s findings" % str(sev["text"]))
		UITheme.style_button(toggle, sev["color"], 12, 6, 12)
		# A toggle that is on and hovered has a look of its own; without these it fell back to the
		# default theme's and flickered grey under the cursor.
		toggle.add_theme_stylebox_override("hover_pressed", toggle.get_theme_stylebox("pressed"))
		toggle.add_theme_color_override(
			"font_hover_pressed_color", toggle.get_theme_color("font_pressed_color")
		)
		var key: String = sev["key"]
		toggle.toggled.connect(
			func(on: bool) -> void:
				shown[key] = on
				fill.call()
		)
		filters.add_child(toggle)
	column.add_child(filters)
	column.add_child(scroll)
	fill.call()
	return column


# Where the simulated runs left each declared counter, against the range it was given. The bounds are
# the author's intent and the spread is what the journey actually does with them; side by side, a
# range that is too tight or too generous shows up without reading a single node.
func _audit_counters_block(counters: Array) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	var hdr: Label = Label.new()
	hdr.text = "COUNTERS"
	UITheme.style_label(hdr, UITheme.CYAN, 11, true)
	box.add_child(hdr)

	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 2)
	# HIGHEST is the peak a run passed through; ENDS AT is where runs finish. They differ for anything
	# that is spent as well as earned, and the gap between them is the counter's actual working range.
	for head: String in ["COUNTER", "RANGE", "HIGHEST", "ENDS AT", "AT ITS LIMIT"]:
		var h: Label = Label.new()
		h.text = head
		UITheme.style_label(h, UITheme.TEXT_HINT, 10, false)
		grid.add_child(h)

	for row: Variant in counters:
		var c: Dictionary = row
		var name: Label = Label.new()
		var label: String = str(c.get("label", "")).strip_edges()
		name.text = str(c.get("name", ""))
		name.tooltip_text = (
			UITheme.wrap_tip(str(c.get("note", ""))) if str(c.get("note", "")) != "" else ""
		)
		name.mouse_filter = Control.MOUSE_FILTER_PASS
		if label != "":
			name.text += "  “%s”" % label
		UITheme.style_label(name, UITheme.WHITE_SOFT, 11, false)
		grid.add_child(name)

		var range_lbl: Label = Label.new()
		range_lbl.text = JourneyData.counter_range_text(c)
		UITheme.style_label(range_lbl, UITheme.PURPLE_BRIGHT, 11, false)
		grid.add_child(range_lbl)

		var peak: Label = Label.new()
		peak.text = "%d" % int(c.get("peak", 0))
		UITheme.style_label(peak, UITheme.WHITE_SOFT, 11, false)
		grid.add_child(peak)

		var ends: Label = Label.new()
		ends.text = (
			"%d" % int(c.get("lo", 0))
			if int(c.get("lo", 0)) == int(c.get("hi", 0))
			else (
				tr("%d – %d  (avg %.1f)")
				% [int(c.get("lo", 0)), int(c.get("hi", 0)), float(c.get("avg", 0.0))]
			)
		)
		UITheme.style_label(ends, UITheme.WHITE_SOFT, 11, false)
		grid.add_child(ends)

		var pinned: Label = Label.new()
		var pct: float = float(c.get("absorbed_pct", 0.0))
		pinned.text = "—" if pct <= 0.0 else tr("%d%% of runs") % roundi(pct)
		UITheme.style_label(
			pinned,
			UITheme.STATUS_WARNING if pct >= JourneyAudit.COUNTER_PINNED_PCT else UITheme.DARK_TEXT,
			11,
			false
		)
		grid.add_child(pinned)

	box.add_child(grid)
	return box


func _audit_finding_row(f: Dictionary, jump: Callable) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var sev: String = str(f.get("severity", ""))
	var tag: Label = Label.new()
	var tag_color: Color = UITheme.CYAN
	var tag_text: String = "INFO"
	if sev == JourneyAudit.SEV_DEAD:
		tag_color = UITheme.ERROR_SOFT
		tag_text = "DEAD"
	elif sev == JourneyAudit.SEV_WARN:
		tag_color = UITheme.AMBER
		tag_text = "WARN"
	tag.text = tag_text
	tag.custom_minimum_size = Vector2(52, 0)
	UITheme.style_label(tag, tag_color, 11, true)
	row.add_child(tag)

	var node_id: String = str(f.get("node_id", ""))
	var body: Label = Label.new()
	# A journey-wide finding (a counter's range, say) belongs to no node, so it carries none: prefixing
	# it with a node label would send the reader looking for a place that isn't the problem.
	body.text = (
		str(f.get("msg", ""))
		if node_id == ""
		else "%s — %s" % [_audit_node_label(node_id), str(f.get("msg", ""))]
	)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(body, UITheme.WHITE_SOFT, 12, false)
	row.add_child(body)

	if node_id == "":
		return row

	# Whole-row click → jump to the node (labels ignore mouse, so the row gets it).
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.tooltip_text = UITheme.wrap_tip("Click to locate this node on the canvas")
	row.gui_input.connect(
		func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
				jump.call(node_id)
	)
	return row


# A node's display name for the report: its authored name/title, else its type.
func _audit_node_label(node_id: String) -> String:
	var node: Dictionary = (_graph_model.get("nodes", {}) as Dictionary).get(node_id, {})
	var data: Dictionary = node.get("data", {})
	var name: String = str(data.get("name", data.get("title", ""))).strip_edges()
	var type: String = str(node.get("type", "?")).to_upper()
	return '%s "%s"' % [type, name] if name != "" else type


# The journey-wide summary above the findings: a 2×2 grid of stat cards (big
# average, small range detail), an endings ratio bar, and the save-spacing bar.
# Route bounds come from the interval walk, averages from the simulated runs.
func _audit_stats_strip(stats: Dictionary) -> Control:
	var strip: VBoxContainer = VBoxContainer.new()
	strip.add_theme_constant_override("separation", 8)

	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	strip.add_child(grid)

	var coins: Dictionary = stats.get("end_coins", {})
	if coins.has("lo"):
		grid.add_child(
			_audit_stat_card(
				"COINS AT END",
				"♦ %d" % roundi(coins["avg"]),
				"range ♦ %d – %d" % [coins["lo"], coins["hi"]]
			)
		)

	var score: Dictionary = stats.get("total_score", {})
	var best: Dictionary = stats.get("best_round", {})
	if score.has("lo"):
		var best_line: String = ""
		if str(best.get("node_id", "")) != "":
			best_line = (
				"best: %s (%d)" % [_audit_node_label(str(best["node_id"])), int(best["score"])]
			)
		grid.add_child(
			_audit_stat_card(
				"TOTAL SCORE",
				"%d" % roundi(score["avg"]),
				"range %d – %d" % [score["lo"], score["hi"]],
				best_line
			)
		)

	var rounds: Dictionary = stats.get("rounds", {})
	var dur: Dictionary = stats.get("duration_ms", {})
	if rounds.has("lo"):
		var sub: String = "%d – %d rounds" % [rounds["lo"], rounds["hi"]]
		if dur.has("lo") and int(dur["hi"]) > 0:
			sub += "  ·  %s – %s" % [_audit_mmss(int(dur["lo"])), _audit_mmss(int(dur["hi"]))]
		grid.add_child(_audit_stat_card("RUN LENGTH", "≈ %.1f rounds" % float(rounds["avg"]), sub))

	var cp: Dictionary = stats.get("checkpoints", {})
	if not cp.is_empty():
		var count: int = int(cp.get("count", 0))
		var value: String = "%d saves" % count if count > 0 else "none"
		var sub: String = ""
		if int(cp.get("longest_ms", 0)) > 0:
			sub = (
				"stretch %s – %s  ·  avg %s"
				% [
					_audit_mmss(int(cp.get("shortest_ms", 0))),
					_audit_mmss(int(cp.get("longest_ms", 0))),
					_audit_mmss(roundi(float(cp.get("avg_ms", 0.0)))),
				]
			)
		grid.add_child(_audit_stat_card("CHECKPOINTS", value, sub))

	var endings: Array = stats.get("endings", [])
	if endings.size() > 1:
		strip.add_child(_audit_endings_bar(endings))

	var cp_bar: Dictionary = stats.get("cp_bar", {})
	if int(cp_bar.get("total_ms", 0)) > 0 and (cp_bar.get("segments", []) as Array).size() > 0:
		strip.add_child(_audit_checkpoint_bar(cp_bar))

	return strip


# One stat card: dim caption, big value, small detail line(s). `sub2_text`
# adds a second detail line when non-empty (long details bleed off one line).
func _audit_stat_card(
	caption_text: String, value_text: String, sub_text: String, sub2_text: String = ""
) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.CARD_BG
	style.border_color = UITheme.PURPLE_DARK
	style.set_border_width_all(1)
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)

	var caption: Label = Label.new()
	caption.text = caption_text
	UITheme.style_label(caption, UITheme.PURPLE_TEXT, 10, true)
	col.add_child(caption)

	var value: Label = Label.new()
	value.text = value_text
	UITheme.style_label(value, UITheme.WHITE_SOFT, 18, true)
	col.add_child(value)

	var sub: Label = Label.new()
	sub.text = sub_text
	sub.clip_text = true
	UITheme.style_label(sub, UITheme.DARK_TEXT, 10, false)
	col.add_child(sub)

	if sub2_text != "":
		var sub2: Label = Label.new()
		sub2.text = sub2_text
		sub2.clip_text = true
		UITheme.style_label(sub2, UITheme.DARK_TEXT, 10, false)
		col.add_child(sub2)
	return panel


# Endings as a stacked ratio bar: one tinted segment per ending, width by its
# share of simulated runs, labelled inline (name + %).
func _audit_endings_bar(endings: Array) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var caption: Label = Label.new()
	caption.text = "ENDINGS  (SHARE OF SIMULATED RUNS)"
	UITheme.style_label(caption, UITheme.PURPLE_TEXT, 10, true)
	box.add_child(caption)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	bar.custom_minimum_size = Vector2(0, 24)
	var palette: Array = [
		UITheme.PURPLE_BRIGHT, UITheme.CYAN, UITheme.MAGENTA, UITheme.AMBER, UITheme.TOXIC_GREEN
	]
	for i: int in endings.size():
		var e: Dictionary = endings[i]
		var seg: PanelContainer = PanelContainer.new()
		var seg_style: StyleBoxFlat = StyleBoxFlat.new()
		seg_style.bg_color = (palette[i % palette.size()] as Color).darkened(0.45)
		seg_style.set_corner_radius_all(UITheme.CORNER_RADIUS)
		seg.add_theme_stylebox_override("panel", seg_style)
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.size_flags_stretch_ratio = maxf(0.02, float(e["pct"]))
		seg.tooltip_text = UITheme.wrap_tip(
			"%s — %.1f%%" % [_audit_node_label(str(e["node_id"])), float(e["pct"])]
		)
		var lbl: Label = Label.new()
		lbl.text = "%s  %.0f%%" % [_audit_node_label(str(e["node_id"])), float(e["pct"])]
		lbl.clip_text = true
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UITheme.style_label(lbl, UITheme.WHITE_SOFT, 10, false)
		seg.add_child(lbl)
		bar.add_child(seg)
	box.add_child(bar)
	return box


# Save spacing along the worst-case (longest-playtime) route: one segment per
# checkpoint stretch, width by playtime, tinted by how close the stretch runs
# to the 30-minute finding threshold; ◆ ticks mark the checkpoints between.
func _audit_checkpoint_bar(cp_bar: Dictionary) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var caption: Label = Label.new()
	caption.text = "CHECKPOINT SPACING  (WORST-CASE ROUTE)"
	UITheme.style_label(caption, UITheme.PURPLE_TEXT, 10, true)
	box.add_child(caption)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	bar.custom_minimum_size = Vector2(0, 14)
	var segments: Array = cp_bar.get("segments", [])
	for i: int in segments.size():
		if i > 0:
			var tick: Label = Label.new()
			tick.text = "◆"
			tick.tooltip_text = UITheme.wrap_tip("Checkpoint")
			UITheme.style_label(tick, UITheme.CYAN, 11, false)
			bar.add_child(tick)
		var seg: Dictionary = segments[i]
		var ms: int = int(seg["ms"])
		var tint: Color = UITheme.TOXIC_GREEN
		if ms > JourneyAudit.CHECKPOINT_GAP_MS:
			tint = UITheme.ERROR_SOFT
		elif ms > JourneyAudit.CHECKPOINT_GAP_MS * 2 / 3:
			tint = UITheme.AMBER
		var block: PanelContainer = PanelContainer.new()
		var seg_style: StyleBoxFlat = StyleBoxFlat.new()
		seg_style.bg_color = tint.darkened(0.5)
		seg_style.set_corner_radius_all(UITheme.CORNER_RADIUS)
		block.add_theme_stylebox_override("panel", seg_style)
		block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		block.size_flags_stretch_ratio = maxf(0.02, float(ms))
		block.tooltip_text = UITheme.wrap_tip(
			tr("%d rounds · %s") % [int(seg["rounds"]), _audit_mmss(ms)]
		)
		bar.add_child(block)
	box.add_child(bar)
	return box


func _audit_mmss(ms: int) -> String:
	var total_s: int = ms / 1000
	return "%d:%02d" % [total_s / 60, total_s % 60]


# ── Canvas right-click context menu ──────────────────────────────────────────


# GraphView reports a right-click on empty canvas with the world position under the cursor; open the
# menu there. Houses the old 🗒 NOTE / ▭ GROUP / ⌨ SHORTCUTS toolbar actions plus node creation, all
# dropping at the click position.
func _on_canvas_context_menu_requested(world_pos: Vector2) -> void:
	_show_canvas_context_menu(world_pos)


# A small styled popup at the mouse: add a round / shop / storyboard / fork, a note or a group at the
# cursor, or open the shortcuts overlay. The PopupPanel closes itself on an outside click.
func _show_canvas_context_menu(world_pos: Vector2) -> void:
	if not _graph:
		return
	var popup: PopupPanel = PopupPanel.new()
	popup.wrap_controls = true
	add_child(popup)

	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = UITheme.PANEL_BG
	panel_style.border_color = UITheme.PURPLE_BRIGHT
	panel_style.border_width_left = 2
	panel_style.border_width_right = 2
	panel_style.border_width_top = 2
	panel_style.border_width_bottom = 2
	panel_style.content_margin_left = 8
	panel_style.content_margin_right = 8
	panel_style.content_margin_top = 8
	panel_style.content_margin_bottom = 8
	popup.add_theme_stylebox_override("panel", panel_style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.custom_minimum_size = Vector2(190, 0)
	popup.add_child(vbox)

	# Add-node actions — each drops a fresh node centred on the click.
	for spec: Array in [
		["＋ ROUND", "round"],
		["＋ SHOP", "shop"],
		["＋ STORYBOARD", "storyboard"],
		["＋ FORK", "fork"],
		["＋ CHECKPOINT", "checkpoint"],
		["＋ MINI-GAME", "minigame"],
		["＋ LOOP", "loop"],
	]:
		var t: String = spec[1]
		var node_b: Button = _ctx_menu_button(
			spec[0],
			UITheme.PURPLE_BRIGHT,
			func() -> void:
				popup.queue_free()
				if t == "loop":
					_create_loop_pair(world_pos)  # a linked Loop Start + Loop End
				else:
					_create_graph_node(t, world_pos)
		)
		vbox.add_child(node_b)

	vbox.add_child(_ctx_menu_separator())
	var note_b: Button = _ctx_menu_button(
		"🗒 NOTE",
		UITheme.AMBER,
		func() -> void:
			popup.queue_free()
			_add_comment(world_pos)
	)
	vbox.add_child(note_b)
	var group_b: Button = _ctx_menu_button(
		"▭ GROUP",
		UITheme.PURPLE_MID,
		func() -> void:
			popup.queue_free()
			_add_frame(world_pos)
	)
	vbox.add_child(group_b)

	vbox.add_child(_ctx_menu_separator())
	var keys_b: Button = _ctx_menu_button(
		"⌨ SHORTCUTS",
		UITheme.PURPLE_MID,
		func() -> void:
			popup.queue_free()
			_show_shortcuts_overlay()
	)
	vbox.add_child(keys_b)

	popup.reset_size()
	popup.position = Vector2i(get_global_mouse_position())
	popup.popup()


# Right-click on a node → a small popup to make it the journey's start. The "start" is the single
# entry point the runtime plays from and the save-time reachability check walks out from; every node
# not reachable from it is flagged as an unplayable island. Mirrors the canvas menu's styling. The same
# menu selects everything after the node, and splits nodes off into a sequel (_begin_split).
func _on_node_context_menu_requested(node_id: String) -> void:
	_show_node_context_menu(node_id)


func _show_node_context_menu(node_id: String) -> void:
	if not _graph or not (_graph_model.get("nodes", {}) as Dictionary).has(node_id):
		return
	var popup: PopupPanel = PopupPanel.new()
	popup.wrap_controls = true
	add_child(popup)

	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = UITheme.PANEL_BG
	panel_style.border_color = UITheme.PURPLE_BRIGHT
	panel_style.border_width_left = 2
	panel_style.border_width_right = 2
	panel_style.border_width_top = 2
	panel_style.border_width_bottom = 2
	panel_style.content_margin_left = 8
	panel_style.content_margin_right = 8
	panel_style.content_margin_top = 8
	panel_style.content_margin_bottom = 8
	popup.add_theme_stylebox_override("panel", panel_style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.custom_minimum_size = Vector2(190, 0)
	popup.add_child(vbox)

	var already_start: bool = str(_graph_model.get("start", "")) == node_id
	var start_b: Button = _ctx_menu_button(
		"✓ START NODE" if already_start else "★ SET AS START",
		UITheme.CYAN,
		func() -> void:
			popup.queue_free()
			_set_node_as_start(node_id)
	)
	vbox.add_child(start_b)

	# Default aftercare entry: a round, a storyboard or a silent fork.
	if JourneyGraph.can_begin_aftercare(_graph_model["nodes"][node_id]):
		var already_finish: bool = _journey_finish_node == node_id
		var finish_b: Button = _ctx_menu_button(
			"✓ DEFAULT AFTERCARE  (clear)" if already_finish else "🏁 SET AS DEFAULT AFTERCARE",
			UITheme.MAGENTA,
			func() -> void:
				popup.queue_free()
				_toggle_node_as_finish(node_id)
		)
		vbox.add_child(finish_b)

	# SPLIT INTO A SEQUEL takes the selection when this node is part of one, else this node alone.
	vbox.add_child(_ctx_menu_separator())
	var after_b: Button = _ctx_menu_button(
		"→ SELECT EVERYTHING AFTER THIS",
		UITheme.PURPLE_MID,
		func() -> void:
			popup.queue_free()
			_select_everything_after(node_id)
	)
	vbox.add_child(after_b)
	# A selected node splits the whole selection, with the notes and groups picked alongside it.
	var splits_the_selection: bool = _selected_graph_node_ids.has(node_id)
	var split_ids: Array = (
		_selected_graph_node_ids.duplicate() if splits_the_selection else [node_id]
	)
	var split_picks: Dictionary = _canvas_picks() if splits_the_selection else {}
	var split_b: Button = _ctx_menu_button(
		(
			"⏭ SPLIT INTO A SEQUEL (%d)" % split_ids.size()
			if splits_the_selection
			else "⏭ SPLIT INTO A SEQUEL"
		),
		UITheme.AMBER,
		func() -> void:
			popup.queue_free()
			_begin_split(split_ids, split_picks)
	)
	vbox.add_child(split_b)

	popup.reset_size()
	popup.position = Vector2i(get_global_mouse_position())
	popup.popup()


# Designates `node_id` as the start node. Undoable; refreshes so the START badge moves and the
# reachability ("unreachable island") badges re-evaluate against the new entry point.
func _set_node_as_start(node_id: String) -> void:
	if str(_graph_model.get("start", "")) == node_id:
		return
	_push_undo()
	_graph_model["start"] = node_id
	_refresh_graph()
	_show_status("Start set — the journey now begins at this node.", false)


# Sets (or clears, if already set) `node_id` as the journey's DEFAULT aftercare entry — which alone is what
# offers "I came" on rounds without a link of their own. Undoable: undo restores the default with the
# graph, since deleting, cutting and pasting its node change it too. The refresh re-badges the node and
# re-evaluates reachability (aftercare is exempt from unreachable).
func _toggle_node_as_finish(node_id: String) -> void:
	_push_undo()
	_clip_default_aftercare = ""  # the author has chosen; a later paste does not change it
	if _journey_finish_node == node_id:
		_journey_finish_node = ""
		_refresh_graph()
		_show_status("Default aftercare cleared.", false)
	else:
		_journey_finish_node = node_id
		_refresh_graph()
		_show_status(
			'Default aftercare set — "I came" plays from here unless a round links its own.', false
		)


# Finds a node on the canvas for the author: selects it (its editor opens) and centres the view on it.
# Used where a node has no visible connection to follow — e.g. the default aftercare, which nothing in
# the journey leads to and so can sit anywhere.
func _locate_graph_node(node_id: String) -> void:
	if node_id == "" or not (_graph_model.get("nodes", {}) as Dictionary).has(node_id):
		return
	_graph.select_graph_node(node_id)
	_graph.center_on(node_id)


# One left-aligned, full-width button for the canvas context menu.
func _ctx_menu_button(text: String, accent: Color, on_press: Callable) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(b, accent)
	b.pressed.connect(on_press)
	return b


# A thin divider between context-menu groups.
func _ctx_menu_separator() -> HSeparator:
	var line: HSeparator = HSeparator.new()
	var sb: StyleBoxLine = StyleBoxLine.new()
	sb.color = UITheme.SEPARATOR
	sb.thickness = 1
	line.add_theme_stylebox_override("separator", sb)
	return line


# ── Canvas comments (sticky notes) ───────────────────────────────────────────

var _selected_comment_idx: int = -1  # the note whose editor is open; Delete/Backspace targets it
var _selected_frame_idx: int = -1  # the group frame whose editor is open; Delete/Backspace targets it


# Canvas-menu 🗒 NOTE — drops a new empty sticky note (at the right-click cursor, else the view centre)
# and opens it.
func _add_comment(at_world: Variant = null) -> void:
	if not _graph:
		return
	_push_undo()
	if not _graph_model.has("comments"):
		_graph_model["comments"] = []
	var comments: Array = _graph_model["comments"]
	var pos: Vector2 = at_world if at_world is Vector2 else _graph.view_center_world()
	comments.append({"pos": GraphLayout.snap(pos), "text": ""})
	_selected_comment_idx = comments.size() - 1
	_refresh_graph()
	_side_renderer.show_comment_editor(_selected_comment_idx)


# A sticky note was clicked (or dragged) — show its editor and make it the active selection (so node
# selection is dropped and Delete/Backspace removes the note).
func _on_comment_clicked(idx: int) -> void:
	_selected_graph_node_ids = []
	_selected_graph_node_id = ""
	_selected_comment_idx = idx
	_selected_frame_idx = -1
	_side_renderer.show_comment_editor(idx)


# Side-panel 🗑 DELETE NOTE, or Delete/Backspace while a note is selected.
func _delete_comment(idx: int) -> void:
	var comments: Array = _graph_model.get("comments", [])
	if idx < 0 or idx >= comments.size():
		return
	_push_undo()
	comments.remove_at(idx)
	_selected_comment_idx = -1
	_refresh_graph()
	_side_renderer.show_journey_info_panel()


# Unpin a note from its node — it stops following the node and stays where it is.
func _unpin_comment(idx: int) -> void:
	var comments: Array = _graph_model.get("comments", [])
	if idx < 0 or idx >= comments.size():
		return
	_push_undo()
	(comments[idx] as Dictionary).erase("node_id")
	_refresh_graph()
	_side_renderer.show_comment_editor(idx)  # re-render the editor (now with the pin hint)


# ── Group frames ─────────────────────────────────────────────────────────────


# Canvas-menu ▭ GROUP — wraps the current selection, else drops a labelled group frame (at the
# right-click cursor, else the view centre) and opens it.
func _add_frame(at_world: Variant = null) -> void:
	if not _graph:
		return
	_push_undo()
	if not _graph_model.has("groups"):
		_graph_model["groups"] = []
	var groups: Array = _graph_model["groups"]
	var rect: Rect2
	if not _selected_graph_node_ids.is_empty():
		# Wrap the selected nodes: their bounding box + padding (extra at the top for the header bar).
		rect = _frame_rect_for(_selected_nodes_bounds())
		_graph.deselect_nodes_silent()
		_selected_graph_node_ids = []
		_selected_graph_node_id = ""
	else:
		var fsize: Vector2 = Vector2(360, 240)
		var centre: Vector2 = at_world if at_world is Vector2 else _graph.view_center_world()
		rect = Rect2(GraphLayout.snap(centre - fsize * 0.5), fsize)
	groups.append({"rect": rect, "label": ""})
	_selected_comment_idx = -1
	_selected_frame_idx = groups.size() - 1
	_refresh_graph()
	_side_renderer.show_frame_editor(_selected_frame_idx)


# A group frame was clicked or dragged — show its editor and make it the active selection.
func _on_frame_clicked(idx: int) -> void:
	_selected_graph_node_ids = []
	_selected_graph_node_id = ""
	_selected_comment_idx = -1
	_selected_frame_idx = idx
	_side_renderer.show_frame_editor(idx)


# Side-panel 🗑 DELETE GROUP, or Delete/Backspace while a frame is selected. Removes the frame only —
# the nodes inside it are untouched.
func _delete_frame(idx: int) -> void:
	var groups: Array = _graph_model.get("groups", [])
	if idx < 0 or idx >= groups.size():
		return
	_push_undo()
	groups.remove_at(idx)
	_selected_frame_idx = -1
	_refresh_graph()
	_side_renderer.show_journey_info_panel()


# Bounding box of the currently-selected nodes (to auto-size a frame around them).
func _selected_nodes_bounds() -> Rect2:
	return _nodes_bounds(_selected_graph_node_ids)


# Bounding box of a set of node ids.
func _nodes_bounds(ids: Array) -> Rect2:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var rect: Rect2 = Rect2()
	var first: bool = true
	for id: String in ids:
		if nodes.has(id):
			var nr: Rect2 = Rect2(
				(nodes[id] as Dictionary).get("pos", Vector2.ZERO),
				Vector2(GraphView.NODE_WIDTH, GraphView.NODE_HEIGHT)
			)
			rect = nr if first else rect.merge(nr)
			first = false
	return rect


# Sticky-note indices whose position is inside `rect` — a group's note membership.
func _comments_in_rect(rect: Rect2) -> Array:
	var indices: Array = []
	var comments: Array = _graph_model.get("comments", [])
	for ci: int in comments.size():
		if rect.has_point((comments[ci] as Dictionary).get("pos", Vector2.ZERO)):
			indices.append(ci)
	return indices


# Bounding box over a set of nodes AND a set of sticky-notes, so a group frame can wrap the notes inside it
# too. A note uses its position + a nominal card size (width is fixed; height varies, so the approximate
# height keeps the frame from clipping the note).
func _content_bounds(node_ids: Array, comment_indices: Array) -> Rect2:
	var rect: Rect2 = _nodes_bounds(node_ids)
	var first: bool = node_ids.is_empty() or rect.size == Vector2.ZERO
	var comments: Array = _graph_model.get("comments", [])
	var note_size: Vector2 = Vector2(GraphView.COMMENT_WIDTH, 72.0)
	for ci: int in comment_indices:
		if ci >= 0 and ci < comments.size():
			var cr: Rect2 = Rect2((comments[ci] as Dictionary).get("pos", Vector2.ZERO), note_size)
			rect = cr if first else rect.merge(cr)
			first = false
	return rect


# The node ids each frame wraps, in frame order: a collapsed frame's members are frozen, an expanded
# one wraps whatever is currently inside it.
func _frame_members() -> Array:
	var members: Array = []
	for g: Dictionary in _graph_model.get("groups", []):
		if g.get("collapsed", false):
			members.append((g.get("members", []) as Array).duplicate())
		else:
			members.append(_nodes_in_rect(g.get("rect", Rect2())))
	return members


# Node ids whose centre is inside `rect` — frame membership (mirrors GraphView._nodes_in_frame_rect).
func _nodes_in_rect(rect: Rect2) -> Array:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var ids: Array = []
	var half: Vector2 = Vector2(GraphView.NODE_WIDTH, GraphView.NODE_HEIGHT) * 0.5
	for id: String in nodes:
		if rect.has_point(((nodes[id] as Dictionary).get("pos", Vector2.ZERO) as Vector2) + half):
			ids.append(id)
	return ids


# A frame rect wrapping a node bounding box: padding all round + extra room at the top for the header.
func _frame_rect_for(bb: Rect2) -> Rect2:
	var pad: float = 30.0
	var r: Rect2 = Rect2(
		bb.position - Vector2(pad, pad + GraphView.FRAME_HEADER_H),
		bb.size + Vector2(pad * 2.0, pad * 2.0 + GraphView.FRAME_HEADER_H)
	)
	r.position = GraphLayout.snap(r.position)
	r.size = GraphLayout.snap(r.size)
	return r


# Header chevron / side-panel button — collapse or expand a group (hides or shows its nodes).
func _on_frame_toggle_collapse(idx: int) -> void:
	var groups: Array = _graph_model.get("groups", [])
	if idx < 0 or idx >= groups.size():
		return
	_push_undo()
	var g: Dictionary = groups[idx]
	var now_collapsed: bool = not bool(g.get("collapsed", false))
	g["collapsed"] = now_collapsed
	# Freeze the membership when collapsing so the hidden set can't change as the bar is moved; drop it
	# on expand.
	if now_collapsed:
		# Freeze membership FIRST: a node parked in the freed space was shoved clear of the frame by the
		# last expand's make-room, so it sits below the frame here and is excluded — never re-absorbed.
		g["members"] = _nodes_in_rect(g.get("rect", Rect2()))
		_undo_expand_pushout(g)  # parked node(s) back to the freed space; nudged-aside nodes back up
		_apply_frame_reflow(g)  # pull the nodes below up to the collapsed bar…
		_apply_frame_shift(g, idx)  # …and the OTHER group frames below, so they ride along with their nodes
	else:
		_undo_frame_reflow(g)  # push the nodes back down to make room for the revealed body…
		_undo_frame_shift(g)  # …and the group frames below back down (reverses the collapse shift)
		_push_parked_nodes_out(g)  # shove any node parked in the footprint clear of the frame (make room)
		g.erase("members")
	_selected_frame_idx = idx
	_refresh_graph()
	_side_renderer.show_frame_editor(idx)


# Shifts every non-excluded node at or below `threshold_y` by `dy` on the y axis.
func _shift_nodes_below(threshold_y: float, dy: float, exclude_ids: Array) -> Array:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var excl: Dictionary = {}
	for id: String in exclude_ids:
		excl[id] = true
	var moved: Array = []
	for id: String in nodes:
		if excl.has(id):
			continue
		var p: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
		if p.y >= threshold_y:
			(nodes[id] as Dictionary)["pos"] = Vector2(p.x, p.y + dy)
			moved.append(id)
	return moved


# Collapse reflow: slide everything below the frame up so it sits just under the collapsed bar. The
# frozen members stay put (they're hidden under the bar). Reversed by _undo_frame_reflow on expand.
func _apply_frame_reflow(g: Dictionary) -> void:
	var rect: Rect2 = g.get("rect", Rect2())
	var delta: float = rect.size.y - GraphView.FRAME_HEADER_H
	if delta <= 0.0:
		g["shift_ids"] = []
		g["shift_amt"] = 0.0
		return
	# Record exactly which nodes moved and by how much, so expand reverses it even if the bar gets
	# dragged elsewhere in the meantime.
	g["shift_ids"] = _shift_nodes_below(rect.position.y + rect.size.y, -delta, g.get("members", []))
	g["shift_amt"] = delta


# Expand reflow: push the nodes that were pulled up under the bar back down to clear the body again.
func _undo_frame_reflow(g: Dictionary) -> void:
	var amt: float = float(g.get("shift_amt", 0.0))
	if amt > 0.0:
		var nodes: Dictionary = _graph_model.get("nodes", {})
		for id: String in g.get("shift_ids", []):
			if nodes.has(id):
				var p: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
				(nodes[id] as Dictionary)["pos"] = Vector2(p.x, p.y + amt)
	g.erase("shift_ids")
	g.erase("shift_amt")


# Collapse companion to _apply_frame_reflow, for the OTHER group frames: slide every frame below the bar
# up by the same delta the nodes moved, so each frame keeps wrapping its (also-shifted) members instead
# of being left behind to overlap the revealed content. Records the moved frame indices + amount so
# _undo_frame_shift reverses it on expand. (Frame indices, not ids — frames have none; adding/removing a
# frame while another is collapsed is the only thing that can desync this, and only cosmetically.)
func _apply_frame_shift(g: Dictionary, idx: int) -> void:
	var rect: Rect2 = g.get("rect", Rect2())
	var delta: float = rect.size.y - GraphView.FRAME_HEADER_H
	if delta <= 0.0:
		g["frame_shift_idxs"] = []
		g["frame_shift_amt"] = 0.0
		return
	g["frame_shift_idxs"] = _shift_frames_below(rect.position.y + rect.size.y, -delta, idx)
	g["frame_shift_amt"] = delta


# Expand companion: push the frames that slid up under the bar back down. Mirrors _undo_frame_reflow.
func _undo_frame_shift(g: Dictionary) -> void:
	var amt: float = float(g.get("frame_shift_amt", 0.0))
	if amt > 0.0:
		var groups: Array = _graph_model.get("groups", [])
		for raw in g.get("frame_shift_idxs", []):
			var i: int = int(raw)  # JSON round-trips the indices as floats; coerce back
			if i >= 0 and i < groups.size():
				var fr: Dictionary = groups[i]
				var r: Rect2 = fr.get("rect", Rect2())
				fr["rect"] = Rect2(Vector2(r.position.x, r.position.y + amt), r.size)
	g.erase("frame_shift_idxs")
	g.erase("frame_shift_amt")


# Shifts every group frame except `exclude_idx` whose top is at/below `threshold_y` by `dy` on the y
# axis. Returns the indices moved so the collapse↔expand pair can reverse it.
func _shift_frames_below(threshold_y: float, dy: float, exclude_idx: int) -> Array:
	var groups: Array = _graph_model.get("groups", [])
	var moved: Array = []
	for i: int in groups.size():
		if i == exclude_idx:
			continue
		var fr: Dictionary = groups[i]
		var r: Rect2 = fr.get("rect", Rect2())
		if r.position.y >= threshold_y:
			fr["rect"] = Rect2(Vector2(r.position.x, r.position.y + dy), r.size)
			moved.append(i)
	return moved


# Expand make-room: a node "parked" in the freed space under a collapsed bar (centre inside the frame
# rect, but not a frozen member) would be overlapped — then absorbed — by the body that reappears on
# expand. Drop it just below the frame, then shove down ONLY the contiguous run of nodes it actually
# lands on, stopping at the first vertical gap big enough to swallow the shift — a node with clearance
# (however far below) is never touched. Members and the parked node(s) never move. The run shifts by a
# single amount so side-by-side layouts survive. Exact moves are recorded for _undo_expand_pushout.
func _push_parked_nodes_out(g: Dictionary) -> void:
	var rect: Rect2 = g.get("rect", Rect2())
	var skip: Dictionary = {}  # nodes that must never be shoved: frozen members + the parked node(s)
	for id: String in g.get("members", []):
		skip[id] = true
	var parked: Array = []
	for id: String in _nodes_in_rect(rect):
		if not skip.has(id):
			parked.append(id)
	if parked.is_empty():
		return
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var frame_bottom: float = rect.position.y + rect.size.y
	var gap: float = GraphLayout.GRID
	# Drop the parked node(s) to just below the frame, preserving their relative layout.
	var parked_top: float = INF
	var parked_bottom: float = -INF
	for id: String in parked:
		var p: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
		parked_top = minf(parked_top, p.y)
		parked_bottom = maxf(parked_bottom, p.y + GraphView.NODE_HEIGHT)
		skip[id] = true
	var park_amt: float = (frame_bottom + gap) - parked_top
	for id: String in parked:
		var p: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
		(nodes[id] as Dictionary)["pos"] = Vector2(p.x, p.y + park_amt)
	var parked_new_bottom: float = parked_bottom + park_amt

	# Candidates that could be in the way: non-skip nodes whose body reaches past the frame bottom, top-down.
	var below: Array = []
	for id: String in nodes:
		if skip.has(id):
			continue
		if (
			(
				((nodes[id] as Dictionary).get("pos", Vector2.ZERO) as Vector2).y
				+ GraphView.NODE_HEIGHT
			)
			> frame_bottom
		):
			below.append(id)
	below.sort_custom(
		func(a: String, b: String) -> bool:
			return (
				((nodes[a] as Dictionary).get("pos", Vector2.ZERO) as Vector2).y
				< ((nodes[b] as Dictionary).get("pos", Vector2.ZERO) as Vector2).y
			)
	)

	var block_ids: Array = []
	var shift: float = 0.0
	if not below.is_empty():
		var first_y: float = ((nodes[below[0]] as Dictionary).get("pos", Vector2.ZERO) as Vector2).y
		if first_y < parked_new_bottom + gap:  # the parked node lands on the first node → make room
			shift = (parked_new_bottom + gap) - first_y
			var block_bottom: float = -INF
			for id: String in below:
				var y: float = ((nodes[id] as Dictionary).get("pos", Vector2.ZERO) as Vector2).y
				if not block_ids.is_empty() and (y - block_bottom) >= shift:
					break  # a gap wide enough to absorb the shift — everything from here down is clear
				block_ids.append(id)
				block_bottom = maxf(block_bottom, y + GraphView.NODE_HEIGHT)
			for id: String in block_ids:
				var p: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
				(nodes[id] as Dictionary)["pos"] = Vector2(p.x, p.y + shift)

	g["park_ids"] = parked
	g["park_amt"] = park_amt
	g["park_below_ids"] = block_ids
	g["park_below_amt"] = shift


# Collapse counterpart to _push_parked_nodes_out: reverse the exact moves recorded on expand, so a parked
# node returns to the freed space and the nudged-aside nodes come back up. Runs after membership is frozen
# (the parked node is still below the frame then, so it isn't captured as a member). A parked node the
# author dragged back into the frame while expanded is now a member — left in place, not un-shifted.
func _undo_expand_pushout(g: Dictionary) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var member_set: Dictionary = {}
	for id: String in g.get("members", []):
		member_set[id] = true
	var park_amt: float = float(g.get("park_amt", 0.0))
	for id: String in g.get("park_ids", []):
		if nodes.has(id) and not member_set.has(id):
			var p: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
			(nodes[id] as Dictionary)["pos"] = Vector2(p.x, p.y - park_amt)
	var below_amt: float = float(g.get("park_below_amt", 0.0))
	for id: String in g.get("park_below_ids", []):
		if nodes.has(id):
			var p: Vector2 = (nodes[id] as Dictionary).get("pos", Vector2.ZERO)
			(nodes[id] as Dictionary)["pos"] = Vector2(p.x, p.y - below_amt)
	g.erase("park_ids")
	g.erase("park_amt")
	g.erase("park_below_ids")
	g.erase("park_below_amt")


# ---------------------------------------------------------------------------
# Export image — high-res PNG of the whole journey layout (for sharing)
# ---------------------------------------------------------------------------

const CAPTURE_SCALE: float = 1.0  # render multiplier (native = crisp text; >1 = more pixels but softer)
const CAPTURE_MARGIN: float = 48.0  # px padding around the graph
const CAPTURE_MAX_DIM: int = 12000  # cap longest side
const CAPTURE_MAX_MEGAPIXELS: float = 48.0  # cap total area (bounds the render target's GPU/RAM)
const CAPTURE_MAX_BYTES: int = 8 * 1024 * 1024  # 8 MB site upload limit
const CAPTURE_JPEG_QUALITY: float = 0.9  # used when a PNG would blow the 8 MB budget


func _on_export_image_pressed() -> void:
	if (_graph_model.get("nodes", {}) as Dictionary).is_empty():
		_show_status("Nothing to capture — add a round first.", true)
		return
	_show_status("Rendering layout image…", false)
	var img: Image = await _render_graph_image()
	if img == null:
		_show_status("Couldn't render the layout image.", true)
		return
	_save_capture_with_dialog(_encode_for_sharing(img))


# Renders a FRESH GraphView of the current graph into an offscreen SubViewport at
# full content size (× CAPTURE_SCALE) on a dark background, and reads it back as an
# Image. The live builder graph is a separate instance and stays untouched.
# Returns null on an empty graph / failure.
func _render_graph_image() -> Image:
	var svp: SubViewport = SubViewport.new()
	svp.transparent_bg = false
	svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svp.size = Vector2i(64, 64)

	var bg: ColorRect = ColorRect.new()
	bg.color = UITheme.BG
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	svp.add_child(bg)

	var g: GraphView = GraphViewScene.instantiate()
	g.anchor_right = 1.0
	g.anchor_bottom = 1.0
	g.map_mode = true  # render the journey clean — no editor chrome (out-handles, selection wiring)
	svp.add_child(g)
	add_child(svp)  # offscreen — a bare SubViewport still renders to its texture

	g.minigame_lookup = _minigame_lookup()
	g.set_graph(_graph_model)
	# Wait for the deferred layout chain (refresh → _do_layout → centre) to settle.
	var tries: int = 0
	while g.content_bounds().is_empty() and tries < 30:
		await get_tree().process_frame
		tries += 1

	var scale: float = CAPTURE_SCALE
	var img_size: Vector2 = g.frame_for_capture(scale, CAPTURE_MARGIN)
	if img_size == Vector2.ZERO:
		svp.queue_free()
		return null

	# Bound BOTH the longest side and the total area so a huge journey never
	# allocates an enormous render target. We shrink as little as possible — the
	# JPEG encoder (below) carries the rest of the size budget so text stays large.
	var dim_factor: float = 1.0
	var longest: float = maxf(img_size.x, img_size.y)
	if longest > float(CAPTURE_MAX_DIM):
		dim_factor = float(CAPTURE_MAX_DIM) / longest
	var area_factor: float = 1.0
	var megapixels: float = (img_size.x * img_size.y) / 1_000_000.0
	if megapixels > CAPTURE_MAX_MEGAPIXELS:
		area_factor = sqrt(CAPTURE_MAX_MEGAPIXELS / megapixels)
	var factor: float = minf(dim_factor, area_factor)
	if factor < 1.0:
		scale *= factor
		img_size = g.frame_for_capture(scale, CAPTURE_MARGIN)

	svp.size = Vector2i(ceili(img_size.x), ceili(img_size.y))
	# Let it render at the final size before the CPU read-back.
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	var img: Image = svp.get_texture().get_image()
	svp.queue_free()
	return img


# Encodes the image for sharing under the upload budget, returning {data, ext}.
# Prefers lossless PNG (crispest for graph text/edges). When a PNG would exceed
# 8 MB — the usual case for big journeys — it switches to high-quality JPEG, which
# holds ~3–5× more pixels per byte, so the layout keeps its resolution (and the
# text stays readable) instead of being downscaled to a blur. Downscaling is the
# last resort, only if even the JPEG is over budget.
func _encode_for_sharing(img: Image) -> Dictionary:
	var png: PackedByteArray = img.save_png_to_buffer()
	if png.size() <= CAPTURE_MAX_BYTES:
		return {"data": png, "ext": "png"}

	var jpg: PackedByteArray = img.save_jpg_to_buffer(CAPTURE_JPEG_QUALITY)
	while jpg.size() > CAPTURE_MAX_BYTES and img.get_width() > 200:
		var ratio: float = sqrt(float(CAPTURE_MAX_BYTES) / float(jpg.size())) * 0.95
		var nw: int = maxi(200, int(img.get_width() * ratio))
		var nh: int = maxi(200, int(img.get_height() * ratio))
		if nw >= img.get_width():
			break
		img.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
		jpg = img.save_jpg_to_buffer(CAPTURE_JPEG_QUALITY)
	return {"data": jpg, "ext": "jpg"}


# Native save dialog → writes the pre-encoded bytes (PNG or JPEG, per the encoder)
# to the chosen path and opens the containing folder.
func _save_capture_with_dialog(result: Dictionary) -> void:
	var data: PackedByteArray = result["data"]
	var ext: String = result["ext"]
	var base: String = JourneyData.sanitize_folder_name(_journey_name.strip_edges())
	if base == "":
		base = "journey"

	var dlg: FileDialog = FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.use_native_dialog = true
	dlg.add_filter("*." + ext, ext.to_upper() + " image")
	dlg.current_file = "%s_layout.%s" % [base, ext]
	SettingsService.remember_browse_dir(dlg)  # reopen where the last picker left off (keeps current_file)
	add_child(dlg)
	dlg.file_selected.connect(
		func(path: String) -> void:
			if not path.to_lower().ends_with("." + ext):
				path += "." + ext
			var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			if f == null:
				_show_status("Couldn't write %s." % path.get_file(), true)
			else:
				f.store_buffer(data)
				f.close()
				_show_status(
					(
						"Saved layout image (%.1f MB) — %s"
						% [data.size() / 1048576.0, path.get_file()]
					),
					false
				)
				OS.shell_show_in_file_manager(ProjectSettings.globalize_path(path))
			dlg.queue_free()
	)
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered_ratio(0.6)


# Centered modal listing every builder keyboard / mouse shortcut. Closeable via
# the Close button or the backdrop.
func _show_shortcuts_overlay() -> void:
	var parts: Dictionary = UITheme.build_centered_modal(
		"⌨  SHORTCUTS", UITheme.PURPLE_BRIGHT, Vector2i(580, 740)
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	add_child(modal)

	# Rows live in a scroll region so the reference can grow without overflowing
	# the panel; the Close button stays pinned below it.
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 5)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var groups: Array = [
		[
			"EDIT",
			[
				["Ctrl + S", "Save journey"],
				["Ctrl + Z", "Undo"],
				["Ctrl + Y  /  Ctrl + Shift + Z", "Redo"],
				["Delete  /  Backspace", "Delete the selected node(s)"],
			]
		],
		[
			"CLIPBOARD",
			[
				["Ctrl + C", "Copy the selection — node(s) or a note"],
				["Ctrl + X", "Cut (copy + delete)"],
				["Ctrl + V", "Paste (fresh ids, offset on repeat)"],
				["Ctrl + D", "Duplicate the selection in place"],
			]
		],
		[
			"ADD NODE  (near the selection)",
			[
				["Ctrl + 1", "Add a round"],
				["Ctrl + 2", "Add a shop"],
				["Ctrl + 3", "Add a storyboard"],
				["Ctrl + 4", "Add a fork"],
			]
		],
		[
			"RIGHT-CLICK",
			[
				["Right-click empty space", "Menu: add a node / note / group at the cursor"],
				["Right-click a node", "Menu: set it as the journey's start / FINISH node"],
			]
		],
		[
			"SELECT & MOVE",
			[
				["Click a node", "Select it (edit it in the side panel)"],
				["Ctrl + click", "Add / remove a node from the selection"],
				["Shift + click", "Add a node to the selection"],
				["Drag a box on empty space", "Marquee-select nodes"],
				["Drag a node", "Move it — or the whole selection"],
				["Escape", "Cancel a wire in progress, or clear the selection"],
			]
		],
		[
			"WIRE EDGES",
			[
				[
					"Drag a node's bottom handle → a node",
					"Connect them (line turns red if it would loop)"
				],
				["Select  →  🔗 Connect  →  click", "Same, button-driven (the accessible fallback)"],
			]
		],
		[
			"NAVIGATE",
			[
				["Arrow keys / WASD", "Pan the graph"],
				["Middle-drag  or  Space + drag", "Pan the graph"],
				["Mouse wheel", "Zoom in / out"],
				["⊡ Fit button", "Frame the whole journey"],
				["Ctrl + F  or  🔍", "Find a node, note or group and go to it"],
			]
		],
		[
			"IMPORT",
			[
				[
					"Drop videos / a folder on the canvas",
					"Auto-create chained round nodes (matched by name)"
				],
			]
		],
	]

	for group: Array in groups:
		var section_lbl: Label = Label.new()
		section_lbl.text = group[0]
		section_lbl.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		section_lbl.add_theme_font_size_override("font_size", 11)
		section_lbl.uppercase = true
		list.add_child(section_lbl)
		for row_spec: Array in group[1]:
			var row: HBoxContainer = HBoxContainer.new()
			row.add_theme_constant_override("separation", 14)
			var key_lbl: Label = Label.new()
			key_lbl.text = row_spec[0]
			key_lbl.add_theme_color_override("font_color", UITheme.PURPLE_BRIGHT)
			key_lbl.add_theme_font_size_override("font_size", 12)
			key_lbl.custom_minimum_size = Vector2(240, 0)
			row.add_child(key_lbl)
			var desc_lbl: Label = Label.new()
			desc_lbl.text = row_spec[1]
			desc_lbl.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
			desc_lbl.add_theme_font_size_override("font_size", 12)
			desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(desc_lbl)
			list.add_child(row)
		var spacer: Control = Control.new()
		spacer.custom_minimum_size = Vector2(0, 6)
		list.add_child(spacer)

	var close_btn: Button = Button.new()
	close_btn.text = "CLOSE"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(close_btn, UITheme.PURPLE_BRIGHT)
	close_btn.pressed.connect(func() -> void: modal.queue_free())
	vbox.add_child(close_btn)

	# Backdrop click also dismisses (the backdrop is the modal's first child).
	var backdrop: Control = modal.get_child(0) as Control
	if backdrop:
		backdrop.gui_input.connect(
			func(event: InputEvent) -> void:
				if UITheme.is_backdrop_click(event):
					modal.queue_free()
		)


# ---------------------------------------------------------------------------
# Style helpers
# ---------------------------------------------------------------------------

# Style helpers moved to UITheme (autoload). Callers use UITheme.style_*(...).

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------


func _connect_signals() -> void:
	_back_btn.pressed.connect(_on_back_pressed)
	_save_btn.pressed.connect(_on_save_pressed)
	# Bulk import: files / a folder dropped on the canvas → auto-create chained round nodes.
	get_viewport().files_dropped.connect(_on_viewport_files_dropped)


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton:
		_change_count_may_be_stale = true
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	# Only fresh key-down events; ignore key-up and auto-repeat (echo). The echo guard also stops a
	# held Delete from chain-deleting nodes.
	if not k.pressed or k.echo:
		return
	# A modal owns the keyboard while it is up. _input runs BEFORE the modal's own
	# _unhandled_key_input, so without this the canvas would act on Ctrl+C / Delete / Ctrl+Z aimed at
	# the encounter editor — copying graph nodes while the author thought they were copying events.
	# Same shield the OS-file-drop handler uses.
	if _modal_shield_open():
		return

	if k.ctrl_pressed:
		match k.keycode:
			KEY_F:
				# Global like save: no text field here has a find of its own.
				_open_find()
				get_viewport().set_input_as_handled()
			KEY_S:
				# Save is global — fires even from inside a text field. With Shift it keeps a draft.
				if not _save_btn.disabled:
					if k.shift_pressed:
						_on_save_draft_pressed()
					else:
						_on_save_pressed()
				get_viewport().set_input_as_handled()
			KEY_1, KEY_2, KEY_3, KEY_4:
				# Quick-create a node by type, placed near the current selection. Stand down inside a
				# text field (the author may be typing, and Ctrl+digit can be a native shortcut).
				if _focus_is_text_field():
					return
				_create_graph_node(
					{KEY_1: "round", KEY_2: "shop", KEY_3: "storyboard", KEY_4: "fork"}[k.keycode]
				)
				get_viewport().set_input_as_handled()
			KEY_Z:
				# Ctrl+Shift+Z = redo (common alias); plain Ctrl+Z = undo. Defer to native text undo
				# inside a focused field.
				if _focus_is_text_field():
					return
				if k.shift_pressed:
					_redo()
				else:
					_undo()
				get_viewport().set_input_as_handled()
			KEY_Y:
				if _focus_is_text_field():
					return
				_redo()
				get_viewport().set_input_as_handled()
			KEY_C:
				if _focus_is_text_field():
					return
				_copy_selection()
				get_viewport().set_input_as_handled()
			KEY_X:
				if _focus_is_text_field():
					return
				_cut_selection()
				get_viewport().set_input_as_handled()
			KEY_V:
				if _focus_is_text_field():
					return
				_paste_clipboard()
				get_viewport().set_input_as_handled()
			KEY_D:
				if _focus_is_text_field():
					return
				_duplicate_selection()
				get_viewport().set_input_as_handled()
		return

	match k.keycode:
		KEY_BACKSPACE, KEY_DELETE:
			# Delete the selected note, else the selected node(s). Must yield to text editing —
			# Backspace/Delete still edit characters inside a focused LineEdit/TextEdit.
			if _focus_is_text_field():
				return
			if _selected_comment_idx >= 0:
				_delete_comment(_selected_comment_idx)
				get_viewport().set_input_as_handled()
			elif _selected_frame_idx >= 0:
				_delete_frame(_selected_frame_idx)
				get_viewport().set_input_as_handled()
			elif not _selected_graph_node_ids.is_empty():
				_delete_selected_nodes()
				get_viewport().set_input_as_handled()
			elif not _graph.get_selected_comments().is_empty():
				_delete_marquee_comments()  # a notes-only marquee selection
				get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			# Cancel an in-progress edge wire, else drop the node selection. Only consume the event
			# when there was actually something to cancel/clear.
			if _focus_is_text_field():
				return
			if _connecting_from != "":
				_cancel_connect()
				get_viewport().set_input_as_handled()
			elif not _selected_graph_node_ids.is_empty():
				_deselect_node()
				get_viewport().set_input_as_handled()


# True when the keyboard focus is inside a text-entry control, so the node shortcuts (create /
# delete / deselect) stand down and let normal text editing happen.
func _focus_is_text_field() -> bool:
	var f: Control = get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


# Opens the player's Options over the builder, as a round does. It joins the modals so the canvas's shortcuts and
# OS file drops stand down (_modal_shield_open). Keyboard panning polls the keys rather than taking events, so nothing
# blocks it and it has to be switched off: Options' arrow keys would otherwise scroll the map behind it.
func _on_options_pressed() -> void:
	var options: Control = OptionsScene.instantiate()
	options.overlay_mode = true
	options.add_to_group("ui_modal")
	options.tree_exited.connect(_on_options_closed)
	_graph.keyboard_pan_enabled = false
	add_child(options)


func _on_options_closed() -> void:
	if not is_inside_tree():
		return  # the builder itself is going
	_graph.keyboard_pan_enabled = true
	_apply_animated_background_setting()
	_refresh_ffmpeg_notice()  # ffmpeg may have just been fetched there


# ---------------------------------------------------------------------------
# ffmpeg pre-flight notice
# ---------------------------------------------------------------------------

# A first save without ffmpeg used to be the first the author heard of it, after the work was done. This
# says so on opening instead: a slim strip along the bottom of the canvas that blocks nothing, with a way
# to Options and a ✕ that hides it for this visit. It is not shown when Auto-Transcode is off, because
# a save then copies videos as they are and only needs ffmpeg for cuts and animated images, which the
# save-time message already explains.
var _ffmpeg_notice: PanelContainer = null
var _ffmpeg_notice_dismissed: bool = false
const FFMPEG_NOTICE_MARGIN: int = 12
const FFMPEG_NOTICE_TEXT_MIN_W: int = 360


func _refresh_ffmpeg_notice() -> void:
	var needed: bool = (
		not _ffmpeg_notice_dismissed
		and SettingsService.get_auto_transcode()
		and not MediaPoolService.is_available()
	)
	if not needed:
		if is_instance_valid(_ffmpeg_notice):
			_ffmpeg_notice.queue_free()
		_ffmpeg_notice = null
		return
	if not is_instance_valid(_ffmpeg_notice):
		_build_ffmpeg_notice()


func _build_ffmpeg_notice() -> void:
	_ffmpeg_notice = PanelContainer.new()
	_ffmpeg_notice.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_ffmpeg_notice.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ffmpeg_notice.offset_left = FFMPEG_NOTICE_MARGIN
	_ffmpeg_notice.offset_right = -FFMPEG_NOTICE_MARGIN
	_ffmpeg_notice.offset_bottom = -FFMPEG_NOTICE_MARGIN
	var plate: StyleBoxFlat = StyleBoxFlat.new()
	plate.bg_color = Color(UITheme.PANEL_BG.r, UITheme.PANEL_BG.g, UITheme.PANEL_BG.b, 0.94)
	plate.border_color = UITheme.AMBER
	plate.set_border_width_all(1)
	plate.set_content_margin_all(8)
	_ffmpeg_notice.add_theme_stylebox_override("panel", plate)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_ffmpeg_notice.add_child(row)

	var text: Label = Label.new()
	text.text = (
		"Saving needs ffmpeg, and it wasn't found. Get it under"
		+ " ⚙ OPTIONS → GENERAL → TRANSCODING → ⭳ GET FFMPEG."
	)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(FFMPEG_NOTICE_TEXT_MIN_W, 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UITheme.style_label(text, UITheme.WHITE_SOFT, 13, false)
	row.add_child(text)

	var options_btn: Button = UITheme.make_icon_btn("⚙ OPTIONS", false, UITheme.AMBER)
	options_btn.tooltip_text = "Open Options (GET FFMPEG is under GENERAL → TRANSCODING)"
	options_btn.pressed.connect(_on_options_pressed)
	row.add_child(options_btn)

	var close_btn: Button = UITheme.make_icon_btn("✕", false, UITheme.PURPLE_TEXT)
	close_btn.tooltip_text = "Hide this notice until the builder is next opened"
	close_btn.pressed.connect(_dismiss_ffmpeg_notice)
	row.add_child(close_btn)

	_graph_host.add_child(_ffmpeg_notice)


func _dismiss_ffmpeg_notice() -> void:
	_ffmpeg_notice_dismissed = true
	_refresh_ffmpeg_notice()


# Optional plain-black canvas: hides the animated layer, which lets the black Background ColorRect show, and stops
# its per-frame processing, because a hidden node still runs _process.
func _apply_animated_background_setting() -> void:
	var animated_bg: Control = $AnimatedBackground
	var bg_on: bool = SettingsService.get_builder_animated_bg_enabled()
	animated_bg.visible = bg_on
	animated_bg.set_process(bg_on)


func _on_back_pressed() -> void:
	if not _has_unsaved_changes():
		# Work undone back to the saved journey within the last minute: its draft goes too.
		_keep_draft_if_changed()
		_leave_builder()
		return
	_show_unsaved_prompt()


# ── Device filler test (storyboard editor) ───────────────────────────────────
# The side panel is rebuilt on every selection change, so the RUNNING state can't live on the
# button — it lives here, where it survives a rebuild and can be stopped on the way out. A stroke
# left running after the author walked away would be the worst kind of bug to ship.
var _filler_test_active: bool = false


func filler_test_active() -> bool:
	return _filler_test_active


## Starts the test stroke, or stops a running one. Returns true when it is now running.
func toggle_filler_test(lo: int, hi: int, half_cycle_ms: int) -> bool:
	if _filler_test_active:
		stop_filler_test()
		return false
	DeviceFiller.start(lo, hi, half_cycle_ms)
	_filler_test_active = true
	_show_status("Filler test running — press again to stop.", false)
	return true


func stop_filler_test() -> void:
	_filler_test_active = false
	# No early return on "it wasn't running": the flag is this scene's belief, and a stop that failed
	# once would make every later stop a no-op. The stop itself is idempotent, so always send it.
	DeviceFiller.stop()


func _exit_tree() -> void:
	stop_filler_test()  # never leave a device stroking because a scene changed


# Back to where the author came from: the catalogue, or the main menu.
func _leave_builder() -> void:
	if opened_from_the_catalogue:
		Transition.change_scene("res://scenes/journey_select/JourneySelect.tscn")
	else:
		Transition.change_scene("res://scenes/main/Main.tscn")


const UNSAVED_PROMPT_ROW_HEIGHT: int = 26  # about one row of the change list


# Four ways out. An author who reached for BACK with an hour of work on screen should not have to choose
# between losing it and cancelling to go and find a save button: keeping it as a draft is the answer the
# prompt leads with, saving is another, and throwing it away is one they have to ask for twice.
#
# Not the shared _show_builder_confirm: that one is Cancel + a single action, and widening it would put
# more buttons on every other confirmation in this file.
func _show_unsaved_prompt() -> void:
	# What the changes are, so that SAVE & LEAVE does not have to ask about them again.
	var changes: Dictionary = _changes_now()
	_show_change_count(int(changes["count"]))
	# As tall as the list needs (its rows, and up to four headings), within the window.
	var viewport_size: Vector2 = get_viewport_rect().size
	var list_height: int = (int(changes["count"]) + 4) * UNSAVED_PROMPT_ROW_HEIGHT
	var prompt_size: Vector2i = Vector2i(
		mini(880, int(viewport_size.x * 0.94)),
		clampi(300 + list_height, 300, mini(640, int(viewport_size.y * 0.88)))
	)
	var parts: Dictionary = UITheme.build_centered_modal(
		"UNSAVED CHANGES", UITheme.AMBER, prompt_size
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]

	var lbl: Label = Label.new()
	lbl.text = tr(
		"This journey has changes that aren't saved yet. Keep them as a draft to go on with later, or save the journey now."
	)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(lbl, UITheme.WHITE_SOFT, 13, false)
	vbox.add_child(lbl)

	vbox.add_child(_changes_list(changes, _go_to_node_from.bind(modal)))
	var scores_line: Label = _line_about_scores("SAVE & LEAVE")
	if scores_line != null:
		vbox.add_child(scores_line)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)

	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	cancel_btn.custom_minimum_size = Vector2(120, 0)
	UITheme.style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(func() -> void: modal.queue_free())
	row.add_child(cancel_btn)

	var discard_btn: Button = Button.new()
	discard_btn.text = "DISCARD CHANGES"
	discard_btn.custom_minimum_size = Vector2(190, 0)
	UITheme.style_button(discard_btn, UITheme.DANGER)
	discard_btn.pressed.connect(
		func() -> void:
			modal.queue_free()
			_confirm_discarding_changes()
	)
	row.add_child(discard_btn)

	var save_btn: Button = Button.new()
	save_btn.text = "SAVE & LEAVE"
	save_btn.custom_minimum_size = Vector2(170, 0)
	UITheme.style_button(save_btn, UITheme.PURPLE_MID)
	# A save that succeeds goes on to the catalogue; one that fails shows its own error and leaves the
	# author in the builder with their work, which is the right outcome either way.
	save_btn.pressed.connect(
		func() -> void:
			modal.queue_free()
			_save_now()
	)
	row.add_child(save_btn)

	var keep_btn: Button = Button.new()
	keep_btn.text = "KEEP DRAFT & LEAVE"
	keep_btn.custom_minimum_size = Vector2(210, 0)
	UITheme.style_button(keep_btn, UITheme.CYAN)
	# A draft that can't be written (a full disk) keeps the author here, with the reason in the status
	# line, rather than leaving with the work gone.
	keep_btn.pressed.connect(
		func() -> void:
			modal.queue_free()
			if _keep_draft_if_changed():
				_leave_builder()
	)
	row.add_child(keep_btn)

	add_child(modal)
	keep_btn.grab_focus()  # the answer Enter gives


# DISCARD CHANGES, asked a second time: the work and every earlier draft of it go for good.
func _confirm_discarding_changes() -> void:
	_show_builder_confirm(
		"DISCARD CHANGES?",
		"Your changes since the last save are thrown away, with the draft and its backups. This can't be undone.",
		"DISCARD & LEAVE",
		func() -> void:
			_draft_keeping_is_over = true
			_autosave_timer.stop()
			if _draft_id != "":
				JourneyDraft.delete(_draft_id)
			_draft_written_signature = ""
			_leave_builder()
	)


# ---------------------------------------------------------------------------
# Drafts
# ---------------------------------------------------------------------------
# A draft is this journey's working state kept in a file of its own (JourneyDraft): written by SAVE DRAFT
# and by autosave, opened in place of the saved journey, and removed once a real save succeeds.


# Lays the top bar out as the header every screen has. On the left: BACK, the screen's name, and when the
# draft was last kept. On the right: the buttons in three groups (view, tools, file) with a rule between
# groups. Only SAVE JOURNEY is solid. The rest are words, and the two that stay switched on (TRAFFIC,
# ± STATE) are outlined for as long as they are on.
func _group_toolbar() -> void:
	var strip: PanelContainer = PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UITheme.header_box())
	strip.anchor_right = 1.0
	strip.offset_bottom = TOP_BAR_HEIGHT
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(strip)
	move_child(strip, _top_bar.get_index())

	for in_the_bar: Node in _top_bar.get_children():
		if not in_the_bar is Control:
			continue
		(in_the_bar as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var button: Button = in_the_bar as Button
		if button == null or button is OptionButton or button in [_back_btn, _save_btn]:
			continue
		UITheme.style_button_quiet(button, TOOLBAR_PAD_X, TOOLBAR_PAD_Y)
		if button.toggle_mode:
			_outline_while_on(button)

	_top_bar.move_child(_draft_note, _title_lbl.get_index() + 1)
	var room: Control = Control.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.add_child(room)
	_top_bar.move_child(room, _draft_note.get_index() + 1)
	for first_of_group: Button in [_audit_btn, _changes_btn]:
		var rule: Control = _toolbar_rule()
		_top_bar.add_child(rule)
		_top_bar.move_child(rule, first_of_group.get_index())


# A button that stays down shows it with an outline and a fill, taken from the button's own pressed look,
# so it is right even when the code switches it off without a signal.
func _outline_while_on(button: Button) -> void:
	var on_box: StyleBoxFlat = UITheme.make_btn_style(
		UITheme.PURPLE_BRIGHT, UITheme.PURPLE_DARK, TOOLBAR_PAD_X, TOOLBAR_PAD_Y
	)
	for state: String in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, on_box)
	button.add_theme_color_override("font_hover_pressed_color", UITheme.WHITE_SOFT)


# The thin upright line between two groups of the top bar, with its room either side.
func _toolbar_rule() -> Control:
	var room: CenterContainer = CenterContainer.new()
	room.custom_minimum_size = Vector2(TOOLBAR_RULE_ROOM, TOOLBAR_RULE_HEIGHT)
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line: ColorRect = ColorRect.new()
	line.color = UITheme.BORDER
	line.custom_minimum_size = Vector2(1, TOOLBAR_RULE_HEIGHT)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room.add_child(line)
	return room


# SAVE DRAFT and its note, in the top bar before SAVE JOURNEY.
func _setup_draft_controls() -> void:
	_draft_note = Label.new()
	UITheme.style_label(_draft_note, UITheme.TEXT_HINT, DRAFT_NOTE_SIZE, false)
	_draft_note.visible = false
	_top_bar.add_child(_draft_note)
	_top_bar.move_child(_draft_note, _save_btn.get_index())

	_save_draft_btn = Button.new()
	_save_draft_btn.text = "SAVE DRAFT"
	_save_draft_btn.focus_mode = Control.FOCUS_NONE
	_save_draft_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			"Keep your work as a draft and stay in the builder (Ctrl+Shift+S). A draft needs no finished journey: nothing is checked, copied or converted, and the saved journey and its scores are untouched. The builder also keeps one by itself every minute."
		)
	)
	UITheme.style_button(_save_draft_btn, UITheme.PURPLE_MID)
	_save_draft_btn.pressed.connect(_on_save_draft_pressed)
	_top_bar.add_child(_save_draft_btn)
	_top_bar.move_child(_save_draft_btn, _save_btn.get_index())


# Called once the journey is open: works out which draft is this journey's, opens the one asked for
# (draft_to_open), and starts autosave.
func _begin_draft_keeping() -> void:
	_draft_id = _draft_id_of_this_journey()
	var asked_for: String = draft_to_open
	draft_to_open = ""
	if asked_for != "":
		_open_draft(asked_for)
	elif JourneyDraft.has_draft(_draft_id):
		# The saved journey was opened although it has a draft. The draft is not written over by the
		# first autosave: it steps back among its backups, where it can be restored.
		JourneyDraft.set_aside(_draft_id)
	_autosave_timer = Timer.new()
	_autosave_timer.one_shot = true
	_autosave_timer.timeout.connect(_on_autosave_tick)
	add_child(_autosave_timer)
	_autosave_timer.start(AUTOSAVE_EVERY_SECS)
	var change_count_timer: Timer = Timer.new()
	change_count_timer.wait_time = CHANGE_COUNT_EVERY_SECS
	change_count_timer.timeout.connect(_on_change_count_tick)
	add_child(change_count_timer)
	change_count_timer.start()


# The id of the one draft a saved journey has; "" for a journey not yet saved, whose draft gets an id when
# it is first written.
func _draft_id_of_this_journey() -> String:
	if _original_journey_folder == "":
		return ""
	return JourneyDraft.id_for_folder(_original_journey_folder.get_file())


# Which saved journey this journey's draft is work on (JourneyDraft.record_of's `base`); {} for a journey
# not yet saved.
func _draft_base() -> Dictionary:
	if _original_journey_folder == "":
		return _draft_of_a_missing_journey
	return {
		"journey_id": _journey_id,
		"folder_name": _original_journey_folder.get_file(),
		"folder": _original_journey_folder,
		"stamp": JourneyDraft.stamp_of(_original_journey_folder.path_join("journey.json")),
	}


# Puts the draft `draft_id` on screen, over the saved journey already loaded (or the empty builder). The
# saved journey stays the baseline, so everything the draft changed still reads as unsaved.
func _open_draft(draft_id: String) -> void:
	var record: Dictionary = JourneyDraft.read(draft_id)
	var cant_open: String = ""
	if record.is_empty():
		cant_open = "That draft could not be read. The saved journey is open instead."
	elif JourneyDraft.is_from_a_newer_app(record):
		cant_open = "That draft was written by a newer FHJ, and this one can't open it."
	if cant_open != "":
		# This journey's own draft would be written over by the first autosave: it steps back among its
		# backups instead. (A new journey's is another draft's file, and is left alone.)
		if draft_id == _draft_id:
			JourneyDraft.set_aside(draft_id)
		_show_status(cant_open, true)
		return
	var id_of_the_saved_journey: String = _journey_id
	_apply_working_state(JourneyDraft.state_of(record, _original_journey_folder))
	# The draft carries the id the journey had when it was written. Over a saved journey, the journey's own
	# id stands: one replaced by hand under its draft must not read as changed for ever, with nothing listed.
	if _original_journey_folder != "":
		_journey_id = id_of_the_saved_journey
	_draft_id = draft_id
	if _original_journey_folder == "" and not JourneyDraft.is_of_a_new_journey(record):
		var named: Dictionary = record["Base"]
		_draft_of_a_missing_journey = {
			"journey_id": str(named.get("JourneyId", "")),
			"folder_name": str(named.get("FolderName", "")),
			"folder": "",  # nowhere now: its paths into that journey stay relative
			"stamp": str(named.get("Stamp", "")),
		}
	_draft_written_signature = _dirty_signature()
	_draft_last_backup_at = JourneyDraft.last_backup_time(record)
	_show_draft_note(int(record.get("SavedAt", 0)))
	_show_change_count(int(_changes_now()["count"]))
	_show_status(
		"Draft from %s opened." % JourneyDraft.when_text(int(record.get("SavedAt", 0))), false
	)


# Replaces everything the author can change with `state` (BuilderWorkingState), and redraws. What only
# describes the screen goes with it: the undo history, the audit and the caches are of the work that was
# there before.
func _apply_working_state(state: Dictionary) -> void:
	BuilderWorkingState.apply_fields(self, state.get("fields", {}))
	_backdrop_tex_cache.clear()
	_map_backdrops = _dup_backdrops(state.get("map_backdrops", []))
	_push_backdrops()
	_undo_stack.clear()
	_redo_stack.clear()
	_forget_the_audit()
	_drop_badge_caches()
	# The earlier journey may be another one now: its candidates and endings are read again when asked for.
	_sequel_candidates_read = false
	_sequel_endings_folder = ""
	_restore_graph_snapshot(state.get("graph", {}))
	_normalize_nodes_for_editor(_graph_model.get("nodes", {}))
	_cover_path = str(state.get("cover", ""))
	_cover_texture = null  # a cover that can't be read shows none, not the one that was there
	_update_cover_preview()  # also redraws the journey's info panel, for the fields put back above


func _on_save_draft_pressed() -> void:
	if _save_btn.disabled:
		return  # a save is running: it kept the draft as it began, and removes it when it succeeds
	_commit_focused_field()
	var state: Dictionary = _capture_working_state()
	var signature: String = BuilderWorkingState.signature_of(state)
	match JourneyDraft.next_step(signature, _saved_signature, _draft_written_signature):
		JourneyDraft.STEP_WRITE:
			if _write_draft(state, signature, true):
				_show_status("Draft saved.", false)
		JourneyDraft.STEP_REMOVE:
			_set_the_draft_aside()
			_show_status("Nothing to keep: this is the journey as saved.", false)
		_:
			if _draft_written_signature == "":
				_show_status("Nothing to keep: no changes since the last save.", false)
			else:
				_show_status("The draft is up to date.", false)


# Keeps the work on screen as the draft when the draft does not hold it yet (autosave, leaving, closing the
# window, before a save). False only when a draft had to be written and could not be.
func _keep_draft_if_changed() -> bool:
	if _draft_keeping_is_over:
		return true
	var state: Dictionary = _capture_working_state()
	var signature: String = BuilderWorkingState.signature_of(state)
	_count_changes_of(state, signature)
	match JourneyDraft.next_step(signature, _saved_signature, _draft_written_signature):
		JourneyDraft.STEP_WRITE:
			return _write_draft(state, signature, false)
		JourneyDraft.STEP_REMOVE:
			_set_the_draft_aside()
	return true


# Writes `state` as this journey's draft. The draft it replaces is kept as a backup first when
# `keep_a_backup` says so (SAVE DRAFT), or when the last backup is old enough (autosave).
func _write_draft(state: Dictionary, signature: String, keep_a_backup: bool) -> bool:
	if _draft_id == "":
		_draft_id = JourneyDraft.new_id()
	var now: int = int(Time.get_unix_time_from_system())
	if JourneyDraft.has_draft(_draft_id):
		if keep_a_backup or JourneyDraft.is_backup_due(_draft_last_backup_at, now):
			JourneyDraft.take_backup(_draft_id)
			_draft_last_backup_at = now
	elif _draft_last_backup_at < 0:
		_draft_last_backup_at = now  # a first draft has nothing older to keep
	var record: Dictionary = JourneyDraft.record_of(
		_draft_id, state, _draft_base(), now, _draft_last_backup_at
	)
	var written: Error = JourneyDraft.write(record)
	if written != OK:
		_show_status("The draft could not be written (%s)." % error_string(written), true)
		return false
	_draft_written_signature = signature
	_show_draft_note(now)
	return true


# The work is back to exactly the saved journey, so there is nothing to have a draft of. A saved journey's
# draft steps back among its backups, in case that was a mistake; a new journey's, which nothing could ever
# reach again, is deleted.
func _set_the_draft_aside() -> void:
	if _draft_id != "":
		if _original_journey_folder == "":
			JourneyDraft.delete(_draft_id)
		else:
			JourneyDraft.set_aside(_draft_id)
	_draft_written_signature = ""
	_show_draft_note(0)


# A real save is on disk: the draft was work towards it, and its backups are of a journey that has moved on.
# The journey may have just got its id and its folder, so its draft's id is worked out again.
func _remove_draft_after_a_save() -> void:
	if _draft_id != "":
		JourneyDraft.delete(_draft_id)
	_draft_written_signature = ""
	_draft_last_backup_at = -1
	_draft_of_a_missing_journey = {}  # it is a saved journey of its own now
	_show_draft_note(0)
	# Called before the save's own note of where the journey now is: the folder it was just saved to.
	_draft_id = JourneyDraft.id_for_folder(_save_folder_name())


# "Draft 14:02" beside SAVE DRAFT, or nothing (`saved_at` 0) when there is no draft.
func _show_draft_note(saved_at: int) -> void:
	if _draft_note == null:
		return
	_draft_note.visible = saved_at > 0
	if saved_at > 0:
		_draft_note.text = "Draft %s" % JourneyDraft.when_text(saved_at).substr(11)


# ---------------------------------------------------------------------------
# The change view
# ---------------------------------------------------------------------------
# What differs between the work on screen and the journey as last saved (JourneyChanges): a count on the
# CHANGES button, the list it opens, and marks on the nodes that are new or changed.


func _setup_changes_button() -> void:
	_changes_btn = Button.new()
	_changes_btn.text = "CHANGES"
	_changes_btn.focus_mode = Control.FOCUS_NONE
	_changes_btn.tooltip_text = (
		UITheme
		. wrap_tip(
			"What you have changed since the last save: nodes added, changed and removed, and the journey's own settings. The number is as of the last autosave; opening the list counts again."
		)
	)
	UITheme.style_button(_changes_btn, UITheme.PURPLE_MID)
	_changes_btn.pressed.connect(_on_changes_pressed)
	_top_bar.add_child(_changes_btn)
	_top_bar.move_child(_changes_btn, _save_btn.get_index())


# Everything that differs between the journey as saved and the work on screen, counted now.
func _changes_now() -> Dictionary:
	return JourneyChanges.between(_saved_state, _capture_working_state())


# The button's count, from a state already captured (autosave has one in hand): nothing to compare when
# the work is exactly the saved journey.
func _count_changes_of(state: Dictionary, signature: String) -> void:
	if signature == _saved_signature:
		_show_change_count(0)
	else:
		_show_change_count(int(JourneyChanges.between(_saved_state, state)["count"]))


# Brings the CHANGES count up to date soon after an edit, not only when the list is opened or a draft is kept.
# Nothing is worked out while the author has done nothing, or is in the middle of a drag.
func _on_change_count_tick() -> void:
	if not _change_count_may_be_stale or _changes_btn == null or _saved_signature == "":
		return
	if (
		_save_btn.disabled
		or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	):
		return
	_change_count_may_be_stale = false
	var state: Dictionary = _capture_working_state()
	_count_changes_of(state, BuilderWorkingState.signature_of(state))


func _show_change_count(count: int) -> void:
	if _changes_btn != null:
		_changes_btn.text = "CHANGES" if count <= 0 else "CHANGES · %d" % count


func _on_changes_pressed() -> void:
	_commit_focused_field()
	var changes: Dictionary = _changes_now()
	_show_change_count(int(changes["count"]))
	_show_changes_modal(changes)


func _show_changes_modal(changes: Dictionary) -> void:
	var viewport_size: Vector2 = get_viewport_rect().size
	var parts: Dictionary = UITheme.build_centered_modal(
		"CHANGES SINCE THE LAST SAVE",
		UITheme.PURPLE_BRIGHT,
		Vector2i(mini(820, int(viewport_size.x * 0.9)), mini(760, int(viewport_size.y * 0.88)))
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]

	if _original_journey_folder == "":
		var never_saved: Label = Label.new()
		never_saved.text = "This journey has not been saved yet, so everything in it is new."
		UITheme.style_label(never_saved, UITheme.DARK_TEXT, 11, false)
		vbox.add_child(never_saved)

	# Clicking a node's row closes the list and goes to the node on the map.
	vbox.add_child(_changes_list(changes, _go_to_node_from.bind(modal)))

	var marks: CheckButton = CheckButton.new()
	marks.text = "MARK THEM ON THE MAP"
	marks.tooltip_text = UITheme.wrap_tip(
		"Put ＋ on each new node and ● on each changed one, until you turn this off or save."
	)
	marks.button_pressed = _change_marks_on
	marks.toggled.connect(_set_change_marks)
	vbox.add_child(marks)

	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var close_btn: Button = Button.new()
	close_btn.text = "CLOSE"
	close_btn.custom_minimum_size = Vector2(120, 0)
	UITheme.style_button(close_btn, UITheme.PURPLE_MID)
	close_btn.pressed.connect(modal.queue_free)
	button_row.add_child(close_btn)
	vbox.add_child(button_row)

	add_child(modal)


# The list of `changes` (JourneyChanges.between): ADDED, CHANGED, REMOVED and JOURNEY, each row a node's
# name and what changed in it. `go_to_node` is called with a node's id when its row is clicked; a removed
# node has nowhere to go. Shared by the CHANGES list and the lists shown before a save and on leaving.
func _changes_list(changes: Dictionary, go_to_node: Callable) -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var gutter: MarginContainer = MarginContainer.new()
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 16)
	scroll.add_child(gutter)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	gutter.add_child(list)

	if JourneyChanges.is_none(changes):
		var nothing: Label = Label.new()
		nothing.text = "No changes since the last save."
		UITheme.style_label(nothing, UITheme.OK, 13, false)
		list.add_child(nothing)
		return scroll

	var added: Array = changes["added"]
	if not added.is_empty():
		list.add_child(_changes_heading("ADDED", added.size(), UITheme.OK))
		for row: Dictionary in added:
			list.add_child(
				_change_row("＋  %s" % str(row["label"]), go_to_node.bind(str(row["id"])))
			)
	var changed: Array = changes["changed"]
	if not changed.is_empty():
		list.add_child(_changes_heading("CHANGED", changed.size(), UITheme.AMBER))
		for row: Dictionary in changed:
			var what: String = ", ".join(PackedStringArray(row["what"] as Array))
			list.add_child(
				_change_row(
					"●  %s  —  %s" % [str(row["label"]), what], go_to_node.bind(str(row["id"]))
				)
			)
	var removed: Array = changes["removed"]
	if not removed.is_empty():
		list.add_child(_changes_heading("REMOVED", removed.size(), UITheme.ERROR_SOFT))
		for row: Dictionary in removed:
			list.add_child(_change_row("✕  %s" % str(row["label"])))
	var journey_rows: Array = changes["journey"]
	var moved: int = int(changes["moved"])
	if not journey_rows.is_empty() or moved > 0:
		var row_count: int = journey_rows.size() + (1 if moved > 0 else 0)
		list.add_child(_changes_heading("JOURNEY", row_count, UITheme.CYAN))
		for row: Dictionary in journey_rows:
			var detail: String = str(row["detail"])
			list.add_child(
				_change_row(
					str(row["group"]) if detail == "" else "%s  —  %s" % [str(row["group"]), detail]
				)
			)
		if moved > 0:
			list.add_child(
				_change_row(
					"1 node moved on the map" if moved == 1 else "%d nodes moved on the map" % moved
				)
			)
	return scroll


func _changes_heading(title: String, row_count: int, colour: Color) -> Label:
	var heading: Label = Label.new()
	heading.text = "%s  ·  %d" % [title, row_count]
	UITheme.style_label(heading, colour, 11, true)
	return heading


# One row of the change list. With `on_press` it is a row that can be clicked (a node to go to); without,
# plain words.
func _change_row(text: String, on_press: Callable = Callable()) -> Control:
	if not on_press.is_valid():
		var words: Label = Label.new()
		words.text = text
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.custom_minimum_size = Vector2(120, 0)  # a wrapping Label needs a width, or grows very tall
		UITheme.style_label(words, UITheme.WHITE_SOFT, 13, false)
		return words
	var row: Button = Button.new()
	row.text = text
	row.flat = true
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.clip_text = true  # a long row is cut, and its tooltip has it whole
	row.tooltip_text = text
	row.focus_mode = Control.FOCUS_NONE
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	row.add_theme_color_override("font_hover_color", UITheme.CYAN)
	row.add_theme_font_size_override("font_size", 13)
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.pressed.connect(on_press)
	return row


func _set_change_marks(on: bool) -> void:
	_change_marks_on = on
	_refresh_graph()


# The canvas's change_provider: which nodes are new or changed since the last save, while the marks are on.
# Called on every redraw, so an untouched node is told by its hash alone (the canvas has this redraw's in
# hand); only one whose hash differs is compared in full, since a hash also changes with the order of a
# node's keys, which is no change to it.
func _change_marks() -> Dictionary:
	var marks: Dictionary = {}
	if not _change_marks_on:
		return marks
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var saved_nodes: Dictionary = (_saved_state.get("graph", {}) as Dictionary).get("nodes", {})
	var hashes: Dictionary = _graph.node_content_hashes_for(_graph_model) if _graph else {}
	for id: String in nodes:
		if not _saved_node_hashes.has(id):
			marks[id] = GraphView.CHANGE_ADDED
			continue
		var content_hash: int = (
			int(hashes[id]) if hashes.has(id) else GraphView.node_content_hash(nodes[id])
		)
		if content_hash == int(_saved_node_hashes[id]):
			continue
		if not JourneyChanges.what_changed(saved_nodes.get(id), nodes[id]).is_empty():
			marks[id] = GraphView.CHANGE_CHANGED
	return marks


# Autosave. Not while a mouse button is held (a node or a slider is being dragged: the state is between
# two values, and a pause would be felt) and not while a save is running; it comes back shortly instead.
func _on_autosave_tick() -> void:
	var busy: bool = (
		_save_btn.disabled
		or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	)
	if busy:
		_autosave_timer.start(AUTOSAVE_RETRY_SECS)
		return
	var started_usec: int = Time.get_ticks_usec()
	_keep_draft_if_changed()
	if GraphView.PERF_PROBE:
		print("[builder-perf] autosave tick · %d us" % (Time.get_ticks_usec() - started_usec))
	_autosave_timer.start(AUTOSAVE_EVERY_SECS)


# Absolute path of this journey's folder on disk, or "" if it hasn't been saved
# yet. Prefers the folder it saves to (_save_folder_name); falls back to
# the folder it was loaded from.
func _saved_journey_folder_abs() -> String:
	if _journey_name.strip_edges() != "":
		var folder: String = SettingsService.get_journeys_dir() + "/" + _save_folder_name()
		var abs: String = ProjectSettings.globalize_path(folder)
		if DirAccess.dir_exists_absolute(abs):
			return abs
	if _original_journey_folder != "":
		var orig_abs: String = ProjectSettings.globalize_path(_original_journey_folder)
		if DirAccess.dir_exists_absolute(orig_abs):
			return orig_abs
	return ""


# Opens this journey's media/ folder in the OS file browser. Requires a prior
# save so the folder exists; otherwise nudges the user to save first. Falls back
# to the journey root on the off chance media/ isn't there.
func _open_journey_folder() -> void:
	var abs: String = _saved_journey_folder_abs()
	if abs == "":
		_show_status("Save the journey first — its folder doesn't exist yet.", true)
		return
	var media_abs: String = abs + "/media"
	OS.shell_open(media_abs if DirAccess.dir_exists_absolute(media_abs) else abs)


# ── Bulk import (drop videos / a folder on the canvas → chained round nodes) ──

const BULK_IMPORT_ROW: float = 140.0  # vertical spacing between imported round nodes
const BULK_IMPORT_COL_GAP: float = 360.0  # gap to the right of existing content for the new column


# Viewport file-drop router. A folder always bulk-imports (expanded recursively). A file drop over
# the side panel is left to the per-field DropZones; over the canvas it bulk-imports rounds, falling
# back to accepting a lone image as the journey cover.
func _on_viewport_files_dropped(files: PackedStringArray) -> void:
	# With a modal open over the canvas (the custom-item editor, its list, …), the ONLY valid drop target
	# is a per-field DropZone — and those handle themselves via their own viewport hook. So swallow the drop
	# here: a funscript that missed the override drop zone must not fall through to bulk-import rounds (or
	# hijack the cover) hidden behind the modal.
	if _modal_shield_open():
		return

	# A drop onto the selected pool round's encounter drop zone wins outright — it must be
	# offered BEFORE the folder branch below, which would otherwise bulk-import the folder as
	# new round nodes onto the canvas. No live zone under the cursor → falls through.
	if _side_renderer != null and _side_renderer.try_handle_pool_drop(files):
		return

	var has_folder: bool = false
	for f: String in files:
		if DirAccess.dir_exists_absolute(f):
			has_folder = true
			break
	if has_folder:
		var expanded: PackedStringArray = ImportScanner.expand_dropped_paths(files)
		if _bulk_import_graph_rounds(expanded):
			return
		if expanded.is_empty():
			_show_status("No videos or funscripts found in the dropped folder(s).", true)
		return

	# A drop landing on the side panel: the per-field DropZones handle a single-file drop; this routes
	# a multi-funscript drop into the selected round's axis/vib slots, or an image → the cover.
	if _side_panel.get_global_rect().has_point(get_viewport().get_mouse_position()):
		_handle_side_panel_drop(files)
		return

	# A per-field DropZone under the cursor (e.g. a custom-item image zone in a modal over the canvas)
	# owns the drop — it sets its own value, so the builder stays out of it rather than bulk-importing
	# or hijacking the journey cover.
	if _drop_zone_under_cursor():
		return

	# Canvas drop: bulk round import, else accept an image as the journey cover.
	if not _bulk_import_graph_rounds(files):
		for f: String in files:
			if f.get_extension().to_lower() in JourneyData.IMAGE_EXTENSIONS:
				_cover_path = f
				_update_cover_preview()
				return


# Side-panel drop: when a round node is selected and MORE THAN ONE funscript is dropped, auto-route
# them into the node's funscript / axis / vib slots by suffix (the per-field DropZones only take one
# file each). Otherwise, with nothing selected, accept a dropped image as the journey cover.
func _handle_side_panel_drop(files: PackedStringArray) -> void:
	var node: Dictionary = (_graph_model.get("nodes", {}) as Dictionary).get(
		_selected_graph_node_id, {}
	)
	if _selected_graph_node_id != "" and node.get("type", "") == "round":
		var fs_files: Array = []
		for f: String in files:
			if f.get_extension().to_lower() in JourneyData.FUNSCRIPT_EXTENSIONS:
				fs_files.append(f)
		if fs_files.size() > 1:
			var data: Dictionary = node.get("data", {})
			if not data.has("axis_scripts"):
				data["axis_scripts"] = {}
			if not data.has("vib_scripts"):
				data["vib_scripts"] = {}
			if not data.has("estim_scripts"):
				data["estim_scripts"] = {}
			for f: String in fs_files:
				var vib_ch: String = ImportScanner.detect_vib_channel(f)
				var estim_ax: String = ImportScanner.detect_estim_axis(f)
				if vib_ch != "":
					data["vib_scripts"][vib_ch] = f
				elif estim_ax != "":
					data["estim_scripts"][estim_ax] = f
				else:
					var axis: String = ImportScanner.detect_funscript_axis(f)
					if axis == "L0":
						data["funscript_path"] = f
						if str(data.get("name", "")).strip_edges() == "":
							data["name"] = f.get_file().get_basename()
					else:
						data["axis_scripts"][axis] = f
			# Rebuild the canvas + side panel (deferred, so it lands after the per-field DropZones have
			# also processed this same drop) to show the routed paths.
			_graph.call_deferred("select_graph_node", _selected_graph_node_id)
			return

	# Nothing selected → a dropped image becomes the journey cover, unless a per-field DropZone under
	# the cursor owns the drop (it sets its own value; don't also hijack the cover).
	if _selected_graph_node_id == "" and not _drop_zone_under_cursor():
		for f: String in files:
			if f.get_extension().to_lower() in JourneyData.IMAGE_EXTENSIONS:
				_cover_path = f
				_update_cover_preview()
				return


# True when a centered modal is open (build_centered_modal joins every modal to "ui_modal"). While one is
# up it covers the canvas, so an OS file drop that isn't caught by a per-field DropZone must be ignored
# rather than bulk-imported / treated as a cover behind the modal.
func _modal_shield_open() -> bool:
	for m: Node in get_tree().get_nodes_in_group("ui_modal"):
		var c: Control = m as Control
		if c != null and c.is_visible_in_tree():
			return true
	return false


# True when a visible per-field DropZone sits under the cursor. Those zones set their own value from
# an OS file drop (DropZone._on_viewport_files_dropped), so the builder must not also treat the same
# drop as a canvas / journey-cover action. Zones join the "file_drop_zone" group in DropZone._ready.
func _drop_zone_under_cursor() -> bool:
	var mouse: Vector2 = get_viewport().get_mouse_position()
	for z: Node in get_tree().get_nodes_in_group("file_drop_zone"):
		var ctrl: Control = z as Control
		if ctrl != null and ctrl.is_visible_in_tree() and ctrl.get_global_rect().has_point(mouse):
			return true
	return false


# Bulk-imports rounds from dropped files: ImportScanner groups them into round data (a video + its
# matched scripts → one round; funscript-only groups are skipped), then this creates a chained column
# of round nodes to the right of the existing graph. One undo step. Returns true if it created a round.
func _bulk_import_graph_rounds(files: PackedStringArray) -> bool:
	var result: Dictionary = ImportScanner.build_rounds(files)
	var rounds: Array = result["rounds"]
	var skipped_no_video: int = result["skipped_no_video"]

	if rounds.is_empty():
		if skipped_no_video > 0:
			_show_status(
				(
					"No rounds created — found %d funscript%s with no matching video."
					% [skipped_no_video, "s" if skipped_no_video != 1 else ""]
				),
				true
			)
		return false

	_push_undo()
	if not _graph_model.has("nodes"):
		_graph_model["nodes"] = {}
	var nodes: Dictionary = _graph_model["nodes"]
	var origin: Vector2 = _bulk_import_origin()
	var prev_id: String = ""
	var created: Array = []
	for i in rounds.size():
		var node_id: String = JourneyData.new_node_id()
		nodes[node_id] = {
			"type": "round",
			"data": rounds[i],
			"pos": GraphLayout.snap(origin + Vector2(0.0, float(i) * BULK_IMPORT_ROW)),
			"out": [],
		}
		if prev_id != "":
			(nodes[prev_id] as Dictionary)["out"] = [{"to": node_id}]
		if str(_graph_model.get("start", "")) == "":
			_graph_model["start"] = node_id
		prev_id = node_id
		created.append(node_id)
	_graph.set_selection(created)
	var msg: String = (
		"Imported %d round%s (chained)." % [created.size(), "" if created.size() == 1 else "s"]
	)
	if skipped_no_video > 0:
		msg += (
			" Skipped %d funscript%s with no video."
			% [skipped_no_video, "s" if skipped_no_video != 1 else ""]
		)
	msg += " Ctrl+Z to undo."
	_show_status(msg, false)
	return true


# Top-left for the imported round column: near the CENTRE OF THE CURRENT VIEW, so a new import
# lands where the author is looking instead of at the far edge of the whole graph (which meant
# zooming out to find it every time). Offset up-left so the chain grows down into view. An empty
# graph starts at the origin for a tidy first layout.
func _bulk_import_origin() -> Vector2:
	if _graph_model.get("nodes", {}).is_empty():
		return Vector2.ZERO
	return GraphLayout.snap(_graph.view_center_world() + Vector2(-160.0, -80.0))


# ---------------------------------------------------------------------------
# Cover image
# ---------------------------------------------------------------------------


func _on_cover_pressed() -> void:
	var dialog: FileDialog = FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = ["*.png,*.jpg,*.jpeg,*.webp ; Image Files"]
	dialog.title = "Select Cover Image"
	SettingsService.remember_browse_dir(dialog)  # reopen where the last picker left off
	add_child(dialog)
	dialog.popup_centered(Vector2i(900, 600))
	dialog.file_selected.connect(
		func(path: String) -> void:
			_cover_path = path
			_update_cover_preview()
			dialog.queue_free()
	)
	dialog.canceled.connect(func() -> void: dialog.queue_free())


# Deep-copies a backdrop list, normalizing each entry to {path, offset:Vector2, scale, opacity} so the
# editor can mutate it without aliasing the scanner's dict.
func _dup_backdrops(src: Array) -> Array:
	var out: Array = []
	for e: Variant in src:
		var d: Dictionary = e
		(
			out
			. append(
				{
					"path": str(d.get("path", "")),
					"offset": d.get("offset", Vector2.ZERO),
					"scale": float(d.get("scale", 1.0)),
					"opacity": float(d.get("opacity", 0.6)),
					"rotation": float(d.get("rotation", 0.0)),
				}
			)
		)
	return out


# Builds the backdrop stack with textures loaded, and pushes it to the graph. Called on load and on any
# set change.
func _push_backdrops() -> void:
	if not is_instance_valid(_graph):
		return
	var combined: Array = []
	for b: Dictionary in _map_backdrops:
		combined.append(_backdrop_render_entry(b))
	_graph.set_backdrops(combined)


# One {texture, offset, scale, opacity} render entry for a stored {path, …} backdrop (texture loaded).
func _backdrop_render_entry(b: Dictionary) -> Dictionary:
	return {
		"texture": _backdrop_texture(str(b.get("path", ""))),
		"offset": b.get("offset", Vector2.ZERO),
		"scale": float(b.get("scale", 1.0)),
		"opacity": float(b.get("opacity", 0.6)),
		"rotation": float(b.get("rotation", 0.0)),
	}


# Loads (and caches by path) a backdrop image as a texture — shared by the graph render and the side-panel
# thumbnails so a big image is decoded once. Returns null for a blank/unreadable path.
func _backdrop_texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _backdrop_tex_cache.has(path):
		return _backdrop_tex_cache[path]
	var img: Image = JourneyData.load_image_smart(path)
	if img == null:
		return null
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_backdrop_tex_cache[path] = tex
	return tex


# Reorders an editable backdrop layer in the z-stack: swaps layer `i` with its neighbour `i + dir` (+1 =
# toward the front / drawn later, -1 = toward the back). Clears any active reposition (indices shift) and
# re-pushes so the draw order updates. The side panel rebuilds after to refresh the cards.
func _move_backdrop(i: int, dir: int) -> void:
	var j: int = i + dir
	if i < 0 or i >= _map_backdrops.size() or j < 0 or j >= _map_backdrops.size():
		return
	var tmp: Variant = _map_backdrops[i]
	_map_backdrops[i] = _map_backdrops[j]
	_map_backdrops[j] = tmp
	_backdrop_reposition_idx = -1
	if is_instance_valid(_graph):
		_graph.set_backdrop_reposition(-1)
	_push_backdrops()


# Live placement push for layer `i` (slider edits), reusing the loaded texture so a big image isn't
# reloaded each tick.
func _push_backdrop_transform(i: int) -> void:
	if is_instance_valid(_graph) and i >= 0 and i < _map_backdrops.size():
		var b: Dictionary = _map_backdrops[i]
		_graph.set_backdrop_transform(
			i, b["offset"], float(b["scale"]), float(b["opacity"]), float(b.get("rotation", 0.0))
		)


# Loads the cover image from _cover_path into _cover_texture. The journey-info
# side-panel view reads _cover_texture when building its preview widget.
func _update_cover_preview() -> void:
	if _cover_path == "":
		_cover_texture = null
	else:
		var img: Image = JourneyData.load_image_smart(_cover_path)
		if img != null:
			_cover_texture = ImageTexture.create_from_image(img)
	# Rebuild journey-info panel so the preview widget picks up the new texture
	# (only if no node is currently selected).
	if _selected_graph_node_ids.is_empty():
		_side_renderer.show_journey_info_panel()


# ---------------------------------------------------------------------------
# Load existing journey for editing
# ---------------------------------------------------------------------------


# Graph-editor load (L1): journey-level meta (same source as the tree loader) + the composed
# graph with positions (Format 2 read, or legacy migrated + seeded). Mutates _graph_model IN
# PLACE so the deferred set_graph from _setup_graph_view renders the populated graph.
func _load_graph(journey: Dictionary) -> void:
	var parsed: Dictionary = JourneyData.parse_journey(journey)
	_journey_name = parsed["name"]
	# Carry the existing id forward so saving an edited journey keeps its identity. Blank for a
	# journey written before ids existed - it gets one on this save.
	_journey_id = str(journey.get("journey_id", ""))
	_journey_author = parsed["author"]
	_journey_desc = parsed["description"]
	_journey_difficulty_idx = parsed["difficulty_idx"]
	_journey_tags = (parsed.get("tags", []) as Array).duplicate()
	_journey_map_enabled = bool(parsed.get("map_enabled", true))
	_journey_show_fork_counts = bool(parsed.get("show_fork_counts", true))
	_journey_show_loops_on_map = bool(parsed.get("show_loops_on_map", false))
	# Map backdrops: the scanner resolved each layer's image (media/<file>) + placement into map_backdrops.
	_backdrop_tex_cache.clear()
	_map_backdrops = _dup_backdrops(journey.get("map_backdrops", []))
	_push_backdrops()  # no-op until the graph exists; _setup_graph_view re-pushes on first load
	_journey_counters = (parsed.get("counters", []) as Array).duplicate(true)
	_journey_flags = (parsed.get("flags", []) as Array).duplicate(true)
	# Custom journey items come from the scanner's resolved `items` on the raw journey dict —
	# NOT from `parsed`, whose "items" key is JourneyData.parse_journey's NODE SEQUENCE (a name
	# collision). Reading `parsed["items"]` here loaded the round/shop nodes as blank custom items.
	_journey_items = (journey.get("items", []) as Array).duplicate(true)
	# Cast roster — from the scanner's resolved `characters` (absolute portrait paths for display), same
	# reasoning as items above (`parsed["characters"]` would be the raw pass-through, unresolved).
	_journey_characters = (journey.get("characters", []) as Array).duplicate(true)
	_journey_settings = (journey.get("settings", []) as Array).duplicate(true)
	_journey_minigames = (journey.get("minigames", []) as Array).duplicate(true)
	_journey_style = JourneyStyle.normalize(journey.get("journey_style", {}))
	_journey_bgm = (journey.get("bgm", []) as Array).duplicate(true)
	_journey_bgm_volume = float(journey.get("bgm_volume", JourneyData.DEFAULT_BGM_VOLUME))
	_journey_map_fog = bool(parsed.get("map_fog", false))
	_journey_map_fog_reveal = int(parsed.get("map_fog_reveal", 1))
	_journey_mystery_preview = bool(parsed.get("mystery_preview", false))
	_journey_auto_advance_enabled = bool(parsed.get("auto_advance_enabled", false))
	_journey_auto_advance_storyboard_secs = int(parsed.get("auto_advance_storyboard_secs", 20))
	_journey_auto_advance_fork_secs = int(parsed.get("auto_advance_fork_secs", 45))
	_journey_finish_node = str(parsed.get("finish_node", ""))
	# The old on/off toggle is gone: a picked default IS the switch now. A journey saved with it OFF kept a
	# default that never played — drop it, so the journey plays exactly as it did.
	if not bool(parsed.get("allow_finish", false)):
		_journey_finish_node = ""
	_journey_finish_label = str(parsed.get("finish_label", ""))
	_journey_finish_hold_text = str(parsed.get("finish_hold_text", ""))
	# Read from the catalogue entry itself: JourneyData.parse_journey passes on a fixed list of keys.
	_journey_sequel_link = (
		(journey.get("sequel_link", JourneySequel.no_link()) as Dictionary).duplicate(true)
	)
	if (parsed["cover_path"] as String) != "":
		_cover_path = parsed["cover_path"]
		_update_cover_preview()
	var folder: String = journey.get("folder", "")
	var loaded: Dictionary = JourneyScanner.parse_graph_for_editor(
		folder, journey.get("folder_name", (folder as String).get_file())
	)
	# Seed positions from the TREE layout (compact + centered on x=0, the layout the author knows),
	# keyed by node_id. For a saved Format-2 journey parse_journey yields no items, so tree_pos is
	# empty and the positions read from disk are kept.
	var tree_pos: Dictionary = _graph.tree_positions(parsed.get("items", []))
	for id: String in loaded.get("nodes", {}):
		if tree_pos.has(id):
			(loaded["nodes"][id] as Dictionary)["pos"] = tree_pos[id]
	_graph_model.clear()
	_graph_model.merge(loaded, true)
	# Every node in the form its editor would put it in, so clicking one writes nothing (see
	# JourneyData.normalize_node_for_editor) — and the baseline below is taken from that form, so a click
	# never reads as unsaved work.
	_normalize_nodes_for_editor(_graph_model.get("nodes", {}))
	_mark_clean()


# JourneyData.normalize_node_for_editor over every node of `nodes` ({id: node}), in place.
static func _normalize_nodes_for_editor(nodes: Dictionary) -> void:
	for id: Variant in nodes:
		var node: Variant = nodes[id]
		if node is Dictionary:
			JourneyData.normalize_node_for_editor(node)


# Graph editor: the selection set changed (click / ctrl/shift-click / marquee / clear / programmatic).
# Mirror it and show the matching side panel — journey info (0), the node editor (1), or the
# multi-select panel (2+).
func _on_graph_selection_changed(ids: Array) -> void:
	_selected_comment_idx = -1  # selecting a node (or clearing) takes over from any open note/frame
	_selected_frame_idx = -1
	_selected_graph_node_ids = ids.duplicate()
	_selected_graph_node_id = str(ids[0]) if ids.size() == 1 else ""
	_refresh_arrange_button()
	# With GraphView.PERF_PROBE on, each of these prints its own "[builder-perf] side panel · …" line,
	# split by section (BuilderSidePanel._end_panel_build), so the cost is not timed again here.
	match ids.size():
		0:
			_side_renderer.show_journey_info_panel()
		1:
			_side_renderer.show_graph_node_editor(str(ids[0]))
		_:
			_side_renderer.show_graph_multi_select_panel(ids)


# Graph editor: a node was clicked while wiring an edge — it's the connect target.
func _on_connect_target_picked(node_id: String) -> void:
	if _connecting_from != "":
		_finish_connect(node_id)


# Graph editor: an out-handle was dragged onto a target node — wire source→target through the same
# validation + undo as the button-driven connect.
func _on_edge_drawn(source_id: String, edge_idx: int, target_id: String) -> void:
	_connecting_from = source_id
	_connecting_edge_idx = edge_idx
	_finish_connect(target_id)


# Graph editor: create a fresh node of `type`, placed near the selection (grid-snapped) and
# unconnected — the author wires it with edges (slice 3c). Becomes the start if it's the first node.
func _create_graph_node(type: String, at_world: Variant = null) -> void:
	_push_undo()
	if not _graph_model.has("nodes"):
		_graph_model["nodes"] = {}
	var nodes: Dictionary = _graph_model["nodes"]
	var template: Dictionary = JourneyData.new_item(type)
	var node_id: String = str(template.get("node_id", JourneyData.new_node_id()))
	var data: Dictionary = template.duplicate(true)
	data.erase("type")
	data.erase("node_id")
	data.erase("paths")  # node-level / edge-level keys
	var out: Array = []
	if type == "fork":
		for p: Dictionary in template.get("paths", []):
			out.append(
				{
					"to": "",
					"name": p.get("name", ""),
					"description": p.get("description", ""),
					"image_path": "",
					"weight": int(p.get("weight", 1)),
					"threshold": int(p.get("threshold", 0)),
					"required_item": str(p.get("required_item", "")),
					"cost": int(p.get("cost", 0))
				}
			)
	# Cursor placement (right-click menu) centres the node on the click; otherwise drop it just right of
	# the selected node, else at the origin.
	var pos: Vector2 = Vector2.ZERO
	if at_world is Vector2:
		pos = (at_world as Vector2) - Vector2(GraphView.NODE_WIDTH, GraphView.NODE_HEIGHT) * 0.5
	elif _selected_graph_node_id != "" and nodes.has(_selected_graph_node_id):
		pos = (
			(nodes[_selected_graph_node_id] as Dictionary).get("pos", Vector2.ZERO)
			+ Vector2(240.0, 0.0)
		)
	nodes[node_id] = {"type": type, "data": data, "pos": GraphLayout.snap(pos), "out": out}
	# Already in its editor's form, so the selection below opens an editor that writes nothing.
	JourneyData.normalize_node_for_editor(nodes[node_id])
	if str(_graph_model.get("start", "")) == "":
		_graph_model["start"] = node_id
	_graph.select_graph_node(node_id)


# Graph editor: drop a linked Loop pair — a Loop Start marker with a Loop End below it, pre-wired
# start → end and with the End's back-jump (loop_to) auto-set to the Start (that pairing IS the loop, so
# there's no "loop back to…" picker). The End seeds one "after 3 loops" exit so the loop is valid and
# legible immediately; the author then inserts body nodes between the two markers.
func _create_loop_pair(at_world: Variant = null) -> void:
	_push_undo()
	if not _graph_model.has("nodes"):
		_graph_model["nodes"] = {}
	var nodes: Dictionary = _graph_model["nodes"]

	var start_tpl: Dictionary = JourneyData.new_item("loop_start")
	var end_tpl: Dictionary = JourneyData.new_item("loop_end")
	var start_id: String = str(start_tpl["node_id"])
	var end_id: String = str(end_tpl["node_id"])

	var start_data: Dictionary = start_tpl.duplicate(true)
	start_data.erase("type")
	start_data.erase("node_id")
	var end_data: Dictionary = end_tpl.duplicate(true)
	end_data.erase("type")
	end_data.erase("node_id")
	end_data["loop_to"] = start_id  # the pairing — the End replays back to this Start
	end_data["loop_conditions"] = [LoopRules.new_rule(LoopRules.REPEATS)]  # a valid, legible default exit

	# Placement: Start at the click (or right of the selection), End one node-drop below it.
	var start_pos: Vector2 = Vector2.ZERO
	if at_world is Vector2:
		start_pos = (
			(at_world as Vector2) - Vector2(GraphView.NODE_WIDTH, GraphView.NODE_HEIGHT) * 0.5
		)
	elif _selected_graph_node_id != "" and nodes.has(_selected_graph_node_id):
		start_pos = (
			(nodes[_selected_graph_node_id] as Dictionary).get("pos", Vector2.ZERO)
			+ Vector2(240.0, 0.0)
		)
	var end_pos: Vector2 = start_pos + Vector2(0.0, 200.0)

	nodes[start_id] = {
		"type": "loop_start",
		"data": start_data,
		"pos": GraphLayout.snap(start_pos),
		"out": [{"to": end_id}],
	}
	nodes[end_id] = {
		"type": "loop_end",
		"data": end_data,
		"pos": GraphLayout.snap(end_pos),
		"out": [],
	}
	if str(_graph_model.get("start", "")) == "":
		_graph_model["start"] = start_id
	_graph.select_graph_node(end_id)  # open the End's editor — its exit rules live there


# The other half of a Loop pair for a Loop Start / Loop End (or "" for any other node). Deleting one
# marker takes its partner with it — a lone marker is invalid (a Start with no End, or an End with no
# Start), so the two always live and die together.
func _loop_pair_partner(node_id: String) -> String:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var node: Dictionary = nodes.get(node_id, {})
	match str(node.get("type", "")):
		"loop_end":
			var start: String = str((node.get("data", {}) as Dictionary).get("loop_to", ""))
			return start if nodes.has(start) else ""
		"loop_start":
			for nid: String in nodes:
				var n: Dictionary = nodes[nid]
				if (
					str(n.get("type", "")) == "loop_end"
					and str((n.get("data", {}) as Dictionary).get("loop_to", "")) == node_id
				):
					return str(nid)
	return ""


# Graph editor: delete a node and every edge pointing at it. Re-homes the start if needed. A Loop marker
# takes its paired marker with it (a lone Loop Start / End is invalid).
func _delete_graph_node(node_id: String) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if not nodes.has(node_id):
		return
	_push_undo()
	var doomed: Dictionary = {node_id: true}
	var partner: String = _loop_pair_partner(node_id)
	if partner != "":
		doomed[partner] = true
	for id: String in doomed:
		nodes.erase(id)
	for id: String in nodes:
		var kept: Array = []
		for e: Dictionary in (nodes[id] as Dictionary).get("out", []):
			if not doomed.has(str(e.get("to", ""))):
				kept.append(e)
		(nodes[id] as Dictionary)["out"] = kept
	_drop_aftercare_links_to(doomed)
	if doomed.has(_journey_finish_node):
		_journey_finish_node = ""
	if doomed.has(str(_graph_model.get("start", ""))):
		_graph_model["start"] = (nodes.keys()[0] as String) if not nodes.is_empty() else ""
	_deselect_node()


# Drops the current node selection. clear_graph_selection emits graph_selection_changed([]), which
# (via _on_graph_selection_changed) clears the mirror and returns the side panel to journey info.
func _deselect_node() -> void:
	_graph.clear_graph_selection()


# Deletes every node in the current selection — the Delete shortcut and the multi-select panel — as
# one undoable action. (Single-node delete from the node editor's button stays on _delete_graph_node.)
func _delete_selected_nodes() -> void:
	if _selected_graph_node_ids.is_empty():
		return
	_push_undo()
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var doomed: Array = _selected_graph_node_ids.duplicate()
	# A Loop marker can't survive without its partner — pull the other half in too (dedup against the
	# selection, e.g. when both halves were already marquee-selected).
	for nid: String in doomed.duplicate():
		var partner: String = _loop_pair_partner(nid)
		if partner != "" and partner not in doomed:
			doomed.append(partner)
	for nid: String in doomed:
		nodes.erase(nid)
	# Strip every edge (and aftercare link) that pointed at a deleted node.
	var doomed_set: Dictionary = {}
	for nid: String in doomed:
		doomed_set[nid] = true
	for id: String in nodes:
		var kept: Array = []
		for e: Dictionary in (nodes[id] as Dictionary).get("out", []):
			if not doomed_set.has(str(e.get("to", ""))):
				kept.append(e)
		(nodes[id] as Dictionary)["out"] = kept
	_drop_aftercare_links_to(doomed_set)
	if doomed_set.has(_journey_finish_node):
		_journey_finish_node = ""
	if str(_graph_model.get("start", "")) in doomed:
		_graph_model["start"] = (nodes.keys()[0] as String) if not nodes.is_empty() else ""
	_remove_comments_by_index(_graph.get_selected_comments())  # marquee-selected notes go with the nodes
	_deselect_node()


# Removes the comments at the given indices (a marquee's multi-note delete). Rebuilds the array so shifting
# indices can't corrupt the removal. No undo of its own — the caller already snapshotted.
func _remove_comments_by_index(idxs: Array) -> void:
	if idxs.is_empty():
		return
	var drop: Dictionary = {}
	for i: Variant in idxs:
		drop[int(i)] = true
	var kept: Array = []
	var comments: Array = _graph_model.get("comments", [])
	for ci: int in comments.size():
		if not drop.has(ci):
			kept.append(comments[ci])
	_graph_model["comments"] = kept


# Delete the notes a marquee selected when the selection is notes-only (no nodes). One undo step.
func _delete_marquee_comments() -> void:
	var idxs: Array = _graph.get_selected_comments()
	if idxs.is_empty():
		return
	_push_undo()
	_remove_comments_by_index(idxs)
	_graph.clear_selected_comments()
	_refresh_graph()


# ── Clipboard (copy / cut / paste / duplicate) ───────────────────────────────


# Builds a clipboard-shaped list ([{id, node}] deep copies) from the current selection.
func _snapshot_selection() -> Array:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var entries: Array = []
	for id: String in _selected_graph_node_ids:
		if nodes.has(id):
			entries.append({"id": id, "node": (nodes[id] as Dictionary).duplicate(true)})
	return entries


# Deep copies of every sticky note pinned to a node in the current selection — captured alongside the nodes
# so copy/cut/paste/duplicate carries a pinned note with its node (paste remaps node_id, see _paste_nodes).
func _snapshot_pinned_comments() -> Array:
	var out: Array = []
	for c: Dictionary in _graph_model.get("comments", []):
		if _selected_graph_node_ids.has(str(c.get("node_id", ""))):
			out.append((c as Dictionary).duplicate(true))
	return out


# Removes every note pinned to one of `node_ids` (used on CUT so the notes travel with the cut nodes rather
# than dangling). No undo push of its own — the caller's node delete already snapshotted the notes.
func _remove_pinned_comments(node_ids: Array) -> void:
	var kept: Array = []
	for c: Dictionary in _graph_model.get("comments", []):
		if not node_ids.has(str(c.get("node_id", ""))):
			kept.append(c)
	_graph_model["comments"] = kept


# Ctrl+C — copy the active selection (a note or the node[s]). Mirrors the Delete priority:
# note → nodes (the selection is exclusive, so at most one applies).
func _copy_selection() -> void:
	if _selected_comment_idx >= 0:
		var comments: Array = _graph_model.get("comments", [])
		if _selected_comment_idx >= comments.size():
			return
		_clip_comment = (comments[_selected_comment_idx] as Dictionary).duplicate(true)
		_clip_kind = "comment"
		_paste_count = 0
		_show_status("Copied note — Ctrl+V to paste.", false)
	elif not _selected_graph_node_ids.is_empty():
		_node_clipboard = _snapshot_selection()
		_clip_comments = _snapshot_pinned_comments()
		_clip_default_aftercare = ""
		_clip_was_cut = false
		_clip_kind = "nodes"
		_paste_count = 0
		_show_status(
			(
				"Copied %d node%s — Ctrl+V to paste."
				% [_node_clipboard.size(), "" if _node_clipboard.size() == 1 else "s"]
			),
			false
		)


# Ctrl+X — copy the active selection, then delete it (one undo step).
func _cut_selection() -> void:
	if _selected_comment_idx >= 0:
		var comments: Array = _graph_model.get("comments", [])
		if _selected_comment_idx >= comments.size():
			return
		_clip_comment = (comments[_selected_comment_idx] as Dictionary).duplicate(true)
		_clip_kind = "comment"
		_paste_count = 0
		_delete_comment(_selected_comment_idx)
	elif not _selected_graph_node_ids.is_empty():
		var sel_ids: Array = _selected_graph_node_ids.duplicate()
		_node_clipboard = _snapshot_selection()
		_clip_comments = _snapshot_pinned_comments()
		_clip_default_aftercare = _default_aftercare_in_selection()
		_clip_was_cut = true
		_clip_kind = "nodes"
		_paste_count = 0
		_delete_selected_nodes()  # pushes ONE undo snapshotting the nodes AND their pinned notes
		_remove_pinned_comments(sel_ids)  # the notes leave with the cut nodes (same undo step)
		_refresh_graph()


# Ctrl+V — paste the clipboard into the CENTRE OF THE CURRENT VIEW (not back at the copied nodes'
# original spot, which is often scrolled off-screen), cascading down-right on repeated pastes.
func _paste_clipboard() -> void:
	if _clip_kind == "":
		return
	_paste_count += 1
	match _clip_kind:
		"nodes":
			_paste_nodes(
				_node_clipboard,
				_view_paste_offset(_clip_positions(_node_clipboard)),
				_clip_comments,
				_clip_default_aftercare,
				_clip_was_cut
			)
		"comment":
			var cpos: Vector2 = _clip_comment.get("pos", Vector2.ZERO)
			_paste_comment(_clip_comment, _view_paste_offset([cpos]))


# Ctrl+D — duplicate the active selection in place (a small nudge off the original, so the copy is
# visible right where the author is working — deliberately NOT recentred on the view like paste).
func _duplicate_selection() -> void:
	if _selected_comment_idx >= 0:
		var comments: Array = _graph_model.get("comments", [])
		if _selected_comment_idx < comments.size():
			_paste_comment(
				(comments[_selected_comment_idx] as Dictionary).duplicate(true), PASTE_OFFSET
			)
	elif not _selected_graph_node_ids.is_empty():
		_paste_nodes(_snapshot_selection(), PASTE_OFFSET, _snapshot_pinned_comments())


# The default aftercare's id when it is among the selected nodes, else "".
func _default_aftercare_in_selection() -> String:
	return _journey_finish_node if _selected_graph_node_ids.has(_journey_finish_node) else ""


# Top-left positions of a clipboard-shaped node list, used to find the group's bounds for centering.
func _clip_positions(entries: Array) -> Array:
	var out: Array = []
	for entry: Dictionary in entries:
		out.append((entry.get("node", {}) as Dictionary).get("pos", Vector2.ZERO) as Vector2)
	return out


# Offset that lands the pasted group's centre on the current view centre, then cascades down-right on
# repeat pastes so successive Ctrl+V don't stack exactly. `positions` are the source top-left corners;
# adding half a node recentres the group on its middle rather than its top-left corner.
func _view_paste_offset(positions: Array) -> Vector2:
	if positions.is_empty():
		return Vector2.ZERO
	var top_left: Vector2 = positions[0]
	var bottom_right: Vector2 = positions[0]
	for p: Vector2 in positions:
		top_left = top_left.min(p)
		bottom_right = bottom_right.max(p)
	var half_node: Vector2 = Vector2(GraphView.NODE_WIDTH, GraphView.NODE_HEIGHT) * 0.5
	var group_centre: Vector2 = (top_left + bottom_right) * 0.5 + half_node
	var cascade: Vector2 = PASTE_OFFSET * float(_paste_count - 1)
	return _graph.view_center_world() - group_centre + cascade


# Creates fresh nodes from a clipboard-shaped list, translated by `offset` (view-centred on paste, a
# small nudge on duplicate). Edges between copied nodes are remapped to the new ids; an edge leaving
# the copied set is dropped (regular node) or unwired (fork choice, so the fork keeps all its slots).
# A round's own aftercare link, kept on the node beside its edges, comes along the same way
# (JourneyGraph.pasted_aftercare_link; `after_a_cut` keeps a link to aftercare that was not pasted with
# it). `default_aftercare` is the id the journey's default aftercare had among the cut nodes ("" when it
# wasn't): when the journey has no default by now, the pasted copy becomes it. Pushes undo and selects
# the new nodes.
func _paste_nodes(
	entries: Array,
	offset: Vector2,
	pinned_comments: Array = [],
	default_aftercare: String = "",
	after_a_cut: bool = false
) -> void:
	if entries.is_empty():
		return
	_push_undo()
	if not _graph_model.has("nodes"):
		_graph_model["nodes"] = {}
	var nodes: Dictionary = _graph_model["nodes"]
	# Fresh id per copied node, so internal edges can be remapped from old id -> new id. A node that was
	# cut keeps its id when it comes back (JourneyGraph.pasted_node_keeps_its_id): what names it from
	# outside the graph, a sequel's STARTS FROM row here or in another journey, still finds it.
	var old_to_new_id: Dictionary = {}
	for entry: Dictionary in entries:
		var copied_id: String = str(entry["id"])
		old_to_new_id[copied_id] = (
			copied_id
			if JourneyGraph.pasted_node_keeps_its_id(copied_id, nodes, after_a_cut)
			else JourneyData.new_node_id()
		)
	var pasted_ids: Array = []
	for entry: Dictionary in entries:
		var src: Dictionary = entry["node"]
		var new_id: String = str(old_to_new_id[str(entry["id"])])
		var src_type: String = str(src.get("type", "round"))
		var out_edges: Array = []
		if src_type == "fork":
			# A fork keeps every slot: an edge to a node outside the copied set is unwired (to = "").
			for edge: Dictionary in src.get("out", []):
				var new_edge: Dictionary = (edge as Dictionary).duplicate(true)
				var target_id: String = str(edge.get("to", ""))
				new_edge["to"] = (
					str(old_to_new_id[target_id]) if old_to_new_id.has(target_id) else ""
				)
				out_edges.append(new_edge)
		else:
			# A regular node just drops any edge leaving the copied set.
			for edge: Dictionary in src.get("out", []):
				var target_id: String = str(edge.get("to", ""))
				if old_to_new_id.has(target_id):
					var new_edge: Dictionary = (edge as Dictionary).duplicate(true)
					new_edge["to"] = str(old_to_new_id[target_id])
					out_edges.append(new_edge)
		var data: Dictionary = (src.get("data", {}) as Dictionary).duplicate(true)
		data.erase("type")
		data.erase("node_id")
		data.erase("paths")  # node/edge-level keys never live in data
		nodes[new_id] = {
			"type": src_type,
			"data": data,
			"pos": GraphLayout.snap((src.get("pos", Vector2.ZERO) as Vector2) + offset),
			"out": out_edges,
		}
		var aftercare_to: String = JourneyGraph.pasted_aftercare_link(
			str(src.get(JourneyGraph.AFTERCARE_KEY, "")), old_to_new_id, nodes, after_a_cut
		)
		if aftercare_to != "":
			JourneyGraph.set_aftercare_link(
				nodes[new_id], aftercare_to, str(src.get(JourneyGraph.AFTERCARE_TEXT_KEY, ""))
			)
		pasted_ids.append(new_id)

	if _journey_finish_node == "" and old_to_new_id.has(default_aftercare):
		_journey_finish_node = str(old_to_new_id[default_aftercare])
	# A journey with no start (everything was cut) starts at the first pasted node that is not aftercare:
	# aftercare is where a run ends, never where it begins.
	if str(_graph_model.get("start", "")) == "":
		var aftercare: Dictionary = JourneyGraph.aftercare_ids(_graph_model, _journey_finish_node)
		for pasted_id: String in pasted_ids:
			if not aftercare.has(pasted_id):
				_graph_model["start"] = pasted_id
				break

	# Re-create the notes that were pinned to the copied nodes, re-pinned to the new node ids and offset by
	# the same amount so each note lands in the same spot beside its (pasted) node.
	if not pinned_comments.is_empty():
		if not _graph_model.has("comments"):
			_graph_model["comments"] = []
		var comments: Array = _graph_model["comments"]
		for pc: Dictionary in pinned_comments:
			var old_nid: String = str(pc.get("node_id", ""))
			if not old_to_new_id.has(old_nid):
				continue  # its node wasn't in the pasted set — skip rather than leave a dangling pin
			var nc: Dictionary = (pc as Dictionary).duplicate(true)
			nc["node_id"] = str(old_to_new_id[old_nid])
			nc["pos"] = GraphLayout.snap((pc.get("pos", Vector2.ZERO) as Vector2) + offset)
			comments.append(nc)

	_graph.set_selection(pasted_ids)
	_show_status(
		"Pasted %d node%s." % [pasted_ids.size(), "" if pasted_ids.size() == 1 else "s"], false
	)


# Paste a sticky note from the clipboard, translated by `offset` (view-centred on paste, a small
# nudge on duplicate); selects it. One undo step.
func _paste_comment(comment: Dictionary, offset: Vector2) -> void:
	if comment.is_empty():
		return
	_push_undo()
	if not _graph_model.has("comments"):
		_graph_model["comments"] = []
	var comments: Array = _graph_model["comments"]
	var nc: Dictionary = comment.duplicate(true)
	nc["pos"] = GraphLayout.snap((comment.get("pos", Vector2.ZERO) as Vector2) + offset)
	comments.append(nc)
	_graph.deselect_nodes_silent()
	_selected_graph_node_ids = []
	_selected_graph_node_id = ""
	_selected_frame_idx = -1
	_selected_comment_idx = comments.size() - 1
	_refresh_graph()
	_side_renderer.show_comment_editor(_selected_comment_idx)
	_show_status("Pasted note.", false)


# Graph editor click-to-connect: arm/cancel connect mode from `source_id` (a regular node's
# single out-edge). While armed, the next node click on the canvas is the target (see
# _on_connect_target_picked → _finish_connect).
func _begin_connect(source_id: String) -> void:
	if _connecting_from == source_id and _connecting_edge_idx == -1:
		_connecting_from = ""
		_graph.set_connect_mode(false)
		_show_status("Connect cancelled.", false)
	else:
		_connecting_from = source_id
		_connecting_edge_idx = -1
		_graph.set_connect_mode(true)
		_show_status("Connect: click the target node on the graph (or press Cancel).", false)
	_side_renderer.show_graph_node_editor(source_id)


# Graph editor (fork out-edges): arm/cancel connect mode for a specific fork CHOICE (out-edge
# index) rather than a regular node's single edge. The next node click wires that choice's target.
func _begin_connect_fork_edge(fork_id: String, edge_idx: int) -> void:
	if _connecting_from == fork_id and _connecting_edge_idx == edge_idx:
		_connecting_from = ""
		_connecting_edge_idx = -1
		_graph.set_connect_mode(false)
		_show_status("Connect cancelled.", false)
	else:
		_connecting_from = fork_id
		_connecting_edge_idx = edge_idx
		_graph.set_connect_mode(true)
		_show_status("Connect: click the target node for this choice (or press Cancel).", false)
	_side_renderer.show_graph_node_editor(fork_id)


# Completes a click-to-connect: wires the armed source to `target_id` — either a fork choice's
# out-edge (when _connecting_edge_idx >= 0) or a regular node's single out-edge. Rejects a
# self-link or anything that would form a cycle (the runtime is a DAG). Re-selects the source.
func _finish_connect(target_id: String) -> void:
	var source: String = _connecting_from
	var edge_idx: int = _connecting_edge_idx
	_connecting_from = ""
	_connecting_edge_idx = -1
	_graph.set_connect_mode(false)
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if source == "" or not nodes.has(source):
		return
	if edge_idx == GraphView.AFTERCARE_EDGE_IDX:
		_finish_aftercare_link(source, target_id)
		return
	if target_id == source or not nodes.has(target_id):
		_show_status("Connect cancelled (can't link a node to itself).", true)
		_graph.select_graph_node(source)
		return
	if JourneyGraph.reachable_ids(_graph_model, target_id).has(source):
		_show_status("Can't connect — that would create a loop.", true)
		_graph.select_graph_node(source)
		return
	var crossing: String = _aftercare_crossing_text(source, target_id)
	if crossing != "":
		_show_status(crossing, true)
		_graph.select_graph_node(source)
		return
	# A fork can't point two of its choices at the same node — one choice per target.
	if edge_idx >= 0:
		var src_out: Array = (nodes[source] as Dictionary).get("out", [])
		for j in src_out.size():
			if j != edge_idx and str((src_out[j] as Dictionary).get("to", "")) == target_id:
				_show_status("That fork already has a choice leading to this node.", true)
				_graph.select_graph_node(source)
				return
	_push_undo()
	if edge_idx >= 0:
		# Fork choice — wire just this out-edge, leaving the fork's other choices untouched.
		var edges: Array = (nodes[source] as Dictionary).get("out", [])
		if edge_idx < edges.size():
			(edges[edge_idx] as Dictionary)["to"] = target_id
	else:
		(nodes[source] as Dictionary)["out"] = [{"to": target_id}]
	_graph.select_graph_node(source)


# ── Aftercare links (a round's "I came" target) ──────────────────────────────


# The nodes the main journey plays ({} without a valid start) — aftercare may not sit among them. A
# sequel's STARTS FROM nodes begin it too.
func _journey_node_ids() -> Dictionary:
	return JourneyGraph.journey_ids(_graph_model, _sequel_start_nodes())


# The nodes of this journey a continued run can begin at, other than START: the STARTS FROM rows' nodes
# and every other ending's, those that still exist (JourneySequel.continued_start_nodes; an ending it
# doesn't continue from has no node). Empty for a journey that continues nothing.
func _sequel_start_nodes() -> Array:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var journey_start: String = str(_graph_model.get("start", ""))
	var starts: Array = []
	for start: String in JourneySequel.continued_start_nodes(_journey_sequel_link):
		if nodes.has(start) and start != journey_start:
			starts.append(start)
	return starts


# Why a regular edge source → target may not be drawn, or "" when it may. Aftercare sequences are the
# run's ending rounds: "I came" is their only way in, and they never lead back into the journey.
func _aftercare_crossing_text(source: String, target_id: String) -> String:
	var journey: Dictionary = _journey_node_ids()
	var aftercare: Dictionary = JourneyGraph.aftercare_ids(_graph_model, _journey_finish_node)
	if journey.has(source) and aftercare.has(target_id) and not journey.has(target_id):
		return 'Can\'t connect — that node is aftercare, which only "I came" leads into.'
	if aftercare.has(source) and not journey.has(source) and journey.has(target_id):
		return "Can't connect — aftercare is the ending, so it can't lead back into the journey."
	return ""


# Links `round_id`'s "I came" button to `target_id`, the entry of its own aftercare sequence (a round or
# storyboard the journey doesn't play). The link offers "I came" in THIS round only — it never turns the
# button on journey-wide; the journey toggle and the default aftercare do that.
func _finish_aftercare_link(round_id: String, target_id: String) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var round_node: Dictionary = nodes.get(round_id, {})
	if str(round_node.get("type", "")) != "round" or target_id == round_id:
		return
	if not JourneyGraph.can_begin_aftercare(nodes.get(target_id, {})):
		_show_status("Aftercare starts with a round, a storyboard or a silent fork.", true)
		return
	if _journey_node_ids().has(target_id):
		_show_status(
			"Aftercare must sit off the journey — link to a node the journey doesn't play.", true
		)
		return
	if str(round_node.get(JourneyGraph.AFTERCARE_KEY, "")) == target_id:
		return
	_push_undo()
	# Re-pointing keeps the round's hold text — it's the author's words for this round, not for the target.
	var text: String = str(round_node.get(JourneyGraph.AFTERCARE_TEXT_KEY, ""))
	JourneyGraph.set_aftercare_link(round_node, target_id, text)
	_graph.select_graph_node(round_id)
	_show_status('Aftercare linked — this round offers "I came" and plays that sequence.', false)


# Removes `round_id`'s own aftercare link, so "I came" there falls back to the journey's default (or is no
# longer offered there, when the journey doesn't turn it on everywhere).
func _remove_aftercare_link(round_id: String) -> void:
	var round_node: Dictionary = (_graph_model.get("nodes", {}) as Dictionary).get(round_id, {})
	if not round_node.has(JourneyGraph.AFTERCARE_KEY):
		return
	_push_undo()
	JourneyGraph.drop_aftercare_link(round_node)
	_graph.select_graph_node(round_id)
	_show_status(
		(
			"Aftercare link removed — this round uses the journey's default aftercare."
			if _journey_finish_node != ""
			else 'Aftercare link removed — this round no longer offers "I came".'
		),
		false
	)


# Sets the hold text `round_id`'s own aftercare link brings (blank = the journey's hold text). Typed live
# from the side panel, so no undo step per keystroke — like the other text fields there.
func _set_aftercare_text(round_id: String, text: String) -> void:
	var round_node: Dictionary = (_graph_model.get("nodes", {}) as Dictionary).get(round_id, {})
	var to: String = str(round_node.get(JourneyGraph.AFTERCARE_KEY, ""))
	if to == "":
		return
	JourneyGraph.set_aftercare_link(round_node, to, text)


# Drops every aftercare link that points at a node in `doomed` (being deleted), so none dangles.
func _drop_aftercare_links_to(doomed: Dictionary) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	for id: String in nodes:
		var n: Dictionary = nodes[id]
		if doomed.has(str(n.get(JourneyGraph.AFTERCARE_KEY, ""))):
			JourneyGraph.drop_aftercare_link(n)


# Graph editor: arm/cancel connect mode for a round's AFTERCARE link — the click-to-connect twin of
# dragging its aftercare handle. The next node click picks the aftercare entry.
func _begin_connect_aftercare(round_id: String) -> void:
	if _connecting_from == round_id and _connecting_edge_idx == GraphView.AFTERCARE_EDGE_IDX:
		_connecting_from = ""
		_connecting_edge_idx = -1
		_graph.set_connect_mode(false)
		_show_status("Connect cancelled.", false)
	else:
		_connecting_from = round_id
		_connecting_edge_idx = GraphView.AFTERCARE_EDGE_IDX
		_graph.set_connect_mode(true)
		_show_status(
			"Aftercare: click the round, storyboard or silent fork it starts with (or press Cancel).",
			false
		)
	_side_renderer.show_graph_node_editor(round_id)


# Drops an armed click-to-connect (the Escape shortcut), restoring the source node's editor.
func _cancel_connect() -> void:
	var src: String = _connecting_from
	_connecting_from = ""
	_connecting_edge_idx = -1
	_graph.set_connect_mode(false)
	_show_status("Connect cancelled.", false)
	if src != "" and (_graph_model.get("nodes", {}) as Dictionary).has(src):
		_side_renderer.show_graph_node_editor(src)
	else:
		_deselect_node()


# Graph editor: clear a regular node's out-edge so it ends the run here.
func _disconnect_graph_node(node_id: String) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if not nodes.has(node_id):
		return
	_push_undo()
	(nodes[node_id] as Dictionary)["out"] = []
	_graph.select_graph_node(node_id)


# Graph editor: clear a single fork CHOICE's target (the choice still exists but ends the run
# when taken). Distinct from _remove_fork_edge, which deletes the choice entirely.
func _clear_fork_edge(fork_id: String, edge_idx: int) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if not nodes.has(fork_id):
		return
	var edges: Array = (nodes[fork_id] as Dictionary).get("out", [])
	if edge_idx >= 0 and edge_idx < edges.size():
		_push_undo()
		(edges[edge_idx] as Dictionary)["to"] = ""
	_graph.select_graph_node(fork_id)


# Graph editor: append a new unconnected choice (out-edge) to a fork — the author then wires its
# target. Mirrors the tree fork's "+ ADD PATH" default fields.
func _add_fork_edge(fork_id: String) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if not nodes.has(fork_id):
		return
	_push_undo()
	var edges: Array = (nodes[fork_id] as Dictionary).get("out", [])
	(
		edges
		. append(
			{
				"to": "",
				"name": JourneyData.default_fork_choice_name(edges.size()),
				"description": "",
				"image_path": "",
				"weight": 1,
				"threshold": 0,
				"required_item": "",
				"cost": 0,
			}
		)
	)
	(nodes[fork_id] as Dictionary)["out"] = edges
	_side_renderer.open_fork_choice(fork_id, edges.size() - 1)
	_graph.select_graph_node(fork_id)


# A fork choice's handle was clicked on the canvas: select the fork with that choice open in the side panel.
func _on_fork_choice_clicked(fork_id: String, edge_idx: int) -> void:
	_side_renderer.open_fork_choice(fork_id, edge_idx)
	_graph.select_graph_node(fork_id)


# Graph editor: delete a fork choice (out-edge) entirely. Keeps the conditional fallback index
# (default_path) in range after the removal. Re-renders.
func _remove_fork_edge(fork_id: String, edge_idx: int) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if not nodes.has(fork_id):
		return
	var node: Dictionary = nodes[fork_id]
	var edges: Array = node.get("out", [])
	if edge_idx < 0 or edge_idx >= edges.size():
		return
	_push_undo()
	edges.remove_at(edge_idx)
	var data: Dictionary = node.get("data", {})
	if int(data.get("default_path", 0)) >= edges.size():
		data["default_path"] = max(0, edges.size() - 1)
	# timeout_path may be -1 (random); only clamp a real index that now points past the end.
	if int(data.get("timeout_path", -1)) >= edges.size():
		data["timeout_path"] = -1
	_graph.select_graph_node(fork_id)


# ── Undo / redo (graph structure) ───────────────────────────────────────────
# Snapshot-based undo of the GRAPH STRUCTURE — node create / delete, edge wire / clear, fork-choice
# add / remove. Each entry is a deep copy of _graph_model (start + nodes) taken just before a
# structural mutation. In-field text edits (names, coins, …) are deliberately NOT snapshotted —
# they keep their own native LineEdit/TextEdit undo. Drag-reposition isn't covered yet.


# Deep snapshot of the graph model for the undo stack.
func _graph_snapshot() -> Dictionary:
	return {
		"start": str(_graph_model.get("start", "")),
		"nodes": (_graph_model.get("nodes", {}) as Dictionary).duplicate(true),
		"comments": (_graph_model.get("comments", []) as Array).duplicate(true),
		"groups": (_graph_model.get("groups", []) as Array).duplicate(true),
		# Which node is the default aftercare: deleting, cutting and pasting that node change it.
		"finish_node": _journey_finish_node,
	}


# Everything the author can change, as one value (BuilderWorkingState): the graph, from the same snapshot
# the undo stack already trusts, every _journey_* field, gathered by reflection so that a new one is never
# left out, the cover and the map backdrops. A copy: it stays as it is while the editing goes on.
func _capture_working_state() -> Dictionary:
	return BuilderWorkingState.capture(
		self, _graph_snapshot(), _cover_path, _dup_backdrops(_map_backdrops)
	)


# Everything the author can change, as one comparable string.
func _dirty_signature() -> String:
	return BuilderWorkingState.signature_of(_capture_working_state())


# This is now the state on disk — take it as the baseline the back button compares against.
func _mark_clean() -> void:
	_saved_state = _capture_working_state()
	_saved_signature = BuilderWorkingState.signature_of(_saved_state)
	_saved_node_hashes = {}
	var saved_nodes: Dictionary = (_saved_state["graph"] as Dictionary).get("nodes", {})
	for id: String in saved_nodes:
		_saved_node_hashes[id] = GraphView.node_content_hash(saved_nodes[id])
	_show_change_count(0)
	# Marks on the map are of the work that was unsaved until now.
	if _change_marks_on and _graph:
		_refresh_graph()


func _has_unsaved_changes() -> bool:
	# No baseline is only the moment before _ready has taken one.
	return _saved_signature != "" and _dirty_signature() != _saved_signature


# Records the current graph state so the next mutation can be undone. A fresh action invalidates the
# redo future; the stack is bounded so a long session can't grow it without limit.
func _push_undo() -> void:
	_undo_stack.append(_graph_snapshot())
	if _undo_stack.size() > UNDO_LIMIT:
		_undo_stack.pop_front()
	_redo_stack.clear()
	_forget_the_audit()  # structural change → the cached audit no longer matches


# Drops the cached audit, and the heatmap drawn from it: its percentages are of the journey as it was.
# The toggle goes off quietly (the caller's own _refresh_graph re-renders without the overlay).
func _forget_the_audit() -> void:
	_audit_result = {}
	if _traffic_btn and _traffic_btn.button_pressed:
		_traffic_btn.set_pressed_no_signal(false)
		if _graph:
			_graph.set_traffic({})


# Ctrl+Z — reverts to the structure captured by the last _push_undo().
func _undo() -> void:
	if _undo_stack.is_empty():
		return
	var snap: Dictionary = _undo_stack.pop_back()
	_redo_stack.append(_graph_snapshot())
	_restore_graph_snapshot(snap)
	# The step SPLIT INTO A SEQUEL left (_finish_split) puts the nodes back here only: the new journey
	# stays on disk, and the nodes' files are read from its folder until this journey is saved.
	var split_into: String = str(snap.get(SPLIT_UNDO_KEY, ""))
	if split_into != "":
		_show_status(
			(
				'Undo: the split nodes are back. "%s" stays on disk as a journey of its own; save this journey before you delete it, as the nodes\' files are read from it until then.'
				% split_into
			),
			false
		)
		return
	_show_status("Undo.", false)


# Ctrl+Y / Ctrl+Shift+Z — reapplies the most recently undone structure.
func _redo() -> void:
	if _redo_stack.is_empty():
		return
	_undo_stack.append(_graph_snapshot())
	_restore_graph_snapshot(_redo_stack.pop_back())
	_show_status("Redo.", false)


# Restores a snapshot IN PLACE (clear + repopulate with a fresh deep copy, so the entry left on the
# other stack stays independent) — the deferred set_graph + GraphView keep sharing the _graph_model
# reference (see GOTCHAS). Cancels any armed wire; re-selects the previously-selected node if it
# survived, else returns to the journey-info panel.
func _restore_graph_snapshot(snap: Dictionary) -> void:
	_connecting_from = ""
	_connecting_edge_idx = -1
	_graph.set_connect_mode(false)
	_graph_model.clear()
	_graph_model["start"] = str(snap.get("start", ""))
	_graph_model["nodes"] = (snap.get("nodes", {}) as Dictionary).duplicate(true)
	_graph_model["comments"] = (snap.get("comments", []) as Array).duplicate(true)
	_graph_model["groups"] = (snap.get("groups", []) as Array).duplicate(true)
	_journey_finish_node = str(snap.get("finish_node", _journey_finish_node))
	# Re-apply the selection, dropping any node the restore removed.
	var survivors: Array = []
	for id: String in _selected_graph_node_ids:
		if (_graph_model["nodes"] as Dictionary).has(id):
			survivors.append(id)
	if survivors.is_empty():
		_deselect_node()
	else:
		_graph.set_selection(survivors)
	# An undo that changes only the default aftercare changes no node: redraw so its 🏁 badge moves.
	_refresh_graph()


# ---------------------------------------------------------------------------
# Save
# ---------------------------------------------------------------------------


func _show_status(msg: String, is_error: bool) -> void:
	# A sign as well as the colour, unless the message brings its own.
	var signed: bool = msg.begins_with("✓") or msg.begins_with("✕") or msg.begins_with("⚠")
	_status_lbl.text = msg if signed else ("✕ " if is_error else "✓ ") + msg
	_status_lbl.add_theme_color_override(
		"font_color", UITheme.ERROR_SOFT if is_error else UITheme.SUCCESS
	)
	_status_lbl.visible = true


# SAVE JOURNEY and Ctrl+S. With changes since the last save, the author sees them first and confirms
# (_show_changes_before_a_save); with none, the save runs straight away, as it always did.
func _on_save_pressed() -> void:
	_commit_focused_field()
	var changes: Dictionary = _changes_now()
	_show_change_count(int(changes["count"]))
	if JourneyChanges.is_none(changes):
		_save_now()
		return
	# The save's checks first: a journey that fails them gets its list of issues, as before, and is not
	# also asked to confirm changes it can't save yet. (The save runs them again; they are cheap. Its third
	# check probes every video, and is left to the save.)
	_status_lbl.visible = false  # an earlier message is not about this save
	_drop_badge_caches()
	if not _validate_presave():
		return
	if not _check_animated_images():
		return
	_show_changes_before_a_save(changes)


# What a save is about to write, with SAVE and CANCEL. Clicking a node's row goes to the node instead,
# which is a way of cancelling.
func _show_changes_before_a_save(changes: Dictionary) -> void:
	var viewport_size: Vector2 = get_viewport_rect().size
	var parts: Dictionary = UITheme.build_centered_modal(
		"SAVE THESE CHANGES?",
		UITheme.CYAN,
		Vector2i(mini(820, int(viewport_size.x * 0.9)), mini(760, int(viewport_size.y * 0.88)))
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]

	if _original_journey_folder == "":
		var never_saved: Label = Label.new()
		never_saved.text = "This journey has not been saved yet, so everything in it is new."
		UITheme.style_label(never_saved, UITheme.DARK_TEXT, 11, false)
		vbox.add_child(never_saved)
	vbox.add_child(_changes_list(changes, _go_to_node_from.bind(modal)))
	var scores_line: Label = _line_about_scores("Saving")
	if scores_line != null:
		vbox.add_child(scores_line)

	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", 12)
	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	cancel_btn.custom_minimum_size = Vector2(120, 0)
	UITheme.style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(modal.queue_free)
	button_row.add_child(cancel_btn)
	var save_btn: Button = Button.new()
	save_btn.text = "SAVE"
	save_btn.custom_minimum_size = Vector2(160, 0)
	UITheme.style_button(save_btn, UITheme.CYAN)
	save_btn.pressed.connect(_save_after_the_list.bind(modal))
	button_row.add_child(save_btn)
	vbox.add_child(button_row)

	add_child(modal)
	save_btn.grab_focus()  # the answer Enter gives


func _save_after_the_list(list_modal: Control) -> void:
	list_modal.queue_free()
	_save_now()


# 🔍 / Ctrl+F: the search list of everything on the canvas (NodeSearch), under the 🔍 button. A few letters
# and Enter go to the first match.
func _open_find() -> void:
	if _graph == null or _find_btn == null:
		return
	CatalogPicker.open(
		_find_btn,
		NodeSearch.groups_of(_graph_model, _journey_minigames),
		_go_to_find_result,
		"Find a node, note or group…",
		"The canvas is empty."
	)


# A 🔍 FIND result was picked: select it on its own and bring it to the middle of the view.
func _go_to_find_result(id: Variant) -> void:
	var target: Dictionary = NodeSearch.target_of(str(id))
	match str(target.get("kind", "")):
		"node":
			var node_id: String = str(target["key"])
			if not (_graph_model.get("nodes", {}) as Dictionary).has(node_id):
				return
			_graph.select_graph_node(node_id)
			_graph.center_on(node_id)
		"note":
			_graph.focus_note(int(target["key"]))
		"group":
			_graph.focus_frame(int(target["key"]))


# A change list's row was clicked in `list_modal`: the list closes and the map goes to that node.
func _go_to_node_from(node_id: String, list_modal: Control) -> void:
	if not (_graph_model.get("nodes", {}) as Dictionary).has(node_id):
		return
	list_modal.queue_free()
	if _graph:
		_graph.select_graph_node(node_id)
		_graph.center_on(node_id)


# What a save does to the author's own play of this journey, said where a save is confirmed: `doing` is
# what does it ("Saving", "SAVE & LEAVE"). None for a journey never saved, which has no run or scores yet.
func _line_about_scores(doing: String) -> Label:
	if _original_journey_folder == "":
		return null
	var line: Label = Label.new()
	line.text = "%s clears your saved run and scores for this journey." % doing
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size = Vector2(120, 0)  # a wrapping Label needs a width, or grows very tall
	UITheme.style_label(line, UITheme.AMBER, 12, false)
	return line


# The save itself, with nothing more asked: after the change list was confirmed, from SAVE & LEAVE (whose
# prompt showed the list), or when nothing changed.
func _save_now() -> void:
	# Top-level orchestrator. Each phase is a named helper returning a clear
	# success/failure signal so the flow reads as a sequence of steps rather
	# than 250 lines of nested branches. Helpers that fail are responsible for
	# their own user-facing error modal and any staging cleanup.
	if _save_btn.disabled:
		return  # a save is already running: a second one would wipe the folder the first is writing
	_commit_focused_field()
	_save_btn.disabled = true
	_reset_save_state()
	# The save re-points media paths into the journey's pool, so the badges' disk answers are stale
	# on both sides of it. Dropped after a failed save too: it may have stopped part way.
	_drop_badge_caches()
	var saved: bool = await _do_save()
	_drop_badge_caches()
	if not saved:
		_save_btn.disabled = false


# Drops focus from whatever side-panel field holds it so its pending edit commits before the
# save reads the round data. Clicking Save straight from a field would otherwise write the
# value the field had when it was last committed, not what's on screen.
func _commit_focused_field() -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused != null:
		focused.release_focus()


# "Save & Test from here" entry point. Runs the exact same save pipeline as a
# normal save (so the preview plays the real, transcoded on-disk journey), then
# — instead of returning to the catalogue — launches GameLoop in test mode at
# the selected node, identified by its stable node_id. We backfill ids across the
# tree first (so a never-saved item still has one), capture the selected node's,
# persist it in the save, and seek to it after reload (see _launch_test_play).
# `_arr` (the node's containing array) is no longer needed to locate it.
# _reset_save_state clears the pending location, so it's set *after* the reset.
func _save_and_test_from(item: Dictionary, _arr: Array) -> void:
	var node_id: String = str(item.get("node_id", ""))
	if node_id == "":
		_show_status("Test play: couldn't identify that node.", true)
		return
	_save_btn.disabled = true
	_reset_save_state()
	_pending_test_location = {"node_id": node_id}
	_drop_badge_caches()  # same reason as in _on_save_pressed
	var saved: bool = await _do_save()
	_drop_badge_caches()
	if not saved:
		_save_btn.disabled = false
		_pending_test_location = {}


# ▶ TEST AS CONTINUED (CONTINUES FROM): saves, then test-plays this journey as a run continued from the
# earlier journey's `ending`, from the node STARTS FROM names for it, or every other ending's for an
# ending with no row and for "" (any other ending); START when none. Unlike TEST FROM HERE the counters
# take their starting values, as in a real continued run; the test seeds stand in for what a finished run
# would carry over.
func _save_and_test_as_continued(ending: String) -> void:
	var start: String = JourneySequel.start_node_for_run(
		_journey_sequel_link, {"reached_node": ending}, _graph_model.get("nodes", {})
	)
	_save_btn.disabled = true
	_reset_save_state()
	_pending_test_location = {"node_id": start, "as_a_run": true}
	_drop_badge_caches()  # same reason as in _on_save_pressed
	var saved: bool = await _do_save()
	_drop_badge_caches()
	if not saved:
		_save_btn.disabled = false
		_pending_test_location = {}


# The earlier journey's endings, [{id, title, open_choice}], read from `earlier` (one of the sequel
# candidates) the first time they are asked for; [] for no journey or one that can't be read.
func _sequel_endings_of(earlier: Dictionary) -> Array:
	var folder: String = str(earlier.get("folder", ""))
	if folder == "":
		return []
	if folder != _sequel_endings_folder:
		var journey: Dictionary = JourneyScanner.parse_graph(
			folder, str(earlier.get("folder_name", ""))
		)
		_sequel_endings = JourneySequel.endings_of(journey) if not journey.is_empty() else []
		_sequel_endings_folder = folder
	return _sequel_endings


# Parses the just-saved journey into the runtime GRAPH, starts it in GameState, and
# hands off to GameLoop in test mode. Called from _do_save after the staging swap, so
# the on-disk journey is final and complete.
#
# Test "from here": _save_and_test_from stashed the selected node's stable id in
# _pending_test_location. Now that the journey is on disk with persistent NodeIds,
# parse_graph keys the runtime graph by those ids, so we seek straight to it.
func _launch_test_play(paths: Dictionary) -> void:
	var seek_node: String = str(_pending_test_location.get("node_id", ""))
	var as_a_run: bool = bool(_pending_test_location.get("as_a_run", false))
	_pending_test_location = {}

	var folder_name: String = (paths["final_abs_dir"] as String).get_file()
	var journey_path: String = SettingsService.get_journeys_dir() + "/" + folder_name
	var journey: Dictionary = JourneyScanner.parse_graph(journey_path, folder_name)
	if journey.is_empty():
		_show_status("Test play failed: could not read the saved journey.", true)
		_save_btn.disabled = false
		return

	_start_test_play(journey, seek_node, as_a_run)


# Starts `journey` in GameState, seeks to `seek_node`, and hands off to GameLoop in test mode. `as_a_run`
# begins there as a real continued run does (▶ TEST AS CONTINUED): counters at their starting values, and
# the test seeds given as what a finished run carries over (JourneySequel.carried_start: only the kinds
# CARRIES OVER ticks, the score as a bonus), rather than jumping in with raw counters and raw seeds
# (TEST FROM HERE).
func _start_test_play(journey: Dictionary, seek_node: String, as_a_run: bool = false) -> void:
	GameState.StartJourney(journey)
	# Seek the walker to the selected node (no-op fallback to the start if its id
	# isn't in the graph). The DAG lets us jump without replaying fork decisions.
	if seek_node != "" and as_a_run:
		GameState.BeginAtNode(seek_node)
	elif seek_node != "":
		GameState.SeekToNode(seek_node)

	# Handshake metas read (and cleared) by GameLoop._ready. The return journey is the
	# combined dict the builder reloads when the test exits — it still carries the nested
	# catalogue model for legacy journeys, which _load_graph migrates on reload.
	GameState.set_meta("_test_mode", true)
	GameState.set_meta("_test_return_journey", journey)
	GameState.set_meta(
		ForkResolver.TEST_FORKS_TO_PICK_AT_META, BuilderSidePanel.forks_picked_at_in_tests.keys()
	)
	if as_a_run:
		var seeded_run: Dictionary = JourneySequel.finished_run_from_seeds(
			_test_seed_score,
			_test_seed_coins,
			_test_seed_flags,
			_test_seed_items,
			_test_seed_counters
		)
		GameState.set_meta(
			"_carried_start",
			JourneySequel.carried_start(seeded_run, journey.get("sequel_link", {}), journey)
		)
	GameState.set_meta("_test_seed_score", 0 if as_a_run else _test_seed_score)
	GameState.set_meta("_test_seed_coins", 0 if as_a_run else _test_seed_coins)
	GameState.set_meta("_test_seed_flags", [] if as_a_run else _test_seed_flags)
	GameState.set_meta("_test_seed_items", [] if as_a_run else _test_seed_items)
	GameState.set_meta("_test_seed_counters", {} if as_a_run else _test_seed_counters)
	view_before_the_test = _graph.view_state()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Returns true on a fully successful save (which transitions the user away
# from the editor), false on any failure or cancellation. Each helper that
# returns false has already shown the user a specific error modal. Staging-
# folder cleanup is centralised here so the per-phase code stays focused on
# its own responsibility.
# `stay_in_the_builder` (SPLIT INTO A SEQUEL) skips the way back to the catalogue. The paths the builder
# holds are then of files the save replaced (each save names its pooled files anew), so the caller puts the
# journey as saved back on screen (_reload_the_saved_journey).
func _do_save(stay_in_the_builder: bool = false) -> bool:
	# Kept first: the save rebuilds the journey's whole folder, and one that stops half-way must not take
	# the work with it. The draft goes only once the save is on disk (below).
	_keep_draft_if_changed()
	if not _validate_presave():
		return false
	if not _check_animated_images():
		return false
	if not _build_transcode_plan():
		return false

	var paths: Dictionary = _setup_save_folders()
	var modal: Control = _create_save_progress_modal_if_needed()

	# A journey with no id is given one while its nodes are saved. A save that then fails gives it back:
	# left on, it would be a difference from the saved journey that the author never made, and that the
	# change list does not show.
	var journey_id_before: String = _journey_id
	var data: Dictionary = await _save_graph_nodes(paths, modal)
	if modal:
		modal.queue_free()

	# Any failure past this point (including an empty data return from
	# _save_all_items) requires wiping the staging folder. Each helper
	# already showed its own error modal; we just handle the disk cleanup.
	if data.is_empty():
		JourneyData.delete_dir_recursive(paths["abs_dir"])
		_journey_id = journey_id_before
		return false

	if not _write_journey_json(paths, data):
		JourneyData.delete_dir_recursive(paths["abs_dir"])
		_journey_id = journey_id_before
		return false

	if not _swap_staging_into_place(paths):
		# The journey is not in its folder, so this is not a save: the draft stays, and the author is told
		# where the new copy is rather than "Journey saved!".
		_show_the_save_did_not_land(paths)
		_journey_id = journey_id_before
		return false
	_invalidate_existing_run_saves(paths)
	_remove_draft_after_a_save()
	# The work on screen is the journey on disk now. Taken here, not only on the way back to the catalogue,
	# so a test play that follows (or fails to start) does not see saved work as unsaved and draft it.
	_mark_clean()
	# The journey is now in the folder this save wrote, under its name as saved: a later save in this
	# session (after a test play that could not start) continues from there.
	_original_journey_folder = (
		SettingsService.get_journeys_dir() + "/" + (paths["final_abs_dir"] as String).get_file()
	)
	_name_when_opened = _journey_name.strip_edges()
	if not _pending_test_location.is_empty():
		_launch_test_play(paths)
	elif not stay_in_the_builder:
		_finalize_save_success()
	return true


# A plain confirm modal (OK / Cancel), built dynamically like the other builder dialogs.
func _show_builder_confirm(title: String, body: String, ok_text: String, on_ok: Callable) -> void:
	var parts: Dictionary = UITheme.build_centered_modal(title, UITheme.CYAN, Vector2i(560, 280))
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	var lbl: Label = Label.new()
	lbl.text = body
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(lbl, UITheme.WHITE_SOFT, 13, false)
	vbox.add_child(lbl)
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)
	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	cancel_btn.custom_minimum_size = Vector2(140, 0)
	UITheme.style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(func() -> void: modal.queue_free())
	row.add_child(cancel_btn)
	var ok_btn: Button = Button.new()
	ok_btn.text = ok_text
	ok_btn.custom_minimum_size = Vector2(180, 0)
	UITheme.style_button(ok_btn, UITheme.CYAN)
	ok_btn.pressed.connect(
		func() -> void:
			modal.queue_free()
			on_ok.call()
	)
	row.add_child(ok_btn)
	add_child(modal)


# The confirm dialog's text-entry sibling: same shape, with a field whose contents go to `on_ok`. An
# empty entry is treated as a cancel, so nothing downstream has to defend against a blank name.
# `initial_text` starts the field filled, for a name the author will usually keep.
#
# A Control modal rather than a Window — the canvas stands its panning down for a focused LineEdit in
# this viewport (GraphView._text_focused), which a separate window would not report.
func _show_builder_prompt(
	title: String,
	body: String,
	placeholder: String,
	ok_text: String,
	on_ok: Callable,
	initial_text: String = ""
) -> void:
	var parts: Dictionary = UITheme.build_centered_modal(title, UITheme.CYAN, Vector2i(560, 300))
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]

	var lbl: Label = Label.new()
	lbl.text = body
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(lbl, UITheme.WHITE_SOFT, 13, false)
	vbox.add_child(lbl)

	var edit: LineEdit = LineEdit.new()
	edit.placeholder_text = placeholder
	edit.text = initial_text
	UITheme.style_line_edit(edit)
	vbox.add_child(edit)

	var submit: Callable = func() -> void:
		var value: String = edit.text.strip_edges()
		modal.queue_free()
		if value != "":
			on_ok.call(value)
	edit.text_submitted.connect(func(_v: String) -> void: submit.call())

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)
	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	cancel_btn.custom_minimum_size = Vector2(140, 0)
	UITheme.style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(func() -> void: modal.queue_free())
	row.add_child(cancel_btn)
	var ok_btn: Button = Button.new()
	ok_btn.text = ok_text
	ok_btn.custom_minimum_size = Vector2(180, 0)
	UITheme.style_button(ok_btn, UITheme.CYAN)
	ok_btn.pressed.connect(submit)
	row.add_child(ok_btn)
	add_child(modal)
	# Ready to type the moment it opens. Deferred: a control can only take focus once it is in the tree,
	# and a prompt opened from a dropdown item would otherwise lose it to the dropdown as its popup
	# closes, leaving the author to click into the field first.
	edit.grab_focus.call_deferred()


# The mini-game library as saved: each game's pictures stored in this save's folder and its paths made
# journey-relative. A picture is stored still (an animated one keeps its first frame), and one used by several
# games, or already stored as the journey's cover, is kept once.
func _store_minigame_images_for_save(library: Array, paths: Dictionary, modal: Control) -> Array:
	var stored: Dictionary = {}  # the creator's file → its journey-relative path
	for raw: Variant in library:
		if not (raw is Dictionary):
			continue
		var definition: Dictionary = raw
		var pictures: Array[String] = MiniGameLibrary.image_paths(definition)
		for number: int in pictures.size():
			var source: String = pictures[number]
			if stored.has(source):
				continue
			stored[source] = await _store_journey_image(
				source,
				paths["abs_dir"],
				paths["abs_media_dir"],
				"game_%s_%d" % [str(definition.get("id", "")), number],
				paths["copied_images"],
				GAME_IMAGE_CAP,
				modal,
				true
			)
	return MiniGameLibrary.library_with_image_paths(
		library, func(path: String) -> String: return str(stored.get(path, ""))
	)


# The journey's style as saved: its typeface, its panel picture and its own sounds stored in this save's folder,
# and their paths made journey-relative. The picture is stored still and no larger than STYLE_PICTURE_CAP.
func _store_style_files_for_save(
	style: Dictionary, paths: Dictionary, modal: Control
) -> Dictionary:
	var normal: Dictionary = JourneyStyle.normalize(style)
	var picture: String = str(
		(normal.get(JourneyStyle.PICTURE_KEY, {}) as Dictionary).get("path", "")
	)
	var stored: Dictionary = {}  # the creator's file → its journey-relative path
	for source: String in JourneyStyle.file_paths(normal):
		if source == picture:
			stored[source] = await _store_journey_image(
				source,
				paths["abs_dir"],
				paths["abs_media_dir"],
				"style_picture",
				paths["copied_images"],
				STYLE_PICTURE_CAP,
				modal,
				true
			)
		else:
			stored[source] = _pool_small_file(source, paths["abs_dir"])
	return JourneyStyle.with_file_paths(
		normal, func(path: String) -> String: return str(stored.get(path, ""))
	)


# A style's file that has moved or gone since it was picked, or is of a kind the app can't use. Blocks the save,
# as a game's missing picture does: storing nothing would quietly drop what the creator chose.
func _collect_style_file_issues(issues: Array, style: Dictionary) -> void:
	var normal: Dictionary = JourneyStyle.normalize(style)
	var problems: Array[Dictionary] = style_file_problems(normal, _save_source_exists)
	problems.append_array(_own_sounds_that_run_too_long(normal))
	for problem: Dictionary in problems:
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": "Journey style",
					"detail": problem["detail"],
					"hint":
					"Pick the file again in JOURNEY INFO → JOURNEY STYLE → EDIT STYLE, or remove it.",
				}
			)
		)


# The style's own sounds that run longer than a sound may, as [{detail}]. They would be left out in play, so the
# creator is told before the save rather than finding the app's sound where theirs should be.
func _own_sounds_that_run_too_long(style: Dictionary) -> Array[Dictionary]:
	var too_long: Array[Dictionary] = []
	var own_sounds: Dictionary = style.get(JourneyStyle.OWN_SOUNDS_KEY, {})
	for slot: String in own_sounds:
		var recording: AudioStream = StyleFiles.sound(str(own_sounds[slot]))
		if recording != null and recording.get_length() > JourneyStyle.LONGEST_OWN_SOUND_SECS:
			(
				too_long
				. append(
					{
						"detail":
						(
							"The %s sound runs %.1f seconds; a sound may run %d at most."
							% [
								JourneyStyle.SOUND_SLOT_NAMES[slot],
								recording.get_length(),
								int(JourneyStyle.LONGEST_OWN_SOUND_SECS),
							]
						)
					}
				)
			)
	return too_long


# What is wrong with the files `style` names, as [{detail}]: one that `exists` says is gone, a typeface that
# isn't a TTF or OTF, or a sound that isn't a WAV, OGG or MP3.
static func style_file_problems(style: Dictionary, exists: Callable) -> Array[Dictionary]:
	var problems: Array[Dictionary] = []
	var font: String = str(style.get(JourneyStyle.FONT_KEY, ""))
	if font != "" and not font.get_extension().to_lower() in JourneyStyle.FONT_EXTENSIONS:
		problems.append({"detail": "The typeface must be a TTF or OTF file: %s" % font})
	var own_sounds: Dictionary = style.get(JourneyStyle.OWN_SOUNDS_KEY, {})
	for slot: String in own_sounds:
		var sound: String = str(own_sounds[slot])
		if not sound.get_extension().to_lower() in JourneyStyle.SOUND_EXTENSIONS:
			problems.append(
				{
					"detail":
					(
						"The %s sound must be a WAV, OGG or MP3 file: %s"
						% [JourneyStyle.SOUND_SLOT_NAMES[slot], sound]
					)
				}
			)
	for path: String in JourneyStyle.file_paths(style):
		if not bool(exists.call(path)):
			problems.append({"detail": "A file no longer exists at: %s" % path})
	return problems


# A game's picture whose file has moved or gone since it was picked. Blocks the save, as a missing item image
# does: storing nothing would quietly put a built-in shape where the creator meant a picture.
func _collect_minigame_image_issues(issues: Array, library: Array) -> void:
	for raw: Variant in library:
		if not (raw is Dictionary):
			continue
		var definition: Dictionary = raw
		var game_name: String = str(definition.get("name", "")).strip_edges()
		for picture: String in MiniGameLibrary.image_paths(definition):
			if _save_source_exists(picture):
				continue
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item": 'Mini-game "%s"' % (game_name if game_name != "" else "(unnamed)"),
						"detail": "A picture no longer exists at: %s" % picture,
						"hint": "Pick the picture again in the game's editor, or remove it.",
					}
				)
			)


# The still pictures already in this journey that a game could use, as [{label, path}]: the cover, each cast
# portrait and each setting's backdrop. Animated ones are left out, because a game shows only stills.
func journey_images_for_games() -> Array:
	var images: Array = []
	if _cover_path != "":
		images.append({"label": "The cover", "path": _cover_path})
	for raw: Variant in _journey_characters:
		if not (raw is Dictionary):
			continue
		var character_name: String = str((raw as Dictionary).get("name", "")).strip_edges()
		for portrait: Variant in (raw as Dictionary).get("portraits", []):
			if portrait is Dictionary:
				var portrait_name: String = (
					str((portrait as Dictionary).get("name", "")).strip_edges()
				)
				(
					images
					. append(
						{
							"label": ("%s — %s" % [character_name, portrait_name]).strip_edges(),
							"path": str((portrait as Dictionary).get("path", "")),
						}
					)
				)
	for raw: Variant in _journey_settings:
		if not (raw is Dictionary):
			continue
		var setting_name: String = str((raw as Dictionary).get("name", "")).strip_edges()
		var backdrops: Array = (raw as Dictionary).get("backgrounds", [])
		for number: int in backdrops.size():
			if backdrops[number] is Dictionary:
				var label: String = setting_name if setting_name != "" else "A setting"
				if backdrops.size() > 1:
					label += " (%d)" % (number + 1)
				images.append(
					{"label": label, "path": str((backdrops[number] as Dictionary).get("path", ""))}
				)
	return images.filter(
		func(image: Dictionary) -> bool:
			return str(image["path"]).get_extension().to_lower() in GAME_IMAGE_EXTENSIONS
	)


# Custom items as saved: each icon (and an override's scripts) pooled into `abs_dir`, so the Items
# block carries relative pooled paths rather than the author's source paths.
func _pool_items_for_save(items: Array, abs_dir: String) -> Array:
	var out: Array = []
	for it: Variant in items:
		if not (it is Dictionary):
			continue
		var saved_item: Dictionary = (it as Dictionary).duplicate(true)
		var img_src: String = str(saved_item.get("image", ""))
		if img_src != "":
			saved_item["image"] = _pool_small_file(img_src, abs_dir)
		# The sound an item makes when used travels with the journey like its icon. Left as the author's
		# own path, it played on the author's computer and nowhere else.
		var sound_src: String = str(saved_item.get("sound", ""))
		if sound_src != "":
			saved_item["sound"] = _pool_small_file(sound_src, abs_dir)
		if str(saved_item.get("category", "")) == "override":
			saved_item["scripts"] = _pool_override_scripts(saved_item.get("scripts", {}), abs_dir)
		out.append(saved_item)
	return out


# Clears all in-flight save state so a previous failed save can't bleed into
# this one (stale _save_aborted flag, leftover error stash, round counter
# from a partial walk).
func _reset_save_state() -> void:
	_status_lbl.visible = false
	_transcode_cancel = false
	_save_aborted = false
	_save_abort_error = {}
	_anim_truncated.clear()
	_round_folder_counter = 0
	_invalidated_save_count = 0
	_pending_test_location = {}


# Runs the whole-tree presave validation pass. Returns false (and shows the multi-issue modal) when
# anything genuinely PREVENTS saving.
#
# An issue marked `warn_only` does not: it describes a journey that saves and plays, just not as tidily
# as it might — a setting nobody uses, a background whose source has moved. Refusing the save over
# those would punish an author for housekeeping they may be part-way through, so they are carried to
# the save-success message instead and named there.
func _validate_presave() -> bool:
	var blocking: Array = []
	_pending_save_warnings = []
	for issue: Dictionary in _collect_presave_issues():
		if bool(issue.get("warn_only", false)):
			_pending_save_warnings.append(issue)
		else:
			blocking.append(issue)
	if blocking.is_empty():
		return true
	var headline: String = (
		"Found %d issue%s that prevent saving. Fix the items below and try again."
		% [
			blocking.size(),
			"s" if blocking.size() != 1 else "",
		]
	)
	_show_save_error_modal("CANNOT SAVE JOURNEY", headline, blocking)
	return false


# The _transcode_plan key for a (source, segments) combo. An uncut source keeps the bare
# source path (legacy shape); a segment list gets its own entry so the same source can be
# cut differently — or not at all — by different rounds. Shares JourneyData's identity
# spelling so the key and the pooled fingerprint always agree on what "the same cut" means.
func _transcode_plan_key(src: String, segments: Array) -> String:
	var id: String = JourneyData.segments_identity(segments)
	return src if id == "" else "%s|%s" % [src, id]


# Populates _transcode_plan by probing every (video source, pending trim) combo
# in the graph. A combo is planned for encoding when its codec isn't H.264, its
# pixel format is undecodable (10-bit, 4:2:2, …) — or it carries a TRIM, which
# always re-encodes for a frame-accurate cut (a keyframe-snapped copy could land
# seconds off and silently desync the rebased funscript). Trims are baked even
# with auto-transcode OFF, so ffmpeg is required whenever any trim is pending.
# Returns false — with an actionable modal — when ffmpeg is needed but can't run.
# Blocks the save when the journey uses animated images but ffmpeg can't run.
#
# Deliberately separate from _build_transcode_plan's gate, which can't cover this: that one returns
# early when the journey has no video at all (a storyboard-only journey can still use a GIF), and
# again when Auto-Transcode is off. Baking a GIF is NOT optional the way transcoding a video is —
# Godot has no GIF decoder, so an unbaked GIF is simply an invisible image. There's no soft
# fallback either: extracting even its first frame needs ffmpeg.
func _check_animated_images() -> bool:
	var sources: Array = JourneyData.graph_animated_image_sources(
		_graph_model, MediaPoolService.ANIMATED_EXTENSIONS
	)
	if _cover_path != "" and MediaPoolService.is_animated_source(_cover_path):
		sources.append(_cover_path)
	# Character portraits are journey-level (not in the graph), so scan them here too — an animated
	# portrait needs the same bake as any other animated image.
	for c: Variant in _journey_characters:
		if c is Dictionary:
			for por: Variant in (c as Dictionary).get("portraits", []):
				var p: String = str((por as Dictionary).get("path", ""))
				if p != "" and MediaPoolService.is_animated_source(p):
					sources.append(p)
	# A node's own backdrop override, which the graph scan does not see — it looks for the fields a
	# round or storyboard uses, and these three carry theirs under different circumstances.
	for id: String in _graph_model.get("nodes", {}) as Dictionary:
		var node: Dictionary = (_graph_model["nodes"] as Dictionary)[id]
		if str(node.get("type", "")) not in ["shop", "fork", "checkpoint", "minigame"]:
			continue
		var own: String = str((node.get("data", {}) as Dictionary).get("image", ""))
		if own != "" and MediaPoolService.is_animated_source(own):
			sources.append(own)

	# A setting's backgrounds are journey-level too, and an animated one needs the same bake.
	for c: Variant in _journey_settings:
		if c is Dictionary:
			for bg: Variant in (c as Dictionary).get("backgrounds", []):
				var bg_path: String = str((bg as Dictionary).get("path", ""))
				if bg_path != "" and MediaPoolService.is_animated_source(bg_path):
					sources.append(bg_path)
	if sources.is_empty() or MediaPoolService.is_available():
		return true

	var names: PackedStringArray = []
	for s: String in sources:
		names.append((s as String).get_file())
	_show_save_error_single(
		"CANNOT SAVE JOURNEY",
		CAUSE_FFMPEG_MISSING,
		"Journey",
		(
			"This journey uses animated images (%s), but ffmpeg / ffprobe could not be run. Animated images must be converted before the game can show them — unlike video transcoding, this can't be skipped."
			% ", ".join(names)
		),
		"Set a custom ffmpeg location in Options → Transcoding (a folder containing ffmpeg and ffprobe), or install ffmpeg on your PATH. Alternatively, replace the animated images with still ones (PNG / JPG / WebP)."
	)
	return false


func _build_transcode_plan() -> bool:
	_transcode_plan = {}
	if not JourneyData.graph_has_any_video(_graph_model):
		return true

	# Every round's (source, segments) combo; identical combos plan (and pool) once.
	var combos: Dictionary = {}  # plan key → {src, segments}
	var any_cut: bool = false
	for nid: String in _graph_model.get("nodes", {}):
		var node: Dictionary = _graph_model["nodes"][nid]
		if str(node.get("type", "")) != "round":
			continue
		var data: Dictionary = node.get("data", {})
		var src: String = str(data.get("video_path", ""))
		if src != "":
			# A multi-segment round bakes outside this plan (see _pool_video_into) because it
			# always re-encodes; it still needs to flip any_cut so the ffmpeg gate below fires
			# even with Auto-Transcode off. A single segment is a plain trim and plans normally.
			var segs: Array = JourneyData.normalize_segments(data)
			any_cut = any_cut or not segs.is_empty()
			if segs.size() <= 1:
				combos[_transcode_plan_key(src, segs)] = {"src": src, "segments": segs}
		# Pool round: each encounter entry's video is its own source (never cut).
		for pe: Variant in data.get("pool_entries", []):
			var pv: String = str((pe as Dictionary).get("video_path", ""))
			if pv != "":
				combos[_transcode_plan_key(pv, [])] = {"src": pv, "segments": []}

	# Auto-transcode disabled: copy videos verbatim and require nothing of
	# ffmpeg (the escape hatch for setups where ffmpeg can't run, e.g. some
	# Wine) — UNLESS a cut is pending, which can only ship as a re-encode.
	if not SettingsService.get_auto_transcode() and not any_cut:
		return true

	# Honest fallback: without ffprobe/ffmpeg we can neither verify, convert,
	# nor cut videos. Stop with guidance rather than silently copy and hope.
	if not MediaPoolService.is_available():
		_show_save_error_single(
			"CANNOT SAVE JOURNEY",
			CAUSE_FFMPEG_MISSING,
			"Journey",
			"ffmpeg / ffprobe could not be run, so videos can't be verified, converted, or trimmed.",
			"Set a custom ffmpeg location in Options → Transcoding (a folder containing ffmpeg and ffprobe), or install ffmpeg on your PATH. If your videos are already H.264 and untrimmed, you can instead turn off Auto-Transcode in Options → Transcoding to use them as-is. (Under Wine, the bundled Windows ffmpeg may not launch — a system ffmpeg path usually fixes this.)"
		)
		return false

	var auto_transcode: bool = SettingsService.get_auto_transcode()
	_kept_wide_codec = false
	# Families whose own encoder is missing from this ffmpeg, so their trims fall back to H.264.
	# Collected as a set: one note per family is useful, one per file is noise.
	var fallback_families: Dictionary = {}
	var src_info: Dictionary = {}  # src → {codec, pix_fmt}; probed once per source
	var src_duration: Dictionary = {}  # src → full duration (s); probed once
	for key: String in combos:
		var combo: Dictionary = combos[key]
		var src: String = str(combo["src"])
		var segs: Array = combo["segments"]
		var is_trim: bool = not segs.is_empty()
		if not auto_transcode and not is_trim:
			continue  # transcode off: only pending cuts are baked

		if not src_info.has(src):
			src_info[src] = MediaPoolService.probe_stream_info(src)
		var info: Dictionary = src_info[src]
		var reason: String = MediaPoolService.classify_transcode(
			str(info["codec"]), str(info["pix_fmt"]), is_trim, src.get_extension()
		)
		if reason == "":
			# Kept exactly as it is. If it isn't H.264, this journey now needs a build whose decoder
			# can play it — which is what raises its MinVersion floor when journey.json is stamped.
			if not (str(info["codec"]) in MediaPoolService.H264_NAMES):
				_kept_wide_codec = true
			continue

		if not src_duration.has(src):
			src_duration[src] = MediaPoolService.probe_duration_seconds(src)
		var duration: float = float(src_duration[src])
		if is_trim:
			# Progress-bar duration = the baked length (only single-segment combos reach here;
			# multi-segment rounds bake through _pool_video_into with their own progress).
			duration = JourneyData.segments_total_ms(segs, roundi(duration * 1000.0)) / 1000.0
		# A trim re-encodes back to the source codec family. Where this ffmpeg has no encoder for that
		# family the encode falls back to H.264, which changes how the journey distributes — so say so,
		# at plan time rather than after the author has already waited out the encode.
		var profile: Dictionary = MediaPoolService.video_encode_profile(str(info["codec"]))
		if str(profile["fell_back_from"]) != "":
			fallback_families[str(profile["fell_back_from"])] = true
		# `target` is the codec family the encode will actually produce. Stored rather than
		# recomputed at display time, so the progress label and the failure message can never
		# disagree with what ffmpeg was actually told to do.
		_transcode_plan[key] = {
			"codec": reason,
			"duration": duration,
			"segments": segs,
			"target": str(profile["family"]),
		}

	# An empty encoder list means the probe itself failed, which is a different problem with a
	# different fix than an ffmpeg that simply lacks the encoder — so the two are never reported
	# with the same sentence.
	var probe_failed: bool = MediaPoolService.available_encoders().is_empty()
	for family: String in fallback_families:
		var detail: String = (
			"no %s encoder in this ffmpeg — those rounds were re-encoded as H.264"
			% family.to_upper()
		)
		if probe_failed:
			detail = (
				"couldn't ask ffmpeg what it can encode, so %s rounds fell back to H.264 — check Options → Transcoding"
				% family.to_upper()
			)
		_pending_save_warnings.append({"item": family.to_upper(), "detail": detail})
	return true


# Computes both staging and final folder paths, creates the staging tree
# (wiping any leftover from a previous interrupted save), and pre-copies the
# cover image so the loop has its dedup entry primed.
#
# Returns a Dictionary holding everything downstream phases need:
#   {
#     journey_name:        String  - sanitized + edge-stripped journey name
#     staging_journey_dir: String  - user://... path for journey.json writes
#     abs_dir:             String  - OS-absolute staging root (for file ops)
#     abs_media_dir:       String  - OS-absolute media/ subfolder
#     final_abs_dir:       String  - OS-absolute final target for the swap
#     copied_images:       Dict    - dedup map shared with _save_all_items
#   }
# The journeys-folder name this journey saves to. A journey saves back to the folder it was opened
# from, whatever that folder is called: an imported copy's is "… copy", and a name may map to another
# journey's folder. Only a rename moves it, to a folder named after the new name, where the presave check
# stops it replacing another journey.
func _save_folder_name() -> String:
	var name: String = _journey_name.strip_edges()
	if _original_journey_folder != "" and name == _name_when_opened:
		return _original_journey_folder.get_file()
	return JourneyData.sanitize_folder_name(name)


func _setup_save_folders() -> Dictionary:
	var journey_name: String = _journey_name.strip_edges()
	var journeys_root: String = SettingsService.get_journeys_dir()
	var folder_name: String = _save_folder_name()
	var final_journey_dir: String = journeys_root + "/" + folder_name
	var final_abs_dir: String = ProjectSettings.globalize_path(final_journey_dir)

	# Stage to a sibling temp folder so a mid-save failure or user cancel can
	# roll back cleanly — the existing journey on disk is never touched until
	# the swap at the end. The dot prefix makes JourneyScanner skip leftover
	# staging folders if the app crashes before the swap.
	var staging_journey_dir: String = journeys_root + "/.~save_" + folder_name
	var abs_dir: String = ProjectSettings.globalize_path(staging_journey_dir)
	if DirAccess.dir_exists_absolute(abs_dir):
		JourneyData.delete_dir_recursive(abs_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)

	# All images (cover + storyboard backgrounds + line images + fork path
	# illustrations) live in media/ so the journey root only holds journey.json
	# and per-round subdirectories.
	var abs_media_dir: String = abs_dir + "/media"
	DirAccess.make_dir_recursive_absolute(abs_media_dir)

	# Pooled per-round playback content (video/funscript/axis/vib/boss image),
	# hashed and deduped, lives here — separate from media/ (journey images).
	DirAccess.make_dir_recursive_absolute(abs_dir + "/content")

	# Dedup map: source_path → dest_filename (relative to abs_media_dir).
	# Primed with the cover image when present so the same image dropped into
	# the cover slot AND a storyboard wouldn't get copied twice.
	var copied_images: Dictionary = {}
	if _cover_path != "":
		if MediaPoolService.is_animated_source(_cover_path):
			# The cover deliberately never animates — it sits in the catalogue grid, where N moving
			# cards would cost real frames for no gain. But Godot can't read a GIF at all, so bake
			# its first frame to a PNG. Unlike the in-game surfaces this does NOT go to the content
			# pool: it has to land in media/ named "cover.*", which is where
			# JourneyScanner.find_cover_image looks for it.
			MediaPoolService.extract_first_frame(
				_cover_path,
				abs_media_dir + "/cover.png",
				JourneyData.ANIM_CAP_COVER.x,
				JourneyData.ANIM_CAP_COVER.y
			)
		else:
			var ext: String = _cover_path.get_extension().to_lower()
			_copy_image_deduped(_cover_path, abs_media_dir, "cover." + ext, copied_images)

	return {
		"journey_name": journey_name,
		"staging_journey_dir": staging_journey_dir,
		"abs_dir": abs_dir,
		"abs_media_dir": abs_media_dir,
		"final_abs_dir": final_abs_dir,
		"copied_images": copied_images,
	}


# Creates and parents the streaming progress modal IF the save will actually
# transfer video bytes. Returns null when there are no videos to save (no
# point in flashing a modal that immediately dismisses).
func _create_save_progress_modal_if_needed() -> Control:
	# Animated images are encodes too, and a journey can have them with no video at all (a
	# storyboard-only journey) — without this it would bake with no modal and look frozen.
	var has_anim: bool = not (
		JourneyData
		. graph_animated_image_sources(_graph_model, MediaPoolService.ANIMATED_EXTENSIONS)
		. is_empty()
	)
	if not JourneyData.graph_has_any_video(_graph_model) and not has_anim:
		return null
	var modal: Control = _create_transcode_modal()
	add_child(modal)
	return modal


# Copies this journey's backdrop layers into media/map_<n>.<ext> (static images, deduped) and returns
# their on-disk meta [{Image, X, Y, Scale, Opacity}].
func _save_map_backdrops(abs_media_dir: String, copied_images: Dictionary) -> Array:
	var meta: Array = []
	for i: int in _map_backdrops.size():
		var b: Dictionary = _map_backdrops[i]
		var src: String = str(b.get("path", ""))
		if src == "" or MediaPoolService.is_animated_source(src):
			continue
		var ext: String = src.get_extension().to_lower()
		var fname: String = "map_%d.%s" % [i + 1, ext]
		_copy_image_deduped(src, abs_media_dir, fname, copied_images)
		var off: Vector2 = b.get("offset", Vector2.ZERO)
		(
			meta
			. append(
				{
					"Image": fname,
					"X": off.x,
					"Y": off.y,
					"Scale": float(b.get("scale", 1.0)),
					"Opacity": float(b.get("opacity", 0.6)),
					"Rot": float(b.get("rotation", 0.0)),
				}
			)
		)
	return meta


# Graph-editor save: walks _graph_model into the Format-2 journey.json shape
# ({…meta…, Format, Start, Nodes:[{id,type,data,pos,out}]}) node-by-node — REUSING the shared
# media copy/pool/transcode primitives, emitting lowercase node.data + out-edges. Returns the
# journey.json dict, or {} on cancel/I-O failure (the error modal + staging cleanup happen in
# _do_save).
func _save_graph_nodes(paths: Dictionary, modal: Control) -> Dictionary:
	var abs_dir: String = paths["abs_dir"]
	var abs_media_dir: String = paths["abs_media_dir"]
	var copied_images: Dictionary = paths["copied_images"]

	var pooled: Dictionary = await _pool_graph_nodes(paths, modal)
	if not bool(pooled["ok"]):
		return {}
	var out_nodes: Dictionary = pooled["nodes"]

	# Assemble the Format-2 node block (Format/Start/Nodes) + journey meta around it.
	# Redirects are intentionally gone — in a free-form graph, skip/converge/end are just
	# edges (GRAPH_EDITOR_OVERHAUL.md §7).
	var node_block: Dictionary = JourneyGraph.to_json(
		{"start": _graph_model.get("start", ""), "nodes": out_nodes}
	)

	# Pool custom-item icons into content/ (small stills, hash-deduped) so the saved Items block
	# carries a relative pooled path rather than the author's absolute source path.
	var items_for_save: Array = _pool_items_for_save(_journey_items, abs_dir)

	var characters_for_save: Array = await _pool_characters_for_save(
		_journey_characters, paths, modal
	)
	var settings_for_save: Array = await _pool_settings_for_save(_journey_settings, paths, modal)
	var minigames_for_save: Array = await _store_minigame_images_for_save(
		_journey_minigames, paths, modal
	)
	var style_for_save: Dictionary = await _store_style_files_for_save(_journey_style, paths, modal)

	# The journey's own score — several tracks, shuffled at runtime.
	var journey_bgm_out: Array = []
	for track: Variant in _journey_bgm:
		var rel: String = _pool_small_file(str(track), abs_dir)
		if rel != "":
			journey_bgm_out.append(rel)

	var result: Dictionary = {
		"Name": paths["journey_name"],
		"Author": _journey_author.strip_edges(),
		"Description": _journey_desc.strip_edges(),
		"Difficulty": JourneyData.DIFFICULTIES[_journey_difficulty_idx],
		"Tags": TagRegistry.sanitize(_journey_tags),
		"MapEnabled": _journey_map_enabled,
		"ShowForkCounts": _journey_show_fork_counts,
		"ShowLoopsOnMap": _journey_show_loops_on_map,
		"MapBackdrops": _save_map_backdrops(abs_media_dir, copied_images),
		"MapFog": _journey_map_fog,
		"MapFogReveal": _journey_map_fog_reveal,
		"MysteryPreview": _journey_mystery_preview,
		"AutoAdvanceEnabled": _journey_auto_advance_enabled,
		"AutoAdvanceStoryboardSecs": _journey_auto_advance_storyboard_secs,
		"AutoAdvanceForkSecs": _journey_auto_advance_fork_secs,
		"Counters": JourneyData.coerce_counter_defs(_journey_counters),
		"Flags": JourneyData.coerce_flag_defs(_journey_flags),
		# Written alongside the registry purely so a build older than 0.8.6 still surfaces the same
		# counters to the player. Derived, never read back — the registry is the one source of truth.
		"ShownCounters": JourneyData.shown_counter_names(_journey_counters),
		"AllowFinish": _journey_finish_node != "",  # written for older builds; this one reads FinishNode
		"FinishNode": _journey_finish_node,
		"FinishLabel": _journey_finish_label.strip_edges(),
		"FinishHoldText": _journey_finish_hold_text.strip_edges(),
		"Items": JourneyData.coerce_journey_items(items_for_save),
		"Characters": JourneyData.coerce_journey_characters(characters_for_save),
		"Settings": JourneyData.coerce_journey_settings(settings_for_save),
		"MiniGames": MiniGameLibrary.parse_library(minigames_for_save),
		"Bgm": journey_bgm_out,
		"BgmVolume": clampf(_journey_bgm_volume, 0.0, 1.0),
	}
	JourneySequel.write_link(result, _journey_sequel_link)
	_continue_release_history(result, abs_dir, paths["final_abs_dir"])
	# Identity + version stamps. _journey_id is empty for a new journey (minted here) and carries
	# the loaded id for an existing one, so re-saving — or renaming — never changes it.
	JourneyData.stamp_journey_identity(
		result,
		_journey_id,
		JourneyData.content_min_version(
			_kept_wide_codec,
			JourneyData.graph_has_minigames(_graph_model),
			JourneyData.graph_needs_newer_build(_graph_model, _journey_minigames),
			JourneyData.graph_places_a_game_of(
				_graph_model, _journey_minigames, MiniGameLibrary.KINDS_FROM_1_0_0
			),
			JourneySequel.begins_beyond_start(_journey_sequel_link, _graph_model),
			JourneySequel.leaves_out_endings(_journey_sequel_link),
			LoopRules.graph_needs_1_0_0(_graph_model) or _a_loop_leaves_only_at_its_limit()
		)
	)
	_journey_id = str(result["JourneyId"])
	# Only written once a style is chosen, so a journey that never picks one saves exactly as before.
	if not style_for_save.is_empty():
		result[JourneyStyle.JOURNEY_KEY] = style_for_save
	result.merge(node_block)  # adds Format, Start, Nodes
	result["Comments"] = _serialize_comments(_graph_model.get("comments", []))
	result["Groups"] = _serialize_groups(_graph_model.get("groups", []))
	# Expected single-playthrough runtime — the balance audit's Monte-Carlo resolves loops (repeat counts),
	# forks (path selection) and pools (weighted pick) into one number, so the journey previewer can show
	# "how long it'll take" without re-auditing on the select screen. 0 (→ scanner falls back to the sum)
	# for an empty/unauditable graph. For a sequel it is the longest of the places a run can begin.
	result["EstimatedDurationMs"] = _estimated_duration_ms()
	return result


# Stores each cast portrait through the same image path as boss/storyboard art — a still is deduped
# into media/, an animated source (gif/apng/mp4/…) is baked to looping H.264 in content/ and played
# by JourneyImage at runtime. Keyed by character id + portrait id so nothing collides. A character's
# placements are pure fraction boxes, so they persist verbatim (no media). Returns the pooled copies;
# `characters` is untouched.
func _pool_characters_for_save(characters: Array, paths: Dictionary, modal: Control) -> Array:
	var out: Array = []
	for c: Dictionary in characters:
		var saved_char: Dictionary = (c as Dictionary).duplicate(true)
		var portraits_out: Array = []
		for por: Variant in saved_char.get("portraits", []):
			var por_copy: Dictionary = (por as Dictionary).duplicate(true)
			var src: String = str(por_copy.get("path", ""))
			if src != "":
				por_copy["path"] = await _store_journey_image(
					src,
					paths["abs_dir"],
					paths["abs_media_dir"],
					"char_%s_%s" % [str(saved_char.get("id", "x")), str(por_copy.get("id", "p"))],
					paths["copied_images"],
					JourneyData.ANIM_CAP_PORTRAIT,
					modal
				)
			portraits_out.append(por_copy)
		saved_char["portraits"] = portraits_out
		out.append(saved_char)
	return out


# Settings carry the same two kinds of media as everything else: backgrounds go through the image
# path (deduped as stills, baked when animated) and the theme through the small-file pool, exactly
# as a storyboard's own BGM does. Keyed by setting id + background id so nothing collides. Returns
# the pooled copies; `settings` is untouched.
func _pool_settings_for_save(settings: Array, paths: Dictionary, modal: Control) -> Array:
	var out: Array = []
	for c: Dictionary in settings:
		var saved_setting: Dictionary = (c as Dictionary).duplicate(true)
		var backgrounds_out: Array = []
		for bg: Variant in saved_setting.get("backgrounds", []):
			var bg_copy: Dictionary = (bg as Dictionary).duplicate(true)
			var bg_src: String = str(bg_copy.get("path", ""))
			if bg_src != "":
				bg_copy["path"] = await _store_journey_image(
					bg_src,
					paths["abs_dir"],
					paths["abs_media_dir"],
					"set_%s_%s" % [str(saved_setting.get("id", "x")), str(bg_copy.get("id", "b"))],
					paths["copied_images"],
					JourneyData.ANIM_CAP_STORYBOARD,
					modal
				)
			backgrounds_out.append(bg_copy)
		saved_setting["backgrounds"] = backgrounds_out
		saved_setting["bgm"] = _pool_small_file(str(saved_setting.get("bgm", "")), paths["abs_dir"])
		out.append(saved_setting)
	return out


# Pools every node's media into the staging content/media dirs, returning
# {"ok": bool, "nodes": {id:{type,data,out,pos?}}}. ok=false ⇒ a transcode/copy failed and the error
# modal was already shown.
func _pool_graph_nodes(paths: Dictionary, modal: Control) -> Dictionary:
	var abs_dir: String = paths["abs_dir"]
	var abs_media_dir: String = paths["abs_media_dir"]
	var copied_images: Dictionary = paths["copied_images"]

	# Fresh content pool for this save (staging is rebuilt from scratch — no cross-save state).
	_pooled_media = {}
	_pooled_fs_stats = {}

	var nodes_in: Dictionary = _graph_model.get("nodes", {})
	var out_nodes: Dictionary = {}

	# Round count drives the transcode modal's "Round x / N" label.
	var total_rounds: int = 0
	for id: String in nodes_in:
		if str((nodes_in[id] as Dictionary).get("type", "")) == "round":
			total_rounds += 1
	var round_seen: int = 0

	for id: String in nodes_in:
		if _save_aborted:
			break
		var node: Dictionary = nodes_in[id]
		var node_type: String = str(node.get("type", "round"))
		var data_in: Dictionary = node.get("data", {})
		var saved_data: Dictionary = JourneyData.coerce_node_save_data(node_type, data_in)
		var saved_out: Array = _clean_regular_out(node.get("out", []))

		match node_type:
			"round":
				round_seen += 1
				saved_data = await _save_round_node_media(
					saved_data, data_in, abs_dir, modal, round_seen, total_rounds
				)
				if saved_data.is_empty():
					return {"ok": false, "nodes": {}}  # transcode/copy failure: modal already shown
			"storyboard":
				saved_data = await _save_storyboard_node_media(
					saved_data, data_in, abs_dir, abs_media_dir, id, copied_images, modal
				)
			"fork":
				saved_out = await _save_fork_node_edges(
					node.get("out", []), abs_dir, abs_media_dir, id, copied_images, modal
				)
				# Each choice's ONLY WITH A SEQUEL tick, written only when ticked and allowed (read from the
				# builder's nodes: whether a choice may have it depends on the node it leads to).
				for ei: int in saved_out.size():
					(saved_out[ei] as Dictionary).merge(
						JourneySequel.sequel_tick_on_disk(
							data_in, (node.get("out", []) as Array)[ei], nodes_in
						)
					)
				# Optional fork audio accent — pooled like the storyboard's, replacing the author's
				# absolute source path (carried in by coerce's data.duplicate) with the pooled rel.
				var fork_audio: String = _pool_small_file(str(data_in.get("audio", "")), abs_dir)
				if fork_audio != "":
					saved_data["audio"] = fork_audio
					saved_data["audio_loop"] = bool(data_in.get("audio_loop", false))
					saved_data["audio_volume"] = clampf(
						float(data_in.get("audio_volume", 1.0)), 0.0, 1.0
					)
				else:
					saved_data.erase("audio")
					saved_data.erase("audio_loop")
					saved_data.erase("audio_volume")
				saved_data = await _save_scene_override_media(
					saved_data, data_in, abs_dir, abs_media_dir, id, copied_images, modal
				)
			"shop", "checkpoint", "minigame":
				saved_data = await _save_scene_override_media(
					saved_data, data_in, abs_dir, abs_media_dir, id, copied_images, modal
				)

		# A non-video copy (funscript / axis / vib / boss / image) failed somewhere above. The copy
		# primitives don't know which node they serve, so the node is named here — the row then
		# jumps to it instead of leaving the author to guess which of fifty nodes "File copy" meant.
		if _save_aborted:
			var sr: Dictionary = _save_abort_error.get(
				"result", {"reason": CAUSE_UNKNOWN_COPY_ERROR}
			)
			var si: String = _save_abort_error.get("item", "File copy")
			if si == "File copy":
				si = "%s — file copy" % _node_audit_label(node)
			_show_copy_failure_modal(sr, si, id)
			return {"ok": false, "nodes": {}}

		var saved_node: Dictionary = {"type": node_type, "data": saved_data, "out": saved_out}
		if node.has("pos"):
			saved_node["pos"] = node["pos"]
		var aftercare_to: String = JourneyGraph.aftercare_of(_graph_model, id)
		if aftercare_to != "":
			JourneyGraph.set_aftercare_link(
				saved_node, aftercare_to, JourneyGraph.aftercare_text_of(_graph_model, id)
			)
		out_nodes[id] = saved_node

	return {"ok": true, "nodes": out_nodes}


# Serializes the editor's sticky-note comments to the journey.json `Comments` overlay (runtime ignores it).
func _serialize_comments(comments: Array) -> Array:
	var out: Array = []
	for c: Dictionary in comments:
		var p: Vector2 = c.get("pos", Vector2.ZERO)
		var entry: Dictionary = {"Pos": [p.x, p.y], "Text": str(c.get("text", ""))}
		if c.has("color"):
			entry["Color"] = (c["color"] as Color).to_html()
		if str(c.get("node_id", "")) != "":
			entry["NodeId"] = str(c["node_id"])  # pinned note — follows this node in the builder
		out.append(entry)
	return out


# Serializes the editor's group frames to the journey.json `Groups` overlay (runtime ignores it).
func _serialize_groups(groups: Array) -> Array:
	var out: Array = []
	for g: Dictionary in groups:
		var r: Rect2 = g.get("rect", Rect2())
		var entry: Dictionary = {
			"Pos": [r.position.x, r.position.y],
			"Size": [r.size.x, r.size.y],
			"Label": str(g.get("label", ""))
		}
		if g.has("color"):
			entry["Color"] = (g["color"] as Color).to_html()
		if g.get("collapsed", false):
			entry["Collapsed"] = true
			entry["Members"] = (g.get("members", []) as Array).duplicate()
			entry["ShiftIds"] = (g.get("shift_ids", []) as Array).duplicate()
			entry["Shift"] = float(g.get("shift_amt", 0.0))
			entry["FrameShiftIdxs"] = (g.get("frame_shift_idxs", []) as Array).duplicate()
			entry["FrameShift"] = float(g.get("frame_shift_amt", 0.0))
		out.append(entry)
	return out


# Pools a round node's playback media (funscript / axis / vib / boss image / video) into
# content/, rewriting saved_data's media fields to journey-root-relative pooled paths and
# refreshing the funscript stats. Reads SOURCE paths from data_in (absolute). Returns the
# updated saved_data, or {} when a video transcode/copy fails (error modal already shown).
# A small-file copy failure sets _save_aborted instead (surfaced by the caller's checkpoint).
func _save_round_node_media(
	saved_data: Dictionary,
	data_in: Dictionary,
	abs_dir: String,
	modal: Control,
	rorder: int,
	total: int
) -> Dictionary:
	var round_name: String = str(saved_data.get("name", "")).strip_edges()
	# FolderName slug — a stable logical round id + the legacy folder-scan fallback key.
	# No per-round folder is created; all playback assets pool into content/ by hash.
	saved_data["folder"] = _next_round_folder_slug()

	# Pending segments, consumed by this save: the video is cut to them and every script rebased
	# to match. Empty for an uncut round (the common case). normalize_segments migrates the
	# legacy trim / section-loop fields, so an older round bakes identically.
	var segments: Array = JourneyData.normalize_segments(data_in)

	# The round's OWN media (funscript / axis / vib / boss image / video). All empty
	# for a pool round — its media lives in the entries, pooled below.
	var fs: Dictionary = _pool_funscript(str(data_in.get("funscript_path", "")), abs_dir, segments)
	saved_data["funscript_path"] = fs["rel"]
	saved_data["action_count"] = fs["count"]
	saved_data["length_ms"] = fs["length_ms"]

	# Secondary-axis + vib scripts — pooled, keyed by channel (suffix preserved), cut
	# identically to the main funscript.
	saved_data["axis_scripts"] = _pool_channels(
		data_in.get("axis_scripts", {}), abs_dir, JourneyData.AXIS_SUFFIXES, segments
	)
	saved_data["vib_scripts"] = _pool_channels(
		data_in.get("vib_scripts", {}), abs_dir, JourneyData.VIB_SUFFIXES, segments
	)

	# restim (E-Stim Full) parameter scripts — pooled, keyed by restim axis; trimmed identically.
	saved_data["estim_scripts"] = _pool_channels(
		data_in.get("estim_scripts", {}), abs_dir, JourneyData.ESTIM_SUFFIXES, segments
	)

	# Boss intro image (boss rounds only) → content pool. A GIF is baked to a looping H.264 (or a
	# PNG if it's single-frame) — Godot can't decode GIF, so it can never ship verbatim.
	var boss_rel: String = ""
	if str(saved_data.get("round_type", "normal")) == "boss":
		var boss_src: String = str(data_in.get("boss_image", ""))
		var gif: Dictionary = await _store_gif_source(
			boss_src, abs_dir, JourneyData.ANIM_CAP_BOSS, false, modal
		)
		boss_rel = str(gif["rel"]) if gif["handled"] else _pool_small_file(boss_src, abs_dir)
	saved_data["boss_image"] = boss_rel
	# The sound played in place of the video's own: pooled as it is, like every other journey audio clip.
	saved_data["replacement_audio"] = _pool_small_file(
		str(saved_data.get("replacement_audio", "")), abs_dir
	)

	# Boss timeline (the authored encounter): its attack funscripts, cast art and audio cues are the
	# author's own files, so they pool into content/ like every other round asset and the saved
	# timeline carries rels — which is what lets an encounter travel in the .fhj.
	if saved_data.has("timeline"):
		saved_data["timeline"] = await _pool_timeline_media(
			saved_data["timeline"] as Dictionary, abs_dir, modal
		)

	# Video → content pool. Legacy fallback: a pre-VideoPath round carries its video
	# only on disk; a re-save must never drop it (the swap deletes the old folder).
	var vid_src: String = str(data_in.get("video_path", ""))
	if vid_src == "":
		vid_src = JourneyData.find_video_in_round(str(data_in.get("folder", "")))
	var vres: Dictionary = await _pool_video_into(
		vid_src, abs_dir, modal, round_name, 'Round "%s"' % round_name, rorder, total, segments
	)
	if not vres["ok"]:
		return {}
	saved_data["video_path"] = vres["rel"]

	# Pool round: pool each encounter entry's media (video + funscript + axis/vib),
	# rewriting each entry's paths to content/ rels. Entries are never cut.
	if str(saved_data.get("round_type", "normal")) == "pool":
		var entries_out: Array = []
		for pe: Variant in data_in.get("pool_entries", []):
			var entry_in: Dictionary = pe
			var ename: String = str(entry_in.get("name", "")).strip_edges()
			var e_fs: Dictionary = _pool_funscript(str(entry_in.get("funscript_path", "")), abs_dir)
			var e_vid: Dictionary = await _pool_video_into(
				str(entry_in.get("video_path", "")),
				abs_dir,
				modal,
				ename,
				'Encounter "%s"' % ename,
				rorder,
				total
			)
			if not e_vid["ok"]:
				return {}
			var entry_out: Dictionary = {
				"name": ename,
				"video_path": e_vid["rel"],
				"funscript_path": e_fs["rel"],
				"action_count": e_fs["count"],
				"length_ms": e_fs["length_ms"],
				"axis_scripts":
				_pool_channels(
					entry_in.get("axis_scripts", {}), abs_dir, JourneyData.AXIS_SUFFIXES
				),
				"vib_scripts":
				_pool_channels(entry_in.get("vib_scripts", {}), abs_dir, JourneyData.VIB_SUFFIXES),
				"weight": maxi(1, int(entry_in.get("weight", 1))),
				# Per-entry type (a rolled encounter can be a boss). Boss config rides along;
				# its intro image is pooled like a boss round's.
				"round_type": str(entry_in.get("round_type", "normal")),
			}
			# The encounter's own effects (an effect round's settings, or a boss's forced effects).
			entry_out.merge(JourneyData.pool_entry_effect_config(entry_in), true)
			if entry_out.has("replacement_audio"):
				entry_out["replacement_audio"] = _pool_small_file(
					str(entry_out["replacement_audio"]), abs_dir
				)
			if str(entry_out["round_type"]) == "boss":
				entry_out["boss_modifiers"] = (
					(entry_in.get("boss_modifiers", []) as Array).duplicate(true)
				)
				entry_out["boss_tagline"] = str(entry_in.get("boss_tagline", ""))
				# Same GIF-bake rule as a round-level boss image (Godot can't show a GIF).
				var e_boss_src: String = str(entry_in.get("boss_image", ""))
				var e_gif: Dictionary = await _store_gif_source(
					e_boss_src, abs_dir, JourneyData.ANIM_CAP_BOSS, false, modal
				)
				entry_out["boss_image"] = (
					str(e_gif["rel"]) if e_gif["handled"] else _pool_small_file(e_boss_src, abs_dir)
				)
				entry_out["sensory"] = (entry_in.get("sensory", []) as Array).duplicate(true)
				# The entry's authored encounter, its attack scripts / cast art / audio pooled into
				# content/ exactly as a round-level timeline's are — which is what lets a rolled
				# encounter travel in the .fhj rather than pointing at the author's own disk.
				var e_tl_raw: Variant = entry_in.get("timeline", {})
				if e_tl_raw is Dictionary:
					var e_tl: Dictionary = RoundTimeline.normalize(e_tl_raw)
					if not RoundTimeline.is_empty(e_tl):
						entry_out["timeline"] = await _pool_timeline_media(e_tl, abs_dir, modal)
			entries_out.append(entry_out)
		saved_data["pool_entries"] = entries_out

	return saved_data


# Pools a funscript source into content/ (rebased to the round's segments when it has any),
# caching stats by fingerprint so a reused source is parsed once. Returns {rel, count,
# length_ms}; empty source → empty rel + zero stats.
func _pool_funscript(fs_src: String, abs_dir: String, segments: Array = []) -> Dictionary:
	if fs_src == "":
		return {"rel": "", "count": 0, "length_ms": 0}
	var pool: Dictionary = _assign_pooled_media(fs_src, fs_src.get_extension(), segments)
	var rel: String = pool["rel"]
	var stats: Dictionary = {"count": 0, "length_ms": 0}
	if pool["copy"]:
		var dst: String = abs_dir + "/" + rel
		if segments.is_empty():
			_copy_file(fs_src, dst)
		else:
			_write_edl_funscript(fs_src, dst, segments)
		stats = JourneyData.read_funscript_stats(dst)
		_pooled_fs_stats[pool["fingerprint"]] = stats
	else:
		stats = _pooled_fs_stats.get(pool["fingerprint"], stats)
	return {"rel": rel, "count": stats["count"], "length_ms": stats["length_ms"]}


# Pools a {channel: source} map (secondary-axis or vib scripts) into content/, keyed
# by channel with the suffix preserved. Returns {channel: rel} (skips empty sources).
func _pool_channels(
	channels_in: Dictionary, abs_dir: String, suffixes: Dictionary, segments: Array = []
) -> Dictionary:
	var out: Dictionary = {}
	for ch: String in channels_in:
		var src: String = str(channels_in[ch])
		var rel: String = _pool_small_file(
			src, abs_dir, _channel_pool_ext(suffixes.get(ch, ""), src), segments
		)
		if rel != "":
			out[ch] = rel
	return out


# Pools a video source into content/: transcodes (when the plan flags it) or copies,
# with modal progress + cancel. `display` names it in the progress modal, `subject`
# in error modals (e.g. 'Round "X"' / 'Encounter "Y"'). Returns {rel, ok}; ok=false
# (after showing an error modal) means the caller must abort the save. Empty src is a
# no-op success.
func _pool_video_into(
	vid_src: String,
	abs_dir: String,
	modal: Control,
	display: String,
	subject: String,
	rorder: int,
	total: int,
	segments: Array = []
) -> Dictionary:
	if vid_src == "":
		return {"rel": "", "ok": true}
	# One segment is a plain trim and rides the transcode plan as a single ffmpeg cut; two or
	# more can only be a concat, so they always re-encode and bypass the plan entirely.
	var is_edl: bool = segments.size() >= 2
	var trim_in: int = 0
	var trim_out: int = 0
	if segments.size() == 1:
		var only: Dictionary = segments[0]
		trim_in = int(only.get("in_ms", 0))
		trim_out = int(only.get("out_ms", 0))
	var plan_key: String = _transcode_plan_key(vid_src, segments)
	var is_transcode: bool = (not is_edl) and _transcode_plan.has(plan_key)
	var vid_ext: String = "mp4" if (is_transcode or is_edl) else vid_src.get_extension()
	var pool: Dictionary = _assign_pooled_media(vid_src, vid_ext, segments)
	var rel: String = pool["rel"]
	if not pool["copy"]:
		return {"rel": rel, "ok": true}
	var vid_dst: String = abs_dir + "/" + rel
	if is_edl:
		_update_modal_label(
			modal, "Round %d / %d — %s  (building segments)" % [rorder, total, display]
		)
		_transcode_cancel = false
		var lok: bool = await MediaPoolService.bake_edl(
			vid_src,
			vid_dst,
			segments,
			func(frac: float, cur: float, tot: float, spd: String) -> void:
				_update_modal_progress(modal, frac, cur, tot, spd),
			func() -> bool: return _transcode_cancel
		)
		if not lok:
			var reason: String = CAUSE_CANCELLED if _transcode_cancel else CAUSE_TRANSCODE_FAILED
			var headline: String = "SAVE CANCELLED" if _transcode_cancel else "SAVE FAILED"
			var detail: String = "ffmpeg failed to build the segmented clip for %s." % subject
			if _transcode_cancel:
				detail = "You cancelled the segment bake while %s was being processed." % subject
			_show_save_error_single(
				headline,
				reason,
				subject,
				detail,
				"Press Save again to retry. Nothing on disk was changed."
			)
			return {"rel": rel, "ok": false}
	elif is_transcode:
		var info: Dictionary = _transcode_plan[plan_key]
		_update_modal_round(
			modal, rorder, total, display, info["codec"], str(info.get("target", "h264"))
		)
		_transcode_cancel = false
		var ok: bool = await MediaPoolService.transcode_video(
			vid_src,
			vid_dst,
			info["duration"],
			trim_in,
			trim_out,
			func(frac: float, cur: float, tot: float, spd: String) -> void:
				_update_modal_progress(modal, frac, cur, tot, spd),
			func() -> bool: return _transcode_cancel
		)
		if not ok:
			if _transcode_cancel:
				_show_save_error_single(
					"SAVE CANCELLED",
					CAUSE_CANCELLED,
					subject,
					"You cancelled the transcode while %s was being processed." % subject,
					"Press Save again to retry. Nothing on disk was changed."
				)
			else:
				_show_save_error_single(
					"SAVE FAILED",
					CAUSE_TRANSCODE_FAILED,
					subject,
					(
						'ffmpeg failed to transcode video "%s" (%s → %s).'
						% [vid_src.get_file(), info["codec"], str(info.get("target", "h264"))]
					),
					"The source video may be corrupt or use an unsupported variant. Try re-encoding it to H.264 .mp4 outside the editor, then re-drag it into this round."
				)
			return {"rel": rel, "ok": false}
	# Unchanged video: on a re-save the source is this journey's own pooled file, so hardlink it
	# into staging instead of byte-copying it (linear in journey size, every save — the real cost
	# on a large project). An author's original source isn't a pooled file, so it still copies.
	elif (
		MediaPoolService.is_pooled_content_file(vid_src)
		and MediaPoolService.try_hardlink(vid_src, vid_dst)
	):
		pass  # reused via hardlink — no copy needed
	else:
		_update_modal_label(modal, "Round %d / %d — %s  (copying video)" % [rorder, total, display])
		var copy_result: Dictionary = await _copy_file_chunked(
			vid_src,
			vid_dst,
			func(done: int, tot: int) -> void: _update_modal_copy(modal, done, tot)
		)
		if not copy_result["ok"]:
			_show_copy_failure_modal(copy_result, subject)
			return {"rel": rel, "ok": false}
	return {"rel": rel, "ok": true}


# Copies a storyboard node's images (background + per-line) into media/ (source-path dedup),
# rewriting saved_data's image fields to journey-root-relative paths. Filenames are keyed by
# the node id so two storyboards can't collide. Sync (small files); a copy failure sets
# _save_aborted, surfaced by the caller's checkpoint.
# Pools a node's own backdrop and music — the per-node override of whatever its setting supplies.
# Shared by shops, forks and checkpoints, which all say it the same way.
func _save_scene_override_media(
	saved_data: Dictionary,
	data_in: Dictionary,
	abs_dir: String,
	abs_media_dir: String,
	node_id: String,
	copied_images: Dictionary,
	modal: Control
) -> Dictionary:
	var image_src: String = str(data_in.get("image", ""))
	if image_src != "":
		saved_data["image"] = await _store_journey_image(
			image_src,
			abs_dir,
			abs_media_dir,
			"scene_%s" % node_id,
			copied_images,
			JourneyData.ANIM_CAP_STORYBOARD,
			modal
		)
	var bgm_rel: String = _pool_small_file(str(data_in.get("bgm", "")), abs_dir)
	if bgm_rel != "":
		saved_data["bgm"] = bgm_rel
	return saved_data


func _save_storyboard_node_media(
	saved_data: Dictionary,
	data_in: Dictionary,
	abs_dir: String,
	abs_media_dir: String,
	node_id: String,
	copied_images: Dictionary,
	modal: Control
) -> Dictionary:
	saved_data["image"] = await _store_journey_image(
		str(data_in.get("image", "")),
		abs_dir,
		abs_media_dir,
		node_id,
		copied_images,
		JourneyData.ANIM_CAP_STORYBOARD,
		modal
	)

	var lines_out: Array = []
	var lines_in: Array = data_in.get("lines", [])
	for li in lines_in.size():
		var line: Dictionary = lines_in[li]
		var li_rel: String = await _store_journey_image(
			str(line.get("image", "")),
			abs_dir,
			abs_media_dir,
			"%s_line_%d" % [node_id, li],
			copied_images,
			JourneyData.ANIM_CAP_STORYBOARD,
			modal
		)
		var line_out: Dictionary = {
			"speaker": str(line.get("speaker", "")),
			"text": str(line.get("text", "")),
			"image": li_rel,
		}
		# A line's own place, when it overrides the storyboard's. Ids only — the media belongs to the
		# setting and is pooled with the library, not per line. Omitted when unset so the schema stays
		# lean, the way stage and audio do.
		var line_setting: String = str(line.get("setting", ""))
		if line_setting != "":
			line_out["setting"] = line_setting
			line_out["setting_bg"] = str(line.get("setting_bg", ""))
		# Persistent-stage portraits: a list of {character, portrait?, placement?} (ids only — the media
		# is pooled once per character). Carries through verbatim; omitted when empty to keep the schema
		# lean (mirrors set_counters / audio).
		var stage: Array = JourneyData.clean_stage(line.get("stage", []))
		if not stage.is_empty():
			line_out["stage"] = stage
		# Optional per-line audio accent — hash-pooled like any small file (no transcode; Godot
		# decodes ogg/mp3/wav natively). Only stored when set, to keep the schema lean.
		var audio_rel: String = _pool_small_file(str(line.get("audio", "")), abs_dir)
		if audio_rel != "":
			line_out["audio"] = audio_rel
			line_out["audio_loop"] = bool(line.get("audio_loop", false))
			line_out["audio_volume"] = clampf(float(line.get("audio_volume", 1.0)), 0.0, 1.0)
			# Whether the score steps back while this line plays — see StoryboardScreen._play_line_audio.
			line_out["audio_duck"] = bool(line.get("audio_duck", false))
		lines_out.append(line_out)
	saved_data["lines"] = lines_out
	# Optional overarching BGM — one looping track under every line, pooled like the line accents.
	var bgm_rel: String = _pool_small_file(str(data_in.get("bgm", "")), abs_dir)
	if bgm_rel != "":
		saved_data["bgm"] = bgm_rel
		saved_data["bgm_volume"] = clampf(float(data_in.get("bgm_volume", 0.6)), 0.0, 1.0)
	return saved_data


# Builds a fork node's out-edges for save: one entry per choice, with the per-choice config
# coerced (weights/threshold/cost → int) and the choice's card image copied into media/
# (keyed by node id + choice index so paths sharing a name can't collide). The `to` target
# id is preserved verbatim (it's a node reference, not a path).
func _save_fork_node_edges(
	edges: Array,
	abs_dir: String,
	abs_media_dir: String,
	node_id: String,
	copied_images: Dictionary,
	modal: Control
) -> Array:
	var out: Array = []
	for ei in edges.size():
		var e: Dictionary = edges[ei]
		var img_rel: String = await _store_journey_image(
			str(e.get("image_path", "")),
			abs_dir,
			abs_media_dir,
			"%s_e%d_cover" % [node_id, ei],
			copied_images,
			JourneyData.ANIM_CAP_FORK,
			modal
		)
		(
			out
			. append(
				{
					"to": str(e.get("to", "")),
					"name": str(e.get("name", "")),
					"description": str(e.get("description", "")),
					"image_path": img_rel,
					"image_fit": str(e.get("image_fit", "")),
					"weight": int(e.get("weight", 1)),
					"threshold": int(e.get("threshold", 0)),
					"required_item": str(e.get("required_item", "")),
					"cost": int(e.get("cost", 0)),
					"required_flag": str(e.get("required_flag", "")),
					"cond_counter": str(e.get("cond_counter", "")),  # per-choice counter override (blank = fork default)
					"set_flags": JourneyData.clean_flag_list(e.get("set_flags", [])),
					"clear_flags": JourneyData.clean_flag_list(e.get("clear_flags", [])),
					"set_counters": JourneyData.clean_counter_deltas(e.get("set_counters", {})),
					"remove_items": JourneyData.clean_flag_list(e.get("remove_items", [])),
				}
			)
		)
	return out


# Normalizes a regular (non-fork) node's out list to its single forward edge: {to:<id>} when
# it has a target, or [] when it ends the run. Strips any stray edge config a regular node
# shouldn't carry, and enforces the ≤1-out-edge invariant (GRAPH_EDITOR_OVERHAUL.md §4).
func _clean_regular_out(edges: Array) -> Array:
	for e: Dictionary in edges:
		var to: String = str(e.get("to", ""))
		if to != "":
			return [{"to": to}]
	return []


# Writes the revision this save is into `meta`, and takes the journey's release records across into the
# staging folder, which would otherwise lose them when it is swapped in. A journey keeps its revision
# until it has been released; the save after a release moves to the next one (JourneyRelease).
func _continue_release_history(meta: Dictionary, staging_abs: String, final_abs: String) -> void:
	var continued_abs: String = _folder_this_save_continues(final_abs)
	if continued_abs == "":
		meta[JourneyRelease.REVISION_KEY] = JourneyRelease.FIRST_REVISION
		return
	var saved_revision: int = JourneyRelease.revision_in(
		JourneyScanner._read_raw_json(continued_abs)
	)
	JourneyRelease.carry_records(continued_abs, staging_abs)
	# A copy installed from a package stays an installed copy when it is edited here, but it is marked,
	# so an update is not laid over the player's edits without a word. Its revision is the author's to
	# count, so it is written back as it was, even when it had none.
	var installed: Dictionary = JourneyUpdate.read_installed(continued_abs)
	if not installed.is_empty():
		JourneyUpdate.write_installed(staging_abs, JourneyUpdate.marked_edited(installed))
		meta[JourneyRelease.REVISION_KEY] = saved_revision
		return
	meta[JourneyRelease.REVISION_KEY] = JourneyRelease.revision_for_next_save(
		saved_revision, JourneyRelease.latest_released(continued_abs)
	)


# The folder of the journey this save is a newer state of, or "" when it is a new journey. The id on
# disk has to be the one being saved: a copy saved under a new id starts its own history.
#
# The folder the journey was opened from is looked at first, then the folder this save will replace
# (`final_abs`): after a rename-and-save the first is gone, and a second save in the same session has to
# find the journey where the first save put it, or its release records would be lost.
#
# A journey from before ids has none in the builder and none on disk; it is still the journey it was
# opened from, and it may have been exported by an older build, which gave only the PACKAGE an id and
# wrote a release record here. (A release now writes the id into the journey's own file too.)
func _folder_this_save_continues(final_abs: String) -> String:
	if _original_journey_folder.strip_edges() != "":
		var opened_abs: String = ProjectSettings.globalize_path(_original_journey_folder)
		var opened_data: Dictionary = JourneyScanner._read_raw_json(opened_abs)
		if not opened_data.is_empty() and str(opened_data.get("JourneyId", "")) == _journey_id:
			return opened_abs
	if _journey_id.strip_edges() == "":
		return ""
	var id_in_final: String = str(JourneyScanner._read_raw_json(final_abs).get("JourneyId", ""))
	return final_abs if id_in_final == _journey_id else ""


# Writes journey.json into the staging folder. Returns false (showing the
# dst_unwritable modal) on I/O failure; the caller is responsible for
# subsequent cleanup of staging in that case.
func _write_journey_json(paths: Dictionary, data: Dictionary) -> bool:
	var json_path: String = paths["staging_journey_dir"] + "/journey.json"
	var f: FileAccess = FileAccess.open(json_path, FileAccess.WRITE)
	if f == null:
		_show_save_error_single(
			"SAVE FAILED",
			CAUSE_DST_UNWRITABLE,
			"journey.json",
			"Could not create %s." % json_path,
			"Check that the journeys folder drive isn't full or write-protected, and that no antivirus is blocking the editor. You can change the journeys folder in Options → Storage Location."
		)
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true


# Atomic-ish swap of the staging folder into its final location. The save
# wrote everything under a hidden sibling folder so the existing journey was
# untouched; now we clear the destination (in-place edit) and the old-name
# folder (journey rename), then rename staging into place. Per-round renames
# vanish implicitly along with the old folder.
#
# False when the staging folder could not be moved into place (a file of the old folder is held open by
# another program, so it could not be cleared): the new copy is then still in staging.
func _swap_staging_into_place(paths: Dictionary) -> bool:
	var abs_dir: String = paths["abs_dir"]
	var final_abs_dir: String = paths["final_abs_dir"]
	if DirAccess.dir_exists_absolute(final_abs_dir):
		JourneyData.delete_dir_recursive(final_abs_dir)
	if _original_journey_folder != "":
		var old_abs: String = ProjectSettings.globalize_path(_original_journey_folder)
		if old_abs != final_abs_dir and DirAccess.dir_exists_absolute(old_abs):
			JourneyData.delete_dir_recursive(old_abs)
	return DirAccess.rename_absolute(abs_dir, final_abs_dir) == OK


# The save wrote everything but could not move it into the journey's folder.
func _show_the_save_did_not_land(paths: Dictionary) -> void:
	_show_save_error_modal(
		"SAVE NOT FINISHED",
		"The journey was written, but could not be moved into its folder.",
		[
			{
				"cause": CAUSE_DST_UNWRITABLE,
				"item": "Journey folder",
				"detail":
				(
					"Another program has a file from this journey open, so its folder could not be replaced. The new copy is in the folder %s."
					% (paths["abs_dir"] as String).get_file()
				),
				"hint":
				"Close anything showing this journey's files (a video player, a folder preview), then save again. Your work is kept as a draft.",
			}
		]
	)


# Player run-saves point at a specific sequence snapshot of this journey. As
# soon as the author re-saves with any structural changes (rounds added /
# removed / reordered / forks reshaped), that snapshot can reference items
# that no longer exist or skip new ones. Rather than try to detect "did the
# structure actually change" — which is brittle and hard to be sure about —
# treat every successful builder save as a write barrier and wipe the run
# save. The author can always edit content (descriptions, coin values, etc.)
# without breaking the player's run, but to be safe we invalidate anyway.
#
# Covers two cases:
#   • In-place edit: same folder name → delete that folder's save.
#   • Rename: old folder name had the save → delete it. New folder name
#     wouldn't have one unless the user authored a duplicate elsewhere; we
#     attempt the delete defensively (no-op when nothing's there).
func _invalidate_existing_run_saves(paths: Dictionary) -> void:
	var final_abs: String = paths["final_abs_dir"]
	var new_folder_name: String = final_abs.get_file()
	# The run-save snapshot can reference rounds that no longer exist after an
	# edit, and recorded scores are no longer comparable — so a rebuild clears
	# both the resume save and the journey's scoreboard.
	if JourneySaveService.has_save(new_folder_name):
		JourneySaveService.delete_save(new_folder_name)
		_invalidated_save_count += 1
	ScoreboardService.clear(new_folder_name)
	if _original_journey_folder != "":
		var old_folder_name: String = (_original_journey_folder as String).get_file()
		if old_folder_name != "" and old_folder_name != new_folder_name:
			if JourneySaveService.has_save(old_folder_name):
				JourneySaveService.delete_save(old_folder_name)
				_invalidated_save_count += 1
			ScoreboardService.clear(old_folder_name)


# Final UX after a clean save: brief success message, then transition back
# to the journey catalogue. The 1.5s delay gives the user a moment to see
# the confirmation before the scene changes.
func _finalize_save_success() -> void:
	_mark_clean()
	var message: String = "Journey saved! Returning to catalogue..."
	if _invalidated_save_count > 0:
		message = "Journey saved! Existing player save reset. Returning to catalogue..."
	# An animation clipped to the length cap is named rather than silently shortened — otherwise the
	# author just finds their image mysteriously ending early and assumes it's a bug. Held longer
	# than the plain confirmation so there's time to actually read it.
	var hold: float = 1.5
	if not _anim_truncated.is_empty():
		message = (
			"Journey saved — trimmed %d animated image%s to %ds: %s"
			% [
				_anim_truncated.size(),
				"s" if _anim_truncated.size() != 1 else "",
				int(MediaPoolService.ANIM_MAX_SECS),
				", ".join(_anim_truncated),
			]
		)
		hold = 4.0

	# Things worth knowing that were not worth refusing the save over. APPENDED rather than assigned, so
	# a truncation notice and a settings note can both be told. Named rather than counted: "1 warning"
	# tells an author nothing they can act on.
	if not _pending_save_warnings.is_empty():
		var notes: Array = []
		for issue: Dictionary in _pending_save_warnings:
			notes.append("%s — %s" % [str(issue.get("item", "")), str(issue.get("detail", ""))])
		message += "  " + "  ·  ".join(notes)
		hold = maxf(hold, 3.0 + 0.8 * float(notes.size()))
		_pending_save_warnings = []

	_show_status(message, false)
	await get_tree().create_timer(hold).timeout
	Transition.change_scene("res://scenes/journey_select/JourneySelect.tscn")


# ---------------------------------------------------------------------------
# SPLIT INTO A SEQUEL (RENDITION_SERIES_DESIGN.md section 5.2)
# ---------------------------------------------------------------------------
# Selected nodes become a new journey that continues this one. The checks and both journeys' data are
# JourneySplit's, worked out from the file on disk. Here: the dialog, then the steps in the owner's order:
# this journey is saved, the new journey is written from the file just saved, and this journey is saved
# again without the moved nodes. One undo step puts the nodes back; the new journey stays on disk.

# Marks the undo step a split leaves, and holds the new journey's name for the undo's message.
const SPLIT_UNDO_KEY: String = "split_into"


# Right-click → SELECT EVERYTHING AFTER THIS: the node and every node a run can reach from it. An ordinary
# selection afterwards, so Ctrl-click adjusts it.
func _select_everything_after(node_id: String) -> void:
	var ids: Array = JourneyGraph.reachable_ids(_graph_model, node_id).keys()
	_graph.set_selection(ids)
	_show_status(
		(
			"Selected %d node%s: this one and everything after it."
			% [ids.size(), "" if ids.size() == 1 else "s"]
		),
		false
	)


# SPLIT INTO A SEQUEL from the panel for several selected nodes: those nodes, and the notes and groups
# selected with them.
func _split_selection() -> void:
	_begin_split(_selected_graph_node_ids.duplicate(), _canvas_picks())


# The notes and group frames picked on the canvas with the selected nodes, by their places in the journey's
# notes and groups: {notes, groups}. A split takes them along with the nodes.
func _canvas_picks() -> Dictionary:
	return {"notes": _graph.get_selected_comments(), "groups": _graph.get_selected_frames()}


# SPLIT INTO A SEQUEL on the nodes `ids`: the list of what stops it, or the dialog. `canvas_picks` are the
# unpinned notes and the groups selected with the nodes (_canvas_picks), which go with them.
func _begin_split(ids: Array, canvas_picks: Dictionary) -> void:
	if _save_btn.disabled:
		return  # a save is running
	_commit_focused_field()
	var refusals: Array = JourneySplit.check(
		_graph_model, ids, _journey_finish_node, _journey_sequel_link
	)
	if not refusals.is_empty():
		_show_split_refused(refusals)
		return
	_show_split_dialog(ids, canvas_picks, JourneySplit.plan_of(_graph_model, ids))


func _show_split_refused(refusals: Array) -> void:
	_show_save_error_modal(
		"CAN'T SPLIT INTO A SEQUEL",
		"These stop the split. Nothing was changed.",
		JourneySplit.refusal_rows(refusals, _graph_model.get("nodes", {}), _journey_minigames)
	)


# What the split will do, shown before anything changes: the new journey's name (editable), its START when
# more than one node leads into the selection, how many nodes move, each hand-off card and ending it makes
# here, and the installed sequels that lose an ending. Then SPLIT and CANCEL.
func _show_split_dialog(ids: Array, canvas_picks: Dictionary, plan: Dictionary) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var viewport_size: Vector2 = get_viewport_rect().size
	var parts: Dictionary = UITheme.build_centered_modal(
		"SPLIT INTO A SEQUEL",
		UITheme.CYAN,
		Vector2i(mini(780, int(viewport_size.x * 0.9)), mini(720, int(viewport_size.y * 0.88)))
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]

	vbox.add_child(_split_dialog_heading("NEW JOURNEY'S NAME"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.text = JourneySplit.default_name(_journey_name)
	UITheme.style_line_edit(name_edit)
	vbox.add_child(name_edit)

	var start_choices: Array = plan["start_choices"]
	var start_pick: OptionButton = null
	if start_choices.size() > 1:
		vbox.add_child(_split_dialog_heading("THE NEW JOURNEY'S START"))
		start_pick = OptionButton.new()
		for start_id: Variant in start_choices:
			start_pick.add_item(
				JourneyData.graph_node_label(nodes, str(start_id), _journey_minigames)
			)
		UITheme.style_option_button(start_pick)
		vbox.add_child(start_pick)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	_fill_split_summary(list, ids, plan)

	var problem_lbl: Label = _split_dialog_line("", UITheme.ERROR_SOFT)
	problem_lbl.visible = false
	vbox.add_child(problem_lbl)

	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", 12)
	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	cancel_btn.custom_minimum_size = Vector2(120, 0)
	UITheme.style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(modal.queue_free)
	button_row.add_child(cancel_btn)
	var split_btn: Button = Button.new()
	split_btn.text = "SPLIT"
	split_btn.custom_minimum_size = Vector2(160, 0)
	UITheme.style_button(split_btn, UITheme.CYAN)
	split_btn.pressed.connect(
		_on_split_confirmed.bind(
			modal, name_edit, start_pick, problem_lbl, ids, canvas_picks, start_choices
		)
	)
	button_row.add_child(split_btn)
	vbox.add_child(button_row)

	add_child(modal)
	name_edit.grab_focus()


# The split dialog's list: how many nodes move, the hand-off cards and endings it makes here, the installed
# sequels that lose an ending, and what happens on SPLIT.
func _fill_split_summary(list: VBoxContainer, ids: Array, plan: Dictionary) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var moving: int = (plan["moving"] as Array).size()
	(
		list
		. add_child(
			_split_dialog_line(
				(
					"%d node%s move%s into the new journey. It continues this one, carries over everything (coins, score, items, flags, counters) and goes straight on from each ending below, and from no other ending."
					% [moving, "" if moving == 1 else "s", "s" if moving == 1 else ""]
				),
				UITheme.WHITE_SOFT
			)
		)
	)
	var hand_offs: Array = plan["hand_offs"]
	if not hand_offs.is_empty():
		list.add_child(_split_dialog_heading("HAND-OFF CARDS MADE HERE"))
		(
			list
			. add_child(
				_split_dialog_line(
					'Each choice below now leads to a storyboard "Continues in <new journey> — <choice>" in this journey, which ends the run. Edit its words afterwards.',
					UITheme.TEXT_HINT
				)
			)
		)
		for hand_off: Dictionary in hand_offs:
			(
				list
				. add_child(
					_split_dialog_line(
						(
							"•  %s  ⇒  %s"
							% [
								JourneySplit.describe_hand_off(hand_off, nodes, _journey_minigames),
								JourneyData.graph_node_label(
									nodes, str(hand_off["entry"]), _journey_minigames
								),
							]
						),
						UITheme.PURPLE_BRIGHT
					)
				)
			)
	var endings: Array = plan["endings"]
	if not endings.is_empty():
		list.add_child(_split_dialog_heading("ENDINGS MADE HERE"))
		list.add_child(
			_split_dialog_line(
				"These nodes lose their way into the moved nodes, so each ends the run here.",
				UITheme.TEXT_HINT
			)
		)
		for ending: Dictionary in endings:
			(
				list
				. add_child(
					_split_dialog_line(
						(
							"•  %s  ⇒  %s"
							% [
								JourneyData.graph_node_label(
									nodes, str(ending["node"]), _journey_minigames
								),
								JourneyData.graph_node_label(
									nodes, str(ending["entry"]), _journey_minigames
								),
							]
						),
						UITheme.PURPLE_BRIGHT
					)
				)
			)
	var losing: Array = JourneySplit.sequels_losing_endings(
		_installed_sequels_of_this_journey(), _moving_endings(ids)
	)
	if not losing.is_empty():
		list.add_child(_split_dialog_heading("INSTALLED SEQUELS THAT LOSE AN ENDING"))
		for sequel: Dictionary in losing:
			(
				list
				. add_child(
					_split_dialog_line(
						(
							'⚠  "%s" continues from %s, which moves into the new journey. It will no longer continue from there.'
							% [
								str(sequel["name"]),
								", ".join(PackedStringArray(sequel["endings"])),
							]
						),
						UITheme.AMBER
					)
				)
			)
	if _journey_finish_node != "" and _moves_rounds_using_default_aftercare(ids):
		(
			list
			. add_child(
				_split_dialog_line(
					"⚠  This journey's default aftercare stays here. Moved rounds without an aftercare link of their own won't offer \"I came\" in the new journey until you set a default aftercare there.",
					UITheme.AMBER
				)
			)
		)
	list.add_child(_split_dialog_heading("ON SPLIT"))
	(
		list
		. add_child(
			_split_dialog_line(
				"This journey is saved first, with any unsaved work. Then the new journey is written beside it, and this journey is saved again without the moved nodes. Ctrl+Z puts the nodes back here; the new journey stays on disk.",
				UITheme.WHITE_SOFT
			)
		)
	)
	var scores_line: Label = _line_about_scores("Splitting")
	if scores_line != null:
		list.add_child(scores_line)


func _split_dialog_heading(text: String) -> Label:
	var heading: Label = Label.new()
	heading.text = text
	UITheme.style_label(heading, UITheme.CYAN, 12, true)
	return heading


func _split_dialog_line(text: String, colour: Color) -> Label:
	var line: Label = Label.new()
	line.text = text
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size = Vector2(120, 0)  # a wrapping Label needs a width, or grows very tall
	UITheme.style_label(line, colour, 12, false)
	return line


# The endings of this journey (JourneySequel.endings_of) among the nodes `ids`.
func _moving_endings(ids: Array) -> Array:
	var selected: Dictionary = JourneySplit.selected_set(_graph_model, ids)
	var journey: Dictionary = {
		"start": str(_graph_model.get("start", "")),
		"nodes": _graph_model.get("nodes", {}),
		"minigames": _journey_minigames,
		"sequel_link": _journey_sequel_link,
	}
	var moving: Array = []
	for ending: Dictionary in JourneySequel.endings_of(journey):
		if selected.has(str(ending["id"])):
			moving.append(ending)
	return moving


# Every installed journey that continues this one, as [{name, sequel_link}]; none for a journey never
# saved, which nothing can continue yet.
func _installed_sequels_of_this_journey() -> Array:
	var sequels: Array = []
	if _journey_id.strip_edges() == "":
		return sequels
	var journeys_dir: String = SettingsService.get_journeys_dir()
	for folder_name: String in DirAccess.get_directories_at(journeys_dir):
		if folder_name.begins_with("."):
			continue  # a staging folder left by an interrupted save or import
		var journey_data: Dictionary = JourneyScanner._read_raw_json(
			journeys_dir.path_join(folder_name)
		)
		if journey_data.is_empty() or JourneyRendition.is_rendition(journey_data):
			continue
		var link: Dictionary = JourneySequel.parse_link(journey_data)
		if JourneySequel.continues(link, str(journey_data.get("JourneyId", "")), _journey_id):
			sequels.append(
				{"name": str(journey_data.get("Name", folder_name)), "sequel_link": link}
			)
	return sequels


# Whether the nodes `ids` hold a round with no aftercare link of its own, which offers "I came" through the
# journey's default aftercare.
func _moves_rounds_using_default_aftercare(ids: Array) -> bool:
	for id: Variant in ids:
		if (
			str(JourneyGraph.node(_graph_model, str(id)).get("type", "")) == "round"
			and JourneyGraph.aftercare_of(_graph_model, str(id)) == ""
		):
			return true
	return false


# Why the new journey can't be called `new_name`, or "" when it can.
func _split_name_problem(new_name: String) -> String:
	if new_name == "":
		return "Give the new journey a name."
	if new_name == _journey_name.strip_edges():
		return "The new journey needs a name of its own."
	var folder_name: String = JourneyData.sanitize_folder_name(new_name)
	if folder_name == _save_folder_name():
		return "That name would save into this journey's own folder. Pick another."
	var folder_abs: String = ProjectSettings.globalize_path(
		SettingsService.get_journeys_dir() + "/" + folder_name
	)
	if DirAccess.dir_exists_absolute(folder_abs):
		return "A journey folder named %s already exists. Pick another name." % folder_name
	return ""


func _on_split_confirmed(
	modal: Control,
	name_edit: LineEdit,
	start_pick: OptionButton,
	problem_lbl: Label,
	ids: Array,
	canvas_picks: Dictionary,
	start_choices: Array
) -> void:
	var new_name: String = name_edit.text.strip_edges()
	var problem: String = _split_name_problem(new_name)
	if problem != "":
		problem_lbl.text = problem
		problem_lbl.visible = true
		return
	var start: String = str(ids[0])
	if start_pick != null and start_pick.selected >= 0:
		start = str(start_choices[start_pick.selected])
	elif not start_choices.is_empty():
		start = str(start_choices[0])
	modal.queue_free()
	_run_split(ids, canvas_picks, start, new_name)


# The split, step by step. A step that fails stops it and says what is where: before the new journey is
# written nothing is split, and this journey is at most saved.
func _run_split(ids: Array, canvas_picks: Dictionary, start: String, new_name: String) -> void:
	if _save_btn.disabled:
		return
	_save_btn.disabled = true
	_reset_save_state()
	# 1. This journey as it is now, unsaved work included, with the save's own dialogs and progress. It
	# stays open: the steps below go on from it.
	_drop_badge_caches()
	var saved: bool = await _do_save(true)
	_drop_badge_caches()
	if not saved:
		_save_btn.disabled = false
		_show_status("Nothing was split: this journey has to be saved first.", true)
		return
	# Up until the split is done, so nothing is edited in between.
	var progress: Control = _create_split_progress_modal()
	add_child(progress)
	var problem: String = ""
	if not _reload_the_saved_journey():
		problem = "This journey was saved, but could not be read back, so nothing was split. Open it again from the catalogue."
	else:
		problem = await _split_the_saved_journey(ids, canvas_picks, start, new_name, progress)
	progress.queue_free()
	_save_btn.disabled = false
	if problem != "":
		_show_save_error_modal(
			"SPLIT NOT FINISHED",
			"The split stopped part way.",
			[
				{
					"cause": "split",
					"item": "Split into a sequel",
					"detail": problem,
					"hint": "",
				}
			]
		)


# Steps 2 and 3, from this journey as just saved and read back: the new journey is built from the saved
# file (JourneySplit) and written beside it, then this journey's file is written again without the moved
# nodes. Returns "" when both are on disk, else what went wrong.
func _split_the_saved_journey(
	ids: Array, canvas_picks: Dictionary, start: String, new_name: String, progress: Control
) -> String:
	var folder: String = _original_journey_folder
	var saved_data: Dictionary = JourneyScanner._read_raw_json(folder)
	if saved_data.is_empty():
		return "This journey was saved, but its file could not be read back. Nothing was split."
	match JourneySplit.can_split_journey(saved_data):
		JourneySplit.REFUSED_LOCKED:
			return "A locked journey can't be split. It is saved; nothing was split."
		JourneySplit.REFUSED_RENDITION:
			return "An old rendition can't be split. Convert it first. Nothing was split."
		JourneySplit.REFUSED_OLD_FORMAT:
			return "This journey was saved in an old format that can't be split. Nothing was split."
	var graph: Dictionary = JourneyGraph.from_json(saved_data.duplicate(true))
	var saved_default_aftercare: String = (
		str(saved_data.get("FinishNode", "")) if bool(saved_data.get("AllowFinish", false)) else ""
	)
	if not (
		JourneySplit
		. check(graph, ids, saved_default_aftercare, JourneySequel.parse_link(saved_data))
		. is_empty()
	):
		return "As saved, the selection can no longer be split. This journey is saved; nothing was split. Select the nodes again and split again."
	var plan: Dictionary = JourneySplit.plan_of(graph, ids)
	var start_choices: Array = plan["start_choices"]
	if not start_choices.has(start) and not start_choices.is_empty():
		start = str(start_choices[0])
	var notes: Array = canvas_picks.get("notes", [])
	var groups: Array = canvas_picks.get("groups", [])
	var sequel: Dictionary = JourneySplit.sequel_journey(
		saved_data, ids, notes, plan, start, JourneyData.new_journey_id(), new_name, groups
	)
	var remainder: Dictionary = JourneySplit.journey_without(
		saved_data, ids, notes, plan, new_name, groups
	)
	var folder_files: Array = _files_in_journey_folder(folder)

	# 2. The new journey.
	_update_modal_label(progress, 'Writing "%s"…' % new_name)
	var sequel_folder_name: String = JourneyData.sanitize_folder_name(new_name)
	var not_written: String = await _write_split_sequel(
		sequel,
		RenditionConverter.copies_a_journey_names(folder_files, sequel),
		folder,
		sequel_folder_name,
		progress
	)
	if not_written != "":
		return "%s This journey is saved as it was; nothing was split." % not_written

	# 3. This journey again, without the moved nodes. The undo step is the journey as it was saved a moment
	# ago, whose paths are good, except that the moved nodes' files are now read from the new journey's
	# folder: below, they leave this one.
	_update_modal_label(progress, "Saving this journey again…")
	var sequel_folder: String = SettingsService.get_journeys_dir() + "/" + sequel_folder_name
	var before_split: Dictionary = _graph_snapshot()
	var nodes_before: Dictionary = before_split["nodes"]
	for id: Variant in ids:
		if nodes_before.has(str(id)):
			nodes_before[str(id)] = JourneySplit.repointed(
				nodes_before[str(id)], folder, sequel_folder
			)
	before_split[SPLIT_UNDO_KEY] = new_name
	if not JourneySeal.write_file(folder + "/journey.json", remainder):
		return (
			'The new journey "%s" was written, but this journey could not be saved again without the moved nodes, so both hold them now. Delete them from one of the two.'
			% new_name
		)
	# What only the moved nodes named is in the new journey now. Left here, a release of this journey, which
	# packs its whole folder, would carry it.
	var folder_abs: String = ProjectSettings.globalize_path(folder)
	for file_name: String in JourneySplit.files_left_behind(
		folder_files, saved_data, remainder, sequel
	):
		DirAccess.remove_absolute(folder_abs.path_join(file_name))
	if not _reload_the_saved_journey():
		return (
			'The new journey "%s" is written and this journey is saved without the moved nodes, but it could not be read back. Open it again from the catalogue.'
			% new_name
		)
	_finish_split(remainder, before_split, plan, new_name)
	return ""


# The files in the content/ and media/ folders of the journey in `folder`, in the shape RenditionConverter
# plans copies in ([{layer, from, to}]), each keeping its name.
func _files_in_journey_folder(folder: String) -> Array:
	var folder_abs: String = ProjectSettings.globalize_path(folder)
	var entries: Array = []
	JourneyPackager._collect_dir(folder_abs, "content", entries)
	JourneyPackager._collect_dir(folder_abs, "media", entries)
	var files: Array = []
	for entry: Dictionary in entries:
		files.append({"layer": 0, "from": str(entry["rel"]), "to": str(entry["rel"])})
	return files


# Writes the new journey `sequel` (its journey.json data) into the journeys folder as `folder_name`, with
# the files `copies` from `from_folder` (video hard-linked where the drive allows, as the converter does).
# It is built aside under the name a save of it would use, so an interrupted split is offered for
# clean-up like an interrupted save (_find_stale_staging_folders), and moved into place only when whole.
# Returns "" once it is in place, else what went wrong.
func _write_split_sequel(
	sequel: Dictionary, copies: Array, from_folder: String, folder_name: String, progress: Control
) -> String:
	var journeys_root: String = SettingsService.get_journeys_dir()
	var final_abs: String = ProjectSettings.globalize_path(journeys_root + "/" + folder_name)
	if DirAccess.dir_exists_absolute(final_abs):
		return "A journey folder named %s already exists." % folder_name
	var staging_abs: String = ProjectSettings.globalize_path(
		journeys_root + "/.~save_" + folder_name
	)
	if DirAccess.dir_exists_absolute(staging_abs):
		JourneyData.delete_dir_recursive(staging_abs)
	DirAccess.make_dir_recursive_absolute(staging_abs)
	var bar: ProgressBar = progress.find_child("Bar", true, false) as ProgressBar
	var not_copied: String = await RenditionConverter.copy_files_into(
		copies, [from_folder], staging_abs, _show_split_progress.bind(bar)
	)
	if not_copied != "":
		return "Could not copy %s into the new journey (drive full?)." % not_copied
	if not JourneySeal.write_file(staging_abs.path_join("journey.json"), sequel):
		JourneyData.delete_dir_recursive(staging_abs)
		return "The new journey's file could not be written."
	if not JourneyPackager._swap_into_place(staging_abs, final_abs):
		JourneyData.delete_dir_recursive(staging_abs)
		return "The new journey's folder could not be created."
	return ""


func _show_split_progress(fraction: float, bar: ProgressBar) -> void:
	if bar != null:
		bar.value = fraction


func _create_split_progress_modal() -> Control:
	var parts: Dictionary = UITheme.build_centered_modal(
		"SPLITTING INTO A SEQUEL", UITheme.CYAN, Vector2i(520, 200)
	)
	var vbox: VBoxContainer = parts["vbox"]
	var step_lbl: Label = Label.new()
	step_lbl.name = "RoundLabel"  # the name _update_modal_label looks for
	UITheme.style_label(step_lbl, UITheme.WHITE_SOFT, 13, false)
	step_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(step_lbl)
	var bar: ProgressBar = ProgressBar.new()
	bar.name = "Bar"
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	vbox.add_child(bar)
	return parts["modal"]


# Puts this journey as it is saved back on screen, in place. After a save that stays in the builder the
# paths it held are of files that save replaced, and the undo history is of them too, so it goes.
func _reload_the_saved_journey() -> bool:
	var folder: String = _original_journey_folder
	var journey: Dictionary = JourneyScanner.parse_graph(folder, folder.get_file())
	if journey.is_empty():
		return false
	_deselect_node()
	_load_graph(journey)
	_name_when_opened = _journey_name.strip_edges()
	_undo_stack.clear()
	_redo_stack.clear()
	_forget_the_audit()
	_drop_badge_caches()
	# The earlier journey's candidates and endings are read again when next asked for.
	_sequel_candidates_read = false
	_sequel_endings_folder = ""
	_refresh_graph()
	_side_renderer.show_journey_info_panel()
	return true


# The split is on disk and this journey is back on screen without the moved nodes: its saved length is
# worked out again, `before_split` becomes the one undo step, and the hand-off cards and new endings are
# selected so the author sees them.
func _finish_split(
	remainder: Dictionary, before_split: Dictionary, plan: Dictionary, new_name: String
) -> void:
	# The length saved a moment ago was of the journey with the moved nodes.
	remainder["EstimatedDurationMs"] = _estimated_duration_ms()
	JourneySeal.write_file(_original_journey_folder + "/journey.json", remainder)
	_undo_stack.append(before_split)
	_redo_stack.clear()
	var made_here: Array = []
	for hand_off: Dictionary in plan["hand_offs"]:
		made_here.append(str(hand_off["id"]))
	for ending: Dictionary in plan["endings"]:
		made_here.append(str(ending["node"]))
	_graph.set_selection(made_here)
	_show_status(
		(
			'Split: "%s" is a new journey of %d node%s that continues this one. This journey is saved with %d hand-off card%s and %d new ending%s (selected). Ctrl+Z puts the nodes back here.'
			% [
				new_name,
				(plan["moving"] as Array).size(),
				"" if (plan["moving"] as Array).size() == 1 else "s",
				(plan["hand_offs"] as Array).size(),
				"" if (plan["hand_offs"] as Array).size() == 1 else "s",
				(plan["endings"] as Array).size(),
				"" if (plan["endings"] as Array).size() == 1 else "s",
			]
		),
		false
	)


# ---------------------------------------------------------------------------
# Transcode modal UI
# ---------------------------------------------------------------------------


func _create_transcode_modal() -> Control:
	var parts: Dictionary = UITheme.build_centered_modal(
		"SAVING JOURNEY", UITheme.PURPLE_BRIGHT, Vector2i(520, 240)
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	modal.name = "TranscodeModal"
	parts["title"].name = "Title"
	# Override the default 12-separation with the transcode modal's looser 14
	# spacing — the progress bar reads more cleanly with extra breathing room.
	vbox.add_theme_constant_override("separation", 14)

	var round_lbl: Label = Label.new()
	round_lbl.name = "RoundLabel"
	round_lbl.text = ""
	UITheme.style_label(round_lbl, UITheme.WHITE_SOFT, 13, false)
	round_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(round_lbl)

	var bar: ProgressBar = ProgressBar.new()
	bar.name = "Bar"
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	var bar_bg: StyleBoxFlat = StyleBoxFlat.new()
	bar_bg.bg_color = UITheme.PURPLE_DARK
	bar.add_theme_stylebox_override("background", bar_bg)
	var bar_fill: StyleBoxFlat = StyleBoxFlat.new()
	bar_fill.bg_color = UITheme.PURPLE_BRIGHT
	bar.add_theme_stylebox_override("fill", bar_fill)
	vbox.add_child(bar)

	var status_lbl: Label = Label.new()
	status_lbl.name = "Status"
	status_lbl.text = "Starting..."
	UITheme.style_label(status_lbl, UITheme.PURPLE_TEXT, 12, false)
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status_lbl)

	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	cancel_btn.custom_minimum_size = Vector2(120, 0)
	UITheme.style_button(cancel_btn, UITheme.MAGENTA)
	cancel_btn.pressed.connect(func() -> void: _transcode_cancel = true)
	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_child(cancel_btn)
	vbox.add_child(btn_row)

	return modal


func _update_modal_round(
	modal: Control, round_num: int, total: int, round_name: String, codec: String, target: String
) -> void:
	if modal == null:
		return
	var lbl: Label = modal.get_node("PanelContainer/VBoxContainer/RoundLabel") as Label
	if lbl == null:
		# Fallback: walk children since we didn't name the intermediate panel/vbox.
		lbl = modal.find_child("RoundLabel", true, false) as Label
	if lbl:
		lbl.text = (
			tr("Round %d / %d — %s  (%s → %s)")
			% [round_num, total, round_name, codec.to_upper(), target]
		)


# Sets the modal's headline to an arbitrary string. _update_modal_round formats a round-specific
# line ("Round 2 / 5 — …"); an image bake isn't a round, so it needs its own label rather than
# faking round numbers.
func _update_modal_label(modal: Control, text: String) -> void:
	if modal == null:
		return
	var lbl: Label = modal.find_child("RoundLabel", true, false) as Label
	if lbl:
		lbl.text = text


func _update_modal_progress(
	modal: Control, progress: float, current_s: float, total_s: float, speed: String
) -> void:
	if modal == null:
		return
	var bar: ProgressBar = modal.find_child("Bar", true, false) as ProgressBar
	if bar:
		bar.value = progress
	var status: Label = modal.find_child("Status", true, false) as Label
	if status:
		var pct: int = int(round(progress * 100.0))
		var cur: String = _format_time(current_s)
		var tot: String = _format_time(total_s) if total_s > 0.0 else "?"
		var spd: String = ("  •  " + speed) if speed != "" else ""
		status.text = "%s / %s  •  %d%%%s" % [cur, tot, pct, spd]


func _format_time(seconds: float) -> String:
	var s: int = int(seconds)
	return "%02d:%02d" % [s / 60, s % 60]


# Updates the modal bar + status line for a byte-based file copy.
func _update_modal_copy(modal: Control, copied: int, total: int) -> void:
	if modal == null:
		return
	var frac: float = (float(copied) / float(total)) if total > 0 else 0.0
	var bar: ProgressBar = modal.find_child("Bar", true, false) as ProgressBar
	if bar:
		bar.value = frac
	var status: Label = modal.find_child("Status", true, false) as Label
	if status:
		status.text = (
			tr("Copying… %d%%  (%s / %s)")
			% [int(round(frac * 100.0)), _format_size(copied), _format_size(total)]
		)


func _format_size(bytes: int) -> String:
	var mb: float = bytes / (1024.0 * 1024.0)
	if mb >= 1024.0:
		return "%.1f GB" % (mb / 1024.0)
	return "%.0f MB" % mb


# Returns the destination filename (relative to abs_dir) for an image. If the
# same source path was already copied during this save, reuses the existing
# destination file rather than copying again. `copied` maps src_path → fname.
func _copy_image_deduped(
	src: String, abs_dir: String, candidate_fname: String, copied: Dictionary
) -> String:
	if src == "":
		return ""
	if copied.has(src):
		return copied[src]
	_copy_file(src, abs_dir + "/" + candidate_fname)
	copied[src] = candidate_fname
	return candidate_fname


# Assigns a source file to the shared content pool for this save. Returns
# {rel, copy, fingerprint}: `rel` is the journey-root-relative pooled path
# (content/m_<fp>.<ext>), `copy` is true only the FIRST time this source is seen —
# the caller does the actual transcode/copy then and skips it on repeats. `ext`
# is the destination extension (mp4 for transcoded video, else the source ext).
# The pending segments join the fingerprint, so the same source cut differently
# by two rounds pools to two files while identical cuts still share one.
# Mirrors JourneyData.plan_media_pool's first-sighting logic with a live map.
func _assign_pooled_media(
	src: String, ext: String, segments: Array = [], variant: String = ""
) -> Dictionary:
	var fp: String = JourneyData.media_fingerprint(src, segments, variant)
	var rel: String = JourneyData.pooled_media_rel(fp, ext, src)
	var is_new: bool = not _pooled_media.has(fp)
	if is_new:
		_pooled_media[fp] = rel
	return {"rel": _pooled_media[fp], "copy": is_new, "fingerprint": fp}


# ── Animated images (GIF) ────────────────────────────────────────────────────


# Converts a GIF into something the runtime can actually display and pools it into content/,
# beside the journey's other A/V. Returns {handled, rel}: handled=false means `src` isn't a GIF and
# the caller should store it its normal way; rel is journey-root-relative, or "" if conversion
# failed outright.
#
# Godot has NO GIF decoder, so a GIF can never ship as-is — an animated one becomes a looping
# H.264, a single-frame one a PNG. `force_static` is for surfaces that accept GIFs but must not
# animate (the journey cover: it sits in the catalogue grid, where N animating cards would cost
# real frames for no gain).
func _store_gif_source(
	src: String, abs_dir: String, cap: Vector2i, force_static: bool = false, modal: Control = null
) -> Dictionary:
	if src == "" or not MediaPoolService.is_animated_source(src):
		return {"handled": false, "rel": ""}

	# Already exactly what the bake would produce (a baked image from a PRIOR save — a baked GIF is
	# now an .mp4)? Pool it verbatim instead of re-encoding. This is the fix for "converts every
	# save": once baked, the source qualifies, so a re-save is a fast copy like the content pool's
	# other .mp4s. force_static wants a still, so it skips this and extracts a frame.
	#
	# The test is is_baked_animation, NOT "is it H.264?" — ordinary clips are H.264 too, and
	# copying those through shipped their audio and their untruncated length.
	if not force_static and MediaPoolService.is_baked_animation(src, cap):
		return {"handled": true, "rel": _pool_small_file(src, abs_dir, "mp4")}

	var animated: bool = not force_static and MediaPoolService.probe_is_animated(src)
	if animated:
		var rel: String = await _bake_gif_pooled(src, abs_dir, cap, true, modal)
		if rel != "":
			return {"handled": true, "rel": rel}
		# A CANCELLED bake is not a failed one: falling back to a still here would quietly hand the
		# author a static image instead of honouring the cancel. Abort the save the same way a
		# failed copy does — surfaced at the caller's next checkpoint.
		if _transcode_cancel:
			_save_aborted = true
			_save_abort_error = {
				"result": {"ok": false, "reason": CAUSE_CANCELLED, "detail": src},
				"item": src.get_file(),
			}
			return {"handled": true, "rel": ""}
		# Genuine failure — fall back to the first frame rather than dropping the image entirely.
		push_warning(
			"JourneyBuilder: animation bake failed for '%s' — using its first frame." % src
		)
	return {"handled": true, "rel": await _bake_gif_pooled(src, abs_dir, cap, false, modal)}


# Stores a journey IMAGE (storyboard background / dialogue line, fork card, cover) and returns its
# journey-root-relative path, or "" when the source is empty or conversion failed.
#
# Two stores, by design: an ordinary image is copied verbatim into media/ (journey images), while a
# GIF is baked into content/ beside the journey's other A/V — it becomes video, and Godot could
# never display it as a GIF anyway. `cap` bounds the bake; `force_static` forbids animating.
func _store_journey_image(
	src: String,
	abs_dir: String,
	abs_media_dir: String,
	file_base: String,
	copied_images: Dictionary,
	cap: Vector2i,
	modal: Control = null,
	force_static: bool = false
) -> String:
	if src == "":
		return ""
	var gif: Dictionary = await _store_gif_source(src, abs_dir, cap, force_static, modal)
	if gif["handled"]:
		return str(gif["rel"])  # already journey-root-relative ("content/…"), or "" if it failed
	var ext: String = src.get_extension().to_lower()
	var f: String = _copy_image_deduped(
		src, abs_media_dir, "%s.%s" % [file_base, ext], copied_images
	)
	return ("media/" + f) if f != "" else ""


# One pooled bake. The size cap joins the fingerprint (see JourneyData.media_fingerprint): the same
# GIF at the same cap pools to one file, at different caps to different files. Returns "" on
# failure, without caching the fingerprint — a retry must not inherit a missing file.
func _bake_gif_pooled(
	src: String, abs_dir: String, cap: Vector2i, animated: bool, modal: Control = null
) -> String:
	var kind: String = "anim" if animated else "still"
	# No segments: an image is never cut — the size cap is what discriminates the pooled file.
	var pool: Dictionary = _assign_pooled_media(
		src, "mp4" if animated else "png", [], "%s:%dx%d" % [kind, cap.x, cap.y]
	)
	if not pool["copy"]:
		return pool["rel"]  # already baked this source+cap during this save

	var dst: String = abs_dir + "/" + str(pool["rel"])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dst).get_base_dir())

	var ok: bool
	if animated:
		# A real encode — drive the same modal the round transcodes use, and honour the same
		# cancel flag, so a long bake shows progress instead of looking like a freeze.
		_update_modal_label(modal, "Converting image: %s" % src.get_file())
		var res: Dictionary = await MediaPoolService.bake_animation(
			src,
			dst,
			cap.x,
			cap.y,
			func(frac: float, cur: float, tot: float, spd: String) -> void:
				_update_modal_progress(modal, frac, cur, tot, spd),
			func() -> bool: return _transcode_cancel
		)
		ok = bool(res["ok"])
		if bool(res["truncated"]):
			_anim_truncated.append(src.get_file())
	else:
		ok = MediaPoolService.extract_first_frame(src, dst, cap.x, cap.y)  # one frame: instant

	if not ok:
		_pooled_media.erase(pool["fingerprint"])
		return ""
	return str(pool["rel"])


# Pools a small file (funscript / axis / vib / boss image) into content/ via the
# synchronous _copy_file, copying only on the first sighting of its source so
# reused assets are stored once. Returns the journey-root-relative pooled path
# ("" for an empty source). `ext_override` sets the pooled file's extension —
# used to keep the channel suffix on axis/vib scripts (e.g. "pitch.funscript");
# falls back to the source's extension when empty. A pending trim writes the
# rebased funscript instead of a verbatim copy (funscript-family files only —
# callers never pass trim for images). A copy failure sets _save_aborted
# (surfaced at the next checkpoint), like the other _copy_file sites.
func _pool_small_file(
	src: String, abs_dir: String, ext_override: String = "", segments: Array = []
) -> String:
	if src == "":
		return ""
	var ext: String = ext_override if ext_override != "" else src.get_extension()
	var pool: Dictionary = _assign_pooled_media(src, ext, segments)
	if pool["copy"]:
		if segments.is_empty():
			_copy_file(src, abs_dir + "/" + pool["rel"])
		else:
			_write_edl_funscript(src, abs_dir + "/" + pool["rel"], segments)
	return pool["rel"]


# Pools a boss timeline's media into content/ and returns the timeline with its paths rewritten to
# pooled rels. Each file is pooled the way its family expects: attack scripts as funscripts, audio
# verbatim, and cue art through the GIF/animation bake — a cue image may be an ANIMATION (the Tier-1
# attack-animation layer), and Godot can't decode GIF, so it can never ship verbatim. The enumeration
# and the rewrite both live in RoundTimeline, so this only has to know how to pool a file.
func _pool_timeline_media(timeline: Dictionary, abs_dir: String, modal: Control) -> Dictionary:
	var mapping: Dictionary = {}
	for entry: Dictionary in RoundTimeline.media_entries(timeline):
		var src: String = str(entry["path"])
		var kind: String = str(entry["kind"])
		if kind == RoundTimeline.MEDIA_FUNSCRIPT:
			mapping[src] = _pool_small_file(src, abs_dir, "funscript")
		elif kind == RoundTimeline.MEDIA_IMAGE:
			var gif: Dictionary = await _store_gif_source(
				src, abs_dir, JourneyData.ANIM_CAP_STORYBOARD, false, modal
			)
			mapping[src] = str(gif["rel"]) if gif["handled"] else _pool_small_file(src, abs_dir)
		else:
			mapping[src] = _pool_small_file(src, abs_dir)
	return RoundTimeline.remap_media(timeline, mapping)


# Pools an override item's funscript bundle into content/ (hash-deduped, funscript-family), rewriting the
# author's source paths to journey-root-relative pooled rels so the saved item — and the .fhj — carry the
# files. Empty channels are dropped. Mirrors the round's per-channel pooling, minus segments (never cut).
func _pool_override_scripts(scripts: Dictionary, abs_dir: String) -> Dictionary:
	var out: Dictionary = {}
	var main_src: String = str(scripts.get("main", ""))
	if main_src != "":
		out["main"] = _pool_small_file(main_src, abs_dir, "funscript")
	var axes_out: Dictionary = {}
	for axis_name: Variant in scripts.get("axes", {}):
		var axis_src: String = str(scripts["axes"][axis_name])
		if axis_src != "":
			axes_out[str(axis_name)] = _pool_small_file(axis_src, abs_dir, "funscript")
	if not axes_out.is_empty():
		out["axes"] = axes_out
	var vibes_out: Dictionary = {}
	for channel: Variant in scripts.get("vibes", {}):
		var vib_src: String = str(scripts["vibes"][channel])
		if vib_src != "":
			vibes_out[str(channel)] = _pool_small_file(vib_src, abs_dir, "funscript")
	if not vibes_out.is_empty():
		out["vibes"] = vibes_out
	return out


# Writes `src` to `dst` with its actions rebuilt from the round's segments — each window cut,
# rebased and laid end to end (JourneyData.edl_funscript_json; other metadata preserved). This
# is the one funscript writer: a trim is a single segment, a loop is a repeated one.
# An unparseable source is copied verbatim instead — storing the full script beats losing it,
# and the video bake proceeds regardless. Failure semantics match _copy_file (sets
# _save_aborted for the next checkpoint).
func _write_edl_funscript(src: String, dst: String, segments: Array) -> void:
	var f: FileAccess = FileAccess.open(src, FileAccess.READ)
	if f == null:
		printerr("JourneyBuilder: cannot read: " + src)
		_save_aborted = true
		_save_abort_error = {
			"result": {"ok": false, "reason": CAUSE_SRC_UNREADABLE, "detail": src},
			"item": src.get_file(),
		}
		return
	var text: String = f.get_as_text()
	f.close()
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK or not (parser.data is Dictionary):
		printerr("JourneyBuilder: funscript unparseable, copying uncut: " + src)
		_copy_file(src, dst)
		return
	var built: Dictionary = JourneyData.edl_funscript_json(parser.data as Dictionary, segments)
	var out_f: FileAccess = FileAccess.open(dst, FileAccess.WRITE)
	if out_f == null:
		printerr("JourneyBuilder: cannot write: " + dst)
		_save_aborted = true
		_save_abort_error = {
			"result": {"ok": false, "reason": CAUSE_DST_UNWRITABLE, "detail": dst},
			"item": dst.get_file(),
		}
		return
	out_f.store_string(JSON.stringify(built))
	out_f.close()


# Builds the pooled extension for a channel script so it keeps the standard
# funscript suffix (content/m_<fp>.<suffix>.<ext>, e.g. ...pitch.funscript).
# `suffix` is the channel's funscript suffix (surge/sway/…/vibe1); falls back to
# the bare source extension when the channel id isn't recognised.
func _channel_pool_ext(suffix: String, src: String) -> String:
	var src_ext: String = src.get_extension()
	if suffix == "" or src_ext == "":
		return src_ext
	return suffix + "." + src_ext


# Synchronous whole-file copy. Use only for small files (funscripts, images) —
# for video use _copy_file_chunked so the main thread doesn't freeze.
#
# On failure (source unreadable or destination unwritable), sets _save_aborted
# and _save_abort_error so the next `if _save_aborted:` checkpoint in the save
# loop can surface a specific error modal. This matches the existing fork-path
# unwind pattern, so callers don't need to inspect the result individually.
func _copy_file(src: String, dst: String) -> void:
	var src_file: FileAccess = FileAccess.open(src, FileAccess.READ)
	if src_file == null:
		printerr("JourneyBuilder: cannot read: " + src)
		_save_aborted = true
		_save_abort_error = {
			"result": {"ok": false, "reason": CAUSE_SRC_UNREADABLE, "detail": src},
			"item": "File copy",
		}
		return
	var bytes: PackedByteArray = src_file.get_buffer(src_file.get_length())
	src_file.close()
	var dst_file: FileAccess = FileAccess.open(dst, FileAccess.WRITE)
	if dst_file == null:
		printerr("JourneyBuilder: cannot write: " + dst)
		_save_aborted = true
		_save_abort_error = {
			"result": {"ok": false, "reason": CAUSE_DST_UNWRITABLE, "detail": dst},
			"item": "File copy",
		}
		return
	dst_file.store_buffer(bytes)
	dst_file.close()


# Returns the next short folder slug for a round and bumps the counter.
# Format: "r" + zero-padded 3-digit index ("r001", "r002", …). Three digits
# comfortably fits any journey (max real-world rounds is well under 1000;
# the format gracefully handles overflow by growing to 4+ digits).
func _next_round_folder_slug() -> String:
	_round_folder_counter += 1
	return "r%03d" % _round_folder_counter


# Streaming file copy for large files (video). Reads/writes in COPY_CHUNK_SIZE
# blocks and yields one frame whenever COPY_FRAME_BUDGET_MS of work has piled
# up — so the window stays responsive and the modal can repaint, without paying
# a full frame-wait per chunk. `progress` (optional) is called as
# progress.call(copied_bytes, total_bytes). Honours the modal's cancel button
# via _transcode_cancel.
#
# Returns a Dictionary describing the outcome:
#   {"ok": true,  "reason": "ok"}
#   {"ok": false, "reason": "src_unreadable", "detail": <path>}
#   {"ok": false, "reason": "dst_unwritable", "detail": <path>}
#   {"ok": false, "reason": "cancelled",      "detail": ""}
# Callers use `reason` to pick a specific error message + remediation hint.
func _copy_file_chunked(src: String, dst: String, progress: Callable = Callable()) -> Dictionary:
	var src_file: FileAccess = FileAccess.open(src, FileAccess.READ)
	if src_file == null:
		printerr("JourneyBuilder: cannot read: " + src)
		return {"ok": false, "reason": CAUSE_SRC_UNREADABLE, "detail": src}
	var dst_file: FileAccess = FileAccess.open(dst, FileAccess.WRITE)
	if dst_file == null:
		printerr("JourneyBuilder: cannot write: " + dst)
		src_file.close()
		return {"ok": false, "reason": CAUSE_DST_UNWRITABLE, "detail": dst}

	var total: int = src_file.get_length()
	var copied: int = 0
	var budget_start: int = Time.get_ticks_msec()

	while copied < total:
		if _transcode_cancel:
			src_file.close()
			dst_file.close()
			return {"ok": false, "reason": CAUSE_CANCELLED, "detail": ""}
		var chunk: PackedByteArray = src_file.get_buffer(COPY_CHUNK_SIZE)
		if chunk.is_empty():
			break
		dst_file.store_buffer(chunk)
		copied += chunk.size()
		if progress.is_valid():
			progress.call(copied, total)
		if Time.get_ticks_msec() - budget_start >= COPY_FRAME_BUDGET_MS:
			await get_tree().process_frame
			budget_start = Time.get_ticks_msec()

	src_file.close()
	dst_file.close()
	return {"ok": true, "reason": "ok"}


# Removes files inside `dir_path` whose extension is in `extensions` but whose
# filename is NOT `keep_filename`. Called after writing a replacement video
# (for funscripts use _delete_stale_l0_files / _delete_stale_axis_files instead).
func _delete_stale_files(dir_path: String, keep_filename: String, extensions: Array) -> void:
	var da: DirAccess = DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var to_delete: PackedStringArray = []
	var fname: String = da.get_next()
	while fname != "":
		if (
			not da.current_is_dir()
			and fname.get_extension().to_lower() in extensions
			and fname != keep_filename
		):
			to_delete.append(dir_path + "/" + fname)
		fname = da.get_next()
	da.list_dir_end()
	for p: String in to_delete:
		DirAccess.remove_absolute(p)


# Like _delete_stale_files but specifically for the L0 (main stroke) funscript.
# Skips files that look like secondary-axis scripts (`*_L1.*`, `*_R0.*`, etc.) or
# vibrator-channel scripts (`*_vib1.*`, `*_vib2.*`) so they are never accidentally
# deleted when the L0 name changes.
func _delete_stale_l0_files(dir_path: String, keep_filename: String) -> void:
	var da: DirAccess = DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var to_delete: PackedStringArray = []
	var fname: String = da.get_next()
	while fname != "":
		if (
			not da.current_is_dir()
			and fname != keep_filename
			and fname.get_extension().to_lower() in JourneyData.FUNSCRIPT_EXTENSIONS
		):
			var stem: String = fname.get_basename()
			var is_secondary: bool = false
			for ax: String in JourneyData.EXTRA_AXES:
				if stem.ends_with("_" + ax):
					is_secondary = true
					break
			if not is_secondary:
				for vk: String in ["_vib1", "_vib2", "_vibe1", "_vibe2"]:
					if stem.ends_with(vk):
						is_secondary = true
						break
			if not is_secondary:
				to_delete.append(dir_path + "/" + fname)
		fname = da.get_next()
	da.list_dir_end()
	for p: String in to_delete:
		DirAccess.remove_absolute(p)


# Removes stale funscript files that belong to a specific secondary axis
# (i.e. `*_AXIS.funscript`) but are not the newly written `keep_filename`.
func _delete_stale_axis_files(dir_path: String, axis: String, keep_filename: String) -> void:
	var da: DirAccess = DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var to_delete: PackedStringArray = []
	var fname: String = da.get_next()
	while fname != "":
		if (
			not da.current_is_dir()
			and fname != keep_filename
			and fname.get_extension().to_lower() in JourneyData.FUNSCRIPT_EXTENSIONS
			and fname.get_basename().ends_with("_" + axis)
		):
			to_delete.append(dir_path + "/" + fname)
		fname = da.get_next()
	da.list_dir_end()
	for p: String in to_delete:
		DirAccess.remove_absolute(p)


# Converts the internal boss-modifier model ({kind, factor, min, max}) into the
# PascalCase form written to journey.json, keeping only the keys each kind uses.
# Removes stale vibrator-channel funscript files for a specific channel key
# (i.e. `*_vib1.funscript`) but are not the newly written `keep_filename`.
func _delete_stale_vib_files(dir_path: String, ch_key: String, keep_filename: String) -> void:
	var da: DirAccess = DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var to_delete: PackedStringArray = []
	var fname: String = da.get_next()
	while fname != "":
		if (
			not da.current_is_dir()
			and fname != keep_filename
			and fname.get_extension().to_lower() in JourneyData.FUNSCRIPT_EXTENSIONS
			and fname.get_basename().ends_with("_" + ch_key)
		):
			to_delete.append(dir_path + "/" + fname)
		fname = da.get_next()
	da.list_dir_end()
	for p: String in to_delete:
		DirAccess.remove_absolute(p)


# ---------------------------------------------------------------------------
# Save error reporting
# ---------------------------------------------------------------------------
#
# Every save problem flows through a "SaveError" Dictionary with this shape:
#   {
#     "cause":  String   – short machine code, see SAVE_ERROR_CAUSES below
#     "item":   String   – user-facing label, e.g. 'Round 3 "Boss Fight"'
#                          or 'Fork 1 → Path "Adventure" → Round 2'
#     "detail": String   – the specific failure (path, error, etc.)
#     "hint":   String   – one-line remediation suggestion
#   }
#
# Pre-save validation collects ALL problems before any file is touched so the
# user sees them in one pass. Mid-save failures (cancel, copy error, transcode
# error) build one SaveError and route through the same modal.


# Returns true if the given source-file path exists on disk. Used by validation
# instead of FileAccess.file_exists so user:// paths and absolute paths both work.
#
# Two callers share these checkers. The SAVE (_collect_presave_issues) always asks the disk. The LIVE
# BADGE pass (_compute_node_warnings, every canvas layout) answers from _badge_exists_cache while
# _badge_pass_active is set — see _drop_badge_caches for when that cache is thrown away.
func _save_source_exists(path: String) -> bool:
	if path == "":
		return false
	if not _badge_pass_active:
		return FileAccess.file_exists(ProjectSettings.globalize_path(path))
	if not _badge_exists_cache.has(path):
		_badge_exists_cache[path] = FileAccess.file_exists(ProjectSettings.globalize_path(path))
	return _badge_exists_cache[path]


# Forgets every cached answer the live badges rely on, so the next layout asks the disk again. Called
# when the app regains focus (files may have been moved in Explorer meanwhile) and around a save (which
# re-points media paths into the journey's pool). Bumping the generation also invalidates the reused
# warnings in _compute_node_warnings, whose signature includes it.
func _drop_badge_caches() -> void:
	_badge_exists_cache.clear()
	_badge_cache_generation += 1


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_drop_badge_caches()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		# The window is closing with the builder open: the work is kept as a draft, not lost.
		if is_node_ready():
			_keep_draft_if_changed()


# Returns an Array of SaveError dicts for all problems found in the graph. An empty array
# means the journey is safe to save.
func _collect_presave_issues() -> Array:
	_badge_pass_active = false  # belt and braces: a save is never answered from the badge cache
	return _collect_presave_issues_graph()


# Journey-level presave checks shared by the tree + graph paths: name present, no rename
# collision with another journey on disk, and the cover image (if any) still exists.
func _collect_journey_meta_issues(issues: Array) -> void:
	var jn: String = _journey_name.strip_edges()
	if jn == "":
		(
			issues
			. append(
				{
					"cause": CAUSE_BAD_NAME,
					"item": "Journey",
					"detail": "Journey name is required.",
					"hint":
					"Enter a name in the Journey Info panel (right-side, no node selected).",
				}
			)
		)
	else:
		# Rename-collision guard. If the folder this save goes to already exists AND it's not the
		# journey we're editing, the swap at the end of save would wipe that other journey's data.
		# Refuse here. (Unrenamed, a journey saves to its own folder: _save_folder_name.)
		var target_journey_dir: String = (
			SettingsService.get_journeys_dir() + "/" + _save_folder_name()
		)
		var target_abs: String = ProjectSettings.globalize_path(target_journey_dir)
		var original_abs: String = ""
		if _original_journey_folder != "":
			original_abs = ProjectSettings.globalize_path(_original_journey_folder)
		if target_abs != original_abs and DirAccess.dir_exists_absolute(target_abs):
			(
				issues
				. append(
					{
						"cause": CAUSE_NAME_COLLISION,
						"item": "Journey",
						"detail": "A journey already exists at: %s" % target_abs,
						"hint":
						"Saving with this name would replace that other journey. Pick a different name, or delete the existing journey from the catalogue first.",
					}
				)
			)
	if _cover_path != "" and not _save_source_exists(_cover_path):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": "Journey cover image",
					"detail": "Cover image no longer exists at: %s" % _cover_path,
					"hint": "Re-drag the cover image into the Journey Info panel, or remove it.",
				}
			)
		)
	# Map backdrops are copied by the save with no check of their own, so a moved file used to
	# abort it mid-way with a generic "File copy" error. Blocks, like the cover.
	for i: int in _map_backdrops.size():
		var bd_src: String = str((_map_backdrops[i] as Dictionary).get("path", ""))
		if bd_src != "" and not _save_source_exists(bd_src):
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item": "Map backdrop %d" % [i + 1],
						"detail": "Backdrop image no longer exists at: %s" % bd_src,
						"hint":
						"Re-drag the backdrop in the Journey Info panel, or remove that layer.",
					}
				)
			)
	# A portrait that has gone missing renders as nothing at play time — a warning, like a setting's
	# background, since the scene still plays.
	for c: Variant in _journey_characters:
		if not (c is Dictionary):
			continue
		var cname: String = str((c as Dictionary).get("name", "")).strip_edges()
		for por: Variant in (c as Dictionary).get("portraits", []):
			if not (por is Dictionary):
				continue
			var por_src: String = str((por as Dictionary).get("path", ""))
			if por_src == "" or _save_source_exists(por_src):
				continue
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item":
						(
							'Character "%s" → %s'
							% [
								cname if cname != "" else "(unnamed)",
								str((por as Dictionary).get("name", "portrait"))
							]
						),
						"detail": "Portrait no longer exists at: %s" % por_src,
						"hint": "Drop the portrait in again in the character editor, or remove it.",
						"warn_only": true,
					}
				)
			)
	_collect_custom_item_issues(issues)


# Custom items must have a name; a modifier must carry at least one effect (a key needs none); an
# item image, if set, must still exist. Blocks save — a nameless/effectless item is unusable.
func _collect_custom_item_issues(issues: Array) -> void:
	for it: Dictionary in _journey_items:
		var iname: String = str(it.get("name", "")).strip_edges()
		var label: String = "Custom item '%s'" % iname if iname != "" else "Custom item"
		if iname == "":
			(
				issues
				. append(
					{
						"cause": CAUSE_ITEM_INVALID,
						"item": "Custom item",
						"detail": "A custom item has no name.",
						"hint": "Give every custom item a name in the Custom Items panel.",
					}
				)
			)
		if (
			str(it.get("category", "modifier")) == "modifier"
			and (it.get("effects", []) as Array).is_empty()
		):
			(
				issues
				. append(
					{
						"cause": CAUSE_ITEM_INVALID,
						"item": label,
						"detail": "This modifier item has no effects — using it would do nothing.",
						"hint": "Add at least one effect, or switch its type to Key.",
					}
				)
			)
		if str(it.get("category", "modifier")) == "override":
			var main_src: String = str((it.get("scripts", {}) as Dictionary).get("main", ""))
			if main_src == "":
				(
					issues
					. append(
						{
							"cause": CAUSE_ITEM_INVALID,
							"item": label,
							"detail":
							"This override item has no main funscript — using it would do nothing.",
							"hint": "Drop a main .funscript into the item editor.",
						}
					)
				)
			elif not _save_source_exists(main_src):
				(
					issues
					. append(
						{
							"cause": CAUSE_MISSING_SOURCE,
							"item": label,
							"detail": "Override funscript no longer exists at: %s" % main_src,
							"hint": "Re-drop the override's main funscript in the item editor.",
						}
					)
				)
		var img: String = str(it.get("image", ""))
		if img != "" and not _save_source_exists(img):
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item": label,
						"detail": "Item image no longer exists at: %s" % img,
						"hint": "Re-add the item image, or remove it.",
					}
				)
			)


# Graph-editor presave validation. Per GRAPH_EDITOR_OVERHAUL.md §10/§12, deep structural
# checks (cycles, unreachable, dangling edges) are deferred to L4 — migrated journeys are
# always valid and full free-form authoring isn't reachable yet. For now: journey meta, at
# least one round node, and the per-round / per-storyboard source checks (reused as-is —
# they read a node's lowercase data dict directly, identical to a tree item).
# Journey-level checks on the settings LIBRARY itself, as opposed to the nodes that point at it.
#
# Both warn rather than block. A setting nobody uses is untidy, not broken, and a background whose
# source has moved still leaves a journey that plays — just without that picture. Refusing to save over
# either would be punishing an author for housekeeping they may be mid-way through.
func _collect_settings_library_issues(issues: Array) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	for setting: Variant in _journey_settings:
		if not (setting is Dictionary):
			continue
		var entry: Dictionary = setting
		var name: String = str(entry.get("name", "")).strip_edges()
		var label: String = 'Setting "%s"' % (name if name != "" else "(unnamed)")

		# Defined but pointed at by nothing. Worth saying because the failure it causes is silent and
		# confusing: the scenes an author MEANT to dress simply play with the journey's own music and no
		# backdrop, which reads as the setting not working rather than as never having been applied.
		if JourneyData.setting_reference_count(nodes, str(entry.get("id", ""))) == 0:
			(
				issues
				. append(
					{
						"cause": CAUSE_SETTING_UNUSED,
						"item": label,
						"detail": "Defined, but no node or storyboard line uses it.",
						"hint": "Pick it on a storyboard, shop, checkpoint or fork — or delete it.",
						"warn_only": true,
					}
				)
			)

		# A source that has moved or been deleted since it was dropped in. Caught here rather than at
		# pooling time, where it would simply store nothing and the background would go blank in play.
		for source: String in JourneyData.settings_media_sources([entry]):
			if FileAccess.file_exists(ProjectSettings.globalize_path(source)):
				continue
			(
				issues
				. append(
					{
						"cause": CAUSE_SETTING_MEDIA_MISSING,
						"item": label,
						"detail": "Cannot find %s." % source.get_file(),
						"hint": "Drop the file in again, or clear the field.",
						"warn_only": true,
					}
				)
			)


func _collect_presave_issues_graph() -> Array:
	var issues: Array = []
	_collect_settings_library_issues(issues)
	_collect_minigame_image_issues(issues, _journey_minigames)
	_collect_style_file_issues(issues, _journey_style)
	_collect_journey_meta_issues(issues)

	var nodes: Dictionary = _graph_model.get("nodes", {})
	var has_round: bool = false
	for id: String in nodes:
		if str((nodes[id] as Dictionary).get("type", "")) == "round":
			has_round = true
			break
	if not has_round:
		(
			issues
			. append(
				{
					"cause": CAUSE_NO_ROUNDS,
					"item": "Journey",
					"detail": "A journey needs at least one round node.",
					"hint": "Add a round from the side panel's ADD NODE row.",
				}
			)
		)

	# Per-type ordinals (shared with GraphView) so "Storyboard 4" in an error points at the node the
	# graph also labels 4.
	var ordinals: Dictionary = JourneyGraph.type_ordinals(nodes)
	for id: String in nodes:
		var n: Dictionary = nodes[id]
		var data: Dictionary = n.get("data", {})
		var ordinal: int = int(ordinals.get(id, 0))
		var before: int = issues.size()
		match str(n.get("type", "")):
			"round":
				_save_check_round(data, "Round %d" % ordinal, issues)
			"storyboard":
				_save_check_storyboard(data, "Storyboard %d" % ordinal, issues)
			"fork":
				_save_check_fork_graph(n, "Fork %d" % ordinal, issues)
			"minigame":
				_save_check_minigame(data, "Mini-game %d" % ordinal, issues)
			"loop_end":
				_save_check_loop(id, data, "Loop %d" % ordinal, issues)
			"loop_start":
				_save_check_loop_start(id, "Loop %d" % ordinal, issues)
		# Any node type can carry a setting, so this sits outside the match — and before the stamp
		# below, so a stale-setting warning navigates to its node like every other issue.
		_save_check_settings(
			n, "%s %d" % [str(n.get("type", "Node")).capitalize(), ordinal], issues
		)
		# Stamp the source node onto everything this node's checks just produced, so its error
		# row in the modal can navigate straight to it on the canvas.
		for k: int in range(before, issues.size()):
			(issues[k] as Dictionary)["node_id"] = id

	_collect_sequel_start_issues(issues, nodes)

	# Structural graph validation (L4): block on graphs the runtime can't cleanly play — a missing
	# start, an edge to a deleted node, a cycle (the DAG walk would loop forever), or an unreachable
	# node. Unreachable nodes block so a saved journey never carries media that's never played (a
	# storage concern): the author must wire the orphan into the flow or delete it before saving.
	for gi: Dictionary in JourneyGraph.validate_graph(
		_graph_model, _journey_finish_node, _sequel_start_nodes()
	):
		var m: Dictionary = _structural_issue_to_presave(gi)
		if not m.is_empty():
			# validate_graph carries the offending node's id (empty for no_start) — thread it
			# through so the row is clickable, same as the per-node checks above.
			var nid: String = str(gi.get("id", ""))
			if nid != "":
				m["node_id"] = nid
			issues.append(m)
	return issues


# A STARTS FROM row whose node was deleted: runs continued from that ending start at START instead, which
# the author should hear about. A warning, not a block: the journey still plays.
func _collect_sequel_start_issues(issues: Array, nodes: Dictionary) -> void:
	for row: Dictionary in JourneySequel.rows_without_their_start(_journey_sequel_link, nodes):
		(
			issues
			. append(
				{
					"cause": CAUSE_SEQUEL_START_GONE,
					"item": "Starts from",
					"detail":
					(
						'The node a run continued from "%s" starts at is gone, so it starts at START.'
						% JourneySequel.row_label(row)
					),
					"hint":
					"Pick another node under STARTS FROM in the journey's info, or clear the row.",
					"warn_only": true,
				}
			)
		)


# Maps one JourneyGraph.validate_graph issue to a presave-issue dict. Returns {} for an unknown kind.
func _structural_issue_to_presave(gi: Dictionary) -> Dictionary:
	match str(gi.get("kind", "")):
		"no_start":
			return {
				"cause": CAUSE_NO_START,
				"item": "Journey",
				"detail": "The journey has no valid start node.",
				"hint": "Reopen the journey, or add a node — the first node becomes the start.",
			}
		"dangling":
			return {
				"cause": CAUSE_DANGLING_EDGE,
				"item": _graph_issue_label(str(gi.get("id", ""))),
				"detail": "A connection points to a node that no longer exists.",
				"hint":
				"Re-wire that connection to a current node — its target may have been deleted.",
			}
		"cycle":
			return {
				"cause": CAUSE_CYCLE,
				"item": _graph_issue_label(str(gi.get("id", ""))),
				"detail": "This node is part of a loop — a journey must flow forward (no cycles).",
				"hint": "Remove the connection that loops back to an earlier node.",
			}
		"unreachable":
			return {
				"cause": CAUSE_UNREACHABLE,
				"item": _graph_issue_label(str(gi.get("id", ""))),
				"detail":
				"This node can't be reached from the start, so it would never play — and its media would bloat the saved journey.",
				"hint": "Connect it into the flow (wire an earlier node to it), or delete it.",
			}
		"aftercare_in_journey":
			return {
				"cause": CAUSE_AFTERCARE_IN_JOURNEY,
				"item": _graph_issue_label(str(gi.get("id", ""))),
				"detail":
				'Its "I came" aftercare link points at a node the journey already plays. Aftercare is the ending, so it has to sit off the journey.',
				"hint":
				"Link this round to aftercare that nothing in the journey leads to, or remove the link.",
			}
		"default_aftercare_in_journey":
			return {
				"cause": CAUSE_AFTERCARE_IN_JOURNEY,
				"item": _graph_issue_label(str(gi.get("id", ""))),
				"detail":
				"This is the journey's default aftercare, but the journey already plays it. Aftercare is the ending, so it has to sit off the journey.",
				"hint":
				"Pick a default aftercare that nothing in the journey leads to (Journey settings → AFTERCARE).",
			}
		"aftercare_rejoins":
			return {
				"cause": CAUSE_AFTERCARE_IN_JOURNEY,
				"item": _graph_issue_label(str(gi.get("id", ""))),
				"detail":
				"This aftercare node leads back into the journey. Aftercare is the ending — it must finish the run, not continue it.",
				"hint": "Remove that connection so the aftercare sequence ends on its own.",
			}
	return {}


# Readable label for a node id, used by the structural validation messages.
func _graph_issue_label(node_id: String) -> String:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if not nodes.has(node_id):
		return "A node"
	var n: Dictionary = nodes[node_id]
	var d: Dictionary = n.get("data", {})
	match str(n.get("type", "")):
		"round":
			var rn: String = str(d.get("name", "")).strip_edges()
			return 'Round "%s"' % rn if rn != "" else "A round"
		"shop":
			var sn: String = str(d.get("title", "")).strip_edges()
			return 'Shop "%s"' % sn if sn != "" else "A shop"
		"storyboard":
			return "A storyboard"
		"fork":
			var fn: String = str(d.get("title", "")).strip_edges()
			return 'Fork "%s"' % fn if fn != "" else "A fork"
		"loop_start":
			return "A Loop Start"
		"loop_end":
			return "A Loop End"
	return "A node"


# Graph fork authoring checks (3c-ii): a fork's choices are its out-edges. Mirrors the tree's
# _save_check_fork — ≥2 choices, a Sacrifice fork needs ≥1 free choice, and each choice needs a
# name (the player sees it on the choice screen). Structural edge validity (cycles / dangling) is
# handled separately by JourneyGraph.validate_graph; cycles are also prevented at wire time.
# Loop End validation (L4). First the PAIRING: the End's loop_to must point at its Loop Start, or it
# can't replay (a broken pair — e.g. the Start was deleted). That one refuses the save.
#
# Then whether the loop can be seen to EXIT, which only warns. A body may branch, and a rule may wait on
# something the player decides (an item they spend), so an exit cannot be proven here in any honest sense;
# the loop's safety limit is what guarantees the player gets out (GameState.LoopCap). The warning is for a
# loop that would only ever leave at that limit: ANY → when no rule can be met; ALL → when any cannot.
# Body = nodes on a path from the Start back to the End; LoopRules.can_be_met reads what it can do. No
# rules ⇒ the body plays once and continues (harmless), so it isn't checked.
func _save_check_loop(loop_id: String, data: Dictionary, ctx: String, issues: Array) -> void:
	var loop_to: String = str(data.get("loop_to", "")).strip_edges()
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var paired: bool = (
		loop_to != ""
		and nodes.has(loop_to)
		and str((nodes[loop_to] as Dictionary).get("type", "")) == "loop_start"
	)
	if not paired:
		(
			issues
			. append(
				{
					"cause": CAUSE_LOOP_UNPAIRED,
					"item": ctx,
					"detail":
					"This Loop End isn't paired with a Loop Start, so it has nothing to replay.",
					"hint":
					"Delete it and drop a fresh Loop from the canvas menu — the pair is created linked.",
				}
			)
		)
		return
	var conds: Array = data.get("loop_conditions", [])
	if conds.is_empty():
		return
	var body: Dictionary = _loop_body_effects(loop_to, loop_id)
	var needs_all: bool = str(data.get("loop_combine", "any")) == "all"
	var out_of_reach: Array = []  # the rules the body cannot be seen to meet, as the warning names them
	for rule: Dictionary in conds:
		if not LoopRules.can_be_met(rule, body):
			out_of_reach.append(LoopRules.plain_label(rule))
	var leaves_only_at_its_limit: bool = (
		not out_of_reach.is_empty() if needs_all else out_of_reach.size() == conds.size()
	)
	if not leaves_only_at_its_limit:
		return
	(
		issues
		. append(
			{
				"cause": CAUSE_LOOP_UNSATISFIABLE,
				"item": ctx,
				"detail":
				(
					"nothing in its body can meet %s, so it will run to its safety limit of %d passes"
					% [" or ".join(PackedStringArray(out_of_reach)), LoopRules.cap_of(data)]
				),
				"hint":
				"Add an 'After N loops' rule, or make a body node set the flag, hand over the item or move the counter the exit waits for.",
				"warn_only": true,
			}
		)
	)


# Whether the save check just warned about a loop that can only end at its safety limit. A build from
# before the limit would never let that loop end, so the journey is stamped as needing 1.0.0.
func _a_loop_leaves_only_at_its_limit() -> bool:
	for issue: Dictionary in _pending_save_warnings:
		if str(issue.get("cause", "")) == CAUSE_LOOP_UNSATISFIABLE:
			return true
	return false


# Loop Start validation: a Start with no Loop End looping back to it is an orphan — it plays as a
# do-nothing passthrough and only clutters the graph. Require a matching End (the pair is created linked,
# so this only trips when the End was deleted).
func _save_check_loop_start(start_id: String, ctx: String, issues: Array) -> void:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	for nid: String in nodes.keys():
		var n: Dictionary = nodes[nid]
		if (
			str(n.get("type", "")) == "loop_end"
			and str((n.get("data", {}) as Dictionary).get("loop_to", "")) == start_id
		):
			return  # paired
	(
		issues
		. append(
			{
				"cause": CAUSE_LOOP_UNPAIRED,
				"item": ctx,
				"detail": "This Loop Start has no Loop End looping back to it.",
				"hint":
				"Delete it, or drop a fresh Loop from the canvas menu for a linked Start + End pair.",
			}
		)
	)


# What the body of a loop can do, in the shape LoopRules.can_be_met reads. Body = nodes reachable from
# loop_to that can also reach the loop (the replayed stretch; a branch that leaves without passing the End
# is a way out, not body).
#
# `counters` is the net change of one pass through EVERY node and choice, which is exact for a body in one
# line. A body that branches is read hopefully instead: any choice may be the one taken, so every change in
# it also counts as one that may happen (`may_raise` / `may_lower`). What USING an item does counts the same
# way, wherever the item came from, since the player may be holding it.
func _loop_body_effects(loop_to: String, loop_id: String) -> Dictionary:
	var nodes: Dictionary = _graph_model.get("nodes", {})
	var forward: Dictionary = JourneyGraph.reachable_ids(_graph_model, loop_to)
	var item_table: Dictionary = _audit_item_table()
	var item_ids: Array = item_table.keys()
	var body: Dictionary = {
		"counters": {},
		"may_raise": {},
		"may_lower": {},
		"flags": {},
		"cleared_flags": {},
		"items": {},
		"taken_items": {},
		"usable_items": {},
		"has_round": false,
		"cannot_tell": false,
	}
	var raised_somewhere: Dictionary = {}
	var lowered_somewhere: Dictionary = {}
	var body_branches: bool = false
	for nid: String in forward.keys():
		if not JourneyGraph.reachable_ids(_graph_model, str(nid)).has(loop_id):
			continue  # not on a path back to the loop → not part of the replayed body
		var n: Dictionary = nodes.get(nid, {})
		var node_data: Dictionary = n.get("data", {})
		_accumulate_loop_effects(node_data, body, raised_somewhere, lowered_somewhere)
		for flag: String in JourneyData.boss_outcome_flags(node_data):
			(body["flags"] as Dictionary)[flag] = true
		for item_id: String in JourneyData.items_given_by_node(n, item_ids):
			(body["items"] as Dictionary)[item_id] = true
		match str(n.get("type", "")):
			"round":
				body["has_round"] = true
				# A quick-time event's rewards are in the mini-game library, not on the round.
				if not RoundTimeline.qte_games_on_node(node_data).is_empty():
					body["cannot_tell"] = true
			"minigame":
				body["cannot_tell"] = true
			"fork":
				body_branches = true
				var spends_what_it_asks: bool = str(node_data.get("resolution", "")) == "sacrifice"
				for e: Dictionary in n.get("out", []):
					_accumulate_loop_effects(e, body, raised_somewhere, lowered_somewhere)
					if spends_what_it_asks and str(e.get("required_item", "")) != "":
						(body["taken_items"] as Dictionary)[str(e["required_item"])] = true
	if body_branches:
		(body["may_raise"] as Dictionary).merge(raised_somewhere)
		(body["may_lower"] as Dictionary).merge(lowered_somewhere)
	for item_id: String in item_table:
		if str((item_table[item_id] as Dictionary).get("kind", "")) != "key":
			(body["usable_items"] as Dictionary)[item_id] = true
		var on_use: Dictionary = JourneyData.item_state_effects(item_table[item_id] as Dictionary)
		for flag: String in on_use["flags"]:
			(body["flags"] as Dictionary)[flag] = true
		for counter: String in on_use["counters"]:
			var moves_up: bool = int((on_use["counters"] as Dictionary)[counter]) > 0
			(body["may_raise" if moves_up else "may_lower"] as Dictionary)[counter] = true
	return body


# Folds one effect-bearing dict (a node's data, or a fork choice edge) into what the body can do:
# set_counters summed (and noted by direction), set_flags / clear_flags / award_item / remove_items unioned.
func _accumulate_loop_effects(
	source: Dictionary,
	body: Dictionary,
	raised_somewhere: Dictionary,
	lowered_somewhere: Dictionary
) -> void:
	var counters: Dictionary = body["counters"]
	var deltas: Dictionary = JourneyData.clean_counter_deltas(source.get("set_counters", {}))
	for counter: String in deltas:
		var delta: int = int(deltas[counter])
		counters[counter] = int(counters.get(counter, 0)) + delta
		if delta > 0:
			raised_somewhere[counter] = true
		elif delta < 0:
			lowered_somewhere[counter] = true
	for flag: Variant in JourneyData.clean_flag_list(source.get("set_flags", [])):
		(body["flags"] as Dictionary)[str(flag)] = true
	for flag: Variant in JourneyData.clean_flag_list(source.get("clear_flags", [])):
		(body["cleared_flags"] as Dictionary)[str(flag)] = true
	var awarded: String = str(source.get("award_item", "")).strip_edges()
	if awarded != "":
		(body["items"] as Dictionary)[awarded] = true
	for taken: Variant in source.get("remove_items", []):
		(body["taken_items"] as Dictionary)[str(taken)] = true


func _save_check_fork_graph(node: Dictionary, ctx: String, issues: Array) -> void:
	var edges: Array = node.get("out", [])
	var fork_audio: String = str((node.get("data", {}) as Dictionary).get("audio", ""))
	if fork_audio != "" and not _save_source_exists(fork_audio):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": ctx,
					"detail": "Fork audio clip no longer exists at: %s" % fork_audio,
					"hint": "Re-add the fork audio, or remove it.",
				}
			)
		)
	if edges.size() < 2:
		(
			issues
			. append(
				{
					"cause": CAUSE_FORK_UNDERFILLED,
					"item": ctx,
					"detail": "Fork has only %d choice(s); needs at least 2." % edges.size(),
					"hint": "Add a second choice in the fork editor.",
				}
			)
		)
	if (
		str((node.get("data", {}) as Dictionary).get("resolution", "choice")) == "sacrifice"
		and not edges.is_empty()
	):
		var has_free: bool = false
		for e: Dictionary in edges:
			if int(e.get("cost", 0)) <= 0 and str(e.get("required_item", "")).strip_edges() == "":
				has_free = true
				break
		if not has_free:
			(
				issues
				. append(
					{
						"cause": CAUSE_FORK_UNDERFILLED,
						"item": ctx,
						"detail":
						"This Sacrifice fork has no free choice — the player could be stuck with no affordable option.",
						"hint":
						"Make at least one choice free: Coin Cost 0 and Required Item None.",
					}
				)
			)
	_save_check_sequel_ticks(node, ctx, issues)
	for ei in edges.size():
		# A missing choice image used to slip through presave and fail deep inside the save instead,
		# as a file-copy abort carrying no node — so the error row couldn't navigate to the fork.
		# Checked up front like storyboard images are, so it lands in the modal as a clickable row.
		var choice_img: String = str((edges[ei] as Dictionary).get("image_path", ""))
		if choice_img != "" and not _save_source_exists(choice_img):
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item": "%s → Choice %d" % [ctx, ei + 1],
						"detail": "Choice image no longer exists at: %s" % choice_img,
						"hint": "Re-drag the choice image in the fork editor, or remove it.",
					}
				)
			)
		if str((edges[ei] as Dictionary).get("name", "")).strip_edges() == "":
			(
				issues
				. append(
					{
						"cause": CAUSE_BAD_NAME,
						"item": "%s → Choice %d" % [ctx, ei + 1],
						"detail": "Choice name is empty.",
						"hint":
						"Give the choice a name in the fork editor (the player sees it on the choice screen).",
					}
				)
			)


# The fork's ONLY WITH A SEQUEL THAT CONTINUES FROM HERE ticks (SERIES_DESIGN.md section 3.9.3). A player
# without the sequel must have a choice left to pick, so a fork with every choice ticked can't be saved. A
# ticked timeout choice saves with a warning: for that player the timer takes another choice at random.
func _save_check_sequel_ticks(node: Dictionary, ctx: String, issues: Array) -> void:
	var fork_data: Dictionary = node.get("data", {})
	var edges: Array = node.get("out", [])
	var nodes: Dictionary = _graph_model.get("nodes", {})
	if JourneySequel.every_choice_needs_sequel(fork_data, edges, nodes):
		(
			issues
			. append(
				{
					"cause": CAUSE_FORK_UNDERFILLED,
					"item": ctx,
					"detail":
					"Every choice is ticked ONLY WITH A SEQUEL THAT CONTINUES FROM HERE, so a player without the sequel would have nothing to pick.",
					"hint": "Untick at least one choice, so every player has a way on.",
				}
			)
		)
	elif JourneySequel.timeout_choice_needs_sequel(fork_data, edges, nodes):
		(
			issues
			. append(
				{
					"cause": CAUSE_FORK_UNDERFILLED,
					"item": ctx,
					"detail":
					(
						"The auto-advance timeout takes Choice %d, which is only offered with a sequel installed. A player without the sequel gets a random choice instead."
						% (int(fork_data.get("timeout_path", -1)) + 1)
					),
					"hint": "Pick another choice under ON AUTO-ADVANCE TIMEOUT.",
					"warn_only": true,
				}
			)
		)


func _save_check_round(round_data: Dictionary, ctx: String, issues: Array) -> void:
	var name: String = (round_data.get("name", "") as String).strip_edges()
	var label: String = '%s "%s"' % [ctx, name] if name != "" else ctx

	# Every segment must be a real window starting inside the content — a start past the end
	# bakes a near-empty video with an empty funscript. The funscript's length is the cheap
	# duration proxy; an out-point past the end is fine (ffmpeg stops at the end). Only the
	# first offender is reported — a ×30 repeat of a bad window would emit thirty copies.
	var segments: Array = JourneyData.normalize_segments(round_data)
	# Read on first need: the funscript is only consulted for a segment that starts past 0, and most
	# rounds have none — this also runs for every round on every canvas layout (the live badges).
	var fs_len: int = -1
	for i: int in segments.size():
		var seg: Dictionary = segments[i]
		var s_in: int = int(seg.get("in_ms", 0))
		var s_out: int = int(seg.get("out_ms", 0))
		var pos: String = "Segment %d" % (i + 1) if segments.size() > 1 else "The trim"
		if s_out > 0 and s_in >= s_out:
			(
				issues
				. append(
					{
						"cause": CAUSE_TRIM_INVALID,
						"item": label,
						"detail":
						(
							"%s starts (%s) at or past its end (%s)."
							% [pos, _audit_mmss(s_in), _audit_mmss(s_out)]
						),
						"hint": "Fix the segment in the round editor, or remove it.",
					}
				)
			)
			break
		if s_in > 0 and fs_len < 0:
			fs_len = int(
				JourneyData.read_funscript_stats(str(round_data.get("funscript_path", ""))).get(
					"length_ms", 0
				)
			)
		if s_in > 0 and fs_len > 0 and s_in >= fs_len:
			(
				issues
				. append(
					{
						"cause": CAUSE_TRIM_INVALID,
						"item": label,
						"detail":
						(
							"%s starts (%s) past the end of the content (%s)."
							% [pos, _audit_mmss(s_in), _audit_mmss(fs_len)]
						),
						"hint": "Lower the segment's start in the round editor, or remove it.",
					}
				)
			)
			break

	# Names are display-only now (see short-folder slug scheme). Any character
	# is fine — only empty names need to be flagged, since the name is the
	# user's identifier for the round in journey.json and the editor.
	if name == "":
		(
			issues
			. append(
				{
					"cause": CAUSE_BAD_NAME,
					"item": ctx,
					"detail": "Round name is empty.",
					"hint": "Give the round a name in the side-panel editor.",
				}
			)
		)

	# Pool round: validate the encounter entries instead of the round's own media
	# (empty by design). The own-media checks below don't apply.
	if str(round_data.get("round_type", "normal")) == "pool":
		_save_check_pool_entries(round_data, label, issues)
		return

	_save_check_encounter(round_data, label, issues)

	# Required: funscript.
	var fs: String = round_data.get("funscript_path", "")
	if fs == "":
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": label,
					"detail": "No funscript file selected.",
					"hint":
					"Drag a .funscript or .json file into the Funscript field for this round.",
				}
			)
		)
	elif not _save_source_exists(fs):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": label,
					"detail": "Funscript file no longer exists at: %s" % fs,
					"hint":
					"The source file may have been moved or deleted. Re-drag it into the editor.",
				}
			)
		)

	# Optional: video.
	var vid: String = round_data.get("video_path", "")
	if vid != "" and not _save_source_exists(vid):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": label,
					"detail": "Video file no longer exists at: %s" % vid,
					"hint":
					"The source file may have been moved or deleted. Re-drag it into the editor or remove the video.",
				}
			)
		)

	# Secondary axis scripts.
	var axis_scripts: Dictionary = round_data.get("axis_scripts", {})
	for axis: String in axis_scripts:
		var p: String = axis_scripts[axis]
		if p != "" and not _save_source_exists(p):
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item": label,
						"detail": "%s axis funscript no longer exists at: %s" % [axis, p],
						"hint": "Re-drag the %s funscript in the Extra Axes section." % axis,
					}
				)
			)

	# Vibrator-channel scripts.
	var vib_scripts: Dictionary = round_data.get("vib_scripts", {})
	for ch_key: String in vib_scripts:
		var p: String = vib_scripts[ch_key]
		if p != "" and not _save_source_exists(p):
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item": label,
						"detail": "%s vibrator funscript no longer exists at: %s" % [ch_key, p],
						"hint":
						"Re-drag the %s funscript in the Vibrator Scripts section." % ch_key,
					}
				)
			)

	# The sound that replaces the video's own.
	var replacement_audio: String = str(round_data.get("replacement_audio", ""))
	if replacement_audio != "" and not _save_source_exists(replacement_audio):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": label,
					"detail": "Replacement audio no longer exists at: %s" % replacement_audio,
					"hint":
					"Re-drag the audio file under NON-GAMEPLAY MODIFIERS, or remove it there.",
				}
			)
		)

	# Boss intro image.
	var boss_image: String = round_data.get("boss_image", "")
	if boss_image != "" and not _save_source_exists(boss_image):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": label,
					"detail": "Boss intro image no longer exists at: %s" % boss_image,
					"hint":
					"Re-drag the boss image in the Boss Round section, or disable boss mode.",
				}
			)
		)

	# (Path-length check used to live here. Removed once round folder names
	# became fixed-length slugs — a round folder is always exactly 4 chars
	# (`rNNN`) and the longest filename inside is `axis_<XY>.funscript` (~22
	# chars), so the only path-length lever left is the journey name itself,
	# which would need to be hundreds of characters to come close to MAX_PATH.)


# Presave validation for a pool round: it needs ≥1 encounter, and each encounter
# needs a video + funscript that still exist on disk (same requirements as a normal
# round, per entry).
func _save_check_pool_entries(round_data: Dictionary, label: String, issues: Array) -> void:
	var entries: Array = round_data.get("pool_entries", [])
	if entries.is_empty():
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": label,
					"detail": "Pool round has no encounters.",
					"hint": "Add at least one encounter (video + funscript) in the round editor.",
				}
			)
		)
		return
	for i: int in entries.size():
		var e: Dictionary = entries[i]
		var ename: String = str(e.get("name", "")).strip_edges()
		var elabel: String = (
			'%s — encounter "%s"' % [label, ename]
			if ename != ""
			else "%s — encounter %d" % [label, i + 1]
		)
		_save_check_pool_source(str(e.get("video_path", "")), "video", elabel, issues)
		_save_check_pool_source(str(e.get("funscript_path", "")), "funscript", elabel, issues)
		_save_check_encounter(e, elabel, issues)


# The boss encounter editor's own checks (RoundTimeline.validate and qte_issues), so an author who has
# closed the editor still hears about them. One warning per encounter, naming the first problem and how
# many there are: each block in the editor carries its own ⚠ with the full list. Warnings only, since
# every one of them still plays, just not as the author meant.
#
# Checked against the length the encounter was last saved for (built_for_ms), because probing the video
# here would run on every canvas layout. An encounter with no length on record skips the checks that
# need one (overlaps, events past the end), as the editor itself does without a clip.
func _save_check_encounter(round_data: Dictionary, label: String, issues: Array) -> void:
	if str(round_data.get("round_type", "normal")) != "boss":
		return
	var raw: Variant = round_data.get("timeline", {})
	if not (raw is Dictionary):
		return
	var timeline: Dictionary = raw
	if (
		(timeline.get("events", []) as Array).is_empty()
		and (timeline.get("segments", []) as Array).is_empty()
	):
		return
	var length_ms: int = maxi(0, int(timeline.get("built_for_ms", 0)))
	var found: Array = RoundTimeline.validate(timeline, length_ms)
	found.append_array(RoundTimeline.qte_issues(timeline, _journey_minigames, length_ms))
	if found.is_empty():
		return
	var first: String = str((found[0] as Dictionary).get("message", ""))
	var detail: String = (
		"Its boss fight has a problem: %s" % first
		if found.size() == 1
		else "Its boss fight has %d problems. The first: %s" % [found.size(), first]
	)
	(
		issues
		. append(
			{
				"cause": CAUSE_ENCOUNTER_ISSUE,
				"item": label,
				"detail": detail,
				"hint": "Open ◆ EDIT BOSS FIGHT: each block marked ⚠ says what is wrong with it.",
				"warn_only": true,
			}
		)
	)


# Flags a single required encounter source (video / funscript): absent, or set but
# missing on disk.
func _save_check_pool_source(path: String, kind: String, elabel: String, issues: Array) -> void:
	if path == "":
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": elabel,
					"detail": "No %s selected." % kind,
					"hint": "Drag a %s into this encounter, or remove it." % kind,
				}
			)
		)
	elif not _save_source_exists(path):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": elabel,
					"detail": "Encounter %s no longer exists at: %s" % [kind, path],
					"hint": "Re-drag the %s or remove this encounter." % kind,
				}
			)
		)


# A node (or storyboard line) pointing at a setting the journey no longer has. Not fatal — the scene
# falls back to whatever image it carried before — but silent, and the author almost certainly meant
# the place to be there. Warns rather than blocks: deleting a setting should not make a journey
# unsaveable, it should tell you what referenced it.
func _node_audit_label(node: Dictionary) -> String:
	return str(node.get("type", "Node")).capitalize()


# A shop arranged with fewer slots than it can offer. The stock beyond the last slot is simply never
# shown — an author decided how many things fit on their shelf, and this reports what that costs rather
# than second-guessing it.
#
# Warns rather than blocks: the shop works, it is just smaller than its configuration suggests, and the
# fix might be either number.
# Built-in items plus this journey's live custom ones — the same set the side panel offers, and for the
# same reason it uses GetBuiltinItemIds rather than GetAllItemIds: a test play leaves this journey's
# items in InventoryService, and counting both would double them.
func _all_known_item_ids() -> Array:
	var ids: Array = []
	for id: String in InventoryService.GetBuiltinItemIds():
		ids.append(str(id))
	for item: Dictionary in _journey_items:
		ids.append(str(item.get("id", "")))
	return ids


# Slots left behind by an edit elsewhere: a fork arranged with four choices that now has two, or a shop
# slot pinned to an item the journey no longer has.
#
# Harmless at runtime — nothing reads a slot with no element — but invisible, and the placed-count on
# the ARRANGE button counts them, so the node reports more arranged than it draws. Warns rather than
# blocks, and never deletes: the choice may be coming back, and an arrangement is work.
func _save_check_stale_layout(node: Dictionary, ctx: String, issues: Array) -> void:
	var data: Dictionary = node.get("data", {})
	if not JourneyData.has_layout(data):
		return

	var live: Dictionary = {}
	for key: String in _layout_keys_for(node):
		live[key] = true

	var stale: Array = []
	for key: Variant in data.get("layout", {}) as Dictionary:
		if not live.has(str(key)):
			stale.append(str(key))

	var orphaned: Array = _orphaned_pins(data)
	var duplicates: Array = _duplicate_pins(data)
	if stale.is_empty() and orphaned.is_empty() and duplicates.is_empty():
		return

	var detail: String = ""
	if not stale.is_empty():
		detail = (
			"%d placed element%s no longer exist%s (%s)."
			% [
				stale.size(),
				"" if stale.size() == 1 else "s",
				"s" if stale.size() == 1 else "",
				", ".join(stale),
			]
		)
	if not orphaned.is_empty():
		if detail != "":
			detail += " "
		detail += (
			"%d slot%s pinned to an item this journey no longer has."
			% [orphaned.size(), "" if orphaned.size() == 1 else "s"]
		)
	if not duplicates.is_empty():
		if detail != "":
			detail += " "
		detail += (
			"%s pinned to an item another slot already claims — only the first is filled."
			% ("A slot is" if duplicates.size() == 1 else "%d slots are" % duplicates.size())
		)

	(
		issues
		. append(
			{
				"cause": CAUSE_LAYOUT_STALE,
				"item": ctx,
				"detail": detail,
				"hint": "Open ARRANGE and remove them, or leave them for when the element returns.",
				"warn_only": true,
			}
		)
	)


# The element keys a node can currently place.
#
# This MIRRORS the element lists in BuilderSidePanel (_checkpoint_layout_elements,
# _fork_layout_elements, _shop_layout_elements) rather than sharing them: those build labelled
# dictionaries with art and pinning data for the editor to draw, and only the keys matter here. The two
# must be changed together — a key added there and not here would be reported as stale the moment it
# was placed, which is a worse failure than the clutter this catches.
func _layout_keys_for(node: Dictionary) -> Array:
	var data: Dictionary = node.get("data", {})
	match str(node.get("type", "")):
		"checkpoint":
			return ["name", "save", "continue"]
		"fork":
			var keys: Array = ["title", "description"]
			for i: int in (node.get("out", []) as Array).size():
				keys.append("choice_%d" % i)
			return keys
		"shop":
			var shop_keys: Array = ["title", "coins", "leave"]
			for i: int in JourneyData.shop_offer_size(data, _all_known_item_ids()):
				shop_keys.append("slot_%d" % i)
			return shop_keys
	return []


# Slots pinned to an item another slot already claims. One item cannot be in two places, so the second
# stays empty — which looks like a bug rather than a duplicate pin unless someone says so.
func _duplicate_pins(data: Dictionary) -> Array:
	var seen: Dictionary = {}
	var duplicates: Array = []
	var layout: Dictionary = data.get("layout", {})
	# Sorted so the same slots are reported run after run. NOT the runtime's order — that walks slot
	# indices, and a string sort puts slot_10 before slot_2 — but this only decides which of a duplicate
	# PAIR gets named, and the pair is the thing worth reporting either way.
	var keys: Array = layout.keys()
	keys.sort()
	for key: Variant in keys:
		var pinned: String = str((layout[key] as Dictionary).get("item", ""))
		if pinned == "":
			continue
		if seen.has(pinned):
			duplicates.append(str(key))
		seen[pinned] = true
	return duplicates


# Shop slots reserved for an item the journey has since dropped. The slot still works — it simply takes
# whatever the shop drew — but it is not doing what its author asked, and nothing on screen says so.
func _orphaned_pins(data: Dictionary) -> Array:
	var known: Array = _all_known_item_ids()
	var orphaned: Array = []
	for key: Variant in data.get("layout", {}) as Dictionary:
		var pinned: String = str(
			((data["layout"] as Dictionary)[key] as Dictionary).get("item", "")
		)
		if pinned != "" and not known.has(pinned):
			orphaned.append(str(key))
	return orphaned


func _save_check_shop_layout(node: Dictionary, ctx: String, issues: Array) -> void:
	var data: Dictionary = node.get("data", {})
	if str(node.get("type", "")) != "shop" or not JourneyData.has_layout(data):
		return
	var offer: int = JourneyData.shop_offer_size(data, _all_known_item_ids())
	var slots: int = 0
	for i: int in offer:
		if not JourneyData.layout_slot(data, "slot_%d" % i).is_empty():
			slots += 1
	if slots >= offer:
		return
	(
		issues
		. append(
			{
				"cause": CAUSE_SHOP_SLOTS_SHORT,
				"item": ctx,
				"detail":
				(
					"Can offer %d item%s but only %d slot%s were placed — the rest never appear."
					% [offer, "" if offer == 1 else "s", slots, "" if slots == 1 else "s"]
				),
				"hint": "Place more slots, or lower the shop's item count.",
				"warn_only": true,
			}
		)
	)


# A mini-game node must play a game that is in the library and can run between rounds. Without one,
# the player would walk onto a node with nothing to do.
func _save_check_minigame(data: Dictionary, ctx: String, issues: Array) -> void:
	var game_id: String = str(data.get("game", ""))
	var definition: Dictionary = MiniGameLibrary.find(_journey_minigames, game_id)
	var detail: String = ""
	if game_id == "":
		detail = "No game picked."
	elif definition.is_empty():
		detail = "Plays a game that is no longer in the journey's mini-game library."
	elif not MiniGameLibrary.HOST_NODE in MiniGameLibrary.KIND_HOSTS[definition["kind"]]:
		detail = "Plays a game that only runs during a boss fight, not between rounds."
	var hint: String = "Pick a game for this node in its side panel, or delete the node."
	if detail == "" and MiniGameLibrary.lacks_its_picture(definition):
		detail = "Plays a Slide Puzzle that has no picture to cut into tiles."
		hint = "Add a PICTURE in the game's editor (JOURNEY INFO → MANAGE MINI-GAMES)."
	if detail == "" and MiniGameLibrary.has_nothing_to_ask(definition):
		detail = "Plays a Quiz with no question that can be asked."
		hint = "Write a question with at least two answers in the game's editor (JOURNEY INFO → MANAGE MINI-GAMES)."
	if detail != "":
		(
			issues
			. append(
				{
					"cause": CAUSE_MINIGAME_INVALID,
					"item": ctx,
					"detail": detail,
					"hint": hint,
				}
			)
		)


func _save_check_settings(node: Dictionary, ctx: String, issues: Array) -> void:
	var data: Dictionary = node.get("data", {})
	var holders: Array = [{"where": ctx, "holder": data}]
	var lines: Array = data.get("lines", [])
	for i: int in lines.size():
		if lines[i] is Dictionary:
			holders.append({"where": "%s line %d" % [ctx, i + 1], "holder": lines[i]})

	for entry: Dictionary in holders:
		var holder: Dictionary = entry["holder"]
		var setting_id: String = str(holder.get("setting", ""))
		if setting_id == "":
			continue
		var setting: Dictionary = JourneyData.setting_by_id(_journey_settings, setting_id)
		if setting.is_empty():
			(
				issues
				. append(
					{
						"cause": CAUSE_SETTING_MISSING,
						"item": str(entry["where"]),
						"detail": "Points at a setting that no longer exists.",
						"hint": "Pick a setting that exists, or clear it to (none).",
						"warn_only": true,
					}
				)
			)
			continue
		var backgrounds: Array = setting.get("backgrounds", [])
		var has_art: bool = false
		for bg: Variant in backgrounds:
			if bg is Dictionary and str((bg as Dictionary).get("path", "")) != "":
				has_art = true
				break
		if not has_art:
			(
				issues
				. append(
					{
						"cause": CAUSE_SETTING_EMPTY,
						"item": str(entry["where"]),
						"detail":
						(
							'Uses setting "%s", which has no background image.'
							% str(setting.get("name", "(unnamed)"))
						),
						"hint": "Add a background to that setting, or clear the reference.",
						"warn_only": true,
					}
				)
			)


# A line can print a counter, {coins}, {score} or {item:Name} (StoryText). A bracketed name that is none
# of those is shown to the player as typed, which is nearly always a misspelling: the save goes through
# and says so.
func _save_check_story_text(lines: Array, ctx: String, issues: Array) -> void:
	var counter_names: Array = JourneyData.counter_names_in_graph(_graph_model)
	for declared: Dictionary in _journey_counters:
		counter_names.append(str(declared.get("name", "")))
	var item_names: Array = []
	for item: Dictionary in _audit_item_table().values():
		item_names.append(str(item.get("name", "")))
	for line_index: int in lines.size():
		if not (lines[line_index] is Dictionary):
			continue
		var text: String = str((lines[line_index] as Dictionary).get("text", ""))
		var unread: Array = StoryText.unread_names(text, counter_names, item_names)
		if unread.is_empty():
			continue
		var detail: String = (
			"line %d shows %s as typed: no counter or item has that name"
			% [line_index + 1, ", ".join(unread)]
		)
		var hint: String = "Write a counter's name, {coins}, {score} or {item:Name} between the brackets."
		var issue: Dictionary = {"cause": CAUSE_STORY_TEXT_UNREAD, "item": ctx, "warn_only": true}
		issue["detail"] = detail
		issue["hint"] = hint
		issues.append(issue)


func _save_check_storyboard(sb_data: Dictionary, ctx: String, issues: Array) -> void:
	# A storyboard must have at least one dialogue line — an empty one has nothing to show or advance
	# through (and would hang under auto-advance). Blocks save; also drives the ⚠ node badge.
	var lines: Array = sb_data.get("lines", [])
	if lines.is_empty():
		(
			issues
			. append(
				{
					"cause": CAUSE_STORYBOARD_EMPTY,
					"item": ctx,
					"detail": "This storyboard has no dialogue lines.",
					"hint": "Add at least one line, or delete the storyboard node.",
				}
			)
		)
	_save_check_story_text(lines, ctx, issues)
	var default_img: String = sb_data.get("image", "")
	if default_img != "" and not _save_source_exists(default_img):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": ctx,
					"detail": "Default image no longer exists at: %s" % default_img,
					"hint": "Re-drag the default image into the storyboard, or remove it.",
				}
			)
		)
	var bgm: String = str(sb_data.get("bgm", ""))
	if bgm != "" and not _save_source_exists(bgm):
		(
			issues
			. append(
				{
					"cause": CAUSE_MISSING_SOURCE,
					"item": ctx,
					"detail": "Background music no longer exists at: %s" % bgm,
					"hint": "Re-add the background music, or remove it.",
				}
			)
		)
	for li in lines.size():
		var line: Dictionary = lines[li]
		var img: String = line.get("image", "")
		if img != "" and not _save_source_exists(img):
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item": "%s, Line %d" % [ctx, li + 1],
						"detail": "Speaker image no longer exists at: %s" % img,
						"hint": "Re-drag the speaker image into this line, or remove it.",
					}
				)
			)
		var aud: String = str(line.get("audio", ""))
		if aud != "" and not _save_source_exists(aud):
			(
				issues
				. append(
					{
						"cause": CAUSE_MISSING_SOURCE,
						"item": "%s, Line %d" % [ctx, li + 1],
						"detail": "Audio clip no longer exists at: %s" % aud,
						"hint": "Re-add the audio for this line, or remove it.",
					}
				)
			)


# ---------------------------------------------------------------------------
# Error modal
# ---------------------------------------------------------------------------


# Shows a centred modal listing one or more SaveError dicts. Closeable via the
# OK button or backdrop. "Copy details" copies a plain-text version of every
# issue to the clipboard so users can paste it into a bug report.
func _show_save_error_modal(title: String, headline: String, errors: Array) -> void:
	if errors.is_empty():
		return

	var parts: Dictionary = UITheme.build_centered_modal(
		title, UITheme.ERROR_SOFT, Vector2i(720, 520)
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	modal.name = "SaveErrorModal"

	var headline_lbl: Label = Label.new()
	headline_lbl.text = headline
	UITheme.style_label(headline_lbl, UITheme.WHITE_SOFT, 13, false)
	headline_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	headline_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(headline_lbl)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	# Clicking a node-specific error closes the modal and locates that node on the canvas —
	# the same affordance the audit report offers. Meta issues carry no node_id and stay static.
	var jump := func(node_id: String) -> void:
		if node_id == "" or not (_graph_model.get("nodes", {}) as Dictionary).has(node_id):
			return
		modal.queue_free()
		if _graph:
			_graph.select_graph_node(node_id)
			_graph.center_on(node_id)

	for err: Dictionary in errors:
		list.add_child(_make_save_error_row(err, jump))

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var copy_btn: Button = Button.new()
	copy_btn.text = "⎘  COPY DETAILS"
	copy_btn.custom_minimum_size = Vector2(160, 0)
	UITheme.style_button(copy_btn, UITheme.PURPLE_MID)
	copy_btn.pressed.connect(
		func() -> void:
			DisplayServer.clipboard_set(_save_errors_to_text(title, errors))
			copy_btn.text = "✓  COPIED"
	)
	btn_row.add_child(copy_btn)

	var ok_btn: Button = Button.new()
	ok_btn.text = "OK"
	ok_btn.custom_minimum_size = Vector2(120, 0)
	UITheme.style_button(ok_btn, UITheme.PURPLE_BRIGHT)
	ok_btn.pressed.connect(func() -> void: modal.queue_free())
	btn_row.add_child(ok_btn)

	add_child(modal)


# Builds one row for a single SaveError dict. The item label is the most
# prominent line; cause+detail explain what; hint suggests a fix.
func _make_save_error_row(err: Dictionary, jump: Callable = Callable()) -> Control:
	var row: PanelContainer = PanelContainer.new()
	var rs: StyleBoxFlat = StyleBoxFlat.new()
	rs.bg_color = UITheme.CARD_BG
	rs.border_color = Color(UITheme.ERROR_SOFT.r, UITheme.ERROR_SOFT.g, UITheme.ERROR_SOFT.b, 0.45)
	rs.border_width_left = 1
	rs.border_width_right = 1
	rs.border_width_top = 1
	rs.border_width_bottom = 1
	rs.content_margin_left = 10
	rs.content_margin_right = 10
	rs.content_margin_top = 8
	rs.content_margin_bottom = 8
	row.add_theme_stylebox_override("panel", rs)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)

	var item_lbl: Label = Label.new()
	item_lbl.text = (err.get("item", "") as String).to_upper()
	UITheme.style_label(item_lbl, UITheme.PURPLE_BRIGHT, 12, true)
	col.add_child(item_lbl)

	var detail_lbl: Label = Label.new()
	detail_lbl.text = err.get("detail", "")
	detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(detail_lbl, UITheme.WHITE_SOFT, 12, false)
	col.add_child(detail_lbl)

	var hint_text: String = err.get("hint", "")
	if hint_text != "":
		var hint_lbl: Label = Label.new()
		hint_lbl.text = "→  " + hint_text
		hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UITheme.style_label(hint_lbl, UITheme.TEXT_HINT, 11, false)
		col.add_child(hint_lbl)

	# A node-specific error becomes a clickable row that locates its node on the canvas (mirrors
	# _audit_finding_row). Journey-meta issues — name, cover, custom items — carry no node_id and
	# stay static. col is IGNORE so the click falls through to the PanelContainer, whose gui_input
	# fires; the child Labels ignore mouse by default.
	var node_id: String = str(err.get("node_id", ""))
	if (
		node_id != ""
		and jump.is_valid()
		and (_graph_model.get("nodes", {}) as Dictionary).has(node_id)
	):
		var locate_lbl: Label = Label.new()
		locate_lbl.text = "↪  Click to locate this node"
		UITheme.style_label(locate_lbl, UITheme.CYAN, 11, false)
		col.add_child(locate_lbl)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		row.tooltip_text = UITheme.wrap_tip("Click to locate this node on the canvas")
		row.gui_input.connect(
			func(ev: InputEvent) -> void:
				if (
					ev is InputEventMouseButton
					and ev.button_index == MOUSE_BUTTON_LEFT
					and ev.pressed
				):
					jump.call(node_id)
		)

	return row


# Serialises a list of SaveErrors into a plain-text block users can paste
# into a bug report. Format mirrors what the modal displays.
func _save_errors_to_text(title: String, errors: Array) -> String:
	var out: String = title + "\n" + "=".repeat(title.length()) + "\n\n"
	for i in errors.size():
		var err: Dictionary = errors[i]
		out += "%d. %s\n" % [i + 1, err.get("item", "")]
		out += "   Cause:  %s — %s\n" % [err.get("cause", ""), err.get("detail", "")]
		var hint: String = err.get("hint", "")
		if hint != "":
			out += "   Hint:   %s\n" % hint
		out += "\n"
	return out


# Builds a one-off SaveError list and shows the modal. Used by mid-save
# failures that produce a single specific error (copy failed, transcode
# failed, journey.json write failed, etc.).
# `node_id`, when known, makes the row clickable — it lands on that node like a presave error.
func _show_save_error_single(
	title: String, cause: String, item: String, detail: String, hint: String, node_id: String = ""
) -> void:
	var err: Dictionary = {"cause": cause, "item": item, "detail": detail, "hint": hint}
	if node_id != "":
		err["node_id"] = node_id
	_show_save_error_modal(title, "Save failed.", [err])


# Maps a _copy_file_chunked result dict to the right save-error modal call.
# `item` is the user-facing label (e.g. 'Round 4 "Boss Fight"' or
# 'Fork → Path A → Round 2 "Reward"'). Files the modal and is otherwise silent
# on success.
func _show_copy_failure_modal(copy_result: Dictionary, item: String, node_id: String = "") -> void:
	match copy_result.get("reason", ""):
		CAUSE_CANCELLED:
			_show_save_error_single(
				"SAVE CANCELLED",
				CAUSE_CANCELLED,
				item,
				"You cancelled the copy while %s was being processed." % item,
				"Press Save again to retry. Nothing on disk was changed.",
				node_id
			)
		CAUSE_SRC_UNREADABLE:
			_show_save_error_single(
				"SAVE FAILED",
				CAUSE_SRC_UNREADABLE,
				item,
				"Source file became unreadable: %s" % copy_result.get("detail", "?"),
				"The file may have been moved, deleted, or its drive disconnected since you opened the editor. Re-drag it into this round and try again.",
				node_id
			)
		CAUSE_DST_UNWRITABLE:
			_show_save_error_single(
				"SAVE FAILED",
				CAUSE_DST_UNWRITABLE,
				item,
				"Could not create the destination file: %s" % copy_result.get("detail", "?"),
				"Check that the journeys folder drive isn't full or write-protected, and that no antivirus is blocking the editor. You can change the journeys folder in Options → Storage Location.",
				node_id
			)
		_:
			_show_save_error_single(
				"SAVE FAILED",
				CAUSE_UNKNOWN_COPY_ERROR,
				item,
				"An unexpected copy failure occurred while processing %s." % item,
				"Try saving again. If the problem persists, check the Godot debug output for details.",
				node_id
			)


# ---------------------------------------------------------------------------
# Stale staging folder recovery
# ---------------------------------------------------------------------------
#
# Save uses a `.~save_<journey_name>` sibling folder for staging (so a mid-save
# failure can be rolled back atomically — see `_on_save_pressed`). On a clean
# save the staging folder is renamed into place; on a clean cancel/failure it
# is deleted. But an unclean exit (app crash, power loss, force-kill) leaves
# the staging folder behind. The catalogue scanner hides it (dot prefix) so
# the user has no in-app way to discover or remove it.
#
# On builder startup we scan for these and offer to clean them up. We show
# the dialog only when there's something to act on — first-time users with
# no leftovers see nothing.


# Returns absolute paths to every `.~save_*` folder currently sitting in the
# journeys root. Empty if nothing to recover.
func _find_stale_staging_folders() -> Array:
	var result: Array = []
	var journeys_abs: String = ProjectSettings.globalize_path(SettingsService.get_journeys_dir())
	var dir: DirAccess = DirAccess.open(journeys_abs)
	if dir == null:
		return result
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if dir.current_is_dir() and entry.begins_with(".~save_"):
			result.append(journeys_abs + "/" + entry)
		entry = dir.get_next()
	dir.list_dir_end()
	return result


# Called once per builder launch via call_deferred. Shows a non-blocking
# dialog when any staging folders are found, with options to delete them or
# leave them in place.
func _check_for_stale_staging_folders() -> void:
	var stale: Array = _find_stale_staging_folders()
	if stale.is_empty():
		return
	_show_stale_staging_dialog(stale)


# Built dynamically (rather than as a static .tscn) since this is a once-in-
# a-blue-moon flow and doesn't justify a scene file. Mirrors the SaveError
# modal style so it feels native.
func _show_stale_staging_dialog(stale: Array) -> void:
	var parts: Dictionary = UITheme.build_centered_modal(
		"UNFINISHED SAVES FOUND", UITheme.AMBER, Vector2i(680, 440)
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]

	var headline: Label = Label.new()
	headline.text = (
		"Found %d leftover save folder%s from a previous session that didn't finish (crash, power loss, or force-quit). They take disk space and are normally safe to delete."
		% [
			stale.size(),
			"s" if stale.size() != 1 else "",
		]
	)
	headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label(headline, UITheme.WHITE_SOFT, 13, false)
	vbox.add_child(headline)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	for path: String in stale:
		# Strip the .~save_ prefix to give the user the human-readable name
		# (it's the journey-folder name that would have resulted).
		var journey_name: String = (path.get_file() as String).substr(len(".~save_"))
		var row: Label = Label.new()
		row.text = "•  %s\n   %s" % [journey_name, path]
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UITheme.style_label(row, UITheme.PURPLE_BRIGHT, 12, false)
		list.add_child(row)

	var recover_hint: Label = Label.new()
	recover_hint.text = "Advanced: to recover one manually, rename its folder to remove the `.~save_` prefix using your file manager. The journey will reappear in the catalogue. Most of the time, just deleting them is fine."
	recover_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(recover_hint, UITheme.TEXT_HINT, 11, false)
	vbox.add_child(recover_hint)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var keep_btn: Button = Button.new()
	keep_btn.text = "KEEP"
	keep_btn.custom_minimum_size = Vector2(140, 0)
	UITheme.style_button(keep_btn, UITheme.PURPLE_MID)
	keep_btn.pressed.connect(func() -> void: modal.queue_free())
	btn_row.add_child(keep_btn)

	var delete_btn: Button = Button.new()
	delete_btn.text = "✕  DELETE ALL"
	delete_btn.custom_minimum_size = Vector2(180, 0)
	UITheme.style_button(delete_btn, UITheme.MAGENTA)
	delete_btn.pressed.connect(
		func() -> void:
			for path: String in stale:
				JourneyData.delete_dir_recursive(path)
			modal.queue_free()
	)
	btn_row.add_child(delete_btn)

	add_child(modal)
