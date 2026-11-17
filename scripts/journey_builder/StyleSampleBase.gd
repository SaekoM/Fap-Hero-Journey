class_name StyleSampleBase
extends Control

# What the style editor's built-up previews share (the round's display, the map, the end screen): each is a small
# picture of one screen, rebuilt from real controls whenever the style shown changes. A preview extends this and
# builds its picture in _build.
#
# These three are drawn through the same rules as the styled screens (HudStyle, MapStyle, EndScreenStyle). For a
# journey with no look of its own they are drawn in the app's own palette by those same rules, which is close to
# the app's screens but not a copy of them.

var _stored: Dictionary = {}
var _style: MiniGameStyle = MiniGameStyle.app_style()
var _content: Control = null


func _init() -> void:
	clip_contents = true


# Shows `stored`, a journey's style as it is saved: {} is the app's own.
func show_style(stored: Dictionary) -> void:
	_stored = MiniGameStyle.normalize(stored)
	_style = JourneyStyle.for_screen(_stored)
	if _content != null:
		_content.queue_free()
	_content = Control.new()
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)
	_build(_content)
	queue_redraw()


func is_styled() -> bool:
	return JourneyStyle.brings_a_look(_stored)


# Builds the picture into `root`, which fills the preview. For the preview that extends this to write.
func _build(_root: Control) -> void:
	pass


# A label in `colour`. A `heading` takes the style's typeface, where it has one.
func _label(text: String, colour: Color, font_size: int, heading: bool = false) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if heading:
		StyleFiles.give_heading_font(label, _style)
	return label


# A button that is only there to be looked at: it is not to be pressed or heard.
func _picture_of_a_button(text: String) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UISound.mute_button(button)
	return button


# A panel drawn with `box`, with the style's picture and frame over it.
func _panel(box: StyleBoxFlat) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MiniGamePanel.dress(panel, box, _style)
	return panel
