class_name HudSample
extends StyleSampleBase

# A small picture of a round in a journey's style, for the style editor: the video's place, an effect's chip and a
# gain's pop over it, and the HUD bar under it with its counters, its progress and its buttons (HudStyle).

const VIDEO_TOP: Color = Color(0.16, 0.18, 0.24)
const VIDEO_BOTTOM: Color = Color(0.05, 0.05, 0.08)
const BAR_HEIGHT: float = 56.0
const INSET: float = 14.0
const TEXT_FONT_SIZE: int = 11
const PROGRESS_HEIGHT: float = 6.0
const PROGRESS_DONE: float = 0.45


func _draw() -> void:
	var corners: PackedVector2Array = PackedVector2Array(
		[Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y)]
	)
	draw_polygon(corners, PackedColorArray([VIDEO_TOP, VIDEO_TOP, VIDEO_BOTTOM, VIDEO_BOTTOM]))


func _build(root: Control) -> void:
	root.add_child(_make_plates())
	root.add_child(_make_progress())
	root.add_child(_make_bar())


# What floats over the video: a buff's chip, and a pop reporting a gain.
func _make_plates() -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.position = Vector2(INSET, INSET)
	column.add_theme_constant_override("separation", 8)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chip: PanelContainer = PanelContainer.new()
	chip.add_theme_stylebox_override("panel", HudStyle.chip_box(UITheme.SUCCESS, _style))
	chip.add_child(_label("SLOW MOTION  12s", HudStyle.on_plate(UITheme.SUCCESS, _style), 10))
	column.add_child(chip)
	var pop: PanelContainer = PanelContainer.new()
	pop.add_theme_stylebox_override("panel", HudStyle.pop_box(UITheme.PAIR_GAIN, _style))
	pop.add_child(
		_label("COINS  +25", HudStyle.on_plate(UITheme.PAIR_GAIN, _style), TEXT_FONT_SIZE)
	)
	column.add_child(pop)
	return column


# The round's progress, along the top of the HUD bar.
func _make_progress() -> ProgressBar:
	var progress: ProgressBar = ProgressBar.new()
	progress.show_percentage = false
	progress.min_value = 0.0
	progress.max_value = 1.0
	progress.value = PROGRESS_DONE
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress.add_theme_stylebox_override("background", HudStyle.progress_track_box(_style))
	progress.add_theme_stylebox_override("fill", HudStyle.progress_fill_box(_style))
	progress.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	progress.offset_left = INSET
	progress.offset_right = -INSET
	progress.offset_top = -BAR_HEIGHT - PROGRESS_HEIGHT - 4.0
	progress.offset_bottom = -BAR_HEIGHT - 4.0
	return progress


func _make_bar() -> PanelContainer:
	var bar: PanelContainer = PanelContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("panel", HudStyle.bar_box(_style))
	bar.draw.connect(_draw_bar_picture.bind(bar))
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -BAR_HEIGHT
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	bar.add_child(row)
	var round_name: Label = _label("ROUND 2 / 8", _style.text, TEXT_FONT_SIZE)
	round_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(round_name)
	row.add_child(_label("♦ 120", HudStyle.on_bar(UITheme.COIN, _style), TEXT_FONT_SIZE))
	row.add_child(_label("4,250 PTS", HudStyle.on_bar(_style.accent, _style), TEXT_FONT_SIZE))
	for button_text: String in ["PAUSE", "MENU"]:
		var button: Button = _picture_of_a_button(button_text)
		var colour: Color = _style.accent if button_text == "PAUSE" else _style.second
		HudStyle.style_bar_button(button, colour, _style)
		button.add_theme_font_size_override("font_size", TEXT_FONT_SIZE)
		row.add_child(button)
	return bar


func _draw_bar_picture(bar: Control) -> void:
	MiniGamePanel.draw_picture_in(bar, Rect2(Vector2.ZERO, bar.size), _style)
