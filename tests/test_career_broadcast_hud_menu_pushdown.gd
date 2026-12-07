extends SceneTree

func _init() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	print("=== Running CareerBroadcastHUD Menu Pushdown Tests ===")
	var root_node = root

	if root_node.get_node_or_null("/root/GlobalSettings") == null:
		var gs = load("res://Utils/Settings/global_settings.gd").new()
		gs.name = "GlobalSettings"
		root_node.add_child(gs)

	var cp_script = load("res://Courses/CoursePlay/course_play.gd")
	var cp = Node3D.new()
	cp.set_script(cp_script)
	root_node.add_child(cp)
	await process_frame
	await process_frame

	# Attach a ClubSelector (since headless CoursePlay has no loaded course RangeUI)
	var club_sel = load("res://UI/ClubSelector/club_selector.tscn").instantiate()
	cp.right_panel.get_parent().add_child(club_sel)
	club_sel.anchor_left = 1.0
	club_sel.anchor_right = 1.0
	club_sel.anchor_top = 0.0
	club_sel.anchor_bottom = 0.0
	club_sel.offset_left = -280
	club_sel.offset_top = 78
	club_sel.offset_right = -24
	club_sel.offset_bottom = 134
	club_sel.custom_minimum_size = Vector2(256, 56)
	cp.club_selector_node = club_sel
	club_sel.dropdown_visibility_changed.connect(func(_is_open: bool):
		cp.call("_update_career_broadcast_hud_offset")
		cp.call_deferred("_update_career_broadcast_hud_offset")
	)

	# Attach CareerBroadcastHUD
	var hud = load("res://UI/CareerMode/Broadcast/career_broadcast_hud.gd").new()
	cp._tee_shot_canvas.add_child(hud)
	cp._career_broadcast_hud = hud
	cp.call("_update_career_broadcast_hud_offset")
	await process_frame

	var tower = hud.get_node("BroadcastLeaderboardTower") as PanelContainer
	assert(tower != null, "BroadcastLeaderboardTower must exist")

	# 1. Default state: no menus open -> offset_top == 144.0
	assert(is_equal_approx(tower.offset_top, 144.0), "Default tower offset_top should be 144.0, got %s" % str(tower.offset_top))
	print("[PASS] 1. Default placement is 144.0")

	# 2. Open ClubSelector dropdown -> tower pushed below club dropdown
	club_sel.call("_toggle_grid_visibility")
	await process_frame
	await process_frame
	var club_bottom := float(club_sel.call("get_dropdown_bottom_y"))
	assert(club_sel.call("is_dropdown_open") == true, "Club dropdown should be open")
	assert(tower.offset_top >= club_bottom + 9.0, "Tower offset_top (%s) must be below club dropdown bottom (%s)" % [str(tower.offset_top), str(club_bottom)])
	print("[PASS] 2. Club menu open pushes tower down to %s (club bottom %s)" % [str(tower.offset_top), str(club_bottom)])

	# 3. Close ClubSelector dropdown -> tower returns to 144.0
	club_sel.call("close_grid")
	await process_frame
	await process_frame
	assert(is_equal_approx(tower.offset_top, 144.0), "Tower should return to 144.0 when club menu closes, got %s" % str(tower.offset_top))
	print("[PASS] 3. Club menu closed restores tower to 144.0")

	# 4. Open Helpers menu -> tower pushed below visible helper buttons
	cp.call("_set_helpers_visible", true)
	await process_frame
	await process_frame
	var helpers_top := float(tower.offset_top)
	assert(helpers_top > 250.0, "Tower should be pushed down when helpers menu opens, got %s" % str(helpers_top))
	print("[PASS] 4. Helpers menu open pushes tower down to %s" % str(helpers_top))

	# 5. Expand Immersion submenu -> tower pushed even further down
	var imm_btn = cp.find_child("ImmersionMenuButton", true, false) as Button
	assert(imm_btn != null, "ImmersionMenuButton must exist")
	imm_btn.pressed.emit()
	await process_frame
	await process_frame
	var expanded_top := float(tower.offset_top)
	assert(expanded_top > helpers_top, "Tower should push further down (%s > %s) when submenu opens" % [str(expanded_top), str(helpers_top)])
	print("[PASS] 5. Expanded submenu pushes tower further down to %s" % str(expanded_top))

	# 6. Close Helpers menu -> tower returns to 144.0
	cp.call("_set_helpers_visible", false)
	await process_frame
	await process_frame
	assert(is_equal_approx(tower.offset_top, 144.0), "Tower should return to 144.0 when helpers menu closes, got %s" % str(tower.offset_top))
	print("[PASS] 6. Helpers menu closed restores tower to 144.0")

	print("ALL CAREER BROADCAST HUD MENU PUSHDOWN TESTS PASSED!")
	quit(0)
