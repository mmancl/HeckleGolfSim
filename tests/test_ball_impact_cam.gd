extends SceneTree

var _ran := false

func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_run_tests()
	quit(0)
	return true

func _run_tests() -> void:
	print("==================================================")
	print("Running Ball Impact Cam & Multi-Monitor Tests")
	print("==================================================")

	# 1. Test ImpactFrameBuffer (unthrottled ring buffer + wraparound)
	var buf_class = load("res://scripts/cameras/impact_frame_buffer.gd")
	assert(buf_class != null, "ImpactFrameBuffer class must load")
	var buf = buf_class.new(10)
	for i in range(15):
		var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
		img.fill(Color(float(i) / 15.0, 0.0, 0.0))
		buf.push_frame(img, i * 1000)
	assert(buf.get_frame_count() == 10, "Ring buffer must cap at max_frames (10)")
	var ordered: Array = buf.get_ordered_frames()
	assert(ordered.size() == 10, "Ordered frames must return 10 items")
	assert(int(ordered[0]["timestamp_usec"]) == 5000, "Oldest frame should be index 5 (5000 usec)")
	assert(int(ordered[9]["timestamp_usec"]) == 14000, "Newest frame should be index 14 (14000 usec)")
	var snap: Array = buf.freeze_snapshot()
	assert(snap.size() == 10, "Snapshot must preserve 10 frames")
	print("PASS: ImpactFrameBuffer ring wraparound and snapshot verified.")

	# 2. Test CameraFeedManager bundled square_camera_feed detection & native guard
	var cfm_class = load("res://scripts/cameras/camera_feed_manager.gd")
	assert(cfm_class != null, "CameraFeedManager must load")
	var cfm = cfm_class.new()
	root.add_child(cfm)
	if OS.get_name() == "Windows":
		assert(cfm.has_bundled_square_camera_feed(), "Bundled square_camera_feed.exe must be detected on Windows")
	assert(cfm.has_native_square_bridge() == ClassDB.class_exists("SquareCamCapture"), "Native guard must match ClassDB")
	var tex = cfm.get_texture("ball")
	assert(tex is ImageTexture, "get_texture('ball') must return an ImageTexture")
	var prev_cfg: Dictionary = cfm.get_channel_config("ball").duplicate(true)
	cfm.configure_channel("ball", {"source_type": 2, "ip_url": "http://127.0.0.1:8080/video"}, false)
	var cfg: Dictionary = cfm.get_channel_config("ball")
	assert(int(cfg["source_type"]) == 2, "Channel source_type must update")
	assert(str(cfg["ip_url"]) == "http://127.0.0.1:8080/video", "Channel ip_url must update")
	cfm.configure_channel("ball", prev_cfg, false)
	cfm.queue_free()
	print("PASS: CameraFeedManager detection, guard, and config verified.")

	# 3. Test CameraPopoutWindow layout persistence
	var win_class = load("res://scripts/cameras/camera_window.gd")
	assert(win_class != null, "CameraPopoutWindow must load")
	var test_path := "user://test_camera_layouts_tmp.cfg"
	win_class.save_layout("ball", {
		"screen": 1,
		"position": Vector2i(1950, 120),
		"size": Vector2i(720, 540),
		"always_on_top": true,
	}, test_path)
	var loaded: Dictionary = win_class.load_layout("ball", test_path)
	assert(int(loaded.get("screen", -1)) == 1, "Saved screen must match")
	assert(loaded.get("position", Vector2i.ZERO) == Vector2i(1950, 120), "Saved position must match")
	assert(loaded.get("size", Vector2i.ZERO) == Vector2i(720, 540), "Saved size must match")
	assert(bool(loaded.get("always_on_top", false)) == true, "Saved always_on_top must match")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))
	print("PASS: CameraPopoutWindow layout persistence verified.")

	# 4. Test BallImpactCam instantiation, compact layout, default left-2/3 ROI, and setup labels
	var ball_cam_class = load("res://scripts/cameras/ball_impact_cam.gd")
	assert(ball_cam_class != null, "BallImpactCam must load")
	var ball_cam = ball_cam_class.new()
	root.add_child(ball_cam)
	if ball_cam._zoom_slider == null:
		ball_cam._ready()
	assert(ball_cam.name == "BallImpactCamPanel", "BallImpactCam name must be set")
	assert(ball_cam.custom_minimum_size.y <= 400.0, "BallImpactCam panel must use compact square-ish height")
	assert(is_equal_approx(ball_cam._roi_zoom, 1.5), "Default ROI zoom must be 1.5 (left 2/3rds)")
	assert(is_equal_approx(ball_cam._roi_pan.x, -0.16), "Default ROI pan X must focus on left 2/3rds")
	assert(is_equal_approx(ball_cam._zoom_slider.value, 1.5), "Zoom slider must reflect default 1.5x zoom")
	assert(is_equal_approx(ball_cam._pan_x_slider.value, -0.16), "Pan X slider must reflect default -0.16 pan")
	ball_cam._toggle_setup_dialog()
	var setup_dlg = ball_cam.find_child("BallCamSetupDialog", true, false)
	assert(setup_dlg != null, "Setup dialog must open")
	var src_opt: OptionButton = null
	for child in setup_dlg.find_children("*", "OptionButton", true, false):
		if child.item_count > 0 and child.get_item_id(0) == 3:
			src_opt = child
			break
	assert(src_opt != null, "Source OptionButton must exist in setup dialog")
	assert(src_opt.get_item_text(0).begins_with("Square Camera Bridge"), "Source option must say Square Camera Bridge")
	ball_cam.queue_free()
	print("PASS: BallImpactCam UI instantiation, default ROI, and setup labels verified.")

	# 5. Test SwingReplayModal with Ball Impact Camera enabled
	var modal_class = load("res://UI/GolferCamera/swing_replay_modal.gd")
	assert(modal_class != null, "SwingReplayModal must load")
	var modal = modal_class.new()
	root.add_child(modal)
	var sample_img := Image.create(16, 16, false, Image.FORMAT_RGB8)
	sample_img.fill(Color(0.2, 0.7, 0.4))
	var sample_impact: Array = [{"image": sample_img, "timestamp_usec": 1000}]
	modal.setup_modal({"ball_speed": 145.0, "launch_angle": 12.5, "total_spin": 2800}, [], false, sample_impact, true)
	var impact_panel = modal.find_child("BallImpactReplayPanel", true, false)
	assert(impact_panel != null, "SwingReplayModal must create BallImpactReplayPanel when ball_cam_enabled is true")
	modal.queue_free()
	print("PASS: SwingReplayModal Ball Impact Camera pane verified.")

	print("ALL BALL IMPACT CAM TESTS PASSED!")
