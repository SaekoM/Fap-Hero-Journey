class_name BrandFont
extends RefCounted

# The app's heading font (Exo 2, SIL Open Font License: assets/fonts/OFL-Exo2.txt): titles, section
# headings and buttons in the app's own look. Body text, hints and lists keep the app font, and so does
# anything a journey's style gives a typeface of its own.

const FONT_PATH: String = "res://assets/fonts/Exo2-Variable.ttf"
const WEIGHT_BOLD: int = 700
const WEIGHT_SEMIBOLD: int = 600
const WEIGHT_HEAVY: int = 800

# One font per weight and spacing asked for: a screen styles hundreds of buttons.
static var _made: Dictionary = {}
static var _figures: Dictionary = {}


# Exo 2 at `weight`, with `letter_spacing` extra pixels between letters. Falls back to the app font
# when the file is missing, so a broken install still shows its menu; and for any character Exo 2
# lacks (emoji, arrows, other scripts), so a label never shows an empty box.
static func of(weight: int = WEIGHT_BOLD, letter_spacing: int = 0) -> Font:
	if not ResourceLoader.exists(FONT_PATH):
		return ThemeDB.fallback_font
	var key: Vector2i = Vector2i(weight, letter_spacing)
	if _made.has(key):
		return _made[key]
	var font: FontVariation = FontVariation.new()
	font.fallbacks = [ThemeDB.fallback_font]
	_made[key] = font
	font.base_font = load(FONT_PATH)
	var weight_tag: int = TextServerManager.get_primary_interface().name_to_tag("wght")
	font.variation_opentype = {weight_tag: weight}
	font.spacing_glyph = letter_spacing
	return font


# Exo 2 for a number that changes while it is on screen (a score, a timer): every digit takes the same
# width, so the figure does not shake as it counts.
static func figures(weight: int = WEIGHT_BOLD) -> Font:
	var base: Font = of(weight)
	if not base is FontVariation:
		return base
	if _figures.has(weight):
		return _figures[weight]
	var font: FontVariation = (base as FontVariation).duplicate()
	var same_width_digits: int = TextServerManager.get_primary_interface().name_to_tag("tnum")
	font.opentype_features = {same_width_digits: 1}
	_figures[weight] = font
	return font
