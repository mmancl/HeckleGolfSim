extends SceneTree


func _initialize() -> void:
	call_deferred("_run_test")


func _run_test() -> void:
	var course_play_script = load("res://Courses/CoursePlay/course_play.gd")
	assert(course_play_script != null, "Course play script must load")
	var view_script = load("res://UI/tee_shot_view.gd")
	assert(view_script != null, "Tee shot view script must load")

	var view = view_script.new()
	root.add_child(view)

	var counts := {"started": 0, "closed": 0}
	view.split_started.connect(func(): counts["started"] += 1)
	view.split_closed.connect(func(): counts["closed"] += 1)

	var tee := Vector3(12.0, 0.0, -8.0)
	var target := Vector3(20.0, 0.0, -220.0)
	view.show_shot(tee, tee + Vector3(0.0, 2.0, -1.0), target)
	if counts["started"] != 1:
		printerr("FAIL: expected started=1, got ", counts["started"])
		quit(1)
		return

	# Simulate ball pausing briefly then moving again while closing tween is active.
	view.hide_shot()
	view.show_shot(tee, tee + Vector3(0.0, 2.0, -1.0), target)
	if counts["started"] != 1:
		printerr("FAIL: expected started=1 after re-entry, got ", counts["started"])
		quit(1)
		return

	view.hide_shot(true)
	if counts["closed"] != 1:
		printerr("FAIL: expected closed=1, got ", counts["closed"])
		quit(1)
		return

	var cp = course_play_script.new()
	if not cp._hud_elements_visible:
		printerr("FAIL: CoursePlay HUD elements must start visible")
		quit(1)
		return
	cp._on_tee_shot_split_started()
	if cp._hud_elements_visible:
		printerr("FAIL: CoursePlay HUD elements must hide during tee-shot split")
		quit(1)
		return
	cp._on_tee_shot_split_started()
	cp._on_tee_shot_split_closed()
	if not cp._hud_elements_visible:
		printerr("FAIL: CoursePlay HUD elements must restore even if split_started fired repeatedly")
		quit(1)
		return
	cp.free()

	print("PASS: CoursePlay HUD elements restore reliably after tee-shot split.")
	quit(0)
