extends SceneTree

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")
const _ScheduleTab = preload("res://UI/CareerMode/career_schedule_standings_tab.gd")

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Live Standings Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_all_tests()


func _run_all_tests() -> void:
	await _test_live_standings_preview_and_mid_round_updates()

	print("\n=======================================================")
	if _failed:
		print("   TESTS FAILED!                                       ")
		quit(1)
	else:
		print("   ALL CAREER LIVE STANDINGS TESTS PASSED!             ")
		quit(0)


func _find_row(rows: Array, predicate: Callable) -> Dictionary:
	for r in rows:
		if r is Dictionary and predicate.call(r):
			return r
	return {}


func _test_live_standings_preview_and_mid_round_updates() -> void:
	var cm := root.get_node_or_null("CareerManager")
	var mp := root.get_node_or_null("MultiplayerManager")
	if cm == null or mp == null:
		_check(false, "CareerManager and MultiplayerManager autoloads must be present")
		return

	var test_root := "user://careers_unit_test_live_standings"
	_CareerStore._delete_dir_recursive(test_root)
	cm.set_store_for_testing(_CareerStore.new(test_root))

	var c_res: Dictionary = cm.create_career({
		"career_name": "LiveStandingsTest",
		"player_name": "Mike",
		"starting_league": _CareerConstants.LEAGUE_AMATEUR,
		"skill_baseline": "mid_handicap",
	})
	_check(bool(c_res.get("ok", false)), "Career creation must succeed")

	var mc = cm.get_match_controller()
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	var ev_def: Dictionary = mstate["season_schedule"][0]

	# 1. Pre-tee-off LIVE STANDINGS preview (should NOT be empty!)
	var pre_preview: Dictionary = mc.get_live_event_leaderboard_preview(cm, ev_def)
	var pre_rows: Array = pre_preview.get("rows", [])
	_check(pre_rows.size() > 1, "Pre-tee-off live standings must contain human + virtual field")
	_check(bool(pre_preview.get("is_live", false)), "Pre-tee-off preview must be marked live")
	var pre_human := _find_row(pre_rows, func(r): return bool(r.get("is_human", false)))
	_check(not pre_human.is_empty(), "Human golfer must appear in pre-tee-off live standings")
	_check(int(pre_human.get("to_par", 99)) == 0, "Human must start at Even par (0)")

	# 2. Simulate active round: Hole 1 (Par 4) birdie (3), Hole 2 (Par 4) par (4) -> -1 thru 2
	var hole_defs: Array[Dictionary] = []
	var hole_ids: Array = []
	for h in range(1, 19):
		var hid := "Hole %d" % h
		hole_ids.append(hid)
		hole_defs.append({"hole_id": hid, "hole_num": h, "par": 4, "yardage_yds": 400.0})

	var ctx: Dictionary = mc._build_round_context(
		cm, meta, mstate, ev_def, 1, hole_defs,
		{"wind_speed_mph": 5.0, "is_rain": false},
		_CareerConstants.PACE_FULL_BROADCAST
	)
	mc.active_round_context = ctx
	mc.last_leaderboard_snapshot = ctx["initial_leaderboard"]
	cm.is_career_match_running = true

	var partner_id := str(ctx.get("partner_info", {}).get("golfer_id", ""))
	mp.hole_ids = hole_ids
	mp.current_hole_index = 1
	var p_arr: Array[Dictionary] = [
		{
			"name": "Mike",
			"is_computer": false,
			"strokes": 4,
			"total_strokes": 7,
			"holed_out": true,
			"hole_scores": {"Hole 1": 3, "Hole 2": 4},
		},
		{
			"name": str(ctx.get("partner_info", {}).get("name", "Partner")),
			"is_computer": true,
			"is_career_partner": true,
			"career_golfer_id": partner_id,
			"strokes": 3,
			"total_strokes": 6,
			"holed_out": true,
			"hole_scores": {"Hole 1": 3, "Hole 2": 3},
		},
	]
	mp.players = p_arr

	var lb: Array[Dictionary] = mc.refresh_live_leaderboard_from_multiplayer(cm, mp, true)
	var h_row := _find_row(lb, func(r): return bool(r.get("is_human", false)))
	_check(not h_row.is_empty(), "Human row must exist after refresh")
	_check(int(h_row.get("to_par", 99)) == -1, "Human to_par after 3 & 4 on Par 4s must be -1 (got %d)" % int(h_row.get("to_par", 99)))
	_check(int(h_row.get("thru", -1)) == 2, "Human thru must be 2 (got %d)" % int(h_row.get("thru", -1)))
	_check(str(h_row.get("thru_label", "")) == "2", "Human thru_label must be '2'")

	# Partner actual course scores (3 & 3 = -2) must sync into live leaderboard
	if not partner_id.is_empty():
		var p_row := _find_row(lb, func(r): return str(r.get("entity_id", "")) == partner_id)
		_check(not p_row.is_empty(), "Partner row must exist in live leaderboard")
		_check(int(p_row.get("to_par", 99)) == -2, "Partner to_par must reflect actual course scores (-2, got %d)" % int(p_row.get("to_par", 99)))

	# 3. Suspend match (is_career_match_running = false) and verify Career Hub LIVE STANDINGS still shows live mid-round standings
	mc.save_mid_round_checkpoint(cm, false)
	cm.is_career_match_running = false

	var cp_preview: Dictionary = mc.get_live_event_leaderboard_preview(cm, ev_def)
	var cp_rows: Array = cp_preview.get("rows", [])
	_check(cp_rows.size() > 1, "Suspended round live standings preview must be populated")
	var cp_human := _find_row(cp_rows, func(r): return bool(r.get("is_human", false)))
	_check(int(cp_human.get("to_par", 99)) == -1, "Suspended round preview must preserve human -1 score")
	_check(str(cp_human.get("thru_label", "")) == "2", "Suspended round preview must preserve human thru '2'")
	_check(str(cp_preview.get("sub", "")).find("Thru 2") != -1, "Subtitle must indicate Thru 2 (got '%s')" % str(cp_preview.get("sub", "")))

	# 4. Verify CareerScheduleStandingsTab._get_event_leaderboard returns live rows
	var tab: Control = _ScheduleTab.new()
	root.add_child(tab)
	tab.set("_cached_mstate", cm.get_active_member_state())
	var tab_data: Dictionary = tab.call("_get_event_leaderboard", 0)
	_check(tab_data.get("rows", []).size() > 1, "Schedule tab _get_event_leaderboard must return live rows")
	_check(bool(tab_data.get("is_live", false)), "Schedule tab data must be marked is_live")
	tab.queue_free()

	_CareerStore._delete_dir_recursive(test_root)
