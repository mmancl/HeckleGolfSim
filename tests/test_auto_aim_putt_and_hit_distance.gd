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

	var params := PuttSolver.get_effective_green_params(5.0, 1.0, PuttSolver.BALL_BASE_SLOPE_FORCE_SCALE, false)
	var runtime_params := PuttSolver.get_runtime_green_params()
	assert(is_equal_approx(float(runtime_params.get("slope_scale", -1.0)), 0.5), "Runtime slope_scale must match Player/ball.gd base slope_force_scale (0.5), got %.3f" % float(runtime_params.get("slope_scale", -1.0)))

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

	# 7. End-to-end verification against REAL C# BallPhysics (exact Player/ball.gd parity)
	var ball_physics_script = load("res://addons/openfairway/physics/BallPhysics.cs")
	var physics_params_script = load("res://addons/openfairway/physics/PhysicsParams.cs")
	assert(ball_physics_script != null and physics_params_script != null, "OpenFairway C# BallPhysics and PhysicsParams must load")
	var csharp_physics = ball_physics_script.new()

	var scenarios := [
		{
			"name": "Flat 20ft",
			"ball": Vector3(0.0, 0.0, 0.0),
			"hole": Vector3(6.0, 0.0, 0.0),
			"fn": func(_x: float, _z: float) -> float: return 0.0,
		},
		{
			"name": "4% side-slope 20ft",
			"ball": Vector3(0.0, 0.0, 0.0),
			"hole": Vector3(6.0, 0.0, 0.0),
			"fn": func(_x: float, z: float) -> float: return -0.04 * z,
		},
		{
			"name": "5% side + 3% uphill 25ft",
			"ball": Vector3(0.0, 0.0, 0.0),
			"hole": Vector3(7.6, 0.228, 0.0),
			"fn": func(x: float, z: float) -> float: return 0.03 * x - 0.05 * z,
		},
		{
			"name": "3% side + 3% downhill 20ft",
			"ball": Vector3(0.0, 0.0, 0.0),
			"hole": Vector3(6.0, -0.18, 0.0),
			"fn": func(x: float, z: float) -> float: return -0.03 * x + 0.03 * z,
		},
		{
			"name": "Undulating double-break 30ft",
			"ball": Vector3(0.0, 0.0, 0.0),
			"hole": Vector3(9.0, 0.0, 0.0),
			"fn": func(x: float, z: float) -> float: return 0.035 * sin(x * 0.45) * z + 0.015 * x,
		},
	]

	for sc in scenarios:
		var bpos: Vector3 = sc["ball"]
		var hpos: Vector3 = sc["hole"]
		var hfn: Callable = sc["fn"]
		hpos.y = float(hfn.call(hpos.x, hpos.z))
		bpos.y = float(hfn.call(bpos.x, bpos.z))

		var res: Dictionary = PuttSolver.solve_putt(bpos, hpos, hfn, params)
		assert(bool(res.get("valid", false)), "%s: solve must be valid" % sc["name"])

		var yaw_deg := float(res["aim_yaw_offset_deg"])
		var speed_mps := float(res["launch_speed_mps"])

		# Simulate with REAL C# BallPhysics matching Player/ball.gd (slope_force_scale = 0.5)
		var sim_res := _simulate_real_ball_physics(csharp_physics, physics_params_script, bpos, hpos, yaw_deg, speed_mps, hfn, params)
		var min_cup_dist := float(sim_res["min_dist"])
		var arrival_spd := float(sim_res["arrival_speed"])
		assert(min_cup_dist < 0.030, "%s: real BallPhysics putt missed cup! min_dist=%.4fm (cup=0.054m), arrival_spd=%.2f m/s" % [sc["name"], min_cup_dist, arrival_spd])
		assert(arrival_spd > 0.15 and arrival_spd < 1.55, "%s: arrival speed %.2f m/s outside capture window (0.15..1.55)" % [sc["name"], arrival_spd])
		print("  [PASS] Real C# BallPhysics [%s]: yaw=%.2f deg, launch=%.2f mph -> min_cup_dist=%.4fm, arrival=%.2f m/s (HOLED!)" % [
			sc["name"], yaw_deg, speed_mps * PuttSolver.MPS_TO_MPH, min_cup_dist, arrival_spd
		])

	print("--- ALL AUTO AIM PUTT & HIT DISTANCE TESTS PASSED ---")
	quit(0)


func _sample_exact_normal(hfn: Callable, x: float, z: float) -> Vector3:
	var eps := 0.02
	var dhdx := (float(hfn.call(x + eps, z)) - float(hfn.call(x - eps, z))) / (2.0 * eps)
	var dhdz := (float(hfn.call(x, z + eps)) - float(hfn.call(x, z - eps))) / (2.0 * eps)
	return Vector3(-dhdx, 1.0, -dhdz).normalized()


func _simulate_real_ball_physics(
	csharp_physics,
	physics_params_script,
	ball_pos: Vector3,
	hole_pos: Vector3,
	aim_yaw_deg: float,
	speed_mps: float,
	hfn: Callable,
	green_params: Dictionary
) -> Dictionary:
	var pp = physics_params_script.new()
	pp.set(&"RollingFriction", float(green_params["u_kr"]))
	pp.set(&"GrassViscosity", float(green_params["nu_g"]))
	pp.set(&"SlopeForceScale", float(green_params["slope_scale"]))
	pp.set(&"IsPutt", true)

	var pos := Vector3(ball_pos.x, float(hfn.call(ball_pos.x, ball_pos.z)), ball_pos.z)
	var n := _sample_exact_normal(hfn, pos.x, pos.z)
	# Match Player/ball.gd launch direction and slope projection
	var vel := Vector3(speed_mps, 0.0, 0.0).rotated(Vector3.UP, deg_to_rad(aim_yaw_deg))
	vel = vel - n * vel.dot(n)
	if vel.length_squared() > 0.000001:
		vel = vel.normalized() * speed_mps

	var hole_2d := Vector2(hole_pos.x, hole_pos.z)
	var dt := 1.0 / 60.0
	var mass := PuttSolver.BALL_MASS
	var radius := PuttSolver.BALL_RADIUS
	var min_dist := Vector2(pos.x, pos.z).distance_to(hole_2d)
	var arrival_speed := 0.0

	for _step in range(720):
		if vel.length() < 0.12:
			break
		n = _sample_exact_normal(hfn, pos.x, pos.z)
		pp.set(&"FloorNormal", n)
		var omega := n.cross(vel) / radius
		var force: Vector3 = csharp_physics.call(&"CalculateForces", vel, omega, true, pp)
		vel += (force / mass) * dt
		var prev_2d := Vector2(pos.x, pos.z)
		pos.x += vel.x * dt
		pos.z += vel.z * dt
		pos.y = float(hfn.call(pos.x, pos.z))
		var n_next := _sample_exact_normal(hfn, pos.x, pos.z)
		vel = vel - n_next * vel.dot(n_next)

		# Closest point along segment prev_2d -> curr_2d to hole_2d
		var curr_2d := Vector2(pos.x, pos.z)
		var seg := curr_2d - prev_2d
		var seg_len_sq := seg.length_squared()
		var t := clampf((hole_2d - prev_2d).dot(seg) / seg_len_sq, 0.0, 1.0) if seg_len_sq > 1e-8 else 0.0
		var closest := prev_2d + seg * t
		var d := closest.distance_to(hole_2d)
		if d < min_dist:
			min_dist = d
			arrival_speed = Vector2(vel.x, vel.z).length()

	return {
		"min_dist": min_dist,
		"arrival_speed": arrival_speed,
	}
