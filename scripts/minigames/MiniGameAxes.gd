class_name MiniGameAxes
extends RefCounted

# What the secondary axes of a serial multi-axis device do during a mini-game: pure positions, in the 0-100 space
# scripts use, so the player's own axis limits still apply when they're sent (FunscriptPlayer.MoveGameAxis).
# A position dictionary reads {axis: position}. MINIGAMES_DESIGN.md → "Device on serial multi-axis".

const CENTRE: float = 50.0
const TWIST: String = "R0"
const ROLL: String = "R1"
const PITCH: String = "R2"
const SWAY: String = "L2"
const SURGE: String = "L1"

const DIAL_TWIST_REACH: float = 50.0
# The wheel's first turns are far quicker than a device should circle, so several of them make one circle.
const WHEEL_TURNS_PER_CIRCLE: float = 2.0
const WHEEL_TURNS_PER_TWIST: float = 4.0
const CIRCLE_REACH: float = 25.0
const WHEEL_TWIST_REACH: float = 40.0
# As shares of the wheel's rotation: the motion fades in to start from centre, and fades out to land there.
const WHEEL_FADE_IN_UNTIL: float = 0.3
const WHEEL_FADE_OUT_FROM: float = 0.8

# Stop the Bar's twist follows the needle; Hold & Release's tilt rises with the gauge; Push Your Luck's roll swings
# with the stack, gently when it's safe and widely near certain loss.
const NEEDLE_TWIST_REACH: float = 40.0
const GAUGE_TILT_REACH: float = 40.0
const STACK_ROLL_SAFE_REACH: float = 8.0
const STACK_ROLL_RISKY_REACH: float = 35.0

# Shell Game's sway and roll follow the marked card along the table: this far to either side at the table's ends.
const CARD_FOLLOW_REACH: float = 38.0

# The four places of a stroke that an axis going with it has a position for (MiniGameDevice.follow_stroke).
const STROKE_BOTTOM: String = "bottom"
const STROKE_RISING: String = "rising"  # halfway up
const STROKE_TOP: String = "top"
const STROKE_FALLING: String = "falling"  # halfway down
const STROKE_PLACES: Array[String] = [STROKE_BOTTOM, STROKE_RISING, STROKE_TOP, STROKE_FALLING]
# Red Light, Green Light's tilt and surge scoop with the stroke, this far either side of centre (the owner's number).
const SCOOP_REACH: float = 35.0

# Echo's twist flicks to one side on each beat, and to the other on the next.
const BEAT_FLICK_REACH: float = 30.0
const BEAT_FLICK_OUT_MS: int = 60
const BEAT_FLICK_BACK_MS: int = 90

# Memory Pairs leans toward the card just turned: sideways for its column and tilt for its row.
const GRID_LEAN_REACH: float = 30.0

# Slide Puzzle leans the way a tile slid, then comes back; solved, the twist sweeps from side to side.
const SLIDE_LEAN_REACH: float = 26.0
const SLIDE_LEAN_OUT_MS: int = 120
const SLIDE_LEAN_BACK_MS: int = 200
const SOLVED_SWEEP_REACH: float = 40.0
const SOLVED_SWEEP_STEP_MS: Array[int] = [180, 300, 180]

# One-off movements, as [{positions, ms}] steps: go to `positions` over `ms`, then the next step.
const NOD_REACH: float = 25.0
const NOD_DOWN_MS: int = 140
const NOD_BACK_MS: int = 240
const WIN_NOD: Array[Dictionary] = [
	{"positions": {PITCH: CENTRE + NOD_REACH}, "ms": NOD_DOWN_MS},
	{"positions": {PITCH: CENTRE}, "ms": NOD_BACK_MS},
]
const WRONG_TRY_JOLT_REACH: float = 28.0
const WRONG_TRY_JOLT_STEP_MS: Array[int] = [70, 80, 110]


# The twist for a dial reading. Dials wrap and a twist can't, so one full turn of the dial swings the twist to one
# side, across the centre to the other and back, with no jump where the numbers wrap. It only says where the dial
# is, never how close that is to the answer.
static func dial_twist(dial_position: int, dial_size: int) -> Dictionary:
	var turn_share: float = float(dial_position) / float(maxi(1, dial_size))
	return {TWIST: CENTRE + DIAL_TWIST_REACH * sin(TAU * turn_share)}


# Tilt circling with the spinning wheel, with the twist sweeping more slowly beneath it. `turns_so_far` is how far
# the wheel has turned this spin, and `progress` the same as a 0-1 share of the whole spin.
static func spinning_wheel(turns_so_far: float, progress: float) -> Dictionary:
	var strength: float = (
		smoothstep(0.0, WHEEL_FADE_IN_UNTIL, progress)
		* (1.0 - smoothstep(WHEEL_FADE_OUT_FROM, 1.0, progress))
	)
	var circle_angle: float = TAU * turns_so_far / WHEEL_TURNS_PER_CIRCLE
	var twist_angle: float = TAU * turns_so_far / WHEEL_TURNS_PER_TWIST
	return {
		PITCH: CENTRE + CIRCLE_REACH * strength * sin(circle_angle),
		ROLL: CENTRE + CIRCLE_REACH * strength * cos(circle_angle),
		TWIST: CENTRE + WHEEL_TWIST_REACH * strength * sin(twist_angle),
	}


# The twist for Stop the Bar's needle, `needle` 0 at the bar's left end to 1 at its right: one side to the other.
static func needle_twist(needle: float) -> Dictionary:
	return {TWIST: CENTRE + NEEDLE_TWIST_REACH * (2.0 * clampf(needle, 0.0, 1.0) - 1.0)}


# The tilt for Hold & Release's gauge, `level` 0 empty to 1 full: centred when empty, rising as it fills.
static func gauge_tilt(level: float) -> Dictionary:
	return {PITCH: CENTRE + GAUGE_TILT_REACH * clampf(level, 0.0, 1.0)}


# The roll for Push Your Luck's stack: `wave` is where the sway is in its swing, -1 to 1, and `risk` the risk on show,
# 0-1, which sets how wide it swings. It goes by the risk rather than how far the pieces move on screen, because a short
# stack barely moves there at all.
static func stack_roll(wave: float, risk: float) -> Dictionary:
	var reach: float = lerpf(STACK_ROLL_SAFE_REACH, STACK_ROLL_RISKY_REACH, clampf(risk, 0.0, 1.0))
	return {ROLL: CENTRE + reach * clampf(wave, -1.0, 1.0)}


# The lean toward Shell Game's marked card. `along_table` is where the card is, 0 at the table's left end to 1 at
# its right; the middle of the table is centred. Sway shifts toward the card and roll goes the opposite way along
# its own range (the owner's choice), so the two move together. A device without one of them does the other alone.
static func card_follow(along_table: float) -> Dictionary:
	var sway: float = sideways_position(
		CARD_FOLLOW_REACH * (2.0 * clampf(along_table, 0.0, 1.0) - 1.0)
	)
	return {SWAY: sway, ROLL: 2.0 * CENTRE - sway}


# Red Light, Green Light's scoop, as {place of the stroke: {axis: position}} (the owner's choice, 2026-11-18, after
# trying the surge straight with the stroke both ways). The tilt goes with the stroke: low at its bottom, high at its
# top. The surge goes round it: centred at both ends, furthest one way halfway down and furthest the other way
# halfway up, so with the stroke it traces a loop.
static func stroke_scoop() -> Dictionary:
	return {
		STROKE_BOTTOM: {PITCH: CENTRE - SCOOP_REACH, SURGE: CENTRE},
		STROKE_RISING: {PITCH: CENTRE, SURGE: CENTRE - SCOOP_REACH},
		STROKE_TOP: {PITCH: CENTRE + SCOOP_REACH, SURGE: CENTRE},
		STROKE_FALLING: {PITCH: CENTRE, SURGE: CENTRE + SCOOP_REACH},
	}


# The twist flick for beat number `beat` of an Echo rhythm, counted from 0: out to one side and back to centre,
# to alternate sides beat by beat. The player's own taps flick the same way.
static func beat_flick(beat: int) -> Array[Dictionary]:
	var side: float = 1.0 if beat % 2 == 0 else -1.0
	return [
		{"positions": {TWIST: CENTRE + side * BEAT_FLICK_REACH}, "ms": BEAT_FLICK_OUT_MS},
		{"positions": {TWIST: CENTRE}, "ms": BEAT_FLICK_BACK_MS},
	]


# The lean toward a place on Memory Pairs' grid, given as shares of its width and height: (0, 0) is the top left
# card and (1, 1) the bottom right. Sideways follows the column and the tilt the row, rising for the top row; the
# middle of the grid is centred.
static func grid_lean(column_share: float, row_share: float, has_sway: bool) -> Dictionary:
	var toward_right: float = 2.0 * clampf(column_share, 0.0, 1.0) - 1.0
	return {
		sideways_axis(has_sway): sideways_position(GRID_LEAN_REACH * toward_right),
		PITCH: CENTRE + GRID_LEAN_REACH * (1.0 - 2.0 * clampf(row_share, 0.0, 1.0)),
	}


# The lean for a Slide Puzzle tile that slid `direction` (a unit step, y down as on screen): sideways for left and
# right, tilt for up and down, rising for up; out and back to centre.
static func slide_lean(direction: Vector2i, has_sway: bool) -> Array[Dictionary]:
	var axis: String = PITCH
	var leaning: float = CENTRE - SLIDE_LEAN_REACH * direction.y
	if direction.x != 0:
		axis = sideways_axis(has_sway)
		leaning = sideways_position(SLIDE_LEAN_REACH * direction.x)
	return [
		{"positions": {axis: leaning}, "ms": SLIDE_LEAN_OUT_MS},
		{"positions": {axis: CENTRE}, "ms": SLIDE_LEAN_BACK_MS},
	]


# A solved Slide Puzzle: the twist sweeps to one side, across to the other and home, and then a nod.
static func solved_flourish() -> Array[Dictionary]:
	var steps: Array[Dictionary] = [
		{"positions": {TWIST: CENTRE + SOLVED_SWEEP_REACH}, "ms": SOLVED_SWEEP_STEP_MS[0]},
		{"positions": {TWIST: CENTRE - SOLVED_SWEEP_REACH}, "ms": SOLVED_SWEEP_STEP_MS[1]},
		{"positions": {TWIST: CENTRE}, "ms": SOLVED_SWEEP_STEP_MS[2]},
	]
	steps.append_array(WIN_NOD)
	return steps


# The axis a sideways movement goes to: sway, or roll on a device without it.
static func sideways_axis(has_sway: bool) -> String:
	return SWAY if has_sway else ROLL


# The sideways axis's position for a lean of `toward_right` toward the right of the screen, negative for the left.
# A device reads a position under the centre as the player's right (found on the owner's device, on sway), so the
# right of the screen is the low end of the axis.
static func sideways_position(toward_right: float) -> float:
	return CENTRE - toward_right


# A nod from wherever the tilt already is, ending back there: away from the nearer end, so it's never cut short.
static func nod_from(pitch: float) -> Array[Dictionary]:
	var nod_to: float = pitch + NOD_REACH if pitch <= CENTRE else pitch - NOD_REACH
	return [
		{"positions": {PITCH: nod_to}, "ms": NOD_DOWN_MS},
		{"positions": {PITCH: pitch}, "ms": NOD_BACK_MS},
	]


# How long a one-off movement takes to play.
static func moves_ms(steps: Array) -> int:
	var total: int = 0
	for step: Dictionary in steps:
		total += int(step["ms"])
	return total


# A short shake from side to side, on whichever sideways axis the device has: sway, or roll without it.
static func wrong_try_jolt(has_sway: bool) -> Array[Dictionary]:
	var axis: String = sideways_axis(has_sway)
	return [
		{"positions": {axis: CENTRE + WRONG_TRY_JOLT_REACH}, "ms": WRONG_TRY_JOLT_STEP_MS[0]},
		{"positions": {axis: CENTRE - WRONG_TRY_JOLT_REACH}, "ms": WRONG_TRY_JOLT_STEP_MS[1]},
		{"positions": {axis: CENTRE}, "ms": WRONG_TRY_JOLT_STEP_MS[2]},
	]
