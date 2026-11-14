class_name TokensStackArt
extends StackArt

# Plain tokens: the stack new games start with. They are no particular object, so they suit any journey, and each is a
# slab drawn from the shared shapes (MiniGameDraw), so the stack takes the material of the journey's style. Value
# tokens are the game's accent, every other one a shade darker so the layers can be counted. They slide apart and
# drop.

const WIDTH: float = 96.0
const HEIGHT: float = 14.0
const ALTERNATE_SHADE: float = 0.22
const SLIDE_REACH: float = 150.0
const FALL_DROP: float = 320.0
const SLIDE_SPIN: float = 0.9


func takes_style() -> bool:
	return true


func piece_width() -> float:
	return WIDTH


func piece_height() -> float:
	return HEIGHT


func draw_piece(
	stage: PushStackStage, index: int, kind: String, accent: Color, gold: float, opacity: float
) -> void:
	var plain: Color = accent if index % 2 == 0 else accent.darkened(ALTERNATE_SHADE)
	var body: Color = kind_colour(kind, plain).lerp(GOLD, gold)
	body.a = opacity
	MiniGameDraw.slab(stage, Rect2(-WIDTH / 2.0, 0.0, WIDTH, HEIGHT), body, stage.style)
	draw_emblem(stage, kind, opacity)


# Each token slides off to its own side, the higher ones furthest, turning a little as it goes.
func fall(index: int, count: int, progress: float) -> Vector3:
	var side: float = 1.0 if index % 2 == 0 else -1.0
	var height_share: float = float(index + 1) / count
	return Vector3(
		side * progress * SLIDE_REACH * height_share,
		progress * progress * FALL_DROP,
		side * progress * SLIDE_SPIN * height_share
	)


func play_fall_sound() -> void:
	UISound.stack_clatter()
