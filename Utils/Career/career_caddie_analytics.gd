class_name CareerCaddieAnalytics
extends RefCounted

## Career Caddie & Swing Lab diagnostics: 5 Tour Benchmark Pillars, Highs & Lows chronicle,
## Closing-Stretch Pressure Splits (Holes 15-18), and Top 2 Struggles -> TrainingRecommendationEngine.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _TrainingCatalog = preload("res://Courses/Training/training_catalog.gd")

const TIER_BENCHMARKS: Dictionary = {
	_CareerConstants.LEAGUE_AMATEUR: {
		"fir_pct": 46.0, "gir_pct": 36.0, "wedge_gir_pct": 52.0, "scrambling_pct": 28.0, "putts_per_gir": 2.05, "three_putt_pct": 14.0
	},
	_CareerConstants.LEAGUE_SEMI_PRO: {
		"fir_pct": 56.0, "gir_pct": 54.0, "wedge_gir_pct": 68.0, "scrambling_pct": 42.0, "putts_per_gir": 1.88, "three_putt_pct": 8.0
	},
	_CareerConstants.LEAGUE_PRO: {
		"fir_pct": 63.0, "gir_pct": 66.0, "wedge_gir_pct": 78.0, "scrambling_pct": 56.0, "putts_per_gir": 1.76, "three_putt_pct": 4.5
	},
}


static func get_tier_benchmarks(league_id: String) -> Dictionary:
	return TIER_BENCHMARKS.get(league_id, TIER_BENCHMARKS[_CareerConstants.LEAGUE_SEMI_PRO])


static func record_hole_telemetry(member_state: Dictionary, hole_telemetry: Dictionary) -> void:
	var cs: Dictionary = member_state.get("caddie_stats", {})
	cs["holes_tracked"] = int(cs.get("holes_tracked", 0)) + 1

	var par := int(hole_telemetry.get("par", 4))
	var strokes := int(hole_telemetry.get("strokes", par))
	var to_par := strokes - par
	var hole_num := int(hole_telemetry.get("hole_num", 1))
	var total_holes := int(hole_telemetry.get("total_holes", 18))
	var course_title := str(hole_telemetry.get("course_title", ""))

	if par >= 4:
		cs["fairway_opps"] = int(cs.get("fairway_opps", 0)) + 1
		if bool(hole_telemetry.get("fairway_hit", false)):
			cs["fairways_hit"] = int(cs.get("fairways_hit", 0)) + 1
		var miss_dir := str(hole_telemetry.get("tee_miss_dir", ""))
		if miss_dir == "left":
			cs["miss_left"] = int(cs.get("miss_left", 0)) + 1
		elif miss_dir == "right":
			cs["miss_right"] = int(cs.get("miss_right", 0)) + 1
		if bool(hole_telemetry.get("tee_penalty", false)):
			cs["penalty_tee_shots"] = int(cs.get("penalty_tee_shots", 0)) + 1
		var drive_yds := float(hole_telemetry.get("drive_yds", 0.0))
		if drive_yds > 50.0:
			var d_arr: Array = cs.get("drive_distances_yds", [])
			d_arr.append(drive_yds)
			if d_arr.size() > 120:
				d_arr = d_arr.slice(d_arr.size() - 120)
			cs["drive_distances_yds"] = d_arr
			var highs: Dictionary = cs.get("highs", {})
			if drive_yds > float(highs.get("longest_drive_yds", 0.0)):
				highs["longest_drive_yds"] = snappedf(drive_yds, 0.1)
			cs["highs"] = highs

	cs["gir_opps"] = int(cs.get("gir_opps", 0)) + 1
	var hit_gir := bool(hole_telemetry.get("gir", false))
	if hit_gir:
		cs["gir_hit"] = int(cs.get("gir_hit", 0)) + 1
	else:
		cs["scramble_opps"] = int(cs.get("scramble_opps", 0)) + 1
		if strokes <= par:
			cs["scramble_saves"] = int(cs.get("scramble_saves", 0)) + 1
		if bool(hole_telemetry.get("had_bunker_shot", false)):
			cs["sand_opps"] = int(cs.get("sand_opps", 0)) + 1
			if strokes <= par:
				cs["sand_saves"] = int(cs.get("sand_saves", 0)) + 1

	if bool(hole_telemetry.get("was_wedge_approach", false)):
		cs["wedge_opps"] = int(cs.get("wedge_opps", 0)) + 1
		if hit_gir:
			cs["wedge_gir_hit"] = int(cs.get("wedge_gir_hit", 0)) + 1
		if float(hole_telemetry.get("approach_prox_ft", 999.0)) <= 20.0:
			cs["wedge_inside_20ft"] = int(cs.get("wedge_inside_20ft", 0)) + 1

	var prox_ft := float(hole_telemetry.get("approach_prox_ft", -1.0))
	if prox_ft >= 0.0:
		var p_arr: Array = cs.get("approach_prox_ft", [])
		p_arr.append(prox_ft)
		if p_arr.size() > 120:
			p_arr = p_arr.slice(p_arr.size() - 120)
		cs["approach_prox_ft"] = p_arr

	var putts := int(hole_telemetry.get("putts", 2))
	cs["putts_total"] = int(cs.get("putts_total", 0)) + putts
	if hit_gir:
		cs["putts_on_gir"] = int(cs.get("putts_on_gir", 0)) + putts
	if putts <= 1:
		cs["one_putts"] = int(cs.get("one_putts", 0)) + 1
	elif putts >= 3:
		cs["three_putts"] = int(cs.get("three_putts", 0)) + 1
	if bool(hole_telemetry.get("short_putt_opp", false)):
		cs["short_putt_opps"] = int(cs.get("short_putt_opps", 0)) + 1
		if bool(hole_telemetry.get("short_putt_made", false)):
			cs["short_putt_makes"] = int(cs.get("short_putt_makes", 0)) + 1

	var made_putt_ft := float(hole_telemetry.get("longest_made_putt_ft", 0.0))
	if made_putt_ft > 0.0:
		var highs2: Dictionary = cs.get("highs", {})
		if made_putt_ft > float(highs2.get("longest_putt_ft", 0.0)):
			highs2["longest_putt_ft"] = snappedf(made_putt_ft, 0.1)
		cs["highs"] = highs2

	match par:
		3:
			cs["par3_strokes"] = int(cs.get("par3_strokes", 0)) + strokes
			cs["par3_holes"] = int(cs.get("par3_holes", 0)) + 1
		5:
			cs["par5_strokes"] = int(cs.get("par5_strokes", 0)) + strokes
			cs["par5_holes"] = int(cs.get("par5_holes", 0)) + 1
		_:
			cs["par4_strokes"] = int(cs.get("par4_strokes", 0)) + strokes
			cs["par4_holes"] = int(cs.get("par4_holes", 0)) + 1

	if hole_num > maxi(1, total_holes - 4):
		cs["closing_to_par"] = int(cs.get("closing_to_par", 0)) + to_par
		cs["closing_holes"] = int(cs.get("closing_holes", 0)) + 1
	else:
		cs["early_to_par"] = int(cs.get("early_to_par", 0)) + to_par
		cs["early_holes"] = int(cs.get("early_holes", 0)) + 1

	if to_par >= 2:
		cs["double_bogey_plus"] = int(cs.get("double_bogey_plus", 0)) + 1

	var lows: Dictionary = cs.get("lows", {})
	if to_par > int(lows.get("worst_hole_over_par", 0)):
		lows["worst_hole_over_par"] = to_par
		lows["worst_hole_num"] = hole_num
		lows["worst_hole_course"] = course_title
	cs["lows"] = lows
	member_state["caddie_stats"] = cs


static func record_round_summary(
	member_state: Dictionary,
	gross: int,
	to_par: int,
	holes_count: int,
	course_title: String,
	birdie_streak: int = 0
) -> void:
	var cs: Dictionary = member_state.get("caddie_stats", {})
	cs["rounds_tracked"] = int(cs.get("rounds_tracked", 0)) + 1
	var highs: Dictionary = cs.get("highs", {})
	if holes_count >= 18:
		if to_par < int(highs.get("best_18_to_par", 999)):
			highs["best_18_to_par"] = to_par
			highs["best_18_gross"] = gross
			highs["best_18_course"] = course_title
	else:
		if to_par < int(highs.get("best_9_to_par", 999)):
			highs["best_9_to_par"] = to_par
			highs["best_9_gross"] = gross
			highs["best_9_course"] = course_title
	if birdie_streak > int(highs.get("longest_birdie_streak", 0)):
		highs["longest_birdie_streak"] = birdie_streak
	cs["highs"] = highs
	member_state["caddie_stats"] = cs


static func compute_pillars_and_leaks(member_state: Dictionary) -> Dictionary:
	var cs: Dictionary = member_state.get("caddie_stats", {})
	var league_id := str(member_state.get("current_league", _CareerConstants.LEAGUE_AMATEUR))
	var bench := get_tier_benchmarks(league_id)

	var fw_opps := maxi(1, int(cs.get("fairway_opps", 0)))
	var gir_opps := maxi(1, int(cs.get("gir_opps", 0)))
	var w_opps := maxi(1, int(cs.get("wedge_opps", 0)))
	var sc_opps := maxi(1, int(cs.get("scramble_opps", 0)))
	var sand_opps := maxi(1, int(cs.get("sand_opps", 0)))
	var gir_hit := int(cs.get("gir_hit", 0))
	var holes_tracked := maxi(1, int(cs.get("holes_tracked", 0)))

	var fir_pct := (float(cs.get("fairways_hit", 0)) / float(fw_opps)) * 100.0 if int(cs.get("fairway_opps", 0)) > 0 else 50.0
	var gir_pct := (float(gir_hit) / float(gir_opps)) * 100.0 if int(cs.get("gir_opps", 0)) > 0 else 45.0
	var wedge_gir_pct := (float(cs.get("wedge_gir_hit", 0)) / float(w_opps)) * 100.0 if int(cs.get("wedge_opps", 0)) > 0 else 60.0
	var wedge_inside20 := (float(cs.get("wedge_inside_20ft", 0)) / float(w_opps)) * 100.0 if int(cs.get("wedge_opps", 0)) > 0 else 35.0
	var scrambling_pct := (float(cs.get("scramble_saves", 0)) / float(sc_opps)) * 100.0 if int(cs.get("scramble_opps", 0)) > 0 else 35.0
	var sand_save_pct := (float(cs.get("sand_saves", 0)) / float(sand_opps)) * 100.0 if int(cs.get("sand_opps", 0)) > 0 else 30.0
	var putts_per_gir := float(cs.get("putts_on_gir", 0)) / float(maxi(1, gir_hit)) if gir_hit > 0 else 1.95
	var one_putt_pct := (float(cs.get("one_putts", 0)) / float(holes_tracked)) * 100.0
	var three_putt_pct := (float(cs.get("three_putts", 0)) / float(holes_tracked)) * 100.0
	var short_putt_pct := (float(cs.get("short_putt_makes", 0)) / float(maxi(1, int(cs.get("short_putt_opps", 0))))) * 100.0 if int(cs.get("short_putt_opps", 0)) > 0 else 75.0

	var miss_l := int(cs.get("miss_left", 0))
	var miss_r := int(cs.get("miss_right", 0))
	var miss_tot := maxi(1, miss_l + miss_r)
	var miss_left_pct := (float(miss_l) / float(miss_tot)) * 100.0
	var miss_right_pct := (float(miss_r) / float(miss_tot)) * 100.0

	var closing_avg := float(cs.get("closing_to_par", 0)) / float(maxi(1, int(cs.get("closing_holes", 0))))
	var early_avg := float(cs.get("early_to_par", 0)) / float(maxi(1, int(cs.get("early_holes", 0))))

	var pillars := {
		"fir_pct": snappedf(fir_pct, 0.1),
		"gir_pct": snappedf(gir_pct, 0.1),
		"wedge_gir_pct": snappedf(wedge_gir_pct, 0.1),
		"wedge_inside_20ft_pct": snappedf(wedge_inside20, 0.1),
		"scrambling_pct": snappedf(scrambling_pct, 0.1),
		"sand_save_pct": snappedf(sand_save_pct, 0.1),
		"putts_per_gir": snappedf(putts_per_gir, 0.02),
		"one_putt_pct": snappedf(one_putt_pct, 0.1),
		"three_putt_pct": snappedf(three_putt_pct, 0.1),
		"short_putt_pct": snappedf(short_putt_pct, 0.1),
		"miss_left_pct": snappedf(miss_left_pct, 0.1),
		"miss_right_pct": snappedf(miss_right_pct, 0.1),
		"closing_to_par_per_hole": snappedf(closing_avg, 0.02),
		"early_to_par_per_hole": snappedf(early_avg, 0.02),
		"double_bogey_rate_pct": snappedf((float(cs.get("double_bogey_plus", 0)) / float(holes_tracked)) * 100.0, 0.1),
	}

	var struggles := _identify_top_struggles(cs, pillars, bench, league_id)
	return {
		"pillars": pillars,
		"benchmarks": bench,
		"highs": cs.get("highs", {}),
		"lows": cs.get("lows", {}),
		"struggles": struggles,
	}


static func _identify_top_struggles(
	cs: Dictionary,
	pillars: Dictionary,
	bench: Dictionary,
	league_id: String
) -> Array[Dictionary]:
	var diff := "pro" if league_id == _CareerConstants.LEAGUE_PRO else ("standard" if league_id == _CareerConstants.LEAGUE_SEMI_PRO else "beginner")
	var scored: Array[Dictionary] = []

	var fir_gap := float(bench["fir_pct"]) - float(pillars["fir_pct"])
	if fir_gap > 0.0 or int(cs.get("miss_right", 0)) > int(cs.get("miss_left", 0)) + 2:
		var miss_right_heavy := int(cs.get("miss_right", 0)) > int(cs.get("miss_left", 0)) * 1.4 and int(cs.get("miss_right", 0)) >= 3
		var did := "slice_cure" if miss_right_heavy else "fairway_finder"
		var drill := _TrainingCatalog.get_drill(did)
		scored.append({
			"severity": maxf(10.0, fir_gap * 1.4 + (15.0 if miss_right_heavy else 0.0)),
			"struggle_title": "Driving Accuracy & Right Miss" if miss_right_heavy else "Fairway Dispersion Leak",
			"evidence_bullets": [
				"FIR %.1f%% vs %.0f%% %s target" % [float(pillars["fir_pct"]), float(bench["fir_pct"]), _CareerConstants.get_league_label(league_id)],
				"Miss split: %.0f%% Left / %.0f%% Right" % [float(pillars["miss_left_pct"]), float(pillars["miss_right_pct"])],
			],
			"drill_id": str(drill["id"]),
			"drill_name": str(drill["name"]),
			"category_id": str(drill["category_id"]),
			"recommended_club": "Dr",
			"difficulty": diff,
		})

	var gir_gap := float(bench["gir_pct"]) - float(pillars["gir_pct"])
	if gir_gap > 0.0:
		var drill := _TrainingCatalog.get_drill("approach_bullseye")
		scored.append({
			"severity": gir_gap * 1.6,
			"struggle_title": "Approach Greens in Regulation Deficit",
			"evidence_bullets": [
				"GIR %.1f%% vs %.0f%% Tour target" % [float(pillars["gir_pct"]), float(bench["gir_pct"])],
				"Missed greens add pressure on par-saving scrambles",
			],
			"drill_id": str(drill["id"]),
			"drill_name": str(drill["name"]),
			"category_id": str(drill["category_id"]),
			"recommended_club": "7i",
			"difficulty": diff,
		})

	var wedge_gap := float(bench["wedge_gir_pct"]) - float(pillars["wedge_gir_pct"])
	if wedge_gap > 0.0:
		var drill := _TrainingCatalog.get_drill("wedge_clock")
		scored.append({
			"severity": wedge_gap * 1.35,
			"struggle_title": "Scoring Zone (45–125 yd) Wedge Precision",
			"evidence_bullets": [
				"Wedge GIR %.1f%% vs %.0f%% target" % [float(pillars["wedge_gir_pct"]), float(bench["wedge_gir_pct"])],
				"Inside-20ft rate: %.1f%%" % float(pillars["wedge_inside_20ft_pct"]),
			],
			"drill_id": str(drill["id"]),
			"drill_name": str(drill["name"]),
			"category_id": str(drill["category_id"]),
			"recommended_club": "Pw",
			"difficulty": diff,
		})

	var three_putt_gap := float(pillars["three_putt_pct"]) - float(bench["three_putt_pct"])
	var ppg_gap := (float(pillars["putts_per_gir"]) - float(bench["putts_per_gir"])) * 35.0
	if three_putt_gap > 0.0 or ppg_gap > 0.0:
		var drill := _TrainingCatalog.get_drill("skill_combine")
		scored.append({
			"severity": maxf(three_putt_gap * 2.2, ppg_gap),
			"struggle_title": "Green Speed & 3-Putt Avoidance",
			"evidence_bullets": [
				"3-Putt rate %.1f%% vs %.1f%% target" % [float(pillars["three_putt_pct"]), float(bench["three_putt_pct"])],
				"Putts per GIR: %.2f (target %.2f)" % [float(pillars["putts_per_gir"]), float(bench["putts_per_gir"])],
			],
			"drill_id": str(drill["id"]),
			"drill_name": str(drill["name"]),
			"category_id": str(drill["category_id"]),
			"recommended_club": "Pw",
			"difficulty": diff,
		})

	if scored.size() < 2:
		var fallback := _TrainingCatalog.get_drill("dispersion_tightener")
		scored.append({
			"severity": 5.0,
			"struggle_title": "Overall Scoring Dispersion Tightening",
			"evidence_bullets": ["Sharpen dispersion corridor for tighter tournament finishes"],
			"drill_id": str(fallback["id"]),
			"drill_name": str(fallback["name"]),
			"category_id": str(fallback["category_id"]),
			"recommended_club": "7i",
			"difficulty": diff,
		})
	if scored.size() < 2:
		var fallback2 := _TrainingCatalog.get_drill("fairway_finder")
		scored.append({
			"severity": 3.0,
			"struggle_title": "Tee Shot Start-Line Consistency",
			"evidence_bullets": ["Keep drives in play off the tee"],
			"drill_id": str(fallback2["id"]),
			"drill_name": str(fallback2["name"]),
			"category_id": str(fallback2["category_id"]),
			"recommended_club": "Dr",
			"difficulty": diff,
		})

	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("severity", 0.0)) > float(b.get("severity", 0.0))
	)
	return scored.slice(0, 2)
