extends SceneTree

# Targeted verification tests for:
# 1. Pin Seeker achievement definition & badge asset
# 2. Non-putting flagstick hit unlocking rules (rejects putting & non-hits)
# 3. Grand Slam Champion requires hit_flagstick
# 4. GolfBall real physics collision with FlagstickCollider (putting vs non-putting) & reset

const FlagBuilder = preload("res://Courses/Range/flag_builder.gd")

func _initialize() -> void:
	call_deferred("_run_all")

func _run_all() -> void:
	print("\n=======================================================")
	print("  Running Pin Seeker (Hit Flagstick) Achievement Tests")
	print("=======================================================\n")

	var mgr = _get_test_mgr()
	var had_save := FileAccess.file_exists(mgr.SAVE_PATH)
	var orig_save := ""
	if had_save:
		var rf := FileAccess.open(mgr.SAVE_PATH, FileAccess.READ)
		if rf != null:
			orig_save = rf.get_as_text()

	test_definition_and_badge()
	test_unlock_rules()
	test_grand_slam_requires_hit_flagstick()
	await test_ball_flagstick_collision_tracking()

	# Restore original player_achievements.json so user save data stays untouched
	if had_save:
		var wf := FileAccess.open(mgr.SAVE_PATH, FileAccess.WRITE)
		if wf != null:
			wf.store_string(orig_save)
	elif FileAccess.file_exists(mgr.SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(mgr.SAVE_PATH))

	print("\n=======================================================")
	print("  ALL PIN SEEKER ACHIEVEMENT TESTS PASSED!")
	print("=======================================================")
	quit(0)

func _get_test_mgr() -> Node:
	var ach_mgr = root.get_node_or_null("AchievementManager")
	if ach_mgr == null:
		ach_mgr = load("res://Utils/AchievementManager.gd").new()
		ach_mgr.name = "AchievementManager"
		root.add_child(ach_mgr)
	return ach_mgr

func test_definition_and_badge() -> void:
	print("--- Test 1: Achievement Definition & Badge ---")
	var mgr = _get_test_mgr()
	assert(mgr.achievements_db.has("hit_flagstick"), "achievements_db must contain 'hit_flagstick'")
	var ach: Dictionary = mgr.achievements_db["hit_flagstick"]
	assert(ach.get("title") == "Pin Seeker", "Title must be 'Pin Seeker'")
	assert(ach.get("category") == "Special", "Category must be 'Special'")
	assert(ach.get("rarity") == "Rare", "Rarity must be 'Rare'")
	var badge_path: String = str(ach.get("badge_path", ""))
	assert(FileAccess.file_exists(badge_path), "Badge SVG file must exist at %s" % badge_path)

	var found := false
	for entry in mgr.get_all_achievements():
		if entry.get("id") == "hit_flagstick":
			found = true
			break
	assert(found, "'hit_flagstick' must appear in get_all_achievements()")
	print("  PASS: 'hit_flagstick' defined, listed, and badge exists.")

func test_unlock_rules() -> void:
	print("\n--- Test 2: Non-Putting Flagstick Unlock Rules ---")
	var mgr = _get_test_mgr()
	var p := "PinSeekerTester"
	mgr._player_data[p] = {}

	assert(not mgr.check_flagstick_hit_achievement("", true, false), "Empty player name must be rejected")
	assert(not mgr.check_flagstick_hit_achievement(p, false, false), "Non-hit must NOT unlock")
	assert(not mgr.is_unlocked(p, "hit_flagstick"), "Should stay locked after non-hit")

	assert(not mgr.check_flagstick_hit_achievement(p, true, true), "Putting shot must NOT unlock")
	assert(not mgr.is_unlocked(p, "hit_flagstick"), "Should stay locked on putting shot")

	assert(mgr.check_flagstick_hit_achievement(p, true, false), "Non-putting flagstick hit MUST unlock")
	assert(mgr.is_unlocked(p, "hit_flagstick"), "'hit_flagstick' must be unlocked")
	assert(not mgr.check_flagstick_hit_achievement(p, true, false), "Duplicate unlock must return false")
	print("  PASS: Unlock rules reject putts/non-hits and unlock once on non-putting hit.")

func test_grand_slam_requires_hit_flagstick() -> void:
	print("\n--- Test 3: Grand Slam Champion Includes hit_flagstick ---")
	var mgr = _get_test_mgr()
	var p := "GrandSlamPinTester"
	mgr._player_data[p] = {}

	for aid in mgr.achievements_db.keys():
		if aid != "hit_flagstick" and aid != "all_achievements":
			mgr.unlock_achievement(p, aid)
	assert(not mgr.is_unlocked(p, "all_achievements"), "all_achievements must NOT unlock without hit_flagstick")

	mgr.unlock_achievement(p, "hit_flagstick")
	assert(mgr.is_unlocked(p, "all_achievements"), "all_achievements MUST unlock once hit_flagstick is unlocked")
	print("  PASS: Grand Slam Champion requires hit_flagstick.")

func test_ball_flagstick_collision_tracking() -> void:
	print("\n--- Test 4: GolfBall Flagstick Collision Tracking ---")
	var pin := Node3D.new()
	pin.name = "FlagPin"
	root.add_child(pin)
	FlagBuilder.build_flag_pin(pin, 3.0, Color(0.95, 0.12, 0.12), 0.054, "Low")
	pin.global_position = Vector3(1.0, 0.0, 0.0)

	var ball = load("res://Player/ball.gd").new()
	root.add_child(ball)
	await physics_frame
	await physics_frame

	assert(not ball.hit_flagstick_this_shot, "hit_flagstick_this_shot must start false")

	# Case A: Putting shot colliding with flagstick -> must NOT set flag
	ball.global_position = Vector3(0.85, 0.5, 0.0)
	ball.velocity = Vector3(2.0, 0.0, 0.0)
	ball.is_putt = true
	ball.state = PhysicsEnums.BallState.ROLLOUT
	var col_putt = ball.move_and_collide(Vector3(0.3, 0.0, 0.0), false, 0.0005)
	assert(col_putt != null, "Ball should collide with enabled FlagstickCollider for test setup")
	ball._handle_collision(col_putt, true, Vector3(2.0, 0.0, 0.0))
	assert(not ball.hit_flagstick_this_shot, "Putting shot must NOT set hit_flagstick_this_shot")
	print("  PASS: Putting shot hitting flagstick does NOT set hit_flagstick_this_shot.")

	# Case B: Non-putting shot colliding with flagstick -> MUST set flag
	ball.reset()
	ball.global_position = Vector3(0.85, 0.5, 0.0)
	ball.velocity = Vector3(5.0, 0.0, 0.0)
	ball.is_putt = false
	ball.state = PhysicsEnums.BallState.FLIGHT
	var col_hit = ball.move_and_collide(Vector3(0.3, 0.0, 0.0), false, 0.0005)
	assert(col_hit != null, "Non-putting ball must collide with FlagstickCollider")
	ball._handle_collision(col_hit, false, Vector3(5.0, 0.0, 0.0))
	assert(ball.hit_flagstick_this_shot, "Non-putting flagstick hit MUST set hit_flagstick_this_shot")
	print("  PASS: Non-putting shot hitting flagstick sets hit_flagstick_this_shot.")

	# Case C: reset() clears flag
	ball.reset()
	assert(not ball.hit_flagstick_this_shot, "reset() must clear hit_flagstick_this_shot")
	print("  PASS: reset() clears hit_flagstick_this_shot.")

	ball.queue_free()
	pin.queue_free()
