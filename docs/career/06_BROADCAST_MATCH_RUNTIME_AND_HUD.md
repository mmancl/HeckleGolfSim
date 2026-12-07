# Work Package 06 — In-Match TV Broadcast HUD, Live Pairing Partner, Sudden-Death Playoff & CoursePlay Hooks

> **Prerequisite:** Read [`00_OVERVIEW.md`](00_OVERVIEW.md) (especially §7–8) and `WP-01`..`WP-04` specs first.
> **Phase:** **Phase 2** (Runs in parallel with `WP-05`; depends on `WP-01`, `WP-02`, `WP-03`).
> **Owns:**
> - `Utils/Career/career_match_controller.gd`
> - `UI/CareerMode/Broadcast/career_broadcast_hud.gd`
> - `UI/CareerMode/Broadcast/career_post_round_ceremony.gd`
> - Minimal additive hooks in:
>   - `Courses/CoursePlay/course_play.gd`
>   - `Utils/MultiplayerManager.gd`
>   - `Utils/TensionManager.gd`
>   - `addons/announcer/AnnouncerEngine.cs`
> - `tests/test_career_broadcast_and_playoff.gd`
> **Must NOT Edit:** `UI/MainMenu/*`, `UI/CareerMode/career_hub*`, `firestore.rules`.

---

## 1. Scope & Goals

1. Build `CareerMatchController` to orchestrate the full lifecycle of a Career tournament round: snapshotting & restoring user `GlobalSettings` (**Hole CH18**), configuring `MultiplayerManager` with the human golfer + Paired AI Contender/Rival (or Friend Ghost), saving crash-safe mid-round checkpoints after every shot (**Holes CH3, CH4**), advancing the staggered field simulation clock, triggering **Hole-18 Sudden-Death Playoffs** on 1st-place ties (**Hole CH16**), and committing round/tournament results back to `CareerStore` & `CareerSyncService`.
2. Build `CareerBroadcastHUD` (`UI/CareerMode/Broadcast/career_broadcast_hud.gd`) delivering an authentic Sunday TV golf broadcast inside `course_play.gd` without blocking the aiming view or launch monitor panel (**Hole CH25**):
   - Collapsible **Top-Right TV Leaderboard Tower** (Top 5 + You + Paired Partner + **Projected Cut Line** / **Projected Season Rank**).
   - **Featured Group Lower-Third** when your AI Partner lines up/hits + live **Partner Pace Switcher** (*Full Broadcast* / *Quick Trace* / *Solo Pace*) + `[Skip Shot]` button (**Hole CH13**).
   - **Slide-In Broadcast Stinger Toasts** (*Lead Change*, *Cut Watch*, *Rival Update*, *Shared Friend Ghost Update*).
   - **Broadcast Tabs** inside the Between-Hole Scorecard (*Full Tournament Leaderboard*, *Pairing Scorecard*, *Projected League Standings*).
3. Build `CareerPostRoundCeremony` to present end-of-round drama: *Making vs. Missing the Midway Cut* (**Hole CH14**), *Final Leaderboard*, *Season Standings Shift*, *Rivalry Clash Points*, and *Engraved Trophy / Tour Card Promotion Presentation*!
4. Add clean, zero-regression Career hooks to `TensionManager.gd` (amplified heartbeat on high-leverage cut/win/rival putts) and `AnnouncerEngine.cs` (contextual tournament/leaderboard/rival voice prompts).

---

## 2. `CareerMatchController` Lifecycle (`Utils/Career/career_match_controller.gd`)

### 2.1 Round Launch & Settings Isolation (Hole CH18)
When `CareerManager.start_next_tournament_round()` runs:
1. Snapshot the user's current `GlobalSettings` (gimmes, mulligans, wind mode, green speed, tee defaults) into `saved_user_settings_backup` (persisted inside `active_round_<member>.json` so even an OS crash restores the user's personal settings on next launch!).
2. Apply the predetermined Career round conditions (`wind_speed_mph`, `wind_dir_rad`, `green_speed`, `is_rain`, `pin_seed`, `force_gimmes`, `allow_mulligans` from `WP-02`).
3. Build `player_configs` for `MultiplayerManager.setup_game(...)`:
   - `Slot 0`: Active Human Member (`name`, `preferred_tee` or Tour Event Tee, `bag`, `ball_graphic`, `"is_career_human": true`).
   - `Slot 1` (when `partner_pace_mode != "solo_pace"`): Paired AI Contender/Rival (`name: partner.name`, `"is_computer": true`, `"is_career_partner": true`, `"career_golfer_id": partner.golfer_id`, `"career_golfer_profile": partner`, `"skill_level": tier_base_skill`).
     *(If `partner_pace_mode == "solo_pace"`, omit `Slot 1` from `MultiplayerManager.players` and display Partner's deterministic hole-by-hole strokes directly in the TV Leaderboard & Scorecard — or toggle seamlessly between holes if the user switches pace mid-round! **Hole CH13**.)*
4. Set `turn_order_mode = "Classic"` (furthest from pin, authentic tournament golf!) and load the course via `SceneManager.load_course(scene_path, config_path)`.

### 2.2 Per-Shot Atomic Checkpointing & Anti-Save-Scum Guard (Holes CH3, CH4)
- **Pre-Shot Commit:** Connect to `LaunchMonitorManager` shot-start / `player.gd` hit trigger: when the human golfer launches a shot during a Career round with `allow_mulligans == false`, immediately write `shot_in_flight_unsettled = true` + `pre_shot_ball_pos` to `active_round_<member>.json`.
- **Post-Rest Commit:** Connect to `MultiplayerManager.shot_recorded` and `MultiplayerManager.hole_completed`:
  1. Clear `shot_in_flight_unsettled = false`.
  2. Feed shot & hole telemetry (fairway hit, GIR, proximity, putt distance, penalties) into `CareerCaddieAnalytics`.
  3. Advance `CareerFieldSimulator` to `(current_hole_index, active_human_strokes_on_hole)` and diff against the previous leaderboard snapshot; emit any resulting `broadcast_event_emitted(stinger_dict)`.
  4. Atomically write updated `active_round_<member>.json`!
- **Resume Behavior (`resume_active_tournament_round`):**
  - Restores `GlobalSettings` tour overrides, calls `MultiplayerManager.resume_match(checkpoint.multiplayer_match_snapshot)`, and if `shot_in_flight_unsettled == true` and `allow_mulligans == false`, adds `1` penalty stroke at `pre_shot_ball_pos` with a subtle notice (*"Previous shot was interrupted in flight — 1-stroke penalty applied under Tour Rules"*).
- **Pause / Save & Exit Anytime:**
  - In `course_play.gd`'s Exit Confirmation Dialog, when `CareerManager.is_career_round_active()` is true, replace `"Exit to Course Selector"` with **"Save & Exit to Career Hub"** (reassuring text: *"Your exact ball position, partner state, and live leaderboard are saved automatically."*), restoring `saved_user_settings_backup` and transitioning to `res://UI/CareerMode/career_hub.tscn`.

### 2.3 Archetype AI Partner Execution & Quick-Trace Mode (Holes CH12, CH13)
In `course_play.gd` (`_execute_computer_shot()`, around `L5807`):
- Check if `bool(active_p.get("is_career_partner", false))` is true:
  1. Select the AI's club dynamically via `ComputerPlayerAI.select_career_partner_club(target_dist_yds, elev_diff_m, lie_type, shot_red, active_p["career_golfer_profile"])` and update `MultiplayerManager.current_club` so the TV lower-third displays the exact club!
  2. Compute `is_closing_pressure = (current_hole_num >= total_holes - 3)` and call `ComputerPlayerAI.generate_career_partner_shot(ctx, active_p["career_golfer_profile"], is_closing_pressure)`.
  3. If `partner_pace_mode == "full_broadcast"`: call `player_node.hit_computer_shot(shot_data)` and show a `[Space / Y] Skip Partner Shot` pill on the HUD that invokes `player_node.skip_to_rest()`!
  4. If `partner_pace_mode == "quick_trace"`: run `player_node.hit_computer_shot(shot_data)` followed immediately by `skip_to_rest()` to compute the exact physics landing point `B`, then animate a crisp `1.6s` visual flight from `A → B` via `RemoteShotReplayer`!
- In `MultiplayerManager.gd`: verify `record_global_shot()` and `AchievementManager` skip any player with `is_computer == true` or `is_career_partner == true` (**Hole CH12**). Additionally, hide/disable the `Mulligan` button (`can_mulligan() -> false`), `Add/Manage Players`, and `Practice Mode` toggle during Career rounds when `allow_mulligans == false`.

### 2.4 Sudden-Death Playoff on Hole 18 (Hole CH16)
When the human completes the final hole of the Final Round (`round_num == total_rounds`):
1. `CareerFieldSimulator.simulate_to_round_end()` finishes any remaining holes for groups behind.
2. Check if the human golfer is **tied for 1st Place** (`rank == 1` and `tied_leaders.size() >= 2`):
   - Trigger **Sudden-Death Playoff Mode** (`is_playoff = true`, `playoff_hole_seq = 1`)!
   - Show a dramatic TV Broadcast Playoff Interstitial (*"SUDDEN-DEATH PLAYOFF • TIED AT -8 • RETURNING TO THE 18TH TEE!"*).
   - Reset `MultiplayerManager` to play a 1-hole sudden-death showdown on the 18th hole (rotating `18 → 17 → 18` if still tied!) paired directly against the tied contender(s) (up to 2 AI/Ghost opponents in the group; if > 2 tied, extra tied AI roll deterministic playoff scores alongside).
   - First hole where a sole lowest score is posted crowns the Tournament Champion!

---

## 3. TV Broadcast HUD & Post-Round Ceremony (`UI/CareerMode/Broadcast/*`)

### 3.1 `CareerBroadcastHUD` (`career_broadcast_hud.gd` — Hole CH25)
Mounted onto `course_play.gd`'s HUD `CanvasLayer` **only** when `CareerManager.is_career_round_active() == true`:
1. **Top-Right Compact TV Leaderboard Bug (`310px` wide, collapsible via button / `[L]` key):**
   - Header: `<EVENT TITLE> • RD <X>/<Y>` (gold header bar for Majors!).
   - Rows: Top `5` Leaders (`Pos`, `Name` [with `⚔` icon for Active Rival, `👤` for Shared Career Friend], `To-Par`, `Thru`), separator, plus **Your Row** and **Partner Row** if outside Top 5.
   - Footer Bar:
     - Before cut is made: **`PROJECTED CUT: +1 (Top 30)`** (green if safely inside, amber on the number, red if outside!).
     - After cut / final round: **`PROJ SEASON RANK: #8 (▲4)`**.
2. **Featured Group Partner Lower-Third & Pace Control:**
   - Replaces the generic `"CPU • Computer is lining up..."` pill (`course_play.gd` L280) during Career rounds with a sleek TV broadcast bug:
     `FEATURED GROUP  |  ⚔ COLE MADDOX (RIVAL) • T2 (-6)  |  2ND SHOT • 168 YDS • 7-IRON`
   - Includes a compact `[Pace: Broadcast ▾]` cycle button and `[Skip ⏭]` button.
3. **Slide-In Broadcast Stinger Toasts (Bottom-Left / Top-Center Safe Zone):**
   - Triggered **only** when the ball comes to rest or on tee-box intro (**never** while aiming/swinging; immediately hides on aim input — **Hole CH25**).
   - Displays `3.8s` animated broadcast stingers for `LEAD_CHANGE`, `CUT_LINE_ALERT`, `RIVAL_CHARGE`, and `FRIEND_GHOST_UPDATE`.
4. **Enhanced Between-Hole Broadcast Overlay:**
   - Adds tab pills at the top of the between-hole scorecard (`Group Scorecard` | `Live Leaderboard (Top 25)` | `Projected Tour Standings`).

### 3.2 `CareerPostRoundCeremony` (`career_post_round_ceremony.gd`)
Replaces the generic end-of-match summary at the conclusion of a Career round:
- **After Round `1..N-1` (Pre-Final Round):**
  - Shows Final Round Leaderboard, **Cut Result Banner** (*"✓ MADE THE CUT — Advancing to the Weekend!"* vs. *"✕ MISSED THE CUT (+5, Cut +2)"* — **Hole CH14**), Tomorrow's Pairing Preview (*"Sunday Final Pairing: You (-7) & Marcus Vance (-8)"*), and buttons: **`Play Next Round Now`** | **`Return to Career Hub`**.
- **After Final Round (or Missed Cut Fast-Forward):**
  - Displays Official Tournament Winner & Final Standings, **Tour Points & OWGR Earned**, animated **Season Standings Rank Climb**, **Rivalry Clash Meter Update**, and—when the player wins an event, clinches a Tour Card Promotion, or wins a Major—a celebratory **Trophy & Tour Card Presentation Screen**!

---

## 4. `TensionManager` & `AnnouncerEngine` Career Hooks

1. **`Utils/TensionManager.gd` (Additive Leverage Multiplier):**
   - Add `func set_career_putt_leverage(is_high_stakes: bool, reason: String = "") -> void`.
   - When the human golfer is putting on the **final 2 holes** (`17` or `18`, or any Sudden-Death Playoff hole!) and making the putt would **make the cut**, **take/tie the lead**, or **beat their Active Rival**, expand `PUTT_THRESHOLD_METERS` by `1.35x` and boost vignette/heartbeat intensity slightly so clutch tournament putts feel electric!
2. **`addons/announcer/AnnouncerEngine.cs` (Additive Career Context Cues):**
   - Add optional safe method `public void AnnounceCareerMoment(string momentType, Dictionary context)` supporting `"first_tee_intro"`, `"solo_lead_taken"`, `"cut_danger"`, `"sudden_death_playoff"`, and `"tournament_victory"` (using existing TTS / audio category fallback cleanly when enabled in Course Play, respecting `AnnouncerCoursePlay` setting).

---

## 5. Unit Tests (`tests/test_career_broadcast_and_playoff.gd`)

Run with:
`powershell -ExecutionPolicy Bypass -File .\tests\run_tests.ps1 -TestName "career_broadcast_and_playoff"`

Must verify:
1. **Settings Snapshot & Restore (`Hole CH18`):** User's custom gimme/wind/mulligan settings are modified for a Career round and 100% restored on both normal round finish and mid-round `"Save & Exit to Career Hub"`.
2. **Stat Isolation (`Hole CH12`):** AI Playing Partner shots never increment the human golfer's `player_club_stats.json` or unlock achievements.
3. **Midway Cut & Sudden-Death Playoff (`Holes CH14, CH16`):** Missing the cut after Round 1 of a 2-round Semi-Pro event simulates Round 2 for the surviving field, awards `0` points to the cut human, and advances the calendar; tying for 1st after the Final Round enters Sudden-Death Playoff mode on Hole 18 and crowns a single winner once broken.
4. **Broadcast HUD Instantiation & Controller Focus:** Instantiates `CareerBroadcastHUD` & `CareerPostRoundCeremony`, verifies Leaderboard Tower collapse/expand, Pace Mode cycling (`full_broadcast` → `quick_trace` → `solo_pace`), and valid controller focus on ceremony buttons.
