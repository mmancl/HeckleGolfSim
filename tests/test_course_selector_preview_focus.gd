extends SceneTree

var _tested := false


func _initialize() -> void:
	print("=== Running CourseSelector Preview Controller Focus Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_tests()


func _run_tests() -> void:
	var scene = load("res://Courses/CourseSelector/course_selector.tscn")
	assert(scene != null, "course_selector.tscn must be loadable")
	var selector = scene.instantiate()
	root.add_child(selector)
	await process_frame
	await process_frame
	await process_frame

	var cards: Array[Button] = selector._card_buttons
	print("  Found %d course card(s)" % cards.size())

	if cards.size() > 0:
		var c0: Button = cards[0]
		var p0 := c0.get_meta("preview_button", null) as Button
		assert(p0 != null, "Card 0 must have preview_button meta")
		assert(p0.focus_mode == Control.FOCUS_ALL, "Card 0 PreviewButton must have FOCUS_ALL")
		assert(c0.find_valid_focus_neighbor(SIDE_RIGHT) == p0, "Pressing Right on Card 0 must focus its PreviewButton")
		assert(p0.find_valid_focus_neighbor(SIDE_LEFT) == c0, "Pressing Left on Card 0 PreviewButton must return to Card 0")
		assert(p0.find_valid_focus_neighbor(SIDE_RIGHT) == p0, "Pressing Right on Card 0 PreviewButton must not wrap back to Card 0")
		assert(p0.find_valid_focus_neighbor(SIDE_TOP) == selector._delete_button, "Pressing Up on top PreviewButton must focus Delete Course button")
		assert(selector._delete_button.find_valid_focus_neighbor(SIDE_BOTTOM) == p0, "Pressing Down on Delete Course must focus top PreviewButton")

		if cards.size() > 1:
			var c1: Button = cards[1]
			var p1 := c1.get_meta("preview_button", null) as Button
			assert(p1 != null, "Card 1 must have preview_button meta")
			assert(p0.find_valid_focus_neighbor(SIDE_BOTTOM) == p1, "Pressing Down on Card 0 PreviewButton must focus Card 1 PreviewButton")
			assert(p1.find_valid_focus_neighbor(SIDE_TOP) == p0, "Pressing Up on Card 1 PreviewButton must focus Card 0 PreviewButton")
			assert(c0.find_valid_focus_neighbor(SIDE_BOTTOM) == c1, "Pressing Down on Card 0 must focus Card 1")
			assert(c1.find_valid_focus_neighbor(SIDE_TOP) == c0, "Pressing Up on Card 1 must focus Card 0")

		var last_card: Button = cards[cards.size() - 1]
		var last_preview := last_card.get_meta("preview_button", null) as Button
		assert(last_preview.find_valid_focus_neighbor(SIDE_BOTTOM) == selector._wind_check, "Pressing Down on last PreviewButton must focus Wind Simulation toggle")
		assert(selector._wind_check.find_valid_focus_neighbor(SIDE_TOP) == last_preview, "Pressing Up on Wind Simulation toggle must focus last PreviewButton")

		assert(not selector._preview_button.disabled, "Footer Preview Course button must be enabled when a course is selected")
		assert(selector._play_button.find_valid_focus_neighbor(SIDE_LEFT) == selector._preview_button, "Pressing Left on PLAY COURSE must focus Preview Course")

	print("PASS: All CourseSelector preview controller focus tests passed.")
	quit(0)
