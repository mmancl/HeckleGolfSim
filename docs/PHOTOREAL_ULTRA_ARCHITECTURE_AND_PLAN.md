# Heckle Golf Sim — Photorealistic Ultra Graphics Review & Implementation Plan

> **Review Date:** December 2026  
> **Codebase Snapshot:** v0.208.0 (`Godot 4.7`, C# + GDScript, ~488 scripts / ~202,925 LOC excluding third-party addons, 6,861 cached OSM courses)  
> **Scope:** Independent, unbiased technical audit comparing **Godot 4.7**, **Unreal Engine 5 (5.6–5.8)**, and **Unity 6**, plus a concrete phased engineering plan to bring **Ultra** graphics to true AAA photorealism while keeping **Low/Medium** fast on low-end Android/iPhone/iPad and **High** smooth on average PCs.

---

## 1. Executive Summary & Engine Verdict

### Short Answer: Should You Switch Engines?

**No — do not switch to Unity, and do not do a blind all-or-nothing rewrite into Unreal Engine 5 right now.**

Instead, execute a **Two-Track, Asset-First Strategy**:

1. **Track A (Immediate — Godot 4.7, ~14–20 weeks):** Fix the **actual root causes** behind why Ultra looks "CG/gamey" today — which are roughly **70% data/asset/pipeline bottlenecks** and **30% rendering-engine feature ceiling**. Upgrading elevation fidelity, replacing procedural/low-res foliage with free Quixel Megascans/Megaplants & authored hero meshes, removing fake shader-baked lighting hacks, fixing broken uncompressed/non-mipmapped texture imports, adding real water reflections + volumetric clouds + LOD/impostors + course storytelling props, and enabling Godot 4.7's Forward+ / upscaling / optional hardware Vulkan RT tooling closes **~75–85% of the perceived gap** with zero rewrite risk.
2. **Track B (Data-Driven Decision Gate after Track A):** Only if side-by-side benchmark captures *after* Track A still fall short of your commercial target against UE5 simulators (**Infinite Tees**, **ShotForge**, **Uneekor GAMEDAY**, **Golfzon**), build an **optional UE5 Desktop Cinema Client** (PC-only Ultra renderer) that consumes the **exact same engine-agnostic course/heightfield/mask/glTF asset pipeline** and Firebase cloud backend. **Never port the mobile app, Career Hub, 18K-LOC launch-monitor stack, or UI suite** to UE5.

### Why Switching Blindly Fails Today

| Dimension | **Stay on Godot 4.7 (Track A)** | **Switch to Unreal Engine 5 (5.6–5.8)** | **Switch to Unity 6** |
| :--- | :--- | :--- | :--- |
| **Peak Ultra Photorealism Ceiling** | **High rasterized AAA** (AgX, Forward+, SSIL, VoxelGI, planar reflections, volumetric clouds, FSR 2.2) + optional **Godot 4.7 Vulkan RT** (`BLAS`/`TLAS` compositor effects) & stock **DLSS/Reflex** GDExtension or `NVIDIA-RTX/godot` fork. No built-in Nanite/VSM/Lumen. | **Highest out-of-the-box ceiling.** Lumen dynamic GI/reflections, Nanite micro-geometry & foliage, Virtual Shadow Maps (VSM) crisp canopy shadows to the horizon, Substrate, PCG biome scattering, SkyAtmosphere + VolumetricCloud. | **Medium-High (split pipeline).** HDRP offers RT/APV/volumetric clouds, but lacks UE5's Nanite/VSM ceiling and Fab/Megascans momentum. |
| **Why Competitors Look Better** | N/A — Heckle *already* lacks LiDAR terrain density, Megascans/SpeedTree hero assets, biome diversity, props, and calibrated PBR lighting. | Infinite Tees (UE5 + LiDAR Superintendent), ShotForge (UE 5.8 + dynamic real-world courses), Uneekor GAMEDAY (UE5), Golfzon (UE) all combine **UE5 + real LiDAR/DEM + high-end scanned/authored assets**. | GSPro (older Unity) looks great largely due to **course designer assets, lighting calibration, grass/tree packs, and LiDAR**, not raw engine magic. |
| **Low-End Android / iOS Support** | **Best fit.** Single codebase; native `Mobile` renderer already configured in [project.godot](file:///c:/Users/micha/Repositories/HeckleGolfSim/project.godot). Small binary, low RAM/thermal footprint. | **High friction.** Lumen/Nanite must be turned off; requires separate mobile render path, `DefaultDeviceProfiles.ini` tuning, heavy thermal throttling management, ~150–300 MB+ baseline binary bloat, 16 KB page/NDK constraints. | **Dual-pipeline tax.** Ultra requires **HDRP**; low-end mobile requires **URP** — forcing two separate shader/material/lighting stacks. |
| **Codebase Porting Cost** | **\$0 / 0 months rewrite.** Keep 100% of existing game systems, native plugins, and 6,861 cached courses. | **12–24+ months (multi-engineer)** to rewrite 202,925 LOC + rebuild `MediaPipePosePlugin.aar`, `square_camera_feed`, `AndroidTTS.cs`, and UI. | **10–18+ months**, still leaves two render pipelines (HDRP vs URP) and weaker photoreal ceiling than UE5. |
| **Verdict** | **Recommended now (Track A)** | **Viable later *only* as PC-only Ultra client (Track B)** | **Eliminate — worst trade-off of the three** |

### Measured Porting Footprint (Why Rewrite Cost Is Huge)

From direct measurement of this repository (excluding third-party addons `phantom_camera`, `terrain_3d`, etc.): **488 scripts, 202,925 lines of code**, plus **6,861 pre-cached OSM courses** in `Courses/CachedGeometry/`:

| Subsystem | Files | Lines of Code | Porting Complexity |
| :--- | ---: | ---: | :--- |
| `addons/launch_monitors` (FSX, Garmin, R10, Rainmaker, Square) | 48 | 18,099 | Very High (BLE/TCP/UDP + native `square_camera_feed` plugin) |
| `Courses/OsmMapLoader.cs` | 1 | 13,793 | Very High (OSM/DEM/elevation/spline/building/tree generator) |
| `Courses/CoursePlay` + `Minigames` + `Range` + `Training` | 19 | 40,486 | Very High (gameplay, scoring, cameras, shot loops) |
| `UI/*` (Career, Players, Settings, Shot Analysis, Cameras, HUD, KB) | ~70+ | ~48,000+ | Very High (responsive desktop + touch + simulator-bay UX) |
| `Utils/Cloud` + `MultiplayerManager` + `Career` | 25 | 16,780 | High (Firebase auth, sync, tournaments, online replay) |
| `addons/openfairway` (shot physics) | 23 | 3,378 | Moderate (math is portable, physics tuning must match 1:1) |
| Native platform plugins (`MediaPipePosePlugin.aar`, `AndroidTTS.cs`) | — | Native | High (full Android/iOS rebuild) |

> **Key Insight:** If you ported Heckle to UE5 tomorrow while keeping its current 128×128 elevation cache, procedural 2.8k-poly Cosmo trees, zero storytelling props, and raw vertex-colored OSM buildings, **it would still look fake inside UE5.** Fixing data, assets, and lighting physics comes first regardless of engine — and every asset/data investment made in Track A transfers directly to UE5 if you ever pull the Track B trigger.

---

## 2. Evidence-Based Audit: Why Current Ultra Still Looks "Gamey"

Every finding below was verified directly in the repository source files and `.import` metadata.

### 2.1 Data & Geometry Resolution (Biggest Gap vs. Infinite Tees / Muni Golf / ShotForge)

1. **Elevation is discarded down to 128×128 on cache.**
   - [Courses/OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L1104-L1108) explicitly downsamples elevation payloads to **128×128** when saving `.assets` (`HGCA` v1 in [CachedCourseAssets.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/CachedCourseAssets.cs#L1-L43)).
   - Across a typical 1.2–2.2 km golf course bounding box, 128×128 equals **10–18 meters per height sample**. True golf contours — green tiers, ridge spines, swales, collection areas, elevated tee pads, and bunker faces — physically cannot exist at that spacing.
   - Notably, [OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L6420-L6425) *already* downloads **USGS 3DEP** at `numTiles * 256` (zoom 15, typically 512–1,280 px), then throws most of that resolution away during caching.
   - Outside the US, [OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L6492-L6510) falls back to a **24×24 Open-Meteo grid (576 points total!)** before falling back to AWS Terrarium tiles (`L6630`).
2. **Coarse, uniform terrain mesh & unused `Terrain3D`.**
   - [OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L4028-L4031) builds a single uniform grid with `cellSize = 2.0f` clamped at `maxSubdiv = 600` (so a 1.8 km course is **3.0 m per vertex** uniformly — no extra density around greens, bunkers, or tees).
   - `addons/terrain_3d` (v1.0.1) is enabled in [project.godot](file:///c:/Users/micha/Repositories/HeckleGolfSim/project.godot#L74), yet **unused** across all course scripts.
3. **Blurry 2048×2048 raster splat map.**
   - [OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L10752-L10762) rasterizes zones at `2048×2048` on desktop (~0.7–1.2 m/texel).
   - To hide stair-stepping, [terrain_splat_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/terrain_splat_ultra.gdshader#L162-L183) applies a **9-tap Gaussian blur + `smoothstep` threshold** every pixel — softening fairway lines, bunker rims, and collar edges.
4. **Disconnected overlay bunkers.**
   - `UltraCourseEnhancer.ensure_ultra_bunkers` ([ultra_course_enhancer.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Terrain/ultra_course_enhancer.gd#L1070)) overlays procedural recessed bunker meshes atop the coarse terrain instead of true high-res carved terrain geometry with crisp overhanging sod lips casting real shadows into white silica basins.

### 2.2 Assets & Biome Diversity (Only 1 Authored `.glb` in the Entire Repo)

1. **Almost zero authored/photoscanned 3D models.**
   - The entire repo contains **exactly 1 `.glb` file** (`assets/models/balls/golf_ball.glb`). Everything else is either low-poly `shapespark-low-poly-exterior-plants` or runtime-generated procedural geometry.
2. **Procedural trees lack density, variety, LODs, and horizon impostors.**
   - [ultra_tree_mesh_library.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Foliage/ultra_tree_mesh_library.gd#L8-L12) builds CosmoTreeGen trees at ~2,800–4,500 tris/tree (vs. 15,000–60,000 tris for hero SpeedTree/Maxtree/Megaplants trees with real forked twigs and layered foliage clusters).
   - Two of the Ultra branchlet textures are **tiny low-res cutouts**: `branchlet_01_ultra.png` is **190×296 px** and `branchlet_03_ultra.png` is **156×410 px**.
   - Trees are quantized to **3.0 m height buckets with only 2 silhouette variants per species** ([ultra_tree_mesh_library.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Foliage/ultra_tree_mesh_library.gd#L134-L137)), creating obvious "clone stamp" forests.
   - `tree.generate_lod = false` ([ultra_tree_mesh_library.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Foliage/ultra_tree_mesh_library.gd#L500)), and [procedural_tree_generator.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Foliage/procedural_tree_generator.gd#L1030-L1033) hard-culls trees at **`visibility_range_end = 500.0`** with **no impostor ring** — even though `addons/cosmo_tree_gen/shaders/impostor_octahedral.gdshader` is already in the repo!
   - **No biome classification:** Every course worldwide receives the same temperate oak/maple/pine/spruce/birch/willow mix ([ultra_tree_mesh_library.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Foliage/ultra_tree_mesh_library.gd#L113-L131)) — no coastal cypress, desert saguaro/palo verde, links gorse/heather, palm/tropical, or boreal/alpine palettes.
3. **Buildings & clubhouses are untextured vertex-colored extrusions.**
   - [building_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/building_ultra.gdshader#L76-L83) literally *guesses* whether a surface is glass, copper, stone, or brick via raw vertex color RGB ratios (`vc.b > vc.r * 1.48`), with procedural stripes/mullions and fake sky reflection gradients. No overhangs, porches, railings, gutters, roof trusses, balconies, awnings, signage, patio tables/umbrellas, or real interior parallax/cubemaps.
4. **Missing course storytelling props.**
   - Beyond `flag_builder.gd` and minigame tee markers, the courses lack authored tee markers, tee signs, ball washers, benches, trash receptacles, bunker rakes, bridge timber/stone railings, retaining walls, 100/150/200 yardage stakes/plaques, hazard stakes, cart-path curbing, clubhouse carts/furniture, and subtle wildlife/particles. Empty environments instantly trigger the "uncanny CG" response.
5. **Synthetic mountain ring instead of real regional DEM.**
   - [ultra_alpine_mountains.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/ultra_alpine_mountains.gdshader#L2) uses `fog_disabled` on a synthetic procedural ring (`UltraCourseEnhancer.ensure_ultra_mountain_backdrop`), rather than a real 15–30 km surrounding DEM terrain skirt draped with aerial albedo and unified atmospheric scattering.

### 2.3 Broken Asset Imports & Platform Rendering Locks

1. **Uncompressed, non-mipmapped HDR sky & PBR textures (verified in `.import` files):**
   - `Courses/Environments/ultra/skies/partly_cloudy_puresky.hdr.import`: `compress/mode=0`, `vram_texture=false`, **`mipmaps/generate=false`**. Yet [water_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/water_ultra.gdshader#L226-L227) calls `textureLod(sky_panorama, ..., sky_lod)` with `sky_lod` up to `1.75` — so wind-rippled water cannot sample blurred HDR sky reflections cleanly, and the raw 20 MB HDR burns uncompressed memory bandwidth.
   - `Courses/Environments/high/bark_birch_*.png.import` and `bark_height.png.import`: `compress/mode=0`, `vram_texture=false`, **`mipmaps/generate=false`** (causing shimmering/aliasing on distant trunks and wasted VRAM), while `grass_*.png.import` correctly uses `compress/mode=2`, `vram_texture=true`, `mipmaps/generate=true`.
2. **macOS Apple Silicon locked out of Forward+:**
   - [project.godot](file:///c:/Users/micha/Repositories/HeckleGolfSim/project.godot#L107) sets `renderer/rendering_method.macos="mobile"`, preventing M1–M4 Pro/Max/Ultra Macs from running Forward+.
3. **Windows Vulkan-only export:**
   - [export_presets.cfg](file:///c:/Users/micha/Repositories/HeckleGolfSim/export_presets.cfg#L109) sets `application/export_d3d12=0` (missing optional D3D12 fallback for quirky Windows GPU drivers and certain RT/upscaling tooling).

### 2.4 Non-Physical Shader Hacks, Unused PBR Maps & Lighting Ceiling

1. **Declared PBR maps completely unused in terrain shader.**
   - [terrain_splat_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/terrain_splat_ultra.gdshader#L43-L59) declares `ao_*`, `roughness_tex_*`, `height_*`, and `height_blend_contrast` — and [OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L11071-L11093) loads and binds them — **yet `fragment()` never samples them.** Blending is flat alpha mixing instead of height-interlocked PBR blending (sand creeping between grass roots, soil peaking between mulch chips).
2. **Fake baked lighting, fake cloud shadows, and double-fogging in `ALBEDO`.**
   - [foliage_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/foliage_ultra.gdshader#L166-L231) bakes warm/cool `sun_tint`, synthetic 2D `cloud_shade`, and manual `aerial_haze_color` directly into `ALBEDO`, fighting Godot's `DirectionalLight3D`, `Environment` depth fog, `SSIL`, and `AgX` tonemapping.
   - [terrain_splat_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/terrain_splat_ultra.gdshader#L674-L690) multiplies `ALBEDO` by fake `relief_factor`, `bank_darkening`, and `cloud_shade`, plus adds `grass_translucency` directly to `ALBEDO` instead of physically routed diffuse/sheen/SSS.
3. **Expensive per-pixel procedural noise starving GPU budget.**
   - `terrain_splat_ultra.gdshader` executes ~15–25+ `gnoise()` calls per pixel across terrain coverage on top of a 9-tap splat blur. Replacing analytic per-pixel noise with 2–3 packed tileable noise/detail LUT textures frees substantial GPU time for real lighting, reflections, and denser geometry.
4. **No true indirect GI beyond screen-space `SSIL`.**
   - [high_fidelity_lighting.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Lighting/high_fidelity_lighting.gd#L334-L336) disables `SDFGI`, `SSIL`, and `volumetric_fog` on High; Ultra (`L528-L595`) turns on `SSIL` only — **no `VoxelGI`, no `SDFGI`, no `ReflectionProbe`, no hardware ray tracing**. Off-screen turf bounce, deep canopy bounce, and recessed bunker indirect light vanish whenever the emitter leaves screen space.
5. **Single static sky HDRI & 1D LUT color grading.**
   - Only **1 HDRI** (`partly_cloudy_puresky.hdr`) exists, active only when `time_ratio >= 0.72` and not raining ([high_fidelity_lighting.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Lighting/high_fidelity_lighting.gd#L175)). Grading uses a procedural 256×1 1D LUT (`_get_ultra_filmic_lut`) rather than physically calibrated illuminance/EV100 exposure + mood-specific 3D LUTs.
6. **Water disables engine specular & hand-rolls 48-step linear SSR.**
   - [water_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/water_ultra.gdshader#L2) sets `specular_disabled`, raymarches a linear 48-step SSR loop per pixel (`L256-L330`), and fakes sun sparkle via Blinn-Phong `pow(ndoth, spec_pow)` (`L372-L378`). It cannot reflect off-screen overhanging trees, bridges, clubhouses, or distant mountains.

### 2.5 Grass Density, TAA Pop & Ground-Contact Polish

1. **TAA switches completely OFF when the ball moves.**
   - [ultra_fidelity_grass.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Foliage/ultra_fidelity_grass.gd#L199-L202) toggles `vp.use_taa = not ball_moving` — causing an abrupt, jarring jump into heavy shimmering on grass blades and tree leaves the instant you strike a shot!
   - Combined with `SCALING_3D_MODE_BILINEAR` ([high_fidelity_lighting.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Lighting/high_fidelity_lighting.gd#L109-L112)), Ultra isn't even using Godot's built-in **FSR 2.2** temporal upscaler or DLSS/DLAA.
2. **Sparse foreground/midground 3D grass budget.**
   - `UltraFidelityGrass` scatters only `2,400` hero blades (`9.5 m` radius) + `1,800` regular (`8.5–26 m`) + `1,800` medium (`0–42 m`) via CPU-managed MultiMesh rebuilds ([ultra_fidelity_grass.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Foliage/ultra_fidelity_grass.gd#L15-L24)). Moving to GPU-driven ring/clipmap scattering with textured alpha-card tufts lifts density **10×–20×** with near-zero CPU overhead.
3. **Weak ball-to-turf grounding & missing shot FX.**
   - No soft contact-AO decal / micro-shadow directly beneath the ball, no blade parting in deep rough, no turf divot/sand-explosion/dew-spray GPU particle bursts at impact/landing.

---

## 3. Target Multi-Tier Architecture & Performance Budgets

Strict asset & feature isolation ensures **Ultra never harms Android/iOS binary size, VRAM, or framerate**. Tag Ultra assets/textures for desktop PCK stripping (separate `.pck`/DLC pack or export exclude filters on Android/iOS).

| Feature / System | **Low** (Low-End Android / Old iPhone & iPad) | **Medium** (Flagship Mobile / iGPU / Entry PC) | **High** (Average PC: RTX 2060 / RX 6600) | **Ultra** (AAA Sim PC: RTX 3080–4090 / RX 7900) | **Ultra+ Experimental** (RT PC: RTX 4070 Ti+ / 50-series) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Godot Renderer** | `mobile` (Vulkan / Metal) | `mobile` (or `forward_plus` on PC) | `forward_plus` (Vulkan / D3D12 / Metal) | `forward_plus` | `forward_plus` + Vulkan RT / `NVIDIA-RTX/godot` eval |
| **Target FPS / Res** | 30–60 FPS @ 720p–80% | 60 FPS @ 1080p (FSR/scale) | 60 FPS @ 1080p–1440p | 60–90 FPS @ 1440p–4K (FSR 2.2 / DLSS Quality) | 60 FPS @ 1440p–4K (DLSS + Frame/Ray Recon) |
| **GPU Frame Budget** | ≤ 16 ms (33 ms floor) | ≤ 14 ms | ≤ 14 ms | ≤ 14 ms | ≤ 16 ms |
| **VRAM Ceiling** | ≤ 500 MB | ≤ 1.5 GB | ≤ 4 GB | ≤ 10–12 GB | ≤ 16 GB |
| **Terrain Data** | 128×128 cached + 4–5 m mesh | 256×256 + 2.5 m mesh | 512×512 + adaptive 1.0 m near play | **1024–2048 LiDAR (0.5–1 m)** + adaptive 0.25–0.5 m greens/bunkers + 20 km background DEM | Same + parallax/virtualized micro-displacement |
| **Splat / Zones** | 1024 raster splat | 2048 raster splat | 2048 + height blend | **4096 or tiled mask + SDF crisp edges** + real height blend | Same |
| **Trees & Foliage** | Low-poly baked meshes | Shapespark / simplified LODs | Cosmo/authored LOD0–2 (10k–15k) | **Megascans/authored hero (20k–50k) LOD0–3 + octahedral impostors to 1,800 m** + biome species | Same + RT leaf shadows |
| **3D Grass / Fescue** | None (stipple/shader) | Light tufts near tee | MultiMesh ring ~25 m | **GPU-scattered dense tufts + fescue + wildflowers to 80–120 m** + close shell/fin fringe | Same |
| **Shadows** | 2-split 1024 | 4-split 2048 | 4-split 4096 soft | **4-split 8192 + Contact Shadows + screen-space micro-shadows + real cloud shadow map** | **Hardware RT Sun/Leaf Shadows** |
| **Global Illumination** | Ambient sky fill | Ambient + probes | SSAO + sky IBL | **Per-hole `VoxelGI` / `ReflectionProbe` + `SSIL` + sky IBL** | **Path-traced / RT GI bounce** |
| **Sky & Clouds** | Procedural gradient | Sky3D dome | Multi-HDRI / Sky3D | **4K/8K HDRI bank + raymarched volumetric clouds `CompositorEffect`** | Same + true aerial light shafts |
| **Water Reflections** | Cubemap/gradient | Fast fresnel + env | Hi-Z SSR | **Half-res Planar Reflection Viewport + Beer-Lambert + caustics + shoreline foam** | **RT Reflections** |
| **Anti-Aliasing** | Off / FXAA | FSR 1 / FXAA | MSAA 2–4× | **FSR 2.2 / DLSS / DLAA (always ON; ball motion-vector mask)** | **DLSS / DLAA + Ray Reconstruction** |
| **Course Props & Clubhouses** | Minimal footprints | Basic buildings | Modular textured facades | **Authored clubhouse templates + full prop catalog + parallax glass interiors** | Same |
| **Texture Format** | ASTC/ETC2, ≤ 512–1K | ASTC/ETC2, ≤ 1K | BC7/BPTC, 1K–2K | **BC7/BPTC, 2K–4K, full mipmaps, packed ORM** | 4K streamed |

---

## 4. Phased Implementation Plan (Track A: Godot 4.7 Overhaul)

```mermaid
flowchart LR
    P0["Phase 0: Pipeline & Import Fixes\n(Weeks 1-2)"] --> P1["Phase 1: LiDAR Terrain & Crisp Masks\n(Weeks 3-6)"]
    P1 --> P2["Phase 2: Scanned Assets, Biomes & Props\n(Weeks 5-10)"]
    P2 --> P3["Phase 3: Physical Lighting, GI & Volumetric Sky\n(Weeks 9-13)"]
    P3 --> P4["Phase 4: GPU Grass, Planar Water, AA & Camera\n(Weeks 12-16)"]
    P4 --> P5["Phase 5: Decision Gate\n(Stay Godot RT vs. UE5 PC Client)"]
```

*(Phases overlap slightly where art/asset authoring runs in parallel with rendering code.)*

---

### Phase 0 — Foundation, Import Hygiene & Benchmark Harness (Weeks 1–2)

**Goal:** Eliminate silent quality bugs, unlock hardware backends, lock down a repeatable visual benchmark, and establish GPU/VRAM budgets before touching visuals.

1. **Fix broken texture & HDRI imports (immediate visual + VRAM win):**
   - Audit *every* `.import` file under `Courses/Environments/high/` and `Courses/Environments/ultra/` via an automated script (`scripts/tools/audit_texture_imports.ps1`).
   - Enforce `compress/mode=2` (VRAM Compressed: BPTC/BC7 on desktop, ASTC/ETC2 on mobile), `mipmaps/generate=true`, `process/fix_alpha_border=true` on all cutout foliage, and proper `normal_map=1` for normal maps.
   - Specifically fix `partly_cloudy_puresky.hdr.import` (`mipmaps/generate=true`, HDR VRAM compression) so `water_ultra.gdshader` `textureLod` samples smooth cloud reflections immediately, and fix `bark_birch_*.png.import` + `bark_height.png.import`.
2. **Unlock macOS Apple Silicon Forward+ & Windows D3D12 option:**
   - Remove the hard lock `renderer/rendering_method.macos="mobile"` in [project.godot](file:///c:/Users/micha/Repositories/HeckleGolfSim/project.godot#L107) (use `forward_plus` on macOS desktop, retaining `mobile` exclusively for Android/iOS).
   - Enable optional Windows D3D12 export support in [export_presets.cfg](file:///c:/Users/micha/Repositories/HeckleGolfSim/export_presets.cfg#L109) (`application/export_d3d12=1` or runtime fallback) after smoke-testing shaders.
3. **Establish a 5-Biome Fixed-Camera Benchmark Suite:**
   - Pick 5 representative cached courses covering key biomes: **Coastal Links**, **Desert**, **Parkland/Augusta-style**, **Mountain/Alpine**, **Tropical/Resort**.
   - Script fixed deterministic shots via [scripts/tools/capture_preview.ps1](file:///c:/Users/micha/Repositories/HeckleGolfSim/scripts/tools/capture_preview.ps1):
     1. Tee address (eye-level grazing light across fairway & rough)
     2. Low approach over bunker + green + flagstick
     3. Pond/waterfront looking back across overhanging trees & clubhouse
     4. Deep rough lie close-up (golf ball resting in blades)
     5. Aerial flyover (horizon transition, forest density, distant terrain)
   - Log per-shot GPU frame time (shadow, opaque, grass, water, post, GI), VRAM, draw calls, and triangle count in a JSON baseline.
4. **Mobile Export Exclusion Guardrails:**
   - Configure Android/iOS export presets to exclude `Courses/Environments/ultra_assets/` (new directory for 2K–4K meshes/scans) so mobile builds never bloat.
   - Plan optional downloadable "Ultra PC Graphics Pack" `.pck` via Firebase Storage/CDN if total Ultra asset size exceeds ~1.5–2 GB.

**Exit Criteria:** Zero uncompressed/non-mipmapped 3D textures in `high/` or `ultra/`; baseline captures + GPU timings recorded; mobile build size unchanged.

---

### Phase 1 — High-Resolution Real-World Terrain, Carved Bunkers & Crisp Zone Masks (Weeks 3–6)

**Goal:** Give every course true **LiDAR-grade golf micro-topography** and razor-sharp zone transitions — eliminating the #1 reason courses feel flat and artificial.

1. **Upgrade `HGCA` Binary Cache Format (`v1` → `v2`) in [CachedCourseAssets.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/CachedCourseAssets.cs):**
   - Stop downsampling elevation to 128×128! Keep **native 1–2 m elevation** (512×512 to 2048×2048) with 1–2 cm quantization (`0.01–0.02 m` scale instead of `0.10 m`), compressed with Zstd/Brotli delta encoding, stored optionally as a separate `<slug>.elev_ultra` blob so mobile keeps using compact 128×128 `HGCA` v1!
   - **Better non-US elevation pipeline:** Replace the coarse 24×24 Open-Meteo fallback ([OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L6492)) with higher-resolution open sources before Terrarium:
     - **US:** USGS 3DEP 1 m LiDAR `ImageServer` (already integrated — request true 1 m resolution over playable bbox!).
     - **UK / EU / Canada / AU / NZ:** Regional open LiDAR APIs (Environment Agency UK 1 m, Geobasis DE, IGN France, NRCan HRDEM, Geoscience Australia, LINZ NZ) behind a pluggable `IElevationProvider`.
     - **Global fallback:** Copernicus GLO-30 (30 m) / Mapbox Terrain-RGB or Terrarium z15, smoothed with bicubic interpolation + procedural golf micro-sculpting (greens crowned subtly, bunker lips beveled).
   - **Wide Regional Background DEM (15–30 km ring):** Fetch a low-resolution (e.g., 256×256) surrounding regional elevation + satellite color drape for **real** horizon hills/mountains/coastlines, replacing the fake synthetic alpine ring in [ultra_alpine_mountains.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/ultra_alpine_mountains.gdshader). Keep the procedural ring *only* as fallback if region is totally flat or offline.
2. **Adaptive High-Res Terrain Mesh (or `Terrain3D` Evaluation):**
   - **Spike decision (Week 3):** Benchmark two options on the 5-course suite:
     - *Option A (Recommended low-risk path):* Upgrade [OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L4028) to generate a **2-tier / quadtree CDLOD or locally subdivided mesh**: **0.25–0.5 m vertex spacing** inside green/bunker/tee/pond-bank bounding polygons, **1.0 m** on fairways/corridors, **2.0–4.0 m** outer rough, **16–64 m** regional skirt. Seam-stitch with skirts/T-junction indices.
     - *Option B:* Adopt already-installed `addons/terrain_3d` (v1.0.1) clipmap terrain for streaming GPU heightmaps + holes + instancing. *Check:* confirm `Terrain3D` supports runtime dynamic C# heightmap import per course, dynamic bunker lip cutouts (`hole` masks), and Jolt physics synchronization before committing.
3. **True Carved Recessed Bunkers & Shoreline Banks:**
   - Replace floating overlay bunkers with **real carved terrain depressions** (0.3–1.2 m deep with rolled sod brow overhang lip mesh strips, subtle root-soil vertical face, and damp drainage shading) so bunker faces catch **true directional shadows** from the sun and overhanging grass tufts.
   - Sculpt pond/lake beds **below water surface** (1.5–3.5 m deep slope) so Beer-Lambert underwater depth absorption in the water shader matches real geometry.
4. **Crisp Zone Masks + Real Height-Based PBR Blending:**
   - Upgrade desktop splat resolution to **4096×4096** (BC7/RG8/RGBA8 tiled or `R` distance-field signed borders for green/fairway/collar/bunker/cart-path) — eliminating the blurry 9-tap blur hack in [terrain_splat_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/terrain_splat_ultra.gdshader#L164-L183) so mow lines, collars, and bunker rims are sharp at 20 cm from the camera.
   - **Wire up the currently dead PBR textures** (`ao_*`, `roughness_tex_*`, `height_*`) and implement true **height-based splat blending** (blades interlock over sand, grass pokes between mulch/gravel/cart-path curbs).
   - **Pack procedural noises into tileable LUT textures** (replacing ~15–25 per-pixel `gnoise()` calls in `terrain_splat_ultra.gdshader` with 2–3 cached `texture()` taps — major GPU win!).
   - **Dual-scale stochastic hex-tiling** (e.g., Mikkelsen/Heitz histogram-preserving hex tiling) on fairway, rough, sand, and mulch to kill all visible tiling repetition from aerial flyovers.

**Exit Criteria:** Greens/bunkers show crisp real contours in grazing sun; zero blurry splat borders at close-up; regional horizon matches real course geography; terrain fragment shader GPU time ≤ current baseline (despite 4× sharper visuals).

---

### Phase 2 — Photoscanned Asset Library, Biome System & Course Storytelling Props (Weeks 5–10)

**Goal:** Eliminate the "empty procedural world" look by building an **engine-agnostic `.glb` / PBR scanned library** usable in both Godot 4.7 and (if ever needed) UE5.

1. **Acquire & Curate Free + Licensed Hero Scans (Zero Engine Lock-In):**
   - **Quixel Megascans & Megaplants via Fab** *(permanently FREE since late 2026 under the engine-agnostic **Fab Standard License** — commercially usable in Godot 4.7!)*:
     - Photoscanned **surfaces** (bentgrass green, rye fairway, fescue rough, damp soil, coastal/silica bunker sand, pine duff, granite/limestone/sandstone rock, weathered asphalt/concrete cart path, wet stone, wood planks, bark).
     - Photoscanned **3D rocks, boulders, retaining stones, fallen logs, roots, shrubs, ferns, reeds, wildflowers, tufts, and debris**.
     - **Megaplants / hero vegetation** exported at LOD0–LOD3 with full packed ORM (`AO`/`Roughness`/`Metallic`) + subsurface/opacity masks.
   - **Poly Haven / ambientCG (CC0):** 4K–8K HDRIs, supplementary bark/stone/ground PBR scans, timber/brick/metal trims.
   - **Hero Golf Trees (critical gap!):** Supplement Megaplants with either **authored Blender/SpeedTree exports** or commercial tree packs licensed for Godot (e.g., Maxtree / Globe Plants / SpeedTree indie exports — verify redistribution/EULA):
     - **6–8 biomes** auto-classified from course lat/lon, climate, elevation, and OSM tags (`biome_classifier.cs`):
       1. *Temperate Parkland* (Oak, Maple, Sycamore, Elm, Loblolly Pine)
       2. *Coastal Links* (Monterey Cypress, Maritime Pine, Gorse, Heather, Marram Grass)
       3. *Desert / Canyon* (Saguaro, Palo Verde, Mesquite, Creosote, Agave, Red Rock)
       4. *Alpine / Mountain* (Douglas Fir, Ponderosa Pine, Engelmann Spruce, Quaking Aspen)
       5. *Tropical / Coastal Resort* (Coconut/Royal Palm, Banyan, Sea Grape, Hibiscus)
       6. *Boreal / Nordic* (Scots Pine, Norway Spruce, Silver Birch, Heather)
     - **3–5 tree species per biome × 3–4 silhouette variants each**, **15,000–45,000 tris at LOD0** (full real branching trunks/roots + high-res 2K/4K branchlet atlases with zero low-res 156 px cutouts!).
2. **Complete LOD Chain + Octahedral Impostor Ring (Kills the 500 m Pop!):**
   - Enable and author **4 real LOD tiers** per hero tree:
     - `LOD0` (0–45 m): 15k–45k tris, full sub-branches, bark displacement/normal, crisp alpha-to-coverage leaf cards, full shadow casting.
     - `LOD1` (45–120 m): 5k–12k tris.
     - `LOD2` (120–280 m): 1.5k–4k tris.
     - `LOD3 / Octahedral Impostor` (**280 m–1,800 m**): **1 quad (2 tris)** using baked 8×8 / 12×12 octahedral albedo + normal + depth/roughness atlas — building directly on the existing [impostor_octahedral.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/addons/cosmo_tree_gen/shaders/impostor_octahedral.gdshader) already sitting unused in `addons/cosmo_tree_gen/`!
   - Result: **continuous dense forests stretching to the horizon** with *lower* GPU cost than today's hard-culled 500 m chunks.
   - Pre-bake hero tree meshes offline into `Courses/Environments/ultra_assets/trees/*.res` (zero runtime CosmoTreeGen CPU lag on load!).
3. **Upgraded Modular Architecture & Clubhouse Templates:**
   - Replace raw RGB-guessing in [building_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/building_ultra.gdshader) with **material-ID vertex/UV attributes** written directly by [OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs) (roof, stone, brick, clapboard, stucco, copper, trim, window, garage, porch).
   - Add procedural **roof overhangs, fascia/gutters, dormer windows, chimneys, covered porches, columns, railings, window sills, shutters, awnings, patio decks** from the building footprint.
   - Add **interior-mapping parallax shaders** + real environment cubemap reflections on windows so clubhouse glass shows warm lit rooms inside + crisp sky/course reflections outside.
   - Author **4–6 hero clubhouse `.glb` archetypes** (Classic Georgian, Modern Glass-and-Cedar, Stone Tudor, Desert Adobe, Coastal Shingle, Rustic Log Lodge) swapped onto the course's primary OSM clubhouse footprint (scaled/aligned/grounded automatically).
4. **Full Golf Course Storytelling Prop Catalog (Huge Perceived Realism Multiplier):**
   - Author clean `.glb` packs placed deterministically from OSM geometry + hole data (and excluded from mobile Low/Med or rendered as tiny pooled LOD meshes):
     - **Tee boxes:** Species-styled wooden/stone/metal **tee markers** (Red/White/Blue/Gold/Black), **hole tee sign** (generated CanvasTexture with real hole #, par, yardage, mini-map!), ball washer, bench, trash bin, divot-mix box.
     - **Fairways / Hazards:** 100/150/200-yard stakes/bushes/plaques, red/yellow/white hazard stakes, bunker rakes resting inside/beside bunkers, yardage sprinkler heads on fairways.
     - **Cart paths & water:** Timber/stone **bridges with railings & pilings** (using existing `BridgeCartPathWaterGaps`), wooden boardwalks, granite retaining walls/bulkheads along pond edges, stone curbing.
     - **Greens:** High-detail fiberglass flagstick, fluttering cloth flag (custom course logo/number texture), metal/plastic cup liner + ferrule socket, lip bevel collar.
     - **Clubhouse zone:** Parked golf carts, patio umbrellas/tables, putting clock/practice green props, flagpoles, subtle hedge planters & flower beds.
   - Store under `Courses/Environments/ultra_assets/props/` in clean glTF 2.0 + packed ORM PNGs.

**Exit Criteria:** Side-by-side comparison shows unmistakable biome identity, rich non-repetitive forests to the horizon (zero pop at 500 m), realistic clubhouse architecture, and grounded tee/bunker/pond props.

---

### Phase 3 — True Physical Lighting, Global Illumination, Sky, Volumetric Clouds & Weather (Weeks 9–13)

**Goal:** Make light behave like **real sunlight, sky scatter, and bounce light** — replacing every manual shader color hack with energy-conserving physical lighting.

1. **Strip Fake Lighting & Double-Fogging Out of Ultra Shaders:**
   - Refactor [terrain_splat_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/terrain_splat_ultra.gdshader) and [foliage_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/foliage_ultra.gdshader):
     - Remove hardcoded `sun_tint` multiply from `ALBEDO`.
     - Remove fake 2D `cloud_shade` noise from individual shaders (replace with **one synchronized projected cloud-shadow pass / light cookie**!).
     - Remove manual `aerial_haze_color` fog blending from `foliage_ultra.gdshader` and `fog_disabled` from `ultra_alpine_mountains.gdshader` — let **one unified physical atmospheric scattering / fog system** own depth cues.
     - Move leaf/grass backlighting strictly to calibrated `BACKLIGHT` (Lambert/GGX wrap translucency), keeping `ALBEDO` strictly measured physical reflectance (`0.02–0.85` linear; no crushed blacks or glowing greens!).
2. **Physically Calibrated Sun/Sky Illuminance & Auto-Exposure:**
   - Calibrate directional sun vs sky hemisphere ratio to real daylight (~100k lux sun / ~15–20k lux sky on clear noon, dropping steeply & warming at golden hour, balanced diffuse ratio under overcast).
   - Enable `CameraAttributesPhysical` / tuned `auto_exposure` with tight min/max clamps and highlight-safe `AgX` tonemapping so tee-shot views transitioning from shadowed pine chutes onto bright silica bunkers breathe naturally like a broadcast cinema camera.
   - Replace the 1D LUT (`_get_ultra_filmic_lut`) with **authored 3D `.cube` / `Texture3D` LUTs** (subtle filmic contrast per mood: Crisp Morning, Clear Midday, Golden Hour, Overcast Links, Dramatic Dusk — zero neon saturation!).
3. **Multi-HDRI Sky Bank + Real Raymarched Volumetric Clouds:**
   - Curate **6–8 CC0 8K HDRIs** (Poly Haven / authored) spanning Clear Morning, Partly Cloudy Midday, Golden Hour, High Overcast, Broken Storm, Sunset/Dusk — blended smoothly with `TimeOfDay` & weather.
   - Implement a **half-res, temporally reprojected Volumetric Cloud `CompositorEffect`** (GLSL compute shader in Forward+):
     - Multi-octave Perlin-Worley cumulus/cirrus density, silver-lining Henyey-Greenstein phase scatter, soft ambient base darkening, wind-driven drift tied to game wind vector.
     - Render a **2D top-down projected cloud shadow map** (`512×512`) sampled as a directional light cookie / global shader uniform so clouds cast **real moving shadows across terrain, trees, bunkers, water, and buildings** in perfect sync with the sky overhead!
   - Pair with a **custom Rayleigh + Mie aerial perspective pass** (true distance blue-shift + sun-direction warm scatter) replacing flat depth fog.
4. **Global Illumination Strategy (Two Tiers Inside Ultra):**
   - **Standard Ultra (Rasterized, works on AMD/NVIDIA/Intel/Apple Silicon):**
     - Per-hole / sliding-window **`VoxelGI`** volume centered on the active hole (256³ cascade or dual 128³ baked on hole load in background; < 2–3 ms runtime) **for real green-turf bounce light under oak canopies, bunker rims, and clubhouse eaves**.
     - Combined with tuned **`SSIL`** (fine nearby color bleed), **`SSAO`**, **`ReflectionProbe`** cubemap baked per hole (for clubhouse windows, metallic shafts/markers, and wet paths!), and **screen-space Contact Shadows** (short-range depth raymarch eliminating light leaks under bunker lips, tee markers, golf balls, and grass bases!).
   - **Ultra+ Experimental (RTX / RT-Capable Desktop GPUs):**
     - Evaluate **Godot 4.7 native Vulkan Ray Tracing** (`RenderingDevice` `BLAS`/`TLAS` compositor effect — e.g., RT directional soft shadows with razor-sharp foliage dappling, RT pond/window reflections, and RT ambient occlusion/single-bounce GI) behind an explicit opt-in toggle (`Ultra+ RT`).
     - In parallel, benchmark the official **`NVIDIA-RTX/godot` path-tracing fork** (if licensing/NVIDIA Streamline terms fit commercial goals) strictly as a research spike before deciding whether to ship any forked binary. *Remember: Streamline/DLSS DLLs carry proprietary NVIDIA EULA terms even though Godot wrappers are MIT.*
5. **Dynamic Weather & Surface Wetness:**
   - Expose a **global wetness / rain scalar** across terrain, cart paths, bunkers, bark, rocks, and buildings:
     - Porous albedo darkening (sand/soil/asphalt darken 30–50% when wet), roughness reduction (`0.85 → 0.15` on asphalt/rock/wood), clearcoat puddles accumulating in terrain AO/height cavities, animated **raindrop concentric ripple rings** on puddles and ponds, wet sheen on blades and leaves.
   - Add fine **morning dew specular glint** on fairways/greens for early tee times (fades as sun rises).

**Exit Criteria:** Lighting across Dawn / Noon / Golden Hour / Overcast / Rain reads as photographic; moving clouds match exact ground shadows; shaded tree undersides & bunker walls receive real green/sand bounce light; zero double-fogging or pastel neon highlights.

---

### Phase 4 — Next-Gen Turf, Planar Water, Always-On AA/Upscaling & Broadcast Camera (Weeks 12–16)

**Goal:** Nail the close-up hero shots (tee address, deep rough lie, water reflections, and shot flight) where players spend 90% of their eyes-on time.

1. **GPU-Driven Multi-Layer Grass, Fescue & Micro-Turf (10×–20× Density, Lower CPU):**
   - Replace CPU-rebuilt `UltraFidelityGrass` rings with a **GPU compute / clipmap ring scatter system**:
     - Sample elevation, splat mask, `ultra_rough_map`, canopy AO, and exclusion SDF directly in the **compute/vertex shader** — **zero CPU MultiMesh rebuilds** when moving the camera or hitting shots!
     - Layer **high-resolution Megascans grass/fescue tuft alpha-cards** (bent blades, varied widths, natural curvature, curved normals) alongside hero thin blades:
       - *0–15 m (Address/Lie Ring):* ultra-dense individual blades + rough tufts + clover/dandelions + **real ball-parting bend radius** around the golf ball!
       - *15–60 m (Mid Ring):* dense clumped tufts + medium fescue + subtle wildflowers.
       - *60–130 m (Far / Hole Corridor):* silky fescue plumes & golden tussocks seamlessly matching ground mip albedo (zero pop!).
     - **Close-up fairway/collar shell-turf experiment (0–12 m):** Test 4–8 lightweight parallax/shell layers on putting greens & tee boxes so the ball visually sits *on top of mowed grass tips*, never on a flat sticker plane!
   - **Ball-Ground Contact & Impact FX:**
     - Add a subtle world-projected **contact-AO + turf depression decal** right beneath the resting golf ball (auto-scales by grass height: crisp tiny dot on green, deeper soft hollow in rough!).
     - Add GPU particle systems synced to `OpenFairway` shot data: **divot turf chunks + flying dirt** (irons/wedges), **silica sand spray** (bunker shots), **water splash plume + expanding ripple rings** (water hazard), **morning dew mist puff** (driver at dawn), **rolling ball water/sand spray trail**.
2. **True Planar Reflections for Water (`water_ultra.gdshader` Rewrite):**
   - Replace the costly 48-step linear fragment SSR raymarch with a **half-res Planar Reflection `SubViewport` Camera** (mirrored across pond water plane, oblique near-clip plane, culling distant grass/props for speed; only active when a water body is in the frustum!).
   - Reflects **everything** accurately — overhanging trees behind the camera, bridges, clubhouses, sky clouds, mountains, flying ball, and flagstick!
   - Combine planar reflection with:
     - **Animated Gerstner / FBM capillary ripple normal distortion** (calm mirror streaks vs breezy bands)
     - **True Fresnel (`F0 = 0.02`)**
     - **Physical Beer-Lambert absorption** over the real carved pond bed
     - **Subtle projected underwater caustics** in shallows (< 1.2 m)
     - **Animated meniscus shoreline foam + wet bank darkening + shoreline reeds/cattails/lily pads**
   - Remove `specular_disabled` so Godot's directional light & specular glint respect shadows accurately.
3. **Always-On Temporal Anti-Aliasing & Upscaling (Fix the Ball-Flight Pop!):**
   - **Delete** the `vp.use_taa = not ball_moving` toggle in [ultra_fidelity_grass.gd](file:///c:/Users/micha/Repositories/HeckleGolfSim/HighFidelity/Foliage/ultra_fidelity_grass.gd#L199-L202).
   - Enable Godot's built-in **FSR 2.2** (`Viewport.SCALING_3D_MODE_FSR2`) across Ultra (Native AA at 100% scale, or Quality 67% / Balanced 58% for 4K 60+ FPS!).
   - **Eliminate golf ball ghosting cleanly:** Ensure the golf ball outputs crisp per-object motion vectors (velocity buffer) or render the fast-moving ball + shot tracer in a **clean un-ghosted post-TAA overlay/transparency pass** (so foliage stays razor-stable and shimmer-free *during* ball flight!).
   - Optional plugin track: evaluate **`godot-latency-upscaling` GDExtension** for **NVIDIA DLSS Super Resolution / DLAA + Reflex** on RTX GPUs (verify NVIDIA Streamline EULA before bundling binaries; fallback automatically to FSR 2.2 on AMD/Intel/macOS).
4. **Broadcast Cinema Camera & Subtle Optical Realism:**
   - Model the follow-cam and tee-shot lens on **CBS/NBC telephoto broadcast optics**:
     - Very subtle handheld micro-breathing on telephoto zoom.
     - Optional subtle optical **bokeh Depth of Field** (disabled during aiming HUD & ball tracking; gentle background softening on tee/clubhouse flyovers & winning-putt replays).
     - Subtle telephoto lens flare / veiled glare only when looking near the sun; **minimal** film grain / chromatic aberration (≤ 0.002) — keep text/ball razor-sharp for simulator-bay projectors!
     - **Projector Calibration Preset:** Include a "Sim Bay Projector Mode" gamma/black-level/brightness/contrast slider (projectors crush shadows differently than OLED monitors — huge real-world differentiator!).

**Exit Criteria:** Zero shimmering pop when ball launches; overhanging trees & clubhouses mirror accurately in ponds; golf ball looks physically nestled in lush grass blades with real contact shadow & impact particles; 60+ FPS @ 1440p on RTX 3070/3080 with FSR 2.2 / DLSS Quality.

---

### Phase 5 — Engine-Agnostic Course Format & Track B (UE5 PC Client) Decision Gate (Weeks 15–20)

**Goal:** Future-proof every asset and course dataset so switching Ultra PC to Unreal Engine 5 later is a *small, optional companion renderer* — never a company-killing rewrite.

1. **Define an Open, Engine-Agnostic Course Package (`HGCourse v2`):**
   - Decouple course data cleanly from Godot `.tscn`/`.scn`:
     - `elevation_ultra.r16` / `.exr` (float16/32 heightfield + geo bbox + vertical scale)
     - `zones/` (`green`, `fairway`, `collar`, `tee`, `bunker`, `water`, `cart_path`, `road`, `building` — crisp GeoJSON vector polygons + pre-baked mask atlas)
     - `biome.json` (biome ID, climate, elevation band, species weights)
     - `vegetation.bin` (instanced tree/bush transforms + species/height/seed)
     - `props.bin` (tee markers, signs, bridges, benches, clubhouse archetype ID & transform)
     - `holes.json` (exact pin/tee coordinates, par, stroke index, mow direction)
   - Assets remain standard **glTF 2.0 / FBX + 4K PBR ORM PNGs**.
2. **Objective Go / No-Go Decision Gate (End of Phase 4):**
   Capture side-by-side 4K screenshots & 60 FPS video clips on all 5 benchmark courses comparing **Godot 4.7 Ultra (Track A)** vs **Infinite Tees / ShotForge / Uneekor GAMEDAY / GSPro 4.0**. Score each 1–5:

   | Evaluation Criterion | Stay on Godot 4.7 (+ Optional RT) | Build Optional UE5 PC Client (Track B) |
   | :--- | :--- | :--- |
   | Visual gap at tee address & green approach | ≤ 0.5 pts behind UE5 peers | ≥ 1.5 pts behind despite full Track A |
   | Foliage density & shadow crispness at 150–400 m | Smooth, natural, dense w/ impostors | Obviously blocky / flat vs Nanite+VSM |
   | Dynamic GI & dappled canopy mood | VoxelGI + SSIL + HDRI looks photographic | Visibly flat/plastic vs Lumen |
   | Sim-bay 4K/60 FPS hardware requirement | Hits target on RTX 3080 / RX 7800 XT | Requires RT/fork instability to match |
   | Budget & team capacity | Solo / small team (1–2 devs) | Dedicated UE5 rendering engineer + 6–12 mo budget |

3. **If Track B Is Triggered — Companion Client Architecture (Zero Mobile Impact):**
   ```mermaid
   flowchart TD
       Cloud["Shared Course & Cloud Data\n(Firebase + HGCourse v2 + GeoJSON + LiDAR + glTF/Megascans)"]
       LM["Shared Launch Monitor / Shot Physics\n(OpenFairway JSON / Local WebSocket API)"]
       Godot["Existing Godot 4.7 App\n(Android, iOS, Low/Med/High PC, Career, UI, Menus)"]
       UE5["Optional UE5 PC-Only Cinema Client\n(Windows Ultra Sim-Bay: Lumen + Nanite + VSM + PCG)"]

       Cloud --> Godot
       Cloud --> UE5
       LM --> Godot
       LM --> UE5
       Godot -- "Launch Course / Shot Telemetry" --> UE5
   ```
   - UE5 PC client reads `HGCourse v2` directly via PCG + Landscape + Megascans + Lumen + Nanite + VSM.
   - Zero rewriting of Android/iOS, `MediaPipePosePlugin`, `launch_monitors`, Career Hub, Online Multiplayer, or Firebase rules!

---

## 5. Asset Sourcing, Licensing & Estimated Cost Matrix

| Asset Category | Primary Source | License / Engine Portability | Estimated Cost |
| :--- | :--- | :--- | :--- |
| **PBR Terrain/Rock/Sand/Bark/Path Scans, Shrubs, Rocks, Debris, Megaplants** | **Quixel Megascans on Fab** | Fab Standard License — **engine-agnostic, commercial Godot & UE5 OK** *(permanently free since late 2026!)* | **\$0 (Free)** |
| **8K Sky HDRIs & Supplementary PBR Scans** | Poly Haven, ambientCG | CC0 (public domain, zero restrictions) | **\$0 (Free)** |
| **Elevation / LiDAR Data** | USGS 3DEP (US), UK EA, IGN FR, NRCan, GA AU, LINZ NZ, Copernicus GLO-30 | Open government / public domain (attribute per source) | **\$0 (Free)** |
| **Hero Biome Trees (if gaps beyond Megaplants)** | Blender/SpeedTree authoring or licensed asset packs (e.g., Maxtree / Globe Plants) | Check pack EULA for Godot game distribution + vertex-export rights | **\$0–\$1,500** (optional; \$0 if authored/Megaplants suffice) |
| **Clubhouse Archetypes & Golf Course Props** | Synthesized in Blender / CC0 / Fab / CGTrader / Turbosquid packs | Royalty-free commercial (verify no raw redistribution) | **\$0–\$1,000** |
| **Color Grading 3D LUTs** | Authored in DaVinci Resolve (free tier) | Owned 100% | **\$0 (Free)** |
| **Optional NVIDIA DLSS / Streamline SDK** | `godot-latency-upscaling` (MIT wrapper) + NVIDIA SDK | Wrapper MIT; **NVIDIA DLLs proprietary EULA** — review & bundle per NVIDIA terms; always fallback to FSR 2.2 | **\$0 royalty** (EULA compliance required) |

> **Important:** Double-check Fab/Megascans **redistribution rules** — you may ship compiled/packed assets inside your game builds (including downloadable course/asset PCKs), **never** distribute loose raw source files for users to extract/resell.

---

## 6. Key Risks, Mitigations & Verification Rules

| Risk | Severity | Mitigation |
| :--- | :--- | :--- |
| **Ultra assets bloat Android/iOS APK/IPA** | High | Isolate all 2K–4K meshes/textures/elev under `Courses/Environments/ultra_assets/` and exclude via export preset filters; serve as optional desktop `.pck` download. |
| **Higher terrain res breaks Jolt physics or existing replays/lies** | High | Keep terrain physics collider decimated/consistent where needed, or validate green/bunker putt physics regressions specifically on test holes; never alter `OpenFairway` aero/bounce math during visuals work. |
| **VoxelGI + Planar Water + Volumetric Clouds blow 14 ms GPU budget** | High | Render clouds & planar reflection at half-res; reuse single global cloud shadow map; bake `VoxelGI` per hole load (not per frame); provide granular sub-toggles (Water Reflections, Volumetric Clouds, Grass Distance, GI Quality) inside Ultra. |
| **Shader stutter on first hole load (Vulkan PSO compilation)** | Medium | Pre-warm Ultra material pipeline cache / splash-screen shader compilation pass per biome; use shared uber-shaders rather than dozens of ad-hoc shader variants. |
| **Over-tuned "cinematic" look ruins simulator readability** | Medium | Offer **"Broadcast Cinema"** (default Ultra) vs **"Sim-Bay Clarity / Projector"** tuning presets; keep golf ball + aim tracer high-contrast and never blurred by DoF/TAA. |
| **Runtime course build slowness for 6,861 OSM courses** | Medium | Keep `HGCA` v2 binary elevation pre-processed/cached; pre-bake hero tree meshes & impostor atlases offline; move `UltraCourseEnhancer` heavy scanning from GDScript into C# background tasks (`Task.Run`). |
| **NVIDIA fork maintenance trap (`NVIDIA-RTX/godot`)** | High | Treat the RTX fork strictly as an optional research branch — **never** migrate the main repo off stock Godot 4.7 until upstream Godot stabilizes RT features. |

### Verification Workflow After Every Phase

1. Capture all 5 benchmark courses × 5 fixed camera angles using [capture_preview.ps1](file:///c:/Users/micha/Repositories/HeckleGolfSim/scripts/tools/capture_preview.ps1) (stills + shot-flight GIF/MP4 to verify zero AA pop and smooth water/cloud/grass motion).
2. Record GPU ms per pass, VRAM usage, draw calls, and cold hole-load time against Phase 0 baseline.
3. Smoke-test **Low** & **Medium** mobile export preset (no regressions, no leaked Ultra assets, no increased binary size) before closing each phase.
4. Keep `clean_captures.ps1` cleanup disciplined after visual approvals.

---

## 7. Quick-Reference Priority Checklist (First 30 Days)

If starting Monday morning, execute in this exact order for maximum visual gain per hour:

1. Run texture import audit — fix `partly_cloudy_puresky.hdr.import` + all uncompressed/non-mipmapped `high/` and `ultra/` textures.
2. Remove `renderer/rendering_method.macos="mobile"` in [project.godot](file:///c:/Users/micha/Repositories/HeckleGolfSim/project.godot#L107) and capture the 5-biome Phase 0 baseline.
3. Stop downsampling USGS 3DEP elevation to `128×128` in [OsmMapLoader.cs](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/OsmMapLoader.cs#L1104-L1108) for desktop (`elev_ultra` cache), and upgrade the terrain grid around greens/bunkers/tees.
4. Wire up the dead `ao_*`, `roughness_tex_*`, and `height_*` maps in [terrain_splat_ultra.gdshader](file:///c:/Users/micha/Repositories/HeckleGolfSim/Courses/Environments/shaders/terrain_splat_ultra.gdshader#L43-L59) with height-based blending, replace stacked `gnoise()` calls with packed tileable noise textures, and strip baked lighting/cloud hacks from `ALBEDO`.
5. Replace `vp.use_taa = not ball_moving` with always-on **FSR 2.2** + ball un-ghosted rendering.
6. Pull first **Quixel Megascans / Megaplants** biome pack (Parkland + Desert) from Fab (**\$0**!) and generate **LOD0–LOD3 + octahedral impostor ring** (extending forests from 500 m to 1,800 m using CosmoTreeGen's existing `impostor_octahedral.gdshader`).
7. Drop in **Planar Reflection `SubViewport`** on ponds, a **contact-AO decal** under the golf ball, and core **tee/bunker/bridge props**.
