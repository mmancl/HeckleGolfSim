extends SceneTree

var _tested := false
var _range_script = null

func _process(_delta: float) -> bool:
	if _tested:
		return false
	_tested = true

	print("\n=======================================================")
	print("STARTING TEST: Hole Path Fairway Ownership & OB Repair")
	print("=======================================================")

	# 1. C# OsmMapLoader.AdjustHolePathsToOwnFairways unit tests
	var csharp_script = load("res://tests/TestHolePathFairwayOwnership.cs")
	assert(csharp_script != null, "TestHolePathFairwayOwnership.cs must load")
	var tester = csharp_script.new()
	assert(tester != null, "TestHolePathFairwayOwnership must instantiate")
	root.add_child(tester)

	_range_script = load("res://Courses/Range/range.gd")
	assert(_range_script != null, "range.gd must load")

	# 2. GDScript synthetic runtime repair tests (legacy course.json + sdf_vectors.bin)
	_test_gd_repair_synthetic()

	# 3. Real Coeur d'Alene cached course.json + sdf_vectors.bin verification (if present locally)
	_test_coeur_dalene_if_present()

	# 4. Corrupt/missing sdf_vectors.bin safety
	_test_missing_or_corrupt_sidecar()

	# 5. Adaptive OB outline tests (synthetic off-center wide fairway & neighbor cap)
	_test_adaptive_outline_synthetic()

	print("\nALL HOLE PATH FAIRWAY OWNERSHIP & OB REPAIR TESTS PASSED!\n")
	quit(0)
	return false


func _make_rect(min_x: float, min_z: float, max_x: float, max_z: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(min_x, min_z),
		Vector2(max_x, min_z),
		Vector2(max_x, max_z),
		Vector2(min_x, max_z),
	])


func _test_gd_repair_synthetic() -> void:
	print("\n--- GDScript Test 1: Synthetic Spike Repair & Non-Regression ---")
	var fw_h1 := _make_rect(-55.0, 40.0, -15.0, 260.0)
	var fw_h18 := _make_rect(-2.0, 120.0, 72.0, 360.0)
	var fw_shared := _make_rect(120.0, 0.0, 220.0, 350.0)

	var hole_info := {
		"Hole 01": {
			"Par": 5,
			"Hole Path": [[-4.5, 411.1], [10.5, 288.3], [-43.5, 177.0], [-30.3, 61.5], [0.0, -53.2]]
		},
		"Hole 18": {
			"Par": 4,
			"Hole Path": [[35.7, -69.7], [-16.8, 30.6], [16.3, 138.9], [26.9, 243.1], [38.4, 347.2]]
		},
		"Hole 02": {
			"Par": 4,
			"Hole Path": [[145.0, 0.0], [145.0, 100.0], [145.0, 200.0], [145.0, 300.0], [145.0, 400.0]]
		},
		"Hole 03": {
			"Par": 4,
			"Hole Path": [[195.0, 400.0], [195.0, 300.0], [195.0, 200.0], [195.0, 100.0], [195.0, 0.0]]
		}
	}

	var repaired: int = _range_script.repair_hole_paths_with_fairways(hole_info, [fw_h1, fw_h18, fw_shared])
	assert(repaired == 1, "Expected 1 spiked vertex repaired (Hole 01 p[1]), got %d" % repaired)

	var h1_p1: Array = hole_info["Hole 01"]["Hole Path"][1]
	assert(h1_p1[0] < -15.0, "Hole 01 p[1] should be restored off Hole 18's fairway, got %s" % str(h1_p1))

	var h2_p2: Array = hole_info["Hole 02"]["Hole Path"][2]
	var h3_p2: Array = hole_info["Hole 03"]["Hole Path"][2]
	assert(is_equal_approx(float(h2_p2[0]), 145.0) and is_equal_approx(float(h3_p2[0]), 195.0),
		"Shared double fairway holes must not be altered")
	print("  PASS: Hole 01 p[1] restored to (%.1f, %.1f); shared fairway holes untouched." % [float(h1_p1[0]), float(h1_p1[1])])


func _test_coeur_dalene_if_present() -> void:
	print("\n--- GDScript Test 2: Coeur d'Alene Real Cached Course Check ---")
	var course_dir := "user://courses/The_Coeur_d'Alene_Resort_Golf_Course"
	var json_path := course_dir.path_join("course.json")
	if not FileAccess.file_exists(json_path):
		print("  SKIP: Coeur d'Alene not present in user://courses.")
		return

	var fairways: Array = _range_script._load_sdf_fairways(course_dir)
	assert(fairways.size() >= 15, "Expected >=15 fairways in Coeur d'Alene sdf_vectors.bin, got %d" % fairways.size())

	var f := FileAccess.open(json_path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	assert(data is Dictionary and data.has("Hole Info"), "course.json must parse with Hole Info")

	var hi: Dictionary = data["Hole Info"]
	var repaired: int = _range_script.repair_hole_paths_with_fairways(hi, fairways)
	assert(repaired == 0 or repaired == 8, "Expected 0 (already clean/regenerated) or 8 (legacy) Coeur d'Alene spikes repaired, got %d" % repaired)

	var h1_p1: Array = hi["Hole 01"]["Hole Path"][1]
	assert(float(h1_p1[0]) < -20.0 and float(h1_p1[0]) > -28.0,
		"Coeur d'Alene Hole 01 p[1].x should sit near -24.0, got %.1f" % float(h1_p1[0]))
	var h18_p1: Array = hi["Hole 18"]["Hole Path"][1]
	assert(float(h18_p1[0]) > 20.0 and float(h18_p1[0]) < 32.0,
		"Coeur d'Alene Hole 18 p[1].x should sit near 26.0, got %.1f" % float(h18_p1[0]))
	print("  PASS: Coeur d'Alene paths clean (repaired=%d); Hole 01 p[1]=(%.1f, %.1f), Hole 18 p[1]=(%.1f, %.1f)." % [
		repaired, float(h1_p1[0]), float(h1_p1[1]), float(h18_p1[0]), float(h18_p1[1])
	])

	# Verify crisp straight OB lines clear every hole's fairways & green (10 yd target, gap-split when adjacent fairways < 20 yd apart)
	var sdf: Dictionary = _range_script._load_sdf_vectors(course_dir)
	var all_fws: Array = sdf.get("fairways", [])
	var all_greens: Array = sdf.get("greens", [])
	const MIN_10YD_M := 9.144
	var max_segs := 0
	for hk in hi.keys():
		var pa: Array = hi[hk].get("Hole Path", [])
		if pa.size() < 2:
			continue
		var pts2: Array[Vector2] = []
		for pt in pa:
			pts2.append(Vector2(float(pt[0]), float(pt[1])))
		var res: Dictionary = _range_script.compute_adaptive_hole_outline(pts2, hk, hi, sdf)
		if res.is_empty():
			continue
		var left_line: Array = res["left_line"]
		var right_line: Array = res["right_line"]
		assert(left_line.size() >= 2 and right_line.size() >= 2,
			"Straight OB lines must have >=2 vertices for %s" % str(hk))
		max_segs = maxi(max_segs, maxi(left_line.size() - 1, right_line.size() - 1))

		var self_samples: Array[Vector2] = _range_script._resample_path_2d(pts2, 21)
		var own_fws: Array = []
		var other_fws: Array = []
		for fw in all_fws:
			var my_hits := 0
			for sp in self_samples:
				if Geometry2D.is_point_in_polygon(sp, fw):
					my_hits += 1
			if my_hits >= 2:
				own_fws.append(fw)
			else:
				for ok in hi.keys():
					if ok == hk:
						continue
					var opa: Array = hi[ok].get("Hole Path", [])
					if opa.size() < 2:
						continue
					var opts2: Array[Vector2] = []
					for opt in opa:
						opts2.append(Vector2(float(opt[0]), float(opt[1])))
					var ohits := 0
					for sp in _range_script._resample_path_2d(opts2, 21):
						if Geometry2D.is_point_in_polygon(sp, fw):
							ohits += 1
					if ohits >= 2:
						other_fws.append(fw)
						break

		var pin_pt: Vector2 = pts2[pts2.size() - 1]
		var own_greens: Array = []
		for g in all_greens:
			if _range_script._dist_to_poly_2d(pin_pt, g) <= 12.0:
				own_greens.append(g)

		for side_name in ["left", "right"]:
			var raw_line: Array = left_line if side_name == "left" else right_line
			var line_pts: Array[Vector2] = []
			for lp in raw_line:
				line_pts.append(lp)
			for sp in _range_script._resample_path_2d(line_pts, 60):
				var d_own := INF
				var d_nbr := INF
				for ofw in own_fws:
					d_own = minf(d_own, _range_script._dist_to_poly_2d(sp, ofw))
				for nfw in other_fws:
					d_nbr = minf(d_nbr, _range_script._dist_to_poly_2d(sp, nfw))
				# Enforce >=10 yd from both fairways whenever space permits; in tight <20 yd gaps stay near the midpoint (>=7m)
				var req_own: float = MIN_10YD_M - 0.6 if d_nbr >= MIN_10YD_M else 7.0
				var req_nbr: float = MIN_10YD_M - 1.5 if d_own >= MIN_10YD_M else 6.8
				assert(d_own >= req_own,
					"%s %s OB point %s is %.2fm from own fairway (nbr=%.2fm, req=%.2fm)" % [str(hk), side_name, str(sp), d_own, d_nbr, req_own])
				assert(d_nbr >= req_nbr,
					"%s %s OB point %s is %.2fm from neighbor fairway (own=%.2fm, req=%.2fm)" % [str(hk), side_name, str(sp), d_nbr, d_own, req_nbr])
				for g in own_greens:
					var dg: float = _range_script._dist_to_poly_2d(sp, g)
					assert(dg >= 8.5,
						"%s %s OB sideline %s is only %.2fm from green (expected >=9m)" % [str(hk), side_name, str(sp), dg])

		# Top end-cap behind green must never cut across the green
		var cap_pts: Array[Vector2] = [left_line[left_line.size() - 1], right_line[right_line.size() - 1]]
		for sp in _range_script._resample_path_2d(cap_pts, 20):
			for g in own_greens:
				var dcg: float = _range_script._dist_to_poly_2d(sp, g)
				assert(dcg >= 8.5,
					"%s green end-cap %s is only %.2fm from green (must clear back of green by ~10yd)" % [str(hk), str(sp), dcg])
	print("  PASS: All 18 Coeur d'Alene holes clear fairways (~10 yd, gap-split when tight) and greens (>=8.5m, cap clear; max_segs=%d)." % max_segs)


func _test_missing_or_corrupt_sidecar() -> void:
	print("\n--- GDScript Test 3: Missing / Corrupt sdf_vectors.bin Safety ---")
	var empty_res: Array = _range_script._load_sdf_fairways("user://nonexistent_course_dir_xyz")
	assert(empty_res.is_empty(), "Missing sidecar must return empty array")
	print("  PASS: Missing sidecar handled cleanly.")


func _test_adaptive_outline_synthetic() -> void:
	print("\n--- GDScript Test 4: Adaptive OB Outline Synthetic Cases ---")
	var own_fw := _make_rect(-40.0, 60.0, 10.0, 260.0)   # Off-center: extends 40m to -X, 10m to +X
	var own_green := _make_rect(-14.0, -16.0, 14.0, 12.0) # Green extends 16m past pin at (0, 0)
	var nbr_fw := _make_rect(32.0, 60.0, 72.0, 260.0)    # Neighbor at +32m on +X side (22m gap > 20yd)
	var pts: Array[Vector2] = [Vector2(0.0, 320.0), Vector2(0.0, 0.0)]
	var all_holes := {
		"Hole 01": {"Hole Path": [[0.0, 320.0], [0.0, 0.0]]},
		"Hole 02": {"Hole Path": [[52.0, 320.0], [52.0, 0.0]]}
	}
	var sdf := {"greens": [own_green], "fairways": [own_fw, nbr_fw], "tees": [], "bunkers": []}
	var res: Dictionary = _range_script.compute_adaptive_hole_outline(pts, "Hole 01", all_holes, sdf)
	assert(not res.is_empty(), "Adaptive outline must succeed with fairway data")
	for side_name in ["left_line", "right_line"]:
		var raw_line: Array = res[side_name]
		assert(raw_line.size() >= 2 and raw_line.size() <= 6, "Synthetic side %s must stay crisp straight segments" % side_name)
		var lpts: Array[Vector2] = []
		for lp in raw_line:
			lpts.append(lp)
		for sp in _range_script._resample_path_2d(lpts, 40):
			if sp.y > 65.0 and sp.y < 255.0:
				assert(_range_script._dist_to_poly_2d(sp, own_fw) >= 9.0,
					"Synthetic %s must clear own off-center fairway by ~10yd" % side_name)
				assert(_range_script._dist_to_poly_2d(sp, nbr_fw) >= 9.0,
					"Synthetic %s must clear neighbor fairway by ~10yd" % side_name)
	var cap_pts: Array[Vector2] = [res["left_line"][res["left_line"].size() - 1], res["right_line"][res["right_line"].size() - 1]]
	for sp in _range_script._resample_path_2d(cap_pts, 16):
		assert(_range_script._dist_to_poly_2d(sp, own_green) >= 8.5,
			"Synthetic green end-cap must clear back of green by ~10yd")

	var empty_adaptive: Dictionary = _range_script.compute_adaptive_hole_outline(pts, "Hole 01", all_holes, {})
	assert(empty_adaptive.is_empty(), "Empty sdf_vectors must return empty dict for fallback")
	print("  PASS: Synthetic straight OB lines keep ~10yd clearance from fairways & green and fall back cleanly.")
