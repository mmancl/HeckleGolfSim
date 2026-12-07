extends Node

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerRNG = preload("res://Utils/Career/career_rng.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")

## CareerManager Autoload — Central coordinator for Virtual Career Mode ("Chasing Legends").
## Exposes stable signals, vault lifecycle, universe queries, and round entry/exit contracts
## delegating via lazy ResourceLoader checks to Phase 1/2 sub-services.

signal career_list_changed()
signal active_career_changed(career_id: String, member_key: String)
signal career_state_updated(career_id: String, member_key: String)
signal venue_prep_progress(course_title: String, message: String, pct: float)
signal venue_prep_finished(course_title: String, success: bool, error_msg: String)
signal shared_career_synced(career_id: String, success: bool)
signal broadcast_event_emitted(event_dict: Dictionary)

var active_career_id: String = ""
var active_member_key: String = ""
var is_career_match_running: bool = false
var pending_hub_return_context: Dictionary = {} # Hole CH19: TrainingArena return target

var _store: _CareerStore = _CareerStore.new()
var _base_roster_cache: Dictionary = {} # career_id -> Array[Dictionary]

# Lazily loaded Phase 1 / Phase 2 sub-service instances (duck-typed)
var _course_service: Variant = null
var _season_engine: Variant = null
var _field_simulator: Variant = null
var _rivals_engine: Variant = null
var _caddie_analytics: Variant = null
var _sync_service: Variant = null
var _match_controller: Variant = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var idx := _store.load_careers_index()
	active_career_id = str(idx.get("active_career_id", ""))
	active_member_key = str(idx.get("active_member_key", ""))
	if not active_career_id.is_empty():
		var meta := _store.load_career_meta(active_career_id)
		if meta.is_empty():
			active_career_id = ""
			active_member_key = ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if is_career_match_running:
			save_mid_round_checkpoint(false)


# ── Store & Sub-Service Accessors ─────────────────────────────────────────────

func get_store() -> _CareerStore:
	return _store


func set_store_for_testing(custom_store: _CareerStore) -> void:
	_store = custom_store
	_base_roster_cache.clear()
	var idx := _store.load_careers_index()
	active_career_id = str(idx.get("active_career_id", ""))
	active_member_key = str(idx.get("active_member_key", ""))


func _load_service_instance(script_path: String, cached: Variant) -> Variant:
	if cached != null:
		return cached
	if ResourceLoader.exists(script_path):
		var script_res = load(script_path)
		if script_res != null and script_res.has_method("new"):
			return script_res.new()
	return null


func get_course_service() -> Variant:
	_course_service = _load_service_instance("res://Utils/Career/career_course_service.gd", _course_service)
	return _course_service


func get_season_engine() -> Variant:
	_season_engine = _load_service_instance("res://Utils/Career/career_season_engine.gd", _season_engine)
	return _season_engine


func get_field_simulator() -> Variant:
	_field_simulator = _load_service_instance("res://Utils/Career/career_field_simulator.gd", _field_simulator)
	return _field_simulator


func get_rivals_engine() -> Variant:
	_rivals_engine = _load_service_instance("res://Utils/Career/career_rivals_and_legacy.gd", _rivals_engine)
	return _rivals_engine


func get_caddie_analytics() -> Variant:
	_caddie_analytics = _load_service_instance("res://Utils/Career/career_caddie_analytics.gd", _caddie_analytics)
	return _caddie_analytics


func get_sync_service() -> Variant:
	_sync_service = _load_service_instance("res://Utils/Career/career_sync_service.gd", _sync_service)
	return _sync_service


func get_match_controller() -> Variant:
	_match_controller = _load_service_instance("res://Utils/Career/career_match_controller.gd", _match_controller)
	return _match_controller


# ── Vault & Lifecycle ─────────────────────────────────────────────────────────

func list_careers_for_local_user() -> Array[Dictionary]:
	return _store.list_career_summaries()


func _generate_join_code() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var out := ""
	for i in range(6):
		out += _CareerConstants.CODE_ALPHABET[rng.randi() % _CareerConstants.CODE_ALPHABET.length()]
	return out


func _resolve_local_profile_info(player_name: String) -> Dictionary:
	var reg := MultiplayerManager.get_registered_players()
	for p in reg:
		if str(p.get("name", "")).strip_edges().to_lower() == player_name.strip_edges().to_lower():
			return {
				"profile_id": str(p.get("profile_id", "")),
				"player_name": str(p.get("name", player_name)),
				"avatar": str(p.get("avatar", _CareerGolferGenerator.get_avatar_path(1))),
				"preferred_tee": str(p.get("preferred_tee", "Blue")),
				"cloud_uid": str(p.get("cloud_uid", "")),
			}
	return {
		"profile_id": MultiplayerManager.generate_uuid_v4(),
		"player_name": player_name if not player_name.strip_edges().is_empty() else "Player",
		"avatar": _CareerGolferGenerator.get_avatar_path(1),
		"preferred_tee": "Blue",
		"cloud_uid": "",
	}


func _resolve_member_key_for_profile(profile_info: Dictionary, is_cloud: bool) -> String:
	if is_cloud and has_node("/root/CloudAuth"):
		var ca = get_node("/root/CloudAuth")
		if ca.has_method("is_authenticated_any") and ca.is_authenticated_any() and ca.has_method("get_uid"):
			var uid := str(ca.get_uid()).strip_edges()
			if not uid.is_empty():
				return "cloud:%s" % uid
	var pid := str(profile_info.get("profile_id", "")).strip_edges()
	if pid.is_empty():
		pid = MultiplayerManager.generate_uuid_v4()
	return "local:%s" % pid


func create_career(config: Dictionary) -> Dictionary:
	var player_name: String = str(config.get("player_name", "Player")).strip_edges()
	if player_name.is_empty():
		player_name = "Player"

	var is_cloud: bool = bool(config.get("is_cloud_shared", false))
	var profile_info := _resolve_local_profile_info(player_name)
	var host_key: String = str(config.get("host_member_key", _resolve_member_key_for_profile(profile_info, is_cloud)))
	var now: int = int(Time.get_unix_time_from_system())
	var seed_str: String = str(config.get("universe_seed_str", _CareerRNG.generate_new_seed_str()))
	var join_code: String = str(config.get("join_code", _generate_join_code() if is_cloud else ""))
	var career_id: String = str(config.get("career_id", ""))
	if career_id.is_empty():
		if is_cloud:
			career_id = "C_%s_%d" % [join_code, now]
		else:
			var short_id := seed_str.substr(0, 6)
			career_id = "CL_%s_%d" % [short_id, now]

	var career_name: String = str(config.get("career_name", "%s's Pro Journey" % player_name)).strip_edges()
	if career_name.is_empty():
		career_name = "%s's Pro Journey" % player_name

	var starting_league: String = str(config.get("starting_league", _CareerConstants.LEAGUE_AMATEUR))
	if not (starting_league in _CareerConstants.LEAGUE_ORDER):
		starting_league = _CareerConstants.LEAGUE_AMATEUR

	var allow_mulligans: bool = bool(config.get("allow_mulligans", false))
	if is_cloud and not bool(config.get("casual_shared", false)):
		allow_mulligans = false

	var rules := {
		"skill_baseline": str(config.get("skill_baseline", "mid_handicap")),
		"baseline_offset_strokes": float(config.get("baseline_offset_strokes", 0.0)),
		"season_length_preset": str(config.get("season_length_preset", "standard")),
		"amateur_rounds": int(config.get("amateur_rounds", 1)),
		"regular_rounds": int(config.get("regular_rounds", 2)),
		"major_rounds": int(config.get("major_rounds", 4)),
		"hole_length": str(config.get("hole_length", "Full 18")),
		"prefer_downloaded_courses": bool(config.get("prefer_downloaded_courses", true)),
		"allow_mulligans": allow_mulligans,
		"force_gimmes": bool(config.get("force_gimmes", false)),
		"gimme_distance_ft": float(config.get("gimme_distance_ft", 4.0)),
		"default_partner_pace": str(config.get("default_partner_pace", _CareerConstants.PACE_FULL_BROADCAST)),
	}

	var members: Array = [{
		"member_key": host_key,
		"profile_id": str(profile_info["profile_id"]),
		"player_name": str(profile_info["player_name"]),
		"avatar": str(profile_info["avatar"]),
		"preferred_tee": str(profile_info["preferred_tee"]),
		"joined_at": now,
	}]

	var extra_local_names: Array = config.get("additional_local_players", [])
	for extra_name in extra_local_names:
		var ename := str(extra_name).strip_edges()
		if ename.is_empty() or ename.to_lower() == player_name.to_lower():
			continue
		var einfo := _resolve_local_profile_info(ename)
		var emkey := "local:%s" % str(einfo["profile_id"])
		members.append({
			"member_key": emkey,
			"profile_id": str(einfo["profile_id"]),
			"player_name": str(einfo["player_name"]),
			"avatar": str(einfo["avatar"]),
			"preferred_tee": str(einfo["preferred_tee"]),
			"joined_at": now,
		})

	var s1_courses: Dictionary = config.get("season_1_courses", {"amateur": [], "semi_pro": [], "pro": []})
	var cs = get_course_service()
	var se = get_season_engine()
	if s1_courses.get("amateur", []).is_empty() and cs != null and se != null:
		var req_holes := _CareerConstants.get_required_holes(str(rules["hole_length"]))
		for lg in _CareerConstants.LEAGUE_ORDER:
			var ev_defs: Array = se.build_season_template(lg, 1, str(rules["season_length_preset"]), rules)
			s1_courses[lg] = cs.select_season_courses(
				seed_str, 1, lg, ev_defs, bool(rules["prefer_downloaded_courses"]), is_cloud, req_holes
			)

	var meta := {
		"schema_version": _CareerConstants.SCHEMA_VERSION,
		"career_id": career_id,
		"career_name": career_name,
		"universe_seed_str": seed_str,
		"is_cloud_shared": is_cloud,
		"join_code": join_code,
		"host_member_key": host_key,
		"created_at": now,
		"rules": rules,
		"season_1_courses": s1_courses,
		"members": members,
	}

	if not _store.save_career_meta(meta):
		return {"ok": false, "error": "Failed to persist career metadata."}

	for m in members:
		var mk := str(m["member_key"])
		var mstate := _store.create_default_member_state(career_id, mk, m, starting_league)
		if se != null:
			se.initialize_member_season(mstate, meta, 1, starting_league)
		var r_eng = get_rivals_engine()
		if r_eng != null:
			r_eng.ensure_initial_rival(mstate, starting_league)
		_store.save_member_state(career_id, mk, mstate)

	active_career_id = career_id
	active_member_key = host_key
	_store.upsert_career_summary(meta, host_key)
	_store.set_active_career_in_index(career_id, host_key)

	career_list_changed.emit()
	active_career_changed.emit(career_id, host_key)
	return {"ok": true, "career_id": career_id, "member_key": host_key, "meta": meta}


func delete_career(career_id: String) -> bool:
	var ok := _store.delete_career(career_id)
	_base_roster_cache.erase(career_id)
	if ok:
		var idx := _store.load_careers_index()
		active_career_id = str(idx.get("active_career_id", ""))
		active_member_key = str(idx.get("active_member_key", ""))
		career_list_changed.emit()
		active_career_changed.emit(active_career_id, active_member_key)
	return ok


func select_active_career(career_id: String, member_key: String = "") -> bool:
	var meta := _store.load_career_meta(career_id)
	if meta.is_empty():
		return false
	var target_member := member_key
	if target_member.is_empty():
		var idx := _store.load_careers_index()
		for item in idx.get("careers", []):
			if item is Dictionary and str(item.get("career_id", "")) == career_id:
				target_member = str(item.get("last_member_key", ""))
				break
	if target_member.is_empty():
		target_member = str(meta.get("host_member_key", ""))

	if _store.load_member_state(career_id, target_member).is_empty():
		var members: Array = meta.get("members", [])
		if not members.is_empty():
			target_member = str(members[0].get("member_key", target_member))

	active_career_id = career_id
	active_member_key = target_member
	_store.set_active_career_in_index(career_id, target_member)
	active_career_changed.emit(active_career_id, active_member_key)
	return true


func add_local_member_to_career(career_id: String, player_name: String) -> Dictionary:
	var meta := _store.load_career_meta(career_id)
	if meta.is_empty():
		return {"ok": false, "error": "Career not found."}

	var pinfo := _resolve_local_profile_info(player_name)
	var mkey := "local:%s" % str(pinfo["profile_id"])
	var members: Array = meta.get("members", [])
	for m in members:
		if str(m.get("member_key", "")) == mkey:
			return {"ok": true, "member_key": mkey, "already_member": true}

	var member_entry := {
		"member_key": mkey,
		"profile_id": str(pinfo["profile_id"]),
		"player_name": str(pinfo["player_name"]),
		"avatar": str(pinfo["avatar"]),
		"preferred_tee": str(pinfo["preferred_tee"]),
		"joined_at": int(Time.get_unix_time_from_system()),
	}
	members.append(member_entry)
	meta["members"] = members
	_store.save_career_meta(meta)

	var mstate := _store.create_default_member_state(career_id, mkey, member_entry, _CareerConstants.LEAGUE_AMATEUR)
	var se = get_season_engine()
	if se != null:
		se.initialize_member_season(mstate, meta, 1, _CareerConstants.LEAGUE_AMATEUR)
	var r_eng = get_rivals_engine()
	if r_eng != null:
		r_eng.ensure_initial_rival(mstate, _CareerConstants.LEAGUE_AMATEUR)
	_store.save_member_state(career_id, mkey, mstate)
	_store.upsert_career_summary(meta, active_member_key)
	career_list_changed.emit()
	return {"ok": true, "member_key": mkey}


func join_shared_career_by_code(join_code: String, local_player_name: String) -> Dictionary:
	var sync = get_sync_service()
	if sync == null:
		return {"ok": false, "error": "CareerSyncService not available."}
	var pinfo := _resolve_local_profile_info(local_player_name)
	var res: Dictionary = await sync.join_cloud_career(join_code, pinfo)
	if res.get("ok", false):
		var cid := str(res.get("career_id", ""))
		var mkey := str(res.get("member_key", ""))
		if not cid.is_empty():
			select_active_career(cid, mkey)
			career_list_changed.emit()
	return res


# ── State Queries ─────────────────────────────────────────────────────────────

func get_active_career_meta() -> Dictionary:
	if active_career_id.is_empty():
		return {}
	return _store.load_career_meta(active_career_id)


func get_active_member_state() -> Dictionary:
	if active_career_id.is_empty() or active_member_key.is_empty():
		return {}
	return _store.load_member_state(active_career_id, active_member_key)


func save_active_member_state(state: Dictionary) -> bool:
	if active_career_id.is_empty() or active_member_key.is_empty():
		return false
	var ok := _store.save_member_state(active_career_id, active_member_key, state)
	if ok:
		var meta := get_active_career_meta()
		if not meta.is_empty():
			_store.upsert_career_summary(meta, active_member_key)
		career_state_updated.emit(active_career_id, active_member_key)
	return ok


func get_active_round_checkpoint() -> Dictionary:
	if active_career_id.is_empty() or active_member_key.is_empty():
		return {}
	return _store.load_active_round(active_career_id, active_member_key)


func has_resumable_round(career_id: String = "", member_key: String = "") -> bool:
	var cid := career_id if not career_id.is_empty() else active_career_id
	var mkey := member_key if not member_key.is_empty() else active_member_key
	if cid.is_empty() or mkey.is_empty():
		return false
	return _store.has_active_round(cid, mkey)


func is_career_round_active() -> bool:
	return is_career_match_running


func is_mulligan_allowed_in_active_round() -> bool:
	if not is_career_match_running:
		return true
	var meta := get_active_career_meta()
	var rules: Dictionary = meta.get("rules", {})
	return bool(rules.get("allow_mulligans", false))


func _get_base_roster_for_career(career_id: String) -> Array[Dictionary]:
	if _base_roster_cache.has(career_id):
		return _base_roster_cache[career_id]
	var meta := _store.load_career_meta(career_id)
	var seed_str := str(meta.get("universe_seed_str", "123456789"))
	var roster := _CareerGolferGenerator.generate_base_roster(seed_str)
	_base_roster_cache[career_id] = roster
	return roster


func get_universe_golfer(career_id: String, golfer_id: String, season_num: int = 1) -> Dictionary:
	var meta := _store.load_career_meta(career_id)
	var seed_str := str(meta.get("universe_seed_str", "123456789"))
	var mstate := _store.load_member_state(career_id, active_member_key) if not active_member_key.is_empty() else {}
	var delta: Dictionary = mstate.get("ai_roster_state", {})
	var base := _get_base_roster_for_career(career_id)
	for g in base:
		if str(g.get("golfer_id", "")) == golfer_id:
			return _CareerGolferGenerator.compute_effective_golfer_for_season(g, seed_str, season_num, delta)
	# Also support rookie IDs (AI_R_S<season>_<slot>)
	if golfer_id.begins_with("AI_R_S"):
		for g in base:
			var eff := _CareerGolferGenerator.compute_effective_golfer_for_season(g, seed_str, season_num, delta)
			if str(eff.get("golfer_id", "")) == golfer_id:
				return eff
	return {}


func get_all_universe_golfers(career_id: String, season_num: int = 1) -> Array[Dictionary]:
	var meta := _store.load_career_meta(career_id)
	var seed_str := str(meta.get("universe_seed_str", "123456789"))
	var mstate := _store.load_member_state(career_id, active_member_key) if not active_member_key.is_empty() else {}
	var delta: Dictionary = mstate.get("ai_roster_state", {})
	var base := _get_base_roster_for_career(career_id)
	var out: Array[Dictionary] = []
	for g in base:
		out.append(_CareerGolferGenerator.compute_effective_golfer_for_season(g, seed_str, season_num, delta))
	return out


# ── Match Entry / Resume / Checkpoint / Exit (Bridged to WP-06) ───────────────

func start_next_tournament_round() -> Dictionary:
	var mc = get_match_controller()
	if mc == null:
		return {"ok": false, "error": "CareerMatchController not loaded."}
	return mc.start_next_tournament_round(self)


func resume_active_tournament_round() -> Dictionary:
	var mc = get_match_controller()
	if mc == null:
		return {"ok": false, "error": "CareerMatchController not loaded."}
	return mc.resume_active_tournament_round(self)


func save_mid_round_checkpoint(shot_in_flight: bool = false) -> void:
	var mc = get_match_controller()
	if mc != null:
		mc.save_mid_round_checkpoint(self, shot_in_flight)


func complete_active_tournament_round(final_scores: Array) -> Dictionary:
	var mc = get_match_controller()
	if mc == null:
		return {"ok": false, "error": "CareerMatchController not loaded."}
	return mc.complete_active_tournament_round(self, final_scores)


func suspend_and_exit_to_career_hub() -> void:
	var mc = get_match_controller()
	if mc != null:
		mc.suspend_and_exit_to_career_hub(self)
	else:
		is_career_match_running = false
		SceneManager.change_scene("res://UI/CareerMode/career_hub.tscn")
