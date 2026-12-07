class_name CareerConstants
extends RefCounted

## Shared constants, enums, skill baselines, archetypes, and course blacklists
## for Virtual Career Mode ("Chasing Legends").

const SCHEMA_VERSION: int = 1
const CAREERS_ROOT_DIR: String = "user://careers"
const CAREERS_INDEX_PATH: String = "user://careers/careers_index.json"
const CODE_ALPHABET: String = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

# League Tiers
const LEAGUE_AMATEUR: String = "amateur"
const LEAGUE_SEMI_PRO: String = "semi_pro"
const LEAGUE_PRO: String = "pro"
const LEAGUE_ORDER: Array[String] = [LEAGUE_AMATEUR, LEAGUE_SEMI_PRO, LEAGUE_PRO]

const LEAGUE_LABELS: Dictionary = {
	LEAGUE_AMATEUR: "Amateur Circuit",
	LEAGUE_SEMI_PRO: "Challenger Semi-Pro Tour",
	LEAGUE_PRO: "Premier Pro Tour",
}

const LEAGUE_SHORT_CODES: Dictionary = {
	LEAGUE_AMATEUR: "AM",
	LEAGUE_SEMI_PRO: "SP",
	LEAGUE_PRO: "PRO",
}

const LEAGUE_FIELD_SIZES: Dictionary = {
	LEAGUE_AMATEUR: 40,
	LEAGUE_SEMI_PRO: 60,
	LEAGUE_PRO: 72, # 80 in Majors
}

# Event Types & Points Multipliers
const EVENT_REGULAR: String = "regular"         # 1.0x base points (Winner = 500 pts)
const EVENT_SIGNATURE: String = "signature"     # 1.5x points (Winner = 750 pts)
const EVENT_MAJOR: String = "major"             # 2.0x points (Winner = 1000 pts)
const EVENT_PLAYOFF: String = "playoff"         # 2.5x/3.0x points
const EVENT_QSCHOOL: String = "q_school"        # Qualifier only (Top 10 earn card)

const EVENT_TYPE_MULTIPLIERS: Dictionary = {
	EVENT_REGULAR: 1.0,
	EVENT_SIGNATURE: 1.5,
	EVENT_MAJOR: 2.0,
	EVENT_PLAYOFF: 2.5,
	EVENT_QSCHOOL: 0.0,
}

# Season Length Presets: {league_id -> event_count}
const SEASON_LENGTH_PRESETS: Dictionary = {
	"short":    {LEAGUE_AMATEUR: 3, LEAGUE_SEMI_PRO: 5,  LEAGUE_PRO: 8},
	"standard": {LEAGUE_AMATEUR: 4, LEAGUE_SEMI_PRO: 8,  LEAGUE_PRO: 12},
	"extended": {LEAGUE_AMATEUR: 6, LEAGUE_SEMI_PRO: 12, LEAGUE_PRO: 18},
}

# Skill Baselines: expected 18-hole scoring mean relative to Par (72) for the MEDIAN golfer in each tier
const SKILL_BASELINES: Dictionary = {
	"high_handicap": {
		"label": "High Handicap (18–28 HCP)",
		"tier_median_to_par_18": {LEAGUE_AMATEUR: 24.0, LEAGUE_SEMI_PRO: 18.0, LEAGUE_PRO: 13.0},
		"ai_base_skill": {LEAGUE_AMATEUR: "high_handicap", LEAGUE_SEMI_PRO: "high_handicap", LEAGUE_PRO: "mid_handicap"},
	},
	"mid_handicap": {
		"label": "Mid Handicap (8–17 HCP)",
		"tier_median_to_par_18": {LEAGUE_AMATEUR: 15.0, LEAGUE_SEMI_PRO: 9.5, LEAGUE_PRO: 5.0},
		"ai_base_skill": {LEAGUE_AMATEUR: "high_handicap", LEAGUE_SEMI_PRO: "mid_handicap", LEAGUE_PRO: "scratch"},
	},
	"scratch": {
		"label": "Low / Scratch (0–7 HCP)",
		"tier_median_to_par_18": {LEAGUE_AMATEUR: 6.5, LEAGUE_SEMI_PRO: 2.5, LEAGUE_PRO: -1.0},
		"ai_base_skill": {LEAGUE_AMATEUR: "mid_handicap", LEAGUE_SEMI_PRO: "scratch", LEAGUE_PRO: "tour_pro"},
	},
	"tour_pro": {
		"label": "Real PGA Tour (+HCP)",
		"tier_median_to_par_18": {LEAGUE_AMATEUR: 2.0, LEAGUE_SEMI_PRO: -1.5, LEAGUE_PRO: -3.5},
		"ai_base_skill": {LEAGUE_AMATEUR: "scratch", LEAGUE_SEMI_PRO: "tour_pro", LEAGUE_PRO: "tour_pro"},
	},
}

# 6 Golfer Archetypes
const ARCHETYPE_BOMBER: String = "bomber"
const ARCHETYPE_SURGEON: String = "fairway_surgeon"
const ARCHETYPE_WEDGE_MAESTRO: String = "wedge_maestro"
const ARCHETYPE_CLUTCH_PUTTER: String = "clutch_putter"
const ARCHETYPE_STREAK_SCORER: String = "streak_scorer"
const ARCHETYPE_LEGEND_TITAN: String = "legend_titan"

const ARCHETYPE_LABELS: Dictionary = {
	ARCHETYPE_BOMBER: "Long-Drive Bomber",
	ARCHETYPE_SURGEON: "Fairway Surgeon",
	ARCHETYPE_WEDGE_MAESTRO: "Wedge Maestro",
	ARCHETYPE_CLUTCH_PUTTER: "Clutch Putter",
	ARCHETYPE_STREAK_SCORER: "Streak Scorer",
	ARCHETYPE_LEGEND_TITAN: "Legend Titan",
}

# AI Playing Partner Pace Modes
const PACE_FULL_BROADCAST: String = "full_broadcast"
const PACE_QUICK_TRACE: String = "quick_trace"
const PACE_SOLO: String = "solo_pace"

const PACE_LABELS: Dictionary = {
	PACE_FULL_BROADCAST: "Full Broadcast",
	PACE_QUICK_TRACE: "Quick Trace",
	PACE_SOLO: "Solo Pace",
}

# Course Blacklist (Hole CH5)
const FORBIDDEN_COURSE_SLUGS: Array[String] = [
	"airways", "dragonfly", "dragon_fly", "range", "chipping", "putting_practice"
]


static func get_league_index(league_id: String) -> int:
	return LEAGUE_ORDER.find(league_id)


static func get_league_label(league_id: String) -> String:
	return str(LEAGUE_LABELS.get(league_id, "Amateur Circuit"))


static func get_league_short_code(league_id: String) -> String:
	return str(LEAGUE_SHORT_CODES.get(league_id, "AM"))


static func get_next_league(league_id: String) -> String:
	var idx := get_league_index(league_id)
	if idx >= 0 and idx + 1 < LEAGUE_ORDER.size():
		return LEAGUE_ORDER[idx + 1]
	return LEAGUE_PRO


static func get_prev_league(league_id: String) -> String:
	var idx := get_league_index(league_id)
	if idx > 0:
		return LEAGUE_ORDER[idx - 1]
	return LEAGUE_AMATEUR


static func get_required_holes(hole_length: String) -> int:
	if hole_length == "Front 9" or hole_length == "Back 9":
		return 9
	return 18
