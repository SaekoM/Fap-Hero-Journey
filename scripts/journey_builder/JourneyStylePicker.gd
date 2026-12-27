class_name JourneyStylePicker
extends VBoxContainer

# Picks a style (JourneyStyle): a preset, or CUSTOM with each of its seven parts, beside a live sample of what it
# gives and a real button to try its button feel on. A custom style's palette may be four colours of the author's own. The same picker sets a journey's style
# and a place's look.
#
# Where the thing being styled can go without a style of its own (a place takes the journey's), the first
# choice is that, named by `inherit_label`, and it stores {}. A journey has no such choice:
# there, the app's own stores {}, so a journey that never picks a style saves exactly as it did before styles.

signal changed(style: Dictionary)

# The choice that stores no style: take whatever is inherited.
const OPTION_INHERIT: String = ""
const PART_LABELS: Dictionary = {
	JourneyStyle.PART_PALETTE: "PALETTE",
	JourneyStyle.PART_MATERIAL: "MATERIAL",
	JourneyStyle.PART_FRAME: "PANEL FRAME",
	JourneyStyle.PART_PARTICLES: "PARTICLES",
	JourneyStyle.PART_SOUNDS: "SOUNDS",
	JourneyStyle.PART_TRANSITION: "TRANSITION",
	JourneyStyle.PART_BUTTONS: "BUTTON FEEL",
}
const PART_TIPS: Dictionary = {
	JourneyStyle.PART_PALETTE: "The colours of the game's panel, its text and its buttons.",
	JourneyStyle.PART_MATERIAL:
	"How the plain looks are drawn: tracks, fills, lamps, tokens and rings. The drawn objects keep their own.",
	JourneyStyle.PART_FRAME: "The border of the game's panel and the corners of its buttons.",
	JourneyStyle.PART_PARTICLES: "What a burst throws when something goes well.",
	JourneyStyle.PART_SOUNDS:
	"The voice of the game's built-in sounds and of the transition's. Click the sample to hear it. Recordings, like the lock's latch, stay as they are.",
	JourneyStyle.PART_TRANSITION:
	"How the screen closes and opens between two nodes: a fade, or one of the kinds that move across the screen, close on its centre or break it up. Every kind but Fade makes a sound in the style's SOUNDS voice. It always takes the same time.",
	JourneyStyle.PART_BUTTONS:
	"How a button answers the pointer. Tint: its fill takes a little of its colour. Glow: a halo. Lift: a raised key that stands on a ledge, rises, and is pushed flat when pressed. Underline: a heavy bar along its bottom. Invert: it fills with its colour. Heavy edge: its border thickens. Ghost: only its words show until the pointer finds it. Grow: it swells. Tab: a heavy bar down its left side. Soften: its corners round off. Every one fills in when pressed.",
}
const LAYOUT_LABEL: String = "SHOP AND END SCREEN"
const LAYOUT_TIP: String = "How the shop and the end screen are laid out in this style. Whole page: the screen is the page, with a header and a footer, and the style's frame is on the cards and panels inside it. Framed panel: everything sits in one panel in the middle of the screen, inside the style's frame. Each preset starts with the one that suits it, and a journey styled before FHJ 1.0 keeps the framed panel until you change it."
# The four colours of a palette of the author's own, and what each one colours.
const OWN_COLOUR_LABELS: Dictionary = {
	JourneyStyle.OWN_SURFACE: "SURFACE",
	JourneyStyle.OWN_EDGE: "EDGE",
	JourneyStyle.OWN_ACCENT: "ACCENT",
	JourneyStyle.OWN_GLOW: "GLOW",
}
const OWN_COLOUR_TIPS: Dictionary = {
	JourneyStyle.OWN_SURFACE:
	"What panels are made of. Text is made dark on a light surface and light on a dark one.",
	JourneyStyle.OWN_EDGE: "Borders and outlines.",
	JourneyStyle.OWN_ACCENT: "Titles, the main buttons and whatever the player acts on.",
	JourneyStyle.OWN_GLOW: "Bursts, light and celebration.",
}
# What the colours that mean something are called when an author's accent comes close to one.
const MEANING_NAMES: Dictionary = {
	"danger": "the red that means danger",
	"warning": "the amber that means a warning",
	"success": "the green that means success",
}
const LABEL_FONT_SIZE: int = 10
const SWATCH_SIZE: float = 30.0
const OWN_COLOUR_LABEL_WIDTH: float = 80.0
const SAMPLE_HEIGHT: float = 104.0
const SAMPLE_BURST_STRENGTH: float = 0.6
# A real button in the style, to move the pointer over and press: the one thing a picture of a style can't show.
const TRY_BUTTON_TEXT: String = "TRY THIS BUTTON"
const TRY_PANEL_MARGIN: int = 10

# How tall the sample is, at least. Set before setup().
var sample_height: float = SAMPLE_HEIGHT
# Whether the style being picked may carry files of its own: a typeface, a panel picture, sounds
# (StyleFilesPicker). True for a journey's style; a place has a look only. Set before setup().
var offers_files: bool = false

var _stored: Dictionary = {}
var _inherit_label: String = ""
var _inherited: Dictionary = {}
var _definition: Dictionary = {}
var _options: Array[String] = []
var _preset: OptionButton
var _parts_box: VBoxContainer
var _layout_box: VBoxContainer
var _layout_picker: OptionButton
var _part_pickers: Dictionary = {}  # part -> OptionButton
var _own_colours_box: VBoxContainer
var _own_colour_swatches: Dictionary = {}  # role -> ColorPickerButton
var _accent_warning: Label
var _files_picker: StyleFilesPicker = null
var _sample: Sample
var _try_panel: PanelContainer
var _try_button: Button


# `stored` is the style as saved. `inherit_label` names the choice that stores none ("" = there isn't one), and
# `inherited` is the style that choice gives. `definition` may carry an "accent_color" for the sample to be drawn
# in.
func setup(
	stored: Dictionary,
	inherit_label: String = "",
	inherited: Dictionary = {},
	definition: Dictionary = {}
) -> void:
	_stored = JourneyStyle.normalize(stored)
	_inherit_label = inherit_label
	_inherited = JourneyStyle.normalize(inherited)
	_definition = definition
	add_theme_constant_override("separation", 6)
	_build()
	_show_stored()


func _exit_tree() -> void:
	UISound.use_the_apps_own_game_sounds()


# ── What the choices mean ────────────────────────────────────────────────────


# The choices in order: the inherited one if there is one, each preset, then custom.
static func option_ids(has_inherit: bool) -> Array[String]:
	var ids: Array[String] = []
	if has_inherit:
		ids.append(OPTION_INHERIT)
	ids.append_array(JourneyStyle.PRESETS)
	ids.append(JourneyStyle.PRESET_CUSTOM)
	return ids


# Which choice shows a stored style. No style is the inherited choice where there is one, else the app's own.
static func option_of(stored: Dictionary, has_inherit: bool) -> String:
	var style: Dictionary = JourneyStyle.normalize(stored)
	if style.is_empty():
		return OPTION_INHERIT if has_inherit else JourneyStyle.PRESET_APP
	return str(style["preset"])


# What a choice stores. `parts` are the seven parts a custom style starts from: those of what was showing.
static func style_for_option(option: String, has_inherit: bool, parts: Dictionary) -> Dictionary:
	if option == OPTION_INHERIT:
		return {}
	if option == JourneyStyle.PRESET_APP and not has_inherit:
		return {}
	if option != JourneyStyle.PRESET_CUSTOM:
		return JourneyStyle.normalize({"preset": option})
	var custom: Dictionary = parts.duplicate()
	custom["preset"] = JourneyStyle.PRESET_CUSTOM
	return JourneyStyle.normalize(custom)


# The stored style that is in effect: the one chosen here, or the inherited one when none is.
func effective_style() -> Dictionary:
	return _stored if not _stored.is_empty() else _inherited


func _has_inherit() -> bool:
	return _inherit_label != ""


# ── Building ─────────────────────────────────────────────────────────────────


func _build() -> void:
	_options = option_ids(_has_inherit())
	_preset = OptionButton.new()
	_preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for option: String in _options:
		_preset.add_item(_option_name(option))
	UITheme.style_option_button(_preset)
	_preset.item_selected.connect(_on_preset_selected)
	add_child(_preset)

	_parts_box = VBoxContainer.new()
	_parts_box.add_theme_constant_override("separation", 4)
	add_child(_parts_box)
	for part: String in JourneyStyle.PARTS:
		_parts_box.add_child(_part_label(part))
		var picker: OptionButton = OptionButton.new()
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for choice: String in JourneyStyle.PART_CHOICES[part]:
			picker.add_item(JourneyStyle.part_choice_name(part, choice))
		UITheme.style_option_button(picker)
		picker.item_selected.connect(_on_part_selected.bind(part))
		_parts_box.add_child(picker)
		_part_pickers[part] = picker

	_build_own_colours()
	_build_layout_picker()
	if offers_files:
		_files_picker = StyleFilesPicker.new()
		_files_picker.changed.connect(_on_files_changed)
		add_child(_files_picker)

	_build_try_button()

	_sample = Sample.new()
	_sample.custom_minimum_size = Vector2(0.0, sample_height)
	_sample.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sample.tooltip_text = UITheme.wrap_tip(
		"A sample of this style. Click it to see its burst and hear its sounds."
	)
	_sample.clicked.connect(_on_sample_clicked)
	add_child(_sample)


# The layout of the shop and the end screen: offered with any style that brings a look, preset or custom.
func _build_layout_picker() -> void:
	_layout_box = VBoxContainer.new()
	_layout_box.add_theme_constant_override("separation", 4)
	add_child(_layout_box)
	var label: Label = Label.new()
	label.text = LAYOUT_LABEL
	label.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	label.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.tooltip_text = UITheme.wrap_tip(LAYOUT_TIP)
	_layout_box.add_child(label)
	_layout_picker = OptionButton.new()
	_layout_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for layout: String in JourneyStyle.LAYOUTS:
		_layout_picker.add_item(str(JourneyStyle.LAYOUT_NAMES[layout]))
	UITheme.style_option_button(_layout_picker)
	_layout_picker.item_selected.connect(_on_layout_selected)
	_layout_box.add_child(_layout_picker)


# A button to try, standing on a strip of the style's surface so it is seen on the ground it was made for.
func _build_try_button() -> void:
	_try_panel = PanelContainer.new()
	_try_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_try_panel)
	_try_button = Button.new()
	_try_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_try_button.tooltip_text = UITheme.wrap_tip(
		"Move the pointer over this button and press it, to feel how this style's buttons answer."
	)
	_try_panel.add_child(_try_button)


# The four colour pickers of a palette of the author's own, shown only while that palette is chosen.
func _build_own_colours() -> void:
	_own_colours_box = VBoxContainer.new()
	_own_colours_box.add_theme_constant_override("separation", 4)
	_parts_box.add_child(_own_colours_box)
	# Under the palette's picker, which is the first of the parts.
	_parts_box.move_child(_own_colours_box, 2)
	for role: String in JourneyStyle.OWN_COLOUR_ROLES:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var label: Label = Label.new()
		label.text = str(OWN_COLOUR_LABELS[role])
		label.custom_minimum_size = Vector2(OWN_COLOUR_LABEL_WIDTH, 0.0)
		label.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		label.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		label.tooltip_text = UITheme.wrap_tip(str(OWN_COLOUR_TIPS[role]))
		row.add_child(label)
		var swatch: ColorPickerButton = ColorPickerButton.new()
		swatch.custom_minimum_size = Vector2(SWATCH_SIZE, SWATCH_SIZE)
		swatch.edit_alpha = false
		swatch.color_changed.connect(_on_own_colour_changed.bind(role))
		row.add_child(swatch)
		_own_colour_swatches[role] = swatch
		_own_colours_box.add_child(row)
	_accent_warning = Label.new()
	_accent_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_accent_warning.add_theme_color_override("font_color", UITheme.STATUS_WARNING)
	_accent_warning.add_theme_font_size_override("font_size", LABEL_FONT_SIZE + 1)
	_own_colours_box.add_child(_accent_warning)


# What to tell an author whose accent could be mistaken for a colour that means something; "" when it couldn't.
static func accent_warning(accent: Color) -> String:
	var meaning: String = JourneyStyle.meaning_near(accent)
	if meaning == "":
		return ""
	return (
		"This accent is close to %s. It is allowed, but players may read it that way."
		% MEANING_NAMES[meaning]
	)


# Hands the sample over to be shown somewhere else: beside the choices rather than under them, where it stays in
# view however long they grow. The picker goes on drawing it.
func detach_sample() -> Control:
	remove_child(_sample)
	return _sample


func _option_name(option: String) -> String:
	if option == OPTION_INHERIT:
		return _inherit_label
	return str(JourneyStyle.PRESET_NAMES[option])


func _part_label(part: String) -> Label:
	var label: Label = Label.new()
	label.text = str(PART_LABELS[part])
	label.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	label.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
	label.uppercase = true
	# A Label ignores the mouse by default, so a tooltip on one would never be seen.
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.tooltip_text = UITheme.wrap_tip(str(PART_TIPS[part]))
	return label


# ── Showing and changing ─────────────────────────────────────────────────────


func _show_stored() -> void:
	_preset.selected = maxi(0, _options.find(option_of(_stored, _has_inherit())))
	var is_custom: bool = str(_stored.get("preset", "")) == JourneyStyle.PRESET_CUSTOM
	_parts_box.visible = is_custom
	var parts: Dictionary = JourneyStyle.parts_of(effective_style())
	for part: String in JourneyStyle.PARTS:
		var choices: Array = JourneyStyle.PART_CHOICES[part]
		(_part_pickers[part] as OptionButton).selected = maxi(0, choices.find(parts[part]))
	_show_own_colours(parts)
	_layout_box.visible = JourneyStyle.is_a_look(_stored)
	_layout_picker.selected = maxi(
		0, JourneyStyle.LAYOUTS.find(JourneyStyle.layout_of(effective_style()))
	)
	if _files_picker != null:
		_files_picker.show_files(_stored, not _stored.is_empty())
	refresh_sample()


func _show_own_colours(parts: Dictionary) -> void:
	_own_colours_box.visible = parts[JourneyStyle.PART_PALETTE] == JourneyStyle.PALETTE_OWN
	if not _own_colours_box.visible:
		return
	var colours: Dictionary = parts[JourneyStyle.COLOURS_KEY]
	for role: String in JourneyStyle.OWN_COLOUR_ROLES:
		var swatch: ColorPickerButton = _own_colour_swatches[role]
		var stored_colour: Color = Color.html(colours[role])
		# Left alone when it already shows this colour, so a colour being dragged isn't snapped to its stored form.
		if not swatch.color.is_equal_approx(stored_colour):
			swatch.color = stored_colour
	var warning: String = accent_warning(Color.html(colours[JourneyStyle.OWN_ACCENT]))
	_accent_warning.text = warning
	_accent_warning.visible = warning != ""


# Redraws the sample for what the picker shows now.
func refresh_sample() -> void:
	_sample.style = JourneyStyle.resolve(effective_style(), _definition, UITheme.colour_mode)
	_sample.queue_redraw()
	# So the voice is ready by the time the sample is clicked.
	UISound.use_game_sound_set(_sample.style.sounds)
	_show_try_button(_sample.style)


# Dresses the button to try, and the strip it stands on, in `style`.
func _show_try_button(style: JourneyStyle) -> void:
	var ground: StyleBoxFlat = StylePanel.stylebox(style)
	ground.set_content_margin_all(TRY_PANEL_MARGIN)
	_try_panel.add_theme_stylebox_override("panel", ground)
	# Its words are set each time, since styling a button changes how they are written.
	_try_button.text = TRY_BUTTON_TEXT
	StylePanel.style_button(_try_button, style.accent, style)


func _on_preset_selected(index: int) -> void:
	var showing: Dictionary = JourneyStyle.parts_of(effective_style())
	# A preset starts with its own layout; a custom style starts with the one that was showing.
	var layout: String = JourneyStyle.preset_layout(_options[index])
	if layout == "":
		layout = JourneyStyle.layout_of(effective_style())
	_store(style_for_option(_options[index], _has_inherit(), showing), layout)


func _on_layout_selected(index: int) -> void:
	_store(_stored.duplicate(true), JourneyStyle.LAYOUTS[index])


func _on_part_selected(index: int, part: String) -> void:
	var custom: Dictionary = JourneyStyle.parts_of(_stored)
	var choice: String = JourneyStyle.PART_CHOICES[part][index]
	# An author's own colours start as those of the palette they were looking at.
	if choice == JourneyStyle.PALETTE_OWN and not custom.has(JourneyStyle.COLOURS_KEY):
		custom[JourneyStyle.COLOURS_KEY] = JourneyStyle.own_colours_from(
			custom[JourneyStyle.PART_PALETTE]
		)
	custom[part] = choice
	custom["preset"] = JourneyStyle.PRESET_CUSTOM
	_store(JourneyStyle.normalize(custom))


func _on_own_colour_changed(colour: Color, role: String) -> void:
	var custom: Dictionary = JourneyStyle.parts_of(_stored)
	if not custom.has(JourneyStyle.COLOURS_KEY):
		return
	custom[JourneyStyle.COLOURS_KEY][role] = "#" + colour.to_html(false)
	custom["preset"] = JourneyStyle.PRESET_CUSTOM
	_store(JourneyStyle.normalize(custom))


# Stores `style`, a new preset or new parts, keeping the files the style had: changing its look doesn't drop its
# typeface, its picture or its sounds. Only going back to no style at all does, since there is then no style to
# carry them. It is stored with `layout`, or with the layout the style had when none is given.
func _store(style: Dictionary, layout: String = "") -> void:
	var kept_layout: String = layout if layout != "" else JourneyStyle.layout_of(_stored)
	var laid_out: Dictionary = JourneyStyle.with_layout(style, kept_layout)
	_stored = laid_out if laid_out.is_empty() else JourneyStyle.with_files_of(laid_out, _stored)
	_show_stored()
	changed.emit(_stored.duplicate(true))


func _on_files_changed(files: Dictionary) -> void:
	if _stored.is_empty():
		return
	_stored = JourneyStyle.with_files_of(_stored, files)
	_show_stored()
	changed.emit(_stored.duplicate(true))


func _on_sample_clicked() -> void:
	MiniGameFx.burst(_sample, _sample.size / 2.0, SAMPLE_BURST_STRENGTH, _sample.style)
	UISound.use_game_sound_set(_sample.style.sounds)
	UISound.win_sting(1.0, false)


# A small panel in the style: its frame, a track with a fill, lamps, an arc and a line of text.
class Sample:
	extends Control

	signal clicked

	const INSET: float = 14.0
	const TRACK_HEIGHT: float = 20.0
	const TRACK_FILLED: float = 0.6
	const LAMP_RADIUS: float = 9.0
	const LAMP_GAP: float = 26.0
	const ARC_RADIUS: float = 16.0
	const ARC_WIDTH: float = 9.0
	const ARC_FROM: float = PI
	const ARC_TO: float = TAU
	const TEXT_FONT_SIZE: int = 13
	const ROW_GAP: float = 12.0

	var style: JourneyStyle = JourneyStyle.app_style()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _gui_input(event: InputEvent) -> void:
		var press: InputEventMouseButton = event as InputEventMouseButton
		if press != null and press.pressed and press.button_index == MOUSE_BUTTON_LEFT:
			clicked.emit()
			accept_event()

	func _draw() -> void:
		draw_style_box(StylePanel.stylebox(style), Rect2(Vector2.ZERO, size))
		StylePanel.draw_over_box(self, style)
		var font: Font = StyleFiles.heading_font(style)
		if font == null:
			font = get_theme_font("font", "Label")
		var left: float = INSET
		var top: float = INSET
		draw_string(
			font,
			Vector2(left, top + TEXT_FONT_SIZE),
			"SAMPLE",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			TEXT_FONT_SIZE,
			style.text_colour(style.accent)
		)
		var arc_centre: Vector2 = Vector2(size.x - INSET - ARC_RADIUS, top + ARC_RADIUS + 2.0)
		MiniGameDraw.ring_segment(
			self, arc_centre, ARC_RADIUS, ARC_WIDTH, ARC_FROM, ARC_TO, style.accent, style
		)
		var lamps_x: float = arc_centre.x - ARC_RADIUS - LAMP_GAP
		MiniGameDraw.disc(
			self, Vector2(lamps_x, arc_centre.y - 4.0), LAMP_RADIUS, style.glow, style
		)
		MiniGameDraw.disc(
			self, Vector2(lamps_x - LAMP_GAP, arc_centre.y - 4.0), LAMP_RADIUS, style.accent, style
		)
		var track: Rect2 = Rect2(
			left, size.y - INSET - TRACK_HEIGHT, size.x - 2.0 * INSET, TRACK_HEIGHT
		)
		MiniGameDraw.well(self, track, style)
		var filled: Rect2 = Rect2(
			track.position, Vector2(track.size.x * TRACK_FILLED, track.size.y)
		)
		MiniGameDraw.slab(self, filled, style.accent, style)
		MiniGameDraw.well_edge(self, track, style)
