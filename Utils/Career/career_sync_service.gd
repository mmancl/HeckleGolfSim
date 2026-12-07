class_name CareerSyncService
extends RefCounted

## Unified Local Multi-Profile + Cloud Shared-Career Async Sync Service.
## Enforces $10/month Firebase budget discipline (0 AI writes, <60KB member docs,
## 15-min pull TTL, 6-char join-code collision retries, and non-retroactive locks:
## Holes CH10, CH11, CH23, CH24).

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerStore = preload("res://Utils/Career/career_store.gd")
const _FirestoreClient = preload("res://Utils/Cloud/firestore_client.gd")

const PULL_CACHE_TTL_SEC: float = 900.0
const MANUAL_REFRESH_COOLDOWN_SEC: float = 60.0

var store: _CareerStore = null
var firestore_override: Variant = null
var auth_override: Variant = null
var _last_manual_sync_ts: Dictionary = {} # career_id -> unix_ts


func _init(p_store: _CareerStore = null) -> void:
	store = p_store if p_store != null else _CareerStore.new()


func _get_auth() -> Node:
	if auth_override != null:
		return auth_override
	var loop := Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("CloudAuth")
	return null


func _get_firestore() -> Variant:
	if firestore_override != null:
		return firestore_override
	return _FirestoreClient.new(_get_auth())


func _is_cloud_paused() -> bool:
	var auth = _get_auth()
	if auth != null and auth.has_method("is_cloud_service_paused"):
		return bool(auth.is_cloud_service_paused())
	return false


func _is_signed_in() -> bool:
	var auth = _get_auth()
	if auth != null and auth.has_method("is_authenticated_any"):
		return bool(auth.is_authenticated_any())
	return false


func _get_uid() -> String:
	var auth = _get_auth()
	if auth != null and auth.has_method("get_uid"):
		return str(auth.get_uid())
	return ""


static func generate_join_code() -> String:
	var r := RandomNumberGenerator.new()
	r.randomize()
	var code := ""
	for i in range(6):
		code += _CareerConstants.CODE_ALPHABET[r.randi() % _CareerConstants.CODE_ALPHABET.length()]
	return code


static func build_member_doc_id(uid: String, profile_id: String = "") -> String:
	var safe_uid := uid.strip_edges()
	var safe_pid := _CareerStore.safe_member_key(profile_id)
	if safe_pid.is_empty() or safe_pid == "local_default":
		return safe_uid
	return "%s__%s" % [safe_uid, safe_pid.substr(0, 44)]


## Builds bounded <60KB Firestore member payload keeping only current + previous season hole strokes (Hole CH23).
static func build_compact_member_payload(member_state: Dictionary, owner_uid: String) -> Dictionary:
	var cur_season := int(member_state.get("current_season", 1))
	var min_season := maxi(1, cur_season - 1)
	var recent_events: Dictionary = {}

	# Include current season events
	var cur_events: Dictionary = member_state.get("season_events", {})
	for slot_id in cur_events.keys():
		var ev = cur_events[slot_id]
		if ev is Dictionary:
			recent_events[str(slot_id)] = _compact_event_entry(ev)

	# Include archived previous season (cur_season - 1) if present
	var archived: Dictionary = member_state.get("archived_seasons", {})
	var clean_archived: Dictionary = {}
	for s_key in archived.keys():
		var s_num := int(str(s_key))
		var s_obj = archived[s_key]
		if s_obj is Dictionary:
			if s_num >= min_season and s_obj.has("events_detail") and s_obj["events_detail"] is Dictionary:
				var det: Dictionary = s_obj["events_detail"]
				for slot_id in det.keys():
					if det[slot_id] is Dictionary:
						recent_events[str(slot_id)] = _compact_event_entry(det[slot_id])
			clean_archived[str(s_key)] = {
				"league": str(s_obj.get("league", "")),
				"events": int(s_obj.get("events", 0)),
				"wins": int(s_obj.get("wins", 0)),
				"points": float(s_obj.get("points", 0.0)),
				"promoted_to": str(s_obj.get("promoted_to", "")),
			}

	var cur_sched: Array = member_state.get("season_schedule", [])
	var cur_idx := int(member_state.get("current_event_idx", 0))
	var cur_slot := ""
	if cur_idx >= 0 and cur_idx < cur_sched.size():
		cur_slot = str(cur_sched[cur_idx].get("event_slot_id", ""))

	var trophies: Array = member_state.get("trophies", [])
	return {
		"schema_version": _CareerConstants.SCHEMA_VERSION,
		"owner_uid": owner_uid,
		"member_key": str(member_state.get("member_key", "")),
		"player_name": str(member_state.get("player_name", "Player")).substr(0, 40),
		"avatar": str(member_state.get("avatar", "")),
		"preferred_tee": str(member_state.get("preferred_tee", "Blue")),
		"current_season": cur_season,
		"current_league": str(member_state.get("current_league", _CareerConstants.LEAGUE_AMATEUR)),
		"current_event_slot": cur_slot,
		"owgr_points": float(member_state.get("owgr_points", 0.0)),
		"legacy_score": int(member_state.get("legacy_score", 0)),
		"wins_total": int(member_state.get("wins_total", 0)),
		"majors_total": int(member_state.get("majors_total", 0)),
		"trophies_count": trophies.size(),
		"updated_at": int(Time.get_unix_time_from_system()),
		"recent_events": recent_events,
		"archived_seasons": clean_archived,
	}


static func _compact_event_entry(ev: Dictionary) -> Dictionary:
	return {
		"league": str(ev.get("league", "")),
		"status": str(ev.get("status", "finished")),
		"to_par": int(ev.get("to_par", 0)),
		"gross": int(ev.get("gross", 0)),
		"pos": int(ev.get("pos", 0)),
		"thru_round": int(ev.get("thru_round", 1)),
		"thru_hole": int(ev.get("thru_hole", 0)),
		"rounds": ev.get("rounds", []),
		"ts": int(ev.get("ts", 0)),
	}


func publish_career_to_cloud(career_id: String) -> Dictionary:
	if _is_cloud_paused():
		return {"ok": false, "queued_offline": true, "error": "Cloud service temporarily paused due to monthly budget."}
	if not _is_signed_in():
		return {"ok": false, "error": "Sign in required to publish a Cloud Shared Career."}

	var meta := store.load_career_meta(career_id)
	if meta.is_empty():
		return {"ok": false, "error": "Career not found."}

	var fs = _get_firestore()
	var uid := _get_uid()
	var code := str(meta.get("join_code", ""))
	if code.length() != 6:
		code = generate_join_code()

	# Retry up to 5 times on join code collision (Hole CH24)
	var chosen_code := ""
	for _attempt in range(5):
		var q_res: Dictionary = await fs.run_query("careers", [{"field": "join_code", "op": "EQUAL", "value": code}], [], 1, true)
		var docs: Array = q_res.get("documents", [])
		if docs.is_empty():
			chosen_code = code
			break
		code = generate_join_code()

	if chosen_code.is_empty():
		return {"ok": false, "error": "Unable to allocate unique 6-character join code."}

	var host_name := "Player"
	var members: Array = meta.get("members", [])
	if not members.is_empty():
		host_name = str(members[0].get("player_name", "Player"))

	var root_doc := {
		"schema_version": _CareerConstants.SCHEMA_VERSION,
		"career_id": career_id,
		"join_code": chosen_code,
		"career_name": str(meta.get("career_name", "Shared Career")).substr(0, 80),
		"host_uid": uid,
		"host_name": host_name.substr(0, 40),
		"universe_seed_str": str(meta.get("universe_seed_str", "")),
		"status": "open",
		"max_members": 16,
		"member_count": 1,
		"created_at": int(meta.get("created_at", Time.get_unix_time_from_system())),
		"rules": meta.get("rules", {}),
		"season_1_courses": meta.get("season_1_courses", {}),
	}

	var set_res: Dictionary = await fs.set_doc("careers/%s" % career_id, root_doc)
	if not set_res.get("ok", false):
		return {"ok": false, "error": str(set_res.get("error", "Failed to publish career."))}

	meta["is_cloud_shared"] = true
	meta["join_code"] = chosen_code
	meta["host_uid"] = uid
	store.save_career_meta(meta)

	var host_key := str(meta.get("host_member_key", ""))
	if not host_key.is_empty():
		await push_member_progress(career_id, host_key)

	return {"ok": true, "join_code": chosen_code, "career_id": career_id}


func join_cloud_career(join_code: String, local_profile: Dictionary) -> Dictionary:
	if _is_cloud_paused():
		return {"ok": false, "error": "Cloud service is paused for the remainder of the month."}
	if not _is_signed_in():
		return {"ok": false, "error": "Sign in required to join a Cloud Shared Career."}

	var clean_code := join_code.strip_edges().to_upper()
	if clean_code.length() != 6:
		return {"ok": false, "error": "Join code must be 6 characters."}

	var fs = _get_firestore()
	var q_res: Dictionary = await fs.run_query("careers", [{"field": "join_code", "op": "EQUAL", "value": clean_code}], [], 1, true)
	var docs: Array = q_res.get("documents", [])
	if docs.is_empty():
		return {"ok": false, "error": "No Shared Career found with code %s." % clean_code}

	var c_doc: Dictionary = docs[0]
	var career_id := str(c_doc.get("career_id", ""))
	if str(c_doc.get("status", "open")) != "open":
		return {"ok": false, "error": "This Shared Career is no longer open."}
	var cur_count := int(c_doc.get("member_count", 1))
	var max_m := int(c_doc.get("max_members", 16))
	if cur_count >= max_m:
		return {"ok": false, "error": "This Shared Career is full."}

	var uid := _get_uid()
	var profile_id := str(local_profile.get("profile_id", ""))
	var player_name := str(local_profile.get("player_name", "Player"))
	var mkey := "cloud:%s" % uid
	if not profile_id.is_empty():
		mkey = "cloud:%s__%s" % [uid, _CareerStore.safe_member_key(profile_id)]

	var meta := {
		"schema_version": _CareerConstants.SCHEMA_VERSION,
		"career_id": career_id,
		"career_name": str(c_doc.get("career_name", "Shared Career")),
		"universe_seed_str": str(c_doc.get("universe_seed_str", "")),
		"is_cloud_shared": true,
		"join_code": clean_code,
		"host_uid": str(c_doc.get("host_uid", "")),
		"host_member_key": mkey,
		"created_at": int(c_doc.get("created_at", Time.get_unix_time_from_system())),
		"rules": c_doc.get("rules", {}),
		"season_1_courses": c_doc.get("season_1_courses", {}),
		"members": [{
			"member_key": mkey,
			"profile_id": profile_id,
			"player_name": player_name,
			"avatar": str(local_profile.get("avatar", "")),
			"preferred_tee": str(local_profile.get("preferred_tee", "Blue")),
			"joined_at": int(Time.get_unix_time_from_system()),
		}],
	}
	store.save_career_meta(meta)

	var mstate := store.load_member_state(career_id, mkey)
	if mstate.is_empty():
		mstate = store.create_default_member_state(career_id, mkey, meta["members"][0], _CareerConstants.LEAGUE_AMATEUR)
		var se_script = load("res://Utils/Career/career_season_engine.gd")
		if se_script != null:
			se_script.initialize_member_season(mstate, meta, 1, _CareerConstants.LEAGUE_AMATEUR)
		store.save_member_state(career_id, mkey, mstate)

	await fs.set_doc("careers/%s" % career_id, {"member_count": cur_count + 1}, PackedStringArray(["member_count"]))
	await push_member_progress(career_id, mkey)
	store.upsert_career_summary(meta, mkey)

	return {"ok": true, "career_id": career_id, "member_key": mkey, "meta": meta}


func push_member_progress(career_id: String, member_key: String) -> Dictionary:
	var meta := store.load_career_meta(career_id)
	if not bool(meta.get("is_cloud_shared", false)):
		return {"ok": true, "local_only": true}

	if _is_cloud_paused() or not _is_signed_in():
		store.save_sync_dirty(career_id, member_key)
		return {"ok": false, "queued_offline": true}

	var mstate := store.load_member_state(career_id, member_key)
	if mstate.is_empty():
		return {"ok": false, "error": "Member state not found."}

	var uid := _get_uid()
	var doc_id := build_member_doc_id(uid, str(mstate.get("profile_id", "")))
	var payload := build_compact_member_payload(mstate, uid)

	var fs = _get_firestore()
	var res: Dictionary = await fs.set_doc("careers/%s/members/%s" % [career_id, doc_id], payload)
	if not res.get("ok", false):
		store.save_sync_dirty(career_id, member_key)
		return {"ok": false, "queued_offline": true, "error": str(res.get("error", ""))}

	return {"ok": true, "doc_id": doc_id}


func sync_career_members(career_id: String, force_manual: bool = false, now_override: float = -1.0) -> Dictionary:
	var now := now_override if now_override >= 0.0 else Time.get_unix_time_from_system()
	var cache := store.load_cloud_peers_cache(career_id)
	var last_fetch := float(cache.get("fetched_at", 0.0))

	if force_manual:
		var last_man := float(_last_manual_sync_ts.get(career_id, 0.0))
		if (now - last_man) < MANUAL_REFRESH_COOLDOWN_SEC and not cache.is_empty():
			return {"ok": true, "cached": true, "members": cache.get("members", [])}
		_last_manual_sync_ts[career_id] = now
	elif not cache.is_empty() and (now - last_fetch) < PULL_CACHE_TTL_SEC:
		return {"ok": true, "cached": true, "members": cache.get("members", [])}

	var meta := store.load_career_meta(career_id)
	if not bool(meta.get("is_cloud_shared", false)):
		return {"ok": true, "local_only": true, "members": []}

	if _is_cloud_paused() or not _is_signed_in():
		return {"ok": false, "offline": true, "members": cache.get("members", [])}

	# Flush any queued dirty updates first
	for dirty_key in store.load_sync_dirty(career_id):
		await push_member_progress(career_id, dirty_key)
	store.clear_sync_dirty(career_id)

	var fs = _get_firestore()
	var res: Dictionary = await fs.list_docs("careers/%s/members" % career_id, 32, true)
	if not res.get("ok", false):
		return {"ok": false, "error": str(res.get("error", "Sync failed.")), "members": cache.get("members", [])}

	var docs: Array = res.get("documents", [])
	store.save_cloud_peers_cache(career_id, {"fetched_at": now, "members": docs})
	return {"ok": true, "cached": false, "members": docs}


## Returns real human peer entries (local co-members + cached cloud peers) participating in event_slot_id.
func get_peer_entries_for_event(career_id: String, active_member_key: String, event_slot_id: String, round_num: int = 1) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var seen_keys: Dictionary = {}

	# 1. Local sibling member files (0ms offline support, Hole CH11)
	for st in store.list_local_member_states(career_id):
		var mk := str(st.get("member_key", ""))
		if mk.is_empty() or mk == active_member_key:
			continue
		seen_keys[mk] = true
		var ev_map: Dictionary = st.get("season_events", {})
		var ev: Dictionary = ev_map.get(event_slot_id, {})
		if ev.is_empty():
			# Check archived seasons
			for s_obj in st.get("archived_seasons", {}).values():
				if s_obj is Dictionary and s_obj.get("events_detail", {}).has(event_slot_id):
					ev = s_obj["events_detail"][event_slot_id]
					break
		if not ev.is_empty():
			entries.append(_build_peer_event_row(mk, str(st.get("player_name", "Friend")), ev, round_num))

	# 2. Cached cloud peers
	var cache := store.load_cloud_peers_cache(career_id)
	for p_doc in cache.get("members", []):
		if not (p_doc is Dictionary):
			continue
		var mk := str(p_doc.get("member_key", p_doc.get("owner_uid", "")))
		if mk.is_empty() or mk == active_member_key or seen_keys.has(mk):
			continue
		seen_keys[mk] = true
		var rec_events: Dictionary = p_doc.get("recent_events", {})
		if rec_events.has(event_slot_id) and rec_events[event_slot_id] is Dictionary:
			entries.append(_build_peer_event_row(mk, str(p_doc.get("player_name", "Friend")), rec_events[event_slot_id], round_num))

	return entries


static func _build_peer_event_row(member_key: String, player_name: String, ev: Dictionary, round_num: int) -> Dictionary:
	var rounds: Array = ev.get("rounds", [])
	var r_idx := maxi(0, round_num - 1)
	var round_strokes: Array = rounds[r_idx] if r_idx < rounds.size() and rounds[r_idx] is Array else []
	var status := str(ev.get("status", "finished"))
	var finished_round := (status == "finished") or (rounds.size() > round_num) or (round_strokes.size() >= 18)
	return {
		"entity_id": member_key,
		"name": player_name,
		"is_human": false,
		"is_ghost_peer": true,
		"has_round_strokes": not round_strokes.is_empty(),
		"round_strokes": round_strokes,
		"peer_round_finished": finished_round,
		"to_par": int(ev.get("to_par", 0)),
		"prior_to_par": 0,
		"made_cut": status != "CUT",
	}


func get_all_peer_statuses(career_id: String, active_member_key: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for st in store.list_local_member_states(career_id):
		var mk := str(st.get("member_key", ""))
		if mk.is_empty() or mk == active_member_key:
			continue
		seen[mk] = true
		var sched: Array = st.get("season_schedule", [])
		var eidx := int(st.get("current_event_idx", 0))
		var ev_title := str(sched[eidx].get("title", "Off-Season")) if (eidx >= 0 and eidx < sched.size()) else "Season Complete"
		out.append({
			"member_key": mk,
			"player_name": str(st.get("player_name", "Friend")),
			"is_local": true,
			"current_season": int(st.get("current_season", 1)),
			"current_league": str(st.get("current_league", _CareerConstants.LEAGUE_AMATEUR)),
			"current_event_title": ev_title,
			"wins_total": int(st.get("wins_total", 0)),
			"owgr_points": float(st.get("owgr_points", 0.0)),
		})

	var cache := store.load_cloud_peers_cache(career_id)
	for p_doc in cache.get("members", []):
		if not (p_doc is Dictionary):
			continue
		var mk := str(p_doc.get("member_key", p_doc.get("owner_uid", "")))
		if mk.is_empty() or mk == active_member_key or seen.has(mk):
			continue
		seen[mk] = true
		out.append({
			"member_key": mk,
			"player_name": str(p_doc.get("player_name", "Friend")),
			"is_local": false,
			"current_season": int(p_doc.get("current_season", 1)),
			"current_league": str(p_doc.get("current_league", _CareerConstants.LEAGUE_AMATEUR)),
			"current_event_title": str(p_doc.get("current_event_slot", "Tour Event")),
			"wins_total": int(p_doc.get("wins_total", 0)),
			"owgr_points": float(p_doc.get("owgr_points", 0.0)),
		})
	return out
