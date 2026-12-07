extends SceneTree

var _tested := false

func _initialize() -> void:
	print("=== Running Practice Mode Course Focus Tests ===")
	process_frame.connect(_on_frame)

func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_tests()

func _run_tests() -> void:
	var scene = load("res://Courses/CourseSelector/course_selector.tscn")
	assert(scene != null, "course_selector.tscn must be loadable")

	var instance = scene.instantiate()
	root.add_child(instance)
	current_scene = instance

	await process_frame
	await process_frame

	# Ensure at least one course card exists for testing
	if instance._card_buttons.is_empty():
		var idx: int = instance._course_list.add_item("Test Course")
		instance._course_list.set_item_metadata(idx, {
			"title": "Test Course",
			"scene_path": "res://Courses/Range/range.tscn",
			"config_path": "",
			"is_custom": false,
			"is_corrupted": false,
		})
		instance._rebuild_cards_from_course_list()
		await process_frame

	assert(not instance._card_buttons.is_empty(), "At least one course card must exist")
	var card: Button = instance._card_buttons[0]
	card.grab_focus()
	await process_frame
	assert(card.has_focus(), "Course card should have focus before pressing")

	card.pressed.emit()
	await process_frame

	assert(
		instance.front_9_btn.has_focus()
		or instance.back_9_btn.has_focus()
		or instance.extra_holes_btn.has_focus(),
		"Selecting a course card must move focus to the HOLES section"
	)
	print("  PASS: Selecting a course card moves focus to the HOLES section.")

	instance.queue_free()
	quit(0)
