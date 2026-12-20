class_name ComputedStatsEngine
extends Object

## Computes missing shot statistics from valid physical relationships and active
## camera feeds (Ball Impact Camera optical tracking and Golfer Camera pose kinematics).
## Never generates random guesses — every returned metric must pass strict geometric,
## regression (R²), and physical collision conservation bounds.

const USGA_BALL_DIAMETER_M := 0.04267
const USGA_BALL_MASS_G := 45.93
const MPS_TO_MPH := 2.23694

const MIN_VALID_SMASH_FULL := 0.55
const MAX_VALID_SMASH_FULL := 1.56
const MIN_VALID_SMASH_SHORT := 0.45
const MAX_VALID_SMASH_SHORT := 1.75


static func is_enabled(raw_ball_data: Dictionary = {}) -> bool:
	if raw_ball_data.has("_computed_stats_override"):
		return bool(raw_ball_data["_computed_stats_override"])
	if Engine.has_singleton("GlobalSettings"):
		var gs = Engine.get_singleton("GlobalSettings")
		if gs != null and gs.get("range_settings") != null and gs.range_settings.get("computed_stats_enabled") != null:
			return bool(gs.range_settings.computed_stats_enabled.value)
	var ml = Engine.get_main_loop()
	if is_instance_valid(ml) and ml.has_method("get"):
		var root = ml.get("root")
		if root != null and root.has_node("GlobalSettings"):
			var gs_node = root.get_node("GlobalSettings")
			if gs_node != null and gs_node.get("range_settings") != null and gs_node.range_settings.get("computed_stats_enabled") != null:
				return bool(gs_node.range_settings.computed_stats_enabled.value)
	return false


static func get_club_length_meters(club_code: String) -> float:
	var c := club_code.strip_edges().to_lower()
	if c in ["dr", "driver", "1w"]:
		return 1.143 # 45.0 in
	elif c in ["3w", "3 wood", "3-wood", "2w"]:
		return 1.092 # 43.0 in
	elif c in ["5w", "5 wood", "5-wood", "4w"]:
		return 1.067 # 42.0 in
	elif c in ["7w", "7 wood", "7-wood"]:
		return 1.041 # 41.0 in
	elif "hy" in c or c in ["3h", "4h", "5h", "2i"]:
		return 1.016 # 40.0 in
	elif c in ["3i", "3 iron"]:
		return 0.991
	elif c in ["4i", "4 iron"]:
		return 0.978
	elif c in ["5i", "5 iron"]:
		return 0.965
	elif c in ["6i", "6 iron"]:
		return 0.953
	elif c in ["7i", "7 iron"]:
		return 0.940
	elif c in ["8i", "8 iron"]:
		return 0.927
	elif c in ["9i", "9 iron"]:
		return 0.914
	elif c in ["pw", "pitching wedge"]:
		return 0.902
	elif c in ["gw", "aw", "uw", "gap wedge", "50", "52"]:
		return 0.895
	elif c in ["sw", "sand wedge", "54", "56"]:
		return 0.889
	elif c in ["lw", "lob wedge", "58", "60"]:
		return 0.883
	elif c in ["pt", "putter"]:
		return 0.864
	return 0.953


static func get_clubhead_mass_grams(club_code: String) -> float:
	var c := club_code.strip_edges().to_lower()
	if c in ["dr", "driver", "1w"]:
		return 200.0
	elif c in ["3w", "3 wood", "3-wood", "2w"]:
		return 212.0
	elif c in ["5w", "5 wood", "5-wood", "7w"]:
		return 222.0
	elif "hy" in c or c in ["3h", "4h", "5h"]:
		return 236.0
	elif c in ["3i", "4i"]:
		return 248.0
	elif c in ["5i", "6i"]:
		return 260.0
	elif c in ["7i", "8i"]:
		return 274.0
	elif c in ["9i"]:
		return 284.0
	elif c in ["pw", "gw", "aw", "sw", "lw", "50", "52", "54", "56", "58", "60"]:
		return 296.0
	elif c in ["pt", "putter"]:
		return 345.0
	return 268.0


static func _is_putt_shot(raw_ball_data: Dictionary) -> bool:
	var st := str(raw_ball_data.get("ShotType", "")).strip_edges().to_lower()
	if st == "putt":
		return true
	var club := str(raw_ball_data.get("Club", raw_ball_data.get("club", ""))).strip_edges().to_lower()
	return club in ["pt", "putter"]


static func apply_camera_metrics_to_shot(raw_ball_data: Dictionary, cam_result: Dictionary, overwrite_lower_priority: bool = false) -> bool:
	if not bool(cam_result.get("valid", false)):
		return false
	var src := str(cam_result.get("source", ""))
	var existing_src := str(raw_ball_data.get("_camera_source", ""))
	# High-FPS Ball Impact Camera takes priority over lower-FPS Golfer Camera
	if existing_src == "ball_impact_cam" and src == "golfer_cam":
		return false
	var changed := false
	if bool(cam_result.get("has_club_speed", false)):
		var cs := float(cam_result.get("club_speed_mph", 0.0))
		if cs > 0.5 and (not raw_ball_data.has("_camera_club_speed_mph") or overwrite_lower_priority or existing_src != "ball_impact_cam"):
			raw_ball_data["_camera_club_speed_mph"] = cs
			raw_ball_data["_camera_source"] = src
			changed = true
	if bool(cam_result.get("has_attack_angle", false)):
		var aoa := float(cam_result.get("attack_angle_deg", 0.0))
		if absf(aoa) >= 0.1 and (not bool(raw_ball_data.get("_camera_has_attack_angle", false)) or overwrite_lower_priority):
			raw_ball_data["_camera_attack_angle_deg"] = aoa
			raw_ball_data["_camera_has_attack_angle"] = true
			if not raw_ball_data.has("_camera_source"):
				raw_ball_data["_camera_source"] = src
			changed = true
	return changed


# =============================================================================
# 1. BALL IMPACT CAMERA OPTICAL TRACKING (ClubSpeed & AttackAngle)
# =============================================================================

static func analyze_ball_impact_frames(frames: Array, raw_ball_data: Dictionary, known_impact_idx: int = -1, fps_override: float = 0.0) -> Dictionary:
	var invalid := {
		"valid": false,
		"source": "ball_impact_cam",
		"has_club_speed": false,
		"club_speed_mph": 0.0,
		"has_attack_angle": false,
		"attack_angle_deg": 0.0,
		"confidence_r2": 0.0,
	}
	if frames.size() < 6:
		return invalid

	var raw_speed_mph := float(raw_ball_data.get("BallSpeed", raw_ball_data.get("Speed", 0.0)))
	if raw_speed_mph <= 0.3 or is_nan(raw_speed_mph) or is_inf(raw_speed_mph):
		return invalid

	var raw_vla := float(raw_ball_data.get("VLA", 0.0))
	var raw_hla := float(raw_ball_data.get("HLA", 0.0))
	var is_putt := _is_putt_shot(raw_ball_data)
	var club_code := str(raw_ball_data.get("Club", raw_ball_data.get("club", "Dr")))

	# Select analysis slice so large ring buffers stay fast (< 3 ms)
	var work_frames: Array = []
	var local_impact_idx: int = -1
	if known_impact_idx >= 0 and known_impact_idx < frames.size() and frames.size() > 42:
		var win_start := maxi(6, known_impact_idx - 14)
		var win_end := mini(frames.size() - 1, known_impact_idx + 16)
		for i in range(6):
			work_frames.append(frames[i])
		for i in range(win_start, win_end + 1):
			if i == known_impact_idx:
				local_impact_idx = work_frames.size()
			work_frames.append(frames[i])
	elif known_impact_idx < 0 and frames.size() > 48:
		var start_i := frames.size() - 48
		for i in range(start_i, frames.size()):
			work_frames.append(frames[i])
	else:
		work_frames = frames
		local_impact_idx = known_impact_idx

	var first_img: Image = work_frames[0].get("image") if (work_frames[0] is Dictionary) else null
	if first_img == null or first_img.is_empty():
		return invalid

	var w := first_img.get_width()
	var h := first_img.get_height()
	var block_size := 4 if (w >= 240 and h >= 96) else 2
	var bw := w / block_size
	var bh := h / block_size
	if bw < 24 or bh < 12:
		return invalid

	var grids: Array[PackedFloat32Array] = []
	var timestamps_usec: Array[int] = []
	for entry in work_frames:
		if not (entry is Dictionary):
			continue
		var img: Image = entry.get("image")
		if img == null or img.is_empty() or img.get_width() != w or img.get_height() != h:
			continue
		grids.append(_extract_block_grid(img, block_size, bw, bh))
		timestamps_usec.append(int(entry.get("timestamp_usec", 0)))

	var n := grids.size()
	if n < 6:
		return invalid
	if local_impact_idx >= n:
		local_impact_idx = n - 1

	# Ignore top ~22% band where overhead IR LED reflections appear on launch monitors
	var top_cut := maxi(2, int(float(bh) * 0.22)) if h >= 120 else 1

	# 1. Compute median background over first 6 frames & locate resting golf ball
	var base_count := mini(6, maxi(3, n / 3))
	var bg := _compute_median_grid(grids, base_count, bw * bh)

	var best_contrast := -1e9
	var ball_bx := -1
	var ball_by := -1
	var flank_outer := mini(8, bw / 4)
	for by in range(top_cut + 1, bh - 2):
		var row_off := by * bw
		for bx in range(flank_outer, bw - flank_outer):
			var blob_sum := 0.0
			for dy in range(-1, 2):
				var ro := (by + dy) * bw
				blob_sum += bg[ro + bx - 1] + bg[ro + bx] + bg[ro + bx + 1]
			var blob_mean := blob_sum / 9.0
			var flr_sum := 0.0
			var flr_cnt := 0
			for dx in range(3, flank_outer + 1):
				flr_sum += bg[row_off + bx - dx] + bg[row_off + bx + dx]
				flr_cnt += 2
			var flr_mean := flr_sum / float(maxi(1, flr_cnt))
			var c := blob_mean - flr_mean
			if c > best_contrast:
				best_contrast = c
				ball_bx = bx
				ball_by = by

	# Require a real high-contrast resting ball (empty turf scores ~12-18; ball scores ~40-120)
	if best_contrast < 28.0 or ball_bx < 0:
		return invalid

	var ball_info := _refine_ball_rest_metrics(bg, bw, bh, ball_bx, ball_by, float(block_size))
	var ball_x: float = ball_info["x"]
	var ball_y: float = ball_info["y"]
	var ball_rx_px: float = ball_info["rx_px"]
	var ball_diam_px: float = ball_info["diam_px"]

	# 2. Identify first post-impact frame (`moved_idx`) where ball departs rest spot
	var moved_idx := -1
	var search_start := maxi(base_count, local_impact_idx - 4) if local_impact_idx >= 0 else base_count
	var search_end := mini(n - 1, local_impact_idx + 8) if local_impact_idx >= 0 else (n - 1)
	var spot_gone_streak := 0
	for k in range(search_start, search_end + 1):
		var spot_c := _measure_spot_contrast(grids[k], bw, bh, ball_bx, ball_by, flank_outer)
		if spot_c < best_contrast * 0.48:
			spot_gone_streak += 1
			if spot_gone_streak >= 2:
				moved_idx = k - 1
				break
		else:
			spot_gone_streak = 0

	if moved_idx < 0:
		if local_impact_idx >= 0 and local_impact_idx + 1 < n:
			moved_idx = local_impact_idx + 1
		else:
			# Check for bright displaced ball blob even if rest spot still had club reflection
			for k in range(search_start, search_end):
				var b_cand := _find_post_impact_ball_blob(grids[k], bg, bw, bh, top_cut, ball_bx, ball_by, float(block_size), ball_x, ball_y, 0.0)
				if bool(b_cand["found"]) and float(b_cand["dist"]) >= maxf(10.0, ball_rx_px * 1.1):
					var b_next := _find_post_impact_ball_blob(grids[k + 1], bg, bw, bh, top_cut, ball_bx, ball_by, float(block_size), ball_x, ball_y, 0.0)
					if bool(b_next["found"]) and float(b_next["dist"]) > float(b_cand["dist"]) + 3.0:
						moved_idx = k
						break
	if moved_idx < 2 or moved_idx >= n:
		return invalid

	# 3. Track post-impact ball flight to self-calibrate pixel-to-physical velocity scale
	var ball_pts: Array[Dictionary] = []
	var dir_x := 0.0
	for k in range(moved_idx, mini(n, moved_idx + 16)):
		var cand := _find_post_impact_ball_blob(grids[k], bg, bw, bh, top_cut, ball_bx, ball_by, float(block_size), ball_x, ball_y, dir_x)
		if not bool(cand["found"]):
			continue
		var d_val := float(cand["dist"])
		if d_val < maxf(8.0, ball_rx_px * 0.85):
			continue
		if not ball_pts.is_empty():
			var prev_pt := ball_pts[ball_pts.size() - 1]
			if d_val <= float(prev_pt["dist"]) + 1.0:
				continue
			if dir_x != 0.0 and (float(cand["x"]) - float(prev_pt["x"])) * dir_x < 0.5:
				continue
		else:
			var dx0 := float(cand["x"]) - ball_x
			if absf(dx0) >= 4.0:
				dir_x = 1.0 if dx0 >= 0.0 else -1.0
		ball_pts.append({"k": float(k), "x": float(cand["x"]), "y": float(cand["y"]), "dist": d_val})

	var fps := fps_override if fps_override > 1.0 else _estimate_fps(timestamps_usec)
	var v_ball_plane_mph := raw_speed_mph * sqrt(
		pow(cos(deg_to_rad(raw_vla)) * cos(deg_to_rad(raw_hla)), 2.0)
		+ pow(sin(deg_to_rad(raw_vla)), 2.0)
	)
	if v_ball_plane_mph <= 0.1:
		v_ball_plane_mph = raw_speed_mph

	var mph_per_px_per_frame := 0.0
	var cam_roll_deg := 0.0
	var t_contact := float(moved_idx) - 0.5

	if ball_pts.size() >= 2:
		var reg_bx := _linear_regression_pts(ball_pts, "k", "x")
		var reg_by := _linear_regression_pts(ball_pts, "k", "y")
		if ball_pts.size() >= 3 and float(reg_bx["r2"]) < 0.90:
			return invalid
		var vx_b := float(reg_bx["slope"])
		var vy_b := float(reg_by["slope"])
		var u_ball := sqrt(vx_b * vx_b + vy_b * vy_b)
		if u_ball < 1.0:
			return invalid
		dir_x = 1.0 if vx_b >= 0.0 else -1.0
		mph_per_px_per_frame = v_ball_plane_mph / u_ball
		var ball_img_angle := rad_to_deg(atan2(-vy_b, absf(vx_b)))
		cam_roll_deg = clampf(ball_img_angle - raw_vla, -12.0, 12.0)
		var reg_bd := _linear_regression_pts(ball_pts, "k", "dist")
		if float(reg_bd["slope"]) > 0.5:
			var launch_est := float(reg_bd["mean_x"]) - float(reg_bd["mean_y"]) / float(reg_bd["slope"]) - 0.1
			t_contact = clampf(launch_est, float(moved_idx) - 2.0, float(moved_idx))
	else:
		# Fallback only when high-speed ball exited FOV in <=1 frame AND valid FPS + ball diameter exist
		if fps < 25.0 or ball_diam_px < 8.0:
			return invalid
		mph_per_px_per_frame = (USGA_BALL_DIAMETER_M / ball_diam_px) * fps * MPS_TO_MPH
		if ball_pts.size() == 1:
			var dx1 := float(ball_pts[0]["x"]) - ball_x
			if absf(dx1) >= 6.0:
				dir_x = 1.0 if dx1 >= 0.0 else -1.0

	if mph_per_px_per_frame <= 0.0:
		return invalid

	# 4. Track pre-impact clubhead leading edge in the impact corridor
	if dir_x == 0.0:
		dir_x = _infer_approach_direction(grids, bg, bw, bh, top_cut, ball_bx, ball_by, moved_idx)
		if dir_x == 0.0:
			return invalid

	var safe_margin_px := maxf(float(block_size) * 3.0, ball_rx_px + float(block_size) * 1.25)
	var contact_x := ball_x - dir_x * maxf(float(block_size) * 1.5, ball_rx_px)
	var pre_end := mini(n - 1, int(floor(t_contact)))
	var pre_start := maxi(1, pre_end - 12)
	var y_corr_top := maxi(top_cut, ball_by - int(ceil(56.0 / float(block_size))))
	var y_corr_bot := mini(bh - 1, ball_by + int(ceil(16.0 / float(block_size))))

	var raw_club_pts: Array[Dictionary] = []
	for k in range(pre_start, pre_end + 1):
		var c_det := _detect_club_leading_edge(
			grids[k], grids[k - 1], bg, bw, bh,
			y_corr_top, y_corr_bot, ball_bx, ball_by,
			dir_x, float(block_size)
		)
		if not bool(c_det["found"]):
			continue
		var lx := float(c_det["x"])
		var ly := float(c_det["y"])
		# Must lie strictly on the approaching side outside the resting-ball mask to avoid clipping plateau
		if (ball_x - lx) * dir_x >= safe_margin_px:
			raw_club_pts.append({"k": float(k), "x": lx, "y": ly})

	# Extract contiguous monotonic approaching sequence leading up to impact
	var club_seq: Array[Dictionary] = []
	for i in range(raw_club_pts.size() - 1, -1, -1):
		var pt := raw_club_pts[i]
		if club_seq.is_empty():
			club_seq.push_front(pt)
		else:
			var next_pt := club_seq[0]
			var dk := float(next_pt["k"]) - float(pt["k"])
			var step_toward := (float(next_pt["x"]) - float(pt["x"])) * dir_x
			if dk >= 1.0 and dk <= 3.0 and step_toward > 1.0:
				club_seq.push_front(pt)
			elif dk > 3.0:
				break

	if club_seq.is_empty():
		return invalid

	var pre_club_frame_count := club_seq.size()
	var reg_pts: Array[Dictionary] = club_seq.duplicate()
	var last_pre := club_seq[club_seq.size() - 1]
	if t_contact - float(last_pre["k"]) >= 0.25 and (contact_x - float(last_pre["x"])) * dir_x > 2.0:
		reg_pts.append({"k": t_contact, "x": contact_x, "y": ball_y})

	var vx_club := 0.0
	var vy_club := 0.0
	var r2_club := 0.0

	if reg_pts.size() >= 3:
		var rx := _linear_regression_pts(reg_pts, "k", "x")
		var ry := _linear_regression_pts(club_seq if club_seq.size() >= 2 else reg_pts, "k", "y")
		vx_club = float(rx["slope"])
		vy_club = float(ry["slope"])
		r2_club = float(rx["r2"])
		if r2_club < 0.85 or vx_club * dir_x <= 0.5:
			return invalid
	elif reg_pts.size() == 2:
		# High-speed 1-pre-frame case: cross-validate against post-impact trailing clubhead momentum
		var dt_2 := float(reg_pts[1]["k"]) - float(reg_pts[0]["k"])
		if dt_2 < 0.25:
			return invalid
		vx_club = (float(reg_pts[1]["x"]) - float(reg_pts[0]["x"])) / dt_2
		vy_club = (float(reg_pts[1]["y"]) - float(reg_pts[0]["y"])) / dt_2
		if vx_club * dir_x <= 1.0:
			return invalid
		var post_u := _measure_post_impact_club_speed_px(
			grids, bg, bw, bh, y_corr_top, y_corr_bot,
			ball_bx, ball_by, moved_idx, ball_pts, dir_x, float(block_size)
		)
		if post_u <= 0.0:
			return invalid
		var pre_mph_cand := sqrt(vx_club * vx_club + vy_club * vy_club) * mph_per_px_per_frame
		var post_mph := post_u * mph_per_px_per_frame
		var m_club := get_clubhead_mass_grams(club_code)
		var mom_pre_mph := post_mph + (USGA_BALL_MASS_G / m_club) * raw_speed_mph
		var rel_diff := absf(pre_mph_cand - mom_pre_mph) / maxf(1.0, mom_pre_mph)
		if rel_diff > 0.20:
			return invalid
		r2_club = 1.0 - rel_diff
	else:
		return invalid

	var u_club := sqrt(vx_club * vx_club + vy_club * vy_club)
	var club_speed_mph := u_club * mph_per_px_per_frame

	# Adjust for horizontal path out-of-plane cosine when direct ClubPath is known
	if raw_ball_data.has("ClubPath") and str(raw_ball_data["ClubPath"]).is_valid_float():
		var cp_deg := absf(float(raw_ball_data["ClubPath"]))
		if cp_deg > 0.1 and cp_deg < 30.0:
			club_speed_mph /= maxf(0.866, cos(deg_to_rad(cp_deg)))

	if club_speed_mph <= 0.5 or is_nan(club_speed_mph) or is_inf(club_speed_mph):
		return invalid

	# 5. Physical Collision Conservation Bounds Check (reject any tracking glitch)
	var implied_smash := raw_speed_mph / club_speed_mph
	var min_sm := MIN_VALID_SMASH_SHORT if (is_putt or raw_speed_mph < 15.0) else MIN_VALID_SMASH_FULL
	var max_sm := MAX_VALID_SMASH_SHORT if (is_putt or raw_speed_mph < 15.0) else MAX_VALID_SMASH_FULL
	if implied_smash < min_sm or implied_smash > max_sm:
		return invalid

	var result := {
		"valid": true,
		"source": "ball_impact_cam",
		"has_club_speed": true,
		"club_speed_mph": club_speed_mph,
		"has_attack_angle": false,
		"attack_angle_deg": 0.0,
		"confidence_r2": r2_club,
	}

	# 6. Angle of Attack (AoA) from multi-frame pre-impact clubhead vertical-to-horizontal vector
	if not is_putt and pre_club_frame_count >= 2 and r2_club >= 0.85:
		var ry_pre := _linear_regression_pts(club_seq, "k", "y")
		var vy_pre_only := float(ry_pre["slope"])
		var aoa_deg := rad_to_deg(atan2(-vy_pre_only, absf(vx_club))) - cam_roll_deg
		if aoa_deg >= -22.0 and aoa_deg <= 15.0 and absf(aoa_deg) >= 0.1:
			result["has_attack_angle"] = true
			result["attack_angle_deg"] = aoa_deg

	return result


# =============================================================================
# 2. GOLFER CAMERA POSE KINEMATICS (Double-Pendulum Clubhead Speed)
# =============================================================================

static func analyze_golfer_camera_frames(recorded_frames: Array, raw_ball_data: Dictionary) -> Dictionary:
	var invalid := {
		"valid": false,
		"source": "golfer_cam",
		"has_club_speed": false,
		"club_speed_mph": 0.0,
		"has_attack_angle": false,
		"attack_angle_deg": 0.0,
	}
	if recorded_frames.size() < 6 or _is_putt_shot(raw_ball_data):
		return invalid

	var raw_speed_mph := float(raw_ball_data.get("BallSpeed", raw_ball_data.get("Speed", 0.0)))
	if raw_speed_mph <= 5.0 or is_nan(raw_speed_mph) or is_inf(raw_speed_mph):
		return invalid

	var phases := GolfSwingAnalyzer.detect_key_phases(recorded_frames)
	if not bool(phases.get("has_phases", false)):
		return invalid

	var valid_frames: Array = phases.get("valid_frames", [])
	var top_idx: int = int(phases.get("top_index", -1))
	var impact_idx: int = int(phases.get("impact_index", -1))
	if valid_frames.size() < 6 or top_idx < 1 or impact_idx <= top_idx or impact_idx >= valid_frames.size():
		return invalid

	var t_top := float(valid_frames[top_idx].get("timestamp", -1.0))
	var t_imp := float(valid_frames[impact_idx].get("timestamp", -1.0))
	var dt_downswing := t_imp - t_top
	if t_top < 0.0 or dt_downswing < 0.10 or dt_downswing > 0.80:
		return invalid

	# Determine frame aspect ratio for isotropic 2D metric coordinates
	var aspect := 16.0 / 9.0
	for vf in valid_frames:
		var img: Image = vf.get("image")
		if img != null and not img.is_empty() and img.get_height() > 0:
			aspect = float(img.get_width()) / float(img.get_height())
			break

	var is_lefty := GolfSwingAnalyzer._resolve_is_lefty(raw_ball_data)
	var lead_s_key := "right_shoulder" if is_lefty else "left_shoulder"
	var lead_e_key := "right_elbow" if is_lefty else "left_elbow"
	var lead_w_key := "right_wrist" if is_lefty else "left_wrist"
	var trail_w_key := "left_wrist" if is_lefty else "right_wrist"

	# 1. Address (P1) Anatomical Scale Calibration & Swing Amplitude Verification
	var addr_count := mini(4, maxi(1, valid_frames.size() / 4))
	var addr_torso_sum := 0.0
	var addr_sw_sum := 0.0
	var addr_arm_sum := 0.0
	var addr_arm_cnt := 0
	var addr_leg_sum := 0.0
	var addr_leg_cnt := 0
	var addr_wrist_y_sum := 0.0
	var addr_wrist_cnt := 0

	for i in range(addr_count):
		var lm: Dictionary = valid_frames[i]["landmarks"]
		var ls := _lm_vec2(lm, "left_shoulder", aspect)
		var rs := _lm_vec2(lm, "right_shoulder", aspect)
		var lh := _lm_vec2(lm, "left_hip", aspect)
		var rh := _lm_vec2(lm, "right_hip", aspect)
		var s_mid := (ls + rs) * 0.5
		var h_mid := (lh + rh) * 0.5
		addr_torso_sum += s_mid.distance_to(h_mid)
		addr_sw_sum += ls.distance_to(rs)

		if lm.has(lead_s_key) and lm.has(lead_e_key) and lm.has(lead_w_key):
			var p_s := _lm_vec2(lm, lead_s_key, aspect)
			var p_e := _lm_vec2(lm, lead_e_key, aspect)
			var p_w := _lm_vec2(lm, lead_w_key, aspect)
			addr_arm_sum += p_s.distance_to(p_e) + p_e.distance_to(p_w)
			addr_arm_cnt += 1
			addr_wrist_y_sum += float(lm[lead_w_key].get("y", 0.7))
			addr_wrist_cnt += 1

		if lm.has("left_hip") and lm.has("left_knee") and lm.has("left_ankle"):
			if _lm_vis(lm, "left_knee") >= 0.45 and _lm_vis(lm, "left_ankle") >= 0.45:
				var p_h := _lm_vec2(lm, "left_hip", aspect)
				var p_k := _lm_vec2(lm, "left_knee", aspect)
				var p_a := _lm_vec2(lm, "left_ankle", aspect)
				addr_leg_sum += p_h.distance_to(p_k) + p_k.distance_to(p_a)
				addr_leg_cnt += 1

	var mean_torso := addr_torso_sum / float(addr_count)
	var mean_sw := addr_sw_sum / float(addr_count)
	var scale_torso := mean_torso / 0.49
	var scale_arm := (addr_arm_sum / float(addr_arm_cnt)) / 0.575 if addr_arm_cnt > 0 else 0.0
	var scale_leg := (addr_leg_sum / float(addr_leg_cnt)) / 0.840 if addr_leg_cnt > 0 else 0.0
	var units_per_meter := maxf(scale_torso, maxf(scale_arm, scale_leg))
	if units_per_meter < 0.08:
		return invalid
	var meters_per_unit := 1.0 / units_per_meter

	# Verify actual backswing wrist elevation occurred (reject idle standing pose)
	var base_wrist_y := (addr_wrist_y_sum / float(addr_wrist_cnt)) if addr_wrist_cnt > 0 else 0.70
	var top_lm: Dictionary = valid_frames[top_idx]["landmarks"]
	var top_wy := 1.0
	if top_lm.has(lead_w_key):
		top_wy = minf(top_wy, float(top_lm[lead_w_key].get("y", 1.0)))
	if top_lm.has(trail_w_key):
		top_wy = minf(top_wy, float(top_lm[trail_w_key].get("y", 1.0)))
	if (base_wrist_y - top_wy) < 0.08:
		return invalid

	var is_dtl := (mean_sw / maxf(0.01, mean_torso)) < 0.28

	# 2. Check downswing landmark visibility & measure hand velocity + lever release velocity
	var vis_sum := 0.0
	var vis_cnt := 0
	var ds_end := mini(valid_frames.size() - 1, impact_idx + 1)
	for k in range(top_idx, ds_end + 1):
		var lm_k: Dictionary = valid_frames[k]["landmarks"]
		for key in [lead_s_key, lead_e_key, lead_w_key]:
			if lm_k.has(key):
				vis_sum += _lm_vis(lm_k, key)
				vis_cnt += 1
	if vis_cnt == 0 or (vis_sum / float(vis_cnt)) < 0.45:
		return invalid

	var peak_hand_mps := 0.0
	var peak_omega_arm := 0.0
	var peak_omega_forearm := 0.0

	var win_start := maxi(top_idx + 1, impact_idx - 2)
	for k in range(win_start, ds_end + 1):
		var f_prev: Dictionary = valid_frames[k - 1]
		var f_curr: Dictionary = valid_frames[k]
		var dt1 := float(f_curr.get("timestamp", 0.0)) - float(f_prev.get("timestamp", 0.0))
		if dt1 <= 0.005 or dt1 > 0.25:
			continue

		var w_prev := _wrist_pos_3d(f_prev["landmarks"], lead_w_key, trail_w_key, aspect, is_dtl)
		var w_curr := _wrist_pos_3d(f_curr["landmarks"], lead_w_key, trail_w_key, aspect, is_dtl)
		var v1_mps := (w_curr.distance_to(w_prev) * meters_per_unit) / dt1

		# Blend with 2-frame central difference when available to suppress single-frame pose jitter
		var v_hand := v1_mps
		if k + 1 < valid_frames.size():
			var f_next: Dictionary = valid_frames[k + 1]
			var dt2 := float(f_next.get("timestamp", 0.0)) - float(f_prev.get("timestamp", 0.0))
			if dt2 > 0.01 and dt2 <= 0.40:
				var w_next := _wrist_pos_3d(f_next["landmarks"], lead_w_key, trail_w_key, aspect, is_dtl)
				var v2_mps := (w_next.distance_to(w_prev) * meters_per_unit) / dt2
				v_hand = 0.60 * v1_mps + 0.40 * v2_mps
		peak_hand_mps = maxf(peak_hand_mps, v_hand)

		var lm_p: Dictionary = f_prev["landmarks"]
		var lm_c: Dictionary = f_curr["landmarks"]
		if lm_p.has(lead_s_key) and lm_c.has(lead_s_key):
			var arm_p := Vector2(w_prev.x, w_prev.y) - _lm_vec2(lm_p, lead_s_key, aspect)
			var arm_c := Vector2(w_curr.x, w_curr.y) - _lm_vec2(lm_c, lead_s_key, aspect)
			if arm_p.length() > 0.03 and arm_c.length() > 0.03:
				var d_ang := absf(arm_p.angle_to(arm_c))
				peak_omega_arm = maxf(peak_omega_arm, d_ang / dt1)

		if lm_p.has(lead_e_key) and lm_c.has(lead_e_key):
			var fa_p := Vector2(w_prev.x, w_prev.y) - _lm_vec2(lm_p, lead_e_key, aspect)
			var fa_c := Vector2(w_curr.x, w_curr.y) - _lm_vec2(lm_c, lead_e_key, aspect)
			if fa_p.length() > 0.02 and fa_c.length() > 0.02:
				var d_fa := absf(fa_p.angle_to(fa_c))
				peak_omega_forearm = maxf(peak_omega_forearm, d_fa / dt1)

	if peak_hand_mps < 1.5 or peak_hand_mps > 18.0:
		return invalid

	# Double-pendulum clubhead speed: V_club = V_hands + omega_eff * L_club
	var omega_from_hands := peak_hand_mps / 0.575
	var base_arm_omega := maxf(peak_omega_arm, omega_from_hands)
	var release_window_sec := maxf(0.065, dt_downswing * 0.30)
	var wrist_uncock_omega := (PI * 0.48) / release_window_sec
	var measured_release_omega := maxf(peak_omega_forearm * 1.25, base_arm_omega + wrist_uncock_omega)
	# Bound angular release rate to physically consistent double-pendulum gain wrt measured hand velocity
	var omega_eff := clampf(measured_release_omega, omega_from_hands * 1.85, omega_from_hands * 2.55)

	var club_code := str(raw_ball_data.get("Club", raw_ball_data.get("club", "Dr")))
	var club_len_m := get_club_length_meters(club_code)
	var club_speed_mps := peak_hand_mps + omega_eff * club_len_m
	var club_speed_mph := club_speed_mps * MPS_TO_MPH

	if club_speed_mph < 15.0 or club_speed_mph > 155.0:
		return invalid

	# 3. Physical Collision Conservation Check against measured BallSpeed
	var implied_smash := raw_speed_mph / club_speed_mph
	if implied_smash < MIN_VALID_SMASH_FULL or implied_smash > MAX_VALID_SMASH_FULL:
		return invalid

	return {
		"valid": true,
		"source": "golfer_cam",
		"has_club_speed": true,
		"club_speed_mph": club_speed_mph,
		"has_attack_angle": false,
		"attack_angle_deg": 0.0,
	}


# =============================================================================
# INTERNAL IMAGE & REGRESSION HELPERS
# =============================================================================

static func _extract_block_grid(img: Image, block_size: int, bw: int, bh: int) -> PackedFloat32Array:
	var grid := PackedFloat32Array()
	grid.resize(bw * bh)
	var w := img.get_width()
	var fmt := img.get_format()
	var data := img.get_data()
	var area_inv := 1.0 / float(block_size * block_size)

	if fmt == Image.FORMAT_L8 and data.size() >= w * bh * block_size:
		for by in range(bh):
			var y0 := by * block_size
			var row_out := by * bw
			for bx in range(bw):
				var x0 := bx * block_size
				var s := 0
				for dy in range(block_size):
					var off := (y0 + dy) * w + x0
					for dx in range(block_size):
						s += data[off + dx]
				grid[row_out + bx] = float(s) * area_inv
		return grid

	if (fmt == Image.FORMAT_RGB8 or fmt == Image.FORMAT_RGBA8) and not data.is_empty():
		var stride := 3 if fmt == Image.FORMAT_RGB8 else 4
		if data.size() >= w * bh * block_size * stride:
			for by in range(bh):
				var y0 := by * block_size
				var row_out := by * bw
				for bx in range(bw):
					var x0 := bx * block_size
					var s := 0
					for dy in range(block_size):
						var row_byte := ((y0 + dy) * w + x0) * stride
						for dx in range(block_size):
							var p := row_byte + dx * stride
							s += (int(data[p]) * 77 + int(data[p + 1]) * 150 + int(data[p + 2]) * 29) >> 8
					grid[row_out + bx] = float(s) * area_inv
			return grid

	# Generic format fallback
	for by in range(bh):
		var y0 := by * block_size
		var row_out := by * bw
		for bx in range(bw):
			var x0 := bx * block_size
			var s := 0.0
			for dy in range(block_size):
				for dx in range(block_size):
					var c := img.get_pixel(x0 + dx, y0 + dy)
					s += (c.r * 0.299 + c.g * 0.587 + c.b * 0.114) * 255.0
			grid[row_out + bx] = s * area_inv
	return grid


static func _compute_median_grid(grids: Array[PackedFloat32Array], count: int, total_cells: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(total_cells)
	var tmp: Array[float] = []
	tmp.resize(count)
	var mid := count / 2
	for idx in range(total_cells):
		for k in range(count):
			tmp[k] = grids[k][idx]
		tmp.sort()
		if count % 2 == 1:
			out[idx] = tmp[mid]
		else:
			out[idx] = 0.5 * (tmp[mid - 1] + tmp[mid])
	return out


static func _refine_ball_rest_metrics(bg: PackedFloat32Array, bw: int, bh: int, ball_bx: int, ball_by: int, bsz: float) -> Dictionary:
	var x0 := maxi(0, ball_bx - 5)
	var x1 := mini(bw - 1, ball_bx + 5)
	var y0 := maxi(0, ball_by - 4)
	var y1 := mini(bh - 1, ball_by + 4)
	var vals: Array[float] = []
	for by in range(y0, y1 + 1):
		for bx in range(x0, x1 + 1):
			vals.append(bg[by * bw + bx])
	vals.sort()
	var floor_v := vals[vals.size() / 2]
	var peak_v := vals[vals.size() - 1]
	var thr := floor_v + (peak_v - floor_v) * 0.45

	var sx := 0.0
	var sy := 0.0
	var sw := 0.0
	var min_bx := ball_bx
	var max_bx := ball_bx
	var min_by := ball_by
	var max_by := ball_by
	for by in range(y0, y1 + 1):
		for bx in range(x0, x1 + 1):
			var v := bg[by * bw + bx]
			if v > thr:
				var wt := v - thr
				var px := (float(bx) + 0.5) * bsz
				var py := (float(by) + 0.5) * bsz
				sx += wt * px
				sy += wt * py
				sw += wt
				min_bx = mini(min_bx, bx)
				max_bx = maxi(max_bx, bx)
				min_by = mini(min_by, by)
				max_by = maxi(max_by, by)

	var cx := (sx / sw) if sw > 0.0 else ((float(ball_bx) + 0.5) * bsz)
	var cy := (sy / sw) if sw > 0.0 else ((float(ball_by) + 0.5) * bsz)
	var w_px := float(max_bx - min_bx + 1) * bsz
	var h_px := float(max_by - min_by + 1) * bsz
	var diam_px := sqrt(maxf(bsz, w_px) * maxf(bsz, h_px))
	return {
		"x": cx,
		"y": cy,
		"rx_px": maxf(bsz * 1.5, w_px * 0.5),
		"diam_px": diam_px,
	}


static func _measure_spot_contrast(g: PackedFloat32Array, bw: int, bh: int, bx: int, by: int, flank_outer: int) -> float:
	if by < 1 or by >= bh - 1 or bx < flank_outer or bx >= bw - flank_outer:
		return 0.0
	var blob_sum := 0.0
	for dy in range(-1, 2):
		var ro := (by + dy) * bw
		blob_sum += g[ro + bx - 1] + g[ro + bx] + g[ro + bx + 1]
	var flr_sum := 0.0
	var flr_cnt := 0
	var row_off := by * bw
	for dx in range(3, flank_outer + 1):
		flr_sum += g[row_off + bx - dx] + g[row_off + bx + dx]
		flr_cnt += 2
	return (blob_sum / 9.0) - (flr_sum / float(maxi(1, flr_cnt)))


static func _find_post_impact_ball_blob(
	g: PackedFloat32Array, bg: PackedFloat32Array, bw: int, bh: int,
	top_cut: int, ball_bx: int, ball_by: int, bsz: float,
	ball_x: float, ball_y: float, dir_x: float
) -> Dictionary:
	var best_val := 0.0
	var best_bx := -1
	var best_by := -1
	for by in range(top_cut, bh):
		var ro := by * bw
		for bx in range(bw):
			if abs(bx - ball_bx) <= 2 and abs(by - ball_by) <= 2:
				continue
			if dir_x > 0.0 and bx < ball_bx:
				continue
			if dir_x < 0.0 and bx > ball_bx:
				continue
			var d := g[ro + bx] - bg[ro + bx]
			if d > best_val:
				best_val = d
				best_bx = bx
				best_by = by

	if best_val < 24.0 or best_bx < 0:
		return {"found": false, "x": 0.0, "y": 0.0, "dist": 0.0}

	var y0 := maxi(top_cut, best_by - 2)
	var y1 := mini(bh - 1, best_by + 2)
	var x0 := maxi(0, best_bx - 3)
	var x1 := mini(bw - 1, best_bx + 3)
	var thr := maxf(16.0, best_val * 0.42)
	var sx := 0.0
	var sy := 0.0
	var sw := 0.0
	for by in range(y0, y1 + 1):
		var ro := by * bw
		for bx in range(x0, x1 + 1):
			if abs(bx - ball_bx) <= 2 and abs(by - ball_by) <= 2:
				continue
			var d := g[ro + bx] - bg[ro + bx]
			if d > thr:
				sx += d * ((float(bx) + 0.5) * bsz)
				sy += d * ((float(by) + 0.5) * bsz)
				sw += d
	if sw <= 0.0:
		return {"found": false, "x": 0.0, "y": 0.0, "dist": 0.0}
	var cx := sx / sw
	var cy := sy / sw
	var dist := Vector2(cx - ball_x, cy - ball_y).length()
	return {"found": true, "x": cx, "y": cy, "dist": dist}


static func _infer_approach_direction(
	grids: Array[PackedFloat32Array], bg: PackedFloat32Array,
	bw: int, bh: int, top_cut: int, ball_bx: int, ball_by: int, moved_idx: int
) -> float:
	var left_energy := 0.0
	var right_energy := 0.0
	var y0 := maxi(top_cut, ball_by - 10)
	var y1 := mini(bh - 1, ball_by + 4)
	for k in range(maxi(1, moved_idx - 6), moved_idx):
		var g := grids[k]
		var gp := grids[k - 1]
		for by in range(y0, y1 + 1):
			var ro := by * bw
			for bx in range(bw):
				if abs(bx - ball_bx) <= 3:
					continue
				var sig := minf(maxf(0.0, g[ro + bx] - bg[ro + bx]), maxf(0.0, g[ro + bx] - gp[ro + bx]) * 1.35)
				if sig > 14.0:
					if bx < ball_bx:
						left_energy += sig
					else:
						right_energy += sig
	if left_energy < 30.0 and right_energy < 30.0:
		return 0.0
	return 1.0 if left_energy >= right_energy else -1.0


static func _detect_club_leading_edge(
	g: PackedFloat32Array, g_prev: PackedFloat32Array, bg: PackedFloat32Array,
	bw: int, _bh: int, y0: int, y1: int, ball_bx: int, ball_by: int,
	dir_x: float, bsz: float
) -> Dictionary:
	var x0 := 0 if dir_x > 0.0 else mini(bw - 1, ball_bx + 3)
	var x1 := maxi(0, ball_bx - 3) if dir_x > 0.0 else (bw - 1)
	if x1 < x0:
		return {"found": false, "x": 0.0, "y": 0.0}

	var rmax := 0.0
	var active: Array[Dictionary] = []
	for by in range(y0, y1 + 1):
		var ro := by * bw
		for bx in range(x0, x1 + 1):
			if abs(bx - ball_bx) <= 2 and abs(by - ball_by) <= 2:
				continue
			var d_bg := g[ro + bx] - bg[ro + bx]
			var d_arr := g[ro + bx] - g_prev[ro + bx]
			if d_bg <= 16.0 or d_arr <= 10.0:
				continue
			var sig := minf(d_bg, d_arr * 1.4)
			if sig > rmax:
				rmax = sig
			active.append({"px": (float(bx) + 0.5) * bsz, "py": (float(by) + 0.5) * bsz, "w": sig})

	if rmax < 18.0 or active.size() < 2:
		return {"found": false, "x": 0.0, "y": 0.0}

	var thr := maxf(15.0, rmax * 0.45)
	var hot: Array[Dictionary] = []
	var xs_sorted: Array[float] = []
	for item in active:
		if float(item["w"]) >= thr:
			hot.append(item)
			xs_sorted.append(float(item["px"]))

	if hot.size() < 2:
		return {"found": false, "x": 0.0, "y": 0.0}

	xs_sorted.sort()
	var cut_idx := int(floor(float(xs_sorted.size() - 1) * (0.70 if dir_x > 0.0 else 0.30)))
	var x_cut := xs_sorted[clampi(cut_idx, 0, xs_sorted.size() - 1)]

	var sx := 0.0
	var sy := 0.0
	var sw := 0.0
	for item in hot:
		var px := float(item["px"])
		if (dir_x > 0.0 and px >= x_cut) or (dir_x < 0.0 and px <= x_cut):
			var wt := float(item["w"])
			sx += wt * px
			sy += wt * float(item["py"])
			sw += wt

	if sw <= 0.0:
		return {"found": false, "x": 0.0, "y": 0.0}
	return {"found": true, "x": sx / sw, "y": sy / sw}


static func _measure_post_impact_club_speed_px(
	grids: Array[PackedFloat32Array], bg: PackedFloat32Array,
	bw: int, _bh: int, y0: int, y1: int, ball_bx: int, ball_by: int,
	moved_idx: int, ball_pts: Array[Dictionary], dir_x: float, bsz: float
) -> float:
	var post_club_pts: Array[Dictionary] = []
	for k in range(moved_idx, mini(grids.size(), moved_idx + 4)):
		var g := grids[k]
		var gp := grids[k - 1]
		var ball_x_at_k := 1e9 if dir_x > 0.0 else -1e9
		for bp in ball_pts:
			if is_equal_approx(float(bp["k"]), float(k)):
				ball_x_at_k = float(bp["x"])
				break
		var sx := 0.0
		var sw := 0.0
		var rmax := 0.0
		for by in range(y0, y1 + 1):
			var ro := by * bw
			for bx in range(bw):
				if abs(bx - ball_bx) <= 2 and abs(by - ball_by) <= 2:
					continue
				var px := (float(bx) + 0.5) * bsz
				if dir_x > 0.0 and (px < float(ball_bx) * bsz or px > ball_x_at_k - bsz * 4.0):
					continue
				if dir_x < 0.0 and (px > float(ball_bx) * bsz or px < ball_x_at_k + bsz * 4.0):
					continue
				var d_bg := g[ro + bx] - bg[ro + bx]
				var d_arr := g[ro + bx] - gp[ro + bx]
				if d_bg > 18.0 and d_arr > 10.0:
					var sig := minf(d_bg, d_arr * 1.4)
					rmax = maxf(rmax, sig)
					sx += sig * px
					sw += sig
		if rmax >= 18.0 and sw > 0.0:
			post_club_pts.append({"k": float(k), "x": sx / sw})
	if post_club_pts.size() < 2:
		return 0.0
	var reg := _linear_regression_pts(post_club_pts, "k", "x")
	var slope := float(reg["slope"])
	if slope * dir_x <= 0.5:
		return 0.0
	return absf(slope)


static func _estimate_fps(timestamps_usec: Array[int]) -> float:
	var dts: Array[int] = []
	for i in range(1, timestamps_usec.size()):
		var dt := timestamps_usec[i] - timestamps_usec[i - 1]
		if dt >= 1000 and dt <= 200000:
			dts.append(dt)
	if dts.is_empty():
		return 0.0
	dts.sort()
	var med_dt := float(dts[dts.size() / 2])
	return 1000000.0 / med_dt if med_dt > 0.0 else 0.0


static func _linear_regression_pts(pts: Array[Dictionary], x_key: String, y_key: String) -> Dictionary:
	var cnt := pts.size()
	if cnt < 2:
		return {"slope": 0.0, "r2": 0.0, "mean_x": 0.0, "mean_y": 0.0}
	var mx := 0.0
	var my := 0.0
	for p in pts:
		mx += float(p[x_key])
		my += float(p[y_key])
	mx /= float(cnt)
	my /= float(cnt)
	var num := 0.0
	var den := 0.0
	var ss_tot := 0.0
	for p in pts:
		var dx := float(p[x_key]) - mx
		var dy := float(p[y_key]) - my
		num += dx * dy
		den += dx * dx
		ss_tot += dy * dy
	if den <= 1e-9:
		return {"slope": 0.0, "r2": 0.0, "mean_x": mx, "mean_y": my}
	var slope := num / den
	var ss_res := 0.0
	for p in pts:
		var pred := my + slope * (float(p[x_key]) - mx)
		var err := float(p[y_key]) - pred
		ss_res += err * err
	var r2 := 1.0 - (ss_res / ss_tot) if ss_tot > 1e-9 else 1.0
	return {"slope": slope, "r2": r2, "mean_x": mx, "mean_y": my}


static func _lm_vec2(lm: Dictionary, key: String, aspect: float) -> Vector2:
	if not lm.has(key):
		return Vector2.ZERO
	var d: Dictionary = lm[key]
	return Vector2(float(d.get("x", 0.0)) * aspect, float(d.get("y", 0.0)))


static func _lm_vis(lm: Dictionary, key: String) -> float:
	if not lm.has(key):
		return 0.0
	var d: Dictionary = lm[key]
	return float(d.get("visibility", 1.0))


static func _wrist_pos_3d(lm: Dictionary, lead_w_key: String, trail_w_key: String, aspect: float, is_dtl: bool) -> Vector3:
	var has_l := lm.has(lead_w_key)
	var has_t := lm.has(trail_w_key)
	if not has_l and not has_t:
		return Vector3.ZERO
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var wsum := 0.0
	if has_l:
		var vl := maxf(0.1, _lm_vis(lm, lead_w_key))
		var dl: Dictionary = lm[lead_w_key]
		x += vl * float(dl.get("x", 0.0)) * aspect
		y += vl * float(dl.get("y", 0.0))
		z += vl * float(dl.get("z", 0.0)) * aspect * (0.65 if is_dtl else 0.20)
		wsum += vl
	if has_t:
		var vt := maxf(0.1, _lm_vis(lm, trail_w_key))
		var dt: Dictionary = lm[trail_w_key]
		x += vt * float(dt.get("x", 0.0)) * aspect
		y += vt * float(dt.get("y", 0.0))
		z += vt * float(dt.get("z", 0.0)) * aspect * (0.65 if is_dtl else 0.20)
		wsum += vt
	return Vector3(x / wsum, y / wsum, z / wsum)
