class_name CareerRivalsAndLegacy
extends RefCounted

## 24 Tier Rivals, Best-of-5 / 100-Point Rivalry Clashes, Dynamic Emergent Rivalries,
## Engraved Trophy Catalog, 8-Rank GOAT Legacy Ladder, and Dynamic Tour Wire News.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")

const GOAT_RANKS: Array[Dictionary] = [
	{"min_score": 0, "title": "Clubhouse Amateur"},
	{"min_score": 250, "title": "Challenger Contender"},
	{"min_score": 750, "title": "Tour Card Holder"},
	{"min_score": 1800, "title": "Tour Champion"},
	{"min_score": 4000, "title": "Major Champion"},
	{"min_score": 8000, "title": "World No. 1"},
	{"min_score": 15000, "title": "First-Ballot Hall of Famer"},
	{"min_score": 30000, "title": "Immortal GOAT"},
]

const GOAT_BENCHMARKS: Dictionary = {
	"pro_wins": 82,
	"majors": 15,
	"cuts_streak": 142,
	"grand_slam_count": 4,
}


static func ensure_initial_rival(member_state: Dictionary, league_id: String) -> String:
	var r_state: Dictionary = member_state.get("rivals", {})
	var cur := str(r_state.get("active_rival_id", ""))
	if not cur.is_empty():
		return cur
	var ids := _CareerGolferGenerator.get_named_rival_ids_for_tier(league_id)
	# Pick the entry-level #8 ranked rival in tier to climb up toward #1!
	var chosen := ids[ids.size() - 1] if not ids.is_empty() else "AI_148"
	r_state["active_rival_id"] = chosen
	r_state["clash_points_you"] = 0
	r_state["clash_points_rival"] = 0
	r_state["clash_events_played"] = 0
	member_state["rivals"] = r_state
	return chosen


static func set_active_rival(member_state: Dictionary, rival_id: String) -> void:
	var r_state: Dictionary = member_state.get("rivals", {})
	r_state["active_rival_id"] = rival_id
	r_state["clash_points_you"] = 0
	r_state["clash_points_rival"] = 0
	r_state["clash_events_played"] = 0
	member_state["rivals"] = r_state


static func get_goat_rank_info(legacy_score: int) -> Dictionary:
	var cur := GOAT_RANKS[0]
	var next_rank: Dictionary = {}
	for i in range(GOAT_RANKS.size()):
		if legacy_score >= int(GOAT_RANKS[i]["min_score"]):
			cur = GOAT_RANKS[i]
			next_rank = GOAT_RANKS[i + 1] if i + 1 < GOAT_RANKS.size() else {}
	return {
		"title": str(cur["title"]),
		"min_score": int(cur["min_score"]),
		"next_title": str(next_rank.get("title", "Max Rank")),
		"next_score": int(next_rank.get("min_score", legacy_score)),
		"legacy_score": legacy_score,
	}


static func record_event_rivalry_and_trophies(
	member_state: Dictionary,
	event_def: Dictionary,
	final_leaderboard: Array[Dictionary],
	human_member_key: String,
	partner_golfer_id: String = "",
	human_round_scores: Array[int] = [],
	rival_round_scores: Array[int] = []
) -> Dictionary:
	var result := {
		"trophy_unlocked": {},
		"clash_completed": false,
		"clash_won": false,
		"next_rival_unlocked": "",
		"emergent_rival_prompt": "",
		"legacy_earned": 0,
	}

	var human_row: Dictionary = {}
	var rival_id := str(member_state.get("rivals", {}).get("active_rival_id", ""))
	var rival_row: Dictionary = {}
	for row in final_leaderboard:
		var eid := str(row.get("entity_id", ""))
		if eid == human_member_key or bool(row.get("is_human", false)):
			human_row = row
		elif eid == rival_id:
			rival_row = row

	var human_rank := int(human_row.get("rank", 999))
	var league_id := str(event_def.get("league_id", member_state.get("current_league", _CareerConstants.LEAGUE_AMATEUR)))
	var etype := str(event_def.get("event_type", _CareerConstants.EVENT_REGULAR))
	var season_num := int(member_state.get("current_season", 1))
	var course_title := str(event_def.get("course_slot", {}).get("title", "Tour Venue"))

	# 1. Trophy engraving on Victory (1st place)
	if human_rank == 1 and bool(human_row.get("made_cut", true)):
		var trophy_title := _get_trophy_title(league_id, etype, event_def)
		var trophy := {
			"trophy_id": "T_%s_%s" % [str(event_def.get("event_slot_id", "EV")), str(Time.get_unix_time_from_system())],
			"title": trophy_title,
			"event_title": str(event_def.get("title", trophy_title)),
			"tier": league_id,
			"event_type": etype,
			"major_index": int(event_def.get("major_index", -1)),
			"course_title": course_title,
			"season_num": season_num,
			"winning_to_par": int(human_row.get("to_par", 0)),
			"winning_gross": int(human_row.get("gross", 0)),
			"timestamp": int(Time.get_unix_time_from_system()),
		}
		var trophies: Array = member_state.get("trophies", [])
		trophies.append(trophy)
		member_state["trophies"] = trophies
		result["trophy_unlocked"] = trophy

		var win_legacy := 120
		if league_id == _CareerConstants.LEAGUE_SEMI_PRO:
			win_legacy = 260
		elif league_id == _CareerConstants.LEAGUE_PRO:
			win_legacy = 1200 if etype == _CareerConstants.EVENT_MAJOR else (900 if etype == _CareerConstants.EVENT_PLAYOFF else 550)
		member_state["legacy_score"] = int(member_state.get("legacy_score", 0)) + win_legacy
		result["legacy_earned"] = int(result["legacy_earned"]) + win_legacy
	elif bool(human_row.get("made_cut", true)) and human_rank <= 10:
		var top10_legacy := 25 if league_id == _CareerConstants.LEAGUE_AMATEUR else (50 if league_id == _CareerConstants.LEAGUE_SEMI_PRO else 110)
		member_state["legacy_score"] = int(member_state.get("legacy_score", 0)) + top10_legacy
		result["legacy_earned"] = int(result["legacy_earned"]) + top10_legacy

	# 2. H2H & Rivalry Clash scoring
	var r_state: Dictionary = member_state.get("rivals", {})
	if not rival_row.is_empty():
		var rival_rank := int(rival_row.get("rank", 999))
		var h2h: Dictionary = r_state.get("h2h_records", {})
		var rec: Dictionary = h2h.get(rival_id, {"wins": 0, "losses": 0, "ties": 0})
		var pts_you := 0
		var pts_riv := 0

		if human_rank < rival_rank:
			rec["wins"] = int(rec.get("wins", 0)) + 1
			pts_you += 30 if human_rank <= 5 else 20
		elif rival_rank < human_rank:
			rec["losses"] = int(rec.get("losses", 0)) + 1
			pts_riv += 30 if rival_rank <= 5 else 20
		else:
			rec["ties"] = int(rec.get("ties", 0)) + 1

		var r_cnt := mini(human_round_scores.size(), rival_round_scores.size())
		for ri in range(r_cnt):
			if human_round_scores[ri] < rival_round_scores[ri]:
				pts_you += 5
			elif rival_round_scores[ri] < human_round_scores[ri]:
				pts_riv += 5

		if partner_golfer_id == rival_id and human_rank < rival_rank:
			pts_you += 15
		elif partner_golfer_id == rival_id and rival_rank < human_rank:
			pts_riv += 15

		h2h[rival_id] = rec
		r_state["h2h_records"] = h2h
		r_state["clash_points_you"] = int(r_state.get("clash_points_you", 0)) + pts_you
		r_state["clash_points_rival"] = int(r_state.get("clash_points_rival", 0)) + pts_riv
		r_state["clash_events_played"] = int(r_state.get("clash_events_played", 0)) + 1

		var cy := int(r_state["clash_points_you"])
		var cr := int(r_state["clash_points_rival"])
		var ce := int(r_state["clash_events_played"])
		if cy >= 100 or cr >= 100 or ce >= 5:
			result["clash_completed"] = true
			var you_won_clash := cy >= cr
			result["clash_won"] = you_won_clash
			if you_won_clash:
				var conquered: Array = r_state.get("conquered_rivals", [])
				if not (rival_id in conquered):
					conquered.append(rival_id)
				r_state["conquered_rivals"] = conquered
				member_state["legacy_score"] = int(member_state.get("legacy_score", 0)) + 150
				result["legacy_earned"] = int(result["legacy_earned"]) + 150

				var trophies2: Array = member_state.get("trophies", [])
				trophies2.append({
					"trophy_id": "RIVAL_%s_%d" % [rival_id, season_num],
					"title": "Rivalry Showdown Belt vs. %s" % str(rival_row.get("name", rival_id)),
					"event_title": "Rivalry Clash Conquered",
					"tier": league_id,
					"event_type": "rivalry",
					"major_index": -1,
					"course_title": course_title,
					"season_num": season_num,
					"winning_to_par": int(human_row.get("to_par", 0)),
					"winning_gross": int(human_row.get("gross", 0)),
					"timestamp": int(Time.get_unix_time_from_system()),
				})
				member_state["trophies"] = trophies2

				# Unlock next stronger rival in tier (descending rank_in_tier 8 -> 1)
				var tier_ids := _CareerGolferGenerator.get_named_rival_ids_for_tier(league_id)
				var cur_idx := tier_ids.find(rival_id)
				var next_id := rival_id
				if cur_idx > 0:
					next_id = tier_ids[cur_idx - 1]
				elif league_id != _CareerConstants.LEAGUE_PRO:
					var next_lg := _CareerConstants.get_next_league(league_id)
					var n_ids := _CareerGolferGenerator.get_named_rival_ids_for_tier(next_lg)
					if not n_ids.is_empty():
						next_id = n_ids[n_ids.size() - 1]
				r_state["active_rival_id"] = next_id
				result["next_rival_unlocked"] = next_id
			r_state["clash_points_you"] = 0
			r_state["clash_points_rival"] = 0
			r_state["clash_events_played"] = 0

	# 3. Dynamic Emergent Rivalries (within 1 stroke across 2 events or playoff)
	if not human_row.is_empty():
		var h_tp := int(human_row.get("to_par", 0))
		var close_tracker: Dictionary = r_state.get("emergent_close_tracker", {})
		var emergent_list: Array = r_state.get("emergent_candidates", [])
		for row in final_leaderboard:
			var eid := str(row.get("entity_id", ""))
			if eid == human_member_key or eid == rival_id or bool(row.get("is_human", false)):
				continue
			if absi(int(row.get("to_par", 999)) - h_tp) <= 1 and int(row.get("rank", 999)) <= 10:
				close_tracker[eid] = int(close_tracker.get(eid, 0)) + 1
				if int(close_tracker[eid]) >= 2 and not (eid in emergent_list):
					emergent_list.append(eid)
					result["emergent_rival_prompt"] = "New Emergent Rivalry Available: %s!" % str(row.get("name", eid))
		r_state["emergent_close_tracker"] = close_tracker
		r_state["emergent_candidates"] = emergent_list

	member_state["rivals"] = r_state

	# 4. Append Tour Wire headlines
	var wire: Array = member_state.get("tour_wire", [])
	if not final_leaderboard.is_empty():
		var win_row := final_leaderboard[0]
		wire.insert(0, {
			"season": season_num,
			"headline": "%s captures %s at %s (%s)!" % [
				str(win_row.get("name", "Champion")),
				str(event_def.get("title", "Event")),
				course_title,
				_fmt_tp(int(win_row.get("to_par", 0))),
			],
			"ts": int(Time.get_unix_time_from_system()),
		})
	if not str(result["emergent_rival_prompt"]).is_empty():
		wire.insert(0, {"season": season_num, "headline": str(result["emergent_rival_prompt"]), "ts": int(Time.get_unix_time_from_system())})
	if wire.size() > 20:
		wire.resize(20)
	member_state["tour_wire"] = wire

	return result


static func _get_trophy_title(league_id: String, etype: String, event_def: Dictionary) -> String:
	if league_id == _CareerConstants.LEAGUE_AMATEUR:
		return "Amateur Championship Silver Bowl" if etype == _CareerConstants.EVENT_MAJOR else "Amateur Cup"
	if league_id == _CareerConstants.LEAGUE_SEMI_PRO:
		return "Challenger Finale Cup" if etype == _CareerConstants.EVENT_PLAYOFF else "Challenger Crystal Trophy"
	if etype == _CareerConstants.EVENT_MAJOR:
		match int(event_def.get("major_index", 0)):
			0:
				return "Tradition Green Crest"
			1:
				return "Wanama Championship Cup"
			2:
				return "National Open Trophy"
			_:
				return "Links Claret Jug"
	if etype == _CareerConstants.EVENT_PLAYOFF:
		return "Tour Cup Playoff Trophy"
	return "Pro Tour Silver Claret"


static func _fmt_tp(tp: int) -> String:
	if tp == 0:
		return "E"
	return ("+%d" % tp) if tp > 0 else str(tp)
