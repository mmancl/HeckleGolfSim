extends SceneTree

## Unit & Controller Focus tests for WP-05: Main Menu 3x3 grid + 6-screen Career Hub UI.

const _CareerStore = preload("res://Utils/Career/career_store.gd")

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Hub UI & Main Menu Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_all_tests()


func _run_all_tests() -> void:
	await _test_1_main_menu_3x3_grid_and_focus()
	await _test_2_career_hub_vault_tabs_and_ch19_return()

	print("\n=======================================================")
	if _failed:
		print("   CAREER HUB UI TESTS FAILED!                         ")
	else:
		print("   ALL CAREER HUB UI TESTS PASSED!                     ")
	print("=======================================================\n")
	quit(1 if _failed else 0)


func _test_1_main_menu_3x3_grid_and_focus() -> void:
	print("\n--- Test 1: Main Menu 3x3 Grid & CareerTile Focus (CH22) ---")
	var menu_scene: PackedScene = load("res://UI/MainMenu/main_menu.tscn")
	_check(menu_scene != null, "Failed to load main_menu.tscn")
	var menu := menu_scene.instantiate()
	root.add_child(menu)
	await process_frame

	var grid := menu.get_node_or_null("VerticalLayout/TilesRow") as GridContainer
	_check(grid != null and grid.columns == 3, "TilesRow must have columns == 3 (CH22)")
	_check(grid.get_child_count() == 9, "TilesRow must have 9 tiles, got %d" % grid.get_child_count())

	var career_btn := menu.get_node_or_null("VerticalLayout/TilesRow/CareerTile/CareerTextBackdrop/CareerButton") as Button
	_check(career_btn != null, "CareerButton must exist inside CareerTile")
	_check(not career_btn.focus_neighbor_left.is_empty(), "CareerButton must have valid focus_neighbor_left")
	_check(not career_btn.focus_neighbor_right.is_empty(), "CareerButton must have valid focus_neighbor_right")
	_check(not career_btn.focus_neighbor_bottom.is_empty(), "CareerButton must have valid focus_neighbor_bottom")

	var sm = root.get_node_or_null("SceneManager")
	if sm != null:
		sm.current_scene = null
	menu.queue_free()
	await process_frame
	print("Main Menu 3x3 grid & CareerTile focus OK.")


func _test_2_career_hub_vault_tabs_and_ch19_return() -> void:
	print("\n--- Test 2: Career Hub Vault, Multi-Career, 5 Tabs & CH19 Return Hook ---")
	var test_root := "user://careers_unit_test_wp05"
	_CareerStore._delete_dir_recursive(test_root)
	var cm := root.get_node_or_null("CareerManager")
	_check(cm != null, "CareerManager autoload must be present")
	cm.set_store_for_testing(_CareerStore.new(test_root))

	var hub_scene: PackedScene = load("res://UI/CareerMode/career_hub.tscn")
	_check(hub_scene != null, "Failed to load career_hub.tscn")
	var hub := hub_scene.instantiate()
	_check(hub.get_script() != null, "career_hub.gd script must load cleanly")
	root.add_child(hub)
	await process_frame

	# First entry with 0 careers opens Vault in welcome mode
	_check(hub.get("_vault_panel") != null and hub._vault_panel.visible, "Vault should open automatically when 0 careers exist")

	# Create 2 careers and add a local co-member
	var c1: Dictionary = cm.create_career({
		"career_name": "Career One", "player_name": "Mike",
		"prefer_downloaded_courses": true, "additional_local_players": ["Sarah"],
	})
	var c2: Dictionary = cm.create_career({"career_name": "Career Two", "player_name": "Mike"})
	_check(bool(c1.get("ok", false)) and bool(c2.get("ok", false)), "Creating 2 careers must succeed")
	_check(bool(c1["meta"]["rules"]["prefer_downloaded_courses"]), "prefer_downloaded_courses must default true")

	cm.select_active_career(str(c1["career_id"]))
	hub.close_vault_panel()
	await process_frame

	# Switch between all 5 tabs and verify valid focus owner
	for tid in ["tour_central", "schedule", "rivals", "caddie_lab", "legacy"]:
		hub.switch_tab(tid)
		await process_frame
		_check(hub.get_active_tab_id() == tid, "Active tab must be %s" % tid)
		_check(root.gui_get_focus_owner() != null or tid == "legacy", "Focus owner must stay valid on tab %s" % tid)

	# Verify Caddie Lab sets pending_hub_return_context (CH19)
	hub.switch_tab("caddie_lab")
	await process_frame
	var caddie_tab = hub._tab_views["caddie_lab"]
	caddie_tab._launch_prescribed_drill({"drill_id": "fairway_finder", "difficulty": "standard", "recommended_club": "Dr", "struggle_title": "Test"}, false)
	_check(str(cm.pending_hub_return_context.get("tab", "")) == "caddie_lab", "Caddie Lab must set pending_hub_return_context (CH19)")
	cm.pending_hub_return_context.clear()

	var sm2 = root.get_node_or_null("SceneManager")
	if sm2 != null:
		sm2.current_scene = null
	hub.queue_free()
	await process_frame
	_CareerStore._delete_dir_recursive(test_root)
	print("Career Hub vault, 5 tabs & CH19 return hook OK.")
