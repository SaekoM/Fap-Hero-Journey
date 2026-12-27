class_name EndScreenSample
extends StyleSampleBase

# A small picture of the end screen in a journey's style, for the style editor, laid out as the real screen is
# (EndScreen._apply_layout and _apply_theme): on the left the title, the journey's name, the final score with
# a new high score, the run's totals, the round breakdown and the button; on the right the run's route. It is
# drawn in the layout the style has: a whole page, read from the left with the totals as tiles and the rounds in
# a panel, or a framed panel with everything centred. Its colours and boxes come from the same rules the real
# screen uses (EndScreenStyle, JourneyStyle).

# The real panel's place on the screen, as shares of it.
const PANEL_LEFT: float = 0.05
const PANEL_RIGHT: float = 0.95
const PANEL_TOP: float = 0.04
const PANEL_BOTTOM: float = 0.96
# The real screen's sizes, brought down to the preview's.
const PANEL_PAD: int = 20
const PANEL_BORDER: int = 2
const PANEL_SHADOW: int = 8
const COLUMN_GAP: int = 14
const PART_GAP: int = 7
const TITLE_FONT_SIZE: int = 18
const NAME_FONT_SIZE: int = 10
const CAPTION_FONT_SIZE: int = 8
const SCORE_FONT_SIZE: int = 30
const HIGH_SCORE_FONT_SIZE: int = 11
const STAT_FONT_SIZE: int = 9
const HEADING_FONT_SIZE: int = 10
const ROW_FONT_SIZE: int = 9
const ROW_DETAIL_FONT_SIZE: int = 8
const BUTTON_FONT_SIZE: int = 10
# The page's sizes, brought down the same way.
const PAGE_PAD: int = 18
const PAGE_KICKER_FONT_SIZE: int = 8
const PAGE_NAME_FONT_SIZE: int = 16
const PAGE_SECTION_FONT_SIZE: int = 8
const TILE_PAD_X: int = 8
const TILE_PAD_Y: int = 4
const LIST_PAD: int = 12
# The two columns share the panel as the real ones do.
const DETAILS_SHARE: float = 1.15
const ROUTE_SHARE: float = 0.85
const STATS: Array[String] = ["3 ROUNDS", "1,284 ACTIONS", "12:40"]
# Each row of the breakdown: the round, its length, its actions, its strokes by size, its score.
const ROWS: Array[Array] = [
	["R1  THE GATE", "3:10", "310 ACTIONS", "120S 150M 40L", "1200 PTS"],
	["R2  THE STALL", "4:05", "402 ACTIONS", "180S 170M 52L", "850 PTS"],
	["R3  THE WARDEN", "5:25", "572 ACTIONS", "210S 260M 102L", "2200 PTS"],
]


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), EndScreenStyle.ground(_style))


func _build(root: Control) -> void:
	if _style.fills_the_page():
		_build_page(root)
		return
	var panel: PanelContainer = _panel(EndScreenStyle.panel_box(_apps_own_panel_box(), _style))
	panel.anchor_left = PANEL_LEFT
	panel.anchor_right = PANEL_RIGHT
	panel.anchor_top = PANEL_TOP
	panel.anchor_bottom = PANEL_BOTTOM
	root.add_child(panel)
	var columns: HBoxContainer = HBoxContainer.new()
	columns.add_theme_constant_override("separation", COLUMN_GAP)
	panel.add_child(columns)
	columns.add_child(_make_details_column())
	columns.add_child(_make_route_column())


# The whole page: no box, the two columns inside the page's margins.
func _build_page(root: Control) -> void:
	var margins: MarginContainer = MarginContainer.new()
	margins.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margins.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margins.add_theme_constant_override(side, PAGE_PAD)
	root.add_child(margins)
	var columns: HBoxContainer = HBoxContainer.new()
	columns.add_theme_constant_override("separation", COLUMN_GAP)
	margins.add_child(columns)
	columns.add_child(_make_page_details_column())
	columns.add_child(_make_route_column())


# The page's left column, read from the left: what happened, the journey's name, the score, the totals as tiles,
# the rounds in a panel, and the button.
func _make_page_details_column() -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = DETAILS_SHARE
	column.add_theme_constant_override("separation", PART_GAP)

	var kicker: Color = _style.second_words(UITheme.AMBER)
	column.add_child(_label("JOURNEY COMPLETE", kicker, PAGE_KICKER_FONT_SIZE, true))
	column.add_child(_label("THE LONG ROAD", _style.text, PAGE_NAME_FONT_SIZE, true))
	var score: Color = _style.accent_words(UITheme.MAGENTA)
	column.add_child(_label("4250 PTS", score, SCORE_FONT_SIZE, true))
	# A new high score keeps its gold under every style.
	column.add_child(
		_label(
			"★  NEW HIGH SCORE  ★", _style.meaning_words(UITheme.AMBER), HIGH_SCORE_FONT_SIZE, true
		)
	)

	var tiles: HBoxContainer = HBoxContainer.new()
	tiles.add_theme_constant_override("separation", 6)
	for stat: String in STATS:
		var tile: PanelContainer = PanelContainer.new()
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tile_box: StyleBoxFlat = EndScreenStyle.tile_box(_style)
		tile_box.content_margin_left = TILE_PAD_X
		tile_box.content_margin_right = TILE_PAD_X
		tile_box.content_margin_top = TILE_PAD_Y
		tile_box.content_margin_bottom = TILE_PAD_Y
		tile.add_theme_stylebox_override("panel", tile_box)
		tile.add_child(_label(stat, _style.text, STAT_FONT_SIZE))
		tiles.add_child(tile)
	column.add_child(tiles)

	var quiet: Color = _style.quiet_words(UITheme.TEXT_HINT)
	column.add_child(_label("ROUND BREAKDOWN", quiet, PAGE_SECTION_FONT_SIZE, true))
	var list_box: StyleBoxFlat = EndScreenStyle.list_box(_style)
	list_box.set_content_margin_all(LIST_PAD)
	var list: PanelContainer = _panel(list_box)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override("separation", 3)
	for row: Array in ROWS:
		rows.add_child(_make_row(row))
	list.add_child(rows)
	column.add_child(list)

	var back: Button = _picture_of_a_button("> RETURN TO CATALOGUE")
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if is_styled():
		HudStyle.style_card_button(back, _style.accent, _style, 10, 7)
	else:
		UITheme.style_button_primary(back, 12, 7, BUTTON_FONT_SIZE)
	back.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	column.add_child(back)
	return column


# The left column: what the run scored, top to bottom as the real screen lists it.
func _make_details_column() -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = DETAILS_SHARE
	column.add_theme_constant_override("separation", PART_GAP)

	var bright: Color = _style.accent_words(UITheme.PURPLE_BRIGHT)
	var magenta: Color = _style.accent_words(UITheme.MAGENTA)
	column.add_child(_centred(_label("JOURNEY COMPLETE", bright, TITLE_FONT_SIZE, true)))
	column.add_child(_centred(_label("THE LONG ROAD", magenta, NAME_FONT_SIZE, true)))

	var hero: VBoxContainer = VBoxContainer.new()
	hero.add_theme_constant_override("separation", 1)
	hero.add_child(
		_centred(_label("FINAL SCORE", _style.quiet_words(UITheme.PURPLE_TEXT), CAPTION_FONT_SIZE))
	)
	hero.add_child(_centred(_label("4250 PTS", magenta, SCORE_FONT_SIZE, true)))
	# A new high score keeps its gold under every style.
	hero.add_child(
		_centred(
			_label(
				"★  NEW HIGH SCORE  ★",
				_style.meaning_words(UITheme.AMBER),
				HIGH_SCORE_FONT_SIZE,
				true
			)
		)
	)
	column.add_child(hero)

	column.add_child(_divider())
	var stats: HBoxContainer = HBoxContainer.new()
	for stat: String in STATS:
		var stat_label: Label = _centred(_label(stat, _style.text, STAT_FONT_SIZE))
		stat_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stats.add_child(stat_label)
	column.add_child(stats)
	column.add_child(_divider())

	column.add_child(_centred(_label("ROUND BREAKDOWN", bright, HEADING_FONT_SIZE, true)))
	for row: Array in ROWS:
		column.add_child(_make_row(row))
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)

	var back: Button = _picture_of_a_button("> RETURN TO CATALOGUE")
	HudStyle.style_card_button(
		back, _style.apps_own_or(UITheme.PURPLE_BRIGHT, _style.accent), _style, 10, 7
	)
	back.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	column.add_child(back)
	return column


# The right column: YOUR ROUTE over the pane the run's route is drawn in, which is the styled map.
func _make_route_column() -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = ROUTE_SHARE
	column.add_theme_constant_override("separation", 4)
	var pane: PanelContainer = PanelContainer.new()
	pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pane.clip_contents = true
	if _style.fills_the_page():
		var quiet: Color = _style.quiet_words(UITheme.TEXT_HINT)
		column.add_child(_label("YOUR ROUTE", quiet, PAGE_SECTION_FONT_SIZE, true))
		pane.add_theme_stylebox_override("panel", EndScreenStyle.page_route_box(_style))
	else:
		var bright: Color = _style.accent_words(UITheme.PURPLE_BRIGHT)
		column.add_child(_centred(_label("YOUR ROUTE", bright, HEADING_FONT_SIZE)))
		pane.add_theme_stylebox_override(
			"panel", EndScreenStyle.route_pane_box(_style, _apps_own_route_pane_box())
		)
	var route: MapSample = MapSample.new()
	route.mouse_filter = Control.MOUSE_FILTER_IGNORE
	route.as_a_route = true
	route.show_style(_stored)
	pane.add_child(route)
	column.add_child(pane)
	return column


# One round of the breakdown, as the real rows are: on a page its name takes the room and its numbers line up
# down the right; in a framed panel its parts are centred as a cluster.
func _make_row(parts: Array) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var quiet: Color = _style.quiet_words(UITheme.PURPLE_TEXT)
	var round_name: Label = _label(parts[0], _style.text, ROW_FONT_SIZE)
	if _style.fills_the_page():
		round_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		round_name.clip_text = true
	else:
		row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(round_name)
	row.add_child(_label(parts[1], quiet, ROW_DETAIL_FONT_SIZE))
	row.add_child(_label(parts[2], quiet, ROW_DETAIL_FONT_SIZE))
	row.add_child(_label(parts[3], quiet, ROW_DETAIL_FONT_SIZE))
	row.add_child(_label(parts[4], _style.accent_words(UITheme.MAGENTA), ROW_FONT_SIZE))
	return row


# The app's own panel, as EndScreen._apply_theme builds it, at the preview's size.
func _apps_own_panel_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = UITheme.PANEL_BG
	box.border_color = UITheme.PURPLE_BRIGHT
	box.set_border_width_all(PANEL_BORDER)
	box.set_corner_radius_all(4)
	box.shadow_color = Color(UITheme.MAGENTA, 0.5)
	box.shadow_size = PANEL_SHADOW
	box.set_content_margin_all(PANEL_PAD)
	return box


# The app's own route pane, as EndScreen._apply_layout builds it.
func _apps_own_route_pane_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = UITheme.CARD_BG
	box.border_color = UITheme.PURPLE_DARK
	box.set_border_width_all(1)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	return box


func _divider() -> HSeparator:
	var plain: StyleBoxFlat = StyleBoxFlat.new()
	plain.bg_color = UITheme.SEPARATOR
	plain.content_margin_top = 1
	plain.content_margin_bottom = 1
	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", EndScreenStyle.divider_box(_style, plain))
	return divider


func _centred(label: Label) -> Label:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
