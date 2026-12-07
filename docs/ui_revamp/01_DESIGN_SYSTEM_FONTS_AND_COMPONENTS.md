# UI-WP-01: Design System, Fonts, Vector Icons, Motion & Base Components

**Owner Paths:**
- `assets/fonts/` (new bundled font files + attribution `LICENSE.txt`)
- `assets/icons/ui/` (new crisp single-color SVG icon set, `24x24` viewBox)
- `UI/theme/theme_manager.gd` (and optional `UI/theme/broadcast_theme.tres` / shaders)
- `UI/Components/` (new reusable UI primitives: `ui_motion.gd`, `ui_icons.gd`, `ui_shell_header.tscn/.gd`, `ui_hero_banner_card.tscn/.gd`, `ui_modal_frame.tscn/.gd`, `ui_toast.tscn/.gd`, `ui_tab_pills.gd`, `ui_status_pill.gd`)
- `UI/Account/budget_paused_banner.tscn` & `UI/Account/budget_paused_banner.gd` (shared banner upgrade)
- `tests/test_ui_design_system.gd` (new targeted unit test suite)

**Depends On:** None (Foundation work package; must finish before `UI-WP-02`..`UI-WP-06`).

---

## 1. Visual Goal & Role in Overhaul
Establish the visual backbone of the **Modern Sports Broadcast & Pro Sim** overhaul so every screen inherits cohesive typography, layered obsidian-slate depth, sharp vector iconography, animated interactions, and uniform modals without duplicating `StyleBoxFlat` boilerplate.

---

## 2. Typography Stack (`assets/fonts/`)
Download and commit permissive **SIL Open Font License (OFL 1.1)** font binaries under `assets/fonts/` (plus `assets/fonts/OFL_LICENSES.txt`):

| Role | Font Family | Files | Usage |
| :--- | :--- | :--- | :--- |
| **Display** | **Barlow Condensed** | `BarlowCondensed-SemiBold.ttf`, `BarlowCondensed-Bold.ttf`, `BarlowCondensed-ExtraBold.ttf` | Hero titles, Main Menu tile headers, TV Broadcast Hole Bug, Event Posters, Modal Headers, Rank Numbers |
| **UI Sans** | **Plus Jakarta Sans** | `PlusJakartaSans-Regular.ttf`, `PlusJakartaSans-Medium.ttf`, `PlusJakartaSans-SemiBold.ttf`, `PlusJakartaSans-Bold.ttf` | Navigation labels, buttons, descriptions, settings rows, club names, dialogs |
| **Telemetry Mono** | **JetBrains Mono** | `JetBrainsMono-Medium.ttf`, `JetBrainsMono-Bold.ttf` | Launch monitor telemetry (`DataPanel`), yardages, wind speed, Strokes Gained, OWGR decimals, Scorecard digits |

### Type Scale Tokens (in `ThemeManager`)
- `FONT_SIZE_HERO = 42` (Display ExtraBold, `-0.02em` tight tracking / uppercase option)
- `FONT_SIZE_H1 = 30` (Display Bold)
- `FONT_SIZE_H2 = 22` (Display SemiBold / UI Bold)
- `FONT_SIZE_H3 = 17` (UI SemiBold)
- `FONT_SIZE_BODY = 15` (UI Regular/Medium)
- `FONT_SIZE_CAPTION = 12` (UI SemiBold uppercase tracked micro-labels, e.g., `BALL SPEED`, `TOUR STANDINGS`)
- `FONT_SIZE_TELEMETRY_LG = 28` (Mono Bold — `DataPanel` readouts, Broadcast Score)
- `FONT_SIZE_TELEMETRY_MD = 18` (Mono Medium — Yards to Pin, Hole Par, Standings columns)
- `FONT_SIZE_TELEMETRY_SM = 13` (Mono Medium — Scorecard numbers, splits)

All font helpers return `FontFile` singletons cleanly (`ThemeManager.get_display_font()`, `get_ui_font()`, `get_mono_font()`) with graceful fallback to `ThemeDB.fallback_font` in headless test environments if a resource isn't loaded yet.

---

## 3. Color Palette & Surface Elevation Tokens (`ThemeManager` v2)

### 3.1 Foundation Surfaces
- `COLOR_BG_OBSIDIAN = Color("#070C12")` — Root deepest canvas
- `COLOR_BG_SLATE = Color("#0D1520")` — Primary content surface
- `COLOR_SURFACE_CARD = Color("#131F2E")` — Standard resting card (`alpha 0.92` on glass variant)
- `COLOR_SURFACE_CARD_HOVER = Color("#1A2B40")` — Elevated hover/focus surface
- `COLOR_SURFACE_RECESSED = Color("#0A1019")` — Inputs, table wells, inactive pill tracks
- `COLOR_SURFACE_GLASS = Color("#0F1A28E8")` — Floating header pills, HUD pods

### 3.2 Rim Borders & Separators
- `COLOR_BORDER_SUBTLE = Color("#94A3B826")` (`~15%` cool slate hairline)
- `COLOR_BORDER_STRONG = Color("#94A3B84D")` (`~30%` active card border)
- `COLOR_BORDER_FOCUS = Color("#38BDF8")` (`2px` Pro-Cyan focus ring for D-pad/keyboard)
- `COLOR_BORDER_GOLD_FOCUS = Color("#F59E0B")` (Championship focus ring in Career/Tournament screens)

### 3.3 Broadcast Accents
- `COLOR_ACCENT_EMERALD = Color("#10B981")` / Hover `#34D399` / Dark `#065F46`
- `COLOR_ACCENT_GOLD = Color("#F59E0B")` / Bright `#FBBF24` / Dark `#78350F`
- `COLOR_ACCENT_CYAN = Color("#38BDF8")` / Bright `#7DD3FC` / Dark `#0369A1`
- `COLOR_ACCENT_CRIMSON = Color("#EF4444")` / Bright `#F87171` / Dark `#7F1D1D`
- `COLOR_TEXT_PRIMARY = Color("#F8FAFC")`
- `COLOR_TEXT_SECONDARY = Color("#CBD5E1")`
- `COLOR_TEXT_MUTED = Color("#64748B")`

### 3.4 Backward Compatibility Guarantee (`UH10`)
Keep **all** existing `ThemeManager` constants (`COLOR_BG_OVERLAY`, `COLOR_GLASS_PANEL`, `COLOR_PRIMARY_*`, etc.) aliased to matching new tokens and keep all existing public `apply_*` signatures functioning with enhanced styling (`shadow_size = 8`, subtle `shadow_color = Color(0, 0, 0, 0.38)`, top corner radius `12`, `content_margin_*`, high-contrast `focus` StyleBox). Add new v2 helpers cleanly:
- `apply_broadcast_card_style(panel, accent_color = Color.TRANSPARENT, elevated = false)`
- `apply_glass_pill_style(panel, border_color = COLOR_BORDER_SUBTLE)`
- `apply_pill_tab_style(button, active_accent = COLOR_ACCENT_EMERALD)`
- `apply_table_header_style(control)` / `apply_table_row_style(panel, is_even, is_highlighted)`
- `create_vertical_scrim_texture(top_alpha, mid_alpha, bottom_alpha)` (reusable `GradientTexture2D` for card photo overlays, avoiding expensive per-card shaders per `UH13`)

---

## 4. Vector SVG Icon Registry (`assets/icons/ui/` & `UI/Components/ui_icons.gd`)
Eliminate all Unicode emojis across UI menus and HUD (`UH4`). Ship crisp `24x24` `stroke="currentColor"` or solid white SVGs tinted via `TextureRect.modulate` / `Button.add_theme_color_override("icon_normal_color", ...)`:

**Required Icon Set (`>= 32` SVGs):**
- **Navigation / Actions:** `arrow_left`, `close`, `chevron_right`, `chevron_down`, `plus`, `trash`, `edit`, `refresh`, `search`, `filter`, `settings`, `info`, `lock`, `unlock`, `check`, `warning`, `eye`
- **Golf & Broadcast:** `flag_pin`, `golf_ball`, `golf_bag`, `trophy`, `medal_star`, `crown`, `swords` (rivals), `target_reticle` (practice/CTP), `wind_arrow`, `elevation_up`, `elevation_down`, `rangefinder`
- **Sim & Hardware:** `radar_wifi` (launch monitor), `bluetooth`, `battery_low`, `camera_eye`, `users_group`, `user_avatar`, `globe`, `calendar`, `chart_bars`, `leaderboard_podium`, `volume_on`, `play_triangle`

**`UIIcons` (`class_name UIIcons`):**
- `static func get_icon(icon_id: String) -> Texture2D` (cached dictionary lookup with graceful fallback blank/dot texture if missing in tests)
- `static func create_icon_rect(icon_id: String, size_px: int = 20, tint: Color = Color.WHITE) -> TextureRect`
- `static func apply_button_icon(btn: Button, icon_id: String, size_px: int = 18) -> void`

---

## 5. Choreography & Micro-Interaction Library (`UI/Components/ui_motion.gd`)
`class_name UIMotion`: lightweight tween utilities strictly following `UH7` (bound via `target.create_tween()`, safe `is_instance_valid`, reduced-motion check):
- `static func bind_card_hover(control: Control, scale_hover: float = 1.025, lift_px: float = -3.0) -> void`: Connects `mouse_entered`, `mouse_exited`, `focus_entered`, `focus_exited`, `button_down`, `button_up` to `pivot_offset` center scale + subtle modulate brighten (`140ms`, `TRANS_CUBIC`, `EASE_OUT`). Press scales slightly down to `0.98` (`70ms`) for crisp tactile snap.
- `static func fade_slide_in(control: Control, offset_y: float = 14.0, duration: float = 0.20, delay: float = 0.0) -> void`: Sets initial `modulate.a = 0`, animates opacity & subtle slide-up entrance.
- `static func stagger_children(container: Container, step_delay: float = 0.035, max_items: int = 10) -> void`: Smooth cascade entrance when switching menus or tabs.
- `static func animate_number(label: Label, from_val: float, to_val: float, format_str: String = "%d", duration: float = 0.45) -> void`: Smooth score/wallet/XP count-up using `create_tween().tween_method`.

---

## 6. Reusable Shell Primitives (`UI/Components/`)
1. **`UIShellHeader` (`ui_shell_header.tscn/.gd`):**
   - Floating sleek `64px` top broadcast bar with `Back` button pill (SVG chevron + "BACK"), Display Title + optional uppercase subtitle breadcrumb, an extensible right-side `ActionsSlot` HBoxContainer, and optional persistent status pills (Launch Monitor LED + Active Golfer chip).
   - Emits `back_pressed` signal; supports Escape/`ui_cancel` handling hook.
2. **`UIHeroBannerCard` (`ui_hero_banner_card.tscn/.gd`):**
   - Styled photographic banner card (`TextureRect` `EXPAND_IGNORE_SIZE` + `STRETCH_KEEP_ASPECT_COVERED` -> `GradientTexture2D` dark vignette -> foreground slot with category badge pill, Display title, body subtitle, and `UIMotion.bind_card_hover`).
3. **`UIModalFrame` (`ui_modal_frame.tscn/.gd`):**
   - Replaces all raw `ConfirmationDialog` / `AcceptDialog` / unstyled dark modal boxes (`UH2`, `UH8`).
   - Fullscreen dim scrim (`#05080ECC`, optional lightweight frosted blur pass only on modal scrim per `UH13`), centered obsidian-slate card (`max_width` configurable, e.g., `520px` confirm or `860px` wizard), accent top stripe, Display header + close `X` icon button, scrollable body slot, and footer button strip (`Cancel` secondary + `Confirm` primary emerald/crimson).
   - Automatically calls `UIFocusGuard.push_lock(self)` on `open()` and `UIFocusGuard.pop_lock(self)` on `close()` / `_exit_tree()`, capturing initial button focus and restoring prior focus on close.
   - Convenience helper: `UIModalFrame.confirm(parent, title, message, confirm_text = "Confirm", is_danger = false, on_confirm: Callable)`.
4. **`UITabPills` (`ui_tab_pills.gd`):**
   - Broadcast-style segmented pill selector replacing plain `TabBar`s (`rounded track #0A1019`, animated or crisp emerald/gold active pill, `focus_mode = FOCUS_ALL`, D-pad Left/Right support).
5. **`UIStatusPill` (`ui_status_pill.gd`):**
   - Reusable badge chip with optional animated/colored `8px` LED dot + vector icon + Mono/Sans label (used for Launch Monitor `CONNECTED` / `READY`, Tour Card status, Wind, Battery).
6. **`UIToast` (`ui_toast.gd`):**
   - Top-center slide-down broadcast alert pill (`Info` cyan, `Success` emerald, `Warning` gold, `Error` crimson) auto-dismissing cleanly with zero input interception.
7. **`BudgetPausedBanner` Upgrade (`UI/Account/budget_paused_banner.tscn/.gd`):**
   - Sleek crimson/amber broadcast alert bar using `UIIcons` warning SVG and clean action button styling so `UI-WP-02` and `UI-WP-04` share the restyled component without conflict.

---

## 7. Targeted Unit Tests (`tests/test_ui_design_system.gd`)
- Verify all 3 font family getters resolve non-null `Font` objects (`Barlow Condensed`, `Plus Jakarta Sans`, `JetBrains Mono` in loaded project).
- Verify all listed SVG IDs in `UIIcons` return valid `Texture2D` instances (`UH4`).
- Verify `ThemeManager` backward compatibility: old `COLOR_*` constants and `apply_*` helper methods run cleanly without errors (`UH10`).
- Verify `UIModalFrame` acquires and releases `UIFocusGuard` lock cleanly across open -> close and abrupt `queue_free()` (`UH8`).
- Verify `UIMotion` safely handles early `queue_free()` on an animating node (`UH7`).
