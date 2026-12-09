class_name SeriesTabs
extends HFlowContainer

## The detail page's row of tabs for a series (a journey and its sequels, JourneySeries): one tab per
## part, all in view at once, wrapping onto a second row when they don't fit. The selected tab is held
## down, which the page's button style fills in. See SERIES_DESIGN.md section 2.5.
##
## Pure presentation. The owner hands over the parts and listens for `selected_changed`; what a selection
## MEANS (the page shows that part) stays in JourneySelect, and so does how a tab is dressed (`dress_tab`),
## since the page's buttons follow the style of the journey shown.
##
## Part: {label: String, tooltip: String}.

## Fired when another tab becomes the selected one, by a click, the keys or select().
signal selected_changed(index: int)

# A tab is as wide as its words up to this; a longer title is cut with an ellipsis (its tooltip has it whole).
const MOST_TAB_WIDTH: float = 260.0

# Whether ← / → may step the tabs now (the owner says no while a dialog is open over the page).
var may_take_keys: Callable = Callable()
# Dresses one tab: dress_tab.call(button: Button, is_selected: bool). Called for every tab whenever the
# parts or the selection change, and by restyle().
var dress_tab: Callable = Callable()

var _tabs: Array[Button] = []
var _labels: Array[String] = []
var _selected: int = 0


func _ready() -> void:
	add_theme_constant_override("h_separation", 6)
	add_theme_constant_override("v_separation", 6)


## Replaces the tabs. `selected` is shown as the selected one; nothing is emitted.
func set_parts(parts: Array, selected: int = 0) -> void:
	for tab: Button in _tabs:
		remove_child(tab)  # at once: queue_free alone leaves the old tabs in the row until the frame ends
		tab.queue_free()
	_tabs.clear()
	_labels.clear()
	for index: int in parts.size():
		var part: Dictionary = parts[index]
		var tab: Button = Button.new()
		tab.toggle_mode = true
		tab.focus_mode = Control.FOCUS_NONE  # ← / → step the tabs; a focused tab would take them first
		tab.tooltip_text = str(part.get("tooltip", ""))
		tab.pressed.connect(select.bind(index))
		add_child(tab)
		_tabs.append(tab)
		_labels.append(str(part.get("label", "")))
	_selected = clampi(selected, 0, maxi(0, _tabs.size() - 1))
	restyle()


func selected_index() -> int:
	return _selected


## Selects the tab `index`. Emits `selected_changed` only when it is another tab than before.
func select(index: int) -> void:
	var target: int = clampi(index, 0, maxi(0, _tabs.size() - 1))
	var changed: bool = target != _selected
	_selected = target
	restyle()  # also after a click on the selected tab, which the click itself has just let up
	if changed:
		selected_changed.emit(_selected)


## Dresses every tab again: the owner calls it when the page's style changes.
func restyle() -> void:
	for index: int in _tabs.size():
		var tab: Button = _tabs[index]
		var is_selected: bool = index == _selected
		tab.set_pressed_no_signal(is_selected)
		tab.text = _labels[index]  # a style may have changed its letters (upper case) last time
		if dress_tab.is_valid():
			dress_tab.call(tab, is_selected)
		# A held-down button under the pointer has a look of its own; without these the selected tab
		# fell back to the default theme's words there.
		tab.add_theme_stylebox_override("hover_pressed", tab.get_theme_stylebox("pressed"))
		tab.add_theme_color_override(
			"font_hover_pressed_color", tab.get_theme_color("font_pressed_color")
		)
		_fit(tab)


# As wide as its words, up to MOST_TAB_WIDTH; past that the words are cut with an ellipsis.
#
# The ellipsis is switched on only for a tab that is cut. A Button that trims its words stops counting
# them in its least width, so with it on from the start every tab shrank to its padding and showed none.
func _fit(tab: Button) -> void:
	tab.clip_text = false
	tab.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	tab.custom_minimum_size = Vector2.ZERO
	if tab.get_combined_minimum_size().x > MOST_TAB_WIDTH:
		tab.clip_text = true
		tab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tab.custom_minimum_size = Vector2(MOST_TAB_WIDTH, 0.0)


# Left / Right step the tabs while the page is open. Only when visible: hidden means the page is closed
# (or shows a journey with no sequels), and the keys belong to the catalogue. Taken before the focused
# control sees them: a page button that kept the focus after a click would otherwise use the arrows to
# move the focus along its row. A text field keeps them, to move its caret.
func _input(event: InputEvent) -> void:
	if (
		not is_visible_in_tree()
		or not (event is InputEventKey)
		or not (event as InputEventKey).pressed
		or (event as InputEventKey).echo
		or (may_take_keys.is_valid() and not bool(may_take_keys.call()))
	):
		return
	var keycode: Key = (event as InputEventKey).keycode
	if keycode != KEY_LEFT and keycode != KEY_RIGHT:
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit:
		return
	select(_selected + (1 if keycode == KEY_RIGHT else -1))
	get_viewport().set_input_as_handled()
