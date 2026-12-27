class_name ShellGameView
extends TurnGameView

# Shell Game's play view: the marked card is shown, every card turns face down, they swap places, and the player picks
# one. The rules live in ShellGame, and the lamps, the meter and the ending in TurnGameView.
#
# A round's swaps are all drawn by the seeded game before the round is shown; this view only plays them back from the
# clock, so a slow frame can never change where a card ends up.
#
# Device (the owner's, 2026-11-16; MINIGAMES_DESIGN.md → "Device"): a slow full stroke while the marked card is
# shown, with one nod as it turns face down; a half stroke for each swap, at the swap's pace; a slow full stroke
# while the player picks. Sway and roll follow the marked card, roll the opposite way to sway: they lean to where
# the card is shown, go with it through every swap, and return to the centre once the cards stop. So a multi-axis
# device does say where the card went, by the owner's choice, but only while the cards move: the player still has
# to remember where it ended.

enum Step { SHOWING, TURNING_DOWN, SWAPPING, CHOOSING, PICKED }

const WATCHING_HALF_CYCLE_MS: int = 1400
# Sway and roll glide to the marked card as it is shown, and back to the centre once the cards stop.
const LEAN_TO_CARD_MS: int = 400
const LEAN_HOME_MS: int = 400
const TABLE_MIDDLE: float = 0.5  # as a share of the way along the table
const GO_KEYS: Array = [KEY_E, KEY_ENTER, KEY_KP_ENTER]
const TURN_DOWN_TICK_PITCH: float = 0.8
const SWAP_TICK_PITCH_LOW: float = 0.9
const SWAP_TICK_PITCH_HIGH: float = 1.5
const SELECT_TICK_PITCH: float = 1.3

var _step: int = Step.SHOWING
var _round_ms: float = 0.0  # since this round's marked card was shown
var _swaps_finished: int = 0
var _swap_sounded: int = -1  # the last swap whose tick has played
var _table: CardTable


func _build_stage() -> TurnStage:
	var shell_game: ShellGame = _game
	_table = CardTable.new()
	_table.card_count = shell_game.card_count
	return _table


func _hint_text() -> String:
	return "PICK WITH A CLICK, OR ← → AND E OR ENTER"


func _turn_moment(on_target: bool) -> String:
	return "right" if on_target else "wrong"


func _dead_on_word(_accuracy: float) -> String:
	return _word("right")


# ── One round ────────────────────────────────────────────────────────────────


func _begin_turn() -> void:
	super()
	# Nothing to answer until the cards stop, so auto-advance waits for the pick.
	waiting_changed.emit(false)


func _on_turn_starting() -> void:
	var shell_game: ShellGame = _game
	_step = Step.SHOWING
	_round_ms = 0.0
	_swaps_finished = 0
	_swap_sounded = -1
	_table.lay_out(shell_game.current_marked_start())
	_feedback.text = _word("watch")
	_device.hold(0, 100, WATCHING_HALF_CYCLE_MS)
	_device.move_axes(_lean_to_marked_card(), LEAN_TO_CARD_MS)


func _play_tick(delta: float) -> void:
	if _step == Step.CHOOSING or _step == Step.PICKED:
		return
	_round_ms += delta * 1000.0
	if _round_ms < ShellGame.SHOW_MS:
		return
	var turning_ms: float = _round_ms - ShellGame.SHOW_MS
	if turning_ms < ShellGame.TURN_DOWN_MS:
		if _step == Step.SHOWING:
			_begin_turning_down()
		_table.face_up = 1.0 - turning_ms / ShellGame.TURN_DOWN_MS
		return
	var shell_game: ShellGame = _game
	if _step != Step.SWAPPING:
		_begin_swapping(shell_game)
	_play_swaps(shell_game, turning_ms - ShellGame.TURN_DOWN_MS)


func _begin_turning_down() -> void:
	_step = Step.TURNING_DOWN
	UISound.dial_tick(TURN_DOWN_TICK_PITCH)
	_device.play_axis_moves(MiniGameAxes.WIN_NOD)


func _begin_swapping(shell_game: ShellGame) -> void:
	_step = Step.SWAPPING
	_table.face_up = 0.0
	_device.hold(0, 100, shell_game.current_swap_ms())


# Shows the round `swapping_ms` into its swaps: every swap already over is finished, and the one under way is part
# done.
func _play_swaps(shell_game: ShellGame, swapping_ms: float) -> void:
	var swaps: Array = shell_game.current_swaps()
	var swap_ms: int = shell_game.current_swap_ms()
	var reached: int = mini(floori(swapping_ms / swap_ms), swaps.size())
	while _swaps_finished < reached:
		_table.finish_swap(swaps[_swaps_finished])
		_swaps_finished += 1
	if reached >= swaps.size():
		_begin_choosing()
		return
	if _swap_sounded != reached:
		_swap_sounded = reached
		var through: float = float(reached) / swaps.size()
		UISound.wheel_tick(lerpf(SWAP_TICK_PITCH_LOW, SWAP_TICK_PITCH_HIGH, through))
	_table.swap = swaps[reached]
	_table.swap_progress = fmod(swapping_ms, swap_ms) / swap_ms


func _begin_choosing() -> void:
	_step = Step.CHOOSING
	_table.selected_slot = floori(_table.card_count / 2.0)
	_feedback.text = _word("choose")
	_device.hold(0, 100, WATCHING_HALF_CYCLE_MS)
	_device.move_axes(MiniGameAxes.card_follow(TABLE_MIDDLE), LEAN_HOME_MS)
	waiting_changed.emit(true)


# The player's one pick for the round: right or wrong, the round ends.
func _pick(slot: int) -> void:
	if not _is_choosing() or slot < 0 or slot >= _table.card_count:
		return
	var shell_game: ShellGame = _game
	_step = Step.PICKED
	var accuracy: float = shell_game.pick(slot)
	_table.show_pick(slot)
	_land_turn(accuracy, _word("wrong"), accuracy > 0.0)


func _is_choosing() -> bool:
	return _state == State.PLAYING and _step == Step.CHOOSING


# Sway and roll go with the marked card while the cards swap. Before and after, they are sent once to where they
# should rest, so they glide there.
func _follow_stage_on_device() -> void:
	if _state == State.PLAYING and _step == Step.SWAPPING:
		_device.follow_axes(_lean_to_marked_card())


func _lean_to_marked_card() -> Dictionary:
	return MiniGameAxes.card_follow(_table.marked_card_along_table())


# ── Input ────────────────────────────────────────────────────────────────────


# ← → move along the cards and E or Enter picks the one marked out. Returns whether it used the event.
func handle_input(event: InputEvent) -> bool:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return false
	if key.keycode in GO_KEYS:
		if _state == State.ENDING:
			_skip_ending()
		else:
			_pick(_table.selected_slot)
		return true
	if _is_choosing() and key.keycode in [KEY_LEFT, KEY_RIGHT]:
		_move_selection(-1 if key.keycode == KEY_LEFT else 1)
		return true
	return false


# A click on a card picks it, and the pointer over a card marks it out.
func handle_pointer(event: InputEvent) -> void:
	var mouse: InputEventMouse = event as InputEventMouse
	if mouse == null:
		return
	var on_table: Vector2 = _table.get_global_transform().affine_inverse() * mouse.global_position
	var slot: int = _table.slot_at(on_table)
	if event is InputEventMouseMotion:
		if _is_choosing() and slot >= 0:
			_table.selected_slot = slot
		return
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if _state == State.ENDING:
		_skip_ending()
	else:
		_pick(slot)


func _move_selection(by: int) -> void:
	var moved_to: int = clampi(_table.selected_slot + by, 0, _table.card_count - 1)
	if moved_to != _table.selected_slot:
		_table.selected_slot = moved_to
		UISound.dial_tick(SELECT_TICK_PITCH)


# The table: a row of cards. Face down they all look alike; face up, the marked card carries a diamond, so the mark
# is a shape and never a colour alone.
class CardTable:
	extends TurnStage

	const CARD_SIZE: Vector2 = Vector2(64.0, 92.0)
	const WIDEST_SLOT: float = 104.0
	# A swapping card leaves the row on an arc, higher the further it travels. The card from the lower slot takes
	# the upper arc and the other the lower, so the two always pass in plain sight.
	const ARC_HEIGHT: float = 30.0
	const ARC_HEIGHT_PER_EXTRA_SLOT: float = 7.0
	const TALLEST_ARC: float = 58.0  # the two ends of the longest table trading places
	const SHOW_SECS: float = 0.25
	const REVEAL_SECS: float = 0.25
	const THINNEST_DRAWN_SHARE: float = 0.03  # a card turning is edge-on, and not drawn, below this
	const CLICK_MARGIN: float = 6.0
	const BACK_INSET: float = 8.0
	const BACK_PATTERN_ALPHA: float = 0.4
	const MARK_RADIUS: float = 20.0
	const MARK_HOLE_RADIUS: float = 9.0
	const MISS_CROSS_SIZE: float = 12.0
	const POINTER_GAP: float = 8.0
	const POINTER_SIZE: float = 9.0
	const FLASH_ALPHA: float = 0.5

	var card_count: int = 3
	var marked_slot: int = 0  # where the marked card rests; a swap under way hasn't moved it yet
	var face_up: float = 0.0  # every card before the pick: 0 face down to 1 face up
	var swap: Array = []  # the pairs of slots trading places now (Vector2i each)
	var swap_progress: float = 0.0  # 0–1
	var selected_slot: int = -1  # the card the player would pick; -1 while there is nothing to pick
	var picked_slot: int = -1
	var reveal: float = 0.0  # the picked card and the marked card turning face up after the pick

	func _init() -> void:
		super()
		custom_minimum_size = Vector2(0.0, CARD_SIZE.y + 2.0 * TALLEST_ARC)

	# A new round: every card back in the row, turning up to show which is marked.
	func lay_out(marked: int) -> void:
		marked_slot = marked
		swap = []
		swap_progress = 0.0
		selected_slot = -1
		picked_slot = -1
		reveal = 0.0
		face_up = 0.0
		create_tween().tween_property(self, "face_up", 1.0, SHOW_SECS)

	# The swap under way is over: the cards rest in their new slots.
	func finish_swap(finished: Array) -> void:
		marked_slot = ShellGame.slot_after(marked_slot, finished)
		swap = []
		swap_progress = 0.0

	# The player picked `slot`: it turns up, and so does the marked card if that was somewhere else.
	func show_pick(slot: int) -> void:
		picked_slot = slot
		selected_slot = -1
		create_tween().tween_property(self, "reveal", 1.0, REVEAL_SECS)

	# Where the marked card is along the row, 0 at the left end to 1 at the right, wherever a swap has carried it
	# so far.
	func marked_card_along_table() -> float:
		var lands_in: int = ShellGame.slot_after(marked_slot, swap)
		var slot: float = lerpf(marked_slot, lands_in, _share_of_flight())
		return slot / maxi(1, card_count - 1)

	# How far along its path a swapping card is, 0-1: slow to leave and slow to land.
	func _share_of_flight() -> float:
		return 0.5 - 0.5 * cos(PI * swap_progress)

	# The slot whose resting card is under `point`, or -1.
	func slot_at(point: Vector2) -> int:
		for slot: int in card_count:
			var card: Rect2 = Rect2(_slot_centre(slot) - CARD_SIZE / 2.0, CARD_SIZE)
			if card.grow(CLICK_MARGIN).has_point(point):
				return slot
		return -1

	func impact_point() -> Vector2:
		return _slot_centre(picked_slot) if picked_slot >= 0 else size / 2.0

	func float_point() -> Vector2:
		return impact_point() - Vector2(0.0, CARD_SIZE.y / 2.0)

	func _slot_centre(slot: float) -> Vector2:
		var spacing: float = minf(size.x / card_count, WIDEST_SLOT)
		return Vector2(size.x / 2.0 + (slot - (card_count - 1) / 2.0) * spacing, size.y / 2.0)

	func _draw() -> void:
		# Resting cards first, so the ones in flight pass over them.
		for slot: int in card_count:
			if ShellGame.slot_after(slot, swap) == slot:
				_draw_card(_slot_centre(slot), slot)
		for pair: Vector2i in swap:
			_draw_card(_point_in_flight(pair.x, pair.y, -1.0), pair.x)
			_draw_card(_point_in_flight(pair.y, pair.x, 1.0), pair.y)
		draw_set_transform(Vector2(shake_x, 0.0))
		_draw_pointer()
		_draw_ripple()

	# Where the card flying from slot `from` to slot `to` is. `side` is -1 for the upper arc and 1 for the lower.
	func _point_in_flight(from: int, to: int, side: float) -> Vector2:
		var along: Vector2 = _slot_centre(lerpf(from, to, _share_of_flight()))
		var arc: float = ARC_HEIGHT + ARC_HEIGHT_PER_EXTRA_SLOT * (absi(to - from) - 1)
		return along + Vector2(0.0, side * minf(arc, TALLEST_ARC) * sin(PI * swap_progress))

	# The card that rests in `slot`, drawn at `centre`. A turning card narrows to its edge and widens again showing
	# its other side.
	func _draw_card(centre: Vector2, slot: int) -> void:
		var turned: float = _turned_up(slot)
		var width_share: float = absf(2.0 * turned - 1.0)
		if width_share < THINNEST_DRAWN_SHARE:
			return
		draw_set_transform(centre + Vector2(shake_x, 0.0), 0.0, Vector2(width_share, 1.0))
		var card: Rect2 = Rect2(-CARD_SIZE / 2.0, CARD_SIZE)
		if turned > 0.5:
			_draw_face(card, slot)
		else:
			_draw_back(card)

	# How far the card in `slot` has turned face up, 0–1. After the pick only the picked card and the marked card
	# turn up.
	func _turned_up(slot: int) -> float:
		if picked_slot < 0:
			return face_up
		return reveal if slot == picked_slot or slot == marked_slot else 0.0

	func _draw_back(card: Rect2) -> void:
		MiniGameDraw.slab(self, card, style.surface_card, style)
		draw_rect(card, accent, false, 2.0)
		var inner: Rect2 = card.grow(-BACK_INSET)
		var pattern: Color = Color(accent, BACK_PATTERN_ALPHA)
		draw_rect(inner, pattern, false, 1.5)
		draw_line(inner.position, inner.end, pattern, 1.5)
		draw_line(
			Vector2(inner.end.x, inner.position.y),
			Vector2(inner.position.x, inner.end.y),
			pattern,
			1.5
		)

	func _draw_face(card: Rect2, slot: int) -> void:
		MiniGameDraw.well(self, card, style)
		MiniGameDraw.well_edge(self, card, style)
		draw_rect(card, accent, false, 2.0)
		if slot == marked_slot:
			draw_colored_polygon(_diamond(MARK_RADIUS), accent)
			draw_colored_polygon(_diamond(MARK_HOLE_RADIUS), style.surface_deep)
			if slot == picked_slot and flash > 0.0:
				draw_rect(card, Color(Color.WHITE, flash * FLASH_ALPHA))
		elif slot == picked_slot:
			# A wrong pick: the card is bare, and crossed so it doesn't rest on the missing mark alone.
			var miss: Color = style.mark_colour(UITheme.DANGER)
			var down: Vector2 = Vector2(MISS_CROSS_SIZE, MISS_CROSS_SIZE)
			var up: Vector2 = Vector2(MISS_CROSS_SIZE, -MISS_CROSS_SIZE)
			draw_line(-down, down, miss, 3.0)
			draw_line(-up, up, miss, 3.0)

	func _diamond(radius: float) -> PackedVector2Array:
		return PackedVector2Array(
			[
				Vector2(0.0, -radius),
				Vector2(radius * 0.7, 0.0),
				Vector2(0.0, radius),
				Vector2(-radius * 0.7, 0.0),
			]
		)

	# Marks out the card the player would pick: a brighter outline and a pointer under it.
	func _draw_pointer() -> void:
		if selected_slot < 0:
			return
		var centre: Vector2 = _slot_centre(selected_slot)
		var colour: Color = style.mark_colour(Color.WHITE)
		draw_rect(Rect2(centre - CARD_SIZE / 2.0, CARD_SIZE).grow(3.0), colour, false, 2.0)
		var tip: Vector2 = centre + Vector2(0.0, CARD_SIZE.y / 2.0 + POINTER_GAP)
		draw_colored_polygon(
			PackedVector2Array(
				[
					tip,
					tip + Vector2(POINTER_SIZE, POINTER_SIZE * 1.4),
					tip + Vector2(-POINTER_SIZE, POINTER_SIZE * 1.4),
				]
			),
			colour
		)
