# Work Package 03 — Skill-Calibrated Field Simulator, Archetype `ComputerPlayerAI`, Rivals & Caddie Lab

> **Prerequisite:** Read [`00_OVERVIEW.md`](00_OVERVIEW.md) and [`01_UNIVERSE_ROSTER_AND_PERSISTENCE.md`](01_UNIVERSE_ROSTER_AND_PERSISTENCE.md) first.
> **Phase:** **Phase 1** (Runs in parallel with `WP-02` and `WP-04`; depends on `WP-01`).
> **Owns:**
> - `Utils/Career/career_field_simulator.gd`
> - `Utils/Career/career_rivals_and_legacy.gd`
> - `Utils/Career/career_caddie_analytics.gd`
> - `Utils/computer_player_ai.gd` *(additive Career archetype & club selection methods — preserve 100% backward compatibility with existing `generate_shot_data(context)`!)*
> - `tests/test_career_field_ai_rivals_and_caddie.gd`
> **Must NOT Edit:** `career_manager.gd`, `UI/*`, `Courses/CoursePlay/*`, `firestore.rules`.

---

## 1. Scope & Goals

1. Build `CareerFieldSimulator` to generate realistic, deterministic hole-by-hole scores for all 40–80 competitors calibrated to the Career's **Skill Baseline** (plus **"Calibrate from My Stats"** auto-calibration — **Hole CH21**), complete with **Staggered Tee-Time Waves**, **Round 2+ Reverse-Leaderboard 2-Ball Pairings**, and **Live Broadcast Event Diff Detection**.
2. Extend `ComputerPlayerAI` (`Utils/computer_player_ai.gd`) so when an AI contender/rival hits live alongside you in `course_play.gd`, their club choice, carry distance, dispersion, short-game touch, putting make-rate, wind handling, and closing-hole nerves directly reflect their **6-archetype scouting profile**!
3. Build `CareerRivalsAndLegacy` defining the **24 Named Tier Rivals** (culminating in `AI_001` World #1 GOAT Legend), dynamic emergent rivalries (AI or Shared Career human friends), 5-event Rivalry Clash scoring, **Engraved Trophy Catalog**, **GOAT Legacy Ladder**, and **Dynamic Tour Wire News Generator**.
4. Build `CareerCaddieAnalytics` to track Career tournament **Highs & Lows**, **Tour Benchmark Deltas**, **Closing-Stretch Pressure Splits (Holes 15–18)**, and **Top 2 Tournament Struggles** bridged directly to `TrainingRecommendationEngine`!

---

## 2. Skill-Calibrated Field & Wave Simulator (`Utils/Career/career_field_simulator.gd`)

### 2.1 "Calibrate from My Stats" Helper (Hole CH21)
```gdscript
static func suggest_skill_baseline_from_profile(player_name: String) -> Dictionary:
	# Calls MultiplayerManager.calculate_player_stats(player_name)
	# Returns {"has_enough_data": bool, "skill_baseline": String, "baseline_offset_strokes": float, "avg_to_par_18": float, "summary_text": String}
```
- If `holes_played < 18`, return `has_enough_data = false`, map `MultiplayerManager.get_player_skill_level(player_name)` (`"high_handicap"` / `"mid_handicap"` / `"scratch"` / `"tour_pro"`), and `baseline_offset_strokes = 0.0`.
- If `holes_played >= 18`, compute `avg_to_par_18 = (float(total_strokes - total_par) / float(holes_played)) * 18.0`:
  - Set `Semi-Pro Median = avg_to_par_18` (so Amateur is ~`+5` easier than the player's current average—giving them an exciting fighting chance to earn their Semi-Pro invite right away—while Semi-Pro demands their A-game and Pro Tour requires genuine improvement!).
  - Pick the closest `SKILL_BASELINES` key and store the fine residual `baseline_offset_strokes = clampf(avg_to_par_18 - tier_semi_pro_median, -4.0, 4.0)`.

### 2.2 Deterministic Hole-by-Hole AI Score Formula (`simulate_ai_hole_strokes`)
For a given `(universe_seed_str, season_num, event_slot_id, round_num, golfer: Dictionary, hole_id: String, par: int, yardage_yds: float, conditions: Dictionary, rules: Dictionary)`:
1. Obtain `rng = CareerRNG.from_context(universe_seed_str, ["hole_sim", season_num, event_slot_id, round_num, golfer.golfer_id, hole_id])`.
2. **Expected Hole Score Relative to Par (`expected_delta`):**
   - `tier_median_18 = SKILL_BASELINES[rules.skill_baseline].tier_median_to_par_18[league_id] + rules.baseline_offset_strokes`
   - `golfer_skill_delta_18 = (75.0 - float(golfer.ratings.overall)) * 0.16 + golfer.age_mod_18 + golfer.season_form_18`
     *(Note: In Pro Tour where `overall` averages `82` and `AI_001` is `97`, `AI_001` sits ~`2.4` strokes/rd sharper than the Tour median!)*
   - `weather_delta_18 = maxf(0.0, conditions.wind_speed_mph - 7.0) * 0.14 * (1.0 - float(golfer.ratings.wind_mastery) / 140.0) + (1.6 if conditions.is_rain else 0.0)`
   - **Archetype Hole Affinity:**
     - `Par 5`: Bombers gain `-0.14` strokes; Surgeons `-0.02`.
     - `Par 3`: Surgeons & Wedge Maestros gain `-0.08` strokes; Bombers `+0.05`.
     - `Long Par 4 (> 440 yds)`: Bombers & Titans gain `-0.06`.
   - **Final-Round Back-Nine Pressure (Holes 15–18 when `round_num == total_rounds`):**
     - `pressure_mod = (75.0 - float(golfer.ratings.composure)) * 0.006` (Clutch legends like `AI_001` (`composure = 99`) gain `-0.14`/hole on Sunday's closing stretch; low-composure chokers leak `+0.18`/hole!).
   - `expected_hole_delta = (tier_median_18 + golfer_skill_delta_18 + weather_delta_18) / 18.0 + archetype_hole_mod + pressure_mod`.
3. **Discrete Outcome Sampling:**
   - Volatility `sigma = lerpf(0.88, 0.58, float(golfer.ratings.consistency) / 100.0)` (`+0.15` for `streak_scorer`).
   - Sample continuous latent performance `perf = rng.next_gaussian(expected_hole_delta, sigma, 3.4)` and round/threshold cleanly into `{par - 2 (Eagle, Par 5 / driveable Par 4), par - 1 (Birdie), par, par + 1 (Bogey), par + 2 (Double), par + 3 (Triple)}` clamped to `[max(1, par - 2), par + 4]`.
4. **9-Hole Support (Hole CH20):** Simulate strictly over the active event's `hole_ids` array (`9` holes for Front/Back 9, `18` for Full 18).

### 2.3 Staggered Tee-Time Waves & Featured Group Pairing (`build_round_pairings_and_waves`)
- **Round 1:** Deterministic draw (`CareerRNG.from_context(..., ["pairings_r1", ...])`) into **2-Ball Groups** spaced `10 minutes` apart. `45%` chance in Round 1 to pair the human player directly with their **Active Rival** if both are in the field ("Broadcast Featured Group")!
- **Round 2+ (and Final Round):** Sort surviving field by cumulative `to_par` DESCENDING (worst scores tee off earliest; **Leaders tee off LAST in the Final Pairing!**). Pair `1st & 2nd` in the final group, `3rd & 4th` one group ahead (`1 hole` ahead on the course!), `5th & 6th` two groups ahead (`2 holes` ahead!), etc.
- **Shared Career Ghost Pairing Bonus:** If a Shared Career human friend has **already completed** this exact `(event_slot_id, round_num)` and falls within `±2` places of you on the leaderboard entering Round 2+, pair you with **their recorded Ghost Round**!
- **Mapping `(your_hole_idx, your_shot_num)` → Field `thru_hole` Clock:**
  - Group `g` ahead of your group `g_you` by `delta_groups = g_you - g` has completed `clampi(your_hole_idx + int(floor(delta_groups * 0.65)) + (1 if your_shot_num >= 2 and delta_groups % 2 == 1 else 0), 0, total_holes)` holes!
  - Groups teeing off *behind* you (when you teed off early in Round 1) have completed `clampi(your_hole_idx - int(ceil(abs(delta_groups) * 0.65)), 0, total_holes)` holes—and finish their remaining holes automatically when you finish Hole 18 (`simulate_to_round_end`).

### 2.4 Broadcast Event Diff Detector (`diff_leaderboard_snapshots`)
Compares `prev_snapshot` and `new_snapshot` after every shot/hole step and returns prioritized broadcast events (capped at max 1 toast per shot, cooldown `18s`):
1. `LEAD_CHANGE` (*"SOLO LEAD: Marcus Vance birdies #16 to reach -9!"* or *"YOU TAKE THE SOLO LEAD AT -7!"*)
2. `CUT_LINE_ALERT` (*"CUT WATCH: Projected cut shifts to +2 — you are currently ON THE NUMBER (T29)"*)
3. `RIVAL_CHARGE` (*"RIVAL ALERT: Cole Maddox eagles #14 (now -5, 1 stroke ahead of you)"*)
4. `FRIEND_GHOST_UPDATE` (*"SHARED CAREER: Dave birdied #11 to move to T6 (-3)"*)
5. `PROMOTION_BUBBLE_SHIFT` (*"STANDINGS PROJECTION: Projected #9 in Semi-Pro (+18 pts inside Auto-Promotion)"*)

---

## 3. Archetype Upgrade to `ComputerPlayerAI` (`Utils/computer_player_ai.gd`)

Keep `generate_shot_data(context)` 100% intact for casual Course Play, and add two static Career methods:

```gdscript
## Selects optimal club from bag for an AI Career partner given target yardage, lie, elevation, and power rating.
static func select_career_partner_club(target_dist_yds: float, elev_diff_m: float, lie_type: String, shot_reduction: float, golfer_profile: Dictionary) -> String

## Generates launch-monitor shot dict modulated by the Career golfer's 6 archetype ratings & pressure state.
static func generate_career_partner_shot(context: Dictionary, golfer_profile: Dictionary, is_closing_pressure: bool = false) -> Dictionary
```

**Rating-to-Physics Mapping (around base tier `skill_level`):**
- `power_scale = base_profile.power_scale * lerpf(0.88, 1.16, ratings.driving_power / 100.0)`
- Off-tee `hla_sigma_deg` & `spin_axis_sigma_deg` scaled by `lerpf(1.35, 0.62, ratings.driving_accuracy / 100.0)`
- Iron approach (`>= 115 yds`) `speed_sigma_pct` & `hla_sigma_deg` scaled by `lerpf(1.30, 0.58, ratings.approach_precision / 100.0)`
- Wedge/chip (`< 115 yds`) `speed_sigma_pct` & `hla_sigma_deg` scaled by `lerpf(1.32, 0.55, ratings.short_game_touch / 100.0)`
- Putting `putt_speed_sigma_pct` & `putt_hla_sigma_deg` scaled by `lerpf(1.30, 0.52, ratings.putting_clutch / 100.0)`
- Closing Pressure (`is_closing_pressure == true` on final 4 holes when within 3 shots of lead or cut line): multiply all sigmas by `lerpf(1.35, 0.85, ratings.composure / 100.0)`!

---

## 4. Rivals, Trophies, GOAT Ladder & Tour Wire (`Utils/Career/career_rivals_and_legacy.gd`)

### 4.1 24 Handcrafted Tier Rivals + Emergent Rivalries
- **8 Amateur Rivals (`AI_141`..`AI_148`):** Collegiate stars, local prodigies, veteran mid-amateurs.
- **8 Semi-Pro Rivals (`AI_081`..`AI_088`):** Hungry Korn-Ferry-style bombers, former tour grinders fighting back, icy tacticians.
- **8 Pro Boss Rivals (`AI_001`..`AI_008`):** Culminating in **`AI_001` Marcus "The Standard" Vance** (`97 OVR`, 48 prior Pro Wins, 9 Majors).
- **Rivalry Clash Rules (Best-of-5 Shared Events or First to `100` Rivalry Points):**
  - Finish ahead of Rival in tournament: `+20 pts` (`+30` if Top-5 finish).
  - Shoot lower single round than Rival: `+5 pts` per round.
  - Beat Rival head-to-head when paired in same group: `+15 pts`.
  - Rival finishes ahead of you: Rival gains equivalent points.
  - Winning Clash (`you >= 100` or higher after 5 events) awards the **Rival's Signature Belt/Crest**, `+150 Legacy Score`, and unlocks the next ranked Rival in tier!
- **Dynamic Emergent Rivalries:** If any non-rival AI golfer (or **Shared Career human friend**!) finishes within `1` stroke of you in `2` consecutive events or beats you in a playoff, automatically surface a **"New Emergent Rivalry Available!"** prompt on Tour Central.

### 4.2 Trophy Catalog & "Chasing Legends" GOAT Ladder
- **Trophies Engraved (`{trophy_id, title, tier, event_type, course_title, season_num, winning_to_par, winning_gross, timestamp}`):**
  - *Amateur Cup*, *Amateur Championship Silver Bowl*, *Challenger Crystal Trophy*, *Challenger Finale Cup*, *Pro Tour Silver Claret*, **4 Unique Major Trophies** (*Tradition Green Crest*, *Wanama Championship Cup*, *National Open Trophy*, *Links Claret Jug*), *Tour Cup Playoff Trophy*, and *Rivalry Showdown Medals*.
- **GOAT Legacy Score & 8 Milestone Ranks:**
  1. `0+`: *Clubhouse Amateur*
  2. `250+`: *Challenger Contender*
  3. `750+`: *Tour Card Holder*
  4. `1,800+`: *Tour Champion*
  5. `4,000+`: *Major Champion*
  6. `8,000+`: *World No. 1*
  7. `15,000+`: *First-Ballot Hall of Famer*
  8. `30,000+`: **Immortal GOAT** *(Benchmark comparison widget tracks your Career Pro Wins vs `82`, Majors vs `15`, Cuts Streak vs `142`, and Career Grand Slam `0/4` → `4/4`!)*

---

## 5. Caddie & Swing Lab Diagnostics (`Utils/Career/career_caddie_analytics.gd`)

Aggregates per-hole & per-shot telemetry recorded across Career tournament rounds (stored in `member_state.caddie_stats`):
1. **5 Tour Benchmark Pillars (Compared Against Current League Tier Target):**
   - **Driving:** `FIR %`, `Avg Drive Total Yds`, `Primary Miss Side (% Left vs % Right)`, `Penalty Tee Shots / Rd`.
   - **Approach (`125+ yds`):** `GIR %`, `Avg Proximity to Hole (ft)`.
   - **Wedge Scoring (`45–125 yds`):** `Wedge GIR %`, `Inside-20ft Wedge Rate %`.
   - **Short Game (`< 45 yds` off green):** `Scrambling % (Up-and-Down)`, `Sand Save %`.
   - **Putting:** `Putts per GIR`, `1-Putt %`, `3-Putt %`, `Make % from 4–10 ft`.
2. **Highs & Lows Chronicle:**
   - *Highs:* Best 18H/9H Gross & To-Par + Course, Best Finish, Longest Birdie Streak, Consecutive Cuts Streak, Longest Tournament Drive (`yds`) & Putt (`ft`), Largest Final-Round Comeback Win.
   - *Lows & Leaks:* Worst Single Hole (`+X` on Hole `#`), **Closing-Stretch Pressure Split** (`Avg To-Par/Hole on Final 4 Holes` vs `First 14 Holes`), `Par 3 vs Par 4 vs Par 5 Scoring Avg`, `Double-Bogey+ Rate`.
3. **Top 2 Struggles → `TrainingRecommendationEngine` Bridge:**
   - Identifies the top 2 statistical deficits vs. current League Benchmark (e.g., *"Losing ~2.4 strokes/rd on Approach GIR% (38% vs 58% Semi-Pro avg)"* and *"3-Putting 19% of greens"*), calls `TrainingRecommendationEngine` (`Courses/Training/training_recommendation_engine.gd`) to select the matching drill from `TrainingCatalog`, and returns `{struggle_title, evidence_bullets, drill_id, category_id, recommended_club, difficulty}` for 1-click launch in `WP-05`!

---

## 6. Unit Tests (`tests/test_career_field_ai_rivals_and_caddie.gd`)

Run with:
`powershell -ExecutionPolicy Bypass -File .\tests\run_tests.ps1 -TestName "career_field_ai_rivals_and_caddie"`

Must verify:
1. **Skill Baseline Calibration:** Median & winning 18-hole tournament scores fall within realistic expected bands for all 4 baselines (`high_handicap`, `mid_handicap`, `scratch`, `tour_pro`), and `AI_001` (`97 OVR`) outperforms `AI_075` (`74 OVR`) over a 20-event sample.
2. **Wave & Final-Pairing Determinism:** Round 2+ pairs `1st & 2nd` in the final group; advancing `your_hole_idx` monotonically advances earlier groups' `thru_hole` without ever decreasing completed hole counts.
3. **Archetype `ComputerPlayerAI`:** Bomber selects shorter club / generates higher carry speed than Fairway Surgeon, while Fairway Surgeon exhibits tighter `HLA` std-dev over 200 seeded test shots; existing `ComputerPlayerAI.generate_shot_data(ctx)` remains 100% unchanged.
4. **Rivals, Trophies & Caddie Analytics:** 5-event Rivalry Clash awards trophy & unlocks next rival; `CareerCaddieAnalytics` accurately identifies a synthetic 3-putt / missed-fairway-right leak and maps to a valid `TrainingCatalog` drill ID.
