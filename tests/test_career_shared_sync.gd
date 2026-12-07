extends SceneTree

## Unit tests for WP-04: CareerSyncService (Local Multi-Profile + Mock Cloud Shared Sync).

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")
const _CareerSyncService = preload("res://Utils/Career/career_sync_service.gd")
const _CareerSeasonEngine = preload("res://Utils/Career/career_season_engine.gd")
const _CareerFieldSimulator = preload("res://Utils/Career/career_field_simulator.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")

var _tested := false
var _failed := false


class MockAuth extends Node:
	var paused: bool = false
	var uid: String = "uid_alice"
	func is_cloud_service_paused() -> bool: return paused
	func is_authenticated_any() -> bool: return true
	func get_uid() -> String: return uid


class MockFirestore extends RefCounted:
	var docs: Dictionary = {}
	var query_calls: int = 0
	var list_calls: int = 0
	var set_calls: int = 0
	var force_first_code_collision: bool = true

	func run_query(_collection_id: String, where_filters: Array = [], _order_by: Array = [], _limit: int = 25, _req_auth: bool = false) -> Dictionary:
		query_calls += 1
		if force_first_code_collision and query_calls == 1:
			return {"ok": true, "documents": [{"career_id": "EXISTING_COLLISION"}]}
		var target_code := ""
		for wf in where_filters:
			if str(wf.get("field", "")) == "join_code":
				target_code = str(wf.get("value", ""))
		var found: Array = []
		for p in docs.keys():
			if p.begins_with("careers/") and p.split("/").size() == 2:
				var d: Dictionary = docs[p]
				if str(d.get("join_code", "")) == target_code:
					found.append(d)
		return {"ok": true, "documents": found}

	func set_doc(doc_path: String, fields: Dictionary, update_mask: PackedStringArray = []) -> Dictionary:
		set_calls += 1
		if not update_mask.is_empty() and docs.has(doc_path):
			for k in update_mask:
				docs[doc_path][k] = fields.get(k)
		else:
			docs[doc_path] = fields.duplicate(true)
		return {"ok": true}

	func list_docs(collection_path: String, _page_size: int = 50, _req_auth: bool = true) -> Dictionary:
		list_calls += 1
		var out: Array = []
		for p in docs.keys():
			if p.begins_with(collection_path + "/"):
				out.append(docs[p].duplicate(true))
		return {"ok": true, "documents": out}


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running Career Shared Sync Unit Tests ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_all_tests()


func _run_all_tests() -> void:
	await _test_1_local_multi_profile_and_non_retroactive_lock()
	await _test_2_mock_cloud_join_collision_ttl_pruning_and_budget_pause()

	print("\n=======================================================")
	print("   ALL CAREER SHARED SYNC TESTS PASSED!                ")
	print("=======================================================\n")
	quit(1 if _failed else 0)


func _test_1_local_multi_profile_and_non_retroactive_lock() -> void:
	print("\n--- Test 1: Local Multi-Profile Shared Universe & Non-Retroactive Lock (CH10, CH11) ---")
	var test_root := "user://careers_unit_test_wp04_local"
	_CareerStore._delete_dir_recursive(test_root)
	var store := _CareerStore.new(test_root)
	var sync := _CareerSyncService.new(store)

	var seed_str := "9194028491038472915"
	var cid := "CL_SHARED_1"
	var meta := {
		"career_id": cid, "career_name": "House Tour", "universe_seed_str": seed_str,
		"is_cloud_shared": false, "host_member_key": "local:mike",
		"rules": {"skill_baseline": "mid_handicap", "baseline_offset_strokes": 0.0},
		"members": [
			{"member_key": "local:mike", "profile_id": "mike", "player_name": "Mike"},
			{"member_key": "local:sarah", "profile_id": "sarah", "player_name": "Sarah"},
		],
	}
	store.save_career_meta(meta)

	var st_m := store.create_default_member_state(cid, "local:mike", meta["members"][0])
	var st_s := store.create_default_member_state(cid, "local:sarah", meta["members"][1])
	# Mike already finished S01_AM_E01 and locked his promotion
	st_m["season_events"]["S01_AM_E01"] = {
		"league": "amateur", "status": "finished", "to_par": -3, "gross": 69, "pos": 1,
		"rounds": [[4,4,3,4,4,4,3,4,4, 4,3,4,4,4,4,3,4,4]], "ts": 1000,
	}
	st_m["locked_outcomes"]["S01_AM_E01"] = {"finished_rank": 1, "promoted": true}
	store.save_member_state(cid, "local:mike", st_m)

	# Sarah finishes S01_AM_E01 weeks later with -6
	st_s["season_events"]["S01_AM_E01"] = {
		"league": "amateur", "status": "finished", "to_par": -6, "gross": 66, "pos": 1,
		"rounds": [[3,4,3,4,4,3,3,4,4, 3,3,4,4,4,4,3,4,3]], "ts": 2000,
	}
	store.save_member_state(cid, "local:sarah", st_s)

	# Mike's locked outcome remains intact (CH10), while Sarah sees Mike on leaderboard (CH11)
	var peers_for_sarah := sync.get_peer_entries_for_event(cid, "local:sarah", "S01_AM_E01", 1)
	_check(peers_for_sarah.size() == 1 and str(peers_for_sarah[0]["name"]) == "Mike", "Sarah must see Mike's scorecard in S01_AM_E01")
	_check(int(store.load_member_state(cid, "local:mike")["locked_outcomes"]["S01_AM_E01"]["finished_rank"]) == 1, "Mike's locked outcome must never be retroactively revoked (CH10)")

	# Both share identical AI roster from universe_seed_str
	var r1 := _CareerGolferGenerator.generate_base_roster(seed_str)
	var r2 := _CareerGolferGenerator.generate_base_roster(seed_str)
	_check(str(r1[42]["name"]) == str(r2[42]["name"]), "Shared universe AI roster must be bit-identical")

	_CareerStore._delete_dir_recursive(test_root)
	print("Local multi-profile & non-retroactive lock OK.")


func _test_2_mock_cloud_join_collision_ttl_pruning_and_budget_pause() -> void:
	print("\n--- Test 2: Mock Cloud Collision Retry, 15m TTL, Pruning & Budget Pause (CH23, CH24) ---")
	var test_root := "user://careers_unit_test_wp04_cloud"
	_CareerStore._delete_dir_recursive(test_root)
	var store := _CareerStore.new(test_root)
	var sync := _CareerSyncService.new(store)
	var mock_auth := MockAuth.new()
	var mock_fs := MockFirestore.new()
	sync.auth_override = mock_auth
	sync.firestore_override = mock_fs

	var cid := "C_CLOUD_TEST"
	var mkey := "cloud:uid_alice"
	var meta := {
		"career_id": cid, "career_name": "Cloud Tour", "universe_seed_str": "6194028491038472915",
		"is_cloud_shared": true, "host_member_key": mkey, "created_at": 1700000000,
		"rules": {"skill_baseline": "mid_handicap"},
		"members": [{"member_key": mkey, "profile_id": "p_alice", "player_name": "Alice"}],
	}
	store.save_career_meta(meta)
	var st := store.create_default_member_state(cid, mkey, meta["members"][0])
	# Simulate Season 4 with Seasons 1 & 2 archived (CH23 pruning check)
	st["current_season"] = 4
	st["archived_seasons"] = {
		"1": {"league": "amateur", "events": 4, "wins": 1, "points": 800.0, "events_detail": {"S01_AM_E01": {"rounds": [[4,4,4]]}}},
		"3": {"league": "semi_pro", "events": 8, "wins": 1, "points": 900.0, "events_detail": {"S03_SP_E01": {"rounds": [[3,4,4]]}}},
	}
	st["season_events"] = {"S04_PRO_E01": {"league": "pro", "status": "finished", "to_par": -2, "gross": 70, "rounds": [[4,4,4]]}}
	store.save_member_state(cid, mkey, st)

	var pub_res: Dictionary = await sync.publish_career_to_cloud(cid)
	_check(bool(pub_res.get("ok", false)), "publish_career_to_cloud should succeed after collision retry")
	_check(mock_fs.query_calls == 2, "Expected 2 query calls due to 1st-attempt join code collision retry (CH24)")

	# Verify CH23 rolling window pruning: Season 1 detail excluded, Season 3 + 4 included
	var compact := _CareerSyncService.build_compact_member_payload(st, "uid_alice")
	_check(not compact["recent_events"].has("S01_AM_E01"), "Old Season 1 detail must be pruned from Firestore doc (CH23)")
	_check(compact["recent_events"].has("S03_SP_E01") and compact["recent_events"].has("S04_PRO_E01"), "Recent 2 seasons must be preserved")

	# Verify 15-min pull cache TTL
	var s1: Dictionary = await sync.sync_career_members(cid, false, 1000.0)
	_check(bool(s1["ok"]) and mock_fs.list_calls == 1, "First sync hits Firestore")
	var s2: Dictionary = await sync.sync_career_members(cid, false, 1200.0)
	_check(bool(s2["cached"]) and mock_fs.list_calls == 1, "Sync inside 15-min TTL must return cached with 0 reads")

	# Verify budget pause queues locally in sync_dirty.json without failing gameplay
	mock_auth.paused = true
	var push_paused: Dictionary = await sync.push_member_progress(cid, mkey)
	_check(not bool(push_paused["ok"]) and bool(push_paused.get("queued_offline", false)), "Budget pause must queue offline")
	_check(mkey in store.load_sync_dirty(cid), "sync_dirty.json must record dirty member key")

	mock_auth.free()
	_CareerStore._delete_dir_recursive(test_root)
	print("Mock cloud collision retry, TTL, pruning & budget pause OK.")
