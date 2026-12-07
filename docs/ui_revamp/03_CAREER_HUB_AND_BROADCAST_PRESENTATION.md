# UI-WP-03: Career Hub & Broadcast Presentation Overhaul

**Owner Paths:**
- `UI/CareerMode/career_hub.tscn`, `UI/CareerMode/career_hub.gd`
- `UI/CareerMode/career_vault_panel.gd`
- `UI/CareerMode/career_tour_central_tab.gd`
- `UI/CareerMode/career_schedule_standings_tab.gd`
- `UI/CareerMode/career_rivals_tab.gd`
- `UI/CareerMode/career_caddie_lab_tab.gd`
- `UI/CareerMode/career_legacy_trophy_tab.gd`
- `UI/CareerMode/Broadcast/career_post_round_ceremony.gd`
- *(Note: `UI/CareerMode/Broadcast/career_broadcast_hud.gd` is owned by `UI-WP-06` to guarantee zero top-right collision with the CoursePlay HUD)*

**Depends On:** `UI-WP-01`

---

## 1. Why Career Mode Needs Excitement
Right now Career Mode is functionally complete (`WP-01`..`WP-06`), yet every tab renders uniform stacked `StyleBoxFlat` rectangles (`0x0f1826`) over raw text with zero photography, tiny text tables, Unicode emoji trophies/swords, and dense unstyled forms. It reads like a database inspector instead of an intense **Road to the Tour** sports career.

---

## 2. Career Hub Outer Broadcast Frame (`career_hub.tscn` / `career_hub.gd`)
1. **Preserve Critical Contracts:** Keep tab routing IDs (`tour_central`, `schedule`, `rivals`, `caddie_lab`, `legacy`), `_vault_panel` slot toggle, `pending_hub_return_context` ceremony trigger, and `back_to_main_menu` handling.
2. **Tier-Adaptive Atmospheric Backdrop:**
   - Subtle color shift across tiers behind dark obsidian scrim (`Korn Ferry / Regional` Cool Cyan tint -> `Tour Rookie` Fairway Emerald tint -> `Championship` Gold aura -> `Major Week` Rich Championship Amber glow).
3. **Top Broadcast Shell Header (`68px`):**
   - Left: `UIShellHeader` Back button (`MAIN MENU`), Tour Season Title (`SEASON 01 • KORNFERRY / TOUR PRO` in `Barlow Condensed` Bold).
   - Center: `UITabPills` with crisp `UIIcons` vector icons (`flag_pin` Tour Central, `calendar` Schedule & Standings, `swords` Rivals, `target_reticle` Caddie Lab, `trophy` Legacy & Vault). D-pad `LB/RB` (or Left/Right focus) switches tabs smoothly with fade-slide transition.
   - Right Floating Bio Strip: Compact Career Wallet pill (`$1,250,000` in `Mono` Gold), Active FedEx Rank pill (`#12`), OWGR pill (`#18`), and quick `SWITCH CAREER` vault button.

---

## 3. Career Passport Vault & Creation Wizard (`career_vault_panel.gd`)

### 3.1 Saved Career Cards ("Passport Collection")
- Replace plain text slot rows with horizontal/grid **Golfer Passport Cards** (`min_width 340px`, hover-lifted):
  - Top accent bar colored by Career Tier + circular Avatar (`avatar_1..10.svg`).
  - Large `Barlow Condensed` Golfer Name + Tour Card Status badge (`TOUR PRO`, `AMATEUR`, `VETERAN`).
  - 3-column `JetBrains Mono` stat strip: `WINS`, `CAREER EARNINGS`, `FEDEX RANK`.
  - Next Scheduled Event chip + quick **`RESUME CAREER`** Emerald CTA and subtle trash icon button (triggers `UIModalFrame.confirm` instead of stock popup).

### 3.2 Guided 3-Step Visual Creation Wizard (Instead of One Long Wall of Controls)
- Step indicator pills at top (`1. IDENTITY` -> `2. TOUR TIER & FORMAT` -> `3. DIFFICULTY & LAUNCH`):
  - **Step 1:** Golfer Name (`VirtualKeyboardManager`), Visual Avatar Carousel (`avatar_1..10.svg` selectable cards), Playstyle Tag / Archetype preview (`PowerBomber`, `FairwaySurgeon`, `Scrambler`), Tour Universe Seed toggle.
  - **Step 2:** Visual **Tier Selection Cards** (`Q-School Qualifier`, `Contender Tour`, `Pro World Tour`) showing Round Length badges (`18H`/`36H`/`72H`), Purse scale, and Field Strength meter.
  - **Step 3:** AI Field Difficulty & Putting Rules cards (Visual slider + summary chips: Cut Line behavior, Wind intensity, AI Rival aggression) -> **`SIGN TOUR CARD & BEGIN`** glowing Emerald button.

---

## 4. Tab-by-Tab Broadcast Transformation

### 4.1 Tour Central (`career_tour_central_tab.gd`) — *"Sports Illustrated Event Poster"*
Split into an asymmetric **65% Hero Event Poster / 35% Season Pulse** layout:
- **Left: Championship Event Hero Banner (`UIHeroBannerCard`):**
  - Full-bleed course/biome photo (`airways_small.png`, pine/links/desert/tropical hero art) under rich diagonal scrim (`UH6`).
  - Top badge row: `MAJOR CHAMPIONSHIP` (Gold pulse) or `REGULAR TOUR EVENT` (Cyan), `ROUND X OF Y`, Field Size chip (`156 PLAYERS`), Purse badge (`$20,000,000` in `Mono` Gold).
  - Huge `Barlow Condensed` `40px` Tournament & Venue Title (`THE EMERALD INVITATIONAL • CABO LINKS`).
  - Bottom course conditions strip (Par, Yardage, Wind forecast SVG + speed, Green Speed stimp) + oversized Emerald **`TEE OFF ROUND X`** CTA button + subtle Secondary **`SIMULATE / ADVANCE`** action if applicable.
- **Right Column (Live Season Pulse):**
  - **FedEx / Tour Card Standing Thermometer:** Sleek custom progress gauge bar showing current Rank vs Cut Zone (`125`) / Tour Card lock (`70`) / Top-30 Playoff Tour Championship line with glowing animated dot indicator.
  - **Headline Ticker & Active Rival Callout Card:** 1-2 tight story headlines ("Rival Jordan Vance leads after -5 opening 67") with click-to-jump to Rivals tab.
  - **Active Sponsor Contract Card:** Sponsor logo/badge, active objective progress bar (e.g., `Top-10 Finishes: 2 / 3`), and payout bonus chip.

### 4.2 Schedule & Standings (`career_schedule_standings_tab.gd`) — *"Broadcast Leaderboard & Calendar"*
Sub-view toggle (`Schedule Timeline` | `FedEx Standings` | `World Rankings OWGR`) styled via `UITabPills`:
- **Schedule Timeline:** Horizontal/vertical Season Event Cards with clear status ribbons (`COMPLETED` with winner + player finish pill in Gold/Silver/Bronze, `LIVE NOW` glowing Emerald border, `UPCOMING`), Major events rendered with double-width Gold Trophy banner treatment.
- **Broadcast Leaderboards (Standings & OWGR):**
  - Styled pro-broadcast table rows (`#0D1520` / `#111B29` zebra alternation, **Player row pinned/highlighted with Emerald left border** and subtle Emerald wash).
  - Top 3 ranks carry Gold/Silver/Bronze medal badges (`UIIcons` `medal_star`).
  - All scores (`-12`, `E`, `+2`), points, OWGR averages, and purses locked in `JetBrains Mono` right-aligned columns (`UH5`).
  - Clicking any AI Pro opens the **Scouting Radar Modal** inside `UIModalFrame` with custom-drawn 6-axis Radar Spider Chart (`Power`, `Accuracy`, `Approach`, `Short Game`, `Putting`, `Clutch`), country badge, season stats, and Head-to-Head record vs Player.

### 4.3 Rivals (`career_rivals_tab.gd`) — *"Fight-Night Split Vs. Showdown"*
- **Active Head-to-Head Hero Card:** Dramatic split screen: Left Player Avatar & Form vs Center VS Emblem & Tension Meter bar vs Right Rival Avatar & Quote Bubble (`"Let's see if your irons hold up on 17."`).
- **Tension Level Progress Bar:** 5 segmented neon crimson/gold bars (`RIVALRY HEAT: FIERCE`).
- **Season Tale-of-the-Tape:** Side-by-side comparison bars (`AVG SCORE`, `DRIVING DIST`, `GIR %`, `PUTTS/ROUND`, `H2H W-L`).
- **Boss Match / Featured Showdown List Below:** Clear bounty reward badges (Tour Wallet bonus, prestige points, unlockable gear) on Rival Boss challenges.

### 4.4 Caddie Lab (`career_caddie_lab_tab.gd`) — *"Equipment & Prep Telemetry Bay"*
- Visual **Upgrade Slot Cards** (Bag / Driver Fitting, Iron Forged Matrix, Wedge Grind, Putting Laser Read, Mental Focus, Weather Prep) replacing generic text rows:
  - Segmented Tier pips (`1..5`), SVG equipment icon, crisp stat delta preview (`+3% Dispersion Tightness -> +5%` highlighted in Emerald), current Tour Wallet balance check, and crisp Buy/Equip button states.
- **Course Strategy Notebook Panel:** Hole-by-hole difficulty highlights & recommended club gap focus using Caddie AI advice.

### 4.5 Legacy & Trophy Room (`career_legacy_trophy_tab.gd`) — *"Championship Display Case"*
- **4-Major Grand Slam Showcase Wall:** Four bespoke pedestal cards representing the 4 fictional Majors with custom-drawn vector SVG Trophy silhouettes (`trophy` / bespoke chalice icons) — **Unlocked** trophies shine in metallic Gold gradient with Winning Score (`-16`), Year, and Venue engraved; **Locked** trophies show brushed dark slate silhouettes with dashed Gold rim (`UNCLAIMED`).
- **Career Milestone Grid & Hall of Fame Ledger:** Career Earnings counter animated via `UIMotion.animate_number`, Total Wins, Low Round Record, Aces/Albatrosses, Streak records, plus Historical Season Champions archive cards.

---

## 5. Post-Round Broadcast Ceremony (`career_post_round_ceremony.gd`)
Upgrade from plain result overlay into a **2-beat TV Broadcast Recap Ceremony**:
1. **Beat 1 (Scorecard Stamp & Leaderboard Shift):** Round Scorecard summary strip + Animated Rank delta (`#28 -> #14  ▲ +14 Spots` in bright Emerald using `UIMotion`) + Purse Earned count-up + Sponsor Objective Checkmarks popping sequentially.
2. **Beat 2 (Rival Result & Newspaper Headline):** Head-to-Head Win/Loss verdict vs rival + Championship/Cut status banner + Clear Footer CTAs (`VIEW STANDINGS`, `CONTINUE TO NEXT EVENT`).
- Zero blocking stock popups; strict `UIModalFrame` / focus trap compliance (`UH8`).
