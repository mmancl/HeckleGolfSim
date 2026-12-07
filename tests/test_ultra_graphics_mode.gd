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

	# 3. HighFidelityBuilder
	var hfb_script = load("res://HighFidelity/Core/high_fidelity_builder.gd")
	var hfb := Node3D.new()
	hfb.name = "HighFidelityBuilder"
	hfb.set_script(hfb_script)
	course.add_child(hfb)

	root.add_child(course)
	await process_frame
	await process_frame

	# Establish baseline HIGH mode first so we verify exact round-trip preservation
	MobilePerformance.apply_graphics_quality(course, "High")
	await process_frame
	var baseline_high_tree_mesh: Mesh = tree_chunk.multimesh.mesh

	# Switch to ULTRA
	MobilePerformance.apply_graphics_quality(course, "Ultra")
	await process_frame
	var ultra_tree_mesh: Mesh = tree_chunk.multimesh.mesh
	assert(ultra_tree_mesh != baseline_high_tree_mesh,
		"Ultra mode must swap tree chunk mesh to UltraTreeMeshLibrary mesh")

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

	var ultra_bunkers := course.get_node_or_null("UltraBunkers") as Node3D
	assert(ultra_bunkers != null and ultra_bunkers.visible and not hf_bunkers.visible,
		"Ultra mode must activate UltraBunkers and hide HighFidelityBunkers")
	assert(cartpath_mi.material_override is ShaderMaterial and (cartpath_mi.material_override as ShaderMaterial).shader.resource_path.ends_with("cart_path_ultra.gdshader"),
		"Ultra mode must apply cart_path_ultra.gdshader to cart paths")
	assert(road_mi.material_override is ShaderMaterial and (road_mi.material_override as ShaderMaterial).shader.resource_path.ends_with("road_ultra.gdshader"),
		"Ultra mode must apply road_ultra.gdshader to roads")
	assert(bld_mi.material_override is ShaderMaterial and (bld_mi.material_override as ShaderMaterial).shader.resource_path.ends_with("building_ultra.gdshader"),
		"Ultra mode must apply building_ultra.gdshader to buildings")

	var mtn_node := course.get_node_or_null("UltraDistantMountains") as Node3D
	assert(mtn_node != null and mtn_node.visible,
		"Ultra mode must create and show UltraDistantMountains")
	var wf_node := course.get_node_or_null("UltraWildflowersAndCrests") as Node3D
	assert(wf_node != null and wf_node.visible,
		"Ultra mode must create and show UltraWildflowersAndCrests")
	assert(hfb.get("grass_node") != null and hfb.get("grass_node").name == "UltraFidelityGrass",
		"Ultra mode must instantiate UltraFidelityGrass")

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
	var high_lmat := tree_chunk.multimesh.mesh.surface_get_material(1) as ShaderMaterial
	assert(high_lmat != null and high_lmat.shader.resource_path.ends_with("foliage_realistic.gdshader"),
		"High mode must restore original foliage_realistic.gdshader material")
	assert(not ultra_bunkers.visible and hf_bunkers.visible,
		"High mode must hide UltraBunkers and restore HighFidelityBunkers")
	assert(cartpath_mi.material_override == orig_cp_mat,
		"High mode must restore original cart path material")
	assert(road_mi.material_override == orig_road_mat,
		"High mode must restore original road material")
	assert(bld_mi.material_override == orig_bld_mat,
		"High mode must restore original building material")
	assert(not mtn_node.visible, "High mode must hide UltraDistantMountains")
	assert(not wf_node.visible, "High mode must hide UltraWildflowersAndCrests")
	assert(hfb.get("grass_node") != null and hfb.get("grass_node").name == "HighFidelityGrass",
		"High mode must use HighFidelityGrass, not UltraFidelityGrass")

	# Switch DOWN to MEDIUM & LOW
	MobilePerformance.apply_graphics_quality(course, "Medium")
	await process_frame
	var med_tmat := (terrain.material_override if terrain.material_override != null else terrain.mesh.surface_get_material(0)) as ShaderMaterial
	assert(med_tmat != null and med_tmat.shader.resource_path.ends_with("terrain_splat.gdshader"),
		"Medium mode must use standard terrain_splat.gdshader")
	assert(tree_chunk.multimesh.visible_instance_count == 4,
		"Medium mode must cap trees to tier_med_count (4)")
	assert(not mtn_node.visible and not wf_node.visible,
		"Medium mode must keep all Ultra nodes hidden")

	MobilePerformance.apply_graphics_quality(course, "Low")
	await process_frame
	assert(tree_chunk.multimesh.visible_instance_count == 2,
		"Low mode must cap trees to tier_low_count (2)")
	assert(not mtn_node.visible and not wf_node.visible,
		"Low mode must keep all Ultra nodes hidden")

	course.queue_free()
	await process_frame
	print("  PASS: Ultra vs High/Medium/Low isolation and clean tier switching verified.")
