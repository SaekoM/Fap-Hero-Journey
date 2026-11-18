extends Control

signal closed

const PANEL_WIDTH: int = 300
const SLIDE_TIME: float = 0.18

@onready var _backdrop: ColorRect = $Backdrop
@onready var _panel: PanelContainer = $Panel
@onready var _vbox: VBoxContainer = $Panel/VBox
@onready var _header: HBoxContainer = $Panel/VBox/HeaderRow
@onready var _title: Label = $Panel/VBox/HeaderRow/Title
@onready var _close_btn: Button = $Panel/VBox/HeaderRow/CloseButton
@onready var _subtitle: Label = $Panel/VBox/Subtitle
@onready var _empty_lbl: Label = $Panel/VBox/EmptyLabel
@onready var _scroll: ScrollContainer = $Panel/VBox/Scroll
@onready var _item_list: VBoxContainer = $Panel/VBox/Scroll/ItemList

# Set by GameLoop before the panel is added: the journey's style as the player sees it (StyleInEffect.in_effect).
# {} = the app's own, which leaves the inventory exactly as it has always been (InventoryStyle).
var journey_style: Dictionary = {}
var _style: JourneyStyle = null

# True while an activation animation is playing — blocks further card clicks
# until the inventory list rebuilds (cleared in _refresh).
var _activating: bool = false

# How far a refused card kicks sideways. Small: it is a "no", not an error the player caused.
const REFUSE_SHAKE_PX: float = 6.0

# The device lock is a plain property with no signal, so the panel watches it while open — an attack can
# start or finish with the inventory already on screen, and the cards have to follow.
var _device_held: bool = false

# Journey "stats" block at the bottom: the player-visible counters and their values. Built in code
# (the scene predates counters); kept live via GameState.CounterChanged while the panel is open.
var _stats_box: VBoxContainer = null


func _ready() -> void:
	# The backdrop and root cover the full viewport for slide animation only —
	# they must not block clicks to the game beneath.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.color = Color(0, 0, 0, 0)
	_style = StyleInEffect.for_screen(journey_style)
	_apply_layout()
	_apply_theme()
	_close_btn.pressed.connect(close)
	InventoryService.InventoryChanged.connect(_refresh)
	# Counters live in GameState, not InventoryService — refresh the stats block on its own signal so
	# an open panel updates when a counter changes.
	GameState.CounterChanged.connect(func(_n: String, _v: int, _d: int) -> void: _refresh_stats())
	_stats_box = VBoxContainer.new()
	_stats_box.add_theme_constant_override("separation", 4)
	_vbox.add_child(_stats_box)  # below the item scroll
	_refresh()
	_refresh_stats()
	_slide_in()


# Rebuilds the journey-stats list from the counters the author marked player-visible
# (the journey's counter registry); hidden entirely when the journey surfaces none.
func _refresh_stats() -> void:
	if _stats_box == null:
		return
	for c in _stats_box.get_children():
		c.queue_free()

	var defs: Array = GameState.Journey.get("counters", [])
	var shown: Array = JourneyData.shown_counter_names(defs)
	if shown.is_empty():
		return

	var hdr: Label = Label.new()
	hdr.text = "STATS"
	UITheme.style_label(hdr, UITheme.PURPLE_BRIGHT, 12, true)
	StylePanel.reletter(hdr, _style.text_colour(_style.second), _style)
	StyleFiles.give_heading_font(hdr, _style)
	_stats_box.add_child(HSeparator.new())
	_stats_box.add_child(hdr)

	for name: Variant in shown:
		var row: HBoxContainer = HBoxContainer.new()
		var n_lbl: Label = Label.new()
		n_lbl.text = JourneyData.counter_display_name(defs, str(name)).to_upper()
		n_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_label(n_lbl, UITheme.WHITE_SOFT, 12, false)
		StylePanel.reletter(n_lbl, _style.text, _style)
		row.add_child(n_lbl)
		var v_lbl: Label = Label.new()
		# A counter with a ceiling reads as "8 / 12": the number alone doesn't say how much is left,
		# which is the whole question an ammo count is asked.
		var def: Dictionary = JourneyData.counter_def(defs, str(name))
		var value: int = GameState.CounterValue(str(name))
		v_lbl.text = (
			"%d / %d" % [value, int(def.get("max", 0))]
			if bool(def.get("has_max", false))
			else str(value)
		)
		UITheme.style_label(v_lbl, UITheme.PURPLE_BRIGHT, 12, true)
		StylePanel.reletter(v_lbl, _style.text_colour(_style.second), _style)
		row.add_child(v_lbl)
		_stats_box.add_child(row)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# The device lock has no signal to connect to, so it is watched here while the panel is on screen: an
# attack can start or finish with the inventory already open, and the cards have to follow it rather
# than showing whatever was true when the panel was built.
func _process(_delta: float) -> void:
	if InventoryService.DeviceHeldByAttack == _device_held:
		return
	_device_held = InventoryService.DeviceHeldByAttack
	_refresh()


func close() -> void:
	emit_signal("closed")
	var tween: Tween = create_tween()
	tween.tween_property(_panel, "position:x", get_viewport_rect().size.x, SLIDE_TIME)
	tween.tween_callback(queue_free)


func _slide_in() -> void:
	var w: float = get_viewport_rect().size.x
	_panel.position.x = w
	var tween: Tween = create_tween()
	tween.tween_property(_panel, "position:x", w - PANEL_WIDTH, SLIDE_TIME)


# --------------------------------------------------------------------------
# Item list
# --------------------------------------------------------------------------


func _refresh() -> void:
	_activating = false
	_device_held = InventoryService.DeviceHeldByAttack
	for child in _item_list.get_children():
		child.queue_free()

	var items: Array = InventoryService.GetItems()
	_empty_lbl.visible = items.is_empty()
	_scroll.visible = not items.is_empty()

	for i in items.size():
		var data: Dictionary = items[i]
		_item_list.add_child(_make_item_row(i, data))


func _make_item_row(slot_idx: int, data: Dictionary) -> Control:
	var cls: Dictionary = _class_info(data.get("kind", ""))

	var boxes: Dictionary = InventoryStyle.row_boxes(
		cls["color"], _style, _plain_row_box(cls["color"])
	)
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if InventoryStyle.row_has_drawn_frame(_style):
		card.draw.connect(func() -> void: InventoryStyle.draw_row_frame(card, _style))

	var room: Vector2i = InventoryStyle.room_inside_a_row(_style)
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", room.x)
	margin.add_theme_constant_override("margin_right", room.x)
	margin.add_theme_constant_override("margin_top", room.y)
	margin.add_theme_constant_override("margin_bottom", room.y)
	card.add_child(margin)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	margin.add_child(col)

	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	col.add_child(top_row)

	var name_lbl: Label = Label.new()
	name_lbl.text = (data.get("name", "?") as String).to_upper()
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Clip + ellipsis so a long (e.g. custom) item name stays within its flex width instead of forcing
	# the row wider and running off the panel; the class tag + duration stay visible on the right.
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.add_theme_color_override("font_color", _style.text)
	name_lbl.add_theme_font_size_override("font_size", 14)
	# An item's name is a heading; what it does is story text (StyleFiles.give_story_font).
	StyleFiles.give_heading_font(name_lbl, _style)
	top_row.add_child(name_lbl)

	# Effect class tag — buff / debuff / modifier, colour-coded.
	var class_lbl: Label = Label.new()
	class_lbl.text = cls["glyph"] + " " + tr(cls["label"])
	class_lbl.add_theme_color_override("font_color", _meaning_colour(cls["color"]))
	class_lbl.add_theme_font_size_override("font_size", 10)
	top_row.add_child(class_lbl)

	var dur_lbl: Label = Label.new()
	var dur_ms: int = JourneyData.item_play_ms(data)
	dur_lbl.text = "%ds" % int(dur_ms / 1000.0)
	dur_lbl.add_theme_color_override("font_color", _quiet_colour())
	dur_lbl.add_theme_font_size_override("font_size", 11)
	top_row.add_child(dur_lbl)

	var desc_lbl: Label = Label.new()
	desc_lbl.text = data.get("description", "")
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_color_override("font_color", _quiet_colour())
	desc_lbl.add_theme_font_size_override("font_size", 11)
	StyleFiles.give_story_font(desc_lbl, _style)
	col.add_child(desc_lbl)

	var use_lbl: Label = Label.new()
	var held: bool = _held_by_boss(data)
	use_lbl.text = "✖ THE BOSS IS ATTACKING" if held else "> CLICK TO ACTIVATE"
	use_lbl.add_theme_color_override("font_color", _quiet_colour() if held else _prompt_colour())
	use_lbl.add_theme_font_size_override("font_size", 10)
	col.add_child(use_lbl)
	# Dimmed as well as relabelled: the card has to read as unavailable at a glance, before anyone has
	# started reading words on it.
	if held:
		card.modulate.a = 0.45

	# Let click events fall through every descendant to the card's gui_input.
	_set_mouse_filter_recursive(margin, Control.MOUSE_FILTER_IGNORE)
	var row: Dictionary = {
		"card": card,
		"use_label": use_lbl,
		"boxes": boxes,
		"words": _colours_at_rest([name_lbl, class_lbl, dur_lbl, desc_lbl, use_lbl]),
	}
	_dress_row(row, "normal")
	# A card the boss is holding answers nothing: it is not on offer.
	if not held:
		card.mouse_entered.connect(_on_row_pointer.bind(row, "hover"))
		card.mouse_exited.connect(_on_row_pointer.bind(row, "normal"))
	card.gui_input.connect(_on_card_input.bind(row, slot_idx))
	return InventoryStyle.with_room_round_it(card, _style)


# Each of `labels` with the colour its words have while the row is at rest.
func _colours_at_rest(labels: Array[Label]) -> Dictionary:
	var colours: Dictionary = {}
	for label: Label in labels:
		colours[label] = label.get_theme_color("font_color")
	return colours


# Shows `row` in `state` (one of InventoryStyle.ROW_STATES): its box, and its words as they read on that box.
func _dress_row(row: Dictionary, state: String) -> void:
	var box: StyleBoxFlat = row["boxes"][state]
	(row["card"] as Control).add_theme_stylebox_override("panel", box)
	var words: Dictionary = row["words"]
	for label: Label in words:
		label.add_theme_color_override(
			"font_color", InventoryStyle.words_on(words[label], box, _style)
		)


# The pointer comes over `row` or leaves it. A card on its way out keeps the look it left with.
func _on_row_pointer(row: Dictionary, state: String) -> void:
	if _activating:
		return
	_dress_row(row, state)


# An override item cannot interrupt a boss attack — InventoryService refuses it. The panel has to know
# the same thing, or it offers something that will be turned down.
#
# The flag is named for the takeover case, but GameLoop raises it for an authored ATTACKING stance too:
# what the player sees is "she is attacking", and it would be strange for that to mean two different
# things depending on how the move was built.
func _held_by_boss(data: Dictionary) -> bool:
	return InventoryService.DeviceHeldByAttack and str(data.get("category", "")) == "override"


# Classifies an item by its effect `kind` into a player-facing category.
# buff = helps the player, debuff = hinders, modifier = neutral change.
func _class_info(kind: String) -> Dictionary:
	match kind:
		"score_multiplier", "coin_jackpot":
			return {"label": "BUFF", "color": UITheme.TOXIC_GREEN, "glyph": "▲"}
		"block", "blackout":
			return {"label": "DEBUFF", "color": UITheme.ERROR_SOFT, "glyph": "▼"}
		_:
			return {"label": "MODIFIER", "color": UITheme.AMBER, "glyph": "◆"}


func _set_mouse_filter_recursive(node: Node, filter: int) -> void:
	if node is Control:
		(node as Control).mouse_filter = filter
	for child in node.get_children():
		_set_mouse_filter_recursive(child, filter)


func _on_card_input(event: InputEvent, row: Dictionary, slot_idx: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_activate_card(row, slot_idx)


# Plays the activation feedback — a bright flash, an "ACTIVATED" label swap, and
# a slide-out — then actually activates the item. A panel-wide guard blocks any
# further card clicks until the inventory list rebuilds.
func _activate_card(row: Dictionary, slot_idx: int) -> void:
	if _activating:
		return
	var card: Control = row["card"]
	var use_lbl: Label = row["use_label"]
	# Asked BEFORE the animation, not after it. The card used to play its whole "✓ ACTIVATED" flash and
	# slide-out and only then call ActivateItem — so a refused activation left the card visually gone
	# with nothing to rebuild it (the refusal path emits no InventoryChanged), and the item reappeared
	# the next time the panel was opened. The player was shown a use that never happened.
	var items: Array = InventoryService.GetItems()
	var data: Dictionary = items[slot_idx] if slot_idx < items.size() else {}
	if _held_by_boss(data):
		_refuse_card(card)
		return
	_activating = true
	# The item's OWN sound replaces the click rather than layering over it — an authored gunshot and a
	# generic UI blip firing together muddies both, and the point of the sound is that the item is that
	# thing. GameLoop plays it, on activation; this only stands down.
	if str(data.get("sound", "")) == "":
		UISound.item_use()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Pressed, as the style's button feel shows it, for as long as the card takes to leave.
	_dress_row(row, "pressed")
	use_lbl.text = "✓ ACTIVATED"
	use_lbl.add_theme_color_override(
		"font_color",
		InventoryStyle.words_on(
			_meaning_colour(UITheme.TOXIC_GREEN), row["boxes"]["pressed"], _style
		)
	)

	var tw: Tween = create_tween()
	# Bright flash.
	tw.tween_property(card, "modulate", Color(1.8, 1.8, 1.8, 1.0), 0.09)
	# Slide right + fade out together.
	tw.tween_property(card, "modulate:a", 0.0, 0.24).set_ease(Tween.EASE_IN)
	(
		tw
		. parallel()
		. tween_property(card, "position:x", card.position.x + 90.0, 0.24)
		. set_ease(Tween.EASE_IN)
		. set_trans(Tween.TRANS_CUBIC)
	)
	# Activate once the card has visually left — InventoryChanged → _refresh().
	tw.tween_callback(func() -> void: InventoryService.ActivateItem(slot_idx))


# Says no without spending anything: a short shake and a flash of the danger colour, leaving the card
# exactly where it was. The reason is already on the card itself, so this only has to register that the
# click was heard and declined.
func _refuse_card(card: Control) -> void:
	UISound.error()
	var origin: float = card.position.x
	var shake: Tween = create_tween()
	shake.tween_property(card, "position:x", origin + REFUSE_SHAKE_PX, 0.05)
	shake.tween_property(card, "position:x", origin - REFUSE_SHAKE_PX, 0.05)
	shake.tween_property(card, "position:x", origin, 0.05)
	shake.parallel().tween_property(card, "modulate", Color(1.6, 0.7, 0.7, 0.45), 0.05)
	shake.tween_property(card, "modulate", Color(1.0, 1.0, 1.0, 0.45), 0.1)


# --------------------------------------------------------------------------
# Layout / theme
# --------------------------------------------------------------------------


func _apply_layout() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0

	_backdrop.anchor_right = 1.0
	_backdrop.anchor_bottom = 1.0

	# Panel: anchored to the right edge, full height.
	_panel.anchor_left = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_right = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -PANEL_WIDTH
	_panel.offset_right = 0
	_panel.offset_top = 0
	_panel.offset_bottom = 0
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)

	_vbox.add_theme_constant_override("separation", 12)
	_header.add_theme_constant_override("separation", 8)
	_item_list.add_theme_constant_override("separation", InventoryStyle.gap_between_rows(_style))


func _apply_theme() -> void:
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = UITheme.PANEL_BG_DEEP
	panel_style.border_color = UITheme.PURPLE_BRIGHT
	panel_style.border_width_left = 3
	panel_style.content_margin_left = 18
	panel_style.content_margin_right = 18
	panel_style.content_margin_top = 18
	panel_style.content_margin_bottom = 18
	_panel.add_theme_stylebox_override("panel", InventoryStyle.drawer_box(_style, panel_style))
	_panel.draw.connect(_draw_drawer_picture)

	_title.add_theme_color_override("font_color", _style.accent_words(UITheme.PURPLE_BRIGHT))
	StyleFiles.give_heading_font(_title, _style)
	_title.add_theme_font_size_override("font_size", 20)
	_title.uppercase = true

	_subtitle.add_theme_color_override("font_color", _quiet_colour())
	_subtitle.add_theme_font_size_override("font_size", 11)
	_subtitle.uppercase = true

	_empty_lbl.add_theme_color_override("font_color", _quiet_colour())
	_empty_lbl.add_theme_font_size_override("font_size", 13)
	_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	InventoryStyle.style_close_button(_close_btn, _style)


# An item's row in the app's own look. `accent` colours the card outline — a bold left stripe plus a thin
# border — so the item's effect class (buff / debuff / modifier) reads at a glance.
func _plain_row_box(accent: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.CARD_BG
	s.border_color = accent
	s.border_width_left = 4
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 1
	s.corner_radius_top_left = 4
	s.corner_radius_top_right = 4
	s.corner_radius_bottom_left = 4
	s.corner_radius_bottom_right = 4
	return s


# ── The journey's style ──────────────────────────────────────────────────────


# The style's picture down the drawer. Docked to the side, so it runs the drawer's whole height, beside its edge.
# It draws nothing for a style with no picture.
func _draw_drawer_picture() -> void:
	StylePanel.draw_picture_in(
		_panel,
		Rect2(Vector2.ZERO, _panel.size).grow_side(
			SIDE_LEFT, -float(InventoryStyle.DRAWER_EDGE_WIDTH)
		),
		_style
	)


func _quiet_colour() -> Color:
	return _style.quiet_words(UITheme.DARK_TEXT)


# "CLICK TO ACTIVATE".
func _prompt_colour() -> Color:
	return _style.accent_words(UITheme.AMBER)


# A colour that means something (an item's class, activated): the colour mode's, made readable on the style's
# surface.
func _meaning_colour(colour: Color) -> Color:
	return _style.meaning_words(colour)
