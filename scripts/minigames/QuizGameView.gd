class_name QuizGameView
extends TurnGameView

# Quiz's play view: a question, a picture where it has one, and its answers on plates. The rules live in QuizGame,
# and the lamps, the meter and the ending in TurnGameView.
#
# Device (approved by the owner, 2026-11-16; MINIGAMES_DESIGN.md → "Quiz"): a slow stroke throughout; with a time
# limit it quickens in steps as the time runs down, which the timer shows too; a right answer nods and a wrong one
# jolts sideways (TurnGameView); an ask does neither.

const GO_KEYS: Array = [KEY_E, KEY_ENTER, KEY_KP_ENTER]
const NUMBER_KEYS: Array = [KEY_1, KEY_2, KEY_3, KEY_4]
const KEYPAD_NUMBER_KEYS: Array = [KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4]
const SELECT_TICK_PITCH: float = 1.3
const NOTED_TICK_PITCH: float = 1.2

# The stroke: slow while there is no hurry, and quicker in steps as a time limit runs down.
const SLOW_HALF_CYCLE_MS: int = 1400
const QUICK_HALF_CYCLE_MS: int = 500
const QUICKEN_STEPS: int = 5

var _board: QuizBoard
var _time_left_ms: float = 0.0
var _time_limit_ms: int = 0
var _quicken_step: int = -1  # the step of quickening the stroke is on, so it is only sent on a change
var _answered: bool = false  # this question has its answer and is waiting out the hold


func _build_stage() -> TurnStage:
	_board = QuizBoard.new()
	return _board


func _hint_text() -> String:
	return "PICK WITH A CLICK, 1–4, OR ↑ ↓ AND E OR ENTER"


func _turn_moment(on_target: bool) -> String:
	return "right" if on_target else "wrong"


func _dead_on_word(_accuracy: float) -> String:
	return _word("correct")


# What the player's answers to asks change in the journey (QuizGame.kept_changes).
func kept_changes() -> Array[Dictionary]:
	var quiz: QuizGame = _game
	return quiz.kept_changes()


# ── One question ─────────────────────────────────────────────────────────────


func _begin_turn() -> void:
	super()
	# A timed question ends on its own clock, so the journey's auto-advance must not count against it as well.
	if _time_limit_ms > 0:
		waiting_changed.emit(false)


func _on_turn_starting() -> void:
	var quiz: QuizGame = _game
	_answered = false
	# A quiz with nothing that can be asked (the builder stops one being saved on a node) goes straight to its end.
	if quiz.is_finished():
		_answered = true
		_begin_ending.call_deferred()
		return
	_board.show_question(quiz.current_question(), quiz.position(), quiz.asked_count())
	_time_limit_ms = quiz.current_time_limit_ms()
	_time_left_ms = float(_time_limit_ms)
	_board.show_time_left(1.0, _time_limit_ms > 0)
	_feedback.text = "%s %d / %d" % [_word("question"), quiz.position() + 1, quiz.asked_count()]
	_quicken_step = -1
	_device.hold(0, 100, SLOW_HALF_CYCLE_MS)


func _play_tick(delta: float) -> void:
	if _answered or _time_limit_ms <= 0:
		return
	_time_left_ms -= delta * 1000.0
	var left: float = clampf(_time_left_ms / _time_limit_ms, 0.0, 1.0)
	_board.show_time_left(left, true)
	_quicken_the_stroke(1.0 - left)
	if _time_left_ms <= 0.0:
		_run_out_of_time()


# The stroke quickens in steps as the time runs down: `gone` is how much of it has, 0–1.
func _quicken_the_stroke(gone: float) -> void:
	var step: int = mini(floori(gone * QUICKEN_STEPS), QUICKEN_STEPS - 1)
	if step == _quicken_step:
		return
	_quicken_step = step
	var quickness: float = float(step) / (QUICKEN_STEPS - 1)
	_device.hold(0, 100, roundi(lerpf(SLOW_HALF_CYCLE_MS, QUICK_HALF_CYCLE_MS, quickness)))


# The player's answer to the question in play.
func _pick(index: int) -> void:
	var quiz: QuizGame = _game
	if not _is_answering() or index < 0 or index >= _board.answer_count():
		return
	var was_ask: bool = quiz.current_is_ask()
	var right_answer: int = quiz.current_right_answer()
	var result: float = quiz.answer(index)
	if result < 0.0:
		return
	_answered = true
	if was_ask:
		_board.show_ask_answered(index)
		_land_ask()
		return
	var shows_right: bool = bool(_definition["knobs"]["show_right_answer"])
	_board.show_answered(index, right_answer, shows_right)
	_land_turn(result, _word("wrong"), result > 0.0)


func _run_out_of_time() -> void:
	var quiz: QuizGame = _game
	var right_answer: int = quiz.current_right_answer()
	if quiz.time_out() < 0.0:
		return
	_answered = true
	_board.show_answered(-1, right_answer, bool(_definition["knobs"]["show_right_answer"]))
	_land_turn(QuizGame.WRONG, _word("times_up"), false)


# An ask has no right or wrong: it is noted, held a moment like any answer, and the quiz moves on. Nothing is
# scored and the device does nothing.
func _land_ask() -> void:
	_state = State.LANDED
	_landed_left = LANDED_HOLD_SECS
	waiting_changed.emit(false)
	_lamps.current = -1
	_lamps.queue_redraw()
	_feedback.text = _word("noted")
	UISound.dial_tick(NOTED_TICK_PITCH)


func _is_answering() -> bool:
	return _state == State.PLAYING and not _answered


# ── Input ────────────────────────────────────────────────────────────────────


# 1–4 pick an answer outright; ↑ ↓ move along them and E or Enter picks the one marked out. Returns whether it
# used the event.
func handle_input(event: InputEvent) -> bool:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return false
	if key.keycode in GO_KEYS:
		if _state == State.ENDING:
			_skip_ending()
		else:
			_pick(_board.selected)
		return true
	if not _is_answering():
		return false
	var number: int = maxi(NUMBER_KEYS.find(key.keycode), KEYPAD_NUMBER_KEYS.find(key.keycode))
	if number >= 0:
		_pick(number)
		return true
	if key.keycode in [KEY_UP, KEY_DOWN]:
		_move_selection(-1 if key.keycode == KEY_UP else 1)
		return true
	return false


# A click on an answer picks it, and the pointer over an answer marks it out.
func handle_pointer(event: InputEvent) -> void:
	var mouse: InputEventMouse = event as InputEventMouse
	if mouse == null:
		return
	var over: int = _board.answer_at(mouse.global_position)
	if event is InputEventMouseMotion:
		if _is_answering() and over >= 0:
			_board.select(over)
		return
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if _state == State.ENDING:
		_skip_ending()
	else:
		_pick(over)


func _move_selection(by: int) -> void:
	var moved_to: int = clampi(_board.selected + by, 0, _board.answer_count() - 1)
	if moved_to != _board.selected:
		_board.select(moved_to)
		UISound.dial_tick(SELECT_TICK_PITCH)


# The board: the question, its picture, the time left and the answers, one above another. Each answer carries its
# number, and once answered a tick or a cross, so right and wrong never rest on colour alone.
class QuizBoard:
	extends TurnStage

	const WIDTH: float = 560.0
	const PICTURE_HEIGHT: float = 150.0
	const QUESTION_HEIGHT: float = 64.0
	const QUESTION_FONT_SIZE: int = 18
	const ANSWER_HEIGHT: float = 40.0
	const ANSWER_FONT_SIZE: int = 15
	const TIMER_HEIGHT: float = 6.0
	const GAP: int = 8
	const PLATE_PAD_X: int = 14
	const SELECTED_BORDER: int = 2
	const RIGHT_MARK: String = "✓"
	const WRONG_MARK: String = "✕"

	var selected: int = 0

	var _column: VBoxContainer
	var _picture: JourneyImage
	var _question: Label
	var _timer: ProgressBar
	var _plates: Array[PanelContainer] = []
	var _answer_labels: Array[Label] = []
	var _answer_texts: Array[String] = []
	var _answered: bool = false

	func _init() -> void:
		super()
		_column = VBoxContainer.new()
		_column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_column.add_theme_constant_override("separation", GAP)
		_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_column)

	func _get_minimum_size() -> Vector2:
		return Vector2(WIDTH, _column.get_combined_minimum_size().y)

	# The ripple of a right answer comes from the answer picked.
	func impact_point() -> Vector2:
		if selected >= 0 and selected < _plates.size():
			var plate: PanelContainer = _plates[selected]
			return plate.position + plate.size / 2.0
		return size / 2.0

	func _draw() -> void:
		_draw_ripple()

	func answer_count() -> int:
		return _plates.size()

	# The answer under `global_point`, or -1.
	func answer_at(global_point: Vector2) -> int:
		for index: int in _plates.size():
			if _plates[index].get_global_rect().has_point(global_point):
				return index
		return -1

	func select(index: int) -> void:
		selected = index
		_restyle_plates(-1, -1)

	# Lays out `question` ({text, picture, answers}), which is number `position` (from 0) of `count`.
	func show_question(question: Dictionary, _position: int, _count: int) -> void:
		for child: Node in _column.get_children():
			_column.remove_child(child)
			child.queue_free()
		_plates.clear()
		_answer_labels.clear()
		_answer_texts.clear()
		_answered = false
		selected = 0
		_add_picture(str(question.get("picture", "")))
		_question = Label.new()
		_question.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		_question.text = str(question.get("text", ""))
		_question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_question.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_question.custom_minimum_size = Vector2(WIDTH, QUESTION_HEIGHT)
		style.style_label(_question, style.text, UITheme.story_font_size(QUESTION_FONT_SIZE))
		StyleFiles.give_story_font(_question, style)
		_column.add_child(_question)
		_add_timer()
		for answer: Dictionary in question.get("answers", []):
			_add_answer(str(answer.get("text", "")))
		_restyle_plates(-1, -1)
		update_minimum_size()

	func _add_picture(path: String) -> void:
		if path == "":
			return
		_picture = JourneyImage.new()
		_picture.custom_minimum_size = Vector2(WIDTH, PICTURE_HEIGHT)
		_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_column.add_child(_picture)
		var shown: bool = _picture.show_path(
			path, TextureRect.EXPAND_IGNORE_SIZE, TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		)
		# A picture that can't be read leaves no hole: the question still stands without it.
		if not shown:
			_column.remove_child(_picture)
			_picture.queue_free()

	func _add_timer() -> void:
		_timer = ProgressBar.new()
		_timer.show_percentage = false
		_timer.min_value = 0.0
		_timer.max_value = 1.0
		_timer.value = 1.0
		_timer.custom_minimum_size = Vector2(WIDTH, TIMER_HEIGHT)
		_timer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_timer.add_theme_stylebox_override("background", HudStyle.progress_track_box(style))
		_timer.add_theme_stylebox_override("fill", HudStyle.progress_fill_box(style))
		_column.add_child(_timer)

	func _add_answer(text: String) -> void:
		var plate: PanelContainer = PanelContainer.new()
		plate.custom_minimum_size = Vector2(WIDTH, ANSWER_HEIGHT)
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var label: Label = Label.new()
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		style.style_label(label, style.text, UITheme.story_font_size(ANSWER_FONT_SIZE))
		StyleFiles.give_story_font(label, style)
		plate.add_child(label)
		_column.add_child(plate)
		_plates.append(plate)
		_answer_labels.append(label)
		_answer_texts.append(text)

	# How much of the time is left, 0–1. With no limit the bar is there but empty of meaning, so it is hidden
	# without giving up its room: the answers don't jump when a timed question follows an ask.
	func show_time_left(left: float, timed: bool) -> void:
		_timer.value = left
		_timer.modulate.a = 1.0 if timed else 0.0

	# A scored question has its answer: `picked` (-1 if the time ran out), and `right_answer`, which is marked
	# when `shows_right`.
	func show_answered(picked: int, right_answer: int, shows_right: bool) -> void:
		_answered = true
		if picked >= 0:
			selected = picked
		_restyle_plates(picked, right_answer if shows_right or picked == right_answer else -1)

	# An ask has its answer: it is marked out, with no tick or cross.
	func show_ask_answered(picked: int) -> void:
		_answered = true
		selected = picked
		_restyle_plates(-1, -1)

	# Draws every plate for where the question stands. `picked` and `right_answer` are -1 until it is answered.
	func _restyle_plates(picked: int, right_answer: int) -> void:
		for index: int in _plates.size():
			var is_right: bool = index == right_answer
			var is_wrong_pick: bool = index == picked and index != right_answer and picked >= 0
			var edge: Color = style.edge
			var mark: String = "%d" % (index + 1)
			if is_right:
				edge = style.mark_colour(UITheme.SUCCESS)
				mark = RIGHT_MARK
			elif is_wrong_pick:
				edge = style.mark_colour(UITheme.DANGER)
				mark = WRONG_MARK
			elif index == selected:
				edge = accent
			var box: StyleBoxFlat = StylePanel.button_box(edge, style.surface_deep, style)
			var marked_out: bool = index == selected or is_right or is_wrong_pick
			box.set_border_width_all(SELECTED_BORDER if marked_out else 1)
			box.content_margin_left = PLATE_PAD_X
			box.content_margin_right = PLATE_PAD_X
			_plates[index].add_theme_stylebox_override("panel", box)
			_answer_labels[index].text = "%s    %s" % [mark, _answer_texts[index]]
			var quiet: bool = _answered and not marked_out
			_answer_labels[index].modulate.a = 0.55 if quiet else 1.0
