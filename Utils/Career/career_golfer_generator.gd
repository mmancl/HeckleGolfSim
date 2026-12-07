class_name _CareerGolferGenerator
extends RefCounted

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerRNG = preload("res://Utils/Career/career_rng.gd")

## Deterministically generates the 180 persistent fictional golfers (AI_001..AI_180),
## anchored by 24 handcrafted Star/Boss Rivals (8 per tier), plus deterministic
## aging/form curves and rookie replacements at retirement (Hole CH26).

const AVATAR_COUNT: int = 10

const FIRST_NAMES: Array[String] = [
	"Liam", "Noah", "Ethan", "Lucas", "Mason", "Logan", "Owen", "Caleb", "Wyatt", "Jack",
	"Leo", "Julian", "Henry", "Isaac", "Gavin", "Nolan", "Connor", "Dylan", "Carter", "Evan",
	"Mateo", "Santiago", "Hugo", "Lukas", "Henrik", "Soren", "Rory", "Callum", "Declan", "Finn",
	"Kenji", "Haruto", "Minjun", "Jisung", "Arjun", "Rohan", "Sebastien", "Camille", "Theo", "Victor",
	"Claire", "Maya", "Elena", "Nadia", "Sofia", "Hannah", "Chloe", "Audrey", "Tessa", "Brooke",
	"Aiden", "Eli", "Brooks", "Grant", "Cole", "Blake", "Chase", "Parker", "Reid", "Spencer",
	"Bryce", "Tanner", "Austin", "Garrett", "Wesley", "Miles", "Landon", "Xavier", "Bennett", "Graham",
	"Oliver", "Jasper", "Sebastian", "Oscar", "Tobias", "Anders", "Kasper", "Mikkel", "Emil", "Axel"
]

const LAST_NAMES: Array[String] = [
	"Vance", "Maddox", "Callahan", "Mercer", "Kensington", "Thorne", "Sato", "Lindqvist", "McAllister", "Harrington",
	"Whitaker", "Delgado", "Takahashi", "Solberg", "Donovan", "Prescott", "Sterling", "Kovacs", "Nieminen", "Bauer",
	"Fletcher", "Hawthorne", "Moreau", "Castellanos", "Sinclair", "Okafor", "Gallagher", "Montoya", "Chambers", "Ainsworth",
	"MacLeod", "Bramwell", "Caldwell", "Rutherford", "Halvorsen", "Alvarez", "Morita", "Keller", "Pendleton", "Cunningham",
	"Holbrook", "Vargas", "Houghton", "Kerrigan", "Beaumont", "Drummond", "Sorensen", "Navarro", "Pemberton", "Yoshida",
	"Byrne", "Strickland", "Langley", "Boudreaux", "Lindholm", "Garrison", "Whitman", "Kavanagh", "Toussaint", "Abernathy",
	"Raines", "Lowery", "Crenshaw", "Ellington", "Westbrook", "Hollis", "Ashford", "Moriarty", "Quintero", "Stanton",
	"Lockwood", "Grayson", "McBride", "Davenport", "Carlisle", "Hensley", "Corbett", "Bradford", "Fairchild", "Eastwood"
]

const COUNTRIES: Array[String] = [
	"USA", "USA", "USA", "ENG", "SCO", "IRL", "AUS", "CAN", "JPN", "KOR",
	"SWE", "NOR", "ESP", "GER", "FRA", "RSA", "NZL", "ARG", "ITA", "DEN"
]

const COLOR_PALETTE: Array[String] = [
	"#D94A38", "#2B8CBE", "#31A354", "#F2A900", "#756BB1",
	"#E6550D", "#1B9E77", "#66A61E", "#E7298A", "#386CB0"
]

const NAMED_RIVALS_SPEC: Array[Dictionary] = [
	# ── 8 Pro Boss Rivals (AI_001 .. AI_008) ──
	{
		"golfer_id": "AI_001", "name": "Marcus Vance", "nickname": "The Standard", "country": "USA",
		"age_season_1": 29, "handedness": 0, "avatar_idx": 1, "color_hex": "#D94A38",
		"initial_league": _CareerConstants.LEAGUE_PRO, "rival_tier": _CareerConstants.LEAGUE_PRO, "rival_rank_in_tier": 1,
		"archetype": _CareerConstants.ARCHETYPE_LEGEND_TITAN,
		"bio": "Nine-time Major champion renowned for Sunday red shirts and nerveless 20-foot par saves.",
		"overall": 97, "driving_power": 95, "driving_accuracy": 89, "approach_precision": 98,
		"short_game_touch": 96, "putting_clutch": 99, "wind_mastery": 95, "composure": 99, "consistency": 94,
		"pro_wins": 48, "majors": 9, "cuts_made": 142
	},
	{
		"golfer_id": "AI_002", "name": "Rory MacLeod", "nickname": "Highland Thunder", "country": "NIR",
		"age_season_1": 28, "handedness": 0, "avatar_idx": 2, "color_hex": "#2B8CBE",
		"initial_league": _CareerConstants.LEAGUE_PRO, "rival_tier": _CareerConstants.LEAGUE_PRO, "rival_rank_in_tier": 2,
		"archetype": _CareerConstants.ARCHETYPE_BOMBER,
		"bio": "Effortless 330-yard high draws that turn reachable Par 5s into eagle hunting grounds.",
		"overall": 94, "driving_power": 99, "driving_accuracy": 82, "approach_precision": 92,
		"short_game_touch": 88, "putting_clutch": 89, "wind_mastery": 91, "composure": 90, "consistency": 89,
		"pro_wins": 26, "majors": 4, "cuts_made": 118
	},
	{
		"golfer_id": "AI_003", "name": "Kenji Takahashi", "nickname": "The Surgeon", "country": "JPN",
		"age_season_1": 27, "handedness": 0, "avatar_idx": 3, "color_hex": "#31A354",
		"initial_league": _CareerConstants.LEAGUE_PRO, "rival_tier": _CareerConstants.LEAGUE_PRO, "rival_rank_in_tier": 3,
		"archetype": _CareerConstants.ARCHETYPE_SURGEON,
		"bio": "Leads the Tour in Strokes Gained Approach with laser-like iron trajectories in crosswinds.",
		"overall": 93, "driving_power": 84, "driving_accuracy": 97, "approach_precision": 98,
		"short_game_touch": 91, "putting_clutch": 87, "wind_mastery": 94, "composure": 92, "consistency": 96,
		"pro_wins": 19, "majors": 3, "cuts_made": 109
	},
	{
		"golfer_id": "AI_004", "name": "Mateo Castellanos", "nickname": "El Matador", "country": "ESP",
		"age_season_1": 26, "handedness": 0, "avatar_idx": 4, "color_hex": "#E6550D",
		"initial_league": _CareerConstants.LEAGUE_PRO, "rival_tier": _CareerConstants.LEAGUE_PRO, "rival_rank_in_tier": 4,
		"archetype": _CareerConstants.ARCHETYPE_STREAK_SCORER,
		"bio": "Fiery competitor famous for six-birdie back-nine blitzes when Majors are on the line.",
		"overall": 91, "driving_power": 93, "driving_accuracy": 83, "approach_precision": 90,
		"short_game_touch": 92, "putting_clutch": 91, "wind_mastery": 90, "composure": 88, "consistency": 85,
		"pro_wins": 15, "majors": 2, "cuts_made": 94
	},
	{
		"golfer_id": "AI_005", "name": "Henrik Lindqvist", "nickname": "Ice Water", "country": "SWE",
		"age_season_1": 31, "handedness": 0, "avatar_idx": 5, "color_hex": "#756BB1",
		"initial_league": _CareerConstants.LEAGUE_PRO, "rival_tier": _CareerConstants.LEAGUE_PRO, "rival_rank_in_tier": 5,
		"archetype": _CareerConstants.ARCHETYPE_CLUTCH_PUTTER,
		"bio": "Unflappable Scandinavian flatstick artist who rarely three-putts on championship Sunday.",
		"overall": 90, "driving_power": 86, "driving_accuracy": 90, "approach_precision": 88,
		"short_game_touch": 93, "putting_clutch": 98, "wind_mastery": 92, "composure": 95, "consistency": 91,
		"pro_wins": 14, "majors": 2, "cuts_made": 115
	},
	{
		"golfer_id": "AI_006", "name": "Callum Sinclair", "nickname": "Links Ghost", "country": "SCO",
		"age_season_1": 33, "handedness": 1, "avatar_idx": 6, "color_hex": "#1B9E77",
		"initial_league": _CareerConstants.LEAGUE_PRO, "rival_tier": _CareerConstants.LEAGUE_PRO, "rival_rank_in_tier": 6,
		"archetype": _CareerConstants.ARCHETYPE_WEDGE_MAESTRO,
		"bio": "Left-handed short-game wizard who turns pot bunkers and gnarly fescue into routine pars.",
		"overall": 89, "driving_power": 83, "driving_accuracy": 89, "approach_precision": 89,
		"short_game_touch": 98, "putting_clutch": 91, "wind_mastery": 97, "composure": 91, "consistency": 90,
		"pro_wins": 11, "majors": 1, "cuts_made": 103
	},
	{
		"golfer_id": "AI_007", "name": "Brooks Whitaker", "nickname": "Major Hunter", "country": "USA",
		"age_season_1": 30, "handedness": 0, "avatar_idx": 7, "color_hex": "#386CB0",
		"initial_league": _CareerConstants.LEAGUE_PRO, "rival_tier": _CareerConstants.LEAGUE_PRO, "rival_rank_in_tier": 7,
		"archetype": _CareerConstants.ARCHETYPE_BOMBER,
		"bio": "Built for thick US Open rough and punishing setups; thrives when pars are golden.",
		"overall": 88, "driving_power": 94, "driving_accuracy": 85, "approach_precision": 87,
		"short_game_touch": 86, "putting_clutch": 88, "wind_mastery": 89, "composure": 93, "consistency": 87,
		"pro_wins": 10, "majors": 2, "cuts_made": 88
	},
	{
		"golfer_id": "AI_008", "name": "Claire Kensington", "nickname": "Fairway Queen", "country": "ENG",
		"age_season_1": 25, "handedness": 0, "avatar_idx": 8, "color_hex": "#E7298A",
		"initial_league": _CareerConstants.LEAGUE_PRO, "rival_tier": _CareerConstants.LEAGUE_PRO, "rival_rank_in_tier": 8,
		"archetype": _CareerConstants.ARCHETYPE_SURGEON,
		"bio": "Rising superstar known for uncanny fairway accuracy and fearless flag-hunting wedges.",
		"overall": 87, "driving_power": 84, "driving_accuracy": 95, "approach_precision": 91,
		"short_game_touch": 90, "putting_clutch": 89, "wind_mastery": 88, "composure": 89, "consistency": 92,
		"pro_wins": 8, "majors": 1, "cuts_made": 74
	},
	# ── 8 Semi-Pro Rivals (AI_081 .. AI_088) ──
	{
		"golfer_id": "AI_081", "name": "Cole Maddox", "nickname": "Longball", "country": "USA",
		"age_season_1": 24, "handedness": 0, "avatar_idx": 9, "color_hex": "#F2A900",
		"initial_league": _CareerConstants.LEAGUE_SEMI_PRO, "rival_tier": _CareerConstants.LEAGUE_SEMI_PRO, "rival_rank_in_tier": 1,
		"archetype": _CareerConstants.ARCHETYPE_BOMBER,
		"bio": "Ex-long-drive finalist terrorizing Challenger courses with 325-yard carries.",
		"overall": 82, "driving_power": 96, "driving_accuracy": 71, "approach_precision": 79,
		"short_game_touch": 77, "putting_clutch": 80, "wind_mastery": 76, "composure": 78, "consistency": 75,
		"pro_wins": 0, "majors": 0, "cuts_made": 34
	},
	{
		"golfer_id": "AI_082", "name": "Jisung Park", "nickname": "Metronome", "country": "KOR",
		"age_season_1": 23, "handedness": 0, "avatar_idx": 10, "color_hex": "#2B8CBE",
		"initial_league": _CareerConstants.LEAGUE_SEMI_PRO, "rival_tier": _CareerConstants.LEAGUE_SEMI_PRO, "rival_rank_in_tier": 2,
		"archetype": _CareerConstants.ARCHETYPE_SURGEON,
		"bio": "Relentless fairway-and-green machine knocking on the Pro Tour's front door.",
		"overall": 81, "driving_power": 78, "driving_accuracy": 91, "approach_precision": 86,
		"short_game_touch": 82, "putting_clutch": 80, "wind_mastery": 83, "composure": 84, "consistency": 89,
		"pro_wins": 0, "majors": 0, "cuts_made": 41
	},
	{
		"golfer_id": "AI_083", "name": "Declan Gallagher", "nickname": "The Grinder", "country": "IRL",
		"age_season_1": 34, "handedness": 0, "avatar_idx": 1, "color_hex": "#31A354",
		"initial_league": _CareerConstants.LEAGUE_SEMI_PRO, "rival_tier": _CareerConstants.LEAGUE_SEMI_PRO, "rival_rank_in_tier": 3,
		"archetype": _CareerConstants.ARCHETYPE_CLUTCH_PUTTER,
		"bio": "Former Pro Tour cardholder fighting his way back through sheer short-game grit.",
		"overall": 80, "driving_power": 77, "driving_accuracy": 82, "approach_precision": 79,
		"short_game_touch": 87, "putting_clutch": 90, "wind_mastery": 88, "composure": 86, "consistency": 83,
		"pro_wins": 1, "majors": 0, "cuts_made": 62
	},
	{
		"golfer_id": "AI_084", "name": "Sofia Delgado", "nickname": "Pin Seeker", "country": "ARG",
		"age_season_1": 24, "handedness": 0, "avatar_idx": 2, "color_hex": "#E7298A",
		"initial_league": _CareerConstants.LEAGUE_SEMI_PRO, "rival_tier": _CareerConstants.LEAGUE_SEMI_PRO, "rival_rank_in_tier": 4,
		"archetype": _CareerConstants.ARCHETYPE_WEDGE_MAESTRO,
		"bio": "Deadly inside 120 yards with high-spin lob wedges that bite on concrete greens.",
		"overall": 80, "driving_power": 79, "driving_accuracy": 81, "approach_precision": 84,
		"short_game_touch": 91, "putting_clutch": 82, "wind_mastery": 79, "composure": 81, "consistency": 82,
		"pro_wins": 0, "majors": 0, "cuts_made": 29
	},
	{
		"golfer_id": "AI_085", "name": "Tanner Holbrook", "nickname": "Wildfire", "country": "USA",
		"age_season_1": 25, "handedness": 1, "avatar_idx": 3, "color_hex": "#E6550D",
		"initial_league": _CareerConstants.LEAGUE_SEMI_PRO, "rival_tier": _CareerConstants.LEAGUE_SEMI_PRO, "rival_rank_in_tier": 5,
		"archetype": _CareerConstants.ARCHETYPE_STREAK_SCORER,
		"bio": "Can shoot 61 or 77 on any given Friday; electrifies leaderboards with fearless lines.",
		"overall": 79, "driving_power": 88, "driving_accuracy": 72, "approach_precision": 81,
		"short_game_touch": 79, "putting_clutch": 84, "wind_mastery": 75, "composure": 73, "consistency": 70,
		"pro_wins": 0, "majors": 0, "cuts_made": 26
	},
	{
		"golfer_id": "AI_086", "name": "Soren Halvorsen", "nickname": "Fjord Hawk", "country": "NOR",
		"age_season_1": 26, "handedness": 0, "avatar_idx": 4, "color_hex": "#386CB0",
		"initial_league": _CareerConstants.LEAGUE_SEMI_PRO, "rival_tier": _CareerConstants.LEAGUE_SEMI_PRO, "rival_rank_in_tier": 6,
		"archetype": _CareerConstants.ARCHETYPE_SURGEON,
		"bio": "Cool-headed ball-striker who dominates windy coastal Challenger stops.",
		"overall": 78, "driving_power": 81, "driving_accuracy": 85, "approach_precision": 82,
		"short_game_touch": 78, "putting_clutch": 78, "wind_mastery": 89, "composure": 82, "consistency": 84,
		"pro_wins": 0, "majors": 0, "cuts_made": 31
	},
	{
		"golfer_id": "AI_087", "name": "Arjun Mehta", "nickname": "Velvet Hands", "country": "ENG",
		"age_season_1": 28, "handedness": 0, "avatar_idx": 5, "color_hex": "#66A61E",
		"initial_league": _CareerConstants.LEAGUE_SEMI_PRO, "rival_tier": _CareerConstants.LEAGUE_SEMI_PRO, "rival_rank_in_tier": 7,
		"archetype": _CareerConstants.ARCHETYPE_CLUTCH_PUTTER,
		"bio": "Rolls the rock with hypnotic tempo and rarely leaves a lag putt outside three feet.",
		"overall": 78, "driving_power": 75, "driving_accuracy": 80, "approach_precision": 78,
		"short_game_touch": 85, "putting_clutch": 89, "wind_mastery": 78, "composure": 83, "consistency": 82,
		"pro_wins": 0, "majors": 0, "cuts_made": 36
	},
	{
		"golfer_id": "AI_088", "name": "Maya Beaumont", "nickname": "Steady Blade", "country": "CAN",
		"age_season_1": 22, "handedness": 0, "avatar_idx": 6, "color_hex": "#756BB1",
		"initial_league": _CareerConstants.LEAGUE_SEMI_PRO, "rival_tier": _CareerConstants.LEAGUE_SEMI_PRO, "rival_rank_in_tier": 8,
		"archetype": _CareerConstants.ARCHETYPE_WEDGE_MAESTRO,
		"bio": "Fearless rookie graduate turning short par-4s into guaranteed birdie looks.",
		"overall": 77, "driving_power": 79, "driving_accuracy": 80, "approach_precision": 80,
		"short_game_touch": 86, "putting_clutch": 80, "wind_mastery": 77, "composure": 79, "consistency": 81,
		"pro_wins": 0, "majors": 0, "cuts_made": 18
	},
	# ── 8 Amateur Rivals (AI_141 .. AI_148) ──
	{
		"golfer_id": "AI_141", "name": "Julian Mercer", "nickname": "Campus Ace", "country": "USA",
		"age_season_1": 20, "handedness": 0, "avatar_idx": 7, "color_hex": "#D94A38",
		"initial_league": _CareerConstants.LEAGUE_AMATEUR, "rival_tier": _CareerConstants.LEAGUE_AMATEUR, "rival_rank_in_tier": 1,
		"archetype": _CareerConstants.ARCHETYPE_STREAK_SCORER,
		"bio": "Two-time All-American prodigy treating the Amateur Circuit as a launchpad to the Pros.",
		"overall": 72, "driving_power": 82, "driving_accuracy": 71, "approach_precision": 74,
		"short_game_touch": 73, "putting_clutch": 76, "wind_mastery": 68, "composure": 72, "consistency": 71,
		"pro_wins": 0, "majors": 0, "cuts_made": 0
	},
	{
		"golfer_id": "AI_142", "name": "Ethan Prescott", "nickname": "Country Club", "country": "USA",
		"age_season_1": 36, "handedness": 0, "avatar_idx": 8, "color_hex": "#2B8CBE",
		"initial_league": _CareerConstants.LEAGUE_AMATEUR, "rival_tier": _CareerConstants.LEAGUE_AMATEUR, "rival_rank_in_tier": 2,
		"archetype": _CareerConstants.ARCHETYPE_SURGEON,
		"bio": "Decorated mid-amateur stalwart who knows every trick to win 18-hole shootouts.",
		"overall": 71, "driving_power": 69, "driving_accuracy": 81, "approach_precision": 75,
		"short_game_touch": 76, "putting_clutch": 74, "wind_mastery": 74, "composure": 78, "consistency": 79,
		"pro_wins": 0, "majors": 0, "cuts_made": 0
	},
	{
		"golfer_id": "AI_143", "name": "Finn McAllister", "nickname": "Wee Ripper", "country": "SCO",
		"age_season_1": 19, "handedness": 0, "avatar_idx": 9, "color_hex": "#31A354",
		"initial_league": _CareerConstants.LEAGUE_AMATEUR, "rival_tier": _CareerConstants.LEAGUE_AMATEUR, "rival_rank_in_tier": 3,
		"archetype": _CareerConstants.ARCHETYPE_BOMBER,
		"bio": "Teenage links bomber swinging out of his shoes on every Par 4.",
		"overall": 70, "driving_power": 86, "driving_accuracy": 62, "approach_precision": 69,
		"short_game_touch": 68, "putting_clutch": 71, "wind_mastery": 79, "composure": 67, "consistency": 66,
		"pro_wins": 0, "majors": 0, "cuts_made": 0
	},
	{
		"golfer_id": "AI_144", "name": "Hannah Sterling", "nickname": "Short-Game Spark", "country": "AUS",
		"age_season_1": 21, "handedness": 0, "avatar_idx": 10, "color_hex": "#F2A900",
		"initial_league": _CareerConstants.LEAGUE_AMATEUR, "rival_tier": _CareerConstants.LEAGUE_AMATEUR, "rival_rank_in_tier": 4,
		"archetype": _CareerConstants.ARCHETYPE_WEDGE_MAESTRO,
		"bio": "Crafty Queensland amateur who gets up-and-down from trash cans.",
		"overall": 69, "driving_power": 68, "driving_accuracy": 74, "approach_precision": 71,
		"short_game_touch": 80, "putting_clutch": 75, "wind_mastery": 72, "composure": 73, "consistency": 74,
		"pro_wins": 0, "majors": 0, "cuts_made": 0
	},
	{
		"golfer_id": "AI_145", "name": "Owen Hawthorne", "nickname": "Deadeye", "country": "CAN",
		"age_season_1": 22, "handedness": 1, "avatar_idx": 1, "color_hex": "#1B9E77",
		"initial_league": _CareerConstants.LEAGUE_AMATEUR, "rival_tier": _CareerConstants.LEAGUE_AMATEUR, "rival_rank_in_tier": 5,
		"archetype": _CareerConstants.ARCHETYPE_CLUTCH_PUTTER,
		"bio": "Southpaw amateur known for draining 12-footers under heavy gallery pressure.",
		"overall": 69, "driving_power": 71, "driving_accuracy": 70, "approach_precision": 69,
		"short_game_touch": 73, "putting_clutch": 82, "wind_mastery": 68, "composure": 75, "consistency": 72,
		"pro_wins": 0, "majors": 0, "cuts_made": 0
	},
	{
		"golfer_id": "AI_146", "name": "Nadia Kovacs", "nickname": "Ironclad", "country": "GER",
		"age_season_1": 21, "handedness": 0, "avatar_idx": 2, "color_hex": "#756BB1",
		"initial_league": _CareerConstants.LEAGUE_AMATEUR, "rival_tier": _CareerConstants.LEAGUE_AMATEUR, "rival_rank_in_tier": 6,
		"archetype": _CareerConstants.ARCHETYPE_SURGEON,
		"bio": "Methodical European Amateur finalist with disciplined course management.",
		"overall": 68, "driving_power": 67, "driving_accuracy": 78, "approach_precision": 74,
		"short_game_touch": 71, "putting_clutch": 69, "wind_mastery": 71, "composure": 73, "consistency": 76,
		"pro_wins": 0, "majors": 0, "cuts_made": 0
	},
	{
		"golfer_id": "AI_147", "name": "Wyatt Crenshaw", "nickname": "Maverick", "country": "USA",
		"age_season_1": 24, "handedness": 0, "avatar_idx": 3, "color_hex": "#E6550D",
		"initial_league": _CareerConstants.LEAGUE_AMATEUR, "rival_tier": _CareerConstants.LEAGUE_AMATEUR, "rival_rank_in_tier": 7,
		"archetype": _CareerConstants.ARCHETYPE_STREAK_SCORER,
		"bio": "Fearless Texas amateur who fires at every tucked pin regardless of water.",
		"overall": 67, "driving_power": 76, "driving_accuracy": 64, "approach_precision": 70,
		"short_game_touch": 68, "putting_clutch": 72, "wind_mastery": 67, "composure": 66, "consistency": 63,
		"pro_wins": 0, "majors": 0, "cuts_made": 0
	},
	{
		"golfer_id": "AI_148", "name": "Haruto Morita", "nickname": "Quiet Storm", "country": "JPN",
		"age_season_1": 20, "handedness": 0, "avatar_idx": 4, "color_hex": "#386CB0",
		"initial_league": _CareerConstants.LEAGUE_AMATEUR, "rival_tier": _CareerConstants.LEAGUE_AMATEUR, "rival_rank_in_tier": 8,
		"archetype": _CareerConstants.ARCHETYPE_WEDGE_MAESTRO,
		"bio": "Precision Japanese collegiate star with silky tempo and zero wasted motion.",
		"overall": 67, "driving_power": 66, "driving_accuracy": 75, "approach_precision": 72,
		"short_game_touch": 77, "putting_clutch": 71, "wind_mastery": 70, "composure": 72, "consistency": 74,
		"pro_wins": 0, "majors": 0, "cuts_made": 0
	},
]

const PROCEDURAL_ARCHETYPES: Array[String] = [
	_CareerConstants.ARCHETYPE_BOMBER,
	_CareerConstants.ARCHETYPE_SURGEON,
	_CareerConstants.ARCHETYPE_WEDGE_MAESTRO,
	_CareerConstants.ARCHETYPE_CLUTCH_PUTTER,
	_CareerConstants.ARCHETYPE_STREAK_SCORER,
]


static func get_avatar_path(idx: int) -> String:
	var clamped_idx := ((absi(idx) - 1) % AVATAR_COUNT) + 1
	return "res://assets/images/avatars/avatar_%d.svg" % clamped_idx


static func get_named_rival_ids_for_tier(league_id: String) -> Array[String]:
	var ids: Array[String] = []
	for spec in NAMED_RIVALS_SPEC:
		if str(spec.get("rival_tier", "")) == league_id:
			ids.append(str(spec.get("golfer_id", "")))
	return ids


static func generate_base_roster(universe_seed_str: String) -> Array[Dictionary]:
	var roster: Array[Dictionary] = []
	var rival_by_id: Dictionary = {}
	var used_names: Dictionary = {}

	for spec in NAMED_RIVALS_SPEC:
		var gid: String = str(spec["golfer_id"])
		used_names[str(spec["name"]).to_lower()] = true
		rival_by_id[gid] = _build_named_rival_dict(spec)

	# Build unique shuffled procedural name pool
	var name_rng = _CareerRNG.from_context(universe_seed_str, ["roster_names"])
	var all_combos: Array[String] = []
	for fn in FIRST_NAMES:
		for ln in LAST_NAMES:
			var full := "%s %s" % [fn, ln]
			if not used_names.has(full.to_lower()):
				all_combos.append(full)
	var shuffled_names: Array = name_rng.shuffled(all_combos)
	var name_cursor: int = 0

	for i in range(1, 181):
		var gid := "AI_%03d" % i
		if rival_by_id.has(gid):
			roster.append(rival_by_id[gid])
			continue

		var tier: String = _CareerConstants.LEAGUE_PRO
		var tier_rank_frac: float = 0.0
		if i <= 80:
			tier = _CareerConstants.LEAGUE_PRO
			tier_rank_frac = float(i - 9) / 71.0
		elif i <= 140:
			tier = _CareerConstants.LEAGUE_SEMI_PRO
			tier_rank_frac = float(i - 89) / 51.0
		else:
			tier = _CareerConstants.LEAGUE_AMATEUR
			tier_rank_frac = float(i - 149) / 31.0

		var g_rng = _CareerRNG.from_context(universe_seed_str, ["roster_golfer", gid])
		var golfer_name: String = str(shuffled_names[name_cursor % shuffled_names.size()])
		name_cursor += 1
		used_names[golfer_name.to_lower()] = true

		roster.append(_build_procedural_golfer(gid, tier, clampf(tier_rank_frac, 0.0, 1.0), golfer_name, g_rng, i))

	return roster


static func _build_named_rival_dict(spec: Dictionary) -> Dictionary:
	return {
		"golfer_id": str(spec["golfer_id"]),
		"name": str(spec["name"]),
		"nickname": str(spec["nickname"]),
		"country": str(spec["country"]),
		"age_season_1": int(spec["age_season_1"]),
		"handedness": int(spec["handedness"]),
		"avatar": get_avatar_path(int(spec["avatar_idx"])),
		"color_hex": str(spec["color_hex"]),
		"initial_league": str(spec["initial_league"]),
		"is_named_rival": true,
		"rival_tier": str(spec["rival_tier"]),
		"rival_rank_in_tier": int(spec["rival_rank_in_tier"]),
		"archetype": str(spec["archetype"]),
		"bio": str(spec["bio"]),
		"ratings": {
			"overall": int(spec["overall"]),
			"driving_power": int(spec["driving_power"]),
			"driving_accuracy": int(spec["driving_accuracy"]),
			"approach_precision": int(spec["approach_precision"]),
			"short_game_touch": int(spec["short_game_touch"]),
			"putting_clutch": int(spec["putting_clutch"]),
			"wind_mastery": int(spec["wind_mastery"]),
			"composure": int(spec["composure"]),
			"consistency": int(spec["consistency"]),
		},
		"historical_prior": {
			"pro_wins": int(spec["pro_wins"]),
			"majors": int(spec["majors"]),
			"cuts_made": int(spec["cuts_made"]),
		},
		"is_rookie": false,
	}


static func _build_procedural_golfer(
	gid: String,
	tier: String,
	tier_rank_frac: float,
	golfer_name: String,
	rng: RefCounted,
	slot_idx: int
) -> Dictionary:
	var arch: String = str(PROCEDURAL_ARCHETYPES[rng.next_int_range(0, PROCEDURAL_ARCHETYPES.size() - 1)])
	var base_ovr: int = 70
	var age: int = 24
	var prior_wins: int = 0
	var prior_cuts: int = 0

	match tier:
		_CareerConstants.LEAGUE_PRO:
			base_ovr = int(round(lerpf(86.0, 74.0, tier_rank_frac)))
			age = rng.next_int_range(22, 39)
			prior_wins = rng.next_int_range(0, 5) if base_ovr >= 81 else rng.next_int_range(0, 1)
			prior_cuts = rng.next_int_range(12, 85)
		_CareerConstants.LEAGUE_SEMI_PRO:
			base_ovr = int(round(lerpf(76.0, 66.0, tier_rank_frac)))
			age = rng.next_int_range(21, 37)
			prior_wins = 0
			prior_cuts = rng.next_int_range(4, 30)
		_:
			base_ovr = int(round(lerpf(66.0, 56.0, tier_rank_frac)))
			age = rng.next_int_range(18, 35)
			prior_wins = 0
			prior_cuts = 0

	var ratings := _generate_archetype_ratings(base_ovr, arch, rng)
	var country: String = str(COUNTRIES[rng.next_int_range(0, COUNTRIES.size() - 1)])
	var handedness: int = 1 if rng.next_float() < 0.08 else 0
	var avatar: String = get_avatar_path((slot_idx % AVATAR_COUNT) + 1)
	var color_hex: String = str(COLOR_PALETTE[slot_idx % COLOR_PALETTE.size()])
	var arch_label: String = str(_CareerConstants.ARCHETYPE_LABELS.get(arch, "Tour Contender"))

	return {
		"golfer_id": gid,
		"name": golfer_name,
		"nickname": "",
		"country": country,
		"age_season_1": age,
		"handedness": handedness,
		"avatar": avatar,
		"color_hex": color_hex,
		"initial_league": tier,
		"is_named_rival": false,
		"rival_tier": "",
		"rival_rank_in_tier": 0,
		"archetype": arch,
		"bio": "%s from %s known as a %s on the %s." % [
			golfer_name, country, arch_label.to_lower(), _CareerConstants.get_league_label(tier)
		],
		"ratings": ratings,
		"historical_prior": {
			"pro_wins": prior_wins,
			"majors": 0,
			"cuts_made": prior_cuts,
		},
		"is_rookie": false,
	}


static func _generate_archetype_ratings(base_ovr: int, archetype: String, rng: RefCounted) -> Dictionary:
	var jitter := func() -> int: return rng.next_int_range(-4, 4)
	var r := {
		"overall": clampi(base_ovr, 45, 99),
		"driving_power": clampi(base_ovr + jitter.call(), 45, 99),
		"driving_accuracy": clampi(base_ovr + jitter.call(), 45, 99),
		"approach_precision": clampi(base_ovr + jitter.call(), 45, 99),
		"short_game_touch": clampi(base_ovr + jitter.call(), 45, 99),
		"putting_clutch": clampi(base_ovr + jitter.call(), 45, 99),
		"wind_mastery": clampi(base_ovr + jitter.call(), 45, 99),
		"composure": clampi(base_ovr + jitter.call(), 45, 99),
		"consistency": clampi(base_ovr + jitter.call(), 45, 99),
	}
	match archetype:
		_CareerConstants.ARCHETYPE_BOMBER:
			r["driving_power"] = clampi(base_ovr + 10 + rng.next_int_range(0, 4), 50, 99)
			r["driving_accuracy"] = clampi(base_ovr - 7 + rng.next_int_range(-3, 2), 45, 95)
		_CareerConstants.ARCHETYPE_SURGEON:
			r["driving_accuracy"] = clampi(base_ovr + 9 + rng.next_int_range(0, 4), 50, 99)
			r["approach_precision"] = clampi(base_ovr + 6 + rng.next_int_range(0, 3), 50, 99)
			r["driving_power"] = clampi(base_ovr - 4, 45, 95)
		_CareerConstants.ARCHETYPE_WEDGE_MAESTRO:
			r["short_game_touch"] = clampi(base_ovr + 10 + rng.next_int_range(0, 4), 50, 99)
			r["approach_precision"] = clampi(base_ovr + 4, 50, 99)
		_CareerConstants.ARCHETYPE_CLUTCH_PUTTER:
			r["putting_clutch"] = clampi(base_ovr + 10 + rng.next_int_range(0, 4), 50, 99)
			r["composure"] = clampi(base_ovr + 6, 50, 99)
		_CareerConstants.ARCHETYPE_STREAK_SCORER:
			r["putting_clutch"] = clampi(base_ovr + 5, 50, 99)
			r["consistency"] = clampi(base_ovr - 8, 42, 95)
	return r


## Computes effective golfer state for a given season (aging curve + season form + rookie replacement, Hole CH26).
static func compute_effective_golfer_for_season(
	base_golfer: Dictionary,
	universe_seed_str: String,
	season_num: int,
	roster_delta: Dictionary = {}
) -> Dictionary:
	var eff := base_golfer.duplicate(true)
	var gid: String = str(eff.get("golfer_id", ""))
	var delta: Dictionary = roster_delta.get(gid, {}) if roster_delta.has(gid) else {}

	var age_s1: int = int(eff.get("age_season_1", 26))
	var age: int = age_s1 + maxi(0, season_num - 1)
	var retired: bool = bool(delta.get("retired", false)) or (age >= 45)

	if retired:
		var rookie_id := "AI_R_S%d_%s" % [season_num, gid.replace("AI_", "")]
		var r_rng = _CareerRNG.from_context(universe_seed_str, ["rookie_replace", season_num, gid])
		var fn: String = str(FIRST_NAMES[r_rng.next_int_range(0, FIRST_NAMES.size() - 1)])
		var ln: String = str(LAST_NAMES[r_rng.next_int_range(0, LAST_NAMES.size() - 1)])
		var rookie_name := "%s %s" % [fn, ln]
		var rookie := _build_procedural_golfer(
			rookie_id,
			_CareerConstants.LEAGUE_AMATEUR,
			r_rng.next_float() * 0.5,
			rookie_name,
			r_rng,
			season_num * 100 + int(gid.replace("AI_", "").to_int())
		)
		rookie["age_season_1"] = r_rng.next_int_range(19, 22) - (season_num - 1)
		rookie["current_age"] = rookie["age_season_1"] + (season_num - 1)
		rookie["current_league"] = str(delta.get("rookie_league", _CareerConstants.LEAGUE_AMATEUR))
		rookie["retired"] = false
		rookie["is_rookie"] = true
		rookie["replaced_golfer_id"] = gid
		rookie["age_mod_18"] = _compute_age_modifier(int(rookie["current_age"]))
		var rf_rng = _CareerRNG.from_context(universe_seed_str, ["season_form", season_num, rookie_id])
		rookie["season_form_18"] = rf_rng.next_gaussian(0.0, 0.55, 2.2)
		return rookie

	var age_mod: float = _compute_age_modifier(age)
	var form_rng = _CareerRNG.from_context(universe_seed_str, ["season_form", season_num, gid])
	var form_mod: float = form_rng.next_gaussian(0.0, 0.55, 2.2)

	eff["current_age"] = age
	eff["retired"] = false
	eff["age_mod_18"] = age_mod
	eff["season_form_18"] = form_mod
	eff["current_league"] = str(delta.get("current_league", eff.get("initial_league", _CareerConstants.LEAGUE_AMATEUR)))
	if delta.has("wins"):
		eff["career_wins_delta"] = int(delta.get("wins", 0))
	if delta.has("majors"):
		eff["career_majors_delta"] = int(delta.get("majors", 0))
	if delta.has("owgr_points"):
		eff["owgr_points"] = float(delta.get("owgr_points", 0.0))
	return eff


static func _compute_age_modifier(age: int) -> float:
	if age <= 23:
		return maxf(0.0, 0.4 - 0.1 * float(age - 18))
	if age <= 33:
		return 0.0
	if age <= 39:
		return 0.12 * float(age - 33)
	return 0.72 + 0.25 * float(age - 39)
