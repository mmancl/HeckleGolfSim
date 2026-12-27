extends SceneTree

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
	print("  RUNNING ROAD & ELEMENT GROUND CONFORMING TESTS       ")
	print("=======================================================")

	_test_road_ultra_shader_no_vertex_lift()
	_test_runtime_conform_buried_flat_road()
	_test_runtime_conform_adaptive_mesh_road_cartpath_and_lip()
	_test_osm_road_cross_section_and_clearances()

	if _failures.is_empty():
		print("\nALL ROAD & ELEMENT GROUND CONFORMING TESTS PASSED!")
		quit(0)
	else:
		print("\nFAILED (%d):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)


func _test_road_ultra_shader_no_vertex_lift() -> void:
	print("\n--- TEST 1: road_ultra.gdshader has no VERTEX.y offset hack ---")
	var src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/road_ultra.gdshader")
	_check(not src.contains("VERTEX.y +="), "road_ultra.gdshader must NOT contain VERTEX.y += offset hack")
	var sh := load("res://Courses/Environments/shaders/road_ultra.gdshader") as Shader
	_check(sh != null, "road_ultra.gdshader must load cleanly")


func _build_sloped_regular_terrain(slope_x: float = 0.25, ridge_amp: float = 0.45) -> MeshInstance3D:
	var cols := 41
	var rows := 41
	var min_x := -40.0
	var max_x := 40.0
	var min_z := -40.0
	var max_z := 40.0
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for r in range(rows):
		var z := lerpf(min_z, max_z, float(r) / float(rows - 1))
		for c in range(cols):
			var x := lerpf(min_x, max_x, float(c) / float(cols - 1))
			# Steep side-slope across X + sharp convex ridge running perpendicular across Z
			var y := x * slope_x + ridge_amp * exp(-pow(z * 0.22, 2.0))
			verts.append(Vector3(x, y, z))
			norms.append(Vector3.UP)
			uvs.append(Vector2(float(c) / float(cols - 1), float(r) / float(rows - 1)))
	for r in range(rows - 1):
		for c in range(cols - 1):
			var r0 := r * cols + c
			var r1 := (r + 1) * cols + c
			indices.append(r0); indices.append(r0 + 1); indices.append(r1)
			indices.append(r0 + 1); indices.append(r1 + 1); indices.append(r1)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.name = "UnifiedTerrain"
	mi.mesh = am
	return mi


func _build_legacy_flat_road_along_z(half_w: float = 3.5) -> StaticBody3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lats := [-(half_w + 0.65), -(half_w + 0.20), -(half_w + 0.03), -half_w, -(half_w - 0.35), 0.0, half_w - 0.35, half_w, half_w + 0.03, half_w + 0.20, half_w + 0.65]
	var cols := [Color(0.16, 0.20, 0.15), Color(0.78, 0.77, 0.74), Color(0.78, 0.77, 0.74), Color(0.18, 0.19, 0.20), Color(0.20, 0.21, 0.22), Color(0.18, 0.19, 0.20), Color(0.20, 0.21, 0.22), Color(0.18, 0.19, 0.20), Color(0.78, 0.77, 0.74), Color(0.78, 0.77, 0.74), Color(0.16, 0.20, 0.15)]
	var ys := [-0.08, 0.15, 0.15, 0.01, 0.02, 0.05, 0.02, 0.01, 0.15, 0.15, -0.08]
	# Flat Y = 0.0 deliberately buries the uphill half of the road under the 25% side-slope!
	var zs := PackedFloat32Array()
	var z := -20.0
	while z <= 20.01:
		zs.append(z)
		z += 1.0
	for zi in range(zs.size() - 1):
		var z0 := zs[zi]
		var z1 := zs[zi + 1]
		for ci in range(lats.size() - 1):
			var p00 := Vector3(lats[ci], ys[ci], z0)
			var p10 := Vector3(lats[ci + 1], ys[ci + 1], z0)
			var p01 := Vector3(lats[ci], ys[ci], z1)
			var p11 := Vector3(lats[ci + 1], ys[ci + 1], z1)
			for vd in [[p00, cols[ci], Vector2(lats[ci], z0 + 20.0)], [p10, cols[ci + 1], Vector2(lats[ci + 1], z0 + 20.0)], [p01, cols[ci], Vector2(lats[ci], z1 + 20.0)],
					   [p10, cols[ci + 1], Vector2(lats[ci + 1], z0 + 20.0)], [p11, cols[ci + 1], Vector2(lats[ci + 1], z1 + 20.0)], [p01, cols[ci], Vector2(lats[ci], z1 + 20.0)]]:
				st.set_normal(Vector3.UP)
				st.set_color(vd[1])
				st.set_uv(vd[2])
				st.add_vertex(vd[0])
	var mesh := st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://Courses/Environments/shaders/road.gdshader") as Shader
	mat.set_shader_parameter("road_half_width", half_w)

	var mi := MeshInstance3D.new()
	mi.name = "road_Mesh_0"
	mi.mesh = mesh
	mi.material_override = mat
	mi.set_meta("is_road", true)
	mi.add_to_group("roads")

	var sb := StaticBody3D.new()
	sb.name = "road_Static_0"
	sb.set_meta("is_road", true)
	sb.add_to_group("roads")
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	sb.add_child(mi)
	sb.add_child(cs)
	return sb


func _test_runtime_conform_buried_flat_road() -> void:
	print("\n--- TEST 2: Runtime conforming seats buried flat road onto 25% side-slope + convex ridge ---")
	var scene := Node3D.new()
	var terrain := _build_sloped_regular_terrain(0.25, 0.45)
	var road_sb := _build_legacy_flat_road_along_z(3.5)
	scene.add_child(terrain)
	scene.add_child(road_sb)
	root.add_child(scene)

	var stats: Dictionary = CourseDetailEnhancer.conform_course_elements_to_terrain(scene)
	_check(int(stats.get("roads", 0)) == 1, "Must conform 1 road mesh")
	_check(bool(scene.get_meta("grounding_v2_conformed", false)), "Must stamp grounding_v2_conformed=true")

	var h_info := CourseDetailEnhancer._build_terrain_height_lookup(scene)
	var mi := road_sb.get_node("road_Mesh_0") as MeshInstance3D
	var arr := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var buried := 0
	var max_float := -999.0
	var curb_ok := true
	for i in range(verts.size()):
		var v := verts[i]
		var ty := CourseDetailEnhancer._sample_height(v.x, v.z, h_info)
		var d := v.y - ty
		if absf(uvs[i].x) <= 3.51:
			if d < 0.015:
				buried += 1
			if d > max_float:
				max_float = d
		elif absf(uvs[i].x) <= 3.72 and cols[i].r > 0.7:
			if d < 0.14 or d > 0.30:
				curb_ok = false
	print("  Conformed road asphalt: buried(<0.015m)=%d max_lift=%.3fm curb_ok=%s" % [buried, max_float, str(curb_ok)])
	_check(buried == 0, "Zero road asphalt vertices may be buried (<0.015m clearance), got %d" % buried)
	_check(max_float <= 0.18, "Conformed road must hug terrain tightly (<=0.18m max lift), got %.3f" % max_float)
	_check(curb_ok, "Non-junction concrete curbs must stay cleanly raised [0.14..0.30m] above terrain")

	var col_shape := (road_sb.get_node("CollisionShape3D") as CollisionShape3D).shape as ConcavePolygonShape3D
	_check(col_shape != null and col_shape.get_faces().size() > 0, "road_Static_0 collision shape must be updated")

	# Idempotency check
	var stats2: Dictionary = CourseDetailEnhancer.conform_course_elements_to_terrain(scene)
	_check(bool(stats2.get("skipped", false)), "Second conform call must skip via grounding_v2_conformed meta")

	scene.queue_free()


func _test_runtime_conform_adaptive_mesh_road_cartpath_and_lip() -> void:
	print("\n--- TEST 3: Runtime conforming on adaptive_quadtree_v2 uses exact triangles ---")
	var scene := Node3D.new()
	var terrain := _build_sloped_regular_terrain(0.18, 0.60)
	terrain.set_meta("adaptive_quadtree_v2", true)
	var road_sb := _build_legacy_flat_road_along_z(3.5)

	# Build a buried 5-col cartpath sitting flat at y=0
	var cp_st := SurfaceTool.new()
	cp_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_us := [0.0, 0.25, 0.5, 0.75, 1.0]
	var cp_verts := PackedVector3Array()
	var cp_uvs := PackedVector2Array()
	var cp_idx := PackedInt32Array()
	for r in range(21):
		var z := -10.0 + float(r)
		for c in range(5):
			var u: float = col_us[c]
			cp_verts.append(Vector3(lerpf(8.0, 10.5, u), 0.0, z))
			cp_uvs.append(Vector2(u, float(r) * 0.25))
	for r in range(20):
		for c in range(4):
			var a := r * 5 + c
			var b := (r + 1) * 5 + c
			cp_idx.append(a); cp_idx.append(b); cp_idx.append(a + 1)
			cp_idx.append(a + 1); cp_idx.append(b); cp_idx.append(b + 1)
	var cp_arr := []
	cp_arr.resize(Mesh.ARRAY_MAX)
	cp_arr[Mesh.ARRAY_VERTEX] = cp_verts
	cp_arr[Mesh.ARRAY_TEX_UV] = cp_uvs
	cp_arr[Mesh.ARRAY_INDEX] = cp_idx
	var cp_am := ArrayMesh.new()
	cp_am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, cp_arr)
	var cp_mi := MeshInstance3D.new()
	cp_mi.name = "cartpath_0"
	cp_mi.mesh = cp_am
	var cp_sb := StaticBody3D.new()
	cp_sb.name = "cartpath_Static_0"
	cp_sb.add_child(CollisionShape3D.new())

	# Build a fake BunkerLip outer skirt vertex floating 1.5m off terrain
	var lip_arr := []
	lip_arr.resize(Mesh.ARRAY_MAX)
	lip_arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-12, 1.5, 0), Vector3(-11, 1.5, 0), Vector3(-12, 1.5, 1)])
	lip_arr[Mesh.ARRAY_COLOR] = PackedColorArray([Color(1, 0, 0, 1), Color(1, 0, 0, 1), Color(1, 0, 0, 1)])
	var lip_am := ArrayMesh.new()
	lip_am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lip_arr)
	var lip_mi := MeshInstance3D.new()
	lip_mi.name = "BunkerLip_0"
	lip_mi.mesh = lip_am

	scene.add_child(terrain)
	scene.add_child(road_sb)
	scene.add_child(cp_mi)
	scene.add_child(cp_sb)
	scene.add_child(lip_mi)
	root.add_child(scene)

	var stats: Dictionary = CourseDetailEnhancer.conform_course_elements_to_terrain(scene)
	_check(int(stats.get("roads", 0)) == 1, "Must conform adaptive road")
	_check(int(stats.get("cart_paths", 0)) == 1, "Must conform adaptive cart path")
	_check(int(stats.get("bunker_lips", 0)) == 1, "Must conform adaptive bunker lip")

	var tri_info := CourseDetailEnhancer._build_terrain_triangle_lookup(scene)
	_check(bool(tri_info.get("is_tri_grid", false)), "Adaptive terrain must build exact tri grid")

	var c_verts: PackedVector3Array = cp_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cp_buried := 0
	for v in c_verts:
		if v.y - CourseDetailEnhancer._sample_height(v.x, v.z, tri_info) < 0.015:
			cp_buried += 1
	_check(cp_buried == 0, "Zero adaptive cart path vertices may remain buried, got %d" % cp_buried)

	var l_verts: PackedVector3Array = lip_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var lip_ty := CourseDetailEnhancer._sample_height(l_verts[0].x, l_verts[0].z, tri_info)
	_check(absf(l_verts[0].y - (lip_ty - 0.015)) < 0.005,
		"BunkerLip outer skirt must sit at terrain - 0.015m (got %.3f vs %.3f)" % [l_verts[0].y, lip_ty - 0.015])

	scene.queue_free()


func _test_osm_road_cross_section_and_clearances() -> void:
	print("\n--- TEST 4: OsmMapLoader BuildRoadNetworkForTest includes mid columns & clearances ---")
	var loader_script = load("res://Courses/OsmMapLoader.cs")
	var loader: Node = loader_script.new()
	root.add_child(loader)
	var rd_root := Node3D.new()
	root.add_child(rd_root)
	var rd_a := PackedVector2Array([Vector2(-25, 0), Vector2(25, 0)])
	loader.call("BuildRoadNetworkForTest", rd_root, [rd_a], 4.5)
	var rd_mi := rd_root.get_node_or_null("road_Static_0/road_Mesh_0") as MeshInstance3D
	_check(rd_mi != null and rd_mi.mesh != null, "road_Mesh_0 must exist")
	if rd_mi != null and rd_mi.mesh != null:
		var uvs: PackedVector2Array = rd_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		var found_mid := false
		for uv in uvs:
			if absf(absf(uv.x) - 2.25) < 0.05:
				found_mid = true
				break
		_check(found_mid, "Wide road mesh must include intermediate mid-lane vertices (uv.x = +/- halfW/2)")
	rd_root.queue_free()
	loader.queue_free()
