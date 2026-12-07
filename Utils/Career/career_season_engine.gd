class_name CareerSeasonEngine
extends RefCounted

## 3-Tier Career Pyramid Engine: schedules, deterministic round conditions,
## tie-averaged points tables, Top-N-and-Ties midway cuts, Battlefield Promotions,
## Amateur Major Exemption, Q-School, Tour Cup Playoffs, OWGR, and Off-Season AI turnover.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerRNG = preload("res://Utils/Career/career_rng.gd")
const _CareerCourseService = preload("res://Utils/Career/career_course_service.gd")

const BASE_POINTS_TABLE: Array[float] = [
	500.0, 300.0, 190.0, 135.0, 110.0, 100.0, 90.0, 85.0, 80.0, 75.0,
	70.0, 67.0, 64.0, 61.0, 58.0, 55.0, 52.0, 49.0, 46.0, 43.0,
	40.0, 38.0, 36.0, 34.0, 32.0, 30.0, 28.0, 26.0, 24.0, 22.0,
	20.0, 18.0, 16.0, 14.0, 12.0, 10.0
]

const STANDARD_AMATEUR_TITLES: Array[String] = [
	"State Amateur Qualifier",
	"Regional Collegiate Invitational",
	"Western Amateur Showcase",
	"The Amateur Championship",
]

const STANDARD_SEMIPRO_TITLES: Array[String] = [
	"Sunbelt Kickoff Classic",
	"Heartland Challenger Open",
	"Coastal Resorts Invitational",
	"Mountain Valley Championship",
	"Midwest Classic",
	"Atlantic Players Showcase",
	"Penultimate Bubble Open",
	"Challenger Tour Finale",
]

const STANDARD_PRO_EVENTS: Array[Dictionary] = [
	{"title": "Season Sentry Opener", "type": _CareerConstants.EVENT_REGULAR, "mult": 1.0, "cut": 36},
	{"title": "Sun Coast Invitational", "type": _CareerConstants.EVENT_SIGNATURE, "mult": 1.5, "cut": 36},
	{"title": "MAJOR I: The Spring Tradition", "type": _CareerConstants.EVENT_MAJOR, "mult": 2.0, "cut": 40, "major_index": 0},
	{"title": "Harbour Classic", "type": _CareerConstants.EVENT_REGULAR, "mult": 1.0, "cut": 36},
	{"title": "MAJOR II: The Heritage PGA Championship", "type": _CareerConstants.EVENT_MAJOR, "mult": 2.0, "cut": 40, "major_index": 1},
	{"title": "Memorial Signature Invitational", "type": _CareerConstants.EVENT_SIGNATURE, "mult": 1.5, "cut": 36},
	{"title": "MAJOR III: The National Open", "type": _CareerConstants.EVENT_MAJOR, "mult": 2.0, "cut": 40, "major_index": 2},
	{"title": "Scottish Links Warmup", "type": _CareerConstants.EVENT_REGULAR, "mult": 1.0, "cut": 36},
	{"title": "MAJOR IV: The Open Links Championship", "type": _CareerConstants.EVENT_MAJOR, "mult": 2.0, "cut": 40, "major_index": 3},
	{"title": "Wyndham Bubble Finale", "type": _CareerConstants.EVENT_REGULAR, "mult": 1.0, "cut": 36},
	{"title": "Tour Cup Playoff Semifinal", "type": _CareerConstants.EVENT_PLAYOFF, "mult": 2.5, "cut": 0, "playoff_top": 30},
	{"title": "The Tour Championship", "type": _CareerConstants.EVENT_PLAYOFF, "mult": 3.0, "cut": 0, "playoff_top": 20},
]


static func build_season_template(
	league_id: String,
	season_num: int,
	preset: String = "standard",
	rules: Dictionary = {}
) -> Array[Dictionary]:
	var counts: Dictionary = _CareerConstants.SEASON_LENGTH_PRESETS.get(preset, _CareerConstants.SEASON_LENGTH_PRESETS["standard"])
	var target_count: int = int(counts.get(league_id, 4))
	var short_code := _CareerConstants.get_league_short_code(league_id)

	var am_rounds: int = int(rules.get("amateur_rounds", 1))
	var reg_rounds: int = int(rules.get("regular_rounds", 2))
	var maj_rounds: int = int(rules.get("major_rounds", 4))

	var events: Array[Dictionary] = []

	if league_id == _CareerConstants.LEAGUE_AMATEUR:
		var base_titles := STANDARD_AMATEUR_TITLES.duplicate()
		if target_count < base_titles.size():
			base_titles = [base_titles[0], base_titles[2], base_titles[3]]
		elif target_count > base_titles.size():
			base_titles = [
				"Spring District Open", "State Amateur Qualifier", "Regional Collegiate Invitational",
				"Southern Amateur Classic", "Western Amateur Showcase", "The Amateur Championship"
			]
		for i in range(base_titles.size()):
			var is_last := (i == base_titles.size() - 1)
			var is_sig := (i == base_titles.size() - 2)
			var etype := _CareerConstants.EVENT_MAJOR if is_last else (_CareerConstants.EVENT_SIGNATURE if is_sig else _CareerConstants.EVENT_REGULAR)
			var mult := 2.0 if is_last else (1.5 if is_sig else 1.0)
			events.append({
				"event_index": i,
				"event_slot_id": "S%02d_%s_E%02d" % [season_num, short_code, i + 1],
				"league_id": league_id,
				"title": base_titles[i],
				"event_type": etype,
				"multiplier": mult,
				"tee_color": "Blue" if (is_last or is_sig) else "White",
				"total_rounds": am_rounds,
				"has_cut": false,
				"cut_line_count": 0,
				"field_size": 40,
			})
		return events

	if league_id == _CareerConstants.LEAGUE_SEMI_PRO:
		var titles: Array[String] = []
		if target_count <= 5:
			titles = [
				"Sunbelt Kickoff Classic", "Coastal Resorts Invitational",
				"Midwest Classic", "Penultimate Bubble Open", "Challenger Tour Finale"
			]
		elif target_count >= 12:
			titles = [
				"Sunbelt Kickoff Classic", "Desert Mesa Open", "Heartland Challenger Open",
				"Coastal Resorts Invitational", "Pine Valley Showcase", "Mountain Valley Championship",
				"Midwest Classic", "Great Lakes Open", "Atlantic Players Showcase",
				"Southern Oaks Invitational", "Penultimate Bubble Open", "Challenger Tour Finale"
			]
		else:
			titles = STANDARD_SEMIPRO_TITLES.duplicate()

		for i in range(titles.size()):
			var is_finale := (i == titles.size() - 1)
			var is_sig := (not is_finale and (i % 3 == 2))
			var etype := _CareerConstants.EVENT_PLAYOFF if is_finale else (_CareerConstants.EVENT_SIGNATURE if is_sig else _CareerConstants.EVENT_REGULAR)
			var mult := 2.0 if is_finale else (1.5 if is_sig else 1.0)
			var rounds := reg_rounds
			events.append({
				"event_index": i,
				"event_slot_id": "S%02d_%s_E%02d" % [season_num, short_code, i + 1],
				"league_id": league_id,
				"title": titles[i],
				"event_type": etype,
				"multiplier": mult,
				"tee_color": "Black" if is_finale else "Blue",
				"total_rounds": rounds,
				"has_cut": (not is_finale and rounds >= 2),
				"cut_line_count": 30 if not is_finale else 0,
				"field_size": 45 if is_finale else 60,
			})
		return events

	# Premier Pro Tour
	var pro_defs: Array[Dictionary] = []
	if target_count <= 8:
		# Short preset preserves all 4 Majors + Tour Championship
		pro_defs = [
			STANDARD_PRO_EVENTS[0],
			STANDARD_PRO_EVENTS[2], # Major I
			STANDARD_PRO_EVENTS[4], # Major II
			STANDARD_PRO_EVENTS[5],
			STANDARD_PRO_EVENTS[6], # Major III
			STANDARD_PRO_EVENTS[8], # Major IV
			STANDARD_PRO_EVENTS[10],
			STANDARD_PRO_EVENTS[11],
		]
	elif target_count >= 18:
		pro_defs = STANDARD_PRO_EVENTS.duplicate(true)
		var extras := [
			{"title": "Aloha Island Open", "type": _CareerConstants.EVENT_REGULAR, "mult": 1.0, "cut": 36},
			{"title": "Palm Desert Classic", "type": _CareerConstants.EVENT_REGULAR, "mult": 1.0, "cut": 36},
			{"title": "Bayou Players Championship", "type": _CareerConstants.EVENT_SIGNATURE, "mult": 1.5, "cut": 36},
			{"title": "Prairie Dunes Open", "type": _CareerConstants.EVENT_REGULAR, "mult": 1.0, "cut": 36},
			{"title": "Canadian Pine Classic", "type": _CareerConstants.EVENT_REGULAR, "mult": 1.0, "cut": 36},
			{"title": "Autumn Heritage Classic", "type": _CareerConstants.EVENT_SIGNATURE, "mult": 1.5, "cut": 36},
		]
		for ex_i in range(extras.size()):
			pro_defs.insert(mini(pro_defs.size() - 2, 1 + ex_i * 2), extras[ex_i])
	else:
		pro_defs = STANDARD_PRO_EVENTS.duplicate(true)

	for i in range(pro_defs.size()):
		var d: Dictionary = pro_defs[i]
		var etype := str(d.get("type", _CareerConstants.EVENT_REGULAR))
		var is_major := (etype == _CareerConstants.EVENT_MAJOR)
		var is_playoff := (etype == _CareerConstants.EVENT_PLAYOFF)
		var rounds := maj_rounds if is_major else reg_rounds
		var cut_cnt := int(d.get("cut", 36))
		var ev_entry := {
			"event_index": i,
			"event_slot_id": "S%02d_%s_E%02d" % [season_num, short_code, i + 1],
			"league_id": league_id,
			"title": str(d.get("title", "Pro Event")),
			"event_type": etype,
			"multiplier": float(d.get("mult", 1.0)),
			"tee_color": "Black" if (is_major or is_playoff) else "Blue",
			"total_rounds": rounds,
			"has_cut": (cut_cnt > 0 and rounds >= 2),
			"cut_line_count": cut_cnt,
			"field_size": 80 if is_major else (int(d.get("playoff_top", 72)) if is_playoff else 72),
		}
		if d.has("major_index"):
			ev_entry["major_index"] = int(d["major_index"])
		if d.has("playoff_top"):
			ev_entry["playoff_top"] = int(d["playoff_top"])
		events.append(ev_entry)

	return events


static func initialize_member_season(
	member_state: Dictionary,
	meta: Dictionary,
	season_num: int,
	league_id: String
) -> Array[Dictionary]:
	var rules: Dictionary = meta.get("rules", {})
	var preset := str(rules.get("season_length_preset", "standard"))
	var events := build_season_template(league_id, season_num, preset, rules)

	var courses: Array = []
	if season_num == 1:
		var s1_map: Dictionary = meta.get("season_1_courses", {})
		courses = s1_map.get(league_id, [])
	if courses.is_empty():
		var req_holes := _CareerConstants.get_required_holes(str(rules.get("hole_length", "Full 18")))
		courses = _CareerCourseService.select_season_courses(
			str(meta.get("universe_seed_str", "123456789")),
			season_num,
			league_id,
			events,
			bool(rules.get("prefer_downloaded_courses", true)),
			bool(meta.get("is_cloud_shared", false)),
			req_holes
		)

	for i in range(events.size()):
		if i < courses.size() and courses[i] is Dictionary:
			events[i]["course_slot"] = courses[i].duplicate(true)
		else:
			events[i]["course_slot"] = {}

	# Inject Amateur Champion Major III guest invite if earned last season (Hole CH17)
	if int(member_state.get("amateur_major_exemption_season", 0)) == season_num and league_id != _CareerConstants.LEAGUE_PRO:
		var major3_defs := [STANDARD_PRO_EVENTS[6].duplicate(true)]
		var req_holes := _CareerConstants.get_required_holes(str(rules.get("hole_length", "Full 18")))
		var m3_courses := _CareerCourseService.select_season_courses(
			str(meta.get("universe_seed_str", "123456789")),
			season_num,
			_CareerConstants.LEAGUE_PRO,
			major3_defs,
			bool(rules.get("prefer_downloaded_courses", true)),
			bool(meta.get("is_cloud_shared", false)),
			req_holes
		)
		var invite_ev := {
			"event_index": events.size(),
			"event_slot_id": "S%02d_INVITE_MAJOR3" % season_num,
			"league_id": _CareerConstants.LEAGUE_PRO,
			"title": "EXEMPTION: MAJOR III — The National Open",
			"event_type": _CareerConstants.EVENT_MAJOR,
			"multiplier": 2.0,
			"tee_color": "Black",
			"total_rounds": int(rules.get("major_rounds", 4)),
			"has_cut": int(rules.get("major_rounds", 4)) >= 2,
			"cut_line_count": 40,
			"field_size": 80,
			"major_index": 2,
			"is_major_exemption": true,
			"course_slot": m3_courses[0] if not m3_courses.is_empty() else {},
		}
		var insert_pos := maxi(0, events.size() - 1)
		events.insert(insert_pos, invite_ev)
		for idx in range(events.size()):
			events[idx]["event_index"] = idx

	member_state["current_season"] = season_num
	member_state["current_league"] = league_id
	member_state["current_event_idx"] = 0
	member_state["current_round_num"] = 1
	member_state["season_points"] = 0.0
	member_state["season_wins"] = 0
	member_state["season_schedule"] = events
	member_state["season_events"] = {}
	member_state["active_qschool"] = {}
	member_state["ai_season_standings"] = {}
	return events


static func get_event_round_conditions(
	universe_seed_str: String,
	season_num: int,
	event_def: Dictionary,
	round_num: int
) -> Dictionary:
	var slot_id := str(event_def.get("event_slot_id", "E01"))
	var league_id := str(event_def.get("league_id", _CareerConstants.LEAGUE_AMATEUR))
	var major_idx := int(event_def.get("major_index", -1))
	var rng = _CareerRNG.from_context(universe_seed_str, ["cond", season_num, slot_id, round_num])

	var wind_min := 2.0
	var wind_max := 9.0
	var rain_prob := 0.08
	var green_choices: Array[String] = ["Normal"]

	match league_id:
		_CareerConstants.LEAGUE_SEMI_PRO:
			wind_min = 4.0
			wind_max = 14.0
			rain_prob = 0.12
			green_choices = ["Normal", "Fast"]
		_CareerConstants.LEAGUE_PRO:
			wind_min = 5.0
			wind_max = 18.0
			rain_prob = 0.12
			green_choices = ["Fast"]
			if str(event_def.get("event_type", "")) == _CareerConstants.EVENT_MAJOR:
				green_choices = ["Fast", "Very Fast"]
				if major_idx == 3:
					wind_min = 8.0
					wind_max = 22.0
					rain_prob = 0.22

	var wind_mph: float = snappedf(lerpf(wind_min, wind_max, rng.next_float()), 0.5)
	var wind_dir: float = float(rng.next_float()) * TAU
	var green_speed: String = str(green_choices[rng.next_int_range(0, green_choices.size() - 1)])
	var is_rain: bool = rng.next_float() < rain_prob
	var pin_seed: int = int(rng.next_int_range(1, 2000000000))

	return {
		"wind_speed_mph": wind_mph,
		"wind_dir_rad": wind_dir,
		"green_speed": green_speed,
		"is_rain": is_rain,
		"pin_seed": pin_seed,
	}


static func get_base_points_for_rank(rank_1_based: int) -> float:
	if rank_1_based <= 0:
		return 0.0
	if rank_1_based <= BASE_POINTS_TABLE.size():
		return BASE_POINTS_TABLE[rank_1_based - 1]
	if rank_1_based <= 60:
		return maxf(2.0, 9.0 - float(rank_1_based - 37) * 0.3)
	return 1.0


## Computes tie-averaged Tour Points for all made-cut competitors. Missed cut = 0.0 pts.
## Each entry must have {"entity_id": String, "to_par": int, "made_cut": bool}.
static func calculate_event_points(
	standings_entries: Array[Dictionary],
	event_multiplier: float,
	universe_seed_str: String = "",
	season_num: int = 1,
	event_slot_id: String = ""
) -> Array[Dictionary]:
	var made_cut: Array[Dictionary] = []
	var missed_cut: Array[Dictionary] = []
	for e in standings_entries:
		var copy := e.duplicate(true)
		if bool(copy.get("made_cut", true)):
			made_cut.append(copy)
		else:
			copy["status"] = "CUT"
			copy["points_awarded"] = 0.0
			missed_cut.append(copy)

	made_cut.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := int(a.get("to_par", 999))
		var tb := int(b.get("to_par", 999))
		if ta == tb:
			return str(a.get("entity_id", "")) < str(b.get("entity_id", ""))
		return ta < tb
	)

	# Break AI-only 1st-place ties deterministically if no human is in the tie
	if made_cut.size() >= 2 and int(made_cut[0].get("to_par", 0)) == int(made_cut[1].get("to_par", 0)):
		var top_par := int(made_cut[0].get("to_par", 0))
		var tied_top: Array[Dictionary] = []
		var any_human := false
		for entry in made_cut:
			if int(entry.get("to_par", 0)) == top_par:
				tied_top.append(entry)
				if bool(entry.get("is_human", false)):
					any_human = true
			else:
				break
		if not any_human and tied_top.size() > 1 and not universe_seed_str.is_empty():
			var p_rng = _CareerRNG.from_context(universe_seed_str, ["ai_playoff", season_num, event_slot_id])
			var winner_idx: int = int(p_rng.next_int_range(0, tied_top.size() - 1))
			var winner := tied_top[winner_idx]
			winner["won_playoff"] = true
			made_cut.remove_at(winner_idx)
			made_cut.insert(0, winner)

	# Assign ranks and split tie points
	var i: int = 0
	while i < made_cut.size():
		var j: int = i + 1
		var cur_par := int(made_cut[i].get("to_par", 0))
		var is_playoff_winner := (i == 0 and bool(made_cut[i].get("won_playoff", false)))
		if not is_playoff_winner:
			while j < made_cut.size() and int(made_cut[j].get("to_par", 0)) == cur_par:
				j += 1
		var tie_count := j - i
		var sum_base := 0.0
		for k in range(i, j):
			sum_base += get_base_points_for_rank(k + 1)
		var avg_pts := snappedf((sum_base / float(tie_count)) * event_multiplier, 0.01)
		for k in range(i, j):
			made_cut[k]["rank"] = i + 1
			made_cut[k]["tied"] = (tie_count > 1)
			made_cut[k]["points_awarded"] = avg_pts
			made_cut[k]["status"] = "FINISHED"
		i = j

	var next_rank := made_cut.size() + 1
	for m in missed_cut:
		m["rank"] = next_rank
		next_rank += 1

	var combined: Array[Dictionary] = []
	combined.append_array(made_cut)
	combined.append_array(missed_cut)
	return combined


## Applies Top-N and Ties Midway Cut (Holes CH14, CH15).
static func apply_midway_cut(entries: Array[Dictionary], cut_line_count: int) -> Dictionary:
	if cut_line_count <= 0 or entries.size() <= cut_line_count:
		for e in entries:
			e["made_cut"] = true
			e["status"] = "ACTIVE"
		return {"cut_score_to_par": 999, "made_cut_count": entries.size(), "entries": entries}

	var sorted := entries.duplicate(true)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("to_par", 999)) < int(b.get("to_par", 999))
	)
	var cut_score := int(sorted[cut_line_count - 1].get("to_par", 0))
	var made_cnt := 0
	for i in range(sorted.size()):
		sorted[i]["rank"] = i + 1
		if int(sorted[i].get("to_par", 0)) <= cut_score:
			sorted[i]["made_cut"] = true
			sorted[i]["status"] = "ACTIVE"
			made_cnt += 1
		else:
			sorted[i]["made_cut"] = false
			sorted[i]["status"] = "CUT"
	return {
		"cut_score_to_par": cut_score,
		"made_cut_count": made_cnt,
		"entries": sorted,
	}


static func evaluate_standings_status_zones(league_id: String, standings: Array[Dictionary]) -> Dictionary:
	var zones: Dictionary = {}
	for i in range(standings.size()):
		var row := standings[i]
		var eid := str(row.get("entity_id", ""))
		var rank := i + 1
		var zone := "safe"
		var label := "Card Safe"
		match league_id:
			_CareerConstants.LEAGUE_AMATEUR:
				if rank <= 15:
					zone = "promote"
					label = "Auto-Promotion to Semi-Pro"
				else:
					zone = "qschool"
					label = "Q-School Qualifier"
			_CareerConstants.LEAGUE_SEMI_PRO:
				if rank <= 10:
					zone = "promote"
					label = "Graduate 10 (Pro Tour Card)"
				elif rank <= 45:
					zone = "bubble"
					label = "Challenger Finale Eligible"
				else:
					zone = "danger"
					label = "Relegation / Q-School Risk"
			_CareerConstants.LEAGUE_PRO:
				if rank <= 20:
					zone = "promote"
					label = "Tour Championship & Majors Lock"
				elif rank <= 30:
					zone = "promote"
					label = "Playoffs & Majors Exempt"
				elif rank <= 50:
					zone = "safe"
					label = "Full Pro Card Retained"
				elif rank <= 60:
					zone = "bubble"
					label = "Conditional Bubble (Q-School)"
				else:
					zone = "danger"
					label = "Relegation Zone"
		zones[eid] = {"rank": rank, "zone": zone, "label": label}
	return zones


static func evaluate_season_end_transition(
	league_id: String,
	season_rank: int,
	finale_rank: int = 999,
	qschool_rank: int = 0
) -> Dictionary:
	match league_id:
		_CareerConstants.LEAGUE_AMATEUR:
			if season_rank <= 15:
				return {"next_league": _CareerConstants.LEAGUE_SEMI_PRO, "outcome": "promoted", "requires_qschool": false}
			if qschool_rank > 0:
				return {
					"next_league": _CareerConstants.LEAGUE_SEMI_PRO if qschool_rank <= 10 else _CareerConstants.LEAGUE_AMATEUR,
					"outcome": "qschool_promoted" if qschool_rank <= 10 else "retained",
					"requires_qschool": false,
				}
			return {"next_league": _CareerConstants.LEAGUE_AMATEUR, "outcome": "qschool_pending", "requires_qschool": true}

		_CareerConstants.LEAGUE_SEMI_PRO:
			if season_rank <= 10:
				return {"next_league": _CareerConstants.LEAGUE_PRO, "outcome": "promoted_graduate_10", "requires_qschool": false}
			if season_rank <= 45 and finale_rank <= 5:
				return {"next_league": _CareerConstants.LEAGUE_PRO, "outcome": "promoted_finale_top5", "requires_qschool": false}
			if season_rank <= 45:
				return {"next_league": _CareerConstants.LEAGUE_SEMI_PRO, "outcome": "retained", "requires_qschool": false}
			if qschool_rank > 0:
				return {
					"next_league": _CareerConstants.LEAGUE_SEMI_PRO if qschool_rank <= 10 else _CareerConstants.LEAGUE_AMATEUR,
					"outcome": "qschool_retained" if qschool_rank <= 10 else "relegated",
					"requires_qschool": false,
				}
			return {"next_league": _CareerConstants.LEAGUE_SEMI_PRO, "outcome": "qschool_pending", "requires_qschool": true}

		_CareerConstants.LEAGUE_PRO:
			if season_rank <= 30:
				return {"next_league": _CareerConstants.LEAGUE_PRO, "outcome": "playoffs_and_majors_exempt", "requires_qschool": false}
			if season_rank <= 50:
				return {"next_league": _CareerConstants.LEAGUE_PRO, "outcome": "retained", "requires_qschool": false}
			if season_rank <= 60:
				if qschool_rank > 0:
					return {
						"next_league": _CareerConstants.LEAGUE_PRO if qschool_rank <= 10 else _CareerConstants.LEAGUE_SEMI_PRO,
						"outcome": "qschool_retained" if qschool_rank <= 10 else "relegated",
						"requires_qschool": false,
					}
				return {"next_league": _CareerConstants.LEAGUE_PRO, "outcome": "qschool_pending", "requires_qschool": true}
			return {"next_league": _CareerConstants.LEAGUE_SEMI_PRO, "outcome": "relegated", "requires_qschool": false}

	return {"next_league": league_id, "outcome": "retained", "requires_qschool": false}


static func get_owgr_field_strength_multiplier(league_id: String, event_type: String) -> float:
	if league_id == _CareerConstants.LEAGUE_AMATEUR:
		return 0.15
	if league_id == _CareerConstants.LEAGUE_SEMI_PRO:
		return 0.45
	match event_type:
		_CareerConstants.EVENT_MAJOR:
			return 2.0
		_CareerConstants.EVENT_PLAYOFF:
			return 1.6
		_CareerConstants.EVENT_SIGNATURE:
			return 1.35
		_:
			return 1.0


static func compute_owgr_points_from_history(history: Array) -> float:
	# Rolling 8-event weighted OWGR: last 4 weight 1.0, prior 4 decay linearly to 0.5
	var recent := history.slice(maxi(0, history.size() - 8))
	var total := 0.0
	var count := recent.size()
	for i in range(count):
		var rec_from_latest := (count - 1) - i
		var weight := 1.0
		if rec_from_latest >= 4:
			weight = lerpf(0.875, 0.5, float(rec_from_latest - 4) / 3.0)
		total += float(recent[i]) * weight
	return snappedf(total, 0.01)


static func build_owgr_event_points(base_points_1x: float, league_id: String, event_type: String) -> float:
	return snappedf((base_points_1x / 10.0) * get_owgr_field_strength_multiplier(league_id, event_type), 0.01)


static func apply_offseason_ai_turnover(
	roster: Array[Dictionary],
	ai_roster_state: Dictionary,
	ai_season_standings: Dictionary
) -> Dictionary:
	var pro_list: Array[Dictionary] = []
	var sp_list: Array[Dictionary] = []
	var am_list: Array[Dictionary] = []

	for g in roster:
		var gid := str(g.get("golfer_id", ""))
		if bool(g.get("retired", false)):
			continue
		var cur_lg := str(ai_roster_state.get(gid, {}).get("current_league", g.get("current_league", g.get("initial_league", _CareerConstants.LEAGUE_AMATEUR))))
		var pts := float(ai_season_standings.get(gid, float(g.get("ratings", {}).get("overall", 70)) * 2.0))
		var item := {"gid": gid, "pts": pts}
		match cur_lg:
			_CareerConstants.LEAGUE_PRO:
				pro_list.append(item)
			_CareerConstants.LEAGUE_SEMI_PRO:
				sp_list.append(item)
			_:
				am_list.append(item)

	var sort_desc := func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["pts"]) > float(b["pts"])
	pro_list.sort_custom(sort_desc)
	sp_list.sort_custom(sort_desc)
	am_list.sort_custom(sort_desc)

	var swap_pro_sp := mini(15, mini(pro_list.size(), sp_list.size()))
	for i in range(swap_pro_sp):
		var up_id := str(sp_list[i]["gid"])
		var down_id := str(pro_list[pro_list.size() - 1 - i]["gid"])
		_set_roster_league(ai_roster_state, up_id, _CareerConstants.LEAGUE_PRO)
		_set_roster_league(ai_roster_state, down_id, _CareerConstants.LEAGUE_SEMI_PRO)

	var swap_sp_am := mini(10, mini(sp_list.size(), am_list.size()))
	for i in range(swap_sp_am):
		var up_id := str(am_list[i]["gid"])
		var down_id := str(sp_list[sp_list.size() - 1 - i]["gid"])
		_set_roster_league(ai_roster_state, up_id, _CareerConstants.LEAGUE_SEMI_PRO)
		_set_roster_league(ai_roster_state, down_id, _CareerConstants.LEAGUE_AMATEUR)

	return ai_roster_state


static func _set_roster_league(delta: Dictionary, gid: String, league_id: String) -> void:
	if not delta.has(gid) or not (delta[gid] is Dictionary):
		delta[gid] = {}
	delta[gid]["current_league"] = league_id
