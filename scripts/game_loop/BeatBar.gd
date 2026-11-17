class_name BeatBar
extends Control

# ---------------------------------------------------------------------------
# BeatBar.gd  –  Optional rhythm visualiser
# A horizontal track that previews upcoming "V motions" (a down stroke feeding
# into an up stroke) read from the funscript. Each V is an orb that scrolls
# toward a fixed hit-line and lands exactly when the device reaches the bottom
# of that stroke. Purely visual — no input, no scoring.
#
# Driven externally by GameLoop:
#   set_beats(beats)  – Array of Vector2(time_ms, depth 0-100) from FunscriptPlayer
#   set_time(ms)      – current playback clock, called every frame
# ---------------------------------------------------------------------------

const LOOKAHEAD_MS: float = 2000.0  # how far ahead an orb becomes visible
const HIT_X_FRAC: float = 0.16  # hit-line x, as a fraction of the width
const ORB_RADIUS: float = 10.0  # orb size at middling intensity
# Intensity shows as size as well as colour: the shallowest strokes draw at MIN of the radius, the
# deepest at MAX, so the scale reads without colour (COLOUR_MODES_DESIGN.md, cues).
const ORB_SCALE_MIN: float = 0.75
const ORB_SCALE_MAX: float = 1.25
const ORB_GLOW_MULT: float = 1.7  # glow-halo radius relative to the orb
const OUTLINE_WIDTH: float = 1.5  # crisp rim that keeps the shape readable over video

# Marker shapes, chosen in Options → HUD. Each is a UNIT polygon (radius 1, centred on the
# origin, y-down for Godot) built once in _rebuild_shape and scaled per draw — generating these
# per orb per frame would be wasteful with the trail ghosts.
const SHAPE_ORB: String = "orb"
const SHAPE_HEART: String = "heart"
const SHAPE_DIAMOND: String = "diamond"
const SHAPE_STAR: String = "star"
const SHAPES: Array = [SHAPE_HEART, SHAPE_ORB, SHAPE_DIAMOND, SHAPE_STAR]
const TRAIL_COUNT: int = 4  # ghost orbs trailing behind each orb
const TRAIL_STEP_MS: float = 45.0  # time gap between trail ghosts
const FADE_OUT_MS: float = 200.0  # orb fade time after it passes the hit-line
const PULSE_DECAY: float = 3.0  # hit-line flash decay (units/sec)
const TRACK_ALPHA: float = 0.40
const SCRIM_ALPHA: float = 0.55  # peak darkness of the backing scrim

# Beats supplied by FunscriptPlayer: Vector2(time_ms, depth 0-100).
# Set by GameLoop before the bar is added: the journey's style, or null when it brings no look of its own and the
# bar stays the app's. Under a style the track and the hit line take its colours, and a round orb is drawn in its
# material. An orb's colour is never the style's: it says how intense the beat is.
var journey_look: MiniGameStyle = MiniGameStyle.app_style()

var _beats: Array = []
var _time_ms: float = 0.0
var _prev_time_ms: float = 0.0
var _pulse: float = 0.0  # hit-line flash, 1 → 0

# Built in _ready(): orb colour ramp + the soft backing scrim texture.
var _intensity_grad: Gradient = null
var _scrim_tex: GradientTexture2D = null
var _shape: String = SHAPE_HEART
var _unit_shape: PackedVector2Array = PackedVector2Array()  # empty = draw circles


func _on_colour_mode_changed(_mode: String) -> void:
	_apply_intensity_scale()


func _apply_intensity_scale() -> void:
	_intensity_grad.colors = PackedColorArray(UITheme.SCALE_INTENSITY)
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shape = SettingsService.get_beat_bar_shape()
	_rebuild_shape()

	# Orb colour runs along the colour mode's intensity scale, from the shallowest V motion to the
	# deepest (green → yellow → orange → red → pink when no mode is set).
	_intensity_grad = Gradient.new()
	_intensity_grad.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	_apply_intensity_scale()
	UITheme.colour_mode_changed.connect(_on_colour_mode_changed)

	# Soft scrim — a dark vertical fade behind the bar so orbs stay legible on
	# any footage, with no hard top/bottom edge.
	var scrim_grad: Gradient = Gradient.new()
	scrim_grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	scrim_grad.colors = PackedColorArray(
		[
			Color(0.0, 0.0, 0.0, 0.0),
			Color(0.0, 0.0, 0.0, SCRIM_ALPHA),
			Color(0.0, 0.0, 0.0, 0.0),
		]
	)
	_scrim_tex = GradientTexture2D.new()
	_scrim_tex.gradient = scrim_grad
	_scrim_tex.fill_from = Vector2(0.0, 0.0)
	_scrim_tex.fill_to = Vector2(0.0, 1.0)
	_scrim_tex.width = 8
	_scrim_tex.height = 64


# Builds the unit polygon for the selected shape. The orb keeps draw_circle (cheaper, and a
# polygon circle would only approximate it), so its unit shape stays empty as the sentinel.
func _rebuild_shape() -> void:
	_unit_shape = PackedVector2Array()
	match _shape:
		SHAPE_HEART:
			# Standard heart curve, sampled and normalised to radius 1. Negated on y because
			# Godot's canvas is y-down and the curve is written for y-up.
			var pts: PackedVector2Array = PackedVector2Array()
			var peak: float = 0.0
			for i: int in 28:
				var t: float = TAU * float(i) / 28.0
				var sx: float = pow(sin(t), 3.0) * 16.0
				var sy: float = (
					13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
				)
				pts.append(Vector2(sx, -sy))
				peak = maxf(peak, maxf(absf(sx), absf(sy)))
			for i: int in pts.size():
				pts[i] = pts[i] / peak
			_unit_shape = pts
		SHAPE_DIAMOND:
			_unit_shape = PackedVector2Array(
				[Vector2(0, -1), Vector2(0.78, 0), Vector2(0, 1), Vector2(-0.78, 0)]
			)
		SHAPE_STAR:
			var star: PackedVector2Array = PackedVector2Array()
			for i: int in 10:
				var ang: float = -PI * 0.5 + TAU * float(i) / 10.0
				var r: float = 1.0 if i % 2 == 0 else 0.45
				star.append(Vector2(cos(ang), sin(ang)) * r)
			_unit_shape = star


# Draws the current marker shape, filled, with an optional crisp outline. `outline` is what
# stops a shape reading as a smudge over busy footage — the fill alone blurs into the video.
func _draw_marker(center: Vector2, radius: float, col: Color, outline: bool) -> void:
	if _unit_shape.is_empty():
		draw_circle(center, radius, col)
		if outline:
			draw_arc(
				center, radius, 0.0, TAU, 24, Color(1, 1, 1, col.a * 0.75), OUTLINE_WIDTH, true
			)
		return
	var poly: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in _unit_shape:
		poly.append(center + p * radius)
	draw_colored_polygon(poly, col)
	if outline:
		var ring: PackedVector2Array = poly.duplicate()
		ring.append(poly[0])  # close the loop
		draw_polyline(ring, Color(1, 1, 1, col.a * 0.75), OUTLINE_WIDTH, true)


# Loads a new round's beats and resets the playback clock.
# The colour of the line the orbs travel along: the style's edge, or the app's own.
static func track_colour(look: MiniGameStyle) -> Color:
	return look.apps_own_or(UITheme.PURPLE_MID, look.edge_light)


# The colour of the line an orb lands on, and of its flash: the style's accent, lifted until it shows on the dark
# scrim the bar is drawn over, or the app's own.
static func hit_line_colour(look: MiniGameStyle) -> Color:
	if look.is_apps_own:
		return UITheme.MAGENTA
	return MiniGameStyle.readable_on(look.accent, Color.BLACK, UITheme.MIN_UI_CONTRAST)


# Whether an orb is drawn in the style's material. A round orb is the one shape a material can be drawn in, and
# the app's own orb keeps its rim.
func _orb_takes_the_material() -> bool:
	return not journey_look.is_apps_own and _unit_shape.is_empty()


func set_beats(beats: Array) -> void:
	_beats = beats
	_time_ms = 0.0
	_prev_time_ms = 0.0
	_pulse = 0.0
	queue_redraw()


# Advances the visualiser to the given playback time (ms).
func set_time(ms: float) -> void:
	_prev_time_ms = _time_ms
	_time_ms = ms
	# Flash the hit-line for any beat that crossed it this frame.
	for b: Vector2 in _beats:
		if b.x > _prev_time_ms and b.x <= _time_ms:
			_pulse = 1.0
			break
	queue_redraw()


func _process(delta: float) -> void:
	if _pulse > 0.0:
		_pulse = maxf(0.0, _pulse - delta * PULSE_DECAY)
		queue_redraw()


# Maps an orb's lead time (ms until it lands) to its x position on the bar.
func _orb_x(lead: float, hit_x: float, w: float) -> float:
	var frac: float = clampf(lead / LOOKAHEAD_MS, 0.0, 1.0)  # 1 at spawn, 0 at line
	return hit_x + (w - hit_x) * frac


func _draw() -> void:
	var w: float = size.x
	var mid_y: float = size.y * 0.5
	var hit_x: float = w * HIT_X_FRAC

	# Soft backing scrim — fades to transparent at the top and bottom edges.
	draw_texture_rect(_scrim_tex, Rect2(0.0, 0.0, w, size.y), false)

	# Track baseline.
	var track_col: Color = Color(track_colour(journey_look), TRACK_ALPHA)
	draw_line(Vector2(0.0, mid_y), Vector2(w, mid_y), track_col, 2.0, true)

	# Orbs — trail, then glow, then the solid orb on top.
	for b: Vector2 in _beats:
		var lead: float = b.x - _time_ms  # ms until this beat lands
		if lead > LOOKAHEAD_MS or lead < -FADE_OUT_MS:
			continue
		var depth: float = clampf(b.y, 0.0, 100.0) / 100.0
		var col: Color = _intensity_grad.sample(depth)
		var radius: float = ORB_RADIUS * lerpf(ORB_SCALE_MIN, ORB_SCALE_MAX, depth)

		# Spawn fade-in / post-line fade-out.
		var base_a: float = 1.0
		if lead > LOOKAHEAD_MS * 0.85:
			base_a = clampf((LOOKAHEAD_MS - lead) / (LOOKAHEAD_MS * 0.15), 0.0, 1.0)
		elif lead < 0.0:
			base_a = clampf(1.0 + lead / FADE_OUT_MS, 0.0, 1.0)

		var ox: float = _orb_x(lead, hit_x, w)

		# Trail — ghost orbs along the path the orb came from (toward the spawn
		# end). Drawn far-to-near so nearer ghosts sit on top.
		for k: int in range(TRAIL_COUNT, 0, -1):
			var g_lead: float = lead + k * TRAIL_STEP_MS
			if g_lead > LOOKAHEAD_MS:
				continue
			var g_t: float = 1.0 - float(k) / float(TRAIL_COUNT + 1)
			var g_col: Color = col
			g_col.a = base_a * g_t * 0.4
			_draw_marker(
				Vector2(_orb_x(g_lead, hit_x, w), mid_y), radius * (0.4 + 0.5 * g_t), g_col, false  # ghosts stay soft; outlining them would read as clutter
			)

		# Glow halo — two soft concentric circles under the orb.
		# Glow follows the shape so a heart glows as a heart. Tighter and fainter than it was —
		# the old 2.1x halo is what made the markers read as fuzzy blobs.
		var glow_col: Color = col
		glow_col.a = base_a * 0.16
		_draw_marker(Vector2(ox, mid_y), radius * ORB_GLOW_MULT, glow_col, false)
		glow_col.a = base_a * 0.22
		_draw_marker(Vector2(ox, mid_y), radius * 1.3, glow_col, false)

		# The marker itself, rimmed so it stays a distinct shape over any footage.
		var orb_col: Color = col
		orb_col.a = base_a
		if _orb_takes_the_material():
			MiniGameDraw.disc(self, Vector2(ox, mid_y), radius, orb_col, journey_look)
		else:
			_draw_marker(Vector2(ox, mid_y), radius, orb_col, true)

	# Hit-line marker — a vertical bar that flares, plus an expanding ring pulse.
	var glow: float = 0.55 + 0.45 * _pulse
	var hit_line: Color = hit_line_colour(journey_look)
	var hit_col: Color = Color(hit_line, glow)
	draw_line(Vector2(hit_x, mid_y - 20.0), Vector2(hit_x, mid_y + 20.0), hit_col, 3.0, true)
	if _pulse > 0.0:
		var ring_r: float = lerpf(8.0, 32.0, 1.0 - _pulse)
		var ring_col: Color = Color(hit_line, _pulse * 0.6)
		draw_arc(Vector2(hit_x, mid_y), ring_r, 0.0, TAU, 32, ring_col, 2.0, true)
