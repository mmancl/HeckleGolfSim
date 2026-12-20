# Heckle Golf Simulator
![Heckle Golf Simulator Splash](assets/images/heckle_splash.png)

A free, open-source, cross-platform golf simulator and practice suite built with the **Godot Engine 4.7 (C# / .NET)**, **JoltPhysics3D**, and **OpenFairway** ball aerodynamics — running natively on **Windows, macOS, Linux, Android, and iOS**.

**Heckle Golf Simulator** delivers direct launch monitor integration (**Square Golf**, **Garmin Approach R10**, **Rainmaker**, **Bushnell/FSX CSV**, and **GSPro Open Connect v1**), **6,800+ offline-cached real-world courses** plus worldwide OpenStreetMap course generation, a 3-tier **Virtual Career Mode**, **cross-platform Online Multiplayer & Tournaments**, **Ultra ("Cinema Realistic") graphics**, an AI-prescribed **Training Academy**, 5 arcade & skills **Minigames**, **Ball Impact / Putting / MediaPipe AI Swing Cameras**, customizable drag-and-drop & multi-monitor pop-out HUDs, and dynamic **Heckle Announcer** commentary.

![Heckle Golf Simulator Main Menu](assets/images/screenshots/main_menu.png)
*Broadcast Club Lobby: Active Tour Career spotlight, live launch monitor status pill, quick access to Courses, Range, Mini Games, Career, Online Multiplayer, and Clubhouse.*

---

## Table of Contents
- [Overview](#overview)
- [Key Features & Game Modes](#key-features--game-modes)
  - [1. Driving Range & Telemetry](#1-driving-range--telemetry)
  - [2. Full Course Play, AI Opponents & On-Course Practice](#2-full-course-play-ai-opponents--on-course-practice)
  - [3. Virtual Career Mode ("Chasing Legends")](#3-virtual-career-mode-chasing-legends)
  - [4. Cross-Platform Online Multiplayer, Tournaments & Leaderboards](#4-cross-platform-online-multiplayer-tournaments--leaderboards)
  - [5. Training Academy](#5-training-academy)
  - [6. Arcade & Skills Minigames](#6-arcade--skills-minigames)
  - [7. Session Archive, Player Locker Room & Achievements](#7-session-archive-player-locker-room--achievements)
  - [8. Customizable Drag & Drop HUD, Multi-Monitor Pop-Out & Projector Support](#8-customizable-drag--drop-hud-multi-monitor-pop-out--projector-support)
- [Graphics Presets & Ultra ("Cinema Realistic") Mode](#graphics-presets--ultra-cinema-realistic-mode)
- [Course Generation, Offline Cache & Custom Course Builder](#course-generation-offline-cache--custom-course-builder)
  - [6,800+ Offline Cached Courses & OpenStreetMap (OSM) Importer](#6800-offline-cached-courses--openstreetmap-osm-importer)
  - [In-Game Custom Course Builder](#in-game-custom-course-builder)
  - [Course Loading & Discovery Architecture](#course-loading--discovery-architecture)
- [Dynamic Commentary & Heckle Announcer Engine](#dynamic-commentary--heckle-announcer-engine)
  - [Heckle Audio & Qualifier Editor (Standalone GUI Mini-App)](#heckle-audio--qualifier-editor-standalone-gui-mini-app)
- [Cameras & AI Swing Analysis](#cameras--ai-swing-analysis)
  - [Ball / Clubface Impact Camera](#ball--clubface-impact-camera)
  - [AI Golfer Camera & MediaPipe Pose Tracking](#ai-golfer-camera--mediapipe-pose-tracking)
  - [Putting Camera](#putting-camera)
- [Ball Physics & Aerodynamics](#ball-physics--aerodynamics)
  - [Reynolds Number Aerodynamic Modeling](#reynolds-number-aerodynamic-modeling)
  - [Turf Interaction, Weather & Golf Ball Types](#turf-interaction-weather--golf-ball-types)
- [Hardware & Launch Monitor Connectivity](#hardware--launch-monitor-connectivity)
  - [Native Launch Monitor Drivers](#native-launch-monitor-drivers)
  - [GSPro Open Connect v1 TCP Listener](#gspro-open-connect-v1-tcp-listener)
  - [Data Sequence Diagram](#data-sequence-diagram)
  - [Sample Data Payload](#sample-data-payload)
  - [Testing & Shot Injection Utilities](#testing--shot-injection-utilities)
- [Build and Run](#build-and-run)
  - [Prerequisites](#prerequisites)
  - [Clone & Import](#clone--import)
  - [Running the Project](#running-the-project)
  - [Installing Export Templates](#installing-export-templates)
  - [Pre-Release Course Sync](#pre-release-course-sync)
  - [Building Windows Executable (.exe)](#building-windows-executable-exe)
  - [Building macOS Application (.app in .zip)](#building-macos-application-app-in-zip)
  - [Building iPhone / iOS App](#building-iphone--ios-app)
  - [Android Wireless Debugging](#android-wireless-debugging)
  - [Building & Testing Android Release Builds](#building--testing-android-release-builds-with-r8-optimization)
  - [Android MediaPipe Pose Plugin Rebuild](#android-mediapipe-pose-plugin-rebuild)
- [Controls](#controls)
- [Project Architecture & Directory Layout](#project-architecture--directory-layout)
- [Community & Discord](#community--discord)
- [Support Development](#support-development)
- [License, Credits & Legal Disclaimers](#license-credits--legal-disclaimers)

---

## Overview
Heckle Golf Simulator is designed to provide an open, hackable, and expandable golf simulation environment running natively on **Windows, macOS, Linux, Android, and iOS**. It pairs directly with launch monitors (such as Square Golf, Garmin Approach R10, Rainmaker, and Bushnell/FSX) or any hardware that transmits GSPro Open Connect v1 JSON packets over TCP (such as PiTrac, FlightScope, SkyTrak, Mevo+, or MLM2PRO).

New players can jump straight in via **Demo Mode** with 1-click test shots, or connect a launch monitor to dial in yardages on the range, compete in a 3-tier Virtual Career Mode, play live online matches and tournaments against friends on real-world golf courses, sharpen specific weaknesses in the Training Academy, or let a witty announcer roast every slice and shank.

---

## Key Features & Game Modes

### 1. Driving Range & Telemetry
- **Broadcast Telemetry HUD**: Real-time tabular readouts for Carry Distance, Total Distance, Ball Speed, Club Speed, Smash Factor, Launch Angles (VLA / HLA), Total Spin, Backspin, Sidespin, Spin Axis, Face Angle, Club Path, Face-to-Path, Attack Angle, Dynamic Loft, Apex Height, Hang Time, Descent Angle, and Offline yards. Add/remove individual tiles on the fly.
- **Dynamic Shot Trails & Dispersion Ellipses**: Real-time 3D shot tracers paired with an on-screen club dispersion view and rolling session averages.
- **Environmental Simulation**: Real-time controls for Altitude, Temperature, Humidity, Wind speed/direction, and Rain physics adjusting air density, drag, and rollout.
- **Calibration & Ball Physics**: Fine-tune launch monitor ball speed with the **Power Calibration** slider (`-10%` to `+10%`) and choose between **Standard**, **Soft**, and **Distance** golf ball profiles.
- **First-Time Demo Mode & Test Shot Protection**: When no launch monitor is connected, an unobtrusive top banner provides 1-click **Connect** and **Hit Test Shot** actions. Test shots and Hit Distance shots are automatically excluded from club averages, personal records, achievements, and leaderboards.

![Driving Range & Telemetry](assets/images/screenshots/driving_range.png)
*Driving Range: Outdoor hitting bays, 3D mountain backdrop, customizable telemetry tiles, club dispersion panel, and rolling session averages.*

---

### 2. Full Course Play, AI Opponents & On-Course Practice
- **Complete Round Simulation**: Play 9-hole, 18-hole, or custom rounds across built-in, offline-cached, downloaded real-world, or user-assembled golf courses.
- **Multiple Game Formats**: Standard Stroke Play, Match Play, 2v2 Scramble, Skins, and Closest to Pin.
- **Computer (AI) Opponents**: Add `Computer (AI)` golfers in Course Play Setup (or mid-round from the Scorecard) across 4 skill tiers (`Beginner`, `Mid Handicap`, `Scratch`, `Tour Pro`). AI golfers automatically select clubs and play realistic tee shots, approaches, chips, and putts while keeping your personal stats separate.
- **Automatic Hole Flyover**: Each hole opens with a brisk aerial flyover from tee to green followed by a 180° sweep around the green complex so you can preview doglegs, hazards, elevation, and pin placement (skippable anytime or toggleable in Helpers).
- **Auto Aim Putt Helper**: Optional break-compensated putting helper that projects both a straight aim line and a curved turf-hugging predicted roll path across green contours.
- **USGA Rules & Broadcast HUD**: Automated turn management ("away player hits first" / honors rotation), top-center `AIM | ELEV | WIND | LIE` telemetry bar, 3D Overhead GPS Minimap with automated green zoom and Front/Middle/Back pin yardages, and interactive 18-hole Scorecard with hole-by-hole shot review and optional mulligans.
- **Unified On-Course Practice**: Switch between `Play Round` and `On-Course Practice` directly in Course Setup to select any hole and practice specific shots repeatedly without affecting round scores.

![Course Play Tee View](assets/images/screenshots/course_play_tee_view.png)
*Course Play: 3D tee box view with broadcast HUD, Aim/Elevation/Wind/Lie bar, 3D GPS minimap, and Front/Middle/Back pin yardages.*

![Course Play Approach & Telemetry HUD](assets/images/screenshots/course_play_approach_hud.jpg)
*Course Play: Fairway approach view with full launch telemetry tiles, live rough lie percentage, and overhead minimap.*

![In-Game Scorecard Overlay](assets/images/screenshots/scorecard_view.png)
*Full 18-hole scorecard overlay with Front 9 / Back 9 / All tabs, yardage & par breakdown, and hole-by-hole shot review.*

---

### 3. Virtual Career Mode ("Chasing Legends")
- **3-Tier Career Pyramid**: Start on the **Amateur Circuit**, earn promotion to the **Challenger Semi-Pro Tour**, and compete on the **Premier Pro Tour** featuring four Majors, Tour Cup Playoffs, Midway Cuts (Top N & ties), Battlefield Promotions, and Q-School qualifiers.
- **100% Pure Simulator Physics**: Real launch monitor swings drive every shot with zero artificial RPG boosts; calibrate AI scoring and cut lines to your handicap or directly from your recorded stats (**Calibrate from My Stats**).
- **180 Persistent Golfers, 24 Rivals & GOAT Legacy**: Compete across shifting seasons against 180 fictional pros, face 24 Tier Rivals in Best-of-5 Showdowns, climb the World Golf Rankings (OWGR), engrave Grand Slam trophies, and chase all-time GOAT milestones.
- **Live TV Broadcast HUD & Sudden-Death Playoffs**: Play paired head-to-head with an AI contender (*Full Broadcast*, *Quick Trace*, or *Solo Pace*), complete with a collapsible live leaderboard tower, Tournament Standings scorecard tab, Hole-18 Sudden-Death Playoffs, and crash-safe mid-round resume after every shot.
- **Caddie & Swing Lab**: Tracks 5 Tour Benchmark pillars, Career Highs & Lows, closing-stretch pressure splits, and launches targeted drills directly into the Training Academy with 1-click return to the Career Hub.
- **Multi-Career Vault & Async Shared Careers**: Manage multiple careers, share universes across local profiles, or invite remote friends via a 6-character Join Code to play at their own pace.

![Career Mode Tour Central](assets/images/screenshots/career_tour_central.png)
*Career Mode — Tour Central: Season pulse, OWGR tracking, upcoming real-world venue, rival watch, and Caddie Diagnostic Pulse.*

![Career Mode Live TV Broadcast](assets/images/screenshots/career_broadcast.png)
*Career Mode — Live Broadcast Gameplay: Head-to-head contender pairing, live collapsible tournament leaderboard tower, and full telemetry HUD.*

---

### 4. Cross-Platform Online Multiplayer, Tournaments & Leaderboards
- **Live Online Matches**: Host or join real-time cross-platform multiplayer lobbies across Windows, macOS, Linux, Android, and iOS via **Public Matches** or private **Join Codes**.
- **Online Tournaments**: Compete in scheduled multi-round community events with live tournament leaderboards.
- **Global & Period Leaderboards**: Track scoring averages, wins, longest drives, and top-3 Championship Podium standings across all players.
- **Cloud Sync & Web Player Portal**: Automatically sync golfer profiles, round history, and shot telemetry to the cloud, and review deep **Improvement Analytics** and interactive **Swing Analysis & Recommendations** (with drills and tutorials) in the companion web portal (`web/`).

![Cross-Platform Online Multiplayer](assets/images/screenshots/online_multiplayer.png)
*Online Multiplayer: Host public or private lobbies, join by code, or enter cross-platform Online Tournaments.*

---

### 5. Training Academy
- **AI Telemetry Prescription**: Click **Suggest a Drill for Me** to have the simulator analyze your recorded shot history and swing telemetry across your bag and prescribe the highest-impact drill.
- **8 Structured Skill Modules**: *Hit Straighter Drives*, *Fix My Slice*, *Tame My Hook*, *Dial In Wedges*, *Stick Approach Shots*, *Cleaner Solid Contact*, *Launch & Flight Control*, and *Full-Bag Skill Combine*.
- **Adaptive Difficulty**: Choose `Beginner`, `Standard`, or `Tour Pro` tolerances with live combo tracking, pro feel cues, and personal best records per player.

![Training Academy](assets/images/screenshots/training_academy.png)
*Training Academy: AI Telemetry Prescription, 8 focused skill modules, difficulty tiers, and guided drill briefings.*

---

### 6. Arcade & Skills Minigames
All minigames feature high-fidelity Sky3D lighting, 3D range/course environments, launch monitor telemetry, optional **PvP / 2-Player** modes, and projector **Screen Offset** support:
- **Putting Practice**: Undulating championship bentgrass green with 8 target holes (5 ft to 50 ft), glowing active target ring, green slope grid, configurable Stimp speed, interactive 3D orbit camera, and **Putting Camera** support.
- **Chipping Practice**: Staggered lakeside island greens at 25, 50, 75, 100, 125, 150, and 200 yards surrounded by animated reflective water and distant mountain horizons.
- **Closest to Pin**: Outdoor driving range hitting-bay precision challenge targeting rotating pin distances.
- **Loft Control (3×3 Glass Targets / Tic-Tac-Toe)**: Smash 9 sky-reflective glass panes in a dark-steel 3×3 target frame (solo or 1–2 player Tic-Tac-Toe mode) with a dedicated Wall Cam.
- **Fade / Draw (Shape Practice)**: Launch through weathered concrete corridor gates and curve shots left (Draw) or right (Fade) into 50–300 yard target zones.

![Putting Practice Minigame](assets/images/screenshots/putting_practice_minigame.png)
*Putting Practice: 8 target distances (5–50 ft), glowing active cup target, Stimp speed control, slope grid, and Putting Camera integration.*

![Chipping Practice Minigame](assets/images/screenshots/chipping_practice_minigame.png)
*Chipping Practice: Staggered 25–200 yard island greens over reflective lake water with real-time accuracy tracking.*

![Loft Control / Tic-Tac-Toe Minigame](assets/images/screenshots/loft_control_minigame.png)
*Loft Control: 3×3 glass target frame with solo pane-clearing and 2-player Tic-Tac-Toe mode.*

![Fade / Draw Shape Practice Minigame](assets/images/screenshots/shape_practice_minigame.png)
*Shape Practice: Weathered concrete barrier corridor for practicing controlled draws and fades from 50 to 300 yards.*

---

### 7. Session Archive, Player Locker Room & Achievements
- **Session Archive**: Filter all saved sessions by Course Rounds, Driving Range, Minigames, Favorites, or Golfer. Inspect full scorecards, review hole-by-hole shot metrics, or resume in-progress rounds anytime.
- **Player Locker Room**: Manage multiple local and cloud-synced golfers with custom names, handicaps, preferred tee boxes, color tags, golf ball alignment visuals, selectable golf ball type (`Standard`, `Soft`, `Distance`), and 6 bag/analytics/trend tabs.
- **Achievements & Gamification**: Real-time `AchievementManager` tracks milestones (300+ yard drives, holes-in-one, breaking 100/90/80/70/60, chip-ins, consecutive GIRs) with Championship Gold toast banners.

![Session Archive & Match History](assets/images/screenshots/match_history_menu.png)
*Session Archive: Filter course rounds, range sessions, and minigames, inspect live scorecards, or resume in-progress rounds.*

---

### 8. Customizable Drag & Drop HUD, Multi-Monitor Pop-Out & Projector Support
- **HUD Layout Mode**: Enter **Edit HUD Layout** (via in-game Helpers or **Settings → Edit HUD Layout**) across Driving Range, Course Play, Career, Training Arena, and Minigames to drag any logical HUD group anywhere on screen. Positions persist across restarts and can be reset per group or all at once.
- **Multi-Monitor Pop-Out Windows (Desktop)**: Detach any HUD group or camera feed (Ball Impact Cam, Golfer Cam, Putting Cam) into its own native OS window (`↗`) to place telemetry and cameras on a secondary monitor while keeping your projector clean. Window position, size, and pin-on-top state save automatically.
- **Projector Screen Offset & Virtual Keyboard**: Built-in `ScreenOffsetManager` shifts the aiming center line for off-center hitting bays, and `VirtualKeyboardManager` enables full keyboard input with a controller or touchscreen.

---

## Graphics Presets & Ultra ("Cinema Realistic") Mode
Choose between **Low**, **Medium (PBR)**, **High (Realistic)**, and **Ultra (Cinema Realistic)** presets (complete with built-in hardware recommendations and device-suggested starting presets in Settings):
- **5-Tier Golf Turf & Downrange Long Grass**: Contour-striped fairways, mown collars, dark-emerald rough, olive-meadow medium rough, and knee-high golden native fescue rendered up to ~350 yards downrange, plus a subtle warm ground glow around balls nestled in deep rough.
- **Photorealistic Multi-Species 3D Trees**: Full multi-level branching models with photo-scanned 3D bark and high-resolution photographic foliage for **Ponderosa Pine / Blue Spruce**, **Oak**, **Silver Birch**, and **Sugar Maple**, with volumetric canopy shading, two-frequency wind sway, and woodland base ferns.
- **Reflective Water, Sculpted Bunkers & Smooth Paths**: Real-time mirrored pond/lake reflections with animated wind ripples and shoreline reeds, organically rounded concave bunkers with overhanging grass lips, smooth curved cart paths and paved roads, and sculpted 360° snow-streaked alpine mountain horizons with Sky3D atmospheric haze and drifting cloud shadows.

---

## Course Generation, Offline Cache & Custom Course Builder

### 6,800+ Offline Cached Courses & OpenStreetMap (OSM) Importer
`Courses/OsmMapLoader.cs` and the **OSM World Course Downloader** let you play **any golf course on Earth**:
- **6,800+ Pre-Cached Real-World Courses (100% Offline Ready)**: Bundled compressed geometry (`Courses/CachedGeometry/`), terrain elevation data, and aerial/satellite views allow instant, completely offline 3D course generation for thousands of PGA Tour, championship, and local courses.
- **Live Worldwide Search**: Not in the cache? Search OpenStreetMap Overpass API endpoints globally for any `leisure=golf_course`, downloading fairways, greens, bunkers, tees, water hazards, trees, buildings, cart paths, and USGS/AWS elevation tiles on demand.
- **Automated Scene Compilation**: Generated courses compile into Godot `PackedScene` files (`user://courses/{course_name}/course.tscn`) with structured metadata (`course.json`) for fast subsequent loads.

![OpenStreetMap World Course Downloader](assets/images/screenshots/osm_course_downloader.png)
*OSM World Course Downloader: Browse 6,800+ pre-cached real-world courses (PGA Tour & Majors highlighted) or search globally.*

### In-Game Custom Course Builder
- Assemble dream 9-hole or 18-hole custom courses in `UI/CustomCourseCreator/` by selecting individual holes from any installed real-world course.
- Preview every selected hole with both an **Aerial Overview** and interactive **3D View** before stitching your custom layout together into a playable course.

![Custom Course Builder](assets/images/screenshots/custom_course_builder.png)
*Custom Course Builder: Mix and match real-world holes from any installed course with live aerial and 3D previews.*

### Course Loading & Discovery Architecture
![Course Addition Architecture](assets/images/course_addition_components.png)
- `CourseValidator` validates each course directory upon discovery (verifying `course.json`, title, par configuration, and scene integrity).
- `CourseList` indexes validated courses into UI metadata for fast, responsive browsing.
- `CourseManager` instantiates and manages course transitions through `SceneManager`.

---

## Dynamic Commentary & Heckle Announcer Engine
The announcer engine (`addons/announcer/AnnouncerEngine.cs`) brings personality and humor to every round across **18 contextual categories** and **770+ voiced `.wav` commentary clips**:
- **Smart Context Detection**: Analyzes ball telemetry, tree collisions (`trunk` vs `leaves`), bunkers, water hazards, GIRs, birdie/eagle/albatross/hole-in-one opportunities, wormburners, skyballs, duffs, crushed bombs, snowman scores, and idle banter.
- **Native TTS Fallback & Customization**: Supports platform TTS (`DisplayServer.TtsSpeak` and `AndroidTTS.cs`), independent praise/heckle toggles, and customizable voice, pitch, and rate in Settings.

### Heckle Audio & Qualifier Editor (Standalone GUI Mini-App)
A zero-dependency browser-based editor is included to audition all 770+ audio clips, mute/enable lines, edit context qualifiers (`score_type`, `tree_hit_type`, `gir`, `birdie_chance`, `tee_shot`, `close_to_pin`, `strokes`, custom key-value pairs), and sync updates with automatic `.bak` backups:
- **One-Click Windows Launcher**: Double-click `launch_heckle_editor.bat` in the repository root.
- **Python CLI**:
  ```bash
  python scripts/tools/heckle_generator/heckle_editor.py
  ```
  *(Opens `http://localhost:8088` automatically; supports `--port <PORT>` and `--no-browser`)*
- **PowerShell**:
  ```powershell
  .\scripts\tools\heckle_generator\run_heckle_editor.ps1
  ```

---

## Cameras & AI Swing Analysis

### Ball / Clubface Impact Camera
Available across Driving Range and Course Play (`scripts/cameras/camera_feed_manager.gd`):
- **Multiple Sources**: Supports bundled **Square Camera Feed** (`square_camera_feed` local bridge for **Square Omni** and **Square Golf Home Edition** on Windows and macOS), **USB Webcams / Capture Cards**, and **IP / Phone MJPEG Cameras**.
- **Framing & Slow-Mo Replay**: Digital **ROI Zoom & X/Y Pan** controls, high-FPS shot-synced **0.25× Slow-Motion Replay** with frame-by-frame stepping, automatic **Shot Analysis** modal integration, docking/minimizing, and **Pop-Out (`↗`)** multi-monitor support.

### AI Golfer Camera & MediaPipe Pose Tracking
Real-time swing analysis and skeletal pose estimation (`UI/GolferCamera/`):
- **Cross-Platform Pose Engine**: Uses native GPU `MediaPipePosePlugin.aar` on Android and a local Python MediaPipe bridge (`pose_server.py`) on desktop.
- **33-Point Skeletal Overlay & Swing Telemetry**: Tracks backswing-to-downswing tempo ratio, spine angle maintenance, shoulder turn, hip rotation, and address/top/impact/follow-through phases, with slow-motion swing replay.

### Putting Camera
Built-in camera-based putting tracker (`UI/PuttingCamera/`) supporting USB webcams and phone MJPEG streams, complete with a **Speed Calibration** slider (`0.40x–2.00x`) to match your physical camera height, angle, and distance from the putting mat.

---

## Ball Physics & Aerodynamics
Ball flight is powered by **OpenFairway** aerodynamics combined with Godot's **JoltPhysics3D** engine:
- Ball flight transitions cleanly through `FLIGHT`, `ROLLOUT`, and `REST` states with horizontal carry, total distance, apex, descent angle, and offline metrics calculated in metric and displayed in yards/meters per user preference.

### Reynolds Number Aerodynamic Modeling
Drag ($C_d$) and Lift ($C_l$) coefficients are calculated dynamically based on Reynolds number ($Re$) and spin ratio ($S$):
$$Re = \frac{\rho \cdot v \cdot d}{\mu}$$
- **$Re < 50\text{k}$**: Low Reynolds regime (slow wedges and short chips under 77 mph) — constant $C_l = 0.1$.
- **$50\text{k} < Re < 75\text{k}$**: Polynomial transition interpolation between regime models.
- **$75\text{k} < Re < 200\text{k}$**: Linear model for normal golf shots (77–155 mph).
- **$Re > 200\text{k}$**: Clamped high-velocity aerodynamic regime (extreme long drive speeds).
- A Python validation script (`assets/scripts/reynolds_calculator.py`) is provided for aerodynamic model verification.

### Turf Interaction, Weather & Golf Ball Types
- **Surface Presets**: Firm, Fairway, Soft Fairway, Rough, Sand, and Green dynamically apply kinetic friction ($\mu_k$), rolling resistance ($\mu_{kr}$), and grass drag ($\nu_g$), plus optional **Rain Physics** (`Utils/rain_physics.gd`) affecting carry and turf softness.
- **Golf Ball Types** (`Utils/ball_type_physics.gd`): `Standard Ball` (balanced baseline), `Soft Ball` (higher spin/spinback and stopping power with slightly reduced rollout), and `Distance Ball` (faster ball speed, lower spin, and longer rollout).
- Informed by USGA Stimpmeter and turf friction literature:
  - [USGA Green Speed Physics (Deceleration on Greens)](https://www.waddengolfacademy.com/putting/USGA%20Green%20Speed%20Physics.pdf)
  - [Jenkins et al., "Drag Coefficients of Golf Balls" (World Journal of Mechanics 2018)](https://www.scirp.org/pdf/WJM_2018062515520887.pdf)
  - [USGA Stimpmeter Measuring Guide](https://www.usga.org/content/dam/usga/pdf/imported/StimpmeterBookletFINAL.pdf)

---

## Hardware & Launch Monitor Connectivity

### Native Launch Monitor Drivers
Managed centrally by `addons/launch_monitors/launch_monitor_manager.gd` with automatic reconnection, battery warnings, ball placement guides, and ready-ding audio:
- **Square Golf Launch Monitor (`square/`)**: Native cross-platform BLE GATT (`CoreBluetooth` on macOS/iOS, `BluetoothGatt` on Android, `BlueZ` D-Bus on Linux, WinRT on Windows), plus Serial/TCP and bundled **Square Camera Bridge** for impact video.
- **Garmin Approach R10 (`garmin/` & `r10/`)**: Direct launch monitor integration.
- **Rainmaker (`rainmaker/`)**: Direct native driver integration.
- **Bushnell / Foresight FSX (`fsx/`)**: Live FSX CSV polling monitor.

### GSPro Open Connect v1 TCP Listener
A built-in C# TCP server (`addons/launch_monitors/common/tcp_server/TcpServer.cs`) listens on port **`49152`** for standard GSPro Open Connect v1 JSON packets. Any launch monitor bridge (**PiTrac**, **FlightScope Mevo+**, **SkyTrak**, **Rapsodo MLM2PRO**, etc.) sending to port `49152` works out of the box.

### Data Sequence Diagram
![System Data Flow](assets/images/dataflow_ssd.png)

### Sample Data Payload
Example GSPro Open Connect v1 message used for socket testing (`assets/data/drive_test_shot.json`):
```json
{
    "DeviceID": "PiTrac LM 1.1",
    "Units": "Yards",
    "ShotNumber": 13,
    "APIversion": "1",
    "BallData" : {
        "Speed": 147.5,
        "SpinAxis": -13.2,
        "TotalSpin": 3250.0,
        "BackSpin": 2500.0,
        "SideSpin": -800.0,
        "HLA": 2.3,
        "VLA": 14.3,
        "CarryDistance": 256.5
    },
    "ClubData": {
        "Speed": 0.0,
        "AngleOfAttack": 0.0,
        "FaceToTarget": 0.0,
        "Lie": 0.0,
        "Loft": 0.0,
        "Path": 0.0,
        "SpeedAtImpact": 0.0,
        "VerticalFaceImpact": 0.0,
        "HorizontalFaceImpact": 0.0,
        "ClosureRate": 0.0
    },
    "ShotDataOptions": {
        "ContainsBallData": true,
        "ContainsClubData": false,
        "LaunchMonitorIsReady": true,
        "LaunchMonitorBallDetected": true,
        "IsHeartBeat": false
    }
}
```

### Testing & Shot Injection Utilities
- **In-Game Demo Mode & Shot Injector**: Use the 1-click **Hit Test Shot** banner, keyboard shortcut `H`, or the built-in shot injector UI (`UI/shot_injector.gd`) without physical hardware.
- **Python Shot Injector**: Run `python scripts/tools/inject_shot.py` to send customizable test shot payloads to port `49152`.
- **PowerShell Script**: Run `.\scripts\tools\inject_shot.ps1` for rapid Windows socket testing.
- **Automated Visual Capture**: Run `.\scripts\tools\capture_preview.ps1` to capture scene screenshots, MP4 videos, or GIFs for UI/UX verification.

---

## Build and Run

### Prerequisites
1. **Godot Engine**: Download and install **Godot 4.7 .NET (C#) edition**: https://godotengine.org/download
2. **.NET SDK**: Install **.NET SDK version 9.0 or later**: https://dotnet.microsoft.com/download

### Clone & Import
1. Clone the repository:
   ```bash
   git clone https://github.com/mmancl/HeckleGolfSim.git
   ```
2. Open the Godot Project Manager, click **Import**, select `project.godot` inside the repository directory, and confirm.
3. Build the C# solution inside Godot (click **Build** in the top right corner of the Godot editor).

### Running the Project
- Press **F5** or the Play button in Godot to launch the Main Menu.
- If testing without a launch monitor, press `H` (or click **Hit Test Shot**) to simulate a shot and `R` to reset the ball.

### Installing Export Templates
Before exporting standalone builds, install the official Godot 4.7 Mono export templates:
```powershell
.\scripts\build\install_export_templates.ps1
```
This verifies and downloads official Godot 4.7 Mono templates for Windows, macOS, iOS, and Linux into `%APPDATA%\Godot\export_templates\4.7.stable.mono`.

### Pre-Release Course Sync
Keep the offline cached course library up to date before exporting a release:
```powershell
.\scripts\tools\run_monthly_sync.ps1 --clean
```

### Building Windows Executable (.exe)
```powershell
# Build and package into a distributable ZIP in dist/
.\scripts\build\build_windows.ps1

# Clean previous build artifacts first
.\scripts\build\build_windows.ps1 -Clean
```
- **Output:** `dist/HeckleGolfSim-Windows-v<VERSION>.zip` containing `HeckleGolfSim.exe`, `HeckleGolfSim.pck`, native libraries, and .NET runtime assemblies.

### Building macOS Application (.app in .zip)
```powershell
.\scripts\build\build_mac.ps1
```
- **Output:** `dist/HeckleGolfSim-macOS-v<VERSION>.zip` containing a Universal `Heckle Golf Simulator.app` bundle (Apple Silicon & Intel).

### Building iPhone / iOS App
Godot 4 with C# (.NET) uses NativeAOT compilation for iOS, requiring macOS with Xcode:
```powershell
# 1-command build from Windows (builds on Apple Silicon cloud runner and downloads IPA into dist/):
.\scripts\build\build_ios.ps1
```
- **Output:** `dist/HeckleGolfSim.ipa`
- On a physical Mac, run `./scripts/build/build_ios.sh` or `pwsh ./scripts/build/build_ios.ps1`.

### Android Wireless Debugging
1. Enable **Developer Options** and **Wireless debugging** on your Android device.
2. Select **Pair device with pairing code** and run:
   ```bash
   adb pair <IP_ADDRESS>:<PORT>
   ```
3. Connect using the main Wireless debugging IP and Port:
   ```bash
   adb connect <IP_ADDRESS>:<PORT>
   adb devices -l
   ```

### Building & Testing Android Release Builds (with R8 Optimization)
> [!NOTE]
> **APK vs. AAB Format**:
> - **`.apk`** is used for direct device testing and sideloading via ADB.
> - **`.aab`** (Android App Bundle) is used for uploading to **Google Play Store** (install locally via `bundletool` / `install-aab.ps1`).

- **Build & Install Release APK (Mono / C#):**
  ```powershell
  cd android\build
  .\gradlew.bat assembleMonoRelease
  adb install -r build\outputs\apk\mono\release\android_monoRelease.apk
  ```
- **Build Release AAB for Google Play:**
  ```powershell
  .\scripts\build\build_aab.ps1
  # Or directly via Gradle:
  cd android\build
  .\gradlew.bat bundleMonoRelease
  ```
- **Test AAB Locally:**
  ```powershell
  cd android\build
  .\install-aab.ps1
  ```

### Android MediaPipe Pose Plugin Rebuild
To rebuild the native Android GPU MediaPipe plugin (`MediaPipePosePlugin.aar`):
1. Ensure `pose_landmarker_lite.task` is in `android/plugins/MediaPipePosePlugin/src/main/assets/`.
2. Run Gradle:
   - **Windows:** `cd android\build && gradlew.bat -p ..\plugins\MediaPipePosePlugin assembleRelease`
   - **Linux/macOS:** `cd android/build && ./gradlew -p ../plugins/MediaPipePosePlugin assembleRelease`
3. Copy `android/plugins/MediaPipePosePlugin/build/outputs/aar/MediaPipePosePlugin-release.aar` to `android/plugins/MediaPipePosePlugin/MediaPipePosePlugin.aar` (~5 MB with bundled model).

---

## Controls
All keyboard and controller bindings can be customized in **Settings → Keybindings** (`Utils/keybinding_manager.gd`):

| Action | Default Keyboard | Default Controller (Xbox / PlayStation) | Context |
| :--- | :--- | :--- | :--- |
| **Aim / Target Adjust** | **Arrow Keys** | **D-Pad Up / Down / Left / Right** | Range, Course Play |
| **Next Club (Longer)** | `E` | **RT** / **R2** (Right Trigger) | All Game Modes |
| **Previous Club (Shorter)** | `Q` | **LT** / **L2** (Left Trigger) | All Game Modes |
| **Manual / Simulate Hit** | `H` | **RS Click** / **R3** | Range, Course Play, Minigames |
| **Skip Ball Flight** | `Space` | **LS Click** / **L3** | Range, Course Play |
| **Mulligan (Undo Last Shot)** | `M` | **B** / **Circle** | Course Play, Range |
| **Toggle Green Slope Grid** | `G` | **X** / **Square** | Range, Course Play, Putting |
| **Previous Shot Analysis** | `V` | **Y** / **Triangle** | Range, Course Play |
| **Suspense Heartbeat Toggle** | `U` | **LB** / **L1** | Range, Course Play |
| **Announcer Mute / Unmute** | `N` | **RB** / **R1** | Range, Course Play |
| **Home / Main Menu** | `Escape` | **View (Select)** / **Share** | All Game Modes |
| **Settings Menu** | `O` | **Menu (Start)** / **Options** | All Game Modes |
| **Toggle Stats Panel** | `S` | *Customizable* | Range, Course Play |
| **Aerial Aim / Map View** | `A` | *Customizable* | Course Play |
| **Concede Hole (White Flag)** | `F` | *Customizable* | Course Play |
| **Reset Ball / Next Shot** | `R` | *Customizable* | Range, Course Play, Minigames |
| **Shot Analysis / Helper Panel** | `Y` / `Z` | *Customizable* | Range, Course Play |
| **Golfer Cam / Putting Cam** | `C` / `P` | *Customizable* | Range, Course Play, Putting |
| **Shot Traces & Dispersion** | `T` | *Customizable* | Range, Course Play |
| **Toggle Full Screen** | `F11` | *Customizable* | Global |
| **Individual Stat Tile Toggles** | `1`–`0`, `-`, `=`, `F1`–`F8` | *Customizable* | Range, Course Play |
| **Orbit Camera** | **Right-Click Drag** | **Right Stick** | Putting & Chipping Minigames |

---

## Project Architecture & Directory Layout
```text
HeckleGolfSim/
├── addons/
│   ├── announcer/             # Heckle announcer C# engine & Android TTS bindings
│   ├── launch_monitors/       # Square (BLE/Serial/TCP), Garmin, Rainmaker, FSX CSV, GSPro TCP
│   ├── openfairway/           # OpenFairway realistic ball aerodynamics physics
│   ├── phantom_camera/        # Dynamic cinematic, flyover & follow camera system
│   └── sky_3d/ & terrain_3d/  # Realistic sky, volumetric clouds, lighting & terrain
├── android/                   # Android build templates & native MediaPipe GPU plugin
├── assets/                    # Textures, audio/heckler clips, UI artwork, screenshots
├── Courses/
│   ├── CachedGeometry/        # 6,800+ offline pre-cached real-world golf courses (.json.gz)
│   ├── CoursePlay/            # Multi-hole course play, broadcast HUD, minimap, AI opponents
│   ├── CourseSelector/        # Photographic course browser, setup, validation & previews
│   ├── Minigames/             # Putting, Chipping, Closest to Pin, Loft Control, Shape Practice
│   ├── OsmDownloadDialog/     # In-game OSM global search & cached course downloader
│   ├── OsmMapLoader.cs        # OpenStreetMap & offline elevation 3D course generator
│   ├── Range/                 # Driving range scene, hitting bays & dispersion tracking
│   └── Training/              # Training Academy arena, drill catalog & AI recommendations
├── docs/                      # Architecture docs, Career/Multiplayer/UI specs, DISCLAIMER.md
├── HighFidelity/              # High & Ultra ("Cinema Realistic") turf, foliage, water & lighting
├── Player/                    # Ball physics controller, trajectory & telemetry calculations
├── scripts/
│   ├── build/                 # Cross-platform build scripts (Windows, macOS, iOS, Android AAB)
│   ├── cameras/               # Ball Impact Camera & Square Camera Bridge integration
│   └── tools/                 # Shot injectors, Heckle Editor, visual capture & course sync
├── UI/
│   ├── Account/               # Cloud sign-in & profile synchronization
│   ├── AchievementPopup/      # Championship Gold milestone notifications
│   ├── CareerMode/            # Tour Central, Standings, Rivals, Caddie Lab & Legacy Hub
│   ├── ClubSelector/          # Club carousel & bag configuration
│   ├── CustomCourseCreator/   # Real-world hole mix-and-match Custom Course Builder
│   ├── GolferCamera/          # MediaPipe skeleton overlay, swing analyzer & replay
│   ├── HistoryMenu/           # Session Archive, scorecards & round resumption
│   ├── Leaderboards/          # Global & period leaderboards with Top-3 podium
│   ├── MainMenu/              # Broadcast Club Lobby home screen
│   ├── MiniGamesMenu/         # Arcade & Skills minigames hub
│   ├── OnlineMultiplayer/     # Live cross-platform lobbies & Online Tournaments
│   ├── PlayersMenu/           # Golfer Locker Room, profiles, handicaps & ball types
│   ├── PuttingCamera/         # Webcam/MJPEG putting tracker & speed calibration
│   ├── ScreenOffset/          # Projector hitting-bay offset controls
│   ├── Settings/              # Categorized Settings Hub & hardware recommendations
│   ├── ShotAnalysis/          # Shot replay, impact cam & club delivery visuals
│   ├── TrainingMenu/          # Training Academy module browser & AI drill prescription
│   └── VirtualKeyboard/       # On-screen keyboard for simulator bays & controllers
├── Utils/                     # SceneManager, CareerManager, CloudSync, HudLayoutManager, etc.
└── web/                       # Official website & Cloud Player Portal (Improvement Analytics)
```

---

## Community & Discord
Join the official **Heckle Golf Simulator Discord** to connect with fellow golfers, share feedback, request features, and get troubleshooting help:
- 💬 **Discord Server**: [https://discord.gg/gjaNhkQwJ](https://discord.gg/gjaNhkQwJ)
- 💡 **General Feedback**: Share impressions and tuning suggestions in `#feedback`.
- 🚀 **Feature Requests**: Propose new game modes, course tools, and device integrations in `#feature_requests`.
- 🐛 **Bug Reports**: Report issues with reproduction steps and screenshots in `#bug_reports`.

---

## Support Development
**Heckle Golf Simulator** is completely free and open-source. If you enjoy the simulator and want to help support ongoing development, voluntary donations are welcome via Ko-fi:

- ☕ **Support on Ko-fi**: [https://ko-fi.com/hecklegolf](https://ko-fi.com/hecklegolf)

Contributions are 100% optional and go toward helping cover online stats management and matchmaking server costs, as well as yearly iOS and macOS App Store fees.

---

## License, Credits & Legal Disclaimers
- **Core Engine**: Built with [Godot Engine](https://godotengine.org/) (.NET C# / MIT License).
- **Open-Source Lineage**: Forked and evolved from [OpenShotGolf](https://github.com/jhauck2/OpenShotGolf) by jhauck2 (GNU GPL v2).
- **Ball Aerodynamics & Rollout**: Modeled with [OpenFairway](https://github.com/jesseincode/OpenFairway) (by Jesse Inman and Jakobi) and [Jolt Physics 3D](https://github.com/jrouwe/JoltPhysics) (by Jorrit Rouwe).
- **Golfer Pose AI**: Powered by [Google MediaPipe](https://developers.google.com/mediapipe) and TensorFlow.js (Apache 2.0).
- **Atmosphere & Skybox**: [Sky3D](https://github.com/CoryPetkovsek/godot-sky3d) by Cory Petkovsek & J. Cuéllar (MIT License). Milky Way panorama: *"The Milky Way panorama"* by ESO/S. Brunier under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- **Terrain & Follow Cam**: [Terrain3D](https://github.com/CoryPetkovsek/godot-terrain3d) and [Phantom Camera](https://github.com/ramok/phantom-camera) (MIT License).
- **Course Geometries & Open Data**: Course layouts and vector geography © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) (ODbL 1.0); elevation data from USGS 3DEP and AWS Terrain Tiles.
- **PBR Textures & Models**: Materials from [ambientCG.com](https://ambientcg.com/) and Shapespark exterior plants under Creative Commons CC0 1.0 Universal (Public Domain).
- **Announcer Audio**: Original comedic commentary produced for Heckle Golf Sim as an artistic homage to classic PS2-era arcade golf games.
- **Music & Soundtracks**: Minigame sound loop tracks: Music from #Uppbeat (free for Creators!):
  - *8beatz* (by 21 On The Block): [https://uppbeat.io/t/21-on-the-block/8beatz](https://uppbeat.io/t/21-on-the-block/8beatz)
  - *Boogie* (by Pecan Pie): [https://uppbeat.io/t/pecan-pie/boogie](https://uppbeat.io/t/pecan-pie/boogie)
- **Hardware Non-Affiliation**: Heckle Golf Simulator is an independent open-source project and is **not affiliated with, endorsed by, or sponsored by Square Golf (SquareGolf Co., Ltd.), GSPro (FlightPath Golf LLC), Garmin Ltd., PiTrac, or any launch monitor manufacturer.** All trademarks are property of their respective owners and used under nominative fair use for technical compatibility.

For complete legal notices, safety warnings, and trademark terms, see [docs/DISCLAIMER.md](docs/DISCLAIMER.md).
