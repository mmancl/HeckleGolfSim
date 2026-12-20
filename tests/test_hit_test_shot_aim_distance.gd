extends SceneTree


class MockBall extends Node3D:
	var current_selected_club: String = "Pt"


class MockPlayer extends Node3D:
	var ball: Node3D = null


class MockCourse extends Node3D:
	var aim_target_pos: Vector3 = Vector3(15.0, 0.0, 0.0)


class MockMultiplayerController extends Node3D:
	var toggles_container: VBoxContainer = null
	var course_instance: Node = null
	var active_ball: Node3D = null


class MockClubSelector extends Node:
	var current_club: Button = null

	func _init() -> void:
		current_club = Button.new()
		current_club.text = "Pt"


class MockMinigame extends Node3D:
	var test_shot_called: bool = false

	func trigger_test_shot() -> void:
		test_shot_called = true


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	print("\n--- Running Test: Hit Test Shot Aim Distance & Selected Club ---")

	var ReadyHudScript = load("res://UI/ReadyIndicator/ready_indicator_hud.gd")
	var DistanceMenuScript = load("res://UI/distance_menu.gd")
	assert(ReadyHudScript != null, "ready_indicator_hud.gd must load")
	assert(DistanceMenuScript != null, "distance_menu.gd must load")

	var hud = ReadyHudScript.new()
	root.add_child(hud)

	var club_sel = MockClubSelector.new()
	club_sel.name = "ClubSelector"
	root.add_child(club_sel)

	# 1. CoursePlay with child MultiplayerController (standard course play hierarchy)
	var course = MockCourse.new()
	course.name = "MockCourseScene"
	course.aim_target_pos = Vector3(6.0, 0.0, 0.0) # ~20 ft putt
	root.add_child(course)

	var ball = MockBall.new()
	course.add_child(ball)
	ball.global_position = Vector3.ZERO

	var mp = MockMultiplayerController.new()
	mp.name = "MultiplayerController"
	mp.course_instance = course
	mp.active_ball = ball
	mp.toggles_container = VBoxContainer.new()
	mp.add_child(mp.toggles_container)
	course.add_child(mp)

	var cp_menu = DistanceMenuScript.new()
	cp_menu.name = "DistanceMenu"
	mp.toggles_container.add_child(cp_menu)

	var captured_shots: Array[Dictionary] = []
	cp_menu.inject_shot.connect(func(data: Dictionary):
		captured_shots.append(data)
	)

	# 1a. Putter selected on CoursePlay -> must resolve MultiplayerController's DistanceMenu and putt
	club_sel.current_club.text = "Pt"
	var resolved_cp = hud.call("_resolve_distance_menu", course)
	assert(resolved_cp == cp_menu, "Must resolve DistanceMenu on child MultiplayerController in CoursePlay")
	assert(cp_menu.course_node == course, "Must wire course_node to course_instance")
	assert(cp_menu.current_ball_node == ball, "Must wire current_ball_node to active_ball")
	assert(cp_menu.aim_target_node == course.aim_target_pos, "Must wire aim_target_node to course aim_target_pos")
	resolved_cp.call("_on_hit_aim_distance")
	assert(captured_shots.size() == 1, "CoursePlay putt test shot must emit inject_shot")
	var putt_data: Dictionary = captured_shots[0]
	assert(str(putt_data.get("Club", "")) == "Pt", "CoursePlay putt must use selected club Pt")
	assert(str(putt_data.get("ShotType", "")) == "putt", "CoursePlay putt must set ShotType=putt")
	assert(float(putt_data.get("VLA", 99.0)) == 0.0, "CoursePlay putt must have 0 VLA")
	assert(float(putt_data.get("Speed", 999.0)) < 30.0, "CoursePlay 20ft putt must not blast 115mph fallback")
	print("  PASS: CoursePlay child MultiplayerController putt uses selected club and aimed distance (%.1f mph)" % float(putt_data["Speed"]))

	# 1b. Sand Wedge selected aimed at 50 yards on CoursePlay
	captured_shots.clear()
	club_sel.current_club.text = "Sw"
	course.aim_target_pos = Vector3(45.72, 0.0, 0.0) # 50 yards
	resolved_cp = hud.call("_resolve_distance_menu", course)
	resolved_cp.call("_on_hit_aim_distance")
	assert(captured_shots.size() == 1, "CoursePlay wedge test shot must emit inject_shot")
	var wedge_data: Dictionary = captured_shots[0]
	assert(str(wedge_data.get("Club", "")) == "Sw", "CoursePlay wedge must use selected club Sw")
	assert(absf(float(wedge_data.get("Speed", 0.0)) - 50.0) < 2.0, "50-yard wedge shot should be ~50 mph, not 115 mph")
	print("  PASS: CoursePlay 50-yard wedge uses selected club Sw (%.1f mph)" % float(wedge_data["Speed"]))

	# 2. Driving Range hierarchy (RangeUI -> DistanceMenu)
	var range_scene = MockCourse.new()
	range_scene.name = "MockRangeScene"
	range_scene.aim_target_pos = Vector3(91.44, 0.0, 0.0) # 100 yards
	root.add_child(range_scene)

	var range_player = MockPlayer.new()
	range_player.name = "Player"
	var range_ball = MockBall.new()
	range_player.ball = range_ball
	range_player.add_child(range_ball)
	range_scene.add_child(range_player)
	range_ball.global_position = Vector3.ZERO

	var range_ui = Control.new()
	range_ui.name = "RangeUI"
	range_scene.add_child(range_ui)

	var range_menu = DistanceMenuScript.new()
	range_menu.name = "DistanceMenu"
	range_ui.add_child(range_menu)

	var range_shots: Array[Dictionary] = []
	range_menu.inject_shot.connect(func(data: Dictionary):
		range_shots.append(data)
	)

	club_sel.current_club.text = "Pw"
	var resolved_range = hud.call("_resolve_distance_menu", range_scene)
	assert(resolved_range == range_menu, "Must resolve DistanceMenu under RangeUI on Driving Range")
	resolved_range.call("_on_hit_aim_distance")
	assert(range_shots.size() == 1, "Driving Range test shot must emit inject_shot")
	var range_data: Dictionary = range_shots[0]
	assert(str(range_data.get("Club", "")) == "Pw", "Driving Range test shot must use selected club Pw")
	assert(absf(float(range_data.get("Speed", 0.0)) - 82.0) < 2.0, "100-yard Pw shot should be ~82 mph")
	print("  PASS: Driving Range resolves RangeUI DistanceMenu with selected club Pw (%.1f mph)" % float(range_data["Speed"]))

	# 3. Verify minigame scripts compile cleanly and expose trigger_test_shot()
	for script_path in [
		"res://Courses/Minigames/Chipping/chipping.gd",
		"res://Courses/Minigames/PuttingPractice/putting_practice.gd",
		"res://Courses/Minigames/ClosestToPin/closest_to_pin.gd",
	]:
		var scr: Script = load(script_path)
		assert(scr != null, "Minigame script must load cleanly: %s" % script_path)
		var method_names: Array[String] = []
		for m in scr.get_script_method_list():
			method_names.append(str(m.get("name", "")))
		assert("trigger_test_shot" in method_names, "%s must define trigger_test_shot()" % script_path)
	print("  PASS: Chipping, PuttingPractice, and ClosestToPin all define trigger_test_shot()")

	# Cleanup
	hud.queue_free()
	club_sel.queue_free()
	course.queue_free()
	range_scene.queue_free()

	print("ALL HIT TEST SHOT AIM DISTANCE TESTS PASSED!")
	quit(0)
