extends SceneTree

const CourseDetailEnhancerScript = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")
const UltraCourseEnhancerScript = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const UltraSurroundingsEnhancerScript = preload("res://HighFidelity/Terrain/ultra_surroundings_enhancer.gd")
const UltraImpostorForestScript = preload("res://HighFidelity/Foliage/ultra_impostor_forest.gd")
const MobilePerformanceScript = preload("res://Utils/mobile_performance.gd")

func _init() -> void:
	print("=== Running Neighborhood Infill & Open Water Closure Tests ===")

	# 1. OsmMapLoader open-boundary water chain closes on non-golf side without chord cutting course
	var loader_script = load("res://Courses/OsmMapLoader.cs")
	assert(loader_script != null, "OsmMapLoader.cs must load cleanly")
	var loader = loader_script.new()
	assert(loader != null, "OsmMapLoader instance must be created")

	var open_shore := PackedVector2Array([
		Vector2(-900.0, 220.0),
		Vector2(-350.0, 250.0),
		Vector2(200.0, 310.0),
		Vector2(820.0, 350.0)
	])
	var golf_pts := PackedVector2Array([
		Vector2(-500.0, -300.0),
		Vector2(0.0, -200.0),
		Vector2(450.0, -150.0),
		Vector2(-250.0, 60.0),
		Vector2(300.0, 100.0),
		Vector2(100.0, 500.0) # Simulated single island green inside South lake
	])
	var closed_parts: Array = loader.CloseOpenWaterChainForTest(open_shore, -1000.0, 1000.0, -800.0, 800.0, golf_pts)
	assert(closed_parts.size() >= 1, "Open shoreline chain must produce at least one closed water polygon inside terrain bounds")
	var lake_poly: PackedVector2Array = closed_parts[0]
	for pt in lake_poly:
		assert(pt.x >= -1000.5 and pt.x <= 1000.5, "Clipped water X must remain within terrain bounds")
		assert(pt.y >= -800.5 and pt.y <= 800.5, "Clipped water Z must remain within terrain bounds")
	assert(not Geometry2D.is_point_in_polygon(Vector2(0.0, -200.0), lake_poly), "Main golf course side must NOT be flooded by open water closing")
	assert(Geometry2D.is_point_in_polygon(Vector2(0.0, 620.0), lake_poly), "Non-golf basin side south of shoreline must be enclosed as water")
	print("  [PASS] Open-boundary water polygon closes cleanly on non-golf side")

	# 2. OsmMapLoader infill house synthesis along residential road & cul-de-sac end
	var res_roads: Array = [
		PackedVector2Array([Vector2(-220.0, 260.0), Vector2(0.0, 260.0), Vector2(220.0, 260.0)])
	]
	var fairway_poly := PackedVector2Array([
		Vector2(-150.0, -120.0), Vector2(150.0, -120.0), Vector2(150.0, 40.0), Vector2(-150.0, 40.0)
	])
	var infill_added: int = loader.SynthesizeInfillBuildingsForTest(res_roads, fairway_poly, -500.0, 500.0, -500.0, 500.0)
	assert(infill_added >= 10, "SynthesizeInfillNeighborhoodBuildings must populate houses along empty residential road & cul-de-sac ends (got %d)" % infill_added)
	print("  [PASS] C# SynthesizeInfillNeighborhoodBuildings populated %d infill houses" % infill_added)
	loader.free()

	# 3. Shoreline reeds skip >110m closing chords when building & prune pre-existing chord reeds in-place
	var reed_scene := Node3D.new()
	reed_scene.name = "ChordReedTest"
	root.add_child(reed_scene)

	var big_water := StaticBody3D.new()
	big_water.name = "water_Static_lake_chord"
	big_water.set_meta("is_water", true)
	var chord_poly := PackedVector2Array([
		Vector2(-300.0, 0.0),
		Vector2(300.0, 0.0), # 600m straight chord!
		Vector2(300.0, 45.0),
		Vector2(260.0, 60.0),
		Vector2(-260.0, 60.0),
		Vector2(-300.0, 45.0)
	])
	big_water.set_meta("water_points", chord_poly)
	var col := CollisionShape3D.new()
	var cs := ConcavePolygonShape3D.new()
	cs.set_faces(PackedVector3Array([
		Vector3(-300.0, -1.0, 0.0), Vector3(300.0, -1.0, 0.0), Vector3(300.0, -1.0, 60.0),
		Vector3(-300.0, -1.0, 0.0), Vector3(300.0, -1.0, 60.0), Vector3(-300.0, -1.0, 60.0)
	]))
	col.shape = cs
	big_water.add_child(col)
	reed_scene.add_child(big_water)

	var hgrid := {}
	for gx in range(-180, 180):
		for gz in range(-20, 45):
			hgrid[Vector2i(gx, gz)] = -0.8
	var hinfo := {"min_x": -360.0, "max_x": 360.0, "min_z": -40.0, "max_z": 90.0, "cell_size": 2.0, "avg_edge_y": -0.8, "grid": hgrid}
	var built_reeds := CourseDetailEnhancerScript._build_shoreline_reeds(reed_scene, hinfo, false)
	var reeds_mmi := reed_scene.get_node_or_null("ShorelineReedsMultiMesh") as MultiMeshInstance3D
	assert(built_reeds > 0 and reeds_mmi != null, "Short shoreline segments must still generate reeds")

	var mm := reeds_mmi.multimesh
	var has_buf := mm.buffer.size() >= mm.instance_count * 16
	for i in range(mm.instance_count):
		var rx: float = mm.buffer[i * 16 + 3] if has_buf else mm.get_instance_transform(i).origin.x
		var rz: float = mm.buffer[i * 16 + 11] if has_buf else mm.get_instance_transform(i).origin.z
		assert(not (absf(rx) < 200.0 and absf(rz) < 5.0), "No reeds may spawn along the middle of the 600m straight closing chord (found at %.1f, %.1f)" % [rx, rz])

	# Test in-place pruning of legacy pre-v5 reeds placed along that 600m chord (packed buffer like baked .scn)
	var fresh_mm := MultiMesh.new()
	fresh_mm.transform_format = MultiMesh.TRANSFORM_3D
	fresh_mm.use_custom_data = true
	fresh_mm.mesh = mm.mesh
	fresh_mm.instance_count = 3
	var reed_pts := [
		Vector3(0.0, -0.8, 0.0),    # on 600m chord -> prune
		Vector3(120.0, -0.8, 2.0),  # on 600m chord -> prune
		Vector3(300.0, -0.8, 22.0)  # on 45m shore -> keep
	]
	var fbuf := PackedFloat32Array()
	fbuf.resize(3 * 16)
	for ri in range(3):
		var bi := ri * 16
		var rp: Vector3 = reed_pts[ri]
		fbuf[bi + 0] = 1.0; fbuf[bi + 3] = rp.x
		fbuf[bi + 5] = 1.0; fbuf[bi + 7] = rp.y
		fbuf[bi + 10] = 1.0; fbuf[bi + 11] = rp.z
		fbuf[bi + 12] = 1.0; fbuf[bi + 15] = 1.0
	fresh_mm.buffer = fbuf
	reeds_mmi.multimesh = fresh_mm
	reeds_mmi.set_meta("reeds_version", 4)
	var pruned_chord := CourseDetailEnhancerScript.prune_shoreline_reeds_on_playable_surfaces(reed_scene)
	assert(pruned_chord == 2 and fresh_mm.instance_count == 1, "In-place pruning must remove both reeds on the >110m chord (pruned=%d, rem=%d)" % [pruned_chord, fresh_mm.instance_count])
	assert(int(reeds_mmi.get_meta("reeds_version", 0)) == CourseDetailEnhancerScript.CURRENT_REEDS_VERSION, "Reeds version must bump after pruning")
	reed_scene.queue_free()
	print("  [PASS] Straight water chord reeds skipped on build & pruned in-place on upgrade")

	# 4. Runtime UltraSurroundingsEnhancer.ensure_neighborhood_infill & visibility toggles
	var rt_scene := Node3D.new()
	rt_scene.name = "RuntimeInfillTest"
	root.add_child(rt_scene)

	var terr := MeshInstance3D.new()
	terr.name = "UnifiedTerrain"
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(900.0, 900.0)
	pmesh.subdivide_width = 24
	pmesh.subdivide_depth = 24
	terr.mesh = pmesh
	rt_scene.add_child(terr)

	var fw_sb := StaticBody3D.new()
	fw_sb.name = "fairway_Static_1"
	fw_sb.set_meta("surface_type", 0)
	var fw_cp := CollisionPolygon3D.new()
	fw_cp.polygon = PackedVector2Array([Vector2(-80.0, -80.0), Vector2(80.0, -80.0), Vector2(80.0, 20.0), Vector2(-80.0, 20.0)])
	fw_sb.add_child(fw_cp)
	rt_scene.add_child(fw_sb)

	# Crossing short 'service' alley at mid (0,180) + highway 'motorway' body tests that crossing alleys cannot poison residential streets
	var svc_sb := StaticBody3D.new()
	svc_sb.name = "road_Static_service_cross"
	svc_sb.set_meta("is_road", true)
	svc_sb.set_meta("highway_type", "service")
	var svc_mi := MeshInstance3D.new()
	var svc_st := SurfaceTool.new()
	svc_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	svc_st.set_uv(Vector2(0.0, 0.0)); svc_st.add_vertex(Vector3(0.0, 0.0, 168.0))
	svc_st.set_uv(Vector2(0.0, 1.0)); svc_st.add_vertex(Vector3(0.0, 0.0, 192.0))
	svc_st.set_uv(Vector2(0.5, 0.0)); svc_st.add_vertex(Vector3(3.0, 0.0, 168.0))
	svc_mi.mesh = svc_st.commit()
	svc_sb.add_child(svc_mi)
	rt_scene.add_child(svc_sb)

	var res_sb := StaticBody3D.new()
	res_sb.name = "road_Static_res_main"
	res_sb.set_meta("is_road", true)
	res_sb.set_meta("highway_type", "residential")
	var res_mi := MeshInstance3D.new()
	var res_st := SurfaceTool.new()
	res_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	res_st.set_uv(Vector2(0.0, 0.0)); res_st.add_vertex(Vector3(-240.0, 0.0, 180.0))
	res_st.set_uv(Vector2(0.0, 0.5)); res_st.add_vertex(Vector3(0.0, 0.0, 180.0))
	res_st.set_uv(Vector2(0.0, 1.0)); res_st.add_vertex(Vector3(240.0, 0.0, 180.0))
	res_mi.mesh = res_st.commit()
	res_sb.add_child(res_mi)
	rt_scene.add_child(res_sb)

	# Tee box built strictly with ConcavePolygonShape3D (no CollisionPolygon3D or boundary_polygon meta) beside an interior road
	var tee_sb := StaticBody3D.new()
	tee_sb.name = "tee_Static_concave_1"
	tee_sb.set_meta("surface_type", 0)
	var tee_cs := CollisionShape3D.new()
	var tee_concave := ConcavePolygonShape3D.new()
	tee_concave.set_faces(PackedVector3Array([
		Vector3(-12.0, 0.0, -340.0), Vector3(12.0, 0.0, -340.0), Vector3(12.0, 0.0, -310.0),
		Vector3(-12.0, 0.0, -340.0), Vector3(12.0, 0.0, -310.0), Vector3(-12.0, 0.0, -310.0),
	]))
	tee_cs.shape = tee_concave
	tee_sb.add_child(tee_cs)
	rt_scene.add_child(tee_sb)

	var int_sb := StaticBody3D.new()
	int_sb.name = "road_Static_course_interior"
	int_sb.set_meta("is_road", true)
	int_sb.set_meta("highway_type", "residential")
	var int_mi := MeshInstance3D.new()
	var int_st := SurfaceTool.new()
	int_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	int_st.set_uv(Vector2(0.0, 0.0)); int_st.add_vertex(Vector3(-50.0, 0.0, -290.0))
	int_st.set_uv(Vector2(0.0, 0.5)); int_st.add_vertex(Vector3(0.0, 0.0, -290.0))
	int_st.set_uv(Vector2(0.0, 1.0)); int_st.add_vertex(Vector3(50.0, 0.0, -290.0))
	int_mi.mesh = int_st.commit()
	int_sb.add_child(int_mi)
	rt_scene.add_child(int_sb)

	rt_scene.set_meta("road_polylines", [
		PackedVector2Array([Vector2(-240.0, 180.0), Vector2(0.0, 180.0), Vector2(240.0, 180.0)]),
		PackedVector2Array([Vector2(0.0, 168.0), Vector2(0.0, 192.0)]),
		PackedVector2Array([Vector2(-50.0, -290.0), Vector2(0.0, -290.0), Vector2(50.0, -290.0)])
	])
	rt_scene.set_meta("hole_paths", [
		PackedVector2Array([Vector2(-70.0, -30.0), Vector2(70.0, -30.0)]),
		PackedVector2Array([Vector2(-10.0, -325.0), Vector2(10.0, -220.0)])
	])

	var excl_rt := UltraCourseEnhancerScript._collect_excluded_course_polygons(rt_scene)
	var found_concave_tee := false
	for ex_it in excl_rt:
		if str(ex_it.get("kind", "")) == "tee":
			found_concave_tee = true
			break
	assert(found_concave_tee, "_collect_excluded_course_polygons must extract tee_Static_* ConcavePolygonShape3D footprints")

	var infill_node := UltraSurroundingsEnhancerScript.ensure_neighborhood_infill(rt_scene)
	assert(infill_node != null, "ensure_neighborhood_infill must return container node")
	var rt_count := int(infill_node.get_meta("infill_house_count", 0))
	assert(rt_count >= 8, "Runtime infill must synthesize houses along empty saved road (got %d)" % rt_count)
	var rects: Array = infill_node.get_meta("infill_house_rects", [])
	assert(rects.size() == rt_count, "infill_house_rects metadata must track every synthesized house")
	for r in rects:
		var rc := (r as Rect2).get_center()
		assert(not Geometry2D.is_point_in_polygon(rc, fw_cp.polygon), "Runtime infill house must stay outside fairways")
		assert(rc.y > -200.0, "No synthetic house may spawn on or near the golf course/tee road (got %s)" % str(rc))

	MobilePerformanceScript._hide_ultra_only_nodes(rt_scene)
	assert(infill_node.visible == false, "MobilePerformance._hide_ultra_only_nodes must hide UltraNeighborhoodInfill")
	UltraSurroundingsEnhancerScript._set_group_visible(rt_scene, true)
	assert(infill_node.visible == true, "_set_group_visible(true) must show UltraNeighborhoodInfill")
	rt_scene.queue_free()
	print("  [PASS] Runtime UltraNeighborhoodInfill built (%d houses) and toggled cleanly" % rt_count)

	# 5. terrain_splat_ultra.gdshader loads & accepts off_course_field_map uniform
	var terr_shader := load("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader") as Shader
	assert(terr_shader != null, "terrain_splat_ultra.gdshader must load cleanly")
	assert(terr_shader.code.contains("off_course_field_map"), "terrain_splat_ultra.gdshader must declare off_course_field_map")
	print("  [PASS] terrain_splat_ultra.gdshader off_course_field_map verified")

	# 6. Runtime un-watered lake & closing-chord dike repair (UltraCourseEnhancer.ensure_unwatered_lake_and_dike_repair)
	var lake_dir := "user://scratch_unwatered_lake_test"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(lake_dir))
	var sat_img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for sy in range(64):
		for sx in range(64):
			sat_img.set_pixel(sx, sy, Color(0.08, 0.14, 0.24) if sy >= 24 else Color(0.18, 0.32, 0.16))
	sat_img.save_png(lake_dir + "/satellite.png")

	var lake_scene := Node3D.new()
	lake_scene.name = "UnwateredLakeTest"
	lake_scene.set_meta("course_dir", lake_dir)
	root.add_child(lake_scene)

	var st_lake := SurfaceTool.new()
	st_lake.begin(Mesh.PRIMITIVE_TRIANGLES)
	var gn_t := 32
	for gz in range(gn_t):
		var z0 := -200.0 + float(gz) / float(gn_t) * 400.0
		var z1 := -200.0 + float(gz + 1) / float(gn_t) * 400.0
		for gx in range(gn_t):
			var x0 := -200.0 + float(gx) / float(gn_t) * 400.0
			var x1 := -200.0 + float(gx + 1) / float(gn_t) * 400.0
			var y_fn := func(_x: float, zz: float) -> float:
				if zz < -50.0:
					return 5.0
				elif absf(zz - 40.0) <= 10.0:
					return -5.8 # artificial closing-chord dike ridge across lake
				elif zz < 40.0:
					return -9.2 # carved basin
				return -7.1 # uncarved outer lake shelf
			var p00 := Vector3(x0, y_fn.call(x0, z0), z0)
			var p10 := Vector3(x1, y_fn.call(x1, z0), z0)
			var p01 := Vector3(x0, y_fn.call(x0, z1), z1)
			var p11 := Vector3(x1, y_fn.call(x1, z1), z1)
			st_lake.set_normal(Vector3.UP); st_lake.add_vertex(p00)
			st_lake.set_normal(Vector3.UP); st_lake.add_vertex(p10)
			st_lake.set_normal(Vector3.UP); st_lake.add_vertex(p11)
			st_lake.set_normal(Vector3.UP); st_lake.add_vertex(p00)
			st_lake.set_normal(Vector3.UP); st_lake.add_vertex(p11)
			st_lake.set_normal(Vector3.UP); st_lake.add_vertex(p01)
	var lmesh := st_lake.commit()
	var lterr := MeshInstance3D.new()
	lterr.name = "UnifiedTerrain"
	lterr.mesh = lmesh
	lake_scene.add_child(lterr)

	var l_ts := StaticBody3D.new()
	l_ts.name = "TerrainStatic"
	var l_tcs := CollisionShape3D.new()
	var l_tconcave := ConcavePolygonShape3D.new()
	l_tconcave.set_faces(lmesh.get_faces())
	l_tcs.shape = l_tconcave
	l_ts.add_child(l_tcs)
	lake_scene.add_child(l_ts)

	var fw_l := StaticBody3D.new()
	fw_l.name = "fairway_Static_main"
	fw_l.set_meta("surface_type", 0)
	var fw_lcp := CollisionPolygon3D.new()
	fw_lcp.polygon = PackedVector2Array([Vector2(-40.0, -160.0), Vector2(40.0, -160.0), Vector2(40.0, -80.0), Vector2(-40.0, -80.0)])
	fw_l.add_child(fw_lcp)
	lake_scene.add_child(fw_l)

	var isl_g := StaticBody3D.new()
	isl_g.name = "green_Static_island"
	isl_g.set_meta("surface_type", 1)
	var isl_cp := CollisionPolygon3D.new()
	isl_cp.polygon = PackedVector2Array([Vector2(-14.0, 76.0), Vector2(14.0, 76.0), Vector2(14.0, 104.0), Vector2(-14.0, 104.0)])
	isl_g.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, -7.1, 0.0))
	isl_g.add_child(isl_cp)
	lake_scene.add_child(isl_g)

	# Pre-baked bush clumps inside lake basin must be pruned while shore/island clumps remain
	var bush_mmi := MultiMeshInstance3D.new()
	bush_mmi.name = "ThickRoughBushMesh_test"
	var bush_mm := MultiMesh.new()
	bush_mm.transform_format = MultiMesh.TRANSFORM_3D
	bush_mm.mesh = BoxMesh.new()
	bush_mm.instance_count = 3
	var bush_pts := [
		Vector3(0.0, -7.1, 140.0),
		Vector3(0.0, -5.8, 40.0),
		Vector3(0.0, 5.0, -120.0)
	]
	var bush_buf := PackedFloat32Array()
	bush_buf.resize(3 * 12)
	for bi_i in range(3):
		var bp: Vector3 = bush_pts[bi_i]
		var bo := bi_i * 12
		bush_buf[bo + 0] = 1.0; bush_buf[bo + 3] = bp.x
		bush_buf[bo + 5] = 1.0; bush_buf[bo + 7] = bp.y
		bush_buf[bo + 10] = 1.0; bush_buf[bo + 11] = bp.z
		bush_mm.set_instance_transform(bi_i, Transform3D(Basis.IDENTITY, bp))
	bush_mm.buffer = bush_buf
	bush_mmi.multimesh = bush_mm
	lake_scene.add_child(bush_mmi)

	UltraCourseEnhancerScript.ensure_unwatered_lake_and_dike_repair(lake_scene, true)
	assert(bush_mmi.multimesh.instance_count == 1,
		"Pre-baked submerged & chord-dike lake bushes must be pruned cleanly (remaining=%d)" % bush_mmi.multimesh.instance_count)
	var rec_w := lake_scene.get_node_or_null("water_UltraRecovered") as MeshInstance3D
	var rec_sb := lake_scene.get_node_or_null("water_Static_UltraRecovered") as StaticBody3D
	assert(rec_w != null and rec_w.visible, "ensure_unwatered_lake_and_dike_repair must spawn water_UltraRecovered")
	assert(rec_sb != null and rec_sb.collision_layer == 1 and bool(rec_sb.get_meta("is_water", false)),
		"Recovered lake must create a Layer-1 water StaticBody3D hazard collider with is_water=true")
	var rec_wp = rec_sb.get_meta("water_points", PackedVector2Array())
	assert(rec_wp is PackedVector2Array and (rec_wp as PackedVector2Array).size() >= 3,
		"Recovered lake collider must expose water_points shoreline boundary")
	var rec_cs := rec_sb.get_node_or_null("WaterCollisionShape") as CollisionShape3D
	assert(rec_cs != null and rec_cs.shape is ConcavePolygonShape3D and (rec_cs.shape as ConcavePolygonShape3D).get_faces().size() >= 6,
		"Recovered lake collider must carry water surface ConcavePolygonShape3D triangles")
	var rep_lake_y := float(lake_scene.get_meta("repaired_lake_surface_y", 0.0))
	assert(rep_lake_y < -7.0 and rep_lake_y > -9.1, "Recovered lake level must sit between carved basin (-9.2) and outer shelf (-7.1) (got %f)" % rep_lake_y)
	var rep_hinfo := UltraCourseEnhancerScript.get_cached_terrain_height_lookup(lake_scene)
	var dike_y := CourseDetailEnhancerScript._sample_height(0.0, 40.0, rep_hinfo, 0.0)
	var shelf_y := CourseDetailEnhancerScript._sample_height(0.0, 140.0, rep_hinfo, 0.0)
	assert(dike_y < rep_lake_y - 0.15, "Closing-chord dike ridge must be flattened cleanly below water level (dike=%f, water=%f)" % [dike_y, rep_lake_y])
	assert(shelf_y < rep_lake_y - 0.15, "Outer uncarved lake shelf must be submerged below water level (shelf=%f, water=%f)" % [shelf_y, rep_lake_y])
	var col_dike_max := -999.0
	for fv in l_tconcave.get_faces():
		if absf(fv.z - 40.0) <= 6.0 and absf(fv.x) <= 80.0:
			col_dike_max = maxf(col_dike_max, fv.y)
	assert(col_dike_max < rep_lake_y - 0.15, "TerrainStatic collider over chord dike must match repaired bed below water (col_y=%f, water=%f)" % [col_dike_max, rep_lake_y])
	UltraCourseEnhancerScript.ensure_unwatered_lake_and_dike_repair(lake_scene, false)
	assert(not rec_w.visible and rec_sb.collision_layer == 0 and not bool(rec_sb.get_meta("is_water", false)),
		"Disabling repair must hide water_UltraRecovered and disable hazard collision")

	lake_scene.queue_free()
	var abs_sat := ProjectSettings.globalize_path(lake_dir + "/satellite.png")
	if FileAccess.file_exists(abs_sat):
		DirAccess.remove_absolute(abs_sat)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(lake_dir))
	print("  [PASS] Runtime un-watered lake & chord dike repair verified")

	print("=== ALL NEIGHBORHOOD INFILL & OPEN WATER TESTS PASSED ===")
	quit(0)
