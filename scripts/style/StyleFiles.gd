class_name StyleFiles
extends RefCounted

# Loads the files a journey's style carries (JourneyStyle): its typeface, its panel picture and its own sounds.
# Each is read once and kept, and each is optional: a file that is missing or can't be read is simply not there,
# and the app's own takes its place. MINIGAMES_DESIGN.md → "Journey style", step 8.

# How many typefaces, and how many pictures, are kept at once. A journey in play uses one of each; the journey
# list shows a different journey's with every detail page opened, and would otherwise hold them all.
const KEPT_FILES: int = 4

static var _fonts: Dictionary = {}  # path -> Font, or null for a file that couldn't be read
static var _pictures: Dictionary = {}  # path -> Texture2D, or null
static var _font_paths_by_age: Array[String] = []
static var _picture_paths_by_age: Array[String] = []
static var _sounds: Dictionary = {}  # path -> AudioStream, or null


# The typeface `style` gives headings, or null for the app's own. The app's fonts stand behind it, so a typeface
# with no Chinese or no symbols still shows them.
static func heading_font(style: JourneyStyle) -> Font:
	return _font_at(style.font_path) if style != null else null


# The typeface `style` gives story text, or null for the app's own: the heading typeface, where the journey's
# author also chose it for story text.
static func story_font(style: JourneyStyle) -> Font:
	return _font_at(style.story_font_path) if style != null else null


# Gives `control` the style's typeface for story text, when its author chose that: a storyboard's line, a
# description, a mini-game's intro and result, a character's line. Its size stays what it was, so the player's
# text size still holds. A player can keep story text in the app's font (OPTIONS → ACCESSIBILITY → STORY TEXT IN
# JOURNEY FONTS); the builder's previews pass `for_the_player` false, since they show the creator's choice.
static func give_story_font(
	control: Control, style: JourneyStyle, for_the_player: bool = true
) -> void:
	if for_the_player and not SettingsService.get_story_fonts():
		return
	var font: Font = story_font(style)
	if font != null:
		control.add_theme_font_override("font", font)


# The typeface in the file at `path`, read once and kept, or null for "" or a file that can't be read.
static func _font_at(path: String) -> Font:
	if path == "":
		return null
	if not _fonts.has(path):
		_keep(_fonts, _font_paths_by_age, path, _load_font(path))
	return _fonts[path]


# Keeps `loaded` as what the file at `path` holds, and lets go of the oldest once more than KEPT_FILES are kept.
static func _keep(
	kept: Dictionary, paths_by_age: Array[String], path: String, loaded: Variant
) -> void:
	kept[path] = loaded
	paths_by_age.append(path)
	while paths_by_age.size() > KEPT_FILES:
		kept.erase(paths_by_age.pop_front())


# Gives `control` (a label or a button) the style's typeface, when it has one. For headings: titles, names,
# buttons and callouts. Story text takes it only where the author chose that (give_story_font); hints and numbers
# always stay in the app's font, which is known to be readable.
static func give_heading_font(control: Control, style: JourneyStyle) -> void:
	var font: Font = heading_font(style)
	if font != null:
		control.add_theme_font_override("font", font)


# The picture `style` lays behind every panel, or null for none.
static func panel_picture(style: JourneyStyle) -> Texture2D:
	if style == null or style.picture_path == "":
		return null
	if not _pictures.has(style.picture_path):
		_keep(
			_pictures, _picture_paths_by_age, style.picture_path, _load_picture(style.picture_path)
		)
	return _pictures[style.picture_path]


# The recording at `path`, or null when there is none or it can't be read.
static func sound(path: String) -> AudioStream:
	if path == "":
		return null
	if not _sounds.has(path):
		_sounds[path] = JourneyAudio.load_from_file(path) if FileAccess.file_exists(path) else null
	return _sounds[path]


# Whether a typeface can be read from `path`: for the builder to say so before a save.
static func font_can_be_read(path: String) -> bool:
	return _load_font(path) != null


static func _load_font(path: String) -> Font:
	if not FileAccess.file_exists(path):
		return null
	var font: FontFile = FontFile.new()
	if font.load_dynamic_font(path) != OK:
		return null
	font.fallbacks = [ThemeDB.fallback_font]
	return font


static func _load_picture(path: String) -> Texture2D:
	if not FileAccess.file_exists(path):
		return null
	var image: Image = Image.load_from_file(path)
	return ImageTexture.create_from_image(image) if image != null else null
