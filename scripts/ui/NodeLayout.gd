class_name NodeLayout
extends RefCounted

# Draws a node's controls ONTO its backdrop, where the author arranged them — a checkpoint's SAVE on a
# campfire, a fork's choices on painted doors.
#
# Shared by every screen that can be arranged, because the rule that matters is easy to get wrong in
# one of them and not the others: AN ESSENTIAL CONTROL IS ALWAYS DRAWN. Arranging a node hides its
# usual card, so anything that only existed on that card is gone — and an author who placed SAVE but
# not CONTINUE would strand the player on a screen with no way forward. Essential elements the author
# never placed fall back to a default position instead of vanishing.
#
# Optional elements — a title, a description — are the opposite: absent unless placed, because they are
# decoration and an author arranging a picture may deliberately want neither.
#
# Every position is in the BACKDROP IMAGE's coordinates, so a control stays on the thing it was placed
# on when the window changes shape (see JourneyImage.image_to_screen).

# Where an essential-but-unplaced element goes, and how far each subsequent one is nudged so two of
# them do not land on top of each other.
const FALLBACK_STEP: float = 0.14
# How far a locked choice is dimmed: still readable, plainly not available.
const LOCKED_TINT: Color = Color(1, 1, 1, 0.55)

# Under a journey's style (MiniGameStyle; MINIGAMES_DESIGN.md → "Journey style", the arranged pass) a control whose
# author gave it no colours takes the style: its plate is the style's surface, its words the style's text, its
# outline the style's edge, and its corners the frame's. A colour the author set on a slot still wins, and a slot
# with no plate keeps white outlined words, since they sit straight on the painting.
const STYLE_PLATE_ALPHA: float = 0.84
const STYLE_PLATE_HOVER_ALPHA: float = 0.94
const STYLE_OUTLINE_ALPHA: float = 0.72
const STYLE_DISABLED_PLATE_ALPHA: float = 0.78
const STYLE_DISABLED_OUTLINE_ALPHA: float = 0.45
const STYLE_DISABLED_TEXT_ALPHA: float = 0.45
# The halo that keeps words readable on a painting, and on the app's own dark plate.
const WORDS_OUTLINE: Color = Color(0, 0, 0, 0.85)


# `elements` is [{key, label, accent, run, optional}]. Returns the controls it drew, keyed by element —
# empty when nothing was, which is the caller's signal to keep its own card.
#
# Handing the controls back rather than a bare yes/no because a shop has to keep hold of them: a slot's
# price changes when coins are spent and its state changes when the item is bought, so something has to
# be able to find that slot again afterwards.
#
# `style` is the journey's style, or null for a journey that brings no look of its own: the controls are then
# exactly as they have always been.
static func apply(
	backdrop: JourneyImage, node: Dictionary, elements: Array, style: MiniGameStyle = null
) -> Dictionary:
	var drawn: Dictionary = {}
	if backdrop == null or not JourneyData.has_layout(node):
		return drawn

	var fallbacks: int = 0
	for element: Dictionary in elements:
		var key: String = str(element["key"])
		var slot: Dictionary = JourneyData.layout_slot(node, key)
		if slot.is_empty():
			if bool(element.get("optional", false)):
				continue  # decoration the author chose not to place
			slot = _fallback_slot(fallbacks)
			fallbacks += 1
		var control: Button = _make_hotspot(backdrop, slot, element, style)
		backdrop.add_child(control)
		drawn[key] = control
	return drawn


# Replaces what is inside an already-placed control — for a slot whose contents change while the screen
# is open, like a shop item that has just been bought. The control keeps its position; what it says changes, and
# so does its outline, when the element's accent means something and has changed (a slot now owned).
static func refill(
	control: Button, node: Dictionary, element: Dictionary, style: MiniGameStyle = null
) -> void:
	for child: Node in control.get_children():
		control.remove_child(child)
		child.queue_free()
	var slot: Dictionary = JourneyData.layout_slot(node, str(element["key"]))
	control.add_child(_content_for(slot, element, style))
	if _is_a_look(style):
		dress_hotspot(control, slot, element, style)


# ── A placed control's look ──────────────────────────────────────────────────


# Whether `style` gives the placed controls a look of its own. With none given, or the app's own, they are exactly
# as their author made them.
static func _is_a_look(style: MiniGameStyle) -> bool:
	return style != null and not style.is_apps_own


# Whether `slot`'s plate is the style's: there is a style, the slot has a plate, and its author gave the plate no
# colour of their own.
static func has_style_plate(slot: Dictionary, style: MiniGameStyle) -> bool:
	return (
		_is_a_look(style) and bool(slot.get("backing", true)) and not _has_own_colour(slot, "plate")
	)


# The colour of a placed control's words: its author's, else the style's on the style's plate, else white.
static func words_colour(slot: Dictionary, style: MiniGameStyle) -> Color:
	var fallback: Color = style.text if has_style_plate(slot, style) else UITheme.WHITE_SOFT
	return JourneyData.slot_color(slot, "text", fallback)


# The colour of a placed control's outline: its author's; else, under a style, the element's accent when that
# accent means something (a shop slot that is owned, affordable or not) and otherwise the style's edge, lit to its
# accent under the pointer; else the element's accent, as it has always been.
static func outline_colour(
	slot: Dictionary, element: Dictionary, style: MiniGameStyle, hovered: bool
) -> Color:
	var accent: Color = element.get("accent", UITheme.CYAN) as Color
	if not _is_a_look(style):
		return JourneyData.slot_color(slot, "outline", accent)
	var styles_own: Color = style.accent if hovered else style.edge
	if bool(element.get("accent_means_something", false)):
		styles_own = accent
	return JourneyData.slot_color(slot, "outline", styles_own)


# One state of a placed control's box. Without a style it is UITheme's, unchanged.
static func hotspot_box(
	slot: Dictionary, element: Dictionary, style: MiniGameStyle, hovered: bool
) -> StyleBoxFlat:
	var accent: Color = element.get("accent", UITheme.CYAN) as Color
	var outline: Color = outline_colour(slot, element, style, hovered)
	var box: StyleBoxFlat = UITheme.layout_hotspot_style(
		JourneyData.slot_color(slot, "plate", accent),
		outline,
		bool(slot.get("backing", true)),
		hovered,
		bool(slot.get("show_outline", true))
	)
	if not _is_a_look(style):
		return box
	if has_style_plate(slot, style):
		box.bg_color = Color(
			style.surface, STYLE_PLATE_HOVER_ALPHA if hovered else STYLE_PLATE_ALPHA
		)
	MiniGamePanel.give_button_corners(box, style)
	return box


# The box of a placed control that can't be pressed, under a style: quieter, on the style's deeper surface.
static func disabled_hotspot_box(
	slot: Dictionary, element: Dictionary, style: MiniGameStyle
) -> StyleBoxFlat:
	var box: StyleBoxFlat = hotspot_box(slot, element, style, false)
	if has_style_plate(slot, style):
		box.bg_color = Color(style.surface_deep, STYLE_DISABLED_PLATE_ALPHA)
	box.border_color = Color(box.border_color, STYLE_DISABLED_OUTLINE_ALPHA)
	if bool(slot.get("show_outline", true)):
		box.set_border_width_all(1)
	return box


# Dresses a placed control in `style`: its box in every state.
static func dress_hotspot(
	button: Button, slot: Dictionary, element: Dictionary, style: MiniGameStyle
) -> void:
	var lit: StyleBoxFlat = hotspot_box(slot, element, style, true)
	button.add_theme_stylebox_override("normal", hotspot_box(slot, element, style, false))
	button.add_theme_stylebox_override("hover", lit)
	button.add_theme_stylebox_override("pressed", lit)
	button.add_theme_stylebox_override("focus", lit)
	button.add_theme_stylebox_override("disabled", disabled_hotspot_box(slot, element, style))


# What goes inside the control placed at `slot`: the element's art and words, in the colours the slot and the
# style give them. A slot may draw its art and nothing else, so its label is dropped here, for every screen.
static func _content_for(slot: Dictionary, element: Dictionary, style: MiniGameStyle) -> Control:
	var content: Dictionary = element
	if not bool(slot.get("show_label", true)):
		content = element.duplicate()
		content["label"] = ""
		content["sub"] = ""
	var plate_style: MiniGameStyle = style if has_style_plate(slot, style) else null
	return make_hotspot_content(content, words_colour(slot, style), plate_style)


static func _has_own_colour(slot: Dictionary, key: String) -> bool:
	return Color.html_is_valid(str(slot.get(key, "")).strip_edges())


# Hides the card behind an arranged node and lets clicks through to the art.
#
# The dim over the backdrop drops too: that heavy scrim exists to keep a CARD's text readable, and
# there is no longer a card. Left alone, an author would arrange against a bright picture in the editor
# and meet a murky one in play.
static func hide_card(host: Control) -> void:
	for child: Node in host.get_children():
		if child is PanelContainer:
			(child as Control).visible = false
		elif child is ColorRect:
			SettingBackdrop.lift_scrim(child as Control)
			# A Control stops mouse events by default, and this one covers the whole screen ABOVE the
			# backdrop — so it swallows every click meant for the controls placed underneath it.
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


static func _fallback_slot(index: int) -> Dictionary:
	var slot: Dictionary = JourneyData.LAYOUT_SLOT_DEFAULT.duplicate()
	slot["y"] = clampf(float(slot["y"]) + FALLBACK_STEP * index, 0.0, 0.92)
	slot["backing"] = true  # unplaced means unconsidered, so give it the readable default
	return slot


# One placed control: sized and positioned from its image-space slot, following the art as the window
# changes shape. Its plate and outline colours are the author's, falling back to the element's accent.
static func _make_hotspot(
	backdrop: JourneyImage, slot: Dictionary, element: Dictionary, style: MiniGameStyle
) -> Button:
	var area: Rect2 = Rect2(
		float(slot.get("x", 0.0)),
		float(slot.get("y", 0.0)),
		float(slot.get("w", 0.1)),
		float(slot.get("h", 0.1))
	)
	var accent: Color = element.get("accent", UITheme.CYAN) as Color

	var text_color: Color = words_colour(slot, style)
	var button: Button = Button.new()
	UITheme.style_layout_hotspot(
		button,
		JourneyData.slot_color(slot, "plate", accent),
		JourneyData.slot_color(slot, "outline", accent),
		text_color,
		bool(slot.get("backing", true)),
		bool(slot.get("show_outline", true))
	)
	if _is_a_look(style):
		dress_hotspot(button, slot, element, style)
	button.add_child(_content_for(slot, element, style))
	# A locked choice is dimmed as well as unclickable, and keeps its lock line even on an art-only slot.
	if str(element.get("locked_text", "")) != "":
		button.modulate = LOCKED_TINT
	if element.get("run", null) is Callable:
		button.pressed.connect(element["run"] as Callable)
	else:
		button.disabled = true  # a label placed for information rather than to be pressed
	button.tooltip_text = str(element.get("tooltip", ""))

	var place: Callable = func() -> void:
		var screen: Rect2 = backdrop.image_to_screen(area)
		button.position = screen.position
		button.size = screen.size
	backdrop.resized.connect(place)
	place.call()
	return button


# What goes INSIDE a placed control: the choice's own art, then its name over its description.
#
# The label is built as child Labels rather than the Button's `text`, because a choice carries a name
# AND a description and those want different sizes — which one text property cannot give them.
#
# Public because the builder's arrangement editor draws its boxes with it too. The preview and the
# played control being built by ONE function is what stops them drifting apart: an author arranging
# against a plain box and meeting a picture in play would be arranging blind.
#
# `plate_style` is the journey's style when these words sit on its plate, and null when they sit on the app's own
# dark plate or straight on the painting. On the style's plate they need no halo, and the lock line is made
# readable on its surface.
static func make_hotspot_content(
	element: Dictionary, color: Color, plate_style: MiniGameStyle = null
) -> Control:
	var halo: Color = WORDS_OUTLINE
	var lock_colour: Color = UITheme.AMBER
	if _is_a_look(plate_style):
		halo = Color(plate_style.surface, 0.0)
		lock_colour = plate_style.text_colour(UITheme.AMBER)
	var holder: Control = Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.clip_contents = true

	var image_path: String = str(element.get("image", ""))
	if image_path != "":
		var art: JourneyImage = JourneyImage.new()
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(art)
		# The choice's OWN fit, the same one its card would have used — covered by default, because a
		# slot placed over a painted door wants filling rather than letterboxing inside itself.
		art.show_path(
			image_path,
			TextureRect.EXPAND_IGNORE_SIZE,
			JourneyImage.stretch_for_fit(
				str(element.get("image_fit", "")), TextureRect.STRETCH_KEEP_ASPECT_COVERED
			)
		)

	var box: VBoxContainer = VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	holder.add_child(box)

	var label: String = str(element.get("label", ""))
	if label != "":
		box.add_child(_hotspot_line(label, color, 15, 4, halo))
	var sub: String = str(element.get("sub", ""))
	if sub != "":
		# Dimmed rather than a different colour: it is the same voice, said quieter.
		box.add_child(_hotspot_line(sub, Color(color.r, color.g, color.b, 0.78), 11, 3, halo))
	# What a locked choice still needs ("🔒 REQUIRES KEY"). Not a label, so a slot that hides its label
	# still shows it.
	var locked: String = str(element.get("locked_text", ""))
	if locked != "":
		box.add_child(_hotspot_line(locked, lock_colour, 12, 4, halo))
	return holder


static func _hotspot_line(
	text: String, color: Color, size: int, outline: int, halo: Color
) -> Label:
	var line: Label = Label.new()
	line.text = text
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_color_override("font_color", color)
	line.add_theme_color_override("font_outline_color", halo)
	line.add_theme_constant_override("outline_size", outline)
	line.add_theme_font_size_override("font_size", size)
	return line
