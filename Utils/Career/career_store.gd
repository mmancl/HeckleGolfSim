class_name _CareerStore
extends RefCounted

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")

## Atomic multi-career persistence layer under user://careers/ (isolated from
## user://match_history/ 50-file eviction, Hole CH3).

var root_dir: String = _CareerConstants.CAREERS_ROOT_DIR


func _init(p_root_dir: String = _CareerConstants.CAREERS_ROOT_DIR) -> void:
	root_dir = p_root_dir


static func safe_member_key(member_key: String) -> String:
	var s := member_key.strip_edges()
	var out := ""
	for i in range(s.length()):
		var ch := s[i]
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			out += ch
		else:
			out += "_"
	return out if not out.is_empty() else "local_default"


func get_index_path() -> String:
	return root_dir.path_join("careers_index.json")


func get_career_dir(career_id: String) -> String:
	return root_dir.path_join(career_id)


func get_meta_path(career_id: String) -> String:
	return get_career_dir(career_id).path_join("career_meta.json")


func get_member_path(career_id: String, member_key: String) -> String:
	return get_career_dir(career_id).path_join("member_%s.json" % safe_member_key(member_key))


func get_active_round_path(career_id: String, member_key: String) -> String:
	return get_career_dir(career_id).path_join("active_round_%s.json" % safe_member_key(member_key))


func get_sync_dirty_path(career_id: String) -> String:
	return get_career_dir(career_id).path_join("sync_dirty.json")


func get_cloud_peers_cache_path(career_id: String) -> String:
	return get_career_dir(career_id).path_join("cloud_peers_cache.json")


static func _ensure_parent_dir(file_path: String) -> bool:
	var dir_path := file_path.get_base_dir()
	if dir_path.is_empty():
		return true
	if DirAccess.dir_exists_absolute(dir_path):
		return true
	var err := DirAccess.make_dir_recursive_absolute(dir_path)
	return err == OK


## Crash-safe write: JSON -> .tmp (flush+close) -> copy existing to .bak -> rename .tmp -> target (Hole CH3).
static func write_json_atomic(path: String, data: Dictionary) -> bool:
	if path.is_empty():
		return false
	if not _ensure_parent_dir(path):
		push_error("[_CareerStore] Failed to create parent directory for %s" % path)
		return false

	var tmp_path := path + ".tmp"
	var bak_path := path + ".bak"
	var json_text := JSON.stringify(data, "\t", false)

	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("[_CareerStore] Failed to open temp file for writing: %s" % tmp_path)
		return false
	f.store_string(json_text)
	f.flush()
	f.close()

	var abs_target := ProjectSettings.globalize_path(path)
	var abs_tmp := ProjectSettings.globalize_path(tmp_path)
	var abs_bak := ProjectSettings.globalize_path(bak_path)

	# Keep a backup of the previous valid file before swapping
	if FileAccess.file_exists(abs_target):
		if FileAccess.file_exists(abs_bak):
			DirAccess.remove_absolute(abs_bak)
		DirAccess.rename_absolute(abs_target, abs_bak)

	var rename_err := DirAccess.rename_absolute(abs_tmp, abs_target)
	if rename_err != OK:
		# On Windows if target still existed somehow, remove and retry
		if FileAccess.file_exists(abs_target):
			DirAccess.remove_absolute(abs_target)
			rename_err = DirAccess.rename_absolute(abs_tmp, abs_target)
	if rename_err != OK:
		push_error("[_CareerStore] Atomic rename failed (%d) for %s" % [rename_err, path])
		return false

	return true


## Loads JSON safely, recovering automatically from .bak or .tmp if primary is missing or corrupt.
static func load_json_safe(path: String) -> Dictionary:
	for candidate in [path, path + ".bak", path + ".tmp"]:
		var res := _try_parse_json_dict(candidate)
		if not res.is_empty():
			return res
	return {}


static func _try_parse_json_dict(path: String) -> Dictionary:
	if path.is_empty():
		return {}
	var abs_path := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(path) and not FileAccess.file_exists(abs_path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		f = FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	if text.strip_edges().is_empty():
		return {}
	var jp := JSON.new()
	if jp.parse(text) == OK and jp.data is Dictionary:
		return jp.data
	return {}


# ── Index Management ──────────────────────────────────────────────────────────

func load_careers_index() -> Dictionary:
	var idx := load_json_safe(get_index_path())
	if idx.is_empty():
		return {
			"schema_version": _CareerConstants.SCHEMA_VERSION,
			"active_career_id": "",
			"active_member_key": "",
			"careers": [],
		}
	if not idx.has("careers") or not (idx["careers"] is Array):
		idx["careers"] = []
	return idx


func save_careers_index(index_data: Dictionary) -> bool:
	index_data["schema_version"] = _CareerConstants.SCHEMA_VERSION
	return write_json_atomic(get_index_path(), index_data)


func list_career_summaries() -> Array[Dictionary]:
	var idx := load_careers_index()
	var out: Array[Dictionary] = []
	for item in idx.get("careers", []):
		if item is Dictionary:
			var cid := str(item.get("career_id", ""))
			if cid.is_empty():
				continue
			var meta := load_career_meta(cid)
			if meta.is_empty():
				continue
			var summary: Dictionary = item.duplicate(true)
			summary["career_name"] = str(meta.get("career_name", summary.get("career_name", "Career")))
			summary["is_cloud_shared"] = bool(meta.get("is_cloud_shared", false))
			summary["join_code"] = str(meta.get("join_code", ""))
			summary["members"] = meta.get("members", [])
			summary["rules"] = meta.get("rules", {})
			out.append(summary)
	return out


func upsert_career_summary(meta: Dictionary, active_member_key: String = "") -> bool:
	var idx := load_careers_index()
	var cid := str(meta.get("career_id", ""))
	if cid.is_empty():
		return false

	var mkey := active_member_key if not active_member_key.is_empty() else str(meta.get("host_member_key", ""))
	var mstate := load_member_state(cid, mkey) if not mkey.is_empty() else {}
	var has_checkpoint := has_active_round(cid, mkey) if not mkey.is_empty() else false

	var entry := {
		"career_id": cid,
		"career_name": str(meta.get("career_name", "Career")),
		"is_cloud_shared": bool(meta.get("is_cloud_shared", false)),
		"join_code": str(meta.get("join_code", "")),
		"last_member_key": mkey,
		"current_season": int(mstate.get("current_season", 1)),
		"current_league": str(mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR)),
		"current_event_idx": int(mstate.get("current_event_idx", 0)),
		"owgr_rank": int(mstate.get("owgr_rank", 181)),
		"has_resumable_round": has_checkpoint,
		"updated_at": int(Time.get_unix_time_from_system()),
	}

	var list: Array = idx.get("careers", [])
	var replaced := false
	for i in range(list.size()):
		if list[i] is Dictionary and str(list[i].get("career_id", "")) == cid:
			list[i] = entry
			replaced = true
			break
	if not replaced:
		list.insert(0, entry)
	idx["careers"] = list
	if str(idx.get("active_career_id", "")).is_empty():
		idx["active_career_id"] = cid
		idx["active_member_key"] = mkey
	return save_careers_index(idx)


func set_active_career_in_index(career_id: String, member_key: String) -> bool:
	var idx := load_careers_index()
	idx["active_career_id"] = career_id
	idx["active_member_key"] = member_key
	var list: Array = idx.get("careers", [])
	for i in range(list.size()):
		if list[i] is Dictionary and str(list[i].get("career_id", "")) == career_id:
			list[i]["last_member_key"] = member_key
			break
	return save_careers_index(idx)


# ── Career Meta & Member State CRUD ───────────────────────────────────────────

func save_career_meta(meta: Dictionary) -> bool:
	var cid := str(meta.get("career_id", ""))
	if cid.is_empty():
		return false
	meta["schema_version"] = _CareerConstants.SCHEMA_VERSION
	return write_json_atomic(get_meta_path(cid), meta)


func load_career_meta(career_id: String) -> Dictionary:
	if career_id.is_empty():
		return {}
	return load_json_safe(get_meta_path(career_id))


func create_default_member_state(
	career_id: String,
	member_key: String,
	profile_info: Dictionary,
	starting_league: String = _CareerConstants.LEAGUE_AMATEUR
) -> Dictionary:
	var state := {
		"schema_version": _CareerConstants.SCHEMA_VERSION,
		"career_id": career_id,
		"member_key": member_key,
		"profile_id": str(profile_info.get("profile_id", "")),
		"player_name": str(profile_info.get("player_name", "Player")),
		"avatar": str(profile_info.get("avatar", _CareerGolferGenerator.get_avatar_path(1))),
		"preferred_tee": str(profile_info.get("preferred_tee", "Blue")),
		"current_season": 1,
		"current_league": starting_league,
		"current_event_idx": 0,
		"current_round_num": 1,
		"season_points": 0.0,
		"season_wins": 0,
		"wins_total": 0,
		"majors_total": 0,
		"cuts_made_total": 0,
		"cuts_streak": 0,
		"owgr_rank": 181,
		"owgr_points": 0.0,
		"owgr_history": [],
		"legacy_score": 0,
		"pending_battlefield_promotion": "",
		"amateur_major_exemption_season": 0,
		"active_qschool": {},
		"seasons_courses": {},
		"season_schedule": [],
		"season_events": {},
		"locked_outcomes": {},
		"archived_seasons": {},
		"ai_roster_state": {},
		"ai_season_standings": {},
		"trophies": [],
		"rivals": {
			"active_rival_id": "",
			"clash_points_you": 0,
			"clash_points_rival": 0,
			"clash_events_played": 0,
			"conquered_rivals": [],
			"emergent_candidates": [],
			"h2h_records": {},
		},
		"caddie_stats": {
			"rounds_tracked": 0,
			"holes_tracked": 0,
			"fairways_hit": 0,
			"fairway_opps": 0,
			"drive_distances_yds": [],
			"miss_left": 0,
			"miss_right": 0,
			"penalty_tee_shots": 0,
			"gir_hit": 0,
			"gir_opps": 0,
			"approach_prox_ft": [],
			"wedge_gir_hit": 0,
			"wedge_opps": 0,
			"wedge_inside_20ft": 0,
			"scramble_saves": 0,
			"scramble_opps": 0,
			"sand_saves": 0,
			"sand_opps": 0,
			"putts_total": 0,
			"putts_on_gir": 0,
			"one_putts": 0,
			"three_putts": 0,
			"short_putt_makes": 0,
			"short_putt_opps": 0,
			"par3_strokes": 0, "par3_holes": 0,
			"par4_strokes": 0, "par4_holes": 0,
			"par5_strokes": 0, "par5_holes": 0,
			"closing_to_par": 0, "closing_holes": 0,
			"early_to_par": 0, "early_holes": 0,
			"double_bogey_plus": 0,
			"highs": {
				"best_18_to_par": 999, "best_18_gross": 999, "best_18_course": "",
				"best_9_to_par": 999, "best_9_gross": 999, "best_9_course": "",
				"best_finish": 999, "best_finish_event": "",
				"longest_birdie_streak": 0,
				"longest_drive_yds": 0.0,
				"longest_putt_ft": 0.0,
				"largest_comeback": 0,
			},
			"lows": {
				"worst_hole_over_par": 0, "worst_hole_num": 0, "worst_hole_course": "",
			},
		},
		"tour_wire": [],
		"updated_at": int(Time.get_unix_time_from_system()),
	}
	return state


func save_member_state(career_id: String, member_key: String, state: Dictionary) -> bool:
	if career_id.is_empty() or member_key.is_empty():
		return false
	state["schema_version"] = _CareerConstants.SCHEMA_VERSION
	state["updated_at"] = int(Time.get_unix_time_from_system())
	return write_json_atomic(get_member_path(career_id, member_key), state)


func load_member_state(career_id: String, member_key: String) -> Dictionary:
	if career_id.is_empty() or member_key.is_empty():
		return {}
	return load_json_safe(get_member_path(career_id, member_key))


func list_local_member_states(career_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cdir := get_career_dir(career_id)
	if not DirAccess.dir_exists_absolute(cdir):
		return out
	var files := DirAccess.get_files_at(cdir)
	for f_name in files:
		if f_name.begins_with("member_") and f_name.ends_with(".json") and not f_name.ends_with(".tmp") and not f_name.ends_with(".bak"):
			var st := load_json_safe(cdir.path_join(f_name))
			if not st.is_empty():
				out.append(st)
	return out


# ── Active Round Checkpoint CRUD (Holes CH3, CH4) ─────────────────────────────

func save_active_round(career_id: String, member_key: String, checkpoint: Dictionary) -> bool:
	if career_id.is_empty() or member_key.is_empty():
		return false
	checkpoint["schema_version"] = _CareerConstants.SCHEMA_VERSION
	checkpoint["career_id"] = career_id
	checkpoint["member_key"] = member_key
	checkpoint["updated_at"] = int(Time.get_unix_time_from_system())
	return write_json_atomic(get_active_round_path(career_id, member_key), checkpoint)


func load_active_round(career_id: String, member_key: String) -> Dictionary:
	if career_id.is_empty() or member_key.is_empty():
		return {}
	return load_json_safe(get_active_round_path(career_id, member_key))


func has_active_round(career_id: String, member_key: String) -> bool:
	return not load_active_round(career_id, member_key).is_empty()


func clear_active_round(career_id: String, member_key: String) -> bool:
	if career_id.is_empty() or member_key.is_empty():
		return false
	var base := get_active_round_path(career_id, member_key)
	for p in [base, base + ".tmp", base + ".bak"]:
		var abs_p := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(p) or FileAccess.file_exists(abs_p):
			DirAccess.remove_absolute(abs_p)
	return true


# ── Sync Dirty & Cloud Peer Cache ─────────────────────────────────────────────

func save_sync_dirty(career_id: String, member_key: String) -> bool:
	var path := get_sync_dirty_path(career_id)
	var existing := load_json_safe(path)
	var dirty: Array = existing.get("dirty_members", [])
	if not (member_key in dirty):
		dirty.append(member_key)
	return write_json_atomic(path, {
		"schema_version": _CareerConstants.SCHEMA_VERSION,
		"dirty_members": dirty,
		"updated_at": int(Time.get_unix_time_from_system()),
	})


func load_sync_dirty(career_id: String) -> Array[String]:
	var data := load_json_safe(get_sync_dirty_path(career_id))
	var out: Array[String] = []
	for k in data.get("dirty_members", []):
		out.append(str(k))
	return out


func clear_sync_dirty(career_id: String) -> void:
	var base := get_sync_dirty_path(career_id)
	for p in [base, base + ".tmp", base + ".bak"]:
		var abs_p := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(p) or FileAccess.file_exists(abs_p):
			DirAccess.remove_absolute(abs_p)


func save_cloud_peers_cache(career_id: String, cache_dict: Dictionary) -> bool:
	cache_dict["schema_version"] = _CareerConstants.SCHEMA_VERSION
	return write_json_atomic(get_cloud_peers_cache_path(career_id), cache_dict)


func load_cloud_peers_cache(career_id: String) -> Dictionary:
	return load_json_safe(get_cloud_peers_cache_path(career_id))


# ── Delete Career ─────────────────────────────────────────────────────────────

func delete_career(career_id: String) -> bool:
	if career_id.is_empty():
		return false
	var cdir := get_career_dir(career_id)
	_delete_dir_recursive(cdir)
	var idx := load_careers_index()
	var list: Array = idx.get("careers", [])
	var filtered: Array = []
	for item in list:
		if item is Dictionary and str(item.get("career_id", "")) != career_id:
			filtered.append(item)
	idx["careers"] = filtered
	if str(idx.get("active_career_id", "")) == career_id:
		if filtered.size() > 0:
			idx["active_career_id"] = str(filtered[0].get("career_id", ""))
			idx["active_member_key"] = str(filtered[0].get("last_member_key", ""))
		else:
			idx["active_career_id"] = ""
			idx["active_member_key"] = ""
	return save_careers_index(idx)


static func _delete_dir_recursive(dir_path: String) -> void:
	var abs_dir := ProjectSettings.globalize_path(dir_path)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	for f_name in DirAccess.get_files_at(abs_dir):
		DirAccess.remove_absolute(abs_dir.path_join(f_name))
	for sub in DirAccess.get_directories_at(abs_dir):
		_delete_dir_recursive(abs_dir.path_join(sub))
	DirAccess.remove_absolute(abs_dir)
