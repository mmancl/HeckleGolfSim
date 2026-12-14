extends SceneTree

func _init() -> void:
	call_deferred("_run_tests")

func _find_toggle_check(rs: Node, row_name: String) -> CheckButton:
	var row = rs.find_child(row_name, true, false)
	assert(row != null, "Row '%s' must exist in RangeSettings" % row_name)
	for ch in row.get_children():
		if ch is CheckButton:
			return ch as CheckButton
	assert(false, "CheckButton must exist inside '%s'" % row_name)
	return null

func _run_tests() -> void:
	print("=======================================================")
	print("  RUNNING HIT DISTANCE MENU & SETTINGS SYNC TESTS     ")
	print("=======================================================")

	var gs = root.get_node_or_null("/root/GlobalSettings")
	if gs == null:
		var gs_script = load("res://Utils/Settings/global_settings.gd")
		gs = gs_script.new()
		gs.name = "GlobalSettings"
		root.add_child(gs)
	gs.suppress_save = true

	gs.range_settings.debug_show_hit_distance.set_value(false)

	# 1. Instantiate RangeSettings
	var rs_scene := load("res://UI/Settings/RangeSettings/range_settings.tscn") as PackedScene
	var rs = rs_scene.instantiate()
	root.add_child(rs)
	await process_frame

	var hit_check := _find_toggle_check(rs, "ShowHitDistanceMenu")
	assert(hit_check.button_pressed == false, "ShowHitDistanceMenu CheckButton must start false")

	# 2. Instantiate CoursePlay
	var cp_script = load("res://Courses/CoursePlay/course_play.gd")
	var cp = Node3D.new()
	cp.set_script(cp_script)
	root.add_child(cp)
	await process_frame

	var cp_dist_btn = cp.find_child("HitDistanceButton", true, false) as Button
	assert(cp_dist_btn != null, "CoursePlay HitDistanceButton must exist")
	assert(cp_dist_btn.visible == false, "CoursePlay HitDistanceButton must start hidden")

	# 3. Instantiate RangeUI on a driving range parent
	var mock_range := Node3D.new()
	mock_range.name = "Range"
	mock_range.set_meta("is_driving_range", true)
	mock_range.set_script(null)
	root.add_child(mock_range)
	var range_ui_scene := load("res://UI/range_ui.tscn") as PackedScene
	var rui = range_ui_scene.instantiate()
	mock_range.add_child(rui)
	await process_frame

	var rui_dist_btn = rui.find_child("HitDistanceButton", true, false) as Button
	assert(rui_dist_btn != null, "RangeUI HitDistanceButton must exist")
	assert(rui_dist_btn.visible == false, "RangeUI HitDistanceButton must start hidden")

	# 4. Toggle ON via RangeSettings CheckButton -> CoursePlay and RangeUI must show HitDistanceButton
	hit_check.button_pressed = true
	await process_frame
	assert(bool(gs.range_settings.debug_show_hit_distance.value) == true, "Setting must become true")
	assert(cp_dist_btn.visible == true, "CoursePlay HitDistanceButton must show when toggled ON in settings")
	assert(rui_dist_btn.visible == true, "RangeUI HitDistanceButton must show when toggled ON in settings")
	print("  PASS: Toggling ShowHitDistanceMenu ON updates CoursePlay and RangeUI immediately.")

	# 5. Reset defaults -> CheckButton and both buttons must sync back to false
	gs.range_settings.reset_defaults()
	await process_frame
	assert(hit_check.button_pressed == false, "ShowHitDistanceMenu CheckButton must sync to false on reset_defaults()")
	assert(cp_dist_btn.visible == false, "CoursePlay HitDistanceButton must hide on reset_defaults()")
	assert(rui_dist_btn.visible == false, "RangeUI HitDistanceButton must hide on reset_defaults()")
	print("  PASS: reset_defaults() keeps RangeSettings CheckButton and helper menus in sync.")

	# 6. Direct .value mutation without signal -> opening helpers menu & opening settings must still sync
	gs.range_settings.debug_show_hit_distance.value = true
	rs._last_opened_msec = 0
	rs._on_settings_opened()
	assert(hit_check.button_pressed == true, "_on_settings_opened() must sync CheckButton to live setting value")

	cp._set_helpers_visible(true)
	assert(cp_dist_btn.visible == true, "Opening CoursePlay helpers menu must sync HitDistanceButton visibility")

	var rui_hide_btn = rui.find_child("HideHelpersButton", true, false) as Button
	assert(rui_hide_btn != null, "RangeUI HideHelpersButton must exist")
	rui_hide_btn.emit_signal("pressed")
	await process_frame
	assert(rui_dist_btn.visible == true, "Opening RangeUI helpers menu must sync HitDistanceButton visibility")
	print("  PASS: Opening settings and opening helper menus resyncs HitDistanceButton visibility.")

	# Cleanup
	gs.range_settings.debug_show_hit_distance.set_value(false)
	rs.queue_free()
	cp.queue_free()
	mock_range.queue_free()
	await process_frame

	print("ALL HIT DISTANCE MENU SYNC TESTS PASSED!")
	quit(0)
