class_name ForkSample
extends Control

# A small picture of a fork in a journey's style, for the style editor: the title on its header, and three cards
# with a stand-in picture each. It is built from the same pieces ForkScreen builds (ForkStyle), so what it shows
# is what a fork gets; without a style it shows the fork the app has always had.

const BACKDROP: Color = Color.BLACK
const INSET: int = 18
const GAP: float = 14.0
const TITLE: String = "THE CROSSROADS"
const SUBTITLE: String = "Choose your path"
const TITLE_FONT_SIZE: int = 20
const SUBTITLE_FONT_SIZE: int = 12
const HEADER_WIDTH: float = 320.0
const CARD_NAMES: Array[String] = ["THE CELLAR", "THE TOWER", "THE GARDEN"]
# Stand-ins for the choices' pictures.
const CARD_PICTURES: Array[Color] = [
	Color(0.32, 0.24, 0.20), Color(0.20, 0.27, 0.36), Color(0.22, 0.33, 0.24)
]
const CARD_PAD: int = 12
const NAME_FONT_SIZE: int = 14
const TAG_FONT_SIZE: int = 11
const PLAIN_CARD_GROUND: Color = Color(0.055, 0.008, 0.086, 1.0)
const PLAIN_FADE_STRENGTH: float = 0.9

var _stored: Dictionary = {}
var _style: JourneyStyle = JourneyStyle.app_style()
var _content: VBoxContainer = null


func _init() -> void:
	clip_contents = true


# Shows `stored`, a journey's style as it is saved: {} is the app's own.
func show_style(stored: Dictionary) -> void:
	_stored = JourneyStyle.normalize(stored)
	_style = StyleInEffect.for_screen(_stored)
	_rebuild()


func is_styled() -> bool:
	return StyleInEffect.brings_a_look(_stored)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKDROP)


func _rebuild() -> void:
	if _content != null:
		_content.queue_free()
	_content = VBoxContainer.new()
	_content.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, INSET
	)
	_content.add_theme_constant_override("separation", int(GAP))
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)
	_content.add_child(_make_header())
	var cards: HBoxContainer = HBoxContainer.new()
	cards.add_theme_constant_override("separation", int(GAP))
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(cards)
	for index: int in CARD_NAMES.size():
		cards.add_child(_make_card(index))


# The title and the line under it: on a panel in the style's frame, or straight on the backdrop without a style.
func _make_header() -> Control:
	var words: VBoxContainer = VBoxContainer.new()
	words.add_theme_constant_override("separation", 4)
	var title_colour: Color = UITheme.WHITE_SOFT
	var subtitle_colour: Color = UITheme.DARK_TEXT
	if is_styled():
		title_colour = ForkStyle.title_colour(_style)
		subtitle_colour = _style.text_dim
	words.add_child(_heading(_label(TITLE, title_colour, TITLE_FONT_SIZE)))
	words.add_child(_story_text(_label(SUBTITLE, subtitle_colour, SUBTITLE_FONT_SIZE)))
	if not is_styled():
		return words
	var header: PanelContainer = PanelContainer.new()
	header.custom_minimum_size.x = HEADER_WIDTH
	header.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	header.add_theme_stylebox_override("panel", ForkStyle.header_box(_style))
	header.draw.connect(func() -> void: StylePanel.draw_over_box(header, _style))
	header.add_child(words)
	return header


func _make_card(index: int) -> Control:
	var card: Control = Control.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.clip_contents = true
	if is_styled():
		var shape: StyleBoxFlat = ForkStyle.card_mask_box(_style)
		card.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
		card.draw.connect(
			func() -> void: card.draw_style_box(shape, Rect2(Vector2.ZERO, card.size))
		)
	var picture: ColorRect = ColorRect.new()
	picture.color = CARD_PICTURES[index]
	card.add_child(_filling(picture))
	card.add_child(_filling(_make_fade()))
	card.add_child(_filling(_make_frame()))

	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, CARD_PAD)
	card.add_child(_filling(margin))
	var column: VBoxContainer = VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_END
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)
	var name_colour: Color = _style.text if is_styled() else UITheme.WHITE_SOFT
	var tag_colour: Color = UITheme.PURPLE_BRIGHT
	if is_styled():
		tag_colour = _style.text_colour(_style.second)
	column.add_child(_heading(_label(CARD_NAMES[index], name_colour, NAME_FONT_SIZE)))
	column.add_child(_label("%d ROUNDS" % (index + 2), tag_colour, TAG_FONT_SIZE))
	column.add_child(_make_choose_button())
	return card


func _make_fade() -> TextureRect:
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(0.0, 0.0, 0.0, 0.0))
	fade.set_color(1, Color(0.0, 0.0, 0.0, PLAIN_FADE_STRENGTH))
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.gradient = ForkStyle.card_fade(_style) if is_styled() else fade
	texture.fill_from = Vector2(0.0, 0.0)
	texture.fill_to = Vector2(0.0, 1.0)
	var rect: TextureRect = TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	return rect


func _make_frame() -> Panel:
	var frame: Panel = Panel.new()
	if is_styled():
		frame.add_theme_stylebox_override("panel", ForkStyle.card_frame_box(_style))
		frame.draw.connect(func() -> void: StylePanel.draw_frame(frame, _style))
		return frame
	var outline: StyleBoxFlat = StyleBoxFlat.new()
	outline.draw_center = false
	outline.border_color = UITheme.PURPLE_MID
	outline.set_border_width_all(1)
	frame.add_theme_stylebox_override("panel", outline)
	return frame


func _make_choose_button() -> Button:
	var button: Button = Button.new()
	button.text = "> CHOOSE"
	button.focus_mode = Control.FOCUS_NONE
	if is_styled():
		ForkStyle.style_choose_button(button, _style)
	else:
		UITheme.style_button_subtle(button, UITheme.PURPLE_BRIGHT, 14, 10, 14)
	button.add_theme_font_size_override("font_size", TAG_FONT_SIZE)
	# A picture of a button: it is not to be pressed or heard.
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UISound.mute_button(button)
	return button


# `label` in the style's typeface, as the screen's own titles and names are.
func _heading(label: Label) -> Label:
	StyleFiles.give_heading_font(label, _style)
	return label


# `label` in the style's typeface where its author chose it for story text too, as the screen's own descriptions
# are. This shows the creator's choice, so the player's own switch for story text doesn't apply.
func _story_text(label: Label) -> Label:
	var for_the_player: bool = false
	StyleFiles.give_story_font(label, _style, for_the_player)
	return label


func _label(text: String, colour: Color, font_size: int) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _filling(control: Control) -> Control:
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return control
