extends SceneTree

const HoleFlyoverCameraScript = preload("res://Utils/hole_flyover_camera.gd")
const RangeSettingsScript = preload("res://Utils/Settings/range_settings.gd")


class MockCourse extends Node3D:
	var current_hole_id: String = "Hole 1"
	var current_hole_name: String = "Hole 1"
	var current_hole_par: int = 4
	var current_hole_location: Vector3 = Vector3(360.0, 4.0, 60.0)
	var current_hole_tee_dist_yards: int = 400
	var aim_target_pos: Vector3 = Vector3(220.0, 2.0, 15.0)
	var is_aerial_view: bool = false
	var aerial_cam_user_offset: Vector3 = Vector3.ZERO
	var aerial_zoom: float = 80.0
	var practice_mode_active: bool = false
	var show_green_grid: bool = false
	var ridge_x: float = 180.0
	var ridge_height: float = 28.0

	func get_height(x: float, _z: float) -> float:
		# Simulate a tall ridge around x = ridge_x to verify terrain clearance
		var dist_ridge := absf(x - ridge_x)
		if dist_ridge < 20.0:
			return lerpf(ridge_height, 2.0, dist_ridge / 20.0)
		return 2.0

	func _update_hole_info_label(_has_shots: bool) -> void:
		pass

	func update_hole_outline() -> void:
		pass


func _init() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	print("=======================================================")
	print("  RUNNING HOLE FLYOVER & HELPER TOGGLE UNIT TESTS")
	print("=======================================================")

	var root_node := root

	# --- TEST 1: RangeSettings default & serialization ---
	print("\n--- TEST 1: RangeSettings hole_flyover_enabled ---")
	var rs := RangeSettingsScript.new()
	assert("hole_flyover_enabled" in rs, "RangeSettings must define hole_flyover_enabled")
	assert(rs.settings.has("hole_flyover_enabled"), "RangeSettings.settings dictionary must register hole_flyover_enabled")
	assert(bool(rs.hole_flyover_enabled.value) == true, "hole_flyover_enabled should default to true")
	rs.hole_flyover_enabled.set_value(false)
	assert(bool(rs.hole_flyover_enabled.value) == false, "hole_flyover_enabled must update to false")
	print("  [PASS] RangeSettings hole_flyover_enabled verified.")

	# --- TEST 2: Dogleg Hole Path waypoint extraction & orientation ---
	print("\n--- TEST 2: Dogleg Hole Path Waypoint Extraction ---")
	var tee_pos := Vector3(10.0, 2.0, 0.0)
	var pin_pos := Vector3(360.0, 4.0, 80.0)
	var dogleg_hole_cfg := {
		"Par": 4,
		"Hole Location": [360.0, 80.0],
		"Hole Path": [
			[0.0, 0.0],
			[120.0, -5.0],
			[230.0, 20.0],
			[310.0, 62.0],
			[362.0, 81.0],
		],
	}
	var wps := HoleFlyoverCameraScript.build_ground_waypoints_2d(tee_pos, pin_pos, dogleg_hole_cfg, null)
	assert(wps.size() >= 4, "Dogleg hole path must retain intermediate waypoints (got %d)" % wps.size())
	assert(wps[0].is_equal_approx(Vector2(10.0, 0.0)), "First waypoint must match active tee box")
	assert(wps[wps.size() - 1].is_equal_approx(Vector2(360.0, 80.0)), "Final waypoint must match pin position")

	# Verify reversed Hole Path (green-to-tee) is automatically oriented tee-to-pin
	var reversed_cfg := {
		"Hole Path": [
			[362.0, 81.0],
			[230.0, 20.0],
			[120.0, -5.0],
			[0.0, 0.0],
		],
	}
	var rev_wps := HoleFlyoverCameraScript.build_ground_waypoints_2d(tee_pos, pin_pos, reversed_cfg, null)
	assert(rev_wps.size() >= 4, "Reversed hole path must also retain intermediate dogleg points")
	assert(rev_wps[1].x < rev_wps[2].x, "Reversed hole path must be re-ordered from tee toward pin")
	print("  [PASS] Dogleg & reversed Hole Path extraction verified.")

	# --- TEST 3: Flyover Camera Flight, Terrain Clearance, Cancel Button & Completion ---
	print("\n--- TEST 3: HoleFlyoverCamera Flight, Clearance & Cancel Button ---")
	var base_cam := Camera3D.new()
	base_cam.name = "Camera3D"
	base_cam.position = Vector3(6.4, 3.35, 0.0)

	var mock_course := MockCourse.new()
	mock_course.name = "MockCourse"
	mock_course.add_child(base_cam)
	root_node.add_child(mock_course)
	base_cam.make_current()
	await process_frame

	var fly_cam := HoleFlyoverCameraScript.new()
	fly_cam.name = "TestFlyoverCam"
	root_node.add_child(fly_cam)
	await process_frame

	var cancelled_count := [0]
	var finished_count := [0]
	fly_cam.flyover_cancelled.connect(func(): cancelled_count[0] += 1)
	fly_cam.flyover_finished.connect(func(): finished_count[0] += 1)

	var started := fly_cam.start_flyover(tee_pos, pin_pos, dogleg_hole_cfg, base_cam, mock_course)
	assert(started == true, "start_flyover must return true for valid hole")
	assert(fly_cam.is_active == true, "Flyover camera must be active")
	assert(fly_cam.current == true, "Flyover camera must become current camera")
	assert(fly_cam.flight_duration <= 12.0, "Fairway flight duration should be brisk (<= 12.0s), got %.2fs" % fly_cam.flight_duration)
	assert(fly_cam.total_duration >= 10.0 and fly_cam.total_duration <= 17.5, "Total flyover duration with green half-circle should be ~10-17.5s, got %.2fs" % fly_cam.total_duration)

	var cancel_btn := fly_cam.get_cancel_button()
	assert(cancel_btn != null and is_instance_valid(cancel_btn), "CancelFlyoverButton must be created during flyover")
	assert(cancel_btn.text == "Cancel Flyover", "Cancel button text must be 'Cancel Flyover'")

	# Step through the flight and verify monotonic forward progress + terrain ridge clearance
	var start_pos := fly_cam.global_position
	var mid_checked := false
	var step_dt := 0.5
	var sim_t := 0.0
	while sim_t < fly_cam.flight_duration * 0.6:
		fly_cam._process(step_dt)
		sim_t += step_dt
		var ground_y := mock_course.get_height(fly_cam.global_position.x, fly_cam.global_position.z)
		assert(
			fly_cam.global_position.y >= ground_y + fly_cam.min_height_above_ground - 0.05,
			"Flyover camera Y (%.2f) must clear terrain ridge (%.2f) at x=%.1f" % [
				fly_cam.global_position.y, ground_y, fly_cam.global_position.x
			]
		)
		if absf(fly_cam.global_position.x - 230.0) < 35.0:
			# Verify camera follows the dogleg bend (+Z) rather than staying at Z=0
			assert(fly_cam.global_position.z > 5.0, "Camera must curve along dogleg Z offset, got z=%.2f" % fly_cam.global_position.z)
			mid_checked = true

	assert(mid_checked, "Flyover simulation must pass through mid-hole dogleg region")
	assert(fly_cam.global_position.distance_to(pin_pos) < start_pos.distance_to(pin_pos), "Camera must move closer to the pin during flyover")

	# Click Cancel Flyover button
	cancel_btn.emit_signal("pressed")
	await process_frame
	assert(fly_cam.is_active == false, "Flyover must stop when Cancel Flyover button is pressed")
	assert(cancelled_count[0] == 1, "flyover_cancelled signal must emit once")
	assert(base_cam.current == true, "Original Camera3D must be restored on cancel")

	# Restart, step through the 180-degree green half-circle, and verify reverse-facing final view + completion
	assert(fly_cam.start_flyover(tee_pos, pin_pos, dogleg_hole_cfg, base_cam, mock_course) == true)
	var approach_dir: Vector2 = fly_cam._approach_dir_2d
	var side_dir := Vector2(-approach_dir.y, approach_dir.x)
	var pin_2d := Vector2(pin_pos.x, pin_pos.z)
	var saw_lateral_sweep := false
	var orbit_step := 0.1
	while fly_cam.elapsed_time + orbit_step < fly_cam.total_duration - 0.05:
		fly_cam._process(orbit_step)
		if fly_cam.elapsed_time > fly_cam.flight_duration:
			var cam_2d := Vector2(fly_cam.global_position.x, fly_cam.global_position.z)
			if absf((cam_2d - pin_2d).dot(side_dir)) > 12.0:
				saw_lateral_sweep = true

	assert(saw_lateral_sweep, "Green half-circle must sweep laterally around the side of the green")
	var final_cam_2d := Vector2(fly_cam.global_position.x, fly_cam.global_position.z)
	var behind_pin_proj := (final_cam_2d - pin_2d).dot(approach_dir)
	assert(behind_pin_proj > 15.0, "Camera must end behind the green along approach axis (got %.2fm)" % behind_pin_proj)

	var cam_fwd_3d := -fly_cam.global_transform.basis.z
	var cam_fwd_2d := Vector2(cam_fwd_3d.x, cam_fwd_3d.z).normalized()
	var reverse_alignment := cam_fwd_2d.dot(-approach_dir)
	assert(reverse_alignment > 0.96, "Camera at end of half-circle must face back down the approach path (dot=%.3f)" % reverse_alignment)

	fly_cam._process(0.5)
	await process_frame
	assert(fly_cam.is_active == false, "Flyover must finish automatically at total_duration")
	assert(finished_count[0] == 1, "flyover_finished signal must emit once")
	assert(base_cam.current == true, "Original Camera3D must be restored on natural completion")
	print("  [PASS] Brisk flight, 180-degree green half-circle (reverse alignment=%.3f), cancel & auto-finish verified." % reverse_alignment)

	# --- TEST 4: CoursePlay Helper Toggles Menu & Active Cancel on Toggle OFF ---
	print("\n--- TEST 4: CoursePlay HoleFlyoverToggleButton in Helper Toggles Menu ---")
	var gs = root_node.get_node_or_null("/root/GlobalSettings")
	if gs == null:
		var gs_script = load("res://Utils/Settings/global_settings.gd")
		gs = gs_script.new()
		gs.name = "GlobalSettings"
		root_node.add_child(gs)
	gs.range_settings.hole_flyover_enabled.set_value(true)

	var cp_script = load("res://Courses/CoursePlay/course_play.gd")
	var cp := Node3D.new()
	cp.set_script(cp_script)
	mock_course.add_child(cp)
	await process_frame

	var toggle_btn := cp.find_child("HoleFlyoverToggleButton", true, false) as Button
	assert(toggle_btn != null, "HoleFlyoverToggleButton must exist in CoursePlay helper toggles")
	assert(toggle_btn.get_parent() == cp.imm_menu_container, "HoleFlyoverToggleButton must be in ImmersionMenuContainer")
	assert(toggle_btn.text == "Hole Flyover: ON", "Initial helper button text must be 'Hole Flyover: ON'")

	# Start a flyover on CoursePlay, then toggle OFF in Helper Toggles and verify it cancels immediately
	var cp_started: bool = cp.start_hole_flyover(tee_pos, pin_pos, dogleg_hole_cfg)
	assert(cp_started == true and cp.is_hole_flyover_active() == true, "CoursePlay.start_hole_flyover must activate flyover")

	toggle_btn.emit_signal("pressed")
	await process_frame
	assert(bool(gs.range_settings.hole_flyover_enabled.value) == false, "Clicking toggle must set hole_flyover_enabled to false")
	assert(toggle_btn.text == "Hole Flyover: OFF", "Helper button text must update to 'Hole Flyover: OFF'")
	assert(cp.is_hole_flyover_active() == false, "Toggling Hole Flyover OFF must cancel an in-progress flyover")

	# Toggle back ON
	toggle_btn.emit_signal("pressed")
	await process_frame
	assert(bool(gs.range_settings.hole_flyover_enabled.value) == true, "Clicking toggle again must restore hole_flyover_enabled to true")
	assert(toggle_btn.text == "Hole Flyover: ON", "Helper button text must restore to 'Hole Flyover: ON'")
	print("  [PASS] CoursePlay Helper Toggles menu Hole Flyover toggle verified.")

	# --- TEST 5: Origin Tee Box (0, y, 0) Support ---
	print("\n--- TEST 5: Origin Tee Box (0, y, 0) Flyover Start ---")
	var origin_tee := Vector3(0.0, 2.0, 0.0)
	var origin_pin := Vector3(150.0, 2.0, 0.0)
	assert(fly_cam.start_flyover(origin_tee, origin_pin, {"HolePath": [[0.0, 0.0], [150.0, 0.0]]}, base_cam, mock_course) == true, "Flyover must start when tee box is at world origin (0, y, 0)")
	fly_cam.cancel(true)
	await process_frame
	print("  [PASS] Origin tee box flyover start verified.")

	# Verify crisp flyover anti-blur behavior (disables TAA & DOF during fast aerial motion, restores on teardown)
	if "use_taa" in root and "msaa_3d" in root:
		root.use_taa = true
		root.msaa_3d = Viewport.MSAA_2X
		var aa_cam := HoleFlyoverCameraScript.new()
		root.add_child(aa_cam)
		await process_frame
		assert(aa_cam.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF,
			"Flyover camera must disable physics interpolation to avoid stale motion vectors")
		var aa_started := aa_cam.start_flyover(Vector3(0, 0, 0), Vector3(0, 0, -200), {}, null, null)
		assert(aa_started, "Flyover must start cleanly for AA test")
		assert(root.use_taa == false, "Flyover must temporarily disable TAA to prevent aerial motion blur")
		assert(root.msaa_3d == Viewport.MSAA_4X, "Flyover must switch to crisp 4x MSAA while TAA is suppressed")
		if aa_cam.attributes is CameraAttributesPractical:
			var attrs := aa_cam.attributes as CameraAttributesPractical
			assert(attrs.dof_blur_far_enabled == false and attrs.dof_blur_near_enabled == false,
				"Flyover camera must keep DOF disabled for crisp infinite focus")
		else:
			assert(aa_cam.attributes is CameraAttributesPhysical,
				"Ultra flyover camera must use sharp CameraAttributesPhysical when DOF is disabled")
		aa_cam.cancel(false)
		assert(root.use_taa == true, "Flyover teardown must restore prior viewport use_taa=true")
		assert(root.msaa_3d == Viewport.MSAA_2X, "Flyover teardown must restore prior viewport msaa_3d=MSAA_2X")
		aa_cam.queue_free()
		await process_frame
		print("  [PASS] Flyover anti-blur (TAA suppression, 4x MSAA, no DOF, restore) verified.")

	# --- TEST 6: Ultra Multi-Hole Flyover Stays Sharp (No Hole 2+ DoF Blur) ---
	print("\n--- TEST 6: Ultra Multi-Hole Flyover Crisp Focus & Scorecard Prewarm ---")
	gs.range_settings.graphics_quality.set_value("Ultra")
	gs.range_settings.dof_enabled.set_value(false)
	var ultra_fly := HoleFlyoverCameraScript.new()
	root_node.add_child(ultra_fly)
	await process_frame
	for h_i in range(3):
		var started_u: bool = ultra_fly.start_flyover(Vector3(0, 2, 0), Vector3(240 + h_i * 15, 2, 20), {}, base_cam, mock_course)
		assert(started_u, "Ultra flyover must start cleanly for Hole %d" % (h_i + 1))
		if ultra_fly.attributes is CameraAttributesPractical:
			var up_attrs := ultra_fly.attributes as CameraAttributesPractical
			assert(not up_attrs.dof_blur_far_enabled and not up_attrs.dof_blur_near_enabled,
				"Hole %d flyover must NOT force DoF blur when dof_enabled=false" % (h_i + 1))
		else:
			assert(ultra_fly.attributes is CameraAttributesPhysical,
				"Hole %d Ultra flyover must use sharp CameraAttributesPhysical when dof_enabled=false" % (h_i + 1))
		ultra_fly.cancel(false)
	ultra_fly.queue_free()
	gs.range_settings.graphics_quality.set_value("High")
	await process_frame
	print("  [PASS] Ultra multi-hole flyover sharp focus verified.")

	print("\n=======================================================")
	print("  ALL HOLE FLYOVER TESTS PASSED!")
	print("=======================================================")
	quit(0)
