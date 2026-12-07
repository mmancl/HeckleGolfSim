# UI-WP-06: In-Game HUD, Broadcast Match Bugs, Telemetry Dock & Scorecards

**Owner Paths:**
- `UI/data_panel.tscn`, `UI/data_panel.gd`
- `UI/range_ui.tscn`, `UI/range_ui.gd`
- `UI/ClubSelector/` (`club_selector.tscn/.gd`), `UI/club_indicator.gd`
- `UI/ReadyIndicator/ready_indicator_hud.gd`
- `UI/ShotAnalysis/` (`shot_analysis_window.gd`, `analytics_visual_widgets.gd` polish)
- `UI/practice_drill_hud.gd`
- `UI/AchievementPopup/` (`achievement_popup.tscn/.gd`)
- `UI/ScreenOffset/screen_offset_control.gd`
- `UI/CareerMode/Broadcast/career_broadcast_hud.gd`
- HUD/Scorecard construction sections inside `Courses/CoursePlay/course_play.gd` & `Courses/Training/training_arena.gd` *(coordinating cleanly — keep gameplay physics untouched)*

**Depends On:** `UI-WP-01`

---

## 1. Design Principle: Unobstructed 3D Vista + Crisp Broadcast Precision
During active Range or Course gameplay, the 3D course landscape is the star. The HUD MUST stay compact, pinned cleanly to screen perimeter safe-zones inside `ScreenOffsetManager` (`UH11`), never obscure the center tee/target sightline, never drop FPS below 60 on mobile (`UH13`), and never flicker horizontally when telemetry updates (`UH5`).

---

## 2. TrackMan / GSPro Telemetry Tiles & Range Dock (`UI/data_panel.*`, `UI/range_ui.*`)

### 2.1 `DataPanel` (`UI/data_panel.tscn/.gd`)
- **Strict Structural Compatibility (`UH14`):** Preserve internal child paths `$VBoxContainer/Label` and `$VBoxContainer/Data`, unit-switching methods, and dynamic shrink protection so existing scenes and tests continue working unmodified.
- **Visual Upgrade:**
  - Sleek dark Obsidian Glass card (`#0A121CE0`, `8px` radius, `1px` border `#94A3B826`).
  - **2px Color-Coded Top Accent Strip** grouped by metric domain:
    - Distance metrics (`Carry`, `Total`, `Apex`): **Fairway Emerald** (`#10B981`)
    - Speed/Launch metrics (`Ball Speed`, `Club Speed`, `Smash`, `Launch`): **Pro Cyan** (`#38BDF8`)
    - Spin/Dispersion metrics (`Back Spin`, `Side Spin`, `Spin Axis`, `Offline`, `Path`, `Face`): **Championship Gold** (`#F59E0B`)
  - `$VBoxContainer/Label`: `Plus Jakarta Sans` SemiBold `11px` uppercase tracked muted (`#94A3B8`).
  - `$VBoxContainer/Data`: `JetBrains Mono` Bold `24px–28px` pure crisp white (`#F8FAFC`) with smooth subtle highlight flash (`180ms` tint settle) when a new shot arrives.

### 2.2 `RangeUI` (`UI/range_ui.*`)
- Consolidate scattered top/bottom bars into a cohesive **Bottom Glass Telemetry Dock** (collapsible pill toggle for clean cinematic range view) + compact **Top-Left Range Header** (`UIShellHeader`-style Exit, Current Club badge, Session Shot Count pill, Quick Actions: Reset Target / Customize Stats / Clear Shots / Shot Analysis).

---

## 3. CoursePlay TV Broadcast Match Bugs, Minimap & Controls (`course_play.gd`, `career_broadcast_hud.gd`)

### 3.1 Top-Left: TV Broadcast Hole Bug, Next-Up Queue & 3D Overhead Minimap Stack (`UH17`)
Preserve **100%** of the top-left situational stack in `course_play.gd` (`hud_top_left_widget` + `_minimap_group`), restyled with cohesive Obsidian-Slate glass chrome:
- **Row 1 (Hole Bug Pill):** `[HOLE 07]` (Gold block `#F59E0B` text `#070C12` `Barlow Condensed` Bold) | `[PAR 4 • 418 YDS]` (`JetBrains Mono`) | `[HDCP 5]` muted pill.
- **Row 2 (Pin & Shot Distance Hero Pill):** Huge readable **`156 YDS`** (`JetBrains Mono` `26px`) + `TO PIN` micro-label + elevation delta pill (`▲ +12 FT` Crimson or `▼ -8 FT` Cyan with SVG elevation icon).
- **Row 3 (Golfer Score & Shots Chyron):** Active player Avatar (`hud_player_avatar_rect`), Badge (`hud_player_badge`), Name (`hud_player_name_lbl`), Overall Score (`hud_overall_score_lbl`), and Shots readout (`hud_shots_rtl`).
- **Row 4 (Multi-Player "Next Up" Turn & Distance Queue — `hud_distance_queue_panel`):** Whenever 2+ players (or AI partners/opponents) are active, preserve the stacked "Next Up" turn order & remaining distance panel directly beneath the active golfer chyron (`hud_distance_queue_vbox`), cleanly styled in translucent Obsidian-Slate with crisp Mono yardages.
- **Row 5 (3D Overhead Minimap & Green Distance Tracker — `_minimap_group`):** Positioned directly beneath `hud_top_left_widget` (`_update_minimap_group_position`), keeping BOTH widgets side by side:
  - **Overhead Minimap (`MinimapPanel`):** `284×333` translucent slate-framed 3D overhead viewport with click/hotkey smooth expand toggle (`500×500`), flag/ball overlay markers, zoom hint label, and automatic teebox/non-green zoom updates.
  - **Green Distance Tracker (`DistanceTrackerPanel`):** Sleek adjacent vertical glass pod displaying **`BACK` / `PIN` / `FRONT`** green yardages in bold `JetBrains Mono`.

### 3.2 Top-Right: Wind & Lie Compass + `CareerBroadcastHUD` Alignment (`UH15`)
- **Explicit Vertical Stack Alignment:** Top-right hosts:
  1. **Compact Wind & Conditions Pill (`~56px` tall):** Smooth vector `wind_arrow` SVG rotated smoothly to live wind direction + Speed in `Mono` (`9 MPH`) + Green Speed (`STIMP 11.5`) when near green.
  2. **`CareerBroadcastHUD` Ticker Pod (immediately `8px` below Wind Pill when in Career Mode):** Clean slate-glass broadcast card (`Cut Line`, `Projected FedEx Rank`, `Rival Watch` split badge — e.g. `VS VANCE: +1 UP`). Zero overlap guaranteed (`UH15`).

### 3.3 Bottom-Left: Club, Lie & Launch Monitor Ready Pod
- **Club Indicator Pill (`UI/club_indicator.gd`):** Clean interactive card showing selected Club (`7 IRON` in `Barlow Condensed`), Typical Stock Yardage (`162 YDS`), **Lie Penalty Badge** (`FAIRWAY 100%` Emerald, `ROUGH 85%` Amber, `BUNKER 72%` Gold), and click/hotkey hint to open `ClubSelector`.
- **Ready Indicator (`UI/ReadyIndicator/ready_indicator_hud.gd`):** Compact animated SVG radar pulse + crisp state pill (`READY TO HIT` Emerald pulse, `BALL FLIGHT` Cyan, `SEARCHING` Amber). Never giant jarring text overlays.

### 3.4 Bottom-Right: Collapsible Quick Action Dock
- Clean floating glass toolbar (`44x44` hit targets with `UIIcons` vector glyphs + brief tooltips/labels):
  - `Aim / Flyover Cam`, `Reset Aim`, `Scorecard`, `Mulligan` (if enabled), `Practice Settings / Menu`.
  - Can collapse to a single compact `MENU` button on small mobile viewports (`<900px`).

### 3.5 `ClubSelector` (`UI/ClubSelector/`)
- Upgrade into a sleek horizontal/grid **Glass Bag Drawer** docked cleanly near bottom-left/center: shows all clubs grouped logically (`Woods`, `Irons`, `Wedges`, `Putter`), with each club chip displaying Name + Avg Carry (`Mono`) + Emerald active ring + full D-pad/controller Left/Right selection.

---

## 4. In-Game Broadcast Scorecard & Pause Menu (`course_play.gd`)
- **Hidden by Default During Play (`UH17`):** `hud_scorecard.visible = false` during active address and ball flight—it NEVER remains permanently overlaid on the live 3D course viewport.
- **On-Demand & End-of-Hole Overlay:** Pressing the Scorecard button/hotkey or finishing a hole opens the upgraded `hud_scorecard` modal (`UIFocusGuard` locked):
  - **Preserved Scorecard Controls:** Retain `All` view tab (`_scorecard_view_tab`), clickable hole cells (`_scorecard_selected_hole_index`), between-hole auto-advance countdown timer + Pause timer button (`_scorecard_countdown_container`, `_scorecard_pause_btn`), Add/Manage Players section, and Round Settings toggle (`_scorecard_settings_btn`).
  - **Authentic Golf TV Scorecard Table:**
    - Header rows (`HOLE`, `PAR`, `HDCP`, `YARDS`) in dark recessed `#0A1019` with `Mono` digits.
    - One highlight row per player (`Avatar`, `Name`, `OUT`, `IN`, `TOT`, `TO PAR` `-4` / `E` / `+2`).
    - Authentic geometric vector/custom-drawn golf score shapes around each hole score (Double Gold circle Eagle+, Gold circle Birdie, bare Par, Slate square Bogey, Double Crimson square Double+ — `UH4`).
  - **Pause / Round Actions Footer:** `RESUME ROUND`, `RESTART HOLE`, `ROUND SETTINGS`, `SAVE & EXIT TO MENU` (confirm via `UIModalFrame.confirm` if mid-round).

---

## 5. Shot Analysis Window, Practice Drill HUD & Achievement Toast
- **`ShotAnalysisWindow` & `AnalyticsVisualWidgets` (`UI/ShotAnalysis/`):**
  - Replace fallback bitmap font calls (`ThemeDB.fallback_font`) inside `analytics_visual_widgets.gd` with `ThemeManager.get_mono_font()` and `ThemeManager.get_ui_font()`.
  - Restyle `BulletGaugeBar` and `DPlaneMatrixChart` with Obsidian Slate wells (`#0A1019`), smooth Emerald optimal target zones, Cyan strike markers, and clean anti-aliased grid hairlines.
- **`PracticeDrillHUD` (`UI/practice_drill_hud.gd`):**
  - Clean broadcast target progress bar at top (`SHOT 4 / 10`), Dispersion Radius / Points score in `Mono` Gold, and live Shot Feedback banner (`PROXIMITY: 6.4 FT  •  +92 PTS`).
- **`AchievementPopup` (`UI/AchievementPopup/`):**
  - Slide-down Championship Gold trophy banner (`UIIcons` `trophy` SVG + Gold shimmer rim) matching `UIToast` choreography — slides in cleanly at top-center, holds `3.5s`, fades up with zero input blocking.
- **`TrainingArena` (`Courses/Training/training_arena.gd`):**
  - Apply the same HUD safe-zone anchors, `DataPanel` v2 styling, and clean top-left Exit/Reset pill bar.
