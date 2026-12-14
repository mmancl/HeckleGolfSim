extends SceneTree

const HudLayoutManagerScript = preload("res://Utils/hud_layout_manager.gd")
const TEST_LAYOUT_FILE := "user://test_hud_layout_temp.json"


func _cleanup_test_file() -> void:
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists("test_hud_layout_temp.json"):
		dir.remove("test_hud_layout_temp.json")


func _initialize() -> void:
	print("\n--- Running Test: HudLayoutManager (Drag, Pop-Out, Persistence, Reset) ---")
	_cleanup_test_file()

	# Test 1: Group registration, container child dragging, persistence & reload
	print("\n--- Test 1: Registration, Drag/Move & Persistence ---")
	var mgr1 := HudLayoutManagerScript.new()
	mgr1.name = "TestHudLayoutManager1"
	mgr1.layout_file_path = TEST_LAYOUT_FILE
	root.add_child(mgr1)

	var container := HBoxContainer.new()
	container.name = "TestContainer"
	container.position = Vector2(20, 20)
	container.size = Vector2(600, 80)
	root.add_child(container)

	var panel_group := PanelContainer.new()
	panel_group.name = "TestPanelGroup"
	panel_group.custom_minimum_size = Vector2(220, 64)
	container.add_child(panel_group)

	await process_frame
	await process_frame

	mgr1.register_group("test_group", "Test Group", panel_group)
	await process_frame
	await process_frame

	var target_pos := Vector2(450.0, 260.0)
	mgr1.set_group_screen_position("test_group", target_pos, true)
	await process_frame

	assert(panel_group.top_level, "Moved container child must become top_level = true")
	assert(panel_group.position.distance_to(target_pos) < 1.0, "Group position should match target position, got %s" % [panel_group.position])
	assert(mgr1.has_custom_layout("test_group"), "has_custom_layout must be true after move")
	assert(FileAccess.file_exists(TEST_LAYOUT_FILE), "Layout JSON file must be saved automatically")

	# Reload in a fresh manager instance and confirm position restores
	var mgr2 := HudLayoutManagerScript.new()
	mgr2.name = "TestHudLayoutManager2"
	mgr2.layout_file_path = TEST_LAYOUT_FILE
	root.add_child(mgr2)

	var panel_group2 := PanelContainer.new()
	panel_group2.name = "TestPanelGroup2"
	panel_group2.custom_minimum_size = Vector2(220, 64)
	container.add_child(panel_group2)
	await process_frame

	mgr2.register_group("test_group", "Test Group", panel_group2)
	await process_frame
	await process_frame

	assert(panel_group2.top_level, "Restored group must set top_level = true")
	assert(panel_group2.position.distance_to(target_pos) < 2.0, "Restored group position must match saved position, got %s" % [panel_group2.position])
	print("  PASS: Group move persisted and restored on reload.")

	# Reset single group
	mgr2.reset_group("test_group", true)
	await process_frame
	assert(not panel_group2.top_level, "reset_group must restore top_level = false")
	assert(not mgr2.has_custom_layout("test_group"), "reset_group must clear custom layout state")
	print("  PASS: reset_group restored default container layout.")

	mgr1.queue_free()
	mgr2.queue_free()
	container.queue_free()
	await process_frame

	# Test 2: GridCanvas stats group bounds, compact pop-out origin, live RangeUI updates & dock-back
	print("\n--- Test 2: GridCanvas Stats Group, Pop-Out, Live Updates & Dock-Back ---")
	_cleanup_test_file()
	var mgr3 := HudLayoutManagerScript.new()
	mgr3.name = "TestHudLayoutManager3"
	mgr3.layout_file_path = TEST_LAYOUT_FILE
	root.add_child(mgr3)

	var range_ui_scene = load("res://UI/range_ui.tscn")
	assert(range_ui_scene != null, "range_ui.tscn must load cleanly")
	var range_ui = range_ui_scene.instantiate()
	root.add_child(range_ui)
	await process_frame
	await process_frame

	var grid: Control = range_ui.call("get_grid_canvas")
	assert(grid != null, "GridCanvas must exist via RangeUI.get_grid_canvas()")
	var dist_tile: Control = grid.get_node_or_null("Distance")
	var carry_tile: Control = grid.get_node_or_null("Carry")
	assert(dist_tile != null and carry_tile != null, "Stat tiles must remain children of GridCanvas")

	var docked_rect: Rect2 = grid.call("get_stats_content_rect")
	assert(docked_rect.position.y >= 480.0, "Docked stats rect should start around y=485, got %s" % [docked_rect])
	assert(docked_rect.size.x >= 200.0 and docked_rect.size.y >= 120.0, "Docked stats rect should encompass stat grid, got %s" % [docked_rect])

	mgr3.register_group("stats_panel", "Stats Panel", grid, {
		"content_rect_getter": Callable(grid, "get_stats_content_rect"),
		"on_pop_out": Callable(grid, "set_compact_origin").bind(true),
		"on_dock_back": Callable(grid, "set_compact_origin").bind(false),
		"default_window_size": Vector2i(356, 410)
	})
	await process_frame
	await process_frame

	# Move stats_panel as a whole group
	var stats_target := Vector2(520.0, 120.0)
	mgr3.set_group_screen_position("stats_panel", stats_target, true)
	await process_frame
	var shifted_dist_global := dist_tile.global_position
	assert(shifted_dist_global.distance_to(stats_target) < 2.0, "Distance tile should move with stats_panel group to %s, got %s" % [stats_target, shifted_dist_global])
	assert(absf((carry_tile.global_position.x - dist_tile.global_position.x) - 106.0) < 1.0, "Tiles inside stats_panel must stay locked in grid relative spacing")

	# Pop out stats_panel into a separate Window
	var win: Window = mgr3.pop_out_group("stats_panel", true)
	await process_frame
	assert(win != null and is_instance_valid(win), "pop_out_group must create a valid Window")
	assert(mgr3.is_group_popped_out("stats_panel"), "is_group_popped_out must be true")
	assert(grid.get_parent() != range_ui, "GridCanvas must be reparented into pop-out Window")
	assert(dist_tile.position.y < 10.0, "Compact origin must move Distance tile near y=0 inside pop-out Window, got %s" % [dist_tile.position])

	# Verify RangeUI.set_data still updates stats live while popped out!
	range_ui.set_data({
		"Distance": 265.4,
		"Carry": 248.2,
		"BallSpeed": 154.0,
		"BackSpin": 2650.0,
		"SideSpin": -220.0,
		"SpinAxis": -4.7
	}, false)
	await process_frame
	assert(dist_tile.data.begins_with("265"), "RangeUI.set_data must update Distance tile while popped out, got: %s" % [dist_tile.data])
	print("  PASS: Stats Panel popped out with compact origin and updated live via RangeUI.set_data.")

	# Dock back
	mgr3.dock_back_group("stats_panel", true)
	await process_frame
	assert(not mgr3.is_group_popped_out("stats_panel"), "is_group_popped_out must be false after dock_back_group")
	assert(grid.get_parent() == range_ui, "GridCanvas must reparent back to RangeUI on dock_back")
	assert(dist_tile.position.y >= 480.0, "Docked origin must restore Distance tile to y>=485, got %s" % [dist_tile.position])
	print("  PASS: dock_back_group restored GridCanvas parent and docked tile coordinates.")

	# Test 3: Edit mode overlay & reset_all_layouts
	print("\n--- Test 3: Edit Mode & reset_all_layouts ---")
	mgr3.set_edit_mode(true)
	await process_frame
	assert(mgr3.is_edit_mode(), "is_edit_mode must be true")
	mgr3.reset_all_layouts()
	await process_frame
	assert(not grid.top_level, "reset_all_layouts must restore GridCanvas top_level = false")
	assert(not mgr3.has_custom_layout("stats_panel"), "reset_all_layouts must clear saved custom layout")
	mgr3.set_edit_mode(false)
	assert(not mgr3.is_edit_mode(), "is_edit_mode must be false after exiting")
	print("  PASS: Edit mode and reset_all_layouts verified.")

	range_ui.queue_free()
	mgr3.queue_free()
	_cleanup_test_file()
	await process_frame

	print("\nALL HUD LAYOUT MANAGER TESTS PASSED!")
	quit(0)
