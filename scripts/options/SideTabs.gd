extends VBoxContainer

# The tabs of a screen, listed down its left side. It answers like a TabBar where Options uses one
# (add_tab, current_tab, tab_changed). ↑ and ↓ move between the tabs and open each one as it is reached;
# → goes into the page beside them. The screen preloads this script.

signal tab_changed(index: int)

const TAB_GAP: int = 6
const TAB_PAD_X: int = 16
const TAB_PAD_Y: int = 12

# The tab that is open. Setting it to another tab opens that one and emits tab_changed.
var current_tab: int = 0:
	set = _open_tab
var _buttons: Array[Button] = []


func _ready() -> void:
	add_theme_constant_override("separation", TAB_GAP)
	UITheme.colour_mode_changed.connect(_on_colour_mode_changed)


func add_tab(title: String) -> void:
	var button: Button = Button.new()
	button.text = title
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.pressed.connect(_open_tab.bind(_buttons.size()))
	button.focus_entered.connect(_open_tab.bind(_buttons.size()))
	add_child(button)
	_buttons.append(button)
	restyle()


# Gives the keyboard to the open tab.
func take_focus() -> void:
	if not _buttons.is_empty():
		_buttons[current_tab].grab_focus()


# The open tab is outlined and filled, the others are plain, so which one is open shows by shape.
func restyle() -> void:
	for index: int in _buttons.size():
		UITheme.style_button_choice(_buttons[index], index == current_tab, TAB_PAD_X, TAB_PAD_Y)
		_buttons[index].alignment = HORIZONTAL_ALIGNMENT_LEFT


func _open_tab(index: int) -> void:
	var asked: int = clampi(index, 0, maxi(0, _buttons.size() - 1))
	if asked == current_tab:
		return
	current_tab = asked
	restyle()
	tab_changed.emit(asked)


func _on_colour_mode_changed(_mode: String) -> void:
	restyle()
