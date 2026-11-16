extends GdUnitTestSuite

# What a mini-game's style gives its celebrations and its sounds: the particles a burst throws (MiniGameFx) and the
# voice its synthesized sounds are made in (UISound's sound sets). How either looks or sounds can only be judged in
# play, so this covers the rules around them.


func _particles(kind: String, palette: String = MiniGameStyle.PRESET_STONE) -> MiniGameStyle:
	return MiniGameStyle.resolve(
		{"preset": MiniGameStyle.PRESET_CUSTOM, "palette": palette, "particles": kind},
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
	for kind: String in MiniGameStyle.PARTICLE_KINDS:
		assert_bool(MiniGameFx.PARTICLE_MOTION.has(kind)).is_true()
		var motion: Dictionary = MiniGameFx.PARTICLE_MOTION[kind]
		for part: String in ["gravity", "speed", "spread", "lifetime", "size", "round", "tumbling"]:
			assert_bool(motion.has(part)).is_true()
		assert_int((motion["speed"] as Array).size()).is_equal(3)
		assert_int((motion["size"] as Array).size()).is_equal(2)


func test_a_burst_with_no_style_throws_sparks() -> void:
	assert_str(MiniGameFx.particle_kind(null)).is_equal(MiniGameStyle.PARTICLES_SPARKS)
	var colours: Array[Color] = MiniGameFx.burst_colours(null)
	assert_bool(colours[0].is_equal_approx(UITheme.AMBER)).is_true()
	assert_bool(colours[1].is_equal_approx(Color(UITheme.MINIGAME, 0.0))).is_true()


# The app's own burst keeps its amber and periwinkle even in a game with an accent of its own, as it always has.
func test_the_apps_own_burst_ignores_a_games_accent() -> void:
	var style: MiniGameStyle = MiniGameStyle.app_style({"accent_color": "#ff0000"})
	var colours: Array[Color] = MiniGameFx.burst_colours(style)
	assert_bool(colours[0].is_equal_approx(UITheme.AMBER)).is_true()
	assert_bool(colours[1].is_equal_approx(Color(UITheme.MINIGAME, 0.0))).is_true()


func test_a_styled_burst_runs_from_the_glow_to_the_accent() -> void:
	var style: MiniGameStyle = _particles(MiniGameStyle.PARTICLES_PETALS)
	var colours: Array[Color] = MiniGameFx.burst_colours(style)
	assert_bool(colours[0].is_equal_approx(style.glow)).is_true()
	assert_bool(colours[1].is_equal_approx(Color(style.accent, 0.0))).is_true()


func test_embers_are_fire_on_any_palette() -> void:
	for palette: String in [MiniGameStyle.PRESET_GLASS, MiniGameStyle.PRESET_PAPER]:
		var colours: Array[Color] = MiniGameFx.burst_colours(
			_particles(MiniGameStyle.PARTICLES_EMBERS, palette)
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
	var style: MiniGameStyle = _particles(MiniGameStyle.PARTICLES_SHARDS)
	MiniGameFx.burst(host, Vector2.ZERO, 0.0, style)
	var small: CPUParticles2D = _burst_in(host)
	host.remove_child(small)
	MiniGameFx.burst(host, Vector2.ZERO, 1.0, style)
	var big: CPUParticles2D = _burst_in(host)
	assert_bool(big.amount > small.amount).is_true()
	assert_bool(big.initial_velocity_max > small.initial_velocity_max).is_true()
	small.free()


# A round particle is a soft dot of DOT_PIXELS, so its scale is a share of that and it comes out the size asked for.
func test_round_particles_come_out_the_size_asked_for() -> void:
	var host: Control = auto_free(Control.new())
	add_child(host)
	MiniGameFx.burst(host, Vector2.ZERO, 1.0, _particles(MiniGameStyle.PARTICLES_BUBBLES))
	var bubbles: CPUParticles2D = _burst_in(host)
	var size: Array = MiniGameFx.PARTICLE_MOTION[MiniGameStyle.PARTICLES_BUBBLES]["size"]
	assert_object(bubbles.texture).is_not_null()
	assert_float(bubbles.scale_amount_max * MiniGameFx.DOT_PIXELS).is_equal_approx(
		float(size[1]), 0.001
	)
	assert_bool(bubbles.gravity.y < 0.0).is_true()


func test_every_kind_of_particle_bursts_and_scatters() -> void:
	for kind: String in MiniGameStyle.PARTICLE_KINDS:
		var host: Control = auto_free(Control.new())
		add_child(host)
		var style: MiniGameStyle = _particles(kind)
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
	for set_id: String in MiniGameStyle.SOUND_SETS:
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
