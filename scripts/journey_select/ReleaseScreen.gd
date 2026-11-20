class_name ReleaseScreen
extends ColorRect

## The release screen: every choice of a journey's release on one page, with the preflight the author
## reads before anything is written. It gathers and shows; the catalogue (JourneySelect) writes the files.
## See JourneyReleasePlan for the choices and the preflight, and RENDITIONS_DESIGN.md section 4.3.
##
## The catalogue fills it with open(), then listens:
##   release_confirmed(release, choices)  RELEASE was pressed. `release` is this release's own details
##                                        {label, note, resets_progress, keep_notes, password_record};
##                                        `choices` is what to remember for the next one.
##   password_wanted                      the author wants to set, change or remove the lock password;
##                                        the catalogue asks for it and answers with set_password_record.
##   master_backup_wanted                 EXPORT MASTER BACKUP was pressed.

signal release_confirmed(release: Dictionary, choices: Dictionary)
signal password_wanted
signal master_backup_wanted

# Whether EXPORT MASTER BACKUP is offered: only for a journey made on this computer. A copy installed
# from a package is someone else's journey, and a backup of it restored as "the original" would pass for
# its maker's own. Set before open().
var offers_master_backup: bool = true

const PANEL_WIDTH: int = 680
const MOST_PANEL_HEIGHT: int = 640
const SPACE_AROUND_THE_PANEL: int = 220
# The longest label and "what changed" line an author can give a release; both sit on one line of the
# import preview.
const LABEL_MAX_LENGTH: int = 40
const NOTE_MAX_LENGTH: int = 140

# The groups a split is sold in, as the author sees them, and the asset roles each one covers.
const SOLD_GROUPS: Array = [
	["📜 Scripts (funscript + axis/vibe)", ["funscript", "axis", "vibe"]],
	["🖼 Images (portraits, boss/fork art, backgrounds)", ["image"]],
	["🔊 Audio (music + accents)", ["audio"]],
]
const PAID_INDEX: int = 0
const FREE_INDEX: int = 1

var _journey_name: String = ""
var _folder_abs: String = ""
var _survey: Dictionary = {}
var _revision: int = JourneyRelease.FIRST_REVISION
var _released_before: bool = false
var _has_scene_video: bool = false
var _password_record: Dictionary = {}
var _planned_file_names: PackedStringArray = PackedStringArray()
var _format_the_updates_are_listed_for: String = ""

var _label_field: LineEdit
var _note_field: LineEdit
var _reset_box: CheckBox
var _format_select: OptionButton
var _lock_box: CheckBox
var _always_locked_note: Label
var _password_row: HBoxContainer
var _password_state: Label
var _password_button: Button
var _sold_rows: VBoxContainer
var _sold_selects: Array[OptionButton] = []
var _update_select: OptionButton
var _notes_box: CheckBox
var _preflight_text: Label
var _release_button: Button

# ── Opening ──────────────────────────────────────────────────────────────────


# Fills the screen for one journey.
#   `journey_name`   the journey's name, safe for a file name
#   `folder_abs`     its folder
#   `release_state`  JourneyRelease.state_of's result for it
#   `survey`         JourneyPackager.survey_for_release's result
func open(
	journey_name: String, folder_abs: String, release_state: Dictionary, survey: Dictionary
) -> void:
	_journey_name = journey_name
	_folder_abs = folder_abs
	_survey = survey
	_revision = maxi(int(release_state.get("revision", 0)), JourneyRelease.FIRST_REVISION)
	_released_before = bool(release_state.get("released", false))
	for asset: Variant in survey.get("assets", []):
		if asset is Dictionary and str((asset as Dictionary).get("role", "")) == "scene":
			_has_scene_video = true
	var remembered: Dictionary = JourneyReleasePlan.read_choices(folder_abs)
	_password_record = remembered["Password"]
	# The screen stops the mouse, but the button that opened it would keep the keyboard and could be
	# pressed again from underneath with Enter. So nothing keeps the focus.
	get_viewport().gui_release_focus()
	_build(release_state, remembered)
	_refresh()


# The catalogue's answer to password_wanted: the new password's record, or {} for no password.
func set_password_record(password_record: Dictionary) -> void:
	_password_record = password_record
	_refresh()


# ── Building ─────────────────────────────────────────────────────────────────


func _build(release_state: Dictionary, remembered: Dictionary) -> void:
	color = Color(0, 0, 0, 0.6)
	# With offsets: this node is already in the tree, where the anchors alone would leave it 0 by 0.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var center: CenterContainer = CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel: PanelContainer = PanelContainer.new()
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = UITheme.PANEL_BG
	panel_style.border_color = UITheme.PURPLE_BRIGHT
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(6)
	panel_style.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	panel.add_child(page)

	var header: Label = _text("RELEASE — REVISION %d" % _revision, UITheme.PURPLE_BRIGHT, 18)
	page.add_child(header)

	# The choices scroll when the window is short; the buttons under them always stay in view.
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var room: float = get_viewport_rect().size.y - SPACE_AROUND_THE_PANEL
	scroll.custom_minimum_size = Vector2(PANEL_WIDTH, clampf(room, 240.0, MOST_PANEL_HEIGHT))
	page.add_child(scroll)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(column)

	_build_details(column, release_state)
	column.add_child(HSeparator.new())
	_build_format_and_lock(column, remembered)
	_build_sold_rows(column, remembered)
	_build_update_row(column, remembered)
	_notes_box = CheckBox.new()
	_notes_box.text = "Keep builder notes (canvas comments and group frames) in the files"
	_notes_box.tooltip_text = "Notes you left on the builder's canvas are for you. They are left out of the files players get unless you tick this. Your own journey keeps them either way."
	_notes_box.button_pressed = bool(remembered["KeepNotes"])
	_notes_box.toggled.connect(func(_on: bool) -> void: _refresh())
	column.add_child(_notes_box)

	column.add_child(HSeparator.new())
	_preflight_text = _text("", UITheme.WHITE_SOFT, 13)
	_preflight_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_preflight_text)

	page.add_child(HSeparator.new())
	_build_buttons(page)


func _build_details(column: VBoxContainer, release_state: Dictionary) -> void:
	var info: Label = _text(
		(
			"This revision was released before. Releasing it again writes the same revision."
			if _released_before
			else (
				"Releasing writes this revision's files. Your next save in the builder starts revision %d."
				% (_revision + 1)
			)
		),
		UITheme.WHITE_SOFT,
		13
	)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(info)

	_label_field = LineEdit.new()
	_label_field.placeholder_text = 'Label players see, e.g. "1.2" (optional)'
	_label_field.max_length = LABEL_MAX_LENGTH
	# Releasing a revision again: offer what was typed for it last time.
	_label_field.text = str(release_state.get("label", "")) if _released_before else ""
	column.add_child(_label_field)

	_note_field = LineEdit.new()
	_note_field.placeholder_text = "What changed, in one line (optional)"
	_note_field.max_length = NOTE_MAX_LENGTH
	_note_field.text = str(release_state.get("note", "")) if _released_before else ""
	column.add_child(_note_field)

	_reset_box = CheckBox.new()
	_reset_box.text = "Reset players' saved runs and high scores with this revision"
	_reset_box.tooltip_text = "Leave this off unless scores from the earlier revisions no longer compare. Without it, players keep their high scores, and their saved run when the place it stood at still exists."
	# A reset this revision was already released with cannot be taken back: files that ask for it are
	# out, and the same revision must not say two things.
	var already_released_with_a_reset: bool = (
		_released_before and int(release_state.get("reset_revision", 0)) == _revision
	)
	_reset_box.button_pressed = already_released_with_a_reset
	_reset_box.disabled = already_released_with_a_reset
	if already_released_with_a_reset:
		_reset_box.tooltip_text = "This revision was already released with a reset, so it keeps it."
	column.add_child(_reset_box)


func _build_format_and_lock(column: VBoxContainer, remembered: Dictionary) -> void:
	_format_select = OptionButton.new()
	_format_select.add_item("Self-contained: everything in one file")
	_format_select.set_item_metadata(0, JourneyReleasePlan.FORMAT_FULL)
	if _has_scene_video:
		_format_select.add_item("Split: a paid scripts pack and a free video pack")
		_format_select.set_item_metadata(1, JourneyReleasePlan.FORMAT_SPLIT)
	else:
		_format_select.tooltip_text = "A split needs scene video to give away free. This journey has none."
	var remembered_split: bool = str(remembered["Format"]) == JourneyReleasePlan.FORMAT_SPLIT
	_format_select.selected = 1 if remembered_split and _has_scene_video else 0
	_format_select.item_selected.connect(func(_index: int) -> void: _refresh())
	column.add_child(_row("Format", _format_select))

	_lock_box = CheckBox.new()
	_lock_box.text = "🔒 Lock for editing"
	_lock_box.tooltip_text = "Whoever installs a locked journey can play it, but can't open it in the builder, export it again, or build on it. Its structure is stored sealed. Your own copy stays editable. A locked file needs FHJ 0.9.4 or newer."
	_lock_box.button_pressed = bool(remembered["Lock"])
	_lock_box.toggled.connect(func(_on: bool) -> void: _refresh())
	column.add_child(_lock_box)
	_always_locked_note = _text(
		"🔒 The scripts pack is always locked for editing.", UITheme.WHITE_SOFT, 13
	)
	column.add_child(_always_locked_note)

	_password_row = HBoxContainer.new()
	_password_row.add_theme_constant_override("separation", 10)
	_password_state = _text("", UITheme.WHITE_SOFT, 13)
	_password_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_password_state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_password_row.add_child(_password_state)
	_password_button = Button.new()
	UITheme.style_button(_password_button, UITheme.PURPLE_MID, 14, 8)
	_password_button.pressed.connect(func() -> void: password_wanted.emit())
	_password_row.add_child(_password_button)
	column.add_child(_password_row)


func _build_sold_rows(column: VBoxContainer, remembered: Dictionary) -> void:
	_sold_rows = VBoxContainer.new()
	_sold_rows.add_theme_constant_override("separation", 6)
	var explanation: Label = _text(
		"What do you sell? Video and the cover are always free. Anything set to Paid goes into the scripts pack.",
		UITheme.WHITE_SOFT,
		13
	)
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sold_rows.add_child(explanation)
	for group: Array in SOLD_GROUPS:
		var sold_select: OptionButton = OptionButton.new()
		sold_select.add_item("Paid", PAID_INDEX)
		sold_select.add_item("Free", FREE_INDEX)
		# A group is one choice; its first role stands for it.
		var first_role: String = str((group[1] as Array)[0])
		sold_select.selected = (
			FREE_INDEX
			if str(remembered["PaidRoles"].get(first_role, "paid")) == "free"
			else PAID_INDEX
		)
		sold_select.item_selected.connect(func(_index: int) -> void: _refresh())
		_sold_selects.append(sold_select)
		_sold_rows.add_child(_row(str(group[0]), sold_select))
	column.add_child(_sold_rows)


func _build_update_row(column: VBoxContainer, remembered: Dictionary) -> void:
	_update_select = OptionButton.new()
	_update_select.tooltip_text = "An update file holds only what changed, for players who already have an earlier release. Players on the revision you pick, or any later one, can apply it. New players still need the full files."
	_update_select.item_selected.connect(func(_index: int) -> void: _refresh())
	column.add_child(_row("Update file", _update_select))
	_fill_update_select(int(remembered["UpdateFrom"]))


# Lists the revisions an update can start from in the chosen format, keeping `wanted` selected when it is
# one of them.
func _fill_update_select(wanted: int) -> void:
	_format_the_updates_are_listed_for = _chosen_format()
	_update_select.clear()
	_update_select.add_item("None: write the full files only", 0)
	var pack: String = JourneyReleasePlan.pack_of({"Format": _chosen_format()})
	for released: int in JourneyRelease.revisions_released_as(_folder_abs, pack, _revision):
		var label: String = str(JourneyRelease.read_record(_folder_abs, released).get("Label", ""))
		_update_select.add_item(
			(
				"Also for players on revision %d or later%s"
				% [released, "  ·  " + label if label != "" else ""]
			),
			released
		)
	var index: int = _update_select.get_item_index(wanted)
	_update_select.selected = maxi(index, 0)
	_update_select.disabled = _update_select.item_count == 1


func _build_buttons(page: VBoxContainer) -> void:
	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.add_theme_constant_override("separation", 10)
	var master_button: Button = Button.new()
	# Only the journey's maker has a master to back up (see offers_master_backup).
	master_button.visible = offers_master_backup
	master_button.text = "EXPORT MASTER BACKUP…"
	master_button.tooltip_text = "One unlocked file with everything in the journey's folder, builder notes and release history included, for your own safekeeping. Importing it on another computer gives you your editable journey there. It releases nothing."
	UITheme.style_button(master_button, UITheme.PURPLE_MID, 14, 8)
	master_button.pressed.connect(func() -> void: master_backup_wanted.emit())
	button_row.add_child(master_button)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_row.add_child(spacer)
	var cancel_button: Button = Button.new()
	cancel_button.text = "CANCEL"
	UITheme.style_button(cancel_button, UITheme.PURPLE_MID, 18, 12)
	cancel_button.pressed.connect(queue_free)
	button_row.add_child(cancel_button)
	_release_button = Button.new()
	_release_button.text = "RELEASE ▸"
	UITheme.style_button(_release_button, UITheme.CYAN, 18, 12)
	_release_button.pressed.connect(_on_release_pressed)
	button_row.add_child(_release_button)
	page.add_child(button_row)


func _row(caption: String, control: Control) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var caption_label: Label = _text(caption, UITheme.WHITE_SOFT, 14)
	caption_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption_label)
	row.add_child(control)
	return row


func _text(text: String, text_colour: Color, size: int) -> Label:
	var label: Label = Label.new()
	UITheme.style_label(label, text_colour, size, false)
	label.text = text
	return label


# ── The choices as they stand ────────────────────────────────────────────────


func _chosen_format() -> String:
	return str(_format_select.get_item_metadata(_format_select.selected))


# What the screen shows now, as the choices to remember (JourneyReleasePlan's shape).
func choices() -> Dictionary:
	var paid_roles: Dictionary = {}
	for group_index: int in SOLD_GROUPS.size():
		var sold: String = "free" if _sold_selects[group_index].selected == FREE_INDEX else "paid"
		for role: String in SOLD_GROUPS[group_index][1] as Array:
			paid_roles[role] = sold
	return (
		JourneyReleasePlan
		. normalised(
			{
				"Format": _chosen_format(),
				"Lock": _lock_box.button_pressed,
				"Password": _password_record,
				"PaidRoles": paid_roles,
				"UpdateFrom": _update_select.get_selected_id(),
				"KeepNotes": _notes_box.button_pressed,
			}
		)
	)


# This release's own details, as the packager takes them.
func release_details() -> Dictionary:
	var chosen: Dictionary = choices()
	return {
		"label": _label_field.text,
		"note": _note_field.text,
		"resets_progress": _reset_box.button_pressed,
		"keep_notes": bool(chosen["KeepNotes"]),
		"password_record": chosen["Password"] if JourneyReleasePlan.is_locked(chosen) else {},
	}


# ── Refreshing ───────────────────────────────────────────────────────────────


# Brings every row and the preflight in line with the choices. Run after any change.
func _refresh() -> void:
	var is_split: bool = _chosen_format() == JourneyReleasePlan.FORMAT_SPLIT
	_lock_box.visible = not is_split
	_always_locked_note.visible = is_split
	_sold_rows.visible = is_split
	# The revisions an update can start from differ between the formats, so the list is made again
	# when the format changes, and only then.
	if _chosen_format() != _format_the_updates_are_listed_for:
		_fill_update_select(_update_select.get_selected_id())

	var chosen: Dictionary = choices()
	var locked: bool = JourneyReleasePlan.is_locked(chosen)
	_password_row.visible = locked
	var has_password: bool = not _password_record.is_empty()
	_password_state.text = (
		"A password is set. Anyone who knows it can unlock their copy."
		if has_password
		else "No password: nobody can unlock a copy."
	)
	_password_button.text = "CHANGE PASSWORD…" if has_password else "SET A PASSWORD…"

	var report: Dictionary = _preflight(chosen)
	_planned_file_names = PackedStringArray()
	for written: Dictionary in report.get("files", []):
		_planned_file_names.append(str(written["name"]))
	_preflight_text.text = "\n".join(
		PackedStringArray(
			JourneyReleasePlan.preflight_lines(
				report, chosen, func(bytes: int) -> String: return String.humanize_size(bytes)
			)
		)
	)
	_release_button.disabled = bool(report.get("scene_video_in_paid", false))


func _preflight(chosen: Dictionary) -> Dictionary:
	var pack: String = JourneyReleasePlan.pack_of(chosen)
	var update_from: int = JourneyReleasePlan.update_from(
		chosen, JourneyRelease.revisions_released_as(_folder_abs, pack, _revision)
	)
	var older_listings: Dictionary = {}
	if update_from > 0:
		var kinds: Array = ["scripts", "video"] if pack == "scripts" else ["full"]
		for kind: String in kinds:
			older_listings[kind] = JourneyRelease.listings_between(
				_folder_abs, update_from, _revision - 1, kind
			)
	var report: Dictionary = JourneyReleasePlan.preflight(
		_journey_name, chosen, _survey, _standing(), older_listings
	)
	# An update is locked when a release it updates was, whatever this release's own lock is.
	report["update_locked_by_an_earlier_release"] = (
		update_from > 0
		and not JourneyReleasePlan.is_locked(chosen)
		and bool(
			JourneyRelease.lock_between(_folder_abs, update_from, _revision - 1, pack)["locked"]
		)
	)
	return report


# Where the journey's revisions stand, for the preflight.
func _standing() -> Dictionary:
	var last_released: int = JourneyRelease.latest_released(_folder_abs)
	var last_listing: Array = []
	for package: Variant in JourneyRelease.read_record(_folder_abs, last_released).get(
		"Packages", []
	):
		if package is Dictionary:
			last_listing.append_array((package as Dictionary).get("Files", []))
	return {
		"revision": _revision,
		"released_before": _released_before,
		"last_released": maxi(last_released, 0),
		"last_listing": last_listing,
	}


# The names of the files the release would write as the choices stand, for the catalogue to check the
# chosen folder against.
func planned_file_names() -> PackedStringArray:
	return _planned_file_names


func _on_release_pressed() -> void:
	release_confirmed.emit(release_details(), choices())
