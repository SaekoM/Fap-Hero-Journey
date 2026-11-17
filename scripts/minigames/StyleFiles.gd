class_name StyleFiles
extends RefCounted

# Loads the files a journey's style carries (MiniGameStyle): its typeface, its panel picture and its own sounds.
# Each is read once and kept, and each is optional: a file that is missing or can't be read is simply not there,
# and the app's own takes its place. MINIGAMES_DESIGN.md → "Journey style", step 8.

static var _fonts: Dictionary = {}  # path -> Font, or null for a file that couldn't be read
static var _pictures: Dictionary = {}  # path -> Texture2D, or null
static var _sounds: Dictionary = {}  # path -> AudioStream, or null


# The typeface `style` gives headings, or null for the app's own. The app's fonts stand behind it, so a typeface
# with no Chinese or no symbols still shows them.
static func heading_font(style: MiniGameStyle) -> Font:
	if style == null or style.font_path == "":
		return null
	if not _fonts.has(style.font_path):
		_fonts[style.font_path] = _load_font(style.font_path)
	return _fonts[style.font_path]


# Gives `control` (a label or a button) the style's typeface, when it has one. For headings only: titles, names,
# buttons and callouts. Running text, hints and numbers stay in the app's font, which is known to be readable.
static func give_heading_font(control: Control, style: MiniGameStyle) -> void:
	var font: Font = heading_font(style)
	if font != null:
		control.add_theme_font_override("font", font)


# The picture `style` lays behind every panel, or null for none.
static func panel_picture(style: MiniGameStyle) -> Texture2D:
	if style == null or style.picture_path == "":
		return null
	if not _pictures.has(style.picture_path):
		_pictures[style.picture_path] = _load_picture(style.picture_path)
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
