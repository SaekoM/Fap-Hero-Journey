extends GdUnitTestSuite

# The pictures a mini-game's creator gives it: how a definition holds them, how everything that moves a journey's
# files finds and rewrites them, the picker, and Memory Pairs' card faces.

const TEST_PICTURE: String = "user://fhj_test_card_face.png"


func _pairs_game(faces: Array) -> Dictionary:
	return MiniGameLibrary.normalize_definition(
		{"id": "mg_pairs", "kind": MemoryPairsGame.KIND, "faces": faces}
	)


func after_test() -> void:
	if FileAccess.file_exists(TEST_PICTURE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PICTURE))


# ── On the definition ────────────────────────────────────────────────────────


# The library rebuilds a definition key by key, so the pictures have to be listed there to survive a save.
func test_a_games_pictures_survive_the_library_without_blanks() -> void:
	var definition: Dictionary = _pairs_game(["a.png", "", "  ", "b.png"])
	assert_array(definition["faces"]).is_equal(["a.png", "b.png"])
	var reloaded: Dictionary = MiniGameLibrary.parse_library([definition])[0]
	assert_array(reloaded["faces"]).is_equal(["a.png", "b.png"])


func test_a_game_holds_no_more_pictures_than_it_has_faces() -> void:
	var many: Array = []
	for number: int in 20:
		many.append("face_%d.png" % number)
	assert_int((_pairs_game(many)["faces"] as Array).size()).is_equal(MemoryGlyphs.COUNT)


func test_a_game_with_no_pictures_of_its_own_holds_none() -> void:
	var safe: Dictionary = MiniGameLibrary.normalize_definition(
		{"kind": SafeCrackerGame.KIND, "faces": ["a.png"]}
	)
	assert_bool(safe.has("faces")).is_false()
	assert_array(MiniGameLibrary.image_paths(safe)).is_empty()
	assert_array(_pairs_game([])["faces"]).is_empty()


func test_every_picture_is_found_and_can_be_moved() -> void:
	var definition: Dictionary = _pairs_game(["a.png", "b.png", "gone.png"])
	assert_array(MiniGameLibrary.image_paths(definition)).is_equal(["a.png", "b.png", "gone.png"])
	var moved: Dictionary = MiniGameLibrary.with_image_paths(
		definition,
		func(path: String) -> String: return "" if path == "gone.png" else "media/" + path
	)
	# A picture given nowhere to go is dropped, and the original is left as it was.
	assert_array(moved["faces"]).is_equal(["media/a.png", "media/b.png"])
	assert_array(definition["faces"]).is_equal(["a.png", "b.png", "gone.png"])


# ── Everything that moves a journey's files ──────────────────────────────────


func test_a_loaded_journey_finds_a_games_pictures_in_its_own_folder() -> void:
	var saved: Dictionary = {"MiniGames": [_pairs_game(["media/game_mg_pairs_0.png"])]}
	var library: Array = JourneyScanner._journey_minigames_resolved(saved, "C:/journeys/vault")
	assert_array(library[0]["faces"]).is_equal(["C:/journeys/vault/media/game_mg_pairs_0.png"])


func test_a_renditions_own_game_finds_its_pictures_in_the_renditions_folder() -> void:
	var delta: Dictionary = {"minigames": [_pairs_game(["media/game_mg_pairs_0.png"])]}
	JourneyRendition.resolve_delta_paths(delta, "C:/journeys/vault_remix")
	assert_array(delta["minigames"][0]["faces"]).is_equal(
		["C:/journeys/vault_remix/media/game_mg_pairs_0.png"]
	)


func test_a_package_ships_a_games_pictures_as_the_creators_art() -> void:
	var saved: Dictionary = {"MiniGames": [_pairs_game(["media/game_mg_pairs_0.png"])]}
	var assets: Array = JourneyPackage.enumerate_assets(saved)
	assert_int(assets.size()).is_equal(1)
	assert_str(assets[0]["rel"]).is_equal("media/game_mg_pairs_0.png")
	assert_str(assets[0]["role"]).is_equal(JourneyPackage.ROLE_IMAGE)


# ── The picker ───────────────────────────────────────────────────────────────


func test_the_picker_adds_each_picture_once_until_it_is_full() -> void:
	var paths: Array = []
	var list: MiniGameImageList = auto_free(MiniGameImageList.new())
	add_child(list)
	list.setup(paths, 2, Callable(), func(index: int) -> String: return "PAIR %d" % (index + 1))
	var changes: Array[int] = [0]
	list.changed.connect(func() -> void: changes[0] += 1)
	assert_bool(list.add_picture("C:/art/one.png")).is_true()
	assert_bool(list.add_picture("C:/art/one.png")).is_false()  # already there
	assert_bool(list.add_picture("")).is_false()
	assert_bool(list.add_picture("C:/art/two.png")).is_true()
	assert_bool(list.add_picture("C:/art/three.png")).is_false()  # full
	assert_array(paths).is_equal(["C:/art/one.png", "C:/art/two.png"])
	assert_bool(list._upload.disabled).is_true()
	list._remove(0)
	assert_array(paths).is_equal(["C:/art/two.png"])
	assert_bool(list._upload.disabled).is_false()
	assert_int(changes[0]).is_equal(3)


func test_the_pickers_menu_offers_the_journeys_own_pictures() -> void:
	var paths: Array = []
	var list: MiniGameImageList = auto_free(MiniGameImageList.new())
	add_child(list)
	var from_journey: Callable = func() -> Array:
		return [{"label": "The cover", "path": "C:/art/cover.png"}]
	list.setup(paths, 3, from_journey, func(_index: int) -> String: return "")
	list._fill_journey_menu()
	list._on_journey_image_chosen(0)
	assert_array(paths).is_equal(["C:/art/cover.png"])


# ── Memory Pairs' faces ──────────────────────────────────────────────────────


func test_a_picture_is_cropped_from_its_middle_to_the_cards_shape() -> void:
	var wide: Rect2 = MiniGameDraw.centre_crop(Vector2(200.0, 100.0), Vector2(50.0, 50.0))
	assert_that(wide).is_equal(Rect2(50.0, 0.0, 100.0, 100.0))
	var tall: Rect2 = MiniGameDraw.centre_crop(Vector2(100.0, 200.0), Vector2(50.0, 50.0))
	assert_that(tall).is_equal(Rect2(0.0, 50.0, 100.0, 100.0))
	var same: Rect2 = MiniGameDraw.centre_crop(Vector2(120.0, 60.0), Vector2(40.0, 20.0))
	assert_that(same).is_equal(Rect2(0.0, 0.0, 120.0, 60.0))


# A picture that can't be loaded leaves its pair on the built-in shape, so the game is still playable.
func test_a_pair_keeps_its_shape_when_its_picture_cannot_be_loaded() -> void:
	var image: Image = Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	image.save_png(TEST_PICTURE)
	var pictures: Dictionary = MemoryPairsView.load_pictures(
		["C:/nowhere/missing.png", TEST_PICTURE]
	)
	assert_bool(pictures.has(0)).is_false()
	assert_bool(pictures.has(1)).is_true()
	assert_that((pictures[1] as Texture2D).get_size()).is_equal(Vector2(8.0, 8.0))
