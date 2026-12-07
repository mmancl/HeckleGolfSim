# Virtual Career Mode ("Chasing Legends") — Master Architecture & Orchestrator Overview

> **Audience:** Human owner, Orchestrator, and every Implementation Agent (`WP-01` through `WP-06`).
> **Mandatory Reading Order:** Every agent **must read this file (`00_OVERVIEW.md`) and [`AGENTS.md`](../../AGENTS.md) first** before reading its own work-package spec (`01`–`06`). This document defines the locked-in owner decisions, shared data contracts, deterministic universe rules, dependency DAG, strict file-ownership matrix, Firebase `$10/month` budget guard compliance, controller/cross-platform mandates, and all 26 edge-case resolutions (`CH1`–`CH26`).

---

## 1. Product Vision & Core Requirements

| ID | Requirement | Primary Owner(s) |
|---|---|---|
| **CR1** | **3-Tier Career Pyramid:** Start in **Amateur Circuit** → earn invite to **Semi-Pro League** → earn promotion to **Pro Tour** (with Majors, Playoffs, Midway Cuts, Q-School, and Relegation/Card Retention stakes). | `WP-02` |
| **CR2** | **100% Pure Simulator Physics:** Zero artificial RPG stat buffs or equipment boosts. Real physical swings on the launch monitor drive all ball flight; progression is strictly **Points, World Rankings (OWGR), Rivals, Caddie Diagnostics, and Trophies/GOAT Legacy** (no virtual money or sponsor contracts). | All |
| **CR3** | **Creation-Time Skill Baseline Calibration:** Choose *High Handicap*, *Mid Handicap*, *Scratch*, or *Real PGA Tour* (or click **"Calibrate from My Stats"**) when creating a career so fictional AI scores and cut lines match the player's real golf game. | `WP-01`, `WP-03`, `WP-05` |
| **CR4** | **Real Predetermined Courses (Installed-First Default):** Never use `Airways`, `DragonFly`, or custom courses. Default to selecting valid real courses already downloaded in `user://courses/`, filling remaining slots from the **6,861 pre-cached real-world courses** (`res://Courses/CachedGeometry/*.json.gz` + `golf_courses.json`, zero 24h Overpass rate limit) with 1-click download/build in the Career Hub. | `WP-02`, `WP-05` |
| **CR5** | **Stop & Resume Anywhere:** Atomic checkpointing after every shot (`user://careers/<career_id>/active_round_<member_key>.json`) independent of `user://match_history` eviction—resume mid-hole, mid-round, or mid-tournament anytime. | `WP-01`, `WP-06` |
| **CR6** | **Multiple Careers + Async Multi-User Shared Careers (Local & Cloud):** Configure unlimited careers per user. Include other local profiles (`players_registry.json`) and/or remote app users (6-char Firestore Join Code). Nobody ever waits on anyone else; all participants see the exact same 180 fictional golfers & AI scores, and see each other's real scores update on leaderboards/standings while staying strictly inside the `$10/month` Firebase budget circuit breaker. | `WP-01`, `WP-04`, `WP-05` |
| **CR7** | **Rich Off-Course Hub:** 6 dedicated views—*Career Vault & Creation Wizard*, *Tour Central*, *Schedule & Standings*, *Rivals & Showdowns*, *Caddie & Swing Lab* (Highs, Lows, Struggles + 1-click drill launch into `TrainingArena`), and *Legacy Trophy Room ("Chasing Legends")*. | `WP-03`, `WP-05` |
| **CR8** | **In-Match Live TV Golf Broadcast:** Paired head-to-head with an AI contender/rival (or friend's Ghost Round) hitting shots with you (`ComputerPlayerAI`), switchable pace (*Full Broadcast / Quick Trace / Solo Pace*), staggered tee-wave live leaderboard & cut updates, Broadcast Stinger banners, `AnnouncerEngine` & `TensionManager` hooks, and Hole-18 Sudden-Death Playoffs. | `WP-03`, `WP-06` |

---

## 2. Work Packages & Execution Phases

| Doc | Package | Primary Scope | Owned Files | Phase |
|---|---|---|---|---|
| [`01`](01_UNIVERSE_ROSTER_AND_PERSISTENCE.md) | **WP-01: Universe, Roster & Persistence** | `CareerConstants`, cross-platform deterministic `CareerRNG`, 180-golfer generator, atomic `CareerStore`, `CareerManager` autoload API skeleton | `Utils/Career/career_constants.gd`, `Utils/Career/career_rng.gd`, `Utils/Career/career_golfer_generator.gd`, `Utils/Career/career_store.gd`, `Utils/Career/career_manager.gd`, `project.godot` (autoload entry), `tests/test_career_universe_and_store.gd` | **Phase 0** *(Immediate)* |
| [`02`](02_COURSES_SCHEDULES_AND_PROGRESSION.md) | **WP-02: Courses, Schedules & Progression** | `CareerCourseService` (installed-first + cached catalog + `OsmMapLoader` wrapper, never `Airways`/`DragonFly`/custom), `CareerSeasonEngine` (4/8/12 schedules, cuts, points, promotions, Q-School, Playoffs, OWGR, off-season AI movement) | `Utils/Career/career_course_service.gd`, `Utils/Career/career_season_engine.gd`, `tests/test_career_courses_and_progression.gd` | **Phase 1** *(Parallel)* |
| [`03`](03_FIELD_SIM_AI_PARTNER_AND_RIVALS.md) | **WP-03: Field Sim, AI Partner, Rivals & Caddie** | Skill-calibrated `CareerFieldSimulator` + staggered tee-wave clock, archetype upgrade to `ComputerPlayerAI`, 24 Named Rivals + dynamic rivalries, Trophy/GOAT Legacy engine, `CareerCaddieAnalytics` (Highs/Lows/Struggles → `TrainingRecommendationEngine`) | `Utils/Career/career_field_simulator.gd`, `Utils/Career/career_rivals_and_legacy.gd`, `Utils/Career/career_caddie_analytics.gd`, `Utils/computer_player_ai.gd`, `tests/test_career_field_ai_rivals_and_caddie.gd` | **Phase 1** *(Parallel)* |
| [`04`](04_SHARED_CAREER_CLOUD_AND_RULES.md) | **WP-04: Shared Career Sync & Cloud Rules** | `CareerSyncService` (local multi-profile + 6-char Firestore Join Code, async ghost round injection, non-retroactive promotion guarantee, `$10/mo` budget-safe sync), `firestore.rules` & `firestore.indexes.json` Career section + rules tests | `Utils/Career/career_sync_service.gd`, `firestore.rules`, `firestore.indexes.json`, `firebase/tests/test_career_rules.js`, `tests/test_career_shared_sync.gd` | **Phase 1** *(Parallel)* |
| [`05`](05_CAREER_HUB_UI_AND_MAIN_MENU.md) | **WP-05: Main Menu Tile & Career Hub UI** | 9-tile `3×3` Main Menu grid adding `CareerTile`, 6-screen `UI/CareerMode/*` Hub suite, Venue Prep modal, Golfer Bio modal, Caddie Lab → `TrainingArena` round-trip return hook | `UI/MainMenu/main_menu.tscn`, `UI/MainMenu/main_menu.gd`, `UI/CareerMode/*` *(excluding `Broadcast/`)*, `UI/TrainingMenu/training_menu.gd` *(return hook)*, `Courses/Training/training_arena.gd` *(return hook)*, `tests/test_career_hub_ui.gd` | **Phase 2** *(Parallel)* |
| [`06`](06_BROADCAST_MATCH_RUNTIME_AND_HUD.md) | **WP-06: Broadcast Match Runtime & HUD** | `CareerMatchController`, TV Leaderboard & Cut Bug, Featured Group Partner HUD + Pace Switcher + Skip, Broadcast Stingers, Hole-18 Sudden-Death Playoff, Post-Round Ceremony, additive hooks in `course_play.gd`, `MultiplayerManager.gd`, `TensionManager.gd`, `AnnouncerEngine.cs` | `Utils/Career/career_match_controller.gd`, `UI/CareerMode/Broadcast/*`, `Courses/CoursePlay/course_play.gd`, `Utils/MultiplayerManager.gd`, `Utils/TensionManager.gd`, `addons/announcer/AnnouncerEngine.cs`, `tests/test_career_broadcast_and_playoff.gd` | **Phase 2** *(Parallel)* |

### Dependency Graph

```mermaid
flowchart LR
    P01["WP-01: Universe, Roster & Store (Phase 0)"]
    P02["WP-02: Real Courses, Seasons & OWGR (Phase 1)"]
    P03["WP-03: Field Sim, AI Partner, Rivals & Caddie (Phase 1)"]
    P04["WP-04: Local + Cloud Shared Sync & Rules (Phase 1)"]
    P05["WP-05: Main Menu + 6-Screen Career Hub UI (Phase 2)"]
    P06["WP-06: TV Broadcast Runtime, HUD & Playoffs (Phase 2)"]
    INT["Phase 3: Final Wiring, Tests, Captures & Version Bump"]

    P01 --> P02
    P01 --> P03
    P01 --> P04
    P02 --> P05
    P03 --> P05
    P04 --> P05
    P02 --> P06
    P03 --> P06
    P04 -. "member ghost rounds" .-> P06
    P05 --> INT
    P06 --> INT
```

### Strict File-Conflict Rules (Zero Merge Collisions)
1. **`Utils/Career/career_manager.gd`:** Created by `WP-01` with complete public method signatures and signals delegating to sub-services (`course_service`, `season_engine`, `field_sim`, `rivals_engine`, `caddie_analytics`, `sync_service`, `match_controller`) via duck-typed lazy loading (`load("res://Utils/Career/...")` if `ResourceLoader.exists(...)`). Phase 1 & Phase 2 agents **do not edit `career_manager.gd`** during parallel execution; Phase 3 integration removes any fallback guards if needed.
2. **`UI/MainMenu/main_menu.tscn/.gd`:** Touched **only** by `WP-05`.
3. **`Courses/CoursePlay/course_play.gd` & `Utils/MultiplayerManager.gd`:** Touched **only** by `WP-06` with minimal, additive `is_career_round_active()` guards (< 60 lines total; all new logic lives in `career_match_controller.gd` and `career_broadcast_hud.gd`).
4. **`firestore.rules` & `firestore.indexes.json`:** Touched **only** by `WP-04` (appends Section 6 `/careers/{careerId}` without altering Sections 0–5).
5. **Version Bump & Release Notes:** Only the **final Phase 3 integration step** runs `scripts/tools/bump_version.ps1 -Minor` and finalizes `CHANGES_SINCE_LAST_RELEASE.md` so parallel branches never conflict on `project.godot` / `export_presets.cfg`.

---

## 3. System Architecture Diagram

```mermaid
flowchart TB
    subgraph Core["Career Core Engine (Utils/Career/*)"]
        CM["CareerManager (Autoload)"]
        RNG["CareerRNG (Deterministic SplitMix64)"]
        GEN["CareerGolferGenerator (180 Golfers + 24 Rivals)"]
        STORE["CareerStore (user://careers/<id>/)"]
        CS["CareerCourseService (Installed-First + CachedGeometry)"]
        SE["CareerSeasonEngine (4/8/12 Pyramid + Cuts + OWGR)"]
        FSIM["CareerFieldSimulator (Skill-Calibrated + Tee Waves)"]
        RIV["CareerRivalsAndLegacy (Rivals + Trophies + GOAT)"]
        CAD["CareerCaddieAnalytics (Highs/Lows + Leaks)"]
        SYNC["CareerSyncService (Local Multi-Profile + Firestore)"]
        CMC["CareerMatchController (Round Runtime + Playoffs)"]
    end

    subgraph Existing["Existing HeckleGolfSim Systems"]
        MM["MultiplayerManager"]
        CP["course_play.gd + ComputerPlayerAI"]
        OSM["OsmMapLoader.cs + CourseFingerprint"]
        TRAIN["TrainingRecommendationEngine + TrainingArena"]
        CLOUD["CloudAuth + FirestoreClient + $10 Budget Guard"]
        AV["AnnouncerEngine.cs + TensionManager.gd"]
    end

    CM --> RNG & GEN & STORE & CS & SE & FSIM & RIV & CAD & SYNC & CMC
    CS --> OSM
    CAD --> TRAIN
    SYNC --> CLOUD
    CMC --> MM & CP & AV
```

---

## 4. Finalized Owner Decisions (Immutable Across All Packages)

| ID | Decision | Rule for Agents |
|---|---|---|
| **CD1** | **100% Pure Simulator Physics** | Never alter `BallPhysics.cs`, `ball.gd`, carry, spin, or dispersion for the human golfer. |
| **CD2** | **Creation-Time Skill Baseline** | `skill_baseline` enum: `"high_handicap"`, `"mid_handicap"`, `"scratch"`, `"tour_pro"` (plus custom `baseline_offset_strokes: float` when using *"Calibrate from My Stats"*). Stored immutably in `career_meta.json`. |
| **CD3** | **Deterministic Async Shared Universe** | All 180 AI golfers, schedules (S2+ in cloud shared; S1 snapshotted), weather/pins, and AI hole scores come strictly from `CareerRNG.from_parts(universe_seed, ...)`. Zero AI data is ever written to Firestore. Human members never wait on each other; promotions/trophies are locked when earned and never retroactively revoked by a friend playing an earlier event later. |
| **CD4** | **Local + Cloud Multi-User Under `$10/mo` Budget** | Members are addressed by `member_key`: `"local:<profile_id>"` (same-device local profile) or `"cloud:<uid>"` (Firebase user). Cloud sync writes at most 1 compact document per member (`careers/{careerId}/members/{uid}`) on round save/finish and caches reads for 15 minutes; obeys `isCloudActive()` and `BudgetPausedBanner`. |
| **CD5** | **4 / 8 / 12 Tier Structure & Tour Rules** | Standard season = **4 Amateur (1 Rd, No Cut)**, **8 Semi-Pro (2 Rds, Top-30 & ties Cut)**, **12 Pro (2 Rds Regular / 4 Rds Majors, Top-36 & ties Cut)**. Wizard offers `season_length_preset` (`"short"`, `"standard"`, `"extended"`), `hole_length` (`"Full 18"`, `"Front 9"`, `"Back 9"`), and `allow_mulligans` (default `false`; forced `false` in Cloud Shared Careers). |
| **CD6** | **Points, Rankings, Rivals & Trophies Only** | Do **not** implement virtual money, purses, wallets, shops, or sponsor contracts. All standings, cards, and legacy milestones run on **Tour Points**, **OWGR Points**, **Rivalry Points**, and **Trophies / Legacy Score**. |
| **CD7** | **Real Courses Only (`Prefer Downloaded` Default ON)** | Exclude `airways`, `dragonfly`, `dragon_fly`, `is_custom == true`, `lat == 0 && lon == 0`, and corrupted courses everywhere in Career Mode. Default `prefer_downloaded_courses = true` picks valid installed courses in `user://courses/` first, then fills remaining slots exclusively from **pre-cached catalog courses** (`is_cached == true` in `golf_courses.json` / `res://Courses/CachedGeometry/`), avoiding the 24-hour live Overpass rate limit. |

---

## 5. Shared Data Identifiers & Canonical Conventions

1. **IDs & Keys:**
   - `career_id`: `"C_%s_%d"` (e.g., `"C_7K9P2M_1764530000"` for cloud-enabled careers, or `"CL_<uuid8>_<unix>"` for local-only careers).
   - `join_code`: 6 uppercase chars from `"ABCDEFGHJKMNPQRSTUVWXYZ23456789"` (no `0/O/1/I/L`, matching `OnlineSession` & `TournamentService`).
   - `universe_seed`: signed 64-bit integer (`int`, persisted as decimal string `"universe_seed_str"` in JSON/Firestore so IEEE-754 float64 JSON parsers never lose the bottom 11 bits! **Hole CH1**).
   - `member_key`: `"cloud:<firebase_uid>"` or `"local:<profile_id>"` (from `players_registry.json`).
   - `league_id`: `"amateur"` | `"semi_pro"` | `"pro"`.
   - `event_slot_id`: `"S%02d_%s_E%02d"` (e.g., `"S01_AM_E01"`, `"S01_SP_E04"`, `"S02_PRO_E09"`). Special qualifier IDs: `"S%02d_QSCHOOL_E01"`.
   - `ai_golfer_id`: `"AI_%03d"` (`"AI_001"` through `"AI_180"`).
   - `course_key`: `CourseFingerprint.inspect_course_config()` canonical key `"<slug>@<lat4>,<lon4>"`.
2. **Schema Versioning:**
   - Every local Career JSON and Firestore document carries `"schema_version": 1`.
3. **Reserved Autoload:**
   - `CareerManager="*res://Utils/Career/career_manager.gd"` in `project.godot` (appended right after `TournamentService`).

---

## 6. Firebase `$10/Month` Budget Math & Cost Proof

To guarantee Career Mode cannot push monthly Firebase usage near the `$9.50` circuit-breaker threshold (`docs/multiplayer/00_OVERVIEW.md` §10):

- **Zero AI Sync Overhead:** All 180 AI golfers, schedules, and hole-by-hole AI scores are computed locally from `universe_seed` → **0 reads / 0 writes**.
- **Document Footprint:**
  - `careers/{careerId}` (1 doc per Shared Career, ~6 KB): immutable rules, `universe_seed_str`, `join_code`, `season_1_courses` snapshot, member roster summary. Written **once** at creation (+1 field increment on join).
  - `careers/{careerId}/members/{uid}` (1 doc per human member, ~18–45 KB): current tier/season/rank, trophy count, and compact completed/in-progress round scorecards (`"S01_AM_E01": {"r": [[4,3,5,...]], "tot": 74, "par": 72, "pos": 6, "ts": ...}`). Kept under **200 KB** even after 15 full seasons (~180 events × ~110 bytes/event = ~20 KB!).
- **Read/Write Volume (100 Active Shared-Career Users Playing 12 Rounds/Month Each):**
  - Writes: 1,200 round saves × 1 doc write = **1,200 writes/month** (Firestore free tier = **600,000 writes/month** → **0.2% of free tier, `$0.00`**).
  - Reads: Hub open pull (15-min TTL cache, max ~4 members/career = 5 doc reads × 20 sessions × 100 users) = **10,000 reads/month** (Firestore free tier = **1,500,000 reads/month** → **0.6% of free tier, `$0.00`**).
- **Circuit-Breaker Resilience:** If `system/status.paused == true`, `CareerSyncService` queues dirty member updates locally in `user://careers/<career_id>/sync_dirty.json`, shows `BudgetPausedBanner` cleanly in the Career Hub, and lets the user **keep playing their Career rounds 100% offline/locally without interruption**, flushing automatically next month.

---

## 7. Mandatory Controller, Touch & Cross-Platform Standards (All UI in WP-05 & WP-06)

Every Career UI scene, tab, modal, and HUD overlay **must** follow the project-wide standards (`docs/multiplayer/00_OVERVIEW.md` §6–7):
1. **Explicit Controller Focus Graph:** Every interactive control sets `focus_mode = Control.FOCUS_ALL`, applies a high-visibility `3px` cyan/gold focus border (`ThemeManager`), and rebuilds `focus_neighbor_*` whenever tabs/lists refresh.
2. **Modal Focus Lock (`UIFocusGuard`):** Push/pop modal lock on `/root/UIFocusGuard` when opening modals (Create Career Wizard, Join Code, Golfer Bio, Venue Download, Post-Round Ceremony) and restore focus on close.
3. **`ui_cancel` Navigation:** Pressing B / Escape closes the topmost modal, returns from sub-views to Career Hub, or exits Career Hub to Main Menu (guarding `LineEdit` backspace).
4. **Virtual Keyboard & Touch Scrolling:** All `LineEdit` inputs (Career Name, 6-char Join Code) integrate with `/root/VirtualKeyboardManager`; all `ScrollContainer` nodes enable `follow_focus = true` and attach `TouchScrollHelper` (`Utils/touch_scroll_helper.gd`).
5. **Safe Area & Resolution Scaling:** Respect `ScreenOffsetManager` and test layout at `1728×972` (16:9 default), ultrawide, and mobile/tablet aspect ratios.
6. **Cross-Platform Pure GDScript:** Use exact case-sensitive `res://` and `user://` paths; handle `NOTIFICATION_APPLICATION_PAUSED` / `NOTIFICATION_WM_CLOSE_REQUEST` to flush active mid-round career checkpoints on Android, iOS, Windows, macOS, and Linux.

---

## 8. Master Catalog of Design Holes & Mandatory Fixes (`CH1`–`CH26`)

| ID | Edge Case / Design Hole | Mandatory Resolution | Owner |
|---|---|---|---|
| **CH1** | `JSON.stringify` / `JSON.parse_string` converts 64-bit `int` seeds to `float` (53-bit mantissa), causing different AI scores across languages/platforms! | Store `universe_seed` as decimal string `"universe_seed_str": "8492019482019482910"` in JSON/Firestore and parse via `int(str_val)` into `CareerRNG`. | `WP-01`, `WP-04` |
| **CH2** | Godot's built-in `RandomNumberGenerator.randfn()` / float math could drift across versions if stateful RNG call counts vary. | `CareerRNG` uses stateless 64-bit SplitMix64 hashing per `(universe_seed, domain_tag, season, event, round, entity_id, hole)` + Box-Muller with fixed integer-derived uniforms. Order of UI queries never affects results. | `WP-01`, `WP-03` |
| **CH3** | `user://match_history/` evicts unstarred matches after 50 files (`MultiplayerManager.gd` L56), which would delete a paused Career round! | Store active Career round checkpoints in `user://careers/<career_id>/active_round_<member_key>.json` via write-to-`.tmp` + `DirAccess.rename_absolute()` after **every shot**. | `WP-01`, `WP-06` |
| **CH4** | Force-closing the app right after hitting a ball OB/into water to "save-scum" a free replay in Career Mode. | Write pre-flight shot-committed flag on `LaunchMonitorManager.notify_shot_started` / `hit_computer_shot`, then overwrite with final resting state on `_on_ball_rest()`. Quitting mid-flight applies a 1-stroke lost-ball/re-hit penalty on resume unless `allow_mulligans == true`. | `WP-06` |
| **CH5** | `Airways` and `DragonFly` in `res://Courses/UserCourses` are fictional test scenes (`course_list.gd` L76 skips them). | `CareerCourseService` explicitly blacklists `airways`, `dragonfly`, `dragon_fly`, `is_custom == true`, and `(lat == 0.0 and lon == 0.0)`. | `WP-02` |
| **CH6** | Live OpenStreetMap Overpass downloads have a 24-hour cooldown (`osm_download_dialog.gd` L6: `RATE_LIMIT_COOLDOWN_SECONDS = 86400`), which would block downloading a season's courses! | Only select un-downloaded courses from `golf_courses.json` entries where `OsmMapLoader.IsCourseCached(name, lat, lon) == true` (`res://Courses/CachedGeometry/`, 6,861 courses). Cached courses have **zero rate limit** and build in seconds. | `WP-02` |
| **CH7** | Creator has Course X downloaded locally, so Season 1 picks Course X (`prefer_downloaded_courses = true`), while Cloud Joiner does not have Course X yet. | Season 1's resolved course list (`[{course_key, title, lat, lon, location, is_cached: true}]`) is snapshotted into `career_meta` (only installed courses that also exist in the cached catalog are eligible for Cloud Shared Careers so joiners can always download them rate-limit-free!). | `WP-02`, `WP-04` |
| **CH8** | In Season 2+ of a Cloud Shared Career, User A reaches Season 2 before User B; if User A picked from User A's local disk, User B wouldn't know Season 2's courses offline. | For Cloud Shared Careers, Season 2+ schedules are generated 100% deterministically from the canonical cached catalog (`universe_seed + season_num`). For Solo / Local-Only Careers, Season 2+ continues preferring newly downloaded local courses first! | `WP-02` |
| **CH9** | A cached course fails to generate or has != 18 usable holes (or < 9 holes in 9-hole mode). | Curate a verified tier-tagged whitelist + validate `hole_ids.size() >= required_holes` after `DownloadAndGenerateCourse`; if generation fails, deterministically fall back to `backup_course_key` pre-assigned on every event slot! | `WP-02` |
| **CH10** | User B completes Event 3 *weeks after* User A already finished Season 1 and got promoted to Semi-Pro. What if User B's score would have pushed User A from 15th to 16th? | **Non-Retroactive Promotion Guarantee:** Once a member finishes an event/season, their earned Tour Card, Promotion, Cut result, and Trophy are permanently locked. Late friend scores update historical leaderboard archives, H2H records, and OWGR, never revoking earned status. | `WP-02`, `WP-04` |
| **CH11** | In a Local Multi-Profile Career on one PC, Mike and Sarah are both members of Career `C1`. Do they play holes simultaneously in one match or independently? | **Independently** (per prompt: *"Neither will play together or wait on one another"*). An active member switcher in the Career Hub header lets Mike play his rounds on Tuesday and Sarah switch to her profile tab in `C1` on Thursday, seeing Mike's ghost scores on the leaderboard! | `WP-04`, `WP-05` |
| **CH12** | AI Playing Partner's shots in `course_play.gd` must NEVER pollute the human player's `player_club_stats.json`, `AchievementManager`, or `CloudSync`! | Mark AI partner & Ghost partner dictionaries with `"is_computer": true` and `"is_career_partner": true` (`MultiplayerManager` already skips `is_computer` for global club stats & achievements—verify in unit test!). | `WP-06` |
| **CH13** | Human golfer wants to speed up when short on time without waiting 15s per AI partner shot. | Live HUD toggle switches instantly between `FULL_BROADCAST` (real `hit_computer_shot` + `[Space]` to invoke `player.skip_to_rest()`), `QUICK_TRACE` (`RemoteShotReplayer` 1.8s arc), and `SOLO_PACE` (AI partner strokes computed instantly per hole). | `WP-06` |
| **CH14** | Missing the Midway Cut (e.g., finishing 34th in Semi-Pro after Round 2 when cut is Top 30 & ties). | End-of-Round-2 Ceremony clearly displays **"MISSED CUT (+4, Cut was +2)"**, simulates Rounds 3–4 for the surviving field so the tournament crowns an official winner and awards full points to survivors, awards `0` event points to the cut player, and advances to the next calendar week. | `WP-02`, `WP-06` |
| **CH15** | Exact tie on the Cut Line (e.g., 8 golfers tied at 28th–35th at `+1`). | Standard PGA rule: **Top N and Ties** (`rank <= cut_rank` where ties share the highest rank `28 <= 30`), so all tied golfers at `+1` make the weekend! | `WP-02` |
| **CH16** | Tie for **1st Place** at the end of the Final Round! | Triggers **Sudden-Death Playoff** on Hole 18 (looping 18 → 17 → 18 if still tied) against up to 2 tied AI/Ghost leaders! Stopping/resuming mid-playoff is also supported via `active_round`. | `WP-06` |
| **CH17** | Winning 3 Semi-Pro events mid-season ("Battlefield Promotion") or winning Amateur Championship ("Major Exemption"). | Immediately unlocks an interactive Promotion Banner in Tour Central: player can accept immediate mid-season promotion to Pro Tour (carrying scaled OWGR points) or finish the current Semi-Pro season first. Amateur Champ gets a special Major Invite slot injected into their calendar! | `WP-02`, `WP-05` |
| **CH18** | Tournament settings (gimmes, wind, tee color, mulligans) overriding the user's casual Range/CoursePlay settings permanently! | Follow `TournamentService` (`tournament_service.gd` L24–30): snapshot the user's `GlobalSettings` before launching a Career round and restore them unconditionally on round exit/completion/quit! | `WP-06` |
| **CH19** | Launching a recommended practice drill from **Career Hub → Caddie & Swing Lab** currently exits `TrainingArena` back to `TrainingMenu` / `MainMenu`, losing the user's place in Career Hub! | Pass `CareerManager.pending_hub_return_context = {"career_id": id, "tab": "caddie_lab"}`; `training_arena.gd` checks it on exit and routes directly back to `career_hub.tscn` on the Caddie Lab tab, refreshing post-drill readiness! | `WP-05` |
| **CH20** | 9-Hole Career Mode option vs 18-Hole AI Score Scaling. | When `hole_length` is `"Front 9"` or `"Back 9"`, `CareerFieldSimulator` simulates only those exact 9 holes (`hole_ids` subset) for all AI golfers too, so scores, pars, and cut lines are true 9-hole totals (e.g., Par 36)! | `WP-02`, `WP-03` |
| **CH21** | New player with 0 recorded matches clicks **"Calibrate from My Stats"** in the Career Creation Wizard. | If `< 18` recorded holes exist for that profile, gracefully inform the user and fall back to their profile's `skill_level` (`players_registry.json`) with a preview of expected winning/cut scores per tier. | `WP-03`, `WP-05` |
| **CH22** | Main Menu currently uses a `4×2` `GridContainer` (8 tiles). Adding a 9th tile (`CareerTile`) with `columns = 4` would leave an ugly orphan 1-tile 3rd row! | Change `TilesRow` to `columns = 3` (`3×3` balanced grid of 9 equal tiles) with adjusted vertical card minimum height (`128px`) so all 9 tiles fit `1728×972` and mobile screens cleanly without scrolling or clipping. | `WP-05` |
| **CH23** | Firestore document size growth over 10+ seasons of Career history. | Store detailed shot/hole stats locally in `user://careers/<career_id>/`; in Firestore `careers/{careerId}/members/{uid}`, store only compact hole-stroke arrays `[4,4,3,...]` for the **current season + previous 1 season** (for friend ghost pairing) plus season summary aggregates for older seasons (< 60 KB forever). | `WP-04` |
| **CH24** | Join code collisions when creating a Cloud Shared Career. | Query `careers` where `join_code == code` before `set_doc` (up to 5 retries), matching `TournamentService`, with 30-char unambiguous alphabet (`30^6 = 729M` combinations). | `WP-04` |
| **CH25** | Broadcast Stinger banners covering the aiming reticle or launch monitor data panel while the golfer is addressing the ball! | Position Top-Right TV Leaderboard compactly above the right margin (`collapsible` via `[Tab]` / HUD pill) and fire slide-in Broadcast Stingers **only** during post-shot rest, partner transitions, or tee-box intro—auto-dismissing immediately if the golfer aims or hits! | `WP-06` |
| **CH26** | Multi-year Career stagnation where the same AI golfer wins every single event forever. | Each season applies deterministic **Season Form (`-1.2` to `+1.2` strokes/rd)** and **Age Curve** (`19` → peak `27–33` → gradual decline `38+`, retirement at `45` replaced by generated rookies), keeping multi-decade careers fresh and unpredictable! | `WP-01`, `WP-03` |

---

## 9. Testing, Visual Verification & Completion Checklist (Phase 3)

Per [`AGENTS.md`](../../AGENTS.md):
1. **Targeted Headless Tests Only (Never Run Full Suite Unprompted):**
   - `powershell -ExecutionPolicy Bypass -File .\tests\run_tests.ps1 -TestName "career"`
   - Must pass all 6 new test suites (`test_career_universe_and_store`, `test_career_courses_and_progression`, `test_career_field_ai_rivals_and_caddie`, `test_career_shared_sync`, `test_career_hub_ui`, `test_career_broadcast_and_playoff`).
2. **Mandatory UI/UX Visual Capture Proof (`AGENTS.md` Rule):**
   - Capture Main Menu (`3×3` grid with `CareerTile`), Career Hub (*Tour Central*, *Standings*, *Rivals*, *Caddie & Swing Lab*, *Trophy Room*), and In-Match *TV Broadcast HUD + AI Partner* using `scripts/tools/capture_preview.ps1`.
   - After verification/approval or before commit, run `powershell -ExecutionPolicy Bypass -File .\scripts\tools\clean_captures.ps1`.
3. **Release Notes & Version Increment (`AGENTS.md` Rule):**
   - Append player-friendly Career Mode highlights to `CHANGES_SINCE_LAST_RELEASE.md` under `### New Features`.
   - Run `powershell -ExecutionPolicy Bypass -File .\scripts\tools\bump_version.ps1 -Minor` and report both `config/version` and Android `version/code`.
