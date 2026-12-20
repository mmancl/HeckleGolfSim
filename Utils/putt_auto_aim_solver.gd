class_name PuttAutoAimSolver
extends RefCounted

## Exact putting physics simulator, break-compensating auto-aim solver, and
## putt-speed-for-distance calculator synchronized with OpenFairway BallPhysics.cs
## and Player/ball.gd.

const BALL_MASS := 0.04592623
const BALL_RADIUS := 0.021335
const GRAVITY := 9.81
const MPS_TO_MPH := 2.23693629
const MPH_TO_MPS := 1.0 / 2.23693629
const YARDS_TO_METERS := 0.9144
const METERS_TO_YARDS := 1.0 / 0.9144

# Synchronized with SurfacePhysicsCatalog.cs (Green) and BallPhysics.cs
const GREEN_BASE_ROLLING_FRICTION := 0.056
const GREEN_BASE_GRASS_VISCOSITY := 0.0009
const BALL_BASE_SLOPE_FORCE_SCALE := 0.5
const PUTT_HIGH_SPEED_THRESHOLD_MPS := 2.7
const PUTT_EXCESS_SPEED_DRAG_COEFF := 0.30
const PUTT_HIGH_SPEED_FRICTION_MAX_MULT := 4.5
const SLOPE_HOLD_SPEED_MPS := 0.6
const STOP_SPEED_MPS := 0.12
const MIN_PUTT_SPEED_MPH := 1.5
const MAX_PUTT_SPEED_MPH := 44.9
const CUP_CAPTURE_RADIUS_M := 0.054
const LINE_SURFACE_OFFSET_M := 0.018


static func get_putt_rolling_friction_multiplier(flat_speed_mps: float) -> float:
	if flat_speed_mps <= PUTT_HIGH_SPEED_THRESHOLD_MPS:
		return 1.0
	var excess := flat_speed_mps - PUTT_HIGH_SPEED_THRESHOLD_MPS
	return minf(1.0 + PUTT_EXCESS_SPEED_DRAG_COEFF * excess * excess, PUTT_HIGH_SPEED_FRICTION_MAX_MULT)


static func get_effective_green_params(
	effective_green_speed: float = 5.0,
	green_resistance_scale: float = 1.0,
	slope_force_scale: float = BALL_BASE_SLOPE_FORCE_SCALE,
	is_rain: bool = false
) -> Dictionary:
	var speed_mult := 10.0 / maxf(2.0, effective_green_speed)
	var rain_mult := 2.5 if is_rain else 1.0
	var u_kr := GREEN_BASE_ROLLING_FRICTION * speed_mult * maxf(0.1, green_resistance_scale) * rain_mult
	var nu_g := GREEN_BASE_GRASS_VISCOSITY * maxf(0.1, green_resistance_scale) * rain_mult
	return {
		"u_kr": u_kr,
		"nu_g": nu_g,
		"slope_scale": maxf(0.0, slope_force_scale),
	}


static func get_runtime_green_params() -> Dictionary:
	var eff_green_speed := 5.0
	var green_res := 1.0
	var physics_slope_setting := 1.0
	var is_rain := RainPhysics.is_rain_active()

	var tree := Engine.get_main_loop() as SceneTree
	var gs: Node = tree.root.get_node_or_null("GlobalSettings") if (tree != null and tree.root != null) else null
	if gs != null:
		if gs.has_method("get_effective_green_speed"):
			eff_green_speed = float(gs.call("get_effective_green_speed"))
		if "range_settings" in gs and gs.range_settings != null:
			if "physics_green_resistance" in gs.range_settings:
				green_res = float(gs.range_settings.physics_green_resistance.value)
			if "physics_slope_scale" in gs.range_settings:
				physics_slope_setting = float(gs.range_settings.physics_slope_scale.value)

	var effective_slope_scale := BALL_BASE_SLOPE_FORCE_SCALE * physics_slope_setting
	return get_effective_green_params(eff_green_speed, green_res, effective_slope_scale, is_rain)


## Simulates 1D putt rollout distance (meters) on a uniform grade (elev_diff_m over
## nominal_dist_m) for a given initial launch speed (m/s), matching BallPhysics.cs.
static func simulate_1d_putt_distance_m(
	launch_speed_mps: float,
	grade_sin: float,
	params: Dictionary
) -> float:
	var u_kr := float(params.get("u_kr", 0.112))
	var nu_g := float(params.get("nu_g", 0.0009))
	var slope_scale := float(params.get("slope_scale", BALL_BASE_SLOPE_FORCE_SCALE))
	var drag_coeff := (6.0 * PI * BALL_RADIUS * nu_g) / BALL_MASS
	var dt := 1.0 / 120.0
	var v := maxf(0.0, launch_speed_mps)
	var dist := 0.0
	var clamped_grade := clampf(grade_sin, -0.30, 0.30)

	for _i in range(1800): # up to 15s
		if v <= STOP_SPEED_MPS:
			break
		var putt_mult := get_putt_rolling_friction_multiplier(v)
		var a_fric := -u_kr * putt_mult * GRAVITY
		var a_drag := -drag_coeff * v
		var a_slope := -GRAVITY * clamped_grade * slope_scale
		if v < SLOPE_HOLD_SPEED_MPS:
			a_slope *= clampf(v / SLOPE_HOLD_SPEED_MPS, 0.0, 1.0)
		var a_total := a_fric + a_drag + a_slope
		# If steep downhill accelerates forever, cap rollout distance cleanly
		if a_total >= 0.0 and dist > 250.0:
			return 250.0
		v += a_total * dt
		if v <= 0.0:
			break
		dist += v * dt

	return dist


## Computes the launch speed (mph) required for a putt to roll `distance_yards`
## taking into account green speed, rain, progressive high-speed friction, and elevation.
static func compute_putt_speed_for_distance_mph(
	distance_yards: float,
	elev_diff_m: float = 0.0,
	params: Dictionary = {}
) -> float:
	var p := params if not params.is_empty() else get_runtime_green_params()
	var target_dist_m := maxf(0.15, distance_yards * YARDS_TO_METERS)
	var grade_sin := clampf(elev_diff_m / maxf(target_dist_m, 0.5), -0.25, 0.25)

	var lo_mps := MIN_PUTT_SPEED_MPH * MPH_TO_MPS
	var hi_mps := MAX_PUTT_SPEED_MPH * MPH_TO_MPS

	# Quick check against upper bound
	var max_reach_m := simulate_1d_putt_distance_m(hi_mps, grade_sin, p)
	if target_dist_m >= max_reach_m:
		return MAX_PUTT_SPEED_MPH

	var min_reach_m := simulate_1d_putt_distance_m(lo_mps, grade_sin, p)
	if target_dist_m <= min_reach_m:
		return MIN_PUTT_SPEED_MPH

	for _iter in range(18):
		var mid := 0.5 * (lo_mps + hi_mps)
		var reach := simulate_1d_putt_distance_m(mid, grade_sin, p)
		if reach < target_dist_m:
			lo_mps = mid
		else:
			hi_mps = mid
		if absf(reach - target_dist_m) < 0.02:
			return clampf(mid * MPS_TO_MPH, MIN_PUTT_SPEED_MPH, MAX_PUTT_SPEED_MPH)

	return clampf(0.5 * (lo_mps + hi_mps) * MPS_TO_MPH, MIN_PUTT_SPEED_MPH, MAX_PUTT_SPEED_MPH)


## Local corridor-oriented bilinear heightfield cache built once per solve so
## 25+ solver iterations run with zero per-step raycasts and fine-resolution normals
## along the ball-to-hole path.
class HeightGrid:
	var origin_2d: Vector2
	var dir_u: Vector2
	var dir_v: Vector2
	var u_min: float
	var v_min: float
	var cell_u: float
	var cell_v: float
	var nu: int
	var nv: int
	var heights: PackedFloat32Array

	func _init(
		p_origin_2d: Vector2,
		p_dir_u: Vector2,
		p_dir_v: Vector2,
		p_u_min: float,
		p_v_min: float,
		p_cell_u: float,
		p_cell_v: float,
		p_nu: int,
		p_nv: int,
		height_fn: Callable
	) -> void:
		origin_2d = p_origin_2d
		dir_u = p_dir_u
		dir_v = p_dir_v
		u_min = p_u_min
		v_min = p_v_min
		cell_u = p_cell_u
		cell_v = p_cell_v
		nu = p_nu
		nv = p_nv
		heights = PackedFloat32Array()
		heights.resize(nu * nv)
		for iv in range(nv):
			var v := v_min + float(iv) * cell_v
			var row_off := iv * nu
			for iu in range(nu):
				var u := u_min + float(iu) * cell_u
				var wp := origin_2d + dir_u * u + dir_v * v
				heights[row_off + iu] = float(height_fn.call(wp.x, wp.y))

	func sample_height(x: float, z: float) -> float:
		var rel := Vector2(x, z) - origin_2d
		var u := rel.dot(dir_u)
		var v := rel.dot(dir_v)
		var fu := clampf((u - u_min) / cell_u, 0.0, float(nu - 1) - 0.0001)
		var fv := clampf((v - v_min) / cell_v, 0.0, float(nv - 1) - 0.0001)
		var iu := int(floor(fu))
		var iv := int(floor(fv))
		var tu := fu - float(iu)
		var tv := fv - float(iv)
		var row0 := iv * nu
		var row1 := (iv + 1) * nu
		var h00 := heights[row0 + iu]
		var h10 := heights[row0 + iu + 1]
		var h01 := heights[row1 + iu]
		var h11 := heights[row1 + iu + 1]
		var h0 := lerpf(h00, h10, tu)
		var h1 := lerpf(h01, h11, tu)
		return lerpf(h0, h1, tv)

	func sample_normal(x: float, z: float) -> Vector3:
		var eps := maxf(0.10, minf(cell_u, cell_v) * 0.5)
		var hx0 := sample_height(x - eps, z)
		var hx1 := sample_height(x + eps, z)
		var hz0 := sample_height(x, z - eps)
		var hz1 := sample_height(x, z + eps)
		var dhdx := (hx1 - hx0) / (2.0 * eps)
		var dhdz := (hz1 - hz0) / (2.0 * eps)
		return Vector3(-dhdx, 1.0, -dhdz).normalized()


static func _build_height_grid(ball_pos: Vector3, hole_pos: Vector3, height_fn: Callable) -> HeightGrid:
	var ball_2d := Vector2(ball_pos.x, ball_pos.z)
	var hole_2d := Vector2(hole_pos.x, hole_pos.z)
	var diff_2d := hole_2d - ball_2d
	var dist_2d := diff_2d.length()
	var dir_u := diff_2d / dist_2d if dist_2d > 0.001 else Vector2.RIGHT
	var dir_v := Vector2(-dir_u.y, dir_u.x)

	var u_min := -0.5
	var u_max := dist_2d + clampf(dist_2d * 0.15, 1.5, 3.0)
	var half_w := clampf(dist_2d * 0.35, 1.5, 6.0)
	var span_u := u_max - u_min
	var span_v := 2.0 * half_w

	var nu := clampi(int(ceil(span_u / 0.25)) + 1, 8, 28)
	var nv := clampi(int(ceil(span_v / 0.25)) + 1, 7, 17)
	var cell_u := span_u / float(nu - 1)
	var cell_v := span_v / float(nv - 1)
	return HeightGrid.new(ball_2d, dir_u, dir_v, u_min, -half_w, cell_u, cell_v, nu, nv, height_fn)


static func _simulate_putt_on_grid(
	ball_pos: Vector3,
	hole_pos: Vector3,
	angle_rad: float,
	launch_speed_mps: float,
	grid: HeightGrid,
	params: Dictionary,
	record_points: bool = false,
	stop_after_hole_m: float = 0.45
) -> Dictionary:
	var u_kr := float(params.get("u_kr", 0.112))
	var nu_g := float(params.get("nu_g", 0.0009))
	var slope_scale := float(params.get("slope_scale", BALL_BASE_SLOPE_FORCE_SCALE))
	var drag_coeff := (6.0 * PI * BALL_RADIUS * nu_g) / BALL_MASS

	var ball_2d := Vector2(ball_pos.x, ball_pos.z)
	var hole_2d := Vector2(hole_pos.x, hole_pos.z)
	var to_hole := hole_2d - ball_2d
	var hole_dist := maxf(0.05, to_hole.length())
	var to_hole_dir := to_hole / hole_dist
	var perp_dir := Vector2(-to_hole_dir.y, to_hole_dir.x)

	var pos_2d := ball_2d
	# Match Player/ball.gd launch projection onto initial slope normal
	var n0 := grid.sample_normal(pos_2d.x, pos_2d.y)
	var vel_3d := Vector3(cos(angle_rad), 0.0, sin(angle_rad)) * launch_speed_mps
	vel_3d = vel_3d - n0 * vel_3d.dot(n0)
	if vel_3d.length_squared() > 0.000001:
		vel_3d = vel_3d.normalized() * launch_speed_mps
	var dt := 1.0 / 60.0

	var min_dist_to_hole := hole_dist
	var closest_lateral_err := 0.0
	var closest_along := 0.0
	var crossed_hole_plane := false
	var cross_lateral_err := 0.0
	var speed_at_hole := 0.0
	var max_along := 0.0
	var passed_hole := false
	var dist_after_hole := 0.0

	var points := PackedVector3Array()
	var last_recorded_2d := pos_2d
	if record_points:
		points.append(Vector3(pos_2d.x, grid.sample_height(pos_2d.x, pos_2d.y) + LINE_SURFACE_OFFSET_M, pos_2d.y))

	for _step in range(600): # up to 10 seconds
		var speed := vel_3d.length()
		if speed < STOP_SPEED_MPS:
			break

		var n := grid.sample_normal(pos_2d.x, pos_2d.y)
		var v_tan := vel_3d - n * vel_3d.dot(n)
		var flat_speed := v_tan.length()

		var putt_mult := get_putt_rolling_friction_multiplier(flat_speed)
		var fric_mag := u_kr * putt_mult * GRAVITY
		var inv_fs := 1.0 / maxf(flat_speed, 0.001)
		var ax := -v_tan.x * inv_fs * fric_mag - drag_coeff * vel_3d.x
		var az := -v_tan.z * inv_fs * fric_mag - drag_coeff * vel_3d.z

		var slope_x := GRAVITY * n.x * n.y * slope_scale
		var slope_z := GRAVITY * n.z * n.y * slope_scale
		if speed < SLOPE_HOLD_SPEED_MPS:
			var hold := clampf(speed / SLOPE_HOLD_SPEED_MPS, 0.0, 1.0)
			slope_x *= hold
			slope_z *= hold

		ax += slope_x
		az += slope_z

		var prev_pos := pos_2d
		var prev_along := (prev_pos - ball_2d).dot(to_hole_dir)
		vel_3d.x += ax * dt
		vel_3d.z += az * dt

		pos_2d.x += vel_3d.x * dt
		pos_2d.y += vel_3d.z * dt

		# Project velocity onto new slope normal just like Player/ball.gd _handle_collision
		var n_next := grid.sample_normal(pos_2d.x, pos_2d.y)
		vel_3d = vel_3d - n_next * vel_3d.dot(n_next)

		if vel_3d.length() < STOP_SPEED_MPS:
			break

		var rel := pos_2d - ball_2d
		var along := rel.dot(to_hole_dir)
		if along > max_along:
			max_along = along

		var d_hole := pos_2d.distance_to(hole_2d)
		if d_hole < min_dist_to_hole:
			min_dist_to_hole = d_hole
			closest_lateral_err = (pos_2d - hole_2d).dot(perp_dir)
			closest_along = along

		if not crossed_hole_plane and prev_along < hole_dist and along >= hole_dist:
			crossed_hole_plane = true
			var frac := clampf((hole_dist - prev_along) / maxf(along - prev_along, 0.0001), 0.0, 1.0)
			var cross_pt := prev_pos.lerp(pos_2d, frac)
			cross_lateral_err = (cross_pt - hole_2d).dot(perp_dir)
			speed_at_hole = Vector2(vel_3d.x, vel_3d.z).length()
			var cross_d := cross_pt.distance_to(hole_2d)
			if cross_d < min_dist_to_hole:
				min_dist_to_hole = cross_d
				closest_lateral_err = cross_lateral_err
				closest_along = hole_dist

		if record_points:
			if pos_2d.distance_to(last_recorded_2d) >= 0.10:
				points.append(Vector3(pos_2d.x, grid.sample_height(pos_2d.x, pos_2d.y) + LINE_SURFACE_OFFSET_M, pos_2d.y))
				last_recorded_2d = pos_2d

		if crossed_hole_plane:
			if not passed_hole:
				passed_hole = true
			dist_after_hole = along - hole_dist
			if record_points and stop_after_hole_m >= 0.0 and dist_after_hole >= stop_after_hole_m:
				break
			if not record_points and dist_after_hole > maxf(1.2, hole_dist * 0.25):
				break

	if record_points and pos_2d.distance_to(last_recorded_2d) > 0.02:
		points.append(Vector3(pos_2d.x, grid.sample_height(pos_2d.x, pos_2d.y) + LINE_SURFACE_OFFSET_M, pos_2d.y))

	return {
		"min_dist_to_hole": min_dist_to_hole,
		"lateral_err": cross_lateral_err if crossed_hole_plane else closest_lateral_err,
		"crossed_hole_plane": crossed_hole_plane,
		"speed_at_hole": speed_at_hole,
		"max_along": max_along,
		"end_pos_2d": pos_2d,
		"points": points,
	}


static func _build_straight_aim_points(
	ball_pos: Vector3,
	aim_dir_2d: Vector2,
	length_m: float,
	grid: HeightGrid
) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var steps := clampi(int(ceil(length_m / 0.20)), 4, 96)
	var ball_2d := Vector2(ball_pos.x, ball_pos.z)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var p2 := ball_2d + aim_dir_2d * (length_m * t)
		var y := grid.sample_height(p2.x, p2.y) + LINE_SURFACE_OFFSET_M
		pts.append(Vector3(p2.x, y, p2.y))
	return pts


## Solves the optimal break-compensated aim direction and launch speed for a putt
## from `ball_pos` to `hole_pos`, and returns both the straight aim line points
## and the curved predicted roll path points.
static func solve_putt(
	ball_pos: Vector3,
	hole_pos: Vector3,
	height_fn: Callable,
	params: Dictionary = {}
) -> Dictionary:
	var p := params if not params.is_empty() else get_runtime_green_params()
	var diff_2d := Vector2(hole_pos.x - ball_pos.x, hole_pos.z - ball_pos.z)
	var dist_m := diff_2d.length()
	if dist_m < 0.05:
		return {
			"valid": false,
			"converged": false,
			"aim_dir": Vector3.RIGHT,
			"aim_yaw_offset_deg": 0.0,
			"aim_target_pos": hole_pos,
			"launch_speed_mps": MIN_PUTT_SPEED_MPH * MPH_TO_MPS,
			"launch_speed_mph": MIN_PUTT_SPEED_MPH,
			"path_points": PackedVector3Array(),
			"aim_line_points": PackedVector3Array(),
			"min_dist_to_hole": dist_m,
		}

	var grid := _build_height_grid(ball_pos, hole_pos, height_fn)
	var base_angle := atan2(diff_2d.y, diff_2d.x)
	var elev_diff := hole_pos.y - ball_pos.y
	var target_arrival_speed := clampf(0.65 + 0.015 * dist_m, 0.65, 1.00)

	# Initial speed guess: enough to reach ~0.65m (~2 ft) past the hole with capture pace
	var init_speed_mph := compute_putt_speed_for_distance_mph((dist_m + 0.65) * METERS_TO_YARDS, elev_diff, p)
	var speed := clampf(init_speed_mph * MPH_TO_MPS, MIN_PUTT_SPEED_MPH * MPH_TO_MPS, MAX_PUTT_SPEED_MPH * MPH_TO_MPS)
	var angle := base_angle

	var best_score := 1e9
	var best_angle := angle
	var best_speed := speed
	var best_min_dist := dist_m
	var converged := false

	var max_angle_offset := deg_to_rad(52.0)
	var prev_err := 0.0
	var has_prev_err := false
	var prev_angle := angle
	var prev_speed := speed

	for iter in range(28):
		var sim := _simulate_putt_on_grid(ball_pos, hole_pos, angle, speed, grid, p, false)
		var min_d := float(sim["min_dist_to_hole"])
		var crossed := bool(sim["crossed_hole_plane"])
		var lat_err := float(sim["lateral_err"])
		var spd_hole := float(sim["speed_at_hole"])
		var max_along := float(sim["max_along"])

		var speed_penalty := 0.0
		if crossed:
			speed_penalty = absf(spd_hole - target_arrival_speed) * 0.08
		else:
			speed_penalty = (hole_dist_safe(dist_m) - max_along) * 0.5 + 0.5
		var score := min_d + speed_penalty
		if score < best_score:
			best_score = score
			best_angle = angle
			best_speed = speed
			best_min_dist = min_d

		if crossed and min_d < 0.008 and spd_hole >= 0.50 and spd_hole <= 1.15:
			converged = true
			best_angle = angle
			best_speed = speed
			best_min_dist = min_d
			break

		var next_speed := speed
		# Adjust speed first so the putt reaches the hole plane with ideal capture speed
		if not crossed:
			var shortfall := maxf(0.20, dist_m + 0.65 - max_along)
			var u_kr := float(p.get("u_kr", 0.112))
			var boost_sq := 2.0 * maxf(0.05, u_kr) * GRAVITY * shortfall * 0.85
			next_speed = clampf(sqrt(speed * speed + boost_sq), MIN_PUTT_SPEED_MPH * MPH_TO_MPS, MAX_PUTT_SPEED_MPH * MPH_TO_MPS)
		else:
			var spd_diff := spd_hole - target_arrival_speed
			if absf(spd_diff) > 0.06:
				var delta_v2 := (target_arrival_speed * target_arrival_speed - spd_hole * spd_hole) * 0.65
				var new_v2 := maxf(pow(MIN_PUTT_SPEED_MPH * MPH_TO_MPS, 2.0), speed * speed + delta_v2)
				next_speed = clampf(sqrt(new_v2), MIN_PUTT_SPEED_MPH * MPH_TO_MPS, MAX_PUTT_SPEED_MPH * MPH_TO_MPS)

		# Adjust aim angle to cancel lateral break; avoid secant step when speed jumped significantly
		var speed_stable := absf(speed - prev_speed) < 0.08
		var d_angle := 0.0
		if has_prev_err and speed_stable and absf(lat_err - prev_err) > 0.001 and absf(angle - prev_angle) > 0.00015:
			# Secant step for fast convergence on strong breaks
			var slope_err := (lat_err - prev_err) / (angle - prev_angle)
			if absf(slope_err) > 0.1:
				d_angle = clampf(-lat_err / slope_err, -deg_to_rad(14.0), deg_to_rad(14.0)) * 0.85
			else:
				d_angle = -atan2(lat_err, maxf(dist_m, 0.5)) * 0.80
		else:
			d_angle = -atan2(lat_err, maxf(dist_m, 0.5)) * 0.85

		prev_err = lat_err
		prev_angle = angle
		prev_speed = speed
		has_prev_err = true
		speed = next_speed
		angle = clampf(angle + d_angle, base_angle - max_angle_offset, base_angle + max_angle_offset)

	# Place aim_target_pos slightly past the hole along the break-compensated aim line
	# so the ball path still rolls directly over the hole and Hit Aim Distance launches
	# with enough pace to reach and drop into the cup instead of dying short.
	var grade_sin := clampf(elev_diff / maxf(dist_m, 0.5), -0.25, 0.25)
	var solved_reach_m := simulate_1d_putt_distance_m(best_speed, grade_sin, p)
	var past_hole_margin_m := clampf(solved_reach_m - dist_m, 0.50, 1.35)
	var aim_dist_m := dist_m + past_hole_margin_m

	var final_sim := _simulate_putt_on_grid(ball_pos, hole_pos, best_angle, best_speed, grid, p, true, minf(past_hole_margin_m, 0.90))
	var aim_dir_2d := Vector2(cos(best_angle), sin(best_angle))
	var aim_dir_3d := Vector3(aim_dir_2d.x, 0.0, aim_dir_2d.y).normalized()
	var aim_pt_2d := Vector2(ball_pos.x, ball_pos.z) + aim_dir_2d * aim_dist_m
	var aim_target_pos := Vector3(aim_pt_2d.x, grid.sample_height(aim_pt_2d.x, aim_pt_2d.y), aim_pt_2d.y)
	var aim_line_points := _build_straight_aim_points(ball_pos, aim_dir_2d, aim_dist_m, grid)

	return {
		"valid": true,
		"converged": converged or best_min_dist <= CUP_CAPTURE_RADIUS_M,
		"aim_dir": aim_dir_3d,
		"aim_angle_rad": best_angle,
		"aim_yaw_offset_deg": rad_to_deg(-best_angle),
		"aim_target_pos": aim_target_pos,
		"launch_speed_mps": best_speed,
		"launch_speed_mph": best_speed * MPS_TO_MPH,
		"path_points": final_sim["points"],
		"aim_line_points": aim_line_points,
		"min_dist_to_hole": best_min_dist,
	}


## Given an arbitrary current aim target (e.g. after manual aim adjustment while
## Auto Aim Putt is active), generates both the straight aim line and the curved
## predicted roll path for a putt aimed toward `aim_target_pos`.
static func predict_putt_guides_for_aim(
	ball_pos: Vector3,
	aim_target_pos: Vector3,
	hole_pos: Vector3,
	height_fn: Callable,
	params: Dictionary = {},
	override_speed_mps: float = -1.0
) -> Dictionary:
	var p := params if not params.is_empty() else get_runtime_green_params()
	var aim_diff_2d := Vector2(aim_target_pos.x - ball_pos.x, aim_target_pos.z - ball_pos.z)
	var aim_dist_m := aim_diff_2d.length()
	if aim_dist_m < 0.05:
		return {
			"valid": false,
			"path_points": PackedVector3Array(),
			"aim_line_points": PackedVector3Array(),
		}

	var ref_pos := hole_pos if not hole_pos.is_zero_approx() else aim_target_pos
	var grid_target := aim_target_pos if aim_dist_m > Vector2(ref_pos.x - ball_pos.x, ref_pos.z - ball_pos.z).length() else ref_pos
	var grid := _build_height_grid(ball_pos, grid_target, height_fn)
	var aim_angle := atan2(aim_diff_2d.y, aim_diff_2d.x)
	var aim_dir_2d := aim_diff_2d / aim_dist_m
	var hole_dist_m := Vector2(ref_pos.x - ball_pos.x, ref_pos.z - ball_pos.z).length()

	var speed_mps := override_speed_mps
	if speed_mps <= 0.0:
		var target_dist_m := clampf(aim_dist_m, 0.25, 45.0)
		var elev_diff := aim_target_pos.y - ball_pos.y
		var spd_mph := compute_putt_speed_for_distance_mph(target_dist_m * METERS_TO_YARDS, elev_diff, p)
		speed_mps = clampf(spd_mph * MPH_TO_MPS, MIN_PUTT_SPEED_MPH * MPH_TO_MPS, MAX_PUTT_SPEED_MPH * MPH_TO_MPS)

	var line_len := clampf(aim_dist_m, 0.30, 40.0)
	var past_hole_draw_m := clampf(maxf(0.45, aim_dist_m - hole_dist_m + 0.25), 0.45, 25.0)
	var sim := _simulate_putt_on_grid(ball_pos, ref_pos, aim_angle, speed_mps, grid, p, true, past_hole_draw_m)
	var aim_line_points := _build_straight_aim_points(ball_pos, aim_dir_2d, line_len, grid)

	return {
		"valid": true,
		"path_points": sim["points"],
		"aim_line_points": aim_line_points,
		"launch_speed_mps": speed_mps,
		"launch_speed_mph": speed_mps * MPS_TO_MPH,
	}


static func hole_dist_safe(dist_m: float) -> float:
	return maxf(0.05, dist_m)
