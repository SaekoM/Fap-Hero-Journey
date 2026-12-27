extends Control

# ---------------------------------------------------------------------------
# Main.gd  –  Main menu controller
# The journey the player last played fills the screen with one big button (CONTINUE with a save,
# PLAY AGAIN without): a blurred copy of its cover is the backdrop and the cover itself sits whole on
# the right, so a small or square cover is never cropped or stretched. The five menu buttons are stops
# on a route along the bottom, and the gem mark sits on the stop in use. With nothing played yet, no
# cover, or the cover switched off in Options, the screen is plain. The boot animation plays over it
# once per launch.
# ---------------------------------------------------------------------------

const CATALOGUE_SCENE: String = "res://scenes/journey_select/JourneySelect.tscn"
# The catalogue's script, for its journey_to_open (it has no class name of its own).
const CoverBackdrop: GDScript = preload("res://scripts/main/CoverBackdrop.gd")
const BackdropMotion: GDScript = preload("res://scripts/main/BackdropMotion.gd")
const CatalogueScript = preload("res://scripts/journey_select/JourneySelect.gd")
const MARK_PATH: String = "res://assets/brand/gem_mark.png"
const TITLE_TEXT: String = "FAP HERO JOURNEY"

# Sizes are for a 1080-high window and scale with the window's height.
const DESIGN_HEIGHT: float = 1080.0
const UI_SCALE_MIN: float = 0.65
const UI_SCALE_MAX: float = 2.0
const SIDE_MARGIN_PART: float = 0.05  # left margin, as a part of the window's width
const HEADER_TOP: float = 56.0
const HEADER_MARK_SIZE: float = 52.0
const HEADER_GAP: float = 18.0
const FONT_SIZE_TITLE: float = 26.0
const TITLE_LETTER_SPACING: int = 6
const FONT_SIZE_EYEBROW: float = 17.0
const FONT_SIZE_FEATURE_NAME: float = 76.0
const FONT_SIZE_FEATURE_DETAIL: float = 22.0
const FONT_SIZE_FEATURE_BUTTON: float = 24.0
const FONT_SIZE_STOP: float = 26.0
const FONT_SIZE_TAGLINE: float = 13.0
const FEATURE_WIDTH_PART: float = 0.62
const FEATURE_WIDTH_PART_BESIDE_COVER: float = 0.5
const FEATURE_BOTTOM: float = 320.0  # the feature block's bottom edge, measured up from the window's bottom
const FEATURE_BUTTON_INK: Color = Color(0.10, 0.016, 0.125, 1.0)  # dark text on the amber button
const ROUTE_BASELINE: float = 170.0  # the route's height above the window's bottom
const STOP_LABEL_GAP: float = 46.0
const STOP_BUTTON_SIZE: Vector2 = Vector2(320, 58)
const STOP_REACH_ABOVE: float = 46.0  # a stop's button starts this far above the stop, so the gem's whole height can be pointed at
# The cover card: the box it is fitted into on the right, and its frame.
const CARD_WIDTH_PART: float = 0.36
const CARD_TOP: float = 150.0
const CARD_BOTTOM: float = 300.0  # the box's bottom edge, measured up from the window's bottom
const CARD_BORDER: float = 3.0
const CARD_GLOW: float = 28.0
# The backdrop is the cover shrunk to this many pixels on its long side and scaled back up, which
# blurs it past recognising. It is pulled most of the way to the app's purple, so every cover gives a
# backdrop of the same colour family and only the card shows the cover's own colours; then it is dimmed.
# Each stop: where it sits across the window, and how far below the route's baseline.
const STOP_X_PARTS: Array[float] = [0.17, 0.335, 0.5, 0.665, 0.83]
const STOP_DROPS: Array[float] = [0.0, 18.0, -4.0, 18.0, 0.0]
const ROUTE_ENTRY_DROP: float = 12.0
const ROUTE_EXIT_DROP: float = -34.0

const MENU_FADE_SECS: float = 0.4
const BLINK_INTERVAL: float = 0.85
const COVER_SHADE_STOPS: Dictionary = {0.0: 0.45, 0.4: 0.1, 0.72: 0.82, 1.0: 0.97}  # top to bottom: how dark

@onready var _bg: ColorRect = $Background

# Plays the boot animation only once per app session. Static, so it survives scene reloads but resets
# on app restart.
static var _boot_played: bool = false

var _last_played: Dictionary = {}
var _menu: Control = null  # everything the boot animation covers and the fade-in reveals
var _backdrop: TextureRect = null
var _card_frame: Panel = null
var _card: TextureRect = null
var _cover_size: Vector2 = Vector2.ZERO  # the shown cover's own size, to fit the card to
var _shade: TextureRect = null
var _glow: TextureRect = null
var _mark: TextureRect = null
var _title: Label = null
var _feature: VBoxContainer = null
var _eyebrow: Label = null
var _feature_name: Label = null
var _feature_detail: Label = null
var _feature_btn: Button = null
var _route: MenuRoute = null
var _tagline: Label = null
var _start_btn: Button = null
var _randomize_btn: Button = null
var _build_btn: Button = null
var _options_btn: Button = null
var _quit_btn: Button = null
var _stop_buttons: Array[Button] = []
var _stop_text_box: StyleBoxEmpty = StyleBoxEmpty.new()  # pushes a stop button's text down, under its stop
var _choice_in_use: Button = null  # the menu button that last took the focus

var _menu_ready: bool = false
var _blink_timer: float = 0.0
var _blink_visible: bool = true


func _ready() -> void:
	MusicService.play()
	_last_played = LastPlayed.read()
	_build_menu()
	_show_last_played()
	_connect_buttons()
	_setup_version_label()
	_check_for_update()
	resized.connect(_lay_out)
	_lay_out()
	if _boot_played:
		_menu_ready = true
		_focus_first_button()
	else:
		_boot_played = true
		_play_boot_then_show_menu()


func _process(delta: float) -> void:
	if not _menu_ready:
		return
	_blink_timer += delta
	if _blink_timer >= BLINK_INTERVAL:
		_blink_timer = 0.0
		_blink_visible = not _blink_visible
		_tagline.modulate.a = 1.0 if _blink_visible else 0.0


# ---------------------------------------------------------------------------
# Building the screen
# ---------------------------------------------------------------------------


func _build_menu() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.color = UITheme.BG

	_menu = Control.new()
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_menu)

	_backdrop = CoverBackdrop.make_picture()
	_shade = TextureRect.new()
	_shade.texture = _make_cover_shade()
	_glow = UITheme.make_backdrop_glow()
	_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shade.stretch_mode = TextureRect.STRETCH_SCALE
	for picture: TextureRect in [_glow, _backdrop, _shade]:
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.visible = false
		_menu.add_child(picture)
	# The backdrop moves slowly: its lights under the shade, so they dim towards the route as the cover
	# does, and its specks over it.
	var motion: Control = BackdropMotion.new()
	motion.drift(_backdrop, _glow)
	_menu.add_child(motion.lights)
	_menu.move_child(motion.lights, _shade.get_index())
	_menu.add_child(motion)

	_card_frame = Panel.new()
	_card = TextureRect.new()
	_card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_card.stretch_mode = TextureRect.STRETCH_SCALE
	for card_part: Control in [_card_frame, _card]:
		card_part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_part.visible = false
		_menu.add_child(card_part)

	_route = MenuRoute.new()
	_route.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(_route)

	_mark = TextureRect.new()
	if ResourceLoader.exists(MARK_PATH):
		_mark.texture = load(MARK_PATH)
	_mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(_mark)

	_title = _make_text(TITLE_TEXT, Color.WHITE)
	_title.add_theme_font_override(
		"font", BrandFont.of(BrandFont.WEIGHT_BOLD, TITLE_LETTER_SPACING)
	)
	_menu.add_child(_title)

	_build_feature_block()
	_build_stop_buttons()

	_tagline = _make_text("INSERT COCK TO CONTINUE", UITheme.PURPLE_BRIGHT)
	_tagline.add_theme_font_override("font", BrandFont.of(BrandFont.WEIGHT_BOLD, 3))
	_tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_menu.add_child(_tagline)


# The block above the route: a small heading, the journey's name, a line of detail and the big button.
# It hangs from its bottom edge, so a name that wraps onto two lines grows upwards.
func _build_feature_block() -> void:
	_feature = VBoxContainer.new()
	_feature.add_theme_constant_override("separation", 10)
	_feature.anchor_top = 1.0
	_feature.anchor_bottom = 1.0
	_feature.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_menu.add_child(_feature)

	_eyebrow = _make_text("", UITheme.AMBER)
	_eyebrow.add_theme_font_override("font", BrandFont.of(BrandFont.WEIGHT_BOLD, 4))
	_feature.add_child(_eyebrow)

	_feature_name = _make_text("", Color.WHITE)
	_feature_name.add_theme_font_override("font", BrandFont.of(BrandFont.WEIGHT_HEAVY))
	_feature_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feature_name.max_lines_visible = 2
	_feature.add_child(_feature_name)

	_feature_detail = _make_text("", UITheme.WHITE_SOFT)
	_feature_detail.add_theme_font_override("font", BrandFont.of(BrandFont.WEIGHT_BOLD))
	_feature_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feature.add_child(_feature_detail)

	_feature_btn = Button.new()
	_feature_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_feature.add_child(_feature_btn)


func _build_stop_buttons() -> void:
	_start_btn = _make_stop_button("START")
	_randomize_btn = _make_stop_button("RANDOMIZE")
	_build_btn = _make_stop_button("BUILD JOURNEY")
	_options_btn = _make_stop_button("OPTIONS")
	_quit_btn = _make_stop_button("QUIT")
	_stop_buttons = [_start_btn, _randomize_btn, _build_btn, _options_btn, _quit_btn]


# A menu button on the route: plain text under its stop, white while it has the focus. The button covers
# its stop as well as its text, so pointing at either one picks it.
func _make_stop_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.flat = true
	for box_name: String in ["normal", "hover", "pressed", "hover_pressed"]:
		btn.add_theme_stylebox_override(box_name, _stop_text_box)
	btn.add_theme_font_override("font", BrandFont.of(BrandFont.WEIGHT_BOLD, 3))
	btn.add_theme_color_override("font_color", UITheme.PURPLE_TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_focus_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", UITheme.AMBER)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_menu.add_child(btn)
	return btn


func _make_text(text: String, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


# Darkens the cover so the text over it reads: a little at the top, clear in the middle, near black
# behind the feature block and the route.
func _make_cover_shade() -> GradientTexture2D:
	var gradient: Gradient = Gradient.new()
	var offsets: PackedFloat32Array = PackedFloat32Array()
	var colors: PackedColorArray = PackedColorArray()
	for offset: float in COVER_SHADE_STOPS:
		offsets.append(offset)
		colors.append(Color(UITheme.BG.r, UITheme.BG.g, UITheme.BG.b, COVER_SHADE_STOPS[offset]))
	gradient.offsets = offsets
	gradient.colors = colors
	var shade: GradientTexture2D = GradientTexture2D.new()
	shade.gradient = gradient
	shade.fill_from = Vector2(0.5, 0.0)
	shade.fill_to = Vector2(0.5, 1.0)
	return shade


# ---------------------------------------------------------------------------
# The last-played journey
# ---------------------------------------------------------------------------


# Fills the feature block and the backdrop from the last-played journey, or with a welcome when
# there is none. The welcome has no big button: START on the route is the way in.
func _show_last_played() -> void:
	_feature_btn.visible = not _last_played.is_empty()
	if _last_played.is_empty():
		_eyebrow.text = "WELCOME"
		_feature_name.text = "Pick a journey"
		_feature_detail.text = "Open the catalogue, or let RANDOMIZE build a run from your own clips."
	else:
		var folder_name: String = str(_last_played.get("folder_name", ""))
		_feature_name.text = str(_last_played.get("title", ""))
		if JourneySaveService.has_save(folder_name):
			_eyebrow.text = "CONTINUE YOUR RUN"
			_feature_detail.text = _saved_run_text(folder_name)
			_feature_btn.text = "▶  CONTINUE"
		else:
			_eyebrow.text = "LAST PLAYED"
			_feature_detail.text = ""
			_feature_btn.text = "▶  PLAY AGAIN"
	_feature_detail.visible = _feature_detail.text != ""
	var cover: Image = _cover_to_show()
	var has_cover: bool = cover != null
	if has_cover:
		_cover_size = Vector2(cover.get_size())
		_card.texture = ImageTexture.create_from_image(cover)
		_backdrop.texture = CoverBackdrop.blurred(cover)
	for cover_part: Control in [_backdrop, _shade, _card_frame, _card]:
		cover_part.visible = has_cover
	_glow.visible = not has_cover


# "Round 7 · saved 5 weeks ago" for the journey's saved run.
func _saved_run_text(folder_name: String) -> String:
	var save: Dictionary = JourneySaveService.read_save(folder_name)
	var round_text: String = tr("Round %d") % maxi(1, int(save.get("rounds_entered", 1)))
	var saved_text: String = _time_since_text(JourneySaveService.get_save_timestamp(folder_name))
	if saved_text == "":
		return round_text
	return "%s  ·  %s" % [round_text, saved_text]


# "saved today", "saved yesterday", "saved 5 days ago", "saved 3 weeks ago" or "saved 4 months ago"
# for a save stamped `saved_at` (a date and time as the save file writes it); "" when it has no stamp.
func _time_since_text(saved_at: String) -> String:
	if saved_at.length() < 10:
		return ""
	var saved_day: int = Time.get_unix_time_from_datetime_string(saved_at.left(10))
	var today: int = Time.get_unix_time_from_datetime_string(Time.get_date_string_from_system())
	var days: int = maxi(0, roundi((today - saved_day) / 86400.0))
	if days == 0:
		return tr("saved today")
	if days == 1:
		return tr("saved yesterday")
	if days < 14:
		return tr("saved %d days ago") % days
	if days < 60:
		return tr("saved %d weeks ago") % (days / 7)
	return tr("saved %d months ago") % (days / 30)


# The last-played journey's cover, or null when there is none, it will not load, or the player has
# switched the cover off in Options.
func _cover_to_show() -> Image:
	if _last_played.is_empty() or not SettingsService.get_menu_cover_shown():
		return null
	var cover_path: String = str(_last_played.get("cover_path", ""))
	if cover_path == "" or not FileAccess.file_exists(cover_path):
		return null
	var image: Image = Image.load_from_file(cover_path)
	if image == null or image.is_empty():
		return null
	return image


func _on_feature_pressed() -> void:
	if not _last_played.is_empty():
		CatalogueScript.journey_to_open = str(_last_played.get("folder", ""))
	Transition.change_scene(CATALOGUE_SCENE)


# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------


func _ui_scale() -> float:
	return clampf(size.y / DESIGN_HEIGHT, UI_SCALE_MIN, UI_SCALE_MAX)


func _font_px(design_size: float) -> int:
	return maxi(9, roundi(design_size * _ui_scale()))


# Places and sizes everything for the window as it is now. Runs again whenever the window changes.
func _lay_out() -> void:
	var s: float = _ui_scale()
	var left: float = size.x * SIDE_MARGIN_PART

	_mark.position = Vector2(left, HEADER_TOP * s)
	_mark.size = Vector2.ONE * HEADER_MARK_SIZE * s
	_title.add_theme_font_size_override("font_size", _font_px(FONT_SIZE_TITLE))
	_title.reset_size()
	_title.position = Vector2(
		left + (HEADER_MARK_SIZE + HEADER_GAP) * s,
		HEADER_TOP * s + (HEADER_MARK_SIZE * s - _title.size.y) / 2.0
	)

	_eyebrow.add_theme_font_size_override("font_size", _font_px(FONT_SIZE_EYEBROW))
	_feature_name.add_theme_font_size_override("font_size", _font_px(FONT_SIZE_FEATURE_NAME))
	_feature_detail.add_theme_font_size_override("font_size", _font_px(FONT_SIZE_FEATURE_DETAIL))
	_style_feature_button(s)
	var feature_width_part: float = (
		FEATURE_WIDTH_PART_BESIDE_COVER if _card.visible else FEATURE_WIDTH_PART
	)
	_feature.offset_left = left
	_feature.offset_right = left + size.x * feature_width_part
	_feature.offset_top = -FEATURE_BOTTOM * s
	_feature.offset_bottom = -FEATURE_BOTTOM * s

	_tagline.add_theme_font_size_override("font_size", _font_px(FONT_SIZE_TAGLINE))
	_tagline.reset_size()
	_tagline.position = Vector2(
		size.x - left - _tagline.size.x,
		HEADER_TOP * s + (HEADER_MARK_SIZE * s - _tagline.size.y) / 2.0
	)

	_lay_out_cover_card(s, left)
	_lay_out_route(s)


# The big button: solid amber with dark text, so it reads as the thing to press. White ring in focus.
func _style_feature_button(s: float) -> void:
	_feature_btn.add_theme_font_override("font", BrandFont.of(BrandFont.WEIGHT_BOLD, 2))
	_feature_btn.add_theme_font_size_override("font_size", _font_px(FONT_SIZE_FEATURE_BUTTON))
	for color_name: String in [
		"font_color", "font_hover_color", "font_pressed_color", "font_focus_color"
	]:
		_feature_btn.add_theme_color_override(color_name, FEATURE_BUTTON_INK)
	var fills: Dictionary = {
		"normal": UITheme.AMBER,
		"hover": UITheme.AMBER.lightened(0.18),
		"pressed": UITheme.AMBER.darkened(0.15),
	}
	for state: String in fills:
		var box: StyleBoxFlat = StyleBoxFlat.new()
		box.bg_color = fills[state]
		box.set_corner_radius_all(UITheme.CORNER_RADIUS)
		box.content_margin_left = 38 * s
		box.content_margin_right = 38 * s
		box.content_margin_top = 18 * s
		box.content_margin_bottom = 18 * s
		_feature_btn.add_theme_stylebox_override(state, box)
	var ring: StyleBoxFlat = StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = Color.WHITE
	ring.set_border_width_all(maxi(2, roundi(3 * s)))
	ring.set_corner_radius_all(UITheme.CORNER_RADIUS + roundi(5 * s))
	ring.set_expand_margin_all(6 * s)
	_feature_btn.add_theme_stylebox_override("focus", ring)


# Fits the cover whole into its box on the right, against the right margin, and frames it.
func _lay_out_cover_card(s: float, side_margin: float) -> void:
	if not _card.visible or _cover_size.x <= 0.0 or _cover_size.y <= 0.0:
		return
	var box_size: Vector2 = Vector2(size.x * CARD_WIDTH_PART, size.y - (CARD_TOP + CARD_BOTTOM) * s)
	var fit: float = minf(box_size.x / _cover_size.x, box_size.y / _cover_size.y)
	_card.size = _cover_size * fit
	_card.position = Vector2(
		size.x - side_margin - _card.size.x, CARD_TOP * s + (box_size.y - _card.size.y) / 2.0
	)
	var border: float = CARD_BORDER * s
	_card_frame.position = _card.position - Vector2.ONE * border
	_card_frame.size = _card.size + Vector2.ONE * border * 2.0
	var frame: StyleBoxFlat = StyleBoxFlat.new()
	frame.bg_color = UITheme.PANEL_BG
	frame.border_color = UITheme.PURPLE_BRIGHT
	frame.set_border_width_all(maxi(1, roundi(border)))
	frame.shadow_color = Color(UITheme.MAGENTA.r, UITheme.MAGENTA.g, UITheme.MAGENTA.b, 0.35)
	frame.shadow_size = roundi(CARD_GLOW * s)
	_card_frame.add_theme_stylebox_override("panel", frame)


# Places the stops along the bottom, each button's text under its stop, and hands the route its path.
func _lay_out_route(s: float) -> void:
	var baseline: float = size.y - ROUTE_BASELINE * s
	var path: PackedVector2Array = PackedVector2Array()
	path.append(Vector2(-20.0, baseline + ROUTE_ENTRY_DROP * s))
	for index: int in _stop_buttons.size():
		var stop: Vector2 = Vector2(size.x * STOP_X_PARTS[index], baseline + STOP_DROPS[index] * s)
		path.append(stop)
		var btn: Button = _stop_buttons[index]
		btn.add_theme_font_size_override("font_size", _font_px(FONT_SIZE_STOP))
		btn.size = (
			Vector2(STOP_BUTTON_SIZE.x, STOP_REACH_ABOVE + STOP_LABEL_GAP + STOP_BUTTON_SIZE.y) * s
		)
		btn.position = Vector2(stop.x - btn.size.x / 2.0, stop.y - STOP_REACH_ABOVE * s)
	_stop_text_box.content_margin_top = (STOP_REACH_ABOVE + STOP_LABEL_GAP) * s
	path.append(Vector2(size.x + 20.0, baseline + ROUTE_EXIT_DROP * s))
	_route.show_route(path, s)


# ---------------------------------------------------------------------------
# Version label and update check
# ---------------------------------------------------------------------------


# Pins a subtle version label to the bottom-right corner. Read from
# project.godot (application/config/version) so it tracks the real build version.
# Added directly to the root, so it stays out of the menu's fade-in.
func _setup_version_label() -> void:
	var version: String = str(ProjectSettings.get_setting("application/config/version", ""))
	if version == "":
		return
	var ver_lbl: Label = Label.new()
	ver_lbl.text = "v" + version
	ver_lbl.add_theme_color_override("font_color", UITheme.PURPLE_TEXT)
	ver_lbl.add_theme_font_size_override("font_size", 12)
	ver_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Anchor to the bottom-right corner, growing up/left from it.
	ver_lbl.anchor_left = 1.0
	ver_lbl.anchor_top = 1.0
	ver_lbl.anchor_right = 1.0
	ver_lbl.anchor_bottom = 1.0
	ver_lbl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver_lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ver_lbl.offset_left = -160
	ver_lbl.offset_top = -30
	ver_lbl.offset_right = -14
	ver_lbl.offset_bottom = -10
	add_child(ver_lbl)


# ---------------------------------------------------------------------------
# Update check (Phase 1 — notify only)
# ---------------------------------------------------------------------------


# Best-effort GitHub release check (once per session — UpdateService caches the
# result). The banner appears only if a newer build exists; failures are silent.
# On returning to the menu, re-shows the banner from cache without re-checking.
func _check_for_update() -> void:
	if UpdateService.has_update():
		_show_update_banner(UpdateService.available_version)
	elif not UpdateService.checked() and SettingsService.get_update_check_enabled():
		UpdateService.update_available.connect(_on_update_available, CONNECT_ONE_SHOT)
		UpdateService.check_for_update()


func _on_update_available(latest_version: String, _release: Dictionary) -> void:
	_show_update_banner(latest_version)


# A subtle top-center banner; clicking opens the release page. (A later phase
# swaps the click for an in-app download.) Added to the root so it sits above the
# menu and outside its fade-in.
func _show_update_banner(latest_version: String) -> void:
	var banner: Button = Button.new()
	banner.text = tr("▲  UPDATE AVAILABLE  —  v%s") % latest_version
	banner.tooltip_text = "Opens the release page in your browser"
	banner.focus_mode = Control.FOCUS_NONE
	banner.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	banner.add_theme_color_override("font_hover_color", UITheme.WHITE_SOFT)
	banner.add_theme_font_size_override("font_size", 13)

	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(UITheme.MAGENTA.r, UITheme.MAGENTA.g, UITheme.MAGENTA.b, 0.18)
	s.border_color = UITheme.MAGENTA
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 1
	s.set_corner_radius_all(UITheme.CORNER_RADIUS)
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	banner.add_theme_stylebox_override("normal", s)
	var s_hover: StyleBoxFlat = s.duplicate()
	s_hover.bg_color = Color(UITheme.MAGENTA.r, UITheme.MAGENTA.g, UITheme.MAGENTA.b, 0.34)
	banner.add_theme_stylebox_override("hover", s_hover)
	banner.add_theme_stylebox_override("pressed", s_hover)
	banner.add_theme_stylebox_override("focus", UITheme.focus_ring_style())

	# Pinned to top-centre, sizing to its content.
	banner.anchor_left = 0.5
	banner.anchor_right = 0.5
	banner.anchor_top = 0.0
	banner.anchor_bottom = 0.0
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.offset_top = 18
	banner.pressed.connect(_open_update_modal)

	banner.modulate.a = 0.0
	add_child(banner)
	create_tween().tween_property(banner, "modulate:a", 1.0, 0.4)


# The update flow: download the platform build, verify, extract into a sibling
# folder, and reveal it. The running app is never overwritten — the user launches
# the new folder and deletes the old one.
func _open_update_modal() -> void:
	var parts: Dictionary = UITheme.build_centered_modal(
		"UPDATE  —  v%s" % UpdateService.available_version, UITheme.MAGENTA, Vector2i(580, 400)
	)
	var modal: Control = parts["modal"]
	var vbox: VBoxContainer = parts["vbox"]
	vbox.add_theme_constant_override("separation", 16)

	var status: Label = Label.new()
	status.text = "A newer version is available. It'll download and extract into a new folder next to your current install — then close this and run the new one."
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_color_override("font_color", UITheme.WHITE_SOFT)
	status.add_theme_font_size_override("font_size", 13)
	vbox.add_child(status)

	var bar: ProgressBar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 16)
	bar.min_value = 0
	bar.max_value = 100
	bar.value = 0
	bar.visible = false
	vbox.add_child(bar)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	vbox.add_child(btn_row)

	var dl_btn: Button = Button.new()
	dl_btn.text = "⬇  DOWNLOAD"
	var notes_btn: Button = Button.new()
	notes_btn.text = "RELEASE NOTES"
	var close_btn: Button = Button.new()
	close_btn.text = "CLOSE"
	for b: Button in [dl_btn, notes_btn, close_btn]:
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(150, 0)
		_style_button(b, UITheme.MAGENTA)
		btn_row.add_child(b)

	notes_btn.pressed.connect(func() -> void: OS.shell_open(UpdateService.release_url()))
	close_btn.pressed.connect(modal.queue_free)

	var on_progress: Callable = func(got: int, total: int) -> void:
		bar.visible = true
		if total > 0:
			bar.value = clampf(float(got) / float(total) * 100.0, 0.0, 100.0)
			status.text = tr("Downloading…  %d%%  (%.1f MB)") % [int(bar.value), got / 1048576.0]
		else:
			status.text = tr("Downloading…  %.1f MB") % (got / 1048576.0)

	var drop_progress: Callable = func() -> void:
		if UpdateService.download_progress.is_connected(on_progress):
			UpdateService.download_progress.disconnect(on_progress)

	var on_ready: Callable = func(folder: String) -> void:
		drop_progress.call()
		bar.value = 100
		status.text = (
			tr(
				"Update ready — its folder has been opened:\n%s\n\nClose this app and run the new version there, then delete the old folder."
			)
			% folder
		)
		dl_btn.visible = false
		close_btn.pressed.disconnect(modal.queue_free)
		close_btn.text = "QUIT"
		close_btn.pressed.connect(get_tree().quit)

	var on_failed: Callable = func(reason: String) -> void:
		drop_progress.call()
		bar.visible = false
		status.text = tr("Update failed: %s") % reason
		dl_btn.disabled = false
		notes_btn.disabled = false

	dl_btn.pressed.connect(
		func() -> void:
			dl_btn.disabled = true
			notes_btn.disabled = true
			bar.visible = true
			status.text = "Starting download…"
			UpdateService.download_progress.connect(on_progress)
			UpdateService.download_ready.connect(on_ready, CONNECT_ONE_SHOT)
			UpdateService.download_failed.connect(on_failed, CONNECT_ONE_SHOT)
			UpdateService.download_and_stage()
	)

	# Closing mid-download drops the progress hook (the download itself finishes
	# in the autoload regardless).
	modal.tree_exiting.connect(drop_progress)

	add_child(modal)


# ---------------------------------------------------------------------------
# Buttons, focus and the boot animation
# ---------------------------------------------------------------------------


func _connect_buttons() -> void:
	_feature_btn.pressed.connect(_on_feature_pressed)
	_start_btn.pressed.connect(_on_start_pressed)
	_randomize_btn.pressed.connect(_on_randomize_pressed)
	_build_btn.pressed.connect(_on_build_pressed)
	_options_btn.pressed.connect(_on_options_pressed)
	_quit_btn.pressed.connect(_on_quit_pressed)
	for index: int in _stop_buttons.size():
		var btn: Button = _stop_buttons[index]
		btn.focus_entered.connect(_on_stop_focused.bind(index))
		# Pointing at a stop moves the gem there, as the arrow keys do.
		btn.mouse_entered.connect(btn.grab_focus)
		btn.focus_neighbor_top = btn.get_path_to(_feature_btn)
		btn.focus_neighbor_bottom = btn.get_path_to(btn)
		var before: Button = _stop_buttons[posmod(index - 1, _stop_buttons.size())]
		var after: Button = _stop_buttons[posmod(index + 1, _stop_buttons.size())]
		btn.focus_neighbor_left = btn.get_path_to(before)
		btn.focus_neighbor_right = btn.get_path_to(after)
	_feature_btn.focus_neighbor_bottom = _feature_btn.get_path_to(_start_btn)
	_feature_btn.focus_entered.connect(_route.rest_gem.bind(true))
	_feature_btn.focus_entered.connect(_tick_for_choice.bind(_feature_btn))
	_feature_btn.mouse_entered.connect(_feature_btn.grab_focus)
	_feature_btn.focus_neighbor_top = _feature_btn.get_path_to(_feature_btn)
	_feature_btn.focus_neighbor_left = _feature_btn.get_path_to(_feature_btn)
	_feature_btn.focus_neighbor_right = _feature_btn.get_path_to(_feature_btn)


# The gem slides to the stop now in use, and ↓ from the big button will come back to this stop.
func _on_stop_focused(stop: int) -> void:
	_route.light_stop(stop)
	_feature_btn.focus_neighbor_bottom = _feature_btn.get_path_to(_stop_buttons[stop])
	_tick_for_choice(_stop_buttons[stop])


# A short tick each time the menu's choice moves to another button, by the pointer or by the keys. Silent
# while the boot animation plays, and when the button already in use takes the focus again.
func _tick_for_choice(choice: Button) -> void:
	if choice == _choice_in_use:
		return
	_choice_in_use = choice
	if _menu_ready:
		UISound.hover()


# The opening covers the menu and leads into it along the route; when it ends the menu takes the keyboard.
func _play_boot_then_show_menu() -> void:
	_menu.modulate.a = 0.0
	var boot: BootIntro = BootIntro.new()
	boot.ride_into(_route)
	boot.z_index = 10  # above the update banner, which may arrive while it plays
	add_child(boot)
	create_tween().tween_property(_menu, "modulate:a", 1.0, MENU_FADE_SECS)
	await boot.finished
	_menu_ready = true
	_focus_first_button()


# The keyboard starts on CONTINUE when a run can be resumed, so Enter goes straight back to it;
# otherwise on START. Deferred: on a return to the menu the scene is still entering the tree when
# _ready runs.
func _focus_first_button() -> void:
	var can_continue: bool = (
		not _last_played.is_empty()
		and JourneySaveService.has_save(str(_last_played.get("folder_name", "")))
	)
	# The button the menu opens on makes no tick: nothing has moved yet.
	_choice_in_use = _feature_btn if can_continue else _start_btn
	_choice_in_use.grab_focus.call_deferred()


# Kept for the update dialog's buttons.
func _style_button(btn: Button, accent: Color) -> void:
	UITheme.style_button(btn, accent, 20, 12, 17)


func _on_start_pressed() -> void:
	Transition.change_scene(CATALOGUE_SCENE)


func _on_randomize_pressed() -> void:
	Transition.change_scene("res://scenes/randomizer/Randomizer.tscn")


func _on_options_pressed() -> void:
	Transition.change_scene("res://scenes/options/Options.tscn")


func _on_build_pressed() -> void:
	JourneyBuilder.opened_from_the_catalogue = false
	Transition.change_scene("res://scenes/journey_builder/JourneyBuilder.tscn")


func _on_quit_pressed() -> void:
	get_tree().quit()
