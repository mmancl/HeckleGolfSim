# UI-WP-04: Course Setup, Online Multiplayer, Training & Minigames

**Owner Paths:**
- `Courses/CoursePlay/course_play_setup.tscn`, `Courses/CoursePlay/course_play_setup.gd`
- `Courses/CourseSelector/` (`course_selector.tscn/.gd`, `course_list.gd`, `players.gd`)
- `UI/CoursePreviewDialog/` (`course_preview_dialog.tscn/.gd`)
- `Courses/OsmDownloadDialog/` (`osm_download_dialog.tscn/.gd`)
- `UI/CustomCourseCreator/` (`custom_course_creator.tscn/.gd`)
- `UI/OnlineMultiplayer/` (`multiplayer_menu.tscn/.gd` and helper views/modals)
- `UI/TrainingMenu/` (`training_menu.tscn/.gd`)
- `Courses/Minigames/` (`minigames_menu.tscn/.gd`, `minigame_player_modal.tscn/.gd`)

**Depends On:** `UI-WP-01`

---

## 1. Course Play Setup & Course Selector (`CoursePlaySetup`, `CourseSelector`)

### Before (Current State)
- `CoursePlaySetup` (`course_play_setup.gd`) dynamically instantiates a tall form over grayscale `cabo_openfairway_bnw.png` using a plain stock Godot `ItemList` for courses (`UH3`) and a raw `ConfirmationDialog` for deleting custom courses (`UH2`).
- Tee selection, match format, holes count, and player setup read like nested developer property lists.

### After ("Matchday Lobby" 2-Column Interactive Browser — 100% Functional Parity `UH17`)
All existing controls in `course_play_setup.gd` MUST be preserved inside clean, modern cards:
1. **Shell Header (`UIShellHeader`):** `PLAY ROUND` title + right-side quick pill buttons (`CUSTOM COURSE CREATOR`, `OSM WORLD DOWNLOADER`).
2. **Left Column (~52%): Curated Course Card Browser (`UH3` Elimination):**
   - Replace stock `ItemList` with a smooth `ScrollContainer` (`TouchScrollHelper`, `follow_focus = true`) hosting horizontal **Course Browser Cards**:
     - Thumbnail preview photo / procedural topdown silhouette preview on left (`140x92` clipped frame).
     - Course Display Title (`Barlow Condensed` `22px`), Location/Biome pill badge (`LINKS`, `PARKLAND`, `DESERT`, `CUSTOM`, `OSM`), Holes count (`18H` / `9H`) & Par (`PAR 72`) in `JetBrains Mono`.
     - Highlighted Emerald border + glowing left indicator when selected; subtle quick `PREVIEW` eye button and subtle `TRASH` icon button on user-created courses (using `UIModalFrame.confirm`, eliminating `ConfirmationDialog`).
   - Top search bar (`VirtualKeyboardManager`) + filter pills (`All`, `Real Courses`, `Custom Courses`, `OSM World`).
3. **Right Column (~48%): Matchday Lineup & Full Settings Inspector (Scrollable Card Stack):**
   - **Course Spotlight Summary Strip:** Selected course yards, slope/rating pill, and inline `PREVIEW COURSE` (`3D / 2D FLYOVER PREVIEW`) button opening upgraded `CoursePreviewDialog`.
   - **Player & Computer AI Roster Builder (Per-Player Tee Parity Preserved):**
     - Add Golfer row: Golfer Profile selector OR **Add Computer AI Golfer** option with **AI Skill Level** selector (`ComputerPlayerAI.SKILL_ORDER`), plus initial Tee selector populated from `current_course_tees`.
     - Lineup Slot Cards: Up to 4 visual golfer/AI tiles showing Avatar (`avatar_1..10.svg` or AI bot icon), Name, Handicap / AI Skill chip, Handedness badge, **individual per-player Tee Color selector** (`Black`, `Gold`, `Blue`, `White`, `Red` with yardage — preserving mixed tees within the same group), and Remove tile button.
   - **All 6 Round & System Settings Groups (No Omissions Allowed):**
     1. **Game Mode (`_create_game_mode_selector`):** All 5 modes as tactile icon cards (`Standard`, `Scramble`, `2v2`, `Skins`, `Closest to Pin`) + live description subtitle (`mode_desc_lbl`).
     2. **Turn Order (`_create_turn_order_selector`):** Explicit segmented selector (`Stay Up`, `Classic`, `Full Hole`) + live description subtitle (`turn_desc_lbl`).
     3. **Hole Selection (`_create_length_selector`):** Explicit segmented pills (`Front 9`, `Back 9`, `18 Holes`, plus conditional `Extra Holes` toggle when supported by the selected course).
     4. **Wind Simulation (`_create_wind_selector`):** Explicit `Wind Off` / `Wind On` toggle pills (`wind_off_btn` / `wind_on_btn`).
     5. **Green Speed (`_create_green_speed_selector`):** Complete Green Speed / Stimp selector matching all current presets.
     6. **Graphics Quality (`_create_quality_selector`):** Explicit `Low`, `Medium`, `High` quality pills + live description subtitle (`quality_desc_lbl`).
   - **Footer Launch Action:** Sticky bottom Emerald **`PLAY COURSE` (`START ROUND`)** CTA bar (`60px` height).

---

## 2. Course Dialogs & Builders

### 2.1 `CoursePreviewDialog` (`UI/CoursePreviewDialog/`)
- Frame inside `UIModalFrame` (`max_width = 960px`) with clean dark slate top-down hole selector strip (`H1`..`H18` pill buttons), large interactive map/satellite canvas preview with Par / Yardage / Handicap Index header bar in `JetBrains Mono`.

### 2.2 `OsmDownloadDialog` (`Courses/OsmDownloadDialog/`)
- Frame inside `UIModalFrame` (`max_width = 760px`): sleek search input (`VirtualKeyboardManager`), recessed result cards showing course location, hole count detected, distance, and animated determinate progress bar during Overpass fetch/build with crisp `UIToast` error/success feedback.

### 2.3 `CustomCourseCreator` (`UI/CustomCourseCreator/`)
- Modern dark-room course drafting desk: crisp glass sidebar toolbar with SVG vector icons (`UIIcons`) for tee/fairway/bunker/green/water/pin placement tools, high-contrast grid & zoom controls, and `UIModalFrame.confirm` for Discard/Save prompts.

---

## 3. Online Multiplayer Lobby & Tournaments (`UI/OnlineMultiplayer/`)
- **Critical Compatibility Preservation (`UH1`):** Retain ALL existing `%UniqueName` node names referenced by `multiplayer_menu.gd` (`%BackButton`, `%UserStatusLabel`, `%AccountButton`, `%BudgetBanner`, `%ModeSelectorBar`, `%ModeMatchesButton`, `%ModeTournamentsButton`, `%TabBar`, `%HostView`, `%CourseDropdown`, `%LobbyRoomView`, `%TournamentTabBar`, and all sibling `@onready` bindings). Upgrade scenes around/on those exact nodes rather than deleting or renaming them.
- **Visual Transformation:**
  - Replace flat backdrop with rich Obsidian-Slate atmospheric vista + `BudgetPausedBanner` (already upgraded in `UI-WP-01`).
  - Style `%ModeSelectorBar` & `%TabBar` as vibrant Broadcast `UITabPills` (`LIVE MATCHES` cyan accent vs `TOURNAMENTS` championship gold accent).
  - **Match Room Cards:** Render active public/friends lobbies as sleek broadcast room cards (`Host Avatar`, `Course Name`, `Holes`, `Players 2/4` LED dots, Ping latency pill in `Mono`, and crisp `JOIN MATCH` Emerald CTA).
  - **Lobby Waiting Room (`%LobbyRoomView`):** Player readiness slots with animated Emerald `READY` LEDs, host Course & Rules summary sidebar, and clean Share Invite Code pill (`COPY CODE` + toast confirmation).
  - **Tournament Cards:** Championship Gold top border, Entry/Tier badge, Prize/Points preview, Live Round Standings preview, and single-click Join/Resume CTA.

---

## 4. Training Academy & Minigames (`UI/TrainingMenu/`, `Courses/Minigames/`)

### 4.1 `TrainingMenu` (`UI/TrainingMenu/`)
- Transform from plain stacked buttons into **Structured Academy Skill Modules** using `UIHeroBannerCard`:
  - Full-color curated photography (`practice_color.png`, `chipping.jpg`, `putting.jpg`, `loft_control.jpg`, `shape_control.jpg`) under dark gradient scrim (`UH6`).
  - Each drill card displays: Target Skill Tag (`WEDGE MATRIX`, `SHOT SHAPING`, `PRESSURE PUTTING`, `COMBINE TEST`), crisp SVG target icon, Last High Score / Mastery Badge (`84 / 100` in `Mono`), and concise 1-line drill goal.

### 4.2 `MinigamesMenu` & `MinigamePlayerModal` (`Courses/Minigames/`)
- **Arcade Sports Showcase Cards:** Bold colorful accent rim per minigame (`closest_to_pin.jpg`, `minigames_color.png`), player count badge (`1-4 PLAYERS LOCAL`), Top Course Record badge (`Closest: 2.4 ft` in `Mono` Gold), and tactile hover lift.
- **`MinigamePlayerModal`:** Convert into a `UIModalFrame` player picker checklist with circular avatars, quick `Select All` / `Add Guest` pills, and high-contrast `LAUNCH MINIGAME` button.
