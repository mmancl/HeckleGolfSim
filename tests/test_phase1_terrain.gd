extends SceneTree

## Targeted unit tests for Phase 1 — HGC2 1cm elevation cache, provider chain,
## adaptive 2:1 quadtree terrain mesh, carved 3D concave bunkers/ponds,
## exact Felzenszwalb SDF agronomy masks, and shader/loader integration.

const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraCourseEnhancer = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const CourseDetailEnhancer = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING PHASE 1 TERRAIN & DEM TARGETED UNIT TESTS    ")
	print("=======================================================")

	_test_csharp_phase1_foundation()
	_test_shaders_and_far_plane()
	await _test_carved_bunker_and_regional_dem_gating()

	if _failures.is_empty():
		print("\nALL PHASE 1 TERRAIN TESTS PASSED!")
		quit(0)
	else:
		print("\nPHASE 1 TERRAIN TESTS FAILED (%d failures):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)


func _test_csharp_phase1_foundation() -> void:
	print("\n--- TEST 1: C# HGC2 1cm codec, Adaptive Quadtree, Carved Bunkers/Ponds, Exact SDF ---")
	var loader_script = load("res://Courses/OsmMapLoader.cs")
	_check(loader_script != null, "OsmMapLoader.cs must load cleanly")
	if loader_script == null:
		return
	var loader = loader_script.new()
	var res: Dictionary = loader.call("VerifyPhase1Foundation")
	print("  VerifyPhase1Foundation: ", res)

	var max_err: float = float(res.get("hgc2_max_err_m", 999.0))
	_check(max_err <= 0.011, "HGC2 1cm quantization error must be <= 0.011m, got %f" % max_err)
	_check(bool(res.get("hgc2_is_lidar", false)) == true, "HGC2 must preserve IsLidar metadata")
	_check(int(res.get("hgc2_bytes", 9999999)) < int(res.get("hgc2_raw_bytes", 1)) / 2, "HGC2 must compress elevation by >2x")

	_check(int(res.get("adaptive_verts", 0)) > 500, "Adaptive quadtree must subdivide feature areas cleanly")
	_check(int(res.get("adaptive_tris", 0)) > 1000, "Adaptive quadtree must emit triangles")
	_check(float(res.get("adaptive_finest_m", 99.0)) <= 0.30, "Adaptive quadtree finest leaf must be <= 0.30m")

	var b_off: float = float(res.get("bunker_center_offset_m", 0.0))
	_check(b_off <= -0.35 and b_off >= -1.60, "Carved bunker depression must be in [-1.60, -0.35]m, got %f" % b_off)
	var pond_d: float = float(res.get("pond_deep_depth_m", 0.0))
	_check(pond_d >= 2.0 and pond_d <= 3.5, "Carved pond basin depth must be in [2.0, 3.5]m, got %f" % pond_d)

	var sdf_in: int = int(res.get("sdf_green_center_byte", 0))
	var sdf_out: int = int(res.get("sdf_green_outside_byte", 255))
	_check(sdf_in > 220, "SDF inside green center must encode strong positive distance (>220), got %d" % sdf_in)
	_check(sdf_out < 30, "SDF far outside green must encode strong negative distance (<30), got %d" % sdf_out)

	_check(bool(res.get("has_open_meteo_in_chain", true)) == false, "24x24 Open-Meteo must NOT be in primary provider chain")
	_check(int(res.get("provider_count", 0)) >= 7, "Provider chain must include US, international LiDAR, COP30, and AWS Terrarium z15")
	loader.free()
	print("  PASS: C# Phase 1 foundation verified.")


func _test_shaders_and_far_plane() -> void:
	print("\n--- TEST 2: Shaders compile cleanly & camera far plane supports 22km DEM ---")
	var reg_shader := load("res://Courses/Environments/shaders/regional_dem_ultra.gdshader") as Shader
	_check(reg_shader != null, "regional_dem_ultra.gdshader must load")
	var reg_src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/regional_dem_ultra.gdshader")
	_check(not reg_src.contains("fog_disabled"), "regional_dem_ultra.gdshader must NOT disable atmospheric fog")

	var mtn_src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/ultra_alpine_mountains.gdshader")
	_check(not mtn_src.contains("fog_disabled"), "ultra_alpine_mountains.gdshader must NOT disable atmospheric fog")

	var lip_shader := load("res://Courses/Environments/shaders/bunker_lip_ultra.gdshader") as Shader
	_check(lip_shader != null, "bunker_lip_ultra.gdshader must load")

	var splat_src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader")
	_check(splat_src.contains("has_sdf_agronomy") and splat_src.contains("sdf_clipmap_a") and splat_src.contains("aerial_macro_tint"),
		"terrain_splat_ultra.gdshader must declare dual-resolution SDF and macro-tint uniforms")

	var cap := HighFidelityLighting.get_ultra_physical_camera_attributes()
	_check(cap.frustum_far >= 22000.0, "CameraAttributesPhysical frustum_far must be >= 22000m for regional DEM")
	print("  PASS: Shaders and 22km+ far plane verified.")


func _test_carved_bunker_and_regional_dem_gating() -> void:
	print("\n--- TEST 3: Carved bunkers & RegionalDemSkirt gating replace legacy overlays ---")
	var course := Node3D.new()
	course.name = "TestPhase1Course"

	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	plane.subdivide_width = 8
	plane.subdivide_depth = 8
	var terrain := MeshInstance3D.new()
	terrain.name = "UnifiedTerrain"
	terrain.mesh = plane
	terrain.set_meta("carved_bunkers_v2", true)
	terrain.set_meta("carved_bunker_polys", [PackedVector2Array([Vector2(-5, -5), Vector2(5, -5), Vector2(5, 5), Vector2(-5, 5)])])
	course.add_child(terrain)

	var old_mtn := Node3D.new()
	old_mtn.name = "UltraDistantMountains"
	old_mtn.visible = true
	course.add_child(old_mtn)

	var old_skirt := MeshInstance3D.new()
	old_skirt.name = "HorizonSkirt"
	old_skirt.visible = true
	course.add_child(old_skirt)

	var reg_skirt := MeshInstance3D.new()
	reg_skirt.name = "RegionalDemSkirt"
	reg_skirt.visible = false
	course.add_child(reg_skirt)

	root.add_child(course)
	await process_frame

	var h_info := CourseDetailEnhancer._build_terrain_height_lookup(course)
	var hf_b_cnt := CourseDetailEnhancer._build_recessed_3d_bunkers(course, h_info, false)
	_check(hf_b_cnt == 0, "CourseDetailEnhancer must skip floating HighFidelityBunkers when carved_bunkers_v2=true")

	var ub := UltraCourseEnhancer.ensure_ultra_bunkers(course, false)
	_check(ub == null, "UltraCourseEnhancer must skip floating UltraBunkers when carved_bunkers_v2=true")

	var um := UltraCourseEnhancer.ensure_ultra_mountain_backdrop(course, false)
	_check(um == null and old_mtn.visible == false, "UltraDistantMountains must stay hidden when RegionalDemSkirt exists")

	UltraCourseEnhancer.apply_ultra_horizon_skirt(course, true)
	_check(reg_skirt.visible == true and old_skirt.visible == false, "RegionalDemSkirt must replace HorizonSkirt")

	var collected := UltraCourseEnhancer._collect_bunker_polygons(course)
	_check(collected.size() == 1, "UltraBunkerLipGrass polygon collection must read carved_bunker_polys")

	course.queue_free()
	await process_frame
	print("  PASS: Carved bunker & regional DEM gating verified.")
