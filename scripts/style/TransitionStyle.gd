class_name TransitionStyle
extends RefCounted

# How the cover between two nodes takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Transitions
# between nodes".
#
# The cover closes over the node being left, holds while the next one loads, and opens again. A style gives it a
# colour (its deep surface, where the app's own is black) and a kind: a fade, a wipe, an iris or a dissolve. Its
# timing is the app's and is never changed, whatever the kind: the fades of the video and its sound hang off it.
#
# The cover is a ColorRect. How far it is closed is one number, 0 (open) to 1 (closed), set through set_covered.
# A fade is that number as the rect's opacity, exactly as it has always been, with no shader at all. The other
# kinds keep the rect opaque and let a shader decide which part of the screen it covers.

const KIND_NUMBERS: Dictionary = {
	JourneyStyle.TRANSITION_WIPE: 1,
	JourneyStyle.TRANSITION_IRIS: 2,
	JourneyStyle.TRANSITION_DISSOLVE: 3,
}
# What a play of the transition in the builder's preview takes: to close, held closed, and to open.
const PREVIEW_CLOSE_SECS: float = 0.45
const PREVIEW_HOLD_SECS: float = 0.3
# The rect that draws the shader once, unseen, before it is first needed (warm_up).
const WARM_UP_SIZE: Vector2 = Vector2(4.0, 4.0)
const WARM_UP_SECS: float = 0.5

# Which part of the screen a cover of each kind hides when it is `progress` closed.
#   wipe:     a soft edge crossing from the left; opening, it carries on and leaves to the right.
#   iris:     the picture shrinks to a circle at the centre, and grows from one again.
#   dissolve: small squares fill in, in an order that looks scattered but is the same every time.
const SHADER_CODE: String = """shader_type canvas_item;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform int kind = 1;
uniform bool opening = false;
uniform float aspect = 1.7778;

const float SOFT_EDGE = 0.05;
const float GRAIN_ROWS = 108.0;

float scattered(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float hidden = 0.0;
	if (kind == 1) {
		float along = opening ? 1.0 - UV.x : UV.x;
		float edge = progress * (1.0 + SOFT_EDGE) - SOFT_EDGE;
		hidden = 1.0 - smoothstep(edge, edge + SOFT_EDGE, along);
	} else if (kind == 2) {
		vec2 from_centre = (UV - vec2(0.5)) * vec2(aspect, 1.0);
		float farthest = length(vec2(aspect, 1.0) * 0.5);
		float radius = (1.0 - progress) * (farthest + SOFT_EDGE);
		hidden = smoothstep(radius - SOFT_EDGE, radius, length(from_centre));
	} else {
		vec2 cell = floor(UV * vec2(GRAIN_ROWS * aspect, GRAIN_ROWS));
		hidden = progress >= 1.0 ? 1.0 : step(scattered(cell) * 0.999 + 0.001, progress);
	}
	COLOR = vec4(COLOR.rgb, COLOR.a * hidden);
}
"""

static var _shader: Shader = null


# The colour of the cover in `look`. Black in the app's own look, and under HIGH CONTRAST, where nothing should
# differ from journey to journey.
static func cover_colour(look: JourneyStyle) -> Color:
	if look.is_apps_own or UITheme.colour_mode == UITheme.COLOUR_MODE_HIGH_CONTRAST:
		return Color.BLACK
	return Color(look.surface_deep, 1.0)


# The kind of transition `look` asks for. The app's own look is always a fade, as it has always been.
static func kind_of(look: JourneyStyle) -> String:
	return JourneyStyle.TRANSITION_FADE if look.is_apps_own else look.transition


# Whether the picture under the cover stays fully lit while the cover closes over it and opens on it. A fade
# blends with the clip's own fade to and from black into one move. A wipe, an iris or a dissolve does not: seen
# with those fades it reads as two effects in a row, so under them the picture is left alone and the kind is all
# there is to see (the owner's choice, 2026-11-17). The sound fades either way.
static func keeps_the_picture_lit(look: JourneyStyle) -> bool:
	return kind_of(look) != JourneyStyle.TRANSITION_FADE


# How far closed a cover in `look` is drawn when it is `amount` of the way through closing. A fade is drawn as
# it is, exactly as it has always been. The other kinds move across the screen, and ease into that movement and
# out of it where they used to start and stop dead (the owner's choice, 2026-11-17).
static func shown_amount(look: JourneyStyle, amount: float) -> float:
	if kind_of(look) == JourneyStyle.TRANSITION_FADE:
		return amount
	return smoothstep(0.0, 1.0, amount)


# Gives `cover` the colour and the kind of `look`. Call set_covered afterwards to show where it stands.
static func dress(cover: ColorRect, look: JourneyStyle) -> void:
	cover.color = cover_colour(look)
	var kind: String = kind_of(look)
	if not KIND_NUMBERS.has(kind):
		cover.material = null
		return
	var drawn_by: ShaderMaterial = cover.material as ShaderMaterial
	if drawn_by == null:
		drawn_by = ShaderMaterial.new()
		drawn_by.shader = _the_shader()
		cover.material = drawn_by
	drawn_by.set_shader_parameter("kind", int(KIND_NUMBERS[kind]))


# Shows `cover` as `amount` closed, 0 (open) to 1 (closed). `opening` is whether it is on its way open, which a
# wipe needs to know so it leaves the way it was going.
static func set_covered(cover: ColorRect, amount: float, opening: bool = false) -> void:
	var closed: float = clampf(amount, 0.0, 1.0)
	var drawn_by: ShaderMaterial = cover.material as ShaderMaterial
	if drawn_by == null:
		cover.modulate.a = closed
		return
	# The shader decides what is hidden, so the rect itself is simply there or not.
	cover.modulate.a = 1.0 if closed > 0.0 else 0.0
	drawn_by.set_shader_parameter("progress", closed)
	drawn_by.set_shader_parameter("opening", opening)
	if cover.size.y > 0.0:
		drawn_by.set_shader_parameter("aspect", cover.size.x / cover.size.y)


# Plays the transition of `look` once over `host`, for the builder's preview: it closes, holds and opens, then
# is gone. It touches nothing but a cover of its own.
static func play_over(host: Control, look: JourneyStyle) -> void:
	var cover: ColorRect = ColorRect.new()
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(cover)
	dress(cover, look)
	set_covered(cover, 0.0)
	var played: Tween = cover.create_tween()
	played.tween_method(_preview_step.bind(cover, look, false), 0.0, 1.0, PREVIEW_CLOSE_SECS)
	played.tween_interval(PREVIEW_HOLD_SECS)
	played.tween_method(_preview_step.bind(cover, look, true), 1.0, 0.0, PREVIEW_CLOSE_SECS)
	played.tween_callback(cover.queue_free)


# Draws the shader once under `host`, unseen, so the first wipe, iris or dissolve of a journey does not have to
# wait for it to be built: a rect a few pixels across with no colour at all, gone again in a moment. One shader
# draws every kind, so one draw is enough.
static func warm_up(host: Node) -> void:
	var warmer: ColorRect = ColorRect.new()
	warmer.color = Color(0.0, 0.0, 0.0, 0.0)
	warmer.size = WARM_UP_SIZE
	warmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var drawn_by: ShaderMaterial = ShaderMaterial.new()
	drawn_by.shader = _the_shader()
	drawn_by.set_shader_parameter("progress", 1.0)
	warmer.material = drawn_by
	host.add_child(warmer)
	warmer.create_tween().tween_callback(warmer.queue_free).set_delay(WARM_UP_SECS)


# One step of a preview's play: a tween hands over the amount first, so the rest follows it.
static func _preview_step(
	amount: float, cover: ColorRect, look: JourneyStyle, opening: bool
) -> void:
	set_covered(cover, shown_amount(look, amount), opening)


static func _the_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	return _shader
