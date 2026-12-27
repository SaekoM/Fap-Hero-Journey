class_name QuizQuestionList
extends VBoxContainer

# The questions of a Quiz, for its creator to write: each with its kind (scored or ask), its words, an optional
# picture and two to four answers. A scored question marks one answer right; an ask's answers each say what
# picking them changes (flags and counters). QuizGame holds the rules; this edits the list in the game's knobs in
# place and reports each change.

signal changed

const HINT_FONT_SIZE: int = 12
const ROW_BUTTON_SIZE: float = 30.0
const BLOCK_PAD: int = 8
const KIND_LABELS: Array[String] = ["Scored — has a right answer", "Ask — no right answer"]

var _knobs: Dictionary = {}
var _panel: BuilderSidePanel  # for the flag and counter fields every other change in the builder uses
var _journey_images: Callable = Callable()
var _blocks: VBoxContainer
var _add_question_button: Button
var _problem_labels: Array[Label] = []
# Each question's picture as the one-picture list MiniGameImageList edits, in the questions' order.
var _picture_lists: Array[Array] = []


func setup(knobs: Dictionary, panel: BuilderSidePanel, journey_images: Callable) -> void:
	_knobs = knobs
	_panel = panel
	_journey_images = journey_images
	add_theme_constant_override("separation", 8)
	_blocks = VBoxContainer.new()
	_blocks.add_theme_constant_override("separation", 10)
	add_child(_blocks)
	_add_question_button = Button.new()
	_add_question_button.text = "＋ ADD QUESTION"
	UITheme.style_button(_add_question_button, UITheme.PURPLE_BRIGHT)
	_add_question_button.pressed.connect(_add_question)
	add_child(_add_question_button)
	_show_questions()


func _questions() -> Array:
	return _knobs["questions"]


# ── The list ─────────────────────────────────────────────────────────────────


func _show_questions() -> void:
	for child: Node in _blocks.get_children():
		_blocks.remove_child(child)
		child.queue_free()
	_problem_labels.clear()
	_picture_lists.clear()
	for index: int in _questions().size():
		_blocks.add_child(_make_block(index))
	_add_question_button.disabled = _questions().size() >= QuizGame.MOST_QUESTIONS
	_refresh_problems()


func _make_block(index: int) -> Control:
	var question: Dictionary = _questions()[index]
	var frame: PanelContainer = PanelContainer.new()
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = UITheme.CARD_BG
	box.border_color = UITheme.PURPLE_MID
	box.set_border_width_all(1)
	box.set_corner_radius_all(UITheme.CORNER_RADIUS)
	box.set_content_margin_all(BLOCK_PAD)
	frame.add_theme_stylebox_override("panel", box)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	frame.add_child(column)

	column.add_child(_make_header(index))
	var problem: Label = Label.new()
	problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label(problem, UITheme.STATUS_WARNING, HINT_FONT_SIZE)
	column.add_child(problem)
	_problem_labels.append(problem)

	var kind: OptionButton = OptionButton.new()
	for label: String in KIND_LABELS:
		kind.add_item(label)
	kind.selected = maxi(0, QuizGame.QUESTION_KINDS.find(str(question["kind"])))
	UITheme.style_option_button(kind)
	kind.item_selected.connect(_on_kind_selected.bind(question))
	column.add_child(kind)

	var text: LineEdit = LineEdit.new()
	text.placeholder_text = "The question"
	text.max_length = QuizGame.QUESTION_CHARS
	text.text = str(question["text"])
	UITheme.style_line_edit(text)
	text.text_changed.connect(_on_question_text_changed.bind(question))
	column.add_child(text)

	column.add_child(_make_picture_field(question))
	for answer_index: int in (question["answers"] as Array).size():
		column.add_child(_make_answer(question, answer_index))
	column.add_child(_make_answer_options(question))
	return frame


func _make_header(index: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var title: Label = Label.new()
	title.text = "QUESTION %d" % (index + 1)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_label(title, UITheme.WHITE_SOFT, 13, true)
	row.add_child(title)
	var up: Button = _row_button("↑", "Ask it earlier.", UITheme.PURPLE_MID)
	up.disabled = index == 0
	up.pressed.connect(_move.bind(index, -1))
	row.add_child(up)
	var down: Button = _row_button("↓", "Ask it later.", UITheme.PURPLE_MID)
	down.disabled = index >= _questions().size() - 1
	down.pressed.connect(_move.bind(index, 1))
	row.add_child(down)
	var remove: Button = _row_button("✕", "Remove this question.", UITheme.DANGER)
	remove.pressed.connect(_remove.bind(index))
	row.add_child(remove)
	return row


# The question's picture, optional: shown above its words.
func _make_picture_field(question: Dictionary) -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.add_child(
		_panel._side_field_label(
			"PICTURE", "Optional. Shown above the question, for one that asks about it."
		)
	)
	var pictures: Array = []
	if str(question["picture"]) != "":
		pictures.append(str(question["picture"]))
	_picture_lists.append(pictures)
	var list: MiniGameImageList = MiniGameImageList.new()
	column.add_child(list)
	list.setup(pictures, 1, _journey_images, _no_slot_name)
	list.changed.connect(_on_picture_changed.bind(question, pictures))
	return column


func _no_slot_name(_index: int) -> String:
	return ""


func _make_answer(question: Dictionary, answer_index: int) -> Control:
	var answer: Dictionary = question["answers"][answer_index]
	var is_ask: bool = str(question["kind"]) == QuizGame.QUESTION_ASK
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	column.add_child(row)
	var text: LineEdit = LineEdit.new()
	text.placeholder_text = "Answer %d" % (answer_index + 1)
	text.max_length = QuizGame.ANSWER_CHARS
	text.text = str(answer["text"])
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_line_edit(text)
	text.text_changed.connect(_on_answer_text_changed.bind(answer))
	row.add_child(text)
	if not is_ask:
		var right: CheckBox = CheckBox.new()
		right.text = "RIGHT"
		right.tooltip_text = "The right answer. A scored question has exactly one."
		right.button_pressed = bool(answer["right"])
		right.toggled.connect(_on_right_toggled.bind(question, answer_index))
		row.add_child(right)
	var remove: Button = _row_button("✕", "Remove this answer.", UITheme.DANGER)
	remove.disabled = (question["answers"] as Array).size() <= QuizGame.FEWEST_ANSWERS
	remove.pressed.connect(_remove_answer.bind(question, answer_index))
	row.add_child(remove)
	if is_ask:
		# What picking this answer changes, with the same fields every other change in the builder uses.
		column.add_child(_panel._make_set_flags_field(answer["changes"]))
		column.add_child(_panel._make_set_counters_field(answer["changes"]))
	return column


func _make_answer_options(question: Dictionary) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var add: Button = Button.new()
	add.text = "＋ ADD ANSWER"
	UITheme.style_button_subtle(add, UITheme.PURPLE_MID, 10, 4, 11)
	add.disabled = (question["answers"] as Array).size() >= QuizGame.MOST_ANSWERS
	add.pressed.connect(_add_answer.bind(question))
	row.add_child(add)
	var shuffle: CheckBox = CheckBox.new()
	shuffle.text = "SHUFFLE THE ANSWERS"
	shuffle.tooltip_text = (
		UITheme
		. wrap_tip(
			"On: the answers are laid out in a different order each play. Turn it off for answers that must stay in order, like a scale from least to most."
		)
	)
	shuffle.button_pressed = bool(question["shuffle_answers"])
	shuffle.toggled.connect(_on_shuffle_toggled.bind(question))
	row.add_child(shuffle)
	return row


func _row_button(text: String, tip: String, colour: Color) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.tooltip_text = tip
	button.custom_minimum_size = Vector2(ROW_BUTTON_SIZE, ROW_BUTTON_SIZE)
	UITheme.style_button_subtle(button, colour, 6, 2, 12)
	return button


# What stops each question from being asked, shown above it.
func _refresh_problems() -> void:
	for index: int in mini(_problem_labels.size(), _questions().size()):
		var problem: String = QuizGame.problem_with(_questions()[index])
		_problem_labels[index].text = problem
		_problem_labels[index].visible = problem != ""


# ── Changes ──────────────────────────────────────────────────────────────────


func _report() -> void:
	_refresh_problems()
	changed.emit()


func _add_question() -> void:
	if _questions().size() >= QuizGame.MOST_QUESTIONS:
		return
	_questions().append(QuizGame.new_question())
	_show_questions()
	changed.emit()


func _remove(index: int) -> void:
	_questions().remove_at(index)
	_show_questions()
	changed.emit()


func _move(index: int, by: int) -> void:
	var moved_to: int = index + by
	if moved_to < 0 or moved_to >= _questions().size():
		return
	var question: Dictionary = _questions()[index]
	_questions().remove_at(index)
	_questions().insert(moved_to, question)
	_show_questions()
	changed.emit()


# A scored question's answers have a right one and change nothing; an ask's are the other way about. Changing the
# kind keeps the words, so the fields are rebuilt for it.
func _on_kind_selected(kind_index: int, question: Dictionary) -> void:
	question["kind"] = QuizGame.QUESTION_KINDS[kind_index]
	_show_questions()
	changed.emit()


func _on_question_text_changed(text: String, question: Dictionary) -> void:
	question["text"] = text
	_report()


func _on_answer_text_changed(text: String, answer: Dictionary) -> void:
	answer["text"] = text
	_report()


# One right answer at most: ticking one unticks the others, which the rebuilt rows then show.
func _on_right_toggled(is_right: bool, question: Dictionary, answer_index: int) -> void:
	var answers: Array = question["answers"]
	for index: int in answers.size():
		answers[index]["right"] = is_right and index == answer_index
	_show_questions()
	changed.emit()


func _on_shuffle_toggled(shuffles: bool, question: Dictionary) -> void:
	question["shuffle_answers"] = shuffles
	changed.emit()


func _add_answer(question: Dictionary) -> void:
	var answers: Array = question["answers"]
	if answers.size() >= QuizGame.MOST_ANSWERS:
		return
	answers.append(QuizGame.normalize_answer({}))
	_show_questions()
	changed.emit()


func _remove_answer(question: Dictionary, answer_index: int) -> void:
	var answers: Array = question["answers"]
	if answers.size() <= QuizGame.FEWEST_ANSWERS:
		return
	answers.remove_at(answer_index)
	_show_questions()
	changed.emit()


func _on_picture_changed(question: Dictionary, pictures: Array) -> void:
	question["picture"] = str(pictures[0]) if not pictures.is_empty() else ""
	changed.emit()
