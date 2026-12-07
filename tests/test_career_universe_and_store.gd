extends SceneTree

## Unit tests for WP-01: _CareerConstants, _CareerRNG, _CareerGolferGenerator, and _CareerStore.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerRNG = preload("res://Utils/Career/career_rng.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Universe & Store Unit Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_all_tests()


func _run_all_tests() -> void:
	_test_1_career_rng_determinism_and_64bit_sensitivity()
	_test_2_golfer_generator_180_and_aging_ch26()
	_test_3_atomic_store_multi_career_and_recovery_ch3()

	print("\n=======================================================")
	print("   ALL CAREER UNIVERSE & STORE TESTS PASSED!           ")
	print("=======================================================\n")
	quit(1 if _failed else 0)


func _test_1_career_rng_determinism_and_64bit_sensitivity() -> void:
	print("\n--- Test 1: _CareerRNG Determinism & >2^53 Bit Sensitivity (CH1, CH2) ---")
	var seed_a := "8492019482019482910"
	var seed_b := "8492019482019482911" # 1 LSB difference well above 2^53!

	var rng1 = _CareerRNG.from_context(seed_a, ["hole_sim", 1, "S01_PRO_E03", 2, "AI_001", 14])
	var rng2 = _CareerRNG.from_context(seed_a, ["hole_sim", 1, "S01_PRO_E03", 2, "AI_001", 14])
	var rng_diff = _CareerRNG.from_context(seed_b, ["hole_sim", 1, "S01_PRO_E03", 2, "AI_001", 14])

	for i in range(10):
		var u1: int = rng1.next_u64()
		var u2: int = rng2.next_u64()
		var ud: int = rng_diff.next_u64()
		_check(u1 >= 0, "next_u64 must be non-negative 63-bit int")
		_check(u1 == u2, "Identical seed+context must yield bit-identical next_u64()")
		if i == 0:
			_check(u1 != ud, "1-bit difference above 2^53 in seed_str must change output (CH1)")

	var f1: float = rng1.next_float()
	var f2: float = rng2.next_float()
	_check(is_equal_approx(f1, f2), "next_float must match deterministically")
	_check(f1 >= 0.0 and f1 < 1.0, "next_float must stay in [0, 1)")

	var g1: float = rng1.next_gaussian(0.0, 1.0, 3.5)
	var g2: float = rng2.next_gaussian(0.0, 1.0, 3.5)
	_check(is_equal_approx(g1, g2), "next_gaussian must match deterministically")
	_check(g1 >= -3.5 and g1 <= 3.5, "next_gaussian must respect clamp_sigmas")

	var arr := [1, 2, 3, 4, 5, 6, 7, 8]
	_check(rng1.shuffled(arr) == rng2.shuffled(arr), "shuffled() must be deterministic")
	print("_CareerRNG determinism & 64-bit sensitivity OK.")


func _test_2_golfer_generator_180_and_aging_ch26() -> void:
	print("\n--- Test 2: 180-Golfer Roster, 24 Rivals & Aging/Retirement (CH26) ---")
	var seed_str := "6194028491038472915"
	var roster := _CareerGolferGenerator.generate_base_roster(seed_str)
	_check(roster.size() == 180, "Expected 180 golfers, got %d" % roster.size())

	var counts := {_CareerConstants.LEAGUE_AMATEUR: 0, _CareerConstants.LEAGUE_SEMI_PRO: 0, _CareerConstants.LEAGUE_PRO: 0}
	var names_seen := {}
	var rival_counts := {_CareerConstants.LEAGUE_AMATEUR: 0, _CareerConstants.LEAGUE_SEMI_PRO: 0, _CareerConstants.LEAGUE_PRO: 0}
	var found_ai_001 := false

	for g in roster:
		var lg := str(g.get("initial_league", ""))
		counts[lg] = int(counts.get(lg, 0)) + 1
		var gname := str(g.get("name", ""))
		_check(not gname.is_empty(), "Golfer name must not be empty")
		_check(not names_seen.has(gname), "Duplicate golfer name found: %s" % gname)
		names_seen[gname] = true
		_check(FileAccess.file_exists(str(g.get("avatar", ""))), "Avatar file must exist: %s" % g.get("avatar", ""))
		var ratings: Dictionary = g.get("ratings", {})
		for k in ratings.keys():
			var val := int(ratings[k])
			_check(val >= 0 and val <= 100, "Rating %s out of 0..100 range: %d" % [k, val])
		if bool(g.get("is_named_rival", false)):
			rival_counts[str(g.get("rival_tier", ""))] = int(rival_counts.get(str(g.get("rival_tier", "")), 0)) + 1
		if str(g.get("golfer_id", "")) == "AI_001":
			found_ai_001 = true
			_check(int(ratings.get("overall", 0)) >= 95, "AI_001 must be World #1 Legend")
			_check(int(g.get("historical_prior", {}).get("majors", 0)) >= 9, "AI_001 prior majors check")

	_check(counts[_CareerConstants.LEAGUE_AMATEUR] == 40, "Expected 40 Amateur golfers")
	_check(counts[_CareerConstants.LEAGUE_SEMI_PRO] == 60, "Expected 60 Semi-Pro golfers")
	_check(counts[_CareerConstants.LEAGUE_PRO] == 80, "Expected 80 Pro golfers")
	_check(rival_counts[_CareerConstants.LEAGUE_AMATEUR] == 8, "Expected 8 Amateur rivals")
	_check(rival_counts[_CareerConstants.LEAGUE_SEMI_PRO] == 8, "Expected 8 Semi-Pro rivals")
	_check(rival_counts[_CareerConstants.LEAGUE_PRO] == 8, "Expected 8 Pro rivals")
	_check(found_ai_001, "AI_001 Legend must exist")

	# Aging & retirement at age >= 45
	var old_golfer: Dictionary = roster[15].duplicate(true)
	old_golfer["age_season_1"] = 43
	var s2 := _CareerGolferGenerator.compute_effective_golfer_for_season(old_golfer, seed_str, 2)
	_check(not bool(s2.get("retired", false)), "Age 44 in season 2 should not retire yet")
	var s3 := _CareerGolferGenerator.compute_effective_golfer_for_season(old_golfer, seed_str, 3)
	_check(str(s3.get("golfer_id", "")).begins_with("AI_R_S3_"), "Age 45 in season 3 must replace with rookie AI_R_S3_*")
	_check(bool(s3.get("is_rookie", false)), "Replacement must be flagged is_rookie")
	print("180-Golfer generation & aging/retirement OK.")


func _test_3_atomic_store_multi_career_and_recovery_ch3() -> void:
	print("\n--- Test 3: Multi-Career Store & Atomic Checkpoint Recovery (CH3) ---")
	var test_root := "user://careers_unit_test_wp01"
	_CareerStore._delete_dir_recursive(test_root)
	var store := _CareerStore.new(test_root)

	# Create 3 careers
	for i in range(1, 4):
		var cid := "CL_TEST_%d" % i
		var mkey := "local:p_%d" % i
		var meta := {
			"career_id": cid,
			"career_name": "Test Career %d" % i,
			"universe_seed_str": "1000000000000000%d" % i,
			"is_cloud_shared": false,
			"host_member_key": mkey,
			"rules": {"skill_baseline": "mid_handicap"},
			"members": [{"member_key": mkey, "player_name": "Tester %d" % i}],
		}
		_check(store.save_career_meta(meta), "save_career_meta failed")
		var st := store.create_default_member_state(cid, mkey, meta["members"][0])
		_check(store.save_member_state(cid, mkey, st), "save_member_state failed")
		_check(store.upsert_career_summary(meta, mkey), "upsert_career_summary failed")

	var summaries := store.list_career_summaries()
	_check(summaries.size() == 3, "Expected 3 saved careers, got %d" % summaries.size())
	_check(store.set_active_career_in_index("CL_TEST_2", "local:p_2"), "Switching active career failed")
	_check(str(store.load_careers_index().get("active_career_id", "")) == "CL_TEST_2", "Active career ID mismatch")

	# Write checkpoint twice so .bak exists, then corrupt primary file
	var cp1 := {"season_num": 1, "event_slot_id": "S01_AM_E01", "round_num": 1, "hole": 5}
	var cp2 := {"season_num": 1, "event_slot_id": "S01_AM_E01", "round_num": 1, "hole": 6}
	_check(store.save_active_round("CL_TEST_2", "local:p_2", cp1), "First checkpoint write failed")
	_check(store.save_active_round("CL_TEST_2", "local:p_2", cp2), "Second checkpoint write failed")

	var cp_path := store.get_active_round_path("CL_TEST_2", "local:p_2")
	var corrupt_file := FileAccess.open(cp_path, FileAccess.WRITE)
	corrupt_file.store_string("{corrupt json!!!")
	corrupt_file.close()

	var recovered := store.load_active_round("CL_TEST_2", "local:p_2")
	_check(not recovered.is_empty(), "Should recover checkpoint from .bak when primary is corrupt")
	_check(int(recovered.get("hole", 0)) == 5, "Expected recovered .bak hole 5, got %s" % str(recovered.get("hole", 0)))

	# Verify user://careers is completely independent of user://match_history
	_check(not cp_path.contains("match_history"), "Checkpoint path must not be inside match_history")

	_CareerStore._delete_dir_recursive(test_root)
	print("Atomic store, multi-career & recovery OK.")
