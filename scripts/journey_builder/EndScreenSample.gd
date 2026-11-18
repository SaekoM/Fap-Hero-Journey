class_name EndScreenSample
extends StyleSampleBase

# A small picture of the end screen in a journey's style, for the style editor: its ground, its panel with the
# title, the journey's name, the score and a new high score, a few rows of the breakdown, and its button
# (EndScreenStyle).

const INSET: int = 22
const PANEL_PAD: int = 22
const TITLE_FONT_SIZE: int = 22
const NAME_FONT_SIZE: int = 12
const SCORE_FONT_SIZE: int = 30
const ROW_FONT_SIZE: int = 11
# Each row of the breakdown: a round's name and what it scored.
const ROWS: Array[Array] = [["THE GATE", "1,200"], ["THE STALL", "850"], ["THE WARDEN", "2,200"]]


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), EndScreenStyle.ground(_style))


func _build(root: Control) -> void:
	var plain: StyleBoxFlat = StyleBoxFlat.new()
	plain.set_content_margin_all(PANEL_PAD)
	var panel: PanelContainer = _panel(EndScreenStyle.panel_box(plain, _style))
	panel.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, INSET
	)
	root.add_child(panel)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)

	var accent: Color = _style.text_colour(_style.accent)
	column.add_child(_centred(_label("JOURNEY COMPLETE", accent, TITLE_FONT_SIZE, true)))
	column.add_child(_centred(_label("THE LONG ROAD", accent, NAME_FONT_SIZE, true)))
	column.add_child(_divider())
	column.add_child(_centred(_label("4,250", accent, SCORE_FONT_SIZE, true)))
	# A new high score keeps its gold under every style.
	column.add_child(
		_centred(_label("★ NEW HIGH SCORE", _style.text_colour(UITheme.AMBER), ROW_FONT_SIZE, true))
	)
	column.add_child(_divider())
	for row: Array in ROWS:
		column.add_child(_make_row(row[0], row[1]))
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	var back: Button = _picture_of_a_button("BACK TO MENU")
	StylePanel.style_button(back, _style.accent, _style)
	back.add_theme_font_size_override("font_size", ROW_FONT_SIZE)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(back)


func _make_row(round_name: String, points: String) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	var name_label: Label = _label(round_name, _style.text, ROW_FONT_SIZE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	row.add_child(_label(points, _style.text_dim, ROW_FONT_SIZE))
	return row


func _divider() -> HSeparator:
	var divider: HSeparator = HSeparator.new()
	divider.add_theme_stylebox_override("separator", EndScreenStyle.divider_box(_style))
	return divider


func _centred(label: Label) -> Label:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
