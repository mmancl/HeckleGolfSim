extends SceneTree

## Targeted validation for Agent 3A:
##   1. Strict Scene-Type Guard in UltraFidelityGrass (Driving Range, Putting, Chipping, ClosestToPin, Training vs Course)
##   2. Concentric Hero Foreground Rough Ring (0-9.5m, 2400 instances) & Mid Ring (8.5-26m, 1800 instances)
##   3. Zero CPU MultiMesh rebuilds while ball is in flight or rolling
##   4. Zero-Glow Grounding uniforms (ultra_rough_map, terrain_ao_map) & SunLight sun_direction sync
##   5. grass_blades_ultra.gdshader verification (cloud shadow 0.0028, pine-duff culling > 0.65, Kajiya-Kay specular)

const UltraGrassScript = preload("res://HighFidelity/Foliage/ultra_fidelity_grass.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=======================================================")
	print("  RUNNING ULTRA FIDELITY GRASS (AGENT 3A) UNIT TESTS   ")
	print("=======================================================")

	var gs = root.get_node_or_null("/root/GlobalSettings")
	if gs == null:
		var gs_script = load("res://Utils/Settings/global_settings.gd")
		gs = gs_script.new()
		gs.name = "GlobalSettings"
		root.add_child(gs)

	await _test_scene_type_guard()
	await _test_concentric_rings_maps_sun_and_motion_guard()
	_test_shader_source_contracts()

	print("\n=======================================================")
	print("ALL ULTRA FIDELITY GRASS (AGENT 3A) TESTS PASSED!")
	print("=======================================================\n")
	quit(0)


func _test_scene_type_guard() -> void:
	print("\n--- TEST 1: Strict Scene-Type Guard (Non-Course Scenes Never Spawn 3D Grass) ---")
	for non_course_name in ["Range", "PuttingPractice", "ChippingChallenge", "ClosestToPin", "LoftControl", "ShapePractice", "TrainingArena"]:
		var scene := Node3D.new()
		scene.name = non_course_name
		root.add_child(scene)

		var grass := UltraGrassScript.new()
		scene.add_child(grass)
		grass.setup(scene)
		grass.set_fescue_enabled(true)
		grass._refresh_anchor(true)
		grass._process(0.1)
		await process_frame

		assert(grass.get("_hero_mmi") == null, "%s must not spawn _hero_mmi" % non_course_name)
		assert(grass.get("_reg_mmi") == null, "%s must not spawn _reg_mmi" % non_course_name)
		assert(grass.get("_med_mmi") == null, "%s must not spawn _med_mmi" % non_course_name)
		assert(grass.get("_fescue_near_mmi") == null, "%s must not spawn _fescue_near_mmi" % non_course_name)
		assert(grass.get("_fescue_far_mmi") == null, "%s must not spawn _fescue_far_mmi" % non_course_name)
		assert(grass.get_child_count() == 0, "%s UltraFidelityGrass must have 0 child nodes" % non_course_name)

		scene.queue_free()
		await process_frame
	print("  PASS: Non-course scenes spawn zero Ultra 3D grass.")


func _test_concentric_rings_maps_sun_and_motion_guard() -> void:
	print("\n--- TEST 2: Concentric Hero Ring, Maps, Sun Sync & Zero Rebuild During Ball Motion ---")
	var course := Node3D.new()
	course.name = "TestAlpineCourse"

	# Terrain with splat_map, terrain_ao_map, and ultra_rough_map
	var terrain := MeshInstance3D.new()
	terrain.name = "UnifiedTerrain"
	var pm := PlaneMesh.new()
	pm.size = Vector2(200.0, 200.0)
	var tmat := ShaderMaterial.new()
	tmat.shader = load("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader") as Shader

	var simg := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	simg.fill(Color(0.0, 0.0, 0.0, 0.0))
	tmat.set_shader_parameter("splat_map", ImageTexture.create_from_image(simg))

	var ao_img := Image.create(32, 32, false, Image.FORMAT_R8)
	ao_img.fill(Color(0.6, 0.0, 0.0, 1.0))
	var ao_tex := ImageTexture.create_from_image(ao_img)
	tmat.set_shader_parameter("terrain_ao_map", ao_tex)

	var u_img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	u_img.fill(Color(0.3, 0.1, 0.2, 1.0))
	var u_tex := ImageTexture.create_from_image(u_img)
	tmat.set_shader_parameter("ultra_rough_map", u_tex)
	terrain.set_meta("ultra_rough_map", u_tex)
	terrain.set_meta("ultra_rough_image", u_img)

	pm.surface_set_material(0, tmat)
	terrain.mesh = pm
	course.add_child(terrain)

	# SunLight with custom orientation
	var sun := DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.rotation_degrees = Vector3(-35.0, 42.0, 0.0)
	course.add_child(sun)

	# Mock Golf Ball in group "golf_ball"
	var ball := CharacterBody3D.new()
	ball.name = "GolfBall"
	ball.add_to_group("golf_ball")
	ball.set_script(load("res://tests/mock_ball_state.gd") if ResourceLoader.exists("res://tests/mock_ball_state.gd") else null)
	ball.position = Vector3(0.0, 0.0, 0.0)
	course.add_child(ball)

	root.add_child(course)
	await process_frame

	var grass := UltraGrassScript.new()
	course.add_child(grass)
	grass.setup(course)
	await process_frame

	var hero_mmi := grass.get("_hero_mmi") as MultiMeshInstance3D
	var reg_mmi := grass.get("_reg_mmi") as MultiMeshInstance3D
	var med_mmi := grass.get("_med_mmi") as MultiMeshInstance3D
	assert(hero_mmi != null and hero_mmi.multimesh != null, "Course must build _hero_mmi")
	assert(reg_mmi != null and reg_mmi.multimesh != null, "Course must build _reg_mmi")
	assert(hero_mmi.multimesh.instance_count == 2400, "HERO_ROUGH_COUNT must be 2400")
	assert(reg_mmi.multimesh.instance_count == 1800, "REG_ROUGH_COUNT must be 1800")

	# Verify Hero & Mid Ring distance parameters & uniform bindings
	var hero_mat := hero_mmi.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	var reg_mat := reg_mmi.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	assert(hero_mat != null and reg_mat != null, "Rough rings must have ShaderMaterial")
	assert(is_equal_approx(float(hero_mat.get_shader_parameter("fade_start_distance")), 7.5),
		"Hero ring fade_start_distance must be 7.5")
	assert(is_equal_approx(float(hero_mat.get_shader_parameter("max_render_distance")), 10.5),
		"Hero ring max_render_distance must be 10.5")
	assert(bool(hero_mat.get_shader_parameter("has_ultra_rough_map")) == true,
		"Grass material must bind has_ultra_rough_map = true")
	assert(hero_mat.get_shader_parameter("ultra_rough_map") == u_tex,
		"Grass material must bind ultra_rough_map texture")
	assert(bool(hero_mat.get_shader_parameter("has_terrain_ao_map")) == true,
		"Grass material must bind has_terrain_ao_map = true")
	assert(hero_mat.get_shader_parameter("terrain_ao_map") == ao_tex,
		"Grass material must bind terrain_ao_map texture")

	var expected_sun := -sun.global_transform.basis.z.normalized()
	var bound_sun: Vector3 = hero_mat.get_shader_parameter("sun_direction")
	assert(bound_sun.distance_to(expected_sun) < 0.001,
		"Grass sun_direction must match SunLight direction (%s vs %s)" % [str(bound_sun), str(expected_sun)])

	# Verify concentric ring constants & material distance parameters
	assert(is_equal_approx(UltraGrassScript.HERO_ROUGH_RADIUS, 9.5), "HERO_ROUGH_RADIUS must be 9.5")
	assert(is_equal_approx(UltraGrassScript.REG_ROUGH_INNER_RADIUS, 8.5), "REG_ROUGH_INNER_RADIUS must be 8.5")
	assert(is_equal_approx(UltraGrassScript.REG_ROUGH_OUTER_RADIUS, 26.0), "REG_ROUGH_OUTER_RADIUS must be 26.0")
	assert(is_equal_approx(float(reg_mat.get_shader_parameter("fade_start_distance")), 18.0),
		"Mid ring fade_start_distance must be 18.0")
	assert(is_equal_approx(float(reg_mat.get_shader_parameter("max_render_distance")), 27.0),
		"Mid ring max_render_distance must be 27.0")

	if DisplayServer.get_name() != "headless":
		var hero_max_r := 0.0
		for i in range(hero_mmi.multimesh.instance_count):
			var xf := hero_mmi.multimesh.get_instance_transform(i)
			if xf.basis.get_scale().length() > 0.01:
				var r := Vector2(xf.origin.x, xf.origin.z).length()
				hero_max_r = maxf(hero_max_r, r)
				assert(r <= 9.51, "Hero ring instance must be within 9.5m (got %.2f)" % r)
		assert(hero_max_r > 7.5, "Hero ring must cover outer edge near 9.5m (got %.2f)" % hero_max_r)

		var reg_min_r := 999.0
		var reg_max_r := 0.0
		for i in range(reg_mmi.multimesh.instance_count):
			var xf := reg_mmi.multimesh.get_instance_transform(i)
			if xf.basis.get_scale().length() > 0.01:
				var r := Vector2(xf.origin.x, xf.origin.z).length()
				reg_min_r = minf(reg_min_r, r)
				reg_max_r = maxf(reg_max_r, r)
				assert(r >= 8.49 and r <= 26.01, "Mid ring instance must be in 8.5..26m (got %.2f)" % r)
		assert(reg_min_r < 9.5 and reg_max_r > 23.0, "Mid ring must span 8.5..26m")

	# Verify ZERO CPU MultiMesh rebuilds while ball is moving, then rebuild when ball rests
	var anchor_before: Vector3 = grass.get("_last_anchor_pos")
	ball.velocity = Vector3(25.0, 5.0, 0.0)
	ball.position = Vector3(30.0, 0.0, 0.0)
	grass.set("_freecam_cooldown", 0.0)
	grass._process(0.2)
	assert(grass.get("_last_anchor_pos") == anchor_before,
		"Anchor must NOT rebuild while ball is moving")

	ball.velocity = Vector3.ZERO
	grass._process(0.2)
	assert(grass.get("_last_anchor_pos").distance_to(Vector3(30.0, 0.0, 0.0)) < 0.01,
		"Anchor must refresh once ball comes to rest")

	# Verify cleanup when fescue disabled / torn down
	grass.set_fescue_enabled(false)
	assert(hero_mmi.visible and reg_mmi.visible and not med_mmi.visible,
		"Disabling fescue hides medium/fescue while keeping hero/regular rough visible")

	grass._cleanup_grass_nodes()
	await process_frame
	assert(grass.get("_hero_mmi") == null, "_cleanup_grass_nodes must clean up _hero_mmi")

	course.queue_free()
	await process_frame
	print("  PASS: Concentric Hero/Mid rings, map uniforms, SunLight sync, motion guard, and cleanup verified.")


func _test_shader_source_contracts() -> void:
	print("\n--- TEST 3: grass_blades_ultra.gdshader Contracts ---")
	var src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/grass_blades_ultra.gdshader")
	assert(src.contains("uniform vec3 sun_direction"), "Shader must declare sun_direction uniform")
	assert(src.contains("uniform bool has_ultra_rough_map"), "Shader must declare has_ultra_rough_map")
	assert(src.contains("uniform sampler2D ultra_rough_map"), "Shader must declare ultra_rough_map")
	assert(src.contains("uniform bool has_terrain_ao_map"), "Shader must declare has_terrain_ao_map")
	assert(src.contains("uniform sampler2D terrain_ao_map"), "Shader must declare terrain_ao_map")
	assert(src.contains("canopy_floor_ao > 0.65"), "Shader must hash-cull heavy pine-duff floors (> 0.65)")
	assert(src.contains("v_world_xz * 0.0028"), "Shader must sync cloud shadow UV scale to 0.0028")
	assert(not src.contains("0.0065"), "Old 0.0065 cloud shadow UV scale must be removed")
	assert(src.contains("kajiya_spec"), "Shader must compute Kajiya-Kay-style sunlit strand specular")
	print("  PASS: Shader uniforms, pine-duff culling, Kajiya-Kay specular, and 0.0028 cloud shadow verified.")
