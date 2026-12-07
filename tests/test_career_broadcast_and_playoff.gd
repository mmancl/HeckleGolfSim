extends SceneTree

## Unit tests for WP-06: CareerMatchController, GlobalSettings snapshot/restore (CH18),
## AI stat isolation (CH12), Midway Cut (CH14), Sudden-Death Playoff (CH16),
## CareerBroadcastHUD, and CareerPostRoundCeremony.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")
const _CareerMatchController = preload("res://Utils/Career/career_match_controller.gd")
const _CareerBroadcastHUD = preload("res://UI/CareerMode/Broadcast/career_broadcast_hud.gd")
const _CareerPostRoundCeremony = preload("res://UI/CareerMode/Broadcast/career_post_round_ceremony.gd")

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Broadcast & Playoff Unit Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_all_tests()


func _run_all_tests() -> void:
	await _test_1_settings_snapshot_and_restore_ch18()
	await _test_2_ai_partner_stat_isolation_ch12()
	await _test_3_midway_cut_and_sudden_death_playoff_ch14_ch16()
	await _test_4_broadcast_hud_and_ceremony_ui()

	print("\n=======================================================")
	if _failed:
		print("   CAREER BROADCAST & PLAYOFF TESTS FAILED!            ")
	else:
		print("   ALL CAREER BROADCAST & PLAYOFF TESTS PASSED!        ")
	print("=======================================================\n")
	quit(1 if _failed else 0)


func _test_1_settings_snapshot_and_restore_ch18() -> void:
	print("\n--- Test 1: GlobalSettings Snapshot & Restore (CH18) ---")
	var gs = root.get_node_or_null("GlobalSettings")
	_check(gs != null and gs.range_settings != null, "GlobalSettings autoload must exist")
	var rs = gs.range_settings

	var orig_g1 := bool(rs.gimme_range_1_enabled.value)
	var orig_dist := float(rs.gimme_range_1_distance.value)
	var orig_wind := bool(rs.wind_enabled.value)
	var orig_tom := str(rs.turn_order_mode.value)

	rs.gimme_range_1_enabled.value = true
	rs.gimme_range_1_distance.value = 12.0
	rs.wind_enabled.value = false
	rs.turn_order_mode.value = "Stay Up"

	var backup := _CareerMatchController.snapshot_user_settings()
	_CareerMatchController.apply_career_round_settings(
		{"force_gimmes": false, "gimme_distance_ft": 4.0},
		{"wind_speed_mph": 16.0, "wind_dir_rad": 1.2, "green_speed": "Fast", "is_rain": false}
	)
	_check(bool(rs.gimme_range_1_enabled.value) == false, "Career rules must override gimmes")
	_check(str(rs.turn_order_mode.value) == "Classic", "Career rules must enforce Classic turn order")
	_check(bool(rs.wind_enabled.value) == true, "Career rules must enable tournament wind")

	_CareerMatchController.restore_user_settings(backup)
	_check(bool(rs.gimme_range_1_enabled.value) == true, "Restore must recover gimme enabled")
	_check(is_equal_approx(float(rs.gimme_range_1_distance.value), 12.0), "Restore must recover gimme distance")
	_check(bool(rs.wind_enabled.value) == false, "Restore must recover wind toggle")
	_check(str(rs.turn_order_mode.value) == "Stay Up", "Restore must recover turn order mode")

	rs.gimme_range_1_enabled.value = orig_g1
	rs.gimme_range_1_distance.value = orig_dist
	rs.wind_enabled.value = orig_wind
	rs.turn_order_mode.value = orig_tom
	print("GlobalSettings snapshot & restore OK.")


func _test_2_ai_partner_stat_isolation_ch12() -> void:
	print("\n--- Test 2: AI Partner Stat Isolation (CH12) ---")
	var mm = root.get_node_or_null("MultiplayerManager")
	_check(mm != null, "MultiplayerManager autoload must exist")
	mm.players.clear()
	mm.players.append({
		"name": "CareerPartnerIsolationTest_AI",
		"is_computer": true,
		"is_career_partner": true,
	})
	var recorded: bool = mm.record_global_shot("CareerPartnerIsolationTest_AI", "Dr", {"CarryDistance": 260.0})
	_check(not recorded, "AI Career partner shots must NEVER record into global player_club_stats (CH12)")
	mm.players.clear()
	print("AI partner stat isolation OK.")


func _test_3_midway_cut_and_sudden_death_playoff_ch14_ch16() -> void:
	print("\n--- Test 3: Midway Cut & Hole-18 Sudden-Death Playoff (CH14, CH16) ---")
	var test_root := "user://careers_unit_test_wp06"
	_CareerStore._delete_dir_recursive(test_root)
	var cm = root.get_node_or_null("CareerManager")
	cm.set_store_for_testing(_CareerStore.new(test_root))

	var c_res: Dictionary = cm.create_career({
		"career_name": "Playoff Test", "player_name": "Mike",
		"starting_league": _CareerConstants.LEAGUE_SEMI_PRO,
		"skill_baseline": "tour_pro",
	})
	_check(bool(c_res.get("ok", false)), "Career creation must succeed")
	var mc = cm.get_match_controller()
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	var ev_def: Dictionary = mstate["season_schedule"][0]
	var hole_defs: Array[Dictionary] = []
	for h in range(1, 19):
		hole_defs.append({"hole_id": "Hole %d" % h, "hole_num": h, "par": 4, "yardage_yds": 400.0})

	var ctx: Dictionary = mc._build_round_context(cm, meta, mstate, ev_def, 1, hole_defs, {"wind_speed_mph": 6.0, "is_rain": false}, _CareerConstants.PACE_FULL_BROADCAST)
	mc.active_round_context = ctx
	mc.last_leaderboard_snapshot = ctx["initial_leaderboard"]

	# 1. Simulate Missed Cut in Round 1 (huge +25 score)
	var terrible_scores := {}
	for h in range(1, 19):
		terrible_scores["Hole %d" % h] = 6 # +36
	var cut_res: Dictionary = mc.complete_active_tournament_round(cm, [{"name": "Mike", "is_computer": false, "hole_scores": terrible_scores}])
	_check(bool(cut_res.get("event_finished", false)) and not bool(cut_res.get("made_cut", true)), "Missed cut must finish event for human and simulate weekend (CH14)")
	_check(is_equal_approx(float(cut_res.get("points_earned", 99.0)), 0.0), "Missed cut must award 0.0 points")

	# 2. Setup Final Round tie for 1st place -> Sudden-Death Playoff (CH16)
	mstate = cm.get_active_member_state()
	var ev2: Dictionary = mstate["season_schedule"][1]
	mstate["current_round_num"] = 2
	ev2["total_rounds"] = 2
	cm.save_active_member_state(mstate)

	var ctx2: Dictionary = mc._build_round_context(cm, meta, mstate, ev2, 2, hole_defs, {"wind_speed_mph": 6.0, "is_rain": false}, _CareerConstants.PACE_FULL_BROADCAST)
	mc.active_round_context = ctx2
	# Force AI leader to match -18 so human shooting -18 ties for 1st!
	var leader_id := ""
	for c in ctx2["competitors"]:
		if not bool(c.get("is_human", false)):
			leader_id = str(c["entity_id"])
			break
	var tie_strokes: Array[int] = []
	for h in range(18):
		tie_strokes.append(3) # -18
	ctx2["round_strokes_by_id"][leader_id] = {"strokes": tie_strokes, "pars": ctx2["hole_pars"]}
	for c in ctx2["competitors"]:
		if not bool(c.get("is_human", false)) and str(c["entity_id"]) != leader_id:
			var high_s: Array[int] = []
			for h in range(18):
				high_s.append(5) # +18
			ctx2["round_strokes_by_id"][str(c["entity_id"])] = {"strokes": high_s, "pars": ctx2["hole_pars"]}

	var great_scores := {}
	for h in range(1, 19):
		great_scores["Hole %d" % h] = 3 # -18
	var playoff_res: Dictionary = mc.complete_active_tournament_round(cm, [{"name": "Mike", "is_computer": false, "hole_scores": great_scores}])
	_check(bool(playoff_res.get("trigger_playoff", false)), "Tie for 1st after Final Round must trigger Sudden-Death Playoff (CH16)")

	# Resolve tied playoff hole, then human birdie wins!
	var tie_hole: Dictionary = mc.resolve_sudden_death_playoff_hole(cm, 4, 4)
	_check(not bool(tie_hole.get("decided", true)), "Tied playoff hole must continue")
	var win_hole: Dictionary = mc.resolve_sudden_death_playoff_hole(cm, 3, 4)
	_check(bool(win_hole.get("decided", false)) and bool(win_hole.get("human_won", false)), "Lower score on playoff hole must crown champion")

	_CareerStore._delete_dir_recursive(test_root)
	print("Midway cut & Sudden-Death Playoff OK.")


func _test_4_broadcast_hud_and_ceremony_ui() -> void:
	print("\n--- Test 4: Broadcast HUD Collapse, Pace Cycle & Ceremony Focus ---")
	var hud := _CareerBroadcastHUD.new()
	root.add_child(hud)
	await process_frame

	_check(not hud.is_leaderboard_collapsed(), "Leaderboard starts expanded")
	hud.toggle_leaderboard_collapsed()
	_check(hud.is_leaderboard_collapsed(), "Leaderboard toggles collapsed")
	hud.toggle_leaderboard_collapsed()
	_check(not hud.is_leaderboard_collapsed(), "Leaderboard toggles expanded")

	_check(hud.get_pace_mode() == _CareerConstants.PACE_FULL_BROADCAST, "Default pace is full_broadcast")
	_check(hud.cycle_pace_mode() == _CareerConstants.PACE_QUICK_TRACE, "Cycles to quick_trace")
	_check(hud.cycle_pace_mode() == _CareerConstants.PACE_SOLO, "Cycles to solo_pace")
	_check(hud.cycle_pace_mode() == _CareerConstants.PACE_FULL_BROADCAST, "Cycles back to full_broadcast")

	var cer := _CareerPostRoundCeremony.new()
	root.add_child(cer)
	cer.present_round_result({"event_finished": false, "made_cut": true, "next_round": 2, "to_par": -3, "leaderboard": []}, "Test Open")
	await process_frame
	_check(cer.get_default_focus_button().has_focus(), "Ceremony default button must hold controller focus")
	cer.close_ceremony()

	hud.queue_free()
	cer.queue_free()
	await process_frame
	print("Broadcast HUD & Ceremony UI OK.")
