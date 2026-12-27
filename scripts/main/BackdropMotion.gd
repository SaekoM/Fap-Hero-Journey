extends Control

# Slow movement for a screen's backdrop, so the main menu is not a still picture: the blurred cover glides
# and breathes (the plain glow swells and settles), three wide soft lights wander over it, and specks of
# light rise in front. It is the same slow loop whatever happens: nothing here follows the music or the
# player. OPTIONS → GENERAL → MENU MOTION turns it off, and HIGH CONTRAST keeps the screen still.
#
# The screen adds this node over its backdrop (it draws the specks), adds `lights` between the picture and
# whatever shades it, and names the pictures to move with `drift()`. The main menu is the one screen that
# uses it (a journey's page keeps still: it is for reading), and preloads this script.

const SECS_PER_TURN: float = TAU  # a cycle of N seconds is sin(clock * SECS_PER_TURN / N)

# The cover: shown larger than the screen so its edges never come into view, then moved inside that room.
const COVER_ZOOM: float = 1.2
const COVER_ZOOM_SWING: float = 0.035
const COVER_ZOOM_SECS: float = 40.0
const COVER_GLIDE: Vector2 = Vector2(0.048, 0.048)  # how far it glides, as parts of the screen
const COVER_GLIDE_SECS: Vector2 = Vector2(46.0, 35.0)

# The plain glow, for a screen with no cover: it swells upwards from the bottom edge and back (never smaller
# than the screen, or its sides would show), and dims a little as it does.
const GLOW_SWELL: float = 0.1
const GLOW_SWELL_SECS: float = 29.0
const GLOW_BRIGHTEN: float = 0.12
const GLOW_BRIGHTEN_SECS: float = 19.5

# The wandering lights: [colour, how strong, where in its loop it starts]. Each one's centre moves round
# LIGHT_HOME by LIGHT_ROAM, and each takes a different time over it, so the three never repeat together.
const LIGHTS: Array[Array] = [
	[Color(0.88, 0.0, 0.88), 0.2, 0.0],
	[Color(0.42, 0.24, 1.0), 0.24, 2.1],
	[Color(1.0, 0.59, 0.24), 0.1, 4.2],
]
const LIGHT_HOME: Vector2 = Vector2(0.5, 0.36)
const LIGHT_ROAM: Vector2 = Vector2(0.4, 0.24)
const LIGHT_ROAM_SECS: Vector2 = Vector2(56.5, 46.5)
const LIGHT_ROAM_SECS_PER_LIGHT: Vector2 = Vector2(19.5, 14.5)  # added for each light after the first
const LIGHT_REACH: float = 0.344  # a light's radius, as a part of the screen's width
const LIGHT_REACH_SWING: float = 0.0625
const LIGHT_REACH_SECS: float = 31.4

# The specks. Sizes and speeds are for a screen DESIGN_HEIGHT tall and scale with the real one.
const DESIGN_HEIGHT: float = 540.0
const SPECK_COUNT: int = 46
const SPECK_SEED: int = 7  # the same specks every time: a backdrop, not a surprise
const SPECK_RISE: Vector2 = Vector2(5.0, 16.0)  # slowest and fastest, pixels a second
const SPECK_SWAY: Vector2 = Vector2(8.0, 26.0)
const SPECK_SWAY_SECS: float = 18.8
const SPECK_SIZE: Vector2 = Vector2(0.8, 2.4)
const SOFT_SPECK_SHARE: float = 0.18  # this many are large and out of focus
const SOFT_SPECK_SIZE: Vector2 = Vector2(5.0, 12.0)
const AMBER_SPECK_SHARE: float = 0.15
const SPECK_COLOUR: Color = Color(0.85, 0.72, 1.0)
const AMBER_SPECK_COLOUR: Color = Color(1.0, 0.745, 0.43)
const SPECK_ALPHA: float = 0.55
const SOFT_SPECK_ALPHA: float = 0.1
const SPECK_TWINKLE: float = 0.45  # how much of its brightness a speck loses at its dimmest
const SPECK_TWINKLE_SECS: float = 7.0

# Wide soft lights that wander over the backdrop. The screen adds this between the picture and its shade.
var lights: Control = Control.new()

var _cover: TextureRect = null
var _glow: TextureRect = null
var _specks: Array[Dictionary] = []
var _soft_dot: Texture2D = null
var _clock: float = 0.0
var _is_on: bool = false


func _init() -> void:
	_soft_dot = _make_soft_dot()
	for layer: Control in [self, lights]:
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	material = _adding_material()
	for light: Array in LIGHTS:
		var colour: Color = light[0]
		var picture: TextureRect = TextureRect.new()
		picture.texture = _soft_dot
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_SCALE
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.material = _adding_material()
		picture.modulate = Color(colour, float(light[1]))
		lights.add_child(picture)
	_make_specks()


func _ready() -> void:
	_start_if_the_player_wants_it()


# The pictures to move: the blurred cover and the plain glow that stands in when there is none. Either may
# be null. Whichever is showing moves.
func drift(cover: TextureRect, glow: TextureRect) -> void:
	_cover = cover
	_glow = glow


# The movement runs unless the player has MENU MOTION off or is on HIGH CONTRAST. Without it the lights and
# specks are hidden and the pictures stay where a still screen has them.
func _start_if_the_player_wants_it() -> void:
	_is_on = (
		SettingsService.get_menu_motion_enabled()
		and UITheme.colour_mode != UITheme.COLOUR_MODE_HIGH_CONTRAST
	)
	visible = _is_on
	lights.visible = _is_on
	set_process(_is_on)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_clock += delta
	_move_cover()
	_move_glow()
	_move_lights()
	queue_redraw()


# -1..1, once round every `secs`.
func _swing(secs: float, start: float = 0.0) -> float:
	return sin(_clock * SECS_PER_TURN / secs + start)


func _move_cover() -> void:
	if _cover == null or not _cover.visible:
		return
	_cover.pivot_offset = _cover.size / 2.0
	_cover.scale = Vector2.ONE * (COVER_ZOOM + COVER_ZOOM_SWING * _swing(COVER_ZOOM_SECS))
	_cover.position = Vector2(
		size.x * COVER_GLIDE.x * _swing(COVER_GLIDE_SECS.x),
		size.y * COVER_GLIDE.y * _swing(COVER_GLIDE_SECS.y, PI / 2.0)
	)


func _move_glow() -> void:
	if _glow == null or not _glow.visible:
		return
	_glow.pivot_offset = Vector2(_glow.size.x / 2.0, _glow.size.y)
	_glow.scale = Vector2.ONE * (1.0 + GLOW_SWELL * (1.0 + _swing(GLOW_SWELL_SECS)))
	_glow.self_modulate.a = 1.0 - GLOW_BRIGHTEN + GLOW_BRIGHTEN * _swing(GLOW_BRIGHTEN_SECS)


func _move_lights() -> void:
	for index: int in LIGHTS.size():
		var start: float = LIGHTS[index][2]
		var roam_secs: Vector2 = LIGHT_ROAM_SECS + LIGHT_ROAM_SECS_PER_LIGHT * index
		var centre: Vector2 = (
			size
			* (
				LIGHT_HOME
				+ (
					LIGHT_ROAM
					* Vector2(
						_swing(roam_secs.x, start), _swing(roam_secs.y, start * 1.7 + PI / 2.0)
					)
				)
			)
		)
		var reach: float = (
			size.x * (LIGHT_REACH + LIGHT_REACH_SWING * _swing(LIGHT_REACH_SECS, index))
		)
		var picture: TextureRect = lights.get_child(index)
		picture.size = Vector2.ONE * reach * 2.0
		picture.position = centre - Vector2.ONE * reach


# Each speck: where it starts (parts of the screen), how fast it rises, its size, how far it sways, where
# in its sway and twinkle it starts, and whether it is a large soft one or an amber one.
func _make_specks() -> void:
	var dice: RandomNumberGenerator = RandomNumberGenerator.new()
	dice.seed = SPECK_SEED
	for _speck: int in SPECK_COUNT:
		var is_soft: bool = dice.randf() < SOFT_SPECK_SHARE
		var size_range: Vector2 = SOFT_SPECK_SIZE if is_soft else SPECK_SIZE
		(
			_specks
			. append(
				{
					"start": Vector2(dice.randf(), dice.randf()),
					"rise": dice.randf_range(SPECK_RISE.x, SPECK_RISE.y),
					"size": dice.randf_range(size_range.x, size_range.y),
					"sway": dice.randf_range(SPECK_SWAY.x, SPECK_SWAY.y),
					"phase": dice.randf() * TAU,
					"is_soft": is_soft,
					"is_amber": dice.randf() < AMBER_SPECK_SHARE,
				}
			)
		)


func _draw() -> void:
	if size.y <= 0.0:
		return
	var screen_scale: float = size.y / DESIGN_HEIGHT
	for speck: Dictionary in _specks:
		var start: Vector2 = speck["start"]
		var phase: float = speck["phase"]
		var risen: float = _clock * float(speck["rise"]) * screen_scale
		var at: Vector2 = Vector2(
			start.x * size.x + _swing(SPECK_SWAY_SECS, phase) * float(speck["sway"]) * screen_scale,
			fposmod(start.y * size.y - risen, size.y)
		)
		var twinkle: float = (
			1.0 - SPECK_TWINKLE + SPECK_TWINKLE * _swing(SPECK_TWINKLE_SECS, phase * 3.0)
		)
		var colour: Color = AMBER_SPECK_COLOUR if bool(speck["is_amber"]) else SPECK_COLOUR
		var radius: float = float(speck["size"]) * screen_scale
		if bool(speck["is_soft"]):
			colour.a = SOFT_SPECK_ALPHA * twinkle
			draw_texture_rect(
				_soft_dot,
				Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0),
				false,
				colour
			)
		else:
			colour.a = SPECK_ALPHA * twinkle
			draw_circle(at, radius, colour, true, -1.0, true)


# A white dot that fades evenly to nothing at its edge: a light, or a speck out of focus.
func _make_soft_dot() -> Texture2D:
	var fade: Gradient = Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 1.0])
	fade.colors = PackedColorArray([Color.WHITE, Color(1.0, 1.0, 1.0, 0.0)])
	var dot: GradientTexture2D = GradientTexture2D.new()
	dot.gradient = fade
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	return dot


# Light adds to what is under it, as light does: two lights that cross are brighter, never muddier.
func _adding_material() -> CanvasItemMaterial:
	var adding: CanvasItemMaterial = CanvasItemMaterial.new()
	adding.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return adding
