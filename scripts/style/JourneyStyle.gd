class_name JourneyStyle
extends RefCounted

# How a journey looks and sounds: seven independent parts (PARTS: palette, material, panel frame, particles, sound
# set, transition and button feel).
# A journey picks one style, and a place may have a look of its own. A preset names all seven
# parts; CUSTOM lets the author pick each, and its palette may be four colours of the author's own.
# MINIGAMES_DESIGN.md → "Journey style".
#
# A stored style is {} or {preset} or {preset: "custom", palette, material, frame, particles, sounds}, with
# `colours` {surface, edge, accent, glow} as well when the palette is the author's own. Any of them may also carry
# the author's own files: `font` (a typeface for headings), `picture` {path, fit, strength} (behind every panel)
# and `own_sounds` {slot: path} (recordings in place of the app's sounds):
#   on a journey ("Style"), {} means the app's own style, which is how everything looked before styles;
#   on a place ("Style"), {} means the journey's style; a place's style is a look only, and carries no files.
# A mini-game has no style of its own: it takes the style of the place its node is in, or the journey's.
#
# Any stored style may also carry `layout`: whether the shop and the end screen are a whole page or a framed
# panel in the middle of the screen (LAYOUTS). It is not one of the seven parts, because a preset does not fix
# it: each preset only says which it starts with (PRESET_LAYOUTS). A style stored before layouts has none, and
# keeps the framed panel it was made with.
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
const PRESET_NOIR: String = "noir"
const PRESET_VAPORWAVE: String = "vaporwave"
const PRESET_TAVERN: String = "tavern"
const PRESET_CONSOLE: String = "console"
const PRESET_PASTEL: String = "pastel"
const PRESET_ROYAL: String = "royal"
const PRESET_OCEAN: String = "ocean"
const PRESET_WINTER: String = "winter"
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
	PRESET_NOIR,
	PRESET_VAPORWAVE,
	PRESET_TAVERN,
	PRESET_CONSOLE,
	PRESET_PASTEL,
	PRESET_ROYAL,
	PRESET_OCEAN,
	PRESET_WINTER,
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
	PRESET_NOIR: "Noir",
	PRESET_VAPORWAVE: "Vaporwave",
	PRESET_TAVERN: "Tavern",
	PRESET_CONSOLE: "Sci-fi console",
	PRESET_PASTEL: "Pastel",
	PRESET_ROYAL: "Royal",
	PRESET_OCEAN: "Ocean",
	PRESET_WINTER: "Winter",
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
const PART_TRANSITION: String = "transition"
const PART_BUTTONS: String = "buttons"
const PARTS: Array[String] = [
	PART_PALETTE,
	PART_MATERIAL,
	PART_FRAME,
	PART_PARTICLES,
	PART_SOUNDS,
	PART_TRANSITION,
	PART_BUTTONS,
]

# How a button answers the pointer: what changes while the pointer is over it and while it is pressed
# (StylePanel.give_feel). Tint is the app's own, and what every style had before this was a part.
const BUTTONS_TINT: String = "tint"
const BUTTONS_GLOW: String = "glow"
const BUTTONS_LIFT: String = "lift"
const BUTTONS_UNDERLINE: String = "underline"
const BUTTONS_INVERT: String = "invert"
const BUTTONS_HEAVY: String = "heavy"
const BUTTONS_GHOST: String = "ghost"
const BUTTONS_GROW: String = "grow"
const BUTTONS_TAB: String = "tab"
const BUTTONS_SOFTEN: String = "soften"
const BUTTON_FEELS: Array[String] = [
	BUTTONS_TINT,
	BUTTONS_GLOW,
	BUTTONS_LIFT,
	BUTTONS_UNDERLINE,
	BUTTONS_INVERT,
	BUTTONS_HEAVY,
	BUTTONS_GHOST,
	BUTTONS_GROW,
	BUTTONS_TAB,
	BUTTONS_SOFTEN,
]
const BUTTON_FEEL_NAMES: Dictionary = {
	BUTTONS_TINT: "Tint",
	BUTTONS_GLOW: "Glow",
	BUTTONS_LIFT: "Lift",
	BUTTONS_UNDERLINE: "Underline",
	BUTTONS_INVERT: "Invert",
	BUTTONS_HEAVY: "Heavy edge",
	BUTTONS_GHOST: "Ghost",
	BUTTONS_GROW: "Grow",
	BUTTONS_TAB: "Tab",
	BUTTONS_SOFTEN: "Soften",
}

# How the cover between two nodes closes and opens (TransitionStyle). A fade is the app's own.
const TRANSITION_FADE: String = "fade"
const TRANSITION_WIPE: String = "wipe"
const TRANSITION_IRIS: String = "iris"
const TRANSITION_DISSOLVE: String = "dissolve"
const TRANSITION_WIPE_RIGHT: String = "wipe_right"
const TRANSITION_WIPE_DOWN: String = "wipe_down"
const TRANSITION_WIPE_UP: String = "wipe_up"
const TRANSITION_WIPE_DIAGONAL: String = "wipe_diagonal"
const TRANSITION_CURTAIN: String = "curtain"
const TRANSITION_BARN_DOOR: String = "barn_door"
const TRANSITION_BLINDS: String = "blinds"
const TRANSITION_BLINDS_UPRIGHT: String = "blinds_upright"
const TRANSITION_CLOCK: String = "clock"
const TRANSITION_PAGE_TURN: String = "page_turn"
const TRANSITION_IRIS_DIAMOND: String = "iris_diamond"
const TRANSITION_IRIS_STAR: String = "iris_star"
const TRANSITION_IRIS_HEART: String = "iris_heart"
const TRANSITION_CHECKERBOARD: String = "checkerboard"
const TRANSITION_INK: String = "ink"
const TRANSITION_DRIP: String = "drip"
const TRANSITION_SCANLINES: String = "scanlines"
const TRANSITION_GLITCH: String = "glitch"
const TRANSITION_SHATTER: String = "shatter"
const TRANSITION_BURN: String = "burn"
# In the order the picker lists them: the fade, then the kinds that cross the screen, the ones that close on its
# centre, and the ones that break it up.
const TRANSITIONS: Array[String] = [
	TRANSITION_FADE,
	TRANSITION_WIPE,
	TRANSITION_WIPE_RIGHT,
	TRANSITION_WIPE_DOWN,
	TRANSITION_WIPE_UP,
	TRANSITION_WIPE_DIAGONAL,
	TRANSITION_CURTAIN,
	TRANSITION_BARN_DOOR,
	TRANSITION_BLINDS,
	TRANSITION_BLINDS_UPRIGHT,
	TRANSITION_CLOCK,
	TRANSITION_PAGE_TURN,
	TRANSITION_IRIS,
	TRANSITION_IRIS_DIAMOND,
	TRANSITION_IRIS_STAR,
	TRANSITION_IRIS_HEART,
	TRANSITION_DISSOLVE,
	TRANSITION_CHECKERBOARD,
	TRANSITION_INK,
	TRANSITION_DRIP,
	TRANSITION_SCANLINES,
	TRANSITION_GLITCH,
	TRANSITION_SHATTER,
	TRANSITION_BURN,
]
const TRANSITION_NAMES: Dictionary = {
	TRANSITION_FADE: "Fade",
	TRANSITION_WIPE: "Wipe from the left",
	TRANSITION_WIPE_RIGHT: "Wipe from the right",
	TRANSITION_WIPE_DOWN: "Wipe down",
	TRANSITION_WIPE_UP: "Wipe up",
	TRANSITION_WIPE_DIAGONAL: "Diagonal wipe",
	TRANSITION_CURTAIN: "Curtain",
	TRANSITION_BARN_DOOR: "Barn door",
	TRANSITION_BLINDS: "Blinds",
	TRANSITION_BLINDS_UPRIGHT: "Upright blinds",
	TRANSITION_CLOCK: "Clock sweep",
	TRANSITION_PAGE_TURN: "Page turn",
	TRANSITION_IRIS: "Iris",
	TRANSITION_IRIS_DIAMOND: "Diamond iris",
	TRANSITION_IRIS_STAR: "Star iris",
	TRANSITION_IRIS_HEART: "Heart iris",
	TRANSITION_DISSOLVE: "Dissolve",
	TRANSITION_CHECKERBOARD: "Checkerboard",
	TRANSITION_INK: "Ink bleed",
	TRANSITION_DRIP: "Drip",
	TRANSITION_SCANLINES: "Scanlines",
	TRANSITION_GLITCH: "Glitch blocks",
	TRANSITION_SHATTER: "Shatter",
	TRANSITION_BURN: "Burn",
}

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
	PRESET_NOIR,
	PRESET_VAPORWAVE,
	PRESET_TAVERN,
	PRESET_CONSOLE,
	PRESET_PASTEL,
	PRESET_ROYAL,
	PRESET_OCEAN,
	PRESET_WINTER,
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
	PRESET_NOIR: "Noir",
	PRESET_VAPORWAVE: "Vaporwave",
	PRESET_TAVERN: "Tavern",
	PRESET_CONSOLE: "Sci-fi console",
	PRESET_PASTEL: "Pastel",
	PRESET_ROYAL: "Royal",
	PRESET_OCEAN: "Ocean",
	PRESET_WINTER: "Winter",
	PALETTE_OWN: "Your own colours",
}

# How the shop and the end screen are laid out. The app's own look is always a whole page.
const LAYOUT_KEY: String = "layout"
const LAYOUT_PAGE: String = "page"
const LAYOUT_FRAMED: String = "framed"
const LAYOUTS: Array[String] = [LAYOUT_PAGE, LAYOUT_FRAMED]
const LAYOUT_NAMES: Dictionary = {
	LAYOUT_PAGE: "Whole page",
	LAYOUT_FRAMED: "Framed panel",
}
# What a style stored before layouts has: the panel every styled screen had then.
const LAYOUT_BEFORE_LAYOUTS: String = LAYOUT_FRAMED
# The layout each preset starts with: a framed panel where the frame and the material are most of the look, a
# whole page where the look is light and colour. My pick, awaiting the owner's (2026-12-24).
const PRESET_LAYOUTS: Dictionary = {
	PRESET_APP: LAYOUT_PAGE,
	PRESET_STONE: LAYOUT_FRAMED,
	PRESET_BRASS: LAYOUT_FRAMED,
	PRESET_NEON: LAYOUT_PAGE,
	PRESET_PAPER: LAYOUT_PAGE,
	PRESET_GLASS: LAYOUT_PAGE,
	PRESET_GOTHIC: LAYOUT_FRAMED,
	PRESET_HORROR: LAYOUT_FRAMED,
	PRESET_GIRLY: LAYOUT_PAGE,
	PRESET_CYBERPUNK: LAYOUT_PAGE,
	PRESET_NOIR: LAYOUT_FRAMED,
	PRESET_VAPORWAVE: LAYOUT_PAGE,
	PRESET_TAVERN: LAYOUT_FRAMED,
	PRESET_CONSOLE: LAYOUT_PAGE,
	PRESET_PASTEL: LAYOUT_PAGE,
	PRESET_ROYAL: LAYOUT_FRAMED,
	PRESET_OCEAN: LAYOUT_PAGE,
	PRESET_WINTER: LAYOUT_PAGE,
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

# The author's own files a style may carry. They are files like a mini-game's pictures: the save, the loader,
# the package export and the pre-save check all carry them (file_paths, with_file_paths).
const FONT_KEY: String = "font"
# Whether the typeface is also used for story text: true, or not stored at all. It means nothing without a typeface.
const FONT_STORY_KEY: String = "font_story"
const FONT_EXTENSIONS: Array[String] = ["ttf", "otf"]

const PICTURE_KEY: String = "picture"
const PICTURE_FIT_TILE: String = "tile"
const PICTURE_FIT_STRETCH: String = "stretch"
const PICTURE_FITS: Array[String] = [PICTURE_FIT_STRETCH, PICTURE_FIT_TILE]
const PICTURE_FIT_NAMES: Dictionary = {
	PICTURE_FIT_STRETCH: "Stretched to fill",
	PICTURE_FIT_TILE: "Tiled",
}
# How much of the picture shows through the surface colour, 0-1. Low by default, so words stay readable.
const DEFAULT_PICTURE_STRENGTH: float = 0.25

# Named "own_sounds" because "sounds" is already the part that picks a voice for the app's built-in sounds.
const OWN_SOUNDS_KEY: String = "own_sounds"
const SOUND_CLICK: String = "click"
const SOUND_HOVER: String = "hover"
const SOUND_STORY_LINE: String = "story_line"
const SOUND_CONFIRM: String = "confirm"
const SOUND_BACK: String = "back"
const SOUND_WIN: String = "win"
const SOUND_LOSE: String = "lose"
const SOUND_TICK: String = "tick"
const SOUND_TRANSITION: String = "transition"
const SOUND_SLOTS: Array[String] = [
	SOUND_CLICK,
	SOUND_HOVER,
	SOUND_STORY_LINE,
	SOUND_CONFIRM,
	SOUND_BACK,
	SOUND_WIN,
	SOUND_LOSE,
	SOUND_TICK,
	SOUND_TRANSITION,
]
const SOUND_SLOT_NAMES: Dictionary = {
	SOUND_CLICK: "CLICK",
	SOUND_HOVER: "HOVER",
	SOUND_STORY_LINE: "STORY LINE",
	SOUND_CONFIRM: "CONFIRM",
	SOUND_BACK: "BACK",
	SOUND_WIN: "WIN",
	SOUND_LOSE: "LOSE",
	SOUND_TICK: "TICK",
	SOUND_TRANSITION: "TRANSITION",
}
const SOUND_EXTENSIONS: Array[String] = ["wav", "ogg", "mp3"]
const LONGEST_OWN_SOUND_SECS: float = 5.0
# How loud each own sound plays, as a percentage of how it was recorded: {slot: percent}. Stored only for a slot
# that has a recording and a level other than as recorded, so a style whose author never touched it saves as
# it always did.
const OWN_SOUND_LEVELS_KEY: String = "own_sound_levels"
const DEFAULT_OWN_SOUND_LEVEL: int = 100
const LOUDEST_OWN_SOUND_LEVEL: int = 200
# What a level of nothing is played at: far enough down to be silent.
const SILENT_OWN_SOUND_DB: float = -80.0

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
const MATERIAL_BRUSHED: String = "brushed"
const MATERIAL_HATCHED: String = "hatched"
const MATERIAL_HALFTONE: String = "halftone"
const MATERIAL_OUTLINE: String = "outline"
const MATERIAL_BANDED: String = "banded"
const MATERIAL_FROSTED: String = "frosted"
const MATERIALS: Array[String] = [
	MATERIAL_FLAT,
	MATERIAL_ROUGH,
	MATERIAL_BEVELLED,
	MATERIAL_GLOWING,
	MATERIAL_DRAWN,
	MATERIAL_GLOSSY,
	MATERIAL_BRUSHED,
	MATERIAL_HATCHED,
	MATERIAL_HALFTONE,
	MATERIAL_OUTLINE,
	MATERIAL_BANDED,
	MATERIAL_FROSTED,
]

const FRAME_PLAIN: String = "plain"
const FRAME_NOTCHED: String = "notched"
const FRAME_DOUBLE: String = "double"
const FRAME_BRACKETS: String = "brackets"
const FRAME_THIN: String = "thin"
const FRAME_ORNATE: String = "ornate"
const FRAME_ROUNDED: String = "rounded"
const FRAME_BEVELLED: String = "bevelled"
const FRAME_STITCHED: String = "stitched"
const FRAME_RIVETED: String = "riveted"
const FRAME_CHAMFERED: String = "chamfered"
const FRAME_BANNER: String = "banner"
const FRAME_PILL: String = "pill"
const FRAMES: Array[String] = [
	FRAME_PLAIN,
	FRAME_NOTCHED,
	FRAME_DOUBLE,
	FRAME_BRACKETS,
	FRAME_THIN,
	FRAME_ORNATE,
	FRAME_ROUNDED,
	FRAME_BEVELLED,
	FRAME_STITCHED,
	FRAME_RIVETED,
	FRAME_CHAMFERED,
	FRAME_BANNER,
	FRAME_PILL,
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
const PARTICLES_SNOW: String = "snow"
const PARTICLES_RAIN: String = "rain"
const PARTICLES_CONFETTI: String = "confetti"
const PARTICLES_STARS: String = "stars"
const PARTICLES_SMOKE: String = "smoke"
const PARTICLES_FEATHERS: String = "feathers"
const PARTICLES_FIREFLIES: String = "fireflies"
const PARTICLES_LIGHTNING: String = "lightning"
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
	PARTICLES_SNOW,
	PARTICLES_RAIN,
	PARTICLES_CONFETTI,
	PARTICLES_STARS,
	PARTICLES_SMOKE,
	PARTICLES_FEATHERS,
	PARTICLES_FIREFLIES,
	PARTICLES_LIGHTNING,
]

const SOUNDS_APP: String = "app"
const SOUNDS_LOW: String = "low"
const SOUNDS_BRIGHT: String = "bright"
const SOUNDS_SQUARE: String = "square"
const SOUNDS_SOFT: String = "soft"
const SOUNDS_HIGH: String = "high"
const SOUNDS_MUSIC_BOX: String = "music_box"
const SOUNDS_BELLS: String = "bells"
const SOUNDS_ARCADE: String = "arcade"
const SOUNDS_WOODEN: String = "wooden"
const SOUNDS_ORGAN: String = "organ"
const SOUNDS_PLUCK: String = "pluck"
const SOUND_SETS: Array[String] = [
	SOUNDS_APP,
	SOUNDS_LOW,
	SOUNDS_BRIGHT,
	SOUNDS_SQUARE,
	SOUNDS_SOFT,
	SOUNDS_HIGH,
	SOUNDS_MUSIC_BOX,
	SOUNDS_BELLS,
	SOUNDS_ARCADE,
	SOUNDS_WOODEN,
	SOUNDS_ORGAN,
	SOUNDS_PLUCK,
]

# What each part may be.
const PART_CHOICES: Dictionary = {
	PART_PALETTE: PALETTES,
	PART_MATERIAL: MATERIALS,
	PART_FRAME: FRAMES,
	PART_PARTICLES: PARTICLE_KINDS,
	PART_SOUNDS: SOUND_SETS,
	PART_TRANSITION: TRANSITIONS,
	PART_BUTTONS: BUTTON_FEELS,
}

# What each choice is called in the builder.
const MATERIAL_NAMES: Dictionary = {
	MATERIAL_FLAT: "Flat",
	MATERIAL_ROUGH: "Rough",
	MATERIAL_BEVELLED: "Bevelled",
	MATERIAL_GLOWING: "Glowing",
	MATERIAL_DRAWN: "Drawn",
	MATERIAL_GLOSSY: "Glossy",
	MATERIAL_BRUSHED: "Brushed",
	MATERIAL_HATCHED: "Hatched",
	MATERIAL_HALFTONE: "Halftone",
	MATERIAL_OUTLINE: "Outline",
	MATERIAL_BANDED: "Banded",
	MATERIAL_FROSTED: "Frosted",
}
const FRAME_NAMES: Dictionary = {
	FRAME_PLAIN: "Plain",
	FRAME_NOTCHED: "Notched",
	FRAME_DOUBLE: "Double line",
	FRAME_BRACKETS: "Corner brackets",
	FRAME_THIN: "Thin",
	FRAME_ORNATE: "Ornate",
	FRAME_ROUNDED: "Rounded",
	FRAME_BEVELLED: "Bevelled",
	FRAME_STITCHED: "Stitched",
	FRAME_RIVETED: "Riveted",
	FRAME_CHAMFERED: "Chamfered",
	FRAME_BANNER: "Banner",
	FRAME_PILL: "Pill",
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
	PARTICLES_SNOW: "Snow",
	PARTICLES_RAIN: "Rain",
	PARTICLES_CONFETTI: "Confetti",
	PARTICLES_STARS: "Stars",
	PARTICLES_SMOKE: "Smoke",
	PARTICLES_FEATHERS: "Feathers",
	PARTICLES_FIREFLIES: "Fireflies",
	PARTICLES_LIGHTNING: "Lightning",
}
const SOUND_SET_NAMES: Dictionary = {
	SOUNDS_APP: "The app's own",
	SOUNDS_LOW: "Low",
	SOUNDS_BRIGHT: "Bright",
	SOUNDS_SQUARE: "Square",
	SOUNDS_SOFT: "Soft",
	SOUNDS_HIGH: "High",
	SOUNDS_MUSIC_BOX: "Music box",
	SOUNDS_BELLS: "Bells",
	SOUNDS_ARCADE: "Arcade",
	SOUNDS_WOODEN: "Wooden",
	SOUNDS_ORGAN: "Organ",
	SOUNDS_PLUCK: "Pluck",
}
const PART_CHOICE_NAMES: Dictionary = {
	PART_PALETTE: PALETTE_NAMES,
	PART_MATERIAL: MATERIAL_NAMES,
	PART_FRAME: FRAME_NAMES,
	PART_PARTICLES: PARTICLE_NAMES,
	PART_SOUNDS: SOUND_SET_NAMES,
	PART_TRANSITION: TRANSITION_NAMES,
	PART_BUTTONS: BUTTON_FEEL_NAMES,
}

# The six parts each preset is made of. The app's own is how games looked before styles. Each preset's
# transition is the owner's pick (2026-11-16; moved to the kinds added on 2026-11-17, again the owner's pick).
const PRESET_PARTS: Dictionary = {
	PRESET_APP:
	{
		PART_PALETTE: PRESET_APP,
		PART_MATERIAL: MATERIAL_FLAT,
		PART_FRAME: FRAME_PLAIN,
		PART_PARTICLES: PARTICLES_SPARKS,
		PART_SOUNDS: SOUNDS_APP,
		PART_TRANSITION: TRANSITION_FADE,
		PART_BUTTONS: BUTTONS_TINT,
	},
	PRESET_STONE:
	{
		PART_PALETTE: PRESET_STONE,
		PART_MATERIAL: MATERIAL_ROUGH,
		PART_FRAME: FRAME_NOTCHED,
		PART_PARTICLES: PARTICLES_SHARDS,
		PART_SOUNDS: SOUNDS_LOW,
		PART_TRANSITION: TRANSITION_FADE,
		PART_BUTTONS: BUTTONS_LIFT,
	},
	PRESET_BRASS:
	{
		PART_PALETTE: PRESET_BRASS,
		PART_MATERIAL: MATERIAL_BEVELLED,
		PART_FRAME: FRAME_DOUBLE,
		PART_PARTICLES: PARTICLES_SPARKS,
		PART_SOUNDS: SOUNDS_BRIGHT,
		PART_TRANSITION: TRANSITION_CLOCK,
		PART_BUTTONS: BUTTONS_LIFT,
	},
	PRESET_NEON:
	{
		PART_PALETTE: PRESET_NEON,
		PART_MATERIAL: MATERIAL_GLOWING,
		PART_FRAME: FRAME_BRACKETS,
		PART_PARTICLES: PARTICLES_MOTES,
		PART_SOUNDS: SOUNDS_SQUARE,
		PART_TRANSITION: TRANSITION_SCANLINES,
		PART_BUTTONS: BUTTONS_GLOW,
	},
	PRESET_PAPER:
	{
		PART_PALETTE: PRESET_PAPER,
		PART_MATERIAL: MATERIAL_DRAWN,
		PART_FRAME: FRAME_PLAIN,
		PART_PARTICLES: PARTICLES_PETALS,
		PART_SOUNDS: SOUNDS_SOFT,
		PART_TRANSITION: TRANSITION_PAGE_TURN,
		PART_BUTTONS: BUTTONS_UNDERLINE,
	},
	PRESET_GLASS:
	{
		PART_PALETTE: PRESET_GLASS,
		PART_MATERIAL: MATERIAL_GLOSSY,
		PART_FRAME: FRAME_THIN,
		PART_PARTICLES: PARTICLES_BUBBLES,
		PART_SOUNDS: SOUNDS_HIGH,
		PART_TRANSITION: TRANSITION_SHATTER,
		PART_BUTTONS: BUTTONS_GLOW,
	},
	PRESET_GOTHIC:
	{
		PART_PALETTE: PRESET_GOTHIC,
		PART_MATERIAL: MATERIAL_BEVELLED,
		PART_FRAME: FRAME_ORNATE,
		PART_PARTICLES: PARTICLES_ASH,
		PART_SOUNDS: SOUNDS_ORGAN,
		PART_TRANSITION: TRANSITION_BURN,
		PART_BUTTONS: BUTTONS_UNDERLINE,
	},
	PRESET_HORROR:
	{
		PART_PALETTE: PRESET_HORROR,
		PART_MATERIAL: MATERIAL_ROUGH,
		PART_FRAME: FRAME_NOTCHED,
		PART_PARTICLES: PARTICLES_DRIPS,
		PART_SOUNDS: SOUNDS_LOW,
		PART_TRANSITION: TRANSITION_DRIP,
		PART_BUTTONS: BUTTONS_INVERT,
	},
	PRESET_GIRLY:
	{
		PART_PALETTE: PRESET_GIRLY,
		PART_MATERIAL: MATERIAL_GLOSSY,
		PART_FRAME: FRAME_ROUNDED,
		PART_PARTICLES: PARTICLES_HEARTS,
		PART_SOUNDS: SOUNDS_MUSIC_BOX,
		PART_TRANSITION: TRANSITION_IRIS_HEART,
		PART_BUTTONS: BUTTONS_LIFT,
	},
	PRESET_CYBERPUNK:
	{
		PART_PALETTE: PRESET_CYBERPUNK,
		PART_MATERIAL: MATERIAL_GLOWING,
		PART_FRAME: FRAME_BRACKETS,
		PART_PARTICLES: PARTICLES_GLITCH,
		PART_SOUNDS: SOUNDS_ARCADE,
		PART_TRANSITION: TRANSITION_GLITCH,
		PART_BUTTONS: BUTTONS_INVERT,
	},
	# The eight presets added on 2026-11-17. The owner chose which presets; what each is made of is my pick, so
	# that between them they show every material, frame and kind of particle added that day.
	PRESET_NOIR:
	{
		PART_PALETTE: PRESET_NOIR,
		PART_MATERIAL: MATERIAL_HATCHED,
		PART_FRAME: FRAME_BANNER,
		PART_PARTICLES: PARTICLES_SMOKE,
		PART_SOUNDS: SOUNDS_PLUCK,
		PART_TRANSITION: TRANSITION_BLINDS,
		PART_BUTTONS: BUTTONS_INVERT,
	},
	PRESET_VAPORWAVE:
	{
		PART_PALETTE: PRESET_VAPORWAVE,
		PART_MATERIAL: MATERIAL_HALFTONE,
		PART_FRAME: FRAME_CHAMFERED,
		PART_PARTICLES: PARTICLES_STARS,
		PART_SOUNDS: SOUNDS_ARCADE,
		PART_TRANSITION: TRANSITION_WIPE_DIAGONAL,
		PART_BUTTONS: BUTTONS_GLOW,
	},
	PRESET_TAVERN:
	{
		PART_PALETTE: PRESET_TAVERN,
		PART_MATERIAL: MATERIAL_BRUSHED,
		PART_FRAME: FRAME_STITCHED,
		PART_PARTICLES: PARTICLES_FIREFLIES,
		PART_SOUNDS: SOUNDS_WOODEN,
		PART_TRANSITION: TRANSITION_BARN_DOOR,
		PART_BUTTONS: BUTTONS_LIFT,
	},
	PRESET_CONSOLE:
	{
		PART_PALETTE: PRESET_CONSOLE,
		PART_MATERIAL: MATERIAL_OUTLINE,
		PART_FRAME: FRAME_RIVETED,
		PART_PARTICLES: PARTICLES_LIGHTNING,
		PART_SOUNDS: SOUNDS_SQUARE,
		PART_TRANSITION: TRANSITION_BLINDS_UPRIGHT,
		PART_BUTTONS: BUTTONS_UNDERLINE,
	},
	PRESET_PASTEL:
	{
		PART_PALETTE: PRESET_PASTEL,
		PART_MATERIAL: MATERIAL_FROSTED,
		PART_FRAME: FRAME_PILL,
		PART_PARTICLES: PARTICLES_CONFETTI,
		PART_SOUNDS: SOUNDS_MUSIC_BOX,
		PART_TRANSITION: TRANSITION_IRIS_DIAMOND,
		PART_BUTTONS: BUTTONS_LIFT,
	},
	PRESET_ROYAL:
	{
		PART_PALETTE: PRESET_ROYAL,
		PART_MATERIAL: MATERIAL_BEVELLED,
		PART_FRAME: FRAME_BEVELLED,
		PART_PARTICLES: PARTICLES_FEATHERS,
		PART_SOUNDS: SOUNDS_BELLS,
		PART_TRANSITION: TRANSITION_CURTAIN,
		PART_BUTTONS: BUTTONS_GLOW,
	},
	PRESET_OCEAN:
	{
		PART_PALETTE: PRESET_OCEAN,
		PART_MATERIAL: MATERIAL_BANDED,
		PART_FRAME: FRAME_ROUNDED,
		PART_PARTICLES: PARTICLES_RAIN,
		PART_SOUNDS: SOUNDS_SOFT,
		PART_TRANSITION: TRANSITION_WIPE_UP,
		PART_BUTTONS: BUTTONS_GLOW,
	},
	PRESET_WINTER:
	{
		PART_PALETTE: PRESET_WINTER,
		PART_MATERIAL: MATERIAL_FROSTED,
		PART_FRAME: FRAME_THIN,
		PART_PARTICLES: PARTICLES_SNOW,
		PART_SOUNDS: SOUNDS_BELLS,
		PART_TRANSITION: TRANSITION_DISSOLVE,
		PART_BUTTONS: BUTTONS_UNDERLINE,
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
var transition: String = TRANSITION_FADE
var buttons: String = BUTTONS_TINT
var layout: String = LAYOUT_PAGE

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

# Whether this is the app's own look: a journey with no style, one that picked the app's own outright, or any
# journey for a player with journey styles off. A screen always draws through its style's rules (ForkStyle,
# HudStyle and the rest), and those give the app's own look exactly what it has always had.
var is_apps_own: bool = true

# The author's own files, each "" or empty when the style has none (StyleFiles loads them).
var font_path: String = ""  # a typeface for headings
var story_font_path: String = ""  # the same typeface, where its author also chose it for story text
var picture_path: String = ""  # a picture behind every panel
var picture_fit: String = PICTURE_FIT_STRETCH
var picture_strength: float = DEFAULT_PICTURE_STRENGTH
var own_sound_paths: Dictionary = {}  # slot -> path
var own_sound_levels: Dictionary = {}  # slot -> percent, for the slots whose level isn't as recorded


# A stored style made safe to use: {} when `raw` names no style, otherwise its preset, plus all seven parts for a
# custom one, and its four colours when its palette is the author's own. An unknown preset is no style, and a
# custom style's unknown part falls back to the app's own.
static func normalize(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var preset: String = str((raw as Dictionary).get("preset", ""))
	if preset in PRESETS:
		return with_files_of(
			_with_layout_of({"preset": preset}, raw as Dictionary), raw as Dictionary
		)
	if preset != PRESET_CUSTOM:
		return {}
	var style: Dictionary = {"preset": PRESET_CUSTOM}
	for part: String in PARTS:
		var choice: String = str((raw as Dictionary).get(part, ""))
		style[part] = choice if choice in PART_CHOICES[part] else PRESET_PARTS[PRESET_APP][part]
	if style[PART_PALETTE] == PALETTE_OWN:
		style[COLOURS_KEY] = normalize_own_colours((raw as Dictionary).get(COLOURS_KEY, {}))
	return with_files_of(_with_layout_of(style, raw as Dictionary), raw as Dictionary)


# ── The layout ───────────────────────────────────────────────────────────────


# `style` carrying the layout `source` names. One that names none carries none, so a style stored before layouts
# stays exactly as it was stored.
static func _with_layout_of(style: Dictionary, source: Dictionary) -> Dictionary:
	var named: String = str(source.get(LAYOUT_KEY, ""))
	if named in LAYOUTS:
		style[LAYOUT_KEY] = named
	return style


# The stored `style` with `layout` as its layout. A style that brings no look has none to carry.
static func with_layout(style: Dictionary, new_layout: String) -> Dictionary:
	var normal: Dictionary = normalize(style)
	if not is_a_look(normal) or not new_layout in LAYOUTS:
		normal.erase(LAYOUT_KEY)
		return normal
	normal[LAYOUT_KEY] = new_layout
	return normal


# How the stored `style` lays out the shop and the end screen: a whole page without a look, what it names with
# one, and the framed panel where it was stored before layouts.
static func layout_of(style: Variant) -> String:
	var normal: Dictionary = normalize(style)
	if not is_a_look(normal):
		return LAYOUT_PAGE
	return str(normal.get(LAYOUT_KEY, LAYOUT_BEFORE_LAYOUTS))


# The layout `preset` starts with; "" for a custom style, which starts with whatever was showing.
static func preset_layout(preset: String) -> String:
	return str(PRESET_LAYOUTS.get(preset, ""))


# Whether a screen that has both layouts is a whole page in this style.
func fills_the_page() -> bool:
	return is_apps_own or layout == LAYOUT_PAGE


# ── The author's own files ───────────────────────────────────────────────────


# `style` carrying the files `source` carries, made safe to use, and none of its own. A file that isn't named is
# simply not there: only what is set is kept, so a style with no files stores exactly what it always did.
static func with_files_of(style: Dictionary, source: Dictionary) -> Dictionary:
	var out: Dictionary = style.duplicate()
	for key: String in [
		FONT_KEY, FONT_STORY_KEY, PICTURE_KEY, OWN_SOUNDS_KEY, OWN_SOUND_LEVELS_KEY
	]:
		out.erase(key)
	var font: String = str(source.get(FONT_KEY, "")).strip_edges()
	if font != "":
		out[FONT_KEY] = font
		# Only a plain yes counts: anything else stored there is a no.
		var for_story: Variant = source.get(FONT_STORY_KEY, false)
		if for_story is bool and for_story:
			out[FONT_STORY_KEY] = true
	var picture: Dictionary = normalize_picture(source.get(PICTURE_KEY, {}))
	if not picture.is_empty():
		out[PICTURE_KEY] = picture
	var own_sounds: Dictionary = normalize_own_sounds(source.get(OWN_SOUNDS_KEY, {}))
	if not own_sounds.is_empty():
		out[OWN_SOUNDS_KEY] = own_sounds
	var levels: Dictionary = normalize_own_sound_levels(
		source.get(OWN_SOUND_LEVELS_KEY, {}), own_sounds
	)
	if not levels.is_empty():
		out[OWN_SOUND_LEVELS_KEY] = levels
	return out


# A stored panel picture made safe to use: {} without a path, else {path, fit, strength}.
static func normalize_picture(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var path: String = str((raw as Dictionary).get("path", "")).strip_edges()
	if path == "":
		return {}
	var fit: String = str((raw as Dictionary).get("fit", ""))
	return {
		"path": path,
		"fit": fit if fit in PICTURE_FITS else PICTURE_FIT_STRETCH,
		"strength":
		clampf(float((raw as Dictionary).get("strength", DEFAULT_PICTURE_STRENGTH)), 0.0, 1.0),
	}


# Stored own sounds made safe to use: {slot: path} for the slots there are, each with a path.
static func normalize_own_sounds(raw: Variant) -> Dictionary:
	var sounds: Dictionary = {}
	if not raw is Dictionary:
		return sounds
	for slot: String in SOUND_SLOTS:
		var path: String = str((raw as Dictionary).get(slot, "")).strip_edges()
		if path != "":
			sounds[slot] = path
	return sounds


# Stored levels made safe to use: {slot: percent}, for the slots of `own_sounds` whose level is a number other
# than as recorded, held between silent and the loudest allowed. A level for a slot with no recording is dropped.
static func normalize_own_sound_levels(raw: Variant, own_sounds: Dictionary) -> Dictionary:
	var levels: Dictionary = {}
	if not raw is Dictionary:
		return levels
	for slot: String in own_sounds:
		var stored: Variant = (raw as Dictionary).get(slot)
		if not (stored is int or stored is float):
			continue
		var level: int = clampi(roundi(float(stored)), 0, LOUDEST_OWN_SOUND_LEVEL)
		if level != DEFAULT_OWN_SOUND_LEVEL:
			levels[slot] = level
	return levels


# How many decibels above or below its recording a sound at `level` percent is played.
static func own_sound_level_db(level: int) -> float:
	if level <= 0:
		return SILENT_OWN_SOUND_DB
	return linear_to_db(float(level) / float(DEFAULT_OWN_SOUND_LEVEL))


# Every file a stored style names: its typeface, its panel picture and its own sounds.
static func file_paths(style: Dictionary) -> Array[String]:
	var normal: Dictionary = normalize(style)
	var paths: Array[String] = []
	if normal.has(FONT_KEY):
		paths.append(str(normal[FONT_KEY]))
	if normal.has(PICTURE_KEY):
		paths.append(str(normal[PICTURE_KEY]["path"]))
	for slot: String in normal.get(OWN_SOUNDS_KEY, {}):
		paths.append(str(normal[OWN_SOUNDS_KEY][slot]))
	return paths


# `style` with each file's path replaced by what `new_path` gives for it: how a save makes them journey-relative
# and a load makes them absolute again. A file `new_path` gives "" for is dropped.
static func with_file_paths(style: Dictionary, new_path: Callable) -> Dictionary:
	var normal: Dictionary = normalize(style)
	if normal.is_empty():
		return normal
	var moved: Dictionary = {}
	if normal.has(FONT_KEY):
		moved[FONT_KEY] = str(new_path.call(str(normal[FONT_KEY])))
		moved[FONT_STORY_KEY] = normal.has(FONT_STORY_KEY)
	if normal.has(PICTURE_KEY):
		var picture: Dictionary = (normal[PICTURE_KEY] as Dictionary).duplicate()
		picture["path"] = str(new_path.call(str(picture["path"])))
		moved[PICTURE_KEY] = picture
	var own_sounds: Dictionary = {}
	for slot: String in normal.get(OWN_SOUNDS_KEY, {}):
		own_sounds[slot] = str(new_path.call(str(normal[OWN_SOUNDS_KEY][slot])))
	moved[OWN_SOUNDS_KEY] = own_sounds
	# A level stays with its slot; with_files_of drops the level of a recording that did not come along.
	moved[OWN_SOUND_LEVELS_KEY] = normal.get(OWN_SOUND_LEVELS_KEY, {})
	return with_files_of(normal, moved)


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


# The style kept in a journey's file: under "Style", or where builds before the journey style
# kept the mini-games' style.
static func stored_in(file_data: Dictionary) -> Dictionary:
	return normalize(file_data.get(JOURNEY_KEY, file_data.get(FORMER_JOURNEY_KEY, {})))


# What `choice` of `part` is called in the builder.
static func part_choice_name(part: String, choice: String) -> String:
	return str((PART_CHOICE_NAMES[part] as Dictionary).get(choice, choice))


# The seven parts a stored style comes to; the app's own for {}. With the author's own palette, their four colours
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


# `style` without any files: what a place may have. Its typeface, panel picture and sounds are the journey's.
static func look_only(style: Variant) -> Dictionary:
	var normal: Dictionary = normalize(style)
	return normal if normal.is_empty() else with_files_of(normal, {})


# The style `definition` draws and sounds with in a journey whose style is `journey_style`, for a player on
# `colour_mode`. The game's own accent colour, if it has one, replaces the palette's.
static func resolve(
	journey_style: Dictionary, definition: Dictionary, colour_mode: String
) -> JourneyStyle:
	var chosen: Dictionary = normalize(journey_style)
	var parts: Dictionary = parts_of(chosen)
	var style: JourneyStyle = JourneyStyle.new()
	style.is_apps_own = not is_a_look(chosen)
	style._take_files(chosen)
	style.palette = parts[PART_PALETTE]
	style.material = parts[PART_MATERIAL]
	style.frame = parts[PART_FRAME]
	style.particles = parts[PART_PARTICLES]
	style.sounds = parts[PART_SOUNDS]
	style.transition = parts[PART_TRANSITION]
	style.buttons = parts[PART_BUTTONS]
	style.layout = layout_of(chosen)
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
		# A picture behind the words is exactly what HIGH CONTRAST is there to take away.
		style.picture_path = ""
	return style


# Takes the author's own files from `chosen`, the stored style in effect.
func _take_files(chosen: Dictionary) -> void:
	font_path = str(chosen.get(FONT_KEY, ""))
	story_font_path = font_path if chosen.has(FONT_STORY_KEY) else ""
	var picture: Dictionary = chosen.get(PICTURE_KEY, {})
	if not picture.is_empty():
		picture_path = str(picture["path"])
		picture_fit = str(picture["fit"])
		picture_strength = float(picture["strength"])
	own_sound_paths = (chosen.get(OWN_SOUNDS_KEY, {}) as Dictionary).duplicate()
	own_sound_levels = (chosen.get(OWN_SOUND_LEVELS_KEY, {}) as Dictionary).duplicate()


# Whether the stored `style` gives a look other than the app's own. A place that picks the app's own over a
# styled journey counts as without one.
static func is_a_look(style: Variant) -> bool:
	var normal: Dictionary = normalize(style)
	return not normal.is_empty() and normal["preset"] != PRESET_APP


# The style a game has in a journey with no style of its own: how games looked before styles.
static func app_style(definition: Dictionary = {}) -> JourneyStyle:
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


# ── Colours on a screen of the journey ───────────────────────────────────────
# The app's own look has several quiet shades and several accents where a style has one of each. So a screen
# names the app's, and under a style gets the style's. These are the only places a screen's colour differs
# between the two.


# `apps_own` in the app's own look, `styled` under a style.
func apps_own_or(apps_own: Color, styled: Color) -> Color:
	return apps_own if is_apps_own else styled


# Quieter words: a hint, a line of detail.
func quiet_words(apps_own: Color) -> Color:
	return apps_own_or(apps_own, text_dim)


# Words in the accent.
func accent_words(apps_own: Color) -> Color:
	return apps_own if is_apps_own else text_colour(accent)


# Words in the lesser accent.
func second_words(apps_own: Color) -> Color:
	return apps_own if is_apps_own else text_colour(second)


# Words in a colour that means something (a gain, a cost, danger): the colour mode's, made readable on a style's
# surface.
func meaning_words(colour: Color) -> Color:
	return colour if is_apps_own else text_colour(colour)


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
		PRESET_NOIR:
			return _colours("#161616", "#0a0a0a", "#5c5c5c", "#a8a8a8", "#e8e8e8", "#ffffff")
		PRESET_VAPORWAVE:
			return _colours("#1a1033", "#0e0820", "#5a3fa0", "#9d7bea", "#ff71ce", "#01cdfe")
		PRESET_TAVERN:
			return _colours("#2a1c12", "#170f09", "#7a5230", "#b98a55", "#d9892b", "#ffd27a")
		PRESET_CONSOLE:
			return _colours("#08141a", "#030b0f", "#1f5566", "#4fa3b8", "#3dffa8", "#b6fff0")
		PRESET_PASTEL:
			# A light surface, like Paper and Girly, with its own ink.
			var pastel: Dictionary = _colours(
				"#f3effa", "#e2daf2", "#b6a6d9", "#8a76b8", "#7a5cc7", "#ff9ec4"
			)
			pastel["text"] = Color.html("#2b2440")
			pastel["text_dim"] = Color.html("#5c5378")
			return pastel
		PRESET_ROYAL:
			return _colours("#1c1030", "#100820", "#6b4aa0", "#b497e0", "#e3b341", "#ffe9a3")
		PRESET_OCEAN:
			return _colours("#0b1d2e", "#05111c", "#2c6a8f", "#6fb3d6", "#35d0c8", "#c8f6ff")
		PRESET_WINTER:
			return _colours("#15202e", "#0b131d", "#5d7f9c", "#a9c7de", "#8fd3ff", "#ffffff")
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
