class_name MenuRoute
extends Control

# The route along the bottom of the main menu. Each menu button is a stop on it; the gem mark sits on
# the stop of the button in use, and the route is lit from the left edge up to the gem. When another
# stop comes into use the gem slides there along the route. While the big button above the route is in
# use the gem rests, dimmed, on the stop it was last on.

const GEM_PATH: String = "res://assets/brand/gem_mark.png"
const CURVE_STEPS: int = 16
const LINE_WIDTH: float = 5.0
const LIT_LINE_WIDTH: float = 7.0
const STOP_RADIUS: float = 12.0
const STOP_RING_WIDTH: float = 3.0
const GEM_SIZE: float = 84.0
const UNLIT_LINE: Color = Color(0.47, 0.24, 0.7, 1.0)  # light enough to show against the menu's glow
const SLIDE_SECS: float = 0.2  # to the next stop
const SLIDE_SECS_PER_FURTHER_STOP: float = 0.06  # added for each stop beyond the next
const REST_SECS: float = 0.15
const RESTING_GEM_BRIGHTNESS: float = 0.45

# Where the route runs, left to right, in this control's own space: the point it enters at, one point
# per stop, and the point it leaves at.
var path_points: PackedVector2Array = PackedVector2Array()
# The stop the gem sits on, or is sliding to (0 = first stop).
var lit_stop: int = 0
var ui_scale: float = 1.0
# Where the gem is right now, counted in stops: 1.5 is halfway between the second and third stop.
var gem_position: float = 0.0:
	set(value):
		gem_position = value
		queue_redraw()
var gem_brightness: float = 1.0:
	set(value):
		gem_brightness = value
		queue_redraw()

var _gem: Texture2D = null
var _gem_is_placed: bool = false  # false until the first stop is lit: the gem appears there, it does not slide in
var _slide: Tween = null
var _rest_fade: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(GEM_PATH):
		_gem = load(GEM_PATH)


func show_route(points: PackedVector2Array, scale_now: float) -> void:
	path_points = points
	ui_scale = scale_now
	queue_redraw()


# Sends the gem to `stop`, sliding along the route. A longer way takes a little longer, but far less
# than stop by stop, so a jump from one end to the other stays quick.
func light_stop(stop: int) -> void:
	rest_gem(false)
	if stop == lit_stop and _gem_is_placed:
		return
	lit_stop = stop
	if _slide != null:
		_slide.kill()
	if not _gem_is_placed:
		_gem_is_placed = true
		gem_position = stop
		return
	var further_stops: float = maxf(0.0, absf(stop - gem_position) - 1.0)
	_slide = create_tween()
	(
		_slide
		. tween_property(
			self,
			"gem_position",
			float(stop),
			SLIDE_SECS + SLIDE_SECS_PER_FURTHER_STOP * further_stops
		)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_OUT)
	)


# Dims the gem while the big button is in use, and lights it again when a stop is.
func rest_gem(is_resting: bool) -> void:
	var brightness: float = RESTING_GEM_BRIGHTNESS if is_resting else 1.0
	if is_equal_approx(brightness, gem_brightness):
		return
	if _rest_fade != null:
		_rest_fade.kill()
	_rest_fade = create_tween()
	_rest_fade.tween_property(self, "gem_brightness", brightness, REST_SECS)


func _draw() -> void:
	if path_points.size() < 3:
		return
	draw_polyline(whole_line(), UNLIT_LINE, LINE_WIDTH * ui_scale, true)
	var lit: PackedVector2Array = _curve_up_to_gem()
	var lit_colours: PackedColorArray = PackedColorArray()
	for index: int in lit.size():
		var along: float = float(index) / float(maxi(1, lit.size() - 1))
		lit_colours.append(UITheme.PURPLE_MID.lerp(UITheme.MAGENTA, along))
	draw_polyline_colors(lit, lit_colours, LIT_LINE_WIDTH * ui_scale, true)
	draw_stops_on(self)
	_draw_gem_at(lit[lit.size() - 1])


# The whole route as the line that is drawn, left to right.
func whole_line() -> PackedVector2Array:
	return _curve_between(0, path_points.size() - 1)


# Draws the stops on `canvas`: this route itself, or the opening, which shows them while the route is hidden.
func draw_stops_on(canvas: CanvasItem, alpha: float = 1.0) -> void:
	for point: int in range(1, path_points.size() - 1):
		canvas.draw_circle(
			path_points[point], STOP_RADIUS * ui_scale, Color(UITheme.PURPLE_MID, alpha)
		)
		canvas.draw_arc(
			path_points[point],
			STOP_RADIUS * ui_scale,
			0.0,
			TAU,
			32,
			Color(UITheme.PURPLE_BRIGHT, alpha),
			STOP_RING_WIDTH * ui_scale,
			true
		)


func _draw_gem_at(centre: Vector2) -> void:
	var gem_size: Vector2 = Vector2.ONE * GEM_SIZE * ui_scale
	# Darkened, not see-through: the stop and the line under the gem stay hidden.
	var tint: Color = Color(gem_brightness, gem_brightness, gem_brightness, 1.0)
	if _gem == null:
		draw_circle(centre, STOP_RADIUS * 1.6 * ui_scale, UITheme.AMBER * tint)
		return
	draw_texture_rect(_gem, Rect2(centre - gem_size / 2.0, gem_size), false, tint)


# The route from the left edge to where the gem is now; its last point is the gem's place.
func _curve_up_to_gem() -> PackedVector2Array:
	# path_points[0] is the entry, so stop N is path_points[N + 1].
	var last_stop_point: int = path_points.size() - 2
	var along: float = clampf(gem_position + 1.0, 1.0, float(last_stop_point))
	var whole_points: int = mini(floori(along), last_stop_point - 1)
	var line: PackedVector2Array = _curve_between(0, whole_points)
	var part: float = along - whole_points
	for step: int in range(1, CURVE_STEPS + 1):
		var t: float = minf(part, float(step) / CURVE_STEPS)
		line.append(_point_between(whole_points, t))
		if t >= part:
			break
	return line


# The smooth line through path_points[from] .. path_points[to]: it leaves and reaches every point level,
# so the route rolls gently between stops of different heights.
func _curve_between(from: int, to: int) -> PackedVector2Array:
	var line: PackedVector2Array = PackedVector2Array()
	for index: int in range(from, to):
		for step: int in CURVE_STEPS:
			line.append(_point_between(index, float(step) / CURVE_STEPS))
	line.append(path_points[to])
	return line


# The point `t` (0..1) of the way along the curve from path_points[index] to the next one.
func _point_between(index: int, t: float) -> Vector2:
	var start: Vector2 = path_points[index]
	var end: Vector2 = path_points[index + 1]
	var half_run: float = (end.x - start.x) / 2.0
	var leave: Vector2 = Vector2(start.x + half_run, start.y)
	var arrive: Vector2 = Vector2(end.x - half_run, end.y)
	return start.bezier_interpolate(leave, arrive, end, t)
