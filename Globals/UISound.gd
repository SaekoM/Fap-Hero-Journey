extends Node

# ---------------------------------------------------------------------------
# UISound  (autoload)
#
# Lightweight UI feedback blips. The waveforms are SYNTHESIZED into in-memory
# AudioStreamWAV resources at startup — no audio files are shipped or imported.
# That fits the synthwave aesthetic (everything's a synth blip), avoids any
# asset/licensing management, and keeps every sound tweakable from code.
#
# Click is auto-wired to EVERY BaseButton in the app via the SceneTree's
# node_added signal, so buttons get sound with zero per-scene wiring — including
# ones built dynamically (the builder, modals, the shop, …). Screens can also
# call the semantic helpers (hover / confirm / back / error) at meaningful
# moments — hover is intentionally NOT auto-played (too chatty across button rows).
#
# Gated by SettingsService ui_sound_enabled / ui_sound_volume; call
# reload_settings() after the Options toggle changes them.
# ---------------------------------------------------------------------------

const MIX_RATE: int = 44100
const POOL_SIZE: int = 6  # concurrent one-shots before the pool round-robins
const PITCH_SCALE: float = 1.0  # 1.0 plays samples at natural pitch; <1 pitches every blip down
const PITCH_VARIATION: float = 0.08  # ±fraction of random pitch jitter per play, so repeats don't sound identical

# The opening's music (BootIntro), in A minor. It is made of three sounds, each rendered once in the
# background at launch: a low boom, a plucked bass note that is played higher for each step of a climb, and
# a chord. Every one carries an overtone an octave up, so the low notes are heard on small speakers too.
const OPENING_KEY_NOTE: float = 110.0  # A2
const OPENING_OVERTONE: Dictionary = {"overtone": 2.0, "overtone_level": 0.3}
# The boom: a note that falls an octave as it dies away. [notes, seconds, loudness, wave, shaping]
const OPENING_BOOM: Array = [
	[110.0, 98.0, 82.4, 73.4, 65.4, 61.7, 58.3, 55.0, 55.0, 55.0],
	1.0,
	0.8,
	"sine",
	{"decay": 4.0, "overtone": 2.0, "overtone_level": 0.3},
]
const OPENING_NOTE: Array = [
	[OPENING_KEY_NOTE],
	0.55,
	0.5,
	"triangle",
	{"decay": 5.0, "overtone": 2.0, "overtone_level": 0.3}
]
# The climb, as semitones above the key note: up the minor pentatonic scale for two octaves and a bit.
const OPENING_CLIMB: Array[int] = [0, 3, 5, 7, 10, 12, 15, 17, 19, 22, 24, 27]
# The chord the climb lands on, as semitones from the key note: A minor from a low A up, with the ninth on top.
const OPENING_CHORD: Array[int] = [-12, 0, 7, 12, 15, 19, 26]
const OPENING_CHORD_SECS: float = 1.8
const OPENING_CHORD_LOUDNESS: float = 0.85
const OPENING_CHORD_SHAPING: Dictionary = {"decay": 3.2, "overtone": 2.0, "overtone_level": 0.25}

# Real UI click sample. Loaded if present; otherwise the synth tick is used.
const CLICK_OGG_PATH: String = "res://assets/sfx/click.ogg"
# Storyboard dialogue-advance sample. Falls back to the click sound if missing.
const STORYBOARD_WAV_PATH: String = "res://assets/sfx/storyboard click.wav"
# Event samples (silent if a file is missing — they're all imported normally).
const ITEM_USE_WAV_PATH: String = "res://assets/sfx/item use.wav"
const JOURNEY_WAV_PATH: String = "res://assets/sfx/journey click.wav"
const START_JOURNEY_WAV_PATH: String = "res://assets/sfx/start journey click.wav"
const GAME_COMPLETE_WAV_PATH: String = "res://assets/sfx/game complete.wav"
const LATCH_OPEN_WAV_PATH: String = "res://assets/sfx/latch_open.wav"

var _streams: Dictionary = {}  # kind -> AudioStreamWAV
# The worker task that renders the opening's music. Kept so the app can wait for it on its way out: a task
# left running would go on calling into this node after it is freed.
var _opening_music_task: int = -1
# The mini-games' sounds in the other voices: set id -> {kind -> AudioStreamWAV}. A set is rendered the first time a
# game asks for it, off the main thread, and kept.
var _set_streams: Dictionary = {}
var _sets_being_rendered: Dictionary = {}  # set id -> true
var _game_sound_set: String = SOUND_SET_APP
# The recordings a journey's style plays in place of the app's sounds, by slot (use_journey_sounds). Empty
# outside a journey, and for a journey that brings none.
var _journey_sounds: Dictionary = {}
# How much louder or quieter than recorded each of those plays, in decibels, by slot: the level its author set.
var _journey_sound_trims_db: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0

# Instance-ids of buttons we've already wired, so a re-parented button isn't
# double-connected. Cleared per-button on tree_exited.
var _wired: Dictionary = {}

var _enabled: bool = true
var _volume_db: float = 0.0
# Game sounds have their own switch and volume (Options → GAME SOUNDS), apart from the UI blips.
var _game_enabled: bool = true
var _game_volume_db: float = 0.0

# Decibels added to a sound on top of its category's volume. The latch sample is one sharp transient: its
# peak is near full scale but it carries little energy, so it reads as quiet next to the other sounds.
const GAIN_DB: Dictionary = {"latch_open": 8.0}

# The sounds that belong to play rather than to menus: in-play events and mini-game feedback. Every other
# kind is a UI sound. Which switch and volume a sound obeys is decided by this list alone.
# The mini-games' synthesized sounds, each as [notes, seconds, loudness, wave] for _make_blip. For a noise wave, each
# "note" is a lowpass cutoff in Hz, so a falling list sounds like a thud and a steady high one like a hiss.
const GAME_BLIPS: Dictionary = {
	# Safe-Cracker. The tick is a very short, bright noise click so a fast spin stays crisp.
	"dial_tick": [[3200.0], 0.022, 0.75, "noise"],
	"dial_wrong": [[110.0, 98.0], 0.22, 0.32, "square"],
	"dial_open": [[392.0, 523.3, 784.0, 1046.5], 0.42, 0.34, "sine"],
	# Double or Nothing. The tick is a little duller than the dial's so the two games sound apart.
	"wheel_tick": [[2200.0], 0.02, 0.7, "noise"],
	"win_sting": [[523.3, 659.3, 784.0, 1046.5, 1318.5], 0.6, 0.34, "sine"],
	"bust_sting": [[392.0, 311.1, 233.1, 174.6], 0.65, 0.26, "saw"],
	"win_harmony": [[659.3, 784.0, 987.8, 1318.5, 1568.0], 0.6, 0.2, "sine"],
	"jackpot_sting": [[523.3, 659.3, 784.0, 1046.5, 1318.5, 1568.0, 2093.0], 1.1, 0.36, "sine"],
	"banked": [[784.0, 1046.5], 0.26, 0.3, "sine"],
	# Hold & Release.
	"gauge_creak": [[420.0, 300.0], 0.14, 0.55, "noise"],
	"gauge_near_miss": [[233.1, 207.7, 185.0, 155.6], 0.55, 0.22, "saw"],
	"gauge_burst": [[1800.0, 700.0, 300.0], 0.4, 0.85, "noise"],
	"gauge_pop": [[6000.0, 1500.0], 0.12, 0.95, "noise"],
	"gauge_shatter": [[7000.0, 5000.0, 3000.0], 0.5, 0.7, "noise"],
	"gauge_steam": [[4000.0, 3600.0, 3200.0], 0.9, 0.35, "noise"],
	"gauge_heartbreak": [[5000.0, 1200.0, 500.0], 0.4, 0.85, "noise"],
	"gauge_heartbeat": [[80.0, 55.0], 0.22, 0.8, "sine"],
	# Push Your Luck.
	"stack_clatter": [[5200.0, 2600.0, 4200.0, 1800.0], 0.5, 0.8, "noise"],
	"stack_spill": [[8000.0, 6500.0, 7500.0, 5500.0, 6000.0], 0.7, 0.55, "noise"],
	"stack_tumble": [[900.0, 400.0, 700.0, 300.0], 0.6, 0.9, "noise"],
	"stack_close_call": [[440.0, 659.3], 0.24, 0.26, "sine"],
	"gauge_shield_block": [[1760.0, 1318.5, 1046.5], 0.4, 0.3, "square"],
	# Echo. One short note, so a rhythm's beats stay apart even at its quickest.
	"echo_beat": [[659.3], 0.09, 0.42, "sine"],
	# The cover between two nodes (TransitionStyle.SOUND_OF_KIND), named by what the cover does: one sound as it
	# closes and a softer one, its notes the other way round, as it opens.
	"transition_sweep": [[700.0, 2600.0, 5200.0], 0.42, 0.34, "noise"],
	"transition_sweep_open": [[5200.0, 2600.0, 700.0], 0.42, 0.2, "noise"],
	"transition_swell": [[330.0, 220.0, 165.0, 110.0], 0.44, 0.2, "sine"],
	"transition_swell_open": [[110.0, 165.0, 220.0, 330.0], 0.44, 0.12, "sine"],
	"transition_grain": [[6000.0, 4200.0, 2800.0], 0.44, 0.27, "noise"],
	"transition_grain_open": [[2800.0, 4200.0, 6000.0], 0.44, 0.16, "noise"],
	"transition_drip": [[880.0, 660.0, 494.0, 330.0], 0.44, 0.17, "sine"],
	"transition_drip_open": [[330.0, 494.0, 660.0, 880.0], 0.44, 0.11, "sine"],
	"transition_crackle": [[7000.0, 2600.0, 6000.0, 2200.0, 4800.0, 1800.0], 0.46, 0.37, "noise"],
	"transition_crackle_open":
	[[1800.0, 4800.0, 2200.0, 6000.0, 2600.0, 7000.0], 0.46, 0.22, "noise"],
	"transition_glitch": [[220.0, 880.0, 110.0, 1760.0, 440.0], 0.3, 0.13, "square"],
	"transition_glitch_open": [[440.0, 1760.0, 110.0, 880.0, 220.0], 0.3, 0.08, "square"],
}

# A transition's sounds are named TRANSITION_SOUND + what the cover does (+ TRANSITION_OPENING as it opens). The
# silent one has no sound of the app's: only a journey's own TRANSITION recording is heard for it.
const TRANSITION_SOUND: String = "transition_"
const TRANSITION_OPENING: String = "_open"
const TRANSITION_SILENT: String = "silent"
# How much quieter a journey's own recording is played as the cover opens than as it closes.
const TRANSITION_OPENING_OWN_DB: float = -8.0

# The voices a mini-game's style can give those sounds (JourneyStyle.SOUND_SETS). Each changes how a sound is made,
# never what it says: a caller's pitch still applies on top, so a dial tick still rises as the dial warms.
#   pitch    multiplies every note of a pitched sound
#   noise    multiplies a noise sound's cutoffs: lower is duller
#   length   multiplies how long a sound rings
#   loudness multiplies its loudness
#   voice    the wave a plain sine becomes ("" keeps it); square, saw and noise sounds keep their own
# and, only where a voice has it (VOICE_SHAPING), how the sound is shaped as it is made:
#   decay     how fast it dies away: higher is a pluck or a knock, lower rings on
#   attack    seconds it takes to come up to full: longer is a soft start
#   overtone  a second, quieter tone this many times the pitch above it, and overtone_level how loud that is
#   steps     how many levels of loudness it is held to: few makes it crunch like an old console
const SOUND_SET_APP: String = "app"

# Which of a journey's own sounds stands in for each of the app's (JourneyStyle.SOUND_SLOTS). A sound not listed
# is always the app's. A tick keeps the pitch the game asks for, so a hint carried by pitch survives.
const WIN_HARMONY: String = "win_harmony"
const JOURNEY_SOUND_SLOTS: Dictionary = {
	"click": JourneyStyle.SOUND_CLICK,
	"hover": JourneyStyle.SOUND_HOVER,
	"storyboard": JourneyStyle.SOUND_STORY_LINE,
	"confirm": JourneyStyle.SOUND_CONFIRM,
	"back": JourneyStyle.SOUND_BACK,
	"win_sting": JourneyStyle.SOUND_WIN,
	WIN_HARMONY: JourneyStyle.SOUND_WIN,
	"jackpot_sting": JourneyStyle.SOUND_WIN,
	"bust_sting": JourneyStyle.SOUND_LOSE,
	"dial_wrong": JourneyStyle.SOUND_LOSE,
	"dial_tick": JourneyStyle.SOUND_TICK,
	"wheel_tick": JourneyStyle.SOUND_TICK,
	"transition_sweep": JourneyStyle.SOUND_TRANSITION,
	"transition_sweep_open": JourneyStyle.SOUND_TRANSITION,
	"transition_swell": JourneyStyle.SOUND_TRANSITION,
	"transition_swell_open": JourneyStyle.SOUND_TRANSITION,
	"transition_grain": JourneyStyle.SOUND_TRANSITION,
	"transition_grain_open": JourneyStyle.SOUND_TRANSITION,
	"transition_drip": JourneyStyle.SOUND_TRANSITION,
	"transition_drip_open": JourneyStyle.SOUND_TRANSITION,
	"transition_crackle": JourneyStyle.SOUND_TRANSITION,
	"transition_crackle_open": JourneyStyle.SOUND_TRANSITION,
	"transition_glitch": JourneyStyle.SOUND_TRANSITION,
	"transition_glitch_open": JourneyStyle.SOUND_TRANSITION,
	"transition_silent": JourneyStyle.SOUND_TRANSITION,
	"transition_silent_open": JourneyStyle.SOUND_TRANSITION,
}
const SOUND_SETS: Dictionary = {
	"app": {"pitch": 1.0, "noise": 1.0, "length": 1.0, "loudness": 1.0, "voice": ""},
	"low": {"pitch": 0.5, "noise": 0.6, "length": 0.8, "loudness": 1.0, "voice": ""},
	"bright": {"pitch": 1.0, "noise": 1.2, "length": 1.3, "loudness": 0.7, "voice": "saw"},
	"square": {"pitch": 2.0, "noise": 1.3, "length": 0.9, "loudness": 0.6, "voice": "square"},
	"soft": {"pitch": 1.0, "noise": 0.5, "length": 0.9, "loudness": 0.75, "voice": ""},
	"high": {"pitch": 2.0, "noise": 1.3, "length": 1.5, "loudness": 0.9, "voice": ""},
	# High, quick to fade, with a ringing tone a twelfth above.
	"music_box":
	{
		"pitch": 2.0,
		"noise": 1.4,
		"length": 1.1,
		"loudness": 0.8,
		"voice": "",
		"decay": 6.0,
		"overtone": 3.0,
		"overtone_level": 0.3,
	},
	# Slow to fade, with the clang of a tone that is not quite in tune with it.
	"bells":
	{
		"pitch": 1.0,
		"noise": 1.2,
		"length": 1.9,
		"loudness": 0.75,
		"voice": "",
		"decay": 2.2,
		"overtone": 2.76,
		"overtone_level": 0.45,
	},
	# A square wave held to a few levels of loudness, like an old console.
	"arcade":
	{
		"pitch": 1.0,
		"noise": 0.9,
		"length": 0.8,
		"loudness": 0.55,
		"voice": "square",
		"decay": 2.5,
		"steps": 5,
	},
	# A short, dull knock.
	"wooden":
	{
		"pitch": 0.75,
		"noise": 0.45,
		"length": 0.5,
		"loudness": 1.0,
		"voice": "triangle",
		"decay": 9.0,
	},
	# A soft start, held, with the octave stacked on top.
	"organ":
	{
		"pitch": 1.0,
		"noise": 0.7,
		"length": 1.3,
		"loudness": 0.6,
		"voice": "",
		"attack": 0.03,
		"decay": 1.2,
		"overtone": 2.0,
		"overtone_level": 0.5,
	},
	# A sharp saw that dies at once.
	"pluck":
	{"pitch": 1.0, "noise": 1.1, "length": 0.7, "loudness": 0.6, "voice": "saw", "decay": 8.0},
}
# What a voice may say about how a sound is shaped, and what each is when it says nothing: the shape every sound
# had before voices could change it.
const VOICE_SHAPING: Dictionary = {
	"decay": 3.5,
	"attack": 0.003,
	"overtone": 0.0,
	"overtone_level": 0.0,
	"steps": 0,
}
# A sound's attack is never more than this share of its length, so a slow voice can't swallow a tick whole.
const LONGEST_ATTACK_SHARE: float = 0.25

const GAME_SOUNDS: Array[String] = [
	"item_use",
	"game_complete",
	"dial_tick",
	"dial_wrong",
	"dial_open",
	"latch_open",
	"wheel_tick",
	"win_sting",
	"win_harmony",
	"jackpot_sting",
	"banked",
	"bust_sting",
	"gauge_creak",
	"gauge_near_miss",
	"gauge_burst",
	"gauge_pop",
	"gauge_shatter",
	"gauge_steam",
	"gauge_heartbreak",
	"gauge_heartbeat",
	"stack_clatter",
	"stack_spill",
	"stack_tumble",
	"stack_close_call",
	"gauge_shield_block",
	"echo_beat",
	"transition_sweep",
	"transition_sweep_open",
	"transition_swell",
	"transition_swell_open",
	"transition_grain",
	"transition_grain_open",
	"transition_drip",
	"transition_drip_open",
	"transition_crackle",
	"transition_crackle_open",
	"transition_glitch",
	"transition_glitch_open",
	"transition_silent",
	"transition_silent_open",
]


func _ready() -> void:
	# Survive the game pause (boss intro, shops, options) so menu clicks during a
	# paused round still sound.
	process_mode = Node.PROCESS_MODE_ALWAYS

	_build_streams()
	_opening_music_task = WorkerThreadPool.add_task(_render_opening_music)
	for i in POOL_SIZE:
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)

	reload_settings()

	# Wire every button — those already in the tree, and all future ones.
	get_tree().node_added.connect(_on_node_added)
	_wire_existing(get_tree().root)


# Re-read the enabled / volume settings (call after the Options control changes).
func reload_settings() -> void:
	_enabled = SettingsService.get_ui_sound_enabled()
	_volume_db = linear_to_db(clampf(SettingsService.get_ui_sound_volume(), 0.0001, 1.0))
	_game_enabled = SettingsService.get_game_sound_enabled()
	_game_volume_db = linear_to_db(clampf(SettingsService.get_game_sound_volume(), 0.0001, 1.0))


# ── Public play API ──────────────────────────────────────────────────────────


func click() -> void:
	_play("click")


func storyboard() -> void:
	_play("storyboard")


func item_use() -> void:
	_play("item_use")


func journey() -> void:
	_play("journey")


func start_journey() -> void:
	_play("start_journey")


func game_complete() -> void:
	_play("game_complete")


func hover() -> void:
	_play("hover")


# The opening's music (BootIntro). The boom as the gem drops onto the script.
func opening_drop() -> void:
	_play_unjittered("opening_boom", PITCH_SCALE)


# A bass note as the gem passes an action: `ride_part` is how far through the script it is, 0..1, and the
# notes climb the scale as it goes.
func opening_note(ride_part: float) -> void:
	var last_step: int = OPENING_CLIMB.size() - 1
	var step: int = clampi(floori(ride_part * OPENING_CLIMB.size()), 0, last_step)
	_play_unjittered("opening_note", PITCH_SCALE * _semitones_up(OPENING_CLIMB[step]))


# The chord, over the boom, as the gem lands on START.
func opening_arrive() -> void:
	_play_unjittered("opening_chord", PITCH_SCALE)
	_play_unjittered("opening_boom", PITCH_SCALE)


# How much faster a sound is played to sound `semitones` higher (slower, for a negative number).
func _semitones_up(semitones: int) -> float:
	return pow(2.0, semitones / 12.0)


# Runs on a worker thread: the opening's music is several seconds of sound, too much to make while the app
# starts. The boom and the note come first, because the opening needs them first.
# An app closed in its first half second is still rendering the opening's music: it waits for that to end.
func _exit_tree() -> void:
	if _opening_music_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_opening_music_task)
		_opening_music_task = -1


func _render_opening_music() -> void:
	_keep_opening_sound.call_deferred("opening_boom", _blip_from(OPENING_BOOM))
	_keep_opening_sound.call_deferred("opening_note", _blip_from(OPENING_NOTE))
	var chord_notes: Array[float] = []
	for semitones: int in OPENING_CHORD:
		chord_notes.append(OPENING_KEY_NOTE * _semitones_up(semitones))
	_keep_opening_sound.call_deferred(
		"opening_chord",
		_make_chord(
			chord_notes,
			OPENING_CHORD_SECS,
			OPENING_CHORD_LOUDNESS,
			"triangle",
			OPENING_CHORD_SHAPING
		)
	)


func _keep_opening_sound(kind: String, stream: AudioStreamWAV) -> void:
	_streams[kind] = stream


func confirm() -> void:
	_play("confirm")


func back() -> void:
	_play("back")


func error() -> void:
	_play("error")


# ── Mini-game sounds ──────────────────────────────────────────────────────────


# The voice the mini-games' sounds play in from now on: a game sets its style's as it opens, and the app's own as it
# closes. A voice not heard before is rendered in the background, and the app's own plays until it is ready, which
# is well before a game's intro has been read.
func use_game_sound_set(set_id: String) -> void:
	_game_sound_set = set_id if SOUND_SETS.has(set_id) else SOUND_SET_APP
	prepare_voice(_game_sound_set)


# Renders the voice `set_id` in the background if it has not been heard before, without making it the voice in
# use. The app's own needs no rendering, and a voice that doesn't exist is the app's own.
func prepare_voice(set_id: String) -> void:
	if set_id == SOUND_SET_APP or not SOUND_SETS.has(set_id):
		return
	if _set_streams.has(set_id) or _sets_being_rendered.has(set_id):
		return
	_sets_being_rendered[set_id] = true
	WorkerThreadPool.add_task(_render_sound_set.bind(set_id))


func use_the_apps_own_game_sounds() -> void:
	use_game_sound_set(SOUND_SET_APP)


# How `recipe` ([notes, seconds, loudness, wave]) is made in the voice `set_id`. The app's own, or a voice that
# doesn't exist, is the recipe as it stands.
static func recipe_in_set(recipe: Array, set_id: String) -> Array:
	var voice: Dictionary = SOUND_SETS.get(set_id, SOUND_SETS[SOUND_SET_APP])
	var wave: String = str(recipe[3])
	var note_scale: float = float(voice["noise"]) if wave == "noise" else float(voice["pitch"])
	var notes: Array = []
	for note: Variant in recipe[0]:
		notes.append(float(note) * note_scale)
	if wave == "sine" and str(voice["voice"]) != "":
		wave = str(voice["voice"])
	return [
		notes,
		float(recipe[1]) * float(voice["length"]),
		float(recipe[2]) * float(voice["loudness"]),
		wave,
		shaping_of(set_id),
	]


# How the voice `set_id` shapes a sound as it is made: only what it sets differently from VOICE_SHAPING. Empty for
# the app's own, for a voice that leaves the shape alone, and for one that doesn't exist.
static func shaping_of(set_id: String) -> Dictionary:
	var voice: Dictionary = SOUND_SETS.get(set_id, {})
	var shaping: Dictionary = {}
	for part: String in VOICE_SHAPING:
		if voice.has(part):
			shaping[part] = voice[part]
	return shaping


# Every mini-game sound in the voice `set_id`: kind -> stream.
func build_sound_set(set_id: String) -> Dictionary:
	var streams: Dictionary = {}
	for kind: String in GAME_BLIPS:
		streams[kind] = _blip_from(recipe_in_set(GAME_BLIPS[kind], set_id))
	return streams


# Runs on a worker thread.
func _render_sound_set(set_id: String) -> void:
	_keep_sound_set.call_deferred(set_id, build_sound_set(set_id))


func _keep_sound_set(set_id: String, streams: Dictionary) -> void:
	_set_streams[set_id] = streams
	_sets_being_rendered.erase(set_id)


func _blip_from(recipe: Array) -> AudioStreamWAV:
	# A recipe as written has four parts; one made in a voice has the voice's shaping as a fifth.
	var shaping: Dictionary = recipe[4] if recipe.size() > 4 else {}
	return _make_blip(recipe[0], float(recipe[1]), float(recipe[2]), str(recipe[3]), shaping)


# The stream for `kind` right now: the voice's if it has one ready, otherwise the app's own. `voice` is the voice
# to play it in; "" is the one in use (use_game_sound_set).
func _stream_for(kind: String, voice: String = "") -> AudioStream:
	var in_voice: Dictionary = _set_streams.get(voice if voice != "" else _game_sound_set, {})
	return in_voice.get(kind, _streams.get(kind))


# Game sounds (see GAME_SOUNDS): Safe-Cracker's dial tick is the hint a player hears when the warmth meter
# is off. The tick plays at the pitch it is given, with no random jitter, because its pitch IS the
# information.


# One notch of the dial. `pitch` rises as the dial nears the number (MiniGameScreen maps warmth to it).
func dial_tick(pitch: float) -> void:
	_play_unjittered("dial_tick", pitch)


# A try on the wrong number: a dull, low thunk.
func dial_wrong() -> void:
	_play_unjittered("dial_wrong", 1.0)


# A mechanical clunk resolving up into a chime: the cue for switching game sounds on, and the latch's stand-in
# if its sample is missing.
func dial_open() -> void:
	_play_unjittered("dial_open", 1.0)


# A lock giving way: a Safe-Cracker number opened.
func latch_open() -> void:
	_play_unjittered("latch_open", 1.0)


# Double or Nothing's wheel passing a slice under the pointer. `pitch` falls as the wheel slows.
func wheel_tick(pitch: float) -> void:
	_play_unjittered("wheel_tick", pitch)


# The wheel landed on WIN: a rising flourish. `pitch` climbs with the rung reached, and a `full` win (a
# high rung) layers a harmony over it, so rung 4 sounds bigger than rung 1.
func win_sting(pitch: float, full: bool) -> void:
	_play_unjittered("win_sting", pitch)
	if full:
		_play_unjittered("win_harmony", pitch)


# The top rung: a long, bright run of its own.
func jackpot_sting() -> void:
	_play_unjittered("jackpot_sting", 1.0)


# Cashing out: a short two-note "banked" chime — pleased, not triumphant.
func banked() -> void:
	_play_unjittered("banked", 1.0)


# The wheel landed on BUST: a falling drop.
func bust_sting() -> void:
	_play_unjittered("bust_sting", 1.0)


# Hold & Release's gauge nearing its limit: a dull strain, rising in `pitch` as it gets closer.
func gauge_creak(pitch: float) -> void:
	_play_unjittered("gauge_creak", pitch)


# Let go just past the limit: a short falling groan.
func gauge_near_miss() -> void:
	_play_unjittered("gauge_near_miss", 1.0)


# The ways a full gauge fails, one per container.
func gauge_burst() -> void:
	_play_unjittered("gauge_burst", 1.0)


func gauge_pop() -> void:
	_play_unjittered("gauge_pop", 1.0)


func gauge_shatter() -> void:
	_play_unjittered("gauge_shatter", 1.0)


func gauge_steam() -> void:
	_play_unjittered("gauge_steam", 1.0)


# The heart's warning, in place of the creak.
func gauge_heartbeat(pitch: float) -> void:
	_play_unjittered("gauge_heartbeat", pitch)


func gauge_heartbreak() -> void:
	_play_unjittered("gauge_heartbreak", 1.0)


# The ways Push Your Luck's stack comes down, one per look.
func stack_clatter() -> void:
	_play_unjittered("stack_clatter", 1.0)


func stack_spill() -> void:
	_play_unjittered("stack_spill", 1.0)


func stack_tumble() -> void:
	_play_unjittered("stack_tumble", 1.0)


# Surviving a risky push: a quick, relieved rise.
func stack_close_call() -> void:
	_play_unjittered("stack_close_call", 1.0)


# A shield taking a trap: a hard knock that rings off.
func gauge_shield_block() -> void:
	_play_unjittered("gauge_shield_block", 1.0)


# One beat of an Echo rhythm. The rhythm plays at one `pitch` and the player's own taps at another, so the two
# are told apart by ear.
func echo_beat(pitch: float) -> void:
	_play_unjittered("echo_beat", pitch)


# The cover between two nodes closing or, softer, opening (TransitionStyle.play_sound). `cover_sound` is what the
# cover does (TransitionStyle.SOUNDS), or TRANSITION_SILENT for a cover with no sound of the app's. `voice` is the
# voice of the style the cover is dressed in, which outside a mini-game is not the voice in use. A journey's own
# TRANSITION recording stands in for any of them, played quieter as the cover opens.
func transition(cover_sound: String, voice: String, opening: bool) -> void:
	prepare_voice(voice)
	var kind: String = TRANSITION_SOUND + cover_sound + (TRANSITION_OPENING if opening else "")
	_start(kind, 1.0, voice, TRANSITION_OPENING_OWN_DB if opening else 0.0)


# ── A journey's own sounds ───────────────────────────────────────────────────


# Plays the journey's own recordings in place of the app's sounds, slot by slot (JourneyStyle.SOUND_SLOTS).
# `paths` is {slot: file}; a slot with no file, or one that can't be read or runs too long, keeps the app's.
# `levels` is {slot: percent} for the recordings whose author set a level; the rest play as recorded.
func use_journey_sounds(paths: Dictionary, levels: Dictionary = {}) -> void:
	_journey_sounds = {}
	_journey_sound_trims_db = {}
	for slot: String in paths:
		var recording: AudioStream = StyleFiles.sound(str(paths[slot]))
		if recording != null and recording.get_length() <= JourneyStyle.LONGEST_OWN_SOUND_SECS:
			_journey_sounds[slot] = recording
			var level: int = int(levels.get(slot, JourneyStyle.DEFAULT_OWN_SOUND_LEVEL))
			_journey_sound_trims_db[slot] = JourneyStyle.own_sound_level_db(level)


# Goes back to the app's own sounds: on leaving a journey.
func use_the_apps_own_sounds() -> void:
	_journey_sounds = {}
	_journey_sound_trims_db = {}


# The journey's recording that stands in for the app's sound `kind`, or null when it has none.
func journey_sound_for(kind: String) -> AudioStream:
	return _journey_sounds.get(JOURNEY_SOUND_SLOTS.get(kind, ""))


func _play_unjittered(kind: String, pitch: float) -> void:
	_start(kind, pitch)


func _play(kind: String) -> void:
	_start(kind, PITCH_SCALE * randf_range(1.0 - PITCH_VARIATION, 1.0 + PITCH_VARIATION))


# Plays `kind` at `pitch`, under the switch and volume of its category (game or UI). `voice` is the voice a game
# sound is played in ("" is the one in use), and `own_trim_db` a trim for a journey's own recording of it.
func _start(kind: String, pitch: float, voice: String = "", own_trim_db: float = 0.0) -> void:
	var is_game: bool = kind in GAME_SOUNDS
	if not (_game_enabled if is_game else _enabled):
		return
	var stream: AudioStream = _stream_for(kind, voice) if is_game else _streams.get(kind)
	var own: AudioStream = journey_sound_for(kind)
	if own != null:
		# The harmony laid over a big win belongs to the app's sting, not to a recording.
		if kind == WIN_HARMONY:
			return
		stream = own
	if stream == null:
		return
	var p: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = stream
	# The app's own sounds each have a trim of their own. A recording plays at the level its author set, which
	# is as it was made unless they changed it.
	var trim_db: float = float(GAIN_DB.get(kind, 0.0))
	if own != null:
		var slot: String = str(JOURNEY_SOUND_SLOTS.get(kind, ""))
		trim_db = own_trim_db + float(_journey_sound_trims_db.get(slot, 0.0))
	p.volume_db = (_game_volume_db if is_game else _volume_db) + trim_db
	p.pitch_scale = pitch
	p.play()


# ── Global button wiring ──────────────────────────────────────────────────────


func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		_wire_button(node)


func _wire_existing(root: Node) -> void:
	for child in root.get_children():
		if child is BaseButton:
			_wire_button(child)
		_wire_existing(child)


func _wire_button(btn: BaseButton) -> void:
	var id: int = btn.get_instance_id()
	if _wired.has(id):
		return
	_wired[id] = true
	# ONE_SHOT because tree_exited also fires on a REPARENT (remove_child +
	# add_child) — the button then comes back through _on_node_added and gets
	# re-wired, so the eviction hook must not accumulate one lambda per move.
	btn.tree_exited.connect(func() -> void: _wired.erase(id), CONNECT_ONE_SHOT)
	# Muted buttons play their own custom sound at the call site (e.g. Play /
	# Resume play start_journey on embark), so skip the default click here.
	if btn.has_meta("ui_sound_muted") and bool(btn.get_meta("ui_sound_muted")):
		return
	# `pressed` fires on enabled buttons only, so disabled controls stay silent.
	# (hover() stays available for screens that want it explicitly.) The signal
	# connection SURVIVES a reparent while the _wired guard resets with it, so
	# re-wires must check before connecting.
	if not btn.pressed.is_connected(click):
		btn.pressed.connect(click)


# Stops a button from auto-playing the default click — for buttons that trigger a
# custom or deferred sound themselves. Works whether called before or after the
# button was wired (disconnects an existing click hookup if present).
func mute_button(btn: BaseButton) -> void:
	if btn == null:
		return
	btn.set_meta("ui_sound_muted", true)
	if btn.pressed.is_connected(click):
		btn.pressed.disconnect(click)


# Loads an AudioStream resource if it exists and imported cleanly, else null.
func _load_stream(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	return res if res is AudioStream else null


# ── Synthesis ─────────────────────────────────────────────────────────────────


func _build_streams() -> void:
	# Each blip is a short tone (or note sequence) with a quick attack + decay.
	# Frequencies are musical so they read as intentional, not beeps. Hover is
	# quiet so a mouse sweep across a button row stays unobtrusive.
	_streams["hover"] = _make_blip([1046.5], 0.045, 0.14, "sine")
	# Click: prefer the real sample at CLICK_OGG_PATH; fall back to the synth noise
	# tick when it's missing or not yet imported (so the app always has UI sound).
	var click_sample: AudioStream = _load_stream(CLICK_OGG_PATH)
	if click_sample != null:
		_streams["click"] = click_sample
	else:
		_streams["click"] = _make_blip([2500.0], 0.032, 0.85, "noise")

	# Storyboard dialogue advance — its own sample, else reuse the click.
	var story_sample: AudioStream = _load_stream(STORYBOARD_WAV_PATH)
	_streams["storyboard"] = story_sample if story_sample != null else _streams["click"]

	# Event samples (no fallback — a missing one is simply silent).
	_streams["item_use"] = _load_stream(ITEM_USE_WAV_PATH)
	_streams["journey"] = _load_stream(JOURNEY_WAV_PATH)
	_streams["start_journey"] = _load_stream(START_JOURNEY_WAV_PATH)
	_streams["game_complete"] = _load_stream(GAME_COMPLETE_WAV_PATH)
	_streams["confirm"] = _make_blip([659.3, 987.8, 1318.5], 0.16, 0.30, "sine")
	_streams["back"] = _make_blip([659.3, 440.0], 0.12, 0.28, "sine")
	_streams["error"] = _make_blip([196.0, 185.0], 0.20, 0.30, "square")
	# The mini-games' own sounds, in the app's own voice. A game's style may ask for another (use_game_sound_set).
	for kind: String in GAME_BLIPS:
		_streams[kind] = _blip_from(GAME_BLIPS[kind])
	var latch_sample: AudioStream = _load_stream(LATCH_OPEN_WAV_PATH)
	_streams["latch_open"] = latch_sample if latch_sample != null else _streams["dial_open"]


# Several notes sounding together, as one sound: each is made as a sound of its own, and they are added up.
# `amp` is the loudness of them all together.
func _make_chord(
	notes: Array[float], duration: float, amp: float, wave: String, shaping: Dictionary = {}
) -> AudioStreamWAV:
	var voices: Array[PackedByteArray] = []
	for note: float in notes:
		voices.append(_make_blip([note], duration, amp / notes.size(), wave, shaping).data)
	var mixed: PackedByteArray = voices[0].duplicate()
	for at_byte: int in range(0, mixed.size(), 2):
		var sample: int = 0
		for voice: PackedByteArray in voices:
			sample += voice.decode_s16(at_byte)
		mixed.encode_s16(at_byte, clampi(sample, -32768, 32767))
	var chord: AudioStreamWAV = AudioStreamWAV.new()
	chord.format = AudioStreamWAV.FORMAT_16_BITS
	chord.mix_rate = MIX_RATE
	chord.stereo = false
	chord.data = mixed
	return chord


# Renders `notes` (played in equal time slices) into a mono 16-bit AudioStreamWAV.
# Phase is integrated continuously across note changes so segment boundaries don't
# click; a 3 ms attack + exponential decay shapes the whole blip.
# `shaping` is what a voice sets differently from VOICE_SHAPING; with none, a blip is made as it always was.
func _make_blip(
	notes: Array, duration: float, amp: float, wave: String, shaping: Dictionary = {}
) -> AudioStreamWAV:
	var n: int = int(duration * MIX_RATE)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)

	var phase: float = 0.0
	var lp: float = 0.0  # one-pole lowpass state (used by the "noise" wave)
	var seg: int = maxi(notes.size(), 1)
	var attack: float = minf(
		float(shaping.get("attack", VOICE_SHAPING["attack"])), duration * LONGEST_ATTACK_SHARE
	)
	var decay: float = float(shaping.get("decay", VOICE_SHAPING["decay"]))
	var overtone: float = float(shaping.get("overtone", VOICE_SHAPING["overtone"]))
	var overtone_level: float = float(
		shaping.get("overtone_level", VOICE_SHAPING["overtone_level"])
	)
	var steps: int = int(shaping.get("steps", VOICE_SHAPING["steps"]))
	var overtone_phase: float = 0.0
	# Its own generator, because a sound set is rendered on a worker thread.
	var noise: RandomNumberGenerator = RandomNumberGenerator.new()
	noise.randomize()

	for i in n:
		var note_idx: int = clampi(int((float(i) / float(n)) * seg), 0, seg - 1)
		var freq: float = float(notes[note_idx])
		phase += TAU * freq / float(MIX_RATE)

		var s: float = 0.0
		match wave:
			"square":
				s = 1.0 if sin(phase) >= 0.0 else -1.0
			"saw":
				s = fmod(phase / TAU, 1.0) * 2.0 - 1.0
			"noise":
				# Neutral tick: white noise through a one-pole lowpass. For this
				# wave the "note" is the cutoff in Hz — lower = duller/softer.
				var alpha: float = clampf(1.0 - exp(-TAU * freq / float(MIX_RATE)), 0.0, 1.0)
				lp += alpha * (noise.randf_range(-1.0, 1.0) - lp)
				s = lp
			"triangle":
				s = asin(sin(phase)) * 2.0 / PI
			_:
				s = sin(phase)
		# A voice's overtone rings over any pitched sound. Noise has no pitch for it to sit above.
		if overtone_level > 0.0 and wave != "noise":
			overtone_phase += TAU * freq * overtone / float(MIX_RATE)
			s = (s + overtone_level * sin(overtone_phase)) / (1.0 + overtone_level)

		var tt: float = float(i) / float(MIX_RATE)
		var env: float
		if tt < attack:
			env = tt / attack
		else:
			env = exp(-decay * (tt - attack) / maxf(duration - attack, 0.0001))

		# Held to steps of the sound's own loudness, not of full scale, so a quiet sound crunches too where it
		# would otherwise be rounded away to nothing.
		var shaped: float = s * env
		if steps > 0:
			shaped = roundf(shaped * steps) / steps
		var v: int = int(round(clampf(shaped * amp, -1.0, 1.0) * 32767.0))
		data[i * 2] = v & 0xFF
		data[i * 2 + 1] = (v >> 8) & 0xFF

	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream
