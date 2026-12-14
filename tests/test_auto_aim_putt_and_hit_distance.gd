extends SceneTree

const PuttSolver = preload("res://Utils/putt_auto_aim_solver.gd")
const RangeSettingsScript = preload("res://Utils/Settings/range_settings.gd")


class MockCourse extends Node3D:
	var aim_target_pos: Vector3 = Vector3(10.0, 0.0, 0.0)


class MockBall extends Node3D:
	var current_selected_club: String = "Pt"


class MockClubSelector extends Node:
	var current_club: Button = null

	func _init() -> void:
		current_club = Button.new()
		current_club.text = "Pt"


func _initialize() -> void:
	print("\n--- Running Test: Auto Aim Putt & Hit Aim Distance Putting Power ---")

	var params := PuttSolver.get_effective_green_params(5.0, 1.0, 1.0, false)

	# 1. Flat green solve
	var flat_fn := func(_x: float, _z: float) -> float: return 0.0
	var ball_pos := Vector3(0.0, 0.0, 0.0)
	var hole_pos := Vector3(6.0, 0.0, 0.0) # ~20 ft putt
	var flat_res: Dictionary = PuttSolver.solve_putt(ball_pos, hole_pos, flat_fn, params)
	assert(bool(flat_res.get("valid", false)), "Flat putt solve must be valid")
	assert(bool(flat_res.get("converged", false)), "Flat putt solve must converge")
	assert(float(flat_res.get("min_dist_to_hole", 99.0)) < 0.054, "Flat putt must pass within cup radius")
	assert(absf(float(flat_res.get("aim_yaw_offset_deg", 99.0))) < 1.0, "Flat putt should aim straight at hole")
	assert((flat_res.get("aim_line_points", PackedVector3Array()) as PackedVector3Array).size() >= 2, "Aim line points must be generated")
	assert((flat_res.get("path_points", PackedVector3Array()) as PackedVector3Array).size() >= 2, "Path points must be generated")
	var flat_aim_pos: Vector3 = flat_res.get("aim_target_pos", Vector3.ZERO)
	var flat_aim_dist := Vector2(flat_aim_pos.x - ball_pos.x, flat_aim_pos.z - ball_pos.z).length()
	var hole_dist_m := Vector2(hole_pos.x - ball_pos.x, hole_pos.z - ball_pos.z).length()
	assert(flat_aim_dist >= hole_dist_m + 0.45 and flat_aim_dist <= hole_dist_m + 1.5, "Auto-aim must aim just past the hole (%.2fm vs hole %.2fm)" % [flat_aim_dist, hole_dist_m])
	var hit_dist_spd_mph := PuttSolver.compute_putt_speed_for_distance_mph(flat_aim_dist * PuttSolver.METERS_TO_YARDS, 0.0, params)
	var hit_dist_roll_m := PuttSolver.simulate_1d_putt_distance_m(hit_dist_spd_mph * PuttSolver.MPH_TO_MPS, 0.0, params)
	assert(hit_dist_roll_m >= hole_dist_m + 0.35, "Hit Aim Distance on auto-aimed putt must roll past hole (rolled %.2fm vs hole %.2fm)" % [hit_dist_roll_m, hole_dist_m])
	print("  [PASS] Flat green solve: yaw=%.2f deg, speed=%.2f mph, aim_dist=%.2fm (hole=%.2fm), hit_roll=%.2fm, min_dist=%.4f m" % [
		float(flat_res["aim_yaw_offset_deg"]),
		float(flat_res["launch_speed_mph"]),
		flat_aim_dist,
		hole_dist_m,
		hit_dist_roll_m,
		float(flat_res["min_dist_to_hole"]),
	])

	# 2. Side-sloped green (slopes down toward +Z by 4% grade -> ball breaks toward +Z, so must aim toward -Z)
	var side_slope_fn := func(_x: float, z: float) -> float: return -0.04 * z
	var break_res: Dictionary = PuttSolver.solve_putt(ball_pos, hole_pos, side_slope_fn, params)
	assert(bool(break_res.get("valid", false)), "Side-slope putt solve must be valid")
	assert(bool(break_res.get("converged", false)), "Side-slope putt solve must converge")
	assert(float(break_res.get("min_dist_to_hole", 99.0)) < 0.054, "Side-slope putt must pass within cup radius, got %.4f" % float(break_res.get("min_dist_to_hole", 99.0)))
	var break_aim_dir: Vector3 = break_res.get("aim_dir", Vector3.ZERO)
	assert(break_aim_dir.z < -0.05, "Must aim uphill into -Z to compensate for +Z break, got aim_dir.z=%.4f" % break_aim_dir.z)
	var break_path: PackedVector3Array = break_res.get("path_points", PackedVector3Array())
	var break_aim: PackedVector3Array = break_res.get("aim_line_points", PackedVector3Array())
	var end_aim_z := break_aim[break_aim.size() - 1].z
	var min_path_dist := 999.0
	for pt in break_path:
		var d := Vector2(pt.x - hole_pos.x, pt.z - hole_pos.z).length()
		if d < min_path_dist:
			min_path_dist = d
	assert(end_aim_z < -0.3, "Straight aim line should point high of hole (z < -0.3), got %.3f" % end_aim_z)
	assert(min_path_dist < 0.06, "Curved ball path must bend back to hole (dist < 0.06m), got %.4f" % min_path_dist)
	print("  [PASS] Side-slope break solve: aim_dir.z=%.3f, aim_end_z=%.3f, path_min_dist=%.4f m" % [
		break_aim_dir.z, end_aim_z, min_path_dist
	])

	# 3. Uphill vs Downhill speed comparison
	var uphill_fn := func(x: float, _z: float) -> float: return 0.05 * x
	var downhill_fn := func(x: float, _z: float) -> float: return -0.05 * x
	var up_res: Dictionary = PuttSolver.solve_putt(ball_pos, Vector3(6.0, 0.30, 0.0), uphill_fn, params)
	var dn_res: Dictionary = PuttSolver.solve_putt(ball_pos, Vector3(6.0, -0.30, 0.0), downhill_fn, params)
	assert(float(up_res["launch_speed_mph"]) > float(flat_res["launch_speed_mph"]) + 1.0, "Uphill putt must require higher speed than flat")
	assert(float(dn_res["launch_speed_mph"]) < float(flat_res["launch_speed_mph"]) - 1.0, "Downhill putt must require lower speed than flat")
	print("  [PASS] Elevation speeds: downhill=%.2f mph < flat=%.2f mph < uphill=%.2f mph" % [
		float(dn_res["launch_speed_mph"]),
		float(flat_res["launch_speed_mph"]),
		float(up_res["launch_speed_mph"]),
	])

	# 4. Hit Aim Distance putting power scaling & 1D rollout accuracy
	var spd_3y := PuttSolver.compute_putt_speed_for_distance_mph(3.0, 0.0, params)
	var spd_10y := PuttSolver.compute_putt_speed_for_distance_mph(10.0, 0.0, params)
	var spd_25y := PuttSolver.compute_putt_speed_for_distance_mph(25.0, 0.0, params)
	var spd_150y := PuttSolver.compute_putt_speed_for_distance_mph(150.0, 0.0, params)
	assert(spd_3y < spd_10y and spd_10y < spd_25y and spd_25y < spd_150y, "Putt speed must strictly increase with distance")
	assert(spd_10y > 10.0, "10-yard (30 ft) putt speed should be > 10 mph (old broken formula was 5.7 mph), got %.2f" % spd_10y)
	assert(spd_150y >= 44.0, "Aiming 150 yards off green should saturate near max putt speed (44.9 mph), got %.2f" % spd_150y)

	var sim_10y_m := PuttSolver.simulate_1d_putt_distance_m(spd_10y * PuttSolver.MPH_TO_MPS, 0.0, params)
	assert(absf(sim_10y_m - 10.0 * PuttSolver.YARDS_TO_METERS) < 0.15, "10-yard putt speed should roll ~9.14m, rolled %.2fm" % sim_10y_m)
	print("  [PASS] Distance speeds: 3y=%.2f, 10y=%.2f (rolls %.2fm), 25y=%.2f, 150y=%.2f mph" % [
		spd_3y, spd_10y, sim_10y_m, spd_25y, spd_150y
	])

	# 5. DistanceMenu live course_node aim_target_pos reading (not stale Vector3)
	var club_sel := MockClubSelector.new()
	club_sel.name = "ClubSelector"
	root.add_child(club_sel)

	var course := MockCourse.new()
	course.aim_target_pos = Vector3(2.0, 0.0, 0.0) # initial short aim (2m)
	root.add_child(course)

	var mock_ball := MockBall.new()
	mock_ball.global_position = Vector3.ZERO
	root.add_child(mock_ball)

	var DistanceMenuScript = load("res://UI/distance_menu.gd")
	var dist_menu = DistanceMenuScript.new()
	root.add_child(dist_menu)
	dist_menu.current_ball_node = mock_ball
	dist_menu.course_node = course
	dist_menu.aim_target_node = Vector3(2.0, 0.0, 0.0) # stale snapshot

	var captured_shots: Array = []
	dist_menu.inject_shot.connect(func(data): captured_shots.append(data))

	# Player now moves aim 150m off the green AFTER opening Hit Menu!
	course.aim_target_pos = Vector3(150.0, 0.0, 0.0)
	dist_menu._on_hit_aim_distance()
	assert(captured_shots.size() == 1, "Hit Aim Distance must emit inject_shot")
	assert(str(captured_shots[0].get("Club", "")) == "Pt", "Expected Club=Pt, got %s" % str(captured_shots[0].get("Club", "")))
	assert(str(captured_shots[0].get("ShotType", "")) == "putt", "Expected ShotType=putt")
	var far_speed := float(captured_shots[0].get("Speed", 0.0))
	assert(far_speed >= 44.0 and far_speed <= 45.0, "Hit Aim Distance must read LIVE aim_target_pos (150m) -> ~44.9 mph, got %.2f mph" % far_speed)
	print("  [PASS] DistanceMenu live aim_target_pos: Club=Pt, far aim speed = %.2f mph" % far_speed)

	# 6. RangeSettings auto_aim_putt_enabled default & toggle
	var rs = RangeSettingsScript.new()
	assert("auto_aim_putt_enabled" in rs, "RangeSettings must expose auto_aim_putt_enabled")
	assert(bool(rs.auto_aim_putt_enabled.value) == false, "auto_aim_putt_enabled should default to false")
	rs.auto_aim_putt_enabled.set_value(true)
	assert(bool(rs.auto_aim_putt_enabled.value) == true, "auto_aim_putt_enabled should toggle to true")
	print("  [PASS] RangeSettings auto_aim_putt_enabled verified")

	print("--- ALL AUTO AIM PUTT & HIT DISTANCE TESTS PASSED ---")
	quit(0)
