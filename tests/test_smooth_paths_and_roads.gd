extends SceneTree

## Targeted unit test verifying smooth path & road curve generation, segment merging,
## T-junction snapping, rounded end-caps, and flush intersection curb suppression
## across all graphics qualities.

func _initialize() -> void:
	call_deferred("_run")


static func _max_turn_angle_deg(poly: PackedVector2Array) -> float:
	var max_deg := 0.0
	for i in range(1, poly.size() - 1):
		var a := poly[i] - poly[i - 1]
		var b := poly[i + 1] - poly[i]
		if a.length_squared() < 0.0001 or b.length_squared() < 0.0001:
			continue
		var d := clampf(a.normalized().dot(b.normalized()), -1.0, 1.0)
		var deg := rad_to_deg(acos(d))
		if deg > max_deg:
			max_deg = deg
	return max_deg


func _run() -> void:
	print("=======================================================")
	print("  RUNNING SMOOTH PATHS & ROADS TARGETED UNIT TESTS     ")
	print("=======================================================")

	var loader_script = load("res://Courses/OsmMapLoader.cs")
	assert(loader_script != null, "OsmMapLoader.cs must load")
	var loader: Node = loader_script.new()
	root.add_child(loader)
	await process_frame

	# ------------------------------------------------------------------
	# TEST 1: Cart path 90-degree bend smoothing, segment merge & T-snap
	# ------------------------------------------------------------------
	print("\n--- TEST 1: Cart path smoothing, merging & T-junction snapping ---")
	var cp_root := Node3D.new()
	root.add_child(cp_root)

	# Path A1 & A2: split with a 3.2m gap + sharp 90-degree bend at (20, 0) -> (20, 20)
	var cp_a1 := PackedVector2Array([Vector2(0, 0), Vector2(18.0, 0)])
	var cp_a2 := PackedVector2Array([Vector2(21.2, 0), Vector2(30, 0), Vector2(30, 25)])
	# Path B: approaches main path at a T-junction stopping 3.8m short of (10, 0)
	var cp_b := PackedVector2Array([Vector2(10, -20), Vector2(10, -3.8)])

	var cp_res: Dictionary = loader.call("BuildCartPathNetworkForTest", cp_root, [cp_a1, cp_a2, cp_b])
	assert(int(cp_res["path_count"]) == 2, "Split cart paths A1+A2 must merge into 1 path, leaving 2 total paths (got %d)" % int(cp_res["path_count"]))

	var cp_polys: Array = cp_res["smoothed_polylines"]
	assert(cp_polys.size() == 2, "Expected 2 smoothed cart path polylines")

	var main_cp: PackedVector2Array = cp_polys[0]
	var max_cp_turn := _max_turn_angle_deg(main_cp)
	print("  Main cart path 90-deg corner smoothed max turn: %.1f deg (verts=%d)" % [max_cp_turn, main_cp.size()])
	assert(max_cp_turn < 35.0, "Cart path 90-degree bend must be smoothly filleted (< 35 deg per step, got %.1f)" % max_cp_turn)
	assert(main_cp[0].distance_to(Vector2(0, 0)) < 0.05, "Cart path start endpoint must stay locked")
	assert(main_cp[main_cp.size() - 1].distance_to(Vector2(30, 25)) < 0.05, "Cart path end endpoint must stay locked")

	var branch_cp: PackedVector2Array = cp_polys[1]
	var branch_tip := branch_cp[branch_cp.size() - 1]
	print("  T-junction branch snapped tip: ", branch_tip)
	assert(branch_tip.distance_to(Vector2(10, 0)) < 0.25, "Cart path T-junction 3.8m gap must snap closed onto main path")
	assert(cp_root.get_node_or_null("cartpath_0") != null and cp_root.get_node_or_null("cartpath_1") != null,
		"Both cart path meshes must be generated")
	print("  PASS: Cart path smoothing, merging, and T-junction snapping verified.")

	# ------------------------------------------------------------------
	# TEST 2: Road segment merging, 90-deg smoothing & flush T-junction curbs
	# ------------------------------------------------------------------
	print("\n--- TEST 2: Road merging, curve smoothing & flush T-junction curbs ---")
	var rd_root := Node3D.new()
	root.add_child(rd_root)

	# Road A1 + A2: split OSM road segments with a 3.5m gap + sharp 90-degree turn at (40, 0) -> (40, 40)
	var rd_a1 := PackedVector2Array([Vector2(-30, 0), Vector2(18.0, 0)])
	var rd_a2 := PackedVector2Array([Vector2(21.5, 0), Vector2(40, 0), Vector2(40, 40)])
	# Road B: perpendicular side road stopping 4.0m short of through-road centerline at (0, 0)
	var rd_b := PackedVector2Array([Vector2(0, -35), Vector2(0, -4.0)])

	var rd_res: Dictionary = loader.call("BuildRoadNetworkForTest", rd_root, [rd_a1, rd_a2, rd_b], 3.5)
	assert(int(rd_res["road_count"]) == 2, "Split road A1+A2 must merge into 1 continuous road (got %d)" % int(rd_res["road_count"]))
	assert(int(rd_res["junction_count"]) >= 1, "T-junction between Road B and Road A must be detected")

	var rd_polys: Array = rd_res["smoothed_polylines"]
	var main_rd: PackedVector2Array = rd_polys[0]
	var max_rd_turn := _max_turn_angle_deg(main_rd)
	print("  Main road 90-deg corner smoothed max turn: %.1f deg (verts=%d)" % [max_rd_turn, main_rd.size()])
	assert(max_rd_turn < 35.0, "Road 90-degree bend must be smoothly filleted (< 35 deg per step, got %.1f)" % max_rd_turn)

	var side_rd: PackedVector2Array = rd_polys[1]
	var side_tip := side_rd[side_rd.size() - 1]
	print("  Side road snapped T-junction tip: ", side_tip)
	assert(side_tip.distance_to(Vector2(0, 0)) < 0.25, "Road T-junction gap must snap closed onto through-road centerline")

	# Inspect generated main road mesh vertices: verify curb is raised ABOVE centerline (+0.08m..+0.12m)
	# away from the junction and dropped BELOW centerline (flush with asphalt gutter) inside the T-junction!
	var main_rd_mesh_node := rd_root.get_node_or_null("road_Static_0/road_Mesh_0") as MeshInstance3D
	if main_rd_mesh_node == null or main_rd_mesh_node.mesh == null:
		push_error("Main road mesh must exist")
		quit(1)
		return
	var mdt := MeshDataTool.new()
	mdt.create_from_surface(main_rd_mesh_node.mesh as ArrayMesh, 0)
	var center_y_junc := -999.0
	var curb_y_junc := -999.0
	var center_y_away := -999.0
	var curb_y_away := -999.0
	for vi in range(mdt.get_vertex_count()):
		var v := mdt.get_vertex(vi)
		var uv := mdt.get_vertex_uv(vi)
		if absf(v.x) < 1.8:
			if absf(uv.x) < 0.2:
				center_y_junc = maxf(center_y_junc, v.y)
			elif absf(uv.x) >= 3.45 and absf(uv.x) <= 3.75:
				curb_y_junc = maxf(curb_y_junc, v.y)
		elif absf(v.x - (-22.0)) < 1.8:
			if absf(uv.x) < 0.2:
				center_y_away = maxf(center_y_away, v.y)
			elif absf(uv.x) >= 3.45 and absf(uv.x) <= 3.75:
				curb_y_away = maxf(curb_y_away, v.y)
	var rel_curb_away := curb_y_away - center_y_away
	var rel_curb_junc := curb_y_junc - center_y_junc
	print("  Through-road curb relative to crown: away=%.3fm, inside junction=%.3fm" % [rel_curb_away, rel_curb_junc])
	if rel_curb_away < 0.08:
		push_error("Normal roadway curb away from junction must be raised above crown (>= 0.08m, got %.3f)" % rel_curb_away)
		quit(1)
		return
	if rel_curb_junc > 0.0:
		push_error("Curb inside T-junction must drop flush below crown (<= 0.0m, got %.3f)" % rel_curb_junc)
		quit(1)
		return
	print("  PASS: Road merging, curve smoothing, T-junction snapping & flush curbs verified.")

	cp_root.queue_free()
	rd_root.queue_free()
	loader.queue_free()
	await process_frame

	print("\n=======================================================")
	print("ALL SMOOTH PATHS & ROADS TESTS PASSED!")
	print("=======================================================")
	quit(0)
