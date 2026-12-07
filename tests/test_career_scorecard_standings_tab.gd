extends SceneTree

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")
const _CareerBroadcastHUD = preload("res://UI/CareerMode/Broadcast/career_broadcast_hud.gd")

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Scorecard Tournament Standings Tab Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_all_tests()


func _run_all_tests() -> void:
	await _test_career_scorecard_standings_tab()

	print("\n=======================================================")
	if _failed:
		print("   TESTS FAILED!                                       ")
		quit(1)
	else:
		print("   ALL TARGETED TESTS PASSED!                          ")
		quit(0)


func _test_career_scorecard_standings_tab() -> void:
	var cm := root.get_node_or_null("CareerManager")
	var mp := root.get_node_or_null("MultiplayerManager")
	_check(cm != null, "CareerManager autoload must be present")
	_check(mp != null, "MultiplayerManager autoload must be present")
	if cm == null or mp == null:
		return

	var test_root := "user://careers_unit_test_scorecard_standings"
	_CareerStore._delete_dir_recursive(test_root)
	cm.set_store_for_testing(_CareerStore.new(test_root))

	var c_res: Dictionary = cm.create_career({
		"career_name": "StandingsTabCareer",
		"player_name": "mike",
		"starting_league": _CareerConstants.LEAGUE_AMATEUR,
		"skill_baseline": "amateur",
	})
	_check(bool(c_res.get("ok", false)), "Career creation must succeed")

	var mc = cm.get_match_controller()
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	var ev_def: Dictionary = mstate["season_schedule"][0]
	var hole_defs: Array[Dictionary] = []
	var hole_ids: Array[String] = []
	for h in range(1, 19):
		hole_defs.append({"hole_id": "Hole %d" % h, "hole_num": h, "par": 4, "yardage_yds": 400.0})
		hole_ids.append("Hole %d" % h)

	var ctx: Dictionary = mc._build_round_context(cm, meta, mstate, ev_def, 1, hole_defs, {"wind_speed_mph": 6.0, "is_rain": false}, _CareerConstants.PACE_FULL_BROADCAST)
	ctx["cut_line_count"] = 5
	mc.active_round_context = ctx
	mc.last_leaderboard_snapshot = ctx["initial_leaderboard"]
	cm.is_career_match_running = true

	# Configure MultiplayerManager with 18 holes and 2 players
	mp.hole_ids = hole_ids
	mp.current_hole_index = 0
	var p_arr: Array[Dictionary] = [
		{"name": "mike", "tee": "White", "is_computer": false, "strokes": 5, "total_strokes": 5, "hole_scores": {0: 5}},
		{"name": "Haruto Morita", "tee": "White", "is_computer": true, "strokes": 4, "total_strokes": 4, "hole_scores": {0: 4}},
	]
	mp.players = p_arr

	var course_play_script: GDScript = load("res://Courses/CoursePlay/course_play.gd")
	_check(course_play_script != null, "course_play.gd must compile and load cleanly")
	if course_play_script == null:
		_CareerStore._delete_dir_recursive(test_root)
		return

	var cp: Node = course_play_script.new()
	root.add_child(cp)
	await process_frame
	var hud: Control = cp.get("_career_broadcast_hud")
	_check(hud != null and is_instance_valid(hud), "CoursePlay._setup_career_mode_hooks must create CareerBroadcastHUD")

	# 1. Verify _set_other_elements_visible hides/shows _career_broadcast_hud
	cp.call("_set_other_elements_visible", false)
	_check(not hud.visible, "CareerBroadcastHUD must be hidden when scorecard/modals open")
	cp.call("_set_other_elements_visible", true)
	_check(hud.visible, "CareerBroadcastHUD must be shown again when returning to gameplay")

	# 2. Verify tab options in Career Mode (18 holes & 9 holes)
	var tabs_18: Array = cp.call("_get_scorecard_tab_options", 18)
	_check(tabs_18 == ["All", "Front 9", "Back 9", "Tournament Standings"], "18-hole Career scorecard tabs must include Tournament Standings, got %s" % str(tabs_18))
	var tabs_9: Array = cp.call("_get_scorecard_tab_options", 9)
	_check(tabs_9 == ["All", "Tournament Standings"], "9-hole Career scorecard tabs must include All and Tournament Standings, got %s" % str(tabs_9))

	# 3. Populate scorecard in default "All" tab
	cp.set("_scorecard_view_tab", "All")
	cp.call("_populate_scorecard", "toggle")
	var sc_panel: Panel = cp.get("hud_scorecard")
	var sc_grid: GridContainer = cp.get("scorecard_grid")
	var st_container: VBoxContainer = cp.get("_scorecard_standings_container")
	var filter_tabs := sc_panel.get_node_or_null("VBoxContainer/FilterTabs") as HBoxContainer
	_check(filter_tabs != null and filter_tabs.visible, "FilterTabs must exist and be visible")
	var st_btn := filter_tabs.get_node_or_null("TabBtn_TournamentStandings") as Button if filter_tabs != null else null
	_check(st_btn != null, "TabBtn_TournamentStandings button must be present in FilterTabs")
	_check(sc_grid.visible, "scorecard_grid must be visible on All tab")
	_check(not st_container.visible, "standings container must be hidden on All tab")

	# 4. Switch to "Tournament Standings" tab
	cp.set("_scorecard_view_tab", "Tournament Standings")
	cp.call("_populate_scorecard", "toggle")
	_check(not sc_grid.visible, "scorecard_grid must be hidden on Tournament Standings tab")
	_check(st_container.visible, "standings container must be visible on Tournament Standings tab")
	var title_lbl := sc_panel.get_node_or_null("VBoxContainer/TitleLabel") as Label
	_check(title_lbl != null and title_lbl.text == "TOURNAMENT STANDINGS", "Title should update to TOURNAMENT STANDINGS")
	var banner := st_container.find_child("StandingsHeaderBanner", true, false)
	var summary := st_container.find_child("PlayerStandingSummary", true, false)
	var table := st_container.find_child("StandingsTable", true, false)
	_check(banner != null, "StandingsHeaderBanner must be created")
	_check(summary != null, "PlayerStandingSummary strip must be created")
	_check(table != null and table.get_child_count() > 1, "StandingsTable must contain header + competitor rows")

	# 5. Switch back to "All" tab
	cp.set("_scorecard_view_tab", "All")
	cp.call("_populate_scorecard", "toggle")
	_check(sc_grid.visible, "scorecard_grid must be visible again after returning to All tab")
	_check(not st_container.visible, "standings container must be hidden again after returning to All tab")

	# 6. Outside Career Mode, Tournament Standings tab should NOT be offered
	cm.is_career_match_running = false
	mc.active_round_context = {}
	var tabs_non_career: Array = cp.call("_get_scorecard_tab_options", 18)
	_check(tabs_non_career == ["All", "Front 9", "Back 9"], "Non-career 18-hole tabs should not include Tournament Standings, got %s" % str(tabs_non_career))

	cp.queue_free()
	_CareerStore._delete_dir_recursive(test_root)
