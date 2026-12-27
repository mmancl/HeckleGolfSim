# Photoreal Graphics: Detailed Implementation Outline (Single Codebase)

> [!IMPORTANT]
> **Decision this outline assumes:** move the whole game (PC, Mac, Android, iPhone/iPad) to **one Unreal Engine 5 codebase** and scale it from Low (budget phones) to Ultra (high-end PCs).
> The phone-side risk is checked early (**Gate 1**, end of Phase 2). If UE5 can't hit the low-end phone target, the fallback is still a single codebase: stay on Godot and run the same plan with Godot techniques ([Appendix C](#appendix-c--fallback-if-gate-1-fails-stay-on-godot-single-codebase)). Phases 1 and 3 are engine-agnostic, so no work is lost either way.

---

## 0. Guiding principles

1. **Most of the realism comes from data and art, the rest from the renderer.** Real lidar terrain, real tree positions, scanned turf and trees, and correct regional surroundings do most of the work. Lumen and Nanite make that data shine on Ultra; they don't replace it.
2. **One set of content, scaled per tier.** Every asset ships in a high-detail form for High/Ultra *and* a lightweight form for phones. Course data is built once and streamed at the right detail level for each tier.
3. **Courses are built from data, never hand-built per course.** You have thousands of OSM courses. The pipeline must stay automatic, with optional hand-finished "Signature" courses as showcases.
4. **Budgets before beauty.** Every tier has frame-time, memory and download budgets, enforced in automated tests from Phase 2 on.

## 1. Graphics tier targets

| | **Low** | **Medium** | **High** | **Ultra** |
|---|---|---|---|---|
| Target hardware | Android 11+, 4 GB RAM, Adreno 610 / Mali-G57 class; older iPhones | Flagship Android, recent iPhone, iPad (M-series), integrated-GPU PCs, Apple Silicon Macs | Average gaming PC: GTX 1660S / RTX 3050–3060 / RX 6600 | RTX 3070 / 4060 Ti / RX 6800 and up; RTX 4080+ for 4K |
| Target fps / resolution | 30 fps, ~70–80% scaled | 30–60 fps (60 on iPad/PC) | 60 fps @1080p–1440p | 60+ fps @1440p–4K (with upscaling) |
| Renderer | UE Mobile Forward | Mobile Deferred (phones/tablets), desktop Deferred (PC/Mac) | Desktop Deferred | Desktop Deferred |
| Geometry | Mobile LODs + impostors | Mobile LODs; Nanite on PC/Mac | Nanite | Nanite + Nanite Foliage |
| Global illumination | Sky light + pre-baked canopy/AO masks | Same + SSAO; distance-field AO on PC | Lumen (software, medium) | Lumen (hardware ray tracing, high), RT reflections |
| Shadows | 1–2 cascades, short range | 2–3 cascades | Virtual Shadow Maps | Virtual Shadow Maps (high), contact shadows |
| Grass | Turf texture + sparse near-camera cards | Medium-density near field | Dense 3D grass near field, PCG mid field | Very dense blades, fescue, wildflowers, divots |
| Trees | Impostors beyond ~60 m | Low-poly LODs + impostors | Nanite trees, wind | Nanite Foliage, per-leaf wind, subsurface scattering |
| Sky / atmosphere | Static sky texture or simple atmosphere | Sky Atmosphere | Sky Atmosphere + volumetric clouds (low) | Volumetric clouds with cloud shadows, height fog, light shafts |
| Water | Simple reflective shader | Planar/screen-space reflections | Single Layer Water | Single Layer Water + caustics + shore foam |
| Anti-aliasing / upscaling | Mobile FXAA/TAA | Mobile TAA / TSR (PC) | TSR / FSR | DLSS / FSR / XeSS + optional frame generation, DLAA |
| Course download (typical) | ~30–60 MB | ~60–120 MB | ~150–300 MB | ~300–600 MB |

> [!NOTE]
> The phone and Mac targets above are starting assumptions to confirm in Phase 0. The current Android minimum is already API 30 (Android 11), which is above UE5's minimum.

---

## 2. Phase overview

```mermaid
flowchart LR
    P0["Phase 0: Pre-production and decisions (3-4 wk)"] --> P1["Phase 1: Course Data Pipeline v2 (8-10 wk)"]
    P0 --> P2["Phase 2: UE5 foundation + vertical slice (10-12 wk)"]
    P1 --> P2
    P2 --> G1{"Gate 1: visual + phone performance go/no-go"}
    G1 -->|Go| P3["Phase 3: Art and asset library (ongoing)"]
    G1 -->|Go| P4["Phase 4: Rendering and lighting per tier (10-12 wk)"]
    G1 -->|Go| P5["Phase 5: Gameplay and UI port (6-9 mo)"]
    G1 -->|No-go| FB["Appendix C: Godot single-codebase path"]
    P4 --> P6["Phase 6: Presentation, cameras, effects (6-8 wk)"]
    P5 --> P7["Phase 7: Performance, scalability, device QA (8 wk + continuous)"]
    P6 --> P7
    P3 --> P7
    P7 --> G2{"Gate 2: parity + budgets met"}
    G2 --> P8["Phase 8: Beta, migration, launch"]
    P8 --> P9["Phase 9: Signature courses and post-launch"]
```

Rough total: **12–18 months** with a small dedicated team (see §13), with phases overlapping.

---

## Phase 0: Pre-production and decisions (3–4 weeks)

**Goal:** lock down everything that is expensive to change later.

- **Engine version:** pin a UE 5.7.x release (PCG is production-ready; Nanite Foliage is experimental, so it is an Ultra-only option behind a flag). Upgrade only between phases.
- **Visual target ("look bible"):** gather 50–100 reference photos of real courses (tee shots, approach views, greens, bunkers, tree lines, golden hour, overcast) plus competitor captures. Every later visual review compares against these.
- **Device lab:** buy or borrow the floor devices: one low-end Android (Adreno 610 / Mali-G57, 4 GB), one mid-range Android, one older iPhone, one current iPhone, one iPad, a GTX 1660S PC, an RTX 3060 PC, an RTX 4070+ PC, and an Apple Silicon Mac.
- **Performance budgets per tier:** frame time (CPU/GPU), memory (RAM/VRAM), draw calls, instance counts, texture pool, download size, load time (target < 20 s on High, < 40 s on Low).
- **Source control and build infrastructure:** UE projects are large and binary-heavy. Choose Perforce, Diversion or Git + LFS with file locking. Set up build machines for Win/Mac/Android/iOS (Unreal Horde or self-hosted GitHub Actions runners), plus shader/PSO caching in CI.
- **Legal and licensing review:**
  - UE EULA: 5% royalty above \$1M gross per product.
  - Fab/Megascans and SpeedTree asset licences.
  - Data sources: lidar licences per country, OSM ODbL attribution, imagery and 3D-tile terms (most restrict caching and baking).
- **Language split:** C++ for core systems (physics, course assembly, networking, launch monitors). Blueprints only for UI glue and tuning. UI in UMG + CommonUI so one UI works with touch, mouse and gamepad.
- **Feature inventory:** freeze a list of every current feature (see [Appendix B](#appendix-b--current-repo--ue5-port-map)) and mark each as must-have for launch, or later.

**Deliverables:** Look bible, tier spec sign-off, budget sheet, repo + CI skeleton, licence matrix, feature inventory.

---

## Phase 1: Course Data Pipeline v2 (8–10 weeks, engine-agnostic)

**Goal:** replace the in-game OSM + low-res elevation download (`OsmMapLoader.cs`) with an offline, server-side **bake** that produces a versioned **Course Package**. This is the largest single realism improvement and does not depend on the engine.

### 1.1 Ingest
- **OSM:** fairways, greens, tees, bunkers, water, cart paths, buildings, roads, woods, hole routing (reuse the parsing logic and the catalog of existing courses).
- **Elevation:** **1 m or better** lidar wherever possible:
  - US: USGS 3DEP
  - UK: Environment Agency
  - Netherlands: AHN
  - Denmark: DHM
  - Also Belgium, Spain, Finland, Norway, Japan and Australia, among others.
  - Fall back to 10–30 m global DEMs (Copernicus) with procedural micro-detail only where nothing better exists.
- **Lidar point clouds** where available (needed for trees, below).
- **Land cover / biome:** ESA WorldCover, Köppen climate zone and latitude, used to pick tree species, grass type (bent/bermuda/poa/fescue) and soil/sand colour.
- **Optional imagery** (licence permitting): colour hints and tree-species clustering. Not draped on the course; used only as input for classification.

### 1.2 Processing
- **Terrain fusion:** merge lidar with the OSM features. Flatten and shape tees, smooth greens (lidar noise removal with edge-preserving filtering), carve bunkers with realistic lips and faces, and level water surfaces.
- **Greens:** upsample to 10–25 cm with curvature-preserving interpolation. Optionally run a "green contour sharpening" pass validated against slope statistics so putting reads correctly.
- **Trees from lidar:**
  1. Build a canopy height model (surface model minus ground).
  2. Detect individual trees (local maxima + watershed segmentation).
  3. Record position, height, crown radius, and a species family guess from biome, crown shape and imagery colour.
  - Without point clouds, scatter procedurally inside OSM woods using biome rules.
- **Surface masks:** green, fringe, fairway, first cut, rough, deep rough/fescue, bunker sand, waste area, cart path (concrete/asphalt), mulch/pine straw, water, shoreline, forest floor.
- **Mowing data:** fairway stripe direction (along the hole centreline), green stripe pattern, collar rings, rough cut height.
- **Pre-baked lighting helpers (used by every tier, essential for phones):** canopy occlusion / ambient-occlusion texture, a forest-floor darkening mask, and a terrain curvature map for wear and colour variation.
- **Surroundings:** a 20–40 km low-resolution horizon heightfield from the global DEM, plus nearby buildings and roads from OSM with generic architecture tags. This replaces the generic alpine peaks.
- **Hole metadata:** tees per colour, pin positions (several per green, chosen by slope rules), yardages, hazards. Feeds the HUD, AI and flyovers.

### 1.3 Course Package format (versioned)
- `manifest.json`: version, georeference, tile grid, biome, licences/attribution, checksums.
- **Height tiles:** 16-bit, tiled with levels of detail (e.g., 1 m base, 0.25 m green insets, low-res horizon).
- **Mask tiles:** packed surface IDs + blend weights, mow direction, occlusion/curvature.
- **Instance lists:** trees, shrubs and props as compact binary (position, rotation, scale, species/variant ID).
- **Per-tier variants:** packages are split so phones only download Low/Medium detail.
- Built by a server job (containerised Python/C#/Rust tool) on demand and in batches, stored on a CDN or Firebase Storage, with cache invalidation by package version.

### 1.4 Validation
- Automated checks: green slope histograms, bunker depths, water flatness, trees not on playable surfaces, hole routing sanity.
- A visual diff tool that renders a top-down preview of each package for quick QA.
- A regression set of 25 representative courses across biomes (parkland, links, desert, tropical, mountain, coastal).

**Deliverables:** pipeline service, package spec v1, 25 validated benchmark courses, batch-rebuild path for the full catalog.

---

## Phase 2: UE5 foundation + vertical slice (10–12 weeks)

**Goal:** prove the look *and* the phone performance with one real course hole and the driving range before committing to the full port.

### 2.1 Project foundation
- Module layout: `HeckleCore` (types, settings, save data), `HecklePhysics`, `HeckleCourse` (package loader + runtime assembly), `HeckleRender` (tier management), `HeckleGame` (modes), `HeckleUI`, `HeckleOnline`, `HeckleDevices` (launch monitors).
- Scalability: custom `DeviceProfiles` + scalability groups for Low/Medium/High/Ultra, auto-detected on first launch (GPU benchmark + device lookup table) and overridable in Settings.

### 2.2 Ball physics port
- Port OpenFairway (`addons/openfairway/physics/*.cs`: aerodynamics, ball physics, surface interactions) to C++ `HecklePhysics`. Run it deterministically and separately from Chaos, with ground contact against the course heightfield and surface IDs.
- **Golden fixtures:** export about 500 shots from the current Godot build (launch data → carry, total, apex, landing angle, bounce/roll path per surface) and require the C++ port to match within set tolerances. These become permanent regression tests.

### 2.3 Runtime course assembly (the core technical risk)
UE's Landscape is mainly an editor tool, so courses generated at runtime need a custom path:
- **Terrain:** a runtime **clipmap heightfield component** (GPU-displaced grid rings centred on the camera, sampling package height tiles), plus collision built from the same tiles.
  - Prototype both a custom clipmap and a runtime mesh approach (e.g., RealtimeMeshComponent) in week 1–3 and pick one.
  - Insets give greens higher geometric density.
- **Terrain material:** samples package masks as runtime textures. Layered turf materials: per-surface albedo/normal/roughness, distance-based detail blending, mow stripes, wear and colour variation. A Runtime Virtual Texture caches the blended result on High/Ultra.
- **Scattering:** PCG graphs in runtime-generation mode (GPU nodes where possible) for grass, rough and fescue around the camera, rebuilt in streamed cells. Trees and props are placed directly from the package instance lists as instanced meshes (Nanite on desktop, LOD/impostor on phones).
- **Streaming:** cell-based load/unload by hole and camera position; asynchronous package download with a progress UI.

### 2.4 Slice content
- About 6 tree species for one biome (temperate parkland), 8 turf materials, bunker sand, water, about 15 props (tee markers, flagstick/cup, ball washer, bench, signage, range bay set).
- Sky Atmosphere + sun from real latitude/longitude/date/time, a volumetric cloud preset, exposure and colour grading tuned against the look bible.
- Simple HUD and a mock "hit test shot" button; one launch monitor connector (whichever is easiest, e.g., Garmin R10 or the generic socket API).

### 2.5 Gate 1: go / no-go
| Check | Pass criteria |
|---|---|
| Visual (Ultra) | Side-by-side blind review against the look bible and competitor captures: judged comparable to or better than Muni Golf / Infinite Tees in at least 4 of 6 standard views |
| Visual (Low) | At least as good as today's Godot Medium on the same course |
| Performance | Each tier hits its frame-time budget on its floor device for a 10-minute session (incl. thermals on phones) |
| Memory / size | Low-tier install < 250 MB base + streamed course; no out-of-memory crashes on the 4 GB Android |
| Physics | 100% of golden fixtures within tolerance |
| Load time | Course ready in < 40 s (Low) and < 20 s (High) from a cached package |

If it fails on phones only, look at mitigations first (lower Low tier, minimum 6 GB RAM devices, 30 fps lock). Fall back to Appendix C only if those are unacceptable.

---

## Phase 3: Art and asset library (starts in Phase 2, ongoing)

**Goal:** a calibrated, biome-complete library where every asset has every tier's form.

### 3.1 Asset list
- **Turf and ground (as scanned materials):**
  - Greens: bent grass, poa, bermuda/dwarf bermuda.
  - Fringe, fairway (bent/bermuda/zoysia/kikuyu), first cut, rough, fescue/native.
  - Dormant/winter variants.
  - Bunker sands (white silica, tan, red, crushed coquina), waste areas.
  - Divot mix, mulch, pine straw, bare soil, gravel, cart path concrete/asphalt, rock outcrops.
- **Trees by biome** (each with 3–5 shape variants and seasonal options):
  - Parkland: oak, maple, beech, elm, birch, willow.
  - Pines and conifers: loblolly, scots, ponderosa, spruce, cedar, cypress.
  - Tropical / coastal: palms (royal, sabal, date), live oak with moss.
  - Arid: mesquite, palo verde, cacti, juniper.
  - Links: gorse, heather, marram grass.
- **Understory:** shrubs, ornamental beds, reeds/cattails, wildflowers, ferns, fallen leaves.
- **Props:** tee markers (several styles), tee signs, flagsticks/flags/cups, ball washers, benches, trash cans, yardage markers/sprinkler heads, rakes, rope and stakes, OB/hazard stakes (white/red/yellow), carts, bridges (wood/stone), retaining walls (railway ties, stone), fences, range bays/mats/ball baskets, clubhouse modular kit, generic houses and buildings for course surroundings, golf ball (existing).
- **Water and shoreline:** water bodies, fountains, shoreline rocks and riprap.

### 3.2 Sources
Fab/Megascans (scanned surfaces, rocks and plants), SpeedTree and UE's Procedural Vegetation Editor (trees with wind), purchased prop packs, plus **custom photogrammetry or scanning of real turf** (greens/fairways are where generic libraries are weakest; scanning a few real course surfaces gives a clear edge over competitors).

### 3.3 Standards for every asset
- Physically plausible albedo (checked against reference colour charts; turf is darker and less saturated than it feels), consistent texel density, ORM texture packing.
- **Per-tier forms:**
  - Nanite source mesh for High/Ultra.
  - Low-poly LOD chain for Medium.
  - Impostor for Low and far distances.
  - Texture sets compressed to ASTC for phones and BC for PC, with tier-appropriate maximum sizes.
- Wind setup shared across tiers (one global wind field that also drives the ball-flight wind and flags).
- Each asset has a biome tag and a "placement rule" record consumed by the Phase 1 pipeline and the PCG graphs.

**Deliverables:** about 150–250 assets for launch across 6 biomes, a material library, an automated import/validation script (polygon budget, texture sizes, naming, LODs present).

---

## Phase 4: Rendering and lighting per tier (10–12 weeks)

**Goal:** make the content look real and scale it cleanly.

### 4.1 Lighting
- Physically based sun and sky; sun position from course latitude/longitude, date and time (reuse the current time-of-day settings). Physical camera exposure with gentle auto-exposure limits.
- **Ultra:** Lumen with hardware ray tracing (sky occlusion under canopies is the big visible win), ray-traced reflections on water, Virtual Shadow Maps with long range so tree shadows reach across the fairway, contact shadows for the ball and tee.
- **High:** software Lumen at medium settings, Virtual Shadow Maps.
- **Medium/Low:** sky light + the pre-baked canopy/AO masks from the Course Package, cascaded shadows with short range, SSAO where affordable.

### 4.2 Atmosphere and weather
- Sky Atmosphere, volumetric clouds (cloud shadows on Ultra), exponential height fog for aerial perspective, light shafts at low sun.
- Weather presets: clear, hazy, overcast, light rain (wet roughness/puddle masks driven by the existing rain physics), morning dew on greens, golden hour.

### 4.3 Turf rendering (what sets golf games apart)
- Mow stripes from the mow-direction mask, appearing as **view-angle-dependent brightness** (stripes swap light/dark depending on camera direction), as on a real course.
- Grass specular/sheen and backlit translucency at low sun; green surface micro-normals; collar and fringe rings; fairway-to-rough transition with blade-height blending.
- Near-camera 3D grass with interaction (ball sits down in rough; club/ball deformation hints on Ultra).
- Divots, ball marks and footprints as runtime decals (also gives gameplay feedback).

### 4.4 Water, surroundings and distance
- Single Layer Water with depth colour, shoreline foam and wetness bands; simple shaders on phones.
- The horizon heightfield from the package, shaded with biome materials + aerial perspective; OSM buildings using a modular kit; far trees as Nanite Foliage (Ultra) or impostors.
- Optional for later: Cesium-streamed photoreal 3D tiles for surroundings, only if licensing allows.

### 4.5 Post-processing and image quality
- Calibrated filmic tonemapping and one shared colour grade per time of day, gently varied by biome; light bloom; no heavy vignette.
- Anti-aliasing/upscaling per the tier table; precise ball rendering at small screen sizes (a ball-visibility helper so the ball stays readable at distance without looking fake).

### 4.6 Tier manager
- One `HeckleRender` subsystem applies each tier's settings (console variables, PCG density, instance counts, material quality switches, texture pool).
- Optional dynamic resolution and an "adaptive" mode that lowers density when frame time exceeds the budget.

**Deliverables:** all four tiers shippable on the benchmark courses; automated screenshot comparison per tier against reference images.

---

## Phase 5: Gameplay and UI port (6–9 months, runs alongside Phases 3–4)

**Goal:** full feature parity in UE5. This is the biggest effort. Port behaviour, not code: the Godot code (and its ~218 test files) serves as the specification.

### 5.1 Order of work (each step playable)
1. **Core loop:** range + course play, shot pipeline, HUD, scoring, club selection, aim/putting assists (auto-aim putt solver, gimme circles), green heatmap.
2. **Launch monitors:** port the connectors (Garmin R10, Square, FSX, Rainmaker, common/generic API). Keep the Python helpers as a sidecar process where practical. Android camera/pose features (MediaPipe pose, square camera feed) move to UE Android plugins (APL/UPL).
3. **Cameras:** golfer, putting, follow, free camera, hole flyover.
4. **Practice:** minigames (Chipping, Closest to Pin, Loft Control, Putting Practice, Shape Practice) and the Training Academy.
5. **Players and progression:** profiles, history, shot analytics/computed stats, achievements, coaching goals.
6. **Online:** Firebase auth, cloud sync, leaderboards, lobbies, online match runtime, remote shot replay. Keep the existing Firebase schema so accounts and stats carry over.
7. **Career mode:** season engine, tournaments, golfer generator, AI players, broadcast presentation, announcer/heckle audio.
8. **Custom Course Creator and the OSM course downloader**, now driven by Phase 1 packages.

### 5.2 UI
- Rebuild the 26 UI areas in UMG/CommonUI around a design-system widget library (port the current theme/fonts), with layouts for touch (phone), tablet, mouse, and gamepad/remote (sim setups).
- HUD layout customisation and keybinding manager carried over.

### 5.3 Testing
- UE Automation tests for pure logic (scoring, stats, career and tournament rules, physics fixtures, cloud merge rules).
- Functional/Gauntlet tests for scene flows (load course → hit shots → hole out) on CI for each platform.

**Deliverables:** feature parity checklist 100% for must-have items; existing users' cloud data loads correctly.

---

## Phase 6: Presentation, cameras and effects (6–8 weeks)

- **Broadcast-style cameras:** tee shot launch cam, ball-follow with smart framing, landing cam, green-side cam, putt-line cam, replays with a cinematic depth-of-field option.
- **Ball tracer** styles (TV-style smooth tracer, shot shape colour), landing markers.
- **Impact effects (Niagara):** divot turf chunks, sand splash, water splash + ripples, ball bounce puffs on firm ground, leaves when hitting trees, flag cloth simulation, pin rattle.
- **Ambient life:** birds, insects at dusk, distant carts, sprinklers (density per tier).
- **Audio** (realism is also audio): surface-specific landing/roll sounds, wind, birds by biome, crowd for career events.

---

## Phase 7: Performance, scalability and device QA (8 weeks focused, plus continuous)

- **Stutter-free play:** pre-compiled shader/pipeline caches gathered in automated play-throughs on each platform, asynchronous loading everywhere, no hitches during the shot camera.
- **Budget checks:** automated performance runs on each benchmark course per tier, with CI failing when a budget is exceeded.
- **Phones:** thermal soak tests (30 min), battery drain targets (the existing battery-warning modal stays), memory headroom, ASTC tuning, Play Asset Delivery and iOS on-demand resources for course packs.
- **PCs:** auto-detect tier accuracy, driver/vendor matrix (NVIDIA/AMD/Intel Arc), VRAM-based texture pool sizing.
- **Sim setups:** projector/ultrawide/4K output, and the low-latency path from launch monitor to ball flight (< 100 ms end to end).

### Gate 2: launch readiness
All must-have features at parity, all tier budgets green on floor devices, crash-free sessions ≥ 99.5% in beta.

---

## Phase 8: Beta, migration and launch (6–8 weeks)

- **Same store listings:** same Android package name with `version/code` continuing above the current 136, and the same iOS bundle ID, so players upgrade in place. On PC/Mac the update replaces the install.
- Closed beta (Play internal track, TestFlight, Steam beta branch or website build) with telemetry: fps per tier, load times, crashes, device mix.
- Data migration: local settings and stats import, cloud profiles unchanged.
- Release notes, store screenshots and trailers captured from Ultra.

## Phase 9: Signature courses and post-launch

- **Signature tier:** selected courses hand-finished in the UE editor on top of the auto-built package (custom clubhouse, landmark trees, exact bunker shapes, hero lighting), shipped as downloadable packs. Gives PurePlay-level showcase quality without giving up the automatic catalog.
- Seasonal and weather variety, more biomes, Nanite Foliage moving from Ultra-experimental to default once stable, regular UE version upgrades.

---

## 10. Key technical risks

| Risk | Impact | Mitigation |
|---|---|---|
| Runtime terrain/PCG quality and performance (no editor Landscape at runtime) | High | Prototype in the first 3 weeks of Phase 2; two candidate approaches; RVT caching |
| UE5 on 4 GB Android | High | Gate 1; aggressive Low tier; raise floor to 6 GB if needed |
| Shader compile stutter | Medium | Pipeline cache automation from Phase 2 onward |
| Lidar coverage gaps outside US/EU | Medium | Global DEM fallback + procedural micro-detail; mark courses as "Lidar / Standard" quality |
| Data/imagery licensing | Medium | Phase 0 licence matrix; never bake restricted imagery |
| Scope of the gameplay/UI port | High | Strict feature inventory; parity checklist; port behaviour, not code |
| Download size | Medium | Per-tier package variants, CDN, delta updates |

## 11. Team and timeline (small dedicated team)

| Role | Count | Main phases |
|---|---|---|
| Senior UE engineer (rendering/terrain) | 1 | 2, 4, 7 |
| Gameplay/UI engineer(s) | 1–2 | 2, 5, 6 |
| Data/pipeline engineer (GIS) | 1 | 1, then pipeline upkeep |
| Technical artist (materials, PCG, foliage) | 1 | 2, 3, 4 |
| Environment artist / asset curation | 0.5–1 | 3, 9 |
| QA (device lab) | 0.5 | 2, 7, 8 |

AI-assisted development speeds up code porting (Phase 5) a lot. It speeds up rendering look-dev and art much less.

| Months | Main activity |
|---|---|
| 0–1 | Phase 0 |
| 1–3 | Phase 1 + Phase 2 start |
| 3–4 | Vertical slice → **Gate 1** |
| 4–12 | Phases 3, 4, 5 in parallel; Phase 6 from about month 9 |
| 12–15 | Phase 7 → **Gate 2** |
| 15–17 | Phase 8 launch |

---

## Appendix A: Quality checklist for "photoreal" reviews

Use the same 6 standard views on every benchmark course, at every tier:
1. Tee shot (golfer's view)
2. Fairway approach (~150 yd)
3. Green-side chip
4. Putting view (low, across the green)
5. Ball-flight follow cam at apex
6. Aerial hole flyover at golden hour

For each view, check:
- Grass reads as grass at 1 m and at 200 m.
- No uniform walls of trees.
- Shadows have soft edges and reach the full distance.
- Distant landscape fits the region.
- No visible LOD popping.
- Colours match the reference photos.
- The ball stays readable.

## Appendix B: Current repo → UE5 port map

| Current (Godot) | UE5 target |
|---|---|
| `Courses/OsmMapLoader.cs`, `CachedCourseAssets.cs`, `Courses/Catalog`, `CachedGeometry` | Phase 1 bake service + `HeckleCourse` package loader |
| `HighFidelity/*` (procedural trees/grass/enhancers, 12k lines) | Replaced by the asset library + PCG graphs + tier manager (not ported) |
| `Courses/Environments/shaders/*` (41 shaders) | Layered turf/water/foliage master materials (only the ideas reused) |
| `addons/openfairway/physics/*.cs` | `HecklePhysics` (C++) + golden fixtures |
| `Player/ball.gd`, `ball_trail.gd`, `player.gd`, `remote_shot_replayer.gd` | Ball pawn, tracer component, player controller, replay system |
| `addons/launch_monitors/*` (C#/Python), `square_camera_feed`, MediaPipe plugin | `HeckleDevices` (C++), Python sidecar, Android/iOS plugins |
| `Courses/CoursePlay`, `Courses/Range`, `Courses/Minigames/*`, `Courses/Training` | Game modes in `HeckleGame` |
| `Utils/career_*`, `tournament_service`, `computer_player_ai`, `career_golfer_generator` | Career subsystem (C++ logic, data assets) |
| `Utils/MultiplayerManager`, `online_*`, `cloud_auth`, `cloud_sync`, leaderboards | `HeckleOnline` (Firebase REST/SDK, same schema) |
| `Utils/shot_analytics_engine`, `computed_stats_engine`, `AchievementManager` | Stats/achievements subsystems |
| `Utils/hole_flyover_camera`, `free_camera`, `UI/GolferCamera`, `UI/PuttingCamera` | Camera system (Phase 6) |
| `UI/*` (26 areas), `UI/theme`, `hud_layout_manager`, `keybinding_manager` | UMG/CommonUI design system + screens |
| `addons/announcer` | Announcer/heckle audio system (MetaSounds) |
| `Utils/mobile_performance.gd` (tier logic) | `HeckleRender` tier manager + device profiles |
| `tests/*` (218 files) | Behaviour spec → UE Automation + Gauntlet tests |

## Appendix C: Fallback if Gate 1 fails (stay on Godot, single codebase)

Phases 0, 1, 3 and most of 6–8 stay the same; course packages and assets are engine-agnostic (glTF + textures). The Godot-specific changes:
- **Terrain:** runtime clipmap terrain fed by package tiles (replacing the single large mesh); greens inset meshes.
- **Foliage:** scanned trees with octahedral impostors (the impostor addon already exists), GPU-instanced grass per cell, distance-faded density.
- **Lighting (Ultra):** Forward+ with SDFGI (tuned for outdoor scenes) or SSIL, volumetric fog for aerial perspective, high-resolution directional shadows with tuned cascades, TAA + FSR2 in place of MSAA, the new Hi-Z screen-space reflections for water.
- **Phones:** the existing Mobile renderer + pre-baked canopy/AO masks from packages.
- **Expected result:** a large improvement over today and competitive with the mid-tier sims, but Ultra will not match UE5's Nanite/Lumen/VSM level on foliage density, distant shadows and sky occlusion.
