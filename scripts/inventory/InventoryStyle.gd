class_name InventoryStyle
extends RefCounted

# How the inventory takes the journey's style (MiniGameStyle). MINIGAMES_DESIGN.md → "Journey style", step 4.
#
# With no style the inventory is exactly as it has always been. Under a style it is still a drawer docked to the
# side of the screen, so it takes the style's colours and its rows take the frame's corners, but the drawer has
# no frame of its own. An item's class (buff, debuff, modifier) keeps its colour: that colour is what the class
# means, on its row's stripe and its tag.

const DRAWER_EDGE_WIDTH: int = 3
const DRAWER_PAD: int = 18
const ROW_STRIPE_WIDTH: int = 4


# The drawer: the style's surface, with its edge down the side that faces the screen.
static func drawer_box(style: MiniGameStyle, plain: StyleBoxFlat = null) -> StyleBoxFlat:
	if style.is_apps_own and plain != null:
		return plain
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(style.surface, 1.0)
	box.border_color = style.edge
	box.border_width_left = DRAWER_EDGE_WIDTH
	box.set_content_margin_all(DRAWER_PAD)
	return box


# An item's row: a card of the style, striped down its left in the colour of the item's class.
static func row_box(
	class_colour: Color, style: MiniGameStyle, plain: StyleBoxFlat = null
) -> StyleBoxFlat:
	if style.is_apps_own and plain != null:
		return plain
	var stripe: Color = MiniGameStyle.readable_on(
		class_colour, style.surface_card, UITheme.MIN_UI_CONTRAST
	)
	var box: StyleBoxFlat = MiniGamePanel.button_box(stripe, style.surface_card, style)
	box.set_border_width_all(1)
	box.border_width_left = ROW_STRIPE_WIDTH
	box.set_content_margin_all(0)
	return box
