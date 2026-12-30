class_name JourneyData
extends RefCounted

# ---------------------------------------------------------------------------
# JourneyData
# Pure-data helpers for the journey-builder model. No UI. Stateless static-
# style methods that take and return plain Dictionaries / Arrays.
#
# The "model" is a flat Array of item dicts where each item is one of:
#   { type: "round",      name, funscript_path, video_path, coins }
#   { type: "shop",       title, mode, count, items, price_multiplier }
#   { type: "storyboard", coins, image, lines }
#   { type: "fork",       title, description, paths: [ {name, description, image_path, items: [...]} ] }
# Nested forks are stored inside a path's `items` array (recursive).
#
# Used by JourneyBuilder.gd via class-name calls:
#   JourneyData.parse_journey(j)            – inflate from saved JSON dict
#   JourneyData.validate(items, name)       – returns "" or first error
#   JourneyData.find_video_in_round(folder) – first video file in a folder
# ---------------------------------------------------------------------------

const DIFFICULTIES: Array = ["Easy", "Medium", "Hard", "Very Hard", "Extreme", "Impossible"]
# Difficulty names a journey may already be stored under → what they are called now. The name is
# the stored value, so renaming one without this would drop every journey using it back to Easy.
const DIFFICULTY_RENAMES: Dictionary = {"Insane": "Impossible"}

const VIDEO_EXTENSIONS: Array[String] = ["mp4", "m4v", "mkv", "avi", "mov", "wmv", "webm"]
const FUNSCRIPT_EXTENSIONS: Array[String] = ["funscript", "json"]
const IMAGE_EXTENSIONS: Array[String] = ["png", "jpg", "jpeg", "webp", "gif"]

# What the IN-GAME image slots accept (boss image, storyboard default + speaker, fork card): stills
# plus anything the builder can bake to a looping H.264. Past the input filter there's no
# difference — a GIF is converted to exactly what an .mp4 already is.
#
# Deliberately NOT merged into IMAGE_EXTENSIONS: that list also drives the journey COVER and the
# canvas / side-panel drop handlers, where a dropped .mp4 already means "bulk-import rounds"
# (VIDEO_EXTENSIONS). Adding video there would make those drops ambiguous. The cover stays on
# IMAGE_EXTENSIONS: dropping a movie on it is far likelier a slip than intent.
const ANIMATED_IMAGE_EXTENSIONS: Array[String] = [
	"png", "jpg", "jpeg", "webp", "gif", "apng", "mp4", "m4v", "webm", "mkv", "mov"
]

# Bake ceilings for animated images, per surface (see MediaPoolService.bake_animation). Roughly 2x
# the on-screen size, so UI scaling has headroom without paying for pixels nobody can see — a 1080p
# GIF dropped into the 380x240 boss slot is ~20x more than is ever displayed. Never upscales: a
# smaller source is baked at its own size.
const ANIM_CAP_BOSS: Vector2i = Vector2i(760, 480)  # displayed at 380x240
const ANIM_CAP_FORK: Vector2i = Vector2i(440, 720)  # fork cards are 220x360
const ANIM_CAP_STORYBOARD: Vector2i = Vector2i(1920, 1080)  # fullscreen background
const ANIM_CAP_PORTRAIT: Vector2i = Vector2i(720, 1080)  # VN cast portrait; tall, bottom-anchored, ~half-screen
# The cover never animates (it sits in the catalogue grid), but a GIF cover still has to be
# converted to a still PNG — Godot can't read GIF. Generous: an ordinary PNG/JPG cover isn't
# downscaled at all, so this only exists to stop an absurd source, and it never upscales.
const ANIM_CAP_COVER: Vector2i = Vector2i(2048, 2048)

# Secondary T-code axes supported for serial devices (L0 = main stroke, handled separately).
const EXTRA_AXES: Array[String] = ["L1", "L2", "R0", "R1", "R2"]

# Standard funscript multi-axis / vibrator suffixes, keyed by our internal channel
# id. Used to name pooled channel scripts (content/m_<fp>.<suffix>.funscript) so the
# pooled files stay self-describing and follow the funscript multi-axis convention.
const AXIS_SUFFIXES: Dictionary = {
	"L1": "surge",
	"L2": "sway",
	"R0": "twist",
	"R1": "roll",
	"R2": "pitch",
}
const VIB_SUFFIXES: Dictionary = {
	"vib1": "vibe1",
	"vib2": "vibe2",
}

# restim (E-Stim Full) parameter scripts, keyed by restim T-code axis → funscript name suffix.
# These have no serial/motion equivalent, so they stream to restim only. (alpha/beta are NOT
# here — they map to the L0 main / L1 surge slots so they also drive serial, like position.)
const ESTIM_SUFFIXES: Dictionary = {
	"V0": "volume",
	"C0": "carrier_frequency",
	"P0": "pulse_frequency",
	"P1": "pulse_width",
	"P2": "pulse_interval_random",
	"P3": "pulse_rise_time",
	"V1": "vib1_frequency",
	"V2": "vib1_strength",
	"V3": "vib1_random",
	"V4": "vib2_frequency",
	"V5": "vib2_strength",
	"V6": "vib1_left_right_bias",
	"V7": "vib1_up_down_bias",
	"V8": "vib2_left_right_bias",
	"V9": "vib2_up_down_bias",
	"W1": "vib2_random",
}

# Curse catalog — the GAMEPLAY afflictions a cursed round can apply (they change
# the device output, the economy, or the controls). Non-gameplay visual/audio
# effects live in SENSORY_CATALOG below. Single source of truth shared by the
# builder (curse picker) and GameLoop (rolling/applying). Each entry is a
# boss-modifier-shaped dict: stroke curses (scale/clamp/reverse/block) are applied
# by FunscriptPlayer; the rest (coin_penalty/toll/hud_hide/no_pause) by GameLoop.
# "name" is the unique id used to select.
const CURSE_CATALOG: Array = [
	{
		"kind": "scale",
		"factor": 0.6,
		"name": "Shrunken",
		"desc": "Strokes shortened to 60% of their length."
	},
	{
		"kind": "clamp",
		"min": 40,
		"max": 60,
		"name": "Choked",
		"desc": "Strokes confined to the middle of the range."
	},
	{
		"kind": "clamp",
		"min": 0,
		"max": 45,
		"name": "Sunken",
		"desc": "Strokes confined to the bottom of the range."
	},
	{"kind": "reverse", "name": "Inverted", "desc": "Up and down are flipped."},
	{"kind": "block", "name": "Numbed", "desc": "The device ignores the script entirely."},
	# Multi-axis curses (MULTIAXIS_DESIGN.md §3): the stroke curses mirrored onto every axis but the
	# stroke. The turning axes (twist, roll, pitch) take the `rotary_` values — they're subtler than the
	# sliding ones, so the same ×0.6 would barely register. `substitute` is the stroke curse a player
	# gets instead when this round gives them no such axis to feel (see express_effects).
	{
		"kind": "axis_scale",
		"factor": 0.6,
		"rotary_factor": 0.4,
		"name": "Stiffened",
		"desc": "Twist, roll and pitch move 40% as far; surge and sway 60%.",
		"substitute": "Shrunken",
	},
	{
		"kind": "axis_clamp",
		"min": 40,
		"max": 60,
		"rotary_min": 45,
		"rotary_max": 55,
		"name": "Braced",
		"desc": "Every axis but the stroke is held close to centre.",
		"substitute": "Choked",
	},
	{
		"kind": "axis_reverse",
		"name": "Contrary",
		"desc": "Every axis but the stroke moves the opposite way.",
		"substitute": "Inverted",
	},
	{
		"kind": "axis_block",
		"name": "Stilled",
		"desc": "Every axis but the stroke freezes where it is.",
		"substitute": "Numbed",
	},
	# Pose and Vortex CREATE motion rather than reshaping it, so they need only the axis on the
	# device, not a script for it. Pose's `pitch` and `roll` are tilts from centre, −50 to +50.
	{
		"kind": "pose",
		"pitch": 25,
		"roll": 0,
		"name": "Posed",
		"desc": "Held at a tilt all round — roll and pitch stop following the video.",
		"substitute": "Choked",
	},
	{
		"kind": "coin_penalty",
		"factor": 0.5,
		"name": "Greed",
		"desc": "Coins earned this round are halved."
	},
	{
		"kind": "coin_penalty",
		"factor": 0.0,
		"name": "Pauper",
		"desc": "No coins are earned this round."
	},
	{"kind": "toll", "amount": 40, "name": "Toll", "desc": "Lose 40 coins immediately."},
	{"kind": "hud_hide", "name": "Fog", "desc": "The HUD is hidden for the whole round."},
	{"kind": "no_pause", "name": "Restless", "desc": "You can't pause this round."},
]

# Non-gameplay (sensory) modifiers — purely visual/audio; they don't touch the
# device, economy, or controls. Authors can add these to cursed or boss rounds
# (the "Non-gameplay modifiers" picker), and a cursed round can optionally let
# them into its random pool. Single-sourced here; GameLoop applies every kind via
# its hex pipeline (_apply_hex), and Blinded rides the active-effect chip scan.
# Each entry with an adjustable intensity carries imin/imax/idef: a per-round
# slider edits a normalized intensity (0–1), and the real effect value is
# lerp(imin, imax, intensity). imin may exceed imax for "inverted" effects where
# a stronger result is a lower number (pixelate blocks, strobe interval, low-pass
# cutoff, tunnel ramp). idef reproduces the current default value. Binary effects
# (Blinded, Silence) carry no intensity fields → no slider.
# Effects with a beat of their own (a pulse, a burst, a shake) also carry rmin/rmax/rdef
# — a RATE in real units (`runit`: seconds per cycle, or Hz), edited by a second slider
# and stored per round like intensity (`sensory_rate`); `rdesc` says what one unit of it
# means for that effect, since a Flicker "cycle" is three bursts and a Bloodshot's is one
# pulse. Intensity never touches timing:
# a Bloodshot at 1% is as faint as it gets but throbs at whatever rate the author set.
# rdef reproduces the cadence these always had, so an untouched round doesn't change.
const SENSORY_CATALOG: Array = [
	# Visibility / audio deniers.
	{
		"kind": "blackout",
		"name": "Blinded",
		"desc": "The video is hidden — the device plays on in the dark."
	},
	{
		"kind": "murk",
		"name": "Murk",
		"desc": "The screen is dimmed.",
		"imin": 0.40,
		"imax": 0.95,
		"idef": 0.58
	},
	{
		"kind": "tunnel",
		"name": "Tunnel",
		"desc": "Vision closes to a narrow tunnel.",
		"imin": 0.60,
		"imax": 0.20,
		"idef": 0.38
	},
	{
		"kind": "strobe",
		"name": "Strobe",
		"desc": "The screen fades to black and back every few seconds.",
		"imin": 5.0,
		"imax": 1.0,
		"idef": 0.50
	},
	{"kind": "mute", "name": "Silence", "desc": "The audio is muted."},
	# Per-pixel video effects (one composable shader on the video).
	{
		"kind": "grayscale",
		"name": "Drained",
		"desc": "Color is drained from the video.",
		"imin": 0.40,
		"imax": 1.00,
		"idef": 1.00
	},
	{
		"kind": "blur",
		"name": "Bleary",
		"desc": "The video blurs out of focus.",
		"imin": 1.0,
		"imax": 6.0,
		"idef": 0.30
	},
	{
		"kind": "pixelate",
		"name": "Censored",
		"desc": "The video is pixelated.",
		"imin": 160.0,
		"imax": 30.0,
		"idef": 0.54
	},
	{
		"kind": "invert",
		"name": "Negative",
		"desc": "The video's colors are inverted.",
		"imin": 0.40,
		"imax": 1.00,
		"idef": 1.00
	},
	{
		"kind": "sepia",
		"name": "Faded",
		"desc": "The video washes out to sepia.",
		"imin": 0.40,
		"imax": 1.00,
		"idef": 1.00
	},
	{
		"kind": "posterize",
		"name": "Banded",
		"desc": "The video's colors crush into harsh bands.",
		"imin": 10.0,
		"imax": 3.0,
		"idef": 0.71
	},
	{
		"kind": "saturate",
		"name": "Feverish",
		"desc": "The video's colors run hot and oversaturated.",
		"imin": 1.4,
		"imax": 3.5,
		"idef": 0.38
	},
	{
		"kind": "chromatic",
		"name": "Fracture",
		"desc": "The video's colors split apart.",
		"imin": 0.002,
		"imax": 0.020,
		"idef": 0.22
	},
	{
		"kind": "wave",
		"name": "Swoon",
		"desc": "The video ripples and sways.",
		"imin": 0.003,
		"imax": 0.020,
		"idef": 0.29
	},
	# Overlay-node visual effects.
	{
		"kind": "bloodshot",
		"name": "Bloodshot",
		"desc": "A red haze pulses over the screen.",
		"imin": 0.50,
		"imax": 1.00,
		"idef": 1.00,
		"rmin": 0.6,
		"rmax": 8.0,
		"rdef": 0.162,
		"runit": "s",
		"rdesc": "Seconds per pulse"
	},
	{
		"kind": "static",
		"name": "Interference",
		"desc": "Static crawls across the screen.",
		"imin": 0.12,
		"imax": 0.50,
		"idef": 0.47
	},
	{
		"kind": "flicker",
		"name": "Flicker",
		"desc": "The screen flickers erratically.",
		"imin": 0.50,
		"imax": 1.20,
		"idef": 0.71,
		"rmin": 0.6,
		"rmax": 8.0,
		"rdef": 0.145,
		"runit": "s",
		"rdesc": "Seconds per cycle — each cycle is a burst of three flickers"
	},
	{
		"kind": "tremor",
		"name": "Tremor",
		"desc": "The screen shakes.",
		"imin": 3.0,
		"imax": 18.0,
		"idef": 0.40,
		"rmin": 2.0,
		"rmax": 25.0,
		"rdef": 0.584,
		"runit": "Hz",
		"rdesc": "Shakes per second"
	},
	# Audio-bus effects.
	{
		"kind": "lowpass",
		"name": "Muffled",
		"desc": "The audio is muffled, as if underwater.",
		"imin": 2200.0,
		"imax": 300.0,
		"idef": 0.79
	},
	{
		"kind": "reverb",
		"name": "Cavern",
		"desc": "The audio echoes in a vast space.",
		"imin": 0.30,
		"imax": 0.90,
		"idef": 0.50
	},
	{
		"kind": "distort",
		"name": "Distorted",
		"desc": "The audio is distorted and harsh.",
		"imin": 0.20,
		"imax": 0.90,
		"idef": 0.43
	},
	{
		"kind": "volwobble",
		"name": "Faltering",
		"desc": "The audio swells and fades.",
		"imin": -10.0,
		"imax": -40.0,
		"idef": 0.47
	},
]

# The SENSORY_CATALOG kinds that are audio (everything else is visual). Used to
# split the "Non-gameplay modifiers" picker into Visual / Audio subsections.
const AUDIO_SENSORY_KINDS: Array = ["mute", "lowpass", "reverb", "distort", "volwobble"]

# Boon catalog — the blessings a blessed round can apply. Like CURSE_CATALOG, but
# positive. score_multiplier/coin_jackpot/scale ride existing effect kinds;
# gift/ward/lingering/interest are applied by GameLoop.
const BLESSING_CATALOG: Array = [
	{
		"kind": "score_multiplier",
		"factor": 2.0,
		"name": "Fervor",
		"desc": "Double score this round."
	},
	{
		"kind": "coin_jackpot",
		"factor": 2.0,
		"name": "Fortune",
		"desc": "Double the coins earned this round."
	},
	{"kind": "scale", "factor": 1.35, "name": "Surge", "desc": "Stronger, longer strokes."},
	{
		"kind": "axis_scale",
		"factor": 1.35,
		"rotary_factor": 1.6,
		"name": "Limber",
		"desc": "Every axis but the stroke swings wider — the turns and tilts most of all.",
		"substitute": "Surge",
	},
	# `gain` sizes the motion: the circle's radius, and how far the twist follows the stroke — 0.5 is ±25.
	{
		"kind": "vortex",
		"gain": 0.5,
		"name": "Vortex",
		"desc": "Roll and pitch circle once with every stroke, and the twist turns with it.",
		"substitute": "Surge",
	},
	{"kind": "gift", "name": "Gift", "desc": "Start the round holding a free item."},
	{
		"kind": "lingering",
		"name": "Lingering",
		"desc": "Your active item effects don't run out this round."
	},
	{
		"kind": "interest",
		"pct": 0.25,
		"name": "Interest",
		"desc": "Gain coins equal to 25% of your balance."
	},
]

# ── Effect rounds (unified cursed/blessed) ───────────────────────────────────
# An Effect Round applies a mix of gameplay effects (hindrances and/or boons) plus
# an optional always-on sensory layer, framed by author-set visuals (border colour,
# card accent, header text, icon glyph — no theme indirection), with an optional
# "resolvable" layer (pay to cleanse / endure for a reward). It replaces the retired
# cursed/blessed round types; legacy rounds migrate via normalize_effect_round (below)
# on load and re-save.

# Default effect-round colours (concrete hex, so every effect round carries real values).
# New rounds get the neutral look; migrated legacy rounds keep their old colour + label.
const EFFECT_COLOR_NEUTRAL: String = "#99bfff"  # cool blue
const EFFECT_COLOR_HINDER: String = "#73f24d"  # toxic green (old cursed)
const EFFECT_COLOR_BOON: String = "#ffd64d"  # gold (old blessed)


# The gameplay effects an Effect Round can apply: the hindrance (negative) and boon
# (positive) catalogs merged. Sensory modifiers are a separate always-apply layer
# (SENSORY_CATALOG) with their own picker + intensity — not part of this list.
static func gameplay_effects() -> Array:
	return CURSE_CATALOG + BLESSING_CATALOG


# True when `name` is a positive (boon) effect — drives the green-vs-red chip / card colour.
static func effect_is_benefit(name: String) -> bool:
	for e: Dictionary in BLESSING_CATALOG:
		if str(e.get("name", "")) == name:
			return true
	return false


# Looks up an effect entry by name across every catalog (gameplay + sensory). {} if unknown.
static func effect_entry(name: String) -> Dictionary:
	for cat: Array in [CURSE_CATALOG, BLESSING_CATALOG, SENSORY_CATALOG]:
		for e: Dictionary in cat:
			if str(e.get("name", "")) == name:
				return e
	return {}


# True when `kind` is a sensory (visual/audio) effect. Sensory effects are keyed by kind in item
# bundles and applied through SensoryFX; the gameplay/stroke item kinds are keyed by kind too but
# reconciled by their own consumers.
static func is_sensory_kind(kind: String) -> bool:
	return not sensory_entry_by_kind(kind).is_empty()


# True when a catalog entry has a rate of its own (a pulse, a burst, a shake) — see SENSORY_CATALOG.
static func sensory_has_rate(entry: Dictionary) -> bool:
	return entry.has("rmin") and entry.has("rmax")


# A normalized rate (0–1) in the entry's real units — seconds per cycle or Hz, per `runit`.
static func sensory_rate_value(entry: Dictionary, rate: float) -> float:
	return lerpf(
		float(entry.get("rmin", 0.0)), float(entry.get("rmax", 1.0)), clampf(rate, 0.0, 1.0)
	)


# The inverse: a real-unit value back to the 0–1 the round stores.
static func sensory_rate_from_value(entry: Dictionary, value: float) -> float:
	var lo: float = float(entry.get("rmin", 0.0))
	var hi: float = float(entry.get("rmax", 1.0))
	if is_equal_approx(lo, hi):
		return 0.0
	return clampf(inverse_lerp(lo, hi, value), 0.0, 1.0)


# The rate as the author reads it: "1.8 s" or "15 Hz".
static func sensory_rate_text(entry: Dictionary, rate: float) -> String:
	var v: float = sensory_rate_value(entry, rate)
	var unit: String = str(entry.get("runit", "s"))
	return ("%d %s" if unit == "Hz" else "%.1f %s") % [v, unit]


# An effect kind's display name, wherever the builder lists or shows one: a sensory kind's catalog name,
# a multi-axis kind's label, a few gameplay kinds that read better spelled out, else the kind itself.
static func effect_kind_label(kind: String) -> String:
	var sensory: Dictionary = sensory_entry_by_kind(kind)
	if not sensory.is_empty():
		return str(sensory.get("name", kind))
	match kind:
		"hud_hide":
			return "Fog (hide HUD)"
		"flag":
			return "Set flag"
		"counter":
			return "Change counter"
		"toll":
			return "Toll (lose coins)"
		"interest":
			return "Interest (gain coins)"
	if AXIS_EFFECT_LABELS.has(kind):
		return str(AXIS_EFFECT_LABELS[kind])
	return kind.capitalize()


# One line on what an effect kind does, for the builder's pickers and tooltips. A sensory kind answers
# from its catalog entry.
static func effect_kind_desc(kind: String) -> String:
	match kind:
		"scale":
			return "Scales stroke depth by a factor (×0.5 = shallower, ×2 = deeper)."
		"clamp":
			return "Restricts strokes to a min/max position range."
		"reverse":
			return "Inverts stroke direction (top ↔ bottom)."
		"block":
			return "Blocks output — the device holds position."
		"blackout":
			return "Hides the video; the device keeps playing in the dark."
		"score_multiplier":
			return "Multiplies the round's score."
		"score_add":
			return (
				"Adds score the instant it is used. In a boss round with a SCORE health bar that is "
				+ "damage — scaled by the boss's stance, so it glances off a guard and does nothing "
				+ "through "
				+ "an attack. Elsewhere it is simply points."
			)
		"coin_jackpot":
			return "Multiplies the round's coin payout. Settled at the next round end."
		"coin_penalty":
			return "Reduces the round's coin payout (fraction kept). Settled at the next round end."
		"toll":
			return "Deducts coins from the balance immediately when used (capped at the balance)."
		"interest":
			return "Grants coins equal to a fraction of the current balance, immediately when used."
		"flag":
			return "Sets a run flag when used — a later fork can branch on it (Conditional / required)."
		"counter":
			return "Changes a run counter when used (± delta) — feeds counter-gated forks and the HUD."
		"hud_hide":
			return "Fog — hides the HUD for the item's duration."
		"axis_scale":
			return (
				"Scales every axis but the stroke around centre, each by its own factor (above ×1 "
				+ "swings wider)."
			)
		"axis_clamp":
			return "Holds every axis but the stroke inside a band, each axis its own."
		"axis_reverse":
			return "Every axis but the stroke moves the opposite way, easing through centre."
		"axis_block":
			return "Every axis but the stroke freezes where it is."
		"pose":
			return "Holds roll and pitch at a tilt from centre, replacing their scripts."
		"vortex":
			return (
				"Roll and pitch circle once per stroke on axes the round leaves unscripted; the twist "
				+ "follows the stroke."
			)
	return str(sensory_entry_by_kind(kind).get("desc", ""))


# Picker entries for `kinds` ({id, label, desc}), in order — what CatalogPicker lists.
static func effect_kind_entries(kinds: Array) -> Array:
	var entries: Array = []
	for kind: Variant in kinds:
		entries.append(
			{
				"id": str(kind),
				"label": effect_kind_label(str(kind)),
				"desc": effect_kind_desc(str(kind))
			}
		)
	return entries


# The sensory kinds that act on what is heard (`audio`) or on what is seen, in catalog order.
static func sensory_kinds(audio: bool) -> Array:
	var kinds: Array = []
	for entry: Dictionary in SENSORY_CATALOG:
		var kind: String = str(entry.get("kind", ""))
		if AUDIO_SENSORY_KINDS.has(kind) == audio:
			kinds.append(kind)
	return kinds


# The SENSORY_CATALOG entry for a kind (carries name + imin/imax/idef intensity range). {} if none.
static func sensory_entry_by_kind(kind: String) -> Dictionary:
	for e: Dictionary in SENSORY_CATALOG:
		if str(e.get("kind", "")) == kind:
			return e
	return {}


# Stroke-modifier kinds — these change the funscript curve, so their magnitude is tuned
# live in the funscript preview (where the author can watch the strokes), not the side
# panel. reverse/block are stroke kinds but carry no magnitude.
const STROKE_EFFECT_KINDS: Array = ["scale", "clamp", "reverse", "block"]


static func is_stroke_effect(kind: String) -> bool:
	return kind in STROKE_EFFECT_KINDS


# Multi-axis modifier kinds, each with the stroke kind it stands in for. Every axis but the stroke, as
# one group; applied by FunscriptPlayer to the serial axis stream only — never to restim, where these
# axes drive carrier frequency and pulse settings a motion curse was never meant to touch.
const AXIS_EFFECT_TWINS: Dictionary = {
	"axis_scale": "scale",
	"axis_clamp": "clamp",
	"axis_reverse": "reverse",
	"axis_block": "block",
	"pose": "clamp",
	"vortex": "scale",
}
# The keys only an axis effect carries — dropped when it becomes its stroke twin.
const AXIS_ONLY_KEYS: Array = [
	"rotary_factor", "rotary_min", "rotary_max", "substitute", "pitch", "roll", "gain", "axes"
]
# The kinds that create motion on an axis rather than reshape what is there, with the stroke curse each
# becomes by default. Their own values (a tilt, a follow gain) mean nothing on the stroke, so the twin
# takes the substitute's values as well as its name.
const AXIS_CREATING_SUBSTITUTES: Dictionary = {"pose": "Choked", "vortex": "Surge"}
# The axes each creating kind drives, when the device has them. Vortex moves the turning axes only:
# surge and sway moving with the stroke push it diagonally, which reads as a fault, not a gift.
const POSE_AXES: Array = ["R1", "R2"]
const VORTEX_AXES: Array = ["R0", "R1", "R2"]


static func is_axis_effect(kind: String) -> bool:
	return AXIS_EFFECT_TWINS.has(kind)


# Every axis but the stroke, surge to pitch, and the turning ones among them.
const SECONDARY_AXES: Array = ["L1", "L2", "R0", "R1", "R2"]
const ROTARY_AXES: Array = ["R0", "R1", "R2"]
# Axes scale and axes clamp carry a value per axis — factor_R0, min_L1, max_R2 — and fall back to
# these when one has none at all.
const AXIS_PARAM_DEFAULTS: Dictionary = {"factor": 1.0, "min": 0.0, "max": 100.0}


# The key holding one axis's value of an axes scale or clamp parameter: axis_key("factor", "R0").
static func axis_key(base: String, axis: String) -> String:
	return "%s_%s" % [base, axis]


# One axis's value for an axes scale or clamp: its own key, else — on a turning axis — the `rotary_`
# value data written before per-axis values existed carries for the whole group, else the plain value
# (surge/sway's, in that data), else the default. FunscriptPlayer.AxisParam reads the same chain, so a
# journey saved with group values plays exactly as it did.
static func axis_value(effect: Dictionary, base: String, axis: String) -> float:
	var own: String = axis_key(base, axis)
	if effect.has(own):
		return float(effect[own])
	if axis in ROTARY_AXES and effect.has("rotary_" + base):
		return float(effect["rotary_" + base])
	return float(effect.get(base, AXIS_PARAM_DEFAULTS.get(base, 0.0)))


# A tunable value by key, for the editors: a per-axis key resolves through axis_value, anything else
# reads straight off the effect.
static func effect_param_value(effect: Dictionary, key: String, fallback: float) -> float:
	var cut: int = key.rfind("_")
	if cut > 0 and key.substr(cut + 1) in SECONDARY_AXES:
		return axis_value(effect, key.substr(0, cut), key.substr(cut + 1))
	return float(effect.get(key, fallback))


# A new axes scale or clamp, written per axis: the turning axes get the stronger values (they're
# subtler, so the same ×0.6 would barely register), as the catalog's Stiffened and Braced do.
static func default_axis_modifier(kind: String) -> Dictionary:
	var effect: Dictionary = {"kind": kind}
	for axis: String in SECONDARY_AXES:
		var rotary: bool = axis in ROTARY_AXES
		if kind == "axis_scale":
			effect[axis_key("factor", axis)] = 0.4 if rotary else 0.6
		elif kind == "axis_clamp":
			effect[axis_key("min", axis)] = 45 if rotary else 40
			effect[axis_key("max", axis)] = 55 if rotary else 60
	return effect


# The stroke scale an axes scale becomes: the axis scaled furthest from ×1, either way, so a curse stays a
# curse and a blessing a blessing even when the author changed only one axis.
static func strongest_axis_factor(effect: Dictionary) -> float:
	var strongest: float = 1.0
	for axis: String in SECONDARY_AXES:
		var factor: float = axis_value(effect, "factor", axis)
		if absf(log(maxf(factor, 0.01))) > absf(log(maxf(strongest, 0.01))):
			strongest = factor
	return strongest


# The stroke band an axes clamp becomes: the narrowest axis band, its most restrictive, as Vector2(min,
# max).
static func narrowest_axis_band(effect: Dictionary) -> Vector2:
	var band: Vector2 = Vector2(0, 100)
	for axis: String in SECONDARY_AXES:
		var low: float = axis_value(effect, "min", axis)
		var high: float = axis_value(effect, "max", axis)
		if absf(high - low) < absf(band.y - band.x):
			band = Vector2(low, high)
	return band


# Whether a round gives an axis modifier anything to act on, for THIS player: a script on an axis
# their device has, or Auto Twist moving the twist. Without one, every axis modifier plays as its
# stroke twin (express_effects) — a curse the player can't feel is no curse at all. `device_axes` is
# SettingsService.get_device_axes() (already held to the stroke alone off serial); `scripted_axes` the
# round's loaded axis scripts; `auto_twist_on` whether Auto Twist will drive the twist this round.
static func round_has_axis_motion(
	device_axes: Array, scripted_axes: Array, auto_twist_on: bool
) -> bool:
	for axis: Variant in scripted_axes:
		if str(axis) != "L0" and device_axes.has(str(axis)):
			return true
	return auto_twist_on and device_axes.has("R0")


# What this round and this player's device give the multi-axis modifiers to act on, worked out once per
# round: `motion` for the four that reshape (round_has_axis_motion), and for the two that create, the
# axes each would drive. Pose holds whichever of roll and pitch the device has, scripted or not. Vortex
# needs a stroke to circle with (not an e-stim alpha track) and drives only the turning axes the round
# leaves unscripted, because a script on an axis always wins — with one of roll and pitch scripted, the
# other plays its half of the circle.
static func axis_context(
	device_axes: Array, scripted_axes: Array, auto_twist_on: bool, has_stroke: bool
) -> Dictionary:
	var pose_axes: Array = []
	for axis: String in POSE_AXES:
		if device_axes.has(axis):
			pose_axes.append(axis)
	var vortex_axes: Array = []
	if has_stroke:
		for axis: String in VORTEX_AXES:
			if device_axes.has(axis) and not scripted_axes.has(axis):
				vortex_axes.append(axis)
	return {
		"motion": round_has_axis_motion(device_axes, scripted_axes, auto_twist_on),
		"pose_axes": pose_axes,
		"vortex_axes": vortex_axes,
	}


# A round's effects as this player will get them, for an `axis_context`: each axis modifier kept when it
# has something to act on, otherwise swapped for its stroke twin. A kept Pose or Vortex is stamped with
# the axes it drives, so the player needs no device profile of its own. Everything else passes untouched.
static func express_effects(effects: Array, context: Dictionary) -> Array:
	var out: Array = []
	for e: Variant in effects:
		if not (e is Dictionary):
			continue
		var effect: Dictionary = e
		var kind: String = str(effect.get("kind", ""))
		if not is_axis_effect(kind):
			out.append(effect)
		elif not AXIS_CREATING_SUBSTITUTES.has(kind):
			out.append(effect if bool(context.get("motion", false)) else stroke_twin(effect))
		else:
			var drives: Array = _created_axes(kind, context)
			if drives.is_empty():
				out.append(stroke_twin(effect))
			else:
				var kept: Dictionary = effect.duplicate(true)
				kept["axes"] = drives
				out.append(kept)
	return out


# The axes Pose or Vortex would drive in `context`; empty when the device gives it none.
static func _created_axes(kind: String, context: Dictionary) -> Array:
	var key: String = "pose_axes" if kind == "pose" else "vortex_axes"
	return context.get(key, []) as Array


# Readable names for the raw axis kinds (boss forced modifiers and timeline windows carry kinds, not
# catalog names).
const AXIS_EFFECT_LABELS: Dictionary = {
	"axis_scale": "Axes scale",
	"axis_clamp": "Axes clamp",
	"axis_reverse": "Axes reverse",
	"axis_block": "Axes stilled",
	"pose": "Pose",
	"vortex": "Vortex",
}


# Every multi-axis modifier a round can apply, by name: catalog entries it ticks, raw kinds among its
# boss forced modifiers, and raw kinds in its timeline windows (its own and each pool entry's). In
# first-seen order, no repeats — what the audit lists so an author knows which rounds play differently
# on a stroke-only device.
static func axis_effects_in_round(data: Dictionary) -> Array:
	var names: Array = []
	for n: Variant in data.get("effects", []):
		var entry: Dictionary = effect_entry(str(n))
		if is_axis_effect(str(entry.get("kind", ""))) and not names.has(str(n)):
			names.append(str(n))
	var raw: Array = (data.get("boss_modifiers", []) as Array).duplicate()
	var holders: Array = [data]
	for pool_entry: Variant in data.get("pool_entries", []) as Array:
		if pool_entry is Dictionary:
			holders.append(pool_entry)
	for holder: Dictionary in holders:
		var timeline: Variant = holder.get("timeline", {})
		if not (timeline is Dictionary):
			continue
		for event: Variant in (timeline as Dictionary).get("events", []) as Array:
			if event is Dictionary:
				raw.append_array((event as Dictionary).get("effects", []) as Array)
	for e: Variant in raw:
		if not (e is Dictionary):
			continue
		var label: String = str(AXIS_EFFECT_LABELS.get(str((e as Dictionary).get("kind", "")), ""))
		if label != "" and not names.has(label):
			names.append(label)
	return names


# The stroke modifier an axis modifier becomes on a device that can't feel it. A catalog entry plays its
# named substitute exactly as catalogued — Stiffened is Shrunken, Braced is Choked — so the effect card
# names a curse that really exists and it does what that curse does (owner, 2026-10-15). An authored one
# with no substitute (a boss modifier, a timeline window, an item) passes on its strongest axis: the
# scale furthest from ×1, or the narrowest clamp band.
static func stroke_twin(effect: Dictionary) -> Dictionary:
	var kind: String = str(effect.get("kind", ""))
	var twin: Dictionary = effect.duplicate(true)
	twin["kind"] = AXIS_EFFECT_TWINS.get(kind, kind)
	if kind == "axis_scale":
		twin["factor"] = strongest_axis_factor(effect)
	elif kind == "axis_clamp":
		var band: Vector2 = narrowest_axis_band(effect)
		twin["min"] = int(band.x)
		twin["max"] = int(band.y)
	var substitute: String = str(effect.get("substitute", AXIS_CREATING_SUBSTITUTES.get(kind, "")))
	var named: Dictionary = effect_entry(substitute)
	if not named.is_empty():
		for key: Variant in named:
			twin[key] = named[key]
		twin["_ref"] = named["name"]
	for key: String in AXIS_ONLY_KEYS:
		twin.erase(key)
	for axis: String in SECONDARY_AXES:
		for base: String in AXIS_PARAM_DEFAULTS:
			twin.erase(axis_key(base, axis))
	return twin


# The tunable numeric parameter(s) for an effect kind, each a spec the authoring controls
# read: {key, label, ctl, min, max, step}. `ctl` picks the control style — "pct" (0–1 shown
# as %), "mult" (× multiplier), "coins" (whole coins), "pos" (0–100 stroke position), "tilt" (−50 to +50 from centre). Empty
# for binary kinds (reverse/block/hud_hide/no_pause/gift/lingering), and for axes scale and axes clamp,
# whose value per axis is edited through AxisEffectFields.
static func effect_param_specs(kind: String) -> Array:
	match kind:
		"scale":
			return [
				{
					"key": "factor",
					"label": "Stroke length",
					"ctl": "pct",
					"min": 0.1,
					"max": 2.0,
					"step": 0.05
				}
			]
		"clamp":
			return [
				{"key": "min", "label": "Range min", "ctl": "pos", "min": 0, "max": 100, "step": 1},
				{"key": "max", "label": "Range max", "ctl": "pos", "min": 0, "max": 100, "step": 1},
			]
		"pose":
			return [
				{
					"key": "pitch",
					"label": "Pitch tilt",
					"ctl": "tilt",
					"min": -50,
					"max": 50,
					"step": 1
				},
				{
					"key": "roll",
					"label": "Roll tilt",
					"ctl": "tilt",
					"min": -50,
					"max": 50,
					"step": 1
				},
			]
		"vortex":
			return [
				{
					"key": "gain",
					"label": "Circle size",
					"ctl": "pct",
					"min": 0.1,
					"max": 1.0,
					"step": 0.05
				}
			]
		"coin_penalty":
			return [
				{
					"key": "factor",
					"label": "Coins kept",
					"ctl": "pct",
					"min": 0.0,
					"max": 1.0,
					"step": 0.05
				}
			]
		"coin_jackpot":
			return [
				{
					"key": "factor",
					"label": "Coin ×",
					"ctl": "mult",
					"min": 1.0,
					"max": 10.0,
					"step": 0.25
				}
			]
		"score_multiplier":
			return [
				{
					"key": "factor",
					"label": "Score ×",
					"ctl": "mult",
					"min": 1.0,
					"max": 10.0,
					"step": 0.25
				}
			]
		"toll":
			return [
				{
					"key": "amount",
					"label": "Coins taken",
					"ctl": "coins",
					"min": 0,
					"max": 100000,
					"step": 5
				}
			]
		"score_add":
			return [
				{
					"key": "amount",
					"label": "Score added",
					"ctl": "coins",
					"min": 0,
					"max": 1000000,
					"step": 10
				}
			]
		"interest":
			return [
				{
					"key": "pct",
					"label": "Balance %",
					"ctl": "pct",
					"min": 0.0,
					"max": 1.0,
					"step": 0.05
				}
			]
		_:
			return []


# A catalog effect entry merged with the round's per-effect override diff. `overrides` is the
# round's effect_overrides map (name → {changed params/name/desc}); only present keys win, so
# untouched params keep the catalog default. Stamps `_ref` = the original catalog name so
# valence (effect_is_benefit) and re-lookup still work after a custom rename. {} if unknown.
# The catalog entries a round actually ticked, in catalog order. Shared by the runtime and the
# builder's live sensory preview.
static func catalog_subset(catalog: Array, names: Array) -> Array:
	var out: Array = []
	for entry: Dictionary in catalog:
		if entry.get("name", "") in names:
			out.append(entry)
	return out


static func resolved_effect(name: String, overrides: Dictionary) -> Dictionary:
	var base: Dictionary = effect_entry(name)
	if base.is_empty():
		return {}
	var out: Dictionary = base.duplicate(true)
	var ov: Dictionary = overrides.get(name, {})
	for k: String in ov:
		out[k] = ov[k]
	out["_ref"] = name
	return out


static func _without_axis_effects(catalog: Array) -> Array:
	return catalog.filter(
		func(e: Dictionary) -> bool: return not is_axis_effect(str(e.get("kind", "")))
	)


# All names in `catalog`, in order. Used to bake a legacy round's "empty = full random
# pool" into an explicit effects list at migration, so the roll scope (hindrances-only /
# boons-only) survives the drop of the theme concept.
static func _catalog_names(catalog: Array) -> Array:
	var out: Array = []
	for e: Dictionary in catalog:
		out.append(str(e.get("name", "")))
	return out


static func _nonblank(value: String, fallback: String) -> String:
	return value if value != "" else fallback


# Canonical Effect-Round field set + legacy migration. Given any round-shaped dict that
# carries either the new generic fields (round_type "effect") or the retired cursed/blessed
# schema, returns the fully-typed generic effect fields (visuals always concrete). Non-effect
# rounds (normal/boss) pass their round_type through and still receive defaulted effect fields.
#
# This is the single migration point: coerce_node_save_data merges it in on SAVE (so re-saving
# a legacy journey rewrites it as generic — "migrate on next save"), and the runtime / scanners
# merge it in on LOAD (so an un-re-saved legacy journey still plays). Pure → unit-tested.
static func normalize_effect_round(src: Dictionary) -> Dictionary:
	var rtype: String = str(src.get("round_type", "normal")).to_lower()
	var effects: Array = []
	var effect_random: bool
	var resolvable: bool
	var endure_reward: int
	var frame_color: String
	var card_accent: String
	var card_header: String
	var card_icon: String
	var show_border: bool

	match rtype:
		"cursed":
			var curses: Array = src.get("curses", [])
			if curses.is_empty():
				# Was "empty = full curse pool" — the pool as it stood then, so the axis curses added
				# since don't quietly change the odds of a journey nobody has re-tuned.
				effects = _catalog_names(_without_axis_effects(CURSE_CATALOG))
			else:
				for n: Variant in curses:
					effects.append(str(n))
			effect_random = bool(src.get("curse_random", true))
			resolvable = true
			endure_reward = int(src.get("curse_reward", 0))
			frame_color = EFFECT_COLOR_HINDER
			card_accent = EFFECT_COLOR_HINDER
			card_header = "CURSED"
			card_icon = "☠"
			show_border = true  # legacy cursed rounds had a frame — keep it (tint-free now)
			rtype = "effect"
		"blessed":
			for n: Variant in src.get("boons", []):
				if str(n) != "Ward":  # retired boon — dropped on migration
					effects.append(str(n))
			if effects.is_empty():
				# Was "empty = full boon pool" — as it stood then (see the curse branch above).
				effects = _catalog_names(_without_axis_effects(BLESSING_CATALOG))
			effect_random = bool(src.get("boon_random", true))
			resolvable = false
			endure_reward = 0
			frame_color = EFFECT_COLOR_BOON
			card_accent = EFFECT_COLOR_BOON
			card_header = "BLESSED"
			card_icon = "✦"
			show_border = true  # legacy blessed rounds had a frame — keep it (tint-free now)
			rtype = "effect"
		"effect":
			for n: Variant in src.get("effects", []):
				effects.append(str(n))
			effect_random = bool(src.get("effect_random", true))
			resolvable = bool(src.get("resolvable", false))
			endure_reward = int(src.get("endure_reward", 0))
			frame_color = _nonblank(str(src.get("frame_color", "")), EFFECT_COLOR_NEUTRAL)
			card_accent = _nonblank(str(src.get("card_accent", "")), EFFECT_COLOR_NEUTRAL)
			card_header = _nonblank(str(src.get("card_header", "")), "EFFECT")
			card_icon = _nonblank(str(src.get("card_icon", "")), "✦")
			show_border = bool(src.get("show_border", false))  # new rounds: border off by default
		_:  # normal / boss
			# A BOSS can carry forced gameplay effects (kept from source); a normal round has
			# none, so an empty source list leaves this empty and unused. The framing / reveal
			# fields stay defaulted — a boss draws its own intro card, not the effect card.
			for n: Variant in src.get("effects", []):
				effects.append(str(n))
			effect_random = bool(src.get("effect_random", true))
			resolvable = bool(src.get("resolvable", false))
			endure_reward = int(src.get("endure_reward", 0))
			frame_color = _nonblank(str(src.get("frame_color", "")), EFFECT_COLOR_NEUTRAL)
			card_accent = _nonblank(str(src.get("card_accent", "")), EFFECT_COLOR_NEUTRAL)
			card_header = _nonblank(str(src.get("card_header", "")), "EFFECT")
			card_icon = _nonblank(str(src.get("card_icon", "")), "✦")
			show_border = false

	return {
		"round_type": rtype,
		"effects": effects,
		"effect_random": effect_random,
		"resolvable": resolvable,
		"cleanse_cost": int(src.get("cleanse_cost", 50)),
		"endure_reward": endure_reward,
		"frame_color": frame_color,
		"card_accent": card_accent,
		"card_header": card_header,
		"card_icon": card_icon,
		"show_border": show_border,
		# Per-effect tuning + custom name/flavor (name → diff of changed params). Legacy
		# rounds carry none → catalog defaults; deep-copied so edits never alias the source.
		"effect_overrides": (src.get("effect_overrides", {}) as Dictionary).duplicate(true),
		# Sensory layer (shared with boss rounds) — kept as-is.
		"sensory": (src.get("sensory", []) as Array).duplicate(),
		"sensory_in_pool": bool(src.get("sensory_in_pool", false)),
		"sensory_intensity": (src.get("sensory_intensity", {}) as Dictionary).duplicate(),
		"sensory_rate": (src.get("sensory_rate", {}) as Dictionary).duplicate(),
		# An audio file played in place of the video's own sound (looped when shorter than the video, cut
		# off with it when longer). Offered with the non-gameplay modifiers, so only an effect round or a
		# boss keeps one: a round switched back to normal must not go on playing it.
		"replacement_audio":
		str(src.get("replacement_audio", "")) if rtype in ["effect", "boss"] else "",
		"gift_item": str(src.get("gift_item", "")),
		"show_reveal": bool(src.get("show_reveal", true)),
	}


# A stored difficulty under its current name — the same string for one that never moved.
static func canonical_difficulty(name: String) -> String:
	return str(DIFFICULTY_RENAMES.get(name, name))


# ── Round serialization ──────────────────────────────────────────────────────

# Normalizes a graph node's in-editor `data` into its canonical on-disk (Format-2) form: the
# ── Authored storyboard filler ───────────────────────────────────────────────
# A storyboard has no funscript of its own, so the device idles through it unless the PLAYER has
# switched on their Storyboard Filler (Options → a plain up/down stroke at their own range and
# tempo). That is a comfort setting, not a creative one, and it can't know that THIS scene is a
# slow build and the next is a frenzy. A storyboard node can therefore carry a filler of its own:
# same simple up/down stroke, but the author's range and tempo, used in place of the player's.
#
# It overrides their VALUES, never their consent: a player who wants no journey deciding what
# their device does keeps one switch that refuses all of it (SettingsService.get_allow_journey_
# filler). Stored only when enabled — an empty block on every storyboard would be noise on disk.
const FILLER_MIN_HALF_CYCLE: int = 150  # ms per half-stroke; below this a device can't keep up
const FILLER_MAX_HALF_CYCLE: int = 6000
const FILLER_DEFAULT_HALF_CYCLE: int = 1400
const FILLER_DEFAULT_LO: int = 10
const FILLER_DEFAULT_HI: int = 90


# A node's filler block in canonical form. `lo`/`hi` are 0-100 stroke positions, ordered so lo is
# always the bottom; `half_cycle_ms` is one stroke in one direction.
static func normalize_storyboard_filler(raw: Variant) -> Dictionary:
	var src: Dictionary = raw if raw is Dictionary else {}
	var lo: int = clampi(int(src.get("lo", FILLER_DEFAULT_LO)), 0, 100)
	var hi: int = clampi(int(src.get("hi", FILLER_DEFAULT_HI)), 0, 100)
	return {
		"enabled": bool(src.get("enabled", false)),
		"lo": mini(lo, hi),
		"hi": maxi(lo, hi),
		"half_cycle_ms":
		clampi(
			int(src.get("half_cycle_ms", FILLER_DEFAULT_HALF_CYCLE)),
			FILLER_MIN_HALF_CYCLE,
			FILLER_MAX_HALF_CYCLE
		),
	}


# Nothing to store: switched off, or a range with no travel in it (lo == hi would hold the device
# still and read as a bug rather than as a choice).
static func storyboard_filler_is_empty(filler: Dictionary) -> bool:
	return (
		not bool(filler.get("enabled", false))
		or int(filler.get("lo", 0)) >= int(filler.get("hi", 0))
	)


# lowercase field set the runtime + scanner expect, with every field typed. Two jobs:
#   1. Guarantee the BASELINE fields a node always carries (a never-edited new node has only
#      a couple of keys; the runtime should still get a complete, fully-populated record).
#   2. Re-coerce numerics: JSON loads every number as float, so coins/costs round-trip as 5.0
#      unless re-coerced to int here — the "coins lesson".
# Any EXTRA keys already on `data` (e.g. boss_modifiers, future fields) pass through via the
# initial deep copy. The save walk rewrites the MEDIA-path fields AFTER this. Pure → unit-tested.
static func coerce_node_save_data(type: String, data: Dictionary) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out.erase("type")  # node-level — lives outside data on disk
	out.erase("node_id")  # node-level — the node's dict key IS its id
	out.erase("paths")  # legacy tree key; fork choices are out-edges in the graph
	# Segments are consumed by the save — the baked media IS the cut, so journey.json never
	# carries them. The legacy trim / section-loop fields go too, so a migrated round stops
	# carrying both spellings after its first save.
	out.erase("segments")
	out.erase("trim_start_ms")
	out.erase("trim_end_ms")
	out.erase("loop_in_ms")
	out.erase("loop_out_ms")
	out.erase("loop_count")
	# Scalars get coercing overwrites (value types — no aliasing). Collection fields (arrays /
	# dicts) are ALREADY deep-copied into `out`; only fill a default when ABSENT — reassigning
	# `out[k] = data.get(k, …)` would re-alias the source's live array/dict and let a later
	# mutation of the save-data bleed back into the editor node.
	match type:
		"round":
			# The full round field set, lowercase. Media paths (funscript/video/boss/axis/vib) +
			# action_count/length_ms + folder are overwritten afterwards by _save_round_node_media.
			out["coins"] = int(data.get("coins", 0))
			out["award_item"] = str(data.get("award_item", ""))  # optional item id granted at round end
			# is_checkpoint is RETIRED — converted to a checkpoint node on load
			# (JourneyGraph._migrate_checkpoint_flags) and stripped from the round below with the
			# other legacy keys, so a re-save never carries it.
			out["is_warmup"] = bool(data.get("is_warmup", false))
			out["boss_tagline"] = str(data.get("boss_tagline", ""))
			_fill_default(out, "boss_modifiers", [])  # lowercase {kind,…}; deep-copied pass-through
			# Effect-round fields, migrated from any legacy cursed/blessed schema. Drop the retired
			# keys first so re-saving a legacy round actually rewrites them out (migrate-on-save);
			# normalize_effect_round then supplies the canonical set (round_type, effects,
			# resolvable, sensory layer, framing colours, …). "theme" is a retired interim key.
			for legacy: String in [
				"curses",
				"boons",
				"curse_random",
				"boon_random",
				"curse_reward",
				"theme",
				"is_checkpoint",  # retired — checkpoints are their own node type now
			]:
				out.erase(legacy)
			out.merge(normalize_effect_round(data), true)
			_prune_orphan_overrides(out)  # drop tuning for effects no longer ticked
			# Pool round ("encounter"): a list of media-set entries, one weighted-picked
			# at runtime. Only pool rounds carry the list; media inside is pooled later by
			# _save_round_node_media (like a normal round's media, ×N entries).
			if str(out.get("round_type", "")) == "pool":
				var pool_out: Array = []
				for pe: Variant in data.get("pool_entries", []):
					if pe is Dictionary:
						pool_out.append(coerce_pool_entry(pe))
				out["pool_entries"] = pool_out
				out["show_encounter"] = bool(data.get("show_encounter", true))
				# Opt-in: don't draw a clip this pool already showed this run (across its copies).
				out["no_repeat"] = bool(data.get("no_repeat", false))
			else:
				out.erase("pool_entries")
				out.erase("show_encounter")
				out.erase("no_repeat")
			# Boss timeline (the authored encounter). Normalized through its own model so the saved
			# shape is canonical, and dropped entirely when it would do nothing — an empty block on
			# every round in every journey is pure noise on disk. Its media paths are rewritten to
			# pooled rels later, by _save_round_node_media, like the rest of the round's media.
			if out.has("timeline"):
				var timeline: Dictionary = RoundTimeline.normalize(out["timeline"] as Dictionary)
				if RoundTimeline.is_empty(timeline):
					out.erase("timeline")
				else:
					out["timeline"] = timeline
		"shop":
			out["title"] = str(data.get("title", ""))
			out["mode"] = str(data.get("mode", "pool"))
			out["count"] = int(data.get("count", 3))
			out["price_multiplier"] = float(data.get("price_multiplier", 1.0))
			_fill_default(out, "items", [])
			_fill_default(out, "guaranteed", [])
			_fill_default(out, "excluded", [])
			out["layout"] = normalize_layout_slots(data.get("layout", {}))
			_carry_scene_override(out, data)
		"storyboard":
			# image + lines are overwritten by _save_storyboard_node_media.
			out["coins"] = int(data.get("coins", 0))
			out["item"] = str(data.get("item", ""))
			# An organisational label for the builder's graph. Never shown to a player — a storyboard's
			# on-screen content is its lines, and this is only how an author tells twelve of them apart.
			out["name"] = str(data.get("name", ""))
			# The scene's own device filler, when the author set one (see normalize_storyboard_filler).
			var filler: Dictionary = normalize_storyboard_filler(data.get("filler", {}))
			if storyboard_filler_is_empty(filler):
				out.erase("filler")
			else:
				out["filler"] = filler
		"fork":
			out["title"] = str(data.get("title", ""))
			out["description"] = str(data.get("description", ""))
			out["resolution"] = str(data.get("resolution", "choice"))
			out["cond_metric"] = str(data.get("cond_metric", "score"))
			out["cond_decider"] = str(data.get("cond_decider", "game"))
			# When the game decides and several paths are met: one at random, or the highest (tiers).
			out["cond_pick"] = str(data.get("cond_pick", ForkResolver.PICK_RANDOM))
			out["default_path"] = int(data.get("default_path", 0))
			out["timeout_path"] = int(data.get("timeout_path", -1))
			out["after_order"] = int(data.get("after_order", 0))
			# Which counter a "counter" conditional fork gates on (blank for other metrics).
			out["cond_counter"] = str(data.get("cond_counter", ""))
			# Silent: resolve on arrival and walk straight through, with no screen, no reveal and no
			# trace in the run breakdown. Written only where the fork can actually route without the
			# player, so switching one to Player Choice drops the flag rather than leaving it lurking to
			# take effect again if the resolution is ever switched back.
			if bool(data.get("silent", false)) and fork_can_be_silent(out):
				out["silent"] = true
			else:
				out.erase("silent")
			# A Random fork the player picks at after enough visits. Written only where it takes effect,
			# as the silent flag is: `out` already carries the resolution and that flag.
			out[ForkResolver.CHOICE_AFTER_VISITS_KEY] = int(
				data.get(ForkResolver.CHOICE_AFTER_VISITS_KEY, 0)
			)
			var visits_needed: int = ForkResolver.choice_after_visits(out)
			if visits_needed > 0:
				out[ForkResolver.CHOICE_AFTER_VISITS_KEY] = visits_needed
			else:
				out.erase(ForkResolver.CHOICE_AFTER_VISITS_KEY)
			# Any arrangement of its choices onto the setting's backdrop.
			out["layout"] = normalize_layout_slots(data.get("layout", {}))
			_carry_scene_override(out, data)
		"minigame":
			out["game"] = str(data.get("game", ""))
			_carry_scene_override(out, data)
		"checkpoint":
			# A save point between rounds — its banner label, and any arrangement of its controls onto
			# the setting's backdrop.
			out["name"] = str(data.get("name", ""))
			out["layout"] = normalize_layout_slots(data.get("layout", {}))
			_carry_scene_override(out, data)
			# Dropped on the way out, so a journey authored before checkpoints auto-saved stops carrying
			# it after its first re-save. It rewarded pressing CONTINUE instead of taking the break, and
			# there is no longer a break to skip: reaching the checkpoint saves either way.
			out.erase("continue_reward")
	# Counter deltas can ride on ANY node type (a round bumps "belt", a storyboard bumps "arousal"),
	# so normalize them here rather than per type. Cleaned to {name:int}; dropped entirely when empty
	# so the schema stays lean (mirrors how set_flags only appears when non-empty).
	var counters: Dictionary = clean_counter_deltas(data.get("set_counters", {}))
	if counters.is_empty():
		out.erase("set_counters")
	else:
		out["set_counters"] = counters
	return out


# A node's own backdrop and music, overriding whatever its setting would have supplied. Kept for the
# three surfaces that have no other way to say "just this once": a storyboard already has both fields,
# and a round's picture is its video.
#
# The media paths themselves are replaced by pooled rels during the save; this only decides which keys
# survive. Absent rather than blank when unset, so an untouched node's JSON does not grow four fields
# saying nothing.
static func _carry_scene_override(out: Dictionary, data: Dictionary) -> void:
	var image: String = str(data.get("image", ""))
	if image != "":
		out["image"] = image
		out["image_fit"] = str(data.get("image_fit", ""))
	else:
		out.erase("image")
		out.erase("image_fit")

	var bgm: String = str(data.get("bgm", ""))
	if bgm != "":
		out["bgm"] = bgm
		out["bgm_volume"] = clampf(float(data.get("bgm_volume", DEFAULT_BGM_VOLUME)), 0.0, 1.0)
	else:
		out.erase("bgm")
		out.erase("bgm_volume")


# ── Editor normal form ───────────────────────────────────────────────────────
# The builder's node editors give a node the keys they edit the first time it is shown: a storyboard's
# filler block and each line's stage list, a shop's selection settings, a round's type and channel maps.
# Done at the moment a node was clicked, that changed the model under the canvas — the warning badges
# were worked out again for the whole graph, and the journey read as unsaved though nothing was edited.
#
# This does the same once, when the journey is loaded (and when a node is created), so opening an editor
# finds every key already in place and writes nothing. Only the editor writes whose result the save
# cannot tell apart from the key being absent are here — coerce_node_save_data, coerce_pool_entry and the
# media save fill, coerce or drop exactly these keys — so the saved journey.json and every runtime
# reading of it are unchanged. Left in the editors on purpose: the shop's count clamp and a loop
# condition's default item (both follow the item registry, which can change after load), and the legacy
# migrations (old boss-modifier sensory kinds, cursed / blessed rounds), which change what is saved.
#
# In place, idempotent: normalising a normalised node writes nothing that differs.
static func normalize_node_for_editor(node: Dictionary) -> void:
	var data: Variant = node.get("data")
	if not (data is Dictionary):
		return
	match str(node.get("type", "")):
		"storyboard":
			_normalize_storyboard_for_editor(data)
		"shop":
			_normalize_shop_for_editor(data)
		"round":
			_normalize_round_for_editor(data)


# _make_filler_expander, the lines list and _add_stage_editor's per-line stage. The save rebuilds the
# filler (dropped while off) and the lines (stage omitted while empty) from these.
static func _normalize_storyboard_for_editor(data: Dictionary) -> void:
	data["filler"] = normalize_storyboard_filler(data.get("filler", {}))
	if not data.has("lines"):
		data["lines"] = []
	var lines: Variant = data["lines"]
	if not (lines is Array):
		return  # malformed — left for the editor to meet as it always has
	for line: Variant in lines as Array:
		if line is Dictionary and not ((line as Dictionary).get("stage", null) is Array):
			(line as Dictionary)["stage"] = []


# _make_side_shop_editor's defaults, and its count as an int (JSON loads it as a float; the save int()s it
# either way). The clamp against the item registry stays in the editor.
static func _normalize_shop_for_editor(data: Dictionary) -> void:
	_fill_default(data, "mode", "pool")
	if not (data.get("count") is int):
		data["count"] = int(data.get("count", 3))
	_fill_default(data, "items", [])
	_fill_default(data, "guaranteed", [])
	_fill_default(data, "excluded", [])
	_fill_default(data, "price_multiplier", 1.0)


# The round editor's defaults, for the panels it builds: the warmup toggle always; round type, boss
# modifiers, sensory list and the axis / vib maps on a round that is not a pool (its boss, effect and media
# panels); and on a pool round, its entry list and each entry's axis / vib maps and boss defaults (the
# entry's own boss expander). The save writes the round's type, modifiers, sensory list and channel maps
# whatever the model holds, and coerce_pool_entry defaults every entry key added here.
static func _normalize_round_for_editor(data: Dictionary) -> void:
	_fill_default(data, "is_warmup", false)
	if str(data.get("round_type", "normal")) != "pool":
		_fill_default(data, "round_type", "normal")
		_fill_default(data, "boss_modifiers", [])
		_fill_default(data, "sensory", [])
		_fill_default(data, "axis_scripts", {})
		_fill_default(data, "vib_scripts", {})
		return
	_fill_default(data, "pool_entries", [])
	var entries: Variant = data["pool_entries"]
	if not (entries is Array):
		return  # malformed — left for the editor to meet as it always has
	for entry: Variant in entries as Array:
		if entry is Dictionary:
			_fill_default(entry, "axis_scripts", {})
			_fill_default(entry, "vib_scripts", {})
			_fill_default(entry, "round_type", "normal")
			_fill_default(entry, "boss_modifiers", [])
			_fill_default(entry, "sensory", [])


# Sets out[key] = default only when key is absent. Used for collection fields whose present
# value is already deep-copied into `out`, so we must not reassign and re-alias the source.
static func _fill_default(out: Dictionary, key: String, default: Variant) -> void:
	if not out.has(key):
		out[key] = default


# Drops effect_overrides for effects the round no longer selects (in effects[] or sensory[]).
# Un-ticking an effect leaves its tuning in place during editing (re-tick restores it), but the
# save prunes the orphans so on-disk diffs stay lean. Mutates `out` in place.
static func _prune_orphan_overrides(out: Dictionary) -> void:
	var overrides: Dictionary = out.get("effect_overrides", {})
	if overrides.is_empty():
		return
	var live: Dictionary = {}
	for nm: Variant in out.get("effects", []):
		live[str(nm)] = true
	for nm: Variant in out.get("sensory", []):
		live[str(nm)] = true
	for nm: String in overrides.keys():
		if not live.has(nm):
			overrides.erase(nm)


# ── Pool round (random encounter) ─────────────────────────────────────────────
# A pool round holds several media-set entries; the runtime weighted-picks one as
# the "encounter" each play. Each entry is just media + a name + a spawn weight
# (deep-copied so a coerced entry never aliases the editor's live dicts). At save
# the media paths are pooled into content/ by _save_round_node_media; at scan they
# resolve back to absolute — same as a normal round's media, per entry.
# The effect settings a pool encounter keeps for itself: all of an effect round's when the encounter is one,
# a boss's forced effects when it is a boss, and nothing for a normal one. The round takes them over when
# the encounter is the one rolled (GameLoop._resolve_pool_round), so two videos in one pool can each have
# their own effects.
static func pool_entry_effect_config(entry: Dictionary) -> Dictionary:
	var config: Dictionary = {}
	match str(entry.get("round_type", "normal")):
		"effect":
			config = normalize_effect_round(entry)
		"boss":
			var forced: Dictionary = normalize_effect_round(entry)
			config = {
				"effects": forced["effects"],
				"effect_overrides": forced["effect_overrides"],
				"replacement_audio": forced["replacement_audio"],
			}
		_:
			return {}
	_prune_orphan_overrides(config)  # drop tuning for effects no longer ticked
	return config


static func coerce_pool_entry(e: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"name": str(e.get("name", "")),
		"video_path": str(e.get("video_path", "")),
		"funscript_path": str(e.get("funscript_path", "")),
		"axis_scripts": (e.get("axis_scripts", {}) as Dictionary).duplicate(true),
		"vib_scripts": (e.get("vib_scripts", {}) as Dictionary).duplicate(true),
		"weight": maxi(1, int(e.get("weight", 1))),
		# Per-entry round type: a rolled encounter can play as a normal round, a boss or an effect round
		# (the round adopts the picked entry's type at runtime). Boss and effect carry their own config.
		"round_type": str(e.get("round_type", "normal")),
	}
	out.merge(pool_entry_effect_config(e), true)
	if str(out["round_type"]) == "boss":
		out["boss_modifiers"] = (e.get("boss_modifiers", []) as Array).duplicate(true)
		out["boss_tagline"] = str(e.get("boss_tagline", ""))
		out["boss_image"] = str(e.get("boss_image", ""))
		out["sensory"] = (e.get("sensory", []) as Array).duplicate(true)
		# The entry's OWN authored encounter — normalized and dropped when it would do nothing,
		# exactly as a round's own timeline is. Its media is pooled later by _save_round_node_media,
		# like the rest of the entry's assets.
		var raw_timeline: Variant = e.get("timeline", {})
		if raw_timeline is Dictionary:
			var timeline: Dictionary = RoundTimeline.normalize(raw_timeline)
			if not RoundTimeline.is_empty(timeline):
				out["timeline"] = timeline
	return out


# Per-entry spawn weights (≥1) for the runtime pick. Pair with
# ForkResolver.weighted_pick(weights, randi() % sum(weights)).
static func pool_entry_weights(entries: Array) -> Array:
	var w: Array = []
	for e: Variant in entries:
		w.append(maxi(1, int((e as Dictionary).get("weight", 1))))
	return w


# Each entry's chance of being the one rolled, in percent (summing to 100), from the same weights the
# runtime draws with (pool_entry_weights). A weight below 1 counts as 1 there, so a pool whose weights are
# all 0 rolls every entry equally, and so does this. The no-repeat filter is left out: it changes the odds
# during a run, and the builder shows the odds a fresh run starts with.
static func pool_entry_chances(entries: Array) -> Array:
	var weights: Array = pool_entry_weights(entries)
	var total: int = 0
	for weight: int in weights:
		total += weight
	var chances: Array = []
	for weight: int in weights:
		chances.append(100.0 * weight / total)
	return chances


# The name the "ENCOUNTER!" card shows for a drawn pool entry, or "" for none. Only a name the author wrote
# counts. The builder fills an empty name in from the video's file name when a video is dropped (and a bulk
# add does the same), and that is a file name, not a name for the player — so a name that IS the video's
# file name is treated as no name. Compared as the save pools it: content/<file name>__<fingerprint>.<ext>
# keeps a cleaned-up copy of the file name, and the name is cleaned up the same way, so an auto-filled name
# is still recognised once the journey is saved. Compared whatever the case, since a bulk add may take the
# name from the funscript's file. A name typed to match the file name reads as none too.
static func authored_encounter_name(entry: Dictionary) -> String:
	var entry_name: String = str(entry.get("name", "")).strip_edges()
	if entry_name == "":
		return ""
	var video: String = str(entry.get("video_path", ""))
	if video != "" and _pooled_prefix(entry_name).to_lower() == _pooled_prefix(video).to_lower():
		return ""
	return entry_name


# A chance as the builder shows it beside a weight: "≈ 25%". A share too small to round to 1% says "< 1%"
# rather than a misleading 0%.
static func chance_text(percent: float) -> String:
	if percent > 0.0 and percent < 0.5:
		return "< 1%"
	return "≈ %d%%" % roundi(percent)


# Weights for a NO-REPEAT pool draw: an entry whose video already played this run (its video_path is
# in `played`, a {video_path: true} set) gets weight 0 so it's skipped — UNLESS every entry has
# played, in which case the full weights are returned (repeat rather than dead-end). Pure; pairs with
# pool_entry_weights.
static func pool_draw_weights(entries: Array, played: Dictionary) -> Array:
	var base: Array = pool_entry_weights(entries)
	var filtered: Array = []
	var any_unplayed: bool = false
	for i in entries.size():
		var vp: String = str((entries[i] as Dictionary).get("video_path", ""))
		if vp != "" and played.has(vp):
			filtered.append(0)
		else:
			filtered.append(int(base[i]))
			any_unplayed = true
	return filtered if any_unplayed else base


# Every animated image source the graph references, deduped. `animated_exts` is passed in (the
# caller owns the "what can ffmpeg bake" question — see MediaPoolService.ANIMATED_EXTENSIONS) so
# this stays pure data.
#
# The builder blocks a save when any of these exist and ffmpeg can't run: an animated image MUST be
# converted (Godot has no GIF decoder), and unlike video transcoding that isn't optional — an
# unbaked GIF ships as a blank image.
static func graph_animated_image_sources(graph: Dictionary, animated_exts: Array) -> Array:
	var out: Dictionary = {}
	for id: String in graph.get("nodes", {}):
		var n: Dictionary = graph["nodes"][id]
		var d: Dictionary = n.get("data", {})
		match str(n.get("type", "")):
			"round":
				_note_animated(out, str(d.get("boss_image", "")), animated_exts)
				for pe: Variant in d.get("pool_entries", []):
					_note_animated(
						out, str((pe as Dictionary).get("boss_image", "")), animated_exts
					)
			"storyboard":
				_note_animated(out, str(d.get("image", "")), animated_exts)
				for line: Variant in d.get("lines", []):
					_note_animated(out, str((line as Dictionary).get("image", "")), animated_exts)
			"fork":
				for e: Variant in n.get("out", []):
					_note_animated(out, str((e as Dictionary).get("image_path", "")), animated_exts)
	return out.keys()


static func _note_animated(out: Dictionary, path: String, animated_exts: Array) -> void:
	if path != "" and path.get_extension().to_lower() in animated_exts:
		out[path] = true


# ── Journey identity ─────────────────────────────────────────────────────────

# Minimum FHJ version required to safely open a journey written by this build. Stamped as
# "MinVersion"; JourneySelect warns when the running app is older. A MAINTAINED FLOOR, not the
# live app version — bump it only when a save introduces a feature/format an older app can't
# read, so a plain re-save doesn't inflate the requirement.
const JOURNEY_MIN_APP_VERSION: String = "0.6.0"

# The floor a journey needs once it KEEPS video that older builds would have re-encoded to H.264. Those
# builds decode H.264 only, so they would install such a journey happily, show its card, start the round,
# and display nothing — the failure has to land at LOAD, where JourneySelect can explain it, rather than
# in the middle of play where it reads as a broken journey.
const JOURNEY_MIN_APP_VERSION_WIDE_CODECS: String = "0.8.4"

# The floor a journey needs once it places a mini-game. An older build walks onto a node type it has never
# heard of, so the journey has to be refused at load, where JourneySelect explains why.
const JOURNEY_MIN_APP_VERSION_MINIGAMES: String = "0.9.2"

# The floor a journey needs once it places a game newer than that (MiniGameLibrary.NEWER_KINDS), or a fork with more
# choices than older builds' fork screen could lay out.
const JOURNEY_MIN_APP_VERSION_NEWER_GAMES: String = "0.9.3"
# Older builds show a fork's choices as one row of cards that fits this many.
const OLDER_BUILDS_FORK_CHOICES: int = 4

# The floor a journey needs once it places a game added in 1.0.0 (MiniGameLibrary.KINDS_FROM_1_0_0).
const JOURNEY_MIN_APP_VERSION_1_0_0_GAMES: String = "1.0.0"

# The floor a sequel needs once a continued run can begin somewhere START does not lead to (JourneySequel
# .begins_beyond_start). An older build starts every run at START, so that part of it could never be played.
const JOURNEY_MIN_APP_VERSION_SEQUEL_STARTS: String = "1.0.0"

# The floor a sequel needs once it doesn't continue from some of the earlier journey's endings (JourneySequel
# .leaves_out_endings). An older build ignores DoesNotFollow and OtherEndings and continues from every ending,
# the very thing the author shut off.
const JOURNEY_MIN_APP_VERSION_SEQUEL_STOPS: String = "1.0.0"

# The floor a journey needs once a loop of it leans on what 1.0.0 added: a newer exit rule, or the safety
# limit (LoopRules.graph_needs_1_0_0). An older build never meets such a rule and has no limit, so the
# loop would not end.
const JOURNEY_MIN_APP_VERSION_LOOP_RULES: String = "1.0.0"


# The MinVersion a save should stamp: the highest floor any of the journey's content needs, or "" for
# the standing one. Each floor is at least as new as the one before it, so the newest that applies wins.
static func content_min_version(
	keeps_wide_codecs: bool,
	places_minigames: bool,
	needs_newer_build: bool = false,
	places_1_0_0_games: bool = false,
	begins_beyond_start: bool = false,
	leaves_out_endings: bool = false,
	loops_need_1_0_0: bool = false
) -> String:
	if loops_need_1_0_0:
		return JOURNEY_MIN_APP_VERSION_LOOP_RULES
	if leaves_out_endings:
		return JOURNEY_MIN_APP_VERSION_SEQUEL_STOPS
	if begins_beyond_start:
		return JOURNEY_MIN_APP_VERSION_SEQUEL_STARTS
	if places_1_0_0_games:
		return JOURNEY_MIN_APP_VERSION_1_0_0_GAMES
	if needs_newer_build:
		return JOURNEY_MIN_APP_VERSION_NEWER_GAMES
	if places_minigames:
		return JOURNEY_MIN_APP_VERSION_MINIGAMES
	if keeps_wide_codecs:
		return JOURNEY_MIN_APP_VERSION_WIDE_CODECS
	return ""


# Whether the graph needs a newer build than the first mini-games did (JOURNEY_MIN_APP_VERSION_NEWER_GAMES): a newer
# game kind on a mini-game node, a Quick-Time Event with Hold or Mash prompts in a boss encounter, or a fork with more
# choices than older builds could lay out.
static func graph_needs_newer_build(graph: Dictionary, library: Array) -> bool:
	for node: Variant in (graph.get("nodes", {}) as Dictionary).values():
		if not (node is Dictionary):
			continue
		if (
			str((node as Dictionary).get("type", "")) == "fork"
			and ((node as Dictionary).get("out", []) as Array).size() > OLDER_BUILDS_FORK_CHOICES
		):
			return true
		var data: Dictionary = (node as Dictionary).get("data", {})
		for game_id: Variant in RoundTimeline.qte_games_on_node(data):
			var qte: Dictionary = MiniGameLibrary.find(library, str(game_id))
			if str(qte.get("kind", "")) == QuickTimeEventGame.KIND:
				if QuickTimeEventGame.needs_newer_build(qte.get("knobs", {})):
					return true
		if str((node as Dictionary).get("type", "")) != "minigame":
			continue
		var definition: Dictionary = MiniGameLibrary.find(library, str(data.get("game", "")))
		if str(definition.get("kind", "")) in MiniGameLibrary.NEWER_KINDS:
			return true
	return false


# Whether a mini-game node in the graph plays a game of one of `kinds`.
static func graph_places_a_game_of(graph: Dictionary, library: Array, kinds: Array) -> bool:
	for node: Variant in (graph.get("nodes", {}) as Dictionary).values():
		if not (node is Dictionary) or str((node as Dictionary).get("type", "")) != "minigame":
			continue
		var data: Dictionary = (node as Dictionary).get("data", {})
		var definition: Dictionary = MiniGameLibrary.find(library, str(data.get("game", "")))
		if str(definition.get("kind", "")) in kinds:
			return true
	return false


# Whether anything in the graph plays a mini-game: a mini-game node, or a QTE in a boss encounter.
static func graph_has_minigames(graph: Dictionary) -> bool:
	for node: Variant in (graph.get("nodes", {}) as Dictionary).values():
		if not (node is Dictionary):
			continue
		if str((node as Dictionary).get("type", "")) == "minigame":
			return true
		var data: Dictionary = (node as Dictionary).get("data", {})
		if not RoundTimeline.qte_games_on_node(data).is_empty():
			return true
	return false


# A stable, globally-unique id for a journey, minted ONCE and preserved across every later save
# (see stamp_journey_identity). Journeys travel between users, so this is 128 bits of randomness
# rather than anything machine- or counter-derived — two authors must never mint the same id.
# Prefixed like node ids ("n_…") so it reads unambiguously in journey.json.
#
# This exists so other content can refer to a journey durably: Name and FolderName are both
# user-renameable, so neither can anchor anything.
static func new_journey_id() -> String:
	return "j_%08x%08x%08x%08x" % [randi(), randi(), randi(), randi()]


# Stamps journey-level identity + version fields onto a journey.json meta dict, in place.
#
# Every writer of a permanent journey routes through here (the builder's save and the
# randomizer's keep) so the two can't drift — the randomizer previously wrote journeys with no
# version stamps at all because it builds its own meta block.
#
# `existing_id` carries the id forward: it MUST be stable for the life of the journey, so it is
# minted only when absent. Renaming a journey keeps its id (same journey); a fresh save mints a
# new one.
#
# `min_version` raises the floor above the standing one for a journey whose CONTENT needs a newer app —
# today that means keeping video an older decoder can't play. Blank means "nothing special", which is
# the normal case.
static func stamp_journey_identity(
	meta: Dictionary, existing_id: String = "", min_version: String = ""
) -> void:
	var id: String = existing_id.strip_edges()
	if id == "":
		id = new_journey_id()
	meta["JourneyId"] = id
	# The exact build that wrote the file (informational) + the floor needed to open it.
	meta["CreatedWith"] = str(ProjectSettings.get_setting("application/config/version", ""))
	meta["MinVersion"] = min_version if min_version != "" else JOURNEY_MIN_APP_VERSION


# ── Item templates ───────────────────────────────────────────────────────────


# A stable per-node id, minted when an item is created and persisted to journey.json
# as "NodeId". JourneyGraph.build_graph uses it as the graph node key, so ids survive
# saves — the anchor that lets redirect edges (skip/converge) and Test-From-Here seeks
# reference a node. Random rather than a counter so copy/paste (across items, paths, or
# journeys) can't collide; build_graph also guards against a stray duplicate.
static func new_node_id() -> String:
	return "n_%08x%08x" % [randi(), randi()]


# ── Custom journey items ─────────────────────────────────────────────────────
# Author-defined, journey-scoped items: a name + description, and either an effect BUNDLE (a
# "modifier" that, when used, applies its tuned effects for the duration) or a "key" (owned for fork
# gating, never manually used). Stored in the journey meta; loaded into InventoryService each run.
# Effects are resolved {kind, params} dicts — the same shape built-in items use — so the C# runtime
# consumes them directly. Ids are minted once and preserved so award/shop/gate references survive edits.
const ITEM_CATEGORIES: Array = ["modifier", "key", "override"]
const ITEM_DEFAULT_DURATION_MS: int = 30000


static func new_item_id() -> String:
	return "itm_%08x%08x" % [randi(), randi()]


# Runtime (snake-case) shape → journey.json (PascalCase envelope; effect param dicts stay lowercase).
static func coerce_journey_item(item: Dictionary) -> Dictionary:
	var category: String = str(item.get("category", "modifier"))
	if not ITEM_CATEGORIES.has(category):
		category = "modifier"
	var out: Dictionary = {
		"Id": str(item.get("id", "")),
		"Name": str(item.get("name", "")),
		"Description": str(item.get("description", "")),
		"Category": category,
		"Price": maxi(0, int(item.get("price", 0))),
	}
	# Optional icon (pooled path written by the save; the author's source path in the editor model).
	if str(item.get("image", "")) != "":
		out["Image"] = str(item.get("image", ""))
	if category == "key":
		return out
	# The use sound rides EVERY usable category, so it is written before the per-category branches
	# below return. Only when set: an item without one keeps the standard click, and writing a blank
	# would put a dead key in every saved journey.
	if str(item.get("sound", "")) != "":
		out["Sound"] = str(item.get("sound", ""))
		out["SoundVolume"] = clampf(float(item.get("sound_volume", 1.0)), 0.0, 1.0)
	if category == "override":
		# An override carries a funscript BUNDLE (main + axes + vibes); the save has already rewritten the
		# paths to pooled content/ rels. DurationMs is the derived clip length (0 when unknown — the runtime
		# bundle recomputes it), kept for shop display. It can ALSO carry an effects bundle (applied while it
		# plays), same shape a modifier uses.
		out["ImmuneToEffects"] = bool(item.get("immune_to_effects", false))
		out["DurationMs"] = maxi(0, int(item.get("duration_ms", 0)))
		# How long it plays (looping or cutting the script) — only when set; absent plays it once.
		if int(item.get("play_ms", 0)) > 0:
			out["PlayMs"] = int(item["play_ms"])
		out["Scripts"] = _coerce_override_scripts(item.get("scripts", {}))
		var override_effects: Array = []
		for e: Variant in item.get("effects", []):
			if e is Dictionary:
				override_effects.append((e as Dictionary).duplicate(true))
		out["Effects"] = override_effects
		var override_trim: Dictionary = item.get("trim", {})
		if not override_trim.is_empty():
			out["Trim"] = {
				"InMs": int(override_trim.get("in_ms", 0)),
				"OutMs": int(override_trim.get("out_ms", 0))
			}
		return out
	out["DurationMs"] = maxi(0, int(item.get("duration_ms", ITEM_DEFAULT_DURATION_MS)))
	var effects_out: Array = []
	for e: Variant in item.get("effects", []):
		if e is Dictionary:
			effects_out.append((e as Dictionary).duplicate(true))
	out["Effects"] = effects_out
	return out


static func coerce_journey_items(items: Array) -> Array:
	var out: Array = []
	for it: Variant in items:
		if it is Dictionary:
			out.append(coerce_journey_item(it))
	return out


# journey.json (PascalCase) → runtime (snake-case). A "key" gets kind:"key" so InventoryService
# refuses manual use and fork gating works by id; a "modifier" carries its effects bundle.
static func parse_journey_item(raw: Dictionary) -> Dictionary:
	var category: String = str(raw.get("Category", "modifier"))
	if not ITEM_CATEGORIES.has(category):
		category = "modifier"
	# Heal a missing/blank id on read. An empty id is always broken — InventoryService.LoadJourneyItems
	# skips it and no fork can gate on "" — so minting one here (durable on the next save) can only fix
	# a broken item, never break a valid reference. Guards against legacy / mid-development id-less items.
	var id: String = str(raw.get("Id", "")).strip_edges()
	if id == "":
		id = new_item_id()
	var item: Dictionary = {
		"id": id,
		"name": str(raw.get("Name", "")),
		"description": str(raw.get("Description", "")),
		"category": category,
		"price": int(raw.get("Price", 0)),
	}
	if str(raw.get("Image", "")) != "":
		item["image"] = str(raw.get("Image", ""))
	if category == "key":
		item["kind"] = "key"
		return item
	if str(raw.get("Sound", "")) != "":
		item["sound"] = str(raw.get("Sound", ""))
		item["sound_volume"] = clampf(float(raw.get("SoundVolume", 1.0)), 0.0, 1.0)
	if category == "override":
		# No `kind` — activation is category-driven (InventoryService branches on category=="override"),
		# so it stays manually usable (unlike a key). Scripts resolve to absolute in the scanner.
		item["immune_to_effects"] = bool(raw.get("ImmuneToEffects", false))
		item["duration_ms"] = int(raw.get("DurationMs", 0))
		if int(raw.get("PlayMs", 0)) > 0:
			item["play_ms"] = int(raw["PlayMs"])
		item["scripts"] = _parse_override_scripts(raw.get("Scripts", {}))
		var override_effects: Array = []
		for e: Variant in raw.get("Effects", []):
			if e is Dictionary:
				override_effects.append((e as Dictionary).duplicate(true))
		item["effects"] = override_effects
		var raw_trim: Dictionary = raw.get("Trim", {})
		if not raw_trim.is_empty():
			item["trim"] = {
				"in_ms": int(raw_trim.get("InMs", 0)), "out_ms": int(raw_trim.get("OutMs", 0))
			}
		return item
	item["duration_ms"] = int(raw.get("DurationMs", ITEM_DEFAULT_DURATION_MS))
	var effects: Array = []
	for e: Variant in raw.get("Effects", []):
		if e is Dictionary:
			effects.append((e as Dictionary).duplicate(true))
	item["effects"] = effects
	return item


# How long an item lasts when used, as its card shows it: an override's play length when it has one (a
# looping or cut override), else the item's own duration — an override's clip length, a modifier's timer.
static func item_play_ms(item: Dictionary) -> int:
	var play_ms: int = int(item.get("play_ms", 0))
	return play_ms if play_ms > 0 else int(item.get("duration_ms", 0))


static func parse_journey_items(raw: Array) -> Array:
	var out: Array = []
	for r: Variant in raw:
		if r is Dictionary:
			out.append(parse_journey_item(r))
	return out


# Override script bundle: runtime {main, axes{name:path}, vibes{ch(int):path}} ⇄ journey.json
# {Main, Axes{name:path}, Vibes{ch(str):path}}. Paths are pooled content/ rels on disk (the save
# rewrites the author's sources); the scanner resolves them to absolute on load. Empty channels drop.
static func _coerce_override_scripts(scripts: Dictionary) -> Dictionary:
	var out: Dictionary = {"Main": str(scripts.get("main", ""))}
	var axes: Dictionary = {}
	for axis_name: Variant in scripts.get("axes", {}):
		axes[str(axis_name)] = str(scripts["axes"][axis_name])
	if not axes.is_empty():
		out["Axes"] = axes
	var vibes: Dictionary = {}
	for channel: Variant in scripts.get("vibes", {}):
		vibes[str(channel)] = str(scripts["vibes"][channel])
	if not vibes.is_empty():
		out["Vibes"] = vibes
	return out


static func _parse_override_scripts(raw: Dictionary) -> Dictionary:
	var axes: Dictionary = {}
	for axis_name: Variant in raw.get("Axes", {}):
		axes[str(axis_name)] = str(raw["Axes"][axis_name])
	var vibes: Dictionary = {}
	for channel: Variant in raw.get("Vibes", {}):
		vibes[int(channel)] = str(raw["Vibes"][channel])  # runtime uses int channel keys (0/1)
	return {"main": str(raw.get("Main", "")), "axes": axes, "vibes": vibes}


# ── Characters (the storyboard cast) ────────────────────────────────────────
# Journey-level cast, each carrying its OWN portraits (expressions) and placements (position/size boxes
# tuned to that character's art). A storyboard line's `stage` is a LIST of {character, portrait,
# placement} — position and expression chosen independently. Durable `chr_…` / `por_…` ids (blank-id
# heal on read). Portraits pool like any in-game image; placements are pure fraction boxes that a
# portrait fills by HEIGHT (JourneyImage.STRETCH_FIT_HEIGHT), so every expression of a character
# stands the same height in the same box whatever its own crop.

# Seed ids for the three positions every character starts with (draggable/tunable afterward).
const CHARACTER_SIDES: Array = ["left", "center", "right"]

# Code defaults for the three seeded positions {id: box}. Screen-space fractions; a portrait aspect-fits
# the box. New characters copy these into their own Placements; also the fallback for a stale reference.
const PLACEMENT_BUILTINS: Dictionary = {
	"left": {"name": "Left", "x": 0.0, "y": 0.10, "w": 0.40, "h": 0.76},
	"center": {"name": "Center", "x": 0.30, "y": 0.10, "w": 0.40, "h": 0.76},
	"right": {"name": "Right", "x": 0.60, "y": 0.10, "w": 0.40, "h": 0.76},
}
# Matches the storyboard line BGM default, so a setting's music arrives at the level authors already
# expect from the field it replaces.
const DEFAULT_BGM_VOLUME: float = 0.6
# What the give-up button and its confirm card say when the journey doesn't name it (FinishLabel blank).
const DEFAULT_FINISH_LABEL: String = "I came"
# What its hold overlay says when neither the journey (FinishHoldText) nor the round's aftercare link names it.
const DEFAULT_FINISH_HOLD_TEXT: String = "HOLD TO FINISH"
# A placed element can never be smaller than this fraction of the image, so it stays grabbable in the
# editor and clickable in play. Mirrors PLACEMENT_MIN_SIZE's reasoning for cast boxes.
const LAYOUT_SLOT_MIN: float = 0.04
const PLACEMENT_MIN_SIZE: float = 0.05  # a box can't be smaller than this fraction, so it stays grabbable


# A placement box (w, h as screen fractions) scaled UNIFORMLY by a corner drag of (dw, dh): the
# box keeps its shape, driven by whichever axis the hand moved more in relative terms so a mostly-
# vertical and a mostly-horizontal pull both read as intended. A clamp on one axis is applied to
# both, so hitting a limit never reshapes the box on the way. Returns the new (w, h).
static func scale_placement_uniform(w: float, h: float, dw: float, dh: float) -> Vector2:
	w = maxf(w, PLACEMENT_MIN_SIZE)
	h = maxf(h, PLACEMENT_MIN_SIZE)
	var k: float = 1.0 + (dh / h if absf(dh / h) >= absf(dw / w) else dw / w)
	var kw: float = clampf(w * k, PLACEMENT_MIN_SIZE, 1.0) / w
	var kh: float = clampf(h * k, PLACEMENT_MIN_SIZE, 1.0) / h
	var applied: float = minf(kw, kh) if k >= 1.0 else maxf(kw, kh)
	return Vector2(
		clampf(w * applied, PLACEMENT_MIN_SIZE, 1.0), clampf(h * applied, PLACEMENT_MIN_SIZE, 1.0)
	)


static func new_character_id() -> String:
	return "chr_%08x%08x" % [randi(), randi()]


static func new_portrait_id() -> String:
	return "por_%08x%08x" % [randi(), randi()]


static func new_placement_id() -> String:
	return "plc_%08x%08x" % [randi(), randi()]


# The three positions a fresh character starts with (copied from the built-in boxes, then tunable).
static func default_character_placements() -> Array:
	var out: Array = []
	for bid: String in CHARACTER_SIDES:
		var d: Dictionary = PLACEMENT_BUILTINS[bid]
		out.append(
			{"id": bid, "name": str(d["name"]), "x": d["x"], "y": d["y"], "w": d["w"], "h": d["h"]}
		)
	return out


# ── Character coerce/parse (runtime snake ⇄ journey.json PascalCase) ─────────


static func coerce_journey_character(c: Dictionary) -> Dictionary:
	return {
		"Id": str(c.get("id", "")),
		"Name": str(c.get("name", "")),
		"Portraits": coerce_portraits(c.get("portraits", [])),
		"Placements": coerce_journey_placements(c.get("placements", [])),
	}


static func coerce_journey_characters(list: Array) -> Array:
	var out: Array = []
	for c: Variant in list:
		if c is Dictionary:
			out.append(coerce_journey_character(c))
	return out


static func parse_journey_character(raw: Dictionary) -> Dictionary:
	var id: String = str(raw.get("Id", "")).strip_edges()
	if id == "":
		id = new_character_id()  # heal a blank id so the character is still referenceable
	var placements: Array = parse_journey_placements(raw.get("Placements", []))
	if placements.is_empty():
		placements = default_character_placements()  # self-heal: always give a character L/C/R to start
	return {
		"id": id,
		"name": str(raw.get("Name", "")),
		"portraits": parse_portraits(raw.get("Portraits", [])),
		"placements": placements,
	}


static func parse_journey_characters(raw: Array) -> Array:
	var out: Array = []
	for r: Variant in raw:
		if r is Dictionary:
			out.append(parse_journey_character(r))
	return out


# ── Portraits (a character's expressions; first = default) ──────────────────


static func coerce_portraits(list: Array) -> Array:
	var out: Array = []
	for p: Variant in list:
		if p is Dictionary:
			(
				out
				. append(
					{
						"Id": str((p as Dictionary).get("id", "")),
						"Name": str((p as Dictionary).get("name", "")),
						"Path": str((p as Dictionary).get("path", "")),
					}
				)
			)
	return out


static func parse_portraits(raw: Array) -> Array:
	var out: Array = []
	for p: Variant in raw:
		if p is Dictionary:
			var pid: String = str((p as Dictionary).get("Id", "")).strip_edges()
			if pid == "":
				pid = new_portrait_id()
			(
				out
				. append(
					{
						"id": pid,
						"name": str((p as Dictionary).get("Name", "")),
						"path": str((p as Dictionary).get("Path", "")),
					}
				)
			)
	return out


# Path of a character's portrait by id; falls back to the FIRST portrait (the default), or "" if none.
static func character_portrait_path(character: Dictionary, portrait_id: String) -> String:
	var portraits: Array = character.get("portraits", [])
	if portraits.is_empty():
		return ""
	for p: Variant in portraits:
		if p is Dictionary and str((p as Dictionary).get("id", "")) == portrait_id:
			return str((p as Dictionary).get("path", ""))
	return str((portraits[0] as Dictionary).get("path", ""))


# The character's default (first) portrait / placement id, for the speaker chip's implicit staging.
static func character_default_portrait(character: Dictionary) -> String:
	var portraits: Array = character.get("portraits", [])
	return str((portraits[0] as Dictionary).get("id", "")) if not portraits.is_empty() else ""


static func character_default_placement(character: Dictionary) -> String:
	var placements: Array = character.get("placements", [])
	return str((placements[0] as Dictionary).get("id", "")) if not placements.is_empty() else ""


# ── Placements (a character's position/size boxes) ──────────────────────────


static func coerce_journey_placement(p: Dictionary) -> Dictionary:
	return {
		"Id": str(p.get("id", "")),
		"Name": str(p.get("name", "")),
		"X": clampf(float(p.get("x", 0.0)), 0.0, 1.0),
		"Y": clampf(float(p.get("y", 0.0)), 0.0, 1.0),
		"W": clampf(float(p.get("w", 0.4)), PLACEMENT_MIN_SIZE, 1.0),
		"H": clampf(float(p.get("h", 0.76)), PLACEMENT_MIN_SIZE, 1.0),
	}


static func coerce_journey_placements(list: Array) -> Array:
	var out: Array = []
	for p: Variant in list:
		if p is Dictionary:
			out.append(coerce_journey_placement(p))
	return out


static func parse_journey_placement(raw: Dictionary) -> Dictionary:
	var id: String = str(raw.get("Id", "")).strip_edges()
	if id == "":
		id = new_placement_id()
	return {
		"id": id,
		"name": str(raw.get("Name", "")),
		"x": clampf(float(raw.get("X", 0.0)), 0.0, 1.0),
		"y": clampf(float(raw.get("Y", 0.0)), 0.0, 1.0),
		"w": clampf(float(raw.get("W", 0.4)), PLACEMENT_MIN_SIZE, 1.0),
		"h": clampf(float(raw.get("H", 0.76)), PLACEMENT_MIN_SIZE, 1.0),
	}


static func parse_journey_placements(raw: Array) -> Array:
	var out: Array = []
	for r: Variant in raw:
		if r is Dictionary:
			out.append(parse_journey_placement(r))
	return out


# Resolves a placement id to its box {x, y, w, h} within a character's OWN placements. Falls back to the
# character's first placement, then the code center default, so a portrait is never lost to a stale id.
static func resolve_placement(id: String, placements: Array) -> Dictionary:
	for p: Variant in placements:
		if p is Dictionary and str((p as Dictionary).get("id", "")) == id:
			var d: Dictionary = p
			return {
				"x": float(d.get("x", 0.0)),
				"y": float(d.get("y", 0.0)),
				"w": float(d.get("w", 0.4)),
				"h": float(d.get("h", 0.76)),
			}
	if not placements.is_empty():
		var f: Dictionary = placements[0]
		return {
			"x": float(f.get("x", 0.0)),
			"y": float(f.get("y", 0.0)),
			"w": float(f.get("w", 0.4)),
			"h": float(f.get("h", 0.76)),
		}
	var b: Dictionary = PLACEMENT_BUILTINS["center"]
	return {"x": b["x"], "y": b["y"], "w": b["w"], "h": b["h"]}


# ── Settings (reusable backdrop + score for a place) ────────────────────────
# A journey-level named place: its backgrounds (variants, exactly as a character has expressions) and
# the music that belongs to it. Storyboards, shops, checkpoints and forks reference one by id, so the
# same tavern art and tavern theme are authored once and changed in one place.
#
# The music is the part that earns its keep at runtime: because a setting is an IDENTITY, consecutive
# lines sharing one resolve to the same clip and the track is left alone instead of being restarted per
# line (see resolved_bgm and SettingMusic).


static func new_setting_id() -> String:
	return "set_%08x%08x" % [randi(), randi()]


static func new_background_id() -> String:
	return "bgd_%08x%08x" % [randi(), randi()]


static func coerce_backgrounds(list: Array) -> Array:
	var out: Array = []
	for b: Variant in list:
		if b is Dictionary:
			(
				out
				. append(
					{
						"Id": str((b as Dictionary).get("id", "")),
						"Name": str((b as Dictionary).get("name", "")),
						"Path": str((b as Dictionary).get("path", "")),
						"Fit": str((b as Dictionary).get("image_fit", "")),
						"FocusX": float((b as Dictionary).get("focus_x", 0.5)),
						"FocusY": float((b as Dictionary).get("focus_y", 0.5)),
						"Zoom": float((b as Dictionary).get("zoom", 1.0)),
					}
				)
			)
	return out


static func parse_backgrounds(raw: Array) -> Array:
	var out: Array = []
	for b: Variant in raw:
		if not (b is Dictionary):
			continue
		var d: Dictionary = b
		var id: String = str(d.get("Id", "")).strip_edges()
		if id == "":
			id = new_background_id()  # heal a blank id so the background stays referenceable
		(
			out
			. append(
				{
					"id": id,
					"name": str(d.get("Name", "")),
					"path": str(d.get("Path", "")),
					# How the art fills its frame, and — for a crop — where in the image the frame sits.
					# Blank fit keeps whatever framing the surface always used; a centred focus at zoom
					# 1.0 is exactly the engine's own crop, so an untouched background costs nothing.
					"image_fit": str(d.get("Fit", "")),
					"focus_x": _focus_from(d, "FocusX", "Align", ["left"], ["right"]),
					"focus_y": _focus_from(d, "FocusY", "Align", ["top"], ["bottom"]),
					"zoom": maxf(float(d.get("Zoom", 1.0)), 1.0),
				}
			)
		)
	return out


# One axis of the focal point, migrating the retired Align presets when the numeric field is absent.
# A journey authored against top/bottom/left/right keeps the framing it was given — the presets were
# always particular focal points, so this is a change of vocabulary rather than of meaning.
static func _focus_from(
	raw: Dictionary, key: String, legacy_key: String, at_zero: Array, at_one: Array
) -> float:
	if raw.has(key):
		return clampf(float(raw[key]), 0.0, 1.0)
	var legacy: String = str(raw.get(legacy_key, ""))
	if legacy in at_zero:
		return 0.0
	if legacy in at_one:
		return 1.0
	return 0.5


static func coerce_journey_setting(src: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"Id": str(src.get("id", "")),
		"Name": str(src.get("name", "")),
		"Backgrounds": coerce_backgrounds(src.get("backgrounds", [])),
		"Bgm": str(src.get("bgm", "")),
		"BgmVolume": float(src.get("bgm_volume", DEFAULT_BGM_VOLUME)),
	}
	# The place's own look. Only written once one is chosen, so a place without one saves exactly as before.
	var look: Dictionary = JourneyStyle.look_only(src.get("style", {}))
	if not look.is_empty():
		out["Style"] = look
	return out


static func coerce_journey_settings(list: Array) -> Array:
	var out: Array = []
	for c: Variant in list:
		if c is Dictionary:
			out.append(coerce_journey_setting(c))
	return out


static func parse_journey_setting(raw: Dictionary) -> Dictionary:
	var id: String = str(raw.get("Id", "")).strip_edges()
	if id == "":
		id = new_setting_id()
	return {
		"id": id,
		"name": str(raw.get("Name", "")),
		"backgrounds": parse_backgrounds(raw.get("Backgrounds", [])),
		"bgm": str(raw.get("Bgm", "")),
		"bgm_volume": float(raw.get("BgmVolume", DEFAULT_BGM_VOLUME)),
		# {} = the journey's style. A look only: a place carries no typeface, picture or sounds of its own.
		"style": JourneyStyle.look_only(raw.get("Style", {})),
	}


static func parse_journey_settings(raw: Array) -> Array:
	var out: Array = []
	for r: Variant in raw:
		if r is Dictionary:
			out.append(parse_journey_setting(r))
	return out


# The setting a reference names, or {} when it names nothing or something deleted. A stale reference
# resolves to nothing rather than to the wrong place: silently falling back to whichever setting sat at
# index 0 would dress a scene in another scene's clothes with nothing on screen to explain it.
static func setting_by_id(settings: Array, id: String) -> Dictionary:
	if id == "":
		return {}
	for c: Variant in settings:
		if c is Dictionary and str((c as Dictionary).get("id", "")) == id:
			return c
	return {}


# The background a reference names, falling back to the setting's FIRST. Unlike a stale setting, a
# stale background variant still has a right answer — the place is known, only the variant is not, and
# showing the default beats showing nothing.
static func setting_background(setting: Dictionary, background_id: String) -> Dictionary:
	var list: Array = setting.get("backgrounds", [])
	if list.is_empty():
		return {}
	if background_id != "":
		for b: Variant in list:
			if b is Dictionary and str((b as Dictionary).get("id", "")) == background_id:
				return b
	return list[0]


# ── Node layouts (UI arranged onto a setting's backdrop) ────────────────────
# A node may place its own controls ON its background instead of using the screen's default
# arrangement: a checkpoint's SAVE and CONTINUE onto a campfire and a doorway, a fork's choices onto
# painted doors, a shop's slots onto a shelf.
#
# Every rect is in the IMAGE's own 0-1 coordinates, NOT the screen's. A background carries crop framing
# and zoom, so the art shifts and rescales under a fixed screen position on a differently shaped window
# — a hotspot stored against the screen would drift off the thing it was placed on. JourneyImage owns
# the conversion both ways (image_to_screen / screen_to_image).
#
# `backing` draws a soft plate under the element. On by default: a label at whatever colour over an
# arbitrary painting is unreadable often enough that the safe answer should be the one nobody has to
# think about, and art with its own contrast can switch it off.

# A slot the author never moved. Centred and modest, so an un-arranged element is visible and obviously
# unplaced rather than hidden in a corner.
const LAYOUT_SLOT_DEFAULT: Dictionary = {"x": 0.35, "y": 0.42, "w": 0.30, "h": 0.16}


# Clamps a layout to what the editor and the runtime can both use, and drops anything malformed.
#
# ONE function for save and load, and the shape is unchanged by either — node data is stored in
# snake_case on disk (`setting`, `image`, `lines`), unlike the journey-level PascalCase blocks, so a
# layout needs no translation in between. Idempotent, so running it twice costs nothing and a
# hand-edited journey.json is repaired rather than trusted.
static func normalize_layout_slots(slots: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (slots is Dictionary):
		return out
	for key: Variant in slots as Dictionary:
		var slot: Variant = (slots as Dictionary)[key]
		if not (slot is Dictionary):
			continue
		var d: Dictionary = slot
		(
			out
			. set(
				str(key),
				{
					# Positions may sit slightly outside the art (an element half off the edge is a
					# legitimate look); sizes may not be smaller than a thing you can hit.
					"x": clampf(float(d.get("x", LAYOUT_SLOT_DEFAULT["x"])), -1.0, 2.0),
					"y": clampf(float(d.get("y", LAYOUT_SLOT_DEFAULT["y"])), -1.0, 2.0),
					"w": clampf(float(d.get("w", LAYOUT_SLOT_DEFAULT["w"])), LAYOUT_SLOT_MIN, 2.0),
					"h": clampf(float(d.get("h", LAYOUT_SLOT_DEFAULT["h"])), LAYOUT_SLOT_MIN, 2.0),
					"backing": bool(d.get("backing", true)),
					# Whether the control draws its border. Off leaves the art's own edge to mark it —
					# a painted door doesn't want a box drawn round it.
					"show_outline": bool(d.get("show_outline", true)),
					# Whether this element's words are drawn at all. Off makes it a pure hotspot over
					# the art — a door painted in the picture is already labelled, and a caption over it
					# says twice what the art says. The NAME is kept either way, because the builder,
					# the graph and the audit all still need something to call this choice.
					"show_label": bool(d.get("show_label", true)),
					# A shop slot may name the item that belongs in it — the sword on the wall hook.
					# Blank means the slot takes whatever the shop drew, which is how every slot behaved
					# before pinning existed.
					"item": str(d.get("item", "")),
					# Hex, or "" for the element's own accent. Stored as text rather than a Color so a
					# layout stays plain JSON and an unset colour is genuinely absent — a Color has no
					# "unset", and (0,0,0,0) would read as a deliberate transparent black.
					"plate": _hex_or_blank(d.get("plate", "")),
					"outline": _hex_or_blank(d.get("outline", "")),
					"text": _hex_or_blank(d.get("text", "")),
					# How a shop slot frames the item drawn into it (crop / fit / stretch, "" = crop).
					# Kept with the PLACEMENT, not the item: the same item can be cropped on one shop's
					# shelf and shown whole on another's, and its card and inventory art stay as they are.
					# A fork choice frames its own image instead (the edge's image_fit).
					"image_fit": _layout_fit_or_blank(d.get("image_fit", "")),
				}
			)
		)
	return out


const LAYOUT_FITS: Array = ["crop", "fit", "stretch"]


static func _layout_fit_or_blank(value: Variant) -> String:
	var fit: String = str(value)
	return fit if LAYOUT_FITS.has(fit) else ""


static func _hex_or_blank(value: Variant) -> String:
	var text: String = str(value).strip_edges()
	return text if Color.html_is_valid(text) else ""


# One of a slot's colours, or `fallback` when the author left it alone. The fallback is the element's
# own accent, so an untouched arrangement looks exactly as it did before colours existed.
static func slot_color(slot: Dictionary, key: String, fallback: Color) -> Color:
	var text: String = str(slot.get(key, "")).strip_edges()
	return Color.html(text) if Color.html_is_valid(text) else fallback


# Which item goes in each shop slot this visit, as an array of `slots` ids ("" for an empty slot).
#
# PINNED slots are honoured first: an author who put the sword on the wall hook means it, and letting a
# random draw take that spot first would make the arrangement decorative rather than meaningful.
# Everything else fills the unpinned slots in the order the shop drew it.
#
# A pinned item the shop did not draw this visit leaves its slot EMPTY rather than borrowing another
# item's spot. The hook was for the sword; putting a health potion there because the sword did not come
# up is a different shop from the one that was arranged.
static func assign_shop_slots(node: Dictionary, offered: Array, slots: int) -> Array:
	var assigned: Array = []
	assigned.resize(slots)
	assigned.fill("")

	var taken: Dictionary = {}
	for i: int in slots:
		var wanted: String = str(layout_slot(node, "slot_%d" % i).get("item", ""))
		if wanted == "" or not offered.has(wanted) or taken.has(wanted):
			continue
		assigned[i] = wanted
		taken[wanted] = true

	var spare: Array = []
	for id: Variant in offered:
		if not taken.has(str(id)):
			spare.append(str(id))
	var next: int = 0
	for i: int in slots:
		if assigned[i] != "" or str(layout_slot(node, "slot_%d" % i).get("item", "")) != "":
			continue  # filled, or reserved for an item that did not come up
		if next >= spare.size():
			break
		assigned[i] = spare[next]
		next += 1
	return assigned


# The slot a node placed for `key`, or {} when it placed none. An empty answer is the signal to use the
# screen's own default arrangement, which is what every node authored before layouts has.
static func layout_slot(node: Dictionary, key: String) -> Dictionary:
	var layout: Variant = node.get("layout", {})
	if not (layout is Dictionary):
		return {}
	var slot: Variant = (layout as Dictionary).get(key, {})
	return slot if slot is Dictionary else {}


# True when this node has any arrangement of its own at all — cheaper than asking per element, and the
# thing a screen checks before it abandons its default layout.
static func has_layout(node: Dictionary) -> bool:
	var layout: Variant = node.get("layout", {})
	return layout is Dictionary and not (layout as Dictionary).is_empty()


# ── Resolving a scene's backdrop and score ──────────────────────────────────
# Both follow ONE rule: the most specific source that has an answer wins. For a storyboard that reads
# line → node → journey; a shop, checkpoint or fork has no lines, so it is node → journey.
#
# `line` may be an empty dictionary for the node-level surfaces, which is why every lookup below is
# written to tolerate one.


# The image a scene should show, or "" for none. An explicit image beats a setting at the SAME level:
# it is the more specific statement of intent, and it is also what every storyboard authored before
# settings existed carries — so nothing already made changes behaviour when a setting is added above it.
static func resolved_background(settings: Array, node: Dictionary, line: Dictionary = {}) -> String:
	var line_image: String = str(line.get("image", ""))
	if line_image != "":
		return line_image
	var from_line: String = _setting_background_path(settings, line)
	if from_line != "":
		return from_line
	var node_image: String = str(node.get("image", ""))
	if node_image != "":
		return node_image
	return _setting_background_path(settings, node)


# The music a scene should play as {clip, volume}, or {} for silence. Precedence is line BGM, then the
# setting in force, then the journey's own score — most specific wins, so a storyboard line that
# already carried its own music keeps overriding everything above it exactly as it used to.
#
# `journey_bgm` is the journey-level playlist (an Array of clips); a single clip is accepted too, since
# that is what a hand-edited journey.json is most likely to hold.
static func resolved_bgm(
	settings: Array,
	node: Dictionary,
	line: Dictionary = {},
	journey_bgm: Variant = [],
	journey_volume: float = DEFAULT_BGM_VOLUME
) -> Dictionary:
	# Most specific first, and within a level an explicit clip beats a setting's. The NODE's own bgm sits
	# above the node's setting for the same reason a node's own image does — and because every storyboard
	# authored before settings existed carries one, so adding a setting above it changes nothing.
	for holder: Dictionary in [line, node]:
		var own: String = str(holder.get("bgm", ""))
		if own != "":
			return {
				"clip": own,
				"volume": float(holder.get("bgm_volume", DEFAULT_BGM_VOLUME)),
				"playlist": [own],
			}
		var setting: Dictionary = setting_by_id(settings, str(holder.get("setting", "")))
		var clip: String = str(setting.get("bgm", ""))
		if clip != "":
			return {
				"clip": clip,
				"volume": float(setting.get("bgm_volume", DEFAULT_BGM_VOLUME)),
				"playlist": [clip],
			}
	var tracks: Array = journey_bgm if journey_bgm is Array else [str(journey_bgm)]
	var cleaned: Array = []
	for t: Variant in tracks:
		if str(t) != "":
			cleaned.append(str(t))
	if cleaned.is_empty():
		return {}
	# The journey score is a SHUFFLED SET rather than one clip, so its identity is the whole list: any
	# track of it playing means the right music is already on, and it must not restart per node.
	return {"clip": "", "volume": journey_volume, "playlist": cleaned}


# The background path a node or line's setting reference resolves to, or "" when it names nothing.
static func _setting_background_path(settings: Array, holder: Dictionary) -> String:
	return str(_setting_background(settings, holder).get("path", ""))


# The background dictionary a reference resolves to, or {} — the framing fields ride along with the
# path, so a caller that can honour them does not have to look the setting up a second time.
static func _setting_background(settings: Array, holder: Dictionary) -> Dictionary:
	var setting: Dictionary = setting_by_id(settings, str(holder.get("setting", "")))
	if setting.is_empty():
		return {}
	return setting_background(setting, str(holder.get("setting_bg", "")))


# What a scene should show, WITH its framing: {path, image_fit, align}. Same precedence as
# resolved_background — which stays, because most callers only want the path.
#
# An explicit line or node image carries no framing of its own, so it resolves with blank fit/align and
# each surface keeps the framing it has always used for its own image.
static func resolved_background_view(
	settings: Array, node: Dictionary, line: Dictionary = {}
) -> Dictionary:
	var line_image: String = str(line.get("image", ""))
	if line_image != "":
		return _own_image_view(line)
	var from_line: Dictionary = _setting_background(settings, line)
	if str(from_line.get("path", "")) != "":
		return _background_view(from_line)
	var node_image: String = str(node.get("image", ""))
	if node_image != "":
		return _own_image_view(node)
	var from_node: Dictionary = _setting_background(settings, node)
	if str(from_node.get("path", "")) != "":
		return _background_view(from_node)
	return _plain_view("")


# A node or line's OWN image. It may name a fit — a shop or checkpoint backdrop does — and a blank one
# leaves the surface on the framing it has always used, which is what every storyboard has.
static func _own_image_view(holder: Dictionary) -> Dictionary:
	return {
		"path": str(holder.get("image", "")),
		"image_fit": str(holder.get("image_fit", "")),
		"focus_x": 0.5,
		"focus_y": 0.5,
		"zoom": 1.0,
	}


# Nothing to show.
static func _plain_view(path: String) -> Dictionary:
	return {"path": path, "image_fit": "", "focus_x": 0.5, "focus_y": 0.5, "zoom": 1.0}


static func _background_view(background: Dictionary) -> Dictionary:
	return {
		"path": str(background.get("path", "")),
		"image_fit": str(background.get("image_fit", "")),
		"focus_x": float(background.get("focus_x", 0.5)),
		"focus_y": float(background.get("focus_y", 0.5)),
		"zoom": float(background.get("zoom", 1.0)),
	}


# Every media path the settings library references. Used by the pre-save check that a background's
# source is still where the author left it.
static func settings_media_sources(settings: Array) -> Array:
	var out: Array = []
	for c: Variant in settings:
		if not (c is Dictionary):
			continue
		var setting: Dictionary = c
		for b: Variant in setting.get("backgrounds", []):
			if b is Dictionary:
				var path: String = str((b as Dictionary).get("path", ""))
				if path != "" and not out.has(path):
					out.append(path)
		var bgm: String = str(setting.get("bgm", ""))
		if bgm != "" and not out.has(bgm):
			out.append(bgm)
	return out


# How many places in the graph point at `setting_id` — nodes and storyboard LINES both count, because
# both are a place the author chose and both break the same way if the setting goes.
#
# Pure, over the builder's live graph model, so the delete confirmation, the row badge and the audit all
# read one implementation and can never disagree about whether a setting is in use.
static func setting_reference_count(nodes: Dictionary, setting_id: String) -> int:
	if setting_id == "":
		return 0
	var total: int = 0
	for id: Variant in nodes:
		var node: Variant = nodes[id]
		if not (node is Dictionary):
			continue
		var data: Variant = (node as Dictionary).get("data", {})
		if not (data is Dictionary):
			continue
		if str((data as Dictionary).get("setting", "")) == setting_id:
			total += 1
		for line: Variant in (data as Dictionary).get("lines", []):
			if line is Dictionary and str((line as Dictionary).get("setting", "")) == setting_id:
				total += 1
	return total


# setting_reference_count for every setting at once: {setting_id: count}, in one walk of the graph. The
# journey panel badges each settings row with its uses, and a walk per row was a walk per setting.
# Counts exactly what setting_reference_count counts; a blank id is never a key.
static func setting_reference_counts(nodes: Dictionary) -> Dictionary:
	var counts: Dictionary = {}
	for id: Variant in nodes:
		var node: Variant = nodes[id]
		if not (node is Dictionary):
			continue
		var data: Variant = (node as Dictionary).get("data", {})
		if not (data is Dictionary):
			continue
		_tally(counts, str((data as Dictionary).get("setting", "")))
		for line: Variant in (data as Dictionary).get("lines", []):
			if line is Dictionary:
				_tally(counts, str((line as Dictionary).get("setting", "")))
	return counts


# One more use of `name` in a {name: count} tally; a blank name is no name and is not counted.
static func _tally(counts: Dictionary, name: String) -> void:
	if name != "":
		counts[name] = int(counts.get(name, 0)) + 1


# `base` followed by every entry of `extra` whose id it doesn't already have (first id wins, so the
# base's entry is never shadowed).
# Returns a fresh list; neither input is touched. Entries without an id are appended as-is.
static func merge_by_id(base: Array, extra: Array, key: String = "id") -> Array:
	var out: Array = base.duplicate()
	var seen: Dictionary = {}
	for e: Variant in base:
		if e is Dictionary and str((e as Dictionary).get(key, "")) != "":
			seen[str((e as Dictionary).get(key, ""))] = true
	for e: Variant in extra:
		if not (e is Dictionary):
			continue
		var id: String = str((e as Dictionary).get(key, ""))
		if id != "" and seen.has(id):
			continue
		if id != "":
			seen[id] = true
		out.append(e)
	return out


# ── Stage (a line's list of on-stage characters) ────────────────────────────
# A LIST of {character, portrait?, placement?, enter?, exit?}. portrait/placement omitted → the character's
# default (first) of each. enter (on arriving or changing expression) and exit (on leaving after this line) are
# from the cast's shared set (CastMotion), omitted when they're a Cut, the default. Entries with no character are
# dropped; ids are NOT validated here (a stale id just renders nothing at runtime, never a crash).
const STAGE_MOTION_KEYS: Array[String] = ["enter", "exit"]


static func clean_stage(v: Variant) -> Array:
	var out: Array = []
	if not (v is Array):
		return out
	for e: Variant in v:
		if not (e is Dictionary):
			continue
		var ch: String = str((e as Dictionary).get("character", "")).strip_edges()
		if ch == "":
			continue
		var entry: Dictionary = {"character": ch}
		var por: String = str((e as Dictionary).get("portrait", "")).strip_edges()
		var plc: String = str((e as Dictionary).get("placement", "")).strip_edges()
		if por != "":
			entry["portrait"] = por
		if plc != "":
			entry["placement"] = plc
		for key: String in STAGE_MOTION_KEYS:
			var motion: String = CastMotion.normalize(
				(e as Dictionary).get(key, ""), CastMotion.CUT
			)
			if motion != CastMotion.CUT:
				entry[key] = motion
		out.append(entry)
	return out


# Non-destructive staging for the speaker quick-pick: appends {character, placement, portrait} to the
# stage ONLY IF that character isn't already on it — never moves or re-expresses an already-staged
# character, so explicit STAGE edits always win. Returns a fresh list only when it actually adds
# someone (callers detect a change by size). `placement`/`portrait` are the character's defaults.
static func stage_with_speaker(
	stage: Array, character_id: String, placement: String, portrait: String
) -> Array:
	if character_id == "":
		return stage
	for e: Variant in stage:
		if e is Dictionary and str((e as Dictionary).get("character", "")) == character_id:
			return stage  # already on stage — leave it alone
	var out: Array = stage.duplicate(true)
	var entry: Dictionary = {"character": character_id}
	if placement != "":
		entry["placement"] = placement
	if portrait != "":
		entry["portrait"] = portrait
	out.append(entry)
	return out


# Every flag the boss encounters on a ROUND node can raise — the round's own, plus each pool entry,
# since an entry can be its own boss carrying its own encounter. Empty for anything that is not a boss.
#
# Shared because three separate things need it and none of them should know the timeline's shape: the
# builder's flag universe (so a fork can name one), the auditor's dataflow (so a fork gated on one is
# not read as a dead branch), and its coverage pass.
static func boss_outcome_flags(round_data: Dictionary) -> Array:
	var out: Array = []
	for timeline: Dictionary in boss_timelines(round_data):
		for flag: String in RoundTimeline.outcome_flags(timeline):
			if not out.has(flag):
				out.append(flag)
	return out


# The encounters a round node can actually play: its own, plus one per pool entry — a pool round plays
# exactly ONE of them, which is why they are kept separate rather than merged. Only encounters that name
# at least one outcome flag come back; the rest tell a journey nothing.
static func boss_timelines(round_data: Dictionary) -> Array:
	var out: Array = []
	var holders: Array = [round_data]
	for entry: Variant in round_data.get("pool_entries", []) as Array:
		if entry is Dictionary:
			holders.append(entry)
	for holder: Dictionary in holders:
		var timeline: Variant = holder.get("timeline", {})
		if timeline is Dictionary and not RoundTimeline.outcome_flags(timeline).is_empty():
			out.append(timeline)
	return out


# Normalizes a flag list (from a comma-separated field or a saved array) to a deduped, trimmed,
# non-empty string array. Shared by a node's "sets flags" and a fork choice's "sets flags".
static func clean_flag_list(v: Variant) -> Array:
	var out: Array = []
	var src: Array = v if v is Array else []
	for f: Variant in src:
		var s: String = str(f).strip_edges()
		if s != "" and not (s in out):
			out.append(s)
	return out


# The builder's counter-change rows ([{name, delta}]) as the {name: delta} map everything downstream
# reads. A row whose counter has not been chosen yet contributes nothing, and two rows naming one
# counter SUM — a map cannot hold both, and summing is the only reading that loses neither.
static func counter_rows_to_map(rows: Array) -> Dictionary:
	var out: Dictionary = {}
	for r: Variant in rows:
		if not (r is Dictionary):
			continue
		var name: String = str((r as Dictionary).get("name", "")).strip_edges()
		if name == "":
			continue
		out[name] = int(out.get(name, 0)) + int((r as Dictionary).get("delta", 0))
	return clean_counter_deltas(out)


# ── Flag definitions (the journey's declared flags) ───────────────────
# What a counter definition is to a number, this is to a boolean — with nothing to bound, since a flag
# is only ever set or not. So a definition is just the name, what to call it, and why it exists.
#
# Its job is the picker: a flag used to be typed, and a name that matched nothing produced no error
# anywhere. The journey simply behaved as though the flag were never set, which is indistinguishable
# from a story branch the player did not reach.
#
# Declaring is OPTIONAL, exactly as it is for counters: a flag no entry covers behaves as it always
# did. Keyed by name for the same reason — every node, gate and condition references flags by name.


static func new_flag_def(name: String = "") -> Dictionary:
	return {"name": name, "label": "", "note": ""}


static func parse_flag_def(raw: Dictionary) -> Dictionary:
	return {
		"name": str(raw.get("Name", "")).strip_edges(),
		"label": str(raw.get("Label", "")),
		"note": str(raw.get("Note", "")),
	}


static func parse_flag_defs(raw: Array) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for r: Variant in raw:
		if not (r is Dictionary):
			continue
		var def: Dictionary = parse_flag_def(r)
		var name: String = str(def["name"])
		if name == "" or seen.has(name):
			continue  # first wins, the rule merge_by_id follows
		seen[name] = true
		out.append(def)
	return out


static func coerce_flag_defs(list: Array) -> Array:
	var out: Array = []
	for f: Variant in list:
		if not (f is Dictionary):
			continue
		var d: Dictionary = f
		var name: String = str(d.get("name", "")).strip_edges()
		if name == "":
			continue  # an unnamed row is a half-finished edit, not a flag
		out.append({"Name": name, "Label": str(d.get("label", "")), "Note": str(d.get("note", ""))})
	return out


# The definition covering `name`, or {} when the flag is undeclared — which is not an error, just a
# flag whose rules were never written down.
static func flag_def(defs: Array, name: String) -> Dictionary:
	if name == "":
		return {}
	for d: Variant in defs:
		if d is Dictionary and str((d as Dictionary).get("name", "")) == name:
			return d
	return {}


static func flag_display_name(defs: Array, name: String) -> String:
	var label: String = str(flag_def(defs, name).get("label", "")).strip_edges()
	return label if label != "" else name


# Every flag name the graph touches: what nodes and choices set or clear, what a boss encounter can
# raise, what a choice requires, and what a loop watches. The union rather than only the SET sites — a
# flag that is required but never set is a different problem (see the dead-path check), and a picker
# that hid it would make the author type the name again to fix it.
static func flag_names_in_graph(graph: Dictionary) -> Array:
	var names: Dictionary = {}
	for nid: Variant in graph.get("nodes", {}):
		var node: Dictionary = (graph["nodes"] as Dictionary)[nid]
		var data: Dictionary = node.get("data", {})
		for key: String in ["set_flags", "clear_flags"]:
			for f: Variant in clean_flag_list(data.get(key, [])):
				names[str(f)] = true
		for f: String in boss_outcome_flags(data):
			names[f] = true
		for c: Variant in data.get("loop_conditions", []):
			if c is Dictionary and str((c as Dictionary).get("flag", "")) != "":
				names[str((c as Dictionary)["flag"])] = true
		for e: Variant in node.get("out", []):
			if not (e is Dictionary):
				continue
			for key2: String in ["set_flags", "clear_flags"]:
				for f: Variant in clean_flag_list((e as Dictionary).get(key2, [])):
					names[str(f)] = true
			if str((e as Dictionary).get("required_flag", "")) != "":
				names[str((e as Dictionary)["required_flag"])] = true
	var out: Array = names.keys()
	out.sort()
	return out


# How many places in the graph name each flag: {flag: count}, over the same places flag_names_in_graph
# reads. A set or clear list counts once however often it repeats a name (it is cleaned first), as do a
# round's boss outcomes; each loop condition and each choice's requirement counts on its own. The
# journey panel's FLAGS rows read their "used N×" from this — one walk for every row.
static func flag_use_counts(graph: Dictionary) -> Dictionary:
	var counts: Dictionary = {}
	for nid: Variant in graph.get("nodes", {}):
		var node: Dictionary = (graph["nodes"] as Dictionary)[nid]
		var data: Dictionary = node.get("data", {})
		for key: String in ["set_flags", "clear_flags"]:
			for f: Variant in clean_flag_list(data.get(key, [])):
				_tally(counts, str(f))
		for f: String in boss_outcome_flags(data):
			_tally(counts, f)
		for c: Variant in data.get("loop_conditions", []):
			if c is Dictionary:
				_tally(counts, str((c as Dictionary).get("flag", "")))
		for e: Variant in node.get("out", []):
			if not (e is Dictionary):
				continue
			for key2: String in ["set_flags", "clear_flags"]:
				for f: Variant in clean_flag_list((e as Dictionary).get(key2, [])):
					_tally(counts, str(f))
			_tally(counts, str((e as Dictionary).get("required_flag", "")))
	return counts


# ── ± STATE overlay ──────────────────────────────────────────────────────────
# Where each counter and flag CHANGES and where it is CHECKED, laid out for the builder's canvas:
#   {nodes: {node_id: [mark]}, edges: {"node_id:edge_index": [mark]}}
# A mark is {kind: "counter"|"flag"|"item", name, role: "change"|"check", tone, text}; an item's name
# is its id. Shop stock also carries group "shop". `tone` picks the chip's
# colour — up / down for a counter, set / clear for a flag, check for a gate — and `text` is the chip.
# Changes made by a fork CHOICE are keyed to that choice's edge, so the map shows which branch does it.
#
# Reads the same places flag_names_in_graph and counter_uses_in_graph do, so a name the overlay shows is
# a name the pickers and the audit know about too.
#
# `items` ({item_id: item}) adds what USING an item does: a node that can hand out an item with a flag
# or counter effect shows that effect too ("🎒 Keycard → ⚑ has_key"), since the run state can change
# there if the player uses it. Items show only when they matter to routing — see _routing_item_ids.
#
# `minigames` is the journey's library. A game's rewards live there rather than on the node that plays it, so
# without it the node shows nothing. See _minigame_marks.
static func state_marks_in_graph(
	graph: Dictionary, items: Dictionary = {}, minigames: Array = []
) -> Dictionary:
	var node_marks: Dictionary = {}
	var edge_marks: Dictionary = {}
	var item_ids: Array = items.keys()
	item_ids.sort()
	for nid: Variant in graph.get("nodes", {}):
		var node: Dictionary = (graph["nodes"] as Dictionary)[nid]
		var data: Dictionary = node.get("data", {})
		var marks: Array = _state_change_marks(data, items)
		marks.append_array(_item_given_marks(node, items, item_ids))
		for iid: String in items_given_by_node(node, item_ids):
			marks.append_array(_item_effect_marks(items[iid] as Dictionary, iid))
		marks.append_array(_minigame_marks(node, items, minigames))
		for timeline: Dictionary in boss_timelines(data):
			for key: String in RoundTimeline.OUTCOME_FLAG_KEYS:
				var flag: String = str(timeline.get(key, "")).strip_edges()
				if flag != "":
					var outcome: String = "won" if key == "won_flag" else "lost"
					var boss_mark: Dictionary = _state_mark(
						"flag", flag, "change", "set", "⚑ %s (%s)" % [flag, outcome]
					)
					# A pool round's entries often share an outcome flag; one chip says it.
					if not marks.has(boss_mark):
						marks.append(boss_mark)
		for c: Variant in data.get("loop_conditions", []):
			if c is Dictionary:
				var loop_mark: Dictionary = _loop_check_mark(c as Dictionary, items)
				if not loop_mark.is_empty():
					marks.append(loop_mark)
		if not marks.is_empty():
			node_marks[str(nid)] = marks

		var out: Array = node.get("out", [])
		for ei: int in out.size():
			if not (out[ei] is Dictionary):
				continue
			var edge: Dictionary = out[ei]
			var on_edge: Array = _state_change_marks(edge, items)
			var check: Dictionary = _fork_check_mark(data, edge, ei, out.size(), items)
			if not check.is_empty():
				on_edge.push_front(check)  # what it takes to go this way reads before what it does
			if not on_edge.is_empty():
				edge_marks["%s:%d" % [str(nid), ei]] = on_edge
	var tracked: Dictionary = _routing_item_ids(items, [node_marks, edge_marks])
	return {
		"nodes": _keep_tracked_items(node_marks, tracked),
		"edges": _keep_tracked_items(edge_marks, tracked),
	}


# What the games a node plays can change: a mini-game node's game, and any Quick-Time Events on its encounters.
# Which of these happen depends on the result, so each chip names the results that do it, and results doing the
# same thing share one chip: "⚑ opened_safe (Pass, Perfect)".
static func _minigame_marks(node: Dictionary, items: Dictionary, minigames: Array) -> Array:
	var data: Dictionary = node.get("data", {})
	var game_ids: Array = RoundTimeline.qte_games_on_node(data)
	if str(node.get("type", "")) == "minigame":
		game_ids.append(str(data.get("game", "")))
	var seen_games: Dictionary = {}
	var marks: Array = []
	for game_id: Variant in game_ids:
		if seen_games.has(game_id):
			continue
		seen_games[game_id] = true
		var definition: Dictionary = MiniGameLibrary.find(minigames, str(game_id))
		if not definition.is_empty():
			marks.append_array(_labelled_reward_marks(definition, items))
	return marks


# The marks for one game's results, each with its results listed after it.
static func _labelled_reward_marks(definition: Dictionary, items: Dictionary) -> Array:
	var marks: Array = []
	var labels_by_text: Dictionary = {}  # a mark's text → the labels of the results that make it
	for source: Dictionary in MiniGameLibrary.reward_sources(definition):
		for mark: Dictionary in _reward_marks(source["rewards"], items):
			var text: String = str(mark["text"])
			if not labels_by_text.has(text):
				labels_by_text[text] = []
				marks.append(mark)
			var labels: Array = labels_by_text[text]
			if not labels.has(source["label"]):
				labels.append(source["label"])
	for mark: Dictionary in marks:
		var labels: Array = labels_by_text[str(mark["text"])]
		mark["text"] = "%s (%s)" % [str(mark["text"]), ", ".join(PackedStringArray(labels))]
	return marks


# What one set of rewards changes, including what using the item it gives can do.
static func _reward_marks(rewards: Dictionary, items: Dictionary) -> Array:
	var marks: Array = _state_change_marks(rewards, items)
	var given: String = str(rewards.get("item", ""))
	if given != "":
		marks.append(
			_state_mark("item", given, "change", "up", "🎒 +%s" % _item_label(items, given))
		)
		if items.has(given):
			marks.append_array(_item_effect_marks(items[given] as Dictionary, given))
	return marks


# The items worth following on the map: those a fork, sacrifice or loop exit checks, and those whose
# use sets a flag or moves a counter. Any other item can't change where the player goes, so handing
# it out, selling it or taking it back is left off.
static func _routing_item_ids(items: Dictionary, mark_groups: Array) -> Dictionary:
	var tracked: Dictionary = {}  # item id → true
	for group: Dictionary in mark_groups:
		for key: String in group:
			for mark: Dictionary in group[key]:
				if str(mark["kind"]) == "item" and str(mark["role"]) == "check":
					tracked[str(mark["name"])] = true
	for id: String in items:
		var effects: Dictionary = item_state_effects(items[id] as Dictionary)
		if (
			not (effects["flags"] as Array).is_empty()
			or not (effects["counters"] as Dictionary).is_empty()
		):
			tracked[id] = true
	return tracked


# `marks_by_key` without the item marks of untracked items; a key left with no marks is dropped.
static func _keep_tracked_items(marks_by_key: Dictionary, tracked: Dictionary) -> Dictionary:
	var kept: Dictionary = {}
	for key: String in marks_by_key:
		var marks: Array = (marks_by_key[key] as Array).filter(
			func(mark: Dictionary) -> bool:
				return str(mark["kind"]) != "item" or tracked.has(str(mark["name"]))
		)
		if not marks.is_empty():
			kept[key] = marks
	return kept


# The counter, flag and item changes a node or a fork choice makes when it is passed through.
static func _state_change_marks(holder: Dictionary, items: Dictionary = {}) -> Array:
	var marks: Array = []
	var deltas: Dictionary = clean_counter_deltas(holder.get("set_counters", {}))
	var names: Array = deltas.keys()
	names.sort()
	for name: String in names:
		var delta: int = int(deltas[name])
		marks.append(
			_state_mark(
				"counter",
				name,
				"change",
				"up" if delta > 0 else "down",
				"%s%d %s" % ["+" if delta > 0 else "−", absi(delta), name]
			)
		)
	for flag: Variant in clean_flag_list(holder.get("set_flags", [])):
		marks.append(_state_mark("flag", str(flag), "change", "set", "⚑ %s" % str(flag)))
	for flag: Variant in clean_flag_list(holder.get("clear_flags", [])):
		marks.append(_state_mark("flag", str(flag), "change", "clear", "⚐ %s" % str(flag)))
	for taken: Variant in holder.get("remove_items", []):
		var id: String = str(taken)
		if id != "":
			marks.append(
				_state_mark("item", id, "change", "down", "🎒 −%s" % _item_label(items, id))
			)
	return marks


# What a node hands the player: a round's award or an effect round's gift, a storyboard's reward, or a
# shop's stock. Stock is "maybe" when a pool shop may not draw it; those marks carry group "shop" so the
# map can fold a long list into one chip.
static func _item_given_marks(node: Dictionary, items: Dictionary, item_ids: Array) -> Array:
	var data: Dictionary = node.get("data", {})
	var marks: Array = []
	match str(node.get("type", "")):
		"round", "storyboard":
			var given: Array = []
			if str(node.get("type", "")) == "storyboard":
				given.append(str(data.get("item", "")))
			else:
				given.append(str(data.get("award_item", "")))
				if str(data.get("round_type", "")) == "effect":
					given.append(str(data.get("gift_item", "")))  # only an effect round gives a gift
			for id: String in given:
				if id != "":
					marks.append(
						_state_mark("item", id, "change", "up", "🎒 +%s" % _item_label(items, id))
					)
		"shop":
			var sure: Array = (
				shop_fixed_ids(data, item_ids)
				if str(data.get("mode", "pool")) == "fixed"
				else shop_guaranteed_ids(data, item_ids)
			)
			for id: String in shop_possible_ids(data, item_ids):
				var text: String = (
					"🛒 %s%s" % [_item_label(items, id), "" if sure.has(id) else " (maybe)"]
				)
				var mark: Dictionary = _state_mark("item", id, "change", "set", text)
				mark["group"] = "shop"
				marks.append(mark)
	return marks


# An item's name for a chip, or its id when the journey no longer has it.
static func _item_label(items: Dictionary, id: String) -> String:
	var name: String = str((items.get(id, {}) as Dictionary).get("name", "")).strip_edges()
	return name if name != "" else id


# What a conditional fork's choice requires of a counter or flag, or {} when it requires neither.
# A choice that names no counter of its own is gated on the fork's, as the runtime does. The default
# choice is marked as ignored, because its requirement never applies.
static func _fork_check_mark(
	data: Dictionary, edge: Dictionary, index: int, count: int, items: Dictionary = {}
) -> Dictionary:
	var resolution: String = str(data.get("resolution", ""))
	# A sacrifice choice that names an item needs it AND spends it: the game consumes it on the way.
	if resolution == "sacrifice":
		var spent: String = str(edge.get("required_item", ""))
		if spent == "":
			return {}
		return _state_mark(
			"item", spent, "check", "check", "🔒 🎒 %s (spent)" % _item_label(items, spent)
		)
	if resolution != "conditional":
		return {}
	var metric: String = str(data.get("cond_metric", "score"))
	if not (metric in ["counter", "flag", "item"]) or not fork_choice_has_requirement(edge, metric):
		return {}
	var is_default: bool = index == clampi(int(data.get("default_path", 0)), 0, count - 1)
	var suffix: String = "  (default — ignored)" if is_default else ""
	if metric == "flag":
		var flag: String = str(edge.get("required_flag", ""))
		return _state_mark("flag", flag, "check", "check", "🔒 ⚑ %s%s" % [flag, suffix])
	if metric == "item":
		var needed: String = str(edge.get("required_item", ""))
		return _state_mark(
			"item", needed, "check", "check", "🔒 🎒 %s%s" % [_item_label(items, needed), suffix]
		)
	var counter: String = str(edge.get("cond_counter", ""))
	if counter == "":
		counter = str(data.get("cond_counter", ""))
	if counter == "":
		return {}
	var threshold: int = int(edge.get("threshold", 0))
	return _state_mark(
		"counter", counter, "check", "check", "🔒 %s ≥ %d%s" % [counter, threshold, suffix]
	)


# A Loop End's exit condition on a counter, flag or item, or {} for one on anything else (a number of
# loops, a score, coins: none of them is a counter, flag or item the overlay follows).
static func _loop_check_mark(c: Dictionary, items: Dictionary = {}) -> Dictionary:
	match str(c.get("kind", "")):
		"item":
			var held: String = str(c.get("item", ""))
			var item_text: String = (
				"⟲ exit without 🎒 %s" if LoopRules.waits_for_item_gone(c) else "⟲ exit holding 🎒 %s"
			)
			if held != "":
				return _state_mark(
					"item", held, "check", "check", item_text % _item_label(items, held)
				)
		"flag":
			var flag: String = str(c.get("flag", ""))
			var flag_text: String = (
				"⟲ exit when ⚑ %s is off" if LoopRules.waits_for_flag_off(c) else "⟲ exit on ⚑ %s"
			)
			if flag != "":
				return _state_mark("flag", flag, "check", "check", flag_text % flag)
		"counter":
			var counter: String = str(c.get("counter", ""))
			if counter != "":
				var cmp: String = "≤" if str(c.get("cmp", "gte")) == "lte" else "≥"
				return _state_mark(
					"counter",
					counter,
					"check",
					"check",
					"⟲ exit at %s %s %d" % [counter, cmp, int(c.get("threshold", 0))]
				)
	return {}


static func _state_mark(
	kind: String, name: String, role: String, tone: String, text: String
) -> Dictionary:
	return {"kind": kind, "name": name, "role": role, "tone": tone, "text": text}


# The marks for what using `item` does to the run state, each naming the item.
static func _item_effect_marks(item: Dictionary, item_id: String) -> Array:
	var marks: Array = []
	var effects: Dictionary = item_state_effects(item)
	var shown: String = str(item.get("name", "")).strip_edges()
	if shown == "":
		shown = item_id
	for flag: String in effects["flags"]:
		marks.append(_state_mark("flag", flag, "change", "set", "🎒 %s → ⚑ %s" % [shown, flag]))
	var counters: Dictionary = effects["counters"]
	var names: Array = counters.keys()
	names.sort()
	for name: String in names:
		var delta: int = int(counters[name])
		marks.append(
			_state_mark(
				"counter",
				name,
				"change",
				"up" if delta > 0 else "down",
				"🎒 %s → %s%d %s" % [shown, "+" if delta > 0 else "−", absi(delta), name]
			)
		)
	return marks


# What using an item does to the run state: {flags: [names], counters: {name: delta}}, read from its
# "flag" and "counter" effects. Both empty for an item that only changes the stroke, coins or the like.
static func item_state_effects(item: Dictionary) -> Dictionary:
	var flags: Array = []
	var counters: Dictionary = {}
	for fx: Variant in item.get("effects", []):
		if not (fx is Dictionary):
			continue
		match str((fx as Dictionary).get("kind", "")):
			"flag":
				var flag: String = str((fx as Dictionary).get("flag", "")).strip_edges()
				if flag != "" and not flags.has(flag):
					flags.append(flag)
			"counter":
				var counter: String = str((fx as Dictionary).get("counter", "")).strip_edges()
				var delta: int = int((fx as Dictionary).get("delta", 1))
				if counter != "" and delta != 0:
					counters[counter] = int(counters.get(counter, 0)) + delta
	return {"flags": flags, "counters": counters}


# The items (of `item_ids`) a node can hand the player: a round's award, an effect round's gift, a
# storyboard's reward, or anything a shop may stock.
static func items_given_by_node(node: Dictionary, item_ids: Array) -> Array:
	var data: Dictionary = node.get("data", {})
	var given: Array = []
	match str(node.get("type", "")):
		"round":
			given.append(str(data.get("award_item", "")))
			if str(data.get("round_type", "")) == "effect":
				given.append(str(data.get("gift_item", "")))
		"storyboard":
			given.append(str(data.get("item", "")))
		"shop":
			given.append_array(shop_possible_ids(data, item_ids))
	var out: Array = []
	for id: String in given:
		if id != "" and item_ids.has(id) and not out.has(id):
			out.append(id)
	return out


# The name its author gave a node, or "" when they gave none (graph_node_label then calls it "(unnamed)", as it
# calls every other unnamed node of its type). A loop marker has none.
static func graph_node_own_name(
	nodes: Dictionary, node_id: String, minigames: Array = []
) -> String:
	if not nodes.has(node_id):
		return ""
	var node: Dictionary = nodes[node_id]
	var data: Dictionary = node.get("data", {})
	match str(node.get("type", "")):
		"round", "storyboard", "checkpoint":
			return str(data.get("name", "")).strip_edges()
		"shop", "fork":
			return str(data.get("title", "")).strip_edges()
		"minigame":
			var game: Dictionary = MiniGameLibrary.find(minigames, str(data.get("game", "")))
			return str(game.get("name", "")).strip_edges()
	return ""


# What the builder's panels call a node, such as in a fork choice's LEADS TO. Always something an author can read:
# never the node's id. A Loop Start has no name of its own, so it's named for where it loops to.
static func graph_node_label(nodes: Dictionary, node_id: String, minigames: Array = []) -> String:
	if not nodes.has(node_id):
		return "(missing node)"
	var node: Dictionary = nodes[node_id]
	var data: Dictionary = node.get("data", {})
	var type: String = str(node.get("type", ""))
	match type:
		"round":
			return _named_node_label("Round", data.get("name", ""))
		"shop":
			return _named_node_label("Shop", data.get("title", ""))
		"storyboard":
			return _named_node_label("Storyboard", data.get("name", ""))
		"fork":
			return _named_node_label("Fork", data.get("title", ""))
		"checkpoint":
			return _named_node_label("Checkpoint", data.get("name", ""))
		"minigame":
			var game: Dictionary = MiniGameLibrary.find(minigames, str(data.get("game", "")))
			return _named_node_label("Mini-Game", game.get("name", ""))
		"loop_start":
			var out: Array = node.get("out", [])
			var next_id: String = (
				str((out[0] as Dictionary).get("to", "")) if not out.is_empty() else ""
			)
			if not nodes.has(next_id):
				return "Loop to (nothing yet)"
			return "Loop to %s" % graph_node_label(nodes, next_id, minigames)
		"loop_end":
			return "Loop End"
	return type.capitalize() if type != "" else "Node"


static func _named_node_label(kind: String, name: Variant) -> String:
	var shown: String = str(name).strip_edges()
	return "%s — %s" % [kind, shown if shown != "" else "(unnamed)"]


# The key the overlay's picker uses for one counter or flag: "counter:Ammo", "flag:beat_boss".
static func state_focus_key(kind: String, name: String) -> String:
	return "%s:%s" % [kind, name]


# The builder's flag-change rows ([{name, mode}]) split into the two lists a node stores. `mode` is
# "clear" for a row that clears; anything else sets. A row whose flag has not been chosen yet
# contributes nothing, and a flag named twice keeps its LAST row — the lists are sets, so the same
# flag cannot both set and clear, and the later row is the one the author just touched.
static func flag_rows_to_lists(rows: Array) -> Dictionary:
	var mode_of: Dictionary = {}
	var order: Array = []
	for r: Variant in rows:
		if not (r is Dictionary):
			continue
		var name: String = str((r as Dictionary).get("name", "")).strip_edges()
		if name == "":
			continue
		if not mode_of.has(name):
			order.append(name)
		mode_of[name] = str((r as Dictionary).get("mode", "set"))
	var sets: Array = []
	var clears: Array = []
	for name: String in order:
		if str(mode_of[name]) == "clear":
			clears.append(name)
		else:
			sets.append(name)
	return {"set_flags": sets, "clear_flags": clears}


# ── Counter definitions (the journey's declared counters) ────────────────
# A counter used to exist only by being NAMED: type "ammo:-1" into a node and the run grew an ammo
# counter, unbounded, starting at 0. That works, but it leaves the author holding every rule in their
# head — ammo must never go negative, arousal must stop at 100 — and nothing enforces either.
#
# A declared counter states its rules once: what it is called, what it shows as, where it starts, and
# the floor and ceiling it is clamped to. Declaring is OPTIONAL and additive: a name no entry covers
# behaves exactly as it always did, so no existing journey changes by upgrading.
#
# Keyed by NAME rather than a generated id, unlike settings and cast. Nodes, fork gates and loop
# conditions have always referenced counters by name; minting ids would mean rewriting every one of
# those references for no gain the author can see.

## A counter with no floor / no ceiling stores `has_min` / `has_max` false rather than a sentinel
## value, so "unbounded" survives a JSON round trip without a magic number pretending to be one.
const COUNTER_PRESETS: Dictionary = {
	"percent": {"has_min": true, "min": 0, "has_max": true, "max": 100},
	"resource": {"has_min": true, "min": 0, "has_max": false, "max": 0},
	"free": {"has_min": false, "min": 0, "has_max": false, "max": 0},
}


static func new_counter_def(name: String = "") -> Dictionary:
	return {
		"name": name,
		"label": "",
		"note": "",
		"has_min": true,
		"min": 0,
		"has_max": false,
		"max": 0,
		"start": 0,
		"shown": false,
	}


# Normalizes one definition from disk or the editor. A blank name is kept as-is rather than healed:
# unlike a setting's id, a counter's name is authored, and inventing one would bind the entry to a
# counter nothing sets.
static func parse_counter_def(raw: Dictionary) -> Dictionary:
	var has_min: bool = bool(raw.get("HasMin", false))
	var has_max: bool = bool(raw.get("HasMax", false))
	var lo: int = int(raw.get("Min", 0))
	var hi: int = int(raw.get("Max", 0))
	# A ceiling below its floor is an authoring slip that would clamp every value to one number and
	# make every gate above it dead. Widening the ceiling keeps the counter usable and visibly wrong.
	if has_min and has_max and hi < lo:
		hi = lo
	return {
		"name": str(raw.get("Name", "")).strip_edges(),
		"label": str(raw.get("Label", "")),
		"note": str(raw.get("Note", "")),
		"has_min": has_min,
		"min": lo,
		"has_max": has_max,
		"max": hi,
		"start": int(raw.get("Start", 0)),
		"shown": bool(raw.get("Shown", false)),
	}


static func parse_counter_defs(raw: Array) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for r: Variant in raw:
		if not (r is Dictionary):
			continue
		var def: Dictionary = parse_counter_def(r)
		var name: String = str(def["name"])
		# Two entries for one name would make "the ammo ceiling" ambiguous and leave the reader to pick.
		# The first wins, which is also the rule merge_by_id follows.
		if name == "" or seen.has(name):
			continue
		seen[name] = true
		out.append(def)
	return out


static func coerce_counter_defs(list: Array) -> Array:
	var out: Array = []
	for c: Variant in list:
		if not (c is Dictionary):
			continue
		var d: Dictionary = c
		var name: String = str(d.get("name", "")).strip_edges()
		if name == "":
			continue  # an unnamed row is a half-finished edit, not a counter
		(
			out
			. append(
				{
					"Name": name,
					"Label": str(d.get("label", "")),
					"Note": str(d.get("note", "")),
					"HasMin": bool(d.get("has_min", false)),
					"Min": int(d.get("min", 0)),
					"HasMax": bool(d.get("has_max", false)),
					"Max": int(d.get("max", 0)),
					"Start": int(d.get("start", 0)),
					"Shown": bool(d.get("shown", false)),
				}
			)
		)
	return out


# The definition covering `name`, or {} when the counter is undeclared — which is not an error, just
# the older unbounded behaviour.
static func counter_def(defs: Array, name: String) -> Dictionary:
	if name == "":
		return {}
	for d: Variant in defs:
		if d is Dictionary and str((d as Dictionary).get("name", "")) == name:
			return d
	return {}


# `value` brought inside one definition's bounds. An undeclared counter (or a def with neither bound)
# passes through untouched, which is what keeps this safe to call on every counter write.
static func clamp_counter(def: Dictionary, value: int) -> int:
	var out: int = value
	if bool(def.get("has_min", false)):
		out = maxi(out, int(def.get("min", 0)))
	if bool(def.get("has_max", false)):
		out = mini(out, int(def.get("max", 0)))
	return out


static func clamp_counter_by_name(defs: Array, name: String, value: int) -> int:
	return clamp_counter(counter_def(defs, name), value)


# What every declared counter starts a run at, as {name: value} — seeded at journey start so a pistol
# begins loaded instead of needing a set_counters on the first node. Counters starting at 0 are left
# out: 0 is what a missing counter already reads as.
static func counter_start_values(defs: Array) -> Dictionary:
	var out: Dictionary = {}
	for d: Variant in defs:
		if not (d is Dictionary):
			continue
		var name: String = str((d as Dictionary).get("name", ""))
		var start: int = clamp_counter(d, int((d as Dictionary).get("start", 0)))
		if name != "" and start != 0:
			out[name] = start
	return out


# The names the player sees on the HUD and in the inventory panel. Replaces the journey's old flat
# ShownCounters list, which is still read when a journey predates the registry (see parse_journey).
static func shown_counter_names(defs: Array) -> Array:
	var out: Array = []
	for d: Variant in defs:
		if d is Dictionary and bool((d as Dictionary).get("shown", false)):
			var name: String = str((d as Dictionary).get("name", ""))
			if name != "":
				out.append(name)
	return out


# A counter's limits in words: "0 – 12", "0 and up", "up to 100", "no limits". In words because a
# missing bound is a state rather than a number — printing the integer a clamp would have used says
# nothing anyone means by "no ceiling".
static func counter_range_text(def: Dictionary) -> String:
	var has_min: bool = bool(def.get("has_min", false))
	var has_max: bool = bool(def.get("has_max", false))
	if has_min and has_max:
		return "%d – %d" % [int(def.get("min", 0)), int(def.get("max", 0))]
	if has_min:
		return "%d and up" % int(def.get("min", 0))
	if has_max:
		return "up to %d" % int(def.get("max", 0))
	return "no limits"


# What to call a counter on screen: its authored label, else the bare name. The HUD and inventory
# panel uppercase whatever comes back, exactly as they did when the name was all there was.
static func counter_display_name(defs: Array, name: String) -> String:
	var label: String = str(counter_def(defs, name).get("label", "")).strip_edges()
	return label if label != "" else name


# The journey's counters as read from journey.json, migrating a journey written before the registry
# existed. Those carry only `ShownCounters` — a flat list of names the player can see — so each name
# becomes a declared counter that is shown and otherwise unbounded, which is exactly how it behaved.
# The author then has rows to put bounds on instead of a text field to retype.
static func counter_defs_from_disk(data: Dictionary) -> Array:
	var defs: Array = parse_counter_defs(data.get("Counters", []))
	if not defs.is_empty():
		return defs
	for name: String in clean_flag_list(data.get("ShownCounters", [])):
		var def: Dictionary = new_counter_def(name)
		def["has_min"] = false  # nothing bounded these before, and a save must not change a run
		def["shown"] = true
		defs.append(def)
	return defs


# Every counter name the graph actually touches — nodes' and fork choices' set_counters, fork gates,
# and loop exit conditions — sorted. Feeds the editor's "find counters in this journey" action and the
# audit's report, both of which need to know what exists before anything has been declared.
static func counter_names_in_graph(graph: Dictionary) -> Array:
	var out: Array = counter_uses_in_graph(graph).keys()
	out.sort()
	return out


# Every counter name the graph sets or reads, with the nodes that do: {name: [node_id, …]} in graph
# order. Covers node and choice effects, fork gates and loop conditions.
static func counter_uses_in_graph(graph: Dictionary) -> Dictionary:
	var uses: Dictionary = {}
	for nid: Variant in graph.get("nodes", {}):
		var node: Dictionary = (graph["nodes"] as Dictionary)[nid]
		var data: Dictionary = node.get("data", {})
		var names: Array = clean_counter_deltas(data.get("set_counters", {})).keys()
		names.append(str(data.get("cond_counter", "")))
		for c: Variant in data.get("loop_conditions", []):
			if c is Dictionary:
				names.append(str((c as Dictionary).get("counter", "")))
		for e: Variant in node.get("out", []):
			if not (e is Dictionary):
				continue
			names.append_array(
				clean_counter_deltas((e as Dictionary).get("set_counters", {})).keys()
			)
			names.append(str((e as Dictionary).get("cond_counter", "")))
		for n: Variant in names:
			var name: String = str(n)
			if name == "":
				continue
			if not uses.has(name):
				uses[name] = []
			if not (uses[name] as Array).has(str(nid)):
				(uses[name] as Array).append(str(nid))
	return uses


# How many places in the graph write or read each counter: {counter: count}. Unlike counter_uses_in_graph
# (which nodes), this counts every place — a node's changes, its gate, each loop condition, and each
# choice's changes and gate — so a node that both sets and checks a counter counts twice. The journey
# panel's COUNTERS rows read their "used N×" from this, in one walk for every row.
static func counter_use_counts(graph: Dictionary) -> Dictionary:
	var counts: Dictionary = {}
	for nid: Variant in graph.get("nodes", {}):
		var node: Dictionary = (graph["nodes"] as Dictionary)[nid]
		var data: Dictionary = node.get("data", {})
		for name: Variant in clean_counter_deltas(data.get("set_counters", {})):
			_tally(counts, str(name))
		_tally(counts, str(data.get("cond_counter", "")))
		for c: Variant in data.get("loop_conditions", []):
			if c is Dictionary:
				_tally(counts, str((c as Dictionary).get("counter", "")))
		for e: Variant in node.get("out", []):
			if not (e is Dictionary):
				continue
			for name2: Variant in clean_counter_deltas((e as Dictionary).get("set_counters", {})):
				_tally(counts, str(name2))
			_tally(counts, str((e as Dictionary).get("cond_counter", "")))
	return counts


# The declared counter an undeclared `name` was most likely meant to be — the same name in other
# capitals ("stress" → "Stress"), or one a letter or two out ("Hangun Ammo" → "Handgun Ammo") — or ""
# when nothing is close. Counters match by exact name, so either is a separate counter in play.
const COUNTER_TYPO_SIMILARITY: float = 0.7


static func likely_counter_match(name: String, declared: Array) -> String:
	var best: String = ""
	var best_score: float = COUNTER_TYPO_SIMILARITY
	for d: Variant in declared:
		var candidate: String = str(d)
		if candidate == name:
			return ""  # it IS declared
		if candidate.to_lower() == name.to_lower():
			return candidate
		var score: float = candidate.to_lower().similarity(name.to_lower())
		if score >= best_score:
			best_score = score
			best = candidate
	return best


# Whether a conditional fork's choice `edge` carries a requirement of its own under `metric`: a
# threshold above 0, a required item or a required flag.
static func fork_choice_has_requirement(edge: Dictionary, metric: String) -> bool:
	match metric:
		"item":
			return str(edge.get("required_item", "")) != ""
		"flag":
			return str(edge.get("required_flag", "")) != ""
	return int(edge.get("threshold", 0)) > 0


# The default choice of a conditional fork is its fallback: always selectable when the player picks,
# and taken when nothing is met when the game picks. A requirement on it is therefore never applied.
# True when that's the case, so the builder and the audit can say so.
static func fork_default_ignores_requirement(data: Dictionary, out: Array) -> bool:
	if str(data.get("resolution", "")) != "conditional" or out.is_empty():
		return false
	var index: int = clampi(int(data.get("default_path", 0)), 0, out.size() - 1)
	var edge: Variant = out[index]
	return (
		edge is Dictionary
		and fork_choice_has_requirement(edge, str(data.get("cond_metric", "score")))
	)


# The numeric analogue of clean_flag_list: normalizes a {name: delta} map (from disk or the editor)
# to {String: int}, dropping blank names and zero deltas (a +0 counter change is a no-op, so it
# stays out of journey.json). GameState.ApplyCounters reads the result as set_counters.
static func clean_counter_deltas(v: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (v is Dictionary):
		return out
	for k: Variant in v as Dictionary:
		var name: String = str(k).strip_edges()
		var delta: int = int((v as Dictionary)[k])
		if name != "" and delta != 0:
			out[name] = delta
	return out


# Whether a fork of this resolution can route without the player — which is what a silent fork has
# to do. Random and game-decided conditional forks already resolve themselves; a sacrifice can too,
# by taking an affordable path and paying for it unseen. A player choice cannot: there is nobody to
# make it, so the toggle is not offered and a stray flag on one is ignored.
static func fork_can_be_silent(data: Dictionary) -> bool:
	match str(data.get("resolution", "choice")):
		"random", "sacrifice":
			return true
		"conditional":
			return str(data.get("cond_decider", "game")) != "player"
		_:
			return false


# True when this fork should resolve on arrival and show nothing.
static func fork_is_silent(data: Dictionary) -> bool:
	return bool(data.get("silent", false)) and fork_can_be_silent(data)


# Whether the PLAYER picks this fork's path on screen — a choice, a sacrifice, or a conditional the
# author handed to the player. Only these have anything to click, so only these can be arranged on a
# background: ForkScreen applies an arrangement to exactly these, and skips it for a fork that
# resolves itself (random, or conditional decided by the game), whose reveal plays on the cards.
static func fork_player_resolves(data: Dictionary) -> bool:
	match str(data.get("resolution", "choice")):
		"choice", "sacrifice":
			return true
		"conditional":
			return str(data.get("cond_decider", "game")) == "player"
		_:
			return false


# ── Shop offer ───────────────────────────────────────────────────────────────


# Resolves a shop's displayed lineup from its authored config. Pure — the item
# registry is passed in so this is shared by ShopScreen (live) and JourneyAudit
# (analysis). "fixed" mode shows exactly the authored `items`; "pool" mode shows
# every `guaranteed` item plus random draws from the rest of the registry up to
# `count` (count can never trim a guaranteed item). Stale ids are dropped.
# Returned in registry order so guaranteed items aren't visually distinguishable
# from drawn ones. `rng` is injectable for deterministic tests (null = global).
# The most items this shop can ever put in front of a player, which is how many slots an arrangement
# needs. A fixed shop offers exactly its list; a pool shop draws `count`, and its guaranteed items are
# part of that draw rather than extra.
static func shop_offer_size(shop_data: Dictionary, all_ids: Array) -> int:
	if str(shop_data.get("mode", "pool")) == "fixed":
		return shop_fixed_ids(shop_data, all_ids).size()
	return maxi(int(shop_data.get("count", 3)), shop_guaranteed_ids(shop_data, all_ids).size())


# Every item this shop COULD put out, in a stable order — what an author may pin a slot to.
#
# Not resolve_shop_offer: that one draws a random sample, so a dropdown built from it would list
# different items every time the panel was rebuilt and an author's pin would refer to something no
# longer on offer. The candidate set is the question being asked here, not one night's stock.
static func shop_stock_candidates(shop_data: Dictionary, all_ids: Array) -> Array:
	if str(shop_data.get("mode", "pool")) == "fixed":
		return shop_fixed_ids(shop_data, all_ids)
	var guaranteed: Array = shop_guaranteed_ids(shop_data, all_ids)
	var excluded: Array = shop_data.get("excluded", [])
	var candidates: Array = guaranteed.duplicate()
	for id: Variant in all_ids:
		if not candidates.has(str(id)) and not excluded.has(str(id)):
			candidates.append(str(id))
	return candidates


static func resolve_shop_offer(
	shop_data: Dictionary, all_ids: Array, rng: RandomNumberGenerator = null
) -> Array:
	if str(shop_data.get("mode", "pool")) == "fixed":
		return shop_fixed_ids(shop_data, all_ids)

	var guaranteed: Array = shop_guaranteed_ids(shop_data, all_ids)
	# `excluded` bars items from the RANDOM draw only — a guaranteed item is explicit intent and
	# still appears, so ticking one in both lists isn't a contradiction the roll has to resolve.
	var excluded: Array = shop_data.get("excluded", [])
	var rest: Array = all_ids.filter(
		func(id: String) -> bool: return not (id in guaranteed) and not (id in excluded)
	)
	if rng != null:
		# Fisher-Yates with the injected rng (Array.shuffle only uses the global one).
		for i: int in range(rest.size() - 1, 0, -1):
			var j: int = rng.randi_range(0, i)
			var tmp: Variant = rest[i]
			rest[i] = rest[j]
			rest[j] = tmp
	else:
		rest.shuffle()

	var count: int = maxi(int(shop_data.get("count", 3)), guaranteed.size())
	var lineup: Array = guaranteed + rest.slice(0, count - guaranteed.size())
	return all_ids.filter(func(id: String) -> bool: return id in lineup)


# The item ids a shop is GUARANTEED to offer: the whole lineup in fixed mode,
# the authored `guaranteed` list in pool mode. Registry order; stale ids dropped.
static func shop_guaranteed_ids(shop_data: Dictionary, all_ids: Array) -> Array:
	if str(shop_data.get("mode", "pool")) == "fixed":
		return shop_fixed_ids(shop_data, all_ids)
	var g: Array = shop_data.get("guaranteed", [])
	return all_ids.filter(func(id: String) -> bool: return id in g)


# The item ids a shop MIGHT offer: the fixed lineup, or (pool mode) everything the draw can
# reach. Excluded items are unreachable, so they're dropped — the auditor models item ownership
# from this, and counting a barred item as obtainable would wrongly clear a fork that requires it.
# A guaranteed item survives exclusion (see resolve_shop_offer).
static func shop_possible_ids(shop_data: Dictionary, all_ids: Array) -> Array:
	if str(shop_data.get("mode", "pool")) == "fixed":
		return shop_fixed_ids(shop_data, all_ids)
	var excluded: Array = shop_data.get("excluded", [])
	var guaranteed: Array = shop_guaranteed_ids(shop_data, all_ids)
	return all_ids.filter(
		func(id: String) -> bool: return (id in guaranteed) or not (id in excluded)
	)


# The authored fixed lineup filtered to ids that still exist, in registry order.
static func shop_fixed_ids(shop_data: Dictionary, all_ids: Array) -> Array:
	var configured: Array = shop_data.get("items", [])
	return all_ids.filter(func(id: String) -> bool: return id in configured)


# Returns a fresh default item dict for a builder node of the given type. Single
# source of truth for the empty-item shape, used by the insert menu, the quick-
# add buttons, and the Ctrl+1–4 shortcuts.
static func new_item(type: String) -> Dictionary:
	match type:
		"round":
			return {
				"type": "round",
				"name": "",
				"funscript_path": "",
				"video_path": "",
				"coins": 0,
				"award_item": "",
				"axis_scripts": {},
				"estim_scripts": {},
				"node_id": new_node_id()
			}
		"shop":
			return {
				"type": "shop",
				"title": "",
				"setting": "",
				"setting_bg": "",
				"node_id": new_node_id()
			}
		"checkpoint":
			# A save point between rounds — no media, no gameplay. `name` labels its banner.
			return {
				"type": "checkpoint",
				"name": "",
				"setting": "",
				"setting_bg": "",
				# Empty = the card's own arrangement. Filled once an author places SAVE / CONTINUE on
				# the setting's backdrop.
				"layout": {},
				"node_id": new_node_id()
			}
		"minigame":
			# A mini-game between rounds. `game` is the id of a definition in the journey's mini-game
			# library (MiniGameLibrary); the node itself only says where it plays and what is behind it.
			return {
				"type": "minigame",
				"game": "",
				"setting": "",
				"setting_bg": "",
				"node_id": new_node_id()
			}
		"loop_start":
			# The top marker of a Loop pair — a no-media passthrough that names where the replayed stretch
			# begins. Its paired Loop End jumps back here (loop_end.loop_to = this node's id).
			return {"type": "loop_start", "node_id": new_node_id()}
		"loop_end":
			# The bottom marker of a Loop pair. A control node that replays the body between its paired
			# Loop Start (loop_to → … → here) until an exit condition holds. loop_combine: "any" (OR) |
			# "all" (AND). loop_conditions: [{kind, …}], the kinds and their keys are in LoopRules. Its single
			# out-edge is the EXIT; loop_to is the special back-target (kept out of the DAG so analysis
			# stays acyclic) and is auto-set to the paired Loop Start at creation.
			return {
				"type": "loop_end",
				"node_id": new_node_id(),
				"loop_to": "",
				"loop_combine": "any",
				"loop_conditions": [],
			}
		"storyboard":
			# coins / item: optional reward granted when the storyboard is finished.
			return {
				"type": "storyboard",
				"coins": 0,
				"item": "",
				"image": "",
				# The scene's default place. A line may name its own; see resolved_background.
				"setting": "",
				"setting_bg": "",
				"lines": [],
				"node_id": new_node_id()
			}
		"fork":
			# resolution: "choice" | "random" | "conditional" | "sacrifice"
			# cond_metric (conditional only): "score" | "coins" | "item" | "flag" | "counter"
			# cond_pick (game-decided conditional): "random" | "highest" when several paths are met
			# default_path (conditional only): index taken when no rule matches
			# timeout_path (choice/sacrifice): auto-advance fallback; -1 = random affordable
			# Per-path config (only the field(s) for the active resolution are used):
			#   weight (random) · threshold (conditional score/coins) ·
			#   required_item (conditional item check, OR sacrifice — consumed) ·
			#   cost (sacrifice — coins spent). required_item "" = none/free.
			return {
				"type": "fork",
				"node_id": new_node_id(),
				"title": "",
				"description": "",
				"setting": "",
				"setting_bg": "",
				"resolution": "choice",
				"cond_metric": "score",
				"default_path": 0,
				"timeout_path": -1,
				"paths":
				[
					{
						"name": "Path A",
						"description": "",
						"image_path": "",
						"items": [],
						"weight": 1,
						"threshold": 0,
						"required_item": "",
						"cost": 0
					},
					{
						"name": "Path B",
						"description": "",
						"image_path": "",
						"items": [],
						"weight": 1,
						"threshold": 0,
						"required_item": "",
						"cost": 0
					},
				]
			}
	return {"type": type}


# ── Parse ───────────────────────────────────────────────────────────────────


# Takes a journey dict as parsed by JourneySelect._parse_journey() and
# returns the builder model:
#   {
#     "name":           String,
#     "author":         String,
#     "description":    String,
#     "difficulty_idx": int,
#     "cover_path":     String,
#     "items":          Array[Dictionary],
#   }
static func parse_journey(journey: Dictionary) -> Dictionary:
	var name: String = journey.get("title", "")
	var author: String = journey.get("author", "")
	var description: String = journey.get("description", "")

	var diff: String = canonical_difficulty(str(journey.get("difficulty", "Easy")))
	var diff_idx: int = DIFFICULTIES.find(diff)
	if diff_idx < 0:
		diff_idx = 0

	var cover_path: String = journey.get("cover_path", "")

	var rounds: Array = (journey.get("rounds", []) as Array).duplicate()
	rounds.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return (a.get("order", 0) as int) < (b.get("order", 0) as int)
	)
	var forks: Array = (journey.get("forks", []) as Array).duplicate()
	var shops: Array = (journey.get("shops", []) as Array).duplicate()
	var storyboards: Array = (journey.get("storyboards", []) as Array).duplicate()

	# Interleave by the same key scheme as GameState.BuildSequence so authoring
	# order is preserved after a round-trip through disk.
	var seq: Array = []
	for r: Dictionary in rounds:
		var rd: Dictionary = {
			"type": "round",
			"name": r.get("name", ""),
			"funscript_path": r.get("funscript_path", ""),
			"axis_scripts": r.get("axis_scripts", {}),
			"vib_scripts": r.get("vib_scripts", {}),
			"estim_scripts": r.get("estim_scripts", {}),
			"is_checkpoint": bool(r.get("is_checkpoint", false)),
			"is_warmup": bool(r.get("is_warmup", false)),
			"boss_image": r.get("boss_image", ""),
			"boss_tagline": r.get("boss_tagline", ""),
			"boss_modifiers": r.get("boss_modifiers", []),
			"video_path": _round_video(r),
			"coins": r.get("coins", 0),
			"original_folder": r.get("folder", ""),
			"node_id": r.get("node_id", ""),
		}
		# Effect-round + sensory fields (migrates legacy cursed/blessed → generic).
		rd.merge(normalize_effect_round(r), true)
		seq.append({"key": (r.get("order", 0) as int) * 3, "data": rd})
	for sb: Dictionary in storyboards:
		(
			seq
			. append(
				{
					"key": (sb.get("order", 0) as int) * 3,
					"data":
					{
						"type": "storyboard",
						"name": sb.get("name", ""),
						"coins": sb.get("coins", 0),
						"item": sb.get("item", ""),
						"image": sb.get("image", ""),
						"setting": sb.get("setting", ""),
						"setting_bg": sb.get("setting_bg", ""),
						"lines": sb.get("lines", []),
						"node_id": sb.get("node_id", ""),
					},
				}
			)
		)
	for sh: Dictionary in shops:
		(
			seq
			. append(
				{
					"key": (sh.get("after_order", 0) as int) * 3 + 1,
					"data": _build_shop_item(sh),
				}
			)
		)
	for f: Dictionary in forks:
		(
			seq
			. append(
				{
					"key": (f.get("after_order", 0) as int) * 3 + 2,
					"data": _build_fork_item(f),
				}
			)
		)
	# Sort by runtime key, tie-break by append index. Current saves give every
	# item a unique key (monotonic position), so ties never happen — but a journey
	# last saved under the old "anchor shops/forks to the previous round" scheme can
	# have colliding keys, and a bare sort_custom is NOT stable, so those journeys
	# would load in a different item order on each open. That nondeterminism is what
	# made Test-From-Here behave differently per reopen. The index tie-break pins a
	# deterministic order.
	for i in seq.size():
		seq[i]["_ord"] = i
	seq.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return (
				(a["key"] as int) < (b["key"] as int)
				if a["key"] != b["key"]
				else (a["_ord"] as int) < (b["_ord"] as int)
			)
	)

	var items: Array = []
	for s in seq:
		items.append(s["data"])

	return {
		"name": name,
		"author": author,
		"description": description,
		"difficulty_idx": diff_idx,
		"cover_path": cover_path,
		"tags": journey.get("tags", []),
		"map_enabled": bool(journey.get("map_enabled", true)),
		"show_fork_counts": bool(journey.get("show_fork_counts", true)),
		"show_loops_on_map": bool(journey.get("show_loops_on_map", false)),
		"map_backdrops": journey.get("map_backdrops", []),
		"map_fog": bool(journey.get("map_fog", false)),
		"map_fog_reveal": int(journey.get("map_fog_reveal", 1)),
		"mystery_preview": bool(journey.get("mystery_preview", false)),
		"counters": journey.get("counters", []),
		"flags": journey.get("flags", []),
		"auto_advance_enabled": bool(journey.get("auto_advance_enabled", false)),
		"auto_advance_storyboard_secs": int(journey.get("auto_advance_storyboard_secs", 20)),
		"auto_advance_fork_secs": int(journey.get("auto_advance_fork_secs", 45)),
		"allow_finish": bool(journey.get("allow_finish", false)),
		"finish_node": str(journey.get("finish_node", "")),
		"finish_label": str(journey.get("finish_label", "")),
		"finish_hold_text": str(journey.get("finish_hold_text", "")),
		"redirects": journey.get("redirects", {}),
		"items": items,
		"characters": journey.get("characters", []),
		"settings": journey.get("settings", []),
		# The journey's own score, under every non-playable node that does not override it.
		"bgm": journey.get("bgm", []),
		"bgm_volume": float(journey.get("bgm_volume", DEFAULT_BGM_VOLUME)),
	}


# Inflates a scanned shop dict into the builder's shop item model.
static func _build_shop_item(sh: Dictionary) -> Dictionary:
	return {
		"type": "shop",
		"title": sh.get("title", ""),
		"setting": sh.get("setting", ""),
		"setting_bg": sh.get("setting_bg", ""),
		"layout": sh.get("layout", {}),
		"image": sh.get("image", ""),
		"image_fit": sh.get("image_fit", ""),
		"bgm": sh.get("bgm", ""),
		"bgm_volume": sh.get("bgm_volume", DEFAULT_BGM_VOLUME),
		"mode": sh.get("mode", "pool"),
		"count": int(sh.get("count", 3)),
		"items": (sh.get("items", []) as Array).duplicate(),
		"price_multiplier": float(sh.get("price_multiplier", 1.0)),
		"node_id": sh.get("node_id", ""),
	}


static func _build_fork_item(f: Dictionary) -> Dictionary:
	var paths_out: Array = []
	for p: Dictionary in f.get("paths", []):
		(
			paths_out
			. append(
				{
					"name": p.get("name", ""),
					"description": p.get("description", ""),
					"image_path": p.get("image_path", ""),
					"items": _build_path_items(p),
					"weight": int(p.get("weight", 1)),
					"threshold": int(p.get("threshold", 0)),
					"required_item": str(p.get("required_item", "")),
					"cost": int(p.get("cost", 0)),
				}
			)
		)
	return {
		"type": "fork",
		"title": f.get("title", ""),
		"description": f.get("description", ""),
		"setting": f.get("setting", ""),
		"setting_bg": f.get("setting_bg", ""),
		"image": f.get("image", ""),
		"image_fit": f.get("image_fit", ""),
		"bgm": f.get("bgm", ""),
		"bgm_volume": f.get("bgm_volume", DEFAULT_BGM_VOLUME),
		"resolution": str(f.get("resolution", "choice")),
		"silent": bool(f.get("silent", false)),
		"cond_metric": str(f.get("cond_metric", "score")),
		"default_path": int(f.get("default_path", 0)),
		"timeout_path": int(f.get("timeout_path", -1)),
		"paths": paths_out,
		"node_id": f.get("node_id", ""),
	}


# Recursively rebuilds a path's mixed items[] array from the parsed-journey
# separate rounds/storyboards/shops/forks arrays. Nested forks recurse.
static func _build_path_items(p: Dictionary) -> Array:
	var sub: Array = []
	for pr: Dictionary in p.get("rounds", []):
		var rd: Dictionary = {
			"type": "round",
			"name": pr.get("name", ""),
			"funscript_path": pr.get("funscript_path", ""),
			"axis_scripts": pr.get("axis_scripts", {}),
			"vib_scripts": pr.get("vib_scripts", {}),
			"estim_scripts": pr.get("estim_scripts", {}),
			"is_checkpoint": bool(pr.get("is_checkpoint", false)),
			"is_warmup": bool(pr.get("is_warmup", false)),
			"boss_image": pr.get("boss_image", ""),
			"boss_tagline": pr.get("boss_tagline", ""),
			"boss_modifiers": pr.get("boss_modifiers", []),
			"video_path": _round_video(pr),
			"coins": pr.get("coins", 0),
			"original_folder": pr.get("folder", ""),
			"node_id": pr.get("node_id", ""),
		}
		# Effect-round + sensory fields (migrates legacy cursed/blessed → generic).
		rd.merge(normalize_effect_round(pr), true)
		sub.append({"key": (pr.get("order", 0) as int) * 3, "data": rd})
	for psb: Dictionary in p.get("storyboards", []):
		(
			sub
			. append(
				{
					"key": (psb.get("order", 0) as int) * 3,
					"data":
					{
						"type": "storyboard",
						"coins": psb.get("coins", 0),
						"item": psb.get("item", ""),
						"image": psb.get("image", ""),
						"setting": psb.get("setting", ""),
						"setting_bg": psb.get("setting_bg", ""),
						"lines": psb.get("lines", []),
						"node_id": psb.get("node_id", ""),
					},
				}
			)
		)
	for ps: Dictionary in p.get("shops", []):
		(
			sub
			. append(
				{
					"key": (ps.get("after_order", 0) as int) * 3 + 1,
					"data": _build_shop_item(ps),
				}
			)
		)
	for nf: Dictionary in p.get("forks", []):
		(
			sub
			. append(
				{
					"key": (nf.get("after_order", 0) as int) * 3 + 2,
					"data": _build_fork_item(nf),
				}
			)
		)
	# Stable tie-break by append index (see parse_journey) so a fork path with
	# legacy colliding keys orders deterministically instead of varying per open.
	for i in sub.size():
		sub[i]["_ord"] = i
	sub.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return (
				(a["key"] as int) < (b["key"] as int)
				if a["key"] != b["key"]
				else (a["_ord"] as int) < (b["_ord"] as int)
			)
	)
	var items: Array = []
	for s in sub:
		items.append(s["data"])
	return items


# ── Validate ────────────────────────────────────────────────────────────────


# Returns "" if the model is valid for saving, otherwise a user-facing message
# describing the first problem encountered.
static func validate(items: Array, journey_name: String) -> String:
	if journey_name.strip_edges() == "":
		return "Please enter a journey name."

	var top_round_count: int = items.reduce(
		func(acc: int, it: Dictionary) -> int:
			return acc + (1 if it.get("type", "round") == "round" else 0),
		0
	)
	if top_round_count == 0:
		return "Please add at least one round before saving."

	var round_idx_global: int = 0
	for item: Dictionary in items:
		var item_type: String = item.get("type", "round")
		match item_type:
			"round":
				round_idx_global += 1
				if (item.get("name", "") as String).strip_edges() == "":
					return "Round %d needs a name." % round_idx_global
				if item.get("funscript_path", "") == "":
					return 'Round "%s" needs a funscript.' % item.get("name", "?")
			"fork":
				var context_label: String = "fork after round %d" % round_idx_global
				var fork_error: String = validate_fork(item, context_label)
				if fork_error != "":
					return fork_error
			"storyboard":
				var lines: Array = item.get("lines", [])
				if lines.is_empty():
					return "A storyboard needs at least one line."
	return ""


# Recursively validates a fork. Returns "" if OK, or an error message.
# `context_label` is used in messages so the user knows where the error is
# (e.g. "fork after round 3" or "nested fork in path \"Path A\"").
# The name a new fork choice starts with: Path A to Path Z, then numbered.
static func default_fork_choice_name(existing_choices: int) -> String:
	if existing_choices < 26:
		return "Path %s" % char(65 + existing_choices)
	return "Path %d" % (existing_choices + 1)


static func validate_fork(fork_item: Dictionary, context_label: String) -> String:
	var paths: Array = fork_item.get("paths", [])
	if paths.size() < 2:
		return "The %s needs at least 2 paths." % context_label
	for pi in paths.size():
		var ppath: Dictionary = paths[pi]
		var pname: String = ppath.get("name", "")
		if pname.strip_edges() == "":
			return "Path %d of %s needs a name." % [pi + 1, context_label]
		var pi_list: Array = ppath.get("items", [])
		var pr_count: int = pi_list.reduce(
			func(acc: int, x: Dictionary) -> int:
				return acc + (1 if x.get("type", "round") == "round" else 0),
			0
		)
		if pr_count == 0:
			return 'Path "%s" (in %s) needs at least one round.' % [pname, context_label]
		for pi_item: Dictionary in pi_list:
			var pi_t: String = pi_item.get("type", "round")
			match pi_t:
				"round":
					if (pi_item.get("name", "") as String).strip_edges() == "":
						return 'A round in path "%s" needs a name.' % pname
					if pi_item.get("funscript_path", "") == "":
						return (
							'Round "%s" in path "%s" needs a funscript.'
							% [pi_item.get("name", "?"), pname]
						)
				"fork":
					var nested_err: String = validate_fork(
						pi_item, 'nested fork in path "%s"' % pname
					)
					if nested_err != "":
						return nested_err
	return ""


# ── Filesystem helpers ──────────────────────────────────────────────────────


# Resolves a round's video: the explicit scanner-provided path when present
# (the shared-media / VideoPath case), else a folder-scan fallback so journeys
# saved before VideoPath keep resolving. r is a scanner round_data dict.
static func _round_video(r: Dictionary) -> String:
	var explicit: String = r.get("video_path", "")
	if explicit != "":
		return explicit
	return find_video_in_round(r.get("folder", ""))


# Returns the path to the first video file in `folder`, or "" if none.
static func find_video_in_round(folder: String) -> String:
	if folder == "":
		return ""
	var dir: DirAccess = DirAccess.open(folder)
	if dir == null:
		return ""
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.get_extension().to_lower() in VIDEO_EXTENSIONS:
			dir.list_dir_end()
			return folder + "/" + fname
		fname = dir.get_next()
	dir.list_dir_end()
	return ""


# ── Shared content pool ──────────────────────────────────────────────────────
# Per-round playback assets (video / funscript / axis / vib / boss image) are
# stored once under content/m_<fingerprint>.<ext> and referenced by explicit
# paths, so an asset reused across rounds (e.g. a clip used by a Normal round and
# a Cursed round in a fork) lives on disk and in the shared zip exactly once.
# (The media/ folder is separate — it holds journey images.)


# Source identity for pool dedup: globalized path + byte size + mtime, hashed to
# a short hex. Deliberately NOT a content hash — that would mean reading whole
# multi-GB videos every save. Two rounds reusing the same source file produce the
# same fingerprint (so they pool to one file); editing the source (new size or
# mtime) yields a new fingerprint, so a re-save picks up the changed bytes.
# The round's SEGMENTS (see segments_identity) join the identity, because they change the
# baked output bytes: two rounds cutting one source identically still pool to one file, while
# different cuts get distinct files. The full-clip and single-window forms reproduce the legacy
# identity strings EXACTLY, so every pooled rel that exists today stays stable across the
# upgrade — without that, the first 0.6.2 save of any trimmed journey would re-bake every clip.
#
# `variant` does the same job for any other transform that changes the OUTPUT bytes while the
# source is unchanged — currently the animated-image bake, whose size cap differs per surface. One
# GIF used as a boss image (760x480) and a storyboard background (1920x1080) must NOT pool to one
# file; with the same cap on two rounds, it still does. Empty variant = the legacy identity, so
# every existing pooled rel stays stable.
static func media_fingerprint(src: String, segments: Array = [], variant: String = "") -> String:
	var abs: String = ProjectSettings.globalize_path(src)
	var size: int = 0
	var f: FileAccess = FileAccess.open(abs, FileAccess.READ)
	if f != null:
		size = f.get_length()
		f.close()
	var mtime: int = FileAccess.get_modified_time(abs)
	var identity: String = "%s|%d|%d" % [abs, size, mtime]
	var seg_id: String = segments_identity(segments)
	if seg_id != "":
		identity += "|" + seg_id
	if variant != "":
		identity += "|" + variant
	return identity.sha256_text().substr(0, 16)


# Journey-root-relative path for a fingerprinted pooled content file. Pooled
# playback content (video / funscript / axis / vib / boss image) lives under
# content/, kept separate from media/ which holds journey IMAGES (cover,
# storyboard art, fork-path art).
static func pooled_media_rel(fingerprint: String, ext: String, source: String = "") -> String:
	# A readable source-name prefix keeps content/ browsable ("clip__<fp>.mp4") while the fingerprint
	# still drives dedup + collision-safety. Same fingerprint ⇒ same source ⇒ same prefix, so dedup is
	# unaffected. Source-less callers fall back to the legacy "m_<fp>" spelling.
	if source == "":
		return "content/m_%s.%s" % [fingerprint, ext]
	return "content/%s__%s.%s" % [_pooled_prefix(source), fingerprint, ext]


# A filesystem-safe, length-bounded stem derived from a source filename, for the readable pool prefix.
# Drops all extensions, recovers the stem of an ALREADY-pooled file (so re-saving doesn't grow the name
# `clip__fp__fp2…`), sanitizes to [A-Za-z0-9_-] with single-underscore runs, and caps the length.
static func _pooled_prefix(source: String) -> String:
	var base: String = source.get_file()
	var dot: int = base.find(".")
	if dot > 0:
		base = base.substr(0, dot)
	base = _strip_pool_suffix(base)
	base = RegEx.create_from_string("[^A-Za-z0-9_-]+").sub(base, "_", true)
	base = RegEx.create_from_string("_+").sub(base, "_", true)  # keep "__" as the separator, not in the stem
	base = base.lstrip("_").rstrip("_")
	if base.length() > 40:
		base = base.substr(0, 40).rstrip("_")
	return base if base != "" else "media"


# True iff `path` names a file this journey pooled into content/ (either the readable `<name>__<fp>`
# or legacy `m_<fp>` spelling). Drives hardlink reuse on re-save. Splits on "/" rather than using
# get_base_dir(), which returns "" for a single-component relative path like "content/x.mp4".
static func is_pooled_content_path(path: String) -> bool:
	var parts: PackedStringArray = path.split("/")
	if parts.size() < 2 or parts[parts.size() - 2] != "content":
		return false
	var stem: String = parts[parts.size() - 1]
	var dot: int = stem.find(".")
	if dot > 0:
		stem = stem.substr(0, dot)  # part before the first extension (handles "…​.pitch.funscript")
	if stem.begins_with("m_") and is_hex16(stem.substr(2)):
		return true
	var us: int = stem.rfind("__")
	return us >= 0 and is_hex16(stem.substr(us + 2))


# True iff `s` is exactly a 16-char lowercase/uppercase hex string — the shape of a pooled fingerprint.
# (Not String.is_valid_hex_number: that range-parses as an int, so it rejects 16-hex values > int64.)
static func is_hex16(s: String) -> bool:
	if s.length() != 16:
		return false
	for i: int in 16:
		var c: int = s.unicode_at(i)
		if not ((c >= 48 and c <= 57) or (c >= 97 and c <= 102) or (c >= 65 and c <= 70)):
			return false
	return true


# Recovers the readable stem of a pooled filename: strips a trailing "__<16 hex>" (new form) and treats
# the legacy "m_<16 hex>" as nameless (its original filename wasn't preserved).
static func _strip_pool_suffix(base: String) -> String:
	if base.begins_with("m_") and is_hex16(base.substr(2)):
		return ""
	var us: int = base.rfind("__")
	if us >= 0 and is_hex16(base.substr(us + 2)):
		return base.substr(0, us)
	return base


# Pure dedup planner (the testable core of the save-time pooling). `sources` is
# an ordered Array of {fingerprint, ext}; returns a parallel Array of
# {rel, copy} where `copy` is true only the first time a given pooled rel is
# seen — repeats reference the same rel and skip the write. The save flow mirrors
# this with a live map so it can interleave the async transcode/copy work.
static func plan_media_pool(sources: Array) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for s: Dictionary in sources:
		var rel: String = pooled_media_rel(
			s.get("fingerprint", ""), s.get("ext", ""), str(s.get("src", ""))
		)
		var is_copy: bool = not seen.has(rel)
		seen[rel] = true
		out.append({"rel": rel, "copy": is_copy})
	return out


# Recursively deletes a directory and all its contents. Accepts either a
# user:// path or an OS-absolute path — globalize_path leaves absolutes
# unchanged, so this is safe for both callers.
static func delete_dir_recursive(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		var child: String = path + "/" + fname
		if dir.current_is_dir():
			delete_dir_recursive(child)
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(child))
		fname = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# Loads an image by inspecting magic bytes rather than trusting the file
# extension — handles covers that are JPEG/WebP saved with a .png extension.
# Returns the Image, or null if the path is empty / unreadable / undecodable.
static func load_image_smart(user_path: String) -> Image:
	if user_path == "":
		return null
	var abs_path: String = ProjectSettings.globalize_path(user_path)
	var f: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return null
	var bytes: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	if bytes.is_empty():
		return null

	var img: Image = Image.new()
	var err: Error

	if (
		bytes.size() >= 4
		and bytes[0] == 0x89
		and bytes[1] == 0x50
		and bytes[2] == 0x4E
		and bytes[3] == 0x47
	):
		err = img.load_png_from_buffer(bytes)
	elif bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8 and bytes[2] == 0xFF:
		err = img.load_jpg_from_buffer(bytes)
	elif (
		bytes.size() >= 12
		and bytes[0] == 0x52
		and bytes[1] == 0x49
		and bytes[2] == 0x46
		and bytes[3] == 0x46
		and bytes[8] == 0x57
		and bytes[9] == 0x45
		and bytes[10] == 0x42
		and bytes[11] == 0x50
	):
		err = img.load_webp_from_buffer(bytes)
	else:
		err = img.load_jpg_from_buffer(bytes)
		if err != OK:
			err = img.load_png_from_buffer(bytes)
		if err != OK:
			err = img.load_webp_from_buffer(bytes)

	return img if err == OK else null


# Parses a funscript and returns {count, length_ms}: the number of actions and
# the timestamp of the last action. Both 0 if the file is missing/unreadable.
# JourneyBuilder calls this once at save time to cache the stats into
# journey.json so the catalogue scan never has to re-parse funscripts.
# Loads a funscript's action points as an Array of Vector2(at_ms, pos), sorted by
# time. Returns [] if the file is missing or malformed. Used by the in-builder
# funscript preview graph.
static func read_funscript_actions(path: String) -> Array:
	var points: Array = []
	if path == "" or not FileAccess.file_exists(path):
		return points
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return points
	var parser: JSON = JSON.new()
	if parser.parse(f.get_as_text()) == OK and parser.data is Dictionary:
		for a in (parser.data as Dictionary).get("actions", []):
			if a is Dictionary:
				points.append(Vector2(float(a.get("at", 0)), float(a.get("pos", 0))))
	f.close()
	points.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.x < q.x)
	return points


# ── Funscript trim (per-round video trim bake) ───────────────────────────────


# Trims time-sorted Vector2(at_ms, pos) action points to the [in_ms, out_ms]
# window and rebases them to t=0. out_ms <= 0 means "to the end". Boundary
# strokes are preserved by SYNTHESIZING an interpolated point exactly at each
# cut that lands mid-stroke — otherwise the device would snap from its home
# position to the first kept action (or stop short of the last stroke's true
# position at the out-cut). Returns [] when the window is empty/invalid.
static func trim_action_points(points: Array, in_ms: int, out_ms: int) -> Array:
	var end_ms: int = out_ms if out_ms > 0 else (1 << 62)
	if in_ms >= end_ms:
		return []
	var out: Array = []
	for i: int in points.size():
		var p: Vector2 = points[i]
		if p.x < in_ms:
			continue
		if p.x > end_ms:
			break
		# Entering the window mid-stroke: anchor the interpolated position at t=0.
		if out.is_empty() and p.x > in_ms and i > 0:
			out.append(Vector2(0, _pos_at(points[i - 1], p, in_ms)))
		out.append(Vector2(p.x - in_ms, p.y))
	# Leaving the window mid-stroke: anchor the interpolated position at the end.
	if not out.is_empty():
		var last_kept: Vector2 = out[-1]
		if last_kept.x + in_ms < end_ms:
			for i: int in points.size():
				var p: Vector2 = points[i]
				if p.x > end_ms and i > 0 and (points[i - 1] as Vector2).x < end_ms:
					out.append(Vector2(end_ms - in_ms, _pos_at(points[i - 1], p, end_ms)))
					break
	elif points.size() >= 2:
		# The whole window sits inside one long stroke: two interpolated anchors.
		for i: int in range(1, points.size()):
			var a: Vector2 = points[i - 1]
			var b: Vector2 = points[i]
			if a.x <= in_ms and b.x >= end_ms:
				out.append(Vector2(0, _pos_at(a, b, in_ms)))
				out.append(Vector2(end_ms - in_ms, _pos_at(a, b, end_ms)))
				break
	return out


# Applies an override item's trim window {in_ms, out_ms} to one channel's actions (trimmed + rebased to 0
# via trim_action_points). A no-op when the window isn't set or covers the whole clip, so an untrimmed
# override is untouched. Bundle-wide: the SAME window is applied to every channel to keep them aligned, so
# a user can lift a favourite section out of a long script instead of authoring one from scratch.
static func apply_override_trim(actions: Array, trim: Dictionary) -> Array:
	if actions.is_empty() or trim.is_empty():
		return actions
	var in_ms: int = maxi(0, int(trim.get("in_ms", 0)))
	var out_ms: int = int(trim.get("out_ms", 0))
	var full: int = int((actions[actions.size() - 1] as Vector2).x)
	if in_ms <= 0 and (out_ms <= 0 or out_ms >= full):
		return actions  # full range → nothing to cut
	return trim_action_points(actions, in_ms, out_ms if out_ms > 0 else 0)


# "m:ss" (or "h:mm:ss", or plain seconds) → milliseconds. Empty/garbage → 0.
static func mmss_to_ms(text: String) -> int:
	var t: String = text.strip_edges()
	if t == "":
		return 0
	var total: float = 0.0
	for part: String in t.split(":"):
		total = total * 60.0 + part.to_float()
	return maxi(0, roundi(total * 1000.0))


# Milliseconds → "m:ss" (the format mmss_to_ms accepts back).
static func ms_to_mmss(ms: int) -> String:
	var s: int = maxi(0, ms) / 1000
	return "%d:%02d" % [s / 60, s % 60]


# Linear position between two action points at time t.
static func _pos_at(a: Vector2, b: Vector2, t: float) -> float:
	if b.x <= a.x:
		return b.y
	return roundf(lerpf(a.y, b.y, (t - a.x) / (b.x - a.x)))


# ── Section looping (legacy — migration only) ──────────────────────────────
# Section looping used to be its own pair of windows (trim + an inner loop window ×N). It is
# now expressed as repeated SEGMENTS, so nothing below is part of the live save path: these
# two survive purely so normalize_segments can recognise a round authored before segments
# existed and expand it into the equivalent segment list. Don't build on them.

# (The old LOOP_MAX_COUNT ceiling is gone with the spinbox that enforced it — segments have no
# repeat cap. A long bake is the author's call and their time; it's async and cancellable.)


# True when the legacy loop params describe a real repeat (≥2 passes over a non-empty window
# that sits within the trim). Anything else was never a loop, so it migrates as a plain trim.
static func has_section_loop(
	trim_in: int, trim_out: int, loop_in: int, loop_out: int, count: int
) -> bool:
	if count < 2 or loop_out <= loop_in:
		return false
	var t_out: int = trim_out if trim_out > 0 else (1 << 62)
	return loop_in >= trim_in and loop_out <= t_out


# Appends `seg` (points rebased to 0) shifted by `offset` ms. Collapses a seam duplicate — the
# boundary anchor trim_action_points leaves at the end of one segment and the start of the next
# share a timestamp — keeping the later position so the joins stay clean.
static func _append_shifted_points(out: Array, seg: Array, offset: int) -> void:
	for p: Vector2 in seg:
		var at: int = int(p.x) + offset
		if not out.is_empty() and int((out[-1] as Vector2).x) == at:
			out[-1] = Vector2(at, p.y)
			continue
		out.append(Vector2(at, p.y))


# ── Segments (the EDL) ──────────────────────────────────────────────────────
# A round's video is an ordered list of SOURCE windows: [{in_ms, out_ms}, …], played back to
# back and concatenated at save. The runtime still sees one plain clip.
#
# One list subsumes trim AND section looping: a trim is one segment, a loop is the same window
# listed N times, a cut is what survives, a rearrangement is list order. No `repeat` field — a
# repeat IS a duplicated row, which is what makes duplicate, reorder and loop one operation.
#
# Windows may overlap and may run out of order. `out_ms <= 0` means "to the end": a pure
# function can't probe the file, so that's the only open-ended form. Empty list = full clip.


# Canonical segment list for a round's editor `data`, migrating the legacy trim/section-loop
# fields when `segments` isn't present. One-way and idempotent, so load → save → load is
# stable. The legacy shapes map exactly onto their replacements, so a migrated round bakes to
# the same bytes it did before.
static func normalize_segments(data: Dictionary) -> Array:
	if data.has("segments"):
		return coerce_segments(data.get("segments", []))

	var trim_in: int = int(data.get("trim_start_ms", 0))
	var trim_out: int = int(data.get("trim_end_ms", 0))
	var loop_in: int = int(data.get("loop_in_ms", 0))
	var loop_out: int = int(data.get("loop_out_ms", 0))
	var count: int = int(data.get("loop_count", 0))

	if has_section_loop(trim_in, trim_out, loop_in, loop_out, count):
		var segs: Array = []
		if loop_in > trim_in:
			segs.append({"in_ms": trim_in, "out_ms": loop_in})
		for _k: int in count:
			segs.append({"in_ms": loop_in, "out_ms": loop_out})
		# trim_out == 0 legitimately means "to the end", so the finale is only empty when a
		# real trim_out sits at the loop's out point.
		if trim_out <= 0 or trim_out > loop_out:
			segs.append({"in_ms": loop_out, "out_ms": trim_out})
		return segs

	if trim_in > 0 or trim_out > 0:
		return [{"in_ms": trim_in, "out_ms": trim_out}]
	return []


# Coerces a raw segments array (JSON loads every number as float — the "coins lesson") and
# drops entries that can't describe a window: negative starts, or a closed window that ends
# at or before it begins. An open end (out_ms <= 0) is always kept.
static func coerce_segments(raw: Variant) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for s: Variant in raw:
		if not (s is Dictionary):
			continue
		var a: int = maxi(0, int((s as Dictionary).get("in_ms", 0)))
		var b: int = int((s as Dictionary).get("out_ms", 0))
		if b > 0 and b <= a:
			continue
		out.append({"in_ms": a, "out_ms": maxi(0, b)})
	return out


# Total baked length of a segment list, in ms. `source_len_ms` resolves open-ended segments
# (out_ms <= 0); pass the probed source duration. An empty list is the whole source.
static func segments_total_ms(segments: Array, source_len_ms: int) -> int:
	if segments.is_empty():
		return maxi(0, source_len_ms)
	var total: int = 0
	for seg: Dictionary in segments:
		var end_ms: int = int(seg.get("out_ms", 0))
		if end_ms <= 0:
			end_ms = source_len_ms
		total += maxi(0, end_ms - int(seg.get("in_ms", 0)))
	return total


# Bakes the action list for a segment list: each window cut and rebased by trim_action_points
# (keeping its interpolated boundary anchors), then laid end to end. Returns points rebased to
# 0; an empty list returns `points` untouched.
#
# `source_len_ms` resolves open ends, falling back to the last action's timestamp — right for a
# funscript running to the end of its clip, harmless otherwise (a trailing gap has no actions).
static func build_edl_action_points(
	points: Array, segments: Array, source_len_ms: int = 0
) -> Array:
	if segments.is_empty():
		return points
	var src_end: int = source_len_ms
	if src_end <= 0 and not points.is_empty():
		src_end = int((points[-1] as Vector2).x)

	var out: Array = []
	var at: int = 0  # running offset into the baked timeline
	for seg: Dictionary in segments:
		var start_ms: int = int(seg.get("in_ms", 0))
		var out_ms: int = int(seg.get("out_ms", 0))
		_append_shifted_points(out, trim_action_points(points, start_ms, out_ms), at)
		at += maxi(0, (out_ms if out_ms > 0 else src_end) - start_ms)
	return out


# Replaces a parsed funscript's `actions` with the baked EDL set (as {at, pos} ints),
# preserving every other metadata key. The one funscript rewriter for the save bake — main
# funscript and axis/vib siblings alike. An empty segment list returns it unchanged.
static func edl_funscript_json(
	fs: Dictionary, segments: Array, source_len_ms: int = 0
) -> Dictionary:
	if segments.is_empty():
		return fs.duplicate(true)
	var points: Array = []
	for a in fs.get("actions", []):
		if a is Dictionary:
			points.append(Vector2(float(a.get("at", 0)), float(a.get("pos", 0))))
	points.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.x < q.x)
	var built: Array = build_edl_action_points(points, segments, source_len_ms)
	var out: Dictionary = fs.duplicate(true)
	var actions: Array = []
	for p: Vector2 in built:
		actions.append({"at": int(p.x), "pos": int(p.y)})
	out["actions"] = actions
	return out


# Fingerprint identity suffix for a segment list (see media_fingerprint).
#
# The pooled filename derives from this, so changing the SPELLING re-bakes every affected clip.
# Two forms are byte-identical to what shipped before segments existed, on purpose: an empty
# list → "", one segment → "trim:a-b". Anything a trim couldn't express gets "edl:".
static func segments_identity(segments: Array) -> String:
	if segments.is_empty():
		return ""
	if segments.size() == 1:
		var only: Dictionary = segments[0]
		var a: int = int(only.get("in_ms", 0))
		var b: int = int(only.get("out_ms", 0))
		# One window spanning the whole source IS the full clip — same bytes, same identity.
		if a <= 0 and b <= 0:
			return ""
		return "trim:%d-%d" % [a, b]
	var parts: PackedStringArray = []
	for s: Dictionary in segments:
		parts.append("%d-%d" % [int(s.get("in_ms", 0)), int(s.get("out_ms", 0))])
	return "edl:" + ",".join(parts)


# read_funscript_stats memo: path -> {mtime, stats}. The builder's live badges ask for the same scripts
# on every canvas layout, and each ask used to open and JSON-parse the whole file. Keyed on the file's
# modified time, so a script edited or replaced on disk is read again. Bounded only so a session that
# scans a very large library cannot grow it forever — past the cap it simply starts over.
static var _funscript_stats_memo: Dictionary = {}
const FUNSCRIPT_STATS_MEMO_MAX: int = 4096


static func read_funscript_stats(path: String) -> Dictionary:
	var result: Dictionary = {"count": 0, "length_ms": 0}
	if path == "" or not FileAccess.file_exists(path):
		return result
	var mtime: int = FileAccess.get_modified_time(path)
	var memo: Variant = _funscript_stats_memo.get(path)
	if memo != null and int((memo as Dictionary)["mtime"]) == mtime:
		# A copy, so a caller that edits its result cannot change what the next caller is told.
		return ((memo as Dictionary)["stats"] as Dictionary).duplicate()
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return result
	var parser: JSON = JSON.new()
	if parser.parse(f.get_as_text()) == OK and parser.data is Dictionary:
		var actions: Array = (parser.data as Dictionary).get("actions", [])
		result["count"] = actions.size()
		if not actions.is_empty():
			result["length_ms"] = int(actions[-1].get("at", 0))
	f.close()
	if _funscript_stats_memo.size() >= FUNSCRIPT_STATS_MEMO_MAX:
		_funscript_stats_memo.clear()
	_funscript_stats_memo[path] = {"mtime": mtime, "stats": result.duplicate()}
	return result


# True when any round node in the graph carries a video_path. Drives the save's transcode
# plan + whether to show the streaming modal.
static func graph_has_any_video(graph: Dictionary) -> bool:
	for id: String in graph.get("nodes", {}):
		var n: Dictionary = graph["nodes"][id]
		if str(n.get("type", "")) != "round":
			continue
		var data: Dictionary = n.get("data", {})
		if str(data.get("video_path", "")) != "":
			return true
		# A pool round's videos live in its entries.
		for pe: Variant in data.get("pool_entries", []):
			if str((pe as Dictionary).get("video_path", "")) != "":
				return true
	return false


# Unique video source paths across every round node, for transcode probing (a source reused
# across rounds is probed once — identity by path).
static func graph_video_sources(graph: Dictionary) -> Array:
	var sources: Array = []
	for id: String in graph.get("nodes", {}):
		var n: Dictionary = graph["nodes"][id]
		if str(n.get("type", "")) == "round":
			var v: String = str((n.get("data", {}) as Dictionary).get("video_path", ""))
			if v != "" and not sources.has(v):
				sources.append(v)
	return sources


# Sanitize an arbitrary string into a filesystem-safe folder name.
# (Moved from JourneyBuilder.gd — used by the save flow.)
static func sanitize_folder_name(name: String) -> String:
	const INVALID: String = '\\/:*?"<>|'
	# Trim surrounding whitespace FIRST — otherwise leading/trailing spaces become
	# underscores below and can no longer be stripped.
	var result: String = ""
	for ch: String in name.strip_edges():
		if ch in INVALID:
			continue
		result += "_" if ch == " " else ch
	# Windows forbids folder names ending in a dot or space — NTFS lets Godot create them
	# via native paths, but Win32/Explorer then can't open or delete them ("location is not
	# available"). And a LEADING dot makes JourneyScanner.scan_all skip the folder (it hides
	# ".~save_*" staging), so the journey would save yet never appear in the catalogue.
	while result.length() > 0 and (result.ends_with(".") or result.ends_with(" ")):
		result = result.substr(0, result.length() - 1)
	while result.begins_with("."):
		result = result.substr(1)
	return result if result != "" else "Journey"
