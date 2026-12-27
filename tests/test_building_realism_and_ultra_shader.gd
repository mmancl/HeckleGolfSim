extends SceneTree

const UltraPackManagerGD = preload("res://Utils/DLC/ultra_pack_manager.gd")

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		printerr("FAIL: ", msg)
		_failures += 1


func _find_first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for c in node.get_children():
		var found := _find_first_mesh_instance(c)
		if found != null:
			return found
	return null


func _make_rect_poly(cx: float, cz: float, hw: float, hd: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(cx - hw, cz - hd),
		Vector2(cx + hw, cz - hd),
		Vector2(cx + hw, cz + hd),
		Vector2(cx - hw, cz + hd),
	])


func _collect_uv2_ids_and_wall_colors(mi: MeshInstance3D) -> Dictionary:
	var ids: Dictionary = {}
	var wall_colors: Dictionary = {}
	if mi == null or mi.mesh == null:
		return {"ids": ids, "wall_colors": wall_colors}
	for s in range(mi.mesh.get_surface_count()):
		var arr: Array = mi.mesh.surface_get_arrays(s)
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2] if arr.size() > Mesh.ARRAY_TEX_UV2 and arr[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		for i in range(uv2.size()):
			var mid := int(round(uv2[i].x * 16.0))
			ids[mid] = int(ids.get(mid, 0)) + 1
			if (mid == 3 or mid == 4 or mid == 5 or mid == 6) and i < cols.size():
				var c := cols[i]
				var key := "%d,%d,%d" % [int(round(c.r * 25.0)), int(round(c.g * 25.0)), int(round(c.b * 25.0))]
				wall_colors[key] = true
	return {"ids": ids, "wall_colors": wall_colors}


func _build_legacy_box_building(name_str: String, group_name: String, world_pos: Vector3, size: Vector3, wall_srgb: Color, roof_srgb: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := size.x * 0.5
	var hy := size.y
	var hz := size.z * 0.5
	# Front quad (two triangles, no UV2 — matching cached Westridge course.scn format)
	var v0 := world_pos + Vector3(-hx, 0.0, hz)
	var v1 := world_pos + Vector3(hx, 0.0, hz)
	var v2 := world_pos + Vector3(hx, hy * 0.75, hz)
	var v3 := world_pos + Vector3(-hx, hy * 0.75, hz)
	st.set_normal(Vector3(0.0, 0.0, 1.0))
	st.set_color(wall_srgb)
	st.add_vertex(v0)
	st.add_vertex(v1)
	st.add_vertex(v2)
	st.add_vertex(v0)
	st.add_vertex(v2)
	st.add_vertex(v3)
	# Flat roof quad
	var r0 := world_pos + Vector3(-hx, hy, -hz)
	var r1 := world_pos + Vector3(hx, hy, -hz)
	var r2 := world_pos + Vector3(hx, hy, hz)
	var r3 := world_pos + Vector3(-hx, hy, hz)
	st.set_normal(Vector3.UP)
	st.set_color(roof_srgb)
	st.add_vertex(r0)
	st.add_vertex(r1)
	st.add_vertex(r2)
	st.add_vertex(r0)
	st.add_vertex(r2)
	st.add_vertex(r3)

	var mi := MeshInstance3D.new()
	mi.name = name_str
	mi.mesh = st.commit()
	mi.add_to_group(group_name)
	var std := StandardMaterial3D.new()
	std.vertex_color_use_as_albedo = true
	std.vertex_color_is_srgb = false
	mi.mesh.surface_set_material(0, std)
	return mi


func _run() -> void:
	print("=== Running Building Realism & Ultra Shader Tests ===")
	UltraPackManagerGD.ensure_mounted_if_present()

	var gs := root.get_node_or_null("/root/GlobalSettings")
	if gs == null:
		var gs_script := load("res://Utils/Settings/global_settings.gd")
		gs = gs_script.new()
		gs.name = "GlobalSettings"
		root.add_child(gs)

	var loader_script = load("res://Courses/OsmMapLoader.cs")
	_check(loader_script != null, "Courses/OsmMapLoader.cs must load cleanly")
	var loader: Node = loader_script.new()
	_check(loader != null, "OsmMapLoader must instantiate")

	var course := Node3D.new()
	course.name = "BuildingRealismCourse"
	root.add_child(course)

	# 1. Spawn diverse houses (1-story ranch/cape, 2-story colonial/craftsman/modern)
	var house_ids_union: Dictionary = {}
	var house_wall_colors: Dictionary = {}
	var house_mis: Array[MeshInstance3D] = []
	for i in range(6):
		var cx := -120.0 + float(i) * 42.0
		var cz := 60.0 + float(i % 2) * 28.0
		var pts := _make_rect_poly(cx, cz, 7.2 + float(i % 3) * 0.9, 5.4 + float(i % 2) * 0.8)
		var tags := {"building": "house" if (i % 2 == 0) else "detached"}
		if i % 3 == 1:
			tags["building:levels"] = "2"
		var h_node: Node3D = loader.SpawnOsmFeatureForTest(course, pts, tags, 10 + i * 7)
		_check(h_node != null, "SpawnOsmFeatureForTest must spawn house %d" % i)
		if h_node != null:
			var mi := _find_first_mesh_instance(h_node)
			_check(mi != null and mi.mesh != null, "House %d must contain a MeshInstance3D" % i)
			if mi != null:
				house_mis.append(mi)
				var info := _collect_uv2_ids_and_wall_colors(mi)
				for k in info["ids"].keys():
					house_ids_union[k] = true
				for c in info["wall_colors"].keys():
					house_wall_colors[c] = true

	print("  House UV2 material IDs observed: ", house_ids_union.keys())
	print("  House distinct wall color buckets: ", house_wall_colors.size())
	_check(house_ids_union.has(1) or house_ids_union.has(2), "Houses must tag pitched roof geometry (MatRoofSlate=1 or MatRoofShingle=2)")
	_check(house_ids_union.has(9), "Houses must tag recessed glass windows (MatWindowGlass=9)")
	_check(house_ids_union.has(12), "Houses must include paneled garage doors (MatGarageDoor=12)")
	_check(house_ids_union.has(13), "Houses must include front entry doors (MatEntryDoor=13)")
	_check(house_wall_colors.size() >= 3, "Houses must exhibit diverse architectural wall palettes")

	# 2. Spawn diverse commercial/office buildings (curtain-wall, brick+limestone, precast)
	var bld_ids_union: Dictionary = {}
	var bld_wall_colors: Dictionary = {}
	var bld_mis: Array[MeshInstance3D] = []
	for j in range(6):
		var bx := -100.0 + float(j) * 52.0
		var bz := -80.0 - float(j % 2) * 35.0
		var pts := _make_rect_poly(bx, bz, 12.0 + float(j % 3) * 3.0, 9.0 + float(j % 2) * 2.5)
		var btags := {"building": "commercial" if (j % 2 == 0) else "office"}
		if j % 2 == 0:
			btags["building:levels"] = "3"
		var b_node: Node3D = loader.SpawnOsmFeatureForTest(course, pts, btags, 100 + j * 11)
		_check(b_node != null, "SpawnOsmFeatureForTest must spawn office/commercial building %d" % j)
		if b_node != null:
			var mi := _find_first_mesh_instance(b_node)
			_check(mi != null and mi.mesh != null, "Commercial building %d must contain a MeshInstance3D" % j)
			if mi != null:
				bld_mis.append(mi)
				var info := _collect_uv2_ids_and_wall_colors(mi)
				for k in info["ids"].keys():
					bld_ids_union[k] = true
				for c in info["wall_colors"].keys():
					bld_wall_colors[c] = true

	print("  Office/Commercial UV2 material IDs observed: ", bld_ids_union.keys())
	print("  Office/Commercial distinct wall color buckets: ", bld_wall_colors.size())
	_check(bld_ids_union.has(9), "Office/commercial buildings must include architectural glazing (MatWindowGlass=9)")
	_check(bld_ids_union.has(14), "Office/commercial buildings must tag flat/parapet membrane roofs (MatFlatRoof=14)")
	_check(bld_ids_union.has(3) or bld_ids_union.has(4) or bld_ids_union.has(6), "Office buildings must use brick/stone/precast cladding IDs (3, 4, or 6)")
	_check(bld_wall_colors.size() >= 2, "Office buildings must exhibit architectural facade variation")

	# 3. Also test legacy/cached meshes WITHOUT UV2 (Westridge course.scn format) + Clubhouse + Hilltop
	var legacy_house := _build_legacy_box_building("house_Mesh_42", "houses", Vector3(685.0, -10.0, 677.0), Vector3(13.0, 6.2, 10.5), Color(0.55, 0.52, 0.48), Color(0.32, 0.28, 0.25))
	var legacy_office := _build_legacy_box_building("building_Mesh_48", "business_buildings", Vector3(741.5, -10.5, 757.8), Vector3(24.0, 9.5, 16.0), Color(0.58, 0.55, 0.52), Color(0.42, 0.42, 0.44))
	var legacy_ch := _build_legacy_box_building("clubhouse_Mesh_0", "clubhouses", Vector3(20.0, 0.0, 15.0), Vector3(28.0, 8.5, 18.0), Color(0.68, 0.65, 0.60), Color(0.28, 0.22, 0.20))
	var hilltop := _build_legacy_box_building("HilltopBuildingChunk_0", "hilltop_buildings", Vector3(520.0, 22.0, -410.0), Vector3(18.0, 11.0, 14.0), Color(0.62, 0.60, 0.56), Color(0.36, 0.36, 0.38))
	course.add_child(legacy_house)
	course.add_child(legacy_office)
	course.add_child(legacy_ch)
	course.add_child(hilltop)

	await process_frame
	MobilePerformance.apply_graphics_quality(course, "Ultra")
	await process_frame

	# Verify Ultra shader and per-instance parameters across both new and legacy meshes
	var expect_kind := func(mi: MeshInstance3D, expected: float, label: String) -> void:
		var mat := mi.material_override as ShaderMaterial
		_check(mat != null and mat.shader != null and mat.shader.resource_path.ends_with("building_ultra.gdshader"),
			"%s must receive building_ultra.gdshader override in Ultra mode" % label)
		var kind_val = mi.get_instance_shader_parameter("inst_bld_kind")
		_check(kind_val != null and is_equal_approx(float(kind_val), expected),
			"%s expected inst_bld_kind=%.1f, got=%s" % [label, expected, str(kind_val)])
		var seed_val = mi.get_instance_shader_parameter("inst_bld_seed")
		_check(seed_val != null and float(seed_val) >= 0.0,
			"%s expected inst_bld_seed >= 0.0, got=%s" % [label, str(seed_val)])
		var sz_val = mi.get_instance_shader_parameter("inst_bld_size")
		_check(sz_val is Vector3 and (sz_val as Vector3).x > 1.0 and (sz_val as Vector3).y > 1.0,
			"%s expected valid inst_bld_size, got=%s" % [label, str(sz_val)])
		if mat != null and FileAccess.file_exists("res://UltraAssets/materials/arch_brick_wall_albedo.png"):
			_check(bool(mat.get_shader_parameter("has_arch_pack")) == true,
				"%s must enable has_arch_pack=true when Ultra arch assets are mounted" % label)

	for i in range(house_mis.size()):
		expect_kind.call(house_mis[i], 1.0, "Spawned house %d" % i)
	for j in range(bld_mis.size()):
		expect_kind.call(bld_mis[j], 2.0, "Spawned office %d" % j)

	expect_kind.call(legacy_house, 1.0, "Legacy house_Mesh_42")
	expect_kind.call(legacy_office, 2.0, "Legacy building_Mesh_48")
	expect_kind.call(legacy_ch, 3.0, "Legacy clubhouse_Mesh_0")
	expect_kind.call(hilltop, 4.0, "HilltopBuildingChunk_0")

	# Verify world-baked legacy buildings at different positions get distinct inst_bld_seed
	var s1 := float(legacy_house.get_instance_shader_parameter("inst_bld_seed"))
	var s2 := float(legacy_office.get_instance_shader_parameter("inst_bld_seed"))
	_check(not is_equal_approx(s1, s2), "World-baked buildings at distinct positions must receive distinct inst_bld_seed values")

	# Verify switching back down to High cleanly restores original material_override
	MobilePerformance.apply_graphics_quality(course, "High")
	await process_frame
	_check(legacy_house.material_override == null, "High mode must restore legacy_house material_override cleanly")
	_check(legacy_office.material_override == null, "High mode must restore legacy_office material_override cleanly")

	course.queue_free()
	await process_frame

	if _failures > 0:
		printerr("BUILDING REALISM TEST FAILED WITH %d ERROR(S)." % _failures)
		quit(1)
		return

	print("ALL BUILDING REALISM & ULTRA SHADER TESTS PASSED!")
	quit(0)
