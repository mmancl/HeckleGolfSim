class_name ComputerPlayerAI
extends RefCounted

## AI shot generator and helper utilities for local Computer opponents in Course Play.

const SKILL_HIGH_HANDICAP := "high_handicap"
const SKILL_MID_HANDICAP := "mid_handicap"
const SKILL_SCRATCH := "scratch"
const SKILL_TOUR_PRO := "tour_pro"

const DEFAULT_SKILL_LEVEL := SKILL_MID_HANDICAP

const SKILL_ORDER: Array[String] = [
	SKILL_HIGH_HANDICAP,
	SKILL_MID_HANDICAP,
	SKILL_SCRATCH,
	SKILL_TOUR_PRO,
]

const SKILL_LABELS: Dictionary = {
	SKILL_HIGH_HANDICAP: "Beginner",
	SKILL_MID_HANDICAP: "Mid Handicap",
	SKILL_SCRATCH: "Scratch",
	SKILL_TOUR_PRO: "Tour Pro",
}

## Tuning profiles per difficulty level.
## - power_scale: multiplier on baseline max club distance
## - speed_sigma_pct: std-dev of ball speed error (fraction of target speed)
## - hla_sigma_deg: std-dev of horizontal launch angle error (degrees)
## - spin_axis_sigma_deg: std-dev of spin axis / curve error (degrees)
## - vla_sigma_deg: std-dev of vertical launch angle error (degrees)
## - putt_speed_sigma_pct: std-dev of putting speed error (fraction)
## - putt_hla_sigma_deg: std-dev of putting aim error (degrees)
## - mishit_chance: probability of a noticeable thin/fat/push/pull mishit on full swings
## - wind_comp_factor: how accurately the AI adjusts aim/power for wind (0..1)
const SKILL_PROFILES: Dictionary = {
	SKILL_HIGH_HANDICAP: {
		"power_scale": 0.84,
		"speed_sigma_pct": 0.085,
		"hla_sigma_deg": 4.2,
		"spin_axis_sigma_deg": 10.5,
		"vla_sigma_deg": 2.4,
		"putt_speed_sigma_pct": 0.14,
		"putt_hla_sigma_deg": 2.6,
		"mishit_chance": 0.16,
		"wind_comp_factor": 0.20,
	},
	SKILL_MID_HANDICAP: {
		"power_scale": 0.96,
		"speed_sigma_pct": 0.050,
		"hla_sigma_deg": 2.4,
		"spin_axis_sigma_deg": 6.0,
		"vla_sigma_deg": 1.4,
		"putt_speed_sigma_pct": 0.085,
		"putt_hla_sigma_deg": 1.4,
		"mishit_chance": 0.06,
		"wind_comp_factor": 0.50,
	},
	SKILL_SCRATCH: {
		"power_scale": 1.04,
		"speed_sigma_pct": 0.028,
		"hla_sigma_deg": 1.3,
		"spin_axis_sigma_deg": 3.2,
		"vla_sigma_deg": 0.8,
		"putt_speed_sigma_pct": 0.045,
		"putt_hla_sigma_deg": 0.75,
		"mishit_chance": 0.015,
		"wind_comp_factor": 0.75,
	},
	SKILL_TOUR_PRO: {
		"power_scale": 1.12,
		"speed_sigma_pct": 0.016,
		"hla_sigma_deg": 0.75,
		"spin_axis_sigma_deg": 1.8,
		"vla_sigma_deg": 0.5,
		"putt_speed_sigma_pct": 0.025,
		"putt_hla_sigma_deg": 0.40,
		"mishit_chance": 0.0,
		"wind_comp_factor": 0.90,
	},
}

## Baseline full-swing club launch specs (calibrated to OpenFairway ball physics).
## Fields: max_carry_yds, ball_speed_mph, vla_deg, backspin_rpm, rollout_ratio
const CLUB_SPECS: Dictionary = {
	"Dr": {"max_carry_yds": 245.0, "ball_speed_mph": 152.0, "vla_deg": 11.5, "backspin_rpm": 2400.0, "rollout_ratio": 1.09},
	"3w": {"max_carry_yds": 220.0, "ball_speed_mph": 144.0, "vla_deg": 12.2, "backspin_rpm": 3200.0, "rollout_ratio": 1.07},
	"5w": {"max_carry_yds": 205.0, "ball_speed_mph": 137.0, "vla_deg": 13.5, "backspin_rpm": 3900.0, "rollout_ratio": 1.06},
	"2H": {"max_carry_yds": 200.0, "ball_speed_mph": 134.0, "vla_deg": 13.8, "backspin_rpm": 4100.0, "rollout_ratio": 1.06},
	"3H": {"max_carry_yds": 190.0, "ball_speed_mph": 130.0, "vla_deg": 14.5, "backspin_rpm": 4400.0, "rollout_ratio": 1.05},
	"4H": {"max_carry_yds": 180.0, "ball_speed_mph": 126.0, "vla_deg": 15.2, "backspin_rpm": 4800.0, "rollout_ratio": 1.05},
	"3i": {"max_carry_yds": 190.0, "ball_speed_mph": 131.0, "vla_deg": 13.2, "backspin_rpm": 4300.0, "rollout_ratio": 1.06},
	"4i": {"max_carry_yds": 180.0, "ball_speed_mph": 126.0, "vla_deg": 14.2, "backspin_rpm": 4800.0, "rollout_ratio": 1.05},
	"5i": {"max_carry_yds": 170.0, "ball_speed_mph": 122.0, "vla_deg": 15.4, "backspin_rpm": 5300.0, "rollout_ratio": 1.04},
	"6i": {"max_carry_yds": 160.0, "ball_speed_mph": 117.0, "vla_deg": 16.8, "backspin_rpm": 6000.0, "rollout_ratio": 1.03},
	"7i": {"max_carry_yds": 148.0, "ball_speed_mph": 112.0, "vla_deg": 18.2, "backspin_rpm": 6700.0, "rollout_ratio": 1.02},
	"8i": {"max_carry_yds": 135.0, "ball_speed_mph": 106.0, "vla_deg": 20.0, "backspin_rpm": 7400.0, "rollout_ratio": 1.01},
	"9i": {"max_carry_yds": 122.0, "ball_speed_mph": 100.0, "vla_deg": 22.0, "backspin_rpm": 8100.0, "rollout_ratio": 1.00},
	"Pw": {"max_carry_yds": 108.0, "ball_speed_mph": 93.0,  "vla_deg": 24.5, "backspin_rpm": 8600.0, "rollout_ratio": 0.99},
	"Gw": {"max_carry_yds": 94.0,  "ball_speed_mph": 86.0,  "vla_deg": 27.0, "backspin_rpm": 9000.0, "rollout_ratio": 0.98},
	"Sw": {"max_carry_yds": 80.0,  "ball_speed_mph": 78.0,  "vla_deg": 30.0, "backspin_rpm": 9300.0, "rollout_ratio": 0.97},
	"Lw": {"max_carry_yds": 65.0,  "ball_speed_mph": 70.0,  "vla_deg": 33.0, "backspin_rpm": 9600.0, "rollout_ratio": 0.96},
}

const YARDS_PER_METER := 1.0936133
const MPH_PER_MPS := 2.2369363
const GRAVITY_MPS2 := 9.81


static func is_computer_player(player: Variant) -> bool:
	if typeof(player) != TYPE_DICTIONARY:
		return false
	return bool((player as Dictionary).get("is_computer", false))


static func normalize_skill_level(skill_level: String) -> String:
	var raw := skill_level.strip_edges().to_lower()
	match raw:
		"high_handicap", "beginner":
			return SKILL_HIGH_HANDICAP
		"scratch", "low_handicap":
			return SKILL_SCRATCH
		"tour_pro", "pro":
			return SKILL_TOUR_PRO
		_:
			return SKILL_MID_HANDICAP


static func get_skill_label(skill_level: String) -> String:
	var norm := normalize_skill_level(skill_level)
	return str(SKILL_LABELS.get(norm, "Mid Handicap"))


static func get_skill_profile(skill_level: String) -> Dictionary:
	var norm := normalize_skill_level(skill_level)
	return SKILL_PROFILES.get(norm, SKILL_PROFILES[SKILL_MID_HANDICAP])


static func get_next_computer_name(existing_players: Array) -> String:
	var taken: Dictionary = {}
	for p in existing_players:
		if typeof(p) == TYPE_DICTIONARY:
			taken[str(p.get("name", "")).strip_edges().to_lower()] = true
		elif typeof(p) == TYPE_STRING:
			taken[str(p).strip_edges().to_lower()] = true
	if not taken.has("computer"):
		return "Computer"
	var idx := 2
	while taken.has("computer %d" % idx):
		idx += 1
	return "Computer %d" % idx


## Generates a launch-monitor-compatible shot dictionary for a Computer player.
## context keys (all optional with safe defaults):
##   - ball_pos: Vector3
##   - target_pos: Vector3 (aim target or pin)
##   - pin_pos: Vector3 (hole cup position)
##   - club: String (e.g. "Dr", "7i", "Pw", "Pt")
##   - lie_type: String ("teebox", "fairway", "rough", "bunker", "green", "fringe")
##   - is_putt: bool
##   - skill_level: String
##   - effective_green_speed: float (default 5.0 -> Stimp 10 shifted baseline)
##   - is_rain: bool (default false)
##   - shot_reduction: float (0.0..0.5 rough/sand penalty)
##   - rng: RandomNumberGenerator (optional deterministic RNG for testing)
static func generate_shot_data(context: Dictionary) -> Dictionary:
	var rng: RandomNumberGenerator = context.get("rng", null)
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()

	var skill_level := normalize_skill_level(str(context.get("skill_level", DEFAULT_SKILL_LEVEL)))
	var profile := get_skill_profile(skill_level)

	var ball_pos: Vector3 = context.get("ball_pos", Vector3.ZERO)
	var pin_pos: Vector3 = context.get("pin_pos", Vector3.ZERO)
	var target_pos: Vector3 = context.get("target_pos", pin_pos)
	if target_pos.is_zero_approx():
		target_pos = pin_pos

	var club: String = str(context.get("club", "Dr"))
	var lie_type: String = str(context.get("lie_type", "fairway")).to_lower()
	var is_putt: bool = bool(context.get("is_putt", false)) or club.to_lower() in ["pt", "putter"] or lie_type == "green"
	var is_rain: bool = bool(context.get("is_rain", false))

	var flat_dist_m: float = Vector2(ball_pos.x, ball_pos.z).distance_to(Vector2(target_pos.x, target_pos.z))
	var pin_dist_m: float = Vector2(ball_pos.x, ball_pos.z).distance_to(Vector2(pin_pos.x, pin_pos.z))
	var elev_diff_m: float = target_pos.y - ball_pos.y

	if is_putt:
		var putt_dist_m := pin_dist_m if not pin_pos.is_zero_approx() else flat_dist_m
		var putt_elev_m := (pin_pos.y - ball_pos.y) if not pin_pos.is_zero_approx() else elev_diff_m
		var eff_green_speed: float = maxf(2.0, float(context.get("effective_green_speed", 5.0)))
		return _generate_putt_shot(putt_dist_m, putt_elev_m, eff_green_speed, is_rain, profile, rng)

	var target_dist_yds: float = maxf(3.0, flat_dist_m * YARDS_PER_METER)
	var shot_reduction: float = clampf(float(context.get("shot_reduction", 0.0)), 0.0, 0.55)

	if target_dist_yds < 42.0 and lie_type != "teebox":
		return _generate_chip_or_pitch_shot(target_dist_yds, elev_diff_m, lie_type, shot_reduction, club, profile, rng)

	return _generate_full_shot(target_dist_yds, elev_diff_m, lie_type, shot_reduction, club, profile, rng)


static func _generate_putt_shot(
	dist_m: float,
	elev_diff_m: float,
	effective_green_speed: float,
	is_rain: bool,
	profile: Dictionary,
	rng: RandomNumberGenerator
) -> Dictionary:
	# Match ball.gd green rolling friction: u_kr_base (0.056) * (10.0 / effective_green_speed)
	var speed_mult := 10.0 / maxf(2.0, effective_green_speed)
	var u_kr := 0.056 * speed_mult
	if is_rain:
		u_kr *= 2.5

	# Aim slightly past the cup (0.35m) so putts have pace to drop in rather than dying short
	var effective_dist_m := maxf(0.3, dist_m + 0.35)
	var slope_term := clampf(elev_diff_m / maxf(dist_m, 0.4), -u_kr * 0.72, 0.25)
	var decel := GRAVITY_MPS2 * maxf(0.018, u_kr + slope_term)
	var ideal_speed_mps := sqrt(2.0 * decel * effective_dist_m)
	var ideal_speed_mph := ideal_speed_mps * MPH_PER_MPS

	var speed_sigma: float = float(profile.get("putt_speed_sigma_pct", 0.08))
	var hla_sigma: float = float(profile.get("putt_hla_sigma_deg", 1.4))

	# Short tap-ins (< 1.5m) are tightened slightly so the computer doesn't miss 2-footers wildly
	var short_putt_scale := clampf(dist_m / 2.0, 0.35, 1.0)
	var speed_err := clampf(rng.randfn(0.0, speed_sigma * short_putt_scale), -0.28, 0.30)
	var ball_speed_mph := clampf(ideal_speed_mph * (1.0 + speed_err), 1.4, 24.0)
	var hla_deg := clampf(rng.randfn(0.0, hla_sigma * short_putt_scale), -7.0, 7.0)
	var vla_deg := clampf(rng.randfn(1.5, 0.4), 0.5, 3.0)

	return {
		"BallSpeed": ball_speed_mph,
		"Speed": ball_speed_mph,
		"VLA": vla_deg,
		"HLA": hla_deg,
		"TotalSpin": 180.0,
		"BackSpin": 180.0,
		"SideSpin": 0.0,
		"SpinAxis": 0.0,
		"Club": "Pt",
		"IsComputerShot": true,
	}


static func _generate_chip_or_pitch_shot(
	dist_yds: float,
	elev_diff_m: float,
	lie_type: String,
	shot_reduction: float,
	club: String,
	profile: Dictionary,
	rng: RandomNumberGenerator
) -> Dictionary:
	var elev_yds := elev_diff_m * YARDS_PER_METER
	var playing_yds := maxf(3.0, dist_yds + elev_yds * 1.1)

	# Chips/pitches carry roughly 65-78% of playing distance and roll out the rest
	var carry_fraction := 0.78 if lie_type == "bunker" else (0.72 if dist_yds >= 18.0 else 0.65)
	var desired_carry_yds := maxf(2.5, playing_yds * carry_fraction)

	# Compensate partially for rough/bunker reduction so computer gets out cleanly
	if shot_reduction > 0.0:
		desired_carry_yds /= maxf(0.55, 1.0 - shot_reduction * 0.75)

	# Calibrated pitch speed curve: ~20 yds carry ≈ 42 mph, ~40 yds carry ≈ 58 mph
	var ideal_speed_mph := clampf(sqrt(desired_carry_yds) * 9.3, 18.0, 72.0)
	var base_vla := 32.0 if lie_type == "bunker" else (28.0 if dist_yds >= 18.0 else 24.0)
	var base_spin := 5800.0 if dist_yds >= 20.0 else 3800.0

	var speed_sigma: float = float(profile.get("speed_sigma_pct", 0.05)) * 1.15
	var hla_sigma: float = float(profile.get("hla_sigma_deg", 2.4)) * 0.85
	var vla_sigma: float = float(profile.get("vla_sigma_deg", 1.4))

	var ball_speed_mph := clampf(ideal_speed_mph * (1.0 + clampf(rng.randfn(0.0, speed_sigma), -0.25, 0.25)), 14.0, 82.0)
	var vla_deg := clampf(base_vla + rng.randfn(0.0, vla_sigma), 16.0, 44.0)
	var hla_deg := clampf(rng.randfn(0.0, hla_sigma), -10.0, 10.0)
	var spin_axis := clampf(rng.randfn(0.0, float(profile.get("spin_axis_sigma_deg", 6.0)) * 0.5), -15.0, 15.0)
	var total_spin := clampf(base_spin * (ball_speed_mph / maxf(ideal_speed_mph, 1.0)), 2000.0, 9500.0)
	var back_spin := total_spin * cos(deg_to_rad(spin_axis))
	var side_spin := total_spin * sin(deg_to_rad(spin_axis))

	var resolved_club := club if not club.is_empty() and club.to_lower() != "pt" else "Sw"
	return {
		"BallSpeed": ball_speed_mph,
		"Speed": ball_speed_mph,
		"VLA": vla_deg,
		"HLA": hla_deg,
		"TotalSpin": total_spin,
		"BackSpin": back_spin,
		"SideSpin": side_spin,
		"SpinAxis": spin_axis,
		"Club": resolved_club,
		"IsComputerShot": true,
	}


static func _generate_full_shot(
	dist_yds: float,
	elev_diff_m: float,
	lie_type: String,
	shot_reduction: float,
	club: String,
	profile: Dictionary,
	rng: RandomNumberGenerator
) -> Dictionary:
	var spec: Dictionary = CLUB_SPECS.get(club, CLUB_SPECS["7i"])
	var power_scale: float = float(profile.get("power_scale", 0.96))

	var max_club_carry_yds: float = float(spec["max_carry_yds"]) * power_scale
	var rollout_ratio: float = float(spec["rollout_ratio"])

	var elev_yds := elev_diff_m * YARDS_PER_METER
	var playing_total_yds := maxf(25.0, dist_yds + elev_yds)
	var desired_carry_yds := playing_total_yds / rollout_ratio

	# Compensate slightly for rough/bunker lie penalty
	if shot_reduction > 0.0 and lie_type != "teebox":
		desired_carry_yds /= maxf(0.65, 1.0 - shot_reduction * 0.65)

	# Cap to club's full swing capacity (don't hit a 7-iron 250 yards)
	var target_carry_yds := minf(desired_carry_yds, max_club_carry_yds * 1.02)
	var power_ratio := clampf(target_carry_yds / maxf(max_club_carry_yds, 1.0), 0.45, 1.04)

	# Ball speed scales roughly with sqrt(carry_ratio) * power_scale^0.55
	var full_speed_mph: float = float(spec["ball_speed_mph"]) * pow(power_scale, 0.55)
	var ideal_speed_mph: float = full_speed_mph * pow(power_ratio, 0.58)

	var speed_sigma: float = float(profile.get("speed_sigma_pct", 0.05))
	var hla_sigma: float = float(profile.get("hla_sigma_deg", 2.4))
	var spin_axis_sigma: float = float(profile.get("spin_axis_sigma_deg", 6.0))
	var vla_sigma: float = float(profile.get("vla_sigma_deg", 1.4))
	var mishit_chance: float = float(profile.get("mishit_chance", 0.06))

	var speed_err := clampf(rng.randfn(0.0, speed_sigma), -0.22, 0.18)
	var hla_deg := clampf(rng.randfn(0.0, hla_sigma), -14.0, 14.0)
	var spin_axis := clampf(rng.randfn(0.0, spin_axis_sigma), -26.0, 26.0)
	var vla_deg: float = float(spec["vla_deg"]) + clampf(rng.randfn(0.0, vla_sigma), -5.0, 5.0)

	# Occasional realistic mishit for higher handicaps
	if mishit_chance > 0.0 and rng.randf() < mishit_chance:
		speed_err -= rng.randf_range(0.08, 0.18)
		hla_deg += rng.randf_range(-5.0, 5.0)
		spin_axis += rng.randf_range(-10.0, 10.0)

	var ball_speed_mph := clampf(ideal_speed_mph * (1.0 + speed_err), 35.0, 185.0)
	vla_deg = clampf(vla_deg, 7.5, 42.0)

	var total_spin: float = float(spec["backspin_rpm"]) * clampf(ball_speed_mph / maxf(full_speed_mph, 1.0), 0.65, 1.2)
	total_spin = clampf(total_spin + rng.randfn(0.0, 250.0), 1500.0, 11500.0)
	var back_spin := total_spin * cos(deg_to_rad(spin_axis))
	var side_spin := total_spin * sin(deg_to_rad(spin_axis))

	return {
		"BallSpeed": ball_speed_mph,
		"Speed": ball_speed_mph,
		"VLA": vla_deg,
		"HLA": hla_deg,
		"TotalSpin": total_spin,
		"BackSpin": back_spin,
		"SideSpin": side_spin,
		"SpinAxis": spin_axis,
		"Club": club if not club.is_empty() else "7i",
		"IsComputerShot": true,
	}


## Selects optimal club from bag for an AI Career partner given target yardage, lie, elevation, and power rating.
static func select_career_partner_club(
	target_dist_yds: float,
	elev_diff_m: float,
	lie_type: String,
	shot_reduction: float,
	golfer_profile: Dictionary
) -> String:
	var ratings: Dictionary = golfer_profile.get("ratings", {})
	var power_rating := float(ratings.get("driving_power", 75))
	var power_scale := lerpf(0.88, 1.16, clampf(power_rating / 100.0, 0.0, 1.0))

	if lie_type == "green":
		return "Pt"
	if target_dist_yds < 26.0:
		return "Sw" if lie_type == "bunker" else "Lw"
	if target_dist_yds < 55.0:
		return "Sw"

	var elev_yds := elev_diff_m * YARDS_PER_METER
	var effective_yds := maxf(40.0, target_dist_yds + elev_yds)
	if shot_reduction > 0.0 and lie_type != "teebox":
		effective_yds /= maxf(0.65, 1.0 - shot_reduction * 0.65)

	if lie_type == "teebox" and effective_yds >= 230.0:
		var arch := str(golfer_profile.get("archetype", ""))
		if arch == "fairway_surgeon" and effective_yds < 265.0:
			return "3w"
		return "Dr"

	var ordered_clubs: Array[String] = [
		"Lw", "Sw", "Gw", "Pw", "9i", "8i", "7i", "6i", "5i", "4i", "3i", "5w", "3w", "Dr"
	]
	for c in ordered_clubs:
		var spec: Dictionary = CLUB_SPECS.get(c, CLUB_SPECS["7i"])
		var total_cap := float(spec["max_carry_yds"]) * power_scale * float(spec["rollout_ratio"])
		if total_cap >= effective_yds:
			return c
	return "Dr"


## Generates launch-monitor shot dict modulated by the Career golfer's 6 archetype ratings & pressure state.
static func generate_career_partner_shot(
	context: Dictionary,
	golfer_profile: Dictionary,
	is_closing_pressure: bool = false
) -> Dictionary:
	var ratings: Dictionary = golfer_profile.get("ratings", {})
	var skill_level := normalize_skill_level(str(context.get("skill_level", DEFAULT_SKILL_LEVEL)))
	var base_profile: Dictionary = get_skill_profile(skill_level).duplicate(true)

	var p_rating := float(ratings.get("driving_power", 75)) / 100.0
	var d_acc := float(ratings.get("driving_accuracy", 75)) / 100.0
	var app := float(ratings.get("approach_precision", 75)) / 100.0
	var sg := float(ratings.get("short_game_touch", 75)) / 100.0
	var putt := float(ratings.get("putting_clutch", 75)) / 100.0
	var comp := float(ratings.get("composure", 75)) / 100.0

	var ball_pos: Vector3 = context.get("ball_pos", Vector3.ZERO)
	var pin_pos: Vector3 = context.get("pin_pos", Vector3.ZERO)
	var target_pos: Vector3 = context.get("target_pos", pin_pos)
	if target_pos.is_zero_approx():
		target_pos = pin_pos
	var dist_yds := Vector2(target_pos.x - ball_pos.x, target_pos.z - ball_pos.z).length() * YARDS_PER_METER
	var is_putt := bool(context.get("is_putt", false)) or str(context.get("club", "")).to_lower() == "pt"
	var club := str(context.get("club", ""))

	var power_scale := float(base_profile["power_scale"]) * lerpf(0.88, 1.16, clampf(p_rating, 0.0, 1.0))
	base_profile["power_scale"] = power_scale

	if is_putt:
		var putt_mult := lerpf(1.30, 0.52, clampf(putt, 0.0, 1.0))
		base_profile["putt_speed_sigma_pct"] = float(base_profile["putt_speed_sigma_pct"]) * putt_mult
		base_profile["putt_hla_sigma_deg"] = float(base_profile["putt_hla_sigma_deg"]) * putt_mult
	elif dist_yds < 115.0:
		var sg_mult := lerpf(1.32, 0.55, clampf(sg, 0.0, 1.0))
		base_profile["speed_sigma_pct"] = float(base_profile["speed_sigma_pct"]) * sg_mult
		base_profile["hla_sigma_deg"] = float(base_profile["hla_sigma_deg"]) * sg_mult
	elif club.to_lower() in ["dr", "3w", "5w"] or str(context.get("lie_type", "")) == "teebox":
		var da_mult := lerpf(1.35, 0.62, clampf(d_acc, 0.0, 1.0))
		base_profile["hla_sigma_deg"] = float(base_profile["hla_sigma_deg"]) * da_mult
		base_profile["spin_axis_sigma_deg"] = float(base_profile["spin_axis_sigma_deg"]) * da_mult
	else:
		var app_mult := lerpf(1.30, 0.58, clampf(app, 0.0, 1.0))
		base_profile["speed_sigma_pct"] = float(base_profile["speed_sigma_pct"]) * app_mult
		base_profile["hla_sigma_deg"] = float(base_profile["hla_sigma_deg"]) * app_mult

	if is_closing_pressure:
		var press_mult := lerpf(1.35, 0.85, clampf(comp, 0.0, 1.0))
		base_profile["speed_sigma_pct"] = float(base_profile["speed_sigma_pct"]) * press_mult
		base_profile["hla_sigma_deg"] = float(base_profile["hla_sigma_deg"]) * press_mult
		base_profile["putt_speed_sigma_pct"] = float(base_profile["putt_speed_sigma_pct"]) * press_mult
		base_profile["putt_hla_sigma_deg"] = float(base_profile["putt_hla_sigma_deg"]) * press_mult

	var rng: RandomNumberGenerator = context.get("rng", null)
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()

	var lie_type := str(context.get("lie_type", "fairway"))
	var eff_green := float(context.get("effective_green_speed", 5.0))
	var is_rain := bool(context.get("is_rain", false))
	var shot_red := float(context.get("shot_reduction", 0.0))
	var elev_diff_m := target_pos.y - ball_pos.y
	var dist_m := Vector2(target_pos.x - ball_pos.x, target_pos.z - ball_pos.z).length()

	if is_putt:
		return _generate_putt_shot(dist_m, elev_diff_m, eff_green, is_rain, base_profile, rng)
	if dist_yds < 42.0 and lie_type != "teebox":
		return _generate_chip_or_pitch_shot(dist_yds, elev_diff_m, lie_type, shot_red, club, base_profile, rng)
	var resolved_club := club if not club.is_empty() else select_career_partner_club(dist_yds, elev_diff_m, lie_type, shot_red, golfer_profile)
	return _generate_full_shot(dist_yds, elev_diff_m, lie_type, shot_red, resolved_club, base_profile, rng)
