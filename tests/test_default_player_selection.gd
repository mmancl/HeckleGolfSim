extends SceneTree

## Unit tests for default player selection in Range and Course Play:
## - Defaults to the primary cloud profile on the device when one exists
## - Falls back to the player with the most hits / play history when no primary cloud profile is set
## - Falls back to "Player 1" when no players are registered

var _tested := false


func _initialize() -> void:
	print("=== Running Default Player Selection Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_tests()


func _backup_user_files() -> Dictionary:
	var paths := [
		"user://players_registry.json",
		"user://player_club_stats.json",
		"user://match_history.json",
		"user://cloud_sync_state.json",
	]
	var snap := {}
	for p in paths:
		if FileAccess.file_exists(p):
			var f := FileAccess.open(p, FileAccess.READ)
			if f != null:
				snap[p] = f.get_as_text()
				f.close()
		else:
			snap[p] = null
	return snap


func _restore_user_files(snap: Dictionary) -> void:
	for p in snap.keys():
		var val = snap[p]
		if val == null:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		else:
			var f := FileAccess.open(p, FileAccess.WRITE)
			if f != null:
				f.store_string(str(val))
				f.close()


func _run_tests() -> void:
	var backup := _backup_user_files()
	var mp = root.get_node_or_null("MultiplayerManager")
	if mp == null:
		printerr("FAIL: MultiplayerManager autoload not found")
		_restore_user_files(backup)
		quit(1)
		return

	var failed := false

	# Clear match history so hit counts determine fallback cleanly
	if FileAccess.file_exists("user://match_history.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://match_history.json"))

	# Test 1: Primary cloud profile takes precedence over player with most hits
	var registry: Array[Dictionary] = [
		{"name": "HeavyHitter", "link_role": "none", "cloud_uid": ""},
		{"name": "LinkedFriend", "link_role": "linked", "cloud_uid": "uid_friend"},
		{"name": "PrimaryOwner", "link_role": "primary", "cloud_uid": "uid_primary"},
	]
	mp.save_registered_players(registry)

	var stats := {
		"HeavyHitter": {
			"Dr": [{"id": "s1"}, {"id": "s2"}, {"id": "s3"}, {"id": "s4"}, {"id": "s5"}],
			"7i": [{"id": "s6"}, {"id": "s7"}],
		},
		"LinkedFriend": {
			"Dr": [{"id": "s8"}, {"id": "s9"}, {"id": "s10"}],
		},
		"PrimaryOwner": {},
	}
	mp.save_global_club_stats(stats)

	var range_def: String = mp.get_default_range_profile_name()
	var course_def: String = mp.get_default_player_name()
	if range_def != "PrimaryOwner":
		printerr("FAIL Test 1 (Range): Expected 'PrimaryOwner', got '%s'" % range_def)
		failed = true
	if course_def != "PrimaryOwner":
		printerr("FAIL Test 1 (Course): Expected 'PrimaryOwner', got '%s'" % course_def)
		failed = true
	print("Test 1 (Primary cloud profile overrides most hits): range=%s course=%s" % [range_def, course_def])

	# Test 2: No primary cloud profile -> falls back to player with most hits
	mp.set_primary_player("")
	range_def = mp.get_default_range_profile_name()
	course_def = mp.get_default_player_name()
	if range_def != "HeavyHitter":
		printerr("FAIL Test 2 (Range): Expected 'HeavyHitter', got '%s'" % range_def)
		failed = true
	if course_def != "HeavyHitter":
		printerr("FAIL Test 2 (Course): Expected 'HeavyHitter', got '%s'" % course_def)
		failed = true
	print("Test 2 (Fallback to most hits when no primary): range=%s course=%s" % [range_def, course_def])

	# Test 3: Setting a different primary cloud profile switches both defaults
	mp.set_primary_player("LinkedFriend", "uid_new_primary")
	range_def = mp.get_default_range_profile_name()
	course_def = mp.get_default_player_name()
	if range_def != "LinkedFriend":
		printerr("FAIL Test 3 (Range): Expected 'LinkedFriend', got '%s'" % range_def)
		failed = true
	if course_def != "LinkedFriend":
		printerr("FAIL Test 3 (Course): Expected 'LinkedFriend', got '%s'" % course_def)
		failed = true
	print("Test 3 (Switching primary updates both defaults): range=%s course=%s" % [range_def, course_def])

	# Test 4: Empty registry falls back to "Player 1"
	var empty_reg: Array[Dictionary] = []
	mp.save_registered_players(empty_reg)
	range_def = mp.get_default_range_profile_name()
	course_def = mp.get_default_player_name()
	if range_def != "Player 1":
		printerr("FAIL Test 4 (Range): Expected 'Player 1', got '%s'" % range_def)
		failed = true
	if course_def != "Player 1":
		printerr("FAIL Test 4 (Course): Expected 'Player 1', got '%s'" % course_def)
		failed = true
	print("Test 4 (Empty registry fallback): range=%s course=%s" % [range_def, course_def])

	_restore_user_files(backup)

	if failed:
		printerr("DEFAULT PLAYER SELECTION TESTS FAILED!")
		quit(1)
		return

	print("ALL DEFAULT PLAYER SELECTION TESTS PASSED!")
	quit(0)
