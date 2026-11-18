extends GdUnitTestSuite

# What a mini-game's style gives its celebrations and its sounds: the particles a burst throws (MiniGameFx) and the
# voice its synthesized sounds are made in (UISound's sound sets). How either looks or sounds can only be judged in
# play, so this covers the rules around them.


func _particles(kind: String, palette: String = JourneyStyle.PRESET_STONE) -> JourneyStyle:
	return JourneyStyle.resolve(
		{"preset": JourneyStyle.PRESET_CUSTOM, "palette": palette, "particles": kind},
		{},
		UITheme.COLOUR_MODE_OFF
	)


func _burst_in(host: Control) -> CPUParticles2D:
	for child: Node in host.get_children():
		if child is CPUParticles2D:
			return child
	return null


# ── Particles ────────────────────────────────────────────────────────────────


func test_every_kind_of_particle_has_its_motion() -> void:
	for kind: String in JourneyStyle.PARTICLE_KINDS:
		assert_bool(MiniGameFx.PARTICLE_MOTION.has(kind)).is_true()
		var motion: Dictionary = MiniGameFx.PARTICLE_MOTION[kind]
		for part: String in ["gravity", "speed", "spread", "lifetime", "size", "shape", "tumbling"]:
			assert_bool(motion.has(part)).is_true()
		assert_int((motion["speed"] as Array).size()).is_equal(3)
		assert_int((motion["size"] as Array).size()).is_equal(2)


func test_a_burst_with_no_style_throws_sparks() -> void:
	assert_str(MiniGameFx.particle_kind(null)).is_equal(JourneyStyle.PARTICLES_SPARKS)
	var colours: Array[Color] = MiniGameFx.burst_colours(null)
	assert_bool(colours[0].is_equal_approx(UITheme.AMBER)).is_true()
	assert_bool(colours[1].is_equal_approx(Color(UITheme.MINIGAME, 0.0))).is_true()


# The app's own burst keeps its amber and periwinkle even in a game with an accent of its own, as it always has.
func test_the_apps_own_burst_ignores_a_games_accent() -> void:
	var style: JourneyStyle = JourneyStyle.app_style({"accent_color": "#ff0000"})
	var colours: Array[Color] = MiniGameFx.burst_colours(style)
	assert_bool(colours[0].is_equal_approx(UITheme.AMBER)).is_true()
	assert_bool(colours[1].is_equal_approx(Color(UITheme.MINIGAME, 0.0))).is_true()


func test_a_styled_burst_runs_from_the_glow_to_the_accent() -> void:
	var style: JourneyStyle = _particles(JourneyStyle.PARTICLES_PETALS)
	var colours: Array[Color] = MiniGameFx.burst_colours(style)
	assert_bool(colours[0].is_equal_approx(style.glow)).is_true()
	assert_bool(colours[1].is_equal_approx(Color(style.accent, 0.0))).is_true()


func test_embers_are_fire_on_any_palette() -> void:
	for palette: String in [JourneyStyle.PRESET_GLASS, JourneyStyle.PRESET_PAPER]:
		var colours: Array[Color] = MiniGameFx.burst_colours(
			_particles(JourneyStyle.PARTICLES_EMBERS, palette)
		)
		assert_bool(colours[0].is_equal_approx(MiniGameFx.EMBER_HOT)).is_true()


# With no style, a burst is the one every game had: these are the numbers it was built with.
func test_a_burst_with_no_style_is_the_one_games_always_had() -> void:
	var host: Control = auto_free(Control.new())
	add_child(host)
	MiniGameFx.burst(host, Vector2(10.0, 20.0), 0.5)
	var sparks: CPUParticles2D = _burst_in(host)
	assert_object(sparks).is_not_null()
	assert_int(sparks.amount).is_equal(60)
	assert_float(sparks.lifetime).is_equal_approx(1.1, 0.0001)
	assert_float(sparks.spread).is_equal_approx(75.0, 0.0001)
	assert_float(sparks.initial_velocity_min).is_equal_approx(160.0, 0.0001)
	assert_float(sparks.initial_velocity_max).is_equal_approx(340.0, 0.0001)
	assert_bool(sparks.gravity.is_equal_approx(Vector2(0.0, 620.0))).is_true()
	assert_float(sparks.scale_amount_min).is_equal_approx(3.0, 0.0001)
	assert_float(sparks.scale_amount_max).is_equal_approx(7.0, 0.0001)
	assert_object(sparks.texture).is_null()


func test_a_bigger_moment_throws_more_and_further() -> void:
	var host: Control = auto_free(Control.new())
	add_child(host)
	var style: JourneyStyle = _particles(JourneyStyle.PARTICLES_SHARDS)
	MiniGameFx.burst(host, Vector2.ZERO, 0.0, style)
	var small: CPUParticles2D = _burst_in(host)
	host.remove_child(small)
	MiniGameFx.burst(host, Vector2.ZERO, 1.0, style)
	var big: CPUParticles2D = _burst_in(host)
	assert_bool(big.amount > small.amount).is_true()
	assert_bool(big.initial_velocity_max > small.initial_velocity_max).is_true()
	small.free()


func test_a_wisp_is_far_fewer_than_the_smallest_burst() -> void:
	var host: Control = auto_free(Control.new())
	add_child(host)
	MiniGameFx.wisp(host, Vector2.ZERO, _particles(JourneyStyle.PARTICLES_SHARDS))
	var wisp: CPUParticles2D = _burst_in(host)
	assert_int(wisp.amount).is_equal(MiniGameFx.WISP_PARTICLES)
	assert_bool(wisp.amount * 2 < MiniGameFx.FEWEST_PARTICLES).is_true()


# A round particle is a soft dot of DOT_PIXELS, so its scale is a share of that and it comes out the size asked for.
func test_round_particles_come_out_the_size_asked_for() -> void:
	var host: Control = auto_free(Control.new())
	add_child(host)
	MiniGameFx.burst(host, Vector2.ZERO, 1.0, _particles(JourneyStyle.PARTICLES_BUBBLES))
	var bubbles: CPUParticles2D = _burst_in(host)
	var size: Array = MiniGameFx.PARTICLE_MOTION[JourneyStyle.PARTICLES_BUBBLES]["size"]
	assert_object(bubbles.texture).is_not_null()
	assert_float(bubbles.scale_amount_max * MiniGameFx.DOT_PIXELS).is_equal_approx(
		float(size[1]), 0.001
	)
	assert_bool(bubbles.gravity.y < 0.0).is_true()


func test_every_kind_of_particle_bursts_and_scatters() -> void:
	for kind: String in JourneyStyle.PARTICLE_KINDS:
		var host: Control = auto_free(Control.new())
		add_child(host)
		var style: JourneyStyle = _particles(kind)
		MiniGameFx.burst(host, Vector2(5.0, 5.0), 0.7, style)
		MiniGameFx.scatter(host, Vector2(5.0, 5.0), UITheme.DANGER, style)
		assert_int(host.get_child_count()).is_equal(2)
		await await_idle_frame()


# Only the plain column throws the style's particles when it fails; the drawn containers keep their own sprays.
func test_only_the_column_takes_the_style() -> void:
	for look: String in GaugeArt.STYLES:
		var takes: bool = GaugeArt.art_for(look).takes_style()
		assert_bool(takes).is_equal(look == GaugeArt.STYLE_COLUMN)


# ── Sound sets ───────────────────────────────────────────────────────────────


func test_every_sound_set_a_style_can_name_exists() -> void:
	for set_id: String in JourneyStyle.SOUND_SETS:
		assert_bool(UISound.SOUND_SETS.has(set_id)).is_true()
		var voice: Dictionary = UISound.SOUND_SETS[set_id]
		for part: String in ["pitch", "noise", "length", "loudness", "voice"]:
			assert_bool(voice.has(part)).is_true()


func test_every_synthesized_game_sound_is_a_game_sound() -> void:
	for kind: String in UISound.GAME_BLIPS:
		assert_bool(kind in UISound.GAME_SOUNDS).is_true()


# The app's own voice leaves every recipe exactly as written, so nothing changes without a style.
func test_the_apps_own_voice_changes_nothing() -> void:
	for kind: String in UISound.GAME_BLIPS:
		var recipe: Array = UISound.GAME_BLIPS[kind]
		var made: Array = UISound.recipe_in_set(recipe, UISound.SOUND_SET_APP)
		assert_array(made[0]).is_equal(recipe[0])
		assert_float(float(made[1])).is_equal_approx(float(recipe[1]), 0.00001)
		assert_float(float(made[2])).is_equal_approx(float(recipe[2]), 0.00001)
		assert_str(str(made[3])).is_equal(str(recipe[3]))


func test_an_unknown_voice_is_the_apps_own() -> void:
	var recipe: Array = UISound.GAME_BLIPS["banked"]
	assert_array(UISound.recipe_in_set(recipe, "kazoo")[0]).is_equal(recipe[0])


func test_a_voice_moves_pitched_sounds_by_its_pitch_and_noise_by_its_cutoff() -> void:
	var pitched: Array = UISound.recipe_in_set([[440.0, 880.0], 0.5, 0.4, "sine"], "low")
	assert_array(pitched[0]).is_equal([220.0, 440.0])
	assert_float(float(pitched[1])).is_equal_approx(0.4, 0.00001)
	var noise: Array = UISound.recipe_in_set([[1000.0], 0.5, 0.4, "noise"], "low")
	assert_array(noise[0]).is_equal([600.0])
	assert_str(str(noise[3])).is_equal("noise")


# A voice replaces a plain sine only: a sound written as a square, a saw or noise is that for a reason.
func test_a_voice_only_replaces_a_plain_sine() -> void:
	assert_str(str(UISound.recipe_in_set([[440.0], 0.1, 0.3, "sine"], "square")[3])).is_equal(
		"square"
	)
	assert_str(str(UISound.recipe_in_set([[440.0], 0.1, 0.3, "saw"], "square")[3])).is_equal("saw")
	assert_str(str(UISound.recipe_in_set([[440.0], 0.1, 0.3, "noise"], "bright")[3])).is_equal(
		"noise"
	)


func test_no_voice_makes_a_sound_too_loud_to_render() -> void:
	for set_id: String in UISound.SOUND_SETS:
		for kind: String in UISound.GAME_BLIPS:
			var made: Array = UISound.recipe_in_set(UISound.GAME_BLIPS[kind], set_id)
			assert_bool(float(made[2]) <= 1.0).is_true()
			assert_bool(float(made[1]) > 0.0).is_true()


func test_a_built_sound_set_holds_every_synthesized_game_sound() -> void:
	var streams: Dictionary = UISound.build_sound_set("soft")
	for kind: String in UISound.GAME_BLIPS:
		assert_object(streams.get(kind)).is_instanceof(AudioStreamWAV)


# Until a voice has been rendered, and for a sound that is a recording, the app's own plays.
func test_a_voice_not_ready_yet_falls_back_to_the_apps_own() -> void:
	var had: Dictionary = UISound._set_streams.duplicate()
	var voice_before: String = UISound._game_sound_set
	UISound._set_streams.erase("high")
	UISound._game_sound_set = "high"
	assert_object(UISound._stream_for("banked")).is_same(UISound._streams["banked"])
	UISound._set_streams["high"] = {"banked": UISound._streams["dial_open"]}
	assert_object(UISound._stream_for("banked")).is_same(UISound._streams["dial_open"])
	assert_object(UISound._stream_for("latch_open")).is_same(UISound._streams["latch_open"])
	UISound._set_streams = had
	UISound._game_sound_set = voice_before


func test_closing_a_game_gives_back_the_apps_own_voice() -> void:
	var screen: MiniGameScreen = auto_free(MiniGameScreen.new())
	add_child(screen)
	screen.set_process(false)
	UISound._game_sound_set = "soft"
	remove_child(screen)
	assert_str(UISound._game_sound_set).is_equal(UISound.SOUND_SET_APP)


# ── Ash, drips, hearts and glitch ────────────────────────────────────────────


func test_hearts_are_drawn_as_hearts_and_squares_as_nothing() -> void:
	var hearts: Dictionary = MiniGameFx.PARTICLE_MOTION[JourneyStyle.PARTICLES_HEARTS]
	var heart: Texture2D = MiniGameFx.particle_texture(hearts)
	assert_object(heart).is_not_null()
	assert_int(heart.get_width()).is_equal(MiniGameFx.DOT_PIXELS)
	var sparks: Dictionary = MiniGameFx.PARTICLE_MOTION[JourneyStyle.PARTICLES_SPARKS]
	assert_object(MiniGameFx.particle_texture(sparks)).is_null()


# ── A shape and a way of moving for every kind ───────────────────────────────


func _kinds_but_sparks() -> Array:
	return JourneyStyle.PARTICLE_KINDS.filter(
		func(kind: String) -> bool: return kind != JourneyStyle.PARTICLES_SPARKS
	)


# Sparks are the burst every game had before styles, so they alone stay plain squares.
func test_no_two_kinds_share_a_shape() -> void:
	var shapes: Array = []
	for kind: String in JourneyStyle.PARTICLE_KINDS:
		var shape: String = MiniGameFx.PARTICLE_MOTION[kind]["shape"]
		assert_bool(shape in shapes).is_false()
		shapes.append(shape)
	for kind: String in _kinds_but_sparks():
		var shape: String = MiniGameFx.PARTICLE_MOTION[kind]["shape"]
		assert_str(shape).is_not_equal(MiniGameFx.SHAPE_SQUARE)


# Each drawn shape has something in it, leaves room around it, and is not the same picture as another.
func test_every_drawn_shape_is_a_picture_of_its_own() -> void:
	var pictures: Array = []
	for shape: String in MiniGameFx.DRAWN_SHAPES:
		var image: Image = MiniGameFx.shape_image(shape)
		var solid: int = 0
		for row: int in image.get_height():
			for column: int in image.get_width():
				if image.get_pixel(column, row).a > 0.5:
					solid += 1
		var pixels: int = image.get_width() * image.get_height()
		assert_bool(solid > pixels / 20).is_true()
		assert_bool(solid < pixels).is_true()
		var picture: PackedByteArray = image.get_data()
		assert_bool(picture in pictures).is_false()
		pictures.append(picture)


func test_the_shapes_are_what_they_are_called() -> void:
	# A ring is hollow.
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_RING, 0.0, 0.0)).is_false()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_RING, 0.8, 0.0)).is_true()
	# A splinter is wide at its foot and nothing at its tip.
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_SPLINTER, 0.3, -0.9)).is_true()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_SPLINTER, 0.3, 0.9)).is_false()
	# A star reaches along its four points and is pinched between them.
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_STAR, 0.9, 0.0)).is_true()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_STAR, 0.5, 0.5)).is_false()
	# A teardrop is round below and pointed above.
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_TEARDROP, 0.4, -0.5)).is_true()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_TEARDROP, 0.4, 0.6)).is_false()
	# A drop is long and narrow; a bar is wide and flat.
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_DROP, 0.0, 0.9)).is_true()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_DROP, 0.6, 0.0)).is_false()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_BAR, 0.9, 0.0)).is_true()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_BAR, 0.0, 0.6)).is_false()


func _burst_of(kind: String) -> CPUParticles2D:
	var host: Control = auto_free(Control.new())
	add_child(host)
	MiniGameFx.burst(host, Vector2.ZERO, 1.0, _particles(kind))
	return host.get_child(0) as CPUParticles2D


func test_the_kinds_that_drift_curve_aside_as_they_fly() -> void:
	var swaying: Array[String] = [
		JourneyStyle.PARTICLES_PETALS,
		JourneyStyle.PARTICLES_ASH,
		JourneyStyle.PARTICLES_HEARTS,
		JourneyStyle.PARTICLES_SNOW,
		JourneyStyle.PARTICLES_CONFETTI,
		JourneyStyle.PARTICLES_SMOKE,
		JourneyStyle.PARTICLES_FEATHERS,
		JourneyStyle.PARTICLES_FIREFLIES,
	]
	for kind: String in JourneyStyle.PARTICLE_KINDS:
		var burst: CPUParticles2D = _burst_of(kind)
		assert_bool(burst.orbit_velocity_max > 0.0).is_equal(kind in swaying)
		# As far one way as the other, so a burst spreads rather than turns.
		assert_float(burst.orbit_velocity_min).is_equal(-burst.orbit_velocity_max)


func test_drips_point_the_way_they_fall_and_glitch_jumps_in_steps() -> void:
	assert_bool(_burst_of(JourneyStyle.PARTICLES_DRIPS).particle_flag_align_y).is_true()
	assert_bool(_burst_of(JourneyStyle.PARTICLES_PETALS).particle_flag_align_y).is_false()
	var glitch: CPUParticles2D = _burst_of(JourneyStyle.PARTICLES_GLITCH)
	assert_int(glitch.fixed_fps).is_equal(
		MiniGameFx.PARTICLE_MOTION[JourneyStyle.PARTICLES_GLITCH]["steps"]
	)
	assert_bool(glitch.fract_delta).is_false()
	assert_bool(_burst_of(JourneyStyle.PARTICLES_SHARDS).fract_delta).is_true()


func test_embers_burn_down_as_they_rise() -> void:
	var embers: CPUParticles2D = _burst_of(JourneyStyle.PARTICLES_EMBERS)
	assert_object(embers.scale_amount_curve).is_not_null()
	assert_float(embers.scale_amount_curve.sample(1.0)).is_equal_approx(0.2, 0.001)
	assert_object(_burst_of(JourneyStyle.PARTICLES_BUBBLES).scale_amount_curve).is_null()


func test_a_smooth_fade_runs_straight_from_one_colour_to_the_other() -> void:
	var ramp: Gradient = MiniGameFx.fade_ramp(
		MiniGameFx.FADE_SMOOTH, Color.WHITE, Color(1.0, 0.0, 0.0, 0.0)
	)
	assert_int(ramp.get_point_count()).is_equal(2)
	assert_float(ramp.sample(0.5).a).is_equal_approx(0.5, 0.01)


# A bubble is all there until it pops.
func test_a_pop_stays_whole_then_goes_at_once() -> void:
	var ramp: Gradient = MiniGameFx.fade_ramp(
		MiniGameFx.FADE_POP, Color.WHITE, Color(1.0, 0.0, 0.0, 0.0)
	)
	assert_float(ramp.sample(MiniGameFx.POP_AT - 0.02).a).is_equal_approx(1.0, 0.001)
	assert_float(ramp.sample(MiniGameFx.POP_AT + MiniGameFx.POP_TAKES + 0.01).a).is_equal(0.0)


func test_a_flicker_dims_and_brightens_on_its_way_out() -> void:
	var ramp: Gradient = MiniGameFx.fade_ramp(
		MiniGameFx.FADE_FLICKER, Color.WHITE, Color(1.0, 1.0, 1.0, 1.0)
	)
	assert_int(ramp.get_point_count()).is_equal(MiniGameFx.FLICKER_STOPS)
	var step: float = 1.0 / (MiniGameFx.FLICKER_STOPS - 1)
	assert_float(ramp.sample(0.0).a).is_equal_approx(1.0, 0.001)
	assert_float(ramp.sample(step).a).is_equal_approx(MiniGameFx.FLICKER_DIM, 0.001)
	assert_float(ramp.sample(2.0 * step).a).is_equal_approx(1.0, 0.001)


func test_every_fade_a_kind_names_is_one_there_is() -> void:
	var fades: Array[String] = [
		MiniGameFx.FADE_SMOOTH, MiniGameFx.FADE_POP, MiniGameFx.FADE_FLICKER
	]
	for kind: String in JourneyStyle.PARTICLE_KINDS:
		var motion: Dictionary = MiniGameFx.PARTICLE_MOTION[kind]
		assert_bool(str(motion.get("fade", MiniGameFx.FADE_SMOOTH)) in fades).is_true()


# Full in the middle, cleft at the top, pointed at the bottom, empty at the corners.
func test_a_heart_is_heart_shaped() -> void:
	assert_bool(MiniGameFx.is_in_heart(0.0, 0.0)).is_true()
	assert_bool(MiniGameFx.is_in_heart(0.0, -0.9)).is_true()
	assert_bool(MiniGameFx.is_in_heart(0.0, 1.1)).is_false()
	assert_bool(MiniGameFx.is_in_heart(0.6, 1.1)).is_true()
	assert_bool(MiniGameFx.is_in_heart(1.2, -1.2)).is_false()


func test_drips_are_the_accent_and_ash_the_colour_of_the_edges() -> void:
	var drips: JourneyStyle = _particles(JourneyStyle.PARTICLES_DRIPS)
	assert_bool(MiniGameFx.burst_colours(drips)[0].is_equal_approx(drips.accent)).is_true()
	var ash: JourneyStyle = _particles(JourneyStyle.PARTICLES_ASH)
	assert_bool(MiniGameFx.burst_colours(ash)[0].is_equal_approx(ash.edge_light)).is_true()


# ── The particles added later ────────────────────────────────────────────────


# Every shape that is drawn has something in it, and leaves some of its square empty.
func test_every_drawn_shape_is_a_shape() -> void:
	for shape: String in MiniGameFx.DRAWN_SHAPES:
		var inside: int = 0
		var outside: int = 0
		for step_x: int in 21:
			for step_y: int in 21:
				if MiniGameFx.is_in_shape(shape, step_x / 10.0 - 1.0, step_y / 10.0 - 1.0):
					inside += 1
				else:
					outside += 1
		assert_bool(inside > 0).is_true()
		assert_bool(outside > 0).is_true()


func test_a_five_pointed_star_has_a_point_straight_up_and_hollows_between() -> void:
	assert_bool(MiniGameFx.is_in_five_star(0.0, 0.95)).is_true()
	assert_bool(MiniGameFx.is_in_five_star(0.0, 0.0)).is_true()
	# Straight down is a hollow between two points, as far in as hollows go.
	assert_bool(MiniGameFx.is_in_five_star(0.0, -0.3)).is_true()
	assert_bool(MiniGameFx.is_in_five_star(0.0, -0.6)).is_false()
	# The same either side of its middle.
	for across: float in [0.2, 0.5, 0.8]:
		for up: float in [-0.6, 0.0, 0.3]:
			assert_bool(MiniGameFx.is_in_five_star(across, up)).is_equal(
				MiniGameFx.is_in_five_star(-across, up)
			)


func test_a_feather_is_pointed_at_both_ends_and_widest_in_the_middle() -> void:
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_FEATHER, 0.3, 0.0)).is_true()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_FEATHER, 0.3, 0.9)).is_false()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_FEATHER, 0.3, -0.9)).is_false()
	assert_bool(MiniGameFx.is_in_shape(MiniGameFx.SHAPE_FEATHER, 0.0, 0.9)).is_true()


# Confetti is the one burst whose particles are each a colour of their own.
func test_only_confetti_is_many_coloured() -> void:
	for kind: String in JourneyStyle.PARTICLE_KINDS:
		var mix: Array[Color] = MiniGameFx.burst_mix(_particles(kind))
		assert_bool(mix.is_empty()).is_equal(kind != JourneyStyle.PARTICLES_CONFETTI)
	assert_bool(MiniGameFx.burst_mix(null).is_empty()).is_true()
	var style: JourneyStyle = _particles(JourneyStyle.PARTICLES_CONFETTI)
	var host: Control = auto_free(Control.new())
	add_child(host)
	MiniGameFx.burst(host, Vector2.ZERO, 0.5, style)
	var confetti: CPUParticles2D = _burst_in(host)
	assert_object(confetti.color_initial_ramp).is_not_null()
	# Something breaking is one colour, whatever the style throws.
	host.remove_child(confetti)
	confetti.free()
	MiniGameFx.scatter(host, Vector2.ZERO, UITheme.DANGER, style)
	assert_object(_burst_in(host).color_initial_ramp).is_null()


# Each colour of a mix has an equal share of the gradient, so each is as likely as the next.
func test_a_mix_gives_each_colour_an_equal_share() -> void:
	var mix: Gradient = MiniGameFx.colour_mix([Color.RED, Color.GREEN, Color.BLUE, Color.WHITE])
	assert_int(mix.get_point_count()).is_equal(4)
	assert_bool(mix.sample(0.1).is_equal_approx(Color.RED)).is_true()
	assert_bool(mix.sample(0.3).is_equal_approx(Color.GREEN)).is_true()
	assert_bool(mix.sample(0.6).is_equal_approx(Color.BLUE)).is_true()
	assert_bool(mix.sample(0.9).is_equal_approx(Color.WHITE)).is_true()


func test_smoke_swells_and_takes_the_colour_of_the_styles_edges() -> void:
	var style: JourneyStyle = _particles(JourneyStyle.PARTICLES_SMOKE)
	var colours: Array[Color] = MiniGameFx.burst_colours(style)
	assert_bool(colours[0].is_equal_approx(style.edge_light)).is_true()
	var host: Control = auto_free(Control.new())
	add_child(host)
	MiniGameFx.burst(host, Vector2.ZERO, 0.5, style)
	var smoke: CPUParticles2D = _burst_in(host)
	var swelling: Curve = smoke.scale_amount_curve
	assert_object(swelling).is_not_null()
	assert_bool(swelling.sample(1.0) > swelling.sample(0.0)).is_true()
	# It starts the size asked for and ends larger.
	var size: Array = MiniGameFx.PARTICLE_MOTION[JourneyStyle.PARTICLES_SMOKE]["size"]
	(
		assert_float(smoke.scale_amount_max * swelling.sample(0.0) * MiniGameFx.DOT_PIXELS)
		. is_equal_approx(float(size[1]), 0.01)
	)


# Snow and feathers turn slowly; everything else that tumbles keeps the usual spin.
func test_a_slow_turner_turns_slower_than_the_usual_tumble() -> void:
	for kind: String in [JourneyStyle.PARTICLES_SNOW, JourneyStyle.PARTICLES_FEATHERS]:
		var host: Control = auto_free(Control.new())
		add_child(host)
		MiniGameFx.burst(host, Vector2.ZERO, 0.5, _particles(kind))
		var thrown: CPUParticles2D = _burst_in(host)
		assert_bool(thrown.angular_velocity_max < MiniGameFx.TUMBLE_SPEED).is_true()
		assert_bool(thrown.angular_velocity_max > 0.0).is_true()


# ── The voices added later ───────────────────────────────────────────────────


# A voice shapes a sound only where it says so; the six older voices say nothing, so they sound as they did.
func test_only_the_newer_voices_shape_a_sound() -> void:
	for set_id: String in ["app", "low", "bright", "square", "soft", "high"]:
		assert_dict(UISound.shaping_of(set_id)).is_empty()
	for set_id: String in ["music_box", "bells", "arcade", "wooden", "organ", "pluck"]:
		var shaping: Dictionary = UISound.shaping_of(set_id)
		assert_bool(shaping.is_empty()).is_false()
		for part: String in shaping:
			assert_bool(UISound.VOICE_SHAPING.has(part)).is_true()
	assert_dict(UISound.shaping_of("kazoo")).is_empty()


# A recipe made in a voice carries the voice's shaping as a fifth part, after the four it always had.
func test_a_recipe_in_a_voice_carries_its_shaping() -> void:
	var made: Array = UISound.recipe_in_set([[440.0], 0.4, 0.3, "sine"], "bells")
	assert_int(made.size()).is_equal(5)
	assert_dict(made[4]).is_equal(UISound.shaping_of("bells"))
	assert_dict(UISound.recipe_in_set([[440.0], 0.4, 0.3, "sine"], "app")[4]).is_empty()


func _loudest(stream: AudioStreamWAV, from_share: float, to_share: float) -> int:
	var samples: int = stream.data.size() / 2
	var loudest: int = 0
	for index: int in range(int(samples * from_share), int(samples * to_share)):
		loudest = maxi(loudest, absi(stream.data.decode_s16(index * 2)))
	return loudest


# A pluck has all but gone by its second half; an organ note is still sounding there.
func test_a_voices_decay_decides_how_long_a_sound_rings() -> void:
	var note: Array = [[440.0], 0.4, 0.5, "sine"]
	var plucked: AudioStreamWAV = UISound._blip_from(UISound.recipe_in_set(note, "pluck"))
	var held: AudioStreamWAV = UISound._blip_from(UISound.recipe_in_set(note, "organ"))
	var plucked_tail: float = float(_loudest(plucked, 0.5, 1.0)) / _loudest(plucked, 0.0, 0.5)
	var held_tail: float = float(_loudest(held, 0.5, 1.0)) / _loudest(held, 0.0, 0.5)
	assert_bool(plucked_tail < 0.1).is_true()
	assert_bool(held_tail > plucked_tail * 3.0).is_true()


# An organ's soft start must not swallow a tick: a sound's attack is never more than a quarter of its length.
func test_a_slow_voice_still_lets_a_tick_be_heard() -> void:
	var tick: Array = UISound.recipe_in_set(UISound.GAME_BLIPS["dial_tick"], "organ")
	var stream: AudioStreamWAV = UISound._blip_from(tick)
	var wanted: float = float(tick[2]) * 32767.0
	assert_bool(_loudest(stream, 0.0, 1.0) > wanted * 0.2).is_true()


# Arcade holds a sound to a few levels of loudness, so its samples take only a handful of values.
func test_arcade_holds_a_sound_to_a_few_levels() -> void:
	var made: Array = UISound.recipe_in_set([[440.0], 0.2, 0.5, "sine"], "arcade")
	var stream: AudioStreamWAV = UISound._blip_from(made)
	var levels_seen: Dictionary = {}
	for index: int in stream.data.size() / 2:
		levels_seen[stream.data.decode_s16(index * 2)] = true
	var steps: int = int(UISound.SOUND_SETS["arcade"]["steps"])
	assert_bool(levels_seen.size() <= steps * 2 + 1).is_true()
	assert_bool(levels_seen.size() > 2).is_true()


# With no shaping, a sound is made exactly as it was before voices could shape one.
func test_a_sound_with_no_shaping_is_made_as_it_always_was() -> void:
	var written: Array = [[440.0, 660.0], 0.1, 0.4, "square"]
	var plain: AudioStreamWAV = UISound._blip_from(written)
	var in_the_apps_voice: AudioStreamWAV = UISound._blip_from(
		UISound.recipe_in_set(written, "app")
	)
	assert_bool(plain.data == in_the_apps_voice.data).is_true()


func test_the_presets_that_moved_have_their_new_voices() -> void:
	var moved: Dictionary = {
		JourneyStyle.PRESET_GIRLY: JourneyStyle.SOUNDS_MUSIC_BOX,
		JourneyStyle.PRESET_PASTEL: JourneyStyle.SOUNDS_MUSIC_BOX,
		JourneyStyle.PRESET_ROYAL: JourneyStyle.SOUNDS_BELLS,
		JourneyStyle.PRESET_WINTER: JourneyStyle.SOUNDS_BELLS,
		JourneyStyle.PRESET_CYBERPUNK: JourneyStyle.SOUNDS_ARCADE,
		JourneyStyle.PRESET_VAPORWAVE: JourneyStyle.SOUNDS_ARCADE,
		JourneyStyle.PRESET_TAVERN: JourneyStyle.SOUNDS_WOODEN,
		JourneyStyle.PRESET_GOTHIC: JourneyStyle.SOUNDS_ORGAN,
		JourneyStyle.PRESET_NOIR: JourneyStyle.SOUNDS_PLUCK,
	}
	for preset: String in moved:
		assert_str(str(JourneyStyle.PRESET_PARTS[preset][JourneyStyle.PART_SOUNDS])).is_equal(
			moved[preset]
		)
