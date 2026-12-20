extends SceneTree

## Targeted validation for Ultra Graphics Mode:
##   1. Ultra terrain shader (`terrain_splat_ultra.gdshader`), `UltraFidelityGrass`, `UltraWildflowersAndCrests`,
##      `UltraDistantMountains`, and `foliage_ultra.gdshader` activate ONLY on `"Ultra"`.
##   2. Switching `"Ultra"` -> `"High"` / `"Medium"` / `"Low"` cleanly hides Ultra-only nodes,
##      restores non-Ultra terrain & foliage shaders, and caps tree counts per tier (`tier_high_count` vs `tier_ultra_count`).
##   3. Download settings helpers (`is_ultra_fescue_enabled_for_quality`, `is_ultra_mountain_scenery_enabled_for_quality`)
##      default `false` for Low/Medium/High and `true` for Ultra, while honoring per-preset overrides.

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=======================================================")
	print("  RUNNING ULTRA GRAPHICS MODE TARGETED UNIT TESTS      ")
	print("=======================================================")

	var gs = root.get_node_or_null("/root/GlobalSettings")
	if gs == null:
		var gs_script = load("res://Utils/Settings/global_settings.gd")
		gs = gs_script.new()
		gs.name = "GlobalSettings"
		root.add_child(gs)

	await _test_ultra_preset_query_helpers()
	await _test_ultra_course_visual_isolation_and_switching()

	print("\n=======================================================")
	print("ALL ULTRA GRAPHICS MODE TESTS PASSED!")
	print("=======================================================\n")
	quit(0)


func _test_ultra_preset_query_helpers() -> void:
	print("\n--- TEST 1: Per-preset Ultra download flag defaults & overrides ---")
	var dummy := Node3D.new()
	root.add_child(dummy)

	for q in ["Low", "Medium", "High"]:
		assert(not MobilePerformance.is_ultra_fescue_enabled_for_quality(dummy, q),
			"%s must default ultra fescue OFF when no metadata present" % q)
		assert(not MobilePerformance.is_ultra_mountain_scenery_enabled_for_quality(dummy, q),
			"%s must default ultra mountain scenery OFF when no metadata present" % q)

	assert(MobilePerformance.is_ultra_fescue_enabled_for_quality(dummy, "Ultra"),
		"Ultra must default ultra fescue ON")
	assert(MobilePerformance.is_ultra_mountain_scenery_enabled_for_quality(dummy, "Ultra"),
		"Ultra must default ultra mountain scenery ON")

	# Explicit per-preset graphic_settings dictionary overrides
	dummy.set_meta("graphic_settings", {
		"low": {"generate_ultra_fescue_wildflowers": false, "generate_ultra_mountain_scenery": false},
		"medium": {"generate_ultra_fescue_wildflowers": false, "generate_ultra_mountain_scenery": false},
		"high": {"generate_ultra_fescue_wildflowers": false, "generate_ultra_mountain_scenery": false},
		"ultra": {"generate_ultra_fescue_wildflowers": false, "generate_ultra_mountain_scenery": true},
	})
	assert(not MobilePerformance.is_ultra_fescue_enabled_for_quality(dummy, "Ultra"),
		"Ultra must respect user toggling generate_ultra_fescue_wildflowers OFF in download settings")
	assert(MobilePerformance.is_ultra_mountain_scenery_enabled_for_quality(dummy, "Ultra"),
		"Ultra must keep generate_ultra_mountain_scenery ON when enabled in download settings")

	dummy.queue_free()
	await process_frame
	print("  PASS: Per-preset Ultra download flag defaults & overrides verified.")


func _test_ultra_course_visual_isolation_and_switching() -> void:
	print("\n--- TEST 2: Ultra vs High/Medium/Low shader, grass, tree tier & backdrop isolation ---")
	var course := Node3D.new()
	course.name = "TestUltraCourse"

	# 1. UnifiedTerrain with splat shader material
	var terrain := MeshInstance3D.new()
	terrain.name = "UnifiedTerrain"
	var pm := PlaneMesh.new()
	pm.size = Vector2(200.0, 200.0)
	pm.subdivide_width = 16
	pm.subdivide_depth = 16
	var base_mat := ShaderMaterial.new()
	base_mat.shader = load("res://Courses/Environments/shaders/terrain_splat.gdshader") as Shader
	var simg := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	simg.fill(Color(0.0, 0.0, 0.0, 0.0))
	for x in range(12, 20):
		for y in range(4, 28):
			simg.set_pixel(x, y, Color(0.0, 1.0, 0.0, 0.0)) # Fairway stripe down middle
	base_mat.set_shader_parameter("splat_map", ImageTexture.create_from_image(simg))
	pm.surface_set_material(0, base_mat)
	terrain.mesh = pm
	course.add_child(terrain)

	# 2. MultiMeshFoliageContainer with tiered tree chunk (Low=2, Med=4, High=6, Ultra=9)
	var mmc := Node3D.new()
	mmc.name = "MultiMeshFoliageContainer"
	var tree_chunk := MultiMeshInstance3D.new()
	tree_chunk.name = "TreeChunk_Pine_0"
	tree_chunk.set_meta("tier_low_count", 2)
	tree_chunk.set_meta("tier_med_count", 4)
	tree_chunk.set_meta("tier_high_count", 6)
	tree_chunk.set_meta("tier_ultra_count", 9)

	var t_mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(Vector2(0, 0)); st.add_vertex(Vector3(0, 0, 0))
	st.set_uv(Vector2(1, 0)); st.add_vertex(Vector3(1, 0, 0))
	st.set_uv(Vector2(0, 1)); st.add_vertex(Vector3(0, 2, 0))
	var tri_arrays := st.commit_to_arrays()
	t_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tri_arrays) # Surface 0: trunk
	t_mesh.surface_set_name(0, "trunk")
	t_mesh.surface_set_material(0, StandardMaterial3D.new())
	t_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tri_arrays) # Surface 1: leaves
	t_mesh.surface_set_name(1, "leaves")
	var leaf_mat := ShaderMaterial.new()
	leaf_mat.shader = load("res://Courses/Environments/shaders/foliage_realistic.gdshader") as Shader
	t_mesh.surface_set_material(1, leaf_mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = t_mesh
	mm.instance_count = 9
	for i in range(9):
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(float(i) * 5.0 - 20.0, 0.0, 25.0)))
	tree_chunk.multimesh = mm
	mmc.add_child(tree_chunk)
	course.add_child(mmc)

	# 2B. Bunker, Cart Path, Road & Building test nodes
	var hf_bunkers := Node3D.new()
	hf_bunkers.name = "HighFidelityBunkers"
	var bunk_mi := MeshInstance3D.new()
	bunk_mi.name = "RecessedBunker_0"
	bunk_mi.set_meta("boundary_polygon", PackedVector2Array([
		Vector2(-15, -10), Vector2(-5, -10), Vector2(-3, -4), Vector2(-8, 0), Vector2(-16, -2), Vector2(-18, -7)
	]))
	hf_bunkers.add_child(bunk_mi)
	course.add_child(hf_bunkers)

	var cartpath_mi := MeshInstance3D.new()
	cartpath_mi.name = "cartpath_0"
	cartpath_mi.mesh = PlaneMesh.new()
	var orig_cp_mat := ShaderMaterial.new()
	orig_cp_mat.shader = load("res://Courses/Environments/shaders/cart_path.gdshader") as Shader
	cartpath_mi.material_override = orig_cp_mat
	course.add_child(cartpath_mi)

	var road_mi := MeshInstance3D.new()
	road_mi.name = "road_Mesh_0"
	road_mi.add_to_group("roads")
	road_mi.mesh = PlaneMesh.new()
	var orig_road_mat := ShaderMaterial.new()
	orig_road_mat.shader = load("res://Courses/Environments/shaders/road.gdshader") as Shader
	road_mi.material_override = orig_road_mat
	course.add_child(road_mi)

	var bld_mi := MeshInstance3D.new()
	bld_mi.name = "clubhouse_Mesh_0"
	bld_mi.add_to_group("buildings")
	bld_mi.mesh = BoxMesh.new()
	var orig_bld_mat := StandardMaterial3D.new()
	bld_mi.material_override = orig_bld_mat
	course.add_child(bld_mi)

	# 2C. ThickRoughBushes, HorizonSkirt & mock Sky3D for full Ultra round-trip coverage
	var trb_container := Node3D.new()
	trb_container.name = "ThickRoughBushes"
	var trb_mmi := MultiMeshInstance3D.new()
	trb_mmi.name = "ThickRoughBushMesh_0"
	var trb_mm := MultiMesh.new()
	trb_mm.transform_format = MultiMesh.TRANSFORM_3D
	var orig_bush_mesh := ArrayMesh.new()
	orig_bush_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tri_arrays)
	orig_bush_mesh.surface_set_name(0, "leaves")
	orig_bush_mesh.surface_set_material(0, leaf_mat)
	trb_mm.mesh = orig_bush_mesh
	trb_mm.instance_count = 3
	for bi in range(3):
		trb_mm.set_instance_transform(bi, Transform3D(Basis.IDENTITY, Vector3(-30.0 + float(bi) * 3.0, 0.0, 30.0)))
	trb_mmi.multimesh = trb_mm
	trb_container.add_child(trb_mmi)
	course.add_child(trb_container)

	var skirt_mi := MeshInstance3D.new()
	skirt_mi.name = "HorizonSkirt"
	skirt_mi.mesh = PlaneMesh.new()
	var orig_skirt_mat := StandardMaterial3D.new()
	skirt_mi.material_override = orig_skirt_mat
	course.add_child(skirt_mi)

	var water_mi := MeshInstance3D.new()
	water_mi.name = "Water_0"
	var water_plane := PlaneMesh.new()
	water_plane.size = Vector2(20.0, 20.0)
	var orig_water_shader := load("res://Courses/Environments/shaders/water_shader.gdshader") as Shader
	var water_mat := ShaderMaterial.new()
	water_mat.shader = orig_water_shader
	water_plane.surface_set_material(0, water_mat)
	water_mi.mesh = water_plane
	course.add_child(water_mi)

	var sky3d := WorldEnvironment.new()
	sky3d.name = "Sky3D"
	var sky_env := Environment.new()
	sky_env.sky = Sky.new()
	sky3d.environment = sky_env
	var sun_light := DirectionalLight3D.new()
	sun_light.name = "SunLight"
	sky3d.add_child(sun_light)
	var tod_mock := Node.new()
	tod_mock.name = "TimeOfDay"
	tod_mock.set_script(load("res://addons/sky_3d/src/TimeOfDay.gd"))
	sky3d.add_child(tod_mock)
	course.add_child(sky3d)

	# 3. HighFidelityBuilder
	var hfb_script = load("res://HighFidelity/Core/high_fidelity_builder.gd")
	var hfb := Node3D.new()
	hfb.name = "HighFidelityBuilder"
	hfb.set_script(hfb_script)
	course.add_child(hfb)

	var indiv_tree_scene := load("res://addons/shapespark-low-poly-exterior-plants/bodies/tree-02-1-staticbody.tscn") as PackedScene
	assert(indiv_tree_scene != null, "Shapespark tree-02-1-staticbody.tscn must load cleanly")
	var indiv_tree: Node3D = indiv_tree_scene.instantiate() as Node3D
	indiv_tree.name = "RangeTree_0"
	indiv_tree.position = Vector3(25.0, 0.0, -25.0)
	course.add_child(indiv_tree)

	root.add_child(course)
	await process_frame
	await process_frame

	# Establish baseline HIGH mode first so we verify exact round-trip preservation
	MobilePerformance.apply_graphics_quality(course, "High")
	await process_frame
	var baseline_high_tree_mesh: Mesh = tree_chunk.multimesh.mesh
	var baseline_high_bush_mesh: Mesh = trb_mmi.multimesh.mesh
	var indiv_mi := _find_first_mi(indiv_tree)
	assert(indiv_mi != null and indiv_mi.mesh != null, "Individual tree must have a MeshInstance3D")
	var indiv_orig_mesh := indiv_mi.mesh

	# Switch to ULTRA
	MobilePerformance.apply_graphics_quality(course, "Ultra")
	await process_frame
	var ultra_tree_mesh: Mesh = tree_chunk.multimesh.mesh
	assert(ultra_tree_mesh != baseline_high_tree_mesh,
		"Ultra mode must swap tree chunk mesh to UltraTreeMeshLibrary Ultra-tier mesh")
	var high_leaf_verts := (baseline_high_tree_mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var ultra_leaf_verts := (ultra_tree_mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	assert(ultra_leaf_verts > high_leaf_verts,
		"Ultra CosmoTreeGen foliage must have strictly higher density than High (%d vs %d)" % [ultra_leaf_verts, high_leaf_verts])
	assert(indiv_mi.mesh != indiv_orig_mesh,
		"Ultra mode must swap individual Shapespark tree mesh to UltraTreeMeshLibrary mesh")
	var indiv_bark := indiv_mi.mesh.surface_get_material(0) as ShaderMaterial
	assert(indiv_bark != null and indiv_bark.shader.resource_path.ends_with("trunk_ultra.gdshader"),
		"Ultra mode must apply trunk_ultra.gdshader on swapped individual tree")

	var active_tmat := (terrain.material_override if terrain.material_override != null else terrain.mesh.surface_get_material(0)) as ShaderMaterial
	assert(active_tmat != null and active_tmat.shader.resource_path.ends_with("terrain_splat_ultra.gdshader"),
		"Ultra mode must apply terrain_splat_ultra.gdshader")
	assert(bool(active_tmat.get_shader_parameter("has_ultra_rough_map")) == true,
		"Ultra mode must bind has_ultra_rough_map = true")
	assert(tree_chunk.multimesh.visible_instance_count == -1 or tree_chunk.multimesh.visible_instance_count == 9,
		"Ultra mode must expose all tier_ultra_count (9 / -1) trees")
	var active_bark := tree_chunk.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	assert(active_bark != null and active_bark.shader.resource_path.ends_with("trunk_ultra.gdshader"),
		"Ultra mode must upgrade tree trunks via UltraTreeMeshLibrary to trunk_ultra.gdshader")
	var active_lmat := tree_chunk.multimesh.mesh.surface_get_material(1) as ShaderMaterial
	assert(active_lmat != null and active_lmat.shader.resource_path.ends_with("foliage_ultra.gdshader"),
		"Ultra mode must upgrade tree canopy to foliage_ultra.gdshader")
	assert(bool(active_lmat.get_shader_parameter("use_normal_texture")) == true,
		"Ultra CosmoTreeGen foliage must enable normal map texture")
	assert(bool(active_lmat.get_shader_parameter("use_roughness_texture")) == true,
		"Ultra CosmoTreeGen foliage must enable roughness map texture")
	var ultra_ftex := active_lmat.get_shader_parameter("texture_albedo") as Texture2D
	assert(ultra_ftex != null and ultra_ftex.resource_path.contains("Courses/Environments/ultra/"),
		"Ultra tree foliage must use Ultra-exclusive texture under Courses/Environments/ultra/")

	var ultra_bunkers := course.get_node_or_null("UltraBunkers") as Node3D
	assert(ultra_bunkers != null and ultra_bunkers.visible and not hf_bunkers.visible,
		"Ultra mode must activate UltraBunkers and hide HighFidelityBunkers")
	var ub0 := ultra_bunkers.get_node_or_null("UltraBunker_0") as MeshInstance3D
	assert(ub0 != null and ub0.mesh is ArrayMesh, "UltraBunkers must build UltraBunker_0 ArrayMesh")
	var ub0_arr := (ub0.mesh as ArrayMesh).surface_get_arrays(0)
	assert(ub0_arr.size() > Mesh.ARRAY_INDEX and ub0_arr[Mesh.ARRAY_INDEX] != null and (ub0_arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0,
		"UltraBunker_0 must be indexed before generate_normals so edges have smooth interpolated normals")
	assert(water_mat.shader != null and water_mat.shader.resource_path.ends_with("water_ultra.gdshader"),
		"Ultra mode must upgrade water meshes to water_ultra.gdshader")
	assert(skirt_mi.material_override is ShaderMaterial and (skirt_mi.material_override as ShaderMaterial).shader.resource_path.ends_with("horizon_skirt_ultra.gdshader"),
		"Ultra mode must apply horizon_skirt_ultra.gdshader to HorizonSkirt")
	assert(cartpath_mi.material_override is ShaderMaterial and (cartpath_mi.material_override as ShaderMaterial).shader.resource_path.ends_with("cart_path_ultra.gdshader"),
		"Ultra mode must apply cart_path_ultra.gdshader to cart paths")
	assert(road_mi.material_override is ShaderMaterial and (road_mi.material_override as ShaderMaterial).shader.resource_path.ends_with("road_ultra.gdshader"),
		"Ultra mode must apply road_ultra.gdshader to roads")
	assert(bld_mi.material_override is ShaderMaterial and (bld_mi.material_override as ShaderMaterial).shader.resource_path.ends_with("building_ultra.gdshader"),
		"Ultra mode must apply building_ultra.gdshader to buildings")

	var mtn_node := course.get_node_or_null("UltraDistantMountains") as Node3D
	assert(mtn_node != null and mtn_node.visible,
		"Ultra mode must create and show UltraDistantMountains")
	assert(mtn_node.get_node_or_null("PerimeterForestRing_0") != null,
		"Ultra mode must populate PerimeterForestRing_0 inside UltraDistantMountains")
	var rock_node := course.get_node_or_null("UltraRockOutcrops") as Node3D
	assert(rock_node != null and rock_node.visible,
		"Ultra mode must create and show UltraRockOutcrops")
	assert(trb_mmi.multimesh.mesh != orig_bush_mesh,
		"Ultra mode must upgrade ThickRoughBushMesh_0 via UltraTreeMeshLibrary")
	assert(skirt_mi.material_override != orig_skirt_mat,
		"Ultra mode must apply forested Ultra material to HorizonSkirt")
	assert(is_equal_approx(float(tod_mock.get("latitude")), 48.5) and int(tod_mock.get("month")) == 10,
		"Ultra mode must calibrate TimeOfDay latitude/month for lower afternoon sun angle")
	assert(is_equal_approx(float(tod_mock.get("total_hours")), 13.25),
		"Ultra mode must preserve TimeOfDay total_hours = 13.25")
	var wf_node := course.get_node_or_null("UltraWildflowersAndCrests") as Node3D
	assert(wf_node != null and wf_node.visible,
		"Ultra mode must create and show UltraWildflowersAndCrests")
	assert(hfb.get("grass_node") != null and hfb.get("grass_node").name == "UltraFidelityGrass",
		"Ultra mode must instantiate UltraFidelityGrass")
	assert(sky_env.ssil_enabled == true,
		"Ultra mode must enable SSIL for natural green bounce light under canopies")
	assert(sky_env.adjustment_saturation >= 0.96 and sky_env.adjustment_saturation <= 1.06,
		"Ultra mode must keep natural balanced saturation (0.96..1.06) for photographic turf greens")
	var haze_sh := load("res://Courses/Environments/shaders/backdrop_aerial_haze.gdshader") as Shader
	assert(haze_sh != null, "backdrop_aerial_haze.gdshader must load cleanly")
	var foliage_code := FileAccess.get_file_as_string("res://Courses/Environments/shaders/foliage_ultra.gdshader")
	assert(foliage_code.contains("ALPHA_ANTIALIASING_EDGE"),
		"foliage_ultra.gdshader must enable alpha-to-coverage edge antialiasing")

	# Switch DOWN to HIGH — verify zero Ultra leakage into High!
	MobilePerformance.apply_graphics_quality(course, "High")
	await process_frame

	var high_tmat := (terrain.material_override if terrain.material_override != null else terrain.mesh.surface_get_material(0)) as ShaderMaterial
	assert(high_tmat != null and high_tmat.shader.resource_path.ends_with("terrain_splat_realistic.gdshader"),
		"High mode must restore terrain_splat_realistic.gdshader (untouched by Ultra)")
	assert(tree_chunk.multimesh.visible_instance_count == 6,
		"High mode must cap trees to tier_high_count (6)")
	assert(tree_chunk.multimesh.mesh == baseline_high_tree_mesh,
		"High mode must restore exact baseline standard tree mesh")
	assert(indiv_mi.mesh == indiv_orig_mesh,
		"High mode must restore exact original individual Shapespark tree mesh")
	assert(trb_mmi.multimesh.mesh == baseline_high_bush_mesh,
		"High mode must restore exact baseline ThickRoughBushMesh_0 mesh")
	assert(skirt_mi.material_override == orig_skirt_mat,
		"High mode must restore original HorizonSkirt material_override")
	assert(water_mat.shader == orig_water_shader,
		"High mode must restore original water_shader.gdshader on water meshes")
	var high_lmat := tree_chunk.multimesh.mesh.surface_get_material(1) as ShaderMaterial
	assert(high_lmat != null and high_lmat.shader.resource_path.ends_with("foliage_realistic.gdshader"),
		"High mode must restore original foliage_realistic.gdshader material")
	var high_ftex := high_lmat.get_shader_parameter("texture_albedo") as Texture2D
	assert(high_ftex == null or not high_ftex.resource_path.contains("Courses/Environments/ultra/"),
		"High mode tree foliage must never leak Ultra-exclusive textures")
	assert(not ultra_bunkers.visible and hf_bunkers.visible,
		"High mode must hide UltraBunkers and restore HighFidelityBunkers")
	assert(cartpath_mi.material_override == orig_cp_mat,
		"High mode must restore original cart path material")
	assert(road_mi.material_override == orig_road_mat,
		"High mode must restore original road material")
	assert(bld_mi.material_override == orig_bld_mat,
		"High mode must restore original building material")
	assert(not mtn_node.visible, "High mode must hide UltraDistantMountains")
	assert(not rock_node.visible, "High mode must hide UltraRockOutcrops")
	assert(not wf_node.visible, "High mode must hide UltraWildflowersAndCrests")
	assert(hfb.get("grass_node") != null and hfb.get("grass_node").name == "HighFidelityGrass",
		"High mode must use HighFidelityGrass, not UltraFidelityGrass")
	assert(sky_env.ssil_enabled == false,
		"High mode must disable SSIL when stepping down from Ultra")

	# Switch DOWN to MEDIUM & LOW
	MobilePerformance.apply_graphics_quality(course, "Medium")
	await process_frame
	var med_tmat := (terrain.material_override if terrain.material_override != null else terrain.mesh.surface_get_material(0)) as ShaderMaterial
	assert(med_tmat != null and med_tmat.shader.resource_path.ends_with("terrain_splat.gdshader"),
		"Medium mode must use standard terrain_splat.gdshader")
	assert(tree_chunk.multimesh.visible_instance_count == 4,
		"Medium mode must cap trees to tier_med_count (4)")
	assert(not mtn_node.visible and not wf_node.visible and not rock_node.visible,
		"Medium mode must keep all Ultra nodes hidden")

	MobilePerformance.apply_graphics_quality(course, "Low")
	await process_frame
	assert(tree_chunk.multimesh.visible_instance_count == 2,
		"Low mode must cap trees to tier_low_count (2)")
	assert(not mtn_node.visible and not wf_node.visible and not rock_node.visible,
		"Low mode must keep all Ultra nodes hidden")
	assert(course.get_node_or_null("HighFidelityBuilder") == null,
		"Low mode must completely remove HighFidelityBuilder and UltraFidelityGrass")

	# Verify wrapper-root (CourseManager -> course) switching cleanly removes Ultra grass on Low/Med/High
	var wrapper := Node3D.new()
	wrapper.name = "MockCourseManager"
	root.remove_child(course)
	wrapper.add_child(course)
	root.add_child(wrapper)
	await process_frame
	MobilePerformance.apply_graphics_quality(course, "Ultra")
	await process_frame
	assert(course.get_node_or_null("HighFidelityBuilder") != null,
		"Ultra mode on nested course must attach HighFidelityBuilder to course")
	# Verify cart path mesh triangle exclusion works even without cart_path_polylines metadata
	var uce_script = load("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
	var excl: Dictionary = uce_script.build_path_exclusion_index(course, 0.95, 1.25)
	assert(uce_script.is_point_on_path_or_road(1.0, 2.5, excl) == true,
		"Points on cartpath_0 mesh must be excluded from 3D rough grass spawning")
	assert(uce_script.is_point_on_path_or_road(45.0, 45.0, excl) == false,
		"Points far from cartpath_0 must remain eligible for 3D rough grass")
	# Now switch via wrapper (simulating CoursePlay in-game graphics button toggling via CourseManager)
	MobilePerformance.apply_graphics_quality(wrapper, "High")
	await process_frame
	assert(wrapper.get_node_or_null("HighFidelityBuilder") == null,
		"Switching via wrapper must NOT create duplicate HighFidelityBuilder on wrapper")
	var hfb_nested := course.get_node_or_null("HighFidelityBuilder")
	assert(hfb_nested != null and hfb_nested.get("grass_node") != null and hfb_nested.get("grass_node").name == "HighFidelityGrass",
		"Switching via wrapper to High must replace UltraFidelityGrass with HighFidelityGrass on course")
	MobilePerformance.apply_graphics_quality(wrapper, "Medium")
	await process_frame
	assert(course.get_node_or_null("HighFidelityBuilder") == null,
		"Switching via wrapper to Medium must completely remove nested HighFidelityBuilder / long grass")
	assert(not trb_container.visible,
		"Switching via wrapper to Medium must hide nested ThickRoughBushes")

	wrapper.queue_free()
	await process_frame
	print("  PASS: Ultra vs High/Medium/Low isolation, CosmoTreeGen density scaling, cart-path exclusion, and nested wrapper switching verified.")


func _find_first_mi(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child in node.get_children():
		var found := _find_first_mi(child)
		if found != null:
			return found
	return null
