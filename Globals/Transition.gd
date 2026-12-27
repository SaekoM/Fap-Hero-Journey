extends CanvasLayer

# ---------------------------------------------------------------------------
# Transition.gd  –  Global scene-change handler with fade + spinner.
# Register as autoload named "Transition" in Project Settings → Autoloads.
# Usage: Transition.change_scene("res://scenes/foo/Foo.tscn")
# ---------------------------------------------------------------------------

const COLOR_OVERLAY: Color = Color(0.0, 0.0, 0.0, 0.0)
const COLOR_BLACK: Color = Color(0.0, 0.0, 0.0, 1.0)
const COLOR_SPINNER: Color = Color(0.698, 0.118, 1.0, 1.0)
const COLOR_SPINNER2: Color = Color(0.408, 0.063, 0.627, 0.4)

const FADE_DURATION: float = 0.35
const SPINNER_R: float = 22.0
const SPINNER_W: float = 4.0

var _overlay: ColorRect
var _spinner: _SpinnerNode
var _busy: bool = false


class _SpinnerNode:
	extends Control
	var _angle: float = 0.0

	func _ready() -> void:
		var diameter: float = (SPINNER_R + SPINNER_W) * 2.0
		custom_minimum_size = Vector2(diameter, diameter)
		size = custom_minimum_size

	func _process(delta: float) -> void:
		_angle += delta * 2.8
		queue_redraw()

	func _draw() -> void:
		var center: Vector2 = size * 0.5
		var radius: float = SPINNER_R
		var stroke_width: float = SPINNER_W
		draw_arc(center, radius, _angle, _angle + TAU * 0.72, 48, COLOR_SPINNER, stroke_width, true)
		draw_arc(
			center,
			radius,
			_angle + TAU * 0.72,
			_angle + TAU,
			24,
			COLOR_SPINNER2,
			stroke_width,
			true
		)


func _ready() -> void:
	layer = 128

	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_overlay = ColorRect.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.color = COLOR_OVERLAY
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.visible = false
	root.add_child(_overlay)

	_spinner = _SpinnerNode.new()
	_spinner.anchor_left = 0.5
	_spinner.anchor_right = 0.5
	_spinner.anchor_top = 0.5
	_spinner.anchor_bottom = 0.5
	_spinner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_spinner.grow_vertical = Control.GROW_DIRECTION_BOTH
	var half: float = SPINNER_R + SPINNER_W
	_spinner.offset_left = -half
	_spinner.offset_top = -half
	_spinner.offset_right = half
	_spinner.offset_bottom = half
	_spinner.visible = false
	root.add_child(_spinner)


## Changes scene for a caller that has already covered the screen in `colour`, and whose next scene opens a cover
## of its own: no fade and no spinner. The colour is only held over the change itself, so no frame between the two
## scenes shows through.
func change_scene_under_a_cover(path: String, colour: Color) -> void:
	if _busy:
		return
	_busy = true
	_overlay.color = Color(colour, 1.0)
	_overlay.visible = true
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	get_tree().change_scene_to_file(path)
	await get_tree().process_frame
	await get_tree().process_frame

	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false


func change_scene(path: String) -> void:
	if _busy:
		return
	_busy = true

	_overlay.color = COLOR_OVERLAY
	_overlay.visible = true
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var tween: Tween = create_tween()
	tween.tween_property(_overlay, "color", COLOR_BLACK, FADE_DURATION)
	await tween.finished

	_spinner.visible = true

	get_tree().change_scene_to_file(path)
	await get_tree().process_frame
	await get_tree().process_frame

	_spinner.visible = false

	tween = create_tween()
	tween.tween_property(_overlay, "color", COLOR_OVERLAY, FADE_DURATION)
	await tween.finished

	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false
