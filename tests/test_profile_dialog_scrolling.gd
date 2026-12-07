extends SceneTree

const TEST_PLAYER := "__ScrollDialogTestPlayer__"

var _tested := false
var _failed := 0

func _initialize() -> void:
	print("=== Running Profile Dialog Scrolling & Viewport Clamping Tests ===")
	process_frame.connect(_on_frame)

func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed += 1
		printerr("FAIL: " + msg)
	else:
		print("PASS: " + msg)

func _on_frame() -> void:
	if _tested:
		return
	_tested = true

	var players_menu_scene = load("res://UI/PlayersMenu/players_menu.tscn")
	_check(players_menu_scene != null, "players_menu.tscn loads")
	if players_menu_scene == null:
		quit(1)
		return

	var players_menu = players_menu_scene.instantiate()
	root.add_child(players_menu)
	await process_frame

	# 1. Verify Create Profile Dialog has a touch-enabled ScrollContainer
	var create_scroll: ScrollContainer = players_menu.create_profile_scroll
	_check(create_scroll != null, "create_profile_scroll exists")
	if create_scroll != null:
		_check(create_scroll.get_parent() == players_menu.create_profile_dialog, "create_profile_scroll is inside create_profile_dialog")
		_check(create_scroll.is_ancestor_of(players_menu.create_profile_content), "create_profile_content is inside create_profile_scroll")
		_check(create_scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "create_profile_scroll disables horizontal scroll")
		_check(create_scroll.follow_focus, "create_profile_scroll enables follow_focus")
		_check(create_scroll.get_node_or_null("TouchScrollHelper") != null, "create_profile_scroll has TouchScrollHelper attached")

	# 2. Verify Edit Profile Dialog has a touch-enabled ScrollContainer
	var edit_scroll: ScrollContainer = players_menu.edit_profile_scroll
	_check(edit_scroll != null, "edit_profile_scroll exists")
	if edit_scroll != null:
		_check(edit_scroll.get_parent() == players_menu.edit_profile_dialog, "edit_profile_scroll is inside edit_profile_dialog")
		_check(edit_scroll.is_ancestor_of(players_menu.edit_profile_content), "edit_profile_content is inside edit_profile_scroll")
		_check(edit_scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "edit_profile_scroll disables horizontal scroll")
		_check(edit_scroll.follow_focus, "edit_profile_scroll enables follow_focus")
		_check(edit_scroll.get_node_or_null("TouchScrollHelper") != null, "edit_profile_scroll has TouchScrollHelper attached")

	# 3. Open Create Profile Dialog and verify clamping & scroll reset
	if create_scroll != null:
		create_scroll.scroll_vertical = 120
	players_menu._open_create_profile_dialog()
	await process_frame

	var vp_size: Vector2 = players_menu.get_viewport().get_visible_rect().size
	var create_dlg: ConfirmationDialog = players_menu.create_profile_dialog
	_check(create_dlg.visible, "create_profile_dialog opens visibly")
	_check(create_dlg.size.y >= 400 and create_dlg.size.y <= int(ceil(vp_size.y)), "create_profile_dialog height (%d) is spacious and fits within viewport (%d)" % [create_dlg.size.y, int(vp_size.y)])
	_check(create_dlg.size.x >= 500 and create_dlg.size.x <= int(ceil(vp_size.x)), "create_profile_dialog width (%d) is spacious and fits within viewport (%d)" % [create_dlg.size.x, int(vp_size.x)])
	_check(create_dlg.get_ok_button() != null and create_dlg.get_ok_button().visible, "create_profile_dialog OK button is visible")
	if create_scroll != null:
		_check(create_scroll.scroll_vertical == 0, "create_profile_scroll resets to top on open")

	# 4. Verify player registration can complete via the Create Profile Dialog
	var mm = root.get_node("/root/MultiplayerManager")
	if not mm.get_registered_player(TEST_PLAYER).is_empty():
		mm.delete_player_permanently(TEST_PLAYER)
	players_menu.new_player_input.text = TEST_PLAYER
	create_dlg.confirmed.emit()
	await process_frame
	_check(not mm.get_registered_player(TEST_PLAYER).is_empty(), "New player registration completes via create_profile_dialog")
	create_dlg.hide()

	# 5. Open Edit Profile Dialog and verify clamping & scroll reset
	if edit_scroll != null:
		edit_scroll.scroll_vertical = 150
	players_menu._open_edit_profile_dialog(TEST_PLAYER)
	await process_frame

	var edit_dlg: ConfirmationDialog = players_menu.edit_profile_dialog
	_check(edit_dlg.visible, "edit_profile_dialog opens visibly")
	_check(edit_dlg.size.y >= 400 and edit_dlg.size.y <= int(ceil(vp_size.y)), "edit_profile_dialog height (%d) is spacious and fits within viewport (%d)" % [edit_dlg.size.y, int(vp_size.y)])
	_check(edit_dlg.size.x >= 500 and edit_dlg.size.x <= int(ceil(vp_size.x)), "edit_profile_dialog width (%d) is spacious and fits within viewport (%d)" % [edit_dlg.size.x, int(vp_size.x)])
	_check(edit_dlg.get_ok_button() != null and edit_dlg.get_ok_button().visible, "edit_profile_dialog OK button is visible")
	if edit_scroll != null:
		_check(edit_scroll.scroll_vertical == 0, "edit_profile_scroll resets to top on open")
	edit_dlg.hide()

	# Cleanup test player
	if not mm.get_registered_player(TEST_PLAYER).is_empty():
		mm.delete_player_permanently(TEST_PLAYER)
	players_menu.queue_free()
	await process_frame

	if _failed > 0:
		printerr("=== %d TEST(S) FAILED ===" % _failed)
		quit(1)
	else:
		print("=== ALL PROFILE DIALOG SCROLLING TESTS PASSED ===")
		quit(0)
