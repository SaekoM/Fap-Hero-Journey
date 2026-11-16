class_name MiniGameStyle
extends RefCounted

# How a journey looks and sounds: five independent parts (palette, material, panel frame, particles and sound set).
# A journey picks one style, a rendition may have its own, and a mini-game may override it. A preset names all five
# parts; CUSTOM lets the author pick each, and its palette may be four colours of the author's own.
# MINIGAMES_DESIGN.md → "Journey style".
#
# A stored style is {} or {preset} or {preset: "custom", palette, material, frame, particles, sounds}, with
# `colours` {surface, edge, accent, glow} as well when the palette is the author's own:
#   on a journey ("Style"), {} means the app's own style, which is how everything looked before styles;
#   on a rendition ("Style"), {} means its parent's style;
#   on a game ("style"), {} means the journey's style.
#
# A style never carries meaning. Good, bad and warning colours stay the player's colour mode's, so a style can't undo
# a colour-blind palette, and HIGH CONTRAST replaces a style's surfaces and edges as well.

const PRESET_APP: String = "app"
const PRESET_STONE: String = "stone"
const PRESET_BRASS: String = "brass"
const PRESET_NEON: String = "neon"
const PRESET_PAPER: String = "paper"
const PRESET_GLASS: String = "glass"
const PRESET_GOTHIC: String = "gothic"
const PRESET_HORROR: String = "horror"
const PRESET_GIRLY: String = "girly"
const PRESET_CYBERPUNK: String = "cyberpunk"
const PRESET_CUSTOM: String = "custom"
const PRESETS: Array[String] = [
	PRESET_APP,
	PRESET_STONE,
	PRESET_BRASS,
	PRESET_NEON,
	PRESET_PAPER,
	PRESET_GLASS,
	PRESET_GOTHIC,
	PRESET_HORROR,
	PRESET_GIRLY,
	PRESET_CYBERPUNK,
]
const PRESET_NAMES: Dictionary = {
	PRESET_APP: "The app's own",
	PRESET_STONE: "Stone",
	PRESET_BRASS: "Brass",
	PRESET_NEON: "Neon",
	PRESET_PAPER: "Paper",
	PRESET_GLASS: "Glass",
	PRESET_GOTHIC: "Gothic",
	PRESET_HORROR: "Horror",
	PRESET_GIRLY: "Girly",
	PRESET_CYBERPUNK: "Cyberpunk",
	PRESET_CUSTOM: "Custom",
}

# Where a journey's style is kept in journey.json, and where builds before the journey style kept the mini-games'.
const JOURNEY_KEY: String = "Style"
const FORMER_JOURNEY_KEY: String = "GameStyle"

const PART_PALETTE: String = "palette"
const PART_MATERIAL: String = "material"
const PART_FRAME: String = "frame"
const PART_PARTICLES: String = "particles"
const PART_SOUNDS: String = "sounds"
const PARTS: Array[String] = [PART_PALETTE, PART_MATERIAL, PART_FRAME, PART_PARTICLES, PART_SOUNDS]

# Each palette is named after the preset it comes from, but for the author's own colours.
const PALETTE_OWN: String = "own"
const PALETTES: Array[String] = [
	PRESET_APP,
	PRESET_STONE,
	PRESET_BRASS,
	PRESET_NEON,
	PRESET_PAPER,
	PRESET_GLASS,
	PRESET_GOTHIC,
	PRESET_HORROR,
	PRESET_GIRLY,
	PRESET_CYBERPUNK,
	PALETTE_OWN,
]
const PALETTE_NAMES: Dictionary = {
	PRESET_APP: "The app's own",
	PRESET_STONE: "Stone",
	PRESET_BRASS: "Brass",
	PRESET_NEON: "Neon",
	PRESET_PAPER: "Paper",
	PRESET_GLASS: "Glass",
	PRESET_GOTHIC: "Gothic",
	PRESET_HORROR: "Horror",
	PRESET_GIRLY: "Girly",
	PRESET_CYBERPUNK: "Cyberpunk",
	PALETTE_OWN: "Your own colours",
}

# The four colours an author picks for a palette of their own. Every other role is worked out from them
# (own_palette_colours), so no choice of theirs can leave text unreadable.
const COLOURS_KEY: String = "colours"
const OWN_SURFACE: String = "surface"
const OWN_EDGE: String = "edge"
const OWN_ACCENT: String = "accent"
const OWN_GLOW: String = "glow"
const OWN_COLOUR_ROLES: Array[String] = [OWN_SURFACE, OWN_EDGE, OWN_ACCENT, OWN_GLOW]
const DEFAULT_OWN_COLOURS: Dictionary = {
	OWN_SURFACE: "#1b1530",
	OWN_EDGE: "#6a58a8",
	OWN_ACCENT: "#8f7cff",
	OWN_GLOW: "#ffa626",
}
# How an author's surface and edge become the deeper surface and the lighter edge beside them.
const OWN_DEEP_ON_DARK: float = 0.4
const OWN_DEEP_ON_LIGHT: float = 0.1
const OWN_EDGE_LIGHTER: float = 0.35
const OWN_EDGE_DARKER: float = 0.3
# Ink for a light surface: the surface itself, taken most of the way to black.
const OWN_INK: float = 0.85
const OWN_INK_DIM: float = 0.6

# A colour that sits this close in hue to one that means something, while this vivid, is easy to mistake for it.
const MEANING_HUE_WINDOW: float = 0.055
const MEANING_LEAST_SATURATION: float = 0.45
const MEANING_LEAST_BRIGHTNESS: float = 0.3

const MATERIAL_FLAT: String = "flat"
const MATERIAL_ROUGH: String = "rough"
const MATERIAL_BEVELLED: String = "bevelled"
const MATERIAL_GLOWING: String = "glowing"
const MATERIAL_DRAWN: String = "drawn"
const MATERIAL_GLOSSY: String = "glossy"
const MATERIALS: Array[String] = [
	MATERIAL_FLAT,
	MATERIAL_ROUGH,
	MATERIAL_BEVELLED,
	MATERIAL_GLOWING,
	MATERIAL_DRAWN,
	MATERIAL_GLOSSY,
]

const FRAME_PLAIN: String = "plain"
const FRAME_NOTCHED: String = "notched"
const FRAME_DOUBLE: String = "double"
const FRAME_BRACKETS: String = "brackets"
const FRAME_THIN: String = "thin"
const FRAME_ORNATE: String = "ornate"
const FRAME_ROUNDED: String = "rounded"
const FRAMES: Array[String] = [
	FRAME_PLAIN,
	FRAME_NOTCHED,
	FRAME_DOUBLE,
	FRAME_BRACKETS,
	FRAME_THIN,
	FRAME_ORNATE,
	FRAME_ROUNDED,
]

const PARTICLES_SPARKS: String = "sparks"
const PARTICLES_SHARDS: String = "shards"
const PARTICLES_MOTES: String = "motes"
const PARTICLES_PETALS: String = "petals"
const PARTICLES_BUBBLES: String = "bubbles"
const PARTICLES_EMBERS: String = "embers"
const PARTICLES_ASH: String = "ash"
const PARTICLES_DRIPS: String = "drips"
const PARTICLES_HEARTS: String = "hearts"
const PARTICLES_GLITCH: String = "glitch"
const PARTICLE_KINDS: Array[String] = [
	PARTICLES_SPARKS,
	PARTICLES_SHARDS,
	PARTICLES_MOTES,
	PARTICLES_PETALS,
	PARTICLES_BUBBLES,
	PARTICLES_EMBERS,
	PARTICLES_ASH,
	PARTICLES_DRIPS,
	PARTICLES_HEARTS,
	PARTICLES_GLITCH,
]

const SOUNDS_APP: String = "app"
const SOUNDS_LOW: String = "low"
const SOUNDS_BRIGHT: String = "bright"
const SOUNDS_SQUARE: String = "square"
const SOUNDS_SOFT: String = "soft"
const SOUNDS_HIGH: String = "high"
const SOUND_SETS: Array[String] = [
	SOUNDS_APP, SOUNDS_LOW, SOUNDS_BRIGHT, SOUNDS_SQUARE, SOUNDS_SOFT, SOUNDS_HIGH
]

# What each part may be.
const PART_CHOICES: Dictionary = {
	PART_PALETTE: PALETTES,
	PART_MATERIAL: MATERIALS,
	PART_FRAME: FRAMES,
	PART_PARTICLES: PARTICLE_KINDS,
	PART_SOUNDS: SOUND_SETS,
}

# What each choice is called in the builder.
const MATERIAL_NAMES: Dictionary = {
	MATERIAL_FLAT: "Flat",
	MATERIAL_ROUGH: "Rough",
	MATERIAL_BEVELLED: "Bevelled",
	MATERIAL_GLOWING: "Glowing",
	MATERIAL_DRAWN: "Drawn",
	MATERIAL_GLOSSY: "Glossy",
}
const FRAME_NAMES: Dictionary = {
	FRAME_PLAIN: "Plain",
	FRAME_NOTCHED: "Notched",
	FRAME_DOUBLE: "Double line",
	FRAME_BRACKETS: "Corner brackets",
	FRAME_THIN: "Thin",
	FRAME_ORNATE: "Ornate",
	FRAME_ROUNDED: "Rounded",
}
const PARTICLE_NAMES: Dictionary = {
	PARTICLES_SPARKS: "Sparks",
	PARTICLES_SHARDS: "Shards",
	PARTICLES_MOTES: "Motes",
	PARTICLES_PETALS: "Petals",
	PARTICLES_BUBBLES: "Bubbles",
	PARTICLES_EMBERS: "Embers",
	PARTICLES_ASH: "Ash",
	PARTICLES_DRIPS: "Drips",
	PARTICLES_HEARTS: "Hearts",
	PARTICLES_GLITCH: "Glitch",
}
const SOUND_SET_NAMES: Dictionary = {
	SOUNDS_APP: "The app's own",
	SOUNDS_LOW: "Low",
	SOUNDS_BRIGHT: "Bright",
	SOUNDS_SQUARE: "Square",
	SOUNDS_SOFT: "Soft",
	SOUNDS_HIGH: "High",
}
const PART_CHOICE_NAMES: Dictionary = {
	PART_PALETTE: PALETTE_NAMES,
	PART_MATERIAL: MATERIAL_NAMES,
	PART_FRAME: FRAME_NAMES,
	PART_PARTICLES: PARTICLE_NAMES,
	PART_SOUNDS: SOUND_SET_NAMES,
}

# The five parts each preset is made of. The app's own is how games looked before styles.
const PRESET_PARTS: Dictionary = {
	PRESET_APP:
	{
		PART_PALETTE: PRESET_APP,
		PART_MATERIAL: MATERIAL_FLAT,
		PART_FRAME: FRAME_PLAIN,
		PART_PARTICLES: PARTICLES_SPARKS,
		PART_SOUNDS: SOUNDS_APP,
	},
	PRESET_STONE:
	{
		PART_PALETTE: PRESET_STONE,
		PART_MATERIAL: MATERIAL_ROUGH,
		PART_FRAME: FRAME_NOTCHED,
		PART_PARTICLES: PARTICLES_SHARDS,
		PART_SOUNDS: SOUNDS_LOW,
	},
	PRESET_BRASS:
	{
		PART_PALETTE: PRESET_BRASS,
		PART_MATERIAL: MATERIAL_BEVELLED,
		PART_FRAME: FRAME_DOUBLE,
		PART_PARTICLES: PARTICLES_SPARKS,
		PART_SOUNDS: SOUNDS_BRIGHT,
	},
	PRESET_NEON:
	{
		PART_PALETTE: PRESET_NEON,
		PART_MATERIAL: MATERIAL_GLOWING,
		PART_FRAME: FRAME_BRACKETS,
		PART_PARTICLES: PARTICLES_MOTES,
		PART_SOUNDS: SOUNDS_SQUARE,
	},
	PRESET_PAPER:
	{
		PART_PALETTE: PRESET_PAPER,
		PART_MATERIAL: MATERIAL_DRAWN,
		PART_FRAME: FRAME_PLAIN,
		PART_PARTICLES: PARTICLES_PETALS,
		PART_SOUNDS: SOUNDS_SOFT,
	},
	PRESET_GLASS:
	{
		PART_PALETTE: PRESET_GLASS,
		PART_MATERIAL: MATERIAL_GLOSSY,
		PART_FRAME: FRAME_THIN,
		PART_PARTICLES: PARTICLES_BUBBLES,
		PART_SOUNDS: SOUNDS_HIGH,
	},
	PRESET_GOTHIC:
	{
		PART_PALETTE: PRESET_GOTHIC,
		PART_MATERIAL: MATERIAL_BEVELLED,
		PART_FRAME: FRAME_ORNATE,
		PART_PARTICLES: PARTICLES_ASH,
		PART_SOUNDS: SOUNDS_LOW,
	},
	PRESET_HORROR:
	{
		PART_PALETTE: PRESET_HORROR,
		PART_MATERIAL: MATERIAL_ROUGH,
		PART_FRAME: FRAME_NOTCHED,
		PART_PARTICLES: PARTICLES_DRIPS,
		PART_SOUNDS: SOUNDS_LOW,
	},
	PRESET_GIRLY:
	{
		PART_PALETTE: PRESET_GIRLY,
		PART_MATERIAL: MATERIAL_GLOSSY,
		PART_FRAME: FRAME_ROUNDED,
		PART_PARTICLES: PARTICLES_HEARTS,
		PART_SOUNDS: SOUNDS_HIGH,
	},
	PRESET_CYBERPUNK:
	{
		PART_PALETTE: PRESET_CYBERPUNK,
		PART_MATERIAL: MATERIAL_GLOWING,
		PART_FRAME: FRAME_BRACKETS,
		PART_PARTICLES: PARTICLES_GLITCH,
		PART_SOUNDS: SOUNDS_SQUARE,
	},
}

# What HIGH CONTRAST draws every style's surfaces and edges in.
const HIGH_CONTRAST_SURFACE: Color = Color(0.0, 0.0, 0.0, 1.0)
const HIGH_CONTRAST_EDGE: Color = Color(1.0, 1.0, 1.0, 1.0)

# How far a colour is taken towards black, at most, to be readable on a light surface.
const DARKEN_STEPS: int = 20

# The resolved style a game draws and sounds with.
var palette: String = PRESET_APP
var material: String = MATERIAL_FLAT
var frame: String = FRAME_PLAIN
var particles: String = PARTICLES_SPARKS
var sounds: String = SOUNDS_APP

# Decorative colours by role. None of them says good or bad: those come from the colour mode.
var surface: Color  # the game's panel
var surface_deep: Color  # wells and tracks set into the panel
var surface_card: Color  # a small card or tile laid on the panel
var edge: Color  # borders and outlines
var edge_light: Color  # the outline of a well or track, and highlights along an edge
var accent: Color  # the title, the main buttons and whatever the player acts on
var second: Color  # the lesser button beside the main one
var glow: Color  # bursts, light and celebration
var text: Color  # words on the surface
var text_dim: Color  # hints and quieter words


# A stored style made safe to use: {} when `raw` names no style, otherwise its preset, plus all five parts for a
# custom one, and its four colours when its palette is the author's own. An unknown preset is no style, and a
# custom style's unknown part falls back to the app's own.
static func normalize(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var preset: String = str((raw as Dictionary).get("preset", ""))
	if preset in PRESETS:
		return {"preset": preset}
	if preset != PRESET_CUSTOM:
		return {}
	var style: Dictionary = {"preset": PRESET_CUSTOM}
	for part: String in PARTS:
		var choice: String = str((raw as Dictionary).get(part, ""))
		style[part] = choice if choice in PART_CHOICES[part] else PRESET_PARTS[PRESET_APP][part]
	if style[PART_PALETTE] == PALETTE_OWN:
		style[COLOURS_KEY] = normalize_own_colours((raw as Dictionary).get(COLOURS_KEY, {}))
	return style


# An author's four colours made safe to use, each as "#rrggbb". One that is missing or unreadable takes its default.
static func normalize_own_colours(raw: Variant) -> Dictionary:
	var given: Dictionary = raw if raw is Dictionary else {}
	var colours: Dictionary = {}
	for role: String in OWN_COLOUR_ROLES:
		var html: String = str(given.get(role, ""))
		if not Color.html_is_valid(html):
			html = DEFAULT_OWN_COLOURS[role]
		colours[role] = "#" + Color.html(html).to_html(false)
	return colours


# The style kept in a journey's or a rendition's file: under "Style", or where builds before the journey style
# kept the mini-games' style.
static func stored_in(file_data: Dictionary) -> Dictionary:
	return normalize(file_data.get(JOURNEY_KEY, file_data.get(FORMER_JOURNEY_KEY, {})))


# What `choice` of `part` is called in the builder.
static func part_choice_name(part: String, choice: String) -> String:
	return str((PART_CHOICE_NAMES[part] as Dictionary).get(choice, choice))


# The five parts a stored style comes to; the app's own for {}. With the author's own palette, their four colours
# come too.
static func parts_of(style: Dictionary) -> Dictionary:
	var normal: Dictionary = normalize(style)
	if normal.is_empty():
		return (PRESET_PARTS[PRESET_APP] as Dictionary).duplicate()
	if normal["preset"] != PRESET_CUSTOM:
		return (PRESET_PARTS[normal["preset"]] as Dictionary).duplicate()
	var parts: Dictionary = {}
	for part: String in PARTS:
		parts[part] = normal[part]
	if normal.has(COLOURS_KEY):
		parts[COLOURS_KEY] = (normal[COLOURS_KEY] as Dictionary).duplicate()
	return parts


# What a stored style is called in the builder: its preset's name, or for a custom one, what it is made of.
static func summary(style: Dictionary) -> String:
	var normal: Dictionary = normalize(style)
	if normal.is_empty():
		return str(PRESET_NAMES[PRESET_APP])
	if normal["preset"] != PRESET_CUSTOM:
		return str(PRESET_NAMES[normal["preset"]])
	var made_of: PackedStringArray = []
	for part: String in PARTS:
		made_of.append(part_choice_name(part, normal[part]))
	return "Custom: " + ", ".join(made_of)


# The stored style a game plays with: its own if it has one, otherwise the journey's.
static func chosen_for(journey_style: Dictionary, definition: Dictionary) -> Dictionary:
	var own: Dictionary = normalize(definition.get("style", {}))
	return own if not own.is_empty() else normalize(journey_style)


# The style `definition` draws and sounds with in a journey whose style is `journey_style`, for a player on
# `colour_mode`. The game's own accent colour, if it has one, replaces the palette's.
static func resolve(
	journey_style: Dictionary, definition: Dictionary, colour_mode: String
) -> MiniGameStyle:
	var parts: Dictionary = parts_of(chosen_for(journey_style, definition))
	var style: MiniGameStyle = MiniGameStyle.new()
	style.palette = parts[PART_PALETTE]
	style.material = parts[PART_MATERIAL]
	style.frame = parts[PART_FRAME]
	style.particles = parts[PART_PARTICLES]
	style.sounds = parts[PART_SOUNDS]
	var colours: Dictionary = palette_colours(style.palette)
	if style.palette == PALETTE_OWN:
		colours = own_palette_colours(parts.get(COLOURS_KEY, {}))
	style.surface = colours["surface"]
	style.surface_deep = colours["surface_deep"]
	style.surface_card = colours["surface_card"]
	style.edge = colours["edge"]
	style.edge_light = colours["edge_light"]
	style.accent = colours["accent"]
	style.second = colours["second"]
	style.glow = colours["glow"]
	# A palette with a dark surface takes the app's text, which follows the player's colour mode.
	style.text = colours.get("text", UITheme.WHITE_SOFT)
	style.text_dim = colours.get("text_dim", UITheme.TEXT_HINT)
	var own_accent: String = str(definition.get("accent_color", ""))
	if own_accent != "" and Color.html_is_valid(own_accent):
		style.accent = Color.html(own_accent)
	# The app's own panel has always been edged in the game's accent.
	if bool(colours["edge_follows_accent"]):
		style.edge = style.accent
	# The app's own look is already what HIGH CONTRAST players see everywhere else, so it stays as it is.
	if colour_mode == UITheme.COLOUR_MODE_HIGH_CONTRAST and style.palette != PRESET_APP:
		style.surface = HIGH_CONTRAST_SURFACE
		style.surface_deep = HIGH_CONTRAST_SURFACE
		style.surface_card = HIGH_CONTRAST_SURFACE
		style.edge = HIGH_CONTRAST_EDGE
		style.edge_light = HIGH_CONTRAST_EDGE
		style.text = UITheme.WHITE_SOFT
		style.text_dim = UITheme.TEXT_HINT
	return style


# The style a game has in a journey with no style of its own: how games looked before styles.
static func app_style(definition: Dictionary = {}) -> MiniGameStyle:
	return resolve({}, definition, UITheme.colour_mode)


# Whether the surface is light enough that what's drawn on it has to be dark.
func is_light() -> bool:
	var ground: Color = _opaque_surface()
	return UITheme.contrast_ratio(ground, Color.BLACK) > UITheme.contrast_ratio(ground, Color.WHITE)


# `colour` as text on the surface. On a dark surface it is exactly what UITheme.style_label gives; on a light one
# it is taken towards black until it can be read.
func text_colour(colour: Color) -> Color:
	if not is_light():
		return UITheme.readable(colour, _opaque_surface())
	return _darkened(colour, UITheme.MIN_TEXT_CONTRAST)


# `colour` for a drawn mark on the surface (a ring, a tick, a cross). Left alone on a dark surface, where every
# mark was chosen to show; taken towards black on a light one.
func mark_colour(colour: Color) -> Color:
	if not is_light():
		return colour
	return _darkened(colour, UITheme.MIN_UI_CONTRAST)


# UITheme.style_label for a label on this style's surface.
func style_label(label: Label, colour: Color, font_size: int) -> void:
	label.add_theme_color_override("font_color", text_colour(colour))
	label.add_theme_font_size_override("font_size", font_size)
	label.uppercase = false


func _opaque_surface() -> Color:
	return Color(surface.r, surface.g, surface.b, 1.0)


func _darkened(colour: Color, minimum_contrast: float) -> Color:
	return _towards_black(colour, _opaque_surface(), minimum_contrast)


# `colour` made to stand out on `ground` by at least `minimum_contrast`, whichever of the two is the lighter: lifted
# towards white on a dark ground (UITheme.readable), taken towards black on a light one.
static func readable_on(colour: Color, ground: Color, minimum_contrast: float) -> Color:
	var opaque: Color = Color(ground.r, ground.g, ground.b, 1.0)
	if is_light_colour(opaque):
		return _towards_black(colour, opaque, minimum_contrast)
	return UITheme.readable(colour, opaque, minimum_contrast)


# Whether black shows better on `colour` than white does.
static func is_light_colour(colour: Color) -> bool:
	return UITheme.contrast_ratio(colour, Color.BLACK) > UITheme.contrast_ratio(colour, Color.WHITE)


static func _towards_black(colour: Color, ground: Color, minimum_contrast: float) -> Color:
	var drawn: Color = ground.lerp(Color(colour.r, colour.g, colour.b, 1.0), colour.a)
	var lowered: Color = drawn
	var step: int = 0
	while UITheme.contrast_ratio(lowered, ground) < minimum_contrast and step < DARKEN_STEPS:
		step += 1
		lowered = drawn.lerp(Color.BLACK, float(step) / DARKEN_STEPS)
	return lowered


# A palette's colours by role, plus whether its edges take the game's accent.
static func palette_colours(palette_id: String) -> Dictionary:
	match palette_id:
		PRESET_STONE:
			return _colours("#2b2d2f", "#17181a", "#6f7376", "#a9adaf", "#8fae5d", "#d9e6b8")
		PRESET_BRASS:
			return _colours("#2e2117", "#1a120c", "#8a6a34", "#d8b566", "#f0c14b", "#ffe9a8")
		PRESET_NEON:
			return _colours("#07080f", "#020308", "#2a2f55", "#6f7cff", "#29f0ff", "#ff4fd8")
		PRESET_PAPER:
			# The one light surface, so it brings its own ink for text.
			var paper: Dictionary = _colours(
				"#efe6d2", "#dccfb3", "#3b3329", "#6b5d4c", "#a8322d", "#c98b2b"
			)
			paper["text"] = Color.html("#2a241c")
			paper["text_dim"] = Color.html("#5f5446")
			return paper
		PRESET_GLASS:
			return _colours("#10202b", "#08131b", "#7fb6cf", "#d8f1fb", "#ffffff", "#bfe9ff")
		PRESET_GOTHIC:
			return _colours("#14101a", "#0b0810", "#6e6578", "#a79db3", "#8f2f4a", "#e2c48a")
		PRESET_HORROR:
			# The accent is a dark blood red by the owner's choice, near the red that means danger.
			return _colours("#120a0a", "#080404", "#5a2a22", "#9a5a4c", "#8e1616", "#e8e2cf")
		PRESET_GIRLY:
			# A light surface, like Paper, with its own ink.
			var girly: Dictionary = _colours(
				"#ffe3ee", "#f7c9da", "#e58fb4", "#c2608f", "#d92d86", "#b98cf0"
			)
			girly["text"] = Color.html("#3a1f2c")
			girly["text_dim"] = Color.html("#7a5567")
			return girly
		PRESET_CYBERPUNK:
			return _colours("#0a0b14", "#04050b", "#2b2f66", "#5a61c8", "#fcee0a", "#ff2a6d")
	return {
		"surface": UITheme.PANEL_BG_FORK,
		"surface_deep": UITheme.BAR_BG,
		"surface_card": UITheme.PANEL_BG_DEEP,
		"edge": UITheme.MINIGAME,
		"edge_light": UITheme.PURPLE_MID,
		"accent": UITheme.MINIGAME,
		"second": UITheme.PURPLE_BRIGHT,
		"glow": UITheme.AMBER,
		"edge_follows_accent": true,
	}


# The four colours of a preset's palette as an author's own would be stored, for an author to start from.
static func own_colours_from(palette_id: String) -> Dictionary:
	var colours: Dictionary = palette_colours(palette_id)
	var own: Dictionary = {}
	for role: String in OWN_COLOUR_ROLES:
		own[role] = "#" + (colours[role] as Color).to_html(false)
	return own


# A palette by role from an author's four colours. The deeper surface and the lighter edge are worked out from
# theirs, and the text is made readable on whatever surface they chose.
static func own_palette_colours(own: Variant) -> Dictionary:
	var chosen: Dictionary = normalize_own_colours(own)
	var surface: Color = Color.html(chosen[OWN_SURFACE])
	var edge: Color = Color.html(chosen[OWN_EDGE])
	var on_light: bool = is_light_colour(surface)
	var deep: Color = surface.darkened(OWN_DEEP_ON_LIGHT if on_light else OWN_DEEP_ON_DARK)
	var edge_light: Color = (
		edge.darkened(OWN_EDGE_DARKER) if on_light else edge.lightened(OWN_EDGE_LIGHTER)
	)
	var text: Color = surface.darkened(OWN_INK) if on_light else UITheme.WHITE_SOFT
	var text_dim: Color = surface.darkened(OWN_INK_DIM) if on_light else UITheme.TEXT_HINT
	return {
		"surface": surface,
		"surface_deep": deep,
		"surface_card": deep,
		"edge": edge,
		"edge_light": edge_light,
		"accent": Color.html(chosen[OWN_ACCENT]),
		"second": edge_light,
		"glow": Color.html(chosen[OWN_GLOW]),
		"text": readable_on(text, surface, UITheme.MIN_TEXT_CONTRAST),
		"text_dim": readable_on(text_dim, surface, UITheme.MIN_TEXT_CONTRAST),
		"edge_follows_accent": false,
	}


# What `colour` could be mistaken for: "danger", "warning" or "success" when it sits close to the colour the
# player's colour mode gives that meaning, otherwise "". For warning an author, never for stopping them.
static func meaning_near(colour: Color) -> String:
	if colour.s < MEANING_LEAST_SATURATION or colour.v < MEANING_LEAST_BRIGHTNESS:
		return ""
	var meanings: Dictionary = {
		"danger": UITheme.DANGER,
		"warning": UITheme.STATUS_WARNING,
		"success": UITheme.SUCCESS,
	}
	for meaning: String in meanings:
		var apart: float = absf(colour.h - (meanings[meaning] as Color).h)
		if minf(apart, 1.0 - apart) <= MEANING_HUE_WINDOW:
			return meaning
	return ""


static func _colours(
	surface_html: String,
	surface_deep_html: String,
	edge_html: String,
	edge_light_html: String,
	accent_html: String,
	glow_html: String
) -> Dictionary:
	return {
		"surface": Color.html(surface_html),
		"surface_deep": Color.html(surface_deep_html),
		"surface_card": Color.html(surface_deep_html),
		"edge": Color.html(edge_html),
		"edge_light": Color.html(edge_light_html),
		"accent": Color.html(accent_html),
		"second": Color.html(edge_light_html),
		"glow": Color.html(glow_html),
		"edge_follows_accent": false,
	}
