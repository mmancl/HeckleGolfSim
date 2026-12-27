extends SceneTree

var _tested := false


func _initialize() -> void:
	print("--- Running test_driving_range_no_long_grass.gd ---")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_tests()


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		quit(1)


func _run_tests() -> void:
	var hfb_script := load("res://HighFidelity/Core/high_fidelity_builder.gd") as GDScript
	_check(hfb_script != null, "high_fidelity_builder.gd must load")

	# 1. Child subtree of a Range node must inherit driving-range status
	var mock_range := Node3D.new()
	mock_range.name = "Range"
	mock_range.set_meta("is_driving_range", true)
	var mock_trees := Node3D.new()
	mock_trees.name = "DrivingRangeTrees"
	mock_range.add_child(mock_trees)
	_check(MobilePerformance.is_driving_range_node(mock_trees),
		"Child subtree DrivingRangeTrees must inherit is_driving_range_node = true")
	mock_range.queue_free()

	# 2. HighFidelityBuilder.apply_high_fidelity(root, ...) must never leave a builder on SceneTree root Window
	var stray := Node3D.new()
	stray.name = "HighFidelityBuilder"
	root.add_child(stray)
	var res: Variant = hfb_script.apply_high_fidelity(root, "Ultra")
	_check(res == null, "apply_high_fidelity(root) with no current_scene must return null")
	_check(root.get_node_or_null("HighFidelityBuilder") == null,
		"Stray HighFidelityBuilder on SceneTree root must be removed")

	# 3. Instantiating Range and applying High and Ultra must never spawn grass nodes
	var range_packed: PackedScene = load("res://Courses/Range/range.tscn")
	_check(range_packed != null, "range.tscn must load")
	var range_scene: Node = range_packed.instantiate()
	_check(range_scene != null, "range.tscn must instantiate")
	root.add_child(range_scene)
	current_scene = range_scene

	# Simulate a stray HighFidelityBuilder on root before quality application
	var stray2 := Node3D.new()
	stray2.name = "HighFidelityBuilder"
	root.add_child(stray2)

	for q in ["High", "Ultra"]:
		MobilePerformance.apply_graphics_quality(range_scene, q)
		_check(root.get_node_or_null("HighFidelityBuilder") == null,
			"Root must never hold HighFidelityBuilder when Range is active (%s)" % q)
		var b := range_scene.get_node_or_null("HighFidelityBuilder")
		if b != null:
			_check(b.get_node_or_null("HighFidelityGrass") == null,
				"HighFidelityGrass must not spawn on Range (%s)" % q)
			_check(b.get_node_or_null("UltraFidelityGrass") == null,
				"UltraFidelityGrass must not spawn on Range (%s)" % q)
		_check(range_scene.get_node_or_null("UltraWildflowersAndCrests") == null,
			"UltraWildflowersAndCrests must not spawn on Range (%s)" % q)
		_check(range_scene.get_node_or_null("ThickRoughGrassMultiMesh") == null,
			"ThickRoughGrassMultiMesh must not spawn on Range (%s)" % q)
		if q == "Ultra":
			_check(range_scene.get_node_or_null("UltraFlagshipRange") != null,
				"Phase 6 Flagship 3D Driving Range must mount on Range (Ultra)")
		var trees := range_scene.get_node_or_null("DrivingRangeTrees")
		if trees != null:
			_check(trees.get_node_or_null("HighFidelityBuilder") == null,
				"DrivingRangeTrees must not have its own HighFidelityBuilder (%s)" % q)

	current_scene = null
	range_scene.queue_free()
	print("PASS: Driving range never spawns long grass or persists root HighFidelityBuilder!")
	quit(0)
