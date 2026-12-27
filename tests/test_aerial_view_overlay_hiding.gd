extends SceneTree

var _tested := false
var _failed := 0


func _initialize() -> void:
	print("=== Running Aerial View Overlay Hiding Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_tests()
	if _failed > 0:
		push_error("FAILED %d assertion(s) in test_aerial_view_overlay_hiding.gd" % _failed)
		quit(1)
	else:
		print("ALL AERIAL VIEW OVERLAY HIDING TESTS PASSED!")
		quit(0)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed += 1
		push_error("ASSERT FAILED: " + msg)
	else:
		print("  PASS: " + msg)


func _all_stat_items_visible(grid: Control, expected: bool) -> bool:
	var saw_any := false
	for child in grid.get_children():
		if child.name == "ClubSelector":
			continue
		if child.name == "Distance" or child.name == "AddRemoveButton":
			saw_any = true
		if child.visible != expected:
			return false
	return saw_any


func _run_tests() -> void:
	var rui_scene: PackedScene = load("res://UI/range_ui.tscn")
	_check(rui_scene != null, "range_ui.tscn must load")
	if rui_scene == null:
		return

	var rui = rui_scene.instantiate()
	# Place inside a non-driving-range parent to mirror course play layout
	var course_stub := Node3D.new()
	course_stub.name = "CourseStub"
	course_stub.add_child(rui)
	root.add_child(course_stub)

	await process_frame
	await process_frame

	var grid: Control = rui.get_grid_canvas()
	_check(grid != null, "GridCanvas must exist")
	var club_sel: Control = rui._get_club_selector_node()
	var add_remove_btn: Control = grid.get_node_or_null("AddRemoveButton")
	var golfer_panel: Control = rui._golfer_cam_panel
	var ball_panel: Control = rui._ball_cam_panel
	var golfer_pill: Control = rui._camera_restore_pill
	var ball_pill: Control = rui._ball_cam_restore_pill

	_check(add_remove_btn != null, "AddRemoveButton must exist in GridCanvas")
	_check(golfer_panel != null, "GolferCameraPanel must exist")
	_check(ball_panel != null, "BallImpactCamPanel must exist")

	var modal_events: Array = []
	rui.golfer_cam_modal_state_changed.connect(func(is_open: bool):
		modal_events.append(is_open)
	)

	print("\n--- Test 1: Stats visible -> Enter Aerial -> Exit Aerial ---")
	rui.set_stats_visible(true)
	_check(rui.is_stats_visible(), "Stats start visible")
	_check(add_remove_btn.visible, "AddRemoveButton starts visible")
	rui.update_map_button_text(true)
	_check(not rui.is_stats_visible(), "Stats hidden in aerial view")
	_check(not add_remove_btn.visible, "AddRemoveButton hidden in aerial view")
	_check(_all_stat_items_visible(grid, false), "All GridCanvas stat children hidden in aerial view")
	if club_sel != null:
		_check(club_sel.visible, "ClubSelector stays visible in aerial view")
	rui.update_map_button_text(false)
	_check(rui.is_stats_visible(), "Stats restored on exiting aerial view")
	_check(add_remove_btn.visible, "AddRemoveButton restored on exiting aerial view")

	print("\n--- Test 2: Stats hidden -> Enter Aerial -> Exit Aerial ---")
	rui.set_stats_visible(false)
	rui.set_aerial_view_active(true)
	_check(not rui.is_stats_visible(), "Stats remain hidden in aerial view")
	rui.set_aerial_view_active(false)
	_check(not rui.is_stats_visible(), "Stats stay hidden after exiting aerial view")

	print("\n--- Test 3: Stats toggle while in aerial view ---")
	rui.set_stats_visible(true)
	rui.set_aerial_view_active(true)
	rui.toggle_stats_visibility()
	_check(not rui.is_stats_visible(), "toggle_stats_visibility does not show stats in aerial view")
	rui.set_aerial_view_active(false)
	_check(not rui.is_stats_visible(), "Toggled-off stats remain hidden on exiting aerial view")

	print("\n--- Test 4: Golfer Cam active -> Enter Aerial -> Exit Aerial ---")
	rui.set_stats_visible(true)
	rui._is_golfer_cam_enabled = true
	rui._is_golfer_cam_minimized = false
	rui._stats_were_visible_before_cam = true
	rui.set_stats_visible(false)
	golfer_panel.visible = true
	modal_events.clear()
	rui.set_aerial_view_active(true)
	_check(not golfer_panel.visible, "GolferCameraPanel hidden in aerial view")
	_check(rui.is_golfer_camera_enabled(), "GolferCamera remains enabled in background during aerial view")
	_check(not rui.is_camera_modal_open(), "is_camera_modal_open is false in aerial view")
	_check(modal_events.size() == 1 and modal_events[0] == false, "golfer_cam_modal_state_changed(false) emitted on entering aerial view")
	rui.set_aerial_view_active(false)
	_check(golfer_panel.visible, "GolferCameraPanel restored on exiting aerial view")
	_check(not rui.is_stats_visible(), "Stats stay hidden behind restored GolferCameraPanel")
	_check(modal_events.size() == 2 and modal_events[1] == true, "golfer_cam_modal_state_changed(true) emitted on exiting aerial view")

	print("\n--- Test 5: Scorecard hide/show while in aerial view ---")
	rui.set_aerial_view_active(true)
	rui.set_hud_elements_visible(false)
	rui.set_hud_elements_visible(true)
	_check(not golfer_panel.visible, "GolferCameraPanel stays hidden after closing scorecard while in aerial view")
	_check(not rui.is_stats_visible(), "Stats stay hidden after closing scorecard while in aerial view")
	rui.set_aerial_view_active(false)
	_check(golfer_panel.visible, "GolferCameraPanel restores after exiting aerial view")

	print("\n--- Test 6: Scorecard hide/show in normal view restores GolferCameraPanel ---")
	rui.set_hud_elements_visible(false)
	_check(not golfer_panel.visible, "GolferCameraPanel hidden when HUD suppressed")
	rui.set_hud_elements_visible(true)
	_check(golfer_panel.visible, "GolferCameraPanel restored when HUD unsuppressed")

	print("\n--- Test 7: Putting Cam minimized restore pill hidden in aerial view ---")
	rui._is_golfer_cam_enabled = false
	rui._is_putting_cam_enabled = true
	rui._is_putting_cam_minimized = true
	rui._update_restore_pill_visibility()
	_check(golfer_pill.visible, "Putting Cam restore pill visible before aerial view")
	rui.set_aerial_view_active(true)
	_check(not golfer_pill.visible, "Putting Cam restore pill hidden in aerial view")
	_check(rui.is_putting_camera_enabled(), "Putting Cam stays enabled in aerial view")
	rui.set_aerial_view_active(false)
	_check(golfer_pill.visible, "Putting Cam restore pill restored on exiting aerial view")
	rui._is_putting_cam_enabled = false
	rui._is_putting_cam_minimized = false
	rui._update_restore_pill_visibility()

	print("\n--- Test 8: Ball Impact Cam hidden in aerial view and restored on exit ---")
	ball_panel._is_active = true
	ball_panel._is_minimized = false
	ball_panel.visible = true
	rui._is_ball_cam_enabled = true
	rui._is_ball_cam_minimized = false
	ball_panel._toggle_setup_dialog()
	_check(ball_panel.find_child("BallCamSetupDialog", true, false) != null, "BallCam setup dialog opens before aerial view")
	rui.set_aerial_view_active(true)
	await process_frame
	_check(not ball_panel.visible, "BallImpactCamPanel hidden in aerial view")
	_check(ball_panel.find_child("BallCamSetupDialog", true, false) == null, "BallCam setup dialog closed in aerial view")
	_check(rui.is_ball_camera_enabled(), "BallImpactCam stays enabled in aerial view")
	ball_panel.set_minimized(false)
	_check(not ball_panel.visible, "BallImpactCamPanel remains hidden if un-minimized while suppressed")
	rui.set_aerial_view_active(false)
	_check(ball_panel.visible, "BallImpactCamPanel restored on exiting aerial view")

	print("\n--- Test 9: Ball Cam minimized restore pill hidden in aerial view ---")
	rui._is_ball_cam_minimized = true
	ball_panel.set_minimized(true)
	rui._update_restore_pill_visibility()
	_check(ball_pill.visible, "Ball Cam restore pill visible before aerial view")
	rui.set_aerial_view_active(true)
	_check(not ball_pill.visible, "Ball Cam restore pill hidden in aerial view")
	rui.set_aerial_view_active(false)
	_check(ball_pill.visible, "Ball Cam restore pill restored on exiting aerial view")
	rui._is_ball_cam_enabled = false
	rui._is_ball_cam_minimized = false
	ball_panel._is_active = false
	ball_panel.visible = false
	rui._update_restore_pill_visibility()

	print("\n--- Test 10: Enabling camera while in aerial view keeps panel hidden & restores stats correctly ---")
	rui.set_stats_visible(true)
	rui.set_aerial_view_active(true)
	rui._is_golfer_cam_enabled = true
	rui._is_golfer_cam_minimized = false
	rui._stats_were_visible_before_cam = rui._get_logical_stats_visible()
	rui.set_stats_visible(false)
	rui._sync_overlay_visibility()
	_check(not golfer_panel.visible, "Newly enabled GolferCameraPanel stays hidden in aerial view")
	_check(not rui.is_stats_visible(), "Stats stay hidden in aerial view")
	rui.set_aerial_view_active(false)
	_check(golfer_panel.visible, "GolferCameraPanel appears upon exiting aerial view")
	_check(not rui.is_stats_visible(), "Stats stay hidden behind GolferCameraPanel after exiting aerial view")
	rui.set_aerial_view_active(true)
	# Simulate disabling golfer cam while in aerial view
	rui._is_golfer_cam_enabled = false
	if rui._stats_were_visible_before_cam and not rui._get_logical_stats_visible():
		rui.set_stats_visible(true)
	rui._sync_overlay_visibility()
	_check(not rui.is_stats_visible(), "Stats stay hidden in aerial view even after turning camera off")
	rui.set_aerial_view_active(false)
	_check(rui.is_stats_visible(), "Stats reappear on exiting aerial view after camera was turned off")

	course_stub.queue_free()
	await process_frame
