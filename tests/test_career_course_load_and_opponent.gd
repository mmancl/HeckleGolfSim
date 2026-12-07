extends SceneTree

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Course Load & Opponent Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_all_tests()


func _run_all_tests() -> void:
	await _test_course_manager_duplicate_initialize_guard()
	await _test_career_opponent_player_config_on_hole()

	print("\n=======================================================")
	if _failed:
		print("   TESTS FAILED!                                       ")
		quit(1)
	else:
		print("   ALL TARGETED TESTS PASSED!                          ")
		quit(0)


func _test_course_manager_duplicate_initialize_guard() -> void:
	print("[Test 1] CourseManager duplicate initialize() guard...")
	var cm_script: GDScript = load("res://Utils/CourseManager.gd")
	_check(cm_script != null, "CourseManager.gd must compile and load cleanly")
	if cm_script == null:
		return
	var cm_node: Node3D = cm_script.new()
	root.add_child(cm_node)
	cm_node.set("_initialized", true)
	var ok: bool = await cm_node.initialize("res://Courses/Range/range.tscn", "")
	_check(ok, "Duplicate initialize() should safely return true without instantiating a second course")
	_check(cm_node.get_child_count() == 0, "Duplicate initialize() must not add another course_scene child")
	cm_node.queue_free()

	var sm := root.get_node_or_null("SceneManager")
	_check(sm != null, "SceneManager autoload must be present")
	if sm != null:
		_check("_is_loading_course" in sm, "SceneManager must expose _is_loading_course guard")


func _test_career_opponent_player_config_on_hole() -> void:
	print("[Test 2] Career round includes AI opponent playing on the hole...")
	var cm := root.get_node_or_null("CareerManager")
	var mm := root.get_node_or_null("MultiplayerManager")
	if cm == null or mm == null:
		_check(false, "CareerManager and MultiplayerManager autoloads must be present")
		return

	var test_root := "user://careers_unit_test_opponent"
	_CareerStore._delete_dir_recursive(test_root)
	cm.set_store_for_testing(_CareerStore.new(test_root))

	var c_res: Dictionary = cm.create_career({
		"career_name": "OpponentTestCareer",
		"player_name": "HumanPro",
		"starting_league": _CareerConstants.LEAGUE_AMATEUR,
		"skill_baseline": "mid_handicap",
	})
	_check(bool(c_res.get("ok", false)), "Career creation must succeed")

	var mc = cm.get_match_controller()
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	var ev_def: Dictionary = mstate["season_schedule"][0]
	var rules: Dictionary = meta.get("rules", {})
	var hole_defs: Array[Dictionary] = []
	for h in range(1, 19):
		hole_defs.append({"hole_id": "Hole %d" % h, "hole_num": h, "par": 4, "yardage_yds": 400.0})

	var ctx: Dictionary = mc._build_round_context(
		cm, meta, mstate, ev_def, 1, hole_defs,
		{"wind_speed_mph": 6.0, "is_rain": false},
		str(rules.get("default_partner_pace", _CareerConstants.PACE_FULL_BROADCAST))
	)
	var player_configs: Array = mc._build_player_configs(
		mstate, ev_def, ctx.get("partner_info", {}),
		str(ctx.get("partner_pace_mode", _CareerConstants.PACE_FULL_BROADCAST)), rules
	)
	_check(player_configs.size() == 2, "Career round must configure 2 players (human + AI opponent), got %d" % player_configs.size())
	if player_configs.size() == 2:
		_check(not bool(player_configs[0].get("is_computer", true)), "Player 1 must be human")
		_check(bool(player_configs[1].get("is_computer", false)), "Player 2 must be computer opponent")
		_check(bool(player_configs[1].get("is_career_partner", false)), "Player 2 must be marked as career partner")

	_CareerStore._delete_dir_recursive(test_root)
