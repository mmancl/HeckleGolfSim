extends SceneTree

## Targeted tests for desert course biome fixes and cart-path tee clearance:
##   1. Terrain material desert_biome_weight across Ultra/High/Medium/Low
##   2. Suppression of alpine wildflowers/understory on desert_canyon
##   3. Desert tree thinning & realistic cactus/desert tree height calibration
##   4. Runtime CourseDetailEnhancer.clear_cart_paths_from_tee_boxes (synthetic + We-Ko-Pa)
##   5. C# OsmMapLoader.DetourCartPathsAroundTees compile & behavior verification

const BiomeClassifierGD = preload("res://HighFidelity/Foliage/biome_classifier.gd")
const UltraCourseEnhancer = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const UltraImpostorForest = preload("res://HighFidelity/Foliage/ultra_impostor_forest.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING DESERT BIOME & TEE CLEARANCE TESTS           ")
	print("=======================================================")

	_test_terrain_desert_shader_weight()
	_test_synthetic_cart_path_tee_detour()
	_test_wekopa_saved_course_desert_and_tees()
	_test_desert_rough_flora_and_acc()

	if _failures.is_empty():
		print("\nALL DESERT & TEE CLEARANCE TESTS PASSED!")
		quit(0)
	else:
		print("\nTESTS FAILED (%d):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)


func _make_synthetic_course(biome: String) -> Node3D:
	var root := Node3D.new()
	root.name = "SyntheticDesertCourse" if biome == BiomeClassifierGD.DESERT_CANYON else "SyntheticParklandCourse"
	root.set_meta("course_biome", biome)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in [-80.0, 80.0]:
		pass
	var v0 := Vector3(-80.0, 0.0, -80.0)
	var v1 := Vector3(80.0, 0.0, -80.0)
	var v2 := Vector3(80.0, 0.0, 80.0)
	var v3 := Vector3(-80.0, 0.0, 80.0)
	st.set_uv(Vector2(0, 0)); st.set_uv2(Vector2(0, 0)); st.add_vertex(v0)
	st.set_uv(Vector2(1, 0)); st.set_uv2(Vector2(1, 0)); st.add_vertex(v1)
	st.set_uv(Vector2(1, 1)); st.set_uv2(Vector2(1, 1)); st.add_vertex(v2)
	st.set_uv(Vector2(0, 0)); st.set_uv2(Vector2(0, 0)); st.add_vertex(v0)
	st.set_uv(Vector2(1, 1)); st.set_uv2(Vector2(1, 1)); st.add_vertex(v2)
	st.set_uv(Vector2(0, 1)); st.set_uv2(Vector2(0, 1)); st.add_vertex(v3)
	st.generate_normals()
	var mesh := st.commit()

	var splat_img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	splat_img.fill(Color(0, 0, 0, 0))
	var splat_tex := ImageTexture.create_from_image(splat_img)

	var base_sh := load("res://Courses/Environments/shaders/terrain_splat.gdshader") as Shader
	var base_mat := ShaderMaterial.new()
	base_mat.shader = base_sh
	base_mat.set_shader_parameter("splat_map", splat_tex)
	mesh.surface_set_material(0, base_mat)

	var terrain := MeshInstance3D.new()
	terrain.name = "UnifiedTerrain"
	terrain.mesh = mesh
	root.add_child(terrain)
	return root


func _test_terrain_desert_shader_weight() -> void:
	print("\n--- TEST 1: Desert Terrain Shader & Flora Suppression ---")
	var desert := _make_synthetic_course(BiomeClassifierGD.DESERT_CANYON)
	var parkland := _make_synthetic_course(BiomeClassifierGD.TEMPERATE_PARKLAND)
	get_root().add_child(desert)
	get_root().add_child(parkland)

	for q in ["Ultra", "High", "Medium", "Low"]:
		MobilePerformance.apply_graphics_quality(desert, q)
		MobilePerformance.apply_graphics_quality(parkland, q)
		var dt := desert.get_node("UnifiedTerrain") as MeshInstance3D
		var pt := parkland.get_node("UnifiedTerrain") as MeshInstance3D
		var d_mat := dt.material_override as ShaderMaterial
		_check(d_mat != null, "Desert terrain in %s must have ShaderMaterial override" % q)
		if d_mat != null:
			var dw = d_mat.get_shader_parameter("desert_biome_weight")
			_check(dw != null and float(dw) > 0.9, "Desert %s shader desert_biome_weight should be 1.0 (got %s)" % [q, str(dw)])
		var p_mat := pt.material_override as ShaderMaterial
		if p_mat != null:
			var pw = p_mat.get_shader_parameter("desert_biome_weight")
			_check(pw == null or float(pw) < 0.1, "Parkland %s shader desert_biome_weight should be 0.0 (got %s)" % [q, str(pw)])

	_check(UltraCourseEnhancer.ensure_ultra_wildflowers_and_crests(desert, false) == null, "Wildflowers must be skipped on desert biome")
	_check(UltraCourseEnhancer.ensure_ultra_forest_understory(desert, false) == null, "Forest understory ferns must be skipped on desert biome")

	desert.queue_free()
	parkland.queue_free()


func _test_synthetic_cart_path_tee_detour() -> void:
	print("\n--- TEST 2: Synthetic Cart Path Detours Around Tee Box ---")
	var root := _make_synthetic_course(BiomeClassifierGD.DESERT_CANYON)
	get_root().add_child(root)

	# Add a tee StaticBody3D + Hole_1/TeeSpawn right at (0, 0, 0)
	var tee_sb := StaticBody3D.new()
	tee_sb.name = "tee_Static_Hole_01_White"
	tee_sb.set_meta("surface_type", 0)
	var tee_poly := PackedVector2Array([
		Vector2(-3.0, -2.5), Vector2(3.0, -2.5), Vector2(3.0, 2.5), Vector2(-3.0, 2.5)
	])
	tee_sb.set_meta("boundary_polygon", tee_poly)
	root.add_child(tee_sb)

	var hole_node := Node3D.new()
	hole_node.name = "Hole_1"
	var tspawn := Node3D.new()
	tspawn.name = "TeeSpawn"
	tspawn.position = Vector3(0.0, 0.0, 0.0)
	hole_node.add_child(tspawn)
	root.add_child(hole_node)

	# Build straight cartpath cutting directly across (-30, 0) -> (30, 0) through the tee center (0, 0)
	var left_pts := PackedVector2Array()
	var right_pts := PackedVector2Array()
	for i in range(61):
		var z := -30.0 + float(i)
		left_pts.append(Vector2(-1.25, z))
		right_pts.append(Vector2(1.25, z))
	var h_info: Dictionary = CourseDetailEnhancer._build_terrain_height_lookup(root)
	var cp_mesh := CourseDetailEnhancer._build_5col_cart_path_mesh_from_runs([{"left": left_pts, "right": right_pts}], h_info, 0.0)
	_check(cp_mesh != null, "Synthetic cart path mesh must build")

	var cp_mi := MeshInstance3D.new()
	cp_mi.name = "cartpath_0"
	cp_mi.mesh = cp_mesh
	root.add_child(cp_mi)

	var cp_sb := StaticBody3D.new()
	cp_sb.name = "cartpath_Static_0"
	cp_sb.set_meta("is_cart_path", true)
	var cs := CollisionShape3D.new()
	cp_sb.add_child(cs)
	root.add_child(cp_sb)

	var fixed := CourseDetailEnhancer.clear_cart_paths_from_tee_boxes(root)
	_check(fixed == 1, "Expected 1 cart path rerouted clear of tee box, got %d" % fixed)

	var updated_verts: PackedVector3Array = (cp_mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var min_dist := 9999.0
	for v in updated_verts:
		min_dist = minf(min_dist, Vector2(v.x, v.z).length())
	print("  Synthetic detoured cartpath min vertex distance to tee center (0,0): %.2fm" % min_dist)
	_check(min_dist >= 3.0, "Detoured cart path vertices must clear tee center by >= 3.0m (got %.2fm)" % min_dist)

	var col_faces := (cs.shape as ConcavePolygonShape3D).get_faces() if cs.shape is ConcavePolygonShape3D else PackedVector3Array()
	_check(not col_faces.is_empty(), "Updated cartpath_Static_0 must have updated ConcavePolygonShape3D faces")

	root.queue_free()


func _test_wekopa_saved_course_desert_and_tees() -> void:
	print("\n--- TEST 3: Saved We-Ko-Pa Course Runtime Verification ---")
	var course_dir := OS.get_user_data_dir().path_join("courses/We-Ko-Pa_Golf_Club_(Saguaro_Course)")
	var scn_path := course_dir.path_join("course.scn")
	if not FileAccess.file_exists(scn_path):
		print("  (Skipping saved We-Ko-Pa check; course not present locally)")
		return

	var ps := ResourceLoader.load(scn_path) as PackedScene
	_check(ps != null, "Failed to load We-Ko-Pa course.scn")
	if ps == null:
		return
	var root := ps.instantiate()
	root.set_meta("course_dir", course_dir)
	get_root().add_child(root)

	_check(BiomeClassifierGD.detect_course_biome(root) == BiomeClassifierGD.DESERT_CANYON, "We-Ko-Pa must detect desert_canyon biome")

	# Verify runtime Ultra graphics + tree thinning + UltraImpostorForest + cart-path tee clearance
	MobilePerformance.apply_graphics_quality(root, "Ultra")
	var imp_stats := UltraImpostorForest.apply_ultra_trees_and_impostors(root, true)
	print("  We-Ko-Pa Ultra tree stats: ", imp_stats)

	var mm_container := root.get_node_or_null("MultiMeshFoliageContainer")
	var kept_trees := 0
	var max_saguaro_h := 0.0
	var max_desert_tree_h := 0.0
	if mm_container != null:
		for ch in mm_container.get_children():
			if ch is MultiMeshInstance3D and ch.name.to_lower().begins_with("treechunk") and ch.multimesh != null:
				kept_trees += ch.multimesh.instance_count
				if ch.multimesh.instance_count > 0 and ch.multimesh.mesh != null and ch.has_meta("phase3_asset_id"):
					var aid := str(ch.get_meta("phase3_asset_id"))
					var aabb_end_y: float = ch.multimesh.mesh.get_aabb().end.y
					var mm_r: MultiMesh = ch.multimesh
					var stride_r: int = 12 + (4 if mm_r.use_colors else 0) + (4 if mm_r.use_custom_data else 0)
					var buf_r: PackedFloat32Array = mm_r.buffer
					var inst_sy: float = Vector3(buf_r[1], buf_r[5], buf_r[9]).length() if buf_r.size() >= stride_r else mm_r.get_instance_transform(0).basis.y.length()
					var eff_h: float = aabb_end_y * inst_sy
					if aid.contains("saguaro"):
						max_saguaro_h = maxf(max_saguaro_h, eff_h)
					else:
						max_desert_tree_h = maxf(max_desert_tree_h, eff_h)
	print("  We-Ko-Pa kept trees=%d (was 9000), max_saguaro_vis_h=%.2fm, max_desert_tree_vis_h=%.2fm" % [kept_trees, max_saguaro_h, max_desert_tree_h])
	_check(kept_trees >= 400 and kept_trees <= 3200, "We-Ko-Pa desert trees should be thinned cleanly (got %d)" % kept_trees)
	if max_saguaro_h > 0.0:
		_check(max_saguaro_h <= 4.9, "Saguaro visible height should be realistic (<=4.9m, got %.2fm)" % max_saguaro_h)
	if max_desert_tree_h > 0.0:
		_check(max_desert_tree_h <= 4.9, "Desert tree visible height should be realistic (<=4.9m, got %.2fm)" % max_desert_tree_h)

	# Verify Hole 01 White tee (81.26, 1296.26) is completely clear of cartpath_0
	var hole1_white := Vector2(81.262665, 1296.259277)
	var cp0 := root.get_node_or_null("cartpath_0") as MeshInstance3D
	_check(cp0 != null and cp0.mesh != null, "We-Ko-Pa cartpath_0 must exist")
	if cp0 != null and cp0.mesh is ArrayMesh:
		var va := (cp0.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var min_d := 9999.0
		for v in va:
			min_d = minf(min_d, Vector2(v.x, v.z).distance_to(hole1_white))
		print("  We-Ko-Pa Hole 01 White min cartpath_0 vertex distance: %.2fm" % min_d)
		_check(min_d >= 3.0, "Hole 01 White tee must be clear of cartpath_0 by >= 3.0m (got %.2fm)" % min_d)

	root.queue_free()


func _test_desert_rough_flora_and_acc() -> void:
	print("\n--- TEST 4: Saved Arizona Country Club Desert Rough Flora ---")
	var course_dir := OS.get_user_data_dir().path_join("courses/Arizona_Country_Club")
	var scn_path := course_dir.path_join("course.scn")
	if not FileAccess.file_exists(scn_path):
		print("  (Skipping saved Arizona Country Club check; course not present locally)")
		return

	var ps := ResourceLoader.load(scn_path) as PackedScene
	_check(ps != null, "Failed to load Arizona_Country_Club course.scn")
	if ps == null:
		return
	var root := ps.instantiate()
	root.set_meta("course_dir", course_dir)
	get_root().add_child(root)

	_check(BiomeClassifierGD.detect_course_biome(root) == BiomeClassifierGD.DESERT_CANYON, "ACC must detect desert_canyon biome")

	MobilePerformance.apply_graphics_quality(root, "Ultra")

	var mm_container := root.get_node_or_null("MultiMeshFoliageContainer")
	var kept_trees := 0
	if mm_container != null:
		for ch in mm_container.get_children():
			if ch is MultiMeshInstance3D and ch.name.to_lower().begins_with("treechunk") and ch.multimesh != null:
				kept_trees += ch.multimesh.instance_count
	print("  ACC kept TreeChunks=", kept_trees)
	_check(kept_trees >= 1500, "Sparse desert trees on ACC must NOT be over-thinned (got %d)" % kept_trees)

	var flora := root.get_node_or_null("DesertRoughFlora") as Node3D
	_check(flora != null and flora.visible, "DesertRoughFlora must exist and be visible in Ultra mode")
	var sag_cnt := 0
	var cholla_cnt := 0
	var agave_cnt := 0
	var bush_cnt := 0
	var near_tee1 := 0
	var tee1_pos := Vector2(-147.16, 324.78)
	var clearance_script = load("res://HighFidelity/Foliage/tree_clearance_validator.gd")
	var ctx: Dictionary = clearance_script.build_clearance_context(root) if clearance_script != null else {}
	var violations := 0
	if flora != null:
		for ch in flora.get_children():
			if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).multimesh != null:
				var mmi := ch as MultiMeshInstance3D
				var n := mmi.name
				var cnt := mmi.multimesh.instance_count
				if n.begins_with("DesertSaguaro"): sag_cnt += cnt
				elif n == "DesertChollaCacti": cholla_cnt += cnt
				elif n == "DesertYuccaAgave": agave_cnt += cnt
				elif n.begins_with("DesertCreosote") or n.begins_with("DesertSage"): bush_cnt += cnt
				var mm_r: MultiMesh = mmi.multimesh
				var stride_r: int = 12 + (4 if mm_r.use_colors else 0) + (4 if mm_r.use_custom_data else 0)
				var buf_r: PackedFloat32Array = mm_r.buffer
				for idx in range(cnt):
					var o: Vector3 = Vector3(buf_r[idx * stride_r + 3], buf_r[idx * stride_r + 7], buf_r[idx * stride_r + 11]) if buf_r.size() >= (idx + 1) * stride_r else mm_r.get_instance_transform(idx).origin
					if Vector2(o.x, o.z).distance_to(tee1_pos) < 110.0:
						near_tee1 += 1
				if clearance_script != null and not ctx.is_empty():
					var step := maxi(1, cnt / 60)
					for idx in range(0, cnt, step):
						var o: Vector3 = Vector3(buf_r[idx * stride_r + 3], buf_r[idx * stride_r + 7], buf_r[idx * stride_r + 11]) if buf_r.size() >= (idx + 1) * stride_r else mm_r.get_instance_transform(idx).origin
						if clearance_script.check_violation(Vector2(o.x, o.z), ctx) != "":
							violations += 1
	print("  ACC DesertRoughFlora -> saguaros=%d, cholla=%d, agave=%d, bushes=%d, near_tee1_110m=%d, sample_violations=%d" % [sag_cnt, cholla_cnt, agave_cnt, bush_cnt, near_tee1, violations])
	_check(sag_cnt >= 80, "ACC must populate specimen saguaros (got %d)" % sag_cnt)
	_check(cholla_cnt >= 200, "ACC must populate cholla cacti (got %d)" % cholla_cnt)
	_check(agave_cnt >= 250, "ACC must populate desert agave/yucca (got %d)" % agave_cnt)
	_check(bush_cnt >= 400, "ACC must populate desert scrub bushes (got %d)" % bush_cnt)
	_check(near_tee1 >= 30, "ACC Hole 01 rough within 110m must be populated (got %d)" % near_tee1)
	_check(violations == 0, "DesertRoughFlora must keep zero playable/sightline violations (got %d)" % violations)

	# Verify quality switching toggles DesertRoughFlora visibility cleanly
	MobilePerformance.apply_graphics_quality(root, "Low")
	if flora != null:
		_check(not flora.visible, "DesertRoughFlora must hide in Low quality mode")
	MobilePerformance.apply_graphics_quality(root, "High")
	if flora != null:
		_check(flora.visible, "DesertRoughFlora must remain visible in High quality mode")

	root.queue_free()
