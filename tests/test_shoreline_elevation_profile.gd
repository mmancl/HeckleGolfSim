extends SceneTree

const CourseDetailEnhancerScript = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")
const HighFidelityGrassScript = preload("res://HighFidelity/Foliage/high_fidelity_grass.gd")

func _init() -> void:
	print("=======================================================")
	print("TEST: Shoreline Elevation Following & Water Exclusion")
	print("=======================================================")

	# 1. Test sloped shoreline: water at Y = -2.0, terrain rises from -2.0 to +4.0 as distance from water increases
	var scene_root := Node3D.new()
	scene_root.name = "TestShorelineScene"
	root.add_child(scene_root)

	var water_body := StaticBody3D.new()
	water_body.name = "water_Static_500"
	water_body.set_meta("is_water", true)
	var water_pts := PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(40.0, 0.0),
		Vector2(40.0, 40.0),
		Vector2(0.0, 40.0)
	])
	water_body.set_meta("water_points", water_pts)

	var col_shape := CollisionShape3D.new()
	var concave := ConcavePolygonShape3D.new()
	var faces := PackedVector3Array([
		Vector3(0.0, -2.0, 0.0), Vector3(40.0, -2.0, 0.0), Vector3(40.0, -2.0, 40.0),
		Vector3(0.0, -2.0, 0.0), Vector3(40.0, -2.0, 40.0), Vector3(0.0, -2.0, 40.0)
	])
	concave.set_faces(faces)
	col_shape.shape = concave
	water_body.add_child(col_shape)
	scene_root.add_child(water_body)

	# Terrain height grid: slope rising away from the water edge (Y = -2.0 at edge, rising up to +3.0)
	var height_info := {
		"min_x": -60.0, "max_x": 60.0,
		"min_z": -60.0, "max_z": 60.0,
		"avg_edge_y": 0.0,
		"cell_size": 2.0,
		"grid": {}
	}
	for gx in range(-30, 30):
		for gz in range(-30, 30):
			var wx := float(gx) * 2.0
			var wz := float(gz) * 2.0
			# Distance outside the [0..40]x[0..40] square
			var dx := maxf(0.0, maxf(-wx, wx - 40.0))
			var dz := maxf(0.0, maxf(-wz, wz - 40.0))
			var dist := sqrt(dx * dx + dz * dz)
			var y: float
			if dx == 0.0 and dz == 0.0:
				y = -3.5 # Depressed lake basin
			else:
				y = -2.0 + dist * 0.8 # Bank slopes upward by 0.8m per meter away from shore
			height_info["grid"][Vector2i(gx, gz)] = y

	var reed_count := CourseDetailEnhancerScript._build_shoreline_reeds(scene_root, height_info, false)
	assert(reed_count > 0, "Shoreline reeds must be generated")

	var reeds_mmi := scene_root.get_node("ShorelineReedsMultiMesh") as MultiMeshInstance3D
	var mm := reeds_mmi.multimesh
	assert(mm.instance_count == reed_count, "MultiMesh count must match")

	# Verify:
	# 1. No instance is below water level (-2.0)
	# 2. Instances vary in elevation as they climb the slope (not a flat plane!)
	var min_y := 99999.0
	var max_y := -99999.0
	var y_values: Array[float] = []
	var has_buf := mm.buffer.size() >= mm.instance_count * 16
	for i in range(mm.instance_count):
		var y: float
		if has_buf:
			y = mm.buffer[i * 16 + 7]
		else:
			y = mm.get_instance_transform(i).origin.y
		if y < min_y: min_y = y
		if y > max_y: max_y = y
		y_values.append(y)
		assert(y >= -2.15, "Reed instance %d at Y=%f must never be submerged below basin limit (-2.15)" % [i, y])

	print("  PASS: All %d reeds are securely grounded (min Y: %f >= -2.15)." % [reed_count, min_y])
	print("  PASS: Reed elevation spans [%.2f .. %.2f] (elevation delta: %.2fm), following terrain slope." % [min_y, max_y, max_y - min_y])
	assert(max_y - min_y > 0.3, "Reeds must follow bank slope and not be a flat plane (expected elevation delta > 0.3m, got %.2fm)" % [max_y - min_y])

	# 2. Test HighFidelityGrass water hazard exclusion
	var grass := HighFidelityGrassScript.new()
	scene_root.add_child(grass)
	grass.setup(scene_root)

	assert(grass.get("_water_polys").size() == 1, "HighFidelityGrass must detect water hazard polygon")
	assert(grass.call("_is_in_bunker_or_hazard", 20.0, 20.0) == true, "Center of water pond (20, 20) must be detected as hazard")
	assert(grass.call("_is_in_bunker_or_hazard", -10.0, -10.0) == false, "Dry land (-10, -10) must not be hazard")
	print("  PASS: HighFidelityGrass accurately detects water hazards and excludes grass in ponds.")

	# 3. Test cart path and bridge exclusion for shoreline reeds
	var bridge_scene := Node3D.new()
	bridge_scene.name = "TestBridgeShorelineScene"
	root.add_child(bridge_scene)

	var bridge_water := StaticBody3D.new()
	bridge_water.name = "water_Static_bridge_test"
	bridge_water.set_meta("is_water", true)
	bridge_water.set_meta("water_points", water_pts)
	var b_col := CollisionShape3D.new()
	var b_concave := ConcavePolygonShape3D.new()
	b_concave.set_faces(faces)
	b_col.shape = b_concave
	bridge_water.add_child(b_col)
	bridge_scene.add_child(bridge_water)

	# Add a cart path polyline cutting across the shoreline at x=20, running from y=-10 to y=50
	var path_line := PackedVector2Array([
		Vector2(20.0, -10.0),
		Vector2(20.0, 50.0)
	])
	bridge_scene.set_meta("cart_path_polylines", [path_line])

	var bridge_reeds_count := CourseDetailEnhancerScript._build_shoreline_reeds(bridge_scene, height_info, false)
	assert(bridge_reeds_count > 0, "Shoreline reeds must generate on bridge scene")
	assert(bridge_reeds_count < reed_count, "Reeds intersecting the cart path must be excluded (count with path %d < count without %d)" % [bridge_reeds_count, reed_count])

	var bridge_mmi := bridge_scene.get_node("ShorelineReedsMultiMesh") as MultiMeshInstance3D
	var b_mm := bridge_mmi.multimesh
	var b_has_buf := b_mm.buffer.size() >= b_mm.instance_count * 16
	for i in range(b_mm.instance_count):
		var rx: float = b_mm.buffer[i * 16 + 3] if b_has_buf else b_mm.get_instance_transform(i).origin.x
		var rz: float = b_mm.buffer[i * 16 + 11] if b_has_buf else b_mm.get_instance_transform(i).origin.z
		# Path is at X=20 with 1.95m buffer
		var dist_to_path := absf(rx - 20.0)
		assert(dist_to_path >= 1.95, "Reed %d at (%.2f, %.2f) is within %.2fm of path line (must be >= 1.95m clearance)" % [i, rx, rz, dist_to_path])

	print("  PASS: Shoreline reeds strictly excluded from cart paths and bridge crossings (all %d reeds >= 1.95m clearance)." % bridge_reeds_count)
	bridge_scene.queue_free()

	# 4. Test tee box & green exclusion when right up against water shoreline
	var tee_scene := Node3D.new()
	tee_scene.name = "TestTeeShorelineScene"
	root.add_child(tee_scene)

	var tee_water := StaticBody3D.new()
	tee_water.name = "water_Static_tee_test"
	tee_water.set_meta("is_water", true)
	tee_water.set_meta("water_points", water_pts)
	var tw_col := CollisionShape3D.new()
	var tw_concave := ConcavePolygonShape3D.new()
	tw_concave.set_faces(faces)
	tw_col.shape = tw_concave
	tee_water.add_child(tw_col)
	tee_scene.add_child(tee_water)

	# Place a tee box (ConcavePolygonShape3D, just like OSM courses) right up against the X=0 edge of the pond:
	# X in [-8.0, 0.0], Z in [10.0, 30.0]
	var tee_body := StaticBody3D.new()
	tee_body.name = "tee_Static_explicit_hole2"
	tee_body.set_meta("surface_type", 0)
	var tee_col := CollisionShape3D.new()
	var tee_concave := ConcavePolygonShape3D.new()
	tee_concave.set_faces(PackedVector3Array([
		Vector3(-8.0, 0.0, 10.0), Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, 30.0),
		Vector3(-8.0, 0.0, 10.0), Vector3(0.0, 0.0, 30.0), Vector3(-8.0, 0.0, 30.0)
	]))
	tee_col.shape = tee_concave
	tee_body.add_child(tee_col)
	tee_scene.add_child(tee_body)

	var tee_reeds_count := CourseDetailEnhancerScript._build_shoreline_reeds(tee_scene, height_info, false)
	assert(tee_reeds_count > 0, "Shoreline reeds must still generate on unmowed banks away from tee box")
	assert(tee_reeds_count < reed_count, "Reeds encroaching on tee box must be excluded (%d < %d)" % [tee_reeds_count, reed_count])

	var tee_mmi := tee_scene.get_node("ShorelineReedsMultiMesh") as MultiMeshInstance3D
	var t_mm := tee_mmi.multimesh
	var t_has_buf := t_mm.buffer.size() >= t_mm.instance_count * 16
	var tee_rect := Rect2(-8.0, 10.0, 8.0, 20.0)
	for i in range(t_mm.instance_count):
		var rx: float = t_mm.buffer[i * 16 + 3] if t_has_buf else t_mm.get_instance_transform(i).origin.x
		var rz: float = t_mm.buffer[i * 16 + 11] if t_has_buf else t_mm.get_instance_transform(i).origin.z
		var clamped_x := clampf(rx, tee_rect.position.x, tee_rect.end.x)
		var clamped_z := clampf(rz, tee_rect.position.y, tee_rect.end.y)
		var dist_to_tee := Vector2(rx, rz).distance_to(Vector2(clamped_x, clamped_z))
		assert(dist_to_tee >= CourseDetailEnhancerScript.REED_TEE_CLEARANCE_M - 0.01, "Reed %d at (%.2f, %.2f) encroaches within %.2fm of tee box (must be >= %.2fm)" % [i, rx, rz, dist_to_tee, CourseDetailEnhancerScript.REED_TEE_CLEARANCE_M])
	assert(int(tee_mmi.get_meta("reeds_version", 0)) == CourseDetailEnhancerScript.CURRENT_REEDS_VERSION, "Freshly built reeds must be tagged with CURRENT_REEDS_VERSION")
	print("  PASS: Shoreline reeds strictly excluded from tee box adjacent to water (all %d reeds >= %.2fm clearance)." % [tee_reeds_count, CourseDetailEnhancerScript.REED_TEE_CLEARANCE_M])
	tee_scene.queue_free()

	# 5. Test in-place pruning of previously baked v3 reeds when a tee box is present
	var prune_scene := Node3D.new()
	prune_scene.name = "TestPruneBakedReedsScene"
	root.add_child(prune_scene)
	var prune_water := StaticBody3D.new()
	prune_water.name = "water_Static_prune_test"
	prune_water.set_meta("is_water", true)
	prune_water.set_meta("water_points", water_pts)
	var pw_col := CollisionShape3D.new()
	var pw_concave := ConcavePolygonShape3D.new()
	pw_concave.set_faces(faces)
	pw_col.shape = pw_concave
	prune_water.add_child(pw_col)
	prune_scene.add_child(prune_water)

	# Build reeds BEFORE adding tee box (simulates legacy v3 baked course)
	var initial_baked_count := CourseDetailEnhancerScript._build_shoreline_reeds(prune_scene, height_info, false)
	var baked_mmi := prune_scene.get_node("ShorelineReedsMultiMesh") as MultiMeshInstance3D
	baked_mmi.set_meta("reeds_version", 3)

	# Now add the tee box and run prune_shoreline_reeds_on_playable_surfaces
	var prune_tee := StaticBody3D.new()
	prune_tee.name = "tee_Static_explicit_baked"
	prune_tee.set_meta("surface_type", 0)
	var pt_col := CollisionShape3D.new()
	var pt_concave := ConcavePolygonShape3D.new()
	pt_concave.set_faces(PackedVector3Array([
		Vector3(-8.0, 0.0, 10.0), Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, 30.0),
		Vector3(-8.0, 0.0, 10.0), Vector3(0.0, 0.0, 30.0), Vector3(-8.0, 0.0, 30.0)
	]))
	pt_col.shape = pt_concave
	prune_tee.add_child(pt_col)
	prune_scene.add_child(prune_tee)

	var pruned := CourseDetailEnhancerScript.prune_shoreline_reeds_on_playable_surfaces(prune_scene)
	assert(pruned > 0, "Pruning legacy v3 reeds must remove encroaching tee-box reeds (pruned=%d)" % pruned)
	assert(baked_mmi.multimesh.instance_count == initial_baked_count - pruned, "MultiMesh instance_count must reflect pruned count")
	assert(int(baked_mmi.get_meta("reeds_version", 0)) == CourseDetailEnhancerScript.CURRENT_REEDS_VERSION, "Pruned reeds must be upgraded to CURRENT_REEDS_VERSION")
	assert(CourseDetailEnhancerScript.prune_shoreline_reeds_on_playable_surfaces(prune_scene) == 0, "Subsequent prune call must be a no-op once upgraded")
	print("  PASS: Legacy v3 baked reeds pruned cleanly on load (%d removed, %d remaining)." % [pruned, baked_mmi.multimesh.instance_count])
	prune_scene.queue_free()

	scene_root.queue_free()
	print("=======================================================")
	print("ALL SHORELINE PROFILE & WATER EXCLUSION TESTS PASSED! 🎉")
	print("=======================================================")
	quit(0)
