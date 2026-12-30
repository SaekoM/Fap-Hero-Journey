extends Node

# ---------------------------------------------------------------------------
# UITheme  –  Central palette + style helpers
#
# Autoloaded as `UITheme`. Holds every shared color constant and every
# duplicated `_style_*` helper that used to live in each screen script.
#
# Usage:
#     label.add_theme_color_override("font_color", UITheme.PURPLE_BRIGHT)
#     UITheme.style_button(my_btn, UITheme.MAGENTA)
#     hbox.add_child(UITheme.make_icon_btn("↑", false, UITheme.PURPLE_MID))
# ---------------------------------------------------------------------------

# ── Readability ────────────────────────────────────────────────────────────
# Distinct from Options → UI SCALE, which resizes the whole interface (layout included) via
# content_scale_factor. These grow TEXT only, where long-form reading happens.

const TOOLTIP_BASE_FONT_SIZE: int = 16  # Godot's default theme size for TooltipLabel


# Font size for narrative text — fork prose, boss intro cards, storyboard dialogue. Pass the
# design size; the player's STORY TEXT setting scales it. Chrome (HUD, buttons, toasts) keeps
# its literal size, so a large setting doesn't reflow the whole game.
func story_font_size(base: int) -> int:
	return maxi(1, roundi(base * SettingsService.get_story_text_scale()))


# Tooltips can't take a per-label override — Godot renders them from the `TooltipLabel` theme
# type — so this puts a Theme on the Window carrying only that font size. Everything else falls
# through to the default theme, so nothing else changes appearance.
func apply_tooltip_scale() -> void:
	var w: Window = get_window()
	if w == null:
		return
	var t: Theme = w.theme if w.theme != null else Theme.new()
	t.set_font_size(
		"font_size",
		"TooltipLabel",
		maxi(1, roundi(TOOLTIP_BASE_FONT_SIZE * SettingsService.get_tooltip_text_scale()))
	)
	w.theme = t


# ── Glyph fallback fonts ─────────────────────────────────────────────────────
# The UI's button/label "icons" are Unicode GLYPHS (⑂ ✎ ✕ ▶ ◆ 🎲 …), not images. Godot's default font
# carries no symbols/emoji, so absent a bundled fallback those glyphs are supplied by whatever fonts the
# user's OS happens to have — which varies, so some players (even on Windows) get tofu boxes (□) where an
# icon should be. We append these bundled fonts as FALLBACKS on the default font: the Latin typeface is
# unchanged, and only otherwise-missing glyphs pull from them. Drop the .ttf files in res://assets/fonts/
# (see the README there). Missing files no-op — nothing breaks, you just keep depending on the OS.
const SYMBOLS_FONT: String = "res://assets/fonts/NotoSansSymbols2-Regular.ttf"  # monochrome symbols: ⑂ ✎ ✕ ⚔ ✂ ★ ⬆ ⬇ ⚙ …
const EMOJI_FONT: String = "res://assets/fonts/NotoColorEmoji-Regular.ttf"  # colour emoji: 📂 🔥 🎲 🎭 🏁 …
# Simplified Chinese, for the zh_CN translation. At 16 MB it's only loaded for a Chinese interface. In any other
# language, Chinese written inside a journey falls back to the player's system fonts.
const CHINESE_FONT: String = "res://assets/fonts/NotoSansCJKsc-Regular.otf"


func _ready() -> void:
	apply_tooltip_scale()
	install_glyph_fallbacks()


# Appends the bundled symbol/emoji fonts to the DEFAULT font's fallback chain, so glyph "icons" render
# the same on every machine instead of depending on the player's installed fonts. Runs once at startup,
# before any UI is built. Warns (and no-ops) if the default font can't take fallbacks — in which case set
# Project Settings → gui/theme/custom_font to a FontFile carrying these fallbacks instead. Skips any font
# file not yet added to the project. Call it again after changing the locale, since the fonts depend on it.
func install_glyph_fallbacks() -> void:
	var base: Font = ThemeDB.fallback_font
	if not (base is FontFile):
		push_warning("UITheme: default font isn't a FontFile; glyph fallbacks not installed.")
		return
	var fonts: Array[Font] = []
	for path: String in glyph_font_paths(TranslationServer.get_locale()):
		if ResourceLoader.exists(path):
			var f: Resource = load(path)
			if f is Font:
				fonts.append(f as Font)
	if not fonts.is_empty():
		(base as FontFile).fallbacks = fonts


# The fallback fonts a locale needs, in the order they're tried.
static func glyph_font_paths(locale: String) -> Array[String]:
	var paths: Array[String] = [SYMBOLS_FONT]
	if locale.get_slice("_", 0) == "zh":
		paths.append(CHINESE_FONT)
	paths.append(EMOJI_FONT)
	return paths


# Word-wraps tooltip text by inserting newlines — Godot's default tooltip does NOT autowrap, so
# a long one runs off screen. The text is translated first (Godot's auto-translation keys on the
# exact string assigned to tooltip_text, and wrapping would change it — translating here lets the
# CSV carry the unwrapped source). Existing newlines are preserved (each line wrapped
# independently), and a string already under the limit is returned unchanged, so short tooltips
# are untouched.
# Width is display-width-aware so CJK translations wrap too: CJK/fullwidth characters count as
# two columns and may break between any two of them (they carry no spaces), while Latin words
# still move as whole words. Char-based rather than pixel-based on purpose: a tooltip has no
# parent to measure against.
func wrap_tip(text: String, max_chars: int = 54) -> String:
	text = tr(text)
	var out: PackedStringArray = []
	for para: String in text.split("\n"):
		if _tip_width(para) <= max_chars:
			out.append(para)
			continue
		var line: String = ""
		var line_width: int = 0
		for word: String in para.split(" "):
			var word_width: int = _tip_width(word)
			if word_width <= max_chars and line != "" and line_width + 1 + word_width <= max_chars:
				line += " " + word
				line_width += 1 + word_width
				continue
			if line != "":
				out.append(line)
				line = ""
				line_width = 0
			if word_width <= max_chars:
				line = word
				line_width = word_width
				continue
			if _tip_has_wide(word):
				# Overlong CJK run (a Chinese phrase carries no spaces): flow it
				# character by character, breaking between any two characters.
				for i: int in word.length():
					var ch: String = word[i]
					var ch_width: int = _tip_char_width(ch)
					if line != "" and line_width + ch_width > max_chars:
						out.append(line)
						line = ""
						line_width = 0
					line += ch
					line_width += ch_width
			else:
				# Overlong Latin run (a URL): keep it whole on its own line —
				# splitting one mid-token helps no one.
				if line != "":
					out.append(line)
				out.append(word)
				line = ""
				line_width = 0
		if line != "":
			out.append(line)
	return "\n".join(out)


# East-Asian width: fullwidth and wide characters (CJK ideographs, kana, hangul,
# fullwidth forms) occupy two columns in a monospace-ish sense; everything else one.
static func _tip_char_width(ch: String) -> int:
	var cp: int = ch.unicode_at(0)
	if (
		(cp >= 0x1100 and cp <= 0x115F)  # Hangul Jamo
		or (cp >= 0x2E80 and cp <= 0x303E)  # CJK radicals, Kangxi, CJK symbols
		or (cp >= 0x3041 and cp <= 0x33FF)  # Hiragana, Katakana, CJK compatibility
		or (cp >= 0x3400 and cp <= 0x4DBF)  # CJK ext A
		or (cp >= 0x4E00 and cp <= 0x9FFF)  # CJK unified ideographs
		or (cp >= 0xA000 and cp <= 0xA4CF)  # Yi
		or (cp >= 0xAC00 and cp <= 0xD7A3)  # Hangul syllables
		or (cp >= 0xF900 and cp <= 0xFAFF)  # CJK compatibility ideographs
		or (cp >= 0xFE30 and cp <= 0xFE4F)  # CJK compatibility forms
		or (cp >= 0xFF00 and cp <= 0xFF60)  # fullwidth forms
		or (cp >= 0xFFE0 and cp <= 0xFFE6)
		or (cp >= 0x20000 and cp <= 0x3FFFD)
	):  # CJK extensions B+
		return 2
	return 1


static func _tip_width(text: String) -> int:
	var width: int = 0
	for i: int in text.length():
		width += _tip_char_width(text[i])
	return width


# True when the string carries any fullwidth (wide) character — used to decide
# whether an overlong run is a CJK phrase (breakable anywhere) or a Latin token
# (kept whole).
static func _tip_has_wide(text: String) -> bool:
	for i: int in text.length():
		if _tip_char_width(text[i]) == 2:
			return true
	return false


# ── Palette ────────────────────────────────────────────────────────────────

# Backgrounds
const BG: Color = Color(0.0, 0.0, 0.0, 1.0)  # #000000
const BG_ZERO: Color = Color(0.0, 0.0, 0.0, 0.0)  # fully transparent black
const PANEL_BG: Color = Color(0.055, 0.008, 0.086, 1.0)  # #0e0216 – flat panels
const PANEL_BG_GAME: Color = Color(0.055, 0.008, 0.086, 0.88)  # HUD-bar variant
const PANEL_BG_DEEP: Color = Color(0.035, 0.005, 0.055, 0.97)  # deeper panel (inventory)
const PANEL_BG_SHOP: Color = Color(0.035, 0.005, 0.055, 0.96)  # shop screen
const PANEL_BG_FORK: Color = Color(0.055, 0.008, 0.086, 0.92)  # fork screen
const CARD_BG: Color = Color(0.02, 0.0, 0.04, 1.0)  # individual cards
const CARD_BG_DIM: Color = Color(0.01, 0.0, 0.02, 1.0)  # disabled cards
const BAR_BG: Color = Color(0.02, 0.004, 0.035, 0.94)  # storyboard bar

# Purple ramp
const PURPLE_DARK: Color = Color(0.176, 0.024, 0.259, 1.0)  # #2d0642
const PURPLE_MID: Color = Color(0.408, 0.063, 0.627, 1.0)  # #6810a0
const PURPLE_BRIGHT: Color = Color(0.698, 0.118, 1.0, 1.0)  # #b21eff

# Accent colors
const MAGENTA: Color = Color(0.878, 0.0, 0.878, 1.0)  # #e000e0
# WHITE_SOFT (text) is a variable: see "Colour modes" below.
const AUDIO_TEST_BTN_WIDTH: int = 84  # compact: a utility beside its field, not a section action
const AMBER: Color = Color(1.0, 0.65, 0.15, 1.0)
const TOXIC_GREEN: Color = Color(0.45, 1.0, 0.35, 1.0)
const CYAN: Color = Color(0.10, 0.85, 0.90, 1.0)

# Semantic colors (SEPARATOR, ERROR, ERROR_SOFT, OK and SUCCESS are variables: see "Colour modes")
const DANGER: Color = Color(0.9, 0.15, 0.15, 1.0)

# Aliases for clarity at the call site
const STORYBOARD: Color = Color(0.0, 0.78, 0.88, 1.0)  # used by JourneyBuilder
const MINIGAME: Color = Color(0.40, 0.62, 1.0, 1.0)  # periwinkle — mini-game nodes on the canvas

# Readability thresholds (WCAG), measured against PANEL_BG: text 4.5:1, control edges 3:1.
const MIN_TEXT_CONTRAST: float = 4.5
const MIN_UI_CONTRAST: float = 3.0

# ── Colour modes (COLOUR_MODES_DESIGN.md) ────────────────────────────────────
# A player-wide setting for colour-blind and low-vision players. A mode swaps the colours that MEAN
# something (status, curse vs boon, ordered scales) and, in High contrast, the text and control
# colours; backgrounds and the brand purples never change. Screens take the colours when they're
# built, so a change shows on the next screen that opens (Options' preview strip shows it at once);
# anything drawn continuously listens to colour_mode_changed.

signal colour_mode_changed(mode: String)

const COLOUR_MODE_OFF: String = "off"
const COLOUR_MODE_RED_GREEN: String = "red_green"
const COLOUR_MODE_BLUE_YELLOW: String = "blue_yellow"
const COLOUR_MODE_HIGH_CONTRAST: String = "high_contrast"
# Setting ids in dropdown order, and what the player reads.
const COLOUR_MODES: Array = [
	COLOUR_MODE_OFF, COLOUR_MODE_RED_GREEN, COLOUR_MODE_BLUE_YELLOW, COLOUR_MODE_HIGH_CONTRAST
]
const COLOUR_MODE_NAMES: Dictionary = {
	COLOUR_MODE_OFF: "Off",
	COLOUR_MODE_RED_GREEN: "Red-green safe",
	COLOUR_MODE_BLUE_YELLOW: "Blue-yellow safe",
	COLOUR_MODE_HIGH_CONTRAST: "High contrast",
}

# Each mode's palette. Off is today's look made readable (phase 0); the others were proposed with a
# simulated preview and checked under each colour-vision type (red-green safe follows the Okabe–Ito
# set: good is blue, bad is orange). Ordered scales run in lightness order so they read in greyscale.
# `ok`/`success` and `error`/`error_soft` are today's two shades of each, kept apart only in Off.
const _TEXT_OFF: Dictionary = {
	"text": Color(0.878, 0.780, 1.0),  # #e0c7ff, 13:1
	"hint": Color(0.659, 0.561, 0.816),  # #a88fd0, 7.2:1
	"purple_text": Color(0.725, 0.549, 0.941),  # #b98cf0, 7.8:1
	"dark_text": Color(0.55, 0.47, 0.72),  # #8c78b8, 5.3:1
	"border": Color(0.522, 0.286, 0.788),  # #8549c9, 3.6:1
	"focus": Color(0.878, 0.780, 1.0),
	"separator": Color(0.698, 0.118, 1.0, 0.5),
}
const PALETTES: Dictionary = {
	COLOUR_MODE_OFF:
	{
		"text": _TEXT_OFF,
		"ok": Color(0.35, 0.95, 0.35),
		"success": Color(0.3, 1.0, 0.5),
		"warning": Color(1.0, 0.65, 0.15),
		"error": Color(1.0, 0.25, 0.05),
		"error_soft": Color(1.0, 0.3, 0.3),
		"info": Color(0.10, 0.85, 0.90),
		"curse": Color("#ff5c8a"),
		"boon": Color("#ffd64d"),
		"gain": Color(0.3, 1.0, 0.5),
		"loss": Color(0.878, 0.0, 0.878),
		"coin": Color(1.0, 0.65, 0.15),
		"intensity":
		[Color("#3fd28c"), Color("#d8e23a"), Color("#ff9a2e"), Color("#ff4a3a"), Color("#ff4fd8")],
		"difficulty":
		[
			Color("#59f259"),
			Color("#f2f240"),
			Color("#ff9a2e"),
			Color("#ff5a3a"),
			Color("#ff2a6a"),
			Color("#d75cff"),
		],
	},
	COLOUR_MODE_RED_GREEN:
	{
		"text": _TEXT_OFF,
		"ok": Color("#56b4e9"),
		"success": Color("#56b4e9"),
		"warning": Color("#f0e442"),
		"error": Color("#ff7b2e"),
		"error_soft": Color("#ff7b2e"),
		"info": Color("#e3e3e3"),
		"curse": Color("#ff7b2e"),
		"boon": Color("#56b4e9"),
		"gain": Color("#56b4e9"),
		"loss": Color("#ff7b2e"),
		"coin": Color("#f0e442"),
		"intensity":
		[Color("#3d6fd8"), Color("#4f9bd8"), Color("#a7b9a0"), Color("#e3c94a"), Color("#fff27a")],
		"difficulty":
		[
			Color("#6b9bf2"),
			Color("#56b4e9"),
			Color("#9fc8c8"),
			Color("#e0c260"),
			Color("#ffdf3d"),
			Color("#ffffff"),
		],
	},
	COLOUR_MODE_BLUE_YELLOW:
	{
		"text": _TEXT_OFF,
		"ok": Color("#2ad4c4"),
		"success": Color("#2ad4c4"),
		"warning": Color("#ff8fd0"),
		"error": Color("#ff4040"),
		"error_soft": Color("#ff4040"),
		"info": Color("#e3e3e3"),
		"curse": Color("#ff4040"),
		"boon": Color("#2ad4c4"),
		"gain": Color("#2ad4c4"),
		"loss": Color("#ff4040"),
		"coin": Color("#ffa626"),
		"intensity":
		[Color("#a83232"), Color("#e05050"), Color("#f08a7a"), Color("#f7c2b8"), Color("#ffffff")],
		"difficulty":
		[
			Color("#e65c5c"),
			Color("#ec7a6e"),
			Color("#f29a88"),
			Color("#f5b8a8"),
			Color("#f9d8cf"),
			Color("#ffffff"),
		],
	},
	# Low vision: white text, near-white control edges (panels and cards are told apart only by their
	# edges), a yellow focus ring so focus stands out from those edges, and less glow (see
	# GlowEnvironment). Hues stay, so it still works for anyone who sees them.
	COLOUR_MODE_HIGH_CONTRAST:
	{
		"text":
		{
			"text": Color("#ffffff"),
			"hint": Color("#e6e6e6"),
			"purple_text": Color("#ffffff"),
			"dark_text": Color("#d9d9d9"),
			"border": Color("#d9d9d9"),
			"focus": Color("#ffd400"),
			"separator": Color(1.0, 1.0, 1.0, 0.6),
		},
		"ok": Color("#5cff8f"),
		"success": Color("#5cff8f"),
		"warning": Color("#ffd400"),
		"error": Color("#ff7070"),
		"error_soft": Color("#ff7070"),
		"info": Color("#7fdcff"),
		"curse": Color("#ff7070"),
		"boon": Color("#7fdcff"),
		"gain": Color("#5cff8f"),
		"loss": Color("#ff7070"),
		"coin": Color("#ffd400"),
		"intensity":
		[Color("#3fd28c"), Color("#d8e23a"), Color("#ff9a2e"), Color("#ff4a3a"), Color("#ff4fd8")],
		"difficulty":
		[
			Color("#59f259"),
			Color("#f2f240"),
			Color("#ff9a2e"),
			Color("#ff5a3a"),
			Color("#ff2a6a"),
			Color("#d75cff"),
		],
	},
}

var colour_mode: String = COLOUR_MODE_OFF

# Text and controls (phase 0 made them readable; High contrast lifts them further).
var WHITE_SOFT: Color = _TEXT_OFF["text"]
var TEXT_HINT: Color = _TEXT_OFF["hint"]  # hints and secondary text
var PURPLE_TEXT: Color = _TEXT_OFF["purple_text"]  # purple as text
var DARK_TEXT: Color = _TEXT_OFF["dark_text"]
var BORDER: Color = _TEXT_OFF["border"]  # control edges
var FOCUS_RING: Color = _TEXT_OFF["focus"]  # keyboard focus
var SEPARATOR: Color = _TEXT_OFF["separator"]  # divider lines

# Status: something worked, needs attention, failed, or is just information.
var STATUS_OK: Color = PALETTES[COLOUR_MODE_OFF]["ok"]
var STATUS_WARNING: Color = PALETTES[COLOUR_MODE_OFF]["warning"]
var STATUS_ERROR: Color = PALETTES[COLOUR_MODE_OFF]["error"]
var STATUS_INFO: Color = PALETTES[COLOUR_MODE_OFF]["info"]
# Today's names for the same meanings, kept so existing call sites follow the mode.
var OK: Color = PALETTES[COLOUR_MODE_OFF]["ok"]
var SUCCESS: Color = PALETTES[COLOUR_MODE_OFF]["success"]
var ERROR: Color = PALETTES[COLOUR_MODE_OFF]["error"]
var ERROR_SOFT: Color = PALETTES[COLOUR_MODE_OFF]["error_soft"]

# Pairs: two-way meanings — curse vs boon, and a number going up vs down (counters).
var PAIR_CURSE: Color = PALETTES[COLOUR_MODE_OFF]["curse"]
var PAIR_BOON: Color = PALETTES[COLOUR_MODE_OFF]["boon"]
var PAIR_GAIN: Color = PALETTES[COLOUR_MODE_OFF]["gain"]
var PAIR_LOSS: Color = PALETTES[COLOUR_MODE_OFF]["loss"]
# Coins: amber, except where amber would sit too close to the error colour beside it (prices you can't
# afford), so red-green safe makes it yellow.
var COIN: Color = PALETTES[COLOUR_MODE_OFF]["coin"]

# Ordered scales, low to high: stroke intensity (5 steps) and journey difficulty (6, in
# JourneyData.DIFFICULTIES order).
var SCALE_INTENSITY: Array = PALETTES[COLOUR_MODE_OFF]["intensity"]
var SCALE_DIFFICULTY: Array = PALETTES[COLOUR_MODE_OFF]["difficulty"]


# Switches every mode-driven colour to `mode`'s palette (an unknown id reads as Off) and tells
# whatever draws continuously. SettingsService applies the saved mode at startup.
func set_colour_mode(mode: String) -> void:
	colour_mode = mode if PALETTES.has(mode) else COLOUR_MODE_OFF
	var palette: Dictionary = PALETTES[colour_mode]
	var text: Dictionary = palette["text"]
	WHITE_SOFT = text["text"]
	TEXT_HINT = text["hint"]
	PURPLE_TEXT = text["purple_text"]
	DARK_TEXT = text["dark_text"]
	BORDER = text["border"]
	FOCUS_RING = text["focus"]
	SEPARATOR = text["separator"]
	STATUS_OK = palette["ok"]
	STATUS_WARNING = palette["warning"]
	STATUS_ERROR = palette["error"]
	STATUS_INFO = palette["info"]
	OK = palette["ok"]
	SUCCESS = palette["success"]
	ERROR = palette["error"]
	ERROR_SOFT = palette["error_soft"]
	PAIR_CURSE = palette["curse"]
	PAIR_BOON = palette["boon"]
	PAIR_GAIN = palette["gain"]
	PAIR_LOSS = palette["loss"]
	COIN = palette["coin"]
	SCALE_INTENSITY = palette["intensity"]
	SCALE_DIFFICULTY = palette["difficulty"]
	colour_mode_changed.emit(colour_mode)


func is_high_contrast() -> bool:
	return colour_mode == COLOUR_MODE_HIGH_CONTRAST


# A journey difficulty's colour (a JourneyData.DIFFICULTIES name); an unknown one reads as text.
func difficulty_color(difficulty: String) -> Color:
	var index: int = JourneyData.DIFFICULTIES.find(difficulty)
	return SCALE_DIFFICULTY[index] if index >= 0 else WHITE_SOFT


# The colour to draw an effect round's frame or accent in, from the author's colour. Legacy cursed and
# blessed rounds were baked with a toxic-green / gold pair that red-green colour blindness can't tell
# apart; those two take the mode's curse and boon colours instead. Every other colour is the author's.
func effect_colour(author_colour: Color) -> Color:
	if author_colour.is_equal_approx(Color.html(JourneyData.EFFECT_COLOR_HINDER)):
		return PAIR_CURSE
	if author_colour.is_equal_approx(Color.html(JourneyData.EFFECT_COLOR_BOON)):
		return PAIR_BOON
	return author_colour


# A step of an ordered scale for a 0–1 position (0 = lowest step, 1 = highest).
func scale_step(scale: Array, position: float) -> Color:
	var index: int = clampi(roundi(position * (scale.size() - 1)), 0, scale.size() - 1)
	return scale[index]


# Graph view (canvas) extras
const GRID: Color = Color(0.10, 0.04, 0.18, 0.4)
const EDGE: Color = Color(0.55, 0.30, 0.85, 0.85)
const FORK_EDGE: Color = Color(0.88, 0.0, 0.88, 0.85)
const AFTERCARE_EDGE: Color = Color(1.0, 0.45, 0.65, 0.95)  # rose — a round's "I came" aftercare link (dashed)

# ── Shape ────────────────────────────────────────────────────────────────────
# Standard corner radius for the app's controls and free-floating panels — one knob for UI rounding.
const CORNER_RADIUS: int = 4

# ── Style helpers ──────────────────────────────────────────────────────────


# Apply standard font-color + size + uppercase override to a Label.
# The colour is lifted to readable on the dark panels if it isn't already (see `readable`).
func style_label(label: Label, color: Color, size: int, uppercase: bool = false) -> void:
	label.add_theme_color_override("font_color", readable(color, PANEL_BG))
	label.add_theme_font_size_override("font_size", size)
	label.uppercase = uppercase


# ── Readability ────────────────────────────────────────────────────────────


# WCAG contrast ratio between two opaque colours (1 = identical, 21 = black on white).
static func contrast_ratio(a: Color, b: Color) -> float:
	var la: float = _relative_luminance(a)
	var lb: float = _relative_luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func _relative_luminance(c: Color) -> float:
	var l: Color = c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b


# `color` as drawn on `background`, made opaque and lifted toward white until it reaches `minimum`
# contrast. A colour that already passes comes back unchanged (bar any transparency, which is flattened
# onto the background), so a call site only changes when it was unreadable. A colour darker than the
# background is meant for a light fill (black text on a bright pill) and is left alone.
static func readable(color: Color, background: Color, minimum: float = MIN_TEXT_CONTRAST) -> Color:
	var drawn: Color = background.lerp(Color(color.r, color.g, color.b, 1.0), color.a)
	drawn.a = 1.0
	if _relative_luminance(drawn) <= _relative_luminance(background):
		return color
	var lifted: Color = drawn
	var step: int = 0
	while contrast_ratio(lifted, background) < minimum and step < 20:
		step += 1
		lifted = drawn.lerp(Color.WHITE, step / 20.0)
	return lifted


# Black or soft white, whichever reads better on `fill` — for text on a solid accent (a pressed button).
func text_on(fill: Color) -> Color:
	return BG if contrast_ratio(BG, fill) >= contrast_ratio(WHITE_SOFT, fill) else WHITE_SOFT


# The ring a control shows while it has keyboard focus. Godot only draws it for pointer clicks on
# controls that take typing (gui/common/show_focus_state_on_pointer_event), so mouse users don't see
# it on every button they click.
func focus_ring_style() -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.draw_center = false
	s.border_color = FOCUS_RING
	s.set_border_width_all(2)
	s.set_corner_radius_all(CORNER_RADIUS + 2)
	s.set_expand_margin_all(3)
	return s


# Build a StyleBoxFlat with the cyberpunk border + fill scheme.
# Default padding (16h / 10v) matches the most common call sites.
func make_btn_style(border: Color, fill: Color, h_pad: int = 16, v_pad: int = 10) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.border_width_left = 2
	s.border_width_right = 2
	s.border_width_top = 2
	s.border_width_bottom = 2
	s.content_margin_left = h_pad
	s.content_margin_right = h_pad
	s.content_margin_top = v_pad
	s.content_margin_bottom = v_pad
	s.set_corner_radius_all(CORNER_RADIUS)
	return s


# ── The kit: the app's own look ──────────────────────────────────────────────
# One set of parts for every screen that is the app's and not a journey's: a header bar, buttons in
# four ranks, flat panels, and Exo 2 for headings and buttons. A screen inside a journey draws through
# the journey's style instead (JourneyStyle), where the main button is the style's accent and headings
# take the style's typeface. Colours that mean something are never the kit's: they stay the colour
# mode's (STATUS_*, PAIR_*, SCALE_*).
#
# Button ranks: `style_button_primary` is the one thing a screen is for (solid amber, one a screen);
# `style_button` is everything else that acts (outline); `style_button_quiet` leaves or steps aside
# (words only); `style_button` with ERROR destroys.

const HEADER_HEIGHT: int = 56
const PANEL_RADIUS: int = 10
const DRAWER_PAD: int = 20
const OVERLAY_CARD_FILL: Color = Color(0.04, 0.0, 0.06, 0.9)
const OVERLAY_CARD_PAD_X: int = 18
const OVERLAY_CARD_PAD_Y: int = 14
const MODAL_BORDER_WIDTH: int = 1
const MODAL_TITLE_FONT_SIZE: int = 16
const BUTTON_LETTER_SPACING: int = 1
const HEADING_LETTER_SPACING: int = 2
const PRIMARY_HOVER_LIGHTER: float = 0.18
const PRIMARY_DISABLED_ALPHA: float = 0.35
const PRIMARY_DISABLED_INK_ALPHA: float = 0.6
const PRIMARY_PRESSED_DARKER: float = 0.15
const QUIET_HOVER_FILL_ALPHA: float = 0.55
const SWITCH_SIZE: Vector2 = Vector2(46, 24)
const SWITCH_KNOB_INSET: float = 4.0
const SWITCH_IS_ON_META: StringName = &"switch_is_on"
# The backdrop glow, as stops out from its centre: [how far, colour, how strong].
const SCROLL_BAR_HALF_WIDTH: int = 4
const SCROLL_TRACK_ALPHA: float = 0.12
const SCROLL_GRABBER_ALPHA: float = 0.75
const GLOW_CENTRE: Vector2 = Vector2(0.5, 1.08)  # just under the window's bottom edge
const GLOW_REACH: Vector2 = Vector2(0.5, -0.15)  # the glow's top, in the same 0..1 window space
const GLOW_STOPS: Array[Array] = [
	[0.0, MAGENTA, 0.55], [0.4, PURPLE_MID, 0.42], [1.0, PURPLE_DARK, 0.0]
]


func button_font() -> Font:
	return BrandFont.of(BrandFont.WEIGHT_SEMIBOLD, BUTTON_LETTER_SPACING)


func heading_font() -> Font:
	return BrandFont.of(BrandFont.WEIGHT_BOLD, HEADING_LETTER_SPACING)


# A screen's title or a large name, in the heading font.
func style_heading(label: Label, size: int, color: Color = WHITE_SOFT) -> void:
	style_label(label, color, size)
	label.add_theme_font_override("font", heading_font())


# The screen's main button: solid amber with dark words. One a screen.
func style_button_primary(
	btn: Button, h_pad: int = 18, v_pad: int = 12, font_size: int = 14
) -> void:
	var ink: Color = text_on(AMBER)
	for color_name: String in [
		"font_color", "font_hover_color", "font_pressed_color", "font_focus_color"
	]:
		btn.add_theme_color_override(color_name, ink)
	btn.add_theme_font_size_override("font_size", font_size)
	# Bold, not heavy: from weight 800 up Exo 2 swaps in a squat R that reads as a small letter at this size.
	btn.add_theme_font_override("font", BrandFont.of(BrandFont.WEIGHT_BOLD, BUTTON_LETTER_SPACING))
	btn.text = btn.text.to_upper()
	var fills: Dictionary = {
		"normal": AMBER,
		"hover": AMBER.lightened(PRIMARY_HOVER_LIGHTER),
		"pressed": AMBER.darkened(PRIMARY_PRESSED_DARKER),
	}
	for state: String in fills:
		btn.add_theme_stylebox_override(
			state, make_btn_style(fills[state], fills[state], h_pad, v_pad)
		)
	# Switched off, it stays amber but faint, so it still reads as the main button and plainly cannot be
	# pressed.
	var faint: Color = Color(AMBER, PRIMARY_DISABLED_ALPHA)
	btn.add_theme_stylebox_override("disabled", make_btn_style(faint, faint, h_pad, v_pad))
	btn.add_theme_color_override("font_disabled_color", Color(ink, PRIMARY_DISABLED_INK_ALPHA))
	btn.add_theme_stylebox_override("focus", focus_ring_style())


# A button that leaves or steps aside (BACK, a sort that is not in use): words only, until the pointer
# or the keyboard finds it.
func style_button_quiet(btn: Button, h_pad: int = 12, v_pad: int = 10, font_size: int = 14) -> void:
	btn.add_theme_color_override("font_color", PURPLE_TEXT)
	btn.add_theme_color_override("font_hover_color", WHITE_SOFT)
	btn.add_theme_color_override("font_pressed_color", WHITE_SOFT)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_font_override("font", button_font())
	btn.text = btn.text.to_upper()
	var clear: Color = Color(PURPLE_DARK, 0.0)
	var found: Color = Color(PURPLE_DARK, QUIET_HOVER_FILL_ALPHA)
	btn.add_theme_stylebox_override("normal", make_btn_style(clear, clear, h_pad, v_pad))
	btn.add_theme_stylebox_override("hover", make_btn_style(clear, found, h_pad, v_pad))
	btn.add_theme_stylebox_override("pressed", make_btn_style(clear, PURPLE_DARK, h_pad, v_pad))
	btn.add_theme_stylebox_override("focus", focus_ring_style())


# One of a row of choices where one is in use (a sort, a filter, a tab): the one in use is outlined
# and filled, the others are quiet, so which one is in use shows by shape and not by colour alone.
func style_button_choice(btn: Button, is_in_use: bool, h_pad: int = 12, v_pad: int = 8) -> void:
	if not is_in_use:
		style_button_quiet(btn, h_pad, v_pad, 13)
		return
	style_button(btn, PURPLE_BRIGHT, h_pad, v_pad, 13)
	btn.add_theme_color_override("font_color", WHITE_SOFT)
	btn.add_theme_stylebox_override("normal", make_btn_style(BORDER, PURPLE_DARK, h_pad, v_pad))


# A switch for something that is on or off: a pill with a knob at its right end and a filled track when on, at its
# left end and an empty track when off. Where the knob sits says which, so the state never rests on colour alone.
# `btn` is a toggle button; call this again whenever it changes.
func style_switch(btn: Button, is_on: bool) -> void:
	btn.text = ""
	btn.custom_minimum_size = SWITCH_SIZE
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill: Color = PURPLE_MID if is_on else PURPLE_DARK
	var edges: Dictionary = {
		"normal": PURPLE_BRIGHT if is_on else BORDER,
		"hover": PURPLE_BRIGHT,
		"pressed": PURPLE_BRIGHT,
	}
	for state: String in edges:
		var track: StyleBoxFlat = StyleBoxFlat.new()
		track.bg_color = fill
		track.border_color = edges[state]
		track.set_border_width_all(1)
		track.set_corner_radius_all(roundi(SWITCH_SIZE.y / 2.0))
		btn.add_theme_stylebox_override(state, track)
	btn.add_theme_stylebox_override("focus", focus_ring_style())
	if not btn.has_meta(SWITCH_IS_ON_META):
		btn.draw.connect(_draw_switch_knob.bind(btn))
	btn.set_meta(SWITCH_IS_ON_META, is_on)
	btn.queue_redraw()


# The knob of a switch, drawn over its track.
func _draw_switch_knob(btn: Button) -> void:
	var is_on: bool = bool(btn.get_meta(SWITCH_IS_ON_META, false))
	var half_height: float = btn.size.y / 2.0
	var centre: Vector2 = Vector2(btn.size.x - half_height if is_on else half_height, half_height)
	btn.draw_circle(centre, half_height - SWITCH_KNOB_INSET, WHITE_SOFT if is_on else PURPLE_TEXT)


# The same switch for a CheckButton, which carries its own label: its tick pictures become the pill and knob.
# For a row that is already a CheckButton; a new row takes a plain toggle button and style_switch.
func style_check_switch(check: CheckButton) -> void:
	check.add_theme_icon_override("checked", _switch_picture(true, false))
	check.add_theme_icon_override("unchecked", _switch_picture(false, false))
	check.add_theme_icon_override("checked_disabled", _switch_picture(true, true))
	check.add_theme_icon_override("unchecked_disabled", _switch_picture(false, true))
	check.add_theme_color_override("font_color", WHITE_SOFT)
	check.add_theme_color_override("font_pressed_color", WHITE_SOFT)
	check.add_theme_color_override("font_hover_color", PURPLE_BRIGHT)
	check.add_theme_color_override("font_hover_pressed_color", PURPLE_BRIGHT)
	check.add_theme_stylebox_override("focus", focus_ring_style())


# The switch as a picture, drawn once per set of colours (they change with the colour mode).
var _switch_pictures: Dictionary = {}


func _switch_picture(is_on: bool, is_dimmed: bool) -> Texture2D:
	var fill: Color = PURPLE_MID if is_on else PURPLE_DARK
	var edge: Color = PURPLE_BRIGHT if is_on else BORDER
	var knob: Color = WHITE_SOFT if is_on else PURPLE_TEXT
	var key: String = (
		"%s %s %s %s %s" % [fill.to_html(), edge.to_html(), knob.to_html(), is_on, is_dimmed]
	)
	if _switch_pictures.has(key):
		return _switch_pictures[key]
	var width: int = int(SWITCH_SIZE.x)
	var height: int = int(SWITCH_SIZE.y)
	var half_height: float = height / 2.0
	var knob_centre: Vector2 = Vector2(width - half_height if is_on else half_height, half_height)
	var picture: Image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y: int in height:
		for x: int in width:
			var point: Vector2 = Vector2(x + 0.5, y + 0.5)
			# How far the point is outside the pill (negative inside it), then outside the knob.
			var nearest_x: float = clampf(point.x, half_height, width - half_height)
			var past_pill: float = (
				Vector2(point.x - nearest_x, point.y - half_height).length() - half_height
			)
			var past_knob: float = (
				point.distance_to(knob_centre) - (half_height - SWITCH_KNOB_INSET)
			)
			var colour: Color = fill.lerp(edge, clampf(past_pill + 1.5, 0.0, 1.0))
			colour = colour.lerp(knob, clampf(0.5 - past_knob, 0.0, 1.0))
			colour.a = clampf(0.5 - past_pill, 0.0, 1.0) * (0.45 if is_dimmed else 1.0)
			picture.set_pixel(x, y, colour)
	var texture: ImageTexture = ImageTexture.create_from_image(picture)
	_switch_pictures[key] = texture
	return texture


# A flat panel: the kit's surface. `edge` is its border; a glow is for the one thing in focus only.
func panel_box(edge: Color = BORDER, fill: Color = PANEL_BG) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(PANEL_RADIUS)
	return box


# The drawer that slides in from the right during play (the inventory, quick settings): a deep panel with a thin
# line down the side that faces the video.
func drawer_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = PANEL_BG_DEEP
	box.border_color = BORDER
	box.border_width_left = 1
	box.set_content_margin_all(DRAWER_PAD)
	return box


# A small card laid over the video (the pause card, a hold-to-confirm card): dark enough to read on any picture,
# inside a thin `edge`.
func overlay_card_box(edge: Color = BORDER) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = OVERLAY_CARD_FILL
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(PANEL_RADIUS)
	box.content_margin_left = OVERLAY_CARD_PAD_X
	box.content_margin_right = OVERLAY_CARD_PAD_X
	box.content_margin_top = OVERLAY_CARD_PAD_Y
	box.content_margin_bottom = OVERLAY_CARD_PAD_Y
	return box


# The strip behind a screen's header bar.
func header_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = BAR_BG
	box.border_width_bottom = 1
	box.border_color = BORDER
	return box


# The soft glow behind an app screen, rising from the bottom of the window. Fills its parent.
func make_backdrop_glow() -> TextureRect:
	var gradient: Gradient = Gradient.new()
	var offsets: PackedFloat32Array = PackedFloat32Array()
	var colors: PackedColorArray = PackedColorArray()
	for stop: Array in GLOW_STOPS:
		var colour: Color = stop[1]
		offsets.append(stop[0])
		colors.append(Color(colour.r, colour.g, colour.b, stop[2]))
	gradient.offsets = offsets
	gradient.colors = colors
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = GLOW_CENTRE
	texture.fill_to = GLOW_REACH
	var glow: TextureRect = TextureRect.new()
	glow.texture = texture
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return glow


# Full button styling: font colors, size, uppercases text, and applies the
# three-state stylebox (normal/hover/pressed) plus the keyboard focus ring. A dim accent is lifted
# to readable for the text and to 3:1 for the edge. Lettered in the heading font.
func style_button(
	btn: Button, accent: Color, h_pad: int = 16, v_pad: int = 10, font_size: int = 14
) -> void:
	btn.add_theme_font_override("font", button_font())
	var edge: Color = readable(accent, PANEL_BG, MIN_UI_CONTRAST)
	btn.add_theme_color_override("font_color", readable(accent, PURPLE_DARK))
	btn.add_theme_color_override("font_hover_color", WHITE_SOFT)
	btn.add_theme_color_override("font_pressed_color", text_on(accent))
	btn.add_theme_font_size_override("font_size", font_size)
	btn.text = btn.text.to_upper()
	btn.add_theme_stylebox_override("normal", make_btn_style(edge, PURPLE_DARK, h_pad, v_pad))
	btn.add_theme_stylebox_override("hover", make_btn_style(edge, PURPLE_MID, h_pad, v_pad))
	btn.add_theme_stylebox_override("pressed", make_btn_style(edge, accent, h_pad, v_pad))
	btn.add_theme_stylebox_override("focus", focus_ring_style())


# Compact icon-only button (used by JourneyBuilder rows for ↑ ↓ ✕ etc.).
# A ▶ TEST button wired to its own hidden player: press to hear the clip `read_path` names at the
# volume `read_volume` reports, press again to stop. Lives here rather than in one panel because three
# different editors now offer it and an author should not meet two versions of the same control.
#
# `on_error` reports a missing or unreadable file however the caller shows problems — a status bar in
# the builder's side panel, the button's own label in a full-screen editor. Omitted, failures are
# silent, which is only ever right when the caller has already checked the path.
func make_audio_test_button(
	host: Node, read_path: Callable, read_volume: Callable, on_error: Callable = Callable()
) -> Button:
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	host.add_child(player)

	var button: Button = Button.new()
	button.text = "▶ TEST"
	# Compact and shrink-to-fit rather than full width: it is a utility beside the thing it tests, and at
	# panel width in the brightest colour on screen it read as the section's primary action.
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	button.custom_minimum_size.x = AUDIO_TEST_BTN_WIDTH
	style_button_subtle(button, PURPLE_BRIGHT, 9, 4, 10)

	var fail: Callable = func(message: String) -> void:
		if on_error.is_valid():
			on_error.call(message)

	button.pressed.connect(
		func() -> void:
			if player.playing:
				player.stop()
				button.text = "▶ TEST"
				return
			var path: String = str(read_path.call()).strip_edges()
			if path == "":
				fail.call("Drop an audio file first.")
				return
			var stream: AudioStream = JourneyAudio.load_from_file(path)
			if stream == null:
				fail.call("Could not read that audio file.")
				return
			player.stream = stream
			player.volume_db = linear_to_db(maxf(0.0001, float(read_volume.call())))
			player.play()
			button.text = "■ STOP"
	)
	# A clip that runs out on its own puts the label back without anyone pressing anything.
	player.finished.connect(func() -> void: button.text = "▶ TEST")
	return button


# The look of one control placed on a background — a checkpoint's SAVE on a campfire, a fork choice on
# a door. ONE function so the builder's arrangement preview and the thing a player clicks cannot drift
# apart: an author arranging against a different appearance than the game draws is the whole class of
# bug this feature is most exposed to.
#
# `backing` on gives it a plate, for a label that has to survive an arbitrary painting behind it. Off
# still gets an outline and a shadowed label, because "no plate" should mean the art shows through, not
# that the control becomes invisible over a bright patch.
func layout_hotspot_style(
	plate: Color, outline: Color, backing: bool, hovered: bool, outlined: bool = true
) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	if backing:
		# The plate is darkened from whatever colour it was given: a control sits UNDER its own label,
		# and a fully saturated fill behind white text is where these stop being readable.
		style.bg_color = Color(
			plate.r * 0.22, plate.g * 0.22, plate.b * 0.22, 0.88 if hovered else 0.78
		)
	else:
		style.bg_color = Color(0, 0, 0, 0.22 if hovered else 0.0)
	style.border_color = outline if hovered else Color(outline.r, outline.g, outline.b, 0.72)
	if outlined:
		style.set_border_width_all(3 if hovered else 2)
	style.set_corner_radius_all(CORNER_RADIUS)
	style.set_content_margin_all(6)
	return style


# Dresses a Button as a placed control, hover state included. The label keeps an outline whether or not
# there is a plate — over a photograph, a coloured word on its own is unreadable often enough that the
# outline costs nothing worth saving.
func style_layout_hotspot(
	button: Button, plate: Color, outline: Color, text: Color, backing: bool, outlined: bool = true
) -> void:
	button.add_theme_stylebox_override(
		"normal", layout_hotspot_style(plate, outline, backing, false, outlined)
	)
	button.add_theme_stylebox_override(
		"hover", layout_hotspot_style(plate, outline, backing, true, outlined)
	)
	button.add_theme_stylebox_override(
		"pressed", layout_hotspot_style(plate, outline, backing, true, outlined)
	)
	button.add_theme_stylebox_override(
		"focus", layout_hotspot_style(plate, outline, backing, true, outlined)
	)
	# A placed control that cannot be pressed — an unaffordable shop slot, a choice the player has not
	# earned — had no disabled style of its own and fell back to the theme's, which looks identical to
	# the normal one. It read as a button that simply ignored clicks and never lit on hover.
	var dulled: StyleBoxFlat = layout_hotspot_style(
		Color(plate.r * 0.5, plate.g * 0.5, plate.b * 0.5, plate.a),
		outline.darkened(0.45),
		backing,
		false,
		outlined
	)
	if outlined:
		dulled.set_border_width_all(1)
	button.add_theme_stylebox_override("disabled", dulled)
	button.add_theme_color_override("font_disabled_color", Color(text.r, text.g, text.b, 0.45))
	button.add_theme_color_override("font_color", text)
	button.add_theme_color_override("font_hover_color", text.lightened(0.25))
	button.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	button.add_theme_constant_override("outline_size", 4)
	button.add_theme_font_size_override("font_size", 14)


func make_icon_btn(icon: String, disabled: bool, accent: Color) -> Button:
	var btn: Button = Button.new()
	btn.text = icon
	btn.custom_minimum_size = Vector2(32, 0)
	btn.disabled = disabled
	var edge: Color = readable(accent, PANEL_BG, MIN_UI_CONTRAST)
	btn.add_theme_color_override("font_color", readable(accent, PURPLE_DARK))
	btn.add_theme_color_override("font_hover_color", WHITE_SOFT)
	btn.add_theme_color_override("font_pressed_color", text_on(accent))
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_stylebox_override("normal", make_btn_style(edge, PURPLE_DARK))
	btn.add_theme_stylebox_override("hover", make_btn_style(edge, PURPLE_MID))
	btn.add_theme_stylebox_override("pressed", make_btn_style(edge, accent))
	btn.add_theme_stylebox_override("focus", focus_ring_style())
	return btn


# Subtle/translucent button — a 1px accent border over a faint accent fill that brightens on hover.
# For buttons over video / busy backgrounds (in-game HUD, shop / fork overlays) where the solid button
# is too heavy. Same call shape as style_button, plus a disabled state and optional uppercasing.
func style_button_subtle(
	btn: Button,
	accent: Color,
	h_pad: int = 14,
	v_pad: int = 10,
	font_size: int = 13,
	uppercase: bool = false
) -> void:
	btn.add_theme_color_override("font_color", readable(accent, PANEL_BG))
	btn.add_theme_color_override("font_hover_color", WHITE_SOFT)
	btn.add_theme_color_override("font_pressed_color", text_on(accent))
	btn.add_theme_font_size_override("font_size", font_size)
	if uppercase:
		btn.text = btn.text.to_upper()

	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(accent.r, accent.g, accent.b, 0.12)
	s.border_color = readable(accent, PANEL_BG, MIN_UI_CONTRAST)
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 1
	s.content_margin_left = h_pad
	s.content_margin_right = h_pad
	s.content_margin_top = v_pad
	s.content_margin_bottom = v_pad
	s.set_corner_radius_all(CORNER_RADIUS)
	btn.add_theme_stylebox_override("normal", s)

	var s_hover: StyleBoxFlat = s.duplicate()
	s_hover.bg_color = Color(accent.r, accent.g, accent.b, 0.32)
	btn.add_theme_stylebox_override("hover", s_hover)

	var s_pressed: StyleBoxFlat = s.duplicate()
	s_pressed.bg_color = accent
	btn.add_theme_stylebox_override("pressed", s_pressed)

	var s_disabled: StyleBoxFlat = s.duplicate()
	s_disabled.bg_color = Color(accent.r, accent.g, accent.b, 0.04)
	s_disabled.border_color = Color(accent.r, accent.g, accent.b, 0.4)
	btn.add_theme_stylebox_override("disabled", s_disabled)

	btn.add_theme_stylebox_override("focus", focus_ring_style())


# Small square ✕ / close button — magenta outline, transparent fill, magenta-tinted hover. Used by the
# slide-in drawers (inventory, quick settings).
func style_close_button(btn: Button) -> void:
	btn.add_theme_color_override("font_color", MAGENTA)
	btn.add_theme_color_override("font_hover_color", WHITE_SOFT)
	btn.add_theme_font_size_override("font_size", 16)
	btn.focus_mode = Control.FOCUS_NONE

	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = BG_ZERO
	s.border_color = MAGENTA
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 1
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	s.set_corner_radius_all(CORNER_RADIUS)
	btn.add_theme_stylebox_override("normal", s)

	var s_hover: StyleBoxFlat = s.duplicate()
	s_hover.bg_color = Color(MAGENTA.r, MAGENTA.g, MAGENTA.b, 0.25)
	btn.add_theme_stylebox_override("hover", s_hover)

	var s_pressed: StyleBoxFlat = s.duplicate()
	s_pressed.bg_color = MAGENTA
	btn.add_theme_stylebox_override("pressed", s_pressed)
	btn.add_theme_stylebox_override("focus", focus_ring_style())


# LineEdit styling: purple-dark fill, a 3:1 border, a readable placeholder, and a white edge while
# it has focus.
func style_line_edit(line_edit: LineEdit) -> void:
	line_edit.add_theme_color_override("font_color", WHITE_SOFT)
	line_edit.add_theme_color_override("font_placeholder_color", TEXT_HINT)
	line_edit.add_theme_color_override("caret_color", PURPLE_BRIGHT)
	line_edit.add_theme_font_size_override("font_size", 14)
	var normal_style: StyleBoxFlat = StyleBoxFlat.new()
	normal_style.bg_color = PURPLE_DARK
	normal_style.border_color = BORDER
	normal_style.border_width_left = 2
	normal_style.border_width_right = 2
	normal_style.border_width_top = 2
	normal_style.border_width_bottom = 2
	normal_style.content_margin_left = 10
	normal_style.content_margin_right = 10
	normal_style.content_margin_top = 8
	normal_style.content_margin_bottom = 8
	normal_style.set_corner_radius_all(CORNER_RADIUS)
	line_edit.add_theme_stylebox_override("normal", normal_style)
	var focus_style: StyleBoxFlat = normal_style.duplicate()
	focus_style.border_color = FOCUS_RING
	line_edit.add_theme_stylebox_override("focus", focus_style)


# SpinBox styling — reuses the line-edit look for the editable field so numeric
# inputs match the rest of the panel.
func style_spin_box(spin: SpinBox) -> void:
	spin.add_theme_color_override("font_color", WHITE_SOFT)
	spin.add_theme_font_size_override("font_size", 14)
	var le: LineEdit = spin.get_line_edit()
	if le != null:
		style_line_edit(le)
		# Commit typed text when focus leaves, not only on Enter — otherwise clicking away
		# from a field silently discards the edit. Deliberately NOT update_on_text_changed:
		# that re-clamps on every keystroke, so a field with min_value > 1 rewrites the text
		# mid-type ("1" → "2" → next digit gives "20").
		le.focus_exited.connect(func() -> void: spin.apply())
		# Also commit on teardown. focus_exited alone isn't enough: clicking the graph canvas
		# doesn't take focus, so the field keeps it — and selecting a node then rebuilds the
		# side panel, freeing a still-focused spin box with its edit uncommitted.
		spin.tree_exiting.connect(func() -> void: spin.apply())


const SCROLL_BAR_KINDS: Array[String] = ["VScrollBar", "HScrollBar"]
const SCROLL_TRACK_PARTS: Array[String] = ["scroll", "scroll_focus"]
const SCROLL_GRABBER_PARTS: Array[String] = ["grabber", "grabber_highlight", "grabber_pressed"]


# A Theme that holds nothing but the scroll bars' look: a slim rounded grabber in the border's colour on a faint
# track. Put on a screen's root, every scroll bar under it takes the look, those inside text boxes and lists too.
# It is for screens in the app's own look: a screen drawn in a journey's style keeps the plain bars.
func scroll_bar_theme() -> Theme:
	var look: Theme = Theme.new()
	var track: StyleBoxFlat = _scroll_bar_box(Color(BORDER, SCROLL_TRACK_ALPHA))
	var grabbers: Dictionary = {
		"grabber": Color(BORDER, SCROLL_GRABBER_ALPHA),
		"grabber_highlight": PURPLE_BRIGHT,
		"grabber_pressed": PURPLE_BRIGHT,
	}
	for bar_kind: String in SCROLL_BAR_KINDS:
		for part: String in SCROLL_TRACK_PARTS:
			look.set_stylebox(part, bar_kind, track)
		for part: String in grabbers:
			look.set_stylebox(part, bar_kind, _scroll_bar_box(grabbers[part]))
	return look


# The plain scroll bars, as a Theme: for the part of a screen that is drawn in a journey's style while the screen
# around it carries scroll_bar_theme(). Put on that part's root, the bars under it go back to plain.
func plain_scroll_bar_theme() -> Theme:
	var look: Theme = Theme.new()
	var plain: Theme = ThemeDB.get_default_theme()
	for bar_kind: String in SCROLL_BAR_KINDS:
		for part: String in SCROLL_TRACK_PARTS:
			look.set_stylebox(part, bar_kind, plain.get_stylebox(part, bar_kind))
		for part: String in SCROLL_GRABBER_PARTS:
			look.set_stylebox(part, bar_kind, plain.get_stylebox(part, bar_kind))
	return look


# One part of a scroll bar: a rounded strip, twice SCROLL_BAR_HALF_WIDTH across.
func _scroll_bar_box(fill: Color) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(SCROLL_BAR_HALF_WIDTH)
	box.set_content_margin_all(SCROLL_BAR_HALF_WIDTH)
	return box


# TextEdit styling (multi-line).
func style_text_edit(text_edit: TextEdit) -> void:
	text_edit.add_theme_color_override("font_color", WHITE_SOFT)
	text_edit.add_theme_color_override("caret_color", PURPLE_BRIGHT)
	text_edit.add_theme_font_size_override("font_size", 13)
	var normal_style: StyleBoxFlat = StyleBoxFlat.new()
	normal_style.bg_color = PURPLE_DARK
	normal_style.border_color = BORDER
	normal_style.border_width_left = 2
	normal_style.border_width_right = 2
	normal_style.border_width_top = 2
	normal_style.border_width_bottom = 2
	normal_style.content_margin_left = 10
	normal_style.content_margin_right = 10
	normal_style.content_margin_top = 8
	normal_style.content_margin_bottom = 8
	normal_style.set_corner_radius_all(CORNER_RADIUS)
	text_edit.add_theme_stylebox_override("normal", normal_style)
	var focus_style: StyleBoxFlat = normal_style.duplicate()
	focus_style.border_color = FOCUS_RING
	text_edit.add_theme_stylebox_override("focus", focus_style)


# OptionButton (dropdown) styling.
func style_option_button(option_button: OptionButton) -> void:
	_apply_dropdown_style(option_button)


# Same dark, purple-bordered dropdown look for a MenuButton (e.g. the MultiSelectDropdown component).
func style_menu_button(menu_button: MenuButton) -> void:
	_apply_dropdown_style(menu_button)


# The dropdown look for a plain Button that opens a list of its own (a searchable picker in the builder).
func style_dropdown_button(button: Button) -> void:
	_apply_dropdown_style(button)


# The shared dropdown look — applies to any Button (OptionButton / MenuButton) via Button-level overrides.
func _apply_dropdown_style(btn: Button) -> void:
	btn.add_theme_color_override("font_color", WHITE_SOFT)
	btn.add_theme_color_override("font_hover_color", PURPLE_BRIGHT)
	btn.add_theme_font_size_override("font_size", 14)
	var normal_style: StyleBoxFlat = StyleBoxFlat.new()
	normal_style.bg_color = PURPLE_DARK
	normal_style.border_color = BORDER
	normal_style.border_width_left = 2
	normal_style.border_width_right = 2
	normal_style.border_width_top = 2
	normal_style.border_width_bottom = 2
	normal_style.content_margin_left = 10
	normal_style.content_margin_right = 10
	normal_style.content_margin_top = 8
	normal_style.content_margin_bottom = 8
	normal_style.set_corner_radius_all(CORNER_RADIUS)
	btn.add_theme_stylebox_override("normal", normal_style)
	var hover_style: StyleBoxFlat = normal_style.duplicate()
	hover_style.border_color = PURPLE_BRIGHT
	btn.add_theme_stylebox_override("hover", hover_style)
	btn.add_theme_stylebox_override("pressed", hover_style)
	btn.add_theme_stylebox_override("focus", focus_ring_style())
	cap_popup_height(btn)


# A dropdown's list can't outgrow the window: past this share of the window's height it scrolls instead.
# PopupMenu has no height limit of its own, so a journey with thirty custom items listed every one of them
# straight off the bottom of the screen in the reward and shop pickers. Measured each time it opens,
# because the window can be resized while the builder is open.
const DROPDOWN_MAX_HEIGHT_SHARE: float = 0.6


func cap_popup_height(btn: Button) -> void:
	var popup: PopupMenu = null
	if btn is OptionButton:
		popup = (btn as OptionButton).get_popup()
	elif btn is MenuButton:
		popup = (btn as MenuButton).get_popup()
	if popup == null:
		return
	popup.about_to_popup.connect(
		func() -> void:
			var window: Vector2 = btn.get_viewport_rect().size
			popup.max_size = Vector2i(int(window.x), int(window.y * DROPDOWN_MAX_HEIGHT_SHARE))
	)


# Read-only tag chip: a small rounded pill, `text` in `accent`, on a near-opaque
# dark background with an `accent` border. The dark fill keeps the chip legible
# when overlaid on bright/busy cover art, not just on dark panels.
func make_tag_chip(text: String, accent: Color) -> Control:
	var chip: PanelContainer = PanelContainer.new()
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0.03, 0.0, 0.05, 0.9)
	s.border_color = readable(accent, PANEL_BG, MIN_UI_CONTRAST)
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 1
	s.corner_radius_top_left = 6
	s.corner_radius_top_right = 6
	s.corner_radius_bottom_left = 6
	s.corner_radius_bottom_right = 6
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	chip.add_theme_stylebox_override("panel", s)

	var lbl: Label = Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_color_override("font_color", readable(accent, PANEL_BG))
	lbl.add_theme_font_size_override("font_size", 10)
	chip.add_child(lbl)
	return chip


# Thin horizontal separator stylebox using the SEPARATOR color at given alpha.
func make_separator_style(alpha: float = 1.0) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(SEPARATOR.r, SEPARATOR.g, SEPARATOR.b, SEPARATOR.a * alpha)
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	return s


# ── Centered modal scaffolding ──────────────────────────────────────────────
#
# Every dynamically-built modal in this project shares the same shape: a
# full-screen semi-opaque backdrop, a centered PanelContainer with an accent
# bordered StyleBoxFlat, a title label, and a VBoxContainer for body content.
# This helper builds the scaffolding once so callers can focus on the body.
#
# Returns:
#   {
#     "modal":  Control          – add as child of the calling node; queue_free to dismiss
#     "vbox":   VBoxContainer    – append body content to this
#     "title":  Label            – already populated and styled, exposed so callers can restyle if needed
#   }
#
# Standard panel size is 720×520. Pass `panel_size` to override (e.g. a wider
# error modal listing many issues, or a narrower confirmation prompt).
func build_centered_modal(
	title: String,
	accent: Color,
	panel_size: Vector2i = Vector2i(720, 520),
	backdrop_alpha: float = 0.85
) -> Dictionary:
	var modal: Control = Control.new()
	modal.anchor_right = 1.0
	modal.anchor_bottom = 1.0
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	# So the journey builder can tell a modal is open and swallow stray OS file drops (which arrive via a
	# viewport signal that ignores mouse_filter) instead of bulk-importing rounds behind the modal.
	modal.add_to_group("ui_modal")

	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.0, backdrop_alpha)
	backdrop.anchor_right = 1.0
	backdrop.anchor_bottom = 1.0
	modal.add_child(backdrop)

	var panel: PanelContainer = PanelContainer.new()
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = PANEL_BG
	panel_style.border_color = accent
	panel_style.set_border_width_all(MODAL_BORDER_WIDTH)
	panel_style.content_margin_left = 28
	panel_style.content_margin_right = 28
	panel_style.content_margin_top = 22
	panel_style.content_margin_bottom = 22
	panel_style.set_corner_radius_all(PANEL_RADIUS)
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	var half_w: int = panel_size.x / 2
	var half_h: int = panel_size.y / 2
	panel.offset_left = -half_w
	panel.offset_right = half_w
	panel.offset_top = -half_h
	panel.offset_bottom = half_h
	modal.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title_lbl: Label = Label.new()
	title_lbl.text = title
	style_heading(title_lbl, MODAL_TITLE_FONT_SIZE, accent)
	title_lbl.uppercase = true
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_lbl)

	return {
		"modal": modal,
		"vbox": vbox,
		"title": title_lbl,
	}


# A press on a modal's backdrop that should dismiss it: a real left or right click. The scroll wheel
# arrives as mouse-button presses too, so it's excluded — otherwise scrolling a modal whose content
# doesn't need to scroll (or with the pointer just off the panel) closes it.
func is_backdrop_click(event: InputEvent) -> bool:
	var press: InputEventMouseButton = event as InputEventMouseButton
	return (
		press != null
		and press.pressed
		and press.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]
	)


# Esc answers a confirm modal the way its cancel button does, as the engine's own dialogs did before
# they were replaced by themed modals. Key presses reach the modal from whichever of its buttons has
# focus, so the modal should give one of them focus when it opens.
func cancel_on_escape(modal: Control, on_cancel: Callable) -> void:
	modal.gui_input.connect(_on_modal_key.bind(on_cancel))


func _on_modal_key(event: InputEvent, on_cancel: Callable) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		on_cancel.call()


# The prompt a builder editor shows when something just added is being closed with work in it but no
# name, which it needs to be kept. NAME IT leads — `on_keep` puts the cursor in the name field, since a
# name is the one thing missing — and DISCARD (`on_discard`) is the explicit way to say the add was a
# mistake. `message` says why this thing needs a name. Either button closes the prompt first. Returns the
# prompt, so a caller can tell whether it is still up.
func show_name_or_discard(
	parent: Node, message: String, on_keep: Callable, on_discard: Callable
) -> Control:
	var parts: Dictionary = build_centered_modal("NO NAME YET", DANGER, Vector2i(520, 240))
	var prompt: Control = parts["modal"]
	var column: VBoxContainer = parts["vbox"]

	var text: Label = Label.new()
	text.text = message
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	style_label(text, WHITE_SOFT, 13)
	column.add_child(text)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	var keep: Button = Button.new()
	keep.text = "NAME IT"
	style_button(keep, PURPLE_BRIGHT)
	var keep_editing: Callable = func() -> void:
		prompt.queue_free()
		on_keep.call()
	keep.pressed.connect(keep_editing)
	buttons.add_child(keep)
	var discard: Button = Button.new()
	discard.text = "DISCARD"
	style_button(discard, DANGER)
	var throw_away: Callable = func() -> void:
		prompt.queue_free()
		on_discard.call()
	discard.pressed.connect(throw_away)
	buttons.add_child(discard)
	column.add_child(buttons)
	parent.add_child(prompt)
	return prompt
