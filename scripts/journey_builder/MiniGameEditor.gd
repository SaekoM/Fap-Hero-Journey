class_name MiniGameEditor
extends RefCounted

# The builder's mini-game authoring: the library in JOURNEY INFO (each game set up once), the editor for
# one game (its knobs, attempts, retry cost and tiers or ladder), and the side panel of a mini-game node
# (which game it plays, and what is behind it). MINIGAMES_DESIGN.md → "Reuse — a journey-level library".
#
# Edits go straight into the live definition in `_owner._journey_minigames`; structural edits (adding a
# tier, a rung) re-normalize it and rebuild the editor, so the fields always show the canonical shape.
# Reward fields reuse the side panel's own flag / counter / item pickers, so a tier's rewards read exactly
# like a round's.

const KIND_NAMES: Dictionary = {
	SafeCrackerGame.KIND: "Safe-Cracker",
	DoubleOrNothingGame.KIND: "Double or Nothing",
	QuickTimeEventGame.KIND: "Quick-Time Event",
	StopTheBarGame.KIND: "Stop the Bar",
	HoldReleaseGame.KIND: "Hold & Release",
	PushYourLuckGame.KIND: "Push Your Luck",
	ShellGame.KIND: "Shell Game",
	EchoGame.KIND: "Echo",
	MemoryPairsGame.KIND: "Memory Pairs",
	SlidePuzzleGame.KIND: "Slide Puzzle",
	QuizGame.KIND: "Quiz",
	RedLightGame.KIND: "Red Light, Green Light",
}
# The games a node can host, in the order the builder offers them. Quick-Time Event runs on a boss
# timeline instead (phase 3).
const NODE_KINDS: Array[String] = [
	SafeCrackerGame.KIND,
	DoubleOrNothingGame.KIND,
	StopTheBarGame.KIND,
	HoldReleaseGame.KIND,
	PushYourLuckGame.KIND,
	ShellGame.KIND,
	EchoGame.KIND,
	MemoryPairsGame.KIND,
	SlidePuzzleGame.KIND,
	QuizGame.KIND,
	RedLightGame.KIND,
]
# A mini-game is meant to be over within this (owner, 2026-11-12).
const QUICK_GAME_SECS: int = 300
const INTRO_FIELD_HEIGHT: float = 72.0
const LINES_FIELD_HEIGHT: float = 58.0
const WORD_LABEL_WIDTH: float = 190.0
const QTE_KEY_COLUMNS: int = 11
const QTE_KEY_BUTTON_SIZE: float = 34.0
const LIBRARY_KINDS: Array[String] = [
	SafeCrackerGame.KIND,
	DoubleOrNothingGame.KIND,
	StopTheBarGame.KIND,
	HoldReleaseGame.KIND,
	PushYourLuckGame.KIND,
	ShellGame.KIND,
	EchoGame.KIND,
	MemoryPairsGame.KIND,
	SlidePuzzleGame.KIND,
	QuizGame.KIND,
	RedLightGame.KIND,
	QuickTimeEventGame.KIND,
]
# How far above the current top a new pot tier starts.
const POT_TIER_STEP: int = 20
# The type a new game starts as. Its editor opens on GAME TYPE, where the creator picks what it really is.
const NEW_GAME_KIND: String = SafeCrackerGame.KIND
# What a game keeps when its type changes: everything that isn't about how one particular game plays.
const KEPT_ACROSS_TYPES: Array[String] = [
	"id", "name", "attempts", "retry_cost", "retry_when", "intro_text", "accent_color"
]

# What each game-character moment is called in the editor.
const MOMENT_LABELS: Dictionary = {
	"idle": "AT REST",
	"opened": "NUMBER OPENED",
	"wrong": "WRONG TRY",
	"success": "LOCK OPENED",
	"failed": "FAILED",
	"win": "ON A WIN",
	"bust": "ON A BUST",
	"hit": "IN THE ZONE",
	"miss": "MISSED",
	"passed": "PASSED",
	"banked": "ON BANKING",
	"right": "RIGHT PICK",
	"in_time": "IN TIME",
	"off": "OFF THE BEAT",
	"match": "A MATCH",
	"mistake": "A MISTAKE",
	"all_found": "ALL FOUND",
	"solved": "SOLVED",
}

const LIBRARY_MODAL_SIZE: Vector2i = Vector2i(600, 560)
const STYLE_MODAL_SIZE: Vector2i = Vector2i(1360, 900)
# The choices keep this width, and the sample beside them takes the rest.
const STYLE_CHOICES_WIDTH: float = 430.0
# Room kept clear on the right of the choices for their scroll bar, so it never lies over a button.
const STYLE_SCROLL_BAR_ROOM: int = 16
const STYLE_PREVIEW_BUTTON_FONT_SIZE: int = 11
# The screens the style editor can show the style on, as their buttons are lettered.
const STYLE_PREVIEW_STORYBOARD: String = "STORYBOARD"
const STYLE_PREVIEW_FORK: String = "FORK"
const STYLE_PREVIEW_SHOP: String = "SHOP"
const STYLE_PREVIEW_ROUND: String = "ROUND"
const STYLE_PREVIEW_MAP: String = "MAP"
const STYLE_PREVIEW_END: String = "END SCREEN"
const STYLE_PREVIEW_MINIGAME: String = "MINI-GAME"
const COINS_LIMIT: int = 99999

var _owner: JourneyBuilder
var _panel: BuilderSidePanel
var _manage_btn: Button = null
var _library_list: VBoxContainer = null  # the open library modal's rows, else null
# {"<game id>|<type>": definition}: each game as it was left under a type it has since been changed from, so
# changing back restores it. Kept for the builder session only.
var _left_as_type: Dictionary = {}
var _style_summary: Label = null  # JOURNEY INFO's line saying what the journey's style is, else null or freed
# The open game editor's sample of the journey's style in the game's accent colour, else null or freed.
var _game_style_sample: JourneyStylePicker.Sample = null


func _init(owner: JourneyBuilder, panel: BuilderSidePanel) -> void:
	_owner = owner
	_panel = panel


# ── JOURNEY INFO entry point ─────────────────────────────────────────────────


func make_library_section() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var header: Label = Label.new()
	header.text = "MINI-GAMES"
	UITheme.style_label(header, UITheme.MINIGAME, 13)
	box.add_child(header)
	(
		box
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"Games set up once and played by mini-game nodes, or by boss encounters for a QTE. Each "
						+ "ends in a tier, and each tier pays out like a round's rewards."
					)
				)
			)
		)
	)
	_manage_btn = Button.new()
	_manage_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(_manage_btn, UITheme.PURPLE_MID)
	_manage_btn.pressed.connect(open_library)
	_update_manage_label()
	box.add_child(_manage_btn)
	return box


# ── JOURNEY STYLE ────────────────────────────────────────────────────────────


# The journey's style in JOURNEY INFO: what it is now, and a button that opens its editor.
func make_style_section() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var header: Label = Label.new()
	header.text = "JOURNEY STYLE"
	UITheme.style_label(header, UITheme.MINIGAME, 13)
	box.add_child(header)
	(
		box
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"The look and sound this journey brings with it. Every screen inside the journey takes it, "
						+ "unless a game has a style of its own; other screens will follow. A player can turn journey "
						+ "styles off, and their colour mode always wins over a style's colours."
					)
				)
			)
		)
	)
	_style_summary = _panel._side_hint("")
	box.add_child(_style_summary)
	_update_style_summary()
	var edit_btn: Button = Button.new()
	edit_btn.text = "✎ EDIT STYLE"
	edit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(edit_btn, UITheme.PURPLE_MID)
	edit_btn.pressed.connect(open_style_editor)
	box.add_child(edit_btn)
	return box


# What the summary in JOURNEY INFO says for `stored`. A rendition with no style of its own names its parent's.
static func style_summary_text(
	stored: Dictionary, in_rendition: bool, parents: Dictionary
) -> String:
	if in_rendition and JourneyStyle.normalize(stored).is_empty():
		return "The parent's style (%s)" % JourneyStyle.summary(parents)
	return JourneyStyle.summary(stored)


func _update_style_summary() -> void:
	if is_instance_valid(_style_summary):
		_style_summary.text = style_summary_text(
			_owner._journey_style, _owner._rendition_mode, _owner._rendition_parent_style
		)


func open_style_editor() -> void:
	var parts: Dictionary = UITheme.build_centered_modal(
		"JOURNEY STYLE", UITheme.MINIGAME, STYLE_MODAL_SIZE
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	_owner.add_child(modal)

	# The choices on the left, which scroll when a custom style grows long, and the sample on the right, which is
	# always in view.
	var columns: HBoxContainer = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(columns)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(STYLE_CHOICES_WIDTH, 0.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_child(scroll)
	var style_picker: JourneyStylePicker = JourneyStylePicker.new()
	style_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_picker.offers_files = true
	var beside_the_scroll_bar: MarginContainer = MarginContainer.new()
	beside_the_scroll_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	beside_the_scroll_bar.add_theme_constant_override("margin_right", STYLE_SCROLL_BAR_ROOM)
	beside_the_scroll_bar.add_child(style_picker)
	scroll.add_child(beside_the_scroll_bar)
	# A rendition can go without a style of its own and play with what it is built on.
	var inherit_label: String = "The parent's style" if _owner._rendition_mode else ""
	style_picker.setup(_owner._journey_style, inherit_label, _owner._rendition_parent_style)
	style_picker.changed.connect(_on_journey_style_changed)
	columns.add_child(_make_style_previews(style_picker))

	var close_btn: Button = Button.new()
	close_btn.text = "DONE"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(close_btn, UITheme.PURPLE_BRIGHT)
	close_btn.pressed.connect(modal.queue_free)
	vbox.add_child(close_btn)
	var backdrop: Control = modal.get_child(0) as Control
	if backdrop:
		backdrop.gui_input.connect(
			func(event: InputEvent) -> void:
				if UITheme.is_backdrop_click(event):
					modal.queue_free()
		)


# The right of the style editor: the style on each screen that takes it, one at a time, chosen by the buttons above.
# The mini-game sample is the picker's own; the others follow every change the picker reports.
func _make_style_previews(style_picker: JourneyStylePicker) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var tabs: HBoxContainer = HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	box.add_child(tabs)

	var storyboard: StoryboardSample = StoryboardSample.new()
	var fork: ForkSample = ForkSample.new()
	var shop: ShopSample = ShopSample.new()
	var round_display: HudSample = HudSample.new()
	var map: MapSample = MapSample.new()
	var end_screen: EndScreenSample = EndScreenSample.new()
	var show_on_screens: Callable = func(_style: Dictionary = {}) -> void:
		for sample: Control in [storyboard, fork, shop, round_display, map, end_screen]:
			sample.call("show_style", style_picker.effective_style())
	show_on_screens.call()
	style_picker.changed.connect(show_on_screens)
	# In the order a player meets them.
	var previews: Dictionary = {
		STYLE_PREVIEW_STORYBOARD: storyboard,
		STYLE_PREVIEW_FORK: fork,
		STYLE_PREVIEW_SHOP: shop,
		STYLE_PREVIEW_MINIGAME: style_picker.detach_sample(),
		STYLE_PREVIEW_ROUND: round_display,
		STYLE_PREVIEW_MAP: map,
		STYLE_PREVIEW_END: end_screen,
	}
	var buttons: Dictionary = {}
	for preview_name: String in previews:
		var preview: Control = previews[preview_name]
		preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.add_child(preview)
		var button: Button = Button.new()
		button.text = preview_name
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(button)
		buttons[preview_name] = button
	var show_preview: Callable = func(shown: String) -> void:
		for preview_name: String in previews:
			var is_shown: bool = preview_name == shown
			(previews[preview_name] as Control).visible = is_shown
			var colour: Color = UITheme.PURPLE_BRIGHT if is_shown else UITheme.PURPLE_MID
			# Smaller than a button usually is: seven of them share one row.
			UITheme.style_button(
				buttons[preview_name], colour, 8, 8, STYLE_PREVIEW_BUTTON_FONT_SIZE
			)
	for preview_name: String in buttons:
		(buttons[preview_name] as Button).pressed.connect(show_preview.bind(preview_name))
	show_preview.call(STYLE_PREVIEW_STORYBOARD)
	# The style's transition, played once over whichever preview is showing.
	var play_transition: Callable = func() -> void:
		var look: JourneyStyle = StyleInEffect.for_screen(style_picker.effective_style())
		for preview_name: String in previews:
			var preview: Control = previews[preview_name]
			if preview.visible:
				TransitionStyle.play_over(preview, look)
	var play: Button = Button.new()
	play.text = "▶ PLAY THE TRANSITION"
	play.tooltip_text = UITheme.wrap_tip(
		"Plays how the screen closes and opens between two nodes in this style, over the preview."
	)
	UITheme.style_button(play, UITheme.PURPLE_MID, 8, 8, STYLE_PREVIEW_BUTTON_FONT_SIZE)
	play.pressed.connect(play_transition)
	box.add_child(play)
	return box


func _on_journey_style_changed(style: Dictionary) -> void:
	_owner._journey_style = style
	_update_style_summary()


func _update_manage_label() -> void:
	if is_instance_valid(_manage_btn):
		_manage_btn.text = "⚙ MANAGE MINI-GAMES (%d)" % (_owner._journey_minigames as Array).size()


# ── The library ──────────────────────────────────────────────────────────────


func open_library() -> void:
	var parts: Dictionary = UITheme.build_centered_modal(
		"MINI-GAMES", UITheme.MINIGAME, LIBRARY_MODAL_SIZE
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	_owner.add_child(modal)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	_library_list = VBoxContainer.new()
	_library_list.add_theme_constant_override("separation", 8)
	_library_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_library_list)
	_rebuild_library_list()

	# One button, whatever the game: its type is picked inside its editor.
	var add_btn: Button = Button.new()
	add_btn.text = "＋ NEW MINI-GAME"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(func() -> void: open_definition(add_definition(NEW_GAME_KIND)))
	vbox.add_child(add_btn)

	var close_btn: Button = Button.new()
	close_btn.text = "DONE"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(close_btn, UITheme.PURPLE_BRIGHT)
	var on_close: Callable = func() -> void:
		_library_list = null
		_update_manage_label()
		modal.queue_free()
	close_btn.pressed.connect(on_close)
	vbox.add_child(close_btn)
	var backdrop: Control = modal.get_child(0) as Control
	if backdrop:
		backdrop.gui_input.connect(
			func(event: InputEvent) -> void:
				if UITheme.is_backdrop_click(event):
					on_close.call()
		)


# Adds a new game of `kind`, named after its kind, and returns its index in the library.
func add_definition(kind: String) -> int:
	var definition: Dictionary = MiniGameLibrary.new_definition(kind)
	definition["name"] = KIND_NAMES[kind]
	(_owner._journey_minigames as Array).append(definition)
	_rebuild_library_list()
	return (_owner._journey_minigames as Array).size() - 1


func _rebuild_library_list() -> void:
	_update_manage_label()
	if not is_instance_valid(_library_list):
		return
	for child: Node in _library_list.get_children():
		child.queue_free()
	var library: Array = _owner._journey_minigames
	if library.is_empty():
		_library_list.add_child(_panel._side_hint("No mini-games yet — add one below."))
		return
	for i: int in library.size():
		_library_list.add_child(_make_library_row(i))


func _make_library_row(index: int) -> Control:
	var definition: Dictionary = _owner._journey_minigames[index]
	var card: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.PANEL_BG
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.set_content_margin_all(8)
	card.add_theme_stylebox_override("panel", style)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_lbl: Label = Label.new()
	name_lbl.text = str(definition.get("name", ""))
	UITheme.style_label(name_lbl, UITheme.WHITE_SOFT, 12)
	info.add_child(name_lbl)
	var uses: int = usage_count(str(definition["id"]))
	var badge: Label = Label.new()
	badge.text = (
		"%s · %d tiers · %s"
		% [
			KIND_NAMES.get(definition["kind"], "?").to_upper(),
			(definition["tiers"] as Array).size(),
			"unused" if uses == 0 else "used %d×" % uses,
		]
	)
	UITheme.style_label(badge, UITheme.MINIGAME, 10)
	info.add_child(badge)

	# A rendition shows the base's games so its nodes can play them, but only adds its own.
	if _owner._rendition_parent_minigame_ids.has(str(definition["id"])):
		var locked: Label = Label.new()
		locked.text = "🔒 BASE"
		UITheme.style_label(locked, UITheme.TEXT_HINT, 10)
		row.add_child(locked)
		return card

	var edit_btn: Button = Button.new()
	edit_btn.text = "✎ EDIT"
	UITheme.style_button(edit_btn, UITheme.PURPLE_BRIGHT, 10, 4, 11)
	edit_btn.pressed.connect(func() -> void: open_definition(index))
	row.add_child(edit_btn)
	var delete_btn: Button = Button.new()
	delete_btn.text = "🗑"
	delete_btn.tooltip_text = "Delete this mini-game"
	UITheme.style_button(delete_btn, UITheme.DANGER, 10, 4, 11)
	delete_btn.pressed.connect(func() -> void: _confirm_delete(index))
	row.add_child(delete_btn)
	return card


# How many mini-game nodes and boss encounter blocks play the game `game_id`.
func usage_count(game_id: String) -> int:
	var count: int = 0
	for node: Variant in (_owner._graph_model.get("nodes", {}) as Dictionary).values():
		if not (node is Dictionary):
			continue
		var data: Dictionary = (node as Dictionary).get("data", {})
		if str((node as Dictionary).get("type", "")) == "minigame":
			if str(data.get("game", "")) == game_id:
				count += 1
		count += RoundTimeline.qte_games_on_node(data).count(game_id)
	return count


func _confirm_delete(index: int) -> void:
	var definition: Dictionary = _owner._journey_minigames[index]
	var uses: int = usage_count(str(definition["id"]))
	var delete: Callable = func() -> void:
		(_owner._journey_minigames as Array).erase(definition)
		_rebuild_library_list()
		_owner._refresh_graph()
	if uses == 0:
		delete.call()
		return
	_owner._show_builder_confirm(
		"DELETE MINI-GAME",
		(
			(
				'"%s" is used in %d place%s. Deleting it leaves them with no game, and the '
				+ "journey can't be saved until each one picks another."
			)
			% [definition["name"], uses, "" if uses == 1 else "s"]
		),
		"DELETE ANYWAY",
		delete
	)


# ── One game's editor ────────────────────────────────────────────────────────


# Whether this journey can edit the game `game_id`: a rendition shows its base's games, but can't change them.
func can_edit(game_id: String) -> bool:
	return not _owner._rendition_parent_minigame_ids.has(game_id)


# Opens the game `game_id`, for anything that holds it by id rather than by its place in the library.
func open_game(game_id: String, on_closed: Callable = Callable()) -> void:
	var library: Array = _owner._journey_minigames
	open_definition(library.find(MiniGameLibrary.find(library, game_id)), on_closed)


func open_definition(index: int, on_closed: Callable = Callable()) -> void:
	var library: Array = _owner._journey_minigames
	if index < 0 or index >= library.size():
		return
	var definition: Dictionary = library[index]
	var vp: Vector2 = _owner.get_viewport_rect().size
	var parts: Dictionary = UITheme.build_centered_modal(
		"MINI-GAME",
		UITheme.MINIGAME,
		Vector2i(mini(820, int(vp.x * 0.9)), mini(940, int(vp.y * 0.92)))
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	_owner.add_child(modal)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	var gutter: MarginContainer = MarginContainer.new()  # keeps the scrollbar clear of the fields
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 16)
	scroll.add_child(gutter)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_child(body)

	_fill_definition(body, definition, _rebuild_definition.bind(body, definition))

	var close_btn: Button = Button.new()
	close_btn.text = "DONE"
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(close_btn, UITheme.PURPLE_BRIGHT)
	var on_close: Callable = func() -> void:
		if str(definition.get("name", "")).strip_edges() == "":
			definition["name"] = KIND_NAMES[definition["kind"]]
		_renormalize(definition)
		modal.queue_free()
		_rebuild_library_list()
		_owner._refresh_graph()
		if on_closed.is_valid():
			on_closed.call()
	close_btn.pressed.connect(on_close)
	vbox.add_child(close_btn)
	var backdrop: Control = modal.get_child(0) as Control
	if backdrop:
		backdrop.gui_input.connect(
			func(event: InputEvent) -> void:
				if UITheme.is_backdrop_click(event):
					on_close.call()
		)


# Re-normalizes the definition in place (so every field reads the canonical shape) and rebuilds the
# editor's fields. Called after any change that adds or removes something.
func _rebuild_definition(body: VBoxContainer, definition: Dictionary) -> void:
	_renormalize(definition)
	for child: Node in body.get_children():
		child.queue_free()
	_fill_definition(body, definition, _rebuild_definition.bind(body, definition))


# Replaces the definition's contents with their normalized form, keeping the same dictionary (the library
# and any open editor hold it by reference).
static func _renormalize(definition: Dictionary) -> void:
	var normalized: Dictionary = MiniGameLibrary.normalize_definition(definition)
	definition.clear()
	definition.merge(normalized)


func _fill_definition(body: VBoxContainer, definition: Dictionary, rebuild: Callable) -> void:
	_add_type_picker(body, definition, rebuild)
	body.add_child(_panel._side_field_label("NAME"))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.text = str(definition["name"])
	name_edit.placeholder_text = "e.g. The Vault, Containment Lock"
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(v: String) -> void: definition["name"] = v)
	body.add_child(name_edit)
	if MiniGameLibrary.HOST_NODE in MiniGameLibrary.KIND_HOSTS[definition["kind"]]:
		_add_framing(body, definition)
	_add_style(body, definition)

	body.add_child(_panel._side_divider_line())
	match str(definition["kind"]):
		SafeCrackerGame.KIND:
			_add_safe_cracker_knobs(body, definition)
		DoubleOrNothingGame.KIND:
			_add_double_or_nothing_knobs(body, definition)
		StopTheBarGame.KIND:
			_add_stop_the_bar_knobs(body, definition)
		HoldReleaseGame.KIND:
			_add_hold_release_knobs(body, definition)
		PushYourLuckGame.KIND:
			_add_push_your_luck_knobs(body, definition)
		ShellGame.KIND:
			_add_shell_game_knobs(body, definition)
		EchoGame.KIND:
			_add_echo_knobs(body, definition, rebuild)
		MemoryPairsGame.KIND:
			_add_memory_pairs_knobs(body, definition)
		SlidePuzzleGame.KIND:
			_add_slide_puzzle_knobs(body, definition)
		QuizGame.KIND:
			_add_quiz_knobs(body, definition)
		RedLightGame.KIND:
			_add_red_light_knobs(body, definition)
		QuickTimeEventGame.KIND:
			_add_quick_time_event_knobs(body, definition)

	body.add_child(_panel._side_divider_line())
	_add_words(body, definition)

	# A game over a playing round has no screen for a character to stand beside, and no time for a retry.
	if MiniGameLibrary.HOST_NODE in MiniGameLibrary.KIND_HOSTS[definition["kind"]]:
		body.add_child(_panel._side_divider_line())
		_add_game_character(body, definition, rebuild)

		body.add_child(_panel._side_divider_line())
		_add_attempts(body, definition, rebuild)

	body.add_child(_panel._side_divider_line())
	if str(definition["kind"]) == PushYourLuckGame.KIND:
		_add_pot_tiers(body, definition, rebuild)
	elif MiniGameLibrary.is_chance(definition["kind"]):
		_add_ladder(body, definition, rebuild)
	else:
		_add_score_tiers(body, definition, rebuild)


# ── Game type ────────────────────────────────────────────────────────────────


# Which game this is. Changing it keeps the game's name, framing, style, attempts and character, and gives it the
# new type's own settings; going back to a type restores the settings it was left with.
func _add_type_picker(body: VBoxContainer, definition: Dictionary, rebuild: Callable) -> void:
	var game_id: String = str(definition["id"])
	var offered: Array[String] = types_offered(
		str(definition["kind"]), _uses_on_nodes(game_id), _uses_on_encounters(game_id)
	)
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"GAME TYPE",
					(
						"Which game this is. Changing it keeps the name, intro, colour, style, attempts and character, "
						+ "and swaps in the new type's own settings. Switch back and the old settings return."
					)
				)
			)
		)
	)
	var picker: OptionButton = OptionButton.new()
	for kind: String in offered:
		picker.add_item(str(KIND_NAMES[kind]))
	picker.selected = maxi(0, offered.find(str(definition["kind"])))
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.disabled = offered.size() < 2
	UITheme.style_option_button(picker)
	picker.item_selected.connect(
		func(i: int) -> void:
			_change_type(definition, offered[i])
			rebuild.call()
	)
	body.add_child(picker)
	var why_limited: String = why_types_are_limited(
		_uses_on_nodes(game_id), _uses_on_encounters(game_id)
	)
	if why_limited != "":
		body.add_child(_panel._side_hint(why_limited))


# The types a game may become, given where it is already played. One a boss encounter plays has to stay a game that
# runs over a round, and one a mini-game node plays has to stay a game with a screen of its own, or those places
# would be left playing something they can't. The type it already is is always offered.
static func types_offered(
	current: String, uses_on_nodes: int, uses_on_encounters: int
) -> Array[String]:
	var offered: Array[String] = []
	for kind: String in LIBRARY_KINDS:
		var hosts: Array = MiniGameLibrary.KIND_HOSTS[kind]
		var fits_nodes: bool = uses_on_nodes == 0 or MiniGameLibrary.HOST_NODE in hosts
		var fits_encounters: bool = uses_on_encounters == 0 or MiniGameLibrary.HOST_MOMENT in hosts
		if kind == current or (fits_nodes and fits_encounters):
			offered.append(kind)
	return offered


static func why_types_are_limited(uses_on_nodes: int, uses_on_encounters: int) -> String:
	if uses_on_encounters > 0:
		return "A boss encounter plays this game, so it has to stay a game that runs during a round."
	if uses_on_nodes > 0:
		return "A mini-game node plays this game, so it can't become a Quick-Time Event."
	return ""


# `definition` as a game of `kind`: what isn't about one particular game is kept, and the rest is the new type's
# own. `remembered` is that game as it was last left as `kind`, if it has been one before in this session; its
# settings come back.
static func as_type(
	definition: Dictionary, kind: String, remembered: Dictionary = {}
) -> Dictionary:
	var old_kind: String = str(definition.get("kind", ""))
	if kind == old_kind:
		return MiniGameLibrary.normalize_definition(definition)
	var raw: Dictionary = remembered.duplicate(true)
	if raw.is_empty():
		raw = MiniGameLibrary.NEW_GAME_LOOKS.get(kind, {}).duplicate(true)
		# Tiers the creator set up carry between two games scored 0 to 100. Untouched ones give way to the new
		# type's own: a Slide Puzzle's are not a Safe-Cracker's.
		var both_scored: bool = (
			not MiniGameLibrary.is_chance(old_kind) and not MiniGameLibrary.is_chance(kind)
		)
		var untouched: Array = MiniGameLibrary.normalize_definition({"kind": old_kind})["tiers"]
		if both_scored and definition.get("tiers", []) != untouched:
			raw["tiers"] = (definition["tiers"] as Array).duplicate(true)
			raw["timeout_tier"] = definition.get("timeout_tier", "")
	raw["kind"] = kind
	for key: String in KEPT_ACROSS_TYPES:
		if definition.has(key):
			raw[key] = definition[key]
	# A game still called after its old type is called after its new one.
	var game_name: String = str(definition.get("name", "")).strip_edges()
	if game_name == "" or game_name == str(KIND_NAMES.get(old_kind, "")):
		raw["name"] = KIND_NAMES[kind]
	raw["game_character"] = _character_across_types(
		definition.get("game_character", {}), raw.get("game_character", {})
	)
	return MiniGameLibrary.normalize_definition(raw)


# The game's character under a new type: still the same character in the same place. Their moments are the new
# type's, as last set up if it has been that type before.
static func _character_across_types(current: Variant, remembered: Variant) -> Dictionary:
	if not (current is Dictionary) or (current as Dictionary).is_empty():
		return {}
	var block: Dictionary = (current as Dictionary).duplicate(true)
	if remembered is Dictionary and not (remembered as Dictionary).is_empty():
		block["moments"] = ((remembered as Dictionary).get("moments", {}) as Dictionary).duplicate(
			true
		)
	return block


# Turns the open game into one of `kind`, remembering how it was left as the type it is now.
func _change_type(definition: Dictionary, kind: String) -> void:
	var game_id: String = str(definition["id"])
	var old_kind: String = str(definition["kind"])
	_left_as_type["%s|%s" % [game_id, old_kind]] = definition.duplicate(true)
	var changed: Dictionary = as_type(
		definition, kind, _left_as_type.get("%s|%s" % [game_id, kind], {})
	)
	definition.clear()
	definition.merge(changed)


func _uses_on_nodes(game_id: String) -> int:
	var count: int = 0
	for node: Variant in (_owner._graph_model.get("nodes", {}) as Dictionary).values():
		if node is Dictionary and str((node as Dictionary).get("type", "")) == "minigame":
			if str(((node as Dictionary).get("data", {}) as Dictionary).get("game", "")) == game_id:
				count += 1
	return count


func _uses_on_encounters(game_id: String) -> int:
	return usage_count(game_id) - _uses_on_nodes(game_id)


# ── Framing ──────────────────────────────────────────────────────────────────


# The creator's own words and colour on the game's screen.
func _add_framing(body: VBoxContainer, definition: Dictionary) -> void:
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"INTRO TEXT  (OPTIONAL)",
					"Shown above the game's rules when it opens. The rules are written for you from its settings."
				)
			)
		)
	)
	var intro: TextEdit = TextEdit.new()
	intro.text = str(definition.get("intro_text", ""))
	intro.placeholder_text = "e.g. The vault hums as you approach…"
	intro.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	intro.custom_minimum_size = Vector2(0.0, INTRO_FIELD_HEIGHT)
	intro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_text_edit(intro)
	intro.text_changed.connect(func() -> void: definition["intro_text"] = intro.text)
	body.add_child(intro)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var custom: CheckButton = CheckButton.new()
	custom.text = "CUSTOM ACCENT COLOUR"
	custom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom.button_pressed = str(definition.get("accent_color", "")) != ""
	custom.tooltip_text = (
		UITheme
		. wrap_tip(
			"The title, border and main buttons of this game's screen. Off, it uses the app's own, which follows the player's colour mode."
		)
	)
	row.add_child(custom)
	var swatch: ColorPickerButton = ColorPickerButton.new()
	swatch.custom_minimum_size = Vector2(QTE_KEY_BUTTON_SIZE, QTE_KEY_BUTTON_SIZE)
	swatch.edit_alpha = false
	swatch.color = MiniGameLibrary.accent_color(definition)
	swatch.visible = custom.button_pressed
	swatch.color_changed.connect(
		func(value: Color) -> void:
			definition["accent_color"] = value.to_html(false)
			_show_style_sample(definition)
	)
	row.add_child(swatch)
	custom.toggled.connect(
		func(on: bool) -> void:
			swatch.visible = on
			definition["accent_color"] = swatch.color.to_html(false) if on else ""
			_show_style_sample(definition)
	)
	body.add_child(row)


# The game's own words: its callouts, the names of its things and what its buttons say. Folded away until wanted,
# because most games keep the app's.
func _add_words(body: VBoxContainer, definition: Dictionary) -> void:
	var toggle: Button = Button.new()
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"What this game's callouts, things and buttons are called, so they fit your journey: a trap can be "
				+ "a CURSE. Leave a word empty to keep the app's. Every word is shown in capitals."
			)
		)
	)
	UITheme.style_button_subtle(toggle, UITheme.PURPLE_BRIGHT, 8, 4, 11)
	body.add_child(toggle)
	var fields: VBoxContainer = VBoxContainer.new()
	fields.add_theme_constant_override("separation", 4)
	fields.visible = false
	body.add_child(fields)
	var kind: String = str(definition["kind"])
	for key: String in MiniGameWords.keys_for(kind):
		fields.add_child(_make_word_row(definition, key, toggle, fields))
	_refresh_words_toggle(toggle, fields, definition)
	toggle.pressed.connect(_on_words_toggled.bind(toggle, fields, definition))


func _on_words_toggled(toggle: Button, fields: Control, definition: Dictionary) -> void:
	fields.visible = not fields.visible
	_refresh_words_toggle(toggle, fields, definition)


func _refresh_words_toggle(toggle: Button, fields: Control, definition: Dictionary) -> void:
	toggle.text = "%s WORDS:  %s" % ["▾" if fields.visible else "▸", words_summary(definition)]


# How many of a game's words its creator has changed, in a few words.
static func words_summary(definition: Dictionary) -> String:
	var changed: int = (definition.get("words", {}) as Dictionary).size()
	if changed == 0:
		return "the app's own"
	return "1 changed" if changed == 1 else "%d changed" % changed


# One word: the app's own as its label, and a field for the creator's, no longer than where it is drawn allows.
func _make_word_row(
	definition: Dictionary, key: String, toggle: Button, fields: Control
) -> Control:
	var kind: String = str(definition["kind"])
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label: Label = _panel._side_field_label(
		MiniGameWords.default_word(kind, key), MiniGameWords.where_shown(kind, key)
	)
	label.custom_minimum_size = Vector2(WORD_LABEL_WIDTH, 0.0)
	label.clip_text = true
	row.add_child(label)
	var field: LineEdit = LineEdit.new()
	field.text = str((definition.get("words", {}) as Dictionary).get(key, ""))
	field.placeholder_text = MiniGameWords.default_word(kind, key)
	field.max_length = MiniGameWords.limit(kind, key)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.tooltip_text = UITheme.wrap_tip(MiniGameWords.where_shown(kind, key))
	UITheme.style_line_edit(field)
	field.text_changed.connect(_on_word_changed.bind(definition, key, toggle, fields))
	row.add_child(field)
	return row


func _on_word_changed(
	typed: String, definition: Dictionary, key: String, toggle: Button, fields: Control
) -> void:
	var words: Dictionary = (definition.get("words", {}) as Dictionary).duplicate()
	words[key] = typed
	definition["words"] = MiniGameWords.normalize(words, str(definition["kind"]))
	_refresh_words_toggle(toggle, fields, definition)


# A sample of how this game will look: the journey's style, in the game's own accent colour where it has one. A
# game has no style of its own. It takes the style of the place its node is in, or the journey's.
func _add_style(body: VBoxContainer, definition: Dictionary) -> void:
	var has_panel: bool = (
		MiniGameLibrary.HOST_NODE in MiniGameLibrary.KIND_HOSTS[definition["kind"]]
	)
	var tip: String = (
		(
			"A sample of the journey's style with this game's accent colour. A game placed in a setting with a "
			+ "look of its own takes that look instead. Set either in JOURNEY INFO."
		)
		if has_panel
		else "A game over a playing round has no panel, so only its bursts and its sounds follow a style."
	)
	body.add_child(_panel._side_field_label("LOOK", tip))
	_game_style_sample = JourneyStylePicker.Sample.new()
	_game_style_sample.custom_minimum_size = Vector2(0.0, JourneyStylePicker.SAMPLE_HEIGHT)
	_game_style_sample.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_game_style_sample.clicked.connect(_burst_style_sample)
	body.add_child(_game_style_sample)
	_show_style_sample(definition)


# Draws the open game's sample for the journey's style as it is now and the game's accent colour as it is now.
func _show_style_sample(definition: Dictionary) -> void:
	if not is_instance_valid(_game_style_sample):
		return
	_game_style_sample.style = JourneyStyle.resolve(
		_owner.journey_style_in_effect(), definition, UITheme.colour_mode
	)
	_game_style_sample.queue_redraw()


func _burst_style_sample() -> void:
	MiniGameFx.burst(
		_game_style_sample,
		_game_style_sample.size / 2.0,
		JourneyStylePicker.SAMPLE_BURST_STRENGTH,
		_game_style_sample.style
	)


# A one-line field for what the player reads when a game ends a given way, written straight into `target`.
func _make_result_text_field(target: Dictionary, key: String) -> LineEdit:
	var field: LineEdit = LineEdit.new()
	field.text = str(target.get(key, ""))
	field.placeholder_text = "Result text (optional), e.g. The door swings wide."
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_line_edit(field)
	field.text_changed.connect(func(v: String) -> void: target[key] = v)
	return field


# ── Knobs ────────────────────────────────────────────────────────────────────


func _add_safe_cracker_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"Turn a dial to find hidden numbers, in order. A warmth meter (and the device) says how "
						+ "close the dial is. Each number is an equal share of the score; wrong tries cost part of it."
					)
				)
			)
		)
	)
	body.add_child(
		_panel._side_field_label(
			"LOCK", "What the player is cracking. It changes the look only, not the rules."
		)
	)
	var lock: OptionButton = OptionButton.new()
	for style: String in LockArt.STYLES:
		lock.add_item(str(LockArt.STYLE_NAMES[style]))
	lock.selected = maxi(0, LockArt.STYLES.find(str(definition["lock"])))
	UITheme.style_option_button(lock)
	lock.item_selected.connect(func(i: int) -> void: definition["lock"] = LockArt.STYLES[i])
	body.add_child(lock)
	var ranges: Dictionary = SafeCrackerGame.KNOB_RANGES
	body.add_child(_knob_row(knobs, "numbers", "NUMBERS TO FIND", ranges, ""))
	body.add_child(_knob_row(knobs, "dial_size", "DIAL SIZE", ranges, " positions"))
	body.add_child(
		_knob_row(
			knobs, "tolerance", "TOLERANCE", ranges, " either side", "How far off a try may be."
		)
	)
	body.add_child(_knob_row(knobs, "time_limit_s", "TIME LIMIT", ranges, " s", "0 = no limit."))
	body.add_child(
		_knob_row(
			knobs,
			"max_wrong",
			"WRONG TRIES ALLOWED",
			ranges,
			"",
			"0 = unlimited. At the limit the dial jams."
		)
	)
	body.add_child(_panel._side_field_label("WARMTH METER"))
	var warmth: OptionButton = OptionButton.new()
	warmth.add_item("Precise — a smooth meter")
	warmth.add_item("Coarse — cold / warm / hot")
	warmth.add_item("Off — only the dial's click (and the device) hint")
	warmth.selected = SafeCrackerGame.WARMTH_MODES.find(str(knobs["warmth"]))
	UITheme.style_option_button(warmth)
	warmth.item_selected.connect(
		func(i: int) -> void: knobs["warmth"] = SafeCrackerGame.WARMTH_MODES[i]
	)
	body.add_child(warmth)


func _add_stop_the_bar_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"A marker sweeps along a bar, and the player stops it in a zone. Dead centre scores 100%, "
						+ "falling to 0% at the zone's edge. The score is the average of every stop."
					)
				)
			)
		)
	)
	var ranges: Dictionary = StopTheBarGame.KNOB_RANGES
	body.add_child(_knob_row(knobs, "stops", "STOPS", ranges, ""))
	body.add_child(
		_knob_row(
			knobs,
			"sweep_ms",
			"SWEEP TIME",
			ranges,
			" ms",
			"How long the marker takes to cross the bar once. Lower is harder."
		)
	)
	body.add_child(
		_knob_row(
			knobs, "zone_pct", "ZONE SIZE", ranges, "%", "How much of the bar the zone covers."
		)
	)
	_add_move_zone_toggle(
		body,
		knobs,
		"On: the zone moves to a random place for each stop. Off: it stays in the middle of the bar."
	)
	_add_gets_harder(
		body,
		knobs,
		ranges,
		"By the last stop, the sweep time and the zone are this much smaller, shrinking evenly from the first stop. 0 = off."
	)
	_add_show_tiers_toggle(body, knobs)


func _add_hold_release_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"Holding fills a gauge, and the player lets go in a zone. The zone's top edge scores 100% and "
						+ "anything past it scores 0%. Below the zone earns up to 30%. The score is the average of every hold."
					)
				)
			)
		)
	)
	body.add_child(
		_panel._side_field_label(
			"CONTAINER", "What the player is filling. It changes the look only, not the rules."
		)
	)
	var container: OptionButton = OptionButton.new()
	for style: String in GaugeArt.STYLES:
		container.add_item(str(GaugeArt.STYLE_NAMES[style]))
	container.selected = maxi(0, GaugeArt.STYLES.find(str(definition["container"])))
	UITheme.style_option_button(container)
	container.item_selected.connect(
		func(i: int) -> void: definition["container"] = GaugeArt.STYLES[i]
	)
	body.add_child(container)
	var ranges: Dictionary = HoldReleaseGame.KNOB_RANGES
	body.add_child(_knob_row(knobs, "holds", "HOLDS", ranges, ""))
	body.add_child(
		_knob_row(
			knobs,
			"fill_ms",
			"FILL TIME",
			ranges,
			" ms",
			"How long holding takes to fill the gauge completely. Lower is harder."
		)
	)
	body.add_child(_panel._side_field_label("FILL"))
	var fill_curve: OptionButton = OptionButton.new()
	fill_curve.add_item("Speeds up — slow at first, faster as it rises")
	fill_curve.add_item("Steady — one rate all the way")
	fill_curve.selected = HoldReleaseGame.FILL_CURVES.find(str(knobs["fill_curve"]))
	UITheme.style_option_button(fill_curve)
	fill_curve.item_selected.connect(
		func(i: int) -> void: knobs["fill_curve"] = HoldReleaseGame.FILL_CURVES[i]
	)
	body.add_child(fill_curve)
	body.add_child(
		_knob_row(
			knobs, "zone_pct", "ZONE SIZE", ranges, "%", "How much of the gauge the zone covers."
		)
	)
	_add_move_zone_toggle(
		body,
		knobs,
		"On: the zone moves to a random place for each hold. Off: it stays in one place."
	)
	_add_gets_harder(
		body,
		knobs,
		ranges,
		"By the last hold, the fill time and the zone are this much smaller, shrinking evenly from the first hold. 0 = off."
	)
	_add_show_tiers_toggle(body, knobs)


func _add_shell_game_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"One card is marked, every card turns face down, and they swap places. The player picks where "
						+ "the marked card ended up, once a round. The score is the share of rounds they got right."
					)
				)
			)
		)
	)
	var ranges: Dictionary = ShellGame.KNOB_RANGES
	var odds_hint: Label = _panel._side_hint("")
	var refresh_hint: Callable = func(_value: int = 0) -> void:
		odds_hint.text = shell_game_summary(definition)
	body.add_child(_knob_row(knobs, "rounds", "ROUNDS", ranges, "", "", refresh_hint))
	body.add_child(
		_knob_row(
			knobs,
			"cards",
			"CARDS",
			ranges,
			"",
			"More cards are harder to follow, and harder to guess.",
			refresh_hint
		)
	)
	body.add_child(
		_knob_row(knobs, "swaps", "SWAPS", ranges, "", "How many swaps a round has.", refresh_hint)
	)
	body.add_child(
		_knob_row(
			knobs,
			"swap_ms",
			"SWAP TIME",
			ranges,
			" ms",
			"How long one swap takes. Lower is harder.",
			refresh_hint
		)
	)
	var double_swaps: CheckButton = CheckButton.new()
	double_swaps.text = "TWO SWAPS AT ONCE"
	double_swaps.button_pressed = bool(knobs["double_swaps"])
	double_swaps.tooltip_text = (
		UITheme
		. wrap_tip(
			"On: with 4 cards or more, two pairs sometimes swap at the same moment. With 3 cards it does nothing."
		)
	)
	double_swaps.toggled.connect(func(on: bool) -> void: knobs["double_swaps"] = on)
	body.add_child(double_swaps)
	(
		body
		. add_child(
			_knob_row(
				knobs,
				"harder_pct",
				"GETS HARDER",
				ranges,
				"%",
				"By the last round, a swap is this much quicker, speeding up evenly from the first round. 0 = off.",
				refresh_hint
			)
		)
	)
	_add_show_tiers_toggle(body, knobs)
	refresh_hint.call()
	body.add_child(odds_hint)


# How long a Shell Game takes with its settings, and how often a player who never watches would still get past its
# lowest tier, so its creator can see what guessing is worth.
static func shell_game_summary(definition: Dictionary) -> String:
	var knobs: Dictionary = definition["knobs"]
	var summary: String = "About %d seconds to play." % ShellGame.estimated_secs(knobs)
	var tiers: Array = definition.get("tiers", [])
	if tiers.size() < 2:
		return summary
	var tier_name: String = str(tiers[1].get("name", "")).strip_edges()
	return (
		"%s A player who only guesses reaches %s (%d%%) about %d times in 100."
		% [
			summary,
			tier_name if tier_name != "" else "the second tier",
			int(tiers[1]["min_score"]),
			roundi(100.0 * ShellGame.blind_guess_chance(knobs, int(tiers[1]["min_score"]))),
		]
	)


func _add_echo_knobs(body: VBoxContainer, definition: Dictionary, rebuild: Callable) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"A rhythm plays, and the player taps it back on one key. Only the time between their taps is "
						+ "scored, so a late start costs nothing. The score is the average of every round."
					)
				)
			)
		)
	)
	var ranges: Dictionary = EchoGame.KNOB_RANGES
	var length_hint: Label = _panel._side_hint("")
	var refresh_hint: Callable = func(_value: int = 0) -> void:
		length_hint.text = echo_summary(knobs)
	body.add_child(
		_panel._side_field_label(
			"RHYTHMS", "Drawn at random for each play, or the ones you tap in, one per round."
		)
	)
	var source: OptionButton = OptionButton.new()
	source.add_item("Random — drawn fresh each play")
	source.add_item("My own — rhythms I tap in")
	source.selected = EchoGame.SOURCES.find(str(knobs["source"]))
	UITheme.style_option_button(source)
	# Rebuilt on a change, because the two kinds have different fields.
	source.item_selected.connect(
		func(i: int) -> void:
			knobs["source"] = EchoGame.SOURCES[i]
			rebuild.call()
	)
	body.add_child(source)
	if str(knobs["source"]) == EchoGame.SOURCE_AUTHORED:
		var list: EchoRhythmList = EchoRhythmList.new()
		body.add_child(list)
		list.setup(knobs)
		list.changed.connect(refresh_hint)
	else:
		_add_random_rhythm_knobs(body, knobs, refresh_hint)
	body.add_child(
		_knob_row(
			knobs,
			"replays",
			"REPLAYS",
			ranges,
			"",
			"How many times the player may hear a rhythm again before they start tapping."
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"tolerance_ms",
			"TOLERANCE",
			ranges,
			" ms",
			"How far out a gap between two taps may be before it scores nothing. Lower is harder."
		)
	)
	var show_rhythm: CheckButton = CheckButton.new()
	show_rhythm.text = "KEEP THE BEATS ON SCREEN"
	show_rhythm.button_pressed = bool(knobs["show_rhythm"])
	show_rhythm.tooltip_text = (
		UITheme
		. wrap_tip(
			"On: the rhythm's marks stay on the strip while the player taps, so it is read, not remembered. Off: they go once the rhythm has played."
		)
	)
	show_rhythm.toggled.connect(func(on: bool) -> void: knobs["show_rhythm"] = on)
	body.add_child(show_rhythm)
	_add_show_tiers_toggle(body, knobs)
	refresh_hint.call()
	body.add_child(length_hint)


func _add_random_rhythm_knobs(
	body: VBoxContainer, knobs: Dictionary, refresh_hint: Callable
) -> void:
	var ranges: Dictionary = EchoGame.KNOB_RANGES
	body.add_child(_knob_row(knobs, "rounds", "ROUNDS", ranges, "", "", refresh_hint))
	body.add_child(
		_knob_row(knobs, "beats", "BEATS", ranges, "", "How many taps a rhythm has.", refresh_hint)
	)
	body.add_child(_knob_row(knobs, "tempo_bpm", "TEMPO", ranges, " bpm", "", refresh_hint))
	body.add_child(_panel._side_field_label("FEEL", "How uneven the gaps between beats are."))
	var feel: OptionButton = OptionButton.new()
	feel.add_item("Straight — every gap one beat")
	feel.add_item("Mixed — short, even and long gaps")
	feel.add_item("Syncopated — off the beat")
	feel.selected = EchoGame.RHYTHM_KINDS.find(str(knobs["rhythm"]))
	UITheme.style_option_button(feel)
	feel.item_selected.connect(
		func(i: int) -> void:
			knobs["rhythm"] = EchoGame.RHYTHM_KINDS[i]
			refresh_hint.call()
	)
	body.add_child(feel)
	var grows: CheckButton = CheckButton.new()
	grows.text = "GROWS EACH ROUND"
	grows.button_pressed = bool(knobs["grows"])
	grows.tooltip_text = UITheme.wrap_tip(
		"On: each round is the last round's rhythm with one more beat on the end."
	)
	grows.toggled.connect(
		func(on: bool) -> void:
			knobs["grows"] = on
			refresh_hint.call()
	)
	body.add_child(grows)


# How long an Echo takes with its settings, with a warning once it is no longer a quick game.
static func echo_summary(knobs: Dictionary) -> String:
	var secs: int = EchoGame.estimated_secs(knobs)
	var rounds: int = EchoGame.round_count(knobs)
	var summary: String = (
		"%s, about %d seconds to play." % ["1 round" if rounds == 1 else "%d rounds" % rounds, secs]
	)
	if secs > QUICK_GAME_SECS:
		summary += " That is over five minutes: use fewer rounds or beats, or a quicker tempo."
	return summary


func _add_memory_pairs_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"Cards lie face down, and the player turns two at a time: a match stays up. Each pair found is "
						+ "an equal share of the score. A failed turn costs a tenth of it only when the player could "
						+ "have known: they had seen the first card's partner, or both cards. A blind guess costs nothing."
					)
				)
			)
		)
	)
	var ranges: Dictionary = MemoryPairsGame.KNOB_RANGES
	var grid_hint: Label = _panel._side_hint("")
	var refresh_hint: Callable = func(_value: int = 0) -> void:
		grid_hint.text = memory_pairs_summary(knobs)
	body.add_child(_knob_row(knobs, "pairs", "PAIRS", ranges, "", "", refresh_hint))
	body.add_child(
		_knob_row(
			knobs,
			"time_limit_s",
			"TIME LIMIT",
			ranges,
			" s",
			"0 = no limit. When time runs out, the pairs found still count."
		)
	)
	(
		body
		. add_child(
			_knob_row(
				knobs,
				"peek_ms",
				"SHOW ALL FIRST",
				ranges,
				" ms",
				"Every card is shown this long before play. 0 = off. After a peek every failed turn is a mistake, because every card has been seen."
			)
		)
	)
	(
		body
		. add_child(
			_knob_row(
				knobs,
				"flip_back_ms",
				"FAILED PAIR STAYS UP",
				ranges,
				" ms",
				"How long two cards that don't match stay face up. Turning another card turns them back sooner."
			)
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"max_mistakes",
			"MISTAKES ALLOWED",
			ranges,
			"",
			"0 = unlimited. At the limit the game ends, and the pairs found still count."
		)
	)
	refresh_hint.call()
	body.add_child(grid_hint)
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"CARD PICTURES  (OPTIONAL)",
					(
						"Each picture you add takes the place of one built-in shape, in order. Pairs past your last "
						+ "picture keep their shapes. Pictures are shown still: an animated one keeps its first frame."
					)
				)
			)
		)
	)
	var pictures: MiniGameImageList = MiniGameImageList.new()
	body.add_child(pictures)
	pictures.setup(
		definition["faces"],
		MemoryGlyphs.COUNT,
		_owner.journey_images_for_games,
		func(index: int) -> String: return "PAIR %d" % (index + 1)
	)


# The table a Memory Pairs lays out for its settings.
static func memory_pairs_summary(knobs: Dictionary) -> String:
	var pairs: int = int(knobs["pairs"])
	var grid: Vector2i = MemoryPairsGame.grid_size(pairs)
	return (
		"%d cards, %d across and %d down. The faces are built-in shapes, drawn in the game's style, unless you add pictures."
		% [pairs * 2, grid.x, grid.y]
	)


func _add_slide_puzzle_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"A picture is cut into tiles with one gap and scrambled, and the player slides tiles into the "
						+ "gap until it is whole. All or nothing: solved scores 100%, anything else 0%, so only two "
						+ "tiers can be reached."
					)
				)
			)
		)
	)
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"PICTURE",
					(
						"The picture the puzzle is cut from. It is cropped from its middle to the board's shape, and "
						+ "shown still. A puzzle placed on a node can't be saved without one."
					)
				)
			)
		)
	)
	var picture: MiniGameImageList = MiniGameImageList.new()
	body.add_child(picture)
	picture.setup(
		definition["picture"],
		1,
		_owner.journey_images_for_games,
		func(_index: int) -> String: return ""
	)
	body.add_child(_panel._side_field_label("BOARD", "How many tiles across and down."))
	var board: OptionButton = OptionButton.new()
	var grid_ids: Array = SlidePuzzleGame.GRIDS.keys()
	for grid_id: String in grid_ids:
		var grid: Vector2i = SlidePuzzleGame.GRIDS[grid_id]
		board.add_item("%d across, %d down  (%d tiles)" % [grid.x, grid.y, grid.x * grid.y - 1])
	board.selected = maxi(0, grid_ids.find(str(knobs["grid"])))
	UITheme.style_option_button(board)
	board.item_selected.connect(func(i: int) -> void: knobs["grid"] = grid_ids[i])
	body.add_child(board)
	var ranges: Dictionary = SlidePuzzleGame.KNOB_RANGES
	(
		body
		. add_child(
			_knob_row(
				knobs,
				"shuffle_moves",
				"SCRAMBLE",
				ranges,
				" moves",
				"How far the start is scrambled from the finished picture. Higher is harder; it is the main difficulty setting."
			)
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"time_limit_s",
			"TIME LIMIT",
			ranges,
			" s",
			"0 = no limit. Unsolved when time runs out scores 0%."
		)
	)
	var numbers: CheckButton = CheckButton.new()
	numbers.text = "NUMBER THE TILES"
	numbers.button_pressed = bool(knobs["show_numbers"])
	numbers.tooltip_text = UITheme.wrap_tip(
		"On: each tile carries its number, so the order can be read as well as seen. Easier."
	)
	numbers.toggled.connect(func(on: bool) -> void: knobs["show_numbers"] = on)
	body.add_child(numbers)
	var reference: CheckButton = CheckButton.new()
	reference.text = "SHOW THE FINISHED PICTURE"
	reference.button_pressed = bool(knobs["show_picture"])
	reference.tooltip_text = (
		UITheme
		. wrap_tip(
			"On: a small copy of the finished picture sits beside the board. Off: the player works it out from the tiles."
		)
	)
	reference.toggled.connect(func(on: bool) -> void: knobs["show_picture"] = on)
	body.add_child(reference)


func _add_move_zone_toggle(body: VBoxContainer, knobs: Dictionary, tip: String) -> void:
	var moving: CheckButton = CheckButton.new()
	moving.text = "MOVE THE ZONE"
	moving.button_pressed = bool(knobs["moving_zone"])
	moving.tooltip_text = UITheme.wrap_tip(tip)
	moving.toggled.connect(func(on: bool) -> void: knobs["moving_zone"] = on)
	body.add_child(moving)


func _add_gets_harder(
	body: VBoxContainer, knobs: Dictionary, ranges: Dictionary, tip: String
) -> void:
	body.add_child(_knob_row(knobs, "harder_pct", "GETS HARDER", ranges, "%", tip))


func _add_red_light_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"A track runs from start to finish under a light. Holding on green moves the player along; "
						+ "when it turns red they must have let go. Being caught costs ground and play goes on. "
						+ "Reaching the finish scores 100 less 10 for each catch, never under 50; running out of "
						+ "time scores half the share of the track covered."
					)
				)
			)
		)
	)
	var ranges: Dictionary = RedLightGame.KNOB_RANGES
	var length_hint: Label = _panel._side_hint("")
	var refresh_hint: Callable = func(_value: int = 0) -> void:
		length_hint.text = red_light_summary(knobs)
	var rows: Array = [
		["distance_s", "TRACK", " s", "Seconds of holding it takes to reach the finish."],
		["time_limit_s", "TIME LIMIT", " s", "The game ends when this runs out."],
		["green_min_ms", "GREEN, SHORTEST", " ms", "The shortest a green lasts."],
		[
			"green_max_ms",
			"GREEN, LONGEST",
			" ms",
			"The longest a green lasts. Kept at least as long as the shortest."
		],
		["red_min_ms", "RED, SHORTEST", " ms", "The shortest a red lasts."],
		[
			"red_max_ms",
			"RED, LONGEST",
			" ms",
			"The longest a red lasts. Kept at least as long as the shortest."
		],
		[
			"grace_ms",
			"GRACE",
			" ms",
			"How long after a red shows before still holding counts as caught. A new press during a red is caught at once."
		],
		[
			"warning_ms",
			"WARNING",
			" ms",
			"A warning light this long at the end of each green. The player may still move through it. 0 = none."
		],
		[
			"setback_pct",
			"SETBACK",
			"%",
			"How much of the track a catch costs. 100 sends the player back to the start."
		],
	]
	for row: Array in rows:
		body.add_child(_knob_row(knobs, row[0], row[1], ranges, row[2], row[3], refresh_hint))
	var quickens: CheckButton = CheckButton.new()
	quickens.text = "LIGHTS QUICKEN NEAR THE FINISH"
	quickens.button_pressed = bool(knobs["quickens"])
	quickens.tooltip_text = (
		UITheme
		. wrap_tip(
			"On: once the player is in the last third of the track, each light lasts about a third less."
		)
	)
	quickens.toggled.connect(func(on: bool) -> void: knobs["quickens"] = on)
	body.add_child(quickens)
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"WATCHER",
					(
						"Optional: two pictures of someone watching. The first is shown while the light is green, "
						+ "looking away; the second on red, looking. Give both or neither. The lamp always shows too."
					)
				)
			)
		)
	)
	var watcher: MiniGameImageList = MiniGameImageList.new()
	body.add_child(watcher)
	watcher.setup(definition["watcher"], 2, _owner.journey_images_for_games, watcher_picture_name)
	_add_show_tiers_toggle(body, knobs)
	refresh_hint.call()
	body.add_child(length_hint)


# What each of the watcher's two pictures is for.
static func watcher_picture_name(index: int) -> String:
	return "Looking away (green)" if index == 0 else "Looking (red)"


# About how long a Red Light, Green Light takes, and a warning when its track can't be finished in its time.
static func red_light_summary(knobs: Dictionary) -> String:
	var summary: String = "About %d seconds to play." % RedLightGame.estimated_secs(knobs)
	if not RedLightGame.can_be_finished(knobs):
		summary += " The track is too long to finish in this time, even holding through every green."
	return summary


func _add_quiz_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"Your own questions, each with two to four answers. A scored question has one right answer, "
						+ "and the score is the share of those the player gets right. An ask has no right answer: "
						+ "each of its answers can set a flag or change a counter, so a later fork can turn on what "
						+ "the player said."
					)
				)
			)
		)
	)
	var ranges: Dictionary = QuizGame.KNOB_RANGES
	var length_hint: Label = _panel._side_hint("")
	var refresh_hint: Callable = func(_value: int = 0) -> void:
		length_hint.text = quiz_summary(knobs)
	var questions: QuizQuestionList = QuizQuestionList.new()
	body.add_child(questions)
	questions.setup(knobs, _panel, _owner.journey_images_for_games)
	questions.changed.connect(refresh_hint)
	body.add_child(_panel._side_field_label("ORDER", "The order the questions are asked in."))
	var order: OptionButton = OptionButton.new()
	order.add_item("As written")
	order.add_item("Shuffled each play")
	order.selected = maxi(0, QuizGame.ORDERS.find(str(knobs["order"])))
	UITheme.style_option_button(order)
	order.item_selected.connect(func(i: int) -> void: knobs["order"] = QuizGame.ORDERS[i])
	body.add_child(order)
	body.add_child(
		_knob_row(
			knobs,
			"draw",
			"ASK ONLY",
			ranges,
			"",
			"Ask only this many, drawn at random from your questions each play. 0 asks them all.",
			refresh_hint
		)
	)
	(
		body
		. add_child(
			_knob_row(
				knobs,
				"time_limit_s",
				"TIME LIMIT",
				ranges,
				" s",
				"Seconds for each scored question. 0 is no limit; anything from 1 to 4 is kept as 5. An ask never has a limit.",
				refresh_hint
			)
		)
	)
	var show_right: CheckButton = CheckButton.new()
	show_right.text = "SHOW THE RIGHT ANSWER"
	show_right.button_pressed = bool(knobs["show_right_answer"])
	show_right.tooltip_text = (
		UITheme
		. wrap_tip(
			"On: after a wrong answer, the right one is marked. Off: the player only learns they were wrong."
		)
	)
	show_right.toggled.connect(func(on: bool) -> void: knobs["show_right_answer"] = on)
	body.add_child(show_right)
	_add_show_tiers_toggle(body, knobs)
	refresh_hint.call()
	body.add_child(length_hint)


# How many questions a Quiz asks and about how long it takes, or what it still needs before it can be played.
static func quiz_summary(knobs: Dictionary) -> String:
	var asked: int = QuizGame.question_count(knobs)
	if asked == 0:
		return "Nothing can be asked yet: write a question with at least two answers."
	var scores_nothing: bool = QuizGame.reachable_scores(knobs).keys() == [100]
	return (
		"%s About %d seconds to play.%s"
		% [
			"Asks one question." if asked == 1 else "Asks %d questions." % asked,
			QuizGame.estimated_secs(knobs),
			(
				" None of them is scored, so it always lands in the top tier."
				if scores_nothing
				else ""
			),
		]
	)


func _add_show_tiers_toggle(body: VBoxContainer, knobs: Dictionary) -> void:
	var show_tiers: CheckButton = CheckButton.new()
	show_tiers.text = "SHOW TIERS ON THE METER"
	show_tiers.button_pressed = bool(knobs["show_tiers"])
	show_tiers.tooltip_text = (
		UITheme
		. wrap_tip(
			"On: the score meter marks and names each tier, so the player can see what they're chasing. Off: it shows only the score, and the tier stays a surprise until the end."
		)
	)
	show_tiers.toggled.connect(func(on: bool) -> void: knobs["show_tiers"] = on)
	body.add_child(show_tiers)


func _add_quick_time_event_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"Rings close on targets at random places during a boss round; the player presses the key "
						+ "each one names, inside the window. Place it on a boss encounter: on an attack, to "
						+ "dodge it, or on the QTE lane."
					)
				)
			)
		)
	)
	var ranges: Dictionary = QuickTimeEventGame.KNOB_RANGES
	body.add_child(_knob_row(knobs, "prompts", "PROMPTS", ranges, ""))
	_add_qte_prompt_kinds(body, knobs)
	_add_qte_key_picker(body, knobs)
	_add_qte_pause_toggle(body, knobs)
	_add_qte_look(body, knobs)
	body.add_child(_knob_row(knobs, "size_pct", "SIZE", ranges, "%"))
	body.add_child(
		_knob_row(
			knobs,
			"lead_ms",
			"RING CLOSES OVER",
			ranges,
			" ms",
			"How long a ring takes to reach its target."
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"window_ms",
			"HIT WINDOW",
			ranges,
			" ms",
			"How long a press counts, centred on the ring meeting the target."
		)
	)


func _add_qte_pause_toggle(body: VBoxContainer, knobs: Dictionary) -> void:
	var toggle: CheckButton = CheckButton.new()
	toggle.text = "PAUSE THE VIDEO"
	toggle.button_pressed = bool(knobs["pause_video"])
	toggle.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"On: the video pauses and dims where this event falls, and carries on when it's over, so the "
				+ "player misses none of it. An attack lands after it. Off: the rings play over the moving "
				+ "video, right before an attack."
			)
		)
	)
	toggle.toggled.connect(func(on: bool) -> void: knobs["pause_video"] = on)
	body.add_child(toggle)


# The colours of the rings. The hit window is drawn in the target's colour.
func _add_qte_look(body: VBoxContainer, knobs: Dictionary) -> void:
	body.add_child(_make_qte_colour_row(knobs, "ring_color", "CLOSING RING COLOUR"))
	body.add_child(_make_qte_colour_row(knobs, "target_color", "TARGET COLOUR"))


func _make_qte_colour_row(knobs: Dictionary, key: String, label: String) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var name_label: Label = _panel._side_field_label(label)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var swatch: ColorPickerButton = ColorPickerButton.new()
	swatch.custom_minimum_size = Vector2(QTE_KEY_BUTTON_SIZE, QTE_KEY_BUTTON_SIZE)
	swatch.edit_alpha = false
	swatch.color = Color.html(str(knobs[key]))
	swatch.color_changed.connect(func(value: Color) -> void: knobs[key] = value.to_html(false))
	row.add_child(swatch)
	return row


const QTE_PROMPT_KIND_NAMES: Dictionary = {
	QuickTimeEventGame.PROMPT_PRESS: "PRESS",
	QuickTimeEventGame.PROMPT_HOLD: "HOLD",
	QuickTimeEventGame.PROMPT_MASH: "MASH",
}


# Which kinds of prompt the event may use, one toggle each and always at least one on, with each kind's own
# setting under the toggles.
func _add_qte_prompt_kinds(body: VBoxContainer, knobs: Dictionary) -> void:
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"PROMPT KINDS",
					(
						"Each prompt is one of these, at random. PRESS: press the key on time. HOLD: press it on time and "
						+ "keep it down until the fill round the target completes. MASH: once the ring lands, press the key fast "
						+ "enough to fill the target before time runs out. Filling it scores 100%; falling short misses."
					)
				)
			)
		)
	)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var kinds: Array = knobs["prompt_kinds"]
	for kind: String in QuickTimeEventGame.PROMPT_KINDS:
		var toggle: Button = Button.new()
		toggle.text = QTE_PROMPT_KIND_NAMES[kind]
		toggle.toggle_mode = true
		toggle.button_pressed = kinds.has(kind)
		toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button(toggle, UITheme.MINIGAME)
		toggle.toggled.connect(
			func(on: bool) -> void:
				if on:
					kinds.append(kind)
				elif kinds.size() > 1:
					kinds.erase(kind)
				else:
					toggle.set_pressed_no_signal(true)
		)
		row.add_child(toggle)
	body.add_child(row)
	var ranges: Dictionary = QuickTimeEventGame.KNOB_RANGES
	(
		body
		. add_child(
			_knob_row(
				knobs,
				"hold_ms",
				"HOLD TIME",
				ranges,
				" ms",
				"HOLD prompts only: how long the key has to stay down after the press. The assist doesn't lengthen it."
			)
		)
	)
	(
		body
		. add_child(
			_knob_row(
				knobs,
				"mash_ms",
				"MASH TIME",
				ranges,
				" ms",
				"MASH prompts only: how long the player has to fill it, from the moment the ring lands. The assist gives half as much again."
			)
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"mash_presses",
			"MASH PRESSES",
			ranges,
			"",
			"MASH prompts only: how many presses fill it."
		)
	)


# One toggle per key a creator can ask for. Always at least one on: an event needs a key to press.
func _add_qte_key_picker(body: VBoxContainer, knobs: Dictionary) -> void:
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"KEYS",
					(
						"Each ring asks for one of these at random. Pressing another of them during a ring is a miss. "
						+ "F, M and S aren't offered, because the round already uses them."
					)
				)
			)
		)
	)
	var grid: GridContainer = GridContainer.new()
	grid.columns = QTE_KEY_COLUMNS
	var keys: Array = knobs["keys"]
	for key: String in QuickTimeEventGame.ALLOWED_KEYS:
		var toggle: Button = Button.new()
		toggle.text = key
		toggle.toggle_mode = true
		toggle.button_pressed = keys.has(key)
		toggle.custom_minimum_size = Vector2(QTE_KEY_BUTTON_SIZE, QTE_KEY_BUTTON_SIZE)
		UITheme.style_button(toggle, UITheme.MINIGAME)
		toggle.toggled.connect(
			func(on: bool) -> void:
				if on:
					keys.append(key)
				elif keys.size() > 1:
					keys.erase(key)
				else:
					toggle.set_pressed_no_signal(true)
		)
		grid.add_child(toggle)
	body.add_child(grid)


func _add_double_or_nothing_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"The player holds the first rung and chooses: cash out, or risk it to climb one rung. Losing "
						+ "a risk busts. Reaching the top rung cashes out by itself. A game of chance: it never "
						+ "awards journey score."
					)
				)
			)
		)
	)
	var ranges: Dictionary = {
		"odds":
		[
			DoubleOrNothingGame.ODDS_RANGE[0],
			DoubleOrNothingGame.ODDS_RANGE[1],
			DoubleOrNothingGame.DEFAULT_ODDS
		]
	}
	body.add_child(_knob_row(definition["knobs"], "odds", "CHANCE TO WIN EACH RISK", ranges, " %"))
	body.add_child(
		_panel._side_field_label(
			"WHEEL", "What the player spins. It changes the look only, not the rules or the odds."
		)
	)
	var wheel: OptionButton = OptionButton.new()
	for look: String in LuckWheel.LOOKS:
		wheel.add_item(str(LuckWheel.LOOK_NAMES[look]))
	wheel.selected = maxi(0, LuckWheel.LOOKS.find(str(definition["wheel"])))
	UITheme.style_option_button(wheel)
	wheel.item_selected.connect(func(i: int) -> void: definition["wheel"] = LuckWheel.LOOKS[i])
	body.add_child(wheel)


# The optional game character: someone from CAST who stands beside the game and reacts to it, in one of
# their own positions, with a portrait and a transition for each moment.
func _add_game_character(body: VBoxContainer, definition: Dictionary, rebuild: Callable) -> void:
	body.add_child(
		_panel._side_field_label(
			"GAME CHARACTER  (OPTIONAL)",
			"A character from CAST who stands outside the game's panel and reacts as it plays."
		)
	)
	var characters: Array = _owner._journey_characters
	var ids: Array = [""]
	var dd: OptionButton = OptionButton.new()
	dd.add_item("None")
	for candidate: Dictionary in characters:
		ids.append(str(candidate.get("id", "")))
		dd.add_item(str(candidate.get("name", "")))
	var block: Dictionary = definition.get("game_character", {})
	dd.selected = maxi(0, ids.find(str(block.get("character", ""))))
	UITheme.style_option_button(dd)
	dd.item_selected.connect(
		func(i: int) -> void:
			definition["game_character"] = {"character": ids[i]} if ids[i] != "" else {}
			rebuild.call()
	)
	body.add_child(dd)
	if characters.is_empty():
		body.add_child(_panel._side_hint("Add characters in JOURNEY INFO → CAST to use one here."))
	if block.is_empty():
		return
	var character: Dictionary = {}
	for candidate: Dictionary in characters:
		if str(candidate.get("id", "")) == str(block["character"]):
			character = candidate

	body.add_child(
		_panel._side_field_label(
			"POSITION", "One of the character's positions from CAST. Custom ones are made there."
		)
	)
	var placement_ids: Array = []
	var position: OptionButton = OptionButton.new()
	for placement: Dictionary in character.get("placements", []):
		placement_ids.append(str(placement.get("id", "")))
		position.add_item(str(placement.get("name", "")))
	position.selected = maxi(0, placement_ids.find(str(block.get("placement", ""))))
	UITheme.style_option_button(position)
	position.item_selected.connect(func(i: int) -> void: block["placement"] = placement_ids[i])
	body.add_child(position)

	var moments: Dictionary = block["moments"]
	for moment: String in MiniGameLibrary.GAME_CHARACTER_MOMENTS[definition["kind"]]:
		body.add_child(
			_make_moment_row(MOMENT_LABELS[moment], moments[moment], character.get("portraits", []))
		)


# One moment of a game character: its label, which portrait, and the transition into it.
func _make_moment_row(label: String, entry: Dictionary, portraits: Array) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl: Label = _panel._side_field_label(label)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)

	var portrait_ids: Array = [""]
	var pick: OptionButton = OptionButton.new()
	pick.add_item("Default portrait")
	for portrait: Dictionary in portraits:
		portrait_ids.append(str(portrait.get("id", "")))
		var portrait_name: String = str(portrait.get("name", ""))
		pick.add_item(portrait_name if portrait_name != "" else "(unnamed)")
	pick.selected = maxi(0, portrait_ids.find(str(entry.get("portrait", ""))))
	pick.custom_minimum_size = Vector2(190, 0)
	UITheme.style_option_button(pick)
	pick.item_selected.connect(func(i: int) -> void: entry["portrait"] = portrait_ids[i])
	row.add_child(pick)

	var transition: OptionButton = OptionButton.new()
	for motion: String in CastMotion.ALL:
		transition.add_item(CastMotion.NAMES[motion])
	transition.selected = maxi(0, CastMotion.ALL.find(str(entry.get("transition", ""))))
	transition.custom_minimum_size = Vector2(110, 0)
	UITheme.style_option_button(transition)
	transition.item_selected.connect(func(i: int) -> void: entry["transition"] = CastMotion.ALL[i])
	row.add_child(transition)
	var moment_box: VBoxContainer = VBoxContainer.new()
	moment_box.add_theme_constant_override("separation", 2)
	moment_box.add_child(row)
	moment_box.add_child(_make_lines_field(entry))
	return moment_box


# What the character says at one moment: up to three lines, one per row, which take turns.
func _make_lines_field(entry: Dictionary) -> TextEdit:
	var field: TextEdit = TextEdit.new()
	field.text = "\n".join(PackedStringArray(entry.get("lines", [])))
	field.placeholder_text = "What they say (optional). Up to three lines, one per row; they take turns."
	field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	field.custom_minimum_size = Vector2(0.0, LINES_FIELD_HEIGHT)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				(
					"Shown under the game with the character's name. A line stays up long enough to read and never "
					+ "holds the game up. Each can be %d characters."
				)
				% GameCharacterView.LONGEST_LINE
			)
		)
	)
	UITheme.style_text_edit(field)
	field.text_changed.connect(_on_lines_changed.bind(field, entry))
	return field


func _on_lines_changed(field: TextEdit, entry: Dictionary) -> void:
	entry["lines"] = GameCharacterView.normalize_lines(Array(field.text.split("\n")))


# One labelled number field for knob `key` of `knobs`, bounded by `ranges[key]` ([min, max, default]).
func _knob_row(
	knobs: Dictionary,
	key: String,
	label: String,
	ranges: Dictionary,
	suffix: String,
	tip: String = "",
	on_change: Callable = Callable()
) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl: Label = _panel._side_field_label(label, tip)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var spin: SpinBox = SpinBox.new()
	spin.min_value = int(ranges[key][0])
	spin.max_value = int(ranges[key][1])
	spin.step = 1
	spin.suffix = suffix
	spin.value = int(knobs[key])
	spin.custom_minimum_size = Vector2(150, 0)
	UITheme.style_spin_box(spin)
	spin.value_changed.connect(
		func(v: float) -> void:
			knobs[key] = int(v)
			if on_change.is_valid():
				on_change.call(int(v))
	)
	row.add_child(spin)
	return row


# ── Attempts and retry cost ──────────────────────────────────────────────────


func _add_attempts(body: VBoxContainer, definition: Dictionary, rebuild: Callable) -> void:
	var ranges: Dictionary = {"attempts": [1, MiniGameLibrary.MAX_ATTEMPTS, 1]}
	body.add_child(
		_knob_row(
			definition,
			"attempts",
			"ATTEMPTS",
			ranges,
			"",
			"How many times the player may play it. After a try they may keep the result or retry.",
			func(_v: int) -> void: rebuild.call()
		)
	)
	if int(definition["attempts"]) <= 1:
		return
	body.add_child(_panel._side_field_label("A RETRY IS OFFERED"))
	var rule: OptionButton = OptionButton.new()
	rule.add_item("After any result")
	rule.add_item("Only after the lowest tier")
	rule.selected = maxi(0, MiniGameLibrary.RETRY_RULES.find(str(definition["retry_when"])))
	UITheme.style_option_button(rule)
	rule.item_selected.connect(
		func(i: int) -> void: definition["retry_when"] = MiniGameLibrary.RETRY_RULES[i]
	)
	body.add_child(rule)
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"EACH RETRY COSTS",
					"Paid when the player chooses to retry. Without the coins, they keep the result they have."
				)
			)
		)
	)
	body.add_child(_make_changes_editor(definition["retry_cost"], "COINS SPENT", false, false))


# ── Tiers (skill games) ──────────────────────────────────────────────────────


func _add_score_tiers(body: VBoxContainer, definition: Dictionary, rebuild: Callable) -> void:
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"TIERS",
					"The score reaches the highest tier whose FROM SCORE it meets. The lowest tier always starts at 0."
				)
			)
		)
	)
	var tiers: Array = definition["tiers"]
	for i: int in tiers.size():
		body.add_child(_make_score_tier_card(definition, i, rebuild))
	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD TIER"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			var top: int = int((tiers[-1] as Dictionary)["min_score"])
			tiers.append({"name": "Tier %d" % (tiers.size() + 1), "min_score": mini(100, top + 10)})
			rebuild.call()
	)
	body.add_child(add_btn)

	# Auto-advance only guards a game that waits on the player, which one over a playing round never does.
	if not MiniGameLibrary.HOST_NODE in MiniGameLibrary.KIND_HOSTS[definition["kind"]]:
		return
	body.add_child(_panel._side_field_label("IF AUTO-ADVANCE RUNS OUT"))
	var timeout: OptionButton = OptionButton.new()
	var tier_ids: Array = [""]
	timeout.add_item("The lowest tier")
	for tier: Dictionary in tiers:
		tier_ids.append(tier["id"])
		timeout.add_item(str(tier["name"]))
	timeout.selected = maxi(0, tier_ids.find(str(definition["timeout_tier"])))
	UITheme.style_option_button(timeout)
	timeout.item_selected.connect(func(i: int) -> void: definition["timeout_tier"] = tier_ids[i])
	body.add_child(timeout)


func _make_score_tier_card(definition: Dictionary, index: int, rebuild: Callable) -> Control:
	var tiers: Array = definition["tiers"]
	var tier: Dictionary = tiers[index]
	var card: VBoxContainer = _card()

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var name_edit: LineEdit = LineEdit.new()
	name_edit.text = str(tier["name"])
	name_edit.placeholder_text = "Tier name, e.g. Perfect"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(v: String) -> void: tier["name"] = v)
	head.add_child(name_edit)
	if index == 0:
		var from_zero: Label = Label.new()
		from_zero.text = "FROM 0%"
		UITheme.style_label(from_zero, UITheme.TEXT_HINT, 11)
		head.add_child(from_zero)
	else:
		var from: SpinBox = SpinBox.new()
		from.min_value = 1
		from.max_value = 100
		from.prefix = "FROM"
		from.suffix = "%"
		from.value = int(tier["min_score"])
		UITheme.style_spin_box(from)
		# Re-sorted when the editor closes or something is added, so typing a score doesn't jump the
		# tier around mid-edit.
		from.value_changed.connect(func(v: float) -> void: tier["min_score"] = int(v))
		head.add_child(from)
	if tiers.size() > 1:
		var remove: Button = Button.new()
		remove.text = "✕"
		remove.tooltip_text = "Remove this tier"
		UITheme.style_button(remove, UITheme.DANGER, 8, 4, 11)
		remove.pressed.connect(
			func() -> void:
				tiers.remove_at(index)
				rebuild.call()
		)
		head.add_child(remove)
	card.add_child(head)
	card.add_child(_make_result_text_field(tier, "result_text"))
	card.add_child(_rewards_toggle(tier["rewards"], true))
	return card.get_parent() as Control


# ── The ladder (Double or Nothing) ───────────────────────────────────────────


func _add_ladder(body: VBoxContainer, definition: Dictionary, rebuild: Callable) -> void:
	body.add_child(
		_panel._side_field_label(
			"THE LADDER",
			"Rung 1 is what the player holds at the start. Cashing out pays the rung they hold."
		)
	)
	var rungs: Array = definition["rungs"]
	for i: int in rungs.size():
		var rung: Dictionary = rungs[i]
		var card: VBoxContainer = _card()
		var head: HBoxContainer = HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		var number: Label = Label.new()
		number.text = "RUNG %d%s" % [i + 1, "  (TOP)" if i == rungs.size() - 1 else ""]
		UITheme.style_label(number, UITheme.MINIGAME, 11)
		head.add_child(number)
		var label_edit: LineEdit = LineEdit.new()
		label_edit.text = str(rung["label"])
		label_edit.placeholder_text = "Label shown to the player (optional)"
		label_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_line_edit(label_edit)
		label_edit.text_changed.connect(func(v: String) -> void: rung["label"] = v)
		head.add_child(label_edit)
		if rungs.size() > DoubleOrNothingGame.MIN_RUNGS:
			var remove: Button = Button.new()
			remove.text = "✕"
			remove.tooltip_text = "Remove this rung"
			UITheme.style_button(remove, UITheme.DANGER, 8, 4, 11)
			var at: int = i
			remove.pressed.connect(
				func() -> void:
					rungs.remove_at(at)
					rebuild.call()
			)
			head.add_child(remove)
		card.add_child(head)
		card.add_child(_make_result_text_field(rung, "result_text"))
		card.add_child(_rewards_toggle(rung["rewards"], false))
		body.add_child(card.get_parent())
	if rungs.size() < DoubleOrNothingGame.MAX_RUNGS:
		var add_btn: Button = Button.new()
		add_btn.text = "＋ ADD RUNG"
		add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button(add_btn, UITheme.PURPLE_MID)
		add_btn.pressed.connect(
			func() -> void:
				rungs.append({"label": "", "rewards": {}})
				rebuild.call()
		)
		body.add_child(add_btn)

	_add_bust_card(body, definition)


func _add_bust_card(body: VBoxContainer, definition: Dictionary) -> void:
	var bust: VBoxContainer = _card()
	var bust_head: Label = Label.new()
	bust_head.text = "IF THEY BUST"
	UITheme.style_label(bust_head, UITheme.DANGER, 11)
	bust.add_child(bust_head)
	bust.add_child(_make_result_text_field(definition, "bust_result_text"))
	bust.add_child(_rewards_toggle(definition["bust_rewards"], false))
	body.add_child(bust.get_parent())


# ── The pot (Push Your Luck) ─────────────────────────────────────────────────


func _add_pot_tiers(body: VBoxContainer, definition: Dictionary, rebuild: Callable) -> void:
	(
		body
		. add_child(
			(
				_panel
				. _side_field_label(
					"POT TIERS",
					"Banking reaches the highest tier whose FROM POT the pot meets. The lowest tier always starts at 0."
				)
			)
		)
	)
	var tiers: Array = definition["pot_tiers"]
	for i: int in tiers.size():
		body.add_child(_make_pot_tier_card(tiers, i, rebuild))
	var add_btn: Button = Button.new()
	add_btn.text = "＋ ADD TIER"
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(add_btn, UITheme.PURPLE_MID)
	add_btn.pressed.connect(
		func() -> void:
			var top: int = int((tiers[-1] as Dictionary)["min_pot"])
			tiers.append({"name": "Tier %d" % (tiers.size() + 1), "min_pot": top + POT_TIER_STEP})
			rebuild.call()
	)
	body.add_child(add_btn)
	_add_bust_card(body, definition)


func _make_pot_tier_card(tiers: Array, index: int, rebuild: Callable) -> Control:
	var tier: Dictionary = tiers[index]
	var card: VBoxContainer = _card()
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var name_edit: LineEdit = LineEdit.new()
	name_edit.text = str(tier["name"])
	name_edit.placeholder_text = "Tier name, e.g. Big Win"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_line_edit(name_edit)
	name_edit.text_changed.connect(func(v: String) -> void: tier["name"] = v)
	head.add_child(name_edit)
	if index == 0:
		var from_zero: Label = Label.new()
		from_zero.text = "FROM 0"
		UITheme.style_label(from_zero, UITheme.TEXT_HINT, 11)
		head.add_child(from_zero)
	else:
		var from: SpinBox = SpinBox.new()
		from.min_value = 1
		from.max_value = PushYourLuckGame.MAX_POT
		from.prefix = "FROM"
		from.value = int(tier["min_pot"])
		UITheme.style_spin_box(from)
		# Re-sorted when the editor closes or something is added, so typing doesn't jump the tier around.
		from.value_changed.connect(func(v: float) -> void: tier["min_pot"] = int(v))
		head.add_child(from)
	if tiers.size() > 1:
		var remove: Button = Button.new()
		remove.text = "✕"
		remove.tooltip_text = "Remove this tier"
		UITheme.style_button(remove, UITheme.DANGER, 8, 4, 11)
		remove.pressed.connect(
			func() -> void:
				tiers.remove_at(index)
				rebuild.call()
		)
		head.add_child(remove)
	card.add_child(head)
	card.add_child(_make_result_text_field(tier, "result_text"))
	card.add_child(_rewards_toggle(tier["rewards"], false))
	return card.get_parent() as Control


func _add_push_your_luck_knobs(body: VBoxContainer, definition: Dictionary) -> void:
	var knobs: Dictionary = definition["knobs"]
	(
		body
		. add_child(
			(
				_panel
				. _side_hint(
					(
						"The player starts with a small pot and chooses: bank it, or draw a token from a bag whose "
						+ "contents are always shown. Drawn tokens stay out, so the risk follows from what's left. "
						+ "With nothing left but traps, it banks by itself. A game of chance: it never awards journey "
						+ "score."
					)
				)
			)
		)
	)
	body.add_child(
		_panel._side_field_label(
			"STACK", "What the player is piling up. It changes the look only, not the rules."
		)
	)
	var stack: OptionButton = OptionButton.new()
	for style: String in StackArt.STYLES:
		stack.add_item(str(StackArt.STYLE_NAMES[style]))
	stack.selected = maxi(0, StackArt.STYLES.find(str(definition["stack"])))
	UITheme.style_option_button(stack)
	stack.item_selected.connect(func(i: int) -> void: definition["stack"] = StackArt.STYLES[i])
	body.add_child(stack)

	var ranges: Dictionary = PushYourLuckGame.KNOB_RANGES
	var bag_hint: Label = _panel._side_hint("")
	var refresh_hint: Callable = func(_value: int = 0) -> void:
		var values: int = int(knobs["value_tokens"])
		var traps: int = int(knobs["traps"])
		var total: int = values + traps + int(knobs["shields"]) + int(knobs["doublers"])
		bag_hint.text = (
			"The first push's risk is %d in %d (%d%%). Typical pots: %d at the start, %d with half the value tokens, %d with them all. With doubling, the most a run can hold is %d."
			% [
				traps,
				total,
				roundi(100.0 * traps / total),
				PushYourLuckGame.typical_pot(knobs, 0),
				PushYourLuckGame.typical_pot(knobs, floori(values / 2.0)),
				PushYourLuckGame.typical_pot(knobs, values),
				PushYourLuckGame.highest_pot(knobs),
			]
		)
	body.add_child(
		_knob_row(
			knobs,
			"value_tokens",
			"VALUE TOKENS",
			ranges,
			"",
			"Each adds to the pot, and adds more than the one before.",
			refresh_hint
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"traps",
			"TRAPS",
			ranges,
			"",
			"Each busts the player, unless they hold a shield.",
			refresh_hint
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"shields",
			"SHIELDS",
			ranges,
			"",
			"Each saves the player from one trap.",
			refresh_hint
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"doublers",
			"DOUBLERS",
			ranges,
			"",
			"Each doubles the pot as it stands, so a late one is worth the most.",
			refresh_hint
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"base_gain",
			"AVERAGE VALUE",
			ranges,
			"",
			"What the starting pot averages. Each value lands up to half as much again either way.",
			refresh_hint
		)
	)
	body.add_child(
		_knob_row(
			knobs,
			"gain_growth",
			"VALUE GROWS BY",
			ranges,
			"",
			"Added to the average with each value token drawn.",
			refresh_hint
		)
	)
	refresh_hint.call()
	body.add_child(bag_hint)


# ── Rewards ──────────────────────────────────────────────────────────────────


# A collapsed "REWARDS …" button with a summary, opening the fields for `rewards` beneath it. Collapsed
# by default: a game with five tiers would otherwise be a wall of pickers.
func _rewards_toggle(rewards: Dictionary, allow_score: bool) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var toggle: Button = Button.new()
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UITheme.style_button_subtle(toggle, UITheme.PURPLE_BRIGHT, 8, 4, 11)
	box.add_child(toggle)
	var fields: Control = _make_changes_editor(rewards, "COINS (− TAKES COINS)", true, allow_score)
	fields.visible = false
	box.add_child(fields)
	var refresh_label: Callable = func() -> void:
		toggle.text = "%s REWARDS:  %s" % ["▾" if fields.visible else "▸", rewards_summary(rewards)]
	refresh_label.call()
	toggle.pressed.connect(
		func() -> void:
			fields.visible = not fields.visible
			refresh_label.call()
	)
	return box


# The fields for a rewards (or retry-cost) block, writing into `target`. `gives` adds the item given;
# `allow_score` adds journey score (skill games only).
func _make_changes_editor(
	target: Dictionary, coins_label: String, gives: bool, allow_score: bool
) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.add_child(_panel._side_field_label(coins_label))
	var coins: SpinBox = SpinBox.new()
	coins.min_value = -COINS_LIMIT if gives else 0
	coins.max_value = COINS_LIMIT
	coins.value = int(target.get("coins", 0))
	UITheme.style_spin_box(coins)
	coins.value_changed.connect(func(v: float) -> void: target["coins"] = int(v))
	col.add_child(coins)
	if gives:
		col.add_child(_panel._side_field_label("ITEM GIVEN"))
		var values: Array = [""]
		var dd: OptionButton = OptionButton.new()
		dd.add_item("None")
		for id: String in _panel._all_item_ids():
			values.append(id)
			dd.add_item(_panel._item_display_name(id))
		dd.selected = maxi(0, values.find(str(target.get("item", ""))))
		UITheme.style_option_button(dd)
		_panel._apply_item_tooltips(dd, values)
		dd.item_selected.connect(func(i: int) -> void: target["item"] = values[i])
		col.add_child(dd)
	col.add_child(_panel._make_remove_items_field(target))
	col.add_child(_panel._make_set_flags_field(target))
	col.add_child(_panel._make_set_counters_field(target))
	if allow_score:
		col.add_child(
			_panel._side_field_label(
				"JOURNEY SCORE", "Added to the run's score — and so to the leaderboard. 0 = none."
			)
		)
		var score: SpinBox = SpinBox.new()
		score.max_value = COINS_LIMIT
		score.value = int(target.get("score", 0))
		UITheme.style_spin_box(score)
		score.value_changed.connect(func(v: float) -> void: target["score"] = int(v))
		col.add_child(score)
	return col


# One line saying what a rewards block does: "♦ +20 · Key · ⚑ 1 · 🔢 1", or "nothing".
static func rewards_summary(rewards: Dictionary) -> String:
	var parts: Array[String] = []
	var coins: int = int(rewards.get("coins", 0))
	if coins != 0:
		parts.append("♦ %+d" % coins)
	if str(rewards.get("item", "")) != "":
		parts.append("+ item")
	var taken: int = (rewards.get("remove_items", []) as Array).size()
	if taken > 0:
		parts.append("− %d item%s" % [taken, "" if taken == 1 else "s"])
	var flags: int = (
		(rewards.get("set_flags", []) as Array).size()
		+ (rewards.get("clear_flags", []) as Array).size()
	)
	if flags > 0:
		parts.append("⚑ %d" % flags)
	var counters: int = (rewards.get("set_counters", {}) as Dictionary).size()
	if counters > 0:
		parts.append("🔢 %d" % counters)
	if int(rewards.get("score", 0)) > 0:
		parts.append("score +%d" % int(rewards["score"]))
	return " · ".join(PackedStringArray(parts)) if not parts.is_empty() else "nothing"


# A bordered card; returns its content column (the card is its parent).
func _card() -> VBoxContainer:
	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.PANEL_BG
	style.border_color = Color(UITheme.MINIGAME, 0.35)
	style.set_border_width_all(1)
	style.set_corner_radius_all(UITheme.CORNER_RADIUS)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	return col


# ── A mini-game node's side panel ────────────────────────────────────────────


func make_node_editor(data: Dictionary, reselect: Callable) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.add_child(_panel._side_field_label("GAME"))

	var library: Array = _owner._journey_minigames
	var ids: Array = [""]
	var dd: OptionButton = OptionButton.new()
	dd.add_item("(pick a game)")
	for definition: Dictionary in library:
		if str(definition["kind"]) in NODE_KINDS:
			ids.append(definition["id"])
			dd.add_item("%s  —  %s" % [definition["name"], KIND_NAMES[definition["kind"]]])
	dd.selected = maxi(0, ids.find(str(data.get("game", ""))))
	dd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_option_button(dd)
	dd.item_selected.connect(
		func(i: int) -> void:
			data["game"] = ids[i]
			_owner._refresh_graph()
			reselect.call(0)
	)
	col.add_child(dd)

	var game_id: String = str(data.get("game", ""))
	var index: int = library.find(MiniGameLibrary.find(library, game_id))
	if index >= 0:
		var uses: int = usage_count(game_id)
		if uses > 1:
			col.add_child(
				_panel._side_hint(
					"Played by %d mini-game nodes — editing it changes all of them." % uses
				)
			)
		if not _owner._rendition_parent_minigame_ids.has(game_id):
			var edit_btn: Button = Button.new()
			edit_btn.text = "✎ EDIT THIS GAME"
			edit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			UITheme.style_button(edit_btn, UITheme.MINIGAME)
			edit_btn.pressed.connect(func() -> void: open_definition(index, reselect.bind(0)))
			col.add_child(edit_btn)

	# One button, whatever the game: its type is picked inside its editor.
	var new_btn: Button = Button.new()
	new_btn.text = "＋ NEW GAME"
	new_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(new_btn, UITheme.PURPLE_MID, 8, 6, 11)
	new_btn.pressed.connect(
		func() -> void:
			var new_index: int = add_definition(NEW_GAME_KIND)
			data["game"] = library[new_index]["id"]
			_owner._refresh_graph()
			open_definition(new_index, reselect.bind(0))
	)
	col.add_child(new_btn)

	col.add_child(_panel._side_divider_line())
	col.add_child(_panel._make_setting_picker(data))
	col.add_child(_panel._make_scene_override_section(data))
	return col
