extends SceneTree

func _check(cond: bool, msg: String) -> bool:
	if not cond:
		push_error("ASSERTION FAILED: " + msg)
		quit(1)
		return false
	return true


func _make_frame(w: int, h: int, bg_col: Color, ball_pos_norm: Vector2, ball_radius_px: float, ball_col: Color, add_top_glare: bool = false, add_stripe: bool = false) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(bg_col)
	if add_top_glare:
		for y in range(0, int(h * 0.12)):
			for x in range(0, w):
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, 1.0))
	if ball_pos_norm != Vector2.ZERO:
		var cx: float = ball_pos_norm.x * float(w)
		var cy: float = ball_pos_norm.y * float(h)
		var r2: float = ball_radius_px * ball_radius_px
		var min_x: int = maxi(0, int(floor(cx - ball_radius_px - 1.0)))
		var max_x: int = mini(w - 1, int(ceil(cx + ball_radius_px + 1.0)))
		var min_y: int = maxi(0, int(floor(cy - ball_radius_px - 1.0)))
		var max_y: int = mini(h - 1, int(ceil(cy + ball_radius_px + 1.0)))
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var dx: float = float(x) - cx
				var dy: float = float(y) - cy
				var d2: float = dx * dx + dy * dy
				if d2 <= r2:
					var shade: float = 1.0 - 0.18 * (d2 / maxf(r2, 1.0))
					var px_col := Color(ball_col.r * shade, ball_col.g * shade, ball_col.b * shade, 1.0)
					if add_stripe and absf(dx) <= 1.2:
						px_col = Color(0.08, 0.08, 0.08, 1.0)
					img.set_pixel(x, y, px_col)
	return img


func _initialize() -> void:
	print("==================================================")
	print("Running Putting Camera Detection & Tracking Tests")
	print("==================================================")

	var sm_class = load("res://UI/PuttingCamera/putting_camera_state_machine.gd")
	var overlay_class = load("res://UI/PuttingCamera/putting_camera_overlay.gd")
	var profile_class = load("res://UI/PuttingCamera/putting_color_profile.gd")
	var detector_class = load("res://UI/PuttingCamera/putting_ball_detector.gd")

	assert(sm_class != null and overlay_class != null and profile_class != null and detector_class != null)

	# --- Test 1: White Ball + Excluded Green Mat Color Profile ---
	print("\n--- Test 1: Configured White Ball + Excluded Mat Color ---")
	var profile = profile_class.new()
	# Simulate clicking a slightly cool white pixel on ball (H=210, S=0.06, V=0.85)
	profile.ball_hsv = Vector3(210.0, 0.06, 0.85)
	profile.ball_hue_tolerance = 25.0
	profile.ball_configured = true
	# Simulate clicking green putting mat (H=125, S=0.55, V=0.35)
	profile.bg_hsv = Vector3(125.0, 0.55, 0.35)
	profile.bg_configured = true

	var det = detector_class.new()
	det.color_profile = profile
	# Warm-tinted white ball pixels (H=35, S=0.08, V=0.82) must still be detected!
	var img1 := _make_frame(320, 240, Color(0.16, 0.35, 0.18), Vector2(0.5, 0.70), 9.0, Color(0.84, 0.81, 0.77))
	var res1 = det.detect_ball(img1, Vector2(0.5, 0.70), 0.16)
	assert(res1["found"] == true, "Configured white ball with shifted hue must still be detected")
	assert(res1["center"].distance_to(Vector2(0.5, 0.70)) < 0.03, "Detected center must match ball position, got %s" % str(res1["center"]))
	assert(profile.should_exclude_background(detector_class._rgb_to_hsv(Color(0.16, 0.35, 0.18))) == true, "Green mat color must be excluded")
	assert(profile.should_exclude_background(detector_class._rgb_to_hsv(Color(0.84, 0.81, 0.77))) == false, "White ball must not be excluded")
	print("PASS: White ball detected despite hue shift while green mat is excluded.")

	# --- Test 2: Circular Hue Sampling Across 0/360 Wrap (Red Ball) ---
	print("\n--- Test 2: Red Ball Circular Hue Sampling & Similar-Luminance Mat Exclusion ---")
	var red_img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in range(32):
		for x in range(32):
			# Alternate hues at 354 deg and 6 deg (wraparound red)
			var c = Color.from_hsv(354.0 / 360.0, 0.85, 0.80) if ((x + y) % 2 == 0) else Color.from_hsv(6.0 / 360.0, 0.85, 0.80)
			red_img.set_pixel(x, y, c)
	var sampled_red: Vector3 = detector_class.sample_patch_hsv(red_img, Vector2i(16, 16), 3, false)
	var red_hue_err: float = minf(absf(sampled_red.x - 0.0), 360.0 - absf(sampled_red.x - 0.0))
	assert(red_hue_err < 10.0, "Circular hue sampling on red wraparound must stay near 0/360 deg, got %.1f" % sampled_red.x)

	var red_profile = profile_class.new()
	red_profile.ball_hsv = sampled_red
	red_profile.ball_hue_tolerance = 30.0
	red_profile.ball_configured = true
	red_profile.bg_hsv = Vector3(120.0, 0.50, 0.75)  # Bright green mat with similar luminance V=0.75
	red_profile.bg_configured = true

	var det2 = detector_class.new()
	det2.color_profile = red_profile
	var img2 := _make_frame(320, 240, Color.from_hsv(120.0 / 360.0, 0.50, 0.75), Vector2(0.5, 0.70), 9.0, Color.from_hsv(0.0, 0.85, 0.78))
	var res2 = det2.detect_ball(img2, Vector2(0.5, 0.70), 0.16)
	assert(res2["found"] == true, "Red ball on bright green mat of similar luminance must be detected")
	print("PASS: Red ball circular hue (%.1f°) & similar-luminance mat exclusion verified." % sampled_red.x)

	# --- Test 3: Auto-Detect with Top-of-Frame Glare & Alignment Stripe ---
	print("\n--- Test 3: Auto-Detect with Top Glare & Alignment Stripe ---")
	var det3 = detector_class.new()
	var img3 := _make_frame(320, 240, Color(0.14, 0.28, 0.15), Vector2(0.5, 0.70), 9.0, Color(0.62, 0.62, 0.60), true, true)
	var res3 = det3.detect_ball(img3, Vector2(0.5, 0.70), 0.16)
	assert(res3["found"] == true, "Ball with alignment stripe & top glare must still be detected")
	assert(res3["center"].distance_to(Vector2(0.5, 0.70)) < 0.04, "Ball center must stay accurate, got %s" % str(res3["center"]))
	print("PASS: Auto-detect handled top-frame glare and alignment stripe.")

	# --- Test 4: End-to-End Frame Pipeline: Immediate Launch Detection & Accurate Speed ---
	print("\n--- Test 4: End-to-End State Machine Frame Pipeline (5.0 mph @ 30 FPS) ---")
	var sm = sm_class.new()
	var overlay = overlay_class.new()
	sm.overlay = overlay
	root.add_child(sm)
	root.add_child(overlay)

	var detected := {"hit": false, "speed": 0.0, "hla": 0.0}
	sm.putt_detected.connect(func(spd, hla):
		detected["hit"] = true
		detected["speed"] = spd
		detected["hla"] = hla
	)

	var bg := Color(0.14, 0.30, 0.16)
	var ball := Color(0.92, 0.92, 0.90)
	var ts_usec: int = 1_000_000

	# Feed 10 resting frames at 30 FPS (33,333 usec interval) -> enters READY
	for i in range(10):
		var f = _make_frame(320, 240, bg, Vector2(0.5, 0.70), 9.0, ball)
		sm.process_frame(f, ts_usec)
		ts_usec += 33_333

	assert(sm.current_state == sm_class.State.READY, "State machine must reach READY after resting frames, got %d" % sm.current_state)

	# Simulate 5.0 mph putt (2.0 norm units/sec = 0.0667 per frame at 30 FPS)
	# Frame 1 moves inside the circle (0.70 -> 0.633): must start tracking IMMEDIATELY!
	var step_per_frame: float = 2.0 / 30.0
	for k in range(1, 9):
		var y_pos: float = 0.70 - float(k) * step_per_frame
		if y_pos < 0.19:
			break
		var f = _make_frame(320, 240, bg, Vector2(0.5, y_pos), 9.0, ball)
		sm.process_frame(f, ts_usec)
		if k == 1:
			assert(sm.current_state == sm_class.State.TRACKING, "Tracking MUST start on first forward frame inside circle (y=%.3f)" % y_pos)
		ts_usec += 33_333

	# Ball exits top above y=0.18 -> feed empty frames to trigger lost_threshold
	for _lost in range(6):
		if detected["hit"]:
			break
		var empty_f = _make_frame(320, 240, bg, Vector2.ZERO, 9.0, ball)
		sm.process_frame(empty_f, ts_usec)
		ts_usec += 33_333

	assert(detected["hit"] == true, "End-to-end 5.0 mph putt must fire putt_detected")
	assert(detected["speed"] >= 4.2 and detected["speed"] <= 5.8, "End-to-end speed should be ~5.0 mph (not halved by lost frames!), got %.2f mph" % detected["speed"])
	print("PASS: End-to-end 5.0 mph putt registered cleanly at %.2f mph." % detected["speed"])

	# --- Test 5: Soft Putt Inside/Just Past Circle Registers Cleanly ---
	print("\n--- Test 5: Soft Putt (~2.0 mph) Settling in View ---")
	sm.reset()
	detected["hit"] = false
	detected["speed"] = 0.0
	ts_usec = 5_000_000
	for i in range(10):
		sm.process_frame(_make_frame(320, 240, bg, Vector2(0.5, 0.70), 9.0, ball), ts_usec)
		ts_usec += 33_333
	assert(sm.current_state == sm_class.State.READY)

	# 2.0 mph = 0.80 norm/sec = 0.0267 per frame for 5 frames (total 0.133 units), then settles
	for k in range(1, 6):
		var y_pos: float = 0.70 - float(k) * 0.0267
		sm.process_frame(_make_frame(320, 240, bg, Vector2(0.5, y_pos), 9.0, ball), ts_usec)
		ts_usec += 33_333
	for _rest in range(6):
		if detected["hit"]:
			break
		sm.process_frame(_make_frame(320, 240, bg, Vector2(0.5, 0.5665), 9.0, ball), ts_usec)
		ts_usec += 33_333

	assert(detected["hit"] == true, "Soft putt settling inside view must register")
	assert(detected["speed"] >= 1.5 and detected["speed"] <= 2.6, "Soft putt speed should be ~2.0 mph, got %.2f mph" % detected["speed"])
	print("PASS: Soft putt registered cleanly at %.2f mph." % detected["speed"])

	# --- Test 6: Speed Calibration Multiplier ---
	print("\n--- Test 6: Speed Calibration Multiplier ---")
	sm.reset()
	sm.speed_calibration_multiplier = 0.75
	detected["hit"] = false
	detected["speed"] = 0.0
	ts_usec = 10_000_000
	for i in range(10):
		sm.process_frame(_make_frame(320, 240, bg, Vector2(0.5, 0.70), 9.0, ball), ts_usec)
		ts_usec += 33_333
	for k in range(1, 9):
		var y_pos: float = 0.70 - float(k) * step_per_frame
		if y_pos < 0.19:
			break
		sm.process_frame(_make_frame(320, 240, bg, Vector2(0.5, y_pos), 9.0, ball), ts_usec)
		ts_usec += 33_333
	for _lost in range(6):
		if detected["hit"]:
			break
		sm.process_frame(_make_frame(320, 240, bg, Vector2.ZERO, 9.0, ball), ts_usec)
		ts_usec += 33_333
	assert(detected["hit"] == true)
	assert(detected["speed"] >= 3.1 and detected["speed"] <= 4.4, "0.75x calibration on 5.0 mph putt should be ~3.75 mph, got %.2f" % detected["speed"])
	print("PASS: 0.75x calibration scaled 5.0 mph putt to %.2f mph." % detected["speed"])

	print("\n==================================================")
	print("ALL PUTTING CAMERA DETECTION & TRACKING TESTS PASSED!")
	print("==================================================")
	quit(0)
