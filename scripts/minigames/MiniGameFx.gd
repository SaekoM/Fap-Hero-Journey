class_name MiniGameFx
extends RefCounted

# Celebration effects the mini-games share. What a burst throws comes from the game's style
# (JourneyStyle.particles): sparks, shards, motes, petals, bubbles, embers, ash, drips, hearts, glitch, snow,
# rain, confetti, stars, smoke, feathers, fireflies or lightning. Each kind has a shape and a way of moving of
# its own.
# MINIGAMES_DESIGN.md → "Game style".

# What a particle is drawn as. A square needs no picture; a dot is a soft round glow; the rest are drawn once, in
# white, from is_in_shape.
const SHAPE_SQUARE: String = "square"
const SHAPE_DOT: String = "dot"
const SHAPE_SPLINTER: String = "splinter"
const SHAPE_STAR: String = "star"
const SHAPE_TEARDROP: String = "teardrop"
const SHAPE_RING: String = "ring"
const SHAPE_FLAKE: String = "flake"
const SHAPE_DROP: String = "drop"
const SHAPE_HEART: String = "heart"
const SHAPE_BAR: String = "bar"
const SHAPE_SNOWFLAKE: String = "snowflake"
const SHAPE_STREAK: String = "streak"
const SHAPE_SLIP: String = "slip"
const SHAPE_FIVE_STAR: String = "five_star"
const SHAPE_FEATHER: String = "feather"
const SHAPE_BOLT: String = "bolt"
const SHAPE_PUFF: String = "puff"
const SHAPE_LANTERN: String = "lantern"
const DRAWN_SHAPES: Array[String] = [
	SHAPE_SPLINTER,
	SHAPE_STAR,
	SHAPE_TEARDROP,
	SHAPE_RING,
	SHAPE_FLAKE,
	SHAPE_DROP,
	SHAPE_HEART,
	SHAPE_BAR,
	SHAPE_SNOWFLAKE,
	SHAPE_STREAK,
	SHAPE_SLIP,
	SHAPE_FIVE_STAR,
	SHAPE_FEATHER,
	SHAPE_BOLT,
	SHAPE_PUFF,
	SHAPE_LANTERN,
]

# How a particle goes: smoothly to nothing; all there until it suddenly isn't; or dimming and brightening on the way.
const FADE_SMOOTH: String = "smooth"
const FADE_POP: String = "pop"
const FADE_FLICKER: String = "flicker"
const POP_AT: float = 0.82
const POP_TAKES: float = 0.04
const FLICKER_STOPS: int = 9
const FLICKER_DIM: float = 0.3

# How each kind of particle looks and moves, so that no two read alike. Sparks are the burst every game had before
# styles, and stay exactly as they were.
#   gravity      where they fall (or, with a negative y, rise)
#   speed        how fast the slowest leaves, and the fastest in a small burst and in the biggest
#   spread       degrees either side of straight up
#   lifetime     seconds
#   size         smallest and largest, in pixels
#   shape        what each one is drawn as (SHAPE_*)
#   tumbling     each one starts at its own angle and turns as it flies
# and, only where a kind has it:
#   fade         how it goes (FADE_*); smoothly without one
#   sway         it curves to one side or the other as it flies, by up to this many turns a second
#   shrinks_to   the share of its size it has left at the end
#   stretched    it points the way it is travelling
#   steps        it jumps this many times a second rather than gliding
#   turns        how fast a tumbling one turns, in degrees a second, where the usual tumble is too quick for it
#   grows_to     how many times its size it has swollen to by the end
#   many_coloured  each one is one of the style's colours, where the rest all run from one colour to another
const PARTICLE_MOTION: Dictionary = {
	JourneyStyle.PARTICLES_SPARKS:
	{
		"gravity": Vector2(0.0, 620.0),
		"speed": [160.0, 260.0, 420.0],
		"spread": 75.0,
		"lifetime": 1.1,
		"size": [3.0, 7.0],
		"shape": SHAPE_SQUARE,
		"tumbling": false,
	},
	# Thin splinters, thrown hard and spinning.
	JourneyStyle.PARTICLES_SHARDS:
	{
		"gravity": Vector2(0.0, 900.0),
		"speed": [200.0, 320.0, 480.0],
		"spread": 60.0,
		"lifetime": 1.0,
		"size": [8.0, 16.0],
		"shape": SHAPE_SPLINTER,
		"tumbling": true,
	},
	# Tiny four-pointed stars that hang in the air and twinkle.
	JourneyStyle.PARTICLES_MOTES:
	{
		"gravity": Vector2(0.0, -40.0),
		"speed": [30.0, 90.0, 150.0],
		"spread": 180.0,
		"lifetime": 1.6,
		"size": [6.0, 11.0],
		"shape": SHAPE_STAR,
		"tumbling": false,
		"fade": FADE_FLICKER,
	},
	# Teardrops that turn over and curve aside as they fall.
	JourneyStyle.PARTICLES_PETALS:
	{
		"gravity": Vector2(0.0, 130.0),
		"speed": [70.0, 150.0, 230.0],
		"spread": 110.0,
		"lifetime": 1.8,
		"size": [8.0, 14.0],
		"shape": SHAPE_TEARDROP,
		"tumbling": true,
		"sway": 0.12,
	},
	# Hollow rings that rise and pop.
	JourneyStyle.PARTICLES_BUBBLES:
	{
		"gravity": Vector2(0.0, -170.0),
		"speed": [30.0, 100.0, 160.0],
		"spread": 180.0,
		"lifetime": 1.5,
		"size": [8.0, 16.0],
		"shape": SHAPE_RING,
		"tumbling": false,
		"fade": FADE_POP,
	},
	# Soft dots that rise in a column, flickering and burning down to nothing.
	JourneyStyle.PARTICLES_EMBERS:
	{
		"gravity": Vector2(0.0, -90.0),
		"speed": [60.0, 140.0, 220.0],
		"spread": 70.0,
		"lifetime": 1.4,
		"size": [4.0, 9.0],
		"shape": SHAPE_DOT,
		"tumbling": false,
		"fade": FADE_FLICKER,
		"shrinks_to": 0.2,
	},
	# Ragged flakes, slow and everywhere, turning and drifting aside as they settle.
	JourneyStyle.PARTICLES_ASH:
	{
		"gravity": Vector2(0.0, 60.0),
		"speed": [20.0, 70.0, 120.0],
		"spread": 180.0,
		"lifetime": 2.0,
		"size": [5.0, 10.0],
		"shape": SHAPE_FLAKE,
		"tumbling": true,
		"sway": 0.1,
	},
	# Long drops, barely thrown, then straight down and fast, pointing the way they fall.
	JourneyStyle.PARTICLES_DRIPS:
	{
		"gravity": Vector2(0.0, 1100.0),
		"speed": [20.0, 80.0, 140.0],
		"spread": 35.0,
		"lifetime": 1.0,
		"size": [9.0, 16.0],
		"shape": SHAPE_DROP,
		"tumbling": false,
		"stretched": true,
	},
	JourneyStyle.PARTICLES_HEARTS:
	{
		"gravity": Vector2(0.0, -60.0),
		"speed": [60.0, 140.0, 210.0],
		"spread": 80.0,
		"lifetime": 1.6,
		"size": [9.0, 16.0],
		"shape": SHAPE_HEART,
		"tumbling": false,
		"sway": 0.06,
	},
	# Flat bars thrown hard every way, jumping from place to place and flickering, gone almost at once.
	JourneyStyle.PARTICLES_GLITCH:
	{
		"gravity": Vector2.ZERO,
		"speed": [240.0, 420.0, 620.0],
		"spread": 180.0,
		"lifetime": 0.45,
		"size": [8.0, 18.0],
		"shape": SHAPE_BAR,
		"tumbling": false,
		"fade": FADE_FLICKER,
		"steps": 14,
	},
	# Six-armed flakes, barely thrown, turning slowly and wandering as they come down.
	JourneyStyle.PARTICLES_SNOW:
	{
		"gravity": Vector2(0.0, 70.0),
		"speed": [20.0, 80.0, 140.0],
		"spread": 180.0,
		"lifetime": 2.2,
		"size": [7.0, 13.0],
		"shape": SHAPE_SNOWFLAKE,
		"tumbling": true,
		"turns": 80.0,
		"sway": 0.1,
	},
	# Thin streaks in a wide fan, then down hard, pointing the way they fall.
	JourneyStyle.PARTICLES_RAIN:
	{
		"gravity": Vector2(0.0, 1400.0),
		"speed": [60.0, 200.0, 320.0],
		"spread": 80.0,
		"lifetime": 0.9,
		"size": [10.0, 18.0],
		"shape": SHAPE_STREAK,
		"tumbling": false,
		"stretched": true,
	},
	# Slips of paper thrown high, each its own colour, turning over as they flutter down.
	JourneyStyle.PARTICLES_CONFETTI:
	{
		"gravity": Vector2(0.0, 260.0),
		"speed": [140.0, 260.0, 400.0],
		"spread": 70.0,
		"lifetime": 2.0,
		"size": [6.0, 11.0],
		"shape": SHAPE_SLIP,
		"tumbling": true,
		"sway": 0.08,
		"many_coloured": true,
	},
	# Five-pointed stars thrown up and out, spinning and twinkling as they drop.
	JourneyStyle.PARTICLES_STARS:
	{
		"gravity": Vector2(0.0, 180.0),
		"speed": [150.0, 280.0, 430.0],
		"spread": 90.0,
		"lifetime": 1.3,
		"size": [8.0, 15.0],
		"shape": SHAPE_FIVE_STAR,
		"tumbling": true,
		"fade": FADE_FLICKER,
	},
	# Billowing puffs that rise slowly and swell as they thin out.
	JourneyStyle.PARTICLES_SMOKE:
	{
		"gravity": Vector2(0.0, -70.0),
		"speed": [15.0, 50.0, 90.0],
		"spread": 60.0,
		"lifetime": 2.2,
		"size": [10.0, 18.0],
		"shape": SHAPE_PUFF,
		"tumbling": false,
		"sway": 0.05,
		"grows_to": 2.6,
	},
	# Long leaves of a feather, the slowest of all to come down, rocking from side to side.
	JourneyStyle.PARTICLES_FEATHERS:
	{
		"gravity": Vector2(0.0, 45.0),
		"speed": [40.0, 110.0, 170.0],
		"spread": 120.0,
		"lifetime": 2.6,
		"size": [10.0, 18.0],
		"shape": SHAPE_FEATHER,
		"tumbling": true,
		"turns": 90.0,
		"sway": 0.14,
	},
	# Small lights, each with a halo, that wander nowhere in particular, blinking.
	JourneyStyle.PARTICLES_FIREFLIES:
	{
		"gravity": Vector2.ZERO,
		"speed": [10.0, 45.0, 80.0],
		"spread": 180.0,
		"lifetime": 2.4,
		"size": [6.0, 10.0],
		"shape": SHAPE_LANTERN,
		"tumbling": false,
		"fade": FADE_FLICKER,
		"sway": 0.2,
	},
	# Jagged bolts thrown every way at once, pointing the way they go, flickering and gone.
	JourneyStyle.PARTICLES_LIGHTNING:
	{
		"gravity": Vector2.ZERO,
		"speed": [300.0, 520.0, 760.0],
		"spread": 180.0,
		"lifetime": 0.35,
		"size": [12.0, 22.0],
		"shape": SHAPE_BOLT,
		"tumbling": false,
		"fade": FADE_FLICKER,
		"stretched": true,
	},
}

# Each pixel of a drawn shape is tested this many times across and down, so its edge is smooth.
const SHAPE_SAMPLES: int = 3
const SPLINTER_HALF_WIDTH: float = 0.4
const TEARDROP_RADIUS: float = 0.55
const TEARDROP_CENTRE_Y: float = -0.4
const RING_OUTER: float = 0.95
const RING_INNER: float = 0.68
const RING_GLINT_AT: Vector2 = Vector2(-0.3, 0.3)
const RING_GLINT_RADIUS: float = 0.17
const FLAKE_SKEW: float = 0.35
const FLAKE_FLATNESS: float = 1.4
const FLAKE_SIZE: float = 0.8
const DROP_HALF_WIDTH: float = 0.36
const BAR_HALF_HEIGHT: float = 0.3
# A snowflake is three bars crossing at its middle, one upright and one leaning each way.
const SNOWFLAKE_ARMS: Array[float] = [PI / 2.0, PI / 6.0, PI * 5.0 / 6.0]
const SNOWFLAKE_ARM_LENGTH: float = 0.95
const SNOWFLAKE_ARM_HALF_WIDTH: float = 0.15
const STREAK_HALF_WIDTH: float = 0.14
const SLIP_HALF_WIDTH: float = 0.5
const SLIP_HALF_HEIGHT: float = 0.85
# A five-pointed star: how far its points reach, how far in the hollows between them come, and the angle from one
# point to the next.
const STAR_OUTER: float = 1.0
const STAR_INNER: float = 0.42
const STAR_POINT_APART: float = TAU / 5.0
const FEATHER_HALF_WIDTH: float = 0.42
# A bolt is everything near a zigzag from its top to its bottom.
const BOLT_ZIGZAG: Array[Vector2] = [
	Vector2(0.3, 1.0), Vector2(-0.35, 0.1), Vector2(0.3, -0.05), Vector2(-0.3, -1.0)
]
const BOLT_HALF_WIDTH: float = 0.17
# A puff of smoke is three rounds run together: two side by side and one on top. Each is (x, y, radius).
const PUFF_ROUNDS: Array[Vector3] = [
	Vector3(-0.4, -0.2, 0.5), Vector3(0.38, -0.25, 0.5), Vector3(0.0, 0.3, 0.55)
]
# A lantern is a light with a thin halo round it.
const LANTERN_LIGHT: float = 0.5
const LANTERN_HALO_INNER: float = 0.78
const LANTERN_HALO_OUTER: float = 0.95

const FEWEST_PARTICLES: int = 24
const MOST_PARTICLES: int = 96
const SCATTER_PARTICLES: int = 70
const WISP_PARTICLES: int = 6
const EXPLOSIVENESS: float = 0.9
const TUMBLE_SPEED: float = 360.0  # degrees a second, either way
const CLEAN_UP_AFTER_SECS: float = 0.3
# Embers are fire whatever the palette.
const EMBER_HOT: Color = Color(1.0, 0.70, 0.28)
const EMBER_COOL: Color = Color(1.0, 0.23, 0.12, 0.0)
const DOT_PIXELS: int = 16
# A heart is the shape whose every point (x, y) has (x² + y² - 1)³ ≤ x²y³; it fits in a square this far either way.
const HEART_REACH: float = 1.3
const HEART_LIFT: float = 0.1

static var _dot_texture: Texture2D = null
static var _shape_textures: Dictionary = {}  # shape -> Texture2D, each drawn once


# A burst from `at` in `host`, cleaning up after itself. `strength` (0–1) is how big the moment is: at 0 it pops, at
# 1 it showers. `style` says what it throws; with none, or under the app's own style, it is the coins and sparks
# every game has always had.
static func burst(host: Control, at: Vector2, strength: float, style: JourneyStyle = null) -> void:
	var colours: Array[Color] = burst_colours(style)
	var amount: int = roundi(lerpf(FEWEST_PARTICLES, MOST_PARTICLES, strength))
	_emit(
		host, at, particle_kind(style), amount, strength, colours[0], colours[1], burst_mix(style)
	)


# A few of the style's particles from `at`, for something that goes on (a marker being carried along) rather than
# a moment: far fewer than the smallest burst, and thrown no further than it.
static func wisp(host: Control, at: Vector2, style: JourneyStyle = null) -> void:
	var colours: Array[Color] = burst_colours(style)
	_emit(
		host,
		at,
		particle_kind(style),
		WISP_PARTICLES,
		0.0,
		colours[0],
		colours[1],
		burst_mix(style)
	)


# The style's particles in a colour of the caller's own, for something breaking rather than a celebration.
static func scatter(host: Control, at: Vector2, colour: Color, style: JourneyStyle) -> void:
	_emit(host, at, particle_kind(style), SCATTER_PARTICLES, 1.0, colour, Color(colour, 0.0))


# Something other than coins flying out from `at` in `host`, cleaning up after itself: liquid, foam, steam.
static func spray(host: Control, at: Vector2, colour: Color, gravity: Vector2) -> void:
	var drops: CPUParticles2D = CPUParticles2D.new()
	drops.position = at
	drops.amount = 70
	drops.one_shot = true
	drops.explosiveness = 0.85
	drops.lifetime = 1.0
	drops.direction = Vector2(0.0, -1.0)
	drops.spread = 60.0
	drops.initial_velocity_min = 120.0
	drops.initial_velocity_max = 340.0
	drops.gravity = gravity
	drops.scale_amount_min = 2.0
	drops.scale_amount_max = 6.0
	var fade: Gradient = Gradient.new()
	fade.set_color(0, colour)
	fade.set_color(1, Color(colour, 0.0))
	drops.color_ramp = fade
	host.add_child(drops)
	drops.emitting = true
	host.get_tree().create_timer(drops.lifetime + 0.3).timeout.connect(drops.queue_free)


# Which particles `style` throws: sparks with no style.
static func particle_kind(style: JourneyStyle) -> String:
	if style == null or not PARTICLE_MOTION.has(style.particles):
		return JourneyStyle.PARTICLES_SPARKS
	return style.particles


# What a burst starts as and fades to. The app's own sparks keep the amber and periwinkle they always had, even in a
# game with its own accent; embers are always fire; drips are the accent all the way down; ash is the colour of
# the style's edges; everything else runs from the style's glow to its accent.
static func burst_colours(style: JourneyStyle) -> Array[Color]:
	if style == null or is_the_apps_own_burst(style):
		return [UITheme.AMBER, Color(UITheme.MINIGAME, 0.0)]
	match style.particles:
		JourneyStyle.PARTICLES_EMBERS:
			return [EMBER_HOT, EMBER_COOL]
		JourneyStyle.PARTICLES_DRIPS:
			return [style.accent, Color(style.accent, 0.0)]
		JourneyStyle.PARTICLES_ASH, JourneyStyle.PARTICLES_SMOKE:
			return [style.edge_light, Color(style.edge, 0.0)]
	return [style.glow, Color(style.accent, 0.0)]


# The colours a many-coloured burst (confetti) is made up of: each particle is one of them. Empty for every other
# kind, which runs from one colour to another (burst_colours).
static func burst_mix(style: JourneyStyle) -> Array[Color]:
	var mix: Array[Color] = []
	if style == null or is_the_apps_own_burst(style):
		return mix
	if bool((PARTICLE_MOTION[particle_kind(style)] as Dictionary).get("many_coloured", false)):
		mix.append_array([style.glow, style.accent, style.second, style.edge_light])
	return mix


static func is_the_apps_own_burst(style: JourneyStyle) -> bool:
	return (
		style.palette == JourneyStyle.PRESET_APP
		and style.particles == JourneyStyle.PARTICLES_SPARKS
	)


static func _emit(
	host: Control,
	at: Vector2,
	kind: String,
	amount: int,
	strength: float,
	from_colour: Color,
	to_colour: Color,
	mix: Array[Color] = []
) -> void:
	var motion: Dictionary = PARTICLE_MOTION[kind]
	var speed: Array = motion["speed"]
	var size: Array = motion["size"]
	var particles: CPUParticles2D = CPUParticles2D.new()
	particles.position = at
	particles.amount = amount
	particles.one_shot = true
	particles.explosiveness = EXPLOSIVENESS
	particles.lifetime = float(motion["lifetime"])
	particles.direction = Vector2(0.0, -1.0)
	particles.spread = float(motion["spread"])
	particles.initial_velocity_min = float(speed[0])
	particles.initial_velocity_max = lerpf(float(speed[1]), float(speed[2]), strength)
	particles.gravity = motion["gravity"]
	# A particle with no texture is one pixel across, so its scale is its size; a textured one's is a share of its
	# texture.
	var texture: Texture2D = particle_texture(motion)
	var pixels_per_unit: float = float(DOT_PIXELS) if texture != null else 1.0
	particles.scale_amount_min = float(size[0]) / pixels_per_unit
	particles.scale_amount_max = float(size[1]) / pixels_per_unit
	if texture != null:
		particles.texture = texture
	if bool(motion["tumbling"]):
		particles.angle_min = 0.0
		particles.angle_max = 360.0
		var turn_speed: float = float(motion.get("turns", TUMBLE_SPEED))
		particles.angular_velocity_min = -turn_speed
		particles.angular_velocity_max = turn_speed
	_give_behaviour(particles, motion)
	var fade: String = str(motion.get("fade", FADE_SMOOTH))
	if mix.is_empty():
		particles.color_ramp = fade_ramp(fade, from_colour, to_colour)
	else:
		# Each particle starts as one of the mix and keeps that colour as it fades.
		particles.color_initial_ramp = colour_mix(mix)
		particles.color_ramp = fade_ramp(fade, Color.WHITE, Color(1.0, 1.0, 1.0, 0.0))
	host.add_child(particles)
	particles.emitting = true
	var gone_after: float = particles.lifetime + CLEAN_UP_AFTER_SECS
	host.get_tree().create_timer(gone_after).timeout.connect(particles.queue_free)


# The parts of `motion` only some kinds have: curving aside, shrinking, pointing the way they travel, and jumping
# in steps.
static func _give_behaviour(particles: CPUParticles2D, motion: Dictionary) -> void:
	var sway: float = float(motion.get("sway", 0.0))
	if sway > 0.0:
		particles.orbit_velocity_min = -sway
		particles.orbit_velocity_max = sway
	if motion.has("shrinks_to"):
		var shrinking: Curve = Curve.new()
		shrinking.add_point(Vector2(0.0, 1.0))
		shrinking.add_point(Vector2(1.0, float(motion["shrinks_to"])))
		particles.scale_amount_curve = shrinking
	if motion.has("grows_to"):
		# A curve's height is a share of the largest size, so growing starts low and ends at the whole of it.
		var grows_to: float = float(motion["grows_to"])
		var growing: Curve = Curve.new()
		growing.add_point(Vector2(0.0, 1.0 / grows_to))
		growing.add_point(Vector2(1.0, 1.0))
		particles.scale_amount_curve = growing
		# The largest first: set the other way round, the smallest would pass the largest for a moment and the
		# engine would lift the largest to meet it.
		particles.scale_amount_max *= grows_to
		particles.scale_amount_min *= grows_to
	if bool(motion.get("stretched", false)):
		particles.particle_flag_align_y = true
	if motion.has("steps"):
		particles.fixed_fps = int(motion["steps"])
		particles.fract_delta = false


# The colours a particle passes through in its life, from `from_colour` to `to_colour`, for a kind of `fade`.
static func fade_ramp(fade: String, from_colour: Color, to_colour: Color) -> Gradient:
	var ramp: Gradient = Gradient.new()
	match fade:
		FADE_POP:
			# Whole until the moment it pops.
			var whole: Color = Color(to_colour, from_colour.a)
			ramp.offsets = PackedFloat32Array([0.0, POP_AT, POP_AT + POP_TAKES])
			ramp.colors = PackedColorArray([from_colour, whole, Color(to_colour, 0.0)])
		FADE_FLICKER:
			var offsets: PackedFloat32Array = []
			var colours: PackedColorArray = []
			for stop: int in FLICKER_STOPS:
				var through: float = float(stop) / (FLICKER_STOPS - 1)
				var colour: Color = from_colour.lerp(to_colour, through)
				if stop % 2 == 1:
					colour.a *= FLICKER_DIM
				offsets.append(through)
				colours.append(colour)
			ramp.offsets = offsets
			ramp.colors = colours
		_:
			ramp.set_color(0, from_colour)
			ramp.set_color(1, to_colour)
	return ramp


# A gradient that holds each of `colours` for an equal share of its length, for particles that are each given
# one of them.
static func colour_mix(colours: Array[Color]) -> Gradient:
	var offsets: PackedFloat32Array = []
	var held: PackedColorArray = []
	for index: int in colours.size():
		offsets.append(float(index) / float(colours.size()))
		held.append(colours[index])
	var mix: Gradient = Gradient.new()
	mix.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	mix.offsets = offsets
	mix.colors = held
	return mix


# What each particle of `motion` is drawn with: nothing for a plain square, a soft dot, or its shape.
static func particle_texture(motion: Dictionary) -> Texture2D:
	var shape: String = str(motion["shape"])
	if shape == SHAPE_SQUARE:
		return null
	if shape == SHAPE_DOT:
		return _dot()
	if not _shape_textures.has(shape):
		_shape_textures[shape] = ImageTexture.create_from_image(shape_image(shape))
	return _shape_textures[shape]


# `shape` in white on nothing, the size of a dot. A pixel on the shape's edge is as solid as the share of it the
# shape covers.
static func shape_image(shape: String) -> Image:
	var image: Image = Image.create(DOT_PIXELS, DOT_PIXELS, false, Image.FORMAT_RGBA8)
	for row: int in DOT_PIXELS:
		for column: int in DOT_PIXELS:
			image.set_pixel(column, row, Color(1.0, 1.0, 1.0, _covered_share(shape, column, row)))
	return image


# How much of the pixel at (`column`, `row`) is inside `shape`, 0-1.
static func _covered_share(shape: String, column: int, row: int) -> float:
	var inside: int = 0
	for sample_row: int in SHAPE_SAMPLES:
		for sample_column: int in SHAPE_SAMPLES:
			var x: float = _shape_coordinate(column + (sample_column + 0.5) / SHAPE_SAMPLES)
			var y: float = -_shape_coordinate(row + (sample_row + 0.5) / SHAPE_SAMPLES)
			if is_in_shape(shape, x, y):
				inside += 1
	return float(inside) / (SHAPE_SAMPLES * SHAPE_SAMPLES)


# Where `pixels` across (or down) a shape's picture falls, from -1 at one side to 1 at the other.
static func _shape_coordinate(pixels: float) -> float:
	return pixels / DOT_PIXELS * 2.0 - 1.0


# Whether the point (x, y) is inside `shape`, which fills the square from -1 to 1 each way, y up.
static func is_in_shape(shape: String, x: float, y: float) -> bool:
	match shape:
		SHAPE_SPLINTER:
			# A thin triangle, its point at the top.
			return absf(x) <= SPLINTER_HALF_WIDTH * (1.0 - y) / 2.0
		SHAPE_STAR:
			# Four points, pinched in between them.
			return sqrt(absf(x)) + sqrt(absf(y)) <= 1.0
		SHAPE_TEARDROP:
			# Round at the bottom, drawn out to a point at the top.
			if y <= TEARDROP_CENTRE_Y:
				return Vector2(x, y - TEARDROP_CENTRE_Y).length() <= TEARDROP_RADIUS
			return absf(x) <= TEARDROP_RADIUS * (1.0 - y) / (1.0 - TEARDROP_CENTRE_Y)
		SHAPE_RING:
			# Hollow, with a glint inside it.
			var from_centre: float = Vector2(x, y).length()
			var on_the_ring: bool = from_centre <= RING_OUTER and from_centre >= RING_INNER
			return on_the_ring or Vector2(x, y).distance_to(RING_GLINT_AT) <= RING_GLINT_RADIUS
		SHAPE_FLAKE:
			# A lopsided, flattened diamond.
			return absf(x + FLAKE_SKEW * y) + FLAKE_FLATNESS * absf(y) <= FLAKE_SIZE
		SHAPE_DROP:
			# Long and narrow, the same at both ends, since it points along its fall either way up.
			return pow(x / DROP_HALF_WIDTH, 2.0) + y * y <= 1.0
		SHAPE_HEART:
			return is_in_heart(x * HEART_REACH, y * HEART_REACH + HEART_LIFT)
		SHAPE_BAR:
			return absf(y) <= BAR_HALF_HEIGHT
		SHAPE_SNOWFLAKE:
			for arm: float in SNOWFLAKE_ARMS:
				var along_arm: Vector2 = Vector2.from_angle(arm)
				var along: float = absf(Vector2(x, y).dot(along_arm))
				var across: float = absf(Vector2(x, y).cross(along_arm))
				if along <= SNOWFLAKE_ARM_LENGTH and across <= SNOWFLAKE_ARM_HALF_WIDTH:
					return true
			return false
		SHAPE_STREAK:
			return absf(x) <= STREAK_HALF_WIDTH
		SHAPE_SLIP:
			return absf(x) <= SLIP_HALF_WIDTH and absf(y) <= SLIP_HALF_HEIGHT
		SHAPE_FIVE_STAR:
			return is_in_five_star(x, y)
		SHAPE_FEATHER:
			# Widest across its middle, drawn to a point at both ends.
			return absf(x) <= FEATHER_HALF_WIDTH * (1.0 - y * y)
		SHAPE_BOLT:
			for corner: int in BOLT_ZIGZAG.size() - 1:
				var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(
					Vector2(x, y), BOLT_ZIGZAG[corner], BOLT_ZIGZAG[corner + 1]
				)
				if nearest.distance_to(Vector2(x, y)) <= BOLT_HALF_WIDTH:
					return true
			return false
		SHAPE_PUFF:
			for a_round: Vector3 in PUFF_ROUNDS:
				if Vector2(x, y).distance_to(Vector2(a_round.x, a_round.y)) <= a_round.z:
					return true
			return false
		SHAPE_LANTERN:
			var from_its_middle: float = Vector2(x, y).length()
			var in_the_halo: bool = (
				from_its_middle >= LANTERN_HALO_INNER and from_its_middle <= LANTERN_HALO_OUTER
			)
			return from_its_middle <= LANTERN_LIGHT or in_the_halo
	return false


# Whether (x, y) is inside a five-pointed star with one point straight up, y up. Each of its ten edges is a
# straight line from a point to the hollow beside it, which this follows by angle.
static func is_in_five_star(x: float, y: float) -> bool:
	var from_centre: float = Vector2(x, y).length()
	if from_centre <= STAR_INNER:
		return true
	var from_straight_up: float = absf(angle_difference(PI / 2.0, atan2(y, x)))
	var past_a_point: float = fposmod(from_straight_up, STAR_POINT_APART)
	var off_a_point: float = minf(past_a_point, STAR_POINT_APART - past_a_point)
	var hollow: float = STAR_POINT_APART / 2.0
	var edge: float = (
		STAR_OUTER
		* STAR_INNER
		* sin(hollow)
		/ (STAR_OUTER * sin(off_a_point) + STAR_INNER * sin(hollow - off_a_point))
	)
	return from_centre <= edge


# Whether (x, y) is inside the heart, y up.
static func is_in_heart(x: float, y: float) -> bool:
	return pow(x * x + y * y - 1.0, 3.0) <= x * x * y * y * y


# A soft round dot, made once: white at its middle, fading to nothing at its edge.
static func _dot() -> Texture2D:
	if _dot_texture == null:
		var fade: Gradient = Gradient.new()
		fade.set_color(0, Color.WHITE)
		fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
		var dot: GradientTexture2D = GradientTexture2D.new()
		dot.gradient = fade
		dot.fill = GradientTexture2D.FILL_RADIAL
		dot.fill_from = Vector2(0.5, 0.5)
		dot.fill_to = Vector2(1.0, 0.5)
		dot.width = DOT_PIXELS
		dot.height = DOT_PIXELS
		_dot_texture = dot
	return _dot_texture


# A big banner across the screen for `hold_secs`, for a game's best moment, above the screen's own UI. It sweeps in
# from the side, or only fades in with REDUCE FLASHING on, and it goes when `host` does. In the app's own look
# (`style` is the game's) it is lettered in the app's heading font.
static func show_banner(
	host: Control, text: String, hold_secs: float, style: JourneyStyle = null
) -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 10
	host.add_child(layer)
	var banner: Label = Label.new()
	banner.text = text
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.set_anchors_and_offsets_preset(Control.PRESET_HCENTER_WIDE)
	banner.offset_top = -70.0
	banner.offset_bottom = 70.0
	UITheme.style_label(banner, UITheme.AMBER, 96)
	if style == null or style.is_apps_own:
		banner.add_theme_font_override("font", UITheme.heading_font())
	var backing: StyleBoxFlat = StyleBoxFlat.new()
	backing.bg_color = Color(0, 0, 0, 0.6)
	banner.add_theme_stylebox_override("normal", backing)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(banner)
	banner.modulate.a = 0.0
	var arrive: Tween = banner.create_tween().set_parallel(true)
	arrive.tween_property(banner, "modulate:a", 1.0, 0.5)
	if not SettingsService.get_reduce_flashing():
		banner.position.x = -host.get_viewport_rect().size.x
		arrive.tween_property(banner, "position:x", 0.0, 0.5).set_trans(Tween.TRANS_BACK).set_ease(
			Tween.EASE_OUT
		)
	var leave: Tween = banner.create_tween()
	leave.tween_interval(hold_secs - 0.5)
	leave.tween_property(banner, "modulate:a", 0.0, 0.4)
	leave.tween_callback(layer.queue_free)
