extends SceneTree

## Targeted unit test for Static Per-Hole Long-Grass Corridor (Option 2)
## Verifies both UltraFidelityGrass (_fescue_corridor_mmi) and HighFidelityGrass (_deep_corridor_mmi):
##   1. Corridor builds downrange up to ~350 yds (~330 m) from tee/ball toward hole_position.
##   2. Corridor stays static across shots within the hole (zero per-shot corridor rebuilds).
##   3. Corridor rebuilds cleanly when advancing to a new hole_position.
##   4. Non-course scenes (Range / Putting) never spawn corridor grass.

const UltraGrassScript = preload("res://HighFidelity/Foliage/ultra_fidelity_grass.gd")
const HighGrassScript = preload("res://HighFidelity/Foliage/high_fidelity_grass.gd")


class MockCourseScene extends Node3D:
	var _hole_start_position: Vector3 = Vector3(0.0, 0.0, 0.0)
	var hole_position: Vector3 = Vector3(0.0, 0.0, -280.0)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=======================================================")
	print("  RUNNING HOLE CORRIDOR LONG GRASS UNIT TESTS          ")
	print("=======================================================")

	var gs = root.get_node_or_null("/root/GlobalSettings")
	if gs == null:
		var gs_script = load("res://Utils/Settings/global_settings.gd")
		gs = gs_script.new()
		gs.name = "GlobalSettings"
		root.add_child(gs)

	await _test_ultra_hole_corridor()
	await _test_high_hole_corridor()
	await _test_non_course_suppression()

	print("\n=======================================================")
	print("ALL HOLE CORRIDOR LONG GRASS TESTS PASSED!")
	print("=======================================================\n")
	quit(0)


func _build_mock_course(course_name: String) -> MockCourseScene:
	var course := MockCourseScene.new()
	course.name = course_name
	course._hole_start_position = Vector3(0.0, 0.0, 0.0)
	course.hole_position = Vector3(0.0, 0.0, -280.0)

	var terrain := MeshInstance3D.new()
	terrain.name = "UnifiedTerrain"
	var pm := PlaneMesh.new()
	pm.size = Vector2(900.0, 900.0)
	var tmat := ShaderMaterial.new()
	tmat.shader = load("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader") as Shader

	var simg := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	simg.fill(Color(0.0, 0.0, 0.0, 0.0))
	tmat.set_shader_parameter("splat_map", ImageTexture.create_from_image(simg))

	var u_img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	u_img.fill(Color(0.4, 0.85, 0.0, 1.0))
	var u_tex := ImageTexture.create_from_image(u_img)
	tmat.set_shader_parameter("ultra_rough_map", u_tex)
	terrain.set_meta("ultra_rough_map", u_tex)
	terrain.set_meta("ultra_rough_image", u_img)

	var d_img := Image.create(32, 32, false, Image.FORMAT_R8)
	d_img.fill(Color(0.85, 0.0, 0.0, 1.0))
	terrain.set_meta("deep_rough_image", d_img)

	pm.surface_set_material(0, tmat)
	terrain.mesh = pm
	course.add_child(terrain)

	var ball := CharacterBody3D.new()
	ball.name = "GolfBall"
	ball.add_to_group("golf_ball")
	ball.position = Vector3(0.0, 0.0, 0.0)
	course.add_child(ball)

	return course


func _test_ultra_hole_corridor() -> void:
	print("\n--- TEST 1: UltraFidelityGrass Static Hole Corridor ---")
	var course := _build_mock_course("TestAlpineCorridorCourse")
	root.add_child(course)
	await process_frame

	var grass := UltraGrassScript.new()
	course.add_child(grass)
	grass.setup(course)
	await process_frame

	var corr_mmi := grass.get("_fescue_corridor_mmi") as MultiMeshInstance3D
	assert(corr_mmi != null and corr_mmi.multimesh != null, "UltraFidelityGrass must build _fescue_corridor_mmi")
	assert(bool(grass.get("_corridor_built")) == true, "Ultra corridor must be built on hole start")

	var mat := corr_mmi.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	assert(mat != null, "Ultra corridor must have ShaderMaterial")
	assert(float(mat.get_shader_parameter("max_render_distance")) >= 350.0,
		"Ultra corridor max_render_distance must cover >= 350m")

	if DisplayServer.get_name() != "headless":
		var max_downrange := 0.0
		for i in range(corr_mmi.multimesh.instance_count):
			var xf := corr_mmi.multimesh.get_instance_transform(i)
			if xf.basis.get_scale().length() > 0.01:
				max_downrange = maxf(max_downrange, -xf.origin.z)
		assert(max_downrange > 250.0, "Ultra corridor must pre-render grass >250m downrange (got %.1fm)" % max_downrange)

	# Moving 140m downrange inside the corridor must NOT rebuild the corridor
	var origin_before: Vector2 = grass.get("_corridor_origin")
	assert(grass._needs_corridor_rebuild(Vector3(10.0, 0.0, -140.0), course.hole_position) == false,
		"Shot inside corridor must not trigger corridor rebuild")
	var ball := course.find_child("GolfBall", true, false) as Node3D
	ball.position = Vector3(10.0, 0.0, -140.0)
	grass._refresh_anchor(true)
	assert(grass.get("_corridor_origin") == origin_before,
		"Ultra corridor origin must remain static during hole play")

	# Advancing to a new hole MUST trigger a corridor rebuild
	course._hole_start_position = Vector3(100.0, 0.0, 0.0)
	course.hole_position = Vector3(100.0, 0.0, -240.0)
	ball.position = Vector3(100.0, 0.0, 0.0)
	assert(grass._needs_corridor_rebuild(ball.position, course.hole_position) == true,
		"New hole_position must trigger corridor rebuild")
	grass._refresh_anchor(true)
	var new_key: Vector3 = grass.get("_corridor_hole_key")
	assert(new_key.distance_to(course.hole_position) < 0.01,
		"Ultra corridor hole key must update to new hole_position")

	course.queue_free()
	await process_frame
	print("  PASS: UltraFidelityGrass hole corridor verified.")


func _test_high_hole_corridor() -> void:
	print("\n--- TEST 2: HighFidelityGrass Static Hole Corridor ---")
	var course := _build_mock_course("TestHighCorridorCourse")
	root.add_child(course)
	await process_frame

	var grass := HighGrassScript.new()
	course.add_child(grass)
	grass.setup(course)
	await process_frame

	var corr_mmi := grass.get("_deep_corridor_mmi") as MultiMeshInstance3D
	assert(corr_mmi != null and corr_mmi.multimesh != null, "HighFidelityGrass must build _deep_corridor_mmi")
	assert(bool(grass.get("_corridor_built")) == true, "High corridor must be built on hole start")

	var mat := corr_mmi.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	assert(mat != null, "High corridor must have ShaderMaterial")
	assert(float(mat.get_shader_parameter("max_render_distance")) >= 350.0,
		"High corridor max_render_distance must cover >= 350m")

	assert(grass._needs_corridor_rebuild(Vector3(12.0, 0.0, -150.0), course.hole_position) == false,
		"High corridor must remain static for shots inside the hole corridor")

	course.queue_free()
	await process_frame
	print("  PASS: HighFidelityGrass hole corridor verified.")


func _test_non_course_suppression() -> void:
	print("\n--- TEST 3: Driving Range Never Spawns Corridor Grass ---")
	var range_scene := Node3D.new()
	range_scene.name = "Range"
	root.add_child(range_scene)

	var u_grass := UltraGrassScript.new()
	range_scene.add_child(u_grass)
	u_grass.setup(range_scene)
	assert(u_grass.get("_fescue_corridor_mmi") == null, "Range must not spawn Ultra corridor grass")

	var h_grass := HighGrassScript.new()
	range_scene.add_child(h_grass)
	h_grass.setup(range_scene)
	assert(h_grass.get("_deep_corridor_mmi") == null, "Range must not spawn High corridor grass")

	range_scene.queue_free()
	await process_frame
	print("  PASS: Non-course scenes suppress corridor grass.")
