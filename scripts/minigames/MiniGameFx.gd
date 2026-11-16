class_name MiniGameFx
extends RefCounted

# Celebration effects the mini-games share. What a burst throws comes from the game's style
# (MiniGameStyle.particles): sparks, shards, motes, petals, bubbles or embers. MINIGAMES_DESIGN.md → "Game style".

# How each kind of particle moves. Sparks are the burst every game had before styles.
#   gravity      where they fall (or, with a negative y, rise)
#   speed        how fast the slowest leaves, and the fastest in a small burst and in the biggest
#   spread       degrees either side of straight up
#   lifetime     seconds
#   size         smallest and largest, in pixels
#   round        soft round dots rather than squares
#   tumbling     each one starts at its own angle and turns as it flies
const PARTICLE_MOTION: Dictionary = {
	MiniGameStyle.PARTICLES_SPARKS:
	{
		"gravity": Vector2(0.0, 620.0),
		"speed": [160.0, 260.0, 420.0],
		"spread": 75.0,
		"lifetime": 1.1,
		"size": [3.0, 7.0],
		"round": false,
		"tumbling": false,
	},
	MiniGameStyle.PARTICLES_SHARDS:
	{
		"gravity": Vector2(0.0, 900.0),
		"speed": [200.0, 320.0, 480.0],
		"spread": 60.0,
		"lifetime": 1.0,
		"size": [4.0, 10.0],
		"round": false,
		"tumbling": true,
	},
	MiniGameStyle.PARTICLES_MOTES:
	{
		"gravity": Vector2(0.0, -40.0),
		"speed": [30.0, 90.0, 150.0],
		"spread": 180.0,
		"lifetime": 1.6,
		"size": [4.0, 9.0],
		"round": true,
		"tumbling": false,
	},
	MiniGameStyle.PARTICLES_PETALS:
	{
		"gravity": Vector2(0.0, 130.0),
		"speed": [70.0, 150.0, 230.0],
		"spread": 110.0,
		"lifetime": 1.8,
		"size": [4.0, 8.0],
		"round": false,
		"tumbling": true,
	},
	MiniGameStyle.PARTICLES_BUBBLES:
	{
		"gravity": Vector2(0.0, -170.0),
		"speed": [30.0, 100.0, 160.0],
		"spread": 180.0,
		"lifetime": 1.5,
		"size": [5.0, 13.0],
		"round": true,
		"tumbling": false,
	},
	MiniGameStyle.PARTICLES_EMBERS:
	{
		"gravity": Vector2(0.0, -90.0),
		"speed": [60.0, 140.0, 220.0],
		"spread": 70.0,
		"lifetime": 1.4,
		"size": [3.0, 7.0],
		"round": true,
		"tumbling": false,
	},
}

const FEWEST_PARTICLES: int = 24
const MOST_PARTICLES: int = 96
const SCATTER_PARTICLES: int = 70
const EXPLOSIVENESS: float = 0.9
const TUMBLE_SPEED: float = 360.0  # degrees a second, either way
const CLEAN_UP_AFTER_SECS: float = 0.3
# Embers are fire whatever the palette.
const EMBER_HOT: Color = Color(1.0, 0.70, 0.28)
const EMBER_COOL: Color = Color(1.0, 0.23, 0.12, 0.0)
const DOT_PIXELS: int = 16

static var _dot_texture: Texture2D = null


# A burst from `at` in `host`, cleaning up after itself. `strength` (0–1) is how big the moment is: at 0 it pops, at
# 1 it showers. `style` says what it throws; with none, or under the app's own style, it is the coins and sparks
# every game has always had.
static func burst(host: Control, at: Vector2, strength: float, style: MiniGameStyle = null) -> void:
	var colours: Array[Color] = burst_colours(style)
	var amount: int = roundi(lerpf(FEWEST_PARTICLES, MOST_PARTICLES, strength))
	_emit(host, at, particle_kind(style), amount, strength, colours[0], colours[1])


# The style's particles in a colour of the caller's own, for something breaking rather than a celebration.
static func scatter(host: Control, at: Vector2, colour: Color, style: MiniGameStyle) -> void:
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
static func particle_kind(style: MiniGameStyle) -> String:
	if style == null or not PARTICLE_MOTION.has(style.particles):
		return MiniGameStyle.PARTICLES_SPARKS
	return style.particles


# What a burst starts as and fades to. The app's own sparks keep the amber and periwinkle they always had, even in a
# game with its own accent; embers are always fire; everything else runs from the style's glow to its accent.
static func burst_colours(style: MiniGameStyle) -> Array[Color]:
	if style == null or is_the_apps_own_burst(style):
		return [UITheme.AMBER, Color(UITheme.MINIGAME, 0.0)]
	if style.particles == MiniGameStyle.PARTICLES_EMBERS:
		return [EMBER_HOT, EMBER_COOL]
	return [style.glow, Color(style.accent, 0.0)]


static func is_the_apps_own_burst(style: MiniGameStyle) -> bool:
	return (
		style.palette == MiniGameStyle.PRESET_APP
		and style.particles == MiniGameStyle.PARTICLES_SPARKS
	)


static func _emit(
	host: Control,
	at: Vector2,
	kind: String,
	amount: int,
	strength: float,
	from_colour: Color,
	to_colour: Color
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
	# A particle with no texture is one pixel across, so its scale is its size; a dot's is a share of the dot.
	var pixels_per_unit: float = float(DOT_PIXELS) if bool(motion["round"]) else 1.0
	particles.scale_amount_min = float(size[0]) / pixels_per_unit
	particles.scale_amount_max = float(size[1]) / pixels_per_unit
	if bool(motion["round"]):
		particles.texture = _dot()
	if bool(motion["tumbling"]):
		particles.angle_min = 0.0
		particles.angle_max = 360.0
		particles.angular_velocity_min = -TUMBLE_SPEED
		particles.angular_velocity_max = TUMBLE_SPEED
	var colours: Gradient = Gradient.new()
	colours.set_color(0, from_colour)
	colours.set_color(1, to_colour)
	particles.color_ramp = colours
	host.add_child(particles)
	particles.emitting = true
	var gone_after: float = particles.lifetime + CLEAN_UP_AFTER_SECS
	host.get_tree().create_timer(gone_after).timeout.connect(particles.queue_free)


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
# from the side, or only fades in with REDUCE FLASHING on, and it goes when `host` does.
static func show_banner(host: Control, text: String, hold_secs: float) -> void:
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
