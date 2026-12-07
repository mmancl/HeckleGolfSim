extends SceneTree

## Unit tests for WP-03: CareerFieldSimulator, Archetype ComputerPlayerAI,
## CareerRivalsAndLegacy, and CareerCaddieAnalytics.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")
const _CareerFieldSimulator = preload("res://Utils/Career/career_field_simulator.gd")
const _CareerRivalsAndLegacy = preload("res://Utils/Career/career_rivals_and_legacy.gd")
const _CareerCaddieAnalytics = preload("res://Utils/Career/career_caddie_analytics.gd")
const _ComputerPlayerAI = preload("res://Utils/computer_player_ai.gd")

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Field Sim, AI, Rivals & Caddie Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_all_tests()


func _run_all_tests() -> void:
	_test_1_skill_baselines_and_ai001_dominance()
	_test_2_wave_clock_and_final_pairing()
	_test_3_archetype_computer_player_ai()
	_test_4_rivals_trophies_and_caddie_analytics()

	print("\n=======================================================")
	if _failed:
		print("   CAREER FIELD, AI, RIVALS & CADDIE TESTS FAILED!    ")
	else:
		print("   ALL CAREER FIELD, AI, RIVALS & CADDIE TESTS PASSED! ")
	print("=======================================================\n")
	quit(1 if _failed else 0)


func _test_1_skill_baselines_and_ai001_dominance() -> void:
	print("\n--- Test 1: Skill Baselines & AI_001 vs AI_075 (CH20, CH21) ---")
	var seed_str := "8492019482019482910"
	var roster := _CareerGolferGenerator.generate_base_roster(seed_str)
	var ai_001 := roster[0]
	var ai_075 := roster[74]
	var cond := {"wind_speed_mph": 8.0, "is_rain": false}
	var hole_defs: Array[Dictionary] = []
	for h in range(1, 19):
		var par := 3 if (h % 4 == 0) else (5 if (h % 5 == 0) else 4)
		hole_defs.append({"hole_id": "Hole %d" % h, "par": par, "yardage_yds": 410.0, "hole_num": h})

	# Check empty profile fallback (CH21)
	var cal_empty := _CareerFieldSimulator.suggest_skill_baseline_from_profile("NewUser", {"holes_played": 6}, "scratch")
	_check(not bool(cal_empty["has_enough_data"]), "<18 holes must return has_enough_data=false")
	_check(str(cal_empty["skill_baseline"]) == "scratch", "Fallback must map profile skill_level")

	var cal_rich := _CareerFieldSimulator.suggest_skill_baseline_from_profile("RichUser", {
		"holes_played": 36, "total_strokes": 162, "total_par": 144 # +9 per 18
	})
	_check(bool(cal_rich["has_enough_data"]), "36 holes must enable calibration")
	_check(str(cal_rich["skill_baseline"]) == "mid_handicap", "+9/18 should map closest to mid_handicap")

	# AI_001 beats AI_075 over 20 simulated Pro rounds
	var rules := {"skill_baseline": "tour_pro", "baseline_offset_strokes": 0.0}
	var sum_001 := 0
	var sum_075 := 0
	for ev_i in range(20):
		var res := _CareerFieldSimulator.simulate_field_round_strokes(
			seed_str, 1, "S01_PRO_E%02d" % (ev_i + 1), 2, [ai_001, ai_075], hole_defs, cond, rules, _CareerConstants.LEAGUE_PRO, 2
		)
		for s in res["AI_001"]["strokes"]:
			sum_001 += int(s)
		for s in res["AI_075"]["strokes"]:
			sum_075 += int(s)
	_check(sum_001 < sum_075, "AI_001 (97 OVR) must outperform AI_075 (74 OVR) over 20 events (%d vs %d)" % [sum_001, sum_075])

	# 9-hole subset check (CH20)
	var nine_holes := hole_defs.slice(0, 9)
	var res_9 := _CareerFieldSimulator.simulate_field_round_strokes(
		seed_str, 1, "S01_AM_E01", 1, [ai_001], nine_holes, cond, {"skill_baseline": "mid_handicap", "baseline_offset_strokes": 0.0}, _CareerConstants.LEAGUE_AMATEUR, 1
	)
	_check(res_9["AI_001"]["strokes"].size() == 9, "9-hole mode must simulate strictly 9 holes (CH20)")
	print("Skill baselines & AI_001 dominance OK.")


func _test_2_wave_clock_and_final_pairing() -> void:
	print("\n--- Test 2: Wave Clock Monotonicity & Final Pairing ---")
	var comps: Array[Dictionary] = [
		{"entity_id": "AI_001", "name": "Marcus Vance", "to_par": -8, "is_human": false},
		{"entity_id": "human_1", "name": "Mike", "to_par": -7, "is_human": true},
		{"entity_id": "AI_002", "name": "Rory MacLeod", "to_par": -4, "is_human": false},
		{"entity_id": "AI_003", "name": "Kenji", "to_par": -1, "is_human": false},
	]
	var pairings := _CareerFieldSimulator.build_round_pairings_and_waves("123456", 1, "S01_PRO_E01", 2, comps, "human_1")
	var groups: Array = pairings["groups"]
	var final_group: Array = groups[groups.size() - 1]
	var final_ids: Array[String] = []
	for m in final_group:
		final_ids.append(str(m["entity_id"]))
	_check("AI_001" in final_ids and "human_1" in final_ids, "1st and 2nd place must share the final group in Round 2+")

	var prev_thru := 0
	for h_idx in range(18):
		var cur_thru := _CareerFieldSimulator.compute_thru_hole_for_group(0, 1, h_idx, 1, 18)
		_check(cur_thru >= prev_thru, "Wave thru_hole must advance monotonically")
		prev_thru = cur_thru
	print("Wave clock & final pairing OK.")


func _test_3_archetype_computer_player_ai() -> void:
	print("\n--- Test 3: Archetype ComputerPlayerAI & Backward Compat ---")
	# Preserve existing generate_shot_data
	var rng_legacy := RandomNumberGenerator.new()
	rng_legacy.seed = 42
	var legacy_shot := _ComputerPlayerAI.generate_shot_data({
		"ball_pos": Vector3.ZERO, "pin_pos": Vector3(0, 0, -150), "club": "7i", "skill_level": "scratch", "rng": rng_legacy
	})
	_check(float(legacy_shot.get("BallSpeed", 0.0)) > 70.0, "Legacy generate_shot_data must still work")

	var bomber := {"archetype": "bomber", "ratings": {"driving_power": 99, "driving_accuracy": 70, "approach_precision": 78, "short_game_touch": 75, "putting_clutch": 78, "composure": 78}}
	var surgeon := {"archetype": "fairway_surgeon", "ratings": {"driving_power": 72, "driving_accuracy": 98, "approach_precision": 96, "short_game_touch": 90, "putting_clutch": 86, "composure": 92}}

	var club_b := _ComputerPlayerAI.select_career_partner_club(205.0, 0.0, "fairway", 0.0, bomber)
	var club_s := _ComputerPlayerAI.select_career_partner_club(205.0, 0.0, "fairway", 0.0, surgeon)
	_check(club_b != club_s or club_b in ["4i", "5i", "6i", "3i", "5w", "3w"], "Club selection runs cleanly (%s vs %s)" % [club_b, club_s])

	var hla_sq_b := 0.0
	var hla_sq_s := 0.0
	var spd_b := 0.0
	var spd_s := 0.0
	var r1 := RandomNumberGenerator.new()
	r1.seed = 99
	var r2 := RandomNumberGenerator.new()
	r2.seed = 99
	for _i in range(200):
		var sb := _ComputerPlayerAI.generate_career_partner_shot({"ball_pos": Vector3.ZERO, "pin_pos": Vector3(0, 0, -350), "club": "Dr", "lie_type": "teebox", "skill_level": "pro", "rng": r1}, bomber)
		var ss := _ComputerPlayerAI.generate_career_partner_shot({"ball_pos": Vector3.ZERO, "pin_pos": Vector3(0, 0, -350), "club": "Dr", "lie_type": "teebox", "skill_level": "pro", "rng": r2}, surgeon)
		hla_sq_b += pow(float(sb["HLA"]), 2.0)
		hla_sq_s += pow(float(ss["HLA"]), 2.0)
		spd_b += float(sb["BallSpeed"])
		spd_s += float(ss["BallSpeed"])

	_check(spd_b > spd_s, "Bomber must produce higher ball speed than Surgeon (%.1f vs %.1f)" % [spd_b / 200.0, spd_s / 200.0])
	_check(hla_sq_s < hla_sq_b, "Fairway Surgeon must exhibit tighter HLA dispersion than Bomber")
	print("Archetype ComputerPlayerAI OK.")


func _test_4_rivals_trophies_and_caddie_analytics() -> void:
	print("\n--- Test 4: Rivals, Trophies & Caddie Analytics ---")
	var store := _CareerStore.new("user://careers_unit_test_wp03")
	var mstate := store.create_default_member_state("CL_1", "local:m1", {"player_name": "Mike"}, _CareerConstants.LEAGUE_AMATEUR)
	var first_rival := _CareerRivalsAndLegacy.ensure_initial_rival(mstate, _CareerConstants.LEAGUE_AMATEUR)
	_check(first_rival == "AI_148", "Initial Amateur rival should be AI_148")

	var ev_def := {"event_slot_id": "S01_AM_E01", "title": "State Amateur Qualifier", "league_id": _CareerConstants.LEAGUE_AMATEUR, "event_type": _CareerConstants.EVENT_REGULAR, "course_slot": {"title": "Pine Creek"}}
	var clash_res := {}
	for _e in range(5):
		var lb: Array[Dictionary] = [
			{"entity_id": "local:m1", "name": "Mike", "rank": 1, "to_par": -4, "gross": 68, "made_cut": true, "is_human": true},
			{"entity_id": "AI_148", "name": "Haruto Morita", "rank": 6, "to_par": 0, "gross": 72, "made_cut": true, "is_human": false},
		]
		clash_res = _CareerRivalsAndLegacy.record_event_rivalry_and_trophies(mstate, ev_def, lb, "local:m1", "AI_148", [68], [72])
		if bool(clash_res.get("clash_completed", false)):
			break

	_check(bool(clash_res.get("clash_completed", false)) and bool(clash_res.get("clash_won", false)), "5-event victory streak must win Rivalry Clash")
	_check(str(clash_res.get("next_rival_unlocked", "")) == "AI_147", "Winning clash must unlock AI_147")
	_check(mstate["trophies"].size() >= 2, "Winning events + clash must engrave trophies")

	# Inject synthetic 3-putt + missed-fairway-right leak into Caddie Analytics
	for h in range(1, 19):
		_CareerCaddieAnalytics.record_hole_telemetry(mstate, {
			"par": 4, "strokes": 6, "hole_num": h, "total_holes": 18, "course_title": "Test Links",
			"fairway_hit": false, "tee_miss_dir": "right", "gir": false, "putts": 3,
		})
	var diag := _CareerCaddieAnalytics.compute_pillars_and_leaks(mstate)
	var struggles: Array = diag["struggles"]
	_check(struggles.size() == 2, "Caddie Analytics must identify top 2 struggles")
	_check(not str(struggles[0]["drill_id"]).is_empty(), "Struggle must map to valid TrainingCatalog drill ID")
	print("Rivals, trophies & Caddie Analytics OK.")
