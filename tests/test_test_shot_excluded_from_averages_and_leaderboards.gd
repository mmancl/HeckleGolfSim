extends SceneTree

const LeaderboardService = preload("res://Utils/Cloud/leaderboard_service.gd")

var _tested := false

func _initialize() -> void:
	print("=== Running Test Shot / Hit Distance Exclusion from Averages & Leaderboards Tests ===")
	process_frame.connect(_on_frame)

func _on_frame() -> void:
	if _tested:
		return
	_tested = true

	var mp = root.get_node_or_null("MultiplayerManager")
	var cs = root.get_node_or_null("CloudSync")
	assert(mp != null, "MultiplayerManager must exist in SceneTree root")
	assert(cs != null, "CloudSync must exist in SceneTree root")

	var test_player := "__UnitTest_TestShotExclusion__"
	var prev_tracking: bool = mp.is_club_averages_tracking_enabled()
	mp.set_club_averages_tracking_enabled(true)

	# Clean any stale stats for test player
	_cleanup_test_player(mp, test_player)

	# =========================================================================
	# TEST 1: DistanceMenu payloads and presets are tagged as test shots
	# =========================================================================
	print("\n--- Test 1: DistanceMenu payloads & presets tagging ---")
	var DistanceMenuScript = load("res://UI/distance_menu.gd")
	assert(DistanceMenuScript != null, "DistanceMenu script must load")
	var dr_payload: Dictionary = DistanceMenuScript.build_shot_payload(300.0, "Dr")
	assert(dr_payload.get("is_test_shot", false) == true, "DistanceMenu Dr payload must set is_test_shot=true")
	assert(str(dr_payload.get("src", "")) == "test", "DistanceMenu Dr payload must set src='test'")
	assert(mp.is_test_or_simulated_shot(dr_payload), "is_test_or_simulated_shot must detect DistanceMenu Dr payload")

	var pt_payload: Dictionary = DistanceMenuScript.build_shot_payload(25.0, "Pt")
	assert(pt_payload.get("is_test_shot", false) == true, "DistanceMenu Pt payload must set is_test_shot=true")
	assert(str(pt_payload.get("src", "")) == "test", "DistanceMenu Pt payload must set src='test'")
	assert(mp.is_test_or_simulated_shot(pt_payload), "is_test_or_simulated_shot must detect DistanceMenu Pt payload")

	var menu = DistanceMenuScript.new()
	var emitted: Array[Dictionary] = []
	menu.inject_shot.connect(func(d): emitted.append(d))
	menu._on_hit_100y_fade()
	menu._on_hit_100y_slice()
	menu._on_hit_100y_backspin()
	assert(emitted.size() == 3, "All 3 DistanceMenu presets must emit inject_shot")
	for idx in range(emitted.size()):
		assert(mp.is_test_or_simulated_shot(emitted[idx]), "Preset %d must be flagged as test shot" % idx)
	menu.free()

	assert(not mp.is_test_or_simulated_shot({"Speed": 150.0, "src": "lm"}), "Real LM shot must NOT be flagged as test shot")
	assert(not mp.is_test_or_simulated_shot({"Speed": 150.0}), "Plain shot without test flags must NOT be flagged as test shot")
	print("  PASS: All DistanceMenu payloads and presets are properly tagged.")

	# =========================================================================
	# TEST 2: record_global_shot excludes test shots from averages & records
	# =========================================================================
	print("\n--- Test 2: record_global_shot excludes test shots ---")
	var test_drive := {
		"Speed": 175.0,
		"BallSpeed": 175.0,
		"TotalDistance": 350.0 / 1.09361,
		"CarryDistance": 325.0 / 1.09361,
		"TotalSpin": 2400.0,
		"is_test_shot": true,
		"src": "test"
	}
	var rec_test: bool = mp.record_global_shot(test_player, "Dr", test_drive, true)
	assert(rec_test == false, "Test/hit-distance drive must NOT be recorded in global club stats")

	var test_putt := {
		"Speed": 20.0,
		"TotalDistance": 20.0 / 1.09361,
		"CarryDistance": 0.0,
		"holed": true,
		"is_test_shot": true,
		"src": "test"
	}
	var rec_test_putt: bool = mp.record_global_shot(test_player, "Pt", test_putt, false)
	assert(rec_test_putt == false, "Test/hit-distance holed putt must NOT be recorded in global club stats")

	var stats_after_test: Dictionary = mp.get_player_club_stats(test_player)
	assert(stats_after_test.get("Dr", []).is_empty(), "Dr club averages must remain empty after test shot")
	assert(stats_after_test.get("Pt", []).is_empty(), "Pt club averages must remain empty after test shot")
	assert(mp.get_player_longest_drive(test_player) == 0.0, "Longest drive record must remain 0 after test shot")
	assert(mp.get_player_longest_putt(test_player) == 0.0, "Longest putt record must remain 0 after test shot")

	# Now verify a real LM shot IS recorded normally
	var real_drive := {
		"Speed": 155.0,
		"BallSpeed": 155.0,
		"TotalDistance": 265.0 / 1.09361,
		"CarryDistance": 245.0 / 1.09361,
		"TotalSpin": 2600.0,
		"src": "lm"
	}
	var rec_real: bool = mp.record_global_shot(test_player, "Dr", real_drive, true)
	assert(rec_real == true, "Real LM drive must be recorded in global club stats")
	assert(mp.get_player_club_stats(test_player).get("Dr", []).size() == 1, "Dr club averages must contain 1 real shot")
	assert(absf(mp.get_player_longest_drive(test_player) - 265.0) < 0.5, "Longest drive record must reflect real 265y shot")
	print("  PASS: Test shots excluded from club averages and personal records; real shots preserved.")

	# =========================================================================
	# TEST 3: LeaderboardService.compute_period_stats excludes test shots & rounds
	# =========================================================================
	print("\n--- Test 3: LeaderboardService.compute_period_stats exclusions ---")
	var now_t: int = int(Time.get_unix_time_from_system())
	var matches: Array = [
		{
			"match_id": "m_test_round",
			"played_at": now_t,
			"is_finished": true,
			"is_winner": true,
			"holes_count": 18,
			"game_mode": "Standard",
			"mulligans_used": 0,
			"test_shots_used": 1,
			"strokes": 58,
			"to_par": -14,
			"longest_drive_yds": 0.0,
			"longest_putt_ft": 0.0
		},
		{
			"match_id": "m_real_round",
			"played_at": now_t,
			"is_finished": true,
			"is_winner": false,
			"holes_count": 18,
			"game_mode": "Standard",
			"mulligans_used": 0,
			"test_shots_used": 0,
			"strokes": 76,
			"to_par": 4,
			"longest_drive_yds": 272.0,
			"longest_putt_ft": 18.0
		}
	]
	var clubs := {
		"Dr": [
			{"t": now_t, "src": "test", "is_test_shot": true, "TotalDistance": 410.0 / 1.09361},
			{"t": now_t, "src": "lm", "TotalDistance": 270.0 / 1.09361}
		],
		"Pt": [
			{"t": now_t, "src": "test", "is_test_shot": true, "holed": true, "TotalDistance": 35.0 / 1.09361},
			{"t": now_t, "src": "lm", "holed": true, "TotalDistance": 6.0 / 1.09361}
		]
	}
	var period_res: Dictionary = LeaderboardService.compute_period_stats("daily", matches, clubs, {}, {}, now_t)
	assert(int(period_res.get("matches_played", -1)) == 1, "Test-shot round must NOT count towards matches_played (got %s)" % str(period_res.get("matches_played")))
	assert(int(period_res.get("wins", -1)) == 0, "Test-shot round win must NOT count towards wins (got %s)" % str(period_res.get("wins")))
	assert(int(period_res.get("best_to_par_18", -999)) == 4, "Test-shot round score (-14) must NOT count towards lowest_score_18 (got %s)" % str(period_res.get("best_to_par_18")))
	assert(absf(float(period_res.get("longest_drive_yds", 0.0)) - 272.0) < 0.2, "Test 410y drive must NOT count towards longest_drive_yds (got %s)" % str(period_res.get("longest_drive_yds")))
	assert(absf(float(period_res.get("longest_putt_ft", 0.0)) - 18.0) < 0.2, "Test 105ft putt must NOT count towards longest_putt_ft (got %s)" % str(period_res.get("longest_putt_ft")))
	print("  PASS: LeaderboardService excludes test-shot rounds and test shots from all leaderboard metrics.")

	# =========================================================================
	# TEST 4: CloudSync.queue_completed_match skips test drives & sets test_shots_used
	# =========================================================================
	print("\n--- Test 4: CloudSync.queue_completed_match exclusions ---")
	var saved_pending: Array = cs.pending_matches.duplicate(true)
	var saved_reg: Array = mp.get_registered_players().duplicate(true)
	mp.register_player(test_player)
	var reg_list: Array = mp.get_registered_players()
	for rp in reg_list:
		if str(rp.get("name", "")) == test_player:
			rp["link_role"] = "linked"
			rp["cloud_uid"] = "uid_unit_test_exclusion"
	mp.save_registered_players(reg_list)

	var test_match_id := "match_unit_test_exclusion_001"
	cs.queue_completed_match({
		"match_id": test_match_id,
		"course_title": "Unit Test Course",
		"game_mode": "Standard",
		"practice_mode_active": false,
		"is_finished": true,
		"hole_ids": ["H1"],
		"hole_pars": {"H1": 4},
		"winners": [test_player],
		"players": [
			{
				"name": test_player,
				"total_strokes": 3,
				"hole_scores": {"H1": 3},
				"mulligans_used": 0,
				"test_shots_used": 1,
				"shot_stats": {
					"H1": [
						{"club": "Dr", "total_yds": 395.0, "is_test_shot": true},
						{"club": "Dr", "total_yds": 255.0, "is_test_shot": false}
					]
				}
			}
		]
	})
	var queued_entry: Dictionary = {}
	for m in cs.pending_matches:
		if str(m.get("match_id", "")) == test_match_id:
			queued_entry = m
			break
	assert(not queued_entry.is_empty(), "Match summary should be queued")
	assert(int(queued_entry.get("test_shots_used", 0)) == 1, "Queued summary must preserve test_shots_used=1")
	assert(absf(float(queued_entry.get("longest_drive_yds", 0.0)) - 255.0) < 0.2, "Queued longest_drive_yds must exclude 395y test shot and keep 255y real shot (got %s)" % str(queued_entry.get("longest_drive_yds")))
	print("  PASS: CloudSync.queue_completed_match excludes test-shot drives and records test_shots_used.")

	# Restore state cleanly
	cs.pending_matches = saved_pending
	cs._save_sync_state()
	mp.save_registered_players(saved_reg)
	_cleanup_test_player(mp, test_player)
	mp.set_club_averages_tracking_enabled(prev_tracking)

	print("\n=== ALL TEST SHOT EXCLUSION TESTS PASSED ===")
	quit(0)

func _cleanup_test_player(mp: Node, player_name: String) -> void:
	var stats: Dictionary = mp.load_global_club_stats(true)
	if stats.has(player_name):
		stats.erase(player_name)
		mp.save_global_club_stats(stats)
