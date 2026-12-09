extends PanelContainer

signal selected

const CARD_MIN_WIDTH: int = 280
const CARD_MIN_HEIGHT: int = 360
const BORDER_WIDTH: int = 2
const CORNER_RADIUS: int = 8
const HOVER_SCALE: float = 1.03

# Difficulty pill colours come from the colour mode's difficulty scale: UITheme.difficulty_color.

# Accent palette for generated placeholders — picked deterministically per title
# so a cover-less journey always renders with the same colour.
const PLACEHOLDER_ACCENTS: Array = [
	UITheme.PURPLE_BRIGHT,
	UITheme.MAGENTA,
	UITheme.CYAN,
	UITheme.AMBER,
]

@onready var _vbox: VBoxContainer = $VBox
@onready var _cover: TextureRect = $VBox/CoverRect
@onready var _title: Label = $VBox/TitleLabel

# Footer line (round count + duration) built in _ready().
var _footer: Label = null

# Tag chip strip pinned to the cover bottom; shown only while hovered.
var _tag_overlay: Control = null

# Active hover scale tween, killed/replaced on each hover transition.
var _hover_tween: Tween = null


func _ready() -> void:
	custom_minimum_size = Vector2(CARD_MIN_WIDTH, CARD_MIN_HEIGHT)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP

	_cover.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cover.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cover.custom_minimum_size = Vector2.ZERO

	_title.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	_title.add_theme_font_size_override("font_size", 13)
	_title.uppercase = true
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_constant_override("margin_top", 8)

	# Footer — round count + total duration, below the title.
	_footer = Label.new()
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer.add_theme_color_override("font_color", UITheme.DARK_TEXT)
	_footer.add_theme_font_size_override("font_size", 11)
	_vbox.add_child(_footer)

	mouse_entered.connect(_on_hover_enter)
	mouse_exited.connect(_on_hover_exit)
	_set_style(false)


# A card that is not a journey: the slot at the end of the catalogue that leads somewhere new ones can
# be found. Built through the same card so it inherits the hover, the scale and the intro animation —
# it belongs in the grid, so it should behave like the things around it rather than be a button wearing
# a card's clothes.
#
# `glyph` stands in for the cover. No difficulty pill, no round count: it has neither, and inventing
# them would make it read as a journey you had somehow not installed.
func setup_link(title: String, subtitle: String, glyph: String, accent: Color) -> void:
	_title.text = title
	_footer.text = subtitle
	_footer.add_theme_color_override("font_color", accent)

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(accent.r, accent.g, accent.b, 0.07)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(bg)

	var mark: Label = Label.new()
	mark.text = glyph
	mark.add_theme_font_size_override("font_size", 84)
	mark.add_theme_color_override("font_color", Color(accent.r, accent.g, accent.b, 0.55))
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark.anchor_right = 1.0
	mark.anchor_bottom = 1.0
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(mark)

	_build_gradient_scrim()


# `parts` is how many journeys the card stands for: a series (a journey and its sequels) shows its first
# part, tagged with the count. `match_note` says which part matched the search or filters when it is not
# the one shown (JourneySeries.match_note), "" otherwise. `has_draft`: one of them has unsaved work kept
# as a draft (JourneyDraft), which the card says with a DRAFT pill.
func setup(
	journey: Dictionary,
	parts: int = 1,
	series_totals: Dictionary = {},
	match_note: String = "",
	has_draft: bool = false
) -> void:
	var title: String = journey.get("title", "Unknown")
	_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # shown as its author wrote it
	_title.text = title

	var cover_path: String = journey.get("cover_path", "")
	var img: Image = JourneyData.load_image_smart(cover_path)
	if img != null:
		_cover.texture = ImageTexture.create_from_image(img)
	else:
		_build_placeholder(title)

	# Cover overlays — built bottom-to-top: scrim, then difficulty pill, then tags.
	_build_gradient_scrim()
	_build_top_pills(str(journey.get("difficulty", "")), parts, match_note, has_draft)
	_build_tag_overlay(journey.get("tags", []))

	# A series' card shows the longest way through its parts (JourneySeries longest_route); a journey on
	# its own shows its own, which is the same thing.
	var round_count: int = journey.get("total_rounds", (journey.get("rounds", []) as Array).size())
	var total_secs: int = (journey.get("total_length_ms", 0) as int) / 1000
	if not series_totals.is_empty():
		round_count = int(series_totals.get("rounds", round_count))
		total_secs = int(series_totals.get("length_ms", 0)) / 1000
	_footer.text = (
		tr("%d %s  ·  %s")
		% [
			round_count,
			tr("ROUND") if round_count == 1 else tr("ROUNDS"),
			"~" + _format_duration(total_secs),  # expected runtime — an estimate (audit / content sum)
		]
	)


# A draft's card (JourneyDraft): work on a journey that has never been saved, so it has no rounds or length
# to show, and can't be played. `draft` is its summary; `difficulty` its difficulty's name; `cover_path`
# its cover when the file can be read, else "".
func setup_draft(draft: Dictionary, difficulty: String, cover_path: String) -> void:
	var title: String = str(draft.get("name", "")).strip_edges()
	if title == "":
		title = tr("Untitled draft")
	_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # shown as its author wrote it
	_title.text = title

	var img: Image = JourneyData.load_image_smart(cover_path) if cover_path != "" else null
	if img != null:
		_cover.texture = ImageTexture.create_from_image(img)
	else:
		_build_placeholder(title)

	_build_gradient_scrim()
	_build_top_pills(difficulty, 1, "", true)
	_build_tag_overlay(draft.get("tags", []))
	var node_count: int = int(draft.get("node_count", 0))
	_footer.text = (
		tr("%d %s  ·  EDITED %s")
		% [
			node_count,
			tr("NODE") if node_count == 1 else tr("NODES"),
			JourneyDraft.when_text(int(draft.get("saved_at", 0))),
		]
	)


# ── Intro animation ──────────────────────────────────────────────────────────


# Fades + scales the card in. `delay` staggers cards so the grid builds in.
func animate_in(delay: float) -> void:
	modulate.a = 0.0
	await get_tree().process_frame
	if not is_inside_tree():
		return
	pivot_offset = size / 2.0
	scale = Vector2(0.96, 0.96)
	var t: Tween = create_tween().set_parallel(true)
	t.tween_property(self, "modulate:a", 1.0, 0.20).set_delay(delay)
	(
		t
		. tween_property(self, "scale", Vector2.ONE, 0.26)
		. set_delay(delay)
		. set_ease(Tween.EASE_OUT)
		. set_trans(Tween.TRANS_CUBIC)
	)


# ── Cover overlays ───────────────────────────────────────────────────────────


# Faint accent-tinted fill + a large title initial, shown when a journey has
# no cover image so the slot never looks broken/empty.
func _build_placeholder(title: String) -> void:
	var accent: Color = PLACEHOLDER_ACCENTS[absi(title.hash()) % PLACEHOLDER_ACCENTS.size()]

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(accent.r, accent.g, accent.b, 0.07)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(bg)

	var glyph: Label = Label.new()
	glyph.text = title.substr(0, 1).to_upper() if title != "" else "?"
	glyph.add_theme_font_size_override("font_size", 84)
	glyph.add_theme_color_override("font_color", Color(accent.r, accent.g, accent.b, 0.5))
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.anchor_right = 1.0
	glyph.anchor_bottom = 1.0
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(glyph)


# Always-on transparent→dark gradient along the cover bottom — adds depth and
# keeps the hover tag chips legible against bright cover art.
func _build_gradient_scrim() -> void:
	var grad: Gradient = Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0))
	grad.set_color(1, Color(0, 0, 0, 0.55))

	var gtex: GradientTexture2D = GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill_from = Vector2(0, 0)
	gtex.fill_to = Vector2(0, 1)
	gtex.width = 4
	gtex.height = 64

	var scrim: TextureRect = TextureRect.new()
	scrim.texture = gtex
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.anchor_left = 0.0
	scrim.anchor_right = 1.0
	scrim.anchor_top = 1.0
	scrim.anchor_bottom = 1.0
	scrim.offset_top = -90
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(scrim)


# The pills along the cover's top-left corner: the colour-coded difficulty, then "3 PARTS" for a series.
func _build_top_pills(
	difficulty: String, parts: int, match_note: String = "", has_draft: bool = false
) -> void:
	if difficulty == "" and parts <= 1 and match_note == "" and not has_draft:
		return
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.position = Vector2(8, 8)
	if difficulty != "":
		var pill: Control = UITheme.make_tag_chip(difficulty, UITheme.difficulty_color(difficulty))
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(pill)
	if parts > 1:
		var parts_pill: Control = UITheme.make_tag_chip(tr("%d PARTS") % parts, UITheme.CYAN)
		parts_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(parts_pill)
	if match_note != "":
		var match_pill: Control = UITheme.make_tag_chip(match_note, UITheme.MAGENTA)
		match_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(match_pill)
	if has_draft:
		var draft_pill: Control = UITheme.make_tag_chip(tr("DRAFT"), UITheme.AMBER)
		draft_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(draft_pill)
	_cover.add_child(row)


# Hidden chip strip pinned to the cover bottom; revealed on hover.
func _build_tag_overlay(tag_ids: Array) -> void:
	if tag_ids.is_empty():
		return
	_tag_overlay = HFlowContainer.new()
	_tag_overlay.add_theme_constant_override("h_separation", 4)
	_tag_overlay.add_theme_constant_override("v_separation", 4)
	_tag_overlay.anchor_left = 0.0
	_tag_overlay.anchor_right = 1.0
	_tag_overlay.anchor_top = 1.0
	_tag_overlay.anchor_bottom = 1.0
	_tag_overlay.offset_left = 8
	_tag_overlay.offset_right = -8
	_tag_overlay.offset_top = -78
	_tag_overlay.offset_bottom = -8
	_tag_overlay.visible = false
	_tag_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for id: String in tag_ids:
		_tag_overlay.add_child(
			UITheme.make_tag_chip(TagRegistry.label_of(id), TagRegistry.color_of(id))
		)
	_cover.add_child(_tag_overlay)


# ── Styling / hover ──────────────────────────────────────────────────────────


func _set_style(hovered: bool) -> void:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = UITheme.PURPLE_DARK if hovered else UITheme.PANEL_BG
	s.border_color = UITheme.PURPLE_BRIGHT if hovered else UITheme.PURPLE_MID
	s.border_width_left = BORDER_WIDTH
	s.border_width_right = BORDER_WIDTH
	s.border_width_top = BORDER_WIDTH
	s.border_width_bottom = BORDER_WIDTH
	s.corner_radius_top_left = CORNER_RADIUS
	s.corner_radius_top_right = CORNER_RADIUS
	s.corner_radius_bottom_left = CORNER_RADIUS
	s.corner_radius_bottom_right = CORNER_RADIUS
	if hovered:
		s.shadow_color = Color(
			UITheme.PURPLE_BRIGHT.r, UITheme.PURPLE_BRIGHT.g, UITheme.PURPLE_BRIGHT.b, 0.5
		)
		s.shadow_size = 14
	# A small inset frames the cover so the rounded corners read as panel, not
	# square image corners poking through.
	s.content_margin_left = 5
	s.content_margin_right = 5
	s.content_margin_top = 5
	s.content_margin_bottom = 10
	add_theme_stylebox_override("panel", s)


func _on_hover_enter() -> void:
	_set_style(true)
	_title.add_theme_color_override("font_color", UITheme.PURPLE_BRIGHT)
	if _tag_overlay != null:
		_tag_overlay.visible = true
	z_index = 1
	pivot_offset = size / 2.0
	_animate_scale(Vector2(HOVER_SCALE, HOVER_SCALE))


func _on_hover_exit() -> void:
	_set_style(false)
	_title.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	if _tag_overlay != null:
		_tag_overlay.visible = false
	z_index = 0
	_animate_scale(Vector2.ONE)


func _animate_scale(target: Vector2) -> void:
	if _hover_tween != null and _hover_tween.is_running():
		_hover_tween.kill()
	_hover_tween = create_tween()
	_hover_tween.tween_property(self, "scale", target, 0.12).set_ease(Tween.EASE_OUT).set_trans(
		Tween.TRANS_CUBIC
	)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			selected.emit()


func _format_duration(total_seconds: int) -> String:
	var h: int = total_seconds / 3600
	var m: int = (total_seconds % 3600) / 60
	var s: int = total_seconds % 60
	if h > 0:
		return "%d:%02d:%02d" % [h, m, s]
	return "%d:%02d" % [m, s]
