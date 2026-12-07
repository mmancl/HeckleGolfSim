# Work Package 05 — Main Menu Career Tile & 6-Screen Career Hub UI Suite

> **Prerequisite:** Read [`00_OVERVIEW.md`](00_OVERVIEW.md) (especially §7 Controller & Cross-Platform Mandates) and `WP-01`..`WP-04` specs first.
> **Phase:** **Phase 2** (Runs in parallel with `WP-06`; depends on `WP-01`, `WP-02`, `WP-03`, `WP-04`).
> **Owns:**
> - `UI/MainMenu/main_menu.tscn` & `UI/MainMenu/main_menu.gd` *(9-tile `3×3` grid adding `CareerTile`)*
> - `UI/CareerMode/career_hub.tscn` & `UI/CareerMode/career_hub.gd`
> - `UI/CareerMode/career_vault_panel.gd` *(Multi-Career Selector + Create Career Wizard + Join by Code Modal)*
> - `UI/CareerMode/career_tour_central_tab.gd` *(Dashboard, Resume/Tee-Off Hero, Venue Download Progress, Cut/Promotion Bar, Tour Wire)*
> - `UI/CareerMode/career_schedule_standings_tab.gd` *(Season Calendar, Batch Venue Prep, Points Table, 180-Golfer OWGR, Golfer Scouting Bio Modal, Friends Status)*
> - `UI/CareerMode/career_rivals_tab.gd` *(Active Rival Clash Meter, 24 Tier Rivals Ladder, Emergent Rivals, H2H)*
> - `UI/CareerMode/career_caddie_lab_tab.gd` *(5-Pillar Tour Benchmark Bullet Gauges, Highs & Lows Wall, Pressure Split, Top 2 Struggles → 1-Click Training Launch)*
> - `UI/CareerMode/career_legacy_trophy_tab.gd` *("Chasing Legends" GOAT Ladder, Visual Trophy Case, Season Archive)*
> - `UI/TrainingMenu/training_menu.gd` & `Courses/Training/training_arena.gd` *(10-line `CareerManager.pending_hub_return_context` return-to-Career-Hub hook — **Hole CH19**)*
> - `tests/test_career_hub_ui.gd`
> **Must NOT Edit:** `Courses/CoursePlay/*`, `Utils/MultiplayerManager.gd`, `UI/CareerMode/Broadcast/*`.

---

## 1. Main Menu `3×3` Grid Upgrade (`UI/MainMenu/main_menu.tscn` & `.gd` — Hole CH22)

Currently `VerticalLayout/TilesRow` is a `GridContainer` with `columns = 4` (8 tiles). Adding `CareerTile` creates **9 tiles**:
1. Set `TilesRow.columns = 3` so all 9 tiles form a clean, symmetrical **3×3 grid**:
   - **Row 0:** `CoursesTile` | **`CareerTile`** *(NEW — Trophy/Tour crest artwork, label `"CAREER"`)* | `MultiplayerTile`
   - **Row 1:** `PracticeTile` | `RangeTile` | `MiniGamesTile`
   - **Row 2:** `HistoryTile` | `LeaderboardsTile` | `PlayersTile`
2. Set `custom_minimum_size = Vector2(160, 124)` on all 9 tile `PanelContainer`s so 3 rows + `20px` `v_separation` fit `1728×972` and mobile viewports with zero vertical overflow.
3. Update `_setup_focus_navigation()` in `main_menu.gd` to wire all 9 buttons (`3×3` left/right/up/down wrap + TopStrip buttons) and connect `_career_button.pressed` → `SceneManager.change_scene("res://UI/CareerMode/career_hub.tscn")`.

---

## 2. Career Hub Shell (`UI/CareerMode/career_hub.tscn` & `.gd`)

### 2.1 Top Header & Persistent Context Bar
- **Left:** `← Main Menu` button (`ui_cancel` shortcut when at top level) + **Career Vault Switcher Pill** (`"▾ Career: Road to the Grand Slam"` — opens `CareerVaultPanel` to switch between multiple careers or create/join a new one).
- **Center:** **Active Member Pill** (for Local Multi-Profile Shared Careers, e.g. `"Golfer: Mike ▾"` — lets local co-members switch cleanly between their independent timelines in the same Career Universe, **Hole CH11**) + **Current League Crest Badge** (*Amateur* Bronze / *Semi-Pro* Silver / *Pro Tour* Gold) + `Season X • OWGR #Y`.
- **Right:** Shared Career Invite Code pill (`"Code: 7K9P2M 📋"` or `"Invite Players"`) + `Sync / Refresh` button + `BudgetPausedBanner` (auto-shown only if `system/status.paused == true`).
- **Navigation Tab Bar (5 Tabs, Gamepad LB/RB or D-Pad navigable):**
  1. `Tour Central`
  2. `Schedule & Standings`
  3. `Rivals`
  4. `Caddie & Swing Lab`
  5. `Legacy & Trophies`

If `CareerManager.list_careers_for_local_user()` is empty on entry, open `CareerVaultPanel` directly in **First-Career Welcome Mode**.

---

## 3. Detailed Screen Specifications

### 3.1 Screen 0: `CareerVaultPanel` (Multi-Career Manager, Creation Wizard & Join Modal)
- **Saved Careers Grid:** Cards for every configured career showing Career Title, Active Member Avatar, League Badge, Season/Event, World Rank, Resumable Round chip (`"● Round 2 Hole 11 In Progress"`), Shared Members count, `Open`, and `Delete` (with confirmation dialog).
- **Create New Career Wizard:**
  1. **Career Name** (`LineEdit` + `VirtualKeyboardManager`, default `"<Player>'s Pro Journey"`).
  2. **Primary Golfer Profile** (`OptionButton` populated from `MultiplayerManager.get_registered_players()`).
  3. **Starting Tier:** `"Amateur Circuit (Recommended)"` vs `"Semi-Pro Q-School"`.
  4. **AI Skill Baseline (`CD2`):** Segmented selector (*High Handicap*, *Mid Handicap*, *Scratch*, *Real PGA Tour*) + **"⚡ Calibrate from My Stats"** button calling `CareerFieldSimulator.suggest_skill_baseline_from_profile(player_name)` and showing live preview text (e.g., *"Calibrated from 14 rounds (+11.2 avg): Amateur win ~ +6, Semi-Pro cut ~ +10, Pro win ~ E"*).
  5. **Course Selection Preference (`CD7`):** Toggle **"Prefer Already Downloaded Real Courses"** (Default `ON`, displaying count of eligible installed real courses found in `user://courses/`).
  6. **Tour Format & Rules (`CD5`):**
     - Season Length: *Short (3/5/8)* | **Standard (4/8/12)** | *Extended (6/12/18)*
     - Hole Length: **Full 18** | *Front 9* | *Back 9*
     - Regular / Major Rounds: **1 Rd Amateur, 2 Rds Regular, 4 Rds Majors** (customizable `1 / 2 / 4`)
     - Allow Mulligans: Default **`OFF`** (locked `OFF` when Cloud Shared is enabled)
     - Default AI Playing Partner Pace: **Full Broadcast** | *Quick Trace* | *Solo Pace*
  7. **Multi-User Options (`CD4`):**
     - Checkboxes to include additional **Local Profiles** on this simulator right away.
     - Toggle **"Enable Online Invite Code"** (creates cloud doc via `CareerSyncService` and displays the 6-char Join Code).
- **Join Shared Career Modal:** 6-char code `LineEdit` + `Paste` button + Local Golfer `OptionButton` → joins remote universe and opens Tour Central.

### 3.2 Screen 1: `CareerTourCentralTab` (Command Center)
- **Left Column (60% width) — Next Event / Resume Hero Card:**
  - Displays Event Title, Event Type badge (*MAJOR*, *SIGNATURE*, *PLAYOFF*, *REGULAR*), Course Name & Location, Par/Holes, Round Weather Forecast (Wind mph, Green Speed, Rain %), and Paired Partner preview (*"Paired with: Cole Maddox (Active Rival • #4)"*).
  - **Smart Venue Readiness Action (`CD7`):**
    - Checks `CareerCourseService.check_venue_installed(course_slot)`:
      - If **not yet downloaded** in `user://courses/`: Primary CTA reads **"⬇ Download & Prepare Venue (<Course Title>)"** with an inline progress bar + status label calling `CareerCourseService.download_and_prepare_venue(...)`.
      - If **venue ready** and **no active checkpoint**: Primary CTA reads **"🏌️ Tee Off — Round X"**.
      - If **`has_resumable_round() == true`**: Primary CTA highlights in gold **"▶ Resume Round X • Hole Y (Par Z) • Currently T6 (-3)"** (plus a secondary `"Abandon / Withdraw"` option with warning).
  - **Mid-Season Promotion / Exemption Banner (Hole CH17):** Appears dynamically when the player unlocks a 2-win Amateur / 3-win Semi-Pro **Battlefield Promotion**!
- **Right Column (40% width):**
  - **Season Status Thermometer ("Cut / Promotion Watch"):** Visual horizontal zone bar showing your exact Season Rank, Points total, and buffer/deficit to Auto-Promotion, Playoff Finale, or Card Loss/Relegation.
  - **Current Form & Quick Caddie Alert:** Hot 🔥 / Steady / Cold ❄️ badge (last 3 events) + 1-line top leak callout linking to Caddie Lab.
  - **Tour Wire Feed:** Scrollable card of 6–10 dynamic sports-desk headlines (recent winners, rival trash talk, broken records, Shared Career friend finishes).

### 3.3 Screen 2: `CareerScheduleStandingsTab`
- **Sub-view Switcher:**
  1. **Season Calendar:** Cards/rows for every predetermined event in the season showing Venue Readiness icon (`✓ Ready` / `⬇ Cached`), Winner/Your Finish for past events, and a **"⬇ Prepare All Remaining Season Venues"** batch button.
  2. **League Points Standings:** Full 40/60/80-row table (`follow_focus = true` + `TouchScrollHelper`) with color-coded left status bands:
     - 🟢 *Auto-Promotion / Playoff Lock* | 🟡 *Finale / Conditional Bubble* | ⚪ *Card Safe* | 🔴 *At Risk / Relegation Cut*.
     - Clicking/accepting any AI or Human row opens the **Golfer Scouting Bio Modal** (avatar, bio, archetype radar, career wins/majors, season finishes, H2H record vs. you, and a `"Set as Active Rival"` button if unlocked!).
  3. **World Golf Ranking (OWGR — All 180+ Golfers):** Global ranking across all 3 tiers.
  4. **Shared Career Friends Ledger:** Shows every human member's current Season, League, Event, OWGR, Wins, and head-to-head comparison.

### 3.4 Screen 3: `CareerRivalsTab`
- **Top Panel — Active Rivalry Showdown:** Split face-off banner (*You* vs. *Active Rival*) with the **0–100 Rivalry Clash Meter**, events remaining in clash (`e.g. Event 3 of 5`), Rival's Scouting Strengths & Exploitable Weakness, and pre-match quote.
- **Bottom Grid — Tier Rivals Ladder & Emergent Rivals:** 8 Tier Boss cards (showing Conquered `✓`, Active `⚔`, or Locked `🔒` up to Pro Boss #1 *Marcus Vance*), plus a Dynamic Rivals row for emergent AI or Shared Career friend rivalries.

### 3.5 Screen 4: `CareerCaddieLabTab` ("Highs, Lows & What You Struggle At")
- **5-Pillar Tour Benchmark Panel:** Uses `AnalyticsVisualWidgets.BulletGaugeBar` (`UI/ShotAnalysis/analytics_visual_widgets.gd`) to plot your Career Tournament **Driving FIR%**, **Approach GIR%**, **Wedge GIR%**, **Scrambling %**, and **Putts/GIR** directly against your current League's green target band!
- **Highs & Lows Split Cards:**
  - *Career Highs:* Lowest Round, Best Finish, Longest Birdie Streak, Cuts Streak, Longest Tournament Drive & Putt, Best Sunday Comeback.
  - *Lows & Pressure Leaks:* Closing-Stretch Pressure Split (`Holes 15–18` vs `Holes 1–14` colored green for clutch / red for choke), Par-3/4/5 scoring averages, Left/Right Tee Miss Bias bar, Blow-up (Double+) rate.
- **"Fix Your Struggle" Coaching Prescription Cards (Top 2 Leaks):**
  - Displays transparent evidence bullets from `CareerCaddieAnalytics` + recommended drill from `TrainingRecommendationEngine`.
  - **"🎯 Train This Skill Now →"** button sets `CareerManager.pending_hub_return_context = {"career_id": active_career_id, "member_key": active_member_key, "tab": "caddie_lab"}` and launches `Courses/Training/training_arena.tscn` pre-configured to that exact drill (**Hole CH19**)!
  - In `Courses/Training/training_arena.gd` (and `UI/TrainingMenu/training_menu.gd`), when exiting, if `not CareerManager.pending_hub_return_context.is_empty()`, route straight back to `res://UI/CareerMode/career_hub.tscn` and restore the `caddie_lab` tab!

### 3.6 Screen 5: `CareerLegacyTrophyTab` ("Chasing Legends")
- **Top Banner — GOAT Legacy Progress Bar:** Current Legacy Title (*Clubhouse Amateur* → *Immortal GOAT*), Career Pro Wins (`X / 82`), Major Championships (`X / 15`), Career Grand Slam (`4` Major crests lighting up individually as won), Weeks at World #1.
- **Visual Trophy Case:** Grid of earned trophies with custom vector/icon badges, metallic gold/silver/crystal `StyleBoxFlat` pedestals, Course, Season, and Winning Score engraving.
- **Season-by-Season Historical Archive & Record Book:** Expandable table of every completed season and tournament scorecard.

---

## 4. Unit & Controller Focus Tests (`tests/test_career_hub_ui.gd`)

Run with:
`powershell -ExecutionPolicy Bypass -File .\tests\run_tests.ps1 -TestName "career_hub_ui"`

Must verify:
1. **Main Menu `3×3` Grid & Career Tile:** Instantiates `main_menu.tscn`, verifies `TilesRow.columns == 3`, all 9 buttons exist with valid 4-way `focus_neighbor_*` paths, and pressing `CareerButton` targets `career_hub.tscn`.
2. **Creation Wizard & Multi-Career Switching:** Creates 2 careers via `CareerVaultPanel` (verifying *"Calibrate from My Stats"* fallback on empty profile and `prefer_downloaded_courses == true` default), switches between them, and verifies independent member switcher for 2 local profiles.
3. **5-Tab Rendering & Controller Focus Traversal:** Switches across all 5 Career Hub tabs, simulates D-pad focus movement, asserts `get_viewport().gui_get_focus_owner() != null`, and verifies Caddie Lab sets `pending_hub_return_context` cleanly (**Hole CH19**).
