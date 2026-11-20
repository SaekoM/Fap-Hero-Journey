class_name TransitionStyle
extends RefCounted

# How the cover between two nodes takes the journey's style (JourneyStyle). MINIGAMES_DESIGN.md → "Transitions
# between nodes".
#
# The cover closes over the node being left, holds while the next one loads, and opens again. A style gives it a
# colour (its deep surface, where the app's own is black) and a kind: a fade, or one of the kinds that move
# across the screen (JourneyStyle.TRANSITIONS). Its timing is the app's and is never changed, whatever the kind:
# the fades of the video and its sound hang off it.
#
# The cover is a ColorRect. How far it is closed is one number, 0 (open) to 1 (closed), set through set_covered.
# A fade is that number as the rect's opacity, exactly as it has always been, with no shader at all. The other
# kinds keep the rect opaque and let a shader decide which part of the screen it covers.
#
# One shader draws every kind. For each it works out one thing: when each part of the screen is covered, from 0
# (first) to 1 (last). The cover is then everything whose turn has come. A new kind is a new rule for that turn,
# a number here, and a name in JourneyStyle.

# The number the shader knows each kind by. A fade has none: it is not drawn by the shader.
const KIND_NUMBERS: Dictionary = {
	JourneyStyle.TRANSITION_WIPE: 1,
	JourneyStyle.TRANSITION_IRIS: 2,
	JourneyStyle.TRANSITION_DISSOLVE: 3,
	JourneyStyle.TRANSITION_WIPE_RIGHT: 4,
	JourneyStyle.TRANSITION_WIPE_DOWN: 5,
	JourneyStyle.TRANSITION_WIPE_UP: 6,
	JourneyStyle.TRANSITION_WIPE_DIAGONAL: 7,
	JourneyStyle.TRANSITION_CURTAIN: 8,
	JourneyStyle.TRANSITION_BARN_DOOR: 9,
	JourneyStyle.TRANSITION_BLINDS: 10,
	JourneyStyle.TRANSITION_BLINDS_UPRIGHT: 11,
	JourneyStyle.TRANSITION_CLOCK: 12,
	JourneyStyle.TRANSITION_IRIS_DIAMOND: 13,
	JourneyStyle.TRANSITION_IRIS_STAR: 14,
	JourneyStyle.TRANSITION_IRIS_HEART: 15,
	JourneyStyle.TRANSITION_INK: 16,
	JourneyStyle.TRANSITION_DRIP: 17,
	JourneyStyle.TRANSITION_SCANLINES: 18,
	JourneyStyle.TRANSITION_GLITCH: 19,
	JourneyStyle.TRANSITION_CHECKERBOARD: 20,
	JourneyStyle.TRANSITION_SHATTER: 21,
	JourneyStyle.TRANSITION_BURN: 22,
	JourneyStyle.TRANSITION_PAGE_TURN: 23,
}

# The sound each kind makes as it closes and, softer, as it opens (UISound.transition). Named by what the cover
# does. A fade makes none of the app's: under it only a journey's own TRANSITION recording is heard.
const SOUND_SWEEP: String = "sweep"
const SOUND_SWELL: String = "swell"
const SOUND_GRAIN: String = "grain"
const SOUND_DRIP: String = "drip"
const SOUND_CRACKLE: String = "crackle"
const SOUND_GLITCH: String = "glitch"
const SOUNDS: Array[String] = [
	SOUND_SWEEP, SOUND_SWELL, SOUND_GRAIN, SOUND_DRIP, SOUND_CRACKLE, SOUND_GLITCH
]
const SOUND_OF_KIND: Dictionary = {
	JourneyStyle.TRANSITION_WIPE: SOUND_SWEEP,
	JourneyStyle.TRANSITION_WIPE_RIGHT: SOUND_SWEEP,
	JourneyStyle.TRANSITION_WIPE_DOWN: SOUND_SWEEP,
	JourneyStyle.TRANSITION_WIPE_UP: SOUND_SWEEP,
	JourneyStyle.TRANSITION_WIPE_DIAGONAL: SOUND_SWEEP,
	JourneyStyle.TRANSITION_CURTAIN: SOUND_SWEEP,
	JourneyStyle.TRANSITION_BARN_DOOR: SOUND_SWEEP,
	JourneyStyle.TRANSITION_BLINDS: SOUND_SWEEP,
	JourneyStyle.TRANSITION_BLINDS_UPRIGHT: SOUND_SWEEP,
	JourneyStyle.TRANSITION_CLOCK: SOUND_SWEEP,
	JourneyStyle.TRANSITION_PAGE_TURN: SOUND_SWEEP,
	JourneyStyle.TRANSITION_IRIS: SOUND_SWELL,
	JourneyStyle.TRANSITION_IRIS_DIAMOND: SOUND_SWELL,
	JourneyStyle.TRANSITION_IRIS_STAR: SOUND_SWELL,
	JourneyStyle.TRANSITION_IRIS_HEART: SOUND_SWELL,
	JourneyStyle.TRANSITION_DISSOLVE: SOUND_GRAIN,
	JourneyStyle.TRANSITION_CHECKERBOARD: SOUND_GRAIN,
	JourneyStyle.TRANSITION_INK: SOUND_DRIP,
	JourneyStyle.TRANSITION_DRIP: SOUND_DRIP,
	JourneyStyle.TRANSITION_SHATTER: SOUND_CRACKLE,
	JourneyStyle.TRANSITION_BURN: SOUND_CRACKLE,
	JourneyStyle.TRANSITION_SCANLINES: SOUND_GLITCH,
	JourneyStyle.TRANSITION_GLITCH: SOUND_GLITCH,
}

# Set on GameState by a run that closed its cover over its last node, for the end screen to open one in its place
# (GameLoop._leave_for_the_end_screen, EndScreen._open_the_cover_the_run_closed).
const END_SCREEN_COVER_META: String = "_end_screen_opens_the_cover"
# Set the same way by a run that goes straight into its sequel (GameLoop._go_straight_into): the sequel's run starts
# under that cover and opens it over its first node, as between nodes.
const NEXT_PART_COVER_META: String = "_next_part_opens_the_cover"
# What a play of the transition in the builder's preview takes: to close, held closed, and to open.
const PREVIEW_CLOSE_SECS: float = 0.45
const PREVIEW_HOLD_SECS: float = 0.3
# The rect that draws the shader once, unseen, before it is first needed (warm_up).
const WARM_UP_SIZE: Vector2 = Vector2(4.0, 4.0)
const WARM_UP_SECS: float = 0.5

# `covered_at` is the turn of each part of the screen: 0 is covered first, 1 last. `soft` is how wide the edge of
# the cover is, in the same measure. A kind that `carries_on` opens by going on the way it was going, where the
# others open by going back. A `rim` is a band drawn just ahead of the cover's edge.
#   wipes:        an edge crossing the screen, from a side, the top, the bottom or a corner
#   curtain:      two halves closing from the sides; barn door: from the top and the bottom
#   blinds:       slats turning shut, lying or upright
#   clock sweep:  a hand going once round the centre
#   iris:         the picture shrinking to a circle, a diamond, a star or a heart at the centre
#   dissolve:     small squares filling in, in an order that looks scattered but is the same every time
#   checkerboard: every other square growing shut, then the rest
#   ink bleed:    an uneven blot spreading from the centre
#   drip:         the cover running down from the top in uneven columns
#   scanlines:    rows filling in from the left and the right by turns
#   glitch:       wide bars of different heights snapping in
#   shatter:      angular shards filling in from the edges
#   burn:         an uneven edge closing on the centre, with a rim in the style's accent
#   page turn:    a slanted edge from the right, with a shadow ahead of it
const SHADER_CODE: String = """shader_type canvas_item;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform int kind = 1;
uniform bool opening = false;
uniform float aspect = 1.7778;
uniform vec4 rim_colour : source_color = vec4(1.0, 1.0, 1.0, 1.0);

const float SOFT_EDGE = 0.05;
const float HARD_EDGE = 0.0005;
const float GRAIN_ROWS = 108.0;
const float FULL_TURN = 6.2831853;

float scattered(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

float clouded(vec2 at) {
	vec2 cell = floor(at);
	vec2 within = fract(at);
	within = within * within * (3.0 - 2.0 * within);
	float upper = mix(scattered(cell), scattered(cell + vec2(1.0, 0.0)), within.x);
	float lower = mix(scattered(cell + vec2(0.0, 1.0)), scattered(cell + vec2(1.0, 1.0)), within.x);
	return mix(upper, lower, within.y);
}

void fragment() {
	vec2 from_centre = (UV - vec2(0.5)) * vec2(aspect, 1.0);
	float farthest = length(vec2(aspect, 1.0) * 0.5);
	float reach = length(from_centre) / farthest;
	vec2 wide = UV * vec2(aspect, 1.0);

	float covered_at = 0.0;
	float soft = SOFT_EDGE;
	bool carries_on = false;
	float rim_width = 0.0;
	float rim_strength = 1.0;
	vec3 rim = rim_colour.rgb;

	if (kind == 1) {
		covered_at = UV.x;
		carries_on = true;
	} else if (kind == 2) {
		covered_at = 1.0 - reach;
	} else if (kind == 3) {
		covered_at = scattered(floor(wide * GRAIN_ROWS));
		soft = HARD_EDGE;
	} else if (kind == 4) {
		covered_at = 1.0 - UV.x;
		carries_on = true;
	} else if (kind == 5) {
		covered_at = UV.y;
		carries_on = true;
	} else if (kind == 6) {
		covered_at = 1.0 - UV.y;
		carries_on = true;
	} else if (kind == 7) {
		covered_at = (UV.x + UV.y) * 0.5;
		carries_on = true;
	} else if (kind == 8) {
		covered_at = 1.0 - abs(UV.x - 0.5) * 2.0;
	} else if (kind == 9) {
		covered_at = 1.0 - abs(UV.y - 0.5) * 2.0;
	} else if (kind == 10) {
		covered_at = fract(UV.y * 12.0);
	} else if (kind == 11) {
		covered_at = fract(wide.x * 9.0);
	} else if (kind == 12) {
		covered_at = fract(atan(from_centre.x, -from_centre.y) / FULL_TURN + 1.0);
		carries_on = true;
		soft = 0.02;
	} else if (kind == 13) {
		covered_at = 1.0 - (abs(from_centre.x) + abs(from_centre.y)) / ((aspect + 1.0) * 0.5);
	} else if (kind == 14) {
		float angle = atan(from_centre.y, from_centre.x);
		float between_points = abs(fract((angle + FULL_TURN * 0.25) * 5.0 / FULL_TURN + 0.5) * 2.0 - 1.0);
		covered_at = 1.0 - reach * mix(1.0, 2.4, between_points) / 2.4;
	} else if (kind == 15) {
		float lobe = -from_centre.y - 0.7 * sqrt(abs(from_centre.x) * length(from_centre));
		covered_at = 1.0 - length(vec2(from_centre.x, lobe)) / (farthest * 1.6);
	} else if (kind == 16) {
		covered_at = reach * 0.7 + clouded(wide * 5.0) * 0.3;
		soft = 0.08;
	} else if (kind == 17) {
		float column = floor(wide.x * 28.0);
		float lag = scattered(vec2(column, 3.0)) * 0.7 + clouded(vec2(wide.x * 9.0, 1.5)) * 0.3;
		covered_at = UV.y * 0.62 + lag * 0.38;
		soft = 0.02;
	} else if (kind == 18) {
		float row = floor(UV.y * 54.0);
		float along = mod(row, 2.0) < 1.0 ? UV.x : 1.0 - UV.x;
		covered_at = along * 0.8 + scattered(vec2(row, 7.0)) * 0.2;
		soft = 0.02;
	} else if (kind == 19) {
		float bar = floor(UV.y * 12.0);
		if (scattered(vec2(bar, 11.0)) > 0.5) {
			bar = floor(UV.y * 36.0) + 100.0;
		}
		float pieces = 2.0 + floor(scattered(vec2(bar, 5.0)) * 3.0);
		covered_at = scattered(vec2(bar, floor(UV.x * pieces) + 20.0));
		soft = HARD_EDGE;
	} else if (kind == 20) {
		vec2 square = wide * 9.0;
		vec2 square_cell = floor(square);
		vec2 off_centre = abs(fract(square) - vec2(0.5)) * 2.0;
		float second_pass = mod(square_cell.x + square_cell.y, 2.0);
		covered_at = second_pass * 0.5 + max(off_centre.x, off_centre.y) * 0.5;
		soft = 0.01;
	} else if (kind == 21) {
		vec2 shard = wide * 7.0;
		vec2 shard_cell = floor(shard);
		vec2 in_cell = fract(shard);
		float leans = mod(shard_cell.x + shard_cell.y, 2.0);
		float which_half = leans < 1.0 ? step(1.0, in_cell.x + in_cell.y) : step(in_cell.x, in_cell.y);
		vec2 middle = (shard_cell + vec2(0.5)) / (vec2(aspect, 1.0) * 7.0);
		float from_the_edge = min(min(middle.x, 1.0 - middle.x), min(middle.y, 1.0 - middle.y)) * 2.0;
		float its_turn = scattered(shard_cell + vec2(which_half * 37.0, 0.0));
		covered_at = clamp(from_the_edge, 0.0, 1.0) * 0.6 + its_turn * 0.4;
		soft = HARD_EDGE;
	} else if (kind == 22) {
		covered_at = (1.0 - reach) * 0.72 + clouded(wide * 7.0) * 0.28;
		soft = 0.03;
		rim_width = 0.07;
	} else {
		covered_at = 1.0 - (UV.x * 0.86 + UV.y * 0.14);
		carries_on = true;
		soft = 0.01;
		rim_width = 0.09;
		rim_strength = 0.4;
		rim = vec3(0.0, 0.0, 0.0);
	}

	if (opening && carries_on) {
		covered_at = 1.0 - covered_at;
	}
	covered_at = clamp(covered_at, 0.0, 1.0);
	float edge = progress * (1.0 + soft) - soft;
	float hidden = 1.0 - smoothstep(edge, edge + soft, covered_at);
	float lit_rim = 0.0;
	if (rim_width > 0.0) {
		float ahead = 1.0 - smoothstep(edge + soft, edge + soft + rim_width, covered_at);
		lit_rim = clamp(ahead - hidden, 0.0, 1.0) * rim_strength * smoothstep(0.0, 0.1, progress);
	}
	float drawn = clamp(hidden + lit_rim, 0.0, 1.0);
	vec3 colour = mix(rim, COLOR.rgb, hidden / max(drawn, 0.0001));
	COLOR = vec4(colour, COLOR.a * drawn);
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
# blends with the clip's own fade to and from black into one move. The kinds that move across the screen do not:
# seen with those fades they read as two effects in a row, so under them the picture is left alone and the kind
# is all there is to see (the owner's choice, 2026-11-17). The sound fades either way.
static func keeps_the_picture_lit(look: JourneyStyle) -> bool:
	return kind_of(look) != JourneyStyle.TRANSITION_FADE


# How far closed a cover in `look` is drawn when it is `amount` of the way through closing. A fade is drawn as
# it is, exactly as it has always been. The other kinds move across the screen, and ease into that movement and
# out of it where they used to start and stop dead (the owner's choice, 2026-11-17).
static func shown_amount(look: JourneyStyle, amount: float) -> float:
	if kind_of(look) == JourneyStyle.TRANSITION_FADE:
		return amount
	return smoothstep(0.0, 1.0, amount)


# Which of the app's sounds the cover in `look` makes: one of SOUNDS, or the silent one for a fade and for the
# app's own look (the owner's choice, 2026-11-17: every kind but a fade).
static func sound_of(look: JourneyStyle) -> String:
	return str(SOUND_OF_KIND.get(kind_of(look), UISound.TRANSITION_SILENT))


# Plays the sound of the cover in `look` closing, or, softer, opening. The app's own look makes none, so a
# journey with no style sounds as it always has. Under a style, a journey's own TRANSITION recording stands in
# for the app's sound, and is the one thing heard under a fade.
static func play_sound(look: JourneyStyle, opening: bool) -> void:
	if look.is_apps_own:
		return
	UISound.transition(sound_of(look), look.sounds, opening)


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
	drawn_by.set_shader_parameter("rim_colour", Color(look.accent, 1.0))


# Shows `cover` as `amount` closed, 0 (open) to 1 (closed). `opening` is whether it is on its way open, which a
# kind that carries on (a wipe, a clock sweep, a page turn) needs to know so it leaves the way it was going.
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
# is gone, with the sounds it makes in a journey. It touches nothing but a cover of its own.
static func play_over(host: Control, look: JourneyStyle) -> void:
	var cover: ColorRect = ColorRect.new()
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(cover)
	dress(cover, look)
	set_covered(cover, 0.0)
	UISound.prepare_voice(look.sounds)
	play_sound(look, false)
	var played: Tween = cover.create_tween()
	played.tween_method(_preview_step.bind(cover, look, false), 0.0, 1.0, PREVIEW_CLOSE_SECS)
	played.tween_interval(PREVIEW_HOLD_SECS)
	played.tween_callback(play_sound.bind(look, true))
	played.tween_method(_preview_step.bind(cover, look, true), 1.0, 0.0, PREVIEW_CLOSE_SECS)
	played.tween_callback(cover.queue_free)


# Draws the shader once under `host`, unseen, so the first transition of a journey that needs it does not have
# to wait for it to be built: a rect a few pixels across with no colour at all, gone again in a moment. One
# shader draws every kind, so one draw is enough.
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
