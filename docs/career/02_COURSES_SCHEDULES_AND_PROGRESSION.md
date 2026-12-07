# Work Package 02 — Real-Course Provisioner, 3-Tier Season Engine, Standings, Cuts & OWGR

> **Prerequisite:** Read [`00_OVERVIEW.md`](00_OVERVIEW.md) and [`01_UNIVERSE_ROSTER_AND_PERSISTENCE.md`](01_UNIVERSE_ROSTER_AND_PERSISTENCE.md) first.
> **Phase:** **Phase 1** (Runs in parallel with `WP-03` and `WP-04`; depends on `WP-01`).
> **Owns:**
> - `Utils/Career/career_course_service.gd`
> - `Utils/Career/career_season_engine.gd`
> - `tests/test_career_courses_and_progression.gd`
> **Must NOT Edit:** `career_manager.gd`, `UI/*`, `Courses/CoursePlay/*`, `firestore.rules`.

---

## 1. Scope & Goals

1. Build `CareerCourseService` to select **real-world golf courses only** (explicitly excluding `Airways`, `DragonFly`, custom courses, and uncached Overpass-only courses — **Holes CH5, CH6**), defaulting to **already downloaded local courses in `user://courses/` first** (`prefer_downloaded_courses = true`) and filling remaining slots from the **6,861 pre-cached courses** in `res://Courses/CachedGeometry/` + `res://Courses/Catalog/golf_courses.json` (**Holes CH7, CH8, CH9**).
2. Provide 1-click single-event and batch-season venue generation via `OsmMapLoader.DownloadAndGenerateCourse(lat, lon, title, true, location)` with live progress callbacks and zero 24-hour Overpass rate-limit blocks.
3. Build `CareerSeasonEngine` implementing the complete **Amateur → Semi-Pro → Pro Tour** pyramid: predetermined calendars, deterministic weather/wind/pin seeds, tie-averaged Points Tables, Midway Tournament Cuts (**Top 30 & ties** Semi-Pro; **Top 36 & ties** Pro), **Battlefield Promotions**, **Amateur Champion Major Exemption**, **2-Round Q-School**, **Tour Cup Playoffs**, **Rolling 2-Season OWGR**, and **Off-Season AI Roster Promotion/Relegation**.

---

## 2. Real-Course Provisioner (`Utils/Career/career_course_service.gd`)

### 2.1 Strict Course Eligibility Rules (Holes CH5, CH6, CH9)
A course is **valid for Career Mode** if and only if:
1. Folder/title slug is **not** in `CareerConstants.FORBIDDEN_COURSE_SLUGS` (`airways`, `dragonfly`, `dragon_fly`, `range`, etc.).
2. `is_custom == false` and `(abs(lat) > 0.001 or abs(lon) > 0.001)`.
3. Not corrupted (`CourseValidator.validate()` passes if already installed in `user://courses/`).
4. `hole_count >= required_holes` (`18` when `hole_length == "Full 18"`, `9` when `"Front 9"` or `"Back 9"`).
5. For any **uninstalled** catalog candidate (and for **all** candidates in a Cloud Shared Career — **Hole CH7**), `is_course_precached(title, lat, lon) == true` (verified via `OsmMapLoader.IsCourseCached(title, lat, lon)` or matching `res://Courses/CachedGeometry/<slug>.json.gz`). This guarantees **instant, rate-limit-free downloads** for every user.

### 2.2 Curated Major Championship Rotations (Pro Tour Majors 1–4)
Define `MAJOR_ROTATION_POOLS` (matched against `golf_courses.json` + `CachedGeometry` where `is_cached == true`):
- **Major 1 (*The Spring Tradition*):** `["Augusta National Golf Club"]` (fallback: `"Quail Hollow Club"`, `"Muirfield Village Golf Club"`).
- **Major 2 (*The Heritage PGA Championship*):** `["Baltusrol Golf Club (Lower Course)", "Bethpage State Park (Black Course)", "Oak Hill Country Club", "Valhalla Golf Club", "Southern Hills Country Club"]`.
- **Major 3 (*The National Open*):** `["Pebble Beach Golf Links", "Pinehurst Resort", "Torrey Pines Golf Course", "Winged Foot Golf Club", "Shinnecock Hills Golf Club"]`.
- **Major 4 (*The Open Links Championship*):** `["St Andrews Links (Old Course)", "Ballybunion Golf Club (Old Course)", "Royal Portrush Golf Club", "Carnoustie Golf Links", "Royal Troon Golf Club"]`.

### 2.3 Installed-First + Deterministic Selection Algorithm (`build_league_course_slots`)
```gdscript
class_name CareerCourseService
extends RefCounted

static func scan_installed_real_courses(required_holes: int = 18, require_precached_catalog_match: bool = false) -> Array[Dictionary]
static func load_precached_catalog_pools(required_holes: int = 18) -> Dictionary # returns {"amateur": Array, "semi_pro": Array, "pro": Array, "majors": Dictionary}
static func select_season_courses(universe_seed_str: String, season_num: int, league_id: String, event_defs: Array[Dictionary], prefer_downloaded: bool, is_cloud_shared: bool, required_holes: int = 18) -> Array[Dictionary]
static func check_venue_installed(course_slot: Dictionary) -> Dictionary # returns {"installed": bool, "scene_path": String, "config_path": String, "hole_ids": Array}
static func download_and_prepare_venue(tree: SceneTree, course_slot: Dictionary, progress_cb: Callable = Callable()) -> Dictionary
```

**Selection Priority Rules:**
1. **Determine Pool Mode (Holes CH7, CH8):**
   - If `season_num == 1`: Uses `prefer_downloaded` (if `is_cloud_shared == true`, installed courses are filtered with `require_precached_catalog_match = true` so remote joiners can download them rate-limit-free; then persisted into `career_meta.season_1_courses[league_id]`).
   - If `season_num >= 2` and `is_cloud_shared == true`: Uses `prefer_downloaded = false` (100% deterministic from `load_precached_catalog_pools()` via `CareerRNG.from_context(seed, ["courses", season_num, league_id])`) so cloud members never diverge.
   - If `season_num >= 2` and `is_cloud_shared == false`: Continues honoring `prefer_downloaded`!
2. **Tier Prestige Matching:**
   - **Amateur (`amateur`):** Installed non-PGA-Tour (`is_pga_tour == false`) courses first → remaining installed real courses → deterministic shuffle of pre-cached non-PGA-Tour catalog courses.
   - **Semi-Pro (`semi_pro`):** Installed real courses not used in Amateur Season 1 → deterministic shuffle of pre-cached regional championship + select `is_pga_tour` courses.
   - **Pro (`pro`):**
     - *Major slots (`event_type == "major"`):* Pick from `MAJOR_ROTATION_POOLS[major_index]`, preferring any rotation venue already installed in `user://courses/` (in solo/S1) before rotating `(season_num - 1) % pool.size()`.
     - *Regular / Signature / Playoff slots:* Installed `is_pga_tour == true` courses first → deterministic shuffle of pre-cached `is_pga_tour == true` catalog courses.
3. **No Duplicate Courses Within Same Season** + assign `"backup_course": {...}` on every slot (**Hole CH9**).

### 2.4 Venue Auto-Preparation (`download_and_prepare_venue`)
1. First call `CourseFingerprint.find_installed_course(slot.course_key, slot.lat, slot.lon, slot.title)`. If valid and `CourseValidator` confirms non-corrupt scene + `hole_ids.size() >= required_holes`, return immediately `{"ok": true, "scene_path": ..., "config_path": ...}`.
2. Otherwise instantiate `OsmMapLoader` (`load("res://Courses/OsmMapLoader.cs").new()`), add to `tree.root`, connect `ProgressUpdated` (if exposed) and `CourseGenerated`, call:
   `loader.call("DownloadAndGenerateCourse", float(slot.lat), float(slot.lon), str(slot.title), true, str(slot.location))`
3. Await `loader.CourseGenerated`, `loader.queue_free()`, re-run `CourseFingerprint.find_installed_course(...)`.
4. If generation fails or `< required_holes`, automatically retry once with `slot.backup_course` (**Hole CH9**) before surfacing a clean error message.

---

## 3. 3-Tier Season, Points, Cuts & Promotion Engine (`Utils/Career/career_season_engine.gd`)

### 3.1 Standard Season Templates (`season_length_preset == "standard"`)

#### Tier 1: Amateur Circuit (4 Events, Field = 40, Default 1 Round, No Cut)
| # | Slot ID | Event Title | Type | Multiplier | Tee |
|---|---|---|---|---|---|
| 1 | `Sxx_AM_E01` | State Amateur Qualifier | `regular` | `1.0x` | White |
| 2 | `Sxx_AM_E02` | Regional Collegiate Invitational | `regular` | `1.0x` | White |
| 3 | `Sxx_AM_E03` | Western Amateur Showcase | `signature` | `1.5x` | Blue |
| 4 | `Sxx_AM_E04` | **The Amateur Championship** | `major` | `2.0x` | Blue |

#### Tier 2: Challenger Semi-Pro League (8 Events, Field = 60, Default 2 Rounds, Midway Cut = Top 30 & Ties)
| # | Slot ID | Event Title | Type | Multiplier | Tee |
|---|---|---|---|---|---|
| 1 | `Sxx_SP_E01` | Sunbelt Kickoff Classic | `regular` | `1.0x` | Blue |
| 2 | `Sxx_SP_E02` | Heartland Challenger Open | `regular` | `1.0x` | Blue |
| 3 | `Sxx_SP_E03` | Coastal Resorts Invitational | `signature` | `1.5x` | Blue |
| 4 | `Sxx_SP_E04` | Mountain Valley Championship | `regular` | `1.0x` | Blue |
| 5 | `Sxx_SP_E05` | Midwest Classic | `regular` | `1.0x` | Blue |
| 6 | `Sxx_SP_E06` | Atlantic Players Showcase | `signature` | `1.5x` | Black/Blue |
| 7 | `Sxx_SP_E07` | Penultimate Bubble Open | `regular` | `1.0x` | Blue |
| 8 | `Sxx_SP_E08` | **Challenger Tour Finale** *(Top 45 + Finale Bubble)* | `playoff` | `2.0x` | Black/Blue |

#### Tier 3: Premier Pro Tour (12 Events, Field = 72 [80 in Majors], Default 2 Rds Regular / 4 Rds Majors, Midway Cut = Top 36 & Ties)
| # | Slot ID | Event Title | Type | Multiplier | Cut |
|---|---|---|---|---|---|
| 1 | `Sxx_PRO_E01` | Season Sentry Opener | `regular` | `1.0x` | Top 36 & ties |
| 2 | `Sxx_PRO_E02` | Sun Coast Invitational | `signature` | `1.5x` | Top 36 & ties |
| 3 | `Sxx_PRO_E03` | **MAJOR I: The Spring Tradition** | `major` | `2.0x` | Top 40 & ties |
| 4 | `Sxx_PRO_E04` | Harbour Classic | `regular` | `1.0x` | Top 36 & ties |
| 5 | `Sxx_PRO_E05` | **MAJOR II: The Heritage PGA Championship** | `major` | `2.0x` | Top 40 & ties |
| 6 | `Sxx_PRO_E06` | Memorial Signature Invitational | `signature` | `1.5x` | Top 36 & ties |
| 7 | `Sxx_PRO_E07` | **MAJOR III: The National Open** | `major` | `2.0x` | Top 40 & ties |
| 8 | `Sxx_PRO_E08` | Scottish Links Warmup | `regular` | `1.0x` | Top 36 & ties |
| 9 | `Sxx_PRO_E09` | **MAJOR IV: The Open Links Championship** | `major` | `2.0x` | Top 40 & ties |
| 10 | `Sxx_PRO_E10` | Wyndham Bubble Finale | `regular` | `1.0x` | Top 36 & ties |
| 11 | `Sxx_PRO_E11` | **Tour Cup Playoff Semifinal** *(Top 30 Standings Only)* | `playoff` | `2.5x` | No Cut (30 field) |
| 12 | `Sxx_PRO_E12` | **The Tour Championship** *(Top 20 After E11)* | `playoff` | `3.0x` | No Cut (20 field) |

*(For `"short"` and `"extended"` presets, scale regular events proportionally while always preserving the Amateur Championship, Challenger Finale, all 4 Pro Majors, and the Tour Championship.)*

### 3.2 Deterministic Event Conditions (`get_event_round_conditions`)
Derived via `CareerRNG.from_context(universe_seed_str, ["cond", season_num, event_slot_id, round_num])`:
- **Wind Speed (`mph`):** Amateur `2.0..9.0`, Semi-Pro `4.0..14.0`, Pro `5.0..18.0` (Links Major IV `8.0..22.0`).
- **Wind Direction (`rad`):** `[0.0, TAU)`.
- **Green Speed:** Amateur `"Normal"`, Semi-Pro `"Normal"` / `"Fast"`, Pro `"Fast"` (Majors `"Fast"` / `"Very Fast"`).
- **Rain Chance:** `8%` Amateur, `12%` Semi-Pro/Pro (`22%` Links Major IV).
- **Pin Seed:** `rng.next_int_range(1, 2000000000)`.

### 3.3 Points Table & Tie-Splitting Formula
Base `1.0x` Points by finishing position `pos` (multiplied by event `multiplier`, rounded to `0.1`; **Missed Cut = `0.0` pts**):
- `1st`: `500`, `2nd`: `300`, `3rd`: `190`, `4th`: `135`, `5th`: `110`, `6th`: `100`, `7th`: `90`, `8th`: `85`, `9th`: `80`, `10th`: `75`.
- `11th..20th`: `70` down to `43` (`-3` per spot).
- `21st..36th`: `40` down to `10` (`-2` per spot).
- `37th..60th` (if made cut): `9` down to `2`.
- **Exact Tie-Splitting:** If `k` golfers tie at rank `r` (occupying slots `r .. r + k - 1`), each receives `(sum of points for slots r .. r + k - 1) / k`. *(Note: 1st-place ties involving the active human golfer are broken on-course via Sudden-Death Playoff in `WP-06`; AI-only 1st-place ties are broken deterministically via `CareerRNG` playoff roll so every event has a single champion!)*

### 3.4 Midway Cut Calculation (Holes CH14, CH15)
For events with `total_rounds >= 2` and `has_cut == true`:
- Cut occurs after `cut_after_round = int(ceil(total_rounds / 2.0))` (`Round 1` of a 2-round event; `Round 2` of a 4-round event).
- Sort all competitors ascending by cumulative `to_par` after `cut_after_round`.
- Find `cut_score_to_par = sorted_entries[min(cut_line_count - 1, sorted_entries.size() - 1)].to_par`.
- Every golfer with `to_par <= cut_score_to_par` **MAKES THE CUT** (**Top N and Ties**). Everyone with `to_par > cut_score_to_par` is marked `status = "CUT"`.

### 3.5 Promotion, Retention, Bubble & Relegation Rules (Holes CH10, CH17)
Provide `evaluate_standings_status_zones(league_id: String, standings: Array) -> Dictionary` so UI screens can color-code every row and compute exact buffer/deficit points:

1. **Amateur Circuit:**
   - **Instant Battlefield Invite:** Winning **2 Amateur events** unlocks `pending_battlefield_promotion = "semi_pro"` immediately!
   - **Major Exemption:** Winning `Sxx_AM_E04` (*The Amateur Championship*) grants `amateur_major_exemption_season = season_num + 1` (inserts Major III *The National Open* as a special guest invite on the player's next-season calendar!).
   - **End of Season:** Ranks `1..15` → **Promoted to Semi-Pro League**; Ranks `16+` → Enter **2-Round Q-School Qualifier** (`Top 10` advance to Semi-Pro; `11+` begin a new Amateur season).
2. **Semi-Pro League:**
   - **3-Win Battlefield Promotion:** Winning **3 Semi-Pro events** in one season grants **instant promotion to Pro Tour** (player chooses in Tour Central whether to jump up immediately or finish the Semi-Pro season).
   - **End of Regular Season (after E07):** Top `45` qualify for `Sxx_SP_E08` (*Challenger Tour Finale*). Ranks `46..60` are **Cut / Relegation Zone** → sent to Q-School.
   - **After Challenger Finale (E08):**
     - Season Points Ranks `1..10` (**"The Graduate 10"**) → **Promoted to Pro Tour**.
     - Top `5` finishers in the Finale (`Sxx_SP_E08`) not already in `1..10` → **Steal the Final 5 Pro Tour Cards**!
     - Remaining Ranks `11..45` → **Retain Semi-Pro Card**.
3. **Pro Tour:**
   - **After Regular Season (E10):**
     - Ranks `1..30` → Advance to **Tour Cup Playoffs** (`E11` + `E12`) + **Exempt into all 4 Majors next season**.
     - Ranks `31..50` → **Full Pro Tour Card Retained** for next season.
     - Ranks `51..60` → **Conditional Bubble** → must finish `Top 10` in the post-season **Pro Q-School Finale** (`Sxx_QSCHOOL_E01`) or be relegated to Semi-Pro.
     - Ranks `61+` → **Relegated to Semi-Pro League** next season.
4. **Off-Season AI Roster Turnover:**
   - At season rollover, `15` top Semi-Pro AI golfers swap places with `15` bottom Pro Tour AI golfers, and `10` top Amateur AI golfers swap with `10` bottom Semi-Pro AI golfers—keeping rivalries and tour ecosystems alive across decades!

### 3.6 World Golf Ranking (`OWGR` — All 180 AI + Shared Humans)
Maintain a rolling **8-event weighted World Golf Ranking**:
- Field Strength Multiplier: `Amateur = 0.15`, `Semi-Pro = 0.45`, `Pro Regular = 1.0`, `Pro Signature = 1.35`, `Pro Major = 2.0`, `Pro Playoff = 1.6`.
- `owgr_event_pts = (base_points / 10.0) * field_strength_mult`.
- Recent events weight `1.0` for last 4 events, decaying linearly to `0.5` across the prior 8 events; rank all `180 + N_humans` golfers globally (`#1` to `#180+`).

---

## 4. Unit Tests (`tests/test_career_courses_and_progression.gd`)

Run with:
`powershell -ExecutionPolicy Bypass -File .\tests\run_tests.ps1 -TestName "career_courses_and_progression"`

Must verify:
1. **Blacklist & Pre-Cached Guarantee:** `CareerCourseService` never selects `Airways`, `DragonFly`, or `is_custom` courses; every selected catalog course has `is_cached == true`; Major slots select strictly from `MAJOR_ROTATION_POOLS`.
2. **Installed-First Priority:** Mock/temp course metadata confirms installed valid real courses are chosen first when `prefer_downloaded == true`, while Season 2+ in `is_cloud_shared == true` stays 100% deterministic across two simulated clients with different local disks (**Holes CH7, CH8**).
3. **Midway Cut & Tie-Splitting Math:** Exact 8-way tie at 28th on a Top-30 cut includes all 35 tied golfers (**Hole CH15**) and splits points accurately to `0.01`.
4. **Promotion, 3-Win Battlefield Promotion, Relegation & OWGR:** Simulates full Amateur → Semi-Pro → Pro transitions, 3-win mid-season promotion, Amateur Champ Major invite, Q-School survival, Pro relegation (`61+`), and monotonic OWGR sorting.
