# UI-WP-02: Main Menu Hero Bento Layout & Global Navigation Shell Modals

**Owner Paths:**
- `UI/MainMenu/main_menu.tscn`, `UI/MainMenu/main_menu.gd`
- `UI/Account/account_modal.tscn`, `UI/Account/account_modal.gd` (consumes `BudgetPausedBanner` from `UI-WP-01`)
- `UI/LaunchMonitorConnectModal/launch_monitor_connect_modal.tscn`, `UI/LaunchMonitorConnectModal/launch_monitor_connect_modal.gd`
- `UI/CreditsModal/credits_modal.tscn`, `UI/CreditsModal/credits_modal.gd`
- `UI/BatteryWarningModal/battery_warning_modal.tscn`, `UI/BatteryWarningModal/battery_warning_modal.gd`
- `UI/SessionPopUp/session_pop_up.tscn`, `UI/SessionPopUp/session_pop_up.gd`

**Depends On:** `UI-WP-01`

---

## 1. Visual Transformation: Main Menu (`UI/MainMenu/`)

### Before (Current State)
- Grayscale `cabo_openfairway_bnw.png` full-screen backdrop.
- Thin `46px` dark utility bar at top with small text labels.
- Uniform `3x3` flat grid (`min_size 160x124`) where every button looks identical, cramped text (`30px`) clipped at bottom center with zero hierarchy, subtitle, or telemetry context.

### After ("Broadcast Club Lobby" Redesign)
1. **Atmospheric Full-Color Backdrop:**
   - Replace grayscale background with warm full-color golf vista (`airways_small.png` or `cabo` color equivalent tinted through atmospheric radial + bottom-heavy vignette `GradientTexture2D` `#070D14` -> transparent) with optional ultra-subtle Ken Burns / ambient light drift disabled cleanly under reduced motion.
2. **Floating Glass Broadcast Top Bar (`68px` height):**
   - **Left:** Crisp vector brand mark + `HECKLE GOLF SIM` (`Barlow Condensed` ExtraBold `24px`) + small muted version badge pill (`v0.191.0` in Mono).
   - **Center/Right Status Pods (clickable `UIStatusPill` buttons):**
     - **Launch Monitor Pill:** Animated Emerald LED when connected (device name + battery icon when applicable), Amber pulse when searching, Slate dot + `CONNECT LAUNCH MONITOR` when idle -> opens `LaunchMonitorConnectModal`.
     - **Active Golfer & Cloud Account Pill:** Circular player avatar (`avatar_1..10.svg`), active profile name + handicap/tier badge, cloud sync indicator -> opens `AccountModal` or switches to `PlayersMenu`.
     - **Icon Action Cluster (`44x44` hit targets):** Battery warning pill (when active), Settings gear (`UIIcons` `settings`), Credits/Info (`info`).
3. **Bento Asymmetric Hero + Action Grid (Split Workspace inside `1728x972` safe canvas):**
   - **Left Hero Column (~38% width on desktop, stacked top on `<900px` mobile):**
     - **Dynamic "Next Tee / Active Career Spotlight" Showcase Panel:**
       - If an active Career slot exists: Displays the active tournament poster (`Next: PGA Championship - R2`), Player Rank badge (`FedEx #4`), Tour Wallet balance, and a giant high-contrast Emerald **`CONTINUE CAREER`** button alongside a sleek **`PLAY ROUND`** secondary shortcut.
       - If no Career exists yet: Displays featured Course Showcase ("Play 18 Holes" / "Start Virtual Tour") with course preview photography, par/yardage preview, and featured CTAs.
   - **Right Bento Grid (`VerticalLayout/TilesRow` — Preserved 3-Column `GridContainer` Contract!):**
     - **Critical Compatibility Contract (`UH1`, `UH16`):** Keep the scene tree contract `VerticalLayout/TilesRow` (`GridContainer` with `columns == 3`) and preserve all 9 named tiles and clickable button paths (specifically ensuring `CareerTile/CareerTextBackdrop/CareerButton` and the 8 sibling `<Name>Button` nodes exist with valid accessible names/focus wrapping).
     - **Visual Upgrade Inside Each Tile:** Each of the 9 tiles renders as a rich `UIHeroBannerCard`-style button card with:
       - Full-color curated background photo (`practice_color.png`, `history_color.jpg`, `players_color.png`, `minigames_color.png`, `airways_small.png`, `putting.jpg`, `chipping.jpg`, etc.) behind a rich bottom directional dark scrim (`UH6`).
       - Crisp top-left category micro-tag (`SOLO / LOCAL`, `TOUR PRO`, `ONLINE`, `TELEMETRY`, `ROSTER`, etc.) in `Plus Jakarta Sans` `11px` tracked uppercase.
       - Top-right `UIIcons` vector icon inside a frosted slate circle (`32x32`).
       - Bottom-left bold Display title (`Barlow Condensed` `24px`) + concise 1-line descriptor (`Plus Jakarta Sans` `13px`, `COLOR_TEXT_SECONDARY`).
       - **Color-Coded Top/Left Rim Accent on Hover/Focus:**
         - `Courses` / `Range`: **Fairway Emerald** (`#10B981`)
         - `Career` / `Leaderboards`: **Championship Gold** (`#F59E0B`)
         - `Multiplayer` / `MiniGames` / `Practice`: **Pro Cyan** (`#38BDF8`)
         - `History` / `Players`: **Slate Silver** (`#94A3B8`)
       - `UIMotion.bind_card_hover` (`1.025x` scale lift + border brighten + soft shadow glow).

### Navigation & Focus Preservation
- Preserve 3x3 directional focus neighbor wrapping across `VerticalLayout/TilesRow` plus Up/Down transitions between the Top Glass Bar icon buttons, the Hero CTA, and the `TilesRow` grid (`D-pad` / Keyboard friendly).
- `UIMotion.stagger_children` gently cascades the 9 tiles on menu entrance (`35ms` step, capped cleanly).

---

## 2. Global Navigation Shell Modals

### 2.1 `AccountModal` (`UI/Account/account_modal.*`)
- Wrap content in `UIModalFrame` (`max_width = 560px`, Display header `GOLFER CLOUD & ACCOUNT`, vector `globe` icon).
- Styled `BudgetPausedBanner` (from `UI-WP-01`) anchored cleanly at top when active.
- Two clear visual states:
  - **Signed Out:** Clean tabbed toggle (`Sign In` / `Create Account`) via `UITabPills`, crisp dark recessed inputs (`#0A1019`) with `VirtualKeyboardManager` bindings, show/hide password vector toggle, and prominent Emerald primary CTA.
  - **Signed In:** Profile identity header card (avatar, handle/email badge, cloud sync LED status pill), linked guest/career sync summary, and clean Crimson secondary `Sign Out` button (`UIModalFrame.confirm` for destructive actions).

### 2.2 `LaunchMonitorConnectModal` (`UI/LaunchMonitorConnectModal/`)
- Wrap in `UIModalFrame` (`max_width = 620px`, vector `radar_wifi` icon).
- **Live Signal Cards:** Replace utilitarian rows with distinct hardware connection cards (GSPro OpenConnect, Bluetooth BLE Radar/Optic, Camera Vision, Demo/Keyboard Sim Mode).
- Each device card shows: hardware SVG icon, connection state `UIStatusPill` (`CONNECTED` emerald glow / `SCANNING` cyan / `OFFLINE` muted), IP/Port or MAC readout in `JetBrains Mono`, and one-tap Connect/Disconnect button.

### 2.3 `BatteryWarningModal` (`UI/BatteryWarningModal/`)
- Wrap in `UIModalFrame` (`max_width = 440px`, vector `battery_low` icon with Amber/Crimson accent top bar).
- Display exact battery percentage in large `JetBrains Mono` pill, clear actionable guidance, and a large 48dp `DISMISS` / `RECONNECT` footer strip.

### 2.4 `CreditsModal` (`UI/CreditsModal/`)
- Wrap in `UIModalFrame` (`max_width = 640px`, scrollable `TouchScrollHelper` panel).
- Clean two-column attribution layout: Project Credits, Course Data (`OpenStreetMap` / `OpenFairway`), Typography (`Barlow Condensed`, `Plus Jakarta Sans`, `JetBrains Mono`), and Version/Build tag in `Mono`.

### 2.5 `SessionPopUp` (`UI/SessionPopUp/`)
- Upgrade from bare popup to a broadcast **End-of-Session / Resume Prompt Card** inside `UIModalFrame`: displays quick summary metrics (shots hit / holes played / duration in `Mono`) with clear Resume vs End Session hierarchy.
