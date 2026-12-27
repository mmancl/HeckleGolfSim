extends SceneTree

## Targeted unit & regression tests for Phase 3:
##   - Change 3.1: Automatic 6-Biome Classifier (GDScript & real-world geography checks)
##   - Change 3.2: Pre-baked 36-asset Botanical 3D glTF Library & 13 CC0 Poly Haven models
##   - Change 3.3: Upgraded Hemi-Octahedral Impostor Shader (no 500m hard cull, zero hacks)
##   - Change 3.4: Zero-Tree Playable Clearance Validator + Quick Tree-Removal Overrides
##                 + Multi-course automated clearance audit

const BiomeClassifierScript = preload("res://HighFidelity/Foliage/biome_classifier.gd")
const TreeClearanceScript = preload("res://HighFidelity/Foliage/tree_clearance_validator.gd")
const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING PHASE 3 TREES, BIOMES & IMPOSTORS TESTS      ")
	print("=======================================================")

	_test_biome_classifier()
	_test_clearance_validator()
	_test_tree_override_persistence()
	_test_impostor_shader_and_no_500m_cull()
	_test_ultra_pack_botanical_library()
	_test_saved_course_clearance_audit()

	if _failures.is_empty():
		print("\nALL PHASE 3 TESTS PASSED!")
		quit(0)
	else:
		print("\nPHASE 3 TESTS FAILED (%d failures):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)


func _test_biome_classifier() -> void:
	print("\n--- TEST 1: Automatic 6-Biome Classifier ---")
	var cases := [
		[47.668166, -116.756435, 660.0, -1.0, "The Coeur d'Alene Resort Golf Course", BiomeClassifierScript.PNW_ALPINE],
		[43.1890, -124.3910, 40.0, 1.5, "Bandon Dunes Golf Resort", BiomeClassifierScript.COASTAL_LINKS],
		[56.3436, -2.8025, 10.0, 0.5, "Old Course at St Andrews Links", BiomeClassifierScript.COASTAL_LINKS],
		[33.6061, -111.9089, 430.0, -1.0, "TPC Scottsdale", BiomeClassifierScript.DESERT_CANYON],
		[36.2200, -116.8200, -40.0, -1.0, "Devil's Golf Course", BiomeClassifierScript.DESERT_CANYON],
		[30.1975, -81.3942, 6.0, 5.0, "TPC Sawgrass", BiomeClassifierScript.SOUTHEAST_SUBTROPICAL],
		[44.4320, -88.0810, 210.0, -1.0, "Mid Vallee Golf Course", BiomeClassifierScript.TEMPERATE_PARKLAND],
		[40.7128, -74.0060, 30.0, 40.0, "Bethpage Black", BiomeClassifierScript.TEMPERATE_PARKLAND],
		[60.1699, 24.9384, 35.0, 10.0, "Helsinki Golf", BiomeClassifierScript.BOREAL_NORDIC],
		[59.9139, 10.7522, 120.0, 15.0, "Oslo Golf Club", BiomeClassifierScript.BOREAL_NORDIC],
	]
	for c in cases:
		var got: String = BiomeClassifierScript.classify(c[0], c[1], c[2], c[3], [], c[4])
		_check(got == c[5], "Biome mismatch for %s: expected %s got %s" % [c[4], c[5], got])

	for b in BiomeClassifierScript.ALL_BIOMES:
		var p: Dictionary = BiomeClassifierScript.get_profile(b)
		_check(not (p.get("tree_weights", []) as Array).is_empty(), "Biome %s must have tree_weights" % b)
		var sp := BiomeClassifierScript.pick_species(b, 0.25, false)
		_check(not sp.is_empty(), "Biome %s must pick valid species" % b)
	print("  PASS: All 6 biomes & 10 real-world golf destinations classified accurately.")


func _test_clearance_validator() -> void:
	print("\n--- TEST 2: Mandatory Zero-Tree Playable Clearance Validator ---")
	var course_json := {
		"Course Info": {
			"Cart Paths": [[[50.0, -10.0], [50.0, 80.0]]]
		},
		"Hole Info": {
			"1": {
				"Tee Boxes": {"Blue": [0.0, 0.0]},
				"Hole Path": [[0.0, 0.0], [0.0, 200.0]],
				"Hole Location": [0.0, 200.0],
			}
		}
	}
	var root := Node3D.new()
	var ctx := TreeClearanceScript.build_clearance_context(root, course_json)
	# Add synthetic green, fairway, bunker, water polygons
	ctx["greens"].append(PackedVector2Array([Vector2(-10, 190), Vector2(10, 190), Vector2(10, 210), Vector2(-10, 210)]))
	ctx["green_rects"].append(Rect2(-15, 185, 30, 30))
	ctx["fairways"].append(PackedVector2Array([Vector2(-15, 50), Vector2(15, 50), Vector2(15, 170), Vector2(-15, 170)]))
	ctx["fairway_rects"].append(Rect2(-18, 47, 36, 126))
	ctx["bunkers"].append(PackedVector2Array([Vector2(18, 175), Vector2(28, 175), Vector2(28, 185), Vector2(18, 185)]))
	ctx["bunker_rects"].append(Rect2(15, 172, 16, 16))
	ctx["water"].append(PackedVector2Array([Vector2(-40, 100), Vector2(-22, 100), Vector2(-22, 140), Vector2(-40, 140)]))
	ctx["water_rects"].append(Rect2(-43, 97, 24, 46))

	_check(TreeClearanceScript.check_violation(Vector2(0, 0), ctx) == "tee_point", "Inside tee must reject")
	_check(TreeClearanceScript.check_violation(Vector2(5.5, 0), ctx) == "tee_point", "Within +6m tee buffer must reject")
	_check(TreeClearanceScript.check_violation(Vector2(1.5, 25.0), ctx) == "tee_sightline", "Inside 12-deg forward launch sightline must reject")
	_check(TreeClearanceScript.check_violation(Vector2(0, 187.5), ctx) == "green", "Within +4m green collar must reject")
	_check(TreeClearanceScript.check_violation(Vector2(16.5, 110.0), ctx) == "fairway", "Within +2m fairway must reject")
	_check(TreeClearanceScript.check_violation(Vector2(29.2, 180.0), ctx) == "bunker", "Within +2m bunker must reject")
	_check(TreeClearanceScript.check_violation(Vector2(-20.8, 120.0), ctx) == "water", "Within +2m water must reject")
	_check(TreeClearanceScript.check_violation(Vector2(51.5, 30.0), ctx) == "cart_path", "Within +2m cart path must reject")
	_check(TreeClearanceScript.check_violation(Vector2(35.0, 90.0), ctx) == "", "Tree in rough well outside buffers must PASS")
	root.free()
	print("  PASS: All 7 playable-surface clearance buffers & 12-deg sightline verified.")


func _test_tree_override_persistence() -> void:
	print("\n--- TEST 3: Quick Tree-Removal Override Persistence ---")
	var slug := "__phase3_unit_test_slug__"
	TreeClearanceScript.clear_overrides(slug)
	var sample := [{"x": 12.5, "y": 1.0, "z": -34.2, "radius": 2.5}]
	var err := TreeClearanceScript.save_overrides(slug, sample)
	_check(err == OK, "save_overrides must return OK")
	var loaded := TreeClearanceScript.load_overrides(slug)
	_check(loaded.size() == 1 and absf(float(loaded[0]["x"]) - 12.5) < 0.01, "load_overrides must round-trip coordinates")
	TreeClearanceScript.clear_overrides(slug)
	_check(TreeClearanceScript.load_overrides(slug).is_empty(), "clear_overrides must clean file")
	print("  PASS: Per-course tree override persistence round-tripped cleanly.")


func _test_impostor_shader_and_no_500m_cull() -> void:
	print("\n--- TEST 4: Impostor Shader & 500m Hard Cull Removal ---")
	var imp_path := "res://addons/cosmo_tree_gen/shaders/impostor_octahedral.gdshader"
	var sh := load(imp_path) as Shader
	_check(sh != null, "impostor_octahedral.gdshader must compile cleanly")
	var src := FileAccess.get_file_as_string(imp_path)
	_check(src.contains("dot(abs(direction), vec3(1.0))"), "impostor_octahedral.gdshader must use true L1 hemi-octahedron norm")
	_check(src.contains("rough_trans_texture"), "impostor_octahedral.gdshader must support packed rough_trans_texture")
	_check(src.contains("fade_in_start") and src.contains("fade_out_end"), "impostor_octahedral.gdshader must support Bayer LOD cross-fading")
	var f_idx := src.find("void fragment()")
	var frag := src.substr(f_idx) if f_idx >= 0 else src
	for banned in ["cloud_shade", "aerial_haze_color", "sun_tint"]:
		_check(not frag.contains(banned), "impostor_octahedral.gdshader fragment() must NOT contain banned hack: " + banned)

	var ptg := FileAccess.get_file_as_string("res://HighFidelity/Foliage/procedural_tree_generator.gd")
	_check(not ptg.contains("mmi.visibility_range_end = 500.0"), "procedural_tree_generator.gd must NOT have hard 500.0m cull!")
	print("  PASS: Impostor shader upgraded & 500m hard cull removed.")


func _test_ultra_pack_botanical_library() -> void:
	print("\n--- TEST 5: ultra_photoreal_pack.pck v3.0.0 Botanical Library ---")
	UltraPackManager.reset_runtime_state_for_tests()
	var mounted := UltraPackManager.ensure_mounted_if_present()
	_check(mounted, "ultra_photoreal_pack.pck must mount cleanly")
	if not mounted:
		return
	var t_manifest := UltraPackManager.get_tree_manifest()
	var assets := UltraPackManager.get_tree_assets()
	_check(assets.size() >= 36, "Expected >= 36 pre-baked botanical assets, got %d" % assets.size())
	_check(int(t_manifest.get("scanned_understory_count", 0)) >= 13, "Expected >= 13 CC0 Poly Haven scanned models")
	for b in BiomeClassifierScript.ALL_BIOMES:
		var list := UltraPackManager.get_tree_assets_for_biome(b)
		_check(list.size() >= 3, "Biome %s must have >= 3 pre-baked assets, got %d" % [b, list.size()])

	# Verify Coeur d'Alene hero conifer loads LOD0-2 mesh AND 2040x2040 hemi-octahedral impostor
	var lod0 := UltraPackManager.load_tree_lod_mesh("ponderosa_pine_v0", 0)
	_check(lod0 != null and lod0.get_surface_count() >= 1, "ponderosa_pine_v0 LOD0 .glb must load cleanly")
	var imp := UltraPackManager.load_tree_impostor_data("ponderosa_pine_v0")
	_check(not imp.is_empty(), "ponderosa_pine_v0 impostor must load cleanly")
	if not imp.is_empty():
		var alb: Texture2D = imp["albedo"]
		_check(alb != null and alb.get_width() >= 1536, "Impostor atlas must be >= 1536px (2040x2040 target)")
	print("  PASS: Botanical pack verified (%d baked assets across all 6 biomes, %d scanned CC0 models)." % [
		assets.size(), int(t_manifest.get("scanned_understory_count", 0))
	])


func _test_saved_course_clearance_audit() -> void:
	print("\n--- TEST 6: Automated Playable-Clearance Audit on Saved Courses ---")
	var courses_root := ProjectSettings.globalize_path("user://Courses")
	var da := DirAccess.open(courses_root)
	if da == null:
		print("  SKIP: No user://Courses directory found.")
		return
	var audited := 0
	var total_violations_before := 0
	var total_violations_after := 0
	da.list_dir_begin()
	var dname := da.get_next()
	while dname != "":
		if da.current_is_dir() and not dname.begins_with("."):
			var scn_path := courses_root.path_join(dname).path_join("course.scn")
			if FileAccess.file_exists(scn_path):
				var ps := ResourceLoader.load(scn_path) as PackedScene
				if ps != null:
					var inst := ps.instantiate()
					if inst != null:
						inst.set_meta("course_dir", courses_root.path_join(dname))
						var before := TreeClearanceScript.audit_and_prune_scene_trees(inst, true)
						var after := TreeClearanceScript.audit_and_prune_scene_trees(inst, false)
						var bv := int(before.get("violations_found", 0))
						var av := int(after.get("violations_found", 0))
						total_violations_before += bv
						total_violations_after += av
						var biome := BiomeClassifierScript.detect_course_biome(inst)
						print("  [%s] biome=%s trees=%d pruned=%d remaining=%d" % [
							dname, biome, int(before.get("total_trees", 0)), int(before.get("pruned", 0)), av
						])
						_check(av == 0, "Course %s still has %d clearance violations after pruning!" % [dname, av])
						inst.free()
						audited += 1
		dname = da.get_next()
	da.list_dir_end()
	print("  PASS: Audited %d saved courses (violations before=%d, after pruning=%d)." % [
		audited, total_violations_before, total_violations_after
	])
