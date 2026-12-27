class_name MapSample
extends StyleSampleBase

# A small picture of the journey map in a journey's style, for the style editor: its panel, a few nodes of
# different kinds joined by paths, one not yet reached, and the mark that shows where the player is (MapStyle).

const VEIL: Color = Color(0.0, 0.0, 0.0, 1.0)
const PANEL_MARGIN: float = 6.0
const NODE_SIZE: Vector2 = Vector2(104.0, 44.0)
const NAME_FONT_SIZE: int = 11
const KIND_FONT_SIZE: int = 9
const PATH_WIDTH: float = 2.0
const MARKER_RADIUS: float = 6.0
const TITLE_AT: Vector2 = Vector2(26.0, 16.0)
# Each node: where its centre is, as shares of the panel; its kind's colour and name; its own name.
const NODES: Array[Dictionary] = [
	{"at": Vector2(0.16, 0.42), "kind": "ROUND", "name": "THE GATE"},
	{"at": Vector2(0.42, 0.42), "kind": "FORK", "name": "CROSSROADS"},
	{"at": Vector2(0.70, 0.26), "kind": "SHOP", "name": "THE STALL"},
	{"at": Vector2(0.70, 0.64), "kind": "BOSS", "name": "THE WARDEN"},
]
# A node the player hasn't reached, off the last of those.
const FOGGED_AT: Vector2 = Vector2(0.90, 0.64)
# The paths, as [from, to, whether it leaves a fork], by place in NODES.
const PATHS: Array[Array] = [[0, 1, false], [1, 2, true], [1, 3, true]]
# The node the player is on.
const PLAYER_ON: int = 1
# Where the same nodes sit when the picture is a run's route on the end screen (as_a_route): top to bottom,
# to suit that pane, which is narrow and tall.
const ROUTE_AT: Array[Vector2] = [
	Vector2(0.50, 0.18), Vector2(0.50, 0.46), Vector2(0.27, 0.76), Vector2(0.73, 0.76)
]

# Set before show_style to draw the end screen's route pane instead of the map screen: the same nodes and
# paths with nothing around them. The map's panel, its title, the node not yet reached and the player's
# mark belong to the map screen, and the end screen's pane is the box.
var as_a_route: bool = false


static func kind_colour(kind: String) -> Color:
	match kind:
		"FORK":
			return UITheme.CYAN
		"SHOP":
			return UITheme.AMBER
		"BOSS":
			return UITheme.DANGER
	return UITheme.PURPLE_BRIGHT


func _panel_rect() -> Rect2:
	return Rect2(Vector2.ZERO, size).grow(0.0 if as_a_route else -PANEL_MARGIN)


# Where node `index` of NODES has its centre, as shares of the panel.
func _node_at(index: int) -> Vector2:
	return ROUTE_AT[index] if as_a_route else NODES[index]["at"]


func _centre_of(share: Vector2) -> Vector2:
	var panel: Rect2 = _panel_rect()
	return panel.position + share * panel.size


func _draw() -> void:
	if not as_a_route:
		_draw_the_map_panel()
	for path: Array in PATHS:
		var plain: Color = UITheme.FORK_EDGE if path[2] else UITheme.EDGE
		draw_line(
			_centre_of(_node_at(path[0])),
			_centre_of(_node_at(path[1])),
			MapStyle.path_colour(plain, _style),
			PATH_WIDTH,
			true
		)
	if as_a_route:
		return
	draw_line(
		_centre_of(NODES[-1]["at"]),
		_centre_of(FOGGED_AT),
		MapStyle.path_colour(UITheme.EDGE, _style),
		PATH_WIDTH,
		true
	)


func _draw_the_map_panel() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), VEIL)
	var panel: Rect2 = _panel_rect()
	draw_style_box(MapStyle.panel_box(_style), panel)
	draw_set_transform(panel.position)
	StylePanel.draw_picture_in(self, StylePanel.picture_area(panel.size, _style), _style)
	StylePanel.draw_frame_in(self, panel.size, _style)
	draw_set_transform(Vector2.ZERO)


func _build(root: Control) -> void:
	# The nodes are placed once the preview has a size to place them in.
	if not resized.is_connected(_place_nodes):
		resized.connect(_place_nodes)
	for index: int in NODES.size():
		root.add_child(_make_node(NODES[index], _node_at(index)))
	if not as_a_route:
		_build_the_map_screens_own(root)
	_place_nodes()


# What only the map screen shows: its title, a node not yet reached, and the mark on the player's node.
func _build_the_map_screens_own(root: Control) -> void:
	var title: Label = _label(
		"◇  JOURNEY MAP", HudStyle.on_plate(_style.accent, _style), NAME_FONT_SIZE + 2, true
	)
	title.position = TITLE_AT
	root.add_child(title)
	var fogged: PanelContainer = PanelContainer.new()
	fogged.add_theme_stylebox_override("panel", MapStyle.fog_box(_style))
	fogged.custom_minimum_size = NODE_SIZE * Vector2(0.5, 1.0)
	fogged.set_meta("at", FOGGED_AT)
	var unknown: Label = _label("?", _style.text_dim, NAME_FONT_SIZE + 6)
	unknown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fogged.add_child(unknown)
	root.add_child(fogged)
	var marker: Panel = Panel.new()
	marker.name = "Marker"
	marker.custom_minimum_size = Vector2(MARKER_RADIUS, MARKER_RADIUS) * 2.0
	var dot: StyleBoxFlat = StyleBoxFlat.new()
	dot.bg_color = MapStyle.marker_colour(_style)
	dot.set_corner_radius_all(int(MARKER_RADIUS))
	marker.add_theme_stylebox_override("panel", dot)
	marker.set_meta("at", NODES[PLAYER_ON]["at"])
	marker.set_meta("lift", NODE_SIZE.y / 2.0 + MARKER_RADIUS + 3.0)
	root.add_child(marker)


func _make_node(node: Dictionary, at: Vector2) -> PanelContainer:
	var kind: Color = kind_colour(node["kind"])
	var card: PanelContainer = PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", MapStyle.node_box(kind, node == NODES[0], _style))
	card.custom_minimum_size = NODE_SIZE
	card.set_meta("at", at)
	var words: VBoxContainer = VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	card.add_child(words)
	for line: Array in [
		[node["kind"], MapStyle.on_node(kind, _style), KIND_FONT_SIZE],
		[node["name"], MapStyle.on_node(_style.text, _style), NAME_FONT_SIZE],
	]:
		var label: Label = _label(line[0], line[1], line[2])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		words.add_child(label)
	return card


# Puts each node, the fogged one and the marker where its "at" says, centred on that point.
func _place_nodes() -> void:
	if _content == null:
		return
	for child: Node in _content.get_children():
		var placed: Control = child as Control
		if placed == null or not placed.has_meta("at"):
			continue
		var centre: Vector2 = _centre_of(placed.get_meta("at"))
		centre.y -= float(placed.get_meta("lift", 0.0))
		placed.size = placed.custom_minimum_size
		placed.position = centre - placed.custom_minimum_size / 2.0
	queue_redraw()
