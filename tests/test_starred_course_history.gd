extends SceneTree

# Targeted Unit Test for Starred Course History, 25-Star Cap, and 50-Match Per-Player Limit

const TEST_DIR := "user://test_starred_history_tmp"

func _clean_dir(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var fn = dir.get_next()
	while fn != "":
		if not dir.current_is_dir():
			DirAccess.remove_absolute(dir_path.path_join(fn))
		fn = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)


func _write_mock_match(dir_path: String, match_id: String, unix_time: float, player_names: Array, starred: bool = false, course_title: String = "Test Course") -> void:
	DirAccess.make_dir_recursive_absolute(dir_path)
	var players_arr: Array = []
	for p_name in player_names:
		players_arr.append({
			"name": p_name,
			"active": true,
			"is_remote": false,
			"hole_scores": {"Hole 01": 4},
			"total_strokes": 4
		})
	var data := {
		"match_id": match_id,
		"course_title": course_title,
		"is_finished": true,
		"unix_time": unix_time,
		"formatted_date": "2026-11-29 12:00:00",
		"game_mode": "Standard",
		"players": players_arr,
		"hole_ids": ["Hole 01"],
		"hole_pars": {"Hole 01": 4},
		"starred": starred
	}
	var f = FileAccess.open(dir_path.path_join(match_id + ".json"), FileAccess.WRITE)
	assert(f != null, "Failed to write mock match file: %s" % match_id)
	f.store_string(JSON.stringify(data, "\t", false))
	f.close()


func _list_match_ids(dir_path: String) -> Array[String]:
	var ids: Array[String] = []
	var dir = DirAccess.open(dir_path)
	if dir == null:
		return ids
	dir.list_dir_begin()
	var fn = dir.get_next()
	while fn != "":
		if not dir.current_is_dir() and fn.ends_with(".json"):
			ids.append(fn.get_basename())
		fn = dir.get_next()
	dir.list_dir_end()
	return ids


func _initialize() -> void:
	print("\n=======================================================")
	print("STARTING TEST: Starred Course History & Per-Player Limits")
	print("=======================================================")

	var mp = root.get_node_or_null("MultiplayerManager")
	assert(mp != null, "MultiplayerManager autoload must be present")
	assert(mp.MAX_HISTORY_PER_PLAYER == 50, "MAX_HISTORY_PER_PLAYER must be 50")
	assert(mp.MAX_STARRED_HISTORY_PER_PLAYER == 25, "MAX_STARRED_HISTORY_PER_PLAYER must be 25")

	# Test 1: 60 unstarred matches for Alice -> pruned to 50 newest
	print("\n--- Test 1: 60 unstarred matches pruned to 50 newest ---")
	_clean_dir(TEST_DIR)
	for i in range(60):
		_write_mock_match(TEST_DIR, "alice_u_%02d" % i, 1000.0 + i, ["Alice"], false)
	mp._enforce_history_limit(TEST_DIR)
	var remaining_1 = _list_match_ids(TEST_DIR)
	assert(remaining_1.size() == 50, "Expected 50 remaining matches, got %d" % remaining_1.size())
	assert(not remaining_1.has("alice_u_00"), "Oldest match alice_u_00 must be pruned")
	assert(not remaining_1.has("alice_u_09"), "10th oldest match alice_u_09 must be pruned")
	assert(remaining_1.has("alice_u_10"), "alice_u_10 must be kept")
	assert(remaining_1.has("alice_u_59"), "Newest match alice_u_59 must be kept")
	print("  PASS: 60 unstarred matches pruned to 50 newest.")

	# Test 2: 25 oldest starred + 35 newer unstarred -> keeps all 25 starred + 25 newest unstarred (50 total)
	print("\n--- Test 2: 25 starred + 35 unstarred -> 50 total (25 starred + 25 newest unstarred) ---")
	_clean_dir(TEST_DIR)
	for i in range(25):
		_write_mock_match(TEST_DIR, "alice_s_%02d" % i, 100.0 + i, ["Alice"], true)
	for i in range(35):
		_write_mock_match(TEST_DIR, "alice_u_%02d" % i, 2000.0 + i, ["Alice"], false)
	mp._enforce_history_limit(TEST_DIR)
	var remaining_2 = _list_match_ids(TEST_DIR)
	assert(remaining_2.size() == 50, "Expected 50 total matches for Alice, got %d" % remaining_2.size())
	for i in range(25):
		assert(remaining_2.has("alice_s_%02d" % i), "Starred match alice_s_%02d must never be pruned" % i)
	for i in range(10):
		assert(not remaining_2.has("alice_u_%02d" % i), "Old unstarred match alice_u_%02d must be pruned" % i)
	for i in range(10, 35):
		assert(remaining_2.has("alice_u_%02d" % i), "Recent unstarred match alice_u_%02d must be kept" % i)
	print("  PASS: 25 starred + 25 newest unstarred = 50 total.")

	# Test 3: 25 starred cap enforcement via set_match_starred
	print("\n--- Test 3: Max 25 starred cap enforced on set_match_starred ---")
	var cap_res: Dictionary = mp.set_match_starred("alice_u_34", true, TEST_DIR)
	assert(cap_res.get("ok", true) == false, "Starring a 26th match for Alice must fail")
	assert(cap_res.get("limit_reached", false) == true, "limit_reached must be true")
	assert(mp.get_starred_match_count_for_player("Alice", TEST_DIR) == 25, "Alice must still have 25 starred matches")

	# Unstar one, then star alice_u_34 -> should succeed
	var unstar_res: Dictionary = mp.set_match_starred("alice_s_00", false, TEST_DIR)
	assert(unstar_res.get("ok", false) == true, "Unstarring alice_s_00 must succeed")
	assert(mp.get_starred_match_count_for_player("Alice", TEST_DIR) == 24, "Alice should now have 24 starred matches")

	var star_res: Dictionary = mp.set_match_starred("alice_u_34", true, TEST_DIR)
	assert(star_res.get("ok", false) == true, "Starring alice_u_34 after unstarring one must succeed")
	assert(mp.get_starred_match_count_for_player("Alice", TEST_DIR) == 25, "Alice should be back at 25 starred matches")
	print("  PASS: 25-star cap enforced and unstar->star works cleanly.")

	# Test 4: 10 starred + 45 unstarred -> keeps 10 starred + 40 newest unstarred (50 total)
	print("\n--- Test 4: 10 starred + 45 unstarred -> 50 total ---")
	_clean_dir(TEST_DIR)
	for i in range(10):
		_write_mock_match(TEST_DIR, "p_s_%02d" % i, 500.0 + i, ["PlayerOne"], true)
	for i in range(45):
		_write_mock_match(TEST_DIR, "p_u_%02d" % i, 1000.0 + i, ["PlayerOne"], false)
	mp._enforce_history_limit(TEST_DIR)
	var remaining_4 = _list_match_ids(TEST_DIR)
	assert(remaining_4.size() == 50, "Expected 50 total matches, got %d" % remaining_4.size())
	assert(mp.get_starred_match_count_for_player("PlayerOne", TEST_DIR) == 10, "All 10 starred matches must remain")
	assert(not remaining_4.has("p_u_00") and not remaining_4.has("p_u_04"), "5 oldest unstarred matches must be pruned")
	assert(remaining_4.has("p_u_05") and remaining_4.has("p_u_44"), "40 newest unstarred matches must be kept")
	print("  PASS: 10 starred + 40 unstarred = 50 total.")

	# Test 5: Per-player isolation (Alice 50 + Bob 50 = 100 total on disk)
	print("\n--- Test 5: Per-player isolation (Alice 50 + Bob 50) ---")
	_clean_dir(TEST_DIR)
	for i in range(25):
		_write_mock_match(TEST_DIR, "a_s_%02d" % i, 100.0 + i, ["Alice"], true)
	for i in range(30):
		_write_mock_match(TEST_DIR, "a_u_%02d" % i, 1000.0 + i, ["Alice"], false)
	for i in range(5):
		_write_mock_match(TEST_DIR, "b_s_%02d" % i, 200.0 + i, ["Bob"], true)
	for i in range(50):
		_write_mock_match(TEST_DIR, "b_u_%02d" % i, 2000.0 + i, ["Bob"], false)
	mp._enforce_history_limit(TEST_DIR)
	var counts = mp.get_history_counts_by_player(TEST_DIR)
	assert(counts["alice"]["total"] == 50 and counts["alice"]["starred"] == 25, "Alice must have 50 total (25 starred), got %s" % str(counts["alice"]))
	assert(counts["bob"]["total"] == 50 and counts["bob"]["starred"] == 5, "Bob must have 50 total (5 starred), got %s" % str(counts["bob"]))
	print("  PASS: Alice and Bob each independently keep 50 matches.")

	# Test 6: clear_unstarred_history preserves all starred matches
	print("\n--- Test 6: clear_unstarred_history preserves starred matches ---")
	var clear_res: Dictionary = mp.clear_unstarred_history(TEST_DIR)
	assert(clear_res["deleted"] == 70, "Expected 70 unstarred deleted (25 Alice + 45 Bob), got %d" % clear_res["deleted"])
	assert(clear_res["kept_starred"] == 30, "Expected 30 starred kept (25 Alice + 5 Bob), got %d" % clear_res["kept_starred"])
	var after_clear = _list_match_ids(TEST_DIR)
	assert(after_clear.size() == 30, "Only the 30 starred matches should remain")
	print("  PASS: clear_unstarred_history deleted all unstarred and kept all starred.")

	# Test 7: HistoryMenu UI star toggle, filter, and delete protection
	print("\n--- Test 7: HistoryMenu UI integration ---")
	_clean_dir(TEST_DIR)
	_write_mock_match(TEST_DIR, "ui_m1", 100.0, ["Alice"], true, "Pebble Beach")
	_write_mock_match(TEST_DIR, "ui_m2", 200.0, ["Alice"], false, "Augusta National")

	var history_script = load("res://UI/HistoryMenu/history_menu.gd")
	assert(history_script != null, "history_menu.gd must load")
	var history_menu = Control.new()
	history_menu.set_script(history_script)
	history_menu.history_dir_path = TEST_DIR
	root.add_child(history_menu)
	history_menu._ready()

	assert(history_menu.matches_list_vbox.get_child_count() == 2, "All view must render 2 match cards")
	assert(history_menu._filter_all_btn.text == "All (2)", "All button text mismatch: %s" % history_menu._filter_all_btn.text)
	assert(history_menu._filter_starred_btn.text == "★ Favorited (1)", "Favorited button text mismatch: %s" % history_menu._filter_starred_btn.text)

	# Switch to Starred filter
	history_menu._filter_starred_only = true
	history_menu._render_history_list()
	var visible_starred_cards: int = 0
	var starred_delete_disabled: bool = false
	for child in history_menu.matches_list_vbox.get_children():
		if not child.is_queued_for_deletion():
			visible_starred_cards += 1
			var del_btn = child.find_child("DeleteButton", true, false)
			if del_btn != null and del_btn.disabled:
				starred_delete_disabled = true
	assert(visible_starred_cards == 1, "Starred filter must show 1 card, got %d" % visible_starred_cards)
	assert(starred_delete_disabled, "Delete button on starred match must be disabled")

	# Clear unstarred via menu
	history_menu._filter_starred_only = false
	history_menu._confirm_clear_unstarred()
	var after_ui_clear = _list_match_ids(TEST_DIR)
	assert(after_ui_clear.size() == 1 and after_ui_clear[0] == "ui_m1", "Clear unstarred must keep ui_m1")

	history_menu.queue_free()
	_clean_dir(TEST_DIR)

	print("\n=======================================================")
	print("ALL STARRED COURSE HISTORY TESTS PASSED!")
	print("=======================================================")
	quit(0)
