extends SceneTree

## Targeted validation for Agent 3B:
##   1. ensure_ultra_shoreline_map(): builds R8 proximity map around water polygons, binds to terrain_splat_ultra without mutating splat_map
##   2. ensure_ultra_forest_understory(): builds UltraForestUnderstory using foliage_ultra.gdshader, strictly excluding fairways/greens/tees/bunkers/water/paths
##   3. ensure_ultra_bunker_lip_grass(): builds UltraBunkerLipGrass overhanging bunker rim tufts using grass_blades_ultra.gdshader
##   4. ensure_ultra_bank_flora(): builds UltraBankFlora on pond margins & steep rough banks, strictly excluding playable surfaces & paths
##   5. apply_ultra_water_and_reeds(): switches reeds to reeds_ultra.gdshader, syncs sky_zenith_color & sky_horizon_color on water_ultra.gdshader, and restores cleanly
##   6. MobilePerformance._get_ultra_tree_material(), _get_ultra_cart_path_material(path_style), _hide_ultra_only_nodes()
##   7. HighFidelityBuilder & HighFidelityLighting gating behind is_ultra and is_ultra_course_scene, sun_direction sync, and clean Ultra -> High / Medium / teardown

const UltraCourseEnhancerScript = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const HighFidelityLightingScript = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING AGENT 3B ULTRA COURSE ENHANCER TESTS         ")
	print("=======================================================")

	var gs = root.get_node_or_null("/root/GlobalSettings")
	if gs == null:
		var gs_script = load("res://Utils/Settings/global_settings.gd")
		gs = gs_script.new()
		gs.name = "GlobalSettings"
		root.add_child(gs)

	await _test_course_enhancers_and_switching()
	await _test_non_course_scene_gating()
	await _test_materials_and_path_style()

	if _failures.is_empty():
		print("\nALL AGENT 3B ULTRA COURSE ENHANCER TESTS PASSED!")
		quit(0)
	else:
		print("\nAGENT 3B TESTS FAILED (%d failures):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)


func _build_mock_course_scene() -> Dictionary:
	var course := Node3D.new()
	course.name = "Agent3BMockCourse"

	# Terrain with gentle steep bank hill on west side (x around -55)
	var terrain := MeshInstance3D.new()
	terrain.name = "UnifiedTerrain"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid_n := 40
	var half := 100.0
	var step := (half * 2.0) / float(grid_n)
	for gz in range(grid_n):
		for gx in range(grid_n):
			var pts := [
				Vector2(-half + float(gx) * step, -half + float(gz) * step),
				Vector2(-half + float(gx + 1) * step, -half + float(gz) * step),
				Vector2(-half + float(gx + 1) * step, -half + float(gz + 1) * step),
				Vector2(-half + float(gx) * step, -half + float(gz + 1) * step),
			]
			var v3s: Array[Vector3] = []
			var uvs: Array[Vector2] = []
			for p in pts:
				var h := 0.0
				# Steep rough bank ridge at x in [-68, -46]
				if p.x > -72.0 and p.x < -42.0:
					h = 4.2 * maxf(0.0, 1.0 - absf(p.x + 57.0) / 14.0)
				v3s.append(Vector3(p.x, h, p.y))
				uvs.append(Vector2((p.x + half) / (half * 2.0), (p.y + half) / (half * 2.0)))
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_uv(uvs[idx])
				st.set_normal(Vector3.UP)
				st.add_vertex(v3s[idx])
	st.index()
	st.generate_normals()
	var t_mesh := st.commit()
	var base_mat := ShaderMaterial.new()
	base_mat.shader = load("res://Courses/Environments/shaders/terrain_splat.gdshader") as Shader
	var simg := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	simg.fill(Color(0.0, 0.0, 0.0, 0.0))
	# Fairway strip x in [-16, 16], z in [-75, 75]
	for px in range(27, 37):
		for py in range(8, 56):
			simg.set_pixel(px, py, Color(0.0, 1.0, 0.0, 0.0))
	var splat_tex := ImageTexture.create_from_image(simg)
	base_mat.set_shader_parameter("splat_map", splat_tex)
	t_mesh.surface_set_material(0, base_mat)
	terrain.mesh = t_mesh
	course.add_child(terrain)

	# Water pond StaticBody3D + Water MeshInstance3D at (45, 0, 10)
	var water_poly := PackedVector2Array([
		Vector2(35.0, 0.0), Vector2(58.0, 0.0), Vector2(58.0, 22.0), Vector2(35.0, 22.0)
	])
	var water_sb := StaticBody3D.new()
	water_sb.name = "Water_Pond_Static"
	water_sb.set_meta("is_water", true)
	water_sb.set_meta("water_points", water_poly)
	var water_cp := CollisionPolygon3D.new()
	water_cp.polygon = water_poly
	water_sb.add_child(water_cp)
	course.add_child(water_sb)

	var water_mi := MeshInstance3D.new()
	water_mi.name = "Water_Pond"
	water_mi.set_meta("is_water", true)
	var water_plane := PlaneMesh.new()
	water_plane.size = Vector2(23.0, 22.0)
	var orig_water_shader := load("res://Courses/Environments/shaders/water_shader.gdshader") as Shader
	var wmat := ShaderMaterial.new()
	wmat.shader = orig_water_shader
	water_plane.surface_set_material(0, wmat)
	water_mi.mesh = water_plane
	water_mi.position = Vector3(46.5, -0.05, 11.0)
	course.add_child(water_mi)

	# ShorelineReedsMultiMesh
	var reeds := MultiMeshInstance3D.new()
	reeds.name = "ShorelineReedsMultiMesh"
	var r_mm := MultiMesh.new()
	r_mm.transform_format = MultiMesh.TRANSFORM_3D
	r_mm.mesh = BoxMesh.new()
	r_mm.instance_count = 1
	r_mm.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(35.0, 0.0, 10.0)))
	reeds.multimesh = r_mm
	var orig_reed_mat := ShaderMaterial.new()
	orig_reed_mat.shader = load("res://Courses/Environments/shaders/grass_blades_high.gdshader") as Shader
	reeds.material_override = orig_reed_mat
	course.add_child(reeds)

	# Bunker at (-26, -20)
	var hf_bunkers := Node3D.new()
	hf_bunkers.name = "HighFidelityBunkers"
	var bunk_mi := MeshInstance3D.new()
	bunk_mi.name = "RecessedBunker_0"
	bunk_mi.set_meta("boundary_polygon", PackedVector2Array([
		Vector2(-32, -26), Vector2(-22, -26), Vector2(-20, -19), Vector2(-25, -14), Vector2(-33, -16), Vector2(-34, -22)
	]))
	hf_bunkers.add_child(bunk_mi)
	course.add_child(hf_bunkers)

	# Cart path along x = 22
	course.set_meta("cart_path_polylines", [
		PackedVector2Array([Vector2(22.0, -80.0), Vector2(22.0, 80.0)])
	])

	# MultiMeshFoliageContainer with trees in rough (x = -75, z = 30) and near fairway edge
	var mmc := Node3D.new()
	mmc.name = "MultiMeshFoliageContainer"
	var tc := MultiMeshInstance3D.new()
	tc.name = "TreeChunk_Pine_0"
	tc.set_meta("tier_low_count", 1)
	tc.set_meta("tier_med_count", 2)
	tc.set_meta("tier_high_count", 3)
	tc.set_meta("tier_ultra_count", 4)
	var tm := ArrayMesh.new()
	var tst := SurfaceTool.new()
	tst.begin(Mesh.PRIMITIVE_TRIANGLES)
	tst.set_uv(Vector2(0, 0)); tst.add_vertex(Vector3(0, 0, 0))
	tst.set_uv(Vector2(1, 0)); tst.add_vertex(Vector3(1, 0, 0))
	tst.set_uv(Vector2(0, 1)); tst.add_vertex(Vector3(0, 4, 0))
	var t_arr := tst.commit_to_arrays()
	tm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, t_arr)
	tm.surface_set_name(0, "trunk")
	tm.surface_set_material(0, StandardMaterial3D.new())
	tm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, t_arr)
	tm.surface_set_name(1, "leaves")
	var leaf_mat := ShaderMaterial.new()
	leaf_mat.shader = load("res://Courses/Environments/shaders/foliage_realistic.gdshader") as Shader
	tm.surface_set_material(1, leaf_mat)
	var tmm := MultiMesh.new()
	tmm.transform_format = MultiMesh.TRANSFORM_3D
	tmm.use_custom_data = true
	tmm.mesh = tm
	tmm.instance_count = 4
	tmm.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3(-75.0, 0.0, 30.0)))
	tmm.set_instance_transform(1, Transform3D(Basis.IDENTITY, Vector3(-68.0, 0.0, 42.0)))
	tmm.set_instance_transform(2, Transform3D(Basis.IDENTITY, Vector3(68.0, 0.0, -35.0)))
	tmm.set_instance_transform(3, Transform3D(Basis.IDENTITY, Vector3(74.0, 0.0, -25.0)))
	tc.multimesh = tmm
	mmc.add_child(tc)
	course.add_child(mmc)

	# Sky3D + angled SunLight
	var sky3d := WorldEnvironment.new()
	sky3d.name = "Sky3D"
	var env := Environment.new()
	env.sky = Sky.new()
	sky3d.environment = env
	var sun := DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.rotation_degrees = Vector3(-35.0, 42.0, 0.0)
	sky3d.add_child(sun)
	course.add_child(sky3d)

	return {
		"course": course,
		"terrain": terrain,
		"splat_img": simg,
		"reeds": reeds,
		"orig_reed_mat": orig_reed_mat,
		"water_mat": wmat,
		"orig_water_shader": orig_water_shader,
		"sun": sun,
	}


func _test_course_enhancers_and_switching() -> void:
	print("\n--- TEST 1: Shoreline map, Understory, Bunker Lip Grass, Bank Flora, Reeds/Water & Ultra->High switching ---")
	var data := _build_mock_course_scene()
	var course: Node3D = data["course"]
	var terrain: MeshInstance3D = data["terrain"]
	var simg_before: Image = (data["splat_img"] as Image).duplicate()
	var reeds: MultiMeshInstance3D = data["reeds"]
	var orig_reed_mat: ShaderMaterial = data["orig_reed_mat"]
	var water_mat: ShaderMaterial = data["water_mat"]
	var orig_water_shader: Shader = data["orig_water_shader"]
	var sun: DirectionalLight3D = data["sun"]

	root.add_child(course)
	await process_frame

	MobilePerformance.apply_graphics_quality(course, "Ultra")
	await process_frame

	# 1. Shoreline proximity map & terrain binding without mutating splat_map
	_check(terrain.has_meta("ultra_shoreline_map"), "Terrain must have ultra_shoreline_map metadata in Ultra")
	var shore_tex := terrain.get_meta("ultra_shoreline_map") as Texture2D
	_check(shore_tex != null, "ultra_shoreline_map must be a valid Texture2D")
	var tmat := terrain.material_override as ShaderMaterial
	_check(tmat != null and tmat.shader.resource_path.ends_with("terrain_splat_ultra.gdshader"),
		"Ultra terrain must use terrain_splat_ultra.gdshader")
	if tmat != null:
		_check(bool(tmat.get_shader_parameter("has_ultra_shoreline_map")) == true,
			"has_ultra_shoreline_map must be true when water is present")
		_check(tmat.get_shader_parameter("ultra_shoreline_map") == shore_tex,
			"terrain shader must bind ultra_shoreline_map texture")
		var bound_splat := (tmat.get_shader_parameter("splat_map") as Texture2D).get_image()
		_check(bound_splat.get_data() == simg_before.get_data(), "splat_map must remain completely unmodified")

	var shore_img := terrain.get_meta("ultra_shoreline_image") as Image
	_check(shore_img != null and shore_img.get_format() == Image.FORMAT_R8,
		"ultra_shoreline_image must be R8")
	if shore_img != null:
		var sw := shore_img.get_width() - 1
		var sh := shore_img.get_height() - 1
		# Water center (46.5, 11.0) in [-100..100] -> UV (0.7325, 0.555)
		var px_in := shore_img.get_pixel(int(0.7325 * sw), int(0.555 * sh)).r
		# ~2m outside pond west edge (33.0, 11.0) -> UV (0.665, 0.555)
		var px_edge := shore_img.get_pixel(int(0.665 * sw), int(0.555 * sh)).r
		# Far from pond (-80, -80) -> UV (0.1, 0.1)
		var px_far := shore_img.get_pixel(int(0.1 * sw), int(0.1 * sh)).r
		_check(px_in >= 0.95, "Inside water must have shoreline value ~1.0 (got %.3f)" % px_in)
		_check(px_edge > 0.05 and px_edge < 0.85, "2m outside water edge must have soft shoreline falloff (got %.3f)" % px_edge)
		_check(px_far < 0.01, "Far from water must have shoreline value 0.0 (got %.3f)" % px_far)

	# 2. UltraForestUnderstory
	var understory := course.get_node_or_null("UltraForestUnderstory") as Node3D
	_check(understory != null and understory.visible, "UltraForestUnderstory must be created and visible in Ultra")
	if understory != null:
		var total_u := 0
		for ch in understory.get_children():
			if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).multimesh != null:
				var mm := (ch as MultiMeshInstance3D).multimesh
				total_u += mm.instance_count
				var sm := mm.mesh.surface_get_material(0) as ShaderMaterial
				if sm == null and mm.mesh.get_surface_count() > 1:
					sm = mm.mesh.surface_get_material(1) as ShaderMaterial
				_check(sm != null and sm.shader.resource_path.ends_with("foliage_ultra.gdshader"),
					"UltraForestUnderstory must use foliage_ultra.gdshader")
				if DisplayServer.get_name() != "headless":
					for i in range(mm.instance_count):
						var pos := mm.get_instance_transform(i).origin
						# Fairway is x in [-16, 16], z in [-75, 75]
						var on_fw := (pos.x > -15.0 and pos.x < 15.0 and pos.z > -74.0 and pos.z < 74.0)
						_check(not on_fw, "Understory must exclude fairway (found at %.2f, %.2f)" % [pos.x, pos.z])
						# Water is x in [35, 58], z in [0, 22]
						var on_wat := (pos.x > 35.5 and pos.x < 57.5 and pos.z > 0.5 and pos.z < 21.5)
						_check(not on_wat, "Understory must exclude water (found at %.2f, %.2f)" % [pos.x, pos.z])
						# Cart path is x = 22 +- 2.4
						var on_cp := (absf(pos.x - 22.0) < 2.2 and pos.z > -79.0 and pos.z < 79.0)
						_check(not on_cp, "Understory must exclude cart path (found at %.2f, %.2f)" % [pos.x, pos.z])
		_check(total_u > 0, "UltraForestUnderstory must spawn understory shrubs/saplings around trees/perimeter")
		# Direct exclusion check works in headless mode too
		var splat_d := UltraCourseEnhancerScript._get_splat_data(terrain)
		var simg_chk: Image = splat_d["img"] as Image
		var p_excl := UltraCourseEnhancerScript.build_path_exclusion_index(course, 1.05, 1.35)
		var poly_excl := UltraCourseEnhancerScript._collect_excluded_course_polygons(course)
		_check(not UltraCourseEnhancerScript._is_point_clear_of_course_surfaces(0.0, 0.0, -100.0, -100.0, 200.0, 200.0, simg_chk, simg_chk.get_width() - 1, simg_chk.get_height() - 1, p_excl, poly_excl),
			"Fairway center (0, 0) must be excluded from understory/bank flora")
		_check(not UltraCourseEnhancerScript._is_point_clear_of_course_surfaces(45.0, 10.0, -100.0, -100.0, 200.0, 200.0, simg_chk, simg_chk.get_width() - 1, simg_chk.get_height() - 1, p_excl, poly_excl),
			"Water pond interior (45, 10) must be excluded from understory/bank flora")
		_check(not UltraCourseEnhancerScript._is_point_clear_of_course_surfaces(22.0, 0.0, -100.0, -100.0, 200.0, 200.0, simg_chk, simg_chk.get_width() - 1, simg_chk.get_height() - 1, p_excl, poly_excl),
			"Cart path (22, 0) must be excluded from understory/bank flora")
		_check(UltraCourseEnhancerScript._is_point_clear_of_course_surfaces(-75.0, 30.0, -100.0, -100.0, 200.0, 200.0, simg_chk, simg_chk.get_width() - 1, simg_chk.get_height() - 1, p_excl, poly_excl),
			"Rough forest edge (-75, 30) must remain eligible for understory")

	# 3. UltraBunkerLipGrass
	var lip_grass := course.get_node_or_null("UltraBunkerLipGrass") as MultiMeshInstance3D
	_check(lip_grass != null and lip_grass.visible, "UltraBunkerLipGrass must be created and visible directly under course")
	if lip_grass != null and lip_grass.multimesh != null:
		_check(lip_grass.multimesh.instance_count > 10, "UltraBunkerLipGrass must populate overhanging lip tufts")
		var lg_mat := lip_grass.multimesh.mesh.surface_get_material(0) as ShaderMaterial
		_check(lg_mat != null and lg_mat.shader.resource_path.ends_with("grass_blades_ultra.gdshader"),
			"UltraBunkerLipGrass must use grass_blades_ultra.gdshader")

	# 4. UltraBankFlora
	var bank_flora := course.get_node_or_null("UltraBankFlora") as Node3D
	_check(bank_flora != null and bank_flora.visible, "UltraBankFlora must be created and visible in Ultra")
	if bank_flora != null:
		var total_bf := 0
		for ch in bank_flora.get_children():
			if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).multimesh != null:
				var mm := (ch as MultiMeshInstance3D).multimesh
				total_bf += mm.instance_count
				if DisplayServer.get_name() != "headless":
					for i in range(mm.instance_count):
						var pos := mm.get_instance_transform(i).origin
						var on_fw := (pos.x > -15.0 and pos.x < 15.0 and pos.z > -74.0 and pos.z < 74.0)
						_check(not on_fw, "BankFlora must exclude fairway (found at %.2f, %.2f)" % [pos.x, pos.z])
						var on_cp := (absf(pos.x - 22.0) < 2.1 and pos.z > -79.0 and pos.z < 79.0)
						_check(not on_cp, "BankFlora must exclude cart path (found at %.2f, %.2f)" % [pos.x, pos.z])
		_check(total_bf > 0, "UltraBankFlora must spawn bank sedge/wildflower clusters on pond margins / steep banks")

	# 5. Reeds Ultra shader & Water sky zenith/horizon/HDRI sync
	_check(reeds.material_override is ShaderMaterial and (reeds.material_override as ShaderMaterial).shader.resource_path.ends_with("reeds_ultra.gdshader"),
		"Ultra mode must switch ShorelineReedsMultiMesh to reeds_ultra.gdshader")
	_check(water_mat.shader.resource_path.ends_with("water_ultra.gdshader"),
		"Ultra mode must switch water to water_ultra.gdshader")
	var wz: Color = water_mat.get_shader_parameter("sky_zenith_color")
	var wh: Color = water_mat.get_shader_parameter("sky_horizon_color")
	var we_list := course.find_children("*", "WorldEnvironment", true, false)
	var we := (we_list[0] as WorldEnvironment) if not we_list.is_empty() else null
	var expected_fog: Color = we.environment.fog_light_color if (we != null and we.environment != null) else Color(0.68, 0.82, 0.96)
	_check(wh.is_equal_approx(expected_fog),
		"water_ultra sky_horizon_color must match Ultra lighting fog_light_color (got %s vs %s)" % [str(wh), str(expected_fog)])
	_check(wz.b > wz.r, "water_ultra sky_zenith_color must be sky-blue calibrated (got %s)" % str(wz))
	var expected_sun := -sun.global_transform.basis.z.normalized()
	_check(bool(water_mat.get_shader_parameter("has_sky_panorama")) == true,
		"water_ultra must bind has_sky_panorama = true in Ultra")
	_check(water_mat.get_shader_parameter("sky_panorama") != null,
		"water_ultra must bind sky_panorama texture in Ultra")
	_check(is_equal_approx(float(water_mat.get_shader_parameter("sky_rotation_rad")), HighFidelityLightingScript.get_ultra_hdri_rotation_rad(expected_sun)),
		"water_ultra sky_rotation_rad must match HDRI sun alignment")

	# 6. Sun direction sync into UltraFidelityGrass & foliage_ultra materials
	var hfb: Node = course.get_node_or_null("HighFidelityBuilder")
	var ufg: Node = hfb.get("grass_node") if hfb != null else null
	_check(ufg != null and ufg.name == "UltraFidelityGrass", "Course must have UltraFidelityGrass")
	if ufg != null and ufg.get("_hero_mmi") != null:
		var hero_mmi: MultiMeshInstance3D = ufg.get("_hero_mmi")
		var hmat := hero_mmi.multimesh.mesh.surface_get_material(0) as ShaderMaterial
		_check((hmat.get_shader_parameter("sun_direction") as Vector3).is_equal_approx(expected_sun),
			"HighFidelityLighting.apply_ultra must sync sun_direction into UltraFidelityGrass")
	if lip_grass != null and lip_grass.multimesh != null:
		var lg_mat := lip_grass.multimesh.mesh.surface_get_material(0) as ShaderMaterial
		_check((lg_mat.get_shader_parameter("sun_direction") as Vector3).is_equal_approx(expected_sun),
			"HighFidelityLighting.apply_ultra must sync sun_direction into grass_blades_ultra materials")

	# 7. Switch Ultra -> High: verify ALL new Ultra nodes hide & reeds/water restore
	MobilePerformance.apply_graphics_quality(course, "High")
	await process_frame
	_check(not understory.visible, "High mode must hide UltraForestUnderstory")
	_check(not lip_grass.visible, "High mode must hide UltraBunkerLipGrass")
	_check(not bank_flora.visible, "High mode must hide UltraBankFlora")
	_check(reeds.material_override == orig_reed_mat, "High mode must restore original ShorelineReedsMultiMesh material")
	_check(water_mat.shader == orig_water_shader, "High mode must restore original water shader")
	_check(bool(water_mat.get_shader_parameter("has_sky_panorama")) == false, "High mode must clear water has_sky_panorama")

	# Verify plunging mountain inner skirt eliminates distant valley sky gaps
	var mtn_mesh := UltraCourseEnhancerScript._create_alpine_mountain_ring_mesh(950.0, 2500.0)
	var mtn_verts := mtn_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var min_mtn_y := 9999.0
	for mv in mtn_verts:
		min_mtn_y = minf(min_mtn_y, mv.y)
	_check(min_mtn_y <= -150.0, "Alpine mountain mesh must include plunging inner skirt (min_y=%.1f)" % min_mtn_y)

	# Switch back to Ultra, then teardown via remove_high_fidelity
	MobilePerformance.apply_graphics_quality(course, "Ultra")
	await process_frame
	_check(understory.visible and lip_grass.visible and bank_flora.visible,
		"Re-enabling Ultra must show UltraForestUnderstory, UltraBunkerLipGrass, UltraBankFlora")
	HighFidelityBuilder.remove_high_fidelity(course)
	await process_frame
	_check(not understory.visible and not lip_grass.visible and not bank_flora.visible,
		"teardown/remove_high_fidelity must hide all Ultra-only nodes")

	course.queue_free()
	await process_frame
	print("  PASS: Course enhancers, exclusions, reeds/water sync, and Ultra->High/teardown verified.")


func _test_non_course_scene_gating() -> void:
	print("\n--- TEST 2: Non-course scenes never create Ultra shoreline/understory/lip/bank flora ---")
	for non_course_name in ["Range", "ChippingPractice", "PuttingPractice"]:
		var data := _build_mock_course_scene()
		var scene: Node3D = data["course"]
		scene.name = non_course_name
		root.add_child(scene)
		await process_frame

		MobilePerformance.apply_graphics_quality(scene, "Ultra")
		await process_frame

		var terrain: MeshInstance3D = data["terrain"]
		_check(not terrain.has_meta("ultra_shoreline_map"),
			"%s must not build ultra_shoreline_map" % non_course_name)
		_check(scene.get_node_or_null("UltraForestUnderstory") == null,
			"%s must not build UltraForestUnderstory" % non_course_name)
		_check(scene.get_node_or_null("UltraBunkerLipGrass") == null,
			"%s must not build UltraBunkerLipGrass" % non_course_name)
		_check(scene.get_node_or_null("UltraBankFlora") == null,
			"%s must not build UltraBankFlora" % non_course_name)
		_check(scene.get_node_or_null("UltraBunkers") == null,
			"%s must not build UltraBunkers" % non_course_name)
		_check(UltraCourseEnhancerScript.ensure_ultra_shoreline_map(scene, terrain) == null,
			"%s direct ensure_ultra_shoreline_map must return null" % non_course_name)
		_check(UltraCourseEnhancerScript.ensure_ultra_forest_understory(scene, false) == null,
			"%s direct ensure_ultra_forest_understory must return null" % non_course_name)
		_check(UltraCourseEnhancerScript.ensure_ultra_bunker_lip_grass(scene, false) == null,
			"%s direct ensure_ultra_bunker_lip_grass must return null" % non_course_name)
		_check(UltraCourseEnhancerScript.ensure_ultra_bank_flora(scene, false) == null,
			"%s direct ensure_ultra_bank_flora must return null" % non_course_name)

		scene.queue_free()
		await process_frame
	print("  PASS: Non-course Ultra enhancer gating verified.")


func _test_materials_and_path_style() -> void:
	print("\n--- TEST 3: _get_ultra_tree_material() & _get_ultra_cart_path_material(path_style) ---")
	var orig_leaf := StandardMaterial3D.new()
	var ultra_bl := MobilePerformance._get_ultra_tree_material(orig_leaf, "oak_leaves", 1) as ShaderMaterial
	_check(ultra_bl != null and ultra_bl.shader.resource_path.ends_with("foliage_ultra.gdshader"),
		"_get_ultra_tree_material must use foliage_ultra.gdshader")
	if ultra_bl != null:
		_check(bool(ultra_bl.get_shader_parameter("use_normal_texture")) == false,
			"_get_ultra_tree_material must keep use_normal_texture = false (avoid mismatched blade normal static)")
		_check(bool(ultra_bl.get_shader_parameter("use_roughness_texture")) == false,
			"_get_ultra_tree_material must keep use_roughness_texture = false")
		_check(is_equal_approx(float(ultra_bl.get_shader_parameter("leaf_flutter_strength")), 0.0),
			"_get_ultra_tree_material must keep leaf_flutter_strength = 0.0")
		_check(float(ultra_bl.get_shader_parameter("specular")) <= 0.06,
			"_get_ultra_tree_material must keep specular <= 0.06 to prevent white static sparkle")
		_check(bool(ultra_bl.get_shader_parameter("use_vertex_canopy_ao")) == false,
			"_get_ultra_tree_material fallback must keep use_vertex_canopy_ao = false")
		_check(ultra_bl.get_shader_parameter("sun_direction") != null,
			"_get_ultra_tree_material must set sun_direction")

	var cp0 := MobilePerformance._get_ultra_cart_path_material(0)
	var cp2 := MobilePerformance._get_ultra_cart_path_material(2)
	_check(cp0 != null and int(cp0.get_shader_parameter("path_style")) == 0,
		"_get_ultra_cart_path_material(0) must bind path_style = 0")
	_check(cp2 != null and int(cp2.get_shader_parameter("path_style")) == 2,
		"_get_ultra_cart_path_material(2) must bind path_style = 2")
	print("  PASS: Ultra tree material & cart path path_style verified.")
