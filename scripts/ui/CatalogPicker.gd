class_name CatalogPicker
extends RefCounted

# The builder's "add from a catalog" menu, shared by every editor that builds a bundle of effects — effect
# rounds, custom items, boss forced modifiers and boss timeline windows — so all four look and behave the
# same: a search box, the choices in named groups, each with a one-line description, opened under the
# button that asked for it. Picking one closes the menu and hands its id to `on_pick`; Enter in the search box
# picks the first choice listed. The STARTS FROM pickers in ⏭ CONTINUES FROM use it for endings and nodes.
#
# `groups` is [{title: String, entries: [{id: Variant, label: String, desc: String}]}], and an entry may add
# `also_matches: [String]`. An empty group is left out; `empty_text` is what shows when there is nothing to
# offer at all. The builder's 🔍 FIND lists the canvas through it too (NodeSearch).

const LIST_SIZE: Vector2 = Vector2(340, 380)
# Clicking the button that opened the list closes it, as a dropdown does. The press on the button closes the
# list first (a click outside it), then the button's own click would open it again: the list notes on the
# button that it was closed by a press there, and the click that follows only takes that note away. A
# note older than this (a press that never became a click) is ignored.
const CLOSED_BY_ITS_BUTTON_META: StringName = &"catalog_picker_closed_by_its_button_at"
const CLOSED_BY_ITS_BUTTON_WINDOW_MS: int = 1500
# An entry can carry `also_matches`, words a search finds it by without showing them (🔍 FIND: a fork's
# choices, a storyboard's lines). When only one of those matched, it shows under the entry, cut to this many
# characters, starting this many before the match.
const SNIPPET_LENGTH: int = 60
const SNIPPET_LEAD: int = 20


static func open(
	anchor: Control,
	groups: Array,
	on_pick: Callable,
	search_hint: String = "Search…",
	empty_text: String = "Nothing left to add."
) -> void:
	if _was_just_closed_by(anchor):
		return
	var popup: PopupPanel = PopupPanel.new()
	anchor.get_viewport().add_child(popup)
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = UITheme.PANEL_BG
	panel_style.border_color = UITheme.PURPLE_BRIGHT
	panel_style.set_border_width_all(2)
	panel_style.set_content_margin_all(10)
	popup.add_theme_stylebox_override("panel", panel_style)
	popup.popup_hide.connect(
		func() -> void:
			_note_a_close_by(anchor)
			popup.queue_free()
	)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	popup.add_child(column)

	var search: LineEdit = LineEdit.new()
	search.placeholder_text = search_hint
	search.clear_button_enabled = true
	UITheme.style_line_edit(search)
	column.add_child(search)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = LIST_SIZE
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)

	var pick: Callable = func(id: Variant) -> void:
		popup.hide()
		on_pick.call(id)
	# Enter in the search box takes the first choice shown, so a few letters and Enter pick it.
	var first_shown: Array = []  # [id] of the first choice the list shows, or empty when none
	var fill: Callable = func(query: String) -> void:
		first_shown.clear()
		first_shown.append_array(
			_fill(list, groups, query.strip_edges().to_lower(), pick, empty_text)
		)
	search.text_changed.connect(fill)
	search.text_submitted.connect(
		func(_text: String) -> void:
			if not first_shown.is_empty():
				pick.call(first_shown[0])
	)
	fill.call("")

	# Under the button, kept on screen: a picker low in a long panel would otherwise open off the bottom.
	var view: Vector2 = anchor.get_viewport_rect().size
	popup.reset_size()
	var pos: Vector2 = anchor.global_position + Vector2(0, anchor.size.y + 4)
	pos.x = clampf(pos.x, 0.0, maxf(0.0, view.x - popup.size.x))
	if pos.y + popup.size.y > view.y:
		pos.y = maxf(0.0, anchor.global_position.y - popup.size.y - 4)  # flip above the button
	popup.position = Vector2i(pos)
	popup.popup()
	search.grab_focus()


# When the list closes because the mouse button went down on the button that opened it, notes so on the
# button (CLOSED_BY_ITS_BUTTON_META). Esc, a pick, or a click anywhere else leaves no note.
static func _note_a_close_by(anchor: Control) -> void:
	if not is_instance_valid(anchor) or not anchor.is_visible_in_tree():
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	if anchor.get_global_rect().has_point(anchor.get_global_mouse_position()):
		anchor.set_meta(CLOSED_BY_ITS_BUTTON_META, Time.get_ticks_msec())


# True, once, when the list `anchor` opens was closed a moment ago by a press on `anchor` itself: the click
# that press belongs to is the one closing it, not one asking for it again.
static func _was_just_closed_by(anchor: Control) -> bool:
	if not anchor.has_meta(CLOSED_BY_ITS_BUTTON_META):
		return false
	var closed_at: int = int(anchor.get_meta(CLOSED_BY_ITS_BUTTON_META))
	anchor.remove_meta(CLOSED_BY_ITS_BUTTON_META)
	return Time.get_ticks_msec() - closed_at <= CLOSED_BY_ITS_BUTTON_WINDOW_MS


# The groups' entries matching `query` (lower-cased; "" = all) by name or description, under their titles
# (a group with no title has no heading). Returns [id] of the first entry shown, or [] when none is.
static func _fill(
	list: VBoxContainer, groups: Array, query: String, pick: Callable, empty_text: String
) -> Array:
	for child: Node in list.get_children():
		child.queue_free()
	var first_shown: Array = []
	var shown: int = 0
	var any: bool = false
	for group: Dictionary in groups:
		var matches: Array = []
		for entry: Dictionary in group.get("entries", []):
			any = true
			var haystack: String = (
				(str(entry.get("label", "")) + " " + str(entry.get("desc", ""))).to_lower()
			)
			if query == "" or haystack.contains(query):
				matches.append(entry)
			else:
				# Matched only by words it doesn't show: show the one that matched, in place of its description.
				var snippet: String = matching_snippet(entry.get("also_matches", []), query)
				if snippet != "":
					var entry_with_snippet: Dictionary = entry.duplicate()
					entry_with_snippet["desc"] = "↳ " + snippet
					matches.append(entry_with_snippet)
		if matches.is_empty():
			continue
		var title: String = str(group.get("title", ""))
		if title != "":
			var heading: Label = Label.new()
			heading.text = title.to_upper()
			UITheme.style_label(heading, UITheme.PURPLE_TEXT, 10, true)
			list.add_child(heading)
		for entry: Dictionary in matches:
			list.add_child(_make_entry(entry, pick))
			if first_shown.is_empty():
				first_shown.append(entry.get("id"))
			shown += 1
	if shown == 0:
		var none: Label = Label.new()
		none.text = empty_text if not any else "No matches."
		none.add_theme_color_override("font_color", UITheme.DARK_TEXT)
		none.add_theme_font_size_override("font_size", 11)
		list.add_child(none)
	return first_shown


# The first of `words` that contains `query` (lower-cased), cut to a few words either side of the match so a
# long line still shows where it matched; "" when none does.
static func matching_snippet(words: Array, query: String) -> String:
	if query == "":
		return ""
	for word: Variant in words:
		var text: String = str(word)
		var at: int = text.to_lower().find(query)
		if at < 0:
			continue
		if text.length() <= SNIPPET_LENGTH:
			return text
		var start: int = clampi(at - SNIPPET_LEAD, 0, text.length() - SNIPPET_LENGTH)
		var snippet: String = text.substr(start, SNIPPET_LENGTH)
		if start > 0:
			snippet = "…" + snippet
		if start + SNIPPET_LENGTH < text.length():
			snippet += "…"
		return snippet
	return ""


# One choice: its name as the button, its description underneath.
static func _make_entry(entry: Dictionary, pick: Callable) -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	var button: Button = Button.new()
	button.text = str(entry.get("label", ""))
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button_subtle(button, UITheme.PURPLE_MID, 8, 6, 12)
	var id: Variant = entry.get("id")
	button.pressed.connect(func() -> void: pick.call(id))
	column.add_child(button)
	var desc_text: String = str(entry.get("desc", ""))
	if desc_text != "":
		var desc: Label = Label.new()
		desc.text = desc_text
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_color_override("font_color", UITheme.DARK_TEXT)
		desc.add_theme_font_size_override("font_size", 10)
		var indent: MarginContainer = MarginContainer.new()
		indent.add_theme_constant_override("margin_left", 8)
		indent.add_theme_constant_override("margin_bottom", 4)
		indent.add_child(desc)
		column.add_child(indent)
	return column
