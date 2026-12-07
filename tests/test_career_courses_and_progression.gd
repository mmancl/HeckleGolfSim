extends SceneTree

## Unit tests for WP-02: CareerCourseService & CareerSeasonEngine.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")
const _CareerCourseService = preload("res://Utils/Career/career_course_service.gd")
const _CareerSeasonEngine = preload("res://Utils/Career/career_season_engine.gd")

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Courses & Progression Unit Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_all_tests()


func _run_all_tests() -> void:
	_test_1_blacklist_precached_and_majors()
	_test_2_installed_first_vs_cloud_s2_determinism()
	_test_3_midway_cut_and_tie_splitting()
	_test_4_promotions_relegation_and_owgr()

	print("\n=======================================================")
	print("   ALL CAREER COURSES & PROGRESSION TESTS PASSED!      ")
	print("=======================================================\n")
	quit(1 if _failed else 0)


func _test_1_blacklist_precached_and_majors() -> void:
	print("\n--- Test 1: Blacklist, Pre-Cached Guarantee & Majors (CH5, CH6) ---")
	_check(_CareerCourseService.is_forbidden_course_title_or_slug("Airways"), "Airways must be forbidden")
	_check(_CareerCourseService.is_forbidden_course_title_or_slug("DragonFly"), "DragonFly must be forbidden")
	_check(not _CareerCourseService.is_forbidden_course_title_or_slug("Pinehurst No. 2"), "Pinehurst No. 2 must be allowed")

	var pools: Dictionary = _CareerCourseService.load_precached_catalog_pools(18)
	_check(pools["amateur"].size() > 50, "Expected >50 pre-cached amateur courses")
	_check(pools["pro"].size() > 20, "Expected >20 pre-cached pro courses")

	var seed_str := "7194028491038472915"
	var pro_defs: Array[Dictionary] = _CareerSeasonEngine.build_season_template(_CareerConstants.LEAGUE_PRO, 1, "standard")
	var pro_courses: Array[Dictionary] = _CareerCourseService.select_season_courses(
		seed_str, 1, _CareerConstants.LEAGUE_PRO, pro_defs, false, true, 18
	)
	_check(pro_courses.size() == pro_defs.size(), "Course count must match Pro event count")

	var seen_keys := {}
	for i in range(pro_courses.size()):
		var c := pro_courses[i]
		_check(bool(c.get("is_cached", false)), "All selected catalog courses must be pre-cached (CH6)")
		_check(not _CareerCourseService.is_forbidden_course_title_or_slug(str(c.get("title", ""))), "No forbidden course allowed")
		_check(not c.get("backup_course", {}).is_empty(), "Every slot must have backup_course (CH9)")
		var ck := str(c.get("course_key", ""))
		_check(not seen_keys.has(ck), "No duplicate courses within same season")
		seen_keys[ck] = true
		if str(pro_defs[i].get("event_type", "")) == _CareerConstants.EVENT_MAJOR:
			var m_idx := int(pro_defs[i].get("major_index", 0))
			var pool_names: Array = _CareerCourseService.MAJOR_ROTATION_POOLS[m_idx]
			_check(str(c.get("title", "")) in pool_names, "Major %d course must come from MAJOR_ROTATION_POOLS" % m_idx)
	print("Blacklist, pre-cached catalog & Major rotation OK.")


func _test_2_installed_first_vs_cloud_s2_determinism() -> void:
	print("\n--- Test 2: Installed-First Priority & Cloud S2+ Determinism (CH7, CH8) ---")
	var seed_str := "5194028491038472915"
	var am_defs: Array[Dictionary] = _CareerSeasonEngine.build_season_template(_CareerConstants.LEAGUE_AMATEUR, 1, "standard")
	var fake_installed: Array[Dictionary] = [{
		"course_key": "pebble_creek_golf_club@41.0000,-87.0000",
		"title": "Pebble Creek Golf Club",
		"lat": 41.0,
		"lon": -87.0,
		"location": "Installed",
		"hole_count": 18,
		"is_pga_tour": false,
		"is_cached": true,
	}]

	var s1_client_a: Array[Dictionary] = _CareerCourseService.select_season_courses(
		seed_str, 1, _CareerConstants.LEAGUE_AMATEUR, am_defs, true, false, 18, fake_installed
	)
	_check(str(s1_client_a[0].get("course_key", "")) == str(fake_installed[0]["course_key"]), "Installed-first must pick installed course in Solo S1")

	# Cloud S2+ ignores different local disks on Client A vs Client B (Hole CH8)
	var am_defs_s2: Array[Dictionary] = _CareerSeasonEngine.build_season_template(_CareerConstants.LEAGUE_AMATEUR, 2, "standard")
	var s2_client_a: Array[Dictionary] = _CareerCourseService.select_season_courses(
		seed_str, 2, _CareerConstants.LEAGUE_AMATEUR, am_defs_s2, true, true, 18, fake_installed
	)
	var s2_client_b: Array[Dictionary] = _CareerCourseService.select_season_courses(
		seed_str, 2, _CareerConstants.LEAGUE_AMATEUR, am_defs_s2, true, true, 18, []
	)
	_check(s2_client_a.size() == s2_client_b.size(), "Cloud S2 sizes must match")
	for i in range(s2_client_a.size()):
		_check(str(s2_client_a[i].get("course_key", "")) == str(s2_client_b[i].get("course_key", "")), "Cloud S2+ courses must be 100% identical across clients")
	print("Installed-first & Cloud S2+ determinism OK.")


func _test_3_midway_cut_and_tie_splitting() -> void:
	print("\n--- Test 3: Midway Cut (Top N & Ties) & Tie-Splitting Math (CH14, CH15) ---")
	var entries: Array[Dictionary] = []
	# 27 golfers below +1, 8 golfers tied at +1 (28th..35th), 5 golfers at +3
	for i in range(27):
		entries.append({"entity_id": "G_%02d" % i, "to_par": -5 + int(i / 5), "is_human": false})
	for i in range(27, 35):
		entries.append({"entity_id": "G_%02d" % i, "to_par": 1, "is_human": (i == 34)})
	for i in range(35, 40):
		entries.append({"entity_id": "G_%02d" % i, "to_par": 3, "is_human": false})

	var cut_res := _CareerSeasonEngine.apply_midway_cut(entries, 30)
	_check(int(cut_res["cut_score_to_par"]) == 1, "Cut score should be +1")
	_check(int(cut_res["made_cut_count"]) == 35, "All 35 golfers at <= +1 must make Top-30 & ties cut (CH15)")

	# Tie-splitting for 2-way tie at 1st (500 + 300) / 2 = 400.0 * 1.5 = 600.0
	var pts_in: Array[Dictionary] = [
		{"entity_id": "H1", "to_par": -8, "made_cut": true, "is_human": true},
		{"entity_id": "A1", "to_par": -8, "made_cut": true, "is_human": false},
		{"entity_id": "A2", "to_par": -6, "made_cut": true, "is_human": false},
		{"entity_id": "A3", "to_par": 4, "made_cut": false, "is_human": false},
	]
	var pts_out := _CareerSeasonEngine.calculate_event_points(pts_in, 1.5)
	_check(is_equal_approx(float(pts_out[0]["points_awarded"]), 600.0), "2-way 1st tie at 1.5x should award 600.0 pts")
	_check(is_equal_approx(float(pts_out[1]["points_awarded"]), 600.0), "Tied co-leader should also award 600.0 pts")
	_check(is_equal_approx(float(pts_out[2]["points_awarded"]), 285.0), "3rd place at 1.5x (190*1.5) should award 285.0 pts")
	_check(is_equal_approx(float(pts_out[3]["points_awarded"]), 0.0), "Missed cut must award 0.0 pts (CH14)")
	print("Midway cut & tie-splitting math OK.")


func _test_4_promotions_relegation_and_owgr() -> void:
	print("\n--- Test 4: Promotions, Relegation, Q-School, AI Turnover & OWGR ---")
	var am_promo := _CareerSeasonEngine.evaluate_season_end_transition(_CareerConstants.LEAGUE_AMATEUR, 12)
	_check(str(am_promo["next_league"]) == _CareerConstants.LEAGUE_SEMI_PRO, "Amateur Top 15 promotes to Semi-Pro")

	var sp_grad := _CareerSeasonEngine.evaluate_season_end_transition(_CareerConstants.LEAGUE_SEMI_PRO, 8, 20)
	_check(str(sp_grad["next_league"]) == _CareerConstants.LEAGUE_PRO, "Semi-Pro Top 10 graduates to Pro")

	var sp_steal := _CareerSeasonEngine.evaluate_season_end_transition(_CareerConstants.LEAGUE_SEMI_PRO, 32, 4)
	_check(str(sp_steal["next_league"]) == _CareerConstants.LEAGUE_PRO, "Semi-Pro Finale Top 5 steals Pro card")

	var pro_bubble := _CareerSeasonEngine.evaluate_season_end_transition(_CareerConstants.LEAGUE_PRO, 55)
	_check(bool(pro_bubble["requires_qschool"]), "Pro 51..60 enters Q-School")

	var pro_releg := _CareerSeasonEngine.evaluate_season_end_transition(_CareerConstants.LEAGUE_PRO, 65)
	_check(str(pro_releg["next_league"]) == _CareerConstants.LEAGUE_SEMI_PRO, "Pro 61+ relegates to Semi-Pro")

	var owgr_low := _CareerSeasonEngine.compute_owgr_points_from_history([5.0, 5.0])
	var owgr_high := _CareerSeasonEngine.compute_owgr_points_from_history([50.0, 60.0, 100.0])
	_check(owgr_high > owgr_low, "OWGR points must increase monotonically with stronger finishes")

	var roster := _CareerGolferGenerator.generate_base_roster("123456789")
	var delta := _CareerSeasonEngine.apply_offseason_ai_turnover(roster, {}, {})
	_check(not delta.is_empty(), "Off-season AI turnover must swap Pro/Semi-Pro/Amateur AI rosters")
	print("Promotions, relegation, Q-School, turnover & OWGR OK.")
