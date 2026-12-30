extends Control

# ---------------------------------------------------------------------------
# EndScreen.gd  –  Journey completion celebration
# Reads stats from GameState / ScoreService and reveals them as a staged
# celebration: the title pops in, a hero score counts up (with a confetti
# burst), stats tally, and the per-round breakdown cascades in.
# ---------------------------------------------------------------------------

const PANEL_HALF_W: int = 440
const BORDER_WIDTH: int = 3
const LOG_INDENT_PX: int = 14  # pixels of left indent per fork-nesting depth
const ROUTE_PANE_HEIGHT: int = 220
# Above everything on this screen, as the cover between nodes is above everything in a run.
const COVER_LAYER: int = 100

const GraphViewScene: PackedScene = preload("res://scenes/graph_view/GraphView.tscn")

@onready var _bg: ColorRect = $Background
@onready var _panel: PanelContainer = $Panel
@onready var _vbox: VBoxContainer = $Panel/VBox
@onready var _title_lbl: Label = $Panel/VBox/TitleLabel
@onready var _journey_lbl: Label = $Panel/VBox/JourneyLabel
@onready var _divider: HSeparator = $Panel/VBox/StatsDivider
@onready var _stats_row: HBoxContainer = $Panel/VBox/StatsRow
@onready var _stat_rounds: Label = $Panel/VBox/StatsRow/StatRounds
@onready var _stat_actions: Label = $Panel/VBox/StatsRow/StatActions
@onready var _stat_time: Label = $Panel/VBox/StatsRow/StatTime
@onready var _score_divider: HSeparator = $Panel/VBox/ScoreDivider
@onready var _score_title: Label = $Panel/VBox/ScoreSection/ScoreTitle
@onready var _round_breakdown: VBoxContainer = $Panel/VBox/ScoreSection/RoundBreakdownContainer
@onready var _total_score_val: Label = $Panel/VBox/ScoreSection/TotalScoreRow/TotalScoreValue
@onready var _back_btn: Button = $Panel/VBox/BackButton

# Built in code: the hero score block + the confetti burst.
var _hero_box: VBoxContainer = null
var _hero_score: Label = null
var _confetti: CPUParticles2D = null

# Route recap (the run's path on the journey map) + high-score flash.
var _split: HBoxContainer = null  # two-column layout: details left, route right
var _route_box: VBoxContainer = null
var _route_view: Control = null  # GraphView in map_mode
var _route_pane: PanelContainer = null
var _hero_caption: Label = null
var _route_caption: Label = null
# A run continued from an earlier journey: the parts of the series it went through before this one
# (RunParts records, earliest first), each part's journey as installed now ({} when it no longer is), and
# the tabs that put one part's map in the route pane (the last tab is this journey).
var _earlier_parts: Array = []
var _earlier_journeys: Array = []
var _route_tabs: HFlowContainer = null
var _route_tab_buttons: Array[Button] = []
# The style of the part of the journey the run ended in, or the app's own where that brings no look. Everything
# on the screen takes its colours and boxes from it as it is built (EndScreenStyle).
var _look: JourneyStyle = null
var _hs_label: Label = null
var _run_rank: int = 0  # 1-based scoreboard rank of this run (0 = off-board)
# Set when the run ended with "I came" ({title, round, total}, from GameLoop — the title is the hold text
# written for that round, else the button label): shown instead of "JOURNEY COMPLETE"; nothing celebrates.
var _gave_in: Dictionary = {}
# "▶ CONTINUE TO …", one for each installed journey that continues the one just finished
# (_add_continue_buttons). Revealed and made clickable with the back button.
var _continue_btns: Array[Button] = []
const MOST_CONTINUE_BUTTONS: int = 3
const PAGE_KICKER_FONT_SIZE: int = 14
const PAGE_NAME_FONT_SIZE: int = 34
const PAGE_SECTION_FONT_SIZE: int = 13
const PAGE_TOTAL_FONT_SIZE: int = 16
# The installed journeys that continue the one just finished from the ending it reached (_sequels_to_offer),
# read once.
var _sequels: Array = []

# Reveal targets — the final values the count-up animations climb to.
var _score_target: int = 0
var _rounds_target: int = 0
var _actions_target: int = 0
var _time_target: int = 0  # seconds


# A run in a styled journey closed the style's cover over its last node before coming here
# (GameLoop._leave_for_the_end_screen). This screen then starts behind a cover of its own, shut from its first
# frame, and opens it with the kind and the sound of the journey's style, as the cover opens on any node. A run
# that came by the app's own fade left no word, and nothing is done.
func _open_the_cover_the_run_closed() -> void:
	if not GameState.has_meta(TransitionStyle.END_SCREEN_COVER_META):
		return
	GameState.remove_meta(TransitionStyle.END_SCREEN_COVER_META)
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = COVER_LAYER
	add_child(layer)
	var cover: ColorRect = ColorRect.new()
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(cover)
	var transition: NodeTransition = NodeTransition.new()
	layer.add_child(transition)
	var no_clip: VideoStreamPlayer = null
	transition.set_up(cover, no_clip)
	transition.dress(_look)
	transition.shut_now()
	var onto_a_playing_clip: bool = false
	await transition.open(onto_a_playing_clip)
	layer.queue_free()


func _ready() -> void:
	UISound.game_complete()
	_look = StyleInEffect.for_shared_display()
	# The run's scene has gone and taken the journey's own sounds with it; the end screen is still the journey's.
	UISound.use_journey_sounds(_look.own_sound_paths, _look.own_sound_levels)
	_apply_layout()
	_apply_theme()
	_build_confetti()
	_populate()
	_back_btn.pressed.connect(_on_back_pressed)
	_maybe_add_save_run_button()
	_sequels = _sequels_to_offer()
	_add_continue_buttons()
	_rank_the_page_buttons()
	# A sequel that goes straight on never reaches here: GameLoop goes into it from the last node
	# (GameLoop._go_straight_into). It comes here only when the player has a run saved in it, and is then
	# offered ▶ CONTINUE TO like any sequel, which asks before replacing that run.
	_open_the_cover_the_run_closed()
	_play_reveal()


func _exit_tree() -> void:
	UISound.use_the_apps_own_sounds()


func _populate() -> void:
	var journey: Dictionary = GameState.Journey
	_gave_in = GameState.get_meta("_run_gave_in", {})
	if GameState.has_meta("_run_gave_in"):
		GameState.remove_meta("_run_gave_in")
	if _gave_in.is_empty():
		_title_lbl.text = "JOURNEY COMPLETE"
	else:
		_title_lbl.text = (
			tr("%s — ROUND %d OF %d")
			% [
				str(_gave_in.get("title", "")).to_upper(),
				int(_gave_in.get("round", 0)),
				int(_gave_in.get("total", 0)),
			]
		)
	_journey_lbl.text = (journey.get("title", "Journey") as String).to_upper()
	if GameState.MiniGameAssisted:
		_journey_lbl.text += "  ·  ASSISTED"
	var restarts: int = int(GameState.get_meta("_run_restarts", 0))
	if GameState.has_meta("_run_restarts"):
		GameState.remove_meta("_run_restarts")
	if restarts > 0:
		_journey_lbl.text += "  ·  " + ScoreboardService.restarted_mark(restarts)
	var strokerless_rounds: int = int(
		GameState.get_meta(ScoreboardService.RUN_STROKERLESS_ROUNDS_META, 0)
	)
	if GameState.has_meta(ScoreboardService.RUN_STROKERLESS_ROUNDS_META):
		GameState.remove_meta(ScoreboardService.RUN_STROKERLESS_ROUNDS_META)
	if strokerless_rounds > 0:
		_journey_lbl.text += "  ·  " + ScoreboardService.strokerless_mark(strokerless_rounds)

	_earlier_parts = RunParts.as_parts(GameState.get_meta(RunParts.END_SCREEN_META, []))
	if GameState.has_meta(RunParts.END_SCREEN_META):
		GameState.remove_meta(RunParts.END_SCREEN_META)

	# Use the actual played rounds from the log (fork paths may differ from
	# the catalogue's top-level round list).
	var log: Array = GameState.GetPlayLog()
	var played_rounds: Array = log.filter(
		func(e: Dictionary) -> bool: return e.get("type", "") == "round"
	)
	var total_actions: int = ScoreService.GetRoundBreakdowns().reduce(
		func(acc: int, b: Dictionary) -> int: return acc + b.get("actions", 0), 0
	)
	var total_ms: int = played_rounds.reduce(
		func(acc: int, e: Dictionary) -> int: return acc + e.get("length_ms", 0) as int, 0
	)

	# Store reveal targets — the labels start at zero and count up to these.
	_score_target = ScoreService.TotalScore
	# The totals are the whole run's: every part of the series it went through, and this one.
	var earlier_totals: Dictionary = RunParts.totals(_earlier_parts)
	_rounds_target = played_rounds.size() + int(earlier_totals["rounds"])
	_actions_target = total_actions + int(earlier_totals["actions"])
	_time_target = (total_ms + int(earlier_totals["length_ms"])) / 1000

	_hero_score.text = "0 PTS"
	_stat_rounds.text = "0 ROUNDS"
	_stat_actions.text = "0 ACTIONS"
	_stat_time.text = "0:00"

	# Scoreboard rank of this run, stashed by GameLoop._record_run. Read once.
	_run_rank = int(GameState.get_meta("_run_rank", 0))
	if GameState.has_meta("_run_rank"):
		GameState.remove_meta("_run_rank")
	if _run_rank == 1:
		_hs_label.text = "★  NEW HIGH SCORE  ★"
	elif _run_rank > 1:
		_hs_label.text = tr("★  HIGH SCORE #%d") % _run_rank

	_populate_route()
	_populate_score()


# Renders the journey graph with this run's path glowing (roads not taken
# ghosted) and the ending marked. A fogged journey stays fogged here: the
# author hid the structure on purpose, and a full reveal at the end handed
# the whole map to anyone who finished once. What shows is everything the
# player has EVER reached in this journey (the catalogue's reveal set) plus
# the usual ghost ring — so a repeat player sees the map grow run by run.
# Map-disabled journeys still reveal in full; the map is off, not fogged.
# Hides the section for empty trails (defensive) or single-node journeys.
#
# A run continued from an earlier journey has a map for each part of the series it went through, behind a
# row of tabs; it opens on this journey's.
func _populate_route() -> void:
	_build_route_tabs()
	_show_route_of_part(_earlier_parts.size())


# One tab per part, the earlier ones first. An earlier part's map is drawn from its journey as it is
# installed now: a part that has been deleted since keeps its rounds in the list and has no map.
func _build_route_tabs() -> void:
	if _earlier_parts.is_empty():
		return
	for part: Dictionary in _earlier_parts:
		var journey: Dictionary = {}
		if DirAccess.dir_exists_absolute(str(part.get("folder", ""))):
			journey = JourneyScanner.parse_graph(
				str(part.get("folder", "")), str(part.get("folder_name", ""))
			)
		_earlier_journeys.append(journey)
		var tab: Button = _add_route_tab(int(part.get("part", 0)), str(part.get("title", "")))
		if journey.is_empty():
			tab.disabled = true
			tab.tooltip_text = (
				tr("%s is no longer installed, so its map can't be shown.")
				% str(part.get("title", ""))
			)
	_add_route_tab(
		RunParts.next_part_number(_earlier_parts), str(GameState.Journey.get("title", ""))
	)
	_route_tabs.visible = true


func _add_route_tab(part_number: int, title: String) -> Button:
	var tab: Button = Button.new()
	tab.text = tr("PART %d") % part_number
	tab.tooltip_text = title
	tab.toggle_mode = true
	HudStyle.style_card_button(
		tab, _look.apps_own_or(UITheme.PURPLE_BRIGHT, _look.accent), _look, 13, 6
	)
	tab.pressed.connect(_show_route_of_part.bind(_route_tab_buttons.size()))
	_route_tabs.add_child(tab)
	_route_tab_buttons.append(tab)
	return tab


# Puts the map of the part at `index` in the route pane: an earlier part's, or (past the last of them) this
# journey's.
func _show_route_of_part(index: int) -> void:
	for tab_index: int in _route_tab_buttons.size():
		_route_tab_buttons[tab_index].set_pressed_no_signal(tab_index == index)
	if index >= _earlier_parts.size():
		_show_route(
			GameState.Journey, GameState.get_meta("_route_trail", []), _all_time_discovered(), true
		)
		return
	var part: Dictionary = _earlier_parts[index]
	_show_route(
		_earlier_journeys[index],
		part.get("route_trail", []),
		ScoreboardService.read_discovered(str(part.get("folder_name", "")))
	)


# Draws `journey`'s graph with `trail` glowing. `discovered` is what a fogged journey shows. `is_this_journey`
# is true for the journey this end screen is for (GameState.Journey), false for an earlier part.
func _show_route(
	journey: Dictionary, trail: Array, discovered: Array, is_this_journey: bool = false
) -> void:
	var nodes: Dictionary = journey.get("nodes", {}) as Dictionary
	# A journey updated since the part was played may have lost nodes the run went through.
	var known_trail: Array = trail.filter(func(node_id: Variant) -> bool: return nodes.has(node_id))
	if known_trail.is_empty() or nodes.size() < 2:
		# Nothing to draw. With no other part to look at the whole section goes; with tabs it stays, empty.
		_route_box.visible = not _earlier_parts.is_empty()
		_route_view.visible = false
		return
	_route_view.visible = true
	# Same graph prep as GameLoop's map viewer: copy the nodes, seed positions
	# for legacy (migrated) journeys that lack them.
	var map_graph: Dictionary = {
		"start": str(journey.get("start", "")),
		"nodes": nodes.duplicate(true),
	}
	# This journey's run left off (or locked) the choices only for players with a sequel they don't have,
	# and so does its route. An earlier part's map shows them all.
	if is_this_journey:
		JourneySequel.map_without_missing_choices(
			map_graph, GameState.get_meta(SequelStart.CHOICES_MISSING_META, {})
		)
	for nid: String in map_graph["nodes"]:
		if not (map_graph["nodes"][nid] as Dictionary).has("pos"):
			GraphLayout.seed_positions(map_graph)
			break
	_route_view.minigame_lookup = MiniGameLibrary.name_lookup(journey.get("minigames", []))
	_route_view.set_graph(map_graph)
	_route_view.set_fog(
		bool(journey.get("map_fog", false)), discovered, int(journey.get("map_fog_reveal", 1))
	)
	_route_view.set_route(known_trail)
	_route_view.set_marker_at(str(known_trail[-1]))
	# Frame the whole structure once the pane has its size.
	_route_view.call_deferred("fit_to_view")


# The persisted discovered set for this journey, unioned with this run's — the run's
# nodes are merged into the scoreboard on the way here, but the union costs nothing
# and doesn't depend on that ordering.
func _all_time_discovered() -> Array:
	var seen: Dictionary = {}
	var folder: String = str(GameState.Journey.get("folder_name", ""))
	if folder != "":
		for nid: Variant in ScoreboardService.read_discovered(folder):
			seen[str(nid)] = true
	for nid: Variant in GameState.DiscoveredNodes():
		seen[str(nid)] = true
	return seen.keys()


# Wraps `row` in a MarginContainer with `depth * LOG_INDENT_PX` of left padding.
# Returns `row` unchanged when depth is 0 to avoid an extra node allocation.
func _indent_row(row: Control, depth: int) -> Control:
	if depth == 0:
		return row
	var mc: MarginContainer = MarginContainer.new()
	mc.add_theme_constant_override("margin_left", depth * LOG_INDENT_PX)
	mc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mc.add_child(row)
	return mc


func _populate_score() -> void:
	# GDScript-side round names, populated by GameLoop._on_round_ended.
	var round_names: PackedStringArray = (
		GameState.get_meta("_round_names", PackedStringArray()) as PackedStringArray
	)
	_total_score_val.text = str(ScoreService.TotalScore) + tr(" PTS")
	# A run continued from an earlier journey lists every part of the series it went through, each under
	# its own heading with its rounds numbered from 1; a run that began here has no headings.
	for part: Dictionary in _earlier_parts:
		_round_breakdown.add_child(
			_make_part_heading(int(part.get("part", 0)), str(part.get("title", "")))
		)
		_add_part_rows(
			part.get("play_log", []),
			part.get("rounds", []),
			PackedStringArray(part.get("round_names", []))
		)
	if not _earlier_parts.is_empty():
		_round_breakdown.add_child(
			_make_part_heading(
				RunParts.next_part_number(_earlier_parts), str(GameState.Journey.get("title", ""))
			)
		)
	_add_part_rows(GameState.GetPlayLog(), ScoreService.GetRoundBreakdowns(), round_names)


# "PART 2  ·  <TITLE>" above a part's rounds.
func _make_part_heading(part_number: int, title: String) -> Control:
	var heading: Label = Label.new()
	heading.text = tr("PART %d") % part_number + "  ·  " + title.to_upper()
	if not _is_a_page():
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_color_override("font_color", _look.accent_words(UITheme.PURPLE_BRIGHT))
	heading.add_theme_font_size_override("font_size", 15)
	return heading


# One part's rows: its forks, rounds and mini-games in the order played. `breakdowns` holds a round's
# numbers for each round that was not skipped; `round_names` a name for each round.
func _add_part_rows(play_log: Array, breakdowns: Array, round_names: PackedStringArray) -> void:
	var round_num: int = 0  # 1-based counter across the part's rounds
	var bd_idx: int = 0  # index into breakdowns (one per round in log order)

	for entry: Dictionary in play_log:
		match entry.get("type", ""):
			# ── Fork-choice header ────────────────────────────────────────────
			"fork_choice":
				var depth: int = entry.get("depth", 0) as int
				var fork_title: String = entry.get("fork_title", "")
				var path_name: String = entry.get("path_name", "")

				var sep: HSeparator = HSeparator.new()
				var sep_s: StyleBoxFlat = StyleBoxFlat.new()
				sep_s.bg_color = Color(
					UITheme.MAGENTA.r, UITheme.MAGENTA.g, UITheme.MAGENTA.b, 0.35
				)
				sep_s.content_margin_top = 1
				sep_s.content_margin_bottom = 1
				sep.add_theme_stylebox_override(
					"separator", EndScreenStyle.divider_box(_look, sep_s)
				)
				_round_breakdown.add_child(_indent_row(sep, depth))

				var hdr: HBoxContainer = HBoxContainer.new()
				hdr.add_theme_constant_override("separation", 8)
				hdr.alignment = _row_alignment()
				var icon_lbl: Label = Label.new()
				icon_lbl.text = "⑂"
				icon_lbl.add_theme_color_override("font_color", _look.accent_words(UITheme.MAGENTA))
				icon_lbl.add_theme_font_size_override("font_size", 16)
				hdr.add_child(icon_lbl)
				var hdr_lbl: Label = Label.new()
				if fork_title != "":
					hdr_lbl.text = "%s  →  %s" % [fork_title.to_upper(), path_name.to_upper()]
				else:
					hdr_lbl.text = tr("FORK  →  %s") % path_name.to_upper()
				hdr_lbl.add_theme_color_override("font_color", _look.accent_words(UITheme.MAGENTA))
				hdr_lbl.add_theme_font_size_override("font_size", 13)
				hdr_lbl.uppercase = true
				hdr.add_child(hdr_lbl)
				_round_breakdown.add_child(_indent_row(hdr, depth))

			# ── Round row ─────────────────────────────────────────────────────
			"round":
				var depth: int = entry.get("depth", 0) as int
				round_num += 1
				# A skipped round banked no score, so it has no breakdown of its own; taking one here
				# would give it the next round's numbers and shift every round after it.
				var was_skipped: bool = bool(entry.get("skipped", false))
				var breakdown: Dictionary = {}
				if not was_skipped and bd_idx < breakdowns.size():
					breakdown = breakdowns[bd_idx]
					bd_idx += 1

				var row: HBoxContainer = HBoxContainer.new()
				row.add_theme_constant_override("separation", 20)
				# Centre the row's content as a cluster rather than spreading the
				# name hard-left and the stats hard-right across the panel width.
				row.alignment = _row_alignment()

				var name_lbl: Label = Label.new()
				# Round name comes from the GDScript-side log (set in GameLoop). Falls back
				# to the C# play-log entry, then to a numeric placeholder.
				var rname: String = ""
				if (round_num - 1) < round_names.size():
					rname = round_names[round_num - 1]
				if rname == "":
					rname = entry.get("name", "") as String
				if rname == "":
					rname = "Round %d" % round_num
				# A skipped round keeps its place in the route and says so, rather than being
				# hidden — the run should stay honest about what was actually played.
				name_lbl.text = (
					"R%d  %s%s"
					% [round_num, rname.to_upper(), "   ⏭ SKIPPED" if was_skipped else ""]
				)
				name_lbl.add_theme_color_override(
					"font_color",
					_look.quiet_words(UITheme.TEXT_HINT) if was_skipped else _look.text
				)
				name_lbl.add_theme_font_size_override("font_size", 17)
				if _is_a_page():
					# The name takes the room, so the round's numbers line up down the right.
					name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					name_lbl.clip_text = true
					name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

				var time_lbl: Label = Label.new()
				var secs: int = (entry.get("length_ms", 0) as int) / 1000
				time_lbl.text = _fmt(secs)
				time_lbl.add_theme_color_override(
					"font_color", _look.quiet_words(UITheme.PURPLE_TEXT)
				)
				time_lbl.add_theme_font_size_override("font_size", 15)

				var act_lbl: Label = Label.new()
				act_lbl.text = tr("%d ACTIONS") % breakdown.get("actions", 0)
				act_lbl.add_theme_color_override(
					"font_color", _look.quiet_words(UITheme.PURPLE_TEXT)
				)
				act_lbl.add_theme_font_size_override("font_size", 15)

				var detail_lbl: Label = Label.new()
				detail_lbl.text = (
					tr("%dS %dM %dL")
					% [
						breakdown.get("small", 0),
						breakdown.get("medium", 0),
						breakdown.get("large", 0)
					]
				)
				detail_lbl.add_theme_color_override(
					"font_color", _look.quiet_words(UITheme.PURPLE_TEXT)
				)
				detail_lbl.add_theme_font_size_override("font_size", 15)

				var pts_lbl: Label = Label.new()
				pts_lbl.text = str(breakdown.get("score", 0)) + tr(" PTS")
				pts_lbl.add_theme_color_override("font_color", _look.accent_words(UITheme.MAGENTA))
				pts_lbl.add_theme_font_size_override("font_size", 17)

				row.add_child(name_lbl)
				# A round played again from its start after a device dropped says so on its own line, in
				# its own colour so it is not read past.
				var restarted_mark: String = ScoreboardService.restarted_round_mark(
					int(entry.get("restarts", 0))
				)
				if restarted_mark != "":
					var restarted_lbl: Label = Label.new()
					restarted_lbl.text = restarted_mark
					restarted_lbl.add_theme_color_override(
						"font_color", _look.meaning_words(UITheme.AMBER)
					)
					restarted_lbl.add_theme_font_size_override("font_size", 15)
					row.add_child(restarted_lbl)
				row.add_child(time_lbl)
				row.add_child(act_lbl)
				row.add_child(detail_lbl)
				row.add_child(pts_lbl)
				_round_breakdown.add_child(_indent_row(row, depth))

			# ── Mini-game row ─────────────────────────────────────────────────
			"minigame":
				_round_breakdown.add_child(
					_indent_row(_make_minigame_row(entry), entry.get("depth", 0) as int)
				)


# A mini-game in the route: its name, and the tier it ended on.
func _make_minigame_row(entry: Dictionary) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = _row_alignment()
	var icon_lbl: Label = Label.new()
	icon_lbl.text = "◆"
	icon_lbl.add_theme_color_override("font_color", _look.meaning_words(UITheme.MINIGAME))
	icon_lbl.add_theme_font_size_override("font_size", 16)
	row.add_child(icon_lbl)
	var result_lbl: Label = Label.new()
	var tier: String = str(entry.get("tier", ""))
	result_lbl.text = str(entry.get("name", "")).to_upper()
	if tier != "":
		result_lbl.text += "  →  " + tier.to_upper()
	result_lbl.add_theme_color_override("font_color", _look.meaning_words(UITheme.MINIGAME))
	result_lbl.add_theme_font_size_override("font_size", 15)
	row.add_child(result_lbl)
	return row


# ---------------------------------------------------------------------------
# Reveal — the staged celebration
# ---------------------------------------------------------------------------


# Hides every revealable element, then animates them in one stage at a time.
func _play_reveal() -> void:
	# Start everything hidden.
	for node: CanvasItem in [
		_title_lbl,
		_journey_lbl,
		_hero_box,
		_divider,
		_stats_row,
		_route_box,
		_score_divider,
		_score_title,
		_back_btn,
	]:
		node.modulate.a = 0.0
	for row: Node in _round_breakdown.get_children():
		(row as CanvasItem).modulate.a = 0.0
	_back_btn.disabled = true  # not clickable until the reveal finishes
	for continue_btn: Button in _continue_btns:
		continue_btn.modulate.a = 0.0
		continue_btn.disabled = true

	# Let the container layout settle (so scale pivots are correct) and give the
	# scene-transition fade a moment to clear before the celebration begins.
	await get_tree().process_frame
	await get_tree().create_timer(0.25).timeout
	_title_lbl.pivot_offset = _title_lbl.size / 2.0

	# 1. Title — fade + pop.
	_title_lbl.scale = Vector2(0.8, 0.8)
	var t1: Tween = create_tween().set_parallel()
	t1.tween_property(_title_lbl, "modulate:a", 1.0, 0.35)
	t1.tween_property(_title_lbl, "scale", Vector2.ONE, 0.45).set_ease(Tween.EASE_OUT).set_trans(
		Tween.TRANS_BACK
	)
	await t1.finished

	# 2. Journey name.
	var t2: Tween = create_tween()
	t2.tween_property(_journey_lbl, "modulate:a", 1.0, 0.25)
	await t2.finished

	# 3. Hero score — fade the block in while the number counts up.
	var t3: Tween = create_tween().set_parallel()
	t3.tween_property(_hero_box, "modulate:a", 1.0, 0.2)
	(
		t3
		. tween_method(
			func(v: float) -> void: _hero_score.text = tr("%d PTS") % int(v),
			0.0,
			float(_score_target),
			1.1
		)
		. set_ease(Tween.EASE_OUT)
		. set_trans(Tween.TRANS_CUBIC)
	)
	await t3.finished
	_hero_score.text = tr("%d PTS") % _score_target

	# Confetti + a punchy pop on the final number. A run ended with "I came" gets the pop, not the party.
	if _gave_in.is_empty():
		_confetti.restart()
	_hero_score.pivot_offset = _hero_score.size / 2.0
	var t3b: Tween = create_tween()
	t3b.tween_property(_hero_score, "scale", Vector2(1.12, 1.12), 0.12)
	t3b.tween_property(_hero_score, "scale", Vector2.ONE, 0.20).set_ease(Tween.EASE_OUT).set_trans(
		Tween.TRANS_BACK
	)

	# 3b. High-score flash — pops in under the hero score when the run ranked,
	# with a second confetti burst for a new best.
	if _run_rank > 0:
		_hs_label.modulate.a = 0.0
		_hs_label.visible = true
		await get_tree().process_frame  # let it get a size for the pivot
		_hs_label.pivot_offset = _hs_label.size / 2.0
		_hs_label.scale = Vector2(0.6, 0.6)
		if _run_rank == 1:
			_confetti.restart()
		UISound.game_complete()
		var t_hs: Tween = create_tween().set_parallel()
		t_hs.tween_property(_hs_label, "modulate:a", 1.0, 0.2)
		(
			t_hs
			. tween_property(_hs_label, "scale", Vector2.ONE, 0.35)
			. set_ease(Tween.EASE_OUT)
			. set_trans(Tween.TRANS_BACK)
		)
		await t_hs.finished

	# 4. Stats — fade in, then tally each value up.
	var t4: Tween = create_tween().set_parallel()
	t4.tween_property(_divider, "modulate:a", 1.0, 0.25)
	t4.tween_property(_stats_row, "modulate:a", 1.0, 0.25)
	await t4.finished
	var t5: Tween = create_tween().set_parallel()
	t5.tween_method(
		func(v: float) -> void: _stat_rounds.text = tr("%d ROUNDS") % int(v),
		0.0,
		float(_rounds_target),
		0.5
	)
	t5.tween_method(
		func(v: float) -> void: _stat_actions.text = tr("%d ACTIONS") % int(v),
		0.0,
		float(_actions_target),
		0.6
	)
	t5.tween_method(
		func(v: float) -> void: _stat_time.text = _fmt(int(v)), 0.0, float(_time_target), 0.6
	)
	await t5.finished

	# 4b. Route recap — the map fades in framed on the whole journey, the
	# taken path glowing and the roads not taken ghosted.
	if _route_box.visible:
		_route_view.fit_to_view()
		var t_route: Tween = create_tween()
		t_route.tween_property(_route_box, "modulate:a", 1.0, 0.35)
		await t_route.finished

	# 5. Score section header, then cascade the breakdown rows.
	var t6: Tween = create_tween().set_parallel()
	t6.tween_property(_score_divider, "modulate:a", 1.0, 0.25)
	t6.tween_property(_score_title, "modulate:a", 1.0, 0.25)
	await t6.finished
	var rows: Array = _round_breakdown.get_children()
	for i: int in rows.size():
		create_tween().tween_property(rows[i], "modulate:a", 1.0, 0.22).set_delay(i * 0.05)
	if not rows.is_empty():
		await get_tree().create_timer(0.22 + rows.size() * 0.05).timeout

	# 6. Back button.
	_back_btn.disabled = false
	create_tween().tween_property(_back_btn, "modulate:a", 1.0, 0.25)
	for continue_btn: Button in _continue_btns:
		continue_btn.disabled = false
		create_tween().tween_property(continue_btn, "modulate:a", 1.0, 0.25)


# Builds the confetti burst — a one-shot rain of theme-coloured squares fired
# from above the screen when the hero score lands.
func _build_confetti() -> void:
	_confetti = CPUParticles2D.new()
	_confetti.emitting = false
	_confetti.one_shot = true
	_confetti.amount = 90
	_confetti.lifetime = 2.6
	_confetti.explosiveness = 0.35
	_confetti.direction = Vector2(0, 1)
	_confetti.spread = 35.0
	_confetti.gravity = Vector2(0, 430)
	_confetti.initial_velocity_min = 140.0
	_confetti.initial_velocity_max = 280.0
	_confetti.angular_velocity_min = -260.0
	_confetti.angular_velocity_max = 260.0
	_confetti.scale_amount_min = 5.0
	_confetti.scale_amount_max = 11.0
	_confetti.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE

	# Distinct theme colours — constant interpolation gives crisp confetti hues.
	var grad: Gradient = Gradient.new()
	grad.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	grad.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75])
	grad.colors = PackedColorArray(
		[
			UITheme.PURPLE_BRIGHT,
			UITheme.MAGENTA,
			UITheme.CYAN,
			UITheme.AMBER,
		]
	)
	_confetti.color_initial_ramp = grad

	add_child(_confetti)

	# Emit along a wide strip just above the top edge so confetti rains down.
	var vp: Vector2 = get_viewport_rect().size
	_confetti.position = Vector2(vp.x * 0.5, -20.0)
	_confetti.emission_rect_extents = Vector2(vp.x * 0.5, 8.0)


func _fmt(total_seconds: int) -> String:
	var h: int = total_seconds / 3600
	var m: int = (total_seconds % 3600) / 60
	var s: int = total_seconds % 60
	return "%d:%02d:%02d" % [h, m, s] if h > 0 else "%d:%02d" % [m, s]


func _on_back_pressed() -> void:
	_stop_taking_presses()
	Transition.change_scene("res://scenes/journey_select/JourneySelect.tscn")


# The screen is leaving. The fade that follows blocks the mouse but not the keyboard, so a second button
# pressed during it would still act: start a sequel on the way to the catalogue, or start two.
func _stop_taking_presses() -> void:
	_back_btn.disabled = true
	for continue_btn: Button in _continue_btns:
		continue_btn.disabled = true


# ── Continuing into a sequel ─────────────────────────────────────────────────
# A journey that was played to its end hands over to the journeys that continue it: each installed
# sequel gets a button above the back button, as the screen's main action. One press starts the sequel
# with what its author chose to carry over from this run (SequelStart).


# The installed sequels of the journey just finished that this screen offers, by title: those that
# continue from the ending this run reached (SequelStart.sequels_following). None for a run that ended
# with "I came" (it is not a finished run, so a sequel would start from an older one) or for a journey
# with no id (a randomized run); a sequel this version of the app cannot play is left out (its own page
# says why).
func _sequels_to_offer() -> Array:
	if not _gave_in.is_empty():
		return []
	var finished_id: String = str(GameState.Journey.get("journey_id", ""))
	if finished_id == "":
		return []
	# This run's record, kept as it finished (GameLoop._capture_completion_carryover); the journey just
	# played is the earlier journey as installed.
	var finished_run: Dictionary = JourneySaveService.read_carryover(finished_id)
	var following: Array = SequelStart.sequels_following(
		finished_id, SettingsService.get_journeys_dir(), finished_run, GameState.Journey
	)
	return following.filter(
		func(sequel: Dictionary) -> bool:
			return UpdateService.app_meets(str(sequel.get("min_version", "")))
	)


# Adds "▶ CONTINUE TO <sequel>" for each sequel this screen offers.
func _add_continue_buttons() -> void:
	var button_row: Node = _back_btn.get_parent()
	for sequel: Dictionary in _sequels:
		# The panel does not scroll, so only the first few sequels by title get a button; the rest
		# are reached from the journey's page.
		if _continue_btns.size() >= MOST_CONTINUE_BUTTONS:
			break
		var continue_btn: Button = Button.new()
		continue_btn.text = tr("▶  CONTINUE TO %s") % str(sequel.get("title", "")).to_upper()
		continue_btn.tooltip_text = "Start the next journey with what you finished this one with."
		continue_btn.clip_text = true
		# Beside RETURN on the page, a clipped button has no width of its own: it takes the room the row has left.
		if _is_a_page():
			continue_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		HudStyle.style_card_button(
			continue_btn, _look.apps_own_or(UITheme.CYAN, _look.accent), _look, 20, 14
		)
		continue_btn.pressed.connect(_on_continue_pressed.bind(sequel))
		button_row.add_child(continue_btn)
		button_row.move_child(continue_btn, _back_btn.get_index())  # above the back button
		UISound.mute_button(continue_btn)  # starting the journey has its own sound
		_continue_btns.append(continue_btn)


# A continued run is a new run of the sequel, so it replaces a run saved there. Ask first, as the
# sequel's own page does.
func _on_continue_pressed(sequel: Dictionary) -> void:
	if not JourneySaveService.has_save(str(sequel.get("folder_name", ""))):
		_continue_into(sequel)
		return
	var parts: Dictionary = UITheme.build_centered_modal(
		"Start a New Run?", UITheme.DANGER, Vector2i(560, 260)
	)
	var modal: Control = parts["modal"]
	var column: VBoxContainer = parts["vbox"]
	var body: Label = Label.new()
	body.text = (
		tr(
			'You have a saved run for "%s". Continuing into it starts a new run and permanently deletes that save.'
		)
		% str(sequel.get("title", "this journey"))
	)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(480, 0)  # an autowrap label with no width grows tall
	UITheme.style_label(body, UITheme.WHITE_SOFT, 14)
	column.add_child(body)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var delete_btn: Button = Button.new()
	delete_btn.text = "DELETE SAVE & CONTINUE"
	UITheme.style_button(delete_btn, UITheme.DANGER)
	delete_btn.pressed.connect(_on_continue_confirmed.bind(modal, sequel))
	buttons.add_child(delete_btn)
	var cancel_btn: Button = Button.new()
	cancel_btn.text = "CANCEL"
	UITheme.style_button(cancel_btn, UITheme.PURPLE_MID)
	cancel_btn.pressed.connect(modal.queue_free)
	buttons.add_child(cancel_btn)
	UITheme.cancel_on_escape(modal, modal.queue_free)
	add_child(modal)
	# The modal covers the screen but not the keyboard: the CONTINUE TO button that opened it would still
	# take Enter. Focus moves to CANCEL, so a stray Enter does not delete the save.
	cancel_btn.grab_focus.call_deferred()


func _on_continue_confirmed(modal: Control, sequel: Dictionary) -> void:
	modal.queue_free()
	_continue_into(sequel)


func _continue_into(sequel: Dictionary) -> void:
	_stop_taking_presses()
	# The journey just finished is the earlier one, as installed.
	if not SequelStart.start_continued(sequel, GameState.Journey):
		# The sequel's file could not be read. Its page in the catalogue is where that is explained.
		_on_back_pressed()
		return
	UISound.start_journey()
	Transition.change_scene("res://scenes/game_loop/GameLoop.tscn")


# Randomized runs are ephemeral (their temp folder is wiped on the next generate),
# so offer to keep the one just finished as a permanent catalogue journey. Only
# shown when this journey is a live randomizer run — detected by its folder living
# under RandomizerRun.RUNS_DIR — and only while that temp folder still exists.
func _maybe_add_save_run_button() -> void:
	var folder: String = str(GameState.Journey.get("folder", ""))
	if not folder.begins_with(RandomizerRun.RUNS_DIR):
		return
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(folder)):
		return
	# Still baking (or never finished): the sweep discards this run on the next app
	# start anyway, so don't offer a button whose keep() would just refuse it.
	if FileAccess.file_exists(
		ProjectSettings.globalize_path(folder + "/" + RandomizerRun.UNFINISHED_MARKER)
	):
		return
	var save_btn := Button.new()
	save_btn.text = "★ SAVE THIS RUN"
	save_btn.tooltip_text = "Add this randomized run to your journey library to replay later"
	HudStyle.style_card_button(
		save_btn, _look.apps_own_or(UITheme.AMBER, _look.second), _look, 20, 14
	)
	var parent: Node = _back_btn.get_parent()
	parent.add_child(save_btn)
	parent.move_child(save_btn, _back_btn.get_index())  # sit just above Back to Menu
	save_btn.pressed.connect(_on_save_run_pressed.bind(save_btn, folder))


func _on_save_run_pressed(btn: Button, folder: String) -> void:
	btn.disabled = true
	btn.text = "SAVING…"
	await get_tree().process_frame  # let the label repaint before the blocking copy
	# Match the preview's Keep: use the run's own journey Name (carries the seed).
	var run_name: String = str(GameState.Journey.get("title", "Random Run"))
	var res: Dictionary = RandomizerRun.keep(folder, run_name)
	if bool(res["ok"]):
		btn.text = "SAVED ✓"
	else:
		btn.text = "SAVE FAILED — TRY AGAIN"
		btn.disabled = false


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

	# Viewport-bounded panel so it never overflows regardless of journey length.
	# Wider than the old single-column layout — it now hosts the two-column split.
	_panel.anchor_left = 0.05
	_panel.anchor_right = 0.95
	_panel.anchor_top = 0.04
	_panel.anchor_bottom = 0.96
	_panel.offset_left = 0.0
	_panel.offset_right = 0.0
	_panel.offset_top = 0.0
	_panel.offset_bottom = 0.0
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.custom_minimum_size = Vector2(PANEL_HALF_W * 2, 0)

	# ── Two-column split: score/details on the left, the route map on the
	# right at full height. The scene-defined VBox becomes the left column;
	# when the route section hides (no trail), the left column takes it all.
	_split = HBoxContainer.new()
	_split.add_theme_constant_override("separation", 28)
	_panel.remove_child(_vbox)
	_split.add_child(_vbox)
	_panel.add_child(_split)
	_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vbox.size_flags_stretch_ratio = 1.15

	_vbox.add_theme_constant_override("separation", 16)
	_stats_row.add_theme_constant_override("separation", 0)

	# ── Hero score block — caption + huge total, inserted under the journey name.
	_hero_box = VBoxContainer.new()
	_hero_box.add_theme_constant_override("separation", 2)

	var hero_caption: Label = Label.new()
	_hero_caption = hero_caption
	hero_caption.text = "FINAL SCORE"
	hero_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hero_caption.add_theme_color_override("font_color", _look.quiet_words(UITheme.PURPLE_TEXT))
	hero_caption.add_theme_font_size_override("font_size", 13)
	hero_caption.uppercase = true
	_hero_box.add_child(hero_caption)

	_hero_score = Label.new()
	_hero_score.text = "0 PTS"
	_hero_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hero_score.add_theme_color_override("font_color", _look.accent_words(UITheme.MAGENTA))
	_hero_score.add_theme_font_size_override("font_size", 64)
	StyleFiles.give_heading_font(_hero_score, _look)
	_hero_score.uppercase = true
	_hero_box.add_child(_hero_score)

	# High-score flash — revealed with a pop after the hero score lands, only
	# when the run ranked on the journey's scoreboard.
	_hs_label = Label.new()
	_hs_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hs_label.add_theme_color_override("font_color", _look.meaning_words(UITheme.AMBER))
	_hs_label.add_theme_font_size_override("font_size", 20)
	StyleFiles.give_heading_font(_hs_label, _look)
	_hs_label.uppercase = true
	_hs_label.visible = false
	_hero_box.add_child(_hs_label)

	_vbox.add_child(_hero_box)
	_vbox.move_child(_hero_box, _journey_lbl.get_index() + 1)

	# ── Route recap — the journey map with this run's path glowing, filling
	# the split's right column top to bottom.
	_route_box = VBoxContainer.new()
	_route_box.add_theme_constant_override("separation", 6)
	_route_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route_box.size_flags_stretch_ratio = 0.85
	var route_caption: Label = Label.new()
	_route_caption = route_caption
	route_caption.text = "YOUR ROUTE"
	route_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	route_caption.add_theme_color_override("font_color", _look.accent_words(UITheme.PURPLE_BRIGHT))
	route_caption.add_theme_font_size_override("font_size", 15)
	route_caption.uppercase = true
	_route_box.add_child(route_caption)
	_route_tabs = HFlowContainer.new()
	_route_tabs.alignment = FlowContainer.ALIGNMENT_CENTER
	_route_tabs.add_theme_constant_override("h_separation", 6)
	_route_tabs.add_theme_constant_override("v_separation", 6)
	_route_tabs.visible = false  # only a continued run has parts to pick between
	_route_box.add_child(_route_tabs)

	var route_pane: PanelContainer = PanelContainer.new()
	_route_pane = route_pane
	var rp_style: StyleBoxFlat = StyleBoxFlat.new()
	rp_style.bg_color = UITheme.CARD_BG
	rp_style.border_color = UITheme.PURPLE_DARK
	rp_style.set_border_width_all(1)
	rp_style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	route_pane.add_theme_stylebox_override("panel", EndScreenStyle.route_pane_box(_look, rp_style))
	route_pane.custom_minimum_size = Vector2(320, ROUTE_PANE_HEIGHT)
	route_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	route_pane.clip_contents = true
	_route_box.add_child(route_pane)

	_route_view = GraphViewScene.instantiate()
	_route_view.map_mode = true
	_route_view.journey_look = _look
	route_pane.add_child(_route_view)
	_split.add_child(_route_box)

	# NOTE: _vbox was reparented into the split above, so $Panel/VBox/... paths
	# no longer resolve — look up relative to the moved node instead.
	var score_section: VBoxContainer = _vbox.get_node("ScoreSection")
	score_section.add_theme_constant_override("separation", 12)
	score_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_round_breakdown.add_theme_constant_override("separation", 6)

	# The hero block is now the headline total — hide the small footer row.
	score_section.get_node("TotalScoreRow").visible = false

	# Wrap the breakdown in a ScrollContainer so a long journey scrolls rather
	# than growing the panel off screen.
	var breakdown_scroll: ScrollContainer = ScrollContainer.new()
	breakdown_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	breakdown_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	breakdown_scroll.custom_minimum_size = Vector2(0, 220)
	score_section.remove_child(_round_breakdown)
	breakdown_scroll.add_child(_round_breakdown)
	score_section.add_child(breakdown_scroll)
	# Re-order: ScoreTitle(0), ScrollContainer(1), TotalScoreRow(2)
	score_section.move_child(breakdown_scroll, 1)
	if _is_a_page():
		_lay_out_as_a_page(score_section, breakdown_scroll)


# Whether the end screen is a whole page or a framed panel: the journey's style says which, and the app's own
# look is always a page.
func _is_a_page() -> bool:
	return EndScreenStyle.fills_the_page(_look)


# How a row of the round list sits: from the left on the page, as a cluster in the middle of a framed panel.
func _row_alignment() -> BoxContainer.AlignmentMode:
	return BoxContainer.ALIGNMENT_BEGIN if _is_a_page() else BoxContainer.ALIGNMENT_CENTER


# The end screen as a whole page: the page itself and no box. Everything reads from the left: what happened, the
# journey's name, the score as the one large thing, the totals as tiles, then the rounds in a plain panel. The
# buttons sit in a row under them, and the route keeps the right-hand column.
func _lay_out_as_a_page(score_section: VBoxContainer, breakdown_scroll: ScrollContainer) -> void:
	# The drifting dots would cross the words of a page with no box to keep them out.
	var drifting_dots: Control = $AnimatedBackground
	drifting_dots.visible = false
	drifting_dots.set_process(false)
	if _look.is_apps_own:
		var glow: TextureRect = UITheme.make_backdrop_glow()
		add_child(glow)
		move_child(glow, _bg.get_index() + 1)

	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.custom_minimum_size = Vector2.ZERO
	_split.add_theme_constant_override("separation", 40)
	_vbox.add_theme_constant_override("separation", 12)
	for from_the_left: Label in [
		_title_lbl, _journey_lbl, _hero_score, _hs_label, _score_title, _route_caption
	]:
		from_the_left.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hero_caption.visible = false
	_divider.visible = false
	_score_divider.visible = false
	_route_tabs.alignment = FlowContainer.ALIGNMENT_BEGIN

	_stats_row.add_theme_constant_override("separation", 12)
	for total: Label in [_stat_rounds, _stat_actions, _stat_time]:
		var tile: PanelContainer = PanelContainer.new()
		tile.add_theme_stylebox_override("panel", EndScreenStyle.tile_box(_look))
		_stats_row.remove_child(total)
		total.size_flags_horizontal = Control.SIZE_FILL
		tile.add_child(total)
		_stats_row.add_child(tile)

	var list_panel: PanelContainer = PanelContainer.new()
	StylePanel.dress(list_panel, EndScreenStyle.list_box(_look), _look)
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	score_section.remove_child(breakdown_scroll)
	list_panel.add_child(breakdown_scroll)
	_round_breakdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL  # rows run the panel's whole width
	score_section.add_child(list_panel)
	score_section.move_child(list_panel, 1)

	# The buttons the screen has for this run are added beside RETURN, not stacked across the page.
	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.add_theme_constant_override("separation", 12)
	var back_at: int = _back_btn.get_index()
	_vbox.remove_child(_back_btn)
	button_row.add_child(_back_btn)
	_vbox.add_child(button_row)
	_vbox.move_child(button_row, back_at)


# On the page one button stands out: the way on. With one sequel to continue into, that is it; with none, it is
# RETURN TO CATALOGUE; with several, they are equals and none of them does. In the app's own look it is the solid
# button; under a style it is the one in the style's accent, beside the others in its lesser colour.
func _rank_the_page_buttons() -> void:
	if not _is_a_page():
		return
	var quiet: Color = _look.apps_own_or(UITheme.PURPLE_BRIGHT, _look.second)
	HudStyle.style_card_button(_back_btn, quiet, _look, 20, 14)
	for continue_btn: Button in _continue_btns:
		HudStyle.style_card_button(continue_btn, quiet, _look, 20, 14)
	var way_on: Button = _back_btn
	if _continue_btns.size() == 1:
		way_on = _continue_btns[0]
	elif _continue_btns.size() > 1:
		return
	if _look.is_apps_own:
		UITheme.style_button_primary(way_on, 24, 14, 15)
	else:
		HudStyle.style_card_button(way_on, _look.accent, _look, 20, 14)


# The page's lettering: a small amber line for what happened, the journey's name as the heading, the score in
# the heading font with digits of one width (it counts up), and quiet headings over the two panels.
func _dress_the_page() -> void:
	_panel.add_theme_stylebox_override("panel", EndScreenStyle.page_box())
	_route_pane.add_theme_stylebox_override("panel", EndScreenStyle.page_route_box(_look))
	for total: Label in [_stat_rounds, _stat_actions, _stat_time]:
		total.add_theme_font_size_override("font_size", PAGE_TOTAL_FONT_SIZE)
	if not _look.is_apps_own:
		_letter_the_styled_page()
		return
	UITheme.style_heading(_title_lbl, PAGE_KICKER_FONT_SIZE, UITheme.AMBER)
	_title_lbl.uppercase = true
	UITheme.style_heading(_journey_lbl, PAGE_NAME_FONT_SIZE)
	_journey_lbl.uppercase = true
	_hero_score.add_theme_font_override("font", BrandFont.figures(BrandFont.WEIGHT_HEAVY))
	_hs_label.add_theme_font_override("font", UITheme.heading_font())
	for section_heading: Label in [_score_title, _route_caption]:
		UITheme.style_heading(section_heading, PAGE_SECTION_FONT_SIZE, UITheme.TEXT_HINT)
		section_heading.uppercase = true
	for total: Label in [_stat_rounds, _stat_actions, _stat_time]:
		total.add_theme_font_override("font", BrandFont.figures())


# The same sizes in a style's own letters: what happened in its second colour, the journey's name in its text,
# and the two section headings quiet. The typeface and the colours of everything else are already the style's.
func _letter_the_styled_page() -> void:
	_title_lbl.add_theme_font_size_override("font_size", PAGE_KICKER_FONT_SIZE)
	_title_lbl.add_theme_color_override("font_color", _look.second_words(UITheme.AMBER))
	_journey_lbl.add_theme_font_size_override("font_size", PAGE_NAME_FONT_SIZE)
	_journey_lbl.add_theme_color_override("font_color", _look.text)
	for section_heading: Label in [_score_title, _route_caption]:
		section_heading.add_theme_font_size_override("font_size", PAGE_SECTION_FONT_SIZE)
		section_heading.add_theme_color_override("font_color", _look.text_dim)


# ---------------------------------------------------------------------------
# Theme
# ---------------------------------------------------------------------------


func _apply_theme() -> void:
	_bg.color = EndScreenStyle.ground(_look)
	if _look.is_apps_own:
		theme = UITheme.scroll_bar_theme()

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
	s.content_margin_left = 48
	s.content_margin_right = 48
	s.content_margin_top = 48
	s.content_margin_bottom = 48
	# A page has no box, so nothing of a frame is drawn at the screen's edge (_dress_the_page).
	if not _is_a_page():
		StylePanel.dress(_panel, EndScreenStyle.panel_box(s, _look), _look)

	_title_lbl.add_theme_color_override("font_color", _look.accent_words(UITheme.PURPLE_BRIGHT))
	_title_lbl.add_theme_font_size_override("font_size", 36)
	StyleFiles.give_heading_font(_title_lbl, _look)
	_title_lbl.uppercase = true

	_journey_lbl.add_theme_color_override("font_color", _look.accent_words(UITheme.MAGENTA))
	_journey_lbl.add_theme_font_size_override("font_size", 18)
	StyleFiles.give_heading_font(_journey_lbl, _look)
	_journey_lbl.uppercase = true

	var sep: StyleBoxFlat = StyleBoxFlat.new()
	sep.bg_color = UITheme.SEPARATOR
	sep.content_margin_top = 1
	sep.content_margin_bottom = 1
	_divider.add_theme_stylebox_override("separator", EndScreenStyle.divider_box(_look, sep))

	for lbl: Label in [_stat_rounds, _stat_actions, _stat_time]:
		lbl.add_theme_color_override("font_color", _look.text)
		lbl.add_theme_font_size_override("font_size", 15)
		lbl.uppercase = true

	var score_sep: StyleBoxFlat = StyleBoxFlat.new()
	score_sep.bg_color = UITheme.SEPARATOR
	score_sep.content_margin_top = 1
	score_sep.content_margin_bottom = 1
	_score_divider.add_theme_stylebox_override(
		"separator", EndScreenStyle.divider_box(_look, score_sep)
	)

	_score_title.add_theme_color_override("font_color", _look.accent_words(UITheme.PURPLE_BRIGHT))
	_score_title.add_theme_font_size_override("font_size", 18)
	StyleFiles.give_heading_font(_score_title, _look)
	_score_title.uppercase = true
	_score_title.text = "ROUND BREAKDOWN"

	HudStyle.style_card_button(
		_back_btn, _look.apps_own_or(UITheme.PURPLE_BRIGHT, _look.accent), _look, 20, 14
	)
	_score_title.text = "ROUND BREAKDOWN"
	if _is_a_page():
		_dress_the_page()
