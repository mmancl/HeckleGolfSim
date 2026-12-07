class_name CareerMatchController
extends RefCounted

## Orchestrates Career tournament round launch, GlobalSettings snapshot/restore (CH18),
## per-shot atomic checkpoints (CH3), anti-save-scum mid-flight guard (CH4),
## Caddie telemetry, staggered wave clock + stingers, Midway Cuts (CH14/CH15),
## Hole-18 Sudden-Death Playoffs (CH16), and round commit / CareerSyncService push.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerCourseService = preload("res://Utils/Career/career_course_service.gd")
const _CareerSeasonEngine = preload("res://Utils/Career/career_season_engine.gd")
const _CareerFieldSimulator = preload("res://Utils/Career/career_field_simulator.gd")
const _CareerRivalsAndLegacy = preload("res://Utils/Career/career_rivals_and_legacy.gd")
const _CareerCaddieAnalytics = preload("res://Utils/Career/career_caddie_analytics.gd")
const _ComputerPlayerAI = preload("res://Utils/computer_player_ai.gd")

const SETTINGS_KEYS_TO_BACKUP: Array[String] = [
	"gimme_range_1_enabled", "gimme_range_1_distance",
	"gimme_range_2_enabled", "gimme_range_2_distance",
	"gimme_range_3_enabled", "gimme_range_3_distance",
	"wind_enabled", "wind_speed", "green_speed", "turn_order_mode", "random_pin_enabled",
]

var active_round_context: Dictionary = {}
var last_leaderboard_snapshot: Array[Dictionary] = []
var _saved_settings_backup: Dictionary = {}
var _playoff_state: Dictionary = {}


static func _get_global_settings() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("GlobalSettings")
	return null


static func _get_multiplayer_manager() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("MultiplayerManager")
	return null


static func _get_scene_manager() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("SceneManager")
	return null


## Snapshots user's GlobalSettings before applying Career tournament rules (Hole CH18).
static func snapshot_user_settings() -> Dictionary:
	var gs := _get_global_settings()
	if gs == null or not ("range_settings" in gs) or gs.range_settings == null:
		return {}
	var backup := {}
	var rs = gs.range_settings
	for k in SETTINGS_KEYS_TO_BACKUP:
		if k in rs and rs.get(k) != null:
			backup[k] = rs.get(k).value
	return backup


static func restore_user_settings(backup: Dictionary) -> void:
	if backup.is_empty():
		return
	var gs := _get_global_settings()
	if gs == null or not ("range_settings" in gs) or gs.range_settings == null:
		return
	var rs = gs.range_settings
	for k in SETTINGS_KEYS_TO_BACKUP:
		if backup.has(k) and k in rs and rs.get(k) != null:
			rs.get(k).value = backup[k]
	if gs.has_method("set_rain_mode"):
		gs.call("set_rain_mode", false)


static func apply_career_round_settings(rules: Dictionary, conditions: Dictionary) -> void:
	var gs := _get_global_settings()
	if gs == null or not ("range_settings" in gs) or gs.range_settings == null:
		return
	var rs = gs.range_settings
	var force_gimmes := bool(rules.get("force_gimmes", false))
	var gimme_ft := float(rules.get("gimme_distance_ft", 4.0))
	rs.gimme_range_1_enabled.value = force_gimmes
	rs.gimme_range_1_distance.value = gimme_ft
	rs.gimme_range_2_enabled.value = false
	rs.gimme_range_3_enabled.value = false
	rs.turn_order_mode.value = "Classic"
	rs.wind_enabled.value = true
	rs.wind_speed.value = float(conditions.get("wind_speed_mph", 6.0))
	var gspeed_label := str(conditions.get("green_speed", "Normal"))
	rs.green_speed.value = 12.0 if gspeed_label == "Very Fast" else (11.0 if gspeed_label == "Fast" else 10.0)
	if "current_wind_speed_mph" in gs:
		gs.current_wind_speed_mph = float(conditions.get("wind_speed_mph", 6.0))
	if "current_wind_direction_rad" in gs:
		gs.current_wind_direction_rad = float(conditions.get("wind_dir_rad", 0.0))
	if "wind_initialized_for_round" in gs:
		gs.wind_initialized_for_round = true
	if gs.has_method("set_rain_mode"):
		gs.call("set_rain_mode", bool(conditions.get("is_rain", false)))


func start_next_tournament_round(cm: Node) -> Dictionary:
	var sm_guard := _get_scene_manager()
	if sm_guard != null and bool(sm_guard.get("_is_loading_course")):
		return {"ok": false, "error": "Course is already loading."}
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	if meta.is_empty() or mstate.is_empty():
		return {"ok": false, "error": "No active career."}

	var sched: Array = mstate.get("season_schedule", [])
	var eidx := int(mstate.get("current_event_idx", 0))
	if eidx < 0 or eidx >= sched.size():
		return {"ok": false, "error": "Season schedule is complete."}

	var ev_def: Dictionary = sched[eidx]
	var rnum := int(mstate.get("current_round_num", 1))
	var rules: Dictionary = meta.get("rules", {})
	var hole_len := str(rules.get("hole_length", "Full 18"))
	var req_holes := _CareerConstants.get_required_holes(hole_len)
	var cslot: Dictionary = ev_def.get("course_slot", {})

	var venue_check := _CareerCourseService.check_venue_installed(cslot, req_holes)
	if not bool(venue_check.get("installed", false)):
		return {"ok": false, "error": "Venue %s is not downloaded yet." % str(cslot.get("title", "Course"))}

	var scene_path := str(venue_check["scene_path"])
	var config_path := str(venue_check["config_path"])
	var cfg_data := _read_json_dict(config_path)
	var hole_defs := _extract_hole_defs(cfg_data, venue_check.get("hole_ids", []), hole_len)

	var conditions := _CareerSeasonEngine.get_event_round_conditions(
		str(meta.get("universe_seed_str", "123456789")),
		int(mstate.get("current_season", 1)),
		ev_def,
		rnum
	)

	_saved_settings_backup = snapshot_user_settings()
	apply_career_round_settings(rules, conditions)

	var ctx := _build_round_context(cm, meta, mstate, ev_def, rnum, hole_defs, conditions, str(rules.get("default_partner_pace", _CareerConstants.PACE_FULL_BROADCAST)))
	active_round_context = ctx
	last_leaderboard_snapshot = ctx.get("initial_leaderboard", [])

	var mm := _get_multiplayer_manager()
	if mm == null:
		restore_user_settings(_saved_settings_backup)
		return {"ok": false, "error": "MultiplayerManager unavailable."}

	var player_configs := _build_player_configs(mstate, ev_def, ctx.get("partner_info", {}), str(ctx.get("partner_pace_mode", _CareerConstants.PACE_FULL_BROADCAST)), rules)
	mm.setup_game(player_configs, cfg_data, scene_path, config_path, hole_len, "Standard", {}, "Classic")
	mm.start_hole()

	cm.is_career_match_running = true
	save_mid_round_checkpoint(cm, false)

	var sm := _get_scene_manager()
	if sm != null and sm.has_method("load_course"):
		sm.load_course(scene_path, config_path)
	return {"ok": true, "scene_path": scene_path, "config_path": config_path}


func resume_active_tournament_round(cm: Node) -> Dictionary:
	var sm_guard := _get_scene_manager()
	if sm_guard != null and bool(sm_guard.get("_is_loading_course")):
		return {"ok": false, "error": "Course is already loading."}
	var cp: Dictionary = cm.get_active_round_checkpoint()
	if cp.is_empty():
		return {"ok": false, "error": "No suspended round found."}

	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	var rules: Dictionary = meta.get("rules", {})
	var sched: Array = mstate.get("season_schedule", [])
	var eidx := int(mstate.get("current_event_idx", 0))
	var ev_def: Dictionary = sched[eidx] if eidx < sched.size() else {}
	var rnum := int(cp.get("round_num", 1))
	var conditions := _CareerSeasonEngine.get_event_round_conditions(
		str(meta.get("universe_seed_str", "123456789")),
		int(mstate.get("current_season", 1)),
		ev_def,
		rnum
	)

	_saved_settings_backup = cp.get("saved_user_settings_backup", snapshot_user_settings())
	apply_career_round_settings(rules, conditions)

	var snap: Dictionary = cp.get("multiplayer_match_snapshot", {})
	var scene_path := str(snap.get("scene_path", ""))
	var config_path := str(snap.get("config_path", ""))
	var cfg_data := _read_json_dict(config_path)
	var hole_defs := _extract_hole_defs(cfg_data, snap.get("hole_ids", []), str(rules.get("hole_length", "Full 18")))

	var ctx := _build_round_context(cm, meta, mstate, ev_def, rnum, hole_defs, conditions, str(cp.get("partner_pace_mode", _CareerConstants.PACE_FULL_BROADCAST)))
	ctx["is_playoff"] = bool(cp.get("is_playoff", false))
	ctx["playoff_hole_seq"] = int(cp.get("playoff_hole_seq", 0))
	active_round_context = ctx
	last_leaderboard_snapshot = ctx.get("initial_leaderboard", [])

	var mm := _get_multiplayer_manager()
	if mm != null and mm.has_method("resume_match"):
		mm.resume_match(snap)
		# Anti-save-scum mid-flight check (Hole CH4)
		if bool(cp.get("shot_in_flight_unsettled", false)) and not bool(rules.get("allow_mulligans", false)):
			for p in mm.players:
				if not _ComputerPlayerAI.is_computer_player(p):
					p["strokes"] = int(p.get("strokes", 0)) + 1
					p["total_strokes"] = int(p.get("total_strokes", 0)) + 1
					var pre_pos: Array = cp.get("pre_shot_ball_pos", [])
					if pre_pos.size() == 3:
						p["position"] = Vector3(float(pre_pos[0]), float(pre_pos[1]), float(pre_pos[2]))
					break
			cm.broadcast_event_emitted.emit({
				"type": "PENALTY_NOTICE",
				"priority": 1,
				"headline": "TOUR RULE: Interrupted shot — 1-stroke penalty applied on resume.",
			})
		sync_partner_scores_into_context(mm.players, mm.hole_ids, int(mm.current_hole_index), active_round_context)
		var prog := compute_human_live_progress(mm.players, mm.hole_ids, int(mm.current_hole_index), active_round_context)
		last_leaderboard_snapshot = get_live_leaderboard(
			int(prog["hole_idx"]),
			int(prog["strokes_on_hole"]),
			int(prog["to_par"]),
			int(prog["thru"]),
			false
		)

	cm.is_career_match_running = true
	var sm := _get_scene_manager()
	if sm != null and sm.has_method("load_course") and not scene_path.is_empty():
		sm.load_course(scene_path, config_path)
	return {"ok": true}


func save_mid_round_checkpoint(cm: Node, shot_in_flight: bool = false, pre_shot_pos: Vector3 = Vector3.ZERO) -> void:
	if not cm.is_career_match_running or cm.active_career_id.is_empty() or cm.active_member_key.is_empty():
		return
	var mm := _get_multiplayer_manager()
	var snap: Dictionary = {}
	if mm != null and mm.has_method("build_match_snapshot_dict"):
		snap = mm.build_match_snapshot_dict()
	var human_thru_lbl := "-"
	var human_id := str(active_round_context.get("human_member_key", cm.active_member_key))
	for row in last_leaderboard_snapshot:
		if str(row.get("entity_id", "")) == human_id or bool(row.get("is_human", false)):
			human_thru_lbl = str(row.get("thru_label", "-"))
			break
	var cp := {
		"season_num": int(active_round_context.get("season_num", 1)),
		"league_id": str(active_round_context.get("league_id", _CareerConstants.LEAGUE_AMATEUR)),
		"event_slot_id": str(active_round_context.get("event_slot_id", "")),
		"round_num": int(active_round_context.get("round_num", 1)),
		"total_rounds": int(active_round_context.get("total_rounds", 1)),
		"is_playoff": bool(active_round_context.get("is_playoff", false)),
		"playoff_hole_seq": int(active_round_context.get("playoff_hole_seq", 0)),
		"shot_in_flight_unsettled": shot_in_flight,
		"pre_shot_ball_pos": [pre_shot_pos.x, pre_shot_pos.y, pre_shot_pos.z],
		"partner_info": active_round_context.get("partner_info", {}),
		"partner_pace_mode": str(active_round_context.get("partner_pace_mode", _CareerConstants.PACE_FULL_BROADCAST)),
		"saved_user_settings_backup": _saved_settings_backup,
		"multiplayer_match_snapshot": snap,
		"human_thru_label": human_thru_lbl,
		"live_leaderboard_snapshot": compact_leaderboard(last_leaderboard_snapshot),
	}
	cm.get_store().save_active_round(cm.active_career_id, cm.active_member_key, cp)


static func compute_human_live_progress(mm_players: Array, hole_ids: Array, current_hole_idx: int, ctx: Dictionary) -> Dictionary:
	var hp: Dictionary = {}
	for p in mm_players:
		if p is Dictionary and not bool(p.get("is_computer", false)):
			hp = p
			break

	var human_id := str(ctx.get("human_member_key", ""))
	var prior_to_par := 0
	for c in ctx.get("competitors", []):
		if c is Dictionary and (str(c.get("entity_id", "")) == human_id or bool(c.get("is_human", false))):
			prior_to_par = int(c.get("prior_to_par", 0))
			break

	var hole_pars: Array = ctx.get("hole_pars", [])
	var total_holes := hole_pars.size()
	var human_holed_out := bool(hp.get("holed_out", false))
	var completed_holes := clampi(current_hole_idx + (1 if human_holed_out else 0), 0, total_holes)
	var hole_scores: Dictionary = hp.get("hole_scores", {}) if hp.get("hole_scores") is Dictionary else {}

	var round_to_par := 0
	for i in range(completed_holes):
		var par_i := int(hole_pars[i]) if i < total_holes else 4
		var h_id := str(hole_ids[i]) if i < hole_ids.size() else ("Hole %d" % (i + 1))
		var s_val: Variant = hole_scores.get(h_id, null)
		if s_val == null:
			s_val = hole_scores.get("Hole %d" % (i + 1), null)
		if s_val == null and i == current_hole_idx and int(hp.get("strokes", 0)) > 0:
			s_val = int(hp.get("strokes", 0))
		var strokes_i := int(s_val) if s_val != null and int(s_val) > 0 else par_i
		round_to_par += (strokes_i - par_i)

	var strokes_on_hole := int(hp.get("strokes", 0))
	return {
		"hole_idx": completed_holes,
		"strokes_on_hole": strokes_on_hole,
		"to_par": prior_to_par + round_to_par,
		"thru": completed_holes,
		"holed_out": human_holed_out,
	}


static func sync_partner_scores_into_context(mm_players: Array, hole_ids: Array, current_hole_idx: int, ctx: Dictionary) -> void:
	if ctx.is_empty():
		return
	var partner_id := str(ctx.get("partner_info", {}).get("golfer_id", ""))
	if partner_id.is_empty():
		return
	var round_strokes_by_id: Dictionary = ctx.get("round_strokes_by_id", {})
	if not round_strokes_by_id.has(partner_id):
		return

	var partner_player: Dictionary = {}
	for p in mm_players:
		if p is Dictionary and (bool(p.get("is_career_partner", false)) or bool(p.get("is_computer", false))):
			partner_player = p
			break
	if partner_player.is_empty():
		return

	var r_data: Dictionary = round_strokes_by_id[partner_id]
	var strokes_arr: Array = r_data.get("strokes", [])
	if strokes_arr.is_empty():
		return
	var p_holed := bool(partner_player.get("holed_out", false))
	var p_completed := clampi(current_hole_idx + (1 if p_holed else 0), 0, strokes_arr.size())
	var p_scores: Dictionary = partner_player.get("hole_scores", {}) if partner_player.get("hole_scores") is Dictionary else {}
	for i in range(p_completed):
		var h_id := str(hole_ids[i]) if i < hole_ids.size() else ("Hole %d" % (i + 1))
		var sc: Variant = p_scores.get(h_id, null)
		if sc == null:
			sc = p_scores.get("Hole %d" % (i + 1), null)
		if sc != null and int(sc) > 0:
			strokes_arr[i] = int(sc)
	r_data["strokes"] = strokes_arr


func refresh_live_leaderboard_from_multiplayer(cm: Node, mm: Node, hole_completed_now: bool = false, hole_telemetry: Dictionary = {}) -> Array[Dictionary]:
	if active_round_context.is_empty() or mm == null:
		return last_leaderboard_snapshot
	var mm_players: Array = mm.get("players") if mm.get("players") is Array else []
	var mm_hole_ids: Array = mm.get("hole_ids") if mm.get("hole_ids") is Array else []
	var cur_h_idx := int(mm.get("current_hole_index"))
	sync_partner_scores_into_context(mm_players, mm_hole_ids, cur_h_idx, active_round_context)
	var prog := compute_human_live_progress(mm_players, mm_hole_ids, cur_h_idx, active_round_context)
	var thru_val := int(prog["thru"])
	var h_idx_for_wave := int(prog["hole_idx"])
	if hole_completed_now:
		var total_holes: int = active_round_context.get("hole_pars", []).size()
		thru_val = clampi(maxi(thru_val, cur_h_idx + 1), 0, total_holes)
		h_idx_for_wave = thru_val
	return on_human_shot_rest_and_step(
		cm,
		h_idx_for_wave,
		int(prog["strokes_on_hole"]),
		int(prog["to_par"]),
		hole_completed_now,
		hole_telemetry,
		thru_val
	)


func on_human_shot_rest_and_step(cm: Node, hole_idx: int, human_strokes_on_hole: int, human_to_par: int, hole_completed_now: bool = false, hole_telemetry: Dictionary = {}, human_live_thru: int = -1) -> Array[Dictionary]:
	if hole_completed_now and not hole_telemetry.is_empty():
		var mstate: Dictionary = cm.get_active_member_state()
		if not mstate.is_empty():
			_CareerCaddieAnalytics.record_hole_telemetry(mstate, hole_telemetry)
			cm.save_active_member_state(mstate)

	var eff_thru := hole_idx if human_live_thru < 0 else human_live_thru
	var new_lb := get_live_leaderboard(hole_idx, human_strokes_on_hole, human_to_par, eff_thru, false)
	var stingers := _CareerFieldSimulator.diff_leaderboard_snapshots(
		last_leaderboard_snapshot,
		new_lb,
		str(active_round_context.get("human_member_key", "")),
		str(active_round_context.get("active_rival_id", "")),
		int(active_round_context.get("cut_line_count", 0))
	)
	last_leaderboard_snapshot = new_lb
	for st in stingers:
		cm.broadcast_event_emitted.emit(st)
		break # Max 1 stinger per shot (CH25)

	save_mid_round_checkpoint(cm, false)
	return new_lb


func get_live_leaderboard(human_hole_idx: int, human_shot_num: int, human_live_to_par: int, human_live_thru: int, simulate_all_finished: bool = false) -> Array[Dictionary]:
	if active_round_context.is_empty():
		return []
	return _CareerFieldSimulator.compute_live_leaderboard_at_step(
		active_round_context.get("competitors", []),
		active_round_context.get("round_strokes_by_id", {}),
		active_round_context.get("hole_pars", []),
		int(active_round_context.get("human_group_idx", 0)),
		human_hole_idx,
		human_shot_num,
		str(active_round_context.get("human_member_key", "")),
		human_live_to_par,
		human_live_thru,
		simulate_all_finished
	)


## Returns live standings rows and subtitle for an active/in-progress event (used by Career Hub).
func get_live_event_leaderboard_preview(cm: Node, ev_def: Dictionary) -> Dictionary:
	if cm == null or ev_def.is_empty():
		return {"rows": [], "sub": "LIVE • Standings unavailable.", "is_live": true}
	var slot_id := str(ev_def.get("event_slot_id", ""))
	var total_r := int(ev_def.get("total_rounds", 1))
	var mult := float(ev_def.get("multiplier", 1.0))

	# 1. Active in-memory match running right now
	if bool(cm.get("is_career_match_running")) and str(active_round_context.get("event_slot_id", "")) == slot_id and not last_leaderboard_snapshot.is_empty():
		var rnum_live := int(active_round_context.get("round_num", 1))
		var rows_live := _attach_projected_points(last_leaderboard_snapshot, mult)
		return {
			"rows": rows_live,
			"sub": "LIVE • Round %d of %d • Match In Progress" % [rnum_live, total_r],
			"is_live": true,
		}

	# 2. Suspended mid-round checkpoint on disk
	var cp: Dictionary = cm.get_active_round_checkpoint()
	if not cp.is_empty() and str(cp.get("event_slot_id", "")) == slot_id:
		var cp_rnum := int(cp.get("round_num", 1))
		var cp_thru := str(cp.get("human_thru_label", "-"))
		var saved_rows: Array = cp.get("live_leaderboard_snapshot", [])
		if not saved_rows.is_empty():
			var rows_cp := _attach_projected_points(saved_rows, mult)
			var thru_suffix := (" • Thru %s" % cp_thru) if cp_thru != "-" and not cp_thru.is_empty() else " • In Progress"
			return {
				"rows": rows_cp,
				"sub": "LIVE • Round %d of %d%s" % [cp_rnum, total_r, thru_suffix],
				"is_live": true,
			}
		# Legacy checkpoint without live_leaderboard_snapshot: reconstruct from multiplayer snapshot
		var meta_cp: Dictionary = cm.get_active_career_meta()
		var mstate_cp: Dictionary = cm.get_active_member_state()
		if not meta_cp.is_empty() and not mstate_cp.is_empty():
			var snap: Dictionary = cp.get("multiplayer_match_snapshot", {})
			var rules_cp: Dictionary = meta_cp.get("rules", {})
			var hole_len_cp := str(rules_cp.get("hole_length", "Full 18"))
			var hole_defs_cp := _resolve_preview_hole_defs(ev_def, snap, hole_len_cp)
			var cond_cp := _CareerSeasonEngine.get_event_round_conditions(
				str(meta_cp.get("universe_seed_str", "123456789")),
				int(mstate_cp.get("current_season", 1)),
				ev_def,
				cp_rnum
			)
			var ctx_cp := _build_round_context(cm, meta_cp, mstate_cp, ev_def, cp_rnum, hole_defs_cp, cond_cp, str(cp.get("partner_pace_mode", _CareerConstants.PACE_FULL_BROADCAST)))
			var snap_players: Array = snap.get("players", [])
			var snap_hids: Array = snap.get("hole_ids", [])
			var snap_hidx := int(snap.get("current_hole_index", 0))
			sync_partner_scores_into_context(snap_players, snap_hids, snap_hidx, ctx_cp)
			var prog_cp := compute_human_live_progress(snap_players, snap_hids, snap_hidx, ctx_cp)
			var lb_cp := _CareerFieldSimulator.compute_live_leaderboard_at_step(
				ctx_cp.get("competitors", []),
				ctx_cp.get("round_strokes_by_id", {}),
				ctx_cp.get("hole_pars", []),
				int(ctx_cp.get("human_group_idx", 0)),
				int(prog_cp["hole_idx"]),
				int(prog_cp["strokes_on_hole"]),
				str(ctx_cp.get("human_member_key", "")),
				int(prog_cp["to_par"]),
				int(prog_cp["thru"]),
				false
			)
			var rows_recon := _attach_projected_points(lb_cp, mult)
			return {
				"rows": rows_recon,
				"sub": "LIVE • Round %d of %d • Thru %d" % [cp_rnum, total_r, int(prog_cp["thru"])],
				"is_live": true,
			}

	# 3. Between rounds of a multi-round event
	var mstate: Dictionary = cm.get_active_member_state()
	var ev_map: Dictionary = mstate.get("season_events", {})
	var rec: Dictionary = ev_map.get(slot_id, {})
	var rec_rows: Array = rec.get("leaderboard", [])
	if not rec_rows.is_empty():
		var rows_mid := _attach_projected_points(rec_rows, mult)
		return {
			"rows": rows_mid,
			"sub": "LIVE • After Round %d of %d" % [maxi(1, int(rec.get("thru_round", 2)) - 1), total_r],
			"is_live": true,
		}

	# 4. Event is LIVE NOW (Round 1 ready to tee off): build deterministic live field preview
	var meta: Dictionary = cm.get_active_career_meta()
	if meta.is_empty() or mstate.is_empty():
		return {"rows": [], "sub": "LIVE • Ready to tee off.", "is_live": true}
	var rnum := int(mstate.get("current_round_num", 1))
	var rules: Dictionary = meta.get("rules", {})
	var hole_len := str(rules.get("hole_length", "Full 18"))
	var hole_defs := _resolve_preview_hole_defs(ev_def, {}, hole_len)
	var conditions := _CareerSeasonEngine.get_event_round_conditions(
		str(meta.get("universe_seed_str", "123456789")),
		int(mstate.get("current_season", 1)),
		ev_def,
		rnum
	)
	var ctx := _build_round_context(cm, meta, mstate, ev_def, rnum, hole_defs, conditions, str(rules.get("default_partner_pace", _CareerConstants.PACE_FULL_BROADCAST)))
	var init_lb: Array = ctx.get("initial_leaderboard", [])
	var rows_init := _attach_projected_points(init_lb, mult)
	return {
		"rows": rows_init,
		"sub": "LIVE • Round %d of %d • Early Wave On Course" % [rnum, total_r],
		"is_live": true,
	}


static func _attach_projected_points(rows: Array, mult: float) -> Array:
	var typed_rows: Array[Dictionary] = []
	for r in rows:
		if r is Dictionary:
			var rc: Dictionary = r.duplicate(true)
			rc["made_cut"] = bool(rc.get("made_cut", true))
			typed_rows.append(rc)
	if typed_rows.is_empty():
		return []
	var with_pts := _CareerSeasonEngine.calculate_event_points(typed_rows, mult)
	var out: Array = []
	for r in with_pts:
		var rc: Dictionary = r.duplicate(true)
		rc["points"] = float(rc.get("points_awarded", rc.get("points", 0.0)))
		out.append(rc)
	return out


static func _resolve_preview_hole_defs(ev_def: Dictionary, snap: Dictionary, hole_len: String) -> Array[Dictionary]:
	var req_holes := _CareerConstants.get_required_holes(hole_len)
	var cfg_path := str(snap.get("config_path", ""))
	if not cfg_path.is_empty():
		var cfg_data := _read_json_dict(cfg_path)
		var hd := _extract_hole_defs(cfg_data, snap.get("hole_ids", []), hole_len)
		if not hd.is_empty():
			return hd
	var cslot: Dictionary = ev_def.get("course_slot", {})
	var venue_check := _CareerCourseService.check_venue_installed(cslot, req_holes)
	if bool(venue_check.get("installed", false)):
		var cfg_data2 := _read_json_dict(str(venue_check.get("config_path", "")))
		var hd2 := _extract_hole_defs(cfg_data2, venue_check.get("hole_ids", []), hole_len)
		if not hd2.is_empty():
			return hd2
	var fallback: Array[Dictionary] = []
	for h in range(1, req_holes + 1):
		fallback.append({"hole_id": "Hole %d" % h, "hole_num": h, "par": 4, "yardage_yds": 400.0})
	return fallback


func set_partner_pace_mode(mode: String) -> void:
	if mode in [_CareerConstants.PACE_FULL_BROADCAST, _CareerConstants.PACE_QUICK_TRACE, _CareerConstants.PACE_SOLO]:
		active_round_context["partner_pace_mode"] = mode


func get_partner_pace_mode() -> String:
	return str(active_round_context.get("partner_pace_mode", _CareerConstants.PACE_FULL_BROADCAST))


func suspend_and_exit_to_career_hub(cm: Node) -> void:
	save_mid_round_checkpoint(cm, false)
	cm.is_career_match_running = false
	restore_user_settings(_saved_settings_backup)
	_saved_settings_backup = {}
	var mm := _get_multiplayer_manager()
	if mm != null:
		mm.players.clear()
		mm.practice_mode_active = false
	var sm := _get_scene_manager()
	if sm != null:
		sm.change_scene("res://UI/CareerMode/career_hub.tscn")


func complete_active_tournament_round(cm: Node, final_scores: Array) -> Dictionary:
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	if meta.is_empty() or mstate.is_empty():
		return {"ok": false, "error": "Missing career state."}

	var sched: Array = mstate.get("season_schedule", [])
	var eidx := int(mstate.get("current_event_idx", 0))
	var ev_def: Dictionary = sched[eidx] if eidx < sched.size() else {}
	var slot_id := str(ev_def.get("event_slot_id", ""))
	var rnum := int(mstate.get("current_round_num", 1))
	var total_r := int(ev_def.get("total_rounds", 1))
	var league_id := str(ev_def.get("league_id", mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR)))

	# Extract human strokes for this round
	var human_entry: Dictionary = {}
	for s in final_scores:
		if s is Dictionary and not bool(s.get("is_computer", false)):
			human_entry = s
			break

	var hole_pars: Array = active_round_context.get("hole_pars", [])
	var hole_strokes := _extract_round_strokes_from_score(human_entry, hole_pars)
	var r_gross := 0
	var r_par := 0
	for i in range(hole_strokes.size()):
		r_gross += int(hole_strokes[i])
		r_par += int(hole_pars[i]) if i < hole_pars.size() else 4
	var r_to_par := r_gross - r_par

	_CareerCaddieAnalytics.record_round_summary(mstate, r_gross, r_to_par, hole_strokes.size(), str(ev_def.get("course_slot", {}).get("title", "")))

	var season_events: Dictionary = mstate.get("season_events", {})
	var ev_record: Dictionary = season_events.get(slot_id, {
		"league": league_id, "status": "in_progress", "rounds": [], "to_par": 0, "gross": 0, "pos": 0, "ts": 0
	})
	var rounds_arr: Array = ev_record.get("rounds", [])
	rounds_arr.append(hole_strokes)
	ev_record["rounds"] = rounds_arr
	ev_record["to_par"] = int(ev_record.get("to_par", 0)) + r_to_par
	ev_record["gross"] = int(ev_record.get("gross", 0)) + r_gross
	var cum_to_par := int(ev_record["to_par"])

	# Finish field simulation for this round
	var final_lb := get_live_leaderboard(hole_pars.size(), 1, cum_to_par, hole_pars.size(), true)

	# Handle Sudden-Death Playoff tie for 1st on Final Round (Hole CH16)
	if rnum >= total_r and not bool(active_round_context.get("is_playoff", false)):
		var tied_1st: Array[Dictionary] = []
		if not final_lb.is_empty():
			var top_tp := int(final_lb[0].get("to_par", 0))
			for row in final_lb:
				if int(row.get("to_par", 999)) == top_tp:
					tied_1st.append(row)
				else:
					break
		var human_tied_1st := false
		for row in tied_1st:
			if str(row.get("entity_id", "")) == cm.active_member_key or bool(row.get("is_human", false)):
				human_tied_1st = true
				break
		if human_tied_1st and tied_1st.size() >= 2:
			_playoff_state = {
				"tied_leaders": tied_1st,
				"human_to_par": cum_to_par,
				"ev_def": ev_def,
				"hole_seq": 1,
			}
			active_round_context["is_playoff"] = true
			active_round_context["playoff_hole_seq"] = 1
			save_mid_round_checkpoint(cm, false)
			return {
				"ok": true,
				"trigger_playoff": true,
				"tied_leaders": tied_1st,
				"leaderboard": final_lb,
				"to_par": cum_to_par,
			}

	# Check Midway Cut after cut_after_round (Holes CH14, CH15)
	var has_cut := bool(ev_def.get("has_cut", false))
	var cut_after := int(ceil(float(total_r) / 2.0))
	if has_cut and rnum == cut_after and rnum < total_r:
		var cut_res := _CareerSeasonEngine.apply_midway_cut(final_lb, int(ev_def.get("cut_line_count", 30)))
		var cut_entries: Array[Dictionary] = cut_res["entries"]
		var human_made_cut := true
		for row in cut_entries:
			if str(row.get("entity_id", "")) == cm.active_member_key or bool(row.get("is_human", false)):
				human_made_cut = bool(row.get("made_cut", true))
				break

		if not human_made_cut:
			# Simulate remaining rounds for survivors so official winner & points are awarded (Hole CH14)
			var survivors: Array[Dictionary] = []
			for row in cut_entries:
				if bool(row.get("made_cut", false)):
					survivors.append(row)
			var full_results := _simulate_remaining_rounds_after_cut(meta, ev_def, rnum + 1, total_r, survivors, active_round_context.get("hole_defs", []))
			full_results.append_array(cut_entries.filter(func(r): return not bool(r.get("made_cut", false))))
			var pts_lb := _CareerSeasonEngine.calculate_event_points(full_results, float(ev_def.get("multiplier", 1.0)), str(meta.get("universe_seed_str", "")), int(mstate.get("current_season", 1)), slot_id)
			_commit_finished_event_to_member(cm, meta, mstate, ev_def, ev_record, pts_lb, false, int(cut_res["cut_score_to_par"]))
			_cleanup_after_round(cm)
			return {
				"ok": true,
				"event_finished": true,
				"made_cut": false,
				"cut_score": int(cut_res["cut_score_to_par"]),
				"to_par": cum_to_par,
				"leaderboard": pts_lb,
				"points_earned": 0.0,
			}

		# Made cut: advance to next round
		ev_record["cut_made"] = true
		ev_record["leaderboard"] = compact_leaderboard(cut_entries)
		ev_record["thru_round"] = rnum + 1
		season_events[slot_id] = ev_record
		mstate["season_events"] = season_events
		mstate["current_round_num"] = rnum + 1
		cm.save_active_member_state(mstate)
		_cleanup_after_round(cm)
		return {
			"ok": true,
			"event_finished": false,
			"made_cut": true,
			"cut_score": int(cut_res["cut_score_to_par"]),
			"next_round": rnum + 1,
			"leaderboard": cut_entries,
		}

	# Non-cut multi-round intermediate round
	if rnum < total_r:
		ev_record["leaderboard"] = compact_leaderboard(final_lb)
		ev_record["thru_round"] = rnum + 1
		season_events[slot_id] = ev_record
		mstate["season_events"] = season_events
		mstate["current_round_num"] = rnum + 1
		cm.save_active_member_state(mstate)
		_cleanup_after_round(cm)
		return {
			"ok": true,
			"event_finished": false,
			"made_cut": true,
			"next_round": rnum + 1,
			"leaderboard": final_lb,
		}

	# Final round complete! Calculate official points & commit (CH10 non-retroactive lock)
	var pts_entries: Array[Dictionary] = []
	for row in final_lb:
		var r_copy := row.duplicate(true)
		r_copy["made_cut"] = bool(r_copy.get("made_cut", true))
		pts_entries.append(r_copy)
	var awarded_lb := _CareerSeasonEngine.calculate_event_points(
		pts_entries, float(ev_def.get("multiplier", 1.0)), str(meta.get("universe_seed_str", "")), int(mstate.get("current_season", 1)), slot_id
	)
	var commit_info := _commit_finished_event_to_member(cm, meta, mstate, ev_def, ev_record, awarded_lb, true, 0)
	_cleanup_after_round(cm)
	return {
		"ok": true,
		"event_finished": true,
		"made_cut": true,
		"to_par": cum_to_par,
		"leaderboard": awarded_lb,
		"commit_info": commit_info,
	}


## Trims a leaderboard to the fields needed to display results later.
static func compact_leaderboard(lb: Array) -> Array:
	var out: Array = []
	for row in lb:
		if not (row is Dictionary):
			continue
		out.append({
			"entity_id": str(row.get("entity_id", "")),
			"name": str(row.get("name", "?")),
			"is_human": bool(row.get("is_human", false)),
			"to_par": int(row.get("to_par", 0)),
			"round_to_par": int(row.get("round_to_par", 0)),
			"thru": int(row.get("thru", 0)),
			"thru_label": str(row.get("thru_label", "-")),
			"rank": int(row.get("rank", 0)),
			"pos_label": str(row.get("pos_label", str(row.get("rank", "-")))),
			"made_cut": bool(row.get("made_cut", true)),
			"points": float(row.get("points_awarded", row.get("points", 0.0))),
		})
	return out


func resolve_sudden_death_playoff_hole(cm: Node, human_hole_strokes: int, ai_hole_strokes: int) -> Dictionary:
	if _playoff_state.is_empty():
		return {"decided": true, "human_won": true}
	if human_hole_strokes < ai_hole_strokes:
		# Human wins playoff!
		var meta: Dictionary = cm.get_active_career_meta()
		var mstate: Dictionary = cm.get_active_member_state()
		var ev_def: Dictionary = _playoff_state.get("ev_def", {})
		var slot_id := str(ev_def.get("event_slot_id", ""))
		var lb: Array[Dictionary] = last_leaderboard_snapshot.duplicate(true)
		for i in range(lb.size()):
			if str(lb[i].get("entity_id", "")) == cm.active_member_key or bool(lb[i].get("is_human", false)):
				lb[i]["won_playoff"] = true
				var hrow := lb[i]
				lb.remove_at(i)
				lb.insert(0, hrow)
				break
		var awarded := _CareerSeasonEngine.calculate_event_points(lb, float(ev_def.get("multiplier", 1.0)))
		var ev_rec: Dictionary = mstate.get("season_events", {}).get(slot_id, {"rounds": [], "to_par": int(_playoff_state.get("human_to_par", 0)), "gross": 0})
		_commit_finished_event_to_member(cm, meta, mstate, ev_def, ev_rec, awarded, true, 0)
		_playoff_state.clear()
		_cleanup_after_round(cm)
		return {"decided": true, "human_won": true, "leaderboard": awarded}

	if ai_hole_strokes < human_hole_strokes:
		var meta2: Dictionary = cm.get_active_career_meta()
		var mstate2: Dictionary = cm.get_active_member_state()
		var ev_def2: Dictionary = _playoff_state.get("ev_def", {})
		var slot_id2 := str(ev_def2.get("event_slot_id", ""))
		var lb2: Array[Dictionary] = last_leaderboard_snapshot.duplicate(true)
		for i in range(lb2.size()):
			if str(lb2[i].get("entity_id", "")) != cm.active_member_key and not bool(lb2[i].get("is_human", false)):
				lb2[i]["won_playoff"] = true
				var arow := lb2[i]
				lb2.remove_at(i)
				lb2.insert(0, arow)
				break
		var awarded2 := _CareerSeasonEngine.calculate_event_points(lb2, float(ev_def2.get("multiplier", 1.0)))
		var ev_rec2: Dictionary = mstate2.get("season_events", {}).get(slot_id2, {"rounds": [], "to_par": int(_playoff_state.get("human_to_par", 0)), "gross": 0})
		_commit_finished_event_to_member(cm, meta2, mstate2, ev_def2, ev_rec2, awarded2, true, 0)
		_playoff_state.clear()
		_cleanup_after_round(cm)
		return {"decided": true, "human_won": false, "leaderboard": awarded2}

	_playoff_state["hole_seq"] = int(_playoff_state.get("hole_seq", 1)) + 1
	return {"decided": false, "next_playoff_hole_seq": int(_playoff_state["hole_seq"])}


func _commit_finished_event_to_member(
	cm: Node,
	meta: Dictionary,
	mstate: Dictionary,
	ev_def: Dictionary,
	ev_record: Dictionary,
	awarded_lb: Array[Dictionary],
	made_cut: bool,
	_cut_score: int
) -> Dictionary:
	var slot_id := str(ev_def.get("event_slot_id", ""))
	var league_id := str(ev_def.get("league_id", mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR)))
	var etype := str(ev_def.get("event_type", _CareerConstants.EVENT_REGULAR))
	var mult := float(ev_def.get("multiplier", 1.0))

	var human_rank := 99
	var human_pts := 0.0
	var human_to_par := int(ev_record.get("to_par", 0))
	var ai_standings: Dictionary = mstate.get("ai_season_standings", {})
	for row in awarded_lb:
		var eid := str(row.get("entity_id", ""))
		var pts := float(row.get("points_awarded", 0.0))
		if eid == cm.active_member_key or bool(row.get("is_human", false)):
			human_rank = int(row.get("rank", 99))
			human_pts = pts if made_cut else 0.0
		elif not bool(row.get("is_ghost_peer", false)):
			ai_standings[eid] = float(ai_standings.get(eid, 0.0)) + pts
	mstate["ai_season_standings"] = ai_standings

	ev_record["leaderboard"] = compact_leaderboard(awarded_lb)
	ev_record["status"] = "finished" if made_cut else "CUT"
	ev_record["pos"] = human_rank
	ev_record["points_awarded"] = human_pts
	ev_record["ts"] = int(Time.get_unix_time_from_system())
	var s_events: Dictionary = mstate.get("season_events", {})
	s_events[slot_id] = ev_record
	mstate["season_events"] = s_events

	# Non-retroactive promotion / outcome lock (Hole CH10)
	var locked: Dictionary = mstate.get("locked_outcomes", {})
	locked[slot_id] = {"finished_rank": human_rank, "points_awarded": human_pts, "made_cut": made_cut}
	mstate["locked_outcomes"] = locked

	mstate["season_points"] = float(mstate.get("season_points", 0.0)) + human_pts
	if made_cut:
		mstate["cuts_made_total"] = int(mstate.get("cuts_made_total", 0)) + 1
		mstate["cuts_streak"] = int(mstate.get("cuts_streak", 0)) + 1
	else:
		mstate["cuts_streak"] = 0

	if made_cut and human_rank == 1:
		mstate["season_wins"] = int(mstate.get("season_wins", 0)) + 1
		mstate["wins_total"] = int(mstate.get("wins_total", 0)) + 1
		if etype == _CareerConstants.EVENT_MAJOR and league_id == _CareerConstants.LEAGUE_PRO:
			mstate["majors_total"] = int(mstate.get("majors_total", 0)) + 1
		if slot_id.ends_with("_AM_E04"):
			mstate["amateur_major_exemption_season"] = int(mstate.get("current_season", 1)) + 1

	# Battlefield Promotion checks (Hole CH17)
	var cur_lg := str(mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR))
	if cur_lg == _CareerConstants.LEAGUE_AMATEUR and int(mstate.get("season_wins", 0)) >= 2:
		mstate["pending_battlefield_promotion"] = _CareerConstants.LEAGUE_SEMI_PRO
	elif cur_lg == _CareerConstants.LEAGUE_SEMI_PRO and int(mstate.get("season_wins", 0)) >= 3:
		mstate["pending_battlefield_promotion"] = _CareerConstants.LEAGUE_PRO

	# OWGR update
	var base_1x := human_pts / maxf(0.1, mult)
	var owgr_ev := _CareerSeasonEngine.build_owgr_event_points(base_1x, league_id, etype)
	var o_hist: Array = mstate.get("owgr_history", [])
	o_hist.append(owgr_ev)
	mstate["owgr_history"] = o_hist
	mstate["owgr_points"] = _CareerSeasonEngine.compute_owgr_points_from_history(o_hist)

	var riv_res := _CareerRivalsAndLegacy.record_event_rivalry_and_trophies(
		mstate, ev_def, awarded_lb, cm.active_member_key,
		str(active_round_context.get("partner_info", {}).get("golfer_id", ""))
	)

	mstate["current_event_idx"] = int(mstate.get("current_event_idx", 0)) + 1
	mstate["current_round_num"] = 1
	cm.save_active_member_state(mstate)

	if bool(meta.get("is_cloud_shared", false)):
		var sync = cm.get_sync_service()
		if sync != null:
			sync.push_member_progress(cm.active_career_id, cm.active_member_key)

	return {
		"rank": human_rank,
		"points_earned": human_pts,
		"to_par": human_to_par,
		"rivalry_result": riv_res,
	}


func _cleanup_after_round(cm: Node) -> void:
	cm.is_career_match_running = false
	cm.get_store().clear_active_round(cm.active_career_id, cm.active_member_key)
	restore_user_settings(_saved_settings_backup)
	_saved_settings_backup = {}


func _build_round_context(
	cm: Node,
	meta: Dictionary,
	mstate: Dictionary,
	ev_def: Dictionary,
	round_num: int,
	hole_defs: Array[Dictionary],
	conditions: Dictionary,
	pace_mode: String
) -> Dictionary:
	var cid := str(meta.get("career_id", ""))
	var s_num := int(mstate.get("current_season", 1))
	var league_id := str(ev_def.get("league_id", mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR)))
	var slot_id := str(ev_def.get("event_slot_id", ""))
	var all_golfers: Array = cm.get_all_universe_golfers(cid, s_num)
	var field_golfers: Array[Dictionary] = []
	for g in all_golfers:
		if str(g.get("current_league", g.get("initial_league", ""))) == league_id:
			field_golfers.append(g)
	var max_field := int(ev_def.get("field_size", field_golfers.size()))
	if field_golfers.size() > max_field:
		field_golfers = field_golfers.slice(0, max_field)

	var round_strokes := _CareerFieldSimulator.simulate_field_round_strokes(
		str(meta.get("universe_seed_str", "123456789")),
		s_num, slot_id, round_num, field_golfers, hole_defs, conditions,
		meta.get("rules", {}), league_id, int(ev_def.get("total_rounds", 1))
	)

	var ev_rec: Dictionary = mstate.get("season_events", {}).get(slot_id, {})
	var prior_human_tp := int(ev_rec.get("to_par", 0))
	var prior_ai_tp_by_id: Dictionary = {}
	var prior_ai_tp_by_name: Dictionary = {}
	if round_num > 1:
		for prow in ev_rec.get("leaderboard", []):
			if prow is Dictionary and not bool(prow.get("is_human", false)):
				var peid := str(prow.get("entity_id", ""))
				var pname := str(prow.get("name", ""))
				var ptp := int(prow.get("to_par", 0))
				if not peid.is_empty():
					prior_ai_tp_by_id[peid] = ptp
				if not pname.is_empty():
					prior_ai_tp_by_name[pname] = ptp

	var competitors: Array[Dictionary] = [{
		"entity_id": cm.active_member_key,
		"name": str(mstate.get("player_name", "You")),
		"is_human": true,
		"prior_to_par": prior_human_tp,
		"to_par": prior_human_tp,
	}]

	for g in field_golfers:
		var gid := str(g.get("golfer_id", ""))
		var gname := str(g.get("name", gid))
		var prior_ai := int(prior_ai_tp_by_id.get(gid, prior_ai_tp_by_name.get(gname, 0)))
		competitors.append({
			"entity_id": gid,
			"name": gname,
			"is_human": false,
			"prior_to_par": prior_ai,
			"to_par": prior_ai,
			"golfer_profile": g,
		})

	var sync = cm.get_sync_service()
	var peer_entries: Array[Dictionary] = sync.get_peer_entries_for_event(cid, cm.active_member_key, slot_id, round_num) if sync != null else []
	competitors.append_array(peer_entries)

	var rival_id := str(mstate.get("rivals", {}).get("active_rival_id", ""))
	var pairings := _CareerFieldSimulator.build_round_pairings_and_waves(
		str(meta.get("universe_seed_str", "123456789")),
		s_num, slot_id, round_num, competitors, cm.active_member_key, rival_id, peer_entries
	)

	var partner_raw: Dictionary = pairings.get("partner", {})
	var partner_info := {
		"is_ghost_human": bool(partner_raw.get("is_ghost_peer", false)),
		"golfer_id": str(partner_raw.get("entity_id", "")),
		"name": str(partner_raw.get("name", "Tour Contender")),
		"archetype": str(partner_raw.get("golfer_profile", {}).get("archetype", _CareerConstants.ARCHETYPE_SURGEON)),
		"golfer_profile": partner_raw.get("golfer_profile", {}),
	}

	var hole_pars: Array[int] = []
	for hd in hole_defs:
		hole_pars.append(int(hd.get("par", 4)))

	var ordered_comps: Array[Dictionary] = []
	for oc in pairings.get("ordered_competitors", []):
		if oc is Dictionary:
			ordered_comps.append(oc)

	var initial_lb := _CareerFieldSimulator.compute_live_leaderboard_at_step(
		ordered_comps, round_strokes, hole_pars,
		int(pairings.get("human_group_idx", 0)), 0, 0,
		cm.active_member_key, prior_human_tp, 0, false
	)

	return {
		"career_id": cid,
		"season_num": s_num,
		"league_id": league_id,
		"event_slot_id": slot_id,
		"event_title": str(ev_def.get("title", "Tour Event")),
		"event_type": str(ev_def.get("event_type", _CareerConstants.EVENT_REGULAR)),
		"round_num": round_num,
		"total_rounds": int(ev_def.get("total_rounds", 1)),
		"cut_line_count": int(ev_def.get("cut_line_count", 0)) if bool(ev_def.get("has_cut", false)) else 0,
		"human_member_key": cm.active_member_key,
		"active_rival_id": rival_id,
		"partner_info": partner_info,
		"partner_pace_mode": pace_mode,
		"competitors": ordered_comps,
		"round_strokes_by_id": round_strokes,
		"hole_defs": hole_defs,
		"hole_pars": hole_pars,
		"human_group_idx": int(pairings.get("human_group_idx", 0)),
		"initial_leaderboard": initial_lb,
	}


func _build_player_configs(mstate: Dictionary, ev_def: Dictionary, partner_info: Dictionary, pace_mode: String, rules: Dictionary) -> Array:
	var tee := str(ev_def.get("tee_color", mstate.get("preferred_tee", "Blue")))
	var configs: Array = [{
		"name": str(mstate.get("player_name", "Player 1")),
		"tee": tee,
		"avatar": str(mstate.get("avatar", "")),
		"is_computer": false,
		"is_career_human": true,
	}]

	if pace_mode != _CareerConstants.PACE_SOLO and not partner_info.is_empty():
		var lg := str(ev_def.get("league_id", mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR)))
		var b_key := str(rules.get("skill_baseline", "mid_handicap"))
		var ai_skill := str(_CareerConstants.SKILL_BASELINES.get(b_key, _CareerConstants.SKILL_BASELINES["mid_handicap"]).get("ai_base_skill", {}).get(lg, "mid_handicap"))
		configs.append({
			"name": str(partner_info.get("name", "Tour Partner")),
			"tee": tee,
			"skill_level": ai_skill,
			"is_computer": true,
			"is_career_partner": true,
			"career_golfer_id": str(partner_info.get("golfer_id", "")),
			"career_golfer_profile": partner_info.get("golfer_profile", {}),
		})

	return configs


func _simulate_remaining_rounds_after_cut(
	meta: Dictionary,
	ev_def: Dictionary,
	start_round: int,
	total_rounds: int,
	survivors: Array[Dictionary],
	hole_defs: Array[Dictionary]
) -> Array[Dictionary]:
	var out: Array[Dictionary] = survivors.duplicate(true)
	var s_num := int(ev_def.get("season_num", 1))
	var slot_id := str(ev_def.get("event_slot_id", ""))
	var league_id := str(ev_def.get("league_id", _CareerConstants.LEAGUE_SEMI_PRO))
	var seed_str := str(meta.get("universe_seed_str", "123456789"))
	var rules: Dictionary = meta.get("rules", {})

	for rnum in range(start_round, total_rounds + 1):
		var cond := _CareerSeasonEngine.get_event_round_conditions(seed_str, s_num, ev_def, rnum)
		for row in out:
			var g_prof: Dictionary = row.get("golfer_profile", {"golfer_id": str(row.get("entity_id", "")), "ratings": {"overall": 78}})
			for hd in hole_defs:
				var s := _CareerFieldSimulator.simulate_ai_hole_strokes(
					seed_str, s_num, slot_id, rnum, g_prof,
					str(hd.get("hole_id", "Hole 1")), int(hd.get("par", 4)), float(hd.get("yardage_yds", 400.0)),
					cond, rules, league_id, total_rounds, int(hd.get("hole_num", 1))
				)
				row["to_par"] = int(row.get("to_par", 0)) + (s - int(hd.get("par", 4)))
	return out


static func _extract_round_strokes_from_score(entry: Dictionary, hole_pars: Array) -> Array[int]:
	var hs: Dictionary = entry.get("hole_scores", {})
	var out: Array[int] = []
	for i in range(hole_pars.size()):
		var h_key := "Hole %d" % (i + 1)
		if hs.has(h_key):
			out.append(int(hs[h_key]))
		else:
			out.append(int(hole_pars[i]))
	return out


static func _read_json_dict(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var jp := JSON.new()
	if jp.parse(txt) == OK and jp.data is Dictionary:
		return jp.data
	return {}


static func _extract_hole_defs(cfg_data: Dictionary, hole_ids: Array, hole_len: String) -> Array[Dictionary]:
	var hole_info: Dictionary = cfg_data.get("Hole Info", {})
	var ids := hole_ids.duplicate()
	if ids.is_empty():
		ids = hole_info.keys()
	if hole_len == "Front 9" and ids.size() > 9:
		ids = ids.slice(0, 9)
	elif hole_len == "Back 9" and ids.size() >= 18:
		ids = ids.slice(9, 18)
	var out: Array[Dictionary] = []
	for i in range(ids.size()):
		var hid := str(ids[i])
		var hobj: Dictionary = hole_info.get(hid, {})
		out.append({
			"hole_id": hid,
			"hole_num": i + 1,
			"par": int(hobj.get("Par", 4)),
			"yardage_yds": float(hobj.get("Distance", 400.0)),
		})
	return out
