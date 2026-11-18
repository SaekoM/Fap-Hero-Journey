class_name ShopSample
extends Control

# A small picture of a shop in a journey's style, for the style editor: its panel, title and coin badge, three item
# cards (the last already owned) and CONTINUE. It is built from the same pieces ShopScreen builds (ShopStyle), so
# what it shows is what a shop gets; without a style it shows the shop the app has always had.

const BACKDROP: Color = Color(0.0, 0.0, 0.0, 1.0)
const INSET: int = 18
const TITLE: String = "THE SHOP"
const SUBTITLE: String = "SPEND YOUR COINS"
const BALANCE: String = "♦ 120"
const TITLE_FONT_SIZE: int = 20
const SUBTITLE_FONT_SIZE: int = 10
const BALANCE_FONT_SIZE: int = 13
const CARD_PAD: int = 10
const TAG_FONT_SIZE: int = 9
const NAME_FONT_SIZE: int = 13
const PRICE_FONT_SIZE: int = 15
const BUTTON_FONT_SIZE: int = 11
# Each item: its category, its name, its price, and whether the player already owns it.
const ITEMS: Array[Dictionary] = [
	{"category": "BUFF", "name": "SLOW MOTION", "price": 40, "owned": false},
	{"category": "MODIFIER", "name": "MIRROR", "price": 150, "owned": false},
	{"category": "BUFF", "name": "SHIELD", "price": 60, "owned": true},
]
# What the player in the picture has to spend: the second item costs more.
const COINS_HELD: int = 120

var _stored: Dictionary = {}
var _style: JourneyStyle = JourneyStyle.app_style()
var _content: Control = null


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
	var panel: PanelContainer = PanelContainer.new()
	_content = panel
	panel.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, INSET
	)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_styled():
		StylePanel.dress(panel, ShopStyle.panel_box(_style), _style)
	else:
		panel.add_theme_stylebox_override("panel", _plain_panel_box())
	add_child(panel)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	column.add_child(_make_header())
	var subtitle_colour: Color = _style.text_dim if is_styled() else UITheme.DARK_TEXT
	column.add_child(_story_text(_label(SUBTITLE, subtitle_colour, SUBTITLE_FONT_SIZE)))
	var cards: HBoxContainer = HBoxContainer.new()
	cards.add_theme_constant_override("separation", 10)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(cards)
	for item: Dictionary in ITEMS:
		cards.add_child(_make_card(item))
	column.add_child(_make_continue_button())


func _make_header() -> Control:
	var header: HBoxContainer = HBoxContainer.new()
	var title_colour: Color = UITheme.MAGENTA
	if is_styled():
		title_colour = _style.text_colour(_style.accent)
	var title: Label = _heading(_label(TITLE, title_colour, TITLE_FONT_SIZE))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var badge: PanelContainer = PanelContainer.new()
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var coin_colour: Color = UITheme.COIN
	if is_styled():
		badge.add_theme_stylebox_override("panel", ShopStyle.coin_badge_box(_style))
		coin_colour = ShopStyle.on_deep(UITheme.COIN, _style)
	else:
		badge.add_theme_stylebox_override(
			"panel", _plain_outline_box(UITheme.AMBER, Color(UITheme.AMBER, 0.1))
		)
	badge.add_child(_label(BALANCE, coin_colour, BALANCE_FONT_SIZE))
	header.add_child(badge)
	return header


func _make_card(item: Dictionary) -> Control:
	var owned: bool = item["owned"]
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if is_styled():
		StylePanel.dress(card, ShopStyle.card_box(_style, owned), _style)
	else:
		var edge: Color = UITheme.TOXIC_GREEN if owned else UITheme.PURPLE_MID
		var ground: Color = UITheme.CARD_BG_DIM if owned else UITheme.CARD_BG
		card.add_theme_stylebox_override("panel", _plain_outline_box(edge, ground))
	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, CARD_PAD)
	card.add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	margin.add_child(column)

	var tag_colour: Color = UITheme.AMBER
	var name_colour: Color = UITheme.WHITE_SOFT
	var price_colour: Color = UITheme.MAGENTA
	if is_styled():
		tag_colour = _style.text_colour(_style.glow)
		name_colour = _style.text
		price_colour = _style.text_colour(_style.accent)
	column.add_child(_label("[ %s ]" % item["category"], tag_colour, TAG_FONT_SIZE))
	column.add_child(_heading(_label(str(item["name"]), name_colour, NAME_FONT_SIZE)))
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	column.add_child(_label("♦ %d" % item["price"], price_colour, PRICE_FONT_SIZE))
	column.add_child(_make_buy_button(item))
	return card


# BUY, OWNED or INSUFFICIENT, as the shop's own button would read for this item.
func _make_buy_button(item: Dictionary) -> Button:
	var button: Button = _picture_of_a_button()
	var affordable: bool = int(item["price"]) <= COINS_HELD
	button.text = "> BUY"
	button.disabled = bool(item["owned"]) or not affordable
	var meaning: Color = UITheme.TOXIC_GREEN if item["owned"] else UITheme.DANGER
	if is_styled():
		StylePanel.style_disableable_button(button, _style.accent, _style)
		meaning = ShopStyle.on_deep(meaning, _style)
	else:
		UITheme.style_button_subtle(button, UITheme.PURPLE_BRIGHT)
	if item["owned"]:
		button.text = "✓ OWNED"
	elif not affordable:
		button.text = "✕ INSUFFICIENT"
	if button.disabled:
		button.add_theme_color_override("font_disabled_color", meaning)
	button.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	return button


func _make_continue_button() -> Button:
	var button: Button = _picture_of_a_button()
	button.text = "CONTINUE"
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	if is_styled():
		StylePanel.style_button(button, _style.accent, _style)
	else:
		UITheme.style_button_subtle(button, UITheme.AMBER)
	button.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	return button


# A button that is only there to be looked at: it is not to be pressed or heard.
func _picture_of_a_button() -> Button:
	var button: Button = Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UISound.mute_button(button)
	return button


func _plain_panel_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = _plain_outline_box(UITheme.MAGENTA, UITheme.PANEL_BG_SHOP)
	box.border_width_top = 3
	box.border_width_bottom = 3
	box.set_content_margin_all(INSET)
	return box


func _plain_outline_box(edge: Color, ground: Color) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = ground
	box.border_color = edge
	box.set_border_width_all(1)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box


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
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", font_size)
	return label
