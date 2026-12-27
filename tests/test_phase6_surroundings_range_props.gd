extends SceneTree

## Targeted Validation Suite for Phase 6 (Ultra Contextual Surroundings, Storytelling Props,
## Ambient Life, Flagship 3D Driving Range & Practice Unlock, Broadcast Cinema Camera)

const UltraPackManagerGD = preload("res://Utils/DLC/ultra_pack_manager.gd")
const UltraLightingGlobalsGD = preload("res://HighFidelity/Lighting/ultra_lighting_globals.gd")
const UltraSurroundingsEnhancerGD = preload("res://HighFidelity/Terrain/ultra_surroundings_enhancer.gd")
const UltraCoursePropsGD = preload("res://HighFidelity/Terrain/ultra_course_props.gd")
const UltraAmbientLifeGD = preload("res://HighFidelity/Terrain/ultra_ambient_life.gd")
const UltraFlagshipRangeGD = preload("res://HighFidelity/Range/ultra_flagship_range.gd")
const UltraPracticeEnhancerGD = preload("res://HighFidelity/Range/ultra_practice_enhancer.gd")
const BroadcastCameraControllerGD = preload("res://HighFidelity/Cameras/broadcast_camera_controller.gd")
const BiomeClassifierGD = preload("res://HighFidelity/Foliage/biome_classifier.gd")
const BallTrailScript = preload("res://Player/ball_trail.gd")
const FlagBuilderGD = preload("res://Courses/Range/flag_builder.gd")
const HighFidelityLightingGD = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const MobilePerformanceGD = preload("res://Utils/mobile_performance.gd")

class _MockPhantomRes:
	var far: float = 1000.0

class _MockPhantomCam:
	extends Node3D
	var camera_3d_resource: _MockPhantomRes = _MockPhantomRes.new()

var _failures: Array[String] = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("  [FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	print("=== RUNNING PHASE 6 SURROUNDINGS, PROPS, RANGE & CAMERA TESTS ===")
	UltraPackManagerGD.ensure_mounted_if_present()

	_test_phase6_manifest_and_glb_loading()
	_test_building_shader_dusk_and_osm_contracts()
	_test_surroundings_enhancer_and_tier_restore()
	_test_course_props_signs_and_flag_emblems()
	_test_ambient_life_and_settings()
	_test_practice_unlock_and_flagship_range()
	_test_broadcast_camera_and_catmull_rom_tracer()
	_test_water_planar_border_fix()
	await _test_ultra_daylight_fog_and_phantom_camera_far()

	if _failures.is_empty():
		print("\n=== ALL PHASE 6 TESTS PASSED ===")
		quit(0)
	else:
		print("\n=== PHASE 6 TESTS FAILED (%d failures) ===" % _failures.size())
		quit(1)


func _test_phase6_manifest_and_glb_loading() -> void:
	print("\n--- TEST 1: Phase 6 Manifest & 30 PBR .glb Assets ---")
	var manifest := UltraPackManagerGD.get_phase6_manifest()
	_check(not manifest.is_empty(), "phase6_manifest.json must load cleanly")
	var expected_paths: Array[String] = []
	for group_key in ["clubhouses", "props", "vehicles_and_ambient", "range"]:
		var arr: Array = manifest.get(group_key, [])
		for entry in arr:
			if entry is Dictionary and entry.has("path"):
				expected_paths.append(str(entry["path"]))
	_check(expected_paths.size() == 33, "Expected 33 Phase 6 GLB assets in manifest (got %d)" % expected_paths.size())

	var loaded_meshes := 0
	for p in expected_paths:
		var mesh := UltraPackManagerGD.load_glb_mesh(p)
		_check(mesh != null and mesh.get_surface_count() > 0, "GLB mesh must load with geometry: %s" % p)
		if mesh != null:
			loaded_meshes += 1
	_check(loaded_meshes == 33, "All 33 Phase 6 .glb meshes must load at runtime")

	for gp in ["res://UltraAssets/ambient/golfer_male_a.glb", "res://UltraAssets/ambient/golfer_male_b.glb"]:
		var gscn := UltraPackManagerGD.load_glb_scene(gp)
		_check(gscn != null, "Articulated golfer GLB must instantiate: %s" % gp)
		if gscn != null:
			_check(gscn.find_child("PivotTorso", true, false) != null and gscn.find_child("PivotSwingArms", true, false) != null and gscn.find_child("ClubPutt", true, false) != null,
				"Golfer GLB must expose articulated PivotTorso, PivotSwingArms & ClubPutt pivots: %s" % gp)
			gscn.free()

	# Verify 6 unique biome hero clubhouses
	for bid in UltraSurroundingsEnhancerGD.BIOME_CLUBHOUSE_GLB.keys():
		var cp := str(UltraSurroundingsEnhancerGD.BIOME_CLUBHOUSE_GLB[bid])
		var scn := UltraPackManagerGD.load_glb_scene(cp)
		_check(scn != null, "Biome Hero Clubhouse scene must instantiate: %s -> %s" % [bid, cp])
		if scn != null:
			scn.free()
	print("  PASS: All 30 Phase 6 PBR .glb assets verified.")


func _test_building_shader_dusk_and_osm_contracts() -> void:
	print("\n--- TEST 2: building_ultra.gdshader UV2/Parallax/Dusk & OsmMapLoader ---")
	var src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/building_ultra.gdshader")
	_check(src.contains("global uniform float ultra_dusk_factor"), "building_ultra.gdshader must declare global uniform ultra_dusk_factor")
	_check(src.contains("v_mat_uv2") and src.contains("mat_id"), "building_ultra.gdshader must decode explicit UV2 material IDs")
	_check(src.contains("room_uv") and src.contains("lamp_glow"), "building_ultra.gdshader must implement interior-mapping parallax room shader")

	var orig_dusk := UltraLightingGlobalsGD.get_dusk_factor()
	var midday_d := UltraLightingGlobalsGD.compute_dusk_factor_from_sun(Vector3(0.0, -0.85, -0.5).normalized(), 12.5)
	var twilight_d := UltraLightingGlobalsGD.compute_dusk_factor_from_sun(Vector3(0.4, -0.04, -0.9).normalized(), 19.5)
	_check(midday_d < 0.05, "Midday high sun must give near-zero dusk factor (got %.3f)" % midday_d)
	_check(twilight_d > 0.75, "Twilight low sun must give high dusk factor (got %.3f)" % twilight_d)
	UltraLightingGlobalsGD.set_dusk_factor(twilight_d)
	_check(is_equal_approx(UltraLightingGlobalsGD.get_dusk_factor(), twilight_d), "set_dusk_factor must persist")
	UltraLightingGlobalsGD.set_dusk_factor(orig_dusk)

	var osm_src := FileAccess.get_file_as_string("res://Courses/OsmMapLoader.cs")
	_check(osm_src.contains("amenity\"=\"parking") or osm_src.contains("amenity=parking") or osm_src.contains("PrepareParkingLots"),
		"OsmMapLoader.cs must implement amenity=parking ingestion & 3D lot builder")
	_check(osm_src.contains("clubhouse_footprints") and osm_src.contains("parking_polygons"),
		"OsmMapLoader.cs must export clubhouse_footprints and parking_polygons metadata")
	_check(osm_src.contains("MatWindowGlass") and osm_src.contains("MatRoofSlate") and osm_src.contains("minGroundY - 4.5f"),
		"OsmMapLoader.cs must emit explicit UV2 material IDs and -4.5m foundations")
	print("  PASS: Shader UV2/parallax/dusk & OsmMapLoader Phase 6 contracts verified.")


func _build_mock_course_root() -> Node3D:
	var course := Node3D.new()
	course.name = "MockCoursePhase6"
	course.set_meta("course_biome", BiomeClassifierGD.PNW_ALPINE)

	# Terrain Plane 400x400m
	var terr := MeshInstance3D.new()
	terr.name = "UnifiedTerrain"
	var pm := PlaneMesh.new()
	pm.size = Vector2(400.0, 400.0)
	pm.subdivide_width = 24
	pm.subdivide_depth = 24
	terr.mesh = pm
	course.add_child(terr)

	# Legacy clubhouse MeshInstance3D at (-80, 0, -80)
	var club := MeshInstance3D.new()
	club.name = "clubhouse_Mesh_0"
	club.add_to_group("clubhouses")
	club.add_to_group("buildings")
	var bm := BoxMesh.new()
	bm.size = Vector3(28.0, 9.0, 18.0)
	club.mesh = bm
	club.position = Vector3(-80.0, 4.5, -80.0)
	course.add_child(club)

	# Mock Hole 1 metadata (tee near (-50, -50), green near (80, 60))
	var h1_path := PackedVector2Array([Vector2(-50.0, -50.0), Vector2(15.0, 5.0), Vector2(80.0, 60.0)])
	course.set_meta("hole_paths", [h1_path])
	course.set_meta("road_polylines", [PackedVector2Array([Vector2(-150.0, -140.0), Vector2(-40.0, -140.0), Vector2(80.0, -140.0)])])
	course.set_meta("cart_path_polylines", [PackedVector2Array([Vector2(-45.0, -45.0), Vector2(15.0, -5.0), Vector2(75.0, 50.0)])])

	# Mock RegionalDemSkirt annular mesh around course for hilltop silhouettes
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring: Vector2 in [Vector2(280.0, 45.0), Vector2(750.0, 80.0), Vector2(1400.0, 140.0)]:
		var rad := ring.x
		var yv := ring.y
		for seg in range(16):
			var a0 := float(seg) / 16.0 * TAU
			var a1 := float(seg + 1) / 16.0 * TAU
			var p0 := Vector3(cos(a0) * rad, yv, sin(a0) * rad)
			var p1 := Vector3(cos(a1) * rad, yv, sin(a1) * rad)
			var p2 := Vector3(cos(a0) * (rad + 260.0), yv + 12.0, sin(a0) * (rad + 260.0))
			st.set_normal(Vector3.UP); st.add_vertex(p0)
			st.set_normal(Vector3.UP); st.add_vertex(p1)
			st.set_normal(Vector3.UP); st.add_vertex(p2)
	var dem := MeshInstance3D.new()
	dem.name = "RegionalDemSkirt"
	dem.mesh = st.commit()
	course.add_child(dem)

	# Mock Flag pin for embroidered emblem check
	var pin := Node3D.new()
	pin.name = "Hole1Pin"
	pin.position = Vector3(80.0, 0.0, 60.0)
	course.add_child(pin)
	FlagBuilderGD.build_flag_pin(pin, 2.3, Color(0.92, 0.15, 0.15), 0.054, "Ultra")

	return course


func _test_surroundings_enhancer_and_tier_restore() -> void:
	print("\n--- TEST 3: UltraSurroundingsEnhancer (Hero Clubhouse, Parking+Cars, Hilltop) ---")
	var course := _build_mock_course_root()
	root.add_child(course)

	UltraSurroundingsEnhancerGD.apply(course, true)
	var hero := course.get_node_or_null("UltraHeroClubhouses") as Node3D
	var park := course.get_node_or_null("UltraParkingLots") as Node3D
	var hill := course.get_node_or_null("UltraHilltopBuildings") as Node3D
	_check(hero != null and hero.get_child_count() > 0, "Hero Clubhouse container must spawn children on Ultra")
	_check(park != null and int(park.get_meta("lot_count", 0)) >= 1, "Fallback resort parking lot must synthesize on cached course")
	_check(int(park.get_meta("parked_car_count", 0)) >= 2, "Pooled MultiMesh parked cars must populate parking lot")
	_check(hill != null and int(hill.get_meta("synthesized_hilltop_count", 0)) >= 16, "Hilltop silhouette buildings must populate DEM ring")

	var legacy_club := course.get_node_or_null("clubhouse_Mesh_0") as MeshInstance3D
	_check(legacy_club != null and not legacy_club.visible, "Legacy clubhouse mesh must hide cleanly on Ultra")

	# Tier switch Ultra -> High restores legacy clubhouse & hides Ultra nodes
	UltraSurroundingsEnhancerGD.apply(course, false)
	_check(not hero.visible and not park.visible and not hill.visible, "Ultra surroundings nodes must hide cleanly on non-Ultra")
	_check(legacy_club.visible, "Legacy clubhouse mesh must restore cleanly on Ultra -> High switch")

	root.remove_child(course)
	course.free()
	print("  PASS: Hero Clubhouse, parking lot + cars, hilltop buildings & tier restore verified.")


func _test_course_props_signs_and_flag_emblems() -> void:
	print("\n--- TEST 4: UltraCourseProps (Tee Signs, Pooled Props, Flag Emblems) ---")
	var course := _build_mock_course_root()
	root.add_child(course)

	UltraCoursePropsGD.apply(course, true)
	var props := course.get_node_or_null("UltraCourseProps") as Node3D
	_check(props != null and props.visible, "UltraCourseProps must spawn and show on Ultra")

	# Verify runtime sign bitmap texture & flag emblem shader binding
	var flag_mi := course.find_child("Flag", true, false) as MeshInstance3D
	_check(flag_mi != null, "Flag MeshInstance3D must exist in mock course")
	if flag_mi != null and flag_mi.material_override is ShaderMaterial:
		var sm := flag_mi.material_override as ShaderMaterial
		_check(bool(sm.get_shader_parameter("use_emblem")) == true, "Ultra flag shader must enable numbered emblem texture")
		var tex1 = sm.get_shader_parameter("emblem_texture")
		_check(tex1 != null, "Ultra flag shader must bind valid ImageTexture emblem")

		# Switching hole must sync meta + emblem texture cleanly onto Hole 2 / Hole 14
		var h1_pin := flag_mi.get_parent()
		UltraCoursePropsGD.sync_pin_flag_emblem(h1_pin, "2", true)
		_check(str(flag_mi.get_meta("hole_number", "")) == "2", "sync_pin_flag_emblem must update Flag hole_number metadata to '2'")
		var tex2 = sm.get_shader_parameter("emblem_texture")
		_check(tex2 != null and tex2 != tex1, "Hole 2 flag emblem must bind distinct Hole 2 badge texture")
		UltraCoursePropsGD.sync_pin_flag_emblem(h1_pin, "14", true)
		_check(str(flag_mi.get_meta("hole_number", "")) == "14", "sync_pin_flag_emblem must update Flag hole_number metadata to '14'")
		var tex14 = sm.get_shader_parameter("emblem_texture")
		_check(tex14 != null and tex14 != tex2, "Hole 14 flag emblem must bind distinct Hole 14 badge texture")

	var tex := UltraCoursePropsGD._get_or_create_tee_sign_texture("Coeur Resort", "1", 4, 412, [])
	_check(tex != null and tex.get_width() == 256 and tex.get_height() == 192, "Tee sign CanvasTexture/ImageTexture must render")

	# Non-Ultra disables emblems & hides props
	UltraCoursePropsGD.apply(course, false)
	_check(not props.visible, "UltraCourseProps must hide on non-Ultra")
	if flag_mi != null and flag_mi.material_override is ShaderMaterial:
		var sm2 := flag_mi.material_override as ShaderMaterial
		_check(bool(sm2.get_shader_parameter("use_emblem")) == false, "Non-Ultra flag shader must turn off emblem")

	root.remove_child(course)
	course.free()
	print("  PASS: Course storytelling props, signage, and numbered flags verified.")


func _test_ambient_life_and_settings() -> void:
	print("\n--- TEST 5: UltraAmbientLife & Settings Toggles ---")
	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null:
		var rs = gs.range_settings
		_check("ultra_ambient_life_enabled" in rs, "range_settings must expose ultra_ambient_life_enabled")
		_check("range_covered_bay_enabled" in rs, "range_settings must expose range_covered_bay_enabled")
		_check(bool(rs.ultra_ambient_life_enabled.value) == true, "ultra_ambient_life_enabled default must be true")
		_check(bool(rs.range_covered_bay_enabled.value) == false, "range_covered_bay_enabled default must be false (open grass tee deck)")

	var course := _build_mock_course_root()
	root.add_child(course)
	UltraAmbientLifeGD.apply(course, true)
	var amb := course.get_node_or_null("UltraAmbientLife") as UltraAmbientLifeGD
	_check(amb != null and amb.visible, "UltraAmbientLife node must attach when enabled")
	_check(amb._birds.size() >= 4, "Ambient birds must populate overhead")
	_check(amb._road_agents.size() >= 8, "Perimeter road cars must populate multiple cruising vehicles (got %d)" % amb._road_agents.size())
	_check(amb._cart_agents.size() >= 1 and amb._cart_agents.size() <= UltraAmbientLifeGD.MAX_AMBIENT_CARTS,
		"Golf carts must populate active cart paths sparsely (got %d)" % amb._cart_agents.size())
	# Verify cart path stitching joins touching segments and carts drive longer distances before retiring
	var stitched := UltraAmbientLifeGD._chain_cart_path_polylines([
		PackedVector2Array([Vector2(0.0, 0.0), Vector2(120.0, 0.0)]),
		PackedVector2Array([Vector2(124.0, 0.0), Vector2(240.0, 0.0)]),
	])
	_check(stitched.size() == 1 and stitched[0].size() >= 3, "Adjacent cart path polylines must stitch into continuous driving routes")
	if not amb._cart_agents.is_empty():
		var cag0: Dictionary = amb._cart_agents[0]
		var cnode0: Node3D = cag0["node"]
		cag0["t"] = 0.995
		cag0["dir"] = 1.0
		cag0["traveled_m"] = 60.0
		var end_pose := UltraAmbientLifeGD._sample_polyline_pose(cag0["pts"] as PackedVector2Array, 1.0, 1.0)
		var end_p2 := end_pose["pos"] as Vector2
		amb._update_golf_carts(0.6, null, Vector3(end_p2.x + 160.0, 1.5, end_p2.y + 160.0))
		_check(not bool(cag0.get("retired", false)) and cnode0.visible,
			"Golf cart reaching segment end before minimum drive distance must reverse rather than disappear prematurely")
		var pose0 := UltraAmbientLifeGD._sample_polyline_pose(cag0["pts"] as PackedVector2Array, float(cag0["t"]), float(cag0["dir"]))
		var p2_0 := pose0["pos"] as Vector2
		amb._update_golf_carts(0.1, null, Vector3(p2_0.x, 1.5, p2_0.y + 10.0))
		_check(bool(cag0.get("retired", false)) == true and not cnode0.visible,
			"Golf cart entering hide proximity must retire and hide")
		amb._update_golf_carts(1.0, null, Vector3(p2_0.x + 25.0, 1.5, p2_0.y + 25.0))
		_check(not cnode0.visible and bool(cag0.get("retired", false)) == true,
			"Retired golf cart must NOT reappear in the same camera view")

	# Verify per-hole NPC golfer groups across multi-hole courses (tee/fairway/green), closer viewing threshold & enlarged size
	var multi_holes := {}
	for hi in range(1, 10):
		var yz := float(hi) * 160.0
		multi_holes["Hole %02d" % hi] = {
			"Par": 4,
			"Tee Boxes": {"Blue": [-100.0, yz]},
			"Hole Location": [120.0, yz],
			"Hole Path": [[-100.0, yz], [10.0, yz], [120.0, yz]],
		}
	var npc_course := _build_mock_course_root()
	npc_course.set_meta("hole_info_override", multi_holes)
	root.add_child(npc_course)
	UltraAmbientLifeGD.apply(npc_course, true)
	var amb_npc := npc_course.get_node_or_null("UltraAmbientLife") as UltraAmbientLifeGD
	_check(amb_npc != null and amb_npc._npc_groups.size() == 9,
		"NPC golfer groups must spawn on every hole (got %d / 9)" % (amb_npc._npc_groups.size() if amb_npc != null else 0))
	if amb_npc != null and not amb_npc._npc_groups.is_empty():
		var g0: Dictionary = amb_npc._npc_groups[0]
		var gpos: Vector3 = g0["pos"]
		var m0_node: Node3D = (g0["members"][0] as Dictionary).get("node")
		_check(m0_node != null and m0_node.scale.x >= 1.25, "NPC golfers must use enlarged visual scale for course readability")
		amb_npc._update_npc_golfer_groups(0.05, gpos + Vector3(0.0, 2.0, 28.0))
		_check((g0["root"] as Node3D).visible, "NPC golfer group must stay visible up to ~28m when approaching closer")
		amb_npc._update_npc_golfer_groups(0.05, gpos + Vector3(0.0, 2.0, 12.0))
		_check(not (g0["root"] as Node3D).visible, "NPC golfer group inside close proximity must hide cleanly")
		amb_npc._update_npc_golfer_groups(0.05, gpos + Vector3(0.0, 4.0, 180.0))
		_check((g0["root"] as Node3D).visible, "Distant NPC golfer group on non-active hole must render cleanly")
		_check(amb_npc._sfx_shot_3d != null and amb_npc._sfx_shot_3d.max_distance >= 250.0,
			"Ambient golfer 3D audio player must configure distant attenuation")
	root.remove_child(npc_course)
	npc_course.free()
	# Ensure zero StaticBody3D inside ambient life
	var physics_bodies := amb.find_children("*", "CollisionObject3D", true, false)
	_check(physics_bodies.is_empty(), "UltraAmbientLife must be 100% non-blocking (zero StaticBody3D/CollisionObject3D)")

	UltraAmbientLifeGD.apply(course, false)
	_check(not amb.visible, "UltraAmbientLife must hide cleanly when disabled")

	root.remove_child(course)
	course.free()
	print("  PASS: Ambient life & settings toggles verified.")


func _test_practice_unlock_and_flagship_range() -> void:
	print("\n--- TEST 6: Practice Mode Unlock & Flagship 3D Driving Range ---")
	for scn_name in ["DrivingRange", "PuttingPractice", "Chipping", "ClosestToPin", "LoftControl", "ShapePractice", "TrainingArena"]:
		var n := Node3D.new()
		n.name = scn_name
		_check(MobilePerformance.is_ultra_course_scene(n), "Phase 6 must unlock Ultra for '%s'" % scn_name)
		n.free()

	for ui_name in ["MainMenu", "SettingsMenu", "CourseSelector", "MiniGamesMenu"]:
		var u := Control.new()
		u.name = ui_name
		_check(not MobilePerformance.is_ultra_course_scene(u), "2D UI menu '%s' must still return false" % ui_name)
		u.free()

	# Instantiate mock Range root with legacy nodes and test Flagship 3D Range build & bay toggle
	var range_root := Node3D.new()
	range_root.name = "DrivingRange"
	range_root.set_meta("is_driving_range", true)
	for nm in ["DynamicGround", "MountainBackdrop", "DrivingRangeBaySetup", "DrivingRangeMarkings"]:
		var ch := Node3D.new()
		ch.name = nm
		range_root.add_child(ch)
	root.add_child(range_root)

	UltraFlagshipRangeGD.apply(range_root, true)
	var fr := range_root.get_node_or_null("UltraFlagshipRange") as Node3D
	_check(fr != null and fr.visible, "UltraFlagshipRange must mount cleanly on Range")
	_check(not (range_root.get_node("DynamicGround") as Node3D).visible, "Legacy DynamicGround must hide on Ultra Range")
	_check(not (range_root.get_node("DrivingRangeBaySetup") as Node3D).visible, "Legacy boxy bays must hide on Ultra Range")
	_check(not (range_root.get_node("MountainBackdrop") as Node3D).visible, "Legacy 2D MountainBackdrop must hide on Ultra Range")

	# Verify terrain sculpting geometry: flat tee (y==0), flat center fairway, elevated outer staggered 75..275yd greens, NO bunkers or pond
	_check(is_equal_approx(UltraFlagshipRangeGD.eval_range_height(0.0, 0.0), 0.0), "Tee origin height must be strictly 0.0m")
	_check(is_equal_approx(UltraFlagshipRangeGD.eval_range_height(4.0, 5.0), 0.0), "Tee hitting deck must stay dead-flat 0.0m")
	_check(is_equal_approx(UltraFlagshipRangeGD.eval_range_height(150.0, 0.0), 0.0), "Middle range corridor must remain totally flat 0.0m")
	_check(UltraFlagshipRangeGD.eval_range_height(251.46, -30.5) > 1.0, "Outer 275 yd target green pad must be elevated cleanly off-center")
	_check(UltraFlagshipRangeGD.eval_range_height(124.0, 0.0) >= 0.0, "135 yd center area must remain flat without pond basin")
	_check(fr.get_node_or_null("water_range_pond") == null, "Water pond must NOT exist on Driving Range")
	_check(fr.get_node_or_null("bunker_Static_0") == null, "Sandtrap bunkers must NOT exist on Driving Range")
	_check(not range_root.has_meta("ultra_override_water_polygons"), "Range must NOT export water pond override polygons")
	_check(not range_root.has_meta("ultra_override_bunker_polygons"), "Range must NOT export bunker override polygons")
	_check(fr.get_node_or_null("RangeTargetPin_125yd") != null and fr.get_node_or_null("RangeTargetPin_275yd") != null, "Staggered target flagsticks (75..275yd) must spawn")
	var pin_125 := fr.get_node_or_null("RangeTargetPin_125yd")
	var flag_125 := pin_125.find_child("Flag", true, false) as MeshInstance3D if pin_125 != null else null
	_check(flag_125 != null and str(flag_125.get_meta("hole_number", "")) == "125", "Range target flag must carry '125' yardage emblem metadata")
	UltraCoursePropsGD.apply(range_root, false, true)
	if flag_125 != null and flag_125.material_override is ShaderMaterial:
		var sm125 := flag_125.material_override as ShaderMaterial
		_check(bool(sm125.get_shader_parameter("use_emblem")) == true and sm125.get_shader_parameter("emblem_texture") != null,
			"Range target flag must keep visible yardage emblem enabled after UltraCourseProps(enabled=false, preserve_emblems=true)")

	# Verify tee bay mode toggling (Covered Timber Bays <-> Open-Air Grass Tee Deck)
	var cov := fr.get_node_or_null("CoveredBayGroup") as Node3D
	var op := fr.get_node_or_null("OpenAirDeckGroup") as Node3D
	_check(cov != null and op != null, "Both CoveredBayGroup and OpenAirDeckGroup must exist")
	_check(cov.get_node_or_null("RangeTeeConcreteSlab") != null, "Concrete bay slab must live inside CoveredBayGroup so it hides on open deck")
	var div_strips := op.get_node_or_null("RangeOpenDivotStrips") as MeshInstance3D
	_check(div_strips != null and op.get_node_or_null("RangeOpenDivotChunks") != null, "Open tee deck must spawn practiced soil divots and torn turf chunks")
	if div_strips != null:
		_check(div_strips.material_override is ShaderMaterial, "Open tee deck divot scars must use carved POM divot_scar_ultra shader material")
	_check(op.get_node_or_null("OpenTeeMarker_2_L") != null and op.get_node_or_null("OpenTeeMarker_2_R") != null, "Open tee deck must spawn tee markers")
	_check(op.get_node_or_null("OpenTeeDivotBox") != null, "Open tee deck must spawn a single sand divot box cleanly")
	_check(op.get_node_or_null("OpenTeeBench_L") != null and op.get_node_or_null("OpenTeeBench_R") != null, "Open tee deck must include tee-facing spectator benches")
	var dm := fr.get_node_or_null("RangeDistanceMarkings")
	_check(dm != null and fr.get_node_or_null("DistanceBoard_150_L") != null, "Range must display ground distance markings and architectural distance signboards")
	if dm != null:
		_check(dm.get_node_or_null("RangeGroundMarkingsMesh") == null, "Floating RangeGroundMarkingsMesh must be replaced by shader terrain paint to stop Z-flicker")
	var rterr := fr.get_node_or_null("UnifiedTerrain") as MeshInstance3D
	if rterr != null and rterr.material_override is ShaderMaterial:
		var rsm := rterr.material_override as ShaderMaterial
		_check(bool(rsm.get_shader_parameter("has_range_markings")) == true and rsm.get_shader_parameter("range_numbers_tex") != null,
			"Range terrain shader must enable analytical anti-flicker distance lines & mipmapped numbers")
	if rterr != null:
		MobilePerformanceGD.apply_graphics_quality(range_root, "Ultra")
		var rsm_after := rterr.material_override as ShaderMaterial
		_check(rsm_after != null and bool(rsm_after.get_shader_parameter("has_range_markings")) == true and rsm_after.get_shader_parameter("range_numbers_tex") != null and rsm_after.get_shader_parameter("range_numbers_bounds") != null,
			"MobilePerformance.apply_graphics_quality(Ultra) must preserve range_markings uniforms across terrain material rebuild")
	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null:
		gs.range_settings.range_covered_bay_enabled.set_value(false)
		UltraFlagshipRangeGD.sync_bay_mode(range_root)
		_check((not cov.visible) and op.visible, "Open-Air Grass Tee Deck must display when covered bay disabled")
		gs.range_settings.range_covered_bay_enabled.set_value(true)
		UltraFlagshipRangeGD.sync_bay_mode(range_root)
		_check(cov.visible and (not op.visible), "Covered Luxury Timber Bays must display when covered bay enabled")
		gs.range_settings.range_covered_bay_enabled.set_value(false)
		UltraFlagshipRangeGD.sync_bay_mode(range_root)

	# Verify Ultra -> High restore
	UltraFlagshipRangeGD.apply(range_root, false)
	_check(not fr.visible, "UltraFlagshipRange must hide on Ultra -> High switch")
	_check((range_root.get_node("DynamicGround") as Node3D).visible, "Legacy DynamicGround must restore cleanly on High")
	_check((range_root.get_node("DrivingRangeBaySetup") as Node3D).visible, "Legacy bays must restore cleanly on High")

	# Verify UltraPracticeEnhancer Putting Green protection
	var put := Node3D.new()
	put.name = "PuttingPractice"
	var p_rough := MeshInstance3D.new(); p_rough.name = "PuttingRoughMesh"
	var rm := PlaneMesh.new(); rm.size = Vector2(200.0, 200.0); p_rough.mesh = rm; put.add_child(p_rough)
	var p_green := MeshInstance3D.new(); p_green.name = "PuttingGreenMesh"
	var gm := PlaneMesh.new(); gm.size = Vector2(24.0, 24.0); p_green.mesh = gm; put.add_child(p_green)
	root.add_child(put)
	UltraPracticeEnhancerGD.apply(put, true)
	var sdf_a := put.get_meta("ultra_practice_sdf_a") as ImageTexture
	_check(sdf_a != null, "Practice enhancer must synthesize SDF agronomy mask texture")
	if sdf_a != null:
		var img := sdf_a.get_image()
		var center_col := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
		var outer_col := img.get_pixel(8, 8)
		_check(center_col.r > 0.65, "Putting green interior must have positive green SDF (0 blades! got %.2f)" % center_col.r)
		_check(outer_col.r < 0.25, "Outer rough skirt must have negative green SDF (got %.2f)" % outer_col.r)
	root.remove_child(put); put.free()
	root.remove_child(range_root); range_root.free()
	print("  PASS: Practice unlock & Flagship 3D Driving Range verified.")


func _test_broadcast_camera_and_catmull_rom_tracer() -> void:
	print("\n--- TEST 7: Broadcast Cinema Camera DoF Guardrails & Catmull-Rom Shot Tracer ---")
	_check(not BroadcastCameraControllerGD.is_dof_permitted_for_mode(BroadcastCameraControllerGD.CameraMode.MODE_ADDRESS),
		"DoF MUST be 100% OFF at Address")
	_check(not BroadcastCameraControllerGD.is_dof_permitted_for_mode(BroadcastCameraControllerGD.CameraMode.MODE_TRACKING),
		"DoF MUST be 100% OFF during live active ball tracking")
	_check(BroadcastCameraControllerGD.is_dof_permitted_for_mode(BroadcastCameraControllerGD.CameraMode.MODE_FLYOVER),
		"DoF must be permitted during Hole Flyovers")
	_check(BroadcastCameraControllerGD.is_dof_permitted_for_mode(BroadcastCameraControllerGD.CameraMode.MODE_LIE_INSPECT),
		"DoF must be permitted during Ball-Lie Inspection")
	_check(BroadcastCameraControllerGD.is_dof_permitted_for_mode(BroadcastCameraControllerGD.CameraMode.MODE_REPLAY),
		"DoF must be permitted during Replays")

	var attrs := CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	BroadcastCameraControllerGD.apply_optical_dof(attrs, BroadcastCameraControllerGD.CameraMode.MODE_ADDRESS, 120.0, true)
	_check(not attrs.dof_blur_far_enabled, "apply_optical_dof must force dof_blur_far_enabled = false in MODE_ADDRESS")
	BroadcastCameraControllerGD.apply_optical_dof(attrs, BroadcastCameraControllerGD.CameraMode.MODE_FLYOVER, 120.0, true)
	_check(attrs.dof_blur_far_enabled and attrs.dof_blur_far_distance >= 320.0 and attrs.dof_blur_amount <= 0.02,
		"apply_optical_dof must keep MODE_FLYOVER focus far downrange (>= 320m) with <= 0.02 blur so fairways/greens stay clear")

	var fov_near := BroadcastCameraControllerGD.compute_telephoto_fov(60.0, 12.0, 62.0, BroadcastCameraControllerGD.CameraMode.MODE_TRACKING)
	var fov_far := BroadcastCameraControllerGD.compute_telephoto_fov(60.0, 210.0, 50.0, BroadcastCameraControllerGD.CameraMode.MODE_TRACKING)
	_check(fov_far < fov_near - 12.0, "Telephoto follow curve must tighten FOV significantly downrange (%.1f -> %.1f)" % [fov_near, fov_far])

	# Test Catmull-Rom tracer smoothing + landing ring
	var trail := BallTrailScript.new()
	root.add_child(trail)
	var raw_pts := [Vector3(0, 0, 0), Vector3(30, 14, 2), Vector3(80, 22, 5), Vector3(135, 0, 8)]
	var smoothed := BallTrailScript._resample_catmull_rom(raw_pts, 3)
	_check(smoothed.size() > raw_pts.size() * 2, "Catmull-Rom tracer must smoothly subdivide points (got %d)" % smoothed.size())
	trail.start_trail(raw_pts[0])
	for k in range(1, raw_pts.size()):
		trail.update_trail(raw_pts[k])
	trail.finalize_trail()
	var ring := trail.get_node_or_null("ShotTracerLandingRing") as MeshInstance3D
	_check(ring != null and ring.visible, "Shot tracer finalize_trail must show landing ring marker")
	trail.clear_points()
	_check(not ring.visible, "clear_points must hide landing ring marker")
	root.remove_child(trail); trail.free()
	print("  PASS: Broadcast camera DoF guardrail, telephoto zoom & Catmull-Rom tracer verified.")


func _test_water_planar_border_fix() -> void:
	print("\n--- TEST 8: Lake Breeze Water Planar Reflection Border Seam Fix ---")
	var wsrc := FileAccess.get_file_as_string("res://Courses/Environments/shaders/water_ultra.gdshader")
	_check(wsrc.contains("smoothstep(vec2(0.0), vec2(0.14), refl_uv)"), "water_ultra.gdshader must widen border feathering to 0.14")
	_check(wsrc.contains("* (edge.x * edge.y)"), "water_ultra.gdshader must attenuate distortion near viewport border")
	print("  PASS: Water border seam fix verified.")


func _test_ultra_daylight_fog_and_phantom_camera_far() -> void:
	print("\n--- TEST 9: Clear Daylight Fog & PhantomCamera3D Far Plane Sync ---")
	var course := Node3D.new()
	course.name = "SampleCourse"
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = Environment.new()
	course.add_child(we)

	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.far = 1000.0
	course.add_child(cam)

	var pcam := _MockPhantomCam.new()
	pcam.name = "PhantomCamera3D"
	course.add_child(pcam)

	var sun := DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.rotation_degrees = Vector3(-42.0, -30.0, 0.0)
	course.add_child(sun)

	root.add_child(course)
	await process_frame
	HighFidelityLightingGD.apply_ultra(course)

	_check(cam.far >= 28000.0, "Camera3D.far must lift to >= 28000m (got %.1f)" % cam.far)
	_check(pcam.camera_3d_resource.far >= 28000.0, "PhantomCamera3D.camera_3d_resource.far must lift to >= 28000m (got %.1f)" % pcam.camera_3d_resource.far)
	_check(not we.environment.volumetric_fog_enabled, "Clear daylight must disable volumetric_fog_enabled to avoid hazy Hole 2+ horizon")
	_check(we.environment.fog_depth_begin >= 1200.0, "Daylight depth fog must start >= 1200m clear of play (got %.1f)" % we.environment.fog_depth_begin)
	_check(is_equal_approx(we.environment.fog_aerial_perspective, 0.14), "fog_aerial_perspective contract must stay 0.14")

	root.remove_child(course)
	course.free()
	print("  PASS: Daylight fog clearance & PhantomCamera3D far plane sync verified.")
