class_name ShopSample
extends Control

# A small picture of a shop in a journey's style, for the style editor: its title and coin badge, three item
# cards (the second out of reach, the last already owned) and CONTINUE, in the layout the style has: a whole page
# with a header and a footer, or a framed panel. It is built from the same pieces ShopScreen builds (ShopStyle),
# so what it shows is what a shop gets; without a style it shows the app's own page.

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
const BUTTON_FONT_SIZE: int = 11
const SUMMARY_FONT_SIZE: int = 10
const STRIP_PAD_Y: int = 8
const PAGE_CARD_HEIGHT: float = 150.0
const SUMMARY: String = "3 ITEMS  ·  YOU CAN AFFORD 1"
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
	queue_redraw()


func is_styled() -> bool:
	return StyleInEffect.brings_a_look(_stored)


func _draw() -> void:
	var is_a_styled_page: bool = is_styled() and _style.fills_the_page()
	draw_rect(
		Rect2(Vector2.ZERO, size), ShopStyle.page_ground(_style) if is_a_styled_page else BACKDROP
	)


func _rebuild() -> void:
	if _content != null:
		_content.queue_free()
	var panel: PanelContainer = PanelContainer.new()
	_content = panel
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _style.fills_the_page():
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		add_child(panel)
		panel.add_child(_make_page())
		return
	panel.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, INSET
	)
	# Only a style has a framed panel: the app's own look is always a page.
	StylePanel.dress(panel, ShopStyle.panel_box(_style), _style)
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


# The shop as a whole page: a header strip, the stock, and a footer strip that holds CONTINUE.
func _make_page() -> Control:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 0)

	var header_strip: PanelContainer = PanelContainer.new()
	header_strip.add_theme_stylebox_override("panel", _strip(ShopStyle.header_box(_style)))
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	header.add_child(_make_title())
	var subtitle: Label = _story_text(_label(SUBTITLE, _style.text_dim, SUBTITLE_FONT_SIZE))
	subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(subtitle)
	header.add_child(_make_coin_badge())
	header_strip.add_child(header)
	page.add_child(header_strip)

	var stock: MarginContainer = MarginContainer.new()
	stock.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		stock.add_theme_constant_override(side, INSET)
	var cards: HBoxContainer = HBoxContainer.new()
	cards.add_theme_constant_override("separation", 10)
	for item: Dictionary in ITEMS:
		var card: Control = _make_card(item)
		card.custom_minimum_size.y = PAGE_CARD_HEIGHT
		card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		cards.add_child(card)
	stock.add_child(cards)
	page.add_child(stock)

	var footer_strip: PanelContainer = PanelContainer.new()
	footer_strip.add_theme_stylebox_override("panel", _strip(ShopStyle.footer_box(_style)))
	var footer: HBoxContainer = HBoxContainer.new()
	var summary: Label = _label(SUMMARY, _style.text_dim, SUMMARY_FONT_SIZE)
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(summary)
	footer.add_child(_make_continue_button())
	footer_strip.add_child(footer)
	page.add_child(footer_strip)
	return page


# One of the page's strips with the room the preview's size leaves it.
func _strip(box: StyleBoxFlat) -> StyleBoxFlat:
	box.content_margin_left = INSET
	box.content_margin_right = INSET
	box.content_margin_top = STRIP_PAD_Y
	box.content_margin_bottom = STRIP_PAD_Y
	return box


func _make_header() -> Control:
	var header: HBoxContainer = HBoxContainer.new()
	var title: Label = _make_title()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(_make_coin_badge())
	return header


# The shop's name: in the style's accent, or as the app letters it, a heading on its page.
func _make_title() -> Label:
	if is_styled():
		return _heading(_label(TITLE, _style.text_colour(_style.accent), TITLE_FONT_SIZE))
	var title: Label = _label(TITLE, UITheme.WHITE_SOFT, TITLE_FONT_SIZE)
	UITheme.style_heading(title, TITLE_FONT_SIZE)
	return title


# The purse: the style's badge, or on the app's own page a plain figure in the colour of coins.
func _make_coin_badge() -> PanelContainer:
	var badge: PanelContainer = PanelContainer.new()
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var coin_colour: Color = UITheme.COIN
	if is_styled():
		badge.add_theme_stylebox_override("panel", ShopStyle.coin_badge_box(_style))
		coin_colour = ShopStyle.on_deep(UITheme.COIN, _style)
	else:
		badge.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	badge.add_child(_label(BALANCE, coin_colour, BALANCE_FONT_SIZE))
	return badge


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

	var tag_colour: Color = UITheme.PURPLE_TEXT
	var name_colour: Color = UITheme.WHITE_SOFT
	if is_styled():
		tag_colour = _style.text_colour(_style.glow)
		name_colour = _style.text
	column.add_child(_make_tag(str(item["category"]), tag_colour))
	column.add_child(_heading(_label(str(item["name"]), name_colour, NAME_FONT_SIZE)))
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	column.add_child(_make_buy_button(item))
	# What can't be afforded steps back, as it does in the shop.
	if not owned and int(item["price"]) > COINS_HELD:
		column.modulate.a = ShopStyle.OUT_OF_REACH_ALPHA
	return card


# An item's category: on a small plate on a page's card, between brackets in a framed panel.
func _make_tag(category: String, colour: Color) -> Label:
	if not _style.fills_the_page():
		return _label("[ %s ]" % category, colour, TAG_FONT_SIZE)
	var tag: Label = _label(category, colour, TAG_FONT_SIZE)
	tag.add_theme_stylebox_override("normal", ShopStyle.chip_box(_style))
	tag.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return tag


# BUY with the price, OWNED, or the price and how much is missing, as the shop's own button would read for this
# item.
func _make_buy_button(item: Dictionary) -> Button:
	var button: Button = _picture_of_a_button()
	var price: int = int(item["price"])
	var affordable: bool = price <= COINS_HELD
	button.text = "BUY  ·  ♦ %d" % price
	button.disabled = bool(item["owned"]) or not affordable
	if is_styled():
		StylePanel.style_disableable_button(button, _style.accent, _style)
	else:
		UITheme.style_button_subtle(button, UITheme.PURPLE_BRIGHT)
	if item["owned"]:
		button.text = "✓ OWNED"
		button.add_theme_color_override(
			"font_disabled_color", ShopStyle.on_deep(UITheme.TOXIC_GREEN, _style)
		)
	elif not affordable:
		button.text = "♦ %d  ·  %d SHORT" % [price, price - COINS_HELD]
	button.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	return button


func _make_continue_button() -> Button:
	var button: Button = _picture_of_a_button()
	button.text = "CONTINUE"
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	if is_styled():
		StylePanel.style_button(button, _style.accent, _style)
	else:
		UITheme.style_button_primary(button, 14, 6, BUTTON_FONT_SIZE)
	button.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	return button


# A button that is only there to be looked at: it is not to be pressed or heard.
func _picture_of_a_button() -> Button:
	var button: Button = Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UISound.mute_button(button)
	return button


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
