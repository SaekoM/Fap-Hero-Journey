class_name MiniGameImageList
extends VBoxContainer

# The pictures a mini-game's creator gives it: a short list, each with a thumbnail and a way to remove it, and two
# ways to add one. UPLOAD picks a file; FROM THE JOURNEY offers the stills the journey already has (its cover, cast
# portraits and settings' backdrops), which store the same file rather than a copy.
#
# It edits the list it is given in place and reports each change.

signal changed

const THUMBNAIL_SIZE: Vector2 = Vector2(40.0, 40.0)
const HINT_FONT_SIZE: int = 12
const FILE_FILTER: String = "*.png,*.jpg,*.jpeg,*.webp,*.gif ; Image Files"

var _paths: Array = []
var _most: int = 1
# () -> [{label, path}]: the journey's own stills, read each time the menu opens so it is never stale.
var _journey_images: Callable = Callable()
var _slot_names: Callable = Callable()  # (index) -> String: what each picture is for
var _rows: VBoxContainer
var _upload: Button
var _from_journey: MenuButton
var _status: Label


# `paths` is the game's own list. `slot_name` says what picture number `index` is for, shown beside it.
func setup(paths: Array, most: int, journey_images: Callable, slot_name: Callable) -> void:
	_paths = paths
	_most = most
	_journey_images = journey_images
	_slot_names = slot_name
	add_theme_constant_override("separation", 6)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	add_child(_rows)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	add_child(buttons)
	_upload = Button.new()
	_upload.text = "＋ UPLOAD"
	_upload.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(_upload, UITheme.PURPLE_BRIGHT)
	_upload.pressed.connect(_open_file_dialog)
	buttons.add_child(_upload)
	_from_journey = MenuButton.new()
	_from_journey.text = "＋ FROM THE JOURNEY"
	_from_journey.flat = false
	_from_journey.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(_from_journey, UITheme.PURPLE_MID)
	_from_journey.about_to_popup.connect(_fill_journey_menu)
	_from_journey.get_popup().index_pressed.connect(_on_journey_image_chosen)
	buttons.add_child(_from_journey)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(_status, UITheme.TEXT_HINT, HINT_FONT_SIZE)
	add_child(_status)
	_show_pictures()


# ── The list ─────────────────────────────────────────────────────────────────


func _show_pictures() -> void:
	for child: Node in _rows.get_children():
		child.queue_free()
	for index: int in _paths.size():
		_rows.add_child(_make_row(index))
	var is_full: bool = _paths.size() >= _most
	_upload.disabled = is_full
	_from_journey.disabled = is_full
	_status.text = "%d of %d." % [_paths.size(), _most] if _most > 1 else ""


func _make_row(index: int) -> Control:
	var path: String = str(_paths[index])
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var thumbnail: TextureRect = TextureRect.new()
	thumbnail.custom_minimum_size = THUMBNAIL_SIZE
	thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumbnail.clip_contents = true
	var image: Image = JourneyData.load_image_smart(path)
	if image != null:
		thumbnail.texture = ImageTexture.create_from_image(image)
	row.add_child(thumbnail)
	var name_label: Label = Label.new()
	name_label.text = "%s  %s" % [str(_slot_names.call(index)), path.get_file()]
	name_label.clip_text = true
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.tooltip_text = path
	# A Label ignores the mouse by default, so a tooltip on one would never be seen.
	name_label.mouse_filter = Control.MOUSE_FILTER_PASS
	UITheme.style_label(name_label, UITheme.WHITE_SOFT, HINT_FONT_SIZE)
	row.add_child(name_label)
	var remove: Button = Button.new()
	remove.text = "✕"
	remove.tooltip_text = "Remove this picture."
	UITheme.style_button(remove, UITheme.DANGER)
	remove.pressed.connect(_remove.bind(index))
	row.add_child(remove)
	return row


# Adds `path` unless the list is full or already holds it. Returns whether it was added.
func add_picture(path: String) -> bool:
	if path == "" or _paths.size() >= _most or path in _paths:
		return false
	_paths.append(path)
	_show_pictures()
	changed.emit()
	return true


func _remove(index: int) -> void:
	_paths.remove_at(index)
	_show_pictures()
	changed.emit()


# ── Adding ───────────────────────────────────────────────────────────────────


func _open_file_dialog() -> void:
	var dialog: FileDialog = FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.title = "Select pictures"
	dialog.add_filter(FILE_FILTER)
	SettingsService.remember_browse_dir(dialog)
	add_child(dialog)
	dialog.file_selected.connect(func(path: String) -> void: add_picture(path))
	dialog.files_selected.connect(
		func(paths: PackedStringArray) -> void:
			for path: String in paths:
				add_picture(path)
	)
	dialog.visibility_changed.connect(
		func() -> void:
			if not dialog.visible:
				dialog.queue_free()
	)
	dialog.popup_centered()


func _fill_journey_menu() -> void:
	var menu: PopupMenu = _from_journey.get_popup()
	menu.clear()
	var images: Array = _journey_images.call() if _journey_images.is_valid() else []
	for image: Dictionary in images:
		menu.add_item(str(image["label"]))
		menu.set_item_metadata(menu.item_count - 1, str(image["path"]))
	if images.is_empty():
		menu.add_item("This journey has no still pictures yet")
		menu.set_item_disabled(0, true)


func _on_journey_image_chosen(index: int) -> void:
	var chosen: Variant = _from_journey.get_popup().get_item_metadata(index)
	if chosen is String:
		add_picture(chosen)
