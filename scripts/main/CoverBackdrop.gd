extends RefCounted

# A journey's cover as the backdrop of a screen: blurred past recognising and pulled to the app's purple, so
# words read on it. The main menu and the journey's page both sit on one, and each preloads this script.

const BLUR_PIXELS: int = 20  # the long side the cover is shrunk to, which is what blurs it
const SMOOTH_PIXELS: int = 256  # the long side it is scaled back up to before the screen stretches it
const TINT: Color = Color(0.55, 0.2, 0.85, 1.0)
const TINT_STRENGTH: float = 0.75  # 0 = the cover's own colours, 1 = purple only
const TINT_FLOOR: float = 0.3  # how light the purple is where the cover is black
const DIM: Color = Color(0.5, 0.5, 0.5, 1.0)


# A picture that fills its parent and holds a blurred cover. It starts hidden and lets the mouse through.
static func make_picture() -> TextureRect:
	var picture: TextureRect = TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	picture.modulate = DIM
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.visible = false
	return picture


# A copy of `cover` blurred past recognising: shrunk to a few pixels, tinted, then scaled back up smoothly.
static func blurred(cover: Image) -> Texture2D:
	var copy: Image = cover.duplicate()
	if copy.is_compressed():
		copy.decompress()
	var long_side: float = maxf(copy.get_width(), copy.get_height())
	var small: Vector2i = Vector2i((Vector2(copy.get_size()) * BLUR_PIXELS / long_side).ceil())
	var smooth: Vector2i = Vector2i((Vector2(copy.get_size()) * SMOOTH_PIXELS / long_side).ceil())
	copy.resize(small.x, small.y, Image.INTERPOLATE_LANCZOS)
	copy.convert(Image.FORMAT_RGBA8)
	for y: int in small.y:
		for x: int in small.x:
			copy.set_pixel(x, y, _pulled_to_purple(copy.get_pixel(x, y)))
	copy.resize(smooth.x, smooth.y, Image.INTERPOLATE_CUBIC)
	return ImageTexture.create_from_image(copy)


# `colour` moved most of the way to the app's purple, keeping how light or dark it was.
static func _pulled_to_purple(colour: Color) -> Color:
	var lightness: float = TINT_FLOOR + colour.get_luminance() * (1.0 - TINT_FLOOR)
	var purple: Color = Color(TINT.r * lightness, TINT.g * lightness, TINT.b * lightness, 1.0)
	return Color(colour.r, colour.g, colour.b, 1.0).lerp(purple, TINT_STRENGTH)
