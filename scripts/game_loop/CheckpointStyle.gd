class_name CheckpointStyle
extends RefCounted

# How the checkpoint's card takes the journey's style (MiniGameStyle). MINIGAMES_DESIGN.md → "Journey style",
# step 4. The card is the app's shared modal, so it is built as ever and then dressed: its panel in the style's
# surface and frame, its title in the accent. GameLoop colours the card's words and buttons as it adds them.
# The app's own look is the modal as it was built.

const PAD_X: int = 28
const PAD_Y: int = 22


# The card's panel: the style's surface, border and frame, with the room the modal has always had.
static func card_box(style: MiniGameStyle) -> StyleBoxFlat:
	var box: StyleBoxFlat = MiniGamePanel.stylebox(style)
	box.content_margin_left = PAD_X
	box.content_margin_right = PAD_X
	box.content_margin_top = PAD_Y
	box.content_margin_bottom = PAD_Y
	return box


# Dresses the card `panel` and its `title` in `style`.
static func dress_card(panel: Control, title: Label, style: MiniGameStyle) -> void:
	if style.is_apps_own:
		return
	MiniGamePanel.dress(panel, card_box(style), style)
	title.add_theme_color_override("font_color", style.text_colour(style.accent))
	StyleFiles.give_heading_font(title, style)
