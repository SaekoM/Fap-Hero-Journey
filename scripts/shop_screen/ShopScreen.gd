extends Control

signal closed

# Set when the author arranged this shop onto its backdrop: the cards and footer are hidden and the
# stock lives in placed slots instead, which have to be kept up to date by hand.
var _arranged: bool = false
var _slot_controls: Dictionary = {}
# Which item ended up in each slot this visit — pinned assignments resolved against what the shop
# actually drew. Index-aligned with the slot keys.
var _slot_items: Array = []
var _shop_data: Dictionary = {}  # kept for each placed slot's framing (its layout entry's image_fit)
signal map_requested  # player tapped the header "◇ MAP" button (GameLoop owns the map)

@onready var _backdrop: ColorRect = $Backdrop
@onready var _panel: PanelContainer = $Panel
@onready var _vbox: VBoxContainer = $Panel/VBox
@onready var _header: HBoxContainer = $Panel/VBox/HeaderRow
@onready var _title: Label = $Panel/VBox/HeaderRow/Title
@onready var _coin_badge: PanelContainer = $Panel/VBox/HeaderRow/CoinBadge
@onready var _coin_lbl: Label = $Panel/VBox/HeaderRow/CoinBadge/CoinLabel
@onready var _subtitle: Label = $Panel/VBox/Subtitle
@onready var _cards_row: HBoxContainer = $Panel/VBox/CardsRow
@onready var _continue: Button = $Panel/VBox/FooterRow/ContinueButton

var _offered_ids: Array = []
var _purchased: Dictionary = {}  # id -> true
var _purchase_toast: PanelContainer = null  # the transient "added to inventory" banner (latest only)
var _price_mult: float = 1.0  # per-shop price multiplier from journey config

# Wrapping grid that replaces the scene's fixed 3-wide CardsRow at runtime so a
# shop can offer any number of items (built in _apply_layout).
var _cards_flow: HFlowContainer = null

var show_map_button: bool = true  # GameLoop clears this when the journey hides the map
# Set by GameLoop before the screen is added: the journey's style as the player sees it (StyleInEffect.in_effect).
# {} = the app's own, which leaves the shop exactly as it has always been (ShopStyle).
var journey_style: Dictionary = {}
var _style: JourneyStyle = null

# Auto-advance countdown (journey opt-in). GameLoop sets auto_advance_secs before setup(); when >0 the
# shop auto-continues after that many seconds (so a player can't linger to "rest"). Mirrors ForkScreen.
var auto_advance_secs: int = 0
var _time_left: float = 0.0
var _timer_active: bool = false
var _countdown_lbl: Label = null
# On the app's own page: "10 items · you can afford 8", in the footer beside CONTINUE.
var _summary_lbl: Label = null

const CARD_SIZE_IN_A_PANEL: Vector2 = Vector2(240, 340)
const CARD_SIZE_ON_THE_PAGE: Vector2 = Vector2(250, 270)
const PAGE_TITLE_FONT_SIZE: int = 20
const PANEL_TITLE_FONT_SIZE: int = 30
# Where a card keeps what it holds, so one the player can't afford can step back without its frame fading.
const CARD_CONTENT_META: StringName = &"content"


func _ready() -> void:
	_style = StyleInEffect.for_screen(journey_style)
	if _style.is_apps_own:
		theme = UITheme.scroll_bar_theme()
	_apply_layout()
	_apply_theme()
	_add_map_button()
	_continue.pressed.connect(_on_continue_pressed)
	CoinService.BalanceChanged.connect(_on_balance_changed)
	_refresh_coins()
	_animate_in()


# A "◇ MAP" button in the header (left of the coin badge) so the player can open
# the read-only journey map while shopping. GameLoop owns the map; we just emit a
# request and it opens the viewer over this screen.
func _add_map_button() -> void:
	if not show_map_button:
		return
	var btn: Button = Button.new()
	btn.text = "◇ MAP"
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = "View the journey map (M)"
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ShopStyle.style_button(btn, UITheme.PURPLE_BRIGHT, _style.second, _style, false)
	btn.pressed.connect(func() -> void: emit_signal("map_requested"))
	_header.add_child(btn)
	if not _is_a_page():
		_header.move_child(btn, _coin_badge.get_index())  # Title | MAP | CoinBadge


func _animate_in() -> void:
	_backdrop.modulate.a = 0.0
	_panel.modulate.a = 0.0
	# A framed panel pops in; a whole page only fades.
	_panel.scale = Vector2.ONE if _is_a_page() else Vector2(0.88, 0.88)
	# Wait one frame so the panel has a real size before we set pivot_offset.
	await get_tree().process_frame
	_panel.pivot_offset = _panel.size / 2.0

	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(_backdrop, "modulate:a", 1.0, 0.20).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "scale", Vector2.ONE, 0.32).set_ease(Tween.EASE_OUT).set_trans(
		Tween.TRANS_BACK
	)


# Called by GameLoop after add_child. The shop_data dict comes from
# GameState.CurrentShop() and carries the journey-authored shop config:
# title, mode ("pool"/"fixed"), count, items[], price_multiplier.
func setup(shop_data: Dictionary) -> void:
	_shop_data = shop_data
	var backdrop: JourneyImage = SettingBackdrop.attach(self, _backdrop, shop_data)
	# With no picture behind it, a style's page stands on the style's own ground rather than on black.
	if backdrop == null and _is_a_page() and not _style.is_apps_own:
		_backdrop.color = ShopStyle.page_ground(_style)
	var title: String = shop_data.get("title", "")
	if title != "":
		_title.text = title.to_upper() if _is_a_page() else "// %s //" % title.to_upper()

	_price_mult = float(shop_data.get("price_multiplier", 1.0))

	_offered_ids = _resolve_offer(shop_data)
	var stagger: int = 0
	for id: String in _offered_ids:
		var data: Dictionary = InventoryService.GetItemData(id)
		if data.is_empty():
			continue
		var card: PanelContainer = _make_card(id, data)
		_cards_flow.add_child(card)
		# Staggered fade/scale-in; the per-card delay is capped so a large shop
		# still finishes building in quickly.
		_animate_card_in(card, min(stagger, 12) * 0.04)
		stagger += 1

	# An arranged shop puts its stock on the shelf instead of in a row of cards. LAST, so the offer is
	# resolved and every price is known.
	_apply_shop_layout(shop_data, backdrop)
	_refresh_summary()

	if auto_advance_secs > 0:
		_start_countdown()


# Places this shop's stock onto its backdrop, when the author arranged it.
#
# The slots are FIXED — the author placed a shelf with room for so many things. An offer with more
# items than slots leaves the extras unsold, which is why the builder warns about it: a shop is
# generous or it is not, and one that quietly withholds stock is neither.
func _apply_shop_layout(shop_data: Dictionary, backdrop: JourneyImage) -> void:
	if backdrop == null:
		return

	var elements: Array = []
	var title: String = str(shop_data.get("title", "")).strip_edges()
	if title != "":
		elements.append(
			{"key": "title", "label": "// %s //" % title.to_upper(), "optional": true, "run": null}
		)
	# The purse is optional on an arranged shop: a painted till may already say it, and an author who
	# wants the number puts it somewhere.
	elements.append({"key": "coins", "label": _coin_lbl.text, "optional": true, "run": null})

	# Which item sits in which slot — pinned ones first, then the rest of the draw in order.
	_slot_items = JourneyData.assign_shop_slots(
		shop_data, _offered_ids, JourneyData.shop_offer_size(shop_data, _offered_ids)
	)
	for i: int in _slot_items.size():
		var element: Dictionary = _slot_element(i, str(_slot_items[i]))
		if element.is_empty():
			continue
		elements.append(element)

	# Leaving is not optional. An arranged shop hides its footer, and a shop with no way out is a trap
	# — so if the author placed no exit, one appears at the fallback position rather than not at all.
	elements.append(
		{
			"key": "leave",
			"label": _continue.text,
			"accent": UITheme.PURPLE_BRIGHT,
			"run": func() -> void: closed.emit(),
		}
	)

	_slot_controls = NodeLayout.apply(backdrop, shop_data, elements, _arranged_style())
	if _slot_controls.is_empty():
		return
	_arranged = true
	# The stock lives on the picture now, so the panel would only be over it.
	_panel.visible = false
	NodeLayout.hide_card(self)


# One shop slot as NodeLayout draws it: the item's art, its name, and what it costs right now. Rebuilt
# through _refresh_slot whenever that answer changes.
func _slot_element(index: int, id: String) -> Dictionary:
	if id == "":
		return {}  # a slot reserved for an item this visit did not draw
	var data: Dictionary = InventoryService.GetItemData(id)
	if data.is_empty():
		return {}
	var price: int = _price_of(data)
	var sub: String = "✓ OWNED"
	var accent: Color = UITheme.TOXIC_GREEN
	if not _purchased.get(id, false):
		var affordable: bool = CoinService.CanAfford(price)
		sub = _price_text(price) if affordable else "✕ ♦ %d" % price
		accent = UITheme.COIN if affordable else UITheme.STATUS_ERROR
	return {
		"key": "slot_%d" % index,
		"label": str(data.get("name", id)),
		"sub": sub,
		"image": str(data.get("image", "")),
		"image_fit":
		str(JourneyData.layout_slot(_shop_data, "slot_%d" % index).get("image_fit", "")),
		"accent": accent,
		# Owned, affordable or not: a colour that says something, so a style leaves the slot's outline in it.
		"accent_means_something": true,
		# An owned or unaffordable slot is placed and inert rather than missing — the same thing its
		# card does, and the shelf keeps its shape either way.
		"run":
		(
			Callable(self, "_buy_from_slot").bind(index, id)
			if not _purchased.get(id, false) and CoinService.CanAfford(price)
			else null
		),
	}


func _buy_from_slot(index: int, id: String) -> void:
	if _purchased.get(id, false):
		return
	var data: Dictionary = InventoryService.GetItemData(id)
	if not CoinService.SpendCoins(_price_of(data)):
		return
	InventoryService.AddItem(id)
	_purchased[id] = true
	_show_purchase_toast(str(data.get("name", id)))
	_refresh_slots()  # this one is owned now, and everything else may have become unaffordable


# Redraws every placed slot against the current purse. A slot whose buyability changed is rebuilt
# whole: its label, its colour and whether it responds are one answer, not three.
func _refresh_slots() -> void:
	if not _arranged:
		return

	# The coin readout is placed art like everything else, so it does not update itself — the badge it
	# was copied from lives inside the hidden panel. Without this a shop showed the balance the player
	# walked in with, however much they spent.
	if _slot_controls.has("coins"):
		NodeLayout.refill(
			_slot_controls["coins"],
			_shop_data,
			{"key": "coins", "label": _coin_lbl.text},
			_arranged_style()
		)
	for i: int in _slot_items.size():
		var key: String = "slot_%d" % i
		if not _slot_controls.has(key):
			continue  # more stock than the author placed room for
		var element: Dictionary = _slot_element(i, str(_slot_items[i]))
		if element.is_empty():
			continue
		var control: Button = _slot_controls[key]
		NodeLayout.refill(control, _shop_data, element, _arranged_style())
		control.disabled = not (element.get("run", null) is Callable)


# Fades + scales a freshly-added card in. Waits one frame so the flow container
# has assigned the card its size before the pivot is computed.
func _animate_card_in(card: Control, delay: float) -> void:
	card.modulate.a = 0.0
	await get_tree().process_frame
	if not is_instance_valid(card) or not card.is_inside_tree():
		return
	card.pivot_offset = card.size / 2.0
	card.scale = Vector2(0.92, 0.92)
	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(card, "modulate:a", 1.0, 0.22).set_delay(delay)
	(
		tween
		. tween_property(card, "scale", Vector2.ONE, 0.30)
		. set_delay(delay)
		. set_ease(Tween.EASE_OUT)
		. set_trans(Tween.TRANS_BACK)
	)


# Quick scale "pop" used as purchase feedback.
func _pulse_card(card: Control) -> void:
	card.pivot_offset = card.size / 2.0
	var tween: Tween = create_tween()
	tween.tween_property(card, "scale", Vector2(1.06, 1.06), 0.10).set_ease(Tween.EASE_OUT)
	tween.tween_property(card, "scale", Vector2.ONE, 0.16).set_ease(Tween.EASE_IN_OUT).set_trans(
		Tween.TRANS_CUBIC
	)


# A clear, held confirmation banner when an item is bought — the card pulse + the button flip to
# "OWNED" are easy to miss, so this slides a green banner down from the top for ~2s. Only the latest
# shows (a fresh purchase replaces the previous banner).
func _show_purchase_toast(item_name: String) -> void:
	if is_instance_valid(_purchase_toast):
		_purchase_toast.queue_free()
	var toast: PanelContainer = PanelContainer.new()
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(
		UITheme.PANEL_BG_DEEP.r, UITheme.PANEL_BG_DEEP.g, UITheme.PANEL_BG_DEEP.b, 0.95
	)
	s.border_color = UITheme.SUCCESS
	s.set_border_width_all(2)
	s.set_corner_radius_all(8)
	s.set_content_margin_all(12)
	toast.add_theme_stylebox_override("panel", ShopStyle.toast_box(_style, s))
	var lbl: Label = Label.new()
	lbl.text = tr("✓  %s  ADDED TO INVENTORY") % item_name.to_upper()
	lbl.add_theme_color_override("font_color", _on_deep(UITheme.SUCCESS))
	lbl.add_theme_font_size_override("font_size", 16)
	toast.add_child(lbl)
	_purchase_toast = toast
	add_child(toast)
	await get_tree().process_frame  # let it size before we place/animate it
	if not is_instance_valid(toast):
		return
	var rest_y: float = 24.0
	var hidden_y: float = -toast.size.y - 8.0
	toast.position = Vector2((size.x - toast.size.x) / 2.0, hidden_y)
	toast.modulate.a = 0.0
	var tin: Tween = create_tween().set_parallel(true)
	tin.tween_property(toast, "position:y", rest_y, 0.28).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	tin.tween_property(toast, "modulate:a", 1.0, 0.2)
	await tin.finished
	await get_tree().create_timer(2.0).timeout
	if not is_instance_valid(toast):
		return
	var tout: Tween = create_tween().set_parallel(true)
	tout.tween_property(toast, "position:y", hidden_y, 0.25).set_ease(Tween.EASE_IN)
	tout.tween_property(toast, "modulate:a", 0.0, 0.25)
	await tout.finished
	if is_instance_valid(toast):
		toast.queue_free()


# Brief scale tick on the coin badge whenever the balance changes.
func _pulse_coin_badge() -> void:
	_coin_badge.pivot_offset = _coin_badge.size / 2.0
	var tween: Tween = create_tween()
	tween.tween_property(_coin_badge, "scale", Vector2(1.12, 1.12), 0.09).set_ease(Tween.EASE_OUT)
	(
		tween
		. tween_property(_coin_badge, "scale", Vector2.ONE, 0.14)
		. set_ease(Tween.EASE_IN_OUT)
		. set_trans(Tween.TRANS_CUBIC)
	)


# Resolves which item ids to display from the shop's authored config.
# The logic lives in JourneyData.resolve_shop_offer (pure, shared with the
# journey auditor): "fixed" mode shows exactly the authored list; "pool" mode
# shows every guaranteed item plus random draws from the rest of the registry.
func _resolve_offer(shop_data: Dictionary) -> Array:
	return JourneyData.resolve_shop_offer(shop_data, InventoryService.GetAllItemIds())


# Item price after the per-shop multiplier, rounded to a whole coin.
func _price_of(data: Dictionary) -> int:
	return int(round(float(data.get("price", 0)) * _price_mult))


# A price as the shop shows it: FREE for nothing (a shop with a 0 multiplier, or a free item), else in coins.
func _price_text(price: int) -> String:
	return tr("FREE") if price <= 0 else "♦ %d" % price


# --------------------------------------------------------------------------
# Item cards
# --------------------------------------------------------------------------


func _make_card(id: String, data: Dictionary) -> Control:
	# Fixed card size — the HFlowContainer wraps cards into rows at this size.
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = CARD_SIZE_ON_THE_PAGE if _is_a_page() else CARD_SIZE_IN_A_PANEL
	card.add_theme_stylebox_override("panel", _card_stylebox(false))
	if StylePanel.draws_over_its_box(_style):
		card.draw.connect(func() -> void: StylePanel.draw_over_box(card, _style))

	var inner: MarginContainer = MarginContainer.new()
	inner.add_theme_constant_override("margin_left", 16)
	inner.add_theme_constant_override("margin_right", 16)
	inner.add_theme_constant_override("margin_top", 14)
	inner.add_theme_constant_override("margin_bottom", 14)
	card.add_child(inner)
	card.set_meta(CARD_CONTENT_META, inner)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(col)

	# Optional custom-item icon at the top of the card (still image; absent for built-in items).
	var icon_path: String = str(data.get("image", ""))
	if icon_path != "":
		var icon: JourneyImage = JourneyImage.new()
		icon.custom_minimum_size = Vector2(0, 88)
		col.add_child(icon)
		if not icon.show_path(
			icon_path, TextureRect.EXPAND_IGNORE_SIZE, TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		):
			icon.queue_free()

	# Category badge
	var category: String = data.get("category", "modifier")
	var badge: Label = Label.new()
	badge.text = "[ %s ]" % category.to_upper()
	badge.add_theme_color_override("font_color", _on_card(_style.glow, UITheme.PURPLE_TEXT))
	badge.add_theme_font_size_override("font_size", 10)
	if _is_a_page():
		badge.text = category.to_upper()
		badge.add_theme_stylebox_override("normal", ShopStyle.chip_box(_style))
		badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(badge)

	# Name
	var name_lbl: Label = Label.new()
	name_lbl.text = (data.get("name", "?") as String).to_upper()
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_color_override("font_color", _style.text)
	name_lbl.add_theme_font_size_override("font_size", 18)
	StyleFiles.give_heading_font(name_lbl, _style)
	if _style.is_apps_own:
		name_lbl.add_theme_font_override("font", UITheme.heading_font())
	col.add_child(name_lbl)

	# Description
	var desc_lbl: Label = Label.new()
	desc_lbl.text = data.get("description", "")
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc_lbl.add_theme_color_override("font_color", _style.quiet_words(UITheme.PURPLE_TEXT))
	desc_lbl.add_theme_font_size_override("font_size", 13)
	StyleFiles.give_story_font(desc_lbl, _style)
	col.add_child(desc_lbl)

	# How long it lasts once used.
	var dur_ms: int = JourneyData.item_play_ms(data)
	var dur_lbl: Label = Label.new()
	dur_lbl.text = tr("LASTS %d S") % int(dur_ms / 1000.0)
	dur_lbl.add_theme_color_override("font_color", _on_card(_style.second, UITheme.TEXT_HINT))
	dur_lbl.add_theme_font_size_override("font_size", 11)
	dur_lbl.visible = dur_ms > 0  # something used up at once (a key, a bail out) lasts no time at all
	col.add_child(dur_lbl)

	# BUY button, which carries the price.
	var buy: Button = Button.new()
	buy.text = "> BUY"
	buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ShopStyle.style_button(buy, UITheme.PURPLE_BRIGHT, _style.accent, _style)
	buy.pressed.connect(_on_buy_pressed.bind(id, buy, card))
	col.add_child(buy)

	_update_buy_button(id, buy, card)
	return card


func _on_buy_pressed(id: String, buy: Button, card: PanelContainer) -> void:
	if _purchased.get(id, false):
		return
	var data: Dictionary = InventoryService.GetItemData(id)
	var price: int = _price_of(data)
	if not CoinService.SpendCoins(price):
		return
	InventoryService.AddItem(id)
	_purchased[id] = true
	_update_buy_button(id, buy, card)
	_pulse_card(card)
	_show_purchase_toast(str(data.get("name", id)))


func _on_balance_changed(_balance: int) -> void:
	_refresh_coins()
	_pulse_coin_badge()
	# Placed slots price themselves against the purse, so they answer differently now.
	_refresh_slots()
	# Re-evaluate every offered card's affordability.
	for child: Control in _cards_flow.get_children():
		var buy: Button = child.find_child("*", true, false) as Button
		# Fallback: find by walking children (only one Button per card).
		buy = _first_button(child)
		if buy == null:
			continue
		var id: String = buy.get_meta("item_id", "")
		if id != "":
			_update_buy_button(id, buy, child as PanelContainer)
	_refresh_summary()


# The footer's line on the app's own page: how many things are on offer, and how many the purse still reaches.
func _refresh_summary() -> void:
	if _summary_lbl == null:
		return
	var within_reach: int = 0
	for id: String in _offered_ids:
		var data: Dictionary = InventoryService.GetItemData(id)
		if data.is_empty() or _purchased.get(id, false):
			continue
		if CoinService.CanAfford(_price_of(data)):
			within_reach += 1
	_summary_lbl.text = (
		tr("%d ITEMS  ·  YOU CAN AFFORD %d") % [_cards_flow.get_child_count(), within_reach]
	)


func _first_button(node: Node) -> Button:
	for child in node.get_children():
		if child is Button:
			return child
		var found: Button = _first_button(child)
		if found != null:
			return found
	return null


func _update_buy_button(id: String, buy: Button, card: PanelContainer) -> void:
	buy.set_meta("item_id", id)
	var data: Dictionary = InventoryService.GetItemData(id)
	var price: int = _price_of(data)

	if _purchased.get(id, false):
		buy.text = "✓ OWNED"
		buy.disabled = true
		card.add_theme_stylebox_override("panel", _card_stylebox(true))
		buy.add_theme_color_override("font_color", _on_deep(UITheme.TOXIC_GREEN))
		buy.add_theme_color_override("font_disabled_color", _on_deep(UITheme.TOXIC_GREEN))
		var owned_content: Control = card.get_meta(CARD_CONTENT_META, null)
		if owned_content != null:
			owned_content.modulate.a = 1.0
		return

	# What can't be afforded steps back and says how much is missing. Red is kept for things that go wrong.
	var affordable: bool = CoinService.CanAfford(price)
	if affordable:
		buy.text = tr("BUY") + "  ·  " + _price_text(price)
	else:
		buy.text = tr("♦ %d  ·  %d SHORT") % [price, price - CoinService.Balance]
	buy.disabled = not affordable
	var content: Control = card.get_meta(CARD_CONTENT_META, null)
	if content != null:
		content.modulate.a = 1.0 if affordable else ShopStyle.OUT_OF_REACH_ALPHA


func _refresh_coins() -> void:
	_coin_lbl.text = "♦ %d" % CoinService.Balance


func _input(event: InputEvent) -> void:
	# Esc: dismiss the shop (same as pressing the Continue button).
	if event.is_action_pressed("ui_cancel") and not _continue.disabled:
		_on_continue_pressed()
		get_viewport().set_input_as_handled()


func _on_continue_pressed() -> void:
	_continue.disabled = true
	_panel.pivot_offset = _panel.size / 2.0
	# Pop the panel out but keep the backdrop covering the play area — GameLoop's
	# transition fades black over it next, and frees this screen once the black
	# is opaque (don't fade the backdrop out or self-free, or the play area
	# behind would flash before the fade covers it).
	var tween: Tween = create_tween().set_parallel(true)
	var leaving_scale: Vector2 = Vector2.ONE if _is_a_page() else Vector2(0.92, 0.92)
	tween.tween_property(_panel, "scale", leaving_scale, 0.16).set_ease(Tween.EASE_IN)
	tween.tween_property(_panel, "modulate:a", 0.0, 0.16).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(func() -> void: emit_signal("closed"))


# ── Auto-advance countdown (journey opt-in; mirrors ForkScreen) ──────────────
func _start_countdown() -> void:
	_add_countdown_label()
	_time_left = float(auto_advance_secs)
	_timer_active = true
	_update_countdown_label()


func _process(delta: float) -> void:
	# GameLoop toggles set_process() while the map viewer is open, so this pauses there.
	if not _timer_active:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		_timer_active = false
		if not _continue.disabled:
			_on_continue_pressed()  # auto-continue — same exit as pressing Continue
		return
	_update_countdown_label()


# A small countdown pinned top-centre so the ticking clock is visible above the panel.
func _add_countdown_label() -> void:
	_countdown_lbl = Label.new()
	_countdown_lbl.anchor_left = 0.5
	_countdown_lbl.anchor_right = 0.5
	_countdown_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_countdown_lbl.offset_top = 18
	_countdown_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_lbl.add_theme_font_size_override("font_size", 15)
	_countdown_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_countdown_lbl)


func _update_countdown_label() -> void:
	if _countdown_lbl == null:
		return
	var secs: int = int(ceil(_time_left))
	_countdown_lbl.text = tr("AUTO-CONTINUE IN %d") % secs
	_countdown_lbl.add_theme_color_override(
		"font_color", UITheme.ERROR_SOFT if secs <= 5 else UITheme.DARK_TEXT
	)


# --------------------------------------------------------------------------
# Layout
# --------------------------------------------------------------------------


func _apply_layout() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0

	_backdrop.anchor_right = 1.0
	_backdrop.anchor_bottom = 1.0
	# Opaque so the paused round's frozen last frame doesn't bleed through behind the shop.
	_backdrop.color = Color(0.0, 0.0, 0.0, 1.0)

	_panel.anchor_left = 0.07
	_panel.anchor_right = 0.93
	_panel.anchor_top = 0.08
	_panel.anchor_bottom = 0.92

	_vbox.add_theme_constant_override("separation", 18)
	_header.add_theme_constant_override("separation", 12)

	# Replace the scene's fixed 3-wide CardsRow with a vertically-scrolling
	# wrapping grid so the shop can present any number of item cards.
	var cards_scroll: ScrollContainer = ScrollContainer.new()
	cards_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cards_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

	_cards_flow = HFlowContainer.new()
	_cards_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_flow.alignment = FlowContainer.ALIGNMENT_CENTER
	_cards_flow.add_theme_constant_override("h_separation", 16)
	_cards_flow.add_theme_constant_override("v_separation", 16)
	# A small horizontal inset so a full row's rightmost card border isn't clipped by the scroll's edge
	# (or the vertical scrollbar when the grid overflows and needs to scroll).
	var cards_margin: MarginContainer = MarginContainer.new()
	cards_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards_margin.add_theme_constant_override("margin_left", 14)
	cards_margin.add_theme_constant_override("margin_right", 14)
	cards_margin.add_child(_cards_flow)
	cards_scroll.add_child(cards_margin)

	var row_idx: int = _cards_row.get_index()
	_vbox.add_child(cards_scroll)
	_vbox.move_child(cards_scroll, row_idx)
	_cards_row.queue_free()
	if _is_a_page():
		_lay_out_as_a_page(cards_margin)


# Whether the shop is a whole page or a framed panel: the journey's style says which, and the app's own look is
# always a page.
func _is_a_page() -> bool:
	return ShopStyle.fills_the_page(_style)


# The shop as a whole page: a header (the shop's name, its line, the purse, MAP), the stock below it across the
# window, and a footer that holds CONTINUE and stays in view.
func _lay_out_as_a_page(cards_margin: MarginContainer) -> void:
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vbox.add_theme_constant_override("separation", 0)

	var header_strip: PanelContainer = PanelContainer.new()
	header_strip.add_theme_stylebox_override("panel", ShopStyle.header_box(_style))
	header_strip.custom_minimum_size.y = UITheme.HEADER_HEIGHT
	_vbox.remove_child(_header)
	header_strip.add_child(_header)
	_vbox.add_child(header_strip)
	_vbox.move_child(header_strip, 0)
	_header.add_theme_constant_override("separation", 16)

	# The shop's line sits beside its name and takes the room up to the purse.
	_vbox.remove_child(_subtitle)
	_header.add_child(_subtitle)
	_header.move_child(_subtitle, _title.get_index() + 1)
	_title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_subtitle.clip_text = true
	for in_the_header: Control in [_title, _subtitle]:
		in_the_header.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	cards_margin.add_theme_constant_override("margin_left", ShopStyle.PAGE_PAD_X)
	cards_margin.add_theme_constant_override("margin_right", ShopStyle.PAGE_PAD_X)
	cards_margin.add_theme_constant_override("margin_top", ShopStyle.PAGE_PAD_Y)
	cards_margin.add_theme_constant_override("margin_bottom", ShopStyle.PAGE_PAD_Y)
	_cards_flow.alignment = FlowContainer.ALIGNMENT_BEGIN

	var footer_row: HBoxContainer = _continue.get_parent()
	var footer_strip: PanelContainer = PanelContainer.new()
	footer_strip.add_theme_stylebox_override("panel", ShopStyle.footer_box(_style))
	_vbox.remove_child(footer_row)
	footer_strip.add_child(footer_row)
	_vbox.add_child(footer_strip)
	_summary_lbl = Label.new()
	_summary_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UITheme.style_label(_summary_lbl, UITheme.TEXT_HINT, 13)
	StylePanel.reletter(_summary_lbl, _style.text_dim, _style)
	footer_row.add_child(_summary_lbl)
	footer_row.move_child(_summary_lbl, 0)


# --------------------------------------------------------------------------
# Theme
# --------------------------------------------------------------------------


func _apply_theme() -> void:
	# Panel: cyberpunk-rundown — magenta border with amber accent edges.
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = UITheme.PANEL_BG_SHOP
	panel_style.border_color = UITheme.MAGENTA
	panel_style.border_width_left = 1
	panel_style.border_width_right = 1
	panel_style.border_width_top = 3
	panel_style.border_width_bottom = 3
	panel_style.shadow_color = Color(UITheme.MAGENTA.r, UITheme.MAGENTA.g, UITheme.MAGENTA.b, 0.45)
	panel_style.shadow_size = 24
	panel_style.content_margin_left = 28
	panel_style.content_margin_right = 28
	panel_style.content_margin_top = 22
	panel_style.content_margin_bottom = 22
	if _is_a_page():
		# Nothing is drawn round a page, and its name needs no marks to set it off from a panel's edge.
		_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		if _title.text.begins_with("//"):
			_title.text = _title.text.trim_prefix("//").trim_suffix("//").strip_edges()
		if _style.is_apps_own:
			_dress_the_apps_own_page()
			return
	else:
		StylePanel.dress(_panel, ShopStyle.panel_box(_style, panel_style), _style)

	_title.add_theme_color_override("font_color", _style.accent_words(UITheme.MAGENTA))
	StyleFiles.give_heading_font(_title, _style)
	_title.add_theme_font_size_override(
		"font_size", PAGE_TITLE_FONT_SIZE if _is_a_page() else PANEL_TITLE_FONT_SIZE
	)
	_title.uppercase = true

	# Coin badge
	var coin_style: StyleBoxFlat = StyleBoxFlat.new()
	coin_style.bg_color = Color(UITheme.AMBER.r, UITheme.AMBER.g, UITheme.AMBER.b, 0.10)
	coin_style.border_color = UITheme.AMBER
	coin_style.border_width_left = 1
	coin_style.border_width_right = 1
	coin_style.border_width_top = 1
	coin_style.border_width_bottom = 1
	coin_style.content_margin_left = 14
	coin_style.content_margin_right = 14
	coin_style.content_margin_top = 6
	coin_style.content_margin_bottom = 6
	_coin_badge.add_theme_stylebox_override("panel", ShopStyle.coin_badge_box(_style, coin_style))
	# Shrink-center like the MAP button (_add_map_button) instead of filling the header row: the
	# row is as tall as the 30 px Title, so a FILL badge stretched to that height and read as
	# bigger than the button beside it. Their content heights already match to within a pixel.
	_coin_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_coin_lbl.add_theme_color_override("font_color", _on_deep(UITheme.COIN))
	_coin_lbl.add_theme_font_size_override("font_size", 18)

	_subtitle.add_theme_color_override("font_color", _style.quiet_words(UITheme.DARK_TEXT))
	_subtitle.add_theme_font_size_override("font_size", 12)
	StyleFiles.give_story_font(_subtitle, _style)
	_subtitle.uppercase = true

	ShopStyle.style_continue_button(_continue, _style)


# The app's own page: a heading for its name, the purse as a plain figure in the colour of coins, and CONTINUE
# solid.
func _dress_the_apps_own_page() -> void:
	UITheme.style_heading(_title, PAGE_TITLE_FONT_SIZE)
	_title.uppercase = true

	_coin_badge.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_coin_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_coin_lbl.add_theme_color_override("font_color", UITheme.COIN)
	_coin_lbl.add_theme_font_size_override("font_size", 18)
	_coin_lbl.add_theme_font_override("font", BrandFont.figures())

	UITheme.style_label(_subtitle, UITheme.TEXT_HINT, 12)
	_subtitle.uppercase = true
	ShopStyle.style_continue_button(_continue, _style)


# ── The journey's style ──────────────────────────────────────────────────────


# The style a shop arranged on its backdrop is drawn in.
func _arranged_style() -> JourneyStyle:
	return _style


# A decorative colour for words on a card: the style's `styled` made readable on its surface, or in the app's own
# look `plain`, the colour the shop has always used there.
func _on_card(styled: Color, plain: Color) -> Color:
	return _style.apps_own_or(plain, _style.text_colour(styled))


# A colour that means something (coins, owned, insufficient, success), where it sits on a button, the coin badge or
# the banner: the colour mode's, made readable on the style's deep surface.
func _on_deep(colour: Color) -> Color:
	return ShopStyle.on_deep(colour, _style)


func _card_stylebox(owned: bool) -> StyleBoxFlat:
	return ShopStyle.card_box(_style, owned, _plain_card_box(owned))


# An item's card in the app's own look.
func _plain_card_box(owned: bool) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.CARD_BG_DIM if owned else UITheme.CARD_BG
	s.border_color = UITheme.TOXIC_GREEN if owned else UITheme.PURPLE_MID
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 2
	s.content_margin_left = 0
	s.content_margin_right = 0
	s.content_margin_top = 0
	s.content_margin_bottom = 0
	return s
