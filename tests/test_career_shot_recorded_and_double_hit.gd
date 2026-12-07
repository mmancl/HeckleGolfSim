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
	print("=== Running Career Shot Recorded & Double-Hit Guard Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_all_tests()


func _run_all_tests() -> void:
	await _test_career_shot_recorded_no_type_crash()
	await _test_player_double_hit_guard()

	print("\n=======================================================")
	if _failed:
		print("   TESTS FAILED!                                       ")
		quit(1)
	else:
		print("   ALL TARGETED TESTS PASSED!                          ")
		quit(0)


func _test_career_shot_recorded_no_type_crash() -> void:
	print("[Test 1] _on_career_shot_recorded with Array[Dictionary] leaderboard...")
	var cm := root.get_node_or_null("CareerManager")
	if cm == null:
		_check(false, "CareerManager autoload must be present")
		return

	var test_root := "user://careers_unit_test_shot_rec"
	_CareerStore._delete_dir_recursive(test_root)
	cm.set_store_for_testing(_CareerStore.new(test_root))

	var c_res: Dictionary = cm.create_career({
		"career_name": "ShotRecTestCareer",
		"player_name": "TestPro",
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
	_check(not ctx.is_empty(), "Round context should be created")

	var course_play_script: GDScript = load("res://Courses/CoursePlay/course_play.gd")
	_check(course_play_script != null, "course_play.gd must compile and load cleanly")
	if course_play_script == null:
		return

	var cp: Node = course_play_script.new()
	var hud: Control = _CareerBroadcastHUD.new()
	root.add_child(hud)
	cp.set("_career_broadcast_hud", hud)
	root.add_child(cp)

	var mp := root.get_node_or_null("MultiplayerManager")
	if mp != null:
		var p_arr: Array[Dictionary] = [{"name": "TestPro", "is_computer": false, "strokes": 1, "total_strokes": 1}]
		mp.players = p_arr
		mp.current_hole_index = 0

	# Directly invoke _on_career_shot_recorded (the exact crash site in course_play.gd:6082)
	cp.call("_on_career_shot_recorded", {}, {})
	_check(mc.last_leaderboard_snapshot is Array, "Leaderboard snapshot should remain Array[Dictionary]")
	_check(mc.last_leaderboard_snapshot.size() > 0, "Leaderboard snapshot should be populated")

	hud.queue_free()
	cp.queue_free()


func _test_player_double_hit_guard() -> void:
	print("[Test 2] Player double-hit guard while ball is not at REST...")
	var player_script: GDScript = load("res://Player/player.gd")
	var ball_script: GDScript = load("res://Player/ball.gd")
	_check(player_script != null and ball_script != null, "player.gd and ball.gd must compile and load cleanly")
	if player_script == null or ball_script == null:
		return

	var player: Node = player_script.new()
	root.add_child(player)
	var ball: Node = player.get("ball")
	_check(ball != null, "Player._ready() should initialize ball")

	# Simulate ball already in FLIGHT
	ball.set("state", PhysicsEnums.BallState.FLIGHT)
	var hit_counter := {"count": 0}
	player.connect("manual_hit", func(): hit_counter["count"] += 1)

	player.call("manual_hit_shot")
	_check(hit_counter["count"] == 0, "manual_hit_shot() must be ignored when ball.state == FLIGHT")

	# Simulate ball in ROLLOUT
	ball.set("state", PhysicsEnums.BallState.ROLLOUT)
	player.call("manual_hit_shot")
	_check(hit_counter["count"] == 0, "manual_hit_shot() must be ignored when ball.state == ROLLOUT")

	# _on_range_ui_hit_shot while in FLIGHT must not modify track_points
	player.set("track_points", false)
	ball.set("state", PhysicsEnums.BallState.FLIGHT)
	player.call("_on_range_ui_hit_shot", {"Speed": 100.0, "VLA": 15.0, "HLA": 0.0, "TotalSpin": 3000.0, "Club": "7i"})
	_check(not bool(player.get("track_points")), "_on_range_ui_hit_shot() must be ignored when ball.state == FLIGHT")

	# When ball is at REST, manual_hit_shot() proceeds
	ball.set("state", PhysicsEnums.BallState.REST)
	player.call("manual_hit_shot")
	_check(hit_counter["count"] == 1, "manual_hit_shot() must succeed when ball.state == REST")

	player.queue_free()
