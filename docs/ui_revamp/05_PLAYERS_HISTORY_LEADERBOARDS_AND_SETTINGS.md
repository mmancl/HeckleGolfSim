# UI-WP-05: Players Locker Room, History Archive, Leaderboards & Settings

**Owner Paths:**
- `UI/PlayersMenu/` (`players_menu.tscn/.gd`, `link_guest_modal.tscn/.gd`, `approvals_modal.tscn/.gd`)
- `UI/HistoryMenu/` (`history_menu.tscn/.gd`)
- `UI/Leaderboards/` (`leaderboards_menu.tscn/.gd`)
- `UI/Settings/RangeSettings/` (`range_settings.tscn/.gd` and any sub-tab partials under `UI/Settings/`)
- `UI/stats_customization_modal.tscn`, `UI/stats_customization_modal.gd`

**Depends On:** `UI-WP-01`

---

## 1. Players Locker Room (`UI/PlayersMenu/`)

### Before (Current State)
- `players_menu.gd` builds raw `PanelContainer`/`VBoxContainer`/`LineEdit` widgets and relies on 5 separate stock Godot `ConfirmationDialog`/`AcceptDialog` popups (`delete_confirm_dialog`, `clear_confirm_dialog`, `avatar_picker_dialog`, `edit_profile_dialog`, `create_profile_dialog`) — causing jarring native window chrome inside a full-screen simulator (`UH2`).

### After ("Player Profile Locker Room" — 100% Functional Parity `UH17`)
1. **Eliminate ALL Stock Dialogs (`UH2`):** Replace `delete_confirm_dialog`, `clear_confirm_dialog`, `clear_club_confirm_dialog`, `alert_dialog`, `avatar_picker_dialog`, `edit_profile_dialog`, `create_profile_dialog`, and `primary_confirm_dialog` with sleek custom `UIModalFrame` cards (`UIFocusGuard` + `VirtualKeyboardManager` compliant):
   - **Create / Edit Profile `UIModalFrame` Modals:** Preserve **every** existing profile field with clean visual controls:
     - Live large Avatar preview + interactive Avatar Picker grid (`avatar_1..10.svg`, Emerald active border)
     - Golfer Name input + Optional **Email** input (`VirtualKeyboardManager`)
     - **Preferred Tee** visual swatches (`Blue`, `Red`, `White`, `Black`, `Gold`)
     - **Skill Level** selector (`Mid Handicap 10–19 HCP`, `Scratch / Low 0–9 HCP`, `High Handicap 20+ HCP`, `Tour Professional +HCP`)
     - **Dexterity / Handedness** segmented pill (`Right-Handed` / `Left-Handed`)
     - **Ball Alignment** selector (`MultiplayerManager.AVAILABLE_BALL_GRAPHICS`) with live `_create_ball_preview_icon` preview
     - **Ball Type** selector (`MultiplayerManager.AVAILABLE_BALL_TYPES` / `BallTypePhysics`) with live visual preview
   - **Delete / Clear / Primary Profile Confirmations:** Use `UIModalFrame.confirm(...)` (Crimson warning accent for destructive deletes/stat resets).
2. **Master-Detail Split Layout:**
   - **Top Cloud Account & Linking Bar:** Preserve `CloudStatusLabel`, `Account`, `Approvals` (`ApprovalsModal`), `Sync Now`, `Sign In`, and `BudgetPausedBanner` (restyled cleanly in header/toolbar).
   - **Left Roster Column (~34%):** Scrollable Player Roster Cards showing Avatar circle, Name (`Barlow Condensed` `20px`), Handicap/Skill pill, Primary Cloud Crown/Star badge, Cloud Linked SVG badge (`globe`), `ACTIVE` Emerald border on selected golfer, plus fixed top `+ NEW GOLFER` primary button.
   - **Right Locker Inspector (~66%) Preserving All 6 Existing Tabs (`TabContainer` styled via Broadcast Tab Chrome — Zero Consolidation):**
     - Header Strip: Large Avatar, Golfer Name, **Set/Unset Primary Cloud Profile** button (`PrimaryProfileBtn`), **Cloud Link / Guest Link** controls (`CloudLinkSection` -> `LinkGuestModal`), and **`Edit Profile`** button.
     - **Tab 1 — `Overview & Records`:**
       - **Full 6-Field Player Details Card (`UIIcons` vector icons, zero emojis):** `Email`, `Preferred Tee` (color-coded), `Skill Level`, `Dexterity`, `Ball Alignment`, and `Ball Type` alongside complete Career/Match KPI tiles (`Total Matches Played`, scoring stats, etc.) plus Clear Stats & Delete Golfer actions.
     - **Tab 2 — `Club Distances & Shot History` (`_build_club_distances_tab`):**
       - Per-club carry/total/speed/dispersion table/cards, `show_only_active_clubs` filter toggle, and per-club Clear History action (`UIModalFrame.confirm`).
     - **Tab 3 — `Build Your Bag` (`_build_bag_tab`):**
       - Interactive **14-Club Bag Matrix** organized by `CLUB_CATEGORIES` showing average carry in `Mono`, dispersion indicator, and bag-inclusion toggles.
     - **Tab 4 — `Achievements` (`ach_vbox`):**
       - Unlocked Gold Trophy cards & locked slate progress cards for all player achievements.
     - **Tab 5 — `Swing & Delivery Tendencies` (`swing_vbox`):**
       - `ClubDeliveryVisuals` delivery path/face charts and clickable issue diagnostic modal (`_show_issue_detail_modal` inside `UIModalFrame`).
     - **Tab 6 — `Improvement Trends & Active Focus` (`trends_vbox`):**
       - `_build_improvement_trends_tab` progression charts and active practice focus tracking.

---

## 2. Scorecard & Session History Archive (`UI/HistoryMenu/`)
- **Atmosphere:** Full-color `history_color.jpg` blurred/scrimmed subtly behind `UIShellHeader` + split Master-Detail view.
- **Filter Strip:** `UITabPills` (`All Sessions` | `Course Rounds` | `Driving Range` | `Minigames`) + Player filter dropdown + Date/Search filter.
- **Left Session Feed Cards:** Each past session renders as a compact scannable card: Mode SVG icon badge, Course or Drill Title, Date stamp, Hero Metric on right (`71 (-1)` in `Mono` Gold/Emerald, or `48 SHOTS` for Range).
- **Right Detail Canvas (Interactive Broadcast Scorecard & Shot Table):**
  - For **Course Rounds:** Authentic golf **Hole-by-Hole Scorecard Grid** (`H1-9`, `OUT`, `H10-18`, `IN`, `TOT`) with real geometric golf scoring symbols drawn cleanly (`UH4` zero-emoji):
    - **Albatross / Eagle:** Double Gold circle around score
    - **Birdie:** Single Gold/Emerald circle
    - **Par:** Clean unboxed Mono numeral
    - **Bogey:** Single Slate/Amber square
    - **Double Bogey+:** Double Crimson square
  - For **Driving Range / Practice:** Summary club dispersion & average telemetry strip (`Ball Speed`, `Carry`, `Total`, `Spin`) + Export CSV / Replay / Delete (`UIModalFrame.confirm`) buttons.

---

## 3. Global & Local Leaderboards (`UI/Leaderboards/`)
- **Mode Switcher:** `UITabPills` (`Course Records` | `Minigames` | `Skill Drills`) + Scope toggle (`Global Cloud` vs `Local Sim`) + Course selector.
- **Championship Top-3 Podium Hero Strip:** Top 3 scores showcased in three elevated Podium Cards above the main table:
  - `#1` Center/Left elevated Gold Crown card (`avatar`, golfer name, huge `Barlow Condensed` `-14` / `68`, course/date badge).
  - `#2` Silver `#94A3B8` rim card, `#3` Bronze `#CD7F32` rim card.
- **Remaining Ranks Table (`#4+`):** Crisp zebra-striped slate rows with right-aligned `JetBrains Mono` scores, highlighted Emerald glow if the current active golfer is in the list, and smooth scroll via `TouchScrollHelper`.

---

## 4. Modern Settings Hub & Stats Customization (`UI/Settings/RangeSettings/`, `UI/stats_customization_modal.*`)

### 4.1 Settings Hub (`range_settings.tscn/.gd`)
Replace plain boxy tabs over static backdrop with a modern **Left Sidebar Navigation + Clean Setting Card Groups**:
- **Left Category Rail (`240px` desktop, top horizontal `UITabPills` on `<900px` mobile):**
  - `Launch Monitor & Hardware` (`radar_wifi` icon)
  - `Graphics & Projector` (`eye` icon)
  - `Audio & Commentary` (`volume_on` icon)
  - `Units, HUD & Telemetry` (`chart_bars` icon)
  - `Gameplay & Assists` (`golf_ball` icon)
  - `Developer / Diagnostics` (`settings` icon — collapsible/muted if flagged)
- **Right Content Cards:**
  - Group related controls inside distinct titled `SectionCard` containers (`#131F2E`, `12px` radius, `1px` border) with generous row spacing (`52px` min row height).
  - Each setting row: Left Title (`Plus Jakarta Sans` SemiBold) + brief helper subtitle (`COLOR_TEXT_MUTED`) | Right sleek control (`Toggle Switch`, custom `ThemeManager` slider with live `JetBrains Mono` value pill on right, or segmented choice buttons).
  - Dedicated footer or subtle top-right `RESET TO DEFAULTS` (using `UIModalFrame.confirm`) and instant/explicit `SAVE & APPLY` Emerald confirmation pill with `UIToast`.

### 4.2 `StatsCustomizationModal` (`UI/stats_customization_modal.*`)
- Wrap inside `UIModalFrame`: Clean toggleable **Telemetry Metric Chip Grid** (`Carry`, `Total`, `Ball Speed`, `Club Speed`, `Smash Factor`, `Launch Angle`, `Back Spin`, `Side Spin`, `Spin Axis`, `Apex`, `Descent`, `Offline`, `Path`, `Face Angle`, `AoA`, `Dynamic Loft`).
- Visual live **Preview Strip** at bottom showing how active `DataPanel` tiles will look once enabled, plus quick presets (`Pro Tour`, `Basic Sim`, `Club Fitter`).
