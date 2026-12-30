class_name MenuTips
extends Node
# Hover descriptions for the entries of a menu that is long enough to scroll.
#
# Godot's own per-entry tooltips look the entry up without counting how far the list has scrolled, so
# a scrolled menu describes an entry further down than the one under the pointer. The highlight is
# right, though, so this follows the highlighted entry and gives every entry that one's description:
# whichever entry Godot looks up, it finds the words for the one the pointer is on.

const NODE_NAME: String = "MenuTips"
const NOTHING_SHOWN: int = -2

var _menu: PopupMenu = null
var _tips: PackedStringArray = []
var _described: int = NOTHING_SHOWN


# Gives `menu` a description per entry: `tips[i]` belongs to the entry at index i ("" for none).
static func attach(menu: PopupMenu, tips: PackedStringArray) -> void:
	var follower: MenuTips = menu.get_node_or_null(NODE_NAME)
	if follower == null:
		follower = MenuTips.new()
		follower.name = NODE_NAME
		follower._menu = menu
		menu.add_child(follower, false, Node.INTERNAL_MODE_BACK)
	follower._tips = tips
	follower._described = NOTHING_SHOWN
	follower.describe_highlighted_entry()


func _process(_delta: float) -> void:
	if _menu.visible:
		describe_highlighted_entry()


func describe_highlighted_entry() -> void:
	var highlighted: int = _menu.get_focused_item()
	if highlighted == _described:
		return
	_described = highlighted
	var tip: String = _tips[highlighted] if highlighted >= 0 and highlighted < _tips.size() else ""
	for index: int in _menu.item_count:
		_menu.set_item_tooltip(index, tip)
