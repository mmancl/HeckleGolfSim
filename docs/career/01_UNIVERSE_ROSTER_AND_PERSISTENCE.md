# Work Package 01 — Deterministic Universe, 180-Golfer Roster, Atomic Store & `CareerManager` Skeleton

> **Prerequisite:** Read [`00_OVERVIEW.md`](00_OVERVIEW.md) and [`AGENTS.md`](../../AGENTS.md) first.
> **Phase:** **Phase 0** (Starts immediately; unblocks `WP-02`, `WP-03`, and `WP-04`).
> **Owns:**
> - `Utils/Career/career_constants.gd`
> - `Utils/Career/career_rng.gd`
> - `Utils/Career/career_golfer_generator.gd`
> - `Utils/Career/career_store.gd`
> - `Utils/Career/career_manager.gd` *(Autoload `CareerManager`)*
> - `project.godot` *(adds `CareerManager="*res://Utils/Career/career_manager.gd"` under `[autoload]` ONLY — do not bump version yet)*
> - `tests/test_career_universe_and_store.gd`
> **Must NOT Edit:** Any file outside the list above.

---

## 1. Scope & Goals

1. Define all shared Career enums, tier constants, points tables, skill baselines, and archetype constants in `CareerConstants`.
2. Build `CareerRNG` — a **100% stateless, cross-platform deterministic 64-bit SplitMix64 PRNG** keyed by `(universe_seed: int, domain: String, ...)` so Windows, macOS, Linux, Android, and iOS always produce bit-identical rosters, schedules, weather, and hole scores regardless of call order (**Holes CH1, CH2**).
3. Build `CareerGolferGenerator` — deterministically generates the **180 persistent fictional golfers** (`AI_001`..`AI_180`) across Amateur (`40`), Semi-Pro (`60`), and Pro Tour (`80`), anchored by **24 handcrafted Star/Boss Rivals (8 per tier)** including the dominant World #1 Legend, plus deterministic rookie replacements when veterans retire at age 45 (**Hole CH26**).
4. Build `CareerStore` — manages multiple careers per user (`user://careers/careers_index.json`), per-career metadata (`career_meta.json`), per-member career state (`member_<safe_key>.json`), and crash-safe write-temp-then-rename mid-round checkpoints (`active_round_<safe_key>.json`) completely isolated from `user://match_history/`'s 50-file eviction (**Hole CH3**).
5. Publish `CareerManager` Autoload with **complete public method signatures and signals** delegating cleanly to Phase 1/2 sub-services so `WP-02`..`WP-06` can develop and unit-test in parallel without touching `career_manager.gd`.

---

## 2. `CareerConstants` (`Utils/Career/career_constants.gd`)

```gdscript
class_name CareerConstants
extends RefCounted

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

const LEAGUE_FIELD_SIZES: Dictionary = {
	LEAGUE_AMATEUR: 40,
	LEAGUE_SEMI_PRO: 60,
	LEAGUE_PRO: 72, # 80 in Majors
}

# Event Types & Points Multipliers
const EVENT_REGULAR: String = "regular"         # 1.0x base points (Winner = 500 pts)
const EVENT_SIGNATURE: String = "signature"     # 1.5x points (Winner = 750 pts)
const EVENT_MAJOR: String = "major"             # 2.0x points (Winner = 1000 pts)
const EVENT_PLAYOFF: String = "playoff"         # 2.5x points (Winner = 1250 pts)
const EVENT_QSCHOOL: String = "q_school"        # Qualifier only (Top 10 earn card)

# Season Length Presets: {league_id -> event_count}
const SEASON_LENGTH_PRESETS: Dictionary = {
	"short":    {LEAGUE_AMATEUR: 3, LEAGUE_SEMI_PRO: 5,  LEAGUE_PRO: 8},
	"standard": {LEAGUE_AMATEUR: 4, LEAGUE_SEMI_PRO: 8,  LEAGUE_PRO: 12},
	"extended": {LEAGUE_AMATEUR: 6, LEAGUE_SEMI_PRO: 12, LEAGUE_PRO: 18},
}

# Skill Baselines: expected 18-hole scoring mean relative to Par (72) for the MEDIAN golfer in each tier
# Leader scores naturally emerge ~5 to 8 strokes better than the median over a tournament.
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

# AI Playing Partner Pace Modes
const PACE_FULL_BROADCAST: String = "full_broadcast"
const PACE_QUICK_TRACE: String = "quick_trace"
const PACE_SOLO: String = "solo_pace"

# Course Blacklist (Hole CH5)
const FORBIDDEN_COURSE_SLUGS: Array[String] = [
	"airways", "dragonfly", "dragon_fly", "range", "chipping", "putting_practice"
]
```

---

## 3. Stateless Cross-Platform Deterministic PRNG (`Utils/Career/career_rng.gd`)

To prevent **Holes CH1 & CH2**, `CareerRNG` **never** uses stateful global RNGs and **never** serializes 64-bit seeds as JSON numbers:

```gdscript
class_name CareerRNG
extends RefCounted

var _state: int = 0

## Creates a deterministic CareerRNG from a decimal seed string and an arbitrary list of context tokens.
## Example: CareerRNG.from_context(meta["universe_seed_str"], ["hole_sim", 1, "S01_PRO_E03", 2, "AI_001", 14])
static func from_context(universe_seed_str: String, tokens: Array) -> CareerRNG:
	var rng := CareerRNG.new()
	var base_seed: int = parse_seed_str(universe_seed_str)
	var payload: String = "%d|%s" % [base_seed, "|".join(tokens.map(func(t): return str(t)))]
	var sha_bytes: PackedByteArray = payload.sha256_buffer()
	# Decode first 8 bytes little-endian into 64-bit signed int
	var s: int = 0
	for i in range(8):
		s |= (int(sha_bytes[i]) & 0xFF) << (i * 8)
	rng._state = s if s != 0 else 0x9E3779B97F4A7C15
	return rng

static func generate_new_seed_str() -> String:
	var r := RandomNumberGenerator.new()
	r.randomize()
	var hi: int = int(r.randi()) & 0x7FFFFFFF # keep positive 63-bit for clean string formatting
	var lo: int = int(r.randi()) & 0xFFFFFFFF
	var combined: int = (hi << 32) | lo
	if combined == 0:
		combined = 12345678901234567
	return str(combined)

static func parse_seed_str(seed_str: String) -> int:
	var clean := seed_str.strip_edges()
	if clean.is_valid_int():
		return int(clean)
	var b := clean.sha256_buffer()
	return b.decode_s64(0)

## SplitMix64 step — pure 64-bit integer arithmetic (identical on x64 and ARM64 in Godot 4)
func next_u64() -> int:
	_state += -7046029254386353131 # 0x9E3779B97F4A7C15 as signed 64-bit
	var z: int = _state
	z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * -4658895280553007687 # 0xBF58476D1CE4E5B9
	z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685 # 0x94D049BB133111EB
	z = z ^ ((z >> 31) & 0x1FFFFFFFF)
	return z & 0x7FFFFFFFFFFFFFFF # non-negative 63-bit

## Uniform float in [0.0, 1.0)
func next_float() -> float:
	return float(next_u64() & 0x1FFFFFFFFFFFFF) / float(9007199254740992.0) # 2^53

## Inclusive integer range [min_val, max_val]
func next_int_range(min_val: int, max_val: int) -> int:
	if max_val <= min_val:
		return min_val
	var span: int = (max_val - min_val) + 1
	return min_val + int(next_u64() % span)

## Deterministic Box-Muller Gaussian N(mean, stddev) clamped to [mean - clamp_sigmas*sd, mean + clamp_sigmas*sd]
func next_gaussian(mean: float = 0.0, stddev: float = 1.0, clamp_sigmas: float = 3.5) -> float:
	var u1: float = maxf(1e-7, next_float())
	var u2: float = next_float()
	var z0: float = sqrt(-2.0 * log(u1)) * cos(TAU * u2)
	z0 = clampf(z0, -clamp_sigmas, clamp_sigmas)
	return mean + z0 * stddev

## Deterministic Fisher-Yates shuffle returning a new Array
func shuffled(items: Array) -> Array:
	var copy := items.duplicate()
	for i in range(copy.size() - 1, 0, -1):
		var j := next_int_range(0, i)
		var tmp = copy[i]
		copy[i] = copy[j]
		copy[j] = tmp
	return copy
```

---

## 4. Persistent 180-Golfer Roster Generator (`Utils/Career/career_golfer_generator.gd`)

### 4.1 Roster Composition
- Total base roster = **180 fictional golfers** (`AI_001`..`AI_180`):
  - `AI_001`..`AI_080`: Initial **Pro Tour** (`80` golfers; `AI_001`..`AI_008` are the **8 Pro Boss Rivals**, with `AI_001` being the World #1 GOAT Icon—e.g. *"Eldrick 'The Standard' Vance"*, career benchmark holder with 48+ prior wins & 9 Majors already on the books to chase!).
  - `AI_081`..`AI_140`: Initial **Semi-Pro League** (`60` golfers; `AI_081`..`AI_088` are the **8 Semi-Pro Named Rivals**).
  - `AI_141`..`AI_180`: Initial **Amateur Circuit** (`40` golfers; `AI_141`..`AI_148` are the **8 Amateur Named Rivals**).

### 4.2 Golfer Schema (Generated Deterministically + Mutable Career Delta Overlay)
Base golfer attributes are derived from `universe_seed_str` (zero disk bloat), while career progression deltas (current league, career wins, majors, OWGR points, retired flag) are stored in a compact `ai_roster_state` dictionary inside the member's career file:

```json
{
  "golfer_id": "AI_001",
  "name": "Marcus Vance",
  "nickname": "The Standard",
  "country": "USA",
  "age_season_1": 29,
  "handedness": 0,
  "avatar": "res://assets/images/avatars/golfer_1.png",
  "color_hex": "#D94A38",
  "initial_league": "pro",
  "is_named_rival": true,
  "rival_tier": "pro",
  "rival_rank_in_tier": 1,
  "archetype": "legend_titan",
  "bio": "Nine-time Major champion renowned for Sunday red shirts and nerveless 20-foot par saves.",
  "ratings": {
    "overall": 97,
    "driving_power": 95,
    "driving_accuracy": 89,
    "approach_precision": 98,
    "short_game_touch": 96,
    "putting_clutch": 99,
    "wind_mastery": 95,
    "composure": 99,
    "consistency": 94
  },
  "historical_prior": {
    "pro_wins": 48,
    "majors": 9,
    "cuts_made": 142
  }
}
```

### 4.3 Season Form & Aging Curve (Hole CH26)
Provide `CareerGolferGenerator.compute_effective_golfer_for_season(base_golfer: Dictionary, universe_seed_str: String, season_num: int, roster_delta: Dictionary) -> Dictionary`:
1. `age = base_golfer.age_season_1 + (season_num - 1)`.
2. **Age Modifier (strokes/18h):**
   - `18..23`: `+0.4` improving `-0.1/yr` toward prime.
   - `24..33`: `0.0` (prime window).
   - `34..39`: `+0.12 * (age - 33)`.
   - `40..44`: `+0.72 + 0.25 * (age - 39)`.
   - `>= 45`: Marked `retired = true` at season rollover and replaced in Amateur Circuit by deterministic rookie `AI_R_S<season>_<slot>`.
3. **Season Form Modifier:** `CareerRNG.from_context(seed, ["season_form", season_num, golfer_id]).next_gaussian(0.0, 0.55, 2.2)` strokes/18h (simulates breakout seasons vs slumps).

---

## 5. Atomic Multi-Career Storage (`Utils/Career/career_store.gd`)

### 5.1 On-Disk Directory Layout
```text
user://careers/
├── careers_index.json                      # Ordered list of career summaries on this device
└── <career_id>/
    ├── career_meta.json                    # Immutable universe_seed_str, rules, S1 course snapshot, members list
    ├── member_<safe_member_key>.json       # Full progression, seasons archive, trophies, rivals, caddie stats
    ├── active_round_<safe_member_key>.json # Crash-safe mid-round checkpoint (deleted when round finishes)
    └── sync_dirty.json                     # Pending Firestore upload marker when offline / budget-paused
```
Where `<safe_member_key>` replaces `:` with `_` (e.g., `local_c4f19e82` or `cloud_abc123xyz`).

### 5.2 Atomic Write Helper (Mandatory — Hole CH3)
Every write in `CareerStore` **must** use `write_json_atomic(path: String, data: Dictionary) -> bool`:
1. Serialize with `JSON.stringify(data, "\t", false)`.
2. Write to `path + ".tmp"` and call `f.flush()` + `f.close()`.
3. Rename `path + ".tmp"` → `path` using `DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp_path), ProjectSettings.globalize_path(path))` (removing existing target first on Windows if needed, while keeping `.bak` fallback if interrupted).
4. On `load_json_safe(path)`, if `path` is missing or corrupt, automatically recover from `path + ".bak"` or `path + ".tmp"`.

### 5.3 `career_meta.json` Schema
```json
{
  "schema_version": 1,
  "career_id": "C_7K9P2M_1764530000",
  "career_name": "Road to the Grand Slam",
  "universe_seed_str": "6194028491038472915",
  "is_cloud_shared": true,
  "join_code": "7K9P2M",
  "host_member_key": "cloud:uid_of_host",
  "created_at": 1764530000,
  "rules": {
    "skill_baseline": "mid_handicap",
    "baseline_offset_strokes": 0.0,
    "season_length_preset": "standard",
    "regular_rounds": 2,
    "major_rounds": 4,
    "amateur_rounds": 1,
    "hole_length": "Full 18",
    "prefer_downloaded_courses": true,
    "allow_mulligans": false,
    "force_gimmes": false,
    "gimme_distance_ft": 4.0,
    "default_partner_pace": "full_broadcast"
  },
  "season_1_courses": {
    "amateur": [ /* Array of CourseSlot dicts populated by WP-02 */ ],
    "semi_pro": [ /* ... */ ],
    "pro": [ /* ... */ ]
  },
  "members": [
    {
      "member_key": "cloud:uid_of_host",
      "profile_id": "c4f19e82-7b1a-4c3e-9a21-8f30d2a1b904",
      "player_name": "Mike",
      "avatar": "res://assets/images/avatars/golfer_1.png",
      "preferred_tee": "Blue",
      "joined_at": 1764530000
    }
  ]
}
```

### 5.4 `active_round_<safe_member_key>.json` Checkpoint Schema
```json
{
  "schema_version": 1,
  "career_id": "C_7K9P2M_1764530000",
  "member_key": "cloud:uid_of_host",
  "season_num": 1,
  "league_id": "semi_pro",
  "event_slot_id": "S01_SP_E03",
  "round_num": 2,
  "is_playoff": false,
  "playoff_hole_seq": 0,
  "shot_in_flight_unsettled": false,
  "pre_shot_ball_pos": [0.0, 0.0, 0.0],
  "partner_info": {
    "is_ghost_human": false,
    "golfer_id": "AI_082",
    "name": "Cole Maddox",
    "archetype": "bomber"
  },
  "partner_pace_mode": "full_broadcast",
  "saved_user_settings_backup": {},
  "multiplayer_match_snapshot": { /* exact output of MultiplayerManager.build_match_snapshot_dict() */ },
  "updated_at": 1764533912
}
```

---

## 6. `CareerManager` Autoload Public Contract (`Utils/Career/career_manager.gd`)

Register in `project.godot`:
`CareerManager="*res://Utils/Career/career_manager.gd"`

All Phase 1 and Phase 2 packages rely on these **exact** signals and methods on `/root/CareerManager`:

```gdscript
extends Node

signal career_list_changed()
signal active_career_changed(career_id: String, member_key: String)
signal career_state_updated(career_id: String, member_key: String)
signal venue_prep_progress(course_title: String, message: String, pct: float)
signal venue_prep_finished(course_title: String, success: bool, error_msg: String)
signal shared_career_synced(career_id: String, success: bool)
signal broadcast_event_emitted(event_dict: Dictionary) # consumed by Broadcast HUD in WP-06

var active_career_id: String = ""
var active_member_key: String = ""
var is_career_match_running: bool = false
var pending_hub_return_context: Dictionary = {} # Hole CH19: used when returning from TrainingArena

# Vault & Lifecycle
func list_careers_for_local_user() -> Array[Dictionary]
func create_career(config: Dictionary) -> Dictionary
func delete_career(career_id: String) -> bool
func select_active_career(career_id: String, member_key: String = "") -> bool
func add_local_member_to_career(career_id: String, player_name: String) -> Dictionary
func join_shared_career_by_code(join_code: String, local_player_name: String) -> Dictionary

# State Queries
func get_active_career_meta() -> Dictionary
func get_active_member_state() -> Dictionary
func get_active_round_checkpoint() -> Dictionary
func has_resumable_round(career_id: String = "", member_key: String = "") -> bool
func is_career_round_active() -> bool
func get_universe_golfer(career_id: String, golfer_id: String, season_num: int = 1) -> Dictionary
func get_all_universe_golfers(career_id: String, season_num: int = 1) -> Array[Dictionary]

# Match Entry / Resume / Checkpoint / Exit (bridged to WP-02, WP-03, WP-06)
func start_next_tournament_round() -> Dictionary
func resume_active_tournament_round() -> Dictionary
func save_mid_round_checkpoint(shot_in_flight: bool = false) -> void
func complete_active_tournament_round(final_scores: Array) -> Dictionary
func suspend_and_exit_to_career_hub() -> void
```

---

## 7. Unit Tests (`tests/test_career_universe_and_store.gd`)

Run with:
`powershell -ExecutionPolicy Bypass -File .\tests\run_tests.ps1 -TestName "career_universe_and_store"`

Must verify:
1. **Cross-Call Determinism (`CareerRNG`):** Same `universe_seed_str` + context tokens produces identical `next_u64()`, `next_float()`, `next_gaussian()`, and `shuffled()` across repeated instantiations regardless of intermediate calls; changing 1 bit of a 62-bit `universe_seed_str` (above 2^53!) produces completely different outputs (**Hole CH1**).
2. **180-Golfer Generation & Aging:** `CareerGolferGenerator` produces exactly `40` Amateur, `60` Semi-Pro, and `80` Pro golfers with unique names, valid ratings (`0..100`), `24` named rivals (`8` per tier), `AI_001` as World #1 Legend, and deterministic retirement + rookie replacement at age `>= 45` (**Hole CH26**).
3. **Multi-Career & Atomic Checkpoint Recovery (`CareerStore`):** Creating 3 careers for one user, switching active careers, writing an `active_round` checkpoint, simulating a corrupt main file with a valid `.bak`/`.tmp` recovery file, and verifying `user://match_history/` cleanup never touches `user://careers/`.
