class_name StyleFilesPicker
extends VBoxContainer

# Picks the files a journey's style carries (JourneyStyle): a typeface for headings, a picture behind every panel,
# and the creator's own sounds, slot by slot. Part of the journey's style editor (JourneyStylePicker); a single
# mini-game's style has no files of its own and takes the journey's.
#
# It holds nothing itself: show_files is given the stored style to show, and `changed` reports the files as they
# should now be stored, in the shape JourneyStyle.with_files_of reads.

signal changed(files: Dictionary)

const LABEL_FONT_SIZE: int = 10
const NAME_FONT_SIZE: int = 11
const SLOT_LABEL_WIDTH: float = 86.0
const SMALL_BUTTON_WIDTH: float = 30.0
const NO_FILE: String = "none"
const STRENGTH_STEP: float = 5.0
const LEVEL_STEP: float = 5.0
const LEVEL_BOX_WIDTH: float = 84.0
const FONT_FILTER: String = "*.ttf, *.otf ; Typefaces"
const PICTURE_FILTER: String = "*.png, *.jpg, *.jpeg, *.webp ; Pictures"
const SOUND_FILTER: String = "*.wav, *.ogg, *.mp3 ; Sounds"
const SOUND_TIPS: Dictionary = {
	JourneyStyle.SOUND_CLICK: "A button being pressed.",
	JourneyStyle.SOUND_HOVER: "The pointer moving onto a button.",
	JourneyStyle.SOUND_STORY_LINE: "A storyboard moving to its next line.",
	JourneyStyle.SOUND_CONFIRM: "A choice being confirmed.",
	JourneyStyle.SOUND_BACK: "Going back or closing.",
	JourneyStyle.SOUND_WIN: "A mini-game going well: a win, a jackpot.",
	JourneyStyle.SOUND_LOSE: "A mini-game going badly: a bust, a wrong try.",
	JourneyStyle.SOUND_TICK:
	"A dial or wheel ticking. It still plays at the pitch the game asks for, so a hint carried by pitch survives.",
	JourneyStyle.SOUND_TRANSITION:
	"The screen closing between two nodes, and again, quieter, as it opens. It stands in for the sound the TRANSITION makes, and is heard under a Fade too.",
}

var _files: Dictionary = {}  # what is shown: {font?, picture?, own_sounds?}
var _font_name: Label
var _font_for_story: CheckBox
var _picture_name: Label
var _picture_fit: OptionButton
var _picture_strength: HSlider
var _picture_strength_value: Label
var _picture_options: Control
var _sound_names: Dictionary = {}  # slot -> Label
var _sound_levels: Dictionary = {}  # slot -> SpinBox
# True while show_files is filling the level boxes in, so that showing a level isn't taken for setting one.
var _showing_files: bool = false
var _controls: Array[Control] = []  # everything that is switched off while there is no style to carry files
var _unavailable_hint: Label
var _player: AudioStreamPlayer


func _init() -> void:
	add_theme_constant_override("separation", 4)
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_unavailable_hint = _hint("Pick a style above to give it files of your own.")
	add_child(_unavailable_hint)
	_build_typeface()
	_build_picture()
	_build_sounds()


# Shows the files `stored` (a style as saved) carries. They can only be changed while `available`: a journey on
# the app's own look, or a rendition on its parent's style, stores no style to carry them.
func show_files(stored: Dictionary, available: bool) -> void:
	_files = JourneyStyle.with_files_of({}, JourneyStyle.normalize(stored))
	_unavailable_hint.visible = not available
	for control: Control in _controls:
		if control is BaseButton:
			(control as BaseButton).disabled = not available
		elif control is Slider:
			(control as Slider).editable = available
	_font_name.text = file_label(str(_files.get(JourneyStyle.FONT_KEY, "")))
	_font_for_story.set_pressed_no_signal(_files.has(JourneyStyle.FONT_STORY_KEY))
	# Story text can only take a typeface there is.
	_font_for_story.disabled = not available or not _files.has(JourneyStyle.FONT_KEY)
	var picture: Dictionary = _files.get(JourneyStyle.PICTURE_KEY, {})
	_picture_name.text = file_label(str(picture.get("path", "")))
	_picture_options.visible = not picture.is_empty()
	if not picture.is_empty():
		_picture_fit.selected = maxi(0, JourneyStyle.PICTURE_FITS.find(picture["fit"]))
		_picture_strength.set_value_no_signal(float(picture["strength"]) * 100.0)
		_picture_strength_value.text = "%d%%" % roundi(float(picture["strength"]) * 100.0)
	var own_sounds: Dictionary = _files.get(JourneyStyle.OWN_SOUNDS_KEY, {})
	var levels: Dictionary = _files.get(JourneyStyle.OWN_SOUND_LEVELS_KEY, {})
	_showing_files = true
	for slot: String in JourneyStyle.SOUND_SLOTS:
		(_sound_names[slot] as Label).text = file_label(str(own_sounds.get(slot, "")))
		var level: SpinBox = _sound_levels[slot]
		level.value = float(levels.get(slot, JourneyStyle.DEFAULT_OWN_SOUND_LEVEL))
		# Only a recording has a level.
		level.editable = available and own_sounds.has(slot)
	_showing_files = false


# What a file is called in the list: its name without the folders it is in, or "none".
static func file_label(path: String) -> String:
	return path.get_file() if path != "" else NO_FILE


# ── What a change stores ─────────────────────────────────────────────────────


# `files` with its typeface set to `path`, or taken away for "".
static func with_font(files: Dictionary, path: String) -> Dictionary:
	var out: Dictionary = files.duplicate(true)
	out[JourneyStyle.FONT_KEY] = path
	return JourneyStyle.with_files_of({}, out)


# `files` with its typeface also used for story text, or not. It stays as it was while there is no typeface.
static func with_font_for_story(files: Dictionary, for_story: bool) -> Dictionary:
	var out: Dictionary = files.duplicate(true)
	out[JourneyStyle.FONT_STORY_KEY] = for_story
	return JourneyStyle.with_files_of({}, out)


# `files` with its panel picture set to `path`, keeping how the last one was fitted, or taken away for "".
static func with_picture(files: Dictionary, path: String) -> Dictionary:
	var out: Dictionary = files.duplicate(true)
	var picture: Dictionary = (out.get(JourneyStyle.PICTURE_KEY, {}) as Dictionary).duplicate()
	picture["path"] = path
	out[JourneyStyle.PICTURE_KEY] = picture
	return JourneyStyle.with_files_of({}, out)


# `files` with one thing about how its panel picture is shown changed: its "fit" or its "strength".
static func with_picture_option(files: Dictionary, option: String, value: Variant) -> Dictionary:
	var out: Dictionary = files.duplicate(true)
	if not out.has(JourneyStyle.PICTURE_KEY):
		return out
	out[JourneyStyle.PICTURE_KEY][option] = value
	return JourneyStyle.with_files_of({}, out)


# `files` with the sound for `slot` set to `path`, or taken away for "".
static func with_sound(files: Dictionary, slot: String, path: String) -> Dictionary:
	var out: Dictionary = files.duplicate(true)
	var own_sounds: Dictionary = (
		(out.get(JourneyStyle.OWN_SOUNDS_KEY, {}) as Dictionary).duplicate()
	)
	own_sounds[slot] = path
	out[JourneyStyle.OWN_SOUNDS_KEY] = own_sounds
	return JourneyStyle.with_files_of({}, out)


# `files` with the level of the sound for `slot` set to `percent` of how it was recorded. A slot with no sound
# has no level to set.
static func with_sound_level(files: Dictionary, slot: String, percent: float) -> Dictionary:
	var out: Dictionary = files.duplicate(true)
	var levels: Dictionary = (
		(out.get(JourneyStyle.OWN_SOUND_LEVELS_KEY, {}) as Dictionary).duplicate()
	)
	levels[slot] = percent
	out[JourneyStyle.OWN_SOUND_LEVELS_KEY] = levels
	return JourneyStyle.with_files_of({}, out)


func _report(files: Dictionary) -> void:
	_files = files
	changed.emit(files.duplicate(true))


# ── Building ─────────────────────────────────────────────────────────────────


func _build_typeface() -> void:
	add_child(
		_heading(
			"TYPEFACE",
			(
				"A TTF or OTF file, used for headings: titles, names and buttons. Hints and numbers stay in "
				+ "the app's font, which covers every language and symbol, and so does story text unless "
				+ "you tick the box below."
			)
		)
	)
	var row: HBoxContainer = _row()
	_font_name = _name_label()
	row.add_child(_font_name)
	row.add_child(_button("CHOOSE", _choose_font))
	row.add_child(_small_button("✕", _set_font.bind("")))
	_font_for_story = CheckBox.new()
	_font_for_story.text = "ALSO USE FOR STORY TEXT"
	_font_for_story.tooltip_text = (
		UITheme
		. wrap_tip(
			(
				"Storyboard lines, descriptions on forks, shops, checkpoints and items, and a mini-game's "
				+ "intro, result and character lines. Pick a typeface that is easy to read in long lines. "
				+ "Players can turn this off for themselves."
			)
		)
	)
	_font_for_story.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
	_font_for_story.toggled.connect(_set_font_for_story)
	add_child(_font_for_story)


func _build_picture() -> void:
	add_child(
		_heading(
			"PANEL PICTURE",
			(
				"One still picture behind every panel. STRENGTH is how much of it shows through the surface "
				+ "colour: keep it low so words stay readable."
			)
		)
	)
	var row: HBoxContainer = _row()
	_picture_name = _name_label()
	row.add_child(_picture_name)
	row.add_child(_button("CHOOSE", _choose_picture))
	row.add_child(_small_button("✕", _set_picture.bind("")))

	var options: HBoxContainer = _row()
	_picture_options = options
	_picture_fit = OptionButton.new()
	for fit: String in JourneyStyle.PICTURE_FITS:
		_picture_fit.add_item(str(JourneyStyle.PICTURE_FIT_NAMES[fit]))
	UITheme.style_option_button(_picture_fit)
	_picture_fit.item_selected.connect(_on_fit_selected)
	_controls.append(_picture_fit)
	options.add_child(_picture_fit)
	_picture_strength = HSlider.new()
	_picture_strength.min_value = 0.0
	_picture_strength.max_value = 100.0
	_picture_strength.step = STRENGTH_STEP
	_picture_strength.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picture_strength.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_picture_strength.tooltip_text = "STRENGTH: how much of the picture shows."
	_picture_strength.value_changed.connect(_on_strength_changed)
	_controls.append(_picture_strength)
	options.add_child(_picture_strength)
	_picture_strength_value = _name_label()
	_picture_strength_value.size_flags_horizontal = Control.SIZE_SHRINK_END
	options.add_child(_picture_strength_value)


func _build_sounds() -> void:
	add_child(
		_heading(
			"YOUR OWN SOUNDS",
			(
				"Your recordings in place of the app's sounds, wherever each plays inside the journey. WAV, "
				+ "OGG or MP3, five seconds at most. A slot left empty keeps the app's sound. The number "
				+ "beside a recording is its level: 100% plays it as recorded."
			)
		)
	)
	for slot: String in JourneyStyle.SOUND_SLOTS:
		var row: HBoxContainer = _row()
		var slot_label: Label = Label.new()
		slot_label.text = str(JourneyStyle.SOUND_SLOT_NAMES[slot])
		slot_label.custom_minimum_size = Vector2(SLOT_LABEL_WIDTH, 0.0)
		slot_label.add_theme_color_override("font_color", UITheme.TEXT_HINT)
		slot_label.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
		slot_label.mouse_filter = Control.MOUSE_FILTER_PASS
		slot_label.tooltip_text = UITheme.wrap_tip(str(SOUND_TIPS[slot]))
		row.add_child(slot_label)
		var name_label: Label = _name_label()
		_sound_names[slot] = name_label
		row.add_child(name_label)
		row.add_child(_level_box(slot))
		row.add_child(_small_button("▶", _play_slot.bind(slot)))
		row.add_child(_small_button("…", _choose_sound.bind(slot)))
		row.add_child(_small_button("✕", _set_sound.bind("", slot)))


# The box that sets how loud the recording for `slot` plays.
func _level_box(slot: String) -> SpinBox:
	var level: SpinBox = SpinBox.new()
	level.min_value = 0.0
	level.max_value = float(JourneyStyle.LOUDEST_OWN_SOUND_LEVEL)
	level.step = LEVEL_STEP
	level.value = float(JourneyStyle.DEFAULT_OWN_SOUND_LEVEL)
	level.suffix = "%"
	level.custom_minimum_size = Vector2(LEVEL_BOX_WIDTH, 0.0)
	level.tooltip_text = (
		UITheme
		. wrap_tip(
			"LEVEL: how loud this recording plays. 100% is as recorded, lower is quieter, and 0% is silent."
		)
	)
	UITheme.style_spin_box(level)
	level.value_changed.connect(_set_sound_level.bind(slot))
	_sound_levels[slot] = level
	return level


# ── Choosing and clearing ────────────────────────────────────────────────────
# Each is a method of its own rather than a lambda inside a lambda, which Godot's parser does not take.


func _choose_font() -> void:
	_choose_file("Select a typeface", FONT_FILTER, _set_font)


# Sets the typeface to the file at `path`, or takes it away for "".
func _set_font(path: String) -> void:
	_report(with_font(_files, path))
	_font_for_story.disabled = path == ""
	_font_for_story.set_pressed_no_signal(_files.has(JourneyStyle.FONT_STORY_KEY))


func _set_font_for_story(for_story: bool) -> void:
	_report(with_font_for_story(_files, for_story))


func _choose_picture() -> void:
	_choose_file("Select a picture", PICTURE_FILTER, _set_picture)


# Sets the panel picture to the file at `path`, or takes it away for "".
func _set_picture(path: String) -> void:
	_report(with_picture(_files, path))


func _on_fit_selected(index: int) -> void:
	_report(with_picture_option(_files, "fit", JourneyStyle.PICTURE_FITS[index]))


func _on_strength_changed(percent: float) -> void:
	_picture_strength_value.text = "%d%%" % roundi(percent)
	_report(with_picture_option(_files, "strength", percent / 100.0))


func _choose_sound(slot: String) -> void:
	_choose_file("Select a sound", SOUND_FILTER, _set_sound.bind(slot))


# Sets the sound for `slot` to the file at `path`, or takes it away for "". The path comes first because it is
# what the file dialog hands over; the slot is bound on.
func _set_sound(path: String, slot: String) -> void:
	_report(with_sound(_files, slot, path))


# Sets how loud the recording for `slot` plays. The level comes first because it is what the box hands over;
# the slot is bound on.
func _set_sound_level(percent: float, slot: String) -> void:
	if _showing_files:
		return
	_report(with_sound_level(_files, slot, percent))


# Plays the recording picked for `slot`, as it will sound in the journey: at the level set for it.
func _play_slot(slot: String) -> void:
	var own_sounds: Dictionary = _files.get(JourneyStyle.OWN_SOUNDS_KEY, {})
	var recording: AudioStream = StyleFiles.sound(str(own_sounds.get(slot, "")))
	if recording != null:
		var levels: Dictionary = _files.get(JourneyStyle.OWN_SOUND_LEVELS_KEY, {})
		var level: int = int(levels.get(slot, JourneyStyle.DEFAULT_OWN_SOUND_LEVEL))
		_player.stream = recording
		_player.volume_db = JourneyStyle.own_sound_level_db(level)
		_player.play()


func _choose_file(title: String, filter: String, chosen: Callable) -> void:
	var dialog: FileDialog = FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.title = title
	dialog.add_filter(filter)
	SettingsService.remember_browse_dir(dialog)
	add_child(dialog)
	dialog.file_selected.connect(chosen)
	dialog.visibility_changed.connect(_free_dialog_once_closed.bind(dialog))
	dialog.popup_centered_ratio(0.7)


func _free_dialog_once_closed(dialog: FileDialog) -> void:
	if not dialog.visible:
		dialog.queue_free()


func _row() -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	return row


func _heading(text: String, tip: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_color_override("font_color", UITheme.TEXT_HINT)
	label.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.tooltip_text = UITheme.wrap_tip(tip)
	return label


func _hint(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", UITheme.DARK_TEXT)
	label.add_theme_font_size_override("font_size", NAME_FONT_SIZE)
	return label


# A file's name, cut short with an ellipsis where the row has no room for all of it.
func _name_label() -> Label:
	var label: Label = Label.new()
	label.text = NO_FILE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	label.add_theme_font_size_override("font_size", NAME_FONT_SIZE)
	return label


func _button(text: String, pressed: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	UITheme.style_button_subtle(button, UITheme.PURPLE_MID, 10, 4, 11)
	button.pressed.connect(pressed)
	_controls.append(button)
	return button


func _small_button(text: String, pressed: Callable) -> Button:
	var button: Button = _button(text, pressed)
	button.custom_minimum_size = Vector2(SMALL_BUTTON_WIDTH, 0.0)
	return button
