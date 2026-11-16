class_name ColumnGaugeArt
extends VerticalGaugeArt

# A plain column: the container new games start with. It is no particular object, so it suits any journey, and it is
# drawn from the shared shapes (MiniGameDraw), so it takes the material of the journey's style. A well, a slab that
# rises in it, and a line at the level. Overfilled, it flashes and its outline swells away.

const FAIL_FLASH_ALPHA: float = 0.6
const FAIL_OUTLINE_SWELL: float = 14.0
const FAIL_OUTLINE_WIDTH: float = 3.0


func takes_style() -> bool:
	return true


func _is_liquid() -> bool:
	return false


# What flies out when it overfills, in the style's own particles.
func spray_colour(stage: HoldGaugeStage) -> Color:
	return _danger_colour(stage)


func _fill_colour(stage: HoldGaugeStage) -> Color:
	return _danger_colour(stage) if stage.is_over() else stage.accent


func _danger_colour(stage: HoldGaugeStage) -> Color:
	return stage.style.mark_colour(UITheme.DANGER)


func _tick_colour(stage: HoldGaugeStage) -> Color:
	return Color(stage.style.text_dim, TICK_ALPHA)


# White on a dark surface; darkened on a light one, where white lines and arrows would vanish.
func _light_colour(stage: HoldGaugeStage) -> Color:
	return stage.style.mark_colour(Color.WHITE)


# The whole column, level 0 at its bottom edge and level 1 at its top.
func _column(centre_x: float) -> Rect2:
	var half_width: float = _half_width_at(0.0)
	return Rect2(centre_x - half_width, _top_y(), half_width * 2.0, _bottom_y() - _top_y())


func _draw_back(stage: HoldGaugeStage, centre_x: float) -> void:
	MiniGameDraw.well(stage, _column(centre_x), stage.style)


func _draw_fill(stage: HoldGaugeStage, centre_x: float) -> void:
	if stage.level <= 0.0:
		return
	var column: Rect2 = _column(centre_x)
	var level_y: float = _y_of(stage.level)
	var filled: Rect2 = Rect2(column.position.x, level_y, column.size.x, column.end.y - level_y)
	MiniGameDraw.slab(stage, filled, _fill_colour(stage), stage.style)
	stage.draw_line(
		Vector2(column.position.x, level_y),
		Vector2(column.end.x, level_y),
		_light_colour(stage),
		SURFACE_WIDTH + SLAM_EXTRA_WIDTH * stage.slam
	)


func _draw_shell(stage: HoldGaugeStage, centre_x: float) -> void:
	MiniGameDraw.well_edge(stage, _column(centre_x), stage.style)


func _draw_failure(stage: HoldGaugeStage, centre_x: float) -> void:
	var fading: float = 1.0 - stage.burst
	var danger: Color = _danger_colour(stage)
	var column: Rect2 = _column(centre_x)
	stage.draw_rect(column, Color(danger, FAIL_FLASH_ALPHA * fading))
	stage.draw_rect(
		column.grow(FAIL_OUTLINE_SWELL * stage.burst),
		Color(danger, fading),
		false,
		FAIL_OUTLINE_WIDTH
	)
