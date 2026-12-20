extends SceneTree

var _tested := false


func _initialize() -> void:
	print("=== Computed Stats Engine & Setting Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_tests()


func _draw_disc(buf: PackedByteArray, w: int, h: int, cx: float, cy: float, rx: float, ry: float, val: int) -> void:
	var x0 := maxi(0, int(floor(cx - rx - 1.0)))
	var x1 := mini(w - 1, int(ceil(cx + rx + 1.0)))
	var y0 := maxi(0, int(floor(cy - ry - 1.0)))
	var y1 := mini(h - 1, int(ceil(cy + ry + 1.0)))
	for y in range(y0, y1 + 1):
		var dy := (float(y) - cy) / maxf(0.5, ry)
		for x in range(x0, x1 + 1):
			var dx := (float(x) - cx) / maxf(0.5, rx)
			if dx * dx + dy * dy <= 1.0:
				var idx := y * w + x
				if val > buf[idx]:
					buf[idx] = val


func _make_impact_frames_synthetic(w: int, h: int, fps: float, ball_vx: float, ball_vy: float, club_vx: float, club_vy: float, impact_frame: int, total_frames: int) -> Array[Dictionary]:
	var frames: Array[Dictionary] = []
	var rest_x := 220.0
	var rest_y := 180.0
	var dt_usec := int(round(1000000.0 / fps))
	for k in range(total_frames):
		var buf := PackedByteArray()
		buf.resize(w * h)
		buf.fill(24) # dark floor baseline
		if k < impact_frame:
			# Ball resting at (rest_x, rest_y)
			_draw_disc(buf, w, h, rest_x, rest_y, 12.0, 7.0, 190)
			# Approaching clubhead before impact
			var dk := float(k - impact_frame)
			var cx := (rest_x - 14.0) + dk * club_vx
			var cy := rest_y + dk * club_vy
			if cx > -10.0 and cx < float(w) + 10.0:
				_draw_disc(buf, w, h, cx, cy, 8.0, 16.0, 170)
		else:
			# Ball flying post-impact
			var dk_post := float(k - impact_frame) + 0.5
			var bx := rest_x + dk_post * ball_vx
			var by := rest_y + dk_post * ball_vy
			if bx > 0.0 and bx < float(w) and by > 48.0 and by < float(h):
				_draw_disc(buf, w, h, bx, by, 12.0, 7.0, 200)
		var img := Image.create_from_data(w, h, false, Image.FORMAT_L8, buf)
		frames.append({"image": img, "timestamp_usec": k * dt_usec})
	return frames


func _make_golfer_pose_frames(is_swing: bool) -> Array[Dictionary]:
	var frames: Array[Dictionary] = []
	var total := 24
	var dt := 0.066 # ~15 FPS
	for i in range(total):
		var t := float(i) * dt
		var wrist_x := 0.50
		var wrist_y := 0.66
		var elbow_x := 0.49
		var elbow_y := 0.52
		if is_swing:
			if i <= 3:
				wrist_x = 0.50
				wrist_y = 0.66
			elif i <= 10:
				var p := float(i - 3) / 7.0
				wrist_x = lerpf(0.50, 0.25, p)
				wrist_y = lerpf(0.66, 0.20, p)
				elbow_x = lerpf(0.49, 0.34, p)
				elbow_y = lerpf(0.52, 0.28, p)
			elif i <= 15:
				var p := float(i - 10) / 5.0 # 0.33s downswing
				wrist_x = lerpf(0.25, 0.52, p * p)
				wrist_y = lerpf(0.20, 0.68, p)
				elbow_x = lerpf(0.34, 0.50, p)
				elbow_y = lerpf(0.28, 0.52, p)
			else:
				var p := float(i - 15) / 8.0
				wrist_x = lerpf(0.52, 0.72, p)
				wrist_y = lerpf(0.68, 0.26, p)
				elbow_x = lerpf(0.50, 0.63, p)
				elbow_y = lerpf(0.52, 0.34, p)
		var lms := {
			"nose": {"x": 0.50, "y": 0.22, "z": 0.0, "visibility": 0.99},
			"left_shoulder": {"x": 0.43, "y": 0.34, "z": 0.0, "visibility": 0.99},
			"right_shoulder": {"x": 0.57, "y": 0.36, "z": 0.0, "visibility": 0.99},
			"left_elbow": {"x": elbow_x, "y": elbow_y, "z": 0.0, "visibility": 0.99},
			"right_elbow": {"x": 0.58, "y": 0.52, "z": 0.0, "visibility": 0.99},
			"left_wrist": {"x": wrist_x, "y": wrist_y, "z": 0.0, "visibility": 0.99},
			"right_wrist": {"x": wrist_x + 0.01, "y": wrist_y + 0.01, "z": 0.0, "visibility": 0.99},
			"left_hip": {"x": 0.45, "y": 0.58, "z": 0.0, "visibility": 0.99},
			"right_hip": {"x": 0.55, "y": 0.58, "z": 0.0, "visibility": 0.99},
		}
		frames.append({"landmarks": lms, "timestamp": t})
	return frames


func _run_tests() -> void:
	# 1. Default setting must be OFF
	var rs := RangeSettings.new()
	assert(rs.computed_stats_enabled.value == false, "computed_stats_enabled MUST default to false")
	print("  PASS: computed_stats_enabled defaults to false")

	# 2. Toggle OFF: no computed stats derived anywhere
	var raw := {
		"Speed": 120.0,
		"BallSpeed": 120.0,
		"ClubSpeed": 80.0,
		"FaceAngle": 2.0,
		"ClubPath": -1.0,
		"BackSpin": 2500.0,
		"SideSpin": 250.0,
	}
	var off := ShotFormatter.format_ball_display(raw, null, PhysicsEnums.Units.IMPERIAL, true)
	assert(off["SmashFactor"] == "N/A", "SmashFactor must be N/A when off, got: %s" % off["SmashFactor"])
	assert(off["FaceToPath"] == "N/A", "FaceToPath must be N/A when off, got: %s" % off["FaceToPath"])
	assert(off["TotalSpin"] == "N/A" and off["SpinAxis"] == "N/A", "Spin derivations must be N/A when off")
	assert((off["_computed_stats"] as Array).is_empty(), "No _computed_stats flags when off")
	print("  PASS: toggle off -> no derived stats or asterisks")

	# 3. Toggle ON: exact derivations with * flags
	var raw_on := raw.duplicate()
	raw_on["_computed_stats_override"] = true
	var on := ShotFormatter.format_ball_display(raw_on, null, PhysicsEnums.Units.IMPERIAL, true)
	assert(on["SmashFactor"] == "1.50")
	assert(on["FaceToPath"] == "3.0 O")
	assert(on["TotalSpin"] == "2512")
	var flags: Array = on["_computed_stats"]
	assert("SmashFactor" in flags and "FaceToPath" in flags and "TotalSpin" in flags and "SpinAxis" in flags)
	assert(ShotFormatter.format_stat_label("SmashFactor", "Smash Factor", on, on["SmashFactor"]) == "* Smash Factor *")
	print("  PASS: toggle on -> exact physics derivations with * flags")

	# 4. Direct LM values never get * flags even when toggle ON
	var raw_direct := {
		"Speed": 120.0, "BallSpeed": 120.0, "ClubSpeed": 80.0, "SmashFactor": 1.48,
		"FaceAngle": 2.0, "ClubPath": 1.0, "FaceToPath": 1.0,
		"BackSpin": 2500.0, "SideSpin": 0.0, "TotalSpin": 2500.0, "SpinAxis": 0.0,
		"_computed_stats_override": true,
	}
	var fmt_direct := ShotFormatter.format_ball_display(raw_direct, null, PhysicsEnums.Units.IMPERIAL, true)
	assert((fmt_direct["_computed_stats"] as Array).is_empty(), "Direct LM stats must not be marked computed")
	print("  PASS: direct LM values never flagged as computed")

	# 5. Reverse algebraic derivation: TotalSpin + SpinAxis -> BackSpin + SideSpin; BallSpeed + SmashFactor -> ClubSpeed
	var rev := {"Speed": 145.0, "BallSpeed": 145.0, "SmashFactor": 1.45, "TotalSpin": 3000.0, "SpinAxis": 0.0, "_computed_stats_override": true}
	var rev_fmt := ShotFormatter.format_ball_display(rev, null, PhysicsEnums.Units.IMPERIAL, true)
	assert(rev_fmt["ClubSpeed"] == "100.0", "Expected ClubSpeed 100.0, got: %s" % rev_fmt["ClubSpeed"])
	assert(rev_fmt["BackSpin"] == "3000" and rev_fmt["SideSpin"] == "0")
	assert("ClubSpeed" in rev_fmt["_computed_stats"] and "BackSpin" in rev_fmt["_computed_stats"] and "SideSpin" in rev_fmt["_computed_stats"])
	print("  PASS: reverse derivations (ClubSpeed, BackSpin, SideSpin) accurate with * flags")

	# 6. Synthetic Ball Impact Camera optical tracking (true smash = 29 / 20 = 1.45, VLA = ~11.3, AoA = ~-4.0)
	var ball_vx := 28.4
	var ball_vy := -5.8
	var club_vx := 20.0
	var club_vy := 1.4 # screen Y down => negative AoA (-4.0 deg)
	var true_ball_spd := 145.0
	var true_vla := rad_to_deg(atan2(-ball_vy, ball_vx))
	var true_club_spd := true_ball_spd * (sqrt(club_vx * club_vx + club_vy * club_vy) / sqrt(ball_vx * ball_vx + ball_vy * ball_vy))
	var synth_frames := _make_impact_frames_synthetic(640, 240, 220.0, ball_vx, ball_vy, club_vx, club_vy, 16, 28)
	var synth_shot := {"Speed": true_ball_spd, "BallSpeed": true_ball_spd, "VLA": true_vla, "HLA": 0.0, "Club": "Dr"}
	var res_imp := ComputedStatsEngine.analyze_ball_impact_frames(synth_frames, synth_shot, 16, 220.0)
	assert(bool(res_imp["valid"]), "Synthetic Ball Impact sequence must validate")
	assert(absf(float(res_imp["club_speed_mph"]) - true_club_spd) < 8.0, "Recovered club speed %.1f too far from %.1f" % [float(res_imp["club_speed_mph"]), true_club_spd])
	assert(bool(res_imp["has_attack_angle"]) and float(res_imp["attack_angle_deg"]) < 0.0, "Expected negative AoA, got: %s" % str(res_imp))
	print("  PASS: Ball Impact optical tracking recovered club=%.1f mph (true %.1f) AoA=%+.1f deg R2=%.3f" % [
		float(res_imp["club_speed_mph"]), true_club_spd, float(res_imp["attack_angle_deg"]), float(res_imp["confidence_r2"])
	])

	# Verify camera metrics flow into ShotFormatter + * asterisks when ON, and stay hidden when OFF
	var enriched := {"Speed": true_ball_spd, "BallSpeed": true_ball_spd, "Club": "Dr"}
	assert(ComputedStatsEngine.apply_camera_metrics_to_shot(enriched, res_imp, true))
	var fmt_cam_off := ShotFormatter.format_ball_display(enriched, null, PhysicsEnums.Units.IMPERIAL, true)
	assert(fmt_cam_off["ClubSpeed"] == "N/A" and fmt_cam_off["SmashFactor"] == "N/A" and fmt_cam_off["AttackAngle"] == "N/A")
	enriched["_computed_stats_override"] = true
	var fmt_cam_on := ShotFormatter.format_ball_display(enriched, null, PhysicsEnums.Units.IMPERIAL, true)
	assert(fmt_cam_on["ClubSpeed"] != "N/A" and fmt_cam_on["SmashFactor"] != "N/A" and fmt_cam_on["AttackAngle"] != "N/A")
	assert("ClubSpeed" in fmt_cam_on["_computed_stats"] and "SmashFactor" in fmt_cam_on["_computed_stats"] and "AttackAngle" in fmt_cam_on["_computed_stats"])
	print("  PASS: Ball Impact metrics hidden when OFF, displayed with * when ON")

	# 7. Camera priority: Golfer Camera cannot overwrite Ball Impact Camera
	var fake_golfer := {"valid": true, "source": "golfer_cam", "has_club_speed": true, "club_speed_mph": 88.0, "has_attack_angle": false, "attack_angle_deg": 0.0}
	assert(not ComputedStatsEngine.apply_camera_metrics_to_shot(enriched, fake_golfer, true), "Golfer cam must not overwrite Ball Impact cam")
	assert(is_equal_approx(float(enriched["_camera_club_speed_mph"]), float(res_imp["club_speed_mph"])))
	print("  PASS: Ball Impact Camera takes priority over Golfer Camera")

	# 8. Golfer Camera rejects idle standing pose & empty data
	var idle_pose := _make_golfer_pose_frames(false)
	var idle_res := ComputedStatsEngine.analyze_golfer_camera_frames(idle_pose, {"Speed": 130.0, "Club": "Dr"})
	assert(not bool(idle_res["valid"]), "Idle standing pose must be rejected")
	var empty_res := ComputedStatsEngine.analyze_ball_impact_frames([], {"Speed": 100.0})
	assert(not bool(empty_res["valid"]), "Empty frame array must be rejected")
	print("  PASS: engine rejects idle poses and insufficient frames")

	# 9. Golfer Camera valid swing check (does not crash; either returns bounded speed or cleanly rejects)
	var swing_pose := _make_golfer_pose_frames(true)
	var swing_res := ComputedStatsEngine.analyze_golfer_camera_frames(swing_pose, {"Speed": 135.0, "Club": "Dr"})
	if bool(swing_res["valid"]):
		var cs_g := float(swing_res["club_speed_mph"])
		var sm_g := 135.0 / cs_g
		assert(sm_g >= 0.55 and sm_g <= 1.56, "Golfer cam smash out of bounds: %.2f" % sm_g)
		print("  PASS: Golfer cam swing kinematics valid: %.1f mph (smash %.2f)" % [cs_g, sm_g])
	else:
		print("  PASS: Golfer cam swing cleanly rejected when outside strict bounds")

	print("=== ALL COMPUTED STATS ENGINE TESTS PASSED ===")
	quit(0)
