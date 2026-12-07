class_name CareerFieldSimulator
extends RefCounted

## Skill-Calibrated Field Simulator, Staggered Tee-Time Waves,
## Reverse-Leaderboard Pairings, and Broadcast Event Diff Detector (Holes CH20, CH21).

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerRNG = preload("res://Utils/Career/career_rng.gd")


static func suggest_skill_baseline_from_profile(player_name: String, override_stats: Dictionary = {}, override_skill_level: String = "") -> Dictionary:
	var stats: Dictionary = override_stats
	var fallback_skill: String = override_skill_level

	if stats.is_empty():
		var mm := _get_multiplayer_manager()
		if mm != null:
			if mm.has_method("calculate_player_stats"):
				stats = mm.calculate_player_stats(player_name)
			if fallback_skill.is_empty() and mm.has_method("get_player_skill_level"):
				fallback_skill = str(mm.get_player_skill_level(player_name))

	var holes_played := int(stats.get("holes_played", 0))
	if holes_played < 18:
		var mapped := _normalize_skill_baseline(fallback_skill)
		return {
			"has_enough_data": false,
			"holes_played": holes_played,
			"skill_baseline": mapped,
			"baseline_offset_strokes": 0.0,
			"avg_to_par_18": float(_CareerConstants.SKILL_BASELINES[mapped]["tier_median_to_par_18"][_CareerConstants.LEAGUE_SEMI_PRO]),
			"summary_text": "Fewer than 18 recorded holes (%d) — calibrated from profile tier (%s)." % [
				holes_played, str(_CareerConstants.SKILL_BASELINES[mapped]["label"])
			],
		}

	var total_strokes := int(stats.get("total_strokes", 0))
	var total_par := int(stats.get("total_par", 0))
	var avg_to_par_18 := (float(total_strokes - total_par) / float(holes_played)) * 18.0

	var best_key := "mid_handicap"
	var best_dist := 9999.0
	for k in _CareerConstants.SKILL_BASELINES.keys():
		var sp_med := float(_CareerConstants.SKILL_BASELINES[k]["tier_median_to_par_18"][_CareerConstants.LEAGUE_SEMI_PRO])
		var dist := absf(avg_to_par_18 - sp_med)
		if dist < best_dist:
			best_dist = dist
			best_key = str(k)

	var base_sp_med := float(_CareerConstants.SKILL_BASELINES[best_key]["tier_median_to_par_18"][_CareerConstants.LEAGUE_SEMI_PRO])
	var offset := clampf(avg_to_par_18 - base_sp_med, -4.0, 4.0)
	var am_med := float(_CareerConstants.SKILL_BASELINES[best_key]["tier_median_to_par_18"][_CareerConstants.LEAGUE_AMATEUR]) + offset
	var pro_med := float(_CareerConstants.SKILL_BASELINES[best_key]["tier_median_to_par_18"][_CareerConstants.LEAGUE_PRO]) + offset

	return {
		"has_enough_data": true,
		"holes_played": holes_played,
		"skill_baseline": best_key,
		"baseline_offset_strokes": snappedf(offset, 0.1),
		"avg_to_par_18": snappedf(avg_to_par_18, 0.1),
		"summary_text": "Calibrated from %d holes (%+.1f/18): Amateur avg %+.0f, Semi-Pro avg %+.0f, Pro avg %+.0f" % [
			holes_played, avg_to_par_18, am_med, avg_to_par_18, pro_med
		],
	}


static func _normalize_skill_baseline(raw: String) -> String:
	match raw.strip_edges().to_lower():
		"high_handicap", "beginner":
			return "high_handicap"
		"scratch", "low_handicap":
			return "scratch"
		"tour_pro", "pro":
			return "tour_pro"
		_:
			return "mid_handicap"


static func _get_multiplayer_manager() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree and loop.root != null and loop.root.has_node("MultiplayerManager"):
		return loop.root.get_node("MultiplayerManager")
	return null


static func simulate_ai_hole_strokes(
	universe_seed_str: String,
	season_num: int,
	event_slot_id: String,
	round_num: int,
	golfer: Dictionary,
	hole_id: String,
	par: int,
	yardage_yds: float,
	conditions: Dictionary,
	rules: Dictionary,
	league_id: String,
	total_rounds: int = 2,
	hole_number_in_round: int = 1
) -> int:
	var gid := str(golfer.get("golfer_id", "AI_001"))
	var rng = _CareerRNG.from_context(universe_seed_str, ["hole_sim", season_num, event_slot_id, round_num, gid, hole_id])

	var baseline_key := _normalize_skill_baseline(str(rules.get("skill_baseline", "mid_handicap")))
	var baseline_cfg: Dictionary = _CareerConstants.SKILL_BASELINES.get(baseline_key, _CareerConstants.SKILL_BASELINES["mid_handicap"])
	var tier_median_18: float = float(baseline_cfg["tier_median_to_par_18"].get(league_id, 9.5)) + float(rules.get("baseline_offset_strokes", 0.0))

	var ratings: Dictionary = golfer.get("ratings", {})
	var ovr := float(ratings.get("overall", 75))
	var wind_mastery := float(ratings.get("wind_mastery", 75))
	var composure := float(ratings.get("composure", 75))
	var consistency := float(ratings.get("consistency", 75))
	var age_mod := float(golfer.get("age_mod_18", 0.0))
	var form_mod := float(golfer.get("season_form_18", 0.0))

	var golfer_skill_delta_18: float = (75.0 - ovr) * 0.16 + age_mod + form_mod
	var wind_mph := float(conditions.get("wind_speed_mph", 5.0))
	var is_rain := bool(conditions.get("is_rain", false))
	var weather_delta_18: float = maxf(0.0, wind_mph - 7.0) * 0.14 * (1.0 - wind_mastery / 140.0) + (1.6 if is_rain else 0.0)

	var arch := str(golfer.get("archetype", ""))
	var arch_mod: float = 0.0
	if par >= 5:
		if arch == _CareerConstants.ARCHETYPE_BOMBER:
			arch_mod = -0.14
		elif arch == _CareerConstants.ARCHETYPE_SURGEON:
			arch_mod = -0.02
	elif par == 3:
		if arch in [_CareerConstants.ARCHETYPE_SURGEON, _CareerConstants.ARCHETYPE_WEDGE_MAESTRO]:
			arch_mod = -0.08
		elif arch == _CareerConstants.ARCHETYPE_BOMBER:
			arch_mod = 0.05
	elif par == 4 and yardage_yds > 440.0:
		if arch in [_CareerConstants.ARCHETYPE_BOMBER, _CareerConstants.ARCHETYPE_LEGEND_TITAN]:
			arch_mod = -0.06

	var pressure_mod: float = 0.0
	if round_num == total_rounds and hole_number_in_round >= 15:
		pressure_mod = (75.0 - composure) * 0.006

	var expected_hole_delta: float = (tier_median_18 + golfer_skill_delta_18 + weather_delta_18) / 18.0 + arch_mod + pressure_mod
	var sigma: float = lerpf(0.88, 0.58, clampf(consistency / 100.0, 0.0, 1.0))
	if arch == _CareerConstants.ARCHETYPE_STREAK_SCORER:
		sigma += 0.15

	var perf: float = rng.next_gaussian(expected_hole_delta, sigma, 3.4)
	var rel: int = int(round(perf))
	var min_strokes := maxi(1, par - 2)
	if par <= 3 and rel <= -2:
		rel = -1 # No par-3 eagles unless hole-in-one rare roll
		if rng.next_float() < 0.002:
			rel = -2
	return clampi(par + rel, min_strokes, par + 4)


## Simulates a full round of hole strokes for every AI golfer in the field (respects 9-hole subset, Hole CH20).
static func simulate_field_round_strokes(
	universe_seed_str: String,
	season_num: int,
	event_slot_id: String,
	round_num: int,
	field_golfers: Array[Dictionary],
	hole_defs: Array[Dictionary],
	conditions: Dictionary,
	rules: Dictionary,
	league_id: String,
	total_rounds: int
) -> Dictionary:
	var results: Dictionary = {} # golfer_id -> {"strokes": Array[int], "pars": Array[int]}
	for g in field_golfers:
		var gid := str(g.get("golfer_id", ""))
		var h_strokes: Array[int] = []
		var h_pars: Array[int] = []
		for i in range(hole_defs.size()):
			var hd := hole_defs[i]
			var hid := str(hd.get("hole_id", "Hole %d" % (i + 1)))
			var par := int(hd.get("par", 4))
			var yds := float(hd.get("yardage_yds", 400.0))
			var h_num := int(hd.get("hole_num", i + 1))
			h_strokes.append(simulate_ai_hole_strokes(
				universe_seed_str, season_num, event_slot_id, round_num,
				g, hid, par, yds, conditions, rules, league_id, total_rounds, h_num
			))
			h_pars.append(par)
		results[gid] = {"strokes": h_strokes, "pars": h_pars}
	return results


## Builds 2-ball pairings and tee-time wave indices.
## Round 1: Deterministic draw (45% chance to pair with Active Rival).
## Round 2+: Reverse leaderboard order so leaders tee off LAST.
static func build_round_pairings_and_waves(
	universe_seed_str: String,
	season_num: int,
	event_slot_id: String,
	round_num: int,
	competitors: Array[Dictionary], # includes human {"entity_id": member_key, "is_human": true, "to_par": int}
	human_member_key: String,
	active_rival_id: String = "",
	peer_ghost_entries: Array[Dictionary] = []
) -> Dictionary:
	var ordered: Array[Dictionary] = []
	var human_entry: Dictionary = {}
	var others: Array[Dictionary] = []

	for c in competitors:
		if str(c.get("entity_id", "")) == human_member_key or bool(c.get("is_human", false)):
			human_entry = c.duplicate(true)
		else:
			others.append(c.duplicate(true))

	var partner_entry: Dictionary = {}

	if round_num <= 1:
		var rng = _CareerRNG.from_context(universe_seed_str, ["pairings_r1", season_num, event_slot_id])
		var shuffled: Array = rng.shuffled(others)

		# 45% chance in R1 to feature Active Rival directly with human
		if not active_rival_id.is_empty() and rng.next_float() < 0.45:
			for i in range(shuffled.size()):
				if str(shuffled[i].get("entity_id", "")) == active_rival_id:
					partner_entry = shuffled[i]
					shuffled.remove_at(i)
					break

		var human_group_idx: int = int(rng.next_int_range(0, maxi(0, int(floor(float(shuffled.size()) / 2.0)))))
		var groups: Array[Array] = []
		var cursor := 0
		while cursor < shuffled.size() or not human_entry.is_empty():
			if groups.size() == human_group_idx and not human_entry.is_empty():
				if partner_entry.is_empty() and cursor < shuffled.size():
					partner_entry = shuffled[cursor]
					cursor += 1
				var grp := [human_entry]
				if not partner_entry.is_empty():
					grp.append(partner_entry)
				groups.append(grp)
				human_entry = {}
			else:
				if cursor >= shuffled.size():
					break
				var g1: Dictionary = shuffled[cursor]
				cursor += 1
				var grp := [g1]
				if cursor < shuffled.size():
					grp.append(shuffled[cursor])
					cursor += 1
				groups.append(grp)

		for gi in range(groups.size()):
			for comp in groups[gi]:
				comp["wave_group"] = gi
				ordered.append(comp)
		return {
			"ordered_competitors": ordered,
			"groups": groups,
			"human_group_idx": human_group_idx,
			"partner": partner_entry,
		}

	# Round 2+: Sort descending by cumulative to_par (worst first, leaders LAST!)
	var all_active: Array[Dictionary] = competitors.duplicate(true)
	all_active.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := int(a.get("to_par", 0))
		var tb := int(b.get("to_par", 0))
		if ta == tb:
			return str(a.get("entity_id", "")) > str(b.get("entity_id", ""))
		return ta > tb
	)

	# Check Shared Career Ghost pairing bonus (within +/- 2 leaderboard spots of human)
	var human_pos := -1
	for idx in range(all_active.size()):
		if str(all_active[idx].get("entity_id", "")) == human_member_key:
			human_pos = idx
			break
	if human_pos >= 0 and not peer_ghost_entries.is_empty():
		for pg in peer_ghost_entries:
			var pg_id := str(pg.get("entity_id", ""))
			if not pg.get("has_round_strokes", false):
				continue
			for idx in range(all_active.size()):
				if str(all_active[idx].get("entity_id", "")) == pg_id and absi(idx - human_pos) <= 2:
					# Place ghost right next to human for 2-ball pairing
					var moved := all_active[idx]
					all_active.remove_at(idx)
					var new_h := -1
					for k in range(all_active.size()):
						if str(all_active[k].get("entity_id", "")) == human_member_key:
							new_h = k
							break
					var insert_at := maxi(0, new_h - 1) if (all_active.size() - new_h) % 2 == 1 else mini(all_active.size(), new_h + 1)
					all_active.insert(insert_at, moved)
					break

	# Pair from back to front so final two (1st & 2nd) ALWAYS share the last group!
	var groups_r2: Array[Array] = []
	var idx_end := all_active.size() - 1
	var rev_groups: Array[Array] = []
	while idx_end >= 0:
		var first := all_active[idx_end]
		idx_end -= 1
		if idx_end >= 0:
			var second := all_active[idx_end]
			idx_end -= 1
			rev_groups.append([second, first])
		else:
			rev_groups.append([first])
	for k in range(rev_groups.size() - 1, -1, -1):
		groups_r2.append(rev_groups[k])

	var h_grp_idx := 0
	for gi in range(groups_r2.size()):
		var grp: Array = groups_r2[gi]
		var contains_human := false
		for comp in grp:
			comp["wave_group"] = gi
			ordered.append(comp)
			if str(comp.get("entity_id", "")) == human_member_key:
				contains_human = true
				h_grp_idx = gi
		if contains_human:
			for comp in grp:
				if str(comp.get("entity_id", "")) != human_member_key:
					partner_entry = comp

	return {
		"ordered_competitors": ordered,
		"groups": groups_r2,
		"human_group_idx": h_grp_idx,
		"partner": partner_entry,
	}


static func compute_thru_hole_for_group(
	group_idx: int,
	human_group_idx: int,
	human_hole_idx: int,
	human_shot_num: int,
	total_holes: int
) -> int:
	var delta_groups := human_group_idx - group_idx
	if delta_groups == 0:
		return clampi(human_hole_idx, 0, total_holes)
	if delta_groups > 0:
		var bonus := 1 if (human_shot_num >= 2 and delta_groups % 2 == 1) else 0
		return clampi(human_hole_idx + int(floor(float(delta_groups) * 0.65)) + bonus, 0, total_holes)
	return clampi(human_hole_idx - int(ceil(float(absi(delta_groups)) * 0.65)), 0, total_holes)


## Computes sorted live tournament leaderboard at (human_hole_idx, human_shot_num).
static func compute_live_leaderboard_at_step(
	competitors: Array[Dictionary],
	round_strokes_by_id: Dictionary,
	hole_pars: Array[int],
	human_group_idx: int,
	human_hole_idx: int,
	human_shot_num: int,
	human_member_key: String,
	human_live_to_par: int,
	human_live_thru: int,
	simulate_all_finished: bool = false
) -> Array[Dictionary]:
	var total_holes := hole_pars.size()
	var rows: Array[Dictionary] = []

	for c in competitors:
		var eid := str(c.get("entity_id", ""))
		var prior_to_par := int(c.get("prior_to_par", 0))
		var row := c.duplicate(true)

		if eid == human_member_key or bool(c.get("is_human", false)):
			row["round_to_par"] = human_live_to_par - prior_to_par
			row["to_par"] = human_live_to_par
			row["thru"] = human_live_thru
			row["thru_label"] = "F" if human_live_thru >= total_holes else str(human_live_thru)
			rows.append(row)
			continue

		if bool(c.get("is_ghost_peer", false)):
			var peer_strokes: Array = c.get("round_strokes", [])
			var peer_finished := bool(c.get("peer_round_finished", false))
			var target_thru := total_holes if simulate_all_finished else clampi(human_live_thru, 0, peer_strokes.size())
			target_thru = mini(target_thru, peer_strokes.size())
			var r_tp := 0
			for hi in range(target_thru):
				var p := int(hole_pars[hi]) if hi < hole_pars.size() else 4
				r_tp += int(peer_strokes[hi]) - p
			row["round_to_par"] = r_tp
			row["to_par"] = prior_to_par + r_tp
			row["thru"] = target_thru
			if peer_finished and target_thru >= total_holes:
				row["thru_label"] = "F"
			elif not peer_finished and target_thru >= peer_strokes.size():
				row["thru_label"] = "Thru %d*" % target_thru
			else:
				row["thru_label"] = str(target_thru)
			rows.append(row)
			continue

		var grp_idx := int(c.get("wave_group", human_group_idx))
		var thru := total_holes if simulate_all_finished else compute_thru_hole_for_group(
			grp_idx, human_group_idx, human_hole_idx, human_shot_num, total_holes
		)
		var r_data: Dictionary = round_strokes_by_id.get(eid, {})
		var strokes: Array = r_data.get("strokes", [])
		var pars: Array = r_data.get("pars", hole_pars)
		var cnt := mini(thru, strokes.size())
		var round_tp := 0
		for hi in range(cnt):
			var p := int(pars[hi]) if hi < pars.size() else 4
			round_tp += int(strokes[hi]) - p

		row["round_to_par"] = round_tp
		row["to_par"] = prior_to_par + round_tp
		row["thru"] = cnt
		row["thru_label"] = "F" if cnt >= total_holes else ("-" if cnt == 0 else str(cnt))
		rows.append(row)

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := int(a.get("to_par", 999))
		var tb := int(b.get("to_par", 999))
		if ta == tb:
			var thru_a := int(a.get("thru", 0))
			var thru_b := int(b.get("thru", 0))
			if thru_a != thru_b:
				return thru_a > thru_b
			return str(a.get("name", "")) < str(b.get("name", ""))
		return ta < tb
	)

	var i := 0
	while i < rows.size():
		var j := i + 1
		var tp := int(rows[i].get("to_par", 0))
		while j < rows.size() and int(rows[j].get("to_par", 0)) == tp:
			j += 1
		var tied := (j - i) > 1
		for k in range(i, j):
			rows[k]["rank"] = i + 1
			rows[k]["tied"] = tied
			rows[k]["pos_label"] = ("T%d" % (i + 1)) if tied else str(i + 1)
		i = j

	return rows


static func diff_leaderboard_snapshots(
	prev_rows: Array[Dictionary],
	new_rows: Array[Dictionary],
	human_member_key: String,
	active_rival_id: String,
	cut_line_count: int = 0
) -> Array[Dictionary]:
	if prev_rows.is_empty() or new_rows.is_empty():
		return []

	var events: Array[Dictionary] = []
	var prev_leader := prev_rows[0]
	var new_leader := new_rows[0]
	var prev_l_id := str(prev_leader.get("entity_id", ""))
	var new_l_id := str(new_leader.get("entity_id", ""))

	if prev_l_id != new_l_id:
		var tp_str := _fmt_to_par(int(new_leader.get("to_par", 0)))
		var msg := "YOU TAKE THE LEAD AT %s!" % tp_str if new_l_id == human_member_key else "LEAD CHANGE: %s moves to %s!" % [str(new_leader.get("name", "Leader")), tp_str]
		events.append({"type": "LEAD_CHANGE", "priority": 1, "headline": msg, "entity_id": new_l_id})

	if cut_line_count > 0 and new_rows.size() > cut_line_count:
		var prev_cut := int(prev_rows[mini(cut_line_count - 1, prev_rows.size() - 1)].get("to_par", 0))
		var new_cut := int(new_rows[cut_line_count - 1].get("to_par", 0))
		if prev_cut != new_cut:
			events.append({
				"type": "CUT_LINE_ALERT",
				"priority": 2,
				"headline": "CUT WATCH: Projected cut moves to %s (Top %d & ties)" % [_fmt_to_par(new_cut), cut_line_count],
			})

	var prev_by_id: Dictionary = {}
	for r in prev_rows:
		prev_by_id[str(r.get("entity_id", ""))] = r

	for r in new_rows:
		var eid := str(r.get("entity_id", ""))
		if not prev_by_id.has(eid):
			continue
		var pr: Dictionary = prev_by_id[eid]
		var delta := int(r.get("to_par", 0)) - int(pr.get("to_par", 0))
		if eid == active_rival_id and delta <= -1:
			events.append({
				"type": "RIVAL_CHARGE",
				"priority": 3,
				"headline": "RIVAL ALERT: %s improves to %s (%s)" % [
					str(r.get("name", "Rival")), _fmt_to_par(int(r.get("to_par", 0))), str(r.get("pos_label", ""))
				],
			})
		elif bool(r.get("is_ghost_peer", false)) and delta <= -1:
			events.append({
				"type": "FRIEND_GHOST_UPDATE",
				"priority": 4,
				"headline": "SHARED CAREER: %s moves to %s (%s)" % [
					str(r.get("name", "Friend")), _fmt_to_par(int(r.get("to_par", 0))), str(r.get("pos_label", ""))
				],
			})

	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("priority", 99)) < int(b.get("priority", 99))
	)
	return events


static func _fmt_to_par(tp: int) -> String:
	if tp == 0:
		return "E"
	if tp > 0:
		return "+%d" % tp
	return str(tp)
