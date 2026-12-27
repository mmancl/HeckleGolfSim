class_name HoleFlyoverCamera
extends Camera3D

signal flyover_finished
signal flyover_cancelled

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const BroadcastCameraControllerGD = preload("res://HighFidelity/Cameras/broadcast_camera_controller.gd")
const HighFidelityLightingGD = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")

@export var min_height_above_ground: float = 4.0
@export var green_orbit_duration: float = 3.6
@export var end_hold_duration: float = 0.55

var is_active: bool = false
var course_node: Node = null
var total_duration: float = 14.0
var flight_duration: float = 9.85
var elapsed_time: float = 0.0

var _previous_camera: Camera3D = null
var _centerline_curve: Curve3D = null
var _camera_xz_curve: Curve3D = null
var _total_curve_length: float = 0.0
var _total_camera_curve_length: float = 0.0
var _orbit_start_s: float = 0.0
var _lead_in_length: float = 8.0
var _hole_path_length: float = 0.0
var _orbit_radius: float = 22.0
var _approach_dir_2d: Vector2 = Vector2.RIGHT
var _v_cruise: float = 30.0
var _v_orbit: float = 18.0
var _tee_pos: Vector3 = Vector3.ZERO
var _pin_pos: Vector3 = Vector3.ZERO
var _smoothed_look_target: Vector3 = Vector3.ZERO
var _has_initial_look: bool = false

var _hud_canvas: CanvasLayer = null
var _cancel_btn: Button = null

var _saved_viewport_aa: bool = false
var _prev_use_taa: bool = false
var _prev_msaa_3d: int = Viewport.MSAA_DISABLED


func _ready() -> void:
	# Camera moves every render frame in _process(); disabling physics interpolation prevents
	# stale-transform jitter and corrupted temporal reprojection during fast aerial flight.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	set_process(false)
	set_process_unhandled_input(false)


func start_flyover(
	tee_pos: Vector3,
	pin_pos: Vector3,
	hole_config: Dictionary = {},
	from_camera: Camera3D = null,
	course: Node = null
) -> bool:
	if is_active:
		_teardown(false)

	var tee_2d := Vector2(tee_pos.x, tee_pos.z)
	var pin_2d := Vector2(pin_pos.x, pin_pos.z)
	if tee_2d.distance_to(pin_2d) < 8.0:
		return false

	course_node = course
	_tee_pos = tee_pos
	_pin_pos = pin_pos

	var waypoints_2d := build_ground_waypoints_2d(tee_pos, pin_pos, hole_config, course_node)
	if waypoints_2d.size() < 2:
		return false

	_build_centerline_curve(waypoints_2d)
	if _centerline_curve == null or _total_curve_length < 10.0:
		return false

	_hole_path_length = maxf(_total_curve_length - _lead_in_length, 10.0)
	_build_camera_xz_curve()
	if _camera_xz_curve == null or _total_camera_curve_length < 12.0:
		return false

	# Brisker flight down the hole path followed by a smooth 180-degree half-circle around
	# the green so the camera finishes behind the green facing back down the approach path.
	flight_duration = clampf(4.6 + _hole_path_length * 0.0145, 5.8, 11.8)
	_compute_velocity_profile()
	total_duration = flight_duration + green_orbit_duration + end_hold_duration
	elapsed_time = 0.0
	_has_initial_look = false

	if from_camera == null:
		var vp := get_viewport()
		if vp != null:
			from_camera = vp.get_camera_3d()

	if from_camera != null and from_camera != self:
		_previous_camera = from_camera
		keep_aspect = from_camera.keep_aspect
		fov = clampf(from_camera.fov, 55.0, 75.0)
		near = from_camera.near
		far = maxf(from_camera.far, 2500.0)
		cull_mask = from_camera.cull_mask
	else:
		fov = 62.0
		near = 0.1
		far = 2500.0

	# Keep Hole 2..18 flyovers identical in clarity and exposure to Hole 1:
	# - Respect the user's dof_enabled setting (default false).
	# - On Ultra without explicit DoF enabled, share the Ultra CameraAttributesPhysical so the entire hole
	#   stays tack-sharp from tee to horizon with zero short-range bokeh blur.
	var is_ultra_fly := false
	var dof_setting_on := false
	var tree_fly := get_tree()
	if tree_fly != null and tree_fly.root != null:
		var gs_fly := tree_fly.root.get_node_or_null("GlobalSettings")
		if gs_fly != null:
			if gs_fly.has_method("get_graphics_quality"):
				is_ultra_fly = (str(gs_fly.get_graphics_quality()) == "Ultra")
			if gs_fly.get("range_settings") != null and "dof_enabled" in gs_fly.range_settings:
				dof_setting_on = bool(gs_fly.range_settings.dof_enabled.value)
	if is_ultra_fly and not dof_setting_on:
		attributes = HighFidelityLightingGD.get_ultra_physical_camera_attributes()
	else:
		var fly_attrs := CameraAttributesPractical.new()
		if dof_setting_on:
			var hole_focus_dist := maxf(320.0, _hole_path_length * 0.95 + 120.0)
			BroadcastCameraControllerGD.apply_optical_dof(fly_attrs, BroadcastCameraControllerGD.CameraMode.MODE_FLYOVER, hole_focus_dist, is_ultra_fly)
		else:
			fly_attrs.dof_blur_far_enabled = false
			fly_attrs.dof_blur_near_enabled = false
		attributes = fly_attrs

	# Temporarily switch off TAA during high-speed flyover motion (Godot 4 Forward+ TAA smears
	# fast aerial camera sweeps over foliage/turf); use crisp 4x MSAA and restore cleanly on exit.
	var fly_vp := get_viewport()
	if fly_vp != null and not _saved_viewport_aa:
		if "use_taa" in fly_vp:
			_prev_use_taa = bool(fly_vp.use_taa)
			if _prev_use_taa:
				fly_vp.use_taa = false
		if "msaa_3d" in fly_vp:
			_prev_msaa_3d = int(fly_vp.msaa_3d)
			if _prev_use_taa and _prev_msaa_3d < Viewport.MSAA_4X:
				fly_vp.msaa_3d = Viewport.MSAA_4X
		_saved_viewport_aa = true

	if has_node("/root/ScreenOffsetManager"):
		var som = get_node("/root/ScreenOffsetManager")
		som.call("set_suppressed", true)

	is_active = true
	_apply_flyover_pose(0.0, 0.0)
	reset_physics_interpolation()
	make_current()

	_create_hud()
	set_process(true)
	set_process_unhandled_input(true)
	return true


func cancel(restore_camera: bool = true) -> void:
	if not is_active:
		return
	_teardown(restore_camera)
	emit_signal("flyover_cancelled")


func finish(restore_camera: bool = true) -> void:
	if not is_active:
		return
	_teardown(restore_camera)
	emit_signal("flyover_finished")


func get_cancel_button() -> Button:
	return _cancel_btn


func get_progress_ratio() -> float:
	if total_duration <= 0.001:
		return 1.0
	return clampf(elapsed_time / total_duration, 0.0, 1.0)


func _restore_viewport_aa() -> void:
	if not _saved_viewport_aa:
		return
	_saved_viewport_aa = false
	var fly_vp := get_viewport()
	if fly_vp == null:
		return
	if "use_taa" in fly_vp:
		fly_vp.use_taa = _prev_use_taa
	if "msaa_3d" in fly_vp:
		fly_vp.msaa_3d = _prev_msaa_3d


func _teardown(restore_camera: bool) -> void:
	is_active = false
	set_process(false)
	set_process_unhandled_input(false)
	_restore_viewport_aa()

	if _hud_canvas != null and is_instance_valid(_hud_canvas):
		_hud_canvas.queue_free()
	_hud_canvas = null
	_cancel_btn = null

	if has_node("/root/ScreenOffsetManager"):
		var som = get_node("/root/ScreenOffsetManager")
		som.call("set_suppressed", false)

	if restore_camera:
		if _previous_camera != null and is_instance_valid(_previous_camera):
			_previous_camera.make_current()
		elif course_node != null and course_node.has_node("Camera3D"):
			var c3d := course_node.get_node_or_null("Camera3D") as Camera3D
			if c3d != null:
				c3d.make_current()


func _exit_tree() -> void:
	_restore_viewport_aa()
	if _hud_canvas != null and is_instance_valid(_hud_canvas):
		_hud_canvas.queue_free()
		_hud_canvas = null
	if is_active and has_node("/root/ScreenOffsetManager"):
		var som = get_node("/root/ScreenOffsetManager")
		som.call("set_suppressed", false)


func _process(delta: float) -> void:
	if not is_active:
		return

	var sm = get_node_or_null("/root/SceneManager")
	if sm != null and "_is_loading_course" in sm and bool(sm._is_loading_course):
		if _hud_canvas != null and is_instance_valid(_hud_canvas):
			_hud_canvas.visible = false
		return
	if _hud_canvas != null and is_instance_valid(_hud_canvas) and not _hud_canvas.visible:
		_hud_canvas.visible = true

	elapsed_time += maxf(delta, 0.0)
	if elapsed_time >= total_duration:
		_apply_flyover_pose(total_duration, delta)
		finish(true)
		return

	_apply_flyover_pose(elapsed_time, delta)


func _unhandled_input(event: InputEvent) -> void:
	if not is_active:
		return

	if not (((event is InputEventKey and not event.echo) or event is InputEventJoypadButton) and event.is_pressed()):
		return

	# Do not intercept Escape/Enter if a modal, settings layer, or scorecard is open
	var parent_ctrl := get_parent()
	if parent_ctrl != null:
		if "hud_scorecard" in parent_ctrl and parent_ctrl.hud_scorecard != null and parent_ctrl.hud_scorecard.visible:
			return
		if "hud_overview" in parent_ctrl and parent_ctrl.hud_overview != null and parent_ctrl.hud_overview.visible:
			return
		if parent_ctrl.has_method("is_any_dialog_open") and bool(parent_ctrl.call("is_any_dialog_open")):
			return
	if course_node != null and course_node.has_method("is_any_dialog_open") and bool(course_node.call("is_any_dialog_open")):
		return

	var is_escape: bool = (event is InputEventKey and (event as InputEventKey).keycode == KEY_ESCAPE) or event.is_action_pressed("ui_cancel")
	var is_space: bool = event is InputEventKey and (event as InputEventKey).keycode == KEY_SPACE
	var is_skip_action: bool = InputMap.has_action("skip_flight") and event.is_action_pressed("skip_flight")
	var is_joy_b: bool = event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == JOY_BUTTON_B
	var is_accept: bool = event.is_action_pressed("ui_accept") or (event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == JOY_BUTTON_A)

	var vp := get_viewport()
	var focused := vp.gui_get_focus_owner() if vp != null else null
	var other_ui_focused := focused != null and focused != _cancel_btn and focused.is_visible_in_tree()

	if is_escape or is_space or is_skip_action or is_joy_b or (is_accept and not other_ui_focused):
		if vp != null:
			vp.set_input_as_handled()
		cancel(true)


static func build_ground_waypoints_2d(
	tee_pos: Vector3,
	pin_pos: Vector3,
	hole_config: Dictionary = {},
	course: Node = null
) -> Array[Vector2]:
	var tee_2d := Vector2(tee_pos.x, tee_pos.z)
	var pin_2d := Vector2(pin_pos.x, pin_pos.z)
	if tee_2d.distance_to(pin_2d) < 1.0:
		return [tee_2d, pin_2d]

	var path_arr = hole_config.get("Hole Path", hole_config.get("HolePath", []))
	var raw_pts: Array[Vector2] = []
	if typeof(path_arr) == TYPE_ARRAY and path_arr.size() >= 2:
		for pt in path_arr:
			if typeof(pt) == TYPE_ARRAY and pt.size() >= 2:
				var p2 := Vector2(float(pt[0]), float(pt[1]))
				if raw_pts.is_empty() or raw_pts[raw_pts.size() - 1].distance_to(p2) > 1.0:
					raw_pts.append(p2)
			elif typeof(pt) == TYPE_VECTOR2:
				var p2_v2: Vector2 = pt
				if raw_pts.is_empty() or raw_pts[raw_pts.size() - 1].distance_to(p2_v2) > 1.0:
					raw_pts.append(p2_v2)
			elif typeof(pt) == TYPE_VECTOR3:
				var v3: Vector3 = pt
				var p2_v3 := Vector2(v3.x, v3.z)
				if raw_pts.is_empty() or raw_pts[raw_pts.size() - 1].distance_to(p2_v3) > 1.0:
					raw_pts.append(p2_v3)

	if raw_pts.size() >= 2:
		var last_raw: Vector2 = raw_pts[raw_pts.size() - 1]
		var fwd_cost: float = raw_pts[0].distance_to(tee_2d) + last_raw.distance_to(pin_2d)
		var rev_cost: float = last_raw.distance_to(tee_2d) + raw_pts[0].distance_to(pin_2d)
		if rev_cost + 1.0 < fwd_cost:
			raw_pts.reverse()

		var cum_dists: Array[float] = [0.0]
		for i in range(raw_pts.size() - 1):
			var prev_cum: float = cum_dists[cum_dists.size() - 1]
			cum_dists.append(prev_cum + raw_pts[i].distance_to(raw_pts[i + 1]))

		var tee_proj := _project_on_polyline(tee_2d, raw_pts)
		var pin_proj := _project_on_polyline(pin_2d, raw_pts)

		var waypoints: Array[Vector2] = [tee_2d]
		if pin_proj > tee_proj + 16.0:
			for i in range(raw_pts.size()):
				var d := cum_dists[i]
				if d > tee_proj + 10.0 and d < pin_proj - 10.0:
					if waypoints[waypoints.size() - 1].distance_to(raw_pts[i]) >= 8.0 and raw_pts[i].distance_to(pin_2d) >= 10.0:
						waypoints.append(raw_pts[i])
		waypoints.append(pin_2d)
		return waypoints

	# Fallback when no explicit Hole Path exists: scan fairway corridor stepping stones on Par 4/5 holes
	var fallback_pts: Array[Vector2] = [tee_2d]
	var direct_dist := tee_2d.distance_to(pin_2d)
	if direct_dist > 130.0 and course != null and course.has_method("_find_fairway_midpoint_at_radius"):
		var max_steps := int(clampf(floor(direct_dist / 65.0), 1.0, 8.0))
		for _step_i in range(max_steps):
			var last_pt: Vector2 = fallback_pts[fallback_pts.size() - 1]
			var rem: float = last_pt.distance_to(pin_2d)
			if rem <= 70.0:
				break
			var ref_dir: Vector2 = (pin_2d - last_pt).normalized()
			var step_r: float = minf(65.0, rem * 0.5)
			var mid_val = course.call("_find_fairway_midpoint_at_radius", last_pt, ref_dir, step_r, hole_config, {}, pin_2d)
			if typeof(mid_val) == TYPE_VECTOR2 and mid_val != Vector2.ZERO:
				var mid_2d: Vector2 = mid_val
				if (mid_2d - last_pt).normalized().dot(ref_dir) > 0.55 and mid_2d.distance_to(pin_2d) > 35.0:
					fallback_pts.append(mid_2d)
					continue
			fallback_pts.append(last_pt + ref_dir * step_r)

	fallback_pts.append(pin_2d)
	return fallback_pts


static func _project_on_polyline(pt: Vector2, polyline: Array[Vector2]) -> float:
	if polyline.size() < 2:
		return 0.0
	var best_dist_sq := INF
	var best_progress := 0.0
	var accum := 0.0
	for i in range(polyline.size() - 1):
		var a := polyline[i]
		var b := polyline[i + 1]
		var ab := b - a
		var len_ab := ab.length()
		if len_ab < 0.001:
			continue
		var t := clampf((pt - a).dot(ab) / (len_ab * len_ab), 0.0, 1.0)
		var proj := a + ab * t
		var d_sq := pt.distance_squared_to(proj)
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best_progress = accum + len_ab * t
		accum += len_ab
	return best_progress


func _build_centerline_curve(waypoints_2d: Array[Vector2]) -> void:
	# Subdivide very long segments so Catmull-Rom tangents track straight fairways & doglegs cleanly
	var dense_2d: Array[Vector2] = []
	var first_dir := (waypoints_2d[1] - waypoints_2d[0]).normalized()
	if first_dir.is_zero_approx():
		first_dir = Vector2.RIGHT

	_lead_in_length = 8.0
	var lead_in_pt := waypoints_2d[0] - first_dir * _lead_in_length
	dense_2d.append(lead_in_pt)

	for i in range(waypoints_2d.size() - 1):
		var a := waypoints_2d[i]
		var b := waypoints_2d[i + 1]
		var seg_len := a.distance_to(b)
		var subdivs := maxi(1, int(ceil(seg_len / 32.0)))
		for s in range(subdivs):
			var pt := a.lerp(b, float(s) / float(subdivs))
			if dense_2d.is_empty() or dense_2d[dense_2d.size() - 1].distance_to(pt) > 1.5:
				dense_2d.append(pt)
	var final_wp: Vector2 = waypoints_2d[waypoints_2d.size() - 1]
	if dense_2d[dense_2d.size() - 1].distance_to(final_wp) > 0.5:
		dense_2d.append(final_wp)

	_centerline_curve = _create_smooth_xz_curve(dense_2d)
	_total_curve_length = _centerline_curve.get_baked_length()


static func _create_smooth_xz_curve(pts_2d: Array[Vector2], bake_step: float = 1.5) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = bake_step
	var n := pts_2d.size()
	for i in range(n):
		var p_curr := Vector3(pts_2d[i].x, 0.0, pts_2d[i].y)
		var p_prev := Vector3(pts_2d[maxi(i - 1, 0)].x, 0.0, pts_2d[maxi(i - 1, 0)].y)
		var p_next := Vector3(pts_2d[mini(i + 1, n - 1)].x, 0.0, pts_2d[mini(i + 1, n - 1)].y)

		var raw_tangent := (p_next - p_prev) * 0.28
		var prev_len := p_curr.distance_to(p_prev)
		var next_len := p_curr.distance_to(p_next)

		var in_handle := -raw_tangent
		if i == 0 or prev_len < 0.01:
			in_handle = Vector3.ZERO
		elif in_handle.length() > prev_len * 0.38:
			in_handle = in_handle.normalized() * (prev_len * 0.38)

		var out_handle := raw_tangent
		if i == n - 1 or next_len < 0.01:
			out_handle = Vector3.ZERO
		elif out_handle.length() > next_len * 0.38:
			out_handle = out_handle.normalized() * (next_len * 0.38)

		curve.add_point(p_curr, in_handle, out_handle)
	return curve


func _build_camera_xz_curve() -> void:
	_orbit_radius = clampf(_hole_path_length * 0.15, 12.5, 16.8)
	var pin_2d := Vector2(_pin_pos.x, _pin_pos.z)
	var tee_2d := Vector2(_tee_pos.x, _tee_pos.z)

	var ref_s := maxf(0.0, _total_curve_length - maxf(_orbit_radius * 1.6, 25.0))
	var ref_pt3 := _centerline_curve.sample_baked(ref_s)
	var raw_app := pin_2d - Vector2(ref_pt3.x, ref_pt3.z)
	if raw_app.length_squared() > 0.01:
		_approach_dir_2d = raw_app.normalized()
	elif pin_2d.distance_squared_to(tee_2d) > 0.01:
		_approach_dir_2d = (pin_2d - tee_2d).normalized()
	else:
		_approach_dir_2d = Vector2.RIGHT

	# Pick the more open / lower-elevation lateral side around the green for the 180-degree half-circle
	var side_a := Vector2(-_approach_dir_2d.y, _approach_dir_2d.x)
	var side_b := -side_a
	var pos_a := pin_2d + side_a * _orbit_radius
	var pos_b := pin_2d + side_b * _orbit_radius
	var h_a := _get_terrain_height(pos_a.x, pos_a.y, _pin_pos.y)
	var h_b := _get_terrain_height(pos_b.x, pos_b.y, _pin_pos.y)
	var side_2d: Vector2 = side_a if h_a <= h_b + 0.25 else side_b

	var peel_dist := clampf(_orbit_radius * 1.75, 18.0, minf(38.5, _total_curve_length * 0.65))
	var centerline_end_s := maxf(4.0, _total_curve_length - peel_dist)

	var cam_pts_2d: Array[Vector2] = []
	var cl_steps := maxi(2, int(ceil(centerline_end_s / 16.0)))
	for i in range(cl_steps + 1):
		var s := centerline_end_s * (float(i) / float(cl_steps))
		var p3 := _centerline_curve.sample_baked(s)
		var p2 := Vector2(p3.x, p3.z)
		if cam_pts_2d.is_empty() or cam_pts_2d[cam_pts_2d.size() - 1].distance_to(p2) > 1.0:
			cam_pts_2d.append(p2)

	var pre_orbit_pts := cam_pts_2d.duplicate()

	# Smooth teardrop bridge onto the 180-degree semicircle around the green,
	# sweeping from the front-side of the green all the way to +_orbit_radius behind the pin.
	var bridge_pt := pin_2d - _approach_dir_2d * (_orbit_radius * 1.28) + side_2d * (_orbit_radius * 0.21)
	if cam_pts_2d[cam_pts_2d.size() - 1].distance_to(bridge_pt) > 1.5:
		cam_pts_2d.append(bridge_pt)

	var arc_steps := 10
	for step_i in range(arc_steps + 1):
		var theta := lerpf(deg_to_rad(30.0), PI, float(step_i) / float(arc_steps))
		var circle_pt := pin_2d - _approach_dir_2d * (cos(theta) * _orbit_radius) + side_2d * (sin(theta) * _orbit_radius)
		if cam_pts_2d[cam_pts_2d.size() - 1].distance_to(circle_pt) > 0.8:
			cam_pts_2d.append(circle_pt)

	_camera_xz_curve = _create_smooth_xz_curve(cam_pts_2d, 1.0)
	_total_camera_curve_length = _camera_xz_curve.get_baked_length()

	var pre_curve := _create_smooth_xz_curve(pre_orbit_pts, 1.0)
	_orbit_start_s = clampf(pre_curve.get_baked_length(), 4.0, maxf(_total_camera_curve_length - 10.0, 4.0))


func _compute_velocity_profile() -> void:
	var l1 := maxf(_orbit_start_s, 6.0)
	var l2 := maxf(_total_camera_curve_length - _orbit_start_s, 8.0)
	var t1 := maxf(flight_duration, 3.0)
	var t2 := maxf(green_orbit_duration, 1.8)
	var a1 := minf(1.0, t1 * 0.22)
	var b1 := minf(1.5, t1 * 0.30)
	var d2 := minf(1.3, t2 * 0.45)

	_v_orbit = l2 / maxf(t2 - 0.5 * d2, 0.25)
	var denom := maxf(t1 - 0.5 * a1 - 0.5 * b1, 0.25)
	var numer := l1 - 0.5 * b1 * _v_orbit
	if numer < denom * _v_orbit * 0.5:
		_v_cruise = maxf(l1 / t1, 4.0)
	else:
		_v_cruise = numer / denom


func _evaluate_camera_distance_at_time(t_sec: float) -> float:
	if t_sec <= 0.0:
		return 0.0
	var t1 := maxf(flight_duration, 3.0)
	var t2 := maxf(green_orbit_duration, 1.8)
	if t_sec >= t1 + t2:
		return _total_camera_curve_length

	var a1 := minf(1.0, t1 * 0.22)
	var b1 := minf(1.5, t1 * 0.30)
	var d2 := minf(1.3, t2 * 0.45)

	if t_sec <= a1:
		return 0.5 * _v_cruise * (t_sec - (a1 / PI) * sin((PI * t_sec) / maxf(a1, 0.001)))
	elif t_sec <= t1 - b1:
		return 0.5 * _v_cruise * a1 + _v_cruise * (t_sec - a1)
	elif t_sec <= t1:
		var tau := t_sec - (t1 - b1)
		var base_d := _v_cruise * (t1 - 0.5 * a1 - b1)
		var trans_d := 0.5 * (_v_cruise + _v_orbit) * tau + 0.5 * (_v_cruise - _v_orbit) * (b1 / PI) * sin((PI * tau) / maxf(b1, 0.001))
		return clampf(base_d + trans_d, 0.0, _orbit_start_s)
	elif t_sec <= t1 + (t2 - d2):
		var tau2 := t_sec - t1
		return clampf(_orbit_start_s + _v_orbit * tau2, _orbit_start_s, _total_camera_curve_length)
	else:
		var tau3 := t_sec - (t1 + t2 - d2)
		var pre_decel := _orbit_start_s + _v_orbit * (t2 - d2)
		var decel_d := 0.5 * _v_orbit * (tau3 + (d2 / PI) * sin((PI * tau3) / maxf(d2, 0.001)))
		return clampf(pre_decel + decel_d, _orbit_start_s, _total_camera_curve_length)


static func _smoothstep01(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / maxf(edge1 - edge0, 0.0001), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _get_terrain_height(x: float, z: float, fallback_y: float) -> float:
	if course_node != null and course_node.has_method("get_height"):
		return float(course_node.call("get_height", x, z))
	return fallback_y


func _get_smoothed_ground_along_curve(curve: Curve3D, total_len: float, s: float) -> float:
	var p0 := curve.sample_baked(clampf(s - 10.0, 0.0, total_len))
	var p1 := curve.sample_baked(clampf(s, 0.0, total_len))
	var p2 := curve.sample_baked(clampf(s + 10.0, 0.0, total_len))
	var fallback_y := lerpf(_tee_pos.y, _pin_pos.y, clampf(s / maxf(total_len, 1.0), 0.0, 1.0))
	var h0 := _get_terrain_height(p0.x, p0.z, fallback_y)
	var h1 := _get_terrain_height(p1.x, p1.z, fallback_y)
	var h2 := _get_terrain_height(p2.x, p2.z, fallback_y)
	return 0.25 * h0 + 0.50 * h1 + 0.25 * h2


func _apply_flyover_pose(t_sec: float, delta: float) -> void:
	if _centerline_curve == null or _camera_xz_curve == null:
		return

	var cruise_h := clampf(_hole_path_length * 0.055, 14.5, 24.0)
	var start_h := 6.5
	var orbit_h := clampf(_hole_path_length * 0.032, 11.5, 13.4)

	var s_cam := _evaluate_camera_distance_at_time(t_sec)
	var xz_pt := _camera_xz_curve.sample_baked(clampf(s_cam, 0.0, _total_camera_curve_length))
	var ground_smooth := _get_smoothed_ground_along_curve(_camera_xz_curve, _total_camera_curve_length, s_cam)
	var exact_ground := _get_terrain_height(xz_pt.x, xz_pt.z, _pin_pos.y)

	var cam_pos := Vector3.ZERO
	var desired_look := _pin_pos + Vector3(0.0, 1.1, 0.0)
	var pin_look := _pin_pos + Vector3(0.0, 1.1, 0.0)
	var reverse_fairway_look := _pin_pos - Vector3(_approach_dir_2d.x, 0.0, _approach_dir_2d.y) * 6.0 + Vector3(0.0, 1.3, 0.0)

	if s_cam <= _orbit_start_s:
		var p1 := clampf(s_cam / maxf(_orbit_start_s, 0.01), 0.0, 1.0)
		var green_blend := _smoothstep01(0.72, 1.0, p1)
		var base_ground := lerpf(ground_smooth, maxf(_pin_pos.y, ground_smooth), green_blend)

		var climb := _smoothstep01(0.0, 0.18, p1)
		var descend := _smoothstep01(0.66, 1.0, p1)
		var rel_h := lerpf(start_h, cruise_h, climb)
		rel_h = lerpf(rel_h, orbit_h, descend)

		var final_y := maxf(base_ground + rel_h, exact_ground + min_height_above_ground)
		cam_pos = Vector3(xz_pt.x, final_y, xz_pt.z)

		var look_ahead := clampf(_hole_path_length * 0.22, 38.0, 82.0)
		var s_look := minf(s_cam + look_ahead, _total_curve_length)
		var look_xz := _centerline_curve.sample_baked(s_look)
		var look_ground := _get_smoothed_ground_along_curve(_centerline_curve, _total_curve_length, s_look)
		var path_look := Vector3(look_xz.x, look_ground + 1.2, look_xz.z)
		var pin_lock := _smoothstep01(0.62, 0.96, p1)
		desired_look = path_look.lerp(pin_look, pin_lock)
	else:
		# 180-degree half-circle around the green ending behind the pin facing back down the hole
		var orbit_len := maxf(_total_camera_curve_length - _orbit_start_s, 1.0)
		var orbit_u := clampf((s_cam - _orbit_start_s) / orbit_len, 0.0, 1.0)
		var base_ground := maxf(_pin_pos.y, ground_smooth)
		var final_y := maxf(base_ground + orbit_h, exact_ground + min_height_above_ground)
		cam_pos = Vector3(xz_pt.x, final_y, xz_pt.z)

		var look_back_blend := _smoothstep01(0.45, 1.0, orbit_u)
		desired_look = pin_look.lerp(reverse_fairway_look, look_back_blend)

	global_position = cam_pos

	if not _has_initial_look or delta <= 0.0:
		_smoothed_look_target = desired_look
		_has_initial_look = true
	else:
		var track_rate := 14.0 if s_cam > _orbit_start_s * 0.85 else 8.5
		var alpha := 1.0 - exp(-track_rate * delta)
		_smoothed_look_target = _smoothed_look_target.lerp(desired_look, alpha)

	var look_vec := _smoothed_look_target - global_position
	if look_vec.length_squared() > 0.01 and absf(look_vec.normalized().dot(Vector3.UP)) < 0.99:
		look_at(_smoothed_look_target, Vector3.UP)
	if attributes is CameraAttributesPractical and (attributes as CameraAttributesPractical).dof_blur_far_enabled:
		var fly_focus := maxf(320.0, maxf(_hole_path_length * 0.95 + 120.0, look_vec.length()))
		BroadcastCameraControllerGD.apply_optical_dof(attributes, BroadcastCameraControllerGD.CameraMode.MODE_FLYOVER, fly_focus, true)
	var base_fly_fov := _previous_camera.fov if (_previous_camera != null and is_instance_valid(_previous_camera)) else 60.0
	fov = lerpf(fov, BroadcastCameraControllerGD.compute_telephoto_fov(base_fly_fov, look_vec.length(), 18.0, BroadcastCameraControllerGD.CameraMode.MODE_FLYOVER), clampf(delta * 2.5, 0.02, 0.35))


func _create_hud() -> void:
	if _hud_canvas != null and is_instance_valid(_hud_canvas):
		_hud_canvas.queue_free()

	_hud_canvas = CanvasLayer.new()
	_hud_canvas.name = "HoleFlyoverHUD"
	_hud_canvas.layer = 95
	var sm = get_node_or_null("/root/SceneManager")
	if sm != null and "_is_loading_course" in sm and bool(sm._is_loading_course):
		_hud_canvas.visible = false
	add_child(_hud_canvas)

	var root_ctrl := Control.new()
	root_ctrl.name = "FlyoverOverlayRoot"
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_canvas.add_child(root_ctrl)

	var btn := Button.new()
	btn.name = "CancelFlyoverButton"
	btn.text = "Cancel Flyover"
	btn.tooltip_text = "Skip hole flyover and return to the tee box (Esc / Space)"
	btn.custom_minimum_size = Vector2(216, 52)
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_UIIcons.apply_button_icon(btn, "close", 17, Color.WHITE)
	btn.add_theme_constant_override("h_separation", 10)
	btn.add_theme_font_size_override("font_size", 17)
	btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color(0.92, 0.94, 0.98))
	btn.add_theme_color_override("font_focus_color", Color.WHITE)

	var normal_sb := StyleBoxFlat.new()
	normal_sb.bg_color = Color(0.10, 0.13, 0.18, 0.90)
	normal_sb.border_color = Color(0.92, 0.36, 0.34, 0.85)
	normal_sb.set_border_width_all(2)
	normal_sb.set_corner_radius_all(26)
	normal_sb.content_margin_left = 22
	normal_sb.content_margin_right = 24
	normal_sb.content_margin_top = 12
	normal_sb.content_margin_bottom = 12
	normal_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	normal_sb.shadow_size = 8
	normal_sb.shadow_offset = Vector2(0, 3)

	var hover_sb := normal_sb.duplicate() as StyleBoxFlat
	hover_sb.bg_color = Color(0.76, 0.22, 0.22, 0.95)
	hover_sb.border_color = Color(1.0, 0.68, 0.66, 0.95)

	var pressed_sb := normal_sb.duplicate() as StyleBoxFlat
	pressed_sb.bg_color = Color(0.58, 0.16, 0.16, 0.98)
	pressed_sb.border_color = Color(0.95, 0.55, 0.55, 0.95)

	var focus_sb := hover_sb.duplicate() as StyleBoxFlat
	focus_sb.border_color = Color(1.0, 0.86, 0.45, 1.0)
	focus_sb.set_border_width_all(3)

	btn.add_theme_stylebox_override("normal", normal_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", pressed_sb)
	btn.add_theme_stylebox_override("focus", focus_sb)

	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 1.0
	btn.anchor_bottom = 1.0
	btn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	btn.offset_left = -108.0
	btn.offset_right = 108.0
	btn.offset_top = -92.0
	btn.offset_bottom = -40.0

	btn.pressed.connect(func():
		cancel(true)
	)
	root_ctrl.add_child(btn)
	_cancel_btn = btn
