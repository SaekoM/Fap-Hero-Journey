extends GdUnitTestSuite
# MenuTips: every entry of a menu carries the description of the highlighted one.


func _menu_of(count: int) -> PopupMenu:
	var menu: PopupMenu = auto_free(PopupMenu.new())
	for index: int in count:
		menu.add_item("Entry %d" % index)
	return menu


func test_every_entry_describes_the_highlighted_one() -> void:
	var menu: PopupMenu = _menu_of(3)
	MenuTips.attach(menu, PackedStringArray(["first", "", "third"]))
	var follower: MenuTips = menu.get_node(MenuTips.NODE_NAME)
	menu.set_focused_item(2)
	follower.describe_highlighted_entry()
	for index: int in 3:
		assert_str(menu.get_item_tooltip(index)).is_equal("third")
	menu.set_focused_item(1)
	follower.describe_highlighted_entry()
	assert_str(menu.get_item_tooltip(0)).is_equal("")


func test_nothing_is_described_with_no_entry_highlighted() -> void:
	var menu: PopupMenu = _menu_of(2)
	MenuTips.attach(menu, PackedStringArray(["first", "second"]))
	assert_str(menu.get_item_tooltip(0)).is_equal("")
	assert_str(menu.get_item_tooltip(1)).is_equal("")


func test_attaching_again_replaces_the_descriptions() -> void:
	var menu: PopupMenu = _menu_of(1)
	MenuTips.attach(menu, PackedStringArray(["old"]))
	MenuTips.attach(menu, PackedStringArray(["new"]))
	menu.set_focused_item(0)
	(menu.get_node(MenuTips.NODE_NAME) as MenuTips).describe_highlighted_entry()
	assert_str(menu.get_item_tooltip(0)).is_equal("new")
