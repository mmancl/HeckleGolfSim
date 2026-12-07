extends SceneTree

# Targeted regression test for Career Mode Quick Trace opponent -> human turn handoff.
# Verifies:
# 1. RemoteShotReplayer.cancel() aborts an active replay without teleporting the ball
#    to end_pos, overwriting spawn_position, or emitting replay_finished.
# 2. Quick Trace replay finishes before advancing the turn so the next player's ball
#    stays at their own tee/lie position instead of being clobbered by the opponent's landing spot.
# 3. Skipping a Quick Trace replay via skip_to_end() emits replay_finished once and
#    cleanly hands off to the next player's position.
# 4. course_play.gd, range.gd, and player.gd compile cleanly with the deferral hooks.

const RemoteShotReplayer = preload("res://Player/remote_shot_replayer.gd")

var _tested := false


class MockBall extends Node3D:
	var spawn_position: Vector3 = Vector3.ZERO
	var is_replaying_remote_shot: bool = false
	var state: int = 0
	var prev_physics_pos: Vector3 = Vector3.ZERO
	var curr_physics_pos: Vector3 = Vector3.ZERO


func _initialize() -> void:
	print("=== Running Career Quick Trace Turn Handoff Regression Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	test_cancel_does_not_clobber_next_player_ball()
	test_quick_trace_finish_then_advance_preserves_tee_position()
	test_quick_trace_skip_to_end_advances_cleanly()
	test_scripts_compile_and_expose_deferral_hooks()
	print("ALL CAREER QUICK TRACE TURN HANDOFF TESTS PASSED!")
	quit(0)


func test_cancel_does_not_clobber_next_player_ball() -> void:
	var replayer := RemoteShotReplayer.new()
	var ball := MockBall.new()
	var tee_pos := Vector3(0.0, 1.0, 0.0)
	var opp_end_pos := Vector3(276.0, 2.0, 8.0) # ~302 yd drive

	var finished_count := [0]
	replayer.replay_finished.connect(func(_ev): finished_count[0] += 1)

	replayer.play_remote_shot(ball, {"start": tee_pos, "end": opp_end_pos, "club": "Dr"})
	assert(replayer.is_replaying(), "Replayer should be active after play_remote_shot")
	assert(ball.is_replaying_remote_shot, "Ball should be flagged as replaying")

	# Step partway through replay (~1.5s, where ball_reset_timer previously fired)
	replayer._process(1.5)
	assert(replayer.is_replaying(), "Long drive replay should still be in progress at 1.5s")

	# Simulate active player change cancelling replay and placing human ball on tee
	replayer.cancel()
	ball.spawn_position = tee_pos
	ball.position = tee_pos

	assert(not replayer.is_replaying(), "Replayer must stop after cancel()")
	assert(not ball.is_replaying_remote_shot, "Ball replay flag must clear after cancel()")
	assert(finished_count[0] == 0, "cancel() must NOT emit replay_finished")

	# Step well past original replay duration and confirm human ball is untouched
	for _i in range(20):
		replayer._process(0.5)

	assert(ball.position.is_equal_approx(tee_pos), "Human ball position must remain at tee after cancel()")
	assert(ball.spawn_position.is_equal_approx(tee_pos), "Human spawn_position must remain at tee after cancel()")

	ball.free()
	replayer.free()
	print("  PASS: cancel() prevents clobbering next player's ball")


func test_quick_trace_finish_then_advance_preserves_tee_position() -> void:
	var replayer := RemoteShotReplayer.new()
	var ball := MockBall.new()
	var tee_pos := Vector3(0.0, 1.0, 0.0)
	var opp_end_pos := Vector3(276.0, 2.0, 8.0)

	var human_turn_started := [false]
	replayer.replay_finished.connect(func(_ev):
		# Simulate _on_career_quick_replay_finished -> select_next_player -> _on_active_player_changed(human)
		human_turn_started[0] = true
		ball.spawn_position = tee_pos
		ball.position = tee_pos
	)

	replayer.play_remote_shot(ball, {"start": tee_pos, "end": opp_end_pos, "club": "Dr"})

	# At 1.5s replay is still running; human turn must NOT have started yet
	replayer._process(1.5)
	assert(not human_turn_started[0], "Turn must not advance while Quick Trace replay is still running")

	# Advance past full replay duration (5.5s max)
	replayer._process(5.0)
	assert(human_turn_started[0], "Turn must advance once Quick Trace replay finishes")
	assert(not replayer.is_replaying(), "Replayer must be idle after finishing")
	assert(ball.position.is_equal_approx(tee_pos), "Human ball must be at teebox after turn advance")
	assert(ball.spawn_position.is_equal_approx(tee_pos), "Human spawn_position must be at teebox after turn advance")

	# Subsequent frames must not move the ball back to opp_end_pos
	replayer._process(1.0)
	assert(ball.position.is_equal_approx(tee_pos), "Human ball must stay at teebox on subsequent frames")

	ball.free()
	replayer.free()
	print("  PASS: Quick Trace finishes before turn advance and preserves human tee position")


func test_quick_trace_skip_to_end_advances_cleanly() -> void:
	var replayer := RemoteShotReplayer.new()
	var ball := MockBall.new()
	var tee_pos := Vector3(0.0, 1.0, 0.0)
	var opp_end_pos := Vector3(276.0, 2.0, 8.0)

	var finished_count := [0]
	replayer.replay_finished.connect(func(_ev):
		finished_count[0] += 1
		ball.spawn_position = tee_pos
		ball.position = tee_pos
	)

	replayer.play_remote_shot(ball, {"start": tee_pos, "end": opp_end_pos, "club": "Dr"})
	replayer._process(0.5)
	replayer.skip_to_end()

	assert(finished_count[0] == 1, "skip_to_end() must emit replay_finished exactly once")
	assert(not replayer.is_replaying(), "Replayer must be idle after skip_to_end()")
	assert(ball.position.is_equal_approx(tee_pos), "Human ball must be at teebox after skip_to_end()")

	ball.free()
	replayer.free()
	print("  PASS: skip_to_end() cleanly advances turn to human player's tee position")


func test_scripts_compile_and_expose_deferral_hooks() -> void:
	var range_script: Script = load("res://Courses/Range/range.gd")
	var course_play_script: Script = load("res://Courses/CoursePlay/course_play.gd")
	var player_script: Script = load("res://Player/player.gd")
	assert(range_script != null, "range.gd must compile cleanly")
	assert(course_play_script != null, "course_play.gd must compile cleanly")
	assert(player_script != null, "player.gd must compile cleanly")

	var cp_methods := course_play_script.get_script_method_list().map(func(m): return m["name"])
	assert("_cancel_career_quick_replay" in cp_methods, "course_play.gd must define _cancel_career_quick_replay")
	assert("_on_career_quick_replay_finished" in cp_methods, "course_play.gd must define _on_career_quick_replay_finished")

	var range_props := range_script.get_script_property_list().map(func(p): return p["name"])
	assert("_defer_turn_advance_for_quick_replay" in range_props, "range.gd must define _defer_turn_advance_for_quick_replay")
	assert("_quick_replay_deferred_turn_ready" in range_props, "range.gd must define _quick_replay_deferred_turn_ready")
	print("  PASS: Scripts compile cleanly and expose Quick Trace deferral hooks")
