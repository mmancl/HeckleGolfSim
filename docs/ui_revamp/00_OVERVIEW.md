# HeckleGolfSim Full-Game UI/UX Overhaul — Master Architecture & Overview

## 1. Visual Diagnosis: Why the Current UI Feels Dated
An inspection across `UI/` and `Courses/` reveals five structural root causes making the interface feel flat and utilitarian despite rich underlying mechanics:
1. **Zero Custom Typography:** There are `0` bundled `.ttf`/`.otf`/`.woff` files under `assets/`. Every screen renders in Godot's generic fallback bitmap/sans font, flattening hierarchy between hero headlines, telemetry numbers, and metadata.
2. **Desaturated, Repetitive Backdrops:** Almost every menu (`MainMenu`, `CoursePlaySetup`, `MultiplayerMenu`, `PlayersMenu`, `CareerHub`) stacks dark flat `StyleBoxFlat` panels directly over grayscale `cabo_openfairway_bnw.png` or `beautiful_green_bnw.png`, eliminating atmosphere and depth.
3. **Raw Desktop Utility Widgets:** Screens rely on stock Godot `ItemList` lists, raw `ConfirmationDialog`/`AcceptDialog` popups, plain `TabBar` strips, and unstyled scroll regions that read like internal engine tools rather than a modern sports broadcast or launch-monitor product.
4. **Inconsistent OS Emoji Iconography:** Status indicators, trophies, wind, clubs, and actions depend on Unicode emojis (`🏌️`, `⚡`, `🎯`, `🏆`, `⚔`) that render unevenly or fail completely across Windows, macOS, Android, iOS, and Linux font fallbacks.
5. **Missing Elevation, Polish & Choreography:** Panels lack multi-stop gradients, subtle rim highlights, drop shadows, glass/vignette layering, or tweened hover/press/tab feedback (`UIMotion`). Telemetry numbers use variable-width glyphs that jitter horizontally when live values update.

---

## 2. Target Visual Identity: "Modern Sports Broadcast & Pro Sim"
The unified aesthetic blends **PGA Tour 2K / TV Sports Broadcast** atmosphere with **TrackMan / GSPro Pro-Sim** telemetry clarity:
- **Rich Full-Color Photography + Atmospheric Vignettes:** Warm course photography (`airways_small.png`, `practice_color.png`, `history_color.jpg`, `players_color.png`, `minigames_color.png`, `putting.jpg`, `chipping.jpg`, plus bespoke course/biome hero cards) tinted through dark slate linear vignettes (`#070D14` -> transparent -> `#0A121C`) so imagery breathes without harming text legibility.
- **Layered Slate Glass Surfaces:** Deep obsidian-slate foundations (`#080E16`), elevated card slate (`#111C2B`), hover lift slate (`#18273B`), crisp 1px hairline rim borders (`rgba(148, 163, 184, 0.16)`), and subtle top-edge light bevels instead of chunky borders.
- **Broadcast Accent Palette:**
  - **Fairway Emerald (`#10B981` / `#059669`):** Primary CTAs, ready/connected launch monitor LEDs, active progress fills, Tour Card clearance.
  - **Championship Gold (`#F59E0B` / `#FBBF24`):** Majors, FedEx/Tour rankings, Birdies/Eagles, trophies, rivalries, featured badges.
  - **Pro Telemetry Cyan (`#38BDF8` / `#0EA5E9`):** Ball speed, launch/spin gauges, wind vectors, online/multiplayer accents, focus rings.
  - **Broadcast Crimson (`#EF4444`):** Rival head-to-head tension, hazard/bogey+ warnings, destructive confirmations, disconnect states.
- **3-Tier Bundled Open-License Font Stack (`assets/fonts/`):**
  1. **Display (`Barlow Condensed` SemiBold/Bold/ExtraBold):** All-caps or tight-tracked titles, event posters, match bugs, course names, large round banners.
  2. **UI Sans (`Plus Jakarta Sans` Regular/Medium/SemiBold/Bold):** Clean readable body copy, buttons, tabs, settings labels, tooltips.
  3. **Telemetry Mono (`JetBrains Mono` Medium/Bold + `tabular-nums`):** Launch monitor readouts, yardages, Strokes Gained, OWGR decimals, par/scorecard cells, clock/hole numbers so digits never shift horizontally.
- **Zero-Emoji Rule:** All interactive controls, HUD pills, tabs, badges, and status chips replace Unicode emojis with crisp vector SVG assets served through a unified `UIIcons` registry (`assets/icons/ui/`).

---

## 3. Work Packages & Dependency Architecture

| ID | Spec Document | Scope | Primary Owner Paths | Depends On |
| :--- | :--- | :--- | :--- | :--- |
| **UI-WP-01** | [01_DESIGN_SYSTEM_FONTS_AND_COMPONENTS.md](./01_DESIGN_SYSTEM_FONTS_AND_COMPONENTS.md) | Bundled fonts, vector SVG icon registry, `ThemeManager` v2, glass/gradient styles, `UIMotion`, `UIShellHeader`, `UIHeroBannerCard`, `UIModalFrame`, `UIToast`, `tests/test_ui_design_system.gd` | `assets/fonts/`, `assets/icons/ui/`, `UI/theme/`, `UI/Components/` | None (Foundation) |
| **UI-WP-02** | [02_MAIN_MENU_AND_NAVIGATION_SHELL.md](./02_MAIN_MENU_AND_NAVIGATION_SHELL.md) | Hero Bento 3x3 Main Menu, Floating Glass Header + LM Status Pill + Golfer Pill, global modal refreshes (`AccountModal`, `LaunchMonitorConnectModal`, `CreditsModal`, `BatteryWarningModal`, `SessionPopUp`) | `UI/MainMenu/`, `UI/Account/account_modal.*`, `UI/LaunchMonitorConnectModal/`, `UI/CreditsModal/`, `UI/BatteryWarningModal/`, `UI/SessionPopUp/` | `UI-WP-01` |
| **UI-WP-03** | [03_CAREER_HUB_AND_BROADCAST_PRESENTATION.md](./03_CAREER_HUB_AND_BROADCAST_PRESENTATION.md) | Career Hub frame, Passport Vault + Visual Wizard, Magazine Tour Central poster, Broadcast Schedule/Standings + Scouting Radar, Split Rivals showdown, Caddie Lab cards, Trophy Pedestals + Legacy Grand Slam wall, Post-Round Ceremony | `UI/CareerMode/` (excluding `Broadcast/career_broadcast_hud.gd` owned by UI-WP-06 or coordinated cleanly) | `UI-WP-01` |
| **UI-WP-04** | [04_COURSE_SETUP_MULTIPLAYER_AND_TRAINING_MENUS.md](./04_COURSE_SETUP_MULTIPLAYER_AND_TRAINING_MENUS.md) | 2-Column Course Setup & Course Selector (eliminating raw `ItemList`), Tee Swatches, Match Mode cards, Course Preview & OSM Download dialogs, Custom Course Creator, Multiplayer Lobby/Tournaments, Training Academy & Minigames | `Courses/CoursePlay/course_play_setup.*`, `Courses/CourseSelector/`, `Courses/OsmDownloadDialog/`, `Courses/Minigames/minigames_menu.*`, `Courses/Minigames/minigame_player_modal.*`, `UI/CoursePreviewDialog/`, `UI/CustomCourseCreator/`, `UI/OnlineMultiplayer/`, `UI/TrainingMenu/` | `UI-WP-01` |
| **UI-WP-05** | [05_PLAYERS_HISTORY_LEADERBOARDS_AND_SETTINGS.md](./05_PLAYERS_HISTORY_LEADERBOARDS_AND_SETTINGS.md) | Golfer Locker Room + Bag/Analytics tabs (`PlayersMenu` + `LinkGuestModal` + `ApprovalsModal` replacing all raw `AcceptDialog`/`ConfirmationDialog`), Scorecard History Archive, Top-3 Podium Leaderboards, Modern Sidebar Settings Hub & Stats Customization Modal | `UI/PlayersMenu/`, `UI/HistoryMenu/`, `UI/Leaderboards/`, `UI/Settings/`, `UI/stats_customization_modal.*` | `UI-WP-01` |
| **UI-WP-06** | [06_IN_GAME_HUD_TELEMETRY_AND_SCORECARDS.md](./06_IN_GAME_HUD_TELEMETRY_AND_SCORECARDS.md) | TrackMan/GSPro `DataPanel` & Range Telemetry Dock, CoursePlay TV Broadcast Hole Bug & Wind/Elevation Pill + `CareerBroadcastHUD` harmony, Club/Lie Badge + `ClubSelector`, Collapsible Quick Action Dock, Golf Symbol Scorecard Grid, Shot Analysis & Practice Drill HUD, Achievement Toast | `UI/data_panel.*`, `UI/range_ui.*`, `UI/ClubSelector/`, `UI/club_indicator.*`, `UI/ReadyIndicator/`, `UI/ShotAnalysis/`, `UI/practice_drill_hud.*`, `UI/AchievementPopup/`, `UI/ScreenOffset/`, `UI/CareerMode/Broadcast/career_broadcast_hud.gd`, HUD-building parts of `Courses/CoursePlay/course_play.gd` & `Courses/Training/training_arena.gd` | `UI-WP-01` |

```mermaid
flowchart TD
    WP1["UI-WP-01: Design System, Fonts, Icons, Motion & Base Components"]
    WP2["UI-WP-02: Main Menu & Global Shell Modals"]
    WP3["UI-WP-03: Career Hub & Post-Round Ceremony"]
    WP4["UI-WP-04: Course Setup, Multiplayer & Training"]
    WP5["UI-WP-05: Players, History, Leaderboards & Settings"]
    WP6["UI-WP-06: In-Game HUD, Broadcast Bugs & Scorecards"]
    INT["Final Integration: Visual Verification (1728x972 + Mobile), Targeted Tests, Release Notes & Minor Bump"]

    WP1 --> WP2
    WP1 --> WP3
    WP1 --> WP4
    WP1 --> WP5
    WP1 --> WP6

    WP2 --> INT
    WP3 --> INT
    WP4 --> INT
    WP5 --> INT
    WP6 --> INT
```

---

## 4. Strict File-Ownership Matrix & Conflict Prevention
To enable parallel execution across `UI-WP-02`..`UI-WP-06` after `UI-WP-01` lands:
1. **Shared Infrastructure Lock (`UI-WP-01`):** `UI/theme/theme_manager.gd`, `UI/Components/*`, `assets/fonts/*`, and `assets/icons/ui/*` are finalized during `UI-WP-01`. Downstream packages (`UI-WP-02`..`UI-WP-06`) **consume** `ThemeManager`, `UIMotion`, `UIIcons`, `UIModalFrame`, `UIShellHeader`, `UIHeroBannerCard`, and `UIToast` without editing `UI/theme/` or `UI/Components/`. If a downstream package identifies a missing shared token/icon, add it cleanly at a handoff checkpoint rather than editing `theme_manager.gd` simultaneously.
2. **`BudgetPausedBanner` (`UI/Account/budget_paused_banner.*`):** Restyled once in `UI-WP-01` so both `UI-WP-02` (`AccountModal`) and `UI-WP-04` (`MultiplayerMenu`) inherit the upgraded look with zero merge conflict.
3. **`CareerBroadcastHUD` vs `CareerHub` Split:**
   - `UI-WP-03` owns `UI/CareerMode/*.tscn/*.gd` and `UI/CareerMode/Broadcast/career_post_round_ceremony.gd`.
   - `UI-WP-06` owns `UI/CareerMode/Broadcast/career_broadcast_hud.gd` so the top-right TV broadcast bug aligns pixel-perfectly with the refactored CoursePlay in-game HUD.
4. **`VirtualKeyboardManager` / `ScreenOffsetManager` / `UIFocusGuard` / `TouchScrollHelper`:** Restyle keyboard styling inside `UI-WP-01` if needed via theme hooks; preserve public APIs (`push_lock`, `pop_lock`, `is_modal_active`, `TouchScrollHelper.attach_to`, `ScreenOffsetManager`).

---

## 5. Compatibility, Cross-Platform & Controller Standards
Every work package MUST satisfy these non-negotiable engineering contracts:

### 5.0 Zero Feature Removal & 100% Functional Parity Mandate
The UI/UX overhaul is **strictly** a visual presentation, layout hierarchy, typography, and component-chrome upgrade. **Zero** existing settings, toggles, game modes, AI/computer-player options, per-player tee selectors, profile fields, cloud controls, analytics tabs, or in-game HUD tools (minimap, green distance tracker, multi-player "Next Up" queue, hidden-by-default scorecard behavior) may be removed or silently consolidated. Concept mockups show visual look-and-feel only—implementations always follow the full functional inventory in each work-package spec and existing scene/script logic.

### 5.1 Backward-Compatible Scene & Test Contracts
Existing automated tests and runtime controllers query specific scene paths, node paths, `%UniqueName`s, and method signatures. **Do NOT break these contracts:**
- `UI/MainMenu/main_menu.tscn`: Keep `VerticalLayout/TilesRow` as a 3-column grid containing all 9 menu tiles, preserving `CareerTile/CareerTextBackdrop/CareerButton` (and sibling tile button paths or compatibility aliases if nested visuals are enriched). Keep `FocusManager` D-pad wrapping intact.
- `UI/OnlineMultiplayer/multiplayer_menu.gd`: Preserve `%UniqueName` node names (`%BackButton`, `%UserStatusLabel`, `%AccountButton`, `%BudgetBanner`, `%ModeSelectorBar`, `%ModeMatchesButton`, `%ModeTournamentsButton`, `%TabBar`, `%HostView`, `%CourseDropdown`, `%LobbyRoomView`, `%TournamentTabBar`, etc.). Visual enrichment wraps *around* or styles those existing named nodes cleanly.
- `UI/CareerMode/career_hub.gd`: Preserve tab identifiers (`tour_central`, `schedule`, `rivals`, `caddie_lab`, `legacy`), `_vault_panel`, and `pending_hub_return_context` round-return flow.
- `UI/data_panel.gd`: Preserve `$VBoxContainer/Label` and `$VBoxContainer/Data` node contract and public `set_data()` / unit-switching / dynamic-shrink behavior.

### 5.2 Input, Focus, Virtual Keyboard & Touch
- **Controller / D-Pad First:** Every interactive button, card, tab, swatch, and modal close control MUST set `focus_mode = Control.FOCUS_ALL`, define explicit focus neighbors or belong to a clean focus container, and display a high-contrast `2px` cyan/gold focus ring (`StyleBoxFlat`) on `focus` so simulator kiosk/gamepad navigation is unambiguous.
- **Modal Locking:** All overlays/dialogs/wizards MUST use `UIModalFrame` or call `UIFocusGuard.push_lock(self)` on open and `UIFocusGuard.pop_lock(self)` on close (`tree_exiting` failsafe included). Never use stock Godot `AcceptDialog`/`ConfirmationDialog` windows in revamped user-facing menus.
- **Scroll & Touch:** Every `ScrollContainer` MUST set `follow_focus = true`, wrap touch handling via `TouchScrollHelper.attach_to(scroll)`, and use the sleek `4px->6px` slate/emerald custom scrollbar from `ThemeManager`.
- **Android / iOS Virtual Keyboard:** Every `LineEdit`/`TextEdit` binds `VirtualKeyboardManager` where applicable; no text input relies exclusively on hardware keyboard shortcuts.
- **Screen Offset & Safe Areas:** Respect `ScreenOffsetManager` (for projector overscan calibration) and mobile safe-area margins.
- **Minimum Hit Targets:** Minimum clickable/touch target size `44×44` dp on desktop/kiosk, `48×48` dp on mobile breakpoints.

### 5.3 Responsive Breakpoints & Telemetry Motion
- **Target Desktop / Sim Projector Viewport:** `1728×972` (plus `1280×720` scaling check).
- **Compact / Mobile Viewport:** `< 900px` width triggers automatic responsive column collapse (`2` columns -> `1` column, compact HUD pill mode, smaller card padding).
- **Reduced Motion & Performance:** `UIMotion` exposes subtle, snappy tweens (`120ms–220ms`, `TRANS_CUBIC`, `EASE_OUT`) and gracefully disables heavy blur/glow passes if hardware/OS reduced motion is requested or on low-end mobile GPUs. Canvas shaders MUST avoid expensive per-frame `SCREEN_TEXTURE` full-screen blurs inside scrollable lists; prefer gradient textures + `StyleBoxFlat` elevation + optional single-layer modal backdrop blur.

---

## 6. Design Holes & Edge-Case Prevention Catalog (`UH1`–`UH17`)

| ID | Edge Case / Failure Mode | Mandatory Prevention Rule |
| :--- | :--- | :--- |
| **UH1** | **Scene Path / Test Breakage on MainMenu or MultiplayerMenu** | Never rename existing `%UniqueName` bindings or break `VerticalLayout/TilesRow` (`columns == 3`, `CareerTile/CareerTextBackdrop/CareerButton`) expected by `test_career_mode.gd` and navigation scripts. |
| **UH2** | **Stock `AcceptDialog`/`ConfirmationDialog` Visual Jarring** | Replace all stock Godot confirmation/alert popups in `CoursePlaySetup`, `PlayersMenu`, `CareerHub`, `Settings`, and `MultiplayerMenu` with `UIModalFrame` cards supporting Escape/B-button cancel and controller focus. |
| **UH3** | **Stock `ItemList` Styling Limits** | `ItemList` cannot host badges, thumbnails, ratings, or smooth card hover lift. Replace course/profile/history `ItemList`s with custom `ScrollContainer` + card button components (`focus_mode = FOCUS_ALL`, `follow_focus = true`). |
| **UH4** | **Unicode Emoji Glyphs Rendering as Tofu/Squares** | Prohibit Unicode emojis (`🏌️`, `🎯`, `⚡`, `🏆`, `⚔`) in revamped UI code/scenes. Use `UIIcons.get_texture(id)` or `UIIcons.make_icon(id, size, color)`. |
| **UH5** | **Telemetry Number Jitter (`154.2` -> `154.1`)** | Apply `JetBrains Mono` / tabular figures on live telemetry, timers, scorecards, and stand/OWGR tables so values never horizontally wobble mid-shot. |
| **UH6** | **Low-Contrast Photography Washing Out Text** | Every image card/hero background MUST sit beneath a directional linear dark gradient scrim (`alpha >= 0.72` at text anchor points). Never place raw text directly over bright fairway/sky photos. |
| **UH7** | **Runaway Tween Leaks / Freed-Node Exceptions** | `UIMotion` helpers must bind tweens to target controls (`control.create_tween()`) and verify `is_instance_valid(control)` before callbacks; kill previous hover/focus tween on opposite signal. |
| **UH8** | **Modal Focus Escape (Tab/D-Pad Escapes Behind Overlay)** | Every `UIModalFrame` pushes `UIFocusGuard.push_lock` on open, restores `previous_focus` on close, and traps Escape/ui_cancel cleanly. |
| **UH9** | **Android Touch Scroll vs Card Tap Conflict** | Interactive cards inside `ScrollContainer` must rely on `TouchScrollHelper.attach_to` and `mouse_filter = MOUSE_FILTER_PASS` on non-interactive child labels/icons so swipe-scrolling doesn't trigger accidental clicks. |
| **UH10** | **Theme Backward Compatibility During Staged Rollout** | All existing `ThemeManager` constants and `apply_*` helper signatures remain intact (extended with optional parameters or v2 helpers) so non-migrated subviews never crash mid-refactor. |
| **UH11** | **Overscan / Projector Calibration Clipping (`ScreenOffsetManager`)** | Root HUD/menu canvases must remain anchored inside `ScreenOffsetManager`-managed safe rects rather than bypassing offset nodes. |
| **UH12** | **Long Localized/User Strings Breaking Cards** | Course names, player names, and club names use `text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS` or wrapped secondary lines, keeping card heights uniform in grids. |
| **UH13** | **Heavy Blur Shaders Dropping Mobile FPS Below 60** | Only allow frosted backdrop blur on **single static modal scrims**; prohibit `SCREEN_TEXTURE` shader materials inside scrolling card grids or 60fps 3D ball-flight HUD readouts. |
| **UH14** | **`DataPanel` Layout Contract Compatibility** | Any `DataPanel` node expecting `$VBoxContainer/Label` and `$VBoxContainer/Data` keeps those internal paths and auto-shrink protection intact while upgrading typography, top accent strip, and card chrome. |
| **UH15** | **`CareerBroadcastHUD` Overlapping Refactored Top-Right Wind Pill** | `UI-WP-06` aligns `CoursePlay` wind/elevation HUD and `CareerBroadcastHUD` into a single coordinated top-right broadcast stack with explicit vertical gap and hide-when-inactive rules. |
| **UH16** | **In-Flight Automated Capture & Test Determinism** | `capture_preview.ps1` and `VisualCaptureHelper` click buttons by text/name. Preserve meaningful button `text` or accessible `name` attributes on primary navigation controls even when styled via custom cards. |
| **UH17** | **Accidental Control / Feature Regression from Simplified Concept Mocks** | Concept mockups (`ui_revamp_mockups.md`) illustrate palette, typography, and surface styling only; implementers MUST preserve 100% of existing toggles, multi-player queues, minimaps, per-player options, profile fields, and tabs from the current `.gd`/`.tscn` files. |

---

## 7. Implementation Execution & Verification Protocol
When implementing `UI-WP-01` through `UI-WP-06` in future coding turns:
1. Execute `UI-WP-01` first and verify `.\tests\run_tests.ps1 -TestName "ui_design_system"` passes.
2. Execute `UI-WP-02`..`UI-WP-06` cleanly respecting Section 4 ownership boundaries.
3. Run targeted test suites after integration:
   - `.\tests\run_tests.ps1 -TestName "career"`
   - `.\tests\run_tests.ps1 -TestName "ui"`
4. Run mandatory **Visual Verification** (`scripts/tools/capture_preview.ps1`) capturing `1728×972` desktop/sim screenshots and animated GIFs across Main Menu, Career Hub, Course Setup, Players Locker Room, Settings, Range HUD, and CoursePlay Broadcast HUD, plus inspect screenshots for alignment/legibility before asking user approval.
5. Update `CHANGES_SINCE_LAST_RELEASE.md` with player-friendly notes and bump version via `powershell -ExecutionPolicy Bypass -File .\scripts\tools\bump_version.ps1 -Minor` per `AGENTS.md`.
